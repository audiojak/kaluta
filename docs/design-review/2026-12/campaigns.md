# Campaigns

Part 4 of `docs/plans/visual-audit-2026-12.md`. A campaign is one ask
put to many people from the user's own mailbox, followed until an aim
is met. This page says what one is, what Kaluta does and refuses to do,
where it lives, and what it asks of what exists. It can be tried in
the prototype: a running campaign
([prototype/index.html#campaign/partners/answer](prototype/index.html#campaign/partners/answer)),
its daily round, and starting a new one
([#new/0](prototype/index.html#new/0)).

It is drawn from three campaigns the maintainer ran by hand (the plan
describes their shapes), from where today's app gives out on the same
jobs (pages 11 to 14 and `campaign-gaps.md`), and from what other
tools do (`references.md`).

## What a campaign is

| Part | What it holds |
|---|---|
| **Aim** | A sentence, and an outcome that can be counted: *twenty people say yes*. The outcome may happen outside mail; then the user marks it, or Kaluta proposes it from a reply |
| **People** | Found by a search, a pasted list, a label or the contacts; with those left out and why |
| **Message** | A subject and body in the user's voice, with parts filled in per person, and a kind: a new conversation with each person, or a reply on each person's own earlier message |
| **Steps** | The first message, and at most two follow-ups, each on the same conversation after a wait counted in working days from that person's last send |
| **A state for each person** | below |
| **Rules** | Things said once that hold for every draft not yet sent: *offer no call before agreement* |
| **The round** | The replies that have come in, one at a time, each with Kaluta's draft |

### A person's state

```
not sent ── left out (why)
   │
 queued ── delayed (resumes at…)
   │
  sent ──────────── bounced
   │
   ├─ away until… ─┐ (not an answer; the wait starts again on return)
   │◄──────────────┘
   ├─ no answer yet ── follow-up due ── follow-up sent ──┐
   │◄─────────────────────────────────────────────────────┘
   └─ answered ── to answer ─┬─ the outcome (agreed)
                             ├─ a question owed
                             ├─ declined
                             └─ asked to stop
```

Kaluta proposes the state from the reply; the user sees it on the
round's screen and changes it with one key. *Asked to stop* is kept
for the mailbox, not the campaign: no later campaign writes to that
person.

## What Kaluta does, and refuses

Kaluta sends as a person from their own mailbox. That decides most of
this.

**Does**

1. **Nobody gets two.** Before each send, the conversation and Sent
   are checked for this campaign's message to this person. A campaign
   stopped part-way resumes at the next person. This was the worst
   pain by hand.
2. **Stops for a person the moment they answer, by any route:** on the
   thread, under another subject, from another of their addresses.
   Checked again immediately before every follow-up.
3. **Holds a draft when something newer has arrived** on that
   conversation, and shows both, instead of sending past it.
4. **Finds bounces and automatic replies** and files them as what they
   are. *Away until the 4th* pauses that person and is never counted
   as an answer.
5. **Paces itself** under one cap for the mailbox, counted over a
   rolling day and shared with the user's ordinary mail and every
   other campaign; in a send window; evenly spaced. Over the cap, a
   send is *delayed, resumes at 9:00*, not failed. Bounces rising
   slows it and says so.
6. **Fills a per-person part only from what it knows,** and leaves the
   part out when it knows nothing. Never a guess, never a placeholder
   left showing.
7. **Counts, with their base.** *31 answered of 86.* A rate only when
   the base allows one.
8. **Keeps the state where the mail service can see it** as far as it
   can: a label per campaign on each conversation.

**Refuses**

- Tracking pixels and rewritten links. They are unreliable by their
  vendors' own account, they change the message the user wrote, and
  they are not how a person writes to a person. So no "opened", and
  no follow-up conditioned on it.
- Anything meant to get round the mail service's limits: rotating
  mailboxes, warm-up traffic.
- Sending to a list of strangers. The audience comes from the user's
  own mail and contacts or a list they bring; Kaluta does not find
  addresses.
- A follow-up nobody has read. The first of each step is reviewed as
  the first message was.

### Pacing, in numbers

The mail service publishes its limits (`references.md`, checked
2026-12-13): 500 messages in a day for a personal account, 2,000 for
an organisation's, over a rolling 24 hours, with sending blocked for
up to a day at the limit. Its bulk-sender rules start near 5,000 a day
to personal addresses, far above anything here.

Proposed defaults, which are choices and not findings: campaign mail
takes at most **a fifth of the day's limit** (100 or 400), so ordinary
mail is never the thing that gets blocked; **about one a minute**;
**weekdays, nine to five** in the user's time zone. Sixty-four people
go in a little over an hour; four hundred take four working days on a
personal account and one on an organisation's. All three are settings
of the campaign, shown in words before sending.

## Reviewing before sending

ADR 0018 says every AI-written email from the user's own accounts ends
on an editable screen before Send. A campaign of four hundred cannot
mean four hundred screens; by hand it meant four reviewed and then
"send the rest". Three ways to square it:

| | What the user sees | Risk |
|---|---|---|
| A. Every one opened | each draft, one at a time | none of the wrong kind; nobody will do it past twenty, and will stop reading by ten |
| **B. Five, then the parts** | five whole drafts, editable; then **one page of only what differs**: each person's name and their own line or paragraph, to scroll and strike or edit; Send at its foot | a whole draft unread; bounded, because everything not on that page is the text already approved |
| C. A sample only | five drafts, then Send | a per-person line nobody read |

**Recommendation: B.** It keeps the ADR's purpose (nothing the user
has not read goes out under their name) while changing its letter:
what must be read is every word that is *particular to a person*, and
the shared text once. Where the per-person part is a paragraph (the
third campaign's shape), the page is long and that is right. An edit
to any of the five can be said as a rule and applied to the rest
before they are shown.

Replies in the round are unchanged: each is opened, one at a time,
edited or not, and sent by the user. The amendment is narrow: *the
first message and the follow-up of a campaign, whose shared text has
been approved*. It is drafted in `adr-drafts/campaigns.md`.

## Where it lives

Three placements were drawn.

| | 1. A workflow on Today | 2. A place in the sidebar | **3. Both** |
|---|---|---|---|
| The daily round | a card with a count; Return starts it | a button on the campaign's page | the card and line on Today lead to the round; so does the page |
| Seeing how it is going | nowhere but the end screen | the page: figures, the lists by state | the page |
| Starting one | from the palette | *New campaign…* in the sidebar | the sidebar, the palette, and *Ask Kaluta* |
| Finding a campaign's conversations in the Inbox | not marked | a chip on the row | a chip on the row; the conversation's bar links to the campaign |
| Fits ADR 0018 | a workflow as the others | a new kind of place | the round is a workflow; the page is a mailbox-like view |

**Recommendation: 3.** A campaign is two things at different speeds: a
job done most days (the round, which is exactly a workflow: a fixed
set, one at a time, a count, an end) and a thing looked at (the page).
The first belongs with the workflows and the second with the
mailboxes. One without the other is what the hand-run campaigns were:
either a queue with no picture, or a spreadsheet with no queue.

## The screens

All in the prototype.

- **The campaign's page.** The aim; the outcome against it; sent,
  answered, bounced; answers by day; one bar of where everyone
  stands. Then the two things to do, when there are any: *4 replies
  to answer*, *52 have not answered in 5 days*. Then the people, in
  lists by state. A row is a person: name, organisation, what they
  last said, their state. Return on a person opens the conversation
  in place.
- **The round.** The whole window. The person, what they wrote,
  Kaluta's draft and why it drafted that, the state it will mark.
  Send and next; skip; tell Kaluta what to say; change the state.
  *That's the round. 4 answered · 5 of 6 agreed · 52 still to hear
  from.*
- **The follow-up.** The same review as a first message: five whole
  ones, then the parts. Anyone who answers before it goes is left
  out, and the page says how many that was.
- **Starting one**, five steps in the column: the aim; the people
  (found, and left out with reasons, each list open to look at); the
  message with its per-person parts marked; five to read; send the
  rest, with the pacing in words and the one honest line about Undo.
- **Sending.** A bar, the count, when it will finish; *paused*,
  *delayed, resumes at*, or *stopped: the mail service said …* with
  Resume. It carries on when the window is closed and the Mac is
  awake; it does not need watching.
- **On Today.** A card per running campaign; its replies counted in
  the line under the headline and in the minutes.
- **In the Inbox.** A chip on the row, and in a grouped list a
  campaign's replies fall under *Answer* and its silences under
  *Waiting on others* like anything else.

### Adopting a campaign already sent

The first thing to build, and not a screen so much as an entrance:
*Make a campaign from these* on a search of Sent. Kaluta takes the
conversations, works out each person's state from what followed, and
shows the page. It needs no sending machinery, and it would have
served all three hand-run campaigns from their second day.

## What it asks of what exists

| Existing | Used for | Change needed |
|---|---|---|
| Waiting on others (the `Waiting` label, the waiting log) | *no answer yet*, and when a follow-up is due | the log keeps one row per conversation, overwritten; a campaign needs per-person history |
| Send Later and the outbox (ADR 0022) | pacing, the send window, resuming | a queue of many with one cap; *delayed* as a state; the check against Sent |
| Ready answers and the writer | the round's drafts; the per-person line | the campaign's aim and rules in the writer's prompt |
| Snippets | a campaign's message kept for reuse | per-person parts |
| The writing guide | the voice | none |
| Contact facts (ADR 0026) | the per-person line; *asked to stop*; what campaigns a person has had | a fact kind for *do not write to about campaigns* |
| Read-only agent sessions (ADR 0007) | drafting | none: the agent drafts and proposes states, the core sends |
| Undo (ADR 0006) | *stops what has not gone* | sent mail cannot be unsent; the ADR's "exact undo" needs a stated exception |
| Triage suggestions | a campaign's replies never appear twice: in the round, not in Triage | a rule of precedence |
| Search | finding people | a result that is people, not conversations |

`campaign-gaps.md` goes through fifteen things a campaign needs with
the file and line of the nearest thing Kaluta has. Its reading: three
can be done by hand today, one conversation at a time; six are in the
core with no way in; six are missing. The pieces do not add up
because of what each is keyed by: selection, labels and waiting by
conversation, Send Later and the composition record by draft, and only
contacts by person. **The least model that joins them is a campaign
row and a membership row** (campaign, person, the conversation it
happened in, state, step), with the existing tables pointing at it.

Two of the missing are defects today, with or without campaigns:

- **A bounce reads as an answer.** A delivery failure that lands in
  the thread is a message from someone else, so it ends the wait as
  *Answered* (`crates/mail-store/src/waiting.rs:179`).
- **An answer under a new subject is not seen,** so that person keeps
  their wait and would be nudged.

Automatic replies are recognised only by a subject match used
elsewhere.

## Order to build it in

Each step is useful alone.

1. **Bounces and automatic replies** recognised in the core, and
   answers found by any route. Waiting on others improves at once.
2. **A campaign as a thing:** the label, the people and their states,
   the page; entered by adopting what was already sent.
3. **The round**, as a workflow.
4. **The follow-up** to those who have not answered, with the review.
5. **Starting one:** people, message, review, the paced send.
6. **Today's cards and the line under the headline.**

## Open

- Whether an agent mailbox may run a campaign, and under which rule
  (it sends without approval today).
- More than one account: a campaign belongs to one, as everything
  does.
- Whether the outcome can be read from another source (a form, a
  repository) or is always marked by hand or from a reply.
- Whether *asked to stop* should also be offered when someone says it
  outside a campaign.
- A shared campaign (two people answering one) is out of scope: it is
  a shared inbox, which Kaluta is not.
