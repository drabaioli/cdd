Scaffold a new greenfield project on the CDD workflow: `/cdd-bootstrap [<path>]` (takes an optional path to a project description written beforehand).

Run this from a CDD-repo session: it needs the CDD repo's `template/` and `bootstrap-cdd-project.sh`. It creates a *new* project; `/cdd-retrofit` adapts an *existing* one.

This is a **guided** command: define the project with the user, write the result into its overview, `CLAUDE.md` and roadmap, then scaffold it in one bootstrap invocation. Its name, directory and location come out of the conversation (step 3).

**Checkpoint discipline:** confirm the project definition (step 1), the draft roadmap (step 2), then the two identifiers and the target location (step 3), each before moving on. Render and commit nothing until all are approved. Confirm outward-facing actions (creating a remote repo, editing `~/.bashrc`) separately; never do them silently.

## 1. Guided discovery

Define the project in conversation, not as a rigid questionnaire: ask in natural batches, probe vague or one-word answers, and reflect back what you heard. Cover at least:

- **What it is** — one paragraph, plain terms.
- **Goals** — why it exists; the problem it solves or outcome it produces; what success looks like.
- **What it does** — the high-level capabilities, coarse-grained.
- **What it explicitly does not do** — the non-goals. Push for these.
- **Constraints** — language/platform, hard technical limits, regulatory/business constraints, compatibility, deadlines.
- **Architecture intentions** — intended high-level shape: major components, how they relate, external boundaries, structural principles the project commits to.
- **Audience** — who consumes it (end users, other services, a team, future-you).
- **Engineering floor** — what the project commits to for tested behaviour, continuous integration, lint & format, static analysis & security scanning, duplicate-block check, test protection (which paths hold the tests), mutation testing, and dependency & toolchain hygiene (the negotiable rows of the template contract). Ask this as one batch; the answers are commitments, and most will honestly be *expected*.
- **Toolchain** — the tools the project's build, test, lint and run need (a compiler, a runtime, a package manager, …), with their apt and Homebrew package names where known. They become entries in the project's `scripts/install-deps.sh` (step 4).
- **Where issues and code review live** — the tracker (issues) and the code host (pull requests). Always ask; never assume. Offer GitHub for both as the default. The bootstrap script writes the answer as capability bindings in `.cdd/` in step 5 (process doc Section 2.16):
  - **GitHub** — bind both to the shipped GitHub adapters.
  - **Jira for issues** — ask for the Jira site (e.g. `acme.atlassian.net`) and the project key (e.g. `ABC`) only. **Never ask for credentials**: tell the user they set `JIRA_EMAIL` and `JIRA_API_TOKEN` in their own shell. The code host is asked separately.
  - **GitLab** — for either capability or both (gitlab.com or a self-managed instance). Ask for the GitLab URL (default `gitlab.com`) and the project path (e.g. `group/project`) only. **Never ask for credentials**: tell the user they set `GITLAB_TOKEN` (a token with the `api` scope) in their own shell.
  - **Anything CDD ships no adapter for** (Bitbucket, …) — say in one line that no binding is written and the issue and PR features skip until one is; a project adapter can be written later against `doc/architecture/capability-adapters.md`.

**Starting from a project description.** The argument is `$ARGUMENTS`. Empty: run the conversation above. Given a path, read it; any text document is accepted, whatever its name or extension. If it does not exist, cannot be read, or is not text (a PDF or Word file, say), say so in one line and run the full conversation; never abort. Otherwise, present what the document says under each heading above, marking each covered, vague or missing. Ask about the vague and missing ones, never filling them by inference, and always about **Engineering floor**, **Toolchain** and **Where issues and code review live**, starting from whatever the document says. Confirm the rest rather than re-eliciting it.

Where the user has no firm answer, capture intent and mark the area open; never invent detail. The document, if given, plus the answers become the project overview (`doc/knowledge_base/project-overview.md`) and seed `CLAUDE.md`; fill gaps there, never in the founding document.

**Off-ramp:** if discovery reveals one self-contained artifact, finished in essentially one sitting and used as-is, rather than a project, apply the shared scope heuristic (`doc/features/template.md`, "Deliverable or project?") and **offer to drop to `/cdd-quick-create`**. Name the signals; the human decides.

**Checkpoint:** show the whole captured definition (the headings above, including the toolchain and the chosen tracker and code host); "Talking to the human" in `CLAUDE.md` covers only the framing around it (ADR 0050). When a document was given, also ask whether to keep it unchanged as the project's founding document, **defaulting to no**: suggest yes only when it records reasoning the overview will not (why the project takes this shape, alternatives weighed), not when it only describes the project. Why: ADR 0043. Get explicit confirmation or corrections before writing anything.

## 2. Draft the initial roadmap

Propose a thin but real roadmap: three to five phases, a handful of tasks each, every phase ending in a milestone statement. Every practice the engineering floor leaves *expected* becomes one task, phrased so closing it flips that row to *enforced* or *upheld*; mutation testing's task goes in a later phase, once there are tests to measure; the template's suggested infrastructure tasks (README, the coding standard's language rules, release/versioning) cover the rest, the README task keeping its badge line verbatim (process doc §7). One set, not two.

Do **not** include the template's pre-filled "Phase 1: CDD bootstrap" survey phase; the roadmap starts at the project's real first phase.

Keep the roadmap's "Annotation conventions" and "Key principles" scaffolding from the template (adapt the principles to the project, or leave a short placeholder).

**Checkpoint:** show the whole drafted roadmap, as in step 1; the user approves or edits it *now*: it goes into the scaffold commit (step 5), with no edit pass afterwards.

## 3. Confirm the identifiers and the target location

Propose all three; never pick silently (two-identifier model, process doc Section 2.9):

- `<PROJECT_NAME>` — the display name from discovery; free text, may contain spaces.
- `<PROJECT_DIR>` — the directory / repo slug, matching `^[A-Za-z][A-Za-z0-9_-]*$`. It names the working tree's directory and the handoff directory.
- The target path — default `$HOME/Code/<PROJECT_DIR>`; the user may override it, but the basename should match `<PROJECT_DIR>`.

Before presenting them, check the proposed path, and check again whenever it changes at the checkpoint (an override, or a changed `<PROJECT_DIR>`):

```bash
[[ -e "<target>" && -n "$(ls -A "<target>" 2>/dev/null)" ]] && echo "exists and non-empty"
```

If it exists and is non-empty, stop and ask for a different location, or suggest `/cdd-retrofit` if the user meant to install CDD into an existing project. An absent path or an empty directory is fine.

**Checkpoint:** confirm `<PROJECT_NAME>`, `<PROJECT_DIR>` and the target path together before staging the overlay.

## 4. Stage the overlay

Build a staging directory in the template's layout with the filled-in files. The bootstrap script applies it over the template before substitution:

```bash
OVERLAY=$(mktemp -d)
mkdir -p "$OVERLAY/doc/knowledge_base" "$OVERLAY/scripts"
cp template/scripts/install-deps.sh "$OVERLAY/scripts/install-deps.sh"
```

Write, into `$OVERLAY`:

- `doc/knowledge_base/project-overview.md` — filled from discovery, keeping the template skeleton's sections.
- `doc/knowledge_base/roadmap.md` — the roadmap approved in step 2.
- `doc/knowledge_base/engineering-practices.md` — every row marked **Enforced**, **Upheld** or **Expected** from the engineering-floor answers, with no `<…>` status marker left standing; an Enforced row's `Gates:` line names gate(s) the check runner below registers; any other row drops that line. Documentation is upheld from day one (by `/cdd-pre-pr`); fill a command placeholder only where a command was actually chosen, never to clear the placeholder. Fill `- Test paths:` only from a test layout actually chosen, marking test protection **Upheld** then; otherwise leave its placeholder and the row **Expected**.
- `CLAUDE.md` — filled from discovery: the one-paragraph description, the critical constraints, the build/test commands settled in the contract (leave unchosen ones as the template's `<...>` stubs), and the check runner below declared in Build & test (its command, its `list` line and its practices-check line). Keep every other section as the template ships it, the Key references table's `project-overview.md` row included.
- `scripts/install-deps.sh` — the copy made above, with its project block filled: one `"command|apt package|brew package|manual hint"` entry per bound adapter's tool (GitHub → `gh`; Jira or GitLab → `curl`) and per toolchain tool from step 1, `-` in a package column the manager does not offer. Remove the `<project tools …>` placeholder line; keep both markers; leave everything outside the block unchanged. Where the project needs a specific tool version or an environment kept in sync, also define `project_check` and `project_install` in the block (contract: the script's header). Never invent a package name: leave such a tool out and name it in step 7. Keep it executable (`chmod +x`).
- `scripts/check.sh` (executable) — the project's check runner, a bash script shaped like this repo's `scripts/ci.sh`: one gate registry (name, needed tool, description) as the only gate list; no argument runs every gate, not fail-fast, then a pass/fail summary; `list` prints the gate names, one per line; one or more gate names run those gates alone; a gate whose tool is missing fails, naming it. Register a `practices` gate running `scripts/practices-check.sh scripts/check.sh`, plus one gate per command the engineering floor settled (test, lint, format check, static analysis, duplicate check, …). Why: ADR 0029.
- *Only if the user chose to keep it (step 1)* `doc/knowledge_base/founding-document.md` — a byte-for-byte copy of the source, never edited: `cp "<path>" "$OVERLAY/doc/knowledge_base/founding-document.md"`. With it, `doc/knowledge_base/index.md` — copied from `template/doc/knowledge_base/index.md` with this line added to `## Contents` after the `project-overview.md` line: ``- `founding-document.md`: the project description this project was bootstrapped from, kept unchanged as the record of why it was shaped this way. Frozen at bootstrap; `project-overview.md` is the current description.`` Without a yes, stage neither.
- *Optionally* `doc/architecture/overview.md` — only if discovery produced enough concrete structure to be worth committing; otherwise leave the template's architecture index as it is: the project writes the doc in its first phase.

Write the identifiers as the placeholders `<PROJECT_NAME>` and `<PROJECT_DIR>` wherever they appear (the script substitutes overlaid files too), and concrete prose for everything else. Never leave either token standing in for content you meant to write.

## 5. Scaffold the project (one bootstrap invocation)

Use the bootstrap script; do not reimplement copying or substitution:

```bash
./tools/bootstrap-cdd-project.sh \
  --name "<PROJECT_NAME>" \
  --path "<target>" \
  --overlay "$OVERLAY" \
  --tracker github --code-host github
# add `--dir <PROJECT_DIR>` only if <PROJECT_DIR> differs from the basename of <target>
```

Pass the binding flags from step 1's answer: `--tracker github`, `--tracker jira --jira-site <site> --jira-key <KEY>` or `--tracker gitlab`, and `--code-host github` or `--code-host gitlab`; either `gitlab` adds `--gitlab-project <path>` (and `--gitlab-url <url>` for a self-managed instance), given once. Leave a flag out for a backend CDD ships no adapter for.

The script also writes the baseline marker `.claude/cdd-baseline`, runs `git init -b main`, and creates the single "Initial CDD scaffold" commit.

Then remove the overlay: `rm -rf "$OVERLAY"`.

## 6. Optional: create and push the remote repo

Only if the user wants it, on the code host chosen in step 1. Confirm explicitly (name, visibility) before running.

**GitHub** (requires an authenticated `gh`):

```bash
( cd "<target>" && gh repo create <PROJECT_DIR> --source . --push --private )   # or --public
```

**GitLab**: a push to a path that does not exist yet creates the project, always private ([GitLab docs](https://docs.gitlab.com/topics/git/project/)). `<host>` and `<group/project>` are step 1's answers. It requires git access to that host (an SSH key; use the HTTPS URL if the user prefers it) and permission to create projects in the group:

```bash
( cd "<target>" && git remote add origin git@<host>:<group/project>.git && git push -u origin main )
```

If the user wants it public, tell them to change the visibility in the project's settings afterwards.

For any other code host, print that the user creates the repo there and pushes `main` themselves. Skip this step if the user wants to stay local.

## 7. Summary and next steps

Print a closing report, following "Talking to the human" in `CLAUDE.md`. Name what the user must act on, where it applies:

- Tools left out of `scripts/install-deps.sh` for want of a package name.
- Environment variables to set in their own shell: `JIRA_EMAIL` and `JIRA_API_TOKEN` for Jira, `GITLAB_TOKEN` for GitLab.
- A capability with no binding, whose features skip.
- The one-time helper install, when the helpers, or `~/.cdd/tools/adapters/<capability>/<backend>.sh` for a bound capability, are missing on this machine. Offer to run it; confirm first, since it edits their shell config:

  ```bash
  ./tools/cdd-worktree.sh install
  ```

End with `Next: cd <target>, run claude, then /cdd-next-step`.

Your report supersedes the script's own generic "fill in CLAUDE.md / look at the pre-filled roadmap" block.
