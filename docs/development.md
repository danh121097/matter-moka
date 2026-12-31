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

`measure.sh` opens a release build with made-up messages. The app rejects `--measure` without a sample channel before reading the saved session. Keep the window visible and the screen awake. The sample ignores pointer movement during measurement so that hovering over a message does not count as idle work. `MESSAGES=200` measures a typical channel. The default of 10,000 is the heavy case. The window moves to the fastest available display for this measurement. Memory is the physical footprint in MiB, sampled again three seconds after scrolling stops. `peak bytes` gives the high-water mark through reopening, in bytes.

`open` runs from process start through the first display pass with messages in the visible window. `open again` sends the Dock's reopen event to the measured process and waits for the same result. Another running copy of the app can receive a request sent by bundle URL.

On a Mac with two refresh rates the main run loop can deliver a view's display link at the other screen's rate. The benchmark runs that link on a separate thread. Only the latest tick waits for the main actor. The main actor scrolls 90 points per step. `scrolling` uses the timestamps of ticks that reached it. `display passes` measures intervals after Core Animation commits. Neither measures when pixels appear on the physical screen. Both skip the first five intervals and count intervals longer than 1.5 times the frame period at the screen's maximum rate as late.

`scroll CPU` counts user and system CPU time for the whole process during six seconds of scrolling. Its per-frame figure includes every step. A faster display can fit more steps in the same time.

| | Limit | 200 messages | 10,000 messages |
| --- | --- | --- | --- |
| First launch of a new build | 500 ms | — | 798 ms (over target) |
| New process after the first launch | 500 ms | 356–370 ms | 362–409 ms |
| Reopening the window |  | 51 ms | 52 ms |
| Window open, nothing touched | 80 MiB, 1% of a core | 56 MiB, 0.04% | 60 MiB, 0.05% |
| Three seconds after scrolling | 80 MiB | 63 MiB | 65 MiB |
| Peak through reopening | 80 MB | 73.53 MB | 76.51 MB |
| Window closed | 100 MiB, 0.5% of a core | 64 MiB, 0.01% | 66 MiB, 0.02% |
| Late frames when opening and closing a thread | 3% | 3.0%, 2.9% | 3.0%, 2.7% |
| Late frames when scrolling on a 120 Hz screen | 1%, none over 33 ms | 0.1%, longest 25.0 ms | 0.0%, longest 8.3 ms |
| Late display passes while scrolling |  | 0.1% | 0.0% |
| CPU per scroll step |  | 2.930 ms | 3.002 ms |

Each column covers five fresh process starts after the first launch and one full run on an M4 Pro running macOS 27 with a 120 Hz screen and a 75 Hz primary display. Each build has only one first launch. This one opened 10,000 messages. The peak uses decimal MB (1,000,000 bytes). Other memory readings use MiB (1,048,576 bytes).

The core starts with 200 messages and adds older ones as someone scrolls. The heavy case opens a long history and scrolls for the same six seconds. The sample prepares its rows while AppKit starts. It shares identical message bodies and attachments in memory. The sample has no pictures or faces from a real server.

A row draws itself into memory of its own, cut to what is in it (`RowCanvas`). Left to AppKit, each took the width of the pane and was drawn on the graphics chip, which held more than a hundred megabytes for a moment: the peak on 200 messages fell from 239 to 76 MB, and with a real account the app rests at about 72 MB.

Memory comes from three things: live objects, pictures, and pieces freed after a peak. The decoded picture caches target 24 MiB in all, 6 for faces and emoji and 18 shared by message pictures and file tiles. Views and decodes in progress can hold more. An evicted picture can be requested again from the core's media cache. `SpareMemory` gives freed pieces back to macOS once a channel was left, pictures have come or the app is in the background. `footprint` shows the whole, `heap` what is alive.

For a slow screen, `sample MatterMoka 5` during the movement shows what holds the main thread; `footprint -p MatterMoka` shows what kind of memory grows. Open the app with `open`, not by its executable: started from a shell it may get no window.

## Signing

Run `./scripts/create-signing-identity.sh` once. Without it builds are signed for this Mac only, and macOS takes each one for another app and asks for permissions again. See [releasing](releasing.md).
