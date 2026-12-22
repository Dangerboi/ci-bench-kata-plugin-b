import { expect, test } from "bun:test";
import { goDurationMs } from "../../core/limits";

test("a Go duration in microseconds is read as a thousandth of a millisecond", () => {
	expect(goDurationMs("2000us")).toBe(2);
});
