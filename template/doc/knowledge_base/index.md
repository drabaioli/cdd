# <PROJECT_NAME> Knowledge Base

Project metadata and history. Mostly append-only.

## Contents

- `project-overview.md`: the project charter — what it is, why it exists, what it does and explicitly does not do, its constraints and architecture intentions. Kept current (see Conventions).
- `roadmap.md`: implementation roadmap (the central workflow artifact).
- `engineering-practices.md`: the project's engineering floor — each practice marked *enforced* (a named check-runner gate holds it), *upheld* (a named non-gate mechanism, such as `/cdd-pre-pr`, holds it) or *expected* (committed, tracked on the roadmap until mechanized).
- `coding-standard.md`: how code is written here — names, comments, types, formatting, and the project's own language rules.
- `<investigation-notes>.md`: deep dives done in the course of the project that don't fit into architecture or feature docs.

## Conventions

- **The project overview is kept current.** It is the exception to the append-only rule: `project-overview.md` describes what the project is *today*, so update it as scope and constraints evolve rather than appending. (A separate founding document, if you keep one, follows the append-only rule.)
- **The coding standard evolves with the project.** When `/cdd-pre-pr` flags a new convention established during a change, update the standard in the same PR.
- **Investigation notes are durable.** They document research that informed a decision. Even if the conclusion later changes, the notes themselves should remain.

## What does not belong here

- **Current system structure**: goes in `doc/architecture/`.
- **Current system capabilities**: goes in `doc/features/`.
- **Decisions** of any kind (structural, design, tooling): an ADR in `doc/architecture/adr/`.
