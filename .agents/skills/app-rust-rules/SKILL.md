---
name: app-rust-rules
description: Use when writing or reviewing Rust in this repo - the core crates, the bridge to Swift, what crosses it, threads, errors and the database.
---

# Rust rules

- **Crates.** `chat-bridge` → `chat-sync` → `chat-store`, `chat-api`, `chat-model`, `chat-markdown`, `chat-notify`. Never the other way. What Mattermost data means is in `chat-model`; what crosses to Swift only in `chat-bridge`.
- **What crosses.** Rows ready to draw, as differences, gathered for one frame. No JSON, no Mattermost type, no Markdown source that Swift would have to read. A new field earns its place on a screen.
- **Never on the main thread.** The listener is called on a thread of the core. A call from Swift returns at once and its answer comes as an event.
- **Locks.** Held for as long as it takes to read or change the state, never across a call into Swift, a send or a wait.
- **Errors.** Typed inside, one plain sentence for the person at the bridge. No `unwrap` outside tests: a panic in the core takes the app with it.
- **Database.** One writer, `chat-sync`. A changed table is a new migration with a test from the version before. Never edit a migration that was shipped.
- **The copied crates** stay close to their source, so that its fixes can be taken over: change them only for a reason a comment gives. The name of that project appears only in `rust/LICENSES`; `scripts/check-names.sh` watches it. Format with `cargo fmt -p chat-bridge`, never the whole workspace: that rewrites the copied crates.
- **Never log** message text, names, tokens or the server's address.

## Verify

- `cargo clippy -p chat-bridge --all-targets -- -D warnings` and `cargo test` of the crates touched.
- Does a lock live across a call out?
- How many events does one action cause, and how large is each?
- What happens offline, when the session ends, and when the app quits in the middle?
- Did `Cargo.lock` change, and does each new crate have a reason?
