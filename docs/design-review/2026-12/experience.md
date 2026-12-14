# The experience, end to end

Part 9 of `docs/plans/visual-audit-2026-12.md`. The other pages each
propose a part. This one puts them together as a morning, and the
prototype lets it be done by hand:
[prototype/index.html](prototype/index.html). Open the file in a
browser; it is one file and loads nothing.

The prototype shows how it feels to move through, not how the app
behaves. Nothing is sent, stored or inferred, every person is
invented, and what Kaluta "drafts" is written into the file.

## The idea in one paragraph

One window. On the left, the places; on the right, one column that is
always one thing: today, a list, a conversation, a campaign. Return
goes in, Esc comes back, and the keys at the foot of every page say
what else can be done. Kaluta has things ready before they are asked
for and never does them unasked. A day of mail starts with a number
of minutes and ends with a line saying it is done.

## A morning

| | What happens | Keys | In the prototype |
|---|---|---|---|
| 1 | The window opens on **Today**: *About 26 minutes of mail today*, what is next, four workflows, two campaigns, the week | — | [#today](prototype/index.html#today) |
| 2 | Look at the Inbox, grouped by what is needed | I, G | [#inbox/grouped](prototype/index.html#inbox/grouped) |
| 3 | Open the first; Kaluta has three answers ready; take the first; on to the next | Return, 1, J | #conv |
| 4 | Archive two without leaving; undo one | E, E, Z | |
| 5 | Back to the list, where one was | Esc | |
| 6 | Go to the campaign: 4 of 6 agreed, 4 replies to answer, 52 due a follow-up | C | [#campaign/partners/answer](prototype/index.html#campaign/partners/answer) |
| 7 | Do the round: each reply, Kaluta's draft, the state it will mark; send and next, four times | Return, then ⌘Return ×4 | [#round/partners](prototype/index.html#round/partners) |
| 8 | *That's the round.* Back on the campaign's page, the counts have moved | Return | |
| 9 | Review the follow-up to those who have not answered | F | |
| 10 | Start a new campaign: the aim, the people and who is left out, the message, five to read, the rest a line each | ⌘K "new", then Return through the steps | [#new/0](prototype/index.html#new/0) |
| 11 | Anywhere: go anywhere | ⌘K or / | |

Steps 1 to 5 are about forty keys and no mouse. The same morning in
today's app is in the walk pages (01, 02, 11 to 14), with its counts.

## Switches

At the top of the prototype: **Paper** or **Today's look** (the same
screens in the present system's type and colour, to judge the
direction apart from the arrangement); **Light** or **Dark**; and the
window at **820**, **1200** or **1600** points wide (at 820 the
sidebar hides and rows take two lines).

## Five things it is trying to prove

1. **One column is enough,** if the conversation says where one is and
   what is next, and J, K and E work without going back.
2. **A list row can say what the reader used to:** a subject, twelve
   words, and what Kaluta has ready.
3. **A campaign is a page and a round,** not a mode. Its replies are
   ordinary mail that knows what it belongs to.
4. **Many can be sent with nothing unread,** by reading five whole and
   then only what differs.
5. **Figures can sit under the day's work** without turning it into a
   score.

## What it does not show

- Writing a new message, search results, Tasks, the knowledge pages
  and Settings: each is a page in the same column and is a stub here.
- Kaluta's answer sheet (`layouts.md`), beyond the prompt at the foot.
- Sending as it progresses over an hour, errors, and resuming.
- HTML mail, attachments, and long conversations.
- VoiceOver, larger text and Increase Contrast, which a web page can
  only suggest.

## What to look at first

If there is time for one thing: open the prototype, press I, Return,
then J a few times and E, then Esc. That is the whole decision about
the mail window. Then C and Return for the round, which is the whole
case for campaigns.
