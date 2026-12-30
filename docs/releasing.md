# Releasing and installing

## Once

```bash
./scripts/create-signing-identity.sh
```

macOS asks for the login password. Then export **Matter Moka Signing** from Keychain Access, My Certificates, and keep it somewhere safe. Another certificate would make every Mac ask for permissions again.

## A version

Contributors open [ordinary pull requests](../CONTRIBUTING.md#a-pull-request). Only the owner, `danh121097`, runs these commands on the signing Mac. Merging a PR never starts a release. The signing key stays in the login Keychain.

Use a clean `main` checkout of the official repository, Python 3.9 or later and GitHub CLI authenticated as the owner. Both commands use a temporary local clone and run Cargo offline. Have the [build tools](development.md#prerequisites) and locked dependencies available first.

Choose the next stable version. After 1.0.1, use 1.0.2 for fixes, 1.1.0 for compatible features or 2.0.0 for an incompatible change. Replace the example version in both commands.

```bash
git pull --ff-only
./scripts/release.py prepare 1.0.2
```

This pushes `release/1.0.2` and opens a PR into `main`. Review `VERSION`, `rust/Cargo.toml`, the workspace versions in `rust/Cargo.lock` and the changelog drafted from commit titles. Edit the notes in `CHANGELOG.md` on that branch as needed. [Squash merge](workflow.md#github-flow) the owner’s PR when ready.

```bash
git pull --ff-only
./scripts/release.py publish 1.0.2
```

This runs the checks, sample performance measurement and DMG build at the exact squash commit. It verifies the app version and **Matter Moka Signing** certificate, signs the image and saves it in `dist/`. It pushes the version tag and uploads the DMG to a draft. The release goes public only after the uploaded SHA-256 matches the local file. A later change on `main` belongs to a later release.

If publication stops, inspect the tag, local image and any draft before retrying. Keep a verified image safe. The command will not overwrite it or move an existing tag. If a draft already exists, check its asset and digest against the local image before finishing it on GitHub.

## On another Mac

No Apple Developer account is needed. The app is not known to Apple, so each person allows it once:

1. Drag Matter Moka into Applications and open it. macOS refuses.
2. **System Settings › Privacy & Security**, scroll down, **Open Anyway**.
3. Open it again and sign in. The session is kept encrypted on that Mac, for that person only, and an update does not ask for anything about it.

A Mac managed by a company may forbid step 2. Then it takes a Developer ID and Apple's notarization, 99 USD a year.

There is no update by itself yet: a new version is a new DMG, dragged over the old one. Messages, drafts and the session stay.
