#!/usr/bin/env bash
# CDD's PR-opener guard: a Claude Code PreToolUse hook on Bash (wired in .claude/settings.json).
# It holds the cdd-pr-opener subagent's shell to read-only commands, so text it reads (issue
# bodies, commits) cannot make it push, write the state record or open the PR.
# Why: doc/architecture/adr/0038-push-and-prepare-the-pr-in-a-guarded-subagent.md.
#
# This file belongs to CDD and changes with it (/cdd-retrofit carries those changes over);
# do not edit it locally.
#
# Input: the hook's JSON on stdin (agent_type, tool_input.command). Any other agent, and the
# main session, get no output and exit 0. For the opener it prints "allow" for one command
# from the list below and "deny" for anything else, including any command that chains,
# redirects or substitutes. Needs jq (a CDD required tool); without it an opener call is
# denied, never allowed.
set -euo pipefail

input="$(cat)"

if ! command -v jq >/dev/null 2>&1; then
  if grep -qE '"agent_type"[[:space:]]*:[[:space:]]*"cdd-pr-opener"' <<<"$input"; then
    echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"jq is missing, so the PR opener guard cannot read this command"}}'
  fi
  exit 0
fi

[[ "$(jq -r '.agent_type // empty' <<<"$input")" == cdd-pr-opener ]] || exit 0
cmd="$(jq -r '.tool_input.command // empty' <<<"$input")"

decide() {
  jq -n --arg d "$1" --arg r "$2" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
  exit 0
}

# One shell word: bare, or single- or double-quoted.
word="(\"[^\"]*\"|'[^']*'|[^[:space:]\"']+)"
# shellcheck disable=SC2016 # a literal $HOME, matched in the command text
adapter='((~|\$HOME|/[^[:space:]]*)/)?\.cdd/(adapters/)?'
allowed=(
  "^git (log|diff|show|rev-parse|rev-list|status)( .*)?$"
  "^git symbolic-ref --quiet --short refs/remotes/origin/HEAD$"
  "^git ls-remote --exit-code --heads origin $word$"
  "^${adapter}tracker (describe|issue-read $word|issue-close-token $word)$"
  "^${adapter}code-host (describe|pr-for-branch $word)$"
  "^cdd-state get [a-z_]+$"
  "^test -[ex] $word$"
  "^ls( .*)?$"
)

chain=$'[;&|<>`\n\r]|\\$[({]'
if [[ "$cmd" =~ $chain ]]; then
  decide deny "The PR opener runs one command per call: no ; & | redirect, \$( \${ or backtick."
fi
# Options that write a file, or read one outside the repo.
if [[ "$cmd" =~ (^|[[:space:]])--(output|no-index) ]]; then
  decide deny "The PR opener's git reads may not write a file or read outside the repo."
fi
for re in "${allowed[@]}"; do
  [[ "$cmd" =~ $re ]] && decide allow "read-only command by the cdd-pr-opener subagent"
done
decide deny "The PR opener runs only git reads, the adapters' read verbs, cdd-state get, test and ls."
