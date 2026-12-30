---
name: app-ship
description: The person runs /app-ship <slug> after a grill, or /app-ship <small change>, to go from docs to one commit on the local base branch in one run, with questions only at the start and in one closing batch.
disable-model-invocation: true
argument-hint: "<slug | small change> [push]"
---

# Ship

Runs [app-spec](../app-spec/SKILL.md), [app-implement](../app-implement/SKILL.md), [app-verify](../app-verify/SKILL.md) and [app-land](../app-land/SKILL.md) as one. Typing it permits every step, and a push only with the word `push`. Each skill holds its own steps; this one says what differs.

1. **Start.** A finished grill: write the tickets. A small change with no grill passes only when all hold: one module, no sensitive area from [docs/workflow.md](../../../docs/workflow.md), no change to stored data or permissions, no new package, about one ticket. Otherwise send it to `/app-grill` and stop. For a small change, show the exact docs diff and the acceptance checks.
2. Ask every question of spec and implement in one message, and end your turn. Nothing to ask: go on.
3. **Build and review** without stopping. A question that can change later is built the safe way and kept for the end.
4. **Closing batch.** Print everything that needs the person at once, checks by hand included. Nothing open: go straight on.
5. **Land.** Stop before landing on lost or leaked data, a finding that must be fixed, or a red check.
