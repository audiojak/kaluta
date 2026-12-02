---
version: 2
name: cross-cutting-headers-window-bodies-where-they-c0ba
description: "Tiered download: headers for the window, bodies where they matter"
metadata:
  actual:
    adr_id: c0baf830-18d3-4ebb-acde-39456851d894
    status: accepted
    source:
      origin: local
      path: docs/adr/0003-tiered-download.md
      digest: sha256:093b47c9d3b2f93afc615b4662d4acd01e8f820c5254b293c83799a855ad586d
  scope:
    root: .
    paths:
      - crates/mail-sync/**
      - crates/mail-store/**
---

# Tiered download: headers for the window, bodies where they matter

Scope: applies to `crates/mail-sync/**`, `crates/mail-store/**`.

### Rules

- **R-C0BAF830-001** MUST: For an account on IMAP, download headers (plus the first ~2 KB of text for snippets) for the whole sync window, and bodies only for the Inbox, the body window (default the last 30 days) and on demand.
- **R-C0BAF830-002** MUST: Download bodies on demand for a message the user opens, for search matches, and for a message an agent or routine reads (`ensure_bodies` before the tool answers).
- **R-C0BAF830-003** MUST: Handle a `body_state` of `metadata` in every reader of bodies as a normal, long-lived state.
- **R-C0BAF830-004** MUST NOT: Let the body backfill drain the headers-only queue priority (the age tier's priority + 10).
- **R-C0BAF830-005** MUST: Keep bodies for the whole window for accounts on the REST API.
