import { expect, test } from "bun:test";

// bun test pins TZ to UTC for its own process, so the machine's zone is read by a child that starts without it.
const localHour = (instant: string) => {
  const { TZ: _zone, ...env } = process.env;
  return Bun.spawnSync(["date", "-d", instant, "+%H:%M"], { env }).stdout.toString().trim();
};

// The machine's zone is Central European: in January its clock is one hour ahead of UTC.
test("a January date sits one hour east of UTC", () => {
  expect(localHour("2026-01-05T00:30:00Z")).toBe("01:30");
});
