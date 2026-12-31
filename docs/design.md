# Design

Panes of glass on a soft ground, one clear colour, movement that never stutters. From Slack come channels as rows, threads beside them and the box one writes in; from WhatsApp the bubbles of a chat. This page and `Sources/Core/DesignSystem` are the reference; `PICTURES=<folder> swift test --filter Pictures` draws the screens there are.

## The idea

- **One colour at a time.** It marks what is chosen and what to do now. Red, amber and green keep their meaning.
- **Messages first.** Everything else is quieter than the words people wrote.
- **Plain words.** A button says its result, an error says what to do.
- **No dead buttons.** What does not work yet is not shown.

## Colour

A screen asks `Theme` for a role, never for a colour. A theme holds each role for light and for dark, so another theme can replace all of them. Eight are ready: blue, indigo, purple, pink, orange, green, teal, mocha.

| Role | For |
| --- | --- |
| `text`, `secondary`, `tertiary` | Words, what belongs to them, hints and times |
| `ground`, `lightOne` to `lightThree` | The window and the three lights on it |
| `card`, `solid`, `edge` | A pane, one nothing shines through, the outline of what floats |
| `raised`, `hover`, `selected`, `line` | A tile, under the pointer, chosen or a quiet button, a divider |
| `mark`, `wash` | Signs and links, the ground behind them |
| `fillStart`, `fillEnd`, `onFill` | The main button, counts, the tile of a team, and what is written on them |
| `mine` | One's own message and reaction, and the open channel: the accent deep at night and pale by day, with the usual words on it |
| `red`, `amber`, `green` and their grounds | A state. Amber is also one's own name in a message |
| `online`, `away`, `busy` | The dot on a face |
| `bubble`, `code` | Somebody else's message, a block of code |

`ThemeTests` measures every theme, light and dark, on the dark and the lit side of the window: words 4.5:1 on panes, bubbles, plates and coloured labels; signs of presence 3:1; a pane 1.2:1 at night and 1.08:1 by day, where its shadow helps, its outline for more contrast 1.3:1, a line 1.25:1 and a chosen line 1.2:1 against what they are on. An accent is moved until it passes, so a theme never needs shades chosen by hand. At night a bright accent keeps its colour and has dark words on it, since darkened for white ones it would turn grey.

## Type, space and shape

The system font. Messages are 14 on lines of 20, code 12.5 on 18. Around them 15 semibold for a title, 13 for controls, 11.5 for what belongs to something. Up to three emoji alone are 34.

Corners are continuous: pane 18, box to write in 20, bubble 15 with a tail of 7 at its writer, tile 10 to 13. Buttons and counts are capsules. Panes stand 10 apart. The window starts at 1280 × 800 and goes down to 900 × 600. Text never runs wider than 820, a bubble not wider than 560.

## Messages

| | Rows, the first choice | Bubbles |
| --- | --- | --- |
| Form | At the left across the pane, like Slack | One's own at the right in the colour, like WhatsApp |
| Name and face | At the start of a run, 5 minutes at most | None with one person, else at the end of a run |
| Time | Beside the name | Behind the last line where it fits; one's own with a tick once it is on the server |
| Behind it | The pane | A wallpaper: doodles, dots, plain or a picture |

The doodles are signs of macOS on one tile that the render server repeats. A picture is kept at 1600 points at most, in the app's folder.

A thread begins with its message on a plate, then how many replied, then the replies in the form of the place it belongs to. A message that is on its way is paler. **New** stands above the first unread one for as long as the place is open. A short conversation stands at the bottom.

Above a channel stand its name, a star, a bell, a search (⌘F) and its menu, and below them tabs: the messages, its files as tiles or a list, and its pins. A search looks at messages and at the names of files, and stays in the conversation: its words are marked there, and ↩ and the arrows go from one message to the next, loading older ones on the way. The same messages can be seen as a list. A tab is asked for when it is opened and forgotten when it is left. Under another tab the conversation keeps its place, and nothing in it counts as read.

## Parts

`Choice` instead of a picker, `asks` with a `Question` instead of a dialog of macOS, `Pane` and `Backdrop`, `Face`, `SignButton`, `MainButtonStyle`, `QuietButtonStyle`, `CountBadge`, `LabelledField`. A sign alone always has a label for VoiceOver and the pointer.

The backdrop is one small picture, stretched. As gradients the size of the window it took tens of megabytes. Real Liquid Glass (`Glass.swift`) is on what floats or is pressed: the sidebar, the box to write in, menus and popovers, the bar over a message, main buttons and the plate of tabs. Messages run under the box and come to rest above it (`ListCover`). The name above them has a faint line below it, only while something is under it. The panes of the channel and the thread are a plain colour: a blur as large as they are, behind a list that scrolls, would be paid for in every frame. Popovers have the glass of macOS, so nothing in them paints a ground.

A window has 8 bits for each colour. macOS would choose 16, which doubles what every layer takes. Out of sight, the app forgets its large pictures; they are on the Mac and come back when they are drawn, with a plain place for each until then.

Panes have no outline. Their light and a soft shadow tell them from the window, since outlines stood inside the outline of the window. The box to write in gets a faint one while something is typed. With **Increase Contrast** in macOS the outlines of the panes are there.

The window is held by the top of the sidebar, a header or the edge around the panes. A double click there fills the screen, and another one undoes that. There are no buttons for the sidebar and for going back: ⌃⌘S, ⌘[ and ⌘] do it, as the View menu says.

## Widths

The sidebar and the thread are never narrower than at first and can be dragged wider; the channel keeps at least 290 points.

## Themes

A theme is a set of shades for every role in light and dark. Eight are set by hand; the rest, and those the person makes, come from a recipe of three colours: accent, second light and background. `ThemeRecipe` moves each shade until words on it have a contrast of 4.5, whatever the colours are, and the tests hold every theme to that. The recipe is also the id, so sharing one is copying a line. A message of somebody else is tinted with the sign colour of the theme, not grey.

## Menus and choices

Every menu is an `ActionMenu`: groups of lines with a sign on one plate, on a right click or behind a button. What has more behind it slides in on the same plate. Choices side by side are `Segments`, where one plate slides to the chosen one, a frame after the choice so that the page it opens does not hold it up.

The pointer is a hand over everything that can be clicked: buttons, menus, rows and what stands in messages. macOS keeps the hand for links; we chose it everywhere because the people who use the app come from Slack and the web, and the owner prefers it. `BareButtonStyle` gives it, so no button of the app is `.plain`.

## Over the window

Threads, saved messages and a search over every channel are pages in the place of a conversation (`BoardPage`), and the channel is closed meanwhile. Only one is held at a time. A message there says where it stands, and a click goes to it in its channel, lit for a moment. One too old to be loaded opens as a thread instead.

The page of files keeps small pictures cut to the tile (`SmallPictures`, up to 18 MB) and fetches four at once, the last one asked for first. They are given back when the page is left. Large ones, one for each tile, pushed each other out of memory and were fetched again without end.

The bar over a message stands at its top, close behind the words, and before one's own bubble. Over a long message it comes along when the pointer is further than 120 points away.

Menu lines, account controls and quick reactions light up under the pointer. A reaction on a message lights up at once. After a short pause a small glass card shows its emoji, the names available and how many more people reacted. It stays inside the list and flips below the reaction when there is too little room above. It lets clicks through and leaves when the list scrolls.

⌘K is one box of real glass in the middle of the messages, as are the panels for people and channels. Nothing behind it is darkened. It takes the cursor and Escape before anything else. It shows the last places until something is typed. Tab goes into the chosen one, and what is typed then is searched in its messages; the open conversation can be searched without that. A file that is still loading has light passing over its place (`Skeleton`), and fades in when it is there. The form to sign in is dark for everybody, and pieces of a chat go round behind it: a message, reactions, a file, some code. They are flat pictures drawn once from views, and Core Animation moves them at 30 frames a second, only while the window can be seen. The form has no box around it: a logo, a title, the fields and one white button stand on the ground itself, which is darkest there. `--sample sign-in` opens it without signing out.

The dot on a face is full for somebody who is here, away or busy, and a ring for somebody who is not, so that colour alone does not have to tell.

## Movement

A thread, and the sidebar, slide on the render server of macOS (`Slide`). Everything is laid out once for where it ends; then Core Animation moves each part there from where it was: the pane, the far edge of the channel's plate, own messages and the send button. It all starts when that one turn reaches the screen, so the work before it holds nothing up on its way, and the app draws no frame of it. Movements are added to each other, so turning around half way has no jump. A pane that leaves is taken apart only when it is out of sight. The first frame, which does the work, still takes longer than others: `scripts/measure.sh` counts the frames of it.

`Movement.press` for a click, `morph` for what comes, goes or changes size, `quick` for colours. All stop for Reduce Motion, where a change happens in place. New messages scroll in; older ones come in above without moving what is read by a point. Nothing moves at rest.

## Results before the work

| What the person does | What shows, and when |
| --- | --- |
| Sends a message | It stands in the list at once, paler until the server has it. Refused: the reason, **Try again** and **Delete** |
| Reacts, saves a message, mutes a channel | The result at once. Refused: it goes back |
| Sends or fetches a file | How far it is, in the place of the file |
| Opens a channel, a list or a search | Its skeleton at once, then what comes |
| Changes the profile, the password or two-step sign-in | That it is running. Done only once the server has confirmed it |
