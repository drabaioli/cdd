Make a small, pre-stated change end to end in one session: `/cdd-small-change` (takes no argument).

The build half of the **small-change lane**: it replaces `/cdd-plan` *and* `/cdd-implement` for a task the human declared small at scoping. It runs in the task's feature worktree. The lane has no plan file, so this session takes its own approval (step 3).

**Extensions.** First run `cdd-extensions files cdd-small-change`. It prints, in order, a `project <path>` or `personal <path>` line per extension file to follow, and a line starting `note` per problem: say each note in one line. If it is missing or fails, say so in one line and follow only `.cdd/extensions/cdd-small-change.md`, if there is one, as `project`. Read the files and follow them in that order alongside this command: each `##` heading names, by title, the step of this command it adds to. Where a note says a heading names no step, ask where it goes; skip it in a `personal` file. None can remove, skip, reorder or weaken anything here, least of all a point where this command waits for the human, nor override a file before it. Where one would, follow what comes first and say so in one line. A `personal` file acts only outside the project (the user's screen, phone or own tools), never on the repo, handoff, plan, state record, commits or PR; say in one line what it asks for that cannot be done here. With none, carry on.

## 1. Read the handoff

Derive the task's paths from git:

```bash
repo="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
branch="$(git rev-parse --abbrev-ref HEAD)"
echo "handoff: ~/.cdd/handoffs/$repo/$branch.md"
```

Read it in full. Its `## Requirements` are the done-test (normally one or two criteria), and `## Notes` carries any caveat or roadmap edit agreed at scoping. It has no `## Implementation prompt` and no `## Research`.

Then read only what the change itself touches, not the project's full context: a task that needs it is not small (step 2).

## 2. Confirm the task is still small (the off-ramp)

The eligibility heuristic, as applied at scoping:

> If you can state the finished diff in one sentence, before any exploration, it's small. If in doubt, take the standard lane.

Both bounds must hold. **Discovery**: there is nothing to find out (the one-sentence test). **Durability**: there is no reasoning worth carrying into the next window (the small-change lane writes no plan file). The bar is **not** line count.

Judge it again now. If the task is not small (the diff cannot be stated, a design question is hiding in it, the reasoning behind it would be worth reading later), **stop, write nothing, and tell the user to run `/cdd-plan` in this same worktree**, saying in one line which bound failed. A task that needs anything looked up outside the repo fails the discovery bound: take the off-ramp, and never spawn researchers on this lane. `/cdd-plan` works from this handoff as it stands.

Take the off-ramp rather than talk yourself past it.

## 3. Checkpoint: approve the concrete change

This is checkpoint 3: the human approves the change itself. State it, plus any doc or roadmap edit step 5 will apply, following "Talking to the human" in `CLAUDE.md`. If stating the change takes more than a few lines, step 2's answer was wrong.

Then ask for approval, and iterate until you get it. **Write nothing — inside the repo or out of it — until the answer is yes.**

## 4. Make the change

For the task, make exactly the change that was approved. If reality contradicts it (the file does not say what you said it says, the edit turns out to need a second one), go back to step 3 with the correction; never widen the change silently.

**Defects outside the task** (ADR 0025). Fix one you come across when it has one clear, small fix that needs no human decision: in its own commit, with a test where one fits, named in the closing report. Report, don't fix, one that needs a decision (a design or behaviour choice, more than one reasonable fix, or a change well beyond the task's size), with one recommendation and what happens if it is left. Such a fix needs no new approval: step 3 covers only the task's own change.

## 5. Update the docs

Update the architecture and feature docs the change affects, `CLAUDE.md` where the change alters what it describes, and the roadmap: tick the completed checkbox and apply any edit the handoff's `## Notes` pre-approved. A change is not done until the docs match it. An edit to `CLAUDE.md` states the rule and points to the doc that owns the detail; it never extends a list of what the project has or does.

Rationale lives once: where the change touches a rule whose argument already has a home, shrink any other restatement of it to the rule plus a pointer there.

## 6. Verify

Run the check runner `CLAUDE.md` declares, whole, not a subset chosen for a small diff. If it declares none, run every gate command it lists under Build & test; if it lists none either, say that nothing verified the change.

When a gate fails, fix what it reports and re-run that gate, then the runner whole. Fix a failure when it has one clear fix; a fix that would widen the approved change goes back to step 3 with the correction, but a failure caused by a defect outside the task follows step 4's rule instead. Leave it failing and report it when it needs a judgement call: silencing the check (a suppression, a skipped or weakened test) or more than one reasonable fix. Stop after three rounds on a gate that still fails.

Report failures with their output, not a summary of them. A gate whose tool is missing has failed, not skipped: say which tool to install.

## 7. Commit

Commit locally, **no push**, following the commit conventions in `CLAUDE.md` (a placeholder still in angle brackets declares none; with none declared, follow the repo's recent history). Commit only the files you changed, adding them by path; never `git add -A`. If the tree holds changes you did not make, report them, do not commit them.

Then advance the task **state record** (advisory; it skips silently if the record is absent):

```bash
cdd-state set implementation_done
```

This lane skips `plan_written`; that is expected.

## 8. Print the next command

Print a closing report first, following "Talking to the human" in `CLAUDE.md`.

Then fetch the task's base branch (`cdd-state get base_branch`, else the default branch) and print the one line that applies, the first when the base has commits this branch lacks:

```
Next: open a new session and run /cdd-merge-base
Next: open a new session and run /cdd-pre-pr
```
