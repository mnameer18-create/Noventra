// Entry point of the Noventra AI service. The AI key stays here, in the Supabase secret OPENAI_API_KEY; the browser never sees it.
import { createClient } from 'npm:@supabase/supabase-js@2.89.0';
import { PRICES, run, type Begin, type Source } from './core.ts';

const env = (k: string, d = '') => (Deno.env.get(k) ?? '').trim() || d;
const allowed = env('NOVENTRA_APP_URLS', 'https://mnameer18-create.github.io/Noventra/').split(',').map((u) => u.trim()).filter(Boolean);
Deno.serve(async (req) => {
  const origin = req.headers.get('origin') ?? '';
  const cors = {
    'Access-Control-Allow-Origin': allowed.some((u) => new URL(u).origin === origin) ? origin : new URL(allowed[0]).origin,
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS', Vary: 'Origin',
  };
  const reply = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });
  if (req.method === 'OPTIONS') return new Response(null, { headers: cors });
  if (req.method !== 'POST') return reply(405, { error: 'Use POST' });
  let body: { task?: unknown; input?: unknown };
  try { const t = await req.text(); if (t.length > 20000) return reply(413, { error: 'The request is too long' }); body = JSON.parse(t); } catch { return reply(400, { error: 'Invalid request' }); }
  const url = env('SUPABASE_URL'), off = { auth: { persistSession: false } };
  const asUser = createClient(url, env('SUPABASE_ANON_KEY'), { global: { headers: { Authorization: req.headers.get('authorization') ?? '' } }, ...off });
  const service = createClient(url, env('SUPABASE_SERVICE_ROLE_KEY'), off);
  const r = await run(body, {
    begin: async (task, input) => { const { data, error } = await asUser.rpc('ai_begin_v1', { p_task: task, p_input: input }); return { data: data as Begin | null, error: error?.message ?? null }; },
    search: async (id, words) => { const { data, error } = await asUser.rpc('ai_search_v1', { p_request_id: id, p_terms: words }); if (error) console.error('ai search failed', error.message); return error ? null : data as Source[]; },
    finish: async (args) => (await service.rpc('ai_finish_v1', args)).error?.message ?? null,
  }, { key: env('OPENAI_API_KEY'), base: env('AI_BASE_URL', 'https://api.openai.com').replace(/\/+$/, ''), strong: env('AI_MODEL_STRONG', 'gpt-6.2-sol'), fast: env('AI_MODEL_FAST', 'gpt-6-luna'), prices: PRICES, timeoutMs: 110000 });
  return reply(r.status, r.body);
});
