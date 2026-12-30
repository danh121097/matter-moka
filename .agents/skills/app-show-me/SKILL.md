---
name: app-show-me
description: The person runs /app-show-me to see the app, a module, a flow, a screen or a branch as pictures instead of text.
disable-model-invocation: true
argument-hint: "<what to show>"
---

# Show me

1. Read the code and docs it is about. Draw only what is there; mark what is only planned.
2. Pick the smallest picture that answers:

   | To show | Use |
   | --- | --- |
   | Modules and who imports whom | A box diagram from `Package.swift` |
   | What happens step by step, and what can fail | A sequence or state diagram |
   | A screen | Pictures of the real views in light and dark |
   | A branch | Before and after, then the files that matter |

3. One idea per picture, at most about ten boxes, names as in the code.
4. Under it, two or three lines: what to notice and what is not shown.
