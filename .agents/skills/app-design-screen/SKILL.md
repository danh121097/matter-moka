---
name: app-design-screen
description: Use when creating or restyling a screen, panel or shared control of this app, so that it matches docs/design.md and is checked by looking at pictures of it.
---

# Design a screen

The look is settled: [docs/design.md](../../../docs/design.md). Do not offer other styles or palettes.

1. **Look** at the running app and at the part of the doc about this kind of screen. A new screen takes its layout from the ones that are there; the tokens and rules are in [docs/design.md](../../../docs/design.md).
2. **Decide the order.** One thing in focus, one main button. Write down what the person does here most, and put it in the middle, with what belongs to it on the right.
3. **List the states:** empty, loading, live, just clicked, done, put back after a failure, error, no permission, very long text, 200 rows, the smallest window.
4. **Build from tokens and shared parts.** A new part goes into `DesignSystem` when a second screen will use it. No raw colour, size or duration in a screen. For how a kind of control is built well in SwiftUI, read its page in [swiftui-ui-patterns](../swiftui-ui-patterns/references/components-index.md).
5. **Take pictures** of every state in light and dark with made-up data, into `plans/<slug>/screens/` of the main checkout. Rendering a view to a file is enough; the app does not need to run. For a movement, take one picture per frame from the click to the end.
6. **Compare** each with the other screens, side by side, and fix what differs without a reason:
   - Does the eye land on the right thing first?
   - Are the colours, corners and gaps the ones in the doc?
   - Is there a line, box, colour or word that can go?
   - Is inner space smaller than outer space?
   - Does Vietnamese text with stacked accents fit its line?
7. Check the rules in [app-ui-rules](../app-ui-rules/SKILL.md) and [app-motion-rules](../app-motion-rules/SKILL.md), then [swiftui-pro](../swiftui-pro/SKILL.md) for the code.

Show the person the pictures, not a description of them.
