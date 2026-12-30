"""Exercise the owner CLI against a temporary Git remote and simulated GitHub."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


SCRIPTS = Path(__file__).resolve().parents[1]


def tool(path, code):
    path.write_text("#!/bin/bash\nset -eu\n" + code + "\n")
    path.chmod(0o755)


class Release(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = home = Path(tmp.name)
        self.repo = repo = home / "source"
        repo.mkdir()
        self.env = dict(HOME=str(home), TMPDIR=str(home), PATH=f"{home}:{os.environ['PATH']}",
                        GIT_CONFIG_NOSYSTEM="1", GIT_ALLOW_PROTOCOL="file",
                        GIT_CONFIG_GLOBAL=str(home / "config"), REAL_GIT=shutil.which("git"))
        # Use an actual local remote for all Git reads and writes.
        tool(home / "git", """
if [[ $1 == remote && $2 == get-url ]]; then
  echo https://github.com/danh121097/matter-moka.git
  if [[ $3 == --push && -n ${EXTRA_PUSH:-} ]]; then echo "$HOME/other"; fi
elif [[ $1 == remote && $2 == set-url ]]; then
  "$REAL_GIT" remote set-url origin "$HOME/origin"
else
  exec "$REAL_GIT" "$@"
fi""")
        tool(home / "gh", """
case "$1 $2" in
  'api user') if [[ -e $HOME/switched ]]; then echo contributor; else echo "${ACCOUNT:-danh121097}"; fi;;
  'auth token') echo synthetic;;
  'release view')
    if [[ $3 == --json ]]; then echo v1.0.1; else cat "$HOME/draft"; fi;;
  'pr list') cat "$HOME/pr";;
  'pr create') echo "$*" > "$HOME/request";;
  'release create') echo "$*" > "$HOME/upload";;
  'release edit') echo "$*" > "$HOME/published";;
  *) exit 2;;
esac""")
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.invalid")
        self.git("init", "-q", "--bare", str(home / "origin"))
        self.git("remote", "add", "origin", str(home / "origin"))
        (repo / ".gitignore").write_text("plans/\ndist/\n__pycache__/\n")
        (repo / "VERSION").write_text("1.0.1\n")
        (repo / "CHANGELOG.md").write_text("# Changes\n\n## [1.0.1] - 2026-01-01\n\nOlder\n")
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
        for name in ("release.py", "release_github.py", "sign-release.sh"):
            shutil.copy2(SCRIPTS / name, scripts)
        for name in ("licences.py", "measure.sh", "check.sh"):
            tool(scripts / name, 'test -z "${CHAT_TEST_SERVER:-}"')
        tool(scripts / "build_dmg.sh", "mkdir dist; printf image > dist/MatterMoka-1.0.2.dmg")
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
fi""")
        self.git("add", ".")
        self.git("commit", "-qm", "initial")
        self.git("tag", "-a", "v1.0.1", "-m", "released")
        self.git("commit", "--allow-empty", "-qm", "🐛fix(chat): keep drafts")
        self.git("push", "-q", "--tags", "origin", "main")
        (home / "pr").write_text("[]")

    def git(self, *args):
        return subprocess.check_output(["git", *args], text=True, cwd=self.repo, env=self.env).strip()

    def invoke(self, mode, ok=True, **env):
        result = subprocess.run(["./scripts/release.py", mode, "1.0.2"], cwd=self.repo,
                                env={**self.env, "CHAT_TEST_SERVER": "unused", **env},
                                text=True, capture_output=True)
        self.assertEqual(result.returncode == 0, ok, result.stderr)
        return result.stderr

    def merge(self):
        self.invoke("prepare")
        self.git("fetch", "-q", "origin")
        self.git("merge", "--squash", "origin/release/1.0.2")
        self.git("commit", "-qm", "release")
        commit = self.git("rev-parse", "HEAD")
        owner = {"login": "danh121097"}
        (self.home / "pr").write_text(json.dumps([dict(author=owner, mergedBy=owner,
            mergeCommit={"oid": commit}, isCrossRepository=False)]))
        self.git("commit", "--allow-empty", "-qm", "a later change")
        self.git("push", "-q", "origin", "main")
        return commit

    def test_non_owner_and_unmerged_pr_stop_before_upload(self):
        self.assertIn("owner", self.invoke("prepare", False, ACCOUNT="contributor"))
        self.assertIn("official", self.invoke("prepare", False, EXTRA_PUSH="yes"))
        self.assertIn("merged", self.invoke("publish", False))
        self.assertFalse((self.home / "request").exists())
        self.assertFalse((self.home / "upload").exists())

    def test_existing_tag_cannot_be_moved(self):
        self.merge()
        self.git("tag", "v1.0.2", "HEAD")
        self.git("push", "-q", "origin", "refs/tags/v1.0.2")
        self.assertIn("different commit", self.invoke("publish", False))
        self.assertFalse((self.home / "upload").exists())

    def test_fork_and_other_merger_are_rejected(self):
        self.merge()
        path = self.home / "pr"
        pr = json.loads(path.read_text())[0]
        for changed in (dict(isCrossRepository=True), dict(mergedBy={"login": "other"})):
            path.write_text(json.dumps([{**pr, **changed}]))
            self.assertIn("merged", self.invoke("publish", False))

    def test_signing_failures_and_account_switch_prevent_tag(self):
        self.merge()
        for env in (dict(INTERRUPT="yes"), dict(APP_VERSION="0.9.0"), dict(FAIL_SIGN="yes"),
                    dict(SWITCH="yes")):
            with self.subTest(env=env):
                self.invoke("publish", False, **env)
                self.assertTrue((self.home / "detached").exists())
                (self.home / "detached").unlink()
        self.assertFalse(self.git("ls-remote", "origin", "refs/tags/v1.0.2"))
        self.assertFalse((self.home / "upload").exists())

    def test_verified_draft_targets_merge_not_latest_main(self):
        commit = self.merge()
        self.assertIn("keep drafts", (self.home / "request").read_text())
        lock = (self.repo / "rust/Cargo.lock").read_text()
        self.assertIn('name = "chat"\nversion = "1.0.2"', lock)
        self.assertIn('name = "other"\nversion = "1.0.1"', lock)
        digest = "sha256:" + hashlib.sha256(b"image").hexdigest()
        asset = dict(name="MatterMoka-1.0.2.dmg", digest=digest)
        (self.home / "draft").write_text(json.dumps(dict(isDraft=True, assets=[asset])))
        self.invoke("publish")
        self.assertTrue(self.git("ls-remote", "origin", "refs/tags/v1.0.2^{}").startswith(commit))
        self.assertEqual(self.git("rev-parse", "v1.0.2^{}"), commit)
        self.assertIn("--draft=false", (self.home / "published").read_text())
        self.assertEqual(self.git("status", "--porcelain"), "")

    def test_digest_mismatch_leaves_draft(self):
        self.merge()
        asset = dict(name="MatterMoka-1.0.2.dmg", digest="wrong")
        (self.home / "draft").write_text(json.dumps(dict(isDraft=True, assets=[asset])))
        self.assertIn("draft", self.invoke("publish", False))
        self.assertFalse((self.home / "published").exists())


if __name__ == "__main__":
    unittest.main()
