import { Pressable, View } from "react-native";
import { Text } from "../../../components/ui/Text";
import { useCurrency } from "../../../context/CurrencyContext";
import { palette } from "../../../theme";
import { formatMoney } from "../format";
import { useQuickPayContext } from "./quick-pay-context";
import { useQuickPay } from "./use-quick-pay";

/** Payments just made from a section of the plan, each with "desfazer". */
export function RecentlyPaid({ section }: { section: string }) {
  const { currency } = useCurrency();
  const quickPay = useQuickPayContext();
  const { undo, isUndoing } = useQuickPay();
  const entries = (quickPay?.paid ?? []).filter((e) => e.section === section);
  if (!quickPay || entries.length === 0) return null;

  return (
    <View style={{ paddingTop: 4, paddingLeft: 10, gap: 4 }}>
      {entries.map((entry) => (
        <View key={entry.key} style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
          <Text style={{ flex: 1, fontSize: 12, color: palette.income }}>
            ✓ Pago: {entry.label} · {formatMoney(entry.amount, currency.symbol)}
          </Text>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={`Desfazer pagamento de ${entry.label}`}
            disabled={isUndoing}
            hitSlop={8}
            onPress={async () => {
              if (await undo(entry)) quickPay.remove(entry.key);
            }}
          >
            <Text style={{ fontSize: 12, fontWeight: "700", color: palette.accent }}>desfazer pagamento</Text>
          </Pressable>
        </View>
      ))}
    </View>
  );
}
