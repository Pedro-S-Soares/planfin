import { useState } from "react";
import { ActivityIndicator, ScrollView } from "react-native";
import { useNavigation } from "@react-navigation/native";
import { CurrencyInput } from "../../components/CurrencyInput";
import { Button } from "../../components/ui/Button";
import { Block } from "../../components/ui/Block";
import { FieldInput } from "../../components/ui/FieldInput";
import {
  useFinancialSettingsQuery,
  useUpdateFinancialSettingsMutation,
} from "../../graphql/__generated__/hooks";
import { displayToAPI, formatCents, parseCents } from "../../lib/currency";
import { toISODate } from "../../lib/date";
import { usePageTitle } from "../../hooks/usePageTitle";
import { AccountPicker } from "./components/AccountPicker";
import { FormLabel } from "./components/FormLabel";
import { SalaryMonthRow, type SalaryMonth } from "./components/SalaryMonthRow";
import { toNumber } from "./format";
import { useFinancialAccounts } from "./use-financial-accounts";
import { palette } from "../../theme";
import { Text } from "../../components/ui/Text";

type SalaryFormProps = {
  initialAmount: string | null | undefined;
  initialDay: number;
  initialAccountId: string | null | undefined;
  /** Card the plan is built on today (the backend's choice: stored, else the oldest active card). */
  initialCycleCardId: string | null | undefined;
  /** The stored plan card was archived: its name, so the owner confirms the stand-in. */
  replacedCycleCardName: string | null | undefined;
};

function SalaryForm({ initialAmount, initialDay, initialAccountId, initialCycleCardId, replacedCycleCardName }: SalaryFormProps) {
  const navigation = useNavigation();
  const { accounts, primary, cards } = useFinancialAccounts();
  // Never inferred from the list order (alphabetical): the backend says which card the plan uses.
  const [effectiveCycleCard, setCycleCardId] = useState<string | null>(initialCycleCardId ?? null);
  const standInName = cards.find((c) => c.id === initialCycleCardId)?.name;
  const [amount, setAmount] = useState(formatCents(Math.round(toNumber(initialAmount) * 100)));
  const [day, setDay] = useState(String(initialDay));
  const [accountId, setAccountId] = useState<string | null | undefined>(initialAccountId ?? undefined);
  const [error, setError] = useState<string | null>(null);
  const effectiveAccount = accountId === undefined ? primary?.id ?? null : accountId;

  const [save, { loading }] = useUpdateFinancialSettingsMutation({
    refetchQueries: ["FinancialSettings", "FinancePanel", "MonthPlan", "CyclePlan"],
    onCompleted: () => navigation.goBack(),
    onError: (e) => setError(e.message),
  });

  const handleSave = () => {
    const businessDay = Number(day);
    if (parseCents(amount) === 0) return setError("Informe o salário líquido");
    if (!businessDay || businessDay < 1 || businessDay > 22) return setError("Dia útil entre 1 e 22");
    save({
      variables: {
        salaryAmount: displayToAPI(amount),
        salaryBusinessDay: businessDay,
        salaryAccountId: effectiveAccount,
        cycleCardId: effectiveCycleCard,
        today: toISODate(new Date()),
      },
    });
  };

  return (
    <>
      <FormLabel>Salário líquido por mês</FormLabel>
      <CurrencyInput value={amount} onChange={setAmount} />
      <FieldInput
        label="Cai no dia útil nº"
        value={day}
        onChange={(v) => setDay(v.replace(/\D/g, "").slice(0, 2))}
        keyboardType="number-pad"
        hint="Sábado conta como dia útil; domingos e feriados nacionais não."
      />
      <AccountPicker label="Cai na conta" accounts={accounts} value={effectiveAccount} onChange={setAccountId} kinds={["checking"]} />
      {replacedCycleCardName && standInName ? (
        <Block padding={12} style={{ marginBottom: 12, backgroundColor: palette.warningSoft }}>
          <Text style={{ fontSize: 13, color: palette.ink, lineHeight: 18 }}>
            O cartão do planejamento ({replacedCycleCardName}) foi arquivado. O plano agora usa o {standInName}: confirme
            abaixo ou escolha outro e salve.
          </Text>
        </Block>
      ) : null}
      <AccountPicker
        label="Cartão do planejamento"
        accounts={accounts}
        value={effectiveCycleCard}
        onChange={setCycleCardId}
        kinds={["credit_card"]}
      />
      <Text style={{ fontSize: 12, color: palette.muted, marginTop: -8, marginBottom: 16, lineHeight: 17 }}>
        O ciclo do plano segue a fatura deste cartão. Cartões novos entram como outro cartão e não mudam o plano.
      </Text>
      {error ? <Text style={{ color: palette.danger, textAlign: "center", marginBottom: 12 }}>{error}</Text> : null}
      <Button label="Salvar salário" onPress={handleSave} isLoading={loading} />
    </>
  );
}

export function SalarySettingsScreen() {
  usePageTitle("Planfin - Salário e ciclo");
  const { data, loading } = useFinancialSettingsQuery({
    variables: { today: toISODate(new Date()) },
    fetchPolicy: "cache-and-network",
  });
  const settings = data?.financialSettings;
  const salaries: SalaryMonth[] = (settings?.upcomingSalaryDates ?? []).flatMap((d) =>
    d?.month && d.date
      ? [
          {
            month: d.month,
            date: d.date,
            isManual: d.isManual ?? false,
            amount: d.amount ?? null,
            paid: d.paid ?? false,
            paidAmount: d.paidAmount ?? null,
            paidOn: d.paidOn ?? null,
          },
        ]
      : [],
  );

  return (
    <ScrollView style={{ flex: 1, backgroundColor: palette.sheet }} contentContainerStyle={{ padding: 18, paddingBottom: 32 }}>
      <Text style={{ fontSize: 14, color: palette.muted, lineHeight: 20, marginBottom: 18 }}>
        O planejamento segue a fatura do cartão principal: o que você compra de um fechamento ao outro é pago com o
        salário do mês em que a fatura vence.
      </Text>
      {loading && !data ? (
        <ActivityIndicator color={palette.accent} />
      ) : (
        <SalaryForm
          key={`${settings?.salaryAmount ?? "new"}-${settings?.effectiveCycleCardId ?? ""}`}
          initialAmount={settings?.salaryAmount}
          initialDay={settings?.salaryBusinessDay ?? 10}
          initialAccountId={settings?.salaryAccountId}
          initialCycleCardId={settings?.effectiveCycleCardId}
          replacedCycleCardName={settings?.replacedCycleCardName}
        />
      )}
      {salaries.length > 0 ? (
        <Block padding={16} style={{ marginTop: 16 }}>
          <Text style={{ fontSize: 12, fontWeight: "700", color: palette.muted }}>Salários</Text>
          <Text style={{ fontSize: 12, color: palette.muted, marginTop: 2 }}>
            Quando cair, marque como pago com o valor e o dia reais. Antes disso, dá para ajustar a previsão do mês.
          </Text>
          {salaries.map((salary) => (
            <SalaryMonthRow key={`${salary.month}-${salary.paid}-${salary.date}-${salary.amount}`} salary={salary} />
          ))}
        </Block>
      ) : null}
      <Text style={{ fontSize: 12, color: palette.muted, marginTop: 16, lineHeight: 18 }}>
        Renda variável, que vai direto para a reserva, não entra no orçamento: lance como receita na conta Reserva.
      </Text>
    </ScrollView>
  );
}
