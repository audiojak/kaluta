# What the proposals ask of the ADRs

Part 8 of `docs/plans/visual-audit-2026-12.md`. Each accepted ADR the
proposals touch, the line they touch, and what would have to change.
Decided on 2026-12-14: the three drafts were accepted as ADRs 0027,
0028 and 0029, and ADRs 0006, 0018, 0022 and 0025 were amended as the
table says. The table is kept as the record of what changed; *Today*
is the wording before.

## Changed

| ADR | Line | Today | Proposed | Why |
|---|---|---|---|---|
| 0018 Workflows | 1 | The window opens on the start screen, with the mail app one key (M) away | The window opens on *Today*, which is the first page of the one window's sidebar; M still goes to the Inbox | `layouts.md`: the Dashboard stops being a place apart, and Esc stops moving between places |
| 0018 | 4 | Every AI-written email from the user's own accounts ends on an editable screen before Send | Unchanged for every reply. For a campaign's first message and follow-up: the shared text is approved on an editable screen, five whole drafts are read, and every per-person part is shown on one page before Send | `campaigns.md`, *Reviewing before sending* |
| 0018 | 5 | Local state is limited to suggestions, the waiting log, summaries and workflow progress | Adds a campaign's people and their states, and the daily figures row; a campaign is also a label | `campaigns.md`, `dashboard.md` |
| 0018 | 2 | Each workflow is a full-window place | Unchanged; a campaign's round becomes one more | |
| 0006 Exact undo | 6 | A send is held for the Undo Send delay | A campaign's paced sends are not each held ten seconds; Undo stops what has not gone. Stated as an exception, with the confirmation the ADR's line 4 already asks for what cannot be undone | A send cannot be unsent |
| 0022 Send later | 1, 5 | One row per scheduled draft; a draft found an hour late is asked about | A campaign's queue is its own table with one cap and a *delayed* state; lateness inside the send window is normal and not asked about | Sixty rows of Send Later would each ask |
| 0010 Design system in code | 1 | Tokens in `Design/` | Unchanged in rule. Decided 2026-12-14: Paper is an optional theme and not the default, so the default values stay, a second set of values is added for the theme, and two tokens are added for both (a reading measure, a chart set) | `design-system.md` |
| 0025 Command palette | 5 | Only `l`, `b` and `j`/`k` stay with the list | `j`/`k` also move between conversations when one is open in place; Return and Esc open and return; `g` groups | `layouts.md` |
| 0001 Register | UI line | SwiftUI shell, AppKit where speed demands it; the thread list is an `NSTableView` | Unchanged. The one-line row is a new cell in the same table | |

## Read and left alone

| ADR | Why it matters here | Verdict |
|---|---|---|
| 0007 Read-only sessions | A campaign's drafts and proposed states come from the agent | Fits: the agent writes words, the core sends. No third way is needed |
| 0008 Tasks | *Make a task* from a campaign reply | Fits |
| 0013 Recording AI compositions | A campaign's drafts are AI compositions; four hundred in a day would swamp the daily review | Fits with a note: record the shared text once and the per-person parts, not four hundred copies |
| 0014 Agent mailboxes | Whether an agent mailbox may run a campaign | Open; ADR 0027 says no for now |
| 0019 Calendar | Offering times in a campaign reply | Fits |
| 0023 Search by meaning | Finding people for a campaign | Fits; the result becomes people |
| 0026 Contact facts | The per-person line; *asked to stop* | Fits lines 7 and 4: facts reach the prompt only for the recipient; *asked to stop* is set by the user's confirmation |
| 0004 One store per account | The daily row, a campaign | Both live in the account's store; nothing crosses accounts |

## New

1. [ADR 0027](../../adr/0027-campaigns.md): a campaign is one ask to
   many from the user's own mailbox; what Kaluta checks before each
   send; what it refuses; the review rule.
2. [ADR 0028](../../adr/0028-one-window.md): a sidebar and one column;
   a conversation opens in place; Today is a page.
3. [ADR 0029](../../adr/0029-figures-over-time.md): one row per day
   per account; what a figure may and may not be.

## The spec

Amended on 2026-12-14, each marked *decided, not built*: the register
(§0), §14.3 (the window), §14.6a (Undo Send and a campaign's sends),
§14.13 (Today, the daily figures, the round) and a new §14.17 for
campaigns. §10 (the campaign queue) and §14.8 (bounces and automatic
replies in Waiting) are to be written when stages A and C are built.
