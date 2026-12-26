#!/bin/zsh
# Smoke-test only the filesystem transaction. No Xcode or real apps needed.
set -euo pipefail
publish="${0:A:h:h}/scripts/publish-package.zsh"
root="$(mktemp -d "${TMPDIR:-/tmp}/package-test.XXXXXX")"
trap 'rm -rf "$root"' EXIT
dist="$root/output with spaces"
stage="$dist/.incoming.123456"
zip=PrivateBar-macOS.zip
dmg=PrivateBar.dmg
manifest=SHA256SUMS.txt
mkdir -p "$stage" "$root/bin" "$dist/PrivateBar.app"
echo legacy > "$dist/PrivateBar.app/marker"
echo old-zip > "$dist/$zip"
echo old-dmg > "$dist/$dmg"
echo old-sums > "$dist/$manifest"
echo new-zip > "$stage/$zip"
echo new-dmg > "$stage/$dmg"

check_previous() {
  [[ "$(<"$dist/$zip")" == old-zip && "$(<"$dist/$dmg")" == old-dmg ]]
  [[ "$(<"$dist/$manifest")" == old-sums && "$(<"$dist/PrivateBar.app/marker")" == legacy ]]
}

expect_rejection() {
  if zsh "$publish" "$dist" "$stage" "$1"; then
    echo "Unexpected publication: $2" >&2
    exit 1
  fi
  check_previous
  [[ ! -e "$dist/archive" && ! -e "$dist/.publish-lock" ]]
}

# A valid checksum for one file does not authenticate the whole release.
(cd "$stage" && shasum -a 256 "$zip" > "$manifest")
expect_rejection true "missing DMG"
expect_rejection typo "unknown DMG mode"
(cd "$stage" && shasum -a 256 "$dmg" "$zip" > "$manifest")
expect_rejection true "reversed entries"
(cd "$stage" && shasum -a 256 "$zip" "$zip" > "$manifest")
expect_rejection false "duplicate entry"
(cd "$stage" && shasum -a 256 "./$zip" > "$manifest")
expect_rejection false "unexpected filename"
(cd "$stage" && shasum -a 256 "$zip" "$dmg" > "$manifest")
expect_rejection false "unexpected DMG"
echo changed > "$stage/$dmg"
expect_rejection true "stale DMG checksum"
echo new-dmg > "$stage/$dmg"
echo >> "$stage/$manifest"
expect_rejection true "extra blank line"

# A later move fails after the new ZIP reaches its destination.
cat > "$root/bin/mv" <<'STUB'
#!/bin/sh
case "$1" in */.incoming.*/SHA256SUMS.txt) exit 27;; esac
exec /bin/mv "$@"
STUB
chmod +x "$root/bin/mv"
(cd "$stage" && shasum -a 256 "$zip" "$dmg" > "$manifest")
if PATH="$root/bin:$PATH" zsh "$publish" "$dist" "$stage" true; then
  echo "Injected move failure was ignored" >&2
  exit 1
fi
check_previous
[[ ! -e "$dist/.publish-lock" ]]

mkdir "$dist/.publish-lock"
if zsh "$publish" "$dist" "$stage" true; then exit 1; fi
check_previous
rmdir "$dist/.publish-lock"

(cd "$stage" && shasum -a 256 "$zip" > "$manifest")
zsh "$publish" "$dist" "$stage" false
[[ ! -e "$dist/$dmg" && "$(<"$dist/$zip")" == new-zip ]]
archives=("$dist"/archive/*(N/))
[[ "${#archives}" == 1 && "$(<"$archives[1]/$dmg")" == old-dmg ]]
[[ "$(<"$dist/PrivateBar.app/marker")" == legacy ]]
[[ "$(wc -l < "$dist/$manifest")" -eq 1 ]]
(cd "$dist" && shasum -a 256 -c "$manifest")

echo latest-zip > "$stage/$zip"
(cd "$stage" && shasum -a 256 "$zip" "$dmg" > "$manifest")
zsh "$publish" "$dist" "$stage" true
[[ "$(<"$dist/$zip")" == latest-zip && "$(<"$dist/$dmg")" == new-dmg ]]
[[ "$(wc -l < "$dist/$manifest")" -eq 2 ]]
(cd "$dist" && shasum -a 256 -c "$manifest")
echo "Package publication checks passed"
