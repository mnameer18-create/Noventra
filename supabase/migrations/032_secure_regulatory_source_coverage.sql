-- 027 — Source-grounded secure regulatory uploads. Preserve other ingestion callers.
begin;

create or replace function public.ingest_regulatory_document_v1(p_payload jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_secure boolean := coalesce(p_payload->'metadata'->>'extraction_method' = 'secure_ui_upload_source_lines', false);
  v_job public.secure_upload_jobs%rowtype;
  v_result jsonb;
  v_title text;
  v_source_org text;
  v_source_url text;
  v_document_type text;
  v_version_label text;
  v_checksum text;
  v_effective_date date;
  v_publication_date date;
  v_document_id uuid;
  v_version_id uuid;
  v_actor_id uuid;
  v_clause_count integer;
  v_review_count integer;
  v_existing_id uuid;
begin
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'payload must be a JSON object';
  end if;

  v_title := nullif(btrim(p_payload->>'title'), '');
  v_source_org := coalesce(nullif(btrim(p_payload->>'source_org'), ''), 'Bank Negara Malaysia');
  v_source_url := nullif(btrim(p_payload->>'source_url'), '');
  v_document_type := coalesce(nullif(btrim(p_payload->>'document_type'), ''), 'policy_document');
  v_version_label := coalesce(nullif(btrim(p_payload->>'version_label'), ''), 'Current version');
  v_checksum := lower(nullif(btrim(p_payload->>'checksum_sha256'), ''));

  if v_title is null then
    raise exception 'title is required';
  end if;

  if v_checksum is null or v_checksum !~ '^[0-9a-f]{64}$' then
    raise exception 'checksum_sha256 must be a 64-character hexadecimal SHA-256 value';
  end if;

  if jsonb_typeof(p_payload->'clauses') <> 'array'
     or jsonb_array_length(p_payload->'clauses') = 0 then
    raise exception 'clauses must be a non-empty JSON array';
  end if;

  if nullif(p_payload->>'effective_date', '') is not null then
    v_effective_date := (p_payload->>'effective_date')::date;
  end if;

  if nullif(p_payload->>'publication_date', '') is not null then
    v_publication_date := (p_payload->>'publication_date')::date;
  end if;

  if v_secure then
    select * into strict v_job from public.secure_upload_jobs
      where 'secure-upload-' || id::text = p_payload->>'request_id'
        and storage_path = p_payload->>'storage_path'
        and module_key = 'regulatory' and status = 'processing'
      for update;
    if not public.user_has_app_permission(v_job.uploaded_by,'regulatory_upload') then
      raise exception 'Regulatory upload permission required' using errcode='42501';
    end if;
    v_actor_id := v_job.uploaded_by;
    if jsonb_typeof(p_payload->'clauses') is distinct from 'array'
       or coalesce((p_payload->'metadata'->>'page_count')::integer,0) < 1
       or p_payload->'metadata'->>'processed_page_count' is distinct from p_payload->'metadata'->>'page_count'
       or exists (select 1 from jsonb_array_elements(p_payload->'clauses') c
         where nullif(trim(c->>'requirement_text'),'') is null
            or nullif(trim(c->>'clause_number'),'') is null
            or coalesce(c->>'classification','') not in ('S','G','unclassified')
            or coalesce((c->>'page_start')::integer,0) < 1
            or (c->>'page_end')::integer is null
            or (c->>'page_end')::integer not between (c->>'page_start')::integer and (p_payload->'metadata'->>'page_count')::integer)
    then raise exception 'Incomplete secure extraction'; end if;
  end if;

  -- Serialize the checksum lookup and insert, including identical concurrent uploads.
  perform pg_advisory_xact_lock(hashtextextended(v_checksum, 0));
  select id
    into v_existing_id
  from public.regulatory_documents
  where checksum_sha256 = v_checksum
  limit 1;

  if v_existing_id is not null then
    if v_secure and not exists (
      select 1 from public.regulatory_documents where id=v_existing_id
        and metadata->>'extraction_method'='secure_ui_upload_source_lines'
    ) then raise exception 'Existing source requires legacy record reconciliation'; end if;
    select
      count(*)::integer,
      count(*) filter (where review_status = 'review_required')::integer
      into v_clause_count, v_review_count
    from public.regulatory_clauses
    where document_id = v_existing_id;

    v_result := jsonb_build_object(
      'ok', true,
      'duplicate', true,
      'document_id', v_existing_id,
      'clauses_stored', v_clause_count,
      'review_required', v_review_count
    );
  else

    insert into public.regulatory_documents (
      title,
      source_org,
      source_type,
      source_url,
      version_label,
      effective_date,
      publication_date,
      document_type,
      document_code,
      jurisdiction,
      status,
      applicability_status,
      ingestion_status,
      file_name,
      storage_path,
      checksum_sha256,
      ingested_at,
      metadata
    ) values (
      v_title,
      v_source_org,
      v_document_type,
      v_source_url,
      v_version_label,
      v_effective_date,
      v_publication_date,
      v_document_type,
      nullif(btrim(p_payload->>'document_code'), ''),
      coalesce(nullif(btrim(p_payload->>'jurisdiction'), ''), 'Malaysia'),
      'active',
      'pending_review',
      'review_required',
      nullif(btrim(p_payload->>'file_name'), ''),
      nullif(btrim(p_payload->>'storage_path'), ''),
      v_checksum,
      now(),
      jsonb_build_object(
        'ingest_request_id', p_payload->>'request_id',
        'extraction_model', p_payload->>'extraction_model',
        'source_traceability', true
      ) || case when v_secure then p_payload->'metadata' else '{}'::jsonb end
    )
    returning id into v_document_id;

    insert into public.regulatory_document_versions (
      document_id,
      version_label,
      publication_date,
      effective_date,
      source_url,
      file_name,
      storage_path,
      checksum_sha256,
      is_current,
      extraction_status,
      created_by,
      extraction_metadata
    ) values (
      v_document_id,
      v_version_label,
      v_publication_date,
      v_effective_date,
      v_source_url,
      nullif(btrim(p_payload->>'file_name'), ''),
      nullif(btrim(p_payload->>'storage_path'), ''),
      v_checksum,
      true,
      'review_required',
      v_actor_id,
      jsonb_build_object(
        'request_id', p_payload->>'request_id',
        'model', p_payload->>'extraction_model',
        'clause_count_received', jsonb_array_length(p_payload->'clauses')
      )
    )
    returning id into v_version_id;

    insert into public.regulatory_clauses (
      document_id,
      document_version_id,
      clause_number,
      clause_title,
      section_title,
      page_start,
      page_end,
      classification,
      requirement_text,
      guidance_text,
      applicability_status,
      extraction_confidence,
      review_status,
      metadata
    )
    select
      v_document_id,
      v_version_id,
      coalesce(nullif(btrim(c.item->>'clause_number'), ''), 'UNNUMBERED-' || c.ordinality::text),
      nullif(btrim(c.item->>'clause_title'), ''),
      nullif(btrim(c.item->>'section_title'), ''),
      case when (c.item->>'page_start') ~ '^[0-9]+$' then (c.item->>'page_start')::integer end,
      case when (c.item->>'page_end') ~ '^[0-9]+$' then (c.item->>'page_end')::integer end,
      case
        when upper(c.item->>'classification') in ('S','G') then upper(c.item->>'classification')
        else 'unclassified'
      end,
      nullif(btrim(c.item->>'requirement_text'), ''),
      nullif(btrim(c.item->>'guidance_text'), ''),
      'pending_review',
      case
        when (c.item->>'confidence') ~ '^(0(\.[0-9]+)?|1(\.0+)?)$'
          then (c.item->>'confidence')::numeric(5,4)
        else null
      end,
      case
        when v_secure then 'review_required'
        when upper(c.item->>'classification') not in ('S','G')
          or not ((c.item->>'confidence') ~ '^(0(\.[0-9]+)?|1(\.0+)?)$')
          or (c.item->>'confidence')::numeric < 0.85
          then 'review_required'
        else 'ai_extracted'
      end,
      jsonb_build_object(
        'source_quote', c.item->>'source_quote',
        'extraction_notes', c.item->>'extraction_notes'
      ) || case when v_secure then coalesce(c.item->'metadata','{}'::jsonb) else '{}'::jsonb end
    from jsonb_array_elements(p_payload->'clauses') with ordinality as c(item, ordinality)
    where nullif(btrim(c.item->>'requirement_text'), '') is not null;

    get diagnostics v_clause_count = row_count;

    if v_clause_count = 0 then
      raise exception 'no clauses contained a non-empty requirement_text';
    end if;

    select count(*)::integer
      into v_review_count
    from public.regulatory_clauses
    where document_id = v_document_id
      and review_status = 'review_required';

    insert into public.audit_events (
      actor_user_id,
      actor_type,
      action,
      entity_type,
      entity_id,
      module_key,
      request_id,
      after_state,
      metadata
    ) values (
      v_actor_id,
      'workflow',
      'regulatory_document_ingested',
      'regulatory_document',
      v_document_id::text,
      'regulatory_intelligence',
      p_payload->>'request_id',
      jsonb_build_object(
        'document_id', v_document_id,
        'version_id', v_version_id,
        'clauses_stored', v_clause_count,
        'review_required', v_review_count
      ),
      jsonb_build_object('source', 'ingest_regulatory_document_v1')
    );

    v_result := jsonb_build_object(
      'ok', true,
      'duplicate', false,
      'document_id', v_document_id,
      'version_id', v_version_id,
      'title', v_title,
      'version_label', v_version_label,
      'clauses_stored', v_clause_count,
      'review_required', v_review_count,
      'ingestion_status', 'review_required'
    );
  end if;

  if v_secure then
    -- Commit the job outcome with the clauses, even if the webhook response is lost.
    return v_result || jsonb_build_object('upload_job',
      public.complete_secure_upload_job_v1(v_job.id,'completed',v_result,null));
  end if;
  return v_result;
end;
$$;

revoke all on function public.ingest_regulatory_document_v1(jsonb)
  from public, anon, authenticated;

grant execute on function public.ingest_regulatory_document_v1(jsonb)
  to service_role;

comment on function public.ingest_regulatory_document_v1(jsonb) is
  'Noventra controlled server-side ingestion for versioned clause-level regulatory requirements.';

create or replace function public.claim_secure_upload_job_v1(p_job_id uuid,p_user_id uuid)
returns jsonb language plpgsql security definer
set search_path=public
as $$
declare v_job public.secure_upload_jobs%rowtype;
begin
  select * into v_job from public.secure_upload_jobs where id=p_job_id for update;
  if not found then raise exception 'Upload job not found'; end if;
  if v_job.uploaded_by is distinct from p_user_id then raise exception 'Upload job owner mismatch'; end if;
  if v_job.module_key='regulatory' and not public.user_has_app_permission(p_user_id,'regulatory_upload') then
    raise exception 'Regulatory upload permission required' using errcode='42501';
  end if;
  if (v_job.module_key='regulatory' and v_job.status <> 'uploaded') or v_job.status not in ('uploaded','processing') then raise exception 'Upload job cannot be claimed from status %',v_job.status; end if;
  update public.secure_upload_jobs set status='processing',claimed_at=coalesce(claimed_at,now()),updated_at=now()
    where id=p_job_id returning * into v_job;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,after_state,metadata)
  values(p_user_id,'workflow','secure_upload_claimed','secure_upload_job',v_job.id::text,
    'compliance_'||v_job.module_key,to_jsonb(v_job),jsonb_build_object('source','secure-upload-intake-v1'));
  return to_jsonb(v_job);
end $$;

revoke execute on function public.claim_secure_upload_job_v1(uuid,uuid) from public, anon, authenticated;
grant execute on function public.claim_secure_upload_job_v1(uuid,uuid) to service_role;

revoke execute on function public.complete_secure_upload_job_v1(uuid,text,jsonb,text) from public, anon, authenticated;
grant execute on function public.complete_secure_upload_job_v1(uuid,text,jsonb,text) to service_role;

-- All existing review entry points update this table. Bind secure-source decisions
-- to the signed-in checker and the uploader recorded on the immutable source version.
create or replace function public.check_secure_regulatory_reviewer()
returns trigger language plpgsql security definer set search_path=public
as $$
declare v_maker uuid;
begin
  select v.created_by into v_maker from public.regulatory_document_versions v
    join public.regulatory_documents d on d.id = v.document_id
    where v.id = old.document_version_id and d.metadata->>'extraction_method' = 'secure_ui_upload_source_lines';
  if v_maker is not null and (new.reviewed_by is distinct from auth.uid() or new.reviewed_by is null or new.reviewed_by = v_maker) then
    raise exception 'Independent regulatory reviewer required' using errcode='42501';
  end if;
  return new;
end $$;
create trigger secure_regulatory_reviewer before update of review_status, reviewed_by, reviewed_at,
  applicability_status, applicability_rationale, classification, requirement_text on public.regulatory_clauses
  for each row when (new.review_status in ('confirmed','rejected'))
  execute function public.check_secure_regulatory_reviewer();
revoke execute on function public.check_secure_regulatory_reviewer() from public, anon, authenticated;
create or replace function public.protect_completed_regulatory_job()
returns trigger language plpgsql set search_path=public
as $$
begin
  raise exception 'Regulatory upload already completed';
end $$;
create trigger protect_completed_regulatory_job before update of status on public.secure_upload_jobs
  for each row when (old.module_key = 'regulatory' and old.status = 'completed' and new.status <> old.status)
  execute function public.protect_completed_regulatory_job();
revoke execute on function public.protect_completed_regulatory_job() from public, anon, authenticated;
create or replace function public.get_regulatory_upload_status_v1(p_job_id uuid)
returns jsonb language plpgsql stable security definer set search_path=public
as $$
declare outcome jsonb;
begin
  perform public.require_app_permission('regulatory_upload');
  select jsonb_build_object('status',status,'document_id',workflow_result->>'document_id','error',error_message)
    into outcome from public.secure_upload_jobs
    where id=p_job_id and module_key='regulatory' and uploaded_by=auth.uid();
  if outcome is null then raise exception 'Upload unavailable' using errcode='42501'; end if;
  return outcome;
end $$;
revoke execute on function public.get_regulatory_upload_status_v1(uuid) from public, anon;
grant execute on function public.get_regulatory_upload_status_v1(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
