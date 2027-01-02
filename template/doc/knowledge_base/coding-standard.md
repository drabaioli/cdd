# <PROJECT_NAME> Coding Standard

The project owns this file: change any rule, and add its language rules at the end; where they disagree, the language rule wins. Apply it to code a change writes or edits; don't rewrite other code just to match.

## Names

A name says what the thing is or does, without abbreviations, single letters or jargon a new team member wouldn't know. Short names everyone in the language or domain reads fluently are fine. A test's name says the case it proves.

```
bad:   d = calc(ts, n)
good:  retry_delay = backoff_delay(last_attempt, attempt_count)
```

## Comments

Explain why, not what.

- **Write one** for what the code can't show: an ordering constraint, an external system's quirk, a deliberate deviation, a unit, the reason for a limit.
- **Don't** restate the code, narrate its flow or add section banners. Find a better name instead.
- **State the constraint, not the argument for it**, in three lines at most. The reasoning goes in `doc/`, with a pointer.
- **No history**: no commented-out code, no "this used to".
- **On a public API**, state the purpose and the contract.

## Types

Where the language allows it, make invalid states impossible to express (named values, not a free string; one three-state value, not two flags), and keep values such as metres and seconds from being mixed up.

## Formatting

The project's formatter decides. Reviews don't discuss it.

## Language rules

None yet. Add the project's own here.
