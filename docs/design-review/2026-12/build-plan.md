# The order to build it in

Part 8 of `docs/plans/visual-audit-2026-12.md`. One sequence out of
the four pages' separate orders (`layouts.md`, `dashboard.md`,
`campaigns.md`, `design-system.md`). Each step ships alone, leaves the
app whole, and is small enough for one overnight branch unless marked.
Filed as issues on 2026-12-14 (label `design-review-2026-12`): one
epic per stage, the issue for each step in its row, and the same
dependencies as the *Needs* column.

## Before anything

**0. Decided on 2026-12-14.** ADRs 0027 (campaigns, with the review
rule), 0028 (one window) and 0029 (figures over time) are accepted, so
no stage waits on a decision. Paper is an optional theme and not the
default, which moves it from the front of stage B to its end.

## A. Things that are wrong today (`oagc-n3m3`)

| # | Step | From |
|---|---|---|
| A1 `oagc-knhd` | A bounce no longer ends a wait as *Answered*; bounces and automatic replies recognised in the core | `campaign-gaps.md` 10 |
| A2 `oagc-u83j` | An answer under a new subject or from another of the person's addresses ends the wait | `campaign-gaps.md` 9 |
| A3 `oagc-n3m3.1` | The writing-guide dialog stops interrupting; it becomes a count on Teach Kaluta | November F16, pictured |
| A4 `oagc-n3m3.2` | Category tabs and toolbar items get words | November F11, F12 |
| A5 (the other filed findings, under the stage's epic) | The severity 3 and 4 findings of the walk | README |

## B. One window (`oagc-0y3a`)

| # | Step | Needs |
|---|---|---|
| B1 `oagc-0y3a.1` | The reading measure, in today's look | — |
| B2 `oagc-0y3a.2` | Messages lose their cards | B1 |
| B3 `oagc-0y3a.3` | Kaluta's column becomes the answer sheet | — |
| B4 `oagc-0y3a.4` | Open in place, behind a setting: Return, Esc, J/K, the place bar | ADR 0028 |
| B5 `oagc-0y3a.5` | The one-line row and the page header | B4 |
| B6 `oagc-0y3a.6` | Today as the first page of the sidebar; Esc closes only | B4 |
| B7 `oagc-0y3a.7` | Grouping as an option | B5 |
| B8 `oagc-0y3a.8` | Dark, designed, in today's look | B5 |
| B9 `oagc-0y3a.9` | The setting becomes the default; the three-column code goes | B4 to B7 lived with |
| B10 `oagc-0y3a.10` | Paper as a theme, off by default: a second set of token values (ground, ink, rules, the serif for display and reading), chosen in Settings | B5, B8 |

B4 is the large one (two or three nights): the split view, selection
and focus, every command's "what is selected", and the snapshot
harness all assume a list beside a reader.

## C. Figures and campaigns (`oagc-kscm`)

| # | Step | Needs |
|---|---|---|
| C1 `oagc-kscm.1` | The daily row is recorded; nothing shows | ADR 0029 |
| C2 `oagc-kscm.2` | Today: four workflow cards; *Done today* with its minutes | B6 |
| C3 `oagc-kscm.3` | *This week* on Today, after seven rows | C1, C2 |
| C4 `oagc-kscm.4` | A campaign as a thing: the two tables, the label, the page; entered by *Make a campaign from these* on a search of Sent | ADR 0027, A1, A2 |
| C5 `oagc-kscm.5` | The round, as a workflow | C4 |
| C6 `oagc-kscm.6` | The follow-up, with its review | C5 |
| C7 `oagc-kscm.7` | The campaign queue: one cap, the send window, *delayed*, resume | C4 |
| C8 `oagc-kscm.8` | Starting a campaign: people, message, read five, the rest | C6, C7 |
| C9 `oagc-kscm.9` | Campaign cards and the line under the headline on Today | C4, C2 |

C4 and C5 together are the first point at which Kaluta would have
served the hand-run campaigns, and they send nothing new: C4 reads
what was sent and C5 is replies, each opened and sent by the user as
now.

## What can run side by side

A, B1 to B3, B10 and C1 touch different code and can go on separate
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
