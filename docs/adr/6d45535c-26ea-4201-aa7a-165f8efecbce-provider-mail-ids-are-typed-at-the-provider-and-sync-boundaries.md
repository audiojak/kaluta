---
version: 2
name: 6d45535c-26ea-4201-aa7a-165f8efecbce-provider-mail-ids-are-typed-at-the-provider-and-sync-boundaries
description: Provider mail ids are typed at the provider and sync boundaries
metadata:
  actual:
    adr_id: 6d45535c-26ea-4201-aa7a-165f8efecbce
    status: accepted
  scope:
    root: .
    paths:
      - crates/provider-api/**
      - crates/mail-sync/**
      - crates/mail-store/**
---

# Provider mail ids are typed at the provider and sync boundaries

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- `mail-domain/src/ids.rs` defines string newtypes `AccountId`, `ThreadId`, `MessageId`, `LabelId`, `AttachmentId`, `DraftId`. Its header says every id crossing a crate boundary is one of these.
- That holds for `provider-api` (the `MailProvider` and `BulkTransport` traits), all of `mail-sync` (no `&str`/`String` id parameters), `permissions`, `agent-api` events, and the store's core mail modules (`read.rs`, `write.rs`, `outbox.rs`, `queue.rs`, `undo.rs`).
- It does not hold elsewhere: about 99 parameters in `mail-store` feature modules (`waiting.rs`, `tasks.rs`, `forward_rules.rs`, `workflows.rs`, `reading.rs`, …) and 136 in `kaluta-core` take thread or message ids as `&str` / `String`; the UniFFI surface takes `Vec<String>` and converts on entry. Local row ids (`i64` task, rule, draft row ids), server draft ids, attachment ids and sender addresses are plain values by design.

## Decision

1. MUST: Methods of the `MailProvider` and `BulkTransport` traits in `crates/provider-api` take and return provider message and thread ids as `mail_domain::MessageId` and `mail_domain::ThreadId`.
2. MUST_NOT: A public function in `crates/mail-sync/src` declares a parameter holding a provider thread, message or label id as `&str` or `String`.
3. SHOULD: New public functions in `crates/mail-store/src` take provider thread, message and label ids as `&ThreadId`, `&MessageId` and `&LabelId`. This does not apply to local row ids (`i64`), server draft ids, attachment ids or email addresses.

## Rationale

- Thread and message ids are both opaque strings from the same provider; a newtype stops one being passed for the other where sync and the outbox are most exposed to that mistake.
- The rule is worded to the places the code keeps it, so a check does not flag row ids or sender strings.

## Consequences

Positive:
- A swapped thread/message id at the provider or sync boundary is a compile error.
- `#[serde(transparent)]` keeps wire and stored forms unchanged.

Negative:
- The store's feature modules and the core are inconsistent with the stated intent until converted (see Undecided).
- Conversions (`ThreadId::new`, `.as_str()`) at the FFI and tool-argument entry points.


## References

- Generated topics: "Adopt mail_domain Shared Module for Core Domain Entities and Typed Identifiers" (5), "Adoption of mail_domain Core Domain Identity Types" (5), "Adoption of mail_domain Module for Core Domain Primitives" (6, the id policies). Examples: `b2720e90-…-adopt-mail-domain-shared-module-…`, `f3fa1706-…-adoption-of-mail-domain-core-domain-identity-types-…`, `e9574c39-…-adoption-of-mail-domain-module-for-core-domain-primitives-…`.
- Code: `crates/mail-domain/src/ids.rs`; `crates/provider-api/src/lib.rs` (trait methods `fetch`, `fetch_messages`, `move_to_trash`, `send`); `crates/mail-sync/src/**`; `crates/mail-store/src/{read,write,outbox,queue,undo}.rs`. Counter-examples: `crates/mail-store/src/waiting.rs`, `tasks.rs`, `forward_rules.rs`, `crates/kaluta-core/src/mutations.rs` (`archive(&self, thread_ids: Vec<String>)`).
- Not carried over: the generated MUST / MUST_NOT forms ("storage interface signatures MUST NOT accept raw strings", `27d14692-…`; "modules MUST NOT represent message identifiers as raw strings across public crate interfaces", `f3fa1706-…`) are false for the code as written.
