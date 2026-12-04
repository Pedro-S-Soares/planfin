import { StyleSheet, View } from "react-native";
import { AppText } from "../../../components/ui/AppText";
import { Block } from "../../../components/ui/Block";
import { useCurrency } from "../../../context/CurrencyContext";
import { useQuotaStatusQuery } from "../../../graphql/__generated__/hooks";
import { toISODate } from "../../../lib/date";
import { formatMoney } from "../../../lib/money";
import { space } from "../../../theme";
import { formatMonth, toNumber } from "../format";
import { invoiceMonthLabel, type InvoiceCard } from "../invoice-label";
import { closedQuotaText, QuotaClosureLink, quotaTarget, useQuotaClosure } from "./QuotaClosure";

type QuotaInvoiceStatusProps = {
  quotaId: string;
  /** The quota's card (its invoice names the period); undefined for an account quota. */
  card?: InvoiceCard;
};

/**
 * On the quota's page: how it stands in the current invoice (or month, or its own one
 * for a one-off quota), with the action to close it there or reopen it.
 */
export function QuotaInvoiceStatus({ quotaId, card }: QuotaInvoiceStatusProps) {
  const { currency } = useCurrency();
  const fmt = (n: number) => formatMoney(n, currency.symbol);
  const closure = useQuotaClosure();
  const { data } = useQuotaStatusQuery({
    variables: { quotaId, date: toISODate(new Date()) },
    fetchPolicy: "cache-and-network",
  });
  const status = data?.quotaStatus;
  if (!status?.month) return null;

  const periodLabel = card ? `fatura de ${invoiceMonthLabel(status.month, card)}` : formatMonth(status.month);
  const target = quotaTarget(status, status.month, periodLabel);
  const excess = toNumber(status.excess);

  return (
    <Block style={styles.block}>
      <AppText variant="label" tone="muted">
        {card ? "Na " : "Em "}
        {periodLabel}
      </AppText>
      <View style={styles.line}>
        <AppText variant="base" isTabular>
          Gasto {fmt(target.spent)} de {fmt(target.planned)}
        </AppText>
        <AppText variant="baseStrong" tone={target.isClosed ? "income" : excess > 0 ? "danger" : "ink"} isTabular>
          {target.isClosed
            ? closedQuotaText(target.leftOver, currency.symbol)
            : excess > 0
              ? `passou ${fmt(excess)}`
              : `resta ${fmt(toNumber(status.remaining))}`}
        </AppText>
      </View>
      <QuotaClosureLink target={target} onPress={() => closure.ask(target)} />
      {closure.sheet}
    </Block>
  );
}

const styles = StyleSheet.create({
  block: {
    gap: space.xs,
    marginBottom: space.lg,
  },
  line: {
    flexDirection: "row",
    flexWrap: "wrap",
    justifyContent: "space-between",
    gap: space.sm,
  },
});
