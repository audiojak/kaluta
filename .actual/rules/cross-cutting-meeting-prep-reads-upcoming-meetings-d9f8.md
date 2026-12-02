---
version: 2
name: cross-cutting-meeting-prep-reads-upcoming-meetings-d9f8
description: Meeting prep reads upcoming meetings from Granola
metadata:
  actual:
    adr_id: d9f807ea-db45-4804-a875-b62738933134
    status: accepted
    source:
      origin: local
      path: docs/adr/0024-meeting-prep.md
      digest: sha256:4c67d3c27489a8116b8be058ed1fc47c9814c8954f3718bec1311d7a7cd7b449
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/prep.rs
      - crates/kaluta-core/src/granola.rs
      - crates/mail-store/src/briefs.rs
      - crates/provider-granola/**
---

# Meeting prep reads upcoming meetings from Granola

Scope: applies to `crates/kaluta-core/src/prep.rs`, `crates/kaluta-core/src/granola.rs`, `crates/mail-store/src/briefs.rs`, `crates/provider-granola/**`.

### Rules

- **R-D9F807EA-001** MUST: Run meeting prep as a background job (`prep`, cap 10 a day per account), not as a Routine trigger.
- **R-D9F807EA-002** MUST: Take upcoming meetings from the connected meeting-notes service's `evt_` entries starting within the next 24 hours, stored in `meeting_briefs`.
- **R-D9F807EA-003** MUST NOT: Read event titles or attendees from Google Calendar for meeting prep.
- **R-D9F807EA-004** MUST: Write each brief in a hidden read-only session from the user's latest messages with each person (up to five each), fenced as data, asking for at most eight short lines.
- **R-D9F807EA-005** MUST: Keep a moved meeting's brief, and write the brief again when the meeting's people changed.
- **R-D9F807EA-006** MUST: Delete briefs older than a week after their meeting.
