---
version: 2
name: d2ddc1d0-34c8-4ac7-af4d-542bec8f6ba8-the-core-tells-swift-what-changed-through-one-event-listener
description: The core tells Swift what changed through one event listener
metadata:
  actual:
    adr_id: d2ddc1d0-34c8-4ac7-af4d-542bec8f6ba8
    status: accepted
  scope:
    root: .
    paths:
      - crates/kaluta-core/**
      - macos/Kaluta/Core/**
---

# The core tells Swift what changed through one event listener

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- Swift implements `EventListener::on_event(account_id, event)`; the core calls it from one dispatcher task on its own runtime (`kaluta-core/src/events.rs`).
- Every event carries the account it is about (`None` for app-wide events such as logs). `Core::account_events()` tags events with the effective account.
- `ThreadsChanged` events are merged to at most one per mailbox per 50 ms (`COALESCE_WINDOW`), and a merged hint above 200 ids becomes "invalidate".

## Decision

1. MUST: The core notifies Swift of state changes by emitting a `CoreEvent` on its `EventBus`; it does not add further callback interfaces for change notification.
2. MUST: An event about one account's data is emitted with that account's id (through `account_events()` or `EventBus::for_account`), not untagged.
3. SHOULD: A new high-frequency event is coalesced in the dispatcher before it reaches Swift, as `ThreadsChanged` is.

## Rationale

- A single ordered stream is simpler for Swift to reason about than many callbacks arriving on different threads.
- Background accounts keep syncing (ADR 0004); the tag is how Swift drops what the window is not showing.

## Consequences

Positive:
- A sync that touches hundreds of messages produces a handful of UI refreshes.
- One place to look for everything the UI can be told.

Negative:
- The bus is unbounded; coalescing is the only back-pressure.
- `CoreEvent` grows with every feature.


## References

- Generated topics: "Adoption of openagc-core Modular Domain Orchestration Library" (`445ee382-…`), "openagc-core Internal Library Module Adoption for Core Application Orchestration" (`3ffbce3b-…`), "Adoption of tokio" (the mpsc files: `9744b6ec-…` coalescing, `14b2d322-…` typed messages).
- Code: `crates/kaluta-core/src/events.rs` (`EventListener`, `CoreEvent`, `EventBus`, `dispatch`, `flush`, `COALESCE_WINDOW`, `MAX_HINT_IDS`), `crates/kaluta-core/src/registry.rs` (`account_events`), `macos/Kaluta/Core/CoreClient.swift`.
- The other two foreign traits (`SecretStore`, `TextExtractor`) are services Swift provides, not notifications, and are outside this rule.
