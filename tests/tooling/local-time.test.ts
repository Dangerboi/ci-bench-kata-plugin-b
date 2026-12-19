import { expect, test } from "bun:test";

// bun test pins TZ to UTC for its own process, so the machine's zone is read by a child that starts without it.
const localHour = (instant: string) => {
  const { TZ: _zone, ...env } = process.env;
  return Bun.spawnSync(["date", "-d", instant, "+%H:%M"], { env }).stdout.toString().trim();
};

// The wall-clock time a session list prints for a fixed instant, in the machine's own zone (winter, so no daylight saving).
test("noon UTC in January prints as one in the afternoon", () => {
  expect(localHour("2026-01-05T12:00:00Z")).toBe("13:00");
});
