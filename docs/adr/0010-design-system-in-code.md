---
version: 2
name: 0010-design-system-in-code
description: A design system in code, enforced by lint
metadata:
  actual:
    adr_id: da359918-1bf7-40d7-9add-f41823836bb3
    status: accepted
  scope:
    root: .
    paths:
      - macos/Kaluta/**
      - scripts/design-lint.sh
      - scripts/help-lint.py
      - scripts/test-macos.sh
---

# A design system in code, enforced by lint

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- Amends: ADR 0001 register, **UI** (how views are styled)
- Docs: `docs/design-system.md`, `docs/design-inventory.md`
- Views had accumulated their own spacings, fonts, colours and rules. On macOS 26 that showed as real defects: a full-width rule under the list header ran into the floating glass sidebar (oagc-0cw), SwiftUI's `.help` tool tips did not appear in column headers or Settings, and sheets differed in padding, title type and keyboard handling.

## Decision

1. MUST: Keep design tokens and components (`Space`, `Radius`, `TypeRole`, `Tone`, surfaces, shared components) in the app's `Design/` directory.
2. MUST_NOT: Use literal padding, spacing or radii, raw `Divider()`, status colour literals or stray Cancel buttons in views outside `Design/`; use the tokens and components.
3. MUST: Run `scripts/design-lint.sh --strict` and `scripts/help-lint.py --strict` in `scripts/test-macos.sh`.
4. MUST: Give every control a `.hoverHelp` description that does not end with a full stop.
5. MUST: Use `.hoverHelp` instead of `.help` for hover descriptions; toolbar items keep `.help` via `ToolbarToolTips`.
6. MUST: Mark lint exceptions in the line (`// menu`, `// inline`, `// no-help: …`).

## Original Decision

- Tokens and components live in `macos/OpenAGC/Design/`: `Space`,
  `Radius`, `TypeRole`, `Tone` (status colours and task categories
  included), surfaces (`glassCapsule`, `card`, `columnHeader`) and
  components (`Dialog`, `CancelButton`, `CategoryChip`, `TipCard`,
  `CapsuleTabs`, …). Views outside `Design/` use them, not literals.
- `docs/design-system.md` is the reference for every pattern: surfaces,
  components, dialogs, rows with a due day, status text, the reader,
  composer and agent, and behaviour (act then undo, keys, dates,
  accessibility, focus, motion). `docs/design-inventory.md` records the
  audit of every view against it.
- **Enforced**: `scripts/design-lint.sh --strict` (literal padding, spacing
  and radii, raw `Divider()`, status colour literals, stray Cancel buttons)
  and `scripts/help-lint.py --strict` (every control has a `.hoverHelp`,
  none ends with a full stop) run in `scripts/test-macos.sh`.
- Hover descriptions use `.hoverHelp` (an AppKit tool tip over the
  control) instead of `.help`, which macOS 26 does not show in column
  headers or Settings; toolbar items keep `.help` via `ToolbarToolTips`.

## Original Consequences

- A new view that uses a literal fails the app's checks; exceptions are
  marked in the line (`// menu`, `// inline`, `// no-help: …`).
- The reader's HTML cannot use the Swift tokens; its CSS is documented to
  follow the same scale (tracked as oagc-068.5).
- Self-snapshots cannot capture glass or some SwiftUI content, so the
  design doc's snapshots show layout and colour, not materials.

## Alternatives considered

- **A written guide without lint**: drifted within days before.
- **SwiftUI only, no AppKit tool tips**: tips would be missing where the
  system does not show them.

## Original Date

2026-09-28 (completed 2026-09-29)
