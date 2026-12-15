import type { ReactNode } from "react";
import { View } from "react-native";
import { Block } from "../../../components/ui/Block";
import { useCurrency } from "../../../context/CurrencyContext";
import type { CycleBlockFieldsFragment } from "../../../graphql/__generated__/hooks";
import { formatMoney, formatShortDate, toNumber } from "../format";
import { DailyGoalForm } from "./DailyGoalForm";
import { PartnerIncomeRow } from "./PartnerIncomeRow";
import { OtherCardsSection } from "./OtherCardsSection";
import { PlanQuotaSection } from "./PlanQuotaSection";
import { PlanSection, type PlanLine } from "./PlanSection";
import { VoucherLines } from "./VoucherLines";
import { palette, radius } from "../../../theme";
import { Text } from "../../../components/ui/Text";
import { planBase, planBaseMath } from "../plan-base";
import { useQuickPayContext } from "../quick-pay/quick-pay-context";

type CycleBlockCardProps = {
  block: CycleBlockFieldsFragment;
  cardName: string;
  today: string;
  /** Extra actions under the result (links to add one-off items). */
  footer?: ReactNode;
  /** The next invoice already takes today's purchases (the current one closed). */
  isTakingPurchases?: boolean;
  /** Called once the daily goal of the block is applied. */
  onGoalApplied?: () => void;
};

const lines = (items: (PlanLine | null)[] | null | undefined): PlanLine[] =>
  (items ?? []).filter((i): i is PlanLine => i !== null);

function headerTexts(block: CycleBlockFieldsFragment, cardName: string, isTakingPurchases: boolean) {
  const due = formatShortDate(block.dueDate);
  const salary = formatShortDate(block.salaryDate);

  switch (block.status) {
    case "open":
      return {
        title: `Fatura atual · ${cardName}`,
        subtitle: `Compras até ${formatShortDate(block.lastPurchaseDate)} · vence ${due} · paga com o salário de ${salary}`,
        resultLabel: `Ainda dá para gastar até ${formatShortDate(block.lastPurchaseDate)}`,
      };
    case "closed":
      return {
        title: `Fatura fechada · ${cardName}`,
        subtitle: `Vence ${due} · paga com o salário de ${salary}`,
        resultLabel: `Sobra até ${formatShortDate(block.windowEnd)}`,
      };
    default:
      return {
        title: `${isTakingPurchases ? "Fatura aberta" : "Próxima fatura"} · ${cardName}`,
        subtitle: `Compras de ${formatShortDate(block.purchaseStart)} a ${formatShortDate(block.lastPurchaseDate)} · vence ${due} · paga com o salário de ${salary}`,
        resultLabel: "Livre para gastos variáveis no ciclo",
      };
  }
}

/** One invoice of the cycle card and the money that pays it, as on paper. */
export function CycleBlockCard({ block, cardName, today, footer, isTakingPurchases = false, onGoalApplied }: CycleBlockCardProps) {
  const { currency } = useCurrency();
  const money = (v: number | string | null | undefined) => formatMoney(v, currency.symbol);
  const { title, subtitle, resultLabel } = headerTexts(block, cardName, isTakingPurchases);
  const result = toNumber(block.result);
  const isPositive = result >= 0;
  const isClosed = block.status === "closed";
  const salaryMonth = (block.salaryDate ?? today).slice(0, 7);
  const incomes = lines(block.incomes);
  const installments = lines(block.installments);
  const otherCards = lines(block.otherCards);
  const otherCardsPaid = lines(block.otherCardsPaid);
  const oneOffBills = lines(block.oneOffBills);
  const days = block.days ?? 0;
  const spentToday = block.status === "open" ? toNumber(block.spentToday) : 0;
  const perDay = planBase(result, spentToday, days).perDay ?? 0;
  const carry = block.carry;
  const quotaLeftovers = lines(block.quotaLeftovers);
  const previousPending = lines(block.previousPending);
  const carryAmount = toNumber(carry?.amount);
  // Sections of this block whose lines can be paid in place (keys unique per block).
  const pay = (section: string) => `${block.status}-${section}`;
  const quickPay = useQuickPayContext();
  const hasPaidPrevious = (quickPay?.paid ?? []).some((e) => e.section === pay("previous"));

  return (
    <Block padding={16} style={{ marginBottom: 12 }}>
      <Text style={{ fontSize: 12, fontWeight: "700", color: palette.muted }}>{title}</Text>
      <Text style={{ fontSize: 12, color: palette.muted, marginBottom: 2 }}>{subtitle}</Text>
      <Text style={{ fontSize: 12, color: palette.muted, marginBottom: 6 }}>
        Conta até {formatShortDate(block.windowEnd)}, véspera do salário seguinte
      </Text>

      {block.balance != null ? (
        <PlanSection sign="+" title="Saldo na conta" items={[{ label: "Conta principal", date: today, amount: block.balance }]} hideCount />
      ) : null}
      {carry ? (
        <PlanSection
          sign={carryAmount >= 0 ? "+" : "−"}
          title={carryAmount >= 0 ? "Sobra da fatura fechada" : "Falta da fatura fechada"}
          items={[{ ...carry, amount: String(Math.abs(carryAmount)) }]}
          hideCount
        />
      ) : null}
      {quotaLeftovers.length > 0 ? (
        <View style={{ marginTop: -4, marginBottom: 8, gap: 2 }}>
          {quotaLeftovers.map((l) => (
            <Text key={l.label} style={{ fontSize: 12, color: palette.income }}>
              inclui {l.label}: {money(l.amount)}
            </Text>
          ))}
        </View>
      ) : null}
      {previousPending.length > 0 || hasPaidPrevious ? (
        <View style={{ marginTop: -4, marginBottom: 8 }}>
          <PlanSection
            sign="info"
            title="já descontados da sobra: Pendentes do ciclo anterior"
            items={previousPending}
            emptyText="tudo pago"
            paySection={pay("previous")}
          />
        </View>
      ) : null}
      <PlanSection sign="+" title={block.status === "next" ? "Salário" : "Salário a receber"} items={lines(block.salaries)} emptyText="—" />
      <PartnerIncomeRow month={salaryMonth} partner={block.partner} />
      <PlanSection sign="+" title="Entradas previstas" items={incomes} emptyText="—" />

      {block.invoice ? (
        <PlanSection sign="−" title={`Fatura ${cardName}${isClosed ? "" : " até agora"}`} items={[block.invoice]} hideCount />
      ) : null}
      {!isClosed ? (
        <PlanSection
          sign="−"
          title={block.status === "open" ? "Fixas que ainda entram na fatura" : `Fixas no ${cardName}`}
          items={lines(block.cardBills)}
          emptyText="—"
          skippable
        />
      ) : null}
      <PlanQuotaSection block={block} />
      {installments.length > 0 ? <PlanSection sign="−" title={`Parcelas no ${cardName}`} items={installments} /> : null}
      {otherCards.length > 0 || otherCardsPaid.length > 0 ? (
        <OtherCardsSection invoices={otherCards} paid={otherCardsPaid} paySection={pay("otherCards")} />
      ) : null}
      <PlanSection sign="−" title="Fixas no boleto" items={lines(block.fixedBills)} emptyText="—" paySection={pay("fixed")} />
      <PlanSection sign="−" title="Gastos avulsos" items={oneOffBills} emptyText="—" paySection={pay("oneOff")} />

      <View style={{ marginTop: 10, borderRadius: radius.control, padding: 12, backgroundColor: isPositive ? palette.incomeSoft : palette.dangerSoft }}>
        <Text style={{ fontSize: 12, fontWeight: "700", color: isPositive ? palette.income : palette.danger }}>
          {resultLabel}
        </Text>
        <Text style={{ fontSize: 24, fontWeight: "800", color: isPositive ? palette.income : palette.danger }}>{money(result)}</Text>
        <Text style={{ fontSize: 12, color: palette.muted, marginTop: 2 }}>
          {!isPositive
            ? `Faltam ${money(-result)} para pagar tudo até ${formatShortDate(block.windowEnd)}.`
            : isClosed
              ? "Entra como sobra na fatura aberta, onde a mesada vira gasto avulso."
              : `${money(perDay)} por dia nos ${days} ${days === 1 ? "dia" : "dias"} de compra até o fechamento.`}
        </Text>
        {isPositive && !isClosed && spentToday > 0 && days > 0 ? (
          <Text style={{ fontSize: 12, color: palette.muted, marginTop: 2 }}>
            {planBaseMath(result, spentToday, days, currency.symbol)}
          </Text>
        ) : null}
      </View>
      {(block.vouchers ?? []).length > 0 ? (
        <View style={{ marginTop: 10, paddingTop: 10, borderTopWidth: 1, borderTopColor: palette.rule }}>
          <VoucherLines vouchers={block.vouchers} />
        </View>
      ) : null}
      {footer}

      {!isClosed && block.goalStart && block.lastPurchaseDate && days > 0 ? (
        <DailyGoalForm
          available={result}
          spentToday={spentToday}
          days={days}
          startDate={block.goalStart}
          endDate={block.lastPurchaseDate}
          today={today}
          onApplied={onGoalApplied}
        />
      ) : null}
    </Block>
  );
}
