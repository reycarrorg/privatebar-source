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

cleanup() {
  /usr/bin/hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true
  rm -rf "$STAGE" "$DERIVED" "$PACKAGE_STAGE" "$VERIFY_STAGE" "$MOUNT_POINT" "$PUBLISH_STAGE"
}
trap cleanup EXIT

/usr/bin/rsync -a \
  --exclude='.git/' \
  --exclude='.build/' \
  --exclude='.derived/' \
  --exclude='DerivedData/' \
  --exclude='PrivateBar.xcodeproj/' \
  --exclude='dist/' \
  "$SOURCE_ROOT/" "$STAGE/"

cd "$STAGE"
source "$STAGE/scripts/resolve-xcode.sh"
resolve_privatebar_developer_dir

/usr/bin/swift scripts/generate-icon.swift
/opt/homebrew/bin/xcodegen generate --spec project.yml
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

mkdir -p "$DIST_ROOT"

cd "$PACKAGE_STAGE"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent PrivateBar.app "$PUBLISH_STAGE/PrivateBar-macOS.zip"

/usr/bin/hdiutil create \
  -volname PrivateBar \
  -srcfolder "$PACKAGE_STAGE" \
  -format UDZO \
  -ov \
  "$PUBLISH_STAGE/PrivateBar.dmg" >/dev/null

cd "$VERIFY_STAGE"
/usr/bin/ditto -x -k "$PUBLISH_STAGE/PrivateBar-macOS.zip" "$VERIFY_STAGE/zip"
"$STAGE/scripts/audit-privacy.sh" "$VERIFY_STAGE/zip/PrivateBar.app"

/usr/bin/hdiutil attach "$PUBLISH_STAGE/PrivateBar.dmg" -readonly -nobrowse -mountpoint "$MOUNT_POINT" >/dev/null
"$STAGE/scripts/audit-privacy.sh" "$MOUNT_POINT/PrivateBar.app"
/usr/bin/hdiutil detach "$MOUNT_POINT" >/dev/null

cd "$PUBLISH_STAGE"
/usr/bin/shasum -a 256 PrivateBar-macOS.zip PrivateBar.dmg > SHA256SUMS.txt

archive="$DIST_ROOT/archive/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p "$archive"
for artifact in PrivateBar-macOS.zip PrivateBar.dmg SHA256SUMS.txt; do
  if [[ -f "$DIST_ROOT/$artifact" ]]; then
    /usr/bin/ditto "$DIST_ROOT/$artifact" "$archive/$artifact"
  fi
  /usr/bin/ditto "$PUBLISH_STAGE/$artifact" "$DIST_ROOT/.$artifact.new"
done
for artifact in PrivateBar-macOS.zip PrivateBar.dmg SHA256SUMS.txt; do
  /bin/mv -f "$DIST_ROOT/.$artifact.new" "$DIST_ROOT/$artifact"
done

print "Packaged PrivateBar ($architectures):"
print "  $DIST_ROOT/PrivateBar-macOS.zip"
print "  $DIST_ROOT/PrivateBar.dmg"
print "  $DIST_ROOT/SHA256SUMS.txt"
