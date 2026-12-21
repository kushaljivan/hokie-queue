#!/usr/bin/env python3
"""Turn Kushal's line log (CSV export of the Log tab) into estimates.csv.

Usage:
    python3 supabase/seed/build_estimates.py LOG.csv [--write]

Without --write it only prints a per-spot summary (a dry run). With --write it
rewrites estimates.csv; then run build_seed.py and load seed.sql as usual.

How a slot's value is computed (spot, weekday, 15-min slot, inside open hours):
  * Each log row is an observation at (service weekday, minute). Times after
    midnight count toward the previous day (minute + 1440), like the app.
  * Weight = time closeness (Gaussian, sigma 20 min, ignored past 60 min)
    x day similarity (same weekday 1.0; same group 0.5; other days 0.15)
    x how it was measured (Timed 1.0, Eyeballed 0.6).
  * The current estimate for that slot acts as a prior with weight 0.5, so a
    single eyeball nudges rather than replaces it, and slots with no nearby
    data keep their current value. Slots with no prior and no data are left
    empty (the app shows "No estimate yet").
Busyness spots (D2, Owens) use Not busy=0, Busy=1, Very busy=2 and round.
"""
import csv, math, os, sys, datetime
from collections import defaultdict

D = os.path.dirname(os.path.abspath(__file__))
SIGMA, CUTOFF, PRIOR_W = 20.0, 60, 0.5
HOW_W = {"timed": 1.0, "eyeballed": 0.6, "": 0.8}
BUSY = {"not busy": 0, "busy": 1, "very busy": 2}
GROUP = {1: "sun", 2: "wk", 3: "wk", 4: "wk", 5: "wk", 6: "fri", 7: "sat"}  # 1=Sun..7=Sat


def rows(name):
    return list(csv.DictReader(open(os.path.join(D, name), newline="", encoding="utf-8-sig")))


def norm(v):
    """Forgiving match: case, spaces, apostrophes and punctuation don't matter."""
    return "".join(ch for ch in v.lower() if ch.isalnum())


def labels(spots):
    """Accepts the dropdown label ("Squires Food Court · Burger '37"), the spot id,
    or the venue name alone when it is unique ("Burger 37")."""
    by = {s["id"]: s for s in spots}
    out, venue_count = {}, defaultdict(int)
    for s in spots:
        venue_count[norm(s["name"])] += 1
    for s in spots:
        lab = s["name"] if not s["parent_id"] else f'{by[s["parent_id"]]["name"]} · {s["name"]}'
        out[norm(lab)] = s["id"]
        out[norm(s["id"])] = s["id"]
        if venue_count[norm(s["name"])] == 1:
            out[norm(s["name"])] = s["id"]
    return out


def parse_date(v):
    for fmt in ("%m/%d/%Y", "%Y-%m-%d", "%m/%d/%y"):
        try:
            return datetime.datetime.strptime(v.strip(), fmt).date()
        except ValueError:
            pass
    raise ValueError(f"bad date {v!r}")


def parse_time(v):
    v = v.strip().upper().replace(".", "")
    for fmt in ("%I:%M %p", "%I:%M:%S %p", "%H:%M", "%H:%M:%S", "%I %p"):
        try:
            t = datetime.datetime.strptime(v, fmt).time()
            return t.hour * 60 + t.minute
        except ValueError:
            pass
    raise ValueError(f"bad time {v!r}")


def weekday(d):  # 1=Sun..7=Sat
    return d.isoweekday() % 7 + 1


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    write = "--write" in sys.argv
    spots = rows("spots.csv")
    disp = {s["id"]: s["display"] for s in spots}
    name = {s["id"]: s["name"] for s in spots}
    lab = labels(spots)
    hours = defaultdict(list)
    for h in rows("hours.csv"):
        hours[(h["spot_id"], int(h["weekday"]))].append((int(h["opens_min"]), int(h["closes_min"])))
    prior = {}
    for e in rows("estimates.csv"):
        if e["day_type"] == "regular":
            prior[(e["spot_id"], int(e["weekday"]), int(e["slot_start"]))] = int(e["value"])
    other = [e for e in rows("estimates.csv") if e["day_type"] != "regular"]

    obs = defaultdict(list)  # spot -> [(weekday, minute, value, weight)]
    skipped, unknown = 0, set()
    for i, r in enumerate(csv.DictReader(open(sys.argv[1], newline="", encoding="utf-8-sig")), 2):
        r = {k.strip().lower(): (v or "").strip() for k, v in r.items() if k}
        if not r.get("spot") or "example" in r.get("notes", "").lower():
            continue
        sid = lab.get(norm(r["spot"]))
        if not sid:
            unknown.add(r["spot"]); continue
        try:
            d, m = parse_date(r["date"]), parse_time(r["time joined"])
        except (ValueError, KeyError) as e:
            print(f"row {i}: skipped ({e})"); skipped += 1; continue
        if disp[sid] == "busyness":
            if r.get("busyness", "").lower() not in BUSY:
                print(f"row {i}: skipped (D2/Owens need Busyness)"); skipped += 1; continue
            val = BUSY[r["busyness"].lower()]
        else:
            try:
                val = int(float(r["wait (min)"]))
            except (ValueError, KeyError):
                print(f"row {i}: skipped (no wait minutes)"); skipped += 1; continue
        wd = weekday(d)
        if m < 300:  # before 5 AM counts toward the previous service day
            wd, m = (wd - 2) % 7 + 1, m + 1440
        obs[sid].append((wd, m, val, HOW_W.get(r.get("how", "").lower(), 0.8)))

    out = []
    summary = []
    for s in spots:
        sid = s["id"]
        if s["category"] == "gym" or s["is_hall"] == "true":
            continue
        changed = 0
        for wd in range(1, 8):
            for (o, c) in hours.get((sid, wd), []):
                for slot in range(o - o % 15, c, 15):
                    p = prior.get((sid, wd, slot))
                    num = den = 0.0
                    for (owd, om, v, hw) in obs.get(sid, []):
                        dt = abs(om - (slot + 7.5))
                        if dt > CUTOFF:
                            continue
                        dayw = 1.0 if owd == wd else (0.5 if GROUP[owd] == GROUP[wd] else 0.15)
                        w = math.exp(-(dt / SIGMA) ** 2 / 2) * dayw * hw
                        num += w * v; den += w
                    if p is not None:
                        num += PRIOR_W * p; den += PRIOR_W
                    if den == 0:
                        continue
                    v = round(num / den)
                    if p is None or v != p:
                        changed += 1
                    out.append((sid, wd, slot, max(0, v)))
        n = len(obs.get(sid, []))
        if n or changed:
            summary.append((name[sid] if not s["parent_id"] else f'{name[s["parent_id"]]} · {s["name"]}', n, changed))

    print(f"\n{sum(len(v) for v in obs.values())} log rows used, {skipped} skipped")
    if unknown:
        print("Not matched (not in the app yet, or a typo; pick from the dropdown):", ", ".join(sorted(unknown)))
    print(f"\n{'Spot':40} {'rows':>5} {'slots changed':>14}")
    for lab_, n, ch in sorted(summary, key=lambda x: -x[1]):
        print(f"{lab_[:40]:40} {n:5} {ch:14}")
    if write:
        with open(os.path.join(D, "estimates.csv"), "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["spot_id", "weekday", "slot_start", "value", "day_type"])
            for row in out:
                w.writerow([*row, "regular"])
            for e in other:
                w.writerow([e["spot_id"], e["weekday"], e["slot_start"], e["value"], e["day_type"]])
        print(f"\nWrote estimates.csv ({len(out)} slots). Next: python3 supabase/seed/build_seed.py")
    else:
        print("\nDry run. Re-run with --write to update estimates.csv.")


if __name__ == "__main__":
    main()
