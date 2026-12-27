-- 057: only the administrator gives names; screens show the name, the audit log keeps the e-mail address. Everything is rolled back.
begin;
insert into auth.users(id,email) values ('00000000-0000-0000-0057-000000000001','a57@example.test'),('00000000-0000-0000-0057-000000000002','b57@example.test'),('00000000-0000-0000-0057-000000000003','c57@example.test');
insert into public.user_roles(user_id,role) values ('00000000-0000-0000-0057-000000000001','admin'),('00000000-0000-0000-0057-000000000002','compliance_manager');
do $$
declare a text:='00000000-0000-0000-0057-000000000001'; b text:='00000000-0000-0000-0057-000000000002'; c text:='00000000-0000-0000-0057-000000000003'; n int; ok boolean;
begin
  if public.person_label(b::uuid)<>'b57@example.test' then raise exception 'no name: the e-mail address is shown'; end if;
  perform set_config('request.jwt.claim.sub',a,true);
  perform public.set_person_name_v1(b::uuid,'  Aisyah   Karim ');
  if public.person_label(b::uuid)<>'Aisyah Karim' then raise exception 'name not shown'; end if;
  if not exists (select 1 from jsonb_path_query(public.admin_list_users_v1(),'$.users[*]') u where u->>'name'='Aisyah Karim' and u->>'email'='b57@example.test') then raise exception 'list has no name'; end if;
  select count(*) into n from public.audit_events where action='person_name_changed' and entity_id=b; if n<>1 then raise exception 'audit %',n; end if;
  perform public.set_person_name_v1(b::uuid,'Aisyah Karim'); select count(*) into n from public.audit_events where action='person_name_changed' and entity_id=b; if n<>1 then raise exception 'same name was logged again'; end if;
  foreach c in array array['x|'||c||'|Someone','x|'||a||'|aisyah karim','x|'||b||'|<b>x</b>','x|'||b||'|'||repeat('n',81)] loop
    ok:=false; begin perform public.set_person_name_v1(split_part(c,'|',2)::uuid,split_part(c,'|',3)); exception when others then ok:=true; end; if not ok then raise exception 'accepted: %',c; end if; end loop;
  perform set_config('request.jwt.claim.sub',b,true);
  ok:=false; begin perform public.set_person_name_v1(b::uuid,'Somebody Else'); exception when others then ok:=true; end; if not ok then raise exception 'a manager could change a name'; end if;
  if has_function_privilege('authenticated','public.person_label(uuid)','execute') or has_function_privilege('anon','public.set_person_name_v1(uuid,text)','execute') then raise exception 'too many rights'; end if;
end $$;
rollback;
