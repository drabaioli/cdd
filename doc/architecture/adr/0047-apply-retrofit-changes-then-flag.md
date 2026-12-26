# 0047: Apply retrofit changes, then flag the judgement calls

**Status:** Accepted; amended by [0050](0050-one-rule-for-what-commands-print.md) (routine writes are printed as counts, listed in the commit body and handoff)

## Context

An upgrade 27 CDD commits behind, with no backend swap and no deleted file, asked six questions
(issue #196). Every answer was the recommended one. The run already writes only to a dedicated
branch that reaches the project through a PR, so an approval that always repeats the
recommendation reviews nothing the PR does not.

## Decision

1. **Three outcomes instead of two.** `/cdd-retrofit`, in both modes, sorts every proposed write
   first, then:
   - **routine** changes are written and listed, with no approval;
   - an item with a clear recommendation is written too, and recorded as a **judgement call**: one
     line saying what was done and why;
   - the rest is **asked**: merge conflicts in CDD's files and sections (a project-owned file is
     adapted to the project's wording, not merged), files or CDD sections of `CLAUDE.md` the project
     deleted or renamed, both paths of a template rename present, backend swaps, capability
     bindings, recoverable shims that are hand-edited, missing from the old render or bound against
     detection, install-mode collisions with the project's own files, and anything with no clear
     recommendation.
2. **The project's own steps are guarded.** A change that would drop or weaken a step or checkpoint
   the project added or customised is asked, wherever it would otherwise be sorted. CDD removing a
   step from a shipped command the project never touched is a routine upgrade.
3. **Judgement calls reach the PR description.** They go in the summary, the commit body and the
   handoff's requirements, and a handoff note tells the PR opener to copy them verbatim.
4. **No branch, no run.** A target that is not a git repo, or has no commit, stops the run before
   anything is written. The in-place and same-checkout fallbacks go. The no-commit case has its own
   check, because `git worktree add -b` succeeds there with an orphan branch (git 2.43.0).

**Superseded.** In [0016](0016-batch-clean-retrofit-changes.md): the up-front batch approval, and
the per-file question for an item with a clear recommendation; this adopts the "Report-only, no
approval" it rejected. In [0027](0027-ask-retrofit-only-what-decides.md): asking about every change
outside `CLAUDE.md`'s CDD sections, and pulling entries out of a batch. In
[0029](0029-ship-the-practices-checker.md): only proposing a `list` mode in install mode. Also,
re-marking practices rows ([0028](0028-enforced-means-a-runner-gate.md)) and keeping an
unrecoverable shim ([0036](0036-upgrade-binding-shims-keep-their-backend.md)) are now applied and
flagged, not asked.

**Standing.** 0016's classification, JSON settings merge, asked conflicts, behind-the-template list
and marker requirement; 0027's section split, repoints and one-question rules.

**Why this weakens none of the six §4 checkpoints.** Retrofit is not one of them, and every write
still reaches the project only through `/cdd-pre-pr` and a PR, checkpoint 6. 0016 rested on the
batch approval plus the PR; this rests on the PR alone, which is why no branch means no run.

## Rejected alternatives

- **Applying conflicts too.** "This conflict is easy" is the agent's own judgement (0016, 0004).
- **Keeping the in-place fallback.** Its writes would have neither an approval nor a PR.
- **A template change to the PR opener.** It already drafts the description from the handoff.

## Consequences

- More of the review moves to the PR: a wrong judgement call is caught there or not at all.
- The PR opener is a model following a note, so the verbatim copy is not guaranteed; the summary
  tells the user to check it.
- A project outside git must be initialised and committed before a retrofit.
