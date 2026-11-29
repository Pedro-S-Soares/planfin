import { useEffect } from "react";
import { useForm, Controller } from "react-hook-form";
import { yupResolver } from "@hookform/resolvers/yup";
import * as yup from "yup";
import {
  useCategoriesQuery,
  useUpdateExpenseMutation,
  useDeleteExpenseMutation,
} from "../../../graphql/__generated__/hooks";
import { usePeriod } from "../../../context/PeriodContext";
import { DatePickerField } from "../../../components/DatePickerField";
import { CurrencyInput } from "../../../components/CurrencyInput";
import { Button } from "../../../components/ui/Button";
import { displayToAPI, formatCents } from "../../../lib/currency";
import { AccountPicker } from "../../finance/components/AccountPicker";
import { InstallmentsSection } from "../../finance/components/InstallmentsSection";
import { useFinancialAccounts } from "../../finance/use-financial-accounts";
import { toast } from "../../../lib/toast";
import { ENTRY_REFETCH_QUERIES } from "../../../lib/money-queries";
import {
  CategoryField,
  DeleteEntryButton,
  ExtraToggle,
  FieldLabel,
  MoreOptions,
  NoteField,
  EntryFormLayout,
} from "../components/entry-form-parts";
import type { EntryEditParams } from "../entry-types";
import { QuotaField } from "../components/QuotaField";

const schema = yup.object({
  amount: yup
    .string()
    .required("Valor é obrigatório")
    .test("not-zero", "Informe um valor maior que zero", (v) => !!v && v !== "0,00"),
  date: yup.string().required("Data é obrigatória"),
  isExtra: yup.boolean().default(false),
  note: yup.string().optional(),
  categoryId: yup.string().optional(),
  subcategoryId: yup.string().optional(),
  accountId: yup.string().nullable().optional(),
  quotaId: yup.string().nullable().optional(),
});

function apiToDisplay(apiAmount: string): string {
  const cents = Math.round(parseFloat(apiAmount) * 100);
  return formatCents(cents);
}

interface EditExpenseFormProps {
  entry: EntryEditParams;
  /** Called once the entry is saved or deleted. */
  onDone: () => void;
}

/** The edit-expense form: the sheet opened over the history, the invoice and the tabs. */
export function EditExpenseForm({ entry, onDone }: EditExpenseFormProps) {
  const {
    id,
    amount,
    date,
    note,
    isExtra,
    subcategoryId,
    categoryId,
    accountId: initialAccountId,
    countsInBudget,
    installmentCount,
    quotaId: initialQuotaId,
  } = entry;
  const { accounts } = useFinancialAccounts();
  const isBudgetEntry = countsInBudget !== false;

  const { period, refetch } = usePeriod();
  const { data: catData } = useCategoriesQuery({ variables: { type: "expense" } });
  const categories = catData?.categories ?? [];

  const { control, handleSubmit, watch, setValue, getValues, setError, formState: { errors } } = useForm({
    resolver: yupResolver(schema),
    defaultValues: {
      amount: apiToDisplay(amount),
      date,
      isExtra: isExtra ?? false,
      note: note ?? "",
      categoryId: categoryId ?? "",
      subcategoryId: subcategoryId ?? "",
      accountId: initialAccountId ?? null,
      quotaId: initialQuotaId ?? null,
    },
  });

  // Callers like the history only know the subcategory: select its category once categories load,
  // so the subcategory chips show up already marked.
  const subcategoryCategoryId = categories.find((c) => c?.subcategories?.some((s) => s?.id === subcategoryId))?.id;
  useEffect(() => {
    if (subcategoryCategoryId && !getValues("categoryId")) setValue("categoryId", subcategoryCategoryId);
  }, [subcategoryCategoryId, getValues, setValue]);

  const selectedCategoryId = watch("categoryId");

  const [updateExpense, { loading: updating }] = useUpdateExpenseMutation({
    onCompleted: () => { refetch(); toast.success("Alteração salva"); onDone(); },
    onError: (error) => setError("root", { message: error.message }),
    refetchQueries: ENTRY_REFETCH_QUERIES,
  });

  const [deleteExpense, { loading: deleting }] = useDeleteExpenseMutation({
    onCompleted: () => { refetch(); toast.success("Gasto excluído"); onDone(); },
    onError: (error) => setError("root", { message: error.message }),
    refetchQueries: ENTRY_REFETCH_QUERIES,
  });

  const onSubmit = (values: yup.InferType<typeof schema>) => {
    updateExpense({
      variables: {
        id,
        amount: displayToAPI(values.amount),
        date: values.date,
        isExtra: values.isExtra ?? false,
        note: values.note || null,
        subcategoryId: values.subcategoryId || null,
        ...(values.accountId !== (initialAccountId ?? null) ? { accountId: values.accountId ?? null } : {}),
        ...((values.quotaId ?? null) !== (initialQuotaId ?? null) ? { quotaId: values.quotaId ?? null } : {}),
      },
    });
  };

  const isLoading = updating || deleting;

  return (
    <EntryFormLayout
      error={errors.root?.message}
      submit={<Button label="Salvar alterações" onPress={handleSubmit(onSubmit)} isLoading={isLoading} />}
    >
      <FieldLabel>Valor</FieldLabel>
      <Controller
        control={control}
        name="amount"
        render={({ field: { onChange, value } }) => (
          <CurrencyInput value={value} onChange={onChange} error={errors.amount?.message} autoFocus />
        )}
      />

      <CategoryField
        type="expense"
        categories={categories}
        categoryId={selectedCategoryId ?? ""}
        subcategoryId={watch("subcategoryId") ?? ""}
        onCategoryChange={(categoryIdValue) => {
          setValue("categoryId", categoryIdValue);
          setValue("subcategoryId", "");
        }}
        onSubcategoryChange={(subcategoryIdValue) => setValue("subcategoryId", subcategoryIdValue)}
      />

      <Controller
        control={control}
        name="accountId"
        render={({ field: { onChange, value } }) => (
          <AccountPicker label="Pago com" accounts={accounts} value={value ?? null} onChange={onChange} allowNone />
        )}
      />

      <FieldLabel>Data</FieldLabel>
      <Controller
        control={control}
        name="date"
        render={({ field: { onChange, value } }) => (
          <DatePickerField
            value={value}
            onChange={onChange}
            error={errors.date?.message}
            minDate={isBudgetEntry ? period?.startDate ?? undefined : undefined}
            maxDate={isBudgetEntry ? period?.endDate ?? undefined : undefined}
          />
        )}
      />

      {installmentCount ? null : (
        <QuotaField
          date={watch("date")}
          value={watch("quotaId") ?? null}
          onChange={(quotaIdValue) => setValue("quotaId", quotaIdValue)}
          ownAmount={initialQuotaId && watch("quotaId") === initialQuotaId ? parseFloat(amount) : 0}
        />
      )}

      <MoreOptions
        summary={installmentCount ? "Parcelas, gasto extra, nota" : "Gasto extra, nota"}
        isInitiallyOpen={Boolean(installmentCount || note || isExtra)}
      >
        {installmentCount ? <InstallmentsSection expenseId={id} onAnticipated={onDone} /> : null}

        <Controller
          control={control}
          name="isExtra"
          render={({ field: { onChange, value } }) => (
            <ExtraToggle title="Gasto extra" value={value ?? false} onChange={onChange} />
          )}
        />

        <Controller
          control={control}
          name="note"
          render={({ field: { onChange, onBlur, value } }) => (
            <NoteField value={value ?? ""} onChange={onChange} onBlur={onBlur} placeholder="Ex: almoço com amigos" />
          )}
        />
      </MoreOptions>

      <DeleteEntryButton
        label={installmentCount ? "Excluir compra parcelada" : "Excluir gasto"}
        confirmTitle={installmentCount ? "Excluir compra parcelada?" : "Excluir este gasto?"}
        confirmMessage={
          installmentCount
            ? "Todas as parcelas desta compra serão apagadas, inclusive as de faturas futuras."
            : undefined
        }
        isDisabled={isLoading}
        onConfirm={() => deleteExpense({ variables: { id } })}
      />
    </EntryFormLayout>
  );
}
