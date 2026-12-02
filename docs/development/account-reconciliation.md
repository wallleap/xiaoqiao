# 账户对账与原始交易单号

2026-11-28，按账目能力扩展计划第 1 期（V20）实现。主机验证 `verify_reconciliation.py` 9 项数据层测试通过，随全量 `python3 -m unittest discover -s docs/database -p 'verify_*.py'`（146 项）全绿；`arkts_check` 对本轮编辑文件 0 错误。**未运行原生构建、设备测试或用户数据库迁移**。

## 交易来源

支出详情小票靠下新增「交易来源」区块，依次展示平台、原始交易单号、来源文件与文件行号：

- 原始单号从导入预览行 `import_rows.normalized_json` 的非空 `sourceId` 读取，按字符串保留前导零；仅真实外部编号显示复制按钮（系统剪贴板），内部账目 ID 不进入剪贴板。
- 文件行号使用 `import_rows.row_number`；历史元数据缺失或损坏时仍显示已知平台与行号，单号留空。普通手记账目只显示可用详情。
- 来源文件仅显示文件名，完整原始导入行、本机路径与内部指纹不进入小票。

## 账户流水对账

- 账户流水筛选菜单新增「对账状态」：全部／未核对／已核对。已核对行可显示简短标记与入账日；行级操作经侧滑组件长按菜单追加「核对」入口。
- 单笔核对 Sheet 展示账户、账本、原流水金额与交易日；银行入账日可空、可清除；未核对可「标记已核对」，已核对可「撤销核对」。入账日早于交易日仅作非阻断提示。
- 转账按转出端／转入端分别核对，两侧状态与日期独立；退款、报销、预付款实际资金流可核对；保留余额的导入流水可核对且余额策略不变；期初余额与余额校准仅提供只读信息。
- 账户筛选可切换「交易日期／银行入账日」，缺少入账日的记录仅在不限入账日时显示；范围内运行余额仍取完整资金时间线。

## 数据契约（schema 20）

新增 `account_reconciliations`：账户、来源账本、来源类型（`transaction`／`recovery`／`prepaid`）、来源业务 ID、资金侧、银行入账日、状态（`reconciled`／`needs_recheck`）、核对时间、核对时金额与币种、revision、软删除。

- 业务来源＋资金侧作稳定唯一键：编辑替换资金腿（先删后建）不丢失关联。
- 插入触发器校验来源与账本、账户、币种、金额一致，否则 `RECONCILIATION_SOURCE_MISMATCH`；身份字段（来源、金额、币种、核对时间等）更新即 `RECONCILIATION_IDENTITY_LOCKED`。
- 资金腿重建后按对账时快照判定：账户、币种、金额仍一致则保持 `reconciled`，否则自动转 `needs_recheck`；只改备注、标签、分类不触发重核。
- 账本物理删除级联清理本账本核对记录，共享账户的其他账本记录不受影响。

## 导出

CSV 与 XLSX 新增可选列「来源平台」「原始交易单号」，默认不勾选。XLSX 单号列按文本写入，保留前导零与长编号；CSV 保留原字符串。「账目 ID」列继续使用内部 ID。XLSX 列引用支持超过 26 列（AA/AB…）。

## V20 升级与备份

迁移链 V19 → V20；新库直接建全量 schema。`.xqbackup` 清单标记 schema 20，恢复入口允许旧 schema 2～19 完整包先在候选库升级再验证；失败保留原库。回滚范围为本次表、索引、触发器与版本标记。

## 改动文件

| 文件 | 核心变化 |
|---|---|
| data/rdb/RdbReconciliationRepository.ets | 对账上下文读取、核对／撤销写入与版本推进。 |
| data/rdb/ReconciliationSchema.ets | 由 SQL 生成，不手工维护。 |
| data/rdb/ReconciliationMigration.ets | V20 迁移、备份与版本标记。 |
| data/rdb/LedgerDatabase.ets | 版本链接入 V20。 |
| data/rdb/LocalLedgerBackup.ets | 恢复链接受 schema 20。 |
| data/backup/LedgerBackupPackage.ets | 完整包 schema 20 与旧包候选升级。 |
| data/rdb/RdbAccountStatement.ets | 流水查询带出对账状态与入账日，支持状态／日期种类筛选。 |
| domain/model/AccountStatement.ets | 对账筛选与状态字段。 |
| data/rdb/LedgerWorkspace.ets | `reconciliationContext`／`markReconciled` 接口。 |
| components/AccountDetailPage.ets | 状态筛选、日期种类切换、核对 Sheet。 |
| components/EntryDetailPage.ets | 交易来源区块与复制。 |
| components/LedgerSwipeActions.ets | 长按菜单「核对」入口。 |
| data/exchange/LedgerCsvExport.ets / LedgerXlsxExport.ets | 来源平台／原始单号列，XLSX 文本写入与 AA/AB 列引用。 |
| components/LedgerExportPage.ets | 新列标签。 |
| docs/database/schema-v20-reconciliation.sql | 表、唯一键与保护触发器。 |
| tools/generate-reconciliation-schema.py | Schema 常量生成器。 |
| docs/database/verify_reconciliation.py | 数据层验收（REC 场景）。 |

ETS 路径相对于 `entry/src/main/ets`。六语言 `element/string.json` 同步新增资源键。

## 手动验收（未执行，需设备）

筛选与分页组合无漏项重复（REC-06）、日期边界（REC-07）、编辑已核对流水后的状态翻转与版本冲突（REC-04）、旧备份恢复（REC-08）、复制单号与 XLSX 前导零（REC-01）。已知限制：账户流水入口的对账 UI 仅覆盖单账户流水页；账户页之外的聚合视图不显示核对标记。
