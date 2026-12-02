---
version: 2
name: cross-cutting-send-later-schedules-draft-not-a857
description: Send later schedules the draft, not the outbox
metadata:
  actual:
    adr_id: a85719e1-33d8-468a-9cbf-cda3914ab7d5
    status: accepted
    source:
      origin: local
      path: docs/adr/0022-send-later.md
      digest: sha256:d00495bf3b112e3bb53aab6886c265b9f07ec5479d28182f8f5a9b2e51230848
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/scheduled.rs
      - crates/mail-store/src/scheduled.rs
      - macos/Kaluta/Features/Composer/**
---

# Send later schedules the draft, not the outbox

Scope: applies to `crates/kaluta-core/src/scheduled.rs`, `crates/mail-store/src/scheduled.rs`, `macos/Kaluta/Features/Composer/**`.

### Rules

- **R-A85719E1-001** MUST: Represent a scheduled send as a row in `scheduled_sends` (draft id, `send_at`, `set_at`, times in `Millis`), removed with the draft.
- **R-A85719E1-002** MUST NOT: Queue a scheduled send in the outbox before its time comes.
- **R-A85719E1-003** MUST: Unschedule a draft before sending it, whether by hand or because its time came.
- **R-A85719E1-004** MUST: Send due drafts by the ordinary send with no Undo Send hold.
- **R-A85719E1-005** MUST NOT: Send a draft found more than one hour after its time without asking the user.
- **R-A85719E1-006** MUST: Turn a scheduled draft that cannot be sent back into an ordinary draft and report it, without retrying at every check.
- **R-A85719E1-007** MUST: Make scheduling, changing the time and unscheduling undoable from the app's undo stack with the time the draft had before.
