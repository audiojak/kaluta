---
version: 2
name: 69a28e03-83e1-4e10-8fd9-99ada79337bb-agent-clis-are-adapters-behind-agent-api
description: Agent CLIs are adapters behind agent-api
metadata:
  actual:
    adr_id: 69a28e03-83e1-4e10-8fd9-99ada79337bb
    status: accepted
  scope:
    root: .
    paths:
      - crates/agent-api/**
      - crates/agent-claude/**
      - crates/agent-codex/**
      - crates/kaluta-core/src/agents/**
---

# Agent CLIs are adapters behind agent-api

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- `agent-api` defines `AgentProvider`, `AgentSession`, `AgentEvent`, `EventSink` and `AgentManager`. `agent-claude` and `agent-codex` each implement `AgentProvider`; `check-deps` lets them depend only on `agent-api` and `mail-domain`.
- The core builds one `AgentManager` (`agents/sessions.rs`) and starts, sends to, cancels and closes sessions through it. Every session's events arrive on one channel tagged with the `SessionId`.
- Adapters find the user's CLI with `agent_api::process::Locator` (`Locator::standard()` in the app, `Locator::only(dirs)` in tests so a real CLI is never found). One-shot invocations use `agent_api::process::run`, which kills the child after a timeout.

## Decision

1. MUST: Support for an agent CLI is a crate that implements `agent_api::AgentProvider` and `AgentSession` and reports progress only as `agent_api::AgentEvent` through the `EventSink` it is given.
2. MUST: `kaluta-core` starts, drives and closes agent sessions through `agent_api::AgentManager`, not by calling a provider's `start_session` itself.
3. MUST: Adapter code resolves the agent CLI's path with `Locator::find`; it does not spawn the CLI by bare name or search `PATH` itself.
4. SHOULD: A one-shot CLI invocation (version, login status, a cloud-routine call) is bounded by a timeout, through `agent_api::process::run` or `tokio::time::timeout`.

## Rationale

- The two CLIs speak different protocols; one event vocabulary keeps the agent column, the transcript store and the permission gate unaware of which is running.
- A GUI app does not inherit the shell's `PATH`; putting the search in one type also gives tests a way to guarantee no real CLI runs (ADR 0009).

## Consequences

Positive:
- A third agent is a new crate and one line in `agent_providers()`.
- Tests swap in `FakeAgent` or an empty `Locator` without touching adapter code.

Negative:
- `AgentEvent` is the lowest common denominator; provider-specific detail is flattened to summaries.
- The event channel is unbounded; a stalled consumer grows memory.


## References

- Generated topics: "agent-api Provider Contract Interface Adoption" (7), "Adoption of agent_api" (6, the Locator files), "AgentManager Realtime Session Event Routing and Coordination Boundary" (7), "std" (5, environment access in the locator), "tokio" (6, child processes). Examples: `b023c405-…-agent-api-provider-contract-interface-adoption-…`, `771d263f-…-adoption-of-agent-api-process-locator-…`, `c732e6de-…-agentmanager-realtime-session-event-routing-…`.
- Code: `crates/agent-api/src/lib.rs`, `manager.rs`, `process.rs`, `fake.rs`; `crates/agent-claude/src/{lib,detect,session,routines}.rs`; `crates/agent-codex/src/{lib,detect,session}.rs`; `crates/kaluta-core/src/agents/sessions.rs`, `agents/mod.rs` (`agent_providers`).
- Related: ADR 0001 (Agents row) chooses which CLIs and protocols; this ADR is the contract between them and the core.
- Not carried over: "every child process MUST be wrapped in a timeout" (`cc0887bc-…`): streaming sessions are long-lived and have none. "MUST use tokio::process::Command for all process invocations" (`a2104e32-…`): `login_shell_path` uses `std::process::Command` once, on purpose.
