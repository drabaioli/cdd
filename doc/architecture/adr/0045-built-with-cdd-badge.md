# 0045: Built with CDD badge

**Status:** Accepted

## Context

- Nothing visible marked a project as running CDD: a reader of its README could not tell which
  workflow it follows, or find CDD from it.
- The template ships no README. A new project's README comes from the template roadmap's suggested
  README task; an existing project's README is its own, and `/cdd-retrofit` never touched one.

## Decision

- Every CDD project carries this exact badge in its README, flat style to match CDD's own badge
  row:

  ```markdown
  [![Built with CDD](https://img.shields.io/badge/Built%20with-CDD-2ea44f.svg)](https://github.com/drabaioli/cdd)
  ```

- It is always added, never offered as an option. A project may delete it by hand.
- The line ships once, in the template roadmap's README task. `/cdd-bootstrap` gets it through
  that task, kept verbatim when folded into the new roadmap; no separate README step.
- `/cdd-retrofit` adds it in both modes, reading the line from the template roadmap. It skips when
  the badge is already there, when the README's git history shows it was removed, and when there
  is no Markdown README; it never creates a README.

## Alternatives rejected

- **Offering the badge as an option.** Every project would face one more question for a line it
  can delete in a second.
- **Coloured, logo and for-the-badge variants.** Tried in discussion; flat matches the badge row
  CDD and most projects already have.
- **Retrofit creating a README when none exists.** An existing project's README is its own; on
  install the roadmap's README task carries the badge.
- **Re-adding a removed badge on every upgrade.** It would fight a deliberate removal.

## Consequences

- The badge's URL appears in CDD's `README.md`, the template roadmap and this record; the retrofit
  command matches only its `img.shields.io/badge/Built%20with-CDD` prefix.
- The template roadmap's README task is worded to stay within the 200-character roadmap item cap
  (process doc §2.2) once `/cdd-bootstrap` folds it in as a checkbox; no gate checks the
  suggestion list itself, so lengthening it is caught only downstream.
