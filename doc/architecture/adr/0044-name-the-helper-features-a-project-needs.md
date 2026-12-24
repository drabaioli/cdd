# 0044: Name the helper features a project needs

**Status:** Accepted; amended by [0046](0046-run-worktree-done-unattended.md) (a name may serve an outside consumer)

## Context

- One installed helper serves every CDD project on a machine, while each project's commands are
  retrofitted one at a time (process doc §2.8). Issue #80 left two parts of fleet migration open:
  a handshake for skew a capability probe cannot see, and a place for an upgrade's rollout order.
- The skew a probe cannot see is an older helper under a newer project: `cdd-state set` rejects a
  stage the project's commands use, the stage index returns nothing for it, and a resume does not
  materialize a sidecar the helper predates. The same happens across machines when one machine's
  helper is older. Until now each case got a hand-written one-off warning (`cdd-worktree`'s
  `plan_written` check).
- ADR 0014 keeps an install from a CDD checkout current on pull, so the gap is mainly machines
  without a checkout and machines whose sync hook is off.

## Decision

1. **The project states what it needs.** `.claude/cdd-helper-needs` lists, one per line, the
   helper feature names its commands rely on (`#` lines are comments). The template ships it and
   it is CDD-managed, so `/cdd-retrofit` upgrades it with the commands it describes; it cannot
   fall behind them.
2. **The helper states what it has.** `cdd-worktree-features` lists the names this install has.
   One list covers the whole install, since both helpers and the adapter library ship and install
   together (ADR 0014).
3. **The comparison.** `cdd-worktree` and `cdd-worktree-resume` compare the two right after
   entering the worktree. A needed name the helper lacks prints one stderr line naming the
   missing names and `cdd-worktree.sh update`, and the command goes on. Extra helper names, equal
   lists and a missing file print nothing. It never blocks, and adds no session step.
4. **§2.8 reconciled.** A probe still decides behaviour; the handshake only warns, in the
   direction a probe cannot see, and compares feature names, never a version.
5. **Adding a feature.** The name goes into the helper first (the same PR or an earlier one), then
   into the template's needs file. A name is never renamed, nor removed from the helper; it is
   dropped from the template's needs file once no command relies on it. A test holds every
   template name to the helper's list. A name only an outside consumer such as cdd-dash relies on
   stays out of the needs file (0046).
6. **The existing one-offs.** `cdd-worktree`'s `plan_written` warning is removed; it is the first
   name, `plan-split`. `cdd-state`'s "update" hint on a refused call stays: it is the remedy at
   the failure site and also reaches projects without the file. `/cdd-retrofit`'s `cdd-state
   stages` probe stays: it decides a behaviour (skipping the task record), the kind of probe §2.8
   keeps, and runs from the CDD checkout, where sync keeps the helper current. No piece is marked
   transitional.
7. **Rollout order.** A change that adds a name to the template's needs file, or changes what an
   outside consumer (cdd-dash) reads from CDD's files, carries a `Rollout:` line in its PR
   description ordering the artifact kinds: the consumer, the helpers (at merge), projects at
   their next `/cdd-retrofit`. A convention in this repo only (`CLAUDE.md` and
   `.cdd/extensions/cdd-pre-pr.md`): boundary-crossing changes are made here.

Practice elsewhere (all accessed 2026-12-15):

- git protocol v2, <https://git-scm.com/docs/gitprotocol-v2>: agent strings "MUST NOT be used to
  programmatically assume the presence or absence of particular features."
- LSP 3.17, <https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/>:
  "A missing property should be interpreted as an absence of the capability." and clients
  "should ignore server capabilities they don’t understand".
- git repository format, <https://git-scm.com/docs/repository-version>: "version bumps should be
  kept to an absolute minimum." Its refuse-on-unknown rule is not taken: §2.8 warns, never
  refuses.
- Kubernetes release notes, <https://kubernetes.dev/docs/guide/release-notes>: a PR needing user
  action includes "action required" in its release note; the per-change note by convention.

## Alternatives rejected

- **A single helper version number the project requires.** As small, but §2.8 and ADR 0014
  reject version stamps, and a bump warns helpers missing features a project does not use.
- **The check in `cdd-state`.** Its output reaches Claude's tool output, repeated per call, and the
  human only if relayed.
- **The file under `.cdd/`.** `.cdd/` is project-owned; the template ships nothing there.
- **Scanning the project's commands for helper verbs.** Too heavy (ADR 0014).
- **Deriving the need from `.claude/cdd-baseline`.** Needs CDD history and can be `unknown`.
- **A hook or a command step.** Adds a session step.
- **A gate for the rollout line, or a machine-readable ordering record.** The PR description is
  not in the repo, and the handshake already catches the helper-behind-project half; publishing
  upgrade stops is #203's ground.
- **A separate upgrade file per change** (Symfony's `UPGRADE-*.md`). More structure than CDD's
  rare boundary crossings need.

## Consequences

- Helpers older than this change never read the file: the handshake's floor is this helper.
  ADR 0014's sync and `update` close that gap.
- Removing the old warning drops its "`cdd-state` missing or older than `cdd-worktree`" case;
  `cdd-state`'s own error on a refused call still names the fix.
- A convention can be forgotten; GitLab found required stops months after they were introduced
  (<https://docs.gitlab.com/development/avoiding_required_stops/>). The pre-PR step is the
  reminder.
- #87 (one helper serving several workflows' templates): the shape stretches unchanged, each
  template shipping its own needs file against the one helper list, provided names stay unique
  across workflows.
- #181: does not make its fleet check mechanical; no machine sees the whole fleet.
- #203: not needed for the handshake.
