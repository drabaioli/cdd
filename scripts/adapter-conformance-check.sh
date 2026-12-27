#!/usr/bin/env bash
# Conformance guard for a CDD capability adapter (tracker or code-host).
#
# Checks an adapter against the contract in doc/architecture/capability-adapters.md, whose
# "The conformance gate" section has the reasoning. Offline by construction: the subject runs
# with a scrubbed environment (`env -i`) under a scratch PATH holding stub backend tools
# (`gh`, `curl`) or none at all. The verb probe is a floor: it shows that dispatch reaches an
# implementation, not that the implementation is correct. Every other check is exact.
#
# Usage: scripts/adapter-conformance-check.sh [<adapter path> [<capability>]]
# Defaults to the shipped GitHub tracker adapter; a project can point it at its own
# .cdd/tracker or .cdd/code-host. Without a second argument the capability comes from the path
# (tools/adapters/<cap>/*, .cdd/<cap>, ~/.cdd/adapters/<cap>), else from the adapter's own
# describe. Requires jq.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SUBJECT="${1:-$REPO_ROOT/tools/adapters/tracker/github.sh}"
CAPABILITY="${2:-}"

KNOWN_CAPABILITIES=" tracker code-host "

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

if [[ -z "$CAPABILITY" ]]; then
  parent="$(basename "$(dirname "$SUBJECT")")"
  if [[ "$KNOWN_CAPABILITIES" == *" $parent "* ]]; then
    CAPABILITY="$parent"
  elif [[ "$KNOWN_CAPABILITIES" == *" $(basename "$SUBJECT") "* ]]; then
    CAPABILITY="$(basename "$SUBJECT")"
  fi
fi
[[ -z "$CAPABILITY" || "$KNOWN_CAPABILITIES" == *" $CAPABILITY "* ]] ||
  fail "unknown capability '$CAPABILITY' (known:$KNOWN_CAPABILITIES)"

[[ -f "$SUBJECT" ]] || fail "adapter not found: $SUBJECT"
[[ -x "$SUBJECT" ]] || fail "adapter is not executable: $SUBJECT (an adapter is discovered by \`-x\`)"

# The describe shape checks need jq; a missing tool fails, never skips.
command -v jq >/dev/null 2>&1 || fail "jq is required and not installed"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# --- The two scratch PATHs ----------------------------------------------------
# Pass A: stub backend tools first on PATH. `gh auth status` succeeds so a gh-based adapter
# gets past its auth gate; everything else fails, and `curl` always exits with its own
# couldn't-connect code, standing in for an unreachable backend.
mkdir -p "$WORK/stub" "$WORK/home"
cat > "$WORK/stub/gh" <<'STUB'
#!/usr/bin/env bash
# Stub GitHub CLI. Authenticated, and useless for anything else.
if [[ "${1-}" == "auth" && "${2-}" == "status" ]]; then
  exit 0
fi
echo "stub gh: refusing to contact the network" >&2
exit 1
STUB
cat > "$WORK/stub/curl" <<'STUB'
#!/usr/bin/env bash
# Stub curl. Every request fails as if the host were unreachable.
echo "stub curl: refusing to contact the network" >&2
exit 7
STUB
chmod 755 "$WORK/stub/gh" "$WORK/stub/curl"
STUB_PATH="$WORK/stub:$PATH"

# Pass B: backend tooling absent. A minimal bin directory, not a filtered PATH: `gh` and `curl`
# live in /usr/bin on a GitHub Actions runner, and dropping that would take git, sed and grep.
mkdir -p "$WORK/nobackend"
for tool in bash sh env git sed grep basename dirname head tail cat tr cut printf; do
  src="$(command -v "$tool" 2>/dev/null || true)"
  # Absolute paths only: an alias or function resolves to its own name, which would make a
  # self-referential symlink.
  [[ "$src" == /* ]] && ln -sf "$src" "$WORK/nobackend/$tool"
done
NOBACKEND_PATH="$WORK/nobackend"
for tool in gh curl wget; do
  PATH="$NOBACKEND_PATH" command -v "$tool" >/dev/null 2>&1 &&
    fail "the no-backend scratch PATH still resolves \`$tool\`; the exit-4 assertions would be vacuous"
done

# Run the subject with a given PATH and an otherwise EMPTY environment; echo its exit code.
# The scrub keeps the verdict host-independent: an exported JIRA_API_TOKEN or GH_TOKEN would
# hand the subject the configuration these checks assume is absent.
probe() {  # probe <path> <arg>...
  local path="$1"; shift
  local rc=0
  env -i PATH="$path" HOME="$WORK/home" "$SUBJECT" "$@" >"$WORK/out" 2>"$WORK/err" || rc=$?
  printf '%s' "$rc"
}

expect_exit() {  # expect_exit <want> <path> <label> <arg>...
  local want="$1" path="$2" label="$3"; shift 3
  local got
  got="$(probe "$path" "$@")"
  [[ "$got" == "$want" ]] || {
    echo "  stderr: $(head -2 "$WORK/err" | tr '\n' ' ')" >&2
    fail "$label: expected exit $want, got $got"
  }
}

# --- 1. describe is hermetic --------------------------------------------------
# No network, no auth, always exit 0.
expect_exit 0 "$NOBACKEND_PATH" "describe with backend tooling absent and the environment scrubbed" describe
cp "$WORK/out" "$WORK/describe.json"
jq -e . "$WORK/describe.json" >/dev/null 2>&1 ||
  fail "describe did not emit parseable JSON on stdout: $(head -c 200 "$WORK/describe.json")"
pass "describe is hermetic: exit 0 and parseable JSON with backend tooling absent and the environment scrubbed"

# Neither the argument nor the path named the capability: take it from describe.
if [[ -z "$CAPABILITY" ]]; then
  CAPABILITY="$(jq -r '.capability // empty' "$WORK/describe.json" 2>/dev/null || true)"
  [[ "$KNOWN_CAPABILITIES" == *" $CAPABILITY "* ]] ||
    fail "cannot tell which contract to check: no capability argument, none in the path, and describe names '${CAPABILITY:-none}'"
fi

# Per capability: the contract's verbs (without the mandatory `describe`), a verb whose
# no-argument call is a usage error, and a verb call that must need the backend.
case "$CAPABILITY" in
  tracker)
    CONTRACT_VERBS='["issue-read","issue-list","issue-create","issue-transition","issue-comment","issue-close-token"]'
    USAGE_PROBE=(issue-read)
    BACKEND_PROBE=(issue-list)
    ;;
  code-host)
    CONTRACT_VERBS='["pr-create","pr-for-branch","pr-edit","pr-comments","pr-reply","pr-merged","default-branch"]'
    USAGE_PROBE=(pr-merged)
    BACKEND_PROBE=(pr-for-branch some-branch)
    ;;
esac

# --- 2. describe is contract-shaped -------------------------------------------
jq -e --arg cap "$CAPABILITY" '.capability == $cap' "$WORK/describe.json" >/dev/null ||
  fail "describe reports capability $(jq -c '.capability' "$WORK/describe.json"), expected \"$CAPABILITY\""

jq -e --arg cap "$CAPABILITY" --argjson contract_verbs "$CONTRACT_VERBS" '
  (.contract | type == "number" and . == floor and . >= 1)
  and (.backend | type == "string" and length > 0)
  and ($cap != "tracker" or (.ref_pattern | type == "string" and length > 0))
  and (.verbs | type == "array" and length > 0 and all(type == "string"))
  and (.verbs | index("describe") == null)
  and ((.verbs - $contract_verbs) | length == 0)
' "$WORK/describe.json" >/dev/null || {
  jq -c . "$WORK/describe.json" >&2
  fail "describe is not contract-shaped (see doc/architecture/capability-adapters.md)"
}

# Omit-don't-null: an absent field means "unsupported", so a null anywhere is a bug.
[[ "$(jq -c '[.. | select(. == null)] | length' "$WORK/describe.json")" == "0" ]] ||
  fail "describe emits null somewhere; the contract says omit an unsupported field, never null it"

# A tracker's ref_pattern must be a valid ERE: grep exits 2 on a malformed pattern, 0/1 on a
# well-formed one. A code-host has none: a PR ref is always one the adapter itself emitted.
shape="$CAPABILITY"
if [[ "$CAPABILITY" == "tracker" ]]; then
  REF_PATTERN="$(jq -r '.ref_pattern' "$WORK/describe.json")"
  grep_rc=0
  printf '' | grep -E "$REF_PATTERN" >/dev/null 2>&1 || grep_rc=$?
  [[ "$grep_rc" -le 1 ]] || fail "describe.ref_pattern is not a valid ERE: $REF_PATTERN"
  shape+=", ref_pattern $REF_PATTERN"
fi
pass "describe is contract-shaped ($shape, $(jq -r '.verbs | length' "$WORK/describe.json") verbs declared, no nulls)"

# --- 3. every declared verb dispatches to an implementation -------------------
# Called with no arguments under the stub, each must exit something other than 3. Meaningful
# only because the contract puts dispatch before backend work: an adapter that authenticates
# first is non-conformant.
while IFS= read -r verb; do
  rc="$(probe "$STUB_PATH" "$verb")"
  [[ "$rc" == "3" ]] &&
    fail "declared verb '$verb' exits 3 (unsupported); describe.verbs claims it is implemented"
  pass "declared verb '$verb' dispatches (exit $rc, not 3)"
done < <(jq -r '.verbs[]' "$WORK/describe.json")

# --- 4. an unsupported verb exits 3 -------------------------------------------
# A contract verb this backend does not declare, and a verb not in the contract at all.
while IFS= read -r verb; do
  expect_exit 3 "$STUB_PATH" "undeclared contract verb '$verb'" "$verb"
  pass "undeclared contract verb '$verb' exits 3"
done < <(jq -r --argjson contract_verbs "$CONTRACT_VERBS" '$contract_verbs - .verbs | .[]' "$WORK/describe.json")

expect_exit 3 "$STUB_PATH" "a verb that is not in the contract at all" definitely-not-a-verb
pass "an unknown verb exits 3"

# --- 5. a usage error exits 2 -------------------------------------------------
# Distinct from 3 (wrong verb) and from 4 (no credentials), and reached without either.
expect_exit 2 "$STUB_PATH" "${USAGE_PROBE[*]} with no argument" "${USAGE_PROBE[@]}"
expect_exit 2 "$NOBACKEND_PATH" "${USAGE_PROBE[*]} with no argument and backend tooling absent" "${USAGE_PROBE[@]}"
pass "a usage error exits 2, before any backend contact"

# --- 6. a missing backend exits 4 with an actionable line ---------------------
# Missing tooling (gh-based) or missing configuration (env-configured) must surface as 4,
# never as 1.
expect_exit 4 "$NOBACKEND_PATH" "${BACKEND_PROBE[*]} with backend tooling absent and the environment scrubbed" "${BACKEND_PROBE[@]}"
[[ -s "$WORK/err" ]] || fail "exit 4 carried no message on stderr; the contract requires an actionable one"
pass "a missing backend exits 4: $(head -1 "$WORK/err")"

# --- 7. nothing secret-shaped is committed ------------------------------------
# §2.16: an adapter may name an environment variable, never contain a secret. Scans the
# adapter and any committed .cdd/ alongside it.
scan_targets=("$SUBJECT")
if [[ -d "$REPO_ROOT/.cdd" ]]; then
  while IFS= read -r f; do scan_targets+=("$f"); done < <(find "$REPO_ROOT/.cdd" -type f)
fi
secret_patterns=(
  'gh[pousr]_[A-Za-z0-9]{16,}'
  'github_pat_[A-Za-z0-9_]{20,}'
  'AT[AC]TT[A-Za-z0-9_=-]{40,}'
  'glpat-[A-Za-z0-9_-]{20,}'
  'Authorization:[[:space:]]*Basic[[:space:]]+[A-Za-z0-9+/=]{16,}'
  '-----BEGIN [A-Z ]*PRIVATE KEY'
  '(password|passwd|secret|token|api[_-]?key)[[:space:]]*=[[:space:]]*.[^"'"'"']{8,}'
)
for pattern in "${secret_patterns[@]}"; do
  # `-e` is load-bearing: the PEM pattern starts with `-----`, which grep would otherwise
  # parse as options and then match nothing.
  if grep -nEI -e "$pattern" "${scan_targets[@]}" >"$WORK/hits" 2>/dev/null; then
    cat "$WORK/hits" >&2
    fail "secret-shaped string in an adapter or under .cdd/ (pattern: $pattern)"
  fi
done
pass "no secret-shaped strings in ${#scan_targets[@]} scanned file(s)"

echo "adapter conformance: $SUBJECT satisfies the $CAPABILITY contract (offline)"
