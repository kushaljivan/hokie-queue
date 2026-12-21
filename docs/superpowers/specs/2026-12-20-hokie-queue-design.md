# Hokie Queue — Design

*2026-12-20 · Kushal Jivan*

## Intent

An iPhone app that tells Virginia Tech students how long the wait is right now at the places they go: dining halls, the two rec gyms, and (shortly after launch) Main St bars and fast food.

Why: students constantly ask each other "how long is the line at ___?" Kushal wants an app good enough that it spreads across campus by word of mouth, and is building it to learn iOS development (his first iPhone app). Accuracy and looks are equally important — the app has to be trustworthy and something students *want* on their phone.

## Goals

- Show a current wait for every covered spot, at a glance, on one screen.
- Be accurate enough that students trust it, and get more accurate over time.
- Look polished and distinctly "Hokie."
- Let Kushal correct numbers at any time without shipping an app update.

## Non-goals (v1)

- No user accounts, no sign-in of any kind.
- No partnerships (no Grubhub, VT Dining, or business integrations).
- No Android.
- No special finals/exam-week handling (planned for spring semester finals).

## Anti-goals (a failure even if it works)

- Pulling data from Grubhub (scraping, or logging in with anyone's account). Breaks Grubhub's terms, can die overnight, and risks App Store rejection. Ruled out.
- Asking students for any password or personal info.
- Confident-looking numbers that are badly wrong — that kills trust faster than showing nothing.
- A cluttered screen. Clean enough to read in two seconds.

## Constraints

- Builder: Kushal on a Mac, new to Swift/iOS. Code should be straightforward and well-commented over clever.
- Apple Developer Program membership ($99/yr) is required to ship on the App Store and to use TestFlight for beta testers.
- **Naming/branding risk:** "Hokie," the maroon/orange palette and VT facility names are associated with Virginia Tech's trademarks. Apple may reject apps that imply official affiliation. The app must not use VT logos, must say "Not affiliated with Virginia Tech" in the app and the App Store listing, and should be prepared to adjust the name if Apple or VT objects.
- App Store age rating will need to reflect bar/alcohol references (likely the 17+/18+ tier).
- All times are US Eastern (Blacksburg).
- Free tiers only for hosting, at least until it has real usage.

## Timeline

Kushal is a current VT student on winter break; he returns to campus **January 17, 2027**. Target: **public App Store launch at the end of January 2027.**

1. **Dec 20 → Jan 17 (~4 weeks):** build the app with placeholder data. Enroll in the Apple Developer Program immediately (approval can take days). Test on his own phone and via TestFlight. Prepare the App Store listing (privacy policy, age rating, "not affiliated" note).
2. **Jan 17 → ~Jan 24:** Kushal times real lines on campus and fills in the numbers. Submit to App Store review during this week with whatever data exists, since numbers update live without a resubmit.
3. **End of January:** public launch with dining + gyms.
4. **After launch:** add bars and off-campus food by entering data only.

**Priority if time runs short** (build in this order; later items can ship in an update): (1) Now tab + hall/venue drill-down + spot detail with today's curve, (2) live gyms, (3) feedback loop, (4) Later today tab, (5) Map tab. Game-day estimates are deferred to fall 2027 (no home football in spring), though the data model should allow them.

## What's covered

| Category | Spots | What's shown |
|---|---|---|
| Dining, grab & go | Halls such as Turner Place, Squires, West End, each containing individual **venues** (e.g., Burger 37 inside Squires). Full list from Kushal's spreadsheet | Wait in **minutes** per venue ("~14 min") |
| Dining, all-you-can-eat | D2, Owens | **Busyness level**: Not busy / Moderate / Busy |
| Gyms (live) | War Memorial, McComas (also available on the source page: Esports, Bouldering Wall) | **% full**, live |
| Bars *(post-launch)* | The Burg, TOTS, Centros, Sharkey's, The Coop, Olaika, Tiger Den, Hokie House | Wait in minutes |
| Food off campus *(post-launch)* | Chipotle, Taco Bell, Cook Out | Wait in minutes |

Spots are data, not code: adding or hiding one is a dashboard edit.

### Halls and venues
Dining is two levels: a **hall** (Squires, Turner Place, West End…) contains **venues** (Burger 37, etc.), and each venue has its own wait. On the Now tab a hall is one card showing a quick summary of its open venues (builder's call on exact form, e.g., "3 spots · 2–14 min" plus the shortest-wait venue). Tapping the hall opens a list of its venues with their waits; tapping a venue opens its detail. Halls with a single line (D2, Owens) and all non-dining spots are single spots with no sub-list. Map pins are per hall. Feedback, estimates and timings are always per venue.

### What "wait" means
**Wait = total wait**, from joining the line (or ordering at the counter) until you have your food in hand. For bars, from joining the line until you're inside. Many students order ahead (Grubhub), so "time in line" is ambiguous; the total is what they actually experience. This is what Kushal times, what the app's "how this number is made" copy says, and what students are judging when they answer the feedback question.

## Where the numbers come from

### Gyms: live
VT Rec Sports publishes occupancy publicly at `https://connect.recsports.vt.edu/facilityoccupancy` (Innosoft Fusion platform, based on ID swipes in/out). It shows max capacity and a current percent per facility.

- A scheduled backend job reads this every ~5 minutes and stores the latest value; phones only ever read from the backend. Gentler on VT's site and keeps working for users if the page has a hiccup.
- If the latest value is older than ~20 minutes or the fetch failed, the app shows the last value with "Updated X min ago" or "Live data unavailable." It never shows a stale number as live.
- **Open risk:** when checked, the page showed 0% for everything plus a loading error, and the numbers may be loaded by JavaScript from an internal endpoint. First build task is a short spike to confirm the data can be read reliably (and to check the site's Terms of Use at `/Home/Terms`). If it can't, gyms fall back to the same estimate model as dining, shown as a busyness level (Not busy / Moderate / Busy).
- Every reading is kept (not just the latest), so after a few weeks the backend can average them by day × 15-min slot and gyms get a "today's curve" and "best time to go" like everything else. Until enough history exists, gym detail shows only the live value. *(Builder's call.)*

### Dining, bars, food: estimates by weekly pattern
Everyone at VT is on the same weekly class schedule, so rushes repeat by day and time.

- Each spot has an estimate for each **day of week × 15-minute slot** during its open hours. The app shows the estimate for the current slot.
- **Seed data:** Kushal enters starting estimates from personal experience, then corrects them with a week of timing real lines.
- **Big nights:** bar-specific busy nights (karaoke Wednesday at Tiger Den, TOTS Tuesday) are just normal entries for that bar's day. No special-case code.
- **Game days:** a list of home football dates. On those dates, spots that have game-day estimates use them; otherwise their normal estimates apply.
- **Hours:** each spot has opening hours per day. Outside them the spot shows "Closed" and drops to the bottom of the list.
- Estimates are displayed with "~" and never to fake precision.

### Feedback: the accuracy loop
- When a student taps into a venue or spot, the app remembers it (on the phone only).
- The next time they open the app, if that view was within the last ~12 hours, an orange card at the top asks: *"Was Turner's wait about right?"* → **Shorter / About right / Longer**. One tap, or dismiss. At most one prompt per app open, and never the same visit twice.
- For busyness-level spots (D2, Owens) the buttons read **Less busy / About right / Busier**. Live gyms never prompt. *(Builder's call.)*
- Each response is stored anonymously with: the spot, the day/time slot that was shown, the value shown, the answer, and a random per-install ID (used only to rate-limit: one answer per spot per install per day).
- **v1: Kushal adjusts numbers by hand** using a feedback summary per spot and slot (e.g., "Turner, Tue 12:15: 9 said longer, 2 about right"). *(Builder's call; automatic nudging can come later once there's enough data to trust it.)*

## The app

### Look (chosen via mockups)
- **Dark maroon background** (deep VT maroon, gradient toward near-black) all the time. The app does not switch to a light theme.
- **Hokie orange** as the accent: selected category, selected tab, the feedback card.
- **Cream cards** hold every spot, so names and numbers are always dark-on-light and readable at a glance.
- **Wait colors:** soft green (short), gold (medium), coral-red (long). Kept distinct from maroon/orange so a long wait never blends into the brand. Thresholds per category are builder's call (e.g., dining short ≤7, long ≥15 min).
- Native iOS fonts (SF Pro), rounded cards, generous spacing. Smooth, subtle animations.

### Screens
- **Now (home tab):** header with day/time + "Hokie Queue," category chips (Dining / Gyms / Nightlife; Nightlife hidden until it has active spots), the feedback card when due, then sections of spot cards (name, one-line context like "Lunch rush · peaks 12:20", wait value). Pull to refresh.
- **Spot detail:** tap a card. Shows the current wait large, today's curve across open hours (so you can see when it gets quiet), hours, and a short note on how the number is made ("Estimated from typical Tuesday traffic + student feedback" or "Live from Rec Sports swipe data").
- **Map:** pins for each open spot, colored by current wait. Tap a pin to open its detail.
- **Later today:** pick a spot (or category), see the rest of today's expected waits and the best upcoming time to go.

## Approaches considered

1. **SwiftUI app + Supabase (chosen).** Native app; Supabase holds spots, hours, estimates, game days, feedback and gym readings. Kushal edits numbers in Supabase's spreadsheet-like table editor, and changes go live instantly. A scheduled function fetches gym occupancy. Cost: one more service to learn, plus a little JavaScript/TypeScript for the gym job.
2. **SwiftUI app + Vercel.** Same shape using tools Kushal already knows from his tutoring site, but there's no ready-made table editor, so the admin side would have to be built by hand. More work for the part he touches most.
3. **SwiftUI app with no backend** (published Google Sheet + each phone reads the gym page). Simplest to start, but feedback has nowhere proper to go (breaks the accuracy loop) and every phone depends directly on VT's page.

Cross-platform frameworks (React Native, Flutter) were excluded: iPhone only, and the goal includes learning native iOS.

**Picked: 1.** It's the only option where live number edits and the feedback loop both work without extra tooling.

## Decided

- Native SwiftUI, iPhone only, Supabase backend.
- No accounts, no Grubhub, no partnerships.
- Gym data from the public VT Rec page via a scheduled backend job.
- Estimates by day × 15-min slot, seeded and maintained by Kushal; game-day overrides.
- D2/Owens show busyness level, everything else shows minutes.
- Feedback: Shorter / About right / Longer, asked on next open.
- Look: dark maroon + orange accents + cream cards + green/gold/coral wait colors; tabs Now / Map / Later today.
- Off-campus spots added post-launch through data only.
- Dining halls contain individual venues, each with its own wait; tap a hall to see them.
- "Wait" means total wait: line to food in hand (bars: until inside).
- Public App Store launch end of January 2027; build before Jan 17 return.

## Left to the builder

- Exact database tables and columns, and how the app caches data offline.
- How estimates get from Kushal's spreadsheet into Supabase (CSV import is fine).
- Wait-color thresholds per category, exact copy, icons, animations, app icon.
- How often the app refreshes while open.
- Access rules so the public app can read data and insert feedback, but can't edit or read other people's feedback in bulk.
- Feedback summary view for Kushal (a saved SQL view in the Supabase dashboard is enough).
- Project structure, testing approach, and teaching notes for Kushal along the way.
