import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function response(body: Record<string, unknown>, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (request: Request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') return response({ error: 'Method not allowed' }, 405);

  const authorization = request.headers.get('Authorization');
  const url = Deno.env.get('SUPABASE_URL');
  const publicKey = Deno.env.get('SUPABASE_ANON_KEY') ?? Deno.env.get('SUPABASE_PUBLISHABLE_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!authorization || !url || !publicKey || !serviceKey) {
    return response({ error: 'Server configuration unavailable' }, 500);
  }

  const userClient = createClient(url, publicKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: { user }, error: authError } = await userClient.auth.getUser();
  if (authError || !user) return response({ error: 'Unauthorized' }, 401);

  let peer = '';
  let cleanupOnly = false;
  try {
    const body = await request.json();
    peer = typeof body.peer_id === 'string' ? body.peer_id : '';
    cleanupOnly = body.cleanup_only === true;
  } catch {
    return response({ error: 'Invalid request' }, 400);
  }
  if (!cleanupOnly && (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(peer) || peer === user.id)) {
    return response({ error: 'Invalid conversation' }, 400);
  }

  const admin = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const messageIds = new Set<string>();
  const owners = new Set<string>([user.id]);
  if (peer) owners.add(peer);
  let queueOffset = 0;
  let pendingCount = 0;
  while (true) {
    let queued = admin
      .from('chat_delete_media_queue')
      .select('message_id,peer_id')
      .eq('requester_id', user.id);
    if (peer) queued = queued.eq('peer_id', peer);
    const { data: pending, error: queueError } = await queued
      .order('queued_at')
      .order('message_id')
      .range(queueOffset, queueOffset + 999);
    if (queueError) return response({ error: 'Could not read pending attachment cleanup' }, 500);
    for (const row of pending ?? []) {
      messageIds.add(String(row.message_id));
      owners.add(String(row.peer_id));
    }
    pendingCount += pending?.length ?? 0;
    if (!pending || pending.length < 1000) break;
    queueOffset += pending.length;
  }

  if (!cleanupOnly) {
    for (const [sender, receiver] of [[user.id, peer], [peer, user.id]]) {
      let offset = 0;
      while (true) {
        const { data, error } = await admin
          .from('chat_messages')
          .select('id')
          .eq('sender_id', sender)
          .eq('receiver_id', receiver)
          .order('created_at')
          .order('id')
          .range(offset, offset + 499);
        if (error) return response({ error: 'Could not read conversation attachments' }, 500);
        for (const row of data ?? []) messageIds.add(String(row.id));
        if (!data || data.length < 500) break;
        offset += data.length;
      }
    }

    // Delete rows and reset the pair's E2EE lock atomically under the caller's JWT.
    const { error: deleteError } = await userClient.rpc('pulsepath_delete_chat', { p_peer: peer });
    if (deleteError) return response({ error: 'Could not delete conversation' }, 500);
  }

  // Storage objects use <sender>/chat_<kind>_<message-id>.<extension>.
  const ids = [...messageIds];
  const idSet = new Set(ids);
  const paths: string[] = [];
  for (const owner of owners) {
    let offset = 0;
    while (true) {
      const { data, error } = await admin.storage
        .from('chat_media')
        .list(owner, { limit: 1000, offset });
      if (error) return response({ success: true, media_cleanup_complete: false }, 200);
      const files = data ?? [];
      for (const file of files) {
        if (!file.name) continue;
        const match = /^chat_(?:photo|video|poster|voice)_([a-zA-Z0-9-]+)\.[a-z0-9]+$/i.exec(file.name);
        if (match && idSet.has(match[1])) paths.push(`${owner}/${file.name}`);
      }
      if (files.length < 1000) break;
      offset += files.length;
    }
  }

  for (let offset = 0; offset < paths.length; offset += 1000) {
    const { error } = await admin.storage.from('chat_media').remove(paths.slice(offset, offset + 1000));
    if (error) return response({ success: true, media_cleanup_complete: false }, 200);
  }
  if (pendingCount > 0) {
    let deleteJobs = admin
      .from('chat_delete_media_queue')
      .delete()
      .eq('requester_id', user.id);
    if (peer) deleteJobs = deleteJobs.eq('peer_id', peer);
    const { error } = await deleteJobs;
    if (error) return response({ success: true, media_cleanup_complete: false }, 200);
  }
  return response({ success: true, media_cleanup_complete: true, deleted_messages: messageIds.size, deleted_attachments: paths.length });
});
