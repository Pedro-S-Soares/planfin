import type { StatementEntry, StatementInvoice } from "./invoice-statement";

/** Fake invoice (no real data) for tests and the sample PDF. */
export const FAKE_CARD = { name: "Cartão Azul", closingDay: 5, dueDay: 15 };

const people = ["ana@example.com", "bruno@example.com"];
const cats: [string, string][] = [
  ["Alimentação", "Mercado"],
  ["Alimentação", "Restaurante"],
  ["Transporte", "Combustível"],
  ["Casa", "Manutenção"],
  ["Saúde", "Farmácia"],
  ["Lazer", "Streaming"],
];
const notes = ["Supermercado Bom Preço", "Padaria da esquina", "Posto Central", "Loja de ferragens", "Drogaria Vida", "Assinatura de vídeo", ""];

function entry(i: number, date: string, amount: string, extra: Partial<StatementEntry> = {}): StatementEntry {
  const [category, sub] = cats[i % cats.length];
  return {
    id: String(i),
    amount,
    date,
    note: notes[i % notes.length],
    type: "expense",
    source: null,
    subcategory: { name: sub, category: { name: category } },
    createdBy: { email: people[i % 2] },
    ...extra,
  };
}

export const FAKE_ENTRIES: StatementEntry[] = (() => {
  const list: StatementEntry[] = [];
  let i = 0;
  for (let day = 5; day <= 30; day += 1) {
    const count = (day % 3) + 1;
    for (let k = 0; k < count; k += 1) {
      i += 1;
      const cents = ((i * 7919) % 25000) + 990;
      list.push(entry(i, `2026-11-${String(day).padStart(2, "0")}`, (cents / 100).toFixed(2)));
    }
  }
  for (let day = 1; day <= 4; day += 1) {
    i += 1;
    list.push(entry(i, `2026-12-0${day}`, "89.90"));
  }
  list.push(entry(900, "2026-11-08", "1234.56", { note: "Geladeira", installmentNumber: 3, installmentCount: 10 }));
  list.push(entry(901, "2026-11-12", "45.00", { type: "income", note: "Devolução" }));
  list.push(entry(902, "2026-12-04", "10.00", { source: "invoice_adjustment", subcategory: null, note: null }));
  return list;
})();

const total = FAKE_ENTRIES.reduce((s, e) => s + (e.type === "income" ? -1 : 1) * Number(e.amount), 0).toFixed(2);

export const FAKE_INVOICE: StatementInvoice = {
  month: "2026-12",
  startDate: "2026-11-05",
  closingDate: "2026-12-05",
  dueDate: "2026-12-15",
  total,
  paid: "500.00",
  remaining: (Number(total) - 500).toFixed(2),
  status: "closed",
  quotas: [
    { quotaId: "q1", name: "Mercado", planned: "1500.00", spent: "1320.40", remaining: "179.60", excess: "0" },
    { quotaId: "q2", name: "Restaurante", planned: "400.00", spent: "452.10", remaining: "0", excess: "52.10" },
  ],
};
