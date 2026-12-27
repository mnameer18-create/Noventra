-- 059: the second audience of reports is called "Management meeting" (was MARCC). Each client can still change the names in Setup.
begin;
alter table public.client_profile alter column committees set default array['Board','Management meeting'];
update public.client_profile set committees = array_replace(committees,'MARCC','Management meeting') where 'MARCC' = any(committees) and not 'Management meeting' = any(committees);
commit;
