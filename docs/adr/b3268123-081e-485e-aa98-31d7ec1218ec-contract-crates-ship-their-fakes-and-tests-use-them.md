---
version: 2
name: b3268123-081e-485e-aa98-31d7ec1218ec-contract-crates-ship-their-fakes-and-tests-use-them
description: Contract crates ship their fakes, and tests use them
metadata:
  actual:
    adr_id: b3268123-081e-485e-aa98-31d7ec1218ec
    status: accepted
  scope:
    root: .
    paths:
      - crates/**
---

# Contract crates ship their fakes, and tests use them

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- `provider-api` exports `fake::FakeProvider` and `agent-api` exports `fake::FakeAgent` as ordinary public modules. `FakeProvider` is used 87 times across `mail-sync` and `kaluta-core` tests; `FakeAgent` 32 times, and by the app's demo and fake-agent modes.
- Adapter crates test against in-process servers: `wiremock` for HTTP (10 files), `provider-gmail/src/imap_fake.rs` for IMAP. No test file names a real service host.
- `CLAUDE.md` forbids touching real mail, Google or Apple accounts from automation.

## Decision

1. MUST: A crate that defines a provider contract (`provider-api`, `agent-api`) exports an in-memory fake of that contract from the same crate.
2. MUST_NOT: A Rust test connects to a real mail, calendar or agent service; HTTP adapters are tested against `wiremock`, IMAP against the in-process fake server.
3. SHOULD: Tests of `mail-sync` and `kaluta-core` that need a provider or an agent use `FakeProvider` and `FakeAgent`, not a second hand-rolled double.

## Rationale

- A fake that lives beside the trait is updated in the same change as the trait.
- The same fake drives tests, the demo account and snapshots, so they cannot drift apart.

## Consequences

Positive:
- The whole Rust suite runs offline.
- Demo mode exercises the same code paths as tests.

Negative:
- Fakes are compiled into release builds of the contract crates.
- A fake can agree with the trait and still differ from the real service; only manual checks catch that.


## References

- Generated topics: "agent-api Provider Contract Interface Adoption" (`1723e729-…` fake provider), "Adoption of agent_api" (`4a87c1fc-…` isolated Locator in fixtures), "Testing Framework Adoption for Test Suite Isolation" (`3f66f891-…` no live agent runtimes).
- Code: `crates/provider-api/src/fake.rs`, `crates/agent-api/src/fake.rs`, `crates/provider-gmail/src/imap_fake.rs`, `crates/mail-sync/tests/*.rs`, `crates/kaluta-core/src/agents/sessions.rs` (fake providers under tests and `-KalutaFakeAgents`), `crates/kaluta-core/src/agents/demo_agent.rs`.
- Related: ADR 0009 isolates the app's test host (data, Keychain, preferences, fake agents); ADR 0002 mentions the fake IMAP server. This ADR is the Rust-side rule and where fakes live.
