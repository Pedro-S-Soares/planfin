import { useState, type ReactNode } from "react";
import { Pressable, View } from "react-native";
import { useNavigation } from "@react-navigation/native";
import type { NativeStackNavigationProp } from "@react-navigation/native-stack";
import type { AppStackParamList } from "../../../../App";
import { CurrencyInput } from "../../../components/CurrencyInput";
import { DatePickerField } from "../../../components/DatePickerField";
import { Button } from "../../../components/ui/Button";
import { Text } from "../../../components/ui/Text";
import { useCurrency } from "../../../context/CurrencyContext";
import { displayToAPI, formatCents, parseCents } from "../../../lib/currency";
import { toISODate } from "../../../lib/date";
import { toast } from "../../../lib/toast";
import { palette, radius } from "../../../theme";
import { AccountPicker } from "../components/AccountPicker";
import { FormLabel } from "../components/FormLabel";
import { formatMoney, formatShortDate, toNumber, type AccountKind } from "../format";
import { useFinancialAccounts } from "../use-financial-accounts";
import { useQuickPayContext } from "./quick-pay-context";
import { payTargetOf, type PayableLine, type PayTarget } from "./types";
import { useQuickPay } from "./use-quick-pay";

const PAYING_KINDS: AccountKind[] = ["checking", "allowance", "reserve"];

type QuickPayLineProps = {
  line: PayableLine;
  /** Section of the plan the line is in (where its undo shows). */
  section: string;
  /** Extra text under the line (e.g. the math of an invoice). */
  detail?: ReactNode;
  /** Word before the date ("vence"). */
  dateLabel?: string;
};

/** A line of the plan with a quick "Pagar": amount, account and date prefilled, confirmed in place. */
export function QuickPayLine({ line, section, detail, dateLabel }: QuickPayLineProps) {
  const { currency } = useCurrency();
  const quickPay = useQuickPayContext();
  const target = quickPay ? payTargetOf(line) : null;
  const [isOpen, setIsOpen] = useState(false);
  const actionLabel = target?.kind === "bill" && target.isCard ? "lançar" : "pagar";
  const navigation = useNavigation<NativeStackNavigationProp<AppStackParamList>>();

  return (
    <View style={{ paddingTop: 4, paddingLeft: 10 }}>
      <View style={{ flexDirection: "row", alignItems: "center", gap: 8 }}>
        <Text style={{ flex: 1, fontSize: 12, color: palette.muted }}>
          {line.label} · {dateLabel ? `${dateLabel} ` : ""}
          {formatShortDate(line.date)}
        </Text>
        {target?.kind === "bill" && !isOpen ? (
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={`Pular ${line.label} de ${formatShortDate(line.date)}`}
            hitSlop={8}
            onPress={() =>
              navigation.navigate("SkipBill", {
                billId: target.billId,
                month: target.month,
                name: line.label ?? "",
                isCard: target.isCard,
                dueDate: line.date,
              })
            }
          >
            <Text style={{ fontSize: 12, fontWeight: "700", color: palette.muted }}>pular</Text>
          </Pressable>
        ) : null}
        {target && !isOpen ? (
          <Pressable accessibilityRole="button" accessibilityLabel={`Pagar ${line.label}`} onPress={() => setIsOpen(true)} hitSlop={8}>
            <Text style={{ fontSize: 12, fontWeight: "700", color: palette.accent }}>{actionLabel}</Text>
          </Pressable>
        ) : null}
        <Text style={{ fontSize: 12, color: palette.muted }}>{formatMoney(line.amount, currency.symbol)}</Text>
      </View>
      {detail}
      {target && isOpen ? <QuickPayForm line={line} section={section} target={target} onClose={() => setIsOpen(false)} /> : null}
    </View>
  );
}

type QuickPayFormProps = {
  line: PayableLine;
  section: string;
  target: PayTarget;
  onClose: () => void;
};

function QuickPayForm({ line, section, target, onClose }: QuickPayFormProps) {
  const quickPay = useQuickPayContext();
  const { pay, isPaying } = useQuickPay();
  const { accounts, primary } = useFinancialAccounts();
  const [amount, setAmount] = useState(formatCents(Math.round(toNumber(line.amount) * 100)));
  const [date, setDate] = useState(toISODate(new Date()));
  const defaultAccount = target.kind === "bill" ? target.accountId : (primary?.id ?? null);
  const [chosenAccount, setChosenAccount] = useState<string | null | undefined>(undefined);
  const accountId = chosenAccount === undefined ? defaultAccount : chosenAccount;
  const isCardBill = target.kind === "bill" && target.isCard;

  const handleConfirm = async () => {
    if (parseCents(amount) === 0) return toast.error("Informe o valor");
    const apiAmount = displayToAPI(amount);
    const undo = await pay(target, { amount: apiAmount, date, accountId });
    if (!undo) return;
    quickPay?.add({
      key: `${section}-${line.label}-${line.date}-${Date.now()}`,
      section,
      label: line.label ?? "",
      amount: apiAmount,
      undo,
    });
    onClose();
  };

  return (
    <View
      style={{
        marginTop: 6,
        marginBottom: 4,
        padding: 10,
        borderRadius: radius.control,
        backgroundColor: palette.paper,
        gap: 2,
      }}
    >
      <FormLabel>Valor</FormLabel>
      <CurrencyInput value={amount} onChange={setAmount} autoFocus />
      {isCardBill ? (
        <Text style={{ fontSize: 12, color: palette.muted, marginBottom: 8 }}>Vai para a fatura do cartão.</Text>
      ) : (
        <AccountPicker
          label={target.kind === "invoice" ? `Pago com (fatura ${target.cardName})` : "Pago com"}
          accounts={accounts}
          value={accountId}
          onChange={setChosenAccount}
          kinds={PAYING_KINDS}
        />
      )}
      <FormLabel>{isCardBill ? "Data da compra" : "Data do pagamento"}</FormLabel>
      <DatePickerField value={date} onChange={setDate} />
      <View style={{ flexDirection: "row", gap: 8, marginTop: 4 }}>
        <View style={{ flex: 1 }}>
          <Button label="Cancelar" variant="secondary" size="sm" onPress={onClose} />
        </View>
        <View style={{ flex: 1 }}>
          <Button label={isCardBill ? "Lançar" : "Confirmar"} size="sm" onPress={handleConfirm} isLoading={isPaying} />
        </View>
      </View>
    </View>
  );
}
