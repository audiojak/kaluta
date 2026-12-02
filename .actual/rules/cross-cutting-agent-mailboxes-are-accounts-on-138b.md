---
version: 2
name: cross-cutting-agent-mailboxes-are-accounts-on-138b
description: Agent mailboxes are accounts on an agent-mail service, created in the app
metadata:
  actual:
    adr_id: 138be089-6409-42e7-8a56-bc865412409f
    status: accepted
    source:
      origin: local
      path: docs/adr/0014-agent-mailboxes.md
      digest: sha256:831579aec810ebea0a8248f70caffe1512633acf09f52f1462c5643aaf98a6b9
  scope:
    root: .
    paths:
      - crates/provider-api/**
      - crates/provider-primitive/**
      - crates/provider-agentmail/**
      - crates/kaluta-core/src/agent_mailbox.rs
      - crates/kaluta-core/src/agent_mailbox/**
---

# Agent mailboxes are accounts on an agent-mail service, created in the app

Scope: applies to `crates/provider-api/**`, `crates/provider-primitive/**`, `crates/provider-agentmail/**`, `crates/kaluta-core/src/agent_mailbox.rs`, `crates/kaluta-core/src/agent_mailbox/**`.

### Rules

- **R-138BE089-001** MUST: Model an agent mailbox as a third account kind, `agent`, with its own store, guide, facts, routines and undo.
- **R-138BE089-002** MUST: Perform mailbox setup as a fixed sequence of API calls in the core, never through an agent and with no model calls.
- **R-138BE089-003** MUST NOT: Accept the mailbox service's terms on the user's behalf.
- **R-138BE089-004** MUST: Implement each mailbox service in its own crate behind the `MailboxService` seam beside `MailProvider`, depending only on `mail-domain`, `mail-mime` and `provider-api`.
- **R-138BE089-005** MUST: Map a service's model onto the store's label model, not the other way round; for a service without labels, archive, labels, stars, read state and trash are local only.
- **R-138BE089-006** MUST NOT: Delete mail at the service as a result of anything the user does.
- **R-138BE089-007** MUST: Keep the service API key in the Keychain, read in Swift and handed to the core through `SecretStore`.
- **R-138BE089-008** MUST: Keep deleting mail approval-gated on agent mailboxes, and record every freely sent message and check it against the mailbox's guide.
