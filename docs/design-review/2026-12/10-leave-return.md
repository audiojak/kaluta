# 10. Leave mid-job and come back

**The job.** Part-way through a workflow, with a reply half written, go
and look at something in the mail, then come back and carry on. Then
the same across a quit.

**Where:** the Tasks workflow, the mail window, the Dashboard, the
command palette, the View menu's two keys (⌘0 Dashboard, ⌥⌘0 Mail).

## How it was walked

`walks/10-leave-return.walk`, pressed on the build Mac on the demo
mailbox with fake agents, 1200 by 760, light, one launch. An
exploratory run of the same keys came first and behaved the same.

What could not be reached:

- **Quitting mid-workflow.** Each harness launch is a fresh demo, so a
  quit and relaunch cannot be walked. What happens is read from the
  source and marked so, under *Across a quit* below.
- **Dark** (see [01](01-morning.md)).
- **A second window.** Leaving by opening the conversation in its own
  window was not tried.

**Waits on a model.** None in this job as walked: leaving and coming
back ask nothing of a model. A real wait would sit behind *Generate the
email from this* (⌘G) on the reply screen, which the walk did not
press.

## The steps

| # | Keys | What happens | Picture |
|---|---|---|---|
| 1 | Esc, 3, e | Dashboard, then Tasks; the first task is done. Item 2 of 3, "Pick a time for board prep", with Sam Rivera's email. | [01](img/10/01-tasks-second-light.png) |
| 2 | Return, then typing | *Reply.* "What did you decide?" with a field; "Thursday at two works for me" typed into it. The bar offers *Send and finish the task* ⌘Return, *Generate the email from this* ⌘G, *Cancel* Esc. | [02](img/10/02-writing-light.png) |
| 3 | ⌥⌘0 | View › Mail, mid-sentence. The mail window on the Inbox. Nothing in it says a workflow is open or that a reply is half written. | [03](img/10/03-mail-light.png) |
| 4 | j | A conversation is read (as it happens, the one the task is about). | [04](img/10/04-mail-reading-light.png) |
| 5 | Esc | Back inside the reply: same item, same words. The words are now **selected**. | [05](img/10/05-back-in-the-reply-light.png) |
| 6 | Esc | *Cancel.* The reply screen closes and the words are gone. No question, no notice, no undo. | [06](img/10/06-esc-drops-the-words-light.png) |
| 7 | Esc | The Dashboard. The Tasks card reads "2 for today · 2 later this week · In progress · about 4 min". | [07](img/10/07-dashboard-in-progress-light.png) |
| 8 | Esc | The mail window again. | [08](img/10/08-esc-again-mail-light.png) |
| 9 | ⌘K `start tasks` | The palette offers *Start Tasks*. | [09](img/10/09-palette-light.png) |
| 10 | Return | Tasks, resumed at 2 of 3 with the first task still struck through. | [10](img/10/10-resumed-light.png) |
| 11 | ⌘0 | The Dashboard. | [11](img/10/11-cmd0-dashboard-light.png) |
| 12 | 3, ? | Tasks again; the key list, "Keys in Tasks". Its Esc row reads "Back to Mail". | [12](img/10/12-keys-light.png) |
| 13 | ? | Nothing: the list stays. | [13](img/10/13-keys-after-question-mark-light.png) |
| 14 | Esc | The list closes. | [14](img/10/14-keys-closed-light.png) |

**Count.** Leaving and coming back is **two keys** (⌥⌘0, Esc) and two
changes of screen, and the typed words survive it. By the long way
round (Esc, Esc, Esc, then ⌘K, eleven letters, Return) it is fifteen
keys and four changes of screen, and they do not.

**Mouse.** None needed.

## Across a quit (from the source, not run)

- **Decisions are kept.** Each one is written to the store as it is
  made; `start_workflow` reopens today's set where it stood and marks
  anything dealt with elsewhere in the meantime
  (`crates/kaluta-core/src/workflows.rs:522–582`).
- **Words being typed are lost.** A reply, a note and a task form live
  only in the workflow session in memory (`WorkflowSession.swift`); a
  reply is not saved as a draft until it is sent. Quitting flushes held
  sends and nothing else (`AppDelegate.swift:70`).
- **Where the app reopens depends on the last key used to leave.** If
  the user went to Mail at any point today, the next launch opens on
  the mail window (`AppModel+Workflows.swift:31–42`, "remembered for
  the rest of the day"), where nothing says a set is half done. If not,
  it opens on the Dashboard and the card says "In progress"
  (`StartScreenView.swift:315`).
- **The session itself is not restored.** The user is never put back
  inside the workflow; they must start it again and it resumes.

## Findings

| Id | Sev. | Finding | Where | Rests on |
|---|---|---|---|---|
| J10-1 | 3 | **One Esc too many throws away a half-written reply.** Esc is how the user comes back from the mail window (step 5), and the very next Esc is *Cancel*, which discards what was typed without asking and without an undo. Nothing was ever saved as a draft. The key that returns to the work and the key that destroys it are the same key, pressed once more. | workflow reply screen | pictures 05, 06; `AppModel+Workflows.swift:834–837` |
| J10-2 | 3 | **The mail window does not know a workflow is open.** Left mid-sentence, it shows the Inbox as if nothing were pending: the sidebar's Dashboard row says only "Esc", there is no "Tasks · 2 of 3", no mark that a reply is waiting to be finished. If the user stays a while, or quits from here, the half-done set is found only by going to the Dashboard and reading a grey "In progress". | mail window | pictures 03, 04, 08 |
| J10-3 | 2 | **Coming back selects everything typed.** After ⌥⌘0 and Esc the field has focus with all its text selected, so the first letter of the next word replaces the sentence. | workflow reply screen | picture 05 |
| J10-4 | 2 | **Esc still navigates, and now goes four different places from one screen.** From the reply: to the task (cancel). From the task: to the Dashboard. From the Dashboard: to the mail window. From the mail window: back to the Dashboard, or, if a workflow is open behind it, into the workflow. What Esc will do depends on history the screen does not show. | everywhere | pictures 05 to 08; `MainWindow.swift:38–44`; `AppModel+Workflows.swift:919–930` |
| J10-5 | 2 | **The key list says "Back to Mail"** for Esc while the button above it says "‹ Dashboard Esc", and Esc goes to the Dashboard. | key list | picture 12; `WorkflowKeysView.swift:40` |
| J10-6 | 2 | **"? Show or hide these keys" does not hide them.** With the list open a second ? did nothing in two runs; only Esc (or the Done button) closed it. While it is open every workflow key is dead: in an exploratory run m, e, l and s were all swallowed. The list's own handler for ? is on a view that does not have focus. It may be the harness's way of sending the key; a click on *Done* was not tried, since harness clicks are unreliable. | key list | pictures 12, 13, 14; `WorkflowKeysView.swift:96–99` |
| J10-7 | 2 | **"In progress" is the only resume cue and it is the faintest thing on the card:** eleven-point grey, after the count, before the estimate. The card does not say how far ("1 of 3 done") or offer *Continue*; its key is still the bare digit. | Dashboard | pictures 07, 11 |
| J10-8 | 2 | **A quit loses typed words and may reopen on the wrong half.** See above. Nothing warns on quit that a reply is unsent. | quit | source only: `AppDelegate.swift:70`; `AppModel+Workflows.swift:31–42` |
| J10-9 | 1 | **Two keys one digit apart do opposite things.** ⌘0 leaves the workflow and closes its session view; ⌥⌘0 leaves it open behind the mail. Neither is shown on screen anywhere in the workflow; the header offers only Esc. | View menu | pictures 03, 11; `KalutaApp.swift:233–236` |
| J10-10 | 1 | **The reply field's help is a forty-word paragraph** explaining three keys, set in grey above the field; the same three keys are on the bar below. | workflow reply screen | picture 02 |

## November's findings for this job

| November | Now |
|---|---|
| F4 (3) One place has three names, and the button to it a fourth. | **Fixed, bar one string.** The back button reads "‹ Dashboard Esc" (picture 01) and the end screen "Back to the Dashboard" (`WorkflowHostView.swift:1197`). The key list still says "Back to Mail" (J10-5). |
| F2 (3) Starting a workflow from ⌘K in the mail window shows nothing. | **Fixed.** Pictures 09 and 10: the window goes to the workflow and resumes it (`MailCommand.swift:76–79` now calls `showStart()` first). |
| F3 (3) ⌘0 is bound twice. | **Fixed.** ⌘0 went to the Dashboard from the mail window (picture 11); Window › Mail keeps ⌘0 only when the mail window is not the key window (`KalutaApp.swift:223–226`). |
| F23 (2) Esc navigates. | **Confirmed**, and one case worse: with a workflow open behind the mail window, Esc re-enters it (J10-4), which is what makes J10-1 possible. |
| (2) Nothing in the mail window says a set is half done. | **Confirmed** (J10-2). |

## What is good

The two-key round trip works and keeps the words: ⌥⌘0 out, Esc back,
the cursor in the field. A set survives leaving, the palette, and (from
the source) a quit; decisions made elsewhere in the meantime are
reconciled when it resumes. The Dashboard's count drops as work is
done (3 to 2).

## Campaign readiness

A campaign is the longest job the app will have: started one day,
returned to every day for a week or two, by someone who is interrupted
constantly.

| A campaign needs of this surface | Today |
|---|---|
| To be left at any point without loss | Decisions, yes. Words being typed, no: one Esc or a quit loses them (J10-1, J10-8). A campaign's message and its follow-up text are exactly the words that must not be lost; they need saving as they are typed. |
| To be visibly "open" from wherever the user is | No. The mail window shows nothing (J10-2); the Dashboard shows a grey "In progress" (J10-7). A campaign running for ten days needs a standing place in the sidebar or on the Dashboard with its state on it. |
| To resume where it was | Yes within a day, by starting the workflow again. A set is a day's: tomorrow's is built afresh. A campaign's daily round fits that; the campaign itself (who was asked, when) must outlive the day, and nothing in the workflow store does. |
| A stop that is safe | Esc is overloaded (J10-4). Pausing or leaving a campaign mid-send must not share a key with discarding. |
| To look something up mid-round and return | **Yes**: ⌥⌘0 and Esc, two keys. This should be kept and shown on screen. |
