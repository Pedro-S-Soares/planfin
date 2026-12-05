import {
  useDeleteTransferMutation,
  usePayBillMutation,
  usePayInvoiceMutation,
  useUnpayBillMutation,
} from "../../../graphql/__generated__/hooks";
import { MONEY_QUERIES } from "../../../lib/money-queries";
import { toast } from "../../../lib/toast";
import type { PaidEntry, PayTarget } from "./types";

export type QuickPayInput = {
  amount: string;
  date: string;
  accountId: string | null;
};

const MUTATION_OPTIONS = {
  refetchQueries: MONEY_QUERIES,
  awaitRefetchQueries: true,
} as const;

/** Pays a line of the plan with the existing mutations, and undoes it. The Apollo link toasts how each went. */
export function useQuickPay() {
  const [payBill, payBillState] = usePayBillMutation(MUTATION_OPTIONS);
  const [payInvoice, payInvoiceState] = usePayInvoiceMutation(MUTATION_OPTIONS);
  const [unpayBill, unpayBillState] = useUnpayBillMutation(MUTATION_OPTIONS);
  const [deleteTransfer, deleteTransferState] = useDeleteTransferMutation(MUTATION_OPTIONS);

  /** Returns how to undo the payment, or null when it failed (a toast says why). */
  const pay = async (target: PayTarget, input: QuickPayInput): Promise<PaidEntry["undo"] | null> => {
    try {
      if (target.kind === "bill") {
        await payBill({
          variables: {
            billId: target.billId,
            month: target.month,
            amount: input.amount,
            date: input.date,
            accountId: input.accountId && input.accountId !== target.accountId ? input.accountId : null,
          },
        });
        return { kind: "bill", billId: target.billId, month: target.month };
      }
      if (!input.accountId) {
        toast.error("Escolha a conta que paga a fatura");
        return null;
      }
      const result = await payInvoice({
        variables: {
          cardId: target.cardId,
          month: target.month,
          fromAccountId: input.accountId,
          amount: input.amount,
          date: input.date,
        },
      });
      const paymentId = result.data?.payInvoice?.paymentId;
      return paymentId ? { kind: "invoice", paymentId } : null;
    } catch (error) {
      console.error(error);
      return null;
    }
  };

  const undo = async (entry: PaidEntry): Promise<boolean> => {
    try {
      if (entry.undo.kind === "bill") {
        // reopen: back to pending even on a card (a plain undo would skip the month)
        await unpayBill({
          variables: {
            billId: entry.undo.billId,
            month: entry.undo.month,
            reopen: true,
          },
        });
      } else {
        await deleteTransfer({ variables: { id: entry.undo.paymentId } });
      }
      return true;
    } catch (error) {
      console.error(error);
      return false;
    }
  };

  return {
    pay,
    undo,
    isPaying: payBillState.loading || payInvoiceState.loading,
    isUndoing: unpayBillState.loading || deleteTransferState.loading,
  };
}
