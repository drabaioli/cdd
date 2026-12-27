#!/usr/bin/env bash
# Contract checks for scripts/command-drift-check.sh, the drift gate.
#
# A checker whose diff silently stopped covering a file reports "clean" forever, so this
# mutation-tests it (doc/architecture/overview.md): break one thing at a time in a throwaway
# copy of the working tree and require the checker to fail, naming what it caught. Each of the
# checker's six checks gets at least one mutation:
#   1. Command-set diff: a repo command, agent definition or hook diverges from its template
#      counterpart.
#   2. Command-set membership: a command or an agent definition exists on only one side.
#   3. Settings JSON validity: both settings files gain the same syntax error, so they still
#      match each other and only the jq parse can catch it.
#   4. Settings diff: .claude/settings.json diverges from the rendered template.
#   5. Schema blocks: the process doc's handoff and plan-file schema blocks each lose a
#      heading, or have a placeholder line reworded.
#   6. Template slug leak: the template hardcodes this repo's handoff directory (handoffs/cdd).
#
# Three controls must PASS: an unmutated copy (else every "detection" could be a checker that
# fails on everything), a whitelisted one-sided command, and a whitelisted settings.json
# divergence.
#
# Requires jq; a missing jq fails, never skips. The real tree is never mutated.
#
# Usage: scripts/command-drift-assert.sh   (no arguments; no side effects outside $TMPDIR)

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT" || exit 1

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
MASTER="$WORK/master"
SANDBOX="$WORK/sandbox"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

command -v jq >/dev/null 2>&1 || fail "jq is required and not installed"

CHECKER="scripts/command-drift-check.sh"
WHITELIST="scripts/command-drift-whitelist.txt"
PROCESS_DOC="doc/knowledge_base/claude-driven-development.md"
SETTINGS=".claude/settings.json"
TPL_SETTINGS="template/.claude/settings.json"
# Files the template ships too, so they exist on both sides of every comparison below.
SHARED_CMD="cdd-plan.md"
SHARED_AGENT="cdd-researcher.md"
SHARED_HOOK="cdd-test-guard.sh"

# --- The throwaway tree -------------------------------------------------------
# Everything but .git, which in a worktree is a *file*: copying it would hand the sandbox a
# dangling gitdir. The checker does not read git, so the sandbox needs no repo.
mkdir -p "$MASTER"
find . -mindepth 1 -maxdepth 1 ! -name .git -exec cp -a {} "$MASTER/" \; \
  || fail "could not copy the working tree into the sandbox"

fresh_sandbox() {
  rm -rf "$SANDBOX"
  cp -a "$MASTER" "$SANDBOX" || fail "could not refresh the sandbox"
}

# Runs the *sandbox's* checker, which derives its repo root from its own path and so reads the
# mutated tree. Output lands in $OUT, status in $STATUS.
run_drift_check() {
  OUT="$("$SANDBOX/$CHECKER" 2>&1)"
  STATUS=$?
}

expect_pass() {  # expect_pass <label>
  run_drift_check
  [[ $STATUS -eq 0 ]] \
    || fail "$1: the drift check should have passed but exited $STATUS: $OUT"
  pass "$1"
}

expect_fail() {  # expect_fail <label> <needle>
  run_drift_check
  [[ $STATUS -ne 0 ]] \
    || fail "$1: the drift check passed on a deliberately broken tree — the check is not firing"
  grep -qF -- "$2" <<<"$OUT" \
    || fail "$1: the drift check failed, but not with '$2'. It reported: $OUT"
  pass "$1"
}

# Rewrite a sandbox file through an awk program; `sed -i` differs between GNU and BSD.
sandbox_awk() {  # sandbox_awk <awk program> <repo-relative path>
  local prog="$1" path="$SANDBOX/$2"
  awk "$prog" "$path" > "$path.new" || fail "could not rewrite $2 in the sandbox"
  mv "$path.new" "$path" || fail "could not replace $2 in the sandbox"
}

# Insert a line after the settings file's `"allow": [` line. The text carries quotes of its
# own, so it rides an awk variable.
insert_after_allow() {  # insert_after_allow <line> <repo-relative path>
  local line="$1" path="$SANDBOX/$2"
  awk -v ins="$line" '{ print } /"allow": \[/ && !done { print ins; done = 1 }' "$path" \
    > "$path.new" || fail "could not rewrite $2 in the sandbox"
  mv "$path.new" "$path" || fail "could not replace $2 in the sandbox"
}

# Delete the first `## ` heading inside a schema block, keyed on its opening line.
drop_schema_heading() {  # drop_schema_heading <block marker> <repo-relative path>
  sandbox_awk "/^$1/ { in_schema = 1 } in_schema && /^## / && !dropped { dropped = 1; next } { print }" "$2"
}

# Reword the first non-heading, non-blank line after the block's first `## ` heading,
# leaving every heading intact.
reword_schema_line() {  # reword_schema_line <block marker> <repo-relative path>
  sandbox_awk "/^$1/ { in_schema = 1 } in_schema && /^## / { seen = 1; print; next } in_schema && seen && !done && NF { print \"<assert-only reworded placeholder>\"; done = 1; next } { print }" "$2"
}

# --- Control: an unmutated copy passes ----------------------------------------
fresh_sandbox
expect_pass "control: an unmutated tree passes"

# --- Check 1: command-set diff -------------------------------------------------
fresh_sandbox
printf '\nassert-only drift probe.\n' >> "$SANDBOX/.claude/commands/$SHARED_CMD"
expect_fail "check 1 catches a repo command diverging from the template" \
  "template/.claude/commands/$SHARED_CMD (rendered)"

# --- Check 2: command-set membership -------------------------------------------
fresh_sandbox
printf '# assert-only probe command\n' > "$SANDBOX/.claude/commands/cdd-probe.md"
expect_fail "check 2 catches a command present on only one side" \
  "DRIFT: cdd-probe.md exists only in .claude/commands/"

# --- Checks 1 and 2 cover agent definitions too ---------------------------------
fresh_sandbox
printf '\nassert-only drift probe.\n' >> "$SANDBOX/.claude/agents/$SHARED_AGENT"
expect_fail "check 1 catches a repo agent definition diverging from the template" \
  "template/.claude/agents/$SHARED_AGENT (rendered)"

fresh_sandbox
rm "$SANDBOX/template/.claude/agents/$SHARED_AGENT" \
  || fail "could not remove the template agent definition in the sandbox"
expect_fail "check 2 catches an agent definition present on only one side" \
  "DRIFT: $SHARED_AGENT exists only in .claude/agents/"

# --- Check 1 covers hooks too ----------------------------------------------------
fresh_sandbox
printf '\n# assert-only drift probe.\n' >> "$SANDBOX/.claude/hooks/$SHARED_HOOK"
expect_fail "check 1 catches a repo hook diverging from the template" \
  "template/.claude/hooks/$SHARED_HOOK (rendered)"

# --- Control: the command whitelist silences it --------------------------------
fresh_sandbox
printf '# assert-only probe command\n' > "$SANDBOX/.claude/commands/cdd-probe.md"
printf 'cdd-probe.md\n' >> "$SANDBOX/$WHITELIST"
expect_pass "control: a whitelisted one-sided command passes"

# --- Check 6: this repo's handoff slug hardcoded in the template ---------------
# The template copy renders back to what the repo copy says, so the settings diff stays clean
# and only the slug scan can fail.
fresh_sandbox
sandbox_awk '!done && sub(/handoffs\/<PROJECT_DIR>/, "handoffs/cdd") { done = 1 } { print }' \
  "$TPL_SETTINGS"
expect_fail "check 6 catches this repo's handoff directory hardcoded in the template" \
  "handoff directory (handoffs/cdd) is hardcoded in template/"

# --- Check 4: settings divergence ----------------------------------------------
fresh_sandbox
insert_after_allow '      "Bash(true *)",' "$SETTINGS"
expect_fail "check 4 catches .claude/settings.json diverging from the template" \
  "template/.claude/settings.json (rendered)"

# --- Control: the whitelist silences it, by whole file --------------------------
fresh_sandbox
insert_after_allow '      "Bash(true *)",' "$SETTINGS"
printf '%s\n' "$SETTINGS" >> "$SANDBOX/$WHITELIST"
expect_pass "control: a whitelisted settings.json divergence passes"

# --- Check 3: settings JSON validity -------------------------------------------
# The same syntax error in both copies, so the diff stays green and only the jq parse can
# catch it.
fresh_sandbox
insert_after_allow ',' "$SETTINGS"
insert_after_allow ',' "$TPL_SETTINGS"
expect_fail "check 3 catches a syntax error present in both settings copies" \
  "is not valid JSON"

# --- Check 5: schema-block contracts -------------------------------------------
# Mutate the process doc, not the command file, so the command-set diff stays clean and only
# the schema check can fire.
fresh_sandbox
drop_schema_heading '# Task:' "$PROCESS_DOC"
expect_fail "check 5 catches a dropped handoff schema heading" \
  "handoff schema block differs"

fresh_sandbox
drop_schema_heading '# Plan:' "$PROCESS_DOC"
expect_fail "check 5 catches a dropped plan-file schema heading" \
  "plan-file schema block differs"

fresh_sandbox
reword_schema_line '# Task:' "$PROCESS_DOC"
expect_fail "check 5 catches a reworded handoff schema placeholder" \
  "handoff schema block differs"

fresh_sandbox
reword_schema_line '# Plan:' "$PROCESS_DOC"
expect_fail "check 5 catches a reworded plan-file schema placeholder" \
  "plan-file schema block differs"

echo "command-drift contract: clean"
