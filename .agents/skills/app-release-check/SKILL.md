---
name: app-release-check
description: The person runs /app-release-check before building a DMG to install. Reads every change since the last version, runs the checks, lists what to try, and builds only after a yes.
disable-model-invocation: true
argument-hint: "[version]"
---

# Release check

Follow [docs/releasing.md](../../../docs/releasing.md); this adds the order and the stops.

1. Start from a clean, current `main`. Read every change since the last published version tag. For a first release, review the full history.
2. Say in plain words what changes for the person, and warn about: a change of the signing identity or bundle ID (macOS takes it for another app and asks for permissions again), a migration of the message database that an older version cannot read, a new permission.
3. Run `./scripts/check.sh`.
4. List what to try by hand, newest risk first, always with: still signed in, a message sent and received, a draft kept through quit and reopen.
5. Confirm the version with the person. If preparation is needed, use a release branch and follow [the version steps](../../../docs/releasing.md#a-version). A local test DMG from that branch is for review only. Build the distribution DMG from the exact merged release commit and report its path. This check does not authorize installing, pushing or publishing anything.
