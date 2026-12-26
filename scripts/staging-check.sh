#!/usr/bin/env bash
# Gate commands stage by name: no `git add -A`, `--all` or `.` in a command's or agent's
# shell blocks (process doc §2.11 rule 1; issue #139; doc/architecture/overview.md).
#
# Scope: every `.md` under `.claude/commands/` and `.claude/agents/`, here and in `template/`.
# Not `scripts/` or `tools/`: their sandbox repos legitimately stage everything.
#
# Only lines inside fenced code blocks, indented or not, are scanned: a fence is what a
# session runs, and the rule itself is written in prose, which must pass.
#
# Exemption: a command that stages a tree it just created carries a trailing
# `# stage-all-ok: <reason>` on that line; a bare marker is still reported.
#
# Known limits: an instruction outside a fence, `git commit -a`, and a staging command built
# from variables are not seen.
#
# The scan proves itself before every run (self_check), so a rotted pattern cannot report
# "clean".
#
# Usage: scripts/staging-check.sh   (no arguments; no side effects)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# `git [opts] add -A|--all|.`, ended by whitespace, a shell separator or end of line, so
# `git -C dir add --all` and `git add -A && …` match but `git add ./foo` does not.
STAGE_ALL_RE='git[[:space:]]([^;&|]*[[:space:]])?add[[:space:]]+(-A|--all|\.)([[:space:];&|)]|$)'
EXEMPT_RE='# stage-all-ok:[[:space:]]*[^[:space:]]'

# fenced_lines <file>: print "<line-no>:<text>" for every line inside a fenced code block.
fenced_lines() {
  LC_ALL=C awk '
    /^[ \t]*```/ { in_fence = !in_fence; next }
    in_fence     { print NR ":" $0 }
  ' "$1"
}

# scan_file <file>: print one finding per hit, return 1 if there was any. The self-check below
# goes through it too.
scan_file() {
  local f="$1" hit lineno text found=0
  while IFS= read -r hit; do
    lineno="${hit%%:*}"
    text="${hit#*:}"
    [[ "$text" =~ $STAGE_ALL_RE ]] || continue
    [[ "$text" =~ $EXEMPT_RE ]] && continue
    printf '%s:%s: %s\n' "$f" "$lineno" "${text#"${text%%[![:space:]]*}"}"
    found=1
  done < <(fenced_lines "$f")
  return "$found"
}

self_check_fail() {
  echo "staging check: SELF-CHECK FAILED — $*" >&2
  exit 1
}

# Expected hits: 4 (git add -A), 5 (-C dir add --all), 6 (add .), 14 (indented fence inside
# a list item), 18 (bare marker). Not hits: 1 (prose), 7 (a named file), 8 (a ./path),
# 17 (a reasoned marker), 20 (prose after the fence closes).
self_check() {
  local fixture out
  fixture="$(mktemp)"
  # shellcheck disable=SC2064  # expand now: $fixture is local
  trap "rm -f '$fixture'" EXIT
  cat > "$fixture" <<'EOF'
Commit only the files you changed; never `git add -A`.

```bash
git add -A
git -C "$d" add --all
git add .
git add README.md
git add ./src/main.c
```

- A list item:

  ```bash
  git add -A && git commit -m x
  ```
```bash
git init && git add -A # stage-all-ok: fresh repo
git add -A # stage-all-ok:
```
git add -A
EOF
  out="$(scan_file "$fixture" | cut -d: -f2 | tr '\n' ' ' || true)"
  [[ "$out" == "4 5 6 14 18 " ]] \
    || self_check_fail "expected findings on fixture lines 4 5 6 14 18, got: '${out:-none}'"
  rm -f "$fixture"
  trap - EXIT
}

self_check

shopt -s nullglob
FILES=(.claude/commands/*.md .claude/agents/*.md template/.claude/commands/*.md template/.claude/agents/*.md)
shopt -u nullglob
if [[ ${#FILES[@]} -eq 0 ]]; then
  echo "staging check: no command or agent files found — wrong directory?" >&2
  exit 1
fi

status=0
for f in "${FILES[@]}"; do
  scan_file "$f" || status=1
done

if [[ $status -ne 0 ]]; then
  echo "staging check: stage the session's own files by path (process doc §2.11 rule 1);" \
    "a line staging a tree the command just created carries a trailing '# stage-all-ok: <reason>'" >&2
  exit 1
fi
echo "staging check: ${#FILES[@]} file(s) clean"
