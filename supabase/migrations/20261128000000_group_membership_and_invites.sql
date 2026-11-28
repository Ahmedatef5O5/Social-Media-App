-- Apply in the Supabase SQL editor before releasing the Flutter update.
BEGIN;

CREATE SCHEMA IF NOT EXISTS membership_internal;
REVOKE ALL ON SCHEMA membership_internal FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA membership_internal TO authenticated;

-- Keep the existing insert policy's block check outside recursive RLS evaluation.
CREATE OR REPLACE FUNCTION membership_internal.can_add_member(gid uuid, uid uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT auth.uid() IS NOT NULL AND
    (public.is_active_group_admin(gid, auth.uid()) OR
     EXISTS (SELECT 1 FROM public.groups g WHERE g.id = gid AND g.created_by = auth.uid()))
    AND NOT EXISTS (SELECT 1 FROM public.group_members m
                    WHERE m.group_id = gid AND m.user_id = uid AND m.is_blocked);
$$;
REVOKE ALL ON FUNCTION membership_internal.can_add_member(uuid,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION membership_internal.can_add_member(uuid,uuid) TO authenticated;

ALTER POLICY "Self join or active admin can add members" ON public.group_members
  TO authenticated WITH CHECK (membership_internal.can_add_member(group_id, user_id));
-- Self joins use the validated invite or approval RPCs.

CREATE OR REPLACE FUNCTION public.add_group_members_v2(p_group_id uuid, p_user_ids uuid[])
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  uid uuid;
  actor_name text;
  target_name text;
  changed uuid;
  existing public.group_members%ROWTYPE;
  added uuid[] := '{}';
  already_active uuid[] := '{}';
  failed uuid[] := '{}';
BEGIN
  IF actor IS NULL OR NOT public.mfa_aal_satisfied()
     OR public.is_user_suspended(actor)
     OR NOT public.is_active_group_admin(p_group_id, actor) THEN
    RAISE EXCEPTION 'Cannot manage group members' USING ERRCODE = '42501';
  END IF;
  SELECT u.name INTO actor_name FROM public.users u WHERE u.id = actor;
  FOR uid IN SELECT DISTINCT x FROM unnest(p_user_ids) x ORDER BY x LOOP
    SELECT u.name INTO target_name FROM public.users u WHERE u.id = uid AND u.is_deleted IS NOT TRUE AND u.deleted_at IS NULL;
    IF NOT FOUND THEN
      failed := array_append(failed, uid);
      CONTINUE;
    END IF;
    SELECT m.* INTO existing FROM public.group_members m
      WHERE m.group_id = p_group_id AND m.user_id = uid FOR UPDATE;
    IF NOT FOUND THEN
      INSERT INTO public.group_members(group_id,user_id,role,membership_status)
        VALUES(p_group_id,uid,'member','active')
        ON CONFLICT (group_id,user_id) DO NOTHING RETURNING user_id INTO changed;
      IF changed IS NULL THEN
        SELECT m.* INTO STRICT existing FROM public.group_members m
          WHERE m.group_id = p_group_id AND m.user_id = uid FOR UPDATE;
      END IF;
    END IF;
    IF existing.is_blocked THEN
      failed := array_append(failed, uid);
      CONTINUE;
    ELSIF existing.membership_status = 'active' THEN
      already_active := array_append(already_active, uid);
      CONTINUE;
    ELSIF existing.id IS NOT NULL THEN
      UPDATE public.group_members SET role='member', membership_status='active',
        left_at=NULL, joined_at=now() WHERE id=existing.id RETURNING user_id INTO STRICT changed;
    END IF;
    INSERT INTO public.group_messages(group_id,sender_id,sender_name,message_type,
        message_text,target_id,target_name,system_event_data)
    VALUES(p_group_id,actor,coalesce(actor_name,'Someone'),'system_event',
        coalesce(actor_name,'Someone') || ' added ' || coalesce(target_name,'Unknown'),uid,target_name,
        jsonb_build_object('type','member_added','actor_id',actor,'actor_name',actor_name,
                           'target_id',uid,'target_name',target_name));
    added := array_append(added, uid);
  END LOOP;
  RETURN jsonb_build_object('added',added,'already_active',already_active,'failed',failed);
END;
$$;

-- Both invite endpoints share validation. Old clients still publish their own event.
CREATE OR REPLACE FUNCTION membership_internal.join_invite(hash text, emit_event boolean)
RETURNS TABLE(id uuid,name text,avatar_url text,title text,created_by uuid,created_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE
  actor uuid := auth.uid();
  gid uuid;
  joined uuid;
  actor_name text;
  member public.group_members%ROWTYPE;
BEGIN
  IF actor IS NULL THEN RAISE EXCEPTION 'Not authenticated' USING ERRCODE='28000'; END IF;
  IF NOT public.mfa_aal_satisfied() OR public.is_user_suspended(actor)
     OR NOT EXISTS (SELECT 1 FROM public.users u WHERE u.id=actor AND u.is_deleted IS NOT TRUE AND u.deleted_at IS NULL) THEN
    RAISE EXCEPTION 'Account unavailable' USING ERRCODE='42501';
  END IF;
  PERFORM public._enforce_invite_rate_limit(actor);
  SELECT g.id INTO gid FROM public.groups g WHERE g.invite_hash=hash
    AND (g.invite_expires_at IS NULL OR g.invite_expires_at > now()) FOR NO KEY UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Invalid invite' USING ERRCODE='P0002'; END IF;

  INSERT INTO public.group_members(group_id,user_id,role,membership_status)
    VALUES(gid,actor,'member','active') ON CONFLICT (group_id,user_id) DO NOTHING
    RETURNING user_id INTO joined;
  IF joined IS NULL THEN
    SELECT m.* INTO STRICT member FROM public.group_members m
      WHERE m.group_id=gid AND m.user_id=actor FOR UPDATE;
    IF member.is_blocked OR member.membership_status='removed' THEN
      RAISE EXCEPTION 'Cannot join this group' USING ERRCODE='42501';
    ELSIF member.membership_status <> 'active' THEN
      UPDATE public.group_members m SET membership_status='active',joined_at=now(),left_at=NULL
        WHERE m.id=member.id RETURNING m.user_id INTO joined;
    END IF;
  END IF;
  IF joined IS NOT NULL THEN
    UPDATE public.groups g SET invite_join_count=coalesce(g.invite_join_count,0)+1 WHERE g.id=gid;
    IF emit_event THEN
      SELECT coalesce(u.name,'Someone') INTO STRICT actor_name FROM public.users u WHERE u.id=actor;
      INSERT INTO public.group_messages(group_id,sender_id,sender_name,message_type,message_text,system_event_data)
        VALUES(gid,actor,actor_name,'system_event',actor_name || ' joined via invite link',
          jsonb_build_object('type','member_joined_via_invite','actor_id',actor,'actor_name',actor_name));
    END IF;
  END IF;
  RETURN QUERY SELECT g.id,g.name,g.avatar_url,g.title,g.created_by,g.created_at
    FROM public.groups g WHERE g.id=gid;
END;
$$;
REVOKE ALL ON FUNCTION membership_internal.join_invite(text,boolean) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.join_group_via_invite(p_invite_hash text)
RETURNS TABLE(id uuid,name text,avatar_url text,title text,created_by uuid,created_at timestamptz)
LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$ SELECT * FROM membership_internal.join_invite(p_invite_hash,false) $$;

CREATE OR REPLACE FUNCTION public.join_group_via_invite_v2(p_invite_hash text)
RETURNS TABLE(id uuid,name text,avatar_url text,title text,created_by uuid,created_at timestamptz)
LANGUAGE sql SECURITY DEFINER SET search_path = ''
AS $$ SELECT * FROM membership_internal.join_invite(p_invite_hash,true) $$;

REVOKE ALL ON FUNCTION public.add_group_members_v2(uuid,uuid[]),
  public.join_group_via_invite(text),public.join_group_via_invite_v2(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_group_members_v2(uuid,uuid[]),
  public.join_group_via_invite(text),public.join_group_via_invite_v2(text) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
