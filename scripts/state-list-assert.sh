#!/usr/bin/env bash
# Contract for `cdd-state list --json`, the read-only listing of every task record on
# the machine:
#   - with no records it prints {"schema_version":1,"tasks":[]} and exits 0
#   - each record appears as {repo, branch, record}, the record verbatim (x- and unknown
#     keys included); repo.json, handoffs, plans and write temp files are not listed
#   - a record that is invalid JSON, empty, or more than one value is listed as
#     {repo, branch, error: "unparseable"}; one that is not an object with the helper's
#     schema_version as {repo, branch, error: "unsupported_schema_version"}; neither stops
#     the others being listed
#   - it writes no file and pushes no ref (task-ref sync on), and needs no git repo
#   - anything but exactly `--json` is a usage error, exit 2
#
# Usage: scripts/state-list-assert.sh
# Takes no arguments; it provisions and tears down its own temp tree. Requires jq (cdd-state
# stops without it); a missing jq is a failure, never a skip.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER_STATE="$REPO_ROOT/tools/cdd-state.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

[[ -f "$HELPER_STATE" ]] || fail "helper not found: $HELPER_STATE"
command -v jq >/dev/null 2>&1 || fail "jq is required and not installed"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Isolate from the caller's git identity / signing config; turn task-ref sync on so a
# stray push would show up on origin.
export GIT_CONFIG_SYSTEM=/dev/null
export GIT_CONFIG_GLOBAL="$WORK/gitconfig"
cat > "$GIT_CONFIG_GLOBAL" <<'GITCONFIG'
[user]
	name = CDD Smoke
	email = smoke@example.com
[init]
	defaultBranch = main
[commit]
	gpgsign = false
[cdd]
	syncTaskRef = true
GITCONFIG

HOME_DIR="$WORK/home"
mkdir -p "$HOME_DIR"

# Run `cdd-state <args>` from <dir> with the throwaway HOME; stdout only.
run_in() {
  local dir="$1"; shift
  (
    cd "$dir"
    export HOME="$HOME_DIR"
    # shellcheck source=/dev/null
    source "$HELPER_STATE"
    cdd-state "$@"
  )
}

# 1. No records at all.
out="$(run_in "$WORK" list --json)" || fail "list --json with no records failed"
[[ "$(jq -c . <<<"$out")" == '{"schema_version":1,"tasks":[]}' ]] \
  || fail "no records must print an empty task list; got: $out"
pass "no records: an empty task list"

# 2. Fixture: two valid records beside the non-record files, and five bad ones.
R1="$HOME_DIR/.cdd/handoffs/r1"
R2="$HOME_DIR/.cdd/handoffs/r2"
mkdir -p "$R1" "$R2"
cat > "$R1/feat_a.state.json" <<'JSON'
{"schema_version":1,"branch":"feat_a","stage":"scoped","x-dash":{"pinned":true}}
JSON
cat > "$R1/feat_b.state.json" <<'JSON'
{"schema_version":1,"branch":"feat_b","stage":"pr_open","pr":7,"future_field":[1,2]}
JSON
echo '{"schema_version":1,"name":"r1","path":"/nowhere"}' > "$R1/repo.json"
echo "# handoff" > "$R1/feat_a.md"
echo "# plan" > "$R1/feat_a.plan.md"
echo '{"schema_version":1}' > "$R1/foo.state.json.AbC123"
echo '{not json' > "$R2/bad.state.json"
: > "$R2/empty.state.json"
echo '{} {}' > "$R2/two.state.json"
echo '{"schema_version":2,"branch":"v2"}' > "$R2/v2.state.json"
echo '[]' > "$R2/arr.state.json"

# A clone with an origin, so a push (if any) would land somewhere visible.
git init --bare -q "$WORK/origin.git"
git clone -q "$WORK/origin.git" "$WORK/clone" 2>/dev/null  # empty-repo warning is expected
git -C "$WORK/clone" commit -q --allow-empty -m seed
git -C "$WORK/clone" push -q origin main

snapshot() { find "$HOME_DIR" -type f -exec cksum {} + | sort; }
before="$(snapshot)"
out="$(run_in "$WORK/clone" list --json)" || fail "list --json failed with records present"
[[ "$(snapshot)" == "$before" ]] || fail "list --json must write no file"
[[ -z "$(git -C "$WORK/clone" ls-remote origin 'refs/cdd/*')" ]] || fail "list --json must push no ref"
pass "read-only: no file written, no ref pushed"

jq -e . >/dev/null <<<"$out" || fail "output is not valid JSON: $out"
[[ "$(jq '.schema_version' <<<"$out")" == 1 ]] || fail "top-level schema_version must be 1; got: $out"
[[ "$(jq '.tasks | length' <<<"$out")" == 7 ]] \
  || fail "exactly the seven .state.json files must be listed; got: $out"
pass "seven tasks listed, under schema_version 1"

# entry <repo> <branch> — the task's entry from $out.
entry() { jq -c --arg r "$1" --arg b "$2" '.tasks[] | select(.repo == $r and .branch == $b)' <<<"$out"; }

for b in feat_a feat_b; do
  e="$(entry r1 "$b")"
  [[ -n "$e" ]] || fail "r1/$b missing from the list: $out"
  [[ "$(jq -S '.record' <<<"$e")" == "$(jq -S . "$R1/$b.state.json")" ]] \
    || fail "r1/$b's record must be the file verbatim; got: $e"
done
pass "valid records listed verbatim, x- and unknown keys included"

for b in bad empty two; do
  e="$(entry r2 "$b")"
  jq -e '.error == "unparseable" and (has("record") | not)' >/dev/null <<<"$e" \
    || fail "r2/$b must be listed as unparseable; got: '$e'"
done
for b in v2 arr; do
  e="$(entry r2 "$b")"
  jq -e '.error == "unsupported_schema_version" and (has("record") | not)' >/dev/null <<<"$e" \
    || fail "r2/$b must be listed as unsupported_schema_version; got: '$e'"
done
pass "bad records are marked, not dropped"

# 3. No git repo needed: same output from a plain directory.
[[ "$(run_in "$WORK" list --json)" == "$out" ]] || fail "list --json must work outside a git repo"
pass "works outside a git repo"

# 4. Usage errors.
for args in "list" "list --json extra" "list --text"; do
  rc=0
  # shellcheck disable=SC2086  # word-splitting the argument list is the point
  err="$(run_in "$WORK" $args 2>&1 >/dev/null)" || rc=$?
  { [[ $rc -eq 2 ]] && [[ "$err" == "usage: cdd-state list --json" ]]; } \
    || fail "cdd-state $args must exit 2 with the list usage (exit $rc); got: $err"
done
pass "anything but exactly --json is a usage error"
