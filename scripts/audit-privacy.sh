#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h:h}"
APP_PATH="${1:-}"

fail() {
  print -u2 "Privacy audit failed: $1"
  exit 1
}

[[ -f "$ROOT/Config/PrivateBar.entitlements" ]] || fail "missing entitlements file"
[[ -f "$ROOT/Resources/PrivacyInfo.xcprivacy" ]] || fail "missing privacy manifest"

sandbox_value=$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$ROOT/Config/PrivateBar.entitlements" 2>/dev/null || true)
[[ "$sandbox_value" == "true" ]] || fail "App Sandbox is not enabled"

for entitlement in \
  com.apple.security.network.client \
  com.apple.security.network.server \
  com.apple.security.files.user-selected.read-only \
  com.apple.security.files.user-selected.read-write \
  com.apple.security.automation.apple-events \
  com.apple.security.device.camera \
  com.apple.security.device.audio-input \
  com.apple.security.personal-information.location \
  com.apple.security.personal-information.addressbook \
  com.apple.security.personal-information.calendars
do
  if /usr/libexec/PlistBuddy -c "Print :$entitlement" "$ROOT/Config/PrivateBar.entitlements" >/dev/null 2>&1; then
    fail "unexpected entitlement $entitlement"
  fi
done

blocked_source='URLSession|URLRequest|NSURLConnection|WKWebView|NWConnection|NWListener|import[[:space:]]+Network|TelemetryDeck|Firebase|Sentry|Segment|Mixpanel|Amplitude|AppCenter|Crashlytics|Sparkle|SUUpdater|NSTask|Process\(|posix_spawn|popen\('
if command -v rg >/dev/null 2>&1; then
  if rg -n --glob '*.swift' --glob '*.m' --glob '*.mm' --glob '*.c' --glob '*.h' "$blocked_source" "$ROOT/Sources"; then
    fail "blocked network, telemetry, updater, or subprocess API found"
  fi

  if rg -n 'XCRemoteSwiftPackageReference|repositoryURL|binaryTarget|https?://.*\.(zip|xcframework)' "$ROOT/project.yml" "$ROOT"/*.xcodeproj/project.pbxproj 2>/dev/null; then
    fail "remote package or binary dependency found"
  fi
else
  if /usr/bin/find "$ROOT/Sources" -type f \( -name '*.swift' -o -name '*.m' -o -name '*.mm' -o -name '*.c' -o -name '*.h' \) -exec /usr/bin/grep -E -n "$blocked_source" {} +; then
    fail "blocked network, telemetry, updater, or subprocess API found"
  fi

  if /usr/bin/grep -E -n 'XCRemoteSwiftPackageReference|repositoryURL|binaryTarget|https?://.*\.(zip|xcframework)' "$ROOT/project.yml" "$ROOT"/*.xcodeproj/project.pbxproj 2>/dev/null; then
    fail "remote package or binary dependency found"
  fi
fi

if find "$ROOT" -type d \( -name '*.xpc' -o -name '*.appex' -o -name '*.framework' \) -print -quit | grep -q .; then
  fail "unexpected embedded executable component in source tree"
fi

/usr/bin/plutil -lint "$ROOT/Config/Info.plist" "$ROOT/Config/PrivateBar.entitlements" "$ROOT/Resources/PrivacyInfo.xcprivacy" >/dev/null

if [[ -n "$APP_PATH" ]]; then
  [[ -d "$APP_PATH" ]] || fail "built app does not exist at $APP_PATH"
  entitlement_dump=$(mktemp /tmp/privatebar-entitlements.XXXXXX)
  trap 'rm -f "$entitlement_dump"' EXIT
  /usr/bin/codesign -d --entitlements :- "$APP_PATH" >"$entitlement_dump" 2>/dev/null || fail "could not read signed entitlements"
  /usr/bin/plutil -lint "$entitlement_dump" >/dev/null || fail "signed entitlements are not a plist"
  signed_sandbox=$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$entitlement_dump" 2>/dev/null || true)
  [[ "$signed_sandbox" == "true" ]] || fail "packaged app is not sandboxed"
  for entitlement in com.apple.security.network.client com.apple.security.network.server com.apple.security.get-task-allow; do
    if /usr/libexec/PlistBuddy -c "Print :$entitlement" "$entitlement_dump" >/dev/null 2>&1; then
      fail "packaged app has forbidden entitlement $entitlement"
    fi
  done
  [[ -f "$APP_PATH/Contents/Resources/PrivacyInfo.xcprivacy" ]] || fail "privacy manifest missing from app bundle"
  [[ -f "$APP_PATH/Contents/Resources/LICENSE" ]] || fail "MIT license missing from app bundle"
  [[ -f "$APP_PATH/Contents/Resources/THIRD_PARTY_NOTICES.md" ]] || fail "third-party notice missing from app bundle"
  /usr/bin/codesign --verify --deep --strict --verbose=2 "$APP_PATH"
fi

print "Privacy audit passed: sandboxed, network-incapable, dependency-free, and no blocked source paths found."
