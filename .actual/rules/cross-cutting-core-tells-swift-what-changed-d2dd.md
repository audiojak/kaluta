---
version: 2
name: cross-cutting-core-tells-swift-what-changed-d2dd
description: The core tells Swift what changed through one event listener
metadata:
  actual:
    adr_id: d2ddc1d0-34c8-4ac7-af4d-542bec8f6ba8
    status: accepted
    source:
      origin: local
      path: docs/adr/d2ddc1d0-34c8-4ac7-af4d-542bec8f6ba8-the-core-tells-swift-what-changed-through-one-event-listener.md
      digest: sha256:bf8b239e46c7e713ffd576b41148617f91dad6c77b5ab07baa687518a693ae36
  scope:
    root: .
    paths:
      - crates/kaluta-core/**
      - macos/Kaluta/Core/**
---

# The core tells Swift what changed through one event listener

Scope: applies to `crates/kaluta-core/**`, `macos/Kaluta/Core/**`.

### Rules

- **R-D2DDC1D0-001** MUST: The core notifies Swift of state changes by emitting a `CoreEvent` on its `EventBus`; it does not add further callback interfaces for change notification.
- **R-D2DDC1D0-002** MUST: An event about one account's data is emitted with that account's id (through `account_events()` or `EventBus::for_account`), not untagged.
- **R-D2DDC1D0-003** SHOULD: A new high-frequency event is coalesced in the dispatcher before it reaches Swift, as `ThreadsChanged` is.
