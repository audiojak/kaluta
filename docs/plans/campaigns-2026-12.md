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
| C7 The queue: one cap, the send window, delayed, resume | `oagc-kscm.7` | not started; the default cap is the maintainer's to decide |
| C8 Starting a campaign | `oagc-kscm.8` | not started |
| C9 Campaign cards on Today | `oagc-kscm.9` | not started |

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
