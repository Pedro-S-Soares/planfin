import { TouchableOpacity, View } from "react-native";
import { useCurrency } from "../../../context/CurrencyContext";
import type { BillOccurrencesQuery } from "../../../graphql/__generated__/hooks";
import { formatMoney, formatMonth, formatShortDate, toNumber } from "../format";
import { palette, radius } from "../../../theme";
import { Text } from "../../../components/ui/Text";
import { Button } from "../../../components/ui/Button";
import { invoiceMonthLabel, type InvoiceCard } from "../invoice-label";
import { closedQuotaText } from "./QuotaClosure";

export type BillOccurrence = NonNullable<NonNullable<BillOccurrencesQuery["billOccurrences"]>[number]>;

type BillRowProps = {
  occurrence: BillOccurrence;
  /** The bill's card closing and due days, to name its invoice by the due month. */
  card?: InvoiceCard;
  onEdit: () => void;
  onPay: () => void;
  onUndo: () => void;
  onSkip: () => void;
  onUnskip: () => void;
  onAddPurchase: () => void;
  /** Quotas: close it for this invoice/month, or reopen it. */
  onToggleQuotaClosure: () => void;
};

/** One fixed bill: its day, whether this month is settled and what comes next. */
export function BillRow({
  occurrence: o,
  card,
  onEdit,
  onPay,
  onUndo,
  onSkip,
  onUnskip,
  onAddPurchase,
  onToggleQuotaClosure,
}: BillRowProps) {
  const { currency } = useCurrency();
  const isCard = o.bill?.account?.kind === "credit_card";
  const isPaid = o.status === "paid";
  const isSkipped = o.status === "skipped";
  const isOverdue = o.status === "overdue";
  const isBeforeStart = o.status === "before_start";
  const isQuota = o.bill?.kind === "quota";
  const quota = toNumber(o.bill?.amount);
  const spent = toNumber(o.quotaSpent);
  const isQuotaClosed = isQuota && !!o.quotaClosed;
  const isIncome = o.bill?.direction === "income";
  // A planned expense without a day: it waits for the real purchase (never charged by itself).
  const isDateless = !!o.bill?.noDueDay;
  const recurrence = isQuota && !o.bill?.perInvoice
    ? "cota do mês (pela categoria)"
    : isQuota
    ? o.bill?.onceMonth
      ? `cota só ${isCard ? `da fatura de ${invoiceMonthLabel(o.bill.onceMonth, card)}` : `de ${formatMonth(o.bill.onceMonth)}`}`
      : isCard
        ? "cota de toda fatura"
        : "cota do mês"
    : isDateless && o.bill?.onceMonth
      ? `sem data · ${isCard ? `fatura de ${invoiceMonthLabel(o.bill.onceMonth, card)}` : `em ${formatMonth(o.bill.onceMonth)}`}`
    : o.bill?.onceMonth
      ? `só em ${formatMonth(o.bill.onceMonth)}`
      : `todo dia ${o.bill?.dueDay}${o.bill?.lastMonth ? ` até ${formatMonth(o.bill.lastMonth)}` : ""}`;

  const isLastMonth = !!o.bill?.lastMonth && o.bill.lastMonth === o.month;
  const next = o.bill?.onceMonth ? "" : isLastMonth ? " · última" : ` · próxima ${formatShortDate(o.nextDueDate)}`;
  const quotaText = isQuotaClosed
    ? `${closedQuotaText(toNumber(o.quotaLeftOver), currency.symbol)} · gasto ${formatMoney(spent, currency.symbol)}`
    : spent > quota
      ? `Gasto ${formatMoney(spent, currency.symbol)} de ${formatMoney(quota, currency.symbol)} · passou ${formatMoney(spent - quota, currency.symbol)}, saiu do limite diário`
      : `Gasto ${formatMoney(spent, currency.symbol)} de ${formatMoney(quota, currency.symbol)} · ${isPaid ? (isCard ? "fatura fechada" : "mês encerrado") : `resta ${formatMoney(quota - spent, currency.symbol)}`}`;
  const datelessText = isPaid
    ? `${isCard ? "Compra lançada" : "Paga"} em ${formatShortDate(o.paidOn)}`
    : isOverdue
      ? isCard
        ? "A fatura fechou sem a compra"
        : "O mês acabou sem o pagamento"
      : isCard
        ? "Lance a compra quando acontecer"
        : "Registre o pagamento quando acontecer";
  const statusText = isDateless && !isSkipped
    ? datelessText
    : isSkipped
    ? `Pulada neste mês${o.note ? `: ${o.note}` : ""}${next}`
    : isQuota
      ? quotaText
      : isIncome
    ? isPaid
      ? `Recebida em ${formatShortDate(o.paidOn)}${next}`
      : `A receber em ${formatShortDate(o.dueDate)}`
    : isPaid
    ? `${isCard ? "Na fatura" : "Paga"} em ${formatShortDate(o.paidOn)}${next}`
    : isBeforeStart
        ? `Já estava na fatura quando foi cadastrada${next}`
      : isOverdue
        ? `${isCard ? "Não lançada" : "Não paga"} · venceu ${formatShortDate(o.dueDate)}`
        : isCard
          ? `Entra sozinha na fatura em ${formatShortDate(o.dueDate)}`
          : `A pagar até ${formatShortDate(o.dueDate)}`;

  const statusColor = isQuotaClosed
    ? palette.income
    : isQuota
    ? spent > quota
      ? palette.danger
      : palette.muted
    : isPaid
      ? palette.income
      : isOverdue
        ? palette.danger
        : palette.muted;
  const actionLabel = isQuota && !isSkipped
    ? "+ Gasto"
    : isPaid
    ? isCard
      ? "Tirar"
      : "Desfazer"
    : isSkipped
      ? "Voltar"
      : isIncome
        ? "Receber"
        : isDateless
          ? isCard
            ? "Lançar compra"
            : "Pagar"
          : isCard
            ? "Lançar agora"
            : "Pagar";
  // Card bills enter the invoice by themselves: launching early is a secondary action.
  const isPrimaryAction = (isQuota && !isSkipped) || (!isPaid && !isSkipped && (!isCard || isDateless));
  const canSkip = !isPaid && !isSkipped && !isBeforeStart && !(isQuota && spent > 0);
  const onAction = isSkipped ? onUnskip : isQuota ? onAddPurchase : isPaid ? onUndo : onPay;
  // A running quota with money left can be closed for this invoice; a closed one reopened.
  const closureLabel = isQuotaClosed
    ? "Reabrir cota"
    : isQuota && !!o.bill?.perInvoice && o.status === "pending" && spent > 0
      ? "Fechar cota"
      : null;

  return (
    <View style={{ paddingVertical: 12, borderBottomWidth: 1, borderBottomColor: palette.rule }}>
      <View style={{ flexDirection: "row", alignItems: "flex-start", gap: 10 }}>
        <TouchableOpacity onPress={onEdit} activeOpacity={0.7} style={{ flex: 1 }}>
          <Text style={{ fontSize: 15, fontWeight: "700", color: palette.ink }}>{o.bill?.name}</Text>
          <Text style={{ fontSize: 12, color: palette.muted, marginTop: 1 }}>
            {isIncome ? "Entra em" : isCard ? "Cartão" : "Conta"} {o.bill?.account?.name} · {recurrence}
          </Text>
        </TouchableOpacity>
        <Text style={{ fontSize: 15, fontWeight: "700", color: isIncome ? palette.income : palette.ink }}>
          {isIncome ? "+" : ""}
          {formatMoney(isQuota ? o.bill?.amount : o.amount, currency.symbol)}
        </Text>
      </View>
      <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between", marginTop: 8, gap: 10 }}>
        <Text style={{ flex: 1, fontSize: 12, fontWeight: "600", color: statusColor }}>{statusText}</Text>
        {closureLabel ? (
          <TouchableOpacity onPress={onToggleQuotaClosure} activeOpacity={0.75} hitSlop={8}>
            <Text style={{ fontSize: 12, fontWeight: "700", color: isQuotaClosed ? palette.muted : palette.accent }}>
              {closureLabel}
            </Text>
          </TouchableOpacity>
        ) : null}
        {canSkip ? (
          <TouchableOpacity onPress={onSkip} activeOpacity={0.75} hitSlop={8}>
            <Text style={{ fontSize: 12, fontWeight: "700", color: palette.muted }}>Pular mês</Text>
          </TouchableOpacity>
        ) : null}
        <Button
          label={actionLabel}
          size="sm"
          variant={isPrimaryAction ? "primary" : "secondary"}
          isFullWidth={false}
          onPress={onAction}
        />
      </View>
    </View>
  );
}
