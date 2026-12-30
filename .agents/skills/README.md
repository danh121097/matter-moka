# Project skills

One folder each, read by Codex here and by Claude Code through `.claude/skills`. The flow between them is in [docs/workflow.md](../../docs/workflow.md).

## Ours

| Skill | Kind | Started by | Does |
| --- | --- | --- | --- |
| [app-grill](./app-grill/SKILL.md) | workflow | Person | Settles every decision that hurts when wrong, into `docs/` |
| [app-spec](./app-spec/SKILL.md) | workflow | Person | Cuts the docs into tickets |
| [app-implement](./app-implement/SKILL.md) | workflow | Person | Builds, checks and reviews a branch alone |
| [app-verify](./app-verify/SKILL.md) | workflow | Person | Settles what needs the person |
| [app-land](./app-land/SKILL.md) | workflow | Person | Prepares a topic branch for a squash PR into `main` |
| [app-ship](./app-ship/SKILL.md) | workflow | Person | Spec to land in one run |
| [app-orchestrate](./app-orchestrate/SKILL.md) | process | Agent | Splits work between builders and brings it back |
| [app-build-ticket](./app-build-ticket/SKILL.md) | process | Agent | Builds one ticket |
| [app-worktree](./app-worktree/SKILL.md) | process | Agent | Creates, lands and removes worktrees |
| [app-design-screen](./app-design-screen/SKILL.md) | process | Agent | Makes a screen match the reference, checked by pictures |
| [app-diagnose-bug](./app-diagnose-bug/SKILL.md) | process | Agent | Proves a cause before a fix |
| [app-review](./app-review/SKILL.md) | process | Agent | One fresh review of a branch |
| [app-risk-gate](./app-risk-gate/SKILL.md) | process | Agent | Tries to break sensitive code |
| [app-write-docs](./app-write-docs/SKILL.md) | process | Agent | Puts each fact in its one place |
| [app-deps-update](./app-deps-update/SKILL.md) | process | Agent | Packages, crates and outside skills |
| [app-swift-rules](./app-swift-rules/SKILL.md) | rules | Agent | Modules, state, errors, files |
| [app-rust-rules](./app-rust-rules/SKILL.md) | rules | Agent | The core, the bridge, what crosses it |
| [app-ui-rules](./app-ui-rules/SKILL.md) | rules | Agent | What every screen must do |
| [app-motion-rules](./app-motion-rules/SKILL.md) | rules | Agent | Everything that changes moves, every click answers at once |
| [app-privacy-rules](./app-privacy-rules/SKILL.md) | rules | Agent | Sessions, messages, network |
| [app-test-rules](./app-test-rules/SKILL.md) | rules | Agent | What is worth a test |
| [app-ask](./app-ask/SKILL.md) | ask | Person | Answers, changes nothing |
| [app-show-me](./app-show-me/SKILL.md) | ask | Person | Pictures instead of text |
| [app-improve](./app-improve/SKILL.md) | ask | Person | A ranked list of what to fix |
| [app-handoff](./app-handoff/SKILL.md) | upkeep | Person | Pause a branch, pick one up |
| [app-release-check](./app-release-check/SKILL.md) | upkeep | Person | Before a DMG |
| [app-retro](./app-retro/SKILL.md) | upkeep | Person | Learns from a bad run |

The roles they start are in `.claude/agents` and `.codex/agents`: `app-builder`, `app-reviewer`, `app-gate`.

## From GitHub

Text only, copied at the commit below, MIT, each with its `LICENSE`. Left out: icons and plugin files.

| Skill | Source | Commit | For |
| --- | --- | --- | --- |
| [swiftui-pro](./swiftui-pro/SKILL.md) | [twostraws/SwiftUI-Agent-Skill](https://github.com/twostraws/SwiftUI-Agent-Skill) | `f2920b6` | Current SwiftUI, data flow, accessibility |
| [swift-concurrency-pro](./swift-concurrency-pro/SKILL.md) | [twostraws/Swift-Concurrency-Agent-Skill](https://github.com/twostraws/Swift-Concurrency-Agent-Skill) | `bee3f69` | Actors, cancellation, streams |
| [swift-testing-pro](./swift-testing-pro/SKILL.md) | [twostraws/Swift-Testing-Agent-Skill](https://github.com/twostraws/Swift-Testing-Agent-Skill) | `2d6bba1` | Writing Swift Testing well |
| [swiftui-ui-patterns](./swiftui-ui-patterns/SKILL.md) | [Dimillian/Skills](https://github.com/Dimillian/Skills) | `05ba982` | How each kind of control is built |
| [swiftui-performance-audit](./swiftui-performance-audit/SKILL.md) | [Dimillian/Skills](https://github.com/Dimillian/Skills) | `05ba982` | Slow or stuttering screens |

Never edit or add to these folders, even where their text says to: a changed copy can no longer be compared with its source. `swiftui-ui-patterns` names four pages its author never wrote (webview, composer, text-input, design-system).

Our rules win where they differ:

- They write for iOS first. Tab bars, haptics, 44-point touch targets and iPhone sizes do not apply here; AppKit is fine for the menu bar, panels and global shortcuts.
- "Avoid hard-coded padding and font sizes" means: use the tokens of [docs/design.md](../../docs/design.md).
- They never decide the look, the system version or a new package.

General SwiftUI design skills were left out on purpose: the ones looked at bring their own palette, fonts or corner sizes, which would pull screens away from [docs/design.md](../../docs/design.md).

## Writing one

- Ours are named `app-<name>`, so no global skill hides them and the product's name can change.
- A skill only the person starts sets `disable-model-invocation: true`, and `agents/openai.yaml` with `allow_implicit_invocation: false` for Codex.
- Under 100 lines, in English, with no model name or effort level. A rules skill ends with `## Verify`, the list its reviewer answers.
