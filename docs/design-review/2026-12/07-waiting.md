# 7. Check what is being waited on and chase one

**The job.** See who has not answered the user, pick one, and write to
them again; and find out whether the same can be seen from the mail
window.

**Where:** the Dashboard's *Waiting on others* card, the Waiting on
others workflow, and in the mail window the `Waiting` label, *Tell Me
When They Reply* and *Remind Me*.

## How it was walked

`walks/07-waiting.walk`, pressed on the build Mac on the demo mailbox
with fake agents, 1200 by 760, one launch. Two exploratory runs came
before it; nothing is cited from them.

What could not be reached:

- **Dark.** The harness cannot switch the walked app to dark (see
  [01](01-morning.md)); the workflow's dark form is the atlas's
  `img/atlas/wf-waiting-dark.png`, which shows it empty.
- **An answer arriving.** The demo's waits are never answered, so
  "Answered · off the list" in the rail is read from the source
  (`WorkflowHostView.swift:870–880`), as is a wait with no follow-up
  written yet.
- **The end of the set.** Fourteen items; the walk dealt with three.
- **The contact page's *Waiting on them* section**
  (`ContactPageView.swift:443`): the walked demo has no contacts (see
  [08](08-knowledge.md)).

Job [12](12-follow-up.md) walks the same workflow for thirty people at
once. This page is about one chase and about what the surface shows;
where the two agree the finding is given once, there, and pointed to.

**Waits on a model.** Fake agents answer at once. On a real mailbox
both waits are in the background and neither is on screen: the daily
**waiting check**, ten sent messages a prompt
(`crates/kaluta-core/src/waiting.rs:24`, `:218`), and the **nudges**
job that writes up to three follow-ups for each wait as it joins the
workflow (`:366`, `:432`). A nudge already written costs no wait. If
none is written yet, Return asks "What do you want to say?" and the
reply is a model call in front of the user; so are *Shorter*, *Warmer*
and *Tell Kaluta what to change…* on the email.

## The steps

| # | Keys | What happens | Picture |
|---|---|---|---|
| 1 | Esc | The launch dialog goes. The Dashboard's *Waiting on others* card is dimmed and reads "Nothing waiting". | [01](img/07/01-dashboard-at-launch-light.png) |
| 2 | (45 s) | The background check has run. The card now reads "14 with no answer · about 5 min"; the headline has gone from 26 minutes to 32 and two new lines have pushed everything down. | [02](img/07/02-dashboard-after-check-light.png) |
| 3 | 4 | Waiting on others, 1 of 14. Left, a rail of names with days, longest first. Right, a chip "Waiting on Casey Tanaka · 13 days", Kaluta's reason ("It asks them something."), and the user's own last message as a card. | [03](img/07/03-waiting-light.png) |
| 4 | c | The one earlier message opens as a single grey line above the user's. | [04](img/07/04-conversation-light.png) |
| 5 | Esc, Return | Esc folds the conversation. Return is *Nudge*: the rail goes, the message scrolls up, and three follow-ups written ahead are listed under "Kaluta's answers": Gentle nudge, Offer a call, Set a date. | [05](img/07/05-nudges-light.png) |
| 6 | 2 | *Offer a call* as an editable email to Casey Tanaka, with *Shorter*, *Warmer* and a field to tell Kaluta what to change. | [06](img/07/06-nudge-email-light.png) |
| 7 | ⌘Return | Sent. The rail is back, Casey Tanaka is struck through with a tick and "Nudged", and item 2 of 14 is on screen. No notice. | [07](img/07/07-sent-next-light.png) |
| 8 | l | *Check again*: "Check again when?" with five choices, 1 to 5. | [08](img/07/08-check-again-light.png) |
| 9 | 1 | Tomorrow. A notice: "Check again tomorrow · Undo ⌘Z". The rail strikes Casey Silva through, ticks it, and says "Check again later". | [09](img/07/09-checked-light.png) |
| 10 | e | *Let it go.* "No longer waiting on Skyler Novak · Undo ⌘Z"; the rail says "Let go". | [10](img/07/10-let-go-light.png) |
| 11 | ⌘Z | Skyler Novak is back as the current item, 3 of 14. | [11](img/07/11-undone-light.png) |
| 12 | Esc | The Dashboard. The card reads "12 with no answer · In progress · about 4 min". | [12](img/07/12-dashboard-light.png) |
| 13 | m, ⌘K `go to waiting` Return | The mail window on the `Waiting` label. The nudge just sent is the first row. | [13](img/07/13-waiting-label-light.png) |
| 14 | j | The first row opens: three messages, the nudge last. | [14](img/07/14-row-light.png) |
| 15 | ⌘K `tell me` | The palette offers *Tell Me When They Reply* on a conversation Kaluta is already waiting on. | [15](img/07/15-palette-watch-light.png) |
| 16 | Return | A notice: "Kaluta will tell you w…ers this conversation · Undo ⌘Z". The row does not change. | [16](img/07/16-watching-light.png) |
| 17 | b | *Remind Me*: "Remind you when?" over the same row. | [17](img/07/17-remind-light.png) |

**Count for the job** (see who, chase one): Esc, 4, Return, 2,
⌘Return. **Five keys, four changes of screen** (Dashboard, item,
answers, email, next item), no mouse, once the check has run. Each
further chase is three keys.

**Count for the walk:** 39 keys, 22 of them typed into the palette.

**Mouse.** None was needed. Nothing in the workflow lacks a key. In
the mail window the `Waiting` label has no key of its own; the palette
reaches it by name.

## Findings

| Id | Sev. | Finding | Where | Rests on |
|---|---|---|---|---|
| J07-1 | 3 | **In the mail window the list of waits does not say who is waited on.** A row is headed by the other person only if they have written in the conversation; where they never have, it is headed "Me" (rows 3 and 4) and the person the user is waiting for is not on the row at all. No row says for how long. The list has a title, "Waiting", and no count. | mail window, `Waiting` label | picture 13 |
| J07-2 | 3 | **"Nothing waiting" is said before Kaluta has looked.** For the first half-minute the card is dimmed and says so; the workflow, opened then, shows a ticked ring and "Nothing waiting here." with *Next: Weekly reading*. Forty-five seconds later there are fourteen. Nothing says a check is due, running or done, or when the last one was. On a real mailbox the check is once a day. | Dashboard; workflow | pictures 01, 02; `StartScreenView.swift:299`; `WorkflowHostView.swift:1215` |
| J07-3 | 3 | **What was done about a wait leaves no trace after today.** "Nudged", "Let go" and "Check again later" are in the rail until the set ends. After that a nudge is a message in Sent; a wait let go, or put off until next week, is nowhere. The core keeps a log of every check and every ended wait (`waitingLog`); no view reads it. *Who did I chase last week, and who did I give up on* cannot be answered. | workflow | pictures 09, 10; `CoreClient.swift:1067`, called from nowhere |
| J07-4 | 2 | **Three outcomes, one mark.** Nudged, put off and let go all get a green tick and a strike-through; only eleven-point grey text under the name tells them apart. A wait put off until tomorrow is not finished and is drawn as if it were. | workflow rail | picture 10 |
| J07-5 | 2 | **The rail says who and how long, never what about.** Items 1 and 2 are two people sent the same subject ("Budget update"); in the rail they are two names. Someone with two unanswered conversations would be the same name twice. | workflow rail | pictures 03, 07 |
| J07-6 | 2 | **Three ways to wait, and they do not know about each other.** On a conversation Kaluta is already waiting on, the palette offers *Tell Me When They Reply* and takes it; `b` then offers a reminder on top. None of the three leaves a mark on the row, and the watch's notice is cut in the middle: "Kaluta will tell you w…ers this conversation". | mail window | pictures 15, 16, 17 |
| J07-7 | 2 | **The follow-up is sent with no notice.** *Check again* and *Let it go* each get a notice with Undo. The send, the one action here that reaches another person, shows none three seconds after; the rail's "Nudged" is the only sign. Whether a held send's *Undo Send* notice came and went sooner was not caught. | workflow | picture 07 against 09 and 10 |
| J07-8 | 2 | **"Check again when?" draws its first choice twice.** A stray row "1 Tomorrow" in body type sits between the heading and the five buttons, the first of which is "Tomorrow 1". It reads as a list of one followed by a different list. | workflow | picture 08; `WorkflowHostView.swift:616` |
| J07-9 | 1 | **The follow-ups are headed "Kaluta's answers"** and the line under says "before it goes". They are not answers to anything; the bar's word is *Nudge*. | workflow | picture 05 |
| J07-10 | 1 | **The earlier message opens as one clipped grey line** and cannot be read in full without *Open the email*. The message that matters for a chase, what they last said, is the hardest to read. | workflow | picture 04 |
| J07-11 | 1 | **Reply all is a dimmed icon with a dimmed keycap** and nothing to say why; beside it Forward is an icon too, where Tasks and Replies use words. | workflow bar | picture 03; the same as J12-10 |

Also true here and given in [12](12-follow-up.md): the workflow cannot
be opened on a set (J12-3); one message to many people is one wait
(J12-1); a bounce counts as an answer (J12-4).

## November's findings for this job

| November | Now |
|---|---|
| (2) Waiting cannot be seen from the mail window. | **Fixed in part.** Waited-on conversations carry a `Waiting` label, reachable from the palette and by search (picture 13), and rows elsewhere show it as a chip (seen in an exploratory run and in [04](04-find.md)). The "waiting 4 days" November asked for is still missing, and inside the label's own list neither the person nor the age is shown (J07-1). |
| (2) Three near-identical ideas: waiting, a watch, a reminder. | **Confirmed**, and now seen stacked on one conversation (J07-6). |
| F8 (3) Whether Kaluta has checked yet is not shown. | **Confirmed** for this workflow (J07-2). Triage and Replies now say "Kaluta has not looked at this one yet" (`WorkflowHostView.swift:1141`); Waiting's empty state is unchanged. |

## What is good

Five keys from launch to a follow-up sent on the right conversation, in
the user's voice, with the earlier mail in view; the choice of three
tones; *Check again* with its own dates; undo on the two decisions that
are only Kaluta's bookkeeping. The rail is a real list of people with
ages, longest first. This is the nearest thing in the app to a
campaign's follow-up round and most of it should be kept.

## Campaign readiness

A campaign's follow-ups are this surface asked to work on one set of
people instead of on everything.

| A campaign needs of this surface | Today |
|---|---|
| A state per person: asked, answered, chased once, chased twice, given up | Three of these exist for a day, as grey words in the rail (J07-4); none after it (J07-3). "Chased twice" is not counted anywhere. |
| The list for one campaign | No. One list of every wait, by age (J12-3); two people sent the same ask are not shown as belonging together (J07-5). |
| To see it from the mail window | A label with no names, ages or count (J07-1). |
| The daily round: who answered since yesterday | An answer takes the person off the list silently. That is right for the list and wrong for the round: there is no "3 answered since yesterday", and the answered are not kept (J07-3). |
| To trust that the list is complete | Not while "Nothing waiting" can mean "not checked" (J07-2), and not for a large send: the check reads 100 sent messages a day (J12-6). |
| One follow-up text for everyone, with the name in it | No; three texts a person, written separately. |
| To stop chasing one person without losing them | *Let it go* drops them with a notice and no record. A campaign needs "do not chase again" as a state that stays visible. |
| To chase on the same thread | **Yes**, and with nothing to set up. |

The least it would take: the rail given a heading per set and a line of
subject; the three outcomes drawn differently and kept; a count and an
age on the label's rows, under the other person's name; and one line on
the card and in the empty state saying when Kaluta last checked.
