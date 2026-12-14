---
version: 2
name: 0028-one-window
description: "One window: a sidebar and one column"
metadata:
  actual:
    adr_id: 8200dd70-d361-4524-9c71-08c54f67b80c
    status: accepted
  scope:
    root: .
---

# One window: a sidebar and one column

Status: accepted
Date: 2026-12-14
Deciders: John Kennedy

## Context

- Amends: ADR 0018 line 1 (the window opens on Today, a page, not a separate start screen); ADR 0025 line 5 (keys that stay with the list); spec §14.3
- Detail: `docs/design-review/2026-12/layouts.md`; decided 2026-12-14 after the design review of 2026-12
- The mail window is a sidebar, a list, a reader and, when open, Kaluta's column. At 1200 points wide the list shows six conversations and the reader gives nine words to a line.
- The start screen is a separate place reached by Esc from the list, so Esc means *close this* in some places and *go there* in others.
- The maintainer decided on 2026-12-13: a sidebar and one column; a conversation opens in the list's place; grouping the list by what is needed is an option.
- The design direction *Paper* is not part of this decision: on 2026-12-14 the maintainer made it an optional theme, never the default.

## Decision

1. MUST: Arrange the main window as a sidebar and one column; every place (Today, a mailbox, search results, tasks, a campaign, a knowledge page) is a page in that column.
2. MUST: Open a conversation in the list's place and return to the list with Esc, with the selection and scroll as they were.
3. MUST: Move to the next and previous conversation from an open one without returning to the list, and say which is next.
4. MUST: Make Esc close only what was opened; it never moves between places.
5. MUST: Open the window on Today, the first page in the sidebar (replaces ADR 0018 line 1's separate start screen).
6. MUST: Offer grouping by what is needed as a per-mailbox option, off by default, built only from suggestions that exist; without them the list is by date and the control says why.
7. MUST_NOT: Add a second content column beside the first; Kaluta's answers open over the column or as a page.
8. MUST: Keep a workflow as a full-window place with the sidebar hidden (ADR 0018 line 2).
9. MUST: Hide the sidebar at narrow widths and reach every place in it from the palette.
10. SHOULD: Hold a reading column to a measure of about 720 points whatever the window's width.

## Original Consequences

- More than twice as many conversations in view, and a reader that no longer gives way to anything.
- Choosing the next conversation by eye while reading costs a key.
- Reading a message beside a long exchange with Kaluta is no longer possible in one window; a message window remains.
- Until those steps land the window is as ADR 0018 first had it; work in between does not move further from this record.
- Built in steps behind a setting; `docs/design-review/2026-12/layouts.md` gives the order.
