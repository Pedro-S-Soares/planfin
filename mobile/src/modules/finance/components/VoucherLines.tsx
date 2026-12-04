import { View } from "react-native";
import { Text } from "../../../components/ui/Text";
import { useCurrency } from "../../../context/CurrencyContext";
import type { CycleBlockFieldsFragment } from "../../../graphql/__generated__/hooks";
import { palette } from "../../../theme";
import { formatMoney, formatShortDate, toNumber } from "../format";

type Voucher = NonNullable<NonNullable<CycleBlockFieldsFragment["vouchers"]>[number]>;

type VoucherLinesProps = {
  vouchers: CycleBlockFieldsFragment["vouchers"];
  /** Compact: only "saldo · gasto" (Home); full: the whole math (plan). */
  isCompact?: boolean;
};

const present = (vouchers: VoucherLinesProps["vouchers"]): Voucher[] =>
  (vouchers ?? []).filter((v): v is Voucher => v !== null);

/**
 * The meal voucher as a spending bucket apart from the plan, like a quota:
 * what is left on it and what was spent with it. Purchases paid with the
 * voucher don't count in the daily goal; only what goes beyond its balance does.
 */
export function VoucherLines({ vouchers, isCompact = false }: VoucherLinesProps) {
  const { currency } = useCurrency();
  const money = (v: number | string | null | undefined) => formatMoney(v, currency.symbol);
  const items = present(vouchers);

  if (items.length === 0) return null;

  return (
    <View style={{ gap: 6 }}>
      {items.map((v) => {
        const balance = toNumber(v.balance);
        const credits = (v.credits ?? []).filter((c) => c !== null);
        const isShort = balance < 0;

        return (
          <View key={v.accountId ?? v.label} accessibilityLabel={`Vale ${v.label}`}>
            <View style={{ flexDirection: "row", justifyContent: "space-between", gap: 8 }}>
              <Text style={{ flex: 1, fontSize: 14, color: palette.ink }}>Vale ({v.label})</Text>
              <Text style={{ fontSize: 14, fontWeight: "700", color: isShort ? palette.danger : palette.ink }}>
                saldo {money(balance)}
              </Text>
            </View>
            <Text style={{ fontSize: 12, color: palette.muted }}>
              gasto {money(v.spent)} no ciclo
              {isShort ? ` · ${money(-balance)} além do saldo entram na meta diária` : ""}
            </Text>
            {!isCompact && credits.length > 0 ? (
              <Text style={{ fontSize: 12, color: palette.muted }}>
                saldo hoje {money(balance)}
                {credits.map((c) => ` + crédito ${formatShortDate(c.date)} ${money(c.amount)}`).join("")} ={" "}
                {money(v.total)} até {formatShortDate(v.until)}
              </Text>
            ) : null}
            {!isCompact ? (
              <Text style={{ fontSize: 12, color: palette.muted }}>
                Fora do plano: o vale não paga contas nem vira mesada, e o que sobra fica no {v.label}.
              </Text>
            ) : null}
          </View>
        );
      })}
    </View>
  );
}
