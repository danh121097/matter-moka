# Product design

Approved on 2026-12-30. **(own choice)** marks what the writer decided; the rest was chosen by the owner or has been checked.

## 1. Purpose

A Mattermost client made for macOS alone, in place of the official app. Two reasons: as light and fast as can be, and at home on a Mac.

The official app 6.4.3 ran as 10 processes and used about 610 MB while idle, on the Mac this was planned on. That is what to compare with.

### Has to

- Have the 79 chosen features (section 9), in phases. After each phase the app is one that can be used.
- Keep the speed limits of section 7.
- Look and move as [design.md](design.md) says.

### Does not

- iPhone, Android, Windows, Linux, web.
- SSO, servers behind a proxy with a secret, read confirmations, vanishing messages, moving threads, moderation, channel bookmarks and banners, user groups, calls and Boards inside the app, Playbooks, the admin console.
- Later, outside these phases: GIFs, prepared answers, sending later, answering by itself while away.

### Counts as broken, even if everything runs

- Losing a message that was typed, or sending it twice on a bad connection.
- Scrolling that stutters, or memory that grows with time.
- Marking a message as read that the person has not seen.

## 2. Limits

| What | Value |
| --- | --- |
| System | macOS 26 or later, for the glass of its interface. Apple silicon only |
| Server | Tested with Mattermost 10.6 without a licence. 11.7 and 12.x have to be tried too, so that updating a server does not break the app |
| Signing in | Email or username, password, MFA code |
| Interface | SwiftUI, with AppKit for the list of messages |
| Core | Rust 1.101.0 |
| Language of the interface | English |

## 3. Ways that were considered

| Way | For | Against |
| --- | --- | --- |
| **An existing MIT core with a new SwiftUI interface (chosen)** | The hardest part exists: reconnecting, catching up, unread counts, the outbox | About 47,000 lines written by somebody else have to be understood and kept |
| A new core | Every line is known, only what is needed | The parts that go wrong most easily are done again |
| Changing the existing app | Every feature at once | It draws its own interface, which never feels like a Mac |

## 4. Taking the core

Six crates were copied into `rust/crates` and renamed:

| In the app | Does |
| --- | --- |
| `chat-api` | REST and WebSocket |
| `chat-sync` | Sync, the outbox, reconnecting |
| `chat-store` | SQLite and pictures kept on the Mac |
| `chat-model` | Mattermost's rules: permissions, unread, mentions |
| `chat-markdown` | Reads Markdown |
| `chat-notify` | Only the part that decides whether to notify |

**Not taken:** the app, the phone part, updating, usage counting, the server plugin, the site, icons, fonts, sounds and pictures. The code for Linux, Windows and the web was cut, and so was `endpoints/push.rs`, which called a push plugin of the other project.

The copy belongs to this project. New versions of the other project are not taken over by themselves; a fix that is worth having is copied on its own **(own choice)**.

## 5. Architecture

```text
SwiftUI and AppKit         screens, movement, notifications, Keychain
      │  rows that are ready to draw, and commands
ChatCore (Swift)           takes changes, keeps the state of the screens
      │  UniFFI
chat-bridge (Rust, new)    turns changes of the core into rows
      │  Command, Request  /  ChangeSet
chat-sync ─ chat-store ─ chat-api ─ chat-model ─ chat-markdown ─ chat-notify
```

App → Features → Core; a feature never calls another. What each part does now is in [architecture](architecture.md).

### Between Rust and Swift

- Rust decides everything about Mattermost: who may do what, what is unread, which word is a mention, whether to notify.
- Swift draws, asks, and keeps what belongs to the Mac: Keychain, notifications, windows, spelling, recording.
- Each server is a `Workspace` with its own thread, connection and data. Every server that is signed in to receives messages.
- Swift sends a command and goes on; it never waits. Results always come back as changes.
- The list of messages comes as differences with a stable key for each row. Everything else comes as a whole picture of its part.
- The bridge gathers changes, sends at most once a frame, and drops what does not change the screen.
- Rust reads Markdown into blocks and spans. Swift lays text out away from the main thread and keeps the height for each width.

UniFFI was chosen because it makes Swift out of Rust declarations, with classes, enums and async. Should copying ever cost frames, the list of messages alone goes over to one block of bytes for each change.

### The list of messages

An `NSTableView` inside SwiftUI: heights have to be known before, the place one reads has to stay when older messages come in above, and rows are used again. Rows and bubbles are two ways to draw the same data.

- A picture holds its place by the size the server gives, so nothing jumps when it comes.
- At the end, a new message pulls the list along. Further up, only **Jump to latest** shows.
- A message is read when its channel is open, the window is in front and the message has been in sight. A channel left half-way stays unread from the first message that was not seen, on every device **(own choice)**. A quick look marks nothing.

## 6. Data and privacy

| What | Where | On signing out |
| --- | --- | --- |
| Session | A file encrypted with a key of the Secure Enclave, which only this Mac can open | Ended on the server, then deleted |
| Password, MFA code | Not kept | |
| Messages, channels, drafts, the outbox | SQLite in `~/Library/Application Support/Matter Moka`, for this user of the Mac only | Deleted |
| Pictures and opened files | `~/Library/Caches/Matter Moka` | Deleted |

- The data is not encrypted by itself; FileVault protects it. The settings have to say so **(own choice)**; they do not yet.
- At most 1 GB for each server. When it is full, old pictures go first, then old messages; drafts and waiting messages never do **(own choice)**.
- The app talks to the person's own Mattermost server and to the place updates come from. No usage counting.
- Pictures of other sites go through the server's image proxy when it is on.
- Logs hold no token, message, name or server address.
- When a session ends, the sign-in screen returns; drafts and data stay.

### Sending

A message shows at once and is in the outbox on disk before it leaves. Messages of a channel go in order. When the server refuses one, or fails four times within more than ten seconds, that one stays where it is with the reason, and the later ones go on.

Before trying again, the core looks on the server whether the last try arrived, by author, thread, text and files. Two gaps remain: a server that does not allow the search, and a message whose files still wait. The second has to be closed and both tested; for the first the app asks instead of sending again.

Signing out with drafts or waiting messages asks first.

## 7. Speed

On a release build, with a server of at least 100,000 messages.

| Case | Limit |
| --- | --- |
| From opening the app to saved messages | 500 ms |
| Window closed, idle | 100 MB, 0.5% of a core |
| Window open, idle | 80 MB, 1% of a core |
| Changing to a channel that is on the Mac | 50 ms to the first frame with messages |
| Scrolling 10,000 messages | Keeps up with 120 Hz, no frame over 33 ms |
| Opening each screen ten times | Memory returns to within 20 MB of the first time |
| From a key to its letter | 20 ms |

`scripts/measure.sh` measures. What it gave is in [development](development.md#performance).

## 8. Interface

Colours, type, space and movement are in [design.md](design.md).

- The window can be resized, from 900 × 600. When it is too narrow, the right column stands over the conversation.
- Real glass only on the sidebar, the composer and floating panels. Nothing blurred lies over a list that scrolls.
- Rows or bubbles, by choice in the settings.
- Mattermost does not tell whether somebody has read a direct message, so a tick only means that the server has it. The app never pretends to know more.
- Shortcuts as in Mattermost. Everything works by keyboard and with VoiceOver from the start.

## 9. Phases

By the codes of the [chosen features](features.md).

| Phase | What it gives | Features |
| --- | --- | --- |
| **0. Ground** | Certainty that the way works | The core, the bridge, signing in, a list of 10,000 messages, measured |
| **1. Daily chat** | Replaces the official app for usual things | A1, B1, B5, B9, C1, C2, C3, C4, C5, D1, D3, D4, D11, E1, E6, F1, F2, H1, I1, I2, J1, J4, K3, K4, M1, N1, X1, X2 |
| **2. Missing nothing** | Keeps up with everything that happens | B3, B4, D2, D6, E2, E3, E4, E5, F3, G1, G3, G4, G5, G6, J2, J3, J5, L4, L6, X3, X4, X5 |
| **3. Many places** | Several servers and windows, managing channels | A3, A4, A5, B2, B6, B7, B8, G2, H2, H3, K1, K2, K5, X6 |
| **4. One's own** | Account, themes, finish | C6, L1, L2, L3, L5, M2, M3, M4, M5, M6, M7, M8, N2, N3, X7 |

Phases 0 and 1 are done, and so is a part of the others. What works now is in the [README](../README.md#what-works-now).

### Not in the core, to be written

| Feature | How |
| --- | --- |
| X6 Search on the Mac | Only messages that are on the Mac, and the screen says so. An FTS5 table in SQLite, without diacritics, đ and d included |
| X7 Voice messages | M4A recorded with AVFoundation, sent as a file |
| G3 Mentions that were dealt with | The rule belongs in the bridge and is kept on the server, so that every device agrees |
| X3 Stack of unread cards | The data is there; the rest is interface |
| X4, X5 Menu bar, global key | macOS |
| N3 Reporting a problem | Opens a log without names, for the person to send. The app sends nothing by itself |

## 10. Testing

- The tests of the six crates stay and have to pass.
- `chat-bridge` has its own: from a change of the core to the right rows and differences.
- Tests with a real server run in Docker, with made-up data. Never against a server that people use.
- Swift: state and rules, not drawings.

## 11. Risks

| Risk | What keeps it small |
| --- | --- |
| The core is large and written by others | Its tests, trying it on real servers, fixing in our copy |
| Copying data between Rust and Swift is slow | Measured in phase 0, with another way ready |
| `mattermost://` links open the official app | macOS lets one app have them. The settings will offer to make it Matter Moka |
| Notifications need the app to run | It runs on with its window closed, and can open at login |

## 12. Giving it to others

No Apple Developer account: the app is signed with a certificate of its own, always the same one. What that means for the one who installs it is in [releasing](releasing.md). The key stays in the Keychain of the Mac that builds and never comes into the repository.
