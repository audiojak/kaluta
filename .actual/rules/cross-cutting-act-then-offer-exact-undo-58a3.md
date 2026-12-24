---
version: 2
name: cross-cutting-act-then-offer-exact-undo-58a3
description: Act, then offer an exact undo
metadata:
  actual:
    adr_id: 58a30dda-1116-482d-a0e2-b2c113f3245e
    status: accepted
    source:
      origin: local
      path: docs/adr/0006-exact-undo.md
      digest: sha256:97cc8fea7b68b982dea4f9f4f57dfaea85ee24e7360a7c1faf1bee09ada2345e
  scope:
    root: .
    paths:
      - crates/mail-store/src/undo.rs
      - crates/mail-store/src/outbox.rs
      - crates/mail-sync/src/outbox.rs
      - crates/kaluta-core/src/mutations.rs
      - macos/Kaluta/Features/Undo/**
---

# Act, then offer an exact undo

Scope: applies to `crates/mail-store/src/undo.rs`, `crates/mail-store/src/outbox.rs`, `crates/mail-sync/src/outbox.rs`, `crates/kaluta-core/src/mutations.rs`, `macos/Kaluta/Features/Undo/**`.

### Rules

- **R-58A30DDA-001** MUST: Record each user mail action in the account's store as per-message diffs (the labels it actually added and removed), and undo by applying exactly the inverse through the outbox in the token's own account.
- **R-58A30DDA-002** MUST NOT: Return an undo token for an action that changed nothing.
- **R-58A30DDA-003** MUST: Run the outbox strictly in order, so an undo never reaches the server before the action it reverses.
- **R-58A30DDA-004** SHOULD NOT: Add confirmation dialogs for actions that can be undone; confirm only what cannot be undone.
- **R-58A30DDA-005** MUST NOT: Put agent and routine actions on the user's undo stack; they have the activity log and a run's Undo.
- **R-58A30DDA-006** MUST: Hold a send in the outbox for the Undo Send delay (default 10 s), and send held messages at once on quitting; a campaign's paced sends are not held (ADR 0027), the screen says so before Send, and Undo stops what has not gone.
