---
name: app-worktree
description: Use when creating, landing or removing a git worktree in this repo, for a feature branch or for one ticket of it.
---

# Worktrees

`<main>` is the main checkout: `$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")`. `<base>` is the base branch named in [AGENTS.md](../../../AGENTS.md#git). Codex writes `codex/` where this says `claude/`.

## Create

```bash
git -C <main> worktree add .claude/worktrees/<slug> -b claude/<slug> <base>            # a feature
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

Only what you created, and only once its commits are on the branch above.

1. `git -C <path> status --short --ignored`. Git deletes ignored files without asking, so anything there besides `.build` is looked at first and moved to the main checkout when it is worth keeping.
2. `git worktree remove <path>`.
3. `git -C <checkout of the branch above> branch -d <branch>`. Run elsewhere it compares with the wrong branch and refuses. That branch is checked out nowhere: leave the old one and say so.

Never force either: a refusal means there is work in it. Report it.
