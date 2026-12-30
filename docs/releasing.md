# Releasing and installing

## Once

```bash
./scripts/create-signing-identity.sh
```

macOS asks for the login password. Then export **Matter Moka Signing** from Keychain Access, My Certificates, and keep it somewhere safe. Another certificate would make every Mac ask for permissions again.

## A version

1. Change `VERSION`, the version in `rust/Cargo.toml` and `CHANGELOG.md`. Run `./scripts/check.sh` and `./scripts/measure.sh`.
2. `./scripts/build_dmg.sh` gives `dist/MatterMoka-<version>.dmg`.
3. A pull request from `develop` to `main`. Once it is merged, tag the merge `v<version>` and make a release of it with the DMG, its SHA-256 and the part of `CHANGELOG.md`.

## On another Mac

No Apple Developer account is needed. The app is not known to Apple, so each person allows it once:

1. Drag Matter Moka into Applications and open it. macOS refuses.
2. **System Settings › Privacy & Security**, scroll down, **Open Anyway**.
3. Open it again and sign in. The session is kept encrypted on that Mac, for that person only, and an update does not ask for anything about it.

A Mac managed by a company may forbid step 2. Then it takes a Developer ID and Apple's notarization, 99 USD a year.

There is no update by itself yet: a new version is a new DMG, dragged over the old one. Messages, drafts and the session stay.
