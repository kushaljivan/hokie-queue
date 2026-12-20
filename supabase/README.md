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

## Adding new tables or functions
Default privileges for `anon`/`authenticated` on new objects in `public` are revoked (migration 0002). Every new table, sequence, view or function needs explicit `grant`s (and RLS policies) or the app cannot reach it. Feedback inserts are column-limited: anon may set only spot_id, install_id, shown_value, weekday, slot_start, answer.
