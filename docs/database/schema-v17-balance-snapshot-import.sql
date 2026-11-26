-- Preserve existing historical balances; only newly imported snapshots have a source row.
ALTER TABLE imported_balance_snapshots ADD COLUMN import_row_id TEXT REFERENCES import_rows(id) ON DELETE SET NULL;
CREATE UNIQUE INDEX imported_balance_snapshots_import_row ON imported_balance_snapshots(import_row_id);

CREATE TRIGGER imported_balance_snapshot_source BEFORE INSERT ON imported_balance_snapshots
WHEN NEW.import_row_id IS NOT NULL
BEGIN
 SELECT CASE WHEN NOT EXISTS(
  SELECT 1 FROM import_rows r JOIN import_batches b ON b.id=r.batch_id
  WHERE r.id=NEW.import_row_id AND r.selected=1 AND r.validation_status<>'invalid' AND b.status='committing'
 ) THEN RAISE(ABORT,'import row not selected/confirmed') END;
END;

DROP TRIGGER batch_commit;
CREATE TRIGGER batch_commit BEFORE UPDATE OF status ON import_batches
WHEN NEW.status='committed' AND OLD.status<>'committed'
BEGIN
 SELECT CASE WHEN NEW.selected_count<>(SELECT COUNT(*) FROM import_rows WHERE batch_id=NEW.id AND selected=1)
 OR NEW.total_count<>(SELECT COUNT(*) FROM import_rows WHERE batch_id=NEW.id)
 OR NEW.selected_count<>(
  (SELECT COUNT(*) FROM transactions WHERE import_batch_id=NEW.id AND posting_state='posted' AND deleted_at_ms IS NULL)
  +(SELECT COUNT(*) FROM expense_recoveries WHERE import_batch_id=NEW.id AND deleted_at_ms IS NULL)
  +(SELECT COUNT(*) FROM import_rows r JOIN imported_balance_snapshots s ON s.import_row_id=r.id WHERE r.batch_id=NEW.id AND r.selected=1)
 ) THEN RAISE(ABORT,'batch counts/unpublished records mismatch') END;
END;
