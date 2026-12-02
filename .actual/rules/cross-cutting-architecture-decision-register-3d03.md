---
version: 2
name: cross-cutting-architecture-decision-register-3d03
description: Architecture decision register
metadata:
  actual:
    adr_id: 3d03c9b4-31c5-4681-9fb3-cff3e2f7cc55
    status: accepted
    source:
      origin: local
      path: docs/adr/0001-architecture-decision-register.md
      digest: sha256:5be96bce81990d3b3243dfa0fcc8a8ed16829f900b7dad9a42b3e318f154e702
  scope:
    root: .
---

# Architecture decision register

Scope: applies to the whole repository.

### Rules

- **R-3D03C9B4-001** MUST: Build the UI as a SwiftUI shell, using AppKit where speed demands it; the thread list is an `NSTableView`, not a SwiftUI `List`.
- **R-3D03C9B4-002** MUST: Keep the core as a Rust workspace linked into the app as an in-process static library.
- **R-3D03C9B4-003** MUST: Expose the core to Swift through UniFFI in proc-macro mode.
- **R-3D03C9B4-004** MUST: Run core async work on the core-owned tokio multi-thread runtime, not UniFFI's ambient runtime.
- **R-3D03C9B4-005** MUST: Use bundled `rusqlite` for storage with one writer thread and WAL; do not introduce `sqlx`.
- **R-3D03C9B4-006** MUST: Implement local search with FTS5 external-content tables: `unicode61` for text and `trigram` for addresses.
- **R-3D03C9B4-007** MUST: Enforce agent permissions in the permission engine inside the MCP tool call.
- **R-3D03C9B4-008** MUST NOT: Sandbox the app; it is distributed with Developer ID and notarization because it must spawn the user's agent binaries.
