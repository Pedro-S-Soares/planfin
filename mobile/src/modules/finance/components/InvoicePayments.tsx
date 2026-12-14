import { Pressable, StyleSheet, View } from "react-native";
import { useNavigation } from "@react-navigation/native";
import type { NativeStackNavigationProp } from "@react-navigation/native-stack";
import type { AppStackParamList } from "../../../../App";
import { AppText } from "../../../components/ui/AppText";
import { MoneyText } from "../../../components/ui/MoneyText";
import { useDeleteTransferMutation } from "../../../graphql/__generated__/hooks";
import { confirm } from "../../../lib/alert";
import { MONEY_QUERIES } from "../../../lib/money-queries";
import { palette, space } from "../../../theme";
import { formatShortDate } from "../format";

/** A payment of an invoice, as the invoices queries return it. */
export type InvoicePaymentLine = {
  id?: string | null;
  amount?: string | null;
  date?: string | null;
  fromAccountId?: string | null;
  fromAccountName?: string | null;
};

type InvoicePaymentsProps = {
  cardId: string;
  /** Invoice the payments belong to (YYYY-MM). */
  month: string;
  payments: (InvoicePaymentLine | null)[] | null | undefined;
};

/** The payments registered on an invoice, each one editable (value, date, account, invoice) or undone. */
export function InvoicePayments({ cardId, month, payments }: InvoicePaymentsProps) {
  const navigation = useNavigation<NativeStackNavigationProp<AppStackParamList>>();
  const [deleteTransfer] = useDeleteTransferMutation({ refetchQueries: MONEY_QUERIES, awaitRefetchQueries: true });
  const lines = (payments ?? []).filter((p): p is InvoicePaymentLine => p !== null && !!p.id);
  if (lines.length === 0) return null;

  return (
    <View style={styles.root}>
      <AppText variant="caption" tone="muted">
        Pagamentos desta fatura
      </AppText>
      {lines.map((p) => (
        <View key={p.id} style={styles.row}>
          <View style={styles.info}>
            <MoneyText amount={p.amount} variant="body" tone="income" />
            <AppText variant="caption" tone="muted" numberOfLines={2}>
              {formatShortDate(p.date)}
              {p.fromAccountName ? ` · ${p.fromAccountName}` : ""}
            </AppText>
          </View>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Editar pagamento"
            hitSlop={8}
            onPress={() =>
              navigation.navigate("EditInvoicePayment", {
                cardId,
                paymentId: p.id ?? "",
                month,
                amount: p.amount ?? "0",
                date: p.date ?? "",
                fromAccountId: p.fromAccountId ?? null,
              })
            }
          >
            <AppText variant="label" tone="accent">
              Editar
            </AppText>
          </Pressable>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Desfazer pagamento"
            hitSlop={8}
            onPress={() =>
              confirm(
                {
                  title: "Desfazer pagamento",
                  message: "O pagamento é apagado e o dinheiro volta para a conta que pagou.",
                  confirmLabel: "Desfazer",
                  destructive: true,
                },
                () => deleteTransfer({ variables: { id: p.id ?? "" } }),
              )
            }
          >
            <AppText variant="label" style={{ color: palette.danger }}>
              Desfazer
            </AppText>
          </Pressable>
        </View>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  root: {
    marginTop: space.md,
    gap: space.xs,
  },
  row: {
    flexDirection: "row",
    alignItems: "center",
    gap: space.md,
  },
  info: {
    flex: 1,
  },
});
