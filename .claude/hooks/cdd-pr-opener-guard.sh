#!/usr/bin/env bash
# CDD's subagent shell guard: a Claude Code PreToolUse hook on Bash (wired in .claude/settings.json).
# It holds the shell of two read-only subagents to the commands each needs: cdd-pr-opener, so
# text it reads (issue bodies, commits) cannot make it push, write the state record or open the
# PR; and cdd-reviewer, to the branch's diff and base-version files, never commit messages.
# Why: https://github.com/drabaioli/cdd/blob/main/doc/architecture/adr/0038-push-and-prepare-the-pr-in-a-guarded-subagent.md
# and https://github.com/drabaioli/cdd/blob/main/doc/architecture/adr/0039-review-the-pre-pr-diff-in-a-read-only-subagent.md.
#
# This file belongs to CDD and changes with it (/cdd-retrofit carries those changes over);
# do not edit it locally.
#
# Input: the hook's JSON on stdin (agent_type, tool_input.command). Any other agent, and the
# main session, get no output and exit 0. For a guarded agent it prints "allow" for one command
# from that agent's list below and "deny" for anything else, including any command that chains,
# redirects or substitutes. Needs jq (a CDD required tool); without it a guarded agent's call is
# denied, never allowed.
set -euo pipefail

input="$(cat)"

if ! command -v jq >/dev/null 2>&1; then
  if grep -qE '"agent_type"[[:space:]]*:[[:space:]]*"cdd-(pr-opener|reviewer)"' <<<"$input"; then
    echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"jq is missing, so the subagent shell guard cannot read this command"}}'
  fi
  exit 0
fi

agent="$(jq -r '.agent_type // empty' <<<"$input")"
cmd="$(jq -r '.tool_input.command // empty' <<<"$input")"
# The command as git receives its words: the shell drops quotes and backslashes first, so an
# option check matches this (over-refusing a pattern that only looks like an option).
bare="${cmd//[\"\'\\]/}"

decide() {
  jq -n --arg d "$1" --arg r "$2" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
  exit 0
}

# One shell word: bare, or single- or double-quoted.
word="(\"[^\"]*\"|'[^']*'|[^[:space:]\"']+)"
case "$agent" in
  cdd-pr-opener)
    name="The PR opener"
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
    only="git reads, the adapters' read verbs, cdd-state get, test and ls"
    ;;
  cdd-reviewer)
    name="The reviewer"
    # A blob only (<rev>:<path>, the rev not an option): a commit would show its message.
    allowed=(
      "^git diff( .*)?$"
      "^git grep( .*)?$"
      "^git show [^-[:space:]:\"'][^[:space:]:\"']*:$word$"
    )
    only="git diff, git grep and git show <rev>:<path>"
    # git grep's -O / --open-files-in-pager (any abbreviation) runs a command.
    pager='^git grep.*[[:space:]](-[[:alnum:]]*O|--op)'
    if [[ "$bare" =~ $pager ]]; then
      decide deny "The reviewer's git grep may not open a pager."
    fi
    ;;
  *) exit 0 ;;
esac

chain=$'[;&|<>`\n\r]|\\$[({]'
if [[ "$cmd" =~ $chain ]]; then
  decide deny "$name runs one command per call: no ; & | redirect, \$( \${ or backtick."
fi
# Options that write a file, or read one outside the repo.
if [[ "$bare" =~ (^|[[:space:]])--(output|no-index) ]]; then
  decide deny "$name's git reads may not write a file or read outside the repo."
fi
for re in "${allowed[@]}"; do
  [[ "$cmd" =~ $re ]] && decide allow "read-only command by the $agent subagent"
done
decide deny "$name runs only $only."
