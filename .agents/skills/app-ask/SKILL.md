---
name: app-ask
description: The person runs /app-ask to get an answer about this app, its code, a rule or a finding, with nothing changed.
disable-model-invocation: true
argument-hint: "<question>"
---

# Ask

Answer from the code, the docs and commands that only read. Change nothing.

- The answer first, in the language of the question, then what it rests on with `path:line`.
- Say what you measured, what you read and what you guess.
- Asked whether a rule or check is worth keeping: what it caught, what it costs, and one recommendation, keep or drop.
- The docs and the code disagree: say so and name which one to change.
- The answer leads to work: name the skill that starts it. Do not start it.
