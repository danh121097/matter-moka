# Releasing and installing

## Once

```bash
./scripts/create-signing-identity.sh
```

macOS asks for the login password. Then export **Matter Moka Signing** from Keychain Access, My Certificates, and keep it somewhere safe. Another certificate would make every Mac ask for permissions again.

## A version

Contributors open [ordinary pull requests](../CONTRIBUTING.md#a-pull-request). Only the owner, `danh121097`, publishes from the signing Mac. Merging a PR never starts a release. The signing key stays in the login Keychain.

Use a clean `main` checkout of the official repository, Python 3.9 or later and GitHub CLI authenticated as the owner. Have the [build tools](development.md#prerequisites) and locked dependencies available first. Cargo runs offline.

Choose a new stable version and run the command once. After 1.0.1, use 1.0.2 for fixes, 1.1.0 for compatible features or 2.0.0 for an incompatible change.

```bash
./scripts/release.py 1.0.2
```

The command takes a snapshot of GitHub’s `main` in a temporary clone. A clean local branch may be behind, but unpublished local commits stop the release. The tag identifies the snapshot even if another PR lands during the build.

The version argument sets the app and Rust versions in the temporary clone. The tracked `VERSION` and Cargo files keep their development defaults, including in source archives. For published versions and notes, see [GitHub Releases](https://github.com/danh121097/matter-moka/releases). The command creates no release branch, commit or PR.

It runs the checks, builds the DMG, verifies the app version and **Matter Moka Signing** certificate, signs the image and saves it in `dist/`. It pushes only the version tag and uploads the DMG to a draft with commit titles since the last release. The release goes public only after the uploaded SHA-256 matches the local file. Run [performance measurements](development.md#performance) separately when needed.

If publication stops, inspect the tag, local image and any draft before retrying. Keep a verified image safe. The command will not overwrite it or move an existing tag. If a draft already exists, check its asset and digest against the local image before finishing it on GitHub.

## On another Mac

No Apple Developer account is needed. The app is not known to Apple, so each person allows it once:

1. Drag Matter Moka into Applications and open it. macOS refuses.
2. **System Settings › Privacy & Security**, scroll down, **Open Anyway**.
3. Open it again and sign in. The session is kept encrypted on that Mac, for that person only, and an update does not ask for anything about it.

A Mac managed by a company may forbid step 2. Then it takes a Developer ID and Apple's notarization, 99 USD a year.

There is no update by itself yet: a new version is a new DMG, dragged over the old one. Messages, drafts and the session stay.
