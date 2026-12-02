---
version: 2
name: cross-cutting-imported-mailboxes-are-accounts-without-b3ff
description: Imported mailboxes are accounts without a provider
metadata:
  actual:
    adr_id: b3ffef27-bf9f-45dd-a859-6da0ba8ed440
    status: accepted
    source:
      origin: local
      path: docs/adr/0005-archive-accounts.md
      digest: sha256:274b7e48522ab7e7af5932f66bb7be6b6ba020bc465545babb1e71f42a666c4a
  scope:
    root: .
    paths:
      - crates/mail-sync/src/import.rs
      - crates/kaluta-core/src/archive.rs
---

# Imported mailboxes are accounts without a provider

Scope: applies to `crates/mail-sync/src/import.rs`, `crates/kaluta-core/src/archive.rs`.

### Rules

- **R-B3FFEF27-001** MUST: Create an mbox import as an archive account (`kind: "archive"`) with no provider: no Keychain items, no sync service, no outbox.
- **R-B3FFEF27-002** MUST: Write imported mail through the same `MailWriter` that sync uses.
- **R-B3FFEF27-003** MUST: Derive imported message ids from content hashes (first 16 bytes of SHA-256) so importing the same file twice is idempotent.
- **R-B3FFEF27-004** MUST NOT: Thread imported mail by subject alone; threads come from `X-GM-THRID` when present, else `References` / `In-Reply-To`.
- **R-B3FFEF27-005** MUST: Refuse send, reply, forward, sync and draft on an archive account in the core, and do not offer those commands in the UI.
- **R-B3FFEF27-006** MUST: Make every provider-backed feature tolerate an account with no provider (`sync_service()` is `None`).
