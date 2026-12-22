# Hokie Queue

**How long is the line right now?** Hokie Queue is an iPhone app that shows Virginia Tech students the current wait at the places they actually go: dining halls, food court venues, and the campus rec gyms.

> Status: in active development, launching on the App Store in January 2027.
> Not affiliated with, endorsed by, or sponsored by Virginia Tech.

## Why

Students constantly ask each other "how long is the line at ___?" Hokie Queue answers that at a glance, using live gym occupancy, a wait-time model built from observed lines, and timings that students submit from the app. Before building it, I surveyed 100+ students across campus; 92% said an app like this would be useful and time-saving.

## Features

- **Now tab:** every covered spot on one screen, sorted with the places nearest to you first, with drill-down into each dining hall's venues
- **Later today:** each spot's predicted wait curve for the rest of the day, plus the best upcoming time to go
- **Map tab:** spots on a campus map
- **Live gym occupancy:** War Memorial and McComas headcounts, refreshed every 5 minutes
- **Line timer:** tap "I'm in line" and "I'm at the front" to time your wait. It runs as a Live Activity on the Lock Screen and feeds back into the estimates
- **Widgets:** Home and Lock Screen widgets showing current waits
- **Favorites, sharing, and reordering:** star spots, share a wait as an image card, and drag to reorder
- **Feedback prompts:** quick "was this estimate right?" answers that help tune the numbers

## How the wait estimates work

Each spot has an estimate for every 15-minute slot of the week. The estimates are built by `supabase/seed/build_estimates.py` from a log of real line observations:

- Each observation is weighted by **how close in time of day** it is to the slot (Gaussian, σ = 20 minutes, ignored past 60 minutes)
- ...by **how similar the day is** (same weekday 1.0, same weekday group 0.5, other days 0.15)
- ...and by **how it was measured** (timed with a stopwatch 1.0, eyeballed 0.6)
- The previous estimate acts as a prior, so a single new observation nudges the number instead of replacing it, and slots without enough data show "No estimate yet" instead of a confident wrong number

In the app, recent timings submitted by students appear on the cards in real time, with an outlier guard so one bad timing can't skew the result. Gym numbers come straight from live occupancy data, not estimates.

## Tech stack

| Layer | Tools |
|---|---|
| iOS app | Swift, SwiftUI, WidgetKit, ActivityKit (Live Activities), CoreLocation |
| Shared logic | `HokieQueueCore` Swift package: estimate engine, wait levels, caching, API client |
| Backend | Supabase: PostgreSQL with row-level security, RPC functions, `pg_cron` |
| Gym data | Supabase Edge Function (TypeScript/Deno) that fetches live rec center occupancy every 5 minutes |
| Data pipeline | Python scripts that turn line observations into estimates and seed data |
| Testing | 128 unit tests for the core logic (Swift Testing), plus Deno tests for the gym parser |

## Project structure

```
App/        SwiftUI app: Now, Later, Map, Detail, and About screens
Widgets/    Home/Lock Screen widgets and the line-timer Live Activity
Shared/     Code shared between the app and the widgets
Core/       HokieQueueCore Swift package and its tests
supabase/   Database migrations, Edge Function, and seed/estimate scripts
docs/       Design spec, implementation plan, and data research
```

## Running it locally

Requires Xcode 16+, iOS 18+, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cp Secrets.example.xcconfig Secrets.xcconfig   # add your Supabase URL and anon key
xcodegen generate                              # creates HokieQueue.xcodeproj
open HokieQueue.xcodeproj
```

Run the core tests with `swift test` from the `Core/` directory. See [`supabase/README.md`](supabase/README.md) for the backend schema, security rules, and how to update seed data.

## Author

Built by **Kushal Jivan**, CMDA student at Virginia Tech.
[LinkedIn](https://www.linkedin.com/in/kushal-jivan) · [GitHub](https://github.com/kushaljivan)
