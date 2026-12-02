---
version: 2
name: cross-cutting-contract-crates-ship-their-fakes-b326
description: Contract crates ship their fakes, and tests use them
metadata:
  actual:
    adr_id: b3268123-081e-485e-aa98-31d7ec1218ec
    status: accepted
    source:
      origin: local
      path: docs/adr/b3268123-081e-485e-aa98-31d7ec1218ec-contract-crates-ship-their-fakes-and-tests-use-them.md
      digest: sha256:3dec188e555fadbd405a15b5f61d65bee808a0314bfccee9bf6ba44b77734f2a
  scope:
    root: .
    paths:
      - crates/**
---

# Contract crates ship their fakes, and tests use them

Scope: applies to `crates/**`.

### Rules

- **R-B3268123-001** MUST: A crate that defines a provider contract (`provider-api`, `agent-api`) exports an in-memory fake of that contract from the same crate.
- **R-B3268123-002** MUST NOT: A Rust test connects to a real mail, calendar or agent service; HTTP adapters are tested against `wiremock`, IMAP against the in-process fake server.
- **R-B3268123-003** SHOULD: Tests of `mail-sync` and `kaluta-core` that need a provider or an agent use `FakeProvider` and `FakeAgent`, not a second hand-rolled double.
