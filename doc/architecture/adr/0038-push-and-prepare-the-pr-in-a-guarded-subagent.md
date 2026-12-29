# 0038: Push and prepare the PR in a guarded subagent

**Status:** Accepted; partially superseded by [0040](0040-ask-again-at-pr-open-only-when-an-issue-stays-open.md) (the second ask only when a recorded issue would stay open); amended by [0049](0049-update-an-open-pr-without-asking.md) (an open PR is pushed to without asking); amended 2026-12-29 (the push, `pr-create`, `pr-edit` and `pr-reply` are allowed in the shipped settings)

## Context

- `/cdd-pre-pr` step 11 opens the PR but never pushed the branch, and no earlier session does:
  `cdd-worktree` creates it locally. The code host's `pr-create` needs a pushed branch (the
  GitHub adapter fails with "no pushed branch"; the GitLab contract says the same), so the
  step failed on every first PR (#184).
- Step 11 holds the command's most intricate rules — tracker resolution, the per-issue
  complete/partial judgement, close tokens, per-backend merge semantics — and runs last, when
  the session's context is fullest (#188).
- Until now only `/cdd-process-pr` pushed (process doc §2.11, §4.1), and every agent CDD shipped
  was read-only (§2.17).

## Decision

1. **`/cdd-pre-pr` pushes the branch on the human's yes to opening the PR**, immediately before
   `pr-create`, and the question says so. The yes already approves publishing; the push is
   the PR's precondition; a "no" pushes nothing, and a failed push opens nothing and is never
   retried another way. `/cdd-pre-pr` becomes the second pushing session, beside
   `/cdd-process-pr`.
2. **A subagent, `cdd-pr-opener`, prepares the whole PR from a clean context**: the code-host
   checks, an already-open PR, the base on the remote, the tracker, each recorded issue's
   judgement, the close tokens, the title and the body. It returns one stop line or a ready
   confirmation. It runs after the human's yes, so a normal run asks once; the session asks
   again only when the result holds something to decide — a recorded issue's complete or partial
   call (ADR 0024) or a missing state record. The asks and every write — recording partial
   references, the push, `pr-create`, the state record — stay in the main session.
3. **It is the first shipped agent with a shell**, held to read-only commands by a shipped
   per-agent `PreToolUse` hook on Bash, `.claude/hooks/cdd-pr-opener-guard.sh`: git reads, the
   adapters' read verbs, `cdd-state get`, `test` and `ls`, one per call; anything else, or
   anything chained, redirected or substituted, is denied. Other sessions' calls pass untouched.
   Issue text is untrusted input, and this agent reads it beside a shell.
4. **A project without the agent** (not yet upgraded) fails the spawn: the session skips opening
   the PR, points at `/cdd-retrofit`, and never prepares it itself. No file pre-check: the failed
   spawn is the check, and also sees an agent defined outside the project.
5. **The shipped settings allow the push, `pr-create`, `pr-edit` and `pr-reply`**, because auto
   mode blocked the first two after the PR had been approved, and the other two are the writes
   `/cdd-pre-pr` and `/cdd-process-pr` make to an open PR. The push is allowed only as
   `git push -u origin HEAD`, so any other form, `--force` included, is still checked. The
   session runs each as a call of its own: a compound command runs unprompted only when every
   part of it is allowed.

## Rejected alternatives

- A separate open-PR command: it turns one yes into a new session to launch (#188).
- A draft-only subagent with file tools alone, fed staged copies of the diff and issues: it moves
  only the wording, and leaves the tracker, adapter and close-token rules in the full context.
- A shell-capable subagent held by its instructions only: an issue body could talk it into a
  write.
- Preparing the PR before the ask: the human waits on the subagent before they can say no.
- A `/cdd-pre-pr open` mode that skips to step 11: left out by the human when scoping.

## Consequences

- The guard matches command text, like allow rules: it is a tight allowlist that refuses shell
  metacharacters and file-writing git options, and a gate (`pr-opener-guard`) tests it. The
  ship-time assertion allows Bash for this agent only, and only while the hook ships and is
  wired.
- The guard depends on Claude Code firing `PreToolUse` hooks for a subagent's Bash calls with
  `agent_type` set to the agent's name, as it does for the researcher's fetches (ADR 0015).
- The allow rules hold in every session and on every branch, the default branch included, so the
  yes to opening the PR rests on the command's instructions, with no permission prompt behind it.
  Auto mode's own checks do not run on the four commands. A code-host adapter outside `.cdd/` is
  not covered.
- `pr-edit` and `pr-reply` are allowed for any PR number, so no prompt would catch a wrong edit
  or reply.
- Every Bash call in every session now runs the hook; for anything but the opener it exits at
  once.
