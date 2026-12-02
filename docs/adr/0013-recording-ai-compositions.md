---
version: 2
name: 0013-recording-ai-compositions
description: Every AI composition is recorded, then compared with what was sent
metadata:
  actual:
    adr_id: 4ce75c61-25bb-4298-8d71-b5f6e9c8699c
    status: accepted
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/compositions.rs
      - crates/kaluta-core/src/analysis_*.rs
      - crates/mail-store/src/compositions.rs
      - crates/mail-store/src/analysis.rs
---

# Every AI composition is recorded, then compared with what was sent

Status: accepted
Date: 2026-10-05
Deciders: John Kennedy

## Context

- Amends: ADR 0001 register, **Storage** (new per-account tables) and **Agents** (a daily background review)
- Builds on: ADR 0004 (per-account store), ADR 0006 (exact undo), ADR 0007 (read-only embedded sessions), ADR 0011 (writing guide)
- Spec: §14.10; plan `docs/plans/analysis.md`
- The writing guide (ADR 0011) is learned once from sent mail and then changes only when the user edits it. The best evidence of where it is wrong is what the user changes in an AI draft before sending it, but nothing kept the AI's text: writing help writes into the draft body, autosave overwrites it, agent tools save straight into the draft, and the draft row is deleted once the send is accepted.

## Decision

1. MUST: Record every AI composition with its full text in the account's store (`ai_compositions`): writing help, the agent column's draft tools and routines.
2. MUST_NOT: Record compositions before the account has finished one writing-guide learning run, or ever for archived-mailbox accounts.
3. MUST: Compare recorded compositions with sent mail in a daily per-account review that runs in a hidden read-only agent session with mail fenced and quotes verified.
4. MUST_NOT: Change the guide from a review until the user accepts the proposal; every acceptance is undoable.
5. MUST: Purge the full AI text and sent text after the retention period (30 days after review by default; 7, 30 or 90 in Settings), and expire an unmatched record 14 days after it was made.
6. MUST_NOT: Send composition records off the Mac, except as the pairs the daily review sends to the user's own agent CLI.

## Original Decision

- **Record every AI composition** with its full text, in the account's
  store (`ai_compositions`): writing help, the agent column's draft tools
  and routines. A later AI text for the same draft (a rewrite, another
  audience, `update_draft`) replaces the record's text; the last AI text
  before the user's edits is what is compared. The record keeps the
  instruction, recipients, thread, guide version and audience, and copies
  the draft's rfc822 Message-ID when it is sent, so the record outlives
  the draft. A discarded draft marks its record discarded.
- **Hidden until the account has finished one writing-guide learning
  run.** Before that nothing is recorded. Archived-mailbox accounts never
  record.
- **Match, then compare, once a day.** A daily review per account (only
  while the app is open, first chance after the day's first sync settles)
  matches records with the message the user sent, compares the pair in a
  hidden read-only agent session (ADR 0007, mail fenced, quotes verified)
  and proposes guide changes. Nothing changes until the user accepts, and
  every acceptance is undoable (ADR 0006).
- **Retention:** the full AI text and the sent text are kept 30 days after
  the record is reviewed (Settings: 7, 30 or 90 days). After that the
  record keeps only its distance, status and the proposals it supported.
  An unmatched record expires 14 days after it was made.
- **Local only.** Records never leave the Mac except as the pairs the
  daily review sends to the user's own agent CLI, the same disclosure as
  learning; Analysis says so before the first review.

## Original Consequences

- Each account store holds up to a month of AI drafts beside the mail they
  became; the retention purge keeps it bounded.
- The review costs agent turns every day; a cap (50 pairs a day by
  default) bounds it, and the rest waits for the next day.
- A sent message matched by thread or recipient rather than by Message-ID
  may not be the draft's descendant; matches with too little word overlap
  are dropped rather than compared.

## Alternatives considered

- **Diff the draft at send time**: misses drafts edited in Gmail, sent
  from another client or rewritten from scratch, and still needs the AI
  text kept somewhere.
- **Keep AI texts forever**: grows without bound and keeps copies of mail
  the user may have deleted.
- **Compare immediately on send**: one agent turn per message, and single
  edits are noise; the daily batch needs two or three examples before it
  proposes anything.
