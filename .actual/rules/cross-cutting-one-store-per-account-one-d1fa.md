---
version: 2
name: cross-cutting-one-store-per-account-one-d1fa
description: "Multiple accounts: one store per account, one visible at a time"
metadata:
  actual:
    adr_id: d1fa7b0c-aa6a-4231-a09f-562eb4c447cc
    status: accepted
    source:
      origin: local
      path: docs/adr/0004-one-store-per-account.md
      digest: sha256:6bafba6413130785da8bdb6bdb9937339759e4c10c698f0812035d5f9395259b
  scope:
    root: .
---

# Multiple accounts: one store per account, one visible at a time

Scope: applies to the whole repository.

### Rules

- **R-D1FA7B0C-001** MUST: Keep each account in its own directory `accounts/<id>/` with its own `mail.sqlite`, attachments cache, routines, agent sessions and Keychain items, listed in `accounts/index.json`.
- **R-D1FA7B0C-002** MUST NOT: Merge mail across accounts: no unified inbox, no cross-account search, no cross-account agent tools.
- **R-D1FA7B0C-003** MUST: Bind an agent session to the account it started on; it never sees another account's mail.
- **R-D1FA7B0C-004** MUST: Carry the account id on every `CoreEvent`.
- **R-D1FA7B0C-005** MUST: Keep per-account state (undo stack, tasks, categories) in the account's store or in defaults keyed by account id.
