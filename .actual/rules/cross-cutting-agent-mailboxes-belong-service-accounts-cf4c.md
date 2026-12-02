---
version: 2
name: cross-cutting-agent-mailboxes-belong-service-accounts-cf4c
description: Agent mailboxes belong to service accounts
metadata:
  actual:
    adr_id: cf4c1708-69a4-4cb8-9e9d-6e3411d2ded7
    status: accepted
    source:
      origin: local
      path: docs/adr/0015-service-accounts.md
      digest: sha256:bdf1e0030ccdb2467064894ed76d4d7f5ec0fb80106a7c8c0fdf32c473c9409e
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/agent_mailbox.rs
      - crates/kaluta-core/src/agent_mailbox/**
      - macos/Kaluta/Features/Accounts/**
---

# Agent mailboxes belong to service accounts

Scope: applies to `crates/kaluta-core/src/agent_mailbox.rs`, `crates/kaluta-core/src/agent_mailbox/**`, `macos/Kaluta/Features/Accounts/**`.

### Rules

- **R-CF4C1708-001** MUST: Hold the API key (one Keychain item, `mailbox.api_key.<service account>`), verified email, plan and domains on a service account stored at `services/<id>/service.json`.
- **R-CF4C1708-002** MUST: Keep each agent a separate account with its own store, guide, facts, routines, undo and send setting; `agent.json` names its service account.
- **R-CF4C1708-003** MUST NOT: Require sign-up, terms or a verification code when adding an agent to an existing service account.
- **R-CF4C1708-004** MUST NOT: Delete anything at the service when an agent is removed; the service account and its key are removed with the last of its agents.
- **R-CF4C1708-005** MUST NOT: Combine agents' inboxes; the account switcher only groups them under their service account.
- **R-CF4C1708-006** MUST: Take a service account id in the FFI calls for the plan, verification, the key and domains.
