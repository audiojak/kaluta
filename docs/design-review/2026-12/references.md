# What others do — 2026-12-13

This page records how existing products handle the three things the
audit is designing: campaigns sent from a person's own mailbox, a
dashboard of figures over time, and a mail window with a sidebar and
one column.

Method and limits. Everything here comes from public documentation
(help centres, product pages, published guidelines) read on
2026-12-13. Nothing was installed or run. Documentation can trail the
product, and in three cases two pages from the same vendor disagreed;
those are noted. Anything not confirmed in a vendor's own page is
marked "unverified". Each product is named by the pattern it stands
for, with a short tag so a claim can be traced:

- [MM-a] a mail-merge add-on that sends from the user's own mailbox
  (the long-established one, driven from the compose window).
- [MM-b] a second mail-merge add-on, driven from a sheet.
- [SEQ-a] an outreach sequencer; [SEQ-b] a sales sequencer with its
  own contact database; [SEQ-c] the sequencer inside a CRM suite.
- [CRM] a CRM whose pipeline stages are moved by mail, with a
  sequencer for warm contacts.
- [BRD] a broadcast tool's send report.
- [INB-a] a shared inbox; [INB-b] a collaborative mail client;
  [DESK] a support desk.
- [TRK] a tracker's insight charts; [PAY] a payments dashboard;
  [CAL] a contribution calendar; [SCR] a screen-time report.
- [KBD] a keyboard-first client; [STR] a client that files mail into
  named streams; [DBV] a client built on database views; [AIF] an
  AI-first client.

## Campaigns

Kaluta sends as a person, to tens or a few hundred people, and the
user decides. Most of the tools below are built for cold outreach at
volume; the useful parts are the mechanics, not the posture.

### Audience

- [MM-a] builds a list from a sheet or from the mailbox, and treats
  any earlier campaign as a suppression list computed when the new
  one runs. It also suppresses by days since last mail, keeps an
  account-wide stop list, and offers a duplicate filter for
  overlapping lists.
- [CRM] enrols from a list, a record or a workflow, up to 1,000 at
  once; a person with several addresses uses the primary unless
  another is chosen; anyone who asked to stop cannot be enrolled.
- [SEQ-a] puts imported people in a "to launch" review state where
  each can be launched or skipped; skipped people stay on record.
- [SEQ-b] refuses to send to an address that has bounced before.

Take: audience from a saved search, a pasted sheet, or a hand-picked
set; one row per person, not per address; earlier campaigns usable as
exclusions; a visible "skipped, and why" state; automatic exclusion
of known bounces and of anyone who asked to stop.

Refuse: bought or scraped lists, enrichment services, and any
audience source that sends recipients' details off the machine.

### Writing

- Merge fields with a fallback are universal: [MM-b] and [SEQ-a]
  both use a "field, bar, default" form. [MM-b] replaces a missing
  value with nothing and flags it with a warning mark in preview;
  [SEQ-a] tells authors always to supply a fallback.
- [CRM] offers per-recipient AI text that draws on the record and the
  surrounding mail, and uses the fallback when a field is empty at
  send time.
- [SEQ-a] allows conditional blocks in a template language, with
  several documented ways for the syntax to fail.

Take: one template plus named fields, with a per-person line the
assistant drafts from the user's own history with that person, and a
hard rule that an empty field blocks the send for that person rather
than leaving a gap.

Refuse: a template language. If text must differ by person, the
assistant writes that person's version and the user reads it.

### Review before sending

- [MM-b] steps through recipients with the arrow keys, showing each
  merged message, and sends a test to the user's own address.
- [CRM] previews any recipient with their data filled in; no test
  send is documented.
- [SEQ-a] holds every person in "to launch" until reviewed.
- [SEQ-c] lists scheduled messages so one can be edited or the person
  removed before it goes.

Take: arrow-key preview through every recipient, a test send to
self, and a queue of what is scheduled with the next send time. For
AI-written lines, approve a sample first and then the rest in bulk,
with any low-confidence line held for reading.

Refuse: sending anything the user could not have read. No
"generate at send time" text.

### Pacing and limits

- [MM-a] splits a large send across days to stay under the mailbox
  quota, estimates the quota from recent sending, offers a per-day
  cap (down to one) and a pause of some seconds between messages.
  When the service rejects for quota it pauses and retries; its pages
  disagree on whether the retry is after one hour or four.
- [MM-b] reschedules the excess 24 hours later and retries a failed
  message up to five times before marking it failed.
- [SEQ-a] counts limits over a rolling 24 hours, spreads first
  messages evenly through a send window ("reach a new person every N
  minutes"), shares one cap across all campaigns, and slows down when
  bounces rise. Its own pages recommend different caps (from 25–30 up
  to 100 a day per mailbox).
- [SEQ-b] has daily and hourly caps and a delay between messages; one
  version of its page gives defaults of 50 a day, 6 an hour and 600
  seconds; a newer one recommends 50–100, 10–20 and 60–300.
  Over-limit mail shows as "scheduled, delayed" and resumes itself.
- [SEQ-c] sends at most three a minute on bulk enrolment and applies
  its cap to a rolling 24 hours. [CRM] has a send window with time
  zone and a business-days switch (holidays not excluded).

Take: one cap per mailbox shared by all campaigns and counted over a
rolling 24 hours, including the user's ordinary mail; a send window;
even spacing; a "delayed, resumes at" state instead of an error; and
automatic slow-down when bounces appear.

Refuse: any feature whose purpose is to get round the mail service's
limits (rotating mailboxes, warm-up traffic).

### Threads

- Follow-ups go as replies in the same thread by default in [MM-a],
  [MM-b] and [CRM]; [CRM] then fixes later subjects to "RE:" plus the
  first. [SEQ-c] lets each step start a new thread or reply.
- [SEQ-b] will not send a "reply to previous thread" step if the
  earlier message is gone.
- None of the pages read describes starting a campaign as a reply on
  an existing conversation with the person (unverified as absent).

Take: follow-ups in the same thread, always. As a mail client Kaluta
can do what these tools do not: when the user already has a live
thread with someone, offer to send the ask there.

Refuse: new-thread follow-ups with a fresh subject, which read as a
second cold approach.

### Stop-on-reply and follow-up steps

- Stop-on-reply is the default everywhere and cannot be removed in
  [CRM]. [SEQ-a] offers continue, pause or end per reply.
- [SEQ-c] also stops when the person writes from another address or
  an alias, or mails outside the thread, and can stop everyone at the
  same company; [MM-a] has the same company-wide stop by domain.
- [CRM] and [SEQ-c] stop when a meeting is booked.
- [MM-b] suggests three steps and fewer than seven; [SEQ-c] counts
  waits in business days, up to 90; [CRM] needs at least a day.
- [MM-a] can measure waits from the campaign start or strictly from
  each person's last send, and can skip non-sending days.
- [CRM] processes exits "within a few minutes, not instantly".

Take: stop on any reply from the person by any route, checked again
immediately before each follow-up is sent; waits in working days
counted from that person's last send; a small number of steps; an
optional stop for everyone at the same organisation.

Refuse: follow-ups conditioned on opens or clicks, which need
tracking.

### Reply detection and classification

- Out-of-office: [SEQ-b] pauses the person and resumes on the stated
  return date (it reads month-first dates only). [CRM] pauses until
  the day after return if the reply is in English and the date is
  under 60 days away; otherwise it counts as a real reply. [SEQ-c]
  mostly ignores auto-replies, with one cross-provider exception.
  [MM-a] notes that auto-replies often arrive outside the thread and
  that a misread auto-reply wrongly stops follow-ups.
- Sentiment: [MM-a] scores replies positive, negative or neutral;
  [SEQ-b] filters by labels such as "willing to meet"; [SEQ-a] has
  the user mark "interested" or "not interested" by hand.
- [MM-b] cannot detect replies when sending from an alias.

Take: the assistant classifies each reply as answered, declined,
question, away until a date, asked to stop, or bounce, shows its
reason, and the user can correct it in one keystroke. "Away" pauses
and resumes; it never counts as an answer.

Refuse: sentiment scores. A campaign has an aim; the classes should
be about the aim.

### Bounces

- [SEQ-a]: one bounce ends mail to that person. [SEQ-b] and [CRM]
  remove or suppress the address for good. [MM-a] separates bounces,
  temporary delays, policy blocks and over-quota rejections, and only
  the first suppresses future sends.
- [SEQ-a] distinguishes "bounced" (rejected) from "failed" (never
  sent), and warns that "sent" is not "delivered".

Take: the four-way split (bad address, temporary, blocked,
over-quota) and the sent/failed/bounced distinction. A bad address
goes on a local list and is offered for correction.

Refuse: treating a temporary delay as a dead address.

### Asking to stop

- [CRM] requires an opt-out link in every sequence message and blocks
  that person for all sequences by that sender. [MM-a] keeps a stop
  list and can share it across accounts.
- No tool read documents detecting a plain "please stop" reply as an
  opt-out without a link (unverified as absent).

Take: a per-mailbox "do not contact" list that every campaign checks,
fed by replies the assistant reads as a request to stop, with the
user confirming. A plain sentence in the message inviting a reply to
opt out.

Refuse: a tracked opt-out link. It needs a hosted endpoint and link
rewriting, which a local client should not add. See the bulk-sender
section for when a one-click header would become mandatory.

### Per-person state and boards

- [SEQ-a] has the fullest vocabulary: to launch, skipped, paused,
  ready, in progress, sent, replied, bounced, failed, completed,
  interested, not interested, unsubscribed. It warns that "completed"
  does not mean success.
- [CRM] shows three counts (enrolled, active, exited) and, per
  person, who enrolled them, steps done with dates, the current step,
  replies, auto-replies and whether exit criteria were met. People
  can be paused, resumed or exited one at a time only.

Take: a short state set in two layers. Delivery: queued, sent,
waiting, followed up, paused, failed, bounced. Outcome: answered yes,
answered no, question open, asked to stop, no answer. Show the
per-person history as [CRM] does. A board grouped by outcome is the
natural view; allow bulk pause and resume.

Refuse: stage names borrowed from sales.

### Reporting

- [BRD] offers a switch between counts and percentages, states the
  base of every rate on hover, separates sent from delivered, splits
  opens into human and machine, and has a per-message table with up
  to five chosen figures. Default range is 30 days, daily.
- [SEQ-a] calls opens "a partial signal" because tracking is blocked.
- [STR] blocks tracking pixels for its users as a headline feature.

Take: counts first, with the denominator always shown ("41 of 120
answered"); a funnel of sent, delivered (not bounced), replied,
aim met; replies per day since launch; time to first reply. Rates
only when the base is large enough to mean something.

Refuse: open and click figures. The vendors themselves call them
unreliable, a mail client on the other side strips them, and both
require pixels and link rewriting.

## Replies at volume

- States. [DESK] has three (active, pending, closed) and no custom
  ones; a reply from the other side reopens. [INB-a] uses open,
  waiting and resolved, and an incoming reply cancels a snooze.
- Owners. [INB-b] assigns to a person or team from the top of the
  conversation with a single shortcut.
- Saved replies. [INB-b] inserts one by typing a trigger character
  and searching, with variables. Its rules can have an AI draft a
  reply using the saved replies as reference; it warns that the
  "send without review" action should be used with care.
- AI drafts. [DESK] drafts from past conversations and help articles,
  left in draft state for a person to send.
- Collision. [DESK] shows who is viewing or replying and, more
  usefully, holds a reply at send time if a newer message arrived
  that the sender has not seen; the held reply can be sent as is,
  edited or discarded. [INB-a] shows a "replying" indicator and
  shares drafts live.
- Bulk actions: not confirmed in the pages read (unverified).

What transfers to one person with an AI drafting:

- Three states are enough: needs me, waiting on them, done. A reply
  from them always returns the thread to "needs me".
- Saved replies become the answers the user has already given in
  this campaign; the assistant should reuse them and say so.
- The collision that matters is between the user and the assistant,
  and between a draft and newer mail. Hold any draft or scheduled
  follow-up when a newer message has arrived on the thread.
- A queue worked top to bottom with the draft beside each message,
  as [STR] does for its "reply later" pile, suits a daily pass.

## Figures over time

- [PAY]: a home page of chosen charts, each over a date range with a
  time unit and a comparison range. Short ranges show hours or days,
  long ones weeks or months. The page says the charts are estimates
  and points to reports for exact figures. How the change figure is
  drawn is not described (unverified).
- [SCR]: one bar per day for a week, coloured by the top three
  categories with the rest grey; day and week views with arrows to
  move back. A week-against-last-week comparison and a daily average
  are reported second-hand only (unverified).
- [CAL]: one square per day for the past year; clicking a square
  shows that day; a range of up to a month can be selected. The rule
  for shading levels is not in the pages read (unverified).
- [TRK]: a measure, a slice (the x-axis grouping) and an optional
  segment (colour). Counts are bars; durations are scatterplots with
  one dot per item and marks at the 25th, 50th, 75th and 95th
  percentiles. Clicking a bar filters the list to those items;
  clicking a dot opens the item. Cumulative charts are the only ones
  that use history; the rest describe what is in view now.

Rules of thumb (the audit's inference from the above, not vendor
claims):

- With small numbers show the count and its base, not a rate.
- For durations with few items show each item as a dot and the
  median; never an average alone.
- Compare like with like: this week to date against last week to the
  same weekday.
- A sparse day is an empty mark, not a zero bar; a heat map handles
  sparse days better than a line.
- Every figure should open the list of things it counts. That is what
  [TRK] and [CAL] do, and it is the difference between a figure that
  changes behaviour and one that decorates.
- Label estimates as estimates, as [PAY] does.

Candidate figures for a mail dashboard:

- Waiting on me now, with the oldest item's age: one figure with a
  seven-day trend, opening the list ([PAY]).
- Time to first reply to people who matter: dots with a median, by
  week ([TRK]).
- Mail handled per day: a year of squares ([CAL]).
- Received against cleared, this week and last: paired daily bars
  ([SCR]).
- What the assistant did (drafted, accepted unchanged, edited,
  discarded): bars sliced by kind ([TRK]).
- Campaign progress: counts with base and replies per day ([BRD]).

## Mail without three columns

- Opening and returning. [AIF] opens a thread in the list's place
  with Enter or the right arrow, and returns with Esc or the left
  arrow. [KBD]'s shortcut page could not be fetched, so its keys are
  unverified here.
- Next and previous without returning. [AIF] has "done and next" and
  "done and previous" keys that archive the open thread and open its
  neighbour, crossing group boundaries; marking done from the list
  moves the selection on. It documents no plain next or previous
  that leaves the thread untouched (unverified as absent).
- Keeping one's place. [STR] splits its main list into "new for you"
  above and "previously seen" below; new mail on a seen thread moves
  it back up. Nothing is archived; seen mail simply sinks.
- Groups. [KBD] splits the inbox into tabs: "important" (people and
  high-priority) and "other" (lists and automated mail) by default,
  with library splits such as team, VIP and calendar, and custom ones.
  Each shows a count, hidden at zero and above 999. A thread may be
  shown in two splits by option. The vendor advises no more than
  seven. Turning a split off returns its mail to the main list.
  [AIF] defines splits by search, importance or built-in category,
  and its most-used setting hides empty splits; it also bundles
  related threads into one row for bulk action and can hold a bundle
  until a set time. [STR] routes by sender, decided once at a
  first-contact screen, into three streams. [DBV] had views defined
  by a plain-language description, grouped by date, sender or domain,
  priority, label or unread.
- The assistant. [AIF] opens it with a shortcut as a side panel, and
  it can be asked about a multi-selection, for example to summarise a
  whole split. [DBV]'s maker withdrew its inbox on 2026-09-22, saying
  more than half its users managed mail through agents without
  opening it.
- What replaces the sidebar. [KBD] leans on a command palette for
  every action; [STR] uses number keys to jump between streams and
  piles pinned to the bottom of the screen for "reply later" and "set
  aside"; [AIF] has a toggle for the sidebar.
- Documented trade-offs. [KBD]: no custom shortcuts; the default
  split depends on a setting in the mail service being on. [STR]:
  with no archive, the seen list grows without end. [DBV]: label
  groups cannot nest, and unlabelled mail cannot be grouped by label.
  [AIF]: "done and next" can jump into a different group, which may
  surprise.

For Kaluta: open in place and return with Esc to the same row and
scroll position; give plain next and previous inside a conversation
as well as "done and next"; make groups by what is needed, few in
number, with counts and empty groups hidden; keep grouping optional
and reversible.

## Sending through the user's own mailbox

Checked 2026-12-13 against the mail service's own help pages
("Gmail sending limits" for personal accounts, "Gmail sending limits
in Google Workspace", "Email sender guidelines" and its FAQ). The
service says limits can change without notice.

Personal Gmail account:

- Sending is paused when a single message has more than 500
  recipients or more than 500 messages are sent in a day.
- The pause lasts 1 to 24 hours.
- Whether "a day" is rolling for personal accounts, and whether mail
  sent through the API counts differently, is unverified.

Workspace account:

- 2,000 messages a day per user; 500 on a trial account.
- 10,000 total recipients a day; 3,000 external recipients a day;
  3,000 unique recipients a day, of which 2,000 external (500
  external on trial).
- 2,000 recipients per message, at most 500 external; 500 per
  message through the API; 100 per message over SMTP for POP or IMAP
  users.
- The service's built-in mail merge: 1,500 a day.
- "Limits per day are applied over a rolling 24-hour period, not a
  set time of day." At the limit the user cannot send for up to 24
  hours but still receives mail.

Sender rules:

- All senders to personal Gmail accounts must authenticate with SPF
  or DKIM, have valid forward and reverse DNS, use TLS, format mail
  to the standard, not impersonate the service's own From addresses,
  and keep the reported spam rate under 0.3% (aim: under 0.1%).
- A bulk sender is one that sends "close to 5,000 or more" messages
  to personal Gmail accounts within 24 hours, counted across the
  same primary domain. Once met, the status is permanent.
- The rules do not cover mail sent to Workspace accounts, but do
  cover mail sent from a Workspace account to personal accounts.
- Bulk senders must also have DMARC with alignment and, for marketing
  and subscribed messages only, one-click unsubscribe: the two list
  headers with a single HTTPS address, plus a visible link in the
  body, honoured within 48 hours.

What follows for Kaluta:

- A campaign of a few hundred from one person is far below the bulk
  threshold, so one-click unsubscribe is not required of the user.
  Note the count is per domain: a user at a company that sends
  marketing mail from the same domain is inside a bulk sender, though
  the one-click rule still covers marketing and subscribed mail, not
  a personal ask.
- The binding limit is the daily cap, and it is shared with the
  user's ordinary mail. A 300-person ask with one follow-up on a
  personal account cannot go in one day. Kaluta should plan sends
  against the rolling window and leave headroom; the size of that
  headroom is a design choice, not a verified number.
- The spam-rate rule applies to everyone. Few recipients means one or
  two reports move the rate, which is the strongest argument for
  small batches, real relationships and an easy way to say stop.

## The ten ideas most worth taking

1. Hold any draft or follow-up when newer mail has arrived on the
   thread, and show it for a decision — [DESK] collision handling.
2. Stop on a reply by any route (other address, alias, outside the
   thread), rechecked just before each send — [SEQ-c].
3. "Away until" pauses and resumes; it is never an answer —
   [SEQ-b], [CRM].
4. One cap per mailbox over a rolling 24 hours, shared by all
   campaigns, with a "delayed, resumes at" state — [SEQ-a], [SEQ-b].
5. Arrow-key preview of every recipient, missing fields flagged,
   test send to self — [MM-b].
6. Counts with their base, and a switch to rates only when the base
   allows; every rate states its denominator — [BRD].
7. Every figure opens the list it counts — [TRK], [CAL].
8. Open in place, Esc returns, and "done and next" moves on without
   returning — [AIF].
9. Few groups defined by what is needed, with counts and empty
   groups hidden — [KBD], [AIF].
10. Earlier campaigns as exclusion lists, and a per-mailbox "do not
    contact" list every send checks — [MM-a], [CRM].
