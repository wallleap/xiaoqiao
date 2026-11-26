-- Historical source balances are read-only observations, separate from live adjustments.
CREATE TABLE imported_balance_snapshots (
 id TEXT PRIMARY KEY NOT NULL,
 account_id TEXT NOT NULL,
 currency_id TEXT NOT NULL,
 after_minor INTEGER NOT NULL CHECK(typeof(after_minor)='integer' AND after_minor BETWEEN -9007199254740991 AND 9007199254740991),
 raw_amount TEXT NOT NULL,
 note TEXT NOT NULL DEFAULT '',
 occurred_at_ms INTEGER NOT NULL,
 occurred_local_date TEXT NOT NULL,
 occurred_offset_minutes INTEGER NOT NULL,
 FOREIGN KEY(account_id,currency_id) REFERENCES accounts(id,currency_id)
);

CREATE INDEX imported_balance_snapshots_account_time ON imported_balance_snapshots(account_id,occurred_at_ms DESC,id DESC);
