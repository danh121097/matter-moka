---
name: app-test-rules
description: Use when deciding whether a change needs a test, writing one, or reviewing the tests of a branch.
---

# Test rules

What is worth testing here. How to write it well: [swift-testing-pro](../swift-testing-pro/SKILL.md).

- A test protects behaviour someone relies on, a file format, or a bug likely to return. "None" is a fine answer for a refactor or a plain view.
- Test a store or service through what its caller uses, with a temporary folder and made-up data. Never the real Keychain, home folder, accounts, microphone or a real server: a mock on this Mac, or a Mattermost in Docker.
- Fake only the edge: the engine, the clock, another process. Never the logic under test.
- A bug fix comes with a test that fails on the old code for the reason of the bug.
- Extend a suite before adding a new one. Suites use Swift Testing.
- No sleeping for a result and no time limit a busy Mac can miss: pass in the clock or wait for the event. Never wait while holding a lock other tests need.
- What Mattermost data means is tested in Rust, where it is decided. Swift tests cover what Swift adds: placement, order, keys.
- `CHAT_TEST_SERVER` points the core's integration tests at a server in Docker. Never at a server people use.

## Verify

- Would each new test fail if the behaviour broke? Break it once and see.
- Does a sensitive path have its interrupted and refused cases covered?
- Was any test loosened, skipped or deleted, and why?
