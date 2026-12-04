import type { ReactNode } from "react";
import { View } from "react-native";
import { Text } from "../../../components/ui/Text";
import { useCurrency } from "../../../context/CurrencyContext";
import { palette } from "../../../theme";
import { formatMoney } from "../format";

type MathRowProps = {
  sign: "+" | "−" | "=";
  label: string;
  amount: number;
  /** Small text under the label (dates, a note). */
  detail?: string;
  /** Inline action at the end of the row (e.g. "pagar"). */
  action?: ReactNode;
  isStrong?: boolean;
};

/** One line of an explained sum: sign, label and amount, as on paper. */
export function MathRow({ sign, label, amount, detail, action, isStrong = false }: MathRowProps) {
  const { currency } = useCurrency();
  const color = sign === "=" ? (amount >= 0 ? palette.income : palette.danger) : palette.ink;

  return (
    <View style={{ flexDirection: "row", alignItems: "center", gap: 8, paddingVertical: 6, borderBottomWidth: 1, borderBottomColor: palette.rule }}>
      <Text style={{ width: 14, fontSize: 14, color: palette.muted }}>{sign}</Text>
      <View style={{ flex: 1 }}>
        <Text style={{ fontSize: 14, fontWeight: isStrong ? "800" : "400", color: palette.ink }}>{label}</Text>
        {detail ? <Text style={{ fontSize: 12, color: palette.muted }}>{detail}</Text> : null}
      </View>
      {action}
      <Text style={{ fontSize: 14, fontWeight: isStrong ? "800" : "700", color }}>{formatMoney(Math.abs(amount), currency.symbol)}</Text>
    </View>
  );
}
