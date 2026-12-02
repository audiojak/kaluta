---
version: 2
name: 0024-meeting-prep
description: Meeting prep reads upcoming meetings from Granola
metadata:
  actual:
    adr_id: d9f807ea-db45-4804-a875-b62738933134
    status: accepted
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/prep.rs
      - crates/kaluta-core/src/granola.rs
      - crates/mail-store/src/briefs.rs
      - crates/provider-granola/**
---

# Meeting prep reads upcoming meetings from Granola

Status: accepted
Date: 2026-11-18
Deciders: John Kennedy

## Context

- Spec: §14.14 amendment 2026-11-18
- Before a meeting the user wants to know who they are meeting and where things stand: the last exchanges, what is open, what they owe. Kaluta has the mail; it needs to know which meetings are coming.
- Google Calendar is connected for free/busy only (ADR 0019): Kaluta never reads event titles or attendees there, and this does not change that. Granola, when connected (§14.14), already lists calendar entries for meetings with no note yet, under `evt_` ids; the follow-ups job drops them.

## Decision

1. MUST: Run meeting prep as a background job (`prep`, cap 10 a day per account), not as a Routine trigger.
2. MUST: Take upcoming meetings from the connected meeting-notes service's `evt_` entries starting within the next 24 hours, stored in `meeting_briefs`.
3. MUST_NOT: Read event titles or attendees from Google Calendar for meeting prep.
4. MUST: Write each brief in a hidden read-only session from the user's latest messages with each person (up to five each), fenced as data, asking for at most eight short lines.
5. MUST: Keep a moved meeting's brief, and write the brief again when the meeting's people changed.
6. MUST: Delete briefs older than a week after their meeting.

## Original Decision

1. A background job, `prep` (cap 10 a day per account), asks Granola for
   today and tomorrow, keeps the `evt_` entries starting within the next
   24 hours, and stores them in `meeting_briefs` (migration 0043).
2. For each meeting without a brief, it reads the user's latest messages
   with each person there (from, to or cc; up to five each), fences them
   as data, and asks the analysis agent, in a hidden read-only session,
   for at most eight short lines. A moved meeting keeps its brief; one
   whose people changed is written again.
3. The Dashboard shows the next meeting with a brief ("Next: Pricing call
   with Reese at 10:00 · brief ready"), which opens to the brief, and a
   notification with the brief comes 15 minutes before.
4. It is a background job, not a Routine trigger, so cloud runners are
   unaffected.

## Original Consequences

- Without Granola there is no meeting prep. Invitations in mail are not
  read for it yet.
- Briefs say only what the mail shows; a person with no mail gets "No
  mail with them" in the prompt.
- Briefs older than a week after their meeting are deleted.
