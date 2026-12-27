-- 055: no limit on the number of AI requests one person may make in a day (owner, 27 Dec 2026). The spending limit for a month, the off switch and the use record stay.
begin;
do $$
declare d text := pg_get_functiondef('public.ai_begin_v1(text,jsonb)'::regprocedure); n text;
begin
  if position('requests_per_person_per_day' in d)=0 then return; end if;
  n := regexp_replace(d,'\n  if \(select count[^\n]*requests_per_person_per_day[^\n]*','');
  if position('requests_per_person_per_day' in n)>0 or length(d)-length(n)>400 then raise exception 'ai_begin_v1 is not as expected'; end if;
  execute n;
end $$;
update public.automation_setting_catalog set value_schema=value_schema-'requests_per_person_per_day', default_value=default_value-'requests_per_person_per_day',
  description='Whether Noventra may ask the AI, and the most it may cost in a calendar month.' where setting_key='ai.service';
notify pgrst, 'reload schema';
commit;
