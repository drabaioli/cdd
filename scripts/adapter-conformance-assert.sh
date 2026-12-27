#!/usr/bin/env bash
# Contract checks for scripts/adapter-conformance-check.sh, the adapter-conformance gate.
#
# The case for mutation-testing a guard (doc/architecture/overview.md) is sharpest here: every
# adapter in the tree is conformant, so the gate passes on every run whether or not it still
# works. This breaks one thing at a time in a throwaway copy of an adapter and requires the
# checker to fail, naming what it caught. Each of the checker's seven checks gets at least one
# mutation, against the GitHub tracker adapter:
#   1. describe is hermetic: describe authenticates; describe emits non-JSON.
#   2. describe is contract-shaped: it lists itself in verbs; it emits a null; its ref_pattern
#      is not a valid ERE; it claims the code-host capability.
#   3. Declared verbs dispatch: a declared verb's dispatch branch exits 3.
#   4. Unsupported verb -> 3: an unknown verb exits 1; a contract verb is implemented but not
#      declared (no shipped adapter exercises that probe, each declares every verb).
#   5. Usage error -> 2: a missing argument exits 1.
#   6. Missing backend -> 4: an absent `gh` exits 1.
#   7. Secret scan: one planted secret per pattern the scan carries.
#
# Against the Jira adapter, whose failure modes are configuration rather than tooling:
#   1. The scrub: describe requires credentials, with fake JIRA_* values exported in THIS
#      script's environment, so only the checker's `env -i` keeps them from the subject.
#   6. Missing config -> 4: unset configuration exits 1.
#
# Against the GitHub code-host adapter:
#   2. describe claims the tracker capability.
#   3. A declared verb's dispatch branch exits 3.
#   5. A missing branch exits 1 instead of 2.
#   6. An absent `gh` exits 1 instead of 4.
#
# Against the two GitLab adapters, env-configured like Jira:
#   6. Unset configuration exits 1 instead of 4 (the tracker's `require_config`, the code
#      host's `require_backend`).
#
# Six controls must PASS: an unmutated copy of each of the five adapters (else every
# "detection" could be a checker that fails on everything), and an adapter omitting the
# optional `create_target`, so the checker cannot start requiring an optional field.
#
# The checker is always told which contract to check, because the sandbox copy's path does not
# name the capability. Every mutation is verified to have changed the file first: a rotted
# anchor would otherwise report a detection it never made. The copies come from the working
# tree, which is never mutated.
#
# Usage: scripts/adapter-conformance-assert.sh   (no arguments; no side effects outside $TMPDIR)

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT" || exit 1

CHECKER="./scripts/adapter-conformance-check.sh"
ADAPTER="tools/adapters/tracker/github.sh"
JIRA_ADAPTER="tools/adapters/tracker/jira.sh"
CODE_HOST_ADAPTER="tools/adapters/code-host/github.sh"
GITLAB_TRACKER_ADAPTER="tools/adapters/tracker/gitlab.sh"
GITLAB_CODE_HOST_ADAPTER="tools/adapters/code-host/gitlab.sh"
CAP="tracker"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

[[ -x "$CHECKER" ]] || fail "checker not found or not executable: $CHECKER"
[[ -x "$ADAPTER" ]] || fail "adapter not found or not executable: $ADAPTER"
[[ -x "$JIRA_ADAPTER" ]] || fail "adapter not found or not executable: $JIRA_ADAPTER"
[[ -x "$CODE_HOST_ADAPTER" ]] || fail "adapter not found or not executable: $CODE_HOST_ADAPTER"
[[ -x "$GITLAB_TRACKER_ADAPTER" ]] || fail "adapter not found or not executable: $GITLAB_TRACKER_ADAPTER"
[[ -x "$GITLAB_CODE_HOST_ADAPTER" ]] || fail "adapter not found or not executable: $GITLAB_CODE_HOST_ADAPTER"

# Without jq every mutation would fail for the wrong reason. A missing tool fails, never skips.
command -v jq >/dev/null 2>&1 || fail "jq is required and not installed"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
MASTER="$WORK/master.sh"
SUBJECT="$WORK/subject.sh"
cp "$ADAPTER" "$MASTER" || fail "could not copy $ADAPTER into the sandbox"

# --- Mutation helpers ---------------------------------------------------------
# Rewrite the master into the subject through an awk program, and fail if nothing changed.
# `sed -i` differs between GNU and BSD.
apply() {  # apply <label> <awk arg>...
  local label="$1"; shift
  awk "$@" "$MASTER" > "$SUBJECT" || fail "$label: awk rewrite failed"
  chmod 755 "$SUBJECT"
  cmp -s "$MASTER" "$SUBJECT" &&
    fail "$label: the mutation changed nothing — its anchor no longer matches $ADAPTER"
  return 0
}

# A `-v` value is escape-processed before it is read as a regex, and gawk strips `\(` to the
# grouping metacharacter while mawk keeps it, so a backslashed anchor works on one host and
# matches nothing on the other. Anchors use bracket expressions instead (`[(]`, `[{]`, `[[]`,
# `[$]`).
assert_anchor() {  # assert_anchor <label> <line regex>
  [[ "$2" != *\\* ]] ||
    fail "$1: anchor '$2' contains a backslash; use a bracket expression instead — \
a -v assignment is escape-processed, and gawk and mawk disagree about the result"
}

mutate_replace_line() {  # mutate_replace_line <label> <line regex> <replacement>
  assert_anchor "$1" "$2"
  # SC2016: $0 is awk's whole-line variable; the shell values arrive through -v.
  # shellcheck disable=SC2016
  apply "$1" -v "repl=$3" -v "pat=$2" '$0 ~ pat && !done { print repl; done = 1; next } { print }'
}

mutate_insert_after() {  # mutate_insert_after <label> <line regex> <inserted line>
  assert_anchor "$1" "$2"
  # SC2016: as above.
  # shellcheck disable=SC2016
  apply "$1" -v "ins=$3" -v "pat=$2" '{ print } $0 ~ pat && !done { print ins; done = 1 }'
}

mutate_prog() {  # mutate_prog <label> <awk program>
  apply "$1" "$2"
}

# --- Running the checker against the mutated copy -----------------------------
run_checker() {
  OUT="$("$CHECKER" "$SUBJECT" "$CAP" 2>&1)"
  STATUS=$?
}

expect_pass() {  # expect_pass <label>
  run_checker
  [[ $STATUS -eq 0 ]] \
    || fail "$1: the conformance check should have passed but exited $STATUS: $OUT"
  pass "$1"
}

expect_fail() {  # expect_fail <label> <needle>
  run_checker
  [[ $STATUS -ne 0 ]] \
    || fail "$1: the conformance check passed on a deliberately broken adapter — the check is not firing"
  grep -qF -- "$2" <<<"$OUT" \
    || fail "$1: the conformance check failed, but not with '$2'. It reported: $OUT"
  pass "$1"
}

# --- Control: an unmutated copy passes ----------------------------------------
cp "$MASTER" "$SUBJECT"; chmod 755 "$SUBJECT"
expect_pass "control: an unmutated copy of the adapter passes"

# --- Check 1: describe is hermetic --------------------------------------------
mutate_insert_after "describe authenticates" '^verb_describe[(][)] [{]' '  require_gh'
expect_fail "describe that authenticates is caught" "describe with backend tooling absent"

mutate_insert_after "describe emits non-JSON" '^verb_describe[(][)] [{]' '  echo "not json"'
expect_fail "describe that emits non-JSON is caught" "did not emit parseable JSON"

# --- Check 2: describe is contract-shaped -------------------------------------
mutate_replace_line "describe lists itself in verbs" '^DECLARED_VERBS=' \
  'DECLARED_VERBS='"'"'["describe","issue-read","issue-list","issue-create","issue-transition","issue-comment","issue-close-token"]'"'"''
expect_fail "describe listing itself in verbs is caught" "not contract-shaped"

mutate_replace_line "describe emits a null" "^  printf '}" \
  '  printf '"'"',"broken":null}\n'"'"''
expect_fail "describe emitting a null is caught" "emits null somewhere"

mutate_replace_line "ref_pattern is not a valid ERE" '^REF_PATTERN=' \
  'REF_PATTERN='"'"'^#?[0-9+$'"'"''
expect_fail "an unparseable ref_pattern is caught" "not a valid ERE"

mutate_prog "a tracker claiming the code-host capability" \
  '{ sub(/"capability":"tracker"/, "\"capability\":\"code-host\""); print }'
expect_fail "a tracker adapter claiming another capability is caught" "describe reports capability"

# --- Check 3: every declared verb dispatches to an implementation -------------
# issue-transition stays declared, but its dispatch branch now exits 3.
# SC2016: $0 is awk's current line.
# shellcheck disable=SC2016
mutate_prog "declared verb exits 3" \
  '{ print; if ($0 ~ /^  issue-transition[)]$/) print "    exit 3" }'
expect_fail "a declared-but-unimplemented verb is caught" "declared verb 'issue-transition' exits 3"

# --- Check 4: an unsupported verb exits 3 -------------------------------------
# Scoped to the line after the unknown-verb message, the only exit 3 the adapter carries.
# SC2016: $0 is awk's current line.
# shellcheck disable=SC2016
mutate_prog "unknown verb exits 1" \
  '{ if (prev ~ /unknown verb/) sub(/exit 3/, "exit 1"); print; prev = $0 }'
expect_fail "an unknown verb exiting 1 instead of 3 is caught" "expected exit 3, got 1"

# Drop issue-transition from the declaration while its implementation stays: the probe must
# find it answering (exit 2, a usage error) where an undeclared verb has to exit 3.
mutate_replace_line "issue-transition implemented but undeclared" '^DECLARED_VERBS=' \
  'DECLARED_VERBS='"'"'["issue-read","issue-list","issue-create","issue-comment","issue-close-token"]'"'"''
expect_fail "an implemented-but-undeclared contract verb is caught" "undeclared contract verb 'issue-transition'"

# --- Check 5: a usage error exits 2 -------------------------------------------
mutate_prog "usage error exits 1" \
  '/^normalize_ref\(\) \{/ { inf = 1 } inf && /^\}/ { inf = 0 } inf { sub(/exit 2/, "exit 1") } { print }'
expect_fail "a usage error exiting 1 instead of 2 is caught" "expected exit 2, got 1"

# --- Check 6: a missing backend exits 4 ---------------------------------------
mutate_prog "missing backend exits 1" \
  '/^require_gh\(\) \{/ { inf = 1 } inf && /^\}/ { inf = 0 } inf { sub(/exit 4/, "exit 1") } { print }'
expect_fail "a missing backend exiting 1 instead of 4 is caught" "expected exit 4, got 1"

# --- Check 7: the secret scan -------------------------------------------------
# One mutation per pattern: they are independent greps, so a single plant leaves the others
# free to rot. Each sits in a comment so the adapter still runs and only the scan fires. The
# values are well-formed but worthless.
while IFS='|' read -r what literal; do
  mutate_insert_after "$what" '^set -euo pipefail' "# $literal"
  expect_fail "$what in the adapter is caught" "secret-shaped string"
done <<'SECRETS'
a GitHub token prefix|ghp_000000000000000000000000000000000000
a GitHub fine-grained PAT prefix|github_pat_00000000000000000000_0000000000
an Atlassian API token prefix|ATATT3000000000000000000000000000000000000000000000000000000000000
a GitLab personal access token prefix|glpat-00000000000000000000
a hardcoded basic-auth header|Authorization: Basic ZmFrZTpmYWtlZmFrZWZha2U=
a PEM private-key header|-----BEGIN RSA PRIVATE KEY-----
a secret-shaped assignment|api_key = "not-a-real-secret-but-shaped-like-one"
SECRETS

# --- Control: an optional field stays optional --------------------------------
# The contract lets an adapter omit `create_target`; a checker that started requiring it
# would be wrong in a way no mutation can reveal.
# SC2016: the regex matches the adapter's literal `$target` text.
# shellcheck disable=SC2016
mutate_replace_line "create_target omitted" '^  if [[][[] -n "[$]target" []][]]; then' '  if false; then'
expect_pass "control: an adapter omitting the optional create_target passes"

# --- The Jira adapter ---------------------------------------------------------
# From here on the helpers rewrite a copy of the Jira adapter.
ADAPTER="$JIRA_ADAPTER"
cp "$ADAPTER" "$MASTER" || fail "could not copy $ADAPTER into the sandbox"

cp "$MASTER" "$SUBJECT"; chmod 755 "$SUBJECT"
expect_pass "control: an unmutated copy of the Jira adapter passes"

# Check 1, through the scrub: the fake values are exported in the checker's own environment,
# so only its `env -i` stands between them and a describe that needs them.
mutate_insert_after "describe requires credentials" '^verb_describe[(][)] [{]' \
  '  require_config JIRA_BASE_URL JIRA_EMAIL JIRA_API_TOKEN'
export JIRA_BASE_URL="https://example.invalid" JIRA_EMAIL="nobody@example.invalid" \
       JIRA_API_TOKEN="not-a-real-credential" JIRA_PROJECT_KEY="ABC"
expect_fail "describe that needs credentials is caught despite them being exported" \
  "describe with backend tooling absent and the environment scrubbed"
unset JIRA_BASE_URL JIRA_EMAIL JIRA_API_TOKEN JIRA_PROJECT_KEY

# Check 6: missing configuration must be 4 (not configured), not 1 (operation failed).
mutate_prog "missing config exits 1" \
  '/^require_config\(\) \{/ { inf = 1 } inf && /^\}/ { inf = 0 } inf { sub(/exit 4/, "exit 1") } { print }'
expect_fail "missing configuration exiting 1 instead of 4 is caught" "expected exit 4, got 1"

# --- The GitHub code-host adapter ----------------------------------------------
ADAPTER="$CODE_HOST_ADAPTER"
CAP="code-host"
cp "$ADAPTER" "$MASTER" || fail "could not copy $ADAPTER into the sandbox"

cp "$MASTER" "$SUBJECT"; chmod 755 "$SUBJECT"
expect_pass "control: an unmutated copy of the code-host adapter passes"

# Check 2: the capability has to be the one being checked.
mutate_prog "a code-host claiming the tracker capability" \
  '{ sub(/"capability":"code-host"/, "\"capability\":\"tracker\""); print }'
expect_fail "a code-host adapter claiming another capability is caught" "describe reports capability"

# Check 3: pr-comments stays declared, but its dispatch branch now exits 3.
# SC2016: $0 is awk's current line.
# shellcheck disable=SC2016
mutate_prog "declared code-host verb exits 3" \
  '{ print; if ($0 ~ /^  pr-comments[)]$/) print "    exit 3" }'
expect_fail "a declared-but-unimplemented code-host verb is caught" "declared verb 'pr-comments' exits 3"

# Check 5: the usage probe (pr-merged with no branch) must be 2, not 1.
mutate_prog "code-host usage error exits 1" \
  '/^require_branch\(\) \{/ { inf = 1 } inf && /^\}/ { inf = 0 } inf { sub(/exit 2/, "exit 1") } { print }'
expect_fail "a code-host usage error exiting 1 instead of 2 is caught" "expected exit 2, got 1"

# Check 6: an absent gh must be 4, not 1.
mutate_prog "code-host missing backend exits 1" \
  '/^require_gh\(\) \{/ { inf = 1 } inf && /^\}/ { inf = 0 } inf { sub(/exit 4/, "exit 1") } { print }'
expect_fail "a code-host missing backend exiting 1 instead of 4 is caught" "expected exit 4, got 1"

# --- The GitLab adapters -------------------------------------------------------
# Env-configured like Jira: missing configuration must be 4, not 1.
ADAPTER="$GITLAB_TRACKER_ADAPTER"
CAP="tracker"
cp "$ADAPTER" "$MASTER" || fail "could not copy $ADAPTER into the sandbox"

cp "$MASTER" "$SUBJECT"; chmod 755 "$SUBJECT"
expect_pass "control: an unmutated copy of the GitLab tracker adapter passes"

mutate_prog "GitLab tracker missing config exits 1" \
  '/^require_config\(\) \{/ { inf = 1 } inf && /^\}/ { inf = 0 } inf { sub(/exit 4/, "exit 1") } { print }'
expect_fail "GitLab tracker missing configuration exiting 1 instead of 4 is caught" "expected exit 4, got 1"

ADAPTER="$GITLAB_CODE_HOST_ADAPTER"
CAP="code-host"
cp "$ADAPTER" "$MASTER" || fail "could not copy $ADAPTER into the sandbox"

cp "$MASTER" "$SUBJECT"; chmod 755 "$SUBJECT"
expect_pass "control: an unmutated copy of the GitLab code-host adapter passes"

mutate_prog "GitLab code-host missing config exits 1" \
  '/^require_backend\(\) \{/ { inf = 1 } inf && /^\}/ { inf = 0 } inf { sub(/exit 4/, "exit 1") } { print }'
expect_fail "GitLab code-host missing configuration exiting 1 instead of 4 is caught" "expected exit 4, got 1"

echo "adapter-conformance checker contract: clean (26 mutations, 6 controls)"
