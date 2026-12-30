---
name: app-risk-gate
description: Use once per branch that touches a sensitive area listed in docs/workflow.md - sessions, Keychain, sign-in, sending, stored messages, packaging - beside its app-review. One independent agent tries to break it and returns PASS or FAIL.
---

# Risk gate

1. List the changed files in a [sensitive area](../../../docs/workflow.md#sensitive-areas). None: write `Risk gate: not needed` in `notes.md` and stop.
2. Start one fresh `app-gate` agent, never a fork, at the same time as [app-review](../app-review/SKILL.md). Its brief holds the start and head commits, those files, the tickets and docs, and these probes:
   - Interrupt it: quit, crash, sleep, no disk space, no permission, at each step that writes.
   - Run it twice at once, and out of order.
   - Mix two accounts or servers: can one see, change or keep the other's data?
   - Lose the connection between a send and its answer: is the message there once, never twice and never gone?
   - Follow the data: logs, temporary files, the clipboard, crash reports, the network.
   - Break the code on purpose in five places. Which breaks does no test notice?
3. It works in its own copy under the scratchpad, with made-up data. Never the real Keychain, accounts or servers, home folder, microphone or clipboard.
4. `FAIL` only for harm someone can reach: a lost or mixed session, a lost message or draft, a message sent twice, data leaving the Mac without a yes, a permission that is bypassed, or a crash that needs repair by hand. Everything else is a finding, by its size.
5. A `FAIL` is fixed and gets one more round over the fix. A second `FAIL` goes to the person with three choices: take the part out, split it off, or one more round. It never lands as it is.
