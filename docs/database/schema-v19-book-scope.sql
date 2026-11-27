-- Preserve the financial rows while assigning mutable catalogs to individual books.
ALTER TABLE spending_natures ADD COLUMN book_id TEXT REFERENCES books(id) ON DELETE CASCADE;
ALTER TABLE merchants ADD COLUMN book_id TEXT REFERENCES books(id) ON DELETE CASCADE;
ALTER TABLE import_profiles ADD COLUMN book_id TEXT REFERENCES books(id) ON DELETE CASCADE;
ALTER TABLE books ADD COLUMN transaction_colors_json TEXT;

CREATE TABLE book_scope_balances_before AS SELECT account_id,balance_minor FROM v_account_balances;
CREATE TABLE book_scope_transactions_before AS
 SELECT id,book_id,kind,paid_minor,book_minor,include_in_budget,spending_nature_id IS NOT NULL,merchant_id IS NOT NULL FROM transactions;
CREATE TABLE book_scope_budgets_before AS
 SELECT id,book_id,total_minor FROM budgets;
CREATE TABLE book_scope_allocations_before AS
 SELECT id,budget_id,book_id,amount_minor FROM budget_nature_lines;

DROP INDEX spending_nature_name;
DROP TRIGGER transaction_spending_nature_insert;
DROP TRIGGER transaction_spending_nature_update;
DROP TRIGGER prepaid_event_locked;

-- Keep original spending-nature IDs in the primary surviving book. Every other copy has its own ID.
CREATE TABLE book_scope_nature_map (
 book_id TEXT NOT NULL, old_id TEXT NOT NULL, new_id TEXT NOT NULL UNIQUE, PRIMARY KEY(book_id,old_id)
);
INSERT INTO book_scope_nature_map
 SELECT b.id,n.id,CASE WHEN b.id=(SELECT id FROM books ORDER BY deleted_at_ms IS NOT NULL, id<>'book-default', archived_at_ms IS NOT NULL,sort_order,created_at_ms,id LIMIT 1)
 THEN n.id ELSE lower(hex(randomblob(16))) END
 FROM books b CROSS JOIN spending_natures n
 WHERE n.deleted_at_ms IS NULL
    OR b.id IN (SELECT book_id FROM transactions WHERE spending_nature_id=n.id
                UNION SELECT book_id FROM budget_nature_lines WHERE spending_nature_id=n.id)
    OR EXISTS(SELECT 1 FROM prepaid_events e JOIN prepaid_projects p ON p.id=e.project_id
     WHERE p.book_id=b.id AND json_extract(CASE WHEN json_valid(e.quote_json) THEN e.quote_json ELSE '{}' END,'$.entry.spendingNatureId')=n.id);

INSERT INTO spending_natures(id,book_id,name,name_key,color_token,custom_color,built_in,sort_order,archived_at_ms,created_at_ms,updated_at_ms,revision,deleted_at_ms)
 SELECT m.new_id,m.book_id,n.name,n.name_key,n.color_token,n.custom_color,n.built_in,n.sort_order,n.archived_at_ms,n.created_at_ms,n.updated_at_ms,n.revision,n.deleted_at_ms
 FROM book_scope_nature_map m JOIN spending_natures n ON n.id=m.old_id WHERE m.new_id<>m.old_id;
UPDATE spending_natures SET book_id=(SELECT book_id FROM book_scope_nature_map WHERE old_id=spending_natures.id AND new_id=spending_natures.id)
 WHERE book_id IS NULL;

UPDATE transactions SET spending_nature_id=(SELECT new_id FROM book_scope_nature_map
 WHERE book_id=transactions.book_id AND old_id=transactions.spending_nature_id) WHERE spending_nature_id IS NOT NULL;
UPDATE budget_nature_lines SET spending_nature_id=(SELECT new_id FROM book_scope_nature_map
 WHERE book_id=budget_nature_lines.book_id AND old_id=budget_nature_lines.spending_nature_id);
UPDATE prepaid_events SET quote_json=json_set(quote_json,'$.entry.spendingNatureId',(
 SELECT m.new_id FROM book_scope_nature_map m JOIN prepaid_projects p ON p.book_id=m.book_id
 WHERE p.id=prepaid_events.project_id AND m.old_id=json_extract(prepaid_events.quote_json,'$.entry.spendingNatureId')))
 WHERE EXISTS(SELECT 1 FROM book_scope_nature_map m JOIN prepaid_projects p ON p.book_id=m.book_id
 WHERE p.id=prepaid_events.project_id AND m.new_id<>m.old_id
 AND m.old_id=json_extract(CASE WHEN json_valid(prepaid_events.quote_json) THEN prepaid_events.quote_json ELSE '{}' END,'$.entry.spendingNatureId'));
DELETE FROM spending_natures WHERE book_id IS NULL;

CREATE TABLE book_scope_merchant_map (
 book_id TEXT NOT NULL, old_id TEXT NOT NULL, new_id TEXT NOT NULL UNIQUE, PRIMARY KEY(book_id,old_id)
);
INSERT INTO book_scope_merchant_map
 SELECT links.book_id,links.merchant_id,lower(hex(randomblob(16)))
 FROM (SELECT DISTINCT book_id,merchant_id FROM transactions WHERE merchant_id IS NOT NULL) links;
INSERT INTO merchants(id,book_id,name,normalized_name,default_address,archived_at_ms,created_at_ms,updated_at_ms,revision,deleted_at_ms)
 SELECT m.new_id,m.book_id,s.name,s.normalized_name,s.default_address,s.archived_at_ms,s.created_at_ms,s.updated_at_ms,s.revision,s.deleted_at_ms
 FROM book_scope_merchant_map m JOIN merchants s ON s.id=m.old_id;
UPDATE transactions SET merchant_id=(SELECT new_id FROM book_scope_merchant_map
 WHERE book_id=transactions.book_id AND old_id=transactions.merchant_id) WHERE merchant_id IS NOT NULL;
DELETE FROM merchants WHERE book_id IS NULL;

INSERT INTO import_profiles(id,book_id,name,source_kind,profile_version,parse_options_json,column_mapping_json,value_mapping_json,created_at_ms,updated_at_ms)
 SELECT lower(hex(randomblob(16))),b.id,p.name,p.source_kind,p.profile_version,p.parse_options_json,p.column_mapping_json,p.value_mapping_json,p.created_at_ms,p.updated_at_ms
 FROM books b CROSS JOIN import_profiles p;
DELETE FROM import_profiles WHERE book_id IS NULL;
UPDATE books SET transaction_colors_json=(SELECT value FROM db_meta WHERE key='transaction_colors_v1');
DELETE FROM db_meta WHERE key='transaction_colors_v1';

CREATE UNIQUE INDEX spending_nature_name ON spending_natures(book_id,name_key) WHERE deleted_at_ms IS NULL;
CREATE INDEX merchant_book_name ON merchants(book_id,normalized_name) WHERE deleted_at_ms IS NULL;
CREATE INDEX import_profile_book_order ON import_profiles(book_id,updated_at_ms DESC,id);
CREATE INDEX spending_nature_book ON spending_natures(book_id);
CREATE INDEX merchant_book ON merchants(book_id);

CREATE TRIGGER spending_nature_book_insert BEFORE INSERT ON spending_natures WHEN NEW.book_id IS NULL
 BEGIN SELECT RAISE(ABORT,'SPENDING_NATURE_BOOK_REQUIRED'); END;
CREATE TRIGGER spending_nature_book_locked BEFORE UPDATE OF book_id ON spending_natures WHEN NEW.book_id IS NOT OLD.book_id
 BEGIN SELECT RAISE(ABORT,'SPENDING_NATURE_BOOK_LOCKED'); END;
CREATE TRIGGER merchant_book_insert BEFORE INSERT ON merchants WHEN NEW.book_id IS NULL
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_REQUIRED'); END;
CREATE TRIGGER merchant_book_locked BEFORE UPDATE OF book_id ON merchants WHEN NEW.book_id IS NOT OLD.book_id
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_LOCKED'); END;
CREATE TRIGGER import_profile_book_insert BEFORE INSERT ON import_profiles WHEN NEW.book_id IS NULL
 BEGIN SELECT RAISE(ABORT,'IMPORT_PROFILE_BOOK_REQUIRED'); END;
CREATE TRIGGER import_profile_book_locked BEFORE UPDATE OF book_id ON import_profiles WHEN NEW.book_id IS NOT OLD.book_id
 BEGIN SELECT RAISE(ABORT,'IMPORT_PROFILE_BOOK_LOCKED'); END;

CREATE TRIGGER transaction_spending_nature_insert BEFORE INSERT ON transactions
 WHEN NEW.spending_nature_id IS NOT NULL AND (NEW.kind<>'expense' OR NOT EXISTS(
 SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND book_id=NEW.book_id
 AND archived_at_ms IS NULL AND deleted_at_ms IS NULL))
 BEGIN SELECT RAISE(ABORT,'invalid spending nature'); END;
CREATE TRIGGER transaction_spending_nature_update BEFORE UPDATE OF spending_nature_id,book_id,kind ON transactions
 WHEN NEW.spending_nature_id IS NOT NULL AND (NEW.kind<>'expense' OR NOT EXISTS(
 SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND book_id=NEW.book_id AND deleted_at_ms IS NULL
 AND (archived_at_ms IS NULL OR NEW.spending_nature_id IS OLD.spending_nature_id)))
 BEGIN SELECT RAISE(ABORT,'invalid spending nature update'); END;
CREATE TRIGGER transaction_merchant_insert BEFORE INSERT ON transactions
 WHEN NEW.merchant_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM merchants WHERE id=NEW.merchant_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_MISMATCH'); END;
CREATE TRIGGER transaction_merchant_update BEFORE UPDATE OF merchant_id,book_id ON transactions
 WHEN NEW.merchant_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM merchants WHERE id=NEW.merchant_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'MERCHANT_BOOK_MISMATCH'); END;
CREATE TRIGGER budget_nature_book_insert BEFORE INSERT ON budget_nature_lines
 WHEN NOT EXISTS(SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'BUDGET_NATURE_BOOK_MISMATCH'); END;
CREATE TRIGGER budget_nature_book_update BEFORE UPDATE OF spending_nature_id,book_id ON budget_nature_lines
 WHEN NOT EXISTS(SELECT 1 FROM spending_natures WHERE id=NEW.spending_nature_id AND book_id=NEW.book_id)
 BEGIN SELECT RAISE(ABORT,'BUDGET_NATURE_BOOK_MISMATCH'); END;

CREATE TRIGGER prepaid_event_locked BEFORE UPDATE OF id,project_id,sequence_no,kind,amount_minor,book_minor,account_id,account_currency_id,cash_minor,cash_book_minor,quote_json,transaction_id,local_date,occurred_at_ms,offset_minutes,note ON prepaid_events
 WHEN OLD.posting_state='posted'
 BEGIN SELECT RAISE(ABORT,'PREPAID_HISTORY_LOCKED'); END;

CREATE TRIGGER prepaid_event_nature_book_insert BEFORE INSERT ON prepaid_events
 WHEN COALESCE(json_extract(CASE WHEN json_valid(NEW.quote_json) THEN NEW.quote_json ELSE '{}' END,'$.entry.spendingNatureId'),'')<>''
 AND NOT EXISTS(SELECT 1 FROM spending_natures n JOIN prepaid_projects p ON p.book_id=n.book_id
 WHERE p.id=NEW.project_id AND n.id=json_extract(NEW.quote_json,'$.entry.spendingNatureId')
 AND n.deleted_at_ms IS NULL AND n.archived_at_ms IS NULL)
 BEGIN SELECT RAISE(ABORT,'PREPAID_NATURE_BOOK_MISMATCH'); END;

CREATE TABLE book_scope_check (id INTEGER);
CREATE TRIGGER book_scope_verify BEFORE INSERT ON book_scope_check BEGIN
 SELECT CASE WHEN EXISTS(SELECT * FROM book_scope_balances_before EXCEPT SELECT account_id,balance_minor FROM v_account_balances)
 OR EXISTS(SELECT account_id,balance_minor FROM v_account_balances EXCEPT SELECT * FROM book_scope_balances_before)
 OR EXISTS(SELECT * FROM book_scope_transactions_before EXCEPT SELECT id,book_id,kind,paid_minor,book_minor,include_in_budget,spending_nature_id IS NOT NULL,merchant_id IS NOT NULL FROM transactions)
 OR (SELECT COUNT(*) FROM book_scope_transactions_before)<>(SELECT COUNT(*) FROM transactions)
 OR EXISTS(SELECT * FROM book_scope_budgets_before EXCEPT SELECT id,book_id,total_minor FROM budgets)
 OR (SELECT COUNT(*) FROM book_scope_budgets_before)<>(SELECT COUNT(*) FROM budgets)
 OR EXISTS(SELECT * FROM book_scope_allocations_before EXCEPT SELECT id,budget_id,book_id,amount_minor FROM budget_nature_lines)
 OR (SELECT COUNT(*) FROM book_scope_allocations_before)<>(SELECT COUNT(*) FROM budget_nature_lines)
 THEN RAISE(ABORT,'BOOK_SCOPE_AMOUNTS_CHANGED') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM transactions t JOIN spending_natures n ON n.id=t.spending_nature_id WHERE n.book_id<>t.book_id)
 OR EXISTS(SELECT 1 FROM budget_nature_lines l JOIN spending_natures n ON n.id=l.spending_nature_id WHERE n.book_id<>l.book_id)
 OR EXISTS(SELECT 1 FROM transactions t JOIN merchants m ON m.id=t.merchant_id WHERE m.book_id<>t.book_id)
 OR EXISTS(SELECT 1 FROM prepaid_events e JOIN prepaid_projects p ON p.id=e.project_id JOIN spending_natures n
  ON n.id=json_extract(CASE WHEN json_valid(e.quote_json) THEN e.quote_json ELSE '{}' END,'$.entry.spendingNatureId')
  WHERE n.book_id<>p.book_id)
 THEN RAISE(ABORT,'BOOK_SCOPE_REFERENCE_MISMATCH') END;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM pragma_foreign_key_check)
 OR EXISTS(SELECT 1 FROM pragma_quick_check WHERE quick_check<>'ok')
 THEN RAISE(ABORT,'BOOK_SCOPE_INTEGRITY_FAILED') END;
END;
INSERT INTO book_scope_check VALUES(1);
DROP TABLE book_scope_check;
DROP TABLE book_scope_balances_before;
DROP TABLE book_scope_transactions_before;
DROP TABLE book_scope_budgets_before;
DROP TABLE book_scope_allocations_before;
DROP TABLE book_scope_nature_map;
DROP TABLE book_scope_merchant_map;
