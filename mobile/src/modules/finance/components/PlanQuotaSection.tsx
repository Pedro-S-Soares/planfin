import { useState } from "react";
import { TouchableOpacity, View } from "react-native";
import { useCurrency } from "../../../context/CurrencyContext";
import type { CycleBlockFieldsFragment } from "../../../graphql/__generated__/hooks";
import { formatMoney, toNumber } from "../format";
import { palette } from "../../../theme";
import { Text } from "../../../components/ui/Text";
import { Icon } from "../../../components/ui/Icon";
import { closedQuotaText, QuotaClosureLink, quotaTarget, useQuotaClosure } from "./QuotaClosure";

type PlanQuota = NonNullable<NonNullable<CycleBlockFieldsFragment["quotas"]>[number]>;

type PlanQuotaSectionProps = {
  block: CycleBlockFieldsFragment;
};

/**
 * "Cotas da fatura" in the plan: the sum the plan counts, and each quota with what it
 * counts for and the action to close it for this invoice (or reopen it).
 */
export function PlanQuotaSection({ block }: PlanQuotaSectionProps) {
  const { currency } = useCurrency();
  const money = (v: number | string | null | undefined) => formatMoney(v, currency.symbol);
  const [open, setOpen] = useState(false);
  const closure = useQuotaClosure();
  const quotas = (block.quotas ?? []).filter((q): q is PlanQuota => !!q?.quotaId);
  if (quotas.length === 0) return null;

  const isOpenInvoice = block.status === "open";
  const total = quotas.reduce((acc, q) => acc + toNumber(q.amount), 0);
  const month = block.invoiceMonth ?? "";
  const periodLabel = isOpenInvoice ? "fatura atual" : "próxima fatura";

  return (
    <View style={{ paddingVertical: 8, borderBottomWidth: 1, borderBottomColor: palette.rule }}>
      <TouchableOpacity
        onPress={() => setOpen((v) => !v)}
        activeOpacity={0.7}
        style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}
      >
        <Text style={{ flex: 1, fontSize: 14, color: palette.ink }}>
          {isOpenInvoice ? "Cotas da fatura (o que resta)" : "Cotas da fatura"}
          <Text style={{ color: palette.muted }}>{open ? "" : `  (${quotas.length})`}</Text>
        </Text>
        <Icon name={open ? "chevron-up" : "chevron-down"} size={18} />
        <Text style={{ fontSize: 14, fontWeight: "700", color: palette.ink }}>
          {formatMoney(-total, currency.symbol, { sign: "always" }).replace(/^-/, "− ").replace(/^\+/, "+ ")}
        </Text>
      </TouchableOpacity>
      {open
        ? quotas.map((q) => {
            const target = quotaTarget(q, month, periodLabel);
            const detail = target.isClosed
              ? closedQuotaText(target.leftOver, currency.symbol)
              : isOpenInvoice
                ? `gasto ${money(q.spent)} de ${money(q.planned)}`
                : "valor cheio";
            return (
              <View key={q.quotaId} style={{ paddingTop: 6, paddingLeft: 10, gap: 2 }}>
                <View style={{ flexDirection: "row", justifyContent: "space-between", gap: 8 }}>
                  <Text style={{ flex: 1, fontSize: 12, color: palette.muted }}>
                    {q.label} · <Text style={{ color: target.isClosed ? palette.income : palette.muted }}>{detail}</Text>
                  </Text>
                  <Text style={{ fontSize: 12, color: palette.muted }}>{money(q.amount)}</Text>
                </View>
                <QuotaClosureLink target={target} onPress={() => closure.ask(target)} />
              </View>
            );
          })
        : null}
      {closure.sheet}
    </View>
  );
}
