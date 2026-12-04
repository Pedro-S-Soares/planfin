const MONTH_NAMES = [
  "janeiro",
  "fevereiro",
  "março",
  "abril",
  "maio",
  "junho",
  "julho",
  "agosto",
  "setembro",
  "outubro",
  "novembro",
  "dezembro",
];

/** "2026-11-05" → "novembro": the cycle is named by the month its purchases start. */
export function cycleMonthName(purchaseStart: string | null | undefined): string {
  if (!purchaseStart) return "";
  return MONTH_NAMES[Number(purchaseStart.slice(5, 7)) - 1] ?? "";
}
