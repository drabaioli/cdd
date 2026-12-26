# 0050: One rule for what commands print

**Status:** Accepted; extends [0023](0023-say-nothing-when-all-is-normal.md); amends [0004](0004-conditional-merge-base-approval.md), [0015](0015-research-as-a-phase-of-planning.md) and [0047](0047-apply-retrofit-changes-then-flag.md)

## Context

- 36 approved digests across three projects had medians of about 300 to 490 words, and in about 7
  sessions the user still had to ask why the task was needed (#216). "A few lines" did not hold,
  and the per-command lists of what "usually earns a line" worked against it.
- Some approvals were asked twice: before writing a file whose digest had just been approved, or
  for a lane, a research depth or a destination the same digest already named.

## Decision

1. **"Talking to the human" in `CLAUDE.md` (and the template's) is the one rule** for every digest,
   assessment, triage, closing report and question: why first, at most 6 one-line bullets, nothing
   said twice, one next step. Failures, deviations, altered tests and the human's decisions are
   listed even past the 6, so the cap cannot hide them. A command points to the rule and adds only
   what the rule cannot know.
2. **A yes is acted on.** What was approved is not asked again, and a yes with changes is applied.
   All six checkpoints still wait for the human. Questions stay apart where deciding them one at a
   time is safer or easier: merge resolutions, items to adopt, retrofit items, anything
   outward-facing.
3. **Exceptions:**
   - `/cdd-pre-pr`'s checklist prints every item, ✓ or ✗, because the user scans it for ✗;
     the defects its review fixed follow, one line each (0025).
   - `/cdd-bootstrap` shows the full definition and roadmap, because that text is what is approved.
   - `/cdd-process-pr`'s triage and `/cdd-merge-base`'s conflicts are listed in full, because every
     item is a decision.
   - `/cdd-retrofit`'s closing report lists every item in its categories, because nearly all are
     for the user to act on and upstream candidates are recorded nowhere else.

This changes three earlier decisions: an automatic merge is reported only afterwards (0004); the
plan digest no longer says that research was skipped or changed nothing (0015); and `/cdd-retrofit`
prints its routine writes as counts, with the list in the commit body and handoff (0047).

## Rejected alternatives

- **A list of what to print in each command:** the approach that failed.
- **One question per command, covering everything:** it forces unrelated or risky decisions into a
  single yes.

## Consequences

- No gate measures a digest; the cap rests on the instructions.
- Projects receive the rule at their next `/cdd-retrofit`, which upgrades that `CLAUDE.md` section.
