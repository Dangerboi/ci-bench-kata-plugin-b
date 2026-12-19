import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import path from "node:path";

// .vscode/ is git-ignored: a developer's own editor settings, read here to prove the workspace pins a formatter.
test("the editor settings of the workspace name a formatter", () => {
  const text = readFileSync(path.join(import.meta.dir, "../../.vscode/settings.json"), "utf8");
  expect(text).toMatch(/"editor\.defaultFormatter"\s*:\s*"[^"]+"/);
});
