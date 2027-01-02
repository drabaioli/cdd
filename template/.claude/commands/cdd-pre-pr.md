Run a pre-PR checklist for the current branch, against the base branch: run the CI gates, code-review the diff, and reconcile the documentation with the changes.

This session is fresh and separate from the implementation session. "The user" and "the human" are whoever runs this one. Whatever you put to them, at any step, carries one recommendation and what happens if it is left (ADR 0025).

**Extensions.** First run `cdd-extensions files cdd-pre-pr`. It prints, in order, a `project <path>` or `personal <path>` line per extension file to follow, and a line starting `note` per problem: say each note in one line. If it is missing or fails, say so in one line and follow only `.cdd/extensions/cdd-pre-pr.md`, if there is one, as `project`. Read the files and follow them in that order alongside this command: each `##` heading names, by title, the step of this command it adds to. Where a note says a heading names no step, ask where it goes; skip it in a `personal` file. None can remove, skip, reorder or weaken anything here, least of all a point where this command waits for the human, nor override a file before it. Where one would, follow what comes first and say so in one line. A `personal` file acts only outside the project (the user's screen, phone or own tools), never on the repo, handoff, plan, state record, commits or PR; say in one line what it asks for that cannot be done here. With none, carry on.

## 0. Resolve the base branch

```bash
BASE_BRANCH=$(cdd-state get base_branch 2>/dev/null)
# The code-host adapter: project, then machine; the first file present wins.
for c in .cdd/code-host ~/.cdd/adapters/code-host; do [ -e "$c" ] && { CODE_HOST="$c"; break; }; done
```

**The code-host adapter is resolved once, here, and checked once, at its first use**: below when no base is recorded, else in §11. The check: the file is executable, and `"$CODE_HOST" describe` exits 0, parses as JSON, and reports `capability` `code-host` and `contract` `1`. If it passes and is the machine rung (`~/.cdd/adapters/code-host`), say so in one line with its `backend`, once. If it fails, say in **one line** that the adapter at its path is installed but broken. Here that **stops the session**; in §11 it only stops that step. Never fall back to git or route around it.

If `$BASE_BRANCH` is empty and `$CODE_HOST` is set, check the adapter now, then take its answer:

```bash
[ -z "$BASE_BRANCH" ] && BASE_BRANCH=$("$CODE_HOST" default-branch | jq -r '.branch // empty')   # exit 3 (unsupported) or a failure leaves it empty
```

If it is still empty, fall back to git, as a bare branch name:

```bash
BASE_BRANCH=${BASE_BRANCH:-$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')}
BASE_BRANCH=${BASE_BRANCH:-main}
```

`$BASE_BRANCH` is the branch the task was cut from and merges back into. Use it wherever git commands below would name `main`/`origin/main`.

## 1. Identify changes

```bash
git diff "$BASE_BRANCH"...HEAD --name-only
git status --porcelain
```

The changed files are the scope for steps 3 and 4.

Record the `git status --porcelain` output as the **entry snapshot**. It should be empty. Anything in it is a change this session did not create: note it now; step 10 must not commit it unless the human says so in step 9.

## 2. Build & QA

Run the **check runner `CLAUDE.md` declares** under Build & test: the single command that runs every gate CI runs. **Capture only the last 40 lines + exit code, do not read the full output.**

```bash
<the check runner CLAUDE.md declares>   2>&1 | tail -40; echo "EXIT:${PIPESTATUS[0]}"
```

The result goes in step 9's checklist, with the captured tail on failure. **A missing tool is a failure, never a skip**: say which tool to install. An older runner's *skipped* counts as failed too.

If `CLAUDE.md` declares no runner (a placeholder still in angle brackets declares nothing), run each gate command it lists under Build & test in turn, with the same capture, and note the missing runner for step 6. If it lists none, say so and mark the checklist's check-runner line ✗.

## 3. Code review

Find the task's handoff and plan:

```bash
repo="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
branch="$(git rev-parse --abbrev-ref HEAD)"
echo "handoff: ~/.cdd/handoffs/$repo/$branch.md"
echo "plan:    ~/.cdd/handoffs/$repo/$branch.plan.md"
```

Read only the handoff's `## Requirements` and the plan's `## Open questions resolved`. If the handoff, its `## Requirements` or the plan file is missing, say so in one line and brief "none given" for it; this is a check, not a gate.

Spawn the `cdd-reviewer` subagent with its brief: `$BASE_BRANCH`; the changed files from step 1 inside the code review scope `CLAUDE.md` declares, or all of them when it declares none (an angle-bracket placeholder declares nothing); step 2's result for each gate, with any failure's tail; and those two sections verbatim. Nothing else from the plan or the handoff. Its definition holds the rules and the return format. If the spawn fails because no `cdd-reviewer` agent exists, print `The code reviewer (.claude/agents/cdd-reviewer.md) is not installed; run /cdd-retrofit in this project to install it. Reviewing in this session.` and review the same scope yourself: correctness, the coding standard, the "Writing changes" rules in `CLAUDE.md`, and each requirement read with its recorded amendments.

**Check each finding before acting on it**: read its lines and run any reproduction it proposes. Drop one that does not hold.

**Check each `NOT CHECKED:` item yourself**, to the same scope: the file's diff, or the requirement, which then gets its verdict from you. If you cannot check one, "Code review" is ✗ in step 9's checklist, saying which and why; for a requirement, "Handoff requirements met" is ✗ too.

Fix a clear defect in the branch's own changes yourself (one with a single obvious fix) and rerun the gates it touches; it goes in step 10's shared commit. Flag only what needs a judgement call: a design change, or more than one reasonable fix. If the change establishes a convention that should become the project norm, update the coding standard.

**Defects outside the task** (ADR 0025). Fix one you come across when it has one clear, small fix that needs no human decision: in its own commit, with a test where one fits, named in the closing report. Report, don't fix, one that needs a decision (a design or behaviour choice, more than one reasonable fix, or a change well beyond the task's size), with one recommendation and what happens if it is left. This holds at any step. Step 10 makes the commit, unless the same file also needs an edit for the branch: then commit the fix before making that edit. If the edit is already in the file, they share a commit and the closing report says so.

Check the requirements criterion by criterion: name any the diff does not satisfy, and any it satisfies differently than stated, even if it looks right. A criterion the plan records as amended or dropped is judged as amended; it is not a miss and needs no line.

## 4. Documentation reconciliation

**Update** the documentation the changes made stale, editing directly except where this step says otherwise:

- **Architecture docs** (`doc/architecture/`): if module structure, data flow, key interfaces, threading model, or external boundaries changed.
- **Feature docs** (`doc/features/`): if user-visible behaviour changed or a new feature landed, update or add the relevant doc.
- **CLAUDE.md**: if build commands or top-level constraints changed. Up to date includes not having grown: apart from build commands and pointers, each line the diff adds is a rule a future session would otherwise break. Move anything else to its owning doc, and drop detail a slash command already injects into the sessions that need it.
- **README.md**: if anything it states (quick start, layout, status, links) went stale.
- **Roadmap** (`doc/knowledge_base/roadmap.md`):
  1. Tick newly completed checkboxes. Propose edits to other lines the change made wrong or obsolete; apply on approval. Never propose a line for work this branch already did.
  2. Keep every annotation to the roadmap's own "Annotation conventions": a ticked item reads like a PR title or barely more; the default is no annotation, at most one short clause for what no other artifact carries (a deferred sub-item, a caveat, a scope change). Implementation detail, rejected alternatives and reasoning go in the PR description, an ADR, or the docs.

Read each relevant doc and compare it against the actual code changes. Ask before structural changes (adding doc files, restructuring a doc).

Rationale lives once: where the change touches a rule whose argument already has a home, shrink any other restatement of it to the rule plus a pointer there.

## 5. Test coverage reconciliation

For each behavioural change in the diff (a new function, a new branch, changed output, a fixed bug), check whether a test covers it (the "tested behaviour" row of `doc/knowledge_base/engineering-practices.md`).

- **If the project has a test command** ("tested behaviour" marked *enforced* or *upheld*): confirm a test exercises the new behaviour. Flag a behavioural change that landed with no test.
- **If a change is deliberately untested** (a throwaway script, generated code, a spike): allowed, but state the reason in the PR summary.
- **If the project has no test command yet** ("tested behaviour" still *expected*): do not invent a framework. Note that the change shipped untested for lack of a harness, and confirm that the roadmap tracks standing one up. If this change is the kind of behaviour that motivates a first test, say so and let the user decide whether to pull that task forward.

Do not mandate a framework, a coverage threshold, or that every change be tested. Surface a gap; do not block on it.

## 6. CI improvement check (conditional)

Only if the change introduces a category of work the existing CI does not cover, propose specific improvements to the user. Triggers, for example:

- A new file type or language that no existing job builds, lints, or formats.
- A new test category (e.g. the first integration test) that no CI job runs.
- A new external tool in build/test scripts that is not pinned or version-checked.
- A convention established in the step 3 review that could be enforced mechanically.

Do **not** propose generic CI improvements; the default is silence. If you propose, the user chooses: apply now in this PR, or defer as a new roadmap task. Apply only on approval.

## 7. Workflow improvement check (conditional)

Only if this task surfaced something about *how the project works* that no artifact captures, route it. Triggers:

- A step no artifact describes had to be done by hand: a command not in `CLAUDE.md`'s build/test section, a file hand-edited that the docs imply is generated, a setup detail rediscovered from scratch.
- The step 3 review enforced a rule written down nowhere, inferred rather than taken from `CLAUDE.md` or the coding standard.
- The handoff was materially wrong or incomplete: the diff contains work it did not scope, or a constraint it missed cost rework.
- Step 4 had to update a doc that no pointer in `doc/index.md` or `CLAUDE.md` would have led you to.
- A slash command's own instructions were ambiguous or wrong for this task and had to be worked around.
- The guard refused a subagent's shell call: a `REFUSED:` line from step 3's reviewer, or from step 11's PR opener, which step 11 checks.

Route each one by scope; never leave it as a passing remark:

- **Project-specific** → the user chooses where it lands: applied now as an edit (a `CLAUDE.md` constraint, a coding-standard rule, a doc pointer) in step 10's commit, or a roadmap item for later. Recommend the edit for a line or two, the roadmap for anything larger; say which you'd pick and why, ask once, apply the answer. Never pick silently.
- **General enough that any CDD project would want it** → offer to file an issue on the CDD repo: `gh issue create --repo drabaioli/cdd`. **Human-gated**: show the title and body, ask once, and never file without explicit approval. If `gh` is missing or unauthenticated, or the user declines, fall back to the roadmap item above and say which fallback was taken.

"Nothing surfaced" is the common, correct outcome. Raise an item only if it would change how a future session behaves and is a pattern, not a one-off: a friction hit twice, or one that would cost the next session the same rework. At most one per run, the strongest. This step never blocks the PR, and it is not a checkpoint.

## 8. Upstream drift check

Fetch the remote base first (step 1 diffed against the local one):

```bash
git fetch origin "$BASE_BRANCH"
git rev-list --count "HEAD..origin/$BASE_BRANCH"
git log --oneline "HEAD..origin/$BASE_BRANCH"
```

If the count is non-zero, mark the drift ✗ in step 9's checklist. Advisory only: it never blocks the checklist, and this session neither merges nor invokes `/cdd-merge-base` itself.

## 9. Summary

If this session edited any file since step 2 (the files step 10 will commit), rerun the check runner first, with step 2's capture; the checklist's check-runner line reports this run. A gate that passed in step 2 and fails now was broken by those edits: fix it when it has one clear fix and rerun, at most three rounds; otherwise mark it ✗ with the tail. With no edits since step 2, do not rerun.

Print the checklist, every item, one per line, marked ✓ or ✗. Words go only on ✗, saying why; for upstream drift they are the commit count and `/cdd-merge-base`. The checklist is exempt from the cap and the "Silent when normal" rule of "Talking to the human" (ADR 0050).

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

Below it, print one line per defect this session fixed, in the branch's changes or outside the task, and one per call in the reviewer's `REFUSED:` section, if any, with the command and the reason. A refused call does not untick "Code review" and is not open below.

**Settle what is open** (ADR 0025), before step 10. Open is: every ✗ item except "Upstream drift", anything flagged in any step and not yet answered, and the entry snapshot's paths if the tree was dirty. List each with one recommendation and what happens if it is left, and ask about them together; an item the human says to leave is settled. After any fix, rerun the check runner as above and print only the checklist lines that changed. With nothing open, ask nothing. Do not go on until all are settled.

**Record an accepted deviation.** Only once the human has explicitly accepted a reported deviation from the requirements, add a line to the plan file's `## Open questions resolved`: what the requirement said, and what replaced it. With no plan file, skip this; never create one.

## 10. Commit reconciliation edits

Give each fix of a defect outside the task its own commit, unless step 3 already committed it or has it share one. Everything else goes in one shared commit: the fixes to the branch's own changes, the documentation edits from steps 3–8 (architecture/feature docs, CLAUDE.md, README, the coding standard, the roadmap), and step 9's fixes. Local commits only, **no push**; pushing happens, if at all, in step 11.

Commit only the files this session edited, and a path that was dirty on entry only as the human decided in step 9. Add them by path (never `git add -A`) and name them on the commit too, so that nothing already staged on entry is included:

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

**Pushing**, wherever this step says to push: `git push -u origin HEAD`, exactly so. Run it, `pr-create`, `pr-edit` and `cdd-state` each as a Bash call of its own, with `$CODE_HOST` written out as its path, so that the allow rules match (ADR 0038). If the push fails, say in one line that the branch was not pushed (and, with no open PR, that none was opened), quoting git's error, and stop this step; never retry another way (no `--force`).

**With no open PR**, ask. If `pr-create` is not in `describe.verbs`, print `This code host's adapter cannot open PRs.` and stop this step. Otherwise ask: **"Open a PR now? Yes pushes `<branch>` to origin."** Do not pre-show the title or body, and do not print manual PR instructions. **On no**: stop; nothing is pushed.

**With an open PR**, push without asking:

1. Push. When that works, or there was nothing to push, say nothing.
2. If `pr-edit` is not in `describe.verbs`, say in one line that this code host's adapter cannot edit PRs, so the description was left as it is, and stop this step.

**Prepare it**, in both cases. Spawn the `cdd-pr-opener` subagent with its brief: `$BASE_BRANCH`; `$CODE_HOST`; the open PR's number, or none; the handoff and plan paths; step 3's verdict on the requirements, as settled in step 9; and what step 5 says the PR summary must carry. Its definition holds the checks, the per-issue judgement and the body rules. If the spawn fails because no `cdd-pr-opener` agent exists, print `The PR opener (.claude/agents/cdd-pr-opener.md) is not installed; run /cdd-retrofit in this project to install it.` and stop this step; never prepare the PR yourself. First print, asking nothing about them, the lines in its `NOT CHECKED:` section and the calls in its `REFUSED:` section, if any, each with its reason. `STOP: <line>` → print the line and stop this step.

**Record its partial references** without asking, where the cases below say to: `cdd-state partial-refs <ref>...`, with no refs when none is partial. If that call fails, say in one line that `cdd-worktree-done` will still close the partial issues after the merge.

**Update the open PR**, asking nothing:

1. Unless `BODY:` is `unchanged`, run `"$CODE_HOST" pr-edit NN --body '<body>'` with the open PR's number, the text single-quoted so the shell expands nothing in it (`'` inside it as `'\''`). If it fails, say in one line that the description was not corrected, quoting the adapter's error, and stop this step.
2. Record the partial references and print the `CONFIRM:` lines. Leave the stage as it is.

**Or open the PR:**

1. Record the partial references and print the `CONFIRM:` lines.
2. Ask **"Go ahead?"** only when a recorded issue would stay open after the merge: a `REFS:` entry partial or with `token: none`, or a `CONFIRM:` line saying there is no state record or no usable tracker (ADR 0040). On no, stop; nothing is pushed. If the human reverses a complete/partial call there, re-run `cdd-state partial-refs` with the amended set and swap that reference's body line under the opener's rules: its returned `token` for one now complete, a `Part of` line for one now partial. Otherwise carry on without asking.
3. If `BASE:` says the base is not on the remote, **stop and ask**: push the base branch first, retarget the PR at the default branch, or abort.
4. Push.
5. Run `"$CODE_HOST" pr-create --title '<title>' --body '<body>'`, single-quoted as for `pr-edit` above, adding `--base "$BASE_BRANCH"` unless `BASE:` is `default`, and print the returned `.url`; the new PR's number is its `.ref`. On any failure, say in one line that the PR was not opened, quoting the adapter's error line (a missing authentication shows here), and never retry another way.
6. Advance the task **state record**: `cdd-state set pr_open --pr NN` with the new PR's number.

**Refused calls.** If the opener returned any, run step 7's check on them last, however this step ended, unless step 7 already raised an item. An edit the user chooses there reruns the check runner as in step 9, gets its own commit, and is pushed only if the PR is open.

**Close lines.** The body carries one close line per reference the task was sourced from, except one this PR does only part of. The opener reads the references (`cdd-state get issue_refs`) and phrases each line through the tracker's `issue-close-token`; its definition holds the rules.
