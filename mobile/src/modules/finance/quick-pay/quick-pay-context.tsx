import { createContext, useContext, useMemo, useState, type ReactNode } from "react";
import type { PaidEntry } from "./types";

type QuickPayContextValue = {
  paid: PaidEntry[];
  add: (entry: PaidEntry) => void;
  remove: (key: string) => void;
};

const QuickPayContext = createContext<QuickPayContextValue | null>(null);

/**
 * Payments made from the plan while the screen is open. The paid line leaves
 * its list once the plan refetches; it is kept here so it can be undone.
 */
export function QuickPayProvider({ children }: { children: ReactNode }) {
  const [paid, setPaid] = useState<PaidEntry[]>([]);
  const value = useMemo<QuickPayContextValue>(
    () => ({
      paid,
      add: (entry) => setPaid((current) => [...current.filter((e) => e.key !== entry.key), entry]),
      remove: (key) => setPaid((current) => current.filter((e) => e.key !== key)),
    }),
    [paid],
  );
  return <QuickPayContext.Provider value={value}>{children}</QuickPayContext.Provider>;
}

/** Payments made from the plan; null outside a QuickPayProvider (no quick pay there). */
export function useQuickPayContext(): QuickPayContextValue | null {
  return useContext(QuickPayContext);
}
