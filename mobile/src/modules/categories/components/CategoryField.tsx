import { useMemo, useState } from "react";
import MaterialCommunityIcons from "@expo/vector-icons/MaterialCommunityIcons";
import { Pressable, StyleSheet, View } from "react-native";
import { AppText } from "../../../components/ui/AppText";
import { Chip } from "../../../components/ui/Chip";
import { FieldInput } from "../../../components/ui/FieldInput";
import { categoryColor, palette, radius, space } from "../../../theme";
import { FormLabel } from "../../finance/components/FormLabel";
import {
  searchPicker,
  toPickerCategories,
  type CategoryType,
  type CreateRequest,
  type PickerCategory,
} from "../category-picker";
import type { CreatedSelection } from "../use-category-creator";
import { NewCategorySheet } from "./NewCategorySheet";
import type { CategoriesQuery } from "../../../graphql/__generated__/graphql";

interface CategoryFieldProps {
  categories: CategoriesQuery["categories"];
  /** Which categories these are: a new one is created with this type. */
  type: CategoryType;
  label?: string;
  categoryId: string;
  subcategoryId: string;
  onCategoryChange: (categoryId: string) => void;
  onSubcategoryChange: (subcategoryId: string) => void;
}

/**
 * Category chips, then the chosen category's subcategories, each list ending in
 * "+ Nova …". The search narrows both and offers to create a name that does not exist.
 * Tapping the selected chip clears it.
 */
export function CategoryField({
  categories,
  type,
  label = "Categoria",
  categoryId,
  subcategoryId,
  onCategoryChange,
  onSubcategoryChange,
}: CategoryFieldProps) {
  const [query, setQuery] = useState("");
  const [request, setRequest] = useState<CreateRequest | null>(null);
  const list = useMemo(() => toPickerCategories(categories), [categories]);
  const selected = list.find((c) => c.id === categoryId);
  const search = useMemo(() => searchPicker(list, query, categoryId), [list, query, categoryId]);
  const isSearching = query.trim().length > 0;

  const select = (nextCategoryId: string, nextSubcategoryId: string) => {
    onCategoryChange(nextCategoryId);
    onSubcategoryChange(nextSubcategoryId);
    setQuery("");
  };

  const handleCreated = (selection: CreatedSelection) => {
    setRequest(null);
    select(selection.categoryId, selection.subcategoryId);
  };

  return (
    <>
      <FormLabel>{label}</FormLabel>
      <FieldInput
        accessibilityLabel="Buscar ou criar categoria"
        placeholder="Buscar ou criar categoria"
        value={query}
        onChange={setQuery}
        autoCorrect={false}
      />

      {isSearching ? (
        <View style={styles.chips}>
          {search.categories.map((cat) => (
            <CategoryChip key={cat.id} category={cat} isSelected={cat.id === categoryId} onPress={() => select(cat.id, "")} />
          ))}
          {search.subcategories.map(({ category, subcategory }) => (
            <Chip
              key={subcategory.id}
              label={`${category.name} › ${subcategory.name}`}
              icon={category.icon}
              dot={categoryColor(category.name).dot}
              selected={subcategory.id === subcategoryId}
              onPress={() => select(category.id, subcategory.id)}
            />
          ))}
          {search.create.map((option) => (
            <AddChip
              key={option.kind}
              label={option.kind === "subcategory" ? `Criar “${option.name}” em ${option.category.name}` : `Criar categoria “${option.name}”`}
              onPress={() => setRequest(option)}
            />
          ))}
        </View>
      ) : (
        <>
          <View style={styles.chips}>
            {list.map((cat) => (
              <CategoryChip
                key={cat.id}
                category={cat}
                isSelected={categoryId === cat.id}
                onPress={() => select(categoryId === cat.id ? "" : cat.id, "")}
              />
            ))}
            <AddChip label="Nova categoria" onPress={() => setRequest({ kind: "category", name: "" })} />
          </View>

          {selected ? (
            <SubcategoryChips
              category={selected}
              subcategoryId={subcategoryId}
              onChange={onSubcategoryChange}
              onAdd={() => setRequest({ kind: "subcategory", name: "", category: selected })}
            />
          ) : null}
        </>
      )}

      <NewCategorySheet
        request={request}
        type={type}
        categories={list}
        onClose={() => setRequest(null)}
        onCreated={handleCreated}
      />
    </>
  );
}

interface CategoryChipProps {
  category: PickerCategory;
  isSelected: boolean;
  onPress: () => void;
}

function CategoryChip({ category, isSelected, onPress }: CategoryChipProps) {
  return (
    <Chip
      label={category.name}
      selected={isSelected}
      dot={categoryColor(category.name).dot}
      icon={category.icon}
      onPress={onPress}
    />
  );
}

interface SubcategoryChipsProps {
  category: PickerCategory;
  subcategoryId: string;
  onChange: (subcategoryId: string) => void;
  onAdd: () => void;
}

function SubcategoryChips({ category, subcategoryId, onChange, onAdd }: SubcategoryChipsProps) {
  return (
    <>
      <FormLabel>{`Subcategoria de ${category.name}`}</FormLabel>
      <View style={styles.chips}>
        {category.subcategories.map((sub) => (
          <Chip
            key={sub.id}
            label={sub.name}
            selected={subcategoryId === sub.id}
            onPress={() => onChange(subcategoryId === sub.id ? "" : sub.id)}
          />
        ))}
        <AddChip label="Nova subcategoria" onPress={onAdd} />
      </View>
    </>
  );
}

interface AddChipProps {
  label: string;
  onPress: () => void;
}

/** The chip that opens the creation sheet: dashed accent outline, "+" glyph. */
function AddChip({ label, onPress }: AddChipProps) {
  return (
    <Pressable
      accessibilityRole="button"
      onPress={onPress}
      style={({ pressed }) => [styles.addChip, pressed ? styles.pressed : null]}
    >
      <MaterialCommunityIcons name="plus" size={16} color={palette.accent} />
      <AppText variant="label" tone="accent" numberOfLines={1}>
        {label}
      </AppText>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  chips: {
    flexDirection: "row",
    flexWrap: "wrap",
    gap: space.sm,
    marginBottom: space.lg,
  },
  addChip: {
    flexDirection: "row",
    alignItems: "center",
    gap: space.xs,
    height: 36,
    maxWidth: "100%",
    paddingHorizontal: 14,
    borderRadius: radius.full,
    borderWidth: 1,
    borderStyle: "dashed",
    borderColor: palette.accent,
    backgroundColor: palette.sheet,
  },
  pressed: {
    opacity: 0.7,
  },
});
