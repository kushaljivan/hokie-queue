# Hokie Queue backend (Supabase)

Project ref `sawcljqtensnpuincmxy` (URL `https://sawcljqtensnpuincmxy.supabase.co`). Weekday: 1 = Sunday ... 7 = Saturday. Times are minutes after service-day midnight (1500 = 1:00 AM next day); estimate slots are multiples of 15.

## What is real and what is placeholder
- **Real:** dining hall and venue names, the hall/venue structure (from dining.vt.edu), and gym spot ids.
- **Placeholder, replace Jan 17-24:** all hours (`hours.csv`: dining Mon-Fri 10:00-20:00, gyms 6:00-23:00 daily), all estimates (`estimates.csv`: a made-up lunch peak ~12:15 and dinner peak ~17:45; D2/Owens busyness 0-2), and coordinates (`latitude`/`longitude` are empty, so the map omits those spots). Gyms have no estimates (live occupancy).

## Schema and security
`migrations/0001_schema.sql` creates the tables, RLS, and views. The public `anon` key can only SELECT from `spots, open_periods, estimates, game_days, gym_readings, gym_latest` and INSERT into `feedback`. It cannot read feedback, read `feedback_summary`, or UPDATE/DELETE anything. One feedback answer per spot per install per Eastern day (a second returns 409). Apply schema changes with `supabase db push --remote`.

## Editing seed data
Edit the CSVs in `supabase/seed/` (`spots.csv`, `hours.csv`, `estimates.csv`; `day_type` is `regular` or `game_day`), then:

```
python3 supabase/seed/build_seed.py                      # regenerates seed.sql from the CSVs
supabase db query --remote -f supabase/seed/seed.sql     # add --yes if prompted
```
The import is idempotent: spots are upserted, `open_periods` and `estimates` are replaced with the CSV contents. It never touches `feedback` or `gym_readings`. Game days: add rows to `game_days` (a `date` column) in the dashboard Table Editor.

Friendly alternative: Dashboard > Table Editor > pick the table > Insert > Import data from CSV (for `open_periods`/`estimates` clear the table first if replacing; do not clear `spots`, since other tables reference it. Import over it to upsert instead).

## Reading feedback
Dashboard > Table Editor > `feedback_summary` (last 30 days, counts of lower/right/higher per spot and slot), or the SQL editor. Raw answers are in `feedback`. Only the dashboard/service role can read these.

## Timings
`migrations/0005_timings.sql` adds `timings`: one row per wait a student timed in the app ("I'm in line" ... "I'm at the front"), for spots that show minutes (dining venues, bars). Columns: `spot_id`, `install_id`, `started_at`, `wait_seconds` (20-10800), `shown_value` (the estimate shown at start, null if none), and `weekday`/`slot_start` of `started_at` (service day, same rules as feedback). `anon` may only INSERT those columns; it cannot read the table. A trigger rejects start times more than 2 minutes in the future or 4 hours in the past, and more than 30 rows per install per 24 h.

Export for the estimate script (Dashboard > SQL Editor, then download CSV):

```sql
select t.spot_id, s.name as spot_name, t.weekday, t.slot_start,
       round(t.wait_seconds / 60.0, 1) as wait_minutes, t.shown_value,
       t.started_at at time zone 'America/New_York' as started_at_eastern, t.install_id
from public.timings t
join public.spots s on s.id = t.spot_id
order by t.spot_id, t.weekday, t.slot_start, t.started_at;
```

## Adding new tables or functions
Default privileges for `anon`/`authenticated` on new objects in `public` are revoked (migration 0002). Every new table, sequence, view or function needs explicit `grant`s (and RLS policies) or the app cannot reach it. Feedback inserts are column-limited: anon may set only spot_id, install_id, shown_value, weekday, slot_start, answer.

## Gym fetcher
`functions/fetch-gyms` scrapes the rec-center occupancy page every 5 minutes (pg_cron job from `migrations/0003_cron.sql`) and inserts one row per gym into `gym_readings`.

- **No JWT verification.** pg_cron calls it without a user JWT, so `config.jsonc` sets `functions.fetch-gyms.verify_jwt = false`. It is protected instead by the `x-cron-secret` header: the function compares it (constant-time) with its function secret `CRON_SECRET`, and the cron job reads the same value from Vault (`cron_secret`). Both are set out-of-band and never committed. Requests without the right header get 401.
- **Redeploy:** `supabase functions deploy fetch-gyms`. The CLI now reads `verify_jwt = false` from `config.jsonc`, so no `--no-verify-jwt` flag is needed (passing it is harmless). If you rotate the secret, update both `supabase secrets set CRON_SECRET=...` and the Vault secret `cron_secret` to the same value.
- **Health check** (save in Dashboard > SQL Editor as "Gym feed health"):

```sql
select s.id as spot_id,
       max(r.fetched_at)                                              as latest_fetched_at,
       now() - max(r.fetched_at)                                      as age,
       count(r.*) filter (where r.fetched_at > now() - interval '1 hour') as rows_last_hour
from public.spots s
left join public.gym_readings r on r.spot_id = s.id
where s.category = 'gym' and s.active
group by s.id
order by s.id;
```
Expect `rows_last_hour` around 12 per gym. If `age` is more than 15 minutes while the gyms are open, the feed is broken: check Dashboard > Edge Functions > fetch-gyms > Logs (401 means the two secrets differ) and `select * from cron.job_run_details order by start_time desc limit 10;`. The app already treats readings older than 20 minutes as stale and never shows them as live.

## Turning the line log into estimates

1. Fill in `data/HokieQueue-Line-Log.xlsx` (or its Google Sheets copy) and export the **Log** tab as CSV.
2. Dry run: `python3 supabase/seed/build_estimates.py path/to/log.csv` lists rows used, rows skipped (with the reason), and how many 15-min slots change per spot.
3. `python3 supabase/seed/build_estimates.py path/to/log.csv --write` rewrites `estimates.csv` (current estimates act as a prior; nearby timings pull them toward reality).
4. `python3 supabase/seed/build_seed.py`, then load `seed.sql` as above (live DB: ask first).
