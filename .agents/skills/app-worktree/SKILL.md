---
name: app-worktree
description: Use when creating, landing or removing a git worktree in this repo, for a feature branch or for one ticket of it.
---

# Worktrees

`<main>` is the main checkout: `$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")`. `<base>` is the base branch named in [AGENTS.md](../../../AGENTS.md#git). Codex writes `codex/` where this says `claude/`.

## Create

Fetch the project remote (`origin` for a project clone, usually `upstream` for a fork). Use its freshly fetched `main` as `<project-remote>/main`. Leave any local-only commits on the local branch.

```bash
git -C <main> worktree add --no-track -b claude/<slug> .claude/worktrees/<slug> <project-remote>/main
git -C <main> worktree add .claude/worktrees/<slug>-t<n> -b claude/<slug>-t<n> <sha>   # a ticket, from the feature's head
```

A new worktree builds from nothing once. Work and commit only inside your own; never switch the branch of another one or of the main checkout.

## Land

A ticket goes back onto its feature branch, from the feature's worktree:

1. `git -C <ticket worktree> rebase claude/<slug>`. A conflict that needs a decision: abort and redo that part on the feature branch.
2. Run the ticket's checks again when the feature branch had moved.
3. `git merge --ff-only claude/<slug>-t<n>`.

A feature goes onto `<base>` only by [app-land](../app-land/SKILL.md).

## Remove

Only clean up work you created. For a ticket, verify that the parent branch contains its commits. For a squash PR, confirm that the merged head matches the local topic tip, that the squash commit is on the project’s `main` and that it includes all the reviewed changes. A squash gives the change a new commit ID. Leave unmerged or uncertain work in place.

1. `git -C <path> status --short --ignored`. Git deletes ignored files without asking, so anything there besides `.build` is looked at first and moved to the main checkout when it is worth keeping.
2. `git worktree remove <path>`.
3. From the parent checkout, run `git branch -d <branch>` before removing the remote topic branch. After a squash, Git can check against the topic's own upstream while it still exists. Delete a remote topic branch only with permission and only while it still points to the reviewed commit.

Never force removal. If Git refuses, leave the branch in place and report it.
