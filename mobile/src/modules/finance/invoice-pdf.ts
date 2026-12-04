import { jsPDF } from "jspdf";
import { autoTable, type RowInput } from "jspdf-autotable";
import type { Statement } from "./invoice-statement";

/**
 * Draws an invoice statement as an A4 portrait PDF in black and gray, so it
 * prints well on any printer. Loaded on demand (dynamic import): jsPDF is only
 * downloaded when someone exports.
 */

const MARGIN = 14;
const INK: [number, number, number] = [20, 20, 20];
const MUTED: [number, number, number] = [100, 100, 100];
const RULE: [number, number, number] = [170, 170, 170];
const SHADE: [number, number, number] = [235, 235, 235];

type DocWithTable = jsPDF & { lastAutoTable?: { finalY: number } };

function afterTable(doc: DocWithTable, gap: number): number {
  return (doc.lastAutoTable?.finalY ?? MARGIN) + gap;
}

function heading(doc: jsPDF, text: string, y: number): number {
  const pageHeight = doc.internal.pageSize.getHeight();
  // Keep a heading with at least a few rows of its table.
  if (y > pageHeight - 40) {
    doc.addPage();
    y = MARGIN;
  }
  doc.setFont("helvetica", "bold");
  doc.setFontSize(11);
  doc.setTextColor(...INK);
  doc.text(text, MARGIN, y);
  return y + 2;
}

export function renderInvoicePdf(statement: Statement): Blob {
  const doc: DocWithTable = new jsPDF({ orientation: "portrait", unit: "mm", format: "a4" });
  const pageWidth = doc.internal.pageSize.getWidth();
  const pageHeight = doc.internal.pageSize.getHeight();
  doc.setProperties({ title: `${statement.title} · ${statement.cardName}`, creator: "Planfin" });

  // Header: card, invoice name, and the facts of the invoice.
  doc.setFont("helvetica", "normal");
  doc.setFontSize(9);
  doc.setTextColor(...MUTED);
  doc.text("PLANFIN · EXTRATO DE CARTÃO", MARGIN, MARGIN + 2);
  doc.setFont("helvetica", "bold");
  doc.setFontSize(18);
  doc.setTextColor(...INK);
  doc.text(statement.title, MARGIN, MARGIN + 11);
  doc.setFont("helvetica", "normal");
  doc.setFontSize(12);
  doc.text(statement.cardName, MARGIN, MARGIN + 18);
  doc.setDrawColor(...INK);
  doc.setLineWidth(0.5);
  doc.line(MARGIN, MARGIN + 22, pageWidth - MARGIN, MARGIN + 22);

  const factRows: RowInput[] = [];
  for (let i = 0; i < statement.facts.length; i += 2) {
    const left = statement.facts[i];
    const right = statement.facts[i + 1];
    factRows.push([left.label, left.value, right?.label ?? "", right?.value ?? ""]);
  }
  autoTable(doc, {
    startY: MARGIN + 25,
    body: factRows,
    theme: "plain",
    margin: { left: MARGIN, right: MARGIN },
    styles: { font: "helvetica", fontSize: 10, textColor: INK, cellPadding: { top: 1, bottom: 1, left: 0, right: 2 } },
    columnStyles: {
      0: { textColor: MUTED, cellWidth: 32 },
      1: { fontStyle: "bold", cellWidth: 59 },
      2: { textColor: MUTED, cellWidth: 32 },
      3: { fontStyle: "bold" },
    },
  });
  let y = afterTable(doc, 4);

  if (statement.filterLabel) {
    doc.setFillColor(...SHADE);
    doc.rect(MARGIN, y - 1, pageWidth - 2 * MARGIN, 12, "F");
    doc.setFont("helvetica", "bold");
    doc.setFontSize(10);
    doc.setTextColor(...INK);
    const filterText = doc.splitTextToSize(`Filtro: ${statement.filterLabel}`, pageWidth - 2 * MARGIN - 4) as string[];
    doc.text(filterText[0] ?? "", MARGIN + 2, y + 3.5);
    doc.setFont("helvetica", "normal");
    doc.setFontSize(8.5);
    doc.text("Lista só os lançamentos do filtro. O total da fatura acima é o da fatura inteira.", MARGIN + 2, y + 8.5);
    y += 17;
  }

  if (statement.quotas.length > 0) {
    y = heading(doc, "Cotas desta fatura", y + 2);
    autoTable(doc, {
      startY: y,
      head: [["Cota", ...["Valor", "Gasto", "Resta"].map((title) => ({ content: title, styles: { halign: "right" as const } }))]],
      body: statement.quotas.map((q) => [q.name, q.planned, q.spent, q.remaining]),
      theme: "grid",
      margin: { left: MARGIN, right: MARGIN },
      styles: { font: "helvetica", fontSize: 9, textColor: INK, lineColor: RULE, lineWidth: 0.2, cellPadding: 1.6 },
      headStyles: { fillColor: SHADE, textColor: INK, fontStyle: "bold" },
      columnStyles: { 1: { halign: "right" }, 2: { halign: "right" }, 3: { halign: "right" } },
    });
    y = afterTable(doc, 8);
  }

  y = heading(doc, statement.entriesTitle, y + 2);
  const body: RowInput[] = [];
  for (const day of statement.days) {
    body.push([
      {
        content: day.label,
        colSpan: 6,
        styles: { fontStyle: "bold", fillColor: SHADE },
      },
    ]);
    for (const row of day.rows) {
      body.push([row.date, row.description, row.category, row.installment, row.who, row.amount]);
    }
    body.push([
      { content: "Subtotal do dia", colSpan: 5, styles: { halign: "right", textColor: MUTED, fontStyle: "italic" } },
      { content: day.subtotal, styles: { halign: "right", fontStyle: "bold" } },
    ]);
  }
  if (body.length === 0) {
    body.push([{ content: "Nenhum lançamento.", colSpan: 6, styles: { halign: "center", textColor: MUTED } }]);
  }
  autoTable(doc, {
    startY: y,
    head: [["Data", "Descrição", "Categoria", "Parc.", "Quem", { content: "Valor", styles: { halign: "right" } }]],
    body,
    foot: [
      [
        { content: statement.totalLabel, colSpan: 5, styles: { halign: "right" } },
        { content: statement.total, styles: { halign: "right" } },
      ],
    ],
    showFoot: "lastPage",
    showHead: "everyPage",
    theme: "plain",
    margin: { left: MARGIN, right: MARGIN, bottom: 18 },
    styles: { font: "helvetica", fontSize: 8.5, textColor: INK, cellPadding: 1.4, overflow: "linebreak", valign: "top" },
    headStyles: { fontStyle: "bold", lineColor: INK, lineWidth: { bottom: 0.4 } },
    footStyles: { fontStyle: "bold", fontSize: 10.5, lineColor: INK, lineWidth: { top: 0.5 } },
    bodyStyles: { lineColor: RULE, lineWidth: { bottom: 0.1 } },
    columnStyles: {
      0: { cellWidth: 12 },
      1: { cellWidth: 52 },
      2: { cellWidth: 50 },
      3: { cellWidth: 12, halign: "center" },
      4: { cellWidth: whoColumnWidth(pageWidth) },
      5: { halign: "right" },
    },
  });

  // Footer on every page: when it was generated and the page count.
  const pages = doc.getNumberOfPages();
  for (let page = 1; page <= pages; page += 1) {
    doc.setPage(page);
    doc.setDrawColor(...RULE);
    doc.setLineWidth(0.2);
    doc.line(MARGIN, pageHeight - 12, pageWidth - MARGIN, pageHeight - 12);
    doc.setFont("helvetica", "normal");
    doc.setFontSize(8);
    doc.setTextColor(...MUTED);
    doc.text(`Gerado em ${statement.generatedAt} pelo Planfin · ${statement.title} · ${statement.cardName}`, MARGIN, pageHeight - 8);
    doc.text(`Página ${page} de ${pages}`, pageWidth - MARGIN, pageHeight - 8, { align: "right" });
  }

  return doc.output("blob");
}

/** Width left for "Quem" after the fixed columns and a value column wide enough for "R$ 12.345,67". */
function whoColumnWidth(pageWidth: number): number {
  const fixed = 12 + 52 + 50 + 12;
  const value = 26;
  return Math.max(16, pageWidth - 2 * MARGIN - fixed - value);
}

/** Saves the PDF: a download on desktop and on Android (Chrome keeps it in Downloads, ready to print). */
export function downloadPdf(blob: Blob, fileName: string): void {
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = fileName;
  link.rel = "noopener";
  document.body.appendChild(link);
  link.click();
  link.remove();
  // Give the browser time to start the download before freeing the file.
  setTimeout(() => URL.revokeObjectURL(url), 60_000);
}
