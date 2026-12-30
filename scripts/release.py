#!/usr/bin/env python3
"""Owner-run release PR and publication for Matter Moka."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from datetime import date

from release_github import (OWNER, REPO, URL, check_owner, check_remote, gh, git,
                            push, require, run, write_github)

ROOT = Path(__file__).resolve().parents[1]
FILES = {"VERSION", "CHANGELOG.md", "rust/Cargo.toml", "rust/Cargo.lock"}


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


def prepare(version, previous, base, branch):
    require(version_key(version) > version_key(previous), "Choose a version newer than the latest release.")
    require(Path("VERSION").read_text().strip() == previous, "Finish publishing the current version first.")
    require(not remote_tag(version), "That tag already exists.")
    start = remote_tag(previous)
    require(start and start != base, "No changes since the last release.")
    git("merge-base", "--is-ancestor", start, base)
    changes = git("log", "--first-parent", "--format=- %s", f"{start}..{base}")
    entry = f"## [{version}] - {date.today()}\n\n{changes}"
    changelog = Path("CHANGELOG.md")
    heading = f"## [{previous}]"
    text = changelog.read_text()
    require(heading in text and f"## [{version}]" not in text, "Check the changelog headings.")
    changelog.write_text(text.replace(heading, entry + "\n\n" + heading, 1).rstrip() +
                         f"\n[{version}]: https://github.com/{REPO}/releases/tag/v{version}\n")
    Path("VERSION").write_text(version + "\n")
    bump_workspace(previous, version)
    require(set(git("diff", "--name-only").splitlines()) == FILES, "Unexpected release changes.")
    run("./scripts/check.sh", "names", "licences")
    git("diff", "--check")
    title = f"🛠build(release): {version}"
    git("add", "--", *sorted(FILES))
    git("commit", "-m", title)
    ref = f"refs/heads/{branch}"
    if git("ls-remote", "--heads", "origin", ref):
        git("fetch", "--no-tags", "origin", ref)
        require(git("rev-parse", "FETCH_HEAD^{tree}") == git("rev-parse", "HEAD^{tree}"),
                f"{branch} already exists with other changes. Review it before continuing.")
    else:
        push(f"HEAD:{ref}")
    open_prs = pulls(branch, "open")
    if open_prs:
        print(open_prs[0]["url"])
    else:
        print(write_github("pr", "create", "--base", "main", "--head", branch, "--title", title,
                           "--body", entry + "\n\nChecked names and licences. Publication is a separate owner command."))


def pulls(branch, state):
    rows = json.loads(gh("pr", "list", "--base", "main", "--head", branch, "--state", state,
                         "--json", "author,mergedBy,mergeCommit,isCrossRepository,url"))
    return [p for p in rows if not p["isCrossRepository"] and p["author"]["login"] == OWNER]


def publish(version, previous, base, branch):
    require(version_key(version) > version_key(previous), "Already released or older than the latest release.")
    prs = pulls(branch, "merged")
    require(len(prs) == 1 and (prs[0]["mergedBy"] or {}).get("login") == OWNER,
            "Expected one release PR opened and merged by the owner.")
    commit = prs[0]["mergeCommit"]["oid"]
    git("merge-base", "--is-ancestor", commit, base)
    require(len(git("show", "-s", "--format=%P", commit).split()) == 1, "Expected a squash commit.")
    require(set(git("diff", "--name-only", commit + "^", commit).splitlines()) == FILES,
            "Release PR must change only the four version and changelog files.")
    require(git("show", commit + "^:VERSION") == previous, "Previous version mismatch.")
    git("checkout", "--quiet", "--detach", commit)
    require(Path("VERSION").read_text().strip() == version, "Wrong release version.")
    workspace(version)
    section = Path("CHANGELOG.md").read_text().split("\n## ", 2)
    require(len(section) == 3 and section[1].startswith(f"[{version}] - "), "Missing release notes.")
    notes = section[1].partition("\n")[2].strip()
    require(notes, "Empty release notes.")
    tag = "v" + version
    require(remote_tag(version) in (None, commit), "A different commit already owns this tag.")
    if git("tag", "--list", tag):
        require(git("rev-parse", tag + "^{}") == commit, "Local tag points to a different commit.")
    image = Path("dist") / f"MatterMoka-{version}.dmg"
    output = ROOT / image
    require(not output.exists(), f"Keep the existing {output} safe before retrying.")
    run("./scripts/check.sh")
    run("./scripts/measure.sh")
    run("./scripts/build_dmg.sh")
    run("./scripts/sign-release.sh", str(image), version)
    require(not git("status", "--porcelain"), "Build changed the release checkout.")
    output.parent.mkdir(exist_ok=True)
    os.link(image, output)
    digest = hashlib.sha256(image.read_bytes()).hexdigest()
    print(f"{output}\nSHA-256 {digest}", flush=True)
    if not remote_tag(version):
        if not git("tag", "--list", tag):
            git("tag", "-a", tag, commit, "-m", f"Matter Moka {version}")
        push(f"refs/tags/{tag}:refs/tags/{tag}")
    require(remote_tag(version) == commit, "Tag changed. Publication stopped.")
    git("-C", str(ROOT), "fetch", "--no-tags", "origin", f"refs/tags/{tag}:refs/tags/{tag}")
    body = f"{notes}\n\n**SHA-256** `{digest}`\n"
    write_github("release", "create", tag, str(image), "--verify-tag", "--draft",
                 "--title", f"Matter Moka {version}", "--notes", body)
    draft = json.loads(gh("release", "view", tag, "--json", "isDraft,assets"))
    assets = draft["assets"]
    require(draft["isDraft"] and len(assets) == 1 and assets[0]["name"] == image.name
            and assets[0]["digest"] == "sha256:" + digest and remote_tag(version) == commit,
            "Check the draft on GitHub. The uploaded DMG or tag did not match.")
    print(write_github("release", "edit", tag, "--draft=false", "--latest"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("prepare", "publish"))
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
    base = git("rev-parse", "HEAD")
    require(git("ls-remote", "origin", "refs/heads/main").split()[0] == base,
            "Update main with git pull --ff-only first.")
    previous = gh("release", "view", "--json", "tagName", "--jq", ".tagName").removeprefix("v")
    version_key(previous)
    identity = {field: git("config", "--get", field) for field in ("user.name", "user.email")}
    plans = ROOT / "plans"
    plans.mkdir(exist_ok=True)
    with (plans / "release.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        with tempfile.TemporaryDirectory(dir=plans) as folder:
            git("clone", "--quiet", "--no-hardlinks", "--no-checkout", "--single-branch",
                "--branch", "main", str(ROOT), folder)
            os.chdir(folder)
            git("remote", "set-url", "origin", URL)
            check_remote()
            for field, value in identity.items():
                git("config", "--local", field, value)
            git("checkout", "--quiet", "--detach", base)
            action = prepare if args.command == "prepare" else publish
            try:
                action(args.version, previous, base, "release/" + args.version)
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
