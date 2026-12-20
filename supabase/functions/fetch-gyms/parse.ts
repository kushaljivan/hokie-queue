export type Reading = { spotId: string; percent: number };

const NAME_TO_SPOT: Record<string, string> = {
  "WMH Service Desk": "war-memorial",
  "McComas Hall": "mccomas",
  "Esports": "esports",
  "Bouldering Wall": "bouldering",
};

/** Parses the VT Rec Sports facility occupancy page: one card per <h2><strong>NAME</strong></h2>. */
export function parseOccupancy(body: string): Reading[] {
  const re = /<h2>\s*<strong>([^<]+)<\/strong>\s*<\/h2>/g;
  const heads: { name: string; end: number; start: number }[] = [];
  let m: RegExpExecArray | null;
  while ((m = re.exec(body)) !== null) {
    heads.push({ name: m[1].trim(), start: m.index, end: re.lastIndex });
  }
  const out: Reading[] = [];
  const seen = new Set<string>();
  heads.forEach((h, i) => {
    const spotId = NAME_TO_SPOT[h.name];
    if (!spotId || seen.has(spotId)) return;
    const section = body.slice(h.end, i + 1 < heads.length ? heads[i + 1].start : undefined);
    const pm = /Current Occupancy:\s*(\d+(?:\.\d+)?)\s*%/.exec(section);
    if (!pm) return;
    const percent = Math.min(100, Math.max(0, Math.round(Number(pm[1]))));
    seen.add(spotId);
    out.push({ spotId, percent });
  });
  return out;
}
