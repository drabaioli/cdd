# 0051: Share command extensions as packages

**Status:** Accepted; partially supersedes [0020](0020-extend-commands-through-project-owned-extensions.md) (its rejection of a machine tier, and point 5's "no machine tier"); amended 2027-01-01 (points 6 and 7: a summary instead of the full text; point 13: allow rules)

## Context

- ADR 0020 gave a project one place for its own steps, and rejected a machine tier for want of
  demand and because one machine could then change a project's workflow unreviewed.
- Issue #211 is the demand: personal additions (a diagram of the plan, a phone alert) belong to a
  person, not a project, and lived in private config nobody else could find or reuse.
- A package is instructions a session follows with the user's permissions, written by a stranger.

## Decision

1. **A package is a GitHub repo of text files** with a `cdd-<command>.md` per command it extends,
   in the shape of 0020's extension files. No manifest: the file names say what it extends.
2. **Two kinds of extension.** A *project extension* is in the repo's `.cdd/extensions/`,
   committed, for the whole team. A *personal extension* is in `~/.cdd/extensions/`, for one user.
   A command follows the project's first, and in each kind hand-written files before packages. The
   command outranks them all, and no file overrides one before it. 0020's "only adds" and "gates
   stay gates" hold for each.
3. **Personal extensions act only outside the project** (the user's screen, phone or own tools),
   which answers 0020's objection. They run unattended too. Where the project has its own copy of a
   package, only that copy runs.
4. **A package starts personal; importing makes it the project's.** `cdd-extensions import` puts
   ordinary files in `.cdd/extensions/<name>/` with their source and commit, so the team reviews
   them in a PR.
5. **Pinned to a commit that a branch or tag of the named repo contains.** GitHub also serves
   commits that exist only in a fork "from the parent repository"
   (<https://chainguard.dev/unchained/what-the-fork-imposter-commits-in-github-actions-and-ci-cd>).
6. **Summarised, then agreed.** `add` and `update` show a summary (for `update`, which files and rules
   changed), then facts the script finds itself, then Claude's findings, then ask. Answering `v`
   shows the full text, for `update` the diff first. Printing it all unasked put the part that helps
   the user decide after a dump few would read. More now rests on a review that can be fooled, so
   three things do not depend on it: the script's facts (outside addresses, hidden characters), a link
   to the files at that commit, and the refusal of what cannot be shown whole: non-text files,
   symlinks, submodules, over 100 kB. Hidden characters are written out.
7. **The review is advice.** It runs without tools, since a package can try to steer its reviewer,
   and gives findings, never a verdict. If it cannot run, `add` says "Not reviewed", points to the full text and still asks.
   Trail of Bits: "No amount of scanning or LLM analysis can reliably detect malicious content in
   agent skills."
   (<https://blog.trailofbits.com/2026/06/03/the-sorry-state-of-skill-distribution/>). Choosing a
   package is the user's responsibility.
8. **State is folders and links, all in `~/.cdd/extensions/`.** Packages are in `packages/`; a link
   to one in `global/` or `projects/<project>/` switches it on. The user can see, edit and back up
   everything with ordinary tools, hand-written files sit beside the links, and `remove` reaches
   every project's switches, so another owner's package of the same name never starts out on.
9. **Order:** alphabetical, or an `order` file: the user's, per project or global, for personal
   packages; a committed one for the project's, so that it is the same for the whole team.
10. **The script decides, the command follows.** `cdd-extensions files` lists every file in order and
    reports broken links and headings that match no step, so seven prompts do not each carry that
    logic. Without the script, a command follows only the project's own file.
11. **Nothing is skipped silently.** Each thing that does not run gets one line; a silent skip would
    look like an extension that ran and had nothing to say.
12. **The shipped settings** pre-approve listing and reading extensions, never installing or enabling.
13. **A package declares the allow rules it needs** in a `permissions` file, so that it does not stall on
    prompts. In the user's settings a rule applies to every project and outlives the package's use, so
    `enable` asks for it apart from installing, and `update` asks about new ones. The script records
    exactly the rules it added; `remove` and `update` take back those no installed package declares any
    more, and never one the user already had. `disable` keeps them, since the package may be on
    elsewhere. `import` only prints them: the project's settings change in a PR. A malformed rule or one
    with a hidden character is refused, so the rule shown is the rule added.

Sources accessed 2026-12-30.

## Rejected alternatives

- **Claude Code plugins or skills.** No documented way to attach to a named step of a command, and
  committing a plugin entry "doesn't download it to their machines"
  (<https://code.claude.com/docs/en/plugins/install.md>).
- **Fetching the one commit** (`git fetch <url> <sha>`): simpler, but accepts fork-only commits.
- **Branches, tags or short names** as the reference: they can move after the user approved.
- **One order for both kinds:** a personal setting would reorder the team's steps.
- **Switches and order in git config:** hidden from the user, no place for hand-written files, and
  `remove` could not reach the switches in other clones.
- **Imported packages running without the helper:** each command would have to find, order and check
  them itself.
- **Order chosen by the package** (numeric prefixes): it puts the author, not the user, in charge.
- **A community list of packages:** dropped by the user's decision.
- **Only printing the missing rules:** less code and nothing to undo, but the manual step stays. The same
  for printing them when a package is enabled in one project only.
- **Taking rules back on `disable`:** switching a package off and on would ask each time.

## Consequences

- **Known limits of the allow rules:** one that `cdd-extensions` added and the user later also adds by hand
  cannot be told apart, and is taken back. One added under another `CLAUDE_CONFIG_DIR` is not taken back:
  `remove` and `update` say that it is not in the current settings file, and forget it. jq older than 1.7
  may round very large numbers elsewhere in the settings file.
- **Known limit of the address check:** a bare host name such as `example.com` is not reported, because
  `.md` and `.sh` are top-level domains too. The summary says so.
- **Known limit:** "personal extensions act only outside the project" is an instruction to Claude, not
  enforcement. A package runs with the session's permissions.
- Project extensions are committed and reviewed; a personal package is reviewed only by the person
  who installs it.
- Two clones whose folders have the same name share `projects/<project>/`, as they do handoffs.
- The commands rely on a new helper feature, `ext-packages` (ADR 0044). Without it, only
  the project's own extension file runs; the command says so, and `cdd-worktree` that it is behind.
