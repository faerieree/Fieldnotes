-- Run once in the SQL Editor of your FREE Supabase project.
-- No personal hours, clients, supervisor details or credentials are in this file.
begin;
create table if not exists public.hours_workspaces (
  user_id uuid primary key references auth.users(id) on delete cascade,
  payload jsonb not null check (jsonb_typeof(payload) = 'object'),
  revision bigint not null default 1 check (revision > 0),
  updated_at timestamptz not null default now()
);
alter table public.hours_workspaces enable row level security;
revoke all on public.hours_workspaces from anon;
grant select, insert, update on public.hours_workspaces to authenticated;
drop policy if exists "Read own hours" on public.hours_workspaces;
create policy "Read own hours" on public.hours_workspaces for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Insert own hours" on public.hours_workspaces;
create policy "Insert own hours" on public.hours_workspaces for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists "Update own hours" on public.hours_workspaces;
create policy "Update own hours" on public.hours_workspaces for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create or replace function public.save_hours_workspace(p_expected_revision bigint,p_payload jsonb)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare next_revision bigint;
begin
  if auth.uid() is null then raise exception 'Sign in to save your hours' using errcode = '42501'; end if;
  if p_expected_revision < 0 or p_expected_revision is null or p_payload is null or jsonb_typeof(p_payload) <> 'object' or pg_column_size(p_payload) > 8388608 then
    raise exception 'Invalid workspace payload' using errcode = '22023';
  end if;
  if p_payload->>'calendarVersion' is distinct from 'sunday-v1' or exists (
    select 1 from jsonb_array_elements(coalesce(p_payload->'baselines','[]'::jsonb)) b
    where extract(dow from (b->>'week')::date)<>0
  ) then raise exception 'The weekly calendar has been updated. Refresh reenote before saving.' using errcode='22023'; end if;
  if p_expected_revision = 0 then
    insert into public.hours_workspaces(user_id,payload,revision) values(auth.uid(),p_payload,1)
    on conflict (user_id) do nothing returning revision into next_revision;
  else
    update public.hours_workspaces set payload=p_payload,revision=revision+1,updated_at=now()
    where user_id=auth.uid() and revision=p_expected_revision returning revision into next_revision;
  end if;
  if next_revision is null then raise exception 'Workspace changed on another device' using errcode = '40001'; end if;
  return next_revision;
end;
$$;
revoke all on function public.save_hours_workspace(bigint,jsonb) from public,anon;
grant execute on function public.save_hours_workspace(bigint,jsonb) to authenticated;

-- Optional private starting record, visible only to the matching signed-in email.
-- This table is seeded separately; no personal data is in the repository.
create table if not exists public.hours_bootstrap (
  owner_email text primary key,
  payload jsonb not null check (jsonb_typeof(payload) = 'object')
);
alter table public.hours_bootstrap enable row level security;
revoke all on public.hours_bootstrap from public,anon,authenticated;
grant select on public.hours_bootstrap to authenticated;
create policy "Read own starting record" on public.hours_bootstrap for select to authenticated
using (owner_email = lower((select auth.jwt())->>'email'));
create or replace function public.claim_hours_bootstrap()
returns void language plpgsql security invoker set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  insert into public.hours_workspaces(user_id,payload,revision)
    select auth.uid(),payload,1 from public.hours_bootstrap
    where owner_email = lower(auth.jwt()->>'email')
    on conflict (user_id) do nothing;
end;
$$;
revoke all on function public.claim_hours_bootstrap() from public,anon;
grant execute on function public.claim_hours_bootstrap() to authenticated;
commit;

