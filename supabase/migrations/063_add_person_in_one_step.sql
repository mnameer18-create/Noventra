-- 063: a person is added in one step (email, name, role, unit). A name is required, checked by the server.
--   * p_check=true tests everything before the account is created, so no half-made person is left behind.
--   * The two older calls (role only, name only) are closed to signed-in people, so the name cannot be skipped.
begin;
create or replace function public.save_person_v1(p_user_id uuid, p_email text, p_name text, p_role text, p_business_unit_code text default null, p_check boolean default false)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_name text := nullif(regexp_replace(btrim(coalesce(p_name,'')),'\s+',' ','g'),''); v_role text := nullif(lower(btrim(p_role)),''); v_email text := lower(public.clean_text(p_email));
  v_unit text := case when lower(btrim(p_role)) in ('bu_head','bu_maker') then upper(btrim(p_business_unit_code)) end; v_id uuid := p_user_id; b record; r jsonb := '{}';
begin
  perform public.require_app_permission('admin_users');
  if v_role is null or not (v_role='none' or public.admin_list_users_v1()->'roles' ? v_role) then raise exception 'Choose a role'; end if;
  if v_name is null and v_role<>'none' then raise exception 'Enter the person''s name'; end if;
  if length(v_name)>80 then raise exception 'Use a name of up to 80 characters'; end if;
  if v_name ~ '[[:cntrl:]<>]' then raise exception 'This name has characters that cannot be used'; end if;
  if v_role in ('bu_head','bu_maker') and not exists (select 1 from public.business_units u where u.code=v_unit and u.is_active) then raise exception 'Choose a Business Unit'; end if;
  if p_check then
    if v_role='none' then raise exception 'Choose a role'; end if;
    if v_email is null or length(v_email)>200 or v_email !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then raise exception 'Enter a valid email address'; end if;
    if exists (select 1 from auth.users a where lower(a.email)=v_email) then raise exception 'This email is already in the list. Use Change to give the role, or New link for a new invitation'; end if;
  elsif v_id is null then select a.id into v_id from auth.users a where lower(a.email)=v_email; if v_id is null then raise exception 'User not found'; end if; end if;
  if v_name is not null and exists (select 1 from public.user_roles x where x.user_id is distinct from v_id and lower(x.display_name)=lower(v_name)) then raise exception 'Another person already has this name. Add an initial or a second name'; end if;
  if p_check then return jsonb_build_object('ok',true); end if;
  select x.role, x.is_active, u.code into b from public.user_roles x left join public.business_units u on u.id=x.business_unit_id where x.user_id=v_id;
  if not (coalesce(b.is_active,false) and b.role=v_role and b.code is not distinct from v_unit) then r := public.admin_set_user_role_v1(v_id,v_role,v_unit); end if;
  if v_name is not null and exists (select 1 from public.user_roles x where x.user_id=v_id) then perform public.set_person_name_v1(v_id,v_name); end if;
  return jsonb_build_object('ok',true,'user_id',v_id,'note',r->>'note');
end $$;
revoke all on function public.save_person_v1(uuid,text,text,text,text,boolean) from public, anon, authenticated, service_role;
grant execute on function public.save_person_v1(uuid,text,text,text,text,boolean) to authenticated;
revoke execute on function public.admin_set_user_role_v1(uuid,text,text), public.set_person_name_v1(uuid,text) from public, anon, authenticated;
notify pgrst, 'reload schema';
commit;
