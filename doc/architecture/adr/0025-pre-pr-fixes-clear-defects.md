# 0025: Fix clear defects, report the ones that need a decision

**Status:** Accepted; amended 2026-12-26 (defects outside the task; flagged items settled before the PR question, #213)

## Context

`/cdd-pre-pr` fixed stale docs directly but only flagged what its code review found. Sessions
read that differently: some fixed a bug anyway, others reported an obvious one-line defect and
left it, so it reached the PR open, or was fixed only when the human asked.

The same happened to small defects outside the task (#213). "Writing changes" in `CLAUDE.md`
welcomes fixing them, but the commands' stricter wording ("make exactly the change that was
approved") won, so sessions reported them. And in about 7 sessions across two projects
`/cdd-pre-pr` flagged an item with no clear pick, or proposed deferring it; the user then asked
which option was best, or answered "fold it here".

## Decision

1. **In the branch's own changes**, `/cdd-pre-pr`'s code review **fixes a clear defect itself** —
   one with a single obvious fix — reruns the gates it touches, and commits the fix with the
   session's reconciliation edits. It **flags** only what needs a judgement call: a design change,
   or more than one reasonable fix.
2. **Outside the task**, `/cdd-implement`, `/cdd-small-change`, `/cdd-pre-pr` and
   `/cdd-process-pr` fix a defect they come across when it has one clear, small fix that needs no
   human decision, with a test where one fits. It gets its own commit, so it can be reviewed or
   reverted alone. One that needs a decision (a design or behaviour choice, more than one
   reasonable fix, or a change well beyond the task's size) is reported, not fixed.
3. **Such a fix needs no new approval**, neither the small-change lane's nor the PR-review
   triage's: there is no decision in it, and the closing report names it.
4. **Every reported item carries one recommendation and what happens if it is left.**
   `/cdd-pre-pr` settles all of its own with the human, in one question, before it commits or
   offers a PR. Changes already in the tree when it started join that question.
5. **Two commands are left out.** `/cdd-merge-base` can run without asking, so its commits hold
   only the merge; `/cdd-plan` writes no code.

## Rejected alternatives

- Flag only: the human pays a round trip for a fix with no decision in it.
- Fix everything found: a design or behaviour choice, or a change well beyond the task's size, is
  the human's call, and a session making it unasked would bypass the plan's approval.
- State the rule once in "Writing changes" with a pointer from each command: `CLAUDE.md` also
  reaches `/cdd-plan` and `/cdd-merge-base`, and it was the commands' own wording that won.

## Consequences

- No checkpoint changes: the fix is local and unpushed (§2.11 rule 5), or, from
  `/cdd-process-pr`, pushed to a PR still under review. The human still reviews the whole PR.
- A PR can carry small commits unrelated to its task.
- The implementation session still never grades its own homework: fixes to its work come from
  the fresh pre-PR session.
