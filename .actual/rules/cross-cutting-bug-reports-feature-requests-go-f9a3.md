---
version: 2
name: cross-cutting-bug-reports-feature-requests-go-f9a3
description: Bug reports and feature requests go by email, and are reviewed before they are public
metadata:
  actual:
    adr_id: f9a3c095-7463-4507-bed4-1931ca1edb66
    status: accepted
    source:
      origin: local
      path: docs/adr/0020-feedback-by-email.md
      digest: sha256:95c90f744ea42a955929946cd166d2bd9301ed4368cf08679b286cce0939f0de
  scope:
    root: .
    paths:
      - macos/Kaluta/Features/Feedback/**
      - crates/kaluta-core/src/feedback.rs
---

# Bug reports and feature requests go by email, and are reviewed before they are public

Scope: applies to `macos/Kaluta/Features/Feedback/**`, `crates/kaluta-core/src/feedback.rs`.

### Rules

- **R-F9A3C095-001** MUST: Send a bug report or feature request as an ordinary email from the open account to `bug@support.kaluta.org` or `idea@support.kaluta.org`, through the same outbox as any other mail.
- **R-F9A3C095-002** MUST NOT: Contact any Kaluta server from the app to file feedback.
- **R-F9A3C095-003** MUST: Show the title, description, details block, log lines and picture in the sheet exactly as they will be sent.
- **R-F9A3C095-004** MUST: Keep the picture and the log optional, with the log (warnings and errors only, scrubbed) off until asked for.
- **R-F9A3C095-005** MUST: Draw the picture from Kaluta's own window, without the Screen Recording permission.
- **R-F9A3C095-006** MUST: Replace covered pixels in the file that is sent, not hide them with a layer.
