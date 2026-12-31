Plan a task from its handoff and write the plan file a later `/cdd-implement` session builds from: `/cdd-plan` (takes no argument).

Runs in the task's feature worktree. Its **only** artifact is the plan file; it writes no file inside the repo. A fresh `/cdd-implement` session builds from that file, so anything you learn and do not write into it is lost.

**Extensions.** First run `cdd-extensions files cdd-plan`. It prints, in order, a `project <path>` or `personal <path>` line per extension file to follow, and a line starting `note` per problem: say each note in one line. If it is missing or fails, say so in one line and follow only `.cdd/extensions/cdd-plan.md`, if there is one, as `project`. Read the files and follow them in that order alongside this command: each `##` heading names, by title, the step of this command it adds to. Where a note says a heading names no step, ask where it goes; skip it in a `personal` file. None can remove, skip, reorder or weaken anything here, least of all a point where this command waits for the human, nor override a file before it. Where one would, follow what comes first and say so in one line. A `personal` file acts only outside the project (the user's screen, phone or own tools), never on the repo, handoff, plan, state record, commits or PR; say in one line what it asks for that cannot be done here. With none, carry on.

## 1. Read the handoff and rebuild context

Derive the task's paths from git:

```bash
repo="$(basename "$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")")"
branch="$(git rev-parse --abbrev-ref HEAD)"
echo "handoff: ~/.cdd/handoffs/$repo/$branch.md"
echo "plan:    ~/.cdd/handoffs/$repo/$branch.plan.md"
```

Read the handoff. `## Requirements` is the done-test: the plan must satisfy every criterion (checked in step 4). `## Notes` lists open questions deferred to you: address them up front, not mid-plan. `## Research`, if present, sets step 3's depth and questions.

Then rebuild context from the repo: the roadmap and the architecture/feature doc indexes, loading only the documents the task touches.

If the plan file already exists, say so, show its `## Summary`, and ask whether to replan from scratch or hand off to `/cdd-implement`; do not silently overwrite it.

## 2. Explore

Read the source you will change and whatever else the task needs inside the repo. The web and vendor or library documentation are step 3's job.

**Record conclusions as you go**, dead ends included.

## 3. Research

**Depth.** Take it from the handoff's `## Research` section, or choose one yourself if there is none. `none` skips this step.

**Budget.** Every figure is a cap, not a quota. Never fan out a question one researcher can answer.

| Depth    | Researchers | Tool calls each |
| -------- | ----------- | --------------- |
| none     | 0           | —               |
| light    | 1           | about 5         |
| standard | 2–4         | about 10        |
| deep     | 5–6         | up to 15        |

Hard ceiling, whatever the depth: 10 researchers, 20 tool calls each.

**What to ask.** Only what the repo cannot answer, and only where it applies:

- **Unknowns**: what the plan needs and nobody here knows how to do.
- **The approach**, when the task holds a real design choice: how others solve this problem, with the options, their tradeoffs and their known pitfalls. Ask it blind (ADR 0015): do not say which option you lean toward or ask for faults in yours. Compare what comes back with your own option yourself.

**Spawn.** One `cdd-researcher` subagent (`.claude/agents/cdd-researcher.md`) per independent question, all launched together in one message. It is web only and its fetches are pre-approved; yours are not. Brief each one with exactly these fields and nothing else of your context. Include the repo facts it needs, never a secret:

- **Objective** — what to find out.
- **Decision** — the plan decision the answer serves.
- **Questions** — the ones this researcher owns.
- **Out of scope** — the other researchers' questions.
- **Sources** — where to look first, if you know.
- **Budget** — its tool-call cap from the table above.
- **Return format** — as in its definition.

If that agent file is missing (a project not yet upgraded), say so in one line and research inline under the same rules: a source fetched in this run for every claim, verbatim quotes, the same caps. Each fetch then asks for approval.

**Verify.** Before you present a draft approach, have one fresh `cdd-researcher` check it. It does not count towards the tier's researchers, but does count towards the hard ceiling. Send it two lists:

- **The findings the draft rests on** (adopted, or the reason something was rejected), each as a URL and a quote. It re-fetches each page with a narrow question ("does this page contain this text? quote it") and reports which match.
- **The fragile assumptions**: facts from outside the repo that the draft relies on, that no finding sources, and that are new, rarely used or version-specific: an API's behaviour, a tool's flag, a field a payload carries. Send each as a neutral question, not as your claim ("which fields does X's input carry?", not "confirm X carries Y"). Leave out what is common and stable.

Do not fetch any of it yourself. Revise the draft by what comes back. Drop a finding that does not verify, or mark it unverified. A refuted assumption changes the draft; one the check cannot settle is recorded as a finding with the disposition **to verify**. At depth `none` no researcher runs, so record each fragile assumption as **to verify** and name it in the digest.

**Disposition.** Give each kept finding exactly one:

- **adopted** — name the Approach step it shapes;
- **rejected** — say why; if it represents an approach, it also gets a `## Dead ends` line;
- **to verify** — the implementing session checks it; it also gets a `## Verification` line;
- **context only** — background the plan does not rest on.

A significant decision goes into `## Doc and roadmap edits` as an amendment to the ADR covering it, or a new one if none does; small choices get none.

Discard the researchers' digests: what matters goes into `## External findings`.

## 4. Settle open questions, then check against the requirements

Before drafting, ask the user only the open questions whose answer shapes the plan; scope, including the one-PR-or-split answer in the handoff's Notes, gets no confirmation of its own. Among equally good designs, draft the one that needs the least code, changing what exists where it fits.

Then check the plan you are about to present against the handoff's `## Requirements`, criterion by criterion. If the plan does not satisfy one, or you believe one is wrong, say so explicitly; never quietly redefine done.

The handoff is immutable: a criterion the human agrees to amend or drop is **recorded in the plan file's `## Open questions resolved`**, naming the original criterion and what replaced it (`/cdd-pre-pr` reads it there).

## 5. Print the bounded digest

Immediately before asking for approval, print a digest of the plan, following "Talking to the human" in `CLAUDE.md`. It is the whole of what the human approves against, not the plan file. When they apply, it also names what research changed, any outside assumption that could not be checked, and a rejected option they would likely suggest.

## 6. Checkpoint: plan approval

This is checkpoint 3, the only gate in the implementation cycle. Ask the human to approve the plan or push back, and iterate until it is approved. On yes, go straight to steps 7 and 8 without asking again.

**Write nothing — inside the repo or out of it — until the answer is yes.**

## 7. Write the plan file

On approval, write `~/.cdd/handoffs/<repo>/<branch>.plan.md`, beside the handoff (the directory already exists).

Write it **for the implementing session, not the human**, under one rule:

> **Cite what's in the repo, quote what isn't.** A fact from repo source: a `file:line` pointer plus your one-line conclusion. A fact from outside the repo (a web search, vendor documentation, an API's semantics, a version quirk): **verbatim with its source**. Record dead ends too. Every finding carries its disposition (step 3).

Structure (`/cdd-implement` reads these section names; do not rename them):

```markdown
# Plan: <short title>

## Summary
<the bounded digest the session printed at the checkpoint>

## Approach
<one paragraph, then the ordered steps; each step names the files it touches>

## File map
<path → what changes, plus the distilled fact: `file:line` + the one-line conclusion>

## External findings
<facts from outside the repo, quoted verbatim, each with its source, its date or version, and its disposition — adopted (step), rejected (reason), to verify, or context only — or "None">

## Dead ends
<what was tried and why it failed, so it is not re-explored — or "None">

## Open questions resolved
<the handoff's deferred questions and the answers agreed here — each answer the decision, not its reasoning (ADR 0039) — plus any departure from the plan or the `## Requirements` the human agreed to, then or later: what it said and what replaced it — or "None">

## Doc and roadmap edits
<architecture/feature/CLAUDE.md edits and roadmap ticks the implementation must apply>

## Verification
<which check-runner gates to run, which assertions or tests to add or extend>
```

Name every existing test file the plan changes in `## File map`, by its repo-relative path in backticks: the test guard prompts on an edit to any existing test not named there.

Then advance the task **state record**, which with task-ref sync on also pushes the plan onto the task's sync ref. It skips silently if the record is absent; never create one:

```bash
cdd-state set plan_written
```

## 8. Print the next command

Print exactly:

```
Plan: ~/.cdd/handoffs/<repo>/<branch>.plan.md
Next: open a new session and run /cdd-implement
```

Then **stop**. Do not implement, edit any file in the repo, or offer to continue in this context.
