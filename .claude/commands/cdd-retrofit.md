Install CDD into an existing project, or upgrade a project already running CDD, at the path given as argument: `/cdd-retrofit <target-path>`.

Run from a CDD-repo session (it needs this repo's `template/`, `tools/bootstrap-cdd-project.sh` and git history). The mode, **install** or **upgrade**, is detected from the target. The template ships no copy of this command (process doc Section 2.7).

**Checkpoint discipline:** every write lands on a dedicated branch, and the PR from it is the review; no project file is overwritten silently. Each write is applied, applied and flagged, or asked (section 2.7; ADR 0047). Settle the identifiers (name/dir) before rendering anything: confirmed in install mode (section 3.1), recovered and stated in upgrade mode (section 4.2).

Target path: `$ARGUMENTS`

## 1. Resolve and validate the target

Resolve the argument to an absolute path. It must exist and be a directory; otherwise stop and report.

Check the target's git state:

```bash
git -C <target> rev-parse --is-inside-work-tree 2>/dev/null
git -C <target> rev-parse --verify --quiet 'HEAD^{commit}'
git -C <target> status --porcelain 2>/dev/null
```

- Not a git repo → stop: say to run `git init` in the target and commit its files, then rerun.
- No commit (the second command fails) → stop: say to make a first commit in the target, then rerun.
- A **dirty working tree does not block**: section 2.5 works in a fresh worktree from HEAD. But the upgrade comparison cannot see uncommitted edits to files the template ships (the two sets in section 4.4): if `git status --porcelain` shows any, tell the user to commit them first or they won't be considered, and let them decide whether to proceed.

If `<target>/.gitignore` ignores any path the retrofit will write (`.claude/`, `doc/`, `tools/`), warn that the commit (sections 3.4 / 4.7) won't include those writes, and repeat it in the final summary.

## 2. Detect the mode

Probe for CDD scaffolding in the target:

```bash
ls <target>/.claude/commands/cdd-next-step.md <target>/doc/knowledge_base/roadmap.md 2>/dev/null
```

- Either file present → **upgrade mode** (section 4). Check its baseline marker against section 4.1 now: an unusable one stops the run here, before section 2.5 creates anything.
- Neither present → **install mode** (section 3).

Name the detected mode in one line before proceeding, and let the user override it if it is wrong (e.g. a half-finished previous install).

## 2.5 Create the isolated worktree

Create a worktree beside the target, on a dedicated branch, **before** rendering or copying anything; every write in sections 3 and 4 goes into it, `$WT` below.

Derive the branch and path (`tools/cdd-worktree.sh`'s conventions):

```bash
BRANCH=cdd-retrofit
WT="$(dirname "<target>")/$(basename "<target>")-$BRANCH"
REPO_NAME="$(basename "$(dirname "$(git -C <target> rev-parse --path-format=absolute --git-common-dir)")")"
BASE="$(git -C <target> symbolic-ref --quiet --short HEAD)"   # the branch the worktree is cut from
```

`REPO_NAME` names the target's handoff directory, `~/.cdd/handoffs/$REPO_NAME/`; `BASE` becomes the task record's base branch (section 2.8). A detached HEAD leaves `BASE` empty: say in one line that the record carries no base and later sessions fall back to the default branch.

- **Collision:** if `$BRANCH` already exists (`git -C <target> rev-parse --verify --quiet "$BRANCH"`), `$WT` already exists, or `~/.cdd/handoffs/$REPO_NAME/$BRANCH.md` or `.state.json` exists, append a numeric suffix (`cdd-retrofit-2`, `-3`, …) until all are free, or ask the user for a name. Never reuse or clobber an existing branch, worktree or task record.
- **Create it** from the target's HEAD:

  ```bash
  git -C <target> worktree add -b "$BRANCH" "$WT"
  ```

  On success, also read the project's current files from `$WT`. If it fails, stop and quote git's error.

## 2.6 Capability bindings

Both modes offer a `.cdd/tracker` / `.cdd/code-host` binding to a shipped adapter (process doc Section 2.16), for each capability the project does not already bind. In upgrade mode, also detect for each capability already bound, proposing nothing: section 4.4 compares the result with the bound backend. Detect the backends and show the evidence with each proposal:

```bash
git -C <target> remote get-url origin 2>/dev/null
git -C <target> log -n 500 --format='%D %s %b'
```

- **Origin host** containing `github` → propose GitHub for both. Containing `gitlab` → propose GitLab for both, deriving `--gitlab-url https://<host>` and `--gitlab-project <path>` from the remote (`git@host:grp/proj.git`, `ssh://git@host[:port]/grp/proj.git`, `https://host/grp/proj.git`: strip `.git`, drop an SSH port; for an `http(s)` remote ask whether a leading path segment is the instance's sub-path root rather than a group). Never ask for a credential: the user sets `GITLAB_TOKEN` in their own shell. Another host → ask which backend it is (it may be a self-managed GitLab); for a backend CDD ships no adapter for (Bitbucket, …) say in one line that no binding is written and the commands needing it skip. No origin → ask, as `/cdd-bootstrap` does.
- **Jira** → a key prefix recurring in branch names or commit subjects (`ABC-123`, several distinct numbers, not look-alikes like `UTF-8`) proposes the Jira tracker with that key; take the site from any `atlassian.net` URL, otherwise ask. Never ask for a credential: the user sets `JIRA_EMAIL` and `JIRA_API_TOKEN` in their own shell.

Approve each binding as its own file, render it with the matching flags on the section 3.2 / 4.3 render (never hand-write one), and never overwrite an existing `.cdd/<capability>` with a new binding. A new GitLab binding beside an existing GitLab shim takes that shim's recovered coordinates (section 4.3), not re-derived ones.

## 2.7 Apply, flag or ask

Sort every proposed write into one of three outcomes; sections 3 and 4 say which.

- **Batch** — routine: write it, then count it in chat and list it in the commit body and handoff.
- **Judgement call** — not routine, but one option is clearly best: write it, and record one line, `<path>: <what was done> — <why>`. The lines go in the section 5 summary, the commit body (sections 3.4 / 4.7) and the handoff (section 2.8).
- **Ask** — write nothing for the item until the user answers.

**Classify first, write nothing.** Sort everything before touching `$WT`. Two answers are taken before classification: the section 2.6 bindings, and a template rename with both paths present (section 4.4). Then write the batch and the judgement calls into `$WT`, any `git mv` first; print the batch as counts per kind; and ask the rest.

**The batch list**, for the commit body (sections 3.4 / 4.7) and the handoff (section 2.8), has one line per entry — the path and its kind:

- install mode: `new`, `new (filled: <fields>)`, `settings union`, `badge`;
- upgrade mode: `rename`, `upgrade`, `new`, `new (filled: <fields>)`, `auto-merged`, `no-op: <why>`, `badge`; for `CLAUDE.md`'s CDD sections (section 4.4), one line `sections: <heading> (<kind>), …`, each kind `upgrade`, `new` or `auto-merged`.

Group the `auto-merged` entries apart from the rest. A `no-op` entry writes nothing (section 4.4) but is still listed. Put any caveat (the section 3.3 `WebFetch` line, for one) on the line under its entry, and in chat under the counts too.

**Ask one item at a time:** show the diff (or both versions), propose, write into `$WT` on a yes. Ask about exactly:

- merge conflicts in a CDD-managed file or a CDD section of `CLAUDE.md` (section 4.4);
- files the project deleted, and CDD sections of `CLAUDE.md` it deleted or renamed (section 4.4);
- a template rename with both paths present (section 4.4) — already asked before classification;
- local hunks that swap in another backend — migrate into `.cdd/` (section 4.4);
- capability bindings (section 2.6) — already asked before classification;
- recoverable binding shims that are hand-edited, missing from the old render, or bound against detection (section 4.4);
- collisions with the project's own files: in install mode any but `.claude/settings.json` (section 3.3), in upgrade mode a new template file whose path the project already uses (section 4.4); in neither mode the project's own coding standard (section 4.4);
- a document that may or may not be the project's own coding standard, or which of several is (section 4.4);
- any change that would drop or weaken a step or checkpoint the project itself added or customised, **whatever outcome it would otherwise get**. CDD removing a step from a shipped command the project never touched is a routine `upgrade`;
- anything else with no clear recommendation.

Two rules for items that belong together:

- **One question, one prompt.** Ask items one answer would settle (the same template change in several files) together: the question once, then each file's diff. The user may still answer them apart.
- **A move carries its repoints.** An item that moves text lists under itself the edits elsewhere that only repoint references to it (find them with `git -C "$WT" grep` on its old location, e.g. "`/cdd-pre-pr` step 2"), and they are written with it. When the move is asked, its answer covers them: declined, they are not made. Ask it before any item for those files, which then ask only about the rest.

List whatever the template would have changed and the run leaves as it was (a declined question, a deleted file left deleted, a project-owned change not carried over), with its reason, as **behind the template**: in the commit body and handoff, "none" when empty, and in section 5 when not.

## 2.8 Leave the task record

Both modes run this after their commit (sections 3.4 / 4.7). It leaves the retrofit branch a handoff and a state record in the **target's** handoff directory, as `/cdd-next-step` does for any task.

- **Only when the commit landed.** Otherwise print one line — "no task record: the retrofit commit did not land" — and skip this section.
- **Probe the helper:**

  ```bash
  command -v cdd-state >/dev/null && cdd-state stages 2>/dev/null | grep -qx implementation_done
  ```

  On failure print one line — "no task record: `cdd-state` is missing or too old on this machine; run `./tools/cdd-worktree.sh install` in this CDD repo" — and finish normally.
- **Write the handoff first**, so the record's sync carries it: `mkdir -p ~/.cdd/handoffs/$REPO_NAME`, then `~/.cdd/handoffs/$REPO_NAME/$BRANCH.md`:

  ```markdown
  # Task: CDD retrofit (<install|upgrade>) of <PROJECT_NAME>

  ## Branch
  <$BRANCH>

  ## Roadmap reference
  None — produced by /cdd-retrofit from the CDD repo.

  ## Requirements
  1. <Mode>: the scaffolding is at CDD commit <hash>, recorded in `.claude/cdd-baseline`.
  2. <one line per file applied in the batch: path — kind>
  3. Judgement call: <one line per judgement call, as section 2.7 records it>
  4. <one line per item the user decided: path — what was done>
  5. <one line per `.cdd/<capability>` binding written>

  ## Notes
  - Built in one /cdd-retrofit session: there is no plan file.
  - Behind the template: <the section 2.7 list, or "none">.
  - <any "needs reconciliation" files and legacy-sweep action items>
  - The PR description lists every `Judgement call:` requirement verbatim under a `## Judgement calls` heading.
  ```

  With no judgement calls, omit their requirement and the last note.

  No `## Implementation prompt` and no `## Research`: the task is already built.
- **Seed and advance the record from inside the worktree**, with the session id blanked:

  ```bash
  ( cd "$WT" && CLAUDE_CODE_SESSION_ID= cdd-state seed "$BRANCH" ${BASE:+--base "$BASE"} \
             && CLAUDE_CODE_SESSION_ID= cdd-state set implementation_done )
  ```

  Write no lane marker. If the target's clone has task-ref sync on (`cdd.syncTaskRef`), both calls also push the handoff and the record to its `origin` as `refs/cdd/$BRANCH`; with no `origin`, or offline, the helper says so itself.
- **Check it landed:** `~/.cdd/handoffs/$REPO_NAME/$BRANCH.state.json` exists. If not (`cdd-state` exits 4 naming a missing required tool, for one), say so in one line and finish normally.

## 2.9 The README badge

Both modes add the Built with CDD badge to the target's README (process doc §7). Its line, from the CDD repo root (exactly one match expected):

```bash
grep -o '\[!\[Built with CDD\][^`]*' template/doc/knowledge_base/roadmap.md
```

The README is `README.md` at the root of `$WT`, matched case-insensitively (`find "$WT" -maxdepth 1 -iname readme.md`). It is in neither of section 4.4's sets. It classifies as:

- **No Markdown README** (none, or only `README.rst`, `README`, …) → write nothing, create none; one line saying so (install mode: the roadmap's README task carries the badge).
- **Already present** (`grep -qF 'img.shields.io/badge/Built%20with-CDD' <readme>`) → nothing, silently.
- **Removed before** (`git -C "$WT" log -S 'img.shields.io/badge/Built%20with-CDD' --oneline -- <readme>` prints anything) → nothing; one line saying the project removed it.
- **Otherwise** → batch entry `badge` (section 2.7): append the line after the last line of the README's badge row (a run of lines starting `[![` near the top); with no row, on its own line after the first `# ` heading, a blank line on each side; with no heading, at the top.

## 3. Install mode

Install the template's files only: no codebase survey, no generated architecture doc or roadmap. The template roadmap's pre-filled bootstrap phase covers those, starting from the project's first `/cdd-next-step`.

### 3.1 Confirm the two identifiers

Propose, then confirm with the user before rendering (never pick silently):

- `<PROJECT_DIR>` — basename of the target path. Must match `^[A-Za-z][A-Za-z0-9_-]*$`; if it doesn't, ask the user for a conforming value (it affects only rendered paths such as the handoff dir, not the actual directory name).
- `<PROJECT_NAME>` — propose a title-cased form of the directory name; free text.

### 3.2 Render the template into a staging directory

Use the bootstrap script's substitution; do not reimplement it:

```bash
STAGE=$(mktemp -d)
./tools/bootstrap-cdd-project.sh --stage \
  --name "<PROJECT_NAME>" --dir <PROJECT_DIR> \
  --path "$STAGE/render" \
  --tracker github --code-host github   # the bindings approved per section 2.6; omit any declined
```

The staging tree has no `.git`; it includes the baseline marker `.claude/cdd-baseline` and a `.cdd/<capability>` shim for each binding passed.

### 3.3 Copy staging → worktree

Walk every file in `$STAGE/render` and classify it (section 2.7), judging presence against `$WT`:

- **Absent in `$WT`** → batch entry `new`. Exception: a `.cdd/<capability>` binding is copied only under its own approval, and never over an existing one (section 2.6).
- **`scripts/install-deps.sh`** → fill its project block first, as section 4.4's "Added files" worked example says; it then joins the batch as `new (filled: project tools)`, or is a judgement call when the target has its own installer.
- **`.claude/settings.json` present in `$WT`** → batch entry `settings union`: merge the `permissions.allow` arrays and the `permissions.deny` arrays (each a union), and add the template's `hooks.PreToolUse` entries the project lacks, keeping its own. The merged result must still parse (`jq empty`); if it does not, ask. If the project allows `WebFetch` outright, put one line under the entry saying this pre-approves every session's fetches, not only the researcher's.
- **The coding standard** → section 4.4's "Coding standard" rule, before the other bullets; a `CLAUDE.md` collision below also proposes its row and read-before-coding line.
- **Any other file present in `$WT`** (collision — typically `CLAUDE.md`, sometimes `doc/` files) → ask:
  - `CLAUDE.md`: keep the project's existing content; propose adding the CDD pieces it lacks (the Key references table rows for `doc/`, and the Workflow section referencing `/cdd-next-step`, `/cdd-pre-pr`, `/cdd-merge-base`). Show the proposed result.
  - Anything else: show both versions and propose the merge; the user decides.
- **The project's check runner** (the one its `CLAUDE.md`, CI config or `Makefile` points at), if it lacks a `list` mode → judgement call: add one — the gate names, one per line — and a way to run one gate by name if it lacks that too. Do not register the practices gate here; the roadmap's bootstrap phase carries it.
- Never delete or move existing files.

Once every file and the README badge (section 2.9) are classified, apply section 2.7.

### 3.4 Finish

- Remove `$STAGE`.
- **Commit on the retrofit branch**, with a real message:

  ```bash
  git -C "$WT" add -A  # stage-all-ok: fresh retrofit worktree, every change in it is this run's
  git -C "$WT" commit -m "Install CDD scaffolding" -m "<short body: the batch list, what the user decided, a 'Judgement calls:' list, and the behind-the-template list>"
  ```

  With no judgement calls, omit their list.

  Never commit onto the target's existing branches.
- Leave the task record (section 2.8), then report (section 5).

## 4. Upgrade mode

Bring the CDD template's improvements into the target **without changing the behavior of the project's current workflow**: preserve local adaptations, and report general-looking ones as candidates to upstream (section 4.6).

### 4.1 Establish the baseline

Read `$WT/.claude/cdd-baseline`. It must name a commit in this CDD repo (`git cat-file -e <hash>^{commit}`): that commit is the merge base for section 4.4. Section 2 runs this check before anything is created.

There is no fallback. A marker that is missing, reads `unknown`, or names a commit this repo lacks stops the run. Say which in one line, with the fix:

- **Unknown commit:** `git fetch` in this CDD repo (the project may come from a newer commit), then rerun.
- **Missing or `unknown`:** write the CDD commit the project was bootstrapped or last upgraded from into `.claude/cdd-baseline` on the project's default branch, then rerun.

Never guess a baseline.

**Check the upgrade stops.** They are in `tools/upgrade-stops.txt`: one commit SHA per line, oldest first; skip blank lines and lines starting with `#`. A usable baseline must also be past every one (why: process doc §2.20). For each stop, oldest first, run in this CDD repo:

```bash
git merge-base --is-ancestor <stop> <baseline>
```

- Exit 0: past it.
- Exit 1: stop the run here, before anything is created, in one line naming the stop, with the route: `cdd-retrofit-at-stop <target>` from the CDD main checkout; land that PR, then rerun here.
- Any other exit: report the error and stop.

### 4.2 Recover the target's identifiers

Recover each from the project's rendered files:

- `<PROJECT_DIR>`: the `Read(~/.cdd/handoffs/<dir>/**)` entry in `$WT/.claude/settings.json`, cross-checked against the handoff path in `$WT/.claude/commands/cdd-next-step.md` (`~/.cdd/handoffs/<dir>/`) only when that file still names a literal directory (a newer one says `~/.cdd/handoffs/<repo>/`, which is no source).
- `<PROJECT_NAME>`: the title of `$WT/CLAUDE.md` (`# <name> — Claude Code Context`), cross-checked against the title of `$WT/doc/knowledge_base/roadmap.md` (`# <name> Implementation Roadmap`).

When a value is found and its sources agree, use it without waiting for confirmation, and state both in one line: "Identifiers (from the project's files): name <X>, dir <Y> — say if either is wrong." Ask only for a value that cannot be recovered, or whose sources disagree (a hand-retitled `CLAUDE.md`, say).

If the recovered `<PROJECT_DIR>` differs from the target's folder name, warn in one line that CDD keys the handoff directory on the folder name, so the project's handoff permissions point somewhere else. Warn only; do not fix it.

### 4.3 Render both template versions with the target's identifiers

First recover the flags of the project's existing bindings:

```bash
BIND=$(./tools/bootstrap-cdd-project.sh --recover-bindings "$WT")   # stderr names any shim it cannot recover
```

Current template, with `$BIND` and the new bindings approved per section 2.6:

```bash
STAGE=$(mktemp -d)
./tools/bootstrap-cdd-project.sh --stage \
  --name "<PROJECT_NAME>" --dir <PROJECT_DIR> \
  --path "$STAGE/current" \
  $BIND   # then the flags of each new binding approved per section 2.6, e.g. --code-host github
```

Old (baseline) template, from this repo's history, rendered by the current script:

```bash
OLD_TPL=$(mktemp -d)
git archive <baseline-hash> template tools | tar -x -C "$OLD_TPL"
./tools/bootstrap-cdd-project.sh --stage \
  --name "<PROJECT_NAME>" --dir <PROJECT_DIR> \
  --template-dir "$OLD_TPL/template" \
  --path "$STAGE/old"
```

When `$BIND` is non-empty, render the old shims with the baseline's own script and add them to the old render:

```bash
if "$OLD_TPL/tools/bootstrap-cdd-project.sh" --stage --name "<PROJECT_NAME>" --dir <PROJECT_DIR> \
     --path "$STAGE/old-bindings" $BIND >/dev/null; then
  mkdir -p "$STAGE/old/.cdd" && cp "$STAGE/old-bindings/.cdd/"* "$STAGE/old/.cdd/"
fi
```

If it fails, the old render has no shim (section 4.4's "file absent in old render").

### 4.4 Three-way comparison, per template file

Every file the template ships is compared, in one of two sets:

- **Project-owned** — the template files a project fills with its own content: `CLAUDE.md`, `doc/knowledge_base/roadmap.md`, `doc/knowledge_base/engineering-practices.md`, `doc/knowledge_base/project-overview.md`, `doc/knowledge_base/coding-standard.md`.
- **CDD-managed** — every other file the template ships. Today that is `.claude/commands/*.md`, `.claude/agents/*.md`, `.claude/hooks/*.sh`, `.claude/settings.json`, `.claude/cdd-helper-needs`, the four `index.md` files under `doc/`, `doc/architecture/adr/0000-template.md`, `doc/features/feature-template.md` and `scripts/practices-check.sh`, and the target's `.cdd/tracker` / `.cdd/code-host` shims, under the binding-shim rule below. A file the template adds later joins this set by default.

(The worktree helper is in neither set: it is installed per machine.)

**Template path renames.** Resolve each row below against the target *first*, then compare on the new path only.

| Old path | New path | Landed in |
| --- | --- | --- |

None yet.

- **old present, new absent** → batch entry `rename`: `git -C "$WT" mv <old> <new>`, run as the first write (section 2.7). Compare the old path's content as the new path.
- **new present, old absent** → the project already renamed it; say so and compare the new path.
- **both present** → report both and ask which to keep, before classifying anything.
- **neither present** → fall through to the table's "file absent in target" row on the new path.

**Land a rename in the template, add a row**, marked with its removal issue (process doc §2.20).

For each file, with `old` = staged old render, `current` = staged current render, `target` = the project's file **read from `$WT`** (HEAD; section 1):

| Comparison | Meaning | Action |
| --- | --- | --- |
| target == old, current != old | template evolved, project untouched | batch entry `upgrade` |
| target != old, current == old | local customization, template unchanged | preserve; assess for upstreaming (4.6) |
| target != old, current != old | both changed | three-way merge (below — as text, or as JSON for `.claude/settings.json`): clean → batch entry `auto-merged` with the merged result; conflict → ask: show both diffs and propose a merge that keeps the local intent while adopting the template improvement |
| all equal | nothing to do | skip silently |
| file absent in old render | newer than the project's baseline | add it as a new file — batch entry `new`, or a judgement call, per "Added files" below; if the target already has a file at that path, ask: show both — never write over it (its own coding standard: the rule below) |
| file absent in target | project deleted it | ask: deliberate removal (respect it) or accident (restore)? |

Merge a both-changed file without touching `$WT`:

```bash
mkdir -p "$(dirname "$STAGE/merged/<path>")"
git merge-file -p "$WT/<path>" "$STAGE/old/<path>" "$STAGE/current/<path>" > "$STAGE/merged/<path>"
```

Exit 0 means conflict-free; any other exit is conflicts or an error: ask. Ask about a conflict-free result too when a local hunk is a backend swap (migrate into `.cdd/`, below).

`.claude/settings.json` is merged as JSON instead of as text. A value only one side changed takes that side's. A list merges as a set, in the template's order: the template's entries, minus those the project removed, plus those the project added. A value both sides changed differently is a conflict:

```bash
mkdir -p "$STAGE/merged/.claude"
jq -n --slurpfile o "$STAGE/old/.claude/settings.json" \
      --slurpfile c "$STAGE/current/.claude/settings.json" \
      --slurpfile t "$WT/.claude/settings.json" '
  def m3($o; $c; $t):
    if $t == $o then $c
    elif $c == $o or $c == $t then $t
    elif ($c|type) == "object" and ($t|type) == "object" and (($o|type) == "object" or $o == null) then
      reduce (($o // {}) + $c + $t | keys_unsorted[]) as $k ({};
        m3($o[$k]; $c[$k]; $t[$k]) as $v | if $v == null then . else .[$k] = $v end)
    elif ($c|type) == "array" and ($t|type) == "array" and (($o|type) == "array" or $o == null) then
      ($o // []) as $o | ($c - ($o - $t)) + (($t - $o) - $c)
    else error("both sides changed this value differently") end;
  m3($o[0]; $c[0]; $t[0])' > "$STAGE/merged/.claude/settings.json"
```

Exit 0 is a clean merge. On any other exit (a conflict, or a file that does not parse), ask.

**Binding shims** keep the project's backend and coordinates; only their text is CDD's (ADR 0036). Target == current → skip silently. Target == old, current != old → batch `upgrade`, unless its backend differs from what section 2.6 detection proposes. A shim `--recover-bindings` could not recover → judgement call: keep it as is (it may be a project adapter). Everything else — hand-edited, absent from the old render, or a backend detection disagrees with → ask, never auto-merged: show the diff and propose the refresh keeping its backend. Shims skip the third verdict and section 4.6.

**Project-owned files** go through the same table, with two differences (`CLAUDE.md`'s CDD sections excepted — below):

- **A both-changed one never auto-merges.** It is a judgement call: carry the template's change (old → current render) into the project's version, adapted to its wording. A clean `git merge-file` result is a fair first draft; a conflict there is not by itself a reason to ask. Ask only when there is no clear way to carry the change over. Exception: a template change that touches only skeleton text the project has since replaced (a placeholder it filled, or the pre-filled bootstrap phase its roadmap no longer has) carries nothing: list it in the batch as `no-op: <why>`, or, when in doubt, as a judgement call.
- **Section 4.6 does not assess them.**

**Coding standard** (why: ADR 0030). A project has one, under any file name, linked from `CLAUDE.md`'s Coding standard row. The template's is `doc/knowledge_base/coding-standard.md`. In every mode, where the project's rule and the template's disagree, the project's stays and the section 5 summary says so; and when the project's standard is another file, every template line that names the template's file points at theirs, the Coding standard row included.

- **Install**: look for the project's own: a document setting naming, comment or style rules, linked from `CLAUDE.md`, in its docs or in `.claude/rules/`. A linter config is not one. Unsure, or several → ask which.
  - **None** → add the template's, as `new`; if another kind of document sits at its path, ask.
  - **Found** → don't add the template's. As a judgement call, add to theirs the rules it lacks, in its own wording and structure.
- **Upgrade, no starter in the old render** `TRANSITIONAL(#261)`: do as for install.
- **Any other upgrade**: put the file the row links through the table above in place of the template's path, as a project-owned file. A rule the project removed stays out. No row, or no file there → use the file at the template's path and propose the row; no file there either → the "file absent in target" row.

**CDD sections of `CLAUDE.md`.** They are `## Talking to the human`, `## Writing changes` and `## Workflow`; when the template's `CLAUDE.md` gains a CDD section, add its heading here. Only for a both-changed `CLAUDE.md`: split the old render, current render and target at `## ` heading lines outside code fences, each section running to the next heading, matched by exact heading text. Each CDD section goes through the table above as a CDD-managed file would (merge, backend-swap check, section 4.6). One in the old render whose heading the target lacks takes the "file absent in target" row; one absent from the old render is `new`, inserted after the section preceding it in the current render, or at the end if the project lacks that one. The rest of the file — title, preamble, every other section — is compared with the CDD sections removed from all three, under the project-owned rule above (ADR 0027).

**Migrate into `.cdd/` — the third verdict.** A local hunk (the "local customization" or "both changed" rows) that swaps `gh issue …` / `gh pr …` for another backend (`jira`, `acli`, `glab`, `curl …atlassian.net/…`) is a backend to bind, not a customization to keep. Check for it before a both-changed file can join the batch. Ask, a clean merge included: propose to restore the template's hunk and bind the capability instead — a shipped adapter if CDD has one (section 2.6), otherwise a project adapter written against `doc/architecture/capability-adapters.md`. If declined, preserve it like any customization.

**Added files — reconcile fill-in skeletons, don't ship them raw.** For every file you add:

- **A copy-me skeleton keeps its placeholders**: `doc/architecture/adr/0000-template.md` and `doc/features/feature-template.md` join the batch as plain `new`, never flagged for reconciliation.
- **So do CDD's commands, agents and hooks** (`.claude/`): their `<...>` tokens are instructions, not fields to fill. They join the batch as plain `new`.
- **Scan every other added file's staged render for residual `<...>` tokens.** Any that remain are fill-in content: a placeholder field or a provisional status marker.
- **If it carries any, reconcile before writing:** fill the fields you can confidently detect from the target's actual state. A file left with none joins the batch as `new (filled: <fields>)` (plain `new` if nothing needed filling); one still carrying any is added as a judgement call naming what is unfinished. Keep it light, no general reconciliation engine: `/cdd-pre-pr` is the systematic backstop. Never fabricate a value to clear a placeholder; leave it and let the summary flag it.
- **Worked example — `engineering-practices.md`.** Fill `<test command>` / `<integration test command>` / `<lint command>` / `<format check command>` / `<static analysis command>` / `<security scan command>` / `<duplicate check command>` / `<mutation test command>` / `<ci workflow / command>` from the commands you can detect (a `Makefile`/`pyproject.toml`/`package.json` test, lint or scan target, a test-runner, linter, analyser, scanner, clone-detector or mutation-tool config), and `<test path pattern>` from the test runner's config or layout (pytest `python_files`/`testpaths`, Jest `testMatch`, a `tests/` directory), and resolve each provisional status marker: **Enforced** only where the project's check runner registers a gate for the practice (gate names from the runner's `list` mode, or from its registry where it has none), written on the row's `Gates:` line (any other row drops that line); **Upheld** where something else holds it on every change, named in the row (CI judged by a `.github/workflows/*.yml`); **Expected** otherwise (ADR 0028); test protection is **Upheld** (by the test-guard hook) once its paths are filled, **Expected** otherwise. Apply the same shape to any other added fill-in doc.
- **Upgrade — `engineering-practices.md`.** When the merged contract carries the three-marker preamble but the project's rows predate it, re-mark each row the same way against the project's runner, as a judgement call. A row the merge brings that the project's contract lacked (e.g. static analysis & security scanning, duplicate-block check, test protection, mutation testing) arrives with its provisional marker: resolve it the same way, or drop it with a recorded reason, as a judgement call — left unresolved, the project's `practices` gate fails on it.
- **Worked example — `scripts/install-deps.sh`.** Fill its project block with one `"command|apt package|brew package|manual hint"` entry per bound adapter's tool, from the bindings approved in section 2.6 (GitHub → `gh`; Jira or GitLab → `curl`), and per tool of the toolchain you detect in the target (`package.json` → `node`/`npm`, `pyproject.toml` or `requirements.txt` → `python3`, `Cargo.toml` → `cargo`, `go.mod` → `go`, `CMakeLists.txt` → `cmake`, a `Makefile` → `make`, …); `-` in a package column the manager does not offer. Remove the `<project tools …>` placeholder line and keep both markers. Where the project needs a specific tool version or an environment kept in sync, also define `project_check` and `project_install` in the block (contract: the script's header). Never invent a package name: leave such a tool out and flag it in the summary. If the target already has its own installer (`script/bootstrap`, a `Brewfile`, a `Makefile` `deps` target, …), add CDD's script beside it, as a judgement call.
- **Upgrade — `scripts/install-deps.sh`.** Everything inside the project block is the project's, `project_check` and `project_install` included: keep it. Where the project added its own `project_ready` outside the block, keep only the target's copy and its calls, as a judgement call; check for a second definition after a clean merge too.
- Flag anything left unreconciled in the section 5 summary.

Once every file and the README badge (section 2.9) are classified, apply section 2.7.

### 4.5 Legacy-token sweep

Find anything section 4.4 did **not** migrate that still names a pre-migration path or command, in every tracked text file, not just `*.md`: project-owned scripts included.

**The step is permanent; its rows are not.** Land a rename or a path migration in CDD, add a row, marked with its removal issue (process doc §2.20). Do not build version negotiation here (process doc §6).

| Legacy token | Migrated to | Landed in |
| --- | --- | --- |

None yet.

**With no rows, skip the sweep.**

**Sweep.** One pattern per row, over tracked files only: `git -C "$WT" grep -nI -F -e '<token>'`, or `-E` with explicit boundaries where the token could match ordinary text. Keep each pattern narrow.

**Classify every hit and report it, acted on or not.** **Actionable** (a live reference a project-owned script, doc or `.claude/settings.json` actually follows) → patch it, as a judgement call. **Historical** (a changelog, ADR or roadmap line *recording* the old name rather than using it) → report it, change nothing, let the human judge. **Surviving in a CDD-managed file** → say plainly that this is a defect in this command (4.4 should have migrated it), not in the project.

### 4.6 Upstream candidates

For each preserved local customization in a CDD-managed file — including the local hunks an `auto-merged` file kept — judge whether it is project-specific (mentions the project's name/slug/domain, encodes its build commands) or **general** (a workflow improvement any CDD project would want). Report the general ones at the end (file, hunk, why it looks upstreamable) as candidates to port into `template/` (and the process doc) via a normal CDD task in this repo. A general one that reaches a backend CDD ships no adapter for (typically a declined "migrate into `.cdd/`" hunk) is instead a candidate to **propose as a new shipped adapter**, not a prompt change. Apply nothing to the CDD repo in this session.

### 4.7 Update the marker and commit

After all changes are applied, write the marker into the worktree (from the CDD repo root):

```bash
git rev-parse HEAD > "$WT/.claude/cdd-baseline"
```

Then **commit on the retrofit branch**, as one call from the CDD repo root, so the short hash is the CDD repo's:

```bash
CDD_SHORT="$(git rev-parse --short HEAD)"
git -C "$WT" add -A  # stage-all-ok: fresh retrofit worktree, every change in it is this run's
git -C "$WT" commit -m "Upgrade CDD scaffolding to $CDD_SHORT" -m "<short body: the batch list, what the user decided, each preserved local customization with what it changes, a 'Judgement calls:' list, and the behind-the-template list>"
```

With no judgement calls, omit their list.

Never commit onto the target's existing branches. Then leave the task record (section 2.8), and clean up `$STAGE` and `$OLD_TPL`.

## 5. Summary

Print a closing report, following "Talking to the human" in `CLAUDE.md`. It gives the worktree path (`$WT`) and, where they apply, one line each, even past the cap (ADR 0050):

- every judgement call, as section 2.7 records it;
- every file behind the template, with its reason;
- every added file that still holds `<...>` placeholders or provisional status markers, for the user to finish;
- each capability binding missing or declined, the environment variables a bound backend needs, and, if `~/.cdd/tools/adapters/<capability>/<backend>.sh` is missing on this machine, that the capability stops until `./tools/cdd-worktree.sh install` runs in the CDD repo;
- each rule where the project's own coding standard and the template's disagree (section 4.4);
- tools left out of `scripts/install-deps.sh` for want of a package name;
- each upstream candidate (section 4.6), with its destination;
- every legacy-sweep hit (section 4.5), patched or left alone;
- the gitignore warnings from section 1;
- a missing task record, with its reason (section 2.8). The PR description must then carry the judgement calls by hand, as it must whenever the PR is opened by hand.

End with:

```
Next: cd <$WT>, open a new session and run /cdd-pre-pr
```

Above it, one line for later: once merged, run `cdd-worktree-done` from `$WT`, with a checkout of the project on its default branch; in install mode, then `/cdd-next-step` in the project. If the helpers are missing on this machine, say to run `./tools/cdd-worktree.sh install` in the CDD repo first.
