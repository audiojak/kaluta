---
version: 2
name: 9886c5f3-090e-4a83-8a3a-c338aff02a36-the-store-is-reached-only-through-db-read-and-write-closures
description: The store is reached only through Db read and write closures
metadata:
  actual:
    adr_id: 9886c5f3-090e-4a83-8a3a-c338aff02a36
    status: accepted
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

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- `mail_store::Db` owns one writer thread with the only read-write connection and a pool of read-only connections (WAL). `Db::write` / `write_blocking` run a closure inside an immediate transaction; `Db::read` / `read_blocking` run a closure on a pooled read-only connection.
- Callers in `kaluta-core`, `mail-sync` and `kaluta-mcp` use `.read(` 335 times and `.write(` 249 times; the blocking variants appear 9 times in non-test code.
- Store functions take the handle the closure gives them: 246 take `&Connection`, 163 take `&Transaction`. Only `mail-store` and `rules-server` (its own, separate database) depend on `rusqlite`.

## Decision

1. MUST_NOT: Non-test code outside `crates/mail-store/src/db.rs` opens a SQLite connection to an account store (`Connection::open`, `Connection::open_with_flags`).
2. MUST: A `mail-store` function that changes rows is called inside a `Db::write` or `Db::write_blocking` closure; a function that takes `&Transaction` is never given a connection obtained any other way.
3. MUST_NOT: A workspace crate other than `mail-store` and `rules-server` depends on `rusqlite`.
4. SHOULD: Async code uses `Db::read` and `Db::write`; `read_blocking` and `write_blocking` are for tests, synchronous start-up code and code already inside `spawn_blocking`.

## Rationale

- One writer makes every write a serialized transaction and lets readers never wait (ADR 0001, Storage row).
- Handing the connection in, never letting a function find one, makes it impossible to write outside a transaction or from a second writer.

## Consequences

Positive:
- A write either commits whole or rolls back; no partial state after an error.
- Readers cannot write: their connections are opened read-only.

Negative:
- Closures must be `Send + 'static`, so arguments are cloned or moved in.
- A long write blocks every other write.


## References

- Generated topics: "Db Persistence Module" (7), plus single policies from "Adoption of openagc-core Modular Domain Orchestration Library" (`524713ad-…`) and "Tokio Asynchronous Concurrency Model and Runtime Dispatch" (`76165ce7-…`). Examples: `61f54de4-…-db-persistence-module-domain-persistence-state-mutations-e…`, `ffe2aba8-…`, `e3736e01-…`.
- Code: `crates/mail-store/src/db.rs` (`Db::write`, `write_blocking`, `read`, `read_blocking`, `submit`), every module in `crates/mail-store/src/`, callers throughout `crates/kaluta-core/src/` and `crates/mail-sync/src/`.
- Related: ADR 0001 (Storage: bundled rusqlite, one writer thread, WAL) decides the engine; this ADR states the access rule that follows from it.
- Not carried over: "read-only queries SHOULD NOT use write transactions" (`bd81825c-…`) is implied by policy 2 and 4; "MUST return StoreResult" (`4e042e38-…`) is true but is the type system's job.
