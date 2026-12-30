---
name: app-retro
description: The person runs /app-retro after a run that went badly or slowly, to turn what went wrong into a small fix of a skill, a check or the docs.
disable-model-invocation: true
argument-hint: "[slug or what went wrong]"
---

# Retro

1. Read `plans/<slug>/notes.md`, the commits and this chat. List what cost time or trust: a wrong guess, a refused command, a question asked twice, a slow or flaky check, a finding the review should have caught.
2. For each, name the cause in the way of working, not in the person or the model.
3. Propose at most three fixes, smallest first: delete a rule nobody needed, sharpen a sentence, add a line to a rules skill, or add a script. A script only when the same thing broke twice, or data was at risk.
4. Wait for a yes on each. Then make the change on its own branch, through `/app-implement`.
