# Releasing and installing

## Once

```bash
./scripts/create-signing-identity.sh
```

macOS asks for the login password. Then export **Matter Moka Signing** from Keychain Access, My Certificates, and keep it somewhere safe. Another certificate would make every Mac ask for permissions again.

## A version

Contributors open [ordinary pull requests](../CONTRIBUTING.md#a-pull-request). Only the owner, `danh121097`, runs a release from the signing Mac. The signing key stays in the login Keychain. A merge alone never starts a release.

Use a clean `main` checkout of the official repository, Python 3.9 or later and GitHub CLI authenticated as the owner. Have the [build tools](development.md#prerequisites) and locked dependencies available first. Cargo runs offline.

Choose a new stable version and run the command once. After 1.0.1, use 1.0.2 for fixes, 1.1.0 for compatible features or 2.0.0 for an incompatible change.

```bash
./scripts/release.py 1.0.2
```

Running this command authorizes the following steps, including the squash merge and publication.

1. Fetch the latest `main` into a temporary clone. A clean local branch may be behind. Unpublished local commits stop the release.
2. Update `VERSION`, `CHANGELOG.md`, `rust/Cargo.toml` and the workspace packages in `rust/Cargo.lock`. The changelog and the GitHub release use the same commit titles since the last published tag. Run the full checks, build the DMG, verify the app version and **Matter Moka Signing** certificate, then sign the image.
3. Push the release branch, open a PR into `main` and wait for **Names and licences** and GitHub merge requirements. Squash merge the tested revision without bypassing branch protection. This adds one commit to `main`. A changed base or PR head stops publication.
4. Verify the merge has the expected parent and exactly the files used for the build. Tag that squash commit, save the image in `dist/` and upload a separate copy to a draft. Publish only after verifying the uploaded SHA-256. Fast-forward the local checkout if it is still clean and untouched.

If checks fail, inspect the PR before trying again. Run [performance measurements](development.md#performance) separately when needed. See [GitHub Releases](https://github.com/danh121097/matter-moka/releases) for published downloads.

## If publication stops

Before merging, the command saves the signed image, checksum and PR details in `plans/release-v<version>/` on this Mac. After a network interruption, check the PR and any draft, then rerun the same command in this checkout. It verifies the saved image and PR again and can continue an accepted merge or upload without duplicating it. A successful publication clears this local recovery folder.

Leave an unexpected branch, tag or draft in place for inspection. If a different image already exists in `dist/`, move it somewhere safe before retrying. A changed or closed PR needs review before starting over. A local update failure after publication leaves the GitHub release intact.

## On another Mac

No Apple Developer account is needed. The app is not known to Apple, so each person allows it once:

1. Drag Matter Moka into Applications and open it. macOS refuses.
2. **System Settings › Privacy & Security**, scroll down, **Open Anyway**.
3. Open it again and sign in. The session is kept encrypted on that Mac, for that person only, and an update does not ask for anything about it.

A Mac managed by a company may forbid step 2. Then it takes a Developer ID and Apple's notarization, 99 USD a year.

There is no update by itself yet: a new version is a new DMG, dragged over the old one. Messages, drafts and the session stay.
