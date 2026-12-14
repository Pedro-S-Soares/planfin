import { useState } from "react";
import { ScrollView, StyleSheet, View } from "react-native";
import { useNavigation, useRoute, type RouteProp } from "@react-navigation/native";
import { CurrencyInput } from "../../components/CurrencyInput";
import { DatePickerField } from "../../components/DatePickerField";
import { Button } from "../../components/ui/Button";
import { Chip } from "../../components/ui/Chip";
import { Text } from "../../components/ui/Text";
import { useInvoicesQuery, useUpdateInvoicePaymentMutation } from "../../graphql/__generated__/hooks";
import { displayToAPI, formatCents, parseCents } from "../../lib/currency";
import { toISODate } from "../../lib/date";
import { MONEY_QUERIES } from "../../lib/money-queries";
import { usePageTitle } from "../../hooks/usePageTitle";
import { palette, space } from "../../theme";
import type { AppStackParamList } from "../../../App";
import { AccountPicker } from "./components/AccountPicker";
import { FormLabel } from "./components/FormLabel";
import { formatShortDate, toNumber } from "./format";
import { invoiceMonthLabel } from "./invoice-label";
import { useFinancialAccounts } from "./use-financial-accounts";

/** Edits a card payment: value, date, paying account and which invoice it pays. */
export function EditInvoicePaymentScreen() {
  usePageTitle("Planfin - Editar pagamento");
  const navigation = useNavigation();
  const { params } = useRoute<RouteProp<AppStackParamList, "EditInvoicePayment">>();
  const { accounts } = useFinancialAccounts();
  const card = accounts.find((a) => a.id === params.cardId);
  const [amount, setAmount] = useState(formatCents(Math.round(toNumber(params.amount) * 100)));
  const [from, setFrom] = useState<string | null>(params.fromAccountId);
  const [date, setDate] = useState(params.date || toISODate(new Date()));
  const [month, setMonth] = useState(params.month);
  const [error, setError] = useState<string | null>(null);

  // The invoice options: the last two closed, the open one and those that already have purchases.
  const { data } = useInvoicesQuery({
    variables: { cardId: params.cardId, today: toISODate(new Date()), past: 2 },
    fetchPolicy: "cache-and-network",
  });
  const invoices = (data?.invoices ?? []).filter((i) => i !== null);

  const [update, { loading }] = useUpdateInvoicePaymentMutation({
    refetchQueries: MONEY_QUERIES,
    awaitRefetchQueries: true,
    onCompleted: () => navigation.goBack(),
    onError: (e) => setError(e.message),
  });

  const save = () => {
    if (!from) return setError("Escolha a conta que pagou");
    if (parseCents(amount) === 0) return setError("Informe um valor");
    update({ variables: { id: params.paymentId, month, fromAccountId: from, amount: displayToAPI(amount), date } });
  };

  return (
    <ScrollView style={styles.root} contentContainerStyle={styles.content}>
      <Text style={styles.title}>Pagamento da fatura {card?.name ?? ""}</Text>
      <FormLabel>Valor pago</FormLabel>
      <CurrencyInput value={amount} onChange={setAmount} />
      <AccountPicker label="Pago com" accounts={accounts} value={from} onChange={setFrom} kinds={["checking", "allowance", "reserve"]} />
      <FormLabel>Data do pagamento</FormLabel>
      <DatePickerField value={date} onChange={setDate} />
      <FormLabel>Fatura que este pagamento paga</FormLabel>
      <View style={styles.chips}>
        {invoices.map((i) => (
          <Chip
            key={i.month}
            label={`${invoiceMonthLabel(i.month, card)} · vence ${formatShortDate(i.dueDate)}`}
            selected={month === i.month}
            onPress={() => setMonth(i.month ?? month)}
          />
        ))}
      </View>
      {error ? <Text style={styles.error}>{error}</Text> : null}
      <Button label="Salvar" onPress={save} isLoading={loading} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: palette.sheet },
  content: { padding: 18 },
  title: { fontSize: 14, color: palette.muted, marginBottom: 16 },
  chips: { flexDirection: "row", flexWrap: "wrap", gap: space.sm, marginBottom: space.lg },
  error: { color: palette.danger, textAlign: "center", marginBottom: 12 },
});
