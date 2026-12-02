---
version: 2
name: cross-cutting-agent-clis-are-adapters-behind-69a2
description: Agent CLIs are adapters behind agent-api
metadata:
  actual:
    adr_id: 69a28e03-83e1-4e10-8fd9-99ada79337bb
    status: accepted
    source:
      origin: local
      path: docs/adr/69a28e03-83e1-4e10-8fd9-99ada79337bb-agent-clis-are-adapters-behind-agent-api.md
      digest: sha256:04ac4b9622d155dc14d61b50cc53245082d4bfa54aaf85cd0b3b2f33d36710e0
  scope:
    root: .
    paths:
      - crates/agent-api/**
      - crates/agent-claude/**
      - crates/agent-codex/**
      - crates/kaluta-core/src/agents/**
---

# Agent CLIs are adapters behind agent-api

Scope: applies to `crates/agent-api/**`, `crates/agent-claude/**`, `crates/agent-codex/**`, `crates/kaluta-core/src/agents/**`.

### Rules

- **R-69A28E03-001** MUST: Support for an agent CLI is a crate that implements `agent_api::AgentProvider` and `AgentSession` and reports progress only as `agent_api::AgentEvent` through the `EventSink` it is given.
- **R-69A28E03-002** MUST: `kaluta-core` starts, drives and closes agent sessions through `agent_api::AgentManager`, not by calling a provider's `start_session` itself.
- **R-69A28E03-003** MUST: Adapter code resolves the agent CLI's path with `Locator::find`; it does not spawn the CLI by bare name or search `PATH` itself.
- **R-69A28E03-004** SHOULD: A one-shot CLI invocation (version, login status, a cloud-routine call) is bounded by a timeout, through `agent_api::process::run` or `tokio::time::timeout`.
