"""A temporary Git remote and local stand-ins for GitHub and macOS tools."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


SCRIPTS = Path(__file__).resolve().parents[1]


def tool(path, code):
    path.write_text("#!/bin/bash\nset -eu\n" + code + "\n")
    path.chmod(0o755)


def simulate_pr():
    """Use the same real local Git remote for PR status and squash merges."""
    home = Path(os.environ["HOME"])
    mode = os.environ.get("PR_MODE")
    command = sys.argv[2]
    if command in ("create", "merge"):
        with (home / "actions").open("a") as events:
            print(command, file=events)
    owner = {"login": "danh121097", "id": 43672278}
    branch = "release/" + os.environ.get("APP_VERSION_EXPECTED", "1.0.2")
    opened, merged = home / branch.replace("/", "-"), home / "squash"

    def git(*args):
        return subprocess.check_output(
            ["git", "-C", str(home / "origin"), "-c", "user.name=GitHub", "-c",
             "user.email=github@example.invalid", *args], text=True).strip()

    if command == "list":
        print(json.dumps([{"number": 5, "isCrossRepository": False}] if opened.exists() and not merged.exists() else []))
        return
    if command == "create":
        assert sys.argv[sys.argv.index("--base") + 1] == "main"
        assert sys.argv[sys.argv.index("--head") + 1] == branch
        opened.write_text(git("rev-parse", "main", branch))
        merged.unlink(missing_ok=True)
        print("https://github.com/danh121097/matter-moka/pull/5")
        return

    base, head = opened.read_text().splitlines()
    if command == "merge":
        (home / "merge-attempt").touch()
        assert "--admin" not in sys.argv and "--squash" in sys.argv
        assert sys.argv[sys.argv.index("--match-head-commit") + 1] == head
        if mode == "rejected":
            sys.exit(1)
        tree = (base if mode == "wrong-tree" else head) + "^{tree}"
        subject = sys.argv[sys.argv.index("--subject") + 1]
        commit = git("commit-tree", tree, "-p", base, "-m", subject)
        git("update-ref", "refs/heads/main", commit, base)
        merged.write_text(commit)
        if mode == "lost-merge":
            sys.exit(1)
        if mode == "local-edit":
            (home / "source/VERSION").write_text("unsaved")
        return

    assert command == "view"
    done = merged.exists()
    print(json.dumps(dict(
        state="MERGED" if done else "OPEN", author=owner, isCrossRepository=mode == "fork", isDraft=mode == "draft",
        baseRefName="main", baseRefOid=head if mode == "base" else base,
        headRefName=branch, headRefOid=base if mode == "head" else head,
        mergeStateStatus="DIRTY" if mode == "dirty" else ("UNKNOWN" if done else "CLEAN"),
        statusCheckRollup=[dict(name="Names and licences",
                                conclusion="FAILURE" if mode == "failed" else "SUCCESS")],
        mergeCommit={"oid": merged.read_text()} if done else None,
        mergedBy=({"login": "other"} if mode == "other" else owner) if done else None)))


class ReleaseFixture(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = home = Path(tmp.name)
        self.repo = repo = home / "source"
        repo.mkdir()
        self.env = dict(HOME=str(home), TMPDIR=str(home), PATH=f"{home}:{os.environ['PATH']}",
                        GIT_CONFIG_NOSYSTEM="1", GIT_ALLOW_PROTOCOL="file",
                        GIT_CONFIG_GLOBAL=str(home / "config"), REAL_GIT=shutil.which("git"),
                        PYTHON=sys.executable, SIMULATOR=str(Path(__file__).resolve()))
        # Use an actual local remote for all Git reads and writes.
        tool(home / "git", """
if [[ $1 == remote && $2 == get-url ]]; then
  echo https://github.com/danh121097/matter-moka.git
  if [[ $3 == --push && -n ${EXTRA_PUSH:-} ]]; then echo "$HOME/other"; fi
elif [[ $1 == remote && $2 == set-url ]]; then
  "$REAL_GIT" remote set-url origin "$HOME/origin"
else
  if [[ ${REJECT_SYNC:-} && " $* " == *" merge --ff-only "* ]]; then
    # A user edit lands after the script checks cleanliness but before Git updates files.
    printf pending > "$HOME/source/VERSION"
  fi
  if [[ ${LEASE_RACE:-} && " $* " == *" push "* && ${!#} == *:refs/heads/release/1.0.2 ]]; then
    if [[ $LEASE_RACE == create && ${!#} != :* || $LEASE_RACE == delete && ${!#} == :* ]]; then
      "$REAL_GIT" -C "$HOME/origin" update-ref refs/heads/release/1.0.2 refs/heads/main
    fi
  fi
  exec "$REAL_GIT" "$@"
fi""")
        tool(home / "gh", """
case "$1 $2" in
  'api user')
    login=${ACCOUNT:-danh121097}
    if [[ -e $HOME/switched || ${GH_TOKEN:-} == wrong ]]; then login=contributor; fi
    if [[ "$*" == *".id"* ]]; then echo "$login ${ACCOUNT_ID:-43672278}"
    else echo "$login"; fi;;
  'pr '*) FAKE_PR=1 exec "$PYTHON" -B "$SIMULATOR" "$@";;
  'auth token') echo "${BOUND_ACCOUNT:-synthetic}";;
  'release list')
    if [[ -f $HOME/upload ]]; then echo '[{"tagName":"v1.0.2","isDraft":true}]'
    else echo '[]'; fi;;
  'release view')
    if [[ $3 == --json ]]; then echo "${LATEST:-v1.0.1}"
    else echo '{"databaseId":123,"isDraft":true}'; fi;;
  'release create')
    [[ " $* " == *" --draft "* && " $* " == *" --verify-tag "* ]]
    echo upload >> "$HOME/actions"
    saved="$HOME/source/dist/${4##*/}"
    if [[ -f $saved && ${MUTATE_PUBLIC:-} ]]; then printf changed > "$saved"; fi
    test "$(cat "$4")" = image
    echo "$*" > "$HOME/upload"
    if [[ ${LOST_UPLOAD:-} ]]; then exit 1; fi;;
  'api repos/danh121097/matter-moka/releases/123')
    if [[ $# == 2 ]]; then cat "$HOME/draft"
    else
      [[ $4 == PATCH && $6 == draft=false && $8 == make_latest=true ]]
      echo publish >> "$HOME/actions"
      echo "$*" > "$HOME/published"
      echo '{"id":123,"draft":false,"tag_name":"v'${APP_VERSION:-1.0.2}'","html_url":"done"}'
    fi;;
  *) exit 2;;
esac""")
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.invalid")
        self.git("init", "-q", "--bare", str(home / "origin"))
        self.git("remote", "add", "origin", str(home / "origin"))
        (repo / ".gitignore").write_text("plans/\ndist/\n__pycache__/\n")
        (repo / "VERSION").write_text("1.0.1\n")
        (repo / "CHANGELOG.md").write_text(
            "# Changes\n\n## [1.0.1] - 2026-01-01\n\nOlder\n\n"
            "[1.0.1]: https://github.com/danh121097/matter-moka/releases/tag/v1.0.1\n")
        (repo / "rust").mkdir()
        (repo / "rust/Cargo.toml").write_text('[workspace.package]\nversion = "1.0.1"\n')
        (repo / "rust/Cargo.lock").write_text(
            '[[package]]\nname = "chat"\nversion = "1.0.1"\n'
            '[[package]]\nname = "other"\nversion = "1.0.1"\nsource = "registry"\n')
        tool(home / "cargo", """test "$RUSTUP_AUTO_INSTALL" = 0
v=$(cut -d '"' -f2 Cargo.toml | tail -1)
printf '{"packages":[{"name":"chat","version":"%s"}]}' "$v" """)
        scripts = repo / "scripts"
        scripts.mkdir()
        for path in [*SCRIPTS.glob("release*.py"), SCRIPTS / "sign-release.sh"]:
            shutil.copy2(path, scripts)
        tool(scripts / "licences.py", 'test -z "${CHAT_TEST_SERVER:-}"')
        tool(scripts / "check.sh", """
test -z "${CHAT_TEST_SERVER:-}"
if [[ ${HIDDEN_SOURCE:-} ]]; then
  git config status.showUntrackedFiles no
  mkdir -p Sources
  echo 'print("unreviewed")' > Sources/Extra.swift
  touch "$HOME/untracked"
fi""")
        tool(scripts / "build_dmg.sh", r"""
echo build >> "$HOME/actions"
v=$(cat VERSION)
test "$v" = "${APP_VERSION_EXPECTED:-1.0.2}"
grep -Fxq "version = \"$v\"" rust/Cargo.toml
grep -A1 'name = "chat"' rust/Cargo.lock | grep -Fxq "version = \"$v\""
grep -A1 'name = "other"' rust/Cargo.lock | grep -Fxq 'version = "1.0.1"'
git rev-parse HEAD^{tree} > "$HOME/built"
git diff --name-only HEAD > "$HOME/changed-at-build"
if [[ -n ${ADVANCE:-} ]]; then
  git -C "$HOME/origin" update-ref refs/heads/main "$ADVANCE"
fi
mkdir dist
printf image > "dist/MatterMoka-$v.dmg" """)
        tool(home / "security", """echo '1) 0123456789012345678901234567890123456789 "Matter Moka Signing"'""")
        tool(home / "hdiutil", """
case "$1" in
  attach)
    mount=$6
    mkdir -p "$mount/Matter Moka.app/Contents"
    touch "$mount/Matter Moka.app/Contents/Info.plist"
    if [[ -n ${INTERRUPT:-} ]]; then kill -TERM "$PPID"; fi;;
  detach)
    rm "$2/Matter Moka.app/Contents/Info.plist"
    rmdir "$2/Matter Moka.app/Contents" "$2/Matter Moka.app"
    touch "$HOME/detached";;
  verify) test -f "$2";;
esac""")
        tool(home / "plutil", """
if [[ $2 == CFBundleIdentifier ]]; then echo com.harrynguyen.matter-moka
else echo "${APP_VERSION:-1.0.2}"; fi""")
        tool(home / "codesign", """
if [[ $1 == --sign ]]; then
  test -z "${FAIL_SIGN:-}"
  if [[ -n ${SWITCH:-} ]]; then touch "$HOME/switched"; fi
else
  [[ $1 == --verify && $3 == -R && $4 == *"certificate leaf"* ]]
  if [[ $5 == *.app ]]; then test -z "${BAD_APP_SIGNATURE:-}"
  else test -z "${BAD_IMAGE_SIGNATURE:-}"; fi
fi""")
        self.git("add", ".")
        self.git("commit", "-qm", "initial")
        self.git("tag", "-a", "v1.0.1", "-m", "released")
        self.git("commit", "--allow-empty", "-qm", "🐛fix(chat): keep drafts")
        self.git("push", "-q", "--tags", "origin", "main")

    def git(self, *args):
        return subprocess.check_output(["git", *args], text=True, cwd=self.repo, env=self.env).strip()

    def invoke(self, version="1.0.2", ok=True, **env):
        result = subprocess.run(["./scripts/release.py", version], cwd=self.repo,
                                env={**self.env, "CHAT_TEST_SERVER": "unused", **env},
                                text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, ok, result.stderr)
        return result.stderr

    def draft(self, version="1.0.2", data=b"image", release_id=123):
        digest = "sha256:" + hashlib.sha256(data).hexdigest()
        asset = dict(name=f"MatterMoka-{version}.dmg", digest=digest, state="uploaded")
        draft = dict(id=release_id, draft=True, prerelease=False, tag_name="v" + version,
                     author={"login": "danh121097", "id": 43672278}, assets=[asset])
        (self.home / "draft").write_text(json.dumps(draft))


if __name__ == "__main__" and os.environ.get("FAKE_PR") == "1":
    simulate_pr()
