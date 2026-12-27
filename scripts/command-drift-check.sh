#!/usr/bin/env bash
# Render-then-diff drift check between the CDD repo's own .claude/ (commands, agents, hooks,
# settings.json, cdd-helper-needs) and the template/.claude/ copies it ships.
#
# The template is rendered with this repo's own identifier (dir "cdd"), so expected
# substitution drift cancels out. What remains is a defect unless the file is listed in
# scripts/command-drift-whitelist.txt: whole files only, command, agent and hook entries by
# basename. This repo's additions to a shipped command live in .cdd/extensions/ (ADR 0020).
#
# Also asserts:
#   - the handoff schema block is identical, line for line, between the process doc (§2.6)
#     and .claude/commands/cdd-next-step.md; the render-diff covers the template copy.
#   - the plan-file schema block likewise, between the process doc (§2.15) and
#     .claude/commands/cdd-plan.md.
#   - no file under template/ hardcodes this repo's handoff directory (handoffs/cdd).
#   - both settings.json files parse as JSON (requires jq).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

WHITELIST="scripts/command-drift-whitelist.txt"
REPO_CMDS=".claude/commands"
PROCESS_DOC="doc/knowledge_base/claude-driven-development.md"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

./tools/bootstrap-cdd-project.sh --stage --name "CDD" --dir cdd \
  --path "$TMP/render" >/dev/null

whitelisted() {
  grep -qxF "$1" < <(grep -v '^[[:space:]]*#' "$WHITELIST" | grep -v '^[[:space:]]*$')
}

fail=0

# A directory missing on one side reads as empty, so every file on the other side is reported
# as one-sided.
for sub in commands agents hooks; do
  repo_dir=".claude/$sub"
  rendered_dir="$TMP/render/.claude/$sub"
  mapfile -t names < <(
    { ls -1 "$repo_dir" 2>/dev/null; ls -1 "$rendered_dir" 2>/dev/null; } | sort -u
  )

  for name in "${names[@]}"; do
    if whitelisted "$name"; then
      continue
    fi
    repo_f="$repo_dir/$name"
    rendered_f="$rendered_dir/$name"
    if [[ ! -f "$repo_f" ]]; then
      echo "DRIFT: $name exists only in template/.claude/$sub/" >&2
      fail=1
      continue
    fi
    if [[ ! -f "$rendered_f" ]]; then
      echo "DRIFT: $name exists only in .claude/$sub/" >&2
      fail=1
      continue
    fi
    if ! diff -u \
        --label "$repo_dir/$name" \
        --label "template/.claude/$sub/$name (rendered)" \
        "$repo_f" "$rendered_f"; then
      fail=1
    fi
  done
done

# The template's settings file is generated into every bootstrapped project, where a stray
# comma silently costs the project its permissions. A missing jq fails, never skips.
if ! command -v jq >/dev/null 2>&1; then
  echo "ERROR: jq is required to validate the settings JSON and is not installed" >&2
  fail=1
else
  for f in .claude/settings.json template/.claude/settings.json; do
    if ! jq empty "$f" 2>&1; then
      echo "ERROR: $f is not valid JSON (see above)" >&2
      fail=1
    fi
  done
fi

# The settings file: a CDD-only entry needs a whitelist line for the whole file.
if ! whitelisted ".claude/settings.json"; then
  if ! diff -u \
      --label ".claude/settings.json" \
      --label "template/.claude/settings.json (rendered)" \
      .claude/settings.json "$TMP/render/.claude/settings.json"; then
    fail=1
  fi
fi

# The helper-features file (ADR 0044): same render-then-diff, no whitelist.
if ! diff -u \
    --label ".claude/cdd-helper-needs" \
    --label "template/.claude/cdd-helper-needs (rendered)" \
    .claude/cdd-helper-needs "$TMP/render/.claude/cdd-helper-needs"; then
  fail=1
fi

# Rendered with dir `cdd`, a hardcoded `handoffs/cdd` is indistinguishable from
# `handoffs/<PROJECT_DIR>` and slips past every diff, so scan the template itself.
if grep -rnE 'handoffs/cdd([^A-Za-z0-9_-]|$)' template/ >&2; then
  echo "ERROR: this repo's handoff directory (handoffs/cdd) is hardcoded in template/ (see above); use handoffs/<PROJECT_DIR>" >&2
  fail=1
fi

# Print a schema block from its marker line (`# Task:` or `# Plan:`) to the end of its fenced
# code block. Whole, not just its headings: a placeholder line drifts as easily.
schema_block() {  # schema_block <marker> <file>
  awk -v marker="$1" 'index($0, marker) == 1 { in_schema = 1 }
       in_schema && /^```/ { exit }
       in_schema { print }' "$2"
}

doc_schema="$(schema_block '# Task:' "$PROCESS_DOC")"
cmd_schema="$(schema_block '# Task:' "$REPO_CMDS/cdd-next-step.md")"
if [[ -z "$doc_schema" ]]; then
  echo "ERROR: could not locate the handoff schema block in $PROCESS_DOC" >&2
  fail=1
elif [[ "$doc_schema" != "$cmd_schema" ]]; then
  echo "DRIFT: handoff schema block differs between $PROCESS_DOC and $REPO_CMDS/cdd-next-step.md" >&2
  diff <(printf '%s\n' "$doc_schema") <(printf '%s\n' "$cmd_schema") >&2 || true
  fail=1
fi

# The seam checker pins cdd-plan.md against its consumer; this pins it against the process doc.
doc_plan="$(schema_block '# Plan:' "$PROCESS_DOC")"
cmd_plan="$(schema_block '# Plan:' "$REPO_CMDS/cdd-plan.md")"
if [[ -z "$doc_plan" ]]; then
  echo "ERROR: could not locate the plan-file schema block in $PROCESS_DOC" >&2
  fail=1
elif [[ "$doc_plan" != "$cmd_plan" ]]; then
  echo "DRIFT: plan-file schema block differs between $PROCESS_DOC and $REPO_CMDS/cdd-plan.md" >&2
  diff <(printf '%s\n' "$doc_plan") <(printf '%s\n' "$cmd_plan") >&2 || true
  fail=1
fi

if [[ "$fail" -ne 0 ]]; then
  echo "command-set drift detected" >&2
  exit 1
fi
echo "command-set drift: clean"
