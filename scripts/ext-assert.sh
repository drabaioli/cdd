#!/usr/bin/env bash
# Contract for `cdd-extensions`, command extensions and packages of them (process doc §2.19,
# ADR 0051), offline: what `add` refuses, that content and findings come before the question and
# nothing happens without a yes, `update`, the switches, the order, import, and what `files`
# tells a command to follow and to report.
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
pass "add refuses moving refs, unreachable commits and anything it could not show in full, leaving nothing"

# --- 2. what is shown, and the question -------------------------------------------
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
has 'Draw it.<U+200B> See' "a zero-width space was not revealed"
has 'A<U+3164>B' "a character that renders blank was not revealed"
has 'Café' "ordinary non-ASCII text was altered"
has "UNREFERENCED-FILE" "a file no command names was not shown"
has "=== .gitattributes" "the package's .gitattributes was not shown"
has "Hidden characters, shown above as <U+...>: 2" "no count of hidden characters"
has "advice only" "the review is not labelled as advice"
content_at="$(line_of UNREFERENCED-FILE)"
finding_at="$(line_of STUB-FINDING)"
question_at="$(line_of "Install diagram at $V1?")"
[[ -n "$content_at" && -n "$finding_at" && -n "$question_at" ]] || fail "content, findings or question missing: $OUT"
(( content_at < finding_at && finding_at < question_at )) || fail "expected content, findings, question in that order: $OUT"
installed diagram || fail "a yes did not install the package as 'diagram'"
[[ "$(cat "$PKGS/diagram/.cdd-source")" == "acme/cdd-ext-diagram@$V1" ]] || fail "wrong .cdd-source: $(cat "$PKGS/diagram/.cdd-source")"
cmp -s "$SRC/cdd-plan.md" "$PKGS/diagram/cdd-plan.md" || fail "the installed file differs from the published one"
[[ "$(ls -A "$PKGS")" == diagram ]] || fail "add left temporary files: $(ls -A "$PKGS")"
ext "$WORK/plain" $'y\n' add "acme/cdd-ext-diagram@$V1"
(( RC != 0 )) || fail "add of an installed package was accepted"
has "cdd-extensions update diagram" "add of an installed package did not point at update"
pass "add shows every file and hidden character, then the findings, then asks; only a yes installs"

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
for t in git jq dirname basename cksum sed awk sort mktemp mkdir rm mv chmod cat cmp find diff head ln; do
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
has "+ADDED-LINE" "update did not show an added line as a diff"
has "-UNREFERENCED-FILE" "update did not show a removed file as a diff"
grep -qF -- "+ADDED-LINE" "$STUB_LOG.stdin" || fail "the reviewer did not get the diff"
grep -qx "=== cdd-plan.md" "$STUB_LOG.stdin" || fail "the reviewer did not get the new content whole"
[[ "$(cat "$PKGS/diagram/.cdd-source")" == *"@$V1" && -f "$PKGS/diagram/diagram.md" ]] || fail "update changed the install without a yes"
ext "$WORK/plain" $'y\n' update diagram
(( RC == 0 )) || fail "update with a yes exited $RC: $OUT"
[[ "$(cat "$PKGS/diagram/.cdd-source")" == *"@$V2" && ! -e "$PKGS/diagram/diagram.md" ]] || fail "update did not install the new version"
ext "$WORK/plain" $'y\n' update diagram "$V1"
[[ "$(cat "$PKGS/diagram/.cdd-source")" == *"@$V1" ]] || fail "update to a named commit did not install it: $OUT"
[[ "$(cd "$PKGS" && find . -mindepth 1 -maxdepth 1 | LC_ALL=C sort | tr '\n' ' ')" == "./diagram ./good " ]] || fail "update left temporary files: $(ls -A "$PKGS")"
# The diagram package's unchanged cdd-plan.md has hidden characters; the diff shows none.
git -C "$SRC" checkout -q "$V1" -- .
publish
echo "PLAIN-LINE" >> "$SRC/diagram.md"
publish
ext "$WORK/plain" $'y\n' update diagram "$(git -C "$SRC" rev-parse HEAD~1)"
ext "$WORK/plain" $'n\n' update diagram
has "+PLAIN-LINE" "update did not show the changed file"
grep -qF "Hidden characters" <<<"$OUT" && fail "update counted hidden characters it did not show: $OUT"
printf 'AFTER-NUL\0\n' >> "$SRC/diagram.md"
publish
ext "$WORK/plain" $'n\n' update diagram
has "+AFTER-NUL<U+0>" "a NUL character hid the diff"
has "Hidden characters, shown above as <U+...>: 1" "no count of the diff's hidden characters"
ext "$WORK/plain" $'y\n' update diagram "$V1"
pass "update shows the diff, changes nothing without a yes, and pins the tip or the named commit"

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

echo "all extension checks passed"
