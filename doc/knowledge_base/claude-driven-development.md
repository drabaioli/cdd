# Claude-Driven Development (CDD)

A human-in-the-loop workflow for building and evolving a software project together with Claude Code. The project's own files (CLAUDE.md, a roadmap, architecture and feature docs, and a small set of slash commands) drive the agentic process, and evolve with the project so that they stay useful.

This document describes the workflow itself (its philosophy, artifacts, lifecycle and rules) and nothing else. The template files are derived from it and ship alongside it.

**Document altitude.** This document says what the artifacts, contracts, invariants and checkpoints *are*, and why, never how a script implements them. Implementation mechanics belong in code comments and `doc/architecture/`; user-facing capability descriptions belong in `doc/features/`. The editing test: if a passage would have to change when a script is refactored without the workflow itself changing, leave a one-line pointer here instead.

**Rationale lives once, at its altitude.** For each artifact, contract or rule this document states what it is, one sentence of why, and a pointer for the rest. The reasoning behind a decision lives in its ADR (§2.3); mechanics, and the reasoning behind a mechanism no ADR records, live in code comments and `doc/architecture/`. Every other location, this document's own other sections included, carries the rule plus a pointer, never the argument again. The one exception is the template, which restates a rule where a downstream project has no process doc to point at (`doc/architecture/adr/0018-rationale-lives-once.md`).

## 1. Philosophy

Five commitments shape every decision in this workflow.

**The human is in the loop at every gate.** The agent never picks the next task, never approves a plan, never merges its own PR, never restructures the roadmap unilaterally. It proposes; the human disposes. The agent's value is throughput inside a clearly-scoped task and consistency in keeping docs current.

**Automate everything except decisions.** CDD drives toward maximal automation of implementation, verification, documentation reconciliation, merge mechanics and the workflow's own consistency checks, and reserves human attention for decisions. The six checkpoints (Section 4) are where automation deliberately stops. Everywhere else, a recurring manual step is a gap: convert it into a mechanism.

**The project holds itself to engineering standards as it grows.** Sound architecture, structured documentation, tested behaviour and a working CI gate are first-class deliverables, for human reference and agent context alike. CDD upholds documentation directly: the pre-PR session reconciles the docs against the code, and a change isn't done until the docs match it. The rest it instils by *mechanism and floor, not prescription*: it ships a written definition of "engineering-ready" (the engineering-practices contract, §2.12), asks at the pre-PR gate whether new behaviour is tested, and tracks the practices it does not yet enforce on the roadmap, while leaving the concrete tools, frameworks and commands to the project. At code level it prescribes only a few generic rules (§2.1).

**Context is the scarcest resource.** Each session's context stays focused on one job: choosing the next task, implementing one task, reviewing one PR, resolving one merge. Sessions hand off via files (handoffs, the roadmap, the docs) rather than by trying to share context.

**The workflow improves itself.** CDD treats its own substrate (`CLAUDE.md`, the commands, the CI and test scaffolding, the docs, the conventions) as a product under continuous revision. When a session discovers a better way to work, the improvement is routed into the project's own roadmap or conventions as a tracked change, and one general enough to help any project is surfaced as a candidate to upstream into CDD itself. Three recurring channels carry this: the pre-PR session (§3.6), the PR-review session (§3.8) and `/cdd-retrofit` upgrade mode (§6). A recurring friction that no artifact captures is a gap.

A non-goal: full autonomy. CDD amplifies a single developer (initially) by structuring how the agent participates; it does not take the human out of the loop.

## 2. Artifacts

Each artifact has a clear owner, a clear update rule and a clear consumer. Concrete skeletons for the per-project artifacts ship in `template/` (see `doc/features/template.md`).

### 2.1 `CLAUDE.md` (project root)

The entry point Claude Code reads at session start. Kept thin, an index rather than a knowledge dump: a one-paragraph project description, a key-references table pointing at the canonical docs, the critical constraints that bite within minutes, the build/test commands, and a workflow pointer (run `/cdd-pre-pr` before opening a PR; keep docs current). It also states how every change is written: in the least code, prose and structure that still delivers the best solution, changing what exists first where the change fits its purpose (ADR 0026), under a few generic rules, each aimed at a documented coding-agent mistake and carrying its limit; language-specific rules belong in the project's linter config and coding standard (ADR 0030). Updated during `/cdd-pre-pr` when build commands or top-level constraints change. An edit states the rule and points to the doc that owns the detail; it never extends a list of what the project has or does. Module layout and architecture live in `doc/architecture/` instead (ADR 0034).

### 2.2 The roadmap (`doc/knowledge_base/roadmap.md` or similar)

A checklist of tasks, grouped into phases, each phase ending with a milestone statement. It is at once a plan, a progress log and a context document for future sessions: if it drifts from reality, the workflow loses its anchor.

Three rules govern it:

1. **The handoff session never edits the roadmap file.** It records desired edits in the handoff for the implementation session to apply, because it runs on main, which is protected from direct edits.
2. **Roadmap edits beyond ticking a checkbox require human approval.** Adding, removing, or splitting tasks; restructuring phases; reordering priorities: the agent proposes, the human approves.
3. **Every item stays terse, pending and completed alike.** An item reads like a PR title or barely more, and fits in **200 characters** including the checkbox prefix, because every session loads the roadmap (ADR 0005). Tick the box; annotate only what no other artifact (commit, PR, docs) will carry, such as a deferred sub-item, a surprising caveat or a scope change, in one short clause after a semicolon, never a restatement of the work. A pending task's scope belongs in an **issue** in the project's tracker, referenced on the line (`/cdd-next-step <ref>` sources a task straight from one); implementation-time detail belongs in the handoff. An ADR is written when a decision is taken, never as a store for pending scope, and there is no separate backlog document: the roadmap is the source of truth. The cap is a gate (§2.14) where the project has a check runner; this repo's is `scripts/roadmap-length-check.sh`. The bar is stated in full, with an example, under "Annotation conventions" in the roadmap itself.

### 2.3 Architecture docs (`doc/architecture/`)

"What the system is now," structurally. Updated continuously by the implementation session as it changes the system, and reconciled by `/cdd-pre-pr` against the diff. A fresh session rebuilds its mental model from these docs, so if they are wrong, its plans will be wrong.

The directory is an index plus per-topic documents. **`index.md` is a pointer list only**: one link per document with a one-line summary, never content, so that a session reads the index and then loads only the documents relevant to its task. A top-level `doc/index.md` points at the architecture, features and knowledge-base directories, so a session can navigate the whole doc tree from one file.

Architecture decision records (ADRs, Nygard style: Title, Status, Context, Decision, Consequences) live at `doc/architecture/adr/NNNN-short-title.md` and are listed from the index. They are the one home for decision records of every kind (structural, design or tooling) and for each decision's reasoning; other documents state the decision and point to it. Write a new one only for a significant decision that no existing ADR covers: one that shapes structure, an interface or the workflow, or is costly to reverse, and whose why the code and existing docs don't show. A small choice gets none. A refinement of a decision an ADR records amends that ADR in place: edit the passage it changes and add a dated note to its Status saying what changed; git keeps the old text. A significant decision that reverses or replaces all or part of an ADR gets a new ADR and a Status update on the old one (why: ADR 0026).

### 2.4 Feature docs (`doc/features/`)

"What the system does," from a capability/user perspective: one doc per significant feature, created or updated by the implementation session whenever a feature changes in a user-visible way, and reconciled by `/cdd-pre-pr`. They tell human readers what the system does today, and the agent what contract a refactor must preserve. The same index convention as architecture docs applies. New feature docs start from the copy-me skeleton `doc/features/feature-template.md` (summary, surface, behavioural contract, inputs and outputs, observable failure modes) and drop a section that has nothing to say rather than padding it.

### 2.5 Knowledge base (`doc/knowledge_base/`)

Project metadata and history: the roadmap, the project overview, the coding standard, the engineering-practices contract (§2.12) and investigation notes. Decisions go in ADRs instead (§2.3). Mostly append-only: investigation notes stay as written even when a later decision overturns their conclusion.

The **project overview** (`project-overview.md`) is the exception to append-only: a living charter, read first by a fresh session and kept current, that says what the project is, why it exists, what it does and explicitly does not do, its constraints and its architecture intentions. A **founding document**, by contrast, is the investigation that led to creating the project; after bootstrap it is *not* kept current but preserves the reasoning trail, while durable structural description migrates into `doc/architecture/`. `/cdd-bootstrap`, given a project description written beforehand, keeps it as the founding document, unchanged, only when the user says so (default no; ADR 0043). (This repo's own `claude-driven-development.md` is the special case where the founding document is also the shipped product, so it *is* kept current.)

The **coding standard** (`coding-standard.md`) starts from the one the template ships: a page of language-neutral rules on names, comments, types and formatting. The project owns it, changes any rule and adds its own language rules; `CLAUDE.md` links it, and sessions read it before writing code. A project that already has a standard keeps it, and `/cdd-retrofit` adds the rules it lacks (ADR 0030).

### 2.6 Handoff files (`~/.cdd/handoffs/<repo-name>/<branch>.md`)

The contract between the handoff session and the plan session. Lives outside the repo, namespaced by repo so multiple CDD projects don't collide; branch-scoped and ephemeral: created by `/cdd-next-step` (or by `/cdd-retrofit`, for its own branch), immutable from then on, consumed by the first prompt of the plan session, deleted when the branch is deleted. Two siblings share its lifecycle: the **state record** (`<branch>.state.json`, §2.13) seeded beside it, and the **plan file** (`<branch>.plan.md`, §2.15) written later by `/cdd-plan`.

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

The implementation prompt includes only context the plan session cannot recover from CLAUDE.md, the roadmap or the architecture docs. Restating project conventions is forbidden. It carries no standing instructions about planning, committing or advancing the state record; those live in the command files (§3.3, §3.4). Open questions deferred to the plan session are listed in Notes.

**Requirements** are observable acceptance criteria, what a reader could check on the finished change, never design. `/cdd-plan` checks its plan against them, `/cdd-implement` treats them as the done-test, and `/cdd-pre-pr` reconciles the diff against them instead of inferring intent. State as few as possible, typically 3–6, and never more than 10: the **cap** stops the handoff session inflating into a requirements interview, so a criterion that cannot be stated cheaply here is a deferred question for the plan session, recorded in Notes. The **floor is 1**, because `/cdd-pre-pr` has nothing to reconcile against an empty section: even "tick one box" gets a criterion, one that says what must *not* also change. A small-change handoff (§3.2a) normally carries one or two.

**`## Research`** sizes the plan session's research phase (§3.3): a depth tier (`none`, `light`, `standard` or `deep`) and the questions research must answer. On a standard-lane task the handoff session recommends it and the human sets it at handoff approval (checkpoint 2), as with the lane. It is **optional**: leaving it to the plan session is a valid answer, and an absent section means exactly that. A small-change handoff never carries one (§3.2a).

A **small-change handoff omits `## Implementation prompt` entirely**: the requirements already say everything such a change has to say, and a section restating them could drift from them.

The heading `## Implementation prompt` is **frozen**: never renamed, though not always present. An older worktree helper's first prompt names it verbatim, even in an up-to-date project, so keeping it lets that pairing fall back to the un-split flow, while a rename would leave the prompt pointing at nothing.

### 2.7 Slash commands (`.claude/commands/`)

Project-level Claude Code slash commands. They are declarative: they describe what to do, while orchestration (worktree creation, branch lifecycle) lives in the shell helpers (§2.8). CDD ships seven commands in the per-task lifecycle:

- `/cdd-next-step`: the handoff session (§3.1).
- `/cdd-plan` and `/cdd-implement`: the plan and implementation sessions of the standard lane (§3.3, §3.4).
- `/cdd-small-change`: the small-change lane's one session, in place of those two (§3.2a).
- `/cdd-merge-base`: side-loop when main has advanced (§3.5).
- `/cdd-pre-pr`: the pre-PR session (§3.6).
- `/cdd-process-pr`: side-loop after the PR is reviewed (§3.8).

A project never edits a shipped command (§2.19).

Three further commands exist in the CDD repo only: `/cdd-bootstrap`, `/cdd-retrofit` and `/cdd-quick-create` (Section 6). Each operates *on* a target from a CDD-repo session, so the template ships no copy; `scripts/command-drift-whitelist.txt` records this justified drift.

### 2.8 The worktree shell helper (`cdd-worktree`)

A single, project-independent bash helper provides six commands, the same script for every CDD project, with everything project-specific (repository name, default branch, handoff directory) derived at runtime. Mechanics for all of them: `doc/architecture/shell-helpers.md`.

- `cdd-worktree <branch>`, run from the main worktree (whatever branch it is on), creates a worktree for `<branch>` and launches Claude Code in it, with the suggested first prompt already submitted (§3.2). Requires a handoff file to exist. It cuts the new branch from the task's recorded base branch (§2.13). `--no-launch` creates and enters the worktree and prints its path and the next command without launching anything; `--launch <cmd>` launches another command in place of Claude Code.
- `cdd-worktree-done`, run from a feature worktree once the PR has landed or the branch is abandoned: removes the worktree (never a dirty one, nor one whose submodules hold commits found nowhere else) and the branch, force-deleting only one whose merged PR the code host confirms and otherwise asking; then, only if the branch was deleted, the handoff, plan file and state record. After a confirmed merge it closes the task's recorded issues and links the merged PR on them, leaving a partial one open (§2.13); a failed close keeps the record for `cdd-worktree-gc`. It can also run unattended (`--non-interactive`), for an agent or a script, and then refuses instead of asking.
- `cdd-worktree-list`, lists active handoffs with worktree/branch/PR status, telling a task not started yet from a merged one left for `cdd-worktree-gc`.
- `cdd-worktree-gc [--force]`, the backstop for `cdd-worktree-done`: reaps the handoff, plan file, state record and synced per-task ref (§2.13) of every task whose PR has merged, and only those, first closing its recorded issues as `cdd-worktree-done` does. It is dry-run unless `--force`; a task whose local branch the merged PR does not contain (a reused branch name) is kept.
- `cdd-worktree-resume [<branch>]`, picks up a task started on another machine that has only a clone of the repo: recreates a worktree tracking an **existing remote branch** and names the command the task's lane and stage call for: `/cdd-small-change` for a small-change task not yet built, `/cdd-implement` for a task parked at `plan_written`, otherwise `/cdd-process-pr`, `/cdd-merge-base` or `/cdd-pre-pr`. With no argument it lists the resumable remote branches. It launches nothing by default and takes the same two flags; `--launch` alone launches Claude Code on the next command when there is a single one. It also fetches the task's synced files (§2.13), best-effort; without them the task still resumes, but one parked at `plan_written` has no plan here to implement from.
- `cdd-retrofit-at-stop <target>`, run from the CDD repo's main checkout: opens `/cdd-retrofit` on a project in a separate CDD checkout at the oldest upgrade stop the project is not past (§2.20). It reuses a checkout already there, and prints the command that removes it but never removes it itself.

The rule for this and every other machine-global artifact:

> **A machine-global artifact must work against every project baseline present on the machine; the per-project artifact carries the switch.**

One version of the helper serves every project on the machine, while projects are retrofitted one at a time. So where behaviour must differ, the helper **probes the ground truth rather than assuming or versioning**: it asks the worktree it is standing in whether that project has a given command file. Everything else stays **additive**, inert where no project uses it yet. A workflow change that needs both sides ships global-first, then per-project, in any order. A probe cannot cover an older helper under a newer project, so each project names the helper features its commands need in `.claude/cdd-helper-needs`, shipped and upgraded with the commands, and `cdd-worktree` and `cdd-worktree-resume` print one line naming the update command when the helper lacks one, and nothing otherwise. A change that adds a needed feature, or changes what an outside consumer reads, records its rollout order in its PR description (ADR 0044). A compatibility branch kept for older baselines is a transitional piece (§2.20).

The helper installs itself once per machine with one command (`tools/cdd-worktree.sh install`, which installs the task-state helper too) and then serves every CDD project with no per-project setup. Like `git`, it is a machine-global toolchain dependency: newest wins, never pinned per project, since pinning would reintroduce the conflict one shared helper avoids. Its contract with projects is the command names above plus the `~/.cdd/handoffs/<repo>/<branch>.md` layout, and grows only additively; a change to that shared state ships as a one-shot migration inside `install`.

The helpers also hold one invariant, which prevents losing in-flight work and accumulating stale handoffs:

> Handoff deletion is tied to branch deletion. Branch deletion is tied to "merged, or human explicitly approved discard." A handoff is never deleted while its branch still exists.

A second, equally project-independent helper, `cdd-state` (`tools/cdd-state.sh`), manages the per-task state record (§2.13). Its own contract is `seed` / `set` plus the `<branch>.state.json` layout, and a read-only `list --json` for other tools. The worktree helper only *deletes* the record.

A third, `cdd-extensions` (`tools/cdd-extensions.sh`), manages command extensions (§2.19): it installs a package from GitHub after showing a summary and asking, with the full text one step away, switches it on for every project or one, adds the allow rules a package declares after a separate yes and takes them back, sets the order, copies one into a project, and tells a command which extension files to follow and what is wrong with them. Its contract with projects is that last query, plus the layout of `.cdd/extensions/`. What it keeps for the user is plain files and links in `~/.cdd/extensions/`. The worktree helper's install brings it along.

The helpers check for their required tools at install and before each command changes anything (§2.18).

### 2.9 The two-identifier model

Every CDD project carries two distinct identifiers, encoded as separate placeholders so substitution can't conflate them:

- **`<PROJECT_NAME>`**: the display name, used in document titles and prose. May contain spaces and mixed case. Example: `Sprint Planning Automation POC`.
- **`<PROJECT_DIR>`**: the directory and repo slug, used as the working tree's directory name. May be CamelCase (e.g. `PyGroundControl`) to match the actual repository folder. The handoff-directory namespace (`~/.cdd/handoffs/<repo>/`) is not substituted from it but derived at runtime from the main checkout's folder name; only the template's settings permission paths carry it, and they match while the folder keeps its bootstrap name.

The bootstrap script replaces both wherever they appear.

### 2.10 The template baseline marker (`.claude/cdd-baseline`)

Every bootstrapped or retrofitted project carries a one-line marker file holding the commit hash of the CDD repo the template was rendered from. It anchors `/cdd-retrofit`'s upgrade mode: the three-way comparison against it distinguishes "the CDD template evolved" from "the project customized this file". Upgrade mode requires it; a project without a usable one is stopped with how to write one rather than compared without a base. The baseline also decides whether a project must first pass an upgrade stop (§2.20). Details in `doc/architecture/bootstrap-and-retrofit.md`.

### 2.11 Commit conventions

Several sessions auto-commit at their gate, so that none leaves a dirty tree for the next one to inherit. Five rules keep this non-disruptive:

1. **A gate commits only the changes it produced**, adding them by path, never `git add -A`. A change it did not make is surfaced, never committed; `/cdd-pre-pr`, which records the tree on entry, asks what to do with changes already there and commits them only on the human's word. Where the project has a check runner the rule can be a gate (§2.14); this repo's is `scripts/staging-check.sh`, which scans its prompts' shell blocks.
2. **Auto-commits are local, with no push.** Two sessions push: `/cdd-process-pr` (§3.8), to the open PR's branch, under its single up-front checkpoint (§4.1); and `/cdd-pre-pr` (§3.6), which pushes the branch on the human's yes to opening the PR (ADR 0038), or without asking when its PR is already open and nothing is wrong (ADR 0049).
3. **Messages follow the project's own commit conventions** from `CLAUDE.md`, including the `Co-Authored-By` trailer.
4. **Each gate says what it committed** in its closing summary.
5. **An auto-commit is not a checkpoint.** Local and unpushed is reversible; the six checkpoints (§4) are unchanged by it.

Which sessions auto-commit: `/cdd-implement` (§3.4), `/cdd-small-change` (§3.2a), `/cdd-pre-pr` (§3.6) and `/cdd-process-pr` (§3.8). `/cdd-merge-base` (§3.5) produces a merge commit and enforces a clean tree before merging.

### 2.12 The engineering-practices contract (`doc/knowledge_base/engineering-practices.md`)

The project's engineering floor, written down. Each practice is marked one of three ways:

- **Enforced**: it names the gate(s) of the project's check runner (§2.14) that hold it on every change. A practice no runner gate holds is not Enforced, however mechanical it feels. If an enforced practice is failing, `/cdd-pre-pr` reports it and the change is not ready.
- **Upheld**: held on every change by a named mechanism other than a runner gate: the code host's CI or branch protection, a CDD command's step (`/cdd-pre-pr`'s reconciliation), a Claude Code hook or deny rule. Weaker than Enforced: CI alone catches a change only after the push, and a command's step or a hook misses a change made outside a session or on a machine without the hook (ADR 0028).
- **Expected**: the project is committed to the practice but has not yet mechanized it, and tracks it as a roadmap task until it becomes enforced or upheld. It is a promise with a due date, not an opt-out.

A section whose practices differ splits its marker into parts, each with its own marker; there is no "partially enforced" marker. A practice moves from expected to enforced or upheld in the same change that lands its mechanism. Every project checks its contract with a gate: CDD ships the checker (`scripts/practices-check.sh`), which the project's runner registers, and which also fails a status marker left unfilled (ADR 0028, ADR 0029).

The contract is deliberately generic and language-agnostic: it names *what* the floor is and carries placeholders for the project's own commands, never a shipped CI or lint config. The canonical practice set lives in the template skeleton, `template/doc/knowledge_base/engineering-practices.md`; new practices are added as the project matures, and a row that genuinely does not apply is dropped with a recorded reason, never silently. The contract is resolved when the project starts, by asking what the project commits to, not what it already has; on a greenfield project most rows therefore resolve to *expected*.

Test protection is held by a hook CDD ships, the **test guard**, rather than by a gate: an edit to an existing file under the contract's declared test paths asks the human first unless the approved plan's file map names it; a new test file is not held, and neither is an edit made through the shell (ADR 0033).

### 2.13 Per-task state record (`~/.cdd/handoffs/<repo>/<branch>.state.json`)

A small JSON sibling of the handoff (§2.6), with the same directory, `<branch>` basename and branch-scoped ephemeral lifecycle. It records where a task sits in its lifecycle (`stage`), its PR number once one exists, the task's **base branch** and, append-only, the chain of Claude Code sessions that have worked it, so a session can be found and resumed (`claude --resume <id>`). The base branch, lane, issue references (with their partial mark) and `x-` keys are all additive and optional. The schema and the stage-to-writer mapping live in `doc/architecture/shell-helpers.md`.

**Base branch.** **Every branch has exactly one base**, the one it was cut from and merges back into. `/cdd-next-step` records it when it seeds the record, defaulting to the branch then checked out (so gitflow and recursively stacked branches capture their real parent), and it never changes thereafter. `cdd-worktree` cuts the new branch from it; `/cdd-merge-base` and `/cdd-pre-pr` target it. A record without one falls back to the platform default branch (`origin`'s HEAD, else `main`), so single-integration-branch projects need no configuration.

**Lane.** Which of the two build paths the task takes (§3). `/cdd-next-step` writes it once at scoping, on the human's decision, and it never changes thereafter; `cdd-worktree` and `cdd-worktree-resume` route on it. A missing or unrecognised value means the standard lane, whatever the cause. The degrade is deliberately one-directional: a missing marker costs a window, while a marker fabricated by inference could skip a gate (ADR 0006).

**Issue references.** On an issue-driven task (§3.1), the list of references it was sourced from, as strings, since a reference's shape is the tracker's. `/cdd-pre-pr` reads it for the close lines and `/cdd-next-step` to hide items already in flight; absent means none recorded, so no close line. Unlike the base branch and the lane it is **amendable**, since a task can turn out to close a second issue and nothing routes on it. When `/cdd-pre-pr` judges that the PR does only part of an issue, or cannot tell, it marks that reference **partial**: the issue is then referenced, not closed, in the PR body, gets only the merged PR linked after the merge, and stays open for a later `/cdd-next-step <ref>`. Without a mark every reference closes, and the mark is rewritten whole each time it is judged (ADR 0024).

**Per-repo marker.** The same directory carries one machine-local file that is not task-scoped, `repo.json`, naming the repo's main worktree, so a repo stays locatable once its tasks are all merged and reaped. It is written by `cdd-state` (and by the bootstrap script for a fresh project), advisory like the record, and never synced across machines.

**Advisory.** A consumer that finds the record missing or stale falls back to inferring state from handoffs, branches and `gh`, and a writer that finds it missing does not fabricate one: only a task's creator seeds it (`/cdd-next-step`, or `/cdd-retrofit` for its own branch). Writes go through the `cdd-state` helper (§2.8), which no-ops on a missing record rather than failing the workflow; each slash command calls it at its own stage transitions. A missing `jq` is a missing required tool, and stops (§2.18).

**Task-ref sync.** The task's files can sync across machines. That is **off by default**, and all of them then stay on the machine that wrote them: the human turns it on with `git config cdd.syncTaskRef true`, per clone or `--global`, for a private repository only. On, every write also pushes the handoff, the plan file and the record to a per-task ref, which `cdd-worktree-resume` materializes on the picking-up machine, best-effort: with no remote to reach it stays local (ADR 0022).

**Extension namespace.** Top-level keys prefixed `x-` belong to whatever extends CDD on this project (§2.16), and CDD's own logic never reads one, so a field CDD adds later can never collide with an extension's. Adding an `x-` key takes **no `schema_version` bump**. **A write of one field never rewrites the rest**, so an extension's field, or a newer CDD's, survives every lifecycle write; the `state-extension` gate pins it. The writer is `cdd-state set-field`.

**Unknown stages.** A consumer should tolerate a `stage` it does not recognise and degrade to inferring, and a new stage is added as a plain enum value rather than by bumping `schema_version`, because a version mismatch invalidates every record on the machine (`doc/architecture/shell-helpers.md`).

**The PR floor.** Once a PR is recorded, the stage **never drops below `pr_open`**; otherwise a command re-run after the PR is up would make the task read as never having reached review. A write below the floor is held: the stage stays where it was, while the session entry still records what actually ran. Before a PR exists there is no floor, and a PR opened by hand and never recorded gives none (ADR 0017).

### 2.14 The check runner

One command that runs every gate the project has, and is the **sole source of the gate sequence**, because a pre-PR session that runs only some of the gates leaves the rest to fail after the PR is open, when they cost most. `/cdd-pre-pr` and CI invoke the same runner. CI never holds a list of its own, and keeps only platform-specific setup in its config: it calls the runner whole, or, when gates are slow, **fans out** over it, one job asking the runner for its gate list and one parallel job per gate. So every runner has a **list mode**, printing its gate names one per line, each name the line's first field, and runs one gate by name; the contract checker (§2.12) reads the same list. It is declared once, in `CLAUDE.md`'s build-and-test section, and every command that runs gates reads it there (§2.19). Adding a gate to the runner is the only way to add one.

The guarantee is **same list, same scripts**: CI runs the same gates through the same scripts as a local run, but its verdict can still differ, because host tools do (ADR 0013). So gate scripts keep to behaviour every assumed tool shares, checked mechanically where that is cheap, and the project names the tools it assumes in its engineering-practices contract (§2.12).

The runner is **host-direct**: it assumes no container and pins no toolchain, so the host must carry every tool the gates name. **A missing tool is a failure, never a skip**, locally and in CI alike, and for a gate script run on its own: the gate fails without running, naming the tool, because a skip is read as a pass (ADR 0013). **Tool detection is per gate** and the run is not fail-fast, so one run gives every gate's verdict and lists every tool to install.

Every project's gates are its own, so CDD ships no runner; the one gate script it does ship is the contract checker (§2.12). A runner's own conventions belong in the project's architecture docs; this repo's live in `doc/architecture/overview.md`, with `scripts/ci.sh` as the worked reference.

### 2.15 Plan files (`~/.cdd/handoffs/<repo>/<branch>.plan.md`)

The contract between the plan session (§3.3) and the implementation session (§3.4). A third branch-scoped sibling of the handoff (§2.6) and the state record (§2.13), written by `/cdd-plan` on plan approval and reaped when the branch is deleted.

Every task artifact in that directory is a **flat, branch-named sibling** (`<branch>.md`, `<branch>.plan.md`, `<branch>.state.json`), told apart by suffix alone. Since the plan shares the handoff's `.md` extension, **the shell helpers enumerate that directory in exactly one place**, which filters, with `/cdd-next-step`'s prompt-side scan as the one named exception (`doc/architecture/shell-helpers.md`).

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
<the handoff's deferred questions and the answers agreed here — each answer the decision, not its reasoning (ADR 0039) — plus any departure from the plan or the `## Requirements` the human agreed to, then or later: what it said and what replaced it — or "None">

## Doc and roadmap edits
<architecture/feature/CLAUDE.md edits and roadmap ticks the implementation must apply>

## Verification
<which check-runner gates to run, which assertions or tests to add or extend>
```

The file map is also the approval the test guard reads (§2.12): every existing test file the plan changes is named there by its repo-relative path, and in the digest.

The plan is written **for the implementing session, not for the human**, who approved it against the bounded digest printed in chat; `## Summary` carries that digest verbatim, for orientation before detail. One rule governs it:

> **Cite what's in the repo, quote what isn't.** A fact from repo source is cheap for the next session to re-derive, so the plan records a `file:line` pointer plus the one-line conclusion drawn from it. A fact from outside the repo — a web search, vendor documentation, an API's semantics, a version quirk — cannot be recovered without repeating the search, so it is recorded verbatim with its source. Dead ends are the same class: unwritten, they are re-explored at full cost.

Everything the plan session learned and did not write down dies with it.

Each external finding also carries a **disposition**, what the plan does with it: *adopted* (naming the Approach step it shapes), *rejected* (with the reason; a rejected approach also gets a `## Dead ends` line), *to verify* (with a matching `## Verification` line, so the implementing session checks it), or *context only*. A finding without one is not done: the implementing session cannot tell a fact the plan rests on from background.

Being a file rather than a transcript, the plan is **human-editable** before implementing (§3.4) and **durable**: a session that dies after plan approval loses nothing. Unlike the handoff it is mutable, so a machine picking the task up takes the plan whenever it takes the state record it travels with.

### 2.16 Capability adapters (`.cdd/`)

An executable the project commits that stands in for an external service CDD talks to (a tracker, a code host, a notification channel), so that a project on Jira or GitLab adapts CDD by adding a file rather than by editing a shipped prompt, which would make every install a fork (ADR 0007).

An adapter is justified only when a CDD script or structured workflow step consumes the backend's output. A backend that only Claude reads, as prose, such as reference docs, is not a capability: the project's own MCP server serves it, plus a `CLAUDE.md` line saying what lives there and when to look (ADR 0009).

The namespace is **fixed**: `.cdd/`, one executable per capability, each named for the role it fills, because an adapter must resolve identically from a prompt and from a shell helper, which has no LLM to read `CLAUDE.md` with. Discovery is simply whether that file exists; one that exists but is not executable is broken, not absent. There is no config format, no parser and no registry. `.cdd/extensions/` is not a capability (§2.19).

Every adapter answers one mandatory **`describe`** verb, which says what it is bound to: a conformance gate checks an adapter against it, and an external consumer reads it to see which backend a repo uses.

Resolution is a ladder, **project (`.cdd/`) → machine (`~/.cdd/adapters/`) → nothing**, with four cases:

- A **missing** adapter falls through to the next rung.
- With **nothing installed** the feature is skipped with one line naming `/cdd-retrofit`, or, where the feature is the whole point of the invocation, the command stops with that line. No command falls back to `gh` (ADR 0012).
- An **installed but broken** one stops with one line naming it, and **no lower rung is tried**, because an installed adapter declares which backend the project uses (ADR 0010).
- A **verb the adapter does not support** is not an error: the caller skips that feature.

The machine rung serves a shop with many repos on one backend; a call it serves says so in one line where it is made, while the project's own adapter serves silently (ADR 0023). How far "stops" reaches at each call site, and the announcement rule in detail: `doc/architecture/capability-adapters.md`.

CDD **never stores, reads or proxies a secret**. Authentication is whatever the underlying tool already does, and the committed file carries coordinates only: it may name an environment variable, never contain one.

**The installers write a project's bindings.** `/cdd-bootstrap` asks where issues and code review live; `/cdd-retrofit` detects the backends from the target and proposes them. Neither writes anything without approval, neither replaces a binding the project already has with a new one, and both write the project rung only, never the machine rung, and never a secret. Upgrade mode keeps an existing binding's text current with CDD while its backend and coordinates stay the project's (ADR 0036). A binding names the backend and its coordinates; the adapter code it runs installs machine-globally with the shell helpers (§2.8), so a clone on any machine works once those are installed there, and a missing adapter body is a broken adapter: a stop, not a fall-through (ADR 0011). A backend CDD ships no adapter for gets no binding, and the issue and PR features skip until one is bound.

What an extension is allowed to substitute is bounded by one rule:

> An extension may **replace** anything CDD already treats as external — issues, PRs, CI, notifications, review. It may only **mirror** what CDD treats as in-repo substrate — roadmap, architecture/feature docs, ADRs, handoff.

The roadmap is ticked in the same commit as the change (§5), reconciled against the diff (§3.6) and structurally edited only through a PR, and relocating it breaks all three (ADR 0007). So a roadmap mirrored into a doc backend is fine; a roadmap sourced from one is not.

What only an extension knows, and could neither derive from the repo nor fetch again from the backend, such as a notification's message id or a requirements-tracker link, it keeps on the state record under the `x-` namespace (§2.13).

Two capabilities are live, under one conformance gate: the **tracker**, with GitHub (reference), Jira and GitLab adapters, and the **code host**, with GitHub (reference) and GitLab adapters. Every code-host caller goes through its adapter: merge state, PR lookup, the default branch, and opening a PR and processing its review. An adapter author reads `doc/architecture/capability-adapters.md`, which pins the verb contracts, JSON shapes and exit codes, and also carries the recipe for serving docs over MCP.

### 2.17 Subagent definitions (`.claude/agents/`)

Claude Code subagent definitions the project ships beside its commands. CDD ships three:

- **`cdd-researcher`**, which the plan session spawns for its research phase (§3.3): it receives a bounded brief, researches the web, and returns a short cited digest. Nothing else it does reaches the planner's context.
- **`cdd-pr-opener`**, which `/cdd-pre-pr` spawns to prepare the PR, or the correction to an open one's description (§3.6), from a clean context: its checks, the per-issue judgement, the title and body. A hook CDD ships keeps its shell to read-only commands, so it cannot push, write the state record or open the PR (ADR 0038).
- **`cdd-reviewer`**, which `/cdd-pre-pr` spawns for its code review (§3.6): briefed with the requirements but not the plan's reasoning, it reads the diff and returns findings only. The same hook holds its shell to the diff, a search and base versions of files, never commit messages (ADR 0039).

Both report every call the hook refused them, which `/cdd-pre-pr` shows the human and counts as friction for its workflow improvement check (§3.6).

Both also list each changed file or requirement they could not check. `/cdd-pre-pr` checks the reviewer's items itself, and fails its code review line if it cannot; it shows the human the opener's.

The researcher is **web-only by its tool allowlist**: search and fetch, nothing else; no file reads, no edit, no shell, no subagents of its own. The allowlist, not a permission mode, is the enforcement, so a definition always names its tools: one that names none inherits every tool its parent has (ADR 0015).

**Only the researcher fetches without asking.** A session that holds private data and reads untrusted pages could be steered into carrying that data out in a URL (ADR 0015). The researcher reads no files and its brief carries no secrets, so the shipped settings approve its fetches and no one else's, which keep their prompt. A plan session never needs one: it hands re-checking a source to a researcher too. The shipped settings also deny reading the commonest secret files, as a second line.

Agent definitions are CDD-managed files exactly like the commands, under the same drift check and `/cdd-retrofit` upgrades. The bootstrapped tree is also checked for agents that could write (the opener's and reviewer's shells pass only with their guard wired) and for fetches approved anywhere but in the researcher. A project may extend the researcher's allowlist, most usefully with the tools of an MCP server holding its reference docs (§2.16), and an upgrade keeps that as a local customization. In a project whose tree lacks the researcher, the plan session researches inline, under the same rules; one that lacks the opener skips opening the PR, with a pointer to `/cdd-retrofit`; one that lacks the reviewer reviews in-session, with the same pointer. Mechanics: `doc/architecture/overview.md`.

### 2.18 Dependency posture and the install-dependencies script

Every external tool CDD uses has exactly one **posture**, and nothing silently does less when a tool is missing:

- **Required**: CDD cannot run without it. A missing one stops, with a message naming the tool and how to install it.
- **Per-adapter required**: needed only by a capability adapter; a missing one stops that adapter alone, which the resolution ladder treats as a broken adapter (§2.16).
- **CDD-repo development only**: needed only by the CDD repo's own gates; a missing one fails its gate (§2.14).
- **Silent equivalent**: a fallback that behaves identically, so saying nothing is correct.

CDD's required set is `git`, bash >= 4, `claude` and `jq`. A missing required tool stops at install, at bootstrap, and at runtime before any side effect, never a quiet degrade, because a workflow that silently loses its record, its lane or its resume is worse than one that refuses. The per-tool assignment for the CDD repo itself lives in `doc/knowledge_base/engineering-practices.md`.

Every CDD project carries an **install-dependencies script** (`scripts/install-deps.sh` in the template) that checks first and installs only what is missing: CDD's required set, the tools of the adapters the project binds, and the project's own build and test toolchain. CDD owns one part of it, which `/cdd-retrofit` upgrades like any template file, and the project owns the other, which `/cdd-bootstrap` and `/cdd-retrofit` fill. The project's part may also define `project_check` (report a wrong version or an environment out of sync) and `project_install` (fix it), run once every tool is present. Reasoning: `doc/architecture/adr/0019-declare-a-dependency-posture.md`.

### 2.19 Command extensions (`.cdd/extensions/`)

A project never edits a shipped command, because every such edit turns the next upgrade into a hand-merge. What a command needs from the project, or a user wants to add to it, takes one of three forms:

- **Declarations**: facts a command needs, namely the check runner (§2.14), the code review scope (the changed files `/cdd-pre-pr` reviews when not every one) and the commit conventions the sessions' commits follow (§2.11). They live in `CLAUDE.md`, which every session reads. A placeholder left unfilled declares nothing, and the command falls back to its default: each gate `CLAUDE.md` lists, run in turn; every changed source file reviewed; the repo's recent history.
- **Project extensions**: steps a project adds to one command, committed for the whole team in `.cdd/extensions/<command>.md`: one file per shipped lifecycle command (§2.7), at a fixed path matched by the command's name, outside `.claude/commands/` so it never registers as a command of its own.
- **Personal extensions**: the same kind of file, for one user, in `~/.cdd/extensions/`, applying to every project or to one.

Either kind can be written by hand or come as an **extension package**: extension files shared as a GitHub repo and installed with `cdd-extensions` (§2.8). A package starts out personal and off until the user switches it on; importing it copies it into `.cdd/extensions/<name>/`, with its source and commit, which makes it a project extension once committed. How to write one: `doc/features/extension-packages.md`.

A command follows the project's extensions, then the user's. In each, hand-written files come first, then packages, alphabetically unless the project or the user set another order. The command outranks them all, and none overrides one before it. With none, it behaves exactly as it would without the mechanism. A personal extension acts only outside the project: the user's screen, phone or own tools, never the repo, the task's files or the PR. It runs in unattended sessions too.

An extension **only adds**. Each addition sits under a heading naming the step it attaches to, by title rather than number, so renumbering a command never strands it. It cannot remove, skip, reorder or weaken a step, a checkpoint least of all, and it cannot answer a checkpoint (Section 4). Where the two conflict, the command is followed. **Gates stay gates**: a deterministic pass/fail check belongs in the check runner, never in an extension. Keep extensions short, since every line rides into the command's context.

**Nothing is skipped silently.** A conflict, a missing helper, a broken link, a heading that names no step of the command and an action that cannot run here each get one line; for a heading in a project extension, the command also asks where it goes. Without a working `cdd-extensions`, a command follows only the project's own `.cdd/extensions/<command>.md`.

It is not a capability (§2.16): Markdown a session reads, never an executable a script resolves, with no ladder and nothing substituted, so the replace-versus-mirror rule does not apply. No script enforces "only adds"; the safeguard for project extensions is that they are committed and reviewed like any other file.

A personal package has no such review, so `cdd-extensions` pins it to a commit and, before installing or updating it, shows a summary of what it holds or what changed, facts the script found itself, and the findings of a Claude review that runs without tools, then asks. The full text or diff is one step from the question, and a package that cannot be shown in full is refused. The review is advice: it can miss things, and a malicious package can try to fool it. **"Acts only outside the project" is an instruction to Claude, not enforcement: a package runs with the session's permissions, and choosing one is the user's responsibility.**

A package may declare the allow rules it needs in a `permissions` file. They get their own yes, when the package is switched on, because in the user's settings they apply to every project, even where the package is off. Removing the package, or updating to a version that drops a rule, takes back only what `cdd-extensions` added. Importing a package only prints its rules, for the team to add to the project's settings.

Reasoning: `doc/architecture/adr/0020-extend-commands-through-project-owned-extensions.md` and, for packages, `doc/architecture/adr/0051-share-command-extensions-as-packages.md`.

### 2.20 Transitional changes

A **transitional piece** is a part of a CDD-repo file that exists only to carry existing projects or machines across a change: an upgrade-time migration in `/cdd-retrofit`, or a compatibility branch in a machine-global helper (§2.8). It is the *contract* step still pending after an additive, global-first change (§2.8) has shipped.

- **Identified** by one marker, `TRANSITIONAL(#<issue>)`, on the transitional part only, never on the permanent block around it: the line, sentence, bullet, table row or paragraph the marker opens, or what it says in words when larger. Every doc sentence describing the piece carries the same marker; an ADR that mentions one is record, not a site. Pieces never live in `template/`, so a transitional change leaves the template unchanged.
- **Tracked** by its removal issue, opened before the piece lands; its number is the marker's. `git grep -n 'TRANSITIONAL(#<issue>)'` lists every site one removal touches; `git grep -ho 'TRANSITIONAL(#[0-9]*)' | sort -u` lists every pending removal.
- **Removable** on a signal that depends on where the piece lives. A piece in `/cdd-retrofit`, or a doc describing one, is removed by declaring an **upgrade stop**: a CDD commit that still carries it, which `/cdd-retrofit` then requires a project's baseline (§2.10) to be past, sending an older project through the stop first (`cdd-retrofit-at-stop`, §2.8). That is safe at any time; batch removals into few stops, since each costs an old project one extra retrofit run. A piece in a machine-global helper serves projects that are never upgraded, so it waits until every project on every machine is past the change. An issue covering both waits on the stricter signal.
- **Removed** in one PR: add the stop to `tools/upgrade-stops.txt` (for a retrofit piece), delete every site the search lists, close the issue.

The `transitional` gate holds the marker's format offline; `/cdd-pre-pr` checks, in this repo, that a marker a branch adds names an open issue. Stops apply to upgrades only, since install mode and bootstrap render the current template and replay nothing. Reasoning: `doc/architecture/adr/0035-mark-transitional-changes-retire-through-stops.md`; the stop check's mechanics: `doc/architecture/bootstrap-and-retrofit.md`.

## 3. Lifecycle

A task flows through CDD in up to six sessions, two of them optional side-loops (`/cdd-merge-base` before the PR, `/cdd-process-pr` after review). The middle of that flow has **two lanes**: the standard lane plans and then implements, and the small-change lane (§3.2a) does both in one session. Everything before and after the middle is the same. Each session type has a name, one command, and one job:

| Session              | Command                                       | Runs on                              | May edit (summary; see Section 5)          |
| -------------------- | --------------------------------------------- | ------------------------------------ | ------------------------------------------ |
| **Handoff**          | `/cdd-next-step`                              | main worktree                        | the handoff file only — repo is read-only  |
| **Plan**             | `/cdd-plan`, auto-started by `cdd-worktree <branch>` | feature worktree | the plan file only — repo is read-only |
| **Implementation**   | `/cdd-implement`, started by hand in the same worktree | feature worktree              | code, docs, roadmap                        |
| **Small-change** (lane) | `/cdd-small-change`, auto-started by `cdd-worktree <branch>` in place of Plan + Implementation | feature worktree | code, docs, roadmap                        |
| **Merge** (opt.)     | `/cdd-merge-base`                             | feature worktree                     | merge resolution, docs if needed           |
| **Pre-PR**           | `/cdd-pre-pr`                                 | feature worktree                     | doc reconciliation, approved roadmap edits |
| **PR-review** (opt.) | `/cdd-process-pr`                             | feature worktree                     | review-driven code and replies             |

The plan/implement boundary is an **altitude boundary**: the handoff answers *what* and *why*, the plan answers *how*, and the code is the thing. The implementing session's context then holds the distilled plan (§2.15) rather than the exploration that produced it. The cost is that the second session re-reads files the first one read, so a net token saving is not guaranteed.

The blanket invariant: **every CDD session is a fresh context doing exactly one job.** This is a rule, not a per-command judgment call, even when the previous session's window is still open and would be convenient to reuse.

Three further session types sit outside the per-task lifecycle, each run as a one-shot from a CDD-repo session on a target path, under the same fresh-context-one-job discipline: **bootstrap**, **retrofit** and **quick-create** (Section 6).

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

- **Roadmap-driven** (no argument): reads the roadmap and the existing handoffs (tasks already scoped, so not proposed again), proposes candidate tasks, discusses dependencies and ambiguity, naming candidates that would touch the same modules, since parallel worktrees assume little overlap, and converges on one with the human. Any issue the chosen line cites is then read as part of its context, read-only, open or closed; failing to read it stops the session.
- **Intent-driven** (`/cdd-next-step <task prompt>`): the human has already chosen the task, typically off-roadmap. The session loads the roadmap and doc indexes, then only the docs the task touches, runs an **overlap check** against existing roadmap items, and makes a **roadmap-belonging decision**: whether the task should become a roadmap item, recorded in the handoff for the implementation session to apply.
- **Issue-driven** (`/cdd-next-step <ref>`, or `issue`/`issues` to browse open items): intent-driven mode with the intent taken from a tracker item. Since the item already tracks the task, the roadmap-belonging decision defaults to adding no roadmap item, unless the issue spans several PRs (below) or the human asks for one; an issue matching an existing roadmap item is that item, found by the overlap check. A closed issue stops the session: it is either done or already promoted (below). Several references may be given at once (or multi-selected when browsing), because one task may close several items; they are carried forward only on the task's **state record** (§2.13): branch names stay plain descriptive slugs in every mode (ADR 0008). Text after a colon (`/cdd-next-step <refs>: <text>`) is added scope: it joins the issues' text as the intent. Only references may precede the colon; any other mix is a task prompt. The session has no side-effects on the item.

The tracker is resolved through §2.16's ladder, and what a reference looks like comes from its adapter, never from the command. With no tracker installed no argument is issue-shaped, and the `issue` keyword stops with a message naming `/cdd-retrofit`.

**One task, one PR by default**, in every mode. The session recommends a split only when one PR won't do, as the smallest number of PRs and with the reason; unrelated work stays a separate task. The human's answer is recorded in the handoff's Notes, and the plan session does not ask it again.

**An issue that spans several PRs is promoted to a roadmap phase.** The session judges it multi-PR in a one-line recommendation naming its signal (the issue asks for a phase, or one PR won't do and it lays out several separately shippable steps whose order is worth planning), and the human decides. The phase has one task line per PR, each ending with the issue's reference and within the 200-character cap, recorded as roadmap edits in the handoff (§2.2). The first task adds the phase and, if the human chooses, also does its first line; when the issue asks for a convergence step first, that step is the first line, and the implementation lines are added or confirmed only once the human approves the final shape. The tracker is the inbox and the roadmap is the plan, so the PR that puts the phase on the roadmap closes the issue (closed means planned, not done), and the phase's later tasks are picked roadmap-driven, from plain `/cdd-next-step`, and record no issue reference (ADR 0021).

Before reading any context, the session verifies its checkout is current: if its branch is behind its upstream it stops and says so, since on a stale tree an already-merged task still looks unstarted. Being ahead or diverged is reported and never blocks, and when the remote is unreachable the check is skipped so the session stays usable offline. It never pulls: the handoff session is read-only on the repo (§5).

The session clarifies requirements that are cheap to resolve here and explicitly defers harder ones to the **plan session** (§3.3), whose context is clean, dedicated to one task, and running in the real worktree. It also recommends the lane (§3.2a) and, for a standard-lane task, the research depth (§2.6); the human decides both in the same approval as the handoff.

Before asking for approval the session prints a **bounded digest** of the handoff in chat, under `CLAUDE.md`'s rule for talking to the human, which every digest and report a command prints follows ([ADR 0050](../architecture/adr/0050-one-rule-for-what-commands-print.md)). It ends by writing the handoff file and printing the `cdd-worktree <branch>` command.

### 3.2 Worktree creation

The human closes the handoff session and runs `cdd-worktree <branch>` from the main worktree. The helper creates the worktree and launches Claude Code in it, passing `/cdd-plan` as the initial user message (§2.8 has the flags that change the launch).

The helper picks the prompt by a **capability probe** (§2.8): whether the worktree it just created contains `.claude/commands/cdd-plan.md`. Its fallback is `TRANSITIONAL(#181)` (§2.20): a project not yet retrofitted has no such file, so the helper passes the pre-split one-line prompt naming the handoff's `## Implementation prompt` heading (§2.6), launched in the harness's plan mode, which was that flow's checkpoint.

The helper also reads the task's **lane** (§2.13) here, and opens the session on `/cdd-small-change` instead only when the record marks the task small *and* the worktree carries that command. Every other case leaves `/cdd-plan`. Routing before the session starts keeps each command at one behaviour (ADR 0006).

### 3.2a Small-change lane: `/cdd-small-change` (on the new worktree)

For a task whose finished diff can be stated before any exploration, one session takes its own approval of the concrete change and then makes it, in place of the plan and implementation sessions. Everything around it is unchanged: the handoff, the worktree, the PR, the review round, the teardown.

Which lane a task takes is decided once, by the human, at the end of the handoff session (checkpoint 2). `/cdd-next-step` applies one heuristic and recommends:

> If you can state the finished diff in one sentence, before any exploration, it's small. If in doubt, take the standard lane.

Two bounds, and both must hold. **Discovery**: there is nothing to find out, which is the one-sentence test. **Durability**: there is no reasoning worth carrying into the next window, since this lane writes no plan file. The bar is **not line count**. Qualifying work: ticking a roadmap box; a typo; adding a roadmap phase; adding a small utility script whose behaviour you can state in full; a mechanical rename across a few files. Not qualifying: a three-line change whose consequence you would want reasoned about; a multi-file change you can specify in a sentence but could not justify without explanation. This lane never researches: a task that needs anything looked up outside the repo fails the discovery bound and takes the off-ramp below.

The human decides in either direction and unconditionally, including declaring small a task the heuristic did not. A wrong call either way costs a session start or a window, never a gate (ADR 0006).

The **off-ramp**: `/cdd-small-change` re-applies the heuristic once it has the handoff in front of it, and if the task is not small it stops, writes nothing, and hands to `/cdd-plan` in the same worktree. The thin handoff (§2.6) is enough for `/cdd-plan`, so nothing has to be regenerated.

Otherwise the session states the concrete change in short, what it does and why, and takes approval: checkpoint 3 in its lane form (§4). It then makes the change, updates the docs and the roadmap, runs the check runner whole (§2.14; no per-diff gate selection), and commits locally per §2.11. Failing gates and small defects outside the task are handled as in §3.4, a gate's fix staying within the approved change. Last, it advances the state record to `implementation_done`, never passing through `plan_written`.

### 3.3 Plan session: `/cdd-plan` (on the new worktree)

Reads the handoff and rebuilds its context from the roadmap and the architecture/feature docs. It then **explores**, reading the source it will change, as the task needs.

What lies outside the repo (the web, vendor and library documentation, the state of the art on the task's topic) is the **research phase**, the step after exploration, at the depth the handoff sets or, when it is silent, the planner chooses (§2.6). It runs in `cdd-researcher` subagents (§2.17), one per independent question, each given a bounded brief and nothing else of the planner's context, under hard caps per tier that are limits, not targets. Research asks only what the repo cannot answer, and a real design choice is asked blind, without the planner's preference. Once the approach is drafted, a fresh researcher re-checks each finding's source and answers the outside facts the draft assumed without one that are new, rarely used or version-specific. Each kept finding lands in the plan's `## External findings` with a disposition (§2.15); the raw digests are not kept. Briefs, tiers and caps: ADR 0015.

It settles the open questions that shape the plan, checks its plan against the handoff's `## Requirements`, and prints a **bounded digest** in chat, under the same rule as the handoff's (§3.1), immediately before asking for approval. That digest is what the human approves (§2.15). The handoff is immutable (§2.6), so a requirement the human agrees to amend or drop here is recorded in the plan instead, where `/cdd-pre-pr` reads it rather than reporting the amendment as a miss.

Approval is an **explicit ask**, as in the handoff session. The gate has to hold wherever the workflow runs, so it does not lean on an agent harness's plan mode. On approval the session writes the plan file, advances the state record to `plan_written` (the write that carries the plan onto the task ref when the sync is on, §2.13), prints the next command, and **stops**. It edits nothing in the repo.

### 3.4 Implementation session: `/cdd-implement` (on the same worktree)

The human opens a fresh Claude Code session in the same worktree and runs `/cdd-implement`. There is deliberately no helper for this step: the manual gap is where the plan file can be read or edited before anything is built.

The session reads the plan, re-reads the files the plan's file map names, implements the task, updates the architecture and feature docs and the roadmap (ticking the completed checkbox; applying pre-approved edits), runs the check runner, commits its own changes locally per §2.11, and advances the state record to `implementation_done`. The handoff's `## Requirements` remain its done-test, which catches a plan that misread the intent.

Two rules hold here and in the small-change lane:

- **A failing gate**: the session fixes what the gate reports and re-runs it, but only where there is one clear fix; it reports anything else (ADR 0032).
- **A small defect outside the task** with one clear fix is fixed too, in its own commit and without a new approval, and the closing report names it; one that needs a decision is reported, not fixed ([ADR 0025](../architecture/adr/0025-pre-pr-fixes-clear-defects.md)).

This session is **unsupervised**: plan approval was the implementation cycle's only checkpoint, and it has already passed. So it carries one hard rule: **if reality contradicts the plan, stop and report; never improvise.** Two cases are expected, and are called out in the command: a `/cdd-merge-base` ran in the gap between the sessions and moved everything the plan's `file:line` anchors point at; and the plan file was never materialized on this machine, as can happen with task-ref sync off, its default (§2.13). Neither is a licence to rebuild the task from the handoff alone.

**An agreed departure is recorded.** When the human explicitly asks for or agrees to a departure from the plan or the requirements, the session adds it to the plan's `## Open questions resolved`: what the plan or requirement said, and what replaced it. A departure the session decided alone is never recorded as agreed. `/cdd-pre-pr` and `/cdd-process-pr` do the same, so a later pre-PR run does not report it again. The small-change lane has no plan file, so nothing is recorded there.

### 3.5 Merge session (optional): `/cdd-merge-base`

Run on the feature branch when main has advanced and the feature branch needs to integrate the new state. Two-phase: a **dry run**, which identifies what main contains that this branch lacks, assesses which files conflict and whether the conflicts look mechanical or logical, reports, and does not merge; then the **merge** itself, asking for clarification mid-resolution if conflicts are non-trivial. This is also where the agent can pull in improvements from main that are useful here without scheduling a roadmap task.

The approval between the two phases is **conditional**: on the mechanically-trivial path that checkpoint 4 defines (§4) the merge proceeds automatically and is reported once, afterwards. Anything else stops for approval. The trivial path never adopts improvements from main: it is reachable only when the dry run flagged none.

### 3.6 Pre-PR session: `/cdd-pre-pr`

A fresh session on the feature branch, started after the implementation session has closed, so that the implementation session never grades its own homework. It runs the project's check runner (§2.14), then code-reviews the diff in a read-only subagent briefed with the requirements, not the plan's reasoning (§2.17), within the code review scope `CLAUDE.md` declares or else every changed source file (§2.19). The review covers correctness, the coding standard and the "Writing changes" rules, nothing open-ended ([ADR 0031](../architecture/adr/0031-narrow-the-pre-pr-review.md)). The session checks each finding against the code before acting on it ([ADR 0039](../architecture/adr/0039-review-the-pre-pr-diff-in-a-read-only-subagent.md)), fixes a clear defect itself, one with a single obvious fix, and flags only what needs a judgement call. A small defect outside the task follows §3.4, except that one needing a decision is flagged with the rest.

It checks the diff against the handoff's `## Requirements` (§2.6), as amended in the plan (§3.3, §3.4), naming any deviation so that review does not discover it first, and reconciles four things:

- **Docs**: architecture and feature docs are compared against the actual code and fixed directly; roadmap checkboxes are ticked directly, while edits to other lines the change made wrong or obsolete are proposed to the human for approval before applying. No line is proposed for work the branch already did.
- **Test coverage**: each behavioural change in the diff either has a test exercising it, or the reason it doesn't is recorded. If the project has no test harness yet, the step notes the untested change and confirms that standing up tests is tracked on the roadmap; it does not invent a framework.
- **CI**: an improvement proposal, only when the change genuinely surfaces a gap the existing CI doesn't cover. The default is silence.
- **Workflow improvements**: a check for something the task revealed about how the project works that no artifact captures: a constraint that belongs in `CLAUDE.md`, a convention applied from inference rather than from the coding standard, a manual step no doc describes. Where it lands is the human's call, asked once with a recommendation: an edit applied now, a roadmap item, or, when it looks general enough for any CDD project, an issue filed against the CDD repo; never a standing log. It judges from this diff and this session, and never scans earlier PRs; a gap visible only from review feedback belongs to §3.8. The default is silence; the step records and never blocks. Reasoning: `doc/architecture/adr/0003-standing-self-improvement-channel.md`.

Output is a ✓/✗ checklist, with words only on ✗, and a line per defect it fixed; a gate whose tool is missing is a fail. When the session edited any file after its first run, the check runner runs again before the commit, and the summary reports that run (ADR 0039). Everything flagged or failed, upstream drift aside, and any change already in the tree on entry is then settled with the human in one question, each with a recommendation and what happens if it is left, before the commit and the PR (ADR 0025). The session then commits its review fixes and reconciliation edits locally per §2.11, and ends with the PR.

**A PR already open** is pushed to without asking, once nothing on the checklist is wrong, and its description is corrected where the branch made it wrong or incomplete (ADR 0049).

**Otherwise opening one is optional**, and never happens without explicit confirmation: the session asks a yes/no question that says yes pushes the branch. On yes, a read-only subagent (§2.17) prepares the PR, and the session pushes the branch and opens it through the resolved code host (§2.16), asking once more first only when a recorded issue would stay open after the merge or no record was found (ADR 0040).

**Close lines.** The body carries one per issue reference recorded on the task's state record (§2.13), phrased by the resolved tracker (§2.16); where the tracker declares no way to phrase one there is none, said once rather than guessed. An issue marked partial (§2.13) is referenced without closing. The session marks it without asking and says so in one line at the confirmation, where the human can reverse it. An issue the PR promotes to a roadmap phase (§3.1) counts as done, not partial. With no usable record there are no close lines at all, which the session also says at the confirmation. A close line is a string, not a guarantee, so the session says before it asks which of the three cases in `doc/architecture/capability-adapters.md` applies.

### 3.7 PR review and merge

The PR is opened from §3.6's opt-in step or by the human by hand. The human reviews (with full Claude assistance if desired, but in a fresh session) and merges. Squash-merge is the default, and the worktree helper handles squash-merged branches as a first-class case.

### 3.8 PR-review session (optional): `/cdd-process-pr`

Run on the feature branch when a review has left comments. A fresh session reads the open PR's unresolved review comments and triages them: change-request, question, nit, discussion, or workflow-gap. The last is a comment that points at the project's own substrate rather than this diff, routed into an edit folded into this PR, a roadmap item, or a CDD-repo issue; the triage recommends the destination and its approval settles it, except that a CDD-repo issue is asked about separately (§4.1).

The session presents the triage plan, its single checkpoint, then implements the change-requests and nits, answers the questions, and pushes back in the reply on any change-request it judges wrong or risky rather than implementing it blindly. A small defect outside the task follows §3.4, outside the triage. It then commits and pushes to the open PR's branch (§2.11 rule 2) and posts the in-thread replies, which cite the pushed commit and, for a workflow gap, name where it was routed, so the reviewer sees a rule rather than only a patch. The command never resolves review threads: that is the human's call during re-review. The loop can repeat across review rounds; each re-run picks up only new reviewer activity.

### 3.9 Worktree teardown

The human runs `cdd-worktree-done` from the feature worktree (§2.8), ending back on main with the branch resolved and the handoff cleaned up.

## 4. Human checkpoints

Six explicit checkpoints. The human is also free to interject at any other point.

1. **Task selection** (end of `/cdd-next-step`): the human chooses among proposed candidates.
2. **Handoff approval** (end of `/cdd-next-step`): the human approves the drafted implementation prompt and notes, the lane, and, on the standard lane, the research depth.
3. **Approval of the work** (end of the plan session, or mid-session on the small-change lane): the human approves the plan before any file is written or, on the small-change lane where there is no plan, the concrete change itself, stated in short, before the first edit.
4. **Merge-base approval** (between dry run and merge in `/cdd-merge-base`), *conditional*: the human approves after seeing conflict complexity, whenever there is complexity to see. Skipped only on the mechanically-trivial path (below).
5. **Roadmap edit approval** (during `/cdd-pre-pr`): the human approves proposed add/modify/remove edits before they are applied.
6. **PR merge** (after `/cdd-pre-pr`): standard GitHub PR review and merge.

The agent never proceeds past one of these gates without explicit human confirmation. A gate is passed once: what the human approved there is not asked again ([ADR 0050](../architecture/adr/0050-one-rule-for-what-commands-print.md)).

None of the following changes the count of six:

- **The plan/implement split** (§3.3, §3.4). Checkpoint 3 is still plan approval, and the plan file is written *because* it was approved. The manual step between the two sessions is ceremony, not a gate: nothing waits on a decision there.
- **The small-change lane** (§3.2a) changes only checkpoint 3's form. It still fires, before anything is written, and is still an explicit ask; what the human approves is a stated diff rather than a plan file. The other five fire exactly as on the standard lane. Reasoning in `doc/architecture/adr/0006-small-change-lane.md` (CDD repo).
- **The research phase** (§3.3) runs before checkpoint 3, whose digest also says what research changed, if anything. The researchers write nothing, so no gate is passed unseen.
- **Command extensions** (§2.19), packages included, only add; where one would skip, weaken or answer a checkpoint, the command wins and says so.
- **The test guard** (§2.12) raises a tool permission prompt about one edit the approved plan did not name, not a gate in the workflow; the plan's approval already covers the tests the plan names.
- **Fixing a small defect outside the task** (§3.4) carries no decision, so neither checkpoint 3 on the small-change lane nor the `/cdd-process-pr` triage, which approve the task's own change, covers it.
- **Auto-commits** are local, unpushed and so reversible (§2.11 rule 5). The two sessions that push do so as §2.11 rule 2 says.

**Checkpoint 4 is conditional**, and that does not change the count either. It fires whenever human input is actually needed and is skipped on one path only, the mechanically-trivial one, defined by three mechanical facts and never by the agent's own judgement: the worktree was clean, `git merge-tree` reported **zero** conflicting files, and the dry run's scan of the non-conflicting changes flagged nothing to adopt. The merge then stays local, unpushed and revertable, so the human still sees everything at the PR (checkpoint 6); the post-merge build and tests run exactly as on the approved path, and a failure is reported with the revert offered. The residual risk is that **a zero-conflict merge can still be a semantic break**. There is no auto-resolve tier and no flag to widen the path. Reasoning in `doc/architecture/adr/0004-conditional-merge-base-approval.md` (CDD repo).

### 4.1 The `/cdd-process-pr` exception

In `/cdd-process-pr` (§3.8) the gate sits up front rather than on each action: the human approves the triage plan (which comments will be addressed, and how) before any file is edited, and that single approval authorizes the edits, the commit, the push and the in-thread replies, with no second confirmation, because the PR is already open and under review, and every change is visible in its diff and revertable. One thing falls outside it: filing an issue on the CDD repo for a triaged workflow gap is asked separately, since it publishes outside the project.

## 5. Edit rules: who edits what, when

The matrix below resolves any ambiguity about which session may touch which artifact. Columns are the session types named in Section 3.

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

The small-change and implementation columns match: the two sessions differ in what authorizes them, not in what they may touch. The plan session's researcher subagents (§2.17) edit nothing at all, not even the plan file. The handoff and plan sessions are both read-only on the repo, and each produces exactly one artifact. "Review-driven" in the PR-review column means the edit was requested by a reviewer and covered by the approved triage plan (§3.8); the PR-review session initiates no edits of its own, save a roadmap item for a workflow gap the human routes there and a small fix to a defect outside the task (§3.4).

## 6. Known gaps and deferred design

Three areas are served by dedicated CDD-repo-only commands (§2.7), described in full in `doc/features/template.md`:

- **Greenfield bootstrap** → `/cdd-bootstrap`: a guided discovery session, optionally starting from a project description written beforehand and then asking only about what it leaves open, that produces the project overview (§2.5), a filled-in `CLAUDE.md`, a resolved engineering-practices contract (§2.12), a real roadmap and the capability bindings (§2.16), each confirmed with the user, then scaffolds the project in a single render. The manual fallback is `tools/bootstrap-cdd-project.sh` (recipe in `template/BOOTSTRAP.md`), which leaves the template's stubs and pre-filled bootstrap phase to be worked through instead.
- **Lightweight one-off deliverables** → `/cdd-quick-create`: a script-plus-README deliverable with none of the project substrate: no roadmap, no `doc/` tree, no per-task lifecycle. `/cdd-quick-create` and `/cdd-bootstrap` share one heuristic for whether a task is a *deliverable* or a *project*, each offering an off-ramp to the other; the command recommends and the human decides.
- **Adapting an existing project** → `/cdd-retrofit`: auto-detects *install* mode (a files-only template install) or *upgrade* mode (a three-way comparison against the baseline marker, §2.10, that applies template improvements, preserves local customizations, and surfaces general-looking ones as candidates to upstream). Both propose the project's capability bindings (§2.16). Routine changes, CDD's own sections of a project's `CLAUDE.md` included, are applied and listed in the commit; a change with a clear best answer is applied and flagged as a judgement call for the PR; only what the project's intent leaves unclear is asked, and questions one answer settles are asked once. The target must be a git repo with a commit, or the run stops. No checkpoint is weakened: the writes land on a dedicated branch, with an ordinary task record, that reaches the project only through `/cdd-pre-pr` and a normal PR (ADR 0047, ADR 0027, ADR 0016).

Still deferred:

**Parallel-merge structure.** When two worktrees land in sequence, the second needs to integrate the first: a feature branch must integrate main and re-pass pre-pr before it's ready to merge. `/cdd-merge-base` does the integration, but the human decides when to trigger it. A more structured approach may be warranted once parallel work is common.

**Template opinionation per project type.** The project-specific bits of the template (build commands, language constraints) are placeholders. Different project archetypes (firmware, web app, library, data pipeline) probably want different opinionated defaults for them, worth deriving from real usage rather than guessing up front.

**Versioning and fleet migration.** §2.8 makes a mixed fleet *safe*, and warns when a project needs a helper feature the machine lacks (ADR 0044); §2.20 says how a transitional piece is marked and removed. Still open: ordered, named migration files for content moves, which retrofit would apply in sequence and delete whole (first likely need: restructuring a project's docs). Per-project migration is not the gap, since `/cdd-retrofit` does that job. The missing layer is the fleet above it.

## 7. The template

The template ships as a directory (`template/`) copied into a new project root by `tools/bootstrap-cdd-project.sh`: the `CLAUDE.md` skeleton, the seven lifecycle commands, the subagent definitions, the hooks, the settings, the doc skeletons, the starter coding standard, the two shipped scripts, and the baseline marker written at render time. The full contents are enumerated in `doc/features/template.md`; the bootstrapped tree layout and the bootstrap procedure, including the one-time helper install, are in `template/BOOTSTRAP.md`, which is itself not copied into the project. The bootstrapped tree ships no `tools/` directory, because the shell helpers are machine-global installs (§2.8). It may carry a `.cdd/` directory of capability bindings (§2.16) and of command extensions (§2.19), which the project writes or imports itself; the template ships no extension.

A project running CDD carries the "Built with CDD" badge in its README, so a reader can find the workflow it follows. The exact line ships in the template roadmap's README task (`template/doc/knowledge_base/roadmap.md`), which `/cdd-bootstrap` folds into a new project's roadmap; `/cdd-retrofit` adds it to an existing project's README. A project may remove it (ADR 0045).

### 7.1 The CDD repo as its own project

The CDD repo uses CDD on itself: the template under `template/` is content the project ships, distinct from the repo's own scaffolding at the root. This dogfooding is deliberate; anything awkward about applying CDD to its own evolution is a real bug in the workflow. The repo's layout and the drift guard between the two layers are described in `doc/architecture/overview.md`. Downstream projects do not get a copy of this process doc; the template is self-sufficient for users who don't need the philosophy.

## 8. Adapting to a team

The workflow as described assumes a single human in the loop. A few adjustments are anticipated for team use, to be designed once single-user usage is solid:

- Handoff files would need to live somewhere shared (repo-tracked under `.handoffs/`, a shared filesystem location, or an issue tracker). Branch-keyed naming still works.
- Task selection in `/cdd-next-step` needs visibility into others' in-flight worktrees to avoid stomping, so the worktree-list command would need to query a shared source.
- PR review remains a human gate, but the team needs a convention on who reviews what; the agent's PR-review pass becomes one input among several.
- Roadmap edits, especially structural ones, need a team approval mechanism beyond "the human running the session approves": for instance, structural edits go through a PR against the roadmap itself.
