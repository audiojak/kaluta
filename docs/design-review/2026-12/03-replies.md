# 3. Answer what needs a reply

**The job:** go through the conversations waiting on an answer and
send each one, by a starter, by typing, or with Kaluta writing it.

**Where:** the Replies workflow from the Dashboard; then the same kind
of reply from the mail window, in the composer, to compare.

## How it was walked

Pressed on the build Mac with `walks/03-replies.walk`, two launches:
Replies (one reply from a starter, one typed and generated, a skip, an
Undo tried after sending), then the mail window (select, R, type, send
and archive).

What could not be reached:

- **Ready answers.** The demo's fake agents prepare none, so "1–3
  Kaluta's answers" above the bar, the "N answers ready" title and the
  one-key send were never on screen. Read from the source
  (`WorkflowWriteView.swift:283`, `AppModel+Workflows.swift:630`).
- **A wait.** The fake agent answers at once. Where a real model would
  be waited on is listed under the steps.
- **Dark.** The harness's dark pictures came out light and were
  deleted (see [01](01-morning.md)). The atlas's dark stills
  (`img/atlas/wf-replies-dark.png`, `wf-replies-say-dark.png`,
  `compose-reply-dark.png`) were looked at; the two workflow stills
  are dimmed by the launch dialog.
- Dictation, attaching a file, *Add Cc* and *Send Later*: not walked.

## The steps

### In Replies

| # | Key | What happens | Picture |
|---|---|---|---|
| 1 | Esc, 2 | Replies, 1 of 6 | ![](img/03/01-first-light.png) |
| 2 | Return | "What do you want to say?" opens under the email, with two starters | ![](img/03/02-say-light.png) |
| 3 | 1 | "Go for Tuesday" becomes a whole email, ready to edit | ![](img/03/03-final-light.png) |
| 4 | ⌘Return | Sent; 2 of 6 rises. Nothing says so | ![](img/03/04-sent-light.png) |
| 5 | ⌘Z | Nothing changes | ![](img/03/05-undo-light.png) |
| 6 | S, Return | The next conversation, and the question again | |
| 7 | type "Thursday works, 2pm?" | Send becomes the filled button | ![](img/03/06-typed-light.png) |
| 8 | ⌘G | Kaluta's email from the words | ![](img/03/07-generated-light.png) |
| 9 | ⌘Return | Sent; 3 of 6 | ![](img/03/08-next-light.png) |

### In the mail window

| # | Key | What happens | Picture |
|---|---|---|---|
| 10 | Esc, M, J × 4 | A conversation selected and open | ![](img/03/09-mail-selected-light.png) |
| 11 | R, type | The composer, a second window, with the words typed | ![](img/03/10-composer-light.png) |
| 12 | ⇧⌘Return | Sent and archived; a notice offers Undo | ![](img/03/11-mail-after-light.png) |

**Count.** With a starter: Return, 1, ⌘Return, three keys. Typed and
sent as typed: Return, the words, ⌘Return. Typed and written by
Kaluta: Return, the words, ⌘G, ⌘Return. In the mail window: R, the
words, ⇧⌘Return, the same count as the workflow now that the composer
can send and archive.

**Screen and mode changes.** In Replies none: the question, the email
and the bar change in place. In the mail window the composer is a
second window, and it closes itself.

**Mouse.** Not needed on either path.

**Waits on a model.** Three, all in the writing step
(`WorkflowWriteView.swift:41–43`, `WorkflowWriter.swift:446, 540`):
after a starter or ⌘G, "Kaluta is writing…"; after "Tell Kaluta what
to change", "Kaluta is changing it…"; and "Sending…", which is the
mail server, not a model. The ready answers are written ahead by the
background job, so there the wait is hidden: either they are there
when the conversation comes up or the line says Kaluta has not looked.
In the composer the wait is on its bottom line (job 5).

## Findings

| Id | Sev | Finding | Where | Rests on |
|---|---|---|---|---|
| J03-1 | 3 | **Sending in Replies says nothing and cannot be seen to be undone.** After ⌘Return the next conversation is simply there: no "Sent", no Undo. ⌘Z pressed straight after changed nothing on screen. Archive and task in the same workflow both leave a notice with Undo; the mail window's send does too ("Sent and archived · Undo ⌘Z"). The one decision that leaves the building is the one with no receipt. | Replies | pictures 04, 05 against 11; `AppModel+Workflows.swift:884–911` (the decision is recorded with no notice) |
| J03-2 | 2 | **The starters contradict the line above them.** "Kaluta has not looked at this one yet" sits at the top while "Or just say: 1 Go for Tuesday · 2 Push to Thursday" is offered under the field. Either it has looked or the starters are something else; the screen does not say which. | Replies | picture 02 |
| J03-3 | 2 | **The question comes with a paragraph of instructions.** Two grey lines carry three key rules ("Return starts a new line. ⌘Return sends… ⌘G has Kaluta generate…"), all three repeated on the buttons below. It is the smallest, greyest text on the screen and is what the eye meets first under the heading. | Replies, say step | picture 02; `WorkflowWriteView.swift:331` |
| J03-4 | 2 | **The filled button changes sides when a word is typed.** Empty, the filled button is "Generate a reply ⌘G" with Send greyed to its left; with text, Send is filled and "Generate the email from this" is plain. Each state is sensible; a hand resting on the filled button's key sends an unpolished note by ⌘Return where a moment before the main action was to generate. | Replies, say step | pictures 02, 06 |
| J03-5 | 2 | **Content slides under the header with no edge.** Once the question opens, the suggestion line and then the card's own first line show cut in half through the progress bar. | Replies | pictures 02, 03, 06, 07 |
| J03-6 | 2 | **After a skip the counter is wrong.** With one sent and one skipped, the third conversation is headed "2 of 6", and the segment bar shows two lit. | Replies | pictures 06, 07 |
| J03-7 | 1 | The generated email kept the typed punctuation and added its own: "Thursday works, 2pm?." This is the fake agent's template, so it shows only that nothing in the step tidies or flags it. | Replies, final email | picture 07 |
| J03-8 | 2 | **The reply card repeats the conversation above an empty band.** In the composer the quoted message takes the upper half, a blank band a third of the window follows it, and the place to type is the bottom fifth. In the workflow the email and the field are one column with no gap. | composer | picture 10 |
| J03-9 | 2 | **Six unlabelled grey icons** head the composer; Send is a small grey paper plane, the same weight as Discard beside it. The workflow's Send is a filled, labelled button with its key on it. | composer | picture 10; `ComposerView.swift:236–277` |
| J03-10 | 1 | After send-and-archive the reader goes on showing the archived conversation, now with the sent reply, while no row is selected in the list. | mail window | picture 11 |
| J03-11 | 1 | The decision bar in Replies sets Reply all and Forward apart at the far right; Triage keeps them second and third. The same seven-or-six actions in two orders. | Replies, Triage | picture 01 against [02](02-triage.md) picture 01 |

## What is good

The reply is written where the email is read, the recipient is named
before a word is typed, the starters are real answers to the question
asked ("Go for Tuesday", "Push to Thursday"), and "You said: … ·
Change" keeps the user's own words in sight above Kaluta's email. The
two paths now cost the same number of keys.

## November's findings for this job

| | Finding | Now |
|---|---|---|
| F6 | The composer cannot send and archive | **Fixed since**: ⇧⌘Return sent and archived, with an Undo notice (picture 11); `ComposerView.swift:153–163` |
| F9 | The filled button is Generate, not Send | **Confirmed in part**: still so while the field is empty; Send takes over once there is text (pictures 02, 06). See J03-4 |
| F8 | Kaluta's suggestion has no waiting or missing state | **Fixed since** for the suggestion line (picture 01); ready answers **not checked** (not in the demo) |
| F20 | The composer's toolbar is unlabelled icons | **Confirmed** (picture 10) |
| F5 | The agent's name where Kaluta's should be | **Fixed since** in the composer: "Ask Kaluta to write or change this message…" (picture 10; `ComposerView.swift:442`) |

## Campaign readiness

Answering the replies to a campaign is this workflow almost exactly:
one reply at a time, an answer ready or a few words turned into one.

- **The daily round of replies: close.** The set would be "replies to
  this campaign"; the set today is only "waiting on your answer", and
  nothing on the screen says which campaign or wave a conversation
  belongs to, or what was sent to this person before (the earlier
  messages are folded under "Show C").
- **A state per person: no.** Sending records "replied" against the
  set and archives. A campaign needs the send to move the person on
  (answered, question owed, meeting agreed), and needs that to be
  visible and correctable. With no receipt for a send (J03-1) there
  is nowhere yet to show it.
- **Answers at volume: unknown.** Twenty replies to one ask would
  want the same two or three answers; the starters are per
  conversation and there is no "use this answer for the rest".
- **Follow-ups to those who did not answer: no.** That is a send to
  many, which neither Replies nor the composer does; see
  [05](05-compose.md).
- **Counts: partly.** The end screen counts what was sent in the
  round; nothing keeps it per campaign.
