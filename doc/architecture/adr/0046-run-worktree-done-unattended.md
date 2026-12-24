# 0046: Run `cdd-worktree-done` unattended

**Status:** Accepted

## Context

- An agent or cdd-dash cannot answer `cdd-worktree-done`'s prompts, and could tell what it did
  only by parsing its text (#210).
- Git reports a file it cannot delete only from `git worktree remove`. By then the task's issues
  are closed, git has dropped the worktree's admin entry and some files are gone, so a re-run
  from the worktree cannot work (git 2.43.0).

## Decision

- **Two flags.** `--non-interactive` never prompts and never runs `sudo`: a case that would ask
  stops with its own reason. `--json` implies it and prints exactly one JSON object on stdout,
  everything else on stderr. The interactive path keeps its behaviour, and both share one body.
- **`refused` or `failed`.** `refused` means stopped before the first issue close or deletion, so
  nothing was lost and a re-run is safe. Anything that breaks later is `failed`, and the report
  lists what was already closed or removed.
- **A permission check up front.** Unattended only, before the pull: a non-empty directory the
  user cannot write to is refused. What it misses (another user's files in a sticky directory,
  immutable files, mount points) ends as `failed`.
- **A branch or task file that cannot be deleted is `failed`.** Interactively it still ends with
  "Done" and exit 0.
- **One exit code.** 1 for every refusal and failure, plus 2 for bad usage and 4 for a missing
  tool, as elsewhere in the helper; the reason carries the rest.
- **Unknown arguments are refused**, with or without the flags. They were ignored, so a mistyped
  flag would have started an interactive teardown.
- **No prompt from below either.** Git's terminal and askpass prompts, ssh's, and the pager are
  switched off for the run; credential helpers and ssh keys still work.
- **A feature name for an outside consumer.** `cdd-worktree-features` lists `done-json` for
  cdd-dash. No template command needs it, so it stays out of the template's needs file. Amends
  [0044](0044-name-the-helper-features-a-project-needs.md), decision 5.

## Alternatives rejected

- **Prompts on stderr under `--json`.** A caller reading JSON has nobody to answer them.
- **An exit code per outcome or reason.** A second encoding of what the JSON says.
- **`--dry-run`.** An unattended run already refuses before it deletes.
- **Turning git's own permission error into a refusal.** Too late, as above.
- **Running from the PATH shim.** The command changes the caller's directory, which a shim cannot;
  it keeps refusing, in text, so the caller sources the helper.

## Consequences

- The JSON is an interface: cdd-dash reads it, so a change to its fields needs a `Rollout:` line.
- A refusal after the pull leaves the calling shell in the main worktree, as an abort at the
  prompt does.
- A login that only an askpass program supplies does not work unattended: the pull fails and the
  run is refused.
