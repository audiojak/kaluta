---
version: 2
name: 2d38dbbe-cb6c-4553-8cdd-64e61d51b527-secrets-live-in-the-keychain-behind-secretstore
description: Secrets live in the Keychain, behind SecretStore
metadata:
  actual:
    adr_id: 2d38dbbe-cb6c-4553-8cdd-64e61d51b527
    status: accepted
  scope:
    root: .
    paths:
      - crates/kaluta-core/**
      - crates/mail-store/**
      - crates/provider-*/**
---

# Secrets live in the Keychain, behind SecretStore

Status: accepted
Date: 2026-12-02
Deciders: John Kennedy

## Context

- Swift owns the macOS Keychain. Rust reaches it only through the foreign trait `SecretStore` (`kaluta-core/src/secrets.rs`); key names are built in `secrets::keys`. The headless `kaluta-mcp` gets `NoSecrets`, which refuses every call.
- No table in `mail-store` holds an OAuth token, API key or client secret.
- `mail_domain::Redacted<T>` prints `***` for `Debug` and `Display`; the Gmail OAuth code and the agent-mailbox key paths hold secrets in it, and `secrets::get_redacted` returns it. Use is not universal (see Undecided).

## Decision

1. MUST: Long-lived credentials (OAuth refresh tokens, mail-service API keys, the custom client secret, rules-server tokens and keys) are read and written only through `SecretStore`, under a key name defined in `kaluta_core::secrets::keys`.
2. MUST_NOT: An account store (`crates/mail-store`, its migrations) has a column or setting that holds a credential.
3. SHOULD: A struct field or return value that holds a credential after it has been decoded from the wire is `Redacted<String>`.

## Rationale

- The Keychain is the OS's access-controlled store; a SQLite file is copied by backups and bug reports.
- `Redacted` makes an accidental `{:?}` of a config struct harmless, and `expose()` makes the real uses greppable.

## Consequences

Positive:
- A copied or shared store file contains no way to sign in.
- The headless MCP cannot leak what it cannot read.

Negative:
- Every secret read crosses the FFI.
- Tests need a `SecretStore` double.


## References

- Generated topic: "Adoption of mail_domain" (the 5 Redacted files). Examples: `03bd5480-…-adoption-of-mail-domain-redacted-for-sensitive-value-encap…`, `c50c8f6c-…`, `abeb4d51-…`.
- Code: `crates/kaluta-core/src/secrets.rs` (`SecretStore`, `keys`, `get_redacted`, `NoSecrets`), `crates/mail-domain/src/redacted.rs`, `crates/provider-gmail/src/oauth.rs` (`OAuthClient.client_secret`, `GoogleTokenSource`), `crates/kaluta-core/src/agent_mailbox.rs` (`agent_key`).
- Related: ADR 0014 and 0015 name individual Keychain items; neither states the general rule.
- Not carried over: the generated MUST ("components handling credentials MUST encapsulate values in Redacted at interface boundaries", `03bd5480-…`) is not what the code does: `MailboxService` methods take `api_key: &str`, `provider-granola`'s `Tokens` holds plain strings behind a hand-written `Debug`.
