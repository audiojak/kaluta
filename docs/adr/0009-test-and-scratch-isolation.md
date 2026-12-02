---
version: 2
name: 0009-test-and-scratch-isolation
description: Tests and scratch runs are isolated inside the app's bundle id
metadata:
  actual:
    adr_id: caa7f05d-7c1b-4103-a80a-7daa058abad7
    status: accepted
  scope:
    root: .
    paths:
      - macos/Kaluta/**
      - macos/KalutaTests/**
      - scripts/test-macos.sh
      - scripts/snapshot.sh
---

# Tests and scratch runs are isolated inside the app's bundle id

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- Amends: none (engineering practice); relates to the guardrail "never touch the maintainer's real account"
- The Swift tests run inside the app as their test host, and snapshots and live checks run the same app binary: both share the bundle id `ai.actual.openagc` with the maintainer's own OpenAGC. So by default they share its preferences, Keychain service, data directory and macOS's saved window state. Leaks happened: a snapshot resized the user's saved window; a test host's window frame was written into the real preferences on CI's fresh machines; a scratch run that closed its window made the user's app open with none.

## Decision

1. MUST: Run a test host or scratch run on a scratch data directory that is removed afterwards, with the demo mailbox and never a real account.
2. MUST: Give a test host or scratch run its own Keychain service, emptied at launch and quit.
3. MUST: Take defaults for every store from `CoreClient.appDefaults()`; `UserDefaults.standard` is only read, for launch arguments.
4. MUST: Disable window-state saving and restoring in isolated runs, from the App's `init` before any window exists (`restorationBehavior(.disabled)`, autosave names swapped out).
5. MUST: Use fake agents only under tests and scratch runs; no real CLI or cloud routine runs.
6. MUST: Keep `scripts/test-macos.sh` and `scripts/snapshot.sh` failing when a run changes the real preferences file, and lint the source for stray `UserDefaults.standard` writes.

## Original Decision

A test host or scratch run (`-OpenAGCDataDirectory …`) is isolated at every
place state can go:

- **Data**: a scratch directory (`openagc-apptests-<pid>`, or the one
  given), removed afterwards; the demo mailbox, never a real account.
- **Keychain**: its own service (`ai.actual.openagc.tests` / `.scratch`),
  emptied at launch and quit.
- **Preferences**: every store takes defaults from
  `CoreClient.appDefaults()`, one throwaway suite per process;
  `UserDefaults.standard` is only read, for launch arguments.
- **Window state**: from the App's `init`, before any window exists,
  `setFrameAutosaveName`, `saveFrame(usingName:)` and `NSSplitView`'s
  `autosaveName` are swapped out so nothing is named or saved, and scenes
  neither save nor restore state (`restorationBehavior(.disabled)`).
- **Agents**: fake agents only (`-OpenAGCFakeAgents YES`, automatic under
  tests); no real CLI or cloud routine runs.
- **Checks**: `scripts/test-macos.sh` and `scripts/snapshot.sh` fail when a
  run changes the real preferences file (with a diff of what changed), and
  the source is linted for stray `UserDefaults.standard` writes.

## Original Consequences

- The maintainer's app can run while tests and snapshots run.
- Method swizzling of AppKit is confined to isolated runs; the shipping app
  is unaffected. It depends on AppKit's selectors staying the same, which
  the tests check.
- New persistent state must be routed through `appDefaults()` or the
  scratch directory; the checks catch misses.

## Alternatives considered

- **A separate bundle id for tests and scratch builds**: a second app
  identity, with its own Keychain access and signing to keep in step, and
  it would not catch leaks from the real build.
- **Clearing autosave names after windows appear**: too late; SwiftUI
  names and saves the main window's frame in `windowDidLoad`.

## Original Date

2026-09-28 (extended 2026-09-29)
