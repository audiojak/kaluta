# 14. Say how a campaign is going

**The job.** A week into an outreach to thirty people, answer four
questions without opening thirty conversations: how many were sent,
who has answered, who bounced, and what is now owed (by the user, and
to the user).

**Where:** the Dashboard, the sidebar, search, Sent, Contacts, and
Kaluta's column.

**How it was walked.** `walks/14-how-is-it-going.walk`, pressed on the
build Mac on the demo mailbox with fake agents, light; the Dashboard at
1200 by 1000 so all of it shows, the rest at 1200 by 760. Every place a
figure could be was looked in. The demo has no campaign, no bounce and
no known contacts, so "the campaign" is whatever a search or label can
gather. Not reached: a contact's page with mail on it (the demo's
Contacts is empty; the atlas has one, `img/atlas/contact-page-light.png`),
and a real answer from Kaluta (the fake agent echoes the question).

The only wait on a model in this job is asking Kaluta to count, which
on a real account is one turn of searching and reading, in front of the
user, with an answer in prose.

## The steps

| # | Keys | What happens | Picture |
|---|---|---|---|
| 1 | Esc, (wait) | The Dashboard. Seven cards, each with one count for today: "6 waiting on your answer", "14 with no answer", "1 waiting on you". Nothing about any one subject, and nothing over time. | [01](img/14/01-dashboard-light.png) |
| 2 | m | The mail window. The sidebar's numbers are unread counts; the `Waiting` label has none. | [02](img/14/02-mail-sidebar-light.png) |
| 3 | / `label:Waiting` Return | A list of conversations being waited on. No number of them. | [03](img/14/03-label-waiting-light.png) |
| 4 | / ⌘A `from:mailer-daemon` Return | "No Results". The only way to look for a bounce is to know what its sender is called. | [04](img/14/04-no-bounces-light.png) |
| 5 | ⌘3 | Sent: "67 unread"; conversations by the other person's name. | [05](img/14/05-sent-light.png) |
| 6 | ⌘K "Go to Contacts" Return | Contacts: "0 contacts", and a card asking whether Kaluta should learn about people. | [06](img/14/06-contacts-light.png) |
| 7 | ⌘K, the question, Return | Kaluta's column opens. (Fake agent: the question comes back.) | [07](img/14/07-ask-kaluta-light.png) |

**Count for the walk:** 106 keys, 94 of them typed text; 6 changes of
screen; no mouse. **Figures found: none of the four.**

## Where today's app gives out

1. **How many were sent.** Nothing ties thirty sends together. If they
   went as one message there is one row in Sent; if as thirty, thirty
   rows among everything else, found again only by subject search, and
   the list that comes back has no count. Kaluta records each message
   it helped write, with recipients and when it was sent
   (`crates/mail-store/src/compositions.rs:215`, `:357`, `:453`), but
   only the Writing Guide's learning reads that.
2. **Who has answered.** Per conversation the app knows: a wait ends as
   *answered* when anything arrives in the thread
   (`crates/mail-store/src/waiting.rs:113`, `:179`). The interface
   shows the ones still waiting (label, workflow) and never the ones
   that ended, so "9 of 30 answered" has to be made by subtraction from
   a number the app also does not show.
3. **Who bounced.** Nothing. A delivery failure is an ordinary message
   in the Inbox; Triage may call it automated. In the waiting table it
   ends the wait as an answer. The only bounce handling in the core is
   for agent mailboxes (`crates/provider-agentmail/src/labels.rs:34`),
   not the user's account.
4. **What is owed.** Replies' count is what the user owes across all
   mail; Waiting on others' count is what is owed to the user across
   all mail. A contact's page has *You owe* and *They owe* for one
   person (atlas picture), when learning is on. Nothing sums either
   over a set of people.
5. **Asking Kaluta.** This is the real route today: its tools can
   search, list labels with totals and read threads
   (`crates/agent-mcp/src/catalog.rs:54`, `:84`), within 200
   conversations a call (`crates/permissions/src/lib.rs:19`). The
   answer is a paragraph in a column about 320 points wide, made afresh each time
   it is asked, with nothing to check it against.

**The least the app would need:** a name that thirty sends share, kept
when they are sent; per person under that name one of a few states
(sent, answered, bounced, followed up, let go), set by what already
happens in the waiting table plus bounce detection; and one place that
shows the counts of each and opens the list behind each count. Counts,
not rates (the plan's rule): "30 sent · 9 answered · 2 bounced · 19
waiting, 12 of them due a follow-up".

## Findings

| Id | Sev. | Finding | Where | Rests on |
|---|---|---|---|---|
| J14-1 | 4 | **None of the four figures exists anywhere in the interface.** Sent, answered, bounced, owed: for a set of people there is no count of any of them, and no list of the answered. | whole app | pictures 01 to 06 |
| J14-2 | 4 | **Bounces are not detected for the user's account,** and inside a waited-on thread one is recorded as an answer. A campaign's dead addresses are invisible and are counted as successes. | core | `mail-store/src/waiting.rs:179–186`; `provider-agentmail/src/labels.rs:34` is the only bounce code |
| J14-3 | 3 | **Lists have no size.** Search results are titled "Search Results" with no query and no number; a label's list has none; the sidebar's numbers are unread counts, so `Waiting` (fourteen conversations) shows nothing and `Customers` shows 27 unread. Sent's subtitle is "67 unread". The core has totals (the agent's label tool returns them). | mail window | pictures 02, 03, 05; `SidebarView.swift:225–231`; `agent-mcp/src/catalog.rs:84` |
| J14-4 | 3 | **Ended waits disappear.** *Answered* and *let go* are stored with their times and never shown. Who answered, and how long each took, is in the database and nowhere on screen. | Waiting on others | `mail-store/src/waiting.rs:113`; picture 03 shows only the waiting |
| J14-5 | 2 | **The Dashboard counts today's work, not the state of anything.** Its seven figures are sizes of today's sets; there is no figure the user chose and none that persists to tomorrow. | Dashboard | picture 01; `kaluta-core/src/workflows.rs:80–100`, `:129` |
| J14-6 | 2 | **While searching, the sidebar still marks Inbox as where the user is,** and the title is "Search Results" for every search. Nothing on screen but the search field says what set is shown. | mail window | pictures 03, 04 |
| J14-7 | 2 | **A search with no results suggests a spelling mistake.** "Check the spelling or try a new search" under `from:mailer-daemon`: for an operator search the useful line is what was searched and where (all mail, not this mailbox). | mail window | picture 04 |
| J14-8 | 2 | **Contacts is empty until a setting on another concern is turned on,** and the card that offers it names the agent programs it will run. People the user has written to forty times are not contacts. A campaign's audience cannot be looked at here. | Contacts | picture 06 |
| J14-9 | 1 | **Mail per person is counted but not shown as a count.** Sent to them, received from them, first and latest are computed for the contact page; the page shows topics and debts. | contact page | `mail-store/src/contact_page.rs:41–48`; atlas `contact-page-light.png` |
| J14-10 | 1 | **A first-run card pushes the Inbox down by 100 points** ("Categories… Keep / Turn Off") and names the mail service. It is in every walk that opens the mail window. | mail window | picture 02 |

## November's findings for this job

No November page. The nearest findings:

| November | Now |
|---|---|
| (job 7) Waiting cannot be seen from the mail window. | **Fixed in part**: the chip and the label (picture 03). No count, no age. |
| F12 (2) The toolbar is ten or more unlabelled icons. | **Confirmed**: eleven in picture 03, two of them near-identical boxes. |
| F13 (2) The results do not say what they are results for. | **Confirmed** (J14-3, J14-6). |
| F5 (3) The assistant is called by its backend's name. | **Fixed** in Kaluta's column and the prompt; the Contacts card still names the agent programs (picture 06), which may be meant, as it asks consent to run them. |

## What is good

The pieces of an honest report are already being collected for other
reasons: every assisted send with its recipients, every wait with how
it ended and when, mail counts per person. `label:Waiting` as a search
is the right idea, a state that can be listed, and the Dashboard's
plain phrases ("14 with no answer") are the right voice for campaign
figures.

## Campaign readiness

| A campaign needs of this surface | Today |
|---|---|
| Sent: how many, to whom, when | recorded per assisted message; not shown |
| Answered: who, when | recorded per conversation; not shown once ended |
| Bounced | not detected |
| Waiting, and due a follow-up | yes for all mail together; not for a set |
| Owed by the user | Replies' count, all mail together |
| An outcome per person (yes, no, later) | no; a tag on a contact is the nearest, set by hand |
| One place for the figures | no |
