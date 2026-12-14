---
version: 2
name: cross-cutting-figures-over-time-are-one-146c
description: Figures over time are one row a day, and never a score
metadata:
  actual:
    adr_id: 146cdc99-7f34-4951-99c1-ee61ac04f3ae
    status: accepted
    source:
      origin: local
      path: docs/adr/0029-figures-over-time.md
      digest: sha256:a74b8d31e8bd24228ad4f5fd60ee62ff45463952707bf2f9c78bfd65ca0a9dce
  scope:
    root: .
---

# Figures over time are one row a day, and never a score

Scope: applies to the whole repository.

### Rules

- **R-146CDC99-001** MUST: Write one row per account per day (`daily_figures`), once, for the day before, at the first launch of a day: the estimate as it stood, minutes spent, new, cleared, carried, replies owed and the age of the oldest, waiting.
- **R-146CDC99-002** MUST NOT: Store message text, subjects or addresses in it; it holds counts and durations only, and never leaves the Mac.
- **R-146CDC99-003** MUST: Leave a day the app was not opened as a gap; never fill it by estimate.
- **R-146CDC99-004** MUST: Compare a figure with the same stretch of the week before, in words.
- **R-146CDC99-005** MUST: Make every figure open the list it counts.
- **R-146CDC99-006** MUST: State a rate with its base, and show no rate under a base of twenty.
- **R-146CDC99-007** MUST NOT: Show streaks, ranks, targets, or a count in a warning colour; earlier work is carried over.
- **R-146CDC99-008** SHOULD: Show the week's figures only after seven rows exist.
- **R-146CDC99-009** MUST: Remove the rows with the account.
