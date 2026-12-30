#!/usr/bin/env bash
# CDD worktree helpers: one shared, project-independent helper for every CDD project.
# Mechanics and reasons: doc/architecture/shell-helpers.md.
#
# Install once per machine; re-run to upgrade:
#
#   tools/cdd-worktree.sh install
#
# It also installs the task-state helper (cdd-state.sh), the extension-package command
# (cdd-extensions.sh) and the capability adapters (adapters/, ADR 0011) from beside it. Without a CDD checkout, fetch this one file and
# let `update` do the install:
#
#   curl -fsSL https://raw.githubusercontent.com/drabaioli/cdd/main/tools/cdd-worktree.sh \
#     --create-dirs -o ~/.cdd/tools/cdd-worktree.sh \
#     && bash ~/.cdd/tools/cdd-worktree.sh update
#
# `update`, not `install`: a lone curled file has nothing beside it to install. Not
# `curl ... | bash`: install copies itself from its own file path, which a pipe lacks.
#
# Either form copies the helpers to ~/.cdd/tools/ and sources them from ~/.bashrc and
# ~/.zshrc. Open a new shell afterwards; the CDD clone is no longer needed.
#
# Staying current (ADR 0014): install from a CDD git checkout also hooks it, so a pull of
# its default branch reinstalls changed helpers (`cdd-worktree.sh sync`). Without one, run
#
#   bash ~/.cdd/tools/cdd-worktree.sh update
#
# The contract with projects is frozen, so one current copy serves every project version:
# the command names below plus the ~/.cdd/handoffs/<repo>/<branch>.md layout (process doc
# §2.8).
#
# Provides (when sourced):
#   cdd-worktree <branch> [--no-launch | --launch <cmd>]
#       Create a worktree for <branch> and launch `claude` in it with the first prompt
#       already submitted. Needs the handoff ~/.cdd/handoffs/<repo-name>/<branch>.md (run
#       /cdd-next-step first). Run from the main worktree.
#       --no-launch cds into the worktree, launches nothing, and ends stdout with
#       `worktree: <abs path>` and `next: <command>` (`next:` alone when there is no
#       single one). --launch <cmd> runs <cmd> in place of `claude` with the same
#       arguments; <cmd> is split on whitespace, with no quoting.
#
#   cdd-worktree-done [--non-interactive] [--json]
#       Run from the feature worktree once its branch has landed, or to abandon it: cd to
#       the main worktree, pull, close the task's recorded issues once a merged PR is
#       confirmed (a partial one stays open and only gets the PR linked), remove the
#       worktree (sudo, with confirmation, for root-owned files), and delete the branch
#       (prompting when it is not known to be merged). The handoff goes only if the branch
#       was deleted and every close succeeded.
#       --non-interactive never prompts or runs sudo: a case that would ask stops with a
#       reason. --json implies it and prints one JSON object on stdout, everything else on
#       stderr. See shell-helpers.md, "Unattended".
#
#   cdd-worktree-list
#       List this repo's handoffs with worktree / branch / PR status.
#
#   cdd-worktree-resume [<branch>] [--no-launch | --launch [<cmd>]]
#       Pick up a task started on another machine: create a worktree tracking an EXISTING
#       remote branch (no handoff needed), cd into it and print the next command. With no
#       branch, list the remote feature branches not checked out here and prompt for one.
#       Run from the main worktree. Launches nothing by default; --no-launch prints the
#       same two lines as cdd-worktree's; --launch [<cmd>] runs <cmd> (default `claude`)
#       with the next command when it is unique, else with none. The branch comes before
#       --launch.
#
#   cdd-worktree-gc [--force]
#       Reap the local files and the remote refs/cdd/<branch> of every task whose PR has
#       merged, first closing its recorded issues as cdd-worktree-done does. Dry-run
#       unless --force. Needs a code-host adapter declaring pr-merged.
#
#   cdd-retrofit-at-stop <target>
#       From the CDD repo's main checkout: open `claude "/cdd-retrofit <target>"` in a
#       detached CDD checkout at the oldest upgrade stop (tools/upgrade-stops.txt) the
#       target is not past. Reuses a clean checkout already at that stop, and prints the
#       command that removes it, never running it.
#
# PR lookups go through a code-host adapter and the issue close through a tracker adapter
# (.cdd/<capability>, then ~/.cdd/adapters/<capability>). With none installed those steps
# skip with one line (ADR 0012); a broken one stops the command that needs it (ADR 0010).

# Needs bash >= 4 (mapfile, local -A, ${var,,}). On bash 3.2 (stock macOS) the functions
# would define fine and then fail mid-command, after side effects, so refuse up front. This
# guard must itself parse under bash 3.2. zsh has no BASH_VERSION and passes.
if [[ -n "${BASH_VERSION:-}" ]] && (( BASH_VERSINFO[0] < 4 )); then
  echo "cdd-worktree.sh: bash >= 4 required (found $BASH_VERSION); on macOS: brew install bash" >&2
  # shellcheck disable=SC2317  # the exit runs when executed rather than sourced
  return 1 2>/dev/null || exit 1
fi

# Self-reload bookkeeping (bash only): the path this file was sourced from and its cksum
# then, for cdd-worktree-reload. -f, not -e: a file sourced from a pipe has no stable path.
if [[ -n "${BASH_VERSION:-}" && -f "${BASH_SOURCE[0]:-}" ]]; then
  _CDD_WORKTREE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
  _CDD_WORKTREE_SUM="$(cksum <"$_CDD_WORKTREE_FILE" 2>/dev/null)" || true
fi

# Re-source this file when it changed on disk since this shell sourced it. Returns 0 when it
# reloaded (the caller re-dispatches), else 1. The new sum is recorded BEFORE the source, so
# it cannot loop. Bash runs the caller's old body to completion, so the re-dispatch happens
# in the same shell and a `cd` still reaches it.
cdd-worktree-reload() {
  local sum
  [[ -n "${_CDD_WORKTREE_FILE:-}" && -f "$_CDD_WORKTREE_FILE" ]] || return 1
  sum="$(cksum <"$_CDD_WORKTREE_FILE" 2>/dev/null)" || return 1
  [[ "$sum" != "${_CDD_WORKTREE_SUM:-}" ]] || return 1
  _CDD_WORKTREE_SUM="$sum"
  # shellcheck source=/dev/null
  source "$_CDD_WORKTREE_FILE" || return 1
}

# --- CDD required tools BEGIN (identical in cdd-state.sh and cdd-worktree.sh; the posture gate diffs them) ---
# CDD's required tools (process doc §2.18): a missing one stops the command, before any
# side effect, with exit 4. A shell that sources both helpers keeps the last definition,
# so the bodies must stay identical.

# cdd-require-hint <tool>: how to install one required tool, on one line.
cdd-require-hint() {
  case "$1" in
    git)    echo "sudo apt-get install git (Ubuntu) or brew install git (macOS)" ;;
    jq)     echo "sudo apt-get install jq (Ubuntu) or brew install jq (macOS)" ;;
    bash)   echo "brew install bash (macOS; Ubuntu's bash is already >= 4), then put it ahead of /bin/bash on PATH" ;;
    claude) echo "curl -fsSL https://claude.ai/install.sh | bash (see https://code.claude.com/docs/en/setup)" ;;
    *)      echo "see your project's scripts/install-deps.sh" ;;
  esac
}

# cdd-require <prog> <tool>...: return 4 after one stderr line per missing tool, else 0.
# `bash` means the bash on PATH is >= 4: the shims run `#!/usr/bin/env bash`.
cdd-require() {
  local prog="$1" tool v missing=0
  shift
  for tool in "$@"; do
    if [[ "$tool" == bash ]]; then
      v="$(bash -c 'echo "${BASH_VERSINFO[0]}"' 2>/dev/null)" || v=""
      [[ "$v" =~ ^[0-9]+$ ]] && (( v >= 4 )) && continue
      echo "$prog: bash >= 4 is required (found ${v:-none} on PATH); install it: $(cdd-require-hint bash)" >&2
    elif command -v "$tool" >/dev/null 2>&1; then  # posture: required
      continue
    else
      echo "$prog: $tool is required but not installed; install it: $(cdd-require-hint "$tool")" >&2
    fi
    missing=1
  done
  if (( missing )); then
    echo "$prog: a CDD project's scripts/install-deps.sh installs every required tool." >&2
    return 4
  fi
  return 0
}
# --- CDD required tools END ---

# Resolve the adapter for <capability>: the project's .cdd/<capability>, then the machine's
# ~/.cdd/adapters/<capability>. The first FILE present wins, so a broken project adapter
# never falls through to a machine one.
#
# Sets CDD_ADAPTER (the path, empty when none) and CDD_ADAPTER_DESCRIBE (its describe JSON),
# which callers declare `local`: dynamic scoping hands them on. Not stdout, because a
# command substitution could not publish both.
# Returns 0 for a valid adapter, 1 when none is installed (silent; callers say what they
# skip), 2 when it is broken (after one stderr line saying why).
cdd-worktree-adapter() {
  local cap="$1" top c path="" why="" desc="" rc=0 got
  CDD_ADAPTER="" CDD_ADAPTER_DESCRIBE=""
  # The top level, not $PWD: `done` may run from a subdirectory.
  top="$(git rev-parse --show-toplevel 2>/dev/null)"
  for c in ${top:+"$top/.cdd/$cap"} "$HOME/.cdd/adapters/$cap"; do
    [[ -e "$c" ]] && { path="$c"; break; }
  done
  [[ -z "$path" ]] && return 1

  if [[ ! -x "$path" ]]; then
    why="it is not executable"
  else
    # A failing binding says why on describe's first stderr line (e.g. the install command
    # for a missing adapter library); pass it on.
    local errf errline=""
    if errf="$(mktemp 2>/dev/null)"; then
      desc="$("$path" describe 2>"$errf")" || rc=$?
      IFS= read -r errline <"$errf" || true
      rm -f "$errf"
    else
      desc="$("$path" describe 2>/dev/null)" || rc=$?
    fi
    got="$(jq -r '.capability // empty' <<<"$desc" 2>/dev/null)"
    if (( rc != 0 )); then
      why="describe exited $rc${errline:+: $errline}"
    elif ! jq -e . >/dev/null 2>&1 <<<"$desc"; then
      why="describe did not print JSON"
    elif [[ "$got" != "$cap" ]]; then
      why="describe reports capability '${got:-none}', not '$cap'"
    elif ! jq -e '.contract == 1' >/dev/null 2>&1 <<<"$desc"; then
      why="describe reports contract $(jq -c '.contract' <<<"$desc" 2>/dev/null), and only 1 is supported"
    fi
  fi
  local shown="$path"
  [[ -n "$top" ]] && shown="${path#"$top"/}"
  if [[ -n "$why" ]]; then
    echo "$cap adapter $shown is unusable: $why; fix or remove it." >&2
    return 2
  fi
  CDD_ADAPTER="$path" CDD_ADAPTER_DESCRIBE="$desc"
  # Only the machine rung is announced (ADR 0023).
  if [[ "$path" == "$HOME/.cdd/adapters/$cap" ]]; then
    echo "$cap: using adapter $shown ($(jq -r '.backend // "?"' <<<"$desc"))" >&2
  fi
  return 0
}

# Does the resolved adapter declare <verb> in describe.verbs?
cdd-worktree-adapter-has() {
  jq -e --arg v "$1" '.verbs | index($v)' >/dev/null 2>&1 <<<"${CDD_ADAPTER_DESCRIBE:-}"
}

# Run <verb> <arg>... on the resolved adapter: stdout lands in CDD_ADAPTER_OUT, the first
# stderr line in CDD_ADAPTER_ERR. Returns 0; 3 when the verb is unsupported, which callers
# treat as "no answer", silently; anything else is a failure, for cdd-worktree-adapter-warn.
cdd-worktree-adapter-call() {
  local errf rc=0
  CDD_ADAPTER_OUT="" CDD_ADAPTER_ERR=""
  cdd-worktree-adapter-has "$1" || return 3
  errf="$(mktemp)" || return 1
  CDD_ADAPTER_OUT="$("$CDD_ADAPTER" "$@" 2>"$errf")" || rc=$?
  CDD_ADAPTER_ERR="$(head -1 "$errf")"
  rm -f "$errf"
  return "$rc"
}

cdd-worktree-adapter-warn() {  # cdd-worktree-adapter-warn <verb> <exit code>
  echo "warning: $1 failed (exit $2) via ${CDD_ADAPTER}${CDD_ADAPTER_ERR:+: $CDD_ADAPTER_ERR}; treating it as no answer." >&2
}

# Whether a merged PR's <head> is the local <tip> or descends from it, so the PR merged
# every local commit. A branch behind its PR passes; a reused name's old PR does not. A
# head missing locally is fetched once; still missing, it does not contain the tip.
cdd-worktree-tip-in-head() {
  local tip="$1" head="$2"
  [[ "${tip,,}" == "${head,,}" ]] && return 0
  git cat-file -e "${head}^{commit}" 2>/dev/null \
    || git fetch -q origin "$head" >/dev/null 2>&1 || return 1
  git merge-base --is-ancestor "$tip" "$head" 2>/dev/null
}

# Ask the caller's resolved adapter whether <branch> merged into <base> through a PR. Prints
# "<PR number> <PR url>" whenever it did (the url may be absent). With <tip>, the PR's
# head_sha must contain it, since a reused branch name's old merged PR is not this
# branch's. Returns:
#   0  merged (and, with <tip>, its head contains <tip>)
#   1  the host answered "not merged"
#   2  no answer (no adapter, a failing call, an unsupported verb)
#   4  merged, but no head_sha was reported to check against <tip>
#   5  merged, but the PR's head does not contain <tip>
# 4 and 5 print one stderr line each.
cdd-worktree-merged-pr() {
  local branch="$1" base="$2" tip="${3:-}" rc=0 head line
  [[ -n "${CDD_ADAPTER:-}" ]] || return 2
  cdd-worktree-adapter-call pr-merged "$branch" --base "$base" || rc=$?
  if (( rc == 0 )); then
    [[ "$(jq -r '.merged' <<<"$CDD_ADAPTER_OUT" 2>/dev/null)" == "true" ]] || return 1
    line="$(jq -r '"\(.ref // "?") \(.url // "")"' <<<"$CDD_ADAPTER_OUT")"
    printf '%s\n' "$line"
    [[ -z "$tip" ]] && return 0
    head="$(jq -r '.head_sha // empty' <<<"$CDD_ADAPTER_OUT" 2>/dev/null)"
    if [[ -z "$head" ]]; then
      echo "pr-merged reported no head commit for '$branch'; cannot confirm PR #${line%% *} is this branch's." >&2
      return 4
    fi
    if ! cdd-worktree-tip-in-head "$tip" "$head"; then
      echo "PR #${line%% *} merged head ${head:0:12}, which does not contain local '$branch' at ${tip:0:12}." >&2
      return 5
    fi
    return 0
  fi
  (( rc != 3 )) && cdd-worktree-adapter-warn pr-merged "$rc"
  return 2
}

# The "nothing installed" notice for <capability>, naming what the caller skips. The
# wording is shared with the command prompts (ADR 0012).
cdd-worktree-no-adapter() {  # cdd-worktree-no-adapter <capability> [<skipped>]
  echo "$1: no adapter installed; run /cdd-retrofit in this project to install one${2:+; $2}." >&2
}

# Read <branch>'s recorded issue refs into CDD_ISSUE_REFS and the partial ones into
# CDD_PARTIAL_REFS, both declared `local -a` by the caller: from <state_file>, else from
# origin's refs/cdd/<branch> (a read-only fetch, so a dry run may use it). Empty when none.
cdd-worktree-issue-refs() {
  local branch="$1" state_file="$2" json=""
  CDD_ISSUE_REFS=() CDD_PARTIAL_REFS=()
  if [[ -f "$state_file" ]]; then
    json="$(cat "$state_file")"
  elif git fetch --quiet origin "refs/cdd/$branch" 2>/dev/null; then
    json="$(git show FETCH_HEAD:state.json 2>/dev/null)"
  fi
  [[ -z "$json" ]] && return 0
  mapfile -t CDD_ISSUE_REFS < <(jq -r '.issue_refs[]? | strings' <<<"$json" 2>/dev/null)
  mapfile -t CDD_PARTIAL_REFS < <(jq -r '.partial_refs[]? | strings' <<<"$json" 2>/dev/null)
  return 0
}

# Resolve the tracker adapter into the caller's CDD_TRACKER / CDD_TRACKER_DESCRIBE /
# CDD_TRACKER_RC (0 adapter, 1 none, 2 broken). In a scope of its own: both callers still
# need the code-host adapter in CDD_ADAPTER*. Call it at most once per run, since the
# resolver announces the adapter.
cdd-worktree-resolve-tracker() {
  local CDD_ADAPTER="" CDD_ADAPTER_DESCRIBE="" rc=0
  cdd-worktree-adapter tracker || rc=$?
  CDD_TRACKER="$CDD_ADAPTER" CDD_TRACKER_DESCRIBE="$CDD_ADAPTER_DESCRIBE" CDD_TRACKER_RC="$rc"
}

# Close each <ref> through the tracker the caller resolved, one outcome line per ref. An
# adapter without issue-transition skips the rest: a retry would never help, so that is not
# a failure. Returns 1 when any close failed, so the caller keeps the task's record for gc
# to retry. Closed refs are appended to CDD_CLOSED_REFS, `local -a` in the caller.
#
# Each ref closed now gets a comment linking the merged PR (<pr-ref>, <pr-url>; either may
# be ""), best-effort; one already closed does not, so a gc retry never comments twice.
#
# A ref in CDD_PARTIAL_REFS stays open and only gets the link, and only when no close
# failed: that is the run that lets the record be reaped (ADR 0024).
cdd-worktree-close-issues() {  # cdd-worktree-close-issues <pr-ref> <pr-url> <ref>...
  local CDD_ADAPTER="$CDD_TRACKER" CDD_ADAPTER_DESCRIBE="$CDD_TRACKER_DESCRIBE"
  local CDD_ADAPTER_OUT="" CDD_ADAPTER_ERR="" ref p rc failed=0 i
  local pr="$1" pr_url="$2" CDD_LINK_UNSUPPORTED=0
  local -a close=() partial=()
  shift 2
  if [[ -n "$CDD_ADAPTER" ]]; then
    for ref in "$@"; do
      for p in ${CDD_PARTIAL_REFS[@]+"${CDD_PARTIAL_REFS[@]}"}; do
        [[ "$p" == "$ref" ]] && { partial+=("$ref"); continue 2; }
      done
      close+=("$ref")
    done
    for (( i = 0; i < ${#close[@]}; i++ )); do
      ref="${close[i]}" rc=0
      cdd-worktree-adapter-call issue-transition "$ref" closed || rc=$?
      if (( rc == 0 )); then
        CDD_CLOSED_REFS+=("$ref")
        if [[ "$(jq -r '.changed' <<<"$CDD_ADAPTER_OUT" 2>/dev/null)" == "false" ]]; then
          echo "issue $ref: already closed"
        else
          echo "issue $ref: closed"
          cdd-worktree-link-pr "$ref" "$pr" "$pr_url"
        fi
      elif (( rc == 3 )); then
        echo "tracker $CDD_ADAPTER does not support issue-transition; not closing ${close[*]:i}." >&2
        break
      else
        echo "warning: could not close issue $ref (exit $rc) via ${CDD_ADAPTER}${CDD_ADAPTER_ERR:+: $CDD_ADAPTER_ERR}" >&2
        failed=1
      fi
    done
    if (( failed == 0 )); then
      for ref in ${partial[@]+"${partial[@]}"}; do
        echo "issue $ref: left open (partial)"
        cdd-worktree-link-pr "$ref" "$pr" "$pr_url" partial
      done
    fi
    return "$failed"
  fi

  cdd-worktree-no-adapter tracker "not closing $*"
  return 1
}

# Comment on <ref> that the merged PR closed it, or with `partial` that it did part of it.
# Uses CDD_ADAPTER as scoped by cdd-worktree-close-issues. An adapter without issue-comment
# is reported once (CDD_LINK_UNSUPPORTED). Never fails: a missing link is not worth keeping
# a task's record for.
cdd-worktree-link-pr() {  # cdd-worktree-link-pr <ref> <pr-ref> <pr-url> [partial]
  local ref="$1" pr="$2" url="$3" label body rc=0
  [[ "$pr" == "?" ]] && pr=""
  [[ -z "$pr" && -z "$url" ]] && return 0
  label="PR${pr:+ #$pr}"
  if [[ "${4:-}" == partial ]]; then
    body="Partly done by $label, merged${url:+: $url}. Left open for the rest."
  elif [[ -n "$url" ]]; then
    body="Closed after $label merged: $url"
  else
    body="Closed after $label merged."
  fi
  if [[ -n "$CDD_ADAPTER" ]]; then
    (( CDD_LINK_UNSUPPORTED )) && return 0
    # A partial ref has no `changed: false` to stop a second comment when the record outlives
    # this run, so look for the link first. A failed or unsupported read posts anyway.
    if [[ "${4:-}" == partial ]] && cdd-worktree-adapter-call issue-read "$ref" \
      && jq -e --arg n "${body%. Left open*}" 'any(.comments[]?.body | strings; contains($n))' \
        <<<"$CDD_ADAPTER_OUT" >/dev/null 2>&1; then
      echo "issue $ref: $label already linked"
      return 0
    fi
    cdd-worktree-adapter-call issue-comment "$ref" --body "$body" || rc=$?
    if (( rc == 0 )); then
      echo "issue $ref: linked $label"
    elif (( rc == 3 )); then
      CDD_LINK_UNSUPPORTED=1
      echo "tracker $CDD_ADAPTER does not support issue-comment; not linking $label on the issues." >&2
    else
      echo "warning: could not link $label on issue $ref (exit $rc) via ${CDD_ADAPTER}${CDD_ADAPTER_ERR:+: $CDD_ADAPTER_ERR}" >&2
    fi
  fi
  return 0
}

# The repo's default branch: the code-host adapter's answer, else origin's HEAD, else
# "main". The remote is assumed to be named "origin" (see template/BOOTSTRAP.md).
# --resolved reuses the caller's CDD_ADAPTER, so a command announces its adapter once.
# Returns 1 when the adapter is broken.
cdd-worktree-default-branch() {
  local ref rc=0 branch=""
  if [[ "${1:-}" != "--resolved" ]]; then
    local CDD_ADAPTER="" CDD_ADAPTER_DESCRIBE="" CDD_ADAPTER_OUT="" CDD_ADAPTER_ERR=""
    cdd-worktree-adapter code-host || rc=$?
    if (( rc == 2 )); then return 1; fi
  fi
  if [[ -n "${CDD_ADAPTER:-}" ]]; then
    # Git is the repository itself, not a lower backend rung, so falling back to it is fine.
    rc=0
    cdd-worktree-adapter-call default-branch || rc=$?
    if (( rc == 0 )); then
      branch="$(jq -r '.branch // empty' <<<"$CDD_ADAPTER_OUT" 2>/dev/null)"
    elif (( rc != 3 )); then
      cdd-worktree-adapter-warn default-branch "$rc"
    fi
    [[ -n "$branch" ]] && { printf '%s\n' "$branch"; return 0; }
  fi
  if ref="$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)"; then
    printf '%s\n' "${ref#origin/}"
  else
    printf 'main\n'
  fi
}

# cdd-worktree-launch-opts <prog> <optional> <arg>...: parse a branch and the launch flags
# into the caller's locals by dynamic scoping: branch, help, no_launch, and the launcher
# array, which the caller pre-sets to its default (empty launches nothing). <optional> is 1
# when a bare --launch means claude. Returns 2, after one stderr line, on a usage error.
cdd-worktree-launch-opts() {
  local prog="$1" optional="$2" launch_flag=0
  shift 2
  while (( $# )); do
    case "$1" in
      -h|--help) help=1 ;;
      --no-launch) no_launch=1; launcher=() ;;
      --launch)
        launch_flag=1
        if [[ -n "${2:-}" && "$2" != -* ]]; then
          read -r -a launcher <<<"$2"
          shift
        elif (( optional )); then
          launcher=(claude)
        else
          launcher=()
        fi
        if (( ! ${#launcher[@]} )); then
          echo "$prog: --launch needs a command." >&2
          return 2
        fi ;;
      # Otherwise `cdd-worktree --help` would cut a branch and a worktree named `--help`.
      -*) echo "$prog: '$1' looks like an option, not a branch name." >&2; return 2 ;;
      *)
        if [[ -n "$branch" ]]; then
          echo "$prog: one branch only (got '$branch' and '$1')." >&2
          return 2
        fi
        branch="$1" ;;
    esac
    shift
  done
  if (( no_launch && launch_flag )); then
    echo "$prog: --no-launch and --launch are mutually exclusive." >&2
    return 2
  fi
  return 0
}

# cdd-worktree-launcher-check <prog>: return 4, after one stderr line, when the caller's
# launcher is not there (a shell function counts). Run it before any branch or worktree
# exists (process doc §2.18).
cdd-worktree-launcher-check() {
  if [[ "${launcher[0]:-}" == claude ]]; then
    cdd-require "$1" claude || return 4
  elif (( ${#launcher[@]} )) && ! command -v "${launcher[0]}" >/dev/null 2>&1; then  # posture: required
    echo "$1: launch command '${launcher[0]}' not found." >&2
    return 4
  fi
}

# cdd-worktree-features: the features this install has (both helpers and the adapter
# library), one name per line. Add a name when a template change starts relying on helper
# behaviour an older install lacks, or when an outside consumer does (done-json and
# retrofit-at-stop, for cdd-dash), which then stays out of the template's needs file. Never
# rename or remove one (ADR 0044, ADR 0046).
cdd-worktree-features() {
  printf '%s\n' plan-split done-json retrofit-at-stop ext-packages
}

# cdd-worktree-check-needs: one stderr line when the current worktree's project needs a
# feature (.claude/cdd-helper-needs) this install lacks. Never blocks (ADR 0044).
cdd-worktree-check-needs() {
  local name missing="" have
  [[ -f .claude/cdd-helper-needs ]] || return 0
  have="$(cdd-worktree-features)"
  while IFS= read -r name || [[ -n "$name" ]]; do
    [[ -z "$name" || "$name" == \#* ]] && continue
    grep -qxF -- "$name" <<<"$have" || missing+="${missing:+, }$name"
  done < .claude/cdd-helper-needs
  [[ -z "$missing" ]] \
    || echo "cdd: this project needs helper features your install lacks ($missing); update: bash ~/.cdd/tools/cdd-worktree.sh update, or pull your CDD checkout" >&2
  return 0
}

cdd-worktree() {
  if cdd-worktree-reload; then cdd-worktree "$@"; return; fi
  local branch="" help=0 no_launch=0 next=""
  local -a launcher=(claude)
  cdd-worktree-launch-opts cdd-worktree 0 "$@" || return
  if (( help )) || [[ -z "$branch" ]]; then
    echo "usage: cdd-worktree <branch> [--no-launch | --launch <cmd>]" >&2
    (( help )) && return 0
    return 1
  fi
  # Before any branch or worktree exists (process doc §2.18).
  cdd-worktree-launcher-check cdd-worktree || return 4
  cdd-require cdd-worktree git jq || return 4

  # The sibling worktree's name derives from $PWD, so a feature worktree would nest names.
  # git-dir == git-common-dir only in the main worktree; comparing branches instead would
  # refuse a gitflow main worktree on a non-default branch.
  local git_dir common_dir
  git_dir="$(git rev-parse --path-format=absolute --git-dir 2>/dev/null)" || return 1
  common_dir="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  if [[ "$git_dir" != "$common_dir" ]]; then
    echo "Run this from the main worktree, not a feature worktree." >&2
    return 1
  fi

  local repo_name
  repo_name="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
  local handoff_dir="$HOME/.cdd/handoffs/${repo_name}"
  local handoff="${handoff_dir}/${branch}.md"
  if [[ ! -f "$handoff" ]]; then
    echo "No handoff file at $handoff" >&2
    echo "Run /cdd-next-step in an exploratory session first to produce one." >&2
    return 1
  fi

  # Cut from the task's recorded base branch (§2.13), else the default branch; an
  # unresolved base falls back to the current HEAD.
  local base_branch="" start_point=""
  if [[ -f "${handoff_dir}/${branch}.state.json" ]]; then
    base_branch="$(jq -r '.base_branch // empty' "${handoff_dir}/${branch}.state.json" 2>/dev/null)"
  fi
  # The adapter is resolved only when no base was recorded; a broken one stops here.
  if [[ -z "$base_branch" ]]; then
    base_branch="$(cdd-worktree-default-branch)" || return 1
  fi
  if git show-ref --verify --quiet "refs/heads/$base_branch"; then
    start_point="$base_branch"
  else
    git fetch --quiet origin "$base_branch" 2>/dev/null || true
    git show-ref --verify --quiet "refs/remotes/origin/$base_branch" && start_point="origin/$base_branch"
  fi
  [[ -z "$start_point" ]] \
    && echo "Base branch '$base_branch' not found locally or on origin; cutting from current HEAD." >&2

  local repo_dir
  repo_dir="$(basename "$PWD")"
  local worktree_path="../${repo_dir}-${branch}"

  echo "Cutting '$branch' from ${start_point:-current HEAD}."
  local -a start=()
  [[ -n "$start_point" ]] && start=("$start_point")
  git worktree add -b "$branch" "$worktree_path" "${start[@]}" || return 1
  cd "$worktree_path" || return 1
  cdd-worktree-check-needs

  # Probe the project itself for the plan/implement split: a recorded version would go
  # stale (§2.8).
  local -a launch
  next="/cdd-plan"
  if [[ -f .claude/commands/cdd-plan.md ]]; then
    # Lane routing (§2.13). Every miss (no record, no marker, no such command here) leaves
    # /cdd-plan, so a lost marker can never skip a gate.
    local lane=""
    if [[ -f "${handoff_dir}/${branch}.state.json" ]]; then
      lane="$(jq -r '.lane // empty' "${handoff_dir}/${branch}.state.json" 2>/dev/null)"
    fi
    if [[ "$lane" == "small" && -f .claude/commands/cdd-small-change.md ]]; then
      next="/cdd-small-change"
    fi
    launch=("$next")
  else
    # TRANSITIONAL(#181): pre-split flow, whose checkpoint was plan mode; needs
    # `## Implementation prompt`. Not a single next command, so --no-launch prints none.
    launch=(--permission-mode plan "Read ${handoff} and follow the Implementation prompt.")
    next=""
  fi
  if (( no_launch )); then
    printf 'worktree: %s\nnext:%s\n' "$PWD" "${next:+ $next}"
    return 0
  fi
  # The launcher's name must stay shadowable (never `command`, `env` or an absolute path):
  # cdd-dash wraps claude in a shell function. Only the launched process loses
  # CLAUDE_CODE_CHILD_SESSION. See shell-helpers.md, "Launch control".
  ( unset CLAUDE_CODE_CHILD_SESSION; "${launcher[@]}" "${launch[@]}" )
}

# cdd-worktree-unsafe <worktree>: return 1, saying why, when removing the worktree would
# lose work. Untracked files and submodule dirt count, whatever a submodule's `ignore=`
# says: these are git's own cleanliness flags, which the retry's --force skips (ADR 0042).
cdd-worktree-unsafe() {
  local dirty n
  dirty="$(git -C "$1" status --porcelain --ignore-submodules=none)" || return 1
  if [[ -n "$dirty" ]]; then
    echo "Worktree has uncommitted changes or untracked files, aborting:" >&2
    head -n 10 <<<"$dirty" >&2
    n="$(wc -l <<<"$dirty")"
    (( n > 10 )) && echo "… and $(( n - 10 )) more" >&2
    return 1
  fi

  # A worktree's submodule clones die with it: stop on any commit, on a ref or only in a
  # reflog, that no remote branch or tag has (as of the last fetch). Clones a deinit left
  # in modules/ are walked separately, since foreach does not visit them.
  local unpushed gitdir clone c
  # shellcheck disable=SC2016  # expanded by foreach's shell, per submodule
  unpushed="$(git -C "$1" submodule foreach --quiet --recursive \
    'c="$(git rev-list -n 1 --all --reflog --not --remotes --tags)" || exit 1; [ -z "$c" ] || echo "$displaypath"')" || return 1
  gitdir="$(git -C "$1" rev-parse --absolute-git-dir)" || return 1
  while IFS= read -r clone; do
    clone="${clone%/objects}"
    [[ -f "$clone/HEAD" ]] || continue
    c="$(git --git-dir="$clone" rev-list -n 1 --all --reflog --not --remotes --tags)" || return 1
    [[ -z "$c" ]] || unpushed+=$'\n'"${clone#"$gitdir/modules/"}"
  done < <([[ -d "$gitdir/modules" ]] && find "$gitdir/modules" -type d -name objects -prune)
  unpushed="$(sed '/^$/d' <<<"$unpushed" | sort -u)"
  if [[ -n "$unpushed" ]]; then
    echo "Submodule commits found on no remote branch or tag; removing the worktree would lose them, aborting:" >&2
    echo "$unpushed" >&2
    echo "Push them, or remove the worktree by hand (git worktree remove --force)." >&2
    return 1
  fi
}

# cdd-worktree-undeletable <dir>...: print each directory under them whose contents the
# user cannot delete. An empty one is skipped: git can still remove it. No `find
# -writable`: GNU only.
cdd-worktree-undeletable() {
  local d
  while IFS= read -r -d '' d; do
    [[ -r "$d" && -w "$d" && -x "$d" ]] && continue
    [[ -r "$d" && -z "$(ls -A "$d")" ]] && continue
    printf '%s\n' "$d"
  done < <(find "$@" -type d -print0 2>/dev/null)
}

# Tear down the current feature worktree. This wrapper reads the flags and reports;
# cdd-worktree-done-run does the work, in this shell so its `cd` reaches the caller, and
# fills the locals below by dynamic scoping. Unattended behaviour: ADR 0046.
cdd-worktree-done() {
  if cdd-worktree-reload; then cdd-worktree-done "$@"; return; fi
  local arg usage_error=0 unattended=0 json=0 rc=0
  for arg in "$@"; do
    case "$arg" in
      --non-interactive) unattended=1 ;;
      --json) unattended=1 json=1 ;;
      *) usage_error=1 ;;
    esac
  done

  # started: an issue close or a deletion may have happened (refused vs failed).
  local reason="" started=0 branch="" main_path="" feature_path="" handoff="" state_file="" plan_file=""
  local pr_merged=0 pr_line="" keep_for_gc=0 task_ref_removed=0
  local -A existed=()
  local -a CDD_ISSUE_REFS=() CDD_PARTIAL_REFS=() CDD_CLOSED_REFS=()

  if (( usage_error )); then
    echo "usage: cdd-worktree-done [--non-interactive] [--json]" >&2
    reason=usage rc=2
  elif (( ! unattended )); then
    cdd-worktree-done-run
    return
  else
    # Nothing may wait for a human: git's terminal and askpass prompts, ssh's, a pager.
    # GIT_SSH_COMMAND overrides core.sshCommand and GIT_SSH, so carry the user's own into it.
    local -x GIT_TERMINAL_PROMPT=0 GIT_ASKPASS="" GIT_PAGER=cat
    local -x GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-$(git config core.sshCommand 2>/dev/null || printf '%q' "${GIT_SSH:-ssh}")} -oBatchMode=yes"
    if (( json )); then
      cdd-worktree-done-run </dev/null >&2 || rc=$?
    else
      cdd-worktree-done-run </dev/null || rc=$?
    fi
  fi
  (( unattended )) && cdd-worktree-done-report "$rc"
  return "$rc"
}

# Report an unattended cdd-worktree-done that ended with <rc>, from the caller's locals
# and from what exists now. The JSON's fields: shell-helpers.md, "Unattended".
cdd-worktree-done-report() {
  local outcome=refused
  (( started )) && outcome=failed
  (( $1 == 0 )) && outcome="done" reason=""

  if (( ! json )); then
    [[ "$outcome" == "done" ]] || echo "cdd-worktree-done: $outcome ($reason)" >&2
    return 0
  fi
  # Stopped before looking at the task, perhaps for want of jq.
  if [[ -z "$feature_path" ]]; then
    printf '{"schema_version":1,"outcome":"%s","reason":"%s","branch":null,"pr":null,"artifacts":null,"issues":null}\n' \
      "$outcome" "$reason"
    return 0
  fi

  # git runs from the current directory, which always exists; $main_path may not be
  # enterable.
  local worktree=removed branch_state=removed task_ref=not_removed pr="" f
  local -a files=()
  if [[ -e "$feature_path" ]]; then
    # git drops the worktree from its list before deleting the directory.
    worktree=partial
    grep -qxF "worktree $feature_path" < <(git worktree list --porcelain) && worktree=kept
  fi
  git show-ref --verify --quiet "refs/heads/$branch" && branch_state=kept
  for f in "$handoff" "$plan_file" "$state_file"; do
    if [[ -f "$f" ]]; then files+=(kept)
    elif [[ -n "${existed[$f]:-}" ]]; then files+=(removed)
    else files+=(absent); fi
  done
  (( task_ref_removed )) && task_ref=removed
  # Any other merged PR the host named is not known to be this branch's.
  if (( pr_merged )) || [[ "$reason" == pr_unconfirmed || "$reason" == pr_mismatch ]]; then
    pr="$pr_line"
  fi

  local IFS=$'\n'
  jq -nc --arg outcome "$outcome" --arg reason "$reason" --arg branch "$branch" --arg pr "$pr" \
    --arg worktree "$worktree" --arg branch_state "$branch_state" --arg handoff "${files[0]}" \
    --arg plan "${files[1]}" --arg state "${files[2]}" --arg task_ref "$task_ref" \
    --arg refs "${CDD_ISSUE_REFS[*]-}" --arg closed "${CDD_CLOSED_REFS[*]-}" --argjson gc "$keep_for_gc" '
    def lines: split("\n") | map(select(. != ""));
    def known: if . == "" or . == "?" then null else . end;
    ($pr | index(" ") // length) as $i
    | { schema_version: 1, outcome: $outcome, reason: ($reason | known), branch: $branch,
        pr: (if $pr == "" then null
             else {ref: ($pr[:$i] | known), url: ($pr[$i + 1:] | known)} end),
        artifacts: {worktree: $worktree, branch: $branch_state, handoff: $handoff, plan: $plan,
                    state: $state, task_ref: $task_ref},
        issues: {closed: ($closed | lines), not_closed: (($refs | lines) - ($closed | lines)),
                 left_for_gc: ($gc == 1)} }'
}

# The teardown itself, for cdd-worktree-done only. Each early return sets `reason`.
cdd-worktree-done-run() {
  reason=missing_tool
  cdd-require cdd-worktree-done git jq || return 4
  # First, so a broken adapter stops the command before the cd, the pull or any removal.
  local CDD_ADAPTER="" CDD_ADAPTER_DESCRIBE="" CDD_ADAPTER_OUT="" CDD_ADAPTER_ERR="" rc=0
  reason=adapter_broken
  cdd-worktree-adapter code-host || rc=$?
  if (( rc == 2 )); then return 1; fi
  # No code host: a branch git cannot prove merged falls to the prompt below.
  (( rc == 1 )) && cdd-worktree-no-adapter code-host "not detecting merged PRs; unmerged branches ask before deletion"
  local default_branch
  default_branch="$(cdd-worktree-default-branch --resolved)"
  reason=wrong_branch
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 1
  if [[ -z "$branch" || "$branch" == "$default_branch" || "$branch" == "HEAD" ]]; then
    echo "Run this from the feature branch worktree, not $default_branch (current: '$branch')." >&2
    return 1
  fi

  # The top level, not $PWD, which in a subdirectory would name only that.
  feature_path="$(git rev-parse --show-toplevel)" || return 1
  local repo_name f
  repo_name="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
  handoff="$HOME/.cdd/handoffs/${repo_name}/${branch}.md"
  # The state record and the plan file (§2.15) are deleted with the handoff.
  state_file="${handoff%.md}.state.json"
  plan_file="${handoff%.md}.plan.md"
  for f in "$handoff" "$state_file" "$plan_file"; do
    [[ -f "$f" ]] && existed[$f]=1
  done

  # Before anything moves; step 3 runs it again.
  reason=unsafe_worktree
  cdd-worktree-unsafe "$feature_path" || return 1

  # git reports files it cannot delete only from the removal, after the issues are closed
  # and half the worktree is gone. With nobody to offer sudo to, look first (ADR 0046).
  if (( unattended )); then
    local undeletable
    undeletable="$(cdd-worktree-undeletable "$feature_path" "$(git rev-parse --absolute-git-dir)")"
    if [[ -n "$undeletable" ]]; then
      reason=permission_denied
      echo "Worktree has directories whose contents you cannot delete, aborting (first ten):" >&2
      head -n 10 <<<"$undeletable" >&2
      return 1
    fi
  fi

  reason=no_main_worktree
  main_path="$(git worktree list --porcelain | awk -v ref="refs/heads/$default_branch" '
    $1 == "worktree" { path = $2 }
    $1 == "branch"   && $2 == ref { print path; exit }
  ')"
  if [[ -z "$main_path" ]]; then
    echo "Could not locate a worktree checked out on $default_branch, aborting." >&2
    return 1
  fi

  # Read the refs now: their carriers are deleted below. Only a task with refs resolves the
  # tracker, so a broken one never blocks the others. Before the cd, so the feature
  # worktree's own .cdd/tracker is found and a broken one stops with nothing touched.
  local CDD_TRACKER="" CDD_TRACKER_DESCRIBE="" CDD_TRACKER_RC=""
  reason=adapter_broken
  cdd-worktree-issue-refs "$branch" "$state_file"
  if (( ${#CDD_ISSUE_REFS[@]} )); then
    cdd-worktree-resolve-tracker
    if (( CDD_TRACKER_RC == 2 )); then return 1; fi
  fi

  reason=no_main_worktree
  cd "$main_path" || return 1
  reason=pull_failed
  if ! git pull --ff-only origin "$default_branch"; then
    echo "git pull failed, aborting before cleanup." >&2
    return 1
  fi

  # Every adapter call (steps 1-2) comes before the worktree is removed (step 3): the
  # adapters may live inside it, e.g. a relative .cdd/ symlink into its tools/.

  # 1. Branch resolution; step 4 deletes it, once the worktree no longer holds it.
  # Closing issues needs a merged PR: ancestry alone also holds for an abandoned zero-commit
  # branch, so a task with refs asks the code host on that path too. The PR must be THIS
  # branch's, so an unknown head counts as unconfirmed and one without the local tip as no
  # merged PR; neither force-deletes.
  local delete_mode="" branch_deleted=0 pr_unknown=0 pr_mismatch=0 pr_num="" pr_url="" prc tip
  tip="$(git rev-parse --verify -q "refs/heads/$branch")"

  if git branch --merged "$default_branch" --format='%(refname:short)' | grep -qx "$branch"; then
    delete_mode=-d
    if (( ${#CDD_ISSUE_REFS[@]} )); then
      prc=0
      pr_line="$(cdd-worktree-merged-pr "$branch" "$default_branch" "$tip")" || prc=$?
      (( prc == 0 )) && pr_merged=1
      (( prc == 2 || prc == 4 )) && pr_unknown=1
      (( prc == 5 )) && pr_mismatch=1
    fi
  else
    prc=0
    pr_line="$(cdd-worktree-merged-pr "$branch" "$default_branch" "$tip")" || prc=$?
    pr_num="${pr_line%% *}"
    (( prc == 2 || prc == 4 )) && pr_unknown=1
    (( prc == 5 )) && pr_mismatch=1
    if (( prc == 0 )); then
      echo "Branch '$branch' was squash-merged via PR #$pr_num, force-deleting."
      delete_mode=-D pr_merged=1
    else
      echo
      if (( prc == 5 )); then
        echo "Branch '$branch' is not merged into $default_branch; merged PR #$pr_num is for other commits than its tip, so it was not force-deleted."
      elif (( prc == 4 )); then
        echo "Branch '$branch' is not merged into $default_branch; PR #$pr_num merged, but the code host did not report its head commit, so it cannot be confirmed as this branch's."
      elif (( prc == 2 )); then
        echo "Branch '$branch' is not merged into $default_branch, and no merged PR could be confirmed."
      else
        echo "Branch '$branch' is not merged into $default_branch and has no merged PR."
      fi
      echo "Unmerged commits:"
      git log "$default_branch".."$branch" --oneline
      echo
      if (( unattended )); then
        case "$prc" in
          2|4) reason=pr_unconfirmed ;;
          5)   reason=pr_mismatch ;;
          *)   reason=not_merged ;;
        esac
        return 1
      fi
      local choice
      read -r -p "[d]elete (-D) / [k]eep / [a]bort? " choice
      case "$choice" in
        d|D)
          delete_mode=-D
          ;;
        k|K)
          echo "Keeping branch '$branch'. Handoff will also be kept (in-flight task)."
          ;;
        a|A|*)
          echo "Aborted. Nothing was removed: worktree, branch and handoff left in place." >&2
          return 1
          ;;
      esac
    fi
  fi

  # 2. Close the task's issues, only once a merged PR is confirmed and the branch is about to
  # be deleted. A close that failed or could not be tried keeps the record and
  # refs/cdd/<branch>, the only carriers of the refs, for cdd-worktree-gc to retry.
  if [[ -n "$delete_mode" ]]; then
    if (( ${#CDD_ISSUE_REFS[@]} )); then
      if (( pr_merged )); then
        # "<number> <url>"; the url may be empty.
        pr_num="${pr_line%% *}"
        [[ "$pr_line" == *" "* ]] && pr_url="${pr_line#* }"
        started=1
        cdd-worktree-close-issues "$pr_num" "$pr_url" "${CDD_ISSUE_REFS[@]}" || keep_for_gc=1
      elif (( pr_unknown )); then
        echo "warning: could not confirm a merged PR for '$branch'; not closing ${CDD_ISSUE_REFS[*]} yet." >&2
        keep_for_gc=1
      elif (( pr_mismatch )); then
        echo "Not closing ${CDD_ISSUE_REFS[*]}: merged PR #${pr_line%% *} is for other commits than '$branch'."
      else
        echo "Not closing ${CDD_ISSUE_REFS[*]}: no merged PR for '$branch'."
      fi
    fi
  fi

  # 3. Worktree removal. sudo is offered ONLY for a permission error (root-owned build
  # output); any other failure aborts with nothing deleted. LC_ALL=C because the messages
  # matched below are localized. git refuses any worktree with a populated submodule; the one
  # retry's --force skips only that and the cleanliness check, and still refuses a locked
  # worktree (ADR 0042).
  local rm_err rm_rc=0
  started=1
  rm_err="$(LC_ALL=C git worktree remove "$feature_path" 2>&1)" || rm_rc=$?
  if (( rm_rc )) && [[ "$rm_err" == *"containing submodules"* ]]; then
    # The pull and the branch prompt came after the first check.
    if ! cdd-worktree-unsafe "$feature_path"; then
      reason=unsafe_worktree
      echo "Nothing was deleted; worktree left in place." >&2
      return 1
    fi
    rm_rc=0
    rm_err="$(LC_ALL=C git worktree remove --force "$feature_path" 2>&1)" || rm_rc=$?
  fi
  if (( rm_rc )); then
    case "$rm_err" in
      *"Permission denied"*|*"Operation not permitted"*) ;;
      *)
        reason=worktree_remove_failed
        # Written since the checks above: git looks again before it deletes anything.
        [[ "$rm_err" == *"contains modified or untracked files"* ]] && reason=unsafe_worktree
        echo "git worktree remove failed for $feature_path: $rm_err" >&2
        echo "Nothing was deleted; worktree left in place." >&2
        return 1
        ;;
    esac
    if (( unattended )); then
      reason=permission_denied
      echo "git worktree remove hit a permission error for $feature_path:" >&2
      echo "  $(head -n 1 <<<"$rm_err")" >&2
      echo "Finish by hand: remove that directory, then in $main_path run" >&2
      echo "  git worktree prune && git branch $delete_mode $branch" >&2
      return 1
    fi
    echo
    echo "git worktree remove hit a permission error for $feature_path:"
    echo "  $(head -n 1 <<<"$rm_err")"
    echo "This usually means container builds left root-owned files behind"
    echo "(e.g. build/, .cache/) that your user can't delete."
    echo "Falling back to: sudo rm -rf \"$feature_path\" && git worktree prune"
    read -r -p "Proceed with sudo rm -rf? [y/N] " reply
    if [[ "$reply" != "y" && "$reply" != "Y" ]]; then
      echo "Aborted. Worktree left in place." >&2
      return 1
    fi
    sudo rm -rf "$feature_path" || return 1
    git worktree prune
  fi

  # 4. Delete the branch as decided in step 1, then the task files, unless the branch is
  # still there or an issue close is pending.
  [[ -n "$delete_mode" ]] && git branch "$delete_mode" "$branch" && branch_deleted=1
  if (( branch_deleted && ! keep_for_gc )); then
    [[ -f "$handoff" ]] && rm "$handoff" && echo "Removed handoff: $handoff"
    [[ -f "$plan_file" ]] && rm "$plan_file" && echo "Removed plan: $plan_file"
    [[ -f "$state_file" ]] && rm "$state_file" && echo "Removed state: $state_file"
    # Advisory: a failed delete (no such ref, offline) never blocks.
    if git push origin --delete "refs/cdd/$branch" 2>/dev/null; then
      task_ref_removed=1
      echo "Removed remote task ref: refs/cdd/$branch"
    fi
  else
    [[ -f "$handoff" ]] && echo "Kept handoff: $handoff"
    [[ -f "$plan_file" ]] && echo "Kept plan: $plan_file"
    [[ -f "$state_file" ]] && echo "Kept state: $state_file"
    (( keep_for_gc )) \
      && echo "Kept state record and refs/cdd/$branch so cdd-worktree-gc can retry closing the issue(s)."
  fi
  if (( unattended && ! branch_deleted )); then
    reason=branch_delete_failed
    return 1
  fi
  if (( unattended && ! keep_for_gc )) && [[ -f "$handoff" || -f "$plan_file" || -f "$state_file" ]]; then
    reason=task_files_kept
    echo "Could not delete every task file; delete what is left of ${handoff%.md}.* by hand." >&2
    return 1
  fi

  echo "Done. In $main_path on $default_branch at $(git rev-parse --short HEAD)."
}

# Print the task branches that have a handoff in $1, one per line. THE ONE PLACE that reads
# the handoff directory (§2.15): a bare *.md glob also matches <branch>.plan.md and yields a
# phantom "<branch>.plan" task.
cdd-worktree-handoff-branches() {
  local dir="$1" f
  shopt -s nullglob
  for f in "$dir"/*.md; do
    [[ "$f" == *.plan.md ]] && continue
    basename "$f" .md
  done
  shopt -u nullglob
}

cdd-worktree-list() {
  if cdd-worktree-reload; then cdd-worktree-list "$@"; return; fi
  cdd-require cdd-worktree-list git jq || return 4
  local repo_name
  repo_name="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
  local handoff_dir="$HOME/.cdd/handoffs/${repo_name}"
  if [[ ! -d "$handoff_dir" ]]; then
    echo "No handoff directory at $handoff_dir."
    return 0
  fi

  local branches=()
  mapfile -t branches < <(cdd-worktree-handoff-branches "$handoff_dir")
  if (( ${#branches[@]} == 0 )); then
    echo "No handoffs in $handoff_dir."
    return 0
  fi

  # A broken adapter does not stop a read-only listing: its PR column shows "-".
  local CDD_ADAPTER="" CDD_ADAPTER_DESCRIBE="" CDD_ADAPTER_OUT="" CDD_ADAPTER_ERR=""
  local adapter_rc=0 use_adapter=0 warned=0 crc
  cdd-worktree-adapter code-host || adapter_rc=$?
  (( adapter_rc == 0 )) && use_adapter=1
  (( adapter_rc == 1 )) && cdd-worktree-no-adapter code-host "no PR status shown"

  local worktree_branches
  worktree_branches="$(git worktree list --porcelain 2>/dev/null \
                        | awk '$1 == "branch" { sub("refs/heads/", "", $2); print $2 }')"

  printf '%-40s  %-8s  %-8s  %-12s  %s\n' \
         "BRANCH" "WORKTREE" "BRANCH?" "PR" "STATUS"
  printf '%-40s  %-8s  %-8s  %-12s  %s\n' \
         "------" "--------" "-------" "--" "------"

  local branch wt br pr status
  for branch in "${branches[@]}"; do
    if grep -qx "$branch" <<<"$worktree_branches"; then
      wt="yes"
    else
      wt="no"
    fi

    if git show-ref --verify --quiet "refs/heads/$branch"; then
      br="yes"
    else
      br="no"
    fi

    pr="-"
    local pr_line=""
    if (( use_adapter )); then
      crc=0
      cdd-worktree-adapter-call pr-for-branch "$branch" || crc=$?
      if (( crc == 0 )); then
        # Upcased NORMALIZED state, so the *MERGED* test below holds for any backend.
        pr_line="$(jq -r '.[0] | select(.) | "#\(.ref) \(.state|ascii_upcase)"' \
                     <<<"$CDD_ADAPTER_OUT" 2>/dev/null)"
      elif (( crc == 3 )); then
        use_adapter=0
      elif (( ! warned )); then
        cdd-worktree-adapter-warn pr-for-branch "$crc"
        warned=1
      fi
    fi
    [[ -n "$pr_line" ]] && pr="$pr_line"

    if [[ "$pr" == *MERGED* && "$wt" == "no" ]]; then
      status="merged, run cdd-worktree-gc"
    elif [[ "$wt" == "no" && "$br" == "no" ]]; then
      status="not started here"
    elif [[ "$wt" == "yes" ]]; then
      status="active"
    else
      status="branch present, no worktree"
    fi

    printf '%-40s  %-8s  %-8s  %-12s  %s\n' \
           "$branch" "$wt" "$br" "$pr" "$status"
  done
}

# Garbage-collect FINISHED tasks: the local handoff, plan and state record, and
# refs/cdd/<branch>. The safety net for a cdd-worktree-done that never ran, or whose cleanup
# missed a ref or another machine's copies.
#
# Reaps ONLY tasks whose PR has merged: by ref or branch presence alone, a just-scoped task
# looks exactly like a finished one. Without a code-host adapter it therefore reaps nothing.
# A merged PR whose head does not contain the local branch's tip belongs to a reused name,
# so the task is kept; with no local branch or no head_sha, gc trusts the PR state.
#
# It closes the recorded issues first, and a failed close keeps the task for the next run.
# Dry-run by default, calling no tracker verb; --force closes and deletes. See
# shell-helpers.md, "Garbage collection".
cdd-worktree-gc() {
  if cdd-worktree-reload; then cdd-worktree-gc "$@"; return; fi
  local force=0
  case "${1:-}" in
    --force|-f) force=1 ;;
    "") ;;
    *) echo "usage: cdd-worktree-gc [--force]" >&2; return 2 ;;
  esac
  cdd-require cdd-worktree-gc git jq || return 4

  # A broken adapter stops GC: it could not tell a merged task from a scoped one.
  local CDD_ADAPTER="" CDD_ADAPTER_DESCRIBE="" CDD_ADAPTER_OUT="" CDD_ADAPTER_ERR="" rc=0
  cdd-worktree-adapter code-host || rc=$?
  if (( rc == 2 )); then return 1; fi

  if [[ -z "$CDD_ADAPTER" ]]; then
    cdd-worktree-no-adapter code-host "a merged task cannot be told from a just-scoped one, so nothing is reaped (advisory)"
    return 0
  fi
  if ! cdd-worktree-adapter-has pr-merged; then
    echo "cdd-worktree-gc: $CDD_ADAPTER does not support pr-merged, so a merged task cannot" >&2
    echo "be told from a just-scoped one; nothing can be safely reaped. Skipping (advisory)." >&2
    return 0
  fi

  local repo_name
  repo_name="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")" || return 1
  local handoff_dir="$HOME/.cdd/handoffs/${repo_name}"

  # Candidates: local handoff/state basenames and the remote refs/cdd/* names. Plans need no
  # glob: a task with a plan always has a handoff.
  local -A seen=() has_ref=()
  local f branch ref
  while IFS= read -r branch; do
    [[ -n "$branch" ]] && seen["$branch"]=1
  done < <(cdd-worktree-handoff-branches "$handoff_dir")
  shopt -s nullglob
  for f in "$handoff_dir"/*.state.json; do seen["$(basename "$f" .state.json)"]=1; done
  shopt -u nullglob
  while IFS= read -r ref; do
    [[ -z "$ref" ]] && continue
    branch="${ref#refs/cdd/}"
    seen["$branch"]=1
    has_ref["$branch"]=1
  done < <(git ls-remote origin 'refs/cdd/*' 2>/dev/null | awk '{print $2}')

  if (( ${#seen[@]} == 0 )); then
    echo "No task artifacts found (no local handoffs, no refs/cdd/* on origin)."
    return 0
  fi

  # Resolved lazily, once per run, at the first merged task with issue refs: a broken
  # tracker then keeps only the tasks with refs.
  local CDD_TRACKER="" CDD_TRACKER_DESCRIBE="" CDD_TRACKER_RC="" closing r p would_close would_leave
  local -a CDD_ISSUE_REFS=() CDD_PARTIAL_REFS=() CDD_CLOSED_REFS=()
  local reaped=0 kept=0 pr_state pr_ref pr_url pr_head pr_tip handoff plan state items joined
  for branch in "${!seen[@]}"; do
    pr_ref="" pr_url=""
    rc=0
    cdd-worktree-adapter-call pr-merged "$branch" || rc=$?
    if (( rc == 0 )); then
      pr_state="not merged"
      if [[ "$(jq -r '.merged' <<<"$CDD_ADAPTER_OUT" 2>/dev/null)" == "true" ]]; then
        pr_state="MERGED"
        pr_ref="$(jq -r '.ref // ""' <<<"$CDD_ADAPTER_OUT")"
        pr_url="$(jq -r '.url // ""' <<<"$CDD_ADAPTER_OUT")"
        # The name was reused, and that PR is not this task's.
        pr_head="$(jq -r '.head_sha // empty' <<<"$CDD_ADAPTER_OUT")"
        pr_tip="$(git rev-parse --verify -q "refs/heads/$branch" 2>/dev/null)"
        if [[ -n "$pr_head" && -n "$pr_tip" ]] && ! cdd-worktree-tip-in-head "$pr_tip" "$pr_head"; then
          pr_state="merged PR #$pr_ref is for other commits than local $branch"
        fi
      fi
    elif (( rc == 3 && reaped + kept == 0 )); then
      # On the first call: nothing has been reaped yet, so skip the whole run.
      echo "cdd-worktree-gc: $CDD_ADAPTER does not support pr-merged, so a merged task cannot" >&2
      echo "be told from a just-scoped one; nothing can be safely reaped. Skipping (advisory)." >&2
      return 0
    elif (( rc == 3 )); then
      # Some tasks may already be reaped, so keep this one and finish with the summary.
      echo "warning: pr-merged unsupported for $branch via ${CDD_ADAPTER}; keeping it." >&2
      pr_state="PR state unknown"
    else
      cdd-worktree-adapter-warn pr-merged "$rc"
      pr_state="PR state unknown"
    fi
    if [[ "$pr_state" != "MERGED" ]]; then
      kept=$(( kept + 1 ))
      echo "keep  $branch (${pr_state:-no PR yet} — in-flight or scoped, not reaped)"
      continue
    fi

    handoff="${handoff_dir}/${branch}.md"
    plan="${handoff_dir}/${branch}.plan.md"
    state="${handoff_dir}/${branch}.state.json"
    CDD_ISSUE_REFS=() CDD_PARTIAL_REFS=() closing=""
    if [[ -f "$state" || -n "${has_ref[$branch]:-}" ]]; then
      cdd-worktree-issue-refs "$branch" "$state"
    fi
    if (( ${#CDD_ISSUE_REFS[@]} )); then
      [[ -z "$CDD_TRACKER_RC" ]] && cdd-worktree-resolve-tracker
      if (( CDD_TRACKER_RC == 2 )); then
        kept=$(( kept + 1 ))
        if (( force )); then
          echo "keep  $branch (MERGED, tracker adapter unusable: issues ${CDD_ISSUE_REFS[*]} not closed)"
        else
          echo "keep  $branch (MERGED): tracker adapter unusable, would not reap until it is fixed"
        fi
        continue
      fi
      if (( CDD_TRACKER_RC == 1 )); then
        kept=$(( kept + 1 ))
        if (( force )); then
          echo "keep  $branch (MERGED, no tracker adapter: issues ${CDD_ISSUE_REFS[*]} not closed)"
        else
          echo "keep  $branch (MERGED): no tracker adapter, would not reap until one is installed"
        fi
        cdd-worktree-no-adapter tracker "not closing ${CDD_ISSUE_REFS[*]}"
        continue
      fi
      if (( ! force )); then
        would_close="" would_leave=""
        for r in "${CDD_ISSUE_REFS[@]}"; do
          for p in ${CDD_PARTIAL_REFS[@]+"${CDD_PARTIAL_REFS[@]}"}; do
            [[ "$p" == "$r" ]] && { would_leave+=" $r"; continue 2; }
          done
          would_close+=" $r"
        done
        closing="${would_close:+; would close${would_close}}${would_leave:+; would leave${would_leave} open}"
      elif ! cdd-worktree-close-issues "$pr_ref" "$pr_url" "${CDD_ISSUE_REFS[@]}"; then
        kept=$(( kept + 1 ))
        echo "keep  $branch (MERGED, issue close failed; kept so the next gc retries)"
        continue
      fi
    fi
    reaped=$(( reaped + 1 ))
    items=()
    [[ -f "$handoff" ]] && items+=("handoff")
    [[ -f "$plan" ]] && items+=("plan")
    [[ -f "$state" ]] && items+=("state")
    [[ -n "${has_ref[$branch]:-}" ]] && items+=("refs/cdd/$branch")
    joined="$(IFS=,; echo "${items[*]}")"
    if (( force )); then
      [[ -f "$handoff" ]] && rm -f "$handoff"
      [[ -f "$plan" ]] && rm -f "$plan"
      [[ -f "$state" ]] && rm -f "$state"
      [[ -n "${has_ref[$branch]:-}" ]] && git push origin --delete "refs/cdd/$branch" 2>/dev/null
      echo "reap  $branch (MERGED): removed ${joined:-nothing present}"
    else
      echo "reap  $branch (MERGED): would remove ${joined:-nothing present}${closing}"
    fi
  done

  echo
  if (( force )); then
    echo "GC complete: reaped $reaped finished task(s), kept $kept."
  else
    echo "GC dry-run: would reap $reaped finished task(s), keep $kept. Re-run with --force to delete."
  fi
}

# The index of <stage> in the lifecycle, least to most advanced, or -1 when unknown. Mirrors
# cdd-state.sh's `cdd-state-stages`, the source of truth, by hand: the two helpers install
# separately.
cdd-worktree-stage-index() {
  local stage="$1" i=0 s
  for s in scoped plan_written implementation_done merged checks_passed \
           pr_open addressed; do
    [[ "$s" == "$stage" ]] && { printf '%s\n' "$i"; return 0; }
    i=$(( i + 1 ))
  done
  printf '%s\n' -1
}

# Atomically write FETCH_HEAD:<intree> to <dest>. Streamed, not captured, so trailing
# newlines survive. Returns non-zero if the path is absent or the write fails.
cdd-worktree-extract() {
  local intree="$1" dest="$2" tmp
  tmp="$(mktemp "${dest}.XXXXXX")" || return 1
  if git show "FETCH_HEAD:${intree}" >"$tmp" 2>/dev/null; then
    mv -f "$tmp" "$dest"
  else
    rm -f "$tmp"
    return 1
  fi
}

# Fetch refs/cdd/<branch> from origin and write its files into ~/.cdd/handoffs/<repo>/.
# Best-effort: returns 1 when there is no ref (offline, no origin, none pushed).
# The handoff never changes after seed, so it is written only when absent. The state record
# with the more advanced stage wins. The plan is mutable, so it travels WITH the state
# record: taken when absent, or when the ref's record won. See shell-helpers.md, "Task-ref
# sync".
cdd-worktree-materialize-ref() {
  local branch="$1"
  git fetch origin "refs/cdd/$branch" 2>/dev/null || return 1
  git rev-parse --quiet --verify FETCH_HEAD >/dev/null 2>&1 || return 1

  local repo_name dir
  repo_name="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")" || return 1
  dir="$HOME/.cdd/handoffs/${repo_name}"
  mkdir -p "$dir"
  local handoff_dest="${dir}/${branch}.md"
  local state_dest="${dir}/${branch}.state.json"
  local plan_dest="${dir}/${branch}.plan.md"

  if [[ ! -f "$handoff_dest" ]] && git cat-file -e FETCH_HEAD:handoff.md 2>/dev/null; then
    cdd-worktree-extract handoff.md "$handoff_dest" \
      && echo "Materialized handoff: $handoff_dest"
  fi

  # Extracted after the state comparison below, which may set it too.
  local take_plan=0
  [[ ! -f "$plan_dest" ]] && take_plan=1

  # State record: most-advanced-stage wins.
  if git cat-file -e FETCH_HEAD:state.json 2>/dev/null; then
    if [[ ! -f "$state_dest" ]]; then
      cdd-worktree-extract state.json "$state_dest" \
        && echo "Materialized state record: $state_dest"
    else
      local ref_stage local_stage ref_idx local_idx
      ref_stage="$(git show FETCH_HEAD:state.json 2>/dev/null | jq -r '.stage // empty' 2>/dev/null)"
      local_stage="$(jq -r '.stage // empty' "$state_dest" 2>/dev/null)"
      ref_idx="$(cdd-worktree-stage-index "$ref_stage")"
      local_idx="$(cdd-worktree-stage-index "$local_stage")"
      if (( ref_idx > local_idx )); then
        take_plan=1
        cdd-worktree-extract state.json "$state_dest" \
          && echo "Updated state record from ref (stage ${local_stage:-?} -> ${ref_stage:-?})."
      else
        echo "Kept local state record (stage ${local_stage:-?} >= synced ${ref_stage:-?})."
      fi
    fi
  fi

  if (( take_plan )) && git cat-file -e FETCH_HEAD:plan.md 2>/dev/null; then
    cdd-worktree-extract plan.md "$plan_dest" \
      && echo "Materialized plan: $plan_dest"
  elif [[ -f "$plan_dest" ]]; then
    echo "Kept local plan: $plan_dest"
  fi
  return 0
}

# Recreate a worktree on an EXISTING remote branch, so a task started on another machine can
# be picked up here. Needs no handoff. A synced task ref is materialized when there is one
# (`cdd.syncTaskRef`, off by default); the review-side commands do without it.
cdd-worktree-resume() {
  if cdd-worktree-reload; then cdd-worktree-resume "$@"; return; fi
  # No branch means discovery; nothing is launched unless --launch says so.
  local branch="" help=0 no_launch=0 next=""
  local -a launcher=()
  cdd-worktree-launch-opts cdd-worktree-resume 1 "$@" || return
  if (( help )); then
    echo "usage: cdd-worktree-resume [<branch>] [--no-launch | --launch [<cmd>]]" >&2
    return 0
  fi
  cdd-worktree-launcher-check cdd-worktree-resume || return 4
  cdd-require cdd-worktree-resume git jq || return 4

  # Before anything is fetched or created, so a broken adapter stops it cleanly.
  local CDD_ADAPTER="" CDD_ADAPTER_DESCRIBE="" CDD_ADAPTER_OUT="" CDD_ADAPTER_ERR="" rc=0
  cdd-worktree-adapter code-host || rc=$?
  if (( rc == 2 )); then return 1; fi

  # The sibling worktree's name derives from $PWD, as in cdd-worktree.
  local default_branch current_branch
  default_branch="$(cdd-worktree-default-branch --resolved)"
  current_branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 1
  if [[ "$current_branch" != "$default_branch" ]]; then
    echo "Run this from the main worktree on '$default_branch' (current: '$current_branch')." >&2
    return 1
  fi

  # --prune, so discovery lists only branches that still exist on origin (GitHub deletes the
  # head branch when a PR merges).
  if ! git fetch --prune origin; then
    echo "git fetch --prune origin failed, aborting." >&2
    return 1
  fi

  local worktree_branches
  worktree_branches="$(git worktree list --porcelain 2>/dev/null \
                        | awk '$1 == "branch" { sub("refs/heads/", "", $2); print $2 }')"

  if [[ -z "$branch" ]]; then
    # Discovery: remote branches, less the default, HEAD and those already checked out.
    local use_adapter=0 crc
    if [[ -n "$CDD_ADAPTER" ]]; then
      use_adapter=1
    else
      cdd-worktree-no-adapter code-host "no PR status shown"
    fi

    # Full refnames: the short form of origin/HEAD is "origin/HEAD" on older git but just
    # "origin" on newer git, which would slip past the HEAD check as a bogus candidate.
    local candidates=() rb
    while IFS= read -r rb; do
      rb="${rb#refs/remotes/origin/}"
      [[ "$rb" == "HEAD" || "$rb" == "$default_branch" ]] && continue
      grep -qx "$rb" <<<"$worktree_branches" && continue
      candidates+=("$rb")
    done < <(git for-each-ref --format='%(refname)' refs/remotes/origin 2>/dev/null)

    if (( ${#candidates[@]} == 0 )); then
      echo "No remote feature branches to resume (all are local worktrees or none exist)." >&2
      return 1
    fi

    echo "Remote branches available to resume:"
    local i pr_line
    for i in "${!candidates[@]}"; do
      pr_line=""
      if (( use_adapter )); then
        crc=0
        cdd-worktree-adapter-call pr-for-branch "${candidates[$i]}" || crc=$?
        if (( crc == 0 )); then
          pr_line="$(jq -r '.[0] | select(.) | " (PR #\(.ref) \(.state|ascii_upcase))"' \
                       <<<"$CDD_ADAPTER_OUT" 2>/dev/null)"
        else
          (( crc == 3 )) || cdd-worktree-adapter-warn pr-for-branch "$crc"
          use_adapter=0
        fi
      fi
      printf '  %2d) %s%s\n' "$(( i + 1 ))" "${candidates[$i]}" "$pr_line"
    done

    local choice
    read -r -p "Select a branch [1-${#candidates[@]}]: " choice
    if ! [[ "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#candidates[@]} )); then
      echo "Invalid selection: '$choice'." >&2
      return 1
    fi
    branch="${candidates[$(( choice - 1 ))]}"
  else
    if ! git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
      echo "No remote branch origin/$branch (after fetch --prune)." >&2
      echo "It may have been merged and deleted on the remote, or never pushed." >&2
      echo "Use 'cdd-worktree-resume' with no argument to list resumable branches." >&2
      return 1
    fi
  fi

  if grep -qx "$branch" <<<"$worktree_branches"; then
    local existing
    existing="$(git worktree list --porcelain 2>/dev/null | awk -v ref="refs/heads/$branch" '
      $1 == "worktree" { path = $2 }
      $1 == "branch"   && $2 == ref { print path; exit }
    ')"
    echo "Branch '$branch' is already checked out at: ${existing:-<unknown>}" >&2
    return 0
  fi

  local repo_dir
  repo_dir="$(basename "$PWD")"
  local worktree_path="../${repo_dir}-${branch}"

  if git show-ref --verify --quiet "refs/heads/$branch"; then
    git worktree add "$worktree_path" "$branch" || return 1
  else
    git worktree add --track -b "$branch" "$worktree_path" "origin/$branch" || return 1
  fi
  cd "$worktree_path" || return 1
  cdd-worktree-check-needs

  echo
  echo "Resumed worktree for '$branch' on origin/$branch (now in $worktree_path)."
  if ! cdd-worktree-materialize-ref "$branch"; then
    echo "No synced task ref (refs/cdd/$branch); handoff, plan and state not transferred."
    echo "Task-ref sync is off unless the machine that ran the task set: git config cdd.syncTaskRef true (private repos only)."
    echo "Review-side commands don't need them; to run /cdd-implement here, copy the plan file over first."
  fi
  # At plan_written there is an approved plan and no code yet, so resume into
  # /cdd-implement. Read the record directly, not through cdd-state: the two helpers install
  # separately and stay independent at runtime.
  local stage="" lane="" repo_name_r state_r
  repo_name_r="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
  state_r="$HOME/.cdd/handoffs/${repo_name_r}/${branch}.state.json"
  if [[ -f "$state_r" ]]; then
    stage="$(jq -r '.stage // empty' "$state_r" 2>/dev/null)"
    lane="$(jq -r '.lane // empty' "$state_r" 2>/dev/null)"
  fi
  # The lane first: an unbuilt small-change task sits at `scoped`, and would otherwise be
  # sent to open a PR with no work in it. One that moved to /cdd-plan is at `plan_written`.
  if [[ "$lane" == "small" && "$stage" == "scoped" && -f .claude/commands/cdd-small-change.md ]]; then
    echo "Next: start Claude Code here and run /cdd-small-change (this task is on the small-change lane)."
    next="/cdd-small-change"
  elif [[ "$stage" == "plan_written" ]]; then
    echo "Next: start Claude Code here and run /cdd-implement (the plan is approved and on disk)."
    next="/cdd-implement"
  else
    echo "Next: start Claude Code here and run /cdd-process-pr, /cdd-merge-base, or /cdd-pre-pr."
  fi
  if (( no_launch )); then
    printf 'worktree: %s\nnext:%s\n' "$PWD" "${next:+ $next}"
  elif (( ${#launcher[@]} )); then
    # Without CLAUDE_CODE_CHILD_SESSION, as in cdd-worktree.
    ( unset CLAUDE_CODE_CHILD_SESSION; "${launcher[@]}" ${next:+"$next"} )
  fi
}

# Open /cdd-retrofit on <target> in a detached CDD checkout at the oldest upgrade stop the
# target's baseline is not past (process doc §2.20, ADR 0048). Changes no caller cwd.
cdd-retrofit-at-stop() {
  if cdd-worktree-reload; then cdd-retrofit-at-stop "$@"; return; fi
  if [[ $# -eq 1 && ( "$1" == -h || "$1" == --help ) ]]; then
    echo "usage: cdd-retrofit-at-stop <target>"
    return 0
  fi
  if [[ $# -ne 1 || -z "$1" || "$1" == -* ]]; then
    echo "usage: cdd-retrofit-at-stop <target>" >&2
    return 2
  fi
  cdd-require cdd-retrofit-at-stop git claude || return 4

  local git_dir common_dir main_path=""
  git_dir="$(git rev-parse --path-format=absolute --git-dir 2>/dev/null)" || git_dir=""
  common_dir="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common_dir=""
  if [[ -n "$git_dir" && "$git_dir" == "$common_dir" ]]; then
    main_path="$(git rev-parse --show-toplevel 2>/dev/null)" || main_path=""
  fi
  local stops_file="$main_path/tools/upgrade-stops.txt"
  if [[ -z "$main_path" || ! -f "$stops_file" ]]; then
    echo "Run this from the CDD repo's main checkout." >&2
    return 1
  fi

  local target baseline
  if ! target="$(CDPATH='' cd -- "$1" 2>/dev/null && pwd)"; then
    echo "Not a directory: $1" >&2
    return 1
  fi
  if [[ ! -f "$target/.claude/cdd-baseline" ]]; then
    echo "$target has no .claude/cdd-baseline; /cdd-retrofit says how to write one." >&2
    return 1
  fi
  baseline="$(tr -d '[:space:]' < "$target/.claude/cdd-baseline")" || return 1
  # The pattern also keeps `unknown` or a branch name from resolving as a commit.
  if ! [[ "$baseline" =~ ^[0-9a-f]{7,40}$ ]] \
     || ! git -C "$main_path" cat-file -e "$baseline^{commit}" 2>/dev/null; then
    echo "$target's baseline '$baseline' names no commit in this CDD repo; fetch here, or correct its .claude/cdd-baseline." >&2
    return 1
  fi

  local line stop="" err rc
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    rc=0
    err="$(git -C "$main_path" merge-base --is-ancestor "$line" "$baseline" 2>&1)" || rc=$?
    (( rc == 0 )) && continue
    if (( rc != 1 )); then
      echo "Could not check upgrade stop $line: $err" >&2
      return 1
    fi
    stop="$line"
    break
  done < "$stops_file"
  if [[ -z "$stop" ]]; then
    echo "$target is past every upgrade stop; run /cdd-retrofit from this checkout."
    return 0
  fi

  # Reuse only a detached checkout exactly at the stop, and never one with changes: they
  # would leak into the template it renders.
  local checkout="" wt="" head="" dirty
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) wt="${line#worktree }" ;;
      "HEAD "*) head="${line#HEAD }" ;;
      detached)
        if [[ "$head" == "$stop" && "$wt" != "$main_path" && -d "$wt" ]]; then
          checkout="$wt"
          break
        fi ;;
    esac
  done < <(git -C "$main_path" worktree list --porcelain)
  if [[ -n "$checkout" ]]; then
    dirty="$(git -C "$checkout" status --porcelain)" || return 1
    if [[ -n "$dirty" ]]; then
      echo "$checkout has uncommitted changes; clean it or remove it, then rerun." >&2
      return 1
    fi
    echo "Reusing the CDD checkout at upgrade stop ${stop:0:7}: $checkout"
  else
    checkout="$(dirname "$main_path")/$(basename "$main_path")-stop-${stop:0:7}"
    git -C "$main_path" worktree add --detach "$checkout" "$stop" || return 1
  fi

  # Before the launch: cdd-dash's window closes when claude exits.
  echo "Once this stop's PR has landed and no other project needs the checkout, remove it with:"
  printf '  git -C %q worktree remove %q\n' "$main_path" "$checkout"
  echo "Then rerun /cdd-retrofit from the latest CDD."

  # `claude` stays shadowable and runs without CLAUDE_CODE_CHILD_SESSION, as in cdd-worktree.
  ( cd "$checkout" && unset CLAUDE_CODE_CHILD_SESSION && claude "/cdd-retrofit $target" )
}

# Whether the helpers under <tools-dir> differ from the install: 0 iff any is missing or not
# byte-identical there. Content, never a recorded version (§2.8). Extra installed files
# never count: install deletes nothing, so they would differ forever.
cdd-worktree-tools-differ() {
  local dir="$1" inst="$HOME/.cdd/tools" f
  shopt -s nullglob
  for f in "$dir/cdd-worktree.sh" "$dir/cdd-state.sh" "$dir/cdd-extensions.sh" "$dir"/adapters/*/*.sh; do
    [[ -f "$f" ]] || continue
    if ! cmp -s "$f" "$inst/${f#"$dir"/}"; then
      shopt -u nullglob
      return 0
    fi
  done
  shopt -u nullglob
  return 1
}

# `cdd-worktree.sh sync`: run by the checkout's post-merge / post-rewrite hook. When a pull
# landed on the default branch and changed tools/, re-run the install and print one line;
# otherwise do nothing, silently. Always returns 0: a hook must never fail the git command.
#
# The default branch comes from git alone: cdd-worktree-default-branch would announce the
# code-host adapter inside every pull.
cdd-worktree-sync() {
  local top ref default_branch
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  # Nothing installed, nothing to keep in step.
  [[ -n "$top" && -f "$HOME/.cdd/tools/cdd-worktree.sh" ]] || return 0
  if ref="$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)"; then
    default_branch="${ref#origin/}"
  else
    default_branch=main
  fi
  [[ "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" == "$default_branch" ]] || return 0
  cdd-worktree-tools-differ "$top/tools" || return 0
  # stdout only: a refusal's reason (a missing required tool) must reach the user.
  if bash "$top/tools/cdd-worktree.sh" install >/dev/null; then
    echo "cdd: updated the installed CDD helpers from this pull ($top); open shells pick it up on their next command." >&2
  else
    echo "cdd: this pull changed the CDD helpers, but reinstalling failed; run: bash $top/tools/cdd-worktree.sh install" >&2
  fi
  return 0
}

# Write the sync hooks (post-merge, post-rewrite: between them every `git pull` variant)
# into the CDD checkout at <top>. Never overwrites a hook without the marker line, and
# writes nothing under core.hooksPath; both say so. A hook is replaced by rename, never
# rewritten in place: the running hook may be the one that called this install.
cdd-worktree-install-hooks() {
  local top="$1" hooks_dir name hook tmp
  local marker="# Managed by cdd-worktree.sh install (CDD toolchain sync)"
  local -a written=()
  if [[ -n "$(git -C "$top" config core.hooksPath 2>/dev/null)" ]]; then
    echo "Note: core.hooksPath is set for $top, so no sync hook was written; pulls there will not update the install (after one, run: bash $top/tools/cdd-worktree.sh install)." >&2
    return 0
  fi
  hooks_dir="$(git -C "$top" rev-parse --path-format=absolute --git-path hooks 2>/dev/null)" || return 0
  mkdir -p "$hooks_dir" || return 0
  for name in post-merge post-rewrite; do
    hook="$hooks_dir/$name"
    if [[ -e "$hook" ]] && ! grep -qF "$marker" "$hook" 2>/dev/null; then
      echo "Note: $hook is not CDD's, so it was left alone; to keep the install current on pull, add to it: bash \"\$(git rev-parse --show-toplevel)/tools/cdd-worktree.sh\" sync" >&2
      continue
    fi
    tmp="$(mktemp "$hook.XXXXXX")" || continue
    # All logic is in the checkout's own `sync`, so a pull runs the code it just pulled.
    cat >"$tmp" <<HOOK
#!/bin/sh
${marker} -- regenerated on each install.
# After a pull lands on the default branch, reinstalls the CDD helpers when this checkout's
# tools/ differ from ~/.cdd/tools. Never fails the git command. To opt out, replace this
# file with your own: install never overwrites a hook it did not write.
[ "\$1" = amend ] && exit 0
# git exports GIT_DIR to a hook in a linked worktree; let git find the repo from the cwd.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
top="\$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
# A checkout whose helper predates \`sync\` (an old branch) has nothing to run.
grep -q '^cdd-worktree-sync()' "\$top/tools/cdd-worktree.sh" 2>/dev/null \\
  && bash "\$top/tools/cdd-worktree.sh" sync
exit 0
HOOK
    chmod +x "$tmp"
    if cmp -s "$tmp" "$hook"; then
      rm -f "$tmp"
    else
      mv -f "$tmp" "$hook"
    fi
    written+=("$name")
  done
  (( ${#written[@]} )) \
    && echo "Installed sync hooks (${written[*]}) in $hooks_dir: a pull of the default branch keeps the install current."
  return 0
}

# `cdd-worktree.sh update`: bring the install up to date with upstream main, or do the first
# install after a curl of this one file. For a machine with no CDD checkout; on demand only.
# Prints one result line; an unreachable upstream exits 1 and changes nothing.
# CDD_UPSTREAM_URL is a test knob: the toolchain-sync gate points it at a local stub.
cdd-worktree-update() {
  local url="${CDD_UPSTREAM_URL:-https://github.com/drabaioli/cdd.git}" tmp rc=0 first=0
  [[ -f "$HOME/.cdd/tools/cdd-state.sh" ]] || first=1
  tmp="$(mktemp -d)" || return 1
  if ! GIT_TERMINAL_PROMPT=0 git clone -q --depth 1 --filter=blob:none --sparse "$url" "$tmp/cdd" >/dev/null 2>&1 \
     || ! git -C "$tmp/cdd" sparse-checkout set tools >/dev/null 2>&1; then
    echo "cdd: could not fetch $url; nothing changed." >&2
    rm -rf "$tmp"
    return 1
  fi
  if ! cdd-worktree-tools-differ "$tmp/cdd/tools"; then
    echo "CDD helpers are up to date with upstream main."
  elif bash "$tmp/cdd/tools/cdd-worktree.sh" install >/dev/null; then
    # This also hooks the clone itself; harmless, it is deleted below.
    if (( first )); then
      echo "Installed the CDD helpers from upstream main; open a new shell so the commands are available."
    else
      echo "Updated the CDD helpers from upstream main; open shells pick it up on their next command."
    fi
  else
    echo "cdd: fetched upstream main, but installing it failed, so the install may be partly updated; re-run: bash ~/.cdd/tools/cdd-worktree.sh update" >&2
    rc=1
  fi
  rm -rf "$tmp"
  return "$rc"
}

# Install this helper to its stable home and wire it into the user's shells. Run directly,
# never sourced. Idempotent.
cdd-worktree-install() {
  if [[ $# -gt 0 && "$1" != "install" ]]; then
    echo "usage: cdd-worktree.sh [install|update|sync]" >&2
    return 2
  fi
  # Refuse before writing anything (process doc §2.18).
  cdd-require cdd-worktree git bash jq claude || return 4

  local dest_dir="$HOME/.cdd/tools"
  local dest="$dest_dir/cdd-worktree.sh"
  mkdir -p "$dest_dir" "$HOME/.cdd/handoffs"

  local src src_dir
  src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
  src_dir="$(dirname "$src")"
  if [[ "$src" != "$dest" ]]; then
    cp "$src" "$dest"
    chmod +x "$dest"
    echo "Installed helper: $dest"
  else
    echo "Helper already at $dest (running from the installed copy)."
  fi

  # The state helper's stdout is folded into one line; its stderr (notes, a refusal's
  # reason) still shows.
  if [[ -f "$src_dir/cdd-state.sh" ]]; then
    bash "$src_dir/cdd-state.sh" install >/dev/null || return $?
    echo "Installed helper: $dest_dir/cdd-state.sh"
  fi

  if [[ "$src_dir" != "$dest_dir" && -f "$src_dir/cdd-extensions.sh" ]]; then
    cp "$src_dir/cdd-extensions.sh" "$dest_dir/cdd-extensions.sh" || return 1
    chmod +x "$dest_dir/cdd-extensions.sh"
    echo "Installed helper: $dest_dir/cdd-extensions.sh"
  fi

  # A LIBRARY for the committed .cdd/<cap> shims to exec, deliberately not the machine rung
  # ~/.cdd/adapters/<cap>, so installing binds no project (ADR 0011). Shipped files are
  # overwritten, nothing is deleted. The installed copy has nothing to copy from.
  local lib_dir="$dest_dir/adapters" a rel lib_count=0
  if [[ "$src_dir" != "$dest_dir" && -d "$src_dir/adapters" ]]; then
    shopt -s nullglob
    for a in "$src_dir"/adapters/*/*.sh; do
      rel="${a#"$src_dir"/adapters/}"
      mkdir -p "$lib_dir/$(dirname "$rel")"
      cp "$a" "$lib_dir/$rel"
      chmod +x "$lib_dir/$rel"
      lib_count=$((lib_count + 1))
    done
    shopt -u nullglob
    echo "Installed adapter library: $lib_dir ($lib_count adapter(s))"
  fi

  # A lone copy (a curl of this one file) installs only itself.
  local missing=""
  [[ -f "$dest_dir/cdd-state.sh" ]] || missing="cdd-state.sh"
  [[ -f "$dest_dir/cdd-extensions.sh" ]] || missing="${missing:+$missing and }cdd-extensions.sh"
  [[ -d "$lib_dir" ]] || missing="${missing:+$missing and }the adapter library (adapters/)"
  if [[ -n "$missing" ]]; then
    echo "Note: not installed: $missing (nothing beside $src to install it from); fetch the rest with: bash ~/.cdd/tools/cdd-worktree.sh update" >&2
  fi

  # Hook the CDD checkout this runs from, never the installed copy nor a copy of tools/ that
  # merely sits inside some repo. -ef, not a string compare: $src is built from the logical
  # pwd, --show-toplevel answers the physical path.
  local src_top
  src_top="$(git -C "$src_dir" rev-parse --show-toplevel 2>/dev/null)" || src_top=""
  if [[ -n "$src_top" && "$src_top/tools/cdd-worktree.sh" -ef "$src" ]]; then
    cdd-worktree-install-hooks "$src_top"
  fi

  # With no shell rc at all, create ~/.bashrc so there is an entry point.
  local marker_begin="# --- CDD worktree helper (managed by cdd-worktree.sh install) BEGIN ---"
  local marker_end="# --- CDD worktree helper END ---"
  # Match the ACTIVE source line, not the marker, so `install` can repair a block disabled
  # by commenting.
  # shellcheck disable=SC2016
  local active_re='^[[:space:]]*\[\[ -f "\$HOME/\.cdd/tools/cdd-worktree\.sh" \]\] && source'
  local rc rcs=()
  [[ -f "$HOME/.bashrc" ]] && rcs+=("$HOME/.bashrc")
  [[ -f "$HOME/.zshrc"  ]] && rcs+=("$HOME/.zshrc")
  if (( ${#rcs[@]} == 0 )); then
    touch "$HOME/.bashrc"
    rcs+=("$HOME/.bashrc")
  fi
  for rc in "${rcs[@]}"; do
    if grep -qE "$active_re" "$rc" 2>/dev/null; then
      echo "Already wired: $rc (skipped)"
      continue
    fi
    if grep -qF "$marker_begin" "$rc" 2>/dev/null; then
      # Present but inactive: strip it, then re-append below. index() also matches a
      # commented marker.
      local tmp
      tmp="$(mktemp "${rc}.XXXXXX")" || return 1
      awk -v b="$marker_begin" -v e="$marker_end" '
        index($0, b) { skip = 1 }
        skip && index($0, e) { skip = 0; next }
        skip { next }
        { print }
      ' "$rc" > "$tmp" && mv -f "$tmp" "$rc"
      echo "Repaired disabled CDD block in $rc"
    fi
    cat >> "$rc" <<RCBLOCK

${marker_begin}
[[ -f "\$HOME/.cdd/tools/cdd-worktree.sh" ]] && source "\$HOME/.cdd/tools/cdd-worktree.sh"
${marker_end}
RCBLOCK
    echo "Wired: $rc"
  done

  # PATH shims, because the rc line reaches only interactive shells. The three cwd-changing
  # commands get one that FAILS LOUDLY: a shim cannot change its caller's cwd, so dispatching
  # would silently strand the caller.
  local bin_dir="$HOME/.local/bin" cmd
  mkdir -p "$bin_dir"
  for cmd in cdd-worktree cdd-worktree-resume cdd-worktree-done; do
    cat > "$bin_dir/$cmd" <<SHIM
#!/usr/bin/env bash
# Managed by cdd-worktree.sh install — cwd-changing command; do not hand-edit.
# Reaching this shim means '$cmd' is not loaded as a function, so its 'cd' can't
# take effect (a subshell can't change its parent's cwd). Refuse loudly.
echo "$cmd must run as a sourced shell function, not via the PATH shim." >&2
echo "It changes your shell's working directory, which a subshell cannot do." >&2
echo "Fix: open a new shell, or 'source ~/.cdd/tools/cdd-worktree.sh', then re-run." >&2
echo "If your shell rc CDD block was disabled: bash ~/.cdd/tools/cdd-worktree.sh install" >&2
exit 1
SHIM
    chmod +x "$bin_dir/$cmd"
  done
  # These three change no cwd, so they get a real source+dispatch shim.
  for cmd in cdd-worktree-list cdd-worktree-gc cdd-retrofit-at-stop; do
    cat > "$bin_dir/$cmd" <<SHIM
#!/usr/bin/env bash
# Managed by cdd-worktree.sh install — PATH entry point so this command resolves
# in non-interactive shells too. Regenerated on each install; do not hand-edit.
# The guards are load-bearing: without them, a missing or broken helper leaves the
# function undefined, the call below re-resolves to THIS shim through PATH, and the
# result is unbounded recursion rather than an error.
helper="\$HOME/.cdd/tools/cdd-worktree.sh"
if [[ ! -f "\$helper" ]]; then
  echo "$cmd: helper not found at \$helper; reinstall with: bash <cdd>/tools/cdd-worktree.sh install" >&2
  exit 127
fi
# shellcheck source=/dev/null
source "\$helper"
if ! declare -F $cmd >/dev/null 2>&1; then
  echo "$cmd: \$helper did not define $cmd; reinstall it." >&2
  exit 127
fi
$cmd "\$@"
SHIM
    chmod +x "$bin_dir/$cmd"
  done
  # cdd-extensions is a plain script, so its shim runs the file.
  cat > "$bin_dir/cdd-extensions" <<'SHIM'
#!/usr/bin/env bash
# Managed by cdd-worktree.sh install — PATH entry point. Regenerated on each install; do not
# hand-edit.
script="$HOME/.cdd/tools/cdd-extensions.sh"
if [[ ! -f "$script" ]]; then
  echo "cdd-extensions: not found at $script; reinstall with: bash ~/.cdd/tools/cdd-worktree.sh update" >&2
  exit 127
fi
exec bash "$script" "$@"
SHIM
  chmod +x "$bin_dir/cdd-extensions"
  echo "Installed PATH shims in $bin_dir: cdd-worktree-list, cdd-worktree-gc, cdd-retrofit-at-stop, cdd-extensions (dispatch); cdd-worktree, cdd-worktree-resume, cdd-worktree-done (refuse-if-unsourced)"
  case ":$PATH:" in
    *":$bin_dir:"*) ;;
    *) echo "Note: $bin_dir is not on your PATH; add it so the cdd-worktree* commands resolve everywhere." >&2 ;;
  esac

  # Migrate handoffs from the old location, leaving the originals in place.
  local old="$HOME/.claude-handoffs"
  if [[ -d "$old" ]]; then
    local migrated=0 proj name
    shopt -s nullglob
    for proj in "$old"/*/; do
      name="$(basename "$proj")"
      [[ -e "$HOME/.cdd/handoffs/$name" ]] && continue
      cp -R "$proj" "$HOME/.cdd/handoffs/$name" && migrated=1
    done
    shopt -u nullglob
    if (( migrated )); then
      echo "Migrated handoffs from $old/ to ~/.cdd/handoffs/ (originals left in place)."
    fi
  fi

  echo "Done. Open a new shell (or 'source' your rc) so cdd-worktree* are available."
}

# Executed directly: run the installer, `update` or `sync`. Sourced: only define the
# functions above. The explicit exit is load-bearing: `update` overwrites this very file,
# and bash reads a script as it goes, so it must never read past this block afterwards.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  case "${1:-}" in
    sync)   cdd-worktree-sync ;;
    update) cdd-worktree-update ;;
    *)      cdd-worktree-install "$@" ;;
  esac
  exit $?
fi
