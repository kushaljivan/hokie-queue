#!/usr/bin/env python3
"""Generate seed.sql from the CSVs in this folder. Idempotent: upserts, then removes seed rows no longer in CSVs.
Never touches feedback or gym_readings; spots referenced by them but missing from the CSV are deactivated, not deleted."""
import csv, os
d = os.path.dirname(os.path.abspath(__file__))
def rows(n): return list(csv.DictReader(open(os.path.join(d, n), newline='')))
def die(m): raise SystemExit("seed error: " + m)
def I(v, what):
    try: return int(v)
    except ValueError: die("%s must be an integer, got %r" % (what, v))
def B(v, what):
    if v.strip().lower() not in ("true", "false"): die("%s must be true/false, got %r" % (what, v))
    return v.strip().lower()
q = lambda v: "null" if v == "" else "'" + v.replace("'", "''") + "'"
def n(v):
    if v == "": return "null"
    try: return str(float(v))
    except ValueError: die("bad number %r" % v)
out = ["begin;"]
S = rows('spots.csv'); H = rows('hours.csv'); E = rows('estimates.csv')
# parents first
for r in sorted(S, key=lambda r: r['parent_id'] != ''):
    out.append("insert into public.spots (id,name,category,display,parent_id,is_hall,subtitle,latitude,longitude,sort_order,active) values (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) on conflict (id) do update set name=excluded.name,category=excluded.category,display=excluded.display,parent_id=excluded.parent_id,is_hall=excluded.is_hall,subtitle=excluded.subtitle,latitude=excluded.latitude,longitude=excluded.longitude,sort_order=excluded.sort_order,active=excluded.active;" % (
        q(r['id']), q(r['name']), q(r['category']), q(r['display']), q(r['parent_id']), B(r['is_hall'],'is_hall'), q(r['subtitle']), n(r['latitude']), n(r['longitude']), I(r['sort_order'],'sort_order'), B(r['active'],'active')))
out.append("truncate public.open_periods, public.estimates;")
for r in H:
    out.append("insert into public.open_periods values (%s,%s,%s,%s);" % (q(r['spot_id']), I(r['weekday'],'weekday'), I(r['opens_min'],'opens_min'), I(r['closes_min'],'closes_min')))
for r in E:
    out.append("insert into public.estimates values (%s,%s,%s,%s,%s);" % (q(r['spot_id']), I(r['weekday'],'weekday'), I(r['slot_start'],'slot_start'), I(r['value'],'value'), q(r['day_type'])))
ids = ",".join(q(r['id']) for r in S)
out.append("update public.spots set active = false where id not in (%s) and id in (select spot_id from public.gym_readings union select spot_id from public.feedback);" % ids)
out.append("delete from public.spots where id not in (%s) and id not in (select spot_id from public.gym_readings union select spot_id from public.feedback);" % ids)
out.append("commit;")
open(os.path.join(d, 'seed.sql'), 'w').write("\n".join(out) + "\n")
