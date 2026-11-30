begin;

-- SECURITY INVOKER keeps user_presence RLS (privacy + MFA) in force.
-- Missing/hidden rows return no timestamps and an offline decision.
create or replace function public.get_presence_snapshot(p_user_ids uuid[])
returns table (
  user_id uuid,
  is_online boolean,
  last_seen timestamptz,
  updated_at timestamptz,
  server_now timestamptz,
  online_for_ms bigint
)
language plpgsql
stable
security invoker
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Authentication required' using errcode = '42501';
  end if;
  if coalesce(cardinality(p_user_ids), 0) > 300 then
    raise exception 'At most 300 user ids are allowed' using errcode = '22023';
  end if;

  return query
  with requested as (
    select distinct unnest(p_user_ids) as id
  ), snapshots as (
    select r.id, p.last_seen, p.updated_at,
      coalesce(p.is_online, false)
        and p.updated_at <= statement_timestamp()
        and p.updated_at + interval '90 seconds' > statement_timestamp()
        as fresh
    from requested r
    left join public.user_presence p on p.user_id = r.id
    where r.id is not null
  )
  select s.id, coalesce(s.fresh, false), s.last_seen, s.updated_at,
    statement_timestamp(),
    case when s.fresh then greatest(0, least(90000,
      floor(extract(epoch from (
        s.updated_at + interval '90 seconds' - statement_timestamp()
      )) * 1000)::bigint
    )) else 0::bigint end
  from snapshots s;
end;
$$;

revoke all on function public.get_presence_snapshot(uuid[]) from public, anon;
grant execute on function public.get_presence_snapshot(uuid[]) to authenticated;

commit;
