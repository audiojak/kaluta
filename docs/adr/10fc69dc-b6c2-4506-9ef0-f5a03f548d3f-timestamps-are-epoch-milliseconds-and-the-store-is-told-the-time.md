---
version: 2
name: 10fc69dc-b6c2-4506-9ef0-f5a03f548d3f-timestamps-are-epoch-milliseconds-and-the-store-is-told-the-time
description: Timestamps are epoch milliseconds, and the store is told the time
metadata:
  actual:
    adr_id: 10fc69dc-b6c2-4506-9ef0-f5a03f548d3f
    status: accepted
  scope:
    root: .
    paths:
      - crates/mail-domain/**
      - crates/mail-store/**
      - crates/mail-sync/**
      - crates/provider-api/**
---

# Timestamps are epoch milliseconds, and the store is told the time

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- `mail_domain::Millis` is `i64` milliseconds since the Unix epoch, UTC. It appears 470 times; in `mail-store` 222 time parameters are `Millis` and 5 are bare `i64` (demo data and one read query).
- Every `*_at` column in `crates/mail-store/migrations/*.sql` is `INTEGER` (98 columns); none is text.
- Store functions take `now: Millis` from the caller. `mail-store`, `mail-domain`, `mail-sync` and `provider-api` do not depend on `chrono`; calendar and schedule code that needs zones does (`kaluta-core`, `agent-api`, `provider-gcal`).
- `Millis` is a type alias, so the compiler does not tell it from any other `i64`; the rule is about representation and naming.

## Decision

1. MUST: A point in time stored in an account store is an `INTEGER` column of UTC epoch milliseconds.
2. MUST: A point in time in a public signature of `mail-domain`, `mail-store`, `mail-sync` or `provider-api` is written as `Millis` (or `Option<Millis>`), not a `chrono` type, `SystemTime` or a formatted string.
3. SHOULD: A `mail-store` function that needs the current time takes it as a `now: Millis` parameter and does not read the clock.
4. MUST_NOT: `mail-domain`, `mail-store`, `mail-sync` and `provider-api` depend on `chrono`.

## Rationale

- Integers sort and index in SQLite; one unit removes seconds-versus-milliseconds mistakes between provider, store and UI.
- Passing `now` makes time-dependent store logic testable without sleeping.

## Consequences

Positive:
- Tests fix the time by argument.
- No zone handling below the core.

Negative:
- An alias gives no compile-time protection; a seconds value typed `i64` still compiles.
- Two functions in the store read the clock today (`outbox.rs` for a unique id, `facts.rs`).


## References

- Generated topics: "Adoption of mail_domain" (the 6 Millis files), "Adoption of mail_domain Module for Core Domain Primitives" (`e6027c7f-…`). Examples: `f82bd37c-…-adoption-of-mail-domain-millis-for-core-temporal-primitive…`, `de2538b4-…`, `0c7eeebe-…`.
- Code: `crates/mail-domain/src/ids.rs` (`pub type Millis = i64`), `crates/mail-domain/src/time.rs`, `crates/mail-store/migrations/*.sql`, `crates/mail-store/src/reminders.rs` (`set(tx, thread_id, remind_at: Option<Millis>, now: Millis)`), `crates/mail-sync/src/outbox.rs` (`now_millis`).
