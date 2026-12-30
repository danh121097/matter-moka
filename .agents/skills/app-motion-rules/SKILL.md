---
name: app-motion-rules
description: Use when building or reviewing anything the person sees change or clicks in this app - every screen, the panel, a control, a flow, and the store behind it. Everything that changes moves, and every action shows its result before the work behind it is done.
---

# Motion and answering rules

The tokens, and what a click may show before it is true: [Movement](../../../docs/design.md#movement) and [Results before the work](../../../docs/design.md#results-before-the-work). They hold for every screen, view and flow. A view you touch keeps no swap without a movement, also one that was there before.

## Everything that changes moves

| What changes | How |
| --- | --- |
| A pane, a notice or a state comes or goes | A transition of offset or scale with opacity, and `.moves(Movement.morph, value:)` on what holds it |
| A new message at the end | The list scrolls to it. Rows above never move |
| Older messages come in above | Nothing the person reads moves by a point |
| A number | `.monospacedDigit()`, and its colour changes along |
| A symbol | `.contentTransition(.symbolEffect(.replace))` |
| A press, the pointer | The button styles of `DesignSystem` |
| The first data | Its skeleton, by [app-ui-rules](../app-ui-rules/SKILL.md) |

- Animate where the value is, on the smallest view that holds all it moves.
- `moves` for places and sizes, since it stops for Reduce Motion. A bare `.animation` only for colours and fades.
- A button keeps its width when its words change.
- More movement never means movement at rest, a longer one, or one that has to end before the next click counts.

## Every action answers at once

Find the row of the action in the table of [the doc](../../../docs/design.md#results-before-the-work): it shows its result, that it has begun, or only what is known. Then:

- Change what is shown in the same call as the click, before the first `await`.
- A message shows the moment it is sent, marked as on its way. The core keeps it through a quit and a lost connection.
- Keep the guess beside the truth and show `pending ?? known`. What is saved, logged or used by another action is the truth.
- Success takes the guess away in the same update that brings the truth, so nothing blinks. Failure takes it away too, and a notice says what went back and why. Never go back without a word.
- The last click wins. An older answer, or a refresh that was already on its way, changes nothing.
- A control stays clickable unless a second click does harm. Then it says what is running; being pale is not enough.
- A guess ends: by an answer, a time limit or a visible cancel. After a quit in between, the next start shows the truth.

## Verify

- Click everything the diff touches: does the thing itself change in the next frame?
- Hold the work back, let it fail, click twice, quit in between: is what is shown right each time, and is the reason told?
- Does anything claim a message sent, read or deleted before it is true?
- Is there a still swap left in a view the diff touches?
- Pictures of the real screen with data in it, one per frame of each new movement, one run for each since a picture takes longer than a frame. Could each one be shown to somebody? No words over other words, no empty place, nothing that jumps, is squeezed or stops half-way.
- With Reduce Motion everything is said without moving, and a few seconds after the last change nothing moves at all.
- Does a test hold the work back and see the answer before it ends, and another let it fail and see it go back?
