---
name: app-build-ticket
description: Use when building one ticket or one small change, alone or as a worker under app-orchestrate. Says what to read, in which order to build, how to check it and what to write down.
---

# Build a ticket

1. **Read** the ticket, the docs it names, the code around the files it owns, and the skills for what you touch:

   | You touch | Read |
   | --- | --- |
   | Any Swift | [app-swift-rules](../app-swift-rules/SKILL.md) |
   | Any Rust, or what crosses to Swift | [app-rust-rules](../app-rust-rules/SKILL.md) |
   | Tasks, actors, streams, locks | [swift-concurrency-pro](../swift-concurrency-pro/SKILL.md) |
   | A screen, control or animation | [app-ui-rules](../app-ui-rules/SKILL.md), [app-motion-rules](../app-motion-rules/SKILL.md), [app-design-screen](../app-design-screen/SKILL.md), [swiftui-pro](../swiftui-pro/SKILL.md) |
   | What a click does, also in the store behind it | [app-motion-rules](../app-motion-rules/SKILL.md) |
   | A kind of control new to the app | [swiftui-ui-patterns](../swiftui-ui-patterns/SKILL.md) |
   | Personal data, sign-in, clipboard, network | [app-privacy-rules](../app-privacy-rules/SKILL.md) |
   | Tests | [app-test-rules](../app-test-rules/SKILL.md), [swift-testing-pro](../swift-testing-pro/SKILL.md) |

   Read only the reference files of an outside skill that fit the task.
2. **Build** one behaviour end to end: the protocol or data first, then the store, then the screen. Search before you write; extend what exists.
3. **Check** as you go: `cargo test -p <crate>` in `rust/`, `./scripts/build-core.sh`, `swift build`, then `swift test --filter <Suite>`. For a screen, look at pictures of it, in light and dark.
4. **Commit** each logical step on your own branch when a workflow the person typed is running. Otherwise leave the change uncommitted.
5. **Note** what the ticket and the docs left open: a choice the person would notice goes under `I decided` as `<what they see> → <path>:<line>`; one you cannot settle safely goes under `Questions`.

Done means each acceptance check has a test or a command whose output shows it. One that needs a person at the running app goes under `Try by hand`, with steps. Work outside the ticket goes in the report, not in the code.
