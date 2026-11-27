#!/usr/bin/env bash
# The shipped PR-opener guard hook (.claude/hooks/cdd-pr-opener-guard.sh; the drift gate holds
# this repo's copy equal to the template's): the cdd-pr-opener subagent's shell runs only
# read-only commands (why: ADR 0038). It asserts:
#   - another agent, and the main session, get no decision for any command, git push included
#   - the opener is allowed git reads, the adapters' read verbs and cdd-state get
#   - the opener is denied a push, a state-record write, a PR, an issue comment, a file
#     removal, and any read chained, piped, redirected or substituted into something else
# "allow"/"deny" are the hook's permissionDecision; "none" means no output and exit 0.
#
# Usage: scripts/pr-opener-guard-assert.sh

# The cases are literal shell text, never expanded here.
# shellcheck disable=SC2016,SC2088
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO_ROOT/.claude/hooks/cdd-pr-opener-guard.sh"

command -v jq >/dev/null 2>&1 || { echo "FAIL: jq is required and not installed" >&2; exit 1; }
[[ -f "$HOOK" ]] || { echo "FAIL: hook not found: $HOOK" >&2; exit 1; }

failures=0
# check <expect: allow|deny|none> <agent_type, or "" for none> <command>
check() {
  local expect="$1" agent="$2" cmd="$3" out rc=0 got
  out="$(jq -n --arg a "$agent" --arg c "$cmd" \
    '{tool_name: "Bash", tool_input: {command: $c}} + (if $a == "" then {} else {agent_type: $a} end)' \
    | bash "$HOOK")" || rc=$?
  if [[ $rc -ne 0 ]]; then
    got="exit $rc"
  elif [[ -z "$out" ]]; then
    got=none
  else
    got="$(jq -r '.hookSpecificOutput.permissionDecision // "unexpected output"' <<<"$out")"
  fi
  if [[ "$got" == "$expect" ]]; then
    echo "PASS: ${agent:-main session}: $expect: $cmd"
  else
    echo "FAIL: ${agent:-main session}: $cmd — expected $expect, got $got" >&2
    failures=$((failures + 1))
  fi
}

check none "" 'git push -u origin feat'
check none cdd-researcher 'git push -u origin feat'
check none general-purpose 'rm -rf x'

for cmd in \
  'git diff main...HEAD' \
  'git log --oneline main..HEAD' \
  'git rev-parse --abbrev-ref HEAD' \
  'git symbolic-ref --quiet --short refs/remotes/origin/HEAD' \
  'git ls-remote --exit-code --heads origin main' \
  '.cdd/tracker describe' \
  '.cdd/tracker issue-read 184' \
  '~/.cdd/adapters/tracker issue-close-token 184' \
  '.cdd/tracker issue-close-token "#184"' \
  '.cdd/code-host pr-for-branch feat' \
  'test -x .cdd/code-host' \
  'cdd-state get issue_refs'; do
  check allow cdd-pr-opener "$cmd"
done

for cmd in \
  'git push -u origin feat' \
  'git push --dry-run' \
  'cdd-state partial-refs 1' \
  'cdd-state set pr_open --pr 1' \
  '.cdd/code-host pr-create --title t --body b' \
  '.cdd/tracker issue-comment 1 x' \
  'rm -r x' \
  'git symbolic-ref HEAD refs/heads/x' \
  'git diff --output=f' \
  'git diff; git push' \
  'git log && git push' \
  'git log | sh' \
  'git diff > f' \
  'echo $(git push)' \
  'git log `git push`' \
  $'git log\ngit push'; do
  check deny cdd-pr-opener "$cmd"
done

if [[ $failures -gt 0 ]]; then
  echo "pr-opener-guard: $failures failure(s)" >&2
  exit 1
fi
echo "pr-opener-guard: all cases pass"
