import { formatMoney } from "../../lib/money";

/** What the days of an open invoice really have to spend: the plan's result plus today's purchases already taken out of it. */
export interface PlanBase {
  /** result + spentToday. */
  base: number;
  /** base ÷ days; null when there are no days or nothing is free. */
  perDay: number | null;
  /** Today's daily-budget purchases already inside the result (0 when today is not a goal day). */
  spentToday: number;
}

/**
 * The plan's per-day figure counts today as one of the days (22 days = today to the eve of the
 * closing), but the result already had today's purchases subtracted (they are on the invoice "até
 * agora"). Dividing the result alone would charge them twice: once in the result, once in today's
 * goal. So today's purchases go back into the base: (livre + já gasto hoje) ÷ dias.
 */
export function planBase(result: number, spentToday: number, days: number | null | undefined): PlanBase {
  const spent = Math.max(0, spentToday);
  const base = result + spent;
  return { base, perDay: days && days > 0 && base > 0 ? base / days : null, spentToday: spent };
}

/** "R$ 2.711,34 livre + R$ 100,74 já gastos hoje = R$ 2.812,08 ÷ 22 dias"; just the division when nothing was spent today. */
export function planBaseMath(result: number, spentToday: number, days: number, symbol: string): string {
  const { base, spentToday: spent } = planBase(result, spentToday, days);
  const unit = `${days} ${days === 1 ? "dia" : "dias"}`;
  if (spent <= 0) return `${formatMoney(result, symbol)} livre ÷ ${unit}`;
  return `${formatMoney(result, symbol)} livre + ${formatMoney(spent, symbol)} já gastos hoje = ${formatMoney(base, symbol)} ÷ ${unit}`;
}
