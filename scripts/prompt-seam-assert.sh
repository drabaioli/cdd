#!/usr/bin/env bash
# Contract checks for scripts/prompt-seam-check.sh, the prompt-seam gate.
#
# A checker whose patterns silently stopped matching reports "clean" forever, so this
# mutation-tests it (doc/architecture/overview.md): break one seam at a time in a throwaway
# copy of the working tree and require the checker to fail, naming the seam. Each of the
# checker's 13 checks gets at least one mutation:
#   1. Command-name resolution: a markdown file references a command that does not exist.
#   2. Issue-ref contract: cdd-next-step.md stops recording the refs; cdd-pre-pr.md stops
#      deriving close lines, stops marking partial refs, or loses its §11 close-line block.
#   3. Path-existence linter: CLAUDE.md, then the process doc, gains a backticked path to a
#      missing file.
#   4. Required sections: cdd-pre-pr.md loses a load-bearing heading; cdd-next-step.md loses
#      its checkout-freshness precondition.
#   5. Gate count: CLAUDE.md's stated count stops matching `ci.sh list`.
#   6. Engineering floor: the template contract gains a practice row that cdd-bootstrap.md's
#      discovery bullet does not ask about.
#   7. Plan-file sections: cdd-implement.md stops naming a section cdd-plan.md still writes.
#   8. Lane marker: cdd-worktree.sh stops routing the resume path to /cdd-small-change while
#      still routing the launch path.
#   9. Eligibility heuristic: cdd-small-change.md rewords the pinned sentence.
#  10. Code-host callers: cdd-process-pr.md stops naming `pr-comments`; cdd-pre-pr.md stops
#      naming `pr-edit`.
#  11. Retrofit task record: cdd-retrofit.md recommends `git worktree remove` again.
#  12. Extension points: a template command stops naming its extension file; `<check runner
#      command>` reappears in one; cdd-implement.md stops naming the runner `CLAUDE.md`
#      declares; this repo's pre-PR extension names a step its command lacks.
#  13. Seam-check count: the checker gains a check the prose does not count.
#
# Three controls must PASS: an unmutated copy (else every "detection" could be a checker that
# fails on everything), a whitelisted dangling reference (the escape hatch), and a renumbered
# load-bearing heading (the title-matching tolerance).
#
# One structural assertion: the check registry and the check functions pair up in both
# directions, since a function nobody registered never runs.
#
# The real tree is never mutated.
#
# Usage: scripts/prompt-seam-assert.sh   (no arguments; no side effects outside $TMPDIR)

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT" || exit 1

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
MASTER="$WORK/master"
SANDBOX="$WORK/sandbox"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

# --- The throwaway tree -------------------------------------------------------
# Everything but .git, which in a worktree is a *file*: copying it would hand the sandbox a
# dangling gitdir. The checker runs `git ls-files`, so the sandbox is a repo of its own.
mkdir -p "$MASTER"
find . -mindepth 1 -maxdepth 1 ! -name .git -exec cp -a {} "$MASTER/" \; \
  || fail "could not copy the working tree into the sandbox"
git -c init.defaultBranch=main init -q "$MASTER" || fail "git init failed in the sandbox"
git -C "$MASTER" add -A || fail "git add failed in the sandbox"

fresh_sandbox() {
  rm -rf "$SANDBOX"
  cp -a "$MASTER" "$SANDBOX" || fail "could not refresh the sandbox"
}

# Runs the *sandbox's* checker, which derives its repo root from its own path and so reads the
# mutated tree. Output lands in $OUT, status in $STATUS.
run_seam_check() {
  OUT="$("$SANDBOX/scripts/prompt-seam-check.sh" 2>&1)"
  STATUS=$?
}

expect_pass() {  # expect_pass <label>
  run_seam_check
  [[ $STATUS -eq 0 ]] \
    || fail "$1: the seam check should have passed but exited $STATUS: $OUT"
  pass "$1"
}

expect_fail() {  # expect_fail <label> <needle>
  run_seam_check
  [[ $STATUS -ne 0 ]] \
    || fail "$1: the seam check passed on a deliberately broken tree — the check is not firing"
  grep -qF -- "$2" <<<"$OUT" \
    || fail "$1: the seam check failed, but not with '$2'. It reported: $OUT"
  pass "$1"
}

# Rewrite a file in the sandbox through a filter; `sed -i` differs between GNU and BSD.
sandbox_sed() {  # sandbox_sed <expr> <repo-relative path>
  local expr="$1" path="$SANDBOX/$2"
  sed -E "$expr" "$path" > "$path.new" || fail "could not rewrite $2 in the sandbox"
  mv "$path.new" "$path" || fail "could not replace $2 in the sandbox"
}

CMDS=".claude/commands"
CHECKER="scripts/prompt-seam-check.sh"

# --- Structural: the registry and the check functions agree -------------------
# Both ways: a slug with no body cannot run, and a body with no slug silently never runs.
# Against the real checker, not the sandbox.
mapfile -t slugs < <("./$CHECKER" list)
[[ ${#slugs[@]} -gt 0 ]] || fail "$CHECKER list printed no checks"

for slug in "${slugs[@]}"; do
  fn="check_${slug//-/_}"
  grep -qE "^${fn}\(\) \{" "$CHECKER" \
    || fail "check '$slug' has no ${fn}() function in $CHECKER"
done
pass "${#slugs[@]} checks listed, each with a matching check function"

while IFS= read -r fn; do
  slug="${fn#check_}"
  slug="${slug//_/-}"
  grep -qxF -- "$slug" < <(printf '%s\n' "${slugs[@]}") \
    || fail "orphan function ${fn}() in $CHECKER: '$slug' is not in the check registry"
done < <(grep -oE '^check_[a-z_]+\(\)' "$CHECKER" | sed 's/()$//')
pass "no orphan check functions"

# --- Control: an unmutated copy passes ----------------------------------------
# Every expect_fail below is only meaningful because this one holds.
fresh_sandbox
expect_pass "control: an unmutated copy of the tree passes"

# --- Check 1: dangling command reference --------------------------------------
fresh_sandbox
printf 'Run /cdd-totally-bogus to do the thing.\n' > "$SANDBOX/seam-probe.md"
expect_fail "check 1 catches a dangling command reference" "dangling command reference /cdd-totally-bogus"

# --- Control: the whitelist still silences one --------------------------------
fresh_sandbox
printf 'Run /cdd-totally-bogus to do the thing.\n' > "$SANDBOX/seam-probe.md"
printf '# Assert-only probe token.\n/cdd-totally-bogus\n' >> "$SANDBOX/scripts/prompt-seam-whitelist.txt"
expect_pass "control: a whitelisted dangling reference is silenced"

# --- Check 2: issue-ref contract -----------------------------------------------
# One case per needle, so a checker that kept only some of them is caught. The rewrites are
# global because cdd-pre-pr.md names each token more than once.
fresh_sandbox
sandbox_sed 's/cdd-state issue-refs/cdd-state note-refs/g' "$CMDS/cdd-next-step.md"
expect_fail "check 2 catches a producer that stops recording the issue refs" \
  "no longer records the refs with cdd-state issue-refs"

fresh_sandbox
sandbox_sed 's/issue-close-token/issue-closing-phrase/g' "$CMDS/cdd-pre-pr.md"
expect_fail "check 2 catches a consumer that stops deriving close lines" \
  "no longer derives close lines via issue-close-token"

fresh_sandbox
sandbox_sed 's/cdd-state partial-refs/cdd-state mark-refs/g' "$CMDS/cdd-pre-pr.md"
expect_fail "check 2 catches a pre-PR that stops marking partial refs" \
  "no longer marks partial refs with cdd-state partial-refs"

# The consumer half must be pinned to the §11 block that does the work, not to the prose in
# .cdd/extensions/cdd-pre-pr.md that quotes the same tokens. Deleting §11 alone tells the two
# apart.
fresh_sandbox
# shellcheck disable=SC2016  # `$d` is sed's last-line address, not a shell expansion
sandbox_sed '/^\*\*Close lines\.\*\* The body carries one close line per reference/,$d' \
  "$CMDS/cdd-pre-pr.md"
expect_fail "check 2 is not satisfied by its own documentation" \
  "no longer reads the refs back with cdd-state get issue_refs"

# --- Check 3: path-existence linter -------------------------------------------
fresh_sandbox
# SC2016: the backticks are literal markdown; the check only looks at backticked tokens.
# shellcheck disable=SC2016
printf '\nSee `scripts/definitely-not-here.sh` for details.\n' >> "$SANDBOX/CLAUDE.md"
expect_fail "check 3 catches a backticked path to a missing file" \
  "broken path reference in CLAUDE.md"

# Its own case: dropping the process doc from the checker's file list would leave the
# CLAUDE.md mutation above still caught.
fresh_sandbox
# shellcheck disable=SC2016
printf '\nSee `doc/architecture/adr/9999-not-a-real-adr.md` for details.\n' \
  >> "$SANDBOX/doc/knowledge_base/claude-driven-development.md"
expect_fail "check 3 covers the process doc, not just the prompts and root indexes" \
  "broken path reference in doc/knowledge_base/claude-driven-development.md"

# --- Check 4: required-section presence ---------------------------------------
fresh_sandbox
sandbox_sed '/^## 10\. Commit reconciliation edits$/d' "$CMDS/cdd-pre-pr.md"
expect_fail "check 4 catches a dropped load-bearing heading" \
  "missing required heading in $CMDS/cdd-pre-pr.md: Commit reconciliation edits"

# The freshness precondition has no downstream artifact, so nothing else would notice its
# removal.
fresh_sandbox
sandbox_sed '/^## 0a\. Verify the checkout is current$/d' "$CMDS/cdd-next-step.md"
expect_fail "check 4 catches a dropped checkout-freshness precondition" \
  "missing required heading in $CMDS/cdd-next-step.md: Verify the checkout is current"

# --- Control: a renumbered heading still passes --------------------------------
# Headings are pinned by title, not by step number (issue #64), so inserting a step above a
# load-bearing one must be a no-op.
fresh_sandbox
sandbox_sed 's/^## 10\. Commit reconciliation edits$/## 12. Commit reconciliation edits/' \
  "$CMDS/cdd-pre-pr.md"
grep -qF '## 12. Commit reconciliation edits' "$SANDBOX/$CMDS/cdd-pre-pr.md" \
  || fail "renumber control setup: cdd-pre-pr.md was not renumbered in the sandbox"
expect_pass "control: a renumbered load-bearing heading still passes"

# --- Check 5: gate-count contract ---------------------------------------------
# The true count comes from the registry, so adding a gate cannot turn this case into a no-op.
fresh_sandbox
count="$("$SANDBOX/scripts/ci.sh" list | grep -c .)"
[[ "$count" -gt 0 ]] || fail "check 5 setup: the sandbox runner listed no gates"
sandbox_sed "s/(^|[^0-9])$count gates/\\1$((count + 84)) gates/g" CLAUDE.md
grep -qE "(^|[^0-9])$count gates?([^a-z]|$)" "$SANDBOX/CLAUDE.md" \
  && fail "check 5 setup: CLAUDE.md still states the true gate count after mutation"
expect_fail "check 5 catches a stale gate count in the prose" \
  "gate-count drift in CLAUDE.md"

# --- Check 6: engineering-floor practice set -----------------------------------
# The realistic failure: a new practice is written into the contract and the discovery bullet
# is forgotten.
fresh_sandbox
printf '\n## Seam probe practice — Expected\n\nAssert-only probe row.\n' \
  >> "$SANDBOX/template/doc/knowledge_base/engineering-practices.md"
expect_fail "check 6 catches a contract practice the bootstrap discovery never asks about" \
  "carries the open practice 'Seam probe practice'"

# --- Check 7: plan-file section contract --------------------------------------
# Rename the section on the consumer side only; cdd-plan.md keeps writing `## Dead ends`.
fresh_sandbox
sandbox_sed 's/Dead ends/Abandoned leads/g' "$CMDS/cdd-implement.md"
grep -qF 'Dead ends' "$SANDBOX/$CMDS/cdd-implement.md" \
  && fail "check 7 setup: cdd-implement.md still names the section after mutation"
expect_fail "check 7 catches a plan-file section the consumer stopped naming" \
  "section 'Dead ends' is written by"

# --- Check 8: lane-marker contract --------------------------------------------
# Sever the resume path only (its guidance and its launch target). Nothing else would catch
# it: a lane that stops routing degrades to the standard lane, which looks like it works.
fresh_sandbox
sandbox_sed '/^cdd-worktree-resume\(\) \{/,/^\}/{s|run /cdd-small-change|run /cdd-plan|;s|next="/cdd-small-change"|next="/cdd-plan"|;}' \
  tools/cdd-worktree.sh
expect_fail "check 8 catches a lane consumer that stopped routing on one path" \
  "no longer routes a resumed task to /cdd-small-change"

# --- Check 9: eligibility-heuristic wording -----------------------------------
fresh_sandbox
sandbox_sed 's|If you can state the finished diff in one sentence|If the change is only a few lines|' \
  "$CMDS/cdd-small-change.md"
expect_fail "check 9 catches a command that reworded the lane heuristic" \
  "it no longer states the lane heuristic verbatim"

# --- Check 10: code-host callers -----------------------------------------------
fresh_sandbox
sandbox_sed 's/pr-comments/pr-xomments/g' "$CMDS/cdd-process-pr.md"
expect_fail "check 10 catches a code-host caller that stopped naming its verb" \
  "no longer calls \`pr-comments\`"

fresh_sandbox
sandbox_sed 's/pr-edit/pr-xdit/g' "$CMDS/cdd-pre-pr.md"
expect_fail "check 10 catches a pre-PR command that stopped editing the open PR" \
  "no longer calls \`pr-edit\`"

# --- Check 11: retrofit task record -------------------------------------------
# Revert the cleanup advice only, leaving the seed and the stage write in place.
fresh_sandbox
# shellcheck disable=SC2016  # literal markdown backticks and `$WT`, not shell expansions
sandbox_sed 's/run `cdd-worktree-done` from `\$WT`/run `git -C <target> worktree remove "$WT"`/' \
  "$CMDS/cdd-retrofit.md"
grep -qF 'worktree remove' "$SANDBOX/$CMDS/cdd-retrofit.md" \
  || fail "check 11 setup: cdd-retrofit.md does not recommend worktree remove after mutation"
expect_fail "check 11 catches retrofit recommending git worktree remove again" \
  "recommends \`git worktree remove\` again"

# --- Check 12: extension points ------------------------------------------------
# One case per half of the seam. First, a template command that stops naming its extension
# file.
fresh_sandbox
sandbox_sed 's#\.cdd/extensions/cdd-plan\.md#.cdd/extensions/plan.md#g' template/.claude/commands/cdd-plan.md
grep -qF '.cdd/extensions/cdd-plan.md' "$SANDBOX/template/.claude/commands/cdd-plan.md" \
  && fail "check 12 setup: cdd-plan.md still names its extension file after mutation"
expect_fail "check 12 catches a command that stopped reading its extension" \
  "extension point missing: template/.claude/commands/cdd-plan.md"

# A template command that stops asking for its extensions, or asks for another command's.
fresh_sandbox
sandbox_sed 's#cdd-extensions files cdd-plan#cdd-extensions files cdd-implement#g' template/.claude/commands/cdd-plan.md
grep -qF 'cdd-extensions files cdd-plan' "$SANDBOX/template/.claude/commands/cdd-plan.md" \
  && fail "check 12 setup: cdd-plan.md still asks for its own extensions after mutation"
expect_fail "check 12 catches a command that stopped asking for its extensions" \
  "extension query missing: template/.claude/commands/cdd-plan.md"

# The old fill-in placeholder coming back: the runner would be declared twice.
fresh_sandbox
sandbox_sed 's#<the check runner CLAUDE\.md declares>#<check runner command>#' template/.claude/commands/cdd-pre-pr.md
grep -qF '<check runner command>' "$SANDBOX/template/.claude/commands/cdd-pre-pr.md" \
  || fail "check 12 setup: cdd-pre-pr.md does not carry the old placeholder after mutation"
expect_fail "check 12 catches the runner placeholder reappearing in a command" \
  "carries <check runner command> again"

# A gate-running command that stops reading the runner from CLAUDE.md.
fresh_sandbox
sandbox_sed 's/check runner .CLAUDE\.md. declares/project check runner/g' template/.claude/commands/cdd-implement.md
grep -qF 'CLAUDE.md` declares' "$SANDBOX/template/.claude/commands/cdd-implement.md" \
  && fail "check 12 setup: cdd-implement.md still names the declared runner after mutation"
expect_fail "check 12 catches a command that stopped reading the declared runner" \
  "runner seam broken: template/.claude/commands/cdd-implement.md"

# This repo's own extension attaching to a step title its command does not have.
fresh_sandbox
sandbox_sed 's/^## Build & QA$/## Build and QA/' .cdd/extensions/cdd-pre-pr.md
grep -qxF '## Build and QA' "$SANDBOX/.cdd/extensions/cdd-pre-pr.md" \
  || fail "check 12 setup: the pre-PR extension heading was not renamed in the sandbox"
expect_fail "check 12 catches an extension heading that names no step" \
  "extension heading names no step: .cdd/extensions/cdd-pre-pr.md: Build and QA"

# --- Check 13: seam-check count ------------------------------------------------
# The mutation is a real check, not an edited number: one more registry entry and a matching
# no-op body leave the four prose sites (this file among them) one short. awk, not
# sandbox_sed: the function has to land before `main "$@"` to be parsed in time, and a `\n`
# in a sed replacement is GNU-only.
sandbox_add_probe_check() {
  local path="$SANDBOX/scripts/prompt-seam-check.sh"
  awk '
    /^CHECKS=\(/ && !entry { print; print "  \"seam-probe|assert-only probe check\""; entry = 1; next }
    /^main / && !body { print "check_seam_probe() { :; }"; print ""; body = 1 }
    { print }
  ' "$path" > "$path.new" || fail "could not add the probe check to the sandbox checker"
  mv "$path.new" "$path" || fail "could not replace the sandbox checker"
  chmod +x "$path" || fail "could not restore the sandbox checker's exec bit"
}

fresh_sandbox
sandbox_add_probe_check
# Captured first, not piped: `grep -q` exits on the first line, and under pipefail the
# writer's EPIPE fails the pipeline.
probe_list="$("$SANDBOX/scripts/prompt-seam-check.sh" list)"
grep -qxF seam-probe <<<"$probe_list" \
  || fail "check 13 setup: the probe check is not in the sandbox registry"
expect_fail "check 13 catches a check added without updating the prose" \
  "seam-count drift in"

echo "prompt-seam contract: clean"
