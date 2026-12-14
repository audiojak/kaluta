# The order to build it in

Part 8 of `docs/plans/visual-audit-2026-12.md`. One sequence out of
the four pages' separate orders (`layouts.md`, `dashboard.md`,
`campaigns.md`, `design-system.md`). Each step ships alone, leaves the
app whole, and is small enough for one overnight branch unless marked.
Nothing here is filed as issues yet: the ADR drafts come first.

## Before anything

**0. Decide the three drafts** in `adr-drafts/`, and the one hard
question in them: whether a campaign's first message may go after five
whole drafts and a page of per-person parts (ADR 0018 line 4).
Everything in stage C waits on that; stages A and B do not.

## A. Things that are wrong today (no decision needed)

| # | Step | From |
|---|---|---|
| A1 | A bounce no longer ends a wait as *Answered*; bounces and automatic replies recognised in the core | `campaign-gaps.md` 10 |
| A2 | An answer under a new subject or from another of the person's addresses ends the wait | `campaign-gaps.md` 9 |
| A3 | The writing-guide dialog stops interrupting; it becomes a count on Teach Kaluta | November F16, pictured |
| A4 | Category tabs and toolbar items get words | November F11, F12 |
| A5 | The severity 3 and 4 findings of the walk | README |

## B. One window

| # | Step | Needs |
|---|---|---|
| B1 | Paper's ground, ink, rules and serif for display and reading | — |
| B2 | Messages lose their cards; the reading measure | B1 |
| B3 | Kaluta's column becomes the answer sheet | — |
| B4 | Open in place, behind a setting: Return, Esc, J/K, the place bar | draft *one window* |
| B5 | The one-line row and the page header | B4 |
| B6 | Today as the first page of the sidebar; Esc closes only | B4 |
| B7 | Grouping as an option | B5 |
| B8 | Dark, designed | B1 |
| B9 | The setting becomes the default; the three-column code goes | B4 to B7 lived with |

B4 is the large one (two or three nights): the split view, selection
and focus, every command's "what is selected", and the snapshot
harness all assume a list beside a reader.

## C. Figures and campaigns

| # | Step | Needs |
|---|---|---|
| C1 | The daily row is recorded; nothing shows | draft *figures* |
| C2 | Today: four workflow cards; *Done today* with its minutes | B6 |
| C3 | *This week* on Today, after seven rows | C1, C2 |
| C4 | A campaign as a thing: the two tables, the label, the page; entered by *Make a campaign from these* on a search of Sent | draft *campaigns*, A1, A2 |
| C5 | The round, as a workflow | C4 |
| C6 | The follow-up, with its review | C5, the ADR 0018 question |
| C7 | The campaign queue: one cap, the send window, *delayed*, resume | C4 |
| C8 | Starting a campaign: people, message, read five, the rest | C6, C7 |
| C9 | Campaign cards and the line under the headline on Today | C4, C2 |

C4 and C5 together are the first point at which Kaluta would have
served the hand-run campaigns, and they send nothing new: C4 reads
what was sent and C5 is replies, each opened and sent by the user as
now.

## What can run side by side

A, B1 to B3, and C1 touch different code and can go on separate
nights in any order. B4 to B7 are one line of work. C4 onwards is
another, and meets B only at B6 (where Today lives) and C9.

## What would show it worked

- Conversations in view at 1200 by 760: 6 today, 15.
- Reader width with Kaluta's answer showing: about 370 points today,
  720.
- The fourteen jobs walked again by key, counting keys and dead ends
  against this review's pages.
- A campaign of sixty adopted from Sent: every person in exactly one
  state, checked against the mailbox by hand, once.
- The same atlas, taken again with `scripts/remote-shots.sh`, beside
  this one.
