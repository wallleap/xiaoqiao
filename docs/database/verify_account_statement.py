"""Account statement entries CTE verification: rows and running balance must reconcile with v_account_balances."""
from pathlib import Path
import re
import unittest

from verify_expense_shares import ExpenseShareTests

ROOT = Path(__file__).resolve().parents[2]

_TOKEN = re.compile(r"'([^']*)'|\"([^\"]*)\"|`([^`]*)`|([A-Za-z_]\w*)")


def ts_string_value(expr, consts):
    """Evaluate a TypeScript string concatenation expression to its literal value."""
    parts = []
    for m in _TOKEN.finditer(expr):
        if m.group(1) is not None:
            parts.append(m.group(1))
        elif m.group(2) is not None:
            parts.append(m.group(2))
        elif m.group(3) is not None:
            parts.append(re.sub(r'\$\{(\w+)\}', lambda mm: consts[mm.group(1)], m.group(3)))
        elif m.group(4) in consts:
            parts.append(consts[m.group(4)])
    return ''.join(parts)


def statement_consts():
    """Extract the SQL branch constants from RdbAccountStatement.ets."""
    header = (ROOT / 'entry/src/main/ets/data/rdb/RdbAccountStatement.ets').read_text().split('export class', 1)[0]
    consts = {}
    for decl in re.finditer(r'const (\w+) = (.*?);\n', header, re.S):
        consts[decl.group(1)] = ts_string_value(decl.group(2), consts)
    return consts


def statement_cte():
    """Evaluate the exact `const cte = ...` assembly used by RdbAccountStatement.page()."""
    text = (ROOT / 'entry/src/main/ets/data/rdb/RdbAccountStatement.ets').read_text()
    consts = statement_consts()
    return ts_string_value(re.search(r'const cte = (.*?);\n', text, re.S).group(1), consts)


class AccountStatementTests(unittest.TestCase):
    def setUp(self):
        fixture = ExpenseShareTests()
        fixture.setUp()
        self.addCleanup(fixture.doCleanups)
        self.db, self.fixture = fixture.db, fixture
        self.cte = statement_cte()
        self.account_args = (lambda n: ('cash',) * n)(self.cte.count('?'))

    def rows(self, sql, args=()):
        return self.db.execute(sql, args).fetchall()

    def one(self, sql, args=()):
        return self.db.execute(sql, args).fetchone()

    def entry_rows(self, account):
        args = (account,) * self.cte.count('?')
        return self.rows(self.cte +
            " SELECT id,kind,delta_minor,transaction_id,title,balance_preserved,reconcile_status," +
            "bank_posted_date,balance_after FROM running ORDER BY sort_ms,id", args)

    def test_cte_covers_all_movement_sources_with_one_account_placeholder_per_branch(self):
        for marker in ['FROM account_movements', 'FROM v_expense_recoveries', 'FROM v_prepaid_events',
                       'FROM balance_adjustments', 'FROM expense_share_settlements']:
            self.assertIn(marker, self.cte)
        self.assertEqual(6, self.cte.count('?'))

    def test_share_settlements_flow_into_statement_and_running_balance(self):
        f = self.fixture
        f.shared_expense(tx='st1', paid=30000, self_share=10000, other_shares=(10000, 10000))
        f.settlement('s1', 'lin', tx='st1', amount=4000)
        f.settlement('s2', 'chen', tx='st1', amount=10000)
        f.settlement('s3', 'lin', tx='st1', direction='returned', amount=500)
        f.settlement('s4', 'lin', tx='st1', amount=1000, deleted_at_ms=9)
        rows = self.entry_rows('cash')
        settlements = [r for r in rows if r[1] in ('share_received', 'share_returned')]
        self.assertEqual({'s1', 's2', 's3'}, {r[0] for r in settlements})
        self.assertNotIn('s4', {r[0] for r in rows})
        self.assertEqual(['share_received', 'share_received', 'share_returned'], [r[1] for r in settlements])
        self.assertEqual([4000, 10000, -500], [int(r[2]) for r in settlements])
        self.assertEqual({'st1'}, {r[3] for r in settlements})
        self.assertEqual({'lin', 'chen'}, {r[4] for r in settlements})
        self.assertTrue(all(r[5] == 0 for r in settlements))
        self.assertTrue(all(r[6] == 'none' and r[7] == '' for r in settlements))
        view_balance = self.one('SELECT balance_minor FROM v_account_balances WHERE account_id=?', ('cash',))[0]
        self.assertEqual(view_balance, rows[-1][8])

    def test_statement_net_matches_view_balance_for_all_accounts(self):
        f = self.fixture
        f.shared_expense(tx='st1', paid=30000, self_share=10000, other_shares=(10000, 10000))
        f.settlement('s1', 'lin', tx='st1', amount=4000)
        f.settlement('s2', 'chen', tx='st1', amount=10000)
        f.settlement('s3', 'lin', tx='st1', direction='returned', amount=500)
        for account, in self.rows(
                'SELECT id FROM accounts WHERE deleted_at_ms IS NULL AND archived_at_ms IS NULL'):
            net = self.one(self.cte +
                ' SELECT COALESCE(SUM(CASE WHEN balance_preserved=0 THEN' +
                ' CAST(delta_minor AS INTEGER) ELSE 0 END),0) FROM entries', (account,) * self.cte.count('?'))[0]
            view = self.one('SELECT COALESCE(balance_minor,0) FROM v_account_balances WHERE account_id=?',
                (account,))[0]
            self.assertEqual((account, view), (account, net))


if __name__ == '__main__':
    unittest.main()
