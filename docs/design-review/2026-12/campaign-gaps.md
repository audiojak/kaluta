# What a campaign needs, against what Kaluta has — 2026-12-13

One table for the four campaign jobs ([11](11-send-to-many.md),
[12](12-follow-up.md), [13](13-batch-replies.md),
[14](14-how-is-it-going.md)). A campaign here is what the plan
describes: one ask sent to many people from the user's own mailbox,
follow-ups to those who have not answered, a state per person, and a
daily round of replies.

Each capability is marked one of three ways:

- **interface**: a person can do it in today's app, by key or click;
- **core only**: the store or the core can do it, or holds what it
  would be built from, but no screen leads to it (file and line given);
- **missing**: nothing in the app does it.

The last column is the nearest thing Kaluta has today, whichever of the
three it is. Paths are from the repository's root; `core/` stands for
`crates/kaluta-core/src/`, `store/` for `crates/mail-store/src/`,
`mcp/` for `crates/agent-mcp/src/`, `app/` for `macos/Kaluta/`.

| # | A campaign needs | Today | Where | The nearest thing Kaluta has |
|---|---|---|---|---|
| 1 | **An audience from a search or a list** | core only | `store/search/parse.rs:373` (`tag:`), `mcp/catalog.rs:54` (`mail_search`), `app/App/AppModel.swift:995` (the selection goes to Kaluta as thread ids), `core/guide.rs:938` (audience groups with members) | Search finds the conversations and ⌘A selects them, but a selection is a set of *conversations*, and nothing turns it into a set of *people*: with more than one selected, Reply and Forward are unavailable (`AppModel.swift:1272`) and New Message opens empty. Contact tags (`tag:customer`) and the writing guide's audience groups are both named sets of people; neither can be written to. |
| 2 | **Exclusions** (already replied, in another conversation, duplicates, tests; and by hand) | missing | — | Search has `-term`, `-label:`, `-tag:` (spec §8), so a query can leave people out while it is typed. Nothing keeps the list of who was struck out or why, and nothing knows "already answered" as a search term. ⌘-click takes a row out of a selection, which lasts until the next click. |
| 3 | **A template with per-person parts** | interface, for one person | `app/Features/Snippets/SnippetText.swift:6–18` | A snippet's `{first name}` is filled once, on insertion, from the **first** To recipient. It is the only placeholder; it is not kept as a placeholder in the draft, so the same draft cannot be re-addressed. No variant per segment, no optional line per person. |
| 4 | **Review a sample, then send the rest** | missing | `core/agents/approvals.rs:19`, spec §10.4 | Every send Kaluta proposes ends on its own *Review and Send* composer, and sends are left out of *Approve These* by decision (ADR 0018). That is the right rule for one email and is exactly what "send the rest" needs amending. A parked send is rejected after ten minutes unanswered. |
| 5 | **Paced sending that resumes after an error** | core only | `core/scheduled.rs:86` (`schedule_send`), `:122` (`send_scheduled_due`), `store/outbox.rs:72`, `:437` | Send Later is one draft with one time; thirty drafts could each carry a time a minute apart, which is pacing, but each must be scheduled by hand in its own composer. The outbox retries in order and keeps going after a restart. A scheduled draft that fails becomes an ordinary draft and is reported once (`scheduled.rs:133–139`); nothing says "17 of 30 went, 13 to go". Kaluta must be running at each time (ADR 0022). |
| 6 | **Knowing what was sent** (and to whom, once, with no gaps or duplicates) | core only | `store/compositions.rs:215`, `:357` (`draft_sent`), `:453` (`sent_since`); `store/outbox.rs:528` (`entries`) | The Sent mailbox, and `in:sent subject:"…"`. A list with no count, of conversations, not of people. The composition record ties an AI-written draft to the Message-ID it was sent under, per draft; nothing groups thirty of them as one send. |
| 7 | **A follow-up on the same thread to those who have not answered** | interface, one at a time | `store/waiting.rs:162` (`due`), `core/waiting.rs:432` (nudges), `:492` (`restart_waiting`) | Waiting on others: each unanswered sent conversation, *Nudge* (Return), a follow-up written ahead, the editable email, ⌘Return. It replies on the same thread and restarts the wait. It is one conversation at a time by design, and the check that feeds it reads at most 100 sent messages a day (`core/waiting.rs:26`) and only those the agent judges to expect an answer. |
| 8 | **Stop on reply** (do not write again to someone who has answered) | core only | `store/waiting.rs:179` (`answered`), `core/waiting.rs:202` (`settle_answered`), `core/watches.rs:30` | A reply in the thread ends the wait and takes the `Waiting` label off, without the user doing anything. That stops a *nudge* being offered. It does not stop a *scheduled draft*: Send Later knows nothing of the thread it answers (`store/scheduled.rs:20`). |
| 9 | **Reply detection under another subject or a new thread** | missing | `store/waiting.rs:179–186` | "Answered" means a message from someone else *in the same thread*. A person who answers in a new message keeps their wait and would be nudged. The contact page's *Recent conversations* (`store/contact_page.rs:112`) finds mail by person rather than by thread, which is the query a campaign would need. |
| 10 | **Bounce detection** | missing | `store/waiting.rs:19–20` | `mailer-daemon` is in a list of addresses that never answer, used only to decide whether a sent message was *to* a person. A bounce that lands in the thread is a message from someone else, so it **ends the wait as "Answered"**. The agent-mailbox provider maps a `bounced` label (`crates/provider-agentmail/src/labels.rs:34`); nothing does for the user's own account. By hand: `from:mailer-daemon` in search. |
| 11 | **Classifying replies** (interested, a question owed, declined, asked to stop, nothing needed) | core only | `core/triage.rs:79–107` (`needs_reply`, `options`, `category`, `reason`) | Triage's suggestion already decides, per conversation, whether a reply is owed and what the likely answers are, with a one-line reason. Its kinds are about what *the user* should do next (reply, task, archive), not about what *the other person said*; there is no "declined" or "asked to stop". |
| 12 | **A state per person** | missing | `store/waiting.rs:113` (`waiting`, `answered`, `let_go`, per thread) | Three states, per conversation, for one purpose. A label can stand in for a state the mail service can see (`Waiting`, `Task` are used this way, principle 1), applied to many at once with `l`. Contact facts hold *You owe* and *They owe* per person (spec §14.16) but are learned, not set. |
| 13 | **Standing rules for every unsent draft** | core only | `crates/writing-guide/src/guide.rs:27` (scope), `:52` (check), `:293`; `mcp/catalog.rs:260` (`guide_propose_rule`) | A writing-guide entry scoped to an audience group, with a check the core can test without an agent (a banned phrase, a required one), is nearly this. But a rule told to Kaluta is *proposed* and waits in Teach Kaluta; once accepted it shapes drafts written afterwards. Answers already written ahead are kept until the conversation changes (`core/reply_answers.rs:7`), so they do not pick it up. |
| 14 | **Counts** (sent, replied, bounced, owed, new) | missing | `core/workflows.rs:80–100`, `:129`; `store/contact_page.rs:41` | The Dashboard counts what is left in each workflow and what was decided today, for the whole mailbox. The sidebar shows unread, not totals (`app/Features/Sidebar/SidebarView.swift:225–231`). A contact page counts messages each way with one person. `mail_list_labels` returns totals to the agent (`mcp/catalog.rs:84`), so Kaluta can be *asked* for a label's count. |
| 15 | **An outcome** (the thing the campaign is for, often outside mail) | missing | — | A label or a contact tag set by hand ("joined"), found again with `label:` or `tag:`. Nothing records an aim or counts towards it. |

## Read across

- **Two of fifteen can be done by a person today** (3 and 7), each for
  one person or one conversation at a time. Thirty follow-ups are 92
  keys ([12](12-follow-up.md)). They are the parts worth keeping.
- **Six are in the core with no way in** (1, 5, 6, 8, 11, 13). The
  pieces are real: a search that returns a set, a time on a draft, a
  record of each send, a wait that ends itself, a judgement of what a
  message needs, a rule with a scope. A campaign is mostly these six
  given one object to belong to.
- **Seven are missing** (2, 4, 9, 10, 12, 14, 15). One of them, 4, is a
  decision to amend rather than code to write. Two, 9 and 10, are
  defects in Waiting on others today, with or without campaigns: a
  bounce reads as an answer, and an answer under a new subject does
  not.

## Three things today's app does wrong for many recipients

These are not gaps but behaviours that would mislead anyone who tried
a campaign by hand today. Each is from the source and was not run.

1. **One message to many is one wait.** It is named after the first To
   recipient (`store/waiting.rs:259`) and the first answer from anyone
   ends it for everyone (`:179`).
2. **Bcc recipients are not waited on.** Whether a sent message was to
   a person is decided from To and Cc alone (`store/waiting.rs:44`), so
   the usual way of writing to thirty people privately leaves no wait
   at all.
3. **`{first name}` is the first recipient's.** A snippet inserted in a
   message to thirty greets all of them by one name
   (`app/Features/Snippets/SnippetText.swift:6–18`), and inserted from
   the command palette before anyone is addressed it is filled with
   nothing (`app/Features/Snippets/AppModel+Snippets.swift:26`).

## What the pieces are keyed by

The reason the pieces do not add up to a campaign is in what each is
keyed by:

| Piece | Keyed by | A campaign needs it keyed by |
|---|---|---|
| Selection, labels | conversation | person |
| Send Later (`scheduled_sends`) | draft | draft, in a wave |
| Waiting (`waiting`) | conversation | person, in a campaign |
| Composition record | draft | draft, in a wave |
| Triage suggestion, ready answers | conversation | conversation, in a campaign |
| Writing-guide scope | audience group, person, domain | campaign |
| Contact facts, tags | person | person (as is) |

Only contacts are keyed by person. The least model that would join the
rest is a campaign row and a membership row (campaign, person, the
conversation it happened in, state, wave), with the existing tables
pointing at it.
