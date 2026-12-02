---
version: 2
name: cross-cutting-tests-scratch-runs-are-isolated-caa7
description: Tests and scratch runs are isolated inside the app's bundle id
metadata:
  actual:
    adr_id: caa7f05d-7c1b-4103-a80a-7daa058abad7
    status: accepted
    source:
      origin: local
      path: docs/adr/0009-test-and-scratch-isolation.md
      digest: sha256:522b76febcb183cb391a58269e3ff45dad6f7d80a1df08489796f80a7397396c
  scope:
    root: .
    paths:
      - macos/Kaluta/**
      - macos/KalutaTests/**
      - scripts/test-macos.sh
      - scripts/snapshot.sh
---

# Tests and scratch runs are isolated inside the app's bundle id

Scope: applies to `macos/Kaluta/**`, `macos/KalutaTests/**`, `scripts/test-macos.sh`, `scripts/snapshot.sh`.

### Rules

- **R-CAA7F05D-001** MUST: Run a test host or scratch run on a scratch data directory that is removed afterwards, with the demo mailbox and never a real account.
- **R-CAA7F05D-002** MUST: Give a test host or scratch run its own Keychain service, emptied at launch and quit.
- **R-CAA7F05D-003** MUST: Take defaults for every store from `CoreClient.appDefaults()`; `UserDefaults.standard` is only read, for launch arguments.
- **R-CAA7F05D-004** MUST: Disable window-state saving and restoring in isolated runs, from the App's `init` before any window exists (`restorationBehavior(.disabled)`, autosave names swapped out).
- **R-CAA7F05D-005** MUST: Use fake agents only under tests and scratch runs; no real CLI or cloud routine runs.
- **R-CAA7F05D-006** MUST: Keep `scripts/test-macos.sh` and `scripts/snapshot.sh` failing when a run changes the real preferences file, and lint the source for stray `UserDefaults.standard` writes.
