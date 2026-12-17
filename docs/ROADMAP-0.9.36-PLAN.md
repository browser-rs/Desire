# v0.9.36 规划稿（2026-12-18）—— 算得准 · 交得全 · 接得稳

> **状态**：**已发版（2026-12-18，tag `v0.9.36` → `52fe5d28` / 构建 677）**。基线：`main` / `9e0675bf`（v0.9.35 已发版）；按用户「按默认开始」在 `feat/v0.9.36` 完成八主题八项实现与本地验证（§14），用户「发」后完成闸门回执 `bd7c5b31`、冻结 `52fe5d28`、本地双架构稳定签名上传与回验（§14.1）。
> **主题**：八个产品主题全部覆盖，每主题至少一项：**⑧ 运营 P-07（P0 旗舰）** + ① 浏览器 B-06、② Agent A-06、③ 融合 F-07、④ 自动化 W-04、⑤ VideoPro V-08、⑥ ImagePro I-07、⑦ 办公 O-09。
> **参考文档定位**：`docs/ANALYSIS-*-2026-12-16.md`、`docs/OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md`、`docs/ROADMAP-BACKLOG.md`、`docs/OPERATIONS-*.md` 仅作**取项与方向辅助参考**，不是事实结论、不是固定范围、不是交付承诺；所有现状以 2026-12-18 当前源码复核为准（见 §13）。分析报告原文不改写，后续只追加结论链接；**合理未取候选不丢弃**，保留在 §12 与 `ROADMAP-BACKLOG.md`。
> **范围守卫**：不新增同步域（运营字段继续复用既有 promotion 域，先核服务端白名单）；不调用真实平台发布/回复/私信或批量爬取；不在自动化里绕过用户审批（F-07 的二阶段只允许用户显式一次性票据，outbound/persist/danger 仍只给计划）；不重写 Agent 回合/审批/压缩、VideoPro/ImagePro/Office 引擎；不改 250MP 大图护栏；不重开 App Sandbox、不触碰 `/Applications/Desire.app`；真实平台 L3/L4 永远 `not_run`（除非用户另行明确授权并人工执行）。
> **可选轨道（2026-12-18）**：⑩ DPP：F-07 承接 F-05 第一阶段并覆盖 DPP 持续完善；⑪ Website：发版同步（版本号/llms/sitemap）与 O-09 兼容预检说明页；⑬ desire-tools：本版不新增 Rust 提取器，保留 `scripts/check-rust.sh` 质量门。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-07** 指标来源、观测窗口与缺失值诚实 | P0 旗舰 | M–L | `MetricProvenanceCore` + Optional provenance 字段 + CSV/桥/周报/实验口径 + 指标覆盖快照 |
| ① 浏览器基础 | **B-06** 扩展能力契约与运行时权限闸门 | P1 | M | `ExtensionCapabilityCore` 单一矩阵 + 安装前清单/升级差异 + 新建包运行时默认拒绝未声明敏感命名空间 |
| ② Agent 基础 | **A-06** 技能契约体检 | P1 | M | `SkillContractCore` + 体检 Sheet + `useSkill` 未解析占位符/工具警告 + `skillcontracts` 快照 |
| ③ 浏览器 + Agent 融合 | **F-07** Studio 受控本地执行（F-05 第二阶段） | P1 | M–L | `DPPStudioExecutionCore` + 一次性计划票据/明确确认 + 白名单 local 步骤执行与回执，outbound/persist 仍不执行 |
| ④ 后台自动化 | **W-04** 待跑队列跨进程接管无重复/无丢失 | P1 | M | `QueueTakeoverCore` + 条目级 claim 租约/接管恢复 + 默认交接仍兼容 |
| ⑤ VideoPro | **V-08** 渠道交付包字幕/章节伴随文件与清单校验 | P1 | M | 扩展现有 channel export manifest：字幕/章节伴随文件、哈希/回读、失败/取消可见 |
| ⑥ ImagePro | **I-07** `.desimage` 工程预检与链接源收集 | P1 | M | `ImageProjectAuditCore` + 链接源状态/缺失层预检 + 收集为新工程包（绝不静默改源） |
| ⑦ 办公能力 | **O-09** 办公文件打开前兼容预检 | P1 | M | `OfficePreflightCore` + 打开前特性清单/只读说明 + 桥/Sheet/快照（零写入） |

### 0.2 不做与非目标

- 不做通用表达式/脚本引擎、第二套任务队列、新的同步域、平台自动发布/自动回复；不在本版做真实平台 L3/L4 授权采集。
- 不修改 250MP 大图护栏、不将外部链接素材静默替换为不同内容、不让 Studio 执行 outbound/persist/danger/upload/mcp/navigate 步骤；不声称任何证据为“平台已验证”。
- 不重写 Office/Video/Image 核心引擎；V-08/I-07/O-09 只复用既有导出/工程/解析边界补齐交付前的证据与预检。
- 不新增 Agent 工具名（保持工具夹具 351 项）；扩展既有工具参数/返回与只读桥端点为优先方案。
- 不把分析报告的合理未取候选当成本版必须完成；P-01/P-02/P-04/P-05、F-06、V-05/V-06、I-06、O-07、W-07、A-03/A-04 等继续留在候补池。

### 0.3 默认决策（用户说「按默认开始」即按此实施）

- **D1（P-07 兼容）**：所有新增指标字段一律 Optional + 手写 `decodeIfPresent`；旧快照/旧 JSON 的 source/window/observedAt 缺失时标 `legacy-unknown`，不伪造来源或观测窗口；`latestMetrics` 与旧字段继续可用。
- **D2（P-07 口径）**：缺失（nil）≠ 0；跨来源/跨窗口不得直接比较；只有同源且同窗口才给 delta/领先结论；旧数据两快照可计算增长但必须带 `legacy-source`/`window-unknown` 警告；报告/实验必须显式展示样本与缺失/未知数量。
- **D3（B-06 兼容）**：`permissions == nil` 的旧安装包保留 legacy 允许并在 UI/桥标 `legacyMode`；新安装包（含升级包）未声明的敏感命名空间运行时默认拒绝；`optional_permissions` 仍不自动授予、运行时不视为已授权；内置/目录包实施前先审计并补齐声明或迁移清单。
- **D4（A-06 非破坏）**：技能契约体检只读、不自动改技能正文；诊断中的 `unknown-declared-tool`/`undeclared-placeholder`/`missing-companion-file` 作为 warning 呈现并让 `useSkill` 回执附提示，不改变既有“声明变量缺失才拒绝加载”的主路径；不新增评估模型调用。
- **D5（F-07 执行边界）**：只允许 `effects=local`、`danger != true` 且步骤在白名单 `{fill, select, click(非 submit/Enter 风险下限)}`；必须先通过目标唯一可见校验与当前 planHash/host/pageURL 复核；一次性票据仅在当前进程内存有效、120 秒过期、用户显式确认生成；outbound/persist/danger/unknown/navigate/open/mcp/upload/pressKey 一律 `effect-requires-approval`/`step-not-allowed`，本版 Studio 不执行。
- **D6（W-04 接管）**：队列条目先 claim（O_EXCL 文件 + ownerPID/bootID/heartbeat）后运行，失败/陈旧才可接管；只有 runner 已持久化 spec/checkpoint 后才删除队列条目；队列文件旧格式（纯数组）按全部 queued 解码；单实例现有顺序/优先级不变。
- **D7（V-08 交付包）**：字幕/章节伴随文件默认关闭（保持 V-07 manifest 输出兼容），UI 可在存在文字轨/标记时勾选；写入 `sidecars/` 新文件，不覆盖已有输出；失败/取消逐项写入 `sidecars` 状态且绝不把失败写成 done；回执不含字幕正文/完整敏感内容。
- **D8（I-07 工程收集）**：`audit` 永不写盘；`collect` 只写新 `.desimage` 包，不原地改旧工程；存在 missing/unreadable 直接拒绝；存在 changed 必须显式 `acceptChanged=true` 才允许嵌入当前源并记录源哈希；超过 50MB/对象或 500MB/工程上限拒绝；旧工程/旧字段兼容。
- **D9（O-09 预检）**：预检只读、不改文件、不返回正文片段/敏感元数据；按 ZIP 部件与轻量 XML 特征给确定性 `Feature`/`Severity`/说明；损坏/未知包显式错误；`OFFICE-SUPPORT.md` 的过期“结构编辑入口只有桥”一行随 O-05 本版修正。
- **D10（验证与流程）**：每项独立 commit；只跑改动的定向 E2E + harness + 相关回归；全部后台封闭实例自动执行，不申请系统授权、不占前台、不触碰安装版；真实平台操作一律不执行。

---

## 1. ⑧ 运营 P-07：指标来源、观测窗口与缺失值诚实（P0 旗舰，M–L）

### 1.1 用户场景与证据

**场景**：运营在周报、平台表现、实验报告里看到“平均浏览 320”“A 比 B 高”，但不知道每个数字是手动记的、CSV 导入的还是 DPP 采集的，观测窗口可能是 7 天/累计/未知；某帖没有 views 时被静默跳过，实验在混用来源或窗口时仍给出 leader。

**当前源码复核（2026-12-18）**：
- `PromotionPost.Metrics` 只有 `views/likes/comments/collectedAt`，`MetricSnapshot` 只有 `at/views/likes/comments`（`PromotionPost.swift:16-31`）；无来源/窗口/观测时间字段。
- `PromotionStore.recordMetrics` 用 `Date()` 追加快照（`PromotionStore.swift:232-250`）；`recordImportedMetrics` 同日覆盖/追加但只写值（`PromotionStore.swift:769-789`）。
- CSV 导入 `PromotionMetricsImport.Row` 只识别 url/title/views/likes/comments/date；`PromotionMetricsImportSheet` 只显示错误与匹配列表（`PromotionMetricsImport.swift:7-64`、`PromotionMetricsImportSheet.swift`）。
- `PromotionInsights.platformStats/variantStats/bestWeekday` 均只用 `latestMetrics` 非 nil 值，未展示覆盖率与缺失数（`PromotionInsights.swift:19-100`）；`PromotionExperimentAnalysis.metricValue/report` 只用 latest 值且未声明来源/窗口（`PromotionExperiment.swift:115-185`）；`PromotionReport.markdown` 直接写值/均值（`PromotionReport.swift:79-150`）。
- 桥 `POST /promotion/metrics` 只收 views/likes/comments（`AutomationServer.swift:1266,2763`、`AutomationServer+Jobs.swift:840-860`），工具 `promotionMetrics` 同源。

### 1.2 设计契约

新增 **Foundation-only** `MetricProvenanceCore.swift`（进 `tests/run.sh` SOURCES），以及模型 Optional 字段：

```swift
// PromotionPost.Metrics / MetricSnapshot 新 Optional 字段（手写 decodeIfPresent）
var sourceKind: String?     // "manual" | "csv" | "dpp" | "api" | 未知原样保留
var sourceLabel: String?    // 用户可读来源名（如“掘金后台导出”）
var observedAt: Date?       // 平台实际观测时间（未知=nil）
var windowStart: Date?      // 指标统计窗口（未知=nil，不默认填充）
var windowEnd: Date?
var note: String?           // 导入/人工备注（≤200 字，不含秘密）
```

`MetricProvenanceCore` 真值表：
- `classifySource(raw)`：规范化为 `manual/csv/dpp/api/unknown`；未知非空值保留原值并标 `unknownSource`（不丢弃、不猜）。
- `metricState(value)`：`nil -> missing`、`0 -> measuredZero`、`>0 -> measured`；严禁把 missing 当 0。
- `compare(before: Observation, after: Observation, field)`：
  | 条件 | 结果 |
  |---|---|
  | 任一值 nil | `.notComparable("missing-value")` |
  | 两侧来源均为 legacy/unknown | `.comparable(delta, warnings:["legacy-source"])`（保留旧增长能力） |
  | 来源一侧 unknown/一侧规范或两侧不同 | `.notComparable("source-mismatch")` |
  | 两侧窗口均存在且不相等（精确到秒） | `.notComparable("window-mismatch")` |
  | 仅一侧窗口存在 | `.notComparable("window-missing")` |
  | 两侧窗口都缺 | `.comparable(delta, warnings:["window-unknown"])` |
  | 时间倒序（after 记录早于 before） | `.notComparable("time-order-invalid")` |
  | 通过来源/窗口/时间检查 | `.comparable(delta, warnings: 前序列表)` |
- `coverage(posts, from, to, metric)`：输出 `publishedCount / measuredCount / missingCount / zeroCount / legacyCount / sources[] / windowedCount`，覆盖按帖子最新观测与窗口过滤；每个报告/实验行都能引用同源覆盖数字。
- 导入 provenance：CSV 列别名扩展 `source/来源`、`observed at/observedAt/观测时间`、`window start/start/窗口开始`、`window end/end/窗口结束`、`note/备注`；日期无效、数字非法、无指标列/无匹配列给 row/parse error；空指标单元保持 nil；同日同 URL 同 source+window 才替换，不同 provenance 追加新快照（不静默覆盖）；单文件上限 2MB/2000 行，超出明确 `file-too-large`。
- 持久化/同步：仍走既有 promotion 域，`PromotionPost` 编解码保持旧 JSON 可解；旧字段 `collectedAt`/`at` 保留为记录时间，不冒充平台观察时间。

### 1.3 接口、UI 与错误码

- 桥：`POST /promotion/metrics` 增可选 `sourceKind/sourceLabel/observedAt/windowStart/windowEnd/note`；响应 `metrics` 增 provenance；`POST /promotion/metrics/import`（`text` 必填，`apply?:bool` 默认 false=预览；返回 `rows/errors/unmatched/duplicateCount/imported`，`apply=true` 才写盘，原子写+`.bak`）；`GET /promotion/metrics/coverage?periodDays=7`（只读覆盖摘要）。
- 工具：`promotionMetrics` 参数与回执扩展同一 schema；`promotionReport` 输出 Markdown 增加“指标口径与覆盖”段；不新增工具名。
- UI：`PromotionMetricsImportSheet` 增加列识别结果、有效/跳过/未匹配行、来源/窗口预览与“导入 N 行（跳过 M）”确认；`PromotionMetricsEditor`/帖子指标行显示来源 chip（手动/CSV/DPP/旧数据）、观测时间、窗口与缺失 `—（未测）`；报告/实验/平台表现显示 `已测/总数` 与来源/窗口；新增离屏快照 `metricprovenance`。
- 错误码：`invalid-input`、`invalid-date`、`invalid-number`、`unsupported-source`、`window-inverted`（start>end）、`ambiguous-match`、`file-too-large`、`post-not-found`、`missing-value`、`source-mismatch`、`window-mismatch`、`time-order-invalid`；桥失败统一 `Error: ` 前缀。

### 1.4 验收与风险

- Harness：Core 真值表（missing/zero、legacy/异常来源、窗口相等/单边/不等/倒置、时间倒序）、CSV 解析/别名/坏日期/空值/同日合并、旧 `PromotionPost` 缺字段解码、报告/实验/coverage 快照数字。
- 定向 E2E `promotion-metrics-provenance`（≥18 checks）：手动带来源/窗口记录→回读；CSV dry-run 不写盘；apply 导入含缺失/0/非法日期/未匹配/重复；混源比较返回 `source-mismatch`；窗口不等不比较；旧数据计算保留 `legacy-source` 警告；平台表现/实验报告显示缺失数与来源；实验混源不宣称 leader；`metricprovenance` 快照；桥错误码与回读。
- 回归：`promotion-readiness`、`promotion-interaction-evidence`、`promotion-publication`、`promotion-accounts`、`promotion-agent`；旧 CSV/报告既有断言只允许新增字段，不删除旧字段。
- 风险/回退：旧记录缺 provenance 时只标未知；混源比较严格阻止可回退为只读提示；CSV 批量导入原子失败不部分写；导入预览/回执不返回原始整表或秘密。

---

## 2. ① 浏览器 B-06：扩展能力契约与运行时权限闸门（P1，M）

### 2.1 场景与证据

用户安装/更新扩展前看到“支持/不支持/风险”，但安装后某些 API 可能真正可用、某些未声明 API 也可能被 background RPC 放行，或可选权限被误以为已授予。

**当前源码复核**：
- `PluginPackageCore.supportedPermissions` 与 `riskTable` 存在，安装 Sheet 展示摘要/风险/未知权限（`PluginPackageCore.swift:39-130`、`PluginPermissionViews.swift`）；`Plugin.optionalPermissions` 只展示，运行时无授予（`Plugin.swift:57-58`）。
- `PluginBackgroundRuntime.pluginPermissionAllows` 只显式闸门 cookies/tabs/webRequest/history/bookmarks/downloads/native；`default: return true`（`PluginBackgroundRuntime.swift:768-804`），`permissions == nil` 旧包全部放行；`scripting`、`notifications`、`contextMenus`、`declarativeNetRequest`、`storage`、`alarms` 等无统一闸门。
- 现有 E2E `tests/plugin-permissions-e2e.py` 已覆盖安装清单/未支持标记/风险/哈希/升级；新行为必须保持既有字段与兼容。

### 2.2 设计契约

新增 Foundation-only `ExtensionCapabilityCore.swift` 作为**单一能力矩阵**（由 `webext-api.js`/`PluginBackgroundRuntime.dispatchHostRPC` 实际命名空间维护，不手抄多份）：
```swift
struct Capability { permission, supported: Bool, runtimeEnforced: Bool,
                    hostScoped: Bool, requiresDeclaration: Bool, risk, note }
struct Assessment { declared, hosts, optional, rows, unsupported, optionalUngranted,
                    legacyMode, warnings }
```
- 矩阵规则：新包（`permissions != nil`）运行时按矩阵对敏感命名空间要求声明；未声明返回统一错误 `permission-not-declared`；host 范围权限（cookies 等）继续校验 `host_permissions`，越界 `permission-host-scope-denied`；`optional_permissions` 只展示、运行时 `permission-optional-not-granted`；未知/未实现命名空间 `permission-unsupported`（安装可提示但不假装支持）；旧包 `permissions == nil` 保留当前 permissive 行为，但所有 UI/桥/快照标 `legacyMode` 与 `legacy-allow`。
- 安装/升级 UI（`PluginInstallSheet`/`PluginPanel`/`PluginPermissionViews`）：显示“支持并运行时强制 / 声明但本版不支持 / 可选未授予 / 旧包未声明”；升级时 diff 新增/移除权限并显示 `new-runtime-gate` 提醒；保持 `unsupportedPermissions` 字段语义与旧 E2E 兼容；新增离屏快照 `extensioncapabilities`。
- 桥：`GET /extensions/capabilities`（返回矩阵+已安装扩展 assessment 摘要，不含脚本正文）；`POST /extensions/capabilities/check`（只读校验 manifest 对象 `{permissions, optional_permissions, host_permissions}`，返回 assessment；不写文件、不安装）；`GET /plugins` 既有字段保留并加 `capabilitySummary/legacyMode/optionalUngranted`；EP 文档与 `check-routes.py` 同步。
- 禁止：不新增 nativeMessaging 实现、不建立 Chrome 商店、不自动授予 optional permissions；旧包装载不因闸门升级被打断（legacy 标签明确）。

### 2.3 验收/风险/回退

- Harness：矩阵真值表（每个 Matrix 行、声明/未声明/可选/host 越界/legacy）、manifest 解析、assessment 稳定排序、旧 `PluginPackageCore.summarize` 兼容测试。
- 定向 E2E `extension-capability`（≥12 checks）：用临时 `.msex` fixture 安装声明 storage/tabs 与未声明 scripting 的包，调用 background RPC 验证允许/拒绝错误码；legacy/nil 包标 legacyMode 且保持允许；`GET/POST` check 接口只读不改 mtime；升级 diff 与快照 `extensioncapabilities`；清理测试插件。
- 回归：`plugin-permissions`、`extension-options`、`extension-commands`、`extension-event-queue`。
- 风险：内置目录/用户扩展可能依赖未声明 API——第 0 天先扫描 `Plugins/`、随包 catalog、测试 fixture；发现缺口先补内建声明或明确 legacy 例外表，不悄悄放行；闸门回退保留旧行为开关并记录 legacy 计数。

---

## 3. ② Agent A-06：技能契约体检（P1，M）

### 3.1 场景与证据

技能作者/用户写了带 `vars`、`tools:`、触发短语与附属文件的技能，但运行时可能留下未声明的 `{{placeholder}}`、声明了不存在/当前不可见的工具、引用缺失的 `scripts/`/`references/` 文件，或多个技能抢同一触发短语；现有页面只显示使用次数/成功率。

**当前源码复核**：
- `SkillVars.missing` 只检查**已声明 vars** 且正文占位符缺失（`SkillVars.swift:108-120`）；未声明的 `{{name}}` 不会报错；`SkillVars.placeholders/parse/declaredTools` 已存在（同文件）。
- `BrowserToolProvider.loadSkillText` 只处理已声明 vars、风险摘要、附属文件清单（`BrowserToolProvider.swift:41-78`）；未检查 declaredTools 是否在工具目录、未校验占位符/附属路径。
- `SkillStore` 读取 frontmatter `declaredTools`、`vars`、`companionFiles`（`SkillStore.swift:42-75,641-660`）；`SkillScanner` 提供风险 rules；`SkillHealth`/usage 只看 outcomes（`SkillCandidateCore.swift:81-100`）；`AgentSkillsView` 展示健康/历史/候选。

### 3.2 设计契约

新增 Foundation-only `SkillContractCore.swift`：
```swift
enum Severity { error, warning, info }
enum Code { missingName, missingDescription, emptyBody, undeclaredPlaceholder,
            unusedVar, missingDefault, unknownDeclaredTool, duplicateTool,
            missingCompanionFile, triggerAmbiguous, unsafePattern, overContentLimit }
struct Input { name, description, frontmatterPresent, body, declaredVars: [SkillVars.Var],
               companionPaths: [String], referencedPaths: [String],
               knownTools: Set<String>, triggerSamples: [String],
               otherSkillTriggers: [String: [String]] }
struct Diagnostic { code, severity, message, detail? } // detail 不含秘密
struct Report { skill, diagnostics, errors, warnings, infos, summary }
```
- 规则：有 frontmatter 但缺 name/description、空正文、正文有非文档示例的未声明 `{{x}}`（warning，不自动改）、已声明 var 未在正文出现/无默认值（info/warning）、声明工具不在 `knownTools`（warning）、工具重复（warning）、正文引用 `scripts/...`/`references/...` 等相对路径不存在（warning）、多技能共享同一触发短语/样本（warning `triggerAmbiguous`，复用 `SkillTrigger.resolve` 的歧义思想）、`SkillScanner` 风险命中（warning/info）、正文/文件上限提示。诊断稳定排序（severity→code→detail），不读取/回显任何环境秘密。
- `useSkill` 集成：加载成功后在正文/附属文件清单后附加一行 `Contract warnings: code1, code2`（仅 warning/error，最多 6 项，不塞完整内容/不改变主成功路径）；原有“声明 var 缺失”仍按错误拒绝；不自动修复技能。
- 服务/桥：`SkillContractService` 汇总全部技能（当前 `SkillStore.skills` + 工具目录单一来源）；`GET /skills/contracts?name=` 只读返回摘要/诊断（不返回技能正文）；`POST /skills/reload` 后重新计算；不新增 Agent 工具名；`skillcontracts` 离屏快照（固定 fixture 与真实汇总均可）。
- UI：`AgentSkillsView` 技能卡/详情加“Check Contract…”按钮打开 `SkillContractSheet`：按 error/warning/info 分组、展示 code/建议、附属文件缺失/工具未知、复制摘要；不直接编辑文件。

### 3.3 验收/风险/回退

- Harness：每个诊断码的真值/边界/稳定排序、占位符 declared/undeclared、工具重复/未知、路径引用解析（安全相对路径、拒绝 `../` 越界）、trigger 歧义、旧技能无 frontmatter 兼容。
- 定向 E2E `skill-contract`（≥12 checks）：在封闭 dataDir 放置多个临时技能（含未声明占位符/未知工具/缺失 companion/重复触发/风险文本）→ reload → `/skills/contracts` 返回诊断；`useSkill` 文本带 warning 行且仍成功（声明 var 缺失仍失败）；桥只读不写技能文件（mtime/哈希不变）；`skillcontracts` 快照；清理技能文件。
- 回归：`skill-history`、`sync-skills`、`agent-eval` 相关技能用例（只跑受影响项，不跑 190 全量）。
- 风险：对“示例代码块里的 `{{...}}`”可能误报——规则只扫描正文普通文本中的 `{{name}}`，允许 fenced code block 内排除或标 info；不自动改技能；回退只隐藏诊断入口不改变 useSkill 行为。

---

## 4. ③ 融合 F-07：DPP Studio 受控本地执行（F-05 第二阶段，P1，M–L）

### 4.1 场景与证据

Studio 已能做只读动作计划与 **fill-only** 本地试填（v0.9.35 F-05）；但适配器的 `click`/`select` 等本地动作仍只能用 Agent 工具逐次审批。用户希望：在 Studio 中看到明确步骤/风险，显式确认一次后执行本地动作，并得到不含敏感值的执行回执；outbound/persist/danger 仍只展示计划与审批要求。

**当前源码复核**：
- `DPPStudioActionPlanCore.allowedSteps = ["fill"]`，其他步骤进入 `step-not-allowed-in-studio`（`DPPStudioActionPlanCore.swift:111,139-193`）；`DPPStudioTrialService.trial` 只允许 local fill（`DPPStudioTrialService.swift:189-260`）。
- `DesireProtocol.ProtocolAction.staticRiskFloor` 已能把 navigate/open/click submit/pressKey Enter 升为 sideEffect，mcp/upload 升 danger（`DesireProtocol.swift:298-345`）；`DPPActionApprovals` 有 host×action allow/deny（`DPPActionApprovals.swift:19-70`）；`DPPActionUndoCore` 记录最近成功动作/undo（`DPPActionUndoCore.swift`）。
- 现有 `pageAction` 执行器已支持 fill/click/select/mcp/navigate/upload/pressKey（`BrowserToolProvider+DOMTools.swift:1575-1625`），但 Studio 复用时必须继续走审批/风险边界，不能直接旁路 executeJS。

### 4.2 设计契约

新增 Foundation-only `DPPStudioExecutionCore.swift` + `DPPStudioExecutionService.swift`（服务复用 `DPPStudioTrialService` 的计划解析与页面目标探测，不重写宿主执行器）：

1. **可执行 plan v2**：`effectsClass == .local && danger != true`；步骤白名单 `fill / select / click`；`click` 目标不得命中 submit 类或触发 `staticRiskFloor != .base`；任何 `navigate/open/mcp/upload/pressKey` 返回 `step-not-allowed` 或 `step-risk-floor`；每个 selector 必须静态（无 `{`/`}` 模板）；`select` 值静态；最多 20 步；`fillPairs` 规则沿用。
2. **目标校验**：新增 `TargetRequirement`：`fill/select` 要求唯一可见且可编辑；`click` 要求唯一可见、未 disabled、可交互（按钮/链接/可点击 role）；隐藏/不可见/多匹配/禁用分别 `target-hidden/target-missing/target-ambiguous/target-disabled`；所有目标在执行前一次校验，任何不满足不执行第一步。
3. **一次性票据**：`Ticket { id UUID, actionName, host, pageURL, frameHost?, planHash, issuedAt, expiresAt = issuedAt+120s, consumed: Bool }` 仅内存保存；用户点击 Studio 的“Approve & Run Once”才生成；执行前复核当前页面 host/pageURL/frame/changed planHash：
   - 复用/过期 → `ticket-consumed`/`ticket-expired`；页面/计划变更 → `plan-stale`/`page-changed`；票据动作/宿主不符 → `ticket-mismatch`。
   - 桥自动化接口：`POST /dpp/studio/action-prepare`（只读返回计划/目标状态/hash）和 `POST /dpp/studio/action-execute`（必须带 `ticketID` + `planHash`；仅 automation 模式存在，等价既有 `/approvals/resolve` 的测试边界）；正常 UI 使用同一 Core 签发票据；Agent 工具/模型不可调用票据签发。
4. **执行与回执**：依次执行白名单步骤，每步记录 `{index, op, selectorKind, status ok|failed, code}`，**不存/不返回值、正文、Cookie**；执行前后校验 host/URL 未变；中途页面变化或导航立即停止并 `outcome-unknown`/`host-changed`，绝不继续或自动重试；可选 `action.success` 选择器存在性作只读 postcondition（不满足 `postcondition-failed`）；成功动作写入既有 `PageActionLedger`/tab `lastDPPAction`（供 `pageUndo`），失败不标成功；收到取消/超时返回 `cancelled`/`timed-out`，只读回执可查。
5. **仍禁止**：outbound/persist/danger/unknown 仅返回 `effect-requires-approval`/`effect-unknown`，不生成票据、不执行；`staticRiskFloor` sideEffect/danger 的 local 动作也不进 Studio，仍走既有 Agent 审批。

### 4.3 UI/错误码/验收

- UI：`DPPStudioSheet` 动作行：`fill` 动作保留“Trial Fill Locally”；可执行 local 动作显示“Review & Run…” → Sheet 展示 planHash、步骤列表（op+selector，值只显示“已确认/已隐藏”）、目标唯一状态、风险下限、复选框“我确认执行这些本地步骤”、按钮生成票据并执行；执行后显示回执（步骤结果/耗时/code，不含值）；快照 `dppstudioexecution`。
- 错误码：`action-not-found`、`action-run-invalid`、`effect-requires-approval`、`effect-unknown`、`step-not-allowed`、`step-risk-floor`、`step-invalid`、`target-hidden`、`target-missing`、`target-ambiguous`、`target-disabled`、`page-unsupported`、`page-loading`、`page-changed`、`host-mismatch`、`plan-stale`、`ticket-missing|expired|consumed|mismatch`、`postcondition-failed`、`outcome-unknown`、`cancelled`、`timed-out`。
- Harness：Core plan v2 白名单/静态风险下限/票据状态机/TTL/消费、回执序列化不含值、错误码优先级。
- 定向 E2E `dpp-studio-execution`（≥20 checks，假站点 fixture）：local click 非 submit 成功并回执/可 undo；点击后页面行为正确；target hidden/ambiguous/disabled 拒绝；submit/type=submit/Enter/navigate/mcp/upload 步骤拒绝；planHash 变更/页面跳转/票据复用/过期拒绝；outbound/persist 只给计划不执行；取消/成功条件失败；回执/桥状态不含填充值；`dppstudioexecution` 快照；自动化 approve 路径与正常 UI 共用 Core。
- 回归：`dpp-studio-trial`、`dpp-studio-preview`、`dpp-studio-validation`（若有）、`promotion-platform-editors`、`promotion-publication`、`workflow-…` 不涉及；重点 `dpp-studio-*` 与 pageUndo/审批相关用例。回退：关闭 Studio “Review & Run”入口，保留 F-05 fill-only 试跑与只读计划。

---

## 5. ④ 自动化 W-04：待跑队列跨进程接管无重复/无丢失（P1，M）

### 5.1 场景与证据

桌面隐藏唤醒/常驻实例重启时，落盘等待队列（`jobs.residentQueue`）需要被接管运行：当前 `ResidentJobCoordinator.adoptPersistedQueue` 先 `remove(entry.id)` 再调用 `BackgroundAgentRunner.run`（`ResidentJobCoordinator.swift:78-100`）；若进程在 remove 后、runner 持久化 spec/checkpoint 前崩溃，条目丢失；若两个实例同时启动，都可能读到同一队列并重复取走/执行；`ResidentQueueStore` 只写整数组文件，无条目级 claim（`ResidentQueueStore.swift:12-105`）。运行中作业已有跨进程 O_EXCL 租约（`ResidentJobStore.claimLease/crossProcessClaim`，`ResidentJobStore.swift:167-242`），队列接管尚未对齐。

### 5.2 设计契约

新增 Foundation-only `ResidentQueueTakeoverCore.swift` + 改造 `ResidentQueueStore`/`ResidentJobCoordinator`：
- `EntryState`: `queued/claimed/running/done/expired`；`Claim { ownerPID, bootID, token, claimedAt, heartbeatAt, expiresAt=60s }`；`claimDecision(existing, requester, now, bootID, timeout)` 真值表：
  | 现有状态 | 条件 | 结果 |
  |---|---|---|
  | 无 | — | `.claimed`（新建 O_EXCL claim 文件） |
  | queued | — | `.claimed` |
  | claimed/running | 同 ownerPid+bootID | `.renewed` |
  | claimed/running | bootID 变或心跳超时 | `.takeover`（新 token/owner，旧 token 失效） |
  | claimed/running | 未过期且异主 | `.busy(owner)` |
  | done/expired/损坏 claim | — | `.claim` 或清理后重试，不重复运行 |
- 原子流程：
  1. `adopt` 逐条 `claim`（claim 文件 `residentQueueClaims/<entryID>.json`，`open(O_CREAT|O_EXCL)` + 原子写，占位空文件处理为损坏/过期可清理）。
  2. 只有 claim 成功才从队列持久数据中“标记 claimed/移入处理中”并运行；在 runner 返回且 spec/checkpoint 已落盘后标 `done` 并删除队列条目/claim；若 runner 未持久化 spec/启动失败，恢复条目为 queued 并清 claim（不丢）。
  3. 崩溃/退出：claim 超时或 bootID 改变后可被新进程接管；已进入 runner 的作业由既有 checkpoint/ledger/unknown 恢复保护，不重复外部动作；接管不修改历史用户队列顺序，按 priority/enqueuedAt/id 稳定排序。
  4. 旧格式 `jobs.residentQueue.json`（`[Entry]` 无状态）直接解码为 queued；持久化写 `.bak`/原子替换；单实例原有 `enqueue/remove/clear/statusRows` 语义保持；`statusRows` 增 `state/ownerPID/stale` 字段（不泄露 prompt）。
- 桥/调试：`GET /resident/status` 的 `queue` 行加 `state/claimedAt/stale`（保留旧字段）；`/resident/queue/simulate` 已有 observe/clear 等能力扩展 `claim-stale`/`hold-next` DEBUG 门闩（仅测试）；不新增对外工具。
- 错误码：`queue-full`、`claim-busy`、`claim-expired`、`claim-corrupt`、`adopt-failed`、`spec-persist-failed`；回执/日志只含 entryID/标题摘要，不含 prompt 正文。

### 5.3 验收/风险/回退

- Harness：Core claim 真值表（双请求竞争、同主续约、异主 busy、超时接管、boot 变更、损坏 claim、过期清理）、旧队列 JSON 解码、FIFO/优先级排序、状态迁移不重复。
- 定向 E2E `resident-queue-takeover`（≥15 checks，封闭实例 + DEBUG 门闩）：enqueue 多条→首启接管/执行并持久化→杀进程/模拟中途退出→重启后未执行条目不重复、不丢失；两进程/双 claim 文件竞争（可通过隔离 dataDir/DEBUG claim 模拟或 helper）只一个 owner；claim 过期后的接管；处于 running 的 spec 不被重复执行；`/resident/status` 状态字段；`residentqueue` 快照；清理。
- 回归：`resident`、`resident-queue`、`resident-unknown-recovery`、`task-triggers`、`job-chain`（相关核心链；如环境失败按规范记录/跳过，不算通过）。
- 风险：双实例测试依赖端口/进程隔离，优先用 Core 文件锁 + DEBUG 单实例状态注入；不新增队列引擎/数据库；接管失败保留原队列可重试；回退保留旧 adopt 路径（单实例安全路径）但双实例仍有限制，发版说明必须如实。

---

## 6. ⑤ VideoPro V-08：渠道交付包字幕/章节伴随文件与清单校验（P1，M）

### 6.1 场景与证据

V-07 已能一次导出多渠道视频与封面并写 manifest（`VideoChannelExportCore.swift:102-190`、`VideoChannelExportService.swift`），但项目的字幕与章节标记仍需分别走 `exportSubtitles`/`exportChapters`（`VideoEditorStore.swift:870-880,1629-1655`）手工另存，渠道交付包不记录它们，取消/失败/重跑时也不知道字幕/章节是否齐全。

### 6.2 设计契约

扩展 `VideoChannelExportCore`/`Service`（保持 `video-channel-export/1` 向后兼容，新增 Optional 字段，手写 decodeIfPresent）：
- 请求可选：`subtitles?: Bool | { format?: "srt"|"vtt"|"ass", tracks?: "all"|"bilingual", trackID?: uuid }`（默认 none）；`chapters?: Bool`（默认 false）。UI Sheet 增加“Include subtitles (all text tracks / bilingual, SRT/ASS)”与“Include chapters (.txt)”选项；存在文字轨/标记时默认勾选但用户可取消；桥缺省保持旧输出不变。
- 输出：`sidecars/subtitles.<format>`（`tracks=all` 合并全部有内容文字轨；`bilingual` 复用既有合并，若不足两轨返回 `no-subtitles` 跳过）；`sidecars/chapters.txt`（复用 `TimelineCore.chaptersText` 的 `MM:SS 名称`，空标题 fallback 同现有）；均使用既有编码/解析函数，原子写、路径安全、`overwrite` 预检包含 sidecar 文件；已存在且 `overwrite=false` 返回 `output-exists` 并列出具体文件。
- Manifest 新增 Optional `sidecars: [SidecarRecord]?`（空则省略编码）：
  ```swift
  struct SidecarRecord: Codable, Equatable {
    var kind: String        // "subtitles" | "chapters"
    var format: String      // "srt"|"vtt"|"ass"|"txt"
    var file: String        // 相对 pack 根
    var status: String      // "done"|"failed"|"cancelled"|"skipped"
    var cueCount: Int?; var markerCount: Int?
    var byteCount: Int?; var sha256: String?
    var errorCode: String?
  }
  ```
  `manifest.status` 规则：所有通道 + 请求 sidecars 均 done→`done`；取消→`cancelled`；任一失败→`failed`（或既有 partial 规则，明确定义并测）；skipped 不算失败；manifest 仍先写 `.bak`，运行中/取消/失败都落盘；`projectChangedDuringRun` 保持。
- 回读校验：生成后重新用 `SubtitleCore.parse` 校验 cue 数/首尾时间/文本摘要哈希（不写正文到 manifest/bridge），章节逐行解析验证 `MM:SS` 与标记数；SHA-256/byteCount 从磁盘重读；sidecar 失败不谎报 done；桥/工具回执增 `sidecars`（不含字幕正文），`editVideoPro` 的 `channelExport` 参数描述扩字幕/章节选项；`videochannelexport` 快照展示 sidecar 行。
- 错误码：`invalid-subtitle-option`、`no-subtitles`、`no-markers`、`subtitle-write-failed`、`chapter-write-failed`、`sidecar-verification-failed`；不破坏旧 `invalid-channel/empty-timeline/output-exists/export-failed`。

### 6.3 验收/风险/回退

- Harness：sidecar request 解析/默认/非法选项、路径安全、manifest 编解码旧版本缺 sidecars、状态归并规则、章节文本/字幕 cue 计数回读规则。
- 定向 E2E `video-delivery-sidecars`（≥16 checks，真实 2s 素材 + 文字轨/标记 fixture）：不带选项保持 V-07 输出；带字幕 SRT/ASS、双语、章节导出成功；manifest sidecars 字段/哈希/字节/计数三方一致；回读 SRT/章节内容与时间；空字幕/空标记 skipped；已有文件拒绝/不覆盖；取消/失败 manifest 记录状态；无正文回执；`videochannelexport` 快照；源工程不变。
- 回归：`video-channel-export` 17/17、`videopro-subtitles`、`video-parity`、`video-export-diagnosis`、`video-alpha-export`。
- 风险：ASS 样式依赖标题轨；字体/中文字符串编码按 UTF-8；字幕内容不进 manifest/log（只存哈希/数量）；失败回退可只输出视频/封面并在 manifest 明确 sidecar failed，不自动重试。

---

## 7. ⑥ ImagePro I-07：`.desimage` 工程预检与链接源收集（P1，M）

### 7.1 场景与证据

`.desimage` 工程可含嵌入/链接智能对象（`LayerSource` 含 `kind/linkedPath/bookmark/embeddedPNG/sha256`，`LayerSourceCore.swift:8-139`），工程打开时逐个加载图层图片，缺失仅 flash 一条 `Project is missing a layer image`（`ImageEditorSession.swift:595-633`）；`LayerSourceCore.status` 已能判断 linked `unchanged/changed/missing/unreadable`（`LayerSourceCore.swift:89-114`），但没有工程级预检/收集链接源动作，移动工程或源文件改版后才逐个发现。

### 7.2 设计契约

新增 Foundation-only `ImageProjectAuditCore.swift` + 服务/命令：
- `audit(manifest, layerFilesPresent, maskFilesPresent, sourceStatuses)` 输出：
  - `errors`: `manifest-version-unsupported`、`active-layer-missing`、`missing-layer-file`、`missing-mask-file`、`missing-linked-source`、`unreadable-linked-source`、`changed-linked-source`、`linked-source-too-large`、`project-too-large`；
  - `warnings`: `legacy-linked-source`（无 hash/bookmark）、`over-size-near-limit`、`embedded-source-count`；
  - `summary`: 图层总数/有像素/缺失/链接源数/嵌入源数/总嵌入字节/状态统计；`ok` 与 `safeToCollect`（无 missing/unreadable、未 over-limit；有 changed 时需 `acceptChanged`）。
- `collect`：从当前会话/工程目录构建**新** `.desimage` 包；对所有 linked 源：
  1. 通过 `LayerSourceCore.resolveURL` 找到文件并校验 current SHA-256；`missing/unreadable` 直接拒绝（返回 `collect-blocked`+原因）；
  2. `changed` 且未显式 `acceptChanged=true` 返回 `source-changed` 需用户确认；确认后读取当前字节，限制 50MB/对象、500MB/工程，转嵌入 PNG（保持图层像素尺寸/变换/蒙版/文字形状/滤镜/调整不变），`kind=embedded` 并可保留 `sourceLabel` 元数据；
  3. 复制现有图层/蒙版/清单到新包（目录原子创建，先写临时目录再原子移动到目标；不改源工程目录任何文件；目标已存在拒绝或新名），写后独立读回：manifest 可解码、每个层/蒙版/source 哈希匹配、总大小校验、状态 `collected`；旧源工程 `.desimage` 不动。
- 命令/桥：`POST /image/project/audit`（`path` 只读，返回 report）；`POST /image/project/collect`（`path`, `output`, `acceptChanged?:bool`，只写新包）；`editImage` 增 `project` 子命令 `audit|collect`（同服务，沿用 session 寻址/错误前缀）；`imageprojecthealth` 离屏快照。
- UI：ImagePro 菜单/面板“Project Health…”打开 `ImageProjectAuditSheet`：列出错误/警告、missing/changed 链接源、嵌入总大小与收集按钮；收集前确认 changed；结果 toast/回读；不自动修改图层源（需用户操作）。
- 错误码：`project-not-found`、`invalid-package`、`manifest-version-unsupported`、`missing-layer-file`、`missing-mask-file`、`missing-linked-source`、`unreadable-linked-source`、`source-changed`、`source-too-large`、`collect-blocked`、`output-exists`、`write-failed`、`verification-failed`。

### 7.3 验收/风险/回退

- Harness：audit 真值表（每个 error/warning/统计/阈值边界）、collect 前置判定（missing/unreadable/changed 未确认/超限/目标存在）、旧 `.desimage` 解码、哈希/路径安全检查。
- 定向 E2E `image-project-collect`（≥15 checks）：创建含嵌入层与链接源 `.desimage`（可复现 fixture、含 8/16-bit 源、蒙版/文字/裁切）；`audit` 只读（mtime/字节不变）；missing/changed/readable 状态；collect 生成新包并读回确认 kind=embedded、像素/变换/蒙版/裁切保持、原工程不变；changed 未确认拒绝/确认后嵌入并记录源哈希；missing 阻断；超限阻断；输出冲突不覆盖；`imageprojecthealth` 快照；旧工程仍可打开/导出。
- 回归：`image-object-preservation`、`image-link`、`image-export-integrity`、`image-crop`、`image-vector-mask`。
- 风险：书签/路径在无沙盒可解析；无权限/坏源明确 unreadable，不静默替换；收集大工程内存/字节上限先验后写；回退保留只读 audit，不提供 collect 按钮；不改变 `.desimage` schema 版本（新增字段仅可选，旧版本忽略 source 仍可打开）。

---

## 8. ⑦ 办公 O-09：办公文件打开前兼容预检（P1，M）

### 8.1 场景与证据

用户打开 `.docx/.pptx/.xlsx` 后才知道某些结构不可编辑（修订/嵌套表/现代批注/组合形状/共享公式/图表等），或转出/保存可能受 `textutil`/局部补丁边界影响；当前编辑视图分散显示局部只读原因（例如 `DocxParagraphCore.swift:6-120`、`PresentationTextEditorSheet.swift:217`、`SpreadsheetViewerView.swift:270`），缺少“打开前/打开时一次说清”的文件级兼容预检。`OFFICE-SUPPORT.md` 末尾仍留有过期的“结构编辑入口只有桥，查看器没有合并/冻结工具栏”一说法，需随 O-05 一并修正。

### 8.2 设计契约

新增 Foundation-only `OfficePreflightCore.swift`（或 `OfficePreflightScanner` 配合）与只读服务：
- 输入文件路径/字节；轻量 ZIP 列表 + 必要 XML 特征扫描（不解析整包、不修改、不写临时文件，单文件扫描上限 100MB/5000 部件；超限返回 `scan-limit-exceeded` 并给可打开提示）；对非 ZIP/损坏包返回 `invalid-package`/`encrypted-or-legacy-format`（合法但只读的 `.doc` 等给只读提示）。
- 输出 `Report { kind, features[], diagnostics[], canOpen, editLevel, saveNotes[], warningCount }`；`Feature` 含稳定码、显示名、状态（`supported`/`readonly`/`preserved`/`limited`/`unsupported`）与说明，覆盖至少：
  - DOCX：`tracked-changes`（简单修订可接受/拒绝，复杂保留）、`content-controls`（只读）、`fields`（只读）、`modern-comments`（只读）、`embedded-objects`（保留）、`macros`（保留不执行；转换可能不支持）、`external-links`、`text-boxes`（部分可编辑）；
  - PPTX：`modern-comments`（只读）、`charts`（保留不改）、`smartart`/`groups`（只读）、`embedded-objects`、`macros`、`external-links`、`merged-table-cells`（只读）、`notes`（可编辑）；
  - XLSX：`shared-array-formulas`（只读）、`pivot-tables`（保留）、`data-validation`（保留）、`conditional-formatting`（部分读写）、`charts`（保留）、`external-links`、`macros`、`freeze-panes`（已支持显示/结构写）、`merged-cells`（已支持结构写）。
- `editLevel` 规则：有 `macros`/encrypted→`readonly-or-preserve` 提示（不执行宏）；仅支持结构/纯文本编辑时给 `limited-edit` 与具体可编辑范围；无限制→`full-editor`（仍受现有安全写回约束）；任何结论仅做确定性特征判断，不承诺完整 Office 兼容。
- 桥/UI：`POST /documents/preflight`（`path`，只读返回 report；不返回文件正文/单元格内容）；`GET /documents/preflight?path=` 可选；`officepreflight` 快照；Office 查看器/编辑器工具条“Compatibility…”按钮及首次打开有 warning 时的提示条；`OfficePreflightSheet` 按特征显示状态/可编辑范围/保存说明；不自动修改文件。
- 错误码：`not-found`、`invalid-package`、`encrypted-or-legacy-format`、`scan-limit-exceeded`、`invalid-kind`、`read-failed`；未知部件不崩溃，计入 `unknown-part` info/warning。

### 8.3 验收/风险/回退

- Harness：各 kind 的特征真值表、状态归并、editLevel 规则、扫描上限/空包/缺核心部件、稳定排序、ZIP 路径安全校验。
- 定向 E2E `office-preflight`（≥14 checks）：生成最小 ZIP/XML fixture（docx 带 tracked/content-control/macro/external；pptx 带 chart/modern-comment/merged；xlsx 带 shared/array formula/pivot/dataValidation/external；坏 ZIP；非 ZIP `.doc`）；`POST /documents/preflight` 只读返回准确特征、源 mtime/字节不变；坏包错误码；`officepreflight` 快照；桥 HTML/命令打开不因预检改变；清理临时文件。
- 回归：`office-preservation` 18/18、`xlsx-structure`（`xlsx-structure-e2e` / targeted area）、`office-source-conflict`、`docx-*`/`pptx-*` 相关回归；同时把 `OFFICE-SUPPORT.md` 过期的结构编辑描述修正并同步 `O-05` 矩阵说明（不改历史结论，只标当前事实）。
- 风险：ZIP 解析安全（路径穿越/超大部件/压缩炸弹上限）、加密 ZIP 检测；不做完整 OOXML 语义解析，误报保守标 `limited`/`preserved`；回退只移除预检 UI/桥入口，原编辑路径不变。

---

## 9. 跨条目契约、状态机与错误码

### 9.1 共享 Core 与文件地图

| 条目 | 新增 Foundation-only Core（进 `tests/run.sh` SOURCES） | 关键接线 |
|---|---|---|
| P-07 | `Features/Promotion/MetricProvenanceCore.swift` | `PromotionPost` 可选字段、`PromotionStore`、`PromotionMetricsImport`、`PromotionInsights/Experiment/Report`、`PromotionMetricsEditor/ImportSheet`、`AutomationServer(+Jobs)`、`BrowserToolProvider` |
| B-06 | `Features/UserScripts/ExtensionCapabilityCore.swift` | `PluginPackageCore`/`PluginPermissionViews`/`PluginBackgroundRuntime`/`PluginInstallSheet`/`PluginPanel`、`AutomationServer` |
| A-06 | `Features/Agent/SkillContractCore.swift` | `SkillStore`/`SkillVars`/`BrowserToolProvider.loadSkillText`/`AgentSkillsView`/新 `SkillContractSheet`、`AutomationServer` |
| F-07 | `Features/Agent/PageProtocol/DPPStudioExecutionCore.swift` | `DPPStudioTrialService` 复用、`DPPStudioSheet`、`AutomationServer`（prepare/execute automode）、`PageActionLedger`/`DPPActionUndoCore` |
| W-04 | `Features/Jobs/ResidentQueueTakeoverCore.swift` | `ResidentQueueStore`、`ResidentJobCoordinator`、`ResidentJobStore`、`AutomationServer` 状态 |
| V-08 | 扩 `VideoChannelExportCore.swift`（sidecar 规则可拆 `VideoDeliverySidecarCore.swift`） | `VideoChannelExportService`/`Sheet`、`VideoProCommands`、`AutomationServer`/工具描述 |
| I-07 | `Features/ImagePro/ImageProjectAuditCore.swift` | `LayerSourceCore`/`ImageEditorProject`、新 `ImageProjectAuditService`/Sheet、`ImageEditorCommands`、`AutomationServer` |
| O-09 | `Features/Office/OfficePreflightCore.swift` | 新 `OfficePreflightService`/Sheet、Office 查看器入口、`AutomationServer`、`OFFICE-SUPPORT.md` |

### 9.2 持久化与兼容

- `PromotionPost.Metrics`/`MetricSnapshot`、`VideoChannelExportCore.Manifest`、`ResidentQueueStore` 新增字段全部 Optional + 手写 `decodeIfPresent`；禁止让旧文件因缺键解码失败。
- W-04 队列/claim 文件采用原子替换 + `.bak`；I-07 collect 先临时目录后原子移动；V-08 manifest sidecar 先 `.bak` 后原子写；O-09/B-06/A-06 完全只读不落盘。
- 不新增同步域/不改服务端白名单；promotion 可选字段随既有 JSON 同步，测试旧记录解码、LWW 同步回归；其余能力本地文件/内存。

### 9.3 桥/工具/文案登记

- 新增/扩展桥端点全部在 `AutomationServer.swift` 用 `ep(...)` 文档化并由 `tests/check-routes.py` 校验：`/promotion/metrics/import`、`/promotion/metrics/coverage`、`/extensions/capabilities`、`/extensions/capabilities/check`、`/skills/contracts`、`/dpp/studio/action-prepare|action-execute`（automation ticket）、`/image/project/audit|collect`、`/documents/preflight`；扩展 `/promotion/metrics`、`/plugins`、`/resident/status`、`/video/edit` 描述与 schema。
- 不新增 Agent 工具名（工具夹具 351 不变）；扩展 `promotionMetrics`/`promotionReport` 描述/参数/返回；DPP/视频命令参数描述同步 `BrowserToolProvider+Definitions.swift` 和 `tests/video-pro-actions.py` 既有闸门。
- 三语：新增 UI 字面量/dynamic 格式全部补 `Localizable.xcstrings` en/zh-Hans/zh-Hant；新增 bridge/操作文案遵守 `AGENTS.md` 契约；不把 secrets/页面文本写入回执、快照或日志。

### 9.4 UI 线框（简要）

```
P-07 指标卡/导入:
┌ Metrics · source [CSV 掘金导出] · observed 12-17 10:20 · window 12-10~12-17 ┐
│ views 320 (measured) · likes — 未测 · comments 0 (measuredZero)             │
│ 覆盖率: 已测 18/21 · 缺失 3 · legacy 2 · 来源 manual/csv                     │
└─────────────────────────────────────────────────────────────────────────────┘

B-06 安装前评估:
┌ Extension Capabilities — Manifest Probe ───────────────────────────────────┐
│ Supported & enforced: tabs (host scoped), storage (declared)               │
│ Declared but unsupported: noSuchPermission                                 │
│ Optional (not granted): bookmarks                                          │
│ Legacy package (no permissions block): runtime allows, marked legacy       │
└────────────────────────────────────────────────────────────────────────────┘

A-06 体检 Sheet:
Skill: weekly-report · 2 errors · 3 warnings
✖ undeclared-placeholder  {{week}} not in vars (line 12)
⚠ unknown-declared-tool  "postToX" not in tool catalog
⚠ missing-companion-file  references/notes.md

F-07 本地执行确认:
Action opsRefresh · local · planHash 9a3f…
Steps: 1 click .refresh-btn · 2 select #range=7d   (values hidden)
[ ] I understand this changes page state   [Approve & Run Once] [Cancel]

W-04 队列接管:
Queue entry <id> · queued/claimed/running · owner pid/boot · claim age 12s
[adopt] → claim ok → run → spec persisted → done (no duplicate)

V-08 渠道包:
ChannelExports/demo-20261218/
  manifest.json (records + sidecars: subtitles.srt done cues=42; chapters.txt done markers=5)
  x/demo.mp4, cover..., sidecars/subtitles.srt, sidecars/chapters.txt

O-09 打开前预检:
.docx · limited-edit · 5 features
⚠ macros preserved (not executed) · tracked-changes limited · content-controls read-only
```

---

## 10. 统一验证矩阵、性能预算与第 0 天 Go/No-Go

### 10.1 验证矩阵

| 层 | 覆盖 | 通过线 |
|---|---|---|
| Harness | 8 个 Foundation Core（新增/扩展）+ 旧数据解码/真值表/错误码/静态闸门 | `tests/run.sh` 全过；新 Core 文件进 SOURCES |
| 定向 E2E（每项一个新脚本，后台 `--no-activate` 封闭实例） | `promotion-metrics-provenance`、`extension-capability`、`skill-contract`、`dpp-studio-execution`、`resident-queue-takeover`、`video-delivery-sidecars`、`image-project-collect`、`office-preflight` | 各自新增检查全过；不改真实公开动作/不触碰安装版/不占前台/不请求授权；锁屏或权限缺失按规范自动跳过并记原因 |
| 回归（按改动面） | `promotion-readiness/interaction-evidence/publication/accounts/agent`；`plugin-permissions`/`extension-*`；`skill-history`/`sync-skills`；`dpp-studio-trial/preview`；`resident`/`resident-queue`/`resident-unknown-recovery`/`task-triggers`；`video-channel-export`/`videopro-subtitles`/`video-parity`/`video-export-diagnosis`；`image-object-preservation`/`image-link`/`image-export-integrity`；`office-preservation`/`xlsx-structure`/`office-source-conflict` | 相关回归通过；环境跳过单列；不跑无关全量 |
| 发版 / 文档 | `CHANGELOG`、What's New ≥3 条三语（发版前补）、`check-whatsnew --require 0.9.36`、`check-localization-coverage`、`check-routes`、`check-conventions`、`release-gates.sh 0.9.36`、`release.sh 0.9.36` | 发版前按 `VERSION-PLANNING §4.2/§5`；用户明确说「发」后才执行；不提前冻结/不打 tag |

### 10.2 五维能力证据映射

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-07 | Optional provenance 字段/CSV 列 | Store record/import/insights/experiment/report/桥/工具 | 来源/窗口/缺失/覆盖率/报告脚注 | 旧 JSON 可解，新快照重开保留 | 坏日期/混源/倒序→稳定阻断或警告，不伪造 |
| B-06 | manifest 权限/可选/host 清单 | `ExtensionCapabilityCore`→安装 UI/运行时 RPC/桥 | 支持/不支持/强制/legacy 标签与拒绝原因 | 权限字段往返，旧包不变 | 未声明/越界/可选未授予/损坏 claim 稳定拒绝 |
| A-06 | frontmatter vars/tools/triggers/companions | `SkillContractCore`→SkillsView/useSkill 警告/桥 | 错误/警告分组与缺失文件/工具提示 | 只读不改技能，重载重算 | 坏 frontmatter/未知工具/缺文件不崩溃，不自动改 |
| F-07 | local action plan + 用户票据 | 目标校验/一次性票据/执行器/账本 | 确认 Sheet/步骤回执/拒绝原因 | 票据内存不跨重启；账本/回执可查 | 旧目标/页面变/过期/重复票据/半途导航→unknown，不自动重试 |
| W-04 | queue entries + claim 状态 | claim 文件→runner→spec/checkpoint→done | 状态/owner/stale 与接管结果 | 队列/claim 原子落盘，旧格式兼容 | 崩溃/超时/双实例→接管或不重复，不丢条目 |
| V-08 | subtitles/chapters 选项 | Service 复用字幕/章节导出+manifest | Sheet 选项/sidecar 结果/失败原因 | manifest `.bak`/读回与重开可查 | 空轨/空标记/写失败/取消逐项状态，不覆盖 |
| I-07 | `.desimage` manifest/链接源 | audit/collect 服务/命令/桥 | 缺失/changed 清单与新包结果 | 新包独立、可解码/校验哈希 | missing/unreadable/越限/目标存在阻断，不改源 |
| O-09 | 文件包部件/特征 | scanner→preflight report/桥/Sheet | 打开前支持/只读/保留说明 | 只读不落盘，重开一致 | 坏包/加密/超限/未知部件稳定报错或提示 |

### 10.3 性能/资源预算与第 0 天 Go/No-Go

- P-07：500 帖/5000 快照内存计算 O(n)；CSV 2MB/2000 行；零网络；不阻塞 UI 主线程长任务（导入异步/主线程轻量）。
- B-06：矩阵为常量集合，RPC 判断 O(1)；安装清单扫描包已有上限；不改包安装哈希/签名流程。
- A-06：单技能正文解析上限（如 256KB/200 文件），全量技能体检在后台/按需；不调用模型网络。
- F-07：目标探测与执行有明确 2–5 秒单步超时/总超时（≤15 秒），票据 120 秒；不执行任何网络脚本外的导航/mcp；每页最多执行一次票据。
- W-04：队列 50 条，claim O(1)/条+小文件；接管/恢复不重跑正在运行作业；状态查询不读 prompt 正文到回执。
- V-08：manifest/哈希读回复用流式/分块；单文件 sidecar 上限（如 5MB 字幕/1MB 章节）；不改素材/时间线。
- I-07：audit 只读 manifest+哈希/文件存在，collect 受 50MB/对象、500MB/工程上限保护，后台执行并取消边界清晰。
- O-09：ZIP 部件数/单部件/总解压字节上限（100MB/5000 部件/10MB XML 片段），超限立即 fallback 报告 `scan-limit-exceeded`，不拖死 UI。

**第 0 天 Go/No-Go（编码前先做，失败则裁剪/顺延该子项并记录）**：
1. **P-07**：确认 `SyncPromotion`/promotion 域现网模型可容纳 Optional provenance 字段，不改服务端白名单；核对旧 `PromotionPost` 样本与 `promotion-report` 断言。
2. **B-06**：扫描随包 catalog 与现有测试包的实际 manifest 权限/使用命名空间；若内置扩展缺声明，先补内置 manifest 或列入兼容表，再对新建包收紧默认拒绝；确认 `webext-api.js` 所有 ns 映射到矩阵。
3. **A-06**：确认 `AgentToolCatalog`/工具定义能提供稳定已知工具名集合（不手写名单），核对 `SkillVars.placeholders` 对 fenced code 的处理策略；确认旧技能无 frontmatter 兼容。
4. **F-07**：确认 `pageAction` 执行器可复用且不绕审批（只接白名单步骤）；验证 click 目标可交互可见探测（区别于 fill editable 探测）；确认 `PageActionLedger`/`lastDPPAction` 记录合同与自动化票据只存在于测试/自动化路径。
5. **W-04**：验证 `open(O_CREAT|O_EXCL)` 在封闭 dataDir/多进程模拟可用；审阅 `ResidentQueueStore` 现有全部调用点与旧 JSON fixture，确保旧格式解码与单实例顺序回归有基线。
6. **V-08**：确认 `VideoChannelExportCore.Manifest` 自定义/合成 Codable 对 Optional sidecars 旧 manifest 兼容；确认 `exportSubtitles` 与 `exportChapters` 可在无 UI 后台服务中复用且失败可返回。
7. **I-07**：确认 `.desimage` 工程打开/保存完整字段（mask/crop/text/shape/filter/source）与 PNG 嵌入限制；验证 linked source bookmark/path 在封闭测试环境可解析，缺失/变更判定可复现。
8. **O-09**：核对 `OFFICE-SUPPORT` 当前真实支持矩阵与 ZIP 部件扫描边界；确认轻量 XML 特征扫描不会误读加密/坏包导致崩溃；确认查看器工具条入口位置与现有 `OfficeSourceConflictSheet` 风格一致。

---

## 11. 批次、依赖与提交顺序（用户说「按默认开始」后）

| 批次 | 条目 | 依赖 | 提交/验证 |
|---|---|---|---|
| 批 0 | 第 0 天 Go/No-Go 1–8；建 `feat/v0.9.36` | 基线 `9e0675bf` | 0-day 笔记写入规划稿 §14/临时记录（不改产品） |
| 批 A（运营地基） | P-07 | 无（复用既有 promotion 域） | 单独 commit；harness + `promotion-metrics-provenance`；回归 `promotion-readiness/interaction-evidence/publication/accounts` |
| 批 B（浏览器/Agent） | B-06 + A-06 | 批 A 不依赖，可并行开发但分开提交 | 各自 commit；harness + `extension-capability` / `skill-contract`；回归 `plugin-permissions`/`skill-history`/`sync-skills` |
| 批 C（融合/自动化） | F-07 + W-04 | F-07 复用 F-05/审批/ledger；W-04 复用 resident lease/queue | 各自 commit；harness + `dpp-studio-execution` / `resident-queue-takeover`；回归 `dpp-studio-trial/preview`、`resident*`、`task-triggers` |
| 批 D（专业交付） | V-08 + I-07 + O-09 | V-08 复用 V-07；I-07 复用 I-03/LayerSource；O-09 复用 Office 读取/矩阵 | 各自 commit；harness + `video-delivery-sidecars` / `image-project-collect` / `office-preflight`；回归各自主题 |
| 批 E（收口） | What's New 0.9.36 ≥3 条三语、CHANGELOG、BRIDGE/OFFICE/ROADMAP/BACKLOG/§14 回填、静态闸门、相关回归 | 所有条目 | 文档 commit；等用户明确说「发」后再走发版闸门 |

每项独立 commit，共享文件按 hunk/条目切分或顺序提交（不混 unrelated）；每项新 Core 进 `tests/run.sh` SOURCES，`tests/targeted.json` 增加对应 area；所有验证后台自动执行，不要求前台/授权/守屏。

---

## 12. 开放问题、Risks 与后续迭代路线

### 12.1 待用户拍板/默认开放问题

- **P-07 混源比较**：默认“不同 source 或窗口不给比较/leader”；若用户希望旧数据仍照常比较，可改为“保留旧比较但显式标 legacy”。是否同意默认严格？
- **B-06 旧扩展兼容**：默认旧 `permissions==nil` 保持 legacy 允许并标记；是否要求后续版本强制用户补声明/降权？
- **F-07 范围**：默认仅 local + 白名单 fill/select/click 且用户一次性确认；是否希望本版就纳入 persist/outbound 审批（不推荐，应走既有 Agent pageAction 审批链）？
- **W-04 双进程验证**：默认 Core 文件锁 + DEBUG 单实例门闩验证；若需真实双封闭实例并发运行，需额外端口/隔离方案与用户确认。
- **V-08 字幕/章节默认值**：默认 API/桥关闭、UI 有内容时默认勾选；是否希望导出包默认总是带字幕/章节？
- **I-07 collect 目标**：默认只写新包不改旧工程；是否接受“覆盖原工程前先 `.bak`”模式作为后续增强？
- **O-09 范围**：默认 docx/pptx/xlsx 轻量特征预检，不解析 PDF/旧 `.doc`；是否要把 PDF 也纳入只读预检？
- 真实平台 L3/L4、新 Rust 提取器、P-01/P-02 等仍不在本版；如需要另行授权/排期。

### 12.2 主要风险

- P-07 可能触及既有报告/实验断言与旧同步数据；必须保留旧字段/旧文案兼容、先跑旧 `promotion-*` 回归，不把“无 provenance”变成数据丢失。
- B-06 收紧运行时闸门可能破坏现有内置/用户扩展；必须第 0 天审计 catalog/fixture，先补声明或 legacy 例外，闸门拒绝只返回结构化错误，不改页面/崩溃。
- A-06 诊断可能误报技能里代码示例的 `{{...}}`；规则尽量保守、仅警告不改文件，保旧 useSkill 行为。
- F-07 任何执行入口都不能绕过审批：票据只内存、一次消费、绑定 planHash/host/URL、目标预检先于任何步骤；默认只 local 白名单；失败/页面变化不自动重试；自动化票据路由仅测试模式可用并明确文档。
- W-04 文件锁/崩溃窗口要覆盖陈旧 claim、损坏 claim、旧格式迁移；不重复执行已运行作业；不能因接管丢队列或改用户顺序。
- V-08/I-07/O-09 都是“交付/证据”类改动，容易只做状态字段不做实际产物；必须做文件回读（字幕解析/章节行、工程重开/哈希、ZIP 特征源不变）而非只看桥 JSON。
- 测试必须后台封闭实例、无系统授权、不触碰 `/Applications/Desire.app`、不重开沙箱；环境不具备的检查自动跳过并记录，不伪装通过。

### 12.3 后续与候补池（不因本版未取而丢弃）

- 运营：P-01 四平台只读能力预演（真实账号另行授权）、P-02 真实发布 L4 回执恢复、P-04 多账号调度/配额/团队审计、P-05 证据矩阵持续维护、P-08 竞品变化历史/回读（本版先由 P-07 解决指标口径）、P-09 周报冻结导出（可后续小项）。
- 其他主题：B-01 会话恢复补充、B-02/B-03/B-05 维护；A-03/A-04 回归维护、A-08 成本/权限体验；F-06 有限表达式/断点续跑暂缓；W-07 持久 Webhook/业务幂等暂缓；V-05 HDR/HLG、V-06 嵌套序列（独立 spike）；I-06 RAW/CMYK/PatchMatch/分块（独立 spike）；O-05 办公矩阵持续维护、O-07 50k 流式/公式引擎/自由白板（独立评估）；P-05 等。
- 规划/文档：`ROADMAP-BACKLOG.md` 新增 O-09/F-07/V-08/I-07 等新候选及状态；分析报告原文不改写，后续只追加结论链接；所有合理候选保留。

---

## 13. 规划检查记录（2026-12-18）

- 基线 `main` / `9e0675bf`（v0.9.35 已发版，tag `v0.9.35` → `807ce9ea` / 构建 676；harness 8421/0、本地化 8917 键）；已读 `docs/VERSION-PLANNING.md`、`docs/ROADMAP.md`、`docs/ROADMAP-BACKLOG.md`、八主题 `ANALYSIS-*-2026-12-16.md`、`docs/OPERATIONS-*`、`docs/OFFICE-SUPPORT.md`、`docs/MODULE-IMAGEPRO.md`、近期源码。
- 当前源码核实（2026-12-18）：
  - P-07：`PromotionPost.swift:16-31` Metric 字段只有三指标+记录时间；`PromotionStore.swift:232-250,769-789` 记录/导入无 provenance；`PromotionMetricsImport.swift` 无 source/window 列；`PromotionInsights.swift:19-100`/`PromotionExperiment.swift:115-185`/`PromotionReport.swift:79-150` 直接使用 latest 值；`AutomationServer.swift:1266,2763` 桥参数仅三指标。
  - B-06：`PluginPackageCore.swift:47-130` 支持/风险表；`PluginBackgroundRuntime.swift:768-804` 仅部分 ns 闸门且 `default: return true`；`Plugin.swift:57-58` optional 仅展示；`tests/plugin-permissions-e2e.py` 已有清单/不支持标记测试；`PluginBackgroundRuntime.swift:819` 统一 dispatch 入口可接矩阵。
  - A-06：`SkillVars.swift:108-120` 仅查已声明 vars；`BrowserToolProvider.swift:41-78` loadSkillText 未查未声明占位符/declaredTools/companion 路径；`SkillStore.swift:42-75,641-660` 已有 declaredTools/companion 数据；`SkillCandidateCore.swift:81-100` 健康只看 outcomes。
  - F-07：`DPPStudioActionPlanCore.swift:111,139-193` 仅允许 fill；`DPPStudioTrialService.swift:189-260` 试填只 local fill；`DesireProtocol.swift:298-345` staticRiskFloor；`DPPActionApprovals.swift:19-70`；`BrowserToolProvider+DOMTools.swift:1575-1625` 既有执行器步骤；`DPPActionUndoCore.swift`/`PageActionLedger` 既有 undo/账本。
  - W-04：`ResidentJobCoordinator.swift:78-100` 先 `remove` 再 run；`ResidentQueueStore.swift:12-105` 无 claim/只写整数组；`ResidentJobStore.swift:167-242` 已有运行中 job 的 O_EXCL 租约，可复用模式。
  - V-08：`VideoChannelExportCore.swift:102-190` manifest 只有 channels/covers；`VideoChannelExportService.swift` 无 sidecar；`VideoEditorStore.swift:870-880,1629-1655` 已有字幕/章节导出函数；`VideoProCommands.swift` 已有 `channelExport`。
  - I-07：`ImageEditorProject.swift:14-75` manifest 含 source/mask/crop；`LayerSourceCore.swift:89-114` 已有链接状态；`ImageEditorSession.swift:584-633` 打开缺失只 flash、保存/打开无工程级预检/collect；`ImageEditorCommands.swift:2256-2315` 有 smart/relink/update 单层操作。
  - O-09：`DocxParagraphCore.swift:6-120`、`PresentationTextEditorSheet.swift:217`、`SpreadsheetViewerView.swift:270` 等分散局部只读提示；`SpreadsheetViewerView.swift:734` 已有结构编辑按钮（推翻旧 `OFFICE-SUPPORT.md:103` 的“只有桥”过期描述，需随 O-05 修正）；尚无统一打开前 `OfficePreflightCore`/桥/Sheet。
- 本稿只新增规划文档并更新 `ROADMAP.md`/`ROADMAP-BACKLOG.md`/`README.md` 的版本规划状态；**未改产品代码、未建分支、未构建/跑测试、未发版**。下一步等用户确认范围或说「按默认开始」。

---

## 14. 实施记录（2026-12-18，feat/v0.9.36 → main）

按 §0 默认决策（D1–D10）与 §11 批次在 `feat/v0.9.36` 落地，每项独立提交：

- **P-07 ⑧运营（旗舰）**：`MetricProvenanceCore` + `PromotionPost.MetricProvenance` Optional/手写 `decodeIfPresent` + `PromotionStore.recordMetrics/recordImportedMetrics` + CSV 来源/窗口/备注列解析与坏行跳过 + `PromotionInsights/Experiment/Report/View` 口径/覆盖/可比性 + `/promotion/metrics`、`/promotion/metrics/import`、`/promotion/metrics/coverage`、`metricprovenance` 快照；`promotion-metrics-provenance` 14/14。
- **B-06 ①浏览器**：`ExtensionCapabilityCore` 单一矩阵/评估/`gate`；`PluginBackgroundRuntime` 运行时结构化拒绝（未声明/可选未授予/不支持/站点范围越界），旧包 legacy 标记放行；`MSExInstaller`/`PluginPermissionViews`/`pluginSummary` 安装前/已装显示；`/extensions/capabilities`、`/extensions/capabilities/check`、`extensioncapabilities` 快照；另修复新装/启用插件的 content script 未挂到已开标签 webview 配置（`PluginStore.installContentScriptUserScripts` + 实时刷新）；`extension-capability` 12/12，`plugin-permissions` 16/16。
- **A-06 ②Agent**：`SkillContractCore`/`SkillContractService` 只读体检（占位符/var/工具/附属文件/触发冲突/风险/超长正文）；`useSkill` 附 `Contract warnings`（≤6 码，不阻断）；技能卡片 Check Contract Sheet、`/skills/contracts`、`skillcontracts` 快照；不返回正文；`skill-contract` 8/8。
- **F-07 ③融合**：`DPPStudioExecutionCore`/`DPPStudioExecutionService` prepare/approve/execute；local 非 danger 白名单 fill/select/click，风险 click/navigate/open/mcp/upload/pressKey/模板值阻断；`confirm=true`+`planHash` 生成 120s 一次性内存票据，执行目标变化/失败也消费不可重放；回执不含值；`/dpp/studio/action-prepare|approve|execute`、Sheet、`dppstudioexecution` 快照；`dpp-studio-execution` 15/15。
- **W-04 ④自动化**：`ResidentQueueTakeoverCore` + `ResidentQueueStore` 条目级 O_EXCL claim/心跳/过期/接管/running 不自动接管；`ResidentJobCoordinator` 先 claim+markRunning，仅 `outcome.jobID != nil` 移除队列/complete，否则释放保留 queued；DEBUG `/resident/queue/debug`；`resident-queue-takeover` 12/12，`resident-queue` 11/11、`resident` 13/13。
- **V-08 ⑤VideoPro**：`channelExport` 支持 subtitles（srt/vtt/ass × all/bilingual）/chapters sidecars，写入 `sidecars/` 并回读校验；`Manifest.sidecars` Optional 自定义 `decodeIfPresent` 兼容旧 manifest；skipped/failed/cancelled 状态；Sheet 选项与结果行、`videochannelexport` 快照；`video-delivery-sidecars` 12/12，`video-channel-export` 回归通过。
- **I-07 ⑥ImagePro**：`ImageProjectAuditCore`/`ImageProjectAuditService` 只读 audit（manifest 版本/缺层/缺蒙版/活动层/链接源缺失/变更/不可读/legacy/50MB 单对象与 500MB 工程限制）与 collect 仅写新包、changed 需 `acceptChanged`、回读无 linked、源工程/源文件不变；`/image/project/audit|collect`、Project Health Sheet、`imageprojecthealth` 快照；`image-project-collect` 17/17，`image-link`/`image-object-preservation`/`image-export-integrity` 回归通过。
- **O-09 ⑦办公**：`OfficePreflightCore`/`OfficePreflightService` 只读 ZIP/XML 特性扫描与稳定错误码（不改文件/不返回正文）；docx/pptx/xlsx 查看器入口/Sheet、`/documents/preflight`、`officepreflight` 快照；`OFFICE-SUPPORT.md` 修正过期结构编辑说明；`office-preflight` 7/7，`office-preservation`/`xlsx-structure`/`office-source-conflict` 回归通过。

**统一验证**：`tests/run.sh` 纯逻辑 **8490/0**、本地化 **8990 键**、What's New 42 条最新 0.9.36；Debug arm64 构建成功 0 警告；新增八项定向 14/12/8/15/12/12/17/7 全过；回归 batch（promotion-readiness、promotion-interaction-evidence、promotion-accounts、promotion-publication、extension-commands、extension-event-queue、extension-options、skill-history、dpp-studio-trial、dpp-studio-preview、task-triggers、video-channel-export、image-link、image-object-preservation、image-export-integrity、office-preservation、xlsx-structure、office-source-conflict）全过；`plugin-permissions` 16/16、`resident-queue` 11/11、`resident` 13/13。`videopro-subtitles` 31/35：4 项依赖系统语音合成的讲解视频出片超时（环境 TTS 超时，与本版改动无关，未宣称通过）。

**未做/边界**：不新增同步域、不做真实平台 L3/L4、不新增 Agent 工具名、不改 250MP 大图护栏；发版记录见 §14.1。

### v0.9.36 发版记录（2026-12-18）

- 用户明确说「发」。`feat/v0.9.36`（实现提交 `95b090a7` P-07 / `bb5fcbaf` B-06 / `e05a8f83` A-06 / `c07b1cf6` F-07 / `72b6c5b0` W-04 / `b110287d` V-08 / `1b98ab6e` I-07 / `ba7b7b4d` O-09 / 文档与 i18n `b1771860`）已 ff 合入并推送 `main`（`b1771860`）。
- `scripts/release-gates.sh 0.9.36` 在 main 运行并提交回执 **`bd7c5b31`**（`releaseBuild=passed` 增量 Release 构建零警告 + `smoke=passed` 48/48；harness/190/agentEval/perf 默认 skipped；回执记录 commit `b1771860`）。
- `scripts/release.sh 0.9.36` 从 main 创建并推送 `release/v0.9.36`，冻结提交 **`52fe5d28`**（版本 0.9.36 / 构建 **677**，CHANGELOG 冻结 `[v0.9.36] - 2026-12-18`，website zh/en/llms/sitemap 同步）；脚本内 harness **8490/0**、本地化 **8990** 键、What's New 42 条最新 0.9.36、静态门全过、`check-rust.sh`（fmt/clippy/test）全过、回执/版本断言通过。
- `release-local.sh` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）完成 arm64/x86_64 Release 构建（各 0 警告）、签名、打包、上传与回验：arm64 `Desire-v0.9.36-macos-arm64.zip` **73,736,602 B** SHA-256 `9c39489d8fbdfb6c06dd20cdf1184473d7ecd9f69e91e39b5a2d026b36db19a9`；x86_64 `Desire-v0.9.36-macos-x86_64.zip` **77,321,109 B** SHA-256 `9429b93a89b0a596ddb3f9f1db110d6d9d0f067fc05ee3c773a51388220f8e95`；`SHASUMS256.txt` **195 B** SHA-256 `49811a7f97e9cbf2b1f188bb94d059bc24452f25e8cfb49ba6fc9786aa8c2aa2`；`rollout.json` **35 B** SHA-256 `44b67205008ba2d4b01576d4c30fc8aa1e5a9cf66a8e4f06893c86ded0a952e0`。远端 digest 与本地/三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）。
- tag `v0.9.36` → `52fe5d283901133a492e34d6f56f2b6f1e724602`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.36 ；`release/v0.9.36` 已 ff 合回 main 并推送（main=`52fe5d28`）。发版后回填 `ROADMAP.md`/`ROADMAP-BACKLOG.md`/`README.md`/`AGENT-HISTORY.md` 与本记录。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/构建进程；未触碰 `/Applications/Desire.app`。`videopro-subtitles` 31/35（4 项系统 Speech 合成超时环境项）如实记录，未宣称通过。
