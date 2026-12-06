-- Apply to an existing installation; the hourly cron job remains in place.
begin;
-- Optional native scheduler. Run after setup.sql as the project administrator.
-- No public RPC, service key or browser identity changes are introduced.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create or replace function private.fieldnotes_sunday_calendar(p_payload jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare rows jsonb; through_date date; result jsonb;
begin
 select coalesce(jsonb_agg(b||jsonb_build_object('week',((b->>'week')::date-extract(dow from (b->>'week')::date)::integer)::text) order by ord),'[]'::jsonb)
 into rows from jsonb_array_elements(coalesce(p_payload->'baselines','[]'::jsonb)) with ordinality as x(b,ord);
 if exists(select 1 from jsonb_array_elements(rows) b group by b->>'week' having count(*)>1) then
  raise exception 'Two weekly records fall in the same Sunday–Thursday week. Review them before saving.' using errcode='22023';
 end if;
 result:=jsonb_set(jsonb_set(p_payload,'{baselines}',rows),'{calendarVersion}','"sunday-v1"'::jsonb);
 if p_payload->>'updatedThrough' is not null then
  through_date:=(p_payload->>'updatedThrough')::date;
  result:=jsonb_set(result,'{updatedThrough}',to_jsonb((through_date-extract(dow from through_date)::integer)::text));
 end if;
 return result;
end;
$$;
revoke all on function private.fieldnotes_sunday_calendar(jsonb) from public,anon,authenticated;

create or replace function private.fieldnotes_apply_weekly_schedule(p_payload jsonb,p_as_of timestamptz)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare
 s jsonb := p_payload->'weeklySchedule';
 records jsonb := coalesce(p_payload->'baselines','[]'::jsonb);
 local_now timestamp := p_as_of at time zone 'America/New_York';
 starts date; w date; closes date; close_day integer; close_hour integer;
 therapy numeric; other_hours numeric; supervision numeric;
 i integer := 0; last_added text;
begin
 p_payload:=private.fieldnotes_sunday_calendar(p_payload);
 records:=p_payload->'baselines';
 if s is null or s->>'enabled' is distinct from 'true' then return p_payload; end if;
 starts := (s->>'startDate')::date;
 close_day := (s->>'closeDay')::integer;
 close_hour := (s->>'closeHour')::integer;
 therapy := (s->>'therapy')::numeric;
 other_hours := (s->>'other')::numeric;
 supervision := (s->>'supervision')::numeric;
 if starts is null or close_day is null or close_hour is null or therapy is null or other_hours is null or supervision is null
    or close_day not between 0 and 6 or close_hour not between 0 and 23
    or least(therapy,other_hours,supervision)<0 or supervision>other_hours or therapy+other_hours>168
    or jsonb_typeof(records)<>'array' then return p_payload; end if;
 w := starts-extract(dow from starts)::integer;
 while w<=local_now::date and i<1000 and jsonb_array_length(records)<1000 loop
  closes := w+close_day;
  if closes>=starts and (closes<local_now::date or (closes=local_now::date and extract(hour from local_now)>=close_hour))
     and not exists(select 1 from jsonb_array_elements(records) r where r->>'week'=w::text) then
   records := records || jsonb_build_array(jsonb_build_object(
    'id','weekly-'||w::text,'week',w::text,'therapy',therapy,
    'other',other_hours-supervision,'supervision',supervision,
    'notes',coalesce(nullif(s->>'notes',''),'Recorded from recurring weekly schedule.'),
    'source','recurring','reviewed',false));
   last_added := w::text;
  end if;
  w:=w+7; i:=i+1;
 end loop;
 if last_added is null then return p_payload; end if;
 return jsonb_set(jsonb_set(p_payload,'{baselines}',records),'{updatedThrough}',to_jsonb(last_added));
exception when invalid_text_representation or datetime_field_overflow or invalid_datetime_format or numeric_value_out_of_range then
 return p_payload;
end;
$$;
revoke all on function private.fieldnotes_apply_weekly_schedule(jsonb,timestamptz) from public,anon,authenticated;

create or replace function private.fieldnotes_sync_weekly_hours()
returns integer language plpgsql security invoker set search_path = '' as $$
declare r record; next_payload jsonb; changed integer:=0;
begin
 for r in select user_id,payload from public.hours_workspaces
  where payload#>>'{weeklySchedule,enabled}'='true' for update skip locked loop
  next_payload:=private.fieldnotes_apply_weekly_schedule(r.payload,now());
  if next_payload is distinct from r.payload then
   update public.hours_workspaces set payload=next_payload,revision=revision+1,updated_at=now() where user_id=r.user_id;
   changed:=changed+1;
  end if;
 end loop;
 for r in select owner_email,payload from public.hours_bootstrap
  where payload#>>'{weeklySchedule,enabled}'='true' for update skip locked loop
  next_payload:=private.fieldnotes_apply_weekly_schedule(r.payload,now());
  if next_payload is distinct from r.payload then
   update public.hours_bootstrap set payload=next_payload where owner_email=r.owner_email;
  end if;
 end loop;
 return changed;
end;
$$;
revoke all on function private.fieldnotes_sync_weekly_hours() from public,anon,authenticated;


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


-- Relabel every historical week, retaining hours, IDs, notes and exceptions.
update public.hours_workspaces set payload=private.fieldnotes_sunday_calendar(payload),revision=revision+1,updated_at=now()
where payload is distinct from private.fieldnotes_sunday_calendar(payload);
update public.hours_bootstrap set payload=private.fieldnotes_sunday_calendar(payload)
where payload is distinct from private.fieldnotes_sunday_calendar(payload);

commit;
