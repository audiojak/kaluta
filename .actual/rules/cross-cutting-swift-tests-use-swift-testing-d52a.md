---
version: 2
name: cross-cutting-swift-tests-use-swift-testing-d52a
description: Swift tests use Swift Testing
metadata:
  actual:
    adr_id: d52a2e83-b7e3-4182-862b-c0ffa79b9ef2
    status: accepted
    source:
      origin: local
      path: docs/adr/d52a2e83-b7e3-4182-862b-c0ffa79b9ef2-swift-tests-use-swift-testing.md
      digest: sha256:6c53aabc2fbbb6398986c892fd957bd2b0bc5b7d4ab681f41530dba02451cd49
  scope:
    root: .
    paths:
      - macos/**
---

# Swift tests use Swift Testing

Scope: applies to `macos/**`.

### Rules

- **R-D52A2E83-001** MUST: Test files under `macos/KalutaTests` use the Swift Testing framework (`import Testing`, `@Test`, `#expect`).
- **R-D52A2E83-002** MUST NOT: A file under `macos/` imports `XCTest`.
