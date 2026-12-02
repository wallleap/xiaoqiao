-- V27: effective amounts for recurring rules. Existing rules and occurrences remain intact.
CREATE TABLE recurring_amount_segments (
  rule_id TEXT NOT NULL,
  book_id TEXT NOT NULL,
  effective_local_date TEXT NOT NULL CHECK(length(effective_local_date)=10
    AND date(effective_local_date,'+0 days') IS NOT NULL
    AND date(effective_local_date,'+0 days')=effective_local_date),
  amount_minor INTEGER NOT NULL CHECK(typeof(amount_minor)='integer'
    AND amount_minor BETWEEN 1 AND 9007199254740991),
  PRIMARY KEY(rule_id,effective_local_date),
  FOREIGN KEY(rule_id,book_id) REFERENCES recurring_rules(id,book_id) ON DELETE CASCADE
);
CREATE INDEX recurring_amount_segments_book ON recurring_amount_segments(book_id,rule_id,effective_local_date);

CREATE TRIGGER recurring_amount_segments_insert_guard BEFORE INSERT ON recurring_amount_segments
BEGIN
  SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM recurring_rules r
    WHERE r.id=NEW.rule_id AND r.book_id=NEW.book_id AND r.deleted_at_ms IS NULL AND r.status<>'ended')
  THEN RAISE(ABORT,'RECURRING_RULE_NOT_FOUND') END;
END;

CREATE TRIGGER recurring_amount_segments_cleanup AFTER UPDATE OF deleted_at_ms ON recurring_rules
WHEN OLD.deleted_at_ms IS NULL AND NEW.deleted_at_ms IS NOT NULL
BEGIN
  DELETE FROM recurring_amount_segments WHERE rule_id=NEW.id AND book_id=NEW.book_id;
END;

-- Match by the original planned date. A changed actual date is an occurrence override.
CREATE VIEW v_recurring_amount_occurrences AS
 SELECT o.*,
   CASE WHEN o.status='posted' THEN COALESCE(t.paid_minor,o.paid_minor)
        ELSE COALESCE(s.amount_minor,o.paid_minor) END AS effective_paid_minor,
   CASE WHEN o.status='posted' THEN COALESCE(t.book_minor,o.book_minor)
        WHEN s.amount_minor IS NULL THEN o.book_minor
        WHEN o.currency_id=o.book_currency_id THEN s.amount_minor
        ELSE NULL END AS effective_book_minor
 FROM v_recurring_occurrences o
 LEFT JOIN recurring_amount_segments s ON s.rule_id=o.rule_id AND s.book_id=o.book_id
   AND o.status IN ('pending','failed')
   AND s.effective_local_date=(SELECT MAX(p.effective_local_date) FROM recurring_amount_segments p
     WHERE p.rule_id=o.rule_id AND p.book_id=o.book_id AND p.effective_local_date<=o.scheduled_local_date)
 LEFT JOIN transactions t ON t.id=o.transaction_id AND t.book_id=o.book_id AND o.status='posted';
