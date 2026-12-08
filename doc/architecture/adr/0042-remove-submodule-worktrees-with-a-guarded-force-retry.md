# 0042: Remove submodule worktrees with a guarded `--force` retry

**Status:** Accepted

## Context

- `git worktree remove` refuses any worktree with a populated submodule, clean or not, so
  `cdd-worktree-done` could not remove one (#197). Only `--force` removes it, in every git version.
- Removing a worktree deletes its git dir, and with it the submodule clones under `modules/`: a
  submodule commit pushed nowhere is lost.
- A single `--force` skips the submodule refusal and git's cleanliness check, but git checks the
  lock first and one `--force` never overrides it.

## Decision

- The pre-removal cleanliness check uses git's own flags (`--porcelain --ignore-submodules=none`),
  so it equals the check `--force` skips.
- Before anything moves, a guard stops on any submodule (nested too) holding a commit, on a ref or
  only in a reflog, that no remote-tracking branch has. Offline: against the last fetch.
- The plain removal runs first; only on git's submodule refusal is it retried once with `--force`.

## Alternatives rejected

- **`git submodule deinit` + deleting `modules/`, then a plain remove.** It changes the worktree
  before git's lock check, so a locked worktree would be left half torn down.
- **Always `--force`.** It drops git's own cleanliness check for every worktree, not just
  submodule ones.
- **Checking refs only.** A commit made on a submodule's detached HEAD and left by a checkout
  survives only in the reflog.

## Consequences

- False positives: an amended or rebased-away submodule commit, or one fetched by SHA only, stops
  the command; push it, or remove the worktree by hand.
- The leftover clone of a submodule the human deinit'ed is not checked.
- A change made between the check and the removal (during the pull or the branch prompt) is lost.
