---
version: 2
name: ce182250-984b-4bde-b1a3-788df29d8d29-crate-dependency-direction-is-fixed-and-checked
description: Crate dependency direction is fixed and checked
metadata:
  actual:
    adr_id: ce182250-984b-4bde-b1a3-788df29d8d29
    status: accepted
  scope:
    root: .
---

# Crate dependency direction is fixed and checked

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- The Rust workspace has 21 crates under `crates/` plus `xtask`. The intended direction is `mail-domain ← mail-store ← mail-sync ← kaluta-core`; providers and agent adapters depend only on their `*-api` crate and `mail-domain`.
- `cargo xtask check-deps` holds an explicit allow-list per crate (`allowed_internal_deps`), a UniFFI allow-list (`UNIFFI_ALLOWED`) and a fixed external-dependency list for the two pure crates. `scripts/check.sh` runs it on every gate.
- `kaluta-core` (named openagc-core until 2026-10-09, ADR 0017) is the only crate exported to Swift.

## Decision

1. MUST: Every workspace crate is listed in `allowed_internal_deps()` in `xtask/src/main.rs`, and its non-dev dependencies on other workspace crates are a subset of its entry.
2. MUST_NOT: A crate other than `kaluta-core` and `uniffi-bindgen-swift` depends on `uniffi`.
3. MUST_NOT: `rules-server` depends on `kaluta-core`, `mail-store`, `mail-sync` or any `provider-*` / `agent-*` crate.
4. MUST_NOT: `mail-sync` depends on a concrete provider crate (`provider-gmail`, `provider-primitive`, `provider-agentmail`); it reaches mail services only through `provider-api`.

## Rationale

- One engine with one direction keeps the store and sync testable without the app, and keeps the FFI surface in one place.
- A table in code that fails the gate is cheaper than a convention reviewers must remember.

## Consequences

Positive:
- A new crate cannot be added without stating what it may depend on.
- Providers and agent adapters can be replaced without touching sync or the store.

Negative:
- Adding a legitimate new edge means editing xtask in the same change.
- Dev-dependencies are exempt, so test-only edges are not policed.


## References

- Generated topics: "Adoption of openagc-core Modular Domain Orchestration Library" (6), "openagc-core Internal Library Module Adoption for Core Application Orchestration" (7), "Adopt mail_domain Shared Module for Core Domain Entities and Typed Identifiers" (5). Examples: `fda5ef20-…-adoption-of-openagc-core-modular-domain-orchestration-libr…`, `504f306c-…-openagc-core-internal-library-module-adoption-…`, `a7afa696-…-adopt-mail-domain-shared-module-…`.
- Code: `xtask/src/main.rs` (`allowed_internal_deps`, `UNIFFI_ALLOWED`, `EXTERNAL_ALLOWED`, `check_deps`), `scripts/check.sh` (step `check-deps`), root `Cargo.toml` comment, `CLAUDE.md` ("Only `kaluta-core` may depend on UniFFI").
- Related: ADR 0001 (Core, FFI rows) chose the workspace and UniFFI; this ADR adds the direction and its check, which 0001 does not state.
