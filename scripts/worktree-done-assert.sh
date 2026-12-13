#!/usr/bin/env bash
# Smoke for cdd-worktree-done's removal and branch-deletion paths.
#
# Removal:
#   - run from a subdirectory, done removes the WHOLE worktree, not that subdirectory
#   - an untracked file stops done before anything is removed, and is named
#   - a permission error (a read-only directory of ignored build output) is the only
#     failure that offers `sudo rm -rf`; "y" removes and prunes, "n" leaves it
#   - any other removal failure — a locked worktree, a path git says is not a working
#     tree — aborts with git's message, nothing deleted, and no sudo
#   - a worktree with a populated submodule: dirt inside it, or a submodule commit on no
#     remote branch or tag (on a ref, only in the reflog, or in a deinit'ed clone),
#     stops done before anything moves, naming it; a file written after the checks
#     stops the removal; locked still aborts and a permission error still offers sudo; a
#     clean one, holding a commit only a remote tag has, is removed with its branch,
#     handoff, plan and state
#
# Branch resolution:
#   - merged by ancestry -> `git branch -d`, handoff removed
#   - a merged PR whose head_sha is the local tip -> force-deleted, handoff removed
#   - a merged PR whose head_sha descends from the local tip (the branch is behind its
#     PR: commits pushed from elsewhere) -> force-deleted too, fetching the head
#   - a merged PR at other commits (a reused branch name), or one reporting no
#     head_sha -> never force-deleted: the keep/delete/abort prompt
#   - no merged PR -> the prompt; abort keeps the branch
#   - a head mismatch closes no issue, even when the human deletes the branch
#
# Project-rung adapters (relative .cdd/ symlinks into the feature worktree, like this
# repo's): a squash-merged branch is force-deleted and its issue closed through them,
# since every adapter call happens before the worktree is removed.
#
# Like issue-close-assert.sh it stands in a local bare repo for origin and gives the
# helper its own $HOME. A stub code-host adapter (the machine rung) answers pr-merged
# for the branches in $MERGED, with head_sha chosen by $HEADMODE: match (the local
# branch's tip), mismatch (a fixed foreign SHA), missing (no field), or a literal SHA
# (the PR's head on origin, ahead of the local branch). A logging `sudo`
# stub on PATH restores write permission and runs its arguments, so the sudo path runs
# without real sudo; a `git` wrapper fakes the "not a working tree" failure, which the
# top-level removal target no longer reaches through normal use.
#
# Usage: scripts/worktree-done-assert.sh   (provisions and tears down its own temp tree)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="$REPO_ROOT/tools/cdd-worktree.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

[[ -f "$HELPER" ]] || fail "helper not found: $HELPER"

# jq is required: the helper reads the code host's pr-merged answer with it. A missing
# tool is a failure, never a skip (scripts/ci.sh).
command -v jq >/dev/null 2>&1 || fail "jq is required and not installed"

# Physical path: done removes `git rev-parse --show-toplevel`, which resolves symlinks.
WORK="$(cd "$(mktemp -d)" && pwd -P)"
# The permission case leaves read-only directories behind; restore write first.
trap 'chmod -R u+w "$WORK" 2>/dev/null; rm -rf "$WORK"' EXIT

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
[protocol "file"]
	allow = always
EOF

HOME_A="$WORK/home"
SUDO_LOG="$WORK/sudo.log"
MERGED="$WORK/merged"
HEADMODE="$WORK/headmode"
FOREIGN_SHA="0123456789abcdef0123456789abcdef01234567"
LATE="$WORK/late"
export SUDO_LOG MERGED HEADMODE FOREIGN_SHA LATE

# Stub sudo: logs the call, makes its last argument writable again, then runs it.
mkdir -p "$WORK/bin"
cat > "$WORK/bin/sudo" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$SUDO_LOG"
for last; do :; done
chmod -R u+w "$last" 2>/dev/null
exec "$@"
EOF
chmod +x "$WORK/bin/sudo"

# A git wrapper, on PATH only where asked: `worktree remove` fails as on a path that is
# not a working tree; everything else is the real git.
mkdir -p "$WORK/gitwrap"
printf '#!/usr/bin/env bash\nREAL_GIT=%q\n' "$(command -v git)" > "$WORK/gitwrap/git"
cat >> "$WORK/gitwrap/git" <<'EOF'
if [[ "${1-}" == worktree && "${2-}" == remove ]]; then
  echo "fatal: '$3' is not a working tree" >&2
  exit 128
fi
exec "$REAL_GIT" "$@"
EOF
chmod +x "$WORK/gitwrap/git"

mkdir -p "$HOME_A/.cdd/adapters"
cat > "$HOME_A/.cdd/adapters/code-host" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  describe) echo '{"capability":"code-host","contract":1,"backend":"stub","verbs":["pr-for-branch","pr-merged"]}' ;;
  pr-for-branch) echo '[]' ;;
  pr-merged)
    if [[ -s "$LATE" ]]; then touch "$(cat "$LATE")"; fi  # a write after done's checks
    if grep -qxF -- "$2" "$MERGED" 2>/dev/null; then
      case "$(cat "$HEADMODE")" in
        match)    echo '{"merged":true,"ref":"7","head_sha":"'"$(git rev-parse "refs/heads/$2")"'"}' ;;
        mismatch) echo '{"merged":true,"ref":"7","head_sha":"'"$FOREIGN_SHA"'"}' ;;
        missing)  echo '{"merged":true,"ref":"7"}' ;;
        *)        echo '{"merged":true,"ref":"7","head_sha":"'"$(cat "$HEADMODE")"'"}' ;;
      esac
    else
      echo '{"merged":false}'
    fi ;;
  *) exit 3 ;;
esac
EOF
chmod 755 "$HOME_A/.cdd/adapters/code-host"

git init --bare -q "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/seed" 2>/dev/null
( cd "$WORK/seed"; echo "# seed" > README.md; git add README.md; git commit -q -m seed; git push -q -u origin main )
MACHINE="$WORK/machine"
git clone -q "$WORK/origin.git" "$MACHINE"
DIR="$HOME_A/.cdd/handoffs/machine"
mkdir -p "$DIR"
: > "$MERGED"; echo match > "$HEADMODE"

# worktree <branch> [zero] — a feature worktree with a handoff; one commit unless "zero".
worktree() {
  git -C "$MACHINE" worktree add -q -b "$1" "$WORK/wt-$1" main 2>/dev/null
  printf '# Task: %s\n' "$1" > "$DIR/$1.md"
  if [[ "${2:-}" != zero ]]; then
    ( cd "$WORK/wt-$1"; echo "$1" > "$1.txt"; git add "$1.txt"; git commit -q -m "$1" )
  fi
}

# run <stdin text> <dir> <command> <arg>... — stdout to $WORK/out, stderr to $WORK/err;
# sets RC. $EXTRA_PATH, when set, goes on PATH ahead of the real tools.
run() {
  local input="$1" dir="$2"; shift 2
  printf '%s' "$input" > "$WORK/stdin"
  : > "$SUDO_LOG"
  RC=0
  (
    cd "$dir"
    # shellcheck disable=SC2030,SC2031  # per-subshell HOME/PATH isolation is intended
    export HOME="$HOME_A" PATH="$WORK/bin:${EXTRA_PATH:+$EXTRA_PATH:}$PATH"
    # shellcheck source=/dev/null
    source "$HELPER"
    "$@"
  ) >"$WORK/out" 2>"$WORK/err" <"$WORK/stdin" || RC=$?
}

show() { printf '\n--- stdout\n%s\n--- stderr\n%s\n--- sudo log\n%s\n' \
  "$(cat "$WORK/out")" "$(cat "$WORK/err")" "$(cat "$SUDO_LOG")"; }
has_branch() { git -C "$MACHINE" show-ref --verify --quiet "refs/heads/$1"; }
listed() { grep -qxF "worktree $1" < <(git -C "$MACHINE" worktree list --porcelain); }
no_sudo() { [[ ! -s "$SUDO_LOG" ]]; }

# --- removal -------------------------------------------------------------------

# 1. From a subdirectory: the whole worktree goes, not just the directory run from.
worktree a_sub zero
( cd "$WORK/wt-a_sub"; mkdir -p sub/dir; echo x > sub/dir/f; git add sub; git commit -q -m sub )
git -C "$MACHINE" merge -q --ff-only a_sub
git -C "$MACHINE" push -q origin main
run "" "$WORK/wt-a_sub/sub/dir" cdd-worktree-done
[[ $RC -eq 0 ]] || fail "subdirectory: exited $RC$(show)"
[[ ! -e "$WORK/wt-a_sub" ]] || fail "subdirectory: the worktree root is still there$(show)"
! listed "$WORK/wt-a_sub" || fail "subdirectory: still in git worktree list$(show)"
! has_branch a_sub || fail "subdirectory: the merged branch was not deleted$(show)"
no_sudo || fail "subdirectory: sudo was called$(show)"
pass "run from a subdirectory, done removes the whole worktree"

# 2. An untracked file stops done before any removal, and is named.
worktree b_untracked
touch "$WORK/wt-b_untracked/stray.txt"
run "" "$WORK/wt-b_untracked" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "untracked: expected exit 1, got $RC$(show)"
grep -q "stray.txt" "$WORK/err" || fail "untracked: the blocking file is not named$(show)"
{ [[ -f "$WORK/wt-b_untracked/stray.txt" ]] && listed "$WORK/wt-b_untracked"; } \
  || fail "untracked: the worktree was touched$(show)"
has_branch b_untracked || fail "untracked: the branch was deleted$(show)"
[[ -f "$DIR/b_untracked.md" ]] || fail "untracked: the handoff was removed$(show)"
no_sudo || fail "untracked: sudo was called$(show)"
pass "an untracked file stops done before removal, naming the file"

# 3. A permission error is the one failure that offers sudo. Root bypasses permissions,
# so the failure cannot be produced there.
if [[ "$(id -u)" == 0 ]]; then
  echo "ok: skipped the permission-error case (running as root)"
else
  # Ignored build output in a read-only directory: git deletes ignored files, so this is
  # what a root-owned container build looks like to it. info/exclude is shared.
  echo "build/" >> "$MACHINE/.git/info/exclude"
  perm_tree() {
    worktree "$1" zero
    mkdir -p "$WORK/wt-$1/build/sub"; touch "$WORK/wt-$1/build/sub/x"
    chmod 555 "$WORK/wt-$1/build/sub"
  }

  perm_tree c_perm
  run "y" "$WORK/wt-c_perm" cdd-worktree-done
  [[ $RC -eq 0 ]] || fail "permission, y: exited $RC$(show)"
  grep -q "permission error" "$WORK/out" || fail "permission, y: the prompt should name a permission error$(show)"
  grep -qxF "rm -rf $WORK/wt-c_perm" "$SUDO_LOG" || fail "permission, y: expected sudo rm -rf on the worktree root$(show)"
  [[ ! -e "$WORK/wt-c_perm" ]] || fail "permission, y: the worktree is still there$(show)"
  ! listed "$WORK/wt-c_perm" || fail "permission, y: not pruned from git worktree list$(show)"
  pass "a permission error offers sudo rm -rf on the worktree root; y removes and prunes"

  perm_tree c_perm_n
  run "n" "$WORK/wt-c_perm_n" cdd-worktree-done
  [[ $RC -eq 1 ]] || fail "permission, n: expected exit 1, got $RC$(show)"
  [[ -d "$WORK/wt-c_perm_n" ]] || fail "permission, n: the worktree is gone$(show)"
  no_sudo || fail "permission, n: sudo was called$(show)"
  has_branch c_perm_n || fail "permission, n: the branch was deleted$(show)"
  chmod -R u+w "$WORK/wt-c_perm_n"
  pass "declining the sudo offer leaves the worktree and the branch"
fi

# 4. A locked worktree aborts with git's message: nothing deleted, no sudo.
worktree d_locked zero
git -C "$MACHINE" worktree lock --reason "smoke" "$WORK/wt-d_locked"
run "y" "$WORK/wt-d_locked" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "locked: expected exit 1, got $RC$(show)"
grep -q "locked" "$WORK/err" || fail "locked: git's message should be shown$(show)"
grep -q "Nothing was deleted" "$WORK/err" || fail "locked: should say nothing was deleted$(show)"
no_sudo || fail "locked: sudo was called$(show)"
{ [[ -d "$WORK/wt-d_locked" ]] && listed "$WORK/wt-d_locked"; } || fail "locked: the worktree was touched$(show)"
has_branch d_locked || fail "locked: the branch was deleted$(show)"
git -C "$MACHINE" worktree unlock "$WORK/wt-d_locked"
pass "a locked worktree aborts with git's message, nothing deleted, no sudo"

# 5. "Not a working tree" aborts the same way.
worktree e_notwt zero
EXTRA_PATH="$WORK/gitwrap" run "y" "$WORK/wt-e_notwt" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "not a working tree: expected exit 1, got $RC$(show)"
grep -q "is not a working tree" "$WORK/err" || fail "not a working tree: git's message should be shown$(show)"
no_sudo || fail "not a working tree: sudo was called$(show)"
{ [[ -d "$WORK/wt-e_notwt" ]] && listed "$WORK/wt-e_notwt"; } || fail "not a working tree: the worktree was touched$(show)"
pass "a 'not a working tree' failure aborts, nothing deleted, no sudo"

# 5b. A worktree with a populated submodule (its clone lives in the worktree's git dir).
git init --bare -q "$WORK/subo.git"
git clone -q "$WORK/subo.git" "$WORK/subseed" 2>/dev/null
( cd "$WORK/subseed"; echo s > s.txt; git add s.txt; git commit -q -m s; git push -q -u origin main )
worktree s_sub zero
( cd "$WORK/wt-s_sub"; git submodule add -q "$WORK/subo.git" mod; git commit -q -m sub )
SUB="$WORK/wt-s_sub/mod"
# intact <label>: done stopped with everything in place and no sudo.
intact() {
  { [[ -d "$WORK/wt-s_sub" ]] && listed "$WORK/wt-s_sub"; } || fail "$1: the worktree was touched$(show)"
  has_branch s_sub || fail "$1: the branch was deleted$(show)"
  [[ -f "$DIR/s_sub.md" ]] || fail "$1: the handoff was removed$(show)"
  no_sudo || fail "$1: sudo was called$(show)"
}

touch "$SUB/u"
run "" "$WORK/wt-s_sub" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "submodule, dirty: expected exit 1, got $RC$(show)"
grep -q "mod" "$WORK/err" || fail "submodule, dirty: the submodule is not named$(show)"
intact "submodule, dirty"
rm "$SUB/u"
pass "dirt inside a submodule stops done before removal, naming it"

( cd "$SUB"; echo 2 > two.txt; git add two.txt; git commit -q -m two )
( cd "$WORK/wt-s_sub"; git add mod; git commit -q -m bump )
run "" "$WORK/wt-s_sub" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "submodule, unpushed: expected exit 1, got $RC$(show)"
grep -q "no remote branch or tag" "$WORK/err" || fail "submodule, unpushed: expected the unpushed line$(show)"
grep -qx "mod" "$WORK/err" || fail "submodule, unpushed: the submodule is not named$(show)"
intact "submodule, unpushed"
git -C "$SUB" push -q origin HEAD:refs/heads/main
pass "an unpushed submodule commit stops done before removal, naming the submodule"

( cd "$SUB"; git checkout -q --detach; echo 3 > three.txt; git add three.txt; git commit -q -m three
  git checkout -q HEAD~1 2>/dev/null )
orphan="$(git -C "$SUB" rev-parse 'HEAD@{1}')"
run "" "$WORK/wt-s_sub" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "submodule, orphaned: expected exit 1, got $RC$(show)"
grep -qx "mod" "$WORK/err" || fail "submodule, orphaned: the submodule is not named$(show)"
intact "submodule, orphaned"
git -C "$SUB" push -q origin "$orphan:refs/heads/orphan"
pass "a submodule commit only in the reflog stops done before removal"

( cd "$SUB"; git checkout -q --detach; echo 4 > four.txt; git add four.txt; git commit -q -m four
  git checkout -q HEAD~1 2>/dev/null )
lost="$(git -C "$SUB" rev-parse 'HEAD@{1}')"
git -C "$WORK/wt-s_sub" submodule deinit -q -f mod
run "" "$WORK/wt-s_sub" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "submodule, deinit'ed: expected exit 1, got $RC$(show)"
grep -qx "mod" "$WORK/err" || fail "submodule, deinit'ed: the clone is not named$(show)"
intact "submodule, deinit'ed"
git -C "$WORK/wt-s_sub" submodule update -q --init
git -C "$SUB" push -q origin "$lost:refs/heads/lost"
pass "a commit in a deinit'ed submodule's clone stops done before removal"

echo "$WORK/wt-s_sub/late.txt" > "$LATE"
run "k" "$WORK/wt-s_sub" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "submodule, late write: expected exit 1, got $RC$(show)"
grep -q "late.txt" "$WORK/err" || fail "submodule, late write: the file is not named$(show)"
grep -q "Nothing was deleted" "$WORK/err" || fail "submodule, late write: should say nothing was deleted$(show)"
intact "submodule, late write"
[[ -f "$WORK/wt-s_sub/late.txt" ]] || fail "submodule, late write: the file was deleted$(show)"
: > "$LATE"; rm "$WORK/wt-s_sub/late.txt"
pass "a file written after the checks stops the submodule retry, nothing deleted"

git -C "$MACHINE" merge -q --ff-only s_sub
git -C "$MACHINE" push -q origin main
git -C "$MACHINE" worktree lock --reason "smoke" "$WORK/wt-s_sub"
run "y" "$WORK/wt-s_sub" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "submodule, locked: expected exit 1, got $RC$(show)"
grep -q "locked" "$WORK/err" || fail "submodule, locked: git's message should be shown$(show)"
grep -q "Nothing was deleted" "$WORK/err" || fail "submodule, locked: should say nothing was deleted$(show)"
intact "submodule, locked"
[[ -f "$SUB/two.txt" ]] || fail "submodule, locked: the submodule checkout was touched$(show)"
git -C "$MACHINE" worktree unlock "$WORK/wt-s_sub"
pass "a locked worktree with a submodule aborts, nothing deleted, no sudo"

( cd "$SUB"; git checkout -q --detach; echo 5 > five.txt; git add five.txt; git commit -q -m five
  git tag v1; git push -q origin v1; git checkout -q HEAD~1 2>/dev/null )
touch "$DIR/s_sub.plan.md"; printf '{"stage":"pr_open"}\n' > "$DIR/s_sub.state.json"
run "" "$WORK/wt-s_sub" cdd-worktree-done
[[ $RC -eq 0 ]] || fail "submodule, clean: exited $RC$(show)"
[[ ! -e "$WORK/wt-s_sub" ]] || fail "submodule, clean: the worktree is still there$(show)"
! listed "$WORK/wt-s_sub" || fail "submodule, clean: still in git worktree list$(show)"
[[ ! -e "$MACHINE/.git/worktrees/wt-s_sub" ]] || fail "submodule, clean: its git dir (and submodule clone) is still there$(show)"
! has_branch s_sub || fail "submodule, clean: the branch was not deleted$(show)"
[[ ! -e "$DIR/s_sub.md" && ! -e "$DIR/s_sub.plan.md" && ! -e "$DIR/s_sub.state.json" ]] \
  || fail "submodule, clean: handoff, plan or state was kept$(show)"
no_sudo || fail "submodule, clean: sudo was called$(show)"
pass "a clean worktree with a submodule, one commit only on a remote tag, is removed with its branch, handoff, plan and state"

if [[ "$(id -u)" != 0 ]]; then
  worktree s_perm zero
  git -C "$WORK/wt-s_perm" submodule update -q --init 2>/dev/null
  [[ -f "$WORK/wt-s_perm/mod/s.txt" ]] || fail "submodule, permission: fixture has no populated submodule"
  mkdir -p "$WORK/wt-s_perm/build/sub"; touch "$WORK/wt-s_perm/build/sub/x"
  chmod 555 "$WORK/wt-s_perm/build/sub"
  run "y" "$WORK/wt-s_perm" cdd-worktree-done
  [[ $RC -eq 0 ]] || fail "submodule, permission: exited $RC$(show)"
  grep -qxF "rm -rf $WORK/wt-s_perm" "$SUDO_LOG" || fail "submodule, permission: expected sudo rm -rf on the worktree root$(show)"
  [[ ! -e "$WORK/wt-s_perm" ]] || fail "submodule, permission: the worktree is still there$(show)"
  ! listed "$WORK/wt-s_perm" || fail "submodule, permission: not pruned from git worktree list$(show)"
  pass "a permission error on a worktree with a submodule still offers sudo rm -rf"
fi

# --- branch resolution ---------------------------------------------------------

# 6. Merged by ancestry: -d, handoff removed.
worktree f_anc zero
run "" "$WORK/wt-f_anc" cdd-worktree-done
[[ $RC -eq 0 ]] || fail "ancestry: exited $RC$(show)"
! has_branch f_anc || fail "ancestry: the branch was not deleted$(show)"
[[ ! -e "$DIR/f_anc.md" ]] || fail "ancestry: the handoff was kept$(show)"
pass "a branch merged by ancestry is deleted with its handoff"

# 7. Squash-merged, head_sha is the local tip: force-deleted.
worktree f_sq; echo f_sq >> "$MERGED"; echo match > "$HEADMODE"
run "" "$WORK/wt-f_sq" cdd-worktree-done
[[ $RC -eq 0 ]] || fail "squash, match: exited $RC$(show)"
grep -q "squash-merged via PR #7, force-deleting" "$WORK/out" || fail "squash, match: expected the force-delete line$(show)"
! has_branch f_sq || fail "squash, match: the branch was not deleted$(show)"
[[ ! -e "$DIR/f_sq.md" ]] || fail "squash, match: the handoff was kept$(show)"
pass "a merged PR whose head is the local tip force-deletes the branch"

# 7b. Squash-merged, the PR's head is ahead of the local tip (a commit pushed from
# another clone, never fetched here): it contains every local commit, so force-deleted.
worktree f_behind
git -C "$WORK/wt-f_behind" push -q origin f_behind
( cd "$WORK/seed"; git fetch -q origin f_behind; git checkout -q -b f_behind FETCH_HEAD
  echo more > more.txt; git add more.txt; git commit -q -m more; git push -q origin f_behind; git checkout -q main )
ahead="$(git -C "$WORK/seed" rev-parse refs/heads/f_behind)"
! git -C "$MACHINE" cat-file -e "$ahead^{commit}" 2>/dev/null || fail "behind: fixture already has the PR head"
echo f_behind >> "$MERGED"; echo "$ahead" > "$HEADMODE"
run "" "$WORK/wt-f_behind" cdd-worktree-done
[[ $RC -eq 0 ]] || fail "squash, behind: exited $RC$(show)"
grep -q "squash-merged via PR #7, force-deleting" "$WORK/out" || fail "squash, behind: expected the force-delete line$(show)"
! has_branch f_behind || fail "squash, behind: the branch was not deleted$(show)"
pass "a merged PR whose head descends from the local tip force-deletes the branch"

# 8. Merged PR at other commits (a reused name): the prompt; keep keeps everything.
worktree f_mm; echo f_mm >> "$MERGED"; echo mismatch > "$HEADMODE"
tip="$(git -C "$MACHINE" rev-parse refs/heads/f_mm)"
run "k" "$WORK/wt-f_mm" cdd-worktree-done
[[ $RC -eq 0 ]] || fail "squash, mismatch: exited $RC$(show)"
grep -q "merged PR #7 is for other commits than its tip" "$WORK/out" || fail "squash, mismatch: expected the mismatch line$(show)"
grep -q "${FOREIGN_SHA:0:12}.*${tip:0:12}" "$WORK/err" || fail "squash, mismatch: both commits should be named$(show)"
! grep -q "force-deleting" "$WORK/out" || fail "squash, mismatch: force-deleted$(show)"
has_branch f_mm || fail "squash, mismatch: the branch was deleted$(show)"
[[ -f "$DIR/f_mm.md" ]] || fail "squash, mismatch: the handoff was removed$(show)"
pass "a merged PR at other commits than the tip falls to the prompt, never force-deletes"

# 9. Merged PR with no head_sha: unconfirmed, the prompt.
worktree f_nohead; echo f_nohead >> "$MERGED"; echo missing > "$HEADMODE"
run "k" "$WORK/wt-f_nohead" cdd-worktree-done
[[ $RC -eq 0 ]] || fail "squash, no head: exited $RC$(show)"
grep -q "did not report its head commit" "$WORK/out" || fail "squash, no head: expected the unconfirmed line$(show)"
has_branch f_nohead || fail "squash, no head: the branch was deleted$(show)"
[[ -f "$DIR/f_nohead.md" ]] || fail "squash, no head: the handoff was removed$(show)"
pass "a merged PR reporting no head commit falls to the prompt"

# 10. No merged PR: the prompt; abort keeps the branch — and the worktree, since the
# branch is decided before anything is removed.
worktree f_open
run "a" "$WORK/wt-f_open" cdd-worktree-done
[[ $RC -eq 1 ]] || fail "unmerged, abort: expected exit 1, got $RC$(show)"
grep -q "has no merged PR" "$WORK/out" || fail "unmerged, abort: expected the no-merged-PR line$(show)"
grep -q "Nothing was removed" "$WORK/err" || fail "unmerged, abort: expected the nothing-removed line$(show)"
{ [[ -d "$WORK/wt-f_open" ]] && listed "$WORK/wt-f_open"; } || fail "unmerged, abort: the worktree was removed$(show)"
has_branch f_open || fail "unmerged, abort: the branch was deleted$(show)"
[[ -f "$DIR/f_open.md" ]] || fail "unmerged, abort: the handoff was removed$(show)"
pass "an unmerged branch falls to the prompt, and abort keeps it and its worktree"

# 11. A head mismatch closes no issue, even when the human deletes the branch.
worktree f_mmd; echo f_mmd >> "$MERGED"; echo mismatch > "$HEADMODE"
printf '{"stage":"pr_open","issue_refs":["#5"]}\n' > "$DIR/f_mmd.state.json"
run "d" "$WORK/wt-f_mmd" cdd-worktree-done
[[ $RC -eq 0 ]] || fail "mismatch, delete: exited $RC$(show)"
! has_branch f_mmd || fail "mismatch, delete: the branch should be deleted by the human's choice$(show)"
grep -qF "Not closing #5: merged PR #7 is for other commits than 'f_mmd'." "$WORK/out" \
  || fail "mismatch, delete: expected the not-closing line$(show)"
pass "a head mismatch closes no issue, even when the branch is deleted"

# 12. Project-rung adapters: the feature worktree's own .cdd/ binds both, through
# relative symlinks that die with it. The machine-rung code host stays installed and
# must lose; its body is reused with a logging line, so only the rung differs.
PROJ_LOG="$WORK/proj.log"; export PROJ_LOG
worktree p_sq zero
( cd "$WORK/wt-p_sq"
  mkdir -p tools .cdd
  # shellcheck disable=SC2016  # the logging lines are written verbatim into the stubs
  { echo '#!/usr/bin/env bash'; echo 'echo "code-host $*" >> "$PROJ_LOG"'
    tail -n +2 "$HOME_A/.cdd/adapters/code-host"; } > tools/code-host
  cat > tools/tracker <<'STUB'
#!/usr/bin/env bash
echo "tracker $*" >> "$PROJ_LOG"
case "$1" in
  describe) echo '{"capability":"tracker","contract":1,"backend":"stub","ref_pattern":"^#[0-9]+$","verbs":["issue-transition"]}' ;;
  issue-transition) echo "{\"ref\":\"$2\",\"state\":\"closed\",\"changed\":true}" ;;
  *) exit 3 ;;
esac
STUB
  chmod +x tools/code-host tools/tracker
  ln -s ../tools/code-host .cdd/code-host; ln -s ../tools/tracker .cdd/tracker
  git add tools .cdd; git commit -q -m p_sq )
printf '{"stage":"pr_open","issue_refs":["#9"]}\n' > "$DIR/p_sq.state.json"
echo p_sq >> "$MERGED"; echo match > "$HEADMODE"
run "" "$WORK/wt-p_sq" cdd-worktree-done
[[ $RC -eq 0 ]] || fail "project rung: exited $RC$(show)"
grep -q "^code-host pr-merged p_sq " "$PROJ_LOG" || fail "project rung: pr-merged missed it$(cat "$PROJ_LOG")$(show)"
grep -qx "tracker issue-transition #9 closed" "$PROJ_LOG" || fail "project rung: #9 not closed through it$(show)"
grep -qx "issue #9: closed" "$WORK/out" || fail "project rung: expected the closed line$(show)"
! grep -q "\[d\]elete" "$WORK/out" || fail "project rung: the prompt was shown$(show)"
{ ! has_branch p_sq && [[ ! -e "$WORK/wt-p_sq" && ! -e "$DIR/p_sq.state.json" ]]; } \
  || fail "project rung: something was kept$(show)"
pass "project-rung adapters: a squash-merged branch is force-deleted, its issue closed"

echo "all worktree-done checks passed"
