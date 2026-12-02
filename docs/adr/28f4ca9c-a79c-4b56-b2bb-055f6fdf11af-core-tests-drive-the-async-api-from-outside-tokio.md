---
version: 2
name: 28f4ca9c-a79c-4b56-b2bb-055f6fdf11af-core-tests-drive-the-async-api-from-outside-tokio
description: Core tests drive the async API from outside tokio
metadata:
  actual:
    adr_id: 28f4ca9c-a79c-4b56-b2bb-055f6fdf11af
    status: accepted
  scope:
    root: .
    paths:
      - crates/kaluta-core/**
---

# Core tests drive the async API from outside tokio

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- UniFFI drives exported futures on the caller's executor (Swift's pool), so the core owns one multi-thread tokio runtime (`runtime.rs`) and exported `async fn`s hop onto it with `runtime::run` (ADR 0001, Runtime row).
- Tests in `kaluta-core` call the same exported functions with `futures::executor::block_on` (about 1,290 uses), which is what Swift's call looks like to the core: a foreign, non-tokio thread. `#[tokio::test]` appears 5 times in the crate, in `events.rs` (paused time) and `logging.rs`.
- No non-test code in `kaluta-core` builds a second runtime.

## Decision

1. MUST_NOT: Non-test code in `crates/kaluta-core` constructs a tokio `Runtime` anywhere but `runtime::runtime()`.
2. SHOULD: A `kaluta-core` test that calls a `Core` async method drives it with `futures::executor::block_on`, not `#[tokio::test]`.
3. MAY: A `kaluta-core` test of a runtime-internal component (the event dispatcher, logging) uses `#[tokio::test]`, for example to pause time.

## Rationale

- A test under `#[tokio::test]` would already be inside a runtime and would not exercise the hop that every real call makes.
- One runtime keeps worker count and blocking behaviour predictable.

## Consequences

Positive:
- Tests fail if an exported function forgets to hop and then needs the runtime.
- No per-test runtime start-up.

Negative:
- Tests cannot use tokio's paused clock unless they opt into the exception.
- Other crates (`mail-sync`, providers) use `#[tokio::test]`, so the workspace has two styles; this rule is for the core only.


## References

- Generated topics: "futures" (7), "Tokio Asynchronous Concurrency Model and Runtime Dispatch" (`6a6c14bf-…`, `88eb196d-…`). Examples: `c5b8e7b9-…-futures-executor-block-on-for-asynchronous-unit-test-execu…`, `3886d2f0-…`, `539c24f9-…`.
- Code: `crates/kaluta-core/src/runtime.rs`, `crates/kaluta-core/src/lib.rs` (the ping test from a plain OS thread), test modules throughout `crates/kaluta-core/src/`.
- Related: ADR 0001 (Runtime) decides the core-owned runtime; this ADR adds the testing consequence. The generated wording "the engineering team MUST use block_on as the primary mechanism in unit tests" (`bba6e3f9-…`) is false outside `kaluta-core` (mail-sync: 73 `#[tokio::test]`), hence the narrower scope.
