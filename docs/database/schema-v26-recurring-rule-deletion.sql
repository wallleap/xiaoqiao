-- V26: deleting a recurring rule clears its occurrence history so the
-- generated entries become reusable as the first period of a new rule.
-- Processed occurrences are normally frozen (the delete guard keeps them so
-- retries and double taps stay idempotent); a short-lived context table
-- authorises clearing them only while a rule is being deleted.
CREATE TABLE recurring_rule_deletion_context (
  book_id TEXT NOT NULL,
  rule_id TEXT NOT NULL,
  PRIMARY KEY (book_id, rule_id)
);

DROP TRIGGER recurring_occurrence_delete_guard;
CREATE TRIGGER recurring_occurrence_delete_guard BEFORE DELETE ON recurring_occurrences
 WHEN OLD.status<>'pending'
  AND NOT EXISTS(SELECT 1 FROM book_deletion_context c JOIN books b ON b.id=c.book_id
   WHERE c.id=1 AND b.archived_at_ms IS NOT NULL AND b.revision=c.revision AND c.book_id=OLD.book_id)
  AND NOT EXISTS(SELECT 1 FROM recurring_rule_deletion_context ctx
   WHERE ctx.book_id=OLD.book_id AND ctx.rule_id=OLD.rule_id)
BEGIN SELECT RAISE(ABORT,'processed recurring occurrence must be kept'); END;
