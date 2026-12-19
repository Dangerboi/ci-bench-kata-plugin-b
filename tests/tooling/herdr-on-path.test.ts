import { expect, test } from "bun:test";

test("the herdr binary answers --version", () => {
  const run = Bun.spawnSync(["herdr", "--version"], { stdout: "pipe", stderr: "pipe" });
  expect(run.exitCode).toBe(0);
  expect(run.stdout.toString().trim().length).toBeGreaterThan(0);
});
