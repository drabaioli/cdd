Implement the task from its approved plan file, update the docs, and commit locally: `/cdd-implement` (takes no argument).

Run in a **fresh** context in the feature worktree. The plan was approved at checkpoint 3: ask for no approval of your own, and do not quietly decide anything about the task that the plan does not say.

**Extensions.** First run `cdd-extensions files cdd-implement`. It prints, in order, a `project <path>` or `personal <path>` line per extension file to follow, and a line starting `note` per problem: say each note in one line. If it is missing or fails, say so in one line and follow only `.cdd/extensions/cdd-implement.md`, if there is one, as `project`. Read the files and follow them in that order alongside this command: each `##` heading names, by title, the step of this command it adds to. Where a note says a heading names no step, ask where it goes; skip it in a `personal` file. None can remove, skip, reorder or weaken anything here, least of all a point where this command waits for the human, nor override a file before it. Where one would, follow what comes first and say so in one line. A `personal` file acts only outside the project (the user's screen, phone or own tools), never on the repo, handoff, plan, state record, commits or PR; say in one line what it asks for that cannot be done here. With none, carry on.

## 1. Read the plan

Derive the task's paths from git:

```bash
repo="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
branch="$(git rev-parse --abbrev-ref HEAD)"
echo "plan:    ~/.cdd/handoffs/$repo/$branch.plan.md"
echo "handoff: ~/.cdd/handoffs/$repo/$branch.md"
```

Read the plan first, in full, starting from its `## Summary`. Then read the handoff's `## Requirements`: they are the done-test.

How to treat the plan's sections:

- `## File map` names the files to open and the conclusion reached about each. Re-read those files.
- `## External findings` is quoted verbatim. Trust it; do not re-run the searches. Act on each finding's disposition; check a "to verify" finding the way `## Verification` says.
- `## Dead ends` lists rejected approaches. Do not re-explore them.
- `## Open questions resolved` answers are settled; do not reopen them unilaterally.

## 2. Deviation rule: stop and report, never improvise

If reality contradicts the plan, **stop and report to the human**. Do not silently pick a different approach, and do not re-derive the task from the handoff.

Two expected cases:

- **The plan's anchors no longer match the tree** (e.g. a `/cdd-merge-base` ran since planning). If the cited `file:line` lines no longer say what the plan says, stop, report which anchors drifted, and offer to re-run `/cdd-plan` against the merged tree.
- **The plan file is not there** (task-ref sync is off, its default, or an older worktree helper did not carry it). Say plainly that the plan is not on this machine, and offer to copy it from the machine that wrote it, or to re-run `/cdd-plan`. **Never improvise the work from the handoff alone.**

Anything smaller (a stale line number, a renamed file, a step that turns out to be a no-op) is your judgement call; mention it in the closing report.

**Record an agreed departure.** Only when the human explicitly asks for or agrees to a departure from the plan or the requirements, at any point in this session, add a line to the plan file's `## Open questions resolved`: what the plan or requirement said, and what replaced it. Never record one you decided alone.

## 3. Implement

Work the plan's `## Approach` steps in order.

**Defects outside the task** (ADR 0025). Fix one you come across when it has one clear, small fix that needs no human decision: in its own commit, with a test where one fits, named in the closing report. Report, don't fix, one that needs a decision (a design or behaviour choice, more than one reasonable fix, or a change well beyond the task's size), with one recommendation and what happens if it is left.

## 4. Update the docs

Apply the plan's `## Doc and roadmap edits`: the architecture and feature docs, `CLAUDE.md` where the change alters what it describes, and the roadmap (ticking the completed checkbox and applying any pre-approved edits). A change is not done until the docs match it. An edit to `CLAUDE.md` states the rule and points to the doc that owns the detail; it never extends a list of what the project has or does.

Rationale lives once: where the change touches a rule whose argument already has a home, shrink any other restatement of it to the rule plus a pointer there.

## 5. Verify

Run what the plan's `## Verification` names: the check runner `CLAUDE.md` declares (with none declared, each gate it lists under Build & test; with none listed either, say that nothing verified the change), plus any assertions or tests the plan says to add or extend.

When a gate fails, fix what it reports and re-run that gate; once it passes, run the runner whole again. Fix a failure when it has one clear fix. Leave it failing and report it when it needs a judgement call: silencing the check (a suppression, a skipped or weakened test), departing from the plan (step 2), or more than one reasonable fix. Stop after three rounds on a gate that still fails. Report every remaining failure with its output, not a summary of it.

## 6. Commit

Commit locally, **no push**, following the commit conventions in `CLAUDE.md` (a placeholder still in angle brackets declares none; with none declared, follow the repo's recent history). Commit only the files you changed, adding them by path; never `git add -A`. If the tree holds changes you did not make, report them, do not commit them.

Then advance the task **state record** (advisory; it skips silently if the record is absent):

```bash
cdd-state set implementation_done
```

## 7. Summary

Print a closing report, following "Talking to the human" in `CLAUDE.md`, with any deviation from the plan and why.

Then fetch the task's base branch (`cdd-state get base_branch`, else the default branch) and print the one line that applies, the first when the base has commits this branch lacks:

```
Next: open a new session and run /cdd-merge-base
Next: open a new session and run /cdd-pre-pr
```
