# The shared shell helpers (`cdd-worktree`, `cdd-state`, `cdd-extensions`)

How the project-independent helpers — `tools/cdd-worktree.sh` (worktree lifecycle, process doc §2.8), `tools/cdd-state.sh` (per-task state record, process doc §2.13) and `tools/cdd-extensions.sh` (command extensions, process doc §2.19) — are installed, wired into shells, and kept compatible with every project from a single copy. The workflow-level contracts live in the process doc; this document carries the implementation mechanics. The scripts' own comments are the finest-grained reference.

## Install model

`cdd-worktree.sh` and `cdd-state.sh` are dual-mode: sourced, they define their shell functions; run directly with `install`, they set themselves up. `install` copies the script to a stable home under `~/.cdd/tools/` that does not depend on a live CDD checkout, appends a marker-guarded `source` line to `~/.bashrc` and `~/.zshrc`, and drops PATH shims into `~/.local/bin` (next section). The rc block is idempotent and self-repairing: re-running `install` re-enables a disabled block rather than skipping it because the marker is still present. One command installs everything: `cdd-worktree.sh install` runs `cdd-state.sh install` from beside it and copies `cdd-extensions.sh`, so it wires both rc blocks and drops all eight shims (issue #150). `cdd-extensions.sh` is a plain script, run and never sourced, because none of its commands changes the caller's directory: it has no rc block and no `install` of its own. `cdd-state.sh install` stays callable directly — it is what the installer calls — but is not a user entry point. `cdd-worktree.sh` needs bash >= 4 and refuses an older bash up front with one line: sourced, it returns before defining any function (so a dispatching shim reports the function missing); run as `install`, it exits before writing anything. `install-smoke-assert.sh` pins the guard's position on every host and its behaviour wherever a bash 3.2 exists (macOS CI). How the install stays current: [Staying current](#staying-current).

On a machine without the CDD repo checked out (a fresh clone of only a downstream project), the same one-time install is a single command — fetched to disk first, since `curl … | bash` can't work (the installer copies itself from its own file path, which a piped stdin does not provide):

```bash
curl -fsSL https://raw.githubusercontent.com/drabaioli/cdd/main/tools/cdd-worktree.sh \
  --create-dirs -o ~/.cdd/tools/cdd-worktree.sh \
  && bash ~/.cdd/tools/cdd-worktree.sh update
```

`update`, not `install`: a lone curled file has nothing beside it to install, and `install` never reaches the network ([ADR 0014](adr/0014-keep-the-install-current-by-syncing-on-pull.md)), so [`update`](#staying-current) — which counts a missing installed file as different — does the first install.

**The adapter library.** Run from a CDD checkout, `cdd-worktree.sh install` also copies every shipped capability adapter, `tools/adapters/<capability>/<backend>.sh`, to `~/.cdd/tools/adapters/<capability>/<backend>.sh`, executable — the library a project's committed `.cdd/<capability>` shim execs ([ADR 0011](adr/0011-bind-adapters-through-a-machine-global-library.md); binding shape in [Capability adapters](capability-adapters.md#installing-a-binding)). Newest wins: shipped files are overwritten and nothing is deleted. The library is **not** the machine rung `~/.cdd/adapters/<capability>`, so installing it binds no project. Running `install` from the installed copy has no sibling `adapters/` to copy from, so it leaves the library as it is. A lone copy that leaves `cdd-state.sh`, `cdd-extensions.sh` or the library missing prints one note naming what is missing and `update`.

`install` is also where one-shot migrations of the helpers' shared on-disk state live: when the layout the helpers depend on changes, the migration ships inside `install` and re-homes every project at once (the `~/.claude-handoffs/` → `~/.cdd/handoffs/` move is the precedent).

### Required tools

`git`, bash >= 4, `jq` and `claude` are required (process doc §2.18, [ADR 0019](adr/0019-declare-a-dependency-posture.md)). `cdd-worktree.sh` and `cdd-state.sh` carry one marker-fenced block — `cdd-require-hint` and `cdd-require <prog> <tool>...` — which checks each tool (`bash` meaning the bash on `PATH` reports major >= 4, since the shims run `#!/usr/bin/env bash`), prints one line per missing tool naming it and how to install it, and returns 4. `cdd-extensions.sh` sources it from the `cdd-state.sh` installed beside it. The block is duplicated byte-for-byte in both files rather than sourced from a third, because the helpers install and run independently; the function names are the same in both, so a shell that sources both keeps whichever came last, which is harmless only because the `posture` gate holds the two blocks identical.

It runs in two places. **At install**, `install` checks the whole set before writing anything, so a refused install leaves `HOME` untouched; the bootstrap script sources `cdd-state.sh` and runs the same check (after an inline bash >= 4 check, since sourcing needs it). **At runtime**, each public command checks the tools it uses before any side effect: `cdd-worktree <branch>` checks `git`, `jq` and its launcher (`claude` by default, a `--launch` command's first word otherwise, nothing under `--no-launch`; [Launch control](#launch-control---no-launch---launch)) before the branch and worktree exist; `done`, `list`, `gc` and `resume` check `git` and `jq`; `cdd-retrofit-at-stop` checks `git` and `claude`; `cdd-extensions` checks `bash`, `git` and `jq` (not `claude`, whose absence only means a package is not reviewed); `cdd-state` checks `jq` for every verb except `stages` (a capability probe that must answer anywhere), `install` (its own full check) and help. `sync` and `update` let the install's stderr (and the state install's inside it) through, so a refusal's reason reaches the user. `install-smoke-assert.sh` and `worktree-launch-assert.sh` pin both halves.

## PATH shims and the cwd constraint

The rc `source` line only reaches interactive shells (`~/.bashrc` returns early for non-interactive ones), so in a non-interactive shell — notably Claude Code's Bash tool — the functions are undefined and a bare command name would be "command not found". `install` therefore drops thin shims into `~/.local/bin`, of two kinds:

- **Dispatching shims** for the commands that change no cwd: `cdd-worktree-list`, `cdd-worktree-gc`, `cdd-retrofit-at-stop` and `cdd-state`. The shim sources the installed helper and dispatches to the function, so the command works in non-interactive shells too. It first checks that the helper file exists and then that sourcing it actually defined the function, failing with exit 127 and a reinstall hint if either is false — without those guards a missing or broken helper leaves the function undefined and the shim's own dispatch re-resolves through `PATH` to the shim, recursing without bound instead of erroring. The `cdd-state` shim is load-bearing for the workflow: the slash commands invoke `cdd-state set` from the non-interactive Bash tool, and without the shim every state write would silently no-op.
- **The `cdd-extensions` shim** runs the installed script with `exec bash`, after checking that it exists (exit 127 and a reinstall hint otherwise). It runs a file, not a function, so it cannot recurse.
- **Refuse-loudly shims** for the three commands that `cd` the caller's shell (`cdd-worktree`, `cdd-worktree-resume`, `cdd-worktree-done`). A shim runs in a subshell and cannot change its parent's cwd, so dispatching would strand the caller in the old directory while claiming success; the shim instead fails with an explanation to run the command as a sourced shell function.

## Staying current

The install is a copy, so a merged helper fix reaches nothing until something reinstalls it, and an open shell keeps its old functions even then. Three pieces close the gap ([ADR 0014](adr/0014-keep-the-install-current-by-syncing-on-pull.md)); none runs in the background, reaches the network unasked, or prints while the install is current.

**Sync hook.** Run from a CDD git checkout, `install` writes `post-merge` and `post-rewrite` hooks into the clone's shared hooks dir — between them, every `git pull`. Each hook calls the just-pulled checkout's own `tools/cdd-worktree.sh sync`, so the logic is always current, and always exits 0. `sync` acts only on the default branch (so `/cdd-merge-base` in a feature worktree never installs), and re-runs the install (the helpers and the library) when any shipped helper or adapter differs (`cmp`) from the install, printing one line. A hook the user wrote is left untouched; under `core.hooksPath` nothing is written; both say so. Hooks are replaced by rename, since the running hook may be the one being replaced. `cdd-worktree-done` pulls the default branch, so finishing a task updates the install.

**Self-reload.** Each sourced helper records its path and `cksum` when sourced. Every public command first checks it and, if the file changed, re-sources and re-dispatches in the same shell (so a `cd` still lands), silently. The sum is recorded before sourcing, so it cannot loop. PATH shims source fresh; zsh never reloads. Shells from before this mechanism need one restart.

**`update`.** `bash ~/.cdd/tools/cdd-worktree.sh update` serves a machine without a checkout, and is also its first install after a curl of the one script (saying "Installed" rather than "Updated"): it sparse-clones upstream `main`'s `tools/`, compares as `sync` does, and installs on any difference; an unreachable upstream is one line, exit 1, nothing changed. Since it overwrites the script bash is running, the dual-mode dispatch ends in an explicit `exit`. `cdd-state`'s unknown-verb and invalid-stage errors name `update`.

**Known limit.** The command whose own pull brings a fix (`cdd-worktree-done`) still runs the old code to the end; the next command runs the new.

The `toolchain-sync` gate (`scripts/toolchain-sync-assert.sh`) pins all of this offline. Gates that run `install` install from a copy of `tools/` outside any repo, so a check run never hooks the developer's checkout.

## The first prompt, its capability probe and the feature handshake

`cdd-worktree` is the one place where behaviour depends on the project's baseline: which prompt it hands the new session. It resolves that by **probing the ground truth** — whether the worktree it just created contains `.claude/commands/cdd-plan.md` — rather than by consulting a recorded version or marker, neither of which can be kept honest across a fleet. A retrofitted project is launched on `/cdd-plan`; one that is not gets the pre-split prose prompt naming the handoff's `## Implementation prompt` heading, which is why that heading is frozen. The `else` branch is `TRANSITIONAL(#181)` (process doc §2.20).

The probe covers only the helper-newer-than-project direction. The reverse, an older helper under a project whose commands rely on something it lacks, is caught by a **feature handshake** (ADR 0044). The project lists the helper feature names its commands need in `.claude/cdd-helper-needs`, template-shipped and CDD-managed, so it upgrades with the commands; the helper lists the names it has in `cdd-worktree-features`, one list for the whole install (a name may instead serve an outside consumer, like `done-json` and `retrofit-at-stop` for cdd-dash, and then no project lists it). `cdd-worktree-check-needs` compares them right after both `cdd-worktree` and `cdd-worktree-resume` enter the worktree, so it runs on both sides of the probe: a needed name the helper lacks prints one stderr line naming the missing names and `update`, and the command goes on; extra helper names, equal lists or no file print nothing, and stdout (the `--no-launch` lines) is untouched. A `cdd-worktree` older than the handshake reads nothing and cannot warn about its own age; that direction is closed instead by keeping the install current ([Staying current](#staying-current)). Pinned by `scripts/worktree-launch-assert.sh` (older, newer, equal, no file, and every template name being one the helper lists) and `scripts/worktree-resume-assert.sh`.

Inside the retrofitted branch the helper makes a second, independent decision: which **lane** the task takes. It reads `.lane` from the state record with the same `jq` idiom it already uses for `base_branch`, and launches `/cdd-small-change` only when the marker says `small` *and* `.claude/commands/cdd-small-change.md` exists in the worktree it just created. The two conditions are deliberately both required — the marker crosses machines on the task ref, so it can arrive in a project that does not ship the command. Every other outcome (no record, no marker, an unrecognised value, a helper predating this code) leaves the `/cdd-plan` default: a lost marker costs a window and can never skip a gate. `$handoff_dir` is absolute, so the read still resolves after the `cd` into the new worktree. Pinned by `scripts/worktree-launch-assert.sh` in all four directions.

## Launch control (`--no-launch`, `--launch`)

```
cdd-worktree <branch> [--no-launch | --launch <cmd>]
cdd-worktree-resume [<branch>] [--no-launch | --launch [<cmd>]]
```

With no flag nothing changes, and no config or env var is involved: `cdd-worktree` launches `claude` on the first prompt chosen above, and `cdd-worktree-resume` launches nothing (cdd-dash runs it bare and keeps an interactive shell in the worktree). Both commands parse through one function, `cdd-worktree-launch-opts`, which also keeps the option-shaped-argument guard.

**The default launcher stays shadowable.** It is the bare name `claude` expanded from a variable, so a shell function named `claude` still takes the launch; never `command claude`, `env claude` or an absolute path. cdd-dash's remote mode depends on this: it runs `cdd-worktree <branch>` under `claude() { command claude --remote-control <name> "$@"; }`. `scripts/worktree-launch-assert.sh` pins it with such a function, so breaking the coupling fails on CDD's side.

**The launcher runs without `CLAUDE_CODE_CHILD_SESSION`.** A parent Claude Code session passes that variable on, and a session started with it saves no transcript, so the task could not be resumed. Both helpers run the launcher (default or `--launch`) in a subshell that unsets it: the caller's shell keeps it and the name stays shadowable. Pinned by `worktree-launch-assert.sh` and `worktree-resume-assert.sh`.

**`--launch <cmd>`** runs `<cmd>` in place of `claude` with exactly the arguments `claude` would get (a wrapper, a pinned binary, `claude --remote-control <name>`). The value is split on whitespace with no quoting, so an argument that contains a space needs a wrapper script or shell function. On resume, a bare `--launch` means `claude`, and `--launch` takes the next argument unless it looks like an option, so the branch comes before it. Resume launches `<cmd> <next>` when the next command is unique (`/cdd-small-change` for a small task at `scoped`, `/cdd-implement` at `plan_written`), otherwise `<cmd>` with no prompt, still printing the review-side options.

**`--no-launch`** creates the worktree, `cd`s into it and launches nothing; stdout ends with exactly two lines, for a coordinator driving sessions through the Agent SDK or a human opening the worktree in an IDE:

```
worktree: <absolute worktree path>
next: <command>
```

`next:` stands alone when there is no single next command: resume on the review side, and the pre-split prompt (`TRANSITIONAL(#181)`; with `--launch` that path passes `<cmd>` the same pre-split arguments).

**Tool check.** The launcher is checked before any branch or worktree exists: `claude` through `cdd-require`, any other command's first word with `command -v` (a shell function counts), a miss exiting 4 with one line naming it. `--no-launch` needs no `claude`. Both flags together, or `cdd-worktree`'s `--launch` without a command, exit 2. Resume's early return for a branch already checked out is unchanged: it launches nothing and prints no fixed lines. Pinned by `worktree-launch-assert.sh` and `worktree-resume-assert.sh`.

## Runtime derivation

Nothing project-specific is configured or copied per project: the repo name (the handoff-directory namespace) is derived from the worktree's git common directory, and the default branch from the code-host adapter's `default-branch` when one serves (see [Code-host resolution](#code-host-resolution)), else from `origin`'s HEAD (`git symbolic-ref refs/remotes/origin/HEAD`), falling back to `main`. The remote is assumed to be named `origin`; that assumption is documented in `template/BOOTSTRAP.md`.

The default branch is the *fallback* base for a task, not always its actual base. Each task records its own base branch (§ below); `cdd-worktree` cuts the new branch from that base and the resume-side commands target it, both falling back to the runtime-derived default branch when a task recorded none. A project-wide base-branch config was rejected: the base is per-task, not per-project — gitflow projects cut a release branch from `develop` while daily work also branches off `develop`, and stacked branches make each part's base its own parent. Recording it per task covers all of those with zero new configuration; a single project-wide setting covers none of them.

## State-record writes (`cdd-state`)

Every write is atomic — rendered to a temp file in the destination directory, then `mv`'d into place — so a crashed or concurrent write cannot leave a truncated record. The session chain's ids come from `CLAUDE_CODE_SESSION_ID`: an entry is appended only when the variable is non-empty and differs from the last entry's id (deduping repeated writes within one session); when it is unset (older Claude Code), the entry is omitted rather than guessed. Each entry also carries `dir`, the worktree root the session ran in (`git rev-parse --show-toplevel`) — the natural `cd` target before `claude --resume`. Seeding records the handoff session (`/cdd-next-step`, on the main worktree) as the first entry so it is resumable too, then `set` appends each in-worktree session thereafter. The helper is advisory about the record, not about its tools: an absent record is a no-op rather than a failure (writers never fabricate a record; only a task's creator seeds one — `/cdd-next-step`, or `/cdd-retrofit` for its own branch), while a missing `jq` stops ([Required tools](#required-tools)).

`/cdd-retrofit` seeds from a CDD-repo session for a branch in *another* repo. It needs no helper change: `cdd-state` derives the repo and the branch from its working directory, so the command runs `seed` and `set implementation_done` in a subshell `cd`'d into the retrofit worktree, which lands the record under the target's handoff directory and, when the target's clone has the sync on, pushes the task ref to its `origin`. It blanks `CLAUDE_CODE_SESSION_ID` for both calls: the session ran in the CDD repo, so an entry with `dir` set to the worktree would point `claude --resume` at the wrong directory, and an empty `sessions` list is the honest record. It probes with `cdd-state stages` (answered only by a helper that also knows `seed --base`) and skips with one line on an older one.

`seed` also records the task's base branch when passed `--base <branch>` (`/cdd-next-step` supplies the branch it is standing on); without the flag the field is `null`. It is set once at seed and never mutated: `set` rewrites only `stage`/`pr`/`sessions`, so `base_branch` rides through every later write untouched (`jq` passes unreferenced fields through), and the whole-record materialize on resume carries it to other machines for free. A read accessor, `cdd-state get <field>`, prints `.<field>` from the cwd-derived record (empty on an absent record or an absent/`null` field) — the resume-side commands read `base_branch` through it. An **array** field prints one element per line, so a prompt can loop over `issue_refs` without reaching for `jq` itself; a scalar prints exactly as before.

`cdd-state list --json` prints every task record on the machine, any repo, as `{schema_version, tasks}`: each task is `{repo, branch, record}`, or `{repo, branch, error}` with `unparseable` or `unsupported_schema_version` for a record it cannot read, which stays listed. It is read-only (no write, no ref push, no marker) and needs no git repo; an older helper exits 2. Pinned by `scripts/state-list-assert.sh`.

`cdd-state lane <branch> <small|standard>` records the task's lane the same way — written once by `/cdd-next-step` immediately after `seed`, never mutated, and passed through untouched by every later `set`. It takes the branch positionally because that session runs on the default branch while the record belongs to the task branch, and it appends no session entry (it is the same session that just seeded). `standard` is written as `null`, so absent and standard are one state. It is a **separate subcommand rather than a flag on `seed`** on a failure-isolation argument: `seed`'s flag-parse loop returns before it writes, so a `--lane` an older helper did not recognise would take the whole record down with it — base branch included. As its own call it fails alone, and the task quietly runs the standard lane.

`cdd-state issue-refs <branch> <ref>...` records the issue reference(s) an issue-driven task was sourced from, as a JSON array of strings under `issue_refs`. The branch is positional for the same reason `lane`'s is — `/cdd-next-step` writes it while standing on the default branch — and it is its own subcommand for the same failure-isolation reason: an older helper fails this one call and keeps the seeded record, and the task then has no recorded refs, so no close lines. It appends no session entry and writes no per-repo marker, and it refuses an option-shaped branch or ref, and an empty ref list, with exit 2 and no write. Where `lane` and `base_branch` are write-once, this field is **amendable**: each call replaces the whole list, so a task that grows a second issue re-runs the verb with the full set rather than needing an "add" verb. The refs are passed through verbatim — normalizing one is the tracker adapter's job (§2.16) — and `jq --args` puts them into the array without quoting games. `/cdd-pre-pr` reads them back through `cdd-state get issue_refs`.

`cdd-state partial-refs [<ref>...]` marks which of those refs the PR does only part of, under `partial_refs` ([ADR 0024](adr/0024-leave-a-partially-done-issue-open.md)). It is CDD's own field, so it gets its own verb rather than `set-field`, whose `x-` guard it would fail. The record is cwd-derived, with no branch argument, because its one writer, `/cdd-pre-pr`, runs in the feature worktree. Like `issue-refs` it is amendable — each call replaces the whole list — but zero refs is valid and writes `[]`, clearing an earlier mark. A ref not already in `issue_refs` exits 2 naming it, with no write: a typo would otherwise leave the real issue unmarked, and it would close after the merge. It refuses an option-shaped ref, appends no session entry, writes no per-repo marker, never fabricates an absent record, and syncs to the task ref like every other write.

`cdd-state set-field <x-key> <json-value> [--branch <branch>]` writes one **extension field** (process doc §2.13). The key must start with `x-` and anything else exits 2 without writing: that guard is not decoration, it is what stops the verb being a backdoor around `set`'s stage-enum validation (`set-field stage merged`), and CDD's own future fields get their own subcommand the way `lane` did, so nothing is lost by it. The value is JSON — object, array or scalar — validated *before* the file is touched, so an invalid one exits 2 with the record byte-identical; `null` is a legitimate value and lands as a present, null-valued field, since absent and null already mean different things here (`pr`, `lane`). Removing a field is deliberately not in scope. The branch defaults to the current worktree's (as `set` does) and `--branch` names another, for a caller standing on the default branch; it is a flag rather than a positional because the derived case is the common one. Like `lane` it appends no session entry and writes no per-repo marker — it annotates a task rather than advancing it — and like every other write it is atomic and syncs to the task ref. An absent record is not fabricated: it prints the advisory line and exits 0.

What makes the namespace usable is that no verb rewrites the record wholesale: `set`, `lane`, `issue-refs`, `partial-refs` and `set-field` each build a `jq` filter of field *assignments* over the existing file, so unknown top-level keys — an extension's, or a newer CDD's — ride through untouched, and `cdd-state get <field>` reads `.[$f]` generically, so reading one needs no code at all. That property is invisible until it breaks, so `scripts/state-extension-assert.sh` pins it against behaviour rather than against the current filters: a refactor of any verb into a rebuild-from-scratch form fails the `state-extension` gate.

### Schema

`schema_version` lets consumers version their parser:

```json
{
  "schema_version": 1,
  "branch": "task_state_tracking",
  "stage": "plan_written",
  "pr": null,
  "base_branch": "develop",
  "lane": null,
  "issue_refs": ["97", "12"],
  "partial_refs": ["12"],
  "sessions": [ { "id": "<uuid>", "stage": "plan_written", "dir": "<worktree-root>" } ]
}
```

`base_branch`, `lane`, `issue_refs`, `partial_refs`, `sessions[].dir` and the `x-` keys are **additive and optional**: none is versioned by `schema_version`, so old and new records interoperate and adding one needs no bump.

`pr` is the integer PR number once a PR exists, else `null`. `base_branch` is the branch the task was cut from and merges back into, recorded once at seed and immutable thereafter; `null` (or absent, on records predating the field) means "no base recorded", and consumers fall back to the runtime-derived default branch. `lane` is `"small"` on the small-change lane and `null` (or absent, on records predating the field) on the standard one; an unrecognised value is read as the standard lane. `issue_refs` is the list of tracker references an issue-driven task was sourced from, as the tracker reports them; absent (the usual case) means none were recorded, and `/cdd-pre-pr` then emits no close lines — nothing else carries a reference. It and `partial_refs` are the fields of CDD's own that are amendable after seed. `partial_refs` is a subset of `issue_refs` naming the refs the PR only partly does, which stay open after the merge; absent means none, and `/cdd-pre-pr` rewrites it whole each time it judges. Top-level keys prefixed `x-` are the **extension namespace** (process doc §2.13): written by `cdd-state set-field`, never read by CDD itself. `sessions` is append-only; the last element is the most recent session, and a consumer derives the resume command as `claude --resume <id>`, run from `dir`; a consumer that finds `dir` absent falls back to the branch's known worktree path.

`stage` is an open enum in one direction only. A new value is additive for a writer, since nothing that never writes it changes behaviour, but it breaks a reader that validates against a closed set, which may reject the whole record over the one field. So a consumer tolerates an unknown stage and falls back to inferring. A new stage is added as a plain enum value, never by bumping `schema_version`: consumers pin the version, so a mismatch invalidates every record on the machine instead of one field of one record.

### Per-repo marker (`repo.json`)

Everything else in `~/.cdd/handoffs/<repo>/` is task-scoped: handoffs and state records are named after a branch and reaped when that task merges (`cdd-worktree-done`, `cdd-worktree-gc`). So a repo whose tasks have all landed leaves an *empty* directory, and nothing on disk still says where that repo is checked out. `repo.json` is the one artifact in there that is not task-scoped:

```json
{
  "schema_version": 1,
  "name": "cdd",
  "path": "/home/you/Code/cdd"
}
```

`path` is the repo's **main worktree** — `dirname` of `git rev-parse --path-format=absolute --git-common-dir`, deliberately *not* `--show-toplevel`, which names the *feature* worktree whenever a task session is the one writing (the common case: every `cdd-state set` after `seed` runs from a worktree). `name` is that path's basename, i.e. the same repo name that namespaces the directory. `schema_version` is versioned independently of the state record's: the two files carry unrelated shapes and can evolve apart.

**One writer, three callers.** `cdd-state-write-repo-marker` renders the JSON and writes it through the same atomic `cdd-state-write`. `cdd-state seed` and `cdd-state set` both call it — `set` *before* its absent-record return, so a repo whose records have all been reaped still gets one (the "writers never fabricate a record" rule is about the *task* record) — and `bootstrap-cdd-project.sh` calls it after `git init`, by sourcing its sibling `cdd-state.sh` (dual-mode: sourcing defines functions only) rather than duplicating the shape. Not in `--stage` mode: that path does no `git init` and its target is a staging dir, not a repo. Each write **overwrites unconditionally**, so the marker self-heals when a repo moves or is re-cloned — latest writer wins, like the task ref.

It is **advisory** like the rest of the helper: a failing `rev-parse`, an unwritable directory, or a failing `jq` render warns once and returns 0 (a missing `jq` never gets this far: both callers check the required tools first), so it can never fail the state write that called it (nor the `set -e` bootstrap that sources it).

**Machine-local by design.** The path is true only on the machine that wrote it, so the marker is never carried across machines: `cdd-state-push-ref` bundles `handoff.md`, `plan.md` and `state.json` and nothing else, so `refs/cdd/<branch>` excludes it by construction. Each machine writes its own on its first `cdd-state` call in that repo. It also survives GC by construction — the candidate set globs `*.md` ∪ `*.state.json` ∪ `refs/cdd/*`, and `repo.json` matches none (pinned by `scripts/gc-assert.sh`).

**Consumer rule.** Prefer a live resolution from `sessions[].dir` when one is available, and fall back to the marker; a marker can be stale (repo moved, never rewritten since), and a stale one must not outvote a directory a session is demonstrably using. The marker's value is the case where no record exists at all.

### Stages and writers

`stage` is a single enum (the record carries no separate status); each transition and its writer:

| `stage`               | written by                                          |
| --------------------- | --------------------------------------------------- |
| `scoped`              | `/cdd-next-step` — seeds the record and records itself as the first session `{id, stage: scoped, dir}` (empty `sessions` only when no session id is available); it runs on a different session, on the default branch. Also `/cdd-retrofit`, for its own branch, with `sessions` left empty (above) |
| `plan_written`        | `/cdd-plan` — after writing the plan file, on approval; this write is what carries it onto the task ref, when the sync is on |
| `implementation_done` | `/cdd-implement` — after its local commit; or `/cdd-small-change`, after its own, on the small-change lane; or `/cdd-retrofit`, right after seeding, once its commit has landed |
| `merged`              | `/cdd-merge-base` — after a successful merge         |
| `checks_passed`       | `/cdd-pre-pr` — after the checklist + reconciliation commit |
| `pr_open`             | `/cdd-pre-pr` — after opening the PR (also sets `pr`) |
| `addressed`           | `/cdd-process-pr` — after a review round (sets `pr`) |

The small-change lane never passes through `plan_written`: it writes no plan file, so there is no state to record. Nothing depends on the transition — every consumer compares stages by index, so a stage that was never written is simply one it never observes. Every stage is written by a command file; nothing rides on a standing instruction in the handoff any more. `/cdd-plan` writes once, not twice: approval and the plan file are a second apart with no gate between them, so a separate `plan_approved` would distinguish two states nothing acts on differently.

**The PR floor.** Once the record has a PR, `cdd-state set` never lowers the stage below `pr_open` ([ADR 0017](adr/0017-hold-stage-at-pr-open-once-a-pr-exists.md), which also records why the write is held rather than raised or rejected). A requested stage below it — `/cdd-pre-pr` re-run after a review round writing `checks_passed`, `/cdd-merge-base` after the PR is up writing `merged`, a late `implementation_done` — is **held**: `.stage` keeps its current value, the helper prints one line instead of the usual `-> <stage>` (`State: <branch>.state.json stays addressed (PR #42 open; checks_passed not recorded as stage)`), and the ref still syncs. The session entry is appended as usual, with the **requested** stage: `sessions[].stage` records what each session ran, while `.stage` records the furthest point the task has reached. `--pr` in the same call is applied first, so it counts toward the floor. With no PR on the record there is no floor: `merged` after `checks_passed` (the checks must run again) and a re-plan back to `plan_written` still write. Order is taken from `cdd-state stages`, compared in shell so jq only sees a boolean. Pinned by the `state-stage` gate (`scripts/state-stage-assert.sh`). A PR opened by hand and never recorded gives no floor.

## Resume discovery (`cdd-worktree-resume`)

The closing "Next:" line branches on the resumed task's **lane first, then its `stage`**. A small-change task that has not been built yet sits at `scoped`, which is not `plan_written` and would otherwise fall through to "open a PR" on a branch with no work in it; so `lane == small` plus `stage == scoped` plus the command file present sends it to `/cdd-small-change`. Otherwise a task parked at `plan_written` has an approved plan on disk and no code, so it is sent to `/cdd-implement`; anything else gets the review-side commands — including a small-change task that is already built, and one that took the off-ramp into `/cdd-plan`, which is at `plan_written` and falls through correctly. The stage is read straight from the materialized record with `jq` rather than through `cdd-state`, keeping the two separately-installed helpers independent at runtime — the same derivation `cdd-worktree` already does for `base_branch`. `--no-launch` and `--launch` act on that next command ([Launch control](#launch-control---no-launch---launch)).

The no-argument discovery mode fetches with `--prune`, so remote-tracking refs for branches deleted on the remote (as GitHub does when a PR merges) drop out before the listing. What remains — the default branch plus the feature branches still live on the remote, minus those already checked out locally — is exactly the resumable set, whether or not a branch has a PR yet.

## Task-ref sync (`refs/cdd/<branch>`)

The handoff (`<branch>.md`), the plan file (`<branch>.plan.md`) and the state record (`<branch>.state.json`) are out-of-tree, per-user files that would otherwise stay on the machine that created them. To carry them to a machine that resumes the task, `cdd-state` pushes them to a per-task ref and `cdd-worktree-resume` fetches and materializes them. The push is opt-in ([ADR 0022](adr/0022-make-task-ref-sync-opt-in.md)). The whole path is advisory: every step is best-effort and any failure (no `origin`, offline, no ref on the remote) warns and continues — a resume with no ref behaves exactly as it did before the sync existed.

**Opt-in.** `cdd-state-push-ref` reads `git config --bool cdd.syncTaskRef` before it hashes anything, so an off sync writes no objects and pushes nothing. Exit 1 (unset) or `false` returns silently; only `true` proceeds; any other failure (a non-boolean value exits 128) prints one warning line and pushes nothing. The read is `|| rc=$?`, so a `set -e` caller survives it. Any config scope counts, including `GIT_CONFIG_COUNT`, which is how install-smoke turns it on. Why: [ADR 0022](adr/0022-make-task-ref-sync-opt-in.md).

**Ref layout.** One ref per task at `refs/cdd/<branch>` on `origin`. The three files are bundled into a git *tree* under stable in-tree names — `handoff.md`, `plan.md` and `state.json`, decoupled from the branch-named on-disk files — and the tree is wrapped in a **parentless (orphan) commit** that the ref points at. This is the side-ref-of-commits pattern git uses for `refs/stash` and `refs/notes/*`; a commit (rather than a bare tree/blob ref) is chosen because commits are push/fetch's native case and avoid cross-version transport surprises, and the commit can carry a message. `git notes` was rejected because it anchors metadata to a commit and so must chase the moving branch tip; the branch-keyed ref does not.

**Push (in `cdd-state`, on every record write: `seed`, `lane`, `issue-refs`, `partial-refs`, `set`, `set-field`).** The state helper is the transition funnel, so folding the push in there means no slash command has to remember it and it cannot drift. It runs past `cdd-state`'s required-tools check, so `jq` is always there. The ref is built with plumbing only — `git hash-object -w` each file that exists, `git mktree`, `git commit-tree` — so it never touches the index or working tree of the live worktree. The state blob drops each session's local path: `jq 'del(.sessions[]?.dir)'` is captured into a variable and then fed to `git hash-object -w --stdin`, never piped directly, since a failed filter must skip the sync rather than hash empty input. The commit uses a fixed `cdd`/`cdd@local` author+committer identity, so it neither depends on nor fails from an unset user git identity. The push is a force-push (`git push --force origin <commit>:refs/cdd/<branch>`): the metadata is advisory, latest-wins, so whichever machine last advanced the task holds the truth. A fresh orphan commit per push is fine precisely because of the force-push — the commit SHA is never load-bearing (the round-trip smoke asserts on file contents, not hashes). `seed` is what first lands the immutable handoff `.md`; each `set` refreshes the `.json`. The plan file is written after seed, by `/cdd-plan` on approval, so the `set plan_written` that follows it is the push that first carries it — which is why `cdd-state-push-ref` derives the plan path from the handoff path rather than taking a third argument: both call sites stay two-argument and cannot forget it.

**Fetch + materialize (in `cdd-worktree-resume`, before it finishes).** After the worktree is created, it fetches `refs/cdd/<branch>` (leaving the commit at `FETCH_HEAD`) and, if present, extracts the three blobs into `~/.cdd/handoffs/<repo>/` (a record taken from the ref has no `sessions[].dir`). Extraction streams `git show FETCH_HEAD:<name>` straight to a temp file then `mv`s it into place, so bytes are preserved exactly (no command-substitution newline mangling) and the write is atomic. The three files reconcile differently:

- **Handoff `.md`** is immutable after seed, so it is materialized only when absent locally — a present local handoff is never clobbered.
- **State `.json`** follows **most-advanced-stage wins**: the `.stage` of the ref's record and the local record are mapped to their index in the lifecycle enum (least → most advanced), and the ref overwrites local only when it is strictly further along; otherwise local is kept. That is sound only with the [PR floor](#stages-and-writers) in place ([ADR 0017](adr/0017-hold-stage-at-pr-open-once-a-pr-exists.md)). Absent local → take the ref; absent ref blob → keep local; unparseable stage → treated as least advanced.
- **Plan `.md`** is **mutable** — the human may edit it before implementing — so neither of the other two rules fits. It travels *with* the state record instead: taken when absent locally, or when the ref's record won the stage comparison; kept otherwise. Plan and record therefore never disagree about which machine's version of the task is current.

The enum order is mirrored in `cdd-worktree.sh` (`cdd-worktree-stage-index`) with `cdd-state.sh`'s `cdd-state-stages` as the source of truth — a small, deliberate duplication because the two helpers are separate self-installing files.

**Cleanup (in `cdd-worktree-done`).** When `done` deletes the branch, it also best-effort deletes `refs/cdd/<branch>` on `origin` (`git push origin --delete`), so the namespace does not accumulate. That delete, like gc's enumeration and delete, runs whatever the setting: it is how refs pushed before the opt-in, or while it was on, are still reaped; any others can be listed with `git ls-remote origin 'refs/cdd/*'`. Like everything else here, a failed delete warns and never blocks the teardown. The post-merge issue close comes first ([below](#tracker-resolution-the-post-merge-issue-close)): the ref and the state record are the only carriers of the task's issue refs, so a close that fails keeps both for gc to retry.

## Reading the handoff directory (`cdd-worktree-handoff-branches`)

Every task artifact in `~/.cdd/handoffs/<repo>/` is a flat, branch-named sibling: `<branch>.md`, `<branch>.plan.md`, `<branch>.state.json` (plus `repo.json`, which is not task-scoped). The plan's extension is `.md`, the same as the handoff's, so a bare `*.md` glob matches both and `basename "$f" .md` would yield a phantom task named `<branch>.plan`. `.state.json` never had this problem: its extension differs.

`cdd-worktree-handoff-branches` is the **one place** that reads the directory: it globs `*.md`, skips the branch-named sidecars, and prints one task branch per line. `cdd-worktree-list` and `cdd-worktree-gc` both go through it rather than each carrying its own filter, so a future sidecar of the same shape is one line here and nothing anywhere else. (`cdd-worktree-gc` still globs `*.state.json` separately, to catch a task whose handoff is already gone.) The named exception is `/cdd-next-step`'s scan for already-scoped tasks, which is a prompt rather than shell and carries the same filter in prose. `scripts/gc-assert.sh` pins the property from the outside — a plan file present, and the listing still shows exactly one row.

## Teardown (`cdd-worktree-done`)

`done` deletes things — a worktree directory, possibly with `sudo`, and a branch, possibly with `-D` — so each step is narrowed to the case it is for, and anything else stops it with nothing deleted.

**Order.** Every adapter call — `pr-merged` and the issue close — happens before the worktree is removed, because the adapters may be bound inside it (a relative `.cdd/` symlink into its own `tools/` dies with it). So `done` decides the branch's fate and closes the issues first, then removes the worktree, deletes the branch and reaps; an abort at the prompt leaves everything in place. A removal that fails after a close leaves the issues closed; a re-run finds them already closed.

**Removal.** The target is the worktree's top level (`git rev-parse --show-toplevel`), not `$PWD`: run from a subdirectory, `$PWD` would name only that subdirectory. Before anything moves, `git status --porcelain --ignore-submodules=none` must be empty — untracked files count, and so does dirt inside a submodule whatever its `ignore=` says (git's own cleanliness flags) — and a refusal lists the first ten offending paths. Next, any submodule clone (nested too, and one a `deinit` left in the worktree's `modules/`) holding a commit — on a ref or only in a reflog — that no remote branch or tag has stops the command, naming it, since the worktree's submodule clones are deleted with it; the check is offline (against the last fetch) and may stop on an amended or rebased-away commit. The removal itself runs under `LC_ALL=C`, because git's and strerror's messages are localized and the next step reads them. Git refuses any worktree with a populated submodule, so on that refusal both checks run again — the pull and the branch prompt lie between them and the removal — and the removal is retried once with `--force`, which skips only that and git's cleanliness check and still refuses a locked worktree ([ADR 0042](adr/0042-remove-submodule-worktrees-with-a-guarded-force-retry.md)). **Only a permission error** ("Permission denied", "Operation not permitted" — root-owned build output, which git deletes as ignored files) offers the `sudo rm -rf` + `git worktree prune` fallback, behind a `[y/N]`; git has already dropped the worktree's admin entry by then, so the prune completes it. Any other failure — a locked worktree, a path git says is not a working tree — prints git's message and returns 1 with nothing deleted.

**Branch resolution.** Merged by ancestry → `git branch -d`. Otherwise `-D` needs a merged PR the code host confirms is **this branch's**: `cdd-worktree-merged-pr` is given the local tip and checks it against `pr-merged`'s `head_sha`, because a reused branch name's old merged PR also reads as merged by name. The head **contains** the tip — is it, or descends from it, so the PR merged every local commit (`cdd-worktree-tip-in-head`, which fetches a head not present locally, best-effort) — → force-deleted; a branch merely behind its PR (commits pushed from another machine, one made in the web UI) is still this branch's. Otherwise → the keep/delete/abort prompt, and no issue is closed even if the human deletes (the merged PR is not this task's). Absent (an adapter that does not report it) → the prompt too, and a task with issue refs keeps its record for `gc`, as when the code host could not answer. The same comparison runs on the ancestry path for a task with issue refs, deciding only whether its issues close.

**Unattended** ([ADR 0046](adr/0046-run-worktree-done-unattended.md)). `cdd-worktree-done [--non-interactive] [--json]`: `--non-interactive` never prompts and never runs `sudo`; `--json` implies it, prints exactly one JSON object on stdout and sends all other text to stderr. The caller must source the helper: the PATH shim still refuses, in text only, with exit 1. Without `--json`, a run that did not finish ends with the stderr line `cdd-worktree-done: <outcome> (<reason>)`. Git and ssh prompts and the pager are off for the run.

- `done` (exit 0): the worktree and branch are gone, and so are the task files unless `left_for_gc` is true.
- `refused`: stopped before the first issue close or deletion. A refusal after the pull (`not_merged`, `pr_unconfirmed`, `pr_mismatch`, `pull_failed`) leaves the calling shell in the main worktree, so a re-run must `cd` back.
- `failed`: stopped after that point; the JSON says what was already closed or removed.

```json
{
  "schema_version": 1,
  "outcome": "failed",
  "reason": "permission_denied",
  "branch": "my_task",
  "pr": {"ref": "7", "url": "https://…"},
  "artifacts": {"worktree": "partial", "branch": "kept", "handoff": "kept",
                "plan": "absent", "state": "kept", "task_ref": "not_removed"},
  "issues": {"closed": ["#5"], "not_closed": ["#6"], "left_for_gc": false}
}
```

| Reason                   | Outcome            | Exit | When                                                        |
| ------------------------ | ------------------ | ---- | ----------------------------------------------------------- |
| `usage`                  | refused            | 2    | an unknown argument (a usage error without the flags too)   |
| `missing_tool`           | refused            | 4    | `git` or `jq` is not installed                              |
| `adapter_broken`         | refused            | 1    | the code-host or tracker adapter is installed but unusable  |
| `wrong_branch`           | refused            | 1    | on the default branch, detached, or not in a repo           |
| `unsafe_worktree`        | refused or failed  | 1    | uncommitted or untracked files, or submodule commits found nowhere else; `failed` when they appear during the run |
| `permission_denied`      | refused or failed  | 1    | files the user cannot delete; `failed` when only the removal finds them |
| `no_main_worktree`       | refused            | 1    | no worktree on the default branch, or it cannot be entered  |
| `pull_failed`            | refused            | 1    | `git pull --ff-only` failed                                 |
| `not_merged`             | refused            | 1    | the branch has no merged PR                                 |
| `pr_unconfirmed`         | refused            | 1    | the code host gave no answer, or no head commit to check    |
| `pr_mismatch`            | refused            | 1    | the merged PR is for other commits                          |
| `worktree_remove_failed` | failed             | 1    | git would not remove the worktree, e.g. it is locked        |
| `branch_delete_failed`   | failed             | 1    | the worktree is gone, but git would not delete the branch   |
| `task_files_kept`        | failed             | 1    | the worktree and branch are gone, but the handoff, plan or state record could not be deleted; delete it by hand |

- `reason` is null when done. `branch`, `pr`, `artifacts` and `issues` are all null when the run stopped before looking at the task (`usage`, `missing_tool`, `wrong_branch`, a broken code host).
- `pr` is null unless a merged PR was confirmed as this branch's, or the reason is `pr_unconfirmed` or `pr_mismatch` and the host named one. A branch merged by ancestry with no recorded issues is never looked up. `url` is null when the adapter reports none.
- `artifacts` compares what exists now with what existed at the start: `removed`, `kept`, or `absent` (never there). A `partial` worktree is one git no longer lists while its directory remains; delete the directory by hand. `task_ref` says whether the delete on `origin` succeeded: `not_removed` means it was not tried or failed, and `removed` can also mean the ref never existed, since a host may accept that delete. Telling them apart would cost a network call.
- `issues.not_closed` is every other recorded issue, partial ones included; both lists are empty when the run stopped before reading them. `left_for_gc` is true when a close must be retried, so the handoff, plan, state record and task ref stay for `cdd-worktree-gc`.

The up-front permission check (`cdd-worktree-undeletable`) covers the worktree and its own git dir, where submodule clones live, and names any non-empty directory the user cannot read, write and enter. The report is built from what exists afterwards, not from tracking each deletion, so it stays true when `rm` is aliased to `rm -i`.

`scripts/worktree-done-assert.sh` (the `worktree-done` gate) pins both halves: a run from a subdirectory, an untracked file, the permission path through a logging `sudo` stub over a read-only ignored directory (skipped as root, which bypasses permissions), a locked worktree and a faked "not a working tree", a worktree with a submodule (dirty, holding an unpushed, orphaned or deinit'ed commit, a file written after the checks, locked, a permission error, and removed while holding a commit only a remote tag has), each branch outcome, a squash-merged branch with both adapters bound at the project rung inside the worktree, and, unattended, every reason code with the JSON it prints.

## Garbage collection (`cdd-worktree-gc`)

`cdd-worktree-done` is the primary reaper, but it only fires when a human runs it from the worktree, and its remote-ref delete is a single best-effort attempt. Three gaps leak artifacts: `done` is never run; its ref delete fails while offline and is never retried; or a task resumed on several machines leaves a materialized handoff/plan/state on each, while `done` (run on one machine) cleans only that one. `cdd-worktree-gc` is the periodic sweep that closes them.

**Reap predicate — merged PR only.** The tempting signal, "the branch no longer exists on `origin`", is wrong: a freshly scoped task has a handoff and a `refs/cdd/<branch>` ref *before* `cdd-worktree` ever creates the branch (`cdd-state seed` pushes the ref; the branch reaches `origin` only at first push), so it is byte-for-byte indistinguishable from a merged-and-branch-deleted task by ref or branch presence alone. The only trustworthy "done" signal is a **merged PR** — the same signal `cdd-worktree-done` trusts, asked of the code-host adapter's `pr-merged`. So GC reaps a task iff its PR state is `MERGED`; anything else (open PR, or no PR yet) is treated as in-flight or scoped and left untouched. This makes a code-host adapter a hard dependency for GC: with none installed, or one that does not support `pr-merged`, it cannot tell a finished task from a fresh one, so it reaps nothing and says so (one advisory line, exit 0).

**The head guard, partial by necessity.** When the branch still exists locally and `pr-merged` reports a `head_sha` that does not contain its tip (the same check as `done`'s), the name was reused and that merged PR is not this task's, so the task is kept (`keep <branch> (merged PR #N is for other commits than local <branch> …)`). With no local branch — a task only scoped, or one whose branch is already deleted — there is nothing to compare, and gc trusts the PR state as before; so does an adapter that omits `head_sha`. The remaining gap is a reused name whose new task is only scoped while an old PR of that name sits merged: gc reaps the new task's handoff. `scripts/gc-assert.sh` pins the guard.

**What it enumerates and removes.** Candidates are the union of local handoff/state basenames in `~/.cdd/handoffs/<repo>/` and the `refs/cdd/*` names from `git ls-remote origin` — so a machine that never held a task's files can still reap that task's leaked remote ref, and a machine holding orphaned local copies can reap them even after the ref is already gone. For each merged candidate it removes whichever of the four artifacts are present (local `<branch>.md`, `<branch>.plan.md`, `<branch>.state.json`, remote ref). It does not glob for plan files: a task with a plan always has a handoff, so the shared enumerator ([above](#reading-the-handoff-directory-cdd-worktree-handoff-branches)) already names it (both the reap and the no-phantom-row property are pinned by `scripts/gc-assert.sh`). It is **dry-run by default** — printing `reap … would remove …` / `keep …` lines — and only deletes under `--force`. Being conservative and idempotent, it is safe to run (or schedule) routinely.

**Closing the task's issues first.** Before reaping a merged task, gc closes the issue refs its state record lists — the backstop for the same close in `cdd-worktree-done`. It reads them from the local record, or, when only the remote ref exists, from `state.json` on `refs/cdd/<branch>` (a read-only fetch, so the dry run uses it too). The dry run appends `; would close <refs>` to the reap line and calls no tracker verb. Under `--force` a failed close keeps all four artifacts, so the next run retries. How the tracker is resolved and what each outcome prints is in [Tracker resolution](#tracker-resolution-the-post-merge-issue-close).

## Retrofitting at an upgrade stop (`cdd-retrofit-at-stop`)

`cdd-retrofit-at-stop <target>` opens `claude "/cdd-retrofit <target>"` in a detached CDD checkout at the oldest stop in `tools/upgrade-stops.txt` that the target's baseline is not past ([ADR 0048](adr/0048-publish-upgrade-stops-and-open-them-with-a-helper.md)). It runs from the CDD repo's main checkout and reads the stops from there, since `install` does not copy that file.

- **Baseline.** Read from the target as it is on disk, so pull a merged stop PR first or the target is sent through the stop again. A missing baseline, or one that is not a commit in this repo, exits 1; a target past every stop exits 0. Both print one line and create nothing.
- **Checkout.** A detached worktree exactly at the stop is reused, wherever it is; one with uncommitted changes (ignored files do not count) stops the command. Otherwise it creates `<main checkout>-stop-<sha7>` beside the main checkout; if that path is taken, git's own refusal stands.
- **Removal.** It prints the `git worktree remove` command before launching and never runs it.
- **Launch.** As for `cdd-worktree`: the name `claude` stays shadowable and `CLAUDE_CODE_CHILD_SESSION` is unset for it. There are no launch flags, and the caller's directory does not change.

Pinned by `scripts/retrofit-at-stop-assert.sh`.

## Command extensions (`cdd-extensions`)

`cdd-extensions` manages the extensions and packages of process doc §2.19; why it works this way: [ADR 0051](adr/0051-share-command-extensions-as-packages.md). Usage: `cdd-extensions --help`. Writing a package: [Extension packages](../features/extension-packages.md).

**Where things are.** Project extensions are in the repo, personal ones in the user's home:

| Path | What |
| ---- | ---- |
| `<repo>/.cdd/extensions/cdd-<command>.md` | the project's own extension file |
| `<repo>/.cdd/extensions/<name>/` | an imported package, committed |
| `<repo>/.cdd/extensions/order` | the order of the imported packages, edited by hand |
| `~/.cdd/extensions/packages/<name>/` | a downloaded package, its source in `.cdd-source` as one line, `<owner>/<repo>@<sha>`; not active by itself |
| `~/.cdd/extensions/added-rules` | the allow rules `cdd-extensions` added to the user's settings, one per line |
| `~/.cdd/extensions/global/` | what the user has on in every project |
| `~/.cdd/extensions/projects/<project>/` | what the user has on in one project |

`global/` and `projects/<project>/` each hold the user's hand-written `cdd-<command>.md` files, a relative link `<name>` per package switched on, and an optional `order` file. An `order` file has one name per line, with `#` comments. `projects/<project>/<name>.off` turns a global package off there. `<project>` is the main worktree's folder name, as for handoffs, so a project's worktrees share it, and so do two clones with the same folder name.

`<name>` is the repo's name without a leading `cdd-ext-`, and must match `^[a-z0-9][a-z0-9-]*$`. With no dot in it, it cannot clash with an extension or `.off` file; `order` is the one name reserved.

**Switches.** `enable` makes the link and clears the project's `.off` file; `disable` removes the link and, where the package is on globally, writes the `.off` file; a package off only because it was never on globally is switched on by a later `enable --global`. Only a link to the package of the same name counts as a switch. `remove` deletes the package with its links and `.off` files in every project. `add` clears them too before installing, so links left by a package deleted by hand never switch on a new one of that name.

**Fetch.** `add` and `update` make a full bare clone. A shallow fetch of the SHA would accept a fork's commit, `--filter` may fetch a missing commit on demand, and `--mirror` brings in `refs/pull/*`. The SHA must be a commit that `for-each-ref --contains` finds on a branch or tag.

**Checks.** From `ls-tree`: regular files only, names in `[A-Za-z0-9._/-]` with no `.`, `..`, `.git` or `.cdd-source` component, no two names equal ignoring case, at most 100 kB in all, and at least one `cdd-*.md` at the root. Files are read with `cat-file blob`, never `git archive`, whose attributes can hide or alter them. A file is text if `jq` reproduces it byte for byte. A `permissions` file may hold only rules of the form `Tool`, `Tool(specifier)` or `mcp__<server>__*`, and no hidden character. What is shown, and the review's output, passes through a filter that writes control, bidirectional, zero-width, blank and similar characters as `<U+...>`.

**Summary.** What a package says is indented, so it cannot pass for the script's own lines. The address search reads the raw files in the C locale, where a hidden character is a byte that is neither space nor punctuation, so one inside an address does not hide it. Addresses and hidden characters are always those of the whole new version, not of the diff. `v` at the question opens the full text in `$PAGER` (default `less`), or prints it where there is no terminal or pager.

**Review.** One `claude -p` call on Sonnet with the full text `v` shows (on `update`, the diff first) on stdin, run from an empty directory: `--tools ""` and `--disallowedTools "mcp__*"` leave it no tool, `--safe-mode` drops the user's own `CLAUDE.md`, hooks and plugins while keeping their login. Any failure, including a `claude` too old for these flags, prints `Not reviewed: <reason>`, points to the full text and goes on to the question. Only `y` or `yes` installs; end of input is a no.

**Install.** Everything is staged in `~/.cdd/extensions/packages/.tmp.*`, so installing is a rename and a refusal leaves nothing behind. An update renames the new version into place, so links stay valid.

**`files <command>`.** The query the commands run. It prints one `<project|personal> <absolute path>` line per file to follow and one `note <text>` line per problem, or nothing, with exit 0 either way. The order: the project's own file, its packages, the user's global file, their file for this project, their packages. A personal package is skipped where the project has a copy of the same name; `list` says so. A note reports a broken link, a folder or link that switches on no package, a folder whose name no package can have, or a `##` heading that is not a step title in the project's `.claude/commands/<command>.md`; titles compare without step numbers, and headings inside code blocks do not count.

**Order.** One function orders both kinds: listed names first, the rest in C-locale order, unknown names ignored. A project's `order` file replaces the user's global one.

**Allow rules.** `enable` offers the declared rules the user lacks; `update` offers those the old version did not declare, if the package is on anywhere. Rules compare as exact strings. They go in `permissions.allow` of `${CLAUDE_CONFIG_DIR:-~/.claude}/settings.json`, which is created if missing. The file is replaced by a rename, keeping its mode and a symlink to it; `jq` rewrites its layout with two-space indents, but not its content or key order.

`remove` and `update` take back every recorded rule that no folder in `packages/` declares. They look only in the current settings file, and the record does not say which file a rule went into: one that is not there is named, with the file, and its record dropped. When adding, the record is written before the settings, and restored if that write fails; when taking back, the settings come first. So an interruption can leave a record without its rule, never the reverse. Settings that are not valid JSON, have another shape or cannot be written are left alone: the command names the rules and the reason and exits 1, with the package still enabled, updated or removed. Running the same `remove` or `update` again finishes a take-back.

**Permissions.** The shipped `Read(~/.cdd/extensions/**)` covers a file reached through a link only when the link's target is also in there (tested on Claude Code 2.1.358), which `packages/` is.

Pinned by `scripts/ext-assert.sh`.

## Code-host resolution

The helpers' PR lookups and default-branch lookup go through a **code-host capability adapter**; the default branch falls back to git, and with no adapter installed the PR-dependent steps skip with one line ([ADR 0012](adr/0012-drop-the-builtin-gh-rung.md)). No helper calls `gh` for a code-host or tracker job. The contract, the ladder and its broken-adapter rule are in [Capability adapters](capability-adapters.md#resolution-the-broken-adapter-rule-and-the-announcement-rule) and [ADR 0010](adr/0010-code-host-rename-and-broken-adapter-rule.md); this is how `tools/cdd-worktree.sh` implements them.

**One capability-generic resolver.** `cdd-worktree-adapter <capability>` walks `<toplevel>/.cdd/<capability>` then `~/.cdd/adapters/<capability>` and takes the first path that **exists**. The project rung is found from `git rev-parse --show-toplevel` rather than `$PWD`, because `done` may run from a subdirectory of a feature worktree. It then validates what it found — executable, `describe` exits 0, parses, reports the requested `capability` and `contract` 1 — and returns **0** (valid; announced in one stderr line only when the machine rung served), **1** (nothing installed; silent — each caller prints what it skips through `cdd-worktree-no-adapter`) or **2** (installed but broken; after exactly one stderr line naming the path and why). When `describe` exits non-zero, the "why" appends the first line it printed on stderr, so a binding shim whose adapter library is missing gets its install command into that one line. It publishes the path and the `describe` JSON in `CDD_ADAPTER` / `CDD_ADAPTER_DESCRIBE`, which each top-level command declares `local`, so bash's dynamic scoping hands them to every function it calls — globals rather than stdout, because a command substitution's subshell could not also publish the describe. Nothing in it is code-host-specific: the post-merge issue close resolves `tracker` through it too, in a scope of its own (see [below](#tracker-resolution-the-post-merge-issue-close)).

**One call convention.** `cdd-worktree-adapter-call <verb> …` runs a verb on the resolved adapter, leaving stdout in `CDD_ADAPTER_OUT` and the first stderr line in `CDD_ADAPTER_ERR`. It returns 3, without running anything, for a verb absent from `describe.verbs`. Every call site reads the result the same way: 0 → parse; 3 → behave as when the backend has no answer (no PR, or git's default branch), silently; anything else → one warning line (`cdd-worktree-adapter-warn`), then the same "no answer". **Once an adapter resolved, `gh` is never consulted**, whatever the verb returns ([ADR 0010](adr/0010-code-host-rename-and-broken-adapter-rule.md)). Git's `origin/HEAD` stays the fallback for `default-branch` because git is the repository, not a lower backend rung.

**Each command resolves once, first.** That is what makes the announcement a single line and what makes "stop" happen before anything is touched. `cdd-worktree-default-branch --resolved` reuses the caller's resolution instead of resolving again; without the flag it resolves on its own (as `cdd-worktree` calls it, and only when the task recorded no base).

| Command                         | Verb used            | Broken adapter                                   |
| ------------------------------- | -------------------- | ------------------------------------------------ |
| `cdd-worktree`                  | `default-branch`     | returns 1 before cutting the branch (only reached when no base was recorded) |
| `cdd-worktree-done`             | `default-branch`, `pr-merged --base` (with the head check) | returns 1 before the `cd`, pull or worktree removal |
| `cdd-worktree-gc`               | `pr-merged`          | returns 1 before enumerating anything            |
| `cdd-worktree-resume`           | `default-branch`, `pr-for-branch` (picker) | returns 1 before fetching or creating a worktree |
| `cdd-worktree-list`             | `pr-for-branch`      | prints the line, lists every row with `-` for the PR |

`list` shows `#<ref> <STATE>` with the *normalized* state upcased, so its `*MERGED*` status test holds for any backend; a failing `pr-for-branch` is warned about once per listing, not once per row. GC treats an unsupported `pr-merged` like a missing adapter: nothing can be told apart, so nothing is reaped, and it says so and exits 0. If it turns unsupported only after earlier calls answered, the remaining tasks are kept with a warning instead, so a run that has already reaped still ends with its summary.

**Nothing installed.** `cdd-worktree-no-adapter <capability> [<skipped>]` prints `<capability>: no adapter installed; run /cdd-retrofit in this project to install one`, then what the caller skips, on stderr. `done` prints it once and skips merged-PR detection, so a branch git cannot prove merged falls to the keep/delete/abort prompt — never reaped silently — and a task with issue refs keeps its record; `gc` prints it and reaps nothing; `list` and `resume` print it once and show no PR column. `scripts/code-host-ladder-assert.sh` pins this and the rest: a working adapter at either rung (and the project rung winning), each way of being broken, an unsupported verb, and — through a `gh` stub that logs its calls — that `gh` is never reached, with or without an adapter.

## Tracker resolution: the post-merge issue close

Once a task's PR has merged, `cdd-worktree-done` (the primary path) and `cdd-worktree-gc` (the backstop) close the issue refs recorded on its state record (`issue_refs`, [§2.13 of the process doc](../knowledge_base/claude-driven-development.md)), except a partial one, through the tracker's `issue-transition <ref> closed`. Automatic, no flag, every backend — GitHub-on-GitHub included, where the PR's `Closes #NN` usually got there first and the call is a no-op.

- **Only a task with refs touches the tracker.** The refs are read first; a task with none never resolves the tracker, so its cleanup is exactly what it was, and a broken tracker adapter cannot block it.
- **Its own scope.** Both commands hold the code-host adapter in `CDD_ADAPTER*`, and gc keeps asking it `pr-merged` after a close, so `cdd-worktree-resolve-tracker` resolves in a local scope and copies the result into `CDD_TRACKER*`; `cdd-worktree-close-issues` shadows `CDD_ADAPTER` with the tracker so `cdd-worktree-adapter-call` works unchanged. Resolved at most once per run (gc: lazily, at the first merged task with refs), so the resolver's line is the one announcement.
- **Merged PR only.** `done` closes only when the code host confirms a merged PR. Git's ancestry is not enough — an abandoned zero-commit branch is an ancestor of the default branch too — so on that path a task with refs also asks the code host; "not merged" prints `Not closing <refs>: no merged PR`, and no answer keeps the record for gc. Choosing `[d]elete` on an unmerged branch never closes.
- **One line per ref**: `issue <ref>: closed`, `issue <ref>: already closed` (a success — the adapter's `changed: false`), or a warning. A failed close keeps the handoff, plan, state record and `refs/cdd/<branch>`, and says gc can retry. An adapter that does not declare `issue-transition` (or exits 3) skips the close in one line, and cleanup proceeds — a retry would never help.
- **No tracker adapter.** The close and the PR link are skipped with `tracker: no adapter installed; run /cdd-retrofit in this project to install one; not closing <refs>`. `done` then keeps the state record and `refs/cdd/<branch>` (missing is not broken, so it does not stop), and `gc` keeps the merged task rather than reaping it, so installing a tracker later lets the next `gc --force` close and reap. Nothing calls `gh`.
- **Linking the PR.** Each ref closed *now* (`changed: true`) then gets one comment, `Closed after PR #42 merged: <url>`, through the tracker's `issue-comment`, and the line `issue <ref>: linked PR #42`. An already-closed ref gets none, so a gc retry never comments twice. The PR's number and url come from the merge check each command already makes — `pr-merged`'s `ref`/`url`; with no url the comment names the PR by number alone, and with neither it is skipped. Best-effort: a failed comment is one warning, an adapter without `issue-comment` is said once per run and the rest skipped, and neither keeps the record — only a failed close does.
- **A partial ref** (in `partial_refs`) is never transitioned. It gets `issue <ref>: left open (partial)`, then — only on a run where no close failed, the run that lets the record be reaped, and only when the issue's comments (`issue-read`) do not already carry it, so no rerun comments twice (`issue <ref>: PR #42 already linked`; a failed read posts anyway) — the comment `Partly done by PR #42, merged: <url>. Left open for the rest.` and the linked line. gc's dry run adds `; would leave <refs> open`.

| Command             | Broken tracker adapter (only reached with refs)                 |
| ------------------- | --------------------------------------------------------------- |
| `cdd-worktree-done` | returns 1 before the `cd`, pull or worktree removal             |
| `cdd-worktree-gc`   | keeps each task with refs, saying why; reaps the rest           |

`scripts/issue-close-assert.sh` (the `issue-close` gate) pins all of it for both commands: no refs, a close, already closed, a failed close and its gc retry, the dry run, refs read from `refs/cdd`, the zero-commit branch, a broken or verb-less adapter, the once-per-run announcement, the PR link (posted only on refs closed now, a failed or unsupported comment, no second comment on a gc retry), a partial ref (left open, linked once, also across a gc retry or a rerun after the link was posted, read from `refs/cdd` too, and marked end to end by the real `cdd-state partial-refs`), and the GitHub adapter's own `issue-transition` and `issue-comment`.
