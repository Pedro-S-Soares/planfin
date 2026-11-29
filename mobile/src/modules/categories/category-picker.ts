/**
 * The category picker of every entry form (lançar, editar, fixas, previstas, cotas):
 * search over categories and subcategories, and what can be created from the search.
 * Pure: no React, no Apollo, so it runs under `npm run test:unit`.
 */

export type CategoryType = "expense" | "income";

export type PickerSubcategory = { id: string; name: string };

export type PickerCategory = {
  id: string;
  name: string;
  icon: string | null;
  subcategories: PickerSubcategory[];
};

/** What the owner asked to create: from "+ Nova …" (empty name) or from the search. */
export type CreateRequest =
  | { kind: "category"; name: string }
  | { kind: "subcategory"; name: string; category: PickerCategory };

export type PickerSearch = {
  categories: PickerCategory[];
  subcategories: { category: PickerCategory; subcategory: PickerSubcategory }[];
  create: CreateRequest[];
};

type MaybeCategory = {
  id?: string | null;
  name?: string | null;
  icon?: string | null;
  subcategories?: ({ id?: string | null; name?: string | null } | null)[] | null;
} | null;

/** The Categories query, without its nulls. */
export function toPickerCategories(categories: readonly MaybeCategory[] | null | undefined): PickerCategory[] {
  return (categories ?? []).flatMap((c) =>
    c?.id
      ? [
          {
            id: c.id,
            name: c.name ?? "",
            icon: c.icon ?? null,
            subcategories: (c.subcategories ?? []).flatMap((s) => (s?.id ? [{ id: s.id, name: s.name ?? "" }] : [])),
          },
        ]
      : [],
  );
}

/** "  Mercado   do  bairro " → "Mercado do bairro": the name as it is saved. */
export function cleanName(text: string): string {
  return text.trim().replace(/\s+/g, " ");
}

/** Comparison key: no accents, no case, no extra spaces ("Saúde" = "saude"). */
export function normalizeName(text: string): string {
  return cleanName(text).normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
}

/** The item with this name in the same parent, if any: creating it again would duplicate it. */
export function findByName<T extends { name: string }>(items: readonly T[], name: string): T | undefined {
  const key = normalizeName(name);
  if (!key) return undefined;
  return items.find((item) => normalizeName(item.name) === key);
}

/**
 * Categories and subcategories matching the search, the selected category's subcategories
 * first, and what can be created with that name: a subcategory of the selected category
 * and/or a new category, each only when it does not exist yet in its parent.
 */
export function searchPicker(categories: readonly PickerCategory[], query: string, selectedCategoryId: string): PickerSearch {
  const key = normalizeName(query);
  if (!key) return { categories: [], subcategories: [], create: [] };
  const name = cleanName(query);
  const selected = categories.find((c) => c.id === selectedCategoryId);
  const ordered = selected ? [selected, ...categories.filter((c) => c !== selected)] : [...categories];

  const create: CreateRequest[] = [];
  if (selected && !findByName(selected.subcategories, name)) create.push({ kind: "subcategory", name, category: selected });
  if (!findByName(categories, name)) create.push({ kind: "category", name });

  return {
    categories: categories.filter((c) => normalizeName(c.name).includes(key)),
    subcategories: ordered.flatMap((category) =>
      category.subcategories
        .filter((s) => normalizeName(s.name).includes(key))
        .map((subcategory) => ({ category, subcategory })),
    ),
    create,
  };
}

/** Inserts keeping the list in name order, like the server returns it. */
export function insertByName<T>(items: readonly T[], item: T, nameOf: (value: T) => string): T[] {
  const name = nameOf(item);
  const index = items.findIndex((other) => nameOf(other).localeCompare(name, "pt-BR", { sensitivity: "base" }) > 0);
  return index < 0 ? [...items, item] : [...items.slice(0, index), item, ...items.slice(index)];
}

/**
 * The `type` argument of a cached `categories` field, from its store name:
 * `categories` and `categories({})` → null (every type), `categories({"type":"income"})` → "income",
 * anything unreadable → undefined (leave that list alone).
 */
export function categoriesFieldType(storeFieldName: string): string | null | undefined {
  const open = storeFieldName.indexOf("(");
  if (open < 0) return null;
  let args: unknown;
  try {
    args = JSON.parse(storeFieldName.slice(open + 1, -1));
  } catch {
    return undefined;
  }
  if (typeof args !== "object" || args === null) return undefined;
  const type: unknown = "type" in args ? args.type : null;
  if (type === null || type === undefined) return null;
  return typeof type === "string" ? type : undefined;
}
