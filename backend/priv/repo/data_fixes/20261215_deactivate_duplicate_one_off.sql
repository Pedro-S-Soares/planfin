-- Desativa uma despesa avulsa duplicada (mesmo nome/valor/conta, mês diferente, ainda sem nenhum
-- pagamento ou pulo), com auditoria. Nada roda sozinho; não é migration.
--
--   psql "$DATABASE_URL" -v bill_ids="'<uuid>'" -f 20261215_deactivate_duplicate_one_off.sql
-- Reverter: UPDATE recurring_bills SET active = true WHERE id IN (SELECT bill_id FROM bill_data_fixes WHERE kind='deactivate_duplicate' AND reverted_at IS NULL);
--           UPDATE bill_data_fixes SET reverted_at = now() WHERE kind='deactivate_duplicate' AND reverted_at IS NULL;
-- Idempotente: só atua em avulsas ativas sem bill_payments.

BEGIN;

CREATE TABLE IF NOT EXISTS bill_data_fixes (
  id bigserial PRIMARY KEY,
  bill_id uuid NOT NULL,
  kind text NOT NULL,
  old_active boolean NOT NULL,
  reason text NOT NULL,
  reverted_at timestamp,
  fixed_at timestamp NOT NULL DEFAULT now()
);

INSERT INTO bill_data_fixes (bill_id, kind, old_active, reason)
SELECT b.id, 'deactivate_duplicate', b.active,
       'avulsa duplicada de ' || d.id || ' (mesmo nome, valor e conta)'
FROM recurring_bills b
JOIN recurring_bills d ON d.id <> b.id AND d.name = b.name AND d.amount = b.amount
     AND d.account_id = b.account_id AND d.once_month IS NOT NULL AND d.active
     AND EXISTS (SELECT 1 FROM bill_payments p WHERE p.bill_id = d.id)
WHERE b.id::text IN (:bill_ids) AND b.once_month IS NOT NULL AND b.active
  AND NOT EXISTS (SELECT 1 FROM bill_payments p WHERE p.bill_id = b.id);

UPDATE recurring_bills b SET active = false, updated_at = now()
FROM bill_data_fixes f
WHERE f.bill_id = b.id AND f.kind = 'deactivate_duplicate' AND f.reverted_at IS NULL AND b.active;

SELECT b.name, b.once_month, f.reason FROM bill_data_fixes f JOIN recurring_bills b ON b.id = f.bill_id WHERE f.reverted_at IS NULL;
COMMIT;
