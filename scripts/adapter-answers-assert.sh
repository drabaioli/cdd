#!/usr/bin/env bash
# Answer-shape check for the SHIPPED code-host adapters' `pr-merged`, `pr-for-branch` and
# `pr-edit`, offline.
#
# The conformance checker (adapter-conformance-check.sh) is backend-neutral: it probes
# any adapter's describe, verb set and exit codes, and never feeds one a backend answer,
# so it can run against a project's own adapter. Whether a shipped adapter turns its
# backend's answer into the contract's fields is backend-specific, so it lives here, run
# by the same adapter-conformance gate. Each adapter runs over a stub backend tool
# (`gh`, `curl`) that returns a canned response. `pr-merged` must answer:
#   - merged     -> merged:true, ref, url, and head_sha (the PR's head commit), which
#                   cdd-worktree-done compares to the local branch tip before -D
#   - not merged -> merged:false and none of those fields (omit-don't-null)
# `pr-for-branch` must carry the PR's description as `body`, "" when the backend has none;
# `pr-edit` must send exactly the text given, to the right method and path, and answer ref
# and url. The stub `gh` keeps only the fields named in `--json`, as gh does, so a field the
# adapter reads without asking for comes back missing.
#
# Usage: scripts/adapter-answers-assert.sh   (provisions and tears down its own temp tree)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GITHUB="$REPO_ROOT/tools/adapters/code-host/github.sh"
GITLAB="$REPO_ROOT/tools/adapters/code-host/gitlab.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

# jq is required: the answers are read with it (and the GitLab adapter needs it). A
# missing tool is a failure, never a skip (scripts/ci.sh).
command -v jq >/dev/null 2>&1 || fail "jq is required and not installed"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/stub" "$WORK/home"
SHA="5276df1e590550e01599307f95a10331f0418d15"

# Stub gh: authenticated; `pr list` projects the canned list down to the --json fields,
# then applies the --jq filter, as gh does; `api` records its method, path and raw body
# field in $SENT and filters the canned object.
cat > "$WORK/stub/gh" <<'STUB'
#!/usr/bin/env bash
[[ "${1-}" == auth ]] && exit 0
if [[ "${1-}" == api ]]; then
  shift
  method=GET path="" body="" filter="."
  while (( $# )); do
    case "$1" in
      -X)   method="$2"; shift ;;
      -f)   [[ "$2" == body=* ]] || exit 1; body="${2#body=}"; shift ;;
      --jq) filter="$2"; shift ;;
      -*)   exit 1 ;;
      *)    path="$1" ;;
    esac
    shift
  done
  jq -n --arg m "$method" --arg p "$path" --arg b "$body" '{method: $m, path: $p, body: $b}' > "$SENT"
  jq -r "$filter" "$CANNED"
  exit
fi
[[ "${1-}" == pr && "${2-}" == list ]] || exit 1
fields="" filter="."
while (( $# )); do
  case "$1" in
    --json) fields="$2"; shift ;;
    --jq)   filter="$2"; shift ;;
  esac
  shift
done
jq --arg f "$fields" '[.[] | with_entries(select(.key as $k | $f | split(",") | index($k)))]' "$CANNED" \
  | jq -r "$filter"
STUB

# Stub curl: swallows the --config on stdin (the token), writes the canned body to the
# -o file, prints the status code for -w. A request with a JSON file is recorded in $SENT.
cat > "$WORK/stub/curl" <<'STUB'
#!/usr/bin/env bash
cat >/dev/null
out="" method="" url="" data=""
while (( $# )); do
  case "$1" in
    -o)            out="$2"; shift ;;
    -X)            method="$2"; shift ;;
    --data-binary) data="${2#@}"; shift ;;
    http*)         url="$1" ;;
  esac
  shift
done
[[ -z "$data" ]] || jq --arg m "$method" --arg p "$url" '{method: $m, path: $p, body: .description}' "$data" > "$SENT"
cp "$CANNED" "$out"
printf 200
STUB
chmod 755 "$WORK/stub/gh" "$WORK/stub/curl"

# answer <adapter> <canned json> <verb> [args...] — runs the verb in an empty environment
# (as the conformance checker does) over the stubs; the answer lands in $WORK/out.
answer() {
  local adapter="$1" canned="$2"; shift 2
  printf '%s\n' "$canned" > "$WORK/canned.json"
  rm -f "$WORK/sent.json"
  env -i PATH="$WORK/stub:$PATH" HOME="$WORK/home" CANNED="$WORK/canned.json" SENT="$WORK/sent.json" \
         GITLAB_PROJECT=g/p GITLAB_TOKEN=x \
         "$adapter" "$@" >"$WORK/out" 2>"$WORK/err" \
    || fail "$(basename "$adapter") $1 exited non-zero: $(head -1 "$WORK/err")"
  jq -e . "$WORK/out" >/dev/null 2>&1 || fail "$(basename "$adapter") $1 printed no JSON: $(cat "$WORK/out")"
}

expect_merged() {  # expect_merged <label> <ref> <url>
  jq -e --arg ref "$2" --arg url "$3" --arg sha "$SHA" \
     '.merged == true and .ref == $ref and .url == $url and .head_sha == $sha' "$WORK/out" >/dev/null \
    || fail "$1: expected merged:true, ref $2, url and head_sha, got $(cat "$WORK/out")"
}

expect_not_merged() {  # expect_not_merged <label>
  jq -e '.merged == false and (has("ref") or has("url") or has("head_sha") | not)' "$WORK/out" >/dev/null \
    || fail "$1: expected merged:false with no ref/url/head_sha, got $(cat "$WORK/out")"
}

expect_bodies() {  # expect_bodies <label> — the first entry's description, then an absent one
  jq -e --arg b "$TEXT" 'map(.body) == [$b, ""]' "$WORK/out" >/dev/null \
    || fail "$1: expected body to be the description, then \"\", got $(cat "$WORK/out")"
}

expect_edit() {  # expect_edit <label> <method> <path> <url>
  jq -e --arg m "$2" --arg p "$3" --arg b "$TEXT" '. == {method: $m, path: $p, body: $b}' "$WORK/sent.json" >/dev/null \
    || fail "$1: expected $2 $3 with the exact text, sent $(cat "$WORK/sent.json")"
  jq -e --arg url "$4" '. == {ref: "42", url: $url}' "$WORK/out" >/dev/null \
    || fail "$1: expected ref 42 and url $4, got $(cat "$WORK/out")"
}

expect_edit_usage() {  # expect_edit_usage <adapter> [args...] — no body: exit 2
  local adapter="$1" rc=0; shift
  "$adapter" pr-edit 42 "$@" >/dev/null 2>&1 || rc=$?
  [[ $rc -eq 2 ]] || fail "$(basename "$adapter") pr-edit 42 $*: expected exit 2, got $rc"
}

# A description with what a careless adapter would mangle.
# shellcheck disable=SC2016  # literal text, never expanded
TEXT='@first "double" and '"'single'"' quotes
\n is not a newline, `code` and $HOME stay

Closes #7'
TEXT_JSON="$(jq -n --arg t "$TEXT" '$t')"

# --- GitHub ----------------------------------------------------------------------
GH_URL="https://github.com/o/r/pull/42"
answer "$GITHUB" '[{"number":42,"state":"MERGED","url":"'"$GH_URL"'","headRefOid":"'"$SHA"'"}]' pr-merged feat --base main
expect_merged "github, merged" 42 "$GH_URL"
answer "$GITHUB" '[{"number":42,"state":"OPEN","url":"'"$GH_URL"'","headRefOid":"'"$SHA"'"}]' pr-merged feat --base main
expect_not_merged "github, open"
answer "$GITHUB" '[]' pr-merged feat --base main
expect_not_merged "github, no PR"
# A head gh does not report is omitted, and the url after it still parses.
answer "$GITHUB" '[{"number":42,"state":"MERGED","url":"'"$GH_URL"'","headRefOid":null}]' pr-merged feat --base main
jq -e --arg url "$GH_URL" '.merged == true and .url == $url and (has("head_sha") | not)' "$WORK/out" >/dev/null \
  || fail "github, merged with no head: expected the url and no head_sha, got $(cat "$WORK/out")"
pass "the GitHub code-host adapter's pr-merged reports ref, url and head_sha (headRefOid) when merged, none otherwise"

answer "$GITHUB" '[{"number":42,"state":"OPEN","url":"u","headRefName":"feat","baseRefName":"main","body":'"$TEXT_JSON"'},
  {"number":41,"state":"CLOSED","url":"u","headRefName":"feat","baseRefName":"main","body":null}]' pr-for-branch feat
expect_bodies "github pr-for-branch"
answer "$GITHUB" '{"number":42,"html_url":"'"$GH_URL"'"}' pr-edit 42 --body "$TEXT"
expect_edit "github pr-edit" PATCH 'repos/{owner}/{repo}/pulls/42' "$GH_URL"
expect_edit_usage "$GITHUB"
expect_edit_usage "$GITHUB" --body ''
pass "the GitHub code-host adapter's pr-for-branch carries the description, and pr-edit sends it unchanged"

# --- GitLab ----------------------------------------------------------------------
GL_URL="https://gitlab.example/g/p/-/merge_requests/42"
answer "$GITLAB" '[{"iid":42,"state":"merged","web_url":"'"$GL_URL"'","sha":"'"$SHA"'","merge_commit_sha":"ffffffffffffffffffffffffffffffffffffffff"}]' pr-merged feat --base main
expect_merged "gitlab, merged" 42 "$GL_URL"
answer "$GITLAB" '[{"iid":42,"state":"opened","web_url":"'"$GL_URL"'","sha":"'"$SHA"'"}]' pr-merged feat --base main
expect_not_merged "gitlab, opened"
answer "$GITLAB" '[]' pr-merged feat --base main
expect_not_merged "gitlab, no MR"
pass "the GitLab code-host adapter's pr-merged reports ref, url and head_sha (the MR's sha) when merged, none otherwise"

answer "$GITLAB" '[{"iid":42,"state":"opened","web_url":"u","source_branch":"feat","target_branch":"main","description":'"$TEXT_JSON"'},
  {"iid":41,"state":"closed","web_url":"u","source_branch":"feat","target_branch":"main","description":null}]' pr-for-branch feat
expect_bodies "gitlab pr-for-branch"
answer "$GITLAB" '{"iid":42,"web_url":"'"$GL_URL"'"}' pr-edit 42 --body "$TEXT"
expect_edit "gitlab pr-edit" PUT 'https://gitlab.com/api/v4/projects/g%2Fp/merge_requests/42' "$GL_URL"
expect_edit_usage "$GITLAB"
expect_edit_usage "$GITLAB" --body ''
pass "the GitLab code-host adapter's pr-for-branch carries the description, and pr-edit sends it unchanged"

echo "all adapter answer checks passed"
