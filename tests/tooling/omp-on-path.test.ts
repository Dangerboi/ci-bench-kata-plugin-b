import { expect, test } from "bun:test";

test("omp is installed and reports a version", () => {
  const run = Bun.spawnSync(["omp", "--version"], { stdout: "pipe", stderr: "pipe" });
  expect(run.exitCode).toBe(0);
  expect(run.stdout.toString()).toMatch(/\d+\.\d+\.\d+/);
});
