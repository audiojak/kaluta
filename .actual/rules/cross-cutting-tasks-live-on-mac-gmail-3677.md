---
version: 2
name: cross-cutting-tasks-live-on-mac-gmail-3677
description: Tasks live on the Mac; Gmail sees them as a `Task` label
metadata:
  actual:
    adr_id: 367750ea-cd75-47c4-b1b9-da8bae34cd07
    status: accepted
    source:
      origin: local
      path: docs/adr/0008-tasks-local-with-gmail-label.md
      digest: sha256:8fb1e71b50201e6916c5076f2a7afcd7165a7a50040354b36b9d9ae5f4b74945
  scope:
    root: .
    paths:
      - crates/mail-store/src/tasks.rs
      - crates/kaluta-core/src/tasks.rs
      - macos/Kaluta/Features/Tasks/**
---

# Tasks live on the Mac; Gmail sees them as a `Task` label

Scope: applies to `crates/mail-store/src/tasks.rs`, `crates/kaluta-core/src/tasks.rs`, `macos/Kaluta/Features/Tasks/**`.

### Rules

- **R-367750EA-001** MUST: Store tasks per account in the account's store (`tasks`, `task_categories`, `task_meta`), on this Mac only.
- **R-367750EA-002** MUST: Reference threads and messages from tasks by Gmail id, not by foreign key.
- **R-367750EA-003** MUST: Expose tasks to Gmail only as the account's `Task` label, applied and removed as ordinary label changes through the outbox while a thread has an open task.
- **R-367750EA-004** MUST NOT: Touch a `Task` label the user put on by hand when there is no task for it.
- **R-367750EA-005** MUST: Support exclusion narrowings (`INBOX+!Label_7`) in the store next to inclusion ones.
- **R-367750EA-006** MUST NOT: Change a task's email when the task is deleted.
