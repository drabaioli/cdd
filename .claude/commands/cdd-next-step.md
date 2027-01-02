Scope the next roadmap task and produce a handoff file for a fresh plan session.

Run on the main worktree. It modifies **no** file in the repo; its only artifact is the handoff file under `~/.cdd/handoffs/<repo>/`, read later by a separate plan session (`/cdd-plan`).

Derive the handoff directory from git — the main checkout's folder name:

```bash
repo="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
echo "handoffs: ~/.cdd/handoffs/$repo/"
```

**Extensions.** First run `cdd-extensions files cdd-next-step`. It prints, in order, a `project <path>` or `personal <path>` line per extension file to follow, and a line starting `note` per problem: say each note in one line. If it is missing or fails, say so in one line and follow only `.cdd/extensions/cdd-next-step.md`, if there is one, as `project`. Read the files and follow them in that order alongside this command: each `##` heading names, by title, the step of this command it adds to. Where a note says a heading names no step, ask where it goes; skip it in a `personal` file. None can remove, skip, reorder or weaken anything here, least of all a point where this command waits for the human, nor override a file before it. Where one would, follow what comes first and say so in one line. A `personal` file acts only outside the project (the user's screen, phone or own tools), never on the repo, handoff, plan, state record, commits or PR; say in one line what it asks for that cannot be done here. With none, carry on.

## 0. Mode: roadmap-driven, intent-driven, or issue-driven

One optional argument. Dispatch on its shape, trying the rows in order:

| `$ARGUMENTS`                        | Mode                          | Branches at |
| ----------------------------------- | ----------------------------- | ----------- |
| empty                               | **roadmap-driven**            | §3          |
| `issue` or `issues`                 | **issue-driven**, browse      | §0b         |
| every whitespace-separated token matches the tracker's `ref_pattern` | **issue-driven**, direct | §0b |
| one or more tokens that each match `ref_pattern`, then a `:` and optional text (split at the first colon) | **issue-driven**, direct; the text is the **added scope** | §0b |
| anything else                       | **intent-driven**             | §3-intent   |

One task may come from several issues (`/cdd-next-step 97 12`), with added scope after a colon (`/cdd-next-step 97 12: only the parser`); empty text adds none. Any other mix (`3 small fixes`, `216 only the parser` with no colon, `issue: only the parser`) is intent-driven, with the whole string as the task prompt.

Every mode first runs §0a, §1 and §2; "Branches at" is where its own path starts. Issue-driven is intent-driven with the intent text taken from the issues (§0b). All modes share §4 onward; do not fork the flow beyond §0b, §1 and §3.

**The tracker defines what a reference looks like.** Resolve it down the ladder (project, then machine) and take the first file present:

```bash
for c in .cdd/tracker ~/.cdd/adapters/tracker; do [ -e "$c" ] && { echo "$c"; break; }; done
```

If one resolved, run `describe` and take `.ref_pattern` (an ERE) as the shape of a reference:

```bash
<adapter> describe    # JSON on stdout; hermetic, so it needs no network and no credentials
```

Use it only if the file is executable and `describe` exits 0, parses as JSON, reports `capability` `tracker`, and reports a `contract` this CDD supports (currently `1`). Otherwise the adapter is **installed but broken**: say so in **one line** naming its path, and **stop the command**. Do not try a lower rung. With nothing resolved there is no `ref_pattern`: the direct rows never match, and `issue` / `issues` still dispatches to §0b, which stops with the install line.

Resolution done only to classify the argument is **silent**.

## 0a. Verify the checkout is current

Before reading any context, compare the **checked-out** branch against its upstream (not the platform default branch):

```bash
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
UPSTREAM="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || echo "origin/$BRANCH")"
git fetch --quiet origin "$BRANCH" && git rev-list --left-right --count "HEAD...$UPSTREAM"
```

The count prints ahead, then behind.

- **Behind** (second number non-zero): **stop**. Say by how many commits, and tell the user to run `git pull --ff-only` here and re-run the command. Do not pull, and do not offer to.
- **Ahead or diverged**: report it in one line and continue. Never a block.
- **Fetch failed or no upstream** (offline, no remote, or no such branch on `origin`): say in one line that the freshness check was skipped, and continue.

Then continue with §0b (issue-driven mode) or §1.

## 0b. Resolve the issue (issue-driven mode)

**Preconditions.** The tracker must serve the call: `issue-read` for direct, `issue-list` for browse.

*With an adapter resolved* (§0), that verb must appear in its `describe.verbs`; if it does not, say which verb the adapter is missing and stop. A call that exits **4** (not configured / auth missing) prints a line on stderr: show it as is and stop.

*With nothing resolved*, print exactly `No tracker adapter is installed; run /cdd-retrofit in this project to install one.` and stop.

If the machine rung (`~/.cdd/adapters/tracker`) resolved, say so in one line before the first call.

**Direct**: read each item, in the order given, read-only (never assign, comment, or relabel): one `<adapter> issue-read <ref>` per reference, passing each through unchanged. If any item's `state` is `closed`, say which is already closed and stop.

Several references mean one task. If the items describe unrelated work, say so and ask which to scope; do not fold them into one handoff.

**Browse** (`issue` / `issues`): list open issues, then exclude any already in flight:

```bash
<adapter> issue-list
jq -r '.issue_refs // [] | .[]' ~/.cdd/handoffs/<repo>/*.state.json 2>/dev/null   # already-started issues, by state record
```

The state records are the only exclusion source. Compare after stripping any leading `#`. The records are local to this machine and removed once a PR merges, so when presenting the list say in one line that finding no record is not proof the issue is unstarted.

Present the filtered list (number + title), let the user pick **one or more**, then read each as above.

Use the items' titles + bodies + comments, plus any added scope (§0), as the **intent text**, so the overlap check, the multi-PR judgement and the Requirements cover both. Continue with §1, then §3-intent. The references are carried forward only on the task's **state record** (§7), never in the branch name or a commit trailer.

## 1. Read context

Read `doc/knowledge_base/roadmap.md` in full. Skim `doc/architecture/index.md` and `doc/features/index.md` for current state; do not read them exhaustively.

**Intent-driven and issue-driven modes**: after those, open only the docs the task or issue touches, enough to scope it and detect overlap with existing work.

## 2. Check for tasks already scoped

List existing handoff files:

```bash
ls ~/.cdd/handoffs/<repo>/ 2>/dev/null
```

The handoffs are the `<branch>.md` files. Skip `<branch>.plan.md`, `<branch>.state.json` and `repo.json`.

Each handoff is a task already scoped, whether or not its branch exists yet. Read its title and `## Roadmap reference`, and do not propose that task again (§3). If the given task or issue matches one (§3-intent), say so and ask how to proceed. Never delete a handoff, plan file or state record, nor offer to: cleanup belongs to `cdd-worktree-done` and `cdd-worktree-gc`.

## 3. Propose the next task (roadmap-driven mode)

Identify the next unchecked item(s) in the roadmap. Summarize:

- What the task is, in one sentence.
- Its dependencies: what must already be done, and what this unblocks.
- Ambiguity or open design questions you can see from the roadmap alone.

If several items could be "next" (including ones that could run in parallel in separate worktrees), present them and let the user pick. Say which items overlap in the modules they would touch.

Once the user has picked one task, read every issue its line cites, open or closed, read-only, as part of the task's context. A cited issue is a token on the line that matches `ref_pattern` once surrounding punctuation is stripped and reads as a reference, not as a number in the prose (an ADR, a phase, a count). With no tracker resolved (§0) there is no `ref_pattern`: a line that still visibly cites an issue (e.g. `#145`, `PROJ-12`) cites one. Before the first `<adapter> issue-read <ref>`, §0b's preconditions and its machine-rung line apply, and a failed call stops the command. The task stays roadmap-driven: no issue ref is recorded (§7).

## 3-intent. Scope the given task (intent-driven and issue-driven modes)

The task is already chosen: do **not** propose candidates. In issue-driven mode the intent text comes from §0b.

- **Overlap check**: if the prompt substantially matches an existing roadmap item (especially an unchecked one), say so and ask whether to proceed as that item (roadmap-driven) instead.
- **Roadmap-belonging decision**: issue-driven → no roadmap item unless it is multi-PR (below) or the user asks for one. Intent-driven: substantive, evolving, or likely to be referenced later → belongs on the roadmap; a trivial throwaway → maybe not. If unclear, ask the user. Record the verdict in the handoff's Notes (§5).
- **Multi-PR judgement** (issue-driven): the issue is multi-PR when it asks for a phase, or when one PR won't do (§4) and it shows, up front, several separately shippable steps whose order is worth planning; looking likely to take two or three PRs is not enough. When it is, recommend that in one line naming the signal; the user decides, and the verdict is a new **roadmap phase**, recorded in Notes (§5):
  - an intro, one task line per PR (each ending with the issue's ref, in the form `ref_pattern` matches, e.g. `#NN`, and within the 200-character cap) and a milestone; the issue keeps the detail;
  - this task adds the phase; ask whether it also does the phase's first line (adding the phase alone usually qualifies for the small-change lane, §4b);
  - if the issue asks for a convergence step first (decisions to confirm, research to finish), that step is the first line, worded so its task adds or confirms the implementation lines once the user approves the final shape; until then propose those lines only as the issue sketches them, or not at all;
  - the issue's ref is still recorded (§7), so this task's PR closes it; the phase's later tasks are picked roadmap-driven and record none.

Then continue with §4.

## 4. Iterate (cheap clarification only)

Discuss with the user. Ask clarifying questions only where the answer is **cheap to resolve here**: from the roadmap, the architecture docs, or a brief discussion. Examples:

- Exact scope boundaries (what is in, what is deferred).
- Which existing module owns the new code.
- Whether the work needs a new test category.
- The task's **base branch**: the branch it is cut from and merges back into. It defaults to the branch checked out here; confirm an override only when the task stacks on another feature branch.

**One task, one PR by default**, in every mode. Recommend a split only when one PR won't do: give the smallest number of PRs and why one won't do. Unrelated work stays a separate task. When the user answers one PR or split, record the answer in the handoff's Notes; on a split, this handoff covers the first PR and Notes name the rest.

Defer hard, open-ended technical questions to the **plan session** (`/cdd-plan`): detailed API design, algorithm selection with real tradeoffs, subtle concurrency or lifecycle questions.

List each deferred question in the handoff's Notes.

## 4b. Assess the lane

Judge smallness now, against the eligibility heuristic:

> If you can state the finished diff in one sentence, before any exploration, it's small. If in doubt, take the standard lane.

Both bounds must hold. **Discovery**: there is nothing to find out (the one-sentence test). **Durability**: there is no reasoning worth carrying into the next window (the small-change lane writes no plan file). The bar is **not** line count.

Qualifies: ticking a roadmap box; a typo; adding a roadmap phase; adding a small utility script whose behaviour you can state in full; a mechanical rename across a few files. Does not: a three-line change whose consequence you would want reasoned about; a multi-file change you can specify in a sentence but could not justify without explanation.

**Recommend one lane** in the §5 digest, not as a question of its own; then do as the user says, in either direction, unconditionally: no refusing, re-arguing or quietly switching lanes (checkpoint 2).

The lane changes only three things: the handoff is thinner (§5), the state record carries a marker (§7), and `cdd-worktree` opens the worktree on `/cdd-small-change` instead of `/cdd-plan` (§8).

## 4c. Scope the research

Standard lane only. The plan session researches what lies outside the repo (the web, vendor and library documentation, the state of the art) at the depth the human sets here:

- **none** — the repo answers everything; research is skipped.
- **light** — one focused lookup: a version quirk, an API's semantics.
- **standard** — a few independent questions, each worth its own look.
- **deep** — a wide question where the state of the art should shape the design.

The budgets behind each tier live in `/cdd-plan`. **Recommend a depth and the questions research must answer** in the §5 digest, not as a question of its own. Ask only what the repo cannot answer: what nobody here knows how to do and, where the task holds a real design choice, how others solve it. Then do as the user says. "Leave it to the planner" is a valid answer: the handoff then has no `## Research` section.

Never scope research on the small-change lane. A task that needs anything looked up outside the repo fails the discovery bound: recommend the standard lane instead.

## 5. Draft the handoff

Draft once the §4 questions are settled, or straight away with none open:

**Branch name**: short, lowercase, underscore-separated. No `fix/` / `feature/` prefix. Derive it from the task (e.g. `imu_calibration_wiring`, `setpoint_timeout_handling`); in no mode does it carry an issue reference.

**Requirements**: the observable acceptance criteria, checkable against the finished diff. **As few as possible: minimum 1, typically 3–6, hard cap 10.** Each is an observation, not a design decision ("the command prints its digest before the approval checkpoint", not "add a `print_digest()` helper"). A criterion you cannot state cheaply here is a **deferred question for `/cdd-plan`**, recorded in Notes, not grounds for a requirements interview. A small-change handoff normally carries one or two, even for "tick one box" ("the Phase 9 item is ticked, and nothing else in the roadmap changes").

**Implementation prompt**: a self-contained prompt for the new session, which reads `CLAUDE.md`, the roadmap, and the architecture/feature docs itself. Include only context **not** inferable from the repo:

- Decisions made in this conversation and not yet documented.
- Scope boundaries you agreed on.
- Non-obvious constraints the user mentioned.
- Pointers to specific files or modules if relevant.

Do **not** restate anything already in `CLAUDE.md`: conventions, coding style, build commands.

**Issue-driven mode**: open the implementation prompt with `Sourced from issue <ref> ("<title>", <url>).`, then write the prompt as usual; on the small-change lane that line opens `## Notes`. Add no separate handoff field for the reference.

The prompt is a plain task spec: no standing instructions about planning, committing, or advancing the state record.

**On the small-change lane, omit the `## Implementation prompt` and `## Research` sections entirely**. Never rename a heading.

**Notes**: deferred questions (§4), the roadmap-belonging verdict (§3-intent), the user's one-PR-or-split answer (§4), and any roadmap changes the discussion surfaced (tasks to add, split, remove, or reword), as instructions to the implementing session (`/cdd-implement`, or `/cdd-small-change` on the small-change lane). **Do not edit the roadmap file in this session.**

**Multi-PR issue** (§3-intent): Notes carry the whole phase, exact lines included. `## Roadmap reference` holds the phase's first line marked `(added by this task)` when this task also does it, else `None — adds the phase in Notes`.

Then print a digest, following "Talking to the human" in `CLAUDE.md`. It names the lane in one word (`standard`, or `fast` for the small-change lane); on the standard lane, the research (`no research`, what will be looked into, or left to the planner); and for a multi-PR issue, the proposed phase. No line says that no roadmap item is added. Show the full draft only if asked.

One approval covers the handoff, the lane and the research depth (checkpoint 2). Wait for it, then go straight to §7 and §8 without asking again.

## 7. Write the handoff file

On approval, write `~/.cdd/handoffs/<repo>/<branch>.md` with this structure:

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

Write `## Research` only when the user set a depth in §4c; without it the planner decides.

Create the per-repo handoff directory if it doesn't exist:

```bash
mkdir -p ~/.cdd/handoffs/<repo>
```

Then seed the task **state record** beside the handoff, with the **base branch** agreed in §4 (substitute it for the `$(…)` default when the task stacks on a branch not checked out here). The second call runs **on the small-change lane only** (on the standard lane do not call it: an absent marker *is* the standard lane). The third runs **in issue-driven mode only**, with the references in the order given, each exactly as the tracker reports it (the adapter's `.ref`):

```bash
cdd-state seed <branch> --base "$(git rev-parse --abbrev-ref HEAD)"
cdd-state lane <branch> small                    # small-change lane only
cdd-state issue-refs <branch> <ref> [<ref>...]   # issue-driven mode only
```

Run each as its own call, not chained, so a `cdd-state` too old for `lane` or `issue-refs` fails only that call and keeps the seeded record. If `lane` fails, the task runs the standard lane. If `issue-refs` fails, say so in one line: the task still runs, but its PR will have no close lines and the issues stay open.

## 8. Print the next command

After writing, print exactly:

```
Handoff: ~/.cdd/handoffs/<repo>/<branch>.md
Next: cdd-worktree <branch>
```
