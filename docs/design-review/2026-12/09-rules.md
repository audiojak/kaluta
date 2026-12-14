# 9. Read a sorting routine, change it, and undo a wrong filing

**The job.** Find out what the routine that files mail does; change
what it does; and, when it has filed something that should have stayed
in the Inbox, put that one back so that it does not happen again.

**Where:** the Routines window (⌥⌘R), a label the routine files into,
*Move to Inbox* ("correct it once"), and Teach Kaluta, where the
routine's proposed change is decided.

## How it was walked

`walks/09-rules.walk`, pressed on the build Mac on the demo mailbox
with fake agents, 1200 by 760, light, one launch. It was run three
times: the first run's palette step found nothing, and two pictures of
that miss are kept as 03a and 03b.

What could not be reached:

- **Most of the routine.** The Routines window opens 980 points wide
  and about 720 high and its form is some three times that. The
  harness has no scroll step, so *Leave alone*, *Buckets*, *Report and
  prompt*, *Preview*'s results and *Recent runs* (with *Undo This
  Run*) were not seen. They are read from the source
  (`RoutinesWindow.swift:214–330`, `:425–450`, `:495–515`).
- **Changing the routine by hand.** Tab moves through the form's
  fields (picture 02) and ⌘S saves, so it can be done from the
  keyboard; it was not done, because the part worth changing is below
  the fold.
- **Preview and Run Now.** Bottom-bar buttons with no key.
- **Dark** (see [01](01-morning.md)); the atlas has
  `img/atlas/routines-dark.png` and `wf-teach-dark.png`.

**Waits on a model.** *Preview* and *Run Now* each ask a model to
judge every matching conversation, and the window is busy until it
answers; the routine's own hourly run is the same wait with nobody
watching. The correction is not a wait: the proposal was in Teach
Kaluta at once and reads as a template ("Mail from …: leave it in the
Inbox"). Accepting it is immediate.

## The steps

| # | Keys | What happens | Picture |
|---|---|---|---|
| 1 | Esc, m, ⌥⌘R | The Routines window. One routine, as a card on the left ("Sort important mail · Files mail into Needs action… · Every hour at :44 · Local · Sorted 12 threads · 9 seconds ago") and as a form on the right: Name, Runs on, Agent, Schedule, Which mail. Six buttons along the bottom. | [01](img/09/01-routines-1-light.png) |
| 2 | Tab Tab Tab | Focus moves through the form to *Parent label*. | [02](img/09/02-routines-tab-1-light.png) |
| 3 | ⌘W, ⌘K `go to 1-daily` | First run: the palette has only "Ask Kaluta: go to 1-daily". Return opens the agent column and sends the words to Kaluta. | [03a](img/09/03a-palette-no-match-light.png), [03b](img/09/03b-asked-kaluta-instead-light.png) |
| 4 | ⌘K `1-daily` | "Go to Marked Important/1-Daily". | [03](img/09/03-palette-label-light.png) |
| 5 | Return, j | The label's list: three conversations the routine filed. The first, from Status Alerts, is open. | [04](img/09/04-filed-row-light.png) |
| 6 | ⌘K `move to inbox` Return | It leaves the list. A notice at the foot of the list column reads "Mo…ine. [Tell Kaluta why] Un-do ⌘Z ×", with *Undo* broken across two lines. The next conversation is selected. | [05](img/09/05-moved-notice-light.png) |
| 7 | `It is from a customer` | The field does not have focus. The letters go to the list as keys: `t` opens *Edit Task* on the next conversation and the rest of the sentence replaces that task's title. | [06](img/09/06-reason-typed-light.png) |
| 8 | Return | The task is saved under its new name: "Changed “ is from a customer” · Undo ⌘Z". The reason went nowhere. | [07](img/09/07-reason-saved-light.png) |
| 9 | Esc | The Dashboard. Teach Kaluta has gone from 5 to 6 to decide; Triage from 9 to 10. | [08](img/09/08-dashboard-light.png) |
| 10 | 7 | Teach Kaluta, 1 of 6: "Leave mail from alerts@example.net in the Inbox", marked *Routine change · Leave alone · From what you moved back*, with "The rule it adds". | [09](img/09/09-teach-light.png) |
| 11 | o | *Show the evidence*: the one conversation, "Degraded performance in us-east · Was in 1-Daily". | [10](img/09/10-evidence-light.png) |
| 12 | o, w | Evidence hidden. `w` (*Edit…* on other kinds of item) does nothing: a routine change has Accept, Reject and Skip only. | [11](img/09/11-edit-light.png) |
| 13 | e | *Accept.* "The routine now leaves this mail alone · Undo ⌘Z"; the rail says "Accepted"; item 2 of 6. | [12](img/09/12-accepted-light.png) |
| 14 | ⌘Z | The proposal is back, undecided. | [13](img/09/13-undone-light.png) |
| 15 | e, Esc, m, ⌥⌘R | Accepted again; the Routines window. The card and the visible part of the form are as they were in step 1. | [14](img/09/14-routines-after-1-light.png) |

**Count.** Reading the routine: **one key** (⌥⌘R), one window, and a
scroll the keyboard does not have. Undoing a wrong filing so that it
sticks, from the label's list: ⌘K, thirteen letters, Return, Esc, 7,
e: **18 keys, three changes of screen** (list, Dashboard, Teach
Kaluta). *Move to Inbox* has no key of its own.

**Mouse needed:** to read the routine below *Which mail* (scrolling);
*Preview*, *Run Now*, *Revert*, *Delete*; and, as it turns out, to say
why (step 7).

## Findings

| Id | Sev. | Finding | Where | Rests on |
|---|---|---|---|---|
| J09-1 | 3 | **"Tell Kaluta why" cannot be typed into, and trying does damage.** The field appears in a notice that lasts eight seconds and does not take focus. The user who starts typing the reason is typing single-key commands at the mail list: here `t` opened a task dialog on a different conversation and the sentence overwrote that task's title, which Return then saved. Nothing said the reason was lost. | mail window notice | pictures 05, 06, 07; `UndoNoticeView.swift:26–30` (`reasonFocused` is never set); `MailUndo.swift:77` |
| J09-2 | 3 | **The notice that explains the correction is unreadable.** "Moved to the Inbox. Kaluta will propose a change to the routine." is cut to "Mo…ine." to make room for a 200-point field in a 300-point column, and *Undo* wraps to "Un" over "do". The one sentence that tells the user a rule is about to be proposed is seven characters long. | mail window notice | picture 05; `UndoNoticeView.swift:21–28` |
| J09-3 | 3 | **One conversation moved back becomes a rule about the whole sender, take it or leave it.** The proposal is "Mail from alerts@example.net: leave it in the Inbox", on the evidence of one message. It cannot be edited (no *Edit…*, `w` does nothing), narrowed ("only when it says degraded") or given the reason the notice asked for. The user who wanted one alert back must choose between every alert in the Inbox for ever and no change. | Teach Kaluta | pictures 09, 10, 11 |
| J09-4 | 2 | **An accepted change cannot be seen on the routine.** After Accept the card still reads "Files mail into Needs action…" and the form's first screen is unchanged; the new rule is a line in *Other rules, one per line* under *Leave alone*, a screen and a half down. The routine keeps no list of what the user has taught it, with dates, that could be read or taken back later. | Routines window | picture 14 against 01; `RoutinesWindow.swift:214–226`; `crates/kaluta-core/src/reading.rs:497` |
| J09-5 | 2 | **The routine's own sentence is cut off.** The card's "Files mail into Needs action…" stops after the first of its labels, and "Sorted 12 threads · 59 seconds a…" loses its end, in a card with a 260-point column to itself. The only plain-words account of what the routine does is the part that does not fit. | Routines window | pictures 01, 14 |
| J09-6 | 2 | **The routine is still a form about machinery.** What is on screen first is *Runs on*, *Agent*, *Open Kaluta at login*, a schedule to the minute, and a search in code type (`is:important newer_than:1d -in:sent -in:draft`). What it files and where (the buckets, each with "what belongs here") is below the fold. Values are right-aligned 600 points from their labels. | Routines window | picture 01 |
| J09-7 | 2 | **The palette takes a near miss as a question for Kaluta.** "go to 1-daily" matches nothing, because the command is "Go to Marked Important/1-Daily" and only a whole typed phrase is matched; the single row left is *Ask Kaluta*, and Return sends it, opens the agent column and moves focus there, so the next keys land in the Ask field. The same happens to any command that is unavailable (*Move to Inbox* with nothing selected). | palette | pictures 03a, 03b; `MailCommand.swift:139–157` |
| J09-8 | 2 | **Preview's answer arrives out of sight.** *Preview* is in the fixed bottom bar; its section, "Preview — nothing was changed", is appended to the form after *Report and prompt*, far below the fold, and nothing scrolls to it. *From the source; not run.* | Routines window | `RoutinesWindow.swift:116`, `:288–297` |
| J09-9 | 1 | **Six kinds of thing in one rail, told apart by a grey word:** Routine change, Rule, New guideline, Change, Fact. Titles are cut ("Leave mail from alerts@ex…") although the rail is 280 points wide and the titles are the content. | Teach Kaluta | picture 09 |
| J09-10 | 1 | **Six buttons of equal weight along the bottom,** with *Delete* alone at the left and *Save* (the only one with a key) at the far right, blue while disabled. *Publish* is always present and dimmed when the routine runs on this Mac. | Routines window | picture 01 |

## November's findings for this job

| November | Now |
|---|---|
| F15 (2) The routine reads as a sentence on its card and as a form when opened; a schedule can be an RRULE; Preview says where but not why. | **Confirmed in the main** (J09-5, J09-6). The schedule shown is plain ("Every hour", "At minute 44"). Preview rows now carry a reason line (`RoutinesWindow.swift:440`); not seen (J09-8). |
| F5 (3) The backend is named where the user is simply asking Kaluta. | **Fixed** where it mattered: the prompt, the column, the task dialog and the palette say Kaluta (`AgentStore.swift:107`; pictures 03a, 03b). The Routines window still names backends in *Runs on*, *Agent* and the help under them (picture 01), which November allowed: this is where the user chooses the runner. |
| F21 (1) The reading report's third card sits ten points high. | **Not checked**; Weekly reading is not in this job. |
| (2) A correction's effect is delayed and elsewhere; nothing on the routine's card shows a correction waiting. | **Confirmed, with one improvement.** The proposal is the first item in Teach Kaluta and the Dashboard's count rises at once (pictures 08, 09). The routine's card shows neither a proposal waiting nor one accepted (J09-4). And the notice that used to say so honestly can no longer be read (J09-2). |

## What is good

The idea is right and nearly all of it is built: move one conversation
back, and Kaluta offers to change the rule, shows the rule in a
sentence, shows the evidence, and waits for a yes. Accept says what
changed in the routine's terms ("The routine now leaves this mail
alone") and ⌘Z takes it back. The move itself is undoable and undoing
withdraws the evidence. The label's list is reachable by name from the
palette.

## Campaign readiness

A campaign has rules of its own: who is in it, when to chase, when to
stop, what counts as an answer. Routines and Teach Kaluta are where the
app already holds rules and takes corrections to them.

| A campaign needs of this surface | Today |
|---|---|
| Rules that can be read in a sentence before they run | The card's sentence exists and is cut off (J09-5); the rest is a form (J09-6). A campaign's rule ("chase after four days, twice, then stop") needs to be the first thing on screen and whole. |
| A dry run: what would happen, to whom | *Preview* is the right idea, with a reason per row. Its result is out of sight (J09-8) and it costs a model call per conversation, which for four hundred people is slow and not free. A campaign's preview is mostly arithmetic (who has not answered) and should not wait on a model. |
| Correct one case and have it stick | The pattern is here. Today it generalises from one case to a whole sender with no say (J09-3), which for a campaign would be "I took one person off the list" becoming "never chase that company". The correction must be offered at the size it was made: this person, this campaign. |
| To say why in a line | Asked for, and not receivable (J09-1). |
| To see what a rule did, and take a run back | *Recent runs* and *Undo This Run* exist (source; not seen). A follow-up wave that has been sent cannot be taken back, so for campaigns the weight falls on the preview. |
| To see what has been taught | No (J09-4). A campaign needs its exceptions listed: who was taken out and why. |
