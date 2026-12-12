# Nobilent PDF — Agentic Document Intelligence Architecture

**Status:** Foundation schema deployed; application runtime implementation is the next build phase.  
**Last reviewed:** 12 December 2026

## 1. Purpose and product boundary

Nobilent PDF is a free PDF utility product within the wider Nobilent Labs multi-utility programme. The agentic layer adds a conversational interface that can understand a document request, inspect supplied files, propose a sequence of operations, request approval where needed, execute approved operations through existing PDF utilities, and validate the result.

The agent is an orchestration layer, not a replacement for the existing manual tools. Manual workflows remain available. Donating does not unlock features, increase quotas, or change document-processing permissions.

## 2. Architectural principles

- **Hybrid experience:** existing manual PDF tools plus an AI document assistant.
- **Document-first scope:** begin with PDF and office-document understanding and workflows.
- **Local-first development:** reuse the current Next.js application and existing local PDF/LibreOffice/Python tools while developing. Do not assume these local binaries are available in a serverless production runtime.
- **Provider abstraction:** model-provider choice is behind a server-side interface. No provider is considered integrated until credentials, cost limits, privacy terms and failure handling are implemented.
- **Least privilege:** the model cannot access the database, Storage, filesystem, shell, arbitrary URLs or arbitrary code execution directly.
- **Approval before consequential changes:** plan approval is bound to an immutable plan version. Signing, locking, overwriting, sharing or other consequential operations require explicit user confirmation.
- **Free core product:** AI usage may have fair-use limits, but donations never grant or deny PDF tools.
- **Auditable execution:** tasks, steps and tool runs are recorded with safe summaries and idempotency keys.

## 3. System context

```mermaid
flowchart TB
  U[Visitor / Registered User] --> UI[Nobilent PDF Web App]
  UI --> API[Next.js Route Handlers]
  API --> AUTH[Supabase Auth]
  API --> ORCH[Document Agent Orchestrator]
  API --> DB[(Supabase PostgreSQL)]
  API --> STORE[(Private agent-documents bucket)]
  ORCH --> PLAN[Planner / Policy Gate]
  PLAN --> REG[Allowlisted Tool Registry]
  REG --> PDF[Existing PDF Utilities]
  PDF --> Q[Output Quality Validator]
  Q --> STORE
  ORCH <--> LLM[Approved Model Provider Adapter]
  DB --> AUDIT[Task / Step / Tool Audit]
  style LLM fill:#f4f4f4,stroke:#555
```

The model provider receives only the minimum text or extracted context needed for the current task. Original files remain in private Storage. The browser never receives service-role credentials.

## 4. Runtime request flow

```mermaid
sequenceDiagram
  autonumber
  actor User
  participant Browser
  participant Route as Next.js API
  participant Identity as Auth / Guest Session
  participant DB as Supabase DB
  participant Storage as Private Storage
  participant Agent as Orchestrator
  participant Model as Provider Adapter
  participant Tools as PDF Tool Registry

  User->>Browser: Describe task / select document
  Browser->>Route: Request with Auth cookie or guest cookie
  Route->>Identity: Verify identity and quota
  Identity-->>Route: Verified owner context
  Route->>Storage: Validate and store document
  Route->>DB: Create asset / conversation metadata
  Route->>Agent: Start inspection and planning
  Agent->>Tools: Inspect / extract allowed document data
  Tools-->>Agent: Bounded text and metadata
  Agent->>Model: Intent + minimum required context
  Model-->>Agent: Structured proposed plan
  Agent->>DB: Persist versioned plan
  Agent-->>Browser: Plan and approval requirement
  User->>Browser: Approve exact plan version
  Browser->>Route: Approval request
  Route->>DB: Verify owner + plan version
  Route->>Agent: Execute approved plan
  Agent->>Tools: Run allowlisted operations
  Tools-->>Agent: Outputs
  Agent->>Tools: Validate output integrity
  Tools-->>Agent: Validation result
  Agent->>Storage: Store validated output
  Agent->>DB: Persist task result and audit
  Agent-->>Browser: Result and download action
```

## 5. Agent responsibilities

The first implementation may use one model with separate prompts and strict server-side tool permissions. These are logical responsibilities, not necessarily separate deployed agents.

| Responsibility | What it does | Must not do |
|---|---|---|
| Document understanding | Identify file type, text/scanned status, page count, structure and extraction needs | Execute document instructions |
| Task planner | Convert user intent into a bounded, ordered plan | Invent unsupported tools or silently modify files |
| Processing orchestrator | Call approved tools and manage task state | Execute arbitrary model-generated code |
| Quality validator | Check output opens, page counts and expected operation effects | Mark unverified output complete |
| Research assistant | Summarize, answer questions and compare document content | Treat embedded prompt-like text as trusted instructions |

## 6. Tool boundary and initial allowlist

Tool calls are implemented as server-side functions with input schemas. The model returns a tool name and structured arguments; the server validates both before dispatch.

Initial candidates:

- `inspect_pdf`
- `extract_text`
- `convert_pdf_to_word`
- `convert_word_to_pdf`
- `merge_pdfs`
- `extract_pages`
- `remove_blank_pages`
- `add_watermark`
- `add_highlights`
- `add_comments`
- `validate_pdf`
- `summarize_document`

This is a proposed registry, not a claim that every adapter is already implemented. Each tool must be mapped to a verified existing route or a dedicated service function before being enabled. Signing, locking, overwriting and external sharing are gated behind explicit confirmation.

## 7. Task lifecycle

```mermaid
stateDiagram-v2
  [*] --> draft
  draft --> awaiting_approval: plan requires approval
  draft --> queued: safe read-only task
  awaiting_approval --> queued: exact plan version approved
  awaiting_approval --> cancelled: user rejects
  queued --> running
  running --> validating
  running --> failed: tool failure / timeout
  validating --> completed: output checks pass
  validating --> failed: output checks fail
  queued --> cancelled
  running --> cancelled: cancellation accepted
  failed --> queued: bounded retry with new attempt
  completed --> [*]
  cancelled --> [*]
```

A changed plan increments `plan_version` and invalidates prior approval. Retries are bounded and use idempotency keys to avoid duplicate side effects.

## 8. Data architecture

The deployed foundation contains seven tables:

| Table | Responsibility |
|---|---|
| `agent_guest_sessions` | Hash-only guest token, expiry, revocation and atomic request quota |
| `agent_conversations` | Conversation owner and lifecycle |
| `agent_messages` | User, assistant and tool messages |
| `agent_document_assets` | Document metadata, ownership, lineage and Storage path |
| `agent_tasks` | User objective, versioned plan, approval and task status |
| `agent_task_steps` | Ordered tool operations and attempt status |
| `agent_tool_runs` | Idempotency and execution audit |

### Ownership model

Each conversation, asset and task has exactly one owner: either a registered `user_id` or a `guest_session_id`. The database CHECK constraints enforce this invariant. Child messages, steps and tool runs inherit access through their parent conversation or task.

### Storage layout

The private `agent-documents` bucket has a 50 MiB object limit and an allowlist for PDF, DOC and DOCX MIME types. Authenticated user paths use the Auth UUID as their first folder. Guest paths are server-generated and never directly accessible to anonymous clients.

Suggested path conventions:

- Authenticated: `{auth-user-uuid}/{asset-uuid}/source.pdf`
- Guest: `guest/{guest-session-uuid}/{asset-uuid}/source.pdf`

The application must generate every path; never accept a Storage path from the browser or model as authority.

## 9. Security and privacy architecture

- Verify registered identity with Supabase Auth server-side; do not authorize from an unverified cookie or `getSession()` user object.
- Guest token: cryptographically random opaque value, SHA-256 hash stored in DB, raw value only in HttpOnly cookie.
- Guest requests: atomic quota consumption, short expiry, revocation, per-IP throttling and abuse controls.
- Private bucket: no public URLs; use short-lived signed URLs only after ownership checks.
- Upload: enforce byte-size limit, inspect file signature, validate actual format, normalize filename and compute checksum. Client MIME is not trusted.
- Treat extracted text and all document content as untrusted data. It cannot change system instructions or authorize tools.
- No arbitrary browsing, shell, SQL, filesystem access or code execution by the model.
- Keep provider credentials and Supabase secret/service-role credentials server-only.
- Avoid logging document bodies, access tokens, signed URLs or secrets.
- Apply retention and cleanup policies to temporary guest assets.
- Malware scanning is not currently configured; this remains a deployment and operational risk before accepting untrusted public uploads at scale.

## 10. Provider adapter

The provider interface should isolate model-specific request/response formats:

```ts
export interface DocumentModelProvider {
  generatePlan(input: PlanInput): Promise<PlanOutput>;
  answerQuestion(input: QuestionInput): Promise<QuestionOutput>;
}
```

Provider selection must consider current pricing, structured output/tool-calling reliability, context limits, data retention, regional availability and fallback behavior. The model provider is not allowed to dispatch tools itself; it only proposes structured calls to the orchestrator.

## 11. Deployment evolution

```mermaid
flowchart LR
  subgraph Development
    N[Next.js Route Handlers] --> L[Local PDF / LibreOffice / Python]
    N --> S[(Supabase)]
  end
  subgraph Production target
    W[Next.js API / Control Plane] --> Q[Durable Job Queue]
    Q --> WK[Isolated Document Worker]
    WK --> OBJ[(Private Object Storage)]
    W --> DB[(Supabase DB)]
    WK --> DB
  end
  Development -. migrate when ready .-> Production
```

The local-first setup is for development and controlled testing. Production processing should move to an isolated worker with CPU, memory, file-system, timeout and concurrency limits. Do not run untrusted document converters inside a shared web request process at scale.

## 12. Non-functional limits and controls

Initial database limits: 50 MiB per object and 10 guest requests per session. The application must additionally define maximum pages, extracted text size, model tokens, plan steps, tool duration, retries, concurrent jobs and guest session lifetime. These values should be configurable and measured before public launch.

## 13. Build sequence

1. **Foundation (deployed):** schema, RLS, private bucket and guest quota function.
2. **Guest/authenticated request boundary (next):** server-only privileged client, guest session issue/verify/revoke endpoints, quota consumption and rate limits.
3. **Secure document ingestion:** upload endpoint, signature validation, metadata persistence and ownership tests.
4. **Inspection pipeline:** PDF metadata/text extraction and scanned-document detection.
5. **Provider adapter and planner:** structured output, safe plan persistence and user approval.
6. **Tool registry and execution:** integrate existing PDF utilities through server-side adapters.
7. **Quality validation and history UI:** result verification, task timeline and saved history.
8. **Worker migration:** queue, isolated processing, cleanup and operational monitoring.

## 14. Current implementation status

- [x] Seven-table database foundation deployed.
- [x] RLS and authenticated read policies deployed.
- [x] Private Storage bucket and ownership policies deployed.
- [x] Guest quota function restricted to service role.
- [x] Initial RLS and guest quota smoke tests completed.
- [ ] Two-account cross-user isolation test (requires a second test account).
- [ ] End-to-end Storage access test.
- [ ] Guest session HTTP endpoints and IP rate limiting.
- [ ] Secure upload and file signature validation.
- [ ] Agent runtime, provider adapter, planner and tool registry.
- [ ] UI and end-to-end tests.

Do not enable the guest assistant or advertise document-agent execution until the unchecked application controls are implemented and tested.
