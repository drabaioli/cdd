#!/usr/bin/env bash
# Smoke for the cdd-state record -> cdd-worktree launch seam: everything
# /cdd-next-step records on a task (its base branch, its lane) and everything
# cdd-worktree does with that record when it cuts the branch and picks the first
# prompt. One expensive fixture, so every reader of the record is asserted here.
#
# Against a local bare `origin` with a default (`main`) and a `develop` branch,
# it sources both helpers (tools/cdd-state.sh, tools/cdd-worktree.sh) in an
# isolated $HOME and asserts:
#   - `cdd-state seed <branch> --base <b>` records base_branch on the record
#   - `cdd-state seed <branch>` (no --base) records base_branch: null
#   - `cdd-state get base_branch` reads the value back, and prints nothing for a
#     null field or an absent record (advisory)
#   - `cdd-worktree <branch>` cuts the new branch from the recorded base
#     (develop), and falls back to the default branch when none was recorded —
#     with a stubbed `claude` guarding that the launch happens but nothing real runs
#   - `cdd-worktree` runs from a main worktree sitting on a non-default branch
#     (gitflow develop): the guard is "not a linked worktree", not "on the
#     default branch", so this must be admitted
#   - `cdd-worktree`'s FIRST PROMPT is chosen by a capability probe, not a version:
#     a worktree carrying .claude/commands/cdd-plan.md is launched on /cdd-plan as an
#     ordinary session (NOT in plan mode — the checkpoint is /cdd-plan's own approval
#     ask); one without it gets the pre-split prose prompt, in plan mode as before,
#     naming the handoff (that case is TRANSITIONAL(#181))
#   - the helper feature handshake (ADR 0044): a project whose .claude/cdd-helper-needs
#     names a feature the helper lacks gets exactly one stderr line naming `update` and
#     still launches (--no-launch stdout unchanged); a helper listing more, equal
#     lists, and no file print nothing; every name the template ships is one the
#     helper lists
#   - the small-change lane's routing marker: `cdd-state lane <branch> small` records
#     it (and `standard` records null), `cdd-worktree` launches /cdd-small-change only
#     when the marker AND the command file are both present, and every miss — no
#     marker, no command file, an older cdd-state that rejects `lane` outright —
#     degrades to /cdd-plan with the seeded record (base branch included) intact
#   - a missing `claude` stops `cdd-worktree` with exit 4, naming it, before any branch
#     or worktree is created (process doc §2.18), but a call with no branch still gets
#     the usage line and exit 1
#   - launch control: with no flag the launch goes to a shell-function `claude` when
#     one shadows the binary (cdd-dash relies on it); the launched command, default or
#     `--launch`, does not see CLAUDE_CODE_CHILD_SESSION while the caller keeps it;
#     `--no-launch` launches nothing,
#     needs no claude, leaves the shell in the worktree and ends stdout with
#     `worktree: <abs path>` / `next: <command>`; `--launch <cmd>` runs <cmd> with
#     exactly claude's arguments; a missing launcher stops with exit 4 before any
#     branch or worktree, and a flag misuse with exit 2
#
# Usage: scripts/worktree-launch-assert.sh
# Takes no arguments; provisions and tears down its own temp tree. Requires jq (a
# required tool: cdd-state stops without it).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER_WT="$REPO_ROOT/tools/cdd-worktree.sh"
HELPER_STATE="$REPO_ROOT/tools/cdd-state.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

[[ -f "$HELPER_WT" ]] || fail "helper not found: $HELPER_WT"
[[ -f "$HELPER_STATE" ]] || fail "helper not found: $HELPER_STATE"

# jq is required: without it the helpers stop, leaving nothing to test. A missing tool is
# a failure, never a skip (scripts/ci.sh).
command -v jq >/dev/null 2>&1 || fail "jq is required and not installed"

# The caller may itself run inside Claude Code; only the checks that set it see it.
unset CLAUDE_CODE_CHILD_SESSION

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Isolate from the caller's git identity / signing config; keep runs deterministic.
export GIT_CONFIG_SYSTEM=/dev/null
export GIT_CONFIG_GLOBAL="$WORK/gitconfig"
cat > "$GIT_CONFIG_GLOBAL" <<'EOF'
[user]
	name = CDD Smoke
	email = smoke@example.com
[init]
	defaultBranch = main
[commit]
	gpgsign = false
EOF

DEFAULT_BRANCH="main"
BASE_BRANCH="develop"
HOME_DIR="$WORK/home"

# Stub `claude` on PATH: cdd-worktree launches it last; it must run but do nothing.
mkdir -p "$WORK/bin"
export CLAUDE_STUB_LOG="$WORK/claude.log"
cat > "$WORK/bin/claude" <<'EOF'
#!/usr/bin/env bash
echo "claude $*" >> "$CLAUDE_STUB_LOG"
exit 0
EOF
chmod +x "$WORK/bin/claude"

# Stub `cdd-state` on PATH as an older helper (case 9d): it knows no subcommand used
# here, so it prints usage and fails. run_state below sources the real helper, whose
# function shadows it.
cat > "$WORK/bin/cdd-state" <<'EOF'
#!/usr/bin/env bash
echo "usage: cdd-state {seed|set|get|install}" >&2
exit 2
EOF
chmod +x "$WORK/bin/cdd-state"

# 1. Bare origin with a default branch and a develop branch cut from it. Each
#    branch carries a distinct file so we can tell which one a worktree was cut from.
git init --bare -q "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/seed" 2>/dev/null  # empty-repo warning is expected
(
  cd "$WORK/seed"
  echo "main" > main_only.txt
  git add main_only.txt
  git commit -q -m "seed main"
  git push -q -u origin "$DEFAULT_BRANCH"
  git switch -q -c "$BASE_BRANCH"
  echo "dev" > dev_only.txt
  git add dev_only.txt
  git commit -q -m "seed develop"
  git push -q -u origin "$BASE_BRANCH"
)

# The main worktree: a fresh clone (its git-dir == git-common-dir, so cdd-worktree's
# guard treats it as the main worktree). It checks out the default branch only.
git clone -q "$WORK/origin.git" "$WORK/machine"
REPO_NAME="$(basename "$WORK/machine")"
DIR="$HOME_DIR/.cdd/handoffs/$REPO_NAME"

# Run cdd-state in the main worktree with the isolated HOME. $1.. = the command.
run_state() {
  (
    cd "$WORK/machine"
    # shellcheck disable=SC2030,SC2031  # per-subshell HOME/PATH isolation is intended
    export HOME="$HOME_DIR" PATH="$WORK/bin:$PATH"
    # shellcheck source=/dev/null
    source "$HELPER_STATE"
    cdd-state "$@"
  )
}

# 2. seed --base records the field; seed without --base records null.
run_state seed feat_dev --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed --base failed"
[[ "$(jq -r '.base_branch' "$DIR/feat_dev.state.json")" == "$BASE_BRANCH" ]] \
  || fail "seed --base did not record base_branch=$BASE_BRANCH"
pass "seed --base records base_branch"

run_state seed feat_default >/dev/null 2>&1 || fail "seed without --base failed"
[[ "$(jq -r '.base_branch' "$DIR/feat_default.state.json")" == "null" ]] \
  || fail "seed without --base should record base_branch: null"
pass "seed without --base records base_branch: null"

# 3. cdd-state get reads the value (from the cwd-derived, current-branch record);
#    empty for null / absent record. Use a dedicated branch so it doesn't collide
#    with the cdd-worktree names below.
run_state seed feat_get --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed feat_get failed"
(cd "$WORK/machine" && git switch -q -c feat_get)
got="$(run_state get base_branch)"
[[ "$got" == "$BASE_BRANCH" ]] \
  || fail "cdd-state get base_branch did not read back $BASE_BRANCH (got '$got')"
pass "cdd-state get base_branch reads the recorded value"

(cd "$WORK/machine" && git switch -q "$DEFAULT_BRANCH")
got_none="$(run_state get base_branch)"
[[ -z "$got_none" ]] || fail "get on the default branch (no record) should print nothing, got '$got_none'"
pass "cdd-state get prints nothing when the field/record is absent"

# 4. cdd-worktree cuts the new branch from the recorded base (develop).
#    A handoff must exist beside the state record; the dir already exists from seed.
printf '# Task: feat_dev\n\nbody\n' > "$DIR/feat_dev.md"
printf '# Task: feat_default\n\nbody\n' > "$DIR/feat_default.md"

run_worktree() {
  (
    cd "$WORK/machine"
    # shellcheck disable=SC2030,SC2031  # per-subshell HOME/PATH isolation is intended
    export HOME="$HOME_DIR" PATH="$WORK/bin:$PATH"
    # shellcheck source=/dev/null
    source "$HELPER_WT"
    cdd-worktree "$@"
  )
}

: > "$CLAUDE_STUB_LOG"
run_worktree feat_dev >/dev/null 2>&1 || fail "cdd-worktree feat_dev failed"
WT_DEV="$WORK/${REPO_NAME}-feat_dev"
[[ -d "$WT_DEV" ]] || fail "cdd-worktree did not create the feat_dev worktree"
[[ -f "$WT_DEV/dev_only.txt" ]] \
  || fail "feat_dev was not cut from develop (dev_only.txt missing)"
[[ -s "$CLAUDE_STUB_LOG" ]] || fail "cdd-worktree must launch claude"
pass "cdd-worktree cuts the new branch from the recorded base (develop)"

# 5. No recorded base → falls back to the default branch (main).
: > "$CLAUDE_STUB_LOG"
run_worktree feat_default >/dev/null 2>&1 || fail "cdd-worktree feat_default failed"
WT_DEF="$WORK/${REPO_NAME}-feat_default"
[[ -d "$WT_DEF" ]] || fail "cdd-worktree did not create the feat_default worktree"
[[ -f "$WT_DEF/main_only.txt" ]] \
  || fail "feat_default should have been cut from the default branch (main_only.txt missing)"
[[ ! -f "$WT_DEF/dev_only.txt" ]] \
  || fail "feat_default (no recorded base) must not be cut from develop"
# TRANSITIONAL(#181): the pre-split prompt assertions below, through the "first prompt" pass.
grep -qF "and follow the Implementation prompt." "$CLAUDE_STUB_LOG" \
  || fail "a project without .claude/commands/cdd-plan.md must get the pre-split prose prompt. Log: $(cat "$CLAUDE_STUB_LOG")"
grep -qF "/cdd-plan" "$CLAUDE_STUB_LOG" \
  && fail "a project without .claude/commands/cdd-plan.md must not be launched on /cdd-plan"
grep -qF -- "--permission-mode plan" "$CLAUDE_STUB_LOG" \
  || fail "the pre-split seam keeps plan mode, which was its checkpoint"
pass "cdd-worktree falls back to the default branch when no base was recorded"
pass "first prompt: a non-retrofitted project gets the pre-split prose prompt"

# 6. Guard: cdd-worktree runs from the main worktree even when it sits on a
#    non-default branch (gitflow develop). The guard is "not a linked worktree"
#    (git-dir == git-common-dir), not "on the default branch", so this is
#    admitted — the branch-name guard it replaced would have rejected it here.
(cd "$WORK/machine" && git switch -q -c "$BASE_BRANCH" "origin/$BASE_BRANCH")
run_state seed feat_gitflow --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed feat_gitflow failed"
printf '# Task: feat_gitflow\n\nbody\n' > "$DIR/feat_gitflow.md"
: > "$CLAUDE_STUB_LOG"
run_worktree feat_gitflow >/dev/null 2>&1 \
  || fail "cdd-worktree must run from a main worktree on a non-default branch (gitflow)"
WT_GF="$WORK/${REPO_NAME}-feat_gitflow"
[[ -d "$WT_GF" ]] || fail "cdd-worktree did not create the feat_gitflow worktree"
[[ -s "$CLAUDE_STUB_LOG" ]] \
  || fail "cdd-worktree must launch claude from a non-default main worktree"
pass "cdd-worktree runs from a main worktree on a non-default branch (gitflow guard)"

# 7. First-prompt probe, retrofitted project: with .claude/commands/cdd-plan.md
#    committed on the base branch, the new worktree carries it and the helper must
#    launch Claude on /cdd-plan — as an ordinary session, not in plan mode: the
#    checkpoint is /cdd-plan's own approval ask. The probe reads the worktree it
#    just created — no marker, no recorded version.
(
  cd "$WORK/machine"
  mkdir -p .claude/commands
  printf 'Plan a task.

# Plan: <t>

## Summary
' > .claude/commands/cdd-plan.md
  git add .claude/commands/cdd-plan.md
  git commit -q -m "retrofit: add cdd-plan"
  git push -q origin "$BASE_BRANCH"
)
run_state seed feat_split --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed feat_split failed"
printf '# Task: feat_split

body
' > "$DIR/feat_split.md"
: > "$CLAUDE_STUB_LOG"
err="$(run_worktree feat_split 2>&1 >/dev/null)" || fail "cdd-worktree feat_split failed"
[[ -d "$WORK/${REPO_NAME}-feat_split" ]]   || fail "cdd-worktree did not create the feat_split worktree"
grep -qx -- "claude /cdd-plan" "$CLAUDE_STUB_LOG"   || fail "a retrofitted project must be launched on /cdd-plan alone. Log: $(cat "$CLAUDE_STUB_LOG")"
grep -qF -- "--permission-mode plan" "$CLAUDE_STUB_LOG"   && fail "the plan session must NOT be launched in plan mode. Log: $(cat "$CLAUDE_STUB_LOG")"
grep -qF "helper features" <<<"$err"   && fail "a project with no .claude/cdd-helper-needs must get no handshake line. stderr: $err"
pass "first prompt: a retrofitted project is launched on /cdd-plan; no needs file, no handshake line"

# 8. The helper feature handshake (ADR 0044): the project names the helper features
#    its commands need in .claude/cdd-helper-needs; cdd-worktree compares them with the
#    ones it lists. Each case commits a needs file on develop, then cuts a task from it.
# set_needs <content>: commit .claude/cdd-helper-needs with <content> on develop.
set_needs() {
  (
    cd "$WORK/machine"
    printf '%s' "$1" > .claude/cdd-helper-needs
    git add .claude/cdd-helper-needs
    git commit -q -m "needs: update"
    git push -q origin "$BASE_BRANCH"
  )
}
HELPER_FEATURES="$(bash -c 'source "$1"; cdd-worktree-features' _ "$HELPER_WT")"
[[ -n "$HELPER_FEATURES" ]] || fail "cdd-worktree-features listed nothing"

# 8a. Helper older than the project: it needs a feature the helper lacks. Exactly one
#     stderr line, naming the missing feature and the update command; the launch goes on.
set_needs $'# a comment\nplan-split\nzz-future-feature\n'
run_state seed feat_skew --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed feat_skew failed"
printf '# Task: feat_skew\n\nbody\n' > "$DIR/feat_skew.md"
: > "$CLAUDE_STUB_LOG"
err="$(run_worktree feat_skew 2>&1 >/dev/null)" || fail "cdd-worktree feat_skew failed"
grep -qx -- "claude /cdd-plan" "$CLAUDE_STUB_LOG" \
  || fail "a missing helper feature must not stop the launch. Log: $(cat "$CLAUDE_STUB_LOG")"
[[ "$(grep -c "helper features" <<<"$err")" -eq 1 ]] \
  || fail "expected exactly one handshake line. stderr: $err"
line="$(grep -F "helper features" <<<"$err")"
{ grep -qF "zz-future-feature" <<<"$line" && grep -qF "cdd-worktree.sh update" <<<"$line"; } \
  || fail "the handshake line must name the missing feature and the update command. stderr: $err"
grep -qF "plan-split" <<<"$line" \
  && fail "the handshake line must name only the missing features. stderr: $err"
pass "handshake: a helper older than the project prints one line naming update, launch proceeds"

# 8b. Same, with --no-launch: the line goes to stderr, stdout keeps its two fixed lines.
run_state seed feat_skew_nl --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed feat_skew_nl failed"
printf '# Task: feat_skew_nl\n\nbody\n' > "$DIR/feat_skew_nl.md"
sk_out="$(run_worktree feat_skew_nl --no-launch 2>/dev/null)" || fail "cdd-worktree feat_skew_nl --no-launch failed"
grep -qF "helper features" <<<"$sk_out" && fail "the handshake line must go to stderr, not stdout. stdout: $sk_out"
[[ "$(tail -n 2 <<<"$sk_out")" == "worktree: $WORK/${REPO_NAME}-feat_skew_nl"$'\n'"next: /cdd-plan" ]] \
  || fail "--no-launch stdout must still end with the worktree and next lines; got: $sk_out"
pass "handshake: --no-launch stdout is unchanged by the line"

# 8c. Helper newer than the project: the project needs nothing the helper lacks (the
#     file names no feature), while the helper lists more. Silent.
set_needs $'# no features needed yet\n'
launch_err() {  # launch_err <branch>: seed, launch, print stderr, assert /cdd-plan.
  run_state seed "$1" --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed $1 failed"
  printf '# Task: %s\n\nbody\n' "$1" > "$DIR/$1.md"
  : > "$CLAUDE_STUB_LOG"
  { run_worktree "$1" >/dev/null; } 2>&1 || fail "cdd-worktree $1 failed"
  grep -qx -- "claude /cdd-plan" "$CLAUDE_STUB_LOG" || fail "$1: expected a launch on /cdd-plan"
}
err="$(launch_err feat_needs_newer)"
grep -qF "helper features" <<<"$err" && fail "a helper listing more than the project needs must be silent. stderr: $err"
pass "handshake: a helper newer than the project is silent"

# 8d. Equal: the file lists exactly the helper's names. Silent. Left on develop, so the
#     later cases also run against a matching needs file.
set_needs "$HELPER_FEATURES"$'\n'
err="$(launch_err feat_needs_equal)"
grep -qF "helper features" <<<"$err" && fail "matching lists must be silent. stderr: $err"
pass "handshake: matching lists are silent"

# 8e. Every feature the template's needs file names is one the helper lists: a template
#     that relies on a name no helper has would warn on every machine.
while IFS= read -r name; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  grep -qxF -- "$name" <<<"$HELPER_FEATURES" \
    || fail "template/.claude/cdd-helper-needs names '$name', which cdd-worktree-features does not list"
done < "$REPO_ROOT/template/.claude/cdd-helper-needs"
pass "handshake: every feature the template needs is one the helper lists"

# 9. The small-change lane's routing marker: recorded by cdd-state, read by
#    cdd-worktree to pick the launch prompt — the same record-then-launch seam as the
#    base branch and the first-prompt probe above, so it rides the same fixture. It
#    routes only when the marker AND the command file are both present; every miss
#    degrades to /cdd-plan, so a lost marker can never skip a gate.

# prep_task <branch> [<lane>]: seed a task on develop with a handoff (and a lane when
# given), and empty the launch log.
prep_task() {
  run_state seed "$1" --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed $1 failed"
  [[ -z "${2:-}" ]] || run_state lane "$1" "$2" >/dev/null 2>&1 \
    || fail "cdd-state lane $1 $2 failed"
  printf '# Task: %s\n\nbody\n' "$1" > "$DIR/$1.md"
  : > "$CLAUDE_STUB_LOG"
}

# Seed a task (marking its lane when $3 is given), launch it, and assert which first
# prompt claude got. The routing cases below differ only in those three values.
launch_task() {
  local branch="$1" expect="$2" lane="${3:-}"
  prep_task "$branch" "$lane"
  run_worktree "$branch" >/dev/null 2>&1 || fail "cdd-worktree $branch failed"
  grep -qx -- "claude $expect" "$CLAUDE_STUB_LOG" \
    || fail "$branch: expected a launch on $expect alone. Log: $(cat "$CLAUDE_STUB_LOG")"
}

# 9a. The record: `small` writes the marker and nothing else, `standard` writes null
#     (absent and standard are the same state), an unknown value is rejected outright.
run_state seed feat_rec --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed feat_rec failed"
run_state lane feat_rec small >/dev/null 2>&1 || fail "cdd-state lane feat_rec small failed"
[[ "$(jq -r '.lane' "$DIR/feat_rec.state.json")" == "small" ]] || fail "lane did not record small"
[[ "$(jq -r '.base_branch' "$DIR/feat_rec.state.json")" == "$BASE_BRANCH" ]] \
  || fail "cdd-state lane must leave base_branch untouched"
run_state lane feat_rec standard >/dev/null 2>&1 || fail "cdd-state lane ... standard failed"
[[ "$(jq -r '.lane' "$DIR/feat_rec.state.json")" == "null" ]] || fail "standard should record null"
run_state lane feat_rec bogus >/dev/null 2>&1 && fail "lane must reject a value outside {small, standard}"
pass "cdd-state lane records small / clears to null / rejects anything else"

# 9b. Marker but no command file — cdd-small-change.md is not on develop yet, so the
#     project cannot run the lane and the helper must stay on /cdd-plan.
launch_task feat_lane /cdd-plan small
pass "lane routing: the marker alone does not route — the command file must exist too"

# 9c. Ship the command file, then both halves of the AND: marker + file routes, and
#     the same project without a marker is untouched (9b's mirror). The lane's session
#     is an ordinary one — its checkpoint is /cdd-small-change's own approval ask.
(
  cd "$WORK/machine"
  printf 'Make a small, pre-stated change.\n' > .claude/commands/cdd-small-change.md
  git add .claude/commands/cdd-small-change.md
  git commit -q -m "ship cdd-small-change"
  git push -q origin "$BASE_BRANCH"
)
launch_task feat_small /cdd-small-change small
grep -qF -- "--permission-mode plan" "$CLAUDE_STUB_LOG" \
  && fail "the small-change session must NOT be launched in plan mode. Log: $(cat "$CLAUDE_STUB_LOG")"
pass "lane routing: marker + command file launches /cdd-small-change, not in plan mode"

launch_task feat_nolane /cdd-plan
pass "lane routing: no marker is the standard lane, exactly as before"

# 9d. Skew: a cdd-state predating the lane rejects `lane` as an unknown subcommand —
#     the reason it is a subcommand and not a `seed` flag. The failure must stay
#     isolated to that one call, leaving a record 9b has already shown routes to
#     /cdd-plan. The PATH stub is that older helper (it fails everything).
run_state seed feat_oldstate --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed feat_oldstate failed"
(
  # shellcheck disable=SC2030,SC2031  # per-subshell HOME/PATH isolation is intended
  export HOME="$HOME_DIR" PATH="$WORK/bin:$PATH"
  cd "$WORK/machine" && cdd-state lane feat_oldstate small
) >/dev/null 2>&1 \
  && fail "the stubbed older cdd-state should have rejected the lane subcommand"
[[ "$(jq -r '.base_branch' "$DIR/feat_oldstate.state.json")" == "$BASE_BRANCH" ]] \
  || fail "a rejected lane call must leave the seeded record and its base branch intact"
[[ "$(jq -r '.lane // "absent"' "$DIR/feat_oldstate.state.json")" == "absent" ]] \
  || fail "a rejected lane call must not have written a marker"
pass "lane routing: an older cdd-state rejects only the lane call, keeping the record"

# 10. A missing `claude` is caught before the worktree exists: cdd-worktree checks its
#     required tools first, so the human is not left with a branch and a worktree that
#     nothing launched into. The PATH holds exactly the tools the helper needs up to that
#     check (symlinks to the host's) and no claude — neither this script's stub nor the
#     runner's, nor a real one on the host.
NOCLAUDE_BIN="$WORK/noclaude-bin"
mkdir -p "$NOCLAUDE_BIN"
ln -sf "$BASH" "$NOCLAUDE_BIN/bash"
for t in git jq dirname basename cksum grep; do
  ln -sf "$(command -v "$t")" "$NOCLAUDE_BIN/$t"
done
run_state seed feat_noclaude --base "$BASE_BRANCH" >/dev/null 2>&1 || fail "seed feat_noclaude failed"
printf '# Task: feat_noclaude\n\nbody\n' > "$DIR/feat_noclaude.md"
nc_rc=0
# shellcheck disable=SC2016  # $1 is a `bash -c` positional parameter
nc_out="$(cd "$WORK/machine" && env -i HOME="$HOME_DIR" PATH="$NOCLAUDE_BIN" \
  GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_GLOBAL="$GIT_CONFIG_GLOBAL" \
  "$BASH" --norc --noprofile -c 'source "$1"; cdd-worktree feat_noclaude' _ "$HELPER_WT" \
  </dev/null 2>&1)" || nc_rc=$?
{ [[ $nc_rc -eq 4 ]] && grep -qF "cdd-worktree: claude is required" <<<"$nc_out"; } \
  || fail "cdd-worktree with no claude must exit 4 naming claude (exit $nc_rc); got: $nc_out"
[[ ! -e "$WORK/${REPO_NAME}-feat_noclaude" ]] || fail "cdd-worktree with no claude created the worktree"
git -C "$WORK/machine" rev-parse --verify -q refs/heads/feat_noclaude >/dev/null \
  && fail "cdd-worktree with no claude cut the branch"
pass "a missing claude stops cdd-worktree (exit 4, naming it) before any branch or worktree"

# 10b. A usage error never depends on installed tools: with no branch, the same
#      claude-less PATH still gets the usage line and exit 1.
nc_rc=0
# shellcheck disable=SC2016  # $1 is a `bash -c` positional parameter
nc_out="$(cd "$WORK/machine" && env -i HOME="$HOME_DIR" PATH="$NOCLAUDE_BIN" \
  "$BASH" --norc --noprofile -c 'source "$1"; cdd-worktree' _ "$HELPER_WT" \
  </dev/null 2>&1)" || nc_rc=$?
{ [[ $nc_rc -eq 1 ]] && grep -qF "usage: cdd-worktree" <<<"$nc_out"; } \
  || fail "cdd-worktree with no branch and no claude must print usage and exit 1 (exit $nc_rc); got: $nc_out"
pass "a usage error comes before the tool check"

# 11. Launch control (--no-launch, --launch). All on the retrofitted develop, where the
#     default first prompt is /cdd-plan.

# 11a. The default launch must stay shadowable: cdd-dash's remote mode wraps claude in a
#      shell function, so the function, not the PATH stub, has to get the launch. It runs
#      without CLAUDE_CODE_CHILD_SESSION, which the caller keeps.
prep_task feat_shadow
(
  cd "$WORK/machine"
  # shellcheck disable=SC2030,SC2031  # per-subshell HOME/PATH isolation is intended
  export HOME="$HOME_DIR" PATH="$WORK/bin:$PATH" CLAUDE_CODE_CHILD_SESSION=1
  # shellcheck source=/dev/null
  source "$HELPER_WT"
  # shellcheck disable=SC2317,SC2329  # invoked indirectly, by cdd-worktree's launch
  claude() { echo "shadow $*${CLAUDE_CODE_CHILD_SESSION:+ child=$CLAUDE_CODE_CHILD_SESSION}" >> "$CLAUDE_STUB_LOG"; }
  cdd-worktree feat_shadow
  echo "caller ${CLAUDE_CODE_CHILD_SESSION-unset}" >> "$CLAUDE_STUB_LOG"
) >/dev/null 2>&1 || fail "cdd-worktree feat_shadow failed"
[[ "$(cat "$CLAUDE_STUB_LOG")" == "shadow /cdd-plan"$'\n'"caller 1" ]] \
  || fail "the default launch must reach a shell-function claude without CLAUDE_CODE_CHILD_SESSION, and the caller keep it. Log: $(cat "$CLAUDE_STUB_LOG")"
pass "launch control: the default launch reaches a shell function shadowing claude, without CLAUDE_CODE_CHILD_SESSION"

# 11b. --no-launch: nothing launched, the shell is left in the worktree, and stdout ends
#      with the two fixed lines.
prep_task feat_nolaunch
WT_NL="$WORK/${REPO_NAME}-feat_nolaunch"
nl_out="$(run_worktree feat_nolaunch --no-launch 2>/dev/null; echo "rc:$?")"
[[ "$nl_out" == *"rc:0" ]] || fail "cdd-worktree --no-launch failed; got: $nl_out"
[[ ! -s "$CLAUDE_STUB_LOG" ]] || fail "--no-launch must launch nothing. Log: $(cat "$CLAUDE_STUB_LOG")"
[[ "$(tail -n 3 <<<"$nl_out")" == "worktree: $WT_NL"$'\n'"next: /cdd-plan"$'\n'"rc:0" ]] \
  || fail "--no-launch must end stdout with the worktree and next lines; got: $nl_out"
nl_pwd="$(
  cd "$WORK/machine"
  # shellcheck disable=SC2030,SC2031  # per-subshell HOME/PATH isolation is intended
  export HOME="$HOME_DIR" PATH="$WORK/bin:$PATH"
  # shellcheck source=/dev/null
  source "$HELPER_WT"
  prep_task feat_nolaunch_cd >/dev/null
  cdd-worktree feat_nolaunch_cd --no-launch >/dev/null 2>&1 && pwd
)"
[[ "$nl_pwd" == "$WORK/${REPO_NAME}-feat_nolaunch_cd" ]] \
  || fail "--no-launch must leave the shell in the worktree; pwd was '$nl_pwd'"
pass "launch control: --no-launch launches nothing, cds in and prints worktree/next"

# 11c. --no-launch needs no claude: the same claude-less PATH as test 10 succeeds.
prep_task feat_noclaude_nl
nc_rc=0
# shellcheck disable=SC2016  # $1 is a `bash -c` positional parameter
nc_out="$(cd "$WORK/machine" && env -i HOME="$HOME_DIR" PATH="$NOCLAUDE_BIN" \
  GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_GLOBAL="$GIT_CONFIG_GLOBAL" \
  "$BASH" --norc --noprofile -c 'source "$1"; cdd-worktree feat_noclaude_nl --no-launch' _ "$HELPER_WT" \
  </dev/null 2>&1)" || nc_rc=$?
[[ $nc_rc -eq 0 && -d "$WORK/${REPO_NAME}-feat_noclaude_nl" ]] \
  || fail "--no-launch with no claude must create the worktree (exit $nc_rc); got: $nc_out"
pass "launch control: --no-launch needs no claude"

# 11d. --launch <cmd> gets exactly the arguments claude would have: here a small-lane
#      task, so /cdd-small-change, after the command's own words.
cat > "$WORK/bin/mylaunch" <<'EOF'
#!/usr/bin/env bash
echo "mylaunch $*${CLAUDE_CODE_CHILD_SESSION:+ child=$CLAUDE_CODE_CHILD_SESSION}" >> "$CLAUDE_STUB_LOG"
EOF
chmod +x "$WORK/bin/mylaunch"
prep_task feat_custom small
CLAUDE_CODE_CHILD_SESSION=1 run_worktree feat_custom --launch "mylaunch --flag x" >/dev/null 2>&1 \
  || fail "cdd-worktree --launch failed"
[[ "$(cat "$CLAUDE_STUB_LOG")" == "mylaunch --flag x /cdd-small-change" ]] \
  || fail "--launch must run the command with claude's arguments, no claude and no CLAUDE_CODE_CHILD_SESSION. Log: $(cat "$CLAUDE_STUB_LOG")"
pass "launch control: --launch <cmd> runs <cmd> with claude's arguments, without CLAUDE_CODE_CHILD_SESSION"

# 11e. A launcher that is not there stops before anything is created.
prep_task feat_nosuch
ns_rc=0
ns_out="$(run_worktree feat_nosuch --launch nosuchcmd 2>&1)" || ns_rc=$?
{ [[ $ns_rc -eq 4 ]] && grep -qF "nosuchcmd" <<<"$ns_out"; } \
  || fail "--launch with a missing command must exit 4 naming it (exit $ns_rc); got: $ns_out"
[[ ! -e "$WORK/${REPO_NAME}-feat_nosuch" ]] || fail "--launch nosuchcmd created the worktree"
git -C "$WORK/machine" rev-parse --verify -q refs/heads/feat_nosuch >/dev/null \
  && fail "--launch nosuchcmd cut the branch"
pass "launch control: a missing launcher stops (exit 4) before any branch or worktree"

# 11f. Flag misuse: both flags, or --launch with no command, exit 2 and create nothing.
for args in "--no-launch --launch mylaunch" "--launch"; do
  bad_rc=0
  # shellcheck disable=SC2086  # $args is word-split on purpose
  run_worktree feat_nosuch $args >/dev/null 2>&1 || bad_rc=$?
  [[ $bad_rc -eq 2 ]] || fail "cdd-worktree feat_nosuch $args must exit 2 (got $bad_rc)"
  [[ ! -e "$WORK/${REPO_NAME}-feat_nosuch" ]] || fail "cdd-worktree feat_nosuch $args created the worktree"
done
pass "launch control: both flags, or --launch with no command, exit 2"

echo "all worktree-launch smoke checks passed"
