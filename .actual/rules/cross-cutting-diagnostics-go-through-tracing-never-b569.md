---
version: 2
name: cross-cutting-diagnostics-go-through-tracing-never-b569
description: Diagnostics go through tracing and never carry mail content
metadata:
  actual:
    adr_id: b569a9d7-54e6-4da3-a8c5-ae62a392845b
    status: accepted
    source:
      origin: local
      path: docs/adr/b569a9d7-54e6-4da3-a8c5-ae62a392845b-diagnostics-go-through-tracing-and-never-carry-mail-content.md
      digest: sha256:376f69eb4ab54b1dfe80ff1b95ef4c0c98fdb79bfa816d8104dfef8cfff74506
  scope:
    root: .
    paths:
      - crates/**
      - Cargo.toml
---

# Diagnostics go through tracing and never carry mail content

Scope: applies to `crates/**`, `Cargo.toml`.

### Rules

- **R-B569A9D7-001** MUST NOT: Code under `crates/*/src/` other than a binary's `main.rs` calls `println!`, `eprintln!` or `dbg!`; diagnostics use `tracing` macros.
- **R-B569A9D7-002** MUST NOT: A `tracing` event at `debug`, `info`, `warn` or `error` records a message subject, body, snippet or email address as a field or in its message text.
- **R-B569A9D7-003** MUST: The workspace `tracing` dependency keeps the `release_max_level_debug` feature.
- **R-B569A9D7-004** MUST NOT: A crate other than `kaluta-core` and `rules-server` installs a global `tracing` subscriber.
