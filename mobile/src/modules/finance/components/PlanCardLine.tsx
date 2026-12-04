import { TouchableOpacity, View } from "react-native";
import { useNavigation } from "@react-navigation/native";
import type { NativeStackNavigationProp } from "@react-navigation/native-stack";
import { Block } from "../../../components/ui/Block";
import { Button } from "../../../components/ui/Button";
import { useUpdateFinancialSettingsMutation } from "../../../graphql/__generated__/hooks";
import { toISODate } from "../../../lib/date";
import type { AppStackParamList } from "../../../../App";
import { palette } from "../../../theme";
import { Text } from "../../../components/ui/Text";

type Navigation = NativeStackNavigationProp<AppStackParamList>;

type PlanCardLineProps = {
  cardId: string | null | undefined;
  cardName: string;
  /** The stored plan card was archived: its name (the plan uses `cardName` until confirmed). */
  replacedCardName: string | null | undefined;
};

/** Which card the plan is built on, with a link to change it and, when that card was archived, a confirmation. */
export function PlanCardLine({ cardId, cardName, replacedCardName }: PlanCardLineProps) {
  const navigation = useNavigation<Navigation>();
  const [confirm, { loading, error }] = useUpdateFinancialSettingsMutation({
    refetchQueries: ["CyclePlan", "FinancialSettings", "FinancePanel"],
  });
  const openSettings = () => navigation.navigate("SalarySettings");

  if (replacedCardName) {
    return (
      <Block padding={14} style={{ marginBottom: 12, backgroundColor: palette.warningSoft }}>
        <Text style={{ fontSize: 13, color: palette.ink, lineHeight: 18 }}>
          O cartão do planejamento ({replacedCardName}) foi arquivado. Por enquanto o plano usa o {cardName}. Confirma?
        </Text>
        {error ? <Text style={{ fontSize: 12, color: palette.danger, marginTop: 6 }}>{error.message}</Text> : null}
        <View style={{ flexDirection: "row", gap: 10, marginTop: 10 }}>
          <Button
            label={`Usar o ${cardName}`}
            size="sm"
            isLoading={loading}
            onPress={() => cardId && confirm({ variables: { cycleCardId: cardId, today: toISODate(new Date()) } })}
          />
          <Button label="Escolher outro" size="sm" variant="secondary" onPress={openSettings} />
        </View>
      </Block>
    );
  }

  return (
    <View style={{ flexDirection: "row", alignItems: "center", flexWrap: "wrap", marginBottom: 10 }}>
      <Text style={{ fontSize: 12, color: palette.muted }}>Plano feito sobre: </Text>
      <Text style={{ fontSize: 12, color: palette.ink, fontWeight: "700" }}>{cardName}</Text>
      <Text style={{ fontSize: 12, color: palette.muted }}> · </Text>
      <TouchableOpacity accessibilityRole="button" onPress={openSettings}>
        <Text style={{ fontSize: 12, color: palette.accent, fontWeight: "700" }}>trocar</Text>
      </TouchableOpacity>
    </View>
  );
}
