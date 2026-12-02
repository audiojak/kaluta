---
version: 2
name: b569a9d7-54e6-4da3-a8c5-ae62a392845b-diagnostics-go-through-tracing-and-never-carry-mail-content
description: Diagnostics go through tracing and never carry mail content
metadata:
  actual:
    adr_id: b569a9d7-54e6-4da3-a8c5-ae62a392845b
    status: accepted
  scope:
    root: .
    paths:
      - crates/**
      - Cargo.toml
---

# Diagnostics go through tracing and never carry mail content

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- Library crates log with `tracing` macros (174 call sites); there is no `println!`, `eprintln!` or `dbg!` in any library crate. The only prints are in the `main.rs` of the binaries (`kaluta-mcp`, `rules-server`, `xtask`), for usage and command output.
- `kaluta-core/src/logging.rs` installs one global subscriber: a size-rotated `core.log` at info and above, and a layer that forwards warn/error to Swift as `CoreEvent::Log` after `scrub()` replaces addresses and token shapes.
- The workspace `tracing` dependency sets `release_max_level_debug`, so `trace` is compiled out of release builds; it is the only level allowed to carry mail content. None of the 174 call sites passes a subject, body, snippet or address field.

## Decision

1. MUST_NOT: Code under `crates/*/src/` other than a binary's `main.rs` calls `println!`, `eprintln!` or `dbg!`; diagnostics use `tracing` macros.
2. MUST_NOT: A `tracing` event at `debug`, `info`, `warn` or `error` records a message subject, body, snippet or email address as a field or in its message text.
3. MUST: The workspace `tracing` dependency keeps the `release_max_level_debug` feature.
4. MUST_NOT: A crate other than `kaluta-core` and `rules-server` installs a global `tracing` subscriber.

## Rationale

- Logs leave the machine when a user reports a bug (ADR 0020); mail content in them would be a leak.
- One subscriber in the core lets Swift keep unified-logging privacy under its own control.

## Consequences

Positive:
- A log file can be attached to a bug report without review of every line for mail.
- Log volume and rotation are decided in one file.

Negative:
- Debugging a parse or sync problem for one message needs a debug build and `trace`.
- `scrub()` is pattern-based; a new token shape must be added to it.


## References

- Generated topic: "tracing-subscriber Structured Diagnostic Registry and Event Layering" (6). Examples: `1ee3aadc-…-tracing-subscriber-structured-diagnostic-registry-and-even…`, `df3d23c1-…`, `16a1a21a-…`.
- Code: `crates/kaluta-core/src/logging.rs` (`init`, `ForwardLayer`, `scrub`, `ALWAYS_OFF`), root `Cargo.toml` (`tracing` features and comment), `crates/rules-server/src/main.rs` (its own stderr subscriber).
- Not carried over: "subscriber layers MUST evaluate fields through redaction visitors" (`b3780526-…`): only the forwarded warn/error layer scrubs; the file layer does not. "Workers MUST attach subscriber handles to the executor" (`1e2267bf-…`): not how the code works (one global subscriber).
