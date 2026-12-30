# 0051: Share command extensions as packages

**Status:** Accepted; partially supersedes [0020](0020-extend-commands-through-project-owned-extensions.md) (its rejection of a machine tier, and point 5's "no machine tier")

## Context

- ADR 0020 gave a project one place for its own steps, and rejected a machine tier for want of
  demand and because one machine could then change a project's workflow unreviewed.
- Issue #211 is the demand: personal additions (a diagram of the plan, a phone alert) belong to a
  person, not a project, and lived in private config nobody else could find or reuse.
- A package is instructions a session follows with the user's permissions, written by a stranger.

## Decision

1. **A package is a GitHub repo of text files** with a `cdd-<command>.md` per command it extends,
   in the shape of 0020's extension files. No manifest: the file names say what it extends.
2. **Three layers, in order:** the project's own file, packages the project adopted, then the
   user's personal packages. The command outranks all three, and no file overrides one before it.
   0020's "only adds" and "gates stay gates" hold for each.
3. **Personal packages act only outside the project** (the user's screen, phone or own tools),
   which answers 0020's objection. A name both adopted and personal runs only the adopted copy.
   They run unattended too, and a missing one is skipped silently.
4. **A project adopts by copying.** `cdd-extensions import` puts ordinary files in `.cdd/extensions/<name>/`
   with their source and commit, so the team reviews them in a PR and needs no install.
5. **Pinned to a commit that a branch or tag of the named repo contains.** GitHub also serves
   commits that exist only in a fork "from the parent repository"
   (<https://chainguard.dev/unchained/what-the-fork-imposter-commits-in-github-actions-and-ci-cd>).
   A switch belongs to the repo it was made for: `remove` cannot reach the switches of other
   projects, so another owner's package of the same name stays off until enabled.
6. **Seen, then agreed.** `add` and `update` show everything (for `update`, the diff), then Claude's
   findings, then ask. What cannot be shown whole is refused: non-text files, symlinks, submodules,
   over 100 kB. Hidden characters are written out.
7. **The review is advice.** It runs without tools, since a package can try to steer its reviewer,
   and gives findings, never a verdict. If it cannot run, `add` says "Not reviewed" and still asks.
   Trail of Bits: "No amount of scanning or LLM analysis can reliably detect malicious content in
   agent skills."
   (<https://blog.trailofbits.com/2026/06/03/the-sorry-state-of-skill-distribution/>). Choosing a
   package is the user's responsibility.
8. **Order:** alphabetical within a layer. `cdd-extensions order` changes it for personal packages, per
   project or everywhere; a committed `.cdd/extensions/order` does for adopted ones, so that it is
   the same for the whole team.
9. **Commands degrade safely.** Each still reads the project's own file directly and asks
   `cdd-extensions files` only for packages; without the helper, adopted packages still run by name.
   The shipped settings pre-approve listing and reading packages, never installing or enabling.

All sources accessed 2026-12-30.

## Rejected alternatives

- **Claude Code plugins or skills.** No documented way to attach to a named step of a command, and
  committing a plugin entry "doesn't download it to their machines"
  (<https://code.claude.com/docs/en/plugins/install.md>).
- **Fetching the one commit** (`git fetch <url> <sha>`): simpler, but accepts fork-only commits.
- **Branches, tags or short names** as the reference: they can move after the user approved.
- **One order setting for both layers:** a personal setting would reorder the team's steps.
- **Order chosen by the package** (numeric prefixes): it puts the author, not the user, in charge.
- **A community list of packages:** dropped by the user's decision.

## Consequences

- **Known limit:** "personal packages act only outside the project" is an instruction to Claude, not
  enforcement. A package runs with the session's permissions.
- The project's own and adopted files are committed and reviewed; a personal package is reviewed
  only by the person who installs it.
- The commands rely on a new helper feature, `ext-packages` (ADR 0044). An older helper skips
  personal packages, and `cdd-worktree` says it is behind.
