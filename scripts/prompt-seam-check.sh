#!/usr/bin/env bash
# Deterministic seam-contract checks for the CDD repo's own prompts (issue #23, ADR 0002).
#
# Slash commands hand artifacts to each other, and a one-sided edit to an artifact's shape can
# silently strand a downstream step. This pins those seams with grep/diff only. CDD-repo-only:
# not shipped in template/.
#
# The CHECKS registry below is the single source of what this script checks;
# `prompt-seam-check.sh list` prints it, and the last check pins every prose restatement of
# the count against it.
#
# Usage: scripts/prompt-seam-check.sh [list]
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

REPO_CMDS=".claude/commands"
WHITELIST="scripts/prompt-seam-whitelist.txt"
PROCESS_DOC_KB="doc/knowledge_base/claude-driven-development.md"
WT_HELPER="tools/cdd-worktree.sh"
NEXT="$REPO_CMDS/cdd-next-step.md"
PRE="$REPO_CMDS/cdd-pre-pr.md"
EXT_PRE=".cdd/extensions/cdd-pre-pr.md"   # this repo's own additions to /cdd-pre-pr

# --- Check registry -----------------------------------------------------------
# "slug|description", in run order. Each slug has one check_<slug_with_underscores>() function
# below; prompt-seam-assert.sh pins that pairing in both directions.
CHECKS=(
  "command-refs|every /cdd-* reference resolves to a command file or is whitelisted"
  "issue-refs|the issue refs recorded on the state record are read back and turned into close lines"
  "paths|backticked repo-relative file paths resolve to real files"
  "headings|each cdd-*.md still carries its load-bearing headings"
  "gate-count|the gate count stated in prose matches ci.sh's registry"
  "engineering-floor|every open practice row is named in cdd-bootstrap's discovery"
  "plan-sections|every plan-file section cdd-plan.md writes is named in cdd-implement.md"
  "lane-marker|the small-change lane's routing marker is written and read"
  "heuristic|the lane eligibility heuristic is stated verbatim everywhere"
  "code-host-callers|the commands routed through the code host still name the verbs they call"
  "retrofit-record|cdd-retrofit leaves its branch a task record and recommends cdd-worktree-done"
  "extension-points|every shipped command asks cdd-extensions for its extensions and falls back to its project file, the four that run gates read the check runner from CLAUDE.md, and this repo's extension headings name real steps"
  "check-count|the seam-check count stated in prose matches this registry"
)

fail=0
note() { echo "  $*" >&2; fail=1; }

whitelisted() {
  grep -qxF -- "$1" < <(grep -vE '^[[:space:]]*(#|$)' "$WHITELIST")
}

# --- Check: command-name resolution -------------------------------------------
# Every `/cdd-*` reference in the repo's markdown resolves to a .claude/commands/cdd-*.md, or
# is a whitelisted non-command (shell helper, marker path, retired name).
check_command_refs() {
  local -a md_files cmd_tokens
  local tok name
  mapfile -t md_files < <(git ls-files --cached --others --exclude-standard '*.md')
  mapfile -t cmd_tokens < <(grep -hoE '/cdd-[a-z][a-z0-9-]*' "${md_files[@]}" | sort -u)

  for tok in "${cmd_tokens[@]}"; do
    name="${tok#/}"
    [[ -f "$REPO_CMDS/$name.md" ]] && continue
    whitelisted "$tok" && continue
    note "dangling command reference $tok — no $REPO_CMDS/$name.md and not whitelisted:"
    grep -rnoE "$tok"'([^a-z0-9-]|$)' "${md_files[@]}" | sed 's/^/    /' >&2 || true
  done
  return 0
}

# --- Check: issue-ref contract ------------------------------------------------
# Which issues a task closes: cdd-next-step.md records the refs on the state record, and
# cdd-pre-pr.md reads them back and turns them into close lines through the adapter's
# issue-close-token. The state record is the only carrier, so a one-sided edit loses the
# close lines outright. Likewise the partial mark: cdd-pre-pr.md writes it and the worktree
# helper reads it back to leave such an issue open.
# Only the command files are read: prose that names these tokens to explain this check lives
# in .cdd/extensions/cdd-pre-pr.md, where it cannot satisfy the needles in place of §11.
check_issue_refs() {
  grep -qF 'cdd-state issue-refs' "$NEXT" \
    || note "issue-ref producer broken: $NEXT no longer records the refs with cdd-state issue-refs"
  grep -qF 'cdd-state get issue_refs' "$PRE" \
    || note "issue-ref consumer broken: $PRE no longer reads the refs back with cdd-state get issue_refs"
  grep -qF 'issue-close-token' "$PRE" \
    || note "issue-ref consumer broken: $PRE no longer derives close lines via issue-close-token"
  grep -qF 'cdd-state partial-refs' "$PRE" \
    || note "partial-ref producer broken: $PRE no longer marks partial refs with cdd-state partial-refs"
  grep -qF 'partial_refs' "$WT_HELPER" \
    || note "partial-ref consumer broken: $WT_HELPER no longer reads partial_refs to leave those issues open"
  return 0
}

# --- Check: path-existence linter ---------------------------------------------
# Backticked tokens that look like a repo-relative path (contain '/', end in a known
# extension, no placeholders/globs/home/vars/brace-expansion) must resolve to a real file.
# A token under .cdd/extensions/ is exempt: an extension file is optional, and the
# extension-points check pins those names instead.
check_paths() {
  local f p
  for f in "$REPO_CMDS"/cdd-*.md .cdd/extensions/*.md CLAUDE.md README.md "$PROCESS_DOC_KB"; do
    [[ -e "$f" ]] || continue   # the extensions glob matches nothing in a tree without any
    # SC2016: the grep/sed patterns match literal backticks; no expansion is wanted.
    # shellcheck disable=SC2016
    while IFS= read -r p; do
      [[ -e "$p" ]] && continue
      whitelisted "$p" && continue
      note "broken path reference in $f: \`$p\`"
    done < <(grep -oE '`[^`]+`' "$f" \
               | sed -E 's/^`//; s/`$//' \
               | grep -E '/' \
               | grep -E '\.(md|sh|ya?ml|txt|json|png)$' \
               | grep -vE '[<>*~$ {}]' \
               | grep -vE '^\.cdd/extensions/')
  done
  return 0
}

# --- Check: required-section presence per command -----------------------------
# Only the seam-critical steps, whose silent removal would break a downstream prompt.
#
# Matching is on the heading title: `## ` and any `<N>. ` / `<N>a. ` prefix are stripped from
# the file's side, so renumbering a step is a no-op (issue #64). Pin bare titles below.
heading_titles() {  # heading_titles <file>
  grep -E '^## ' "$1" | sed -E 's/^## +//; s/^[0-9]+[a-z]*\. +//' || true
}

require_headings() {  # require_headings <file> <title>...
  local file="$1"; shift
  local titles h
  titles="$(heading_titles "$file")"
  for h in "$@"; do
    grep -qxF -- "$h" <<<"$titles" || note "missing required heading in $file: $h"
  done
}

check_headings() {
  require_headings "$NEXT" \
    'Mode: roadmap-driven, intent-driven, or issue-driven' \
    'Verify the checkout is current' \
    'Draft the handoff' \
    'Write the handoff file' \
    'Print the next command'
  require_headings "$PRE" \
    'Identify changes' \
    'Build & QA' \
    'Summary' \
    'Commit reconciliation edits' \
    'Open PR (optional)'
  require_headings "$REPO_CMDS/cdd-merge-base.md" \
    'Dry-run conflict assessment' \
    'Perform the merge' \
    'Summary'
  require_headings "$REPO_CMDS/cdd-process-pr.md" \
    'Triage (the retained checkpoint)' \
    'Commit and push'
  require_headings "$REPO_CMDS/cdd-bootstrap.md" \
    'Guided discovery' \
    'Scaffold the project (one bootstrap invocation)'
  require_headings "$REPO_CMDS/cdd-quick-create.md" \
    'Scope check (the gate)' \
    'Write the deliverable (files-first)'
  require_headings "$REPO_CMDS/cdd-retrofit.md" \
    'Install mode' \
    'Upgrade mode'
  require_headings "$REPO_CMDS/cdd-plan.md" \
    'Explore' \
    'Print the bounded digest' \
    'Write the plan file' \
    'Print the next command'
  require_headings "$REPO_CMDS/cdd-implement.md" \
    'Read the plan' \
    'Deviation rule: stop and report, never improvise' \
    'Commit'
  require_headings "$REPO_CMDS/cdd-small-change.md" \
    'Confirm the task is still small (the off-ramp)' \
    'Checkpoint: approve the concrete change' \
    'Commit' \
    'Print the next command'
  return 0
}

# --- Check: gate-count contract -----------------------------------------------
# The runner's registry is the source of truth for the gate count; CLAUDE.md also states it
# in prose, which a pre-PR session reads to describe what it ran.
check_gate_count() {
  local gate_count f=CLAUDE.md
  gate_count="$(./scripts/ci.sh list | grep -c .)"
  grep -qE "(^|[^0-9])$gate_count gates?([^a-z]|$)" "$f" && return 0
  note "gate-count drift in $f: scripts/ci.sh registers $gate_count gates; the file states:"
  grep -noE '[0-9]+ gates?' "$f" | sed 's/^/    /' >&2 || true
  return 0
}

# --- Check: engineering-floor practice-set contract ---------------------------
# /cdd-bootstrap resolves the engineering-practices contract from one discovery question, so
# a contract row that question never names ships resolved by guess. Open means "status not
# plainly Enforced or Upheld"; a heading with no `— <status>` suffix ("How this list grows")
# is not a practice row. Both sides name the row identically: a mapping table here would be a
# third copy free to drift.
check_engineering_floor() {
  local contract="template/doc/knowledge_base/engineering-practices.md"
  local bootstrap="$REPO_CMDS/cdd-bootstrap.md"
  local floor_bullet practice
  floor_bullet="$(grep -F -- '- **Engineering floor**' "$bootstrap" || true)"
  if [[ -z "$floor_bullet" ]]; then
    note "engineering-floor seam broken: $bootstrap no longer carries the '- **Engineering floor**' discovery bullet"
    return 0
  fi
  while IFS= read -r practice; do
    grep -qiF -- "$practice" <<<"$floor_bullet" && continue
    note "engineering-floor seam broken: $contract carries the open practice '$practice', which $bootstrap's engineering-floor bullet does not name"
  done < <(awk -F' — ' '/^## / && NF > 1 { sub(/^## /, ""); if ($NF != "Enforced" && $NF != "Upheld") print $1 }' "$contract")
  return 0
}

# --- Check: plan-file section contract ----------------------------------------
# The plan file (process doc §2.15) is the only artifact crossing from the plan session to
# the implementation session, so a one-sided rename strands a section silently. The fenced
# `# Plan:` schema block in cdd-plan.md names the sections; cdd-implement.md must name each.
plan_schema_headings() {  # plan_schema_headings <file>
  awk '/^# Plan:/ { in_schema = 1 }
       in_schema && /^## / { print }
       in_schema && /^```/ { exit }' "$1"
}

check_plan_sections() {
  local plan="$REPO_CMDS/cdd-plan.md"
  local impl="$REPO_CMDS/cdd-implement.md"
  local -a plan_sections
  local h
  mapfile -t plan_sections < <(plan_schema_headings "$plan")
  if (( ${#plan_sections[@]} == 0 )); then
    note "plan-file producer broken: $plan no longer carries a '# Plan:' schema block with ## sections"
    return 0
  fi
  for h in "${plan_sections[@]}"; do
    grep -qF -- "${h#\#\# }" "$impl" || note "plan-file consumer broken: section '${h#\#\# }' is written by $plan but no longer named in $impl"
  done
  return 0
}

# --- Check: lane-marker contract ----------------------------------------------
# The small-change lane is routed by one marker on the state record: /cdd-next-step writes
# it, cdd-worktree.sh reads it on two paths (launch and resume). A one-sided edit degrades
# silently to the standard lane, so nothing else would notice.
#
# Each routing path is pinned by its function's name, not by counting occurrences: a comment,
# or the `-f .claude/commands/cdd-small-change.md` probe, would satisfy a count. Hence comment
# lines are dropped and the trailing `.md` form is excluded.
# The function header is matched as a literal string: a backslash in an `awk -v` value is
# escape-processed differently by mawk and gawk.
lane_routes_in() {  # lane_routes_in <function-name>
  grep -qE -- '/cdd-small-change([^.]|$)' < <(
    awk -v fn="$1() {" '$0 == fn { inside = 1; next } inside && /^}/ { exit } inside' \
      "$WT_HELPER" \
      | grep -v '^[[:space:]]*#')
}

check_lane_marker() {
  grep -qF 'cdd-state lane' "$NEXT" \
    || note "lane-marker producer broken: $NEXT no longer writes the lane with \`cdd-state lane\`"
  grep -qF "'.lane // empty'" "$WT_HELPER" \
    || note "lane-marker consumer broken: $WT_HELPER no longer reads .lane from the state record"
  lane_routes_in cdd-worktree \
    || note "lane-marker consumer broken: cdd-worktree() in $WT_HELPER no longer launches /cdd-small-change"
  lane_routes_in cdd-worktree-resume \
    || note "lane-marker consumer broken: cdd-worktree-resume() in $WT_HELPER no longer routes a resumed task to /cdd-small-change"
  return 0
}

# --- Check: eligibility-heuristic wording -------------------------------------
# Two commands apply the heuristic: /cdd-next-step recommends a lane, /cdd-small-change
# re-checks it. Restated rather than cited because the template ships no process doc.
check_heuristic() {
  local heuristic="If you can state the finished diff in one sentence, before any exploration, it's small. If in doubt, take the standard lane."
  local f
  for f in "$PROCESS_DOC_KB" "$NEXT" "$REPO_CMDS/cdd-small-change.md"; do
    grep -qF -- "$heuristic" "$f" \
      || note "eligibility-heuristic drift in $f: it no longer states the lane heuristic verbatim"
  done
  return 0
}

# --- Check: code-host callers ------------------------------------------------
# /cdd-pre-pr and /cdd-process-pr reach the PR only through the code-host adapter (ADR 0012),
# so an edit dropping these calls would leave every project unable to open, update or
# process a PR.
check_code_host_callers() {
  local process="$REPO_CMDS/cdd-process-pr.md" verb
  for verb in pr-create pr-for-branch pr-edit; do
    grep -qF -- "$verb" "$PRE" \
      || note "code-host caller broken: $PRE no longer calls \`$verb\`"
  done
  for verb in pr-for-branch pr-comments pr-reply; do
    grep -qF -- "$verb" "$process" \
      || note "code-host caller broken: $process no longer calls \`$verb\`"
  done
  return 0
}

# --- Check: retrofit task record ---------------------------------------------
# /cdd-retrofit commits on a branch of its own in another repo and must leave it a task
# record: seeded, then advanced to implementation_done. Without it the branch is an orphan to
# /cdd-pre-pr, cdd-worktree-resume and cdd-worktree-done. The advice cdd-worktree-done
# replaced, a bare `git worktree remove`, leaves the merged branch behind and is pinned out.
check_retrofit_record() {
  local retro="$REPO_CMDS/cdd-retrofit.md" needle
  for needle in 'cdd-state seed' 'cdd-state set implementation_done' 'cdd-worktree-done'; do
    grep -qF -- "$needle" "$retro" \
      || note "retrofit task record broken: $retro no longer names \`$needle\`"
  done
  if grep -qF -- 'worktree remove' "$retro"; then
    note "retrofit task record broken: $retro recommends \`git worktree remove\` again instead of cdd-worktree-done"
  fi
  return 0
}

# --- Check: command extension points -------------------------------------------
# A project extends a shipped command instead of editing it (ADR 0020). A command with no
# extension file behaves the same either way, so nothing else would notice a dropped seam:
#   (a) every shipped command asks `cdd-extensions files` for its own extensions and names its own
#       project file as the fallback (ADR 0051), and none carries the old `<check runner command>` placeholder
#       (that would declare the runner twice);
#   (b) the four gate-running commands name the runner CLAUDE.md declares;
#   (c) every `##` heading in this repo's own extensions names a real step of its command: an
#       extension attaches by step title, so a renamed step strands it.
# Titles are captured, not piped into `grep -q`: it exits early, which fails a pipeline under
# pipefail.
check_extension_points() {
  local f name ext ext_titles cmd_titles title
  for f in template/.claude/commands/cdd-*.md; do
    grep -qF -- ".cdd/extensions/$(basename "$f")" "$f" \
      || note "extension point missing: $f no longer reads .cdd/extensions/$(basename "$f")"
    # SC2016: the backticks are literal markdown.
    # shellcheck disable=SC2016
    grep -qF -- "\`cdd-extensions files $(basename "$f" .md)\`" "$f" \
      || note "extension query missing: $f no longer runs cdd-extensions files $(basename "$f" .md)"
    if grep -qF -- '<check runner command>' "$f"; then
      note "runner declared twice: $f carries <check runner command> again instead of reading the runner CLAUDE.md declares"
    fi
  done
  for name in cdd-pre-pr cdd-merge-base cdd-implement cdd-small-change; do
    f="template/.claude/commands/$name.md"
    # SC2016: the backticks are literal markdown.
    # shellcheck disable=SC2016
    grep -qF -- 'check runner `CLAUDE.md` declares' "$f" \
      || note "runner seam broken: $f no longer runs the check runner CLAUDE.md declares"
  done
  for ext in .cdd/extensions/*.md; do
    [[ -e "$ext" ]] || continue   # the glob matches nothing in a tree without extensions
    f="$REPO_CMDS/$(basename "$ext")"
    if [[ ! -f "$f" ]]; then
      note "extension for no command: $ext has no matching $f"
      continue
    fi
    ext_titles="$(heading_titles "$ext")"
    cmd_titles="$(heading_titles "$f")"
    while IFS= read -r title; do
      [[ -n "$title" ]] || continue
      grep -qxF -- "$title" <<<"$cmd_titles" \
        || note "extension heading names no step: $ext: $title"
    done <<<"$ext_titles"
  done
  return 0
}

# --- Check: seam-check-count contract -----------------------------------------
# As with the gate count: CHECKS above is the source of truth, and four files restate the
# count in prose for different audiences, so they are pinned rather than collapsed (issue
# #92). It counts itself.
#
# Known limit, as with the gate count: the correct count must be present; a stale one
# elsewhere in the same file is not caught.
check_check_count() {
  local n="${#CHECKS[@]}"
  local f
  for f in scripts/prompt-seam-assert.sh "$EXT_PRE" \
           doc/knowledge_base/engineering-practices.md doc/architecture/overview.md; do
    grep -qE "(^|[^0-9])$n (check|seam|case)s?([^a-z]|$)" "$f" && continue
    note "seam-count drift in $f: this checker registers $n checks; the file states:"
    grep -noE '[0-9]+ (check|seam|case)s?' "$f" | sed 's/^/    /' >&2 || true
  done
  return 0
}

# --- Dispatch -----------------------------------------------------------------
# A slug is kebab-case; its check function is snake_case, as in ci.sh.
fn_for_slug() { echo "check_${1//-/_}"; }

registry_slugs() {
  local entry
  for entry in "${CHECKS[@]}"; do
    echo "${entry%%|*}"
  done
}

# The checks run in the CURRENT shell, unlike ci.sh's gates: note() sets the global `fail`,
# which a subshell or a pipe would discard.
main() {
  case "${1:-}" in
    list) registry_slugs; return 0 ;;
    "")   ;;
    *)    echo "error: unknown argument: $1" >&2
          echo "usage: scripts/prompt-seam-check.sh [list]" >&2
          return 2 ;;
  esac

  local slug
  while IFS= read -r slug; do
    "$(fn_for_slug "$slug")"
  done < <(registry_slugs)

  if [[ "$fail" -ne 0 ]]; then
    echo "prompt-seam check: FAILED (see above)" >&2
    return 1
  fi
  echo "prompt-seam check: clean"
}

main "$@"
