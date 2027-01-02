# CDD Engineering Practices

The engineering floor this repo — the CDD meta-project — commits to. CDD distinguishes three kinds of practice (process doc §2.12; why: ADR 0028):

- **Enforced** — gate(s) of `./scripts/ci.sh` hold it on every change. If an enforced practice is failing, `/cdd-pre-pr` or CI reports it and the change is not ready to merge.
- **Upheld** — held on every change by a named mechanism other than a runner gate, such as `/cdd-pre-pr`'s reconciliation.
- **Expected** — committed to but not yet mechanized here; tracked as a roadmap task until it becomes enforced or upheld.

An Enforced section carries a ``- Gates: `<gate>`, …`` line naming its gates as `./scripts/ci.sh list` registers them; only an Enforced section carries one. A section whose practices differ splits its marker into parts, its `Gates:` line backing the Enforced part(s). The `practices` gate checks this file. The template's duplicate-block row is dropped here: the deliberate copies (the template's mirrors of this repo's commands and scripts, held identical by the `drift` and `practices-contract` gates) would drown any real finding.

This repo is documentation and shell scripts: there is no compiled build, so "build" and "tests" take the shape of shell-syntax checks, the bootstrap smoke, and the command-drift check rather than a compiler and a unit-test runner. Every gate below runs from one command, `./scripts/ci.sh` — see `CLAUDE.md` → "Build & test".

## Documentation — Upheld (reconciliation); Enforced (roadmap length, transitional markers)

The process doc, template, architecture/feature docs, and roadmap are reconciled against the diff by `/cdd-pre-pr` (documentation reconciliation), and the two-layer consistency rule — process-doc-first, then template — is part of every change. A change isn't done until the docs match it. Roadmap items additionally obey a hard length cap, enforced as a gate rather than reconciled by judgement (see below, and ADR 0005). Every transitional piece carries a well-formed `TRANSITIONAL(#<issue>)` marker naming its removal issue (process doc §2.20).

- Gates: `roadmap-length`, `transitional`

## Tested behaviour — Enforced (the suites); Upheld (new behaviour ships with a test)

There is no unit-test suite; behaviour is exercised by integration-style smoke and consistency checks, all reachable from `./scripts/ci.sh`:

- `bash -n` over all shell scripts (syntax).
- `./scripts/portability-check.sh` — the host-tool portability sweep over the same scope as shellcheck: four rules, each banning a construct one sed/grep/awk family reads differently from another — `sed -i`, a backslash in a literal `awk -v` value, the GNU BRE escapes `\?` `\+` `\|` on a sed or grep line, and `grep -P`. Whole-line comments are ignored; a line that must keep a construct carries `# portability-ok: <reason>`. Line-based, so a flag on a continuation line or a value built from variables is not seen — the macOS CI job backs it up. Carries an inline self-check: each rule's broken example is run through the real scan path and must be reported, so a rule whose pattern rotted cannot report clean.
- `./scripts/command-drift-check.sh` — repo `.claude/commands/` vs the rendered template, plus the handoff-schema and worktree-helper assertions.
- `./scripts/prompt-seam-check.sh` — deterministic seam contracts between the repo's own prompts: `/cdd-*` references resolve to a command file, the issue refs `/cdd-next-step` records are read back and turned into close lines by `/cdd-pre-pr`, backticked file paths resolve, each command keeps its load-bearing headings (matched by title, so renumbering a step is a no-op), the gate count stated in prose matches `./scripts/ci.sh list`, every open row of the template's engineering-practices contract is named in `/cdd-bootstrap`'s engineering-floor question, every plan-file section `/cdd-plan` writes is still named by `/cdd-implement`, the small-change lane's routing marker is still written and still read on both routing paths, the lane's eligibility heuristic is stated verbatim everywhere it is applied, every shipped command asks `cdd-extensions files` for its extensions and falls back to its `.cdd/extensions/<command>.md`, and the four gate-running ones the check runner `CLAUDE.md` declares (with this repo's extension headings naming real steps), and the seam-check count restated in prose in four files matches `./scripts/prompt-seam-check.sh list`.
- `./scripts/posture-check.sh` — the dependency posture (process doc §2.18): every non-comment `command -v` under `tools/` carries a `# posture: required|per-adapter|silent-equivalent` tag; the required-tools blocks of `tools/cdd-state.sh` and `tools/cdd-worktree.sh` are identical; `scripts/install-deps.sh` equals `template/scripts/install-deps.sh` outside its project block. Carries an inline self-check fixture per rule, run through the real check functions.
- `./scripts/install-deps-assert.sh` — the optional `project_check` and `project_install` of `scripts/install-deps.sh`, with stubbed tools and nothing installed: neither defined changes nothing; the check runs once every tool is present, before and after an install; a failing check runs the install and checks again, never under `--check`; a check that still fails exits 1 without the success line. Runs the template's copy under `/bin/bash` (3.2 on macOS). Mutation-checked by hand when written: dropping either `project_ready` call, the `--check` test or the re-check each fails it.
- `./scripts/staging-check.sh` — no command or agent prompt, here or in `template/`, stages with `git add -A`, `--all` or `.` inside a fenced code block (process doc §2.11 rule 1: commit only what the session produced). Prose that warns against it passes; a line staging a tree the command just created carries `# stage-all-ok: <reason>`. Carries an inline self-check fixture run through the real scan path.
- `./scripts/practices-check.sh ./scripts/ci.sh` — every Enforced section of this file names, on its `Gates:` line, a gate `./scripts/ci.sh list` registers, no other section carries one, and no status marker is left a `<…>` placeholder (ADR 0028). Identical to the shipped `template/scripts/practices-check.sh` (ADR 0029). Carries an inline self-check (a fixture contract against a fixture registry).
- `./scripts/practices-check-assert.sh` — the shipped checker's own contract: no argument is a usage error, a failing or empty runner `list` and a missing contract fail, an unregistered gate is named, a valid runner passes, this repo's copy equals the template's, and a bootstrapped tree carries the checker, its skeleton contract failing as unresolved.
- `./scripts/test-guard-assert.sh` — the shipped test-guard hook (this repo's copy, held equal to the template's by `drift`), against a throwaway repo and HOME: an edit to an existing test asks the human, at any depth and through `NotebookEdit` too; a new test file (also in a directory not yet created), an existing non-test file, a path outside the repo, a placeholder-only or missing contract, and a test the plan's `## File map` names (alone or as `file:line`) pass silently; a test named only outside the file map still asks. Mutation-checked by hand when written: dropping the `HEAD` check or the file-map check, or widening the file-map scan to the whole plan, each fails it.
- `./scripts/pr-opener-guard-assert.sh` — the shipped subagent shell guard hook (this repo's copy, held equal to the template's by `drift`): another agent and the main session get no decision for any command; the `cdd-pr-opener` subagent is allowed git reads, the adapters' read verbs and `cdd-state get`, and denied a push, a state-record write, a PR, an issue comment, a removal, a ref rewrite, git's `--output` (quoted too), and any command chained, piped, redirected or substituted; the `cdd-reviewer` subagent is allowed `git diff`, `git grep` and `git show <rev>:<path>` only, denied `git log`, a commit `show`, `git grep`'s pager and the opener's denials. Mutation-checked by hand when written: dropping the metacharacter refusal or the `agent_type` check each fails it.
- `./scripts/roadmap-length-check.sh` — every item in all three roadmaps the repo ships (its own, the template's, the demo seed's), pending and completed alike, fits in 200 characters (why: ADR 0005). Carries an inline self-check (three fixtures either side of the cap, one multibyte).
- `./scripts/install-smoke-assert.sh` — the worktree/state helpers' `install` contract against a throwaway HOME: the copied helper, the marker-guarded rc block and its self-repair, the PATH shims (including the loud refusal the cwd-changing ones must give), the legacy handoff migration, the option-shaped-branch rejection in all three commands that take a branch positionally, the required-tools refusals (no `jq`: a state verb exits 4; no `claude` or no `jq`: both installs and the bootstrap script exit 4 and write nothing), and three properties of `cdd-state seed` — the recorded session, the synced `refs/cdd/<branch>` (with the sync turned on), and `repo.json` naming the MAIN worktree. Offline and side-effect-free: the ref push goes to a throwaway bare origin. Its shim probes run `bash --norc --noprofile </dev/null` and assert that a `cdd-*` name resolves to a file (why: `doc/architecture/overview.md`, "Isolating a shell").
- `./scripts/toolchain-sync-assert.sh` — keeping the install current (ADR 0014), offline: against a bare "upstream" and a clone of it, the sync hook `install` writes into a checkout reinstalls on a default-branch pull (merge, rebase, adapter-only) and stays silent on a feature branch, a non-helper change, or `commit --amend`; a foreign hook and `core.hooksPath` are left alone; a changed helper is re-sourced on the next call and an unchanged one is not; `update` against a `file://` stub; `cdd-state`'s loud errors name `update`. Mutation-checked by hand when written: dropping the dispatch's `exit`, the reload guard, the branch check, the `amend` skip or the `-ef` test each fails it.
- `./scripts/ext-assert.sh` — `cdd-extensions` (ADR 0051), offline, with GitHub redirected to local repos and a stub `claude`: `add` refuses moving refs, a commit on no branch or tag, and anything it could not show whole; the summary and findings print before the question, the full text after `v`, and nothing changes without a yes; the review call has no tools, and a failing or missing `claude` still asks; declared allow rules are added only after their own yes, and only those are taken back; `update`, the switches, `import`, both orders, and what `files` lists and reports.
- `./scripts/adapter-conformance-check.sh` — every shipped adapter, tracker and code-host (the gate runs it over every `tools/adapters/*/*.sh`), against the contract in `doc/architecture/capability-adapters.md`: `describe` is hermetic and contract-shaped, every verb it declares dispatches to a real implementation, an undeclared verb exits 3, a usage error exits 2, missing backend tooling or configuration exits 4 with an actionable line, and nothing secret-shaped is committed alongside it. Offline by construction — it runs the adapter with the environment scrubbed, under a scratch `PATH` holding stub backend tools (`gh`, `curl`) or none at all. Its verb probe is a floor: it proves dispatch *reaches* an implementation, not that the implementation is correct (limit and reasoning in `doc/architecture/capability-adapters.md`).
- `./scripts/adapter-conformance-assert.sh` — the conformance checker's own contract, by mutation: twenty-six broken copies of the five shipped adapters, one defect each, every one of which the checker must *fail* on and name — including a Jira one that exports fake credentials to prove the environment scrub is what keeps them out. Six controls (an unmutated copy of each of the five adapters passes; an adapter omitting the optional `create_target` passes) pin the other direction, and every mutation is verified to have actually changed the file. Why: `doc/architecture/overview.md`.
- End-to-end bootstrap smoke: `tools/bootstrap-cdd-project.sh` into a tmpdir + `scripts/template-smoke-assert.sh` (clean, link-valid tree) — in four shapes: plain, CamelCase dir, `--stage` render-only, and `--template-dir` snapshot.
- Demo seed-overlay smoke: `demo/setup.sh … --local-only`.
- `./scripts/ci-runner-assert.sh` — the check runner's own contract: registry and gate functions agree, an unknown gate is rejected, a missing tool fails its gate (naming it) while the other gates still run, no gate script carries a self-skip, the workflow delegates instead of holding its own gate list (one runner step; any other step install-only), it triggers on every PR, its matrix keeps both an Ubuntu and a macOS runner, the runner's bash >= 4 guard precedes its first bash-4 construct, and gates are isolated — a gate cannot leak a shell variable or a cd into a later one.
- `./scripts/prompt-seam-assert.sh` — the seam checker's own contract, by mutation: each of its 13 checks is required to *fail* on a tree where that one seam is broken, in a throwaway copy. Three controls (an unmutated copy passes; a whitelisted dangling reference is silenced; a renumbered heading still passes) keep the 13 checks honest, and a structural assertion pairs the registry with the check functions both ways. Why a guard needs mutation-testing: `doc/architecture/overview.md`.

- Gates: `syntax`, `drift`, `drift-contract`, `seams`, `seams-contract`, `roadmap-length`, `staging`, `install-deps`, `practices`, `practices-contract`, `test-guard`, `pr-opener-guard`, `install-smoke`, `toolchain-sync`, `worktree-resume`, `ref-sync`, `gc`, `worktree-launch`, `state-extension`, `state-stage`, `ext`, `adapter-conformance`, `adapter-conformance-contract`, `code-host-ladder`, `issue-close`, `worktree-done`, `adapter-bindings`, `bootstrap`, `bootstrap-camelcase`, `stage-render`, `snapshot-render`, `demo-seed`, `runner`

New behaviour in a script or the bootstrap path ships with the relevant smoke or assertion extended to cover it — upheld by `/cdd-pre-pr`'s test-coverage reconciliation.

## Continuous integration — Enforced

`.github/workflows/template-smoke.yml` runs `./scripts/ci.sh` on every PR, holding no gate list of its own, as two jobs on two tool families: `ubuntu-24.04` (GNU sed/grep, gawk) and `macos-15` (BSD sed/grep, BWK awk). Not fanned out: the whole run takes about half a minute. Mechanics in `doc/architecture/overview.md`.

- Gates: `runner`

## Lint & format — Enforced (lint); Expected (format)

- Lint: `shellcheck` over all repo shell scripts, as the runner's `shellcheck` gate.
- Format: no automated formatter for Markdown or shell is enforced yet. *Expected.*
- Gates: `shellcheck`

## Static analysis & security scanning — Enforced

`shellcheck` is the static analyser, as the runner's `shellcheck` gate (the lint gate above). No separate security scanner: the repo is shell with no package dependencies, and shellcheck already reports the quoting and word-splitting bugs that make shell injectable.

- Gates: `shellcheck`

## Test protection — Upheld (the test-guard hook)

An edit to an existing file under the paths below asks the human first unless the approved plan's `## File map` names it; behaviour as the template's row, why in ADR 0033. The asserts and checkers are this repo's tests, and a whitelist edit silences a check as surely as a test edit.

- Test paths: `scripts/*-assert.sh`, `scripts/*-check.sh`, `scripts/*-whitelist.txt`

## Mutation testing — Enforced (the guards' mutation harnesses)

The guards (checkers whose failure mode is a silent "clean") are mutation-tested on every change: each harness breaks one thing at a time in a throwaway copy and requires its checker to fail and name what it caught (why: `doc/architecture/overview.md`). The scope stops there. Some other asserts were mutation-checked by hand when written (noted on their lines under Tested behaviour), and no mutation tool runs over the shell scripts as a whole, since each mutant would rerun the sandboxed asserts.

- Gates: `seams-contract`, `drift-contract`, `adapter-conformance-contract`

## Dependency & toolchain hygiene — Enforced (dependency posture, host-tool portability); Expected (version pinning)

- Gates: `posture`, `portability`

Every external tool has exactly one posture (rule: process doc §2.18; reasoning: ADR 0019). This table is the per-tool assignment for this repo; tools are assumed present at whatever version the host has, not pinned. `scripts/install-deps.sh` installs all of them (`--check` only reports).

| Tool | Posture | Where | When missing |
| ---- | ------- | ----- | ------------ |
| `git`, bash >= 4, `claude`, `jq` | Required | `tools/` (helpers, bootstrap script) | install and the bootstrap script refuse, each helper command stops — exit 4, naming the tool and how to install it |
| POSIX awk, sed, grep; `cmp`, `cksum`, `mktemp` | Required, base system | everywhere | assumed, not checked: every supported OS ships them |
| `gh` | Per-adapter | the GitHub adapters | that adapter exits 4 |
| `curl` | Per-adapter | the Jira and GitLab adapters; the curl install forms | that adapter exits 4 |
| `shellcheck`, `tar` | CDD-repo development only | the gates | the gate fails, naming the tool |
| `rsync` | Silent equivalent | the bootstrap script's copy | falls back to `cp -a`, identical |
| `timeout` / `gtimeout` | Silent equivalent | one `install-smoke` bound | runs unbounded; the verdict is identical, and the CI job's timeout bounds a hang |

The `posture` gate holds every `command -v` under `tools/` to a declared posture. Real installs are tested by the install-deps script's own path-filtered workflow (`.github/workflows/install-deps.yml`, on fresh Ubuntu and macOS runners, only when the script changes), not by a runner gate — why in ADR 0019. Bash >= 4 means `mapfile` and `${var,,}`: Homebrew bash on macOS, which ships 3.2. The awk, sed and grep in play come in several families: gawk, mawk and BWK awk; GNU and BSD sed/grep.

Off-limits, because the families above disagree about them: `sed -i` (BSD takes the next argument as a backup suffix); backslash escapes in `awk -v` values (gawk and mawk escape-process them differently); GNU-only regex escapes (`\?` `\+` `\|` in a BRE); and GNU-only flags (`grep -P`, `date -d`, `stat -c`, `readlink -f`, `head -n -N`). The `portability` gate enforces the first three and `grep -P` mechanically; the other GNU-only flags are convention, backed by the macOS CI job — which is also the backstop for whatever a line-based sweep cannot see. *Enforced* for portability. Pinning tool versions is still *expected*.
