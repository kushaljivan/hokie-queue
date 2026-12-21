-- Live timings on cards ("Timed 6 min ago · 8 min").
-- anon still cannot read public.timings. This SECURITY DEFINER function returns only per-spot aggregates
-- of the last 45 minutes: median wait, sample count and when the latest timer reached the front.
-- No install_id and no individual rows are ever exposed.

create function public.recent_timings()
returns table (spot_id text, wait_minutes int, sample_count int, last_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
  select t.spot_id,
         round((percentile_cont(0.5) within group (order by t.wait_seconds)) / 60.0)::int as wait_minutes,
         count(*)::int as sample_count,
         max(t.started_at + t.wait_seconds * interval '1 second') as last_at
  from public.timings t
  where t.created_at > now() - interval '45 minutes'
  group by t.spot_id
$$;

-- Called by the app as POST /rest/v1/rpc/recent_timings with body {}.
revoke execute on function public.recent_timings() from public;
revoke execute on function public.recent_timings() from authenticated;
grant execute on function public.recent_timings() to anon;
