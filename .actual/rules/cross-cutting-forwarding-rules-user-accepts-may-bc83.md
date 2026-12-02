---
version: 2
name: cross-cutting-forwarding-rules-user-accepts-may-bc83
description: Forwarding rules the user accepts may send without asking
metadata:
  actual:
    adr_id: bc835d70-42ef-4531-a7b2-780fbb9dac50
    status: accepted
    source:
      origin: local
      path: docs/adr/0021-forwarding-rules.md
      digest: sha256:d1d4247bf8d0fa785a4d0ea8cab94c8a4d4f05fae4a949a8b05764a466873c39
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/forward_rules.rs
      - crates/mail-store/src/forward_rules.rs
      - macos/Kaluta/Features/Forwarding/**
---

# Forwarding rules the user accepts may send without asking

Scope: applies to `crates/kaluta-core/src/forward_rules.rs`, `crates/mail-store/src/forward_rules.rs`, `macos/Kaluta/Features/Forwarding/**`.

### Rules

- **R-BC835D70-001** MUST NOT: Involve an agent in watching, proposing or applying forwarding rules; proposals are computed by code from the user's own forwards.
- **R-BC835D70-002** MUST: Ask *Forward automatically* or *Ask each time* per rule at the moment of accepting, with neither chosen ahead; under *Ask each time* nothing is sent until the user takes the suggestion.
- **R-BC835D70-003** MUST: Require every rule to name a sender and one fixed recipient, and apply it only to mail that arrived after it was accepted or last changed.
- **R-BC835D70-004** MUST NOT: Expose forwarding rules through any MCP tool or publish them to a rules server.
- **R-BC835D70-005** MUST: Account for every automatic forward: once per message (`forward_rule_log`), capped per rule per day, in Sent, and marked in the conversation.
- **R-BC835D70-006** MUST: Apply rules client-side in the core after sync.
- **R-BC835D70-007** MUST: Call them forwarding rules in the UI and in the code (`forward_rules`).
