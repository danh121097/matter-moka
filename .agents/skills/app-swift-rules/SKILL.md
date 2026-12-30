---
name: app-swift-rules
description: Use when writing or reviewing Swift in this repo - modules, engines, state, concurrency, errors, processes and files.
---

# Swift rules

What this project adds to [swift-concurrency-pro](../swift-concurrency-pro/SKILL.md) and [swiftui-pro](../swiftui-pro/SKILL.md). Where they differ, this file wins.

- **Modules.** App → Features → Core, declared in `Package.swift`. `public` only for what another module calls. In a feature that is the few views the app puts together.
- **The core.** Only `ChatCore` imports `ChatBridge`. What Mattermost data means is decided in Rust, by [app-rust-rules](../app-rust-rules/SKILL.md); Swift draws it and says what the person did.
- **State.** An `@MainActor @Observable` store owns a screen's state; views read it and call its methods. Slow work runs off the main actor and returns values.
- **Concurrency.** Swift 6 mode stays on. No `@unchecked Sendable` or `nonisolated(unsafe)` without a line saying why it is safe. Every stream and long task has an owner that cancels it.
- **Time.** Anything that waits on the core, another process or a permission has a limit or a visible cancel.
- **Errors.** A typed error the screen can explain in plain words. Never an empty `catch`; `try?` only where a missing value is a normal answer.
- **Files.** Write to a temporary file, then replace. Personal data is owner-only. Test folders come from `FileManager.default.temporaryDirectory`.
- **Reuse.** Search first. The second time makes a shared function, type or modifier, and the first place uses it too, by [Written once](../../../AGENTS.md#quality-bar).
- **Size.** Split a file past about 200 lines when it holds more than one concern. New files are named after their main type, as the files around them are.
- **Comments** say why, never what.

## Verify

- Does any feature import another, or `ChatBridge`?
- Is each new `public` used by another module?
- Does every task, observer and event monitor end with what started it?
- Can anything here block the main actor or wait forever?
- What does it cost while nobody looks: memory kept, timers, processes, files read again? Compare with the [limits](../../../docs/development.md#performance).
- Does the diff write something the repo already has, or the same thing twice? Search for the names and the chain of calls, not only for equal lines.
- Is anything left that only a test calls, or nothing at all?
- What happens when it is interrupted half-way through a write?
