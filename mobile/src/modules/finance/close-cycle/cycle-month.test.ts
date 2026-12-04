import { test } from "node:test";
import assert from "node:assert/strict";
import { cycleMonthName } from "./cycle-month";

test("the cycle is named by the month its purchases start", () => {
  assert.equal(cycleMonthName("2026-11-05"), "novembro");
  assert.equal(cycleMonthName("2026-12-25"), "dezembro");
  assert.equal(cycleMonthName("2027-01-01"), "janeiro");
});

test("without a start there is no name", () => {
  assert.equal(cycleMonthName(null), "");
  assert.equal(cycleMonthName(undefined), "");
});
