#!/bin/zsh

resolve_privatebar_developer_dir() {
  if [[ -n "${DEVELOPER_DIR:-}" ]]; then
    [[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]] || {
      print -u2 "DEVELOPER_DIR does not contain xcodebuild: $DEVELOPER_DIR"
      return 1
    }
    export DEVELOPER_DIR
    return
  fi

  local candidate
  for candidate in \
    '/Applications/Utilities/Rey-Apps/Xcode-beta.app/Contents/Developer' \
    '/Applications/Xcode-beta.app/Contents/Developer' \
    '/Applications/Xcode.app/Contents/Developer'
  do
    if [[ -x "$candidate/usr/bin/xcodebuild" ]]; then
      export DEVELOPER_DIR="$candidate"
      return
    fi
  done

  print -u2 'A full Xcode installation is required. Set DEVELOPER_DIR to its Contents/Developer directory.'
  return 1
}
