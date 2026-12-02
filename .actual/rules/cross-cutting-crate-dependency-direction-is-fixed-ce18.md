---
version: 2
name: cross-cutting-crate-dependency-direction-is-fixed-ce18
description: Crate dependency direction is fixed and checked
metadata:
  actual:
    adr_id: ce182250-984b-4bde-b1a3-788df29d8d29
    status: accepted
    source:
      origin: local
      path: docs/adr/ce182250-984b-4bde-b1a3-788df29d8d29-crate-dependency-direction-is-fixed-and-checked.md
      digest: sha256:e98174c7b2fee2d7fffad5f29d7bad46bd27e5c2a65b3d9a00e806f80f2876ba
  scope:
    root: .
---

# Crate dependency direction is fixed and checked

Scope: applies to the whole repository.

### Rules

- **R-CE182250-001** MUST: Every workspace crate is listed in `allowed_internal_deps()` in `xtask/src/main.rs`, and its non-dev dependencies on other workspace crates are a subset of its entry.
- **R-CE182250-002** MUST NOT: A crate other than `kaluta-core` and `uniffi-bindgen-swift` depends on `uniffi`.
- **R-CE182250-003** MUST NOT: `rules-server` depends on `kaluta-core`, `mail-store`, `mail-sync` or any `provider-*` / `agent-*` crate.
- **R-CE182250-004** MUST NOT: `mail-sync` depends on a concrete provider crate (`provider-gmail`, `provider-primitive`, `provider-agentmail`); it reaches mail services only through `provider-api`.
