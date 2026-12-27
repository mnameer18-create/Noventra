-- 057: screens show a person's name instead of the e-mail address. Only the administrator gives names, so nobody can use the name of another person.
-- The audit log keeps the e-mail address.
begin;
alter table public.user_roles add column if not exists display_name text;

create or replace function public.person_label(p_user uuid) returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select nullif(btrim(r.display_name),'') from public.user_roles r where r.user_id=p_user),(select u.email from auth.users u where u.id=p_user))
$$;
revoke all on function public.person_label(uuid) from public, anon, authenticated;

create or replace function public.set_person_name_v1(p_user_id uuid, p_name text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v text := nullif(regexp_replace(btrim(coalesce(p_name,'')),'\s+',' ','g'),''); b text;
begin
  perform public.require_app_permission('admin_users');
  if length(v)>80 then raise exception 'Use a name of up to 80 characters'; end if;
  if v ~ '[[:cntrl:]<>]' then raise exception 'This name has characters that cannot be used'; end if;
  select display_name into b from public.user_roles where user_id=p_user_id for update; if not found then raise exception 'Give this person a role first'; end if;
  if v is not null and exists (select 1 from public.user_roles where user_id<>p_user_id and lower(display_name)=lower(v)) then raise exception 'Another person already has this name. Add an initial or a second name'; end if;
  if b is not distinct from v then return jsonb_build_object('ok',true); end if;
  update public.user_roles set display_name=v where user_id=p_user_id;
  insert into public.audit_events(actor_user_id,actor_type,action,entity_type,entity_id,module_key,before_state,after_state)
    values(auth.uid(),'admin','person_name_changed','user',p_user_id::text,'administration',jsonb_build_object('display_name',b),jsonb_build_object('display_name',v));
  return jsonb_build_object('ok',true);
end $$;
revoke all on function public.set_person_name_v1(uuid,text) from public, anon;
grant execute on function public.set_person_name_v1(uuid,text) to authenticated;

do $$
declare x record; d text; n text;
begin
  for x in select * from (values ('public.workflow_trail(text,uuid)','''by'',u.email','''by'',public.person_label(d.actor_user_id)'),
    ('public.workflow_file_json(uuid)','''uploaded_by'',u.email','''uploaded_by'',public.person_label(f.uploaded_by)'),
    ('public.get_gap_assessment_workspace_v2(uuid)','(select u.email from auth.users u where u.id = f.assessed_by)','public.person_label(f.assessed_by)'),
    ('public.admin_list_users_v1()','''email'', u.email,','''email'', u.email, ''name'', (select r9.display_name from public.user_roles r9 where r9.user_id=u.id),')) v(f,a,b) loop
    d := pg_get_functiondef(x.f::regprocedure); continue when position(x.b in d)>0; n := replace(d,x.a,x.b);
    if n=d then raise exception '% is not as expected', x.f; end if; execute n;
  end loop;
end $$;
notify pgrst, 'reload schema';
commit;
