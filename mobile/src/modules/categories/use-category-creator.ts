import { useApolloClient, type ApolloCache } from "@apollo/client";
import {
  CategoriesDocument,
  useCreateCategoryMutation,
  useCreateSubcategoryMutation,
} from "../../graphql/__generated__/hooks";
import {
  categoriesFieldType,
  cleanName,
  findByName,
  insertByName,
  toPickerCategories,
  type CategoryType,
  type PickerCategory,
} from "./category-picker";

/** What ends up selected in the form: the new item, or the one that already had that name. */
export type CreatedSelection = {
  categoryId: string;
  subcategoryId: string;
  name: string;
  isExisting: boolean;
};

/**
 * Every cached `categories` list of this type (lançar, editar, fixas, filtro, Categorias,
 * painel) gets the new category in name order, so each picker shows it right away.
 */
function addCategoryToLists(cache: ApolloCache<unknown>, id: string, type: CategoryType) {
  cache.modify({
    fields: {
      categories(existing, { storeFieldName, readField, toReference, isReference }) {
        const fieldType = categoriesFieldType(storeFieldName);
        if (!Array.isArray(existing) || fieldType === undefined || (fieldType !== null && fieldType !== type)) return existing;
        const refs = existing.filter(isReference);
        if (refs.some((ref) => readField("id", ref) === id)) return existing;
        const ref = toReference({ __typename: "Category", id });
        return ref ? insertByName(refs, ref, (r) => readField<string>("name", r) ?? "") : existing;
      },
    },
  });
}

/** The category's cached subcategories get the new one, in name order. */
function addSubcategoryToCategory(cache: ApolloCache<unknown>, categoryId: string, id: string) {
  cache.modify({
    id: cache.identify({ __typename: "Category", id: categoryId }),
    fields: {
      subcategories(existing, { readField, toReference, isReference }) {
        const refs = Array.isArray(existing) ? existing.filter(isReference) : [];
        if (refs.some((ref) => readField("id", ref) === id)) return existing;
        const ref = toReference({ __typename: "Subcategory", id });
        return ref ? insertByName(refs, ref, (r) => readField<string>("name", r) ?? "") : existing;
      },
    },
  });
}

/**
 * Creates a category or subcategory from inside an entry form. Asks the server for the
 * group's current list first, so a name another member already created (or one this
 * device has not loaded yet) is picked instead of duplicated.
 */
export function useCategoryCreator(type: CategoryType) {
  const client = useApolloClient();
  const [createCategoryMutation] = useCreateCategoryMutation();
  const [createSubcategoryMutation] = useCreateSubcategoryMutation();

  const fetchCurrent = async (): Promise<PickerCategory[]> => {
    const { data } = await client.query({ query: CategoriesDocument, variables: { type }, fetchPolicy: "network-only" });
    return toPickerCategories(data?.categories);
  };

  const createCategory = async (rawName: string, icon: string | null): Promise<CreatedSelection> => {
    const name = cleanName(rawName);
    const existing = findByName(await fetchCurrent(), name);
    if (existing) return { categoryId: existing.id, subcategoryId: "", name: existing.name, isExisting: true };

    const { data } = await createCategoryMutation({
      variables: { name, type, icon },
      update: (cache, result) => {
        const id = result.data?.createCategory?.id;
        if (id) addCategoryToLists(cache, id, type);
      },
    });
    const id = data?.createCategory?.id;
    if (!id) throw new Error("A categoria não foi criada");
    return { categoryId: id, subcategoryId: "", name, isExisting: false };
  };

  const createSubcategory = async (categoryId: string, rawName: string): Promise<CreatedSelection> => {
    const name = cleanName(rawName);
    const category = (await fetchCurrent()).find((c) => c.id === categoryId);
    if (!category) throw new Error("Essa categoria não existe mais");
    const existing = findByName(category.subcategories, name);
    if (existing) return { categoryId, subcategoryId: existing.id, name: existing.name, isExisting: true };

    const { data } = await createSubcategoryMutation({
      variables: { categoryId, name },
      update: (cache, result) => {
        const id = result.data?.createSubcategory?.id;
        if (id) addSubcategoryToCategory(cache, categoryId, id);
      },
    });
    const id = data?.createSubcategory?.id;
    if (!id) throw new Error("A subcategoria não foi criada");
    return { categoryId, subcategoryId: id, name, isExisting: false };
  };

  return { createCategory, createSubcategory };
}
