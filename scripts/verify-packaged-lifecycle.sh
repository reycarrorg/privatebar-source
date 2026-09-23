#!/bin/zsh
set -euo pipefail
umask 077

print -u2 "PrivateBar packaged lifecycle verification is disabled until a root-attested disposable macOS VM is provisioned."
exit 64

SOURCE_ROOT="${0:A:h:h}"
CANDIDATE_INPUT="${1:-}"
TIMEOUT_SECONDS=20
CALLER_HOME="${HOME:A}"
ACCOUNT_HOME=$(/usr/bin/python3 -c 'import os, pwd; print(pwd.getpwuid(os.getuid()).pw_dir)')
REAL_HOME="${ACCOUNT_HOME:A}"
EXPECTED_GLOBAL_PREF_SHA256="${PRIVATEBAR_REQUIRED_GLOBAL_PREF_SHA256:-}"
WORK_ROOT=$(/usr/bin/mktemp -d /tmp/privatebar-lifecycle-harness.XXXXXX)
early_cleanup_work_root() {
  set +e
  local target="${WORK_ROOT:-}"
  case "$target" in
    /tmp/privatebar-lifecycle-harness.*|/private/tmp/privatebar-lifecycle-harness.*) ;;
    *) return ;;
  esac
  [[ -d "$target" && ! -L "$target" ]] || return
  [[ "$(/usr/bin/stat -f '%u' "$target" 2>/dev/null)" == "$(/usr/bin/id -u)" ]] || return
  /bin/rm -rf -- "$target"
}
trap early_cleanup_work_root EXIT
WORK_ROOT="$(cd "$WORK_ROOT" && /bin/pwd -P)"
if [[ ! -d "$REAL_HOME" || -L "$REAL_HOME" || "$CALLER_HOME" != "$REAL_HOME" ||
      "$WORK_ROOT" != /private/tmp/privatebar-lifecycle-harness.* ||
      ! -d "$WORK_ROOT" || -L "$WORK_ROOT" ||
      "$(/usr/bin/stat -f '%u' "$WORK_ROOT")" != "$(/usr/bin/id -u)" ||
      "$(/usr/bin/stat -f '%OLp' "$WORK_ROOT")" != "700" ]]; then
  print -u2 "PrivateBar packaged lifecycle failed: unsafe harness work root"
  exit 1
fi
PROBE="$WORK_ROOT/privatebar-lifecycle-probe"
LIFECYCLE_LOG="$WORK_ROOT/lifecycle.log"
LOGGER_PID=""
CANDIDATE_APP=""
CANDIDATE_EXECUTABLE=""
CANDIDATE_PID=""
REOPEN_PID=""
TRACKED_PIDS=()
PRIMARY_FAILURE=""
SNAPSHOT_READY="no"
AFTER_SNAPSHOT_READY="no"
STABLE_SNAPSHOT_READY="no"
FINALIZED="no"
CLEANUP_ARMED="no"
VISIBLE_WINDOWS="NA"
OBSERVED_SOCKET_COUNT="NA"
INTEGRITY_FAILURES=()

GLOBAL_PREF="$REAL_HOME/Library/Preferences/com.local.privatebar.plist"
CONTAINER="$REAL_HOME/Library/Containers/com.local.privatebar"
SANDBOX_PREF="$CONTAINER/Data/Library/Preferences/com.local.privatebar.plist"
CONTAINER_DATA="$CONTAINER/Data"
APP_SUPPORT="$REAL_HOME/Library/Application Support/PrivateBar"
CRASH_ROOT="$REAL_HOME/Library/Logs/DiagnosticReports"

GLOBAL_PREF_BEFORE=""
GLOBAL_PREF_AFTER=""
SANDBOX_PREF_BEFORE=""
SANDBOX_PREF_AFTER=""
CONTAINER_BEFORE=""
CONTAINER_AFTER=""
CONTAINER_DATA_BEFORE=""
CONTAINER_DATA_AFTER=""
APP_SUPPORT_BEFORE=""
APP_SUPPORT_AFTER=""
CRASHES_BEFORE=""
CRASHES_AFTER=""
EXECUTABLE_BEFORE=""
EXECUTABLE_AFTER=""
CANDIDATE_BUNDLE_BEFORE=""
CANDIDATE_BUNDLE_AFTER=""
GLOBAL_PREF_STABLE=""
SANDBOX_PREF_STABLE=""
CONTAINER_STABLE=""
CONTAINER_DATA_STABLE=""
APP_SUPPORT_STABLE=""
CRASHES_STABLE=""
EXECUTABLE_STABLE=""
CANDIDATE_BUNDLE_STABLE=""

BEFORE_CONTAINER_MANIFEST="$WORK_ROOT/container-before.manifest"
AFTER_CONTAINER_MANIFEST="$WORK_ROOT/container-after.manifest"
BEFORE_CONTAINER_DATA_MANIFEST="$WORK_ROOT/container-data-before.manifest"
AFTER_CONTAINER_DATA_MANIFEST="$WORK_ROOT/container-data-after.manifest"
BEFORE_APP_SUPPORT_MANIFEST="$WORK_ROOT/app-support-before.manifest"
AFTER_APP_SUPPORT_MANIFEST="$WORK_ROOT/app-support-after.manifest"
BEFORE_CRASH_MANIFEST="$WORK_ROOT/crashes-before.manifest"
AFTER_CRASH_MANIFEST="$WORK_ROOT/crashes-after.manifest"
STABLE_CRASH_MANIFEST="$WORK_ROOT/crashes-stable.manifest"
BEFORE_CANDIDATE_MANIFEST="$WORK_ROOT/candidate-before.manifest"
AFTER_CANDIDATE_MANIFEST="$WORK_ROOT/candidate-after.manifest"
STABLE_CONTAINER_MANIFEST="$WORK_ROOT/container-stable.manifest"
STABLE_CONTAINER_DATA_MANIFEST="$WORK_ROOT/container-data-stable.manifest"
STABLE_APP_SUPPORT_MANIFEST="$WORK_ROOT/app-support-stable.manifest"
STABLE_CANDIDATE_MANIFEST="$WORK_ROOT/candidate-stable.manifest"

fail() {
  [[ -n "$PRIMARY_FAILURE" ]] || PRIMARY_FAILURE="$1"
  exit 1
}

canonical_path() {
  local target="$1"
  local parent="${target:h}"
  local name="${target:t}"
  print "$(cd "$parent" && /bin/pwd -P)/$name"
}

file_hash_or_absent() {
  local path="$1"
  if [[ -e "$path" || -L "$path" ]]; then
    [[ -f "$path" && ! -L "$path" ]] || return 1
    /usr/bin/shasum -a 256 "$path" | /usr/bin/awk '{print $1}'
  else
    print "ABSENT"
  fi
}

tree_manifest() {
  local root="$1"
  local destination="$2"
  : >"$destination"

  if [[ -e "$root" || -L "$root" ]]; then
    [[ -d "$root" && ! -L "$root" ]] || return 1
  else
    return 0
  fi

  (
    cd "$root"
    /usr/bin/find -P . -print0 |
      LC_ALL=C /usr/bin/sort -z |
      while IFS= read -r -d '' relative_path; do
        local kind=""
        local digest=""
        local metadata=""
        metadata=$(/usr/bin/stat -f '%u:%g:%OLp' "$relative_path") || return 1
        if [[ -L "$relative_path" ]]; then
          kind="L"
          digest=$(/usr/bin/readlink "$relative_path" | /usr/bin/shasum -a 256 | /usr/bin/awk '{print $1}')
        elif [[ -f "$relative_path" ]]; then
          kind="F"
          digest=$(/usr/bin/shasum -a 256 "$relative_path" | /usr/bin/awk '{print $1}')
        elif [[ -d "$relative_path" ]]; then
          kind="D"
          digest="-"
        else
          return 1
        fi
        /usr/bin/printf '%s %s %s %s\n' "$kind" "$metadata" "$digest" "$relative_path"
      done
  ) >"$destination"
}

crash_manifest() {
  local destination="$1"
  {
    /usr/bin/find "$CRASH_ROOT" -maxdepth 1 -type f \
      \( -name 'PrivateBar*.ips' -o -name 'PrivateBar*.crash' \) -print0 2>/dev/null
    if [[ -d "$CRASH_ROOT/Retired" ]]; then
      /usr/bin/find "$CRASH_ROOT/Retired" -maxdepth 1 -type f \
        \( -name 'PrivateBar*.ips' -o -name 'PrivateBar*.crash' \) -print0 2>/dev/null
    fi
  } |
    LC_ALL=C /usr/bin/sort -z |
    while IFS= read -r -d '' crash; do
      local digest=$(/usr/bin/shasum -a 256 "$crash" | /usr/bin/awk '{print $1}')
      /usr/bin/printf '%s  %s\n' "$digest" "$crash"
    done >"$destination"
}

manifest_hash() {
  /usr/bin/shasum -a 256 "$1" | /usr/bin/awk '{print $1}'
}

capture_before_snapshot() {
  GLOBAL_PREF_BEFORE=$(file_hash_or_absent "$GLOBAL_PREF") || return 1
  SANDBOX_PREF_BEFORE=$(file_hash_or_absent "$SANDBOX_PREF") || return 1
  tree_manifest "$CONTAINER" "$BEFORE_CONTAINER_MANIFEST" || return 1
  CONTAINER_BEFORE=$(manifest_hash "$BEFORE_CONTAINER_MANIFEST") || return 1
  tree_manifest "$CONTAINER_DATA" "$BEFORE_CONTAINER_DATA_MANIFEST" || return 1
  CONTAINER_DATA_BEFORE=$(manifest_hash "$BEFORE_CONTAINER_DATA_MANIFEST") || return 1
  tree_manifest "$APP_SUPPORT" "$BEFORE_APP_SUPPORT_MANIFEST" || return 1
  APP_SUPPORT_BEFORE=$(manifest_hash "$BEFORE_APP_SUPPORT_MANIFEST") || return 1
  crash_manifest "$BEFORE_CRASH_MANIFEST" || return 1
  CRASHES_BEFORE=$(manifest_hash "$BEFORE_CRASH_MANIFEST") || return 1
  EXECUTABLE_BEFORE=$(/usr/bin/shasum -a 256 "$CANDIDATE_EXECUTABLE" | /usr/bin/awk '{print $1}') || return 1
  tree_manifest "$CANDIDATE_APP" "$BEFORE_CANDIDATE_MANIFEST" || return 1
  CANDIDATE_BUNDLE_BEFORE=$(manifest_hash "$BEFORE_CANDIDATE_MANIFEST") || return 1
  SNAPSHOT_READY="yes"
}

capture_after_snapshot() {
  GLOBAL_PREF_AFTER=$(file_hash_or_absent "$GLOBAL_PREF") || return 1
  SANDBOX_PREF_AFTER=$(file_hash_or_absent "$SANDBOX_PREF") || return 1
  tree_manifest "$CONTAINER" "$AFTER_CONTAINER_MANIFEST" || return 1
  CONTAINER_AFTER=$(manifest_hash "$AFTER_CONTAINER_MANIFEST") || return 1
  tree_manifest "$CONTAINER_DATA" "$AFTER_CONTAINER_DATA_MANIFEST" || return 1
  CONTAINER_DATA_AFTER=$(manifest_hash "$AFTER_CONTAINER_DATA_MANIFEST") || return 1
  tree_manifest "$APP_SUPPORT" "$AFTER_APP_SUPPORT_MANIFEST" || return 1
  APP_SUPPORT_AFTER=$(manifest_hash "$AFTER_APP_SUPPORT_MANIFEST") || return 1
  crash_manifest "$AFTER_CRASH_MANIFEST" || return 1
  CRASHES_AFTER=$(manifest_hash "$AFTER_CRASH_MANIFEST") || return 1
  EXECUTABLE_AFTER=$(/usr/bin/shasum -a 256 "$CANDIDATE_EXECUTABLE" | /usr/bin/awk '{print $1}') || return 1
  tree_manifest "$CANDIDATE_APP" "$AFTER_CANDIDATE_MANIFEST" || return 1
  CANDIDATE_BUNDLE_AFTER=$(manifest_hash "$AFTER_CANDIDATE_MANIFEST") || return 1
  AFTER_SNAPSHOT_READY="yes"
}

capture_stable_snapshot() {
  GLOBAL_PREF_STABLE=$(file_hash_or_absent "$GLOBAL_PREF") || return 1
  SANDBOX_PREF_STABLE=$(file_hash_or_absent "$SANDBOX_PREF") || return 1
  tree_manifest "$CONTAINER" "$STABLE_CONTAINER_MANIFEST" || return 1
  CONTAINER_STABLE=$(manifest_hash "$STABLE_CONTAINER_MANIFEST") || return 1
  tree_manifest "$CONTAINER_DATA" "$STABLE_CONTAINER_DATA_MANIFEST" || return 1
  CONTAINER_DATA_STABLE=$(manifest_hash "$STABLE_CONTAINER_DATA_MANIFEST") || return 1
  tree_manifest "$APP_SUPPORT" "$STABLE_APP_SUPPORT_MANIFEST" || return 1
  APP_SUPPORT_STABLE=$(manifest_hash "$STABLE_APP_SUPPORT_MANIFEST") || return 1
  crash_manifest "$STABLE_CRASH_MANIFEST" || return 1
  CRASHES_STABLE=$(manifest_hash "$STABLE_CRASH_MANIFEST") || return 1
  EXECUTABLE_STABLE=$(/usr/bin/shasum -a 256 "$CANDIDATE_EXECUTABLE" | /usr/bin/awk '{print $1}') || return 1
  tree_manifest "$CANDIDATE_APP" "$STABLE_CANDIDATE_MANIFEST" || return 1
  CANDIDATE_BUNDLE_STABLE=$(manifest_hash "$STABLE_CANDIDATE_MANIFEST") || return 1
  STABLE_SNAPSHOT_READY="yes"
}

wait_for_exit() {
  local pid="$1"
  local attempts="$2"
  while (( attempts > 0 )); do
    /bin/kill -0 "$pid" 2>/dev/null || return 0
    /bin/sleep 0.25
    attempts=$((attempts - 1))
  done
  return 1
}

collect_exact_candidate_pids() {
  [[ -x "$PROBE" && -n "$CANDIDATE_EXECUTABLE" && -n "$CANDIDATE_APP" ]] || return 0
  local output
  output=$("$PROBE" exact-pids "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP" 2>/dev/null) || return 1
  local pid
  for pid in "${(@f)output}"; do
    [[ "$pid" == <-> ]] && TRACKED_PIDS+=("$pid")
  done
}

terminate_exact_candidates() {
  [[ "$CLEANUP_ARMED" == "yes" ]] || return 0
  collect_exact_candidate_pids || return 1
  local -A seen
  local pid
  for pid in "$TRACKED_PIDS[@]"; do
    [[ "$pid" == <-> ]] || continue
    [[ -z "${seen[$pid]:-}" ]] || continue
    seen[$pid]=1
    terminate_verified_candidate_pid "$pid" || return 1
  done

  local stable_empty_polls=0
  local required_stable_polls=20
  local attempts=$((TIMEOUT_SECONDS * 4))
  local remaining
  while (( attempts > 0 )); do
    remaining=$("$PROBE" exact-pids "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP" 2>/dev/null) || return 1
    if [[ -z "$remaining" ]]; then
      stable_empty_polls=$((stable_empty_polls + 1))
      (( stable_empty_polls >= required_stable_polls )) && return 0
    else
      stable_empty_polls=0
      for pid in "${(@f)remaining}"; do
        [[ "$pid" == <-> ]] || return 1
        TRACKED_PIDS+=("$pid")
        terminate_verified_candidate_pid "$pid" || return 1
      done
    fi
    /bin/sleep 0.25
    attempts=$((attempts - 1))
  done
  return 1
}

terminate_verified_candidate_pid() {
  local pid="$1"
  /bin/kill -0 "$pid" 2>/dev/null || return 0

  if ! "$PROBE" identity "$pid" "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP" >/dev/null 2>&1; then
    return 0
  fi
  "$PROBE" terminate "$pid" "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP" >/dev/null 2>&1 || true
  wait_for_exit "$pid" 20 && return 0

  if ! "$PROBE" identity "$pid" "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP" >/dev/null 2>&1; then
    return 0
  fi
  /bin/kill -TERM "$pid" 2>/dev/null || true
  wait_for_exit "$pid" 20 && return 0

  if ! "$PROBE" identity "$pid" "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP" >/dev/null 2>&1; then
    return 0
  fi
  /bin/kill -KILL "$pid" 2>/dev/null || true
  wait_for_exit "$pid" 20
}

start_lifecycle_logger() {
  /usr/bin/log stream --style compact --level info \
    --predicate "subsystem == 'com.local.privatebar' AND category == 'lifecycle'" \
    >"$LIFECYCLE_LOG" 2>"$WORK_ROOT/lifecycle-log.stderr" &
  LOGGER_PID=$!
  /bin/sleep 0.5
  /bin/kill -0 "$LOGGER_PID" 2>/dev/null
}

logger_is_exact_child() {
  [[ -n "$LOGGER_PID" && "$LOGGER_PID" == <-> ]] || return 1
  local parent command
  parent=$(/bin/ps -p "$LOGGER_PID" -o ppid= 2>/dev/null | /usr/bin/awk '{$1=$1; print}') || return 1
  command=$(/bin/ps -p "$LOGGER_PID" -o command= 2>/dev/null | /usr/bin/awk '{$1=$1; print}') || return 1
  [[ "$parent" == "$$" && "$command" == "/usr/bin/log stream --style compact --level info "* ]]
}

stop_lifecycle_logger() {
  [[ -n "$LOGGER_PID" ]] || return 0
  /bin/kill -0 "$LOGGER_PID" 2>/dev/null || return 0
  logger_is_exact_child || return 1
  /bin/kill -TERM "$LOGGER_PID" 2>/dev/null || true
  wait_for_exit "$LOGGER_PID" 20 || {
    logger_is_exact_child || return 0
    /bin/kill -KILL "$LOGGER_PID" 2>/dev/null || true
    wait_for_exit "$LOGGER_PID" 20
  }
}

marker_count() {
  local marker="$1"
  [[ -n "$CANDIDATE_PID" && -f "$LIFECYCLE_LOG" ]] || { print 0; return; }
  /usr/bin/awk \
    -v process="PrivateBar[$CANDIDATE_PID:" \
    -v marker="PRIVATEBAR_LIFECYCLE $marker" \
    'index($0, process) && index($0, marker) { count++ } END { print count + 0 }' \
    "$LIFECYCLE_LOG"
}

wait_for_single_marker() {
  local marker="$1"
  local attempts=$((TIMEOUT_SECONDS * 4))
  while (( attempts > 0 )); do
    /bin/kill -0 "$LOGGER_PID" 2>/dev/null || return 1
    local count=$(marker_count "$marker")
    [[ "$count" == "1" ]] && return 0
    (( count > 1 )) && return 1
    /bin/sleep 0.25
    attempts=$((attempts - 1))
  done
  return 1
}

observed_socket_count() {
  local pid="$1"
  local output_file="$WORK_ROOT/lsof.stdout"
  local error_file="$WORK_ROOT/lsof.stderr"
  : >"$output_file"
  : >"$error_file"

  local status=0
  if /usr/sbin/lsof -nP -a -p "$pid" -iTCP -iUDP >"$output_file" 2>"$error_file"; then
    status=0
  else
    status=$?
  fi

  "$PROBE" identity "$pid" "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP" >/dev/null 2>&1 || return 1
  if (( status == 0 )) && [[ ! -s "$error_file" ]]; then
    /usr/bin/awk 'NR > 1 && NF > 0 { count++ } END { print count + 0 }' "$output_file"
    return 0
  fi
  if (( status == 1 )) && [[ ! -s "$output_file" && ! -s "$error_file" ]]; then
    print 0
    return 0
  fi
  return 1
}

verify_integrity() {
  [[ "$GLOBAL_PREF_BEFORE" == "$GLOBAL_PREF_AFTER" ]] || INTEGRITY_FAILURES+=("global-preference")
  [[ "$GLOBAL_PREF_AFTER" == "$GLOBAL_PREF_STABLE" ]] || INTEGRITY_FAILURES+=("global-preference-stability")
  [[ "$SANDBOX_PREF_BEFORE" == "$SANDBOX_PREF_AFTER" ]] || INTEGRITY_FAILURES+=("sandbox-preference")
  [[ "$SANDBOX_PREF_AFTER" == "$SANDBOX_PREF_STABLE" ]] || INTEGRITY_FAILURES+=("sandbox-preference-stability")
  [[ "$CONTAINER_DATA_BEFORE" == "$CONTAINER_DATA_AFTER" ]] || INTEGRITY_FAILURES+=("container-user-data")
  [[ "$CONTAINER_DATA_AFTER" == "$CONTAINER_DATA_STABLE" ]] || INTEGRITY_FAILURES+=("container-user-data-stability")
  [[ "$APP_SUPPORT_BEFORE" == "$APP_SUPPORT_AFTER" ]] || INTEGRITY_FAILURES+=("application-support")
  [[ "$APP_SUPPORT_AFTER" == "$APP_SUPPORT_STABLE" ]] || INTEGRITY_FAILURES+=("application-support-stability")
  [[ "$CRASHES_BEFORE" == "$CRASHES_AFTER" ]] || INTEGRITY_FAILURES+=("crash-report-set")
  [[ "$CRASHES_AFTER" == "$CRASHES_STABLE" ]] || INTEGRITY_FAILURES+=("crash-report-stability")
  [[ "$EXECUTABLE_BEFORE" == "$EXECUTABLE_AFTER" ]] || INTEGRITY_FAILURES+=("candidate-executable")
  [[ "$EXECUTABLE_AFTER" == "$EXECUTABLE_STABLE" ]] || INTEGRITY_FAILURES+=("candidate-executable-stability")
  [[ "$CANDIDATE_BUNDLE_BEFORE" == "$CANDIDATE_BUNDLE_AFTER" ]] || INTEGRITY_FAILURES+=("candidate-bundle")
  [[ "$CANDIDATE_BUNDLE_AFTER" == "$CANDIDATE_BUNDLE_STABLE" ]] || INTEGRITY_FAILURES+=("candidate-bundle-stability")
  /usr/bin/codesign --verify --deep --strict --verbose=2 "$CANDIDATE_APP" >/dev/null 2>&1 || INTEGRITY_FAILURES+=("candidate-signature")

  [[ "$CONTAINER_BEFORE" == "$CONTAINER_AFTER" ]] || INTEGRITY_FAILURES+=("container-topology")
  [[ "$CONTAINER_AFTER" == "$CONTAINER_STABLE" ]] || INTEGRITY_FAILURES+=("container-topology-stability")

  (( ${#INTEGRITY_FAILURES} == 0 ))
}

print_snapshot_evidence() {
  [[ "$SNAPSHOT_READY" == "yes" && "$AFTER_SNAPSHOT_READY" == "yes" ]] || return 0
  print "  global_pref_before=$GLOBAL_PREF_BEFORE"
  print "  global_pref_after=$GLOBAL_PREF_AFTER"
  print "  sandbox_pref_before=$SANDBOX_PREF_BEFORE"
  print "  sandbox_pref_after=$SANDBOX_PREF_AFTER"
  print "  container_before=$CONTAINER_BEFORE"
  print "  container_after=$CONTAINER_AFTER"
  print "  container_user_data_before=$CONTAINER_DATA_BEFORE"
  print "  container_user_data_after=$CONTAINER_DATA_AFTER"
  print "  app_support_before=$APP_SUPPORT_BEFORE"
  print "  app_support_after=$APP_SUPPORT_AFTER"
  print "  crash_set_before=$CRASHES_BEFORE"
  print "  crash_set_after=$CRASHES_AFTER"
  print "  candidate_bundle_before=$CANDIDATE_BUNDLE_BEFORE"
  print "  candidate_bundle_after=$CANDIDATE_BUNDLE_AFTER"
  if [[ "$STABLE_SNAPSHOT_READY" == "yes" ]]; then
    print "  global_pref_stable=$GLOBAL_PREF_STABLE"
    print "  sandbox_pref_stable=$SANDBOX_PREF_STABLE"
    print "  container_stable=$CONTAINER_STABLE"
    print "  container_user_data_stable=$CONTAINER_DATA_STABLE"
    print "  app_support_stable=$APP_SUPPORT_STABLE"
    print "  crash_set_stable=$CRASHES_STABLE"
    print "  candidate_bundle_stable=$CANDIDATE_BUNDLE_STABLE"
  fi
}

finalize() {
  local original_status=$?
  [[ "$FINALIZED" == "no" ]] || return
  FINALIZED="yes"
  trap - EXIT INT TERM HUP
  set +e

  local final_status=$original_status
  [[ -n "$PRIMARY_FAILURE" || original_status -eq 0 ]] || PRIMARY_FAILURE="unexpected harness command failure"

  terminate_exact_candidates
  local termination_status=$?
  (( termination_status == 0 )) || {
    PRIMARY_FAILURE="${PRIMARY_FAILURE:+$PRIMARY_FAILURE; }exact temporary candidate cleanup could not be proven"
    final_status=1
  }

  stop_lifecycle_logger
  local logger_status=$?
  (( logger_status == 0 )) || {
    PRIMARY_FAILURE="${PRIMARY_FAILURE:+$PRIMARY_FAILURE; }lifecycle logger cleanup failed"
    final_status=1
  }

  if [[ "$SNAPSHOT_READY" == "yes" ]]; then
    /bin/sleep 2
    capture_after_snapshot
    if (( $? != 0 )); then
      PRIMARY_FAILURE="${PRIMARY_FAILURE:+$PRIMARY_FAILURE; }after-run integrity snapshot failed"
      final_status=1
    else
      /bin/sleep 2
      capture_stable_snapshot
      if (( $? != 0 )); then
        PRIMARY_FAILURE="${PRIMARY_FAILURE:+$PRIMARY_FAILURE; }stable integrity snapshot failed"
        final_status=1
      else
        verify_integrity
        if (( $? != 0 )); then
          final_status=1
        fi
      fi
    fi
  fi

  [[ -z "$PRIMARY_FAILURE" ]] || final_status=1

  local delegate_markers="NA"
  local did_finish_markers="NA"
  local menu_controller_markers="NA"
  local reopen_visible_markers="NA"
  local reopen_not_visible_markers="NA"
  if (( final_status == 0 )); then
    delegate_markers=$(marker_count bootstrap-delegate-assigned)
    did_finish_markers=$(marker_count application-did-finish)
    menu_controller_markers=$(marker_count menu-bar-controller-created)
    reopen_visible_markers=$(marker_count reopen-settings-visible)
    reopen_not_visible_markers=$(marker_count reopen-settings-not-visible)
    if [[ "$delegate_markers" != "1" || "$did_finish_markers" != "1" ||
          "$menu_controller_markers" != "1" || "$reopen_visible_markers" != "1" ||
          "$reopen_not_visible_markers" != "0" ]]; then
      PRIMARY_FAILURE="${PRIMARY_FAILURE:+$PRIMARY_FAILURE; }final lifecycle marker counts were not exact"
      final_status=1
    fi
  fi

  if [[ "$WORK_ROOT" != /private/tmp/privatebar-lifecycle-harness.* ||
        ! -d "$WORK_ROOT" || -L "$WORK_ROOT" ||
        "$(/usr/bin/stat -f '%u' "$WORK_ROOT" 2>/dev/null)" != "$(/usr/bin/id -u)" ]]; then
    PRIMARY_FAILURE="${PRIMARY_FAILURE:+$PRIMARY_FAILURE; }harness work-root cleanup boundary failed"
    final_status=1
  elif ! /bin/rm -rf -- "$WORK_ROOT" || [[ -e "$WORK_ROOT" || -L "$WORK_ROOT" ]]; then
    PRIMARY_FAILURE="${PRIMARY_FAILURE:+$PRIMARY_FAILURE; }harness work-root cleanup failed"
    final_status=1
  fi

  if (( final_status == 0 )); then
    print "PrivateBar packaged lifecycle passed."
    print "  candidate=$CANDIDATE_APP"
    print "  candidate_pid=$CANDIDATE_PID"
    print "  visible_settings_windows=$VISIBLE_WINDOWS"
    print "  delegate_assigned_markers=$delegate_markers"
    print "  did_finish_launching_markers=$did_finish_markers"
    print "  menu_controller_markers=$menu_controller_markers"
    print "  reopen_visible_markers=$reopen_visible_markers"
    print "  executable_sha256=$EXECUTABLE_AFTER"
    print "  observed_tcp_udp_sockets=$OBSERVED_SOCKET_COUNT"
  else
    print -u2 "PrivateBar packaged lifecycle failed: ${PRIMARY_FAILURE:-integrity verification failed}"
    if (( ${#INTEGRITY_FAILURES} > 0 )); then
      print -u2 "PrivateBar integrity failures: ${(j:,:)INTEGRITY_FAILURES}"
    fi
  fi
  print_snapshot_evidence
  exit "$final_status"
}

handle_signal() {
  PRIMARY_FAILURE="harness interrupted"
  exit 130
}

trap finalize EXIT
trap handle_signal INT TERM HUP

[[ $# -eq 1 && -n "$CANDIDATE_INPUT" ]] || fail "usage: $0 /private/tmp/privatebar-lifecycle.XXXXXX/PrivateBar.app"
[[ -n "$EXPECTED_GLOBAL_PREF_SHA256" && "$EXPECTED_GLOBAL_PREF_SHA256" =~ '^[0-9a-f]{64}$' ]] ||
  fail "PRIVATEBAR_REQUIRED_GLOBAL_PREF_SHA256 must supply the immutable preference baseline"
[[ "$CANDIDATE_INPUT" == /* ]] || fail "candidate path must be absolute"
[[ -d "$CANDIDATE_INPUT" && ! -L "$CANDIDATE_INPUT" ]] || fail "candidate must be a real app bundle, not a symlink"

CANDIDATE_APP=$(canonical_path "$CANDIDATE_INPUT")
local_candidate_root="${CANDIDATE_APP:h}"
[[ "${local_candidate_root:h}" == "/private/tmp" && "${local_candidate_root:t}" == privatebar-lifecycle.* && "${CANDIDATE_APP:t}" == "PrivateBar.app" ]] ||
  fail "candidate must be supplied directly from a unique /tmp/privatebar-lifecycle.* directory"
root_owner=$(/usr/bin/stat -f '%u' "$local_candidate_root")
[[ "$root_owner" == "$(/usr/bin/id -u)" ]] || fail "candidate temporary root is not owned by the current user"
root_mode=$(/usr/bin/stat -f '%OLp' "$local_candidate_root")
[[ "$root_mode" == "700" ]] || fail "candidate temporary root must be owner-only"

internal_symlink=$(/usr/bin/find "$CANDIDATE_APP" -type l -print -quit 2>/dev/null) || fail "candidate symlink inspection failed"
[[ -z "$internal_symlink" ]] || fail "candidate bundle contains an internal symlink"

CANDIDATE_INFO="$CANDIDATE_APP/Contents/Info.plist"
CANDIDATE_EXECUTABLE=$(canonical_path "$CANDIDATE_APP/Contents/MacOS/PrivateBar")
[[ "$CANDIDATE_EXECUTABLE" == "$CANDIDATE_APP/Contents/MacOS/PrivateBar" ]] || fail "candidate executable resolves outside the supplied bundle"
[[ -f "$CANDIDATE_INFO" && -f "$CANDIDATE_EXECUTABLE" && -x "$CANDIDATE_EXECUTABLE" ]] || fail "candidate bundle layout is invalid"

bundle_identifier=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$CANDIDATE_INFO" 2>/dev/null || true)
[[ "$bundle_identifier" == "com.local.privatebar" ]] || fail "unexpected candidate bundle identifier"
candidate_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$CANDIDATE_INFO" 2>/dev/null || true)
candidate_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$CANDIDATE_INFO" 2>/dev/null || true)
expected_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$SOURCE_ROOT/Config/Info.plist")
expected_build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$SOURCE_ROOT/Config/Info.plist")
[[ "$candidate_version" == "$expected_version" && "$candidate_build" == "$expected_build" ]] || fail "candidate version/build does not match frozen source metadata"
/usr/bin/codesign --verify --deep --strict --verbose=2 "$CANDIDATE_APP" >/dev/null 2>&1 || fail "candidate signature is not strict-valid"
[[ -x /usr/sbin/lsof ]] || fail "exact-PID socket inspection is unavailable"

source "$SOURCE_ROOT/scripts/resolve-xcode.sh"
resolve_privatebar_developer_dir
/usr/bin/xcrun swiftc \
  -framework AppKit \
  -framework CoreGraphics \
  "$SOURCE_ROOT/scripts/privatebar-lifecycle-probe.swift" \
  -o "$PROBE"

"$PROBE" assert-none >/dev/null || fail "a com.local.privatebar application is already running; no process was terminated"
capture_before_snapshot || fail "before-run preference/container integrity snapshot failed"
if [[ -n "$EXPECTED_GLOBAL_PREF_SHA256" ]]; then
  [[ "$EXPECTED_GLOBAL_PREF_SHA256" =~ '^[0-9a-f]{64}$' ]] || fail "invalid required global preference digest"
  [[ "$GLOBAL_PREF_BEFORE" == "$EXPECTED_GLOBAL_PREF_SHA256" ]] || fail "immutable global preference baseline did not match"
fi
unset PRIVATEBAR_REQUIRED_GLOBAL_PREF_SHA256
start_lifecycle_logger || fail "bounded lifecycle logger could not start"
CLEANUP_ARMED="yes"

if ! CANDIDATE_PID=$("$PROBE" launch "$CANDIDATE_APP" \
  --privatebar-lifecycle-check \
  -ApplePersistenceIgnoreState YES \
  -didCompleteOnboarding YES \
  -showSettingsOnLaunch NO \
  -autoCollapse NO \
  -hoverToExpand NO \
  -alwaysHidden NO \
  -separatorsHidden NO \
  -useFullMenuBar NO \
  -tickerEnabled NO \
  -showTimerWhenIdle NO \
  -launchAtLogin NO 2>"$WORK_ROOT/launch.stderr"); then
  fail "Launch Services cold start did not return a candidate PID"
fi
[[ "$CANDIDATE_PID" == <-> ]] || fail "Launch Services cold start returned an invalid PID"
TRACKED_PIDS+=("$CANDIDATE_PID")
"$PROBE" assert-sole "$CANDIDATE_PID" "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP" >/dev/null || fail "cold-started process was not the sole exact candidate"

wait_for_single_marker "bootstrap-delegate-assigned" || fail "delegate-assigned lifecycle receipt was not observed exactly once"
wait_for_single_marker "application-did-finish" || fail "applicationDidFinishLaunching receipt was not observed exactly once"
wait_for_single_marker "menu-bar-controller-created" || fail "MenuBarController creation receipt was not observed exactly once"
[[ "$(marker_count reopen-settings-visible)" == "0" && "$(marker_count reopen-settings-not-visible)" == "0" ]] || fail "cold launch emitted a reopen Settings receipt"

initial_windows=$("$PROBE" windows "$CANDIDATE_PID" "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP") || fail "cold-launch window inspection failed"
[[ "$initial_windows" == "0" ]] || fail "cold launch unexpectedly presented a Settings-sized window"

OBSERVED_SOCKET_COUNT=$(observed_socket_count "$CANDIDATE_PID") || fail "exact-PID TCP/UDP socket inspection failed"
[[ "$OBSERVED_SOCKET_COUNT" == "0" ]] || fail "candidate opened a TCP or UDP socket"

if ! REOPEN_PID=$("$PROBE" open "$CANDIDATE_APP" 2>"$WORK_ROOT/reopen.stderr"); then
  fail "second Launch Services open failed"
fi
[[ "$REOPEN_PID" == <-> ]] && TRACKED_PIDS+=("$REOPEN_PID")
[[ "$REOPEN_PID" == "$CANDIDATE_PID" ]] || fail "second Launch Services open did not reach the original PID"
"$PROBE" assert-sole "$CANDIDATE_PID" "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP" >/dev/null || fail "reopened process was not the sole exact candidate"

wait_for_single_marker "reopen-settings-visible" || fail "second Launch Services open did not produce one visible Settings receipt"
[[ "$(marker_count reopen-settings-not-visible)" == "0" ]] || fail "reopen reported a non-visible Settings window"

VISIBLE_WINDOWS=$("$PROBE" windows "$CANDIDATE_PID" "$CANDIDATE_EXECUTABLE" "$CANDIDATE_APP") || fail "reopen window inspection failed"
[[ "$VISIBLE_WINDOWS" == "1" ]] || fail "reopen did not produce exactly one on-screen Settings-sized window"

OBSERVED_SOCKET_COUNT=$(observed_socket_count "$CANDIDATE_PID") || fail "post-reopen exact-PID TCP/UDP socket inspection failed"
[[ "$OBSERVED_SOCKET_COUNT" == "0" ]] || fail "candidate opened a TCP or UDP socket after reopen"

exit 0
