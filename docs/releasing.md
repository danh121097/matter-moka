# Releasing and installing

## Once

```bash
./scripts/create-signing-identity.sh
```

macOS asks for the login password. Then export **Matter Moka Signing** from Keychain Access, My Certificates, and keep it somewhere safe. Another certificate would make every Mac ask for permissions again.

## A version

1. Start a release branch from the latest `main`. Update `VERSION`, the workspace version in `rust/Cargo.toml`, the workspace entries in `rust/Cargo.lock` and `CHANGELOG.md`. Run `scripts/licences.py` after lockfile changes.
2. Follow [GitHub Flow](workflow.md#github-flow) to squash the release PR into `main`. Record the resulting commit ID.
3. Build from a clean checkout of that exact commit. Run `./scripts/check.sh`, `./scripts/measure.sh` and `./scripts/build_dmg.sh`. Check that the app inside `dist/MatterMoka-<version>.dmg` has the expected version, bundle ID and **Matter Moka Signing** identity.
4. Tag that same commit `v<version>` and publish a GitHub release with the DMG, its SHA-256 and the corresponding section of `CHANGELOG.md`. A later change on `main` belongs to a later release.

## On another Mac

No Apple Developer account is needed. The app is not known to Apple, so each person allows it once:

1. Drag Matter Moka into Applications and open it. macOS refuses.
2. **System Settings › Privacy & Security**, scroll down, **Open Anyway**.
3. Open it again and sign in. The session is kept encrypted on that Mac, for that person only, and an update does not ask for anything about it.

A Mac managed by a company may forbid step 2. Then it takes a Developer ID and Apple's notarization, 99 USD a year.

There is no update by itself yet: a new version is a new DMG, dragged over the old one. Messages, drafts and the session stay.
