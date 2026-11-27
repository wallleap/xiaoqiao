-- V18: credit metadata and loan repayment plan.
-- Every column is NOT NULL DEFAULT 0 so legacy rows stay valid; 0 means "not set".
-- Credit limit, bill day and due day apply to credit cards and billing-type credit accounts.
-- Next due date and next due minor apply to loan-type credit accounts.
ALTER TABLE accounts ADD COLUMN credit_limit_minor INTEGER NOT NULL DEFAULT 0
  CHECK(typeof(credit_limit_minor)='integer' AND credit_limit_minor>=0 AND credit_limit_minor<=9007199254740991);

ALTER TABLE accounts ADD COLUMN bill_day INTEGER NOT NULL DEFAULT 0
  CHECK(typeof(bill_day)='integer' AND bill_day>=0 AND bill_day<=31);

ALTER TABLE accounts ADD COLUMN due_day INTEGER NOT NULL DEFAULT 0
  CHECK(typeof(due_day)='integer' AND due_day>=0 AND due_day<=31);

ALTER TABLE accounts ADD COLUMN next_due_date_ms INTEGER NOT NULL DEFAULT 0
  CHECK(typeof(next_due_date_ms)='integer' AND next_due_date_ms>=0 AND next_due_date_ms<=9007199254740991);

ALTER TABLE accounts ADD COLUMN next_due_minor INTEGER NOT NULL DEFAULT 0
  CHECK(typeof(next_due_minor)='integer' AND next_due_minor>=0 AND next_due_minor<=9007199254740991);
