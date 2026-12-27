-- 056: for each clause the AI reads the whole policy, not only the eight closest sections. The record keeps what was read and which sections were quoted.
-- The free word matching knows words that mean the same (leaver, resign, terminate).
begin;
alter table public.ai_requests add column if not exists read_record jsonb;

create or replace function public.ai_sources_gap(p_finding uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare f record; q tsquery; r jsonb; s jsonb; n bigint;
begin
  select x.id, x.status, x.assessment_id, c.clause_number, c.requirement_text, c.guidance_text, c.classification, c.page_start, c.id clause, d.title into f
    from public.gap_assessment_findings x join public.regulatory_clauses c on c.id=x.regulatory_clause_id join public.regulatory_documents d on d.id=c.document_id where x.id=p_finding;
  if not found then raise exception 'This clause was not found'; end if;
  if f.status in ('confirmed','remediated') then raise exception 'This clause is already decided'; end if;
  select sum(length(i.content)) into n from public.gap_assessment_sources src join public.internal_document_sections i on i.internal_document_id=src.internal_document_id where src.assessment_id=f.assessment_id;
  if n is null then raise exception 'Add an internal document first, so that the AI has something to compare'; end if;
  if n > 2000000 then raise exception 'The internal documents of this assessment are too long for the AI (more than about 700 pages). Split the assessment'; end if;
  q := public.ai_query(f.requirement_text);
  r := jsonb_build_array(jsonb_build_object('kind','clause','id',f.clause,'title',f.title||', clause '||f.clause_number,'page',f.page_start,'text',concat_ws(' ',case f.classification when 'S' then '[Mandatory]' when 'G' then '[Guidance]' end,left(f.requirement_text,8000),left(f.guidance_text,3000))));
  -- Every section, in the order of the document. A long section is given in pieces that overlap, so that no sentence is cut in two. "near" marks the eight closest in wording.
  with sec as (
    select i.*, d.title dt, d.id did, row_number() over (order by coalesce(g.score,0) desc, case when q is null then 0 else ts_rank(to_tsvector('pg_catalog.english',concat_ws(' ',i.section_title,i.content)),q) end desc, i.id) k
      from public.gap_assessment_sources src join public.internal_documents d on d.id=src.internal_document_id join public.internal_document_sections i on i.internal_document_id=d.id
      left join public.gap_section_suggestions g on g.finding_id=f.id and g.section_id=i.id where src.assessment_id=f.assessment_id)
  select jsonb_agg(jsonb_build_object('kind','internal','id',id,'doc',did,'title',concat_ws(', ',dt,'section '||section_number,section_title),'page',page_start,'near',k<=8,'text',substr(content,at,6000))
      order by dt, did, page_start nulls last, string_to_array(regexp_replace(coalesce(section_number,''),'[^0-9.]','','g'),'.','')::numeric[], section_number, id, at) into s
    from sec, lateral generate_series(1,greatest(1,length(content)-400),5600) at;
  return public.ai_number(r || s);
end $$;

-- What was read is counted from the request itself, before only the quoted sections are kept.
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.ai_finish_v1(uuid,boolean,jsonb,text,integer,integer,numeric,text)'::regprocedure);
  if position('read_record' in d)=0 then
    n := replace(d,'finished_at=now() where id=p_request_id','finished_at=now(),
    read_record=case when task=''gap_suggest'' then (select jsonb_build_object(''sections'',count(distinct x->>''id''),''pieces'',count(*),''md5'',md5(string_agg(x->>''text_md5'','''' order by o))) from jsonb_array_elements(sources) with ordinality z(x,o) where x->>''kind''=''internal'') end,
    sources=case when task=''gap_suggest'' then coalesce((select jsonb_agg(x order by o) from jsonb_array_elements(sources) with ordinality z(x,o) where o=1 or (p_ok and p_output->''refs'' ? (x->>''ref''))),''[]'') else sources end
    where id=p_request_id');
    if n=d then raise exception 'ai_finish_v1 is not as expected'; end if; execute n;
  end if;
  -- Several clauses are checked side by side, so that a long document does not take hours.
  d := pg_get_functiondef('public.ai_begin_v1(text,jsonb)'::regprocedure); n := replace(d,'>= 3 then raise exception ''Your earlier AI requests','>= 6 then raise exception ''Your earlier AI requests');
  if n<>d then execute n; elsif position('>= 6 then raise exception ''Your earlier AI requests' in d)=0 then raise exception 'ai_begin_v1 is not as expected'; end if;
  -- Answers from before this change read only part of the policy, so they are not shown as results.
  d := pg_get_functiondef('public.get_ai_gap_suggestions_v1(uuid)'::regprocedure);
  if position('''parts''' in d)=0 then n := replace(d,'r.status=''done'' and','r.status=''done'' and r.output ? ''parts'' and'); if n=d then raise exception 'get_ai_gap_suggestions_v1 is not as expected'; end if; execute n; end if;
end $$;

-- Words that mean the same in policies. Each line is one group; the first word names it.
create table if not exists public.word_groups(word text primary key, grp text not null);
alter table public.word_groups enable row level security;
revoke all on public.word_groups from public, anon, authenticated;
insert into public.word_groups(word,grp)
select distinct on (lex) lex, min(first) from (
  select (tsvector_to_array(to_tsvector('pg_catalog.english',w)))[1] lex, (tsvector_to_array(to_tsvector('pg_catalog.english',split_part(g,' ',1))))[1]||'~' first from unnest(array[
  'leaver leaves leaving resign resigned resignation terminate terminated termination departing departure offboarding exit','employee staff personnel worker employees colleague','remove removed revoke revoked revocation disable disabled deactivate deactivated withdraw withdrawn',
  'annually annual yearly year','quarterly quarter','monthly month','daily day days','weekly week','hour hours hourly','regulator bnm bank authority','inform notify notified notification report reported reporting escalate alert','incident breach event outage disruption',
  'downtime unavailable unavailability outage interruption','restore restoration recover recovery resume resumption','test tested testing exercise drill rehearsal simulation','review reviewed recertify recertification reassess reassessment revalidate','approve approved approval authorise authorised authorize sign-off endorse endorsed',
  'supplier vendor outsourced outsourcing contractor provider','backup backups copy copies replicate replicated','encrypt encrypted encryption cryptography cryptographic cipher','password passphrase passcode credential credentials','retain retained retention keep kept archive archived preserve preserved',
  'log logs logging trail','vulnerability vulnerabilities weakness weaknesses flaw','patch patches patching hotfix','train training trained awareness induction education','board directors','delete deleted deletion destroy destroyed destruction dispose disposal erase erased wipe',
  'customer customers client clients consumer cardholder','complaint complaints grievance dissatisfaction','independent impartial external','critical vital essential','monitor monitored monitoring surveillance','assess assessed assessment evaluate evaluated evaluation','login logon signin authenticate authentication authenticator',
  'change changes modification modify modified','privileged administrator admin superuser','laptop device devices workstation endpoint','malware virus antivirus ransomware','penetration pentest intrusion']) g, regexp_split_to_table(g,' ') w) z
where lex is not null group by lex order by lex on conflict (word) do update set grp=excluded.grp;

do $$
declare d text := pg_get_functiondef('public.suggest_gap_sections(uuid)'::regprocedure); n text; t text;
begin
  if position('word_groups' in d)>0 then return; end if; n := d;
  foreach t in array array['gsec','gcl'] loop
    n := replace(n,'select t.i, u.lexeme w, (1+ln(greatest(1,coalesce(cardinality(u.positions),1))))::float8 tf from pg_temp.'||t||' t, unnest(t.v) u where u.lexeme ~ ''^[a-z]{3,}$''',
      'select t.i, coalesce(wg.grp,u.lexeme) w, (1+ln(sum(greatest(1,coalesce(cardinality(u.positions),1)))))::float8 tf from pg_temp.'||t||' t cross join unnest(t.v) u left join public.word_groups wg on wg.word=u.lexeme where u.lexeme ~ ''^[a-z]{3,}$'' group by 1,2'); end loop;
  -- Up to five sections to read first, also when only a little is alike: a longer list is safer than a missing section.
  n := replace(replace(n,'r<=3 and score>=0.2','r<=5 and score>=0.12'),'hit.shared>=2','hit.shared>=1');
  if position('r<=5 and score>=0.12' in n)=0 or position('hit.shared>=1' in n)=0 then raise exception 'suggest_gap_sections has other limits than expected'; end if;
  if (length(n)-length(replace(n,'public.word_groups','')))/length('public.word_groups')<>2 then raise exception 'suggest_gap_sections is not as expected'; end if; execute n;
end $$;
notify pgrst, 'reload schema';
commit;
