---
name: app-deps-update
description: Use when adding, updating or removing a Swift package, a Rust crate, the core itself or an outside skill.
---

# Packages, crates and outside skills

**Add** only when a system framework cannot do it and writing it is a real job. Ask the person first, with: what it does, licence, size, last release, number of maintainers, what it downloads or runs, and the best alternative.

- GPL code cannot go into this app, not even a copied function. The licence texts in `rust/LICENSES` stay, in the repository and in the app; `./scripts/licences.py` writes the list of the libraries again after `Cargo.lock` changed.
- Pin a package to a version in `Package.swift` and commit `Package.resolved`. A crate goes into `[workspace.dependencies]` of `rust/Cargo.toml`, and `Cargo.lock` is committed.
- Keep it behind a protocol in Core, so it can be replaced.

**Update** one at a time: read the changelog, and run `./scripts/check.sh`. A newer core is taken as a diff of the crates it touches, read whole, renamed by the rules of [docs/architecture.md](../../../docs/architecture.md#where-the-core-comes-from), and tested before anything builds on it.

**Outside skills** are listed with their commit in the [skills README](../README.md#from-github). To update one, read the whole diff first, keep it as text with no scripts, and change the commit there.
