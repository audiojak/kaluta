---
version: 2
name: 0014-agent-mailboxes
description: Agent mailboxes are accounts on an agent-mail service, created in the app
metadata:
  actual:
    adr_id: 138be089-6409-42e7-8a56-bc865412409f
    status: accepted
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

Status: accepted
Date: 2026-10-06
Deciders: John Kennedy

## Context

- Amends: ADR 0001 register, **Gmail** (a second provider) and **Enforcement** (an agent mailbox may send without approval); spec §0 **Secrets** (an API key per agent mailbox) and **Approvals**
- Builds on: ADR 0004 (one store per account), ADR 0005 (accounts without Gmail), ADR 0011 (writing guide), ADR 0013 (recording AI compositions)
- Spec: §7.9; plan `docs/plans/agent-mailboxes.md`
- Amended by: ADR 0015 (the key, plan, verification and domains belong to a service account that several agent mailboxes share)
- Agents need an address of their own, to sign up for services and to correspond on the user's behalf as themselves. Services such as Primitive and AgentMail host such mailboxes and let a program create one with a single unauthenticated API call. The user should be able to read the agent's mail, send as the agent, and give it a writing guide and facts, without leaving the app.
- Every account so far is the user's own Gmail, or an imported archive with no provider. The sync engine, the provider trait and the permission engine are all Gmail-shaped.

## Decision

1. MUST: Model an agent mailbox as a third account kind, `agent`, with its own store, guide, facts, routines and undo.
2. MUST: Perform mailbox setup as a fixed sequence of API calls in the core, never through an agent and with no model calls.
3. MUST_NOT: Accept the mailbox service's terms on the user's behalf.
4. MUST: Implement each mailbox service in its own crate behind the `MailboxService` seam beside `MailProvider`, depending only on `mail-domain`, `mail-mime` and `provider-api`.
5. MUST: Map a service's model onto the store's label model, not the other way round; for a service without labels, archive, labels, stars, read state and trash are local only.
6. MUST_NOT: Delete mail at the service as a result of anything the user does.
7. MUST: Keep the service API key in the Keychain, read in Swift and handed to the core through `SecretStore`.
8. MUST: Keep deleting mail approval-gated on agent mailboxes, and record every freely sent message and check it against the mailbox's guide.

## Original Decision

- **A third account kind, `agent`,** with the service it lives on
  (`primitive` first). It is an account in every sense of §7.7: its own
  store, guide, facts, routines and undo.
- **Setup is a fixed sequence of API calls in the core,** never an agent:
  the service's sign-up returns an API key and an address; verification
  takes a code the service emails to the user. No website, and no model
  calls of the app's own (ADR 0011). The user accepts the service's terms
  in the app; the app never accepts them for the user.
- **A `MailboxService` seam beside `MailProvider`:** sign up, start and
  finish verification, read the plan and its limits. One crate per service
  (`provider-primitive`), depending only on `mail-domain`, `mail-mime` and
  `provider-api`, like `provider-gmail`.
- **The service's model is mapped onto the store's, not the other way
  round.** The store keeps Gmail's label model. A service without labels
  gets `INBOX`, `SENT` and `UNREAD` from the provider; archive, labels,
  stars, read state and trash are local only, as in an archive account.
  Nothing the user does deletes mail at the service.
- **The API key is a secret like a refresh token:** in the Keychain as
  `mailbox.api_key.<account>`, read in Swift and handed to the core through
  `SecretStore`. *Copy API Key* shows it to the user, behind a
  confirmation.
- **Sending without approval, per mailbox.** An agent mailbox has a send
  setting: *send freely, flag breaches afterwards* (default) or *ask
  before each send*. Freely, the External send tools of agents on that
  account run without approval; every send is recorded (ADR 0013) and
  checked against the mailbox's guide as it goes, with what it breaks
  told to the agent and kept in the activity log. Deleting mail stays
  approval-gated, and the user's own accounts are unchanged.

## Original Consequences

- Sync and setup choose the provider by account kind instead of always
  building Gmail's.
- `HttpClient` reads a service's own error body as well as Google's.
- The sync engine learns two things from a provider: its labels are local
  (a refetched message keeps what is stored), and a sent message takes
  the id the provider returned (it may carry another Message-ID).
- Service limits show through as they are: Primitive sends to one
  recipient per message and, until verified, only replies to addresses
  that wrote first. The composer and the agent tools say so rather than
  work around it.
- An agent outside the app sends with the copied key, or later through the
  headless local MCP (`docs/plans/headless-mcp.md`), which needs its own
  ADR for the Keychain helper and the outbox lock.
