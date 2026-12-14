# The Dashboard with figures over time

Part 5 of `docs/plans/visual-audit-2026-12.md`. What the Dashboard
says today, what the store could say about the days before today, which
figures are worth a place, and three drawings
([mockups/dashboard.html](mockups/dashboard.html)). The first of the
three is also the *Today* page of the prototype
([prototype/index.html](prototype/index.html#today)).

## What it says today

Pictured for the first time (`img/atlas/dashboard-light.png`,
`img/01/`); November reviewed it from its view tree.

- A date, a headline (*About 26 minutes of mail today.*), a line of
  what is new, and a sentence of advice.
- One large card for what is next, then six small cards, each a count
  and an estimate.
- *Done today*, the key hints and the way to Mail, below the fold at
  1200 by 760 (November's F7, confirmed by the picture: the second row
  of cards is cut at the window's edge).

Everything on it is about now. The headline is computed when the
screen is drawn and never stored: each workflow's open count times the
user's own median time per item over the last fourteen days, or a
default until there are five samples
(`crates/kaluta-core/src/workflows.rs:486`,
`crates/mail-store/src/workflows.rs:211`). *Done today* counts sets
finished and decisions made; the store also sums the time those
decisions took and the screen does not show it
(`crates/mail-store/src/workflows.rs:194`).

So the Dashboard can say how much mail there is and cannot say whether
that is more or less than usual, whether yesterday's estimate was
right, or whether anything is getting better.

## What the store already keeps

Per account, since each account has its own store. From the migrations
and the code that writes them; nothing was run.

| Kept now | Where | Good for |
|---|---|---|
| Every workflow decision with its time and how long the item was open | `workflow_decisions` | minutes actually spent, by day; decisions by day |
| Sets started and finished, by day | `workflow_sets` | *Done today* over time |
| What Kaluta suggested and what the user decided | `triage_outcomes` | how often the suggestion was taken |
| Each AI draft, whether it was sent, and how far the sent text was from it | `ai_compositions`, `analysis_runs` | how much drafts are changed; kept after the texts are cleared |
| Tasks with made and finished times | `tasks` | tasks done by day |
| Messages with dates, sender, and who they answer | `messages`, `participants` | received and sent by day; time to answer; who was written to and who wrote back |
| The Inbox's size at the start of a day | `inbox_history` | a rough trend; in messages, with days missing |
| What is being waited on | `waiting` | the count now; rows are overwritten, so no history |

Three gaps:

- **The estimate is never stored**, so "26 minutes" cannot be compared
  with what the day took or with last Sunday.
- **Clearing is recorded only inside workflows.** An archive in the
  mail window, or in the mail service's own client, leaves no row.
- **Counts that are true now have no yesterday:** replies owed, the
  oldest of them, waiting on others.

One small table closes all three: a row per day, written once at the
day's first launch for the day before, holding the estimate as it
stood, the minutes spent, new, cleared and carried, replies owed and
the oldest, and waiting. It is the subject of ADR 0029
(accepted 2026-12-14), because it is the first history
Kaluta keeps on purpose.

## The rules it has to keep

The spec's workflow principles already say what a figure may not do
(§14.13): reward finishing and never punish; no streaks; no red
counts; earlier work is carried over, never overdue. To those the
references add four (`references.md`, *Figures over time*):

1. **A figure earns its place by changing what the user does next.**
   Each one below names the act it prompts.
2. **Counts before rates, and every rate with its base.** Small numbers
   make wild percentages: "83% of 61 decisions", never "83%" alone,
   and no rate at all under about twenty.
3. **Every figure opens the list it counts.** *6 replies owed* goes to
   those six.
4. **The comparison is the same stretch of last week**, said in words
   ("9 fewer than last week by now"), not a percentage and not an
   arrow on its own.

## Candidate figures

| Figure | From | Prompts | Verdict |
|---|---|---|---|
| Minutes of mail, by day, against last week | decisions' time, and the new daily row for the estimate | trusting the headline; noticing a heavy week | **Keep.** The headline's own history |
| New and cleared, by day; carried into the week | messages, and the daily row | clearing the carry-over before it grows | **Keep** |
| Replies owed, and the oldest | the daily row | answering the oldest | **Keep.** The one figure with a person at the end of it |
| Kaluta's suggestion taken; drafts sent as written | `triage_outcomes`, `ai_compositions` | teaching Kaluta when it falls | **Keep**, with its base |
| Each campaign: sent, answered, bounced, the outcome against its aim | campaign state (`campaigns.md`) | starting the round; sending the follow-up | **Keep**, as cards |
| Time to answer, median by week | messages | little: it is a score, and it punishes | **Leave out** of the Dashboard; fit for a yearly look-back |
| Messages sent by day | messages | nothing | **Leave out** |
| Tasks done by day | tasks | nothing the Tasks card does not | **Leave out** |
| A calendar of days with mail cleared | sets | keeping a streak | **Refuse.** The spec says no streaks |
| Unread count over time | — | anxiety | **Refuse** |

Four figures and the campaign cards. A fifth would be decoration.

## The three drawings

All drawn in Paper, at 1200 by 760, light and dark, before Paper was
made an optional theme (2026-12-14); the arrangement is what carries
over to today's look.

**A. Today first, the week beneath.** Today's Dashboard, tightened:
the six small cards become four in one row (Agents and Teach Kaluta
move to the sidebar, where they are places, not jobs with a daily
count), then the running campaigns, then *This week*.
**B. Today beside the week.** Two columns: the headline, the next card
and the workflows on the left; the four figures and the campaigns as a
narrow column on the right.
**C. Campaigns first.** While a campaign has replies waiting, its round
is the headline and the large card; the workflows shrink to a row and
the week to one line.

| | A | B | C |
|---|---|---|---|
| Five seconds: what needs me, and what first | yes, as now | two answers compete | yes, but only for the campaign |
| Above the fold at 1200 by 760 | headline, next, workflows, campaigns; the charts are cut | everything | everything |
| At 820 wide | cards wrap to two a row | becomes A | cards wrap |
| With no campaign running | the section is absent, nothing moves | the column shortens | becomes A |
| Says whether the week is heavy | yes, on scrolling | yes, at once | barely |
| Changes shape from day to day | no | no | yes |

**Recommendation: A.** It keeps the one thing the Dashboard already
does well, the five-second answer, and adds the rest beneath it in the
order of how soon it matters: today's jobs, the campaigns that are
running, then the week. B is the better use of a wide window and worth
returning to if the window's default grows; it loses at the size most
people will have. C is right about one thing, which A takes from it:
when a campaign has replies waiting, **the line under the headline
says so and counts them in the minutes**, and the round is offered as
*Next* when it is the oldest thing owed.

A settles November's F7 by having less on the page (four cards, not
six, in one row), not by shrinking it: at 760 high the fold falls
inside *This week*, after everything that needs an act.

## What changes, in order

1. **Record the daily row** (ADR 0029). Nothing shows yet.
2. **Four workflow cards in a row**, Agents and Teach Kaluta to the
   sidebar; *Done today* gains the minutes it took, which the store
   already sums.
3. ***This week*:** the four figures, each opening its list. Drawn only
   once there are seven daily rows; until then the section says
   *Kaluta will show your week here after a few days* and nothing
   else.
4. **Campaign cards**, with the campaigns feature.

## Open

- Whether the minutes figure should show what the day took against
  what Kaluta said it would. It is the honest chart, and it will show
  the estimate to be wrong for the first weeks.
- Whether the week starts on Monday or follows the system.
- The same figures for an agent mailbox, where "minutes of mail" means
  nothing.
