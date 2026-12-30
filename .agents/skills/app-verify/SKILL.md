---
name: app-verify
description: The person runs /app-verify after /app-implement. Settles in a few short rounds only what needs them - open questions, choices the run made, findings left, checks by hand on the running app - and leaves the branch ready for /app-land.
disable-model-invocation: true
argument-hint: "[slug]"
---

# Verify

1. Read `plans/<slug>/notes.md`. A ticket neither done nor held, or code changed since the review: send it back to `/app-implement`, and stop.
2. Print one screen: tickets done and held, the check result, new permissions or packages, and how many items are open.
3. Print the open items, worst first, about five a round: lost or leaked data, held tickets, findings left, docs that no longer match the code, questions, `I decided`, then `Try by hand`. Each says what the docs say, what the app does now, and a recommendation that "ok" accepts. End your turn.
4. For checks by hand, give the exact steps. The person runs the app: `./scripts/run_local.sh`, after quitting the installed copy.
5. On each answer, record it in `notes.md` with the date, then:
   - Keep: write the rule into the doc that owns it, on this branch.
   - Change: write a ticket; change no code here.
   - It overturns the docs: send it to `/app-grill <slug>`, and stop.
6. Nothing open and no new ticket: commit the docs if they changed, and write `Verified: <sha>` in `notes.md`. The next step is `/app-land`. Otherwise `/app-implement`, then this again. Never write an answer nobody gave.
