---
version: 2
name: cross-cutting-k-is-command-palette-commands-9dfc
description: ⌘K is the command palette; commands have one definition
metadata:
  actual:
    adr_id: 9dfc07a3-55c6-4d4e-8616-f4f5f0fee693
    status: accepted
    source:
      origin: local
      path: docs/adr/0025-command-palette.md
      digest: sha256:204c31237d208ccefd73a77eac4a46cb2f9b311ce4457d42eac71542e24c68d9
  scope:
    root: .
    paths:
      - macos/Kaluta/Features/Palette/**
      - macos/Kaluta/Features/ThreadList/**
      - macos/Kaluta/App/**
---

# ⌘K is the command palette; commands have one definition

Scope: applies to `macos/Kaluta/Features/Palette/**`, `macos/Kaluta/Features/ThreadList/**`, `macos/Kaluta/App/**`.

### Rules

- **R-9DFC07A3-001** MUST: Define each mail-window command once as a `MailCommand` (id, title, keys, the list key, why it cannot run now, what it does), listed in `AppModel.mailCommands`.
- **R-9DFC07A3-002** MUST: Open the command palette with ⌘K; ⌥⌘K puts the cursor in the agent's prompt.
- **R-9DFC07A3-003** MUST: List a command that cannot run now greyed out with the reason, and have Return skip it.
- **R-9DFC07A3-004** MUST: Keep "Ask Kaluta: <text>" as the palette's last row.
- **R-9DFC07A3-005** MUST: Run the same `MailCommand`s from the thread list's single keys; only the row-anchored pickers (`l`, `b`) and `j`/`k` stay with the list.
- **R-9DFC07A3-006** MUST: Add a new command in both the `MailCommand` list and the menu bar, since menu items are not built from the list.
