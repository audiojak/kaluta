---
version: 2
name: 0004-one-store-per-account
description: "Multiple accounts: one store per account, one visible at a time"
metadata:
  actual:
    adr_id: d1fa7b0c-aa6a-4231-a09f-562eb4c447cc
    status: accepted
  scope:
    root: .
---

# Multiple accounts: one store per account, one visible at a time

Status: accepted
Date: 2026-09-26
Deciders: John Kennedy

## Context

- Amends: spec §1.2 (multi-account was an MVP non-goal); ADR 0001 register, **Storage** and **Core**
- Spec: §7.7
- Amended by: ADR 0012 (one global store for facts the user makes global)
- The maintainer asked for several Gmail accounts, switched from an avatar button. The store, sync service, routines and agent sessions were all written for one account.

## Decision

1. MUST: Keep each account in its own directory `accounts/<id>/` with its own `mail.sqlite`, attachments cache, routines, agent sessions and Keychain items, listed in `accounts/index.json`.
2. MUST_NOT: Merge mail across accounts: no unified inbox, no cross-account search, no cross-account agent tools.
3. MUST: Bind an agent session to the account it started on; it never sees another account's mail.
4. MUST: Carry the account id on every `CoreEvent`.
5. MUST: Keep per-account state (undo stack, tasks, categories) in the account's store or in defaults keyed by account id.

## Original Decision

- An account is a directory `accounts/<id>/` with its **own**
  `mail.sqlite`, attachments cache, routines, agent sessions and Keychain
  items; `accounts/index.json` lists them.
- **Nothing is merged across accounts**: no unified inbox, no cross-account
  search, no cross-account agent tools. An agent session is bound to the
  account it started on and never sees another account's mail.
- The core holds every opened account and syncs all of them in the
  background (notifications and local routines keep running); only the UI
  shows one at a time. Every `CoreEvent` carries its account id, and the
  window ignores other accounts' events except new-mail notifications and
  unread counts.
- Per-account state lives in the store (undo stack, tasks, categories)
  or in defaults keyed by account id.

## Original Consequences

- Isolation by construction: a query cannot join across accounts because
  the data is in different files. The agent permission model needs no
  cross-account checks.
- Removing an account is deleting a directory (after the Keychain items).
- Features that would want a cross-account view (a unified inbox, one
  task list for all accounts) need an explicit design; they cannot fall
  out of a query.
- More open SQLite files and sync services; acceptable at the handful of
  accounts expected.

## Alternatives considered

- **One database with an `account_id` column**: every query and index
  gains a filter, and a missed filter leaks mail between accounts.
