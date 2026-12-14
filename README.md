# 小巧记账

小巧记账是一款用 ArkTS 开发的 HarmonyOS 记账应用。可以在不同账本里记录日常收支和转账，按账户查看余额，按月份、分类和预算回顾消费。基础记账可离线使用，云备份和同步可按需开启。

## 功能

- 在多个账本记录支出、收入和转账，管理分类与标签，按流水或日历查看账目。
- 管理资产和负债账户，核对余额，查看预算进度、收支趋势和分类统计。
- 处理多币种账目、周期记账、信用分期、拆分类、分摊和报销。
- 导入通用 CSV、Excel 以及已适配的支付宝、微信等账单，按日期范围导出账目，或通过本地文件、WebDAV 和华为云空间备份与恢复。

## 应用截图

| 账本首页 | 金额键盘 | 记账详情 | 收支统计 |
| --- | --- | --- | --- |
| <img src="imgs/ledger-home.jpg" alt="账本首页" width="210"> | <img src="imgs/expense-keypad.jpg" alt="记账金额键盘" width="210"> | <img src="imgs/expense-details.jpg" alt="记账详情表单" width="210"> | <img src="imgs/statistics.jpg" alt="月度收支统计" width="210"> |

| 资产账户 | 账目日历 | 收支分类 | 子分类 |
| --- | --- | --- | --- |
| <img src="imgs/accounts.jpg" alt="资产与账户列表" width="210"> | <img src="imgs/transaction-calendar.jpg" alt="账单明细日历" width="210"> | <img src="imgs/categories.jpg" alt="收支分类管理" width="210"> | <img src="imgs/subcategories.jpg" alt="餐饮子分类管理" width="210"> |

| 账本管理 | 汇率转换 | 账目导入 | 备份与恢复 |
| --- | --- | --- | --- |
| <img src="imgs/book-management.jpg" alt="多账本管理" width="210"> | <img src="imgs/exchange-rates.jpg" alt="多币种汇率转换" width="210"> | <img src="imgs/transaction-import.jpg" alt="账目导入来源选择" width="210"> | <img src="imgs/backup-and-restore.jpg" alt="备份与恢复选项" width="210"> |

## 开发

用 DevEco Studio 打开仓库根目录，同步项目依赖后选择 `entry` 模块运行。需要在设备上运行时，请在本地配置对应的开发签名。

使用以下命令运行主机检查与版本校验。

```bash
node tools/run-host-checks.mjs
node tools/version.mjs --check
```

可参阅[数据库结构和兼容规则](docs/database/README.md)、[账单导入与导出](docs/development/import-export.md)和[版本管理与 CI 发布](docs/versioning.md)。
