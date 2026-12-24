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
      digest: sha256:cddaefd40ac3ad74fb22952d5778bc8bac110406c2e1d59131f973d8b54222bf
  scope:
    root: .
---

# Workflows: the start screen is home, and each daily job is a focused place

Scope: applies to the whole repository.

### Rules

- **R-006139D2-001** MUST: Open the main window on Today, the first page in the one window's sidebar (ADR 0028), with the Inbox one key (M) away.
- **R-006139D2-002** MUST: Present each workflow as a full-window place in the main window, one item at a time from a set fixed on entry, with a known count and an end.
- **R-006139D2-003** MUST: Define every workflow action as a named command with one implementation that keys, buttons and VoiceOver call; the same verb has the same key in every workflow.
- **R-006139D2-004** MUST: End every AI-written email from the user's own accounts on an editable screen before Send, except a campaign's first message and follow-ups, which are reviewed as ADR 0027 line 4 says.
- **R-006139D2-005** MUST: Record what a workflow knows about a conversation as a label where it can be (`Task`, `Waiting`); local state is limited to suggestions, the waiting log, summaries, workflow progress, a campaign's people and their states (ADR 0027) and the daily figures row (ADR 0029).
- **R-006139D2-006** MUST: Make triage suggestions and reading summaries ahead in hidden read-only sessions, capped per day.
- **R-006139D2-007** SHOULD: Say Kaluta in the interface where it means the AI, naming the inference backend only where it is chosen or audited, or where mail goes to it.
- **R-006139D2-008** MUST: Keep workflows working without an agent (no suggestions or ready answers).
