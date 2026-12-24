# 13. Answer twenty messages of one kind, each with its own paragraph

**The job.** Twenty people have written in about the same thing (they
answered an ask, or all want the same form). Each gets a reply that is
mostly the same and partly about them. The user wants to say once what
every reply must hold ("offer no call before agreement"), read a few,
and send the lot.

**Where:** the Replies workflow; a label or a search in the mail window
as the set; Kaluta's column; the Writing Guide.

**How it was walked.** `walks/13-batch-replies.walk`, pressed on the
build Mac on the demo mailbox with fake agents, at 1200 by 760, light.
The demo's six conversations waiting on an answer stand in for the
twenty, and its `Customers` label for "the set". Not reached: snippets
in the workflow's editor (the demo has none and the editor has no way
to insert one), and the Writing Guide changing a draft (the fake agent
does not read it). Dark pictures of the same screens are in the atlas
(`img/atlas/wf-replies-dark.png`, `wf-replies-say-dark.png`).

On a real mailbox the waits on a model are: the **ready answers**, in
the background, one conversation a turn and at most forty a day
(`crates/kaluta-core/src/reply_answers.rs:22–24`), so twenty are twenty
turns before the workflow is worth opening; **Tell Kaluta what to
say…** and **Tell Kaluta what to change…**, one turn each, in front of
the user, per reply; and Kaluta's column drafting for a selection, one
turn that makes up to twenty drafts.

## The steps

| # | Keys | What happens | Picture |
|---|---|---|---|
| 1 | Esc, (wait) | Dashboard. Replies reads "6 waiting on your answer · about 12 min". | [01](img/13/01-dashboard-light.png) |
| 2 | 2 | Replies, 1 of 6. "2 answers ready"; the main button reads *Reply · 2 answers ready*. | [02](img/13/02-replies-first-light.png) |
| 3 | Return | Kaluta's answers: 1 *Yes*, 2 *Not this week*, each a whole email shown in a line; `/` to say something else. | [03](img/13/03-answers-light.png) |
| 4 | 1 | The email, editable, with "You chose: Yes". Under it *Shorter*, *Warmer* and a field, "Tell Kaluta what to change…". | [04](img/13/04-email-light.png) |
| 5 | Tab, then typing "Offer no call before agreement" | Meant for the field. **It goes into the email**, after the signature. | [05](img/13/05-tell-light.png) |
| 6 | Return | A new line in the email. Nothing is asked of Kaluta. | [06](img/13/06-changed-light.png) |
| 7 | ⌘Return | Sent as it stands, with the instruction in it. The next item is on screen; Kaluta "has not looked at this one yet". | [07](img/13/07-next-light.png) |
| 8 | Esc, m, / `label:Customers` Return, Tab Tab ⌘A | The label as a set, all rows selected. No count; "No Message Selected". | [08](img/13/08-label-as-set-light.png) |
| 9 | ⌘K "Draft a reply to each of these" Return | Kaluta's column opens: "Read a thread", "Wrote a draft", and one sentence naming one person. | [09](img/13/09-kaluta-one-draft-light.png) |
| 10 | ⌘4 | Drafts. "No Conversations". | [10](img/13/10-drafts-light.png) |

**Count for the walk:** 92 keys, of which 75 are typed text (the
instruction, the search, the request to Kaluta); 9 changes of screen or
mode; no mouse used, and one place where it was needed and not known to
be (step 5).

**Count for the job, the way that works:** where a ready answer fits,
three keys a reply (Return, a digit, ⌘Return): **62 keys for twenty**.
Where each needs its own paragraph: Return, `/`, the paragraph, Return,
a wait, ⌘Return: four keys, the typing and a wait on a model, twenty
times, with the standing instruction typed again each time.

## Where today's app gives out

1. **Choosing the twenty.** Replies takes what Kaluta judged to need an
   answer from the last fourteen days of the Inbox
   (`crates/kaluta-core/src/workflows.rs:22`, `:791`;
   `crates/mail-store/src/workflows.rs:365`). It cannot be opened on a
   label or a search, so the twenty are mixed with everything else
   owed, and any already archived are not there at all.
2. **Saying it once.** There is nowhere to give an instruction that
   holds for this batch. The nearest is a Writing Guide rule: it is
   permanent and for all mail to that audience, it is made on another
   screen (*Teach Kaluta*, or the Writing Guide), and it reaches only
   drafts written after it: ready answers already written are kept
   until the conversation changes (`reply_answers.rs:7–8`), so the
   twenty in front of the user are the ones it misses.
3. **Saying it per reply.** The field for it is on the email screen and
   cannot be reached from the keyboard: the cursor starts in the email,
   Tab types a tab, and `/`, the key for "tell Kaluta" one screen
   earlier, types a slash (steps 5 to 7). At step 3 `/` does work, but
   that discards the ready answer and starts from what the user says.
4. **The selection as the set.** Asking Kaluta to draft for a selection
   is the one place a set of the user's choosing can be handed over.
   What comes back is a sentence in a column. The drafts cannot be
   stepped through, read against the mail they answer, corrected as a
   group or sent as a group; each is opened from Drafts and sent
   singly. An agent's own send is one approval at a time by design
   (spec §10.4), and an unanswered approval lapses in ten minutes
   (`crates/kaluta-core/src/agents/approvals.rs:19`).
5. **Review, then send.** There is no "these twenty are ready; here are
   three to read; send the rest". Every reply is read or sent blind,
   one screen each.

**The least the app would need:** Replies opened on a set the user
names (a label, a search, a selection); an instruction field on that
set that every draft in it is written or rewritten under, and that ends
with the set; the drafts Kaluta makes for a set shown as that set, in
the workflow's own review-and-send screen; and a key for the
instruction field wherever it is drawn.

## Findings

| Id | Sev. | Finding | Where | Rests on |
|---|---|---|---|---|
| J13-1 | 4 | **An instruction to Kaluta is sent to the recipient.** On the email screen the field "Tell Kaluta what to change…" has no key. Tab from the email types into the email, `/` types a slash, Return adds a line; ⌘Return then sends the instruction as part of the message. The field is 14 points below the text it would change and looks like the next stop. | Replies, email screen | pictures 05, 06, 07; `WorkflowWriteView.swift:537–561` (no shortcut, no focus move) |
| J13-2 | 3 | **Replies cannot be opened on a chosen set.** No label, search or selection can be the workflow's set; it is always "everything owed in the Inbox, fourteen days". | Replies | `kaluta-core/src/workflows.rs:22`, `:791`; `mail-store/src/workflows.rs:365` |
| J13-3 | 3 | **A standing rule cannot be given for a batch.** The Writing Guide is the only standing instruction; it is permanent, and answers already written do not change when it does. Nothing on the answers screen says which guide they were written under beyond "Written ahead with your writing guide". | Replies; Writing Guide | picture 03; `reply_answers.rs:7–8`, `:152` |
| J13-4 | 3 | **Drafts made for a selection have nowhere to be reviewed.** Kaluta reports in a sentence; the drafts are loose in Drafts, one window each, with no tie to the request that made them. | Kaluta's column; Drafts | pictures 09, 10 |
| J13-5 | 2 | **In the demo the draft Kaluta says it wrote is not there.** "It's in Drafts for you to review before sending", and Drafts says "No Conversations". The fake agent also drafts for one of the selected conversations only. On a real account this may differ; in the pictures the app contradicts itself. | Kaluta's column; Drafts | pictures 09, 10; `agents/demo_agent.rs:348` |
| J13-6 | 2 | **Ready answers are a line of grey text each,** cut off at one line, on cards whose title is the option ("Yes"). The part that matters in a batch, the paragraph that differs, cannot be read before choosing. | Replies, answers | picture 03 |
| J13-7 | 2 | **With Kaluta's column open the window no longer fits.** Sidebar names are cut ("Dashbo…", "Writing Gu…", "What Kaluta Kn…", "Marked Imp…"), and the reader is 345 points wide. | mail window, 1200 wide | picture 09 |
| J13-8 | 2 | **Snippets do not exist in the workflow's editor.** The composer's `/` picker is not here; the one stock of ready paragraphs cannot be used where replies are written fastest. | Replies, email screen | `WorkflowWriteView.swift:537` (a plain text editor); pictures 04, 05 |
| J13-9 | 1 | **The conversation is cut through by the header.** The date line and the links scroll half under the progress bar and stay there. | Replies, email screen | pictures 04 to 06 |
| J13-10 | 1 | **A selection has no count and the reader says "No Message Selected"** with twenty selected. | mail window | picture 08 |
| J13-11 | 1 | **"Reply all" is dimmed with no reason given** on a message from one person. | Replies | picture 02 |

## November's findings for this job

November's page 3 is *Reply to three of varying difficulty*.

| November | Now |
|---|---|
| F8 (3) "Not yet looked at" is not told from "nothing to suggest". | **Fixed** in Replies: "Kaluta has not looked at this one yet" (picture 07). |
| F5 (3) The field for the assistant is called by its backend's name. | **Fixed** here: "Tell Kaluta what to change…", "Kaluta's answers". The field has no key: J13-1. |
| F9 (2) The primary button sends notes as they are. | **Not checked**: the walk chose a ready answer, which is shown as an email before it goes. |
| F6 (3) A reply ends differently in the workflow and the mail window. | **Not checked** here; the composer now has *Send and Archive* (`ComposerView.swift:266`). |
| F12 (2) The toolbar is ten or more unlabelled icons. | **Confirmed** (picture 08: eleven, two of them near-identical boxes). |

## What is good

Three keys to answer a message with an email already written in the
user's manner is the fastest thing in the app, and the answers screen
names the guide they were written under and links to it. "You chose:
Yes · Change" keeps the way back in view. This is the review-and-send
screen a campaign's replies need; what is missing is the choice of what
goes through it and a way to speak to all of it at once.

## Campaign readiness

| A campaign needs of this surface | Today |
|---|---|
| The replies to one campaign as a set | no (J13-2) |
| Each reply classified (yes, no, a question, away) | options and a reason per conversation exist (`kaluta-core/src/triage.rs:79–107`); no class the user can filter by |
| A rule for every unsent draft, changed mid-batch | no (J13-3) |
| A draft per reply, written ahead | **yes**, forty a day, one turn each |
| Read a sample, send the rest | no; one at a time |
| The person's name and their own paragraph | yes, written by Kaluta per message |
| Undo, and a record of what went | Sent only |
