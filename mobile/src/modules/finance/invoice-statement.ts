import { formatDateBR, parseISODate, toISODate } from "../../lib/date";
import { formatMoney, toNumber } from "../../lib/money";
import { groupInvoiceByDay } from "./invoice-days";
import { invoiceMonthLabel, type InvoiceCard } from "./invoice-label";

/**
 * The printable statement of one invoice: every text and number of the PDF,
 * already formatted in pt-BR. Kept apart from the PDF drawing so the content
 * (and the totals that must match the screen) can be tested without a browser.
 */

export type StatementEntry = {
  id?: string | null;
  amount?: string | null;
  date?: string | null;
  note?: string | null;
  type?: string | null;
  source?: string | null;
  installmentNumber?: number | null;
  installmentCount?: number | null;
  subcategory?: { name?: string | null; category?: { name?: string | null } | null } | null;
  createdBy?: { email?: string | null } | null;
};

export type StatementQuota = {
  quotaId?: string | null;
  name?: string | null;
  planned?: string | null;
  spent?: string | null;
  remaining?: string | null;
  excess?: string | null;
};

export type StatementInvoice = {
  month?: string | null;
  startDate?: string | null;
  closingDate?: string | null;
  dueDate?: string | null;
  total?: string | null;
  paid?: string | null;
  remaining?: string | null;
  status?: string | null;
  quotas?: (StatementQuota | null)[] | null;
};

export type StatementInput = {
  invoice: StatementInvoice;
  card: (InvoiceCard & { name?: string | null }) | null | undefined;
  /** Every entry of the invoice (the header describes the whole invoice). */
  invoiceEntries: StatementEntry[];
  /** Entries to list: all of the invoice, or only the filtered ones. */
  entries: StatementEntry[];
  /** "Mercado, Farmácia" when the export is filtered; null for the full invoice. */
  filterLabel: string | null;
  symbol: string;
  generatedAt: Date;
};

export type StatementRow = {
  date: string;
  description: string;
  category: string;
  installment: string;
  who: string;
  amount: string;
};

export type StatementDay = { label: string; rows: StatementRow[]; subtotal: string };

export type Statement = {
  title: string;
  cardName: string;
  /** Label/value pairs under the title (period, due date, status, totals...). */
  facts: { label: string; value: string }[];
  filterLabel: string | null;
  quotas: { name: string; planned: string; spent: string; remaining: string }[];
  days: StatementDay[];
  /** "Lançamentos (59)", or "(21 de 59)" when filtered. */
  entriesTitle: string;
  totalLabel: string;
  total: string;
  generatedAt: string;
  fileName: string;
};

const STATUS_LABEL: Record<string, string> = {
  upcoming: "Futura",
  open: "Aberta",
  empty: "Sem compras",
  closed: "Fechada",
  partial: "Paga em parte",
  paid: "Paga",
  overdue: "Vencida",
};

const WEEKDAYS = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"];

/** What an entry adds to the invoice: purchases add, refunds (income on the card) subtract. */
export function signedInvoiceAmount(entry: StatementEntry): number {
  const amount = toNumber(entry.amount);
  return entry.type === "income" ? -amount : amount;
}

function shortDate(iso: string | null | undefined): string {
  return iso ? formatDateBR(iso).slice(0, 5) : "—";
}

function dayBefore(iso: string): string {
  const d = parseISODate(iso);
  d.setDate(d.getDate() - 1);
  return toISODate(d);
}

function categoryText(entry: StatementEntry): string {
  const sub = entry.subcategory?.name?.trim();
  const cat = entry.subcategory?.category?.name?.trim();
  if (!sub) return cat ?? "";
  return cat ? `${cat} › ${sub}` : sub;
}

function description(entry: StatementEntry): string {
  if (entry.source === "invoice_adjustment") return "Ajuste da fatura";
  const note = entry.note?.trim();
  if (entry.type === "income") return note ? `Estorno · ${note}` : "Estorno";
  return note || entry.subcategory?.name?.trim() || "Compra";
}

function who(entry: StatementEntry): string {
  return entry.createdBy?.email?.split("@")[0] ?? "";
}

function slug(text: string): string {
  return text
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "");
}

export function buildInvoiceStatement({ invoice, card, invoiceEntries, entries, filterLabel, symbol, generatedAt }: StatementInput): Statement {
  const money = (n: number | string | null | undefined) => formatMoney(n, symbol);
  const isFiltered = filterLabel !== null;
  const monthLabel = invoiceMonthLabel(invoice.month, card);
  const cardName = card?.name?.trim() || "Cartão";

  const facts: Statement["facts"] = [];
  if (invoice.startDate && invoice.closingDate) {
    facts.push({ label: "Compras", value: `${shortDate(invoice.startDate)} a ${shortDate(dayBefore(invoice.closingDate))}` });
  }
  facts.push({ label: "Vencimento", value: invoice.dueDate ? formatDateBR(invoice.dueDate) : "—" });
  facts.push({ label: "Situação", value: STATUS_LABEL[invoice.status ?? ""] ?? "—" });
  facts.push({ label: "Total da fatura", value: money(invoice.total) });

  if (toNumber(invoice.paid) > 0) {
    facts.push({ label: "Pago", value: money(invoice.paid) });
    facts.push({ label: "Falta pagar", value: money(invoice.remaining) });
  }
  // The header describes the whole invoice, whatever the filter.
  const adjustment = invoiceEntries
    .filter((e) => e.source === "invoice_adjustment")
    .reduce((sum, e) => sum + signedInvoiceAmount(e), 0);
  if (Math.abs(adjustment) > 0.004) facts.push({ label: "Ajustes", value: formatMoney(adjustment, symbol, { sign: "always" }) });

  const quotas = (invoice.quotas ?? [])
    .filter((q): q is StatementQuota => !!q?.quotaId)
    .map((q) => ({
      name: q.name ?? "",
      planned: money(q.planned),
      spent: money(q.spent),
      remaining: toNumber(q.excess) > 0 ? `passou ${money(q.excess)}` : money(q.remaining),
    }));

  // Oldest day first, like a printed bank statement; the screen lists newest first.
  const days = groupInvoiceByDay(entries, invoice.startDate ?? `${invoice.month}-01`)
    .reverse()
    .map((day) => ({
      label: `${WEEKDAYS[parseISODate(day.date).getDay()]}, ${shortDate(day.date)}`,
      subtotal: money(day.total),
      rows: day.entries.map((e) => ({
        date: shortDate(e.date ?? day.date),
        description: description(e),
        category: categoryText(e),
        installment: e.installmentCount ? `${e.installmentNumber}/${e.installmentCount}` : "",
        who: who(e),
        amount: money(signedInvoiceAmount(e)),
      })),
    }));

  const entriesTotal = entries.reduce((sum, e) => sum + signedInvoiceAmount(e), 0);
  const generatedDate = toISODate(generatedAt);
  const time = `${String(generatedAt.getHours()).padStart(2, "0")}:${String(generatedAt.getMinutes()).padStart(2, "0")}`;

  return {
    title: `Fatura de ${monthLabel}`,
    cardName,
    facts,
    filterLabel,
    quotas,
    days,
    entriesTitle: isFiltered ? `Lançamentos (${entries.length} de ${invoiceEntries.length})` : `Lançamentos (${entries.length})`,
    // The full export closes on the invoice's own total, the number on the screen.
    totalLabel: isFiltered ? "Total do filtro" : "Total da fatura",
    total: isFiltered ? money(entriesTotal) : money(invoice.total),
    generatedAt: `${formatDateBR(generatedDate)} às ${time}`,
    fileName: `fatura-${slug(cardName)}-${slug(monthLabel)}${isFiltered ? "-filtrada" : ""}.pdf`,
  };
}
