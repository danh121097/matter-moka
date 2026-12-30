---
name: app-implement
description: The person runs /app-implement to build the tickets of a branch, or one change with no behaviour change, and leaves. Asks everything at the start, builds alone with fast checks per ticket, then runs every check and one fresh review for the whole branch, and leaves local commits and a notes file.
disable-model-invocation: true
argument-hint: "[slug, tickets or a small change]"
---

# Implement

## 1. Start

1. Find the work: the open tickets of `plans/<slug>/`, or the change in the argument. A change with no ticket is built only when the docs already decide its result; otherwise send it to `/app-grill` and stop. It gets its own branch and [worktree](../app-worktree/SKILL.md).
2. Read `AGENTS.md`, the tickets, the docs they name, and the rules skills for the code you will write.
3. Ask every open question now, in one message, and end your turn. Nothing to ask: say so in one line and go on.
4. Use the fetched project base from [app-worktree](../app-worktree/SKILL.md#create). Rebase an unpublished topic onto that remote-tracking branch if needed. Preserve published history. Open `plans/<slug>/notes.md` with the branch, the base commit, and the sections `Done`, `I decided`, `Questions`, `Try by hand`.

## 2. Build

[app-orchestrate](../app-orchestrate/SKILL.md) picks what runs side by side, and [app-build-ticket](../app-build-ticket/SKILL.md) says how each ticket is built. In every setup:

- Read before you change. Follow the code around it.
- Run `cargo test -p <crate>`, `swift build` and `swift test --filter <Suite>` for what you touched, then commit the ticket.
- A gap the person would notice and that can change later: take the safe choice and write it under `I decided`. One that overturns the docs: hold that ticket, write it under `Questions`, build the rest.
- Never take a step from "Ask first" in `AGENTS.md` alone. It waits under `Questions`.
- A bug is proven first, by [app-diagnose-bug](../app-diagnose-bug/SKILL.md). A failing check is fixed at its cause twice at most, then reported as it is. Never loosen a test to get green.

## 3. Finish

1. At the same time: `./scripts/check.sh`, round 1 of [app-review](../app-review/SKILL.md), and [app-risk-gate](../app-risk-gate/SKILL.md).
2. Check each finding in the code, fix those that hold, run the checks again, then round 2 over the fixes. There is no round 3; what is left goes under `Questions`.
3. Fill `notes.md`. Under `Try by hand`, list each `(person)` acceptance check with exact steps.
4. End with: what works now, checks and their result, what is open, and the next step, `/app-verify`, or `/app-land` when nothing needs the person.
