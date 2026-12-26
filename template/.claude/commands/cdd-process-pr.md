Address the open PR's review feedback: read the review comments for the current branch, triage them, implement the change-requests (pushing back where warranted), then auto-commit + push the result and auto-post in-thread replies.

Run on the feature branch (not on the default branch), after a PR has been opened and reviewed.

**Automation:** one checkpoint, up front — the triage plan in step 4. Once it is approved, edits, commit, push and in-thread replies run without further confirmation; add no per-action gates. The one exception: filing an issue on the CDD repo (step 5). Never resolve review threads; the user does.

**Project extension.** First, check for `.cdd/extensions/cdd-process-pr.md`. If it exists, read it and follow it alongside this command: it adds steps under `##` headings that name, by title rather than number, the step of this command each one attaches to. It cannot remove, skip, reorder or weaken anything here — least of all a point where this command waits for the human. Where it would, follow this command and say so in one line; never resolve the conflict silently. If it names a step this command does not have, say so in one line and ask where it goes. With no file, carry on.

## 1. Discover the open PR

Confirm the current branch is not the default branch (`origin`'s HEAD, else `main`):

```bash
git rev-parse --abbrev-ref HEAD
git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##'
```

Resolve the code host down the ladder — project, then machine; the first file present wins:

```bash
for c in .cdd/code-host ~/.cdd/adapters/code-host; do [ -e "$c" ] && { CODE_HOST="$c"; break; }; done
```

If `$CODE_HOST` is set, check it: the file is executable, and `"$CODE_HOST" describe` exits 0, parses as JSON, and reports `capability` `code-host` and `contract` `1`. If any of that fails, say in **one line** that the adapter at its path is installed but broken, and **stop** — do not route around it. If usable and it is the machine rung (`~/.cdd/adapters/code-host`), say so in one line with its `backend`. With nothing resolved, print `No code-host adapter is installed; run /cdd-retrofit in this project to install one.` and **stop**.

Resolve the open PR for the current branch:

```bash
"$CODE_HOST" pr-for-branch "$(git rev-parse --abbrev-ref HEAD)"   # JSON array, newest first
```

Keep only entries whose `state` is `open`. If `pr-for-branch` is not in the adapter's `describe.verbs` (or it exits 3), say so in one line and ask the user for the PR reference. Any other failure → say so in one line, quoting the adapter's error line, and stop.

- No open PR → stop and report: "No open PR for this branch; nothing to process."
- More than one open PR → stop and ask the user which PR number to process.

Hold the open entry's `.ref` as NUMBER.

## 2. Read all three comment surfaces

Read inline review threads (with resolution state), review summary bodies, and general conversation comments. One call returns all three:

```bash
"$CODE_HOST" pr-comments NUMBER
```

`threads[]` carry `id` (the reply target for step 7), `resolved`, `outdated`, `path`, `line` (absent when outdated) and `comments[]` with each `author`; `reviews[]` are the non-empty summary bodies; `comments[]` are the general conversation comments; `viewer` is who the adapter acts as, when it can tell. If `pr-comments` is not in `describe.verbs` (or it exits 3), say in one line that this code host's adapter cannot read review feedback, and stop. Any other failure → say so in one line, quoting the adapter's error line, and stop.

## 3. Scope: only unresolved / open feedback

Process **only** what still needs action:

- Skip resolved threads (`resolved`).
- Skip threads whose last comment is your own reply (last `comments[].author` equals `viewer`). If the adapter omits `viewer`, say so in one line, skip nothing on authorship, and mark those threads in the triage plan as possibly already answered, so the step 4 checkpoint can drop them.
- Skip comments already addressed (e.g. by a later commit or reply).

If nothing is unresolved, report "no open review feedback to process" and stop.

## 4. Triage (the retained checkpoint)

Classify each open item and present a short plan **before editing any files**:

- **change-request** — reviewer wants a code change.
- **question** — answer it (change code only if the answer implies a change).
- **nit** — minor/style; address unless trivially wrong.
- **discussion** — opinion or context; reply, usually no code change.
- **workflow-gap** — not really about this diff: it points at something the project's own substrate should have prevented or described (a `CLAUDE.md` constraint, a convention, a doc pointer, a slash command that reads wrong). Route it rather than patching only the symptom: its line names the destination you recommend (step 5), and approving the triage settles it. A comment can be both this and a change-request.

Present the plan following "Talking to the human" in `CLAUDE.md`. Every open item is the human's to decide, so list them all, e.g.:

```
## /cdd-process-pr triage (PR #NUMBER)

1. [change-request] src/foo.ts:42 — "rename to X" → will rename.
2. [question]        review summary — "why no retry?" → will answer, no code change.
3. [change-request] src/bar.ts:10 — "drop the lock here" → DISAGREE (introduces a race); will explain in reply.
4. [nit]             general comment — "typo in log" → will fix.
5. [workflow-gap]   src/baz.ts:8 — third PR asked for the same import order → will add the rule to the coding standard in this PR.
```

Wait for the user to confirm the triage before editing. That approval covers the rest of the run, including the push and replies in steps 6–7.

## 5. Address the feedback

Implement the change-requests and nits, applying project conventions from CLAUDE.md.

**Push back, do not blindly execute.** When a change-request is wrong, risky, or conflicts with a project constraint, do **not** implement it; decline it and prepare a short reasoned explanation for the reply in step 7.

For questions, prepare the answer text. For discussion comments, prepare a brief reply.

**Defects outside the task** (ADR 0025). Fix one you come across when it has one clear, small fix that needs no human decision: in its own commit, with a test where one fits, named in the closing report. Report, don't fix, one that needs a decision (a design or behaviour choice, more than one reasonable fix, or a change well beyond the task's size), with one recommendation and what happens if it is left. Such a fix needs no triage approval; it is pushed with the rest once the gates it touches pass.

**Route the workflow-gaps** by scope, with the same bar as `/cdd-pre-pr` step 7: it would change how a future session behaves, and it is a pattern rather than a one-off.

- **Project-specific** → goes where the approved triage says: folded into this PR as an edit in this run's commit (a `CLAUDE.md` constraint, a coding-standard rule, a doc pointer), or a roadmap item for later. A line or two argues for folding it in, anything larger for the roadmap.
- **General enough that any CDD project would want it** → offer to file an issue on the CDD repo: `gh issue create --repo drabaioli/cdd`. **Human-gated** — show the title and body, ask once, and never file without explicit approval. If `gh` is missing or unauthenticated, or the user declines, fall back to the roadmap item above and say which fallback was taken.

Say in the reply (step 7) where the gap was routed. The default is still silence: most review comments are about the diff and nothing else.

## 6. Commit and push

Commit the code changes in logical groups, with messages referencing what each addressed, following the repo's commit conventions from CLAUDE.md (a placeholder still in angle brackets declares none; with none declared, follow the repo's recent history). Commit only the files you changed, adding them by path; never `git add -A`. If the tree holds changes you did not make, surface them rather than committing them.

```bash
git add <file>...   # only the files this session changed
git commit -m '...'
git push
```

Push **before** posting any reply (step 7 cites the pushed sha). If nothing changed (only answers or declines), there is no commit; go to step 7. If the push fails, say so in one line and do not post replies that cite a commit — print them for the user instead, as step 7 does when `pr-reply` is unavailable.

## 7. Post replies

Reply **in-thread** to each processed review thread (to the specific comment, not a top-level PR comment), using the thread's `id` from step 2:

```bash
"$CODE_HOST" pr-reply NUMBER --to THREAD_ID --body '...'
```

If `pr-reply` is not in `describe.verbs` (or it exits 3), say so in one line and print each prepared reply instead — with its thread's `path:line`, or "top-level" — for the user to post. If a single reply fails, say which in one line and carry on.

Keep every reply to a sentence or two. Content by triage class:

- **change-request (implemented):** "Addressed in `<sha>`.", citing the commit pushed in step 6.
- **question:** the answer, briefly.
- **declined change-request:** the reason in a few plain sentences — direct, not dismissive.
- **nit / discussion:** a one-line acknowledgement or reply.
- **workflow-gap:** where it was routed — the edit applied, the roadmap item proposed, or the CDD issue filed.

Do **not** resolve threads, including addressed ones.

For review-summary bodies and general conversation comments with no inline thread, post a single top-level comment that references them:

```bash
"$CODE_HOST" pr-reply NUMBER --body '...'
```

## 8. Follow-up

Print a closing report, following "Talking to the human" in `CLAUDE.md`, naming anything declined and any reply not posted. End with `Next: re-review PR #NUMBER`.

Then advance the task **state record** (advisory): run `cdd-state set addressed --pr NUMBER`. It skips silently if the record is absent.
