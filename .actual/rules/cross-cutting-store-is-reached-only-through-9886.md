---
version: 2
name: cross-cutting-store-is-reached-only-through-9886
description: The store is reached only through Db read and write closures
metadata:
  actual:
    adr_id: 9886c5f3-090e-4a83-8a3a-c338aff02a36
    status: accepted
    source:
      origin: local
      path: docs/adr/9886c5f3-090e-4a83-8a3a-c338aff02a36-the-store-is-reached-only-through-db-read-and-write-closures.md
      digest: sha256:411b3c5afcefd24de87af725feefc0bdb5dda2b0ed946c08ecba8a62b6b5398c
  scope:
    root: .
    paths:
      - crates/mail-store/**
      - crates/kaluta-core/**
      - crates/mail-sync/**
      - crates/kaluta-mcp/**
      - crates/*/Cargo.toml
---

# The store is reached only through Db read and write closures

Scope: applies to `crates/mail-store/**`, `crates/kaluta-core/**`, `crates/mail-sync/**`, `crates/kaluta-mcp/**`, `crates/*/Cargo.toml`.

### Rules

- **R-9886C5F3-001** MUST NOT: Non-test code outside `crates/mail-store/src/db.rs` opens a SQLite connection to an account store (`Connection::open`, `Connection::open_with_flags`).
- **R-9886C5F3-002** MUST: A `mail-store` function that changes rows is called inside a `Db::write` or `Db::write_blocking` closure; a function that takes `&Transaction` is never given a connection obtained any other way.
- **R-9886C5F3-003** MUST NOT: A workspace crate other than `mail-store` and `rules-server` depends on `rusqlite`.
- **R-9886C5F3-004** SHOULD: Async code uses `Db::read` and `Db::write`; `read_blocking` and `write_blocking` are for tests, synchronous start-up code and code already inside `spawn_blocking`.
