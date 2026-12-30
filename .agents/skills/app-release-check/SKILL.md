---
name: app-release-check
description: The person runs /app-release-check before building a DMG to install. Reads every change since the last version, runs the checks, lists what to try, and builds only after a yes.
disable-model-invocation: true
argument-hint: "[version]"
---

# Release check

Follow [docs/releasing.md](../../../docs/releasing.md); this adds the order and the stops.

1. On the base branch, with nothing uncommitted. Find the commit that last changed `VERSION` and read every commit after it.
2. Say in plain words what changes for the person, and warn about: a change of the signing identity or bundle ID (macOS takes it for another app and asks for permissions again), a migration of the message database that an older version cannot read, a new permission.
3. Run `./scripts/check.sh`.
4. List what to try by hand, newest risk first, always with: still signed in, a message sent and received, a draft kept through quit and reopen.
5. Ask for a yes on the version. Then change `VERSION`, the version in `rust/Cargo.toml` and `CHANGELOG.md`, build with `./scripts/build_dmg.sh`, and give the path of the DMG. Never install, publish or push it.
