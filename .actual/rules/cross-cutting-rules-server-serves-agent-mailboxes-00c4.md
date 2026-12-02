---
version: 2
name: cross-cutting-rules-server-serves-agent-mailboxes-00c4
description: A rules server serves agent mailboxes' guides and facts to cloud agents
metadata:
  actual:
    adr_id: 00c4d8fc-303e-4d4e-8fc8-2c2246ec5250
    status: accepted
    source:
      origin: local
      path: docs/adr/0016-rules-server.md
      digest: sha256:8c9bb86e4083be3c6395febca122c4095140b45829aa364407477636e5b8c66c
  scope:
    root: .
    paths:
      - crates/rules-server/**
      - crates/rules-crypto/**
      - crates/writing-guide/**
      - crates/kaluta-core/src/rules_publish.rs
      - crates/kaluta-core/src/rules_publish/**
---

# A rules server serves agent mailboxes' guides and facts to cloud agents

Scope: applies to `crates/rules-server/**`, `crates/rules-crypto/**`, `crates/writing-guide/**`, `crates/kaluta-core/src/rules_publish.rs`, `crates/kaluta-core/src/rules_publish/**`.

### Rules

- **R-00C4D8FC-001** MUST: Keep the rules server a separate binary (crate `rules-server`) with one SQLite file; the app stays the source of truth and the only writer of snapshots.
- **R-00C4D8FC-002** MUST NOT: Make the rules server depend on the core crate (`cargo xtask check-deps`).
- **R-00C4D8FC-003** MUST: Keep the guide's deterministic check and the guide and facts renderers in a pure shared crate used by both the server and the app.
- **R-00C4D8FC-004** MUST NOT: Serve the user's own accounts from the rules server; agent mailboxes only.
- **R-00C4D8FC-005** MUST: Expose the same tool names and answers as mailbox mode (`guide_rules`, `facts_lookup`, `check_draft`, `report_send`), with no mail tools and no model calls in `check_draft`.
- **R-00C4D8FC-006** MUST NOT: Let the rules server send mail or hold a service key, an OAuth token or mail.
- **R-00C4D8FC-007** MUST NOT: Publish evidence quotes or mail; audience-group addresses are published only as salted hashes.
- **R-00C4D8FC-008** MUST: Delete reports once the app has pulled them, and after 30 days regardless.
- **R-00C4D8FC-009** MUST: Store only a hash of agent tokens on the server; tokens are scoped to one mailbox and revocable.
- **R-00C4D8FC-010** MUST NOT: Add a feature or build flag that exists only on the project-hosted server.
