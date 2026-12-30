#!/usr/bin/env python3
"""Build, sign and publish one version from the official main branch."""
import argparse
import fcntl
import json
import os
from datetime import date
from pathlib import Path
import re
import subprocess
import tempfile

from release_github import (REPO, URL, check_owner, check_remote, gh, git,
                            publish_draft, push, require, run, write_github)
from release_pr import merge_release, open_release
import release_state

ROOT = Path(__file__).resolve().parents[1]
VERSION_FILES = {"VERSION", "CHANGELOG.md", "rust/Cargo.toml", "rust/Cargo.lock"}


def version_key(version):
    require(re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version),
            "Choose a stable version such as 1.0.2.")
    return tuple(map(int, version.split(".")))


def remote_tag(version):
    ref = f"refs/tags/v{version}"
    lines = git("ls-remote", "origin", ref, ref + "^{}").splitlines()
    refs = {name: sha for sha, name in (line.split() for line in lines)}
    return refs.get(ref + "^{}", refs.get(ref))


def workspace(version):
    data = json.loads(run("cargo", "metadata", "--offline", "--locked", "--no-deps",
                          "--format-version", "1", cwd="rust", capture=True))
    packages = data["packages"]
    require(packages and all(p["version"] == version for p in packages), "Wrong Cargo version.")
    return {p["name"] for p in packages}


def bump_workspace(old, version):
    packages = workspace(old)
    manifest = Path("rust/Cargo.toml")
    lock = Path("rust/Cargo.lock")
    key = f'version = "{old}"'
    updated = f'version = "{version}"'
    header = "[workspace.package]\n"
    require(header + key in manifest.read_text(), "Unexpected workspace manifest.")
    manifest.write_text(manifest.read_text().replace(header + key, header + updated, 1))
    entries = lock.read_text().split("[[package]]")
    for i, entry in enumerate(entries):
        if 'source = ' in entry:
            continue
        match = re.search(r'^name = "([^"]+)"$', entry, re.M)
        if match and match[1] in packages:
            require(key in entry, "Wrong local crate version in Cargo.lock.")
            entries[i] = entry.replace(key, updated, 1)
            packages.remove(match[1])
    require(not packages, "Workspace crates missing from Cargo.lock.")
    lock.write_text("[[package]]".join(entries))
    workspace(version)
    run("./scripts/licences.py")


def latest_version():
    previous = gh("release", "view", "--json", "tagName", "--jq", ".tagName").removeprefix("v")
    version_key(previous)
    return previous


def release_notes(previous, commit):
    start = remote_tag(previous)
    require(start and start != commit, "No changes since the last release.")
    git("merge-base", "--is-ancestor", start, commit)
    return git("log", "--first-parent", "--format=- %s", f"{start}..{commit}")


def prepare(version, previous, base, notes):
    require(Path("VERSION").read_text().strip() == previous,
            "Main and the latest release differ. Inspect any unfinished release first.")
    log = Path("CHANGELOG.md")
    text = log.read_text()
    heading = f"## [{previous}]"
    require(heading in text and f"## [{version}]" not in text, "Unexpected changelog headings.")
    entry = f"## [{version}] - {date.today()}\n\n{notes}\n\n"
    link = f"[{version}]: https://github.com/{REPO}/releases/tag/v{version}"
    log.write_text(text.replace(heading, entry + heading, 1).rstrip() + "\n" + link + "\n")
    Path("VERSION").write_text(version + "\n")
    bump_workspace(previous, version)
    require(set(git("diff", "--name-only", "HEAD").splitlines()) == VERSION_FILES,
            "Expected only the four release files to change.")
    git("diff", "--check")
    git("add", "--", *sorted(VERSION_FILES))
    tree = git("write-tree")
    git("commit", "-m", f"🛠build(release): {version}")
    commit = git("rev-parse", "HEAD")
    require(git("show", "-s", "--format=%P %T", commit) == f"{base} {tree}"
            and not git("status", "--porcelain", "-uall"), "Unexpected release commit.")
    return commit


def build(version, commit, image):
    output = ROOT / image
    require(not output.exists(), f"Keep the existing {output} safe before retrying.")
    run("./scripts/check.sh")
    run("./scripts/build_dmg.sh")
    run("./scripts/sign-release.sh", str(image), version)
    require(git("rev-parse", "HEAD") == commit and not git("status", "--porcelain", "-uall"),
            "Build changed the release checkout.")


def sync_local(local, commit, tag):
    git("-C", str(ROOT), "fetch", "--no-tags", "origin",
        "refs/heads/main:refs/remotes/origin/main", f"refs/tags/{tag}:refs/tags/{tag}")
    if (git("-C", str(ROOT), "branch", "--show-current") == "main"
            and git("-C", str(ROOT), "rev-parse", "HEAD") == local
            and not git("-C", str(ROOT), "status", "--porcelain", "-uall")):
        git("-C", str(ROOT), "merge", "--ff-only", "--no-overwrite-ignore", commit)
    else:
        print("Local checkout changed. Left it untouched. Fast-forward main when ready.")


def publish(version, previous, base, local):
    tag = "v" + version
    image = Path("dist") / f"MatterMoka-{version}.dmg"
    folder = ROOT / "plans" / f"release-{tag}"
    resuming = folder.exists()
    if resuming:
        record = release_state.restore(folder, image, previous, version)
        run("./scripts/sign-release.sh", str(image), version, "--verify-only")
        notes = release_notes(previous, record["base"])
    else:
        require(not remote_tag(version) and not git("-C", str(ROOT), "tag", "--list", tag),
                "This version tag already exists. Inspect the tag and any draft before retrying.")
        notes = release_notes(previous, base)
        candidate = prepare(version, previous, base, notes)
        print(f"Building {tag} on top of main at {base}", flush=True)
        build(version, candidate, image)
        digest = release_state.digest(image)
        require(latest_version() == previous and not remote_tag(version),
                "Release or tag changed during the build.")
        record = open_release(version, base, candidate, notes)
        record.update(previous=previous, version=version, digest=digest)
        release_state.save(folder, image, record)

    commit = merge_release(record, resuming)
    digest = record["digest"]
    require(release_state.digest(image) == digest, "Signed image changed.")
    release_state.save_local(image, ROOT / image, digest)
    require(latest_version() == previous, "Another release was published during the build.")
    existing = remote_tag(version)
    if existing:
        require(resuming and existing == commit, "Unexpected version tag. Publication stopped.")
    else:
        git("tag", "-a", tag, commit, "-m", f"Matter Moka {version}")
        push("origin", f"refs/tags/{tag}:refs/tags/{tag}")
    require(remote_tag(version) == commit, "Tag changed. Publication stopped.")
    body = f"{notes}\n\n**SHA-256** `{digest}`\n"
    draft = upload_draft(tag, image, body, existing)
    require(draft["isDraft"] and remote_tag(version) == commit, "Check the draft and its tag.")
    require(latest_version() == previous, "Another release was published. Check the draft.")
    print(publish_draft(draft["databaseId"], tag, image.name, digest))
    try:
        release_state.clear(folder, image)
    except OSError:
        print(f"Release published. Check the remaining files in {folder}.")
    try:
        sync_local(local, commit, tag)
    except (OSError, subprocess.CalledProcessError):
        print("Release published. Local update failed. Check the checkout before pulling main.")


def upload_draft(tag, image, body, existing):
    if existing:
        releases = json.loads(gh("release", "list", "--limit", "100", "--json", "tagName,isDraft"))
        matches = [release for release in releases if release["tagName"] == tag]
        if matches:
            require(len(matches) == 1 and matches[0]["isDraft"], "Check the existing release.")
            return json.loads(gh("release", "view", tag, "--json", "databaseId,isDraft"))
    write_github("release", "create", tag, str(image), "--verify-tag", "--draft",
                 "--title", f"Matter Moka {tag[1:]}", "--notes", body)
    return json.loads(gh("release", "view", tag, "--json", "databaseId,isDraft"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", help="stable version without the v prefix")
    args = parser.parse_args()
    version_key(args.version)
    os.chdir(ROOT)
    for name in ("CHAT_TEST_SERVER", "CHAT_TEST_LOGIN", "CHAT_TEST_PASSWORD", "PICTURES"):
        os.environ.pop(name, None)
    os.environ.update(GH_HOST="github.com", GH_PROMPT_DISABLED="1", CARGO_NET_OFFLINE="true",
                      RUSTUP_AUTO_INSTALL="0")
    require(git("branch", "--show-current") == "main" and not git("status", "--porcelain", "-uall"),
            "Start on a clean main checkout.")
    check_remote()
    check_owner()
    local = git("rev-parse", "HEAD")
    previous = latest_version()
    require(version_key(args.version) > version_key(previous), "Choose a newer stable version.")
    identity = {field: git("config", "--get", field) for field in ("user.name", "user.email")}
    plans = ROOT / "plans"
    plans.mkdir(exist_ok=True)
    with (plans / "release.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        with tempfile.TemporaryDirectory(dir=plans) as folder:
            git("clone", "--quiet", "--no-hardlinks", "--no-checkout", "--single-branch", "--no-tags",
                "--branch", "main", str(ROOT), folder)
            os.chdir(folder)
            git("remote", "set-url", "origin", URL)
            check_remote()
            for field, value in identity.items():
                git("config", "--local", field, value)
            try:
                git("fetch", "--no-tags", "origin", "refs/heads/main")
                commit = git("rev-parse", "FETCH_HEAD^{commit}")
                require(git("merge-base", local, commit) == local,
                        "Local main has unpublished commits. Release stopped.")
                git("checkout", "--quiet", "--detach", commit)
                publish(args.version, previous, commit, local)
            finally:
                os.chdir(ROOT)


if __name__ == "__main__":
    try:
        main()
    except BlockingIOError:
        raise SystemExit("Another release is running.")
    except subprocess.CalledProcessError as error:
        raise SystemExit(f"Release stopped. {error.cmd[0]} exited with {error.returncode}.") from None
    except OSError as error:
        raise SystemExit(f"Release stopped: {error}") from None
