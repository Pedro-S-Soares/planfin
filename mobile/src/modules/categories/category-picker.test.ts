import { test } from "node:test";
import assert from "node:assert/strict";
import {
  categoriesFieldType,
  cleanName,
  findByName,
  insertByName,
  searchPicker,
  toPickerCategories,
  type PickerCategory,
} from "./category-picker";

const food: PickerCategory = {
  id: "c1",
  name: "Alimentação",
  icon: "food",
  subcategories: [
    { id: "s1", name: "Mercado" },
    { id: "s2", name: "Restaurante" },
  ],
};
const health: PickerCategory = { id: "c2", name: "Saúde", icon: null, subcategories: [{ id: "s3", name: "Farmácia" }] };
const categories = [food, health];

test("a name matches with no accent, case or extra spaces", () => {
  assert.equal(findByName(categories, "  saude ")?.id, "c2");
  assert.equal(findByName(food.subcategories, "MERCADO")?.id, "s1");
  assert.equal(findByName(categories, "Lazer"), undefined);
  assert.equal(findByName(categories, "   "), undefined);
  assert.equal(cleanName("  Padaria   do  bairro "), "Padaria do bairro");
});

test("a new name in a selected category offers it as subcategory, then as category", () => {
  const result = searchPicker(categories, " padaria ", "c1");
  assert.deepEqual(result.categories, []);
  assert.deepEqual(result.subcategories, []);
  assert.deepEqual(result.create, [
    { kind: "subcategory", name: "padaria", category: food },
    { kind: "category", name: "padaria" },
  ]);
});

test("with no category selected only a new category is offered", () => {
  assert.deepEqual(searchPicker(categories, "Pets", "").create, [{ kind: "category", name: "Pets" }]);
});

test("an existing subcategory of the selected category is found, never created again", () => {
  const result = searchPicker(categories, "mercado", "c1");
  assert.deepEqual(result.subcategories, [{ category: food, subcategory: food.subcategories[0] }]);
  assert.deepEqual(result.create, [{ kind: "category", name: "mercado" }]);
});

test("an existing category is found, never created again", () => {
  const result = searchPicker(categories, "saúde", "c1");
  assert.deepEqual(result.categories, [health]);
  assert.deepEqual(result.create, [{ kind: "subcategory", name: "saúde", category: food }]);
});

test("the selected category's subcategories come first; others still show", () => {
  const withFarm = { ...food, subcategories: [...food.subcategories, { id: "s4", name: "Farmácia popular" }] };
  const result = searchPicker([withFarm, health], "farm", "c2");
  assert.deepEqual(
    result.subcategories.map((r) => r.subcategory.id),
    ["s3", "s4"],
  );
});

test("an empty search shows nothing and offers nothing", () => {
  assert.deepEqual(searchPicker(categories, "  ", "c1"), { categories: [], subcategories: [], create: [] });
});

test("the query result loses its nulls", () => {
  assert.deepEqual(
    toPickerCategories([null, { id: "c9", name: "Pets", icon: null, subcategories: [null, { id: "s9", name: "Ração" }] }, { id: null }]),
    [{ id: "c9", name: "Pets", icon: null, subcategories: [{ id: "s9", name: "Ração" }] }],
  );
});

test("insertion keeps the name order", () => {
  const names = ["Alimentação", "Saúde", "Transporte"];
  assert.deepEqual(insertByName(names, "Pets", (n) => n), ["Alimentação", "Pets", "Saúde", "Transporte"]);
  assert.deepEqual(insertByName(names, "Zoo", (n) => n), [...names, "Zoo"]);
  assert.deepEqual(insertByName(names, "Água", (n) => n), ["Água", ...names]);
});

test("the type argument comes out of the cached field name", () => {
  assert.equal(categoriesFieldType("categories"), null);
  assert.equal(categoriesFieldType("categories({})"), null);
  assert.equal(categoriesFieldType('categories({"type":"income"})'), "income");
  assert.equal(categoriesFieldType('categories({"type":null})'), null);
  assert.equal(categoriesFieldType("categories(broken"), undefined);
});
