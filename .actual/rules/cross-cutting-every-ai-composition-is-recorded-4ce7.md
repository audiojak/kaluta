---
version: 2
name: cross-cutting-every-ai-composition-is-recorded-4ce7
description: Every AI composition is recorded, then compared with what was sent
metadata:
  actual:
    adr_id: 4ce75c61-25bb-4298-8d71-b5f6e9c8699c
    status: accepted
    source:
      origin: local
      path: docs/adr/0013-recording-ai-compositions.md
      digest: sha256:cc0154f957584f663445dd4002afaf6424ca70b130a09c567a939e618cdce7ea
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/compositions.rs
      - crates/kaluta-core/src/analysis_*.rs
      - crates/mail-store/src/compositions.rs
      - crates/mail-store/src/analysis.rs
---

# Every AI composition is recorded, then compared with what was sent

Scope: applies to `crates/kaluta-core/src/compositions.rs`, `crates/kaluta-core/src/analysis_*.rs`, `crates/mail-store/src/compositions.rs`, `crates/mail-store/src/analysis.rs`.

### Rules

- **R-4CE75C61-001** MUST: Record every AI composition with its full text in the account's store (`ai_compositions`): writing help, the agent column's draft tools and routines.
- **R-4CE75C61-002** MUST NOT: Record compositions before the account has finished one writing-guide learning run, or ever for archived-mailbox accounts.
- **R-4CE75C61-003** MUST: Compare recorded compositions with sent mail in a daily per-account review that runs in a hidden read-only agent session with mail fenced and quotes verified.
- **R-4CE75C61-004** MUST NOT: Change the guide from a review until the user accepts the proposal; every acceptance is undoable.
- **R-4CE75C61-005** MUST: Purge the full AI text and sent text after the retention period (30 days after review by default; 7, 30 or 90 in Settings), and expire an unmatched record 14 days after it was made.
- **R-4CE75C61-006** MUST NOT: Send composition records off the Mac, except as the pairs the daily review sends to the user's own agent CLI.
