---
version: 2
name: cross-cutting-timestamps-are-epoch-milliseconds-store-10fc
description: Timestamps are epoch milliseconds, and the store is told the time
metadata:
  actual:
    adr_id: 10fc69dc-b6c2-4506-9ef0-f5a03f548d3f
    status: accepted
    source:
      origin: local
      path: docs/adr/10fc69dc-b6c2-4506-9ef0-f5a03f548d3f-timestamps-are-epoch-milliseconds-and-the-store-is-told-the-time.md
      digest: sha256:033c8b1eb6941f6208a2db6cbae223b6a5a7580a48c92c624c360cc8c9c281c7
  scope:
    root: .
    paths:
      - crates/mail-domain/**
      - crates/mail-store/**
      - crates/mail-sync/**
      - crates/provider-api/**
---

# Timestamps are epoch milliseconds, and the store is told the time

Scope: applies to `crates/mail-domain/**`, `crates/mail-store/**`, `crates/mail-sync/**`, `crates/provider-api/**`.

### Rules

- **R-10FC69DC-001** MUST: A point in time stored in an account store is an `INTEGER` column of UTC epoch milliseconds.
- **R-10FC69DC-002** MUST: A point in time in a public signature of `mail-domain`, `mail-store`, `mail-sync` or `provider-api` is written as `Millis` (or `Option<Millis>`), not a `chrono` type, `SystemTime` or a formatted string.
- **R-10FC69DC-003** SHOULD: A `mail-store` function that needs the current time takes it as a `now: Millis` parameter and does not read the clock.
- **R-10FC69DC-004** MUST NOT: `mail-domain`, `mail-store`, `mail-sync` and `provider-api` depend on `chrono`.
