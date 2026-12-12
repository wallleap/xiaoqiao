"""Generate a field dictionary from the frozen first-release baseline DDL using an in-memory database."""
from pathlib import Path
import sqlite3

ROOT = Path(__file__).parent
DESCRIPTIONS = {
    'db_meta': '数据集标识与元信息；初始化由后续迁移器写入。',
    'schema_changes': '已自动应用的追加式结构变更标识与时间。',
    'currencies': '版本化币种定义，历史精度不可原地修改。',
    'fx_quotes': '追加保存的参考报价，不能覆盖历史账目快照。',
    'books': '账本及固定的统计本位币。',
    'accounts': '全局资金账户；不保存裸balance字段。',
    'categories': '账本内收入/支出分类树；父节点也能记账。',
    'tags': '账本内标签；group_name为可选分组名，空串表示未分组。',
    'merchants': '账本内商户字典，交易独立保存名称和地址快照。',
    'transactions': '用户账目；draft仅供原子写入过程使用，posted才可能进入业务视图。',
    'transaction_tags': '同账本标签关联。',
    'balance_adjustments': '初始余额、校准及补偿调整；发布后不可改写。',
    'account_movements': '账户本币实际收付；来源只能是账目或余额调整之一。',
    'fx_snapshots': '本笔账本折算或具体账户结算的金额对及汇率依据。',
    'budgets': '账本、币种与左闭右开日期区间的预算。',
    'budget_lines': '分类预算额度（含创建/更新时间与修订号），祖先汇总不用于相加得到总预算使用额。',
    'attachments': '不可变图片文件元信息；数据库不保存图片原件。',
    'transaction_attachments': '图片与账目的多对多关联、顺序和说明。',
    'import_profiles': '解析与映射配置，不存更新余额的隐含默认。',
    'import_batches': '导入确认、计数和提交状态；默认preserve。',
    'import_rows': '导入暂存行；交易反查使用transactions.import_row_id。',
    'account_reconciliations': '账户对账勾选记录，来源为账目、回款或预付款资金事件之一。',
    'book_deletion_balances': '账本物理删除时的账户余额证明与结转额（事务内临时表）。',
    'book_deletion_context': '账本物理删除上下文，仅在删除事务内存在一行。',
    'book_deletion_files': '账本删除后待清理的资源文件路径。',
    'book_deletion_merchants': '账本删除时候选清理的商户。',
    'book_deletion_resources': '账本删除时收集的资源路径。',
    'budget_nature_lines': '按消费性质分配的月预算额度。',
    'category_delete_balance_proof': '分类删除时的账户余额证明（事务内临时表）。',
    'category_delete_tx_proof': '分类删除时的交易金额证明（事务内临时表）。',
    'category_history': '已删除分类的完整路径快照，供历史账目显示。',
    'category_history_nodes': '已删除分类快照中的祖先节点。',
    'category_references': '账目可引用的分类键（含已删除分类的历史快照）。',
    'expense_category_lines': '支出拆分到多个分类的明细行。',
    'expense_line_check': '支出拆分写事务末尾的跨行封口检查。',
    'expense_recoveries': '支出关联的报销/退款回款。',
    'expense_recovery_allocations': '回款在拆分明细行上的分配。',
    'expense_share_allocations': '分摊成员在拆分明细行上的分配。',
    'expense_share_check': '分摊写事务末尾的跨行封口检查。',
    'expense_share_members': '一笔支出的分摊成员及应摊金额。',
    'expense_share_refund_allocations': '退款在分摊成员上的分配。',
    'expense_share_settlements': '分摊成员的收款/还款结算。',
    'fx_transfer_details': '跨币种或部分转账的本金、手续费与到账明细。',
    'imported_balance_snapshots': '导入的历史余额快照，不改变当前余额。',
    'installment_check': '分期写事务末尾的跨行封口检查。',
    'installment_payment_allocations': '还款在分期期次上的本金分配。',
    'installment_periods': '分期计划的各期应还本金与手续费。',
    'installment_plans': '信用卡等账户的分期计划。',
    'prepaid_allocations': '预付款消费/退款在资金事件上的分配。',
    'prepaid_cleanup_balances': '空预付款项目清理时的余额证明（事务内临时表）。',
    'prepaid_cleanup_context': '空预付款项目清理上下文。',
    'prepaid_cleanup_resources': '预付款清理时收集的资源路径。',
    'prepaid_cleanup_transactions': '预付款清理时待删除的关联账目。',
    'prepaid_event_attachments': '预付款事件的图片附件。',
    'prepaid_events': '预付款充值、消费、退款等事件。',
    'prepaid_projects': '预付卡/会员等预付款项目。',
    'recurring_amount_segments': '周期规则按生效日调整的金额段。',
    'recurring_check': '周期规则写事务末尾的跨行封口检查。',
    'recurring_occurrences': '周期规则展开的各期次及处理状态。',
    'recurring_rule_deletion_context': '周期规则删除上下文。',
    'recurring_rule_tags': '周期规则模板标签。',
    'recurring_rules': '周期记账规则模板；可选保存商户、商户名称快照与地址，供生成账目使用。',
    'spending_natures': '账本内消费性质（生存保障、体验享受等）。',
    'transfer_details': '同币种转账的转出/转入账户与手续费明细。',
}
VIEWS = {
    'category_closure': '递归计算分类祖先/后代及depth，含自身；只有parent_id一套真相。',
    'v_posted_transactions': '已发布、未删除且所属导入批次已提交的可见账目。',
    'v_effective_movements': '计入资产且apply的可见交易资金变动，加已发布余额调整。',
    'v_account_balances': '全局账户各自币种下的余额，包含已归档但未删除账户。',
    'v_book_totals': '按账本/本位币汇总收支，转账本金不计收支。',
    'v_budget_usage': '按直接账目累计预算支出，不累加父子分类行。',
    'v_budget_line_usage': '单个分类额度包含后代支出的使用额。',
    'v_net_assets_by_currency': '仅累计账户级计入总资产的账户，按币种分组，不做隐含跨币换算。',
}

def render():
    db = sqlite3.connect(':memory:')
    try:
        db.executescript((ROOT / 'schema.sql').read_text())
        out = ['# 首测冻结基线字段字典（生成文件）', '',
               '依据 [schema.sql](schema.sql) 生成；不要手动维护重复字段定义。', '',
               '生成命令：`python3 docs/database/render_reference.py`。这仅执行纯内存SQLite，不操作应用数据库。', '',
               '金额`*_minor`为精确整数最小单位；时间戳`*_ms`为毫秒；JSON字段由域层按版本解析，DDL不依赖JSON1。', '',
               '外键列下方逐列列出引用；多列联合外键必须结合SQL整体阅读。CHECK、触发器和唯一索引以SQL为准。', '']
        names = [r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name")]
        assert set(names) == set(DESCRIPTIONS)
        for name in names:
            out += [f'## {name}', '', DESCRIPTIONS[name], '', '| 字段 | 类型 | 必填 | 默认 | 外键 |', '| --- | --- | --- | --- | --- |']
            foreign = {}
            for r in db.execute(f'PRAGMA foreign_key_list("{name}")'):
                foreign.setdefault(r[3], []).append(f'{r[2]}.{r[4]}')
            for _, col, typ, notnull, default, pk in db.execute(f'PRAGMA table_info("{name}")'):
                label = col + ('（主键）' if pk else '')
                out.append(f'| {label} | {typ} | {"是" if notnull or pk else "否"} | {default if default is not None else "—"} | {", ".join(foreign.get(col, [])) or "—"} |')
            out += ['']
        out += ['## 派生视图', '', '| 视图 | 含义 |', '| --- | --- |']
        for name, meaning in VIEWS.items():
            out.append(f'| {name} | {meaning} |')
        assert not db.execute('PRAGMA foreign_key_check').fetchall()
        (ROOT / 'schema-reference.md').write_text('\n'.join(out) + '\n')
        print(f'Generated schema-reference.md: {len(names)} tables, {len(VIEWS)} views')
    finally:
        db.close()

if __name__ == '__main__':
    render()
