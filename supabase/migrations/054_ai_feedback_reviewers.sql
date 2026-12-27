-- 054: a gap suggestion is shown to every Compliance reviewer, so each of them can say if it was correct. Before, only the person who asked could, and others got an error.
-- Other AI answers are still seen and rated only by the person who asked. The first Yes or No stays, and who gave it is kept.
begin;
alter table public.ai_requests add column if not exists feedback_by uuid;
update public.ai_requests set feedback_by=user_id where feedback is not null and feedback_by is null;
create or replace function public.ai_feedback_v1(p_request_id uuid, p_feedback text) returns void language plpgsql security definer set search_path = '' as $$
declare r public.ai_requests;
begin
  if public.current_app_role() is null then raise exception 'Access denied'; end if;
  if p_feedback is null or p_feedback not in ('used','helpful','not_correct') then raise exception 'Unknown feedback'; end if;
  select * into r from public.ai_requests where id=p_request_id and status='done' for update;
  if not found or not (r.user_id=auth.uid() or (r.task='gap_suggest' and public.user_has_app_permission(auth.uid(),'gap_review') and public.user_has_app_permission(auth.uid(),'intelligence_ask'))) then raise exception 'This answer was not found'; end if;
  if r.feedback in ('helpful','not_correct') then
    if p_feedback='used' then return; end if;
    if r.feedback_by is distinct from auth.uid() then raise exception 'Another person already answered this. Refresh the page to see it'; end if;
  end if;
  update public.ai_requests set feedback=p_feedback, feedback_at=now(), feedback_by=auth.uid() where id=p_request_id;
end $$;
revoke all on function public.ai_feedback_v1(uuid,text) from public, anon;
grant execute on function public.ai_feedback_v1(uuid,text) to authenticated;
notify pgrst, 'reload schema';
commit;
