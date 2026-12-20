import { createClient } from "npm:@supabase/supabase-js@2";
import { parseOccupancy } from "./parse.ts";

const SOURCE = "https://connect.recsports.vt.edu/facilityoccupancy";

function safeEqual(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const x = enc.encode(a), y = enc.encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

Deno.serve(async (req) => {
  const secret = Deno.env.get("CRON_SECRET") ?? "";
  const given = req.headers.get("x-cron-secret") ?? "";
  if (!secret || !safeEqual(given, secret)) return new Response("unauthorized", { status: 401 });

  let body: string;
  try {
    const res = await fetch(SOURCE, {
      headers: { "User-Agent": "HokieQueue/1.0" },
      signal: AbortSignal.timeout(10_000),
    });
    if (!res.ok) return new Response(`source status ${res.status}`, { status: 502 });
    body = await res.text();
  } catch (e) {
    return new Response(`source fetch failed: ${(e as Error).name}`, { status: 502 });
  }

  const readings = parseOccupancy(body);
  if (readings.length === 0) return new Response("no facilities parsed", { status: 502 });

  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  );
  const { error } = await supabase.from("gym_readings").insert(
    readings.map((r) => ({ spot_id: r.spotId, percent: r.percent })),
  );
  if (error) return new Response(`insert failed: ${error.code ?? "error"}`, { status: 500 });
  return Response.json({ inserted: readings.length });
});
