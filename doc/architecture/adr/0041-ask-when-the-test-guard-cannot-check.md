# 0041: Ask when the test guard cannot check

**Status:** Accepted

## Context

- ADR 0033's test guard needs `jq` and `git`. Its consequences accepted that a missing `jq` makes
  the hook exit non-zero, which Claude Code treats as a non-blocking error, so the edit proceeds
  unguarded. A missing `git` was silent too: the hook took it for "not in a git repo".
- Process doc §2.18 says nothing silently does less when a tool is missing. The guard did (#189).

## Decision

When `jq` or `git` is missing, the hook asks the human before the edit, naming the missing tool
and saying the edit could not be checked. It still never denies.

## Alternatives rejected

- **Carving the exception into §2.18.** It would keep the one quiet degrade the posture rules out.
- **Blocking every edit** (exit 2). ADR 0033 rejected blocking on hook failure; this is the same
  choice in another form, and it stops the session rather than letting the human decide.

## Consequences

- With `jq` missing, every edit asks, test or not: the path cannot be parsed. This is rare,
  because install and bootstrap refuse to run without `jq`.
- ADR 0033's consequence on a missing `jq` no longer holds; its other decisions stand.
