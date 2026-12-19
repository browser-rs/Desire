# v0.9.43 规划稿（2026-12-19）—— 改得稳 · 清得净 · 带得走

> **状态**：**已发版（2026-12-19，tag `v0.9.43` → `1764c0c5` / 构建 684）**。八主题八项 + 先行悬浮球打开形式 + 追加 UI 反馈修复已落地；发版闸门回执 `d4ff96af`（Release 增量构建零警告 + 冒烟 48/48）、harness **9333/0**、本地化 **10071** 键、What's New **49** 条最新 0.9.43、Apple Development 双架构 Release 各 0 警告并已上传回验；详见 §16 实施记录与 §17 发版记录。规划基线：`main` / `aebfb559`（v0.9.42 已发版，tag `v0.9.42` → `02cbab71` / 构建 **683**，闸门回执 `74d17a5d`，harness **9197/0**，本地化 **9865** 键，What's New **48** 个版本记录最新 0.9.42，双架构 Release 各 0 警告）。v0.9.42 之后 `main` 已先行落地两项未发版提交：`bf4f0699` 悬浮球打开形式 + `aebfb559` 其 Core/E2E 测试（规划基线 harness **9209/0**、本地化 **9887** 键、定向 `ball-open-modes` **18/18**、Debug 构建 **0 警告**）；本稿把该项登记为「先行已落地项」并入 v0.9.43 发版内容（§9）。
> **主题**：八个产品主题全部覆盖，每主题至少一项新规划项，并在 ③ 追加已落地先行项：**⑧ 运营 P-15 运营帖文案修订历史与安全恢复（P0 旗舰）+ ① 浏览器基础 B-14 扩展更新前快照、差异预览与确认回滚 + ② Agent A-14 审批历史审计包导出与只读核验 + ③ 融合 F-14 DPP Studio 校验修复建议与安全草稿补丁（并含先行已落地「悬浮球打开形式」）+ ④ 自动化 W-15 定时任务配置版本历史与安全回滚 + ⑤ VideoPro V-15 代理缓存清理策略与安全清理计划 + ⑥ ImagePro I-14 自定义图像模板库与 `desire-image-templates/1` 迁移包 + ⑦ 办公 O-16 PDF 文档属性/批注/附件清理副本**。
> **参考与取项**：承接 [ROADMAP-0.9.42-PLAN.md](ROADMAP-0.9.42-PLAN.md) §12.3 候补池、[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) 及各主题源码的重新 grep/读码复核（见各项 §N.2）。历史分析报告（`ANALYSIS-*`、`IMPROVEMENT-ANALYSIS-*`、`OPERATIONS-*`）只作取项方向辅助参考，不是事实结论或范围约束；合理候选不因本版未取而丢弃，继续留在候补池按迭代完善。
> **核实先于规划**：已逐项重新核对现有实现，剔除「看起来缺、实际已有」的候选：扩展更新/手动编辑入口已有 `MSExInstaller.install`、`PluginResources.importPackage`、`PluginStore.update`；审批历史已有 `ApprovalHistoryEntry`/`ApprovalPolicyStore.history`（≤200）与解释字段，只是没有筛选/审计包/核验；DPP Studio 已有结构化校验诊断与只读动作计划（F-04），只是没有修复建议/安全草稿补丁；定时任务已有配置持久化与运行历史归档（W-12），只是没有配置版本历史；VideoPro 已有代理 manifest/有效性/单条删除/clearAll 与磁盘用量，只是没有策略化清理计划与保护；ImagePro 已有字体内置模板与预设包（I-11），只是没有自定义文档模板/模板包；PDF 已有只读预检（O-10）与涂黑校验，只是没有属性/批注/附件清理副本；运营帖已有指标历史与发布尝试/审计包（P-14），只是没有文案修订历史；悬浮球打开形式已在 `main` 完成（§9）。本版只补这些跨版本/跨快照/策略/修复/清理的真实缺口，不重复既有 Store/格式/队列。
> **不做**：不新增同步域或后端 19 域白名单变更；不新增 Agent 工具名（`toolDefs` 保持 **351**，不改 `agent-eval` 用例数）；不新增 Rust 提取器/sidecar 命令；不做真实平台登录/公开发布/回复/联网自动巡检（E2E 只用 loopback 假端点/本地临时样本）；不改 Office/VideoPro/ImagePro 底层渲染/编码/合成引擎；不原地清理、覆盖或删除用户源文件/源工程/源文档；不重开 App Sandbox；不新增后台轮询；不恢复已硬删的帖子或任务；不触碰 `/Applications/Desire.app`、不要求前台/授权窗/守屏。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-15** 运营帖文案修订历史与安全恢复 | P0 旗舰，承接 P-14/OPS-2/3 | M–L | `PromotionPostRevisionCore/Store/Service/Sheet` + 本地非同步修订时间线（编辑字段快照、hash 去重、10/帖·200 总上限）+ diff 预览 + 仅非已发布帖确认恢复 + 桥/快照 |
| ① 浏览器基础 | **B-14** 扩展更新前快照、差异预览与确认回滚 | 承接 B-12/B-13、`MSExInstaller`/`PluginStore`/`PluginResources` | M–L | `PluginHistoryCore/Service/Sheet` + 更新/手改前快照（`plugin.json`+`meta.json`+资源树、3 代/插件、总量上限）+ 权限/版本/文件 diff + 确认回滚/失败回滚 + 桥/快照 |
| ② Agent 基础 | **A-14** 审批历史审计包导出与只读核验 | 承接 A-01、`ApprovalHistoryEntry`/`ApprovalPolicyStore`、P-14 包模式 | M | `ApprovalHistoryAuditCore/Service/Sheet` + 脱敏条目白名单（仅 decisionClass/原因码/策略上下文，不含原始自由文本/参数）+ `approval-history-audit/1` + manifest/entriesSHA + 只读 verify + 桥/快照 |
| ③ 融合 | **F-14** DPP Studio 校验修复建议与安全草稿补丁（**并含先行已落地「悬浮球打开形式」**） | 承接 F-04/F-13、`DPPStudioValidationCore` | M | `DPPStudioRepairCore/Service` + 诊断→建议映射（唯一自动修复仅安全规范化，其余只提示）+ 内存草稿补丁 + 重校验 + Studio UI/桥/快照；§9 记录已落地悬浮球打开形式 |
| ④ 自动化 | **W-15** 定时任务配置版本历史与安全回滚 | 承接 W-12、`AgentScheduler` 配置写入面 | M–L | `TaskConfigHistoryCore/Store/Service/Sheet` + 每任务配置快照（排除运行态字段与 webhook 密钥、5/任务·200 总上限）+ diff + 确认回滚（保留实时字段/当前密钥）+ 桥/快照 |
| ⑤ VideoPro | **V-15** 代理缓存清理策略与安全清理计划 | 承接 `ProxyMediaStore`、`DiagnosticGC` 双闸门模式 | M | `ProxyCacheCleanupCore/Service/Sheet` + 策略（预算/年龄/孤儿/失效）+ 在用地保护（打开编辑器/生成中）预览 + 确认清理/失败逐项回执 + 桥/快照 |
| ⑥ ImagePro | **I-14** 自定义图像模板库与 `desire-image-templates/1` 迁移包 | 承接 I-11 预设包、`ImageEditorTemplate`、文档层 API | M–L | `ImageTemplateCore/Store/Service/Sheet` + 自定义模板（尺寸+背景可选+起始文字/形状/调整层）+ 模板包导出/冲突预览/应用 + 新文档入口 + 桥/快照 |
| ⑦ 办公能力 | **O-16** PDF 文档属性/批注/附件清理副本 | 承接 O-10/O-14、`PDFPreflightService`、PDF 输出守卫 | M–L | `PDFCleanupCore/Service/Sheet` + 只读预览计数（不返回正文/值/附件名）+ 新文件清理副本（元数据/批注/附件/可选表单/大纲）+ 回读+raw sentinel 校验 + 桥/快照 |
| ③ 先行已落地 | **悬浮球打开形式** | 已提交 `bf4f0699` + `aebfb559` | 已完成 | 5 种单击打开形式 + 经典触盘默认 + 长按兜底全能力盘 + 设置/桥/三语/18 项 E2E |

### 0.2 范围守卫与容量裁剪

- **必做**：八主题各一项新规划项（共 8 项，P-15 为 P0 旗舰）+ §9 先行已落地悬浮球功能随版发版；每项含 Foundation-only Core（尽量进 harness）、定向 E2E、相关回归、三语/AX、桥文档/快照；共享文件按项拆 hunk 独立提交。
- **容量不足裁剪顺序（固定、不半交）**：`O-16 → I-14 → V-15 → W-15 → F-14 → A-14 → B-14 → P-15`。P-15 除非第 0 天核验失败，否则不裁；被裁条目整项顺延到候补池并在 §14 记录，不留下半截桥/半截 UI/半截迁移/半截清理。
- **明确不做**：不改变同步域/后端白名单；不新增 Agent 工具名或评估用例；不新增 Rust 提取器；不引入真实平台登录/自动发布/自动回复/模型调用；不把历史/模板/审计包变成自动执行通道；不清理/改写/删除源文件、源工程、源文档、源帖子、源任务；不写密钥/正文/页面值/附件名/批注内容到历史或预览/导出包；不引入第二套队列/包格式/渲染引擎。
- **数据安全**：所有新增持久字段 Optional + 手写 `decodeIfPresent`/`encodeIfPresent`（历史文件、meta、模板值）；清理/恢复类输出必须新文件/临时路径 + 回读校验 + 原子移入，失败清理并保持源不变；覆盖已有输出必须显式 `overwrite:true` / `confirm:true`；webhook token/signing secret、页面输入值、原始自由文本 decision、附件名/批注内容等敏感内容不进入历史/审计包/快照。

### 0.3 已拍板/默认决策（未获回复时按默认执行）

- **D1（范围与提交）**：八主题八项新规划项 + 先行悬浮球项；每项独立 commit；共享文件（`AutomationServer.swift`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、docs 等）按项拆 hunk，不把无关改动捆一起；先行悬浮球已提交 `bf4f0699`/`aebfb559`，不再重做（发版时纳入 CHANGELOG/What's New）。
- **D2（P-15 帖子修订）**：只在本地非同步历史文件 `promotion.postRevisions` 记录编辑字段快照（`title/body/plannedFor/variantLabel/evidenceRefs`）；每帖 ≤10 版、全局 ≤200 版、正文 ≤256KB（超过跳过历史且不阻塞编辑）；`updatePost` 改前/改后去重捕获、`savePost` 初始版、`markPublished` 仅在内容变化时捕获；恢复必须 `confirm:true` 且只允许 `idea/draft`（已发布帖只读查看），恢复只写编辑字段并保留 `platform/status/url/publishedAt/metrics/metricHistory/goalID/campaignID/createdAt`；`removePost` 清该帖历史；不触碰 attempts/journal/审批/节奏/网络。
- **D3（B-14 扩展回滚）**：快照在覆盖前原子写入 `StorageRoot/plugin-history/<pluginID>/<entryID>/{meta.json,plugin.json,resources/}`，含旧 Plugin 配置与资源树；每插件 ≤3 版、单快照资源 ≤`PluginResources.sizeCapBytes`（50MB）、全局 ≤256MB/120 条；更新（`MSExInstaller` zip/Safari 两路）与手动保存前先捕获，捕获失败中止覆盖（`history-write-failed`，零覆盖）；恢复确认后先捕获 `before-restore`，资源目录临时换入/失败恢复；保留当前 `id/createdAt/isEnabled/pinned`，可选授权按 `ExtensionCapabilityCore.sanitizeGranted` 重过滤；移除插件清其历史；不联网。
- **D4（A-14 审批审计）**：只从 `ApprovalPolicyStore.history`（≤200 条，最新在前）生成脱敏条目；原始 `decision` 自由文本（可能含 hook 文案）**不输出**，只输出稳定 `decisionClass`（`allowed/denied/held/other`，按受控前缀/关键词归一）+ `source` 白名单/截断 + `explanation` 的固定枚举字段；过滤窗口默认最近 30 天/最大 366 天、按 `toolName/decisionClass/source/host` 可选；包 schema `approval-history-audit/1`（`audit.json`/`audit.md`/`manifest.json` + `entriesSHA256` + 只读 verify）；导出/校验不修改历史/规则/审批状态，不触发任何网络；新目录临时写+回读+原子改名，不覆盖已有目录。
- **D5（F-14 Studio 修复建议）**：只把 `DPPStudioValidationCore` 的稳定诊断 code/path 映射为确定性建议；**自动可应用**仅限无歧义草稿规范化：`adapter.name` 首尾空白、`adapter.hosts` 空白项/首尾空白、`adapter.pathPrefixes[]` 首尾空白与缺失前导 `/` 补 `/`；空值/占位符/选择器/动作计划/重复名等只给建议不自动改；`apply` 只返回内存中的 patched draft（`name/hosts/pathPrefixes` + 重新校验的 Report），不写 adapter/store/页面、不安装、不联网；Studio UI 仅“应用安全修复”更新本地草稿字段并重新校验；桥端点只读/无写。
- **D6（W-15 任务配置历史）**：本地非同步历史（`agent.taskConfigHistory`）按任务 ID 记录配置快照；每任务 ≤5 版、全局 ≤200 条、prompt ≤64KB（超过跳过历史不阻塞配置保存）；`AgentScheduler.save()` 集中比较配置 hash 捕获（运行态/密钥字段变化不产生新版本），移除任务即清其历史；快照排除运行态字段（`lastFiredAt/lastTriggeredAt/lastResult/lastBudgetNoticeDay/pendingSince`、`trigger.lastSkipReason`）和 webhook 密钥（`token/signingSecret/previousSigningSecret/previousSecretExpiresAt`）；恢复必须 `confirm:true`，保留当前任务 ID/createdAt/运行态字段和当前 webhook 密钥（仅当恢复后的 trigger 仍为 webhook；缺密钥只 warning `webhook-secret-missing`），恢复前先校验链/依赖环（复用 `TaskDAGCore`）并捕获 `before-restore`；不改运行记录/队列/触发中心状态（成功后 `TaskTriggerCenter.reload()`）。
- **D7（V-15 代理缓存清理）**：只处理 `StorageRoot/VideoProProxies` 下普通文件与 `ProxyMediaStore` manifest；策略字段 `maxBytes`（默认 2GB，范围 64MB–64GB）、`maxAgeDays`（默认 30，0=关闭年龄项）、`removeOrphans`（默认 true）、`removeStale`（默认 true）；保护当前打开编辑器的素材代理与 `states == .generating` 目标；失效（源缺失/源 mtime/大小变化）与孤儿可清；超预算按代理文件 mtime 最旧优先淘汰；不跟随符号链接、不删源文件、不触碰导出/工程；先只读预览，`apply` 必须 `confirm:true` 且重算计划/逐项回执（失败不中断其它项）；清理后更新 manifest 并通知 `.videoProProxyChanged`。
- **D8（I-14 图像模板）**：自定义模板本地保存（`image.documentTemplates`），字段：名称（1–80）、宽/高（1…32768；新建时仍受 `LargeImageGuard` 100MP 确认/250MP 拒绝约束）、可选背景色（`#RRGGBB`，应用时复用现有 fill 路径，不做新渲染）、起始层最多 12 个且仅 `ImageTextSpec`/`ImageShapeSpec`/`ImageAdjustParams`（含可选 filter 枚举），禁止位图/路径/外链；模板包 schema `desire-image-templates/1` ≤1MB、最多 50 项；导入先预览（无效整包拒绝、同名冲突 `rename/skip/replace`，`replace` 需 confirm），应用只改模板 Store（不碰当前文档/工程）；“从当前文档存为模板”只捕获可编辑文字/形状/调整层，像素/图片层跳过并返回 warning；内置 8 模板不改。
- **D9（O-16 PDF 清理副本）**：只处理未加密/未锁定的 `.pdf`；选项 `removeMetadata`（默认 true）、`removeAnnotations`（默认 true，默认保留 Widget/表单域）、`removeFormFields`（默认 false，需显式开启，清除 Widget 后表单不可填）、`removeAttachments`（默认 true）、`removeOutline`（默认 false）；输出必须是新 `.pdf`，源文件字节/mtime 不变；默认拒绝覆盖已有输出（`overwrite:true` 才替换，临时写到备份/回滚）；签名域存在只警告 `signature-invalidated`，不修复签名；回读校验页数/页框/旋转/文本页与文本量、元数据清空、目标批注计数 0、`EmbeddedFiles` 0、raw 字节无哨兵元数据/批注/附件内容；不返回页面正文/字段值/附件名/批注内容到预览/桥/日志。
- **D10（验证与发版）**：功能落地时跑自身定向 E2E + 相关回归 + harness；不每项全量 190/agent-eval；`tests/run.sh` 含本地化/约定/路由/定向登记/What's New 校验；发版由用户明确说「发」后按 `docs/VERSION-PLANNING.md` §5 执行 `release-gates.sh` + `release.sh` 本地双架构 Apple Development 签名；构建/发版期间不改仓库不并发测试；先行悬浮球 `ball-open-modes` 已 18/18（未再改动则不重跑）。

### 0.4 开放问题（不阻塞按默认开工）

1. P-15 每帖保留 10 版/全局 200 版是否合适（默认 10/200；正文 >256KB 跳过历史，是否改为截断不默认）；已发布帖只读不恢复（避免本地/平台内容分叉）。
2. B-14 快照是否连“权限扩大前”自动保存（默认每次覆盖都保存，最多 3 代；补丁资源 50MB 与总 256MB 上限）；恢复是否保留当前启用状态（默认保留，避免意外重新启用已停用扩展）。
3. A-14 审批审计包的 decisionClass 是否需要记录原始 decision 的截断安全文本（默认不记录，只留分类/原因码，避免 hook 文案泄漏）；source 未知值是否归一为 `other`（默认是）。
4. F-14 自动修复是否扩展到 `view-item-empty`/`field-selector-empty`（默认不：这些需要真实选择器，无法安全猜测）；只做 name/hosts/pathPrefixes 规范化和建议提示。
5. W-15 定时任务删除是否支持从历史恢复（默认不支持，删除即清历史，避免复活已删任务与运行记录错配）；webhook 密钥是否进入快照（默认不进入，恢复时保留当前密钥）。
6. V-15 旧代理没有真实 `lastUsed`，超预算按代理文件 mtime 最旧优先而非真实访问 LRU；是否需要新增 lastUsed 字段（本版不加，保留兼容）。
7. I-14 模板是否包含不透明/文字层以外的像素层（默认不含，只保留可再编辑的文字/形状/调整层）；模板包是否含缩略图（默认不含，保持纯文本 JSON 可校验）。
8. O-16 PDF 清理是否需要保留表单域默认值（默认保留 Widget；`removeFormFields:true` 才清除）；PDF 元数据/附件清理依赖 PDFKit/CGPDF 重写能力，先做 §11.3 第 0 天 Go/No-Go。

---

## 1. ⑧ 运营 P-15：运营帖文案修订历史与安全恢复（P0 旗舰，M–L）

### 1.1 用户场景

运营同学在运营工作台反复改一条选题/草稿的标题、正文、计划发布时间、A/B 变体标签和证据引用；有时误覆盖一段文案，或想对比“上周定稿版”和当前版，却只能看到当前行；现有 `metricHistory` 只记指标快照，不保存文案历史。用户需要本机按帖查看修订时间线、对比当前字段变化、确认恢复旧版文案；恢复不能改变发布状态/URL/发布时间/指标，也不能影响发布尝试、审批或平台动作。已发布帖子只允许只读查看（避免本地内容与平台实际内容分叉）。

### 1.2 现状依据（2026-12-19 `main` `aebfb559` 复核）

- **EXISTS**：`PromotionPost` 定义 `id/goalID/campaignID/variantLabel/platform/title/body/status/url/publishedAt/plannedFor/metrics/metricHistory/evidenceRefs/createdAt/updatedAt`（`Features/Promotion/PromotionPost.swift:150-220`）；`metricHistory` 只追加指标快照（`:109-148`）；`PromotionPost` 对后加字段手写 `decodeIfPresent` 兼容旧 JSON（`:217-220`）。
- **EXISTS**：`PromotionStore.savePost` 插入新帖并 `persistPosts`；`updatePost` 直接覆盖 `platform/title/body/status/url/plannedFor/campaignID/variantLabel/evidenceRefs/goalID` 后写 `updatedAt`（`Features/Promotion/PromotionStore.swift:149-229`）；`markPublished` 覆盖 `status/publishedAt/url`（`:231-241`）；`removePost` 硬删并写 tombstone（`:277-281`）；`posts` 持久化在 `DiskStore` 的 `postsKey`（`:48-52,964`）；`recordMetrics` 只处理指标（`:243-275`）。
- **EXISTS（可复用模式）**：本地非同步历史存储+脱敏条目+prune/dedupe 已有 `PromotionIdentityHistoryCore/Store`（`Features/Promotion/PromotionIdentityHistoryCore.swift:6-10,44-67,139-260`；`PromotionIdentityHistoryStore.swift:9-35`）；历史回滚前捕获/校验/确认恢复模式见 `FilterListHistoryCore/Service`（`Features/ContentBlocking/FilterListHistoryCore.swift:143-206`；`FilterListHistoryService.swift:104-155`）；发布审计包/校验模式已有 P-14（`PromotionPublicationAuditCore.swift:10-11,141-146`；`PromotionPublicationAuditService.swift:9-164`）；`SyncPromotion.swift` 同步枚举只覆盖既有实体，本地新文件不触同步域（`Features/Sync/SyncPromotion.swift:15-17,22-37`）。
- **MISSING**：全仓无 `PromotionPostRevision*`/文案 revision 模型或历史文件；无 `updatePost`/`markPublished` 前/后捕获；无修订 diff/恢复接口；桥只有 `/promotion/post`（save/update）与 `/promotion/post/remove`（`App/AutomationServer.swift:1345,1358`）；`PromotionView` 帖子操作只有复制/删除/回收站（`Features/Promotion/PromotionView.swift:1371-1514`），无修订入口、Sheet 或快照。

### 1.3 设计契约

**新增 Foundation-only `Features/Promotion/PromotionPostRevisionCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum PromotionPostRevisionCore {
    static let schema = "promotion-post-revisions/1"
    static let maxPerPost = 10
    static let maxTotal = 200
    static let maxBodyBytes = 256_000
    static let maxTitleCharacters = 300
    static let maxEvidenceRefs = 32

    enum Reason: String, Codable, Equatable, Sendable {
        case create, edit, publish
        case beforeRestore = "before-restore"
        case restore
    }

    struct Snapshot: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var postID: UUID
        var capturedAt: Date
        var reason: Reason
        var title: String
        var body: String
        var plannedFor: Date?
        var variantLabel: String?
        var evidenceRefs: [String]?
        var contentHash: String   // SHA-256(规范化 JSON of 编辑字段)
        var bodyBytes: Int
    }

    struct HistoryFile: Codable, Equatable, Sendable {
        var version: Int
        var entries: [Snapshot]
    }

    struct Diff: Equatable, Sendable {
        var changedFields: [String]      // title/body/plannedFor/variantLabel/evidenceRefs
        var titleChanged: Bool
        var bodyChanged: Bool
        var plannedForChanged: Bool
        var variantLabelChanged: Bool
        var evidenceChanged: Bool
        var bodyCharDelta: Int
        var evidenceAdded: Int
        var evidenceRemoved: Int
        var identical: Bool
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case postNotFound = "post-not-found"
        case revisionNotFound = "revision-not-found"
        case invalidRevision = "invalid-revision"
        case confirmRequired = "confirm-required"
        case publishedReadOnly = "published-read-only"
        case bodyTooLarge = "body-too-large"
        case writeFailed = "write-failed"
        case restoreFailed = "restore-failed"
        case corruptHistory = "corrupt-history"
    }

    static func snapshot(of post: PromotionPost, reason: Reason,
                         now: Date = Date()) -> Result<Snapshot, Failure>
    static func record(_ snapshot: Snapshot, into entries: [Snapshot]) -> [Snapshot]
    static func prune(_ entries: [Snapshot]) -> [Snapshot]
    static func entries(for postID: UUID, in entries: [Snapshot], limit: Int = maxPerPost) -> [Snapshot]
    static func diff(post: PromotionPost, snapshot: Snapshot) -> Diff
    static func canRestore(post: PromotionPost) -> Failure?
    static func apply(_ snapshot: Snapshot, to post: PromotionPost,
                      now: Date = Date()) -> Result<PromotionPost, Failure>
    static func contentHash(title: String, body: String, plannedFor: Date?,
                            variantLabel: String?, evidenceRefs: [String]?) -> String
}
```

- `snapshot` 只取值 `title/body/plannedFor/variantLabel/evidenceRefs`（编辑字段白名单）；`body` UTF-8 字节 > `maxBodyBytes` 返回 `.bodyTooLarge`，标题 > `maxTitleCharacters` 或证据 > `maxEvidenceRefs` 同样拒绝；不包含 `platform/status/url/publishedAt/metrics/metricHistory/goalID/campaignID`。
- `record`：同帖最新条目 `contentHash` 相同则跳过（不追加重复）；新条目插到最前（同帖内按 `capturedAt` 新→旧）；`prune` 先每帖保留最新 `maxPerPost`，再全局按 `capturedAt` 保留最新 `maxTotal`。
- `apply` 仅当 `post.status != .published` 且 snapshot.postID == post.id、snapshot 字段通过长度校验时，替换上述 5 个编辑字段并把 `updatedAt = now`；其它字段原样保留；不调用 `JobStore.completePublishJob`、不改 attempts/journal/审批/节奏。
- `diff` 对当前 post 与 snapshot 做字段级比较，`bodyCharDelta = current.body.count - snapshot.body.count`，证据引用按规范化字符串多重集计算新增/移除，输出固定字段顺序（title/body/plannedFor/variantLabel/evidenceRefs）便于 UI/桥稳定。

**Store `Features/Promotion/PromotionPostRevisionStore.swift`（`@MainActor ObservableObject`）**

- 本地文件 `DiskStore` key `promotion.postRevisions`（非同步，不加入 `SyncDomain`），加载 `HistoryFile`；损坏/未知版本 → 空列表 + `loadWarning = "corrupt-history"`，不阻断主流程；写入 `DiskStore.save` 原子化（沿用既有 `.bak` 语义）。
- API：`@Published private(set) var entries: [Snapshot]`、`loadWarning`；`capture(_ post: PromotionPost, reason: Reason, now: Date = Date()) -> Snapshot?`（调用 Core.snapshot/record/prune；超限/坏值跳过并记录日志，不抛给编辑主链）；`entries(for postID:) -> [Snapshot]`；`snapshot(id:)`；`removeAll(for postID:)`；`reload` 测试用。
- **捕获接线（`PromotionStore`）**：
  - `savePost` 插入后 `capture(post, .create)`；
  - `updatePost` **修改前**先 `capture(old, .edit)`（若历史无旧 hash 才新增），修改后 `capture(new, .edit)`（hash 相同不重复）；即使 `updatePost` 没有任何字段变化也不新增；
  - `markPublished` 修改后 `capture(post, .publish)`（内容 hash 不变得以 dedupe；仅首次/变化时记一条）；
  - `removePost` 在 `posts.removeAll` 同时 `removeAll(for: id)`，不允许通过历史恢复已删帖；
  - 不拦截 `recordMetrics` 的指标更新（不产生修订）。
- **Service `Features/Promotion/PromotionPostRevisionService.swift`（`@MainActor`）**：
  - `list(id: UUID, limit: Int = 10) -> [String: Any]`：校验 post 存在，返回 `{ok, postID, editable: post.status != .published, current: {title, bodyLength, plannedFor, variantLabel, evidenceRefsCount, updatedAt, status}, entries: [{revisionID, capturedAt, reason, title, bodyBytes, contentHash, isCurrent}]}`（默认不返回完整 body？本地 UI 需要预览；桥返回标题+字节/hash，详情另查，避免大 payload；`isCurrent` 若与当前编辑字段 hash 相同）。
  - `detail(id:, revisionID:) -> [String: Any]`：返回 snapshot 编辑字段（`title/body/plannedFor/variantLabel/evidenceRefs`，可供本地 UI 展示/对比；桥本地封闭实例，文档说明本地内容） + `diff` + `restoreAllowed`。
  - `restore(id:, revisionID:, confirm: Bool, now:) -> [String: Any]`：`confirm != true` → `confirm-required`；post 不存在 → `post-not-found`；snapshot 不存在/不属于该帖/schema 异常 → `revision-not-found`/`invalid-revision`；post 已发布 → `published-read-only`；先 `capture(current, .beforeRestore)`，若当前内容无法捕获（超过 256KB）→ `body-too-large` 中止（零改动）；调用 `PromotionStore.restoreEditorialFields(id:snapshot:now:)`（新方法，仅编辑字段 + `updatedAt` + `persistPosts`；返回是否存在；不调用 JobStore/其他 store）；成功后 `capture(restored, .restore)`，返回 `{ok, postID, revisionID, restoredAt, fields}`；失败保持 post 与历史不变。
  - `clear(id:, confirm:)` 可选：清该帖历史（`confirm:true`），不影响帖子；默认不做 UI 入口也可留桥；本版提供 `POST /promotion/post/revisions/clear` 以便用户清理本机历史（确认后只删 `promotion.postRevisions` 对应帖条目）。
- **桥端点（`AutomationServer+PromotionPostRevision.swift` + `AutomationServer.swift` ep/routes）**：
  - `GET /promotion/post/revisions?id=<uuid>&limit?` → list payload；
  - `GET /promotion/post/revisions/detail?id=<uuid>&revisionID=<uuid>` → detail+diff；
  - `POST /promotion/post/revisions/restore` `{id, revisionID, confirm:true}` → restore payload；
  - `POST /promotion/post/revisions/clear` `{id, confirm:true}` → clear payload；
  - 错误统一 `{ok:false, code, error:"Error: <code>"}`；ep 文档、`docs/BRIDGE.md`、`tests/targeted.json` 登记。
- **UI `Features/Promotion/PromotionPostRevisionSheet.swift`**：从 `PromotionView` 帖子行菜单/操作区 `Revisions…` 打开；标题「Post Revisions · 标题/ID」；顶部当前帖状态/可恢复提示；左列时间线（时间、原因、标题、字节、current 标记），右列所选版本 diff 摘要（字段行 + body 字符差 + 证据增删 + 标题/正文截断预览）与 `Restore This Version…`（已发布禁用并说明「Published posts are read-only」）；恢复前确认弹窗（说明只恢复编辑字段、不改发布状态/URL/指标，且当前版本会先存入历史）；成功/失败结果条；不限本地正文直读，不写入 @Published during body；AX ID `promotion.post.revisions.sheet/list/row/detail/restore/confirm/result`；固定 fixture `PromotionPostRevisionFixtureView` 快照 `promotionpostrevisions`。
- **本地化**：新增三语键（sheet 标题/按钮/状态/错误提示/确认文案），遵循英文键+zh-Hans/zh-Hant，避免只差省略号撞符号。

### 1.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| 新帖保存 | 新增 `.create` 版本；同内容重复保存不新增 |
| 编辑标题/正文/排期/变体/证据 | 修改前确保旧版有记录，修改后记录新版（hash 去重）；只改 `updatedAt`/metrics 不产生版本 |
| 记录指标 | 不产生修订、不改历史文件 |
| 单帖 >10 版 | 淘汰该帖最旧版本，保留最新 10 版 |
| 全局 >200 版 | 按 capturedAt 淘汰最旧（同帖最新仍优先） |
| 正文 >256KB / 标题超长 / 证据 >32 | 捕获跳过并记日志；帖子编辑仍成功，历史接口返回已有版本（无新版本） |
| 历史文件损坏/缺字段 | 回退空历史 + `loadWarning`；不影响帖子读写/发布 |
| 恢复已发布帖 | `published-read-only`，零改动 |
| 恢复缺 `confirm:true` | `confirm-required`，零改动 |
| 恢复未知/不属于该帖 revision | `revision-not-found` / `invalid-revision` |
| 恢复前当前内容无法快照（超限/写失败） | `body-too-large` / `write-failed`，零改动 |
| 恢复成功 | 仅 5 个编辑字段替换，`updatedAt=now`；新增 `.before-restore`（旧当前）与 `.restore`（恢复结果，去重）；状态/URL/发布时间/指标/目标/战役/发布尝试零改变 |
| 删除帖子 | 帖子及该帖修订历史一起清除；不再可恢复 |
| 清空某帖历史 | 只删该帖历史条目；帖子/发布记录不动 |

错误码统一 `{ok:false, code, error:"Error: <code>"}`：`invalid-input`、`post-not-found`、`revision-not-found`、`invalid-revision`、`confirm-required`、`published-read-only`、`body-too-large`、`write-failed`、`restore-failed`、`corrupt-history`。

### 1.5 UI 线框

```
┌─ Post Revisions · 周末发版清单 ─────────────────────────────────────┐
│ Draft · Updated 12-19 14:20 · 4 revisions                            │
│ ┌ Timeline ─────────────────┐ ┌ Selected version ─────────────────┐ │
│ │ 12-19 14:20 edit  current │ │ Changed: title, body (+42 chars)  │ │
│ │ 12-19 11:05 edit          │ │ Evidence: +1 / −0                  │ │
│ │ 12-18 18:10 create        │ │ Title: “周末发版清单（更新版）”     │ │
│ │                           │ │ Body: 2,438 chars · 256KB limit    │ │
│ └───────────────────────────┘ └────────────────────────────────────┘ │
│ [Restore This Version…]  [Clear History…]                     [Close]│
│ Confirm: Restore “12-18 18:10”? Only editorial fields change;        │
│ current version is saved first; status/URL/metrics stay untouched.   │
└──────────────────────────────────────────────────────────────────────┘
```

### 1.6 性能与安全预算

- 每帖最多 10 条、全局 200 条、单条正文 ≤256KB；历史文件最大约 50MB（200×256KB 上限，prune 后实际按文本）；加载/保存单次 <300ms（本地小 JSON）；diff 为 O(title+body+evidence) 纯内存；不在主线程做网络/平台调用。
- 安全/隐私：历史只含运营帖编辑字段（用户本地创作内容），不含审批/发布尝试/Cookie/密钥/指标明细/平台会话；不参与同步枚举，不自动上传；恢复只改编辑字段且只允许非已发布帖；删除/清空需确认；路径/ID 只通过 UUID；`removePost` 清理历史避免“复活已删帖”与 tombstone 冲突。

### 1.7 实现拆解与验收矩阵

- Core：`PromotionPostRevisionCore.swift` 进 `tests/run.sh` + `tests/main.swift` 新增 `testPromotionPostRevisionCore`：snapshot 字段白名单/长度拒收、contentHash 稳定性（日期/顺序规范化）、record 去重、每帖/全局 prune、diff（标题/正文/排期/变体/证据增删）、`canRestore`/`apply` 只改 5 字段且保持状态/URL/指标/目标/战役、已发布拒恢复。
- Store/Service/UI/桥：`PromotionPostRevisionStore` + `PromotionPostRevisionService` + `PromotionStore` 捕获/恢复方法 + `PromotionPostRevisionSheet` + `AutomationServer+PromotionPostRevision`；`PromotionView` 入口；快照 fixture；三语/AX。
- 定向 E2E `tests/promotion-post-revisions-e2e.py`（targeted `promotion-post-revisions`，≥18 项）：经 `/promotion/post` 创建/多次编辑/发布；历史列表/去重；detail/diff；缺 confirm/坏 revision/未知帖；恢复草稿后标题/正文/证据恢复且 status/url/metrics 不变、历史新增 before-restore/restore；已发布帖只读拒绝恢复；清空/删除历史清理；重启/封闭实例持久化（按数据目录种子/重启验证）；快照 `promotionpostrevisions` PNG；不触发任何平台网络。
- 回归：`promotion-publication`、`promotion-publication-audit`、`promotion-cadence`、`promotion-calendar-conflicts`、`promotion-metrics-provenance`、`promotion-accounts`（按 targeted 注册表名）。
- 风险/回退：恢复 canonical 字段误伤状态/URL → Core.apply 白名单 + Service 单测/E2E 断言；历史损坏 → 空历史+warning 不阻断；超大文本 → 跳过捕获不阻塞编辑；误恢复 → `.bak` 源文件 + before-restore 版本可再恢复。

### 1.8 风险与回退

- 误改发布状态/平台字段：恢复函数不接触非编辑字段；E2E 以哨兵 status/URL/publishedAt/metrics/goal/campaign 断言保持不变；发布尝试/journal 只读零写。
- 磁盘/性能：10/200 上限 + 256KB/条；超限跳过而非截断，避免恢复半截内容；历史文件独立于帖子主数组，不拖慢 `PromotionStore` 读写。
- 同步/tombstone：`SyncPromotion` 不新增枚举/字段；`removePost` 同时清历史；不提供删除帖恢复。
- 旧数据兼容：历史文件是全新文件，坏文件回退空列表；帖子模型不新增字段（无需迁移）。

---

## 2. ① 浏览器 B-14：扩展更新前快照、差异预览与确认回滚（M–L）

### 2.1 用户场景

用户安装了本地或目录来源的 MV3/Safari 扩展包；更新包（同名重装）会直接覆盖扩展脚本、权限/主机匹配、popup/background 与 `resourcesPath` 资源目录——当前 `PluginResources.importPackage` 甚至**先删除旧资源目录再拷贝**，`PluginStore.update` 替换数组项；如果新版本破坏页面、增加可疑权限或资源被破坏，用户无法回到旧版本。需要更新前自动留本机快照、更新前/后看权限/版本/文件差异、确认回滚到旧版（保留当前 ID/开关状态），且无网络/同步域/手工备份文件。

### 2.2 现状依据（2026-12-19 `main` `aebfb559` 复核）

- **EXISTS**：`Plugin` 持久字段 `id/name/description/version/author/urlPatterns/excludePatterns/runAt/jsCode/cssCode/isEnabled/createdAt/pinned/icon/iconPNG/popupHTML/popupBaseOrigin/backgroundCode/resourcesPath/optionsPage/optionsOpenInTab/webAccessibleResources/contentScripts/permissions/hostPermissions/optionalPermissions/grantedOptionalPermissions/commands/packageHash/signatureVerified/sourceKind/sourceURL` + 手写 Optional `decodeIfPresent`（`Features/UserScripts/Plugin.swift:3-111,138-189`）。
- **EXISTS**：`MSExInstaller.install` 同名重装走 `PluginResources.importPackage(from:pluginID: existing.id)` → 构造新 `Plugin` → `store.update(updated)`（`Features/UserScripts/MSExInstaller.swift:362-405`）；Safari 扩展包路径同一模式（`:636-667`）；`PluginResources.importPackage` 先 `removeItem(target)` 再 `copyItem`（`Features/UserScripts/PluginResources.swift:31-48`），资源大小上限 `sizeCapBytes = 50 * 1024 * 1024`（`:13`），`discard` 直接删除目录（`:51-58`）。
- **EXISTS**：`PluginStore.update` 直接替换数组项并 `save()`→`refreshContentScriptsInLiveWebViews()`/DNR 热更新（`Features/UserScripts/PluginStore.swift:75-93`），`remove` 清资源/DNR/存储（`:143-153`）；手动编辑保存也直接 `store.update(editablePlugin)`（`Features/UserScripts/PluginPanel.swift:376-384`）；`PluginEditor` 只在 Save 写入（`:349-384`）。扩展权限清洗/声明校验可复用 `ExtensionCapabilityCore.sanitizeGranted`（`Features/UserScripts/PluginStore.swift:80-86`）。
- **MISSING**：无 `PluginHistoryCore/Service/Store/Sheet`、无 `plugin-history` 存储目录或快照捕获点；`MSExInstaller`/`PluginPanel` 覆盖前不保存旧配置/旧资源；无 `GET/POST /plugins/history*` 路由于桥（现有 `/plugins`、`/plugins/install-msex`、`/plugins/remove` 仅在 `App/AutomationServer.swift:878-898,2429-2473`）；无 diff/回滚/快照。

### 2.3 设计契约

**新增 Foundation-only `Features/UserScripts/PluginHistoryCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum PluginHistoryCore {
    static let schema = "plugin-history/1"
    static let maxVersionsPerPlugin = 3
    static let maxSnapshotBytes = PluginResources.sizeCapBytes      // 50 MiB
    static let maxTotalBytes = 256 * 1024 * 1024
    static let maxTotalEntries = 120
    static let maxResourceFiles = 2_000

    enum Reason: String, Codable, Equatable, Sendable {
        case update, edit
        case beforeRestore = "before-restore"
        case restore
    }

    struct EntryMeta: Codable, Equatable, Sendable, Identifiable {
        var id: String                 // history-<UTC yyyyMMdd-HHmmss>-<uuid8>
        var pluginID: UUID
        var capturedAt: Date
        var reason: Reason
        var name: String
        var version: String
        var packageHash: String?
        var signatureVerified: Bool?
        var resourcesBytes: Int
        var resourceFileCount: Int
        var contentHash: String        // 配置+资源清单哈希（不含路径）
    }

    struct DiffSummary: Equatable, Sendable {
        var changedFields: [String]    // name/version/description/author/patterns/permissions/...
        var addedPermissions: [String]
        var removedPermissions: [String]
        var addedHostPermissions: [String]
        var removedHostPermissions: [String]
        var addedOptionalPermissions: [String]
        var removedOptionalPermissions: [String]
        var codeChanged: Bool
        var popupChanged: Bool
        var backgroundChanged: Bool
        var resourcesChanged: Bool
        var resourceFilesAdded: Int
        var resourceFilesRemoved: Int
        var resourceFilesChanged: Int
        var resourceBytesDelta: Int
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidID = "invalid-id"
        case pluginNotFound = "plugin-not-found"
        case historyNotFound = "history-not-found"
        case invalidHistory = "invalid-history"
        case resourcesTooLarge = "resources-too-large"
        case historyWriteFailed = "history-write-failed"
        case confirmRequired = "confirm-required"
        case restoreFailed = "restore-failed"
        case writeFailed = "write-failed"
    }

    static func makeID(now: Date = Date(), uuid: UUID = UUID()) -> String
    static func validateID(_ raw: String) -> Bool
    static func parseIDDate(_ raw: String) -> Date?
    static func validate(meta: EntryMeta, plugin: Plugin, resourceFiles: [String: Int]) -> Failure?
    static func contentHash(plugin: Plugin, resourceManifest: [String: String]) -> String
    static func prune(_ metas: [EntryMeta], totalBytes: Int) -> [String]
    static func diff(current: Plugin, snapshot: Plugin,
                     currentResources: [String: Int], snapshotResources: [String: Int]) -> DiffSummary
    static func restoredPlugin(snapshot: Plugin, current: Plugin) -> Plugin
}
```

- `EntryMeta`/`Plugin` 分文件保存：`StorageRoot/plugin-history/<pluginID>/<entryID>/{meta.json, plugin.json, resources/}`；`resources/` 仅普通文件，拒绝符号链接、`..`/绝对路径、不可遍历路径；`validateID` 仅允许 `history-YYYYMMDD-HHMMSS-[0-9a-f]{8}`；单快照资源字节 ≤50MB、文件数 ≤2000、配置 JSON 本身的插件代码随 `plugin.json` 计入上限；`resourceManifest` 是相对路径→SHA-256（只用于内容哈希与 diff，不落盘敏感内容）。
- `restoredPlugin(snapshot:current:)`：保留当前 `id/createdAt/isEnabled/pinned`（不改变当前启停状态）；恢复其余配置字段（含 `name/description/version/author/urlPatterns/excludePatterns/runAt/jsCode/cssCode/popupHTML/popupBaseOrigin/backgroundCode/optionsPage/optionsOpenInTab/webAccessibleResources/contentScripts/permissions/hostPermissions/optionalPermissions/commands/packageHash/signatureVerified/sourceKind/sourceURL/icon/iconPNG`），并将 `grantedOptionalPermissions` 用 `ExtensionCapabilityCore.sanitizeGranted` 对恢复后的 `optionalPermissions/permissions` 重过滤；`resourcesPath` 由 Service 按恢复后的资源目录设置（无资源为 nil）。
- `prune`：每插件保留最新 3 个有效条目；全局最多 120 条/256MB，按 `capturedAt` 淘汰最旧（不淘汰每个插件最新一条；超限时返回待删 ID 列表）；损坏/缺文件条目单独标 invalid，不参与可恢复列表，也不删其它有效条目。

**Service `Features/UserScripts/PluginHistoryService.swift`（`@MainActor`；存储/快照/恢复事务）**

- 存储 API：
  - `capture(plugin: Plugin, reason: Reason, now:) -> Result<String, PluginHistoryCore.Failure>`：
    1. 生成 entry ID；读取当前 `PluginResources.directory(for: plugin.resourcesPath)`（只读遍历普通文件；拒绝 symlink/超限）；计算资源清单+内容哈希；
    2. 在 `plugin-history/<pluginID>/.tmp-<uuid>` 写 `meta.json`、`plugin.json`、复制 `resources/`（保留相对路径），逐文件回读校验字节与哈希；原子 rename 成 `<entryID>`；
    3. prune 旧条目（每插件 3/全局上限）并清理对应目录；返回 entryID；任何写/复制失败清理临时目录并返回 `.historyWriteFailed`/`.resourcesTooLarge`，不产生半截有效条目。
  - `entries(for pluginID) -> [EntryMeta]`（含 valid/invalid 标记；损坏条目不返回为可恢复）；`snapshot(pluginID:entryID:) -> Result<(EntryMeta, Plugin, resourcesDir?), Failure>`；
  - `diff(pluginID:entryID:, current: Plugin) -> Result<DiffSummary, Failure>`（读取快照资源清单 vs 当前资源清单；不返回文件原文）；
  - `restore(pluginID:entryID:, confirm: Bool, now:) -> Result<RestoreReceipt, Failure>`：
    1. `confirm != true` → `.confirmRequired`；读取并校验快照 meta/plugin/资源清单（sha/bytes/路径/symlink）→ 否则 `.invalidHistory`；
    2. 当前插件必须存在（否则 `.pluginNotFound`；移除插件时历史已清）；当前插件资源先 `capture(reason: .beforeRestore)`（失败则中止，零改动）；
    3. 构建 `restored = PluginHistoryCore.restoredPlugin(snapshot:current:)`；在 `PluginResources.baseDirectory` 同父下写临时资源目录 `.restore-<uuid>`，校验文件清单/字节；将当前资源目录改名为 `.restore-old-<uuid>`（若存在），把临时目录移成 `PluginResources` 期望目录；设置 `restored.resourcesPath = 资源目录存在 ? expectedName : nil`；
    4. `PluginStore.shared.update(restored)`（既有 `save`/`refreshContentScriptsInLiveWebViews`/DNR 热更新）；随后 `capture(restored, .restore)`（失败不影响恢复结果，只记录警告/返回 receipt 无新历史）；删除旧目录备份；返回 `{ok, pluginID, entryID, restoredVersion, resourceFileCount, resourcesBytes}`；任一步失败恢复旧资源目录并尝试保持 `PluginStore` 原插件，返回 `.restoreFailed`/`.writeFailed`，零半更新。
  - `removeAll(for pluginID)`：`PluginStore.remove` 调用清理历史目录，避免孤儿/无法恢复已卸载扩展；
  - 冷启动不自动恢复/不轮询，只按需求读 manifest。
- `PluginStore` 接线：`update` 本身保持单一状态更新；`PluginPanel` 手动保存路径先 `PluginHistoryService.shared.capture(plugin: current, reason: .edit)`（失败弹错误、不关闭 editor、不调用 `store.update`）；`MSExInstaller.install` 在捕获 `existing` 之前不调用 `PluginResources.importPackage`/`store.update`；捕获失败抛 `MSExError.historyWriteFailed`（新增错误文案）并保持旧插件/旧资源完全不变；成功更新后写回 result（可带 `historyEntryID` 供桥回执）。`PluginStore.remove` 在删除插件后调用 `PluginHistoryService.shared.removeAll(for:)`（清理失败只记日志，不影响删除语义）。
- 桥端点（`AutomationServer+PluginHistory.swift` + ep/routes）：
  - `GET /plugins/history?id=<uuid>` → `{ok, pluginID, entries:[{id, capturedAt, capturedAtISO, reason, name, version, packageHash, resourcesBytes, resourceFileCount, valid, errorCode?}]}`（不返回 js/css/resources 原文）；
  - `GET /plugins/history/diff?id=<uuid>&entryID=<string>` → `{ok, entryID, diff:{changedFields, addedPermissions, removedPermissions, ...}}`；
  - `POST /plugins/history/restore` `{id, entryID, confirm:true}` → receipt；失败 `{ok:false, code, error:"Error: <code>"}`；
  - `POST /plugins/history/clear` `{id, confirm:true}` → `{ok, removed}`；
  - `docs/BRIDGE.md` + `tests/targeted.json` 登记；`/plugins/install-msex` 响应可附 `historyEntryID`（不改变既有字段）。
- UI `Features/UserScripts/PluginHistorySheet.swift`：PluginPanel 行菜单/按钮 `History…` 打开；列表显示 capturedAt/原因/版本/字节/valid 标记；选中显示 diff（版本/权限/主机/代码/资源文件变化）+ `Restore This Version…` 确认弹窗（说明恢复将保留当前启用状态与 ID，当前版本先存为 pre-restore）与错误/结果条；`Clear History…` 确认；AX ID `plugin.history.sheet/list/row/diff/restore/clear/result`；固定 fixture `PluginHistoryFixtureView` 快照 `pluginhistory`。
- 三语键 + 快照 `pluginhistory` + 桥文档；目标测试 `plugin-history`。

### 2.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| 同名重装/版本更新前 | 先捕获旧 Plugin+资源快照；成功后才覆盖资源与 `store.update` |
| Safari 扩展包更新 | 同一捕获点，失败抛 `history-write-failed`，旧插件/资源不变 |
| 手动编辑保存 | 保存前捕获 `.edit`；取消不捕获/不写 |
| 新装（无同名） | 不捕获历史（无旧版本） |
| 每插件第 4 次捕获 | 保留最新 3 个，淘汰最旧有效条目及其目录 |
| 资源 >50MB/文件 >2000/路径穿越/符号链接 | 捕获失败 `resources-too-large`/`invalid-input`，不覆盖旧插件 |
| 快照损坏/缺 `plugin.json`/meta 哈希不符 | 条目标 invalid；diff/restore 返回 `invalid-history`，不影响其它有效条目 |
| 恢复缺 confirm | `confirm-required`，零写 |
| 恢复快照不存在/插件已删 | `history-not-found` / `plugin-not-found` |
| 恢复成功 | 旧配置+资源恢复，`id/createdAt/isEnabled/pinned` 保持当前；当前态存 `before-restore`；扩展内容脚本/DNR 重新生效 |
| 恢复中途资源替换失败 | 恢复旧资源目录，插件配置保持原样，返回 `restore-failed`/`write-failed` |
| 卸载插件 | 历史随插件清理（`removeAll`），不保留不可达快照 |
| 读取/导出 | 不返回代码全文/资源文件内容/包外路径；只返回摘要与 diff 计数 |

错误码统一 `{ok:false, code, error:"Error: <code>"}`：`invalid-input`、`invalid-id`、`plugin-not-found`、`history-not-found`、`invalid-history`、`resources-too-large`、`history-write-failed`、`confirm-required`、`restore-failed`、`write-failed`。

### 2.5 UI 线框

```
┌─ Extension History · Page Word Count ────────────────────────────────┐
│ Current: v2.1.0 · 128 KB resources · 14 files                        │
│ ┌ Versions ───────────────────┐ ┌ Diff vs current ──────────────────┐ │
│ │ 12-19 14:20 update v2.1.0   │ │ Version: 2.0.0 → 2.1.0             │ │
│ │ 12-19 10:02 edit   v2.0.1   │ │ Permissions: +storage, −tabs       │ │
│ │ 12-18 22:30 update v2.0.0   │ │ Hosts: +*.example.com              │ │
│ └─────────────────────────────┘ │ JS/CSS: changed · Resources: +2 −1 │ │
│                                   └───────────────────────────────────┘ │
│ [Restore This Version…] [Clear History…]                      [Close] │
│ Confirm: Restore v2.0.0? Current state is saved as pre-restore first; │
│ current enabled state and extension ID are preserved.                  │
└──────────────────────────────────────────────────────────────────────┘
```

### 2.6 性能与安全预算

- 快照上限：单插件 3 版、单版资源 ≤50MB/≤2000 文件、全局 120 条/256MB；复制走批量文件枚举+逐文件 SHA-256，单次捕获受 `sizeCapBytes` 快速拒绝；捕获/恢复在后台文件 IO 完成（主线程只更新状态/UI）。
- 安全：资源路径只允许相对路径、拒绝 `..`/绝对路径/symlink；临时目录在目标父目录内原子 rename；恢复失败回滚旧资源目录；历史目录不进同步/备份域；不执行扩展脚本/不联网；`ExtensionCapabilityCore` 重过滤可选授权，防止恢复旧版本带回未声明权限；bridge 不返回代码/资源原文。

### 2.7 实现拆解与验收矩阵

- Core：`PluginHistoryCore.swift` + harness `testPluginHistoryCore`：ID 生成/校验/路径穿越、meta/plugin 校验、contentHash 稳定、prune 3 代/全局上限、权限/模式/资源 diff、`restoredPlugin` 保持 ID/开关/清洗授权、错误码。
- Service/Store/UI：`PluginHistoryService` 原子捕获/恢复/回滚/清理；`MSExInstaller` 两路更新捕获、`PluginPanel` 手动保存捕获、`PluginStore.remove` 清历史；`PluginHistorySheet` + fixture + 三语/AX。
- 定向 E2E `tests/plugin-history-e2e.py`（targeted `plugin-history`，≥18 项）：loopback 页面 + 本地临时 `.msex` 包 v1→v2 更新（变更版本/权限/主机/JS/资源文件）→ `/plugins/history` 2 条；diff 字段与资源计数；restore 缺 confirm、坏 entry、无资源插件、成功恢复后 `/plugins` 版本/js/权限/资源可读（可经 `/plugins/options`/内容脚本测试页断言）且 `isEnabled` 保持；更新捕获失败模拟（超大资源/坏路径）旧插件不变；clear；快照 `pluginhistory`；不联网、不触真实浏览器配置。
- 回归：`extension-capability`、`extension-optional-permissions`、`extension-commands`、`extension-options`、`plugin-permissions`。
- 风险/回退：更新失败破坏旧资源 → 捕获先于 `importPackage` 且资源临时/回滚；恢复把停用扩展重新启用 → `restoredPlugin` 保留当前 `isEnabled/pinned`；权限扩张无提示 → diff + 确认弹窗 + 捕获失败阻断更新；历史目录占盘 → prune + 全局上限 + 清理插件历史。

### 2.8 风险与回退

- 资源目录与 `PluginI18N` 缓存：恢复/更新后需让 `PluginI18N.invalidate(resourcesPath:)` 失效（复用 `PluginResources.importPackage` 行为）；不通过直接 `store.update` 绕过 DNR/内容脚本刷新。
- 扩展包代码体积：`Plugin` 含 `jsCode/cssCode` 可能很大；单快照整包 ≤50MB，超过捕获失败阻断更新（可能影响超大包更新；记录限制并允许用户先增大 `PluginResources.sizeCapBytes`？默认保持既有上限，不静默截断）。
- 损坏历史：条目级 invalid 与错误码；损坏不阻止扩展更新（除非捕获写失败）；清理失败不阻塞卸载。

---

## 3. ② Agent A-14：审批历史审计包导出与只读核验（M）

### 3.1 用户场景

审批策略/团队交接或故障复盘时，用户需要回答：“哪些工具在什么站点、什么时候被允许/拒绝/待确认？是因为站点规则、全局规则、钩子、污点，还是完全访问？” 现有审批历史只留在本机 `approval-policy-history`，应用内只有最近 20 条 + “仅拒绝”筛选，桥 `/approvals/history` 返回前 N 条；不能按时间/工具/决定/来源筛选，不能导出一份可交给同事独立核验的脱敏审计包，也不能确认包未被改。审批历史里 `decision` 自由文本可能嵌入用户 hook 的拒绝文案，直接导出会泄漏正文/自定义规则内容；审计包必须只保留稳定分类、原因码与策略上下文。

### 3.2 现状依据（2026-12-19 `main` `aebfb559` 复核）

- **EXISTS**：`ApprovalHistoryEntry` 持久字段 `id/toolName/host/decision/source/createdAt/explanation`，旧记录缺 `explanation` 用 `decodeIfPresent` 兼容（`Features/Agent/ApprovalHistoryEntry.swift:4-52`）；`ApprovalPolicyStore.history` 存 `approval-policy-history`，最多 **200** 条 newest-first，`recordHistory` 写入口、`clearHistory` 只清历史（`Features/Agent/ApprovalPolicyStore.swift:13-17,35-40,138-160`）。
- **EXISTS**：`ApprovalDecisionCore.Explanation` 含 `outcome/reasonCodes/effectiveMode/policyScope/policyDecision`（固定枚举/策略快照，`Features/Agent/ApprovalDecisionCore.swift:69-113`）；真实 gate 分支写入 `recordHistory`（如 `AgentSessionStore.swift:6118-6135` 等）；`AutomationServer+AgentData.approvalHistory(count:)` 只返回 `prefix(count)` 的全量行（`App/AutomationServer+AgentData.swift:3028-3036`），`GET /approvals/history` 路由（`AutomationServer.swift:8839-8840`）；`POST /approvals/simulate` 可生成真实待审批（`AutomationServer.swift:8841-8842`）。
- **EXISTS（可复用包模式）**：P-14 `PromotionPublicationAuditCore/Service` 已有 schema/白名单/forbidden-field/entriesSHA/manifest/临时目录+回读+原子 rename/只读 verify（`Features/Promotion/PromotionPublicationAuditCore.swift:9-11,141-146,234-365`；`PromotionPublicationAuditService.swift:9-164`）；`AgentCapabilitiesView.approvalHistorySection` 仅渲染最近 20 条/拒绝过滤/清空（`Features/Agent/AgentCapabilitiesView.swift:640-708`）。
- **MISSING**：无 `ApprovalHistoryAuditCore/Service/Sheet`、无去重/日期/工具/决定/来源过滤、无并集/汇总/审计导出/校验/桥/快照；`decision` 原始自由文本（如 `"denied (hook: ...)"`）没有脱敏分类层；历史/规则不改动。

### 3.3 设计契约

**新增 Foundation-only `Features/Agent/ApprovalHistoryAuditCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum ApprovalHistoryAuditCore {
    static let schema = "approval-history-audit/1"
    static let manifestSchema = "approval-history-audit-pack/1"
    static let maxEntries = 200
    static let maxDateRangeDays = 366
    static let maxAuditBytes = 2 * 1024 * 1024
    static let maxMarkdownBytes = 2 * 1024 * 1024
    static let maxManifestBytes = 64 * 1024
    static let maxIssues = 50
    static let redaction = "no-raw-decision-no-args-no-hook-text"

    enum DecisionClass: String, Codable, CaseIterable, Sendable {
        case allowed, denied, held, other
    }

    struct Filter: Codable, Equatable, Sendable {
        var from: Date?
        var to: Date?
        var toolName: String?
        var decisionClass: DecisionClass?
        var source: String?
        var host: String?
    }

    struct ExplanationView: Codable, Equatable, Sendable {
        var outcome: String             // allowed | denied | needs-confirmation
        var reasonCodes: [String]       // ApprovalDecisionCore.ReasonCode raw values
        var effectiveMode: String?
        var policyScope: String?
        var policyDecision: String?
    }

    struct Entry: Codable, Equatable, Sendable {
        var entryID: UUID
        var toolName: String
        var host: String?
        var decisionClass: DecisionClass
        var source: String              // normalized whitelist / length <= 32
        var createdAt: Date
        var explanation: ExplanationView?
    }

    struct Summary: Codable, Equatable, Sendable {
        var total: Int
        var byClass: [String: Int]
        var bySource: [String: Int]
        var byTool: [String: Int]       // 固定排序; 工具目录规模有界
        var withExplanation: Int
        var withoutExplanation: Int
    }

    struct Audit: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var periodStart: Date
        var periodEnd: Date
        var filter: Filter
        var redaction: String
        var summary: Summary
        var entries: [Entry]
    }

    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var entryCount: Int
        var entriesSHA256: String
        var files: [FileDigest]
    }

    struct VerifyIssue: Codable, Equatable, Sendable {
        var severity: String
        var code: String
        var path: String
        var detail: String
    }

    struct VerifyReport: Equatable, Sendable { /* ok, entryCount?, summary?, entriesSHA256?, issues */ }

    enum AuditError: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidPeriod = "invalid-period"
        case noHistory = "no-history"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
        case invalidManifest = "invalid-manifest"
        case unsupportedSchema = "unsupported-schema"
        case missingFile = "missing-file"
        case bytesMismatch = "bytes-mismatch"
        case shaMismatch = "sha-mismatch"
        case entriesSHAMismatch = "entries-sha-mismatch"
        case countMismatch = "count-mismatch"
        case forbiddenField = "forbidden-field"
        case invalidJSON = "invalid-json"
    }

    static func decisionClass(_ raw: String) -> DecisionClass
    static func normalizeSource(_ raw: String) -> String
    static func sanitizedExplanation(_ explanation: ApprovalDecisionCore.Explanation?) -> ExplanationView?
    static func makeEntries(from history: [ApprovalHistoryEntry], filter: Filter,
                            defaultRange: (Date, Date), now: Date) -> Result<(entries: [Entry], period: (Date, Date)), AuditError>
    static func summary(_ entries: [Entry]) -> Summary
    static func makeAudit(history: [ApprovalHistoryEntry], filter: Filter, now: Date) -> Result<Audit, AuditError>
    static func auditJSON(_ audit: Audit) -> Data?
    static func auditMarkdown(_ audit: Audit) -> Data?
    static func entriesSHA256(_ entries: [Entry]) -> String
    static func verify(manifestData: Data, auditData: Data, markdownData: Data,
                       extraFiles: [String]) -> VerifyReport
}
```

- **脱敏硬约束**：`Entry` 结构没有 `decision` 原始串/hook 文案/arguments/result/response/prompt 字段；`decisionClass` 只按归一化规则从受控 decision 串分类（`contains "deny"`→denied，`contains "hold"/"held"/"pending"/"needs"`→held，`contains "allow"/"approve"`→allowed，其它→other），绝不输出原始文本；`source` 只输出已知白名单（`ui/bridge/policy/hook/injection_guard/agent/remote/simulation/other`，按小写归一/未知归 other）；`ExplanationView` 只留固定枚举与短上下文（`effectiveMode/policyScope/policyDecision` 白名单/≤32 字符），不输出 hook 文案；`host` 用既有规范化 host（`ApprovalPolicy.normalizeHost` 结果或 nil）。
- 过滤：缺省最近 30 天（`to=now`，`from=now-30d`）；`from >= to` 或跨度 >366 天 → `invalid-period`；`createdAt` 按 `from <= t < to`；`toolName/decisionClass/source/host` 精确匹配（source 走归一化）；结果按 `createdAt` 升序 + 同时间 id 字典序稳定排序；没有命中 → `no-history`（export 零写；preview 返回 `ok:true, entryCount:0, empty:true`）。
- 包目录：`ApprovalAudit-<UTC yyyyMMdd-HHmmss>/` 内 `audit.json`（`Audit` + 完整 entries + summary）、`audit.md`（固定表：时间/tool/host/class/source/reasonCodes/effectiveMode/scope/policyDecision；不含原始 decision/原因文案）、`manifest.json`（`manifestSchema`、`generatedAt`、`entryCount`、`entriesSHA256`、`files:[{path,bytes,sha256}]`，固定两文件）；文件上限 `maxAuditBytes/maxMarkdownBytes/maxManifestBytes`；`verify` 重算 manifest schema/字节/SHA/entriesSHA/entryCount/summary 一致性，扫描 forbidden key（顶层/嵌套 key 含 `decision` 精确、`arguments`、`args`、`result`、`response`、`prompt`、`hookReason`、`toolArgs` → `forbidden-field`）；额外文件只 warning `extra-files`；只读目录、不跟随符号链接、不写任何文件。
- Service `Features/Agent/ApprovalHistoryAuditService.swift`（`@MainActor`）：`preview(history:filter:now:)`、`export(history:directory:filter:now:)`（父目录存在/非 symlink/输出目录不存在；临时目录写+逐文件回读+verify 后原子 rename；失败清理）、`verify(path:)`；只读 `ApprovalPolicyStore.shared.history`，绝不 `clearHistory`、不改规则/审批/会话/设置；不触发 `recordHistory`。
- 桥端点（`AutomationServer+ApprovalHistoryAudit.swift` + ep/routes）：
  - `GET /approvals/history/audit/preview?from?&to?&tool?&decisionClass?&source?&host?` → `{ok, periodStart, periodEnd, entryCount, summary, redaction}`（0 条 `empty:true`，只读）
  - `POST /approvals/history/audit/export` `{directory:string, from?:number(epoch), to?:number, tool?:string, decisionClass?:string, source?:string, host?:string}` → `{ok, folderPath, manifestPath, entryCount, summary, files:[{path,bytes,sha256}]}`
  - `POST /approvals/history/audit/verify` `{path:string}` → `{ok, entryCount?, summary?, entriesSHA256?, warnings, issues}`（失败 `ok:false` + issues/错误 code；verify 永不写）
  - ep 文档、`docs/BRIDGE.md`、`tests/targeted.json` 登记；错误统一 `{ok:false, code, error:"Error: <code>"}`。
- UI `Features/Agent/ApprovalHistoryAuditSheet.swift`：`AgentCapabilitiesView` 审批历史区标题 `Export Audit Pack…` 打开；时间范围（默认 30 天 DatePicker）、工具 Picker/文本、决定类别 Picker（全部/允许/拒绝/待确认/其他）、来源过滤、预览统计卡片（总数/各类/原因分布/带解释缺解释）、`Export Audit Pack…`（NSOpenPanel 选父目录）、`Verify Pack…`（选目录）、结果/issue 列表（≤50）；AX ID `agent.approval.audit.sheet/preview/from/to/tool/class/source/export/verify/result/issues`；快照 `approvalhistoryaudit` fixed fixture。
- 文档/本地化：三语键；`docs/BRIDGE.md`/`AGENT-HISTORY` 实施时回填（本稿仅规划）；不新增工具名/同步域。

### 3.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| 默认预览（无过滤） | 最近 30 天；0 条 `ok:true entryCount:0 empty:true`；>0 汇总计数 |
| `from >= to` 或跨度 >366 天 | `invalid-period`，零写 |
| 过滤无命中导出 | `no-history`，不建目录 |
| 历史 >200 条 | 只读取现有 `ApprovalPolicyStore.history`（≤200），不自行扩表 |
| decision 含 hook 文本 | 只输出归一 `decisionClass`，原文不进入 JSON/MD/manifest/bridge |
| explanation 缺失 | Entry.explanation=null，summary `withoutExplanation` 计数 |
| 未知 source | 归一为 `other`；不输出原始文本 |
| 已有同名输出目录 | `output-exists`，零写 |
| 父目录缺失/symlink | `invalid-input`，零写 |
| 导出写失败 | 清理临时目录，`write-failed` |
| 回读/verify 失败 | 清理临时目录，`verification-failed` |
| verify 缺文件/字节或 SHA 不符/entriesSHA 不符/count 不符 | `ok:false` + 对应 issue `missing-file/bytes-mismatch/sha-mismatch/entries-sha-mismatch/count-mismatch` |
| verify 出现 forbidden key | `ok:false` + `forbidden-field` |
| verify extra 文件 | 无其它错误时 `ok:true` + warning `extra-files` |
| 全程 | `ApprovalPolicyStore.rules/history`、审批状态、会话、设置零修改；无网络 |

### 3.5 UI 线框

```
┌─ Approval History Audit ──────────────────────────────────────────────┐
│ [说明] Exported packs keep only decision class, reason codes and      │
│        policy context — never hook text, tool arguments or results.   │
│ From [2026-11-19 ▾] To [2026-12-19 ▾] Tool [All ▾] Class [All ▾]      │
│ Source [All ▾] Host [All ▾]                                           │
│ ┌ Preview ──────────────────────────────────────────────────────────┐ │
│ │ 42 decisions · allowed 18 · denied 15 · held 9 · other 0          │ │
│ │ reasons: site-policy-allow 8 · hook-denied 4 · …                  │ │
│ │ explanation present 40 · legacy without reason 2                  │ │
│ └───────────────────────────────────────────────────────────────────┘ │
│ [Export Audit Pack…]  [Verify Pack…]                         [Close]  │
│ Verify: PASS (warnings 0) / issues list (severity/code/path/detail)   │
└───────────────────────────────────────────────────────────────────────┘
```

### 3.6 性能与安全预算

- 历史 ≤200 条；生成 JSON/MD/解析/校验单次 <200ms；包限制 2MB/2MB/64KB，issue ≤50；无网络、无后台轮询；只在显式点按/桥请求时读取内存历史。
- 隐私：原始 `decision` 自由文本绝不入包/桥/日志（hook 文案可能包含规则/用户内容）；`source` 白名单；`explanation` 仅固定枚举与策略上下文；preview/verify 不返回条目正文；不跟随符号链接输出/输入；不写源历史/规则。

### 3.7 实现拆解与验收矩阵

- Core：`ApprovalHistoryAuditCore.swift` 进 harness + `testApprovalHistoryAuditCore`：decisionClass 映射（含 hook/denied/held/allow/未知）、source 归一、explanation 保留/缺失、period/过滤/排序、summary/byClass/byTool/bySource、no-history、markdown 无原文、entriesSHA 稳定、verify 篡改/缺文件/坏 JSON/forbidden key/extra warning。
- Service/UI/桥：`ApprovalHistoryAuditService.swift`（临时目录原子写/只读 verify）+ `ApprovalHistoryAuditSheet.swift` + `AgentCapabilitiesView` 入口 + fixture + 三语/AX。
- 定向 E2E `tests/approval-history-audit-e2e.py`（targeted `approval-history-audit`，≥18）：通过 `POST /approvals/simulate`/resolve 或 agent 审批路径产生含 explanation/缺 explanation/拒绝/允许/待确认记录（无模型也覆盖已记录分支），preview 默认/过滤/计数/空区间/非法周期；export 生成三文件/结构/manifest hash；哨兵 hook 文案/工具参数/结果不出现于包与桥回执；verify 正常/缺文件/改字节/坏 JSON/坏 schema/forbidden key/extra warning；输出冲突/父目录 symlink/失败清理；只读零修改（history/rules/审批状态不变）；快照 `approvalhistoryaudit`。
- 回归：`approval-explain`、`agent-tool-toggle`、`agent-policy-transfer`（按既有 targeted 注册实际为准）。
- 风险/回退：hook 文案泄漏 → Core 结构无字段 + forbidden-field + E2E sentinel；历史被误清空 → 导出/校验不调 `clearHistory`；坏历史（旧缺 explanation）→ Optional 保留；大包/格式漂移 → schema/上限/verify。

### 3.8 风险与回退

- 审批历史不保证完整（200 上限/用户可清空）；包与 MD 明确字段 `entryCount`、`periodStart/End`、redaction 文案，并在 UI 说明窗口内记录。
- decision 分类是摘要归一，不替代原始 reasonCodes；复盘精确判定仍看 `explanation.reasonCodes`/`policyDecision`。
- 导出目录冲突/损坏不影响源；verify 失败只回执 issues，不自动删除/修复包。

---

## 4. ③ 融合 F-14：DPP Studio 校验修复建议与安全草稿补丁（M）

### 4.1 用户场景

用户在 DPP Studio 写/改适配器草稿时，校验区只列 `severity/code/path/message`，例如 `adapter.pathPrefixes[0]` 缺前导 `/`、名称/主机带空格、某字段选择器为空、动作步骤格式不对；用户需要自己猜怎么改，改错往返多次。希望 Studio 直接给出可解释的修复建议：**无歧义且安全的部分可以一键应用（仅内存草稿 fields）并立刻重新校验**，其余只给人工建议，不猜测真实 DOM 选择器、不写盘、不安装、不触页面/网络。

### 4.2 现状依据（2026-12-19 `main` `aebfb559` 复核）

- **EXISTS**：`DPPStudioValidationCore.validate(protocol:rawJSONError:name:hosts:pathPrefixes:downloadErrors:downloadWarnings:includeDecodeWarnings:)` 产出稳定 `Report{diagnostics, actionPlans}`，`Diagnostic{severity, code, path, message}` 与稳定 code：`adapter-name-empty/adapter-name-invalid/adapter-host-invalid/path-prefix-invalid/download-rule-invalid/download-rule-warning/protocol-unreadable/decode-warning/no-views/view-item-empty/view-fields-empty/field-selector-empty/signal-selector-empty/signal-placeholder/action-name-empty/action-name-duplicate/action-run-empty/step-plan-invalid/action-run-not-array/action-precondition-empty/action-precondition-placeholder` 与 `ops-*` 映射（`Features/Agent/PageProtocol/DPPStudioValidationCore.swift:5-22,76-260,304-370`）；校验规则明确 `adapter.name` 空/含 `/`、`adapter.hosts` 至少一个非空、`adapter.pathPrefixes[i]` 必须以 `/` 开头（`:85-105`）。
- **EXISTS**：`DPPStudioDiagnosticsView` 渲染 diagnostics（path/message/code）与 action plans，无建议/按钮（`Features/Agent/PageProtocol/DPPStudioPreviewSection.swift:167-200`）；`DPPStudioSheet.validateNow()` 写 `validationReport/diagnostics/actionPlans/errors/warnings` 并调 `refreshTrialPlans()`（`Features/Agent/PageProtocol/DPPStudioSheet.swift:785-799`）；桥 `POST /dpp/studio/validate` 只读校验（`AutomationServer.swift:1408,3715+`）。
- **MISSING**：全仓无 `suggestion/repair` 符号于 PageProtocol（grep 无结果）；无诊断→建议映射/安全草稿补丁/重新校验/桥端点/快照；Studio 正文字段（name/hostList/pathList）没有基于校验的修复入口；不自动写适配器 Store/不安装。

### 4.3 设计契约

**新增 Foundation-only `Features/Agent/PageProtocol/DPPStudioRepairCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum DPPStudioRepairCore {
    static let maxSuggestions = 64
    static let maxDetailLength = 240

    struct DraftInput: Codable, Equatable, Sendable {
        var name: String
        var hosts: [String]
        var pathPrefixes: [String]
    }

    enum SuggestionKind: String, Codable, Sendable { case autoFix = "auto-fix", manual }

    struct Suggestion: Codable, Equatable, Sendable, Identifiable {
        var id: String                  // "<code>:<path>:<action>" deterministic
        var diagnosticCode: String?     // nil = 草稿规范化建议
        var path: String
        var severity: DPPStudioValidationCore.Severity
        var kind: SuggestionKind
        var title: String
        var detail: String
        var action: String              // trimName / normalizeHosts / normalizePathPrefixes / removeEmptyPathPrefixes
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case suggestionNotFound = "suggestion-not-found"
        case notAutoFixable = "not-auto-fixable"
        case applyFailed = "apply-failed"
    }

    static func suggestions(report: DPPStudioValidationCore.Report,
                            draft: DraftInput) -> [Suggestion]
    static func apply(suggestionID: String, draft: DraftInput,
                      report: DPPStudioValidationCore.Report) -> Result<DraftInput, Failure>
    static func normalizedDraft(_ draft: DraftInput) -> (draft: DraftInput, changed: Bool)
    static func isAutoFixable(code: String, path: String, draft: DraftInput) -> Bool
}
```

- **建议映射（确定性、固定顺序）**：
  - `adapter-name-empty` → manual「填写适配器名称」；`adapter-name-invalid`（含 `/`）→ manual「名称不能包含 /，请改名」；
  - `adapter-host-invalid` → manual「至少填写一个站点主机」；`path-prefix-invalid` + prefix 去空白非空且不以 `/` 开头 → autoFix `normalizePathPrefixes`（补前导 `/` 并去首尾空白）；空 prefix → autoFix `removeEmptyPathPrefixes`（删除空项）；
  - 草稿规范化独立建议（即使无对应诊断）：name 有首尾空白 → autoFix `trimName`；hosts 某项有空首尾空白或存在空项 → autoFix `normalizeHosts`（trim + 去空项，保持顺序）；
  - `view-item-empty`/`field-selector-empty`/`signal-selector-empty`/`action-precondition-empty`/`action-run-empty`/`step-plan-invalid`/`protocol-unreadable`/`action-run-not-array` → manual 具体提示（真实选择器/合法 JSON 数组/模型需填写，不自动猜）；
  - `signal-placeholder`/`action-precondition-placeholder` → manual「替换占位选择器」；`action-name-empty`/`action-name-duplicate` → manual；`ops-*`/download/other → manual 映射（未知 code 用通用 manual「请按诊断修改：<code>」，detail 截断 ≤240，不复制整段协议正文到建议）。
- `apply`：只接受当前 report 生成的 autoFix suggestion（未知/过期/手动 → `notAutoFixable`/`suggestionNotFound`）；执行对应纯字段规范化，保证重复应用幂等；返回仅包含 `DraftInput`（name/hosts/pathPrefixes），不触碰 protocol JSON、下载规则、Store、页面、网络、审批或安装。
- **Service `Features/Agent/PageProtocol/DPPStudioRepairService.swift`（`@MainActor`）**：
  - `suggest(payload:) -> [String: Any]`：复用现有 Studio 校验入参解码（`protocol/protocolText/name/hosts/pathPrefixes/downloadRules`），调用 `DPPStudioValidationCore.validate` → `DPPStudioRepairCore.suggestions`；返回 `{ok, valid, errors, warnings, suggestions:[{id, diagnosticCode?, path, severity, kind, title, detail, autoFixable}]}`；**零 Store/页面写入**。
  - `apply(payload:, suggestionID:) -> [String: Any]`：同参入+`suggestionID`；先校验得到 report，再调用 Core.apply；成功用 patched `DraftInput` 重新调用 validate 生成新 report，返回 `{ok, applied:true, suggestionID, draft:{name,hosts,pathPrefixes}, report: newReport.bridgeJSON}`；失败 `{ok:false, code, error:"Error: <code>"}`；仍不写盘/不执行页面动作。
- 桥端点（`AutomationServer+DPPStudioRepair.swift` + ep/routes）：
  - `POST /dpp/studio/repair/suggest`（同 validate 参数；只读返回建议列表）
  - `POST /dpp/studio/repair/apply`（同 validate 参数 + `suggestionID:string`；返回内存补丁草稿 + 重新校验 report；不保存/不安装）
  - ep 文档、`docs/BRIDGE.md`、`tests/targeted.json` 登记；不改现有 `/dpp/studio/validate`/`action-plan`/`action-trial` 行为。
- UI：在 `DPPStudioPreviewSection`/`DPPStudioDiagnosticsView` 下新增建议区（或接入 Studio sheet）：每条诊断/规范化建议展示标题 + detail；autoFix 行右侧 `Apply safe fix` 按钮（AX `dppstudio.repair.apply.<index>`），manual 行只显示提示（AX label）；点击只更新 Studio 内存字段（`name`、`hostList`/`hosts` 文本、`pathList`/`pathPrefixes` 文本），保持 protocol JSON 不动，然后 `validateNow()` 重算诊断/建议并显示短提示「已应用安全修复」；不触发保存/安装；AX ID `dppstudio.repair.summary/suggestion.<index>/apply.<index>`；快照 fixture `DPPStudioRepairFixtureView` 注册 `dppstudiorepair`。
- 本地化：三语新建议文案；避免键差省略号撞符号。

### 4.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| 空名称/名称含 `/` | manual 建议；不自动改（缺值/替换语义需用户决定） |
| hosts 为空/全是空白 | `adapter-host-invalid` manual；`normalizeHosts` 只去空白/空项不改真实值 |
| pathPrefixes[0] = `compose` | autoFix `normalizePathPrefixes` → `/compose`；重新校验可转为通过 |
| pathPrefixes[0] = `""`/空格 | autoFix 删除空项（非空缺 `/` 补 `/`）；全删后校验仍报错/人工处理 |
| name 有前后空白 / hosts 有前后空白/空项 | 独立规范化 autoFix；应用后重校验 |
| 字段选择器为空/占位符、动作步骤坏 JSON/未知步骤、重复动作名 | manual 建议（不自动替换/删除） |
| apply 未知 id / manual id | `suggestion-not-found` / `not-auto-fixable`，草稿零改 |
| apply 合法 id | 仅返回 patched name/hosts/pathPrefixes + 新 report；UI 内存更新；Store/适配器/页面零写 |
| 重复 apply 同一 id | 幂等：无变化时仍返回 `ok:true` 新 report 不变；建议列表不再含已解决项 |
| 校验输入无法解码 | 沿用 `protocol-unreadable` 报告 + manual 建议，不崩溃 |

错误码统一 `{ok:false, code, error:"Error: <code>"}`：`invalid-input`、`suggestion-not-found`、`not-auto-fixable`、`apply-failed`。

### 4.5 UI 线框

```
Validation: 2 error(s) · 0 warning(s)
  ● adapter.pathPrefixes[0]  Path prefix must start with /: compose
  ● views.list.fields.title  Field selector is empty.
Repair suggestions
  ⚙ Add leading “/” to path prefix 0          [Apply safe fix]
      compose → /compose
  ✎ Enter a real CSS selector for views.list.fields.title
  ⚙ Trim surrounding whitespace from adapter name (optional) [Apply safe fix]
```

### 4.6 性能与安全预算

- 建议生成 O(diagnostics + 草稿字段长度)，≤64 条、detail ≤240 字符；单次 validate+suggest/apply <50ms（纯内存）；无网络/无 Store IO/无页面 JS。
- 安全：只读校验输入；apply 只改 name/hosts/pathPrefixes 纯值，**不修改 protocol JSON/action/字段选择器**；不猜测/填充选择器，不调用 executeJS/页面动作；不写草稿/Store/安装包；不输出协议正文/页面数据；不改变 F-04/F-07 安全边界。

### 4.7 实现拆解与验收矩阵

- Core：`DPPStudioRepairCore.swift` 进 harness + `testDPPStudioRepairCore`：每种 diagnostic code 映射、autoFix 判定、path 索引边界/空串/多前缀、normalize 幂等、apply 未知/manual/已解决 id、id 确定性、detail 截断、未知 code 通用建议、diagnostic 顺序稳定。
- Service/UI/桥：`DPPStudioRepairService.swift` + `AutomationServer+DPPStudioRepair.swift` + ep/routes；`DPPStudioPreviewSection`/`DPPStudioSheet` 接线；fixture + 三语/AX。
- 定向 E2E `tests/dpp-studio-repair-e2e.py`（targeted `dpp-studio-repair`，≥16）：loopback 无页面数据也可；调用 suggest 输入多种草稿（缺 `/`/空白/good/坏 JSON/重复动作/占位符）断言建议 kind/action/顺序；apply autoFix 返回 patched draft + 新 report 错误减少；apply manual/unknown 拒绝；多次 apply 幂等；确认 `/dpp/adapters`/Studio draft 文件未被写（前后快照/文件 mtime 对比）；空/坏输入错误码；快照 `dppstudiorepair`；回归 `dpp-studio-preview`、`dpp-studio-trial`、`dpp-studio-execution`、`dpp-adapter`、`dpp-consistency`。
- 风险/回退：安全修复改变语义 → 仅 name/hosts/pathPrefixes 字符串规范化，绝不改选择器/动作/协议；误应用 → 仅内存草稿，不保存/可手动撤销复位；未知诊断 → 只 manual 建议。

### 4.8 风险与回退

- 自动修复必须**仅在重新校验后确实合法或明确减少错误**时宣称修复；若规范化后仍有其它错误，只展示新 report，不承诺全部通过。
- 多 index 的 pathPrefixes 建议 id 绑定 index/值；应用一次后其它建议重新生成，旧 id 不再适用（返回 `suggestion-not-found`）。不缓存跨请求状态。
- 与 F-13 审核包无关；不改变任何适配器健康/历史/试跑/执行/审批逻辑。

---

## 5. ④ 自动化 W-15：定时任务配置版本历史与安全回滚（M–L）

### 5.1 用户场景

用户有多个定时任务（日报、周报、工作流排程、webhook 触发、依赖/完成链、预算/时区/Context Pack）。任务可能被 Agent 工具、Remote、设置页或导入脚本多次修改提示词、节奏、启用状态、依赖、webhook 触发条件；改错后无法看“上次是什么”，也无法回到之前可用配置。现有配置只写一个数组文件，运行历史归档 W-12 明确只管运行记录；整包备份/恢复会带回所有任务但不是版本历史。用户需要每任务配置时间线、字段差异预览、确认恢复，并确保恢复不改运行记录/队列/预算消耗历史/当前 webhook 密钥。

### 5.2 现状依据（2026-12-19 `main` `aebfb559` 复核）

- **EXISTS**：`ScheduledTask` 字段含配置与运行态混合：`id/name/prompt/builtin/recurrence/isEnabled/createdAt/lastFiredAt/chainTo/deferInQuietHours/lastResult/targetSessionID/jobTemplate/retryLimit/dailyTokenBudget/lastBudgetNoticeDay/profileID/containerID/contextPackIDs/trigger/lastTriggeredAt/timeZone/dependsOn/pendingSince`；`TaskTrigger{kind,value,debounceSeconds,minIntervalSeconds,keywords,keywordMode,token,signingSecret,requireTimestamp,previousSigningSecret,previousSecretExpiresAt,excludeKeywords,conditions,lastSkipReason}`（`Features/Agent/AgentScheduler.swift:19-160`）。
- **EXISTS**：`AgentScheduler` 持久化 `tasks` 到 `DiskStore` key `agent-scheduled-tasks`（`:144,244,301-303`）；配置写入分散在 `add`/`addBuiltin`/`scheduleWorkflow`/`remove`/`remove(named:)`/`removeWorkflowSchedule`/`setEnabled`/`setTarget`/`setTrigger`/`setQuietDeferral`/`updateFromRemote`/`setRetryLimit`/`setDailyTokenBudget`/`setChain`/`setDependencies`/`setContextPacks`/`setTimeZone` 等（`:288-310,444-475,524-572,705-717,910-970,1047-1050,1773-1777`）；`save()` 单点写盘（`:301-303`）；`exportJSON/importJSON` 仅覆盖部分字段且按名跳过（`:366-442`）；`restoreTasks` 整表替换（`:296-299`）；`TaskTriggerCenter.shared.reload()` 在 trigger 变更后调用（`:288-293`）。
- **EXISTS（可复用）**：`TaskRunArchiveCore/Service/Sheet`（W-12）只处理运行记录，明确不动任务定义（`Features/Agent/TaskRunArchiveCore.swift:6`；`TaskRunArchiveService.swift:28-43`）；`FilterListHistoryCore`/`PromotionIdentityHistoryCore` prune/dedupe/restore 模式；`TaskDAGCore` 防环/依赖校验（`AgentScheduler.swift:936-969` 使用）；`TaskTriggerCenter` reload；备份服务整表任务快照但不构成历史（`BackupService.swift:135-140,482-504`）。
- **MISSING**：无 `TaskConfigHistoryCore/Store/Service/Sheet`；无任务配置版本/差异/确认恢复/桥端点/快照；webhook 密钥字段目前与配置同结构，若整体快照会泄漏 token/signingSecret。

### 5.3 设计契约

**新增 Foundation-only `Features/Agent/TaskConfigHistoryCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum TaskConfigHistoryCore {
    static let schema = "task-config-history/1"
    static let maxPerTask = 5
    static let maxTotal = 200
    static let maxPromptBytes = 64 * 1024
    static let maxSnapshotBytes = 256 * 1024

    enum Reason: String, Codable, Equatable, Sendable {
        case create, change
        case beforeRestore = "before-restore"
        case restore
    }

    struct TriggerConfig: Codable, Equatable, Sendable {
        var kind: String
        var value: String
        var debounceSeconds: Int?
        var minIntervalSeconds: Int?
        var keywords: [String]?
        var keywordMode: String?
        var excludeKeywords: [String]?
        var requireTimestamp: Bool?
        var conditions: [TaskTriggerCondition]?
        // 绝不包含 token / signingSecret / previousSigningSecret /
        // previousSecretExpiresAt / lastSkipReason
    }

    struct Config: Codable, Equatable, Sendable {
        var name: String
        var prompt: String
        var builtin: String?
        var recurrence: ScheduledTask.Recurrence
        var isEnabled: Bool
        var chainTo: String?
        var deferInQuietHours: Bool?
        var targetSessionID: UUID?
        var jobTemplate: String?
        var retryLimit: Int?
        var dailyTokenBudget: Int?
        var profileID: UUID?
        var containerID: UUID?
        var contextPackIDs: [UUID]?
        var timeZone: String?
        var dependsOn: [String]?
        var trigger: TriggerConfig?
    }

    struct Snapshot: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var taskID: UUID
        var capturedAt: Date
        var reason: Reason
        var config: Config
        var configHash: String
        var promptBytes: Int
    }

    struct HistoryFile: Codable, Equatable, Sendable {
        var version: Int
        var entries: [Snapshot]
    }

    struct Diff: Equatable, Sendable {
        var changedFields: [String]
        var promptCharDelta: Int
        var promptPreviewBefore: String?   // ≤160 字符（本地详情；桥默认不含正文）
        var promptPreviewAfter: String?
        var recurrenceChanged: Bool
        var triggerChanged: Bool
        var chainChanged: Bool
        var dependenciesChanged: Bool
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case taskNotFound = "task-not-found"
        case revisionNotFound = "revision-not-found"
        case invalidRevision = "invalid-revision"
        case confirmRequired = "confirm-required"
        case nameConflict = "name-conflict"
        case invalidGraph = "invalid-graph"
        case promptTooLarge = "prompt-too-large"
        case historyWriteFailed = "history-write-failed"
        case restoreFailed = "restore-failed"
    }

    static func config(from task: ScheduledTask) -> Config
    static func triggerConfig(from trigger: ScheduledTask.TaskTrigger) -> TriggerConfig
    static func contentHash(_ config: Config) -> String
    static func snapshot(of task: ScheduledTask, reason: Reason, now: Date = Date()) -> Result<Snapshot, Failure>
    static func record(_ snapshot: Snapshot, into entries: [Snapshot]) -> [Snapshot]
    static func prune(_ entries: [Snapshot]) -> [Snapshot]
    static func diff(current: Config, snapshot: Config) -> Diff
    static func mergedSecretState(current: ScheduledTask, snapshot: Config) -> (trigger: ScheduledTask.TaskTrigger?, secretPreserved: Bool)
    static func apply(_ snapshot: Snapshot, to current: ScheduledTask, now: Date = Date()) -> ScheduledTask
}
```

- `Config` 白名单排除运行态字段（`lastFiredAt/lastTriggeredAt/lastResult/lastBudgetNoticeDay/pendingSince`、`trigger.lastSkipReason`）和 webhook 密钥（`token/signingSecret/previousSigningSecret/previousSecretExpiresAt`）；`TriggerConfig` 结构不声明密钥字段，桥/导出不可能意外带出。
- `snapshot`：prompt UTF-8 ≤64KB、整体 JSON ≤256KB，超限 `.promptTooLarge`（跳过捕获，不阻塞任务保存）；`record` 同任务最新 `configHash` 相同跳过，新条目前插；`prune` 每任务最新 5 + 全局最新 200（按 capturedAt/ID 稳定）。
- `diff`：比较 `name/prompt/builtin/recurrence/isEnabled/chainTo/deferInQuietHours/targetSessionID/jobTemplate/retryLimit/dailyTokenBudget/profileID/containerID/contextPackIDs/timeZone/dependsOn/trigger`，输出 changedFields 固定顺序；prompt 预览 ≤160 字符（仅本地 Sheet；桥 diff 默认不含正文）。
- `mergedSecretState`/`apply`：恢复时保留当前 `id/createdAt` 与运行态字段；若 snapshot.trigger 非 nil 且 `kind == "webhook"`，把当前任务 `trigger` 的 `token/signingSecret/previousSigningSecret/previousSecretExpiresAt`（存在时）合并到恢复后的 trigger（`secretPreserved` = 当前任一种密钥存在）；当前无密钥则恢复后 trigger 密钥为 nil 并返回 warning `webhook-secret-missing`；snapshot.trigger 为 nil/非 webhook 不携带/不清除当前密钥到其它 kind；`isEnabled` 作为配置按快照恢复。

**Store `Features/Agent/TaskConfigHistoryStore.swift` + 接线（`AgentScheduler`）**

- 本地非同步 `DiskStore` key `agent.taskConfigHistory`；`@Published private(set) var entries: [Snapshot]` + `loadWarning`；坏文件回退空 + warning。
- `capture(tasks: [ScheduledTask], now: Date = Date())`：遍历 tasks，取 `TaskConfigHistoryCore.snapshot`；比对该任务最新条目 hash 相同跳过；否则插入 `.change`（该任务首次自动捕获记 `.create`）；超限跳过并记日志；prune 后写盘；同步清理已删除任务 ID 的历史条目。
- `AgentScheduler.save()` 末尾调用 `TaskConfigHistoryStore.shared.capture(tasks: tasks)`，自动覆盖所有配置写入点（add/import/remote/Agent 工具/设置页）；批处理 `importJSON`/`restoreTasks` 用局部抑制标志只捕获最终态（避免中间版本耗尽配额）；`save()` 由运行态 `lastFiredAt` 触发时因 hash 不含运行态不会产生新版本。
- 移除任务（`remove`/`remove(named:)`/`removeWorkflowSchedule`）后 `capture` 会 prune 已删任务历史；不提供“复活已删任务”回滚。
- Service `Features/Agent/TaskConfigHistoryService.swift`（`@MainActor`）：
  - `list(taskID, limit=5)`、`detail(taskID, entryID)`、`diff(taskID, entryID)`；
  - `restore(taskID, entryID, confirm, now)`：`confirm:true`；任务存在；snapshot 匹配任务；校验 prompt/大小/字段；**名称冲突**：若 snapshot.name 与除该任务外其它任务同名 → `name-conflict`；**图校验**：以候选恢复后的任务集验证 `TaskDAGCore` 依赖/链环 → 失败 `invalid-graph`；捕获当前 `.beforeRestore`（写失败 `history-write-failed`，零改动）；调用 `AgentScheduler.shared.applyConfigSnapshot(_:now:)`（新方法：用 `TaskConfigHistoryCore.apply` 替换该任务配置保留运行态/merge secrets，写盘且抑制自动重复捕获；随后 `TaskTriggerCenter.shared.reload()`）；成功后 `capture` `.restore`（或写入 `.restore` 条目）；返回 `{ok, taskID, entryID, restoredAt, webhookSecretPreserved, warnings}`；异常回滚任务数组到调用前快照（内存+写盘）返回 `restore-failed`。
  - `clear(taskID, confirm)` 清该任务历史（`confirm:true`），不改任务/运行记录。
- 桥端点（`AutomationServer+TaskConfigHistory.swift` + ep/routes）：
  - `GET /agent/tasks/config-history?id=<uuid>&limit?` → `{ok, taskID, entries:[{id, capturedAt, reason, name, summary, configHash, current}]}`（不返回 prompt/密钥）
  - `GET /agent/tasks/config-history/detail?id=<uuid>&entryID=<uuid>` → `{ok, entryID, config 摘要/差异 vs 当前, prompt 字符差异, restoreAllowed}`（摘要不返回完整 prompt）
  - `POST /agent/tasks/config-history/restore` `{id, entryID, confirm:true}` → receipt + warnings
  - `POST /agent/tasks/config-history/clear` `{id, confirm:true}` → `{ok, removed}`
  - ep 文档、`docs/BRIDGE.md`、`tests/targeted.json`；错误统一 `{ok:false, code, error:"Error: <code>"}`。
- UI `Features/Agent/TaskConfigHistorySheet.swift`：`AgentTasksView` 任务行菜单 `Config History…`；列表显示时间/原因/名称/关键字段摘要/current；详情显示字段 diff、节奏文本、链/依赖/触发器变化、prompt 字符差与截断预览；`Restore This Version…` 确认（说明恢复配置不改运行记录/队列，webhook 密钥保留当前状态，若缺密钥会给警告）；`Clear History…` 确认；错误/结果 banner；AX ID `task.config.history.sheet/list/row/diff/restore/confirm/clear/result`；固定 fixture `TaskConfigHistoryFixtureView` 快照 `taskconfighistory`。

### 5.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| 新建任务 | 首次捕获 `.create` 版本（配置 hash） |
| 修改 prompt/节奏/启用/链/依赖/触发器/预算/时区/Context Pack | `save()` 自动捕获新版本；同 hash 不重复 |
| 仅运行态变化（lastFiredAt/lastResult/trigger.lastSkipReason 等） | hash 不变，不产生版本，不写历史 |
| 批量导入/备份恢复 | 抑制中间保存，只捕获最终配置一次 |
| 单任务 >5 版 / 全局 >200 | prune 保留最新 5/200，旧条目淘汰 |
| prompt >64KB / JSON >256KB | 跳过捕获（不阻塞任务保存）；历史无新版本 |
| 删除任务 | 任务移除后其历史清掉；不能复活 |
| 恢复缺 confirm | `confirm-required`，零改动 |
| 未知任务/条目 | `task-not-found` / `revision-not-found` / `invalid-revision` |
| 恢复名字与其它任务冲突 | `name-conflict`，零改动 |
| 恢复引入链/依赖环 | `invalid-graph`（复用 `TaskDAGCore`），零改动 |
| 恢复 webhook 触发器且当前任务有密钥 | 恢复配置 + 保留当前 token/signing/previous 密钥；`secretPreserved:true` |
| 恢复 webhook 触发器且当前无密钥 | 恢复配置；warnings 含 `webhook-secret-missing`；不伪造密钥 |
| 恢复成功 | 配置字段来自快照，运行态/ID/createdAt 保持；当前配置先存 `.before-restore`；新增 `.restore` 记录；`TaskTriggerCenter.reload()` |
| 恢复写盘/替换失败 | 回滚到恢复前数组并返回 `restore-failed`/`history-write-failed` |
| 清空历史 | 只删该任务历史条目；任务配置/运行记录不动 |

错误码统一 `{ok:false, code, error:"Error: <code>"}`：`invalid-input`、`task-not-found`、`revision-not-found`、`invalid-revision`、`confirm-required`、`name-conflict`、`invalid-graph`、`prompt-too-large`、`history-write-failed`、`restore-failed`。

### 5.5 UI 线框

```
┌─ Task Config History · Nightly report ──────────────────────────────┐
│ Current · every day 09:00 · enabled · chain → digest                │
│ ┌ Versions ─────────────────┐ ┌ Diff vs current ────────────────────┐ │
│ │ 12-19 14:20 change current│ │ Prompt: +42 chars                    │ │
│ │ 12-19 11:05 change        │ │ Schedule: daily 08:30 → daily 09:00  │ │
│ │ 12-18 09:00 create        │ │ Chain: (none) → digest               │ │
│ └───────────────────────────┘ │ Trigger: webhook · conditions +1     │ │
│                                │ Webhook secrets: current kept        │ │
│                                └──────────────────────────────────────┘ │
│ [Restore This Version…] [Clear History…]                      [Close]│
│ Confirm: Restore 12-18 09:00? Runtime fields/runs/queue stay;        │
│ current webhook secrets (if any) are preserved; current config saved.│
└──────────────────────────────────────────────────────────────────────┘
```

### 5.6 性能与安全预算

- 每任务 5 版/全局 200 版；单 snapshot ≤256KB、prompt ≤64KB；`save()` 捕获只做内存 hash 比较 + 小文件写（仅在变化时），不影响调度 evaluation/投递主链；详情 diff O(字段+prompt长度)。
- 安全：快照/桥/UI 摘要不出现 webhook `token/signingSecret/previousSigningSecret`（结构本身无字段）；桥 list/detail 不返回完整 prompt（只返回长度/摘要，本地 UI 可显示截断预览 ≤160，避免日志/桥泄漏）；恢复不改运行记录/runs/queued/running；不触发 trigger/fire；不写其他任务（名称冲突/图校验失败零改）；备份/同步域不新增。

### 5.7 实现拆解与验收矩阵

- Core：`TaskConfigHistoryCore.swift` 进 harness + `testTaskConfigHistoryCore`：TriggerConfig 无密钥字段、config/view hash 忽略运行态与密钥、snapshot 大小限制、record 去重、prune 5/200、diff 字段、apply 保留 ID/createdAt/运行态并 merge 当前密钥、webhookSecretMissing 警告、移除任务 prune 行为。
- Store/Service/UI/桥：`TaskConfigHistoryStore` + `AgentScheduler.save`/批量抑制/restore hook + `TaskConfigHistoryService` + `TaskConfigHistorySheet` + `AgentTasksView` 入口 + fixture + 三语/AX。
- 定向 E2E `tests/task-config-history-e2e.py`（targeted `task-config-history`，≥18）：经 `/agent/tasks/create`、`/agent/tasks/dependencies`、`/agent/tasks/budget`、`/agent/tasks/timezone`、`/agent/tasks/chain`、`/agent/tasks/trigger`/condition/webhook 等现有路由改配置生成多版本；list/diff；运行态 `evaluate`/seed run 不产生版本；restore 缺 confirm/未知/name-conflict/invalid-graph（DAG 依赖冲突/环）零改动；正常恢复 prompt/节奏/预算/时区/链恢复、runs 原样保留、启用状态按配置恢复；webhook secret 保留（通过 rotate/signing 路由生成 secret 前后/恢复不改变发送/验证提示，只返回 warnings/secretPreserved，不返回 secret）；clear；重启持久化；快照 `taskconfighistory`。
- 回归：`task-run-history`、`task-run-archive`、`task-dag`、`task-conditions`、`task-triggers`、`task-spend`、`task-forecast`（按 targeted 注册实际）。
- 风险/回退：误触运行态/密钥 → Core 白名单 + E2E secret 不变/不出现；捕获拖慢调度 → `save()` 仅在 hash 变化写盘，运行态保存跳过；导入产生中间版本 → 批量抑制；恢复破坏依赖/链 → 图校验前置，失败零改。

### 5.8 风险与回退

- 恢复旧配置可能让任务按旧节奏运行；恢复成功后 `TaskTriggerCenter.reload()` 重新挂 trigger；UI 确认弹窗明确“会恢复节奏/启用/触发条件”，只不改运行记录/队列。
- 目标会话/Context Pack 旧 UUID 可能已不存在：沿用既有回退显示/调度逻辑，不在恢复时清理未知引用（保留原样供用户可见/再编辑）。
- 快照损坏/缺字段：回退空历史 + warning；不阻塞任务保存/调度；不自动重建历史。

---

## 6. ⑤ VideoPro V-15：代理缓存清理策略与安全清理计划（M）

### 6.1 用户场景

用户剪 4K/8K 项目时，VideoPro 自动为 >1080p 素材生成 960×540 H.264 代理，代理文件与 manifest 持续留在 `StorageRoot/VideoProProxies`。现在只有“清空全部”与单条移除；用户不知道哪些代理源文件已删除/变更、哪些成了孤儿文件、哪些正被打开项目使用，清空全部可能删掉正在生成/预览的代理，也无法按预算/年龄自动治理磁盘。需要只读预览清理计划、保护在用/生成中代理、按预算/年龄/孤儿/失效分类确认清理，且绝不动素材与工程。

### 6.2 现状依据（2026-12-19 `main` `aebfb559` 复核）

- **EXISTS**：`ProxyMediaStore` 管理 `entries: [sourcePath: Entry]` + `states`；`Entry{sourcePath,proxyPath,sourceModified,sourceSize}` 无 lastUsed/保护字段（`Features/VideoPro/ProxyMediaStore.swift:12-17,27-28`）；`needsProxy` >1920 长边（`:64-68`），`proxyURL(for:)` 仅当 source mtime/size 匹配且代理文件存在时有效（`:49-62`）；`generate` 写 manifest + `states=.generating/.ready/.failed`，失败清理输出（`:80-120`）；`removeProxy`/`clearAll`/`diskUsage`（`:118-144`）；`load/save` manifest 到 `VideoProProxies/manifest.json`（`:148-179`）；变更通知 `.videoProProxyChanged`（`:183-187`）。
- **EXISTS**：代理命令 `proxyOp status/on/off/generate/remove/clear`（`Features/VideoPro/VideoProCommands.swift:2391-2435`）；`MultiTrackEditorView` 素材池代理徽标/代理菜单（`:535-554,627-637`）；预览使用代理映射/失效回退原片（`VideoEditorStore.swift:2126-2132`，`ProxyMediaStore.swift:49-62`）；`VideoEditorStore` 打开会话/source 池（`VideoEditorStore.swift:50-53,184,210,1653-1656`）。
- **EXISTS（可复用模式）**：`DiagnosticGC` 双闸门（年龄+keepCount）纯逻辑（`Storage/DiagnosticGC.swift:33-45,60-84`）；`TranslationCache` LRU 淘汰计划（`Features/Translation/TranslationCache.swift:161-173`）；`VideoMixTransferService` 预览/确认/重新校验/应用事务模式。
- **MISSING**：`ProxyMediaStore` 无清理策略/预算/年龄/孤儿扫描/保护集合/预览/确认应用；`clearAll()` 不检查打开编辑器/生成中；`diskUsage` 只算 manifest 条目不算目录孤儿；无清理 Sheet/桥端点/快照；代理文件 mtime 可作最旧优先依据，尚无 lastUsed 字段。

### 6.3 设计契约

**新增 Foundation-only `Features/VideoPro/ProxyCacheCleanupCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum ProxyCacheCleanupCore {
    static let minMaxBytes: Int64 = 64 * 1024 * 1024          // 64 MB
    static let maxMaxBytes: Int64 = 64 * 1024 * 1024 * 1024   // 64 GB
    static let defaultMaxBytes: Int64 = 2 * 1024 * 1024 * 1024 // 2 GB
    static let defaultMaxAgeDays = 30
    static let maxAgeDaysRange = 1...365
    static let maxScanFiles = 5000
    static let maxPlanItems = 5000

    struct CleanupPolicy: Codable, Equatable, Sendable {
        var maxBytes: Int64 = defaultMaxBytes
        var maxAgeDays: Int = defaultMaxAgeDays   // 0 = 关闭年龄淘汰
        var removeOrphans: Bool = true
        var removeStale: Bool = true
    }

    struct EntryInput: Equatable, Sendable {
        var sourcePath: String
        var proxyPath: String
        var sourceModified: Double
        var sourceSize: Int64
    }

    struct ProxyFile: Equatable, Sendable {
        var path: String
        var bytes: Int64
        var modifiedAt: Date
        var isRegularFile: Bool
        var isSymlink: Bool
    }

    struct PlanItem: Equatable, Sendable {
        var proxyPath: String
        var sourcePath: String?
        var bytes: Int64
        var reason: Reason
        var lastModifiedAt: Date
    }

    enum Reason: String, Codable, Equatable, Sendable {
        case stale = "stale"
        case orphan = "orphan"
        case overAge = "over-age"
        case overBudget = "over-budget"
    }

    struct Plan: Equatable, Sendable {
        var policy: CleanupPolicy
        var scannedBytes: Int64
        var reclaimBytes: Int64
        var projectedBytes: Int64
        var items: [PlanItem]
        var protectedPaths: [String]
        var skippedSymlinks: [String]
        var warnings: [String]
        var truncated: Bool
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidPolicy = "invalid-policy"
        case invalidPath = "invalid-path"
        case scanFailed = "scan-failed"
        case confirmRequired = "confirm-required"
        case applyBusy = "apply-busy"
        case deleteFailed = "delete-failed"
    }

    static func normalizePolicy(_ policy: CleanupPolicy) -> Result<CleanupPolicy, Failure>
    static func plan(entries: [EntryInput], files: [ProxyFile],
                     protectedProxyPaths: Set<String>, generatingProxyPaths: Set<String>,
                     policy: CleanupPolicy, now: Date) -> Result<Plan, Failure>
    static func validateProxyPath(_ path: String, root: String) -> Bool
    static func planBridgeJSON(_ plan: Plan) -> [String: Any]
}
```

- `plan` 纯逻辑：
  - 先过滤非 regular/symlink 文件（不进候选，记 `skippedSymlinks`）；只处理 `root=VideoProProxies` 下的代理文件；`protectedProxyPaths`/`generatingProxyPaths` 永远不删（即使 stale/orphan/over-budget），列 `protectedPaths` 保护计数。
  - manifest 条目：`source` 不存在/mtime/size 不匹配（用输入 source stat；不读取大文件）→ `stale` 候选（若 `removeStale`）；有效但代理文件 mtime 年龄 >`maxAgeDays`（`maxAgeDays>0`）→ `overAge`；文件系统有但 manifest 无引用（且不在保护集合）→ `orphan`（若 `removeOrphans`）；非 orphan/stale/age 的候选按文件 mtime 升序做预算淘汰直到 `scannedBytes - reclaimBytes <= maxBytes` → `overBudget`。所有候选按原因（stale→orphan→overAge→overBudget）与 mtime 最旧优先排序，去重同一路径，cap `maxPlanItems`（超限 `truncated=true`）；应用重算计划不依赖缓存。`reclaimBytes`/`projectedBytes` 按实际文件 bytes。
  - `normalizePolicy` 校验 maxBytes 范围/default、maxAgeDays 0 或 1…365；非法 → `invalid-policy`。
  - `validateProxyPath` 标准化路径必须在 root 下且不以 `..` 越界（服务层同时检查 symlink 组件/文件）。
- Service `Features/VideoPro/ProxyCacheCleanupService.swift`（`@MainActor`）：
  - `protectedProxyPaths()`：从 `VideoEditorStore` 所有打开会话（`sessions`/`active`）的 sources/clips 源路径派生代理路径（与 `ProxyMediaStore` 同一个 `ProxyMediaStore.proxyLocation(for:)` 纯静态 helper，避免逻辑漂移）；`generatingProxyPaths()`：`ProxyMediaStore.states` 中 `.generating` 的 source 对应代理路径。
  - `loadPolicy()/savePolicy()`：`AppPrefs.defaults` key `videopro.proxyCleanupPolicy`（编码 JSON，Optional 兼容）；默认值；仅本机。
  - `preview(policyOverride?) -> [String: Any]`：读取 `ProxyMediaStore.entries` + 枚举 `VideoProProxies` 目录（后台 detached 扫描；限制 5000 文件/不跟随 symlink）+ 保护集合 → Core.plan → `planBridgeJSON`（只返回路径/字节/mtime/原因/计数，不读媒体内容）。
  - `apply(policyOverride?, confirm: Bool, now:) -> [String: Any]`：`confirm != true` → `confirm-required`；防止并发（`applying` 标志 → `apply-busy`）；重算新鲜 plan（不信任客户端旧计划）；逐一删除计划项：再次校验路径在 `VideoProProxies` 内/非 symlink/不是受保护/仍未被生成中；删文件、失败加入 `failed:[{path,code}]` 并继续其它项；对成功清理的 manifest 条目移除（`ProxyMediaStore.removeEntries(for paths:)` 新方法：更新 entries/states、保存 manifest、发一次 `.videoProProxyChanged`）；删除孤儿文件无需 manifest 变更；返回 `{ok, deletedCount, reclaimedBytes, failed, skippedProtected, projectedBytes, planReasonCounts}`；不触碰源媒体、叠加层/导出/工程/LUT/proxy 生成开关。
  - `apply` 中若某文件删除失败保留 manifest 条目（下次可重试）并返回失败清单；不影响其它项。
- 桥端点（`AutomationServer+ProxyCleanup.swift` + ep/routes）：
  - `POST /video/proxies/cleanup/preview` `{policy?:{maxBytes?,maxAgeDays?,removeOrphans?,removeStale?}}` → `{ok, policy, scannedBytes, reclaimBytes, projectedBytes, items:[{proxyPath,sourcePath?,bytes,reason,modifiedAt}], protectedCount, skippedSymlinks, warnings, truncated}`
  - `POST /video/proxies/cleanup/apply` 同上 + `confirm:true` → `{ok, deletedCount, reclaimedBytes, failed:[{path,code}], skippedProtected, projectedBytes, policy}`；失败 `confirm-required`/`apply-busy` 等。
  - ep 文档、`docs/BRIDGE.md`、`tests/targeted.json`；不改既有 `/video/edit` proxy op 语义（保留 clear 兼容，仅新增安全计划路径）。
- UI `Features/VideoPro/ProxyCleanupSheet.swift`：从 `MultiTrackEditorView` 代理菜单/素材池按钮 `Proxy Storage…` 打开；顶部 policy 控件（预算 Picker/Stepper 64MB–64GB、最大年龄 0/1–365 天、清孤儿/清失效开关）；“重新扫描”预览；统计（扫描字节/可回收/清理后估算/受保护数/符号链接跳过）；分类列表（原因 badge、代理文件名、源路径 basename、字节、mtime）；`Clean Up…` 按钮确认弹窗（说明仅删代理缓存，不删源媒体/工程/导出，正在使用/生成中受保护；若失败逐项列出）；结果条；AX ID `video.proxy.cleanup.sheet/policy.maxBytes/policy.maxAgeDays/policy.orphans/policy.stale/preview/apply/result/items`；fixture `VideoProxyCleanupFixtureView` 快照 `videoproxycleanup`。
- 本地化：三语新键；不新增同步域/Rust/网络。

### 6.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| 无代理 / 无目录 | preview ok，scanned 0/reclaim 0/items []；不创建目录 |
| 源存在且 mtime/size 匹配、代理有效、不超限不超龄 | `keep`（不在 items） |
| 源缺失/源 mtime 或 size 变化 | `stale`（若 removeStale）+ 可删；否则保留 |
| manifest 无引用的代理目录普通文件 | `orphan`（若 removeOrphans）；受保护路径跳过 |
| 代理文件年龄 > maxAgeDays | `overAge`；0 关闭年龄规则 |
| 总字节 > maxBytes | 非 stale/orphan/overAge 候选按 mtime 最旧→新淘汰到预算内 `overBudget` |
| 源正被打开编辑器引用或 `states == .generating` | 永不删除（任何 reason 都跳过），列 protectedCount |
| 符号链接/非普通文件/越界路径 | 跳过 + warning/skippedSymlinks，不跟随不删除 |
| 应用缺 confirm | `confirm-required`，零删 |
| 并发 apply | `apply-busy`，零第二次执行 |
| 文件删失败 | 该条记 failed；其它继续；manifest 条目保留；返回 failed 明细 |
| 应用成功 | 删对应代理文件/孤儿、移除 manifest 条目/states、发一次 `.videoProProxyChanged`；源媒体/工程/导出/预览源状态不变（编辑器重建回退原片/代理） |
| 既有 clearAll | 保留旧 API 行为（兼容）；新 UI 默认走策略清理；文档标注差异 |

错误码统一 `{ok:false, code, error:"Error: <code>"}`：`invalid-policy`、`invalid-path`、`scan-failed`、`confirm-required`、`apply-busy`、`delete-failed`。

### 6.5 UI 线框

```
┌─ Proxy Storage ─────────────────────────────────────────────────────┐
│ Disk budget  [2 GB ▾]   Keep at most [30] days (0 = off)            │
│ [x] Remove stale proxies (source changed/missing)                   │
│ [x] Remove orphan proxy files                                       │
│ Scanned 3.8 GB · Reclaim 1.9 GB · After 1.9 GB · Protected 2        │
│ ┌ Proxy file / source ─────────────── Reason ─── Size ── Age ─────┐ │
│ │ 3f9a-clipA.mp4 · /Volumes/.../A.mp4 stale      640 MB   18d     │ │
│ │ 8c21-old.mp4 (no source entry)      orphan     210 MB   40d     │ │
│ └─────────────────────────────────────────────────────────────────┘ │
│ [Rescan] [Clean Up 1.9 GB…]                              [Close]    │
│ Clean only proxy cache files; source media, projects and exports    │
│ are never touched. In-use / generating proxies are protected.       │
└─────────────────────────────────────────────────────────────────────┘
```

### 6.6 性能与安全预算

- 目录扫描在后台 detached；最多 5000 文件，只 stat 不读视频/不哈希；预览/清理主线程只赋值结果；删除逐项；单文件删除失败不影响其它；最多 5000 项 plan；列表 UI 可截断展示（只读预览数据总量有界）。
- 安全：路径必须规范化并确认在 `VideoProProxies` 根下、非 symlink、文件 regular；保护集合来自当前打开会话/生成中（派生 proxy name 与 `ProxyMediaStore` 同一实现 helper）；绝不删除源媒体/工程/导出/其他目录；不跟随符号链接；不改 `autoProxy` 偏好/Rust 下载。

### 6.7 实现拆解与验收矩阵

- Core：`ProxyCacheCleanupCore.swift` 进 harness + `testProxyCacheCleanupCore`：policy 校验/默认、stale/orphan/age/budget 真值、预算淘汰 oldest-first、保护路径跳过、symlink/越界拒绝、计划排序/去重/上限/truncated、projected/reclaim 计算、bridge JSON 不含源内容。
- Service/Store/UI/桥：`ProxyMediaStore` 增 `proxyLocation(for:)` 纯静态命名 helper + `removeEntries(for:)` 批量更新；`VideoEditorStore` 提供打开会话 source 路径集合 helper；`ProxyCacheCleanupService`；`ProxyCleanupSheet` + `MultiTrackEditorView` 入口 + fixture + 三语/AX。
- 定向 E2E `tests/video-proxy-cleanup-e2e.py`（targeted `video-proxy-cleanup`，≥18）：封闭 dataDir 下准备 `VideoProProxies` 目录+manifest+临时 fake proxy 文件与源文件（不用大视频，文件内容小，用 mtime/大小模拟），含有效 keep、源缺失 stale、源变更 stale、orphan、超龄、超预算、受保护（通过打开工程/或编辑会话引用源）、symlink；preview 断言分类/字节/保护/不写；apply 缺 confirm/busy/非法 policy；确认清理删除计划文件+manifest 条目、保留 keep/保护/源媒体；逐项失败场景（只读/不可删目录文件模拟）回执 failed；清理后 `.videoProProxyChanged`/状态；快照 `videoproxycleanup`；回归 `video-preview-lifecycle`、`video-project-pack`、`video-project-save-history`、`video-media-pool`。
- 风险/回退：误删源文件 → 仅 `VideoProProxies` 内 regular 文件+保护集合+路径 guard；误删在用代理 → 会话源派生保护/generating 保护；磁盘清理失败 → 逐项 failed + manifest 保留；策略误配置 → 校验范围/默认值/确认弹窗。

### 6.8 风险与回退

- “LRU”实际按代理文件 mtime 最旧优先（manifest 无 lastUsed；本版不加字段以保持旧 manifest/结构兼容）；UI 文案说明按文件时间而非真实访问时间，避免过度承诺。
- 旧 `clearAll` 仍可由旧调用/桥 op 使用，存在不保护在用代理风险；文档明确新入口走策略清理；不破坏现有桥兼容。
- 源文件移动后重链（V-11）可能让旧代理变 stale；清理后预览按既有失效检测回退原片/重新生成，不影响导出（导出始终原片）。

---

## 7. ⑥ ImagePro I-14：自定义图像模板库与 `desire-image-templates/1` 迁移包（M–L）

### 7.1 用户场景

用户做封面/社媒/海报时反复使用同一组画布尺寸与起始文字/形状/调整层（例如 1280×720 封面 + 标题栏 + 角标形状 + 调色层），但当前只有 8 个固定内置尺寸模板，且菜单 `New Document` 只能新建空白画布/一个透明底层，不能保存自己的模板、不能带起始可编辑层、不能把模板分享到另一台机器。需要本机自定义模板库（创建/从当前文档捕获/应用为新文档/管理）、模板包 `desire-image-templates/1` 的导出/冲突预览/应用，以及新文档入口；模板只含尺寸与可再编辑规格，不含图片/路径/外部文件/渲染结果。

### 7.2 现状依据（2026-12-19 `main` `aebfb559` 复核）

- **EXISTS**：`ImageEditorTemplate` 内置 8 个固定尺寸模板（`Features/ImagePro/ImageEditorTemplate.swift:5-22`）；`ImageEditorView` 的 `New Document`/`Canvas Size` 菜单只遍历 `ImageEditorTemplate.all`（`ImageEditorView.swift:325-354,1317-1319`）；桥/命令 `template` 只查内置模板并走 `session.makeNewDocument`，`newdoc` 只尺寸（`ImageEditorCommands.swift:575-608`）；新建文档始终 transparent base layer（`ImageEditorSession.swift:321-349`，`ImageEditorDocument.swift:155-165`）。
- **EXISTS**：文档已有可复用层添加 API：`addTextLayer(spec: ImageTextSpec)`（`ImageEditorDocument.swift:520-549`）、`addShapeLayer(spec: ImageShapeSpec, name:)`（`:570-584`）、`addAdjustmentLayer(adjust:filter:mask:name:)`（`:551-568`）、`addLayer`（`:881-893`）；`ImageTextSpec`/`ImageShapeSpec` 为 Codable `nonisolated struct`（`ImageEditorTool.swift:226-280`）；`ImageAdjustParams` 与子项 clamped 规则（`ImageColorGrading.swift`）。
- **EXISTS（可复用包/存储模式）**：`ImagePresetPackCore`（`desire-image-presets/1`、校验/冲突 rename/skip/replace/上限/packHash，`ImagePresetPackCore.swift:1-33,202-212,344+`）；`ImagePresetPackService` 路径守卫/≤1MB/预览/应用全量校验（`ImagePresetPackService.swift:1-60,80-225`）；`ImagePresetLibrarySheet` + snapshot fixture（`ImagePresetLibrarySheet.swift`）；`ImageTextPresetStore` 等本地 DiskStore ObservableObject（`ImageTextPresetStore.swift:6-46`）。
- **MISSING**：无自定义模板模型/Store/磁盘键/模板包 schema/桥路由/Sheet/快照；`ImageEditorTemplate` 仅固定数组无 UUID/作息/起始层/背景；无 `save as template`/`Manage Templates`/import preview/conflict 处理。

### 7.3 设计契约

**新增 Foundation-only `Features/ImagePro/ImageTemplateCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum ImageTemplateCore {
    static let schema = "desire-image-templates/1"
    static let maxFileBytes = 1_000_000
    static let maxTemplates = 50          // 自定义模板上限
    static let maxNameLength = 80
    static let maxStarterLayers = 12
    static let maxSide = 32768
    static let maxPixels = 250_000_000    // 与 LargeImagePolicy.rejectPixels 一致；100MP 确认在 Service/Guard
    static let maxTextLength = 4_000
    static let maxShapePoints = 512

    enum LayerKind: String, Codable, CaseIterable, Sendable { case text, shape, adjust }

    enum ConflictPolicy: String, Codable, CaseIterable, Sendable { case rename, skip, replace }

    struct StarterLayer: Codable, Equatable, Sendable, Identifiable {
        var id: UUID = UUID()
        var kind: LayerKind
        var name: String?
        var textSpec: ImageTextSpec?         // kind == .text 时必填
        var shapeSpec: ImageShapeSpec?       // kind == .shape 时必填
        var adjust: ImageAdjustParams?       // kind == .adjust 时至少 adjust/filter 之一
        var filterRaw: String?               // ImageFilterPreset rawValue 或 nil
    }

    struct Template: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var name: String
        var width: Int
        var height: Int
        var backgroundHex: String?           // #RRGGBB；nil = transparent；可选
        var starterLayers: [StarterLayer]
        var createdAt: Date
        var updatedAt: Date
    }

    struct Pack: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: Date
        var templates: [Template]
    }

    struct ConflictPlan: Equatable, Sendable {
        struct Item: Equatable, Sendable {
            var action: String               // add | rename | skip | replace
            var incomingName: String
            var resultName: String?
            var existingID: UUID?
            var reason: String?              // duplicate-name / max-templates
        }
        var items: [Item]
        var addCount: Int
        var renameCount: Int
        var skipCount: Int
        var replaceCount: Int
        var requiresConfirm: Bool
        var truncated: Bool
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidTemplate = "invalid-template"
        case invalidName = "invalid-name"
        case canvasTooLarge = "canvas-too-large"
        case tooManyTemplates = "too-many-templates"
        case tooManyLayers = "too-many-layers"
        case unsupportedSchema = "unsupported-schema"
        case fileTooLarge = "file-too-large"
        case invalidPack = "invalid-pack"
        case noTemplates = "no-templates"
        case outputExists = "output-exists"
        case confirmRequired = "confirm-required"
        case packChanged = "pack-changed"
        case writeFailed = "write-failed"
    }

    static func validate(_ template: Template) -> Failure?
    static func validateStarterLayer(_ layer: StarterLayer) -> Failure?
    static func normalizeHex(_ raw: String?) -> String?
    static func encodePack(_ templates: [Template], exportedAt: Date) -> Data?
    static func decodePack(_ data: Data) -> Result<Pack, Failure>
    static func packHash(_ data: Data) -> String
    static func conflictPlan(imported: [Template], existing: [Template],
                             policy: ConflictPolicy) -> ConflictPlan
    static func makeID(now: UUID = UUID()) -> UUID
}
```

- 模板名校验：去首尾空白后 1–80 字符、不含控制字符、不区分大小写去重（现有模板冲突按名称）；尺寸 `1...maxSide` 且 `width*height <= maxPixels`（100MP 确认仍由现有 `LargeImageGuard` 在 Service/UI 执行；模板本身 >250MP 拒绝）；背景色仅 `#RRGGBB`；起始层 ≤12，`kind` 与规格对应：
  - `.text`：`textSpec` 必填且 `text` 去空白非空、长度 ≤`maxTextLength`（其余字段复用 `ImageTextSpec` 默认/范围校验，必要时用 `ImageTextSpec` 现有约束/clamp）；
  - `.shape`：`shapeSpec` 必填，形状类型合法/点数量 ≤`maxShapePoints`，坐标/尺寸有限值（复用现有 `ImageShapeSpec` 规则）；
  - `.adjust`：`adjust` 和/或 `filterRaw` 至少一个非 nil；`filterRaw` 必须能在 `ImageFilterPreset` 枚举映射；填入参数后走既有 `ImageAdjustParams.clamped`（不新增参数范围）。
  - 校验失败返回明确 code；不包含位图/文件路径/外链/字体路径。
- `encodePack`：`Pack` JSON（sortedKeys、prettyPrinted 或紧凑稳定编码；≤1MB），写入前 `decodePack`+校验 roundtrip；`decodePack` 先限大小、schema 必须 `desire-image-templates/1`、全量模板/起始层/名称/重复名（包内重复名视为 `invalid-pack` 或重命名？规定包内同名 → `invalid-pack`，由导出端保证唯一）；`packHash = SHA-256(data) 小写 hex`。
- `conflictPlan`：按大小写不敏感名称比对 existing；`rename` 默认：同名/包内重名生成 `"Name (2)"` 等唯一名（≤80 字符，必要时截断）；`skip`：同名跳过；`replace`：替换 existing（保留 existing.id？决定：`replace` 保留既有模板 ID、用导入内容更新 `name/width/height/backgroundHex/starterLayers/updatedAt`，`createdAt` 保持；`requiresConfirm=true`；替换后总模板数不超 50；超上限条目 `max-templates` skip/truncated 并计入 skipCount）。
- **Store `Features/ImagePro/ImageTemplateStore.swift`（`@MainActor ObservableObject`）**：本地 `DiskStore` key `image.documentTemplates` 存 `[Template]`（≤50）；坏文件回退空 + `loadWarning`；`add/update/delete`、`template(id:)`、`all`；所有写入全量校验后才持久化；删除/替换不动当前文档/工程；不新增同步域。
- **Service `Features/ImagePro/ImageTemplateService.swift`（`@MainActor`）**：
  - `applyTemplateToNewDocument(_ template: Template, session: ImageEditorSession) async -> [String: Any]`：先 `validate` + `LargeImageGuard.allowsCanvas(pixels:)`（复用现有 100MP 确认/250MP 拒绝；取消返回 `cancelled`）→ 调 `session.makeNewDocument(size:name:)`（已有新建文档）；若 `backgroundHex` 有值，通过现有填充路径填底（复用 `ImageEditorCommands.fill` 同一文档 API；若当前只有私有命令需抽内部 helper，不新增渲染引擎）；按序添加起始层：text→`addTextLayer(spec:)`、shape→`addShapeLayer(spec:name:)`、adjust→`addAdjustmentLayer(adjust:filter:mask:nil:name:)`（filter 字符串映射枚举）；每步结果检查非 nil（校验已保证，若仍失败返回 `partial-applied` warning 并保留已建内容？为避免半截模板，校验前保证所有 spec 可渲染文本/形状；服务遇 nil 中止并返回 `invalid-template`，已建文档保持不变并记录 warning；正常不触发）；返回 `{ok, templateID, name, width, height, starterLayers: appliedCount, skipped}`。新文档不会触碰当前工程直到新建确认（复用 `session.makeNewDocument` 的未保存提示/二段确认）。
  - `captureCurrentDocument(session:, name:) -> [String: Any]`：读 `session.document.canvasSize` 与 layers；只收集 `textSpec`/`shapeSpec`/`isAdjustment` 层，最多 12 层，保持层顺序；像素/图片等不支持层跳过并返回 `skippedLayers`；不复制位图/路径；若 width/height 超限/无名称报错；保存到 Store（不自动导出）。背景当前若可由现有填充/图层元数据读取则记录，否则 nil。
  - `exportPack(path:, ids?/names?, overwrite:)`：路径校验（非目录/父存在/非 symlink/`output-exists` 除非 overwrite true）；收集选中/全部自定义模板（0 条 `no-templates`）；encodePack；≤1MB；临时文件写+回读 decode/hash 校验+原子移到目标（overwrite true 先备份/失败恢复）；返回 `{ok, path, bytes, count, packHash}`。
  - `previewImport(path:, conflictPolicy?)`：路径/大小/非 symlink 校验；decode+全量 validate；`conflictPlan`；返回 `{ok, packHash, count, templates:[{name,width,height,starterLayerCount,backgroundHex}], plan:{items, addCount,...,requiresConfirm}}`；零 Store 写入。
  - `applyImport(path:, conflictPolicy, confirmReplace?, expectedPackHash?)`：重读并校验 packHash 若传入不符 `pack-changed`；全量 validate 后生成 plan；有 `replace` 且 `confirmReplace != true` → `confirm-required`；在内存构造新模板数组（add/rename/skip/replace）并全量校验 ≤50；成功后一次写 Store；失败零写；返回 `{ok, added, renamed, skipped, replaced, total, packHash}`；不碰当前文档/工程/图层。
  - `listPayload`/`saveTemplate`/`deleteTemplate` 供 UI/桥（save 可接收 captured template 字段或从当前 doc capture？桥 `save` 传入 name/width/height/backgroundHex/starterLayers 或只 name + 从活跃 session 捕获？为 E2E 可控，提供 `POST /image/templates/save` 接受完整模板字段；UI 捕获走 Service captureCurrentDocument 后保存）。
- **桥端点（`AutomationServer+ImageTemplates.swift` + ep/routes）**：
  - `GET /image/templates` → `{ok, templates:[{id,name,width,height,backgroundHex?,starterLayerCount,createdAt,updatedAt}], count, builtinCount}`（纯摘要，不含层规格/正文）
  - `POST /image/templates/save` `{name,width,height,backgroundHex?,starterLayers?:[object],id?:uuid}` → `{ok, id, template:{摘要}, count}`（创建/更新；校验失败 code）
  - `POST /image/templates/delete` `{id:uuid}` → `{ok, removed, count}`
  - `POST /image/templates/apply` `{id:uuid}` → 在当前会话新建文档并应用（同 UI 入口；大图护栏可能返回 cancelled；E2E 用桥验证新文档 canvas/layers）
  - `POST /image/templates/export` `{path:string, ids?:[uuid], overwrite?:bool}` → `{ok, path, bytes, count, packHash}`
  - `POST /image/templates/import/preview` `{path:string, conflictPolicy?:rename|skip|replace}` → preview payload
  - `POST /image/templates/import/apply` `{path:string, conflictPolicy?:rename|skip|replace, confirmReplace?:bool, expectedPackHash?:string}` → apply payload
  - ep 文档、`docs/BRIDGE.md`、`tests/targeted.json`；错误统一 `{ok:false, code, error:"Error: <code>"}`。
- **UI**：
  - `ImageEditorView` New Document/Canvas Size 菜单：内置模板 Section 保持原样；新增 `Custom Templates` Section（按 Store 顺序，选模板走 `ImageTemplateService.applyTemplateToNewDocument` 并保留未保存确认；Canvas Size 只改画布尺寸，不套起始层）与 `Manage Templates…` / `Save Current as Template…`。
  - `ImageTemplateLibrarySheet`：模板列表（名称/尺寸/层数/背景/时间）、新建/重命名/删除、`Save Current as Template…`（name 输入 + 捕获摘要/skippedLayers 提示）、`Export Template Pack…`、`Import Template Pack…`（选择文件 → 预览表/冲突计划/`Replace existing` 确认开关 → Apply）、错误/结果 banner；AX ID `image.templates.sheet/list/name/save/delete/apply/export/import.preview/import.apply/result`；固定 fixture `ImageTemplateLibraryFixtureView` 快照 `imagetemplatelibrary`。
  - 本地化：三语新键；避免与已有 `ImageEditorTemplate` 内置名称键冲突（复用既有 `New Document`/`Canvas Size` 等键）。

### 7.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| 保存/新建模板 | 全量 validate（name 1-80/唯一、尺寸 ≤32768 & ≤250MP、背景 `#RRGGBB` 可选、层 ≤12）→ Store 持久化；坏值拒绝 `invalid-template`/`invalid-name`/`canvas-too-large`/`too-many-layers` |
| 模板数达 50 再新增 | `too-many-templates`，Store 不变 |
| 从当前文档捕获 | 只取 text/shape/adjust 层（≤12），像素/图片层跳过并返回 `skippedLayers`；无支持层允许仅画布+背景模板 |
| 应用模板为新建文档 | 未保存确认/大图护栏（100MP 确认/250MP 拒绝/取消 `cancelled`）→ 新建透明画布 → 背景填充 → 按序加层；原文档/当前工程不残留部分层 |
| 从标准模板新建 vs 自定义 | 内置仍走原静态路径，不依赖 Store 文件；自定义按 UUID |
| 导出包 | 选 0 条 `no-templates`；>1MB `file-too-large`；父目录/路径/symlink 校验；已有输出无 overwrite `output-exists`；临时写+回读校验后移入 |
| 导入包 | 路径/大小/symlink/坏 JSON/schema 不符/包内重复名/非法模板 → `invalid-input`/`file-too-large`/`invalid-pack`/`unsupported-schema`/`invalid-template`，零 Store 写 |
| 冲突策略 | `rename` 生成唯一名；`skip` 跳过；`replace` 需 `confirmReplace:true` 否则 `confirm-required`；替换保留 existingID/createdAt；总模板 ≤50 超限 skip 并写 plan |
| 预览后包变化 | `expectedPackHash` 不符 → `pack-changed`，零写 |
| 应用导入成功 | 一次写入 Store，当前文档/工程/图层/剪贴板零改变 |
| 删除模板 | 仅删 Store 条目；已创建文档不受影响 |
| 损坏模板文件 | Store 回退空列表 + `loadWarning`；不阻断编辑器 |

错误码统一 `{ok:false, code, error:"Error: <code>"}`：`invalid-input`、`invalid-template`、`invalid-name`、`canvas-too-large`、`too-many-templates`、`too-many-layers`、`unsupported-schema`、`file-too-large`、`invalid-pack`、`no-templates`、`output-exists`、`confirm-required`、`pack-changed`、`write-failed`。

### 7.5 UI 线框

```
┌─ Template Library ───────────────────────────────────────────────────┐
│ ┌ Built-in (8) / Custom templates (3) ─────────────────────────────┐ │
│ │ [Cover 1280×720 · 3 layers · #101820]  [Apply] [Delete]           │ │
│ │ [Story 1080×1920 · 1 layer · transparent]  [Apply] [Delete]       │ │
│ └───────────────────────────────────────────────────────────────────┘ │
│ [Save Current as Template…] [Export Pack…] [Import Pack…]    [Close]  │
│ ┌ Import preview: brand-pack.templates.json · 4 templates ─────────┐ │
│ │ + New: Quote Card 1080×1080     ~ Rename: Cover (2)   = Replace?  │ │
│ │ [x] Confirm replace existing templates                            │ │
│ │ [Apply Import] [Cancel]                                            │ │
│ └───────────────────────────────────────────────────────────────────┘ │
└───────────────────────────────────────────────────────────────────────┘
```

### 7.6 性能与安全预算

- 模板 ≤50、层 ≤12、文本 ≤4000 字符、包 ≤1MB；校验/编码/解码 <100ms（无图片/无位图/无网络）；应用模板最多创建 12 个可编辑层（复用现有 `addTextLayer/addShapeLayer/addAdjustmentLayer`，无新渲染核心）；大画布仍受 `LargeImageGuard`（100MP 确认/250MP 拒绝）约束，避免内存峰值。
- 安全/隐私：模板/包只含尺寸与可编辑规格，绝不包含图片位图/项目路径/外部文件/文件 URL/字体路径/剪贴板；导入不执行脚本/不加载任意文件；包路径拒绝 symlink/目录/父不存在/覆盖未确认；不触碰当前工程/源文件；不新增同步域。

### 7.7 实现拆解与验收矩阵

- Core：`ImageTemplateCore.swift` 进 harness + `testImageTemplateCore`：模板/层校验各分支、名称长度/空白/控制字符、尺寸边界/像素上限、背景 hex 归一化/非法、层 kind 与 spec 对应、包 encode/decode roundtrip/schema/1MB/包内重名、packHash、conflictPlan 三策略/rename 唯一/上限/truncate/replace 保留 id、apply 结果全量校验。
- Store/Service/UI/桥：`ImageTemplateStore` + `ImageTemplateService` + `AutomationServer+ImageTemplates.swift` + `ImageTemplateLibrarySheet` + `ImageEditorView` 菜单入口 + fixture + 三语/AX；`ImageEditorCommands` 仅扩展 `template`/`savetemplate` 接口（如需）。
- 定向 E2E `tests/image-template-library-e2e.py`（targeted `image-template-library`，≥18）：封闭实例打开图像编辑器；`/image/edit` 新建文档/加文字/形状/调整层；`Save as Template`（或桥 save）后 `/image/templates` 列表；应用自定义模板新建文档断言 canvas/层数/各层规格（`state`/`/image/edit action=state`）；导出 pack 文件 ≤1MB/hash；导入预览/rename/skip/replace 冲突（replace 缺 confirm 拒绝；confirm 后 existing id 保留）；坏 pack/超大/schema/非法模板/零写；删除模板不影响已建文档；快照 `imagetemplatelibrary`；回归 `image-preset-pack`、`imagepro`、`image-object-preservation`、`image-project-save`。
- 风险/回退：大画布内存 → `LargeImageGuard` 前置；模板层渲染失败 → Core 预校验+运行时 nil 中止返回错误、不留半截模板层（新建文档可成为空新文档，报告明确错误）；覆盖/冲突 → 默认 rename、replace 确认；损坏 Store → 空+warning 可重建。

### 7.8 风险与回退

- 起始层只支持 text/shape/adjust；用户从复杂文档捕获时像素图层被跳过并显式 `skippedLayers` 提示，不宣称完整文档模板。
- 背景色填充若无法复用现有 fill 路径（无公开文档 API），0-day 决定仅保留 transparent 背景/去掉 `backgroundHex` 字段并记录偏差（模板核心仍完整）；不得为此新增渲染路径。
- 与 I-11 预设包互不影响：模板包只属于 `image.documentTemplates`，不覆盖 adjust/export/text/brush 预设。

---

## 8. ⑦ 办公 O-16：PDF 文档属性/批注/附件清理副本（M–L）

### 8.1 用户场景

用户准备把 PDF 发给外部/归档时，文件带作者/标题/主题/关键词/创建工具等文档属性、审阅批注/高亮/链接（可能含内部 URL 与评论）、嵌入附件与书签大纲；目前 `PDFPreflight` 只读提示风险，`PDFViewer` 只能逐条删批注/涂黑/压平/压缩/加密，不能一键生成“干净副本”。需要读取预览（只显示计数/键名，不显示原文/值/附件名/批注内容）→ 选择清理项 → 生成**新 .pdf 文件**（源只读不变）→ 重新打开回读校验清理生效、页面/文本保留；绝不原地覆盖源，不修改签名或伪造完整性。

### 8.2 现状依据（2026-12-19 `main` `aebfb559` 复核）

- **EXISTS**：`PDFPreflightCore` 只建模 `encrypted/locked/pageCount/scannedPages/textPages/annotationCounts/fieldCounts/hasSignatureFields/attachmentCount/hasOutline/scanLimited`，无 metadata 字段/清理选项（`Features/Browsing/PDFPreflightCore.swift:53-82`）；`PDFPreflightService` 已用 `CGPDFDocument` catalog `Names/EmbeddedFiles` 数附件（`PDFPreflightService.swift:21-34`），并只读遍历 PDFKit page annotations/Widget 计数与文档属性键（`:61-96`）；`OFFICE-SUPPORT.md:16` 明确未宣称清除 PDF 元数据/附件。
- **EXISTS**：`PDFWorkbenchModel` 打开 `PDFDocument`/fileURL/批注遍历/删除单条批注/压平/涂黑（`PDFWorkbenchModel.swift:12-60,507-570`）；`PDFViewerView` 导出菜单只有 Redacted/Flattened/Searchable/Compress/Compare/Watermark/Password（`PDFViewerView.swift:845-868`），无 Cleanup；`PDFRedactionVerifier` + `PDFRedactionVerifyCore` 已有独立回读/观察报告模式（`:12-158`）；`PDFSecurity` 输出新文件/失败删除、`PDFCompressor` 临时写→重开校验→原子替换已有新产物模式（`PDFCompressor.swift:49-120`）；`PDFFormFlattenCore` 输出守卫。
- **MISSING**：无 `PDFCleanupCore/Service/Sheet`；无属性/批注/附件/大纲清理副本、无预览计数/桥端点/快照；当前 `PDFFormFlatten` 仅栅格化表单、不负责清属性/附件；PDF 预检不返回 metadata key 数/不做输出校验。

### 8.3 设计契约

**新增 Foundation-only `Features/Browsing/PDFCleanupCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum PDFCleanupCore {
    static let maxScanPages = 300
    static let maxAnnotations = 5_000
    static let maxFields = 200
    static let maxIssues = 50
    static let maxMetadataKeys = 200

    struct Options: Codable, Equatable, Sendable {
        var removeMetadata: Bool = true
        var removeAnnotations: Bool = true      // 非 Widget 批注；默认保留表单域
        var removeFormFields: Bool = false      // 显式清除 Widget（表单不可再填）
        var removeAttachments: Bool = true
        var removeOutline: Bool = false
    }

    struct Counts: Equatable, Sendable {
        var pageCount: Int
        var scannedPages: Int
        var annotationCounts: [String: Int]     // 非 Widget 按 PDFAnnotation.type 计数
        var widgetCount: Int
        var fieldCounts: [String: Int]
        var attachmentCount: Int?
        var metadataKeyNames: [String]          // 仅键名，如 Title/Author/Subject/Keywords/Creator/Producer/CreationDate/ModDate
        var metadataValueBytes: Int
        var hasOutline: Bool
        var hasSignatureFields: Bool
        var scanLimited: Bool
    }

    struct Preview: Equatable, Sendable {
        var counts: Counts
        var warnings: [String]                  // signature-invalidated / form-fields-will-be-removed / outline-will-be-removed / encrypted / locked / scan-limited
    }

    struct Verification: Equatable, Sendable {
        var ok: Bool
        var issues: [Issue]                     // severity/code/path/detail
        var warnings: [String]
        var expectedPageCount: Int
        var outputPageCount: Int
        var textLengthDelta: Int                 // 输入/输出总文本长度差（应 0）
    }

    struct Issue: Codable, Equatable, Sendable {
        var severity: String                    // error | warning
        var code: String
        var path: String
        var detail: String
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case notFound = "not-found"
        case notPDF = "not-pdf"
        case invalidPDF = "invalid-pdf"
        case encryptedInput = "encrypted-input"
        case lockedInput = "locked-input"
        case sourceEqualsOutput = "source-equals-output"
        case outputExists = "output-exists"
        case scanLimited = "scan-limited"
        case writeFailed = "write-failed"
        case verifyFailed = "verify-failed"
    }

    static func normalizeOptions(_ options: Options) -> Options
    static func preview(counts: Counts, options: Options) -> Preview
    static func validatePaths(source: String, output: String, overwrite: Bool,
                              sourceIsSymlink: Bool, outputExists: Bool,
                              outputIsSymlink: Bool, parentExists: Bool) -> Result<Bool, Failure>
    static func expectedPostCounts(_ input: Counts, options: Options) -> Counts
    static func verify(input: Counts, output: Counts, options: Options,
                       textLengthInput: Int, textLengthOutput: Int) -> Verification
    static func previewBridgeJSON(_ preview: Preview) -> [String: Any]
    static func verifyBridgeJSON(_ verification: Verification) -> [String: Any]
}
```

- 预览 `Counts` 只从只读扫描读取：页数/扫描页数、批注类型计数、Widget 数、字段类型计数、附件计数（CGPDF `Names/EmbeddedFiles`，无法读取为 nil + warning；`removeAttachments` 在 attachmentCount nil 时仍尝试重写，但 verify 要求输出无 `EmbeddedFiles`/附件计数 0 才算通过）、`metadataKeyNames`（仅标准键名）+ `metadataValueBytes` 总和（不返回每个值/不返回任何内容）、outline/signature 标志；不返回页面文本、表单值、附件名、批注内容/URL；超 300 页/5000 批注/200 字段标 `scanLimited`（预览可继续；apply 直接返回 `scan-limited` 拒绝，避免假清理）。
- `preview` 警告：`signature-invalidated`（签名域存在，重写可能使签名失效，不做签名修复）、`form-fields-will-be-removed`（`removeFormFields` 且 widgetCount>0）、`outline-will-be-removed`、`remove-metadata` 等可在 UI 显示；`removeAnnotations` 默认只删非 Widget，`removeFormFields:true` 才删 Widget/字段。
- `validatePaths`：source 必须存在常规文件非 symlink/目录；output 标准化与 source 不同（`source-equals-output` 即使 overwrite 也拒绝）；output 父目录存在非 symlink；已有 output 且 `!overwrite` → `output-exists`；output 已有为目录/symlink → `invalid-input`；`overwrite:true` 且已有普通 output 允许（Service 临时备份替换，失败恢复）。
- `verify` 校验（输入/输出 Counts + textLength）：
  - pageCount 相等；每页 bounds/rotation 等由 Service 观察（可扩展 `Counts` 字段 `pageBoxes`/`rotations`；本稿要求 Service 记录页数/点尺寸 hash 做相等校验），textLengthDelta == 0（允许布局重写产生极小的换行差异？为避免脆断，规定比较每页 `page.string` 去除首尾/合并连续空白后的字符数总和，必须相等；若 PDFKit 重写会丢少量字符则 0-day 决定改用更宽松的 textPageCount 相等 + 字符量 ±0 条件，若无法稳定则 No-Go）；
  - `removeMetadata`: 输出 `metadataKeyNames` 为空且 `metadataValueBytes == 0`；
  - `removeAnnotations`: 输出非 Widget 批注计数全 0；`removeFormFields:true` 时 WidgetCount 0；否则输出 WidgetCount 等于输入；
  - `removeAttachments`: 输出 attachmentCount == 0（或 nil/无 EmbeddedFiles 且 raw scan 无原附件名/哨兵，由 Service 补充检查）；输出 `removeOutline` 时 hasOutline=false；
  - signature warning 仅 warning，不当作 error；输出 `ok` 仅无 error issue。
- **Service `Features/Browsing/PDFCleanupService.swift`（`@MainActor`，PDFKit/CGPDF 文件 IO 在 detached/background 完成）**：
  - `preview(path:) -> [String: Any]`：路径/存在/常规/非 symlink；`PDFDocument(url:)` 打开/加密/锁定/坏文件处理；扫描页/批注/字段/文档属性键名+值字节长度/附件计数/outline；返回 preview payload（不返回文本/值/附件名/批注内容）。
  - `apply(path:, output:, options:, overwrite:, now:) -> [String: Any]`：
    1. 路径校验 + 源打开/加密/锁定检查；构建 `Options` 与预览 counts；
    2. 生成新 `PDFDocument`/重写副本：复制页面/页框（PDFKit/CGPDF 按 0-day 选型：优先 `PDFDocument` 复制页面并清理批注+`documentAttributes=nil/[:]`+移除 outline/附件；若 PDFKit 不能可靠清除附件/metadata，则用 `CGPDFContext` 逐页 `drawPDFPage` 新文档 + 清 catalog names/outline；0-day 需验证文本保留）；
    3. 批注：若 `removeAnnotations` 对每页仅保留 Widget（或 `removeFormFields` 时也移除 Widget）；`removeFormFields` 移除 Widget/表单域；链接/高亮/便签/文件注释等全部移除；保留页内容/文本；
    4. 输出临时文件 `output.deletingLastPathComponent()/.<name>.tmp-<uuid>.pdf` 写入（不覆盖源/已有输出）→ 重新打开临时输出验证（`verify` + 原始元数据值/附件名不出现于临时输出 raw bytes 的 bounded 检查——只读内存，不记录值）→ 成功则若 overwrite 将已有输出备份为临时 `.bak-<uuid>` 并原子替换，移除备份；失败删除临时并恢复备份（如有），返回 `verify-failed`/`write-failed`；
    5. 返回 `{ok, path: output, bytes, pageCount, options, removed:{metadataKeys, annotations, widgets, attachments, outline}, verification:{ok, issues, warnings}, sourceUnchanged:true}`；源文件从不写。
  - 若 0-day 发现 PDFKit 写上标/附件无法清除，本项必须按 §12.3 No-Go 处理，不交“假清理”。
- **桥端点（`AutomationServer+PDFCleanup.swift` + ep/routes）**：
  - `POST /documents/pdf/cleanup/preview` `{path:string}` → `{ok, pageCount, scannedPages, annotationCounts, widgetCount, fieldCounts, attachmentCount, metadataKeyCount, metadataValueBytes, hasOutline, hasSignatureFields, warnings, scanLimited}`（无文本/值/附件名/批注内容）
  - `POST /documents/pdf/cleanup/apply` `{path:string, output:string, removeMetadata?:bool, removeAnnotations?:bool, removeFormFields?:bool, removeAttachments?:bool, removeOutline?:bool, overwrite?:bool}` → result/error
  - ep 文档、`docs/BRIDGE.md`、`tests/targeted.json`；错误统一 `{ok:false, code, error:"Error: <code>"}`；不改既有 PDF 路由行为。
- **UI `Features/Browsing/PDFCleanupSheet.swift`**：`PDFViewerView.exportActions` 新增 `Export Clean Copy…`（AX `pdf-export-clean`），需要当前 `PDFWorkbenchModel.fileURL`（无则禁用/提示先保存）；Sheet 打开时预览当前源：显示页数/批注/附件/属性键数量/签名/form 警告（不显示值/内容）；options 复选（清理元数据/批注/表单域/附件/大纲，默认同 D9）；`Choose Output…` 打开 NSSavePanel（建议 `name-clean.pdf`）→ 调 Service；结果/错误摘要（removed 计数、verify warnings/issues、输出路径）；AX ID `pdf.cleanup.sheet/preview/options/removeMetadata/removeAnnotations/removeFormFields/removeAttachments/removeOutline/export/result`；固定 fixture `PDFCleanupFixtureView` 快照 `pdfcleanup`。
- **本地化/文档**：三语键；`OFFICE-SUPPORT.md` 实施时更新 PDF 清理能力边界（本稿不改）。

### 8.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| 源不存在/目录/非 PDF/坏 PDF | `not-found` / `not-pdf` / `invalid-pdf`，零写 |
| 加密/锁定 PDF | `encrypted-input` / `locked-input`，零写（不弹密码） |
| 输出 = 源（相同路径/symlink 指向） | `source-equals-output`，即使 overwrite 也拒绝 |
| 输出已存在且 !overwrite | `output-exists`，零写 |
| 输出已存在且 overwrite | 临时备份→新文件替换；失败恢复旧输出；源不变 |
| 输出父目录缺失/symlink/输出为目录或 symlink | `invalid-input`，零写 |
| `removeMetadata:true`（默认） | 输出 documentAttributes 空/无 Info 元数据键；raw 输出不含原元数据值哨兵 |
| `removeAnnotations:true` 默认 | 移除所有非 Widget 批注（含链接/高亮/便签/文件注释），Widget/表单默认保留 |
| `removeFormFields:true` | 同时移除 Widget/字段，输出无 Widget；警告 `form-fields-will-be-removed` |
| `removeAttachments:true` | 输出无 `Names/EmbeddedFiles` 附件（计数 0），raw 输出不含附件名/内容哨兵 |
| `removeOutline:true` | 输出 outline nil/无书签大纲 |
| 签名域存在 | 预览/结果 warning `signature-invalidated`，不阻止；不修签名 |
| 扫描超 300 页/5000 批注/200 字段 | 预览 `scanLimited:true` warning；apply 返回 `scan-limited` 拒绝（不交无法完整验证的半清理） |
| 临时输出写入/重开验证失败 | 删除临时/恢复旧输出，`write-failed`/`verify-failed`，源不变 |
| 全程 | 源 `.pdf` 字节/mtime 不变；不联网；不打开页面文本到预览/桥/日志 |

错误码统一 `{ok:false, code, error:"Error: <code>"}`：`invalid-input`、`not-found`、`not-pdf`、`invalid-pdf`、`encrypted-input`、`locked-input`、`source-equals-output`、`output-exists`、`scan-limited`、`write-failed`、`verify-failed`。

### 8.5 UI 线框

```
┌─ Export Clean PDF Copy ──────────────────────────────────────────────┐
│ Source: proposal.pdf · 12 pages · 3 highlight/link annotations        │
│ 1 attachment · 4 metadata fields · form widgets 2 · no signature     │
│ ┌ Remove ────────────────────────────────────────────────────────────┐│
│ │ [x] Metadata (title/author/subject/keywords/creator/producer)      ││
│ │ [x] Annotations & links (form widgets preserved)                   ││
│ │ [ ] Form fields / widgets (makes form non-fillable)                ││
│ │ [x] Embedded attachments                                          ││
│ │ [ ] Outline / bookmarks                                            ││
│ └────────────────────────────────────────────────────────────────────┘│
│ Output: proposal-clean.pdf              [Choose…]                      │
│ ⚠ Re-writing may invalidate digital signatures (not repaired).        │
│ [Create Clean Copy…]                                           [Close]│
│ Result: Clean copy written · 12 pages · removed 4 metadata fields,    │
│         3 annotations, 1 attachment · verification PASS               │
└───────────────────────────────────────────────────────────────────────┘
```

### 8.6 性能与安全预算

- 预览最多扫描 300 页/5000 批注/200 字段；apply 若扫描超限拒绝 `scan-limited`（不半清理）；页面复制/重写允许 PDFKit/CGPDF 后台执行；临时输出同目录写入，最大输入内 PDF 文档可承受；不保存/不记录 metadata 值、正文、附件名/内容、批注内容。
- 安全：源只读（写临时新文件到输出目录，不原地改源）；输出路径 guard（同上）；禁止 source==output；临时/备份失败清理；不跟随符号链接；不对加密/锁定文件尝试破解；不声称保留数字签名；不返回敏感字段到桥/预览/日志；不联网。

### 8.7 实现拆解与验收矩阵

- Core：`PDFCleanupCore.swift` 进 harness + `testPDFCleanupCore`：Options 默认/验证、paths 真值表、Counts/preview/warnings、expectedPostCounts/verify（页数/文本长度/元数据/批注/widget/附件/outline/签名 warning）、verify issue 上限/序列化、bridge JSON 不含值/正文。
- Service/UI/桥：`PDFCleanupService.swift`（PDFKit/CGPDF 重写与验证）+ `AutomationServer+PDFCleanup.swift` + `PDFCleanupSheet.swift` + `PDFViewerView` 导出菜单入口 + fixture + 三语/AX。
- 定向 E2E `tests/pdf-cleanup-e2e.py`（targeted `pdf-cleanup`，≥20）：脚本生成带哨兵 Title/Author/Subject/Keywords/Creator/Producer 元数据、内容流正文、高亮批注带 URL/contents 哨兵、Widget 表单字段、嵌入附件临时 PDF（可由 PDFKit/CGPDF 或最小 PDF 生成器构造，0-day 确认）；preview 只读计数且不返回哨兵值/正文/附件名；apply 默认清理后重新打开：页数/页框/文本保留、元数据键为空、非 Widget 批注 0、Widget 保留、附件 0、raw bytes 不含哨兵元数据/批注/附件内容；选项组合（只清元数据/清表单/去大纲）；输出覆盖需 overwrite+失败恢复；源 hash/mtime 不变；加密/锁定/坏 PDF/路径冲突/父缺/symlink/source==output 错误码；超 scan-limited 拒绝；快照 `pdfcleanup`；回归 `pdf-preflight`、`pdf-redaction-verify`、`pdf-security`、`pdf-compress`、`pdf-form-flatten`。
- 风险/回退：PDFKit writer 不清附件/XMP/文本变动 → 0-day Go/No-Go（§12.3）改 CGPDFContext 重写；仍不能可靠清理/保留文本则整项 No-Go，按裁剪顺序顺延（或用候补 Office 清理补全替代，记录 §14），不交假清理/只交预览。

### 8.8 风险与回退

- PDF 规范复杂（XMP 流、对象流、加密/签名、表单/附件/大纲）：本次只承诺清理副本，不修签名/不保留交互表单；若重写导致字体/文本提取差异，0-day/验证会阻断；verify 失败绝不输出。
- 清理范围明确：`removeMetadata` 清理 PDF 文档属性（PDFKit `documentAttributes`/Info；如 XMP 仍存在 0-day 失败则整项处理），不承诺清除页面内容中绘制的水印/印章/正文；不修改源；不做批量/轮询。

---

## 9. ③ 先行已落地项：悬浮球打开形式（已提交，随 v0.9.43 发版）

> **状态**：已在 `main` 本地提交并验证（`bf4f0699` 功能 + `aebfb559` 测试），基线 `v0.9.42` **之后**、未推送/未发版；本版不重做，仅纳入发版内容、CHANGELOG/What's New 与验收记录。

### 9.1 用户场景与已交付

- 设置 → 悬浮球新增「打开形式」：**经典触盘（默认、原 2×2 径向盘不变）/ Web Apps（最近使用优先列表、过滤、管理入口）/ 快捷标签页（当前窗口标签、过滤、切换、新建）/ 快捷搜索（聚焦输入框：回车搜索当前标签、⌘回车问智能体、⌥回车新标签搜索）/ 快捷命令（复用 ⌘K 命令目录/最近使用、过滤、执行）**；持久化 `agentBall.openMode`（未知/缺省回退 `hub`）。
- 全局手势保持：长按始终兜底经典全能力触盘（非经典模式临时 `showsAll`，收起复位所选模式），拖动/拖入/双击语音/忙碌环/回复徽章/全屏隐藏不变；非经典模式录音时显示「聆听中… + 停止并发送」实时转写条；语音空停自动收起面板。
- 窗口级回调接线：`ContentView+Ball.configureBallPanel()` 绑定本窗 `TabManager`/`aiSession`/`openWindow`/`CommandDispatcher`/`BrowsingActions`；快捷搜索复用 `URLResolution`/`BrowsingActions.submitQuickSearch`；快捷命令复用 `CommandPalette` 目录与 `CommandDispatcher`；Web App 打开优先聚焦已有窗口、否则 `openWindow(id:"webapp", value:)`。
- 桥：`GET/POST /agentball` 增加 `openMode/effectiveMode/isHubFallback/quickSearch` 与 `mode/quickSearch/quickSearchAction(search|newTab|ask)`；ep 文档已更新。
- 本地化：新增 23 条三语键；解决 `Active Tab`/`Active tab` 符号冲突统一复用 `Active tab`。
- 核心纯逻辑：`BallOpenMode`/`BallOpenModeCore` 进 harness，新增 12 项单测（9209/0）；定向 `tests/ball-open-modes-e2e.py`（`ball-open-modes`）18/18 覆盖模式切换/未知忽略/长按兜底/快捷搜索当前/新标签/问智能体/偏好持久化；Debug 构建 0 警告。

### 9.2 发版收口待办

- 实施其余 8 项时不要改坏 `AgentBallOverlay`/`AgentBallPanel`/设置/桥；若需触及 `ContentView` 共享文件按项拆 hunk。
- 发版文档回填：`docs/BRIDGE.md` 补 `/agentball` 字段/参数，`CHANGELOG [Unreleased]` 与 `WhatsNewCatalog` 0.9.43 纳入「悬浮球打开形式」亮点，`docs/AGENT-HISTORY.md` v0.9.43 增补记录提交/测试/边界；`ROADMAP` §14 交付记录含 `bf4f0699`/`aebfb559`。
- 验收：本项已跑 `ball-open-modes` 18/18 与 harness；若后续未改动不再重跑；文档/发版回归按全局闸门。

---

## 10. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

- **⑪ DPP 持续完善（本版盘点结论：无协议/适配器/包格式变更，Studio 客户端增强 1 项）**：`F-14` 属 ③ 融合主题的 Studio 草稿修复建议，只读校验/内存补丁，新增两个只读/无写桥端点；不改变 `DPP-PROTOCOL.md`、适配器包 schema/authoring 校验语义、Studio 试跑/执行/审批/回执/健康/历史/审核包链路；不安装/不自动执行/不联网。`DPP-IMPLEMENTATION-STATUS.md`/`docs/BRIDGE.md` 实施时同步端点说明；候补保留 F-14 另一半（Studio 试跑证据包、选择器候选推荐）。
- **⑫ Website（本版无额外内容改造）**：不安排站点改版；发版日仍按既有清单对齐版本/下载链接/SHASUMS/What's New/sitemap/llms/IndexNow；`release.sh` 自动维护版本与站点资源；不改 FAQ/页面文案。
- **⑬ desire-tools（本版无 Rust 变更）**：不新增/不改 `crates/` 提取器、sidecar 命令或沙箱/协议能力；`scripts/check-rust.sh`（fmt/clippy/test）仍随 `release.sh` 运行；不触碰 Rust 工具目录/评估夹具。

---

## 11. 贯穿、跨条目契约与工程约定

### 11.1 可靠性与可发现性（贯穿 ⑨⑩）

- **可靠性**：八项各自 Foundation-only Core 进 `tests/run.sh` + 独立定向 E2E + 相关回归；所有包/历史/清理/恢复写入走“临时位置 → 回读/校验 → 原子移入/失败清理/可回滚”；错误统一 `{ok:false, code, error:"Error: <code>"}`；损坏本地历史/模板/策略文件回退空/默认 + warning，不阻断主流程；旧 JSON/旧 manifest/旧偏好字段缺键用 Optional + `decodeIfPresent`。
- **可发现性**：新增桥端点同步 `AutomationServer.swift` ep 文档、`docs/BRIDGE.md`（含 `/agentball` 先行补记）；所有新 Sheet/入口在 `tests/targeted.json` 登记；三语（en/zh-Hans/zh-Hant）键与 AX identifier 齐全；固定离屏 fixture 注册 `AutomationServer.panelSnapshot` 名称列表；不新增 Agent 工具名，因此在现有能力页/工具索引中只体现为设置/面板入口说明（如有新增设置行，同步 `SettingsSearch.entries`）。
- **不新增测试面**：不改 `tests/agent-eval.py` CASES、不新增工具名夹具；桥端点由定向 E2E/静态路由检查覆盖。

### 11.2 跨条目共享文件与拆分

| 共享文件 | 涉及项 | 拆分约定 |
|---|---|---|
| `apps/macos/Desire/App/AutomationServer.swift` | P-15/B-14/A-14/F-14/W-15/V-15/I-14/O-16 | 每项独立 ep 文档 + route case + snapshot 名称 token/fixture 分支，按项提交 hunk；不改既有路由语义 |
| `apps/macos/Desire/Features/...` 新文件 | 各项 | 一文件一类型、Model/Core Foundation-only、Store 管持久化/逻辑、View 纯渲染、不新增 `Color.accentColor`/`ForEach(indices)`/`UserDefaults.standard`/私有 KVC 等违规 |
| `Localizable.xcstrings` | 全部新 UI | 每项单独加入三语键，避免键只差 `…`/大小写撞 Swift 符号；不改已发布键语义；发版前跑覆盖/格式检查 |
| `tests/main.swift` / `tests/run.sh` | 八项 Core | 每项独立 `testXxxCore` 块与 SOURCES 行；避免合并无关改动的提交 |
| `tests/targeted.json` | 八项 E2E | 每项新增 area 登记；引用脚本/超时 300s；先过 `check-targeted.py` |
| `docs/BRIDGE.md` / `docs/AGENT-HISTORY.md` | 八项 + 先行项 | 实施时按项追加端点说明/版本沉淀；历史规划不回写 |
| 模块/活跃文档 | 相关项 | `docs/OFFICE-SUPPORT.md`、`docs/ARCHITECTURE-DECISIONS.md`（仅当新决策）、`docs/ROADMAP.md`/`README.md`/`BACKLOG.md` 发版后回填；不改写历史结论 |

### 11.3 性能预算汇总

| 项 | 数据上限 | 单次预算 | 说明 |
|---|---|---|---|
| P-15 | 10/帖、200 全局、正文 256KB | Core/IO <300ms | 本地小 JSON；diff O(文本长度) |
| B-14 | 3/插件、50MB/快照、2000 文件、全局 120/256MB | 捕获/恢复后台 IO；主线程仅状态 | 不读扩展运行页面/不联网 |
| A-14 | 200 条、包 2MB/2MB/64KB、issue 50 | <200ms | 纯内存过滤/生成/校验 |
| F-14 | 建议 ≤64、detail ≤240 字符 | <50ms | 纯内存校验/补丁 |
| W-15 | 5/任务、200 全局、prompt 64KB、snapshot 256KB | `save()` 仅 hash 比较；变化才写 | 不影响调度主链 |
| V-15 | 5000 文件/计划项、策略范围 64MB–64GB | 扫描后台 detached，只 stat | 不读视频/不哈希大文件 |
| I-14 | 50 模板、12 层、包 1MB、文本 4000 字符 | <100ms 校验/打包 | 无位图/无网络；模板层复用文档 API |
| O-16 | 300 页/5000 批注/200 字段预览上限 | 重写后台；超限 apply 拒绝 | 不读正文到桥/日志 |

### 11.4 安全与隐私不变量（逐项验收断言）

- 永不写入源数据：P-15 不改尝试/journal；B-14 不原地改旧快照；A-14 不改历史/规则；F-14 不写 Store/页面；W-15 不改 runs/队列/密钥；V-15 不删源媒体/工程；I-14 不写工程/图片；O-16 不原地改源 PDF；悬浮球不改既有手势。
- 密钥/敏感文本不出现在历史/预览/桥/日志/导出：W-15 webhook `token/signingSecret/previousSecret*` 不进 `TaskConfigHistoryCore.Config`；A-14 原始 `decision`/hook 文案不进 `ApprovalHistoryAuditCore.Entry`；O-16 元数据值/附件名/批注内容/正文不进 `Preview`/桥/日志；B-14 历史不返回扩展代码/资源内容；I-14 模板不含图片/路径；P-15 仅本地编辑字段并限制已发布只读。
- 路径/文件守卫：B-14/I-14/O-16/V-15/A-14/P-15 所有输入输出检查 symlink/目录/越界/覆盖许可；临时文件失败清理；不跟随符号链接；不删除非目标目录。
- 安全边界：不改变沙盒设置、不新增同步域、不新增 Rust 工具、不联网/不触平台动作、不自动审批/发布/回复/执行页面动作；F-14 只做纯字段建议/内存补丁，不绕过 F-04/F-07/F-08/F-09/F-12/F-13。

### 11.5 完成定义（DoD，逐项/整版）

- **每项**：Foundation-only Core 实现并注册进 `tests/run.sh`；Store/Service/UI/桥端点/ep 文档/AX ID/三语键/固定 snapshot fixture 齐全；定向 E2E 实际跑绿并登记 `tests/targeted.json`；相关回归跑绿；错误码/确认/临时写回读/失败清理/路径守卫覆盖；旧数据 Optional 解码兼容；无敏感字段泄漏（对应 E2E sentinel 断言）；不改源文件/不同步域/不新增工具名。
- **整版**：8 个新项各自独立提交（含 Core/UI/桥/测试/文档）并记录实际提交/测试数字/偏差；先行悬浮球项纳入 CHANGELOG/What's New/交付记录；`tests/run.sh` 全绿（含本地化覆盖/格式、约定巡检、路由清单、定向登记、What's New）；`git diff --check` 干净；Debug 构建成功且尽量 0 警告；发版时 `release-gates.sh 0.9.43` 回执有效、`release.sh 0.9.43` 本地双架构 Apple Development 签名上传/回验按规范执行；文档回填 `ROADMAP/README/BACKLOG/AGENT-HISTORY/BRIDGE` 与模块文档；不触碰 `/Applications/Desire.app`、不追踪用户密钥/数据。

---

## 12. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 12.1 五维能力证据（每项按此验收，不只看 UI/字段）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-15 | 白名单编辑字段/Core 上限/恢复状态门 | `PromotionStore` 写入口捕获 → Service → 桥/Sheet | 时间线/字段 diff/确认恢复/只读提示 | `promotion.postRevisions` 重启保留；帖子主文件不变 | 坏 JSON 空+warning；超限跳过；写/恢复失败零改；删帖清历史 |
| B-14 | 快照 ID/meta/资源清单/3 代上限 | `MSExInstaller`/`PluginPanel` 捕获 → Store/Service → 恢复写回 `PluginStore` | History Sheet/diff/恢复确认/结果 | `plugin-history/<id>/…` 重启可读；插件/资源恢复后生效 | 捕获失败中止更新；坏条目 invalid；恢复失败回滚资源/旧插件 |
| A-14 | `Entry` 无原文本/白名单/period/schema | `ApprovalPolicyStore.history` → Core/Service → 桥/Sheet | 过滤/预览统计/导出/verify 问题列表 | 包可离开 App 重开 verify；源历史/规则不变 | 坏包/缺文件/篡改/forbidden 明确 fail；临时目录清理；无原文本泄漏 |
| F-14 | 诊断→建议映射/autoFix 白名单 | `DPPStudioValidationCore` → RepairCore/Service → Studio 内存字段/桥 | 建议列表/Apply safe fix/重校验/手动提示 | 无持久化（草稿会话自身内存）；不写 Store | 未知/手动 id 拒绝；重复幂等；非法输入沿用校验错误 |
| W-15 | `Config`/`TriggerConfig` 白名单无密钥/上限 | `AgentScheduler.save` 捕获 → Store/Service → 恢复/TriggerCenter reload | 任务配置时间线/diff/确认恢复/警告 | `agent.taskConfigHistory` 重启保留；任务数组/runs 保持 | 坏历史空+warning；名称/图校验失败零改；恢复写失败回滚；缺密钥 warning |
| V-15 | Policy 校验/计划原因/保护集合/路径 guard | `ProxyMediaStore`/`VideoEditorStore` 会话 + 目录扫描 → Core/Service → 桥/Sheet | 预算/年龄设置、预览统计/分类列表、确认清理结果/失败项 | 策略经 `AppPrefs.defaults` 重启保留；manifest/目录更新持久化 | 非法策略/缺 confirm/busy 拒绝；删失败逐项回执/manifest 保留；symlink/越界跳过 |
| I-14 | 模板/层校验/包 schema/冲突计划 | Store/Service → 文档 `addText/Shape/Adjust` + 菜单/Sheet/桥 | 自定义模板菜单、模板库、导入预览/冲突应用、新文档起始层 | `image.documentTemplates` 重启保留；pack 文件可离开重开 | 坏包/坏模板/冲突未确认零写；大图护栏取消/拒绝；导出覆盖保护/临时校验 |
| O-16 | Options/Counts/verify 规则/路径真值 | PDFKit/CGPDF 只读扫描+重写 → Service → 桥/Sheet | 预览计数/选项/生成新 PDF/校验结果与警告 | 新 `.pdf` 重新打开可读；源文件 hash/mtime 不变 | 加密/锁定/坏 PDF/路径冲突/超扫描拒绝；写/验证失败清理临时并恢复旧输出 |
| 悬浮球先行项 | `BallOpenMode` 解码/默认 hub/白名单 | `AgentBallPanel`→`AgentBallOverlay`→`ContentView+Ball` 回调/桥 | 5 种打开形式、长按兜底、快捷搜索/命令 | `agentBall.openMode` AppPrefs 持久化 | 未知值回退 hub；模式切换收起；语音空停收起；E2E 18/18 已过 |

### 12.2 定向 E2E 与回归矩阵（目标数；落地实测回填）

| 条目 | 新/变更定向 E2E | 直接回归（现有 targeted area） | Harness 目标 |
|---|---|---|---|
| P-15 | `promotion-post-revisions` ≥18 | `promotion-publication`、`promotion-publication-audit`、`promotion-cadence`、`promotion-calendar-conflicts`、`promotion-metrics-provenance`、`promotion-accounts` | ≥18 断言 |
| B-14 | `plugin-history` ≥18 | `extension-capability`、`extension-optional-permissions`、`extension-commands`、`extension-options`、`plugin-permissions` | ≥18 |
| A-14 | `approval-history-audit` ≥18 | `approval-explain`、`promotion-publication-audit`（包模式共享） | ≥18 |
| F-14 | `dpp-studio-repair` ≥16 | `dpp-studio-preview`、`dpp-studio-trial`、`dpp-studio-execution`、`dpp-adapter`、`dpp-consistency`、`dpp-selector-health` | ≥16 |
| W-15 | `task-config-history` ≥18 | `task-run-history`、`task-run-archive`、`task-dag`、`task-conditions`、`task-triggers`、`task-spend`、`task-forecast` | ≥18 |
| V-15 | `video-proxy-cleanup` ≥18 | `video-preview-lifecycle`、`video-project-pack`、`video-project-save-history`、`video-media-pool`、`video-mix-pack` | ≥18 |
| I-14 | `image-template-library` ≥18 | `image-preset-pack`、`imagepro`、`image-object-preservation`、`image-project-save`、`image-batch-exif` | ≥18 |
| O-16 | `pdf-cleanup` ≥20 | `pdf-preflight`、`pdf-redaction-verify`、`pdf-security`、`pdf-compress`、`pdf-form-flatten` | ≥20 |
| 先行项 | `ball-open-modes` **18/18（已过）** | 无（若后续未改不重跑） | 12 项已加（9209/0） |

- 所有新 E2E 自动/封闭/按改动面；loopback 仅用于必要的 PDF/扩展测试页，脚本 `try/finally` 清理临时目录/假端点；不触 `/Applications/Desire.app`、不要求前台/授权窗；环境不具备退出码 3 不计通过。每项自身检查落地时跑一次并记入 §14；不全量 190/agent-eval/perf。
- 发版默认闸门：`scripts/release-gates.sh 0.9.43`（Release 增量 0 警告记录 + smoke 48/48 或当前 smoke 数）；本版触及 SDK/共享文件时按 `VERSION-PLANNING` §4.2 判断点名单次回归；预计不改会话循环/WebView 容器/启动路径，190/agent-eval/perf 默认 `skipped`，若实现触达则按规范加跑并记录。

### 12.3 第 0 天 Go/No-Go（编码前最小验证，失败则裁剪/顺延并记录）

| 条目 | 第 0 天检查（本地/只读/临时） | Go 条件 | No-Go 处置 |
|---|---|---|---|
| P-15 | 穷举 `PromotionStore` 写入口（save/update/markPublished/remove/recordMetrics）是否全经 Store 方法；构造旧帖子 JSON 解码+恢复夹具 | 编辑字段白名单捕获/恢复后状态/URL/指标/尝试零改变；坏历史回退；E2E 可通过桥写入/更新/恢复 | 若存在绕过 Store 的外部直接改 `posts` 入口，统一收口/补 hook 后再开工；收不住则本项顺延（不半交） |
| B-14 | 构造最小 `.msex` v1/v2 与资源目录；读 `MSExInstaller` 两路与 `PluginResources.importPackage` 调用时序；验证临时 swap/回滚 | 捕获先于删除旧资源；恢复后版本/JS/权限/资源可读；失败旧插件/资源不变 | 若资源 swap 无法在不重启进程内可靠回滚，整项顺延/不交只读历史半项；记录偏差 |
| A-14 | 用 `/approvals/simulate` + `/approvals/resolve` 或现有审批路径确认能产生含/缺 explanation 的 history；核对 `decision`/source 全部调用点样本 | 能覆盖多种 decisionClass 的封闭 E2E；Core 分类对真实样本稳定；sentinel hook 文本不入包 | 若封闭 E2E 无法产生各种 decision 状态，增加最小封闭播种入口（仅隔离/测试文档）或先以 Core+现有历史样本 E2E 覆盖；不半交 |
| F-14 | 读 `DPPStudioSheet` 草稿字段绑定与 `validateNow`；用 `DPPStudioValidationCore` 打磨 omit/空白/坏 JSON 草稿报错映射 | 诊断 code/path 稳定；安全修复仅改 3 个顶层字段；apply 后重新校验可测；Store 零写 | 若某自动修复不能证明语义无歧义（如空项/索引歧义），降级为 manual-only 并记录（核心仍完整，不冒充自动） |
| W-15 | 读 `AgentScheduler.save()` 调用点/批量 import/restore；确认 `TaskDAGCore` 图校验可被 Service 调用；检查 webhook trigger 密钥字段与 `TaskTriggerCenter.reload` | 配置 hash 忽略运行态/密钥；save 捕获可批次抑制；恢复保留运行态/当前密钥并验证环 | 若中央 save hook 影响调度性能/重入风险，改在全部配置 mutation 方法显式调用捕获包装（穷举校验测试）；不收口则顺延 |
| V-15 | 确认 `VideoEditorStore` 可列出打开会话及源路径；`ProxyMediaStore.proxyName` 可抽共享纯函数；验证目录扫描/保护集合在打开多个项目时可测 | 保护集合覆盖打开会话/generating；计划/清理绝不删保护/源文件；E2E 可 seed 目录/manifest | 若会话源列表不可可靠取得，先仅保护 `.generating` + 明确标注限制？不允许半交；改为先只做 manifest 内缓存清理并记录？若保护不可靠则整项顺延 |
| I-14 | 静态检查 `addTextLayer/addShapeLayer/addAdjustmentLayer` 参数/返回值与文档状态输出；验证 `LargeImageGuard` 异步/取消路径；检查 fill 路径可复用性 | 模板可在新文档按序加可编辑层并在 state/快照回读；大图护栏不绕过；包校验全量；冲突计划可测 | 若背景填充无法复用现有 fill 路径，去掉可选 `backgroundHex`（保留透明）并记录；若起始层无法稳定重建/回读，降级为仅尺寸模板并明确范围（不静默失败） |
| O-16 | 用最小 PDF 样本（Info key/value、XMP、批注/链接、Widget、EmbeddedFiles 附件、正文文本）验证 PDFKit/CGPDF 重写：元数据清空、附件 0、批注清理、页数/页框/文本长度保持、raw 无哨兵 | 上述全部通过且可重复（2 个样本/2 次运行）；输出可重新打开/校验 | 若 PDFKit/CGPDF 不能同时清元数据/附件并保留文本/页框，整项 No-Go，按裁剪顺序顺延；可登记候补 O-16-alt（Office 清理补全：PPTX 现代批注 + DOCX 全故事区）下版再做；绝不交“只预览不清理”或假清理 |

---

## 13. 批次、依赖与提交顺序（用户说「按默认开始」后）

1. **批 A（运营/浏览器）**：P-15 帖子修订（P0 旗舰）+ B-14 扩展更新回滚；独立提交/定向测试/回归。P-15 依赖 `PromotionStore`/P-14 包模式；B-14 依赖 `Plugin`/`MSExInstaller`/`PluginResources`/`ExtensionCapabilityCore`。
2. **批 B（Agent/融合）**：A-14 审批审计包 + F-14 Studio 修复建议；A-14 依赖 `ApprovalPolicyStore.history`/P-14 包模式；F-14 依赖 `DPPStudioValidationCore`/Studio draft 字段。
3. **批 C（Video/Image）**：V-15 代理缓存清理 + I-14 模板库；V-15 依赖 `ProxyMediaStore`/`VideoEditorStore` 会话；I-14 依赖 `ImageEditorDocument` 层 API/`LargeImageGuard`/I-11 包模式。
4. **批 D（自动化/办公）**：W-15 任务配置历史 + O-16 PDF 清理副本；W-15 依赖 `AgentScheduler.save`/`TaskDAGCore`/W-12 模式；O-16 依赖 PDF 预检/PDFKit/CGPDF 0-day 结论。
5. **收口**：八项各自回归 + 静态门 + 三语/AX/快照 + `docs/BRIDGE.md`/模块文档 + `CHANGELOG [Unreleased]`（九条含先行悬浮球）+ `WhatsNewCatalog` 0.9.43 ≥3 条三语 + 本稿 §14 实施记录/§15 后续发版记录 + `ROADMAP`/`README`/`BACKLOG`/`AGENT-HISTORY` 回填；每项独立提交；`main` 不冻结；未获「发」前不推送/不发版。

- 依赖关系：P-15 复用 P-14/历史 Core 模式但不改同步枚举；B-14 复用扩展模型/资源服务但不改运行脚本引擎；A-14 只读审批历史/不新增规则能力；F-14 只读校验不触 F-07/F-08 执行链；W-15 复用调度数组/TaskDAG/TriggerCenter 不新建调度器；V-15 复用代理命名/manifest 不新增媒体缓存；I-14 复用现有文档层操作/包模式不新增渲染；O-16 复用 PDF 预检/输出守卫不新建 PDF 引擎。八项不新增第二个包格式/AI 工具/同步域/队列。
- 共享文件拆分：`AutomationServer.swift` 每项 ep/routes/snapshot 分支；`Localizable.xcstrings` 按项键；`tests/main.swift`/`tests/run.sh`/`tests/targeted.json` 按项块；`docs/BRIDGE.md`/`docs/AGENT-HISTORY.md` 按项段落；先 Core→Service→UI→桥→测试，每项落地即验证。

---

## 14. 开放问题、风险登记与候补池

### 14.1 开放问题（不阻塞默认开工，见 §0.4）

- P-15 默认 10/200 上限与 256KB 正文上限是否满足长文；已发布帖默认只读（不恢复本地内容）是否足够；是否要“清空单帖历史”入口（计划含桥/确认，默认设计保留）。
- B-14 快照是否连同“资源文件名清单大小”一并存（是）；恢复保留当前 `isEnabled/pinned`（是）是否会让旧权限问题继续生效（权限按恢复版本重校验）；超大扩展快照失败阻断更新是否可接受（默认 fail-closed）。
- A-14 decisionClass 分类是否足够（默认不存原始 decision 文本；如需保留截断安全文本需另设计脱敏）；source 归一白名单是否覆盖所有未来来源（未知归 other）。
- F-14 是否应把 pathPrefixes 之外的选择器空值做自动补全（默认不；只 manual 建议）；建议区是否同时显示在 Studio 主 Sheet/快照（是）。
- W-15 是否允许恢复已删任务（默认不；删除即清历史）；恢复旧配置是否恢复 `isEnabled`（默认是，属配置字段）；webhook 密钥不进入历史（默认保留当前密钥，缺则 warning）。
- V-15 是否加入真实 `lastUsedAt`（默认不，兼容旧 manifest；按文件 mtime 最旧优先）；旧 `clearAll` 是否改为委托策略清理（默认保留旧行为兼容，新 UI/桥走 preview/apply）。
- I-14 是否支持像素层/模板缩略图（默认不支持，保持纯规格 JSON）；背景色可选若 fill 不可复用则去掉字段。
- O-16 PDF 属性/附件/XMP 清除能力依赖 PDFKit/CGPDF 0-day 结果；是否替换为 O-16-alt Office 清理补全由结论决定；默认不处理加密/锁定文件、不保留签名/交互表单（由选项决定）。

### 14.2 风险总表

| 风险 | 影响 | 缓解/回退 |
|---|---|---|
| 历史/恢复误改主状态（帖子状态/URL/指标、任务运行态/密钥、扩展开关） | 用户数据/发布状态异常 | Core 字段白名单 + 恢复前置校验 + E2E 哨兵断言；失败零改/回滚 |
| 敏感内容泄漏到历史/审计/预览/桥 | 隐私事故 | 结构无敏感字段（A-14 无原始 decision；W-15 无 webhook 密钥；O-16 无正文/值/附件名）+ E2E sentinel + forbidden-field 校验 |
| 资源/文件替换半失败（扩展资源、PDF 输出、模板包） | 损坏旧数据/工程 | 临时目录/文件 + 回读校验 + 原子换入/备份恢复；失败清理；不覆盖源 |
| 清理/回滚破坏在用状态（V-15 在用代理、W-15 调度/Queue、B-14 运行中扩展） | 预览/任务异常 | 保护集合/生成中状态/保留运行态/仅配置恢复后 reload；回归目标套件 |
| 大文件/磁盘/主线程 | 卡顿或占满磁盘 | 上限（50MB/256KB/1MB/5000 文件/300 页）+ 后台 IO + prune + 超限跳过/拒绝，不静默截断正文 |
| PDFKit/CGPDF 无法可靠清元数据/附件或保持文本 | O-16 虚假清理 | 第 0 天样本验证；失败整项顺延/换候补，不交假清理 |
| 本地历史/模板文件损坏 | 启动/入口异常 | Optional/坏文件回退空/默认 + `loadWarning`，不阻断主功能 |
| 共享文件冲突/静态门红 | 构建/发版阻塞 | 按项拆 hunk/独立提交；新键避免符号冲突；每项结束跑定向+静态检查 |

### 14.3 候补池/未取合理候选（不丢弃）

- 未取分析候选继续保留于 [ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) 并按后续真实需求/证据逐步完善，不在本版堆叠：
  - ① B-14 另一方向：过滤订阅规则清洗预览/另存（`FilterListCleanupCore`；B-14 本版取扩展更新回滚）；下载记录聚合/导出（下载常规历史与批量历史统一）。
  - ② A-14 另一方向：技能使用效果报告（诚实样本窗口/无原始 triggers）与用量/成本月报包；MCP 工具清单变更审核包后续增强。
  - ③ F-14 另一方向：DPP Studio 自包含试跑证据包导出/校验、失败选择器候选推荐（只读 DOM 稳定属性、敏感字段排除）。
  - ④ W-15 另一方向：Workflow 配置版本历史/失败步骤断点续跑、Webhook 表达式/投递幂等（需真实需求与账本边界）；ResidentQueue 管线已由 W-09～W-14 覆盖不重复。
  - ⑤ V-15 另一方向：跨项目混音方案批量比较、导出预设包 verified transfer、代理 `lastUsed` LRU；工程模板/RAW/HDR/大表仍为独立 spike 门槛。
  - ⑥ I-14 另一方向：备份历史 manifest diff 预览、EXIF 批量失败重试 v2 manifest；RAW/CMYK/PatchMatch/超大图分块仍为独立 spike。
  - ⑦ O-16 另一方向/备选：Office 清理补全（PPTX 现代线程批注 + DOCX 全故事区 header/footer/footnote 修订/批注）；PDF 其他属性/批注扩展；不改变已发布 O-15 能力边界。
  - ⑧ P-15 另一方向：回复模板库本地版本、运营内容导出包（不改同步/tombstone 语义）、竞品历史/周报后续增强；P-02/P-04/P-05 真实平台 L3/L4 与多账号/团队审计仍因真实账号授权与同步域约束不纳入本版自动范围（状态保留 `not_run`/候补）。
- 所有合理候选不因本版未取而丢弃；进入后续版本前按类型/API/字符串重新 grep 复核，不把分析报告当事实结论。

---

## 15. 规划检查记录（2026-12-19）

- 已按 `docs/VERSION-PLANNING.md` §3 核对：八主题全部覆盖（每主题 ≥1 新项：① B-14、② A-14、③ F-14、④ W-15、⑤ V-15、⑥ I-14、⑦ O-16、⑧ P-15；③ 并含先行已落地悬浮球打开形式）；主题地图/范围守卫/裁剪顺序/默认决策/开放问题/可选轨道/统一验证矩阵/五维证据/第 0 天 Go/No-Go/风险/候补池齐全；每项含用户场景、现状 file:line 证据（EXISTS/PARTIAL/MISSING）、设计契约、状态机/真值表/错误码、UI 线框、性能/安全预算、实现拆解与验收矩阵、风险回退、依赖。
- 源码复核基准：`main` `aebfb559`（v0.9.42 已发版 tag `v0.9.42` → `02cbab71` / 构建 683；闸门回执 `74d17a5d`，harness 9197/0，本地化 9865 键；之后先行落地悬浮球 `bf4f0699`/`aebfb559`，当前 harness 9209/0、本地化 9887 键、`ball-open-modes` 18/18、Debug 构建 0 警告）。进入实施前按类型/API/字符串再次 grep 复核；本稿只新增规划与索引文档，未改产品代码、未构建、未跑测试、未推送、未发版。
- 分支：`feat/v0.9.43`（规划文档提交）；`main` 本地领先 `origin/main` 2 个先行悬浮球提交，未推送；发版前按用户「发」后流程合分支/回执/发版。

---

## 16. 实施记录（2026-12-19）

- **状态**：八项已按本计划实施完成，提交在 `feat/v0.9.43`（基线 `main` `aebfb559`，规划提交 `be1919aa`）；每项独立提交，共享接入/测试/本地化/桥文档单独提交 `341cdeaf`，悬浮球警告修复 `5ce8adee`，可选权限回归探针竞态修复 `8acef2b2`；**未推送、未合并 main、未跑 release 闸门、未发版**（等用户明确说「发」后按 `docs/VERSION-PLANNING.md` §5 执行）。
- **逐项提交与实测**：
  - **P-15（`d59494a4`）**：`PromotionPostRevisionCore/Store/Service/Sheet` + `PromotionStore` 捕获/恢复 + 账号面板入口/桥/快照；本地非同步 `promotion.postRevisions`（10 帖 / 200 全局 / 256KB 正文 / hash 去重），只恢复 idea/draft 且需 confirm，保留 status/URL/publishedAt/指标/目标/活动，先存 before-restore；定向 `promotion-post-revisions` **37/37**。
  - **B-14（`b78182ff`）**：`PluginHistoryCore/Service/Sheet` + `MSExInstaller` 两路更新/手改捕获 + `PluginResources.importPackage` 临时目录原子替换/回滚 + `PluginStore.remove` 清历史；每插件 3 代、单快照 50MB、全局 120 条/256MB，权限/版本/资源 diff，恢复保留当前 id/启用/固定并授权重过滤；定向 `plugin-history` **51/51**。
  - **A-14（`f97c32a6`）**：`ApprovalHistoryAuditCore/Service/Sheet` + `AgentCapabilitiesView` 入口 + 桥/快照；从 `ApprovalPolicyStore.history`（≤200）过滤导出 `approval-history-audit/1` 三文件包/manifest/entriesSHA，脱敏白名单不含原始 decision/参数/hook 文案，只读 verify；定向 `approval-history-audit` **48/48**。
  - **F-14（`00a11a90`）**：`DPPStudioRepairCore/Service` + Studio 诊断区 `Apply safe fix` + 桥/快照；诊断→建议映射（≤64），仅 name/hosts/pathPrefixes 无歧义规范化自动应用，回传内存草稿+重校验，不写 Store/不安装；Suggestion JSON 含 `action`；定向 `dpp-studio-repair` **37/37**。
  - **W-15（`534e6cb7`）**：`TaskConfigHistoryCore/Store/Service/Sheet` + `AgentScheduler.save` 捕获/批量抑制 + 任务页入口 + 桥/快照；5/任务、200 全局、64KB prompt，排除运行态与 webhook 密钥，恢复保留运行态/当前密钥/图校验并先存 before-restore；`Recurrence` 标 `nonisolated` 消除非隔离 Equatable 警告；harness 增隔离 `ScheduledTask` stub；定向 `task-config-history` **57/57**。
  - **V-15（`5f803a4b`）**：`ProxyCacheCleanupCore/Service/Sheet` + `ProxyMediaStore` 代理命名/按源移除 + `VideoEditorStore.openedSourcePaths()` + 多轨编辑器入口 + 桥/快照；策略（预算/年龄/孤儿/失效）预览，按代理文件 mtime 最旧优先淘汰，保护打开编辑器素材与 generating 代理，不跟随符号链接、只删代理目录普通文件，confirm 后逐项回执并更新 manifest/通知；定向 `video-proxy-cleanup` **41/41**。
  - **I-14（`195f84b8`）**：`ImageTemplateCore/Store/Service/LibrarySheet` + 编辑器菜单/命令/会话接线 + 桥/快照；自定义模板（≤50、尺寸/可选背景/最多 12 起始文字/形状/调整层），`desire-image-templates/1` 包 ≤1MB 导出/导入预览/rename|skip|replace，应用复用现有层 API 与 `LargeImageGuard`、不触文档/工程；定向 `image-template-library` **30/30**。
  - **O-16（`e03e781c`）**：`PDFCleanupCore/Service/Sheet` + `PDFViewerView` `Export Clean Copy…` + 桥/快照；只读预览计数，apply 用 PDFKit 重写新 `.pdf` 并按需以 CGPDF 增量 graft 保留未清 XMP/附件，清所选元数据/非 Widget 批注/附件/Widget/大纲，临时写回读校验（页/文本/元数据/批注/附件/raw 哨兵）后原子安装，源不变；加密/锁定/同路径/符号链接/扫描超限拒绝；定向 `pdf-cleanup` **44/44**。
- **共享接入（`341cdeaf`）**：`AutomationServer` 路由/ep 文档与 `AutomationServer+V0943Fixtures` 8 个离屏快照；`Localizable.xcstrings` 最终 **10071** 键（较基线 9887 +184，三语齐全；修复了 `create`/`change`/`enabled`/`restore`/`Stale`/`History…` 等大小写/省略号符号冲突）；`WhatsNewCatalog` **49** 条最新 0.9.43（4 条三语亮点）；`tests/run.sh` SOURCES/`tests/main.swift` 8 组 Core 断言/`tests/targeted.json` **357** 面/`tests/v0943_harness_stubs.swift`；`docs/BRIDGE.md`/`docs/OFFICE-SUPPORT.md`/`CHANGELOG.md [Unreleased]` 同步。
- **验证**：八项新定向 E2E 全过（345/345）；相关回归 **19** 个面全过（`promotion-publication-audit` 25/25、`promotion-publication`、`plugin-permissions`、`extension-capability`、`approval-explain`、`dpp-studio-preview` 22/22、`dpp-studio-trial` 26/26、`task-run-history`、`task-dag`、`video-preview-lifecycle`、`video-media-pool`、`image-preset-pack`、`image-object-preservation` 21/21、`pdf-redaction-verify`、`pdf-preflight`、`extension-optional-permissions` 14/14（修测试探针竞态后）、`extension-commands`、`video-project-pack`、`pdf-compress`）；`tests/run.sh` **9333/0**（本地化覆盖/格式、约定巡检、桥路由清单、定向登记、What's New 全部通过）；最终 Debug **clean build 0 警告 0 错误**（初跑 4 条警告已清：悬浮球面板 2 条、PDF 清理 nonisolated 辅助类型、任务历史 Recurrence Equatable）。
- **偏差/边界说明**：① `extension-optional-permissions-e2e.py` 的首次 background storage 探针在新装宿主尚未加载完时会被丢弃；测试改为每轮询重发探针，产品权限闸门未改，重跑 14/14；② `TaskConfigHistoryCore.Snapshot` 等恢复 Equatable 依赖 `AgentScheduler.ScheduledTask.Recurrence` 标 `nonisolated`，不改数据格式；③ I-14 tracking 夹具期望按实际范围钳制为 `-20`；④ 所有源文件/历史/审计/预览仍遵守脱敏与不覆盖源约束；真实平台 L3/L4 与发版 Release/闸门仍未执行。
- **发版待办**：用户说「发」后，按规范在 `feat/v0.9.43` 合/建 release 分支，跑 `scripts/release-gates.sh 0.9.43` 生成回执，执行 `scripts/release.sh 0.9.43` 本地双架构 Apple Development 签名上传/回验；届时回填 §16 发版记录、`ROADMAP`/`README`/`BACKLOG`/`AGENT-HISTORY` 与 tag/资产数字。
- **追加用户反馈修复（2026-12-19）**：`9428379b` 划词就地翻译/解释/改写卡标题栏作为拖动手柄（`SelectionInPlaceCard` 手势 + `SelectedTabContent` 拖动偏移/边界夹紧/新选区与关闭复位）；`20a0720d` 悬浮球 Web Apps 面板改为手机抽屉式 4 列图标网格（搜索过滤、悬停高亮、打开状态绿点、管理入口，面板宽 336/最大高 420）；`f2bef6a7` CHANGELOG `[Unreleased]` 追加 Fixed/Changed 条目；定向 `ball-open-modes` 18/18、`selection-actions`、`selection-rewrite` 全过，封闭实例整窗截图目测抽屉通过，Debug 增量构建 0 警告。

---

## 17. 发版记录（2026-12-19）

- 用户明确说「发」。`feat/v0.9.43`（`c9861f85`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.43` 在 main 提交回执 **`d4ff96af`**（针对 `c9861f85`：`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped），回执提交后推送 main。
- `scripts/release.sh 0.9.43` 创建/推送 `release/v0.9.43`，冻结提交 **`1764c0c5`**（版本 0.9.43 / 构建 **684**；CHANGELOG 冻结 + website zh/en/llms/sitemap + pbxproj 同步；脚本内 `tests/run.sh` **9333/0**、本地化 **10071** 键（格式 1230 键 0 问题）、What's New **49** 条最新 0.9.43、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB07C4F1DC2A0403508874B6EBE6A98F04`，Team `F8JZTX6J52`）完成双架构 Release 构建（arm64/x86_64 各 **0 警告**）与签名/打包/上传/回验：arm64 `Desire-v0.9.43-macos-arm64.zip` **79,222,564 B** SHA-256 `4942714352b5e1dd7ef0cc75264865c0c1df8b3f7df43dea193bf0e42e8dae4a`；x86_64 `Desire-v0.9.43-macos-x86_64.zip` **83,305,593 B** SHA-256 `fb9298545a2c63842b55e5684dcb6a0df5a5f5ccf96b0ba4cd06e0fc78a0b21c`；`SHASUMS256.txt` **195 B** SHA-256 `a10515054890645310dd9a0baf356f64877a33eff5423ff23e4407be3a5c87d4`；`rollout.json` **35 B** SHA-256 `9aea5035b04200f844a6797c57b56b97c17c28a25bfd8287f3ee38e6627d16da`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.43` → `1764c0c5af70e95525c32195e3b81027060775c1`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.43 ；`release/v0.9.43` 已 ff 合回 main 并推送；发版后回填本文件 §16/§17、`docs/ROADMAP.md`/`docs/README.md`/`docs/ROADMAP-BACKLOG.md`/`docs/AGENT-HISTORY.md`（tag 仍指 `1764c0c5`）。
- 清理：已退出查看用封闭实例并删除临时数据；`defaults delete me.siwi.Desire.automation`；无残留 dev/fake/构建进程；未触碰 `/Applications/Desire.app`。

---
