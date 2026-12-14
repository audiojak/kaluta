# 2. Triage what is new

**The job:** go through what came in and give each conversation a
decision: answer, make a task, archive, or later.

**Where:** the Triage workflow, started from the Dashboard.

## How it was walked

Pressed on the build Mac with `walks/02-triage.walk`: one launch, nine
conversations decided by key, one Undo, the end screen, on to the next
workflow and back to the Dashboard.

What could not be reached:

- **Kaluta's suggestion.** The demo's fake agents write no triage
  suggestions, so all nine conversations say "Kaluta has not looked at
  this one yet" and no button is ever marked. The marked button, the
  reason line, the summary of a long email and the "N answers ready"
  title are read from the source (`WorkflowHostView.swift:1136–1163`,
  `AppModel+Workflows.swift:638–668`).
- **Dark.** The harness's dark pictures came out light and were
  deleted (see [01](01-morning.md)). The atlas has a dimmed dark still
  (`img/atlas/wf-triage-dark.png`).
- Triage in the mail window (j/k and e) was not walked again here; it
  is part of job 4.

## The steps

| # | Key | What happens | Picture |
|---|---|---|---|
| 1 | Esc | The launch dialog goes | |
| 2 | Return | Triage, 1 of 9, in the group "Worth a look · 1 of 4" | ![](img/02/01-first-light.png) |
| 3 | ? | The key list, over the item | ![](img/02/02-keys-light.png) |
| 4 | Esc | The list closes | |
| 5 | E | Archived; 2 of 9 rises; a notice offers Undo | ![](img/02/03-archived-light.png) |
| 6 | ⌘Z | 1 of 9 is back, unarchived | ![](img/02/04-undone-light.png) |
| 7 | L | "Remind you when?": the bar becomes seven choices | ![](img/02/05-later-light.png) |
| 8 | 1 | Later today; 2 of 9 | |
| 9 | T | The task form opens under the email, its title filled in | ![](img/02/06-task-form-light.png) |
| 10 | Return | The task is made and the email archived; 3 of 9 | |
| 11 | S | Skipped to the end of the set; still "3 of 9" | ![](img/02/07-skipped-light.png) |
| 12–18 | E × 7 | The rest archived | |
| 19 | | The end: the ring, the count, three tiles | ![](img/02/08-end-light.png) |
| 20 | Return | Replies, 1 of 5 | ![](img/02/09-next-light.png) |
| 21 | Esc | The Dashboard: "Start with replies." | ![](img/02/10-dashboard-after-light.png) |

**Count.** Nine conversations took eleven deciding keys: seven single
keys (E), two for *Later* (L, then which), two for a task (T, then
Return). One more for the skip, two for the Undo that was tried. From
launch to the first decision: Esc, Return, E.

**Screen and mode changes.** Dashboard to Triage; within Triage the bar
changes for *Later* and for the task form, both in place; the end;
then Replies. No window opens.

**Mouse.** Not needed. In the task form the category chips, the date
and the two tick boxes showed no keys; the form's defaults were taken.

**Waits on a model.** None while deciding: suggestions, summaries and
ready answers are written by a background job after sync, within a
daily cap (`TriageSuggestionLine.missing`, `WorkflowHostView.swift:1136`),
and the workflow never waits for them. That is the wait: a
conversation the job has not reached says so and carries no
suggestion, for as long as it takes. Return (Reply) leads to a model
call only at ⌘G (job 3).

## Findings

| Id | Sev | Finding | Where | Rests on |
|---|---|---|---|---|
| J02-1 | 2 | **"Kaluta has not looked at this one yet" on nine of nine, and nothing says when it will.** November's blank is now words, which is right. But the line is the first thing on every item, it never changed in the walk, and it gives no next step (wait? go on?). In the demo it makes Triage look permanently unassisted; on a real mailbox it is what the first minutes after sync look like. | Triage, Replies | pictures 01–07; `WorkflowHostView.swift:1139–1143` |
| J02-2 | 2 | **Seven buttons, and the second is dead.** *Reply all* was greyed out on all nine conversations and still holds second place; *Forward* is third. The two deciding keys used most (E, T) are fourth and fifth. | decision bar | picture 01; `AppModel+Workflows.swift:652–653` |
| J02-3 | 2 | **The bar does not line up with the card, and moves.** The card's left edge is at 167 points; the bar starts at 119 for the decisions, 78 for the reminder choices and 138 for the task form. The source says the decisions "line up with the card's left edge"; at 1200 wide, with seven buttons, they give that up. | decision bar | pictures 01, 05, 06; `WorkflowHostView.swift:205–212` |
| J02-4 | 2 | ***Later* shows its choices twice and hides one copy.** The list under the card ("1 Later today Sun 9:58 PM"…) is cut after its first row at 760 points; the same six choices and Cancel then fill the bar as seven buttons. The copy with the times in it is the one out of sight. | Triage, Later | picture 05; `WorkflowHostView.swift:581–585` |
| J02-5 | 2 | **The key list says "Esc: Back to Mail"; Esc goes to the Dashboard**, as the button above it says. The list also leaves out Reply all (A) and the reading keys (↑ ↓, Space). | key list | picture 02; `WorkflowKeysView.swift:40` |
| J02-6 | 2 | **The Undo notice lands on things.** With the task form open it jumps to the top and sits across the card's edge; on the end screen it covers "Back to the Dashboard". It also outlives its action: after S it still read "Task: 'Reply about Re: Slides…'", and it followed the user into Replies. | Triage, end | pictures 06, 07, 08, 09; `WorkflowHostView.swift:88–92` |
| J02-7 | 2 | **A set left part-way gives no sign of it.** One Esc too many (after C on a conversation with nothing to show) left Triage for the Dashboard without a word; the next card then read as a fresh set. | Triage, Dashboard | exploratory run; [01](01-morning.md) J01-8 |
| J02-8 | 1 | The task's title comes filled in as "Reply about Re: Slides for the workshop": the subject's "Re:" is carried into a sentence. The date reads 12/13/2026 where every other date on the screen is in words. | task form | picture 06 |
| J02-9 | 1 | The task form's category chips are the smallest type on the screen and have no keys; the row below mixes a tick box, a stepper and a pop-up in three sizes. Against the large reading type above it looks like another app's form. | task form | picture 06 |
| J02-10 | 1 | The lines above the card are unevenly spaced: suggestion and task sit together, the free-times line a gap below, and all three start at the card's edge, not at its text. | Triage | picture 01 |
| J02-11 | 1 | While the task form has the keyboard, the two "Open…" links drop their keycaps (their keys now type) but "Show C", "Previous P" and "Next N" keep theirs. | Triage | picture 06 |
| J02-12 | 1 | C on a conversation of one message does nothing and says nothing. | Triage | exploratory run |
| J02-13 | 1 | In the atlas's dark still the card is barely lighter than the ground and the plain buttons show no fill. The still is dimmed by the launch dialog, so this is **unconfirmed**. | Triage, dark | `img/atlas/wf-triage-dark.png` |

## What is good

Unchanged from November and now seen at speed: one key decides and the
next conversation is already there; Undo put a conversation back
exactly; the header answers "where am I" twice (the count and the
group); the end screen's figures matched what was done ("1 to remind
you about · 1 task made · 7 archived"); Replies opened at 5, not 6,
because one of its conversations had just been archived in Triage.

## November's findings for this job

| | Finding | Now |
|---|---|---|
| F8 | Kaluta's suggestion has no waiting or missing state | **Fixed since** as far as the walk can show: the line says "Kaluta has not looked at this one yet", and the source has a second wording for no agent. What it leaves is J02-1 |
| F18 | Seven actions; Reply all and Forward ahead of Archive | **Confirmed** (picture 01). Replies now puts the pair at the far right (picture 09); Triage does not |
| F1 | The message is 250 points wide in the mail window with Kaluta's column open | **Confirmed** in job 4 ([04](04-find.md), picture 12) |
| F17 | Nothing in the mail window marks what is new | **Not checked** here; see [01](01-morning.md) J01-13 |
| F4 | The back button reads "Mail" and goes to the Dashboard | **Fixed since**: it reads "Dashboard" (picture 01). The key list still says Mail (J02-5) |

## Campaign readiness

The daily round of a campaign is this workflow with a different set:
the replies that came in, one at a time, each with a decision.

- **The set: no.** A Triage set is "what is new in the Inbox". There
  is no way to make the set "replies to this campaign", nor to see
  which campaign an item belongs to. The header's pill ("Worth a
  look · 1 of 4") is the place such a name would go.
- **The decisions: partly.** A campaign's verdicts are interested, a
  question owed, declined, asked to stop, nothing needed. Today's are
  Reply, task, Archive, Later. Archive would have to record *which*
  kind of done; the store keeps one word per decision already
  (`decideWorkflowItem`), so the shape is there.
- **A state per person: no.** The decision is kept against the set,
  not against the person, and is gone from view once the set ends.
- **Suggestions at volume: unknown.** The background job that would
  sort twenty replies by kind works within a daily cap; a campaign's
  round would meet "has not looked at this one yet" (J02-1) on most
  of them.
- **Undo: yes.** One decision, one ⌘Z, as a round needs.
- **The end screen: yes.** Its tiles are the round's report in
  miniature; with campaign verdicts they would read "6 interested ·
  2 declined · 1 asked to stop".
