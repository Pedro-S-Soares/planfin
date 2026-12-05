import { useCallback } from "react";
import { ActivityIndicator, ScrollView, TouchableOpacity, View } from "react-native";
import { useFocusEffect, useNavigation } from "@react-navigation/native";
import type { NativeStackNavigationProp } from "@react-navigation/native-stack";
import { Button } from "../../components/ui/Button";
import { Block } from "../../components/ui/Block";
import { InlineError } from "../../components/ui/InlineError";
import { useCyclePlanQuery } from "../../graphql/__generated__/hooks";
import { toISODate } from "../../lib/date";
import { usePageTitle } from "../../hooks/usePageTitle";
import { CycleBlockCard } from "./components/CycleBlockCard";
import { FinancePanel } from "./components/FinancePanel";
import { PlanCardLine } from "./components/PlanCardLine";
import { QuickPayProvider } from "./quick-pay/quick-pay-context";
import type { AppStackParamList } from "../../../App";
import { palette } from "../../theme";
import { Text } from "../../components/ui/Text";

type Navigation = NativeStackNavigationProp<AppStackParamList>;

type OneOffLinksProps = {
  /** YYYY-MM and day the new item starts with; defaults to this month. */
  month?: string;
  dueDay?: number;
};

/** Links to add a one-off expense or expected income to a block of the plan. */
function OneOffLinks({ month, dueDay }: OneOffLinksProps) {
  const navigation = useNavigation<Navigation>();
  return (
    <View style={{ flexDirection: "row", gap: 16, marginTop: 10 }}>
      <TouchableOpacity onPress={() => navigation.navigate("BillForm", { direction: "expense", once: true, month, dueDay })}>
        <Text style={{ fontSize: 13, fontWeight: "700", color: palette.accent }}>+ Gasto avulso</Text>
      </TouchableOpacity>
      <TouchableOpacity onPress={() => navigation.navigate("BillForm", { direction: "income", once: true, month, dueDay })}>
        <Text style={{ fontSize: 13, fontWeight: "700", color: palette.accent }}>+ Entrada prevista</Text>
      </TouchableOpacity>
    </View>
  );
}

/** The plan around the main card's invoice: the current one and the next one. */
export function MonthPlanScreen() {
  usePageTitle("Planfin - Planejamento");
  const navigation = useNavigation<Navigation>();
  const today = toISODate(new Date());
  const { data, loading, error, refetch } = useCyclePlanQuery({ variables: { today }, fetchPolicy: "cache-and-network" });

  useFocusEffect(
    useCallback(() => {
      refetch();
    }, [refetch]),
  );

  if (loading && !data) return <ActivityIndicator color={palette.accent} style={{ marginTop: 40 }} />;
  if (error) {
    return (
      <View style={{ padding: 16 }}>
        <InlineError onRetry={() => refetch()} />
      </View>
    );
  }

  const plan = data?.cyclePlan;
  if (!plan?.current || !plan.next) {
    return (
      <View style={{ padding: 16 }}>
        <Block padding={18}>
          <Text style={{ fontSize: 15, fontWeight: "800", color: palette.ink }}>Cadastre o salário e o cartão</Text>
          <Text style={{ fontSize: 13, color: palette.muted, marginVertical: 8 }}>
            O planejamento acompanha a fatura do cartão principal e o salário que paga cada fatura.
          </Text>
          <Button label="Salário e ciclo" size="sm" onPress={() => navigation.navigate("SalarySettings")} />
        </Block>
      </View>
    );
  }

  const cardName = plan.cardName ?? "Cartão";
  const isCurrentClosed = plan.current.status === "closed";
  // A one-off of the open cycle starts on its first purchase day (today once the invoice closed).
  const nextStart = plan.next.goalStart ?? plan.next.purchaseStart;
  const currentBlock = <CycleBlockCard key="current" block={plan.current} cardName={cardName} today={today} footer={<OneOffLinks />} />;
  const nextBlock = (
    <CycleBlockCard
      key="next"
      block={plan.next}
      cardName={cardName}
      today={today}
      isTakingPurchases={isCurrentClosed}
      footer={<OneOffLinks month={nextStart?.slice(0, 7)} dueDay={nextStart ? Number(nextStart.slice(8, 10)) : undefined} />}
    />
  );

  return (
    <QuickPayProvider>
      <ScrollView style={{ flex: 1, backgroundColor: palette.paper }} contentContainerStyle={{ padding: 16, paddingBottom: 40 }}>
        <PlanCardLine cardId={plan.cardId} cardName={cardName} replacedCardName={plan.replacedCardName} />
        {/* Once the invoice closes, the open one is the cycle being managed: it comes first. */}
        {isCurrentClosed ? [nextBlock, currentBlock] : [currentBlock, nextBlock]}
        {/* Cash detail: what leaves the main account before the salary (no longer a Home number). */}
        <FinancePanel />
        <Text style={{ fontSize: 12, color: palette.muted, lineHeight: 17 }}>
          O ciclo segue o fechamento do {cardName}: o que você compra até a véspera do fechamento é pago com o salário do mês
          em que a fatura vence. Troque o cartão do planejamento em Salário e ciclo.
        </Text>
      </ScrollView>
    </QuickPayProvider>
  );
}
