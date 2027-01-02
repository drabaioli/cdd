# Claude-Driven Development (CDD)

![Claude-Driven Development — a dark charcoal banner with a faint grid: the large "Claude-Driven Development." wordmark in green with an orange period, above the tagline "A human-in-the-loop workflow for building software with Claude Code."](doc/assets/social-preview.png)

[![template-smoke](https://github.com/drabaioli/cdd/actions/workflows/template-smoke.yml/badge.svg)](https://github.com/drabaioli/cdd/actions/workflows/template-smoke.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-orange.svg)](LICENSE)
[![Built with Claude Code](https://img.shields.io/badge/Built%20with-Claude%20Code-d97757.svg)](https://claude.com/claude-code)
[![Built with CDD](https://img.shields.io/badge/Built%20with-CDD-2ea44f.svg)](https://github.com/drabaioli/cdd)
[![Issues welcome](https://img.shields.io/badge/Issues-welcome-brightgreen.svg)](https://github.com/drabaioli/cdd/issues)
[![Status: active development](https://img.shields.io/badge/status-active%20development-blue.svg)](doc/knowledge_base/roadmap.md)

CDD (Claude-Driven Development) is a human-in-the-loop workflow for building software with Claude Code. The idea is simple: let AI agents do as much of the work as possible, and automate everything you can, but keep a developer around for the decisions that matter. You're not watching an agent free-run. You're steering it through a disciplined lifecycle where you get to approve things before anything consequential happens.

A big part of what makes it work is being careful with context. When a single conversation tries to cover planning, implementation, review, and everything in between, all that mixed-together detail becomes a distraction and the quality of the results starts to suffer. So instead, every step gets its own fresh session with a single job and just the context it needs. The session doing the implementation isn't carrying the baggage of the planning discussion, and the one opening a PR isn't cluttered with half-finished exploration. It turns out that a handful of small, focused sessions tend to go a lot further than one giant one.

The other half is checking in often. One-shotting a whole task is a bit utopian: today's models don't handle it all that gracefully yet, and no agent can read your mind and know exactly what you want. Frequent, low-stakes check-ins fix that. Each time you approve a plan or review a change, you get a chance to nudge things back on course before they drift too far, so the end result lands much closer to what you actually wanted.

It also tries to bake in good engineering habits rather than hoping you'll remember them. The workflow reviews its own code and writes specs before it builds, and it looks after the hygiene that usually slips first when you're moving at AI speed: running tests, keeping documentation in sync, linting, formatting. The discipline is built into the lifecycle instead of taped on at the end.

Documentation gets the same care, and not just for your benefit. A structured knowledge base keeps the project's memory durable across all these throwaway sessions, and it's exactly what a coding agent needs to understand how things work and what to do next. It all comes back to the same goal: giving each session exactly the context it needs, and keeping you in control at every gate.

## How it works

![CDD task cycle: /cdd-next-step, then a git worktree, then either /cdd-plan followed by /cdd-implement or a single /cdd-small-change; both paths rejoin at an optional /cdd-merge-base, then /cdd-pre-pr and PR review, looping through an optional /cdd-process-pr back to review, then merge the PR and repeat.](doc/assets/task-cycle.png)

One full turn around the cycle:

1. **Select a task** — one, or several to run in parallel.
2. **Write the handoff and create a git worktree** for the task, isolated from your main checkout.
3. **Plan the task.** The worktree opens on `/cdd-plan`: it explores, researches outside the repo as deeply as the handoff set, shows you a short digest, and on your approval writes the plan to a file and stops. Read or edit that file if you want to.
4. **Implement it.** Open a fresh session in the same worktree and run `/cdd-implement`. It builds from the plan — not from the exploration that produced it — so you know what to expect, because you approved the plan.
5. **Merge from the base branch if it moved** while you were working, approving the merge plan.
6. **Let an agent review the code before the PR opens** — this is also where tests run and the docs are checked, linted, and formatted. It opens the PR at the end.
7. **Review the PR** and ask the agent to address your feedback.
8. **Merge the PR, delete the worktree, pull the changes into your main worktree — and start over.**

The [process document](doc/knowledge_base/claude-driven-development.md) describes the full lifecycle, the artifacts, the edit rules, and the reasoning behind every gate. Read it first if you want to understand what CDD is and why.

## Prerequisites

| Tool | Needed for | When missing |
| --- | --- | --- |
| `git`, bash >= 4 (macOS ships 3.2: `brew install bash`), [`claude`](https://code.claude.com/docs/en/setup), `jq` | everything — **required** | the helpers' install and the bootstrap script refuse, and each helper command stops, naming the tool and how to install it |
| `gh` (GitHub) or `curl` (Jira, GitLab) | the capability adapter a project binds | that adapter stops |
| `shellcheck`, `tar` | developing CDD itself (`./scripts/ci.sh`) | the gate that needs it fails |

`scripts/install-deps.sh` installs all of these on Ubuntu or macOS, checking first and installing only what is missing (`--check` only reports). Every project CDD bootstraps or retrofits gets its own copy, covering its adapters and toolchain too. The full per-tool list: [engineering practices](doc/knowledge_base/engineering-practices.md).

## Quick start

CDD's front door is its guided commands. Here's the shortest path from zero to your first task:

```bash
git clone https://github.com/drabaioli/cdd.git && cd cdd
./tools/cdd-worktree.sh install   # once per machine; then open a new shell
claude
```

Then, from inside that Claude Code session:

1. Run **`/cdd-bootstrap`** and start a new project. It walks you through defining the project (or starts from a project description you already have, asking only about what it leaves open) and drafting a real roadmap through conversation, then scaffolds everything in one go — overview, `CLAUDE.md`, engineering-practices contract, and roadmap already filled in.
2. **`cd`** into your freshly created project and launch `claude` there.
3. Run **`/cdd-next-step`** to scope your first task.
4. Lift off — you're now running the task cycle above.

Other entry points, run the same way from a session inside this repo:

- **Bring CDD to a project you already have:** run **`/cdd-retrofit`**. It installs CDD into an existing codebase, or upgrades a project already running CDD, preserving your local customizations along the way.
- **Produce a one-off deliverable** that doesn't warrant a whole project (a single script plus a README, no roadmap or project substrate): run **`/cdd-quick-create`**.

Prefer to script it? The non-interactive `tools/bootstrap-cdd-project.sh` does the same scaffolding without the guided conversation.

## Three objectives

CDD is built around three goals, in tension and balanced on purpose.

**Automate everything except the decisions that matter.** Everything between the human gates is automated; the gates, picking the task, approving the plan, approving a base-branch merge that has anything to decide, merging the PR, never are.

**Bake in engineering best practices.** Tests, linting, formatting, CI, and living documentation aren't bolted on at the end. The workflow expects them at every step, so quality and context don't erode as the project grows.

**Improve the workflow as you use it.** CDD is meant to be turned on itself. Friction surfaced in a session folds back into the process and the template, so the workflow gets sharper over time.

## Command reference

CDD ships ten slash commands, all prefixed `cdd-` so they autocomplete as a group.

**Per-task cycle**, shipped into every CDD project via the template:

| Command | What it does |
| --- | --- |
| `/cdd‑next‑step` | Scope the next task and write a handoff for a fresh plan session. Three front-ends: the next roadmap item, a typed task prompt (off-roadmap), or a tracker issue — whatever matches the resolved adapter's `ref_pattern`, plus the `issue` keyword to browse; `<refs>: <text>` adds scope to the issues. |
| `/cdd‑plan` | Auto-started by `cdd-worktree`: explore, take plan approval, write the plan file, stop. Touches nothing in the repo. |
| `/cdd‑implement` | Started by hand in the same worktree: build from the plan file, update the docs, commit locally. Stops and reports rather than improvising when reality contradicts the plan. |
| `/cdd‑small‑change` | The small-change lane, in place of plan + implement: for a task whose finished diff you can state in one sentence. Takes its own approval of the concrete change, makes it, commits — or hands back to `/cdd‑plan` if the task turns out not to be small. |
| `/cdd‑merge‑base` | Integrate the base branch into a feature branch when the base has advanced under you (dry-run first, then apply). |
| `/cdd‑pre‑pr` | Pre-PR checklist: the project's check runner (the same gate list CI runs), code review, and doc/roadmap reconciliation; ends by updating the PR when one is already open, else with an opt-in step to push the branch and open one. |
| `/cdd‑process‑pr` | Triage and address the open PR's review feedback, reply in-thread, and commit and push. |

**CDD-repo-only**, run from a session inside this repo on a target; the template ships no copy (`doc/architecture/overview.md`):

| Command | What it does |
| --- | --- |
| `/cdd‑bootstrap` | Guided greenfield: define the project and draft a roadmap through conversation, then scaffold it. |
| `/cdd‑retrofit` | Install or upgrade CDD in an existing project. |
| `/cdd‑quick‑create` | Produce a one-off self-contained deliverable (script + README), no project substrate. |

`cdd-worktree` (and its companions `cdd-worktree-done`, `cdd-worktree-list`, `cdd-worktree-resume`, `cdd-worktree-gc`, and `cdd-retrofit-at-stop`) is a **shell helper**, not a slash command. It ships with the task-state helper `cdd-state` and with `cdd-extensions` ([extension packages](#extension-packages)) as the CDD helpers — project-independent scripts, a machine-global toolchain dependency like `git` or `gh` — that you install once, with one command, and that then work in every CDD project. From a CDD repo checkout: `tools/cdd-worktree.sh install`. On a fresh machine with only a downstream project (no CDD repo), fetch the one script and let `update` install everything:

```bash
curl -fsSL https://raw.githubusercontent.com/drabaioli/cdd/main/tools/cdd-worktree.sh \
  --create-dirs -o ~/.cdd/tools/cdd-worktree.sh \
  && bash ~/.cdd/tools/cdd-worktree.sh update
```

The fetch form needs `curl`. Install first what [Prerequisites](#prerequisites) lists as required: install refuses, naming the tool, when one is missing.

Either form wires `~/.bashrc` and `~/.zshrc` (idempotent); open a new shell afterwards. Both forms install the helpers and the adapter library at `~/.cdd/tools/adapters/` that a project whose `.cdd/` binds a tracker or code host needs. The checkout form keeps itself current: a pull of the checkout's default branch reinstalls the helpers when they changed, and open shells pick up the new code on their next command. Without a checkout, `bash ~/.cdd/tools/cdd-worktree.sh update` brings the helpers and the adapter library up to date with upstream `main`. It spins up and tears down the per-task git worktree that a task's plan and implementation sessions run in, and `cdd-worktree-resume [<branch>]` recreates that worktree on a second machine — tracking the existing remote branch — so a task started elsewhere can be picked up to run `/cdd-implement`, `/cdd-process-pr`, `/cdd-merge-base`, or `/cdd-pre-pr`. On a private repo the task's handoff, plan file and state record can ride along too, synced through a per-task git ref: turn it on with `git config cdd.syncTaskRef true` in the clone (or `--global`). It is off by default because the ref publishes them to everyone who can read the remote; resume still works without them, but a task not yet implemented then needs its plan file copied over. `cdd-worktree-gc` periodically reaps the handoff, plan file, state record, and synced ref of tasks whose PR has merged (dry-run unless `--force`), so those artifacts don't accumulate across machines. Once a task's PR has merged, `cdd-worktree-done` (or, as backstop, `cdd-worktree-gc`) also closes the issues the task was sourced from, through the tracker, and links the merged PR on each it closes.

### Extension packages

`cdd-extensions`, installed with the helpers, adds steps other people have written to the CDD commands: a diagram of each plan, say, or an alert on your phone when one is ready. A package is a GitHub repo, pinned to a full commit SHA. It runs for you alone until you import it into a project:

```bash
cdd-extensions add <owner>/<repo>@<commit>   # summarises it, has Claude review it, then asks
cdd-extensions enable <name> --global        # run it for you in every project (without --global: this one)
cdd-extensions import <name>                 # copy it into this project, for the team to review and commit
cdd-extensions list                          # what is installed, and what runs here
```

`cdd-extensions --help` lists the rest. A package can declare allow rules for the commands it runs: `enable` asks before adding them to your Claude settings, and `remove` takes them back. **A package runs with your Claude session's permissions, and the review is only advice: install what you trust.** How extensions behave: process doc §2.19. To write your own: [Extension packages](doc/features/extension-packages.md).

## Questions?

The fastest way to understand CDD is to ask it directly: launch `claude` on your local clone of this repo and ask away. The process doc, the template, and these docs are all right there for it to read.

## Contributing

At this stage CDD accepts **GitHub issues only; pull requests aren't open yet**. Bug reports, suggestions, and questions about the workflow are very welcome: please [open an issue](https://github.com/drabaioli/cdd/issues). Have a change in mind? Raise it as an issue first and we can discuss it there. Direct PRs aren't being accepted for now. That will change as the project opens up.

## Status

Currently in active development and working quite well. See [`doc/knowledge_base/roadmap.md`](doc/knowledge_base/roadmap.md) for what's done and what's next.

## License

[MIT](LICENSE) © Diego Andres Rabaioli.
