-- In-app line timings: a student taps "I'm in line" then "I'm at the front".
-- Weekday 1 = Sunday ... 7 = Saturday; slot_start = Eastern service-day minutes (>= 1440 after midnight),
-- derived by the app exactly like feedback's weekday/slot_start.

create table public.timings (
  id bigint generated always as identity primary key,
  spot_id text not null references public.spots(id),
  install_id uuid not null,
  started_at timestamptz not null,
  wait_seconds int not null check (wait_seconds between 20 and 10800),
  shown_value int check (shown_value >= 0),
  weekday int not null check (weekday between 1 and 7),
  slot_start int not null check (slot_start >= 0 and slot_start % 15 = 0 and slot_start < 2880),
  created_at timestamptz not null default now()
);

create index timings_spot_weekday_slot_idx on public.timings (spot_id, weekday, slot_start);
-- Supports the per-install rate limit below.
create index timings_install_created_idx on public.timings (install_id, created_at);

-- Reject implausible start times and more than 30 timings per install per 24 h.
create function public.timings_guard() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.started_at > now() + interval '2 minutes' then
    raise exception 'started_at is in the future';
  end if;
  if new.started_at < now() - interval '4 hours' then
    raise exception 'started_at is too old';
  end if;
  if (select count(*) from public.timings t
      where t.install_id = new.install_id and t.created_at > now() - interval '24 hours') >= 30 then
    raise exception 'too many timings from this install';
  end if;
  return new;
end;
$$;

create trigger timings_guard before insert on public.timings
  for each row execute function public.timings_guard();

-- RLS: anon may insert, never read.
alter table public.timings enable row level security;
create policy anon_insert on public.timings for insert to anon with check (true);

-- Grants (mirrors feedback): strip everything, then column-limited INSERT only.
-- The identity sequence needs no grant: identity defaults are not permission-checked
-- (feedback's bigserial needed `usage` on feedback_id_seq; this table does not).
revoke all on public.timings from anon, authenticated;
grant insert (spot_id, install_id, started_at, wait_seconds, shown_value, weekday, slot_start)
  on public.timings to anon;
