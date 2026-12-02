---
version: 2
name: cross-cutting-every-agent-tool-has-risk-82ea
description: Every agent tool has a risk class and passes one gate in the core
metadata:
  actual:
    adr_id: 82eab9dd-13e9-43ac-b878-92b6de0f942b
    status: accepted
    source:
      origin: local
      path: docs/adr/82eab9dd-13e9-43ac-b878-92b6de0f942b-every-agent-tool-has-a-risk-class-and-passes-one-gate-in-the-core.md
      digest: sha256:f82293b70febbf9aa6074c1df5b4d3d632655b85a21eaaf33028881b887074f1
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

Scope: applies to `crates/permissions/**`, `crates/kaluta-core/src/agents/**`, `crates/kaluta-core/src/outside.rs`, `crates/agent-mcp/**`, `crates/kaluta-mcp/**`.

### Rules

- **R-82EAB9DD-001** MUST: Every variant of `permissions::Tool` is classified in `Tool::risk()` by an exhaustive `match` with no wildcard arm.
- **R-82EAB9DD-002** MUST: Code in `crates/kaluta-core` that executes an agent tool does so by calling `agents::tools::call`; the per-tool functions and `run` stay private to `agents/tools.rs`.
- **R-82EAB9DD-003** MUST NOT: `permissions::decide` returns `Allow` for a tool whose risk is `External`, and `Policy` cannot mark an `External` tool as not needing approval.
- **R-82EAB9DD-004** MUST: Tool annotations in the MCP catalog (`read_only`, `destructive`) are computed from `Tool::risk()`, not written per tool.
