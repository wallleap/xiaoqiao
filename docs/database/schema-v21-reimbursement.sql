-- V21: expected reimbursement amounts and voucher type/number on expenses.
-- Expected amounts are estimates only: saving them never creates account
-- movements or budget adjustments; actual recoveries still publish through the
-- recovery service. The estimate uses the original paid currency and stays
-- while the pending switch is toggled off and on again.
ALTER TABLE transactions ADD COLUMN expected_reimbursement_minor INTEGER
  CHECK(expected_reimbursement_minor IS NULL OR (typeof(expected_reimbursement_minor)='integer'
    AND expected_reimbursement_minor BETWEEN 1 AND gross_minor
    AND kind='expense'));

-- One voucher type and number per entry; attachments keep living in the shared
-- content-addressed attachment tables so image and PDF files deduplicate.
ALTER TABLE transactions ADD COLUMN voucher_type TEXT NOT NULL DEFAULT 'unspecified'
  CHECK(voucher_type IN ('unspecified','receipt','invoice','other'));
ALTER TABLE transactions ADD COLUMN voucher_number TEXT NOT NULL DEFAULT '';
