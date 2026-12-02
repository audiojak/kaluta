---
version: 2
name: cross-cutting-facts-about-contacts-are-learned-7601
description: Facts about contacts are learned from received mail, behind a review gate
metadata:
  actual:
    adr_id: 76015039-5b18-446b-b129-fae0e8de96f9
    status: accepted
    source:
      origin: local
      path: docs/adr/0026-contact-facts.md
      digest: sha256:f4904a11b7fa9b7676128eac0c5d9cd548800b0590c10be0e9261fbd7a5af597
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/contacts*.rs
      - crates/mail-store/src/contact_*.rs
      - macos/Kaluta/Features/Contacts/**
---

# Facts about contacts are learned from received mail, behind a review gate

Scope: applies to `crates/kaluta-core/src/contacts*.rs`, `crates/mail-store/src/contact_*.rs`, `macos/Kaluta/Features/Contacts/**`.

### Rules

- **R-76015039-001** MUST: Keep contact facts in their own per-account store, separate from facts about the user (not a subject column on `facts`).
- **R-76015039-002** MUST: Read received mail only for contact facts; gleaning facts about the user still reads only sent mail.
- **R-76015039-003** MUST: Decide provenance in code: each quote is verified against the message's own text and marked *you*, *them* or *someone else* from the message's sender; the agent never states provenance.
- **R-76015039-004** MUST: Hold high-risk items as proposals that reach no prompt until the user accepts them; what is high-risk is fixed in code, and the agent may add to it but never lower it.
- **R-76015039-005** MUST NOT: Store secrets such as account and card numbers; they are dropped by pattern whatever the gate says.
- **R-76015039-006** MUST NOT: Join two addresses into one person automatically; Kaluta may only suggest it.
- **R-76015039-007** MUST: Put a contact's facts into a prompt only when that contact is a recipient of what is being written, as notes and not instructions.
- **R-76015039-008** MUST NOT: Carry contact facts in the global facts store or publish them to the rules server; agent mailboxes are neither read for them nor given any.
- **R-76015039-009** MUST: Read one conversation per read-only session, with only its participants' items in the prompt, dropping answers about a contact who is not in the conversation.
- **R-76015039-010** MUST NOT: Start the daily contact-learning job by default; it runs only after the user turns it on, per account.
- **R-76015039-011** MUST: Drop any tag the reading agent names that is not in the account's tag list, and always hold a learned Relationship tag for the user.
