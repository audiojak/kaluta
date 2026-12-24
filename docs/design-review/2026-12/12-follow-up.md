# 12. Four days later, write again to those who have not answered

**The job.** Thirty people were sent the same ask four days ago. Find
the ones who have not answered and write to each again, on the thread
they were first written to on, without writing to anyone who has.

**Where:** the Waiting on others workflow; the `Waiting` label, search
and Sent in the mail window.

**How it was walked.** `walks/12-follow-up.walk`, pressed on the build
Mac on the demo mailbox with fake agents, at 1200 by 760, light. The
demo has no campaign, so its fourteen unanswered sent conversations
stand in for the thirty. Not reached: a message sent to many people at
once and then answered by one of them, a bounce, and an answer under a
new subject; what the app does with each is read from the source and
marked so. Walk pictures are light only (the harness cannot switch the
walked app to dark); the workflow's dark form is in the atlas,
`img/atlas/wf-waiting-dark.png`.

Fake agents answer at once. On a real mailbox there are two waits on a
model, both in the background and neither on screen: the **waiting
check**, once a day, ten sent messages a prompt
(`crates/kaluta-core/src/waiting.rs:24`, `:218`), and the **nudges**
job, five waits a prompt, when an item joins the workflow (`:366`,
`:432`). Choosing a nudge that is already written costs no wait.
*Tell Kaluta what to change…* on the email is a third, in front of the
user.

## The steps

| # | Keys | What happens | Picture |
|---|---|---|---|
| 1 | Esc | The writing-guide dialog goes; the Dashboard. *Waiting on others* is dimmed and reads "Nothing waiting". | [01](img/12/01-dashboard-at-launch-light.png) |
| 2 | (wait 45 s) | The check has run. The card now reads "14 with no answer · about 5 min"; the headline has gone from 26 minutes to 32. | [02](img/12/02-dashboard-after-check-light.png) |
| 3 | 4 | Waiting on others, 1 of 14. A rail lists who is waited on and for how many days, longest first; the item shows "Waiting on Casey Tanaka · 13 days" and Kaluta's reason. | [03](img/12/03-waiting-light.png) |
| 4 | Return | *Nudge*: three follow-ups written ahead (Gentle nudge, Offer a call, Set a date). | [04](img/12/04-nudges-light.png) |
| 5 | 1 | The first as an editable email, to the same person, on the same conversation. | [05](img/12/05-nudge-email-light.png) |
| 6 | ⌘Return | Sent. The rail strikes the name through ("Nudged") and the next item is on screen. | [06](img/12/06-next-light.png) |
| 7 | Esc, m | Dashboard, then the mail window. | |
| 8 | / `label:Waiting` Return | Every conversation carrying the label, as search results. The nudge just sent is at the top, still labelled. | [07](img/12/07-label-waiting-light.png) |
| 9 | Tab Tab ⌘A | All of them selected. The reader still says "No Message Selected". | [08](img/12/08-all-selected-light.png) |
| 10 | r | Nothing. No window, no sound, no word. | [09](img/12/09-reply-with-many-light.png) |
| 11 | ⌘3 | Sent, with the nudge at the top under the other person's name. | [10](img/12/10-sent-light.png) |

**Count for the walk:** 27 keys (15 of them the search), 7 changes of
screen or mode, no mouse.

**Count for the job:** through the workflow, 2 keys to get there and
then 3 a person (Return, 1, ⌘Return) with two changes of screen each:
**92 keys and 60 screen changes for thirty**, if every ready follow-up
is sent unread. There is no shorter way: step 10 is the attempt at one.

## Where today's app gives out

1. **Finding the thirty.** The workflow's rail *is* a list of people
   who have not answered, with days, and it is the best thing in this
   job. But it is every wait in the mailbox, longest first. Nothing
   narrows it to one subject, label or search, so the thirty are mixed
   in with whatever else is unanswered. In the mail window
   `label:Waiting subject:"…"` does narrow it, and gives a list with no
   count that cannot be acted on as one (steps 8 to 10).
2. **If the ask went as one message to thirty** (To or Bcc), the job
   stops here. A wait belongs to a conversation, not to a person
   (`crates/mail-store/src/waiting.rs:136`). The one conversation has
   one wait, named after its first To recipient (`:259`); the first
   answer from any of the thirty ends it for all of them (`:179`); Bcc
   recipients are not looked at when deciding whether it was sent to a
   person (`:44`). *From the source, not run.*
3. **If the ask went as thirty messages**, each has its own wait and
   steps 3 to 6 work, one at a time. Each person's follow-up is written
   separately by Kaluta, three to choose from: thirty different texts
   where the user wants one.
4. **"Four days"** is not something the user can say for this set. The
   delay before a wait joins the workflow is one setting for the whole
   account (1 to 30 days, 3 by default; `waiting.rs:11`). The check
   reads only what was sent before today began, at most 100 messages a
   day, and judges each for whether it expects an answer
   (`crates/kaluta-core/src/waiting.rs:26`, `:218–226`): a wave of four
   hundred would take four days to be read at all.
5. **Someone who answered under a new subject** is still waited on and
   would be nudged; **a bounce in the thread** ends the wait as
   "Answered" (finding J12-4, J12-5).

**The least the app would need:** a wait per recipient rather than per
conversation (or sends made one conversation a person, so the existing
wait is enough); Waiting on others opened on a set (a label, a search,
a campaign) instead of on everything; one follow-up text for the set,
with the person's name in it, read on a sample and then sent to the
rest; answers matched by person as well as by thread; bounces told
apart from answers.

## Findings

| Id | Sev. | Finding | Where | Rests on |
|---|---|---|---|---|
| J12-1 | 4 | **One message to many people is one wait.** It is named after the first recipient, ended by the first answer from anyone, and blind to Bcc. Who of thirty has not answered cannot be known. | Waiting on others | `mail-store/src/waiting.rs:44`, `:136`, `:179`, `:259`; not run |
| J12-2 | 3 | **A follow-up can only be sent one conversation at a time.** With several selected, `r` and the toolbar's Reply do nothing and say nothing; the workflow has no "the same to all of these". Thirty follow-ups are 92 keys and thirty separately written texts. | mail window; workflow | pictures 08, 09; `AppModel.swift:1272` |
| J12-3 | 3 | **The workflow cannot be opened on a set.** It shows all fourteen waits; nothing filters by subject, label or search. | Waiting on others | picture 03 |
| J12-4 | 3 | **A bounce is an answer.** Any message in the thread not from the user ends the wait and takes the label off; a delivery failure is one. The person drops out of the list as "Answered". | Waiting on others | `mail-store/src/waiting.rs:179–186`; `:19` knows the sender's name but only for recipients; not run |
| J12-5 | 3 | **An answer outside the thread is not an answer.** Someone who replies in a new message, or under a changed subject that the mail service threads apart, stays on the list and is offered a nudge. | Waiting on others | `mail-store/src/waiting.rs:179–186`; not run |
| J12-6 | 2 | **The wait before following up is one number for everything,** and a large send is read slowly: 100 sent messages a day, only those sent before today. | Settings; background | `mail-store/src/waiting.rs:11`; `kaluta-core/src/waiting.rs:26`, `:218` |
| J12-7 | 2 | **"Nothing waiting" is shown before Kaluta has looked.** At launch the card is dimmed with "Nothing waiting"; 45 seconds later it has fourteen. Nothing in between says a check is running. When the figures arrive the headline changes and a new line pushes the *Next* card down by about 28 points. | Dashboard | pictures 01, 02 |
| J12-8 | 2 | **No count anywhere in the mail window.** Search results have a title ("Search Results") and no number; a selection of every row leaves the reader on "No Message Selected". A list of non-responders can be counted only by eye and by scrolling. | mail window | pictures 07, 08 |
| J12-9 | 2 | **The label and the workflow are two different sets,** and the list does not say which rows are due. The label goes on when the check judges a message; the workflow takes it after the delay. Rows carry a grey *Waiting* chip and no age. | mail window | pictures 03, 07 |
| J12-10 | 2 | **The same two actions are drawn two ways.** In Waiting on others, Reply all and Forward are icons with a keycap, the first dimmed with nothing to say why; in Replies they are the words "Reply all" and "Forward". | workflows | picture 03 against [13](13-batch-replies.md)'s picture 02 |
| J12-11 | 1 | **The conversation scrolls under the header with no edge.** On the answers and the email screens the card's top and the subject line are cut through by the progress bar ("Budget update" in picture 05). | workflow writing screens | pictures 04, 05 |
| J12-12 | 1 | **Sent's only figure is "67 unread",** and its rows are conversations under the other person's name, ordered by their latest message. It is not a list of what was sent. | mail window | picture 10 |

## November's findings for this job

November had no page for this job; the nearest is job 7 (*Check what is
being waited on and chase one*).

| November | Now |
|---|---|
| (2) Waiting cannot be seen from the mail window. | **Fixed in part.** Rows carry a *Waiting* chip (picture 07). They do not say for how long, which is J12-9. |
| (2) Three near-identical ideas (waiting, a watch, a reminder). | **Not checked** in the walk. *Tell Me When They Reply* and *Remind Me…* are both still in the list's menu (`ThreadListView.swift:288–293`). |
| F8 (3) Kaluta's suggestions have no "not yet" and no "none". | **Confirmed** for this workflow (J12-7). Replies now has the line ("Kaluta has not looked at this one yet"); Waiting does not. |

## What is good

The rail in picture 03 is the list the job asks for: names, days,
longest first, struck through as each is dealt with. The follow-up goes
on the same conversation, restarts the wait and keeps the label (picture
07, first row). An answer takes the person off the list with nobody
doing anything. A campaign's follow-up wave is this workflow given a set
to work on and a way to say one thing to all of it.

## Campaign readiness

| A campaign needs of this surface | Today |
|---|---|
| Who has not answered, per person | per conversation only (J12-1) |
| The list for one campaign | no; every wait together (J12-3) |
| The same follow-up to all, with a name in it | no; one text a person, each written afresh (J12-2) |
| On the same thread | **yes** |
| Not to anyone who has answered | yes inside the thread; no outside it (J12-5); a bounce counts as an answer (J12-4) |
| When: N days after the first send | one delay for the whole account (J12-6) |
| What was sent in this wave | "Nudged" in the rail until the set ends; after that, Sent |
