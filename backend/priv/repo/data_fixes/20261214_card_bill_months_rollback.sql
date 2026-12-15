-- Desfaz 20261214_card_bill_months.sql: devolve cada bill_payments ao mês antigo da auditoria.
BEGIN;

UPDATE bill_payments bp
SET month = f.old_month, updated_at = now()
FROM bill_payment_month_fixes f
WHERE f.bill_payment_id = bp.id AND f.reverted_at IS NULL AND bp.month = f.new_month
  AND NOT EXISTS (SELECT 1 FROM bill_payments x WHERE x.bill_id = f.bill_id AND x.month = f.old_month);

UPDATE bill_payment_month_fixes f
SET reverted_at = now()
WHERE f.reverted_at IS NULL
  AND EXISTS (SELECT 1 FROM bill_payments bp WHERE bp.id = f.bill_payment_id AND bp.month = f.old_month);

COMMIT;
