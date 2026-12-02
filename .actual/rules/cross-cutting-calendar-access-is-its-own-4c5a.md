---
version: 2
name: cross-cutting-calendar-access-is-its-own-4c5a
description: Calendar access is its own consent, after sign-in
metadata:
  actual:
    adr_id: 4c5a11e6-e99f-4f2e-900a-a27fb93ee444
    status: accepted
    source:
      origin: local
      path: docs/adr/0019-calendar-access.md
      digest: sha256:8a876bbfe77c6ad95640d7a730a3dd0f3a9f37c0715f228a7466d23e886d7510
  scope:
    root: .
    paths:
      - crates/provider-gcal/**
      - crates/kaluta-core/src/calendar.rs
      - crates/mail-store/src/calendar.rs
---

# Calendar access is its own consent, after sign-in

Scope: applies to `crates/provider-gcal/**`, `crates/kaluta-core/src/calendar.rs`, `crates/mail-store/src/calendar.rs`.

### Rules

- **R-4C5A11E6-001** MUST NOT: Ask for calendar scopes at sign-in; ask only when the user chooses *Connect Google Calendar…*, by running consent again with the account's own client and `include_granted_scopes=true`.
- **R-4C5A11E6-002** MUST: Request only `calendar.freebusy` and `calendar.events.owned`; never `calendar` or `calendar.readonly`.
- **R-4C5A11E6-003** MUST: Record the scopes the token actually grants in the account's store each time sign-in completes.
- **R-4C5A11E6-004** MUST: Compute free slots in the core from free/busy blocks; agents get labels and times, never event titles, attendees or descriptions.
- **R-4C5A11E6-005** MUST: Create a hold as a tentative, private event with no attendees and no reminders, at most four hours, within 60 days, one per call, and recorded so the user can release it.
- **R-4C5A11E6-006** MUST NOT: Invent meeting times or use any booking service's API.
