# 0048: Update an open PR without asking

**Status:** Accepted; amends [0038](0038-push-and-prepare-the-pr-in-a-guarded-subagent.md) and [0040](0040-ask-again-at-pr-open-only-when-an-issue-stays-open.md)

## Context

- With a PR already open, `/cdd-pre-pr` step 11 stopped with "push to update it" (ADR 0017,
  ADR 0038) and left the push to the human. It was left undone in three sessions, and one PR
  merged without the fixes the session had committed (#217).
- New commits can also make the open PR's description wrong, its close lines included, and
  nothing corrected it.
- The human already chose to publish this branch when the PR was opened, and reviews every
  change there before merging. A question before the push decides nothing.

## Decision

1. **The session looks for an open PR before it asks anything.** The code-host check moves from
   the PR opener into the session with it. With several open PRs, it takes the newest.
2. **An open PR is pushed to without asking, once nothing is wrong.** While a checklist item other
   than upstream drift is unsettled, nothing is pushed: the session settles it with the human
   first. A push that works is silent; one that fails is one line, never forced or retried
   another way.
3. **A wrong or incomplete description is corrected without asking**, and one line says what
   changed. The opener, still read-only, compares it with the branch and returns a corrected
   text; the session sends it. What is still true stays as written, the human's edits included.
4. **The description's complete or partial call on an issue stands** unless the branch clearly
   contradicts it, and the state record follows it. A recorded, still open issue that the PR
   completes but the description does not close is reported, never added.
5. **When the code host cannot be asked and the record names a PR, nothing is pushed**, in one
   line: that PR may be merged or closed.
6. **The code-host contract gains `pr-edit` and a `body` field on `pr-for-branch`**, both additive,
   so it stays at version 1. An adapter without `pr-edit` still gets the push; the description is
   left alone.

The six checkpoints do not change: this push was never one of them, and the merge stays with the
human. With no open PR, the question and ADR 0040's second ask stay as they were.

## Rejected alternatives

- **Asking "Push N commits to PR #M?"** (the issue's proposal): it decides nothing, as above.
- **A separate verb to read the description:** a second call and another guard entry, for a field
  of an answer the opener already reads.
- **Keeping the open-PR check in the opener:** it runs after the question, so the session would
  still ask first.
- **Pushing when only the state record names a PR:** the PR may no longer be open.
- **Adding a missing close line:** the human may have removed it on purpose.
- **Renaming step 11:** projects' extensions attach to it by title.

## Consequences

- A correction sends the whole description back, so keeping the human's wording rests on the
  opener's instructions; no test can prove it.
- An older adapter library is found by reading `describe.verbs`, so no upgrade order is needed
  (ADR 0044).
