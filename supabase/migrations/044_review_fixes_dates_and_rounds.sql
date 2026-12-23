-- 044 — Fixes from the independent review of 040–043.
--   * A returned response, fix or CET evidence starts a new round of reminders. Before, an item already fully chased stayed silent for good.
--   * Dates: the date of one paragraph is no longer taken as the date of the whole document; more wordings and numeric dates are read;
--     a sentence that talks about the effective date but cannot be read with certainty is shown to Compliance ("check"), never "not stated".
--   * A date typed at upload or decided by a person is never replaced by a later reading.
--   * Very long text is read in short sentences, so it cannot slow an upload down.
--   * Dashboard: cancelled assessments and test documents are left out. Pending extension warnings follow a newly read date.
begin;

alter table public.reminders add column if not exists chase_round integer not null default 0;
alter table public.regulatory_documents add column if not exists effective_date_entered date;   -- as typed at upload
alter table public.regulatory_document_dates alter column date_value drop not null;
alter table public.regulatory_document_dates drop constraint if exists regulatory_document_dates_kind_check;
alter table public.regulatory_document_dates add constraint regulatory_document_dates_kind_check
  check (kind in ('effective','paragraph_effective','unclear') and (date_value is not null or kind='unclear'));

create or replace function public.is_test_document(p_code text, p_title text)
returns boolean language sql immutable set search_path = '' as $$   -- same rule as the Regulatory Library
  select coalesce(p_code,'') ~* '(NOVENTRA|WF|AI)[-_ ]?TEST|AEGIS' or coalesce(p_title,'') ~* '(NOVENTRA|WF|AI)[-_ ]?TEST|synthetic test|workflow test|controlled .*test|^AEGIS'
$$;

-- One written date, day first when it is all numbers (Malaysia). Null when it does not exist, for example 31 February.
create or replace function public.parse_written_date(p text)
returns date language plpgsql immutable set search_path = '' as $$
declare v text := regexp_replace(regexp_replace(lower(p),'([0-9])(st|nd|rd|th)\M','\1'),'\mday of\M|,|\.(?=\s)','','g'); n text[];
begin
  n := regexp_match(v,'^([0-9]{1,2})\s?[./-]\s?([0-9]{1,2})\s?[./-]\s?([0-9]{4})$'); if n is not null then return make_date(n[3]::int,n[2]::int,n[1]::int); end if;
  n := regexp_match(v,'^([0-9]{4})-([0-9]{2})-([0-9]{2})$'); if n is not null then return make_date(n[1]::int,n[2]::int,n[3]::int); end if;
  n := regexp_match(v,'^([0-9]{1,2})\s+([a-z]{3})[a-z]*\s+([0-9]{4})$');
  if n is null then n := regexp_match(v,'^([a-z]{3})[a-z]*\s+([0-9]{1,2})\s+([0-9]{4})$'); n := array[n[2],n[1],n[3]]; end if;
  return make_date(n[3]::int,array_position(array['jan','feb','mar','apr','may','jun','jul','aug','sep','oct','nov','dec'],n[2]),n[1]::int);
exception when others then return null; end $$;

-- Effective dates stated in one text, sentence by sentence. Only plain, known wordings are accepted; a wrong date is worse than no date.
--   effective: "this document [shall] come into effect on DATE" and a few listed forms. paragraph_effective: the same for a numbered part.
--   unclear: the sentence is about this document's effective date, but in any other wording. A person decides.
create or replace function public.extract_effective_dates(p_text text)
returns table(kind text, paragraph_ref text, date_value date, source_text text)
language plpgsql stable set search_path = '' as $$
declare
  m constant text := '(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)';
  d constant text := '(?:[0-9]{1,2}(?:st|nd|rd|th)? (?:day of )?'||m||',? [0-9]{4}|'||m||' [0-9]{1,2}(?:st|nd|rd|th)?,? [0-9]{4}|[0-9]{1,2} ?[./-] ?[0-9]{1,2} ?[./-] ?[0-9]{4}|[0-9]{4}-[0-9]{2}-[0-9]{2})(?![0-9])';
  hits constant text := '(?:\m(?:into (?:effect|force|operation)|takes? effect|taking effect|with effect from|effective date)\M[^;0-9]{0,90}?|\meffective[ :–-]*(?:is|from|on|as of|as from|starting)?[ :–-]*)(?:'||d||')';
  noun constant text := '(?:policy document|exposure draft|guidelines?|guidance|circular|notice|standards?|regulations?|rules|code|framework|directive|document|policy|act)\M';
  this constant text := '\m(?:th(?:is|ese)\s+(?:(?!(?:of|to|in|on|for|and|or|by|with|under)\M)\w+\s+){0,3}|the\s+(?:revised|updated|new|amended)\s+|the\s+(?=(?:policy document|guidelines|circular|notice|document)\M))'||noun;
  num constant text := '(?:(?!(?:19|20)[0-9]{2}\M)[0-9][0-9A-Z.()]*|[A-Z]\M(?:\.?[0-9][0-9.]*)?|[IVX]+\M)';
  para constant text := '\m(?:paragraphs?|paras?|clauses?|sections?|chapters?|parts?|rules?|regulations?|items?|appendix|appendices|annex(?:es)?|schedules?)\s+'||num||'(?:(?:\s*,\s*(?:and\s+)?|\s+and\s+|\s+to\s+|\s*[-–]\s*)'||num||')*';
  own constant text := 'this (?:paragraph|section|part|chapter|appendix|clause)\M';
  lead constant text := '^\W*(?:[0-9]+(?:\.[0-9]+)*[.)]?\s+|\([a-z0-9]{1,4}\)\s*)*';
  verb constant text := '\s+(?:(?:shall|will|is to|are to)\s+)?(?:comes?|is|are|be|becomes?|apply|applies)?\s*$';
  plain constant text := '^(?:into (?:effect|force|operation)|takes? effect|with effect from|effective)[ :–-]*(?:(?:on|from|as of|as from|starting(?: from)?|with effect from)[ :–-]*)?(?:the )?$';
  ending constant text := '^\W*$|^\s*[,(]?\s*(?:and\s+(?:it\s+)?(?:(?:shall|will)\s+)?(?:supersed|replac|revok|repeal)|and\s+(?:the\s+\w+\s+in\s+)?'||para||'|(?:supersed|replac|revok|repeal)ing|with the exception|except|excluding|other than|save for)';
  s text; prev text; v_alone boolean; rest text; pre text; seg text; hit text; gap text; dt date; v_ref text; v_ok boolean; v_doc boolean; v_flag boolean; v_seen boolean; v_left text; v_at int; v_sent int := 0;
begin
  for s, prev in select q.x, q.b from (select trim(z.x) x, lag(trim(z.x)) over (order by z.o) b from regexp_split_to_table(
        regexp_replace(regexp_replace(regexp_replace(left(coalesce(p_text,''),500000),'\s+',' ','g'),'\m(jan|feb|mar|apr|jun|jul|aug|sept?|oct|nov|dec)\.','\1','gi'),'\m(paras?|regs?|secs?|no|app|cl|ch)\.\s?(?=[0-9])','\1 ','gi'), '(?<=[.;])\s+(?=[^\s])') with ordinality z(x,o)) q
     where q.x ~* '(into (effect|force|operation)|tak(es?|ing) effect|with effect from|effective)'
  loop
    v_sent := v_sent + 1; exit when v_sent > 200;
    -- No other document named just before, so "it" or a bare "effective DATE" can only mean this one
    v_alone := prev is null or (regexp_replace(prev,this,'','gi') !~* ('('||noun||'|circular)') and regexp_replace(prev,this,'','gi') !~ '\m[A-Z]{2,}');
    s := left(s,2000); rest := s; pre := ''; v_doc := false; v_flag := false; v_seen := false; v_left := ''; source_text := left(s,600);
    for i in 1..10 loop
      v_at := regexp_instr(rest,hits,1,1,0,'i'); exit when v_at = 0;
      hit := regexp_substr(rest,hits,1,1,'i'); seg := left(rest,v_at-1); rest := substr(rest,v_at+length(hit)); pre := pre||seg;
      gap := regexp_replace(hit,d||'$','','i'); dt := public.parse_written_date(regexp_substr(hit,d||'$',1,1,'i')); v_ref := null; v_ok := false;
      if v_doc then v_left := v_left||' '||seg; end if;
      if (seg ~* '\m(came|had come|took)\s*$' and pre !~* (lead||this||'\s+came\s*$')) or pre ~* '\m(references? to|refers? to|means?|defined as|known as)\M'
         or (seg ~* '(supersed|repeal|replac|revok)' and seg !~* '\mand\s+(it\s+)?((shall|will|is to)\s+)?(comes?|is|be|becomes?)?\s*$')
         or (seg ~* ('\m(which|that)'||verb) and seg !~* ('(?:'||this||'|'||para||')\s*,?\s*(?:which|that)'||verb)) then
        v_seen := true;                                   -- plainly another or an older document: ignore
      elsif dt is not null and dt between date '1950-01-01' and (current_date + interval '15 years')::date then
        if gap ~* '^effective date' then
          v_ok := pre ~* (lead||'(?:the\s+)?$') and gap ~* ('^effective date\s*(?:of\s+'||this||'\s*)?(?:is|shall be|will be)?[ :–-]*(?:on\s+)?$') and (v_alone or gap ~* this);
        elsif gap ~* plain then
          v_ok := (pre ~* (lead||'(?:(?:subject to|save as|save for|except(?: for| as)?|other than|with the exception of|unless)\s[^;]{1,250},\s*)?(?:the\s+(?:rest|remainder|remaining \w+|other \w+)\s+of\s+)?'||this||'(?:\s*,?\s*(?:except|excluding|other than|save for|with the exception of)\s[^;]{1,250})?,?'||verb) and pre !~* ('\m(?:which|that)'||verb))
               or pre ~* (lead||this||'\s+(?:supersedes?|replaces?|revokes?|repeals?)\s[^;]*\mand\s+(?:it\s+)?'||case when gap ~* '^takes? effect' then '(?:(?:shall|will)\s+)?$' else '(?:(?:shall|will|is to)\s+)?(?:comes?|is|be|becomes?)\s*$' end)
               or (pre ~* (lead||'it'||verb) and v_alone and coalesce(prev,'') ~* (lead||this))
               or (gap ~* '^effective' and v_alone and s !~ ';$' and coalesce(prev,'') !~ ';$' and pre ~* (lead||'(?:(?:issued?|date of issue|issuance date|issue date)[ :–-]*(?:on|date)?[ :–-]*'||d||'\W*)?$') and rest ~* '^\W*($|issued|applicable)')
               or (pre ~* (lead||'$') and rest ~* ('^\W*'||this||'\s+(?:(?:shall|will)\s+)?(?:appl(?:y|ies)|comes?\s+into|takes?\s+effect|(?:is|be)\s+(?:applicable|effective))\M'));
          if not v_ok then
            if seg ~* ('('||para||')(?:\s+(?:of|in|under|to)\s+'||this||')?\s*,?\s+(?:which|that)'||verb)
               or seg ~* (lead||'(?:(?:and|but)\s+)?(?:the\s+)?(?:(?:requirements?|provisions?|obligations?|standards?)\s+(?:in|under|of)\s+)?(?:the\s+)?'||para||'(?:\s+(?:of|in|under|to)\s+'||this||')?'||verb) then v_ok := true; v_ref := regexp_substr(seg,para,1,greatest(1,regexp_count(seg,para,1,'i')),'i');
            elsif pre ~* (lead||own||verb) then v_ok := true; v_ref := initcap(split_part(regexp_substr(pre,own,1,1,'i'),' ',1))||' '||lower(split_part(regexp_substr(pre,own,1,1,'i'),' ',2)); end if;
          end if;
        end if;
        if v_ok then
          v_seen := true; kind := case when v_ref is null then 'effective' else 'paragraph_effective' end; paragraph_ref := v_ref; date_value := dt; return next;
          if v_ref is null then v_doc := true; v_left := '';
            v_flag := v_flag or (rest !~* ending and gap !~* '^with effect' and not (gap ~* '^effective' and rest ~* '^\W*(issued|applicable)\s')) or rest ~* '(whichever|such (later|earlier|other)|gazett)'; end if;
        end if;
      end if;
      if not v_ok and not v_seen then   -- about this document or a numbered part, but not in a wording that is certain
        v_flag := v_flag or (pre||gap) ~* this or ((pre||gap) ~* ('(?:'||para||'|\m'||own||')') and (pre||gap) !~* (para||'\s+(?:of|in|under)\s+(?:the|that)\s')) or (gap ~* '^effective date' and gap !~* '^effective date\s+(of|for)\s') or (pre ~* (lead||'it'||verb) and coalesce(prev,'') ~* (lead||this));
      end if;
      if not v_ok then v_seen := false; end if;
      pre := pre||hit;
    end loop;
    -- A second date for the same document that was not used ("... for banks and 1 July 2026 for insurers"), or a condition on who it applies to
    if v_doc then
      v_left := regexp_replace(v_left||' '||rest,'(issued?|dated|published|gazetted|updated|revised|came into (effect|force|operation))( on)?[ :–-]*'||d,'','gi');
      v_flag := v_flag or v_left ~* d or rest ~* '^\s*,?\s*(for|in the case of|in respect of|in relation to)\s';
    elsif pre = '' then   -- no date in the sentence, for example "comes into effect upon issuance"
      v_flag := s ~* (this||'[^;]{0,120}(comes?\s+into (effect|force|operation)|(be|is|becomes?)\s+effective\s+(from|on|upon|as|immediately))|'||this||'[^;]{0,120}\mtakes? effect|effective date of '||this);
    end if;
    if v_flag then kind := 'unclear'; paragraph_ref := null; date_value := null; return next; end if;
  end loop;
end $$;

-- Extension requests still waiting use the document's current date for their warning.
create or replace function public.refresh_extension_warnings(p_document_id uuid, p_date date)
returns void language sql security definer set search_path = '' as $$
  update public.remediation_date_extensions x set pd_effective_date=p_date, past_effective_date=(x.requested_due_date > p_date)
    from public.remediation_actions a join public.gap_assessment_findings f on f.id=a.finding_id join public.regulatory_clauses c on c.id=f.regulatory_clause_id
   where a.id=x.action_id and x.status='pending' and c.document_id=p_document_id
     and (x.pd_effective_date is distinct from p_date or x.past_effective_date is distinct from (x.requested_due_date > p_date))
$$;

create or replace function public.detect_document_dates(p_document_id uuid)
returns text language plpgsql security definer set search_path = '' as $$
declare v public.regulatory_documents%rowtype; v_dates date[]; v_old date[]; v_unclear boolean; v_date date; v_status text; v_entered date;
begin
  select * into v from public.regulatory_documents where id=p_document_id for update;
  if not found then return null; end if;
  select array_agg(date_value) into v_old from public.regulatory_document_dates where document_id=v.id and kind='effective';
  delete from public.regulatory_document_dates where document_id=v.id;
  insert into public.regulatory_document_dates(document_id,kind,paragraph_ref,date_value,source_clause_id,source_clause_number,source_page,source_text)
  select distinct on (x.kind,x.paragraph_ref,x.date_value) v.id,x.kind,x.paragraph_ref,x.date_value,c.id,c.clause_number,c.page_start,x.source_text
    from public.regulatory_clauses c cross join lateral public.extract_effective_dates(c.requirement_text) x
   where c.document_id=v.id and c.requirement_text ~* '(into (effect|force|operation)|tak(es?|ing) effect|with effect from|effective)' order by x.kind,x.paragraph_ref,x.date_value,c.page_start nulls last,c.clause_number;
  if not exists (select 1 from public.regulatory_document_dates where document_id=v.id and kind='effective') then   -- text blocks cover pages that produced no clause
    insert into public.regulatory_document_dates(document_id,kind,paragraph_ref,date_value,source_page,source_text)
    select distinct on (x.kind,x.paragraph_ref,x.date_value) v.id,x.kind,x.paragraph_ref,x.date_value,c.page_number,x.source_text
      from public.regulatory_chunks c cross join lateral public.extract_effective_dates(c.content) x
     where c.document_id=v.id and c.content ~* '(into (effect|force|operation)|tak(es?|ing) effect|with effect from|effective)'
       and not exists (select 1 from public.regulatory_document_dates o where o.document_id=v.id and o.kind=x.kind and o.date_value=x.date_value)
     order by x.kind,x.paragraph_ref,x.date_value,c.page_number nulls last;
    -- A block can end in the middle of the sentence that the next block holds in full.
    if exists (select 1 from public.regulatory_document_dates where document_id=v.id and kind='effective') then
      delete from public.regulatory_document_dates where document_id=v.id and kind='unclear' and source_clause_id is null; end if;
  end if;
  select array_agg(distinct date_value order by date_value) filter (where kind='effective'), coalesce(bool_or(kind='unclear'),false) into v_dates, v_unclear
    from public.regulatory_document_dates where document_id=v.id;
  v_entered := case when v.effective_date_status='not_checked' then v.effective_date else v.effective_date_entered end;
  if v.effective_date_confirmed_at is not null then
    -- A person's decision stands. A date that was not in the text before asks them to look again; only they can clear that.
    v_date := v.effective_date;
    v_status := case when exists (select 1 from unnest(v_dates) n where n is distinct from v.effective_date and n <> all(coalesce(v_old,'{}'))) then 'check' else v.effective_date_status end;
  elsif v_entered is not null then
    v_date := v_entered; v_status := case when not v_unclear and (v_dates is null or v_dates = array[v_entered]) then 'entered' else 'check' end;
  else   -- several dates: the earliest is used (it warns sooner) and Compliance is asked to check
    v_date := v_dates[1]; v_status := case when v_unclear or cardinality(v_dates)>1 then 'check' when v_dates is null then 'not_stated' else 'detected' end;
  end if;
  update public.regulatory_documents set effective_date=v_date, effective_date_status=v_status, effective_date_entered=v_entered, updated_at=now() where id=v.id
     and (effective_date is distinct from v_date or effective_date_status is distinct from v_status or effective_date_entered is distinct from v_entered);
  if v_date is distinct from v.effective_date or v_status is distinct from v.effective_date_status then
    insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
    values ('system','document_effective_date_'||v_status,'regulatory_document',v.id::text,'compliance',jsonb_build_object('effective_date',v.effective_date,'status',v.effective_date_status),
      jsonb_build_object('effective_date',v_date,'status',v_status),'{"source":"read from the document text"}');
  end if;
  if v_date is distinct from v.effective_date then perform public.refresh_extension_warnings(v.id,v_date); end if;
  return v_status;
end $$;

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
  perform public.refresh_extension_warnings(v.id,p_effective_date);
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state,metadata)
  values (auth.uid(),'user',case when v_changed then 'document_effective_date_corrected' else 'document_effective_date_confirmed' end,'regulatory_document',v.id::text,'compliance',
    jsonb_build_object('effective_date',v.effective_date,'status',v.effective_date_status),jsonb_build_object('effective_date',p_effective_date,'status','confirmed'),
    jsonb_build_object('comment',public.clean_text(p_comment)));
  return jsonb_build_object('ok',true,'document_id',v.id,'effective_date',p_effective_date,'effective_date_status','confirmed');
end $$;

-- Round = how many times the item came back to the Business Unit. Each round is chased from the start, for the same due date.
create or replace view public.reminder_subjects with (security_invoker=true) as
  select 'remediation_action'::text entity_type, x.id, x.action_title title, x.severity, x.owner_id, x.owner_business_unit_id business_unit_id, coalesce(x.revised_due_date,x.due_date) due,
     (select count(*) from public.remediation_submissions q where q.action_id=x.id and q.stage in ('returned','rejected'))::int round
    from public.remediation_actions x where x.status not in ('closed','cancelled')
     and not exists (select 1 from public.remediation_submissions r where r.action_id=x.id and r.stage in ('hod_review','compliance_review'))
  union all
  select 'cet_test', t.id, case t.kind when 'retest' then 'CET retest: ' else 'CET test: ' end||s.control_title, null, null, s.business_unit_id, t.due_date,
     (select count(*) from public.workflow_decisions w where w.entity_type='cet_test' and w.entity_id=t.id and w.decision='returned')::int
    from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where t.status='due' and s.status<>'retired'
  union all
  select 'control_issue', i.id, case i.status when 'awaiting_bu' then 'Opening of control issue ' else 'Control issue ' end||'CIM-'||lpad(i.issue_no::text,greatest(4,length(i.issue_no::text)),'0')||': '||i.title,
         i.severity, null, i.business_unit_id, public.control_issue_deadline(i.status,i.due_date,i.created_at),
     (select count(*) from public.workflow_decisions w where w.entity_type='control_issue' and w.entity_id=i.id and w.decision in ('returned','rejected'))::int
    from public.control_issues i where i.status in ('awaiting_bu','open');
revoke all on table public.reminder_subjects from public, anon, authenticated, service_role;

create or replace function public.regulatory_clauses_read_dates()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  for v in select distinct document_id from new_rows loop
    begin perform public.detect_document_dates(v);
    exception when others or query_canceled then   -- also when it takes too long: reading a date must never stop a document from being saved
      insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,metadata)
      values ('system','document_date_reading_failed','regulatory_document',v::text,'compliance',jsonb_build_object('error',left(sqlerrm,300)));
    end;
  end loop;
  return null;
end $$;

create or replace function public.evaluate_reminders_v1(p_as_of date, p_types text[])
returns jsonb language plpgsql security definer set search_path = '' as $$
declare a record; r record; v_days int; v_stage text; v_off int; v_fire boolean; v_key text; v_count int; v_last date; v_id uuid;
  v_generated int := 0; v_action_generated int; v_failed int := 0; v_errors jsonb := '[]'::jsonb; v_type text;
begin
  -- Without usable rules a run would look fine and send nothing. The other kinds of item still get their reminders.
  foreach v_type in array p_types loop
    if not exists (select 1 from public.escalation_rules e where e.is_active and e.module_key='compliance'
                    and e.entity_type=v_type and e.conditions ? 'stage') then
      v_failed := v_failed + 1;
      v_errors := v_errors || jsonb_build_object('entity_type',v_type,'error','No active reminder rules: the settings have not been applied to the reminder engine');
    end if;
  end loop;
  for a in select x.* from public.reminder_subjects x where x.entity_type = any(p_types) order by x.entity_type, x.id
  loop
    v_action_generated := 0;
    begin   -- one faulty item must not stop the others
      v_days := a.due - p_as_of;
      for r in select e.*, e.conditions->>'stage' st from public.escalation_rules e
                where e.is_active and e.module_key='compliance' and e.entity_type=a.entity_type and e.conditions ? 'stage'
                order by array_position(array['owner_pre','owner_due','owner_repeat','hod_pre','hod_overdue','hoc_overdue'], e.conditions->>'stage'), e.trigger_offset_days
      loop
        v_stage := r.st; v_off := r.trigger_offset_days; v_fire := false;
        v_key := a.id||':'||v_stage||':'||a.due||case when a.round>0 then ':r'||a.round else '' end;
        select count(*), max(m.as_of_date) into v_count, v_last from public.reminders m
         where m.entity_type=a.entity_type and m.entity_id=a.id and m.due_date=a.due and m.chase_round=a.round and m.stage=v_stage and m.status<>'cancelled';

        if v_stage = 'owner_pre' then
          -- Nearest configured day only, and only if nothing was sent since that day was reached.
          v_key := v_key||':'||v_off;
          v_fire := v_days between 1 and v_off
            and v_off = (select min(e2.trigger_offset_days) from public.escalation_rules e2 where e2.is_active and e2.module_key='compliance'
                          and e2.entity_type=a.entity_type and e2.conditions->>'stage'='owner_pre' and e2.trigger_offset_days >= v_days)
            and not exists (select 1 from public.reminders m where m.entity_type=a.entity_type and m.entity_id=a.id
                             and m.due_date=a.due and m.chase_round=a.round and m.stage='owner_pre' and m.status<>'cancelled' and m.days_to_due <= v_off);
        elsif v_stage = 'owner_due' then
          v_fire := v_days <= 0 and v_count = 0
            and not exists (select 1 from public.reminders m where m.entity_type=a.entity_type and m.entity_id=a.id
                             and m.due_date=a.due and m.chase_round=a.round and m.stage='owner_repeat' and m.status<>'cancelled');
        elsif v_stage = 'owner_repeat' then
          v_key := v_key||':'||p_as_of;
          select max(m.as_of_date) into v_last from public.reminders m where m.entity_type=a.entity_type and m.entity_id=a.id
             and m.due_date=a.due and m.chase_round=a.round and m.stage in ('owner_due','owner_repeat') and m.status<>'cancelled';
          v_fire := v_days <= -1 and v_count < r.max_repeats
            and (v_last is null or p_as_of - v_last >= r.repeat_interval_hours/24);
        elsif v_stage = 'hod_pre' then
          v_fire := v_days between 0 and v_off and v_count = 0;
        elsif v_stage = 'hod_overdue' then
          v_fire := v_days <= -v_off and v_count = 0;
        elsif v_stage = 'hoc_overdue' then
          v_fire := v_days < 0 and v_count = 0 and exists (select 1 from public.reminders m where m.entity_type=a.entity_type
             and m.entity_id=a.id and m.due_date=a.due and m.chase_round=a.round and m.stage='hod_overdue' and m.status='sent' and p_as_of - m.sent_for_date >= v_off);
        end if;
        continue when not coalesce(v_fire,false);

        v_id := null;
        insert into public.reminders(entity_type,entity_id,reminder_type,channel,scheduled_for,status,escalation_level,payload,
          escalation_rule_id,recipient_type,recipient_role,recipient_business_unit_id,repeat_number,dedupe_key,metadata,
          stage,due_date,days_to_due,as_of_date,chase_round)
        values (a.entity_type,a.id,
          case v_stage when 'owner_pre' then 'upcoming_due' when 'hod_pre' then 'upcoming_due' when 'owner_due' then 'due_date'
                       when 'owner_repeat' then 'overdue_repeat' else 'overdue_escalation' end,
          r.channel,(p_as_of + time '09:00') at time zone 'Asia/Kuala_Lumpur','pending',r.escalation_level,
          jsonb_build_object(case a.entity_type when 'remediation_action' then 'action_id' else 'item_id' end,a.id,'action_title',a.title,'severity',a.severity,'effective_due_date',a.due,
            'days_to_due',v_days,'rule_name',r.name,'template',r.message_template,
            'message',public.render_reminder_message(r.message_template,a.title,a.due,p_as_of)),
          r.id,r.recipient_type,r.recipient_role,a.business_unit_id,v_count+1,v_key,
          jsonb_build_object('evaluated_as_of',p_as_of,'engine_version','automation-a-v2'),v_stage,a.due,v_days,p_as_of,a.round)
        on conflict (dedupe_key) where dedupe_key is not null do nothing returning id into v_id;

        if v_id is not null then
          v_action_generated := v_action_generated + 1;
          insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,recipient_reference,attempt_number,outcome,payload)
          values (v_id,'queued',r.channel,r.recipient_type,coalesce(r.recipient_role,'owner'),1,'pending',jsonb_build_object('as_of',p_as_of,'stage',v_stage));
          insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,after_state,metadata)
          values ('system','reminder_queued','reminder',v_id::text,'compliance',
            jsonb_build_object('entity_type',a.entity_type,'action_id',a.id,'stage',v_stage,'level',r.escalation_level,'due_date',a.due),jsonb_build_object('rule_id',r.id,'as_of',p_as_of));
        end if;
      end loop;
      v_generated := v_generated + v_action_generated;
    exception when others then
      v_failed := v_failed + 1;
      if v_failed <= 10 then v_errors := v_errors || jsonb_build_object('entity_type',a.entity_type,'action_id',a.id,'error',left(sqlerrm,300)); end if;
    end;
  end loop;
  return jsonb_build_object('ok',v_failed=0,'as_of',p_as_of,'generated',v_generated,'failed',v_failed,'errors',v_errors,
    'pending_total',(select count(*) from public.reminders where status='pending'));
end $$;

create or replace function public.dispatch_due_reminders_v1(p_as_of timestamptz default now(), p_limit integer default 100)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.reminders%rowtype; a record; t record; v_date date := (p_as_of at time zone 'Asia/Kuala_Lumpur')::date;
  v_sent int := 0; v_failed int := 0; v_cancelled int := 0; v_rerouted int := 0; v_errors jsonb := '[]'::jsonb; v_msg text; v_n int; v_err text;
begin
  for r in select * from public.reminders where status in ('pending','failed') and scheduled_for <= p_as_of
    order by escalation_level desc, scheduled_for for update skip locked limit greatest(1,least(p_limit,10000))
  loop
    begin
      v_msg := r.payload->>'message'; v_n := 0;
      select 1 + count(*) into v_n from public.reminder_delivery_events where reminder_id=r.id and event_type in ('sent','failed');
      if r.entity_type in ('remediation_action','cet_test','control_issue') and r.stage is not null and r.stage <> 'legacy' then
        select x.* into a from public.reminder_subjects x where x.entity_type = r.entity_type and x.id = r.entity_id;
        if not found or a.due is distinct from r.due_date or a.round <> r.chase_round then
          update public.reminders set status='cancelled', dedupe_key=null, error_message=null where id=r.id;
          insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,attempt_number,outcome,payload)
          values (r.id,'cancelled',r.channel,r.recipient_type,v_n,'cancelled','{"reason":"No longer waiting for the Business Unit, or due date changed"}');
          v_cancelled := v_cancelled + 1; continue;
        end if;
        select * into t from public.resolve_remediation_recipient(r.stage, a.owner_id, a.business_unit_id);
        if not found then raise exception 'No active user can receive this reminder (stage %)', r.stage; end if;
        v_msg := coalesce(public.render_reminder_message(r.payload->>'template', a.title, a.due, v_date), v_msg)
                 || coalesce(' '||case r.entity_type when 'remediation_action' then t.note else replace(t.note,'the action','this item') end,'');
        if t.note is not null then v_rerouted := v_rerouted + 1; end if;
        update public.reminders set recipient_type=t.rtype, recipient_user_id=t.user_id, recipient_role=t.rrole, recipient_business_unit_id=t.bu,
          payload = payload || jsonb_build_object('message',v_msg), metadata = metadata || jsonb_build_object('reroute_note',t.note)
         where id=r.id returning * into r;
      end if;
      -- In-app delivery: the reminder is visible to its recipients once sent. Email can be added here later.
      update public.reminders set status='sent', sent_at=now(), dispatched_at=now(), sent_for_date=v_date, error_message=null where id=r.id;
      insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,recipient_reference,attempt_number,outcome,payload)
      values (r.id,'sent',r.channel,r.recipient_type,coalesce(r.recipient_user_id::text,r.recipient_role,r.recipient_business_unit_id::text),v_n,'success',r.payload);
      insert into public.audit_events(actor_type,action,entity_type,entity_id,module_key,after_state,metadata)
      values ('system','reminder_sent','reminder',r.id::text,'compliance',
        jsonb_build_object('status','sent','channel',r.channel,'recipient_type',r.recipient_type,'recipient_role',r.recipient_role),
        jsonb_build_object('entity_type',r.entity_type,'action_id',r.entity_id,'stage',r.stage,'escalation_level',r.escalation_level,'repeat_number',r.repeat_number));
      v_sent := v_sent + 1;
    exception when others then
      v_err := left(sqlerrm,300);
      update public.reminders set status='failed', dispatched_at=now(), error_message=v_err where id=r.id;
      insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,attempt_number,outcome,error_message)
      values (r.id,'failed',r.channel,r.recipient_type,greatest(v_n,1),'failure',v_err);
      v_failed := v_failed + 1;
      if v_failed <= 10 then v_errors := v_errors || jsonb_build_object('reminder_id',r.id,'action_id',r.entity_id,'error',v_err); end if;
    end;
  end loop;
  return jsonb_build_object('ok',v_failed=0,'sent',v_sent,'failed',v_failed,'cancelled',v_cancelled,'rerouted',v_rerouted,
    'processed',v_sent+v_failed+v_cancelled,'errors',v_errors);
end $$;

create or replace function public.run_reminder_cycle_v1(p_as_of date default current_date, p_dispatch boolean default true)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare e jsonb; d jsonb := '{"sent":0,"failed":0,"cancelled":0,"rerouted":0,"errors":[]}'::jsonb; v_left int := 0; v_failed int; v_superseded int := 0;
  v_end timestamptz := (p_as_of + time '23:59:59') at time zone 'Asia/Kuala_Lumpur';
begin
  e := public.evaluate_reminders_v1(p_as_of, array['remediation_action','cet_test','control_issue']);
  if p_dispatch then
    -- After a delivery gap, send only the newest waiting reminder per item and audience, not the backlog.
    with waiting as (
      select r.id, row_number() over (partition by r.entity_id, split_part(r.stage,'_',1)
               order by r.chase_round desc, r.as_of_date desc, array_position(array['owner_pre','owner_due','owner_repeat','hod_pre','hod_overdue','hoc_overdue'], r.stage) desc) n
        from public.reminders r where r.entity_type in ('remediation_action','cet_test','control_issue') and r.status in ('pending','failed') and r.stage <> 'legacy'
    ), c as (
      update public.reminders r set status='cancelled', dedupe_key=null, error_message=null from waiting w where w.id=r.id and w.n>1
      returning r.id, r.channel, r.recipient_type)
    insert into public.reminder_delivery_events(reminder_id,event_type,channel,recipient_type,outcome,payload)
    select id,'cancelled',channel,recipient_type,'cancelled','{"reason":"Replaced by a newer reminder"}' from c;
    get diagnostics v_superseded = row_count;
    d := public.dispatch_due_reminders_v1(v_end, 10000);
    select count(*) into v_left from public.reminders where status='pending' and scheduled_for <= v_end;
  end if;
  v_failed := (e->>'failed')::int + (d->>'failed')::int;
  return jsonb_build_object('ok', v_failed = 0 and v_left = 0, 'as_of', p_as_of,
    'generated',(e->>'generated')::int,'sent',(d->>'sent')::int,'failed',v_failed,'cancelled',(d->>'cancelled')::int + v_superseded,
    'rerouted',(d->>'rerouted')::int,'not_dispatched',v_left,'errors',(e->'errors')||(d->'errors'),
    'upcoming',(select count(*) from public.reminders where as_of_date=p_as_of and reminder_type='upcoming_due'),
    'due_today',(select count(*) from public.reminders where as_of_date=p_as_of and reminder_type='due_date'),
    'overdue',(select count(*) from public.reminders where as_of_date=p_as_of and reminder_type in ('overdue_escalation','overdue_repeat')),
    'management_escalations',(select count(*) from public.reminders where as_of_date=p_as_of and stage='hoc_overdue'));
end $$;

create or replace function public.get_compliance_overview_v1(p_business_unit_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_today date := public.malaysia_today();
begin
  perform public.require_app_permission('page:home');
  if p_business_unit_id is not null and not exists (select 1 from public.business_units where id=p_business_unit_id) then raise exception 'Business Unit not found'; end if;
  return (
  with act as (
    select a.id, a.severity, a.status, a.owner_business_unit_id bu, coalesce(a.revised_due_date,a.due_date) due, s.stage sub, x.stage ext, x.past_effective_date past, c.classification cls
      from public.remediation_actions a
      left join public.remediation_submissions s on s.action_id=a.id and s.stage in ('hod_review','compliance_review')
      left join lateral (select e.stage,e.past_effective_date from public.remediation_date_extensions e where e.action_id=a.id and e.status='pending' order by e.requested_at desc limit 1) x on true
      left join public.gap_assessment_findings f on f.id=a.finding_id left join public.regulatory_clauses c on c.id=f.regulatory_clause_id
     where a.status not in ('closed','cancelled') and (p_business_unit_id is null or a.owner_business_unit_id=p_business_unit_id)
  ), tests as (
    select t.*, s.business_unit_id bu from public.cet_tests t join public.cet_schedules s on s.id=t.schedule_id where p_business_unit_id is null or s.business_unit_id=p_business_unit_id
  ), iss as (
    select i.*, public.control_issue_deadline(i.status,i.due_date,i.created_at) deadline from public.control_issues i where p_business_unit_id is null or i.business_unit_id=p_business_unit_id
  ), late as (   -- every overdue item once, with the highest level already alerted for its current due date
    select w.kind, coalesce((select max(case r.stage when 'hoc_overdue' then 2 when 'hod_overdue' then 1 else 0 end) from public.reminders r
             where r.entity_type=w.kind and r.entity_id=w.id and r.due_date=w.due and r.status='sent'),0) lvl
      from (select 'remediation_action' kind,id,due from act union all select 'cet_test',id,due_date from tests where status='due'
            union all select 'control_issue',id,deadline from iss where status<>'closed') w where w.due < v_today
  ), latest as (select distinct on (g.regulatory_document_id) g.id, g.regulatory_document_id doc from public.gap_assessments g
     join public.regulatory_documents d on d.id=g.regulatory_document_id where g.status<>'cancelled' and not public.is_test_document(d.document_code,d.title) order by g.regulatory_document_id, g.created_at desc, g.id)
  select jsonb_build_object(
    'as_of', now(), 'business_unit_id', p_business_unit_id,
    -- Gap assessments belong to the organisation, so this part does not change with the unit filter.
    'posture_by_document', (select coalesce(jsonb_agg(j order by j->>'title'),'[]'::jsonb) from (
        select jsonb_build_object('document_id',d.id,'title',d.title,'document_code',d.document_code,'assessment_id',l.id,'total',count(f.id),
          'compliant',count(f.id) filter (where f.outcome='compliant'),'partially_compliant',count(f.id) filter (where f.outcome='partially_compliant'),
          'non_compliant',count(f.id) filter (where f.outcome='non_compliant'),'not_applicable',count(f.id) filter (where f.outcome='not_applicable'),
          'not_assessed',count(f.id) filter (where coalesce(f.outcome,'not_assessed')='not_assessed'),
          'awaiting_confirmation',count(f.id) filter (where coalesce(f.status,'draft') not in ('confirmed','remediated'))) j
        from latest l join public.regulatory_documents d on d.id=l.doc left join public.gap_assessment_findings f on f.assessment_id=l.id group by d.id,l.id) q),
    'open_actions_by_unit', (select coalesce(jsonb_agg(j order by j->>'business_unit'),'[]'::jsonb) from (
        select jsonb_build_object('business_unit_id',a.bu,'business_unit',coalesce(b.name,'No Business Unit'),'total',count(*),'low',count(*) filter (where a.severity='low'),
          'medium',count(*) filter (where a.severity='medium'),'high',count(*) filter (where a.severity='high'),'critical',count(*) filter (where a.severity='critical'),
          'not_rated',count(*) filter (where coalesce(a.severity,'') not in ('low','medium','high','critical')),'overdue',count(*) filter (where a.due<v_today)) j
        from act a left join public.business_units b on b.id=a.bu group by a.bu,b.name) q),
    'open_actions_by_requirement', (select jsonb_build_object('standard',count(*) filter (where cls='S'),'guidance',count(*) filter (where cls='G'),'not_tagged',count(*) filter (where coalesce(cls,'') not in ('S','G'))) from act),
    -- Who has to act next. Each open item is counted once.
    'waiting_for', (select jsonb_agg(jsonb_build_object('step',s.step,'label',s.label,'remediation',s.rem,'cet',s.cet,'issues',s.iss,'total',s.rem+s.cet+s.iss) order by s.o) from (values
        (1,'bu','BU owner',(select count(*) from act where sub is null and ext is null)::int,(select count(*) from tests where status='due' and (kind='retest' or due_date<=v_today+30))::int,(select count(*) from iss where status in ('awaiting_bu','open'))::int),
        (2,'hod','HOD',(select count(*) from act where sub='hod_review' or (sub is null and ext='hod'))::int,0,(select count(*) from iss where status='hod_review')::int),
        (3,'compliance','Compliance',(select count(*) from act where sub='compliance_review' or (sub is null and ext='compliance'))::int,(select count(*) from tests where status='submitted')::int,(select count(*) from iss where status='compliance_review')::int),
        (4,'head_compliance','Head of Compliance',(select count(*) from act where sub is null and ext='head_compliance')::int,
           (select count(*) from public.cet_schedules s where s.status='retirement_requested' and (p_business_unit_id is null or s.business_unit_id=p_business_unit_id))::int,0)) s(o,step,label,rem,cet,iss)),
    'overdue_by_level', (select jsonb_build_object('total',count(*),'not_escalated',count(*) filter (where lvl=0),'hod',count(*) filter (where lvl=1),'head_compliance',count(*) filter (where lvl=2),
        'remediation',count(*) filter (where kind='remediation_action'),'cet',count(*) filter (where kind='cet_test'),'issues',count(*) filter (where kind='control_issue')) from late),
    'cet_by_month', (select jsonb_agg(jsonb_build_object('month',to_char(m,'YYYY-MM'),'passed',(select count(*) from tests t where t.status='passed' and date_trunc('month',t.reviewed_at at time zone 'Asia/Kuala_Lumpur')=m),
        'failed',(select count(*) from tests t where t.status='failed' and date_trunc('month',t.reviewed_at at time zone 'Asia/Kuala_Lumpur')=m)) order by m)
        from generate_series(date_trunc('month',v_today::timestamp)-interval '11 months',date_trunc('month',v_today::timestamp),interval '1 month') m),
    'cet', (select jsonb_build_object('due_30_days',count(*) filter (where status='due' and due_date between v_today and v_today+30),'overdue',count(*) filter (where status='due' and due_date<v_today),'awaiting_review',count(*) filter (where status='submitted')) from tests),
    'issues', (select jsonb_build_object('open',count(*) filter (where status<>'closed'),'closed',count(*) filter (where status='closed'),'repeat_open',count(*) filter (where status<>'closed' and is_repeat),
        'overdue',count(*) filter (where status<>'closed' and deadline<v_today),'low',count(*) filter (where status<>'closed' and severity='low'),'medium',count(*) filter (where status<>'closed' and severity='medium'),
        'high',count(*) filter (where status<>'closed' and severity='high'),'critical',count(*) filter (where status<>'closed' and severity='critical')) from iss),
    'extensions', (select jsonb_build_object('pending',count(*) filter (where ext is not null),'hod',count(*) filter (where ext='hod'),'compliance',count(*) filter (where ext='compliance'),'head_compliance',count(*) filter (where ext='head_compliance'),
        'past_effective_date',count(*) filter (where ext is not null and past),
        'approved_12_months',(select count(*) from public.remediation_date_extensions e join public.remediation_actions a on a.id=e.action_id where e.status='approved' and e.reviewed_at>=now()-interval '12 months' and (p_business_unit_id is null or a.owner_business_unit_id=p_business_unit_id))) from act),
    'documents', (select jsonb_build_object('total',count(*),'effective_date_to_confirm',count(*) filter (where effective_date_status in ('detected','check','entered')),'effective_date_not_stated',count(*) filter (where effective_date_status='not_stated')) from public.regulatory_documents where status='active' and not public.is_test_document(document_code,title))));
end $$;

revoke all on function public.is_test_document(text,text), public.parse_written_date(text), public.extract_effective_dates(text), public.refresh_extension_warnings(uuid,date),
  public.detect_document_dates(uuid), public.evaluate_reminders_v1(date,text[]), public.dispatch_due_reminders_v1(timestamptz,integer),
  public.run_reminder_cycle_v1(date,boolean), public.regulatory_clauses_read_dates() from public, anon, authenticated, service_role;

-- Read the existing documents again with the new rules.
-- A date typed before 040 is taken back from the first audit entry, in case 040 already replaced it.
update public.regulatory_documents d set effective_date_entered=q.typed from (
    select distinct on (entity_id) entity_id, (before_state->>'effective_date')::date typed from public.audit_events
     where entity_type='regulatory_document' and actor_type='system' and action like 'document_effective_date_%' and before_state->>'status'='not_checked' order by entity_id, id) q
 where q.entity_id=d.id::text and q.typed is not null and d.effective_date_entered is null;
select public.detect_document_dates(id) from public.regulatory_documents;

notify pgrst, 'reload schema';
commit;
