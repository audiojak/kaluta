# Draft: Figures over time are one row a day, and never a score

Status: proposed (a draft from the design review of 2026-12; not in
the register)
Amends, if accepted: ADR 0018 line 5
Builds on: ADR 0004, 0013
Detail: `../dashboard.md`

## Context

- The Dashboard's headline is computed when drawn and never stored, so
  it cannot be compared with what the day took or with last week.
- Clearing is recorded only inside workflows; replies owed and waiting
  have no yesterday.
- The spec already rules out streaks, red counts and *overdue*.

## Decision

1. MUST: Write one row per account per day (`daily_figures`), once,
   for the day before, at the first launch of a day: the estimate as
   it stood, minutes spent, new, cleared, carried, replies owed and
   the age of the oldest, waiting.
2. MUST_NOT: Store message text, subjects or addresses in it; it holds
   counts and durations only, and never leaves the Mac.
3. MUST: Leave a day the app was not opened as a gap; never fill it
   by estimate.
4. MUST: Compare a figure with the same stretch of the week before,
   in words.
5. MUST: Make every figure open the list it counts.
6. MUST: State a rate with its base, and show no rate under a base of
   twenty.
7. MUST_NOT: Show streaks, ranks, targets, or a count in a warning
   colour; earlier work is carried over.
8. SHOULD: Show the week's figures only after seven rows exist.
9. MUST: Remove the rows with the account.

## Consequences

- The first history Kaluta keeps on purpose; small (a row a day) and
  empty of content.
- The estimate becomes checkable, and will be shown to be wrong at
  first.
- A day's mail cleared in another client is counted from the Inbox's
  change, not from actions, so *cleared* is approximate and is said to
  be.
