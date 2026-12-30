# Contributing

Thank you for looking into it. For a bug, say what you did, what happened and what you expected, with the versions of the app, of macOS and of your Mattermost server. Leave out messages, names and the address of your server, also in pictures: `./scripts/run_local.sh release --sample` opens the app with made-up messages.

Please open an issue before a larger change. The [product design](docs/product-design.md) says what the app will not do.

## Get it running

Fork the repository on GitHub, then:

```bash
git clone https://github.com/<you>/matter-moka.git
cd matter-moka
./scripts/run_local.sh release --sample   # the app with made-up messages, no server needed
```

You need Xcode 27 and [rustup](https://rustup.rs). No Apple account, certificate or key is needed: without the project's certificate the app is signed for your Mac only. More is in [development](docs/development.md).

## A pull request

1. Read [AGENTS.md](AGENTS.md). Its rules hold for people as well, above all the layout and the quality bar.
2. Cut a branch from `develop`, for example `fix/unread-count`. `main` holds what was released and takes changes only from `develop`.
3. After a change in `rust/`, run `./scripts/build-core.sh` before `swift build`.
4. Add the smallest test that proves the change. One for a bug has to fail without the fix.
5. Update the doc that says how it was before.
6. Run `./scripts/check.sh`. GitHub runs the same on your pull request, and all of it has to pass.
7. Open the pull request against `develop`. Small ones are read sooner. It lands as one commit.

To catch up with the project:

```bash
git remote add upstream https://github.com/danh121097/matter-moka.git   # once
git fetch upstream && git rebase upstream/develop
```

Commits follow [Conventional Commits](https://www.conventionalcommits.org) with an emoji: `✨feat(search): find files by name`.

A new package or crate, a new permission prompt, or anything that sends data elsewhere than to the person's own server needs an issue first. Code under the GPL cannot be taken in.

Never test against a server that people work on. A Mattermost in Docker will do; see [development](docs/development.md#tests).

What you contribute is under the [MIT licence](LICENSE). Everybody here follows the [code of conduct](CODE_OF_CONDUCT.md).
