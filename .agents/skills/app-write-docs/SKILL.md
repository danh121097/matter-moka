---
name: app-write-docs
description: Use when writing or changing docs/, README, AGENTS.md or a project skill in this repo.
---

# Write docs

| It is about | It goes in |
| --- | --- |
| What runs now, how data is handled | `docs/architecture.md`, and `docs/<feature>.md` once a feature has its own |
| What is decided and comes next, phase by phase | `docs/product-design.md` |
| How it looks | `docs/design.md` |
| How work is done | `docs/workflow.md`; a rule for agents in `AGENTS.md` or a rules skill |
| Setup, commands, release | `docs/development.md`, `docs/releasing.md` |
| What somebody who only uses the app needs | `README.md`; what a version changed, `CHANGELOG.md` |

- Read the doc before editing it. Change the sentence that is now wrong instead of adding one beside it.
- One fact lives in one place; link to it from elsewhere.
- Write current fact with its reason and what it gives up. No history, no plan numbers, no "to be decided".
- Plain English, short sentences, for someone who never saw the chat. Tables for facts, prose for reasons.
- Check every claim against the code, every command by running it, every link by opening it.
