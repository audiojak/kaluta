# 4. Find one conversation from last month and act on it

**The job:** the user remembers a conversation ("the contract review,
some weeks ago"), finds it, reads it, and does something with it.

**Where:** the mail window's search field, its result list and reader;
the palette (⌘K); the conversation's own window.

## How it was walked

Pressed on the build Mac with `walks/04-find.walk`, three launches:
search and act in the mail window; the palette; Return on a row. Two
exploratory runs came first, and what they showed is cited as such.

What could not be reached:

- **A click on a result.** The harness's click did not select a row
  in the list, so the mouse route is not pictured. Everything here is
  by key.
- **The server's older mail.** The line that says older mail is being searched on the server
  (`MainWindow.swift:315–321`) never shows in the demo, which has no
  server.
- **Dark.** The harness's dark pictures came out light and were
  deleted (see [01](01-morning.md)). The atlas has
  `img/atlas/mail-search-dark.png`.
- Search operators, a search with no results, and the *Related*
  section (found by meaning, `ThreadListStore.swift:60–117`): not
  walked.

## The steps

### Search in the mail window

| # | Key | What happens | Picture |
|---|---|---|---|
| 1 | Esc, M | The mail window | |
| 2 | / , type "contract review" | The list becomes "Search Results" | ![](img/04/01-results-light.png) |
| 3 | Return, ↓ | Nothing: the keyboard stays in the field | ![](img/04/02-return-down-light.png) |
| 4 | Tab | The sidebar takes the keyboard, not the results | ![](img/04/03-tab-sidebar-light.png) |
| 5 | Tab, J × 3 | The list has it; a result is selected and opens in the reader | ![](img/04/04-selected-light.png) |
| 6 | Space | Nothing to see (the message is short) | ![](img/04/05-space-light.png) |
| 7 | E | The row leaves the results; the next is selected | ![](img/04/06-archived-light.png) |
| 8 | ⌘Z | No change in the results | ![](img/04/07-undone-light.png) |
| 9 | Esc | The Dashboard | ![](img/04/08-esc-light.png) |
| 10 | M | The mail window again, the search still on | ![](img/04/09-mail-again-light.png) |

### The palette

| # | Key | What happens | Picture |
|---|---|---|---|
| 11 | Esc, M, ⌘K | The palette: twelve greyed rows first | ![](img/04/10-palette-light.png) |
| 12 | type "contract" | One row: "Ask Kaluta: contract" | ![](img/04/11-palette-typed-light.png) |
| 13 | Return | Kaluta's column opens with the word as a question | ![](img/04/12-asked-light.png) |

### Return on a row

| # | Key | What happens | Picture |
|---|---|---|---|
| 14 | Esc, M, J, Return | The conversation opens in its own window | ![](img/04/13-return-opens-1-light.png) ![](img/04/13-return-opens-2-light.png) |

**Count.** To find, open and archive by key: /, the words, Tab, Tab, J
(to the row), E. Six keys and the words, of which the two Tabs are
guesswork. From the Dashboard add M.

**Screen and mode changes.** Dashboard to Mail; the list changes to
results in place; Return adds a window. Esc at any point where the
keyboard is not in a field leaves for the Dashboard.

**Mouse.** Not needed once the Tab route is known. Without knowing
it, the mouse is the only way from the field to a result.

**Waits on a model.** Local search does not call one; it answers as
the words are typed, after a short pause. Two waits would be real:
the server's search for older mail, and the palette's "Ask Kaluta",
which is a model call from start to finish (the fake answered "You
said: contract").

## Findings

| Id | Sev | Finding | Where | Rests on |
|---|---|---|---|---|
| J04-1 | 3 | **From the search field no obvious key reaches the results.** Return and ↓ do nothing. Tab goes to the sidebar; ↓ there changes mailbox and throws the search away without a word (seen in an exploratory run: Tab, ↓ landed on Starred). The route is Tab twice, then J, and nothing on screen says so. | mail window | pictures 02, 03, 04; `FocusCycle.swift` (order: sidebar, list, reader, search) |
| J04-2 | 2 | **"Search Results" says nothing else.** No count, no words searched, no scope (this mailbox or all mail), where the Inbox's title has a second line ("Primary · 99 unread"). The sidebar goes on highlighting Inbox. | mail window | picture 01; `MainWindow.swift:207` |
| J04-3 | 2 | **Eight rows, all titled "Contract review", nothing marked.** The words searched are not highlighted in the row, and there is no sign of why a row matched or which mailbox it is in. The only way to tell the results apart is the sender and the date. | result list | picture 01 |
| J04-4 | 2 | **The reader shows nothing until a row is chosen**, and the first result is not chosen for the user: half the window reads "No Message Selected" over a list of eight matches. | mail window | pictures 01, 02 |
| J04-5 | 2 | **Archive in the results leaves no notice, and Undo shows nothing.** E removed the row; the picture a second later has no "Archived · Undo" (the Inbox shows one). ⌘Z did not bring the row back into the results. Whether the archive was undone and the list not refreshed, or not undone, could not be told from the screen, which is the finding. | result list | pictures 06, 07 against [03](03-replies.md) picture 11 |
| J04-6 | 2 | **Esc leaves a search for the Dashboard.** With a result open and the keyboard in the list, Esc neither clears the search nor closes the message; the whole window is replaced. M comes back to the same results, so nothing is lost, but the key that everywhere else means "back one step" goes back three. | mail window | pictures 08, 09; `MainWindow.swift:38–44` |
| J04-7 | 2 | **The palette does not find mail.** A word typed into it matches commands and mailboxes only; anything else becomes one row, "Ask Kaluta: …". Its field says "a command, a mailbox, or a question for Kaluta", which is honest, but ⌘K is where a keyboard-first client's user looks for a conversation or a person. | palette | picture 11; `MailCommand.swift` |
| J04-8 | 2 | **The palette opens on twelve rows that cannot be run.** With nothing selected, Reply to Show Contact are greyed ("Open a conversation first"); the first live row is the thirteenth and last in view. The highlighted row is a dead one. | palette | picture 10 |
| J04-9 | 3 | **Asking Kaluta from the palette squeezes the window into four columns.** The window grows to its widest and still the sidebar truncates ("Dashbo…", "Writing Gu…", "What Kaluta Kn…", "Marked Imp…"), the list's tab reads "Prim…", and the reader is a strip about 310 points wide between the list and Kaluta's column. | mail window | picture 12 |
| J04-10 | 1 | Kaluta's column shows "15 tokens" under the exchange: a meter's unit in the reading space. | Kaluta's column | picture 12 |
| J04-11 | 2 | **Return opens a second window with one control.** The conversation's own window has a single unlabelled compass icon in its toolbar and the Reply and Forward buttons under the message; archive, task and the rest are keys only. The mail window behind it greys out but keeps the same message open in its reader. | conversation window | pictures 13-1, 13-2 |
| J04-12 | 1 | When the search field opens, the toolbar's star, Kaluta and Feedback items fold into a "»" chevron; after Esc and M they are back and the field is narrower. The toolbar is a different shape on each visit. | mail window | pictures 01, 09 |
| J04-13 | 1 | The results are in date order with no divisions: "Thu", "Tue", "Nov 30"… "Nov 4", "Oct 31" run on without a month heading, so "last month" is found by reading dates. | result list | pictures 01, 09 |

## November's findings for this job

| | Finding | Now |
|---|---|---|
| F13 | The search results say little about themselves | **Confirmed** (J04-2, J04-3) |
| F10 | Return opens a second window | **Confirmed** (pictures 13-1, 13-2) |
| F1 | Four columns: the message is squeezed | **Confirmed** (picture 12; J04-9) |
| F12 | The palette lists what cannot be run first | **Confirmed** (picture 10; J04-8) |
| F2 | Starting a workflow from the palette in Mail shows nothing | **Fixed since**: in an exploratory run "triage" and Return from the palette in the mail window opened Triage; `MailCommand.swift:74–79` |
| F23 | Esc in Mail goes to the Dashboard | **Confirmed**, and it applies inside a search (J04-6) |

## Campaign readiness

A campaign makes finding a daily need of a different kind: not "that
conversation" but "everyone in this campaign who has not answered",
"what did I send her", "who bounced".

- **Finding by person: no.** Search finds conversations. There is no
  result that is a person with their conversations under them, and
  the palette does not find people or mail at all (J04-7).
- **Finding by state: no.** There is nothing to search on: a
  conversation has labels and read or unread; a campaign's state per
  person does not exist yet. The list's "Waiting" chip (seen on a
  row in an exploratory run) is the nearest thing and is per
  conversation.
- **A list that explains itself: no.** A campaign's audience list
  must say what it is, how many, and why each row is there. The
  result list today does none of the three (J04-2, J04-3).
- **Acting on several: not walked.** Selection of several rows and
  acting on all was not tested here; with archive leaving no receipt
  in results (J04-5), acting on twenty would be blind.
- **The palette as the way in: possible.** "Go to campaign …" or
  "Start today's round" would sit naturally among its commands, as
  the workflows already do.
