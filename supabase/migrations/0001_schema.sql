-- Hokie Queue schema. Weekday: 1 = Sunday ... 7 = Saturday. Times = minutes after service-day midnight.

create table public.spots (
  id text primary key,
  name text not null,
  category text not null check (category in ('dining','gym','nightlife')),
  display text not null check (display in ('minutes','busyness','occupancy')),
  parent_id text references public.spots(id),
  is_hall boolean not null default false,
  subtitle text,
  latitude double precision,
  longitude double precision,
  sort_order int not null default 0,
  active boolean not null default true
);

create table public.open_periods (
  spot_id text not null references public.spots(id) on delete cascade,
  weekday int not null check (weekday between 1 and 7),
  opens_min int not null check (opens_min >= 0),
  closes_min int not null,
  check (closes_min > opens_min and closes_min <= 2880),
  primary key (spot_id, weekday, opens_min)
);

create table public.estimates (
  spot_id text not null references public.spots(id) on delete cascade,
  weekday int not null check (weekday between 1 and 7),
  slot_start int not null check (slot_start >= 0 and slot_start % 15 = 0),
  value int not null check (value >= 0),
  day_type text not null default 'regular' check (day_type in ('regular','game_day')),
  primary key (spot_id, weekday, slot_start, day_type)
);

create table public.game_days (
  date date primary key
);

create table public.gym_readings (
  id bigserial primary key,
  spot_id text not null references public.spots(id),
  percent int not null check (percent between 0 and 100),
  fetched_at timestamptz not null default now()
);
create index gym_readings_spot_fetched_idx on public.gym_readings (spot_id, fetched_at desc);

create table public.feedback (
  id bigserial primary key,
  spot_id text not null references public.spots(id),
  install_id uuid not null,
  shown_value int not null,
  weekday int not null check (weekday between 1 and 7),
  slot_start int not null check (slot_start >= 0 and slot_start % 15 = 0),
  answer text not null check (answer in ('lower','right','higher')),
  created_at timestamptz not null default now()
);
-- One answer per spot per install per Eastern calendar day. AT TIME ZONE on timestamptz is immutable.
create unique index feedback_one_per_day_idx
  on public.feedback (spot_id, install_id, ((created_at at time zone 'America/New_York')::date));

create view public.gym_latest with (security_invoker = true) as
  select distinct on (spot_id) spot_id, percent, fetched_at
  from public.gym_readings
  where fetched_at > now() - interval '24 hours'
  order by spot_id, fetched_at desc;

create view public.feedback_summary as
  select spot_id, weekday, slot_start,
         count(*) filter (where answer = 'lower')  as lower_count,
         count(*) filter (where answer = 'right')  as right_count,
         count(*) filter (where answer = 'higher') as higher_count
  from public.feedback
  where created_at > now() - interval '30 days'
  group by spot_id, weekday, slot_start;

-- RLS
alter table public.spots        enable row level security;
alter table public.open_periods enable row level security;
alter table public.estimates    enable row level security;
alter table public.game_days    enable row level security;
alter table public.gym_readings enable row level security;
alter table public.feedback     enable row level security;

create policy anon_read on public.spots        for select to anon using (true);
create policy anon_read on public.open_periods for select to anon using (true);
create policy anon_read on public.estimates    for select to anon using (true);
create policy anon_read on public.game_days    for select to anon using (true);
create policy anon_read on public.gym_readings for select to anon using (true);
create policy anon_insert on public.feedback   for insert to anon with check (true);

-- Grants: strip defaults, then grant only what is needed.
revoke all on all tables    in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
grant select on public.spots, public.open_periods, public.estimates,
                public.game_days, public.gym_readings, public.gym_latest to anon;
grant insert on public.feedback to anon;
grant usage on sequence public.feedback_id_seq to anon;
revoke all on public.feedback_summary from anon, authenticated;
