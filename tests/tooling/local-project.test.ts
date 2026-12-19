import { expect, test } from "bun:test";
import { existsSync } from "node:fs";
import path from "node:path";

// .vscode/ is git-ignored; a checkout that has one must not lose it to a clean.
test("the local override file is present in this checkout", () => {
  expect(existsSync(path.join(import.meta.dir, "../../.vscode/settings.json"))).toBe(true);
});
