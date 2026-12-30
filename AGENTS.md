# AGENTS.md

Rules for anyone, person or agent, working in this repo. `CLAUDE.md` imports this file. The global instructions still apply; where they differ, this file wins.

## Product

Matter Moka is a Mattermost client for macOS, for anybody whose team uses Mattermost. What runs is in [docs/architecture.md](docs/architecture.md), what is planned and decided in [docs/product-design.md](docs/product-design.md), how it looks in [docs/design.md](docs/design.md). macOS only: no phone, web, Linux or Windows code.

## Layout

- Swift imports point one way: `Sources/App` → `Sources/Features/*` → `Sources/Core/*`. A feature never imports another feature; what two need moves to Core.
- Only `ChatCore` imports `ChatBridge`. `Sources/Core/ChatBridge*` and `Generated/` are written by `scripts/build-core.sh`; never edit them.
- Rust: `chat-bridge` → `chat-sync` → the others. What Mattermost data means is decided in Rust, how it looks in Swift.
- Tests are in `Tests/<Target>Tests`, and beside the code in Rust.
- Keep the bundle ID, the signing identity, the Keychain service name and the data folder. Changing one signs people out or loses their drafts.
- The core was taken from another project under the MIT licence. Its licence text and those of the libraries stay in `rust/LICENSES` and in the app; its name and its owner's appear nowhere else. After a change of `Cargo.lock` run `scripts/licences.py`. `scripts/check.sh` watches both.

## Commands

```bash
./scripts/check.sh                    # every check, in parallel
cargo test -p chat-bridge             # in rust/: the tests of what you touched
swift test --filter <Suite>
./scripts/run_local.sh                # build, sign and open the app
./scripts/measure.sh                  # what a release build costs
PICTURES=<folder> swift test --filter Pictures   # every screen as a file, light and dark
```

After a change in `rust/`, run `./scripts/build-core.sh` before `swift build`. An agent never signs in to a real server, and never runs a test against one that people use.

## Quality bar

The app is open all day, so every change keeps these. A review checks them, and a change that has to break one says so in `docs/` with the reason. The limits: [docs/development.md](docs/development.md#performance).

- **Light.** About 80 MB with the window open. What nobody looks at is not kept, read or drawn.
- **Idle means idle.** No timer, animation or poll while nothing happens. Each one has an owner that ends it.
- **Smooth.** The main actor only draws: no file, decoding, layout of many rows or walk over a history on it. Nothing the size of the window is a gradient, a blur or a mask.
- **Never lost, never twice.** A message or draft survives a quit, a crash and a lost connection, and is sent once.
- **Alive.** Everything that changes on a screen moves, and every click shows its result before the server has answered.
- **Native.** The system control, material, font and symbol before one of our own. No web view.
- **Clean.** A change takes out what it leaves unused. One concern per file, one owner per fact, no code that only a test calls.
- **Written once.** The second place that needs the same thing gets the first one, never a copy.
- **Proven.** A bug is reproduced before it is fixed, a claim about speed is measured.

## Workflow

- A change goes `/app-grill` → `/app-spec` → `/app-implement` → `/app-verify` → `/app-land`; `/app-ship` runs the last four as one. The why and the steps: [docs/workflow.md](docs/workflow.md).
- A change with no behaviour change starts at `/app-implement`.
- Decisions go into `docs/` before the code that builds on them, as current fact with the trade-off.
- Agents use `claude/<slug>` or `codex/<slug>` in a separate worktree under `.claude/worktrees/` from the current project base. Human contributors can use their own topic branch names and checkout.
- `plans/` always means the one in the main checkout, out of git. Tickets, notes and pictures of a change go in `plans/<slug>/`.

## Git

- Commit only when the person asks, or inside a workflow skill they typed. Push only when they say push.
- `main` is the default and only long-lived branch. Follow [GitHub Flow](docs/workflow.md#github-flow). Push only a topic branch and use a pull request with squash merge into `main`. Release tags identify published builds.
- Commit format: Conventional Commits with an emoji and no AI references.

## Ask first

A download (say what, from where, how big), a new package or crate, a new permission prompt, anything that sends data elsewhere than the person's own server, and anything that deletes messages or drafts.

## Skills

Project skills are in `.agents/skills/`, listed in its [README](.agents/skills/README.md); `.claude/skills` links to it. Ours are named `app-<name>` and win over the Swift ones from GitHub where they differ.
