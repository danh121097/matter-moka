# Architecture

What runs now. What is planned is in the [product design](product-design.md).

## The two halves

```mermaid
flowchart LR
  S["Mattermost server"] <--> A["chat-api<br/>REST, WebSocket"]
  A <--> Y["chat-sync<br/>one engine per account"]
  Y <--> D["chat-store<br/>SQLite, pictures"]
  Y --> B["chat-bridge<br/>rows, differences"]
  B -- "events, once a frame" --> C["ChatCore (Swift)"]
  C -- "send, open, seen" --> B
  C --> F["Features<br/>SwiftUI, AppKit"]
```

Rust decides what Mattermost data means: who may do what, what is unread, what a message says. Swift draws it and tells Rust what the person did. They are joined by [UniFFI](https://mozilla.github.io/uniffi-rs/) in one static library, so there is one process and no copy of the state in between.

| Rust crate | Does |
| --- | --- |
| `chat-api` | Requests, the WebSocket and its reconnects |
| `chat-sync` | The engine: loads, catches up after a gap, sends what waits. The only writer of the database |
| `chat-store` | SQLite with full-text search, the outbox, drafts, pictures under a limit |
| `chat-model` | Rules: sidebar order, permissions, system messages, emoji, links |
| `chat-markdown` | Mattermost's Markdown as a tree |
| `chat-notify` | Whether an event is worth a notification, by the person's settings |
| `chat-bridge` | Everything Swift sees |

| Swift target | Does |
| --- | --- |
| `MatterMoka` (`Sources/App`) | The window, the session, notifications |
| `ConversationFeature` | Messages, writing, threads |
| `PlacesFeature` | The sidebar, its menus, the person and their status |
| `FindingFeature` | ⌘K, who a new conversation is with, channels to join or make, and the people of one |
| `SettingsFeature` | The settings: general, profile, security |
| `SignInFeature` | Server, password, code |
| `ChatCore` | `ChatStore` for an account, `ConversationStore` for an open place, `Pictures`, `EmojiCatalog` |
| `ChatLooks`, `DesignSystem` | Shared looks, the emoji picker, what the person chose for this Mac; [design](design.md) |
| `SystemAccess` | The saved session, opening at login |

## From an event to the screen

1. The engine reports changes. The bridge's one thread gathers them for 8 ms, one frame at 120 Hz.
2. It makes rows: text as spans with their look, days, the New line, who starts a group. It compares them with the rows it sent before and sends only the difference.
3. Swift decodes pictures on that same thread and hands everything to the main actor through a mailbox. However much arrives while the main actor is busy, it is one delivery.
4. `MessageListController` shares the conversation’s rows once it has applied all pending changes. It measures more than 250 rows off the main thread in batches, keeping heights and the layouts near the reading position. Within one measurement, up to 256 different rows can supply heights for later matches. The text, formatting, group position, files, link, reactions and presence of replies must match. Only sent messages without cards or truncated content qualify. Roots and visible layouts are measured separately. Bubbles need their own measurement because the time can wrap. Opening or closing a thread can reuse the heights for the previous width until a message changes. This costs one more number per row and saves measuring the history again.
5. An `NSTableView` shows them. Each row is one view that draws finished lines of text. A large photo below the text can wait on a solid layer, saving a full-size bitmap until the photo arrives.

A list that starts over is marked as such, so steps meant for an earlier visit to the same channel are dropped instead of applied to the wrong rows.

Drafts have two queues to cross. The bridge ignores older changes for that composer until the engine reports its local saves. Each local save also advances a counter, so Swift can discard an earlier change already waiting in its mailbox. The counter lives only for that session. SQLite compares draft timestamps across devices. Clearing a draft leaves its channel, thread and timestamp in an empty row. The clear wins a tie, so an older copy cannot bring back the text or files after a restart. The next local edit advances past the clear, even if the clock is behind. Each cleared composer costs one such row until its next edit or sign-out.

Each edit history response, including an error, carries the message ID. Only the message selected for the history sheet can update it.

## Reading

Opening a channel marks nothing. The list reports the newest message in sight while the window is in front. Once the last one was seen, the server is told. A channel left half-way is marked unread from the first message that was not seen.

## Sending

A message is written to the outbox before it is sent, under an id the app makes. It shows at once and paler until the server has it. The row keeps its key when the server gives it another id, so nothing jumps. Without a connection it waits, also through a quit. When the server refuses it, the row says why, with **Try again** and **Delete**. Attached files are uploaded from their place on the Mac before the message goes.

The WebSocket echo and the HTTP response can arrive in either order. A channel refresh can also bring the post before either of them. Once the post is stored, confirmation links the pending ID if needed and can fill in missing file details for the same version. This preserves replies and reactions that arrived in between. Only the first confirmation tells the app the message was sent.

A line that starts with `/` is a command and is not kept: it runs now or comes back into the box with the reason.

## Files of messages

Pins, files and a search belong to `ChannelShelf`. The bridge keeps the messages of one shelf, the open one, because names may arrive after them, and numbers each search, so that a late answer to an earlier one is dropped.

A file is fetched when it is opened or saved, into a folder in the caches that only this person can read, and the folder goes when the app quits or the session ends. A still of a film and the first page of a PDF need the file too, so those are fetched when they come into sight, three at a time and up to 32 MB each; larger ones wait for a click, an office document or a picture in SVG come from macOS, and the first lines of code and other words are drawn by the app (`FirstLines`), so no page or script is ever run for a preview. Quick Look shows a file and AVKit plays it, so no file is ever run. One film or sound plays at a time, and it stops when its conversation is left.

What goes from this Mac is shown from this Mac: a picture stands in its message at once with a ring for how much is sent, and keeps standing there when the server has given it an id. Saving copies it to where the person says, which needs no permission of macOS for the Downloads folder.

The server reads the page a link leads to when the message is sent. When it got nothing, as from a site that was slow just then, the app asks the server once more (`POST opengraph`) for messages of the last 30 days. The app itself never asks that site. Mattermost 10.6 does not have that request and answers 404, so there such a link stays without a preview.

## Settings

Notifications, status and presence are Mattermost's own settings, so they hold on every device. The server replaces the whole map of notification settings, so the app changes them only once it has them all. How things look belongs to this Mac.

A change of the account counts only once the server has confirmed it: the form says so then, or why not. Passwords and the key for an authenticator app are never written down, and are let go when the page is left. Mattermost does not tell which session is the one in use, so the list of devices does not mark this Mac.

## Data on the Mac

| What | Where | Until |
| --- | --- | --- |
| Session token, server, name | `session.sealed` in the data folder, or the login Keychain (`Matter Moka session`) on a Mac without a Secure Enclave | Sign-out, or the server ends the session |
| Messages, drafts, what waits to be sent | `~/Library/Application Support/Matter Moka/accounts` | Sign-out |
| Pictures, files | `~/Library/Caches/Matter Moka/media` | Sign-out, or the limit. The oldest go first |
| Pasted pictures | `~/Library/Caches/Matter Moka/Pasted` | Two weeks |
| Colour, light or dark, rows or bubbles, last channel, last server, favourite emoji | The app's settings | |

The session is encrypted with a key that is made in the Secure Enclave and never leaves it, so a copy of the file is worth nothing on another Mac. It is not in the Keychain because macOS ties an item there to one exact build of an app that has no team of Apple's, and asks for the password of the Mac after every update. The price: another program that runs as the same person could use the file, which the Keychain would have asked about. Such a program can read the messages on this Mac anyway. With a Developer ID the Keychain would be the better place again. A session that is still in the Keychain is moved to the file at the next start, and `session.moved` says from then on that the Keychain is not asked again.

The folders are open to this user of the Mac only. The database is not encrypted by itself; FileVault protects a lost Mac. Password and code are sent once and never kept. When the server ends the session, messages and drafts stay for the next sign-in.

Nothing goes anywhere but to the person's server, with one exception: the picture of a link preview is on another site. It comes through the server's image proxy when that is on; otherwise the app asks that site itself, without the session, as Mattermost's own apps do. Addresses in messages open in the browser, only `http`, `https` and `mailto`, and only on a click.

## Where the core comes from

The six crates other than `chat-bridge` were taken from an MIT project and renamed; see [AGENTS.md](../AGENTS.md#layout). Changed on the way: the code for other systems, phones and the web was cut, sounds and showing notifications moved to Swift, link scheme, folders and user agent are the app's own. Everything else is as it was, so that later fixes can be taken over as a diff.

## Not there yet

One account at a time. No page for mentions. No calls and no Boards. No update by itself. What is planned has its phase in the [product design](product-design.md).
