# 0039: Review the pre-PR diff in a read-only subagent

**Status:** Accepted

## Context

- `/cdd-pre-pr` step 3 read every changed file into the main session's context, and those reads
  stayed there for every step after it; on a large branch the review crowded out the
  reconciliation and the PR that follow (#187).
- The session that reviewed was briefed like the one that built the change, and the plan's
  reasoning anchors a reviewer. "Handing the same task to a subagent doesn't make the answer any
  better. A fresh reviewer does help, because it hasn't seen your reasoning"
  ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md)). Author
  framing measurably cuts detection: "Framing a change as bug-free reduces vulnerability
  detection rates by 16–93%", with "false negatives increase sharply while false positive rates
  change little" ([Mitropoulos et al., arXiv 2603.18740](https://arxiv.org/html/2603.18740v1),
  security review under adversarial framing; an honest plan is milder).
- The check runner ran once, in step 2. Steps 3–8 then edit files that gates read (`seams`,
  `drift`, `roadmap-length`, `transitional`, `practices`), so the checklist could report a tree
  that no longer existed, and step 10 committed it unchecked (#186).
- The shipped agents (§2.17) were the web-only researcher (ADR 0015) and the PR opener, whose
  shell a per-agent hook holds read-only (ADR 0038).

## Decision

1. **A read-only subagent, `cdd-reviewer`, does step 3's review.** File tools plus a shell held
   by the shipped guard hook (`.claude/hooks/cdd-pr-opener-guard.sh`, extended per agent) to
   `git diff …`, `git grep …` and `git show <rev>:<path>`, one per call: the branch's diff, a
   search, and the base version of a file, never `git log` or a commit, so never a commit
   message. A reviewer with file tools only would see neither what changed nor the base, and
   where the host offers no Grep tool it could not search. `git grep`'s `-O` runs a pager, so it
   is denied.
2. **Its brief is the standard, not the reasoning**: the base branch, the changed files in the
   review scope, step 2's gate results, and the handoff's `## Requirements` with the plan's
   `## Open questions resolved`, copied verbatim — so the plan schema asks that section for
   each decision, not its reasoning. It applies `CLAUDE.md`'s "Writing changes", already in
   a subagent's context, and reads the coding standard itself. Never the plan's other sections, the handoff's prompt or commit
   messages. ADR 0031's scope is unchanged.
3. **An evidence bar, and no findings is normal.** Only what the branch introduces: "focus ONLY
   on … newly added by this PR. Do not comment on existing … concerns"
   ([Anthropic's security-review prompt](https://github.com/anthropics/claude-code-security-review/blob/main/.claude/commands/security-review.md?plain=1)).
   Each finding cites a `file:line` "in the source, not an inference from naming"
   ([Code Review customization](https://code.claude.com/docs/en/code-review-customize.md)) and
   carries a concrete failure scenario — for a rule finding, the rule and the offending line —
   and may propose a reproduction. A doubtful finding that meets the bar is still reported:
   decision 4's check, not the reviewer, drops the ones that do not hold.
4. **The session checks each finding against the code before acting on it**, running any
   proposed reproduction, and drops one that does not hold — Code Review's "verification step
   checks the candidate findings against the code and filters out false positives"
   ([Code Review](https://code.claude.com/docs/en/code-review.md)). The session must read the
   cited lines to fix them anyway. Then ADR 0025's fix-or-flag split applies, in the session.
5. **A project without the agent reviews in-session**, after one line pointing at
   `/cdd-retrofit`. Unlike ADR 0038's PR opener, which is skipped, the review is not optional.
6. **The check runner reruns before step 10's commit when the session edited any file since
   step 2** — the files step 10 commits, which the session already tracks. The checklist reports
   that run. A gate the session's edits broke is fixed under ADR 0032's rule (one clear fix, at
   most three rounds), else reported ✗ with its output. With no edits, no rerun.

## Rejected alternatives

- Several narrow reviewers, or a numeric confidence threshold: the scope is already narrow
  (ADR 0031), cost multiplies per reviewer, and the evidence bar plus the session's check do the
  filtering.
- A separate verifier subagent: the session reads the cited lines to fix them anyway.
- Giving the reviewer the opener's full git reads: `log` and a commit `show` expose commit
  messages, the author's framing.
- A separate guard hook for the reviewer, or renaming the existing one: the first duplicates the
  hook's parsing; the second costs a `/cdd-retrofit` rename row for a file name.
- Skipping the review when the agent is missing, as ADR 0038 does for the PR opener.
- A tree snapshot to detect edits since step 2: the session's list of edited files decides it.
- A new step for the rerun: it renumbers the steps other text cites.

## Consequences

- The guard hook now holds two agents, each with its own allowlist; the `pr-opener-guard` gate
  tests both. The ship-time assertion allows Bash for both only while the hook ships and is wired.
- The review's file reads stay out of the main session's context; only the findings and the
  requirements verdict enter it.
- No checkpoint changes; the review still ends in the session's fix-or-flag.
