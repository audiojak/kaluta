# Visual audit: campaigns, the Dashboard and the mail window — 2026-12-13

An overnight audit of every surface of the app, run on the build Mac,
with three things in mind that the November review
(`docs/design-review/2026-11/`, plan `docs/plans/ux-review-2026-11.md`)
did not have:

1. **A new feature, campaigns:** Kaluta launches a set of emails with one
   aim, tracks the replies, and helps answer them until the aim is met.
2. **A refreshed Dashboard** that shows figures over time, not only
   today's counts.
3. **A refreshed mail window:** a sidebar and one column of mail in
   place of sidebar, list and reader (decision 8).

Nothing in the app's behaviour changes overnight. The output is
pictures of everything, findings, mock-ups, draft ADRs and a build
plan; what to build is decided from them afterwards.

**Status: confirmed and started 2026-12-13.** The maintainer confirmed the decisions below
and started the run; the open questions at the end take their stated defaults.

## Decisions

After the audit, on 2026-12-14, the maintainer accepted the three draft
ADRs (now 0027 campaigns, 0028 one window, 0029 figures over time) and
decided that Paper is an optional theme, never the default.

1. **Scope is the whole app**, not the two places November looked at:
   the Dashboard and every workflow, the mail window, the composer and
   message windows, search and the palette, Tasks, the knowledge pages
   (What Kaluta Knows, Facts, the writing guide, Contacts), Routines,
   Clean Up, agent mailboxes and service accounts, Settings, onboarding,
   Feedback, notices and banners, menus.
2. **It runs on the build Mac** (ssh host `kaluta-build`): built there,
   launched there, driven there, pictured there. This Mac only holds
   the session and receives the pictures.
3. **It is a walk-through this time.** November became an inspection of
   the source because control of the app was declined on the night and
   the Dashboard captured blank. Both limits are gone on the build Mac
   (see *What was checked today*).
4. **Audit, mock-ups and drafts only.** The one thing added to the
   repository's code is the capture harness (part 1), which is a script
   and touches no app source.
5. **Campaigns are designed from the maintainer's real campaigns**
   (below), described by shape. No recipient, address or message text
   from them enters the repository; mock-ups use invented people in the
   demo mailbox's style.
6. **References from public documentation only, and no product names in
   the repository.** New areas of reference patterns are listed below;
   the products behind them are kept outside the repository as before.
7. **ADRs are drafted, not changed.** Drafts go in
   `docs/design-review/2026-12/adr-drafts/` with status *proposed*.
   Nothing under `docs/adr/` is edited overnight: those files are read
   by the checks, and a draft there would start being enforced.
8. **The mail window becomes a sidebar and one column (maintainer,
   2026-12-13).** The column is the list; a conversation opens in the
   list's place and Esc returns. Grouping the list by what is needed is
   an option the user turns on, not the default. No peek, and not two
   panes. November recommended the grouped list in two panes with the
   sidebar optional; none of it was built, and this replaces it. The
   audit designs this arrangement in detail rather than choosing among
   several.

## What was checked today (2026-12-13)

- The build Mac answers over ssh, is logged in at its desktop, has
  Xcode, a current Debug build in `~/Builds/kaluta`, and 62 GB free
  (`target/` there is 36 GB).
- **A real picture of the Dashboard can be taken there.** The demo was
  launched over ssh and its window captured by window id: the whole
  Dashboard, glass and SwiftUI content included. The app's own snapshot
  of the same screen is still blank.
- **Keys and clicks can be sent there.** The ssh session has
  accessibility, event-posting and screen-capture rights.
- **The released app is installed on the build Mac** (`/Applications`,
  the real bundle id). The run must never open it.
- First thing the real capture showed: at launch the writing-guide
  dialog sits over a dimmed Dashboard (November's F16, still there).

## The campaigns the feature is drawn from

Three were run by hand in the last three weeks, by an agent driving the
mail service in a browser, with a spreadsheet or the conversation as
the only record.

| | A. An ask to people the user knows | B. An invitation to past applicants | C. An offer to firms that had pitched |
|---|---|---|---|
| Audience | about 700, from a CRM and a mailing list, in tiers; fixed | about 450, found in a year of form notifications; **grows** as new ones arrive | about 60, found by label and keyword search of the Inbox; fixed |
| Thread | new | new, then a follow-up and replies on the same thread | a reply on each firm's own earlier message |
| Writing | a template with variants per segment and an optional line per person | first name only; later replies written per person from evidence | a paragraph written for each firm |
| Sending | one wave of about 200, paced | about 400, then non-responders again four days later, then a daily round of replies | four reviewed and sent singly, then "send the rest" |
| Outcome | an action taken elsewhere (counted) | activity elsewhere (verified), joining a community | agreement to terms |

What they share, and so what a campaign is:

- **An aim**, with an outcome that can be counted, often outside mail.
- **An audience** built from a search, a list or a CRM, with people
  struck out by rule (already replied, in another conversation,
  duplicates, tests) and by hand.
- **Waves:** a first send, a follow-up to those who have not answered,
  later joiners.
- **A state per person:** not sent, skipped, sent, bounced, replied,
  and within replied: interested, a question owed, declined, asked to
  stop, nothing needed; then the outcome.
- **A daily round:** what is new, draft all, review, send, file away.
- **Standing rules** that apply to every unsent draft at once ("offer
  no call before agreement").

What went wrong by hand, each a requirement:

- Not knowing what had been sent; every bulk send needed checking
  against Sent for missing and duplicate messages.
- A send that stopped part-way on an error.
- Replies missed when they came under another subject or a new thread.
- People re-contacted after they had answered unless re-checked first.
- Bounces (a third of one audience) found only by looking.
- Follow-up timing decided each time; answers owed kept in prose.
- State lost between days and rebuilt from summaries.

The maintainer asked for counts, never rates: how many replied, how
many bounced, who has done the thing, who is new.

## What is examined against

November's house rules and lenses stand (the 17 workflow principles,
the design-system principles, the heuristics with severity 0–4, the
platform's guidelines, keyboard cost, glanceability, working with AI,
states, accessibility). Added:

- **Visual consistency**, the point of a *visual* audit: every surface
  measured against the tokens (spacing, type roles, colour, radii,
  surfaces), light and dark, Increase Contrast, larger text, and three
  widths (820, 1200, 1600). Where two surfaces solve the same problem
  two ways, both are pictured side by side.
- **Campaign readiness:** for each surface, what a campaign would need
  of it and whether it can give it today.

### Reference patterns added

| Area | Patterns to compare with |
|---|---|
| Campaigns | mail merge inside a mailbox, sent as the user; sales sequences with steps, waits and stop-on-reply; a CRM pipeline whose stages are moved by mail; a broadcast tool's report of one send |
| Reply handling at volume | a shared inbox's queue with states and owners; a support desk's saved replies and bulk actions |
| Figures over time | a tracker's insight charts; a payments dashboard (one figure, its trend, its comparison); a contribution calendar; a screen-time report (the week against last week) |
| Mail without three columns | a keyboard-first client where the list is the window; a client that files mail into a few named streams; a mail client built on database views |

The earlier table (email, triage, replies, tasks, knowledge, rules)
stands.

## Parts, in the order they run

Each part is committed and pushed when it is done, so a run that stops
early leaves whole parts.

### Part 0: pre-flight (minutes)

- The build Mac answers; nothing named Kaluta is running there; the
  released app is not opened; disk has 40 GB free (else
  `rm -rf target/debug` there).
- Copy the tree, `scripts/test-macos.sh build` there.
- Launch the demo, capture one window, send one key, capture again,
  and confirm the two differ and neither is blank. If this fails the
  run falls back to November's method and says so at the top of the
  report.

### Part 1: the capture harness and the atlas (about 2 hours)

- `scripts/remote-shots.sh`: on the build Mac, launches the Debug app
  on the demo with fake agents in a throwaway data directory, finds its
  window, sets size and appearance, sends keys, captures by window id,
  quits, and copies the pictures back. One named scenario per screen,
  so any picture can be taken again after a change.
- **The atlas:** every surface in decision 1, every state the demo can
  reach (empty, loading, error, offline, nothing left, with and without
  an agent), light and dark at 1200, plus 820 and 1600 for the main
  window, plus one pass each with Increase Contrast and larger text.
  Expect 300 to 400 pictures.
- `docs/design-review/2026-12/atlas.html`: contact sheets by surface,
  so the whole app can be looked over in ten minutes.
- States the demo cannot reach are listed, not guessed.

### Part 2: the jobs, walked (about 2 hours)

November's ten jobs, pressed this time, with keys counted and waits
noted. Each of November's findings is marked confirmed, struck, or
fixed since. Then four campaign jobs, done with today's app to find
where it gives out:

11. Send the same ask to thirty people found by a search.
12. Four days later, write again to those who have not answered.
13. Answer a batch of twenty inbound messages of one kind, each with
    its own paragraph.
14. Say how a campaign is going: who answered, who bounced, what is
    owed.

### Part 3: what others do (about 1 hour)

The reference patterns above, from public documentation: what each does
for audience, writing, review, pacing, stop-on-reply, bounces, asking
to stop, and reporting; and for figures over time and for mail without
three columns. One page, patterns only, with what Kaluta should take
and what it should refuse (Kaluta sends as a person from their own
mailbox, not as a bulk sender).

### Part 4: campaigns (about 2 hours)

- **The model:** aim, audience, waves, per-person state, rules,
  outcome; what is a label the mail service can see and what is local.
- **Where it lives.** Three placements mocked up: a workflow on the
  Dashboard (the daily round as a queue, as Replies is); a place in the
  sidebar (each campaign a mailbox-like view of its conversations with
  a state column); both, with the Dashboard card leading into the view.
- **The screens:** starting one (aim, audience from a search or a list,
  who is struck out and why); the template and its per-person parts;
  reviewing before sending (a sample, then the rest); the send in
  progress and resumed after an error; the daily round; the board of
  states; the campaign's own figures.
- **What it asks of what exists:** Waiting on others, Send Later,
  ready answers, snippets, the writing guide, contact facts, the
  agent's read-only sessions, Undo.

### Part 5: the Dashboard with figures over time (about 1 hour)

- What the store already keeps by day (workflow scores, *Done today*,
  the jobs' daily counts, the comparison of drafts with what was sent)
  and what would need keeping.
- Candidate figures, each judged by whether it changes what the user
  does: minutes of mail a day; new, cleared and left; replies owed and
  their age; time to answer; waiting on others; how often Kaluta's
  suggestion was taken and how much its drafts were changed; and each
  running campaign as sent, answered, bounced, outcome.
- Three mock-ups: today first with a quiet strip of trends; a week view
  beside today; campaigns as first-class cards. The five-second test
  from November is applied to each. November's F7 (half the Dashboard
  below the fold) is settled here.

### Part 6: the mail window (about 1 hour)

The arrangement is decided (decision 8): the sidebar (mailboxes,
labels, campaigns, pages) and one column that is the list; a
conversation opens in the list's place and Esc returns. This part
draws it in full, light and dark, at 820, 1200 and 1600, with the demo
mailbox, and settles what the decision leaves open:

- **The list:** row content and density now that it has the window's
  width; what the extra width is for (a summary line, the suggestion,
  a campaign's state).
- **The conversation in place:** the reading column's width, where the
  actions and Kaluta's ready answers sit, next and previous without
  returning to the list, and what shows where in the list one is.
- **Coming back:** scroll position and selection kept; what Esc does
  at each level, against November's F23 (Esc as navigation).
- **Grouping as an option:** where it is turned on, what the groups
  are (answer, decide, waiting on others, read when you can, from the
  triage suggestions that exist), what shows when no agent is ready,
  and moving a conversation between groups as a correction.
- **Kaluta's column:** what becomes of it with no third column to sit
  beside: the prompt under the column, answers over it.
- **The sidebar:** campaigns in it, its narrow and hidden forms, and
  the switcher that stands in for it.
- **Search, Tasks, the knowledge pages and a campaign's view** in the
  same column, so the window has one shape.
- **What is given up:** reading with the list in sight; the cost in
  keys for skimming many short messages, measured against today's
  window on jobs 2 and 4.

It is scored as in November (keys, glance, reading room, fit) against
today's window as the control, with the order to build it in.
November's five drawings stay where they are for reference.

### Part 7: the design system (about 1 hour)

- Where the app stands against November's recommendation (the *Paper*
  direction, adopted in six steps): the words were begun (one issue is
  still open); the tokens, type and ground were not.
- The consistency findings from the atlas, grouped by token.
- The dashboard and campaign mock-ups drawn once in today's look and
  once in the recommended direction, so the two decisions can be made
  together or apart.
- What `docs/design-system.md` would gain: charts (marks, axes, colour,
  empty and sparse data), a state chip, a board, a progress-of-many
  pattern.

### Part 8: ADRs and the build plan (about 1 hour)

A table of every accepted ADR against the proposals: unaffected,
amended, or superseded, with the sentence that would change. Expected
to be touched:

| ADR | Why |
|---|---|
| 0018 Workflows | "the start screen is home" and the seven workflows gain campaigns; **"every AI-written email ends on an editable screen before Send"** meets "send the rest"; local state is limited to a list that has no campaign in it; *Approve all* leaves sends out |
| 0010 Design system | new tokens and components; whichever look is chosen |
| 0006 Exact undo | what Undo means for a wave of four hundred |
| 0022 Send Later | pacing and waves are scheduled sends |
| 0008 Tasks and labels | a campaign's label, and a state the mail service can see |
| 0013 Recording AI compositions | templates and per-person parts |
| 0026 Contact facts | campaign history as something known about a person |
| 0025 Command palette | the sidebar's switcher if the sidebar becomes optional |

New ADRs drafted: campaigns; the mail window's arrangement; figures
kept over time. Then a build plan: epics, their order, what each needs
of the others, and what can ship alone. Issues are filed only for
defects of severity 3 or 4; the rest waits for the maintainer's choice.

### Part 9: one experience, to try (about 2 hours)

Added by the maintainer on starting the run: after the audit, come up
with something that is a great experience, not eight separate
proposals. One clickable prototype, `prototype/index.html`,
self-contained, light and dark, in which the recommendations are a
single app: the Dashboard with its figures, the one-column mail window
with grouping as an option, a campaign started, reviewed, sent and
worked through its daily round, and the way between them by key. It
uses invented people in the demo mailbox's style and the look part 7
recommends. It is a prototype of how it feels to move through, not of
the app's behaviour: nothing is sent, stored or inferred. The app
itself is still not changed.

`experience.md` beside it says in a page what the experience is, what
was left out to keep it simple, and what the audit found that it
answers.

## Method

**Where.** Branch `overnight-2026-12-13` from `main`. The session runs
on this Mac, which must stay awake; all building, launching and
capturing happens on the build Mac. Nothing is pushed to `main`.

**Safety.** The Debug build on the demo account with
`-KalutaFakeAgents YES` in a throwaway data directory, on the build
Mac. Never the released app there, never a real account, never real
sync, nothing under `~/Library/Application Support/Kaluta` or
`…/OpenAGC` on either Mac. The run stops if any Kaluta other than its
own is running on the build Mac. No real mail service is opened; the
campaign sessions are not read again.

**Keys and clicks** go only to the Debug app's own window, by process,
and the harness checks the front window belongs to it before each one.

**Mock-ups** are static HTML, self-contained, light and dark, built
from the demo mailbox's content as in November
(`mockups/build.py`). Drawings to choose from, not prototypes.

**Limits known beforehand.** Fake agents answer at once, so waits on a
model are read from the code. The demo has no campaign, so jobs 11 to
14 show where today's app gives out, not how a campaign feels.
Reference patterns come from public documentation. Contrast is
measured from pictures, which glass makes approximate.

## Output

`docs/design-review/2026-12/`:

- `README.md`: the short version, findings ranked by severity, what
  became of November's findings, and four recommendations (campaigns,
  Dashboard, mail window, design system).
- `atlas.html` and `img/`;
- one page per job (14);
- `references.md`;
- `campaigns.md`, `dashboard.md`, `layouts.md`, `design-system.md`,
  each with its mock-ups in `mockups/`;
- `adr-impact.md` and `adr-drafts/`;
- `build-plan.md`.

## Open questions for the maintainer

1. ~~"A sidebar and emails"~~ Settled 2026-12-13: decision 8.
2. **Sending the rest.** Is the audit free to propose that a campaign's
   later emails go without each being opened, once a sample has been
   reviewed? It is what happened by hand and it amends ADR 0018.
3. **Does the Dashboard stay a separate place** if the mail window
   gains groups and campaigns? November left this open; this audit
   will recommend unless told the answer.
4. **The harness:** kept in `scripts/` after the night (recommended),
   or thrown away with the run?
