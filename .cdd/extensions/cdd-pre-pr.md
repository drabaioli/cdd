What `/cdd-pre-pr` adds in this repo: how to read a failure of the two gates that need judgement, which parts of `CLAUDE.md` the template's must match, a one-sided change to the process doc or the template, where a general workflow improvement goes when the project is CDD itself, and the `Rollout:` line a boundary-crossing PR carries.

## Build & QA

CI also runs the runner on macOS, so a gate leaning on one host's sed/grep/awk can pass here and fail there.

A failure of the `drift` or `seams` gate is a **judgement call, not a bug to fix blindly** — read it with the notes below rather than rerunning it.

**`drift` — `scripts/command-drift-check.sh`.** Diffs this repo's `.claude/commands/`, `.claude/agents/` and `.claude/hooks/` against the `template/.claude/` copies, rendered with this repo's identifiers so substitution drift cancels out. Intentionally one-sided files are listed in `scripts/command-drift-whitelist.txt`; there is no finer-grained exception, since this repo's additions to a shared command live here in `.cdd/extensions/`, like any project's. It also asserts that the handoff and plan-file schema blocks are identical between the process doc (Sections 2.6 and 2.15) and `cdd-next-step.md` / `cdd-plan.md`, and that no template file hardcodes this repo's handoff directory (`handoffs/cdd`).

On divergence, present each diff to the user; for each, the user decides: reconcile the repo copy, reconcile the template copy, or record a justified exception (a whitelist entry, or an extension here).

**`seams` — `scripts/prompt-seam-check.sh`.** Verifies 13 seams between the repo's prompts with grep only; `./scripts/prompt-seam-check.sh list` names them and each failure line names its seam. Known non-commands are whitelisted in `scripts/prompt-seam-whitelist.txt`. This prose lives outside the checked commands, so the tokens it quotes cannot satisfy a seam's needles.

On a broken seam, present each one to the user; for each, the user decides: fix the reference/heading/path, or record a justified exception (a whitelist entry).

For both: apply fixes only on user approval, and do not auto-edit either tree from this step.

## Documentation reconciliation

Every part of `CLAUDE.md` that is not specific to CDD — "Talking to the human", "Writing changes", the Workflow bullets other than the CDD-specific ones — is the same in `template/CLAUDE.md`. Where the diff changes such a part in one file, make the same change in the other (ADR 0026).

When the diff changes the process doc but not `template/`, or the reverse, make the matching change or justify it in one line in the summary (`CLAUDE.md`'s two-layer constraint). This prints `doc`, `template`, or both:

```bash
git diff --name-only "$BASE_BRANCH"...HEAD | grep -E '^(doc/knowledge_base/claude-driven-development\.md|template/)' | cut -d/ -f1 | sort -u
```

Each `TRANSITIONAL(#<issue>)` marker the branch adds must name an open issue (process doc §2.20); a closed or missing one is a finding:

```bash
git diff "$BASE_BRANCH"...HEAD | grep '^+' | grep -o 'TRANSITIONAL(#[0-9]*)' | sort -u | sed 's/[^0-9]//g' \
  | while read -r n; do echo "#$n $(gh issue view "$n" --json state -q .state 2>&1)"; done
```

## Workflow improvement check (conditional)

This repo *is* CDD, so the "general enough that any CDD project would want it" route has no upstream to reach: a general improvement discovered here is a normal roadmap item (or an issue on this repo) plus the matching process-doc and template change.

## Open PR (optional)

If the branch adds a name to `template/.claude/cdd-helper-needs`, or changes what an outside consumer (cdd-dash) reads from CDD's files, add to the PR opener's brief that the body must carry a `Rollout:` line giving the upgrade order, e.g. `Rollout: cdd-dash first, then the helpers (merge), then projects at their next /cdd-retrofit` (ADR 0044). This prints the needs-file change, if any:

```bash
git diff "$BASE_BRANCH"...HEAD -- template/.claude/cdd-helper-needs
```
