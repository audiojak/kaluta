---
version: 2
name: cross-cutting-design-system-code-enforced-lint-da35
description: A design system in code, enforced by lint
metadata:
  actual:
    adr_id: da359918-1bf7-40d7-9add-f41823836bb3
    status: accepted
    source:
      origin: local
      path: docs/adr/0010-design-system-in-code.md
      digest: sha256:f8e083ab54384dafaaa8245cb4f933ea41ced611f38e53a2844e5b2955ce1159
  scope:
    root: .
    paths:
      - macos/Kaluta/**
      - scripts/design-lint.sh
      - scripts/help-lint.py
      - scripts/test-macos.sh
---

# A design system in code, enforced by lint

Scope: applies to `macos/Kaluta/**`, `scripts/design-lint.sh`, `scripts/help-lint.py`, `scripts/test-macos.sh`.

### Rules

- **R-DA359918-001** MUST: Keep design tokens and components (`Space`, `Radius`, `TypeRole`, `Tone`, surfaces, shared components) in the app's `Design/` directory.
- **R-DA359918-002** MUST NOT: Use literal padding, spacing or radii, raw `Divider()`, status colour literals or stray Cancel buttons in views outside `Design/`; use the tokens and components.
- **R-DA359918-003** MUST: Run `scripts/design-lint.sh --strict` and `scripts/help-lint.py --strict` in `scripts/test-macos.sh`.
- **R-DA359918-004** MUST: Give every control a `.hoverHelp` description that does not end with a full stop.
- **R-DA359918-005** MUST: Use `.hoverHelp` instead of `.help` for hover descriptions; toolbar items keep `.help` via `ToolbarToolTips`.
- **R-DA359918-006** MUST: Mark lint exceptions in the line (`// menu`, `// inline`, `// no-help: …`).
