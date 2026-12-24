# 8. See what Kaluta knows about a person and correct one fact

**The job.** Reading mail from someone, find out what Kaluta has on
record about them, find one thing that is wrong, and put it right.

**Where:** four sidebar pages (Writing Guide, Facts, Contacts, What
Kaluta Knows), a contact's page, and *Show Contact* from a
conversation.

## How it was walked

`walks/08-knowledge.walk`, pressed on the build Mac on the demo
mailbox with fake agents, 1200 by 760, light, three launches: the
sidebar pages down to Facts; What Kaluta Knows; a contact's page from a
conversation. Harness clicks do not select sidebar rows, so each page
is reached by Shift-Tab to the sidebar and the arrows, which is also
the only keyboard route a user has: none of the four pages has a key
or a palette command except *Go to Contacts*.

What could not be reached:

- **The edit itself.** *Edit…* on a fact and the "…" menu on a row of
  What Kaluta Knows have no key, and harness clicks are unreliable on
  these views. The editor is read from the source
  (`KnowledgeView.swift:166–172`) and the contact's own form from the
  atlas (`img/atlas/contact-fact-light.png`).
- **A contact page with anything on it.** The walked demo knows
  nothing about any correspondent. A filled page is the atlas's
  `img/atlas/contact-page-light.png` (and `-dark`), which is a
  different, seeded person.
- **The filter on What Kaluta Knows:** it cannot be given focus from
  the keyboard (J08-2).
- **Dark** (see [01](01-morning.md)); the atlas has `knows-dark.png`
  and `contact-page-dark.png`.

**Waits on a model.** None in the walk. On a real mailbox: *Learn From
All Our Mail…* on a contact's page, in front of the user; the
background reading of new conversations once *Learn about the people
you write to* is turned on ("about 3 to 5 agent turns a day", in the
page's own words); and the daily review that proposes facts. Editing or
deleting a fact asks nothing of a model.

## The steps

| # | Keys | What happens | Picture |
|---|---|---|---|
| 1 | Esc, m | Dashboard, then the mail window. | |
| 2 | Shift-Tab, ↓ ↓ ↓ ↓ | The sidebar, then Writing Guide: forty-odd numbered headings, "nothing yet" beside all but two, and a yellow banner "3 proposed rules waiting for you · Review". | [01](img/08/01-guide-light.png) |
| 3 | ↓ | Facts: seven facts about the user under Identity, Contact, Availability, People, Work, and a banner "2 proposed facts waiting for you". Under People: "Sam Rivera · My assistant". | [02](img/08/02-facts-light.png) |
| 4 | Tab, ↓ ↓ ↓ ↓ | The list takes focus; the fourth fact is selected and opens on the right with *Use freely / Ask before using / Never share* and three buttons: *Edit…*, *Make Global*, *Delete*. | [03](img/08/03-facts-tab-down-light.png) |
| 5 | Return | Not the fact's editor: the window becomes "Proposed Facts · 0 of 2", a review of what Kaluta wants to add. | [04](img/08/04-facts-return-light.png) |
| 6 | (new launch) Esc, m, Shift-Tab, ↓ ×7 | What Kaluta Knows: nine rows (seven facts, two writing-guide entries), each with a scope chip and a "…" button; three tabs, two of them icons; a filter field. The right pane says "Choose One to Open It". | [05](img/08/05-knows-light.png) |
| 7 | Tab, ↓ | Focus does not enter the page. The sidebar moves on to Important. | [06](img/08/06-knows-tab-down-light.png) |
| 8 | (new launch) Esc, m, j j j, ⌘K `show contact` Return | From Avery Kim's conversation: the Contacts page with Avery Kim's page open. It holds a count of mail, four buttons, three recent conversations, and above them a grey box asking "Learn about the people you write to?". The list beside it says "No Contacts Yet". | [07](img/08/07-contact-from-mail-light.png) |
| 9 | Tab, `sam` | Focus goes to *Find a contact*. Twenty people called Sam, in no stated order, name over address. | [08](img/08/08-find-sam-light.png) |
| 10 | Return | The text is selected. Nobody is opened. | [09](img/08/09-sam-light.png) |
| 11 | Esc | Nothing. | [10](img/08/10-esc-light.png) |

**Count.** To read what Kaluta knows about Sam Rivera from the mail
window: Shift-Tab, five arrows, Tab, six arrows: **13 keys, one change
of page**, and the answer is two words. To correct it: **the mouse**
(*Edit…*), the new words, Return. To see a correspondent's page from
their mail: ⌘K, twelve letters, Return: 14 keys.

**Mouse needed:** *Edit…*, *Make Global* and *Delete* on a fact;
everything on What Kaluta Knows (tabs, filter, rows, the "…" menu);
every button and every item's menu on a contact's page; opening a
found contact.

## Findings

| Id | Sev. | Finding | Where | Rests on |
|---|---|---|---|---|
| J08-1 | 3 | **What Kaluta knows about a person is in two unconnected places.** "Sam Rivera · My assistant" is a fact under Facts › People, held as a fact about the user. Sam Rivera's own page is under Contacts, reached a different way, and does not show it. Searching Contacts for "sam" lists twenty people and the one the user has a fact about is not in the seventeen that fit on screen. A third page, What Kaluta Knows, lists the fact again. The user asking "what do you know about Sam?" has three places to look and none says the others exist. | Facts; Contacts; What Kaluta Knows | pictures 02, 05, 08 |
| J08-2 | 3 | **What Kaluta Knows cannot be used from the keyboard.** Tab from the sidebar skips it; the filter, the three tabs and the rows cannot be focused; each row's only actions are in a twelve-point "…" at its right edge. The view has no focus or key handling at all. The page November asked to be made correctable is now correctable by mouse only. | What Kaluta Knows | picture 06; `KnowledgeView.swift` (no `focused`, no `onKeyPress`; menu at `:109`) |
| J08-3 | 3 | **Return on a selected fact opens something else.** While proposals are waiting the banner's *Review* is the page's default button, so Return, with a fact selected and its *Edit…* in view, leaves the page for the proposals review. *Edit…*, *Make Global* and *Delete* have no key. The job cannot be finished without the mouse, and the obvious key goes somewhere unasked. | Facts | pictures 03, 04; `ReviewMode.swift:343` |
| J08-4 | 2 | **A found contact cannot be opened.** Typing in *Find a contact* lists matches; Return selects the typed text; nothing moves focus into the list. The matches are twenty rows that differ only in a grey address (three "Sam Kim", two "Sam Silva"), with nothing to say which the user writes to most or last. The heading's "20 contacts" was "0 contacts" before typing: it counts rows, not people known. | Contacts | pictures 07, 08, 09 |
| J08-5 | 2 | **The first visit to anyone's page is a consent form.** *Show Contact* on a conversation lands on a grey box, larger than the page's own content, that asks to turn learning on for everyone, names the backends, and prices it in "agent turns". Its blue button is the widest consent (*Turn On*); *Just This Person…* is grey. The question is fair; it is asked in the place and at the moment the user came to read. | contact page | picture 07; `ContactPageView.swift` |
| J08-6 | 2 | **A page with nothing known looks unfinished rather than empty.** Avery Kim: a line of counts, four buttons, three subjects. No "Kaluta knows nothing about Avery yet", and the list beside it says "No Contacts Yet" while a contact is open. | contact page | picture 07 |
| J08-7 | 2 | **The sidebar's numbers count four different things.** Inbox 99 is unread; Tasks 3 is due today; Writing Guide 3 and Facts 2 are proposals waiting. Writing Guide and Facts also carry a red dot, which goes when the row is selected. | sidebar | pictures 01, 02, 05 |
| J08-8 | 2 | **The tabs are icons until chosen** (a sliders glyph, two figures), with no key. | What Kaluta Knows | picture 05 |
| J08-9 | 2 | **Rows say where a fact is kept, not whom it is about or where it came from.** Every row's chip is "This account" or "Global": storage. The row for Sam Rivera is told from the row for the time zone only by reading it. | What Kaluta Knows | picture 05 |
| J08-10 | 1 | **Three toolbars for four sibling pages.** Facts and the Writing Guide put a search-mail field where the reader's tools were; What Kaluta Knows and Contacts keep the whole mail toolbar (reply, archive, trash, label, star) over a pane that holds no mail. The page's own tools are unlabelled icons (a mortarboard, a folder, a cog). | all four | pictures 01, 02, 05, 07 |
| J08-11 | 1 | **Title case and a dead-end sentence in the empty states:** "Choose One to Open It", "No Fact Selected", "No Contacts Yet". | all four | pictures 02, 05, 07 |

## November's findings for this job

| November | Now |
|---|---|
| F14 (3) Correcting what Kaluta knows takes three places; none has search or a filter by person. | **Fixed in part.** What Kaluta Knows has a filter field and *Edit…* and *Delete* on each row (picture 05; `KnowledgeView.swift:90`, `:166–178`), so a fact can be changed where it is listed. Neither was operated: both are mouse-only (J08-2). The places are still separate, and a person's facts are now split between two of them (J08-1). |
| F11 (2) The tabs are icons until chosen. | **Confirmed** (J08-8), here and on the Inbox's categories. |
| (2) Nothing connects a person to their facts where the person appears. | **Fixed in part.** *Show Contact* is in the Message menu and the palette and opens the person's page from their conversation (picture 07). It has no key, nothing in the reader points to it, and the page does not include facts held under Facts › People. |
| F22 (1) "Nothing Here Yet" / "Choose One to Open It". | **Confirmed** (J08-11). |

## What is good

The proposals review reached by accident in step 5 is the best screen
in this job: the old value struck through, the new one large, the
sentence from the user's own mail that it rests on, three plain choices
for how drafts may use it, Accept on Return and Reject on Delete. A
filled contact's page (atlas) is as plain: *Open topics*, *You owe*,
*They owe*, each with where it came from. Facts are editable, scoped
and undoable. What is missing is one way in.

## Campaign readiness

A campaign needs, for each person asked, a place that says who they are
to the user and where things stand with them.

| A campaign needs of this surface | Today |
|---|---|
| A page per person with state on it | The contact's page is the right object: it already has *Open topics*, *You owe*, *They owe*, *Waiting on them* (`ContactPageView.swift:443`) and recent conversations. It has no notion of a campaign, and "asked on the 3rd, chased on the 7th, no answer" would be three separate things on it, if the wait were recorded per person at all (J12-1). |
| To get to that page from a row | *Show Contact*, 14 keys through the palette, no key of its own; from the Waiting on others workflow, no route. |
| A list of the people in a campaign | Contacts can filter by tag, and a tag is the nearest thing to "in this campaign". The list shows a name and an address or tags; no state, no last-mail date, no count (J08-4). |
| A name to put in each message | The first name comes from the address book of correspondents; "Preferred name" exists as a fact about the user only. A person whose mail shows "S. Rivera" has no field to correct that for a mail merge. |
| Facts to personalise with, and a way to fix a wrong one fast | Exists per person, behind the consent in J08-5 and at a cost in model turns per person; fixing one is mouse-only (J08-2, J08-3). For a list of four hundred, learning about each is not something to turn on casually, and the page should say what it would cost for a set. |
