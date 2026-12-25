#!/usr/bin/env bash
# Smoke for cdd-retrofit-at-stop (process doc §2.8, §2.20; ADR 0048) and the stops file.
#
# Against a stand-in CDD repo with two upgrade stops, a stub `claude` and throwaway
# targets, it asserts:
#   - the oldest stop the target's baseline is not past is opened, detached, and claude
#     runs there on `/cdd-retrofit <absolute target>` as one argument
#   - a clean checkout at the stop is reused wherever it is; one with changes stops the
#     command and is left alone; ignored files do not count as changes
#   - the removal command is printed, works, and is never run by the helper
#   - no stop pending, an unusable baseline, or the wrong place to run from: one line,
#     nothing created, nothing launched
#   - a missing `claude` stops it (exit 4) before any checkout exists; usage errors exit 2
#   - `claude` stays shadowable by a function, runs without CLAUDE_CODE_CHILD_SESSION, and
#     the caller's directory does not change
#   - this repo's real stops file is well-formed, and /cdd-retrofit points at it and at the
#     helper. Format only: CI's shallow clone does not hold the stops' history.
#
# Usage: scripts/retrofit-at-stop-assert.sh   (no arguments; own temp tree)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="$REPO_ROOT/tools/cdd-worktree.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

# The caller may itself run inside Claude Code; only the check that sets it sees it.
unset CLAUDE_CODE_CHILD_SESSION

# Physical path: git reports worktrees that way, and macOS's temp dir is a symlink.
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

export HOME="$WORK/home"
export GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_GLOBAL="$WORK/gitconfig"
mkdir -p "$HOME" "$WORK/bin"
cat > "$GIT_CONFIG_GLOBAL" <<'EOF'
[user]
	name = CDD Smoke
	email = smoke@example.com
[init]
	defaultBranch = main
[commit]
	gpgsign = false
EOF

export CLAUDE_STUB_LOG="$WORK/claude.log"
cat > "$WORK/bin/claude" <<'EOF'
#!/usr/bin/env bash
printf 'cwd=%s argc=%s arg=%s child=%s\n' "$PWD" "$#" "$1" "${CLAUDE_CODE_CHILD_SESSION:-}" >> "$CLAUDE_STUB_LOG"
EOF
chmod +x "$WORK/bin/claude"
export PATH="$WORK/bin:$PATH"

# The stand-in CDD repo: before -> stop 1 -> between -> stop 2 -> tip (the stops file).
CDD="$WORK/cdd"
git init -q "$CDD"
commit() { git -C "$CDD" commit -q --allow-empty -m "$1"; git -C "$CDD" rev-parse HEAD; }
echo '*.local' > "$CDD/.gitignore"
git -C "$CDD" add .gitignore
BEFORE="$(commit before)"
STOP1="$(commit stop1)"
BETWEEN="$(commit between)"
STOP2="$(commit stop2)"
mkdir -p "$CDD/tools"
printf '# stops\n\n# retires a\n%s\n\n# retires b\n%s\n' "$STOP1" "$STOP2" > "$CDD/tools/upgrade-stops.txt"
git -C "$CDD" add tools/upgrade-stops.txt
commit tip >/dev/null
DIR1="$WORK/cdd-stop-${STOP1:0:7}"
DIR2="$WORK/cdd-stop-${STOP2:0:7}"

# target <name> [<baseline>]: a project directory with that baseline, or none.
target() {
  mkdir -p "$WORK/$1/.claude"
  [[ $# -lt 2 ]] || printf '%s\n' "$2" > "$WORK/$1/.claude/cdd-baseline"
}

# run <cwd> <args...>: run the command from <cwd>, setting OUT (both streams), RC and LOG
# (what claude was launched with). The caller's directory must survive every run.
run() {
  local cwd="$1"
  shift
  : > "$CLAUDE_STUB_LOG"
  RC=0
  # shellcheck disable=SC2016  # expanded by the inner bash
  OUT="$(cd "$cwd" && bash --norc --noprofile -c '
    source "$1"; shift
    before="$PWD"; rc=0
    cdd-retrofit-at-stop "$@" || rc=$?
    [[ "$PWD" == "$before" ]] || echo "CALLER CWD CHANGED to $PWD"
    exit "$rc"' _ "$HELPER" "$@" </dev/null 2>&1)" || RC=$?
  LOG="$(cat "$CLAUDE_STUB_LOG")"
  [[ "$OUT" != *"CALLER CWD CHANGED"* ]] || fail "$OUT"
}

worktrees() { git -C "$CDD" worktree list | wc -l | tr -d ' '; }

launched() {  # launched <checkout> <target>
  [[ $RC -eq 0 ]] || fail "expected exit 0, got $RC: $OUT"
  [[ "$LOG" == "cwd=$1 argc=1 arg=/cdd-retrofit $2 child=" ]] \
    || fail "expected claude in $1 on '/cdd-retrofit $2'; got: ${LOG:-no launch}; output: $OUT"
}

refused() {  # refused <exit code> <text the one line holds>: no launch, no new worktree
  [[ $RC -eq $1 ]] || fail "expected exit $1, got $RC: $OUT"
  [[ "$OUT" == *"$2"* ]] || fail "expected a line holding '$2', got: $OUT"
  [[ "$(wc -l <<<"$OUT" | tr -d ' ')" == 1 ]] || fail "expected one line, got: $OUT"
  [[ -z "$LOG" ]] || fail "claude must not be launched; got: $LOG"
  [[ "$(worktrees)" == "$COUNT" ]] || fail "a worktree was created: $OUT"
}

# 1. Nothing to open, or nowhere to open it from. No checkout exists yet, so a stray one
#    cannot hide behind a reused one.
COUNT="$(worktrees)"
target past "$STOP2"
target nobaseline
target unknown unknown
target foreign 0123456789012345678901234567890123456789
target branchname main
run "$CDD" "$WORK/past";       refused 0 "past every upgrade stop"
run "$CDD" "$WORK/nobaseline"; refused 1 "$WORK/nobaseline"
run "$CDD" "$WORK/unknown";    refused 1 "'unknown'"
run "$CDD" "$WORK/foreign";    refused 1 "'0123456789012345678901234567890123456789'"
run "$CDD" "$WORK/branchname"; refused 1 "'main'"
run "$CDD" "$WORK/missing";    refused 1 "$WORK/missing"
pass "no pending stop, or an unusable baseline: one line, nothing created"

target old "$BEFORE"
git init -q "$WORK/other"
run "$WORK/other" "$WORK/old"; refused 1 "main checkout"
run "$WORK" "$WORK/old";       refused 1 "main checkout"
git -C "$CDD" worktree add -q -b linked "$WORK/linked"
COUNT="$(worktrees)"
run "$WORK/linked" "$WORK/old"; refused 1 "main checkout"
pass "refused outside the CDD main checkout"

run "$CDD" --help;    refused 0 "usage: cdd-retrofit-at-stop <target>"
run "$CDD";           refused 2 "usage:"
run "$CDD" --bogus;   refused 2 "usage:"
run "$CDD" a b;       refused 2 "usage:"
pass "help and usage errors"

NOCLAUDE_BIN="$WORK/noclaude-bin"
mkdir -p "$NOCLAUDE_BIN"
ln -sf "$BASH" "$NOCLAUDE_BIN/bash"
for t in git dirname basename cksum tr; do
  ln -sf "$(command -v "$t")" "$NOCLAUDE_BIN/$t"
done
FULL_PATH="$PATH"
PATH="$NOCLAUDE_BIN"
hash -r
rc=0
# shellcheck disable=SC2016  # expanded by the inner bash
out="$(cd "$CDD" && bash --norc --noprofile -c 'source "$1"; cdd-retrofit-at-stop "$2"' _ "$HELPER" "$WORK/old" 2>&1)" || rc=$?
PATH="$FULL_PATH"
hash -r
{ [[ $rc -eq 4 && "$out" == *"claude is required"* ]] && [[ "$(worktrees)" == "$COUNT" ]]; } \
  || fail "a missing claude must exit 4 before any checkout exists (exit $rc): $out"
pass "a missing claude stops it first"

# 2. Which stop: the oldest one not passed; a baseline equal to a stop is past it.
run "$CDD" "$WORK/old"
launched "$DIR1" "$WORK/old"
[[ "$(git -C "$DIR1" rev-parse HEAD)" == "$STOP1" ]] || fail "$DIR1 is not at the older stop"
! git -C "$DIR1" symbolic-ref -q HEAD >/dev/null || fail "$DIR1 is not detached"
pass "behind both stops: the older one is opened, detached"

target mid "$BETWEEN"
run "$CDD" "$WORK/mid"
launched "$DIR2" "$WORK/mid"
[[ "$(git -C "$DIR2" rev-parse HEAD)" == "$STOP2" ]] || fail "$DIR2 is not at the newer stop"
target atstop "$STOP1"
run "$CDD" "$WORK/atstop"
launched "$DIR2" "$WORK/atstop"
pass "past the older stop, or exactly at it: the newer one is opened"

# 3. Reuse, and how the target reaches claude.
COUNT="$(worktrees)"
target "with space" "$BEFORE"
run "$CDD" ../old
launched "$DIR1" "$WORK/old"
run "$CDD" "$WORK/with space"
launched "$DIR1" "$WORK/with space"
[[ "$(worktrees)" == "$COUNT" ]] || fail "a second run did not reuse the checkout"
pass "the checkout is reused; a relative target and one with a space arrive as one absolute path"

echo x > "$DIR1/settings.local"
run "$CDD" "$WORK/old"
launched "$DIR1" "$WORK/old"
echo x > "$DIR1/untracked"
run "$CDD" "$WORK/old"
refused 1 "$DIR1"
[[ -f "$DIR1/untracked" ]] || fail "the dirty checkout was cleaned"
rm "$DIR1/untracked"
pass "a dirty checkout stops the command and is left alone; an ignored file does not count"

# 4. The printed removal command works, and is the only thing that removes the checkout.
run "$CDD" "$WORK/old"
[[ -d "$DIR1" ]] || fail "the helper removed the checkout itself"
removal="$(grep -E '^ *git -C .* worktree remove ' <<<"$OUT")" || fail "no removal command printed: $OUT"
eval "$removal" || fail "the printed removal command failed: $removal"
[[ ! -e "$DIR1" ]] || fail "the printed removal command left $DIR1"
pass "the printed removal command removes the checkout"

git -C "$CDD" worktree add -q --detach "$WORK/elsewhere" "$STOP1"
run "$CDD" "$WORK/old"
launched "$WORK/elsewhere" "$WORK/old"
[[ ! -e "$DIR1" ]] || fail "a checkout at the stop under another path was not reused"
pass "a checkout at the stop is reused wherever it is"

# 5. The launch: a shell function takes it (cdd-dash wraps claude in one), without
#    CLAUDE_CODE_CHILD_SESSION, which the caller keeps.
# shellcheck disable=SC2016  # expanded by the inner bash
out="$(cd "$CDD" && CLAUDE_CODE_CHILD_SESSION=1 bash --norc --noprofile -c '
  claude() { echo "shadow $* child=${CLAUDE_CODE_CHILD_SESSION:-}"; }
  source "$1"; cdd-retrofit-at-stop "$2"; echo "caller=$CLAUDE_CODE_CHILD_SESSION"' _ "$HELPER" "$WORK/old" 2>&1)" \
  || fail "launch through a claude function failed: $out"
grep -qxF "shadow /cdd-retrofit $WORK/old child=" <<<"$out" || fail "a claude function did not take the launch cleanly: $out"
grep -qxF "caller=1" <<<"$out" || fail "the caller lost CLAUDE_CODE_CHILD_SESSION: $out"
pass "claude stays shadowable and runs without CLAUDE_CODE_CHILD_SESSION"

# shellcheck disable=SC2016  # expanded by the inner bash
features="$(bash --norc --noprofile -c 'source "$1"; cdd-worktree-features' _ "$HELPER")"
grep -qxF retrofit-at-stop <<<"$features" || fail "cdd-worktree-features does not list retrofit-at-stop"
pass "cdd-worktree-features lists retrofit-at-stop"

# 6. This repo's own stops file and the command that reads it.
STOPS="$REPO_ROOT/tools/upgrade-stops.txt"
RETROFIT="$REPO_ROOT/.claude/commands/cdd-retrofit.md"
stops="$(grep -v -e '^$' -e '^#' "$STOPS")" || fail "$STOPS lists no stop"
while IFS= read -r stop; do
  [[ "$stop" =~ ^[0-9a-f]{40}$ ]] || fail "$STOPS: not a full lowercase SHA: '$stop'"
  ! grep -qF "${stop:0:7}" "$RETROFIT" || fail "/cdd-retrofit holds its own copy of stop $stop"
done <<<"$stops"
grep -qF 'tools/upgrade-stops.txt' "$RETROFIT" || fail "/cdd-retrofit does not name the stops file"
grep -qF 'cdd-retrofit-at-stop <target>' "$RETROFIT" || fail "/cdd-retrofit does not name the helper as the route"
# cdd-dash's old parser would read 0 stops, not unknown, if this lead came back (ADR 0048).
! grep -q '^\*\*Upgrade stops\.\*\*' "$RETROFIT" || fail "/cdd-retrofit has the lead line cdd-dash's old parser looks for"
pass "the stops file is well-formed, and /cdd-retrofit points at it and at the helper"
