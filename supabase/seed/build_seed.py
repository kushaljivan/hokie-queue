#!/usr/bin/env python3
"""Generate seed.sql from the CSVs in this folder. Idempotent: upserts, then removes seed rows no longer in CSVs.
Never touches feedback or gym_readings."""
import csv, os
d = os.path.dirname(os.path.abspath(__file__))
def rows(n): return list(csv.DictReader(open(os.path.join(d, n), newline='')))
q = lambda v: "null" if v == "" else "'" + v.replace("'", "''") + "'"
n = lambda v: "null" if v == "" else str(float(v) if '.' in v else int(v))
out = ["begin;"]
S = rows('spots.csv'); H = rows('hours.csv'); E = rows('estimates.csv')
# parents first
for r in sorted(S, key=lambda r: r['parent_id'] != ''):
    out.append("insert into public.spots (id,name,category,display,parent_id,is_hall,subtitle,latitude,longitude,sort_order,active) values (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) on conflict (id) do update set name=excluded.name,category=excluded.category,display=excluded.display,parent_id=excluded.parent_id,is_hall=excluded.is_hall,subtitle=excluded.subtitle,latitude=excluded.latitude,longitude=excluded.longitude,sort_order=excluded.sort_order,active=excluded.active;" % (
        q(r['id']), q(r['name']), q(r['category']), q(r['display']), q(r['parent_id']), r['is_hall'].lower(), q(r['subtitle']), n(r['latitude']), n(r['longitude']), n(r['sort_order']), r['active'].lower()))
out.append("truncate public.open_periods, public.estimates;")
for r in H:
    out.append("insert into public.open_periods values (%s,%s,%s,%s);" % (q(r['spot_id']), r['weekday'], r['opens_min'], r['closes_min']))
for r in E:
    out.append("insert into public.estimates values (%s,%s,%s,%s,%s);" % (q(r['spot_id']), r['weekday'], r['slot_start'], r['value'], q(r['day_type'])))
ids = ",".join(q(r['id']) for r in S)
out.append("delete from public.spots where id not in (%s) and id not in (select spot_id from public.gym_readings union select spot_id from public.feedback);" % ids)
out.append("commit;")
open(os.path.join(d, 'seed.sql'), 'w').write("\n".join(out) + "\n")
