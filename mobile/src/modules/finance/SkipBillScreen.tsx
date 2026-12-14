import { useState } from "react";
import { ScrollView } from "react-native";
import { useNavigation, useRoute, type RouteProp } from "@react-navigation/native";
import { Button } from "../../components/ui/Button";
import { FieldInput } from "../../components/ui/FieldInput";
import { useSkipBillMutation } from "../../graphql/__generated__/hooks";
import { toISODate } from "../../lib/date";
import { usePageTitle } from "../../hooks/usePageTitle";
import { formatMonth, formatShortDate } from "./format";
import type { AppStackParamList } from "../../../App";
import { palette } from "../../theme";
import { Text } from "../../components/ui/Text";
import { MONEY_QUERIES } from "../../lib/money-queries";

/** Skips one month of a fixed bill without deleting it. */
export function SkipBillScreen() {
  usePageTitle("Planfin - Pular despesa fixa");
  const navigation = useNavigation();
  const { params } = useRoute<RouteProp<AppStackParamList, "SkipBill">>();
  const [note, setNote] = useState("");
  const [error, setError] = useState<string | null>(null);

  const [skipBill, { loading }] = useSkipBillMutation({
    refetchQueries: MONEY_QUERIES,
    onCompleted: () => navigation.goBack(),
    onError: (e) => setError(e.message),
  });

  return (
    <ScrollView style={{ flex: 1, backgroundColor: palette.sheet }} contentContainerStyle={{ padding: 18 }}>
      <Text style={{ fontSize: 15, fontWeight: "700", color: palette.ink }}>{params.name}</Text>
      <Text style={{ fontSize: 13, color: palette.muted, marginBottom: 18, lineHeight: 19 }}>
        {params.dueDate
          ? `A de ${formatShortDate(params.dueDate)} (${formatMonth(params.month)}) não acontece`
          : `Em ${formatMonth(params.month)} ela não acontece`}
        : sai do comprometido e do planejamento
        {params.isCard ? " e não entra na fatura" : ""}. A despesa fixa continua cadastrada e volta no mês seguinte.
      </Text>
      <FieldInput
        label="Motivo (opcional)"
        value={note}
        onChange={setNote}
        placeholder="Ex.: Tobias não vai à creche este mês"
        maxLength={200}
      />
      {error ? <Text style={{ color: palette.danger, textAlign: "center", marginBottom: 12 }}>{error}</Text> : null}
      <Button
        label={params.dueDate ? `Pular ${formatShortDate(params.dueDate)}` : `Pular ${formatMonth(params.month)}`}
        onPress={() =>
          skipBill({ variables: { billId: params.billId, month: params.month, note: note.trim() || null } })
        }
        isLoading={loading}
      />
    </ScrollView>
  );
}
