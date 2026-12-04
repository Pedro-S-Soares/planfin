import { useState } from "react";
import { Platform, StyleSheet, View } from "react-native";
import { AppText } from "../../../components/ui/AppText";
import { Button } from "../../../components/ui/Button";
import { Icon } from "../../../components/ui/Icon";
import { Sheet } from "../../../components/ui/Sheet";
import { useCurrency } from "../../../context/CurrencyContext";
import { toast } from "../../../lib/toast";
import { layout, space } from "../../../theme";
import { buildInvoiceStatement, type StatementEntry, type StatementInput } from "../invoice-statement";

type ExportInvoicePdfProps = {
  invoice: StatementInput["invoice"];
  card: StatementInput["card"];
  allEntries: StatementEntry[];
  filteredEntries: StatementEntry[];
  /** Label of the active category filter; null when the screen shows everything. */
  filterLabel: string | null;
};

/**
 * "Exportar PDF": saves the invoice as an A4 statement, ready to print. With a
 * category filter on, asks whether to export only the filter or the whole invoice.
 * Web only (the app ships as a PWA); the PDF code loads on the first export.
 */
export function ExportInvoicePdf({ invoice, card, allEntries, filteredEntries, filterLabel }: ExportInvoicePdfProps) {
  const { currency } = useCurrency();
  const [isChoosing, setChoosing] = useState(false);
  const [isExporting, setExporting] = useState(false);

  if (Platform.OS !== "web") return null;

  const exportPdf = async (isFilteredExport: boolean) => {
    setChoosing(false);
    setExporting(true);
    try {
      const statement = buildInvoiceStatement({
        invoice,
        card,
        invoiceEntries: allEntries,
        entries: isFilteredExport ? filteredEntries : allEntries,
        filterLabel: isFilteredExport ? filterLabel : null,
        symbol: currency.symbol,
        generatedAt: new Date(),
      });
      const { renderInvoicePdf, downloadPdf } = await import("../invoice-pdf");
      downloadPdf(renderInvoicePdf(statement), statement.fileName);
      toast.success("PDF da fatura salvo nos downloads.");
    } catch {
      toast.error("Não foi possível gerar o PDF. Tente de novo.");
    } finally {
      setExporting(false);
    }
  };

  return (
    <>
      <Button
        label="Exportar PDF"
        size="sm"
        variant="secondary"
        isFullWidth={false}
        isLoading={isExporting}
        leading={<Icon name="printer-outline" size={18} tone="accent" />}
        accessibilityLabel="Exportar a fatura em PDF para imprimir"
        onPress={() => (filterLabel ? setChoosing(true) : exportPdf(false))}
        style={styles.button}
      />
      <Sheet isOpen={isChoosing} onClose={() => setChoosing(false)} title="Exportar PDF" size="fit">
        <View style={styles.choices}>
          <AppText variant="body" tone="muted">
            A lista está filtrada por {filterLabel}. O que vai no PDF?
          </AppText>
          <Button label={`Só o filtro (${filteredEntries.length} lançamentos)`} onPress={() => exportPdf(true)} />
          <Button
            label={`Fatura inteira (${allEntries.length} lançamentos)`}
            variant="secondary"
            onPress={() => exportPdf(false)}
          />
        </View>
      </Sheet>
    </>
  );
}

const styles = StyleSheet.create({
  button: {
    alignSelf: "flex-start",
    marginTop: space.md,
  },
  choices: {
    gap: space.md,
    paddingHorizontal: layout.gutter,
    paddingBottom: space.lg,
  },
});
