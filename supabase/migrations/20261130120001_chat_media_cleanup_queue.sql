create table if not exists public.chat_delete_media_queue (
  requester_id uuid not null references auth.users(id) on delete cascade,
  peer_id uuid not null references auth.users(id) on delete cascade,
  message_id text not null,
  queued_at timestamptz not null default now(),
  primary key (requester_id, peer_id, message_id),
  check (requester_id <> peer_id)
);

alter table public.chat_delete_media_queue enable row level security;
revoke all on table public.chat_delete_media_queue from public, anon, authenticated;
grant select, delete on table public.chat_delete_media_queue to service_role;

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

  insert into public.chat_delete_media_queue(requester_id, peer_id, message_id)
  select v_owner, p_peer, m.id::text
    from public.chat_messages m
   where (m.sender_id = v_owner and m.receiver_id = p_peer)
      or (m.sender_id = p_peer and m.receiver_id = v_owner)
  on conflict do nothing;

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
  if has_table_privilege('authenticated', 'public.chat_delete_media_queue', 'SELECT')
     or has_table_privilege('anon', 'public.chat_delete_media_queue', 'SELECT')
     or not has_table_privilege('service_role', 'public.chat_delete_media_queue', 'SELECT') then
    raise exception 'Chat media cleanup queue grants are invalid';
  end if;
end;
$$;
