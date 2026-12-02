---
version: 2
name: cross-cutting-core-tests-drive-async-api-28f4
description: Core tests drive the async API from outside tokio
metadata:
  actual:
    adr_id: 28f4ca9c-a79c-4b56-b2bb-055f6fdf11af
    status: accepted
    source:
      origin: local
      path: docs/adr/28f4ca9c-a79c-4b56-b2bb-055f6fdf11af-core-tests-drive-the-async-api-from-outside-tokio.md
      digest: sha256:23989f19bb1149a9169f1aa3b203bf5829ee931757254d71879e25ebcc013ea9
  scope:
    root: .
    paths:
      - crates/kaluta-core/**
---

# Core tests drive the async API from outside tokio

Scope: applies to `crates/kaluta-core/**`.

### Rules

- **R-28F4CA9C-001** MUST NOT: Non-test code in `crates/kaluta-core` constructs a tokio `Runtime` anywhere but `runtime::runtime()`.
- **R-28F4CA9C-002** SHOULD: A `kaluta-core` test that calls a `Core` async method drives it with `futures::executor::block_on`, not `#[tokio::test]`.
- **R-28F4CA9C-003** MAY: A `kaluta-core` test of a runtime-internal component (the event dispatcher, logging) uses `#[tokio::test]`, for example to pause time.
