# Extension packages

## Summary

An extension adds steps to a shipped CDD command: a diagram when a plan is ready, say, or an alert on your phone. A package is one or more extension files in a GitHub repo, so that others can install them. This page is for whoever writes one; the rules are in the [process doc](../knowledge_base/claude-driven-development.md) §2.19.

`/cdd-quick-create`, run from the CDD repo, can write one for you: ask it to read this page first.

## File format

One Markdown file per command, named after it: `cdd-plan.md` adds to `/cdd-plan`. The seven commands that can be extended are `cdd-next-step`, `cdd-plan`, `cdd-implement`, `cdd-small-change`, `cdd-merge-base`, `cdd-pre-pr` and `cdd-process-pr`.

Each `##` heading is the exact title of the step it adds to, without its number; the titles are the `##` headings in `.claude/commands/<command>.md`. Under it, write the instruction for Claude:

```markdown
Sends the plan's summary to the user's phone.

## Print the bounded digest

After printing the digest, send its first paragraph to the user's phone with `my-notify`.
If `my-notify` is not installed, say so in one line and carry on.
```

Keep it short, because every line is added to the command's context. An extension file can point to other files in its folder, such as a template or a longer explanation, by relative path.

## Allow rules

If your steps run commands that Claude Code would ask about, list the allow rules they need in a file named `permissions` at the package's root, one per line. Blank lines and lines starting with `#` are ignored:

```
# sends the alert
Bash(my-notify *)
```

A rule is `Tool`, `Tool(specifier)` or `mcp__<server>__*`; any other form, or a hidden character (a Windows line ending is one), makes `add` refuse the package. Keep rules narrow: the review reports broad ones, such as `Bash(*)`, `Bash(python *)` or a command whose options can run other programs.

Installing adds no rule. `cdd-extensions enable` lists those the user lacks and asks whether to add them to their own settings, where they apply to every project. They can say no, so your steps must still work, or say what is missing, without them. An update asks about new rules, and a rule you drop is taken back. `import` only prints them, for the team to add to the project's `.claude/settings.json`.

## What an extension may do

- It only adds. It cannot remove, skip, reorder or weaken a step, or answer a question the command asks the human. Where it tries, the command wins and says so.
- A personal one acts only outside the project: the user's screen, phone or own tools, never the repo, the task's files or the PR. An extension that must change the repo works only as a project extension, so say so in the package's README.
- It runs in unattended sessions too, so it must not wait for an answer.
- A pass/fail check belongs in the project's check runner, not here.

## Testing it

1. Put the file in `~/.cdd/extensions/projects/<project>/`, where `<project>` is the folder name of the project's main checkout.
2. In that project, run `cdd-extensions files cdd-plan` (or your command). It prints a `personal` line for the file, and a `note` line for a heading that names no step.
3. Run the command itself in a fresh session.

To test it as a package, copy its files, not the whole clone, to `~/.cdd/extensions/packages/<name>/` and run `cdd-extensions enable <name>`, which also checks and offers the rules in `permissions`. Do not link to a folder elsewhere: the shipped settings pre-approve reading only inside `~/.cdd/extensions/`. Run `cdd-extensions remove <name>` before installing the published version.

## Publishing it

Push the files to a public GitHub repo, with the `cdd-<command>.md` files at its root. The package's name is the repo's name without a leading `cdd-ext-`, in lowercase letters, digits and `-`; `order` is reserved. Users install one commit, so give them its full SHA:

```bash
cdd-extensions add <owner>/<repo>@<commit>
```

Before agreeing, the user sees a summary: the commands and steps you add to, your files with their sizes, the allow rules, and any outside address or hidden character in them. Every file is one step away, so `add` refuses what it cannot show in full: anything but UTF-8 text, symlinks, submodules, file names with characters outside `A-Z a-z 0-9 . _ / -`, and packages over 100 kB. Hidden characters are shown as `<U+...>`. Claude also reviews the package and lists what the user should know, such as outside addresses, credentials it reads, broad allow rules or changes to the repo; explain any of these in the README.
