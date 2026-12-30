---
name: app-land
description: The person runs /app-land to put a finished branch on the local base branch as one commit, checked and rebased. Pushes to GitHub only when they add the word push.
disable-model-invocation: true
argument-hint: "[slug] [push]"
---

# Land

`<base>` is the base branch of [AGENTS.md](../../../AGENTS.md#git). Typing this is the permission for the commit and for moving local `<base>`. It is a permission to push only with the word `push`.

1. In the branch's worktree, stop and name the reason when: there are uncommitted changes, `notes.md` has an open item, or the code changed after `Verified: <sha>` (or after the run that found nothing for the person).
2. Find the checkout that is on `<base>`: `git worktree list`. It may be the main checkout, a worktree, or none; below it is `<base checkout>`. `git -C <base checkout> status --short` shows uncommitted changes to tracked files: another session may be working there, and moving `<base>` changes files under it. Name them, ask whether to go on, and end your turn.
3. `git fetch origin`. There is no `origin/<base>` yet: go on. Only `origin/<base>` moved: bring local `<base>` up to it first, by step 7. Both moved: stop and ask which to keep.
4. Squash: `git reset --soft "$(git merge-base <base> HEAD)"`, commit, and check that `git diff ORIG_HEAD HEAD` is empty. Then `git rebase <base>`. Settle conflicts by keeping what both sides meant; a conflict that would change a rule in the docs is asked.
5. Message: the global format. The body says what changes for the person in one to three lines, then why it was built this way when that is not obvious.
6. `./scripts/check.sh`. Red: fix the cause and amend, two rounds at most, then stop.
7. Move `<base>` forward only, never by force:
   - Checked out somewhere: `git -C <base checkout> merge --ff-only <branch>`. Git refuses when uncommitted files there would be overwritten. Then stop, name the files, and leave them alone.
   - Not checked out anywhere: `git fetch . <branch>:<base>`.
8. With `push`: `git push origin <base>`. Refused: say so and stop.
9. Once `<base>` holds the commit, leave the worktree and [remove](../app-worktree/SKILL.md#remove) it and its branch. Keep `plans/<slug>/`. Report the commit, what to try, and whether it was pushed.
