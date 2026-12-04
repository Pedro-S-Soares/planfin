import { useState } from "react";
import { ScrollView, View } from "react-native";
import { useNavigation } from "@react-navigation/native";
import { Button } from "../../../components/ui/Button";
import { LoadingScreen } from "../../../components/ui/LoadingScreen";
import { Text } from "../../../components/ui/Text";
import { useCyclePlanQuery } from "../../../graphql/__generated__/hooks";
import { usePageTitle } from "../../../hooks/usePageTitle";
import { toISODate } from "../../../lib/date";
import { palette } from "../../../theme";
import { CycleBlockCard } from "../components/CycleBlockCard";
import { formatShortDate, toNumber } from "../format";
import { CloseCycleAllowance } from "./CloseCycleAllowance";
import { CloseCycleSummary } from "./CloseCycleSummary";
import { cycleMonthName } from "./cycle-month";

type Step = 1 | 2 | 3;

const STEP_TITLES: Record<Step, string> = { 1: "Como o ciclo termina", 2: "Mesada", 3: "Meta do novo ciclo" };

/**
 * "Encerrar ciclo": on the invoice's last purchase day (or once it closed) the plan is seen as
 * closed: (1) the left over with the whole math and the bills still to pay, (2) the allowance,
 * carried (default) or distributed now, (3) the daily goal of the next cycle, scheduled from its
 * first purchase day.
 */
export function CloseCycleScreen() {
  usePageTitle("Planfin - Encerrar ciclo");
  const navigation = useNavigation();
  const today = toISODate(new Date());
  const [step, setStep] = useState<Step>(1);
  const { data, loading } = useCyclePlanQuery({ variables: { today, asClosed: true }, fetchPolicy: "cache-and-network" });

  const plan = data?.cyclePlan;
  if (!plan) return loading ? <LoadingScreen /> : <Text style={{ padding: 18 }}>Sem planejamento por fatura.</Text>;

  const current = plan.current;
  const next = plan.next;
  const cardName = plan.cardName ?? "cartão";

  if (!current || !next || current.status !== "closed") {
    return (
      <View style={{ padding: 18 }}>
        <Text style={{ fontSize: 14, color: palette.ink }}>
          O ciclo pode ser encerrado no último dia de compras ({formatShortDate(current?.lastPurchaseDate)}) ou depois que a fatura fechar.
        </Text>
      </View>
    );
  }

  return (
    <ScrollView style={{ flex: 1, backgroundColor: palette.sheet }} contentContainerStyle={{ padding: 18, paddingBottom: 40 }}>
      <Text style={{ fontSize: 12, fontWeight: "700", color: palette.muted }}>
        Ciclo de {cycleMonthName(current.purchaseStart)} · compras de {formatShortDate(current.purchaseStart)} a{" "}
        {formatShortDate(current.lastPurchaseDate)}
      </Text>
      <Text style={{ fontSize: 18, fontWeight: "800", color: palette.ink, marginBottom: 10 }} accessibilityRole="header">
        {step}/3 · {STEP_TITLES[step]}
      </Text>

      {step === 1 ? (
        <>
          <CloseCycleSummary block={current} cardName={cardName} />
          <Button label="Continuar" onPress={() => setStep(2)} style={{ marginTop: 16 }} />
        </>
      ) : null}

      {step === 2 ? <CloseCycleAllowance today={today} leftover={toNumber(current.result)} onDone={() => setStep(3)} /> : null}

      {step === 3 ? (
        <>
          <Text style={{ fontSize: 13, color: palette.muted, marginBottom: 8 }}>
            Meta sugerida = livre para gastos variáveis ÷ {next.days ?? 0} dias de compra ({formatShortDate(next.goalStart)} a{" "}
            {formatShortDate(next.lastPurchaseDate)}).
          </Text>
          <CycleBlockCard block={next} cardName={cardName} today={today} onGoalApplied={() => navigation.goBack()} />
        </>
      ) : null}
    </ScrollView>
  );
}
