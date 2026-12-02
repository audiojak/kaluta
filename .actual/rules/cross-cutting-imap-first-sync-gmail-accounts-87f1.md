---
version: 2
name: cross-cutting-imap-first-sync-gmail-accounts-87f1
description: IMAP-first sync for Gmail accounts
metadata:
  actual:
    adr_id: 87f16190-8555-4e4e-b8ae-80ed238159a8
    status: accepted
    source:
      origin: local
      path: docs/adr/0002-imap-first-sync.md
      digest: sha256:66243207ec7e2620764b9f8504d2111175a88fb509d936e758648b9bffa29aa6
  scope:
    root: .
    paths:
      - crates/mail-sync/**
      - crates/provider-gmail/**
---

# IMAP-first sync for Gmail accounts

Scope: applies to `crates/mail-sync/**`, `crates/provider-gmail/**`.

### Rules

- **R-87F16190-001** MUST: Use IMAP as the default transport for Gmail accounts; the API serves a job only when it is measured to be faster, when there is no other way to get the data, or when IMAP fails.
- **R-87F16190-002** MUST: Make every write through the outbox over the API, and read changes made elsewhere with `history.list`.
- **R-87F16190-003** MUST: Let each operation fall back to the API on its own; three consecutive IMAP failures open a breaker for 15 minutes.
- **R-87F16190-004** MUST: Record every transport operation so it is shown in the Sync Debugger.
- **R-87F16190-005** MUST: Parse messages from both transports through one parse path (`mail_mime::parse`).
- **R-87F16190-006** MUST NOT: Connect to Gmail in tests; use the in-process fake IMAP server.
