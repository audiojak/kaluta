---
version: 2
name: 0019-calendar-access
description: Calendar access is its own consent, after sign-in
metadata:
  actual:
    adr_id: 4c5a11e6-e99f-4f2e-900a-a27fb93ee444
    status: accepted
  scope:
    root: .
    paths:
      - crates/provider-gcal/**
      - crates/kaluta-core/src/calendar.rs
      - crates/mail-store/src/calendar.rs
---

# Calendar access is its own consent, after sign-in

Status: accepted
Date: 2026-10-29
Deciders: John Kennedy

## Context

- Amends: spec §1.2 (no calendar), §7.7 (scopes), §10.2 (tools)
- Spec: §7.7, §10.2, §14.9, §14.11; plan `docs/plans/overnight-2026-10-28.md`
- Replies to "when can we talk?" are a large share of what the user answers. Kaluta could write them only with times the user typed, or a calendar link from their facts. Offering real free times needs the user's calendar; holding them while the other person decides needs to write to it. Kaluta signs in to Gmail with `gmail.modify` (or full mail access for IMAP) and `openid profile`, all asked for at sign-in.

## Decision

1. MUST_NOT: Ask for calendar scopes at sign-in; ask only when the user chooses *Connect Google Calendar…*, by running consent again with the account's own client and `include_granted_scopes=true`.
2. MUST: Request only `calendar.freebusy` and `calendar.events.owned`; never `calendar` or `calendar.readonly`.
3. MUST: Record the scopes the token actually grants in the account's store each time sign-in completes.
4. MUST: Compute free slots in the core from free/busy blocks; agents get labels and times, never event titles, attendees or descriptions.
5. MUST: Create a hold as a tentative, private event with no attendees and no reminders, at most four hours, within 60 days, one per call, and recorded so the user can release it.
6. MUST_NOT: Invent meeting times or use any booking service's API.

## Original Decision

- **Not at sign-in.** Calendar access is asked for only when the user
  chooses *Connect Google Calendar…* in Settings › Accounts, for the open
  Google account, by running consent again with the account's own
  client and `include_granted_scopes=true`. Existing accounts are never
  sent back to Google for something they did not ask for.
- **The least scopes.** `calendar.freebusy` to read when the user is busy
  (never what the events are), and `calendar.events.owned` to make and
  delete holds on calendars the user owns. Not `calendar` or
  `calendar.readonly`.
- **What the token grants is what is recorded**, in the account's store,
  each time sign-in completes: signing in again without the calendar
  scopes leaves the calendar unconnected rather than failing later.
- **Slots, not events.** Free slots are computed in the core from
  free/busy blocks; agents get labels and times, never titles,
  attendees or descriptions.
- **Holds invite no one.** A hold is a tentative, private event with no
  attendees and no reminders, at most four hours, within 60 days, one per
  call, recorded so the user can release it. Inviting the other person
  is sending and stays out.
- **The calendar link stays.** Without a connected calendar, a *Calendar
  link* fact (cal.com, Calendly, a Google appointment page) is offered,
  and without that Kaluta asks; it never invents times. No booking
  service's API is used.

## Original Consequences

- Google lists the calendar scopes on the consent screen as sensitive;
  publishing the app's OAuth client with them needs Google's verification
  for those scopes, as it does for the mail scopes.
- A user who revokes Kaluta's access in their Google account revokes the
  whole token, mail included; *Stop Using the Calendar* only forgets the
  calendar in Kaluta.
- Other calendars (iCloud, Outlook) are not covered.
