#!/bin/zsh
set -euo pipefail

SOURCE_ROOT="${0:A:h:h}"
DIST_ROOT="$SOURCE_ROOT/dist"
STAGE=$(mktemp -d /tmp/privatebar-package.XXXXXX)
DERIVED=$(mktemp -d /tmp/privatebar-release.XXXXXX)
PACKAGE_STAGE=$(mktemp -d /tmp/privatebar-dmg.XXXXXX)
VERIFY_STAGE=$(mktemp -d /tmp/privatebar-verify.XXXXXX)
MOUNT_POINT=$(mktemp -d /tmp/privatebar-mount.XXXXXX)
PUBLISH_STAGE=$(mktemp -d /tmp/privatebar-publish.XXXXXX)

INCOMING=""
cleanup() {
  if [[ -n "$INCOMING" ]]; then
    rm -rf "$INCOMING"
  fi
  /usr/bin/hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true
  rm -rf "$STAGE" "$DERIVED" "$PACKAGE_STAGE" "$VERIFY_STAGE" "$MOUNT_POINT" "$PUBLISH_STAGE"
}
trap cleanup EXIT

/usr/bin/rsync -a \
  --exclude='.git/' \
  --exclude='.build/' \
  --exclude='.derived/' \
  --exclude='DerivedData/' \
  --exclude='.*cache*/' \
  --exclude='.module-cache/' \
  --exclude='.precompiled/' \
  --exclude='.logic-derived*/' \
  --exclude='dist/' \
  "$SOURCE_ROOT/" "$STAGE/"

cd "$STAGE"
source "$STAGE/scripts/resolve-xcode.sh"
resolve_privatebar_developer_dir

/usr/bin/swift -module-cache-path "$STAGE/.module-cache" scripts/generate-icon.swift

if [[ -x /opt/homebrew/bin/xcodegen ]]; then
  /opt/homebrew/bin/xcodegen generate --spec project.yml
elif [[ -d "$STAGE/PrivateBar.xcodeproj" ]]; then
  # Checked-in project fallback when XcodeGen is absent
  :
else
  print -u2 "XcodeGen is absent and no checked-in PrivateBar.xcodeproj exists"
  exit 1
fi

./scripts/audit-privacy.sh

/usr/bin/xcodebuild \
  -project PrivateBar.xcodeproj \
  -scheme PrivateBar \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$DERIVED" \
  -disableAutomaticPackageResolution \
  ARCHS='arm64 x86_64' \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  'OTHER_SWIFT_FLAGS=$(inherited) -disable-sandbox' \
  build

BUILT_APP="$DERIVED/Build/Products/Release/PrivateBar.app"
[[ -d "$BUILT_APP" ]] || { print -u2 "Release app was not produced"; exit 1; }

mkdir -p "$PACKAGE_STAGE"
/usr/bin/ditto "$BUILT_APP" "$PACKAGE_STAGE/PrivateBar.app"
/usr/bin/xattr -cr "$PACKAGE_STAGE/PrivateBar.app"
/usr/bin/codesign \
  --force \
  --sign - \
  --options runtime \
  --entitlements Config/PrivateBar.entitlements \
  "$PACKAGE_STAGE/PrivateBar.app"

./scripts/audit-privacy.sh "$PACKAGE_STAGE/PrivateBar.app"

architectures=$(/usr/bin/lipo -archs "$PACKAGE_STAGE/PrivateBar.app/Contents/MacOS/PrivateBar")
[[ "$architectures" == *arm64* && "$architectures" == *x86_64* ]] || {
  print -u2 "Expected a universal binary, got: $architectures"
  exit 1
}

/usr/bin/ditto README.md "$PACKAGE_STAGE/README.md"
/usr/bin/ditto PRIVACY.md "$PACKAGE_STAGE/PRIVACY.md"
/usr/bin/ditto LICENSE "$PACKAGE_STAGE/LICENSE"
/usr/bin/ditto THIRD_PARTY_NOTICES.md "$PACKAGE_STAGE/THIRD_PARTY_NOTICES.md"

if [[ -L "$DIST_ROOT" || -L "$DIST_ROOT/archive" ]]; then
  print -u2 "Refusing a symlinked distribution or archive directory."
  exit 1
fi
mkdir -p "$DIST_ROOT"

cd "$PACKAGE_STAGE"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent PrivateBar.app "$PUBLISH_STAGE/PrivateBar-macOS.zip"

verified_dmg=false
if /usr/bin/hdiutil create \
  -volname PrivateBar \
  -srcfolder "$PACKAGE_STAGE" \
  -format UDZO \
  -ov \
  "$PUBLISH_STAGE/PrivateBar.dmg" >/dev/null 2>&1; then
  if /usr/bin/hdiutil attach "$PUBLISH_STAGE/PrivateBar.dmg" -readonly -nobrowse -mountpoint "$MOUNT_POINT" >/dev/null 2>&1; then
    if "$STAGE/scripts/audit-privacy.sh" "$MOUNT_POINT/PrivateBar.app" && /usr/bin/hdiutil detach "$MOUNT_POINT" >/dev/null 2>&1; then
      verified_dmg=true
    else
      /usr/bin/hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true
      rm -f "$PUBLISH_STAGE/PrivateBar.dmg"
    fi
  else
    rm -f "$PUBLISH_STAGE/PrivateBar.dmg"
  fi
else
  rm -f "$PUBLISH_STAGE/PrivateBar.dmg"
fi

cd "$VERIFY_STAGE"
/usr/bin/ditto -x -k "$PUBLISH_STAGE/PrivateBar-macOS.zip" "$VERIFY_STAGE/zip"
"$STAGE/scripts/audit-privacy.sh" "$VERIFY_STAGE/zip/PrivateBar.app"

cd "$PUBLISH_STAGE"
artifacts=(PrivateBar-macOS.zip)
if [[ "$verified_dmg" == "true" ]]; then
  artifacts+=(PrivateBar.dmg)
fi
/usr/bin/shasum -a 256 "${artifacts[@]}" > SHA256SUMS.txt
artifacts+=(SHA256SUMS.txt)

# Keep the verified packages in place until all copies have arrived intact.
INCOMING="$(mktemp -d "$DIST_ROOT/.incoming.XXXXXX")"
for artifact in "${artifacts[@]}"; do
  /usr/bin/ditto "$PUBLISH_STAGE/$artifact" "$INCOMING/$artifact"
done
# The publisher checks the copied archives against this exact manifest.
/usr/bin/cmp "$PUBLISH_STAGE/SHA256SUMS.txt" "$INCOMING/SHA256SUMS.txt"
zsh "$STAGE/scripts/publish-package.zsh" "$DIST_ROOT" "$INCOMING" "$verified_dmg"

print "Packaged PrivateBar ($architectures):"
for artifact in "${artifacts[@]}"; do
  print "  $DIST_ROOT/$artifact"
done
if [[ "$verified_dmg" != "true" ]]; then
  print "  (No DMG packaged: disk image creation or mount verification is not permitted in this environment; published verified ZIP only)"
fi
