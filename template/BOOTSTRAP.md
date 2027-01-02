# Bootstrapping a project from the CDD template

This document lives **inside** the template directory but is **not** copied into the bootstrapped project; the bootstrap script (`tools/bootstrap-cdd-project.sh` in the CDD repo) excludes it. Its audience is the person about to run the bootstrap script, not the future maintainer of the bootstrapped project.

The Claude-Driven Development workflow itself is described in `doc/knowledge_base/claude-driven-development.md` in the CDD repo. Read that once before bootstrapping; the slash commands assume you understand the workflow they're part of.

## What you get

After bootstrap, the new project directory contains:

```
<PROJECT_DIR>/
├── CLAUDE.md                                 # entry point Claude Code reads
├── .cdd/                                     # only with the binding flags below: capability bindings
│   ├── tracker                               # where issues live (a shim onto the adapter library)
│   └── code-host                             # where code review lives (same)
├── .claude/
│   ├── cdd-baseline                          # CDD repo commit the template was rendered from
│   ├── cdd-helper-needs                      # helper features this project's commands need; cdd-worktree warns when the install lacks one
│   ├── settings.json                         # auto-allows sessions to read the handoff, write the plan file, run cdd-state, list and read command extensions, run read-only shell commands, push the current branch, open, edit and reply on PRs, and search the web; pre-approves fetches by the researcher only; runs the test guard on edits and the subagent shell guard on shell commands; denies reads of common secret files
│   ├── agents/
│   │   ├── cdd-researcher.md                     # web-only researcher subagent, spawned by /cdd-plan
│   │   ├── cdd-pr-opener.md                      # read-only PR preparer subagent, spawned by /cdd-pre-pr
│   │   └── cdd-reviewer.md                       # read-only code reviewer subagent, spawned by /cdd-pre-pr
│   ├── hooks/
│   │   ├── cdd-test-guard.sh                     # asks before an edit to an existing test the plan does not name
│   │   └── cdd-pr-opener-guard.sh                # holds the PR opener's and reviewer's shells to read-only commands
│   └── commands/
│       ├── cdd-next-step.md                      # handoff session
│       ├── cdd-plan.md                           # plan session (explore, approve, write the plan file)
│       ├── cdd-implement.md                      # implementation session (build from the plan file)
│       ├── cdd-small-change.md                   # small-change session (the one-session lane)
│       ├── cdd-pre-pr.md                         # pre-PR session
│       ├── cdd-merge-base.md                     # merge session (merge from main, with dry-run)
│       └── cdd-process-pr.md                     # PR-review session (address PR review feedback)
├── doc/
│   ├── index.md                              # documentation map (pointer to the directories below)
│   ├── architecture/index.md                 # what the system is, structurally (pointer index)
│   ├── architecture/adr/0000-template.md     # decision-record (ADR) skeleton to copy
│   ├── features/index.md                     # what the system does (pointer index)
│   ├── features/feature-template.md          # feature-doc skeleton to copy
│   └── knowledge_base/
│       ├── project-overview.md               # project charter skeleton (what it is, goals, non-goals)
│       ├── engineering-practices.md          # engineering-practices contract (enforced / upheld / expected)
│       ├── coding-standard.md                # starter coding standard; add the project's language rules
│       ├── roadmap.md                        # central workflow artifact, Phase 1 pre-filled
│       └── index.md                          # explains the knowledge base
└── scripts/
    ├── install-deps.sh                       # installs CDD's required tools + this project's (fill its project block)
    └── practices-check.sh                    # CDD's engineering-practices contract checker; register it as a runner gate
```

(No `tools/` directory: the worktree helper is a single project-independent script you install once — see below — not a per-project file. Likewise `.cdd/` holds only the backend choice and its coordinates; the adapter code is installed once per machine with the helper.)

The bootstrap script also runs `git init -b main` and creates a single "Initial CDD scaffold" commit.

## The two-identifier model

A CDD project carries two distinct identifiers. The template encodes them as separate placeholders so substitution can't conflate them:

| Placeholder       | Role                                       | Example                              |
| ----------------- | ------------------------------------------ | ------------------------------------ |
| `<PROJECT_NAME>`  | Display name; may contain spaces.          | `Sprint Planning Automation POC`     |
| `<PROJECT_DIR>`   | Directory / repo slug; the working tree's directory name. May be CamelCase to match the repo folder. | `sprint-planning-automation-poc` or `PyGroundControl` |

Other angle-bracketed text in the template (e.g. `<one-paragraph project description>`, `<build command>`) is free-form fill-in: the bootstrap script leaves it alone, and you fill it in by hand after bootstrap.

## Bootstrap procedure

From the CDD repo root:

```bash
./tools/bootstrap-cdd-project.sh \
  --name "My Project Display Name" \
  --path ../my-project
```

`--path` is where the project will be created (absolute or relative to the current directory). Its basename becomes the directory slug (`<PROJECT_DIR>`). The path must not exist, or must be an empty directory.

To bind the project's tracker (where issues live) and code host (where code review lives) to the adapters CDD ships, add the binding flags. For GitHub Issues and pull requests:

```bash
./tools/bootstrap-cdd-project.sh \
  --name "My Project Display Name" \
  --path ../my-project \
  --tracker github --code-host github
```

For issues in Jira Cloud, give the site and project key — never a credential; you export `JIRA_EMAIL` and `JIRA_API_TOKEN` in your own shell:

```bash
  --tracker jira --jira-site <site>.atlassian.net --jira-key <KEY> --code-host github
```

For GitLab (gitlab.com, or a self-managed instance via `--gitlab-url`), give the project path — never a token; you export `GITLAB_TOKEN` in your own shell. Either capability, or both:

```bash
  --tracker gitlab --code-host gitlab --gitlab-project <group>/<project> [--gitlab-url <host>]
```

Each flag writes a small `.cdd/<capability>` file that runs the adapter from the library the helper install provides (below), so it works from a clone on any machine. The script refuses a backend CDD ships no adapter for. Without the flags, no `.cdd/` is written, and the issue and PR features skip (each says so in one line) until `/cdd-retrofit` or a hand-made binding installs an adapter.

The script will:

1. Refuse to proceed if the target directory exists and is non-empty.
2. Copy `template/` into the target, excluding this `BOOTSTRAP.md`.
3. Substitute `<PROJECT_NAME>` and `<PROJECT_DIR>`.
4. Write the `.cdd/` bindings, if any flags were passed, then the baseline marker `.claude/cdd-baseline` (the CDD repo commit hash the template was rendered from; used later by `/cdd-retrofit`'s upgrade mode).
5. Run `git init -b main` and create an initial scaffold commit.
6. Print a "next steps" block pointing at the one-time helper install.

## After bootstrap

1. **Install the shared helpers (one-time, project-independent).** Three scripts — the worktree helper, the task-state helper and `cdd-extensions` for command extensions — installed by one command. If you haven't installed them for an earlier CDD project, install them once. If you have the CDD repo checked out:

   ```bash
   ./tools/cdd-worktree.sh install
   ```

   On a fresh machine that only has *this* project (no CDD repo checkout), fetch the worktree helper and let its `update` install everything from upstream:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/drabaioli/cdd/main/tools/cdd-worktree.sh \
     --create-dirs -o ~/.cdd/tools/cdd-worktree.sh \
     && bash ~/.cdd/tools/cdd-worktree.sh update
   ```

   (`update`, not `install`: the one fetched file has nothing beside it to install. It must land on disk first — `curl … | bash` won't work, because the installer copies itself from its own file path.) Either form copies the helpers to `~/.cdd/tools/`, wires `~/.bashrc` and `~/.zshrc` to source them (idempotent), and drops PATH shims into `~/.local/bin` so the commands also resolve in non-interactive shells (e.g. Claude Code's Bash tool, where `cdd-state set …` runs). Open a new shell. After this, `cdd-worktree` and `cdd-state` work in every CDD project — there is nothing per-project to add. They are machine-global toolchain dependencies, like `git` or `gh`: one install per machine, newest wins.

   Both forms also install the adapter library, `~/.cdd/tools/adapters/`, that the project's `.cdd/` bindings run (re-run the install if you installed the helpers before this CDD version). Until the library is there, a bound capability stops with that command rather than falling back to `gh`.

   **Keeping them current.** Installed from a CDD repo checkout, the helpers update themselves whenever that checkout's default branch is pulled, and open shells pick up the new code on their next command. Without a checkout, update the helpers and the adapter library on demand with `bash ~/.cdd/tools/cdd-worktree.sh update`. Nothing checks for updates in the background, but when a project's commands need a helper feature your install lacks, `cdd-worktree` says so in one line naming the update command.

   **Syncing a task across machines (optional, private repos only).** `git config cdd.syncTaskRef true` in this clone (or with `--global`) makes every task-state write push the task's handoff, plan file and state record to `refs/cdd/<branch>` on `origin`, so `cdd-worktree-resume` on another machine picks them up. It is off by default: anyone who can read the remote can read the ref. Refs already pushed stay until their task is cleaned up; `git ls-remote origin 'refs/cdd/*'` lists them.

2. **Fill in the project block of `scripts/install-deps.sh`, then run it.** Add one `"command|apt package|brew package|manual hint"` entry per tool the bound adapters need (`gh` for GitHub; `curl` for Jira or GitLab) and per tool of the project's own build and test toolchain. To also check tool versions or sync an environment, define the optional `project_check` and `project_install` in the block (the script's header says when each runs). Everything outside the block is CDD's: leave it, so a later `/cdd-retrofit` can carry CDD's changes into it. `scripts/install-deps.sh --check` only reports. (`/cdd-bootstrap` and `/cdd-retrofit` fill the block for you.)

3. **Fill in `CLAUDE.md`**: the one-paragraph description, the critical constraints, the build/test commands. Anything still wrapped in `<...>` is a stub waiting for you. Likewise fill in the project charter at `doc/knowledge_base/project-overview.md` — what the project is, its goals, what it does and explicitly does not do, its constraints and architecture intentions. (The Phase 1 bootstrap tasks also cover this; doing the thin version now is fine.)

4. **Look at the roadmap** in `doc/knowledge_base/roadmap.md`. The template ships Phase 1 pre-filled with the CDD bootstrap tasks (codebase survey, initial architecture and feature docs, CLAUDE.md stubs, the engineering-practices contract and its checker gate, roadmap fill) plus a suggested-infrastructure task list (CI, linting, tests, …) to slot into the real phases; the phases after Phase 1 are placeholders for the project's actual plan. You can write that plan by hand now, or let the Phase 1 "fill in this roadmap" task drive it through the workflow.

5. **Start the first task**: run `claude` from the project root and invoke `/cdd-next-step`. The per-repo handoff directory `~/.cdd/handoffs/<repo>/`, where `<repo>` is the main checkout's folder name, is created on demand. `cdd-worktree <branch>` then opens the task's worktree on `/cdd-plan`, which writes the plan file and stops; you open a fresh `claude` in that worktree and run `/cdd-implement` to build from it.

## Per-project customisation

A few things you'll want to add or change as the project takes shape:

- **The coding standard**, `doc/knowledge_base/coding-standard.md`. The template ships a starter covering names, comments, types and formatting; change what doesn't suit the project and add its language rules.
- **Decision records** as ADRs under `doc/architecture/adr/` as you make significant structural, design or tooling choices; `doc/index.md` says when to write a new one and when to amend.
- **Build and test commands** in `CLAUDE.md`'s Build & test only. Replace the `<build command>`-style placeholders with the actual commands; its check-runner line is the runner's one declaration, which CDD's commands read.
- **A project step for a CDD command** in `.cdd/extensions/<command>.md`, never in the shipped command file (`CLAUDE.md`'s Workflow section says how, and how to install a shared one with `cdd-extensions`).
- **Remote name**: the worktree helper assumes the remote is named `origin`. It takes the default branch from the code-host binding (`.cdd/code-host`) when one is bound and answers, else from `origin`'s HEAD (falling back to `main`), so repos whose default branch is `master` work unchanged; a differently-named remote requires editing the shared helper at `~/.cdd/tools/cdd-worktree.sh`.

## Required CLI tools

- **Required:** `git` (with worktree support), bash >= 4 (macOS ships 3.2: `brew install bash`), `jq`, and `claude` (Claude Code CLI). The bootstrap script and both helpers' install refuse to run without them, and each helper command stops when one is missing, naming it and how to install it.
- **Per adapter:** the tools your bound adapters (`.cdd/`) run on — `gh` for GitHub, `curl` for Jira or GitLab. Only the adapter that needs one stops without it. The worktree helpers reach PR state and issues only through those bindings; with none bound, those steps are skipped with one line.

`scripts/install-deps.sh` installs all of these, plus whatever its project block lists.
