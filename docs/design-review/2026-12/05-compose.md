# 5. Write a new message from nothing, with and without Kaluta

**The job:** write to someone, not in answer to anything: address it,
give it a subject, write it or have Kaluta write it, send it.

**Where:** the composer window, opened with C from the mail window.

## How it was walked

Pressed on the build Mac with `walks/05-compose.walk`, one launch: a
message addressed, titled and typed by hand; the same text changed
with ⌘J; then the whole message asked for on the composer's bottom
line; sent. Two exploratory runs came first.

What could not be reached:

- **A wait.** The fake agent answers at once, and with stock text
  ("Select a conversation and I'll draft a reply.", "I wanted to
  reach out about this: …"), so the quality of what Kaluta writes is
  not judged here, only where it lands and what the screen says.
- **Dark.** The harness's dark pictures came out light and were
  deleted (see [01](01-morning.md)). The atlas has
  `img/atlas/compose-new-dark.png`, undimmed.
- Snippets (/), *Send Later*, *Insert Free Times*, attachments,
  Cc/Bcc, a second recipient, and Discard: not walked.

## The steps

| # | Key | What happens | Picture |
|---|---|---|---|
| 1 | Esc, M, C | "New Message", a second window, the caret in To | ![](img/05/01-new-light.png) |
| 2 | type "reese" | A list of eight people; the first is filled in | ![](img/05/02-to-light.png) |
| 3 | Tab, type the subject, Tab, type the message | The name becomes a chip; the window takes the subject as its title | ![](img/05/03-written-light.png) |
| 4 | ⌘J | A small menu at the caret: four changes and a field | ![](img/05/04-rewrite-light.png) |
| 5 | ⌘1 | The message is replaced by Kaluta's | ![](img/05/05-rewritten-light.png) |
| 6 | Tab, type the ask | The words are on the bottom line | ![](img/05/06-ask-light.png) |
| 7 | Return | The whole message is replaced; a line under the window says who wrote it | ![](img/05/07-drafted-light.png) |
| 8 | ⌘Return | The composer closes; the mail window is as it was | ![](img/05/08-sent-1-light.png) |

**Count.** Without Kaluta: C, the name, Tab, the subject, Tab, the
message, ⌘Return: four keys beside the typing. With Kaluta writing
it: C, the name, Tab, the subject, Tab, Tab, the ask, Return, then
⌘Return: six keys, and the ask in place of the message.

**Screen and mode changes.** One: the composer is its own window,
760 points square, over the mail window.

**Mouse.** Not needed for this path. The six toolbar icons have keys
only for Send and Send and Archive that the window shows nowhere;
*Send Later*, *Insert Free Times*, Attach and Discard were not found
by key.

**Waits on a model.** Two, both real with a real agent: the bottom
line ("Ask Kaluta to write or change this message…") and the ⌘J menu.
From the source each shows a spinner and a Stop while it works, and
the text is replaced when the answer arrives. Sending waits on the
mail server only.

## Findings

| Id | Sev | Finding | Where | Rests on |
|---|---|---|---|---|
| J05-1 | 3 | **Sending a new message says nothing.** The composer closes and the mail window is exactly as before: no "Sent", no Undo, nothing in the list. A reply sent from the same composer leaves "Sent and archived · Undo ⌘Z". For a message written from nothing, the only proof it went is to open Sent. | composer, mail window | picture 08 against [03](03-replies.md) picture 11 |
| J05-2 | 3 | **⌘J replaces the user's words with no mark and no way back in sight.** After ⌘1 the typed message was gone and Kaluta's stood in its place, in the same type, with the caret in it. No "written by Kaluta" line, no Undo link, no before-and-after. The bottom line's rewrite does show both (picture 07). Two ways to ask for the same thing, one of them silent. | composer | pictures 03, 05, 07 |
| J05-3 | 2 | **Three places to ask Kaluta, with three manners.** ⌘J opens a menu at the caret; the bottom line is a permanent field; and in Replies the same request is "What do you want to say?" with starters. The menu's rows show keycaps 1–4 while its footer says "⌘1–4 Choose". | composer | pictures 04, 06; [03](03-replies.md) picture 02 |
| J05-4 | 2 | **The bottom line replaced everything, though it says "write or change".** The ask was for a short invitation; the result discarded the message already there. With the fake agent this proves little about the writing, but nothing on the line says whether it will add to, change or replace what is typed, and the three have very different costs. | composer | pictures 06, 07; `ComposerView.swift:442` |
| J05-5 | 2 | **"Written by Kaluta…" appears under the window's last line, in the smallest type, and moves the layout.** It is the only statement of authorship and the only Undo; it sits below the field it describes, and the formatting bar jumps up to make room. | composer | picture 07; `ComposerView.swift:485` |
| J05-6 | 2 | **Five unlabelled grey icons, and Send is one of them.** Paperclip, bin, calendar, clock, paper plane, all the same weight; the bin (Discard) is two icons from Send. Two are dimmed until there is a recipient, with nothing to say why. | composer toolbar | pictures 01, 03; `ComposerView.swift:236–277` |
| J05-7 | 2 | **The first suggestion is taken, and the list does not say why it is first.** "reese" offered eight people in what looks like no order of use; the one filled in was the first. The Reese the demo's user has a conversation and a meeting with is not among the eight. Two rows are the same name at two addresses, both cut off. | To field | picture 02 |
| J05-8 | 1 | The window is mostly empty field: a 760 by 760 window for a two-line message, with the formatting bar and Kaluta's line pinned 430 points below the text. | composer | picture 03 |
| J05-9 | 1 | The From line is grey like a disabled field and has no control showing; with one account it is noise, with two it does not look changeable. | composer | picture 01 |
| J05-10 | 1 | In an exploratory run the ⌘J menu, opened with the caret at the left edge, hung partly outside the window. In the final run, with the caret at the end of a line, it sat inside. | composer | exploratory run; picture 04 |
| J05-11 | 1 | In the atlas's dark still the editor is a darker box inside a dark window with a hairline edge; the formatting bar's pill is the only filled thing on the page. Looks right; noted because it is the only dark evidence for this job. | composer, dark | `img/atlas/compose-new-dark.png` |

## What is good

Writing by hand is fast and wholly by key: C, a few letters, Tab, Tab,
⌘Return. The window takes the subject as its title. The bottom line's
result says who wrote it, by what guide, and offers Undo in the same
breath; that sentence is the model for the rest.

## November's findings for this job

| | Finding | Now |
|---|---|---|
| F5 | The agent's name where Kaluta's should be | **Fixed since**: the line reads "Ask Kaluta to write or change this message…" (picture 01; `AgentStore.swift:107`) |
| F20 | The toolbar is unlabelled icons | **Confirmed** (J05-6) |
| F11 | Discard sits beside Send | **Confirmed**: the bin is the second icon, the plane the last, 60 points apart and alike (picture 01) |
| – | Three ways to get help writing | **Confirmed** (J05-3) |
| F6 | The composer cannot send and archive | **Fixed since**; see [03](03-replies.md) |

## Campaign readiness

The composer is where a campaign's one ask would be written. It writes
one message to the people in its To line; a campaign is one message
made many times, each to one person, with something of that person in
it.

- **One ask to many, each on its own: no.** Several names in To make
  one message to all of them. There is no "send separately", no
  audience to choose in place of names, and no place for a part that
  differs per person.
- **Seeing what each person will get: no.** There is no preview "as
  Reese will see it", and no step through the audience before
  sending.
- **Kaluta writing per person: the parts exist.** The bottom line
  already writes a whole message from a sentence, under the writing
  guide, and labels it. A campaign needs that run once per person
  from one brief, with each result open to reading and correction
  before any goes: the Replies workflow's shape, not the composer's.
- **Sending at a pace and over days: partly.** *Send Later* exists
  for one message (not walked). Waves, a daily cap and a stop when
  someone answers do not.
- **A receipt: no.** A send that leaves no trace (J05-1) cannot be
  the send of forty.
- **Follow-ups to those who did not answer: no.** Nothing links a
  sent message to "no answer yet" from here; *Waiting on others* on
  the Dashboard counts such conversations (14 in the demo) and would
  be the place to start.
