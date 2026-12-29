-- 063: adding a person needs a name and a role, in one step. Everything is rolled back.
begin;
insert into auth.users(id,email) values ('00000000-0000-0000-0063-000000000001','a63@example.test'),('00000000-0000-0000-0063-000000000002','b63@example.test'),('00000000-0000-0000-0063-000000000003','c63@example.test');
insert into public.user_roles(user_id,role,display_name) values ('00000000-0000-0000-0063-000000000001','admin','Admin Sixty Three'),('00000000-0000-0000-0063-000000000003','compliance_manager','Cara Sixty Three');
insert into public.business_units(code,name) values ('T63','Unit 63');
create function pg_temp.fails(q text, want text) returns void language plpgsql as $$
begin begin execute q; exception when others then if sqlerrm not ilike '%'||want||'%' then raise exception 'wrong message for %: %',q,sqlerrm; end if; return; end; raise exception 'accepted: %',q; end $$;
do $$
declare a text:='00000000-0000-0000-0063-000000000001'; b uuid:='00000000-0000-0000-0063-000000000002'; c text:='00000000-0000-0000-0063-000000000003'; n int;
begin
  perform set_config('request.jwt.claim.sub',a,true);
  perform public.save_person_v1(null,'new63@example.test','New Person','compliance_executive',null,true);
  if exists (select 1 from public.user_roles where display_name='New Person') then raise exception 'a check saved something'; end if;
  perform pg_temp.fails('select public.save_person_v1(null,''new63@example.test'','' '',''compliance_executive'',null,true)','Enter the person');
  perform pg_temp.fails('select public.save_person_v1(null,''new63@example.test'',''New Person'',null,null,true)','Choose a role');
  perform pg_temp.fails('select public.save_person_v1(null,''new63@example.test'',''New Person'',''none'',null,true)','Choose a role');
  perform pg_temp.fails('select public.save_person_v1(null,''new63@example.test'',''New Person'',''king'',null,true)','Choose a role');
  perform pg_temp.fails('select public.save_person_v1(null,''new63@example.test'',''New Person'',''bu_maker'',null,true)','Choose a Business Unit');
  perform pg_temp.fails('select public.save_person_v1(null,''new63'',''New Person'',''compliance_executive'',null,true)','valid email');
  perform pg_temp.fails('select public.save_person_v1(null,''B63@example.test'',''New Person'',''compliance_executive'',null,true)','already in the list');
  perform pg_temp.fails('select public.save_person_v1(null,''new63@example.test'',''cara  sixty three'',''compliance_executive'',null,true)','already has this name');
  perform pg_temp.fails('select public.save_person_v1(null,''b63@example.test'',null,''compliance_executive'')','Enter the person');
  perform public.save_person_v1(null,'B63@example.test','  Ben   Sixty ','bu_maker','t63');
  if (select role||'|'||display_name||'|'||is_active from public.user_roles where user_id=b)<>'bu_maker|Ben Sixty|true' then raise exception 'not saved'; end if;
  select count(*) into n from public.audit_events where entity_id=b::text; if n<>2 then raise exception 'audit %',n; end if;
  perform public.save_person_v1(b,null,'Ben Sixty','bu_maker','T63'); select count(*) into n from public.audit_events where entity_id=b::text; if n<>2 then raise exception 'no change was logged'; end if;
  perform pg_temp.fails(format('select public.save_person_v1(%L,null,''Ben Sixty'',''risk_king'')',b),'Choose a role');
  perform public.save_person_v1(b,null,null,'none'); if (select is_active or display_name<>'Ben Sixty' from public.user_roles where user_id=b) then raise exception 'access not removed'; end if;
  perform pg_temp.fails(format('select public.save_person_v1(%L,null,''Me'',''compliance_manager'')',a),'own role');
  perform set_config('request.jwt.claim.sub',c,true); perform pg_temp.fails(format('select public.save_person_v1(%L,null,''X'',''admin'')',b),'denied');
  if has_function_privilege('anon','public.save_person_v1(uuid,text,text,text,text,boolean)','execute') or has_function_privilege('authenticated','public.admin_set_user_role_v1(uuid,text,text)','execute') or has_function_privilege('authenticated','public.set_person_name_v1(uuid,text)','execute') then raise exception 'too many rights'; end if;
end $$;
rollback;
