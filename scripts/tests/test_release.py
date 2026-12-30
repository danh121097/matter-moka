"""Exercise the owner CLI against a temporary Git remote and simulated GitHub."""
import fcntl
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
  'api user')
    if [[ -e $HOME/switched || ${GH_TOKEN:-} == wrong ]]; then echo contributor
    else echo "${ACCOUNT:-danh121097}"; fi;;
  'auth token') echo "${BOUND_ACCOUNT:-synthetic}";;
  'release view')
    if [[ $3 == --json ]]; then echo "${LATEST:-v1.0.1}"
    else echo '{"databaseId":123,"isDraft":true}'; fi;;
  'release create')
    [[ " $* " == *" --draft "* && " $* " == *" --verify-tag "* ]]
    printf changed > "$HOME/source/$4"
    test "$(cat "$4")" = image
    echo "$*" > "$HOME/upload";;
  'api repos/danh121097/matter-moka/releases/123')
    if [[ $# == 2 ]]; then cat "$HOME/draft"
    else
      [[ $4 == PATCH && $6 == draft=false && $8 == make_latest=true ]]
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
        for name in ("licences.py", "check.sh"):
            tool(scripts / name, 'test -z "${CHAT_TEST_SERVER:-}"')
        tool(scripts / "build_dmg.sh", r"""
v=$(cat VERSION)
test "$v" = "${APP_VERSION_EXPECTED:-1.0.2}"
grep -Fxq "version = \"$v\"" rust/Cargo.toml
grep -A1 'name = "chat"' rust/Cargo.lock | grep -Fxq "version = \"$v\""
grep -A1 'name = "other"' rust/Cargo.lock | grep -Fxq 'version = "1.0.1"'
git rev-parse HEAD > "$HOME/built"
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
                     author={"login": "danh121097"}, assets=[asset])
        (self.home / "draft").write_text(json.dumps(draft))

    def test_already_running_stops_before_build(self):
        (self.repo / "plans").mkdir()
        with (self.repo / "plans/release.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            self.assertIn("Another release", self.invoke(ok=False))
        self.assertFalse((self.home / "built").exists())

    def test_non_owner_and_unexpected_destination_are_rejected(self):
        self.assertIn("owner", self.invoke(ok=False, ACCOUNT="contributor"))
        self.assertIn("official", self.invoke(ok=False, EXTRA_PUSH="yes"))
        self.assertFalse((self.home / "built").exists())

    def test_existing_tags_and_old_versions_stop_before_build(self):
        self.git("tag", "v1.0.2", "HEAD")
        self.git("push", "-q", "origin", "refs/tags/v1.0.2")
        self.assertIn("already exists", self.invoke(ok=False))
        for version in ("1.0.0", "1.0.1", "01.2.3", "1.0", "1.0.2-rc1", "a/b"):
            with self.subTest(version=version):
                self.invoke(version, ok=False)
        self.assertFalse((self.home / "built").exists())

    def test_dirty_or_unpublished_local_work_is_never_released(self):
        (self.repo / "VERSION").write_text("2.0.0")
        self.assertIn("clean main", self.invoke(ok=False))
        self.git("commit", "-qam", "not pushed")
        self.invoke(ok=False)
        self.assertFalse((self.home / "built").exists())

    def test_signing_failures_and_account_switch_prevent_tag(self):
        for env in (dict(INTERRUPT="yes"), dict(APP_VERSION="0.9.0"), dict(FAIL_SIGN="yes"),
                    dict(BAD_APP_SIGNATURE="yes"), dict(BAD_IMAGE_SIGNATURE="yes"),
                    dict(SWITCH="yes")):
            with self.subTest(env=env):
                self.invoke(ok=False, **env)
                self.assertTrue((self.home / "detached").exists())
                (self.home / "detached").unlink()
        self.assertFalse(self.git("ls-remote", "origin", "refs/tags/v1.0.2"))
        self.assertFalse((self.home / "upload").exists())

    def test_bound_account_must_match_the_active_owner(self):
        self.assertIn("owner", self.invoke(ok=False, BOUND_ACCOUNT="wrong"))
        self.assertFalse(self.git("ls-remote", "origin", "refs/tags/v1.0.2"))

    def test_one_command_tags_fetched_main_even_if_main_moves_during_build(self):
        local = self.git("rev-parse", "HEAD")
        tree = self.git("rev-parse", "HEAD^{tree}")
        remote = self.git("commit-tree", tree, "-p", local, "-m", "fix: recent work")
        later = self.git("commit-tree", tree, "-p", remote, "-m", "feat: later work")
        self.git("push", "-q", "origin", f"{remote}:refs/heads/main", f"{later}:refs/heads/topic")
        self.draft()
        self.invoke(ADVANCE=later)
        self.assertEqual((self.home / "built").read_text().strip(), remote)
        self.assertTrue(self.git("ls-remote", "origin", "refs/tags/v1.0.2^{}").startswith(remote))
        self.assertEqual(self.git("rev-parse", "v1.0.2^{}"), remote)
        self.assertEqual(self.git("rev-parse", "HEAD"), local)
        self.assertEqual(self.git("status", "--porcelain"), "")
        # The upload tool has changed the public copy and verified the private one is intact.
        self.assertEqual((self.repo / "dist/MatterMoka-1.0.2.dmg").read_bytes(), b"changed")
        notes = (self.home / "upload").read_text()
        self.assertIn("recent work", notes)
        self.assertNotIn("later work", notes)
        self.assertIn("releases/123 --method PATCH", (self.home / "published").read_text())
        heads = self.git("ls-remote", "--heads", "origin").splitlines()
        self.assertEqual({line.split()[1] for line in heads}, {"refs/heads/main", "refs/heads/topic"})
        self.assertTrue(all(line.startswith(later) for line in heads))

    def test_next_release_uses_last_tag_even_when_source_version_is_older(self):
        self.git("tag", "v1.0.2")
        self.git("commit", "--allow-empty", "-qm", "feat: a new feature")
        self.git("push", "-q", "--tags", "origin", "main")
        self.draft("1.1.0")
        self.invoke("1.1.0", LATEST="v1.0.2", APP_VERSION="1.1.0", APP_VERSION_EXPECTED="1.1.0")
        notes = (self.home / "upload").read_text()
        self.assertIn("a new feature", notes)
        self.assertNotIn("keep drafts", notes)
        self.assertEqual((self.repo / "VERSION").read_text(), "1.0.1\n")

    def test_digest_mismatch_leaves_draft(self):
        self.draft(data=b"changed")
        self.assertIn("draft", self.invoke(ok=False))
        self.assertFalse((self.home / "published").exists())

    def test_replaced_draft_is_never_published(self):
        self.draft(release_id=456)
        self.assertIn("draft", self.invoke(ok=False))
        self.assertFalse((self.home / "published").exists())


if __name__ == "__main__":
    unittest.main()
