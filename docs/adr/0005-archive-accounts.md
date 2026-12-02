---
version: 2
name: 0005-archive-accounts
description: Imported mailboxes are accounts without a provider
metadata:
  actual:
    adr_id: b3ffef27-bf9f-45dd-a859-6da0ba8ed440
    status: accepted
  scope:
    root: .
    paths:
      - crates/mail-sync/src/import.rs
      - crates/kaluta-core/src/archive.rs
---

# Imported mailboxes are accounts without a provider

Status: accepted
Date: 2026-09-26
Deciders: John Kennedy

## Context

- Builds on: ADR 0004
- Spec: §7.8
- Users have old mail as mbox files (Google Takeout gives one per account). They want to read, search, sort and ask the agent about it, without uploading it anywhere.

## Decision

1. MUST: Create an mbox import as an archive account (`kind: "archive"`) with no provider: no Keychain items, no sync service, no outbox.
2. MUST: Write imported mail through the same `MailWriter` that sync uses.
3. MUST: Derive imported message ids from content hashes (first 16 bytes of SHA-256) so importing the same file twice is idempotent.
4. MUST_NOT: Thread imported mail by subject alone; threads come from `X-GM-THRID` when present, else `References` / `In-Reply-To`.
5. MUST: Refuse send, reply, forward, sync and draft on an archive account in the core, and do not offer those commands in the UI.
6. MUST: Make every provider-backed feature tolerate an account with no provider (`sync_service()` is `None`).

## Original Decision

An mbox import creates an **archive account**: an account in every sense
of ADR 0004 (own directory, store, routines, agent sessions, entry behind
the avatar button) with `kind: "archive"` and **no provider**: no Keychain
items, no sync service, no outbox. The importer writes through the same
`MailWriter` that sync uses.

- Message ids are content hashes (first 16 bytes of SHA-256), so importing
  the same file twice is idempotent; `Message-ID` skips duplicates across
  files. Threads come from `X-GM-THRID` when present, else `References` /
  `In-Reply-To` (no subject-only threading).
- Takeout's `X-Gmail-Labels` become labels. Label changes are local and
  allowed: sorting an archive is a main use.
- It cannot send, reply, forward, sync or draft; the UI does not offer
  those commands and the core refuses them.

## Original Consequences

- Search, the agent, routines and tasks work on archives with no special
  cases, because they only see a store.
- Every provider-backed feature must tolerate an account with no provider
  (`sync_service()` is `None`), as the demo mailbox already does.
- An archive can drift from the Gmail account it came from; they are not
  linked.

## Alternatives considered

- **Import into the Gmail account's store**: mixes mail that exists on the
  server with mail that does not, and sync would fight it.
- **Upload to Gmail**: against the "nothing is uploaded" promise, and slow.
