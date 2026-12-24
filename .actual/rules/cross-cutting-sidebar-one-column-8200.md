---
version: 2
name: cross-cutting-sidebar-one-column-8200
description: "One window: a sidebar and one column"
metadata:
  actual:
    adr_id: 8200dd70-d361-4524-9c71-08c54f67b80c
    status: accepted
    source:
      origin: local
      path: docs/adr/0028-one-window.md
      digest: sha256:c2fddc3cb182293f5e804c4ac8ff140af5f2deed03cfc15c9ce60293134c7e3d
  scope:
    root: .
---

# One window: a sidebar and one column

Scope: applies to the whole repository.

### Rules

- **R-8200DD70-001** MUST: Arrange the main window as a sidebar and one column; every place (Today, a mailbox, search results, tasks, a campaign, a knowledge page) is a page in that column.
- **R-8200DD70-002** MUST: Open a conversation in the list's place and return to the list with Esc, with the selection and scroll as they were.
- **R-8200DD70-003** MUST: Move to the next and previous conversation from an open one without returning to the list, and say which is next.
- **R-8200DD70-004** MUST: Make Esc close only what was opened; it never moves between places.
- **R-8200DD70-005** MUST: Open the window on Today, the first page in the sidebar (replaces ADR 0018 line 1's separate start screen).
- **R-8200DD70-006** MUST: Offer grouping by what is needed as a per-mailbox option, off by default, built only from suggestions that exist; without them the list is by date and the control says why.
- **R-8200DD70-007** MUST NOT: Add a second content column beside the first; Kaluta's answers open over the column or as a page.
- **R-8200DD70-008** MUST: Keep a workflow as a full-window place with the sidebar hidden (ADR 0018 line 2).
- **R-8200DD70-009** MUST: Hide the sidebar at narrow widths and reach every place in it from the palette.
- **R-8200DD70-010** SHOULD: Hold a reading column to a measure of about 720 points whatever the window's width.
