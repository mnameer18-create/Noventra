// RETIRED on 24 Dec 2026 (finding B-18). The app has not used this function since Phase 10.
// It accepted any signed-in account and forwarded the question to n8n. It now answers "retired" and forwards nothing.
// The earlier code is in the git history of this file.
Deno.serve(() => new Response(JSON.stringify({ error: 'This function is retired' }), { status: 410, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } }));
