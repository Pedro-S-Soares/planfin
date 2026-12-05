import type { CycleBlockFieldsFragment } from "../../../graphql/__generated__/hooks";

/** A line of the plan that may be paid from the plan itself (a bill or another card's invoice). */
export type PayableLine = NonNullable<NonNullable<CycleBlockFieldsFragment["previousPending"]>[number]>;

/** What is paid from a line: a bill occurrence or an invoice of another card. */
export type PayTarget =
  | {
      kind: "bill";
      billId: string;
      month: string;
      isCard: boolean;
      accountId: string | null;
    }
  | { kind: "invoice"; cardId: string; month: string; cardName: string };

/** A payment made on this screen, kept so it can be undone. */
export type PaidEntry = {
  key: string;
  /** Section of the plan the line was in ("previous", "fixed", "oneOff", "otherCards"). */
  section: string;
  label: string;
  amount: string;
  undo: { kind: "bill"; billId: string; month: string } | { kind: "invoice"; paymentId: string };
};

const STILL_TO_PAY = new Set(["pending", "overdue"]);

/** The payment a line allows, or null (already paid, a quota, a line without a bill). */
export function payTargetOf(line: PayableLine): PayTarget | null {
  if (line.cardId && line.invoiceMonth) {
    return {
      kind: "invoice",
      cardId: line.cardId,
      month: line.invoiceMonth,
      cardName: line.cardName ?? "",
    };
  }
  if (line.billId && line.month && STILL_TO_PAY.has(line.status ?? "")) {
    return {
      kind: "bill",
      billId: line.billId,
      month: line.month,
      isCard: line.isCard ?? false,
      accountId: line.accountId ?? null,
    };
  }
  return null;
}
