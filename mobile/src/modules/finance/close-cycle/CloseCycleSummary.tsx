import { Pressable, View } from "react-native";
import { useNavigation } from "@react-navigation/native";
import type { NativeStackNavigationProp } from "@react-navigation/native-stack";
import { Text } from "../../../components/ui/Text";
import { useCurrency } from "../../../context/CurrencyContext";
import type { CycleBlockFieldsFragment } from "../../../graphql/__generated__/hooks";
import { palette } from "../../../theme";
import { formatMoney, formatShortDate, toNumber } from "../format";
import type { AppStackParamList } from "../../../../App";
import { MathRow } from "./MathRow";

type Navigation = NativeStackNavigationProp<AppStackParamList>;
type Line = NonNullable<NonNullable<CycleBlockFieldsFragment["fixedBills"]>[number]>;

type CloseCycleSummaryProps = {
  /** The closed (or closed early) invoice block. */
  block: CycleBlockFieldsFragment;
  cardName: string;
};

const present = (items: (Line | null)[] | null | undefined): Line[] => (items ?? []).filter((i): i is Line => i !== null);
const total = (items: Line[]) => items.reduce((acc, i) => acc + toNumber(i.amount), 0);

/** Step 1: how the cycle ends, with the whole math and the bills still to pay. */
export function CloseCycleSummary({ block, cardName }: CloseCycleSummaryProps) {
  const navigation = useNavigation<Navigation>();
  const { currency } = useCurrency();
  const salaries = present(block.salaries);
  const incomes = present(block.incomes);
  const partner = block.partner && !block.partner.received ? toNumber(block.partner.amount) : 0;
  const pending = [...present(block.fixedBills), ...present(block.oneOffBills), ...present(block.otherCards)].sort((a, b) =>
    (a.date ?? "").localeCompare(b.date ?? ""),
  );
  const result = toNumber(block.result);

  const pay = (line: Line) => {
    if (!line.billId || !line.month) return;
    navigation.navigate("PayBill", {
      billId: line.billId,
      month: line.month,
      amount: line.amount ?? "0",
      name: line.label ?? "",
      isCard: line.isCard ?? false,
    });
  };

  return (
    <View>
      <Text style={{ fontSize: 13, color: palette.muted, marginBottom: 8 }}>
        Conta até {formatShortDate(block.windowEnd)}, véspera do salário seguinte. A fatura do {cardName} vence{" "}
        {formatShortDate(block.dueDate)} e é paga com o salário de {formatShortDate(block.salaryDate)}.
      </Text>
      <MathRow sign="+" label="Saldo na conta" amount={toNumber(block.balance)} />
      <MathRow sign="+" label="Salário a receber" amount={total(salaries)} detail={salaries.map((s) => formatShortDate(s.date)).join(", ") || "—"} />
      {incomes.length > 0 ? (
        <MathRow sign="+" label="Entradas previstas" amount={total(incomes)} detail={incomes.map((i) => `${i.label} ${formatShortDate(i.date)}`).join(" · ")} />
      ) : null}
      {partner > 0 ? <MathRow sign="+" label={block.partner?.label ?? "Salário da esposa"} amount={partner} /> : null}
      {block.invoice ? (
        <MathRow sign="−" label={`Fatura ${cardName}`} amount={toNumber(block.invoice.amount)} detail={`vence ${formatShortDate(block.invoice.date)}`} />
      ) : null}
      <MathRow sign="−" label="Pendentes do ciclo anterior" amount={total(pending)} detail={`${pending.length} ${pending.length === 1 ? "conta" : "contas"} até ${formatShortDate(block.windowEnd)}`} />
      <View style={{ paddingLeft: 22 }}>
        {pending.map((line, idx) => (
          <View key={`${line.label}-${line.date}-${idx}`} style={{ flexDirection: "row", alignItems: "center", gap: 8, paddingVertical: 4 }}>
            <Text style={{ flex: 1, fontSize: 12, color: palette.muted }}>
              {line.label} · {formatShortDate(line.date)}
            </Text>
            {line.billId ? (
              <Pressable accessibilityRole="button" accessibilityLabel={`Pagar ${line.label}`} onPress={() => pay(line)} hitSlop={8}>
                <Text style={{ fontSize: 12, fontWeight: "700", color: palette.accent }}>pagar</Text>
              </Pressable>
            ) : null}
            <Text style={{ fontSize: 12, color: palette.muted }}>{formatMoney(line.amount, currency.symbol)}</Text>
          </View>
        ))}
      </View>
      <MathRow sign="=" label={result >= 0 ? "Sobra do ciclo" : "Falta no ciclo"} amount={result} isStrong />
      <Text style={{ fontSize: 12, color: palette.muted, marginTop: 6 }}>
        Pagar uma conta aqui não muda a sobra: ela já estava descontada. Compras no {cardName} ainda hoje entram nesta fatura e diminuem a
        sobra.
      </Text>
    </View>
  );
}
