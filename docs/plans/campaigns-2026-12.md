# Campaigns, December 2026

Steps C4 to C9 of the build plan
(`docs/design-review/2026-12/build-plan.md`), ADR 0027, spec §14.17.
Branch `campaigns-2026-12`, cut from `main` after stage C's first three
steps were merged.

| Step | Issue | State |
|---|---|---|
| C4 A campaign as a thing: the two tables, the label, the page | `oagc-kscm.4` | built 2026-12-30 |
| C5 The round, as a workflow | `oagc-kscm.5` | not started |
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
