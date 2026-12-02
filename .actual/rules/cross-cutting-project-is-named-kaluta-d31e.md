---
version: 2
name: cross-cutting-project-is-named-kaluta-d31e
description: The project is named Kaluta
metadata:
  actual:
    adr_id: d31ed49b-46c0-45f7-82b8-3266390ad4a1
    status: accepted
    source:
      origin: local
      path: docs/adr/0017-named-kaluta.md
      digest: sha256:73048d92e1bf3f7135bac91baf046da37837d6bc033acbbc83674ae04392044d
  scope:
    root: .
---

# The project is named Kaluta

Scope: applies to the whole repository.

### Rules

- **R-D31ED49B-001** MUST: Use the Kaluta name for everything, not only what the user sees: bundle ID `org.kaluta.Kaluta`, crates and binaries (`kaluta-core`, `kaluta-mcp`, `kaluta-rules`), environment variables (`KALUTA_…`) and launch flags (`-Kaluta…`).
- **R-D31ED49B-002** MUST NOT: Use the old name anywhere outside the kept list; `cargo xtask check-brand` fails on it.
- **R-D31ED49B-003** MUST NOT: Change anything the old app left when the first-launch migration takes it over; it writes `migrated-from-openagc.json` so it never runs again.
- **R-D31ED49B-004** MUST NOT: Run the first-launch migration under tests or on a scratch data directory.
- **R-D31ED49B-005** MUST: Keep reading what was written under the old name (`openagc-cid:`, `openagc-remote:`, `openagc-quote`, `X-OpenAGC-Outbox-Id`, `OPENAGC_RULES_*`), each with a test.
- **R-D31ED49B-006** MUST NOT: Change the rules server's encryption labels (`openagc-rules/v1/…`) or its token prefixes (`oagc_pub_`, `oagc_agt_`, …); a known-answer test pins the labels.
