"""Exercise the owner CLI against a temporary Git remote and simulated GitHub."""
import fcntl
import unittest

if __package__:
    from .release_fixture import ReleaseFixture
else:
    from release_fixture import ReleaseFixture


class Release(ReleaseFixture):
    def assert_no_release(self, main):
        self.assertEqual(self.git("ls-remote", "origin", "refs/heads/main"), f"{main}\trefs/heads/main")
        self.assertFalse(self.git("ls-remote", "origin", "refs/tags/v1.0.2"))
        self.assertFalse((self.home / "upload").exists())

    def test_already_running_stops_before_build(self):
        (self.repo / "plans").mkdir()
        with (self.repo / "plans/release.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            self.assertIn("Another release", self.invoke(ok=False))
        self.assertFalse((self.home / "built").exists())

    def test_non_owner_and_unexpected_destination_are_rejected(self):
        self.assertIn("owner", self.invoke(ok=False, ACCOUNT="contributor"))
        self.assertIn("owner", self.invoke(ok=False, ACCOUNT_ID="42"))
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

    def test_release_without_diskutil_image_support(self):
        self.draft()
        self.invoke(LEGACY_DMG="yes")
        self.assertTrue((self.home / "detached").exists())
        self.assertTrue((self.home / "published").exists())

    def test_signing_failures_and_account_switch_prevent_tag(self):
        for env in (dict(INTERRUPT="yes"), dict(INTERRUPT="yes", LEGACY_DMG="yes"),
                    dict(APP_VERSION="0.9.0"), dict(FAIL_SIGN="yes"),
                    dict(BAD_APP_SIGNATURE="yes"), dict(BAD_IMAGE_SIGNATURE="yes"),
                    dict(SWITCH="yes")):
            with self.subTest(env=env):
                self.invoke(ok=False, **env)
                self.assertTrue((self.home / "detached").exists())
                (self.home / "detached").unlink()
        self.assert_no_release(self.git("rev-parse", "HEAD"))

    def test_bound_account_must_match_the_active_owner(self):
        self.assertIn("owner", self.invoke(ok=False, BOUND_ACCOUNT="wrong"))
        self.assert_no_release(self.git("rev-parse", "HEAD"))

    def test_concurrent_merge_preserves_new_main_and_prevents_tag(self):
        local = self.git("rev-parse", "HEAD")
        later = self.git("commit-tree", "HEAD^{tree}", "-p", local, "-m", "feat: later work")
        self.git("push", "-q", "origin", f"{later}:refs/heads/topic")
        self.draft()
        self.invoke(ok=False, ADVANCE=later)
        self.assert_no_release(later)
        self.assertEqual(self.git("rev-parse", "HEAD"), local)

    def assert_blocked_pr(self, mode):
        local = self.git("rev-parse", "HEAD")
        self.draft()
        self.invoke(ok=False, PR_MODE=mode)
        self.assertTrue((self.home / "release-1.0.2").exists())
        self.assertEqual((self.home / "merge-attempt").exists(), mode == "rejected")
        self.assert_no_release(local)
        self.assertEqual(self.git("rev-parse", "HEAD"), local)

    def test_failed_ci_prevents_merge(self):
        self.assert_blocked_pr("failed")

    def test_changed_base_prevents_merge(self):
        self.assert_blocked_pr("base")

    def test_changed_head_prevents_merge(self):
        self.assert_blocked_pr("head")

    def test_fork_is_never_merged(self):
        self.assert_blocked_pr("fork")

    def test_conflicting_pr_is_never_merged(self):
        self.assert_blocked_pr("dirty")

    def test_draft_pr_is_never_merged(self):
        self.assert_blocked_pr("draft")

    def test_merge_rejection_prevents_tag(self):
        self.assert_blocked_pr("rejected")

    def assert_unexpected_merge(self, mode):
        self.draft()
        self.invoke(ok=False, PR_MODE=mode)
        self.assertTrue((self.home / "squash").exists())
        self.assert_no_release((self.home / "squash").read_text())

    def test_different_squash_tree_prevents_tag(self):
        self.assert_unexpected_merge("wrong-tree")

    def test_different_merger_prevents_tag(self):
        self.assert_unexpected_merge("other")

    def test_hidden_untracked_source_stops_release(self):
        self.draft()
        self.invoke(ok=False, HIDDEN_SOURCE="yes")
        self.assertTrue((self.home / "untracked").exists())
        self.assertFalse((self.home / "release-1.0.2").exists())
        self.assert_no_release(self.git("rev-parse", "HEAD"))

    def test_concurrent_creation_does_not_overwrite_release_branch(self):
        local = self.git("rev-parse", "HEAD")
        self.draft()
        self.invoke(ok=False, LEASE_RACE="create")
        ref = "refs/heads/release/1.0.2"
        self.assertEqual(self.git("ls-remote", "origin", ref), f"{local}\t{ref}")
        self.assert_no_release(local)

    def test_concurrent_update_does_not_delete_release_branch(self):
        self.draft()
        self.invoke(LEASE_RACE="delete")
        ref = "refs/heads/release/1.0.2"
        main = self.git("rev-parse", "HEAD")
        self.assertEqual(self.git("ls-remote", "origin", ref), f"{main}\t{ref}")
        self.assertTrue((self.home / "published").exists())

    def test_retry_after_lost_merge_response_reuses_build_and_squash(self):
        self.draft()
        self.invoke(ok=False, PR_MODE="lost-merge")
        merged = (self.home / "squash").read_text()
        self.assert_no_release(merged)
        self.invoke()
        self.assertEqual(self.git("rev-parse", "v1.0.2^{}"), merged)
        self.assertEqual(self.git("rev-parse", "HEAD"), merged)
        self.assertEqual((self.home / "actions").read_text().splitlines(),
                         ["build", "create", "merge", "upload", "publish"])

    def test_retry_after_lost_upload_response_publishes_same_draft(self):
        self.draft()
        self.invoke(ok=False, LOST_UPLOAD="yes")
        self.assertTrue((self.home / "upload").exists())
        self.assertFalse((self.home / "published").exists())
        self.invoke()
        self.assertEqual((self.home / "actions").read_text().splitlines(),
                         ["build", "create", "merge", "upload", "publish"])

    def test_local_fast_forward_failure_after_publication_preserves_edit(self):
        local = self.git("rev-parse", "HEAD")
        self.draft()
        self.invoke(REJECT_SYNC="yes")
        self.assertEqual((self.repo / "VERSION").read_text(), "pending")
        self.assertEqual(self.git("rev-parse", "HEAD"), local)
        self.assertTrue((self.home / "published").exists())

    def test_local_edits_during_merge_survive_publication(self):
        local = self.git("rev-parse", "HEAD")
        self.draft()
        self.invoke(PR_MODE="local-edit")
        self.assertEqual((self.repo / "VERSION").read_text(), "unsaved")
        self.assertEqual(self.git("rev-parse", "HEAD"), local)
        self.assertTrue((self.home / "published").exists())

    def test_one_command_builds_and_tags_one_release_commit_on_latest_main(self):
        local = self.git("rev-parse", "HEAD")
        tree = self.git("rev-parse", "HEAD^{tree}")
        remote = self.git("commit-tree", tree, "-p", local, "-m", "fix: recent work")
        self.git("push", "-q", "origin", f"{remote}:refs/heads/main")
        self.draft()
        (self.home / "busy").touch()
        self.invoke(MUTATE_PUBLIC="yes")
        self.assertEqual((self.home / "image-actions").read_text().splitlines(),
                         ["verify", "busy", "detach", "sign", "verify"])
        release = self.git("rev-parse", "HEAD")
        self.assertEqual(self.git("show", "-s", "--format=%P", release), remote)
        self.assertEqual(self.git("ls-remote", "--heads", "origin"), f"{release}\trefs/heads/main")
        self.assertEqual(self.git("cat-file", "-t", "v1.0.2"), "tag")
        self.assertEqual(self.git("rev-parse", "v1.0.2^{}"), release)
        self.assertTrue(self.git("ls-remote", "origin", "refs/tags/v1.0.2^{}").startswith(release))
        self.assertEqual((self.home / "built").read_text().strip(), self.git("rev-parse", "HEAD^{tree}"))
        self.assertEqual((self.home / "squash").read_text(), release)
        self.assertEqual((self.home / "changed-at-build").read_text(), "")
        self.assertEqual(set(self.git("diff", "--name-only", remote, release).splitlines()),
                         {"VERSION", "CHANGELOG.md", "rust/Cargo.toml", "rust/Cargo.lock"})
        self.assertEqual((self.repo / "VERSION").read_text().strip(), "1.0.2")
        self.assertIn('version = "1.0.2"', (self.repo / "rust/Cargo.toml").read_text())
        lock = (self.repo / "rust/Cargo.lock").read_text()
        self.assertIn('name = "chat"\nversion = "1.0.2"', lock)
        self.assertIn('name = "other"\nversion = "1.0.1"', lock)
        changes = (self.repo / "CHANGELOG.md").read_text()
        self.assertLess(changes.index("## [1.0.2]"), changes.index("## [1.0.1]"))
        self.assertIn("Older", changes)
        self.assertIn("recent work", changes)
        self.assertIn("keep drafts", changes)
        self.assertEqual(self.git("status", "--porcelain"), "")
        # The upload tool has changed the public copy and verified the private one is intact.
        self.assertEqual((self.repo / "dist/MatterMoka-1.0.2.dmg").read_bytes(), b"changed")
        notes = (self.home / "upload").read_text()
        self.assertIn("recent work", notes)
        self.assertIn("keep drafts", notes)
        self.assertIn("releases/123 --method PATCH", (self.home / "published").read_text())

    def test_next_release_includes_only_new_changes_and_preserves_previous_notes(self):
        self.draft()
        self.invoke()
        self.git("commit", "--allow-empty", "-qm", "feat: a new feature")
        self.git("push", "-q", "origin", "main")
        self.draft("1.1.0")
        self.invoke("1.1.0", LATEST="v1.0.2", APP_VERSION="1.1.0", APP_VERSION_EXPECTED="1.1.0")
        notes = (self.home / "upload").read_text()
        self.assertIn("a new feature", notes)
        self.assertNotIn("keep drafts", notes)
        self.assertEqual((self.repo / "VERSION").read_text(), "1.1.0\n")
        changes = (self.repo / "CHANGELOG.md").read_text()
        self.assertEqual(changes.count("keep drafts"), 1)
        self.assertIn("a new feature", changes.split("## [1.0.2]")[0])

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
