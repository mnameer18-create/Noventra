-- 027 — BNM Regulatory Source Staging (source pages, not approved clauses)
-- Captures immutable page-indexed PDF text for reconciliation before a human-reviewed
-- promotion to regulatory_documents / regulatory_clauses. No client-facing access.
-- Excludes restricted MCIPD pending document-handling authorisation.
begin;
create table if not exists public.bnm_source_documents (
 id uuid primary key default gen_random_uuid(),
 document_key text not null unique,
 title text not null,
 issue_date date,
 pdf_pages integer not null check (pdf_pages > 0),
 source_sha256 text not null unique check (length(source_sha256) = 64),
 source_file text not null,
 ingestion_status text not null default 'staging_unverified'
   check (ingestion_status in ('staging_unverified','quality_review','quality_passed','rejected')),
 expected_page_count integer not null check (expected_page_count > 0),
 completeness_note text not null default 'PDF page text extracted; tables, figures and every clause await source verification.',
 source_pdf_stored boolean not null default false,
 created_at timestamptz not null default now(),
 constraint bnm_source_page_count_match check (pdf_pages = expected_page_count)
);
create table if not exists public.bnm_source_pages (
 id bigint generated always as identity primary key,
 document_id uuid not null references public.bnm_source_documents(id) on delete restrict,
 pdf_page integer not null check (pdf_page > 0),
 extracted_text text not null,
 text_sha256 text not null check (length(text_sha256) = 64),
 qa_status text not null default 'not_verified'
   check (qa_status in ('not_verified','requires_manual_review','verified')),
 extraction_method text not null default 'pdf_text_layer',
 created_at timestamptz not null default now(),
 unique(document_id,pdf_page)
);
create index if not exists bnm_source_pages_document_index on public.bnm_source_pages(document_id,pdf_page);
alter table public.bnm_source_documents enable row level security;
alter table public.bnm_source_pages enable row level security;
revoke all on public.bnm_source_documents from public, anon, authenticated;
revoke all on public.bnm_source_pages from public, anon, authenticated;
grant select,insert,update,delete on public.bnm_source_documents to service_role;
grant select,insert,update,delete on public.bnm_source_pages to service_role;
grant usage,select on sequence public.bnm_source_pages_id_seq to service_role;
comment on table public.bnm_source_documents is 'Protected BNM source text staging; not a verified Regulatory Library and not for client access.';
comment on table public.bnm_source_pages is 'Extracted text by PDF page. No source verified clauses or S/G mapping; pending review.';
commit;
