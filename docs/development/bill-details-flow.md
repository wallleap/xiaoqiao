# 账单明细闭环

## 2026-11-25：明细行左滑与长按

账单明细的账目行复用 LedgerSwipeActions：左滑显示编辑／删除，长按弹出上下文菜单；预付款相关行沿用首页的预付款操作菜单。编辑、删除与预付款操作均由 Index 注入（openDetail 编辑态、confirmDelete 二次确认、openPrepaidAction），预览模式禁用编辑，删除过程中禁用操作。页面通过 refreshToken 在删除或编辑后刷新，并在 reload 时收起已展开的滑动行。搜索结果页同样接入左滑、长按与同一组 Index 回调，reload 时收起滑动行。根据截图反馈，账单明细、账户明细与搜索结果统一改为与首页一致的独立卡片：16vp 内边距、16vp 圆角、`xq_comp_common_contrary` 背景，卡片间距 8vp；按天只保留日期头，不再把一天的账目包进一张大卡，避免左滑时外层卡片残留、按钮与内容错位。LedgerSwipeActions 保持原样，三页与首页完全一致。
