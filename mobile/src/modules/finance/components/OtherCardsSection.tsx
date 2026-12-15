import { useState } from "react";
import { Pressable, TouchableOpacity, View } from "react-native";
import { useNavigation } from "@react-navigation/native";
import type { NativeStackNavigationProp } from "@react-navigation/native-stack";
import type { AppStackParamList } from "../../../../App";
import { Icon } from "../../../components/ui/Icon";
import { Text } from "../../../components/ui/Text";
import { useCurrency } from "../../../context/CurrencyContext";
import { useInvoiceQuery } from "../../../graphql/__generated__/hooks";
import { toISODate } from "../../../lib/date";
import { palette } from "../../../theme";
import { formatMoney, formatShortDate, toNumber } from "../format";
import { QuickPayLine } from "../quick-pay/QuickPayLine";
import { RecentlyPaid } from "../quick-pay/RecentlyPaid";
import type { PayableLine } from "../quick-pay/types";

type OtherCardsSectionProps = {
  /** Invoices of the other cards due in the block's window, by what is still to pay. */
  invoices: PayableLine[];
  /** Invoices due in the window already paid in full (not in the plan). */
  paid: PayableLine[];
  paySection: string;
};

/** The math of one invoice: purchases so far + fixed bills still to come − what was paid. */
function InvoiceMath({ line }: { line: PayableLine }) {
  const { currency } = useCurrency();
  const money = (v: string | null | undefined) => formatMoney(v, currency.symbol);
  const bills = toNumber(line.cardBillsAmount);
  const paid = toNumber(line.invoicePaid);
  const parts = [
    `compras de ${formatShortDate(line.purchaseStart)} a ${formatShortDate(line.lastPurchaseDate)}: ${money(line.invoiceTotal)}`,
  ];
  if (bills > 0) parts.push(`+ fixas a lançar ${money(line.cardBillsAmount)}`);
  if (paid > 0) parts.push(`− já pago ${money(line.invoicePaid)}`);

  return (
    <Text
      style={{
        fontSize: 11,
        color: palette.muted,
        paddingLeft: 10,
        marginTop: 1,
      }}
    >
      {parts.join(" ")}
    </Text>
  );
}

/** Purchases, installments and refunds that make up the invoice, loaded when the line is opened. */
function InvoiceEntries({ cardId, month }: { cardId: string; month: string }) {
  const { currency } = useCurrency();
  const { data, loading } = useInvoiceQuery({
    variables: { cardId, month, today: toISODate(new Date()) },
    fetchPolicy: "cache-and-network",
  });
  const entries = (data?.invoice?.entries ?? []).filter((e) => e !== null);
  if (loading && !data) return <Text style={{ fontSize: 11, color: palette.muted, paddingLeft: 18 }}>Carregando…</Text>;
  if (entries.length === 0) return <Text style={{ fontSize: 11, color: palette.muted, paddingLeft: 18 }}>Nenhuma compra nesta fatura ainda.</Text>;
  return (
    <View style={{ paddingLeft: 18, marginTop: 2 }}>
      {[...entries].reverse().map((e) => (
        <View key={e.id} style={{ flexDirection: "row", justifyContent: "space-between", gap: 8, paddingVertical: 1 }}>
          <Text style={{ flex: 1, fontSize: 11, color: palette.muted }}>
            {formatShortDate(e.date)} · {e.note || "Compra"}
            {e.installmentCount ? ` (${e.installmentNumber}/${e.installmentCount})` : ""}
          </Text>
          <Text style={{ fontSize: 11, color: palette.muted }}>
            {e.type === "income" ? "− " : ""}
            {formatMoney(e.amount, currency.symbol)}
          </Text>
        </View>
      ))}
    </View>
  );
}

/** A pending invoice line that opens into the purchases that make its total. */
function InvoiceLine({ line, paySection }: { line: PayableLine; paySection: string }) {
  const [isOpen, setIsOpen] = useState(false);
  return (
    <View>
      <QuickPayLine
        line={line}
        dateLabel="vence"
        section={paySection}
        detail={
          <View>
            <InvoiceMath line={line} />
            <Pressable
              accessibilityRole="button"
              accessibilityLabel={`${isOpen ? "Esconder" : "Ver"} as compras da fatura ${line.cardName}`}
              onPress={() => setIsOpen((v) => !v)}
              hitSlop={6}
              style={{ paddingLeft: 10, paddingVertical: 2 }}
            >
              <Text style={{ fontSize: 11, fontWeight: "700", color: palette.accent }}>
                {isOpen ? "esconder compras" : "ver compras e parcelas"}
              </Text>
            </Pressable>
            {isOpen && line.cardId && line.invoiceMonth ? <InvoiceEntries cardId={line.cardId} month={line.invoiceMonth} /> : null}
          </View>
        }
      />
    </View>
  );
}

/** "Outros cartões": each card's invoice due in the window, with its math, a quick "pagar" and the ones already paid. */
export function OtherCardsSection({ invoices, paid, paySection }: OtherCardsSectionProps) {
  const navigation = useNavigation<NativeStackNavigationProp<AppStackParamList>>();
  const { currency } = useCurrency();
  const [open, setOpen] = useState(false);
  const total = invoices.reduce((acc, i) => acc + toNumber(i.amount), 0);
  const count = invoices.length + paid.length;

  return (
    <View
      style={{
        paddingVertical: 8,
        borderBottomWidth: 1,
        borderBottomColor: palette.rule,
      }}
    >
      <TouchableOpacity
        onPress={() => setOpen((v) => !v)}
        activeOpacity={0.7}
        accessibilityRole="button"
        style={{
          flexDirection: "row",
          justifyContent: "space-between",
          alignItems: "center",
        }}
      >
        <Text style={{ flex: 1, fontSize: 14, color: palette.ink }}>
          Outros cartões
          <Text style={{ color: palette.muted }}>{open ? "" : `  (${count})`}</Text>
        </Text>
        <Icon name={open ? "chevron-up" : "chevron-down"} size={18} />
        <Text style={{ fontSize: 14, fontWeight: "700", color: palette.ink }}>
          {invoices.length === 0 ? "—" : formatMoney(-total, currency.symbol, { sign: "always" }).replace(/^-/, "− ")}
        </Text>
      </TouchableOpacity>
      {open ? (
        <View>
          {invoices.map((line, idx) => (
            <InvoiceLine key={`${line.cardId}-${line.invoiceMonth}-${idx}`} line={line} paySection={paySection} />
          ))}
          {paid.map((line, idx) => (
            <Pressable
              key={`paid-${line.cardId}-${line.invoiceMonth}-${idx}`}
              accessibilityRole="button"
              accessibilityLabel={`Ver a fatura ${line.label} que vence em ${formatShortDate(line.date)}`}
              onPress={() => navigation.navigate("Invoice", { cardId: line.cardId ?? "", month: line.invoiceMonth ?? "" })}
              style={{ paddingTop: 4, paddingLeft: 10 }}
            >
              <Text style={{ fontSize: 12, color: palette.muted }}>
                {line.label} · vence {formatShortDate(line.date)} · já paga ({formatMoney(line.invoicePaid, currency.symbol)}), fora da
                conta · <Text style={{ fontWeight: "700", color: palette.accent }}>ver pagamentos</Text>
              </Text>
            </Pressable>
          ))}
        </View>
      ) : null}
      <RecentlyPaid section={paySection} />
    </View>
  );
}
