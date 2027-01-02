#!/usr/bin/env bash
# Smoke for the optional project_check / project_install functions of scripts/install-deps.sh
# (process doc §2.18, ADR 0019), with stubbed tools: nothing is installed.
#
# Only the template's copy is run: the `posture` gate holds this repo's copy identical outside
# the project block. Each fixture runs under /bin/bash, which is 3.2 on macOS.
#
# Usage: scripts/install-deps-assert.sh   (no arguments; own temp tree)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_ROOT/template/scripts/install-deps.sh"
SUCCESS="All dependencies present."
NOT_READY="The project's own check (project_check, in this script's project block) did not pass."

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK/home" STUB_BIN="$WORK/bin" CALLS="$WORK/calls"
mkdir -p "$HOME" "$STUB_BIN"
export PATH="$STUB_BIN:$PATH"

stub() {  # stub <command>, body on stdin
  { echo '#!/usr/bin/env bash'; cat; } > "$STUB_BIN/$1"
  chmod +x "$STUB_BIN/$1"
}
for tool in git jq claude; do stub "$tool" <<<'exit 0'; done
stub uname <<<'echo Linux'
stub sudo <<<'exec "$@"'
# `apt-get install` provides the fixture's missing tool.
stub apt-get <<'EOS'
case " $* " in
  *" install "*)
    echo apt-install >> "$CALLS"
    printf '#!/bin/sh\n' > "$STUB_BIN/cdd-fake-tool"
    chmod +x "$STUB_BIN/cdd-fake-tool" ;;
esac
EOS

# Project-block lines, built on two more stubs: log-call, and fixed (true once ~/fixed exists).
stub log-call <<'EOS'
echo "$1" >> "$CALLS"
EOS
stub fixed <<'EOS'
[ -e "$HOME/fixed" ]
EOS
CHECK_OK='project_check() { log-call check; }'
CHECK_BAD='project_check() { log-call check; return 1; }'
CHECK_FIXABLE='project_check() { log-call check; fixed; }'
INSTALL_OK='project_install() { log-call install; touch ~/fixed; }'
# Fixes the environment yet fails, so a re-check would pass: the failure alone must stop it.
INSTALL_BAD='project_install() { log-call install; touch ~/fixed; return 1; }'
FAKE_TOOL='PROJECT_TOOLS+=("cdd-fake-tool|cdd-fake-pkg|-|by hand")'

# run <args> <block line>...: run a fixture whose project block ends with these lines; sets
# RC, OUT, ERR and LOG (the calls, space-separated).
run() {
  local args="$1" fixture="$WORK/install-deps.sh"
  shift
  : > "$CALLS"
  rm -f "$HOME/fixed" "$STUB_BIN/cdd-fake-tool"
  printf '%s\n' "$@" > "$WORK/block"
  while IFS= read -r line; do
    [[ "$line" != "# --- project tools END ---" ]] || cat "$WORK/block"
    printf '%s\n' "$line"
  done < "$SCRIPT" > "$fixture"
  RC=0
  # shellcheck disable=SC2086  # $args is empty or one flag
  /bin/bash "$fixture" $args > "$WORK/out" 2> "$WORK/err" || RC=$?
  OUT="$(cat "$WORK/out")"
  ERR="$(cat "$WORK/err")"
  LOG="$(tr '\n' ' ' < "$CALLS")"
  LOG="${LOG% }"
}

# expect_ok <label> <calls>: exit 0, only the success line, those calls in order.
expect_ok() {
  [[ $RC -eq 0 ]] || fail "$1: exit $RC, expected 0 (stderr: $ERR)"
  [[ "$OUT" == "$SUCCESS" ]] || fail "$1: stdout '$OUT', expected only '$SUCCESS'"
  [[ -z "$ERR" ]] || fail "$1: unexpected stderr '$ERR'"
  [[ "$LOG" == "$2" ]] || fail "$1: calls '$LOG', expected '$2'"
  pass "$1"
}

# expect_not_ready <label> <calls>: exit 1, the stderr line, no success line, those calls.
expect_not_ready() {
  [[ $RC -eq 1 ]] || fail "$1: exit $RC, expected 1"
  [[ "$OUT" != *"$SUCCESS"* ]] || fail "$1: printed '$SUCCESS'"
  [[ "$ERR" == "$NOT_READY" ]] || fail "$1: stderr '$ERR', expected '$NOT_READY'"
  [[ "$LOG" == "$2" ]] || fail "$1: calls '$LOG', expected '$2'"
  pass "$1"
}

run ""        ""
expect_ok "neither function defined" ""
run "--check" ""
expect_ok "neither function defined, --check" ""

run ""        "$CHECK_OK" "$INSTALL_OK"
expect_ok "check passes: project_install not called" "check"
run "--check" "$CHECK_OK" "$INSTALL_OK"
expect_ok "check passes, --check" "check"

run "--check" "$CHECK_FIXABLE" "$INSTALL_OK"
expect_not_ready "check fails under --check: project_install not called" "check"

run ""        "$CHECK_FIXABLE" "$INSTALL_OK"
expect_ok "check fails, project_install fixes it" "check install check"

run ""        "$CHECK_BAD"
expect_not_ready "check fails, no project_install" "check"

run ""        "$CHECK_FIXABLE" "$INSTALL_BAD"
expect_not_ready "project_install fails: no re-check" "check install"
run ""        "$CHECK_BAD" "$INSTALL_OK"
expect_not_ready "the re-check still fails" "check install check"

# A missing tool is installed first; this run also prints what it installs.
run ""        "$FAKE_TOOL" "$CHECK_OK"
[[ $RC -eq 0 && "$OUT" == *"$SUCCESS" && "$LOG" == "apt-install check" ]] \
  || fail "tool installed first, check passes: exit $RC, stdout '$OUT', calls '$LOG'"
pass "tool installed first, then the check passes"
run ""        "$FAKE_TOOL" "$CHECK_BAD"
expect_not_ready "tool installed first, then the check fails" "apt-install check"

run "--check" "$FAKE_TOOL" "$CHECK_OK"
[[ $RC -eq 1 && "$OUT" == "missing: cdd-fake-tool (by hand: by hand)" && -z "$LOG" ]] \
  || fail "tool missing under --check: exit $RC, stdout '$OUT', calls '$LOG'"
pass "tool missing under --check: project_check not called"
