---
version: 2
name: 0025-command-palette
description: ⌘K is the command palette; commands have one definition
metadata:
  actual:
    adr_id: 9dfc07a3-55c6-4d4e-8616-f4f5f0fee693
    status: accepted
  scope:
    root: .
    paths:
      - macos/Kaluta/Features/Palette/**
      - macos/Kaluta/Features/ThreadList/**
      - macos/Kaluta/App/**
---

# ⌘K is the command palette; commands have one definition

Status: accepted
Date: 2026-11-18
Deciders: John Kennedy

## Context

- Amends: spec §14.3 (thread list keys), §14.7 (asking the agent)
- Amended by: ADR 0028 (line 5: the keys that stay with the list when a conversation opens in place)
- Every action in the mail window has a menu item, and many a single key in the thread list, but nothing lists them by name. The keys were a `switch` in the list's `keyDown`, separate from the menus, so a command could be named or guarded differently in each place. ⌘K put the cursor in the agent's prompt.

## Decision

1. MUST: Define each mail-window command once as a `MailCommand` (id, title, keys, the list key, why it cannot run now, what it does), listed in `AppModel.mailCommands`.
2. MUST: Open the command palette with ⌘K; ⌥⌘K puts the cursor in the agent's prompt.
3. MUST: List a command that cannot run now greyed out with the reason, and have Return skip it.
4. MUST: Keep "Ask Kaluta: <text>" as the palette's last row.
5. MUST: Run the same `MailCommand`s from the thread list's single keys; only the row-anchored pickers (`l`, `b`), `j`/`k`, Return and Esc (open in place and return) and `g` (group) stay with the list, and `j`/`k` also move between conversations when one is open in place (ADR 0028).
6. MUST: Add a new command in both the `MailCommand` list and the menu bar, since menu items are not built from the list.

## Original Decision

1. `MailCommand` (id, title, keys, the list key, why it cannot run now,
   what it does) is the definition of a mail-window command.
   `AppModel.mailCommands` lists them: actions on the selected mail,
   starting a workflow, and going to each mailbox and label.
2. ⌘K opens the command palette: a field over that list. Names that
   start with what is typed come first, then names with a word that
   does, then names that contain it. A command that cannot run now is
   listed greyed out with the reason and Return skips it.
3. The last row is always "Ask Kaluta: <text>", so ⌘K, a question and
   Return still asks the agent. ⌥⌘K puts the cursor in the agent's
   prompt, as ⌘K did (⇧⌘K is the composer's link).
4. The thread list's single keys run the same `MailCommand`s. The
   pickers anchored at a row (`l` Label, `b` Remind) and `j`/`k` stay
   with the list, which owns their place on screen.

## Not done here

The menu bar's items still call the model directly; they are not built
from the list. They call the same functions the commands do, so
behaviour cannot differ, but a new command must be added in both places.
The shortcut guide is likewise still written by hand.
