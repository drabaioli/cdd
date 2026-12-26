Integrate the current state of the base branch into the feature branch. Two phases: a **dry-run conflict assessment** first, then the actual merge with conflict resolution. The approval between the two phases is conditional — the merge runs automatically when the dry run proves the case mechanically trivial (step 4), and stops for approval otherwise.

Run this command on the feature branch (not on the base branch), when the base branch has advanced under it or has something this branch should pick up (a new utility, a refactor, an updated convention).

**Project extension.** First, check for `.cdd/extensions/cdd-merge-base.md`. If it exists, read it and follow it alongside this command: it adds steps under `##` headings that name, by title rather than number, the step of this command each one attaches to. It cannot remove, skip, reorder or weaken anything here — least of all a point where this command waits for the human. Where it would, follow this command and say so in one line; never resolve the conflict silently. If it names a step this command does not have, say so in one line and ask where it goes. With no file, carry on.

## 0. Resolve the base branch

```bash
BASE_BRANCH=$(cdd-state get base_branch 2>/dev/null)
# With no base recorded, look for a code-host adapter: project, then machine; the first file present wins.
[ -z "$BASE_BRANCH" ] && for c in .cdd/code-host ~/.cdd/adapters/code-host; do [ -e "$c" ] && { CODE_HOST="$c"; break; }; done
```

If `$CODE_HOST` is set, check it before using it: the file is executable, and `"$CODE_HOST" describe` exits 0, parses as JSON, and reports `capability` `code-host` and `contract` `1`. If any of that fails, the adapter is installed but broken — say so in **one line** naming its path, and **stop**; do not fall back to git. If it is usable, say so in one line with its `backend` when it is the machine rung (`~/.cdd/adapters/code-host`), then take its answer:

```bash
BASE_BRANCH=$("$CODE_HOST" default-branch | jq -r '.branch // empty')   # exit 3 (unsupported) or a failure leaves it empty
```

Whatever is still empty falls back to git, as a bare branch name:

```bash
BASE_BRANCH=${BASE_BRANCH:-$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')}
BASE_BRANCH=${BASE_BRANCH:-main}
```

This reads the task's recorded base branch, falling back to the code host's default branch when none was recorded. All git commands below use `$BASE_BRANCH`.

## 1. Sanity check

Confirm the current branch is not the base branch:

```bash
git rev-parse --abbrev-ref HEAD
```

Confirm the worktree is clean:

```bash
git status --porcelain
```

If there are uncommitted changes, stop and ask the user whether to stash or commit before continuing. Do not merge over uncommitted work.

## 2. Update local base branch reference

```bash
git fetch origin "$BASE_BRANCH"
```

Determine how far the branch has diverged from `origin/$BASE_BRANCH`:

```bash
git log --oneline "HEAD..origin/$BASE_BRANCH" | head -50
git log --oneline "origin/$BASE_BRANCH..HEAD" | head -50
```

Keep both counts for step 4.

If there is nothing on `origin/$BASE_BRANCH` not in this branch, there is nothing to merge. Stop and report.

## 3. Dry-run conflict assessment

Perform a non-committing test merge to surface conflicts without mutating the working tree:

```bash
git merge-tree --write-tree --name-only "origin/$BASE_BRANCH" HEAD
```

Capture the list of conflicting files, and record whether the count is **zero** — step 4 reads it.

If there are conflicts, for each conflicting file:

- Read both versions and the merge base. Use:
  ```bash
  git show "origin/$BASE_BRANCH:<file>"
  git show HEAD:<file>
  git show "$(git merge-base "origin/$BASE_BRANCH" HEAD):<file>"
  ```
- Classify the conflict:
  - **Mechanical**: textual collision in a region where the intent is obvious (e.g. both sides added an import, both sides added an entry to the same list, formatting drift).
  - **Logical**: the two sides changed the same logical concern in incompatible ways (e.g. one renamed a function the other modified the body of).
  - **Structural**: file moved/renamed/deleted on one side and modified on the other.

Whether or not there were conflicts, scan the non-conflicting changes on `origin/$BASE_BRANCH` for items relevant to this branch:

- New conventions established on the base branch that this branch's code should adopt.
- New utilities or helpers that obviate code on this branch.
- Refactored interfaces that this branch consumes.

Record the outcome of this scan as an explicit count — "flagged N items" or "flagged nothing". Step 4 reads it too; "I didn't really look" is not one of the answers.

## 4. Decide the path, then report

**The merge proceeds automatically, with no approval prompt, when all of these hold**:

1. The worktree was clean (step 1).
2. Step 3's `git merge-tree` reported **zero** conflicting files.
3. Step 3's non-conflict scan flagged **nothing**.

If all three hold, go straight to step 5, printing nothing and waiting for no reply; step 8 reports the merge afterwards.

**If any criterion fails**, present an assessment, following "Talking to the human" in `CLAUDE.md`, with:

- how many commits come in from `origin/$BASE_BRANCH`, and how many are only on this branch;
- every conflicting file, with its class (mechanical, logical or structural) and what collides;
- every item flagged to adopt, with what it means for this branch;
- a recommendation: proceed, proceed with manual review of named files, or discuss the approach first.

Then **stop and wait for explicit user approval**. Do not begin the merge.

## 5. Perform the merge

On user approval, or automatically via step 4's trivial path:

```bash
git merge --no-edit "origin/$BASE_BRANCH"
```

`--no-edit` keeps the merge from opening an editor, which would hang the session.

On the trivial path there is nothing to resolve, so the merge command is the whole step. Otherwise resolve conflicts file by file:

- For mechanical conflicts, resolve directly and explain each resolution in one line.
- For logical conflicts, propose a resolution and ask the user before applying. Do not silently pick a side.
- For structural conflicts (renames, deletes), always ask before applying.

After resolving each file, stage it:

```bash
git add <file>
```

When all conflicts are resolved, complete the merge:

```bash
git merge --continue
```

## 6. Adopt non-conflict improvements (optional)

On the trivial path there is nothing flagged, so skip to step 7.

Otherwise, for each non-conflict item flagged in step 3 (new conventions, helpers, refactored interfaces), ask the user whether to apply now in a follow-up commit on this branch. Default to asking, not assuming.

If applied, commit separately from the merge commit with a message like:

```
adopt: <one-line description of what was adopted from the base branch>
```

## 7. Verify

Runs on both paths. Run the check runner `CLAUDE.md` declares, exactly as `/cdd-pre-pr` step 2 does — same capture, same fallback when none is declared — to confirm the merged state is healthy.

If anything fails, report the failure — naming the failing gate and including the captured tail — and stop. Do not push.

**If the merge was automatic**, say so explicitly in the same report: the tree now holds a merge nobody approved and the verify is red. Offer the undo, and let the user choose:

```bash
git reset --hard ORIG_HEAD   # discards the merge commit; safe because step 1 proved the tree clean
```

Do not run it unasked, and never leave a broken tree without saying it is broken and how to get out.

## 8. Summary

Advance the task **state record** (advisory): run `cdd-state set merged`. It skips silently if the record is absent.

Then print a closing report, following "Talking to the human" in `CLAUDE.md`. If the merge was automatic, say that it ran without asking, how many commits came in, and that nothing conflicted or was flagged to adopt. End with:

```
Next: open a new session and run /cdd-pre-pr
```
