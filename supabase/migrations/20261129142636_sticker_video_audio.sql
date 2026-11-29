-- Video stickers share the existing sticker message and pack contracts.
-- Deploy before enabling video uploads in clients. This migration has not
-- been applied to the hosted database.

alter table public.stickers
  add column media_type text not null default 'image',
  add column duration_ms integer,
  add column thumbnail_url text,
  add column has_audio boolean;

alter table public.stickers
  add constraint stickers_media_type_check
    check (media_type in ('image', 'video')),
  add constraint stickers_video_metadata_check
    check (
      (media_type = 'image' and duration_ms is null)
      or
      (media_type = 'video' and duration_ms between 1 and 45000
       and nullif(thumbnail_url, '') is not null)
    );

-- A stable identity for official packs. Existing official packs remain NULL
-- until an operator supplies their ID on the first sync.
alter table public.sticker_packs add column official_key text;
alter table public.sticker_packs add constraint sticker_packs_official_key_check
  check (official_key is null or (owner_id is null and length(trim(official_key)) > 0));
create unique index sticker_packs_official_key_unique
  on public.sticker_packs (official_key)
  where official_key is not null;

-- Both *_select_all policies are permissive SELECT true for authenticated
-- users. They override the narrower visible-pack policy. Keep the existing
-- visible-pack policies and restrictive MFA policies.
drop policy if exists sticker_packs_select_all on public.sticker_packs;
drop policy if exists stickers_select_all on public.stickers;

create or replace function public.create_user_sticker_pack(
  p_title text,
  p_privacy_level public.sticker_pack_privacy,
  p_stickers jsonb,
  p_friend_ids uuid[] default null::uuid[]
)
returns public.sticker_packs
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_owner uuid := auth.uid();
  v_pack public.sticker_packs;
  v_sticker_count integer;
  v_cover_url text;
  v_total_size bigint;
  v_has_animated boolean;
  v_sticker jsonb;
  v_media_type text;
  v_duration_ms integer;
begin
  if v_owner is null then
    raise exception 'AUTH_REQUIRED: you must be signed in to create a sticker pack';
  end if;
  if p_stickers is null or pg_catalog.jsonb_typeof(p_stickers) <> 'array' then
    raise exception 'INVALID_STICKERS: expected an array';
  end if;

  v_sticker_count := pg_catalog.jsonb_array_length(p_stickers);
  if v_sticker_count = 0 then
    raise exception 'EMPTY_PACK: a pack needs at least one sticker';
  end if;
  if v_sticker_count > 20 then
    raise exception 'STICKER_QUOTA_EXCEEDED: a pack can contain at most 20 stickers.';
  end if;
  if p_privacy_level = 'friends'
     and (p_friend_ids is null or pg_catalog.array_length(p_friend_ids, 1) is null) then
    raise exception 'FRIENDS_REQUIRED: pick at least one friend for a "friends" pack';
  end if;

  select coalesce(pg_catalog.sum((s->>'size_bytes')::bigint), 0)
    into v_total_size
    from pg_catalog.jsonb_array_elements(p_stickers) s;
  if v_total_size < 0 or v_total_size > 25 * 1024 * 1024 then
    raise exception 'STICKER_SIZE_EXCEEDED: a pack can contain at most 25 MiB';
  end if;

  for v_sticker in select * from pg_catalog.jsonb_array_elements(p_stickers) loop
    v_media_type := coalesce(v_sticker->>'media_type', 'image');
    if v_media_type not in ('image', 'video')
       or nullif(v_sticker->>'image_url', '') is null
       or coalesce((v_sticker->>'size_bytes')::bigint, 0) < 0 then
      raise exception 'INVALID_STICKER: invalid sticker metadata';
    end if;
    if v_media_type = 'video' then
      v_duration_ms := (v_sticker->>'duration_ms')::integer;
      if v_duration_ms is null or v_duration_ms not between 1 and 45000
         or nullif(v_sticker->>'thumbnail_url', '') is null then
        raise exception 'INVALID_VIDEO_STICKER: duration or poster is missing';
      end if;
    end if;
  end loop;

  v_cover_url := coalesce(
    nullif(p_stickers->0->>'thumbnail_url', ''),
    p_stickers->0->>'image_url'
  );

  select coalesce(pg_catalog.bool_or(
    coalesce((s->>'is_animated')::boolean, false)
    or coalesce(s->>'media_type', 'image') = 'video'
  ), false) into v_has_animated
  from pg_catalog.jsonb_array_elements(p_stickers) s;

  insert into public.sticker_packs (
    title, cover_url, sticker_count, sort_order, owner_id,
    privacy_level, total_size_bytes, has_animated
  ) values (
    p_title, v_cover_url, v_sticker_count, 0, v_owner,
    p_privacy_level, v_total_size, v_has_animated
  ) returning * into v_pack;

  insert into public.stickers (
    pack_id, image_url, sort_order, is_animated, format, size_bytes,
    media_type, duration_ms, thumbnail_url, has_audio
  )
  select
    v_pack.id,
    s->>'image_url',
    ordinality - 1,
    coalesce((s->>'is_animated')::boolean, false),
    s->>'format',
    coalesce((s->>'size_bytes')::bigint, 0),
    coalesce(s->>'media_type', 'image'),
    (s->>'duration_ms')::integer,
    s->>'thumbnail_url',
    (s->>'has_audio')::boolean
  from pg_catalog.jsonb_array_elements(p_stickers)
       with ordinality as t(s, ordinality);

  if p_privacy_level = 'friends' then
    insert into public.sticker_pack_shares (pack_id, shared_with_user_id)
    select v_pack.id, uid
    from pg_catalog.unnest(p_friend_ids) as uid
    on conflict (pack_id, shared_with_user_id) do nothing;
  end if;

  return v_pack;
end;
$function$;

-- Called only by the official sync script with a service-role client.
-- One RPC invocation is one database transaction: a failed insert leaves
-- the previous official pack and its stickers untouched.
create function public.sync_official_sticker_pack(
  p_key text,
  p_title text,
  p_stickers jsonb,
  p_legacy_pack_id uuid default null::uuid
)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_old_id uuid;
  v_new_id uuid;
  v_count integer;
  v_total_size bigint;
  v_cover text;
  v_has_animated boolean;
begin
  if nullif(pg_catalog.btrim(p_key), '') is null
     or nullif(pg_catalog.btrim(p_title), '') is null
     or p_stickers is null
     or pg_catalog.jsonb_typeof(p_stickers) <> 'array' then
    raise exception 'INVALID_OFFICIAL_PACK';
  end if;
  v_count := pg_catalog.jsonb_array_length(p_stickers);
  if v_count = 0 then
    raise exception 'EMPTY_OFFICIAL_PACK';
  end if;
  -- Prevent two concurrent syncs of the same key from staging duplicates.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_key, 391)
  );
  select id into v_old_id from public.sticker_packs
    where official_key = p_key and owner_id is null for update;
  if p_legacy_pack_id is not null then
    if v_old_id is not null and v_old_id <> p_legacy_pack_id then
      raise exception 'OFFICIAL_PACK_KEY_CONFLICT';
    end if;
    select id into v_old_id from public.sticker_packs
      where id = p_legacy_pack_id and owner_id is null
        and (official_key is null or official_key = p_key)
      for update;
    if v_old_id is null then
      raise exception 'LEGACY_OFFICIAL_PACK_NOT_FOUND';
    end if;
  end if;

  select coalesce(pg_catalog.sum((s->>'size_bytes')::bigint), 0),
         coalesce(pg_catalog.bool_or(
           coalesce((s->>'is_animated')::boolean, false)
           or coalesce(s->>'media_type', 'image') = 'video'
         ), false)
    into v_total_size, v_has_animated
    from pg_catalog.jsonb_array_elements(p_stickers) s;
  v_cover := coalesce(
    nullif(p_stickers->0->>'thumbnail_url', ''),
    p_stickers->0->>'image_url'
  );
  if nullif(v_cover, '') is null then
    raise exception 'OFFICIAL_COVER_MISSING';
  end if;

  insert into public.sticker_packs (
    title, cover_url, sticker_count, total_size_bytes, has_animated,
    sort_order, owner_id, privacy_level
  ) values (
    p_title, v_cover, v_count, v_total_size, v_has_animated,
    0, null, 'public'
  ) returning id into v_new_id;

  insert into public.stickers (
    pack_id, image_url, sort_order, is_animated, format, size_bytes,
    media_type, duration_ms, thumbnail_url, has_audio
  )
  select v_new_id, s->>'image_url', ordinality - 1,
         coalesce((s->>'is_animated')::boolean, false),
         s->>'format', coalesce((s->>'size_bytes')::bigint, 0),
         coalesce(s->>'media_type', 'image'),
         (s->>'duration_ms')::integer,
         s->>'thumbnail_url', (s->>'has_audio')::boolean
  from pg_catalog.jsonb_array_elements(p_stickers)
       with ordinality as t(s, ordinality);

  if v_old_id is not null then
    delete from public.sticker_packs where id = v_old_id and owner_id is null;
  end if;
  update public.sticker_packs set official_key = p_key where id = v_new_id;
  return v_new_id;
end;
$function$;

revoke all on function public.sync_official_sticker_pack(text, text, jsonb, uuid)
  from public, anon, authenticated;
grant execute on function public.sync_official_sticker_pack(text, text, jsonb, uuid)
  to service_role;
