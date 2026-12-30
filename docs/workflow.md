# Workflow

How a change gets from an idea to the [base branch](../AGENTS.md#git).

## GitHub Flow

Start each change on a short-lived branch from the latest `main`. Contributors can use a fork. Open one pull request to `main` for each change, including hotfixes. The owner's [local release command](releasing.md#a-version) opens the version PR, waits for checks, squash merges it and tags the resulting commit. Later changes on `main` can be ahead of the latest download.

Use the [commit format](../AGENTS.md#git) for the PR title. Review the diff and test evidence, resolve conversations and wait for **Names and licences**. GitHub runs this check on every PR. Rust and Swift run on demand via **Actions → CI → Run workflow**. Run the full suite locally for code changes and before a release.

Use **Squash and merge**. The PR title becomes the default commit title. After the merge, update a clean local `main` with a fast-forward and remove the merged topic branch once its work is accounted for. Never push directly to `main`.

## Principles

1. **One change, one branch, one commit on the base branch.**
2. **Docs before code.** A decision is written in `docs/` before anything is built on it.
3. **Ask early, then run alone.** Questions come in the grill and at the start of a run. In between, the agent works without stopping and gathers what is left for one closing batch.
4. **The writer does not review.** A fresh reviewer who never saw the writer's reasoning reads the whole branch.
5. **A rule becomes a script only after it was broken once,** or when breaking it would leak or lose personal data. Until then it is a line in a rules skill.
6. **Nothing is pushed unless the person says push.**

## Steps

| Step | The person | The agent | Leaves behind |
| --- | --- | --- | --- |
| `/app-grill <idea>` | Answers in rounds, approves the docs | Asks about the goal, the main flow, then every case that could hurt; writes the decisions | Docs committed on a new branch, `plans/<slug>/grill.md` |
| `/app-spec` | Approves a split into parts, if any | Cuts the work into slices the person can try | `plans/<slug>/T<n>-*.md` |
| `/app-implement` | Answers what is asked at the start | Builds each ticket, runs all checks, gets one review, fixes | Local commits, `plans/<slug>/notes.md` |
| `/app-verify` | Answers what is still open, tries the app | Lists only what needs a person | A branch with nothing open |
| `/app-land` | Requests preparation, push or merge | Checks the topic branch and follows the PR process above for the steps authorized | A branch ready for review, or one squash commit on `main` after merge |

`/app-ship <slug>` runs spec to land with questions only at the start and the end. Publishing a branch, opening a PR and merging it each need permission.

```mermaid
flowchart LR
  G["/app-grill"] --> S["/app-spec"] --> I["/app-implement"] --> V["/app-verify"] --> L["/app-land"]
  I --> O["app-orchestrate<br/>one builder per ticket"] --> I
  I --> R["app-review<br/>two rounds at most"] --> I
  I --> K["app-risk-gate<br/>sensitive code only"] --> I
  SHIP["/app-ship"] -.-> S
```

## Which path

| The change | Start at |
| --- | --- |
| New feature, screen, permission, stored data, or anything sent off the Mac | `/app-grill` |
| Small behaviour change in one module that touches no sensitive area | `/app-ship <change>`; it shows the docs change and asks once |
| Refactor, version bump, tooling, or code that disagrees with the docs | `/app-implement <change>` |

## Sensitive areas

A branch that touches one of these also goes through `app-risk-gate`, one agent that only tries to break it:

- sign-in, the session token and the Keychain
- the outbox: what is sent, once and never twice
- the message database and its migrations, drafts, and what signing out removes
- links, files and pictures that somebody else sent
- signing and packaging scripts

## Beside the flow

| When | Skill |
| --- | --- |
| Something behaves wrongly | `app-diagnose-bug` |
| A screen is made or restyled | `app-design-screen`, against [design.md](design.md) |
| A question, a picture, a list of what to fix | `/app-ask`, `/app-show-me`, `/app-improve` |
| Stopping half-way, or picking work up | `/app-handoff` |
| Before a DMG | `/app-release-check` |
| A run went badly | `/app-retro` |

All of them, and the ones taken from GitHub: [skills README](../.agents/skills/README.md).

## Phases

The [product design](product-design.md) places every chosen feature in a phase. A phase is one or more changes, each through the steps above, and ends with the numbers of [development](development.md#performance) measured again.
