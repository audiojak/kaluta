# 1. Open the app in the morning and find out what needs attention

**The job:** launch Kaluta and know, without working yet, what the day
holds and what to start with.

**Where:** the Dashboard (`StartScreenView`), the dialog that sits over
it at launch, and the mail window one key away.

## How it was walked

Pressed on the build Mac with `walks/01-morning.walk` (three launches:
the Dashboard at three sizes; the launch dialog answered with Return;
to Mail and back). One picture, `10-mid-triage`, is from an
exploratory run of job 2 and shows the Dashboard after three triage
decisions.

What could not be reached:

- **Dark.** The harness asks for dark with a launch argument the app
  does not act on: every picture it named dark came out light, and
  those were deleted. Dark is judged only from the atlas's stills
  (`img/atlas/dashboard-dark.png`), which have the launch dialog over
  them and are dimmed by it.
- **The bottom of the Dashboard.** The harness has no scroll step, no
  key scrolls the Dashboard (J01-1), and the build Mac's screen stops a
  window at 942 points, which is still not tall enough. *Done today*,
  the key hints and *Open Mail* are read from the source
  (`StartScreenView.swift:129–142`).
- *Tidy the Inbox* and the meeting brief's disclosure: the demo shows
  no tidy suggestions, and the brief line appeared only in the
  mid-triage picture.
- Going from 820 wide back to 1200 in one launch: the window came back
  869 wide. A limit of the harness's size step; each size here is
  taken going down.

## The steps

| # | Key or click | What happens | Picture |
|---|---|---|---|
| 1 | launch | The Dashboard, dimmed, under "Your Writing Guide Is Ready to Review" | ![](img/01/01-launch-light.png) |
| 2 | Esc | The dialog goes; the Dashboard at 1200 × 760 | ![](img/01/02-dashboard-light.png) |
| 3 | ↓, Space | Nothing: the Dashboard does not scroll by key | ![](img/01/03-after-down-space-light.png) |
| 4 | (window made 942 tall) | The eighth card comes into view; the footer still does not | ![](img/01/04-tall-light.png) |
| 5 | (window made 820 wide) | Three columns kept; one title wraps | ![](img/01/05-at-820-light.png) |
| 6 | launch, Return | *Review Now*: the window becomes *Proposed Rules* | ![](img/01/06-review-now-light.png) |
| 7 | Esc | Back on the Dashboard, without the catch-up line | ![](img/01/07-review-esc-light.png) |
| 8 | launch, Esc, M | The mail window | ![](img/01/08-mail-light.png) |
| 9 | Esc | The Dashboard again, again without the catch-up line | ![](img/01/09-dashboard-again-light.png) |
| 10 | (after three triage decisions, Esc) | The estimate has risen; the next card does not say a set is under way | ![](img/01/10-mid-triage-light.png) |

**Count.** One key (Esc) between launch and a readable Dashboard; then
none to learn the day, and Return to start. One mode change (dialog to
Dashboard). The mouse is needed to scroll to *Done today* and the
footer, to open the meeting brief, and to follow the catch-up link
(which only repeats Return).

**The five-second test at 1200 × 760.** In sight: the date, "About 26
minutes of mail today.", "9 new since Saturday 7:04 PM", the next
workflow with three conversations worth a look, and the first row of
cards. Cut by the bottom edge: the second row of cards, through its
third line. Out of sight: the eighth card, *Done today*, the key
hints, *Open Mail*. At 820 the fold falls through the second row's
second line.

**Waits on a model.** None on this screen: the counts and the estimate
come from the store (`refreshWorkflowOverview`), 300 ms after any
change. The "worth a look" reasons and the waiting-on-others count are
written by background jobs that call a model after sync; with a real
agent they would fill in over the first minutes, as the count did in
picture 10.

## Findings

| Id | Sev | Finding | Where | Rests on |
|---|---|---|---|---|
| J01-1 | 2 | **The keyboard cannot scroll the Dashboard.** ↓, Space and the rest do nothing, so everything under the fold needs the mouse on a screen whose footer says "Return starts · 1–8 chooses". The workflows scroll by the same keys. | Dashboard | pictures 02, 03; `StartScreenView.swift:71–94` against `WorkflowHostView.swift:129–137` |
| J01-2 | 2 | **A third of the Dashboard is under the fold at the default size**, and the fold cuts the second row of cards through its estimate line, so the screen looks broken, not continued. *Done today* and the way to Mail are not in sight even in a window 942 points tall. | Dashboard | pictures 02, 04 |
| J01-3 | 2 | **The launch dialog covers the next card and takes Return.** It sits exactly over "Triage what's new" and dims the rest; its default button leaves the Dashboard for *Proposed Rules*. Return is also the Dashboard's own start key, so the morning's habitual key lands in rule review. | launch | pictures 01, 06; `GuidePrompt.swift:97–108` |
| J01-4 | 2 | **"9 new since…" is shown once.** Any departure counts as having looked: after M and Esc, or after *Review Now* and Esc, the line is gone, though nothing was triaged and the card below still says 9 new. The one line that says what changed overnight does not survive a glance elsewhere. | Dashboard | pictures 02, 07, 09; `StartScreenView.swift:63` |
| J01-5 | 2 | **The cards have no surface in light.** They are white on a white window: six blocks of text with a keycap floating 280 points from its title. Nothing says where one card ends or that it can be pressed; the dimmed ones ("Waiting on others", "Follow-ups") read as text that failed to load. | Dashboard | picture 02; `Workflow.swift:99` (the surface is the text background colour) |
| J01-6 | 2 | **Three counts for one thing.** The dialog says 3 decisions, *Proposed Rules* says "0 of 3", the *Teach Kaluta* card says "5 to decide", and the sidebar shows 3 on Writing Guide and 2 on Facts. All true, none reconciled. | launch, Dashboard, sidebar | pictures 01, 06, 02, 08 |
| J01-7 | 2 | **The estimate rose while work was being done:** 26 minutes at launch, 33 after three decisions, because *Waiting on others* went from "Nothing waiting" to 14 when its background check finished. The headline is honest but gives no reason, and reads as work growing under the user. | Dashboard | pictures 02, 10 |
| J01-8 | 2 | **The next card does not say a set is under way.** Left after three decisions, it reads "7 new conversations · 1 reminder to come" as if fresh; the small cards say "In progress ·" in the same case. | Dashboard | picture 10; `StartScreenView.swift:174–260` against `313–315` |
| J01-9 | 2 | **The same decisions, two sets of keys.** *Review Now* opens a review where Return accepts, E edits and ⌫ rejects; the *Teach Kaluta* workflow one card away decides the same proposals with E to accept and W to edit. | Proposed Rules, Teach Kaluta | picture 06; `WorkflowCommand.swift:112, 142` |
| J01-10 | 1 | At 820 wide "Waiting on others" wraps to two lines and its dot sits between them, so the third column's heading is out of line with the other two. | Dashboard | picture 05 |
| J01-11 | 1 | Empty cards are drawn at 60% opacity over white: "Nothing waiting" and the keycap's 4 and 8 are close to unreadable. Contrast was not measured; it looks under 3:1. | Dashboard | picture 04; `StartScreenView.swift:285` |
| J01-12 | 1 | The worth-a-look lines name three conversations but are not controls: Return starts at the first whatever was read. | next card | picture 02 |
| J01-13 | 2 | **In the mail window the day is still not said.** "Primary · 99 unread" is its only figure; a tip card ("Categories") holds the top of the list on the same launch that showed the dialog. | mail window | picture 08 |

## November's findings for this job

| | Finding | Now |
|---|---|---|
| F7 | Half the Dashboard is below the fold | **Confirmed**, and sharper: no key scrolls it (J01-1, J01-2) |
| F17 | The mail window says nothing about the day | **Confirmed** (picture 08) |
| F16 | Getting in can cost several interruptions | **Confirmed**: the dialog over the Dashboard, then a tip card in Mail, on one launch (pictures 01, 08) |
| F19 | Two Dashboard controls need the mouse | **Not checked**: no tidy suggestions in the demo; the brief line was seen (picture 10) but not opened. The catch-up link is a third |
| F22 | Two voices | **Confirmed**: "Nothing waiting" on the Dashboard, "No Message Selected" in Mail (pictures 02, 08) |
| F4 | One place, three names | **Fixed since** on this screen: the sidebar, the workflows' back button and the end screen all say "Dashboard" (pictures 08; job 2). One remnant is J02-5 |
| F3 | ⌘0 bound twice | **Fixed since**, from the source: Dashboard is ⌘0 and Mail is ⌥⌘0 (`KalutaApp.swift:233–238`). Not pressed |

## Campaign readiness

A campaign needs the Dashboard to say, each morning, how each running
campaign stands (sent, answered, bounced, owed) and to start its daily
round with one key.

- **The daily round as a card: nearly.** The grid has room (eight
  cards leave a ninth cell empty) and a card already carries a count,
  an estimate and a key. But the cards are the fixed list
  `WorkflowKind.all`; a campaign is not a kind, and there may be
  several.
- **A state per person: no.** A card shows one count and one line.
  "12 answered · 3 bounced · 5 owed" needs a second line or a strip of
  figures the card has no place for.
- **Figures over time: no.** Everything here is today's; *Done today*
  is the only memory and it is under the fold.
- **The first screen is full.** Campaign cards would go under the
  fold with *Done today* unless the grid is tightened (the cards are
  120 points tall and a third of each is empty).
- **The catch-up line** would be the place for "4 replies to your
  campaign since yesterday", but it vanishes on the first departure
  (J01-4).
