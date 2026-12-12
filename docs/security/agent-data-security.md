# Agent Data Security and Threat Model

**Scope:** Nobilent PDF Agentic Document Intelligence  
**Status:** Database foundation deployed; application controls are being built.

## Assets to protect

- Original, intermediate and generated user documents.
- Authenticated user identity and guest session tokens.
- Conversation content, extracted text, task plans and execution history.
- Supabase credentials, model-provider credentials and signed Storage URLs.
- Tool execution integrity and user approval records.

## Trust boundaries

1. Browser to Next.js API: all request fields are untrusted.
2. Next.js API to Supabase: privileged operations require verified identity and explicit ownership checks.
3. Next.js orchestrator to model provider: document text is untrusted context; model output is untrusted structured input.
4. Orchestrator to tool registry: allowlist and schema validation are mandatory.
5. Document worker to files: converters process untrusted binary data and must be isolated in production.

## Threat model

| Threat | Required control | Current state |
|---|---|---|
| Guest token theft | 256-bit random opaque token, hash-only DB storage, HttpOnly/Secure/SameSite cookie, expiry and revocation | DB supports hash/expiry/revocation; HTTP lifecycle not built yet |
| Guest quota bypass | Atomic database quota function plus independent IP throttling | Atomic function deployed; HTTP enforcement pending |
| Cross-user data access (IDOR/BOLA) | Verify owner on every route; RLS for authenticated reads; server-side ownership checks | RLS smoke-tested for one owner; second-user test pending |
| Public document exposure | Private bucket, no public object URLs, short-lived signed URLs after authorization | Private bucket and policies deployed; route-level tests pending |
| Malicious file / parser exploit | Byte cap, magic-byte validation, parser limits, isolated worker, malware scanning | Bucket cap/MIME allowlist deployed; application validation and scanning pending |
| Prompt injection in document | Treat all document text as data; tool allowlist; no arbitrary code/network | Architecture defined; runtime enforcement pending |
| Model tool hallucination | Strict name allowlist, schema validation and server-side dispatch | Runtime registry pending |
| Stale approval | Bind approval to immutable plan version; invalidate on plan change | Schema has plan version/approval fields; API enforcement pending |
| Duplicate side effects | Idempotency keys and bounded retries | Audit schema deployed; execution integration pending |
| Secret leakage | Server-only environment variables; no service-role/secret key in client bundle or logs | Existing browser/server Supabase clients inspected; privileged client not yet implemented |
| Excessive cost / denial of wallet | Per-user/guest limits, token caps, timeouts, concurrency caps and budgets | Limits to be implemented with runtime |
| Sensitive log leakage | Store safe summaries, not raw document bodies/tokens | Policy defined; runtime logging pending |

## Authorization invariants

- A conversation, asset or task has exactly one owner: authenticated user or guest session.
- Browser-supplied owner IDs, guest IDs, task IDs and Storage paths are identifiers only; each must be looked up and ownership-checked server-side.
- The model cannot choose the owner, bucket, arbitrary Storage path or arbitrary endpoint.
- Guest records are never directly readable or writable by anon/authenticated roles.
- Authenticated users have read-only access to their own records through RLS. Writes are server-controlled.
- Service-role access bypasses RLS; it must only be used after identity verification and ownership checks in trusted server code.

## Upload validation checklist

1. Enforce request and file size limits before buffering large content.
2. Allow only supported formats; do not trust extension or client-provided MIME.
3. Inspect file signatures and parse the document with bounded resource limits.
4. Generate a UUID-based storage path and safe display filename.
5. Calculate SHA-256 checksum and persist metadata only after successful upload.
6. Clean up orphaned Storage objects if metadata persistence fails.
7. Keep bucket private; issue signed download links only after re-checking ownership.
8. Add malware scanning before broad public launch.

## Incident response

If a guest token or provider credential is exposed: revoke the guest session or rotate the credential, invalidate active work where possible, review audit and request logs, remove exposed artifacts, and document the incident. Never paste secret values into issues, commits or chat.

## Known open risks

- The initial security advisor reported Supabase leaked-password protection disabled. Enable it under Supabase Authentication → Security and Protection.
- A second authenticated test user has not yet been available for a true cross-user isolation test.
- Storage policies have been reviewed and database policy smoke tests run, but end-to-end object access tests remain.
- Virus/malware scanning is not configured.
- Local LibreOffice/Python processing is not an appropriate public production worker without isolation and resource controls.
