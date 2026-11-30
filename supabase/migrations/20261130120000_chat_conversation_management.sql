-- A participant can erase a complete direct conversation. Serialize with the
-- E2EE insert trigger so a concurrent send cannot survive the reset.
create or replace function public.pulsepath_delete_chat(p_peer uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner uuid := auth.uid();
begin
  if v_owner is null or p_peer is null or p_peer = v_owner then
    raise exception 'CHAT_INVALID_PARTICIPANTS' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
    least(v_owner, p_peer)::text || ':' || greatest(v_owner, p_peer)::text,
    90842
  ));

  delete from public.chat_messages
   where (sender_id = v_owner and receiver_id = p_peer)
      or (sender_id = p_peer and receiver_id = v_owner);

  delete from public.chat_e2ee_conversations
   where low_user = least(v_owner, p_peer)
     and high_user = greatest(v_owner, p_peer);
end;
$$;

revoke all on function public.pulsepath_delete_chat(uuid) from public, anon;
grant execute on function public.pulsepath_delete_chat(uuid) to authenticated;

do $$
begin
  if has_function_privilege('anon', 'public.pulsepath_delete_chat(uuid)', 'EXECUTE')
     or not has_function_privilege('authenticated', 'public.pulsepath_delete_chat(uuid)', 'EXECUTE') then
    raise exception 'Chat deletion RPC grants are invalid';
  end if;
end;
$$;
