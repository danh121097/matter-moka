---
name: app-orchestrate
description: Use when a branch has several tickets, or a change is too big for one pass, usually under /app-implement or /app-ship. Decides what runs in parallel, gives each worker its files and brief, and brings their work back onto one straight branch.
---

# Orchestrate

You stay the lead: you own the plan, the shared files, the checks and the report. Workers build.

## 1. Pick the setup

| The work | Setup |
| --- | --- |
| One small change, or work you already hold in your head | Build it yourself |
| Tickets that share a file or wait for each other | One after another on the feature branch |
| Tickets that share no file | One `app-builder` per ticket, each in its own [worktree](../app-worktree/SKILL.md) |

A protocol, data format or token others build on is settled and committed first, by one owner. `Package.swift`, `Sources/App`, `DesignSystem` and `rust/crates/chat-bridge` belong to one ticket at a time.

## 2. Brief a worker

A worker knows only its brief: the ticket path, the docs it names, the start commit, its worktree and branch, the files it owns, the skills to read by path, the checks to run, and what to report. Start it fresh by its role, never as a fork. Never put a secret or a credential in a brief.

Three swift builds at once are the limit on one Mac; more only slow each other down.

## 3. Bring it back

1. A worker's report is a claim. Check that its branch and head exist, read the diff, and run its checks.
2. Land one branch at a time, in dependency order, by [app-worktree](../app-worktree/SKILL.md#land).
3. Copy its `I decided` and `Questions` lines into `plans/<slug>/notes.md` and mark the ticket done, right away: a stopped run goes on from there.
4. Start the next ticket whose needs are now on the branch.

## 4. When it goes wrong

- A worker needs a file it does not own: it stops and says so. Reassign the file or run the tickets one after the other.
- A worker fails: a fresh one gets the ticket once more, with what was tried. Then do it yourself or mark it blocked with the reason, and go on with the rest.
- Never wait for the person in the middle of a run. What needs them goes under `Questions`.

After the last ticket, go back to [app-implement](../app-implement/SKILL.md#3-finish).
