#!/usr/bin/env bash
# End-to-end smoke for `cdd-worktree-resume` (issue #22). A local `git init --bare` stands in
# for `origin`, and each fresh clone for a "machine B" with no local feature branch or
# worktree. Covers explicit and discovery resume, branches deleted on the remote, the closing
# "Next:" guidance by lane and stage, launch control (--no-launch, --launch) and the helper
# feature handshake (ADR 0044).
#
# Usage: scripts/worktree-resume-assert.sh   (provisions and tears down its own temp tree)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="$REPO_ROOT/tools/cdd-worktree.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

[[ -f "$HELPER" ]] || fail "helper not found: $HELPER"

# A missing tool is a failure, never a skip (scripts/ci.sh).
command -v jq >/dev/null 2>&1 || fail "jq is required and not installed"

# The caller may itself run inside Claude Code; only the check that sets it sees it.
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

mkdir -p "$WORK/home"

DEFAULT_BRANCH="main"
FEATURE_A="gamma_demo"
FEATURE_B="alpha_other"
# Deleted on the remote, as GitHub does on merge: discovery must drop it and explicit resume
# refuse it. Sorts second, between B and A.
FEATURE_C="beta_gone"

# Stub `claude` on PATH: without --launch the helper must leave its log empty.
mkdir -p "$WORK/bin"
export CLAUDE_STUB_LOG="$WORK/claude.log"
cat > "$WORK/bin/claude" <<'EOF'
#!/usr/bin/env bash
echo "claude $*${CLAUDE_CODE_CHILD_SESSION:+ child=$CLAUDE_CODE_CHILD_SESSION}" >> "$CLAUDE_STUB_LOG"
exit 0
EOF
chmod +x "$WORK/bin/claude"

# 1. Bare repo standing in for origin, seeded with a default + three feature branches.
git init --bare -q "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/seed" 2>/dev/null  # empty-repo warning is expected
(
  cd "$WORK/seed"
  echo "# seed" > README.md
  git add README.md
  git commit -q -m "seed"
  git push -q -u origin "$DEFAULT_BRANCH"
  git switch -q -c "$FEATURE_A"
  echo "a" > a.txt; git add a.txt; git commit -q -m "feature a"
  git push -q -u origin "$FEATURE_A"
  git switch -q -c "$FEATURE_B" "$DEFAULT_BRANCH"
  echo "b" > b.txt; git add b.txt; git commit -q -m "feature b"
  git push -q -u origin "$FEATURE_B"
  git switch -q -c "$FEATURE_C" "$DEFAULT_BRANCH"
  echo "c" > c.txt; git add c.txt; git commit -q -m "feature c"
  git push -q -u origin "$FEATURE_C"
)

# Run the helper in a subshell so its `cd` and `set` don't leak into the test.
# $1 = clone dir, $2 = stdin for the discovery prompt, $3.. = the helper's arguments.
run_resume() {
  (
    cd "$1"
    # Isolate HOME: resume reads and writes $HOME/.cdd/handoffs/<repo>/.
    export HOME="$WORK/home"
    export PATH="$WORK/bin:$PATH"
    # shellcheck source=/dev/null
    source "$HELPER"
    cdd-worktree-resume "${@:3}" <<<"$2"
  )
}

# 2. Explicit-branch resume on a fresh clone.
git clone -q "$WORK/origin.git" "$WORK/repoA"
: > "$CLAUDE_STUB_LOG"
set +e
run_resume "$WORK/repoA" "" "$FEATURE_A" >/dev/null 2>&1
rc=$?
set -e
[[ "$rc" -eq 0 ]] || fail "cdd-worktree-resume $FEATURE_A exited $rc"

WT_A="$WORK/repoA-$FEATURE_A"
[[ -d "$WT_A" ]] || fail "worktree not created at $WT_A"
head="$(git -C "$WT_A" rev-parse --abbrev-ref HEAD)"
[[ "$head" == "$FEATURE_A" ]] || fail "worktree HEAD is '$head', expected '$FEATURE_A'"
upstream="$(git -C "$WT_A" rev-parse --abbrev-ref "$FEATURE_A@{upstream}" 2>/dev/null || true)"
[[ "$upstream" == "origin/$FEATURE_A" ]] \
  || fail "branch upstream is '$upstream', expected 'origin/$FEATURE_A'"
[[ ! -s "$CLAUDE_STUB_LOG" ]] || fail "resume must not launch claude"
pass "explicit resume created a tracking worktree without launching claude"

# 3. Re-running on the same branch detects the existing worktree.
: > "$CLAUDE_STUB_LOG"
set +e
run_resume "$WORK/repoA" "" "$FEATURE_A" >/dev/null 2>&1
rc=$?
set -e
[[ "$rc" -eq 0 ]] || fail "second cdd-worktree-resume $FEATURE_A exited $rc (expected 0)"
[[ ! -s "$CLAUDE_STUB_LOG" ]] || fail "already-exists path must not launch claude"
pass "already-exists resume returns 0 without launching claude"

# 4. Discovery mode (no argument): pick the first listed branch via stdin. for-each-ref sorts
#    refnames, so candidate 1 is $FEATURE_B.
git clone -q "$WORK/origin.git" "$WORK/repoB"
: > "$CLAUDE_STUB_LOG"
set +e
run_resume "$WORK/repoB" 1 >/dev/null 2>&1
rc=$?
set -e
[[ "$rc" -eq 0 ]] || fail "discovery cdd-worktree-resume exited $rc"
WT_B="$WORK/repoB-$FEATURE_B"
[[ -d "$WT_B" ]] || fail "discovery did not create worktree for first candidate ($FEATURE_B)"
head="$(git -C "$WT_B" rev-parse --abbrev-ref HEAD)"
[[ "$head" == "$FEATURE_B" ]] || fail "discovery worktree HEAD is '$head', expected '$FEATURE_B'"
pass "discovery mode resumed the selected remote branch"

# 5. Discovery prunes branches deleted on the remote. Clone first, so the stale
#    origin/$FEATURE_C ref exists locally, then delete it on origin. The invalid choice (0)
#    prints the candidate list and creates nothing.
git clone -q "$WORK/origin.git" "$WORK/repoC"
git -C "$WORK/seed" push -q origin --delete "$FEATURE_C"
set +e
list_out="$(run_resume "$WORK/repoC" 0 2>/dev/null)"
set -e
grep -q "$FEATURE_A" <<<"$list_out" || fail "discovery should list live $FEATURE_A"
grep -q "$FEATURE_B" <<<"$list_out" || fail "discovery should list live $FEATURE_B"
if grep -q "$FEATURE_C" <<<"$list_out"; then
  fail "discovery must prune $FEATURE_C after it was deleted on the remote"
fi
pass "discovery prunes branches deleted on the remote"

# 6. Explicit resume of a remote-deleted branch is refused. The `fetch --prune` inside resume
#    drops repoC's stale ref, so show-ref then fails.
: > "$CLAUDE_STUB_LOG"
set +e
run_resume "$WORK/repoC" "" "$FEATURE_C" >/dev/null 2>&1
rc=$?
set -e
[[ "$rc" -ne 0 ]] || fail "explicit resume of remote-deleted $FEATURE_C should exit non-zero"
[[ ! -d "$WORK/repoC-$FEATURE_C" ]] \
  || fail "explicit resume of remote-deleted $FEATURE_C must not create a worktree"
[[ ! -s "$CLAUDE_STUB_LOG" ]] || fail "refused resume must not launch claude"
pass "explicit resume of a remote-deleted branch is refused without a worktree"

# 7. The closing guidance branches on the task's stage: `plan_written` has an approved plan
#    and no code yet, so it resumes into /cdd-implement. The helper reads the record itself
#    with jq, not through cdd-state.
git clone -q "$WORK/origin.git" "$WORK/repoD"
state_dir="$WORK/home/.cdd/handoffs/$(basename "$WORK/repoD")"
mkdir -p "$state_dir"
printf '{"schema_version":1,"branch":"%s","stage":"plan_written","pr":null,"sessions":[]}\n' \
  "$FEATURE_B" > "$state_dir/$FEATURE_B.state.json"
set +e
out="$(run_resume "$WORK/repoD" "" "$FEATURE_B" 2>&1)"
rc=$?
set -e
[[ "$rc" -eq 0 ]] || fail "resume of a plan_written task exited $rc: $out"
grep -q "/cdd-implement" <<<"$out" \
  || fail "a plan_written task must be sent to /cdd-implement. Output:\n$out"
pass "a task parked at plan_written resumes into /cdd-implement"

# Any other stage keeps the default.
git clone -q "$WORK/origin.git" "$WORK/repoE"
state_dir="$WORK/home/.cdd/handoffs/$(basename "$WORK/repoE")"
mkdir -p "$state_dir"
printf '{"schema_version":1,"branch":"%s","stage":"implementation_done","pr":null,"sessions":[]}\n' \
  "$FEATURE_B" > "$state_dir/$FEATURE_B.state.json"
set +e
out="$(run_resume "$WORK/repoE" "" "$FEATURE_B" 2>&1)"
rc=$?
set -e
[[ "$rc" -eq 0 ]] || fail "resume of an implementation_done task exited $rc: $out"
grep -q "/cdd-pre-pr" <<<"$out" \
  || fail "a non-plan_written task must keep the review-side guidance. Output:\n$out"
pass "any other stage keeps the review-side resume guidance"

# The lane is read before the stage: an unbuilt small-change task sits at `scoped`, which would
# otherwise fall through to "open a PR". The probe runs inside the worktree resume just
# created, so the command file has to be on the branch, not merely in the clone.
(
  cd "$WORK/seed"
  git switch -q "$FEATURE_B"
  mkdir -p .claude/commands
  printf 'Make a small, pre-stated change.\n' > .claude/commands/cdd-small-change.md
  git add .claude/commands/cdd-small-change.md
  git commit -q -m "ship cdd-small-change"
  git push -q origin "$FEATURE_B"
)
git clone -q "$WORK/origin.git" "$WORK/repoF"
state_dir="$WORK/home/.cdd/handoffs/$(basename "$WORK/repoF")"
mkdir -p "$state_dir"
printf '{"schema_version":1,"branch":"%s","stage":"scoped","pr":null,"lane":"small","sessions":[]}\n' \
  "$FEATURE_B" > "$state_dir/$FEATURE_B.state.json"
set +e
out="$(run_resume "$WORK/repoF" "" "$FEATURE_B" 2>&1)"
rc=$?
set -e
[[ "$rc" -eq 0 ]] || fail "resume of a scoped small-change task exited $rc: $out"
grep -q "/cdd-small-change" <<<"$out" \
  || fail "a scoped small-change task must be sent to /cdd-small-change. Output:\n$out"
grep -q "/cdd-pre-pr" <<<"$out" \
  && fail "a scoped small-change task must not be sent to the review-side commands. Output:\n$out"
pass "a small-change task still at scoped resumes into /cdd-small-change"

# Once built, the same task is review-side again.
git clone -q "$WORK/origin.git" "$WORK/repoG"
state_dir="$WORK/home/.cdd/handoffs/$(basename "$WORK/repoG")"
mkdir -p "$state_dir"
printf '{"schema_version":1,"branch":"%s","stage":"implementation_done","pr":null,"lane":"small","sessions":[]}\n' \
  "$FEATURE_B" > "$state_dir/$FEATURE_B.state.json"
set +e
out="$(run_resume "$WORK/repoG" "" "$FEATURE_B" 2>&1)"
rc=$?
set -e
[[ "$rc" -eq 0 ]] || fail "resume of a built small-change task exited $rc: $out"
grep -q "/cdd-pre-pr" <<<"$out" \
  || fail "a built small-change task must get the review-side guidance. Output:\n$out"
pass "a small-change task past implementation keeps the review-side guidance"

# 8. Launch control. Each case resumes $FEATURE_B (which now ships cdd-small-change.md)
#    on a fresh clone with its own record: new_clone <name> <stage> [<lane>].
new_clone() {
  local lane=null
  [[ -z "${3:-}" ]] || lane="\"$3\""
  git clone -q "$WORK/origin.git" "$WORK/$1"
  mkdir -p "$WORK/home/.cdd/handoffs/$1"
  printf '{"schema_version":1,"branch":"%s","stage":"%s","pr":null,"lane":%s,"sessions":[]}\n' \
    "$FEATURE_B" "$2" "$lane" > "$WORK/home/.cdd/handoffs/$1/$FEATURE_B.state.json"
  : > "$CLAUDE_STUB_LOG"
}
cat > "$WORK/bin/mylaunch" <<'EOF'
#!/usr/bin/env bash
echo "mylaunch $*" >> "$CLAUDE_STUB_LOG"
EOF
chmod +x "$WORK/bin/mylaunch"

# --no-launch at plan_written.
new_clone repoH plan_written
out="$(run_resume "$WORK/repoH" "" "$FEATURE_B" --no-launch 2>/dev/null)" \
  || fail "resume --no-launch failed: $out"
[[ ! -s "$CLAUDE_STUB_LOG" ]] || fail "--no-launch must launch nothing. Log: $(cat "$CLAUDE_STUB_LOG")"
[[ "$(tail -n 2 <<<"$out")" == "worktree: $WORK/repoH-$FEATURE_B"$'\n'"next: /cdd-implement" ]] \
  || fail "--no-launch at plan_written must end with the worktree and next lines. Output:\n$out"
pass "launch control: --no-launch prints worktree and next (/cdd-implement), launches nothing"

# --no-launch on the review side: no single next command, so `next:` stands alone.
new_clone repoI implementation_done
out="$(run_resume "$WORK/repoI" "" "$FEATURE_B" --no-launch 2>/dev/null)" \
  || fail "resume --no-launch failed: $out"
[[ "$(tail -n 1 <<<"$out")" == "next:" ]] \
  || fail "--no-launch on the review side must end with a bare 'next:'. Output:\n$out"
grep -q "/cdd-pre-pr" <<<"$out" || fail "the review-side Next: line must still print. Output:\n$out"
pass "launch control: --no-launch prints a bare next: on the review side"

# Bare --launch: claude on the unique next command, without the caller's
# CLAUDE_CODE_CHILD_SESSION (the stub would log it).
new_clone repoJ plan_written
(export CLAUDE_CODE_CHILD_SESSION=1; run_resume "$WORK/repoJ" "" "$FEATURE_B" --launch) >/dev/null 2>&1 \
  || fail "resume --launch failed"
[[ "$(cat "$CLAUDE_STUB_LOG")" == "claude /cdd-implement" ]] \
  || fail "bare --launch must launch claude /cdd-implement, without CLAUDE_CODE_CHILD_SESSION. Log: $(cat "$CLAUDE_STUB_LOG")"
pass "launch control: bare --launch launches claude on the next command, without CLAUDE_CODE_CHILD_SESSION"

# Discovery with bare --launch: --launch does not swallow the missing branch, and with no
# single next command claude gets no prompt (the stub logs "claude " for no args).
new_clone repoK implementation_done
out="$(run_resume "$WORK/repoK" 1 --launch 2>&1)" || fail "discovery resume --launch failed: $out"
[[ "$(cat "$CLAUDE_STUB_LOG")" == "claude " ]] \
  || fail "--launch with no single next command must launch claude with no prompt. Log: $(cat "$CLAUDE_STUB_LOG")"
grep -q "/cdd-pre-pr" <<<"$out" || fail "the review-side Next: line must still print. Output:\n$out"
pass "launch control: discovery + bare --launch launches claude with no prompt"

# --launch <cmd> runs the command with the next command (small lane at scoped).
new_clone repoL scoped small
run_resume "$WORK/repoL" "" "$FEATURE_B" --launch "mylaunch --x" >/dev/null 2>&1 \
  || fail "resume --launch mylaunch failed"
[[ "$(cat "$CLAUDE_STUB_LOG")" == "mylaunch --x /cdd-small-change" ]] \
  || fail "--launch <cmd> must run <cmd> with the next command. Log: $(cat "$CLAUDE_STUB_LOG")"
pass "launch control: --launch <cmd> runs <cmd> with the next command"

# The handshake runs after resume enters the worktree: a feature this helper lacks gets one
# stderr line naming the update command, and the resume goes on.
(
  cd "$WORK/seed"
  git switch -q -c delta_needs "$DEFAULT_BRANCH"
  mkdir -p .claude
  printf 'plan-split\nzz-future-feature\n' > .claude/cdd-helper-needs
  git add .claude/cdd-helper-needs
  git commit -q -m "needs a future helper feature"
  git push -q -u origin delta_needs
)
git clone -q "$WORK/origin.git" "$WORK/repoM"
rc=0
err="$(run_resume "$WORK/repoM" "" delta_needs 2>&1 >/dev/null)" || rc=$?
[[ "$rc" -eq 0 && -d "$WORK/repoM-delta_needs" ]] || fail "resume with a missing helper feature must still succeed (exit $rc): $err"
line="$(grep -F "helper features" <<<"$err")" || true
[[ "$(grep -c "helper features" <<<"$err")" -eq 1 && "$line" == *zz-future-feature* \
   && "$line" == *"cdd-worktree.sh update"* ]] \
  || fail "expected exactly one handshake line naming zz-future-feature and update. stderr: $err"
pass "handshake: resume prints one line for a feature the helper lacks, and resumes"

echo "all worktree-resume smoke checks passed"
