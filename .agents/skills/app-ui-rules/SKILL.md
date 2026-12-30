---
name: app-ui-rules
description: Use when building or reviewing a screen, control, panel or animation in this app.
---

# UI rules

The look, every token and every part: [docs/design.md](../../../docs/design.md). How to make a screen: [app-design-screen](../app-design-screen/SKILL.md). How it moves and answers a click: [app-motion-rules](../app-motion-rules/SKILL.md). These rules hold on top.

- Colours, spacing, corners, type and motion come from the tokens. No raw number or colour in a screen.
- The same view or chain of modifiers in a second place becomes one part, in `DesignSystem` when a second screen uses it.
- One main action per screen. Use the system control before drawing your own.
- Every screen has its empty, loading, error and no-permission state. The no-permission state says why it is needed and opens the right page of System Settings.
- Data that is still on its way has a skeleton in the places and sizes of what comes, which then turns into it. Never a gap that fills at once, a spinner or "Loading…" in its place. Only the first read waits: a refresh leaves what is there, also that there is nothing. What may never come, gets none.
- Ask for a permission when the person first uses the feature, never at launch.
- Everything works by keyboard: Return for the main action, Escape to close. Custom controls have a VoiceOver label and state.
- Drawing is not free: real glass, blur, masks and `drawingGroup` stay on small parts, a shadow is `.shadow(color:)` on the shape and never `.shadow(.drop)` in its fill, a line with a gradient is the gradient masked by the line (both else become a picture as large as the shape), what comes with a screen or moves often has no `Canvas`, `draw`, `textRenderer`, `.symbolEffect` or shape that changes its own path (macOS draws each frame of these in the app with some hundred megabytes; move, scale, fade or mask what is drawn once), and a value over all channels or messages is worked out once, not in every row.
- The message list is AppKit: a row's layout is made off the main thread and drawn in one view. No hosted SwiftUI view in a row.
- Nothing takes the focus from the message being written, unless the person clicked or typed for it. Return never sends while an input method composes a word.
- Words are plain and name what happens. A button says its result.

## Verify

- Light and dark, smallest window size, long Vietnamese text, 200 items.
- Every state above can be reached and looks right.
- Open it before its data is there: the skeleton stands where the data will, nothing jumps when it comes, and nothing blinks at the next refresh, also with no data at all.
- Keyboard only, then VoiceOver.
- Pictures of every state compared with the other screens, not assumed.
