# Overnight 2027-01-02: the remaining issues

Asked for on 2027-01-02: work through every issue that is ready, on
branch `overnight-2027-01-02` (cut from `main` at `dc5b28b`), pushing
after each closed issue and never to `main`. Checks run on the build
Mac (`scripts/remote-gate.sh`, `scripts/remote-shots.sh`); every test
is against the fakes and the demo account.

## Order

1. P1 bugs: `oagc-7cen` (the app ended on switching to an agent
   mailbox), `oagc-8ssu` (what is left of the sign-in notice).
2. Campaigns: `oagc-kscm.10` (rename, end, remove), `oagc-kscm.11`
   (Kaluta proposes a reply's state).
3. P2 bugs: `oagc-1310`, `oagc-kxzi`, `oagc-pvvo`, `oagc-qka0`,
   `oagc-mixp`, `oagc-n3m3.2`, `oagc-9jef`.
4. Contacts: `oagc-7cgk.8`, `.15`, then `.9`, `.10`, `.17`, `.11`.
5. P3: `oagc-emif` and `oagc-59o9` (one flaky test, filed twice),
   `oagc-gcca`, `oagc-hthv`, `oagc-2x9g`, `oagc-nq0b`, `oagc-bvf2`,
   `oagc-k6o8.23`, `oagc-n3m3.4`, `oagc-0y3a.16`, `.11`, `.13`, `.14`,
   `oagc-kscm.15`, `.14`, `.13`, `.12`, `oagc-gmn7.9`.

## Not built tonight, and why

- `oagc-qtt`, and `oagc-0c8` and `oagc-7la` behind it: the release
  pipeline needs the maintainer's Developer ID certificate and notary
  profile.
- `oagc-uys.7`, and `oagc-zq3.1` behind it: needs an App ID and a
  provisioning profile from the maintainer first.
- `oagc-gmn7.8`: who runs a hosted rules server, and where, is not
  decided.
- `oagc-n3m3.3`: a question for the maintainer, not a task.
- `oagc-m2aw`, `oagc-sadi`, `oagc-vyfp`: each was left in stage A as
  "needs a design before code". A design is the maintainer's to
  accept; if time is left, a proposal is written here and nothing is
  built.

## Log

Each issue gets an entry here when it is closed or set down: what was
done, what was checked, what is left.

### The build Mac's screen was locked

`scripts/remote-shots.sh walk` stopped with "the screen is locked", so
no walk and no picture could be taken tonight. Everything below is
checked by tests (the gate and the app tests on the build Mac); what
changes how a page looks says so, and its picture is still owed.

### `oagc-qka0`: Forward carries the attachments (closed)

`Core::forward_draft` now builds the draft with
`forward_draft_with_attachments`, as a forwarding rule does, so the
composer's Forward, its keys and an agent's `mail.forward` all carry the
original's files. A file that cannot be fetched is an error. Test:
`a_forward_from_the_composer_carries_the_originals_files`.

### `oagc-emif`, `oagc-59o9`, `oagc-gcca`: flaky core tests (closed)

Both tests raced the core's own scheduler, which starts looking once
the guide is learned: it could purge, or start the day's review, on
half of what the test was setting up. Each test now records that the
scheduler has just looked before `learned`. No sleeps, no retries.

### RUSTSEC-2026-0756 (no issue; found by the gate)

`cargo deny` failed on an advisory published since the last run:
ammonia 4.2.7 panics on a `style` attribute nested past the CSS
parser's limit, and Kaluta filters style properties on every message.
Updated to 4.2.9; a case in `crates/mail-mime/tests/sanitize.rs` panics
on the old release. The build installed on 2026-12-30 has the old
release.

### `oagc-k6o8.23`: Review mode's teach mode removed

`ReviewMode.teach`, its queue, `teachSelection`, `reviewAdvance`, the
grouped list and two tests of them are gone. The routine proposal's
detail view and decision stay: the Teach Kaluta workflow uses them.

### `oagc-kscm.10`: rename, end, remove

Core `campaign_rename` and `campaign_remove`; store `rename`. The app:
`CampaignActions` (the sidebar row's context menu and the page's
*Campaign* menu), `CampaignRenameSheet`, and a question before removing.
Decided here: renaming leaves the mail service's label as it was (the
core has no call to rename a label); ending is undone by *Set Running
Again*, so it is not asked; removing cannot be undone, so it is
(ADR 0006). *Asked to stop* outlives the campaign (ADR 0027 line 7).
Tests: `a_campaign_is_renamed_ended_and_removed_and_asked_to_stop_outlives_it`,
`aCampaignIsRenamedEndedAndRemovedFromTheApp`. Not seen in a picture.

### Closed without a change

- `oagc-bvf2`: fixed already in `c77a011`.
- `oagc-1310`: the sheet it is about no longer exists.
- `oagc-5hpa`, `oagc-uys` (epics): every child is closed.
- `oagc-hthv`: measured tonight on the maintainer's Mac, release, the
  131,826-message fixture: `is:unread in:inbox` p50 8.2 ms, p95 8.8 ms
  against 20 ms; every operation in `cargo xtask perf` is within budget.

### `oagc-2x9g`: the agent's not-ready line before providers load

`AgentStore.providersLoaded`, set when the providers have been read, is
what `notReadyReason` is told; before it, nothing is said.

### `oagc-n3m3.4`: bounces and automatic replies from the headers

`mail_domain::Automatic` (`bounce`, `reply`, `no`), told in
`mail-mime` from the headers made for it: a delivery status report
(`multipart/report; report-type=delivery-status`) or
`X-Failed-Recipients` is a bounce; `Auto-Submitted: auto-replied`,
`X-Autoreply`, `X-Autorespond` or `Precedence: auto_reply` an automatic
reply. `Auto-Submitted: auto-generated` alone is neither (a receipt).
Carried by `FetchedMessage.automatic` from both Gmail transports and
the mailbox import to `messages.automatic` (migration 0056; not
backfilled). `waiting::standing` asks it first and falls back to sender
and subject, so mail synced before tonight is told as before. The
demo's bounce and away messages carry the mark. Tests:
`the_headers_say_when_a_machine_sent_it`,
`sync_stores_what_each_messages_headers_said_of_a_machine`, and the
marked cases in `a_bounce_or_an_automatic_reply_is_not_an_answer`.
Agent mailboxes' providers give no headers and store nothing.

### `oagc-kscm.11`: Kaluta proposes a reply's state

A job, `campaign_replies` (`crates/kaluta-core/src/campaign_replies.rs`),
reads replies owed an answer in running campaigns, ten a prompt, 100 a
day, at low effort, with each campaign's aim in the prompt. Store:
`unread_replies`, `propose`, and `refresh` takes a reading of agreed,
question or declined as the state while the reply it was read from is
the person's latest and the user has given no state (migration 0057).

Decided here, and the maintainer may want otherwise:

- **A reading is the state, not a suggestion beside it.** The design
  says "Kaluta proposes the state from the reply; the user sees it on
  the round's screen and changes it with one key", so a page's count of
  *agreed* includes Kaluta's readings. The round's card says whose it
  is ("as Kaluta reads it"), and the state's key makes it the user's.
- **Asked to stop is only said.** The card says Kaluta reads the reply
  so; nothing is set until X and its confirmation (ADR 0027 line 7).
- **A reading deals with nobody.** The person stays owed an answer.
- **The round's ready answers are not made by this job.** They still
  show where triage has looked. Filed as a follow-up.
- The campaign's page does not say which states are readings.

Tests: store `what_kaluta_read_a_reply_as_is_the_state_until_the_user_says`;
core `readings_are_read_for_what_was_asked_and_only_states_on_the_list`,
`the_job_reads_the_rounds_replies_and_the_user_has_the_last_word`; app
wording in `CampaignTests`. The demo campaign has one reply read (Ines,
a question owed). The card's new line has not been seen in a picture.

### Contacts: `oagc-7cgk.9`, `.10`, `.15`, `.17`

A read-only audit of the five open app issues against the code found
them built but for these, fixed tonight:

- `.9`: What Kaluta Knows took contacts' names from the Contacts list
  as filtered, so with a filter on the others read "A contact".
  `ContactsStore.names` is read unfiltered.
- `.10`: *Same Person As…* had no suggestion. Store
  `same_name_addresses`, core `contact_same_person_suggestions`, shown
  in the dialog until something is typed. *Forget This Contact* is not
  asked first: it is undoable (ADR 0006); the spec now says so.
- `.15`: "No tag named …" waited for a space after the name.
- `.17`: the one-time offer to keep learning was drawn only on a
  contact's page; it is in Learning Settings too.

Left open, `oagc-7cgk.8` (and `.11`, which waits on it): a wait or task
on the contact's page opens the conversation, not its workflow; a wait
says its date, not its age; *Reopen* is not offered on a stale item; New
marks clear two seconds after the page opens.

### `oagc-8ssu`: a rejected sign-in, where the window does not say it

The large notice was already built; it is the open account's and needs
Kaluta in front. Added: one system notification when the sign-in is
rejected in the background or for another account
(`NewMailNotifier.signInRequest`, one standing per account), which
shows that account when clicked; and *· Sign in again* on another
account's row in the account menu until it is shown. Tests:
`aRefusedSignInIsToldOnceWhereTheWindowDoesNotSayIt`,
`aRefusedSignInInTheBackgroundIsTold`, the menu title. Not seen in a
picture (menu wording only). Not done: the notice inside a workflow,
which is a change to what a workflow shows and needs a picture.

### `oagc-djcf`: forwarding demo data

`mail-store/src/demo_forwarding.rs`: three monthly receipts from one
invented sender, each forwarded by the user to one bookkeeping address,
archived. The proposal is not seeded: the core's watcher makes it from
this mail (`the_demo_mailbox_has_a_forwarding_rule_to_propose`), so
Teach Kaluta in the demo has a forwarding rule to show. The epic stays
open for the look in the running app its note asks for.

### Left for another session

- `oagc-0y3a.16`: where the keyboard lands after the palette closes can
  only be seen in a live window.
- `oagc-kscm.15`: the overview carries no job's oldest item, and what
  "oldest" is for Tasks and Reading is not decided.
- `oagc-gmn7.9`: fetching a client's URL from the server is
  SSRF-sensitive; it wants its own session and review.
- `oagc-nq0b`, `oagc-0y3a.11`, `.13`, `.14`, `oagc-kscm.12`, `.13`,
  `.14`, `oagc-mixp`, `oagc-n3m3.2`: each changes what is drawn, and no
  picture could be taken.
- `oagc-7cen`: not reproduced in tests; its walk
  (`docs/design-review/2027-01/walks/01-agent-mailbox.walk`) is written
  and has not been run.
- `oagc-pvvo`, `oagc-kxzi`, `oagc-9jef`: see their notes.

## Morning report

Closed: `oagc-qka0`, `oagc-emif`, `oagc-59o9`, `oagc-gcca`,
`oagc-k6o8.23`, `oagc-kscm.10`, `oagc-kscm.11`, `oagc-2x9g`,
`oagc-n3m3.4`, `oagc-7cgk.9`, `.10`, `.15`, `.17`; and without a change
`oagc-bvf2`, `oagc-1310`, `oagc-5hpa`, `oagc-uys`, `oagc-hthv`. Also
fixed: RUSTSEC-2026-0756 (the HTML sanitizer's dependency), found by
the gate. Built and left open: `oagc-8ssu` (notification and menu
mark), `oagc-djcf` (demo data).

Checked: the gate and the app tests on the build Mac at the branch's
last commit. The commits between were not each run through the gate:
several files are shared by more than one issue.

Not seen in a picture, because the build Mac's screen was locked all
night: the campaign's Rename, End and Remove menu and sheet; the
"as Kaluta reads it" line and the ringed button on the round's card;
the suggestion in *Same Person As…*; the keep-learning offer in
Learning Settings; *· Sign in again* in the account menu. Each is
proven by tests only and is owed a walk.

Decisions made without the maintainer, to confirm:

- What Kaluta reads a reply as (agreed, a question, declined) is the
  person's state until the user says otherwise; *asked to stop* is
  never read, only said by the user (ADR 0027).
- The campaign's page does not mark which states are readings; the
  round's card does.
- A rejected sign-in notifies whatever the new-mail setting says.

The app in /Applications is the build of 2026-12-30 and still has the
sanitizer dependency with the advisory until it is reinstalled.
