# 0043: Bootstrap from an existing project description

**Status:** Accepted

## Context

- `/cdd-bootstrap` only interviewed from cold. A project description written beforehand had to be
  re-narrated answer by answer (#63).
- Process doc §2.5 defines a founding document, frozen after bootstrap as the record of why the
  project was shaped that way, but nothing wrote one.

## Decision

- `/cdd-bootstrap` takes one optional path. It changes only where step 1's material comes from: a
  confirmation pass over the document, each discovery heading marked covered, vague or missing. A
  heading the document does not answer is asked, never inferred. The engineering floor, the
  toolchain and the tracker and code host are always asked, since a description rarely settles
  them. Every checkpoint and every later step stays as it was.
- Degrade, never fail: a missing, unreadable or binary file gets one line and the full interview.
  Whether the file is a project description is judged by reading it, not by its name or extension.
- At the step-1 checkpoint the command asks whether to keep the document as the founding document,
  **default no**, suggesting yes only when it records reasoning (why this shape, alternatives
  weighed). On a yes, the scaffold commit carries a byte-for-byte copy at
  `doc/knowledge_base/founding-document.md` and a knowledge-base index line marking it frozen and
  pointing to `project-overview.md`. Gaps are filled in the overview, never in the copy.

Practice elsewhere supports the frozen original with a pointer, keeping only documents that record
trade-offs, and asking rather than guessing (all accessed 2026-12-14):

- Rust RFC Book, <https://rust-lang.github.io/rfcs/introduction.html>: "In general, once accepted,
  RFCs should not be substantially changed." and "More substantial changes should be new RFCs,
  with a note added to the original RFC."
- Michael Nygard, <https://cognitect.com/blog/2011/11/15/documenting-architecture-decisions>: "If a
  decision is reversed, we will keep the old one around, but mark it as superseded."
- Malte Ubl, "Design Docs at Google", <https://www.industrialempathy.com/posts/design-docs-at-google/>:
  "Focus on those trade-offs to produce a useful document with long-term value."
- GitHub Spec Kit, <https://github.com/github/spec-kit/blob/main/spec-driven.md>: "Don't guess: If
  the prompt doesn't specify something, mark it."

## Alternatives rejected

- **A separate bootstrap-from-a-document command.** It would duplicate every later step to change
  one.
- **Always keeping the document** (the issue's proposal). A thin or partial description is not
  worth keeping; the human decides.
- **Merging it into `project-overview.md`, or editing the copy to fill gaps.** The founding
  document records the reasoning at founding; the overview is the living description.
- **Judging the input by its extension.** The filename is not load-bearing; content is.

## Consequences

- A no-argument run, or a "no", produces the same scaffold as before.
- The bootstrap script substitutes the two identifiers in every overlaid text file, so a kept
  document containing a literal `<PROJECT_NAME>` or `<PROJECT_DIR>` has it replaced. Accepted:
  harmless and unlikely.
