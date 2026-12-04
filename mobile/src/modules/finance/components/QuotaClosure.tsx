import { useState } from "react";
import { Pressable, StyleSheet, View } from "react-native";
import { AppText } from "../../../components/ui/AppText";
import { Button } from "../../../components/ui/Button";
import { Sheet } from "../../../components/ui/Sheet";
import { useCurrency } from "../../../context/CurrencyContext";
import { useCloseQuotaMutation, useReopenQuotaMutation } from "../../../graphql/__generated__/hooks";
import { formatMoney } from "../../../lib/money";
import { MONEY_QUERIES } from "../../../lib/money-queries";
import { layout, palette, radius, space } from "../../../theme";
import { toNumber } from "../format";

/** A quota in one invoice (card) or month, as the lists show it. */
export type QuotaClosureTarget = {
  quotaId: string;
  name: string;
  /** "YYYY-MM": the invoice month (card) or calendar month. */
  month: string;
  /** "fatura de Dez/2026", "fatura atual"...: names where the quota is closed. */
  periodLabel: string;
  planned: number;
  spent: number;
  isClosed: boolean;
  /** Closed: what closing it stopped reserving. */
  leftOver: number;
};

/** Plain numbers of a quota status from the API ("150.00" strings). */
export function quotaTarget(
  q: {
    quotaId?: string | null;
    name?: string | null;
    label?: string | null;
    month?: string | null;
    planned?: string | null;
    spent?: string | null;
    closed?: boolean | null;
    leftOver?: string | null;
  },
  month: string,
  periodLabel: string,
): QuotaClosureTarget {
  return {
    quotaId: q.quotaId ?? "",
    name: q.name ?? q.label ?? "",
    month: q.month ?? month,
    periodLabel,
    planned: toNumber(q.planned),
    spent: toNumber(q.spent),
    isClosed: !!q.closed,
    leftOver: toNumber(q.leftOver),
  };
}

/** What is left of an open quota: the part closing it would stop reserving. */
export const leftToFree = (t: QuotaClosureTarget) => Math.max(t.planned - t.spent, 0);

/** "Fechada · sobrou R$ 90,00" for a closed quota. */
export function closedQuotaText(leftOver: number, symbol: string) {
  return `Fechada · sobrou ${formatMoney(leftOver, symbol)}`;
}

/**
 * Close or reopen a quota for one invoice: the link shown on each quota row and the sheet
 * that confirms it with the math. Render `sheet` once in the screen, call `ask` from a row.
 */
export function useQuotaClosure() {
  const [target, setTarget] = useState<QuotaClosureTarget | null>(null);
  return {
    ask: setTarget,
    sheet: <QuotaClosureSheet target={target} onClose={() => setTarget(null)} />,
  };
}

/** The row action: "Fechar cota desta fatura" while something is left, "Reabrir cota" once closed. */
export function QuotaClosureLink({ target, onPress }: { target: QuotaClosureTarget; onPress: () => void }) {
  if (!target.isClosed && leftToFree(target) <= 0) return null;
  return (
    <Pressable accessibilityRole="button" onPress={onPress} hitSlop={8} style={styles.link}>
      <AppText variant="caption" tone={target.isClosed ? "muted" : "accent"} style={styles.linkText}>
        {target.isClosed ? "Reabrir cota" : "Fechar cota desta fatura"}
      </AppText>
    </Pressable>
  );
}

function QuotaClosureSheet({ target, onClose }: { target: QuotaClosureTarget | null; onClose: () => void }) {
  const { currency } = useCurrency();
  const fmt = (n: number) => formatMoney(n, currency.symbol);
  const [closeQuota, closing] = useCloseQuotaMutation({ refetchQueries: [...MONEY_QUERIES, "QuotaStatus", "QuotasFor"] });
  const [reopenQuota, reopening] = useReopenQuotaMutation({ refetchQueries: [...MONEY_QUERIES, "QuotaStatus", "QuotasFor"] });
  if (!target) return null;

  const isClosed = target.isClosed;
  const freed = isClosed ? target.leftOver : leftToFree(target);
  const variables = { quotaId: target.quotaId, month: target.month };
  const submit = async () => {
    const result = isClosed ? await reopenQuota({ variables }) : await closeQuota({ variables });
    if (!result.errors) onClose();
  };

  return (
    <Sheet isOpen onClose={onClose} title={isClosed ? "Reabrir cota" : "Fechar cota desta fatura"} size="fit">
      <View style={styles.body}>
        <AppText variant="baseStrong">
          {target.name} · {target.periodLabel}
        </AppText>
        <View style={styles.math}>
          <AppText variant="base" isTabular>
            Gasto {fmt(target.spent)} de {fmt(target.planned)} ·{" "}
            <AppText variant="baseStrong" tone={isClosed ? "ink" : "income"} isTabular>
              {isClosed ? `${fmt(freed)} volta a ser reservada` : `sobra ${fmt(freed)} deixa de ser reservada`}
            </AppText>
          </AppText>
        </View>
        <AppText variant="caption">
          {isClosed
            ? `A cota volta a valer ${fmt(target.planned)} nesta fatura e o que resta dela sai do livre até o fechamento.`
            : `Os ${fmt(freed)} ficam livres até o fechamento. Se outra compra entrar nesta cota, ela conta como gasto normal e sai do limite do dia. Vale só para esta fatura: nas próximas a cota segue normal.`}
        </AppText>
        <View style={styles.actions}>
          <Button
            label={isClosed ? "Reabrir cota" : "Fechar cota"}
            onPress={submit}
            isLoading={closing.loading || reopening.loading}
          />
          <Button label="Cancelar" variant="secondary" onPress={onClose} />
        </View>
      </View>
    </Sheet>
  );
}

const styles = StyleSheet.create({
  body: {
    paddingHorizontal: layout.gutter,
    paddingBottom: space.lg,
    gap: space.md,
  },
  math: {
    padding: space.md,
    borderRadius: radius.control,
    backgroundColor: palette.paper,
    gap: space.xs,
  },
  actions: {
    gap: space.sm,
    marginTop: space.xs,
  },
  link: {
    alignSelf: "flex-start",
    paddingVertical: 2,
  },
  linkText: {
    fontWeight: "700",
  },
});
