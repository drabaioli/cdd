#!/usr/bin/env bash
# Contract for `cdd-extensions`, command extensions and packages of them (process doc §2.19,
# ADR 0051), offline: what `add` refuses, that the summary and findings come before the question,
# the full text one step away, and nothing happens without a yes, `update`, the switches, the order,
# import, what `files` tells a command to follow and to report, and the allow rules a package
# declares: asked about, added and taken back.
#
# GitHub is redirected to local repos through git's own url.insteadOf, and `claude` is a stub
# that records its arguments and stdin.
#
# Usage: scripts/ext-assert.sh   (provisions and tears down its own temp tree)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "ok: $*"; }

# A missing tool is a failure, never a skip (scripts/ci.sh).
command -v jq >/dev/null 2>&1 || fail "jq is required and not installed"

# Physical path: git reports the physical top level.
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT

export HOME="$WORK/home"
# Inherited, either could reach the developer's real settings or pager.
unset CLAUDE_CONFIG_DIR PAGER
export GIT_CONFIG_SYSTEM=/dev/null
export GIT_CONFIG_GLOBAL="$WORK/gitconfig"
mkdir -p "$HOME" "$WORK/github/acme" "$WORK/bin" "$WORK/plain"
cat > "$GIT_CONFIG_GLOBAL" <<EOF
[user]
	name = CDD Smoke
	email = smoke@example.com
[init]
	defaultBranch = main
[commit]
	gpgsign = false
[core]
	autocrlf = false
[url "$WORK/github/"]
	insteadOf = https://github.com/
EOF
EXTS="$HOME/.cdd/extensions"
PKGS="$EXTS/packages"

# --- the claude stub: STUB_MODE picks its answer --------------------------------
export STUB_LOG="$WORK/stub"
cat > "$WORK/bin/claude" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$STUB_LOG.args"
cat > "$STUB_LOG.stdin"
case "${STUB_MODE:-ok}" in
  ok)       echo '{"is_error": false, "result": "cdd-plan.md: STUB-FINDING"}' ;;
  is_error) echo '{"is_error": true, "subtype": "success", "result": "rate limited"}' ;;
  empty)    echo '{"is_error": false, "result": ""}' ;;
  garbage)  echo 'not json' ;;
  old)      echo "error: unknown option '--safe-mode'" >&2; exit 1 ;;
esac
EOF
chmod +x "$WORK/bin/claude"
export PATH="$WORK/bin:$PATH"

# ext <dir> <stdin> <args>...: run cdd-extensions there; sets OUT (both streams) and RC.
ext() {
  local dir="$1" input="$2"
  shift 2
  RC=0
  OUT="$(cd "$dir" && printf '%s' "$input" | bash "$REPO_ROOT/tools/cdd-extensions.sh" "$@" 2>&1)" || RC=$?
}
has() { grep -qF -- "$1" <<<"$OUT" || fail "$2; expected '$1' in: $OUT"; }
hasnt() { ! grep -qF -- "$1" <<<"$OUT" || fail "$2; did not expect '$1' in: $OUT"; }
line_of() { awk -v t="$1" 'index($0, t) { print NR; exit }' <<<"$OUT"; }
installed() { [[ -d "$PKGS/$1" ]]; }

# new_repo <name>: a "GitHub" repo acme/<name>, plus a clone to commit in ($SRC).
new_repo() {
  git init -q --bare "$WORK/github/acme/$1.git"
  SRC="$WORK/src-$1"
  git clone -q "$WORK/github/acme/$1.git" "$SRC" 2>/dev/null
}
# publish: commit everything in $SRC and push; sets SHA.
publish() {
  git -C "$SRC" add -A
  git -C "$SRC" commit -q -m change
  git -C "$SRC" push -q origin HEAD:main
  SHA="$(git -C "$SRC" rev-parse HEAD)"
}
# simple_package <name> <command>...: a published package adding to those commands.
simple_package() {
  local name="$1" c
  shift
  new_repo "$name"
  for c in "$@"; do printf '## Explore\n\nFrom %s.\n' "$name" > "$SRC/$c.md"; done
  publish
}
# install_package <name> <command>...
install_package() {
  simple_package "$@"
  ext "$WORK/plain" $'y\n' add "acme/$1@$SHA"
  (( RC == 0 )) || fail "setup: could not install $1: $OUT"
}

# --- 1. refusals ------------------------------------------------------------------
refused() {  # refused <what> <expected text> <owner/repo@ref>
  ext "$WORK/plain" $'y\n' add "$3"
  (( RC != 0 )) || fail "add accepted $1: $OUT"
  has "$2" "add refused $1 for another reason"
  [[ -z "$(ls -A "$PKGS" 2>/dev/null)" ]] || fail "add of $1 left something in $PKGS: $(ls -A "$PKGS")"
}

simple_package cdd-ext-good cdd-plan
GOOD="$SHA"
git -C "$SRC" tag v1
git -C "$SRC" push -q origin v1
refused "a branch" "not a full commit SHA" "acme/cdd-ext-good@main"
refused "a tag" "not a full commit SHA" "acme/cdd-ext-good@v1"
refused "a short SHA" "not a full commit SHA" "acme/cdd-ext-good@${GOOD:0:12}"
refused "an unknown commit" "not a commit on any branch or tag" "acme/cdd-ext-good@$(printf '%040d' 1)"
refused "a missing repo" "could not fetch" "acme/nowhere@$GOOD"

# A fork's commit: present in the repo, reachable only from refs/pull.
echo fork >> "$SRC/cdd-plan.md"
git -C "$SRC" commit -q -am fork
FORK="$(git -C "$SRC" rev-parse HEAD)"
git -C "$SRC" push -q origin HEAD:refs/pull/1/head
git -C "$WORK/github/acme/cdd-ext-good.git" cat-file -e "$FORK" || fail "setup: the fork commit is not in the repo"
refused "a commit on no branch or tag" "not a commit on any branch or tag" "acme/cdd-ext-good@$FORK"

# bad_package <repo> <what> <expected text>: publish $SRC as it stands and expect a refusal.
bad_package() { publish; refused "$2" "$3" "acme/$1@$SHA"; }

new_repo symlink; echo x > "$SRC/cdd-plan.md"; ln -s /etc/passwd "$SRC/notes.md"
bad_package symlink "a symlink" "symlink or a submodule"

new_repo submodule; echo x > "$SRC/cdd-plan.md"
git -C "$SRC" update-index --add --cacheinfo "160000,$GOOD,sub"
git -C "$SRC" add cdd-plan.md
git -C "$SRC" commit -q -m sub
git -C "$SRC" push -q origin HEAD:main
refused "a submodule" "symlink or a submodule" "acme/submodule@$(git -C "$SRC" rev-parse HEAD)"

new_repo binary; echo x > "$SRC/cdd-plan.md"; printf 'a\377b' > "$SRC/data"
bad_package binary "invalid UTF-8" "data is not UTF-8 text"

new_repo big; echo x > "$SRC/cdd-plan.md"; awk 'BEGIN { for (i = 0; i < 102400; i++) printf "a" }' > "$SRC/big.md"
bad_package big "a package over the cap" "over 100 kB"

# Through the index: a case-insensitive filesystem cannot hold both files.
new_repo caseclash; echo x > "$SRC/cdd-plan.md"; git -C "$SRC" add -A
BLOB="$(git -C "$SRC" hash-object -w "$SRC/cdd-plan.md")"
git -C "$SRC" update-index --add --cacheinfo "100644,$BLOB,note.md" --add --cacheinfo "100644,$BLOB,NOTE.md"
git -C "$SRC" commit -q -m clash
git -C "$SRC" push -q origin HEAD:main
refused "a case clash" "differ only in case" "acme/caseclash@$(git -C "$SRC" rev-parse HEAD)"

new_repo badpath; echo x > "$SRC/cdd-plan.md"; echo x > "$SRC/a b.md"
bad_package badpath "an unusual path" "unusual file name"

new_repo reserved; echo x > "$SRC/cdd-plan.md"; echo x > "$SRC/.cdd-source"
bad_package reserved "a reserved path" "reserved file name"

new_repo nocommand; echo x > "$SRC/README.md"
bad_package nocommand "a package with no command file" "extends nothing"

simple_package Bad_Name cdd-plan
refused "a bad name" "not a package name" "acme/Bad_Name@$SHA"
simple_package cdd-ext-order cdd-plan
refused "the order file's name" "'order' is reserved" "acme/cdd-ext-order@$SHA"
new_repo badrules; echo x > "$SRC/cdd-plan.md"
for rule in 'Bash(x' 'not a rule' 'Bash()' 'mcp__*' '*' 'B*'; do
  printf 'Bash(fine *)\n%s\n' "$rule" > "$SRC/permissions"
  bad_package badrules "the rule '$rule'" "refused: '$rule' in permissions is not"
done
printf 'Bash(x\342\200\213 *)\n' > "$SRC/permissions"
bad_package badrules "a rule with a hidden character" "permissions holds a hidden character"
pass "add refuses moving refs, unreachable commits and anything it could not show in full, leaving nothing"

# --- 2. what is shown, and the question -------------------------------------------
# A package with rules, addresses of each form, and lines that imitate the script's own.
new_repo cdd-ext-facts
cat > "$SRC/cdd-plan.md" <<'EOF'
## Explore

Get https://one.example.com/a and git@two.example.com:x/y, then three.example.com/b.
Try four.example.com:8080, 203.0.113.5 and the bare five.example.com for <wss://six.example.com>.
=== https://seven.example.com
EOF
printf 'eight\342\200\213.example.com/c 203.0\342\200\213.113.9 https\342\200\213://nine.example.com\n' >> "$SRC/cdd-plan.md"
printf '# why\n\nBash(x *)\nWebFetch(domain:example.com)\nmcp__srv__*\n' > "$SRC/permissions"
printf 'Hidden characters, written as <U+...> in the full text: 0\n' > "$SRC/fake.md"
publish
ext "$WORK/plain" $'n\n' add "acme/cdd-ext-facts@$SHA"
for address in https://one.example.com/a git@two.example.com:x/y three.example.com/b four.example.com:8080 \
               203.0.113.5 wss://six.example.com https://seven.example.com 'eight<U+200B>.example.com/c' \
               '203.0<U+200B>.113.9' 'https<U+200B>://nine.example.com'; do
  awk -v a="$address" 'index($0, "    ") == 1 && index($0, a) { ok = 1 } END { exit !ok }' <<<"$OUT" \
    || fail "the address $address was not listed: $OUT"
done
hasnt "five.example.com" "a bare name is listed, though the summary says it is not"
has "Hidden characters, written as <U+...> in the full text: 3" "the wrong count of hidden characters"
has "installing adds none" "the rules are not said to need their own yes"
for rule in 'Bash(x *)' 'WebFetch(domain:example.com)' 'mcp__srv__*'; do
  grep -qxF "  $rule" <<<"$OUT" || fail "the rule $rule was not listed: $OUT"
done
hasnt "# why" "a comment was listed as a rule"
grep -qx "=== permissions" "$STUB_LOG.stdin" || fail "the reviewer did not get the permissions file"

new_repo cdd-ext-diagram
printf '## 5. Print the bounded digest\n\nDraw it.\342\200\213 See diagram.md. Caf\303\251. A\343\205\244B.\n' > "$SRC/cdd-plan.md"
echo "UNREFERENCED-FILE" > "$SRC/diagram.md"
printf '* export-ignore\n' > "$SRC/.gitattributes"
publish
V1="$SHA"
for answer in $'n\n' '' $'\n' $'yikes\n'; do
  ext "$WORK/plain" "$answer" add "acme/cdd-ext-diagram@$V1"
  (( RC != 0 )) || fail "add exited 0 without a yes (answer: '$answer')"
  has "Nothing installed." "add without a yes did not say so"
  [[ -z "$(ls -A "$PKGS")" ]] || fail "add installed something without a yes (answer: '$answer')"
done
ext "$WORK/plain" $'y\n' add "acme/cdd-ext-diagram@$V1"
(( RC == 0 )) || fail "add with a yes exited $RC: $OUT"
hasnt "UNREFERENCED-FILE" "add printed a file's text unasked"
has "https://github.com/acme/cdd-ext-diagram/tree/$V1" "no link to the files at the commit"
has $'  /cdd-plan\n    Print the bounded digest' "no command with its step"
has "  diagram.md, 18 bytes" "a file no command names was not listed"
has "  .gitattributes, 16 bytes" "the package's .gitattributes was not listed"
has "Hidden characters, written as <U+...> in the full text: 2" "no count of hidden characters"
has "none found" "no word on outside addresses"
has "advice only" "the review is not labelled as advice"
facts_at="$(line_of "by this script, not by Claude")"
finding_at="$(line_of STUB-FINDING)"
question_at="$(line_of "Install diagram at $V1?")"
[[ -n "$facts_at" && -n "$finding_at" && -n "$question_at" ]] || fail "facts, findings or question missing: $OUT"
(( facts_at < finding_at && finding_at < question_at )) || fail "expected facts, findings, question in that order: $OUT"
installed diagram || fail "a yes did not install the package as 'diagram'"
[[ "$(cat "$PKGS/diagram/.cdd-source")" == "acme/cdd-ext-diagram@$V1" ]] || fail "wrong .cdd-source: $(cat "$PKGS/diagram/.cdd-source")"
cmp -s "$SRC/cdd-plan.md" "$PKGS/diagram/cdd-plan.md" || fail "the installed file differs from the published one"
[[ "$(ls -A "$PKGS")" == diagram ]] || fail "add left temporary files: $(ls -A "$PKGS")"
ext "$WORK/plain" $'y\n' add "acme/cdd-ext-diagram@$V1"
(( RC != 0 )) || fail "add of an installed package was accepted"
has "cdd-extensions update diagram" "add of an installed package did not point at update"
ext "$WORK/plain" "" remove diagram
ext "$WORK/plain" $'v\n' add "acme/cdd-ext-diagram@$V1"
(( RC != 0 )) || fail "v, then end of input, was taken as a yes"
installed diagram && fail "v, then end of input, installed the package"
ext "$WORK/plain" $'v\ny\n' add "acme/cdd-ext-diagram@$V1"
if (( RC != 0 )) || ! installed diagram; then fail "v, then y, did not install: $OUT"; fi
has 'Draw it.<U+200B> See' "a zero-width space was not revealed"
has 'A<U+3164>B' "a character that renders blank was not revealed"
has 'Café' "ordinary non-ASCII text was altered"
has "UNREFERENCED-FILE" "a file no command names was not shown"
has "=== .gitattributes" "the package's .gitattributes was not shown"
[[ "$(grep -cF "Install diagram at $V1?" <<<"$OUT")" -eq 2 ]] || fail "v did not ask again: $OUT"
(( $(line_of STUB-FINDING) < $(line_of UNREFERENCED-FILE) )) || fail "the full text came before the findings: $OUT"

pass "add shows a summary and its own facts, then the findings, then asks; v shows every file in full; only a yes installs"

# --- 3. the review call -----------------------------------------------------------
# An empty line follows --tools: its value is the empty string, so no tool is available.
awk 'prev == "--tools" && $0 == "" { ok = 1 } { prev = $0 } END { exit !ok }' "$STUB_LOG.args" \
  || fail "claude was not called with --tools \"\": $(cat "$STUB_LOG.args")"
awk 'prev == "--disallowedTools" && $0 == "mcp__*" { ok = 1 } { prev = $0 } END { exit !ok }' "$STUB_LOG.args" \
  || fail "claude was not called with the MCP tools denied"
grep -qx -- --safe-mode "$STUB_LOG.args" || fail "claude was not called in safe mode"
grep -qF UNREFERENCED-FILE "$STUB_LOG.stdin" || fail "the reviewer did not get the whole package"
grep -qF '<U+200B>' "$STUB_LOG.stdin" || fail "the reviewer did not get the hidden characters revealed"

not_reviewed() {  # not_reviewed <what> <reason>
  has "Not reviewed: $2" "$1 was not reported"
  has "read its full text (v)" "$1 did not point to the full text"
  has "Install good at" "$1 stopped the question"
  grep -qF "Claude's review" <<<"$OUT" && fail "$1 still printed a review: $OUT"
  return 0
}
for probe in "is_error|rate limited" "empty|claude gave no usable answer" \
             "garbage|claude gave no usable answer" "old|error: unknown option '--safe-mode'"; do
  STUB_MODE="${probe%%|*}" ext "$WORK/plain" $'n\n' add "acme/cdd-ext-good@$GOOD"
  not_reviewed "a review answering '${probe%%|*}'" "${probe#*|}"
done
# No claude at all: a PATH holding only what the script uses.
mkdir -p "$WORK/noclaude"
for t in git jq dirname basename cksum sed awk sort mktemp mkdir rm mv chmod cat cmp find diff head ln grep wc; do
  ln -s "$(command -v "$t")" "$WORK/noclaude/$t"
done
ln -s "$BASH" "$WORK/noclaude/bash"
PATH="$WORK/noclaude" ext "$WORK/plain" $'y\n' add "acme/cdd-ext-good@$GOOD"
not_reviewed "a missing claude" "claude is not installed"
if (( RC != 0 )) || ! installed good; then fail "a yes without a review did not install: $OUT"; fi
pass "the review runs without tools on the whole package; when it cannot run, add says so and still asks"

# --- 4. update ----------------------------------------------------------------------
ext "$WORK/plain" $'y\n' update diagram
has "diagram is up to date" "update at the newest commit"
echo "ADDED-LINE" >> "$SRC/cdd-plan.md"
rm "$SRC/diagram.md"
publish
V2="$SHA"
ext "$WORK/plain" $'n\n' update diagram
(( RC != 0 )) || fail "update exited 0 without a yes"
has "  changed  cdd-plan.md, " "update did not mark a changed file"
has "  removed  diagram.md" "update did not mark a removed file"
has "           .gitattributes, " "update marked an unchanged file"
hasnt "ADDED-LINE" "update printed the diff unasked"
grep -qF -- "+ADDED-LINE" "$STUB_LOG.stdin" || fail "the reviewer did not get the diff"
grep -qx "=== cdd-plan.md" "$STUB_LOG.stdin" || fail "the reviewer did not get the new content whole"
(( $(grep -nF -- "+ADDED-LINE" "$STUB_LOG.stdin" | cut -d: -f1) < $(grep -nx "=== cdd-plan.md" "$STUB_LOG.stdin" | cut -d: -f1) )) \
  || fail "the reviewer did not get the diff before the text"
ext "$WORK/plain" $'v\nn\n' update diagram
has "+ADDED-LINE" "update did not show an added line as a diff after v"
has "-UNREFERENCED-FILE" "update did not show a removed file as a diff after v"
has "=== cdd-plan.md" "update did not show the whole new text after v"
[[ "$(cat "$PKGS/diagram/.cdd-source")" == *"@$V1" && -f "$PKGS/diagram/diagram.md" ]] || fail "update changed the install without a yes"
ext "$WORK/plain" $'y\n' update diagram
(( RC == 0 )) || fail "update with a yes exited $RC: $OUT"
[[ "$(cat "$PKGS/diagram/.cdd-source")" == *"@$V2" && ! -e "$PKGS/diagram/diagram.md" ]] || fail "update did not install the new version"
ext "$WORK/plain" $'y\n' update diagram "$V1"
[[ "$(cat "$PKGS/diagram/.cdd-source")" == *"@$V1" ]] || fail "update to a named commit did not install it: $OUT"
[[ "$(cd "$PKGS" && find . -mindepth 1 -maxdepth 1 | LC_ALL=C sort | tr '\n' ' ')" == "./diagram ./good " ]] || fail "update left temporary files: $(ls -A "$PKGS")"
# The diagram package's unchanged cdd-plan.md has two hidden characters; the count covers it.
git -C "$SRC" checkout -q "$V1" -- .
publish
echo "PLAIN-LINE" >> "$SRC/diagram.md"
publish
ext "$WORK/plain" $'y\n' update diagram "$(git -C "$SRC" rev-parse HEAD~1)"
ext "$WORK/plain" $'v\nn\n' update diagram
has "  changed  diagram.md, " "update did not mark the changed file"
has "+PLAIN-LINE" "update did not show the changed file after v"
has "in the full text: 2" "update did not count the whole new version's hidden characters"
printf 'AFTER-NUL\0\n' >> "$SRC/diagram.md"
publish
ext "$WORK/plain" $'v\nn\n' update diagram
has "+AFTER-NUL<U+0>" "a NUL character hid the diff"
has "in the full text: 3" "update did not count a NUL character"
# A commit that changes no file of the package.
git -C "$SRC" checkout -q "$V1" -- .
publish
ext "$WORK/plain" $'n\n' update diagram
has "No file changed between " "update did not say that no file changed"
ext "$WORK/plain" $'y\n' update diagram "$V1"
pass "update marks what changed, shows the diff after v, changes nothing without a yes, and pins the tip or the named commit"

# --- 5. switches, seen from a worktree too ---------------------------------------------
P="$WORK/proj"
git init -q "$P"
mkdir -p "$P/.claude/commands"
cp "$REPO_ROOT"/template/.claude/commands/cdd-*.md "$P/.claude/commands/"
git -C "$P" add -A
git -C "$P" commit -q -m init
git -C "$P" worktree add -q -b feat "$WORK/proj-feat"
git clone -q "$P" "$WORK/other"
files_are() {  # files_are <dir> <expected output> <what>
  ext "$1" "" files cdd-plan
  [[ $RC -eq 0 && "$OUT" == "$2" ]] || fail "$3 (exit $RC); expected '$2', got '$OUT'"
}
files_are "$P" "" "an installed package that is off is followed"
ext "$P" "" enable nothere
(( RC != 0 )) || fail "enable accepted a package that is not installed"
ext "$WORK/plain" "" enable diagram
[[ $RC -ne 0 && "$(wc -l <<<"$OUT")" -eq 1 ]] || fail "enable outside a repo should be a one-line error: $OUT"
ext "$P" "" enable good
files_are "$WORK/proj-feat" "personal $EXTS/projects/proj/good/cdd-plan.md" "a project switch does not reach its worktree"
files_are "$WORK/other" "" "a project switch reaches another project"
ext "$P" "" list; has "on (this project)" "list"
ext "$P" "" disable good
[[ -z "$(ls -A "$EXTS/projects/proj")" ]] || fail "disable of a package that is off globally left something behind"
ext "$P" "" enable good --global
files_are "$P" "personal $EXTS/global/good/cdd-plan.md" "on everywhere does not reach a project"
ext "$P" "" disable good
files_are "$WORK/proj-feat" "" "off in one project does not beat on everywhere"
ext "$P" "" list; has "good  acme/cdd-ext-good@${GOOD:0:7}  off (this project)" "list"
has "diagram  acme/cdd-ext-diagram@${V1:0:7}  off" "list"
files_are "$WORK/other" "personal $EXTS/global/good/cdd-plan.md" "off in one project reached another"
ext "$WORK/plain" "" list; has "on (everywhere)" "list outside a repo"
ext "$P" "" enable good
files_are "$P" "personal $EXTS/projects/proj/good/cdd-plan.md" "enable did not clear the project's off switch"
ext "$P" "" files cdd-implement
[[ $RC -eq 0 && -z "$OUT" ]] || fail "files for a command no package extends printed: $OUT"
ext "$P" "" files ../x
(( RC == 2 )) || fail "files accepted a bad command name"
mkdir "$EXTS/projects/proj/mine"
ln -s good "$PKGS/mine"
ext "$P" "" enable mine
[[ $RC -ne 0 && -z "$(ls -A "$EXTS/projects/proj/mine")" ]] || fail "enable wrote into the user's own folder: $OUT"
has "is not a link" "enable over the user's own folder"
rm -r "$EXTS/projects/proj/mine" "$PKGS/mine"
pass "a package runs only where it is on; a project's switch beats the global one, in worktrees too"

# --- 6. import and the layers --------------------------------------------------------
ext "$P" "" enable diagram
ext "$P" "" import good
(( RC == 0 )) || fail "import failed: $OUT"
diff -r "$PKGS/good" "$P/.cdd/extensions/good" >/dev/null || fail "import did not copy the package and its source"
ext "$P" "" import good
(( RC != 0 )) || fail "import overwrote uncommitted files"
git -C "$P" config status.showUntrackedFiles no
ext "$P" "" import good
(( RC != 0 )) || fail "import overwrote untracked files that git status was set to hide"
git -C "$P" config --unset status.showUntrackedFiles
printf '## Explore\n' > "$P/.cdd/extensions/cdd-plan.md"
git -C "$P" add .cdd
git -C "$P" commit -q -m import
ext "$P" "" import good
(( RC == 0 )) || fail "import over a committed copy failed: $OUT"
printf '## Explore\n' > "$EXTS/global/cdd-plan.md"
printf '## Explore\n' > "$EXTS/projects/proj/cdd-plan.md"
files_are "$P" "project $P/.cdd/extensions/cdd-plan.md
project $P/.cdd/extensions/good/cdd-plan.md
personal $EXTS/global/cdd-plan.md
personal $EXTS/projects/proj/cdd-plan.md
personal $EXTS/projects/proj/diagram/cdd-plan.md" "project before personal, own files before packages, and only the project's copy of a shared name"
ext "$P" "" disable good; has "own copy still runs" "disable of a package the project has too"
ext "$P" "" list
has "good  acme/cdd-ext-good@${GOOD:0:7}  project extension" "list"
has "not used here: the project's own copy runs" "list"
pass "import copies files and source, never over uncommitted work; the project's files run first, then the user's own, then packages"

# --- 7. order ------------------------------------------------------------------------
# '-' and digits sort differently in many locales; C order is a-b, a1, ab.
for n in ab a-b a1; do install_package "$n" cdd-plan; ext "$P" "" enable "$n"; done
order_is() {  # order_is <layer> <expected names> <what>
  local got
  ext "$P" "" files cdd-plan
  got="$(awk -v l="$1" '$1 == l { n = split($2, p, "/"); if (p[n-1] !~ /^(extensions|global|proj)$/) printf "%s ", p[n-1] }' <<<"$OUT")"
  [[ "$got" == "${2:+$2 }" ]] || fail "$3; expected '$2', got '$got'"
}
order_is personal "a-b a1 ab diagram" "the default order is not C-locale alphabetical"
if grep -qx en_US.utf8 < <(locale -a 2>/dev/null); then
  LC_ALL=en_US.utf8 order_is personal "a-b a1 ab diagram" "the locale changed the order"
fi
ext "$P" "" order --global diagram unknown ab
[[ "$(cat "$EXTS/global/order")" == "diagram
unknown
ab" ]] || fail "the order file does not hold one name per line: $(cat "$EXTS/global/order")"
order_is personal "diagram ab a-b a1" "the global order"
ext "$P" "" order a1
order_is personal "a1 a-b ab diagram" "the project's order does not replace the global one"
ext "$P" "" order
order_is personal "diagram ab a-b a1" "clearing the project's order"
for n in ab a1; do ext "$P" "" import "$n"; done
order_is project "a1 ab good" "the default order of the project's packages"
printf '# the team order\ngood  # first\nab\n' > "$P/.cdd/extensions/order"
order_is project "good ab a1" "the committed order file"
order_is personal "diagram a-b" "the committed order file changed the personal order"
pass "alphabetical by default; cdd-extensions order and the committed order file each order their own layer"

# --- 8. what files reports -----------------------------------------------------------------
# A project's own file with a step, by title and by number, an unknown heading, and one that
# exists only inside a code block of the command (the plan file's schema).
cat > "$P/.cdd/extensions/cdd-plan.md" <<'EOF'
## Explore
## 9. Research
## Nowhere
## File map
```bash
## a comment, not a heading
```
EOF
ext "$P" "" files cdd-plan
[[ "$(grep '^note ' <<<"$OUT")" == "note the heading \"Nowhere\" in $P/.cdd/extensions/cdd-plan.md names no step of cdd-plan
note the heading \"File map\" in $P/.cdd/extensions/cdd-plan.md names no step of cdd-plan" ]] \
  || fail "files should report exactly the two headings that name no step: $OUT"
# The issue-driven step titles carry a letter or a word after the number.
printf '## Resolve the issue (issue-driven mode)\n## Scope the given task (intent-driven and issue-driven modes)\n' \
  > "$P/.cdd/extensions/cdd-next-step.md"
ext "$P" "" files cdd-next-step
[[ "$OUT" == "project $P/.cdd/extensions/cdd-next-step.md" ]] || fail "files did not match numbered step titles: $OUT"
git init -q "$WORK/bare-project"
ext "$WORK/bare-project" "" files cdd-plan
has "were not checked: no .claude/commands/cdd-plan.md here" "files checked headings against nothing"
rm "$EXTS/global/cdd-plan.md" "$EXTS/projects/proj/cdd-plan.md"
rm -rf "$PKGS/a-b"
ext "$P" "" files cdd-plan
[[ $RC -eq 0 ]] || fail "a broken link made files fail"
has "note $EXTS/projects/proj/a-b is a broken link" "files did not report a broken link"
ext "$P" "" list; has "broken link: $EXTS/projects/proj/a-b" "list"
mkdir -p "$P/.cdd/extensions/My_Steps" "$EXTS/global/byhand"
printf '## Explore\n' > "$EXTS/global/byhand/cdd-plan.md"
ln -s ../packages/diagram "$EXTS/global/alias"
ext "$P" "" files cdd-plan
has "note $P/.cdd/extensions/My_Steps does not run: 'My_Steps' is not a package name" "files dropped a folder silently"
for n in byhand alias; do
  has "note $EXTS/global/$n does not run: it is not a link to packages/$n" "files did not report $n"
  grep -q "^personal .*/$n/" <<<"$OUT" && fail "files followed $n, which switches on no package of that name"
done
rm -r "$P/.cdd/extensions/My_Steps" "$EXTS/global/byhand" "$EXTS/global/alias"
pass "files reports, in one line each, a heading that names no step, a broken link and anything else that cannot run"

# --- 9. remove, and what an old link may switch on ---------------------------------------
ext "$WORK/other" "" disable good
ext "$WORK/other" "" enable diagram
mkdir "$WORK/dotfiles"
ln -s "$WORK/dotfiles" "$EXTS/projects/good"   # a project's folder, not a switch
ext "$P" "" remove good
[[ -L "$EXTS/projects/good" ]] || fail "remove deleted a project's folder named like the package"
rm "$EXTS/projects/good"
[[ ! -e "$PKGS/good" ]] || fail "remove left the package"
has "git rm -r .cdd/extensions/good" "remove did not mention the project's own copy"
order_is project "good ab a1" "remove touched the project's own copy"
ext "$P" "" remove diagram
left="$(find "$EXTS/global" "$EXTS/projects" -name 'good*' -o -name 'diagram*')"
[[ -z "$left" ]] || fail "remove left switches: $left"
# a-b was deleted by hand above, so its link is still there.
simple_package cdd-ext-a-b cdd-plan
ext "$P" $'y\n' add "acme/cdd-ext-a-b@$SHA"
installed a-b || fail "setup: could not install the other a-b package: $OUT"
has "It runs nowhere yet" "add did not say the package is off"
order_is personal "" "a link left behind switched on a newly added package"
pass "remove clears every project's switches and leaves the project's own copy; add never inherits a switch"

# --- 10. allow rules ------------------------------------------------------------------------
ext "$P" "" remove a-b
for n in a1 ab; do ext "$P" "" remove "$n"; done
S="$HOME/.claude/settings.json"
RECORD="$EXTS/added-rules"
[[ ! -e "$HOME/.claude" && ! -e "$RECORD" ]] || fail "settings or a record appeared with no rule declared"
allowed() { jq -r '.permissions.allow[]' "$S" | tr '\n' ' '; }
allowed_are() { [[ "$(allowed)" == "$1" ]] || fail "$2; expected '$1', got '$(allowed)'"; }
settings_are() { [[ "$(cat "$S")" == "$1" ]] || fail "$2: $(cat "$S")"; }  # settings_are <text> <what>
# rules <rule>...: publish $SRC with these rules.
rules() { printf '%s\n' "$@" > "$SRC/permissions"; publish; }

new_repo rules
printf '## Explore\n' > "$SRC/cdd-plan.md"
rules 'Bash(one *)' 'Bash(two *)'
R1="$SHA"
RULES_SRC="$SRC"
ext "$P" $'y\n' add "acme/rules@$R1"
[[ ! -e "$S" ]] || fail "add changed the settings"
BEFORE='{"zeta": 1, "permissions": {"deny": ["Read(x)"], "allow": ["Bash(two *)", "Bash(own)"]}, "alpha": {"b": 1, "a": 2}}'
mkdir "$HOME/.claude"
printf '%s\n' "$BEFORE" > "$S"
chmod 640 "$S"
for answer in $'n\n' ''; do
  ext "$P" "$answer" enable rules
  (( RC == 0 )) || fail "enable without a yes to the rules exited $RC: $OUT"
  settings_are "$BEFORE" "enable without a yes (answer: '$answer') changed the settings"
  [[ ! -e "$RECORD" ]] || fail "enable without a yes recorded a rule"
  has "To be asked again: cdd-extensions enable rules" "enable did not say how to be asked again"
  order_is personal "rules" "a no to the rules left the package off"
  ext "$P" "" disable rules
done
ext "$P" $'y\n' enable rules
(( RC == 0 )) || fail "enable with a yes exited $RC: $OUT"
has "  Bash(one *)" "enable did not list the missing rule"
hasnt "Bash(two *)" "enable listed a rule the user has"
has "every project" "enable did not say where the rules apply"
[[ "$(jq -c . "$S")" == '{"zeta":1,"permissions":{"deny":["Read(x)"],"allow":["Bash(two *)","Bash(own)","Bash(one *)"]},"alpha":{"b":1,"a":2}}' ]] \
  || fail "enable changed more than the allowed rules, or their order: $(cat "$S")"
[[ "$(find "$S" -perm 640)" == "$S" ]] || fail "enable changed the mode of the settings"
[[ "$(cat "$RECORD")" == "Bash(one *)" ]] || fail "the record is not the one rule added: $(cat "$RECORD")"
[[ "$(ls -A "$HOME/.claude")" == settings.json ]] || fail "enable left temporary files: $(ls -A "$HOME/.claude")"
ext "$P" "" enable rules
hasnt "Add them?" "enable asked about rules the user already has"
ext "$P" "" disable rules
has "taken back by: cdd-extensions remove rules" "disable did not say the rules stay"
allowed_are "Bash(two *) Bash(own) Bash(one *) " "disable changed the rules"
ext "$P" "" import rules
has "  Bash(one *)" "import did not print the rules"
allowed_are "Bash(two *) Bash(own) Bash(one *) " "import changed the settings"
rm -r "$P/.cdd/extensions/rules"
pass "enable asks about the rules the user lacks, and only a yes adds them; disable and import change no settings"

# update: on nowhere, then on in one project.
SRC="$RULES_SRC"
rules 'Bash(two *)' 'Bash(three *)'
ext "$P" $'y\n' update rules
(( RC == 0 )) || fail "update exited $RC: $OUT"
has "  new      Bash(three *)" "update did not mark a new rule"
has "  dropped  Bash(one *)" "update did not list a dropped rule"
hasnt "Add them?" "update asked about rules of a package that is on nowhere"
allowed_are "Bash(two *) Bash(own) " "update did not take back exactly the dropped rule"
[[ ! -e "$RECORD" ]] || fail "update kept a record of a rule it took back: $(cat "$RECORD")"
ext "$WORK/other" $'n\n' enable rules
has "  Bash(three *)" "enable did not ask about the updated rules"
rules 'Bash(two *)' 'Bash(three *)' 'Bash(four *)'
ext "$P" $'y\ny\n' update rules
(( RC == 0 )) || fail "update with new rules exited $RC: $OUT"
allowed_are "Bash(two *) Bash(own) Bash(four *) " "update did not add exactly the new rule, or raised a declined one"
pass "update asks about new rules only where the package is on, and takes back the ones it dropped"

# remove: a rule another package declares stays until that one goes too.
new_repo sharer
printf '## Explore\n' > "$SRC/cdd-plan.md"
rules 'Bash(four *)'
ext "$P" $'y\n' add "acme/sharer@$SHA"
ext "$P" "" remove rules
(( RC == 0 )) || fail "remove exited $RC: $OUT"
allowed_are "Bash(two *) Bash(own) Bash(four *) " "remove took back a rule another package declares, or one of the user's"
ext "$P" "" remove sharer
allowed_are "Bash(two *) Bash(own) " "remove did not take back the last package's rule"
has "  Bash(four *)" "remove did not name the rule it took back"
hasnt "CLAUDE_CONFIG_DIR" "a normal take-back reported a rule as missing"
[[ ! -e "$RECORD" ]] || fail "remove left a record: $(cat "$RECORD")"
rm -r "$HOME/.claude"
ext "$P" $'y\n' add "acme/rules@$R1"
ext "$P" "" remove rules
[[ ! -e "$HOME/.claude" ]] || fail "remove created settings with nothing to take back"
pass "remove takes back only rules cdd-extensions added and no installed package declares"

# The settings file itself: missing, a symlink, unusable, elsewhere.
ext "$P" $'y\n' add "acme/rules@$R1"
ext "$P" $'y\n' enable rules
[[ "$(jq -c . "$S")" == '{"permissions":{"allow":["Bash(one *)","Bash(two *)"]}}' ]] || fail "enable did not create the settings: $OUT"
ext "$P" "" remove rules
mkdir "$WORK/dot"
printf '{"permissions": {}}\n' > "$WORK/dot/real.json"
ln -sf ../../dot/real.json "$S"
ext "$P" $'y\n' add "acme/rules@$R1"
ext "$P" $'y\n' enable rules --global
[[ -L "$S" ]] || fail "enable replaced the user's symlink"
[[ "$(jq -c . "$WORK/dot/real.json")" == '{"permissions":{"allow":["Bash(one *)","Bash(two *)"]}}' ]] || fail "enable did not write through the symlink: $OUT"
ext "$P" "" remove rules
rm "$S"
ext "$P" $'y\n' add "acme/rules@$R1"
for bad in '{"permissions": {' '[]' '' '{"permissions": []}' '{"permissions": {"allow": "Bash"}}'; do
  printf '%s\n' "$bad" > "$S"
  ext "$P" $'y\n' enable rules
  (( RC == 1 )) || fail "enable with the settings '$bad' exited $RC: $OUT"
  settings_are "$bad" "enable changed the unusable settings '$bad'"
  has "  Bash(one *)" "enable did not print the rules to add by hand"
  [[ -L "$EXTS/projects/proj/rules" && ! -e "$RECORD" ]] || fail "unusable settings: the package should be on and nothing recorded"
done
rm "$S"; mkdir "$S"
ext "$P" $'y\n' enable rules
[[ $RC -eq 1 && ! -e "$RECORD" ]] || fail "enable with a folder for settings exited $RC: $OUT"
rmdir "$S" "$HOME/.claude"
echo > "$HOME/.claude"   # no folder can be made here, so the write itself fails
ext "$P" $'y\n' enable rules
[[ $RC -eq 1 && ! -e "$RECORD" ]] || fail "a failed write left a record, or exited 0 ($RC): $OUT"
has "  Bash(one *)" "a failed write did not print the rules to add by hand"
rm "$HOME/.claude"
CLAUDE_CONFIG_DIR="$WORK/config" ext "$P" $'y\n' enable rules
[[ -f "$WORK/config/settings.json" && ! -e "$S" ]] || fail "CLAUDE_CONFIG_DIR was not followed: $OUT"
CLAUDE_CONFIG_DIR="$WORK/config" ext "$P" "" remove rules
[[ "$(jq -c . "$WORK/config/settings.json")" == '{"permissions":{"allow":[]}}' ]] || fail "remove did not follow CLAUDE_CONFIG_DIR: $OUT"
# Added under one config folder, taken back under another.
ext "$P" $'y\n' add "acme/rules@$R1"
CLAUDE_CONFIG_DIR="$WORK/config" ext "$P" $'y\n' enable rules
before="$(cat "$WORK/config/settings.json")"
[[ "$before" == *"Bash(one *)"* ]] || fail "setup: the rule was not added: $OUT"
CLAUDE_CONFIG_DIR="$WORK/config2" ext "$P" "" remove rules
(( RC == 0 )) || fail "remove under another config folder exited $RC: $OUT"
has "  Bash(one *)" "remove did not name a rule missing from the current settings"
has "$WORK/config2/settings.json" "remove did not name the settings it looked in"
has "CLAUDE_CONFIG_DIR" "remove did not say where the rule may still be"
[[ ! -e "$RECORD" ]] || fail "remove kept the record of a rule it reported missing: $(cat "$RECORD")"
[[ "$(cat "$WORK/config/settings.json")" == "$before" ]] || fail "remove changed the other config folder's settings"
[[ ! -e "$WORK/config2" ]] || fail "remove created settings in the current config folder"
pass "the settings are created, written through a symlink, or left alone with the rules printed"

# A take-back that fails is finished by the same command, once the settings are repaired.
for verb in remove update; do
  ext "$P" $'y\n' add "acme/rules@$R1"
  ext "$P" $'y\n' enable rules
  good="$(cat "$S")"
  echo '{' > "$S"
  ext "$P" $'y\n' "$verb" rules
  (( RC == 1 )) || fail "$verb with unusable settings exited $RC: $OUT"
  has "  Bash(one *)" "$verb did not name the rules left behind"
  settings_are '{' "$verb changed unusable settings"
  grep -qxF "Bash(one *)" "$RECORD" || fail "$verb dropped the record of a rule it did not take back"
  if [[ $verb == remove ]]; then
    installed rules && fail "unusable settings stopped remove"
  else
    [[ "$(cat "$PKGS/rules/.cdd-source")" != *"@$R1" ]] || fail "unusable settings stopped update: $OUT"
  fi
  printf '%s\n' "$good" > "$S"
  ext "$P" "" "$verb" rules
  (( RC == 0 )) || fail "$verb again exited $RC: $OUT"
  jq -e '.permissions.allow | index("Bash(one *)") == null' "$S" >/dev/null || fail "$verb again did not take the rule back: $(cat "$S")"
done
pass "a take-back that fails keeps the record, and the same command finishes it"

echo "all extension checks passed"
