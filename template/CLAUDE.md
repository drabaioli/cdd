# <PROJECT_NAME> — Claude Code Context

<one-paragraph project description: what it is, what it does, what it explicitly does not do>

## Key references

| Topic                                       | Location                                      |
| ------------------------------------------- | --------------------------------------------- |
| Project overview (charter)                  | `doc/knowledge_base/project-overview.md`      |
| Documentation map                           | `doc/index.md`                                |
| System architecture, module layout & design | `doc/architecture/index.md`                   |
| Decision records (ADRs)                     | `doc/architecture/adr/` (Nygard style)        |
| Feature documentation                       | `doc/features/index.md`                       |
| Implementation roadmap                      | `doc/knowledge_base/roadmap.md`               |
| Engineering practices                       | `doc/knowledge_base/engineering-practices.md` |
| Coding standard                             | `doc/knowledge_base/coding-standard.md`       |

Each doc directory keeps an `index.md` pointer list: read the index, then load only the documents you need. **`index.md` files are pointer lists only — content belongs in named subdocuments, not in the index itself.**
**Rationale lives once.** A decision's reasoning goes in its ADR (`doc/architecture/adr/`), mechanics in code comments and `doc/architecture/`; everywhere else states the rule and points there.

**Read `doc/architecture/index.md` (and the linked docs you need) before planning any feature or structural change.**
**Read `doc/features/index.md` (and the relevant feature docs) before changing user-visible behaviour.**
Keep architecture and feature docs — and their indexes — current as part of every change.

## Critical constraints (quick reference)

<List the highest-frequency rules — the ones that bite within minutes if violated. Examples:>
<- Language version, compiler flags, allowed standard library subsets>
<- Banned constructs (e.g. exceptions, heap allocation, recursion)>
<- Naming conventions, file extensions>
<- Required idioms (error handling type, ownership conventions)>
<- Hard limits (no global mutable state, no blocking calls in X, etc.)>

**Read `doc/knowledge_base/coding-standard.md` before writing code.** Add the project's language rules to it.

**Code review scope:** <the changed files /cdd-pre-pr reviews, when not every changed source file — e.g. only *.cpp and *.hpp; delete this line to review them all>
**Commit conventions:** <message format and trailers the sessions' commits follow — e.g. Conventional Commits; delete this line to follow the repo's recent history>

## Build & test

```bash
<check runner command>        # every gate, the same list CI runs (see below)
<check runner command> list   # the gate names, one per line
```

The individual gates the runner should call:

```bash
<build command>
<test command>
<integration test command>
<format check command>
<lint command>
<static analysis command>
<security scan command>
<duplicate check command>
<mutation test command>
scripts/practices-check.sh <check runner command>
```

`scripts/install-deps.sh` installs what the project needs, CDD's required tools included (`--check` only reports); add a tool to its project block when the project starts needing one.

Keep the runner the **single source of the gate sequence**: CI delegates to it — whole, or fanned out one job per gate over its `list` mode when gates are slow — and CDD's commands (`/cdd-pre-pr`, `/cdd-merge-base`, `/cdd-implement`, `/cdd-small-change`) run the runner named in this block, its one declaration, so a gate is never listed twice. A missing tool fails its gate, never skips it. Every runner has the `list` mode and runs one gate by name; `scripts/practices-check.sh` (CDD's, do not edit) reads that list to check `doc/knowledge_base/engineering-practices.md`.

## Talking to the human

Anything printed for the human (a digest, an assessment, a triage, a closing report, a question) is read in seconds, often by someone who has not followed the work: **short, plainly worded, and only what changes their answer**.

- **Why first.** A digest or report opens with the problem, who hits it and what changes for them, in a sentence or three.
- **Then at most 6 one-line bullets.** Always listed, even past the 6, one line each: failures, deviations from the requirements, existing tests the change alters, and what the human must decide. Nothing else goes past the cap; merge or drop the weakest point instead, but never one that would change the answer.
- **Plain.** Ordinary words, not the project's own vocabulary: "the tests that cover the parser all pass", not "the parser suite's coverage gate is green".
- **Once.** Say nothing twice: not within the digest, not in the question, not from an earlier message or a diagram.
- **The choice, not its justification**, unless it departs from what they asked or they must weigh it.
- **Silent when normal.** A check that passed, a default that held or a thing not done gets no line; nor do the file list, the internal mechanics or the log of how you got there. Where a status list is asked for, mark each item ✓ or ✗, with words only on ✗.
- **A yes is acted on.** Never ask again for what was just approved; apply a yes that comes with changes without a new approval, unless a change opens a question only they can settle. Ask related things together; ask apart what is safer or easier to decide on its own.
- **End with the question, or with one short next step.**

Correctness outranks brevity: if a point cannot be made both plainly and correctly in the space, say it correctly.

## Writing changes

Write every change in the least code, prose and structure that still delivers the best solution. Change what exists first, where the change fits its purpose; add new rather than give it a second job or make it unclear. Bloat is repeated code, abstractions nothing needs yet, handling for impossible errors, comments or docs that only restate the code, and wordy prose. This governs how a change is written, not its scope: fixing unrelated bugs or improving quality on the way is welcome.

Each rule below names a documented coding-agent mistake and its limit:

- **Duplicated helpers.** Before writing a helper, look for one with the same job to use or extend; a different job gets its own. Leave unrelated duplicates alone.
- **Hidden failures.** Don't swallow an error or fall back silently: what the code can't handle surfaces. Validate input where it enters from outside (users, files, the network, other services), and trust it after.
- **Gamed or bug-locking tests.** A test checks what the code should do: take its expected values from the requirement, not from what the code returns, and don't weaken, skip or special-case a test to make it pass. If a test or the task looks wrong, stop and say so. A test may change with behaviour that is meant to change; say which.
- **Made-up dependencies.** Before adding a package, check on its registry that it exists and is the one you mean, and that nothing the project already uses covers the need. Don't hand-roll what an established library does instead.

Language-specific rules go in the linter config and coding standard.

## Workflow

This project uses the Claude-Driven Development workflow. Every CDD session is a fresh context doing exactly one job.

- **To start a new task** (handoff session): run `/cdd-next-step` from the main worktree to produce a handoff, then run `cdd-worktree <branch>` to spin up the task worktree. `/cdd-next-step` has three front-ends: no argument picks the next roadmap item; a task prompt starts off-roadmap work (intent-driven); and an argument matching the resolved tracker's `ref_pattern` — or the `issue`/`issues` keyword sources the task from an issue (issue-driven). One or several refs may be given, optionally followed by `: <text>` to add scope; they are recorded on the task's state record (`cdd-state issue-refs`), which is the only thing carrying them forward — branch names stay plain descriptive slugs in every mode.
- **To build the task** (plan session, then implementation session): `cdd-worktree <branch>` opens a session on `/cdd-plan`, which explores, researches at the depth the handoff set (through web-only `cdd-researcher` subagents), takes plan approval, writes the plan file to `~/.cdd/handoffs/<repo>/<branch>.plan.md`, and stops without touching the repo. Then open a **fresh** `claude` in that same worktree and run `/cdd-implement`, which builds from the plan file, updates the docs, and commits locally. The manual step between them is deliberate: it is where you read or edit the plan.
- **When the task is small enough to state in one sentence** (small-change lane): `/cdd-next-step` recommends the lane and records it, and `cdd-worktree <branch>` then opens the worktree on `/cdd-small-change` instead — one session that takes its own approval of the concrete change, makes it, updates the docs, and commits. It hands back to `/cdd-plan` in the same worktree if the task turns out not to be small. Anything missing (an old helper, no marker) falls back to the standard lane.
- **To pick up a task started on another machine** (resume): run `cdd-worktree-resume [<branch>]` from the main worktree. It recreates the worktree on the existing remote branch (no handoff needed) and `cd`s into it, then tells you what to run next based on the task's lane and stage: a small-change task not yet built resumes into `/cdd-small-change`; a task sitting at `plan_written` resumes into `/cdd-implement` (its plan rides the task ref along with the handoff and state record when task-ref sync is on: `git config cdd.syncTaskRef true`, off by default, private repos only); anything else into `/cdd-process-pr`, `/cdd-merge-base`, or `/cdd-pre-pr`. With no argument it lists resumable remote branches.
- **When main has advanced under a feature branch** (merge session): run `/cdd-merge-base` in a fresh context on the feature branch.
- **Before opening a PR** (pre-PR session): run `/cdd-pre-pr` in a fresh context to verify CI gates pass and that architecture/feature docs and the roadmap reflect the change; it auto-commits its own reconciliation edits (local, no push) and ends with the PR: one already open is pushed to without asking, once nothing is wrong, and its description corrected; otherwise an opt-in step pushes the branch and opens it, prepared by a read-only subagent (one close line per ref recorded on the state record, derived through the tracker's `issue-close-token` — none for an issue it judges the PR only partly does, which stays open; with no usable record there are no close lines, said out loud rather than guessed).
- **When a PR review leaves comments** (PR-review session): run `/cdd-process-pr` in a fresh context on the feature branch.
- **To clean up finished tasks' artifacts** (maintenance, not a session): run `cdd-worktree-gc` from the main worktree. It reaps the handoff, plan file, state record, and synced `refs/cdd/<branch>` of any task whose PR has merged, first closing the issues recorded on its state record (a partial one stays open) and linking the merged PR on each — the backstop for `cdd-worktree-done` (which closes them itself once the PR is confirmed merged) never running or its ref cleanup failing across machines. Dry-run by default; `--force` to delete.
- **To add a project step to a CDD command**: write `.cdd/extensions/<command>.md` (e.g. `.cdd/extensions/cdd-pre-pr.md`), one `##` heading per step it attaches to, named by that step's title. Never edit `.claude/commands/cdd-*.md`. An extension only adds; a deterministic pass/fail check belongs in the check runner instead. For steps only you want, put the same file in `~/.cdd/extensions/global/` or `~/.cdd/extensions/projects/<project folder>/`; it may act only outside the project. To reuse one someone shared, install an extension package: `cdd-extensions add <owner>/<repo>@<commit>` summarises it, has Claude review it and asks; then `cdd-extensions enable <name>` runs it for you alone, or `cdd-extensions import <name>` copies it into this project for the team to commit. To write one, see `doc/features/extension-packages.md` in the CDD repo.
- Keep `doc/architecture/`, `doc/features/`, and this file current as part of every change.
