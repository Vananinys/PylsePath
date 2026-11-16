-- Synthetic fixtures only; always rollback. No messages, invitations or rides
-- are created through application side effects. Inspect triggers before reruns.
begin;
do $test$
declare
 a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 v jsonb; nonce uuid; denied boolean:=false;
begin
 insert into auth.users(id) values(a),(b);
 insert into public.group_rides(id,host_id,code)
 values(g,a,substr(replace(g::text,'-',''),1,12));
 insert into app_private.group_sessions(user_id,group_id) values(a,g),(b,g);
 insert into public.group_rides_members(group_id,user_id) values(g,a),(g,b);
 perform set_config('request.jwt.claim.sub',b::text,true);
 begin
   perform public.group_launch_action(g,'prepare');
 exception when others then
   if sqlerrm='HOST_REQUIRED' then denied:=true; else raise; end if;
 end;
 if not denied then raise exception 'nonhost allowed'; end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 v:=public.group_launch_action(g,'view');
 if v->>'phase'<>'gathering' then raise exception 'view failed'; end if;
 v:=public.group_launch_action(g,'prepare'); nonce:=(v->>'session')::uuid;
 v:=public.group_launch_action(g,'ready',nonce);
 if v->>'phase'<>'preparing' then raise exception 'early start'; end if;
 perform set_config('request.jwt.claim.sub',b::text,true);
 v:=public.group_launch_action(g,'ready',nonce);
 if v->>'phase'<>'countdown' then raise exception 'missing countdown'; end if;
 v:=public.group_launch_action(g,'claim',nonce);
 if v->>'phase'='authorized' then raise exception 'early permission'; end if;
 update app_private.group_launch_state set starts_at=clock_timestamp()-interval '1 second' where group_id=g;
 v:=public.group_launch_action(g,'claim',nonce);
 if v->>'phase'<>'authorized' then raise exception 'missing permission'; end if;
 v:=public.group_launch_action(g,'withdraw',nonce);
 if v->>'phase'<>'preparing' or v->>'session'=nonce::text then raise exception 'withdraw failed'; end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 v:=public.group_launch_action(g,'ready',nonce);
 if jsonb_array_length(v->'ready')<>0 then raise exception 'stale consent'; end if;
 nonce:=(v->>'session')::uuid;
 perform public.group_launch_action(g,'ready',nonce);
 perform set_config('request.jwt.claim.sub',b::text,true);
 perform public.group_launch_action(g,'ready',nonce);
 update app_private.group_launch_state
 set ready=jsonb_set(ready,array[a::text],to_jsonb(clock_timestamp()-interval '1 second')) where group_id=g;
 v:=public.group_launch_action(g,'claim',nonce);
 if v->>'phase'='authorized' or v->>'session'=nonce::text then raise exception 'expired lease accepted'; end if;
 nonce:=(v->>'session')::uuid;
 update public.group_rides set route_attachment=jsonb_build_object('fixture_changed',true) where id=g;
 v:=public.group_launch_action(g,'ready',nonce);
 if v->>'session'=nonce::text or jsonb_array_length(v->'ready')<>0 then raise exception 'plan change accepted'; end if;
 denied:=false;
 perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
 begin
   perform public.group_launch_action(g,'view');
 exception when others then
   if sqlerrm='ROOM_CHANGED' then denied:=true; else raise; end if;
 end;
 if not denied then raise exception 'outsider allowed'; end if;
end $test$;
rollback;
select 'PASS; synthetic fixtures rolled back' as group_launch_verification;
