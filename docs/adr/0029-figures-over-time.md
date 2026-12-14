---
version: 2
name: 0029-figures-over-time
description: Figures over time are one row a day, and never a score
metadata:
  actual:
    adr_id: 146cdc99-7f34-4951-99c1-ee61ac04f3ae
    status: accepted
  scope:
    root: .
---

# Figures over time are one row a day, and never a score

Status: accepted
Date: 2026-12-14
Deciders: John Kennedy

## Context

- Amends: ADR 0018 line 5 (the daily figures row as local state); spec §14.13
- Builds on: ADR 0004 (one store per account), ADR 0013 (recording AI compositions)
- Detail: `docs/design-review/2026-12/dashboard.md`; decided 2026-12-14 after the design review of 2026-12
- The Dashboard's headline is computed when drawn and never stored, so it cannot be compared with what the day took or with last week.
- Clearing is recorded only inside workflows; replies owed and waiting have no yesterday.
- The spec already rules out streaks, red counts and *overdue*.

## Decision

1. MUST: Write one row per account per day (`daily_figures`), once, for the day before, at the first launch of a day: the estimate as it stood, minutes spent, new, cleared, carried, replies owed and the age of the oldest, waiting.
2. MUST_NOT: Store message text, subjects or addresses in it; it holds counts and durations only, and never leaves the Mac.
3. MUST: Leave a day the app was not opened as a gap; never fill it by estimate.
4. MUST: Compare a figure with the same stretch of the week before, in words.
5. MUST: Make every figure open the list it counts.
6. MUST: State a rate with its base, and show no rate under a base of twenty.
7. MUST_NOT: Show streaks, ranks, targets, or a count in a warning colour; earlier work is carried over.
8. SHOULD: Show the week's figures only after seven rows exist.
9. MUST: Remove the rows with the account.

## Original Consequences

- The first history Kaluta keeps on purpose; small (a row a day) and empty of content.
- The estimate becomes checkable, and will be shown to be wrong at first.
- A day's mail cleared in another client is counted from the Inbox's change, not from actions, so *cleared* is approximate and is said to be.
