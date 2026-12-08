"""Verify ensureIncomeCategories tolerates restored backups without book-default.

Device acceptance (2026-12-01, REC-08 round) restored a legacy v19 backup whose
books table contains no 'book-default' row. The next launch ran
LedgerDatabase.ensureIncomeCategories, seeded six income categories for the
missing DEFAULT_BOOK_ID and aborted with SQLITE_CONSTRAINT (FOREIGN KEY
constraint failed), leaving the app on the「账本暂时无法读取」dead end with
every ledger navigation cell disabled and no path back to 备份与恢复. These
tests scrape the guard out of LedgerDatabase.ets and replay the seeding flow
against in-memory SQLite with foreign keys ON.
"""
from pathlib import Path
import sqlite3
import unittest

RDB = Path(__file__).resolve().parent.parent.parent / 'entry/src/main/ets/data/rdb'
DDL = Path(__file__).with_name('schema.sql').read_text()


def ledger_database_source():
    return (RDB / 'LedgerDatabase.ets').read_text(encoding='utf-8')


def ensure_block(source):
    start = source.index('private static async ensureIncomeCategories')
    end = source.index('private static async seed(', start)
    return source[start:end]


def seed_block(source):
    start = source.index('private static async seedLegacyIncomeCategories')
    end = source.index('});', start) + 3
    return source[start:end]


class IncomeCategorySeedTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source = ledger_database_source()
        cls.ensure = ensure_block(cls.source)
        cls.seed = seed_block(cls.source)

    def setUp(self):
        self.db = sqlite3.connect(':memory:', isolation_level=None)
        self.addCleanup(self.db.close)
        self.db.executescript(DDL)
        self.db.execute('PRAGMA foreign_keys=ON')
        for code in ['CNY', 'USD']:
            self.db.execute("INSERT INTO currencies (id, code, name, symbol, minor_unit, valid_from, source_version)"
                            " VALUES (?,?,?,?,'2','1999-01-01','TEST')", (code, code, code, code))

    def book(self, book_id='book-default', deleted=False):
        self.db.execute("INSERT INTO books (id, name, base_currency_id, timezone, created_at_ms, updated_at_ms"
                        + (', deleted_at_ms' if deleted else '') + ") VALUES (?,?,?,'Asia/Shanghai',1,1"
                        + (',9' if deleted else '') + ')', (book_id, book_id, 'CNY'))

    def replay(self):
        if self.db.execute("SELECT value FROM db_meta WHERE key='income_categories_v1'").fetchone():
            return
        book = re_search(self.ensure, r'querySql\("([^"]+)"\s*,\s*\[DEFAULT_BOOK_ID\]\);'
                                      r'\s*const bookExists')
        existing = re_search(self.ensure, r'const existing = await db\.querySql\("([^"]+)"')
        book_exists = self.db.execute(book, ('book-default',)).fetchone() is not None
        has_income = self.db.execute(existing, ('book-default',)).fetchone() is not None
        if book_exists and not has_income:
            names = [name.strip().strip("'") for name in
                     re_search(self.seed, r'const names: string\[\] = \[([^\]]+)\]').split(',')]
            icons = [icon.strip().strip("'") for icon in
                     re_search(self.seed, r'const icons: string\[\] = \[([^\]]+)\]').split(',')]
            columns = re_search(self.seed, r"db\.insert\('categories', \{([\s\S]+?)\}\);")
            self.assertIn('book_id', columns, 'seed must scope categories to a book')
            for index, name in enumerate(names):
                values = {'id': 'income-' + icons[index], 'book_id': 'book-default', 'kind': 'income',
                          'name': name, 'name_key': name, 'icon_key': icons[index], 'sort_order': index,
                          'created_at_ms': 1, 'updated_at_ms': 1}
                keys = [token.split(':')[0].strip() for token in columns.split(',')]
                self.db.execute(f'INSERT INTO categories ({",".join(keys)}) VALUES ({",".join("?" for _ in keys)})',
                                tuple(values[key] for key in keys))
        self.db.execute("INSERT INTO db_meta (key, value) VALUES ('income_categories_v1','1')")

    def marker(self):
        return self.db.execute("SELECT value FROM db_meta WHERE key='income_categories_v1'").fetchone()

    def income_rows(self):
        return list(self.db.execute("SELECT name, icon_key, sort_order FROM categories"
                                    " WHERE book_id='book-default' AND kind='income' ORDER BY sort_order"))

    def test_guard_checks_default_book_exists(self):
        self.assertIn("SELECT id FROM books WHERE id=? AND deleted_at_ms IS NULL", self.ensure,
                      'ensureIncomeCategories must verify the default book exists before seeding')
        self.assertIn('if (bookExists && !hasIncome)', self.ensure,
                      'seeding must be gated on the default book existing')
        self.assertIn('await LedgerDatabase.seedLegacyIncomeCategories(db, Date.now())', self.ensure)

    def test_missing_default_book_writes_marker_without_seeding(self):
        self.book('book-legacy')
        self.replay()
        self.assertEqual(('1',), self.marker())
        self.assertEqual([], self.income_rows())
        self.replay()
        self.assertEqual(('1',), self.marker())
        self.assertEqual([], list(self.db.execute('PRAGMA foreign_key_check')))

    def test_soft_deleted_default_book_is_treated_as_missing(self):
        self.book(deleted=True)
        self.replay()
        self.assertEqual(('1',), self.marker())
        self.assertEqual([], self.income_rows())

    def test_present_default_book_seeds_defaults_once(self):
        self.book()
        self.replay()
        self.assertEqual([('工资', 'salary', 0), ('奖金', 'bonus', 1), ('兼职', 'sidejob', 2),
                          ('理财', 'investment', 3), ('红包', 'gift', 4), ('其他收入', 'other', 5)],
                         self.income_rows())
        seeded = self.income_rows()
        self.replay()
        self.assertEqual(seeded, self.income_rows(), 'marker must make seeding a one-shot decision')

    def test_existing_income_categories_are_left_alone(self):
        self.book()
        self.db.execute("INSERT INTO categories (id, book_id, kind, name, name_key, created_at_ms, updated_at_ms)"
                        " VALUES ('custom-income','book-default','income','年终奖','年终奖',1,1)")
        self.replay()
        self.assertEqual([('年终奖',)], list(self.db.execute(
            "SELECT name FROM categories WHERE book_id='book-default' AND kind='income'")))


def re_search(text, pattern):
    import re
    match = re.search(pattern, text)
    if match is None:
        raise AssertionError(f'pattern not found: {pattern}')
    return match.group(1)


if __name__ == '__main__':
    unittest.main()
