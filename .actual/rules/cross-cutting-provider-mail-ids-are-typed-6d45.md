---
version: 2
name: cross-cutting-provider-mail-ids-are-typed-6d45
description: Provider mail ids are typed at the provider and sync boundaries
metadata:
  actual:
    adr_id: 6d45535c-26ea-4201-aa7a-165f8efecbce
    status: accepted
    source:
      origin: local
      path: docs/adr/6d45535c-26ea-4201-aa7a-165f8efecbce-provider-mail-ids-are-typed-at-the-provider-and-sync-boundaries.md
      digest: sha256:58a08610aca955a265c6a22533828136dbb16298cd43f197b943859f44d24704
  scope:
    root: .
    paths:
      - crates/provider-api/**
      - crates/mail-sync/**
      - crates/mail-store/**
---

# Provider mail ids are typed at the provider and sync boundaries

Scope: applies to `crates/provider-api/**`, `crates/mail-sync/**`, `crates/mail-store/**`.

### Rules

- **R-6D45535C-001** MUST: Methods of the `MailProvider` and `BulkTransport` traits in `crates/provider-api` take and return provider message and thread ids as `mail_domain::MessageId` and `mail_domain::ThreadId`.
- **R-6D45535C-002** MUST NOT: A public function in `crates/mail-sync/src` declares a parameter holding a provider thread, message or label id as `&str` or `String`.
- **R-6D45535C-003** SHOULD: New public functions in `crates/mail-store/src` take provider thread, message and label ids as `&ThreadId`, `&MessageId` and `&LabelId`. This does not apply to local row ids (`i64`), server draft ids, attachment ids or email addresses.
