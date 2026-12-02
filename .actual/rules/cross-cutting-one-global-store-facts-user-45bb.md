---
version: 2
name: cross-cutting-one-global-store-facts-user-45bb
description: One global store for facts the user makes global
metadata:
  actual:
    adr_id: 45bba35c-1736-4caf-a373-0ba0bab0d375
    status: accepted
    source:
      origin: local
      path: docs/adr/0012-global-facts-store.md
      digest: sha256:1510b5e9ec4853b958dbada617a0f56e97c2de27ef0a90ca6cf8df8e24e49448
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/facts.rs
      - crates/mail-store/src/facts.rs
      - macos/Kaluta/Features/Facts/**
---

# One global store for facts the user makes global

Scope: applies to `crates/kaluta-core/src/facts.rs`, `crates/mail-store/src/facts.rs`, `macos/Kaluta/Features/Facts/**`.

### Rules

- **R-45BBA35C-001** MUST: Keep global facts in one global store, `data_dir/global/facts.sqlite`, with the same `facts`, `fact_evidence` and `fact_categories` schema as the account stores.
- **R-45BBA35C-002** MUST NOT: Put anything but facts and their custom categories in the global store: no mail, no guide entries, no evidence from another account's mail.
- **R-45BBA35C-003** MUST NOT: Store evidence quotes on a global fact; the quotes stay in the account's change record.
- **R-45BBA35C-004** MUST NOT: Make a fact global by inference or by an agent; only the user's *Make Global* does.
- **R-45BBA35C-005** MUST: Let an account fact with the same category key and label as a global fact win for that account.
- **R-45BBA35C-006** MUST: Record a move between the account store and the global store as one change on the account's undo stack that snapshots both sides.
- **R-45BBA35C-007** MUST NOT: Remove global facts when an account is removed.
