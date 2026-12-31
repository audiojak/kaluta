# Campaigns, December 2026

Steps C4 to C9 of the build plan
(`docs/design-review/2026-12/build-plan.md`), ADR 0027, spec §14.17.
Branch `campaigns-2026-12`, cut from `main` after stage C's first three
steps were merged.

| Step | Issue | State |
|---|---|---|
| C4 A campaign as a thing: the two tables, the label, the page | `oagc-kscm.4` | built 2026-12-30 |
| C5 The round, as a workflow | `oagc-kscm.5` | built 2026-12-30 |
| C6 The follow-up, with its review | `oagc-kscm.6` | not started |
| C7 The queue: one cap, the send window, delayed, resume | `oagc-kscm.7` | built 2026-12-30; the cap is 50 a day (maintainer, 2026-12-30) |
| C8 Starting a campaign | `oagc-kscm.8` | built 2026-12-30 |
| C9 Campaign cards on Today | `oagc-kscm.9` | built 2026-12-30 |

## C4 (2026-12-30)

What was built:

- **Store** (`crates/mail-store/migrations/0052_campaigns.sql`,
  `campaigns.rs`): `campaigns`, `campaign_members` (one row a person,
  one state each), and `asked_to_stop` for the account. `adopt` makes a
  campaign of conversations already sent; `refresh` works the states
  out again from the mail for everyone whose state the user has not
  set; `set_state` is the user's word.
- **Waiting's standing** now also says whether an automatic reply came
  back and when the newest answer and the user's last message were, so
  a campaign can tell *away* from silence and *to answer* from
  *answered*.
- **Core** (`crates/kaluta-core/src/campaigns.rs`): `campaigns`,
  `campaign`, `campaign_adopt` (runs the search itself, every page, up
  to 2,000 conversations), `campaign_set_state`, `campaign_set_aim`,
  `campaign_set_running`; the event `CampaignsChanged`. Adopting labels
  the conversations `Campaign/<name>` by the same change as any
  labelling. It sends nothing.
- **App** (`macos/Kaluta/Features/Campaigns/`): a *Campaigns* section in
  the sidebar (no campaign, no section), the page, and *Make a Campaign
  from These…* in the palette and the Message menu.
- **Demo** (`demo_campaigns.rs`): fourteen invented people asked six
  days ago and what followed (four to answer, one of them answering in
  a new conversation; five silent; one away; one bounced; one answered;
  two agreed), so the page is not empty. Archived and read: no Inbox
  count or workflow queue changes.

Checks: `scripts/gate.sh` passes; `scripts/test-macos.sh` passes (536
tests in 149 suites). The walk
`docs/design-review/2026-12/walks/16-campaign-adopt.walk` runs in light:
a search of Sent, the command from the palette, a name, the page with
fourteen people by state, a person's conversation opened in the list's
place and Esc back. Pictures in
`docs/design-review/2026-12/img/campaigns/` (the page in light and
dark; three from the walk).

The walk found one defect, fixed: the page came up empty straight after
the campaign was made, because the search being left was still set when
the page was asked for. The page is now read by the place chosen, and
the view reads it again if what it holds is another campaign's.

Read against "Reviewing a picture", light and dark, by the author only
(the page is not the mail list, the reader, the composer or Today):
the summary sat 4 points right of the title and the rows (now in line);
nothing cut; the counts each say their base.

### How a person's state is worked out

- The campaign's message in a conversation: the campaign began at the
  earliest of the conversations' last sends, and in each conversation
  it is the user's first message from then on. A search gives
  conversations and not messages, so this is a rule of thumb: right for
  a new conversation with each person and for replies sent together on
  older conversations; wrong if one of the conversations found had its
  last send long before the campaign.
- *To answer*: they answered since, by any route (in the conversation,
  as a reply from another, or from any of their addresses under the
  same subject), and the user has not written in the campaign's
  conversation since. *Answered*: the user has.
- *Bounced* and *away* are given only when the message asked one
  person: with several on one message a delivery failure cannot be put
  to one of them.

### Left, and why

- The states only the user gives (*agreed*, *a question owed*,
  *declined*, *asked to stop*, *left out*) are stored and tested but
  have no screen: they belong to the round (C5), where the reply is in
  front of the user.
- A person whose answer came in another conversation opens the
  campaign's conversation, not the one their answer is in.
- A campaign cannot yet be renamed, ended or removed from the app (the
  core can end one). Filed.
- J and K do not step between people on the page; the arrows do.
- The walk has no dark run (the walk driver is light only); dark is
  from the snapshot.

## C5 (2026-12-30)

The round: the day's replies to the running campaigns, one at a time.

What was built:

- **Store** (`migrations/0053_campaign_round.sql`, `campaigns.rs`): each
  person has `owed` (they wrote after the user last wrote to them or
  dealt with them) and `handled_at` (when a round last dealt with them
  with nothing sent). `round` lists the replies owed across the running
  campaigns, each by the conversation the reply is in; `handle` deals
  with a conversation's people or takes that back; `on_thread` says
  whose reply a conversation is. The workflow sets' table allows the new
  kind.
- **Core** (`workflows.rs`, `campaigns.rs`): the workflow kind
  `Campaign`. Its set is `round`, fixed on entry; a decision other than
  *later* deals with the person, undoing it takes that back; a resumed
  set marks what was answered meanwhile as done elsewhere. Triage's and
  Replies' sets leave out what the round holds. `campaign_reply` gives
  the round's screen its person. A campaign carries `to_answer`.
- **App** (`Features/Campaigns/CampaignRound.swift`, and the workflow
  screens): the round is the Replies screen with a line above the email
  (the campaign, the person, their state, the four state keys), its own
  decisions (*No answer needed*, *Tomorrow*) and its own end. Started
  from the page's *Answer N Replies*, the palette and the Message menu.
  The window shows it from Mail as well as from Today, and Esc goes back
  to the campaign.

Decisions made in building, for the maintainer to overturn:

- **One round for all running campaigns**, not one a campaign: a
  workflow set is kept by kind and day, and one job a day is the design.
  The card says which campaign each reply is to.
- **The keys Y, Q, D and X.** 1 to 3 already pick Kaluta's answers on
  this screen, so the states could not be numbered.
- **Giving a state deals with the reply** (the person is owed nothing
  until they write again), on the page or in the round.
- **Answering or needing no answer archives the conversation**, as
  Replies does.
- **No card on Today** until C9; the core's overview already carries
  the round's count (replies owed, and those still to hear from).

Checks: `scripts/gate.sh` passes; `scripts/test-macos.sh` passes (538
tests in 149 suites). The walk
`docs/design-review/2026-12/walks/17-campaign-round.walk` runs in
light: the page, *Answer 4 Replies*, Y, the writer opened and closed,
*No answer needed*, X and its confirmation cancelled, *Tomorrow*, Q, the
end, and the page after (one to answer, one with a question owed, three
agreed). Pictures in `docs/design-review/2026-12/img/campaigns/`
(`round-light.png`, `round-dark.png`, `round-walk-*.png`).

The walk found one defect, fixed: a person whose answer came as a new
conversation was shown the user's own message. The round now reads the
conversation the reply is in, and deals with the person by it.

Read against "Reviewing a picture", light and dark, by the author only
(a workflow's screen is not one of the four that need a fresh reader):
nothing cut, the state keys read as keys, the chosen state is the only
filled one.

### Left, and why

- **Kaluta does not propose the state.** The design has it propose one
  from the reply; that needs a read of each reply by the agent, which
  belongs with the triage job. Filed.
- **Ready answers** show only where Kaluta's triage job has already
  looked at the conversation; the round does not ask for them itself.
- The walk does not send a reply (the round's send is the Replies
  send, walked in `03-replies.walk`); the core test covers what a sent
  reply does to the person.
- On the page a person still opens the campaign's own conversation,
  not the one their reply is in.
- A reply answered outside the round in a *new* conversation stays owed
  until the round deals with it (an answer in the campaign's own
  conversation is seen).
- "The reply they last wrote" is their newest message since the
  campaign's, whatever its subject.

## C6 (2026-12-30)

`oagc-kscm.6`: the follow-up. Migration `0054_campaign_followups.sql`
(`campaign_followups`, `campaign_followup_people`, and
`campaign_members.step_at`, when the campaign last wrote to a person);
store `crates/mail-store/src/campaign_followups.rs`; core
`crates/kaluta-core/src/campaign_followups.rs`; app
`Features/Campaigns/CampaignFollowUp.swift` and
`CampaignFollowUpView.swift`.

### Decisions

- **Review option B, as the design chose**: the text, five whole drafts,
  then one page of only what differs per person with the queueing under
  it. A sheet over the campaign's page, not a column: a draft needs the
  width.
- **The rule is the store's.** `queue` refuses until the text is
  approved, five drafts (or all, when fewer go) are read and the parts
  have been shown, and nothing else moves a person to *Queued*. The app
  only shows what the store says is missing.
- **"Shown" is the last person coming into view**, not the page
  opening. The first walk's picture had the parts ticked as shown with
  the Queue button under the fold; the button is now outside the list
  and works once the list's end has been seen.
- **Per-person parts (line 5).** Kaluta fills one part: the name the
  text greets by, from the campaign's conversation or the contact, left
  out when only an address is known. The other part, a line of their
  own, is only ever the user's words. No agent writes anything here.
- **The check (line 2) is one function in the store**, run in the same
  write as its outcome: already written this step; an unfinished earlier
  try (the draft's id is kept before it is handed to the outbox, so a
  crash between the two is "cannot check", never a second send); asked
  to stop; a state the user set; anything from them since, by the same
  reading the page uses (`waiting::standing`, which sees an answer under
  the same subject in a new conversation, bounces and automatic
  replies). The core adds: mail checked in the last ten minutes, else
  nothing is sent and they stay queued.
- **Nothing sends a queued follow-up yet.** Line 3 says a campaign's
  mail goes through one paced queue; that is C7 and its cap is the
  maintainer's to set. So C6 stops at *Queued*, and
  `Core::campaign_send_next` (one person, checked, sent) is what C7's
  queue will call. It is not exported to the app. The page says
  "queued, none sent yet".
- **Five days, fixed.** The wait before a follow-up is due is a
  constant (`WAIT_DAYS`), not a setting: C8 gives a campaign its own
  steps and waits (`steps_json`), and this reads from there then.
- **A step is reviewed again for latecomers.** People who come due for
  a step after it was queued get a fresh review of that step.
- *Queued* and *Delayed* are listed with *No answer yet* on the page,
  and "of those sent to" counts people by what was sent (`sent_to`),
  not by state: the second picture of the first walk said 7 of 9.

### Checks

All on the build Mac. Walk `18-campaign-follow-up.walk` (page, the
three parts, closed and taken up again, queued), pictures in
`img/campaigns/follow-up/`; the three parts also pictured light and
dark (`campaign-follow-up-*` in the atlas list). A walk now starts on a
campaign's page with `-KalutaWalkMailbox @campaign:1` instead of a
click at a screen position, which missed on the build Mac; walk 17 was
changed the same way.

Read against "Reviewing a picture" by the author only (not one of the
four screens that need a fresh reader).

### Left, and why

- **Sending waits for C7.** Until the queue is built a queued follow-up
  goes nowhere, and a campaign with one queued cannot start another
  step for those people.
- A queued follow-up cannot be taken back from the app (only a review
  can be discarded). Belongs with the queue's page in C7.
- The whole draft is plain text; it goes as a reply with the campaign's
  message quoted under it, as any reply does.
- The second follow-up starts from the same default text as the first.

## C7 (2026-12-30)

The account's campaign queue: what C6 queued is now sent.

### Decisions

- **The cap is 50 messages in a rolling day** (the maintainer's choice,
  2026-12-30), counted from what the account actually sent in the last
  24 hours (`messages` sent by the user, any kind) plus what is on its
  way out. Nothing is kept in memory or in a counter, so it holds
  across a quit and the user's own mail counts without being told.
  Settings › General › Campaigns offers 20, 50, 100 and 200.
- **Only campaign mail is ever delayed.** The user's own mail counts
  toward the cap and is never held back by it.
- **The pace is one a minute; the window is weekdays nine to five** in
  the Mac's time zone, on by default, one switch in Settings. These are
  the review's proposals; only the cap was asked about.
- **Delayed, not failed.** Over the cap or outside the window the people
  waiting show as *Delayed* and the page says until when ("Resumes
  tomorrow at 09:00"). The cap's time is when the oldest counted message
  becomes a day old. They go back to *Queued* and go on by themselves.
- **The app drives it, the core decides.** `campaign_queue_tick` sends at
  most one message an account and says when to call again; the app calls
  it at launch, on waking, after queueing, when a setting changes, and on
  a timer while anyone waits (never longer than a quarter of an hour, in
  case the clock moved). It runs only while Kaluta is running and the Mac
  is awake, as Send Later does.
- **Stale mail waits.** When mail has not been checked in ten minutes the
  queue says so and sends nothing (the check before a send could not be
  made), and looks again in a minute.
- **Undo stops what has not gone** (ADR 0006 line 6 as amended): ⌘Z after
  queueing, the page's *Stop the N Not Yet Sent*, and the command and
  menu item *Stop the Follow-Up Not Yet Sent* all take those not yet
  written to out of the queue; what went stays sent. Redo does not queue
  again: that needs a new review (ADR 0027 line 4), and the page says so.
  Those stopped are silent again and can be followed up after a review.
- **The screen says so before queueing:** the review's last part carries
  the pacing in words and "They are not held for Undo Send; Undo stops
  those not yet sent."
- An ended campaign's queue does not run.

### Checks

Core tests against the demo's fake mail service: one a turn and a minute
apart; the user's own mail counts; over the cap the rest are delayed
with a time; still held after the core is dropped and opened again;
resumes by itself when there is room; stopping takes back only the
unsent; an ended campaign sends nothing. Store tests for the window
(time zones, weekends) and the turn.

Walk `19-campaign-queue.walk` (a cap of one: delayed, then stopped) and
walk 18 again (its last picture now shows the first one sent), with
`-KalutaCampaignWindow NO` so the hour of the run does not matter.

Both walks ran on the build Mac and their pictures were read
(`img/campaigns/queue/`, `img/campaigns/follow-up/`). Found and fixed:
"at most 1 messages" at a cap of one. The pictures are light only: the
walk driver has no dark mode, and the queue's states are reached only by
a walk. Its lines use the page's existing roles and no new colour.

### Left, and why

- No slowing when bounces rise, and no "stopped: the mail service said"
  state with Resume: the design names both; neither is in this step's
  acceptance. A send the service refuses marks that person *Delayed* and
  the draft stays (C6), with nothing yet to try it again.
- The first message of a new campaign does not go through the queue yet:
  starting one in Kaluta is C8.
- No progress bar or finish time on the page, only the line in words.
- The pace and the window's hours are not settings.

## C8 (2026-12-30)

`oagc-kscm.8`: starting a campaign in Kaluta. Migration
`0055_campaign_start.sql` (a follow-up row may be step 0 and has a
subject; a member keeps the sent message's own id and whether its
conversation is labelled).

### Decisions

- **The first message is step 0 of the follow-up machinery.** The
  review (text, five drafts, each part), the queue, the cap, stop, undo
  and the page's progress line are C6's and C7's, not a second copy. A
  started campaign is an ordinary running campaign whose people are
  *Not sent* until the queue writes to them.
- **Five steps in one sheet:** the aim (asked when the campaign is
  made, shown as done), the people, the text, whole drafts, each
  person's part. The design review's fifth step, "send the rest", is
  the last part's button with the pacing in words above it.
- **People come from the user:** a pasted list, a search of their mail,
  their contacts. Nothing looks an address up. Those not added are
  listed with why; someone who asked to stop is never added, and is
  kept on the page as left out so the reason can be seen.
- **Kind `new` only.** Each person gets a new conversation to them
  alone. A campaign that begins as replies on conversations already
  under way is left: adopting one already sent covers the common case.
- **The check before a first send** is that this campaign has not
  written to the person (its record, then the Sent mail by the message's
  own id) and that they have not asked to stop or been set aside.
  Having answered cannot apply before anything is sent.
- **The label is made at queueing and applied later.** A new
  conversation has no id at the mail service until it is sent and seen
  again, so the member keeps the message's own id; the next refresh
  finds the service's copy by it and the label goes on then
  (`campaign_label_pending`, on each queue turn and page load).
- **What is written is kept** when the sheet is closed or the user goes
  back to the people; only *Approve the Text* marks it approved.
- **One thing leads on the page:** on a campaign not sent yet, *Go On
  with This Campaign…* is the prominent button and the round's is plain.
- The stop command is now *Stop the Campaign Mail Not Yet Sent* (it
  stops first messages too).
- Demo: "Spring workshop", begun six days ago, seven people not sent
  (one with no name known), one left out who asked to stop, its message
  written.

### Checks

- Store and core tests, among them a campaign started end to end
  against the fakes with nothing sent before its review, and the list
  reader on mixed lines.
- Walk `20-campaign-start` (New Campaign from the palette; people from
  a list, the contacts and the mail; the subject; closed and taken up
  again with the subject kept) and `21-campaign-first-message` (the
  demo's campaign: text approved, five drafts read, Queue off until the
  last person is scrolled to, one left out, queued, the first sent),
  run on the build Mac; pictures in `img/campaigns/start/` and
  `img/campaigns/first-message/`, read. Light only: walks have no dark.
- Found by the pictures and fixed: adding the first person moved the
  sheet on to the text; the subject field did not take the keys; what
  was typed was lost on Close; people not yet written to showed a line
  of old mail as if said in the campaign; the scroller covered *Leave
  out*.

### Left

- Reply-kind campaigns started in Kaluta; adding people once the first
  message has gone; entrances from the sidebar and Ask Kaluta; renaming,
  ending and removing a campaign.

## C9 (2026-12-30)

What was built: a *Campaigns* section on Today, a card for each running
campaign, the replies waiting counted in the headline and said in a
line under it. Spec §14.17, "Built (2026-12-30, step C9)".

### Decisions

- **The round has no job card of its own.** Its campaigns have theirs;
  the line under the headline starts it. It is *Next* only when no
  other job has anything, so the page never says "all caught up" over
  replies owed. The design review's "offered as Next when it is the
  oldest thing owed" needs the ages of the other jobs' oldest items,
  which the overview does not carry: left.
- **Figures are counts with their base in words** ("5 follow-up due, of
  14 sent to"), not "5 of 14" as the figure: a campaign is usually
  under twenty people, and nothing on the card should read as a rate
  (ADR 0029 line 6, ADR 0027 line 12).
- **The middle figure is the follow-up when one is due**, else those
  silent. The core gives each campaign the number a follow-up could go
  to now (`follow_up_due`), none while one is under review.
- **A figure opens the page at its list** and chooses the first person
  there; the name and outcome open the page at its top.
- **The lines under the headline are reached on their own** by
  VoiceOver and the walk driver; the date, headline and meeting brief
  are still read as one.
- No stored data changed, so the demo needed none: its "Design
  partners" has all three figures and "Spring workshop" is not sent.

### Checks

- Core tests: the round's minutes are in the day's, and the demo's
  campaigns say what is due. App tests: the cards' words and figures,
  the line, and *Next* with and without other jobs.
- Walk `22-campaign-cards` on the build Mac; pictures in
  `img/campaigns/cards/`, read. Light only: walks have no dark.

### Left

- The round as *Next* by age; a card for a campaign that ended today.
