-- DuoSpend: run once in your own Supabase project's SQL Editor.
-- This table stores BOTH wallets for the signed-in account only.
-- No financial data or credentials are included in this script.
begin;
create table if not exists public.duospend_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  records jsonb not null,
  revision bigint not null default 0 check (revision >= 0),
  updated_at timestamptz not null default now(),
  constraint duospend_valid_document check (
    jsonb_typeof(records) = 'object'
    and records ?& array['version','profiles','transactions','budgets']
    and records->>'version' = '2'
    and jsonb_typeof(records->'profiles') = 'object'
    and jsonb_typeof(records->'transactions') = 'array'
    and jsonb_typeof(records->'budgets') = 'object'
    and octet_length(records::text) <= 20000000
  )
);
alter table public.duospend_accounts enable row level security;
revoke all on public.duospend_accounts from public, anon, authenticated;
grant select, insert, update on public.duospend_accounts to authenticated;
drop policy if exists duospend_read_own on public.duospend_accounts;
create policy duospend_read_own on public.duospend_accounts for select
  to authenticated using ((select auth.uid()) = user_id);
drop policy if exists duospend_insert_own on public.duospend_accounts;
create policy duospend_insert_own on public.duospend_accounts for insert
  to authenticated with check ((select auth.uid()) = user_id and revision = 0);
drop policy if exists duospend_update_own on public.duospend_accounts;
create policy duospend_update_own on public.duospend_accounts for update
  to authenticated using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
-- Guard version changes and keep a server-generated last-saved time.
create or replace function public.duospend_guard_revision()
returns trigger language plpgsql security invoker set search_path = '' as $function$
begin
  if new.user_id <> old.user_id or new.revision <> old.revision + 1 then
    raise exception 'Invalid DuoSpend record revision';
  end if;
  new.updated_at := now();
  return new;
end;
$function$;
revoke execute on function public.duospend_guard_revision() from public, anon, authenticated;
drop trigger if exists duospend_guard_revision on public.duospend_accounts;
create trigger duospend_guard_revision before update on public.duospend_accounts
for each row execute function public.duospend_guard_revision();
commit;
