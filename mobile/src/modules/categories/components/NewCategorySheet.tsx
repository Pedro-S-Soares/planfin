import { useState } from "react";
import { StyleSheet, View } from "react-native";
import { Controller, useForm } from "react-hook-form";
import { yupResolver } from "@hookform/resolvers/yup";
import { AppText } from "../../../components/ui/AppText";
import { Button } from "../../../components/ui/Button";
import { FieldInput } from "../../../components/ui/FieldInput";
import { IconPicker } from "../../../components/ui/IconPicker";
import { IconPickerButton } from "../../../components/ui/IconPickerButton";
import { Sheet } from "../../../components/ui/Sheet";
import { toast } from "../../../lib/toast";
import { layout, space } from "../../../theme";
import { findByName, type CategoryType, type CreateRequest, type PickerCategory } from "../category-picker";
import { useCategoryCreator, type CreatedSelection } from "../use-category-creator";
import { newCategorySchema, type NewCategoryValues } from "./new-category-schema";

interface NewCategorySheetProps {
  /** What to create; null = closed. */
  request: CreateRequest | null;
  type: CategoryType;
  /** The categories the form already shows, to warn about a name that exists. */
  categories: readonly PickerCategory[];
  onClose: () => void;
  onCreated: (selection: CreatedSelection) => void;
}

/**
 * Creates a category or subcategory over the entry form, which stays mounted underneath
 * with everything typed. On save the new item is selected in the form.
 */
export function NewCategorySheet({ request, type, categories, onClose, onCreated }: NewCategorySheetProps) {
  const title = request?.kind === "subcategory" ? "Nova subcategoria" : "Nova categoria";

  return (
    <Sheet isOpen={request !== null} onClose={onClose} title={title} size="fit">
      {request ? (
        <NewCategoryForm request={request} type={type} categories={categories} onCreated={onCreated} />
      ) : null}
    </Sheet>
  );
}

interface NewCategoryFormProps {
  request: CreateRequest;
  type: CategoryType;
  categories: readonly PickerCategory[];
  onCreated: (selection: CreatedSelection) => void;
}

function NewCategoryForm({ request, type, categories, onCreated }: NewCategoryFormProps) {
  const isSubcategory = request.kind === "subcategory";
  const [isIconPickerOpen, setIsIconPickerOpen] = useState(false);
  const { createCategory, createSubcategory } = useCategoryCreator(type);
  const { control, handleSubmit, watch, setValue, setError, formState: { errors, isSubmitting } } = useForm({
    resolver: yupResolver(newCategorySchema),
    defaultValues: { name: request.name, icon: null },
  });
  const name = watch("name") ?? "";
  const icon = watch("icon") ?? null;
  const siblings = request.kind === "subcategory" ? request.category.subcategories : categories;
  const existing = findByName(siblings, name);
  const parentName = request.kind === "subcategory" ? request.category.name : null;

  const onSubmit = async (values: NewCategoryValues) => {
    try {
      const selection =
        request.kind === "subcategory"
          ? await createSubcategory(request.category.id, values.name)
          : await createCategory(values.name, values.icon ?? null);
      // A real creation is announced by the Apollo link ("Categoria criada"); reuse is not a mutation.
      if (selection.isExisting) toast.success(`“${selection.name}” já existia e foi escolhida`);
      onCreated(selection);
    } catch (error) {
      console.error("Failed to create category inline", error);
      setError("root", { message: error instanceof Error ? error.message : "Não foi possível criar" });
    }
  };

  const hint = existing
    ? `Já existe${parentName ? ` em ${parentName}` : ""}: ela será escolhida, sem duplicar.`
    : parentName
      ? `Dentro de ${parentName}.`
      : `Categoria de ${type === "income" ? "receitas" : "gastos"}. A cor vem do nome; o ícone é opcional.`;

  return (
    <View style={styles.body}>
      <View style={styles.row}>
        {isSubcategory ? null : (
          <IconPickerButton icon={icon} name={name} size={48} onPress={() => setIsIconPickerOpen(true)} />
        )}
        <View style={styles.name}>
          <Controller
            control={control}
            name="name"
            render={({ field: { onChange, onBlur, value } }) => (
              <FieldInput
                accessibilityLabel={isSubcategory ? "Nome da subcategoria" : "Nome da categoria"}
                placeholder={isSubcategory ? "Ex.: Padaria" : "Ex.: Pets"}
                value={value}
                onChange={onChange}
                onBlur={onBlur}
                error={errors.name?.message}
                onSubmitEditing={handleSubmit(onSubmit)}
                returnKeyType="done"
                autoFocus
              />
            )}
          />
        </View>
      </View>
      <AppText variant="caption" tone="muted" style={styles.hint}>
        {hint}
      </AppText>
      {errors.root ? (
        <AppText variant="body" tone="danger" style={styles.error}>
          {errors.root.message}
        </AppText>
      ) : null}
      <Button
        label={existing ? `Usar “${existing.name}”` : "Criar e usar"}
        onPress={handleSubmit(onSubmit)}
        isLoading={isSubmitting}
      />
      {/* Nested inside the sheet's Modal: iOS cannot present two sibling Modals at once. */}
      <IconPicker
        visible={isIconPickerOpen}
        value={icon}
        onSelect={(next) => setValue("icon", next)}
        onClose={() => setIsIconPickerOpen(false)}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  body: {
    paddingHorizontal: layout.gutter,
    paddingBottom: space.lg,
  },
  row: {
    flexDirection: "row",
    alignItems: "flex-start",
    gap: space.md,
  },
  name: {
    flex: 1,
  },
  hint: {
    marginTop: -space.sm,
    marginBottom: space.lg,
  },
  error: {
    textAlign: "center",
    marginBottom: space.sm,
  },
});
