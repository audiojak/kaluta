# 6. Work today's tasks; make a task from an email

**The job.** Go through what is due today, doing, answering or
putting off each; then, reading mail, turn one conversation into a
task.

**Where:** the Tasks workflow (Dashboard, 3), `t` on a conversation in
the mail window, and the Tasks page in the sidebar.

## How it was walked

`walks/06-tasks.walk`, pressed on the build Mac on the demo mailbox
with fake agents, 1200 by 760, light, two launches: the workflow; then
the mail window and the Tasks page. Harness clicks do not select
sidebar rows, so the Tasks page is reached by Shift-Tab and the arrows;
it has no key and no palette command, so that is a user's keyboard
route too.

What could not be reached:

- **Dark** (see [01](01-morning.md)). The atlas has the workflow, the
  page and the dialog in dark: `img/atlas/wf-tasks-dark.png`,
  `tasks-dark.png`, `task-dialog-dark.png`.
- **⇧T, tasks from many conversations at once,** and the Tasks page's
  `r`, `a`, `f` and Delete. Read from the source
  (`TaskListView.swift`; `AppModel+Tasks.swift`).
- **The wait.** See below.

**Waits on a model.** Fake agents answer at once. On a real mailbox
`t` opens the dialog and then waits for Kaluta's suggestion of a title,
category and date (`AppModel+Tasks.swift:107`; *Ask Again* repeats
it); ⇧T asks about up to twenty conversations in one go. In the
workflow, *Generate a reply* (⌘G) and the two "Or just say" answers
are model calls; *Send and finish the task* with the user's own words
is not. The reason line under each task's title was written ahead, in
the background.

## The steps

| # | Keys | What happens | Picture |
|---|---|---|---|
| 1 | Esc, 3 | Tasks, 1 of 3. A rail groups today's three by category; a pill top right says "2 more later this week". The task has a title, a reason from Kaluta ("Taylor asks whether to start on the offer."), *Add a note*, and the email it came from. | [01](img/06/01-tasks-light.png) |
| 2 | m, a note | A one-line field opens under the title; the bar becomes *Save the note* Return, *Cancel* Esc. | [02](img/06/02-note-light.png) |
| 3 | Return, e | The note is saved; *Done*. A notice "Done: “Decide on the designer offer” · Undo ⌘Z"; the rail strikes it through with a tick; item 2 of 3. | [03](img/06/03-done-light.png) |
| 4 | ⌘Z | Back on the first task, not done, the note still there ("Ask Sam for two slots · Edit the note M"). | [04](img/06/04-undone-light.png) |
| 5 | Return | *Reply.* The rail goes; "What did you decide?", a field, and "Or just say 1 Meet them once more · 2 Start on the offer". *Send and finish the task* is dimmed until something is typed; *Generate a reply* ⌘G is the filled button. | [05](img/06/05-reply-light.png) |
| 6 | a sentence | The filled button is now *Send and finish the task* ⌘Return; the other reads *Generate the email from this*. | [06](img/06/06-typed-light.png) |
| 7 | ⌘Return | Sent as typed. "Task done: “Decide on the designer offer” · Undo ⌘Z"; item 2 of 3. | [07](img/06/07-sent-light.png) |
| 8 | l | *Tomorrow.* "Moved to tomorrow: “Pick a time for board prep”"; the rail strikes it through with a tick and "Tomorrow". Item 3 has no email to answer, so *Done* is the filled button. | [08](img/06/08-tomorrow-light.png) |
| 9 | s | *Skip for now.* The set ends: a ticked ring, "1 left for later.", "1 done · 1 moved to tomorrow", *Next: Weekly reading* Return. | [09](img/06/09-end-light.png) |
| 10 | (new launch) Esc, m, ↓ ↓ ↓, t | In the Inbox, on Avery Kim's conversation: *New Task*, filled in. Title "Reply about Launch date — go or no-go?", category Reply, due today, "When it's done: Reply", and Kaluta's reason, "The sender is waiting for an answer." | [10](img/06/10-new-task-light.png) |
| 11 | Return | Added. The row gains a *Task* chip; the sidebar's Tasks goes from 3 to 4; "Added a task: “Repl…date — go or no-go?” · Undo ⌘Z". | [11](img/06/11-added-light.png) |
| 12 | ↑, t | On a conversation that already has a task, `t` opens *Edit Task* instead. | [12](img/06/12-edit-task-light.png) |
| 13 | Return | Saved unchanged. "Changed “Answer M…on two-year pricing” · Undo ⌘Z". | [13](img/06/13-changed-light.png) |
| 14 | Shift-Tab, ↓ ↓ ↓, Tab, j | The Tasks page: "7 open · 4 due", under Overdue, Today, This Week, No Date. A task is selected; the reader shows the email it came from. | [14](img/06/14-tasks-page-light.png) |
| 15 | c | A *Category* list, 1 to 7, opens over the reader. | [15](img/06/15-category-light.png) |
| 16 | 2, e | The task becomes *Decide*, then is done and leaves the list: "Done: “Pick a time for board prep”". | [16](img/06/16-page-done-light.png) |
| 17 | ⌘Z | It is back, with its new category. | [17](img/06/17-page-undone-light.png) |

**Count for the job.** Three tasks decided with one of them answered:
`3`, Return, the words, ⌘Return, `l`, `s`: **five keys and a
sentence, four changes of screen** (Dashboard, task, reply, task, end).
A task from an email: `t`, Return: **two keys, one dialog.**

**Count for the walk:** 31 keys besides typing, 9 changes of screen
or mode.

**Mouse.** None needed.

## Findings

| Id | Sev. | Finding | Where | Rests on |
|---|---|---|---|---|
| J06-1 | 2 | **A task put off looks finished.** *Tomorrow* gives the rail row the same green tick and strike-through as *Done*; one grey word under it differs. (Waiting on others does the same with its three outcomes, J07-4.) | workflow rail | picture 08 against 03 |
| J06-2 | 2 | **Skipping the last task ends the set with a tick.** The end screen draws a completed ring over "1 left for later." and offers the next workflow or the Dashboard; nothing goes back to the task that was skipped. The header reads "3 of 3" with the third segment unfilled. The last notice sits on top of *Back to the Dashboard*. | workflow end | picture 09; `WorkflowHostView.swift:1234` |
| J06-3 | 2 | **Five numbers for one list.** Dashboard: "3 for today · 2 later this week". Workflow: "1 of 3" and a pill "2 more later this week" (which became 3 without a word when one was moved to tomorrow). Sidebar: Tasks 4 once one is added. Tasks page, at the same moment: "7 open · 4 due". The seventh is a task with no date, which neither the Dashboard nor the workflow counts, and which the workflow did not offer. | Dashboard; workflow; sidebar; page | pictures 01, 09, 14; [07's picture 12](img/07/12-dashboard-light.png) |
| J06-4 | 2 | **The selected task's due date disappears.** On the Tasks page a selected row is solid blue and "Today" is drawn in the same blue. | Tasks page | pictures 14, 17; `TaskListView.swift:159` |
| J06-5 | 2 | **The Tasks page still shows the conversation, not the task.** The note written in step 2, what completes the task, and Kaluta's reason are not on the page; the reader holds the email and the mail toolbar. To see a task's own fields the user opens a dialog (Return). The workflow shows task and email together. | Tasks page | pictures 14, 17 against 04 |
| J06-6 | 2 | **Notices cut the title in the middle and one misreports.** "Added a task: “Repl…date — go or no-go?”" loses the middle of a 38-character title to fit the list column, with the reader's width empty beside it. "Changed “Answer M…on two-year pricing”" is shown after Return on a dialog in which nothing was changed. | mail window | pictures 11, 13; `AppModel+Tasks.swift:221`, `:248` |
| J06-7 | 2 | **A sent reply is announced as "Task done".** The notice after ⌘Return does not say mail went, or to whom, and its *Undo ⌘Z* does not say whether it takes back the task, the send or both. | workflow | picture 07 |
| J06-8 | 2 | **`e` means five things and the key list does not say so.** Done here, Archive in Triage and in the mail window, Accept in Teach Kaluta, Let it go in Waiting on others, Read in Weekly reading. On the Tasks page, inside the mail window, `e` is Done; one row up in the sidebar it archives. | everywhere | picture 16; [10's picture 12](img/10/12-keys-light.png); `WorkflowCommand.swift` |
| J06-9 | 1 | **The category list opens away from the task:** under the reader's Reply and Forward buttons, some 250 points right of the row it changes, covering the email. | Tasks page | picture 15; `TaskListView.swift:50` |
| J06-10 | 1 | **The dialog's chosen category is a slightly darker chip** among seven pastel ones, with no ring or tick, and the chips' keys (1 to 7 on the page) are not offered in the dialog. "When it's done: Reply" does not say what it does. | New Task dialog | pictures 10, 12 |
| J06-11 | 1 | **The Tasks page has no way in but the sidebar.** No key, no "Go to Tasks" in the palette (it lists mailboxes, labels and Contacts), and from the workflow no link to the full list the pill is counting. | mail window | `MailCommand.swift:57`, `:82–84` |

## November's findings for this job

| November | Now |
|---|---|
| (2) E means a different thing in each workflow; worth one sentence in the key list. | **Confirmed** (J06-8). The key list still gives only "E Done". |
| F5 (3) The task dialog names the backend in four places. | **Fixed.** The dialog says *Ask Again* and marks Kaluta's reason with a sparkle (pictures 10, 12); the name comes from one place, now "Kaluta" (`AgentStore.swift:107`). A backend is named only if none is set up (`TaskDialog.swift:223`; not run). |
| (1) The Tasks page shows the conversation, not the task. | **Confirmed**, and raised to 2 now that a task can carry a note the page does not show (J06-5). |
| F1 (3) The reader, as elsewhere. | **Not checked** here; see [03](03-replies.md). The reader's minimum width is now 380 (`MainWindow.swift:136`). |

## What is good

The workflow is the best-made surface in the app. A task shows why it
exists and the mail behind it; one key each for done, tomorrow, skip;
a note without leaving; a reply that takes the user's decision in a
sentence, or one of two decisions Kaluta has guessed, and finishes the
task when it sends. Every decision has an undo that restores exactly
(step 4 kept the note). `t` then Return is as short as making a task
can be, the suggestion is sensible, and a second `t` edits rather than
duplicates.

## Campaign readiness

Replies to a campaign that need more than a line become tasks; the
daily round ends in this surface.

| A campaign needs of this surface | Today |
|---|---|
| A reply turned into a task in passing | **Yes**: `t`, Return, from the mail window. Inside Triage and Replies the same key works. On a real mailbox each costs a wait on a model unless the user types over it. |
| Many at once | ⇧T takes up to twenty conversations and asks a model about all of them (not walked). |
| Tasks kept with the campaign | No. A task has a category, a date and a conversation; nothing ties it to a set, and the Tasks page cannot be narrowed by label, person or search. Forty "call back" tasks from one campaign would sit among everything else under Today. |
| A dependable count of what is left | Not yet (J06-3): the numbers disagree and undated tasks are outside the workflow. |
| "Not now" that is visibly not "done" | No (J06-1). A campaign's round will be mostly deferrals; they need their own mark. |
| To answer and close in one go | **Yes**: *Send and finish the task*. The notice should say the mail went (J06-7). |
