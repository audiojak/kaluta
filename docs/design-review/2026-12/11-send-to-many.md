# 11. Send the same ask to thirty people found by a search

**The job.** A search finds the thirty people. Each is to get the same
ask, greeted by name, with a sentence or two that is theirs, from the
user's own address, as a message of their own (nobody sees the others).
The sends should not all go in one second, and afterwards the user
wants to know that thirty went and to whom.

**Where:** search and the list in the mail window; Kaluta's column;
the composer (recipients, snippets, Send Later).

**How it was walked.** `walks/11-send-to-many.walk`, pressed on the
build Mac on the demo mailbox with fake agents, at 1200 by 760, light.
A search for "contract" stands in for the search that finds the thirty;
three people stand in for thirty in the composer. Not reached: the Cc
and Bcc rows (the walk's click on *Cc/Bcc* did not open them; whether
the harness or the link is at fault could not be told, and there is no
key to try instead); a snippet being inserted (the demo has none);
Undo Send (the demo sends at once); what a real agent does when asked
to write to each of a selection. Those are read from the source and
marked so. The composer's dark form is in the atlas
(`img/atlas/compose-new-dark.png`).

On a real account the waits on a model would be at step 4 (one turn of
Kaluta reading up to thirty conversations and writing thirty drafts,
minutes, in a column) and wherever *Ask Kaluta to write or change this
message…* is used in a composer (one turn a message).

## The steps

| # | Keys | What happens | Picture |
|---|---|---|---|
| 1 | Esc, m, / `contract` Return | "Search Results": conversations, newest first, each under the name of whoever wrote last. Three of the eight on screen are from machines (Status Alerts, Careers, Weekly Digest); one is the user's own. | [01](img/11/01-search-light.png) |
| 2 | Tab Tab ⌘A | Every row selected. Reply, Reply All and Forward dim; the reader says "No Message Selected". | [02](img/11/02-all-selected-light.png) |
| 3 | r | Nothing happens and nothing says why. | [03](img/11/03-reply-does-nothing-light.png) |
| 4 | ⌘K, "Draft an email to each of these people asking a favour", Return | Kaluta's column: "Read a thread", "Wrote a draft", "I drafted a reply to Casey Novak. It's in Drafts for you to review before sending." One person; a reply, not the new message asked for. (Fake agent.) | [04](img/11/04-kaluta-drafts-one-light.png) |
| 5 | ⌘N | A New Message window, empty. Nothing of the selection has come with it. | [05](img/11/05-new-message-empty-light.png) |
| 6 | `ree` | Seven people called Reese; two are Reese Kowalski, their addresses cut off where they differ. | [06](img/11/06-completing-light.png) |
| 7 | Return, `kendall` Return, `hayden` Return, Tab, the subject, Tab, / | Three name chips in To. The snippet picker: "No snippets yet. Add them in Settings › Snippets, or select text and choose Save as Snippet." | [07](img/11/07-no-snippets-light.png) |
| 8 | Esc, ⌥⇧⌘D | "Send when?": Later today, Tomorrow, Next week, Next weekend, or a typed time. One time for this one message. | [08](img/11/08-send-when-light.png) |
| 9 | Esc, **click** *Cc/Bcc* | (Meant to show the Bcc row. Nothing changed.) The slash from step 7 is still the whole body. | [09](img/11/09-cc-bcc-light.png) |
| 10 | ⇧⌘D | Sent. The composer closes; the window behind is exactly as it was, bar two new *Waiting* chips from the background check. | [10](img/11/10-after-send-light.png) |
| 11 | ⌘3 | Sent. The message is the top row: "Me · A favour to ask · /". Not to whom, nor to how many. | [11](img/11/11-sent-light.png) |

**Count for the walk:** 115 keys (94 of them typed text), 8 changes of
screen or mode, and **one place only the mouse reaches**: *Cc/Bcc*.
Making a snippet from selected text is a second (a context-menu item,
`RichTextEditor.swift:130`).

**Count for the job by hand,** thirty separate messages with a snippet
for the body: ⌘N, a few letters and Return for the person, Tab, the
subject, Tab, `/` and the snippet's name, Return, the person's own
sentence, ⇧⌘D. About 35 keys and the typing of the sentence, thirty
times: **over a thousand keys, thirty windows**, and the list of who
has been done kept somewhere else. As one message to thirty it is about
200 keys, everyone sees everyone unless the mouse finds Bcc, and
nobody's name or sentence is their own.

## Where today's app gives out

1. **From the search to the people** (steps 1 to 5). A search gives
   conversations, and a selection is of conversations. Nothing reads
   the people out of them: Reply is off with more than one selected
   (`macos/Kaluta/App/AppModel.swift:1272`,
   `Features/ThreadList/ThreadListView.swift:166`), New Message ignores
   the selection, and the rows do not say who is a person and who is a
   machine. The one thing that does receive the selection is Kaluta's
   prompt (`AppModel.swift:995`), up to 200 conversations a call
   (`crates/permissions/src/lib.rs:19`).
2. **Leaving people out.** `-term`, `-label:`, `-from:` in the search,
   and ⌘-click on a row. No list of who was struck out survives the
   next click.
3. **The same text with each person's parts** (step 7). A snippet has
   one placeholder, `{first name}`, filled when it is inserted, from
   the first recipient (`Features/Snippets/SnippetText.swift:6–18`).
   In one message to thirty it greets them all by one name. Nothing
   holds a sentence per person.
4. **Thirty separate messages.** The composer makes one. Kaluta can
   make thirty drafts in a turn; its draft tool takes To, Cc, subject
   and body, with no Bcc and no time
   (`crates/agent-mcp/src/catalog.rs:134`).
5. **Reading a few, then sending the rest.** A send by Kaluta always
   stops for the user, one message at a time, and is left out of
   *Approve These* on purpose (spec §10.4); unanswered for ten minutes
   it is refused (`crates/kaluta-core/src/agents/approvals.rs:19`).
   Thirty drafts by hand are thirty windows opened from Drafts.
6. **Not all at once, and carrying on after a failure** (step 8). Send
   Later is a time on one draft (`crates/kaluta-core/src/scheduled.rs:86`).
   Thirty times a minute apart would be pacing, set thirty times. A
   scheduled send that fails becomes a draft again with one notice
   (`scheduled.rs:133–139`); nothing says "17 of 30 went". Kaluta must
   be running when each is due.
7. **Knowing what went** (steps 10, 11). The composer closes and that
   is all. Sent has a row a message, under "Me" for a new message. No
   count, no recipients, no "these thirty were one thing".

**The least the app would need:** a way to make a list of people from a
selection or a search (with the machines and the user left out, and
shown before anything is written); one text with named parts, some
filled from the person and some written per person, kept as parts until
sending; a review screen that shows three or four made-up messages and
the count, and one decision that releases the rest; sends spaced by the
app and resumed where they stopped; and a record of the wave that says
who was sent what and when.

## Findings

| Id | Sev. | Finding | Where | Rests on |
|---|---|---|---|---|
| J11-1 | 4 | **A set of found conversations cannot be written to.** With several selected, `r` and the toolbar's reply buttons do nothing and say nothing; New Message opens empty. There is no path from "these people" to a message. | mail window | pictures 02, 03, 05; `AppModel.swift:1272` |
| J11-2 | 4 | **Per-person text does not exist.** One placeholder, the first recipient's first name, filled at insertion; from the command palette it is filled with nothing before anyone is addressed. One message to many greets everyone as the first person. | composer, snippets | `SnippetText.swift:6–18`; `Features/Snippets/AppModel+Snippets.swift:26`; not run (no snippets in the demo) |
| J11-3 | 3 | **Thirty sends cannot be reviewed as a sample, paced, or resumed.** Each of Kaluta's sends is its own approval with a ten-minute life; Send Later is one time on one draft; a failure is reported per draft. | Kaluta's column; composer | spec §10.4; `approvals.rs:19`; `scheduled.rs:86`, `:133–139`; picture 08 |
| J11-4 | 3 | **Nothing says what was sent.** After ⇧⌘D the composer vanishes and the window behind is unchanged. In Sent the message is "Me · A favour to ask": three recipients, none named, no count. | mail window, Sent | pictures 10, 11 |
| J11-5 | 3 | **Bcc is behind a 44-point link with no key,** and a message sent only by Bcc is never waited on: the check looks at To and Cc. The private way to write to many is the hardest to reach and the one Kaluta then forgets. | composer; Waiting | picture 09 (`ComposerView.swift:291–296`, no shortcut); `crates/mail-store/src/waiting.rs:44`; the second half not run |
| J11-6 | 3 | **Two people with one name cannot be told apart.** The completion list cuts both Reese Kowalskis' addresses at the same point ("…@example.c…", "…@example.or…"), and a chosen recipient is a chip with the name only. With thirty chips a wrong person cannot be seen. | composer, To | pictures 06, 07 |
| J11-7 | 2 | **Search results do not separate people from machines,** nor show who is in a conversation: a row is the last writer's name. Selecting all of "contract" selects an alert service, a jobs list, a digest and the user. | mail window | picture 01 |
| J11-8 | 2 | **Asked for a new message to each, Kaluta reports a reply to one.** Its answer is a sentence at the top of a column about 320 points wide with 300 points of nothing under it; the drafts are elsewhere. (Fake agent; the shape of the answer is the app's.) | Kaluta's column | picture 04; `agents/demo_agent.rs:348` |
| J11-9 | 2 | **A selection has no size.** Eight or eighty rows selected look the same: blue rows and "No Message Selected". | mail window | picture 02 |
| J11-10 | 2 | **"Send when?" offers the same time twice and no dates.** On a Sunday, *Tomorrow* and *Next week* are both "Mon 8:00 AM"; no row shows a date. | composer | picture 08 |
| J11-11 | 2 | **Snippets start empty and are made with the mouse or in Settings.** The picker's empty state says so in three wrapped lines, and its key hint breaks a word ("In-sert"). | composer | picture 07; `RichTextEditor.swift:130` |
| J11-12 | 1 | **The slash that opened the picker stays in the message** when the picker is closed with Esc, and was sent as the whole body. The hint says "Esc · Type /", so it is meant; with no snippets to pick it is only a stray character. | composer | pictures 07, 09, 11 |
| J11-13 | 1 | **Both composer popovers hang outside the window:** the snippet picker 80 points past the left edge, "Send when?" 60 past the right. | composer | pictures 07, 08 |
| J11-14 | 1 | **A chip row for thirty has no count** and no way to see addresses without opening each. | composer, To | picture 07; `RecipientField.swift:24` |

## November's findings for this job

November's page 5 is *Compose a new email with help*.

| November | Now |
|---|---|
| F5 (3) The assistant is called by its backend's name. | **Fixed** in the composer: "Ask Kaluta to write or change this message…" (picture 05). |
| F20 (2) Send is the faintest of five unlabelled icons. | **Confirmed in part.** Still five icons without words; Send is now as dark as the rest once someone is addressed (pictures 05, 06). |
| F11 (2) Icons have hover help but no labels. | **Confirmed** (pictures 05 to 09). |
| F6 (3) No *Send and Archive* in the composer. | **Fixed** for replies (`ComposerView.swift:266`); does not apply to a new message. |
| F12 (2) The mail window's toolbar is ten or more unlabelled icons. | **Confirmed** (picture 02). |
| F13 (2) The results do not say what they are results for. | **Confirmed** (picture 01: no query, count or scope under "Search Results"). |

## What is good

Addressing by a few letters and Return is quick and stays on the
keyboard; `/` for a snippet and ⌥⇧⌘D for a time are the right keys in
the right place, with plain words in both popovers ("Send when?", "Try:
8am, in 3 days, Aug 7"). Kaluta's prompt already takes the selection
with the request and offers things to ask about it ("Which of these
need a reply?", "Label these …"), which is where a campaign's front
door would go. The rule that Kaluta never sends without the
user is the right one; a campaign needs it to be answerable once for a
set the user has read a sample of.

## Campaign readiness

| A campaign needs of this surface | Today |
|---|---|
| An audience from a search or a list | conversations only; no people (J11-1, J11-7) |
| Exclusions | search negation and ⌘-click; not kept |
| A template with per-person parts | one placeholder, first recipient only (J11-2) |
| A sample to read before sending | no (J11-3) |
| Paced sending that resumes | one time on one draft (J11-3) |
| Each person their own message | by hand, a window each; or Kaluta's drafts, an approval each |
| Knowing what was sent | Sent, a row a message (J11-4) |
