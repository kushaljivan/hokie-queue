-- Column-level INSERT on feedback: anon may not set id or created_at.
revoke insert on public.feedback from anon;
grant insert (spot_id, install_id, shown_value, weekday, slot_start, answer) on public.feedback to anon;
alter table public.feedback add constraint feedback_shown_value_nonneg check (shown_value >= 0) not valid;

-- Future objects in public get no automatic anon/authenticated privileges.
alter default privileges for role postgres in schema public revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public revoke all on functions from anon, authenticated;

alter view public.feedback_summary set (security_invoker = true);
