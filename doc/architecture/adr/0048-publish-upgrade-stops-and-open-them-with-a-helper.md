# 0048: Publish the upgrade stops in a file and open them with a helper

**Status:** Accepted

## Context

- The upgrade stops ([0035](0035-mark-transitional-changes-retire-through-stops.md)) were a table
  in `/cdd-retrofit`, so cdd-dash had to parse prose to count the ones a project is behind (#203).
- The route through a stop was manual: add a detached worktree, start `claude` in it, remember to
  remove it (#202). cdd-dash must not run `git worktree add` itself, so it could not offer the
  route at all.

## Decision

- **One file, the only copy.** `tools/upgrade-stops.txt` holds one full SHA per line, oldest first,
  with `#` comments saying what each stop retires. `/cdd-retrofit`, the helper and cdd-dash read it.
  Amends 0035, decision 2.
- **A helper opens the stop.** `cdd-retrofit-at-stop <target>`, run from the CDD main checkout,
  starts `/cdd-retrofit <target>` in a detached checkout at the oldest stop the target is not past.
- **Reuse only what is safe.** A detached checkout exactly at the stop is reused; one with
  uncommitted changes stops the command, since they would leak into the template it renders.
- **It prints the removal command and never runs it.** Several projects can need the same stop, and
  the helper cannot know when the last one is through.
- **No launch flags.** cdd-dash wraps `claude` in a shell function, so nothing needs them.
- **Feature name `retrofit-at-stop`**, for cdd-dash only, so it stays out of the template's needs
  file ([0046](0046-run-worktree-done-unattended.md)).
- **The command's lead line is reworded.** cdd-dash's parser looks for the old one and takes the
  next table in the file. With the line kept and its table gone it would report 0 stops; with the
  line gone it reports unknown.

## Alternatives rejected

- **A helper verb that prints the stops.** A second interface over a file that is already plain.
- **A copy kept in `/cdd-retrofit`.** Two lists to keep in step.
- **Removing the checkout automatically.** See above.
- **Resetting a dirty checkout.** It could lose someone's work.

## Consequences

- cdd-dash shows `?` for its stops count until its parser reads the file.
- The target's baseline is read as it is on disk, so a project whose stop PR is merged but not
  pulled is sent through the stop again.
- The file's path and format are an interface: a change to them needs a `Rollout:` line.
