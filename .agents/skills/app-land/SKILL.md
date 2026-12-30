---
name: app-land
description: Prepare a checked topic branch for a squash PR into main. Push only on request. Opening and merging the PR each need permission.
disable-model-invocation: true
argument-hint: "[slug] [push]"
---

# Land

Follow [GitHub Flow](../../../docs/workflow.md#github-flow). Running this skill permits a local commit on the topic branch. `push` permits publishing that branch. Use any explicit permission already given to open or merge the PR. Never push to `main` or bypass protection.

1. Work in the topic worktree. Check the branch, base, remote and `git status --short`. Stop for uncommitted work, unresolved items in the notes or changes since verification. Identify the project remote and the contributor's writable remote. In a fork these are usually `upstream` and `origin`.
2. Fetch the project remote and check the topic against its `main`. If needed, rebase an unpublished branch. Preserve published history and ask before resolving any conflict that changes agreed behaviour. Review the resulting diff again if it changed.
3. Record the topic head SHA and run the [contributor checks](../../../CONTRIBUTING.md#a-pull-request) on a clean worktree. If a check fails, fix its cause, commit the repair, review the new diff and repeat this step. Allow at most two repair rounds. Stop on unresolved failures. The tested SHA is valid only while HEAD stays unchanged and the worktree stays clean.
4. With push permission, publish only that verified topic branch using `git push -u <writable-remote> <topic>`. Never force a push. Otherwise report the local branch, checks and proposed PR title.
5. When authorized, open or reuse a PR into the project's `main` from that exact branch. Use the [commit format](../../../AGENTS.md#git) for the title and the [PR template](../../../.github/pull_request_template.md) for the body. Report the link.
6. Merge only with permission, the same tested head SHA, all required checks passing and review conversations resolved. Use squash merge with a head SHA guard. If the head changed, review and test the new changes first.
7. Verify the merged PR and its squash commit on the project's `main`. Fetch again and fast-forward a clean local `main` from the project remote. Leave a dirty or divergent checkout untouched. Follow [worktree cleanup](../app-worktree/SKILL.md#remove) after verifying the transfer. Keep `plans/<slug>/` and report any work left.
