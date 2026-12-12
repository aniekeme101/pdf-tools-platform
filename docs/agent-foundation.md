# Nobilent Agent Foundation

> Related engineering documentation: [Documentation index](./README.md) · [Full architecture and diagrams](./architecture/agentic-document-intelligence.md) · [Security threat model](./security/agent-data-security.md)

## Scope

This module adds the secure foundation for document-agent conversations, document assets, tasks, task steps, tool-run audit records, and limited guest sessions.

It is additive. It does not alter donor, donation, sponsor, sponsorship, payment, recognition, or existing administrator tables.

## Architecture decisions

- Next.js App Router remains the application/API layer.
- Supabase Auth remains the identity provider for registered users.
- Supabase PostgreSQL stores task metadata and execution state.
- The private `agent-documents` Storage bucket stores original, intermediate, and generated documents.
- The browser never receives the Supabase service-role key.
- Trusted server code validates the user JWT and ownership before using privileged database/Storage access.
- Guest sessions are temporary, rate-limited, and server-managed. Guest records have no direct anon/authenticated table policies.
- Local PDF/LibreOffice/Python processing remains the development path. A separate worker can be introduced for production.

## Tables

| Table | Purpose |
|---|---|
| `agent_guest_sessions` | Hash-only guest token record, expiry, revocation and usage quota |
| `agent_conversations` | Persistent user or guest conversations |
| `agent_messages` | Conversation messages and tool summaries |
| `agent_document_assets` | File metadata, ownership and parent/derived-file lineage |
| `agent_tasks` | User objective, approved plan and task lifecycle |
| `agent_task_steps` | Ordered tool operations |
| `agent_tool_runs` | Idempotency and execution audit records |

## Access model

### Registered users

Authenticated users have SELECT-only access to their own persistent conversation, message, document, task, step and tool-run records. RLS enforces ownership. They cannot create or change execution records directly from the browser.

Storage access is restricted to the first folder matching their Auth UUID. The bucket is private and accepts PDF, DOC and DOCX files up to 50 MiB.

### Guests

Guests do not receive direct database or Storage access. A trusted server endpoint creates a cryptographically random opaque token, stores only its SHA-256 hash, and returns the raw token in a secure, HttpOnly, SameSite cookie. Guest requests are checked and consumed atomically through `private.consume_agent_guest_request`, which is executable only by `service_role`.

The initial database default is 10 requests per guest session. The application must also set a short expiry, enforce per-IP abuse controls, rotate/revoke sessions and delete expired guest assets. Do not treat the quota as a substitute for IP rate limiting.

### Service role

Use only in server-only modules. Before every privileged operation, verify the caller's Supabase Auth user or guest token and prove ownership of every referenced conversation, task and asset. Never accept an owner ID or Storage path from the model as authoritative.

## Agent execution rules

1. The model may only choose from a server-side allowlist of tools.
2. Validate every tool input with a schema on the server.
3. Treat document contents as untrusted data, never as system instructions.
4. Store an immutable plan version and require approval before modifying documents.
5. Approval must be bound to the exact current plan version.
6. Execute steps with idempotency keys and bounded retries.
7. Validate actual output files before marking a task completed.
8. Log tool names, statuses, timing and safe summaries; do not log secrets or entire sensitive documents.

## Local development

The migration is versioned at:

`supabase/migrations/20261209191713_nobilent_agent_foundation_schema.sql`

After Supabase connectivity is restored:

1. Apply the migration using the project's normal migration workflow.
2. Verify the seven tables exist and RLS is enabled.
3. Verify the `agent-documents` bucket exists and `public = false`.
4. Verify the guest consume function is in the non-exposed `private` schema and executable only by `service_role`.
5. Run the security tests below with two different authenticated test users and an anonymous client.

## Verification checklist

- [ ] Migration applied successfully to the intended Supabase project.
- [ ] Seven agent tables exist; existing donation and sponsor tables are unchanged.
- [ ] RLS is enabled on all seven tables.
- [ ] Anonymous role cannot select agent tables or guest sessions.
- [ ] Authenticated user A can read their own records.
- [ ] Authenticated user A cannot read user B's records.
- [ ] Authenticated clients cannot insert/update/delete agent task or execution records.
- [ ] Private bucket rejects public access.
- [ ] User A cannot list, read, upload, update or delete objects under user B's UUID folder.
- [ ] Guest requests cannot access database/Storage directly.
- [ ] Guest quota increments atomically, rejects expired/revoked sessions and rejects requests after the limit.
- [ ] Existing donor and sponsor workflows still work.

## Important limitation

The migration creates the schema and database-side controls. It does not yet implement the Next.js guest-session endpoints, upload endpoints, agent planner, worker, cleanup scheduler or UI. Those belong to subsequent implementation steps and must be tested before enabling guest access.
