# 0040: Ask again at PR open only when an issue stays open

**Status:** Accepted; amended by [0048](0048-update-an-open-pr-without-asking.md) (no second ask when updating)

## Context

- ADR 0038 has `/cdd-pre-pr` ask "Go ahead?" after the PR opener returns whenever the PR involves
  a recorded issue — a complete call included — or no state record was found.
- In the common case every recorded issue is judged complete and closes on merge. The second
  ask then holds nothing to decide: the human already said yes to opening the PR, the close
  lines are in the PR body they review, and nothing closes before they merge. Asked anyway, it
  reads as a malfunction and trains a reflexive yes.

## Decision

1. **The session asks again only when a recorded issue would stay open after the merge**: one
   judged partial (ADR 0024), one given no close line (no usable tracker, or none that phrases
   one), or no state record found. That is the one call the human may want to reverse before
   the push. A complete call closes nothing until the merge the human performs.
2. **Otherwise the first yes covers it**: the session prints the opener's confirmation lines,
   saying which issues will close, and pushes.

## Consequences

- A normal run with recorded issues asks once, like one without.
- A complete call the human disagrees with is corrected on the open PR (its body and
  `cdd-state partial-refs`) rather than at an ask.
- ADR 0038's decision 2 is narrowed accordingly; its other decisions stand.
