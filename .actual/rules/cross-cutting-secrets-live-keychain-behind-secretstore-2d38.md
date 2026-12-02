---
version: 2
name: cross-cutting-secrets-live-keychain-behind-secretstore-2d38
description: Secrets live in the Keychain, behind SecretStore
metadata:
  actual:
    adr_id: 2d38dbbe-cb6c-4553-8cdd-64e61d51b527
    status: accepted
    source:
      origin: local
      path: docs/adr/2d38dbbe-cb6c-4553-8cdd-64e61d51b527-secrets-live-in-the-keychain-behind-secretstore.md
      digest: sha256:a5cd68c909db66915bac86a24c47c5a885631a9e01744bf23d888e9100de5e3d
  scope:
    root: .
    paths:
      - crates/kaluta-core/**
      - crates/mail-store/**
      - crates/provider-*/**
---

# Secrets live in the Keychain, behind SecretStore

Scope: applies to `crates/kaluta-core/**`, `crates/mail-store/**`, `crates/provider-*/**`.

### Rules

- **R-2D38DBBE-001** MUST: Long-lived credentials (OAuth refresh tokens, mail-service API keys, the custom client secret, rules-server tokens and keys) are read and written only through `SecretStore`, under a key name defined in `kaluta_core::secrets::keys`.
- **R-2D38DBBE-002** MUST NOT: An account store (`crates/mail-store`, its migrations) has a column or setting that holds a credential.
- **R-2D38DBBE-003** SHOULD: A struct field or return value that holds a credential after it has been decoded from the wire is `Redacted<String>`.
