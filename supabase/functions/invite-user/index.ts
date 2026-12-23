// Creates an account and returns a one-time link where the person chooses a password.
// The administrator check, the "already exists" check and the audit record are done by the database, as the signed-in administrator.
import { createClient } from 'npm:@supabase/supabase-js@2.89.0';

const allowed = (Deno.env.get('NOVENTRA_APP_URLS') ?? 'https://mnameer18-create.github.io/Noventra/').split(',').map((u) => u.trim()).filter(Boolean);
Deno.serve(async (req) => {
  const origin = req.headers.get('origin') ?? '';
  const cors = {
    'Access-Control-Allow-Origin': allowed.some((u) => new URL(u).origin === origin) ? origin : new URL(allowed[0]).origin,
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS', Vary: 'Origin',
  };
  const reply = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });
  if (req.method !== 'POST') return reply(405, { error: 'Use POST' });
  const auth = req.headers.get('authorization') ?? '';
  let body: { email?: unknown; redirect_to?: unknown };
  try { body = await req.json(); } catch { return reply(400, { error: 'Invalid request' }); }
  const redirect = allowed.find((u) => u === body.redirect_to);
  if (!redirect) return reply(400, { error: 'This Noventra address is not registered for invitations' });
  const url = Deno.env.get('SUPABASE_URL')!;
  const asUser = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
  const { data, error } = await asUser.rpc('record_user_invitation_v1', { p_email: String(body.email ?? '') });
  if (error) return reply(403, { error: error.message });
  const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const link = await admin.auth.admin.generateLink({ type: data.link_type === 'recovery' ? 'recovery' : 'invite', email: data.email, options: { redirectTo: redirect } });
  if (link.error) { console.error('invite failed', link.error.code); return reply(500, { error: 'The account could not be created. Please try again.' }); }
  return reply(200, { link: link.data.properties.action_link });
});
