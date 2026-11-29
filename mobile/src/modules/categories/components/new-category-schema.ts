import * as yup from "yup";

export const newCategorySchema = yup.object({
  name: yup.string().trim().required("Dê um nome"),
  icon: yup.string().nullable().default(null),
});

export type NewCategoryValues = yup.InferType<typeof newCategorySchema>;
