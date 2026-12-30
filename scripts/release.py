#!/usr/bin/env python3
"""Build, sign and publish one version from the official main branch."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from release_github import (URL, check_owner, check_remote, gh, git,
                            publish_draft, push_tag, require, run, write_github)

ROOT = Path(__file__).resolve().parents[1]
VERSION_FILES = {"VERSION", "rust/Cargo.toml", "rust/Cargo.lock"}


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


def build(version, commit):
    image = Path("dist") / f"MatterMoka-{version}.dmg"
    output = ROOT / image
    require(not output.exists(), f"Keep the existing {output} safe before retrying.")

    # Only the disposable checkout gets the release version. The tag stays
    # on the original main commit, with no extra version commit.
    defaults = Path("VERSION").read_text().strip()
    version_key(defaults)
    Path("VERSION").write_text(version + "\n")
    bump_workspace(defaults, version)
    changed = set(git("diff", "--name-only", "HEAD").splitlines())
    require(changed <= VERSION_FILES, "Unexpected changes while setting the build version.")
    stamped = git("diff", "--binary", "HEAD")
    run("./scripts/check.sh")
    run("./scripts/build_dmg.sh")
    run("./scripts/sign-release.sh", str(image), version)
    require(git("rev-parse", "HEAD") == commit and git("diff", "--binary", "HEAD") == stamped
            and not git("ls-files", "--others", "--exclude-standard"),
            "Build changed the release checkout.")
    return image


def publish(version, previous, commit):
    tag = "v" + version
    require(not remote_tag(version) and not git("-C", str(ROOT), "tag", "--list", tag),
            "This version tag already exists. Inspect the tag and any draft before retrying.")
    notes = release_notes(previous, commit)
    print(f"Building {tag} from main at {commit}", flush=True)
    image = build(version, commit)
    output = ROOT / image
    # Only upload from the private build directory. Another process can
    # change the local copy as soon as it appears in dist/.
    digest = hashlib.sha256(image.read_bytes()).hexdigest()
    output.parent.mkdir(exist_ok=True)
    require(not output.parent.is_symlink(), "Expected a local dist directory.")
    with image.open("rb") as source, output.open("xb") as saved:
        shutil.copyfileobj(source, saved)
    require(hashlib.sha256(output.read_bytes()).hexdigest() == digest, "Local image changed.")
    print(f"{output}\nSHA-256 {digest}", flush=True)

    require(latest_version() == previous, "Another release was published during the build.")
    git("tag", "-a", tag, commit, "-m", f"Matter Moka {version}")
    push_tag(tag)
    require(remote_tag(version) == commit, "Tag changed. Publication stopped.")
    git("-C", str(ROOT), "fetch", "--no-tags", "origin", f"refs/tags/{tag}:refs/tags/{tag}")
    body = f"{notes}\n\n**SHA-256** `{digest}`\n"
    write_github("release", "create", tag, str(image), "--verify-tag", "--draft",
                 "--title", f"Matter Moka {version}", "--notes", body)
    draft = json.loads(gh("release", "view", tag, "--json", "databaseId,isDraft"))
    require(draft["isDraft"] and remote_tag(version) == commit, "Check the draft and its tag.")
    require(latest_version() == previous, "Another release was published. Check the draft.")
    print(publish_draft(draft["databaseId"], tag, image.name, digest))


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
    require(git("branch", "--show-current") == "main" and not git("status", "--porcelain"),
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
                publish(args.version, previous, commit)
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
