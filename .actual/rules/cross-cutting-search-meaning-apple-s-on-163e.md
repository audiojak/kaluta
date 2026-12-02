---
version: 2
name: cross-cutting-search-meaning-apple-s-on-163e
description: Search by meaning with Apple's on-device sentence model
metadata:
  actual:
    adr_id: 163e7371-cf26-462d-8823-8bfcd5eead1c
    status: accepted
    source:
      origin: local
      path: docs/adr/0023-search-by-meaning.md
      digest: sha256:d819ec3a98eebcab9aa69a6435a78145fde0667cb7589f457c207129b6f539c4
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/embeddings.rs
      - crates/mail-store/src/embeddings.rs
      - macos/Kaluta/Features/Search/**
---

# Search by meaning with Apple's on-device sentence model

Scope: applies to `crates/kaluta-core/src/embeddings.rs`, `crates/mail-store/src/embeddings.rs`, `macos/Kaluta/Features/Search/**`.

### Rules

- **R-163E7371-001** MUST: Compute message embeddings in the app with the on-device sentence model (`NLEmbedding.sentenceEmbedding`), from each message's subject and snippet only.
- **R-163E7371-002** MUST NOT: Send mail off the Mac to be indexed.
- **R-163E7371-003** MUST: Store embeddings in `message_embeddings` by model name, so a new model starts over.
- **R-163E7371-004** MUST NOT: Write undo records for embeddings; they are derived data, rebuilt freely.
- **R-163E7371-005** MUST: Show word matches first for a plain-word search, then the nearest conversations by meaning that are not among them, marked *Related*.
- **R-163E7371-006** MUST: Rank by cosine over the stored vectors in the core, leaving out Spam and Trash.
