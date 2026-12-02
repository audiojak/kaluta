---
version: 2
name: cross-cutting-start-screen-is-home-each-0061
description: "Workflows: the start screen is home, and each daily job is a focused place"
metadata:
  actual:
    adr_id: 006139d2-7401-4bda-a3f8-3d9127289f24
    status: accepted
    source:
      origin: local
      path: docs/adr/0018-workflows.md
      digest: sha256:2b28889b43ad67fccf3e3886f644a001bdd01504bf022d4c3b0da1a81ae75822
  scope:
    root: .
---

# Workflows: the start screen is home, and each daily job is a focused place

Scope: applies to the whole repository.

### Rules

- **R-006139D2-001** MUST: Open the main window on the start screen, with the mail app one key (M) away.
- **R-006139D2-002** MUST: Present each workflow as a full-window place in the main window, one item at a time from a set fixed on entry, with a known count and an end.
- **R-006139D2-003** MUST: Define every workflow action as a named command with one implementation that keys, buttons and VoiceOver call; the same verb has the same key in every workflow.
- **R-006139D2-004** MUST: End every AI-written email from the user's own accounts on an editable screen before Send.
- **R-006139D2-005** MUST: Record what a workflow knows about a conversation as a label where it can be (`Task`, `Waiting`); local state is limited to suggestions, the waiting log, summaries and workflow progress.
- **R-006139D2-006** MUST: Make triage suggestions and reading summaries ahead in hidden read-only sessions, capped per day.
- **R-006139D2-007** SHOULD: Say Kaluta in the interface where it means the AI, naming the inference backend only where it is chosen or audited, or where mail goes to it.
- **R-006139D2-008** MUST: Keep workflows working without an agent (no suggestions or ready answers).
