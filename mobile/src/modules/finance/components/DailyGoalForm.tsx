import { useState } from "react";
import { View } from "react-native";
import { CurrencyInput } from "../../../components/CurrencyInput";
import { Button } from "../../../components/ui/Button";
import { useCurrency } from "../../../context/CurrencyContext";
import { usePeriod } from "../../../context/PeriodContext";
import { useApplyDailyGoalMutation } from "../../../graphql/__generated__/hooks";
import { confirm } from "../../../lib/alert";
import { displayToAPI, formatCents, parseCents } from "../../../lib/currency";
import { formatMoney, formatShortDate } from "../format";
import { planBase, planBaseMath } from "../plan-base";
import { FormLabel } from "./FormLabel";
import { palette, radius } from "../../../theme";
import { Text } from "../../../components/ui/Text";

type DailyGoalFormProps = {
  /** Money for variable spending over the goal's days (the plan's result). */
  available: number;
  /** Today's purchases already taken out of `available` when today is a goal day; they go back into the base. */
  spentToday?: number;
  days: number;
  /** First and last day of the period the goal creates (ISO). */
  startDate: string;
  endDate: string;
  today: string;
  /** Called once the goal is applied (e.g. to close the "Encerrar ciclo" sheet). */
  onApplied?: () => void;
};

/** Daily goal of a cycle: suggestion, what is left for the allowance and the button that applies it. */
export function DailyGoalForm({ available, spentToday = 0, days, startDate, endDate, today, onApplied }: DailyGoalFormProps) {
  const { currency } = useCurrency();
  const money = (v: number) => formatMoney(v, currency.symbol);
  const { refetch: refetchPeriod, setSelectedPeriod, period } = usePeriod();
  const { base, spentToday: spent } = planBase(available, spentToday, days);
  const suggested = Math.max(0, Math.floor(base / days));
  const [goal, setGoal] = useState<string | null>(null);
  const goalValue = goal ?? formatCents(suggested * 100);
  const goalCents = parseCents(goalValue);
  const expectedSpending = (goalCents / 100) * days;
  const leftover = base - expectedSpending;
  const isScheduled = startDate > today;
  const currentGoal = period?.dailyLimit ? Number(period.dailyLimit) : null;

  const [applyGoal, { loading }] = useApplyDailyGoalMutation({
    refetchQueries: ["GroupPeriods", "FinancePanel", "AllowancePlan", "CyclePlan"],
    onCompleted: async (data) => {
      const applied = data.applyDailyGoal;
      if (applied?.id && applied.status === "active") await setSelectedPeriod(applied.id);
      refetchPeriod();
      onApplied?.();
    },
    onError: () => undefined, // o toast global avisa o erro
  });

  const handleApply = () =>
    confirm(
      {
        title: isScheduled ? "Agendar meta diária" : "Usar meta diária",
        message: isScheduled
          ? `A partir de ${formatShortDate(startDate)} o limite passa a ser ${money(goalCents / 100)} por dia, até ${formatShortDate(endDate)}. O período atual termina na véspera.`
          : `O limite passa a ser ${money(goalCents / 100)} por dia, de hoje até ${formatShortDate(endDate)}. O planejamento atual termina ontem.`,
        confirmLabel: isScheduled ? "Agendar" : "Usar",
      },
      () =>
        applyGoal({
          variables: {
            daily: displayToAPI(goalValue),
            startDate: isScheduled ? startDate : null,
            endDate,
            today,
          },
        }),
    );

  return (
    <View style={{ marginTop: 12 }}>
      <FormLabel>Meta diária</FormLabel>
      <CurrencyInput value={goalValue} onChange={setGoal} />
      <View style={{ backgroundColor: palette.paper, borderRadius: radius.control, padding: 12, marginBottom: 12, gap: 4 }}>
        {spent > 0 ? (
          <Text style={{ fontSize: 12, color: palette.muted }}>
            Base: {planBaseMath(available, spent, days, currency.symbol)}
          </Text>
        ) : null}
        <Text style={{ fontSize: 13, color: palette.muted }}>
          {money(goalCents / 100)} × {days} {days === 1 ? "dia" : "dias"} ({formatShortDate(startDate)} a {formatShortDate(endDate)}) = {money(expectedSpending)}
        </Text>
        <Text style={{ fontSize: 14, fontWeight: "800", color: leftover >= 0 ? palette.income : palette.danger }}>
          {leftover >= 0
            ? `Sobra prevista: ${money(leftover)} (${money(leftover / 2)} de mesada para cada)`
            : `Passa ${money(-leftover)} do que dá para gastar`}
        </Text>
        {currentGoal !== null ? (
          <Text style={{ fontSize: 12, color: palette.muted }}>Limite em uso hoje: {money(currentGoal)}/dia</Text>
        ) : null}
      </View>
      <Button
        label={
          isScheduled
            ? `Agendar ${money(goalCents / 100)}/dia a partir de ${formatShortDate(startDate)}`
            : `Usar ${money(goalCents / 100)}/dia até ${formatShortDate(endDate)}`
        }
        onPress={handleApply}
        isLoading={loading}
        isDisabled={goalCents <= 0}
      />
    </View>
  );
}
