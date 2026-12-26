#!/bin/zsh
# Internal build step. Both directories must be on the same volume.
set -euo pipefail
if [[ $# -ne 3 || ( "$3" != true && "$3" != false ) ]]; then
  echo "Expected dist, staging directory, and a true or false DMG flag." >&2
  exit 1
fi
dist_dir="${1:A}"
incoming="${2:A}"
if [[ "${incoming:h}" != "$dist_dir" || "${incoming:t}" != .incoming.?????? ]]; then
  echo "Expected a staging directory inside dist." >&2
  exit 1
fi
zip=PrivateBar-macOS.zip
dmg=PrivateBar.dmg
manifest=SHA256SUMS.txt
archives=("$zip")
if [[ "$3" == true ]]; then
  archives+=("$dmg")
fi
for file in "${archives[@]}" "$manifest"; do
  [[ -s "$incoming/$file" && -f "$incoming/$file" && ! -L "$incoming/$file" ]] || exit 1
done

# Match build-app.sh byte for byte without opening paths supplied by the manifest.
verify_manifest() {
  (cd "$1" && /usr/bin/shasum -a 256 "${archives[@]}" | /usr/bin/cmp -s - "$manifest") || {
    echo "Checksum manifest does not match the expected packages in $1." >&2
    exit 1
  }
}
verify_manifest "$incoming"

previous=""
published=()
complete=0
cleanup() {
  trap '' HUP INT TERM
  if [[ -n "$previous" && "$complete" -eq 0 ]]; then
    for file in "${published[@]}"; do
      if [[ -f "$dist_dir/$file" ]]; then
        mv "$dist_dir/$file" "$incoming/$file" || echo "Cannot withdraw $file" >&2
      fi
    done
    for file in "$zip" "$dmg" "$manifest"; do
      if [[ -e "$previous/$file" ]]; then
        mv -f "$previous/$file" "$dist_dir/$file" || echo "Recover $file from $previous" >&2
      fi
    done
    rmdir "$previous" 2>/dev/null || echo "Recovery files retained in $previous" >&2
  fi
  rmdir "$dist_dir/.publish-lock"
}
mkdir "$dist_dir/.publish-lock" || { echo "Another publication may be in progress." >&2; exit 1; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

# Move the old manifest out first and publish the new one last.
mkdir -p "$dist_dir/archive"
previous="$(mktemp -d "$dist_dir/archive/$(date -u +%Y%m%dT%H%M%SZ).XXXXXX")"
for file in "$manifest" "$zip" "$dmg"; do
  target="$dist_dir/$file"
  if [[ -L "$target" || ( -e "$target" && ! -f "$target" ) ]]; then
    echo "Unexpected distribution entry: $target" >&2
    exit 1
  fi
  if [[ -e "$target" ]]; then
    mv "$target" "$previous/$file"
  fi
done
for file in "${archives[@]}" "$manifest"; do
  published+=("$file")
  mv "$incoming/$file" "$dist_dir/$file"
done
verify_manifest "$dist_dir"
complete=1
# Keep the previous set together, including an older DMG on ZIP-only builds.
if ! rmdir "$previous" 2>/dev/null; then
  echo "Previous files retained in $previous"
fi
echo "Built and verified in $dist_dir: ${archives[*]}"
