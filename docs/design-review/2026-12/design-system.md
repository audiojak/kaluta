# The design system, for one window

Part 7 of `docs/plans/visual-audit-2026-12.md`. November chose a
direction (*Paper*, keeping the keycaps and the workflow colours;
`../2026-11/design-system.md`) and it was not built.

**Decided 2026-12-14: Paper is an optional theme, never the default.**
The app keeps today's look, and one window, campaigns and the figures
are built in it. Paper becomes a second set of values for the same
tokens that the user can choose. This page says what the pictures show
of today's system, what one column and campaigns add, and what Paper's
values would be as that theme. The prototype opens in today's look and
has a switch to Paper.

## What the pictures show

From the atlas (`img/atlas/`, light and dark at 1200 by 760). The
tokens are in good order: the lint keeps literals out, and no screen
looked hand-spaced. What the pictures show is not disorder but two
habits that tokens do not prevent.

1. **Still two faces.** The mail window is the platform's (system
   type, glass toolbar, the accent colour); the workflows are Kaluta's
   (large type, tinted pills, keycaps). `mail-inbox-light.png` and
   `wf-triage-light.png` could be two apps.
2. **Boxes inside boxes.** The reader draws each message as a filled
   card on a ground, inside a pane; a tip is a tinted card in the
   list; the workflow's message is a card on a tinted ground. One
   column has no room for this and no need: a rule and space do it.
3. **Icons without words where words would fit:** the category tabs
   and nine toolbar items. November's F11 and F12, still true.
4. **The interrupting dialog.** *Your Writing Guide Is Ready to
   Review* appears over the Dashboard and over a workflow in the demo
   (`wf-triage-light.png`). November's F16. A place in the sidebar
   with a count (*Teach Kaluta 5*) is where this belongs.
5. **Dark is the light design inverted,** not designed: tinted
   surfaces go muddy and the workflow colours sit at light-mode
   strength.

The walk pages give the per-job findings; the README ranks them.

## Paper, the optional theme

What follows describes the theme. The measure, the chart set, the
one-line row and the page header are needed in both looks; the
ground, ink, rules and serif are Paper's alone.

Unchanged from November: a warm ground, ink not black, hairlines not
boxes, a serif for what is read, one green for what Kaluta does,
keycaps and the six workflow colours kept. What one column and
campaigns add:

### Type

| Role | Face | Used for | Today's token |
|---|---|---|---|
| Display | the system's serif | the headline on Today, a page's title, a subject in an open conversation | `display`, `welcome` |
| Subject | the same serif, at list size | the subject in a one-line row. The row's one piece of character; sender and preview stay in the system face | new: `subject` |
| Reading | the serif, 16 points, 1.55 leading | a message's text, a draft | `reading` |
| Interface | the system face | everything else | `body`, `meta`, `caption` |
| Figure | the serif, tabular figures | the numbers on Today and a campaign | `figure` |
| Key | monospaced | keycaps | `codeCaption` |

A new **measure** token: 720 points, the widest a reading column or a
form gets. It is the answer to "what do wide windows do": the column
centres; nothing stretches.

### Colour

| Token | Light | Dark | For |
|---|---|---|---|
| ground | #fbf8f1 | #1d1b16 | the column |
| ground, set back | #f3efe5 | #26241d | the sidebar, a quoted message |
| rule | #e2dccd | #36332a | every division |
| selection | #ece6d6 | #322f26 | the selected row |
| ink / second / third | #23211c / #6f6a5e / #a8a294 | #efeadc / #a59f8f / #6f6a5e | text |
| Kaluta | #1f5c4a | #7fc4ad | what Kaluta offers; the one primary button |
| notice | #b4691f | #e0a060 | something waiting on the user |
| failure | #a23b2a | #e08a78 | a bounce, a failed send; never a count |

Dark values are chosen, not inverted: the ground is a warm near-black
and the green lightens to keep its contrast. All text pairs above meet
4.5:1 by calculation; *third* is for ornaments and disabled text only.

The user's accent colour keeps selection in system controls and
nothing else. Unread is weight, not a blue dot.

**A chart set**, new: one series is *Kaluta* green; a comparison is
the rule colour behind it; a second series is the workflow's own
colour. A funnel reads in order of outcome: green (the aim met), teal
(to answer), grey (no answer), red-brown (bounced). No more than four
parts; the numbers are always written beside it, so colour is never
the only carrier.

**Campaigns get one colour** (#35628f, #86b3e0 dark) as the workflows
have theirs, used for the chip and the round's heading.

### Shape

- Radius 4 for chips, buttons and cards; 12 for the window's own
  sheets. Today's four radii become two.
- **A card only where a thing can be picked up or acted on as a
  whole:** a workflow on Today, a campaign, a draft being edited. A
  message is not a card; it is text between rules.
- One row height per density: 44 points for one line, 60 for two.
- The foot of every page is the same band: its keys on the left,
  *Ask Kaluta* on the right.

### Components this adds

| Component | What it is |
|---|---|
| Page header | what the page is, a count in words, at most one control |
| One-line row | sender, subject, preview, what Kaluta has ready, chip, time |
| Place bar | *Esc Inbox · 3 of 11 · Next: …* above an open conversation |
| Figure | a label, a number, a sentence of comparison, a small chart; opens its list |
| Funnel bar | one bar of where everyone stands, with its legend in numbers |
| State chip | a person's state in a campaign; a word, tinted, never colour alone |
| Banner with one act | *4 replies to answer · Start the round* |
| Step header | where one is in starting a campaign |
| Answer sheet | Kaluta's answer over the foot of the column |

Each replaces something drawn by hand in more than one place today
(the place bar, for instance, is the workflow's *1 of 9* and the
reader's *2 messages* made one thing).

## Voice

Unchanged rules (sentence case, no full stop on a label, *Kaluta* for
the AI, *carried over* never *overdue*). Campaigns add words that need
fixing once:

| Say | Not |
|---|---|
| campaign | sequence, blast, outreach |
| people | leads, prospects, recipients |
| answered, no answer yet | replied, unresponsive |
| follow-up | bump, nudge (a nudge is Waiting's word) |
| the round | queue, inbox |
| agreed (or the campaign's own word for its aim) | converted |
| asked to stop | unsubscribed, opted out |
| bounced | failed, undeliverable |
| left out, with the reason | suppressed, excluded |

## Order

1. The reading measure and messages without cards, in today's look.
2. The row and the page header, with `layouts.md` step 3.
3. Dark, designed, in today's look.
4. Figure, funnel and chips, with the Dashboard and campaigns.
5. Paper as a theme, off by default: its ground, ink, rule and serif
   as a second set of values for the same tokens.

`docs/design-system.md` gains the measure, the chart set and the card
rule above, and a note that a theme changes values and never adds a
token of its own. Its principles stay as they are, since the default
look does. ADR 0010 stands as written: it governs where tokens live,
not their values.

## Not settled

- How a theme is chosen (a setting, and whether it follows light and
  dark), and what the snapshot tests cover for the second set.
- In Paper, the serif in the one-line row. In the prototype it is what makes
  the list Kaluta's; at 13 points on a non-Retina display it should be
  looked at before it is committed to.
- Whether HTML mail sits on a white card in the paper ground (it
  must, for mail that assumes white) and how that looks in dark.
- An app icon and a colour for the Dock that match.
