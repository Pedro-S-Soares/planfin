import { useState } from "react";
import { ScrollView, View } from "react-native";
import { Controller, useForm } from "react-hook-form";
import { yupResolver } from "@hookform/resolvers/yup";
import { useNavigation, useRoute, type RouteProp } from "@react-navigation/native";
import { CurrencyInput } from "../../components/CurrencyInput";
import { Button } from "../../components/ui/Button";
import { Chip } from "../../components/ui/Chip";
import { FieldInput } from "../../components/ui/FieldInput";
import { useGroup } from "../../context/GroupContext";
import {
  useCreateFinancialAccountMutation,
  useFinancialSettingsQuery,
  useGroupMembersQuery,
  useUpdateFinancialAccountMutation,
  useUpdateFinancialSettingsMutation,
} from "../../graphql/__generated__/hooks";
import { displayToAPI, formatCents, parseCents } from "../../lib/currency";
import { toISODate } from "../../lib/date";
import { usePageTitle } from "../../hooks/usePageTitle";
import { accountFormSchema, type AccountFormValues } from "./account-form-schema";
import { FormLabel } from "./components/FormLabel";
import { ToggleRow } from "./components/ToggleRow";
import { ACCOUNT_KIND_ICON, ACCOUNT_KIND_LABEL, signedApiAmount, toNumber, type AccountKind } from "./format";
import { useFinancialAccounts, type FinancialAccount } from "./use-financial-accounts";
import { EditGate } from "../../components/ui/EditGate";
import type { AppStackParamList } from "../../../App";
import { palette } from "../../theme";
import { Text } from "../../components/ui/Text";

const KINDS: AccountKind[] = ["checking", "credit_card", "benefit", "allowance", "reserve"];

const KIND_HINT: Record<AccountKind, string> = {
  checking: "Onde cai o salário e saem os boletos.",
  credit_card: "As compras viram fatura; ela é paga com a conta.",
  allowance: "Conta pessoal de um de vocês. Gastos aqui não entram no orçamento da casa.",
  reserve: "Reserva de emergência ou investimento. Fica fora do orçamento.",
  benefit:
    "Vale alimentação ou refeição: saldo próprio que recebe um crédito todo mês. Funciona como uma cota à parte: compras pagas com ele não entram na meta diária nem no plano, e o que sobra fica nele.",
};

export function AccountFormScreen() {
  const { params } = useRoute<RouteProp<AppStackParamList, "AccountForm">>();
  const { accounts, loading, refetch } = useFinancialAccounts();
  const editing = params.accountId ? accounts.find((a) => a.id === params.accountId) ?? null : null;
  usePageTitle(params.accountId ? "Planfin - Editar conta" : "Planfin - Nova conta");

  return (
    <EditGate
      id={params.accountId}
      record={editing}
      loading={loading}
      onRetry={() => refetch()}
      missingMessage="Não achamos esta conta. Ela pode ter sido excluída."
    >
      {(account) => <AccountForm key={account?.id ?? "new"} params={params} editing={account} />}
    </EditGate>
  );
}

interface AccountFormProps {
  params: AppStackParamList["AccountForm"];
  /** The saved account, or null for a new one. */
  editing: FinancialAccount | null;
}

function AccountForm({ params, editing }: AccountFormProps) {
  const navigation = useNavigation();
  const { activeGroup } = useGroup();
  const { data: membersData } = useGroupMembersQuery({
    variables: { groupId: activeGroup?.id ?? "" },
    skip: !activeGroup?.id,
  });
  const members = membersData?.groupMembers?.filter((m) => m !== null) ?? [];

  const { control, handleSubmit, watch, setError, formState: { errors } } = useForm({
    resolver: yupResolver(accountFormSchema),
    // The form starts from the saved account: mounted only once it is loaded (see EditGate).
    defaultValues: editing
      ? {
          name: editing.name,
          kind: editing.kind,
          balance: "0,00",
          isNegative: false,
          closingDay: editing.closingDay ? String(editing.closingDay) : "",
          dueDay: editing.dueDay ? String(editing.dueDay) : "",
          ownerUserId: editing.owner?.id ?? null,
          monthlyCredit: formatCents(Math.round(toNumber(editing.monthlyCredit) * 100)),
          creditDay: editing.creditDay ? String(editing.creditDay) : "",
        }
      : {
          name: "",
          kind: params.kind ?? "checking",
          balance: "0,00",
          isNegative: false,
          closingDay: "5",
          dueDay: "15",
          ownerUserId: null,
          monthlyCredit: "0,00",
          creditDay: "1",
        },
  });
  const kind = watch("kind");

  // A new card comes in as "outro cartão": the plan stays on its card unless the owner switches here.
  const { cards } = useFinancialAccounts();
  const { data: settingsData } = useFinancialSettingsQuery({ variables: { today: toISODate(new Date()) }, skip: !!editing });
  const planCardId = settingsData?.financialSettings?.effectiveCycleCardId;
  const planCardName = cards.find((c) => c.id === planCardId)?.name;
  const [usePlanCard, setUsePlanCard] = useState(false);
  const isNewOtherCard = !editing && kind === "credit_card" && !!planCardName;

  const refetchQueries = ["FinancialAccounts", "Invoices"];
  const onError = (error: Error) => setError("root", { message: error.message });
  const onCompleted = () => navigation.goBack();
  const [switchPlanCard, { loading: switching }] = useUpdateFinancialSettingsMutation({
    refetchQueries: ["FinancialSettings", "CyclePlan", "FinancePanel"],
    onError,
    onCompleted,
  });
  const [createAccount, { loading: creating }] = useCreateFinancialAccountMutation({
    refetchQueries,
    onError,
    onCompleted: (data) => {
      const newId = data.createFinancialAccount?.id;
      if (isNewOtherCard && usePlanCard && newId) {
        switchPlanCard({ variables: { cycleCardId: newId, today: toISODate(new Date()) } });
        return;
      }
      navigation.goBack();
    },
  });
  const [updateAccount, { loading: updating }] = useUpdateFinancialAccountMutation({ refetchQueries, onError, onCompleted });

  const onSubmit = (values: AccountFormValues) => {
    const isCard = values.kind === "credit_card";
    const days = isCard
      ? { closingDay: Number(values.closingDay), dueDay: Number(values.dueDay) }
      : { closingDay: null, dueDay: null };
    const ownerUserId = values.kind === "allowance" ? values.ownerUserId ?? null : null;
    const hasCredit = values.kind === "benefit" && parseCents(values.monthlyCredit) > 0;
    const credit = {
      monthlyCredit: hasCredit ? displayToAPI(values.monthlyCredit) : null,
      creditDay: hasCredit ? Number(values.creditDay) : null,
    };

    if (editing) {
      updateAccount({ variables: { id: editing.id, name: values.name, ownerUserId, ...days, ...credit } });
      return;
    }
    createAccount({
      variables: {
        name: values.name,
        kind: values.kind,
        balance: isCard ? null : signedApiAmount(displayToAPI(values.balance), values.isNegative),
        ownerUserId,
        today: toISODate(new Date()),
        ...days,
        ...credit,
      },
    });
  };

  return (
    <ScrollView style={{ flex: 1, backgroundColor: palette.sheet }} contentContainerStyle={{ padding: 18, paddingBottom: 32 }}>
      {editing ? null : (
        <Controller
          control={control}
          name="kind"
          render={({ field: { onChange, value } }) => (
            <View style={{ marginBottom: 16 }}>
              <FormLabel>Tipo</FormLabel>
              <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 7 }}>
                {KINDS.map((k) => (
                  <Chip key={k} label={ACCOUNT_KIND_LABEL[k]} icon={ACCOUNT_KIND_ICON[k]} selected={value === k} onPress={() => onChange(k)} />
                ))}
              </View>
              <Text style={{ fontSize: 12, color: palette.muted, marginTop: 8 }}>{KIND_HINT[value]}</Text>
            </View>
          )}
        />
      )}

      <Controller
        control={control}
        name="name"
        render={({ field: { onChange, value } }) => (
          <FieldInput
            label="Nome"
            value={value}
            onChange={onChange}
            error={errors.name?.message}
            placeholder={kind === "credit_card" ? "Ex: Nubank" : "Ex: Conta Itaú"}
          />
        )}
      />

      {kind === "credit_card" ? (
        <View style={{ flexDirection: "row", gap: 12 }}>
          {(["closingDay", "dueDay"] as const).map((field) => (
            <View key={field} style={{ flex: 1 }}>
              <Controller
                control={control}
                name={field}
                render={({ field: { onChange, value } }) => (
                  <FieldInput
                    label={field === "closingDay" ? "Fecha no dia" : "Vence no dia"}
                    value={value ?? ""}
                    onChange={(v) => onChange(v.replace(/\D/g, "").slice(0, 2))}
                    keyboardType="number-pad"
                    error={errors[field]?.message}
                  />
                )}
              />
            </View>
          ))}
        </View>
      ) : null}

      {isNewOtherCard ? (
        <View style={{ marginBottom: 8 }}>
          <Text style={{ fontSize: 12, color: palette.muted, lineHeight: 17, marginBottom: 8 }}>
            {usePlanCard
              ? `O planejamento passa a seguir a fatura deste cartão, no lugar do ${planCardName}.`
              : `Este cartão entra como outro cartão: o planejamento continua sobre o ${planCardName}.`}
          </Text>
          <ToggleRow
            title="Usar no planejamento"
            description="O ciclo do plano passa a seguir a fatura deste cartão"
            value={usePlanCard}
            onChange={setUsePlanCard}
          />
        </View>
      ) : null}

      {kind === "benefit" ? (
        <>
          <FormLabel>Crédito por mês</FormLabel>
          <Controller
            control={control}
            name="monthlyCredit"
            render={({ field: { onChange, value } }) => <CurrencyInput value={value} onChange={onChange} />}
          />
          <Controller
            control={control}
            name="creditDay"
            render={({ field: { onChange, value } }) => (
              <FieldInput
                label="Cai todo dia"
                value={value ?? ""}
                onChange={(v) => onChange(v.replace(/\D/g, "").slice(0, 2))}
                keyboardType="number-pad"
                error={errors.creditDay?.message}
                hint="O crédito entra sozinho no saldo nesse dia."
              />
            )}
          />
        </>
      ) : null}

      {!editing && kind !== "credit_card" ? (
        <>
          <FormLabel>Saldo hoje</FormLabel>
          <Controller
            control={control}
            name="balance"
            render={({ field: { onChange, value } }) => <CurrencyInput value={value} onChange={onChange} />}
          />
          <Controller
            control={control}
            name="isNegative"
            render={({ field: { onChange, value } }) => (
              <ToggleRow
                title="Saldo negativo"
                description="Ative se a conta está no cheque especial"
                value={value}
                onChange={onChange}
              />
            )}
          />
        </>
      ) : null}

      {kind === "allowance" && members.length > 0 ? (
        <Controller
          control={control}
          name="ownerUserId"
          render={({ field: { onChange, value } }) => (
            <View style={{ marginBottom: 16 }}>
              <FormLabel>De quem é</FormLabel>
              <View style={{ flexDirection: "row", flexWrap: "wrap", gap: 7 }}>
                {members.map((m) => (
                  <Chip
                    key={String(m.id)}
                    label={m.email?.split("@")[0] ?? "—"}
                    selected={value === String(m.id)}
                    onPress={() => onChange(String(m.id))}
                  />
                ))}
              </View>
            </View>
          )}
        />
      ) : null}

      {errors.root ? (
        <Text style={{ color: palette.danger, fontSize: 13, textAlign: "center", marginBottom: 12 }}>{errors.root.message}</Text>
      ) : null}

      <Button label={editing ? "Salvar" : "Adicionar"} onPress={handleSubmit(onSubmit)} isLoading={creating || updating || switching} />
    </ScrollView>
  );
}
