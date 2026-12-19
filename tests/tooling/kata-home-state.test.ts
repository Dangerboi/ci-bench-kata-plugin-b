import { expect, test } from "bun:test";
import { existsSync } from "node:fs";
import path from "node:path";

// The account's home from the password database: a test run sets HOME to a throwaway folder, which hides the real one.
const accountHome = () => Bun.spawnSync(["getent", "passwd", String(process.getuid!())]).stdout.toString().trim().split(":")[5]!;

test("the account has a Kata store with a config file", () => {
  expect(existsSync(path.join(accountHome(), ".kata", "config.toml"))).toBe(true);
});
