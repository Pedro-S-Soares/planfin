import { useState } from "react";
import { Pressable, TouchableOpacity, View } from "react-native";
import { useNavigation } from "@react-navigation/native";
import type { NativeStackNavigationProp } from "@react-navigation/native-stack";
import type { AppStackParamList } from "../../../../App";
import { useCurrency } from "../../../context/CurrencyContext";
import { formatMoney, formatShortDate, toNumber } from "../format";
import { palette } from "../../../theme";
import { Text } from "../../../components/ui/Text";
import { Icon } from "../../../components/ui/Icon";
import { QuickPayLine } from "../quick-pay/QuickPayLine";
import { RecentlyPaid } from "../quick-pay/RecentlyPaid";
import type { PayableLine } from "../quick-pay/types";

/** A line of the plan; bills and other cards' invoices carry what is needed to pay them. */
export type PlanLine = PayableLine;

type PlanSectionProps = {
  /** "info": a detail of the line above, already counted there (no sign, muted). */
  sign: "+" | "−" | "info";
  title: string;
  items: PlanLine[];
  /** Shown instead of a sum when there are no items. */
  emptyText?: string;
  /** Single-item line: no "(1) ▾" and no expansion. */
  hideCount?: boolean;
  /** Lines still to pay get a quick "pagar"; payments made here show under it with "desfazer". */
  paySection?: string;
  /** Bill lines get a "pular" that skips the occurrence shown in this line (its own month). */
  skippable?: boolean;
};

/** One line of the plan; expands to show what makes it up. */
export function PlanSection({ sign, title, items, emptyText, hideCount, paySection, skippable }: PlanSectionProps) {
  const navigation = useNavigation<NativeStackNavigationProp<AppStackParamList>>();
  const { currency } = useCurrency();
  const [open, setOpen] = useState(false);
  const total = items.reduce((acc, i) => acc + toNumber(i.amount), 0);
  const isInfo = sign === "info";
  const color = isInfo ? palette.muted : sign === "+" && total >= 0 ? palette.income : total < 0 && sign === "+" ? palette.danger : palette.ink;

  return (
    <View style={{ paddingVertical: 8, borderBottomWidth: 1, borderBottomColor: palette.rule }}>
      <TouchableOpacity
        disabled={items.length === 0 || hideCount}
        onPress={() => setOpen((v) => !v)}
        activeOpacity={0.7}
        style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}
      >
        <Text style={{ flex: 1, fontSize: isInfo ? 12 : 14, color: isInfo ? palette.muted : palette.ink }}>
          {title}
          {items.length > 0 && !hideCount ? (
            <Text style={{ color: palette.muted }}>{open ? "" : `  (${items.length})`}</Text>
          ) : null}
        </Text>
        {items.length > 0 && !hideCount ? <Icon name={open ? "chevron-up" : "chevron-down"} size={18} /> : null}
        <Text style={{ fontSize: isInfo ? 12 : 14, fontWeight: isInfo ? "400" : "700", color }}>
          {items.length === 0 && emptyText
            ? emptyText
            : isInfo
              ? formatMoney(total, currency.symbol)
              : formatMoney(sign === "+" ? total : -total, currency.symbol, { sign: "always" }).replace(/^-/, "− ")
                .replace(/^\+/, "+ ")}
        </Text>
      </TouchableOpacity>
      {open && paySection
        ? items.map((i, idx) => <QuickPayLine key={`${i.label}-${i.date}-${idx}`} line={i} section={paySection} />)
        : null}
      {open && !paySection
        ? items.map((i, idx) => (
            <View key={`${i.label}-${i.date}-${idx}`} style={{ flexDirection: "row", justifyContent: "space-between", paddingTop: 4, paddingLeft: 10 }}>
              <Text style={{ flex: 1, fontSize: 12, color: palette.muted }}>
                {i.label} · {formatShortDate(i.date)}
              </Text>
              {skippable && i.billId && i.month ? (
                <Pressable
                  accessibilityRole="button"
                  accessibilityLabel={`Pular ${i.label} de ${formatShortDate(i.date)}`}
                  hitSlop={8}
                  style={{ marginRight: 8 }}
                  onPress={() =>
                    navigation.navigate("SkipBill", {
                      billId: i.billId ?? "",
                      month: i.month ?? "",
                      name: i.label ?? "",
                      isCard: i.isCard ?? false,
                      dueDate: i.date,
                    })
                  }
                >
                  <Text style={{ fontSize: 12, fontWeight: "700", color: palette.accent }}>pular</Text>
                </Pressable>
              ) : null}
              <Text style={{ fontSize: 12, color: palette.muted }}>{formatMoney(i.amount, currency.symbol)}</Text>
            </View>
          ))
        : null}
      {paySection ? <RecentlyPaid section={paySection} /> : null}
    </View>
  );
}
