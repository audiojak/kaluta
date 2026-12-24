# Visual audit, December 2026

Plan: `docs/plans/visual-audit-2026-12.md`. Run on 2026-12-13 on the
build Mac, against the demo mailbox with stand-in agents. Nothing in
the app was changed. No real mail, account or agent was used.

## The short version

1. **Today's app was walked through fourteen jobs by key and pictured
   on every screen.** 161 findings: 6 of severity 4, 29 of severity 3,
   85 of 2, 41 of 1. Twenty-three defects are filed as issues.
2. **The mail window should become a sidebar and one column,** as
   decided before the run. Designed in [layouts.md](layouts.md):
   fifteen conversations in view where there are six, a reading column
   that never gives way, and Esc that only ever closes.
3. **Campaigns are worth building, and most of the pieces exist.** Of
   fifteen things a campaign needs, two work by hand, six are in the
   core with no way in, seven are missing
   ([campaign-gaps.md](campaign-gaps.md)). Designed in
   [campaigns.md](campaigns.md) as a page and a daily round.
4. **The Dashboard becomes the first page of that one window,** with
   the running campaigns and four figures for the week under today's
   work ([dashboard.md](dashboard.md)).
5. **All of it can be tried:** [prototype/index.html](prototype/index.html),
   one file, driven by key. [experience.md](experience.md) is the
   guide.

## What was decided

The maintainer decided all four on 2026-12-14.

| | Question | Decision |
|---|---|---|
| 1 | May a campaign's first message go after five whole drafts are read and every per-person part is shown on one page? | Yes: [ADR 0027](../../adr/0027-campaigns.md), which amends ADR 0018 line 4 |
| 2 | The one-window arrangement, including Kaluta's column going | Accepted: [ADR 0028](../../adr/0028-one-window.md) |
| 3 | A row of figures kept per day, and what a figure may never be | Accepted: [ADR 0029](../../adr/0029-figures-over-time.md) |
| 4 | Paper, November's direction | An optional theme, never the default; today's look stays ([design-system.md](design-system.md)) |

[adr-impact.md](adr-impact.md) lists every accepted ADR touched and
the line. [build-plan.md](build-plan.md) is the order to build in;
nothing in it is built yet.

## The worst of today's app

Severity 4 and the most consequential of severity 3. Each is on its
job's page with pictures and source lines.

| Finding | Issue | What happens |
|---|---|---|
| [J13-1](13-batch-replies.md) | oagc-p2j9 | **An instruction to Kaluta is sent to the recipient.** On the Replies email screen the field for telling Kaluta what to change has no key; Tab and typing go into the email, and ⌘Return sends it ([picture](img/13/06-changed-light.png)) |
| [J12-1](12-follow-up.md) | oagc-1vz0 | **One message to many people is one wait,** named after the first recipient and ended by the first answer from anyone. From source, not run |
| [J12-4](12-follow-up.md), J14-2 | oagc-knhd | **A bounce counts as an answer** and ends the wait. From source |
| [J12-5](12-follow-up.md) | oagc-u83j | **An answer outside the thread is not seen,** so that person would be nudged |
| [J03-1](03-replies.md), [J05-1](05-compose.md), [J11-4](11-send-to-many.md) | oagc-wbn2, oagc-japx, oagc-0dsv | **Sending says nothing.** From Replies and from a new message there is no *Sent* and no Undo in sight |
| [J05-2](05-compose.md) | oagc-tavd | **Kaluta's rewrite replaces what was typed,** with no mark and no way back in sight |
| [J10-1](10-leave-return.md) | oagc-5hls | **One Esc too many discards a half-written reply** with no question |
| [J09-1](09-rules.md) | oagc-qg89 | ***Tell Kaluta why* cannot be typed into;** the keys go to the list and act on other mail |
| [J04-1](04-find.md) | oagc-6868 | **No obvious key goes from the search field to its results** |
| [J04-9](04-find.md) | oagc-axdn | **Asking Kaluta makes four columns;** the message is about 310 points wide |
| [J08-2](08-knowledge.md), J08-3 | oagc-5k3i, oagc-umjr | **What Kaluta knows cannot be corrected from the keyboard** |
| [J11-1](11-send-to-many.md), J11-2, [J14-1](14-how-is-it-going.md) | (the campaigns work) | A found set cannot be written to; no per-person text; no counts for a set of people |

The other filed issues: oagc-mixp, oagc-8eht, oagc-sadi (Waiting on
others), oagc-m2aw (two places for a person), oagc-id7d, oagc-vyfp
(rule corrections), oagc-b41b (a workflow left open), oagc-akx4,
oagc-127c (Bcc; two people with one name). All carry the label
`design-review-2026-12`.

### Patterns across the jobs

- **Acts with no acknowledgement.** Sends, an archive in search
  results, nudges after today: the app does the thing and says
  nothing.
- **Fields that do not take the keyboard,** so typing lands on the
  list's single keys (J09-1, J13-1). The single keys make every
  misplaced focus destructive.
- **Esc goes places** (November's F23), and now loses work (J10-1).
- **Counts that disagree or are absent:** three numbers for one set of
  decisions on the Dashboard (J01-6); four meanings of the sidebar's
  numbers, two with red dots (J08-7); no count on any list (J14-3).
- **The four-column window** whenever Kaluta answers.
- **Icons without words** in every toolbar (F11, F12, F20).
- **Words:** the Tasks list is headed *Overdue* where the workflows
  say *carried over*.

## November's findings, a month on

| Status | Findings |
|---|---|
| Fixed | F2, F3, F5, F6; F4 but for one string in the key list; F8 in Triage, not in Waiting; F14 in part, by mouse only |
| Still there | F1, F7, F10, F11, F12, F13, F16, F17, F18, F20, F22, F23; F9 in part |
| Not checked | F15, F19, F21 |

November's layout and design direction were not built; this review
supersedes its layout recommendation and keeps its design direction.

## The pages

| | |
|---|---|
| Every screen | [atlas.html](atlas.html): 99 screens in light, 86 in dark |
| Jobs in today's app | [01 morning](01-morning.md) · [02 triage](02-triage.md) · [03 replies](03-replies.md) · [04 find](04-find.md) · [05 compose](05-compose.md) · [06 tasks](06-tasks.md) · [07 waiting](07-waiting.md) · [08 knowledge](08-knowledge.md) · [09 rules](09-rules.md) · [10 leave and return](10-leave-return.md) |
| Campaign jobs in today's app | [11 send to many](11-send-to-many.md) · [12 follow up](12-follow-up.md) · [13 batch replies](13-batch-replies.md) · [14 how is it going](14-how-is-it-going.md) · [the gaps](campaign-gaps.md) |
| What others do | [references.md](references.md) (products by kind, not name) |
| Proposals | [layouts.md](layouts.md) · [campaigns.md](campaigns.md) · [dashboard.md](dashboard.md) with [three drawings](mockups/dashboard.html) · [design-system.md](design-system.md) |
| To try | [prototype/index.html](prototype/index.html) · [experience.md](experience.md) |
| Decided, and to build | [adr-impact.md](adr-impact.md) · ADRs [0027](../../adr/0027-campaigns.md), [0028](../../adr/0028-one-window.md), [0029](../../adr/0029-figures-over-time.md) · [build-plan.md](build-plan.md) |

## How far to trust it

- **The demo's stand-in agents write stock text at once.** Nothing
  about the quality or speed of Kaluta's suggestions, drafts or
  classifications was seen. Triage suggestions and ready answers were
  never present; those parts were read from source.
- **Walks are light only.** The app honours dark only in its snapshot
  mode, so dark is judged from stills, and in those the Dashboard and
  workflows sit under the launch dialog.
- **The harness could not scroll, and its clicks did not always
  register.** What lies under a fold or behind a click (most of the
  Routines form, a fact's editor, Cc and Bcc) was read from source and
  is marked so on its page.
- **Several findings are from source and not run:** the demo has no
  bounce, no message to many, no snippets and no contacts. Each says
  so.
- **Not done:** Increase Contrast, larger text and VoiceOver passes;
  contrast was calculated for the proposed colours, not measured on
  the app. Quit and relaunch could not be walked (each launch is a
  fresh demo).
- **The proposals are drawings.** Keys and room were counted on the
  prototype, which invents its mail and its timings. Nobody but the
  reviewer has used it.

## Taking the pictures again

`scripts/remote-shots.sh build`, then `snap scripts/shots/atlas.list
DIR` for the stills and `walk docs/design-review/2026-12/walks/NN.walk
DIR` for a job; `scripts/shots/shrink.sh` and
`scripts/shots/atlas-html.py` make them fit to commit. All of it runs
on the build Mac under the same lock as `scripts/remote-gate.sh`.
