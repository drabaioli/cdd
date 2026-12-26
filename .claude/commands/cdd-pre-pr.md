Run a pre-PR checklist for the current branch. Compare against the base branch to identify all changes. This is a verification session: it runs CI gates, code-reviews the diff, and reconciles documentation against the changes.

This session is fresh and separate from the implementation session. Any "propose to the user" step in this command is a proposal to the user running this session. Whatever you put to them, at any step, carries one recommendation and what happens if it is left (ADR 0025).

**Project extension.** First, check for `.cdd/extensions/cdd-pre-pr.md`. If it exists, read it and follow it alongside this command: it adds steps under `##` headings that name, by title rather than number, the step of this command each one attaches to. It cannot remove, skip, reorder or weaken anything here — least of all a point where this command waits for the human. Where it would, follow this command and say so in one line; never resolve the conflict silently. If it names a step this command does not have, say so in one line and ask where it goes. With no file, carry on.

## 0. Resolve the base branch

```bash
BASE_BRANCH=$(cdd-state get base_branch 2>/dev/null)
# The code-host adapter: project, then machine; the first file present wins.
for c in .cdd/code-host ~/.cdd/adapters/code-host; do [ -e "$c" ] && { CODE_HOST="$c"; break; }; done
```

**The code-host adapter is resolved once, here, and checked once, at its first use** — below when no base is recorded, else in §11. The check: the file is executable, and `"$CODE_HOST" describe` exits 0, parses as JSON, and reports `capability` `code-host` and `contract` `1`. If it passes and is the machine rung (`~/.cdd/adapters/code-host`), say so in one line with its `backend`, once. If it fails, the adapter is installed but broken: say so in **one line** naming its path. Here that **stops the session**; in §11 it only stops that step. Never fall back to git or route around it.

If `$BASE_BRANCH` is empty and `$CODE_HOST` is set, check the adapter now, then take its answer:

```bash
[ -z "$BASE_BRANCH" ] && BASE_BRANCH=$("$CODE_HOST" default-branch | jq -r '.branch // empty')   # exit 3 (unsupported) or a failure leaves it empty
```

Whatever is still empty falls back to git, as a bare branch name:

```bash
BASE_BRANCH=${BASE_BRANCH:-$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')}
BASE_BRANCH=${BASE_BRANCH:-main}
```

`$BASE_BRANCH` is the branch the task was cut from and merges back into. Use it wherever `main`/`origin/main` appears in git commands below.

## 1. Identify changes

```bash
git diff "$BASE_BRANCH"...HEAD --name-only
git status --porcelain
```

Capture the list of changed files. Use it as the scope for steps 3 and 4.

Also record the `git status --porcelain` output as the **entry snapshot**. The tree should be clean here. If it is already dirty, those are changes this session did not create — note them now; step 10 must not sweep them into the auto-commit unless the human says so in step 9.

## 2. Build & QA

Run the **check runner `CLAUDE.md` declares** under Build & test — the single command that runs every gate, the same gate list CI runs. **Capture only the last 40 lines + exit code, do not read the full output.**

```bash
<the check runner CLAUDE.md declares>   2>&1 | tail -40; echo "EXIT:${PIPESTATUS[0]}"
```

The result goes in step 9's checklist, with the captured tail on failure. **A missing tool is a failure, never a skip** — say which tool to install; an older runner's *skipped* counts as failed too.

If `CLAUDE.md` declares no runner — a placeholder still in angle brackets declares nothing — run each gate command it lists under Build & test in turn, with the same capture, and note the missing runner for step 6. If it lists none, say so and mark the checklist's check-runner line ✗.

## 3. Code review

Find the task's handoff and plan:

```bash
repo="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
branch="$(git rev-parse --abbrev-ref HEAD)"
echo "handoff: ~/.cdd/handoffs/$repo/$branch.md"
echo "plan:    ~/.cdd/handoffs/$repo/$branch.plan.md"
```

Read only the handoff's `## Requirements` and the plan's `## Open questions resolved`. If the handoff is absent, or carries no `## Requirements` (an older task), or there is no plan file, say so in one line and brief "none given" for what is missing; this is a check, not a gate.

Spawn the `cdd-reviewer` subagent with its brief: `$BASE_BRANCH`; the changed files from step 1 that fall inside the code review scope `CLAUDE.md` declares — all of them when it declares none (a placeholder still in angle brackets declares nothing, as in step 2); step 2's result for each gate, with any failure's tail; and those two sections verbatim. Nothing else from the plan or the handoff. Its definition holds the rules and the return format. If the spawn fails because no `cdd-reviewer` agent exists (a project not yet upgraded), print `The code reviewer (.claude/agents/cdd-reviewer.md) is not installed; run /cdd-retrofit in this project to install it. Reviewing in this session.` and review the same scope yourself: correctness, the coding standard, the "Writing changes" rules in `CLAUDE.md`, and each requirement read with its recorded amendments.

**Check each finding before acting on it**: read its lines and run any reproduction it proposes. Drop one that does not hold.

Fix a clear defect in the branch's own changes yourself — one with a single obvious fix — and rerun the gates it touches; it rides in step 10's shared commit. Flag only what needs a judgement call: a design change, or more than one reasonable fix. If the change establishes a convention that should become the project norm, update the coding standard accordingly.

**Defects outside the task** (ADR 0025). Fix one you come across when it has one clear, small fix that needs no human decision: in its own commit, with a test where one fits, named in the closing report. Report, don't fix, one that needs a decision (a design or behaviour choice, more than one reasonable fix, or a change well beyond the task's size), with one recommendation and what happens if it is left. This holds at any step of this session; step 10 makes the commit, except when the same file also needs an edit for the branch: then commit the fix before making that edit. If the edit is already in the file, they share a commit and the closing report says so.

Check the requirements criterion by criterion: name any the diff does not satisfy, and any it satisfies differently than stated — even if it looks right. A criterion the plan records as amended or dropped is judged as amended; it is not a miss and needs no line.

## 4. Documentation reconciliation

Check and **update** documentation based on the changes:

- **Architecture docs** (`doc/architecture/`): if module structure, data flow, key interfaces, threading model, or external boundaries changed, update the relevant doc. Edit directly.
- **Feature docs** (`doc/features/`): if user-visible behaviour changed or a new feature landed, update or add the relevant feature doc. Edit directly.
- **CLAUDE.md**: if build commands or top-level constraints changed, update it. Edit directly. Keep it an index: do not add detail a slash command already injects into the sessions that need it.
- **README.md**: if anything it states — quick start, layout, status, links — went stale relative to the change, update it. Edit directly.
- **Roadmap** (`doc/knowledge_base/roadmap.md`):
  1. Tick any newly completed checkboxes directly.
  2. Identify items that should be **added, modified, or removed** based on what was implemented. Present these suggestions explicitly to the user **before** making any edits. Apply only on approval.
  3. Keep every annotation at the bar set by "Annotation conventions" in the roadmap itself: a ticked item reads like a PR title or barely more; the default is no annotation, at most one short clause for what no other artifact carries (a deferred sub-item, a caveat, a scope change). Implementation detail, rejected alternatives and reasoning go in the PR description, an ADR, or the docs.

Read each relevant doc and compare against the actual code changes. Fix reconciliation discrepancies (the doc is out of date relative to what landed) directly. Ask before structural changes (adding doc files, restructuring a doc).

Rationale lives once: where the change touches a rule whose argument already has a home, shrink any other restatement of it to the rule plus a pointer there, rather than rewriting it at full length.

## 5. Test coverage reconciliation

For each behavioural change in the diff (a new function, a new branch, changed output, a fixed bug), check whether a test covers it (the "tested behaviour" row of `doc/knowledge_base/engineering-practices.md`).

- **If the project has a test command** ("tested behaviour" marked *enforced* or *upheld*): confirm a test exercises the new behaviour. Flag a behavioural change that landed with no test.
- **If a change is deliberately untested** (a throwaway script, generated code, a spike): allowed, but state the reason in the PR summary.
- **If the project has no test command yet** ("tested behaviour" still *expected*): do not invent a framework. Note that the change shipped untested for lack of a harness, and confirm that standing one up is tracked as a roadmap task. If this change is exactly the kind of behaviour that motivates a first test, say so and let the user decide whether to pull that task forward.

Do not mandate a framework, a coverage threshold, or that every change be tested; "not tested, and here is why" is a valid recorded outcome. Surface it — do not block on it.

## 6. CI improvement check (conditional)

If, and only if, the change introduces a category of work the existing CI does not cover, propose specific improvements to the user. Examples that should trigger a proposal:

- A new file type or language is committed that no existing job builds, lints, or formats.
- A new test category is introduced (e.g. the first integration test) and no CI job runs it.
- A new external tool is invoked in build/test scripts but is not pinned or version-checked.
- A convention established in the step 3 review could be enforced mechanically.

Do **not** propose generic CI improvements every run. The default is silence. If you propose, the user chooses: apply now in this PR, or defer as a new roadmap task. Apply only on approval.

## 7. Workflow improvement check (conditional)

If, and only if, this task surfaced something about *how the project works* that no artifact captures, route it. Concrete triggers:

- A step had to be done by hand that no artifact describes: a command not in `CLAUDE.md`'s build/test section, a file hand-edited that the docs imply is generated, a setup detail rediscovered from scratch.
- The step 3 review enforced a rule written down nowhere — inferred rather than taken from `CLAUDE.md` or the coding standard.
- The handoff was materially wrong or incomplete: the diff contains work it did not scope, or a constraint it missed cost rework.
- Step 4 had to update a doc that no pointer in `doc/index.md` or `CLAUDE.md` would have led you to.
- A slash command's own instructions were ambiguous or wrong for this task and had to be worked around.

Route each one by scope; never leave it as a remark that dies with the session:

- **Project-specific** → the user chooses where it lands, and you recommend: applied now as an edit (a `CLAUDE.md` constraint, a coding-standard rule, a doc pointer), riding along in step 10's commit, or proposed as a roadmap item for later. A line or two argues for the edit, anything larger for the roadmap — say which you'd pick and why, ask once, apply the answer. Never pick silently.
- **General enough that any CDD project would want it** → offer to file an issue on the CDD repo: `gh issue create --repo drabaioli/cdd`. **Human-gated** — show the title and body, ask once, and never file without explicit approval. If `gh` is missing or unauthenticated, or the user declines, fall back to the roadmap item above and say which fallback was taken.

Do **not** manufacture an improvement every run; "nothing surfaced" is the common, correct outcome. Raise it only if it would change how a future session behaves and is a pattern, not a one-off — a friction hit twice, or one that would cost the next session the same rework. At most one item per run; if two qualify, take the stronger. This step records; it never blocks the PR, and it is not a checkpoint.

## 8. Upstream drift check

Fetch the remote base first (step 1 diffed against the local one):

```bash
git fetch origin "$BASE_BRANCH"
git rev-list --count "HEAD..origin/$BASE_BRANCH"
git log --oneline "HEAD..origin/$BASE_BRANCH"
```

If the count is non-zero, mark the drift ✗ in step 9's checklist. Advisory only — it never blocks the checklist, and this session neither merges nor invokes `/cdd-merge-base` itself.

## 9. Summary

If this session edited any file since step 2 — the files step 10 will commit — rerun the check runner first, with step 2's capture; the checklist's check-runner line reports this run. A gate that passed in step 2 and fails now was broken by those edits: fix it when it has one clear fix and rerun, at most three rounds; otherwise mark it ✗ with the tail. With no edits since step 2, there is no rerun.

Print the checklist, every item, one per line, marked ✓ or ✗. Words go only on ✗, saying why; for upstream drift they are the commit count and `/cdd-merge-base`. The checklist is exempt from "Talking to the human"'s cap and from its "Silent when normal" (ADR 0050).

```
## Pre-PR Checklist
✓ Check runner passed
✓ Code review
✓ Handoff requirements met
✓ Architecture docs up to date
✓ Feature docs up to date
✓ CLAUDE.md up to date
✓ README up to date
✓ Roadmap up to date
✓ New behaviour tested, or untested with a recorded reason
✓ No open CI gaps
✓ No open workflow improvements
✓ No upstream drift
```

Below it, print one line per defect this session fixed, in the branch's changes or outside the task.

**Settle what is open** (ADR 0025), before step 10. Open is: every ✗ item except "Upstream drift", anything flagged in any step and not yet answered, and the entry snapshot's paths if the tree was dirty. List each with one recommendation and what happens if it is left, and ask about them together; an item the human says to leave is settled. After any fix, rerun the check runner as above and print only the checklist lines that changed. With nothing open, ask nothing. Do not go on until all are settled.

## 10. Commit reconciliation edits

Give each fix of a defect outside the task its own commit, unless step 3 already committed it or has it share one. Everything else goes in one shared commit: the fixes to the branch's own changes, the documentation reconciliation edits this session made in steps 3–8 (architecture/feature docs, CLAUDE.md, README, the coding standard, and the roadmap), and step 9's fixes. Local commits only — **no push**; pushing happens, if at all, in step 11.

Commit only the files this session edited, and a path that was dirty on entry only as the human decided in step 9. Add them by path — do not `git add -A` — and name them on the commit too, so that nothing already staged on entry rides along:

```bash
git add <files edited in steps 3–9>
git commit -m '<message>' -- <files edited in steps 3–9>
```

Follow the repo's commit conventions from CLAUDE.md (a placeholder still in angle brackets declares none; with none declared, follow the repo's recent history). With nothing for the shared commit, skip it.

Then advance the task **state record** (advisory): run `cdd-state set checks_passed`. It skips silently if the record is absent.

## 11. Open PR (optional)

Opening a PR needs the human's yes; pushing to one already open does not (ADR 0049).

**Find the open PR.** With no `$CODE_HOST`, print `No code-host adapter is installed; run /cdd-retrofit in this project to install one.` and stop this step. Check the adapter now if §0 did not. If `pr-for-branch` is in its `describe.verbs`, run it and keep the newest entry whose `state` is `open`:

```bash
"$CODE_HOST" pr-for-branch "$(git rev-parse --abbrev-ref HEAD)"   # JSON array, newest first
```

If the verb is undeclared, exits 3 or fails, read `cdd-state get pr`. A number → say in one line that it could not be checked whether that PR is still open, quoting any adapter error, and that nothing was pushed; stop this step. Empty → there is no open PR.

**Pushing**, wherever this step says to push: `git push -u origin "$(git rev-parse --abbrev-ref HEAD)"`. If it fails, say in one line that the branch was not pushed (and, with no open PR, that none was opened), quoting git's error, and stop this step; never retry another way (no `--force`).

**With no open PR**, ask. If `pr-create` is not in `describe.verbs`, print `This code host's adapter cannot open PRs.` and stop this step. Otherwise ask: **"Open a PR now? Yes pushes `<branch>` to origin."** Do not pre-show the title or body, and do not print manual PR instructions. **On no**: stop; nothing is pushed. The checklist already stands on its own.

**With an open PR**, push without asking:

1. Push. When that works, or there was nothing to push, say nothing.
2. If `pr-edit` is not in `describe.verbs`, say in one line that this code host's adapter cannot edit PRs, so the description was left as it is, and stop this step.

**Prepare it**, in both cases. Spawn the `cdd-pr-opener` subagent with its brief: `$BASE_BRANCH`; `$CODE_HOST`; the open PR's number, or none; the handoff and plan paths; step 3's verdict on the requirements, as settled in step 9; and what step 5 says the PR summary must carry. Its definition holds the checks, the per-issue judgement and the body rules. If the spawn fails because no `cdd-pr-opener` agent exists (a project not yet upgraded), print `The PR opener (.claude/agents/cdd-pr-opener.md) is not installed; run /cdd-retrofit in this project to install it.` and stop this step; never prepare the PR yourself. `STOP: <line>` → print the line and stop this step.

**Record its partial references** without asking, where the cases below say to: `cdd-state partial-refs <ref>...`, with no refs when none is partial. If that call fails, say in one line that `cdd-worktree-done` will still close the partial issues after the merge.

**Update the open PR**, asking nothing:

1. Unless `BODY:` is `unchanged`, run `"$CODE_HOST" pr-edit NN --body '<body>'` with the open PR's number, the text single-quoted so the shell expands nothing in it (`'` inside it as `'\''`). If it fails, say in one line that the description was not corrected, quoting the adapter's error, and stop this step.
2. Record the partial references and print the `CONFIRM:` lines. Leave the stage as it is.

**Or open the PR:**

1. Record the partial references and print the `CONFIRM:` lines.
2. Ask **"Go ahead?"** only when a recorded issue would stay open after the merge — a `REFS:` entry partial or with `token: none`, or a `CONFIRM:` line saying there is no state record or no usable tracker (ADR 0040); on no, stop, nothing is pushed. If the human reverses a complete/partial call there, re-run `cdd-state partial-refs` with the amended set and swap that reference's body line under the opener's rules: its returned `token` for one now complete, a `Part of` line for one now partial. Otherwise carry on without asking: the first yes covers it.
3. If `BASE:` says the base is not on the remote, **stop and ask**: push the base branch first, retarget the PR at the default branch, or abort.
4. Push.
5. Run `"$CODE_HOST" pr-create --title '<title>' --body '<body>'`, single-quoted as for `pr-edit` above, adding `--base "$BASE_BRANCH"` unless `BASE:` is `default`, and print the returned `.url`; the new PR's number is its `.ref`. On any failure, say in one line that the PR was not opened, quoting the adapter's error line (a missing authentication shows here), and never retry another way.
6. Advance the task **state record**: `cdd-state set pr_open --pr NN` with the new PR's number.

**Close lines.** The body carries one close line per reference the task was sourced from, except one this PR does only part of. The opener reads the references (`cdd-state get issue_refs`) and phrases each line through the tracker's `issue-close-token`; its definition holds the rules.
