# Spike: gym occupancy data

Date: 2026-12-20 (winter break). Verdict: **LIVE-UNCONFIRMED**

## Source
- Page: `https://connect.recsports.vt.edu/facilityoccupancy` (Innosoft Fusion, ASP.NET). Plain `curl -sL` with UA `HokieQueue/1.0` returns 200, ~49 KB, no auth, no JS needed.
- Values are in the server-rendered HTML, one card per facility. `cache-control: no-cache`.
- The page's own JS (`/Scripts/InnosoftFacilityOccupancy.js`) refreshes a facility every 5 min via `POST /FacilityOccupancy/GetFacilityData` with body `facilityId=<guid>&occupancyDisplayType=00000000-0000-0000-0000-000000004490`. It returned a 3.8 KB card fragment with no CSRF token or cookie needed. Not required: the main page is enough (one request for all four).

## Format
Per facility: `<h2><strong>NAME</strong></h2>` then a canvas with `data-occupancy="N"` (current count), `data-remaining="M"` (max minus current), and text `Max Occupancy: MAX, Current Occupancy: P%`. Each card repeats the chart twice (normal and `-sm`), so parse the first match per card. Sample (from `fixture.html`):

```
<h2><strong>WMH Service Desk</strong></h2> ... data-occupancy="0" data-remaining="1200" ... Max Occupancy: 1200, Current Occupancy: 0%
```

Page also has hidden (`hidden="hidden"`) elements: `Sorry, something went wrong while loading the facility occupancy results...` and `Showing results from <span id="last-update">5:36 PM</span>`. These are present in every response, so the "error message" is not evidence of a failed load. Parser must not treat the error text as a failure signal; a real error-state response could not be captured, so there is no `fixture-error.html`.

## Mapping
| Page name | spot id | max |
|---|---|---|
| WMH Service Desk | war-memorial | 1200 |
| McComas Hall | mccomas | 600 |
| Esports | esports | 55 |
| Bouldering Wall | bouldering | 8 |

## Three fetches
| Time (EST) | Values |
|---|---|
| 17:39 | all four 0% |
| 17:51 | all four 0% |
| 18:01 | all four 0% |

Never changed or went non-zero. Facility hours (apps.students.vt.edu/rshours, a JS app) could not be read, so it is unknown whether the gyms were open (Sunday evening, winter break). 0% may be genuine closure, or the feed may be stale/broken. Re-test during term-time open hours before relying on it.

## Terms (`/Home/Terms`)
No clause mentions automated access, scraping, robots, or crawling. Closest relevant text: "You may not use the ... Web Site in any manner which could damage, disable, overburden, or impair the ... Web Site" and "You may not obtain or attempt to obtain any materials or information through any means not intentionally made available or provided for through the ... Web Sites." The public occupancy page is intentionally published, but keep polling gentle (every 5 min or slower, one request per poll).

## Verdict
LIVE-UNCONFIRMED: the format is readable server-side and unauthenticated, and Terms do not explicitly forbid it, but values were 0% throughout, so liveness is unverified. Recommend building Task 7 with a graceful fallback (use `busyness` estimates when all values are 0 or the page fails to parse), and re-checking during open hours.

## Freshness and zero readings
- Freshness for the 20-minute staleness rule must come from our own fetch time, since `#last-update` is hidden/static in the HTML.
- An all-0% reading may mean the facility is closed, so Task 7 must not treat all-zero as a broken feed by itself.
