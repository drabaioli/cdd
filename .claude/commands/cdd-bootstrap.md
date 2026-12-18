Scaffold a new greenfield project on the CDD workflow: `/cdd-bootstrap [<path>]` (takes an optional path to a project description written beforehand).

Run this from a CDD-repo session: it needs the CDD repo's `template/` and `bootstrap-cdd-project.sh`. It creates a *new* project; `/cdd-retrofit` adapts an *existing* one.

This is a **guided** command: walk the user through defining the project, encode the result into the initial docs and roadmap, then scaffold the project in a single bootstrap invocation. The generated project starts with a real, filled-in overview, `CLAUDE.md`, and roadmap.

The project's name, directory, and location all come out of the conversation; the target path is proposed and confirmed in step 3.

**Checkpoint discipline:** confirm the project definition (step 1), then the draft roadmap (step 2), then the two identifiers and the target location (step 3) — each before moving on. Nothing is rendered or committed until all are approved. Outward-facing actions (creating a GitHub repo, editing `~/.bashrc`) are confirmed separately and never done silently.

## 1. Guided discovery

Have a conversation to define the project. No rigid questionnaire: ask in natural batches, probe vague or one-word answers, and reflect back what you heard. Cover, at minimum:

- **What it is** — one paragraph, plain terms.
- **Goals** — why it exists; the problem it solves or outcome it produces; what success looks like.
- **What it does** — the high-level capabilities, coarse-grained.
- **What it explicitly does not do** — the non-goals. Push for these.
- **Constraints** — language/platform, hard technical limits, regulatory/business constraints, compatibility, deadlines.
- **Architecture intentions** — intended high-level shape: major components, how they relate, external boundaries, structural principles the project commits to.
- **Audience** — who consumes it (end users, other services, a team, future-you).
- **Engineering floor** — what the project commits to for tested behaviour, continuous integration, lint & format, static analysis & security scanning, duplicate-block check, test protection (which paths hold the tests), mutation testing, and dependency & toolchain hygiene (the negotiable rows of the template contract). Ask this as one batch; the answers are commitments, and most will honestly be *expected*.
- **Toolchain** — the tools the project's build, test, lint and run need (a compiler, a runtime, a package manager, …), with their apt and Homebrew package names where known. They become entries in the project's `scripts/install-deps.sh` (step 4).
- **Where issues and code review live** — the tracker (where issues live) and the code host (where pull requests are reviewed). Always ask; never assume. Offer GitHub (Issues + pull requests) as the default. The answer becomes the project's capability bindings in `.cdd/` (process doc Section 2.16), written by the bootstrap script in step 5:
  - **GitHub** — bind both to the shipped GitHub adapters.
  - **Jira for issues** — ask for the Jira site (e.g. `acme.atlassian.net`) and the project key (e.g. `ABC`) only. **Never ask for credentials**: tell the user they set `JIRA_EMAIL` and `JIRA_API_TOKEN` in their own shell. The code host is asked separately.
  - **GitLab** — for either capability or both (gitlab.com or a self-managed instance). Ask for the GitLab URL (default `gitlab.com`) and the project path (e.g. `group/project`) only. **Never ask for credentials**: tell the user they set `GITLAB_TOKEN` (a token with the `api` scope) in their own shell.
  - **Anything CDD ships no adapter for** (Bitbucket, …) — say in one line that no binding is written for it and the issue and PR features skip until one is bound; a project adapter can be written later against `doc/architecture/capability-adapters.md`.

**Starting from a project description.** The argument is `$ARGUMENTS`. Empty: run the conversation above as written. Given a path, read it; any text document is accepted, whatever its name or extension. If it does not exist, cannot be read, or is not a text document (a binary such as a PDF or a Word file), say so in one line and run the full conversation; never abort. Otherwise, present what the document says under each heading above, marking each covered, vague or missing; a heading the document does not answer is asked, never filled by inference. Ask only about the vague and missing ones, plus **Engineering floor**, **Toolchain** and **Where issues and code review live**, which are always asked (starting from whatever the document says). Confirm the rest rather than re-eliciting it.

Where the user has no firm answer, capture intent and mark the area open rather than inventing detail. This material (the document, if one was given, plus the answers) becomes the project overview (`doc/knowledge_base/project-overview.md`) and seeds `CLAUDE.md`; gaps are filled there, never in the founding document.

**Off-ramp:** if discovery reveals this isn't really a project — a single self-contained artifact, finished in essentially one sitting, used as-is by future-you — apply the shared scope-triage heuristic (`doc/features/template.md`, "Deliverable or project?") and **offer to drop to `/cdd-quick-create`** instead of scaffolding the full substrate. Surface the signals; the human decides.

**Checkpoint:** present a structured summary of the captured definition (the headings above, including the toolchain and the chosen tracker and code host). When a document was given, also ask whether to keep it unchanged as the project's founding document, **defaulting to no**: suggest yes only when it records reasoning the overview will not (why the project takes this shape, alternatives weighed), not when it only describes the project. Why: ADR 0043. Get explicit confirmation or corrections before writing anything.

## 2. Draft the initial roadmap

From the discovery, propose a thin but real roadmap: three to five phases, a handful of tasks each, every phase ending in a milestone statement. Every practice the engineering floor leaves *expected* becomes one task, phrased so closing it flips that row to *enforced* or *upheld*; mutation testing's task lands in a later phase, once there are tests for it to measure; the template's suggested infrastructure tasks (README, coding guidelines, release/versioning) cover the rest, the README task keeping its badge line verbatim (process doc §7). One set, not two.

Do **not** include the template's pre-filled "Phase 1: CDD bootstrap" survey phase; the roadmap starts at the project's real first phase.

Keep the roadmap's "Annotation conventions" and "Key principles" scaffolding from the template (adapt the principles to the project, or leave a short placeholder).

**Checkpoint:** show the drafted roadmap; the user approves or edits it. It is approved *now*: it goes into the initial scaffold commit (step 5), and there is no post-commit edit pass.

## 3. Confirm the identifiers and the target location

Propose all three; never pick silently (two-identifier model, process doc Section 2.9):

- `<PROJECT_NAME>` — the display name from discovery; free text, may contain spaces.
- `<PROJECT_DIR>` — the directory / repo slug, matching `^[A-Za-z][A-Za-z0-9_-]*$`. It is the working tree's directory name and the handoff-directory namespace.
- The target path — default `$HOME/Code/<PROJECT_DIR>`; the user may override it, but the basename should match `<PROJECT_DIR>`.

Before presenting them, check the proposed path (the bootstrap script refuses one that exists and is non-empty), and rerun it whenever the path changes at the checkpoint (an override, or a changed `<PROJECT_DIR>`):

```bash
[[ -e "<target>" && -n "$(ls -A "<target>" 2>/dev/null)" ]] && echo "exists and non-empty"
```

If it exists and is non-empty, stop and ask for a different location — `/cdd-bootstrap` is for greenfield; suggest `/cdd-retrofit` if the user meant to install CDD into an existing project. An absent path or an empty directory is fine.

**Checkpoint:** confirm `<PROJECT_NAME>`, `<PROJECT_DIR>` and the target path together before staging the overlay.

## 4. Stage the overlay

Build a staging directory that mirrors the template layout and holds the filled-in artifacts. The bootstrap script applies it over the template before substitution, so these files override the template stubs:

```bash
OVERLAY=$(mktemp -d)
mkdir -p "$OVERLAY/doc/knowledge_base" "$OVERLAY/scripts"
cp template/scripts/install-deps.sh "$OVERLAY/scripts/install-deps.sh"
```

Write, into `$OVERLAY`:

- `doc/knowledge_base/project-overview.md` — the project charter, filled from the discovery summary (the section structure ships in the template skeleton: what it is / goals / what it does / what it explicitly does not do / constraints / architecture intentions / audience).
- `doc/knowledge_base/roadmap.md` — the roadmap approved in step 2.
- `doc/knowledge_base/engineering-practices.md` — every row marked **Enforced**, **Upheld** or **Expected** from the engineering-floor answers, with no `<…>` status marker left standing; an Enforced row names, on its `Gates:` line, gate(s) the check runner below registers, and any other row drops its `Gates:` line. Documentation is upheld from day one (by `/cdd-pre-pr`); fill a command placeholder only where a command was actually chosen, never to clear the placeholder. Fill `- Test paths:` only from a test layout actually chosen, marking test protection **Upheld** then; otherwise leave its placeholder and the row **Expected**.
- `CLAUDE.md` — filled from discovery: the one-paragraph description, the critical constraints you learned (build/test commands as settled in the contract; leave unchosen ones as the template's `<...>` stubs), the check runner below declared in Build & test (its command, its `list` line and its practices-check line). Keep every other section as the template ships it, the Key references table's `project-overview.md` row included.
- `scripts/install-deps.sh` — the copy made above, with its project block filled: one `"command|apt package|brew package|manual hint"` entry per bound adapter's tool (GitHub → `gh`; Jira or GitLab → `curl`) and per toolchain tool from step 1, `-` in a package column the manager does not offer. Remove the `<project tools …>` placeholder line; keep both markers; leave everything outside the block unchanged. Never invent a package name: leave such a tool out and name it in step 7. Keep it executable (`chmod +x`).
- `scripts/check.sh` (executable) — the project's check runner, a bash script shaped like this repo's `scripts/ci.sh`: one gate registry (name, needed tool, description) as the only gate list; no argument runs every gate, not fail-fast, then a pass/fail summary; `list` prints the gate names, one per line; one or more gate names run those gates alone; a gate whose tool is missing fails, naming it. Register a `practices` gate running `scripts/practices-check.sh scripts/check.sh`, plus one gate per command the engineering floor settled (test, lint, format check, static analysis, duplicate check, …). Why: ADR 0029.
- *Only if the user chose to keep it (step 1)* `doc/knowledge_base/founding-document.md` — a byte-for-byte copy of the source, never edited: `cp "<path>" "$OVERLAY/doc/knowledge_base/founding-document.md"`. With it, `doc/knowledge_base/index.md` — copied from `template/doc/knowledge_base/index.md` with this line added to `## Contents` after the `project-overview.md` line: ``- `founding-document.md`: the project description this project was bootstrapped from, kept unchanged as the record of why it was shaped this way. Frozen at bootstrap; `project-overview.md` is the current description.`` Without a yes, stage neither.
- *Optionally* `doc/architecture/overview.md` — only if discovery produced enough concrete structural intent to be worth committing; otherwise leave the template's architecture index pointing at a doc the project writes in its first phase.

Write the identifiers as the placeholders `<PROJECT_NAME>` and `<PROJECT_DIR>` wherever they appear (the script substitutes overlaid files too), and concrete prose for everything else. Never leave either token standing in for content you meant to write.

## 5. Scaffold the project (one bootstrap invocation)

Reuse the bootstrap script — do not reimplement copying or substitution:

```bash
./tools/bootstrap-cdd-project.sh \
  --name "<PROJECT_NAME>" \
  --path "<target>" \
  --overlay "$OVERLAY" \
  --tracker github --code-host github
# add `--dir <PROJECT_DIR>` only if <PROJECT_DIR> differs from the basename of <target>
```

Pass the binding flags from step 1's answer: `--tracker github`, `--tracker jira --jira-site <site> --jira-key <KEY>` or `--tracker gitlab`, and `--code-host github` or `--code-host gitlab`; either `gitlab` adds `--gitlab-project <path>` (and `--gitlab-url <url>` for a self-managed instance), given once. Leave a flag out for a backend CDD ships no adapter for; the script refuses one.

The script copies the template, applies the overlay, substitutes the two identifiers, writes the capability bindings into `.cdd/` and the baseline marker `.claude/cdd-baseline`, runs `git init -b main`, and creates the single "Initial CDD scaffold" commit.

Then remove the overlay: `rm -rf "$OVERLAY"`.

## 6. Optional: create and push a GitHub repo

Only if the user wants it. Confirm explicitly (name, visibility) before running:

```bash
( cd "<target>" && gh repo create <PROJECT_DIR> --source . --push --private )   # or --public
```

Requires an authenticated `gh`. Skip this step entirely if the user wants to stay local.

## 7. Summary and next steps

Report:

- The identifiers used and the target path.
- What was written into the scaffold commit: project overview, roadmap (real first phase, no survey phase), `CLAUDE.md`, whether an architecture overview was included, and the founding document, if kept.
- The baseline marker value and that the "Initial CDD scaffold" commit was created.
- The GitHub repo, if one was created (step 6).
- The check runner `scripts/check.sh` and the gates it registers.
- `scripts/install-deps.sh`, with the tools its project block lists and any left out for want of a package name; suggest running it once in the new project (`scripts/install-deps.sh --check` reports without installing).
- The capability bindings written into `.cdd/` (or, per capability, the one line saying none was written and those features skip). For Jira, name `JIRA_EMAIL` and `JIRA_API_TOKEN` as the environment variables the user sets in their own shell.
- The one-time helper install (both helpers and the adapter library), if the user hasn't already run it for an earlier CDD project (offer to run it for them — confirm first, since it edits their shell config). One install serves every CDD project. It also installs the adapter library the `.cdd/` bindings run: if `~/.cdd/tools/adapters/<capability>/<backend>.sh` is missing for a bound capability, offer the same install — until it runs, that capability stops with the install command rather than falling back.

  ```bash
  ./tools/cdd-worktree.sh install
  ```

- The next command: `cd <target>`, run `claude`, and `/cdd-next-step` — it picks up the roadmap's real first phase; there is **no** codebase-survey phase to clear first.

The bootstrap script prints its own generic "fill in CLAUDE.md / look at the pre-filled roadmap" block; your summary supersedes it.
