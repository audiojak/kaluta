# Kaluta design system

A small design system for the macOS app. It exists so that the app looks
like one piece, sits naturally next to Mail on macOS 26, and does not
repeat mistakes such as the rule under the list header that ran into the
floating sidebar (oagc-0cw).

The code lives in `macos/Kaluta/Design/`:

| File | Holds |
| --- | --- |
| `Tokens.swift` | `Space`, `Radius`, `TypeRole`, `Tone` |
| `Surfaces.swift` | `glassCapsule()`, `card(_:)`, `bandBackground(_:)`, `columnHeader { }` |
| `Components.swift` | `ListHeaderBar`, `InsetRule`, `PaneDivider`, `Banner`, `LabelChip`, `CategoryChip`, `Dialog`, `CancelButton`, `TipCard`, `CapsuleTabs`, `AnswerButton`, `hoverHelp` |
| `DueDay.swift` | how a task's due day reads and groups |

`docs/design-inventory.md` lists every pattern in the app against this
document (2026-09-29), with the inconsistencies still to fix.

`scripts/design-lint.sh` checks the rules below that a grep can check:
literal padding, stack or grid spacing and corner radii, a raw
`Divider()`, status colours not taken from `Tone`, and a Cancel that is not
a `CancelButton`. `scripts/help-lint.py` checks that every control has a
hover description and that none ends with a full stop.
`scripts/test-macos.sh` runs both in strict mode.

## Principles

1. **The system first.** Use the platform's own surfaces: the split view,
   toolbar, glass, scroll-edge effects, `ContentUnavailableView`, and
   system colours. Draw something custom only when the platform has
   nothing for it.
2. **Content goes edge to edge; chrome floats.** On macOS 26 the sidebar
   and toolbar float over content as glass. Columns extend beneath them.
   So nothing a column draws may assume where its visible edge is.
3. **Separation by space before lines.** Group with spacing and type
   weight. A rule is the last resort, and never a full-width one.
4. **One way to do each thing.** Each kind of notice has one surface and
   each kind of separator has one component.

## Tokens

### Spacing (`Space`)

| Token | pt | Use |
| --- | --- | --- |
| `hair` | 2 | inside chips; between a title and its subtitle |
| `xs` | 4 | icon to text; rows of a tight list |
| `s` | 6 | vertical padding of compact bars and banners |
| `m` | 8 | default gap between controls; vertical padding of capsules |
| `l` | 12 | horizontal padding of bars and banners in a column |
| `xl` | 16 | horizontal padding of glass capsules; panel padding |
| `xxl` | 20 | the reader's margins (as in Mail); gaps between sections |
| `xxxl` | 24 | sheet padding |
| `page` | 32 | full-window pages (onboarding) |

Nothing in between. When a layout seems to need 10, it gets 8 or 12. Zero
is always allowed. A measurement that aligns one thing with another (the
routine activity line under its name, past the icon) is a named constant
in its view, not a spacing token.

### Measure (`Measure`)

`reading` 720: the widest a reading column or a form gets (ADR 0028
line 10). In a wider window the column centres and nothing stretches.
An open conversation, a page of the Writing Guide and a fact use it.

### Radii (`Radius`)

`chip` 4 (label chips), `control` 6 (attachment tiles, small filled
controls), `card` 8 (cards), `panel` 12 (floating panels). Capsules use
`.capsule`, never a large radius.

### Type (`TypeRole`)

| Role | SwiftUI | Where |
| --- | --- | --- |
| `title` | title3 semibold | the reader's subject; sheet titles |
| `heading` | headline | panel headings (the agent column's name) |
| `groupLabel` | subheadline semibold | groups inside a panel |
| `meta` | callout | bars, banners, notices, chips in SwiftUI |
| `caption` | caption | fine print |
| `body` | body | Settings rows, detail values |
| `code` / `codeCaption` | body / caption, monospaced | ids, paths, logs |
| `fine` | caption2 | the sidebar's sync detail |
| `numeric` | callout, monospaced digits | figures that change in place: Clean Up's progress card |
| `figure` | title3 semibold, monospaced digits | a card's headline figure ("62%") |
| `welcome` | title semibold | onboarding's heading |
| `display` | title semibold | the one thing a page is about: a decision's statement in Review mode, the count on its band |
| `reading` | title3 | reading text beside `display`: quotes, explanations, scopes |

The AppKit thread row uses `TypeRole.rowSender(unread:)` (13 pt, semibold
when unread), `rowSubject(unread:)` (12 pt, medium when unread),
`rowSecondary` (12 pt), `chip` (11 pt medium) and `rowCount` (11 pt
semibold); the composer uses `field` and `composerBody`. No view uses a
raw `.font(.callout)` or `systemFont(ofSize:)`: design lint flags them.

The thread row is calm, as in Mail: sender and date, the subject, two
lines of preview, and a hairline (`separatorColor`) inset to the text
column between rows, hidden under the selection. The thread's message
count sits beside the date in the accent colour, not as "(3)" after the
names; a replied arrow sits under the unread dot when you answered; the
Important marker is left out where every row is Important.

### Colour (`Tone`)

Always system colours underneath, so light and dark, Increase Contrast and
the user's accent colour follow without extra work.

| Token | Is | Use |
| --- | --- | --- |
| `unread` / `unreadNS` | accent colour | the unread dot, as in Mail |
| `important` / `importantNS` | system yellow | Gmail's Important marker |
| `chipFill(hex:)` | label colour at 28 % | label chips; labels without a colour use tertiary label |
| `highlight` | tint at 25 % | the keyboard-highlighted item inside glass |
| `controlFill` | quaternary at 60 % | small filled controls (attachments) |
| `newItems` | system red | the dot on a sidebar entry with something new since the user looked (Writing Guide, Facts), as app badges are red |
| `changedText` | accent at 22 % | the user's own words beside an AI draft (a proposed rule's evidence); the AI's replaced words are struck through in secondary instead |
| `Intent.attention` | yellow at 14 %, outlined in cards | needs the user: sign in again, approve a send |
| `Intent.info` | tint at 10 % | worth knowing: created by an agent, your own prompt |
| `Intent.caution` | orange at 10 % | a consequence: a draft could not be saved |
| `Intent.neutral` | quaternary at 45 % | resting cards, the remote-images notice |

Status text takes its colour from `Tone`, never a literal:

| Token | Is | Use |
| --- | --- | --- |
| `failure` / `failureNS` | system red | something failed: an error line, a failed tool call, a failed run |
| `caution` / `cautionNS` | system orange | a consequence to weigh: an overdue task, a prompt missing its safety lines, unpublished changes, a request waiting on you |
| `approved` | system green | an approved agent action |
| `category(_:)` | a system colour per category | a task category's chip: one each for the starting set, others by name (never red, orange, yellow or pink) |

Red is only for failure (a failed tool call, an attachment error) and the
new-items dot, which is a badge, not text. Green
is only for "approved". Orange is text or a band's fill, never an error.

## Surfaces

| Surface | API | Rules |
| --- | --- | --- |
| Glass capsule | `.glassCapsule()` | Inset with a margin, never pinned to a column edge; no dividers inside. The undo notice floats over the list; the agent prompt sits in a strip of its own under the reader, since the reader's web view cannot leave room for anything floating over it. |
| Column header | `.columnHeader { … }` | A `safeAreaBar` at the top of a column with the hard scroll-edge effect. The content scrolls under it; the system draws the edge. It never draws its own rule. |
| Card | `.card(intent)` | On the background, in content. The only content with outlines (attention cards only). |
| Band | `Banner` (uses `.bandBackground`) | Full column width inside the column's safe area, tinted by intent, no rule above or below. |

## Components

- **`ListHeaderBar`**: the controls at the top of a column (the Inbox's
  Important-only switch, category tabs). Always inside `.columnHeader`.
- **`InsetRule`**: a separator between items inside a panel, inset on
  both sides. The only rule content may draw.
- **`PaneDivider`**: a vertical rule between two panes that share a
  column (the reader and the agent column), or between a sheet's content
  and its button bar.
- **`KeyHints`**: a picker's footer: the keys that work in it, each a
  `Keycap` and a word ("↑↓ Select", "Return Choose", "Esc Close"). It
  lists only keys that do work there, and says what Return does for what
  is typed (the label picker: Apply first, Remove first, Create).
- **`TimePickerView`**: a field that reads a typed time ("8am", "in 3
  days", "Aug 7") over the ready choices, with `KeyHints`. The typed time
  is read by the system's date detector (`TimeInput`); Kaluta has no
  grammar of its own, and the field's prompt names only what reads.
- **`KnowledgeView`**: What Kaluta Knows: `CapsuleTabs` over one list of
  facts and guide entries, each row's scope in a quiet tag at its right.
- **`PaletteView`**: the command palette (⌘K): a field over every
  `MailCommand`, each row its name and `Keycap`, greyed out with the
  reason when it cannot run; the last row asks Kaluta what was typed.
  `KeyHints` below.
- **`SnippetPickerView`**: the `/` popover in the composer: a filter
  field over the snippets by name, `KeyHints` ("Esc Type /").
- **`ScheduledStrip`**: over the Drafts list, a line per draft that will
  be sent later (a clock, its subject and time); a click opens the draft.
- **`Banner`**: icon, one line and optional small buttons, by intent.
  `inset:` lines it up with the content it sits over (the reader uses
  `Space.xxl`).
- **`LabelChip`**: a label's name on its faint colour (SwiftUI). Thread
  rows draw the same chip as attributed text (`ThreadRowView`), in
  `TypeRole.chip` on `Tone.chipFill`, `Radius.chip`.
- **`CategoryChip`**: a task's category, the label chip's shape on the
  category's colour (`Tone.category`), so a category keeps its colour
  wherever it appears. `selected: true` gives the stronger fill used where
  a category is chosen (the task dialog's row of chips).
- **`TipCard`**: introduces a feature, as Mail introduces Categories: an
  icon, a title, one sentence, the main action and a dismiss ("Turn Off",
  "Not Now"). An info card under the Inbox's header, one tip at a time
  (`Tip`: Clean Up when the Inbox holds more than 1,000 conversations,
  Categories, Important Only, the agent); any button puts it away for
  good, and opening Clean Up retires its tip.
- **`CapsuleTabs`**: tabs at the top of a list column as pills (the
  Inbox's categories, Tasks' Open and Done): a symbol each, and the
  chosen one widens to show its name. With two tabs whose names fit,
  both show their names. The highlight slides
  to the chosen pill (`.snappy`, 0.2 s; none with Reduce Motion).
- **`AnswerButton`**: one of a question's set answers as a large button
  (the writing guide's questions): a number key (1 to 9), the answer, and
  a check on the answer given before. Choosing it answers and goes on, so
  such a question has no Save; *Back* returns to the question before.
  `detail:` adds a secondary caption line under the answer, for choices
  that need a sentence each (the agent-mail services).
- **Review mode** (proposed rules, proposed facts; `ReviewModeView`):
  deciding takes the whole window, entered only from the page's
  `ReviewBand` (the count in `TypeRole.display`, one prominent *Review*
  button, `.card(.attention)`), the sidebar badge or a notification;
  *Done* (Esc) leaves. Left, the queue (`ReviewQueueView`, 340 points):
  one row per decision, symbol, statement in `TypeRole.heading`, caption;
  decided rows dim to 0.55 with an outcome symbol and stay until Done.
  Right, the decision as a document at a 680-point reading width: a cue
  row (kind, category, source chips in `TypeRole.groupLabel`), the
  statement in `TypeRole.display`, reading text in `TypeRole.reading`,
  quotes as blockquotes with a 3-point tinted rule, conflicts in
  `.card(.caution)`; the actions in a `.bar` strip pinned to the bottom,
  `.controlSize(.large)`, with the keys named beside them. The page's
  actions are in the window toolbar, never in a strip over the list.
- **`NewDot`**: the small red dot after a sidebar entry with something
  new since the user last looked (proposed rules on the Writing Guide,
  proposed facts on Facts, spec §14.10). It clears when
  the user opens the section; it is not a count (the badge counts).
- **Empty states**: `ContentUnavailableView`, with a title, an SF Symbol
  and at most one sentence.
- **Menus** keep `Divider()` as their separator; mark the line `// menu`.
- **Hover descriptions:** every button, menu button, toggle and picker
  has a `.hoverHelp(...)` saying what it does, in a short sentence without a
  full stop, with its shortcut in parentheses when it has one ("Archive
  (e)"). Menu items, context-menu items and confirmation-dialog buttons
  show no tooltips on macOS and are exempt (mark `// no-help: <why>`
  where the check cannot tell). `scripts/help-lint.py --strict` runs in
  `test-macos.sh`. Why not plain `.help`: on macOS 26 SwiftUI's tool tips
  do not appear in column-header bars or on buttons in Settings forms
  (checked by hovering, 2026-09-28), and never reach the window toolbar.
  `.hoverHelp` adds an AppKit tool tip over the control that lets clicks
  through; toolbar buttons keep `.help` and `ToolbarHelp`, which
  `ToolbarToolTips` copies onto the toolbar items.

### Toolbar

The toolbar is laid out like Mail's: New Message in the list column's
toolbar (`ListToolbar`), at its trailing edge; then, from the reader's
leading edge, glass groups separated by `ToolbarSpacer(.fixed)`, from
most to least often used: reply, reply all and forward; archive, trash
and junk; label and star; then the agent's toggle; search at the
trailing edge. Each button has a help tag naming its shortcut, is
disabled rather than hidden when it has no target, and does exactly what
the matching Message menu item does.

## Patterns

### Dialogs (sheets)

`Dialog` is every sheet that asks for a decision or a short form: the task
dialog, Import Mailbox, a routine's prompt, the routine hand-off.

- A title in `TypeRole.title`, in title case, naming the action ("Import
  Mailbox", "New Task"); at most one sentence under it, secondary.
- `Space.xxxl` padding, `DialogMetrics.width` (460) unless the content
  needs its own size (a prompt editor passes `width: nil`).
- The button bar: extra actions leading ("Ask Again", "Reset to
  Generated"); trailing, `CancelButton` (Escape) and then the default
  action with `.keyboardShortcut(.defaultAction)` (Return, drawn
  prominent by the system). Help tags name the keys: "(Esc)", "(Return)".
- Focus starts in the first field (`@FocusState` set on appear).
- Work in progress shows inside the dialog (a small spinner and a line of
  secondary text ending in "…"), never as a second sheet.
- A **table sheet** (the agent's activity log) is the exception: the
  table runs edge to edge, with its button bar under a `PaneDivider`.

A one-question confirmation uses `confirmationDialog` (title a question,
the message the consequence, the destructive button with
`role: .destructive`). An `NSAlert` is only for a warning raised from
AppKit (the mismatched-link warning); its safe choice is first and the
default.

### Clean Up

A window of its own for clearing a mailbox in bulk (spec §14.12;
`Features/CleanUp/`), opened from *Mailbox › Clean Up Mailbox…* and
*Settings › Accounts › Clean Up…*. Use its pattern, ticks over long
AppKit lists with the actions in the window toolbar, for any other work
done over thousands of messages at once.

- **Three columns** in a `NavigationSplitView`: the views as a source
  list (`CleanUpViewKind.shown`: adding a view is one line), with a slot
  at its foot (`CleanUpSidebarFooter`) for the progress card; the groups;
  the messages of the ticked groups. The window cleans the main window's
  open account and says which in its title ("Clean Up — you@example.com").
- **Long lists are AppKit tables** (`CleanUpTables.swift`), in the thread
  row's type and calm: a group is a checkbox, its title
  (`rowSender`), a second line in `rowSecondary`, secondary ("address ·
  aka other names" in Sender and People; the senders' names, "Status
  Alerts, Billing and 2 more", under a domain in Social and Promotions;
  the bucket's range, "1 KB to 10 KB", in Size), and its count right-aligned
  in `rowCount`, secondary (every row has one, so not the accent). A
  message is sender and date over the subject, with its size on the
  subject line in the Size view. Hairlines inset to the text, as thread
  rows.
- **Ticks, not the highlight.** Rows highlight as in the mail lists
  (click, arrows, ⇧ and ⌘, ⌘A); the checkbox or Space ticks, and only
  ticked groups fill the messages column and are acted on. Ticks stay
  while the filter changes (groups found by several filters can go
  together); changing the view or acting clears them.
- **Headers are column headers:** the filter field ("Type a sender…";
  none in Time and Size) over the groups, and "**813 messages** in
  **2 groups**" with *Untick All* over the messages.
- **Actions in the window toolbar**, never in a strip over the list: the
  *Inbox / All Mail* segmented control at the leading edge; then a
  spinner with "Archiving 813 messages…" while an action runs, or
  "Sending changes to Gmail… N left" while the outbox drains; then
  *Archive*, *Trash* and *Spam* in one glass group and *Move* (the Inbox
  and the labels) after a fixed spacer, then *Unsubscribe* (`bell.slash`)
  after another. Disabled, not hidden, with nothing ticked; *Unsubscribe*
  is enabled only in Mailing Lists, Sender and People, when a ticked
  group's newest message carries `List-Unsubscribe`.
- **Unsubscribe always asks** (`CleanUpUnsubscribeDialog`, a `Dialog`):
  the title names the list ("Unsubscribe from Weekly Digest?") or counts
  them; the message says what happens (one request to the host, or a
  message opened for the user to send); with several lists, a
  `.card(.neutral)` lists each by name with "one click at <host>" or "a
  message to <address>" in caption, secondary; *Archive Them Too* is a
  toggle, off. *Cancel* (Esc), *Unsubscribe* (Return). What happened is a
  line over the groups (`CleanUpUnsubscribeNoteView`): "Unsubscribed from
  Weekly Digest" in secondary with a check, a failure in `Tone.failure`
  with the triangle, and *OK* to put it away. A group the user left
  leads its second line with "Unsubscribed".
- **Loading every header** (spec §14.12): an info band (`CleanUpLoadBand`,
  `.bandBackground(.info)`) under the filter, over the groups, since the
  groups fill as headers arrive: "Loading headers for all mail — 11,712
  of 43,118" with a small linear bar (a known total), and under it, in
  `TypeRole.caption`, secondary, that the account's sync window is now
  Everything and where to change it. While Gmail is searched, a small
  spinner and "Finding older mail in Gmail…"; when done, the note stays
  with *OK* until put away. Without IMAP the window first asks with a
  `Dialog` ("Load All Mail": the count and the time as its message, the
  consequence as a caption, *Not Now* (Esc) and *Load All Mail* (Return)).
  Not in the toolbar: the toolbar's status is for actions and the outbox.
- **The progress card** (`CleanUpProgressCard`) sits at the views'
  foot, a `.card(.neutral)` inset `Space.m`: "Inbox Zero" in
  `groupLabel` with the percentage in `TypeRole.figure` on the right; a
  small linear bar (a known total); a sparkline (Swift Charts `LineMark`,
  monotone, 1.5 pt, the tint, no axes or labels, a dot on today's point);
  then At Midnight, Received Today ("+12"), Removed Today ("−310", a real
  minus) and Now, labels secondary and values right-aligned, all in
  `TypeRole.numeric` (digits of one width, so the figures line up and do
  not jitter as they change). It refreshes with the groups.
- **Undo** is the app's: one entry per action on the account's stack
  (⌘Z works from this window too), acknowledged by `UndoNoticeView(origin:
  .cleanUp)` floating over the groups. A notice carries its window's
  origin, so the mail window does not show Clean Up's and the other way
  round.
- **Empty states** are `ContentUnavailableView`: "No Groups Ticked" over
  the messages, the view's own ("No Senders", "No One You've Written To")
  over the groups, and the search one when the filter matches nothing.
  Social and Promotions say whether the scope has none ("No promotions in
  the Inbox.") or the mailbox has no such category at all (IMAP-only and
  agent mailboxes have no Gmail categories).
  Errors are a `Tone.failure` line under the filter.

### Agent mailboxes and service accounts

Spec §7.9, ADR 0015; `Features/Accounts/AgentMailbox.swift`,
`Features/Settings/ServiceAccountSettings.swift`.

- **Create an Agent Mailbox is a `Dialog` in steps** (`AgentMailboxFlow`):
  the service first, as `AnswerButton`s with a `detail` line each (what
  it is and its free tier; 1 and 2 pick); then, when a service account
  for it exists, *Add to <service account>* (its agents and whether it is
  verified as the detail) or *New Service Account…*; then the name. Every
  step after the first has *Back* leading. Adding asks for the name only,
  with the address it will have as a `LabeledContent` (and, on Primitive,
  a *Domain* picker when the service account has verified own domains);
  its button is *Add Agent*, with no terms. A new service account shows
  the service, its terms as a link and *Agree and Create*; AgentMail's
  also asks for *Your email* above the service, prefilled from the open
  Gmail account (a menu beside the field picks another of the user's),
  with one caption sentence on why. After AgentMail's sign-up the sheet
  goes straight to the code (it was emailed at sign-up).
- **The account switcher's sections:** the user's own accounts first,
  untitled; then one menu `Section` per service account, titled
  "AgentMail · you@example.com" (AgentMail by the user's email) or
  "Primitive · jade-emu.primitive.email" (Primitive by its subdomain).
  ⌃1–⌃9 count down the menu as shown. (An AppKit menu does not
  self-snapshot; `-KalutaSnapshotAgentMailbox switcher` prints the
  sections instead.)
- **Settings › Accounts:** a section per service account under the same
  title, below the user's own accounts: first what its agents share
  (`ServiceAccountPane`: *Service* and plan, *Verified* with *Verify…*,
  *Limits* as a caption paragraph under its label, on Primitive *Can
  write to* and *Domains* with *Add Domain…*; then *Add Agent…*, *Copy
  API Key…* and *Open <service>…*), then its agents' rows (name, address,
  *When agents send*, *Remove…*). *Copy API Key…* asks first and says the
  key reaches every agent named; on verified AgentMail it offers *Copy
  Key for <agent> Only* first, as the safer choice.
- **Limits** are the core's words (`serviceAccountLimits`): the unverified
  banner takes their first sentence for AgentMail (its plan has no hourly
  numbers) and the plan's numbers for Primitive; the composer of an agent
  mailbox shows them in full in an info `Banner`.
- **Rules server** (spec §10.6; `Features/Settings/RulesServerSettings.swift`):
  the last line of an agent's row, *Rules server*, with *Publish to a Rules
  Server…* until it publishes, then *Publish Now* and *Stop Publishing…*
  (a `confirmationDialog`: *Stop Publishing*, or *Stop and Remove from
  Server* as the destructive choice). Under it the status line in caption,
  secondary: the server, then "Version 12, published 3 minutes ago"
  (`DateStyle.relative`, refreshed every 30 s), "· a change waits to go"
  while a push is due; the last failure under that as a caption
  `Tone.failure` line with `exclamationmark.triangle`. The sheet is a
  `Dialog` 560 wide: the address and an optional registration token as
  rounded fields, a caption with *How to run one* (the operators' guide);
  then "These go to the server:" in `groupLabel` over a `.card(.neutral)`
  list (scrolling past 300 points) of groups with a semibold `meta` count
  ("4 rules and guidelines", "2 facts", "1 audience group"), each entry its
  statement over a caption ("Guideline · to 1 person · checked"); under the
  card one caption paragraph on what else goes, what never does and the
  facts kept back. Work in progress is the dialog's spinner line
  ("Publishing…"); a refusal is a `Tone.failure` line in the sheet.
- **Cloud agents** (spec §10.6; `Features/Settings/CloudAgentSettings.swift`):
  while the mailbox publishes, a *Cloud agents* line under the status line
  with *Connect a Cloud Agent…*, then each agent not revoked, indented by
  `Space.xl`: its name over a caption ("Connector · Claude · connected 2
  days ago · last used 1 hour ago", "Token · made 5 days ago · not used
  yet"; `DateStyle.relative`, refreshed every minute) and *Revoke…*, a
  `confirmationDialog` titled "Revoke <name>?" with one destructive
  *Revoke* and a message saying what stops. With none, one caption
  sentence on what a connected agent can read. The sheet is a `Dialog`
  600 wide: the name as a rounded field, "It connects as" in `groupLabel`
  over a radio-group `Picker` (*A claude.ai connector or cloud routine
  (recommended)*, *Claude Code, the Agent SDK or a script*) with a caption
  under it; a server without a public URL disables the first and says so
  in a caption `Tone.caution` line. *Make Code* or *Make Token* is the
  default action. The code step is three numbered `meta` lines, each over
  what it needs: the MCP URL, the code in `TypeRole.display` monospaced
  with *Copy* and *New Code* and a caption countdown ("Works once, for
  9:38 more.", every second), and the routine's instructions; then a
  spinner line "Waiting for the agent to sign in…" (the sheet asks the
  server every 5 s) that becomes an `approved` "Connected: …" label. The
  token step opens with the shown-once warning in a `.card(.caution)`,
  then the token, the `claude mcp add` line, a `curl` for the REST and the
  instructions. Text to copy is a `CopyableText`: `codeCaption` (or
  caption, for prose) in a `.quaternary` well (`Radius.control`) with
  *Copy* beside it, which says "Copied" for two seconds; tokens and lines
  holding one are copied concealed from clipboard managers. The only
  button is *Done* (Esc); what was shown is forgotten when the sheet
  closes. Under the agents, a caption line counts the week's reports
  ("12 reports this week", "No reports this week") with a small *Show
  Reports…*, which opens *Cloud Agents' Reports*, a `Dialog` 560 wide: a
  scrolling list (at most 360 high), each report its subject in `heading`
  over a caption ("Weekly outreach routine · to ann@acme.com · sent 2
  hours ago"), a caption label for how it matched the sent mail
  (`checkmark.circle` matched, `clock` waiting, `questionmark.circle`
  "Reported, not seen in the mailbox" in `Tone.caution`) and one
  `Tone.caution` label per guide check it broke. A report's strings are
  the agent's own: `Text(verbatim:)`, never Markdown. *Done* (Esc) only.
  In Review mode a cloud agent's pair is titled "<agent> reported" over
  "In the mailbox's sent mail" instead of "AI drafted" and "You sent".
- **Share with cloud agents**: on an agent mailbox's Facts, a fact's
  detail has the switch (a checkbox `Toggle`) under *Drafts*, with one
  caption line on what it does (a global fact's says every publishing
  agent mailbox sends it; an *Ask before using* one's why it is off by
  default); disabled, with its own caption, for *Never share*.

### Rows with a due day

The task list's rows are the thread row's calm style: the title where the
sender is, the category chip and the email's sender and subject on the
second line, and the due day in the date's slot at the trailing edge.

- The day reads as `DueDay.label`: "Today", "Tomorrow", "Yesterday", a
  weekday within the week ahead, else "Sep 12" (with the year when it is
  not this year's); "No date" is left blank in rows.
- Overdue days are drawn in `Tone.caution`; today's in the accent colour;
  others secondary. Red stays for failure.
- Rows group under `DueDay.Group` headings, in this order: Overdue, Today,
  This Week, Later, No Date. Days are `YYYY-MM-DD` in the user's
  calendar, never instants.

### Status lines, progress and errors

- A list's subtitle is its status line: parts joined with " · " (the
  category, "N unread", "Important only", "Filtered: …"). A missing value
  in a grid is "—".
- Progress: a `.small` spinner beside secondary text ending in "…" for
  unknown lengths; a linear bar for known totals; `.mini` spinners inside
  rows and cards.
- An error is a line of `Tone.failure` text in the surface it concerns
  (`TypeRole.caption` under a control, `TypeRole.meta` in a pane), with the
  `exclamationmark.triangle` symbol when it stands alone. A caution is the
  same in `Tone.caution`. A state that needs the user across the window
  (sign in again) is a `Banner(.attention)`.
- Empty lists use `ContentUnavailableView` when they fill a column; inside
  a form or a list section, one secondary line ("No runs yet").

### Reader

The reader is HTML (`EmailDocument`), so it cannot use the tokens
directly; its CSS keeps to the same scale: values come from `Space` and
`Radius` through `px(_:)`, and design-lint flags any other px in padding,
margin, gap or border-radius.

- The column keeps to `Measure.reading` and centres; the subject and
  the bars above the messages keep to it too.
- Messages are not cards (ADR 0028): each is a `<details>` with an
  initials avatar (32 pt, 26 when collapsed), the sender, the date in
  the reader's style, and the body, divided from the one before by a
  rule. The latest and unread messages open; others show a one-line
  snippet. The message the keys answer, once clicked, has an accent bar
  at its leading edge. Only a draft keeps an outline (dashed).
- Mail that sets its own colours is drawn on **paper** in dark mode (white
  behind the sender's HTML, `Radius.card`): the app never recolours a
  sender's HTML.
- The subject is `TypeRole.title`; the header does not scroll (the web
  view scrolls inside the reader), so it is not a `.columnHeader`.
- **Avatars** (`Avatar`): one initials and colour function for the reader's
  sender circles and `AccountAvatar` ("Last, First" handled, ten colours
  that carry white text), so an address looks the same everywhere.

### Composer

Header rows (From, To, Cc, Bcc, Subject) have a right-aligned secondary
label and an `InsetRule` under each; bars inside the composer (the quote
toggle, the writing-help bar, attachments) sit on an `InsetRule` at their
top, padded `Space.l`. The original message shows in a pane under the
editor (`VSplitView`), hidden with "Hide Original". The writing-help bar
has its own Undo for what it wrote; the app's undo notice is for mail
actions.

### Agent

The prompt is a glass capsule in a strip of its own under the reader (at
most `Measure.reading` wide). Kaluta has no column of its own (ADR 0028
line 7): its conversation is the **answer sheet** (`AnswerSheet`), a
panel (`Radius.panel`, regular material) over the lower 55 % of the
column it was asked in, at most the measure wide, so the reader is never
narrowed. Its header can give it the whole column or close it; Esc
closes it and nothing else. Suggestions float over it as glass chips: ↑ and ↓ or Tab
move, Return chooses, Escape hides, and VoiceOver hears how many there
are. In the answer sheet, your prompt is a `.card(.info)`, the reply is
plain text, thinking and tool calls are disclosure groups, and a proposal
is a `.card(.attention)` while it waits and `.neutral` after. An agent
error is a `Tone.failure` line.

### Workflows

The start screen and the workflows (spec §14.13) are built from
`Design/Workflow.swift` and `Features/Workflows/`. Each workflow may look
like its own place; the vocabulary stays the same.

- **Type**: `TypeRole.workflowDisplay` (34 pt semibold: the item's title),
  `workflowHeadline` (40 pt: the start screen's and an end's one line),
  `workflowContent` (21 pt: the email, a draft, a summary),
  `workflowHeading` (20 pt semibold: a card's name), `workflowContext`
  (15 pt, secondary: who, when, why), `workflowControl` (17 pt semibold:
  decision buttons), `workflowKey` (13 pt: keycaps, pills, labels),
  `workflowFigure` (a score's figure).
- **Colour**: `Tone.workflow(kind)`, one per workflow (Triage indigo,
  Replies teal, Tasks orange, Waiting purple, Reading sand, Agents
  graphite, Teach green), white text on it at 4.5:1;
  `Tone.workflowGround(kind)` its faint ground; `Tone.workflowSurface`
  for cards and fields on it.
- **Parts**: `WorkflowHeader` (‹ Dashboard with Esc, the name and "n of N",
  one pill), `WorkflowProgress` (a segment per item up to 20, else one
  bar), `WorkflowButton` (primary filled, plain, quiet; its `Keycap`),
  `WorkflowRailRow`, `ScoreTile`, `CompletionRing`.
- **Commands**: every action is a `WorkflowCommand` with one key, one
  spoken name per workflow and one implementation
  (`AppModel.performWorkflow`); the decision bar, the keys and
  VoiceOver's actions all go through it. A button shows its key; its
  help says it ("Archive (E)").
- **Focus**: the workflow view holds the keyboard; it takes it back on
  every new item, so a click on the content never strands the keys.
- **Notices**: the undo notice shows over a workflow, clear of its
  decision bar.
- **Writing**: `WorkflowWriter` and `WorkflowWriteView` under the item's
  email: up to three answers (1–3, a one-line label each) with *None of
  these? Tell Kaluta what to say…* (/); *What do you want to say?* (*What
  did you decide?* for a task) with starters from the email's questions,
  which are tinted in the email (`WritingText`); then the email that will
  be sent, editable at content size, with *You said: …* and Change above
  it, Shorter, Warmer and *Tell Kaluta what to change…* below, and Send
  (with a task: Send and finish the task, Send, keep the task open).
  Each step scrolls into view above the decision bar; Kaluta's work shows
  as "Kaluta is writing…". With no agent ready the user's words are the
  email (*Write it yourself*).
- **Motion**: start ↔ workflow is `AppModel.workflowMotion` (about
  350 ms): the card and the window share a frame (`.workflowMorph(kind)`)
  while the content cross-fades. Item → item is `AppModel.itemMotion`
  (about 200 ms): the decided item leaves by `WorkflowExit` (archive
  and done left, reply right, task down, the rest up) and the next rises.
  The end's `CompletionRing(animated:)` closes (0.4 s), then bursts
  (0.6 s spring). Reduce Motion: cross-fades only, the ring drawn closed.
- **Sound**: `WorkflowSound.playChord` as the ring bursts, only when
  something was decided: a G major chord rendered in the app and played
  as a system sound, so macOS's *Play user interface sound effects* and
  Kaluta's *Play sounds* (Settings › General › Workflows) both silence it.

### Data grids

Diagnostics (the Sync Debugger, the Keyboard Shortcuts window) use `Grid`
with `horizontalSpacing: Space.xl, verticalSpacing: Space.xs`: labels
secondary in `TypeRole.meta`, values with monospaced digits; a table's
header row in caption semibold, secondary. Section titles are
`TypeRole.groupLabel`. Timestamps may show seconds here and only here.

### Settings

Settings panes are grouped `Form`s. Section headers in title case; footers
plain (grouped forms already draw them secondary). A button that deletes
something the user cannot get back sits behind a confirmation. Buttons that
add something sit in their own section above what exists (Accounts: *Add
an Account* over the account rows), never under a list, where they read
as acting on the row above them.

## Behaviour

### Act, then offer Undo

Mail actions happen at once and offer Undo in the undo notice (a glass
capsule over the list for 8 s, paused while hovered or focused, one at a
time, announced to VoiceOver, "Archived 3 conversations"). Confirm only
what cannot be undone: removing an account, deleting mail data or a
routine, discarding a draft. The undo notice is for undoable actions; an
error that follows an action is an error line or a banner, not a notice
with an Undo button. Task actions (done, delete) undo the same way.

### Keys

- **Single keys act in the focused list**, with no modifier held, as in
  Gmail: `e` archive, `r` reply, `a` reply all, `f` forward, `s` star,
  `l` label, `u` unread, `#` trash, `!` junk, `j`/`k` next and previous,
  `/` search, `c` new message, `⌫` trash, `↩` open. `t` asks Claude for a
  task and `⇧T` opens bulk task creation. In the task list the same keys
  act on the task: `↩` edit, `r`/`a`/`f` answer its email, `e` done,
  `c` category, `⌫` delete.
- **Tab walks the main window's columns**: sidebar → list → message
  (when one is shown) → search → sidebar; ⌥Tab and ⇧Tab go back. Landing
  on a list selects its first row when nothing is selected, else keeps
  the selection. No column takes the keyboard on appearing, so arrowing
  through the sidebar never loses the arrows to the column beside it.
- **⌘K asks the agent from every window** (the mail window comes
  forward); in the composer, ⇧⌘K makes a link.
- **⌘ keys live in menus**, and act only while the mail window is key.
- Help tags name the key the user presses where the control is: single
  keys in lower case ("Archive (e)"), menu keys with their symbols ("Move
  to Trash (⌘⌫)"), "(Return)" and "(Esc)" in dialogs.
- Every key is in the Keyboard Shortcuts window (⇧⌘/).

### Dates

Every formatter is in `Design/DateStyle.swift` (design lint flags
`DateFormatter()` anywhere else). Rows use `RowDateFormatter` (time today,
weekday this week, else a short date); the reader uses
`DateStyle.readerHeader` (a medium date with a short time); activity lines
use `DateStyle.relative`; tables use month, day, hour and minute; due days
use `DueDay`. Seconds only in diagnostics.

### Accessibility and focus

- A row reads as one label, its parts comma-joined, with VoiceOver custom
  actions for what its swipes and keys do.
- Icon-only controls have a label; decorative images (avatars) are hidden.
- Anything that selects on click is a `Button` or carries `.isButton`.
- Transient UI (the undo notice, suggestions) is announced.
- A dialog or popover focuses its first field when it opens; ⌘F and ⌘K
  move focus to search and the agent prompt.

### Motion

Animations are short (0.15 to 0.25 s, `.snappy` or `.easeOut`) and skipped
when Reduce Motion is on.

## Rules

1. **No full-width rules across a column's edge.** Columns extend
   beneath the floating sidebar, so a rule drawn "across the column" shows
   through the sidebar's glass. Use `.columnHeader` or `InsetRule`.
2. **Nothing drawn under the floating sidebar.** Backgrounds and bands
   stay inside the column's safe area. Do not `ignoresSafeArea` a fill in
   the content column.
3. **No dividers inside glass.** Group inside a capsule with spacing.
4. **Headers are safe-area bars.** Any bar at the top of a scrolling
   column is a `.columnHeader`, so the scroll edge belongs to the system.
5. **Tokens only.** No literal padding, stack or grid spacing, corner
   radius or status colour outside `Design/`; the lint checks it.
6. **Every state in light and dark.** A change to a surface comes with
   snapshots in both appearances (`scripts/snapshot.sh out.png
   -KalutaSnapshotAppearance dark`).

7. **A gap is a token, never a space character.** Between two things on
   a line (a chip and text, an icon and a title), the distance is a
   `Space` value: a frame offset, a stack's spacing, or in attributed
   text `ThreadRowView.gap(_:)`. A space's width is the font's, so it
   drifts from the scale (a chip once sat 3 points from the preview's
   text). The lint flags strings that are only spaces, and thin or
   no-break spaces, in view code.

## Reviewing a picture

A visual change is not done when its picture shows the new thing; it is
done when the picture has been read against this list, at twice its
size, in light and in dark. Each item is answered, not assumed.

1. **Gaps between neighbours.** For each pair of things side by side or
   stacked: is the gap a step of the scale (2, 4, 6, 8, 12, 16, 20), and
   the same as the gap between like pairs on the same row or page? A
   filled shape (a chip, a button, an avatar) needs at least `Space.s`
   from text beside it and `Space.m` from text that is not its own.
2. **Alignment.** Left edges that should line up do, across rows and
   between a heading and what it heads. Text baselines on a line agree;
   a shape in a line of text is centred on the text, not on its baseline.
3. **Truncation.** The longest plausible name, subject and label: what is
   cut, and is it the least important thing on the line?
4. **Contrast and weight.** Text on a fill passes 4.5:1. The eye lands
   first on what matters most on the row; nothing new outshouts the
   sender and subject unless that is the point.
5. **Consistency.** The same kind of thing looks the same everywhere it
   appears in the picture (two kinds of chip, two heading styles).
6. **States.** Selected, unread, hover where it can be pictured, empty,
   and the narrowest window the page allows.
7. **What moved.** Compared with the picture before: anything that
   shifted, grew or was pushed off that the change did not mean to touch.

Findings are fixed or written down with the reason they stay.

### A second reader

Whoever made a change reads its picture knowing what they meant to
build, and sees that. A change to the mail list, the reader, the
composer or Today is also read by someone who has not seen the code: a
fresh agent given only the before and after pictures and
`docs/design-review/reviewer-brief.md`. Its findings are answered like
any review's: fixed, or kept with a reason, in the change's entry in the
plan.

## Snapshots

Self-snapshots cannot capture glass (the sidebar, the toolbar's glass
groups and capsules come out blank or white), so these show layout and
colour, not materials. Refresh them with `scripts/snapshot.sh`.

| Light | Dark |
| --- | --- |
| ![Main window, light](design/main-light.png) | ![Main window, dark](design/main-dark.png) |
| ![Agent column, light](design/agent-light.png) | ![Agent column, dark](design/agent-dark.png) |
| ![Undo notice, light](design/undo-light.png) | |
| ![Composer replying, light](design/compose-light.png) | ![Composer replying, dark](design/compose-dark.png) |
| ![Task dialog, light](design/task-light.png) | ![Task dialog, dark](design/task-dark.png) |
| ![Writing Guide, light](design/guide-light.png) | ![Writing Guide, dark](design/guide-dark.png) |
| ![Reply with the conversation above, light](design/composer-reply-light.png) | ![Reply with the conversation above, dark](design/composer-reply-dark.png) |
| ![New message with the formatting bar, light](design/composer-new-light.png) | ![New message with the formatting bar, dark](design/composer-new-dark.png) |
| ![Invitation to learn, light](design/guide-invite-light.png) | ![Invitation to learn, dark](design/guide-invite-dark.png) |
| ![Invitation banner, light](design/guide-banner-light.png) | ![Invitation banner, dark](design/guide-banner-dark.png) |
| ![Reader with quoted history folded, light](design/reader-quote-light.png) | ![Reader with quoted history folded, dark](design/reader-quote-dark.png) |
| ![Reviewing proposed rules in the Writing Guide, light](design/guide-proposed-light.png) | ![Reviewing proposed rules in the Writing Guide, dark](design/guide-proposed-dark.png) |
| ![Facts, light](design/facts-light.png) | ![Facts, dark](design/facts-dark.png) |
| ![Reviewing proposed facts, light](design/facts-proposed-light.png) | ![Reviewing proposed facts, dark](design/facts-proposed-dark.png) |
| ![Task list, light](design/tasks-light.png) | ![Task list, dark](design/tasks-dark.png) |
| ![Create an Agent Mailbox: the service first, light](design/agent-create-light.png) | ![Create an Agent Mailbox: the service first, dark](design/agent-create-dark.png) |
| ![A new AgentMail service account asks for your email, light](design/agent-agentmail-light.png) | ![A new AgentMail service account asks for your email, dark](design/agent-agentmail-dark.png) |
| ![Add to the Primitive service account or make another, light](design/agent-path-light.png) | ![Add to the Primitive service account or make another, dark](design/agent-path-dark.png) |
| ![Adding an agent: the name only, light](design/agent-add-light.png) | ![Adding an agent: the name only, dark](design/agent-add-dark.png) |
| ![Settings › Accounts: service accounts and their agents, light](design/agent-service-account-light.png) | ![Settings › Accounts: service accounts and their agents, dark](design/agent-service-account-dark.png) |
| ![An unverified AgentMail mailbox's banner, light](design/agent-agentmail-banner-light.png) | ![An unverified AgentMail mailbox's banner, dark](design/agent-agentmail-banner-dark.png) |
| ![Verifying an agent mailbox, light](design/agent-verify-light.png) | ![Verifying an agent mailbox, dark](design/agent-verify-dark.png) |
| ![An unverified agent mailbox's banner, light](design/agent-banner-light.png) | ![An unverified agent mailbox's banner, dark](design/agent-banner-dark.png) |
| ![An agent mailbox's own domain: the records to add, light](design/agent-domain-light.png) | ![An agent mailbox's own domain: the records to add, dark](design/agent-domain-dark.png) |
| ![Publish to a Rules Server: what goes, light](design/rules-sheet-light.png) | ![Publish to a Rules Server: what goes, dark](design/rules-sheet-dark.png) |
| ![An agent's row publishing to a rules server, light](design/rules-status-light.png) | ![An agent's row publishing to a rules server, dark](design/rules-status-dark.png) |
| ![A push the rules server refused, light](design/rules-error-light.png) | ![A push the rules server refused, dark](design/rules-error-dark.png) |
| ![A fact's Share with cloud agents switch, light](design/rules-fact-share-light.png) | ![A fact's Share with cloud agents switch, dark](design/rules-fact-share-dark.png) |
| ![Connect a Cloud Agent: a claude.ai connector's code, light](design/rules-connect-connector-light.png) | ![Connect a Cloud Agent: a claude.ai connector's code, dark](design/rules-connect-connector-dark.png) |
| ![Connect a Cloud Agent: a token shown once, light](design/rules-connect-token-light.png) | ![Connect a Cloud Agent: a token shown once, dark](design/rules-connect-token-dark.png) |
| ![Connect a Cloud Agent on a server without a public URL, light](design/rules-connect-nourl-light.png) | ![Connect a Cloud Agent on a server without a public URL, dark](design/rules-connect-nourl-dark.png) |
| ![An agent mailbox's cloud agents, light](design/rules-agents-light.png) | ![An agent mailbox's cloud agents, dark](design/rules-agents-dark.png) |
| ![Cloud agents' reports, light](design/rules-reports-light.png) | ![Cloud agents' reports, dark](design/rules-reports-dark.png) |
| ![Clean Up with a sender ticked, light](design/cleanup-light.png) | ![Clean Up with a sender ticked, dark](design/cleanup-dark.png) |
| ![Clean Up's Size view on All Mail, light](design/cleanup-size-light.png) | ![Clean Up's Size view on All Mail, dark](design/cleanup-size-dark.png) |
| ![Clean Up's undo notice after archiving a sender, light](design/cleanup-undo-light.png) | |
| ![Clean Up loading every header, light](design/cleanup-load-light.png) | ![Clean Up loading every header, dark](design/cleanup-load-dark.png) |
| ![Clean Up asking before loading all mail without IMAP, light](design/cleanup-ask-light.png) | ![Clean Up asking before loading all mail without IMAP, dark](design/cleanup-ask-dark.png) |
| ![Clean Up's Inbox Zero card, light](design/cleanup-progress-light.png) | ![Clean Up's Inbox Zero card, dark](design/cleanup-progress-dark.png) |
| ![Clean Up's Social view on All Mail, light](design/cleanup-social-light.png) | ![Clean Up's Social view on All Mail, dark](design/cleanup-social-dark.png) |
| ![Clean Up's Mailing Lists, light](design/cleanup-lists-light.png) | ![Clean Up's Mailing Lists, dark](design/cleanup-lists-dark.png) |
| ![Unsubscribing from three lists, light](design/cleanup-unsubscribe-light.png) | ![Unsubscribing from three lists, dark](design/cleanup-unsubscribe-dark.png) |
