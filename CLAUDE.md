# Project Instructions for AI Agents

This file provides instructions and context for AI coding agents working on this project.

## Kaluta project notes

- Spec: `docs/SPECIFICATION.md` is the source of truth; beads issue descriptions cite its sections (§N).
- Toolchain PATH (not in the default shell snapshot): `export PATH="/opt/homebrew/opt/rustup/bin:$HOME/.cargo/bin:$PATH"`.
- The app's self-snapshot (`-KalutaSnapshot`) cannot capture some pure-SwiftUI surfaces on macOS 26 (Form/List content, the onboarding scroll view): they come out blank although the view tree (`-KalutaSnapshotDumpViews YES`) shows them. AppKit views and the agent column capture fine. Real window capture needs Screen Recording permission.
- Checks before closing any issue: `scripts/gate.sh` (wraps `scripts/check.sh` without hiding its exit status) (fmt, clippy -D warnings, tests, check-deps, deny; exits non-zero) and `scripts/test-macos.sh` for the app. Never pipe the gate into `grep`/`tail` before `&& git commit`: the pipe's status wins and a failed gate commits anyway. Use `if scripts/gate.sh >log 2>&1; then …; fi`.
- `scripts/remote-gate.sh [gate|macos|all]` runs the same checks on the build Mac (ssh host `kaluta-build`) instead of this one: it copies the working tree there, exits with the checks' status, and copies the logs to `build/remote/` on failure. Prefer it while the maintainer is working on this machine; if it exits 3 the build Mac was unreachable, so run the local scripts. Its app builds are ad-hoc signed.
- Only `kaluta-core` may depend on UniFFI; dependency direction is enforced by `cargo xtask check-deps`.
- Never touch real Gmail, Google/Apple accounts, or create Claude cloud routines from automation; test against fakes.
- Never launch the app against the real account or start sync outside the fakes. Since 2026-10-14 the Debug build is a separate app (`org.kaluta.Kaluta.dev`, "Kaluta Dev"): its own data folder (`~/Library/Application Support/Kaluta Dev`), logs, Keychain service (`org.kaluta.Kaluta.dev`) and preferences, no OpenAGC migration, and its bundled `kaluta-mcp` defaults to the dev folder; it cannot read the real account or its Gmail token. A Release build (even dev-signed, as installed to /Applications) is the real app. Snapshots use the demo account and `-KalutaFakeAgents YES`. Never delete anything under `~/Library/Application Support/Kaluta` or `~/Library/Application Support/OpenAGC`.
- The project was named OpenAGC until 2026-10-09 (ADR 0017). Old names survive only where they read what the old name wrote; `cargo xtask check-brand` lists those places and fails on any other. The first real launch migrates the OpenAGC folder, Keychain items and settings (`macos/Kaluta/App/Migration.swift`); never run it outside its tests.
- Demo data follows the data model: a change that adds or changes stored data a page shows also adds synthetic rows for it to the demo account in the same change (`crates/mail-store/src/demo*.rs`; contacts are in `demo_contacts.rs`), with a test that the page is not empty. Invented people and `example.com`/`.org` addresses only. An empty page in the demo cannot be walked or reviewed.
- A visual change is read before it is called done: its picture, at twice its size, against the list in `docs/design-system.md` ("Reviewing a picture"), in light and dark. A change to the mail list, the reader, the composer or Today is also read by a fresh agent given only the before and after pictures and `docs/design-review/reviewer-brief.md`; its findings are fixed or answered in the plan entry. A gap is a `Space` token, never a space character (rule 7; the lint checks).
- Overnight work happens on an `overnight-*` branch (plan in `docs/plans/`); push after each closed issue; never push to `main` overnight.
- Debug builds are signed with the maintainer's Apple Development identity (team Y5W2BTVS33) or the self-signed "Kaluta Dev" one, via `macos/Local.xcconfig` from `scripts/dev-signing.sh` (gitignored); ad-hoc rebuilds lose Keychain access to the dev build's own sign-ins. `scripts/test-macos.sh` and `scripts/demo.sh` unregister the Debug app from Launch Services when they finish. Batch changes: each rebuild of a self-signed build re-prompts for the login keychain.

<!-- BEGIN BEADS INTEGRATION v:1 profile:minimal hash:1105d646 -->
## Beads Issue Tracker

This project uses **bd (beads)** for issue tracking. Run `bd prime` to see full workflow context and commands.

### Quick Reference

```bash
bd ready              # Find available work
bd show <id>          # View issue details
bd update <id> --claim  # Claim work
bd close <id>         # Complete work
```

### Rules

- Use `bd` for ALL task tracking — do NOT use TodoWrite, TaskCreate, or markdown TODO lists
- Run `bd prime` for detailed command reference and session close protocol
- Use `bd remember` for persistent knowledge — do NOT use MEMORY.md files

**Architecture in one line:** issues live in a local Dolt DB; sync uses `refs/dolt/data` on your git remote; `.beads/issues.jsonl` is a passive export. See https://github.com/gastownhall/beads/blob/main/docs/core-concepts/sync-concepts.md for details and anti-patterns.

## Agent Context Profiles

The managed Beads block is task-tracking guidance, not permission to override repository, user, or orchestrator instructions.

- **Conservative (default)**: Use `bd` for task tracking. Do not run git commits, git pushes, or Dolt remote sync unless explicitly asked. At handoff, report changed files, validation, and suggested next commands.
- **Minimal**: Keep tool instruction files as pointers to `bd prime`; use the same conservative git policy unless active instructions say otherwise.
- **Team-maintainer**: Only when the repository explicitly opts in, agents may close beads, run quality gates, commit, and push as part of session close. A current "do not commit" or "do not push" instruction still wins.

## Session Completion

This protocol applies when ending a Beads implementation workflow. It is subordinate to explicit user, repository, and orchestrator instructions.

1. **File issues for remaining work** - Create beads for anything that needs follow-up
2. **Run quality gates** (if code changed) - Tests, linters, builds
3. **Update issue status** - Close finished work, update in-progress items
4. **Handle git/sync by active profile**:
   ```bash
   # Conservative/minimal/default: report status and proposed commands; wait for approval.
   git status

   # Team-maintainer opt-in only, unless current instructions forbid it:
   git pull --rebase
   git push
   git status
   ```
5. **Hand off** - Summarize changes, validation, issue status, and any blocked sync/commit/push step

**Critical rules:**
- Explicit user or orchestrator instructions override this Beads block.
- Do not commit or push without clear authority from the active profile or the current user request.
- If a required sync or push is blocked, stop and report the exact command and error.
<!-- END BEADS INTEGRATION -->


## Build & Test

_Add your build and test commands here_

```bash
# Example:
# npm install
# npm test
```

## Architecture Overview

_Add a brief overview of your project architecture_

## Conventions & Patterns

_Add your project-specific conventions here_
