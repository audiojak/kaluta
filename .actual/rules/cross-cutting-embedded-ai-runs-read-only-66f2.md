---
version: 2
name: cross-cutting-embedded-ai-runs-read-only-66f2
description: Embedded AI runs in read-only agent sessions
metadata:
  actual:
    adr_id: 66f2084c-4b76-46ba-be07-24a8f50e11b5
    status: accepted
    source:
      origin: local
      path: docs/adr/0007-read-only-embedded-agent-sessions.md
      digest: sha256:691d0a1abcca091235b33da02f994e69e670c89cd94a3613f0aaa88fa19118c9
  scope:
    root: .
---

# Embedded AI runs in read-only agent sessions

Scope: applies to the whole repository.

### Rules

- **R-66F2084C-001** MUST: Start a read-only session (`start_read_only_agent_session`) for features that only need the agent's words.
- **R-66F2084C-002** MUST: Refuse every tool that is not read-only in a read-only session, in the core, in the same place every other permission is enforced.
- **R-66F2084C-003** MUST: Limit a read-only session to the threads it was started with.
- **R-66F2084C-004** MUST: Fence mail placed in a prompt (every `<` becomes `‹` inside the email blocks).
- **R-66F2084C-005** MUST NOT: Rely on prompt wording or fencing for safety.
- **R-66F2084C-006** MUST: Make any new embedded use of the agent either read-only or go through the normal approval path; there is no third way.
