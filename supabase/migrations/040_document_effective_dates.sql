-- 040 — The system reads effective dates from the document itself (DEC-041).
--   * Runs by itself when clauses are saved, whatever saved them (today n8n, later the worker).
--   * Accepts only a date the document states about itself, or about one of its paragraphs. Dates of other documents it
--     mentions ("Outsourcing issued on 23 October 2019") are ignored.
--   * A date found this way is used at once and marked "detected" until Compliance confirms or corrects it.
--   * A date already entered at upload is never overwritten; a difference is flagged.
-- The issue date is usually only on the cover page, which is not stored as a clause, so it is not read here.
begin;

create table if not exists public.regulatory_document_dates (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references public.regulatory_documents(id) on delete cascade,
  kind text not null check (kind in ('effective','paragraph_effective')),
  paragraph_ref text,
  date_value date not null,
  source_clause_id uuid references public.regulatory_clauses(id) on delete set null,
  source_clause_number text,
  source_page integer,
  source_text text not null,
  detected_at timestamptz not null default now()
);
create index if not exists regulatory_document_dates_doc_idx on public.regulatory_document_dates(document_id);
create index if not exists regulatory_document_dates_clause_idx on public.regulatory_document_dates(source_clause_id);
alter table public.regulatory_document_dates enable row level security;
revoke all on table public.regulatory_document_dates from public, anon, authenticated, service_role;

alter table public.regulatory_documents
  add column if not exists effective_date_status text not null default 'not_checked',
  add column if not exists effective_date_confirmed_by uuid,
  add column if not exists effective_date_confirmed_at timestamptz;
alter table public.regulatory_documents drop constraint if exists regulatory_documents_effective_date_status_check;
alter table public.regulatory_documents add constraint regulatory_documents_effective_date_status_check
  check (effective_date_status in ('not_checked','entered','detected','check','not_stated','confirmed'));

-- Every effective date stated in one piece of text. scope is 'document' or the paragraph it belongs to.
create or replace function public.extract_effective_dates(p_text text)
returns table(kind text, paragraph_ref text, date_value date, source_text text)
language plpgsql stable set search_path = '' as $$
declare
  t text := regexp_replace(coalesce(p_text,''),'\s+',' ','g');
  m constant text := '(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?';
  d constant text := '(?:[0-9]{1,2}(?:st|nd|rd|th)? '||m||',? [0-9]{4}|'||m||' [0-9]{1,2}(?:st|nd|rd|th)?,? [0-9]{4})';
  p constant text := '(?:into (?:effect|force|operation)|takes? effect|with effect from)[^.;0-9]{0,60}?'||d||'|effective(?: date)?[ :]*(?:is |from |on |as of |as from |starting )?'||d;
  noun constant text := '(?:policy document|exposure draft|guidelines?|guidance|circular|notice|standards?|regulations?|rules|code|framework|directive|document|policy|act)\M';
  n int := 1; v_at int; rest text; v_hit text; seg text; v_raw text;
begin
  rest := t;
  loop
    v_at := regexp_instr(rest,p,1,1,0,'i'); exit when v_at = 0 or n > 20;
    v_hit := regexp_substr(rest,p,1,1,'i');
    seg := left(rest,v_at-1);           -- words between the previous date and this one
    rest := substr(rest,v_at+length(v_hit)); n := n + 1;
    v_raw := regexp_replace(regexp_replace(regexp_substr(v_hit,d||'$',1,1,'i'),'([0-9])(st|nd|rd|th)\M','\1','i'),'[.,]','','g');
    begin date_value := v_raw::date; exception when others then continue; end;   -- for example 31 February
    continue when date_value not between date '1950-01-01' and (current_date + interval '15 years')::date;
    continue when seg ~* '(supersed|repeal|replac|revok|\mcame\s*$)';   -- another or an older document
    paragraph_ref := null;
    if seg ~* '\m(paragraphs?|sections?|chapters?|parts?|appendix|appendices)\s+[0-9A-Z]' and
       (seg !~* ('\mth(?:is|ese)\s+(?:\w+\s+){0,3}'||noun) or n > 2) then
      kind := 'paragraph_effective';
      paragraph_ref := regexp_substr(seg,'\m(?:paragraphs?|sections?|chapters?|parts?|appendix|appendices)\s+[0-9A-Z][0-9A-Z.()]*(?:(?:\s*,\s*|\s+and\s+|\s+to\s+|\s*[-–]\s*)(?:and\s+)?[0-9][0-9A-Z.()]*)*',1,greatest(1,regexp_count(seg,'\m(?:paragraphs?|sections?|chapters?|parts?|appendix|appendices)\s+[0-9A-Z]',1,'i')),'i');
    elsif seg ~* ('\mth(?:is|ese)\s+(?:\w+\s+){0,3}'||noun) or seg ~* ('^\W*(?:[0-9.()]+\s*)?the\s+'||noun||'\s+\w*\s*$')
       or seg ~* '^[\s0-9.():]{0,12}$' then
      kind := 'effective';
    else continue;   -- about something else
    end if;
    source_text := left(trim(t),600);
    return next;
  end loop;
end $$;

create or replace function public.detect_document_dates(p_document_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v public.regulatory_documents%rowtype; v_n int; v_date date; v_status text; v_old date[];
begin
  select * into v from public.regulatory_documents where id=p_document_id for update;
  if not found then return null; end if;
  select array_agg(date_value) into v_old from public.regulatory_document_dates where document_id=v.id and kind='effective';
  delete from public.regulatory_document_dates where document_id=v.id;
  insert into public.regulatory_document_dates(document_id,kind,paragraph_ref,date_value,source_clause_id,source_clause_number,source_page,source_text)
  select distinct on (x.kind,x.paragraph_ref,x.date_value) v.id,x.kind,x.paragraph_ref,x.date_value,c.id,c.clause_number,c.page_start,x.source_text
    from public.regulatory_clauses c cross join lateral public.extract_effective_dates(c.requirement_text) x
   where c.document_id=v.id and c.requirement_text ~* '(effect|force|operation)' and c.requirement_text ~ '(19|20)[0-9]{2}' order by x.kind,x.paragraph_ref,x.date_value,c.page_start nulls last,c.clause_number;
  if not exists (select 1 from public.regulatory_document_dates where document_id=v.id) then   -- text blocks cover pages that produced no clause
    insert into public.regulatory_document_dates(document_id,kind,paragraph_ref,date_value,source_page,source_text)
    select distinct on (x.kind,x.paragraph_ref,x.date_value) v.id,x.kind,x.paragraph_ref,x.date_value,c.page_number,x.source_text
      from public.regulatory_chunks c cross join lateral public.extract_effective_dates(c.content) x
     where c.document_id=v.id and c.content ~* '(effect|force|operation)' and c.content ~ '(19|20)[0-9]{2}' order by x.kind,x.paragraph_ref,x.date_value,c.page_number nulls last;
  end if;
  select count(distinct date_value), min(date_value) into v_n, v_date from public.regulatory_document_dates where document_id=v.id and kind='effective';
  if v.effective_date_status = 'confirmed' then
    -- A person's decision stands, unless a newly saved text states a date that was not there before.
    if v_n = 0 or v_date is not distinct from v.effective_date or v_date = any(coalesce(v_old,'{}')) then return 'confirmed'; end if;
    v_status := 'check'; v_date := v.effective_date;
  -- Remember whether the current date was typed at upload or came from an earlier reading.
  elsif v.effective_date is not null and v.effective_date_status in ('not_checked','entered') then
    v_status := case when v_n = 0 or (v_n = 1 and v_date = v.effective_date) then 'entered' else 'check' end; v_date := v.effective_date;
  -- Two different dates: the earliest is used (it warns sooner) and Compliance is asked to check.
  else v_status := case v_n when 0 then 'not_stated' when 1 then 'detected' else 'check' end;
    if v_n = 0 and v.effective_date_status = 'check' then v_status := 'check'; v_date := v.effective_date; end if;
  end if;
  update public.regulatory_documents set effective_date=v_date, effective_date_status=v_status, updated_at=now() where id=v.id
     and (effective_date is distinct from v_date or effective_date_status is distinct from v_status);
  if found then
    insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
    values ('system','document_effective_date_'||v_status,'regulatory_document',v.id::text,'compliance',jsonb_build_object('effective_date',v.effective_date,'status',v.effective_date_status),
      jsonb_build_object('effective_date',v_date,'status',v_status),'{"source":"read from the document text"}');
  end if;
  return v_status;
end $$;

create or replace function public.regulatory_clauses_read_dates()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  for v in select distinct document_id from new_rows loop
    begin perform public.detect_document_dates(v);
    exception when others then   -- reading a date must never stop a document from being saved
      insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,metadata)
      values ('system','document_date_reading_failed','regulatory_document',v::text,'compliance',jsonb_build_object('error',left(sqlerrm,300)));
    end;
  end loop;
  return null;
end $$;
drop trigger if exists regulatory_clauses_read_dates_ins on public.regulatory_clauses;
create trigger regulatory_clauses_read_dates_ins after insert on public.regulatory_clauses
  referencing new table as new_rows for each statement execute function public.regulatory_clauses_read_dates();

-- Compliance confirms the date, corrects it, or confirms that the document states none (null).
create or replace function public.confirm_document_effective_date_v1(p_document_id uuid, p_effective_date date, p_comment text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v public.regulatory_documents%rowtype; v_changed boolean;
begin
  perform public.require_app_permission('clause_review');
  select * into v from public.regulatory_documents where id=p_document_id for update;
  if not found then raise exception 'Document not found'; end if;
  if p_effective_date is not null then perform public.require_date(p_effective_date, date '1950-01-01', public.malaysia_today()+5475, 'The effective date'); end if;
  v_changed := p_effective_date is distinct from v.effective_date;
  if v_changed or v.effective_date_status='check' then perform public.require_comment(p_comment,'change or settle the effective date'); end if;
  update public.regulatory_documents set effective_date=p_effective_date, effective_date_status='confirmed',
    effective_date_confirmed_by=auth.uid(), effective_date_confirmed_at=now(), updated_at=now() where id=v.id;
  -- Extension requests still waiting use the confirmed date for their warning.
  update public.remediation_date_extensions x set pd_effective_date=p_effective_date, past_effective_date=(x.requested_due_date > p_effective_date)
    from public.remediation_actions a join public.gap_assessment_findings f on f.id=a.finding_id join public.regulatory_clauses c on c.id=f.regulatory_clause_id
   where a.id=x.action_id and x.status='pending' and c.document_id=v.id;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
  values (auth.uid(),'user',case when v_changed then 'document_effective_date_corrected' else 'document_effective_date_confirmed' end,'regulatory_document',v.id::text,'compliance',
    jsonb_build_object('effective_date',v.effective_date,'status',v.effective_date_status),jsonb_build_object('effective_date',p_effective_date,'status','confirmed'),
    jsonb_build_object('comment',public.clean_text(p_comment)));
  return jsonb_build_object('ok',true,'document_id',v.id,'effective_date',p_effective_date,'effective_date_status','confirmed');
end $$;

-- Library: the same as before plus the date status and the sentences it was read from.
CREATE OR REPLACE FUNCTION public.get_regulatory_library_v2(p_document_id uuid DEFAULT NULL::uuid, p_include_test boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_selected uuid;
begin
  perform public.require_app_permission('page:regulatory');

  select coalesce(
    p_document_id,
    (
      select d.id
      from public.regulatory_documents d
      where p_include_test
         or not (
           coalesce(d.document_code,'') ~* '(NOVENTRA|WF|AI)[-_ ]?TEST|AEGIS'
           or coalesce(d.title,'') ~* '(NOVENTRA|WF|AI)[-_ ]?TEST|synthetic test|workflow test|controlled .*test|^AEGIS'
         )
      order by (exists (select 1 from public.regulatory_clauses c0 where c0.document_id = d.id)) desc,
               d.effective_date desc nulls last, d.created_at desc
      limit 1
    )
  ) into v_selected;

  return jsonb_build_object(
    'selected_document_id', v_selected,
    'documents', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.effective_date desc nulls last, x.title)
      from (
        select
          d.id,
          d.title,
          d.document_code,
          d.source_org,
          d.document_type,
          d.version_label,
          d.publication_date,
          d.effective_date,
          d.effective_date_status,
          d.effective_date_confirmed_at,
          (select coalesce(jsonb_agg(jsonb_build_object('kind',r.kind,'paragraph',r.paragraph_ref,'date',r.date_value,'clause_number',r.source_clause_number,
              'page',r.source_page,'text',r.source_text) order by r.kind,r.date_value),'[]'::jsonb) from public.regulatory_document_dates r where r.document_id=d.id) as effective_dates_found,
          d.status,
          d.applicability_status,
          d.ingestion_status,
          d.file_name,
          d.storage_path,
          count(c.id)::integer as clause_count,
          count(c.id) filter (where c.review_status <> 'confirmed')::integer as pending_review_count,
          (
            coalesce(d.document_code,'') ~* '(NOVENTRA|WF|AI)[-_ ]?TEST|AEGIS'
            or coalesce(d.title,'') ~* '(NOVENTRA|WF|AI)[-_ ]?TEST|synthetic test|workflow test|controlled .*test|^AEGIS'
          ) as is_test_data
        from public.regulatory_documents d
        left join public.regulatory_clauses c on c.document_id = d.id
        where p_include_test
           or not (
             coalesce(d.document_code,'') ~* '(NOVENTRA|WF|AI)[-_ ]?TEST|AEGIS'
             or coalesce(d.title,'') ~* '(NOVENTRA|WF|AI)[-_ ]?TEST|synthetic test|workflow test|controlled .*test|^AEGIS'
           )
        group by d.id
      ) x
    ), '[]'::jsonb),
    'clauses', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.sort_key, x.clause_number)
      from (
        select
          c.id,
          c.document_id,
          c.document_version_id,
          d.title as document_title,
          d.document_code,
          coalesce(v.version_label, d.version_label) as version_label,
          c.clause_number,
          c.clause_title,
          c.section_title,
          c.page_start,
          c.page_end,
          c.classification,
          c.requirement_text,
          c.guidance_text,
          c.applicability_status,
          c.applicability_rationale,
          c.review_status,
          c.extraction_confidence,
          c.reviewed_by,
          c.reviewed_at,
          c.updated_at,
          c.metadata,
          regexp_replace(c.clause_number, '[^0-9.]', '', 'g') as sort_key
        from public.regulatory_clauses c
        join public.regulatory_documents d on d.id = c.document_id
        left join public.regulatory_document_versions v on v.id = c.document_version_id
        where c.document_id = v_selected
      ) x
    ), '[]'::jsonb)
  );
end
$function$;

revoke all on function public.extract_effective_dates(text), public.detect_document_dates(uuid), public.regulatory_clauses_read_dates(),
  public.confirm_document_effective_date_v1(uuid,date,text) from public, anon, authenticated, service_role;
grant execute on function public.confirm_document_effective_date_v1(uuid,date,text) to authenticated;

select public.detect_document_dates(id) from public.regulatory_documents where effective_date_status='not_checked';

notify pgrst, 'reload schema';
commit;
