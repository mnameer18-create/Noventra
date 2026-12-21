-- Run against an isolated, migrated database as a test admin. All records roll back.
begin;
do $$
declare r text; sig text;
begin
  foreach r in array array['anon','authenticated'] loop
    foreach sig in array array['ingest_regulatory_document_v1(jsonb)','claim_secure_upload_job_v1(uuid,uuid)',
      'complete_secure_upload_job_v1(uuid,text,jsonb,text)'] loop
      if has_function_privilege(r,'public.'||sig,'EXECUTE') then raise exception '% has access to %',r,sig; end if;
    end loop;
  end loop;
end $$;
set local role anon;
do $$ begin
  perform public.ingest_regulatory_document_v1('{}');
  raise exception 'anonymous ingestion succeeded';
exception when insufficient_privilege then null; end $$;
reset role;
do $$
declare
  maker uuid := gen_random_uuid(); checker uuid := gen_random_uuid(); job uuid; dup_job uuid;
  path text := maker::text || '/regulatory/sample.pdf';
  payload jsonb; result jsonb; clause_id uuid; library jsonb;
begin
  insert into public.secure_upload_jobs(module_key,storage_path,file_name,uploaded_by)
    values ('regulatory',path,'sample.pdf',maker) returning id into job;
  begin
    perform public.claim_secure_upload_job_v1(job,checker);
    raise exception 'Foreign claim succeeded';
  exception when raise_exception then if sqlerrm <> 'Upload job owner mismatch' then raise; end if; end;
  begin
    perform public.claim_secure_upload_job_v1(job,maker);
    raise exception 'Claim without upload permission succeeded';
  exception when insufficient_privilege then null; end;
  insert into auth.users(id) values(maker),(checker);
  insert into public.user_roles(user_id,role) values(maker,'compliance_executive');
  perform public.claim_secure_upload_job_v1(job,maker);
  begin
    perform public.claim_secure_upload_job_v1(job,maker);
    raise exception 'Duplicate claim succeeded';
  exception when raise_exception then if sqlerrm not like 'Upload job cannot be claimed%' then raise; end if; end;
  payload := jsonb_build_object('title','BNM fixture','storage_path',path,'request_id','secure-upload-'||job,
    'checksum_sha256',replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-',''),
    'metadata','{"extraction_method":"secure_ui_upload_source_lines","page_count":2,"processed_page_count":2}'::jsonb,
    'clauses','[{"clause_number":"1.1","classification":"S","requirement_text":"Verbatim text","page_start":1,"page_end":2,"confidence":1}]'::jsonb);
  begin
    perform public.ingest_regulatory_document_v1(jsonb_set(payload,'{metadata,processed_page_count}','1'));
    raise exception 'Incomplete payload accepted';
  exception when raise_exception then if sqlerrm <> 'Incomplete secure extraction' then raise; end if; end;
  update public.user_roles set is_active=false where user_id=maker;
  begin
    perform public.ingest_regulatory_document_v1(payload);
    raise exception 'Ingestion after role revocation succeeded';
  exception when insufficient_privilege then null; end;
  update public.user_roles set is_active=true where user_id=maker;
  result := public.ingest_regulatory_document_v1(payload);
  if result#>>'{upload_job,status}' is distinct from 'completed' or result->>'review_required' is distinct from '1'
    then raise exception 'Invalid ingestion result %',result; end if;
  select id into strict clause_id from public.regulatory_clauses where document_id=(result->>'document_id')::uuid
    and page_start=1 and page_end=2 and classification='S' and review_status='review_required';
  if not exists(select 1 from public.audit_events where actor_user_id=maker and action='regulatory_document_ingested'
    and entity_id=result->>'document_id') then raise exception 'Missing maker audit'; end if;
  perform set_config('request.jwt.claim.sub',checker::text,true);
  begin
    perform public.get_regulatory_library_v2((result->>'document_id')::uuid,false);
    raise exception 'Unassigned account read the library';
  exception when insufficient_privilege then null; end;
  insert into public.user_roles(user_id,role) values(checker,'compliance_manager');
  perform set_config('request.jwt.claim.sub',maker::text,true);
  if public.get_regulatory_upload_status_v1(job)->>'status' is distinct from 'completed' then raise exception 'Missing owner status'; end if;
  library := public.get_regulatory_library_v2((result->>'document_id')::uuid,false);
  if library#>>'{clauses,0,page_end}' is distinct from '2' or library#>>'{clauses,0,classification}' is distinct from 'S'
    then raise exception 'Library omitted the source mapping'; end if;
  begin
    perform public.review_regulatory_clause_v2(clause_id,'confirmed','applicable','S','checked PDF');
    raise exception 'Maker self-review succeeded';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub',checker::text,true);
  begin
    perform public.get_regulatory_upload_status_v1(job);
    raise exception 'Foreign job status disclosed';
  exception when insufficient_privilege then null; end;
  perform public.review_regulatory_clause_v2(clause_id,'confirmed','applicable','S','checked PDF');
  insert into public.secure_upload_jobs(module_key,storage_path,file_name,uploaded_by)
    values ('regulatory',path||'2','sample.pdf',maker) returning id into dup_job;
  perform public.claim_secure_upload_job_v1(dup_job,maker);
  result := public.ingest_regulatory_document_v1(payload||jsonb_build_object('storage_path',path||'2','request_id','secure-upload-'||dup_job));
  if result->>'duplicate' is distinct from 'true' or result#>>'{upload_job,status}' is distinct from 'completed'
    then raise exception 'Invalid duplicate result'; end if;
  begin
    perform public.complete_secure_upload_job_v1(job,'failed','{}','late timeout');
    raise exception 'Late failure replaced completion';
  exception when raise_exception then if sqlerrm <> 'Regulatory upload already completed' then raise; end if; end;
end $$;
rollback;
