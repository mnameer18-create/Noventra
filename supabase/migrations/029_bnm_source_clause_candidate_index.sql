-- 029 — Deterministic candidate S/G clause-marker index (NOT verified clauses).
-- Regex matches prefix S/G and numeric clause at the start of source lines.
-- Incomplete for tables, appendix text, unnumbered material and differently formatted policies.
begin;
create table if not exists public.bnm_source_clause_candidates (
 id bigint generated always as identity primary key,
 document_id uuid not null references public.bnm_source_documents(id) on delete restrict,
 pdf_page integer not null check (pdf_page > 0),
 classification text not null check (classification in ('S','G')),
 clause_number text not null,
 review_status text not null default 'candidate_unverified'
   check (review_status in ('candidate_unverified','confirmed','rejected')),
 extraction_method text not null default 'sg_numeric_prefix',
 created_at timestamptz not null default now(),
 unique(document_id,clause_number,pdf_page)
);
create index if not exists bnm_source_clause_candidates_document_index
 on public.bnm_source_clause_candidates(document_id,pdf_page,clause_number);
alter table public.bnm_source_clause_candidates enable row level security;
revoke all on public.bnm_source_clause_candidates from public,anon,authenticated;
grant select,insert,update,delete on public.bnm_source_clause_candidates to service_role;
grant usage,select on sequence public.bnm_source_clause_candidates_id_seq to service_role;
comment on table public.bnm_source_clause_candidates is 'UNVERIFIED S/G numbered marker proposals, not exhaustive regulatory clauses, and not acceptable for gap conclusions.';
insert into public.bnm_source_clause_candidates (document_id,pdf_page,classification,clause_number)
select distinct p.document_id,p.pdf_page,(m.parts)[1]::text,(m.parts)[2]::text
from public.bnm_source_pages p
cross join lateral regexp_matches(
 p.extracted_text,
 '(?m)^[[:blank:]]*([SG])[[:blank:]]+([0-9]+[.][0-9]+[[:alpha:]]?)([[:blank:]]|$)',
 'g'
) m(parts)
on conflict (document_id,clause_number,pdf_page) do nothing;
commit;
