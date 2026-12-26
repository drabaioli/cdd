#!/usr/bin/env bash
# CDD tracker capability adapter — GitHub backend (the reference implementation).
#
# Contract: doc/architecture/capability-adapters.md. Workflow rules: process doc §2.16.
#
# Usage:
#   tools/adapters/tracker/github.sh describe
#   tools/adapters/tracker/github.sh issue-read <ref>
#   tools/adapters/tracker/github.sh issue-list
#   tools/adapters/tracker/github.sh issue-create --title <title> --body <body>
#   tools/adapters/tracker/github.sh issue-transition <ref> <open|closed>
#   tools/adapters/tracker/github.sh issue-comment <ref> --body <body>
#   tools/adapters/tracker/github.sh issue-close-token <ref>
#
# A project binds to it with the committed `.cdd/tracker` shim that
# `bootstrap-cdd-project.sh --tracker github` writes (ADR 0011). It never installs itself
# as a resolution-ladder rung: the machine rung binds every repository on the machine,
# GitHub or not.
#
# Exit codes (contract-wide): 0 ok, 1 operation failed, 2 usage error,
# 3 verb unsupported by this backend, 4 not configured / auth missing.

set -euo pipefail

CONTRACT_VERSION=1
BACKEND="github"
REF_PATTERN='^#?[0-9]+$'
# The contract excludes `describe` from this list.
DECLARED_VERBS='["issue-read","issue-list","issue-create","issue-transition","issue-comment","issue-close-token"]'

err() { printf '%s\n' "$*" >&2; }

# Escape a value from outside this file for a JSON string: backslash and quote escaped,
# control characters stripped.
json_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/[[:cntrl:]]//g'
}

# Normalize `42` or `#42` to the bare number, in $REF. A global, not printed output: called
# as `$(normalize_ref ...)` its `exit 2` would kill only the subshell, and the caller would
# go on with an empty ref. Usage errors must exit 2 before any backend contact (contract).
REF=""
normalize_ref() {
  local ref="${1-}"
  if [[ -z "$ref" ]]; then
    err "usage: $(basename "$0") $VERB <ref>   (a GitHub issue number, e.g. 42 or #42)"
    exit 2
  fi
  if [[ ! "$ref" =~ $REF_PATTERN ]]; then
    err "not a GitHub issue reference: '$ref' (expected $REF_PATTERN)"
    exit 2
  fi
  REF="${ref#\#}"
}

# Exit 4 per the contract. Call it only after argument checks, and never from `describe`.
require_gh() {
  if ! command -v gh >/dev/null 2>&1; then  # posture: per-adapter
    err "the GitHub CLI (\`gh\`) is not installed or not on PATH; install it from https://cli.github.com and re-run"
    exit 4
  fi
  if ! gh auth status >/dev/null 2>&1; then
    err "the GitHub CLI is not authenticated; run \`gh auth login\` and re-run"
    exit 4
  fi
}

# --- describe ----------------------------------------------------------------
# Hermetic by contract: no network, no auth, always exit 0.
verb_describe() {
  local url target='' escaped
  # With no origin, create_target is omitted, never null.
  if url="$(git remote get-url origin 2>/dev/null)" && [[ -n "$url" ]]; then
    # git@host:owner/repo.git | https://host/owner/repo.git | ssh://git@host/owner/repo
    target="${url%.git}"
    target="${target%/}"
    target="$(printf '%s' "$target" | sed -E 's#^.*[:/]([^:/]+/[^:/]+)$#\1#')"
    [[ "$target" == */* ]] || target=''
  fi

  printf '{"capability":"tracker","contract":%s,"backend":"%s","ref_pattern":"%s","verbs":%s' \
    "$CONTRACT_VERSION" "$BACKEND" "$(json_escape "$REF_PATTERN")" "$DECLARED_VERBS"
  if [[ -n "$target" ]]; then
    escaped="$(json_escape "$target")"
    printf ',"create_target":"%s"' "$escaped"
  fi
  printf '}\n'
}

# --- issue-read ---------------------------------------------------------------
# `id` is the GraphQL node id. The contract's optional `raw` is skipped: every caller is an
# LLM session, and a second copy of the payload is context nobody reads.
verb_issue_read() {
  local ref="$1" out
  require_gh
  if ! out="$(gh issue view "$ref" \
                --json number,title,body,url,comments,state,labels,assignees,id \
                --jq '{
                        ref: (.number|tostring),
                        id: .id,
                        backend: "github",
                        title: .title,
                        body: .body,
                        state: (.state|ascii_downcase),
                        state_raw: .state,
                        url: .url,
                        labels: [.labels[].name],
                        comments: [.comments[] | {author: (.author.login // ""), created_at: .createdAt, body: .body}]
                      }
                      + (if (.assignees|length) > 0 then {assignee: .assignees[0].login} else {} end)' \
                2>/dev/null)"; then
    err "could not read GitHub issue #$ref (no such issue, no access, or the request failed)"
    exit 1
  fi
  printf '%s\n' "$out"
}

# --- issue-list ---------------------------------------------------------------
# Open items only. Empty is `[]`, not an error.
verb_issue_list() {
  local out
  require_gh
  if ! out="$(gh issue list --state open --limit 100 \
                --json number,title,state,url,labels \
                --jq '[.[] | {
                        ref: (.number|tostring),
                        title: .title,
                        state: (.state|ascii_downcase),
                        url: .url,
                        labels: [.labels[].name]
                      }]' \
                2>/dev/null)"; then
    err "could not list GitHub issues (no access, or the request failed)"
    exit 1
  fi
  printf '%s\n' "$out"
}

# --- issue-create -------------------------------------------------------------
# `gh issue create` prints the issue URL, not JSON, so `ref` is its last path segment. It
# reports no node id, so `id` is omitted here.
verb_issue_create() {
  local title='' body='' url out
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --title) title="${2-}"; shift 2 || { err "--title needs a value"; exit 2; } ;;
      --body)  body="${2-}";  shift 2 || { err "--body needs a value";  exit 2; } ;;
      *) err "unknown option for issue-create: $1"; exit 2 ;;
    esac
  done
  if [[ -z "$title" || -z "$body" ]]; then
    err "usage: $(basename "$0") issue-create --title <title> --body <body>"
    exit 2
  fi

  require_gh
  if ! out="$(gh issue create --title "$title" --body "$body" 2>/dev/null)"; then
    err "could not create the GitHub issue (no access, or the request failed)"
    exit 1
  fi
  # `|| true`: under `set -e` + `pipefail` a grep with no match would abort here, before
  # the message below.
  url="$(printf '%s' "$out" | grep -oE 'https://[^[:space:]]+/issues/[0-9]+' | tail -1 || true)"
  if [[ -z "$url" ]]; then
    err "the GitHub CLI created something but printed no issue URL; check the repository manually"
    exit 1
  fi
  printf '{"ref":"%s","url":"%s","backend":"%s"}\n' "${url##*/}" "$(json_escape "$url")" "$BACKEND"
}

# --- issue-transition ---------------------------------------------------------
# The current state is read first: already there is a no-op, exit 0 with `changed: false`,
# so a caller can tell "closed now" from "was already closed" (usually by the PR's
# `Closes #NN`).
verb_issue_transition() {
  local ref="$1" want="$2" current target_raw action
  if [[ "$want" == closed ]]; then target_raw=CLOSED action=close; else target_raw=OPEN action=reopen; fi
  require_gh
  if ! current="$(gh issue view "$ref" --json state --jq .state 2>/dev/null)"; then
    err "could not read GitHub issue #$ref (no such issue, no access, or the request failed)"
    exit 1
  fi
  if [[ "$current" == "$target_raw" ]]; then
    err "#$ref is already $want; nothing to do"
    printf '{"ref":"%s","state":"%s","state_raw":"%s","changed":false}\n' "$ref" "$want" "$target_raw"
    return 0
  fi
  if ! gh issue "$action" "$ref" >/dev/null 2>&1; then
    err "could not $action GitHub issue #$ref (no access, or the request failed)"
    exit 1
  fi
  printf '{"ref":"%s","state":"%s","state_raw":"%s","changed":true}\n' "$ref" "$want" "$target_raw"
}

# --- issue-comment ------------------------------------------------------------
# `gh issue comment` prints the comment's URL, not JSON. The comment is posted even if no
# URL is found, so `url` is then just omitted.
verb_issue_comment() {
  local ref="$1" body="$2" out url
  require_gh
  if ! out="$(gh issue comment "$ref" --body "$body" 2>/dev/null)"; then
    err "could not comment on GitHub issue #$ref (no such issue, no access, or the request failed)"
    exit 1
  fi
  # `|| true`: as in issue-create.
  url="$(printf '%s' "$out" | grep -oE 'https://[^[:space:]]+' | tail -1 || true)"
  if [[ -n "$url" ]]; then
    printf '{"ref":"%s","url":"%s"}\n' "$ref" "$(json_escape "$url")"
  else
    printf '{"ref":"%s"}\n' "$ref"
  fi
}

# --- issue-close-token --------------------------------------------------------
# Purely local: contacts nothing, needs no credentials.
verb_issue_close_token() {
  printf '{"ref":"%s","token":"Closes #%s"}\n' "$1" "$1"
}

# --- dispatch -----------------------------------------------------------------
# Before any backend work: an unknown verb must be 3 and a bad argument 2 even with no `gh`
# and no credentials. The conformance gate depends on this order.
VERB="${1-}"
[[ $# -gt 0 ]] && shift

case "$VERB" in
  describe)
    [[ $# -eq 0 ]] || { err "describe takes no arguments"; exit 2; }
    verb_describe
    ;;
  issue-read)
    normalize_ref "${1-}"
    [[ $# -le 1 ]] || { err "issue-read takes exactly one reference"; exit 2; }
    verb_issue_read "$REF"
    ;;
  issue-list)
    [[ $# -eq 0 ]] || { err "issue-list takes no arguments"; exit 2; }
    verb_issue_list
    ;;
  issue-create)
    verb_issue_create "$@"
    ;;
  issue-close-token)
    normalize_ref "${1-}"
    [[ $# -le 1 ]] || { err "issue-close-token takes exactly one reference"; exit 2; }
    verb_issue_close_token "$REF"
    ;;
  issue-transition)
    normalize_ref "${1-}"
    case "${2-}" in
      open|closed) ;;
      '') err "usage: $(basename "$0") issue-transition <ref> <open|closed>"; exit 2 ;;
      *)  err "not a normalized state: '${2}' (expected open or closed)"; exit 2 ;;
    esac
    [[ $# -le 2 ]] || { err "issue-transition takes a reference and a state"; exit 2; }
    verb_issue_transition "$REF" "$2"
    ;;
  issue-comment)
    normalize_ref "${1-}"
    shift
    body=''
    while [[ $# -gt 0 ]]; do
      case "$1" in
        --body) body="${2-}"; shift 2 || { err "--body needs a value"; exit 2; } ;;
        *) err "unknown argument for issue-comment: $1"; exit 2 ;;
      esac
    done
    if [[ -z "$body" ]]; then
      err "usage: $(basename "$0") issue-comment <ref> --body <body>"
      exit 2
    fi
    verb_issue_comment "$REF" "$body"
    ;;
  ''|-h|--help|help)
    err "usage: $(basename "$0") <describe|issue-read|issue-list|issue-create|issue-transition|issue-comment|issue-close-token> [args...]"
    exit 2
    ;;
  *)
    err "unknown verb: $VERB"
    exit 3
    ;;
esac
