---
name: app-handoff
description: The person runs /app-handoff to stop work on a branch and let another session, Codex, or another day pick it up without losing anything. Also says how to pick one up.
disable-model-invocation: true
argument-hint: "[slug] [push]"
---

# Hand off

**Leave it**

1. Finish or undo the half-made edit. Commit what builds; what does not goes in a commit whose message says so.
2. Bring `plans/<slug>/notes.md` up to date: done, in progress with the exact next step, `I decided`, `Questions`, `Try by hand`, and what was tried and failed.
3. Stop every process you started.
4. With `push`: push this branch, and only this one. `plans/` stays on this Mac, so say that the notes did not travel.
5. End with one block to paste into the next session: the worktree, the branch, the notes file, and the next command.

**Pick it up**

Read `notes.md`, check that the branch and its last commit match what it says, run `./scripts/check.sh`, and go on from the next step. Never ask what the notes already answer.
