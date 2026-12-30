---
name: app-diagnose-bug
description: Use when something behaves wrongly - a report, a crash, a hang, a test that fails or fails only sometimes, a wrong value or screen - before changing code to fix it.
---

# Diagnose a bug

Prove the cause, then fix it.

1. **Say the symptom** in one line: expected against actual, where the person sees it, and since when. Check the docs first: code that matches them is a change for `/app-grill`, not a bug.
2. **Lost messages or drafts, a message sent twice, a leaked session:** stop. Tell the person at once what you saw and how to show it, copy none of the data, and wait.
3. **Make it red.** The smallest test or command that shows exactly this symptom, before reading code for a theory. Never reproduce against a real server, a real account or the real Keychain.
4. **Narrow it.** Shrink the case. Rank three guesses with what each predicts, and test one change at a time. Useful here:

   | Symptom | Look at |
   | --- | --- |
   | Works in tests, not in the app | Signing, permissions, `Bundle.main`, the hardened runtime |
   | Hang | `sample <pid>`, locks held across a wait, work on the main actor |
   | Only sometimes | Run it 10 times, then under load; a time limit in a test; tests sharing one lock |
   | After sleep or a day | Timers, tokens near expiry |
   | Wrong rows, counts or unread marks | Which side: print what the bridge sends (`rust/crates/chat-bridge/tests`), then what the screen makes of it |
   | A stuck or missing update | The one `report` thread of the bridge, a lock held across a call into Swift |
   | Slow or stuttering screen | [swiftui-performance-audit](../swiftui-performance-audit/SKILL.md) |

5. **Fix the cause,** where it sits. Look for the same mistake elsewhere.
6. **Prove it.** The test is red on the old code for this reason and green on the new. Remove every temporary log. An intermittent failure needs a repeated run, not one green.

A bug that has nothing to do with the branch gets a ticket of its own, unless it stops the branch's checks.
