# The mail window: a sidebar and one column

Part 6 of `docs/plans/visual-audit-2026-12.md`. The arrangement was
decided before the run (decision 8): the sidebar and one column that is
the list; a conversation opens in the list's place and Esc returns;
grouping the list by what is needed is an option, off by default; no
peek and no second pane. This page designs it and settles what the
decision left open. It is drawn, and can be tried by key, in the
prototype ([prototype/index.html](prototype/index.html#inbox)).
November's five drawings (`../2026-11/layouts.md`) stay for reference;
this replaces that page's recommendation.

## Today's window, measured

From the pictures in `img/atlas/` at 1200 by 760
(`mail-inbox-light.png`, `mail-kaluta-answer-light.png`):

- Four columns when Kaluta's column is open: sidebar (about 230
  points), list (370), reader, Kaluta (330). The reader is about 570
  points wide with Kaluta's column closed and about 370 with it open.
  That is better than the 250 November measured (the reader was given
  a minimum since) and still nine words a line.
- The list shows six conversations, each on four lines (sender,
  subject, two of preview), under a row of category tabs that are
  icons and, in the demo, a tip card that takes the height of two
  more.
- With Kaluta's column open the toolbar no longer fits and folds its
  last items into an overflow.
- Three regions scroll on their own, and a fourth when Kaluta answers.

The list has too little width to say anything and the reader has too
little to be read in. One column gives each of them the whole window in
turn.

## The arrangement

```
┌──────────┬───────────────────────────────────────────────┐
│ Today    │ Inbox · 4 new · 11 conversations   [Group  G] │
│ Inbox  4 ├───────────────────────────────────────────────┤
│ Waiting  │ Taylor Chen   Interview feedback…  preview…   │
│ Tasks    │ Avery Kim     Launch date: go…     preview…   │
│ Sent     │ Priya Nair    Re: Would you be…    [campaign] │
│ Drafts   │ …                                             │
│ Campaigns├───────────────────────────────────────────────┤
│ Kaluta   │ J K move · Return open · E archive   Ask Kaluta… │
└──────────┴───────────────────────────────────────────────┘
```

At 1200 wide the sidebar takes 216 points and the column 984.

### The list

A row is **one line** from about 900 points of column width: sender
(150 points), subject in the display face, then the preview running to
the edge, then what Kaluta has ready (*3 answers ready*, *Nudge
ready*), a label or campaign chip, and the time. Fifteen conversations
show at 760 high where six do now, and each says more: at 984 points
the preview has room for about twelve words after a full subject.

Below 900 points a row takes two lines (sender and time; subject and
preview), as a narrow window's list does today.

The header says what the list is and how much of it is new, and holds
the one control that changes the list (grouping). Category tabs, where
an account has them, sit in the header as words, not icons (November's
F11).

What the extra width is **not** used for: columns. A table of sender,
subject, date and size reads as a database and invites sorting, which
the Inbox does not need. Clean Up keeps its grid.

### A conversation, in place

Return (or a click) replaces the list with the conversation:

- A bar: *Esc Inbox*, where one is (*3 of 11 · Answer* when grouped),
  and who is next (*Next: Emerson Silva*). This is what stands in for
  seeing the list.
- A reading column of at most 720 points, centred, in the reading
  face: the subject, who and when, the messages.
- Kaluta's ready answers directly under the last message, numbered;
  each opens to edit before sending (ADR 0018, decision 4, unchanged).
- The actions as words with their keys: Reply, Archive, Task.

**J and K move to the next and previous conversation without going
back to the list.** E archives and goes on to the next, so a run of
mail is: Return, read, E, read, E, read, Esc. This is the pattern the
references converge on (`references.md`, *Mail without three
columns*) and the thing that makes one column bearable.

### Coming back

Esc returns to the list with the conversation just left selected and
the scroll where it was. A conversation archived while open is gone
from the list and the one after it is selected; the Undo notice is
shown over the list as it is now.

**Esc only ever closes what was opened** (a conversation, the palette,
a writing screen). It never goes from the list to the Dashboard: that
was November's F23, and it is settled here by giving Today a place in
the sidebar and a key (T, and ⌘0 as now). Each level has one way out
and it is the same key, which is what the platform means by it.

### Grouping, as an option

G, or the header's button, groups the list by what is needed:
*Answer*, *Decide*, *Waiting on others*, *Read when you can*, each
with a count, empty groups not shown. The choice is kept per mailbox.

- The groups come from the triage suggestions that exist; nothing new
  is inferred.
- **With no agent ready, or before the suggestions job has run, the
  button is there and says why it cannot be used** (*Kaluta has not
  looked at this mail yet*), and the list stays by date. A group is
  never guessed.
- Moving a conversation to another group is one key and counts as a
  correction, as *Correct it once* does for routines.
- In a conversation opened from a grouped list, J and K cross from one
  group into the next, and the bar says which group one is in.
- The mail service's label colours stay on the chips; the groups carry
  colour only in their headings, so the two do not compete (November's
  open question).

Off by default, as decided. The Dashboard's *Next* card opens the
Inbox grouped, since triage is what that card is for.

### Kaluta's column

It goes. With no third column to sit beside, it would be the second
column the decision rules out. In its place:

- **The prompt** is the line at the foot of the column, on every
  page, as it already is under the reader.
- **An answer** opens over the lower part of the column as a sheet of
  the column's width (the reading column's 720 points when a
  conversation is open), with its evidence a key away, and Esc closes
  it. A long exchange can be given the whole column: it is then a page
  like any other, with Esc back to where one was.
- **What Kaluta did** (the row-per-tool transcript November's F6
  complained of) is one line that opens.

What is lost is reading a message and a long conversation with Kaluta
side by side. November asked whether anything needs that; the walk
found no job that does.

### The sidebar

Today; Inbox, Waiting on others, Tasks, Sent, Drafts; **Campaigns**,
each with the number of replies to answer; Kaluta (Teach Kaluta,
Agents, What Kaluta knows, Routines); labels.

- At 900 points and narrower it hides, and ⌃⌘S or the toolbar button
  shows it over the column. ⌘K reaches every place in it with counts,
  which is what makes hiding it safe.
- It is the only navigation. The toolbar keeps search, compose and the
  sidebar button, labelled (November's F12).

### One shape for every page

Search results, Tasks, Waiting, the knowledge pages, a campaign and
Today are all the same thing: a page in the column, with a header that
says what it is, rows or a reading column beneath, and the keys at the
foot. A workflow (Triage, Replies, a campaign's round) still takes the
whole window, sidebar hidden, one thing at a time, as ADR 0018 says;
Esc leaves it and the place is kept.

This is also the answer to the plan's open question 3: **the Dashboard
stops being a separate place.** It is the first page in the sidebar.
The window still opens on it.

## What is given up, and what it costs

| Job | Today | One column | Difference |
|---|---|---|---|
| Read the next five conversations | ↓ ×5 | Return, J ×4, Esc | one key more, once |
| Skim twenty short messages without acting | ↓ ×20, list in sight | Return, J ×19, Esc; list out of sight | the same keys; the list is not seen |
| Archive five in a row from the list | E ×5 | E ×5 | none |
| Read one, then pick another by eye | click | Esc, click | one key more each time |
| Reply from the mail window | R, a window opens | R, in place | one window fewer |
| Go to another mailbox | click, or ⌘K | click, or ⌘K | none |
| Reader width at 1200 / 820 | 570 / about 465 | 720 (capped) / 720 | wider, and it no longer gives way |
| Conversations in view at 760 high | 6 | 15 | more than twice as many |

The real cost is the fourth row and the second: choosing what to read
next by looking at the list while reading. The bar's *Next:* line and
the position cover the common case, which is "the next one"; they do
not cover "that one, further down". If use shows that to hurt, the
remedy is a list of the next few senders in the bar, not a second
pane.

## Scored as November scored

Against today's window as the control; 1 poor to 5 good; from the
drawing and the prototype, not from use.

| | Today's window | Sidebar and one column | …with grouping on |
|---|---|---|---|
| Keys | 4 | 4 | 5 |
| Glance | 3 | 4 | 5 |
| Reading room | 3 | 5 | 5 |
| Fit | 5 | 4 | 4 |
| A campaign's conversations | 2 | 4 | 5 |
| **Total** | **17** | **21** | **24** |

*Fit* loses a point for being further from the platform's mail app,
which is the point of the change. Grouping scores highest, and stays an
option because it depends on Kaluta having looked at the mail; the
date list must be a good window on its own.

## Order to build it in

Each step ships alone.

1. **The reader's width and Kaluta's column.** The answer sheet in
   place of the column; the reader never below 480 points. No change
   of arrangement yet; fixes the worst of today's window.
2. **Open in place**, behind a setting: the list takes the reader's
   room, Return opens, Esc returns, J and K move, the bar says where.
   The split view goes from three items to two.
3. **The one-line row** and the list header.
4. **Today in the sidebar**; Esc no longer changes place.
5. **Grouping** as the option.
6. **The setting becomes the default**, after it has been lived with.

Steps 2 and 6 change ADR 0018 (the start screen as a place apart) and
the register's UI entry; see `adr-impact.md`.

## Open

- Whether Return or Space opens, and whether → and ← do as well.
- Whether a conversation opened from search keeps the search's list as
  its "next".
- Message windows: a double click still opens one, for comparing two
  messages, the one thing one column cannot do.
