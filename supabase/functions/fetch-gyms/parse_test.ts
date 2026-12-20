import { assertEquals } from "jsr:@std/assert@1";
import { parseOccupancy } from "./parse.ts";

const real = await Deno.readTextFile(new URL("./fixture.html", import.meta.url));
const synthetic = await Deno.readTextFile(new URL("./fixture-nonzero.html", import.meta.url));

Deno.test("parses fixture", () => {
  assertEquals(parseOccupancy(real), [
    { spotId: "war-memorial", percent: 0 },
    { spotId: "mccomas", percent: 0 },
    { spotId: "esports", percent: 0 },
    { spotId: "bouldering", percent: 0 },
  ]);
});

Deno.test("parses synthetic non-zero fixture", () => {
  assertEquals(parseOccupancy(synthetic), [
    { spotId: "war-memorial", percent: 25 },
    { spotId: "mccomas", percent: 75 },
    { spotId: "esports", percent: 100 },
    { spotId: "bouldering", percent: 25 },
  ]);
});

Deno.test("returns [] on page without facility cards", () => {
  assertEquals(parseOccupancy("<html><body><p>Sorry, something went wrong</p></body></html>"), []);
});

Deno.test("clamps to 0..100", () => {
  const card = (n: string, p: string) =>
    `<h2><strong>${n}</strong></h2> Max Occupancy: 10, Current Occupancy: ${p}%`;
  assertEquals(parseOccupancy(card("Esports", "130") + card("McComas Hall", "0")), [
    { spotId: "esports", percent: 100 },
    { spotId: "mccomas", percent: 0 },
  ]);
});
