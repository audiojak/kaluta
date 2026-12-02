---
version: 2
name: 0023-search-by-meaning
description: Search by meaning with Apple's on-device sentence model
metadata:
  actual:
    adr_id: 163e7371-cf26-462d-8823-8bfcd5eead1c
    status: accepted
  scope:
    root: .
    paths:
      - crates/kaluta-core/src/embeddings.rs
      - crates/mail-store/src/embeddings.rs
      - macos/Kaluta/Features/Search/**
---

# Search by meaning with Apple's on-device sentence model

Status: accepted
Date: 2026-11-18
Deciders: John Kennedy

## Context

- Spec: §14.3 amendment 2026-11-18
- Search finds words. The user often remembers what an email was about, not its words ("the thing about the office move"). Kaluta has no server, and mail must not leave the Mac to be indexed.

## Decision

1. MUST: Compute message embeddings in the app with the on-device sentence model (`NLEmbedding.sentenceEmbedding`), from each message's subject and snippet only.
2. MUST_NOT: Send mail off the Mac to be indexed.
3. MUST: Store embeddings in `message_embeddings` by model name, so a new model starts over.
4. MUST_NOT: Write undo records for embeddings; they are derived data, rebuilt freely.
5. MUST: Show word matches first for a plain-word search, then the nearest conversations by meaning that are not among them, marked *Related*.
6. MUST: Rank by cosine over the stored vectors in the core, leaving out Spam and Trash.

## Original Decision

1. Each message's subject and snippet becomes a vector from Apple's
   on-device English sentence model (`NLEmbedding.sentenceEmbedding`),
   computed by the app in the background, newest mail first, in batches
   with pauses, while Kaluta runs. The core keeps them in
   `message_embeddings` (migration 0044) by model name, so a new model
   starts over. They are derived data: no undo record, rebuilt freely.
2. A search with plain words (no operators) shows its word matches first;
   once all of them are shown, the conversations nearest the query's
   meaning that are not among them follow, marked *Related*. The core
   ranks by cosine over every stored vector (brute force, in Rust) and
   keeps each conversation's nearest message; Spam and Trash are left out
   as search leaves them out.
3. The plan named `NLContextualEmbedding`. The sentence model is used
   instead: it gives one vector per text with no pooling, is on every
   supported Mac without a download, and is enough for subject and
   snippet. A better model can replace it under a new model name.

## Original Consequences

- Nothing about the mail leaves the Mac.
- Only English is understood well; other languages fall back to words.
- Only subject and snippet are read, not whole bodies or attachments.
- The agent's `mail_search` does not search by meaning yet: the core
  cannot compute a query's vector, only the app can.
- A Mac without the English model indexes nothing and search is as
  before.
