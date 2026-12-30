# Matter Moka

[![Release](https://img.shields.io/github/v/release/danh121097/matter-moka)](https://github.com/danh121097/matter-moka/releases/latest)
[![PR checks](https://github.com/danh121097/matter-moka/actions/workflows/ci.yml/badge.svg?event=pull_request)](https://github.com/danh121097/matter-moka/actions/workflows/ci.yml)
[![Licence](https://img.shields.io/github/license/danh121097/matter-moka)](LICENSE)
![macOS 26 or later](https://img.shields.io/badge/macOS-26%2B-blue)

A native [Mattermost](https://mattermost.com) client for macOS. The network, storage and rules are in Rust, the screens in SwiftUI and AppKit. There is no web view in it: it is made to be light, to open at once and to scroll without a stutter.

![A channel in the dark theme](docs/images/channel-dark.jpg)

| ⌘K goes anywhere | Rows or bubbles, light or dark |
| --- | --- |
| ![The box that opens with ⌘K](docs/images/jump-dark.jpg) | ![The same channel with bubbles in the light theme](docs/images/bubbles-light.jpg) |

- **Light.** About 60 to 80 MB of memory with the window open, and next to no processor time while nothing happens. [How it is measured](docs/development.md#performance)
- **Nothing is lost.** What you read stays readable without a connection. A message waits on disk until the server has it, also through a quit.
- **Private.** It talks to your server and counts nothing. [What is kept where](docs/architecture.md#data-on-the-mac)

## You need

- macOS 26 or later on Apple silicon
- A Mattermost server, 9.5 or later, with sign-in by email or username. A code from an authenticator app works; SSO does not

## Install

1. Download `MatterMoka-<version>.dmg` from the [latest release](https://github.com/danh121097/matter-moka/releases/latest), open it and drag Matter Moka into **Applications**.
2. Open it. macOS refuses, because the app is not registered with Apple.
3. In **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. This is asked once.
4. Type the address of your server, then your email or username and your password.

A Mac that a company manages may forbid step 3. To update, drag the new version over the old one: messages, drafts and your sign-in stay. To remove it, sign out first, which deletes what is kept on the Mac, then move the app to the Trash.

## Shortcuts

| Keys | Does |
| --- | --- |
| ⌘K | Jump to a person, a channel or a command. ⌘1 to ⌘6 for the last places, ⇥ to search inside the chosen one |
| ⌘N | New conversation |
| ⌘F, ⇧⌘F | Search in this channel, in every channel |
| ⇧⌘O | Browse the channels of the team |
| ⇧⌘T | Threads |
| ⌘[ and ⌘] | Back and forward |
| ⌃⌘S | Hide or show the sidebar |
| ↑ in an empty box | Edit your last message |
| ⌘, | Settings |

## What works now

| Area | Now |
| --- | --- |
| Signing in | One card: the server is found while its address is typed, then password and code. The session is kept encrypted, for this Mac only |
| Channels | Sections, unread and mention counts, teams. A right click: read or unread, favourite, mute, move, copy, close or leave. All, unread, or chats with their last words. ⌃⌘S hides the sidebar, its edge and that of a thread can be dragged, ⌘[ and ⌘] go back and forward |
| ⌘K | People, channels and commands in one box, with or without Vietnamese marks; the last places on ⌘1 to ⌘6 |
| Threads and Saved | All threads one follows in one list, all or unread (⇧⌘T); messages saved for later. A click goes to the message in its channel |
| Finding | In a channel (⌘F) or in every channel (⇧⌘F, or from ⌘K) |
| Joining | Browse the channels of the team (⇧⌘O), make a new one, see, add and remove the people of one |
| Bots | Buttons, menus and forms in their messages |
| New conversation | ⌘N, with one person or up to seven |
| People | Who is here comes first, status with emoji, a card with **Message** |
| You | A status that clears by itself, away, do not disturb for a time |
| Settings | ⌘, for rows or bubbles, light or dark, 24 themes and your own from three colours, to share as a line of text, notifications, opening at login. Your profile and picture, password, two-step sign-in, devices |
| Messages | Markdown, code, tables, pictures, link previews, reactions, replies, the New line, older messages as you scroll. Editing (arrow up for the last one) and what a message said before, copying as text, Markdown or link. Words are marked by dragging, two clicks for a word, three for a paragraph, and copied with ⌘C. Films and sounds play in the message, a PDF shows its first page, and every file opens in Quick Look and can be saved. Rows everywhere, or bubbles in chats if you like them |
| Around a channel | Its files, its pinned messages and a search in it, as tabs above the messages; star and mute beside its name |
| Writing | Marks, emoji with search, skin tones and the server's own, `@` `~` `:` `/` suggestions, files by button, paste or drop, shown at once with how far they are, priority, drafts kept on the server |
| Typing | Who writes, above the box and in the sidebar |
| Threads | Beside the channel, the message it is about on its own plate. Following can be turned on and off |
| Offline | What was read stays readable. A message waits and goes once there is a connection |
| Notifications | By your Mattermost settings |

Not there: calls, Boards, several servers at once, SSO, updating by itself. What comes next is in the [product design](docs/product-design.md).

## Build it

You need Xcode 27 and [rustup](https://rustup.rs), which fetches the Rust version in `rust/rust-toolchain.toml` by itself. The first build takes about four minutes.

```bash
./scripts/run_local.sh                    # build, sign and open
./scripts/run_local.sh release --sample   # with made-up messages, without a server
./scripts/check.sh                        # every check
```

## Documentation

- [Architecture and data](docs/architecture.md)
- [Design](docs/design.md): colours, type, parts, movement
- [Development and testing](docs/development.md), with the speed limits
- [Releasing](docs/releasing.md)
- [Product design](docs/product-design.md) and the [chosen features](docs/features.md)
- [Workflow](docs/workflow.md) and the [project skills](.agents/skills/README.md) for coding agents
- [Changes](CHANGELOG.md), [contributing](CONTRIBUTING.md), [code of conduct](CODE_OF_CONDUCT.md), [security](SECURITY.md)

## Take part

Bugs, ideas and pull requests are welcome, and so are forks. [CONTRIBUTING.md](CONTRIBUTING.md) has the way from a fork to a pull request.

## Licence

[MIT](LICENSE). Parts by others and their licences are in [rust/LICENSES](rust/LICENSES/README.md).

Matter Moka is not affiliated with Mattermost, Inc. Mattermost is a trademark of Mattermost, Inc.
