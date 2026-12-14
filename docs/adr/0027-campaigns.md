---
version: 2
name: 0027-campaigns
description: A campaign is one ask to many, sent as the user and followed to an aim
metadata:
  actual:
    adr_id: bf6b8b73-002b-4c32-9b21-c4d6f979c3a8
    status: accepted
  scope:
    root: .
---

# A campaign is one ask to many, sent as the user and followed to an aim

Status: accepted
Date: 2026-12-14
Deciders: John Kennedy

## Context

- Amends: ADR 0018 lines 4 and 5 (the review rule for a campaign's first message and follow-ups; a campaign's people and states as local state); ADR 0006 line 6 (paced sends are not held for Undo Send); ADR 0022 line 5 (a delayed campaign send is not a late scheduled draft); spec §10.4, §14.6a, §14.8, §14.13 and new §14.17
- Builds on: ADR 0007 (read-only agent sessions), ADR 0018 (workflows), ADR 0022 (send later), ADR 0026 (contact facts)
- Detail: `docs/design-review/2026-12/campaigns.md`; decided 2026-12-14 after the design review of 2026-12
- The maintainer ran three campaigns by hand: an ask to about two hundred people, an invitation to a growing list with a follow-up to those who had not answered, and an offer made as replies on about sixty existing conversations.
- What went wrong was never the writing. It was not knowing what had been sent after a send stopped part-way; answers that arrived under another subject; writing again to someone who had answered; bounces found by looking; and the state being lost between days.
- Tools made for this send as a system on behalf of a company. Kaluta sends as a person from their own mailbox, under that mailbox's limits and in that person's name.

## Decision

1. MUST: Keep a campaign in the account's store as an aim, people with one state each, a message, at most two follow-up steps and rules; and mark its conversations with a label the mail service can see.
2. MUST: Check, immediately before each send, that this campaign has not already written to that person and that they have not answered by any route; a check that cannot be made is a send not made.
3. MUST: Send a campaign's mail through one queue per account under one cap counted over a rolling day and shared with the user's other mail; over the cap a send is delayed and resumes by itself.
4. MUST: Have the shared text approved on an editable screen, at least five whole drafts read, and every per-person part shown before the first message or a follow-up is sent; every reply still ends on its own editable screen (ADR 0018 line 4).
5. MUST: Fill a per-person part only from stored contact facts or the conversation itself, and leave it out when there is nothing.
6. MUST: Recognise bounces and automatic replies in the core; an automatic reply is never counted as an answer.
7. MUST: Keep *asked to stop* for the account, checked by every campaign, set only when the user confirms it.
8. MUST_NOT: Add tracking pixels, rewrite links, or condition anything on a message having been opened.
9. MUST_NOT: Rotate mailboxes, send warm-up mail, or otherwise work round the mail service's limits.
10. MUST_NOT: Find addresses; people come from the user's mail, their contacts, or a list they bring.
11. MUST: Present the daily round of replies as a workflow (ADR 0018 line 2) and a campaign's replies there and not in Triage.
12. SHOULD: Show counts with their base, and a rate only above a stated base.

## Original Consequences

- Nothing the user has not read goes out under their name, in the sense that matters: the words particular to a person are all read, and the shared words once.
- A campaign survives a quit, a stopped send and a week away.
- Undo cannot unsend; the screen says so before Send, and Undo stops what has not gone.
- Waiting on others becomes right about bounced mail whether or not campaigns are used.
- More local state than ADR 0018 allowed; the label keeps the mail service able to see what belongs to a campaign.

## Not decided

- Campaigns from agent mailboxes.
- Reading the outcome from anywhere but mail.
- The default cap; the review proposes a fifth of the day's limit.
