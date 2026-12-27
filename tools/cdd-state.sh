#!/usr/bin/env bash
# CDD task-state helper: one shared, project-independent helper for every CDD project.
#
# Records a task's lifecycle stage, and the Claude Code sessions that worked it, in
#
#   ~/.cdd/handoffs/<repo-name>/<branch>.state.json
#
# The slash commands call it at their stage transitions. The record is ADVISORY: a
# consumer that finds it missing or stale falls back to inference (process doc §2.13).
# Its tools are not: a missing jq stops every verb but `stages` with exit 4, and install
# refuses without git, bash >= 4, jq and claude (process doc §2.18).
#
# Installed by `tools/cdd-worktree.sh install`, which runs this file's `install`; running
# that directly also works. Without a checkout, use the curl form in cdd-worktree.sh's
# header. Kept current with cdd-worktree.sh (ADR 0014).
# Schema, mechanics and reasons: doc/architecture/shell-helpers.md.
#
# Provides (when sourced):
#   cdd-state seed <branch> [--base <branch>]
#       Create the record at stage `scoped`, with the current session as its first entry
#       when $CLAUDE_CODE_SESSION_ID is set. Used by /cdd-next-step.
#   cdd-state lane <branch> <small|standard>
#       Record the task's lane (`standard`, the default, is written as null). Used by
#       /cdd-next-step right after `seed`, on the default branch, hence the positional
#       branch. Its own subcommand so that an older helper fails this call alone.
#   cdd-state issue-refs <branch> <ref>...
#       Record the issues the task was sourced from, on an existing record. Each call
#       replaces the whole list. Used by /cdd-next-step; read by /cdd-pre-pr, which emits
#       one close line per ref.
#   cdd-state partial-refs [<ref>...]
#       Mark which recorded refs the PR does only part of; a ref outside issue_refs exits
#       2 without writing. Each call replaces the list, and no refs clears it. Used by
#       /cdd-pre-pr in the feature worktree; cdd-worktree-done and -gc leave such a ref
#       open.
#   cdd-state set <stage> [--pr N]
#       Advance the current worktree's record to <stage>, and set the PR number with --pr.
#       Appends a {id, stage, dir} session entry unless $CLAUDE_CODE_SESSION_ID is empty
#       or already the last entry's id. Skips when the record is absent. Once the record
#       has a PR, a stage below pr_open keeps the current stage and prints a "stays" line
#       (ADR 0017).
#   cdd-state set-field <x-key> <json-value> [--branch <branch>]
#       Set one extension field on an existing record. The key must start with `x-`, a
#       namespace CDD's own logic never reads (process doc §2.13); an invalid JSON value
#       exits 2 without writing. Defaults to the current worktree's record.
#   cdd-state get <field>
#       Print one field of the current worktree's record.
#   cdd-state list --json
#       Print every task record on the machine, any repo, as {schema_version, tasks:
#       [{repo, branch, record} | {repo, branch, error}]}, error being `unparseable` or
#       `unsupported_schema_version`. Read-only, for other tools; needs no git repo. An
#       older helper exits 2.
#   cdd-state stages
#       Print the lifecycle stages, least to most advanced, one per line. Needs no record
#       and no jq: /cdd-retrofit uses it as a capability probe.
#
# `dir` on a session entry is the worktree root the session ran in: the `cd` target for
# `claude --resume`.
#
# With task-ref sync on (`git config cdd.syncTaskRef true`; off by default, ADR 0022),
# every verb that writes the record also pushes the handoff, plan file and record to
# `refs/cdd/<branch>` on origin, for cdd-worktree-resume on another machine.
#
# `seed` and `set` also refresh the per-repo marker (cdd-state-write-repo-marker).

# The schema version this helper writes; consumers version their parser on it.
CDD_STATE_SCHEMA_VERSION=1

# The per-repo marker's schema version, independent of the state record's.
CDD_REPO_MARKER_SCHEMA_VERSION=1

# Self-reload bookkeeping (bash only): the path this file was sourced from and its cksum
# then. Must not fail: bootstrap-cdd-project.sh sources this under set -e.
if [[ -n "${BASH_VERSION:-}" && -f "${BASH_SOURCE[0]:-}" ]]; then
  _CDD_STATE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
  _CDD_STATE_SUM="$(cksum <"$_CDD_STATE_FILE" 2>/dev/null)" || true
fi

# Re-source this file when it changed on disk since this shell sourced it; returns 0 when
# it did (the caller re-dispatches), else 1. The new sum is recorded first, so it cannot
# loop.
cdd-state-reload() {
  local sum
  [[ -n "${_CDD_STATE_FILE:-}" && -f "$_CDD_STATE_FILE" ]] || return 1
  sum="$(cksum <"$_CDD_STATE_FILE" 2>/dev/null)" || return 1
  [[ "$sum" != "${_CDD_STATE_SUM:-}" ]] || return 1
  _CDD_STATE_SUM="$sum"
  # shellcheck source=/dev/null
  source "$_CDD_STATE_FILE" || return 1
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

cdd-state-stages() {
  printf '%s\n' scoped plan_written implementation_done merged checks_passed \
                pr_open addressed
}

# The 0-based position of <stage> in cdd-state-stages, or nothing when unknown. In shell
# because jq's array `index` varies across versions.
cdd-state-stage-index() {
  local want="$1" s i=0
  while IFS= read -r s; do
    if [[ "$s" == "$want" ]]; then printf '%s\n' "$i"; return 0; fi
    i=$((i + 1))
  done < <(cdd-state-stages)
  return 1
}

# Printed after an unknown verb or stage: usually the project's commands are newer than
# this installed helper.
cdd-state-update-hint() {
  echo "cdd-state: if this project's commands need it, your installed helper may be older than them; update: bash ~/.cdd/tools/cdd-worktree.sh update" >&2
}

# The MAIN worktree of the current repo: not `--show-toplevel`, which names the feature
# worktree in a task session. Its basename is the <repo> in ~/.cdd/handoffs/<repo>/.
cdd-state-main-worktree() {
  local common_dir
  common_dir="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  [[ -n "$common_dir" ]] || return 1
  dirname "$common_dir"
}

# Path to the state record for the current worktree's branch.
cdd-state-file() {
  local main_wt repo_name branch
  main_wt="$(cdd-state-main-worktree)" || return 1
  repo_name="$(basename "$main_wt")"
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 1
  printf '%s\n' "$HOME/.cdd/handoffs/${repo_name}/${branch}.state.json"
}

# Atomic write: render to a temp file in the same dir, then mv into place.
cdd-state-write() {
  local dest="$1" content="$2" tmp
  tmp="$(mktemp "${dest}.XXXXXX")" || return 1
  printf '%s\n' "$content" >"$tmp" && mv -f "$tmp" "$dest"
}

# Write the per-repo marker ~/.cdd/handoffs/<repo>/repo.json: where this repo's MAIN
# worktree is. It outlives the tasks, so it must match none of cdd-worktree-gc's globs.
# Overwrites, so it self-heals when a repo moves.
#
# Advisory: any failure warns once and returns 0, so it never fails the state write that
# called it, nor a `set -e` caller (bootstrap-cdd-project.sh). Callers check for jq first.
# See shell-helpers.md, "Per-repo marker".
cdd-state-write-repo-marker() {
  local main_wt repo_name dir content
  main_wt="$(cdd-state-main-worktree)" || {
    echo "cdd-state: not in a git repo; skipping repo marker (advisory)." >&2; return 0; }
  repo_name="$(basename "$main_wt")"
  dir="$HOME/.cdd/handoffs/${repo_name}"
  mkdir -p "$dir" 2>/dev/null || {
    echo "cdd-state: could not create $dir; skipping repo marker (advisory)." >&2; return 0; }
  content="$(jq -n \
    --argjson v "$CDD_REPO_MARKER_SCHEMA_VERSION" \
    --arg name "$repo_name" \
    --arg path "$main_wt" \
    '{schema_version: $v, name: $name, path: $path}' 2>/dev/null)" || {
    echo "cdd-state: could not render repo marker (jq failed); skipping (advisory)." >&2
    return 0; }
  cdd-state-write "${dir}/repo.json" "$content" \
    || echo "cdd-state: could not write ${dir}/repo.json; skipping (advisory)." >&2
  return 0
}

# Sync the handoff, plan and state record to refs/cdd/<branch> on origin, for
# cdd-worktree-resume elsewhere. Force-pushed: latest wins. Best-effort: any failure warns
# once and returns 0, so it never fails the state write that called it. Plumbing only, so
# it never touches the index or working tree; a fixed identity, so an unset git user
# cannot fail it. See shell-helpers.md, "Task-ref sync".
cdd-state-push-ref() {
  local handoff_md="$1" state_json="$2" branch="$3"
  # Opt-in (ADR 0022). Exit 1 means unset, the silent default; any other failure is not a
  # boolean, so warn and do not push.
  local sync rc=0
  sync="$(git config --bool cdd.syncTaskRef 2>/dev/null)" || rc=$?
  if (( rc > 1 )); then
    echo "cdd-state: could not read cdd.syncTaskRef as a boolean; not syncing the task ref (advisory)." >&2
    return 0
  fi
  [[ "$sync" == true ]] || return 0
  # Derived, not passed, so no caller can forget it. Absent until /cdd-plan writes it.
  local plan_md="${handoff_md%.md}.plan.md"
  local entries="" blob
  # In any order: `git mktree` sorts the entries itself.
  if [[ -f "$handoff_md" ]]; then
    blob="$(git hash-object -w "$handoff_md" 2>/dev/null)" \
      || { echo "cdd-state: could not hash handoff; skipping ref sync (advisory)." >&2; return 0; }
    entries+="100644 blob ${blob}"$'\t'"handoff.md"$'\n'
  fi
  if [[ -f "$plan_md" ]]; then
    blob="$(git hash-object -w "$plan_md" 2>/dev/null)" \
      || { echo "cdd-state: could not hash plan; skipping ref sync (advisory)." >&2; return 0; }
    entries+="100644 blob ${blob}"$'\t'"plan.md"$'\n'
  fi
  if [[ -f "$state_json" ]]; then
    # No local paths leave the machine: dropped from the pushed copy only (ADR 0022).
    local filtered
    filtered="$(jq 'del(.sessions[]?.dir)' "$state_json" 2>/dev/null)" \
      || { echo "cdd-state: could not filter state; skipping ref sync (advisory)." >&2; return 0; }
    blob="$(printf '%s\n' "$filtered" | git hash-object -w --stdin 2>/dev/null)" \
      || { echo "cdd-state: could not hash state; skipping ref sync (advisory)." >&2; return 0; }
    entries+="100644 blob ${blob}"$'\t'"state.json"$'\n'
  fi
  [[ -z "$entries" ]] && return 0
  local tree commit
  tree="$(printf '%s' "$entries" | git mktree 2>/dev/null)" \
    || { echo "cdd-state: git mktree failed; skipping ref sync (advisory)." >&2; return 0; }
  commit="$(GIT_AUTHOR_NAME=cdd GIT_AUTHOR_EMAIL=cdd@local \
            GIT_COMMITTER_NAME=cdd GIT_COMMITTER_EMAIL=cdd@local \
            git commit-tree "$tree" -m "cdd: sync ${branch}" 2>/dev/null)" \
    || { echo "cdd-state: git commit-tree failed; skipping ref sync (advisory)." >&2; return 0; }
  if git push --force origin "${commit}:refs/cdd/${branch}" 2>/dev/null; then
    echo "Synced task ref: refs/cdd/${branch}"
  else
    echo "cdd-state: could not push refs/cdd/${branch} (no origin/offline?); state stays local (advisory)." >&2
  fi
  return 0
}

cdd-state() {
  if cdd-state-reload; then cdd-state "$@"; return; fi
  # Before the jq check: `stages` is a capability probe that must answer without jq (§2.8),
  # `install` runs its own full check, and help needs no tool.
  case "${1:-}" in
    stages) cdd-state-stages; return 0 ;;
    install) shift; cdd-state-install "$@"; return ;;
    ""|-h|--help|help)
      echo "usage: cdd-state {seed <branch> [--base <branch>] | lane <branch> <small|standard> | issue-refs <branch> <ref>... | partial-refs [<ref>...] | set <stage> [--pr N] | set-field <x-key> <json-value> [--branch <branch>] | get <field> | list --json | stages | install}" >&2
      [[ -n "${1:-}" ]] || return 2; return 0 ;;
  esac

  # Every other verb needs jq (process doc §2.18). An absent record is a quiet skip, below.
  cdd-require cdd-state jq || return 4

  local cmd="$1"; shift 2>/dev/null
  case "$cmd" in
    seed)
      local branch="$1"; shift 2>/dev/null
      # Otherwise `seed --help` would write a record, and push a ref, named `--help`.
      case "$branch" in
        -h|--help) echo "usage: cdd-state seed <branch> [--base <branch>]" >&2; return 0 ;;
        -*) echo "cdd-state seed: '$branch' looks like an option, not a branch name." >&2; return 2 ;;
      esac
      local base=""
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --base) base="$2"; shift 2 ;;
          *) echo "cdd-state seed: unknown arg '$1'" >&2; return 2 ;;
        esac
      done
      if [[ -z "$branch" ]]; then
        echo "usage: cdd-state seed <branch> [--base <branch>]" >&2
        return 2
      fi
      local main_wt repo_name dir
      main_wt="$(cdd-state-main-worktree)" || return 1
      repo_name="$(basename "$main_wt")"
      dir="$HOME/.cdd/handoffs/${repo_name}"
      mkdir -p "$dir"
      # Advisory; never fails the seed.
      cdd-state-write-repo-marker
      # Record this /cdd-next-step session so it can be resumed too. No session id (older
      # Claude Code) means an empty list, not a guess.
      local sid="${CLAUDE_CODE_SESSION_ID:-}" toplevel sessions='[]'
      toplevel="$(git rev-parse --show-toplevel 2>/dev/null)"
      if [[ -n "$sid" ]]; then
        sessions="$(jq -n --arg id "$sid" --arg dir "$toplevel" \
          '[{id: $id, stage: "scoped", dir: $dir}]')" || return 1
      fi
      local content
      # base_branch: what the task was cut from and merges back into (§2.13). null means
      # none recorded, and consumers use the default branch. Never mutated after this.
      content="$(jq -n \
        --argjson v "$CDD_STATE_SCHEMA_VERSION" \
        --arg branch "$branch" \
        --arg base "$base" \
        --argjson sessions "$sessions" \
        '{schema_version: $v, branch: $branch, stage: "scoped", pr: null, base_branch: ($base | if . == "" then null else . end), sessions: $sessions}')" || return 1
      if cdd-state-write "${dir}/${branch}.state.json" "$content"; then
        echo "Seeded state: ${dir}/${branch}.state.json"
        # Land the handoff and the fresh state on the ref.
        cdd-state-push-ref "${dir}/${branch}.md" "${dir}/${branch}.state.json" "$branch"
      fi
      ;;
    lane)
      local branch="$1"; shift 2>/dev/null
      case "$branch" in
        -h|--help) echo "usage: cdd-state lane <branch> <small|standard>" >&2; return 0 ;;
        -*) echo "cdd-state lane: '$branch' looks like an option, not a branch name." >&2; return 2 ;;
      esac
      local lane="${1:-}"
      if [[ -z "$branch" || -z "$lane" ]]; then
        echo "usage: cdd-state lane <branch> <small|standard>" >&2
        return 2
      fi
      case "$lane" in
        small|standard) ;;
        *) echo "cdd-state lane: invalid lane '$lane' (one of: small standard)" >&2; return 2 ;;
      esac
      # Passed in, not derived: /cdd-next-step runs on the default branch.
      local main_wt repo_name file
      main_wt="$(cdd-state-main-worktree)" || return 1
      repo_name="$(basename "$main_wt")"
      file="$HOME/.cdd/handoffs/${repo_name}/${branch}.state.json"
      # Writers never fabricate a record; only `seed` creates one.
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # Set once, never mutated; `standard` is null, so absent and standard are one state.
      # No session entry: this is the session that just seeded.
      local content
      # shellcheck disable=SC2016  # $lane is a jq variable, not a shell expansion
      content="$(jq --arg lane "$lane" \
        '.lane = ($lane | if . == "standard" then null else . end)' "$file")" \
        || { echo "cdd-state: failed to update $file" >&2; return 1; }
      if cdd-state-write "$file" "$content"; then
        echo "Lane: $(basename "$file") -> $lane"
        cdd-state-push-ref "${file%.state.json}.md" "$file" "$branch"
      fi
      ;;
    issue-refs)
      # `${1:-}`: under a caller's `set -u`, `$1` would die before the usage line.
      local branch="${1:-}"; shift 2>/dev/null
      case "$branch" in
        -h|--help) echo "usage: cdd-state issue-refs <branch> <ref>..." >&2; return 0 ;;
        -*) echo "cdd-state issue-refs: '$branch' looks like an option, not a branch name." >&2; return 2 ;;
      esac
      if [[ -z "$branch" || $# -eq 0 ]]; then
        echo "usage: cdd-state issue-refs <branch> <ref>..." >&2
        return 2
      fi
      local r
      for r in "$@"; do
        case "$r" in
          -*) echo "cdd-state issue-refs: '$r' looks like an option, not a ref." >&2; return 2 ;;
          "") echo "cdd-state issue-refs: empty ref." >&2; return 2 ;;
        esac
      done
      local main_wt repo_name file
      main_wt="$(cdd-state-main-worktree)" || return 1
      repo_name="$(basename "$main_wt")"
      file="$HOME/.cdd/handoffs/${repo_name}/${branch}.state.json"
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # Replaces the whole list. An annotation, like `lane`: no session entry, no marker.
      local content
      # shellcheck disable=SC2016  # $ARGS.positional is jq's own, not a shell expansion
      # The record comes on stdin: under --args a file name would be taken as a ref.
      content="$(jq --args '.issue_refs = $ARGS.positional' -- "$@" <"$file")" \
        || { echo "cdd-state: failed to update $file" >&2; return 1; }
      if cdd-state-write "$file" "$content"; then
        echo "Issue refs: $(basename "$file") -> $*"
        cdd-state-push-ref "${file%.state.json}.md" "$file" "$branch"
      fi
      ;;
    partial-refs)
      local r
      for r in "$@"; do
        case "$r" in
          -h|--help) echo "usage: cdd-state partial-refs [<ref>...]" >&2; return 0 ;;
          -*) echo "cdd-state partial-refs: '$r' looks like an option, not a ref." >&2; return 2 ;;
          "") echo "cdd-state partial-refs: empty ref." >&2; return 2 ;;
        esac
      done
      # Cwd-derived: its only writer, /cdd-pre-pr, runs in the feature worktree.
      local file branch
      file="$(cdd-state-file)" || return 1
      branch="$(basename "${file%.state.json}")"
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # A mistyped ref would leave the real issue unmarked, and it would close after the
      # merge.
      local stray
      # shellcheck disable=SC2016  # $ARGS.positional is jq's own, not a shell expansion
      stray="$(jq -r --args '($ARGS.positional - (.issue_refs // [])) | join(" ")' -- "$@" <"$file")" \
        || { echo "cdd-state: failed to read $file" >&2; return 1; }
      if [[ -n "$stray" ]]; then
        echo "cdd-state partial-refs: not in the record's issue_refs: $stray" >&2
        return 2
      fi
      # Replaces the whole list; no refs writes [], which clears it. An annotation, like
      # `lane`.
      local content
      # shellcheck disable=SC2016  # $ARGS.positional is jq's own, not a shell expansion
      content="$(jq --args '.partial_refs = $ARGS.positional' -- "$@" <"$file")" \
        || { echo "cdd-state: failed to update $file" >&2; return 1; }
      if cdd-state-write "$file" "$content"; then
        echo "Partial refs: $(basename "$file") -> ${*:-none}"
        cdd-state-push-ref "${file%.state.json}.md" "$file" "$branch"
      fi
      ;;
    set-field)
      # `${1:-}`: as in `issue-refs`.
      local key="${1:-}"; shift 2>/dev/null
      case "$key" in
        -h|--help) echo "usage: cdd-state set-field <x-key> <json-value> [--branch <branch>]" >&2; return 0 ;;
        -*) echo "cdd-state set-field: '$key' looks like an option, not a field name." >&2; return 2 ;;
      esac
      local value="${1:-}"; shift 2>/dev/null
      local branch=""
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --branch) branch="$2"; shift 2 ;;
          *) echo "cdd-state set-field: unknown arg '$1'" >&2; return 2 ;;
        esac
      done
      if [[ -z "$key" || -z "$value" ]]; then
        echo "usage: cdd-state set-field <x-key> <json-value> [--branch <branch>]" >&2
        return 2
      fi
      # Enforced: without the prefix this verb would bypass `set`'s stage check (`set-field
      # stage merged`). CDD's own fields get their own subcommand. Loosening this later is
      # additive; tightening it would break extensions.
      case "$key" in
        x-*) ;;
        *) echo "cdd-state set-field: '$key' is outside the extension namespace; keys must start with 'x-'." >&2
           return 2 ;;
      esac
      # Before touching the file. Not `jq -e .`: it fails on null and false, both valid here.
      if ! jq empty <<<"$value" 2>/dev/null; then
        echo "cdd-state set-field: value is not valid JSON: $value" >&2
        return 2
      fi
      # --branch is for a caller standing on the default branch.
      local file
      if [[ -n "$branch" ]]; then
        local main_wt repo_name
        main_wt="$(cdd-state-main-worktree)" || return 1
        repo_name="$(basename "$main_wt")"
        file="$HOME/.cdd/handoffs/${repo_name}/${branch}.state.json"
      else
        file="$(cdd-state-file)" || return 1
        branch="$(basename "${file%.state.json}")"
      fi
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # Assign one field, so every other key rides through (pinned by the state-extension
      # gate). An annotation, like `lane`: no session entry, no marker.
      local content
      # shellcheck disable=SC2016  # $k/$v are jq variables, not shell expansions
      content="$(jq --arg k "$key" --argjson v "$value" '.[$k] = $v' "$file")" \
        || { echo "cdd-state: failed to update $file" >&2; return 1; }
      if cdd-state-write "$file" "$content"; then
        echo "Field: $(basename "$file") -> $key"
        cdd-state-push-ref "${file%.state.json}.md" "$file" "$branch"
      fi
      ;;
    set)
      local stage="$1"; shift 2>/dev/null
      local pr=""
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --pr) pr="$2"; shift 2 ;;
          *) echo "cdd-state set: unknown arg '$1'" >&2; return 2 ;;
        esac
      done
      if [[ -z "$stage" ]] || ! cdd-state-stages | grep -qx "$stage"; then
        echo "cdd-state set: invalid stage '$stage' (one of: $(cdd-state-stages | paste -sd' '))" >&2
        cdd-state-update-hint
        return 2
      fi
      # Before the absent-record return: the marker is per-repo, so a repo whose records
      # have all been reaped still gets one.
      cdd-state-write-repo-marker
      local file
      file="$(cdd-state-file)" || return 1
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # The PR floor (ADR 0017): once the record has a PR, a stage below pr_open is held, not
      # written. The filter applies --pr FIRST, so a PR given in this call counts. A held
      # write still appends the session entry, with the requested stage, and still syncs.
      local below=false
      if (( $(cdd-state-stage-index "$stage") < $(cdd-state-stage-index pr_open) )); then
        below=true
      fi
      # The filter's $names are jq variables.
      # shellcheck disable=SC2016
      local filter='(if $pr != "" then .pr = ($pr | tonumber) else . end)'
      # shellcheck disable=SC2016
      filter="$filter"' | (if .pr != null and $below then . else .stage = $stage end)'
      # Append this session unless it is already the last entry.
      local sid="${CLAUDE_CODE_SESSION_ID:-}" toplevel
      toplevel="$(git rev-parse --show-toplevel 2>/dev/null)"
      if [[ -n "$sid" ]]; then
        filter="$filter | if (.sessions[-1].id // \"\") == \$sid then . else .sessions += [{id: \$sid, stage: \$stage, dir: \$dir}] end"
      fi
      local content
      content="$(jq \
        --arg stage "$stage" \
        --arg pr "$pr" \
        --arg sid "$sid" \
        --arg dir "$toplevel" \
        --argjson below "$below" \
        "$filter" "$file")" || { echo "cdd-state: failed to update $file" >&2; return 1; }
      # From the condition, not from comparing stages: a record already below pr_open, asked
      # for that same stage, is held too.
      local held_pr=""
      [[ "$below" == true ]] && held_pr="$(jq -r '.pr // empty' <<<"$content")"
      if cdd-state-write "$file" "$content"; then
        if [[ -n "$held_pr" ]]; then
          echo "State: $(basename "$file") stays $(jq -r '.stage' <<<"$content") (PR #$held_pr open; $stage not recorded as stage)"
        else
          echo "State: $(basename "$file") -> $stage${pr:+ (pr #$pr)}"
        fi
        local base="${file%.state.json}"
        cdd-state-push-ref "${base}.md" "$file" "$(basename "$base")"
      fi
      ;;
    get)
      # Read-only. Empty when the record or field is absent or null; an array prints one
      # element per line.
      local field="$1"
      if [[ -z "$field" ]]; then
        echo "usage: cdd-state get <field>" >&2
        return 2
      fi
      local file
      file="$(cdd-state-file)" || return 0
      [[ -f "$file" ]] || return 0
      jq -r --arg f "$field" '.[$f] // empty | if type == "array" then .[] else . end' \
        "$file" 2>/dev/null || return 0
      ;;
    list)
      # Read-only. A record that cannot be read is listed with an error, not dropped. -s
      # turns an empty file, or two concatenated values, into one `unparseable` entry.
      if [[ "${1:-}" != "--json" || $# -ne 1 ]]; then
        echo "usage: cdd-state list --json" >&2
        return 2
      fi
      local f repo branch
      for f in "$HOME"/.cdd/handoffs/*/*.state.json; do
        [[ -f "$f" ]] || continue
        repo="$(basename "$(dirname "$f")")"
        branch="$(basename "$f" .state.json)"
        jq -cs --arg repo "$repo" --arg branch "$branch" --argjson v "$CDD_STATE_SCHEMA_VERSION" \
          '{repo: $repo, branch: $branch} + (if length != 1 then {error: "unparseable"}
            elif (.[0] | type) == "object" and .[0].schema_version == $v then {record: .[0]}
            else {error: "unsupported_schema_version"} end)' "$f" 2>/dev/null \
          || jq -nc --arg repo "$repo" --arg branch "$branch" \
            '{repo: $repo, branch: $branch, error: "unparseable"}'
      done | jq -s --argjson v "$CDD_STATE_SCHEMA_VERSION" '{schema_version: $v, tasks: .}'
      ;;
    *)
      echo "usage: cdd-state {seed <branch> [--base <branch>] | lane <branch> <small|standard> | issue-refs <branch> <ref>... | partial-refs [<ref>...] | set <stage> [--pr N] | set-field <x-key> <json-value> [--branch <branch>] | get <field> | list --json | stages | install}" >&2
      cdd-state-update-hint
      return 2
      ;;
  esac
}

# Install this helper to its stable home and wire it into the user's shells. Run directly,
# never sourced; normally by `cdd-worktree.sh install`. Idempotent.
cdd-state-install() {
  if [[ $# -gt 0 && "$1" != "install" ]]; then
    echo "usage: cdd-state.sh [install]" >&2
    return 2
  fi
  # Refuse before writing anything (process doc §2.18).
  cdd-require cdd-state git bash jq claude || return 4

  local dest_dir="$HOME/.cdd/tools"
  local dest="$dest_dir/cdd-state.sh"
  mkdir -p "$dest_dir" "$HOME/.cdd/handoffs"

  local src
  src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
  if [[ "$src" != "$dest" ]]; then
    cp "$src" "$dest"
    chmod +x "$dest"
    echo "Installed helper: $dest"
  else
    echo "Helper already at $dest (running from the installed copy)."
  fi

  local marker_begin="# --- CDD state helper (managed by cdd-state.sh install) BEGIN ---"
  local marker_end="# --- CDD state helper END ---"
  # Match the ACTIVE source line, not the marker, so `install` can repair a block disabled
  # by commenting.
  # shellcheck disable=SC2016
  local active_re='^[[:space:]]*\[\[ -f "\$HOME/\.cdd/tools/cdd-state\.sh" \]\] && source'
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
[[ -f "\$HOME/.cdd/tools/cdd-state.sh" ]] && source "\$HOME/.cdd/tools/cdd-state.sh"
${marker_end}
RCBLOCK
    echo "Wired: $rc"
  done

  # A PATH shim, because the rc line reaches only interactive shells: without it every
  # `cdd-state set` from Claude Code's Bash tool would silently do nothing. See
  # shell-helpers.md, "PATH shims and the cwd constraint".
  local bin_dir="$HOME/.local/bin"
  local shim="$bin_dir/cdd-state"
  mkdir -p "$bin_dir"
  cat > "$shim" <<'SHIM'
#!/usr/bin/env bash
# Managed by cdd-state.sh install — thin PATH entry point so `cdd-state` resolves
# in non-interactive shells too. Regenerated on each install; do not hand-edit.
# The guards are load-bearing: without them, a missing or broken helper leaves the
# function undefined, the call below re-resolves to THIS shim through PATH, and the
# result is unbounded recursion rather than an error.
helper="$HOME/.cdd/tools/cdd-state.sh"
if [[ ! -f "$helper" ]]; then
  echo "cdd-state: helper not found at $helper; reinstall with: bash <cdd>/tools/cdd-worktree.sh install" >&2
  exit 127
fi
# shellcheck source=/dev/null
source "$helper"
if ! declare -F cdd-state >/dev/null 2>&1; then
  echo "cdd-state: $helper did not define cdd-state; reinstall it." >&2
  exit 127
fi
cdd-state "$@"
SHIM
  chmod +x "$shim"
  echo "Installed PATH shim: $shim"
  case ":$PATH:" in
    *":$bin_dir:"*) ;;
    *) echo "Note: $bin_dir is not on your PATH; add it so cdd-state resolves everywhere." >&2 ;;
  esac

  echo "Done. Open a new shell (or 'source' your rc) so cdd-state is available."
}

# Executed directly: install. Sourced: only define the functions above.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  cdd-state-install "$@"
fi
