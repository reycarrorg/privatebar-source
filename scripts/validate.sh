#!/bin/zsh
set -euo pipefail
umask 077

SOURCE_ROOT="${0:A:h:h}"
STAGE=""

fail() {
  print -u2 "PrivateBar compile-only validation failed: $1"
  exit 1
}

cleanup() {
  local original_status=$?
  trap - EXIT INT TERM HUP
  if [[ -n "$STAGE" ]]; then
    case "$STAGE" in
      /private/tmp/privatebar-compile-only.*) ;;
      *) print -u2 "PrivateBar compile-only validation failed: refusing unsafe cleanup"; exit 1 ;;
    esac
    if [[ -d "$STAGE" && ! -L "$STAGE" &&
          "$(/usr/bin/stat -f '%u' "$STAGE" 2>/dev/null)" == "$(/usr/bin/id -u)" ]]; then
      /bin/rm -rf -- "$STAGE" || exit 1
    elif [[ -e "$STAGE" || -L "$STAGE" ]]; then
      print -u2 "PrivateBar compile-only validation failed: temporary root changed identity"
      exit 1
    fi
  fi
  exit "$original_status"
}

[[ $# -eq 0 ]] || fail "usage: $0"

raw_stage=$(/usr/bin/mktemp -d /tmp/privatebar-compile-only.XXXXXX) || fail "could not create temporary stage"
/bin/chmod 700 "$raw_stage" || fail "could not protect temporary stage"
STAGE="$(cd "$raw_stage" && /bin/pwd -P)"
[[ "$STAGE" == /private/tmp/privatebar-compile-only.* && -d "$STAGE" && ! -L "$STAGE" ]] ||
  fail "temporary stage did not resolve safely"
[[ "$(/usr/bin/stat -f '%u:%OLp' "$STAGE")" == "$(/usr/bin/id -u):700" ]] ||
  fail "temporary stage ownership or permissions are unsafe"

trap cleanup EXIT INT TERM HUP

# Stage only build and audit inputs. Unrelated documents and archived packages
# must not trigger File Provider hydration during a compile-only check.
/usr/bin/rsync -a \
  "$SOURCE_ROOT/Config" "$SOURCE_ROOT/Resources" "$SOURCE_ROOT/Sources" \
  "$SOURCE_ROOT/Tests" "$SOURCE_ROOT/scripts" "$SOURCE_ROOT/project.yml" \
  "$SOURCE_ROOT/LICENSE" "$SOURCE_ROOT/THIRD_PARTY_NOTICES.md" \
  "$SOURCE_ROOT/PrivateBar.xcodeproj" "$STAGE/"

cd "$STAGE"
source "$STAGE/scripts/resolve-xcode.sh"
resolve_privatebar_developer_dir

if [[ -x /opt/homebrew/bin/xcodegen ]]; then
  /opt/homebrew/bin/xcodegen generate --spec project.yml
elif [[ -d "$STAGE/PrivateBar.xcodeproj" ]]; then
  # Checked-in project fallback when XcodeGen is absent
  :
else
  fail "XcodeGen was not found at the reviewed path"
fi

./scripts/audit-privacy.sh
./scripts/audit-test-topology.sh

/usr/bin/plutil -lint Config/Info.plist Config/PrivateBar.entitlements Resources/PrivacyInfo.xcprivacy >/dev/null
/usr/bin/python3 -m json.tool Resources/Assets.xcassets/Contents.json >/dev/null
/usr/bin/python3 -m json.tool Resources/Assets.xcassets/AppIcon.appiconset/Contents.json >/dev/null

for script in scripts/*.sh; do
  /bin/zsh -n "$script" || fail "shell syntax failed for $script"
done

SDK_ROOT=$(/usr/bin/xcrun --sdk macosx --show-sdk-path) || fail "macOS SDK could not be resolved"
SWIFTC=$(/usr/bin/xcrun --find swiftc) || fail "Swift compiler could not be resolved"
[[ -x "$SWIFTC" ]] || fail "resolved Swift compiler is not executable"

MODULE_CACHE="$STAGE/.module-cache"
/bin/mkdir -m 700 "$MODULE_CACHE" || fail "could not create compiler module cache"
production_sources=(Sources/App/*.swift(N))
[[ ${#production_sources[@]} -gt 0 ]] || fail "production Swift sources were not found"

"$SWIFTC" \
  -typecheck \
  -parse-as-library \
  -swift-version 5 \
  -module-name PrivateBar \
  -sdk "$SDK_ROOT" \
  -target arm64-apple-macos13.0 \
  -module-cache-path "$MODULE_CACHE/production" \
  -disable-sandbox \
  "${production_sources[@]}" || fail "production source type-check failed"


# This action compiles only the hostless xctest bundle. The generated topology
# audit above proves it cannot build, host, open, or register PrivateBar.app.
/usr/bin/xcodebuild \
  -project PrivateBar.xcodeproj \
  -scheme PrivateBarLogicTests \
  -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$STAGE/.logic-derived" \
  -disableAutomaticPackageResolution \
  -jobs 1 \
  CODE_SIGNING_ALLOWED=NO \
  SWIFT_COMPILATION_MODE=singlefile \
  SWIFT_MAXIMUM_DETERMINISM=YES \
  'OTHER_SWIFT_FLAGS=$(inherited) -j1' \
  COMPILER_INDEX_STORE_ENABLE=NO \
  SHARED_PRECOMPS_DIR="$STAGE/.precompiled" \
  CACHE_ROOT="$STAGE/.cache" \
  CLANG_MODULE_CACHE_PATH="$STAGE/.clang-cache" \
  build-for-testing || fail "hostless logic test-bundle compilation failed"

print "PrivateBar compile-only validation passed. No application or test bundle was executed."
