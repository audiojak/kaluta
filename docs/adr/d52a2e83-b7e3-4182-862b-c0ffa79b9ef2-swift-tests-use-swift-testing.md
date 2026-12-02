---
version: 2
name: d52a2e83-b7e3-4182-862b-c0ffa79b9ef2-swift-tests-use-swift-testing
description: Swift tests use Swift Testing
metadata:
  actual:
    adr_id: d52a2e83-b7e3-4182-862b-c0ffa79b9ef2
    status: accepted
  scope:
    root: .
    paths:
      - macos/**
---

# Swift tests use Swift Testing

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- All 77 files in `macos/KalutaTests` import `Testing`; none imports `XCTest`.
- The tests run inside the app as their host, under the isolation of ADR 0009.

## Decision

1. MUST: Test files under `macos/KalutaTests` use the Swift Testing framework (`import Testing`, `@Test`, `#expect`).
2. MUST_NOT: A file under `macos/` imports `XCTest`.

## Rationale

- One framework keeps helpers, traits and failure output uniform, and `scripts/test-macos.sh` parses one format.

## Consequences

Positive:
- Shared fixtures and helpers work in every test file.

Negative:
- UI-automation tests, which need XCTest's UI layer, are not available without revisiting this.


## References

- Generated topic: "Testing Framework Adoption for Test Suite Isolation" (7). Example: `f2d5c56e-…-testing-framework-adoption-for-test-suite-isolation-test-s…`.
- Code: `macos/KalutaTests/*.swift`, `scripts/test-macos.sh`.
- Related: the other policies of this topic (scratch data directories `6ba69d30-…`, test Keychain service `cc0f9aeb-…`, no autosaved window frames `c383379d-…`, no live agents `3f66f891-…`) are ADR 0009 and are not repeated.
