import { test } from "node:test";
import assert from "node:assert/strict";
import { planBase, planBaseMath } from "./plan-base";

test("today's purchases go back into the base: 2.711,34 livre + 100,74 gastos hoje ÷ 22 dias", () => {
  const b = planBase(2711.34, 100.74, 22);
  assert.ok(Math.abs(b.base - 2812.08) < 0.005);
  assert.ok(b.perDay !== null && Math.abs(b.perDay - 127.82) < 0.005);
});

test("a day without purchases is the plan alone", () => {
  const b = planBase(2711.34, 0, 22);
  assert.equal(b.base, 2711.34);
  assert.ok(b.perDay !== null && Math.abs(b.perDay - 123.24) < 0.005);
});

test("nothing free and no days give no per-day figure", () => {
  assert.equal(planBase(-50, 20, 10).perDay, null);
  assert.equal(planBase(500, 0, 0).perDay, null);
  assert.equal(planBase(500, 0, null).perDay, null);
});

test("the math line shows every part, or just the division", () => {
  assert.equal(
    planBaseMath(2711.34, 100.74, 22, "R$"),
    "R$ 2.711,34 livre + R$ 100,74 já gastos hoje = R$ 2.812,08 ÷ 22 dias",
  );
  assert.equal(planBaseMath(2711.34, 0, 1, "R$"), "R$ 2.711,34 livre ÷ 1 dia");
});

test("Disponível hoje stays goal × days elapsed − spending: the goal of 120 over the real base", () => {
  const goal = 120;
  const spent = 100.74;
  assert.ok(Math.abs(goal * 1 - spent - 19.26) < 0.005);
  // The 22 days of 120 (2.640) fit in the real base (2.812,08) with 172,08 left.
  assert.ok(Math.abs(planBase(2711.34, spent, 22).base - goal * 22 - 172.08) < 0.005);
});
