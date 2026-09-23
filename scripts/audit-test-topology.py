"""Static checks only: never invoke Xcode, the application, or a test runner."""
from pathlib import Path
import json
import re
import shlex
import subprocess
import sys
import xml.etree.ElementTree as ET

ROOT = Path(sys.argv[1]).resolve()
SOURCES = {
    "Sources/App/CoreModels.swift", "Sources/App/AppNotifications.swift",
    "Sources/App/PreferenceDependencies.swift", "Sources/App/PreferencesStore.swift",
    "Sources/App/TimerDependencies.swift", "Sources/App/FocusTimerController.swift",
    "Sources/App/LocalTickerController.swift", "Tests/Logic/PrivateBarLogicTests.swift",
    "Tests/Logic/DependencyTests.swift",
}
IDENTITY = "dev.privatebarproject.logic-tests"


def require(condition, message):
    if not condition:
        raise SystemExit("Test-topology audit failed: " + message)


def safe_file(relative):
    path = ROOT / relative
    require(path.is_file(), "missing file: " + relative)
    require(path.resolve().is_relative_to(ROOT), "path escapes source root: " + relative)
    require(not any(p.is_symlink() for p in (path, *path.parents) if p != ROOT.parent),
            "symlink in input path: " + relative)
    return path


project = safe_file("PrivateBar.xcodeproj/project.pbxproj")
# plutil parses the data format; it does not load the project into Xcode.
data = json.loads(subprocess.check_output([
    "/usr/bin/plutil", "-convert", "json", "-o", "-", str(project)
]))
objects = data["objects"]
for obj in objects.values():
    require(obj.get("isa") not in {
        "PBXShellScriptBuildPhase", "PBXBuildRule", "PBXTargetDependency",
        "XCRemoteSwiftPackageReference", "XCSwiftPackageProductDependency",
    }, "executable hook or dependency in generated project")
    require("baseConfigurationReference" not in obj, "external build configuration")
    settings = obj.get("buildSettings", {})
    require("TEST_HOST" not in settings, "test host defined")
    require(settings.get("BUNDLE_LOADER", "") in ("", "$(TEST_HOST)"), "concrete bundle loader")
    require("TEST_TARGET_NAME" not in settings, "test target host defined")

targets = {obj.get("name"): (key, obj) for key, obj in objects.items()
           if obj.get("isa") == "PBXNativeTarget"}
require(set(targets) == {"PrivateBar", "PrivateBarLogicTests"}, "unexpected target graph")
target_id, target = targets["PrivateBarLogicTests"]
require(target["productType"] == "com.apple.product-type.bundle.unit-test", "test product is an application")
require(not target.get("dependencies") and not target.get("buildRules"), "test dependencies or build rules")
product = objects[target["productReference"]]
require(product["path"] == "PrivateBarLogicTests.xctest", "unexpected test product")
configs = objects[target["buildConfigurationList"]]["buildConfigurations"]
require(len(configs) == 2, "unexpected test configuration count")
for config in configs:
    settings = objects[config]["buildSettings"]
    require(settings.get("PRODUCT_BUNDLE_IDENTIFIER") == IDENTITY, "test identity changed")
    require(settings.get("CODE_SIGNING_ALLOWED") == "NO", "test signing enabled")
    require("CODE_SIGN_ENTITLEMENTS" not in settings, "test has entitlements")
    require(settings.get("GENERATE_INFOPLIST_FILE") == "YES", "external test plist")

parent_groups = {}
for key, obj in objects.items():
    if obj.get("isa") == "PBXGroup":
        for child in obj.get("children", []):
            require(child not in parent_groups, "ambiguous group parent")
            parent_groups[child] = key


def file_path(key, seen=None):
    seen = set() if seen is None else seen
    require(key not in seen, "group cycle")
    seen.add(key)
    obj = objects[key]
    tree = obj.get("sourceTree", "<group>")
    require(tree in ("<group>", "SOURCE_ROOT"), "source outside project root")
    component = Path(obj.get("path", ""))
    require(not component.is_absolute() and ".." not in component.parts, "unsafe source path")
    if tree == "SOURCE_ROOT" or key not in parent_groups:
        return component
    return file_path(parent_groups[key], seen) / component


compiled = []
for phase_id in target["buildPhases"]:
    phase = objects[phase_id]
    require(phase["isa"] in {"PBXSourcesBuildPhase", "PBXFrameworksBuildPhase", "PBXResourcesBuildPhase"},
            "unexpected test build phase")
    if phase["isa"] == "PBXSourcesBuildPhase":
        for entry in phase["files"]:
            compiled.append(file_path(objects[entry]["fileRef"]).as_posix())
    elif phase["isa"] == "PBXResourcesBuildPhase":
        require(not phase["files"], "unexpected test resources")
require(len(compiled) == len(SOURCES) and set(compiled) == SOURCES, "test source allowlist changed")

for path in SOURCES:
    source = safe_file(path).read_text()
    for forbidden in (
        "@testable import PrivateBar", "NSApplication", "NSWorkspace", "NSRunningApplication",
        "NSAppleEventManager", "UserDefaults", "SMAppService", "Bundle.main", "ProcessInfo",
        "NotificationCenter.default", "PreferencesStore.shared", "import ServiceManagement",
        "Timer.scheduledTimer", "RunLoop.main", "NSSound", "Process(", "posix_spawn", "dlopen(",
    ):
        require(forbidden not in source, "runtime dependency in " + path + ": " + forbidden)
require(len(re.findall(r"(?m)^    func test", safe_file("Tests/Logic/PrivateBarLogicTests.swift").read_text())) == 22,
        "original deterministic test count changed")
require(len(re.findall(r"(?m)^    func test", safe_file("Tests/Logic/DependencyTests.swift").read_text())) == 10,
        "dependency test count changed")

for name in ("PrivateBar", "PrivateBarLogicTests"):
    scheme = ET.parse(safe_file("PrivateBar.xcodeproj/xcshareddata/xcschemes/" + name + ".xcscheme")).getroot()
    for hook in ("PreActions", "PostActions", "ExecutionAction"):
        require(scheme.find(".//" + hook) is None, "scheme executable hook")
    expected_id, expected_target = targets[name]
    expected_product = objects[expected_target["productReference"]]["path"]
    for ref in scheme.findall(".//BuildableReference"):
        require(ref.get("BlueprintIdentifier") == expected_id and ref.get("BlueprintName") == name
                and ref.get("BuildableName") == expected_product
                and ref.get("ReferencedContainer") == "container:PrivateBar.xcodeproj",
                "scheme references unexpected product")
    tests = scheme.findall(".//TestableReference")
    require(len(tests) == (1 if name == "PrivateBarLogicTests" else 0), "unexpected scheme testables")
    if name == "PrivateBarLogicTests":
        require(scheme.find(".//BuildableProductRunnable") is None, "application runnable in logic scheme")

validation = safe_file("scripts/validate.sh").read_text()
require(validation.count("xcodebuild") == 1, "extra or differently spelled Xcode invocation")
commands = validation.replace("\\\n", " ")
xcode_lines = [line for line in commands.splitlines() if line.startswith("/usr/bin/xcodebuild ")]
require(len(xcode_lines) == 1, "unexpected Xcode invocation count")
expected = [
    "/usr/bin/xcodebuild", "-project", "PrivateBar.xcodeproj", "-scheme", "PrivateBarLogicTests",
    "-configuration", "Debug", "-destination", "platform=macOS,arch=arm64",
    "-derivedDataPath", "$STAGE/.logic-derived", "-disableAutomaticPackageResolution",
    "-jobs", "1", "CODE_SIGNING_ALLOWED=NO",
    "SWIFT_COMPILATION_MODE=singlefile", "SWIFT_MAXIMUM_DETERMINISM=YES",
    "OTHER_SWIFT_FLAGS=$(inherited) -j1", "COMPILER_INDEX_STORE_ENABLE=NO",
    "SHARED_PRECOMPS_DIR=$STAGE/.precompiled", "CACHE_ROOT=$STAGE/.cache",
    "CLANG_MODULE_CACHE_PATH=$STAGE/.clang-cache", "build-for-testing",
    "||", "fail", "hostless logic test-bundle compilation failed",
]
require(shlex.split(xcode_lines[0]) == expected, "Xcode arguments differ from reviewed compile-only command")
for forbidden in ("com.local.privatebar", "Library/Containers", "Library/Preferences",
                  "Application Support/PrivateBar", "lsregister", "launchctl", "tccutil"):
    require(forbidden not in validation, "normal validator accesses protected state")
lifecycle = safe_file("scripts/verify-packaged-lifecycle.sh").read_text().splitlines()
require(lifecycle[:6] == ["#!/bin/zsh", "set -euo pipefail", "umask 077", "",
    'print -u2 "PrivateBar packaged lifecycle verification is disabled until a root-attested disposable macOS VM is provisioned."',
    "exit 64"], "lifecycle harness no longer refuses before side effects")
print("Test-topology audit passed: 32 tests, explicit injected source graph, isolated identity, exact compile-only action.")
