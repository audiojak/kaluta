---
version: 2
name: cross-cutting-campaign-is-one-ask-many-bf6b
description: A campaign is one ask to many, sent as the user and followed to an aim
metadata:
  actual:
    adr_id: bf6b8b73-002b-4c32-9b21-c4d6f979c3a8
    status: accepted
    source:
      origin: local
      path: docs/adr/0027-campaigns.md
      digest: sha256:dce41d71e58753b1e6ed7b29f2ff8563d5fda26a350b6704ae5d5fd7ed6ca178
  scope:
    root: .
---

# A campaign is one ask to many, sent as the user and followed to an aim

Scope: applies to the whole repository.

### Rules

- **R-BF6B8B73-001** MUST: Keep a campaign in the account's store as an aim, people with one state each, a message, at most two follow-up steps and rules; and mark its conversations with a label the mail service can see.
- **R-BF6B8B73-002** MUST: Check, immediately before each send, that this campaign has not already written to that person and that they have not answered by any route; a check that cannot be made is a send not made.
- **R-BF6B8B73-003** MUST: Send a campaign's mail through one queue per account under one cap counted over a rolling day and shared with the user's other mail; over the cap a send is delayed and resumes by itself.
- **R-BF6B8B73-004** MUST: Have the shared text approved on an editable screen, at least five whole drafts read, and every per-person part shown before the first message or a follow-up is sent; every reply still ends on its own editable screen (ADR 0018 line 4).
- **R-BF6B8B73-005** MUST: Fill a per-person part only from stored contact facts or the conversation itself, and leave it out when there is nothing.
- **R-BF6B8B73-006** MUST: Recognise bounces and automatic replies in the core; an automatic reply is never counted as an answer.
- **R-BF6B8B73-007** MUST: Keep *asked to stop* for the account, checked by every campaign, set only when the user confirms it.
- **R-BF6B8B73-008** MUST NOT: Add tracking pixels, rewrite links, or condition anything on a message having been opened.
- **R-BF6B8B73-009** MUST NOT: Rotate mailboxes, send warm-up mail, or otherwise work round the mail service's limits.
- **R-BF6B8B73-010** MUST NOT: Find addresses; people come from the user's mail, their contacts, or a list they bring.
- **R-BF6B8B73-011** MUST: Present the daily round of replies as a workflow (ADR 0018 line 2) and a campaign's replies there and not in Triage.
- **R-BF6B8B73-012** SHOULD: Show counts with their base, and a rate only above a stated base.
