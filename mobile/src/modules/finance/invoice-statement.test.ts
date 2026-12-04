import { test } from "node:test";
import assert from "node:assert/strict";
import { buildInvoiceStatement, signedInvoiceAmount, type StatementEntry } from "./invoice-statement";
import { FAKE_CARD, FAKE_ENTRIES, FAKE_INVOICE } from "./invoice-statement.fixture";

const generatedAt = new Date(2026, 11, 4, 14, 32);

function build(entries: StatementEntry[] = FAKE_ENTRIES, filterLabel: string | null = null) {
  return buildInvoiceStatement({
    invoice: FAKE_INVOICE,
    card: FAKE_CARD,
    invoiceEntries: FAKE_ENTRIES,
    entries,
    filterLabel,
    symbol: "R$",
    generatedAt,
  });
}

/** "R$ 1.234,56" / "-R$ 45,00" → number */
function parseBRL(text: string): number {
  const negative = text.startsWith("-");
  const n = Number(text.replace(/[^\d,]/g, "").replace(",", "."));
  return negative ? -n : n;
}

function fact(statement: ReturnType<typeof build>, label: string) {
  return statement.facts.find((f) => f.label === label)?.value;
}

test("the header names the invoice by its due month and shows period, due date, status and totals", () => {
  const s = build();
  assert.equal(s.title, "Fatura de Dez/2026");
  assert.equal(s.cardName, "Cartão Azul");
  assert.equal(fact(s, "Compras"), "05/11 a 04/12");
  assert.equal(fact(s, "Vencimento"), "15/12/2026");
  assert.equal(fact(s, "Situação"), "Fechada");
  assert.equal(fact(s, "Pago"), "R$ 500,00");
  assert.equal(fact(s, "Ajustes"), "+R$ 10,00");
  assert.equal(s.generatedAt, "04/12/2026 às 14:32");
  assert.equal(s.fileName, "fatura-cartao-azul-dez-2026.pdf");
});

test("the full export closes on the invoice total, and the day subtotals add up to it", () => {
  const s = build();
  assert.equal(s.totalLabel, "Total da fatura");
  assert.equal(s.total, "R$ 8.697,78");
  assert.equal(fact(s, "Total da fatura"), s.total);
  const daysSum = s.days.reduce((sum, d) => sum + parseBRL(d.subtotal), 0);
  assert.equal(daysSum.toFixed(2), "8697.78");
  assert.equal(s.entriesTitle, `Lançamentos (${FAKE_ENTRIES.length})`);
});

test("days run oldest first and rows carry category, installment, who and signed amount", () => {
  const s = build();
  assert.equal(s.days[0].label, "qui, 05/11");
  assert.equal(s.days[s.days.length - 1].label, "sex, 04/12");
  const rows = s.days.flatMap((d) => d.rows);
  const fridge = rows.find((r) => r.description === "Geladeira");
  assert.deepEqual(fridge, {
    date: "08/11",
    description: "Geladeira",
    category: "Alimentação › Mercado",
    installment: "3/10",
    who: "ana",
    amount: "R$ 1.234,56",
  });
  assert.equal(rows.find((r) => r.description === "Estorno · Devolução")?.amount, "-R$ 45,00");
  assert.equal(rows.find((r) => r.description === "Ajuste da fatura")?.category, "");
});

test("a filtered export lists only the filter, says so and totals only what it lists", () => {
  const picked = FAKE_ENTRIES.filter((e) => e.subcategory?.category?.name === "Alimentação");
  const s = build(picked, "Alimentação");
  assert.equal(s.filterLabel, "Alimentação");
  assert.equal(s.entriesTitle, `Lançamentos (${picked.length} de ${FAKE_ENTRIES.length})`);
  assert.equal(s.totalLabel, "Total do filtro");
  const expected = picked.reduce((sum, e) => sum + signedInvoiceAmount(e), 0);
  assert.equal(parseBRL(s.total).toFixed(2), expected.toFixed(2));
  // The header still describes the whole invoice.
  assert.equal(fact(s, "Total da fatura"), "R$ 8.697,78");
  assert.equal(fact(s, "Ajustes"), "+R$ 10,00");
  assert.equal(s.fileName, "fatura-cartao-azul-dez-2026-filtrada.pdf");
});

test("an exceeded quota shows how much it passed", () => {
  const s = build();
  assert.deepEqual(s.quotas[1], { name: "Restaurante", planned: "R$ 400,00", spent: "R$ 452,10", remaining: "passou R$ 52,10" });
});
