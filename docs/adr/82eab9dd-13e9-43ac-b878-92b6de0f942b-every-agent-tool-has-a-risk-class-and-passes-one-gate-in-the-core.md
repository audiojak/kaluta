---
version: 2
name: 82eab9dd-13e9-43ac-b878-92b6de0f942b-every-agent-tool-has-a-risk-class-and-passes-one-gate-in-the-core
description: Every agent tool has a risk class and passes one gate in the core
metadata:
  actual:
    adr_id: 82eab9dd-13e9-43ac-b878-92b6de0f942b
    status: accepted
  scope:
    root: .
    paths:
      - crates/permissions/**
      - crates/kaluta-core/src/agents/**
      - crates/kaluta-core/src/outside.rs
      - crates/agent-mcp/**
      - crates/kaluta-mcp/**
---

# Every agent tool has a risk class and passes one gate in the core

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- `permissions::Tool` lists every tool the MCP server exposes; `Tool::risk()` is an exhaustive match into `ReadOnly`, `Reversible` or `External`. `decide()` allows `ReadOnly`, asks for `External`, and asks for `Reversible` only where the user's `Policy` says so; `Policy::set_requires_approval` refuses anything but `Reversible`.
- All tool execution in the core enters through `kaluta_core::agents::tools::call`, which runs `SessionGuard::check` (bulk caps, rate, scope, draft ownership) and `decide` before the store is touched, and records the action. Mailbox-mode calls from outside the app (`outside.rs`) go through the same function.
- The catalog in `agent-mcp` derives its read-only and destructive annotations from `Tool::risk()`.

## Decision

1. MUST: Every variant of `permissions::Tool` is classified in `Tool::risk()` by an exhaustive `match` with no wildcard arm.
2. MUST: Code in `crates/kaluta-core` that executes an agent tool does so by calling `agents::tools::call`; the per-tool functions and `run` stay private to `agents/tools.rs`.
3. MUST_NOT: `permissions::decide` returns `Allow` for a tool whose risk is `External`, and `Policy` cannot mark an `External` tool as not needing approval.
4. MUST: Tool annotations in the MCP catalog (`read_only`, `destructive`) are computed from `Tool::risk()`, not written per tool.

## Rationale

- Neither agent CLI's own approval contract is relied on (ADR 0001, Enforcement row); one gate in the core serves every agent and every entry point.
- A compile error on an unclassified tool is the cheapest way to make sure a new tool is thought about.

## Consequences

Positive:
- Adding a tool without choosing its risk does not compile.
- The audit log and the gate share one code path, so every call is recorded.

Negative:
- Three classes are coarse; finer distinctions live in `SessionGuard` and per-tool checks.
- The "send freely" setting for agent mailboxes is a deliberate branch inside the gate that reviewers must keep in mind.


## References

- Generated topics: "Risk-classified tool gating for external agent execution" (4), plus approval policies from the two openagc-core topics (`e0bcb8f5-…`, `feb1795d-…`). Examples: `c0872f48-…-risk-classified-tool-gating-…`, `1bc01aba-…`, `19885938-…`.
- Code: `crates/permissions/src/lib.rs` (`Risk`, `Tool::risk`, `decide`, `Policy::set_requires_approval`, `SessionGuard`), `crates/kaluta-core/src/agents/tools.rs` (`call`, `approve_then_run`), `crates/kaluta-core/src/outside.rs` (`outside_read`, `outside_send`), `crates/agent-mcp/src/catalog.rs`, `crates/kaluta-mcp/src/main.rs`.
- Related: ADR 0001 (Enforcement) puts the engine inside the tool call; ADR 0007 adds read-only sessions. Neither states the three risk classes or the single entry point. The read-only-preview policy (`4443cf40-…`) is ADR 0007 and is not repeated.
