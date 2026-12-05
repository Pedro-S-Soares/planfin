import { test } from "node:test";
import assert from "node:assert/strict";
import { payTargetOf } from "./types";

test("a bill still to pay is paid from its own account by default", () => {
  const target = payTargetOf({ label: "Internet", amount: "107.90", billId: "b1", month: "2026-12", status: "overdue", accountId: "bb" });
  assert.deepEqual(target, { kind: "bill", billId: "b1", month: "2026-12", isCard: false, accountId: "bb" });
});

test("a bill already paid or skipped has no quick pay", () => {
  assert.equal(payTargetOf({ label: "Luz", billId: "b2", month: "2026-12", status: "paid" }), null);
  assert.equal(payTargetOf({ label: "Luz", billId: "b2", month: "2026-12", status: "skipped" }), null);
  // A planned quota line carries no bill
  assert.equal(payTargetOf({ label: "Mercado", amount: "800" }), null);
});

test("another card's invoice is paid as an invoice of that month", () => {
  const target = payTargetOf({ label: "Fatura Amazon", cardId: "amz", cardName: "Amazon", invoiceMonth: "2027-01", amount: "358.15" });
  assert.deepEqual(target, { kind: "invoice", cardId: "amz", month: "2027-01", cardName: "Amazon" });
});
