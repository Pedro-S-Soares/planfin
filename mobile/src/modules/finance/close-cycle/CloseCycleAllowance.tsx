import { useState } from "react";
import { Pressable, View } from "react-native";
import { Button } from "../../../components/ui/Button";
import { Text } from "../../../components/ui/Text";
import { useCurrency } from "../../../context/CurrencyContext";
import { useAllowancePlanQuery, useDistributeAllowanceMutation } from "../../../graphql/__generated__/hooks";
import { palette, radius } from "../../../theme";
import { formatMoney, formatShortDate, toNumber } from "../format";

type Choice = "carry" | "distribute";

type CloseCycleAllowanceProps = {
  today: string;
  /** The cycle's left over (step 1), to show where the allowance comes from. */
  leftover: number;
  onDone: () => void;
};

/** Step 2: the left over goes to the next cycle (default) or becomes the allowance now. */
export function CloseCycleAllowance({ today, leftover, onDone }: CloseCycleAllowanceProps) {
  const { currency } = useCurrency();
  const money = (v: number | string | null | undefined) => formatMoney(v, currency.symbol);
  const [choice, setChoice] = useState<Choice>("carry");
  const { data } = useAllowancePlanQuery({ variables: { today, asClosed: true }, fetchPolicy: "network-only" });
  const [distribute, { loading }] = useDistributeAllowanceMutation({
    refetchQueries: ["AllowancePlan", "CyclePlan", "FinancePanel", "FinancialAccounts", "AccountMovements"],
    awaitRefetchQueries: true,
    onCompleted: onDone,
    onError: () => undefined, // o toast global avisa o erro
  });

  const plan = data?.allowancePlan;
  const amount = toNumber(plan?.amount);
  const cash = toNumber(plan?.cash);
  const shares = (plan?.shares ?? []).filter((s) => s !== null);
  const canDistribute = !!plan?.canDistribute && amount > 0 && shares.length > 0;
  const isCapped = !!plan?.capped;

  const handleContinue = () => {
    if (choice === "distribute" && canDistribute) {
      distribute({ variables: { today, asClosed: true, amount: plan?.amount ?? null } });
    } else {
      onDone();
    }
  };

  const option = (value: Choice, title: string, detail: string, isDisabled = false) => {
    const isSelected = choice === value;
    return (
      <Pressable
        accessibilityRole="radio"
        accessibilityState={{ selected: isSelected, disabled: isDisabled }}
        disabled={isDisabled}
        onPress={() => setChoice(value)}
        style={{
          borderWidth: isSelected ? 2 : 1,
          borderColor: isSelected ? palette.accent : palette.rule,
          borderRadius: radius.control,
          padding: 12,
          marginBottom: 8,
          opacity: isDisabled ? 0.5 : 1,
        }}
      >
        <Text style={{ fontSize: 14, fontWeight: "700", color: palette.ink }}>{title}</Text>
        <Text style={{ fontSize: 12, color: palette.muted, marginTop: 2 }}>{detail}</Text>
      </Pressable>
    );
  };

  return (
    <View>
      <Text style={{ fontSize: 13, color: palette.muted, marginBottom: 8 }}>
        Sobra do ciclo {money(leftover)}
        {isCapped ? ` · limitada ao dinheiro livre na conta até ${formatShortDate(plan?.cashUntil)}: ${money(cash)}` : ""}
        {leftover <= 0 ? " · não há mesada neste ciclo" : ""}
      </Text>
      {option("carry", `Levar ${money(Math.max(leftover, 0))} para o próximo ciclo`, "A sobra entra no planejamento da próxima fatura e aumenta a meta diária.")}
      {option(
        "distribute",
        `Distribuir ${money(amount)} agora`,
        canDistribute
          ? `Transfere da conta principal para ${shares.map((s) => `${s.ownerName ?? s.accountName} ${money(s.amount)}`).join(", ")}. A mesada não entra na meta diária. Faça a transferência no banco também.`
          : shares.length === 0
            ? "Crie uma conta de mesada para distribuir."
            : "Sem dinheiro livre na conta para transferir agora.",
        !canDistribute,
      )}
      <Button label={choice === "distribute" ? `Distribuir ${money(amount)} e continuar` : "Continuar"} onPress={handleContinue} isLoading={loading} />
    </View>
  );
}
