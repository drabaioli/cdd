# <PROJECT_NAME> Coding Standard

How code in this project is written. This is a starting point and the project owns it: change any rule, and add the project's own language rules at the end. Where the two disagree, the language rule wins. The rules apply to code a change writes or edits; don't rewrite other code just to match.

## Names

A name says what the thing is or does. Avoid abbreviations, single letters and jargon a new team member wouldn't know. If a reader has to look a name up, choose a clearer one.

Names every practitioner of the language or domain reads fluently are fine: loop indices, a language's usual short names.

```
bad:   d = calc(ts, n)
good:  retry_delay = backoff_delay(last_attempt, attempt_count)
```

## Comments

Explain why, not what.

- **Write one** when a reader who knows the language and the module would still get it wrong: an ordering or timing constraint, a quirk of an external system, a deliberate deviation from the obvious way, a unit the type doesn't show, why a limit has its value.
- **Don't write one** that restates a name or signature, narrates control flow or labels a section with a banner. Fix the code instead: a better name, or a named intermediate value.
- **Keep it short.** Past about three lines, keep the warning in the comment, move the explanation to `doc/` and point to it.
- **On a public API**, state the purpose and the contract in a few sentences.

## Types

Where the language's types allow it:

- Make invalid states impossible to express: a fixed set of named values rather than a free string, one value with three states rather than two flags that can contradict each other.
- Keep values that share a basic type but differ in meaning, such as metres and seconds, from being mixed up.

## Formatting

The project's formatter decides. Reviews don't discuss it.

## Language rules

None yet. Add the project's own here.
