# Architecture decision records

Decisions that change Kaluta's architecture, one per file, numbered in
order (`NNNN-short-title.md`). Each says which entry of the register in
[ADR 0001](0001-architecture-decision-register.md) it amends, and the spec
is updated in the same change so the two agree. Smaller product decisions
stay in the spec's dated amendments and the nightly plans in `docs/plans/`.

| ADR | Decision | Date |
| --- | --- | --- |
| [0001](0001-architecture-decision-register.md) | Architecture decision register (baseline) | 2026-09-23 |
| [0002](0002-imap-first-sync.md) | IMAP-first sync for Gmail accounts | 2026-09-28 |
| [0003](0003-tiered-download.md) | Tiered download: headers for the window, bodies where they matter | 2026-09-27 |
| [0004](0004-one-store-per-account.md) | Multiple accounts: one store per account, one visible at a time | 2026-09-26 |
| [0005](0005-archive-accounts.md) | Imported mailboxes are accounts without a provider | 2026-09-26 |
| [0006](0006-exact-undo.md) | Act, then offer an exact undo | 2026-09-27 |
| [0007](0007-read-only-embedded-agent-sessions.md) | Embedded AI runs in read-only agent sessions | 2026-09-29 |
| [0008](0008-tasks-local-with-gmail-label.md) | Tasks live on the Mac; Gmail sees them as a `Task` label | 2026-09-29 |
| [0009](0009-test-and-scratch-isolation.md) | Tests and scratch runs are isolated inside the app's bundle id | 2026-09-28 |
| [0010](0010-design-system-in-code.md) | A design system in code, enforced by lint | 2026-09-28 |
| [0011](0011-writing-guide.md) | A per-account writing guide, learned from sent mail through the user's own agent | 2026-09-29 |
| [0012](0012-global-facts-store.md) | One global store for facts the user makes global | 2026-10-05 |
| [0013](0013-recording-ai-compositions.md) | Every AI composition is recorded, then compared with what was sent | 2026-10-05 |
| [0014](0014-agent-mailboxes.md) | Agent mailboxes are accounts on an agent-mail service, created in the app | 2026-10-06 |
| [0015](0015-service-accounts.md) | Agent mailboxes belong to service accounts | 2026-10-08 |
| [0016](0016-rules-server.md) | A rules server serves agent mailboxes' guides and facts to cloud agents | 2026-10-08 |
| [0017](0017-named-kaluta.md) | The project is named Kaluta | 2026-10-09 |
| [0018](0018-workflows.md) | The start screen is home, and each daily job is a focused workflow | 2026-10-11 |
| [0019](0019-calendar-access.md) | Calendar access is its own consent, after sign-in | 2026-10-29 |
| [0020](0020-feedback-by-email.md) | Bug reports and feature requests go by email, and are reviewed before they are public | 2026-11-12 |
| [0026](0026-contact-facts.md) | Facts about contacts are learned from received mail, behind a review gate | 2026-11-25 |
| [0027](0027-campaigns.md) | A campaign is one ask to many, sent as the user and followed to an aim | 2026-12-14 |
| [0028](0028-one-window.md) | One window: a sidebar and one column | 2026-12-14 |
| [0029](0029-figures-over-time.md) | Figures over time are one row a day, and never a score | 2026-12-14 |
