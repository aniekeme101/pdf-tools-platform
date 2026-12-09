-- Nobilent Agent Foundation: isolated document-agent schema.
-- Does not alter donation, sponsor, payment, recognition, or admin tables.

create extension if not exists pgcrypto;

create table if not exists public.agent_guest_sessions (
  id uuid primary key default gen_random_uuid(),
  token_hash text not null unique,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  last_seen_at timestamptz,
  request_count integer not null default 0 check (request_count >= 0),
  max_requests integer not null default 10 check (max_requests between 1 and 100),
  revoked_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  constraint agent_guest_sessions_expiry_check check (expires_at > created_at)
);

create table if not exists public.agent_conversations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  guest_session_id uuid references public.agent_guest_sessions(id) on delete cascade,
  title text not null default 'New document task',
  status text not null default 'active'
    check (status in ('active','archived','closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint agent_conversations_exactly_one_owner
    check ((user_id is not null)::int + (guest_session_id is not null)::int = 1)
);

create table if not exists public.agent_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.agent_conversations(id) on delete cascade,
  role text not null check (role in ('user','assistant','tool','system')),
  content text not null default '',
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.agent_document_assets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  guest_session_id uuid references public.agent_guest_sessions(id) on delete cascade,
  conversation_id uuid not null references public.agent_conversations(id) on delete cascade,
  parent_asset_id uuid references public.agent_document_assets(id) on delete set null,
  original_filename text not null,
  storage_bucket text not null default 'agent-documents',
  storage_path text not null unique,
  mime_type text not null,
  file_size_bytes bigint not null check (file_size_bytes > 0 and file_size_bytes <= 52428800),
  page_count integer check (page_count is null or page_count >= 0),
  checksum_sha256 text,
  asset_kind text not null default 'source'
    check (asset_kind in ('source','intermediate','output')),
  processing_status text not null default 'uploaded'
    check (processing_status in ('uploaded','inspecting','ready','processing','completed','failed','expired')),
  expires_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  constraint agent_document_assets_exactly_one_owner
    check ((user_id is not null)::int + (guest_session_id is not null)::int = 1)
);

create table if not exists public.agent_tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  guest_session_id uuid references public.agent_guest_sessions(id) on delete cascade,
  conversation_id uuid not null references public.agent_conversations(id) on delete cascade,
  objective text not null check (length(trim(objective)) between 1 and 12000),
  status text not null default 'draft'
    check (status in ('draft','awaiting_approval','queued','running','validating','completed','failed','cancelled','expired')),
  autonomy_level smallint not null default 2 check (autonomy_level between 1 and 3),
  plan_json jsonb not null default '[]'::jsonb,
  plan_version integer not null default 1 check (plan_version > 0),
  requires_approval boolean not null default true,
  approved_at timestamptz,
  started_at timestamptz,
  completed_at timestamptz,
  error_code text,
  error_message text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint agent_tasks_exactly_one_owner
    check ((user_id is not null)::int + (guest_session_id is not null)::int = 1)
);

create table if not exists public.agent_task_steps (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.agent_tasks(id) on delete cascade,
  step_number integer not null check (step_number > 0),
  tool_name text not null,
  input_json jsonb not null default '{}'::jsonb,
  output_json jsonb,
  status text not null default 'pending'
    check (status in ('pending','awaiting_approval','queued','running','succeeded','failed','skipped','cancelled')),
  attempt_count integer not null default 0 check (attempt_count >= 0),
  started_at timestamptz,
  completed_at timestamptz,
  error_code text,
  error_message text,
  created_at timestamptz not null default now(),
  unique (task_id, step_number)
);

create table if not exists public.agent_tool_runs (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.agent_tasks(id) on delete cascade,
  step_id uuid references public.agent_task_steps(id) on delete set null,
  idempotency_key text not null unique,
  tool_name text not null,
  execution_status text not null
    check (execution_status in ('started','succeeded','failed','cancelled')),
  input_summary jsonb not null default '{}'::jsonb,
  output_summary jsonb,
  duration_ms integer check (duration_ms is null or duration_ms >= 0),
  error_code text,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create index if not exists agent_conversations_user_updated_idx
  on public.agent_conversations(user_id, updated_at desc) where user_id is not null;
create index if not exists agent_conversations_guest_updated_idx
  on public.agent_conversations(guest_session_id, updated_at desc) where guest_session_id is not null;
create index if not exists agent_messages_conversation_created_idx
  on public.agent_messages(conversation_id, created_at);
create index if not exists agent_assets_owner_created_idx
  on public.agent_document_assets(user_id, created_at desc) where user_id is not null;
create index if not exists agent_assets_guest_created_idx
  on public.agent_document_assets(guest_session_id, created_at desc) where guest_session_id is not null;
create index if not exists agent_tasks_owner_created_idx
  on public.agent_tasks(user_id, created_at desc) where user_id is not null;
create index if not exists agent_tasks_guest_created_idx
  on public.agent_tasks(guest_session_id, created_at desc) where guest_session_id is not null;
create index if not exists agent_tasks_status_created_idx
  on public.agent_tasks(status, created_at);
create index if not exists agent_task_steps_task_status_idx
  on public.agent_task_steps(task_id, status, step_number);
create index if not exists agent_tool_runs_task_created_idx
  on public.agent_tool_runs(task_id, created_at);

alter table public.agent_guest_sessions enable row level security;
alter table public.agent_conversations enable row level security;
alter table public.agent_messages enable row level security;
alter table public.agent_document_assets enable row level security;
alter table public.agent_tasks enable row level security;
alter table public.agent_task_steps enable row level security;
alter table public.agent_tool_runs enable row level security;

-- All guest-session and write access is server-only. Authenticated users receive read-only
-- access to their own persistent records. Server routes use the service role after
-- independently verifying the user's JWT and ownership; never expose that key to clients.
revoke all on public.agent_guest_sessions from anon, authenticated;
revoke all on public.agent_conversations, public.agent_messages,
  public.agent_document_assets, public.agent_tasks,
  public.agent_task_steps, public.agent_tool_runs from anon, authenticated;

grant select on public.agent_conversations, public.agent_messages,
  public.agent_document_assets, public.agent_tasks,
  public.agent_task_steps, public.agent_tool_runs to authenticated;

drop policy if exists "agent_conversations_select_own" on public.agent_conversations;
create policy "agent_conversations_select_own"
  on public.agent_conversations for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "agent_messages_select_own_conversation" on public.agent_messages;
create policy "agent_messages_select_own_conversation"
  on public.agent_messages for select to authenticated
  using (exists (
    select 1 from public.agent_conversations c
    where c.id = conversation_id and c.user_id = (select auth.uid())
  ));

drop policy if exists "agent_assets_select_own" on public.agent_document_assets;
create policy "agent_assets_select_own"
  on public.agent_document_assets for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "agent_tasks_select_own" on public.agent_tasks;
create policy "agent_tasks_select_own"
  on public.agent_tasks for select to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "agent_task_steps_select_own_task" on public.agent_task_steps;
create policy "agent_task_steps_select_own_task"
  on public.agent_task_steps for select to authenticated
  using (exists (
    select 1 from public.agent_tasks t
    where t.id = task_id and t.user_id = (select auth.uid())
  ));

drop policy if exists "agent_tool_runs_select_own_task" on public.agent_tool_runs;
create policy "agent_tool_runs_select_own_task"
  on public.agent_tool_runs for select to authenticated
  using (exists (
    select 1 from public.agent_tasks t
    where t.id = task_id and t.user_id = (select auth.uid())
  ));

-- Private bucket. Authenticated user uploads/downloads are restricted to their own
-- first-level folder. Guest files are handled only by trusted server code.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'agent-documents',
  'agent-documents',
  false,
  52428800,
  array[
    'application/pdf',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
  ]
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "agent_documents_select_own" on storage.objects;
create policy "agent_documents_select_own"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'agent-documents'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

drop policy if exists "agent_documents_insert_own" on storage.objects;
create policy "agent_documents_insert_own"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'agent-documents'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

drop policy if exists "agent_documents_update_own" on storage.objects;
create policy "agent_documents_update_own"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'agent-documents'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  )
  with check (
    bucket_id = 'agent-documents'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

drop policy if exists "agent_documents_delete_own" on storage.objects;
create policy "agent_documents_delete_own"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'agent-documents'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );


-- Guest requests are consumed atomically by trusted server code only.
-- The browser receives an opaque random token; only its SHA-256 hash is stored.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to service_role;

create or replace function private.consume_agent_guest_request(p_token_hash text)
returns table (
  guest_session_id uuid,
  expires_at timestamptz,
  requests_remaining integer
)
language sql
security invoker
set search_path = ''
as $$
  update public.agent_guest_sessions s
  set request_count = s.request_count + 1,
      last_seen_at = pg_catalog.now()
  where s.token_hash = p_token_hash
    and s.revoked_at is null
    and s.expires_at > pg_catalog.now()
    and s.request_count < s.max_requests
  returning s.id, s.expires_at, (s.max_requests - s.request_count);
$$;

revoke all on function private.consume_agent_guest_request(text) from public, anon, authenticated;
grant execute on function private.consume_agent_guest_request(text) to service_role;
grant select, update on public.agent_guest_sessions to service_role;
