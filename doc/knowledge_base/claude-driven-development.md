# Claude-Driven Development (CDD)

A human-in-the-loop workflow for building and evolving a software project together with Claude Code. The project's own files (CLAUDE.md, a roadmap, architecture/feature docs, and a small set of slash commands) act as the substrate that drives the agentic process. The substrate evolves as the project evolves, so it stays useful instead of going stale.

This document describes the philosophy, the artifacts, the lifecycle, and the rules — the workflow itself, and nothing else. The template files (`CLAUDE.md` skeleton, slash commands, doc skeletons) are derived from this document and ship alongside it. What this repo provides is described in `doc/features/`; how this repo and its tooling are built is described in `doc/architecture/`.

**Document altitude.** This document stays at the workflow level: what the artifacts, contracts, invariants, and checkpoints *are*, and why — never how a script implements them. Implementation mechanics (install wiring, shims, fallback ladders, git plumbing) belong in code comments and `doc/architecture/`; user-facing capability descriptions belong in `doc/features/`. The editing test: if a passage would have to change when a script is refactored without the workflow itself changing, it belongs next to the code — leave a one-line pointer here instead.

**Rationale lives once, at its altitude.** This document is normative: for each artifact, contract or rule it states what it is, one sentence of why, and a pointer for the rest. The reasoning behind a decision lives in its ADR (§2.3); mechanics, and the reasoning behind a mechanism no ADR records, live in code comments and `doc/architecture/`. Every other location — `CLAUDE.md`, the architecture, feature and engineering-practices docs, script comments, and this document's own other sections — carries the rule plus a pointer, never the argument again. The one exception is the template, which restates a rule where a downstream project has no process doc to point at. The convention is held structurally — few places may carry rationale — rather than by a gate: `doc/architecture/adr/0018-rationale-lives-once.md`.

## 1. Philosophy

Five commitments shape every decision in this workflow.

**The human is in the loop at every gate.** The agent never picks the next task, never approves a plan, never merges its own PR, never restructures the roadmap unilaterally. It proposes; the human disposes. The agent's value is throughput inside a clearly-scoped task and consistency in keeping docs current, not autonomous decision-making.

**Automate everything except decisions.** The positive dual of the first commitment: CDD drives toward maximal SDLC automation — implementation, verification, documentation reconciliation, merge mechanics, even the consistency checks that keep the workflow itself honest — while reserving human attention for decisions. The six checkpoints (Section 4) are where automation deliberately stops. Everywhere else, a recurring manual step is a gap: convert it into a mechanism.

**The project holds itself to engineering standards as it grows.** Sound architecture, structured documentation, tested behaviour, and a working CI gate are first-class deliverables, not afterthoughts; they serve dual duty as human reference and agent context. Documentation is the part CDD upholds directly today: the same `pre-pr` step that runs CI reconciles the docs against the code, and a change isn't done until the docs match it. The rest — that new behaviour ships with a test, that CI builds and checks the project, that dependencies and style stay honest — CDD instils by *mechanism and floor, not prescription*: it ships a written definition of what "engineering-ready" means (the engineering-practices contract, Section 2.12), asks at the pre-PR gate whether new behaviour is tested, and tracks the practices it does not yet enforce on the roadmap — while leaving the concrete tools, frameworks, and commands to the project. At code level it prescribes only a few generic rules, each aimed at a mistake coding agents are documented to make (§2.1). It raises the floor without dictating the house. This is how CDD instils engineering excellence into an adopting project without invading how it works.

**Context is the scarcest resource.** Each Claude Code session has a finite, expensive context window. The workflow is structured to keep each session's context focused on one job: choosing the next task, implementing one task, reviewing one PR, resolving one merge. Sessions hand off via files (handoffs, the roadmap, the docs) rather than by trying to share context.

**The workflow improves itself.** CDD treats its own substrate — `CLAUDE.md`, the commands, the CI and test scaffolding, the docs, the conventions — as a product under continuous revision. When a session discovers a better way to work (a constraint that should have been in `CLAUDE.md`, a check the pre-PR gate should run, a convention worth adopting), the improvement does not evaporate at session end: it is routed into the project's own roadmap or conventions as a tracked change, and an improvement general enough to help any project is surfaced as a candidate to upstream into CDD itself. Three recurring channels carry this: the improvement check in the pre-PR session (§3.6), which catches it at discovery time; the workflow-gap route in the PR-review session (§3.8), which catches what a reviewer sees from outside the session that caused it; and `/cdd-retrofit` upgrade mode, which catches it at upgrade time. A recurring friction that no artifact captures is a gap, the same way a recurring manual step is.

A non-goal: full autonomy. CDD is not an attempt to take the human out of the loop. It is a way to amplify a single developer (initially) by structuring how the agent participates.

## 2. Artifacts

CDD relies on a small set of artifacts. Each has a clear owner, a clear update rule, and a clear consumer. Concrete skeletons for the per-project artifacts ship in `template/` (see `doc/features/template.md`).

### 2.1 `CLAUDE.md` (project root)

The entry point Claude Code reads at session start. Kept thin: an index, not a knowledge dump — a one-paragraph project description, a key-references table pointing at the canonical docs, the critical constraints that bite within minutes, the build/test commands, and a workflow pointer (run `/cdd-pre-pr` before opening a PR; keep docs current). It also states how every change is written: in the least code, prose and structure that still delivers the best solution, changing what exists first where the change fits its purpose (ADR 0026), under a few generic rules, each aimed at a mistake coding agents are documented to make and each carrying its limit; language-specific rules belong in the project's linter config and coding standard (ADR 0030). Updated by the agent during `/cdd-pre-pr` when build commands or top-level constraints change. Module layout and architecture do not live here — the agent reads the repo itself; they live in `doc/architecture/` (ADR 0034).

### 2.2 The roadmap (`doc/knowledge_base/roadmap.md` or similar)

A checklist of tasks, grouped into phases, each phase ending with a milestone statement. The roadmap is simultaneously a plan, a progress log, and a context document for future sessions — the central artifact: if it drifts from reality, the workflow loses its anchor.

Three rules govern it:

1. **The handoff session never edits the roadmap file.** It records desired edits in the handoff for the implementation session to apply. It runs on main, which is protected from direct edits, so the restriction is structural, not just convention.
2. **Roadmap edits beyond ticking a checkbox require human approval.** Adding, removing, or splitting tasks; restructuring phases; reordering priorities: the agent proposes, the human approves.
3. **Every item stays terse — pending and completed alike.** An item reads like a PR title or barely more, and fits in **200 characters** including the checkbox prefix, because the roadmap is loaded by every session (ADR 0005). Tick the box; annotate only what no other artifact (commit, PR, docs) will carry — a deferred sub-item, a surprising caveat, a scope change — in one short clause after a semicolon, never a restatement of the work. Pending items are not exempt: detail that does not fit does not go on the roadmap. A pending task's scope belongs in an **issue** in the project's tracker, referenced on the line (`/cdd-next-step <ref>` sources a task straight from one); implementation-time detail belongs in the handoff. An ADR is written when a decision is *taken*, never as a store for pending scope, and there is no separate backlog document — the roadmap is the source of truth. The cap is a gate (§2.14) where the project has a check runner; this repo's is `scripts/roadmap-length-check.sh`. The bar is stated in full, with an example, under "Annotation conventions" in the roadmap itself, so the session applying an edit reads it in the file it is editing.

### 2.3 Architecture docs (`doc/architecture/`)

"What the system is now," structurally. Updated continuously by the implementation session as it changes the system, and reconciled by `/cdd-pre-pr` against the diff. These docs are load-bearing for the agent: a fresh session rebuilds its mental model from them, so if they are wrong, its plans will be wrong.

The directory is an index plus per-topic documents. **`index.md` is a pointer list only** — one link per document with a one-line summary; the content lives in the per-topic docs. A session reads the index, then loads only the documents relevant to its task — the context-economy counterpart of CLAUDE.md staying thin. An index that accumulates content defeats this selective-loading model. A top-level `doc/index.md` points at the architecture, features, and knowledge-base directories so a session can navigate the whole doc tree from one file.

Architecture decision records (ADRs, Nygard style: Title, Status, Context, Decision, Consequences) live at `doc/architecture/adr/NNNN-short-title.md` and are listed from the index. They are the one home for decision records, whatever the decision's kind — structural, design or tooling. Write a new one only for a significant decision that no existing ADR covers: one that shapes structure, an interface or the workflow, or is costly to reverse, and whose why the code and existing docs don't show. A small choice gets none. A refinement of a decision an ADR records amends that ADR in place: edit the passage it changes and add a dated note to its Status saying what changed; git keeps the old text. A significant decision that reverses or replaces all or part of an ADR gets a new ADR and a Status update on the old one (why: ADR 0026). An ADR is also the one home of its decision's reasoning: other documents state the decision and point to it.

### 2.4 Feature docs (`doc/features/`)

"What the system does," from a capability/user perspective — one doc per significant feature, created or updated by the implementation session whenever a feature changes in a user-visible way, and reconciled by `/cdd-pre-pr`. They serve human readers (what does this system do today?) and the agent (what contract must a refactor preserve?). The same index convention as architecture docs applies. New feature docs start from the copy-me skeleton `doc/features/feature-template.md` — summary, surface, behavioural contract, inputs and outputs, observable failure modes — and drop a section that has nothing to say rather than padding it.

### 2.5 Knowledge base (`doc/knowledge_base/`)

Project metadata and history: the roadmap, the project overview, coding standards, the engineering-practices contract (§2.12), and investigation notes. Decisions do not live here: they go in ADRs (§2.3). Mostly append-only — investigation notes stay as written even when a later decision overturns their conclusion.

The **project overview** (`project-overview.md`) is the exception to append-only: a living charter — what the project is, why it exists, what it does and explicitly does not do, its constraints, its architecture intentions — read first by a fresh session and kept current. A **founding document**, by contrast, is the investigation that led to creating the project; after bootstrap it is *not* kept current — its purpose shifts to preserving the reasoning trail, and durable structural description migrates into `doc/architecture/` as the structure stabilises. The two coexist: the overview says what the project is today; the founding document records why it was shaped that way. `/cdd-bootstrap`, given a project description written beforehand, keeps it as the founding document, unchanged, only when the user says so (default no; `doc/architecture/adr/0043-bootstrap-from-an-existing-project-description.md`). (This repo's own `claude-driven-development.md` is the special case where the founding document is also the shipped product, so it *is* kept current.)

### 2.6 Handoff files (`~/.cdd/handoffs/<repo-name>/<branch>.md`)

The contract between the handoff session and the plan session. Lives outside the repo, namespaced by repo so multiple CDD projects don't collide; branch-scoped and ephemeral — created by `/cdd-next-step` (or by `/cdd-retrofit`, for its own branch), consumed by the first prompt of the plan session, deleted when the branch is deleted. Two siblings share its lifecycle: the **state record** (`<branch>.state.json`, §2.13) seeded beside it, and the **plan file** (`<branch>.plan.md`, §2.15) written later by `/cdd-plan`.

Schema:

```markdown
# Task: <short title>

## Branch
<branch_name>

## Roadmap reference
<exact checkbox line(s) from the roadmap being addressed>

## Requirements
<observable acceptance criteria, as few as possible — minimum 1, typically 3-6, hard cap 10; no design>

## Implementation prompt
<self-contained prompt for the plan session>

## Research
<depth: none | light | standard | deep, and the questions research must answer — or omit the section to leave it to /cdd-plan>

## Notes
<deferred open questions for /cdd-plan, proposed roadmap edits, caveats — or "None" if clean>
```

The implementation prompt is self-contained: it includes only context the plan session cannot recover from CLAUDE.md, the roadmap, or the architecture docs. Restating project conventions is forbidden; those are inferable from the repo. Open questions deferred to the plan session are listed in Notes so it can address them up front rather than mid-plan. The prompt carries no standing instructions about planning, committing, or advancing the state record: once the implementation cycle has command files of its own (§3.3, §3.4), those live there and are improved once rather than regenerated into every handoff.

**Requirements** are the one artifact that survives *both* halves of the split implementation cycle and is checkable against each: `/cdd-plan` checks its plan against them, `/cdd-implement` treats them as the done-test, and `/cdd-pre-pr` reconciles the diff against them instead of inferring intent. They are observable acceptance criteria — what a reader could check on the finished change — never design. The **cap is load-bearing**: as few as possible, typically 3–6, and never more than 10. It is what stops the handoff session inflating into a requirements interview, which the cheap/expensive split (§3.1) exists to prevent; a criterion that cannot be stated cheaply here is a deferred question for the plan session, recorded in Notes. So is the **floor of 1**: `/cdd-pre-pr` reconciles the diff *against* this section, so an empty one leaves it inferring intent — exactly what the section exists to prevent. Even "tick one box" gets a criterion, and it is a real check rather than a restatement, because it says what must *not* also change. A small-change handoff (§3.2a) normally carries one or two.

**`## Research`** sizes the plan session's research phase (§3.3): a depth tier — `none`, `light`, `standard` or `deep` — and the questions research must answer. It is **optional**. The handoff session recommends it and the human sets it at handoff approval (checkpoint 2), the same way the lane is set; leaving it to the plan session is a valid answer, and an absent section means exactly that — the planner decides, as it did before the section existed. A small-change handoff never carries one: a task that needs research is not small (§3.2a).

A **small-change handoff omits `## Implementation prompt` entirely**: on that lane the requirements already say everything a change whose diff fits in one sentence has to say, and a section restating them is a place for the two to drift apart. Frozen (below) means never renamed, not always present.

The heading `## Implementation prompt` is **frozen**, even though its content is now a plain task spec. An older worktree helper's first prompt names that heading verbatim, so renaming it would dangle that prompt against a project that has been retrofitted; keeping it means an old helper meeting a new project degrades gracefully into the un-split flow (§2.8).

### 2.7 Slash commands (`.claude/commands/`)

Project-level Claude Code slash commands. They are declarative — they describe what to do, not how to orchestrate it; orchestration (worktree creation, branch lifecycle) lives in the shell helpers (§2.8). CDD ships seven commands in the per-task lifecycle:

- `/cdd-next-step`, exploratory session, run on main, produces a handoff.
- `/cdd-plan`, plan session, auto-started in the feature worktree: explores, takes plan approval, writes the plan file (§2.15), and stops without touching the repo.
- `/cdd-implement`, implementation session, started by hand in the same worktree: builds from the plan file, updates docs, commits locally.
- `/cdd-small-change`, small-change session, auto-started in the feature worktree in place of the two above when the task was declared small at scoping (§3.2a): takes its own approval of the concrete change, builds it, updates docs, commits locally.
- `/cdd-pre-pr`, verification session, run on the feature branch, runs the check runner (§2.14) and reconciles docs.
- `/cdd-merge-base`, side-loop, run on a feature branch when main has advanced: conflict assessment, then merge.
- `/cdd-process-pr`, side-loop, run on a feature branch after the PR is opened and reviewed: reads the review comments, addresses them, commits + pushes, then posts replies. (See §4.1 for the deliberate checkpoint exception it carries.)

A project never edits a shipped command: what it adds to one goes in a command extension, and the facts a command needs from the project are declared in `CLAUDE.md` (§2.19).

Three further commands — `/cdd-bootstrap` (greenfield setup), `/cdd-retrofit` (install or upgrade CDD on an existing project), and `/cdd-quick-create` (lightweight one-off deliverable) — exist in the CDD repo only and are deliberately not shipped in the template: each operates *on* a target from a CDD-repo session, so downstream projects have no use for a copy. This justified one-sided drift is recorded in `scripts/command-drift-whitelist.txt`. The commands are described in `doc/features/template.md`; their place in the workflow is in Section 6.

Beside the commands, the template ships three subagent definitions, described in §2.17.

### 2.8 The worktree shell helper (`cdd-worktree`)

A single, project-independent bash helper provides six commands — the same script for every CDD project, with everything project-specific (repository name, default branch, handoff directory) derived at runtime:

- `cdd-worktree <branch>`, creates a worktree for `<branch>` and launches Claude Code in it, with the suggested first prompt already submitted (§3.2). Requires a handoff file to exist. It cuts the new branch from the task's recorded base branch (§2.13), falling back to the default branch when none was recorded. It runs from the main worktree — the guard is "not a linked worktree", so a project whose main worktree sits on a non-default integration branch (a gitflow `develop`) is fine. `--no-launch` creates and enters the worktree and prints its path and the next command without launching anything; `--launch <cmd>` launches another command in place of Claude Code.
- `cdd-worktree-done`, run from a feature worktree once the PR has landed or the branch is abandoned: removes the worktree (never a dirty one, nor one whose submodules hold commits found nowhere else) and the branch — force-deleting only one whose merged PR the code host confirms, otherwise asking — then — only if the branch was deleted — the handoff, plan file (§2.15) and state record (§2.13). After a confirmed merge it closes the task's recorded issues (§2.16), leaving a partial one (§2.13) open with only the merged PR linked; a failed close keeps the record for `cdd-worktree-gc`. It can also run unattended, for an agent or a script, and then refuses instead of asking. Mechanics: `doc/architecture/shell-helpers.md`.
- `cdd-worktree-list`, lists active handoffs with worktree/branch/PR status, telling a task not started yet from a merged one left for `cdd-worktree-gc`.
- `cdd-worktree-gc [--force]`, reaps the artifacts of **finished** tasks — the local handoff, the plan file (§2.15), the state record (§2.13), and the synced per-task ref (§2.13) — for any task whose PR has merged. It is the backstop for `cdd-worktree-done` never running, its ref cleanup failing offline, or a task resumed on several machines leaving materialized copies behind on all but the one where `done` ran. Deliberately conservative: it reaps only tasks whose PR has merged (why, in `doc/architecture/shell-helpers.md`), and it is dry-run unless `--force`; a task whose local branch the merged PR does not contain (a reused branch name) is kept. Before reaping a merged task it closes the issues its state record lists, as the backstop for `done`'s close, linking the merged PR on each it closes — a partial one (§2.13) stays open and only gets the merged PR linked; the dry run only lists what it would close.
- `cdd-worktree-resume [<branch>]`, picks up a task started on another machine that has only a clone of the repo: recreates a worktree tracking an **existing remote branch**, ready for whichever command the task's lane and stage call for — `/cdd-small-change` for a small-change task not yet built, `/cdd-implement` for a task parked at `plan_written`, otherwise `/cdd-process-pr`, `/cdd-merge-base` or `/cdd-pre-pr`; with no argument it lists the resumable remote branches. It launches nothing by default and takes the same two flags; `--launch` alone launches Claude Code on the next command when there is a single one. If the originating machine synced them (off by default, §2.13), it also fetches and materializes the handoff (§2.6), the plan file (§2.15) and the state record (§2.13) from a per-task ref before it finishes — advisory and best-effort, so a task with no synced ref resumes exactly as before — though a task parked at `plan_written` then has no plan here to implement from (the resume-side commands read PR/branch state from `git` and the code host, not the handoff). The sync mechanics live in `doc/architecture/shell-helpers.md`.
- `cdd-retrofit-at-stop <target>`, run from the CDD repo's main checkout: opens `/cdd-retrofit` on a project in a separate CDD checkout at the oldest upgrade stop the project is not past (§2.20). It reuses a checkout already there, and prints the command that removes it but never removes it itself.

Being machine-global has a consequence worth stating as a rule, because it applies to every change of this shape and not just to one:

> **A machine-global artifact must work against every project baseline present on the machine; the per-project artifact carries the switch.**

One version of the helper serves every project on the machine, while `.claude/commands/` and `CLAUDE.md` are retrofitted one project at a time, so a global artifact cannot be staged per project. Two rules follow. Where behaviour must differ, the helper **probes the ground truth rather than assuming or versioning** — it asks the worktree it is standing in whether that project has a given command file, which cannot go stale the way a recorded baseline or version field can. Everything else stays **additive**, so it is inert where no project uses it yet. A workflow change that needs both sides therefore ships global-first and additive, then per-project, in any order and with no flag day. For skew in the direction a probe cannot cover, an older helper under a newer project, a handshake warns: each project names the helper features its commands need in `.claude/cdd-helper-needs`, shipped and upgraded with the commands, the helper lists the features it has, and `cdd-worktree` and `cdd-worktree-resume` print one line naming the update command when the project needs one the helper lacks, silent otherwise. A change that adds a needed feature, or changes what an outside consumer reads, records its rollout order in its PR description (ADR 0044). A compatibility branch kept for older baselines is a transitional piece (§2.20).

The helper installs itself once per machine with one command (`tools/cdd-worktree.sh install`, which installs the task-state helper of §2.13 too) and then serves every CDD project with no per-project setup. It is a machine-global toolchain dependency like `git`: newest wins, never pinned per project (pinning would reintroduce the conflict one shared helper avoids). Its contract with projects is tiny and grows only additively — the command names above plus the `~/.cdd/handoffs/<repo>/<branch>.md` layout — and a change to that shared state ships as a one-shot migration inside `install`. Install, update and the adapter library: `doc/architecture/shell-helpers.md`.

These helpers encode an invariant worth stating explicitly:

> Handoff deletion is tied to branch deletion. Branch deletion is tied to "merged, or human explicitly approved discard." A handoff is never deleted while its branch still exists.

This invariant prevents losing in-flight work and prevents stale handoffs from accumulating.

A second, equally project-independent helper — `cdd-state` (`tools/cdd-state.sh`) — manages the per-task state record (§2.13). It installs the same way and has its own tiny contract: `seed` / `set` plus the `<branch>.state.json` layout, and a read-only `list --json` for other tools. It is independent of the worktree helper, which only *deletes* the record, so the frozen worktree contract above is unchanged.

Both helpers' `install` refuses on a machine missing one of CDD's required tools, and each command checks the tools it uses before it changes anything (§2.18).

### 2.9 The two-identifier model

Every CDD project carries two distinct identifiers, and the template encodes them as separate placeholders so substitution can't conflate them:

- **`<PROJECT_NAME>`** — the display name. Human-readable, may contain spaces and mixed case. Example: `Sprint Planning Automation POC`. Used in document titles and prose references to the project.
- **`<PROJECT_DIR>`** — the directory and repo slug, used as the working tree's directory name. May be CamelCase (e.g. `PyGroundControl`) to match the actual repository folder. The handoff-directory namespace (`~/.cdd/handoffs/<repo>/`) is the main checkout's folder name, derived at runtime; `<PROJECT_DIR>` survives only in the template's settings permission paths, which match while the folder keeps its bootstrap name.

The angle brackets keep both unambiguous, and the bootstrap script replaces them wherever they appear. (A third, per-project shell-command slug existed before the worktree helper was unified into the single project-independent `cdd-worktree`, §2.8, and was removed with it.)

### 2.10 The template baseline marker (`.claude/cdd-baseline`)

Every bootstrapped or retrofitted project carries a one-line marker file holding the commit hash of the CDD repo the template was rendered from. Its sole purpose is to anchor `/cdd-retrofit`'s upgrade mode: the baseline hash lets a three-way comparison distinguish "the CDD template evolved" from "the project customized this file". Upgrade mode requires the marker. A project without a usable one is stopped with how to write one rather than compared without a base; every project bootstrapped or upgraded since the marker was introduced carries one. The baseline also decides whether a project must first pass an upgrade stop (§2.20). Details in `doc/architecture/bootstrap-and-retrofit.md`.

### 2.11 Commit conventions

Several sessions auto-commit at their gate so that a session never leaves a dirty tree for the next one to inherit. Five rules keep this non-disruptive:

1. **A gate commits only the changes it produced**, adding them by path — never `git add -A`. A change it did not make is surfaced, never committed; `/cdd-pre-pr`, which records the tree on entry, asks what to do with changes already there and commits them only on the human's word (§3.6). Where the project has a check runner the rule can be a gate (§2.14); this repo's is `scripts/staging-check.sh`, which scans its prompts' shell blocks.
2. **Auto-commits are local — no push.** Two sessions push: `/cdd-process-pr` (§3.8), under its single up-front checkpoint, and `/cdd-pre-pr` (§3.6), which pushes the branch on the human's yes to opening the PR (ADR 0038), or without asking when its PR is already open and nothing is wrong (ADR 0049).
3. **Messages follow the project's own commit conventions** from `CLAUDE.md`, including the `Co-Authored-By` trailer.
4. **Each gate says what it committed** in its closing summary.
5. **An auto-commit is not a checkpoint.** Local and unpushed is reversible; the six checkpoints (§4) are unchanged by it.

Which sessions auto-commit: `/cdd-implement` (§3.4), `/cdd-small-change` (§3.2a) and `/cdd-pre-pr` (§3.6) commit locally, `/cdd-pre-pr` pushing only as rule 2 says; `/cdd-process-pr` (§3.8) commits and pushes; `/cdd-merge-base` (§3.5) produces a merge commit and enforces a clean tree before merging.

### 2.12 The engineering-practices contract (`doc/knowledge_base/engineering-practices.md`)

The project's engineering floor, written down — the artifact that makes Section 1's engineering-standards commitment legible instead of implicit. Each practice is marked one of three ways:

- **Enforced** — it names the gate(s) of the project's check runner (§2.14) that hold it on every change. If an enforced practice is failing, `/cdd-pre-pr` reports it and the change is not ready. A practice no runner gate holds is not Enforced, however mechanical it feels.
- **Upheld** — held on every change by a named mechanism other than a runner gate: the code host's CI or branch protection, a CDD command's step (`/cdd-pre-pr`'s reconciliation), a Claude Code hook or deny rule. Weaker than Enforced: the check runner does not run it, so it is not checked the same way before the PR and in CI — CI alone catches a change only after the push, and a command's step or a hook misses a change made outside a session or on a machine without the hook. It is not a parking place: it names what holds it.
- **Expected** — the project is committed to the practice but has not yet mechanized it. Each expected practice is tracked as a roadmap task until it becomes enforced or upheld. "Expected" is a promise with a due date, not an opt-out.

A section whose practices differ splits its marker into parts, each with its own marker; there is no "partially enforced" marker. A practice moves from expected to enforced or upheld in the same change that lands its mechanism: the mechanism and the status flip ship together. Every project checks its contract with a gate: CDD ships the checker (`scripts/practices-check.sh`), which the project's runner registers; it reads the gate names from the runner's list mode (§2.14), and also fails a status marker still left unfilled. Why: `doc/architecture/adr/0028-enforced-means-a-runner-gate.md`; placement and invocation: `doc/architecture/adr/0029-ship-the-practices-checker.md`. The gates behind the enforced practices are collected in one place, the check runner (§2.14), which is what makes them verifiable *before* the PR rather than only in CI. The contract is deliberately generic and language-agnostic — it names *what* the floor is and carries placeholders for the project's own commands, never a shipped CI or lint config. The canonical practice set (documentation, tested behaviour, CI, lint & format, static analysis & security scanning, a duplicate-block check on the diff, test protection, mutation testing (worth it once there is a test suite to measure), dependency hygiene — whose row names the project's install-dependencies script, §2.18) lives in the template skeleton, `template/doc/knowledge_base/engineering-practices.md`; new practices are added as the project matures, and a row that genuinely does not apply is dropped with a recorded reason, never silently. The contract is resolved when the project starts rather than shipped as a skeleton — on a greenfield project that resolves most rows to *expected*, which is the honest answer: the question is what the project commits to, not what it already has. Check output is fed back: an implementing session fixes what a failing gate reports and re-runs it (§3.4, §3.2a; why: ADR 0032). Test protection is held by a hook CDD ships rather than by a gate: an edit to an existing file under the contract's declared test paths asks the human first unless the approved plan's file map names it; a new test file is not held, and neither is an edit made through the shell (why: `doc/architecture/adr/0033-guard-existing-tests-with-a-hook.md`).

### 2.13 Per-task state record (`~/.cdd/handoffs/<repo>/<branch>.state.json`)

A small JSON sibling of the handoff (§2.6) — same directory, same `<branch>` basename, same branch-scoped ephemeral lifecycle as the handoff and the plan file (§2.15) — recording where a task sits in its lifecycle (`stage`), its PR number once one exists, the task's **base branch** (the one branch it was cut from and merges back into), and, append-only, the chain of Claude Code sessions that have worked it, so a session can be found and resumed (`claude --resume <id>`) without grepping shell history.

The base branch encodes the invariant that **every branch has exactly one base**: `/cdd-next-step` records it when it seeds the record, defaulting to the branch then checked out (so gitflow and recursively stacked branches capture their real parent), and it never changes thereafter. `cdd-worktree` (§2.8) cuts the new branch from it; the resume-side commands `/cdd-merge-base` and `/cdd-pre-pr` (§3.5, §3.6) target it. It is an additive, optional field: a record without one — including every record predating the field — falls back to the platform default branch (`origin`'s HEAD, else `main`), so single-integration-branch projects are unaffected and need no configuration.

The record also carries the task's **lane** — which of the two build paths it takes (§3). `/cdd-next-step` writes it once at scoping, on the human's decision, and it never changes thereafter; `cdd-worktree` and `cdd-worktree-resume` (§2.8) route on it. Like the base branch it is an additive, optional field: absent — including on every record predating it, and on every machine whose helper is too old to write it — means the standard lane, which is also what an unrecognised value means. The degrade is deliberately one-directional: a missing marker costs a window, while a marker fabricated by inference could skip a gate (ADR 0006).

On an issue-driven task (§3.1) the record also carries the **issue references** the task was sourced from: a list, since one task may close several items, of strings, since a reference's shape is the tracker's (§2.16). It is a first-class field rather than an `x-` key because CDD itself reads it — `/cdd-pre-pr` (§3.6) for the close lines, `/cdd-next-step` to hide items already in flight. Additive and optional: absent means none recorded, so no close line. Unlike the base branch and the lane it is **amendable** — a task can turn out to close a second issue — which is safe because nothing routes on it. A recorded reference can also be marked **partial** when `/cdd-pre-pr` judges the PR does only part of that issue: it is then referenced, not closed, in the PR body and after the merge, and stays open for a later `/cdd-next-step <ref>`. The mark is additive and optional (absent means every reference closes) and rewritten whole each time it is judged (ADR 0024).

Beside the per-task files, the same directory carries one **machine-local per-repo marker** (`repo.json`) naming the repo's main worktree. It is the only artifact there that is not task-scoped, so it outlives the reap of every task and keeps a repo locatable once its tasks are all merged; it is written by the same helper (and by the bootstrap script for a fresh project), advisory in exactly the same way, and never synced across machines. Its schema lives in `doc/architecture/shell-helpers.md`.

The record is **advisory**: a consumer that finds it missing or stale falls back to inferring state from handoffs, branches, and `gh`, and a writer that finds it missing does not fabricate one (only a task's creator seeds it: `/cdd-next-step`, or `/cdd-retrofit` for its own branch). It can sync across machines. That is **off by default**: the human turns it on with `git config cdd.syncTaskRef true`, per clone or `--global`, for a private repository only. On, every write also pushes the handoff, the plan file (§2.15) and the record to a per-task ref, which `cdd-worktree-resume` (§2.8) materializes on the picking-up machine — best-effort, so it degrades to purely local when there is no remote to reach. Off, all three stay on the machine that wrote them. Why, and the cost to resume: ADR 0022. Writes go through the `cdd-state` helper (§2.8), which keeps them atomic and well-formed and no-ops on a missing record rather than failing the workflow; a missing `jq` is not a miss of the record but of a required tool, and stops (§2.18). Each slash command calls it at its own stage transitions. The schema and the stage-to-writer mapping live in `doc/architecture/shell-helpers.md`.

The record also carries an **extension namespace**: top-level keys prefixed `x-` belong to whatever extends CDD on this project (§2.16), and CDD's own logic never reads one. The reserved prefix means a field CDD adds later can never collide with an extension's, and adding one takes **no `schema_version` bump**. What makes the namespace usable is that **a write of one field never rewrites the rest**, so an extension's field — or a newer CDD's — survives every lifecycle write; the `state-extension` gate pins it. The writer is `cdd-state set-field` (§2.8); mechanics in `doc/architecture/shell-helpers.md`.

The `stage` field is an **open enum in one direction only**. Adding a stage is additive for a *writer* — nothing that never writes the new value changes behaviour — but it is breaking for a *reader* that validates against a closed set, which may reject the whole record rather than the one field it does not recognise. So a consumer should tolerate an unknown stage and degrade to inferring, and a new stage should be added as a plain enum value rather than by bumping `schema_version`: the version is a pinned mirror, and a mismatch invalidates every record on the machine instead of one field of one record.

The stage carries one invariant: **once a PR is recorded, it never drops below `pr_open`**. A write below the floor is held: the stage stays where it was, while the session entry still records what actually ran. Before a PR exists there is no floor, and a PR opened by hand and never recorded gives none. Without it, a command re-run after the PR is up would make an open PR's task read as never having reached review (`doc/architecture/adr/0017-hold-stage-at-pr-open-once-a-pr-exists.md`). The mechanics are in `doc/architecture/shell-helpers.md`.

### 2.14 The check runner

One command that runs every gate the project has, and is the **sole source of the gate sequence**. CI never holds a list of its own, and keeps only platform-specific setup in its config: it calls the runner whole, or — when gates are slow, container builds for instance — **fans out** over it, one job asking the runner for its gate list and one parallel job per gate running that gate alone. So every runner has a **list mode**, printing its gate names one per line, each name the line's first field, and runs one gate by name; the contract checker (§2.12) reads the same list. `/cdd-pre-pr` (§3.6) invokes the same runner. It is declared once, in `CLAUDE.md`'s build-and-test section, and every command that runs gates reads it there (§2.19). Adding a gate to the runner is the only way to add one, and there is no second list of checks to keep in sync.

The guarantee is **same list, same scripts**: a green local run means CI runs the same gates through the same scripts — not that its verdict is identical, because host tools differ (ADR 0013). So gate scripts keep to behaviour every assumed tool shares, checked mechanically where that is cheap, and the project names the tools it assumes in its engineering-practices contract (§2.12).

One runner exists because a pre-PR session that runs only *some* of the gates gives a green verdict that guarantees little, and the rest of the failures then surface after the PR is open, when they cost most.

The runner is **host-direct**: it assumes no container and pins no toolchain, so the host must carry every tool the gates name. **A missing tool is a failure, never a skip** — locally and in CI alike, and for a gate script run on its own: a gate whose tool is not installed fails without running, naming the tool, because a skip is read as a pass (ADR 0013). **Tool detection is per gate** and the run is not fail-fast, so one run lists every tool to install and still gives every other gate's verdict; the reasoning is in `doc/architecture/overview.md`.

The runner is a project artifact, not a shared CDD helper — every project's gates are its own — so CDD ships the practice rather than a script. The one gate script CDD does ship is the contract checker (§2.12), which the project's runner registers like any other gate. Its own conventions (registry shape, missing-tool reporting, output grouping) belong in the project's architecture docs; this repo's live in `doc/architecture/overview.md`, with `scripts/ci.sh` as the worked reference for the per-gate registry shape.

### 2.15 Plan files (`~/.cdd/handoffs/<repo>/<branch>.plan.md`)

The contract between the plan session (§3.3) and the implementation session (§3.4). A third branch-scoped sibling of the handoff (§2.6) and the state record (§2.13), sharing their directory, their `<branch>` basename and their ephemeral lifecycle — written by `/cdd-plan` on plan approval, synced on the task ref when the sync is on (§2.13), reaped when the branch is deleted.

Every task artifact in that directory is a **flat, branch-named sibling** — `<branch>.md`, `<branch>.plan.md`, `<branch>.state.json` — and the plan follows that shape rather than introducing a subdirectory, so one convention describes the whole layout and a reader can tell a task's artifacts apart by suffix alone. The cost is that the plan shares the handoff's `.md` extension, so directory enumeration needs a filter; the rule is that **the shell helpers enumerate that directory in exactly one place**, with `/cdd-next-step`'s prompt-side scan as the one named exception. Mechanics in `doc/architecture/shell-helpers.md`.

Schema:

```markdown
# Plan: <short title>

## Summary
<the bounded digest the session printed at the checkpoint>

## Approach
<one paragraph, then the ordered steps; each step names the files it touches>

## File map
<path → what changes, plus the distilled fact: `file:line` + the one-line conclusion>

## External findings
<facts from outside the repo, quoted verbatim, each with its source, its date or version, and its disposition — adopted (step), rejected (reason), to verify, or context only — or "None">

## Dead ends
<what was tried and why it failed, so it is not re-explored — or "None">

## Open questions resolved
<the handoff's deferred questions and the answers agreed here — each answer the decision, not its reasoning (ADR 0039) — plus any `## Requirements` criterion amended or dropped with the human's agreement — or "None">

## Doc and roadmap edits
<architecture/feature/CLAUDE.md edits and roadmap ticks the implementation must apply>

## Verification
<which check-runner gates to run, which assertions or tests to add or extend>
```

The file map is also the approval the test guard reads (§2.12): every existing test file the plan changes is named there by its repo-relative path, and in the digest.

The plan is written **for the implementing session, not for the human** — the human approved it against the bounded digest printed in chat, which `## Summary` carries verbatim so a fresh session gets orientation before detail. Writing for a machine gives the plan one governing rule:

> **Cite what's in the repo, quote what isn't.** A fact from repo source is cheap for the next session to re-derive, so the plan records a `file:line` pointer plus the one-line conclusion drawn from it. A fact from outside the repo — a web search, vendor documentation, an API's semantics, a version quirk — cannot be recovered without repeating the search, so it is recorded verbatim with its source. Dead ends are the same class: unwritten, they are re-explored at full cost.

The rule is what makes the split safe rather than lossy, and it usefully bounds the plan's length: everything the plan session learned and did not write down dies with it.

Each external finding also carries a **disposition** — what the plan does with it: *adopted* (naming the Approach step it shapes), *rejected* (with the reason; a rejected finding that represents an approach also gets a `## Dead ends` line), *to verify* (with a matching `## Verification` line, so the implementing session checks it), or *context only*. A finding without one is not done: the implementing session cannot tell a fact the plan rests on from background it may ignore.

Two properties follow from the plan being a file rather than a transcript. It is **human-editable** before implementing (§3.4). And it is **durable**: a session that dies after plan approval loses nothing, where before it lost all of the exploration. Unlike the handoff, it is mutable, so a machine picking the task up takes the plan whenever it takes the state record it travels with.

### 2.16 Capability adapters (`.cdd/`)

An executable the project commits that stands in for an external service CDD talks to — a tracker, a code host, a notification channel — so that a project whose tracker is Jira or whose code host is GitLab adapts CDD by adding a file rather than by editing a shipped prompt, which would make every install a fork (ADR 0007).

An adapter is justified only when a CDD script or structured workflow step consumes the backend's output. A backend that only Claude reads, as prose — reference docs — is not a capability: it is served by the project's own MCP server plus a `CLAUDE.md` line saying what lives there and when to look (`doc/architecture/adr/0009-drop-the-docs-capability.md`).

The namespace is **fixed**: `.cdd/`, one executable per capability, each named for the role it fills, and discovery is simply whether that file exists; one that exists but is not executable is broken, not absent. There is no config format, no parser and no registry. The path is fixed rather than project-chosen because an adapter must resolve identically from a prompt and from a shell helper, which has no LLM to read `CLAUDE.md` with (ADR 0007). `.cdd/extensions/` is not a capability: it holds command extensions (§2.19), Markdown a session reads, never an executable a script resolves.

Every adapter answers one mandatory **`describe`** verb, which makes the binding introspectable without a configuration format: it is what a conformance gate checks an adapter against, and what an external consumer reads to see which backend a repo is bound to.

Resolution is a ladder — **project (`.cdd/`) → machine (`~/.cdd/adapters/`) → nothing** — with four cases. A **missing** adapter falls through to the next rung; with **nothing installed** the feature is skipped with one line naming `/cdd-retrofit` — or, where the feature is the whole point of the invocation, the command stops with that line — and no command falls back to `gh` (ADR 0012). An **installed but broken** one stops with one line naming it, and **no lower rung is tried**, because an installed adapter declares which backend the project uses (ADR 0010); how far "stops" reaches is decided per call site. A **verb the adapter does not support** is not an error: the caller skips that feature. A call served by the machine rung says so in one line where it is made; the project's own adapter serves silently (ADR 0023). The machine tier serves a shop with many repos on one backend; its half of an adapter installs machine-globally under §2.8's rules. The four cases, the call sites and the announcement rule in detail: `doc/architecture/capability-adapters.md`.

CDD **never stores, reads or proxies a secret**. Authentication is whatever the underlying tool already does, and the committed file carries coordinates only — it may name an environment variable, never contain one.

**The installers write a project's bindings.** `/cdd-bootstrap` asks where issues and code review live; `/cdd-retrofit` detects the backends from the target and proposes them. Neither writes anything without approval, and neither replaces a binding the project already has with a new one; `/cdd-retrofit`'s upgrade mode keeps an existing binding's text current with CDD while its backend and coordinates stay the project's. A committed binding names the backend and its coordinates; the adapter code it runs installs machine-globally with the shell helpers (§2.8), so a clone on any machine works once the helpers are installed there, and a missing adapter body is a broken adapter — a stop, not a fall-through. The installers write the project rung only — never the machine rung, and never a secret. A backend CDD ships no adapter for gets no binding, and the issue and PR features skip until one is bound. The decision is recorded in `doc/architecture/adr/0011-bind-adapters-through-a-machine-global-library.md`, and upgrading an existing binding in `doc/architecture/adr/0036-upgrade-binding-shims-keep-their-backend.md`; dropping the built-in `gh` rung that preceded it is `doc/architecture/adr/0012-drop-the-builtin-gh-rung.md`; the binding's shape is in `doc/architecture/capability-adapters.md`.

What an extension is allowed to substitute is bounded by one rule:

> An extension may **replace** anything CDD already treats as external — issues, PRs, CI, notifications, review. It may only **mirror** what CDD treats as in-repo substrate — roadmap, architecture/feature docs, ADRs, handoff.

The rule falls out of invariants already stated: the roadmap is ticked in the same commit as the change (§5), reconciled against the diff (§3.6) and structurally edited only through a PR, and relocating it breaks all three (ADR 0007). So a roadmap mirrored into a doc backend is fine; a roadmap sourced from one is not.

The one piece that does ship ahead of the adapters is the **`x-` extension namespace** on the per-task state record, so an extension has somewhere to keep what only it knows — a notification's message id, a requirements-tracker link — that is neither derivable from the repo nor re-fetchable from the backend. It is specified in §2.13, which owns the record's schema.

Two capabilities are live: the **tracker**, with a GitHub reference adapter, a Jira adapter and a GitLab adapter, and the **code host**, with a GitHub reference adapter and a GitLab adapter, all under one conformance gate. Every code-host caller is routed through it — merge state, PR lookup, the default branch, and opening a PR and processing its review — so a project on another code host can do all of that through its adapter, and with none installed those steps skip or stop with one line. The decision and its reasoning are recorded in `doc/architecture/adr/0007-extend-cdd-through-capability-adapters.md`, and the broken-adapter rule and the code-host name in `doc/architecture/adr/0010-code-host-rename-and-broken-adapter-rule.md`; the verb contracts, JSON shapes and exit codes are pinned in `doc/architecture/capability-adapters.md`, which is what an adapter author reads, and which also carries the recipe for serving docs over MCP.

### 2.17 Subagent definitions (`.claude/agents/`)

Claude Code subagent definitions the project ships beside its commands. CDD ships three. **`cdd-researcher`**, which the plan session spawns for its research phase (§3.3): it receives a bounded brief, researches the web, and returns a short cited digest. Nothing else it does reaches the planner's context. **`cdd-pr-opener`**, which `/cdd-pre-pr` spawns to prepare the PR, or the correction to an open one's description (§3.6) — its checks, the per-issue judgement, the title and body — from a clean context. It holds a shell, kept to read-only commands by a hook CDD ships, so it cannot push, write the state record or open the PR (ADR 0038). **`cdd-reviewer`**, which `/cdd-pre-pr` spawns for its code review (§3.6): briefed with the requirements but not the plan's reasoning, it reads the diff — its shell held by the same hook to the diff, a search and base versions of files, never commit messages — and returns findings only (ADR 0039).

The researcher is **web-only by its tool allowlist**: search and fetch, nothing else — no file reads, no edit, no shell, no subagents of its own. The allowlist is the enforcement, not a permission mode, which a more permissive parent session overrides; so the definition names its tools explicitly, since one that names none inherits every tool its parent has (ADR 0015).

**Only the researcher fetches without asking.** A session that holds private data, reads untrusted pages and can send requests unprompted is a way for a malicious page to carry that data out in a URL (ADR 0015); the researcher reads no files and its brief carries no secrets, so the shipped settings approve its fetches and no one else's, which keep their prompt. A plan session never needs one: it hands re-checking a source to a researcher too. The shipped settings also deny reading the commonest secret files, as a second line.

Agent definitions are CDD-managed files exactly like the commands: the repo's own copy and the template's are held in agreement by the same drift check, the bootstrapped tree is checked for agents that could write — the opener's and reviewer's shells pass only with their guard wired — and for fetches approved anywhere but in the researcher, and `/cdd-retrofit` installs and upgrades them. A project may extend the researcher's allowlist — most usefully with the tools of an MCP server holding its reference docs (§2.16) — and an upgrade keeps that as a local customization. A project whose tree predates the researcher loses nothing: the plan session researches inline, under the same rules. One that predates the opener skips opening the PR, with a pointer to `/cdd-retrofit`; one that predates the reviewer reviews in-session, with the same pointer. The mechanics live in `doc/architecture/overview.md`; the decision in `doc/architecture/adr/0015-research-as-a-phase-of-planning.md`.

### 2.18 Dependency posture and the install-dependencies script

Every external tool CDD uses has exactly one **posture**, and nothing silently does less when a tool is missing:

- **Required** — CDD cannot run without it. A missing one stops, with a message naming the tool and how to install it.
- **Per-adapter required** — needed only by a capability adapter (§2.16); a missing one stops that adapter alone, which the resolution ladder treats as a broken adapter.
- **CDD-repo development only** — needed only by the CDD repo's own gates; a missing one fails its gate (§2.14).
- **Silent equivalent** — a fallback that behaves identically, so saying nothing is correct.

CDD's required set is `git`, bash >= 4, `claude` and `jq`. A missing required tool stops at install, at bootstrap, and at runtime before any side effect — never a quiet degrade, because a workflow that silently loses its record, its lane or its resume is worse than one that refuses. The per-tool assignment for the CDD repo itself lives in `doc/knowledge_base/engineering-practices.md`.

Every CDD project carries an **install-dependencies script** (`scripts/install-deps.sh` in the template) that checks first and installs only what is missing: CDD's required set, the tools of the adapters the project binds, and the project's own build and test toolchain. CDD owns one part of it and the project the other, so a change to CDD's required set reaches existing projects through `/cdd-retrofit` like any template improvement; `/cdd-bootstrap` and `/cdd-retrofit` fill the project's part. Reasoning: `doc/architecture/adr/0019-declare-a-dependency-posture.md`.

### 2.19 Command extensions (`.cdd/extensions/`)

A project never edits a shipped command, because every such edit turns the next upgrade into a hand-merge. What a command needs from the project takes one of two forms:

- **Declarations** — facts a command needs: the check runner (§2.14), the code review scope — the changed files `/cdd-pre-pr` reviews when not every one — and the commit conventions the sessions' commits follow (§2.11). They live in `CLAUDE.md`, which every session reads. A placeholder left unfilled declares nothing, and the command falls back to its default: each gate `CLAUDE.md` lists, run in turn; every changed source file reviewed; the repo's recent history.
- **Extensions** — steps a project adds to one command, in `.cdd/extensions/<command>.md`: one file per shipped lifecycle command (§2.7), at a fixed path matched by the command's name, outside `.claude/commands/` so it never registers as a command of its own. Each such command reads its file first; with none it behaves exactly as it would without the mechanism.

An extension **only adds**. Each addition sits under a heading naming the step it attaches to, by title rather than number, so renumbering a command never strands it. It cannot remove, skip, reorder or weaken a step — a checkpoint least of all (Section 4). The command outranks the extension and says so: where the two conflict, the command is followed and the conflict is said in one line, never resolved silently; a heading naming a step the command lacks is said and asked about. **Gates stay gates**: a deterministic pass/fail check belongs in the check runner, never in an extension. Keep extensions short — every line rides into the command's context.

It is not a capability (§2.16): no executable, no machine tier, no resolution ladder, nothing substituted — so §2.16's replace-versus-mirror rule does not apply. "Only adds" is a rule the command states, not one a script enforces, the same standing as the checkpoints themselves; the safeguard is that the file is committed and reviewed like any other. The decision and the alternatives rejected: `doc/architecture/adr/0020-extend-commands-through-project-owned-extensions.md`.

### 2.20 Transitional changes

A **transitional piece** is a part of a CDD-repo file that exists only to carry existing projects or machines across a change: an upgrade-time migration in `/cdd-retrofit`, or a compatibility branch in a machine-global helper (§2.8). It is the pending *contract* step of an expand/contract change — §2.8's additive, global-first rule is the *expand* step.

- **Identified** by one marker, `TRANSITIONAL(#<issue>)`, on the transitional part only, never on the permanent block around it: the line, sentence, bullet, table row or paragraph the marker opens, or what it says in words when larger. Every doc sentence describing the piece carries the same marker; an ADR that mentions one is record, not a site. Pieces never live in `template/`: shipped files are replaced on upgrade, and a downstream project would read `#<issue>` against its own tracker — which is why a transitional change leaves the template unchanged.
- **Tracked** by its removal issue, opened before the piece lands; its number is the marker's. `git grep -n 'TRANSITIONAL(#<issue>)'` lists every site one removal touches; `git grep -ho 'TRANSITIONAL(#[0-9]*)' | sort -u` lists every pending removal.
- **Removable** on a signal that depends on where the piece lives. A piece in `/cdd-retrofit`, or a doc describing one, is removed by declaring an **upgrade stop**: a CDD commit that still carries it, which `/cdd-retrofit` then requires a project's baseline (§2.10) to be past, sending an older project through the stop first (`cdd-retrofit-at-stop`, §2.8). The stops are listed in `tools/upgrade-stops.txt`. That is safe at any time; batch removals into few stops, since each costs an old project one extra retrofit run. A piece in a machine-global helper serves projects that are never upgraded, so it waits until every project on every machine is past the change. An issue covering both waits on the stricter signal.
- **Removed** in one PR: add the stop to `tools/upgrade-stops.txt` (for a retrofit piece), delete every site the search lists, close the issue.

The `transitional` gate holds the marker's format offline; `/cdd-pre-pr` checks, in this repo, that a marker a branch adds names an open issue. Install mode and bootstrap render the current template and replay nothing, so stops apply to upgrades only. Reasoning and the alternatives weighed: `doc/architecture/adr/0035-mark-transitional-changes-retire-through-stops.md`; the stop check's mechanics: `doc/architecture/bootstrap-and-retrofit.md`.

## 3. Lifecycle

A task flows through CDD in up to six sessions, two of them optional side-loops (`/cdd-merge-base` before the PR, `/cdd-process-pr` after review). The middle of that flow has **two lanes**: the standard lane plans and then implements, and the small-change lane (§3.2a) does both in one session for a task whose finished diff can be stated before any exploration. The lane is chosen once, at scoping; everything before it and everything after it is the same. Each session type has a name, one command, and one job:

| Session              | Command                                       | Runs on                              | May edit (summary; see Section 5)          |
| -------------------- | --------------------------------------------- | ------------------------------------ | ------------------------------------------ |
| **Handoff**          | `/cdd-next-step`                              | main worktree                        | the handoff file only — repo is read-only  |
| **Plan**             | `/cdd-plan`, auto-started by `cdd-worktree <branch>` | feature worktree | the plan file only — repo is read-only |
| **Implementation**   | `/cdd-implement`, started by hand in the same worktree | feature worktree              | code, docs, roadmap                        |
| **Small-change** (lane) | `/cdd-small-change`, auto-started by `cdd-worktree <branch>` in place of Plan + Implementation | feature worktree | code, docs, roadmap                        |
| **Merge** (opt.)     | `/cdd-merge-base`                             | feature worktree                     | merge resolution, docs if needed           |
| **Pre-PR**           | `/cdd-pre-pr`                                 | feature worktree                     | doc reconciliation, approved roadmap edits |
| **PR-review** (opt.) | `/cdd-process-pr`                             | feature worktree                     | review-driven code and replies             |

The plan/implement boundary is an **altitude boundary**, and that is the point of separating them: the handoff answers *what* and *why*, the plan answers *how*, and the code is the thing. Splitting them also means the implementing session's context holds the distilled plan rather than the exploration that produced it — dead ends included. The trade is honest rather than free: the second session re-reads files the first one read, so a net token saving is not guaranteed; the durable wins are the altitude boundary and the plan becoming a real artifact (§2.15). The step between the two sessions is manual by design (§3.4), and it is ceremony, not a checkpoint (§4).

The blanket invariant: **every CDD session is a fresh context doing exactly one job.** This is a rule, not a per-command judgment call — the merge and PR-review sessions get fresh contexts for the same reason the pre-PR session does, even when the previous session's window is still open and would be convenient to reuse.

Three further session types sit outside the per-task lifecycle, each run as a one-shot from a CDD-repo session: **bootstrap** (`/cdd-bootstrap`), **retrofit** (`/cdd-retrofit`), and **quick-create** (`/cdd-quick-create`) — see Section 6 and `doc/features/template.md`. All three operate on a target path and keep the same fresh-context-one-job discipline.

```
                       (on main worktree)
            ┌──────────────────────────────────┐
            │ Handoff session: /cdd-next-step  │
            │                                  │
            │ Read roadmap (or take a task     │
            │ prompt), discuss/scope, clarify  │
            │ cheap requirements, write        │
            │ handoff file.                    │
            └──────────────────────────────────┘
                            │
                            │  handoff file
                            ▼
                       cdd-worktree <branch>
                            │
                            ├────────────────────────────────────────┐
                      standard lane                          small-change lane
                            ▼                                        ▼
                       (on new worktree)                      (on new worktree)
            ┌──────────────────────────────────┐    ┌──────────────────────────────────┐
            │ Plan session: /cdd-plan          │    │ Small-change session:            │
            │                                  │    │ /cdd-small-change                │
            │ Read handoff + roadmap + docs.   │    │                                  │
            │ Explore. Clarify expensive       │    │ Read the thin handoff. Confirm   │
            │ requirements in a clean context. │    │ the task is still small, or take │
            │ Print bounded digest. Human      │    │ the off-ramp to /cdd-plan. State │
            │ approves. Write the plan file.   │    │ the concrete change. Human       │
            │ Stop.                            │    │ approves. Make it. Update docs   │
            └──────────────────────────────────┘    │ and roadmap. Commit.             │
                            │                       └──────────────────────────────────┘
                            │  plan file                             │
                            ▼                                        │
                  human: fresh claude, same worktree                 │
                            │                                        │
                            ▼                                        │
            ┌──────────────────────────────────┐                     │
            │ Implementation session:          │                     │
            │ /cdd-implement                   │                     │
            │                                  │                     │
            │ Read the plan. Targeted re-reads.│                     │
            │ Implement. Update docs and       │                     │
            │ roadmap. Commit.                 │                     │
            └──────────────────────────────────┘                     │
                            │                                        │
                            ├────────────────────────────────────────┘
                            │
                            │  (optional, if main moved)
                            ▼
            ┌──────────────────────────────────┐
            │ Merge session: /cdd-merge-base   │
            │                                  │
            │ Dry-run conflict assessment.     │
            │ Human approves. Merge main into  │
            │ the feature branch. Resolve.     │
            └──────────────────────────────────┘
                            │
                            ▼
            ┌──────────────────────────────────┐
            │ Pre-PR session: /cdd-pre-pr      │
            │                                  │
            │ Run build, format, lint, tests,  │
            │ integration tests. Code review.  │
            │ Reconcile docs and test          │
            │ coverage. Propose roadmap edits. │
            │ Conditionally propose CI         │
            │ improvements.                    │
            └──────────────────────────────────┘
                            │
                            ▼
                      open PR + human review
                            │
                            │  (optional, if review left comments)
                            ▼
            ┌────────────────────────────────────┐
            │ PR-review session: /cdd-process-pr │
            │                                    │
            │ Read the PR's review comments.     │
            │ Triage; human approves the plan.   │
            │ Address them, pushing back         │
            │ where warranted. Commit +          │
            │ push, then post replies.           │
            │ Back to PR review.                 │
            └────────────────────────────────────┘
                            │
                            ▼
                       gh pr merge (squash)
                            │
                            ▼
                      cdd-worktree-done
                            │
                            ▼
                    back on main, clean
```

### 3.1 Handoff session: `/cdd-next-step` (on main)

Goal: pick what to do next and produce a clean handoff. Three front-ends converge on the same handoff:

- **Roadmap-driven** (no argument): reads the roadmap and the existing handoffs (tasks already scoped, so not proposed again), proposes candidate tasks, discusses dependencies and ambiguity — naming candidates that would touch the same modules, since parallel worktrees assume little overlap — and converges on one with the human. Once a task is chosen, any issue its line cites is read as part of its context — read-only, open or closed, since a promoted issue is closed (below); failing to read it stops the session.
- **Intent-driven** (`/cdd-next-step <task prompt>`): the human has already chosen the task, typically off-roadmap. The session loads context adaptively (the roadmap and doc indexes, then only the docs the task touches), runs an **overlap check** against existing roadmap items, and makes a **roadmap-belonging decision** — whether the new task should become a roadmap item — recording the verdict in the handoff for the implementation session to apply.
- **Issue-driven** (`/cdd-next-step <ref>` — a reference in the resolved tracker's `ref_pattern` — or `issue`/`issues` to browse open items): intent-driven mode with the intent taken from a tracker item. The item already tracks the task, so the roadmap-belonging decision defaults to adding no roadmap item (the human may still ask for one); an issue matching an existing roadmap item is that item, found by the overlap check. The exception is an issue that spans several PRs. The session judges it multi-PR in a one-line recommendation naming its signal — the issue lays out several separately shippable steps whose order is worth planning, or asks for a phase — and the human decides. A multi-PR issue is promoted to a **roadmap phase**: one task line per PR, each ending with the issue's reference and within the 200-character cap, recorded as roadmap edits in the handoff (§2.2). The first task adds the phase and, if the human chooses, also does its first line; when the issue asks for a convergence step first, that step is the first line, and the implementation lines are added or confirmed only once the human approves the final shape. The roles: the tracker is the inbox and the roadmap is the plan, so the PR that puts the phase on the roadmap closes the issue — closed means planned, not done — and the phase's later tasks are picked roadmap-driven and record no issue reference (ADR 0021). A closed issue stops the session: it is either done or already promoted, and a promoted phase's next line comes from plain `/cdd-next-step`. Several references may be given at once (or multi-selected when browsing), because one task may close several items. The session has no side-effects on the item; the references are threaded forward on the task's **state record** (§2.13), which is what `/cdd-pre-pr` reads to emit one close line per reference, and closed after the merge by `cdd-worktree-done` (§2.8) unless marked partial (§2.13). Branch names stay plain descriptive slugs in every mode: no reference-encoding scheme is pushed into them (ADR 0008). The tracker it reads is resolved through §2.16's ladder, and what a reference looks like comes from the resolved adapter rather than from the command; with no tracker installed no argument is issue-shaped and the `issue` keyword stops with a message naming `/cdd-retrofit`.

Before reading any context, the session verifies its checkout is current: if the branch it is standing on is behind its upstream it stops and says so, rather than scoping work from a stale tree where an already-merged task still looks unstarted. Being ahead or diverged is reported and never blocks, and when the remote is unreachable the check is skipped so the session stays usable offline. It never pulls: §5's rule that the handoff session is read-only on the repo holds.

The session clarifies requirements that are cheap to resolve here and explicitly defers harder ones to the **plan session** (§3.3), because this session's context is spent on cross-phase reasoning while the plan session's is clean, dedicated to one task, and running in the real worktree. A criterion that is not cheap to state is a deferred question (§2.6). Desired roadmap edits are recorded in the handoff (§2.2).

For a standard-lane task the session also recommends how much research the plan session should do — a depth tier and the questions to answer — and the human decides it in the same approval as the handoff and the lane; it is recorded in the handoff's optional `## Research` section (§2.6).

Before asking for approval the session prints a **bounded digest** of the handoff in chat, under `CLAUDE.md`'s rule for talking to the human, which every digest and report a command prints follows ([ADR 0050](../architecture/adr/0050-one-rule-for-what-commands-print.md)). It ends by writing the handoff file and printing the `cdd-worktree <branch>` command.

### 3.2 Worktree creation

The human closes the handoff session and runs `cdd-worktree <branch>` from the main worktree. The helper creates the worktree and launches Claude Code in it, passing `/cdd-plan` as the initial user message. The launch can be suppressed (`--no-launch`) or handed to another command (`--launch <cmd>`); mechanics in `doc/architecture/shell-helpers.md`.

Which prompt it passes is decided by a **capability probe**, not a version: the helper checks whether the worktree it just created contains `.claude/commands/cdd-plan.md`. Its fallback is `TRANSITIONAL(#181)` (§2.20): a project not yet retrofitted has no such file, so the helper falls back to the pre-split one-line prompt naming the handoff's `## Implementation prompt` heading (§2.6) — launched in the harness's plan mode, which was that flow's checkpoint — and that project keeps working exactly as before. This is the general rule from §2.8 in its concrete form — the machine-global helper stays compatible with every baseline on the machine, and the per-project artifact carries the switch.

The helper also reads the task's **lane** (§2.13) here, and opens the session on `/cdd-small-change` instead of `/cdd-plan` when the record marks the task small *and* the worktree carries that command. Every other case — no marker, no record, a project that ships no such command, a helper too old to look — leaves `/cdd-plan` (§2.13). Routing before the session starts keeps each command at one behaviour (ADR 0006).

### 3.2a Small-change lane: `/cdd-small-change` (on the new worktree)

For a task whose finished diff can be stated before any exploration, the plan/implement pair is ceremony: there is nothing to explore, and no reasoning worth carrying between two windows. The small-change lane replaces both sessions with one that takes its own approval of the concrete change and then makes it. Everything around it is unchanged — the handoff, the worktree, the PR, the review round, the teardown — so this shortens the middle of the cycle, never the review.

Which lane a task takes is decided once, by the human, at the end of the handoff session (§3.1, checkpoint 2). `/cdd-next-step` applies one heuristic and recommends:

> If you can state the finished diff in one sentence, before any exploration, it's small. If in doubt, take the standard lane.

Two bounds, and both must hold. **Discovery**: there is nothing to find out — that is the one-sentence test. **Durability**: there is no reasoning worth carrying into the next window, since this lane writes no plan file. The bar is **not line count**. Qualifying work: ticking a roadmap box; a typo; adding a roadmap phase; adding a small utility script whose behaviour you can state in full; a mechanical rename across a few files. Not qualifying: a three-line change whose consequence you would want reasoned about; a multi-file change you can specify in a sentence but could not justify without explanation. A task that needs research — anything to look up outside the repo — fails the discovery bound by definition, so this lane never researches; such a task takes the off-ramp below.

The session **recommends and the human decides**, in either direction and unconditionally — including declaring small a task the heuristic did not. A wrong call either way costs a session start or a window, never a gate (ADR 0006).

The **off-ramp**: `/cdd-small-change` re-applies the heuristic once it has the handoff in front of it, and if the task is not small it stops, writes nothing, and hands to `/cdd-plan` in the same worktree. A small-change handoff is thin (§2.6) but not deficient: `/cdd-plan` reads `## Requirements` and `## Notes` and never needed an `## Implementation prompt`, so nothing has to be regenerated to escalate.

Otherwise the session states the concrete change in short — what it does and why — takes approval — this is checkpoint 3 in its lane form (§4) — makes it, updates the docs and the roadmap, runs the check runner whole (§2.14; no per-diff gate selection), fixing what a failing gate reports within the approved change and re-running it (ADR 0032), commits locally per §2.11 — a small defect outside the task with one clear fix is fixed too, in its own commit and without a new approval, and one that needs a decision is reported (ADR 0025) — and advances the state record to `implementation_done`. It never passes through `plan_written`, a non-event for every consumer; that, and the routing mechanics, live in `doc/architecture/shell-helpers.md`.

### 3.3 Plan session: `/cdd-plan` (on the new worktree)

Reads the handoff and rebuilds its context from the roadmap and the architecture/feature docs. It then **explores** — reading the source it will change, as the task needs. Exploration is a named step rather than an implied one, because its only output is the plan file (§2.15).

What lies outside the repo — the web, vendor and library documentation, the state of the art on the task's topic — is the **research phase**, the step after exploration. Its depth comes from the handoff's `## Research` section (§2.6), set by the human at checkpoint 2; when the handoff is silent, the planner chooses. It runs in web-only `cdd-researcher` subagents (§2.17), one per independent question, each given a firewalled brief and nothing else of the planner's context, under per-tier hard caps that are limits, not targets. Research asks only what the repo cannot answer, and a real design choice is asked blind, without the planner's preference. Once the approach is drafted, a fresh researcher verifies it: it re-checks each finding's source and answers the outside facts the draft assumed without one that are new, rarely used or version-specific. Each kept finding lands in the plan's `## External findings` with a disposition (§2.15); the raw digests are not kept. Briefs, tiers, caps and reasoning: `doc/architecture/adr/0015-research-as-a-phase-of-planning.md` (CDD repo).

It settles the open questions that shape the plan, checks its plan against the handoff's `## Requirements`, and prints a **bounded digest** in chat, under the same rule (§3.1), immediately before asking for approval. That digest is what the human approves, because the plan file is written for the next session rather than for the human (§2.15).

The handoff is immutable (§2.6), so a `## Requirements` criterion the human agrees to amend or drop here is recorded in the plan instead. That record is the channel to `/cdd-pre-pr` (§3.6), which otherwise re-checks the diff against wording nobody stands behind any more and reports the amendment as a miss.

Approval is the load-bearing checkpoint, and it is an **explicit ask** — the session asks the human to approve the plan, the way the handoff session asks. The gate is a workflow rule and has to hold wherever the workflow runs, so it does not lean on an agent harness's plan mode. On approval the session writes the plan file (§2.15) and advances the state record to `plan_written` — the write that, when the sync is on (§2.13), pushes the plan onto the task ref — prints the next command, and **stops**. It edits nothing in the repo.

### 3.4 Implementation session: `/cdd-implement` (on the same worktree)

The human opens a fresh Claude Code session in the same worktree and runs `/cdd-implement`. There is no helper for this step and that is deliberate: the manual gap is where the plan file can be read or edited before anything is built.

The session reads the plan, re-reads the files the plan's file map names, implements the task, updates the architecture and feature docs and the roadmap (ticking the completed checkbox; applying pre-approved edits), runs the check runner — fixing what a failing gate reports and re-running it, only a clear fix, reporting anything else (ADR 0032) — commits its own changes locally per §2.11 (a small defect outside the task with one clear fix is fixed too, in its own commit; one that needs a decision is reported, ADR 0025), and advances the state record to `implementation_done`. The handoff's `## Requirements` remain its done-test — the one thing that survives both windows and catches a plan that misread the intent.

This session is **unsupervised**: plan approval was the implementation cycle's only checkpoint, and it has already passed. So it carries one hard rule — **if reality contradicts the plan, stop and report; never improvise.** Two cases are expected rather than hypothetical, and are called out explicitly in the command: a `/cdd-merge-base` ran in the (human-paced, possibly overnight) gap and moved everything the plan's `file:line` anchors point at; and the plan file was never materialized on this machine, which task-ref sync being off — its default (§2.13) — can cause. Neither is a licence to rebuild the task from the handoff alone.

### 3.5 Merge session (optional): `/cdd-merge-base`

Run on the feature branch when main has advanced and the feature branch needs to integrate the new state. Two-phase: a **dry run** — identify what main contains that this branch lacks, assess which files conflict and whether the conflicts look mechanical or logical, report, do not merge — then the **merge** itself, asking for clarification mid-resolution if conflicts are non-trivial. This is also where the agent can pull in improvements from main that are useful here without scheduling a roadmap task.

The approval between the two phases is **conditional** (checkpoint 4, §4). On the mechanically-trivial path — clean worktree, zero conflicting files, and nothing flagged by the dry run's scan of the non-conflicting changes — there is no decision for the human to make, so the merge proceeds automatically and is reported once, afterwards. Anything else stops for approval as before. The trivial path never adopts improvements from main: it is reachable only when the scan flagged none.

### 3.6 Pre-PR session: `/cdd-pre-pr`

A fresh session on the feature branch, started after the implementation session has closed — deliberately, so the implementation session never grades its own homework. It runs the project's check runner (§2.14) — the same gate list through the same scripts CI runs, so the verdict carries over unless a host tool behaves differently — code-reviews the diff in a read-only subagent briefed with the requirements, not the plan's reasoning (§2.17), within the code review scope `CLAUDE.md` declares or else every changed source file (§2.19), for correctness, the coding standard and the "Writing changes" rules, nothing open-ended ([ADR 0031](../architecture/adr/0031-narrow-the-pre-pr-review.md)) — checking each finding against the code before acting on it ([ADR 0039](../architecture/adr/0039-review-the-pre-pr-diff-in-a-read-only-subagent.md)), fixing a clear defect itself, one with a single obvious fix, and flagging only what needs a judgement call; a small defect outside the task with one clear fix is fixed in its own commit, and one that needs a decision is flagged ([ADR 0025](../architecture/adr/0025-pre-pr-fixes-clear-defects.md)) — and checks it against the handoff's `## Requirements` (§2.6), naming any deviation so that review does not discover it first, and reconciles four things:

- **Docs**: architecture and feature docs are compared against the actual code and fixed directly; roadmap checkboxes are ticked directly, while structural roadmap edits (add/modify/remove) are proposed to the human for approval before applying.
- **Test coverage**: each behavioural change in the diff either has a test exercising it, or the reason it doesn't is recorded — the recurring guardrail behind §2.12's tested-behaviour row. If the project has no test harness yet, the step notes the untested change and confirms that standing up tests is tracked on the roadmap; it does not invent a framework.
- **CI**: a conditional improvement proposal, only when the change genuinely surfaces a gap the existing CI doesn't cover. The default is silence.
- **Workflow improvements**: a conditional check for something the task revealed about how the project works that no artifact captures — a constraint that belongs in `CLAUDE.md`, a convention applied from inference rather than from the coding standard, a manual step no doc describes. Where it lands is the human's call, asked once with a recommendation: an edit applied now, a roadmap item, or — when it looks general enough for any CDD project — an issue filed against the CDD repo. This is the discovery-time channel of §1's self-improvement commitment. It judges from the task in front of it — this diff, this session — and never scans earlier PRs; a gap visible only from review feedback belongs to §3.8. Deliberately not a standing log: the discovery lands in machinery that already exists. The default is silence; the step records and never blocks.

Output is a ✓/✗ checklist, with words only on ✗, and a line per defect it fixed; a gate whose tool is missing is a fail. When the session edited any file after its first run, the check runner runs again before the commit, and the summary reports that run (ADR 0039). Everything flagged or failed, upstream drift aside, and any change already in the tree on entry is then settled with the human in one question, each with a recommendation and what happens if it is left, before the commit and the PR (ADR 0025). The session then auto-commits its review fixes and reconciliation edits locally per §2.11, and ends with the PR. When the branch already has an open one, the session pushes to it without asking, once nothing on the checklist is wrong, and corrects its description where the branch made it wrong or incomplete (ADR 0049). Otherwise opening one is optional and human-gated: a yes/no question that says yes pushes the branch; on yes, a read-only subagent (§2.17) prepares the PR from a clean context — the checks, the title, the body and its close lines — and the session pushes the branch and opens the PR through the resolved code host (§2.16), asking once more first only when a recorded issue would stay open after the merge or no record was found (ADR 0040). The body carries one close line per issue reference recorded on the task's state record (§2.13), phrased by the resolved tracker (§2.16) — none, said once rather than guessed, where the tracker declares no way to phrase one — except for an issue it judges this PR does only in part, or cannot tell: that one is marked partial on the record without asking and referenced without closing, said in one line at the confirmation, where the human can reverse it (ADR 0024). An issue the PR promotes to a roadmap phase counts as done, not partial (ADR 0021). A close line is a string, not a guarantee, so the session says which case applies before it asks — the three cases are in `doc/architecture/capability-adapters.md`. With no usable record there are no close lines at all, which the session says at the confirmation step rather than opening a silently incomplete PR. `/cdd-pre-pr` never opens a PR without explicit confirmation.

### 3.7 PR review and merge

The PR is opened from §3.6's opt-in step or by the human opening it by hand. The human reviews (with full Claude assistance if desired, but in a fresh session) and merges. Squash-merge is the default; the worktree helper handles squash-merged branches as a first-class case.

### 3.8 PR-review session (optional): `/cdd-process-pr`

Run on the feature branch when a review has left comments. A fresh session reads the open PR's unresolved review comments and triages them: change-request, question, nit, discussion, or workflow-gap — the last being a comment that points at the project's own substrate rather than this diff, routed into an edit folded into this PR, a roadmap item, or a CDD-repo issue. The triage recommends the destination and its approval settles it, except that a CDD-repo issue is asked about separately. That route is the review-time channel of §1's self-improvement commitment. It presents the triage plan — the session's single checkpoint — then implements the change-requests and nits, answers the questions, pushes back in the reply on any change-request it judges wrong or risky rather than implementing it blindly, fixes a small defect outside the task that has one clear fix, in its own commit and outside the triage, reporting one that needs a decision (ADR 0025), and commits + pushes to the open PR branch (the auto-push exception of §2.11; rationale in §4.1), then posts the in-thread replies, which cite the pushed commit and, for a workflow gap, name where it was routed, so the reviewer sees a rule rather than only a patch. Review threads are never resolved by the command — that is the human's call during re-review. The loop can repeat across review rounds; each re-run picks up only new reviewer activity.

### 3.9 Worktree teardown

The human runs `cdd-worktree-done` from the feature worktree (§2.8), ending back on main with the branch resolved and the handoff cleaned up.

## 4. Human checkpoints

Six explicit checkpoints. The human is also free to interject at any other point.

1. **Task selection** (end of `/cdd-next-step`): the human chooses among proposed candidates.
2. **Handoff approval** (end of `/cdd-next-step`): the human approves the drafted implementation prompt and notes, the lane, and — on the standard lane — the research depth.
3. **Approval of the work** (end of the plan session, or mid-session on the small-change lane): the human approves the plan before any file is written — or, on the small-change lane where there is no plan, the concrete change itself, stated in short, before the first edit.
4. **Merge-base approval** (between dry run and merge in `/cdd-merge-base`) — *conditional*: the human approves after seeing conflict complexity, whenever there is complexity to see. Skipped only on the mechanically-trivial path (below).
5. **Roadmap edit approval** (during `/cdd-pre-pr`): the human approves proposed add/modify/remove edits before they are applied.
6. **PR merge** (after `/cdd-pre-pr`): standard GitHub PR review and merge.

These six are the gates. The agent should never proceed past a gate without explicit human confirmation. A gate is passed once: what the human approved there is not asked again ([ADR 0050](../architecture/adr/0050-one-rule-for-what-commands-print.md)).

Splitting the implementation cycle into a plan session and an implementation session (§3.3, §3.4) does not change this count either. Checkpoint 3 does not move: it is still plan approval, and the plan file is written *because* it was approved. The manual step between the two sessions (§3.4) is ceremony, not a gate: nothing waits on a decision there.

The **small-change lane (§3.2a) does not change this count either, and changes only checkpoint 3's form**. Checkpoints 1, 2, 4, 5 and 6 fire exactly as they do on the standard lane: `/cdd-next-step` and `/cdd-pre-pr` both still run, the PR is still opened and still reviewed. Checkpoint 2 in fact does one more thing — it is where the lane itself is chosen. Checkpoint 3 still fires, still before anything is written, and is still an explicit ask; what changes is what the human is approving, a stated diff rather than a plan file, because on that lane there is no plan file to approve. Reasoning in `doc/architecture/adr/0006-small-change-lane.md` (CDD repo).

The **research phase (§3.3) does not change this count either.** It runs inside the plan session, before checkpoint 3, which still fires and still gates the plan; its digest also says what research changed, if anything. The researchers write nothing, so no gate is passed unseen; how much research to do is itself decided at checkpoint 2.

**Command extensions (§2.19) do not change this count either.** An extension only adds; where it would skip, weaken or answer a checkpoint, the command wins and says so.

**The test guard (§2.12) does not change this count either.** Its prompt is a tool permission prompt about one edit the approved plan did not name, not a gate in the workflow; the plan's approval already covers the tests the plan names.

**Fixing a small defect outside the task does not change this count either.** Checkpoint 3 on the small-change lane and the `/cdd-process-pr` triage approve the task's own change; such a fix carries no decision, so neither covers it, and the closing report names it ([ADR 0025](../architecture/adr/0025-pre-pr-fixes-clear-defects.md)).

The auto-commits some sessions make at their gates (§2.11) do not change this count: a local, unpushed commit is reversible, so it is not a seventh gate (§2.11 rule 5). Two gates push: `/cdd-pre-pr` on the human's explicit yes to opening the PR, the push that PR needs (ADR 0038), or to a PR already open (ADR 0049); `/cdd-process-pr` under its single up-front checkpoint, described in §4.1.

Checkpoint 4's conditionality does not change the count either. It fires whenever human input is actually needed and is skipped on one path only, defined by three mechanical facts and never by the agent's own judgement: the worktree was clean, `git merge-tree` reported **zero** conflicting files, and the dry run's scan of the non-conflicting changes flagged nothing to adopt. The merge then stays local, unpushed and revertable, so the human still sees everything at the PR (checkpoint 6); the post-merge build and tests run exactly as on the approved path, and a failure is reported with the revert offered. The residual risk is that **a zero-conflict merge can still be a semantic break**. There is no auto-resolve tier and no flag to widen the path. Reasoning in `doc/architecture/adr/0004-conditional-merge-base-approval.md` (CDD repo).

### 4.1 The `/cdd-process-pr` exception

In `/cdd-process-pr` (Section 3.8) the gate sits up front rather than on each action: the human approves the triage plan (which comments will be addressed, and how) before any file is edited, and that single approval authorizes the edits, the commit, the push and the in-thread replies, with no second confirmation — the PR is already open and under review, and every change is visible in its diff and revertable. One thing falls outside it: filing an issue on the CDD repo for a triaged workflow gap is asked separately, since it publishes outside the project.

Human-in-the-loop judgment is preserved where it matters: the plan is approved before execution, and the command pushes back on change-requests it judges wrong rather than implementing them blindly. What is dropped is only repeated confirmation of the outbound actions that execute the approved plan. Review threads are also never auto-resolved — the human resolves them during re-review.

## 5. Edit rules: who edits what, when

The matrix below resolves any ambiguity about which session is allowed to touch which artifact. Columns are the session types named in Section 3.

| Artifact                | Handoff      | Plan            | Small-change       | Implement          | Merge         | Pre-PR                 | PR-review              |
| ----------------------- | ------------ | --------------- | ------------------ | ------------------ | ------------- | ---------------------- | ---------------------- |
| Roadmap (tick)          | no           | no              | yes                | yes                | no            | yes                    | yes if review-driven   |
| Roadmap (add/mod/rm)    | no           | no              | yes (pre-approved) | yes (pre-approved) | no            | yes (human-approved)   | yes (human-routed gap) |
| Architecture docs       | no           | no              | yes                | yes                | yes if needed | yes (reconcile)        | yes if review-driven   |
| Feature docs            | no           | no              | yes                | yes                | yes if needed | yes (reconcile)        | yes if review-driven   |
| CLAUDE.md               | no           | no              | yes if needed      | yes if needed      | no            | yes (reconcile)        | yes if review-driven   |
| README.md               | no           | no              | yes if needed      | yes if needed      | no            | yes (reconcile)        | yes if review-driven   |
| Knowledge base (other)  | no           | no              | yes if needed      | yes if needed      | no            | yes if needed          | yes if review-driven   |
| Code                    | no           | no              | yes                | yes                | yes (merge)   | yes (review-driven)    | yes (review-driven)    |
| Handoff file            | yes (write)  | no (read-only)  | no (read-only)     | no (read-only)     | no            | no                     | no                     |
| Plan file               | no           | yes (write)     | no (never written) | no (read-only)     | no            | no                     | no                     |
| CI config               | no           | no              | yes if in scope    | yes if in scope    | no            | yes (human-approved)   | yes if review-driven   |

The small-change column is the implementation column: the two sessions differ in what authorizes them, not in what they may touch. The plan session's researcher subagents (§2.17) are part of the plan column and edit nothing at all — not even the plan file — which their tool allowlist enforces rather than this table. The handoff and plan sessions are both read-only on the repo, and each produces exactly one artifact — the handoff file and the plan file respectively. This keeps their jobs narrow: read, discuss, write the one file. Everything else happens in the implementing and review-side sessions. "Review-driven" in the PR-review column means the edit was requested by a reviewer and covered by the approved triage plan (Section 3.8); the PR-review session initiates no edits of its own, save a roadmap item for a workflow gap the human routes there and a small fix to a defect outside the task (§3.8).

## 6. Known gaps and deferred design

Three areas that were out of scope for the first version of the template are now addressed by dedicated CDD-repo-only commands (§2.7), described in full in `doc/features/template.md`:

- **Greenfield bootstrap** → `/cdd-bootstrap`: a guided discovery session that produces the project overview (§2.5), a filled-in `CLAUDE.md`, a resolved engineering-practices contract (§2.12), and a real roadmap — each confirmed with the user, along with where issues and code review live (which becomes the project's capability bindings, §2.16) — then scaffolds the project in a single render, with no pre-filled survey phase because the docs were written through discovery. Discovery can start from a project description written beforehand: a confirmation pass that asks only about what it leaves open, after which the description can be kept as the founding document on request (§2.5). The manual fallback is `tools/bootstrap-cdd-project.sh` (recipe in `template/BOOTSTRAP.md`), which leaves the template's stubs and pre-filled bootstrap phase to be worked through instead.
- **Lightweight one-off deliverables** → `/cdd-quick-create`: a script-plus-README deliverable with none of the project substrate — no roadmap, no `doc/` tree, no per-task lifecycle. Whether a task is a *deliverable* or a *project* is decided by a shared scope-triage heuristic that `/cdd-quick-create` and `/cdd-bootstrap` both apply, each offering an off-ramp to the other when the signals point the other way (heuristic and off-ramps in `doc/features/template.md`); as with every structural choice in CDD, the command surfaces the signals and recommends — the human decides.
- **Adapting an existing project** → `/cdd-retrofit`: auto-detects *install* mode (a files-only template install) or *upgrade* mode (a three-way comparison against the baseline marker, §2.10, that applies template improvements, preserves local customizations, and surfaces general-looking ones as candidates to upstream). Both propose the project's capability bindings (§2.16). Routine changes are applied, then listed in the commit — CDD's own sections of a project's `CLAUDE.md` count as routine; a change with a clear best answer is applied and flagged as a judgement call for the PR; only what the project's intent leaves unclear is asked, and questions one answer settles are asked once. The target must be a git repo with a commit, or the run stops. No Section 4 checkpoint is weakened: the writes land on a dedicated branch that reaches the project only through `/cdd-pre-pr` and a normal PR, with an ordinary task record (handoff and state record) for resume and cleanup. Reasoning in `doc/architecture/adr/0047-apply-retrofit-changes-then-flag.md`, `0016-batch-clean-retrofit-changes.md` and `0027-ask-retrofit-only-what-decides.md` (CDD repo); per-file rules and the first-retrofit cost in `doc/features/template.md`.

Still deferred:

**Parallel-merge structure.** When two worktrees land in sequence, the second needs to integrate the first. Today this is partly automated (`/cdd-merge-base` covers it) and partly manual (the human decides when to trigger). A more structured approach, perhaps with a "second worktree must re-run pre-pr after merge-base", may be warranted once parallel work is common. The invariant is clear: a feature branch must integrate main and re-pass pre-pr before it's ready to merge.

**Template opinionation per project type.** The current template encodes the workflow, but the project-specific bits (build commands, language constraints) are placeholders. Different project archetypes (firmware, web app, library, data pipeline) probably want different opinionated defaults for those placeholders. Worth deriving from real usage rather than guessing up front.

**Versioning and fleet migration.** §2.8's rule — machine-global artifacts stay backward-compatible and capability-probe, the per-project artifact carries the switch — makes a mixed fleet *safe*, and §2.20 says how a transitional piece is marked and removed. §2.8's feature handshake and rollout-order convention cover the skew a probe cannot see and where an upgrade's order is recorded (ADR 0044). Still open: ordered, named migration files for content moves, which retrofit would apply in sequence and delete whole (first likely need: restructuring a project's docs). Per-project migration is not the gap — `/cdd-retrofit` does that job. The missing layer is the fleet above it.

## 7. The template

The template ships as a directory (`template/`) copied into a new project root by `tools/bootstrap-cdd-project.sh`: the `CLAUDE.md` skeleton, the seven lifecycle commands, the three subagent definitions (§2.17), the two hooks (`cdd-test-guard.sh`, `cdd-pr-opener-guard.sh`), the doc skeletons, `.claude/settings.json`, the helper features its commands need (`.claude/cdd-helper-needs`, §2.8), the install-dependencies script (§2.18), the contract checker `scripts/practices-check.sh` (§2.12), and the baseline marker written at render time. The full contents are enumerated in `doc/features/template.md`; the bootstrapped tree layout and the bootstrap procedure — including the one-time helper install — are in `template/BOOTSTRAP.md`. The bootstrapped tree ships no `tools/` directory: the shell helpers are machine-global installs (§2.8), not per-project files. It may carry a `.cdd/` directory of capability bindings (§2.16) — the backend choice and its coordinates, never the adapter code — and of command extensions (§2.19), which the project writes itself; the template ships no extension. `template/BOOTSTRAP.md` itself is meta-documentation and is not copied into the bootstrapped project.

A project running CDD carries the "Built with CDD" badge in its README, so a reader can see the workflow it follows and find it. The exact line ships in the template roadmap's README task (`template/doc/knowledge_base/roadmap.md`), which `/cdd-bootstrap` folds into a new project's roadmap; `/cdd-retrofit` adds it to an existing project's README. A project may remove it. Reasoning: `doc/architecture/adr/0045-built-with-cdd-badge.md`.

### 7.1 The CDD repo as its own project

The CDD repo is itself a CDD project and uses CDD on itself: the template under `template/` is content the project ships, distinct from the repo's own scaffolding at the root. This meta-pattern is deliberate dogfooding — the cleanest available demonstration of CDD's value; anything awkward about applying CDD to its own evolution is a real bug in the workflow. The two-layer structure, the drift guard between `./.claude/commands/` and `template/.claude/commands/`, and this document's own location are described in `doc/architecture/overview.md`. Downstream projects do not get a copy of this process doc; the template is self-sufficient for users who don't need the philosophy.

## 8. Adapting to a team

The workflow as described assumes a single human in the loop. A few adjustments anticipated for team use, not yet designed:

- Handoff files would need to live somewhere shared (repo-tracked under `.handoffs/`, or a shared filesystem location, or an issue tracker). Branch-keyed naming still works.
- Task selection in `/cdd-next-step` needs visibility into others' in-flight worktrees to avoid stomping. The worktree-list command would need to query a shared source.
- PR review remains a human gate, but the team needs a convention on who reviews what; the agent's PR-review pass becomes one input among several.
- Roadmap edits, especially structural ones, need a team approval mechanism beyond "the human running the session approves." A lightweight rule: structural edits go through a PR against the roadmap itself.

These extensions are tractable but deserve their own design pass once single-user usage is solid.
