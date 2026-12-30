---
name: app-improve
description: The person runs /app-improve to look over a module, or the whole app, for bugs, risks, slow parts and code that is hard to change. Gives a ranked report and changes nothing.
disable-model-invocation: true
argument-hint: "<module | all> [bugs | ui | speed | privacy | structure | tests]"
---

# Improve

1. Pick the lenses from the argument; none given means bugs, privacy and structure.

   | Lens | Read |
   | --- | --- |
   | bugs | `## Verify` of [app-rust-rules](../app-rust-rules/SKILL.md), [swift-concurrency-pro](../swift-concurrency-pro/SKILL.md), `## Verify` of [app-swift-rules](../app-swift-rules/SKILL.md) |
   | ui | [app-ui-rules](../app-ui-rules/SKILL.md), [app-motion-rules](../app-motion-rules/SKILL.md), [swiftui-pro](../swiftui-pro/SKILL.md) |
   | speed | [swiftui-performance-audit](../swiftui-performance-audit/SKILL.md) |
   | privacy | [app-privacy-rules](../app-privacy-rules/SKILL.md) |
   | structure | Files over 400 lines, types that know too much, the same code twice |
   | tests | [app-test-rules](../app-test-rules/SKILL.md) |

2. For `all`, one fresh subagent per lens. Each finding needs a place, a case and a harm; drop the rest.
3. Check the top findings yourself, in the code.
4. Write `plans/improve/<date>-<area>.md`: at most ten findings, worst first, each with its size and the command that starts the fix. Tell the person the top three.
