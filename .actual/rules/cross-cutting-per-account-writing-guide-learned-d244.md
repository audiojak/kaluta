---
version: 2
name: cross-cutting-per-account-writing-guide-learned-d244
description: A per-account writing guide, learned from sent mail through the user's own agent
metadata:
  actual:
    adr_id: d244d2de-32b4-4d6f-91ce-0074014f2154
    status: accepted
    source:
      origin: local
      path: docs/adr/0011-writing-guide.md
      digest: sha256:481594e1e184ec291302be120b43f877f3b2cee247974345ffb21df8f495b49e
  scope:
    root: .
    paths:
      - crates/writing-guide/**
      - crates/kaluta-core/src/guide*.rs
      - macos/Kaluta/Features/Guide/**
---

# A per-account writing guide, learned from sent mail through the user's own agent

Scope: applies to `crates/writing-guide/**`, `crates/kaluta-core/src/guide*.rs`, `macos/Kaluta/Features/Guide/**`.

### Rules

- **R-D244D2DE-001** MUST: Learn the writing guide from sent mail only, using the user's own text with quoted replies, forwarded originals and signatures stripped.
- **R-D244D2DE-002** MUST: Keep one writing guide per account, in the account's store.
- **R-D244D2DE-003** MUST: Process guide learning only through the user's connected CLI agent, in read-only sessions.
- **R-D244D2DE-004** MUST NOT: Make model calls of the app's own or ship an API key.
- **R-D244D2DE-005** MUST: Drop a proposal's quotes that do not occur in the cited messages.
- **R-D244D2DE-006** MUST NOT: Run guide checks on what the user types; checks apply only to AI drafts.
- **R-D244D2DE-007** MUST: Make every guide change undoable and keep versions of the guide.
