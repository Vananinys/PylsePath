-- Additive shared-start protocol. No existing readiness flags authorize recording.
create table if not exists app_private.group_launch_state (
 group_id uuid primary key references public.group_rides(id) on delete cascade,
 session uuid not null default gen_random_uuid(),
 fingerprint text not null,
 phase text not null default 'gathering' check(phase in ('gathering','preparing','countdown')),
 starts_at timestamptz,
 ready jsonb not null default '{}'::jsonb,
 claims jsonb not null default '{}'::jsonb
);
alter table app_private.group_launch_state enable row level security;
revoke all on app_private.group_launch_state from public,anon,authenticated;

create or replace function app_private.group_launch_action(p_room uuid,p_action text,p_session uuid default null)
returns jsonb language plpgsql security definer set search_path='' as $body$
declare uid uuid:=auth.uid(); host uuid; fp text; peers uuid[]; ready_ids jsonb;
 s app_private.group_launch_state; answer text; total integer;
begin
 if uid is null then raise exception 'AUTH_REQUIRED'; end if;
 if p_action is null or p_action not in ('view','prepare','cancel','ready','withdraw','claim') then raise exception 'INVALID_ACTION'; end if;
 perform pg_advisory_xact_lock(91427,1);
 select g.host_id,encode(sha256(convert_to(jsonb_build_array(g.host_id,g.route_attachment,
   (select to_jsonb(c)-'departed_at' from app_private.group_coord_settings c where c.group_id=g.id),
   (select jsonb_agg(m.user_id order by m.user_id) from app_private.group_sessions m where m.group_id=g.id))::text,'UTF8')),'hex')
 into host,fp from public.group_rides g join app_private.group_sessions me on me.group_id=g.id
 where me.user_id=uid and g.id=p_room and g.closed_at is null;
 if host is null then raise exception 'ROOM_CHANGED'; end if;
 select array_agg(user_id order by user_id),count(*) into peers,total
 from app_private.group_sessions where group_id=p_room;
 insert into app_private.group_launch_state(group_id,fingerprint) values(p_room,fp) on conflict do nothing;
 select * into s from app_private.group_launch_state where group_id=p_room for update;
 if s.fingerprint<>fp then
   s.session:=gen_random_uuid(); s.fingerprint:=fp; s.phase:='gathering';
   s.ready:='{}'; s.claims:='{}'; s.starts_at:=null;
 end if;
 -- Leases expire if a prepared phone loses connectivity or leaves the foreground.
 select coalesce(jsonb_object_agg(key,value),'{}') into s.ready
 from jsonb_each(s.ready) where (value#>>'{}')::timestamptz>clock_timestamp() and key::uuid=any(peers);
 if s.phase='countdown' and ((select count(*) from jsonb_object_keys(s.ready))<total or s.starts_at<clock_timestamp()-interval '8 seconds') then
   s.phase:='preparing'; s.starts_at:=null; s.ready:='{}'; s.claims:='{}'; s.session:=gen_random_uuid();
 end if;
 if p_action in ('prepare','cancel') then
   if host<>uid then raise exception 'HOST_REQUIRED'; end if;
   if p_action='prepare' then
     if total<2 then raise exception 'PARTICIPANT_REQUIRED'; end if;
     if exists(select 1 from public.group_rides_members m where m.group_id=p_room and m.user_id=any(peers) and m.workout_state in ('active','paused','finished')) then raise exception 'WORKOUT_ALREADY_STARTED'; end if;
     -- Retries of prepare do not reset participants who already consented.
     if s.phase='gathering' then s.phase:='preparing'; end if;
   else
     s.session:=gen_random_uuid(); s.phase:='gathering'; s.ready:='{}'; s.claims:='{}'; s.starts_at:=null;
   end if;
 elsif p_action in ('ready','claim') then
   if p_session is distinct from s.session then
     -- Return the new session, requiring a fresh explicit client consent.
     null;
   elsif p_action='ready' and s.phase in ('preparing','countdown') then
     s.ready:=s.ready||jsonb_build_object(uid::text,clock_timestamp()+interval '12 seconds');
     if total>=2 and (select count(*) from jsonb_object_keys(s.ready))=total and s.phase='preparing' then
       s.phase:='countdown'; s.starts_at:=clock_timestamp()+interval '5 seconds';
     end if;
   elsif p_action='claim' and s.phase='countdown' and (select count(*) from jsonb_object_keys(s.ready))=total
      and clock_timestamp()>=s.starts_at and clock_timestamp()<=s.starts_at+interval '3 seconds' then
     s.claims:=s.claims||jsonb_build_object(uid::text,true); answer:='authorized';
   end if;
 elsif p_action='withdraw' and p_session=s.session then
   s.ready:=s.ready-uid::text;
   if s.phase='countdown' then
     s.session:=gen_random_uuid(); s.phase:='preparing'; s.ready:='{}'; s.claims:='{}'; s.starts_at:=null;
   end if;
 end if;
 update app_private.group_launch_state set session=s.session,fingerprint=s.fingerprint,
   phase=s.phase,starts_at=s.starts_at,ready=s.ready,claims=s.claims where group_id=p_room;
 select coalesce(jsonb_agg(key),'[]') into ready_ids from jsonb_each(s.ready);
 return jsonb_build_object('session',s.session,'phase',coalesce(answer,s.phase),
   'ready',ready_ids,'starts_at',s.starts_at,'server_now',clock_timestamp());
end $body$;
revoke all on function app_private.group_launch_action(uuid,text,uuid) from public,anon,authenticated;
grant execute on function app_private.group_launch_action(uuid,text,uuid) to authenticated;
create or replace function public.group_launch_action(p_room uuid,p_action text,p_session uuid default null)
returns jsonb language sql set search_path='' as $body$
 select app_private.group_launch_action(p_room,p_action,p_session)
$body$;
revoke all on function public.group_launch_action(uuid,text,uuid) from public,anon;
grant execute on function public.group_launch_action(uuid,text,uuid) to authenticated;
