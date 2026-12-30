---
name: app-grill
description: The person runs /app-grill to plan a new feature, screen, permission, kind of stored data or changed behaviour. Interviews them in rounds until every decision that hurts when wrong is theirs, gets an independent pre-mortem, writes the decisions into docs/ on a new branch, and leaves it ready for /app-spec. Also resumes or reopens a grill.
disable-model-invocation: true
argument-hint: "<what to change | slug>"
---

# Grill

Goal: the person has decided every part where a wrong pick hurts, and has seen every other choice. A silent guess is worse than one question too many. Write no source code.

## Start

1. `<slug>` is two to five kebab-case words. Work in a [worktree](../app-worktree/SKILL.md) on `claude/<slug>` or `codex/<slug>`, cut from the base branch. Notes go in `plans/<slug>/grill.md` of the main checkout.
2. `grill.md` exists: read it, say in one line where it stands, and go on. Never ask an answered question again. A finished grill that must change gets a `## Reopen <n>` section with what triggered it.
3. Read the request, [docs/product-design.md](../../../docs/product-design.md), [docs/architecture.md](../../../docs/architecture.md) and the code it touches. Write down what the person wants, what exists that this changes, and what could break.

## Rules

1. **Facts are yours, decisions are theirs.** Look up what the code, the docs or a quick probe on this Mac can answer. Measure a claim about speed or quality before you offer it.
2. **Every decision has a price.** Two or three real options, each with its benefit and cost, and one recommendation that says when another would win.
3. **Find what they did not think of.** Walk every lens below; each ends as asked, decided, or not relevant with the reason.
4. **Disk is the memory.** Record each answer, and the option not chosen, before you print the next round.

## Lenses

| Lens | Ask about |
| --- | --- |
| Goal | The problem, how we will know it worked, the smallest useful version, what is out |
| Main flow | Each step, what the person sees, what a click shows before the work is done, the shortcut, how to undo |
| Look | Which screen of [docs/design.md](../../../docs/design.md) it is like, and what that page does not answer |
| States | Empty, loading, partial, error, no permission, permission taken away later |
| Personal data | What is stored, where, for how long, how to delete it, what leaves the Mac |
| Many at once | Several servers, teams and windows, the same account in the official app |
| Interruptions | Sleep, quit, crash, the disk full, a second copy |
| Language | Vietnamese, English, both in one sentence, text without diacritics |
| Limits | Very long text, memory, battery, the connection gone |
| Server | Which Mattermost version, licence or setting it needs, and what shows without it |
| Sessions and drafts | Anything that could sign out, lose a draft, or send twice |
| Hard to undo | Data format, bundle ID, Keychain names, a new package |

## Rounds

Goal and main flow first, then the lenses, worst first. At most four decisions a round, worded so "ok" takes the recommendation. Print the round as text, end your turn, wait.

```text
**Q1. <title>**
<question>
A. <option>: <benefit>; <cost>
B. <option>: <benefit>; <cost>
→ Recommend A (<why>; B wins if <condition>)
```

When nothing is open, start one fresh subagent, never a fork, with only the docs diff and `grill.md`: "Three months later this failed, lost data or annoyed the person every day. Why?" Ask the findings that hold; record the rest with why they were dismissed.

## Finish

1. Write each decision into the doc that owns it, as current fact with its trade-off. A feature gets its own `docs/<feature>.md` when built, and `docs/product-design.md` then links to it. How: [app-write-docs](../app-write-docs/SKILL.md).
2. Show the docs diff and wait for a clear ok.
3. Commit the docs on the branch, push nothing, and write `Docs: <sha>` at the end of `grill.md`. Name the branch, the worktree and the next step, `/app-spec`.
