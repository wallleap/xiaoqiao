# 预计报销、凭证与 PDF 附件

2026-11-28，按账目能力扩展计划第 2 期（V21）实现。主机验证 `verify_reimbursement.py` 10 项数据层测试通过（含 PDF 附件路径与共享），随全量 146 项回归全绿；`arkts_check` 对本轮编辑文件 0 错误。**未运行原生构建、设备测试或用户数据库迁移**。

## 预计报销金额

- 新增／编辑支出时，「待报销」打开后显示可选「预计报销」金额输入；仅支出可用，上限为原实付（gross_minor），保存为 `expected_reimbursement_minor`。
- 预计金额是估算值：保存不产生资金腿、余额或预算变化；关闭待报销开关时保留估计值，再次打开恢复显示。
- 编辑语义：金额字段未动＝保留；清空字段＝显式清除（存 NULL）；输入＝设置。
- 支出详情「报销与退款」区域新增汇总卡：显示已报销、已退款合计与待报销金额。待报销 = max(0, min(预计−已报销, 实付−有效退款−有效报销))；预计留空时借用剩余可回款。实际报销到账高于预计时 toast 提示。
- 「记录报销／退款」和编辑已有回款共用同一个 Sheet。支持沉浸光感的设备使用详情页已准备的系统材质，其余设备用主题表面色。确认区底部留出 16 vp 加当前窗口手势区实测高度，打开和窗口尺寸变化时重新测量。卡片外的金额说明、备注标签和底部提示内收 8 vp，分类与成员卡片沿用原有外边界。

## 凭证类型与编号

- 每笔账目一个凭证类型（`voucher_type`：`unspecified`／`receipt`／`invoice`／`other`）与编号（`voucher_number`，自由文本），存储于 transactions。
- 编辑器凭证卡：类型行使用原生文字选择器（showTextPickerDialog），四个选项滚到首尾即停止（`canLoop: false`）。编号行使用文本输入。移除类型时使用原生确认对话框选择「保留／不保留编号」。
- 详情小票在商户／地址之后展示凭证类型与编号（有值时）。
- 导出标签双轨：`voucherTypeLabel`（中文口径，导出用）与 `voucherTypeResource`（`$r` 本地化，UI 用）。

## PDF 附件

- 记一笔的「凭证」卡片将「类型」「编号」与「PDF 附件」放在同组。编号输入框保留完整的无障碍名称「凭证编号」。
- 入口：编辑器附件区与详情页各一个「添加 PDF」按钮；系统 `DocumentViewPicker`（`fileSuffixFilters: ['pdf']`），与图片共用每笔 9 个附件上限、内容寻址去重与孤儿清理。
- 存储：`documents/<sha256>.pdf`（相对路径），MIME `application/pdf`；单文件上限 8 MiB（`MAX_PDF_ATTACHMENT_BYTES`），超限报错并保留输入。PDF 魔数（`%PDF-`）校验由资源层统一执行，坏文件报格式错误。
- 展示：首页、编辑器和详情复用带红色 PDF 字标的折角文件图标。编辑器和详情同时显示文件大小（B/KB/MB），编辑器可点击 X 删除。详情页点击 PDF 磁贴经 Preview Kit 打开系统预览（`canPreview` 预检 + `openPreview`），失败显示可恢复提示。
- 备份：`.xqbackup` 资源目录新增 `assets/documents`，打包／解包 staging 预建目录；`BackupZip.validPath` 白名单接受 `assets/documents/<sha256>.pdf`。同一 PDF 链接两笔账目共享一份文件，删除一笔不影响另一笔。

## 导出

CSV 与 XLSX 新增 5 个可选列：「预计报销」「凭证类型」「凭证编号」，并新增导出侧待报销计算列（`pendingReimbursementMinor`）；列定义复用同一份列表。XLSX 列引用支持 AA/AB。

## 数据契约（schema 21）

- `expected_reimbursement_minor INTEGER`：NULL 或（integer 且 BETWEEN 1 AND gross_minor 且 kind='expense'）。
- `voucher_type TEXT NOT NULL DEFAULT 'unspecified'`（CHECK 四值）、`voucher_number TEXT NOT NULL DEFAULT ''`。
- `db_meta` 记录 `reimbursement_schema_checksum`；`schema_migrations` 版本 21。
- 附件表无结构变化：`attachments.relative_path` 仅路径安全约束，PDF 走内容寻址目录与 MIME 校验，无需迁移已有数据。

## V21 升级与备份

迁移链 V20 → V21。`.xqbackup` 清单标记 schema 21；恢复入口允许旧 schema 2～20 完整包先在候选库升级再验证。回滚范围为本次列、约束与版本标记。

## 改动文件

| 文件 | 核心变化 |
|---|---|
| domain/model/ExpenseRecord.ets | `ExpenseCommand` 增加预计报销／凭证字段，VOUCHER_TYPES 与双轨标签。 |
| domain/model/EntryDetail.ets | 凭证展示字段。 |
| domain/model/LedgerAttachment.ets | PDF 路径／MIME 验证，`attachmentSizeLabel`。 |
| domain/model/LedgerSnapshot.ets | SavedLedgerEntry 增加 3 个导出／快照字段。 |
| data/rdb/RdbLedgerRepository.ets | 插入／更新写入三列。 |
| data/rdb/LedgerWorkspace.ets | entryDetail extras +3 列；`savePdfAttachment`、`addEntryDocuments`、`appendEntryAttachments` 重构、`discardUnpersistedAttachment` 按前缀推导目录。 |
| data/backup/LedgerResources.ets | PDF 魔数、`documents` 资源目录（put/remove/catalog）、8 MiB 上限。 |
| data/backup/BackupZip.ets | validPath 白名单 +documents PDF。 |
| data/backup/LedgerBackupPackage.ets | 两处 staging 预建 `assets/documents`。 |
| components/ExpenseEditor.ets | 预计报销输入、凭证卡、PDF 选择与磁贴。 |
| components/ExpenseRecoveryPanel.ets | 报销／退款汇总卡。 |
| components/EntryDetailPage.ets | 凭证展示、PDF 磁贴与 Preview Kit 打开。 |
| components/AttachmentAddButton.ets | 可配置图标。 |
| pages/Index.ets | `addDetailDocuments` 并接线。 |
| data/exchange/LedgerCsvExport.ets / LedgerXlsxExport.ets | 5 新列与待报销计算列。 |
| components/LedgerExportPage.ets | 新列标签。 |
| docs/database/schema-v21-reimbursement.sql | 列与约束。 |
| tools/generate-reimbursement-schema.py | Schema 常量生成器。 |
| data/rdb/ReimbursementSchema.ets / ReimbursementMigration.ets | 生成物与 V21 迁移。 |
| docs/database/verify_reimbursement.py | 数据层验收（VCH 场景 + PDF）。 |

ETS 路径相对于 `entry/src/main/ets`。六语言 `element/string.json` 同步新增 33 个资源键。

## 手动验收（未执行，需设备）

PDF 全链路（选择、取消、超限、坏文件、密码 PDF、打开、删除）、预计报销输入与汇总卡、凭证选择器与确认对话框、导出列勾选、旧包恢复。已知限制：PDF 显示名未持久化（V21 schema 无名称列），预览标题显示哈希文件名；VCH-06/07（损坏 PDF、缺 PDF 的 `.xqbackup` 恢复隔离）待设备侧验收。
