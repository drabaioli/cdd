#!/usr/bin/env bash
# CDD task-state helper — one shared, project-independent helper for every CDD project.
#
# Records where a task sits in its lifecycle and which Claude Code sessions have
# worked it, in a small JSON sibling of the handoff:
#
#   ~/.cdd/handoffs/<repo-name>/<branch>.state.json
#
# The slash commands call this helper at their stage transitions instead of
# hand-editing the JSON, so writes are atomic and well-formed (no malformed-JSON
# or wrong-field failure mode). The record is ADVISORY and reconstructible: it is
# only as reliable as the command steps that write it, and a consumer that finds
# it missing or stale falls back to inference. See the process doc section 2.13.
# Its tools are not advisory: a missing jq stops every verb but `stages` with exit 4,
# and install refuses without git, bash >= 4, jq and claude (process doc §2.18).
#
# Installed by `tools/cdd-worktree.sh install`, which runs this file's `install` from
# beside it (issue #150): it copies this script to a stable home that does NOT depend
# on a live CDD checkout, and wires your shell to source it. Without a checkout, use
# the curl-then-`update` form in cdd-worktree.sh's header. Running `install` here
# directly still works.
#
# Kept current alongside cdd-worktree.sh (ADR 0014): a pull of a CDD checkout that
# install hooked reinstalls both, and `bash ~/.cdd/tools/cdd-worktree.sh update`
# updates both from upstream main. A shell that sourced this file before a reinstall
# re-sources it on its next `cdd-state` call (cdd-state-reload), silently.
#
# Provides (when sourced):
#   cdd-state seed <branch>        Create the record beside the handoff, at stage
#                                      `scoped`. Used by /cdd-next-step on the
#                                      default branch. Records the current (handoff)
#                                      session as a {id, stage, dir} entry when
#                                      $CLAUDE_CODE_SESSION_ID is set, so the handoff
#                                      session is resumable too; otherwise seeds an
#                                      empty `sessions` (older Claude Code — no id).
#   cdd-state lane <branch> <lane>  Mark which lane the task takes, `small` or
#                                      `standard` (`standard` renders null, i.e. the
#                                      default). Used by /cdd-next-step right after
#                                      `seed`, on the default branch, which is why the
#                                      branch is positional. A separate subcommand,
#                                      not a `seed` flag, for failure isolation
#                                      (doc/architecture/shell-helpers.md).
#   cdd-state issue-refs <branch> <ref>...
#                                  Record the issue reference(s) the task was sourced
#                                      from, as a JSON array of strings, on an existing
#                                      record. Used by /cdd-next-step in issue-driven
#                                      mode, on the default branch (hence the positional
#                                      branch), and read back by /cdd-pre-pr to emit one
#                                      close line per ref. Its own subcommand, like
#                                      `lane`, so an older helper fails this one call.
#                                      AMENDABLE, unlike base_branch and lane: each call
#                                      replaces the whole list, so a task that grows a
#                                      second issue re-runs the verb with the full set.
#   cdd-state partial-refs [<ref>...]
#                                  Mark which recorded refs the PR does only part of,
#                                      as `partial_refs` (a subset of issue_refs; a ref
#                                      outside it exits 2 without writing). Used by
#                                      /cdd-pre-pr in the feature worktree, so the
#                                      record is cwd-derived; read by cdd-worktree-done
#                                      and -gc, which leave such a ref open. Each call
#                                      replaces the list; no refs writes [] (clears it).
#   cdd-state set <stage> [--pr N] Advance an existing record to <stage> (and set
#                                      the PR number with --pr). Derives repo/branch
#                                      from the current worktree. Skips silently if
#                                      the record is absent (writers never fabricate
#                                      one). Appends a {id, stage, dir} entry for
#                                      $CLAUDE_CODE_SESSION_ID unless it is empty or
#                                      already the last entry's id. PR floor: once the
#                                      record has a PR (--pr in the same call counts),
#                                      a stage below pr_open keeps the current stage,
#                                      prints a "stays" line, and still appends the
#                                      session entry with the requested stage.
#   cdd-state set-field <x-key> <json-value> [--branch <branch>]
#                                  Set one extension field on an existing record.
#                                      The key must start with `x-`: that namespace is
#                                      reserved for extensions, and CDD's own logic
#                                      never reads it (process doc 2.13). The value is
#                                      JSON — an object, array or scalar — and an
#                                      invalid one exits 2 without writing. Defaults to
#                                      the cwd-derived record; --branch names another,
#                                      for a caller standing on the default branch. Like
#                                      `lane` it appends no session entry and writes no
#                                      per-repo marker: it annotates a task rather than
#                                      advancing it. Adding a field needs no
#                                      schema_version bump.
#   cdd-state list --json          Print every task record on the machine, any repo,
#                                      as {schema_version, tasks: [{repo, branch,
#                                      record} | {repo, branch, error}]}, error being
#                                      `unparseable` or `unsupported_schema_version`.
#                                      Read-only, for other tools; needs no record and
#                                      no git repo. An older helper exits 2.
#   cdd-state stages               Print the lifecycle enum, least -> most advanced,
#                                      one stage per line. Read-only, needs no record
#                                      and no jq; it is the capability probe an older
#                                      helper fails (see /cdd-retrofit's helper probe).
#
# `dir` on a session entry is the worktree root the session ran in (from
# `git rev-parse --show-toplevel`): the natural `cd` target for `claude --resume`.
#
# When the human has turned task-ref sync on (`git config cdd.syncTaskRef true`, per clone
# or --global; off by default, ADR 0022), every verb that writes the record (`seed`, `lane`,
# `issue-refs`, `partial-refs`, `set`, `set-field`) also syncs the handoff + plan file +
# record to a per-task ref `refs/cdd/<branch>` on origin (best-effort, advisory), so a
# resume on another machine can materialize them; the pushed record carries no
# `sessions[].dir`. See cdd-worktree-resume and shell-helpers.md.
#
# `seed` and `set` also refresh the per-repo marker `~/.cdd/handoffs/<repo>/repo.json`, which
# records this repo's main worktree and is the one artifact in that directory that
# survives task GC (see cdd-state-write-repo-marker). It is machine-local and is
# never carried on the task ref.
#
# Stages (a single enum; the record carries no separate status):
#   scoped  plan_written  implementation_done  merged  checks_passed
#   pr_open  addressed
# Once a PR is recorded the stage never drops below pr_open (`set` holds it); before
# a PR there is no floor, so `merged` after `checks_passed` and a re-plan still write.

# The schema version this helper writes; consumers version their parser on it.
CDD_STATE_SCHEMA_VERSION=1

# The per-repo marker's schema version, deliberately independent of the state
# record's: the two files carry unrelated shapes and can evolve apart.
CDD_REPO_MARKER_SCHEMA_VERSION=1

# Self-reload bookkeeping (bash only), as in cdd-worktree.sh: the absolute path this
# file was sourced from and its cksum then, so `cdd-state` can pick up a reinstall in a
# long-lived shell. Must not fail: bootstrap-cdd-project.sh sources this under set -e.
if [[ -n "${BASH_VERSION:-}" && -f "${BASH_SOURCE[0]:-}" ]]; then
  _CDD_STATE_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
  _CDD_STATE_SUM="$(cksum <"$_CDD_STATE_FILE" 2>/dev/null)" || true
fi

# Re-source this file when it changed on disk since this shell sourced it; returns 0
# when it reloaded (the caller re-dispatches), 1 otherwise. Same contract as
# cdd-worktree-reload: the new sum is recorded before the source, so it cannot loop.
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
# side effect, with exit 4 and one line naming it and how to install it. Both helpers
# define these same functions with the same bodies, so whichever file a shell sourced
# last, the definition is the same one.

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

# cdd-require <prog> <tool>...: return 4 after one stderr line per missing tool (all of
# them, so one run lists everything), 0 when every one is present. The `bash` pseudo-tool
# means the bash on PATH reports major version >= 4: the shims run `#!/usr/bin/env bash`.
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

# The 0-based position of <stage> in cdd-state-stages, or nothing for an unknown
# stage. Stage order is compared here in shell so jq only ever sees a boolean
# (jq's array `index` varies across versions).
cdd-state-stage-index() {
  local want="$1" s i=0
  while IFS= read -r s; do
    if [[ "$s" == "$want" ]]; then printf '%s\n' "$i"; return 0; fi
    i=$((i + 1))
  done < <(cdd-state-stages)
  return 1
}

# The one line after an unknown verb or stage: the usual cause is a project's commands
# that are newer than this installed helper, so name the remedy.
cdd-state-update-hint() {
  echo "cdd-state: if this project's commands need it, your installed helper may be older than them; update: bash ~/.cdd/tools/cdd-worktree.sh update" >&2
}

# The MAIN worktree of the current repo — the dirname of git's common dir, NOT
# `--show-toplevel`, which names the feature worktree when a task session asks.
# Its basename is the repo name that namespaces ~/.cdd/handoffs/<repo>/.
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

# Write the per-repo marker ~/.cdd/handoffs/<repo>/repo.json — {schema_version, name,
# path} — recording where this repo's MAIN worktree lives. Everything else in that
# directory is task-scoped and reaped when the task merges, so once a repo's tasks are
# all done the directory goes empty and the repo becomes unlocatable; the marker is the
# one artifact that outlives them (GC's candidate set globs *.md and *.state.json plus
# refs/cdd/*, none of which it matches). Overwrites unconditionally, so it self-heals
# when a repo moves or is re-cloned — latest writer wins, like the task ref.
#
# Advisory end-to-end, like the rest of this helper: a failing rev-parse, an unwritable
# directory, or a failing jq render warns once and returns 0. It must never fail the state
# write that called it, nor a `set -e` caller (bootstrap-cdd-project.sh sources this file).
# A missing jq never reaches it: both callers (`cdd-state`, the bootstrap script) check the
# required tools first. See doc/architecture/shell-helpers.md.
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

# Sync the handoff + plan + state record to a per-task ref refs/cdd/<branch> on origin,
# so a resume on another machine can materialize them (see cdd-worktree-resume). Runs
# only when `cdd.syncTaskRef` is true (off by default, ADR 0022); the pushed state.json
# drops each session's local `dir`, while the local record keeps it. Bundles
# whichever of the three files exist into a git tree (stable in-tree names handoff.md /
# plan.md / state.json, decoupled from the branch-named on-disk files), wraps it in a
# parentless commit, and force-pushes (advisory, latest-wins). Best-effort end-to-end:
# no origin, offline, a missing object, or a rejected push warns once and returns 0 — it must
# never fail the state write that called it. Uses plumbing only (hash-object/mktree/
# commit-tree), so it never touches the index or working tree. The commit uses a fixed
# cdd/cdd@local identity so it never depends on (or fails from) an unset user git
# identity; the SHA is irrelevant under force-push. See doc/architecture/shell-helpers.md.
cdd-state-push-ref() {
  local handoff_md="$1" state_json="$2" branch="$3"
  # Opt-in (ADR 0022): push only when the human turned the sync on with
  # `git config cdd.syncTaskRef true` (per clone or --global). Unset or false is the
  # silent default; any other failure to read it as a boolean warns and does not push.
  local sync rc=0
  sync="$(git config --bool cdd.syncTaskRef 2>/dev/null)" || rc=$?
  if (( rc > 1 )); then
    echo "cdd-state: could not read cdd.syncTaskRef as a boolean; not syncing the task ref (advisory)." >&2
    return 0
  fi
  [[ "$sync" == true ]] || return 0
  # The plan file (§2.15) is derived, not passed: it is the <branch>.plan.md sibling
  # of the handoff, so both callers stay two-argument. It is written after seed — by
  # /cdd-plan on approval — so the `set plan_written` push is what first carries it.
  local plan_md="${handoff_md%.md}.plan.md"
  local entries="" blob
  # Emitted in name order (handoff.md < plan.md < state.json) for readability only:
  # `git mktree` normalises entry order itself, so pre-sorting is not required.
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
    # The ref leaves the machine, so it carries no local paths: sessions[].dir is
    # dropped from the pushed copy only (ADR 0022); the local record keeps it.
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
  # `stages` is a pure read of the lifecycle enum — no record, no jq. It is answered
  # BEFORE the jq check below so that a capability probe (/cdd-retrofit's helper probe,
  # §2.8) reads the real answer on a host without jq instead of an empty one.
  # `install` runs its own full required-tools check, and help needs no tool, so both are
  # dispatched before the jq check too.
  case "${1:-}" in
    stages) cdd-state-stages; return 0 ;;
    install) shift; cdd-state-install "$@"; return ;;
    ""|-h|--help|help)
      echo "usage: cdd-state {seed <branch> [--base <branch>] | lane <branch> <small|standard> | issue-refs <branch> <ref>... | partial-refs [<ref>...] | set <stage> [--pr N] | set-field <x-key> <json-value> [--branch <branch>] | get <field> | list --json | stages | install}" >&2
      [[ -n "${1:-}" ]] || return 2; return 0 ;;
  esac

  # jq is a required tool (process doc §2.18): every other verb reads or writes the
  # record through it, so a missing jq stops here rather than degrading. The record stays
  # advisory in content: an absent record is still a quiet skip, below.
  cdd-require cdd-state jq || return 4

  local cmd="$1"; shift 2>/dev/null
  case "$cmd" in
    seed)
      local branch="$1"; shift 2>/dev/null
      # The branch is positional with no flags before it, so an option-shaped value is
      # always a mistake -- and an expensive one here: `cdd-state seed --help` used to
      # write "--help.state.json" and force-push refs/cdd/--help to the real origin,
      # which is exactly how one turned up on the shared repo.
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
      # Refresh the per-repo marker on every seed (advisory; never fails the seed).
      cdd-state-write-repo-marker
      # Record the handoff session (this /cdd-next-step session, on the main
      # worktree) so it is resumable too — guarded exactly like `set`'s append:
      # only when CLAUDE_CODE_SESSION_ID is set (older Claude Code → empty list,
      # don't guess). `dir` is the worktree root, the `cd` target for --resume.
      local sid="${CLAUDE_CODE_SESSION_ID:-}" toplevel sessions='[]'
      toplevel="$(git rev-parse --show-toplevel 2>/dev/null)"
      if [[ -n "$sid" ]]; then
        sessions="$(jq -n --arg id "$sid" --arg dir "$toplevel" \
          '[{id: $id, stage: "scoped", dir: $dir}]')" || return 1
      fi
      local content
      # base_branch is the task's base — the branch it was cut from and merges
      # back into (§2.13). Empty --base → null ("no base recorded"), so consumers
      # fall back to the runtime default branch. Set once here; never mutated.
      content="$(jq -n \
        --argjson v "$CDD_STATE_SCHEMA_VERSION" \
        --arg branch "$branch" \
        --arg base "$base" \
        --argjson sessions "$sessions" \
        '{schema_version: $v, branch: $branch, stage: "scoped", pr: null, base_branch: ($base | if . == "" then null else . end), sessions: $sessions}')" || return 1
      if cdd-state-write "${dir}/${branch}.state.json" "$content"; then
        echo "Seeded state: ${dir}/${branch}.state.json"
        # Land the handoff .md (immutable after seed) and the fresh state on the ref.
        cdd-state-push-ref "${dir}/${branch}.md" "${dir}/${branch}.state.json" "$branch"
      fi
      ;;
    lane)
      local branch="$1"; shift 2>/dev/null
      # Positional branch, same trap as `seed`: an option-shaped value here would
      # name a record after a flag.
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
      # The branch is passed in rather than derived: /cdd-next-step runs on the
      # default branch while the record belongs to the task branch.
      local main_wt repo_name file
      main_wt="$(cdd-state-main-worktree)" || return 1
      repo_name="$(basename "$main_wt")"
      file="$HOME/.cdd/handoffs/${repo_name}/${branch}.state.json"
      # Writers never fabricate a record; only `seed` (i.e. /cdd-next-step) creates one.
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # Additive and optional, like base_branch: set once at scoping, never mutated,
      # and `standard` is written as null so absent and standard are the same state.
      # No session entry is appended — this is the same session that just seeded.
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
      # `${1:-}` rather than `$1`, as `set-field` does: a caller running under `set -u`
      # (the assertions do) would die on an unbound argument before the usage line.
      local branch="${1:-}"; shift 2>/dev/null
      # Positional branch, same trap as `seed` and `lane`.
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
      # The branch is passed in rather than derived, as for `lane`: /cdd-next-step runs
      # on the default branch while the record belongs to the task branch.
      local main_wt repo_name file
      main_wt="$(cdd-state-main-worktree)" || return 1
      repo_name="$(basename "$main_wt")"
      file="$HOME/.cdd/handoffs/${repo_name}/${branch}.state.json"
      # Writers never fabricate a record; only `seed` (i.e. /cdd-next-step) creates one.
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # Unlike base_branch and lane, this field is AMENDABLE: the call replaces the
      # whole list, so a task that grows a second issue is recorded by re-running the
      # verb with the full set. One verb shape, no separate "add". No session entry is
      # appended and no per-repo marker written — an annotation, like `lane`.
      local content
      # shellcheck disable=SC2016  # $ARGS.positional is jq's own, not a shell expansion
      # The record comes in on stdin: under --args every remaining argument is a
      # positional string, so naming the file would make it a ref rather than input.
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
      # The cwd-derived record, as `set` and `set-field` without --branch: /cdd-pre-pr,
      # the only writer, runs in the feature worktree.
      local file branch
      file="$(cdd-state-file)" || return 1
      branch="$(basename "${file%.state.json}")"
      # Writers never fabricate a record; only `seed` (i.e. /cdd-next-step) creates one.
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # Each ref must already be in issue_refs: a typo would otherwise leave the real
      # issue unmarked, and it would close after the merge. Checked before any write.
      local stray
      # shellcheck disable=SC2016  # $ARGS.positional is jq's own, not a shell expansion
      stray="$(jq -r --args '($ARGS.positional - (.issue_refs // [])) | join(" ")' -- "$@" <"$file")" \
        || { echo "cdd-state: failed to read $file" >&2; return 1; }
      if [[ -n "$stray" ]]; then
        echo "cdd-state partial-refs: not in the record's issue_refs: $stray" >&2
        return 2
      fi
      # Like issue_refs, AMENDABLE: each call replaces the whole list, and a call with
      # no refs writes [] (clearing an earlier mark). One field assignment, so every
      # other key rides through; no session entry and no per-repo marker — an annotation.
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
      # `${1:-}` rather than `$1`: a caller running under `set -u` (the assertions do)
      # would die on an unbound argument before reaching the usage line below.
      local key="${1:-}"; shift 2>/dev/null
      # The key is positional, so it carries the same trap `seed` and `lane` guard:
      # an option-shaped value here would write a field literally named `--help`.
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
      # The `x-` prefix is enforced, not merely conventional: without it this verb is a
      # backdoor around `set`'s stage-enum validation (`set-field stage merged`). CDD's
      # own future fields get their own subcommand, the way `lane` did, so nothing is
      # lost. Relaxing this later is additive; tightening it later would break extensions.
      case "$key" in
        x-*) ;;
        *) echo "cdd-state set-field: '$key' is outside the extension namespace; keys must start with 'x-'." >&2
           return 2 ;;
      esac
      # Validate BEFORE touching the file, so a malformed value cannot leave a partial
      # record. `jq empty` and not `jq -e .`: -e reports null and false as failures, and
      # both are legitimate values here.
      if ! jq empty <<<"$value" 2>/dev/null; then
        echo "cdd-state set-field: value is not valid JSON: $value" >&2
        return 2
      fi
      # Default to the cwd-derived record (as `set` does); --branch names another one,
      # for a caller standing on the default branch (as /cdd-next-step does). The branch
      # is a flag rather than positional because the derived case is the common one.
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
      # Writers never fabricate a record; only `seed` (i.e. /cdd-next-step) creates one.
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # One field assignment over the existing record, so every other key — CDD's own
      # and any other extension's — rides through untouched. No session entry is
      # appended and no per-repo marker is written: this is a task-scoped annotation,
      # like `lane`, not a lifecycle transition.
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
      # Refresh the per-repo marker first, deliberately BEFORE the absent-record
      # return below: the marker is per-repo, not per-task, so a repo whose records
      # have all been reaped still gets (and keeps) one. "Writers never fabricate a
      # record" is about the task record, which the branch below still respects.
      cdd-state-write-repo-marker
      local file
      file="$(cdd-state-file)" || return 1
      # Writers never fabricate a record; only `seed` (i.e. /cdd-next-step) creates one.
      if [[ ! -f "$file" ]]; then
        echo "cdd-state: no record at $file; skipping (advisory)." >&2
        return 0
      fi
      # The PR floor: once the record has a PR, the stage never drops below pr_open.
      # `below` says whether the requested stage sits under pr_open; the filter applies
      # --pr FIRST so a PR given in this same call counts, then writes the stage only
      # when no floor applies. A held write still appends the session entry with the
      # requested stage (what actually ran) and still syncs. Hold, not raise: the record
      # never claims a stage nothing wrote. Hold, not reject: this writer is advisory.
      local below=false
      if (( $(cdd-state-stage-index "$stage") < $(cdd-state-stage-index pr_open) )); then
        below=true
      fi
      # $stage/$pr/$sid/$below below are jq variables (passed via --arg/--argjson), not
      # shell expansions, so the single-quoted filter is intentional.
      # shellcheck disable=SC2016
      local filter='(if $pr != "" then .pr = ($pr | tonumber) else . end)'
      # shellcheck disable=SC2016
      filter="$filter"' | (if .pr != null and $below then . else .stage = $stage end)'
      # Append this session unless CLAUDE_CODE_SESSION_ID is empty or already the
      # last entry's id (dedups repeated writes within one session). `dir` is the
      # worktree root this session ran in — the `cd` target for `claude --resume`.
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
      # "Held" follows from the condition, not from comparing old and new stage: a
      # record already below pr_open with a PR, asked for that same stage, is held too.
      local held_pr=""
      [[ "$below" == true ]] && held_pr="$(jq -r '.pr // empty' <<<"$content")"
      if cdd-state-write "$file" "$content"; then
        if [[ -n "$held_pr" ]]; then
          echo "State: $(basename "$file") stays $(jq -r '.stage' <<<"$content") (PR #$held_pr open; $stage not recorded as stage)"
        else
          echo "State: $(basename "$file") -> $stage${pr:+ (pr #$pr)}"
        fi
        # Refresh the state .json on the ref (bundling the handoff .md if present).
        # $file is <dir>/<branch>.state.json → strip the suffix for branch/handoff.
        local base="${file%.state.json}"
        cdd-state-push-ref "${base}.md" "$file" "$(basename "$base")"
      fi
      ;;
    get)
      # Read accessor for the cwd-derived record: print .<field>, empty on an
      # absent record or an absent/null field. An array field prints one element
      # per line, so a consumer can loop over it without a second tool; a scalar
      # prints as before. Advisory and read-only; a machine without jq already
      # stopped at the required-tools check at the top.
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
      # Read-only: every record on the machine, any repo, any cwd. A record that does not
      # parse to one value, or whose schema_version this helper does not read, is listed
      # with an error rather than dropped. Slurping (-s) is what turns an empty file or
      # two concatenated values into one `unparseable` entry.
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

# Install this helper to its stable home and wire it into the user's shells.
# Run directly (`tools/cdd-state.sh install`), never sourced -- normally run by
# `cdd-worktree.sh install`. Idempotent.
cdd-state-install() {
  if [[ $# -gt 0 && "$1" != "install" ]]; then
    echo "usage: cdd-state.sh [install]" >&2
    return 2
  fi
  # The one moment a human is watching: refuse, before writing anything, on a machine
  # missing a required tool (process doc §2.18).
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
  # Match the ACTIVE source line (anchored to line start, so a commented-out
  # copy can't match) rather than the bare marker, so `install` can self-repair
  # a block disabled by commenting.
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
      # Present but inactive (commented/mangled): strip it, then re-append below.
      # index() matches the marker substring even when the line is commented.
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

  # Also expose `cdd-state` as an executable on PATH. The rc `source` line above
  # only reaches INTERACTIVE shells (a stock ~/.bashrc returns early for
  # non-interactive shells via its `case $- in *i*` guard). Slash commands run
  # `cdd-state set …` from Claude Code's Bash tool, which is non-interactive — so
  # without a PATH entry the function is undefined there and every state update
  # silently no-ops. This thin shim sources the helper and dispatches, so the
  # command resolves in any shell; interactive shells still prefer the sourced
  # function (functions shadow PATH), so behaviour is identical.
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

# Dual-mode: when executed directly, run the installer; when sourced, only the
# functions above are defined.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  cdd-state-install "$@"
fi
