# Development and testing

## Prerequisites

macOS 26 on Apple silicon, Xcode 27, `rustup`. The first build downloads the Rust version of `rust/rust-toolchain.toml` (about 450 MB on disk) and the crates of `rust/Cargo.lock`.

## Commands

```bash
./scripts/check.sh          # names, licences, Rust lints and tests, Swift tests, side by side
./scripts/build-core.sh     # the Rust library and its Swift side; nothing to do when nothing changed
./scripts/run_local.sh      # debug app; `release` for the real thing, `--sample [count]` without a server
./scripts/measure.sh        # the numbers below
```

`check.sh` refuses the name of the project the core came from, an import `Package.swift` does not declare, and any lint in `chat-bridge`. It also wants `rust/LICENSES/libraries.txt` to name what is compiled in; `scripts/licences.py` writes it.

## Tests

| What | Where |
| --- | --- |
| Mattermost's rules, sync, storage | In each Rust crate, against a mock server |
| What Swift gets: sign-in, rows, differences, sending | `rust/crates/chat-bridge` |
| Order of events, drafts, emoji | `Tests/ChatCoreTests` |
| The list keeps its place, marks, suggestions, Return while composing | `Tests/ConversationTests` |
| Contrast of every theme | `Tests/DesignSystemTests` |
| The saved session, in a folder and under a Keychain name of its own | `Tests/SystemAccessTests` |
| Pictures of the screens, only when asked | `Tests/AppTests` |

The core also has integration tests against a real Mattermost: set `CHAT_TEST_SERVER`, `CHAT_TEST_LOGIN` and `CHAT_TEST_PASSWORD`. Use a server in Docker, never one that people work on.

## Performance

`measure.sh` opens a release build on made-up messages for half a minute and prints what it costs. `MESSAGES=200` is a channel as it usually is; the default of 10,000 is the heavy case. Memory is what Activity Monitor shows.

| | Limit | 200 messages | 10,000 messages |
| --- | --- | --- | --- |
| From click to messages | 500 ms | 290 to 410 ms | 750 ms, first start |
| Window open, nothing touched | 80 MB, 1% of a core | 52 MB, 0.05% | 105 MB, 0.06% |
| Window closed | 100 MB, 0.5% | 67 MB, 0.03% | 109 MB, 0.04% |
| A thread opens, closes: late frames, with the one before it moves | 3% | 5.5%, 3.9% on a busy Mac | not measured |
| Scrolling at 120 Hz, frames that come late | 1%, none over 33 ms | 0.4%, longest 20.8 ms | 0.4%, longest 20.8 ms |

Measured on an M4 Pro with macOS 27. The first start after a build takes about 800 ms, since macOS checks the app; the limits hold for the starts after it. The heavy case is over the memory limit and is there to find leaks. The core keeps 200 messages of an open channel and adds older ones as one scrolls, so the heavy case takes a long way back. Pictures and faces of a real server are not in these numbers; both are kept under a limit.

A row draws itself into memory of its own, cut to what is in it (`RowCanvas`). Left to AppKit, each took the width of the pane and was drawn on the graphics chip, which held more than a hundred megabytes for a moment: the peak on 200 messages fell from 239 to 76 MB, and with a real account the app rests at about 72 MB.

Memory comes from three things: live objects, pictures, and pieces freed after a peak. The decoded picture caches target 24 MiB in all, 6 for faces and emoji and 18 shared by message pictures and file tiles. Views and decodes in progress can hold more. An evicted picture can be requested again from the core's media cache. `SpareMemory` gives freed pieces back to macOS once a channel was left, pictures have come or the app is in the background. `footprint` shows the whole, `heap` what is alive.

For a slow screen, `sample MatterMoka 5` during the movement shows what holds the main thread; `footprint -p MatterMoka` shows what kind of memory grows. Open the app with `open`, not by its executable: started from a shell it may get no window.

## Signing

Run `./scripts/create-signing-identity.sh` once. Without it builds are signed for this Mac only, and macOS takes each one for another app and asks for permissions again. See [releasing](releasing.md).
