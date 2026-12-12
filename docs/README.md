# Nobilent PDF Documentation

This folder contains engineering, architecture, security and operational documentation for Nobilent PDF.

## Documentation map

| Document | Contents |
|---|---|
| [Agent Foundation](./agent-foundation.md) | Deployed database foundation, tables, RLS, Storage and verification |
| [Agentic Document Intelligence Architecture](./architecture/agentic-document-intelligence.md) | System context, sequence, component responsibilities, task lifecycle, tool boundary, deployment evolution and roadmap |
| [Agent Data Security](./security/agent-data-security.md) | Trust boundaries, threat model, authorization invariants, upload validation and known risks |

## Documentation conventions

- Distinguish deployed/verified functionality from proposed or pending work.
- Record migration filenames and verification evidence.
- Update architecture diagrams when data flow or trust boundaries change.
- Never include API keys, passwords, access tokens, private user documents or signed URLs.
- Keep operational instructions reproducible and note environment assumptions.
