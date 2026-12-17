# v0.9.37 规划稿（2026-12-18）—— 交得清 · 验得实 · 回得去

> **状态**：**已发版**（2026-12-18 用户「发」；`feat/v0.9.37` 已 ff 合入 main 并推送，`release/v0.9.37` 冻结 `bf2ce175` / 构建 **678**，tag `v0.9.37` → `bf2ce175`；本机双架构稳定签名构建上传与远端回验通过）。基线：`main` / `5145189a`（v0.9.36 已发版，tag `v0.9.36` → `52fe5d28` / 构建 **677**）。实施、验证与偏差见 §15，发版记录见 §15.5。
> **主题**：八个产品主题全部覆盖，每主题至少一项：**⑧ 运营 P-09（P0 旗舰，周报冻结与可交付证据包）+ P-08（竞品变化历史）**；① 浏览器 **B-08**（扩展可选权限授予/撤销）、② Agent **A-08**（技能包导入预检与原子替换）、③ 融合 **F-08**（Studio 执行回执历史与复核）、④ 自动化 **W-09**（待跑队列可见/可取消/满队列显式拒绝）、⑤ VideoPro **V-09**（渠道交付包完整性校验）、⑥ ImagePro **I-08**（`.desimage` 原子保存、备份与恢复）、⑦ 办公 **O-10**（PDF 打开前只读兼容预检）。
> **参考文档定位**：`docs/ROADMAP-BACKLOG.md`、`docs/ROADMAP-0.9.36-PLAN.md` §12.3（P-08/P-09 后续路线）、`docs/ANALYSIS-*-2026-12-16.md`、`docs/OPERATIONS-*.md` 仅作**取项与方向辅助参考**，不是事实结论或固定范围；所有现状已按 2026-12-18 当前 `main` 源码复核（见 §14）。分析报告原文不改写，后续只追加结论链接。
> **范围守卫**：不新增同步域（P-08/P-09 为本地文件，运营字段仍复用既有 promotion 域）；不新增 Agent 工具名（`toolDefs` 保持 351，不改 `agent-eval` 用例数）；不改变八主题与可选轨道容量规则；不触碰 `/Applications/Desire.app`、不重开 App Sandbox、不要求前台/人工授权/守屏；本版不做真实平台 L3/L4、不自动发布/回复/私信，不用假数据冒充平台已验证；不做 Rust 提取器新增（只保留 `check-rust.sh`）。
> **可选轨道（2026-12-18）**：⑪ DPP：F-08 延续 Studio 执行回执与复核，不新增 DPP 协议/适配包 schema，DPP 一致性回归随 F-08；⑫ Website：本版只随发版同步版本号/llms/sitemap，不做新页面；⑬ desire-tools：本版**无新增 Rust 提取器**，保留 `scripts/check-rust.sh` 质量门。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-09** 运营周报冻结与可交付证据包 | 编号沿用 v0.9.36 §12.3，**P0 旗舰** | M–L | `PromotionReportArchiveCore` + 不可变周报快照文件 + 本地列表/详情 + `report.md`/`report.json`/`manifest.json` 交付包回读 |
| ⑧ 运营能力 | **P-08** 竞品变化历史与可复核差异 | 编号沿用 v0.9.36 §12.3 | M | `CompetitorHistoryCore` + 本地历史记录（摘要/增删摘录/边界/上限）+ 时间线 Sheet/桥 |
| ① 浏览器基础 | **B-08** 扩展可选权限按需授予、撤销与持久化 | 新编号，承接 B-06 | M | `ExtensionCapabilityCore` 扩展 + `Plugin` 授予列表 + 运行时 gate 放行/收回 + 设置 UI/桥 |
| ② Agent 基础 | **A-08** 技能包安全导入预检与原子替换 | 新编号，承接 A-06 | M | `SkillPackageAuditCore` + 只读预览 + 同名备份/原子替换/失败恢复 + 受限大小/路径检查 |
| ③ 融合 | **F-08** Studio 本地执行回执历史与复核 | 新编号，承接 F-07 | S–M | `DPPStudioReceiptHistoryCore` + 本地上限 50 条回执 + 历史 Sheet/桥（永不存值） |
| ④ 自动化 | **W-09** 待跑队列可见、可取消、满队列显式拒绝 | 新编号，承接 W-04 | M | `ResidentQueueControlCore` + 队列 Observable/UI + 满队列 `queue-full` 不静默丢弃 + 取消边界 |
| ⑤ VideoPro | **V-09** 渠道交付包完整性校验 | 新编号，承接 V-07/V-08 | M | `VideoDeliveryVerifyCore` + 只读校验服务（存在/字节/哈希/状态/路径安全）+ Sheet/桥 |
| ⑥ ImagePro | **I-08** `.desimage` 原子保存、备份与恢复 | 新编号，承接 I-07 | M | `ImageProjectSaveCore` + 临时包写入→独立回读→备份→原子换入 + 恢复服务/入口 |
| ⑦ 办公能力 | **O-10** PDF 打开前只读兼容预检 | 新编号，补齐 O-09 未覆盖的 PDF | M | `PDFPreflightCore` + PDFKit 只读检查 + 特性/动作风险矩阵 + Sheet/桥 |

### 0.2 不做与非目标

- **不重做已经存在的能力**：不重新规划指标 provenance/覆盖率（P-07）、技能契约诊断本身（A-06）、扩展能力矩阵与运行时拒绝本身（B-06）、Studio 一次性票据与白名单执行本身（F-07）、队列 claim/接管本身（W-04）、渠道 sidecar 导出本身（V-08）、`.desimage` 只读 audit/collect（I-07）、docx/pptx/xlsx preflight（O-09）、`SkillHistoryStore` 恢复（v0.9.25）、`PageActionLedger` 内存环形账本（v0.9.17）。
- **不新增同步域或云服务字段**：P-08 历史、P-09 快照/交付包、F-08 回执历史均为本机文件；P-08 明确不写回 `PromotionCompetitorSource` 的同步模型；B-06 的 `Plugin` 仅本地偏好持久化，不改扩展同步语义。
- **不新增平台外发/真实账号动作**：不登录真实平台、不自动发布/回复、不刷量/批量私信；P-08 竞品检查仍走既有后台只读临时标签/opsCompetitor；P-09 导出只写本地文件。
- **不扩大权限面**：B-08 只允许授予 manifest `optional_permissions` 中已声明且受支持的 API 权限，不授予未声明权限、不新增 host 可选模式、不实现 `chrome.permissions.request` JS API；A-08 不执行导入包内脚本；F-08 不自动重放或重试任何动作；I-08 不删除/覆盖源工程直到新包独立验证成功。
- **不改底层引擎上限**：不改 250MP ImagePro 护栏、不改 XLSX 20k 护栏、不改 PDF 安全栅格/涂黑语义、不改 Office 编辑边界；V-09/O-10 只读，绝不修改交付包/PDF。
- **不做**：`F-06` 有限表达式、`W-07` 持久 Webhook 投递、`V-05/V-06` HDR/嵌套序列、`I-06` RAW/CMYK/分块、`O-07` 50k 流式/公式引擎/自由白板、`P-01/P-02/P-04` 真实平台/团队化；均在候补池，不因本版未取而丢弃。

### 0.3 默认决策（用户说「按默认开始」即按此实施）

- **D1（P-09 快照不可变）**：冻结后快照只读，永不更新；快照存 `StorageRoot/promotion/reportSnapshots/<uuid>.json`（本地，不进同步）；`periodDays` 允许 1–90（默认 7），`periodStart = now - periodDays*86400` 与现有 `PromotionReport` 口径一致；Markdown 上限 2MB、JSON 上限 5MB，超出 `snapshot-too-large`；快照内只存报告已有字段与结构化覆盖率/摘要，不存 Cookie/凭据/密钥。
- **D2（P-09 导出包）**：导出写到用户指定目录下新建的 `PromotionReport-<shortID>-<UTC时间戳>/`，已存在即 `output-exists`，不覆盖；先写同父目录临时目录并逐文件回读校验，最后原子改名到目标；包内三个文件 `manifest.json`、`report.md`、`report.json`，`manifest.json` 记录 schema/快照 ID/周期/每文件字节数与 SHA-256；`report.md` 与 `report.json` 都来自同一份冻结快照（不是重新计算）；删除快照不影响已导出包。
- **D3（P-08 本地历史）**：竞品历史存本机 `StorageRoot/promotion/competitorHistory.json`，**不写入 `PromotionCompetitorSource`、不进同步**，避免 LWW 覆盖与 payload 膨胀；每源最多 40 条、每条新增/删除摘录各最多 20 行（单行 ≤160 字符、摘录总预算 ≤6KB），超出截断并标 `truncated`；旧数据首次读取用 `lastCheckedAt/lastChangeAt/lastChangeSummary` 生成一条 `legacy=true` 记录（不伪造 hash/摘录/增删数）；URL 变更清空 `lastSnapshot`，下一次检查记为新 `baseline`；历史仍按 `checkedAt` 倒序并带 `url/usedView`。
- **D4（B-08 可选权限）**：新增 `grantedOptionalPermissions: [String]?`，Optional + 手写 `decodeIfPresent`；旧插件缺键 = 未授予。只允许明确授予 `optional_permissions` 子集中 `ExtensionCapabilityCore` 支持的 API 权限；未声明、必选权限、host pattern（`<all_urls>`/`http*://` 等）、不支持权限都拒绝；授权不自动、不继承同名的 required 权限；撤销立即生效；插件更新时把已授予列表与新的 optional 声明求交（保留仍存在的、去掉已移除的）；legacy 包（`permissions == nil`）行为不变。
- **D5（A-08 导入包）**：预览只读，不落盘、不改变技能目录；结构/截断阻断（路径越界、绝对路径、符号链接/硬链接、重复规范化路径、缺 SKILL.md/唯一 md、名称非法、文件数 >200、单文件 >4MB、总量 >16MB）；`SkillContractCore` 诊断作为预览内容（error 阻断安装，warning/info 提示且需显式确认）；同名安装默认 `skill-exists`，显式 `confirmReplace=true` 才替换；替换前把完整旧技能备份到 `StorageRoot/skill-backups/imports/<safeName>/<timestamp>/`（保留每技能最近 1 份），替换失败恢复旧技能；成功/失败都不丢旧文件；不执行导入包里的任何脚本。
- **D6（F-08 回执历史）**：只记录已持有票据的 `execute` 尝试（含过期/计划过期/目标失败/执行失败/成功后置条件失败），未知 ticket 不写历史防刷；最多 50 条（最新在前）；持久化到 `StorageRoot/dpp/studio-receipts.json`（本地、不进同步），原子写 + `.bak`；**永不持久化 fill/select 值**，URL 去除 userinfo/query/fragment 并截断，selector 截断；历史是只读复核/清理，不提供重放/重试按钮。
- **D7（W-09 队列）**：容量仍为 50；满队列时 `enqueue` 返回 `queue-full`，**不再移除最旧条目**（`BackgroundAgentRunner` 返回失败 Outcome，不启动 job）；取消规则：无 claim 或 claim 过期/boot 变化且非 running 才允许 `cancel/clear`；活跃 claimed 返回 `claim-active`，running 返回 `entry-running`；UI/桥/快照永不显示 prompt 正文；旧队列 JSON（无状态数组）继续解码为 queued；W-04 claim/接管语义不变。
- **D8（V-09 交付包校验）**：只读、不修复/不重写；校验目录必须直接包含 `manifest.json`，schema 必须 `video-channel-export/1`；`deep` 默认 true 做流式 SHA-256（1MB 分块、可取消），false 只查存在/字节/状态；路径必须相对且不越出包根，遇到符号链接/逃逸路径报 `unsafe-path`；旧 manifest 无 sidecars 兼容；`projectChangedDuringRun=true` 报 warning；不把未验证的包报告为 ok。
- **D9（I-08 原子保存）**：保存先写同父目录全新临时包 `.<name>.tmp-<uuid>`，独立回读校验 manifest、全部 layer/mask PNG、文件集合恰好等于新工程需要集合（天然清掉已删图层的陈旧文件），验证通过后才替换；已有目标移至 `<target>.bak`（保留最近 1 份），临时包原子改名到目标；任何一步失败回滚旧目标，旧目标不变；`.bak`/目标损坏时 `recover` 需显式 `confirm=true`，把损坏目标移到 `<target>.corrupt-<uuid>` 再把有效备份恢复为目标；拒绝目标为符号链接。
- **D10（O-10 PDF 预检）**：只读扫描 PDFKit 页面/批注/表单/签名域及只读附件/文本层特征，不返回页面文本、元数据正文或嵌入文件内容，不写文件；扫描上限 300 页/5000 批注/200 字段，超限标 `scan-limit-exceeded` 并继续给未扫描范围提示；`locked` 为只读，`encrypted`/签名域给出 `limited` 与动作风险；动作风险与既有 `PDFFormFlattenCore/PDFFormCreator/PDFOCRCore/securityRefusal` 的拒绝条件一致，不改变现有执行路径；PDF 仍不进入 `/documents/preflight`，使用独立 `/documents/pdf/preflight`。
- **D11（验证与流程）**：每项独立 commit；新 Core 文件加入 `tests/run.sh` SOURCES；每项登记 `tests/targeted.json` 新 area 和独立 E2E；只跑与改动面相关的定向检查 + harness + 回归，全部后台封闭实例自动执行，不要求前台/授权/守屏；锁屏或权限不足自动跳过并记录原因，跳过不算通过。
- **D12（可发现性/本地化）**：新桥端点全部在 `AutomationServer.swift` 用 `ep(...)` 文档化并同步 `docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`（如 O-10 文档说明）；新 UI 全部三语 `Localizable.xcstrings`（en/zh-Hans/zh-Hant）与 AX identifier；新离屏快照 fixture 放在对应 Feature 内并在 `panelSnapshot` 接好；不新增工具名，`tests/tool-names` 夹具不变。

### 0.4 已核实剔除（2026-12-18，不再重复规划）

| 被误认为缺口的能力 | 当前已存在及源码依据 | 本版只做什么 |
|---|---|---|
| 技能契约诊断 | `SkillContractCore.swift:110-240` 已有错误/警告/信息诊断（v0.9.36 A-06） | A-08 复用诊断做导入预览，不重写诊断规则 |
| 扩展能力矩阵/运行时闸门 | `ExtensionCapabilityCore.swift` 矩阵与 `gate`（v0.9.36 B-06）；`PluginBackgroundRuntime.swift:768-804` 已接入 | B-08 只补“授予”生命周期与持久化，不改矩阵语义 |
| Studio 本地受控执行 | `DPPStudioExecutionService.swift:189-367` 已执行白名单步骤并返回无值回执（v0.9.36 F-07） | F-08 只补回执历史落盘/浏览，不扩大可执行步骤 |
| 队列跨进程 claim/接管 | `ResidentQueueStore.swift:100-190`、`ResidentQueueTakeoverCore.swift`、`ResidentJobCoordinator.swift:75-115`（v0.9.36 W-04） | W-09 只补管理可见性/取消/满队列拒绝，不改 claim 真值表 |
| 渠道导出 sidecars 与哈希 | `VideoChannelExportCore.swift:95-180`、`VideoChannelExportService.swift:130-340`（v0.9.36 V-08） | V-09 只补交付后只读复核，不改导出产物 |
| `.desimage` 只读 audit/collect | `ImageProjectAuditCore.swift`、`ImageProjectAuditService.swift:20-180`（v0.9.36 I-07） | I-08 只补保存原子性与恢复，不重复 audit/collect |
| Office docx/pptx/xlsx 预检 | `OfficePreflightCore.swift:70-130`、`OfficePreflightService.swift:65-115`（v0.9.36 O-09） | O-10 只覆盖 PDF，不改变 O-09 端点/报告 |
| 技能版本历史/恢复 | `SkillHistoryStore.swift:58-140`（v0.9.25）；`SkillStore.swift:527-548` 现有导入路径没有包预检/备份 | A-08 复用历史快照，另存完整导入备份 |
| 压缩包路径安全工具 | `ArchiveKit.swift:10-20,298-330` 已有 `Entry.isLink`、`unsafeMemberPath` | A-08 复用 `ArchiveKit`，不重造 ZIP 解析 |
| 破坏性动作账本 | `PageActionLedger.swift:1-30` 内存环形 100 条；`DPPActionUndoCore` 存在 | F-08 不改账本，只持久化 Studio 本地执行回执 |

---

## 1. ⑧ 运营 P-09：运营周报冻结与可交付证据包（P0 旗舰，M–L）

### 1.1 用户场景与现状依据

**用户场景**：运营每周一出周报，想发给团队/留档/和上周对比。现在 `GET /promotion/report`、面板「复制周报」与 Agent 工具 `promotionReport` 都从**当前** Store 实时拼 Markdown；如果周三补录了指标、删了草稿或改了目标，上周复制的周报就无法复现，也没有可核验的文件包。

**当前源码复核（2026-12-18）**：
- `PromotionReport.markdown(goals:posts:accounts:lessons:interactions:experiments:now:periodDays:)` 是纯实时函数，返回 `String`（`PromotionReport.swift:9-14`、`PromotionReport.swift:18-235`）；`now` 默认 `Date()`，没有快照模型/持久化。
- 桥 `GET /promotion/report` 调 `AutomationServer+Jobs.swift:829-840`，面板复制调 `PromotionView.swift:221-245`，工具 `promotionReport` 调 `BrowserToolProvider+DOMTools.swift:5900-5910`。
- `PromotionStore` 只有 goals/posts/accounts/lessons/interactions/campaigns/mentionSources/experiments/competitorSources/deletions 等键（`PromotionStore.swift:33-42`），没有报告快照文件或索引。
- 已有 P-07 的 `MetricProvenanceCore.coverage`（`MetricProvenanceCore.swift`）与 `PromotionReport` 的「指标口径与覆盖」段可复用，但不冻结。

### 1.2 设计契约

**新增 Foundation-only（+ CryptoKit）`Features/Promotion/PromotionReportArchiveCore.swift`（进 harness）**：

```swift
nonisolated enum PromotionReportArchiveCore {
    static let schemaVersion = 1
    static let minPeriodDays = 1
    static let maxPeriodDays = 90
    static let maxMarkdownBytes = 2 * 1024 * 1024
    static let maxSnapshotBytes = 5 * 1024 * 1024

    struct CoverageRow: Codable, Equatable {
        var field: String        // views/likes/comments
        var measured: Int
        var missing: Int
        var zero: Int
        var legacy: Int
        var unknownSource: Int
        var windowed: Int
        var sources: [String: Int]
    }
    struct Summary: Codable, Equatable {
        var goalCount: Int
        var publishedInPeriod: Int
        var totalPublished: Int
        var accounts: Int
        var interactionsInPeriod: Int
        var experiments: Int
        var lessonsInPeriod: Int
        var measuredViews: Int
        var missingViews: Int
        var zeroViews: Int
    }
    struct Snapshot: Codable, Equatable, Identifiable {
        var id: UUID
        var schemaVersion: Int
        var createdAt: Date
        var periodStart: Date
        var periodEnd: Date
        var periodDays: Int
        var markdown: String
        var markdownSHA256: String
        var summary: Summary
        var coverage: [CoverageRow]
        var contentSHA256: String
    }
    struct Meta: Codable, Equatable, Identifiable { /* id, createdAt, periodStart/End, periodDays, summary, contentSHA256 */ }

    static func validatePeriod(_ days: Int) -> String?              // invalid-period
    static func makeSnapshot(goals:posts:accounts:lessons:interactions:experiments:
                             now: Date, periodDays: Int) -> Result<Snapshot, ArchiveError>
    static func verify(_ snapshot: Snapshot) -> Bool                 // 重算 markdownSHA/contentSHA
    static func encode(_ snapshot: Snapshot) -> Data?               // 手写 decodeIfPresent 兼容以后新字段
    static func decode(_ data: Data) -> Snapshot?
    static func meta(_ snapshot: Snapshot) -> Meta
}
```

- **口径**：`periodEnd = now`；`periodStart = now - Double(periodDays) * 86_400`；`markdown` 由同一份输入、同一个 `now` 调用现有 `PromotionReport.markdown(...)` 一次生成；`summary` 与 `coverage` 从**同一批输入/同一 now** 计算（复用 `MetricProvenanceCore.coverage` 与 `PromotionSummary`/`PromotionInsights` 统计），保证 `report.json` 的数字与 `report.md` 一致。
- **哈希/不可变**：`markdownSHA256 = SHA256(markdown UTF-8)`；`contentSHA256 = SHA256(canonicalPayload)`，`canonicalPayload` 为结构化 DTO 的 JSON（`JSONEncoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]`，日期 `.secondsSince1970`），字段为 `schemaVersion, periodStart, periodEnd, periodDays, markdownSHA256, summary, coverage`（不含 `id`/`contentSHA256` 本身）；`verify` 重算两哈希。快照只读，服务没有 update/overwrite API。
- **快照文件布局**：`StorageRoot/promotion/reportSnapshots/<uuid>.json`；目录不存在则创建；写入采用 `Data.write(options: .atomic)`，写入后立刻重新 decode + verify；同一 ID 永不覆盖。`list()` 扫描目录（只读元数据，不读入全部 Markdown 也可解码小文件），损坏文件跳过并把数量/文件名留在 `invalid` 字段，不崩溃。
- **导出包布局**：`<targetDirectory>/PromotionReport-<shortID>-<YYYYMMDD-HHmmss>/`（UTC 时间戳）；若目标路径已存在返回 `output-exists`；写入同级临时目录 `.<finalName>.tmp-<uuid>` → 写 `report.md`、`report.json`、`manifest.json` → 独立回读校验每个文件字节数/SHA-256、JSON 可解码且 `verify(snapshot)` 为真 → `moveItem` 临时目录到最终名；失败清掉临时目录，原目录不变。
  ```json
  {
    "schema": "promotion-report-pack/1",
    "snapshotID": "…",
    "createdAt": "2026-12-18T10:00:00Z",
    "periodStart": "…",
    "periodEnd": "…",
    "periodDays": 7,
    "snapshotContentSHA256": "…",
    "files": [
      {"path": "report.md", "bytes": 1234, "sha256": "…"},
      {"path": "report.json", "bytes": 2345, "sha256": "…"}
    ]
  }
  ```
  `report.json` 是包含 `Snapshot` 全部字段的 JSON（Markdown 也在其中）；`report.md` 与 `report.json.markdown` 字节一致。
- **错误码**：`invalid-input`、`invalid-period`、`snapshot-too-large`、`report-not-found`、`invalid-snapshot`、`report-exists`、`output-exists`、`write-failed`、`verification-failed`、`snapshot-delete-failed`。

### 1.3 接口、UI 与接线

- **Service**：`PromotionReportArchiveService`（@MainActor，调用 `PromotionStore.shared` 的公开数组，写入 `StorageRoot` 本地目录；不进 `PromotionStore` 同步域）。
- **桥**（全部 `ep(...)` 文档化，`check-routes.py` 覆盖）：
  - `POST /promotion/reports/freeze` `{periodDays?:int}` → `{ok, snapshot:{meta, markdown?}, summary, contentSHA256}`（只返回元数据 + `markdown` 可按 query `includeMarkdown=1`；默认不返回全文避免桥响应过大）。
  - `GET /promotion/reports` → `{ok, snapshots:[Meta], invalidCount}`（最新在前）。
  - `GET /promotion/reports/detail?id=<uuid>` → `{ok, snapshot: Snapshot}`（含 Markdown、summary、coverage、hashes）；不存在 `report-not-found`。
  - `POST /promotion/reports/export` `{id, directory}` → `{ok, folderPath, manifestPath, files:[{path,bytes,sha256}]}`。
  - `POST /promotion/reports/delete` `{id}` → `{ok, deleted}`。
  - 原 `GET /promotion/report`、`promotionReport` 工具行为不变（仍是实时底稿）；规划稿/BRIDGE 注明“冻结与导出走 `/promotion/reports/*`”。
- **UI**：`PromotionView` 运营周报区增加「Freeze Report… / 冻结周报」与「Weekly Reports…」入口；`PromotionReportArchiveSheet` 顶部周期选择（默认 7 天，1–90）、冻结按钮、列表（时间/周期/已发数/已测/缺失/哈希短码）、详情区域显示冻结 Markdown 预览（只读、可复制），`Export Pack…`（`NSOpenPanel` 选目标目录）与 `Delete`（带确认）。AX id：`promotion.reports.freeze`、`promotion.reports.list`、`promotion.reports.export`、`promotion.reports.delete`、`promotion.reports.detail`。
- **离屏快照**：`promotionreportsnapshot`（固定 snapshot 元数据 + Markdown 摘要 + 导出按钮），在 `AutomationServer.panelSnapshot` 注册；三语文案键同步 `Localizable.xcstrings`。

### 1.4 验收、风险与回退

- **Harness**：周期边界（0/1/7/90/91）、`makeSnapshot` 字段与 `PromotionReport.markdown` 同步、missing≠0 / zero / legacy 覆盖传递、canonical 哈希重算稳定、快照编解码（未来字段 Optional 缺省）、`verify` 抓篡改、`Meta` 排序。
- **定向 E2E `promotion-report-snapshot`（≥16 checks）**：种子目标/帖子/账号/互动/经验/实验 + provenance/window 指标 → freeze 1 次 → 文件存在、list 返回、detail 的 `verify` 为真、哈希一致；随后修改 Store 并生成 live report（内容变化）→ 冻结 detail/Markdown/哈希保持不变；export 生成三个文件、manifest 中每个 bytes/sha 与磁盘一致、`report.md == report.json.markdown`；再 export 同目标 `output-exists`；invalid-period / 不存在的 id / 超过 2MB markdown（可用长文本夹具）→ 稳定错误码；损坏快照文件被 list 跳过并记 invalidCount；delete 删除文件且不影响导出包；`promotionreportsnapshot` 快照 PNG；清理生成文件与临时帖。
- **回归**：`promotion-metrics-provenance`、`promotion-readiness`、`promotion-interaction-evidence`、`promotion-publication`、`promotion-accounts`、`sync-promotion`（如登记）——确保 P-07 报告输出旧字段/旧文本不变。
- **风险/回退**：快照体积/大 Store → 上限与后台生成；日期时区差异 → 冻结时存 UTC 时刻与现有 `shortDate` 显示，不按当前时区重算；导出路径安全 → 目标必须在用户选定的绝对目录下、拒绝 `..`/符号链接目标，先临时后改名；可回退为仅 UI 删除冻结入口，不影响现有实时周报；不新增同步域。

---

## 2. ⑧ 运营 P-08：竞品变化历史与可复核差异（P1，M）

### 2.1 用户场景与现状依据

**用户场景**：运营每周看竞品定价/功能页变化，当前界面只显示“最近一次”的变化摘要，上次改了什么、什么时候检查过、是否无变化、变化是新增还是删除，都没有留痕；页面临时抖一下就可能覆盖上一次 `lastChangeSummary`。

**当前源码复核（2026-12-18）**：
- `PromotionCompetitorSource` 只有 `lastCheckedAt/lastChangeAt/lastSnapshot/lastChangeSummary`（`PromotionCompetitor.swift:7-20`；自定义解码只按这些键）。
- `PromotionCompetitorChecker.check` 每次用 `PromotionCompetitorDiff.diff` 后调用 `PromotionStore.recordCompetitorCheck`（`PromotionCompetitorChecker.swift:64-75`）；Store 直接覆盖 `lastSnapshot`/`lastChangeSummary`（`PromotionStore.swift:758-768`），无历史数组/文件。
- `PromotionMarketWatchSection` 行内只渲染 `lastChangeSummary`（`PromotionMarketWatchSection.swift:54-110`）；`OperationsLoop` 复用同一 checker（`OperationsLoop.swift:217-235`），所以手动与循环检查都应有同一历史。
- 现有 `PromotionCompetitorSource` 会随 promotion 域加密同步（`SyncPromotion.swift:5-60`）；本项**不修改该同步模型**，历史单放本机，避免改服务端载荷与多端 LWW 吞历史。

### 2.2 设计契约

**新增 Foundation-only `Features/Promotion/CompetitorHistoryCore.swift`（进 harness）**：

```swift
nonisolated enum CompetitorHistoryCore {
    enum Kind: String, Codable { case baseline, unchanged, changed }
    struct ChangeRecord: Codable, Equatable, Identifiable {
        var id: UUID
        var checkedAt: Date
        var url: String               // 检查时来源 URL（URL 变更后可区分）
        var contentHash: String       // 归一化快照 SHA-256；legacy 记录为空
        var kind: Kind
        var addedCount: Int
        var removedCount: Int
        var totalLines: Int
        var summary: String
        var added: [String]           // 最多 20 行、每行 160 字符
        var removed: [String]
        var truncated: Bool
        var usedView: Bool
        var legacy: Bool?
    }
    struct StoredFile: Codable { var schemaVersion: Int; var entries: [String: [ChangeRecord]] }
    static let maxEntriesPerSource = 40
    static let maxExcerptLines = 20
    static let maxLineChars = 160
    static let maxExcerptBytes = 6_000

    static func record(kind: Kind, url: String, contentHash: String, totalLines: Int,
                       summary: String, added: [String], removed: [String],
                       usedView: Bool, checkedAt: Date, legacy: Bool = false) -> ChangeRecord
    static func append(_ record: ChangeRecord, to history: [ChangeRecord]) -> [ChangeRecord]
    static func migrated(from source: PromotionCompetitorSource) -> [ChangeRecord]
    static func encode(_ map: [String: [ChangeRecord]]) -> Data?
    static func decode(_ data: Data) -> [String: [ChangeRecord]]?
}
```

**真值表（检查结果 → 历史记录）**：

| 情况 | `kind` | `summary` | `added/removed` | `totalLines` |
|---|---|---|---|---|
| 没有 prior snapshot（首次或 URL 变更后首次） | `baseline` | 现 `PromotionCompetitorDiff.diff` 的 First snapshot 文案 | 0 / 0 | 归一化行数 |
| 有 prior snapshot 且内容相同 | `unchanged` | `""` | 0 / 0 | 行数 |
| 有 prior snapshot 且有增删 | `changed` | 现摘要（最多 3 行） | 分别截取最多 20 行（历史展示）；`addedCount/removedCount` 保留完整计数 | 行数 |
| 旧数据迁移 | `legacy=true`，`kind = changed`（若 `lastChangeSummary` 非空）否则 `baseline` | 原 `lastChangeSummary` | 0 / 0 | 0（不伪造 hash） |

- **截断规则**：每条保存的 `added/removed` 先逐行去重并截断 160 字符，最多 20 行，且所有摘录合计 ≤6000 字节；任一超限 `truncated=true`；每条摘要只存既有 3 行摘要，不存整页快照。仅保留最近 40 条（最新在前）；`append` 超出时丢最旧。
- **源变更/删除**：`PromotionStore.updateCompetitorSource` 若 URL 规范化后变化，清空 `lastSnapshot/lastChangeSummary/lastChangeAt`（保留历史记录，旧记录带旧 url）；下一次检查成为新 baseline。`removeCompetitorSource` 同时删除本机历史条目并落盘；`saveCompetitorSource`（同步应用）不改历史。
- **存储与锁**：`StorageRoot/promotion/competitorHistory.json`（本地；不进同步域、不加 `PromotionCompetitorSource` 字段）；形如 `{"schemaVersion":1,"entries":{"<sourceUUID>":[ChangeRecord]}}`；原子写 + 同目录 `.bak`（写前 `.bak`）；读取失败/损坏文件回退空 map 并记 `loadWarning`，不崩溃；`PromotionStore` 暴露 `@Published private(set) var competitorHistory: [UUID: [ChangeRecord]]` 与 `history(for:)`。
- **写入接线**：`PromotionCompetitorChecker.Result` 增加 `added/removed/totalLines/usedView`（由已有 `diff` 结果填充，不改变 `changed/summary/usedView/lines/url` 旧字段）；`PromotionStore.recordCompetitorCheck` 在覆盖 `lastSnapshot` 前依据旧/新快照计算 record，同时写来源与历史；保留旧签名重载以兼容现有调用/测试（内部生成空摘录记录）。手动检查、`OperationsLoop` 自动检查、桥检查都走同一 checker + store 路径。

### 2.3 接口、UI 与接线

- **桥**：
  - 新增 `POST /promotion/competitor/check` `{id, accountID?:string}` → 调 `PromotionCompetitorChecker.check`（走既有账号作用域/ephemeral 安全路径）；成功 `{ok:true, id, changed, summary, lines, usedView, historyCount}`，失败 `{ok:false, code:"source-not-found"|"check-failed", error}`；不返回页面全文。
  - 新增 `GET /promotion/competitor/history?sourceID=<uuid>` → `{ok, sourceID, count, entries:[ChangeRecord JSON]}`（只读）；不存在源 `source-not-found`；非法 id `invalid-input`。
  - 既有 `POST /promotion/competitor/source`、`GET /promotion/loop`、`POST /promotion/loop/run` 不改变参数；`BRIDGE.md` 与 `ep(...)` 更新。
- **UI**：`PromotionMarketWatchSection` 每个来源行增加 `History (N)` 按钮（有历史时）；`CompetitorHistorySheet`：顶部来源名/URL、筛选 `Changes only` / `All`、按 `checkedAt` 倒序列表（时间、`changed/unchanged/baseline/legacy` chip、`+N/-N`、摘要 1 行）；选中行显示增删摘录（等宽滚动区，截断提示），`legacy` 行显示旧数据无摘录说明；只读，无编辑/重放。AX id：`promotion.competitor.history`、`promotion.competitor.history.row.<id>`。快照 `competitorhistory`（固定 fixture，覆盖 baseline/changed/unchanged/legacy 四态）。
- **可发现性**：手动 `Check` 后历史计数即时刷新；`Make topic` 仍使用既有 `lastChangeSummary`（无新自动 prompt 注入）；三语键补齐。

### 2.4 验收、风险与回退

- **Harness**：`kind` 真值表（baseline/unchanged/changed）、逐行截断与总量截断、40 条上限、旧数据迁移不伪造 hash、URL 变化边界、损坏 JSON 回退、历史编码往返、`PromotionCompetitorSource` 旧 JSON 解码不变。
- **定向 E2E `promotion-competitor-history`（≥12 checks，本地假 HTTP 页面）**：添加来源 → 首次 check 生成 baseline 记录（`addedCount=0`）；页面不变再 check 生成 unchanged；改页面文案再 check 生成 changed 且摘录/计数正确、`summary` 非空；`GET history` 返回字段完整、历史最新在前、不返回整页原文（只含截断摘录/摘要）；修改来源 URL 后 lastSnapshot 清空、下次 check 为 baseline 且记录含新 URL；删除来源后历史清除；桥错误码（不存在源/坏 id）；`competitorhistory` 快照 PNG；清理来源与临时文件。
- **回归**：`operations-loop`、`promotion-readiness`、`promotion-metrics-provenance`、`promotion-reply`（如存在）、`promotion-accounts`；promotion 同步 LWW 读数不被历史影响。
- **风险/回退**：页面文本进入历史摘录（与现有 `lastSnapshot` 同级敏感度）—只存本机、限制长度/条数、不进 Agent/同步；历史文件损坏→空历史；可分开关隐藏 History 入口但保留采集；不改同步载荷，避免 256KB `MAX_PAYLOAD_BYTES`（服务端 `sync_model.rs:179`）风险。

---

## 3. ① 浏览器 B-08：扩展可选权限按需授予、撤销与持久化（P1，M）

### 3.1 用户场景与现状依据

**用户场景**：扩展在 manifest 里声明 `optional_permissions`（如只在用户需要时启用 `tabs`/`storage`）；v0.9.36 的运行时闸门把未授予的可选权限明确拒绝（`permission-optional-not-granted`），但用户没有任何入口去授予它，扩展的“可选能力”永远不可用，也无法撤销已授予的权限。

**当前源码复核（2026-12-18）**：
- `Plugin.optionalPermissions` 注释即“只展示，运行时不授予”（`Plugin.swift:57-58`）；`PluginStore` 的更新/启停方法不维护授予状态（`PluginStore.swift:77-83,123-135`）。
- `ExtensionCapabilityCore.assess` 只把 `optional_permissions` 中未出现在 declared 的项列入 `optionalUngranted`（`ExtensionCapabilityCore.swift:170-190`）；`gate` 对 required 未在 declared 但在 optional 中时固定返回 `permission-optional-not-granted`（`ExtensionCapabilityCore.swift:247-263`）。
- `PluginBackgroundRuntime.pluginPermissionGate` 已把 `plugin.permissions/hostPermissions/optionalPermissions` 传入 `gate`（`PluginBackgroundRuntime.swift:768-783`）；`PluginPermissionViews` 显示 optional 列表但只读（`PluginPermissionViews.swift:31-42`）。
- 现有桥仅 `GET /extensions/capabilities`、`POST /extensions/capabilities/check`（`AutomationServer.swift:828-829`）；`/plugins` 摘要返回 `optionalPermissions` 但不含已授予。

### 3.2 设计契约

**扩展 `Features/UserScripts/ExtensionCapabilityCore.swift`（Foundation-only，仍单一矩阵）**：

```swift
struct OptionalState: Equatable, Sendable {
    var declared: [String]
    var granted: [String]       // 规范化后、按声明顺序
    var effective: [String]     // granted ∩ declared
    var ungranted: [String]     // declared - effective
    var stale: [String]         // 持久化里有、当前 optional 已移除
}
enum OptionalError: String, Equatable { case invalidInput = "invalid-input",
    optionalNotDeclared = "optional-not-declared",
    permissionUnsupported = "permission-unsupported",
    invalidOptionalPermission = "invalid-optional-permission" }
// assess(declared:hosts:optional:granted:) -> Assessment
// gate(declared:hosts:optional:granted:namespace:function:args:) -> GateResult
// optionalState(optional:[String], granted:[String]?) -> OptionalState
// grant(optional:[String], granted:[String]?, requested:[String])
//   -> Result<[String], OptionalError>（返回合并后的 canonical granted 列表）
// revoke(optional:[String], granted:[String]?, requested:[String]) -> [String]
// sanitizeGranted(_ raw:[String]?, optional:[String]) -> [String]
```

- **授予规则**：`optional_permissions` 按现有大小写/去重规范化；请求项必须非空、每一项在 optional 声明中（否则 `optional-not-declared`）；若项在 `matrix` 中 `supported == true` 才可授予（否则 `permission-unsupported`）；若项看起来是 host pattern（含 `://`、`<all_urls>`、`*` 等）返回 `invalid-optional-permission`；已被 required `permissions` 声明的项不需要授予（返回 `invalid-optional-permission`，提示非 optional）；一次可传 `permissions` 数组但原子校验，任一失败不改已授予集合。
- **运行时闸门**：`gate` 对 required 检查 `declaredIds ∪ effectiveGrantedIds`；若只命中 optional 但不在有效授予中 → 原 `permission-optional-not-granted`（文案不带具体未授予权限值以外的敏感内容）；若授予的权限在矩阵不支持 → `permission-unsupported`；legacy（`declared == nil`）保持 allow 且 assessment `legacyMode=true`；stale 授予（不在当前 optional）从 `effective` 排除，不能用于放行。
- **持久化**：`Plugin` 增 `var grantedOptionalPermissions: [String]?`；添加显式 `init(from:)`/`encode(to:)`（保留现有全部字段的容错解码；新字段 `decodeIfPresent`；缺键=nil；损坏值回退空并清理）。`PluginStore.update` / 安装器更新时用 `sanitizeGranted` 保留与当前 optional 交集；`remove` 无需额外清理（对象删除）；`setEnabled` 不清授予。
- **操作**：`PluginStore.grantOptional(_ id, permissions:) -> Result<[String], OptionalError>`、`revokeOptional(_ id, permissions:) -> [String]`，校验后写 `grantedOptionalPermissions` 并 `save()`、`onPluginsChanged?()`；运行时 gate 每次从 `AppState.live?.pluginStore.plugins` 取当前对象，所以授予/撤销对同一 background context 的**下一次** `chrome.*` RPC 立即生效；已在执行的 JS 不会被强行中断（明确边界）。

### 3.3 接口、UI 与接线

- **桥**：
  - `POST /extensions/optional-permissions` `{id, action:"grant"|"revoke", permission?:string, permissions?:[string]}` → `{ok, id, granted:[string], ungranted:[string], changed:bool}`；错误 `plugin-not-found`、`invalid-input`、`optional-not-declared`、`permission-unsupported`、`invalid-optional-permission`（带 `Error: ` 前缀）。
  - `GET /extensions/capabilities` 既有 matrix/assessments 增 `optionalGranted`（只读）；`POST /extensions/capabilities/check` 接受 `grantedPermissions?:[string]` 仅用于预演；`GET /plugins` 行增加 `optionalGranted`/`optionalUngranted`（保留旧字段）。
  - `ep(...)` 文档、`docs/BRIDGE.md`、`tests/check-routes.py` 同步。
- **UI**：`PluginPermissionViews` 的 Optional 区块每个权限显示风险级别、状态（`Granted` / `Not granted` / `Unsupported`）、`Grant`/`Revoke` 按钮；顶部说明“Optional permissions are never granted automatically and only take effect while granted”；不弹系统权限框；不可授予项禁用并标原因；`PluginPanel` 摘要显示 optional 已授予数。AX id：`plugin.optional.<pluginID>.<permission>.grant` / `.revoke` / `.status`；快照 `extensionoptionalpermissions`（固定 fixture：declared `tabs`、optional `storage` 已授予 / `alarms` 未授予 / `history` 不支持）。
- **不新增** `chrome.permissions.request/remove` JS API；扩展作者通过 manifest 声明，用户在扩展详情页显式授予/撤销（文档写明）。

### 3.4 验收、风险与回退

- **Harness**：`optionalState`（空/去重/大小写/stale）、`grant` 成功与每个错误码、原子失败不改 granted、`revoke` 幂等、`gate` 未授予/已授予/必选冲突/不支持/legacy/stale、`Plugin` 旧 JSON（无 `grantedOptionalPermissions`）解码与往返、`sanitizeGranted`。
- **定向 E2E `extension-optional-permissions`（≥14 checks）**：临时 `.msex` 插件声明 `permissions:["tabs"]`、`optional_permissions:["storage","alarms","history"]`；后台 RPC 调 `storage.get` 初始 `permission-optional-not-granted`；`POST /extensions/optional-permissions grant storage` 后同一 background context 再调成功；`revoke storage` 后再调被拒；`grant history` → `permission-unsupported`；`grant downloads`（未声明）→ `optional-not-declared`；`grant <all_urls>` → `invalid-optional-permission`；legacy 旧包（`permissions` 缺键）仍可 RPC 且 `legacyMode=true`；`GET /plugins` 显示 granted/ungranted；禁用再启用保留授予；`extensionoptionalpermissions` 快照 PNG；卸载清理。
- **回归**：`extension-capability`、`plugin-permissions`、`extension-options`、`extension-commands`、`extension-event-queue`。
- **风险/回退**：旧包无字段安全；插件更新需过滤已移除 optional；授权不改变 `hostPermissions` 范围；撤销只影响后续 RPC；可回退为隐藏 Grant/Revoke 按钮并清空授予文件字段，运行时仍按未授予拒绝；无同步/后端改动。

---

## 4. ② Agent A-08：技能包安全导入预检与原子替换（P1，M）

### 4.1 用户场景与现状依据

**用户场景**：用户从网上下载 `.skill`/`.zip` 技能包或给现有技能升级，当前会直接把临时目录解开并整包拷入技能目录；同名技能先被删除再复制，失败可能丢旧技能；压缩包可能有路径穿越/符号链接/超大文件/多个候选根目录，用户看不到契约警告，也没有可确认的预览。

**当前源码复核（2026-12-18）**：
- `SkillStore.importArchive(at:)`：`ditto -x -k` 解压到临时目录（`SkillStore.swift:461-495`），按 `mds.first` 猜单 md；目录形态在同名时先 `removeItem(at: target)` 再 `copyItem`（`SkillStore.swift:527-529`），失败丢旧技能；没有文件数/字节数/符号链接/路径穿越预检；仅在安装成功后 `snapshotFile` 新内容（`SkillStore.swift:548`），旧版本未保障完整备份。
- UI 导入与 URL 安装直接调用 `importArchive`（`AgentSkillsView.swift:375,393,424`）；桥 `POST /skills/import` 直接导入（`AutomationServer.swift:8255-8280`）。
- 已有可复用工具：`ArchiveKit.Entry.isLink` 与 `ArchiveKit.unsafeMemberPath`（`ArchiveKit.swift:10-20,298-330`）、`SkillContractCore`（A-06）、`SkillScanner`、`SkillHistoryStore.snapshotFile`（`SkillHistoryStore.swift:58-75`）。

### 4.2 设计契约

**新增 Foundation-only `Features/Agent/SkillPackageAuditCore.swift`（进 harness）**：

```swift
nonisolated enum SkillPackageAuditCore {
    static let maxFiles = 200
    static let maxFileBytes = 4 * 1024 * 1024
    static let maxTotalBytes = 16 * 1024 * 1024
    // 正文长度门槛复用 SkillContractCore.maxBodyCharacters（256_000）
    struct ArchiveEntry: Equatable { var path: String; var bytes: Int; var isDirectory: Bool; var isLink: Bool }
    struct FileRow: Equatable, Codable { var path: String; var bytes: Int }
    struct Preview: Equatable {
        var kind: String                 // zip | skill | directory | markdown
        var proposedName: String
        var description: String
        var files: [FileRow]
        var totalBytes: Int
        var blockers: [String]           // 稳定 code
        var warnings: [String]
        var contract: SkillContractCore.Report?
        var riskSummaries: [String]
        var existingSameName: Bool
        var requiresReplaceConfirmation: Bool
        var backupAvailable: Bool
        var bridgeJSON: [String: Any]
    }
    static func inspect(entries:[ArchiveEntry], kind:String, existingNames:Set<String>,
                        knownTools:Set<String>, conflictingTriggers:[String],
                        existingSkillText:String?) -> Preview
    static func validateRelativePath(_ path:String) -> String?
    static func safeSkillName(_ raw:String) -> String?
}
```

**预览规则（确定性）**：
1. 压缩包/目录条目先规范化路径：拒绝绝对路径、`.`/`..`、空路径、重复规范化路径、`__MACOSX` 外的隐藏元数据可跳过但记 warning、`isLink == true` 直接 `archive-link-rejected`；路径含 NUL/控制字符非法。
2. 候选根：根有 `SKILL.md` → 目录技能；唯一一个一级子目录有 `SKILL.md` → 该子目录为根（其余无关条目若在包根外则 `ambiguous-package`）；否则恰好一个 `.md` → 单文件技能；多 md/多个 SKILL.md → `ambiguous-package`；无 → `missing-skill-file`。
3. 限制：文件数 >200 → `too-many-files`；单文件 >4MB → `package-too-large`；总量 >16MB → `package-too-large`；块内只有一个根目录且所有 companion 路径在根下。
4. 名称：frontmatter `name`（若存在且非占位）或根目录名/文件名；由 `safeSkillName` 规范为 [A-Za-z0-9._-]、去掉前导点/路径分隔符、长度 ≤100；无效/冲突 → `invalid-skill-name`。
5. 契约：把候选 `SKILL.md`/md 文本交给 `SkillContractCore.assess`（`knownTools` 用工具目录单一来源；兼容旧技能无 frontmatter）；`SkillScanner.findings` 生成 `riskSummaries`。`blockers` 来自结构（路径/链接/大小/缺文件/名称/`missing-name`/`empty-body`）；`warnings` 来自 `SkillContractCore` 的 warning/info 与风险摘要；预览永远无写盘。
6. `existingSameName` 查 `SkillStore.shared.skills`；`backupAvailable` 检查 `StorageRoot/skill-backups/imports/<safeName>/` 是否有最近备份。

### 4.3 解读/原子安装/UI 与桥

- **Service `SkillPackageImportService`**：
  - `preview(path:)`：读取目录树或 zip 清单（`ArchiveKit.listZip`/`ArchiveKit.list`，`Entry.isLink`、`unsafeMemberPath`；对目录用枚举并检测 symlink），构建候选文本（zip 只读候选 SKILL.md 文本，不落盘）→ 调用 `SkillPackageAuditCore.inspect`。超过上限可在读前拒绝。
  - `install(path:, confirmReplace:, allowWarnings:)`：重新做一次 preview（防 TOCTOU）；有 blockers → 返回 `blockers` 首码；`existingSameName && !confirmReplace` → `skill-exists`；存在 warnings 且 `!allowWarnings` → `warnings-require-confirmation`（返回 warnings 供 UI 确认，不写盘）。
  - 安全落盘：在 `SkillStore.directory` 下建 staging `.<name>.import-<uuid>`；zip 解压后用 `ArchiveKit.removeEscapingLinks`/目录遍历校验（staging 必须只含预期根文件且无符号链接、无越界）；验证 staging 的 SKILL.md/companion 列表与 preview 一致；若同名旧技能存在：把**完整旧技能目录/单 md**复制到 `StorageRoot/skill-backups/imports/<safeName>/<timestamp>/`（含 companion；写前校验/保留最近 1 份），并用 `SkillHistoryStore.snapshotFile` 给旧 `SKILL.md` 写版本；将旧目标移开/移入回收路径，把 staging 原子 `moveItem` 到目标；任一步失败恢复旧目标并清 staging，返回 `install-failed/backup-failed`；成功后 `SkillStore.reload()`，`snapshotFile` 新内容，清理 staging，返回 `{ok, skill, replaced, backupPath, warnings}`。
  - `restoreLastImportBackup(name:)`：校验 `<safeName>` 最新备份的路径安全、读取 manifest（记录原 kind/name/files/hash），将当前技能备份到新时间戳（或移开），恢复旧完整包，`reload()`；不存在/损坏返回 `backup-not-found`/`backup-invalid`。
- **桥**：`POST /skills/import/preview {path}`（只读，返回 preview bridgeJSON；不存在/坏包/坏路径仍返回稳定 code + `Error:`）；`POST /skills/import {path, confirmReplace?:bool=false, allowWarnings?:bool=false}`（返回 `{ok, skill, replaced, backupPath, warnings}`；旧默认直接覆盖行为改为显式确认，`BRIDGE.md` 注明）；`POST /skills/import/restore-last {name}`；`ep(...)` 文档；既有 `/skills/export` 不变。URL `installFromURL` 下载到临时文件后走同一 preview/install 流程，更新检查同样先预检；已有 `skills/versions` 路由保留。
- **UI**：`AgentSkillsView` 本地导入/URL 安装/检查更新都打开 `SkillImportPreviewSheet`：显示文件名/类型/候选名/大小/文件列表摘要；契约诊断按 error/warning/info 分组；风险摘要；同名替换提示和备份说明；`Replace existing` 复选框（同名时必选）、`Install Anyway` 按钮（有 blockers 禁用；有 warning 需勾选确认）；成功后显示备份信息/恢复按钮。AX id：`skill.import.preview`、`skill.import.confirm`、`skill.import.replace`、`skill.import.result`；快照 `skillimportpreview`（固定预览：baseline 合法、带 warning、同名替换、缺失 companion）。
- **错误码**：`not-found`、`unsupported-package`、`missing-skill-file`、`ambiguous-package`、`unsafe-package-path`、`archive-link-rejected`、`too-many-files`、`package-too-large`、`invalid-skill-name`、`skill-exists`、`warnings-require-confirmation`、`install-failed`、`backup-failed`、`backup-not-found`、`backup-invalid`、`restore-failed`。

### 4.4 验收、风险与回退

- **Harness**：路径规则（绝对/`..`/`.`/重复/隐藏/带控制字符）、link 拒绝、单根/多根/多 md、大小与文件数边界、名称规范化与非法名、`SkillContractCore` 集成（error 阻断/warning 确认）、`legacy` 无 frontmatter 兼容、备份路径/恢复清单、往返 .skill 导出仍可预览。
- **定向 E2E `skill-import-preflight`（≥14 checks）**：构造临时 `.skill` zip（Python zipfile 写正常目录技能 + companion、写 `../evil.md`、写 symlink 条目、写多个 md、写 fake 超大条目声明?）→ preview 不写技能目录（目录 hash 不变），对应 code；正常包 preview 成功并显示文件名/大小/诊断；`POST /skills/import` 无 confirm 同名返回 `skill-exists` 且旧字节不变；`confirmReplace=true` 安装新包、旧目录完整备份存在、`restore-last` 恢复旧技能且 companion 完整；有 warning 包未 `allowWarnings` 时 `warnings-require-confirmation`，确认后安装；`SkillHistoryStore` 有旧/新版本；`skillimportpreview` 快照；清理临时技能与备份（按测试名清理）。
- **回归**：`skill-history`、`skill-contract`、`sync-skills`、`agent-eval` 相关技能用例按改动面只跑对应（例如 E 编号由实现时核对）、`agent-skills` 若存在。
- **风险/回退**：正常大参考文件超 4MB 被拒 → 4MB/16MB 是保护阈值并在错误文案给出上限；目录导入同样预检避免绕过；导入不执行脚本；回退保留旧 `importArchive` 路径（若需紧急关闭预览 UI）但保留原子备份/校验核心；不改 frontmatter 解析规则与 seed 示例。

---

## 5. ③ 融合 F-08：Studio 本地执行回执历史与复核（S–M）

### 5.1 用户场景与现状依据

**用户场景**：用户在 Studio 里执行过一次本地 `fill/select/click` 或看到 `plan-stale/page-changed/target-disabled` 被阻断，关掉 Sheet/重启应用后无法回顾刚才执行了什么、哪一步成功/失败、是否后置条件失败；`PageActionLedger` 只有内存 100 条且不是面向 Studio 的回执。

**当前源码复核（2026-12-18）**：
- `DPPStudioExecutionService.pending` 与票据只存在内存（`DPPStudioExecutionService.swift:22-27`）；`execute` 返回 `Receipt` 后未落盘（`:189-367`）；`bridgeExecute` 直接返回 JSON（`:404-409`）。
- `DPPStudioExecutionCore.Receipt` 含 `pageURL`（可能带 query）、步骤 `selector`/`status`/`code`，无值；`bridgeJSON` 已标注 `platformVerified:false`（`DPPStudioExecutionCore.swift:113-140`）。
- `DPPStudioSheet` 只把最近 `executionReceipt` 放在 `@State` 中显示一行（`DPPStudioSheet.swift:48,229-233,874`）；`PageActionLedger` 是内存环形 100 条（`PageActionLedger.swift:1-30`），不包含 ticket/planHash/后置条件完整审计。

### 5.2 设计契约

**新增 Foundation-only `Features/Agent/PageProtocol/DPPStudioReceiptHistoryCore.swift`（进 harness）**：

```swift
nonisolated enum DPPStudioReceiptHistoryCore {
    static let maxEntries = 50
    struct StoredStep: Codable, Equatable {
        var index: Int; var op: String; var selector: String
        var status: String; var code: String?
    }
    struct StoredReceipt: Codable, Equatable, Identifiable {
        var id: UUID
        var actionName: String
        var host: String
        var pagePath: String          // 仅 scheme://host/path（去除 userinfo/query/fragment）
        var planHash: String
        var ticketID: UUID?
        var startedAt: Date
        var finishedAt: Date
        var ok: Bool
        var code: String?
        var postcondition: String
        var steps: [StoredStep]       // 不含 value；selector 截断 200 字符
        var stepCount: Int
        var okSteps: Int
        var failedSteps: Int
    }
    static func sanitizedURL(_ raw: String) -> String
    static func stored(from receipt: DPPStudioExecutionCore.Receipt) -> StoredReceipt
    static func append(_ item: StoredReceipt, to list: [StoredReceipt]) -> [StoredReceipt]
    static func bridgeJSON(_ item: StoredReceipt) -> [String: Any]
    static func encode(_ items: [StoredReceipt]) -> Data?      // 手写 decodeIfPresent
    static func decode(_ data: Data) -> [StoredReceipt]?
}
```

- **记录边界**：仅在 `execute(ticketID:)` 找到 `pending[ticketID]`（已知票据）之后，所有返回路径（票据过期/不匹配、plan-stale、page-changed、目标失败、执行失败/阻断、后置条件失败、成功、取消/超时）都生成 `StoredReceipt` 并写入；`ticket-missing`（未知 ticketID）**不写历史**（防伪造/刷盘）。写入发生在 `execute` 返回前，不阻塞页面执行；记录失败不影响执行回执返回。
- **敏感值**：绝不包含 fill/select 的 value；`pageURL` 经 `URLComponents` 去除 userinfo/query/fragment，仅保留 scheme/host/path 并截断 200 字符；selector 截断 200 字符；不存页面文本、Cookie、表单值。
- **上限/顺序**：最多 50 条，最新在前；相同 `planHash/ticketID` 再次执行（新票据）是独立记录；`clear` 清空内存与文件。
- **存储**：`StorageRoot/dpp/studio-receipts.json`（本地、不进同步）；写入 `.bak` 后原子写；读取失败/损坏回退空列表并在 store 暴露 `loadWarning`（不崩溃、不自动覆盖原文件除非下次写入）。
- **Store**：`DPPStudioReceiptHistoryStore` @MainActor `ObservableObject`，`@Published private(set) var receipts: [StoredReceipt]`；`record(_ receipt:)`、`reload()`、`clear()`；`DPPStudioExecutionService.execute` 通过该 store 记录；`bridgeExecute` 响应的 `receipt` 增加 `id`（新生成的 `StoredReceipt.id`）与 `stored: true`，保持旧字段不变。

### 5.3 接口、UI 与接线

- **桥**：`GET /dpp/studio/executions?limit?=20`（只读，返回 `{ok, count, total, receipts:[StoredReceipt JSON]}`，不含值/整 URL query）；`POST /dpp/studio/executions/clear`（清空本机历史，返回 `{ok, cleared}`，需 `confirm:true` 或自动化模式；用于 E2E 清理）；`POST /dpp/studio/action-execute` 响应保留旧字段并加 `receiptID`/`stored`；`ep(...)` 文档 + `BRIDGE.md` 同步。
- **UI**：`DPPStudioSheet` 本地执行区域显示最近一次回执 + `Execution History…` 按钮；`DPPStudioReceiptHistorySheet` 展示历史列表（时间、action、host、ok/code、postcondition、步骤 ok/total；最新 50），选中行显示步骤状态（不含值），顶部 `Copy Summary`（只能复制脱敏摘要）与 `Clear History…`（二次确认）；空态显示“No local Studio runs recorded”。AX id：`dppstudio.history.open`、`dppstudio.history.row.<id>`、`dppstudio.history.clear`、`dppstudio.history.detail`。快照 `dppstudioreceipts`（固定 fixture 含成功、阻断、后置条件失败三态）。
- **可发现性**：`DPPStudioExecutionSheet` 成功后保留“No values are stored; history keeps action/result only”说明；不新增 Agent 工具/动作。

### 5.4 验收、风险与回退

- **Harness**：`sanitizedURL` 去 query/userinfo/长截断、`stored(from:)` 不包含 fill/select 值、selector 截断、步骤计数、50 上限与顺序、编解码（旧/缺可选字段）、`append` 幂等性按 id、桥 JSON 不含原始 URL query。
- **定向 E2E `dpp-studio-receipt-history`（≥12 checks）**：复用假站点 Studio fixture 执行 local `fill/select/click`（含唯一哨兵值 `SECRET-...`）→ `GET/executions` 有记录、`ok=true`、步骤状态、无哨兵值、URL 无 query；制造 plan-stale / target-disabled / ticket 复用等阻断 → 记录 `ok=false` 与 code；未知 ticketID → `/executions` 不增加；清空后列表与文件为空；写入损坏 JSON 后重启/加载回退空且有 warning（可用桥/测试辅助触发 reload）；`dppstudioreceipts` 快照 PNG；清理历史与 fixture。
- **回归**：`dpp-studio-execution`、`dpp-studio-trial`、`dpp-studio-preview`、`dpp-forms`/`dpp-e2e` 中相关只读路径。
- **风险/回退**：selector 可能含页面属性字符串→截断、不存值；历史不能作为“成功执行”的独立证明（保留 `platformVerified:false`）；磁盘损坏不阻塞 Studio 打开；可回退删除历史 UI/文件，不影响 F-07 票据与执行边界；无 DPP 协议/适配器变更。

---

## 6. ④ 自动化 W-09：待跑队列可见、可取消、满队列显式拒绝（P1，M）

### 6.1 用户场景与现状依据

**用户场景**：后台并发已满时新回合进入等待队列（`jobs.residentQueue`），但用户看不到队列、无法取消排队的回合；队列达到 50 条时新回合会把最旧条目静默挤出（可能丢失一段委托）；用户也不能分辨 pending 与正在运行/被其他实例 claim 的条目。

**当前源码复核（2026-12-18）**：
- `ResidentQueueStore` 是 `final class`（非 ObservableObject），`entries` 不是 `@Published`（`ResidentQueueStore.swift:10-29`）；`enqueue` 在超过 `cap=50` 时 `entries.removeFirst(...)` 静默丢最旧（`:32-43`）；`remove(_:)` 直接清条目与 claim（`:47-52`）；没有 UI 队列视图。
- `BackgroundAgentRunner.run` 总是 `enqueue` 后 `waitForSlot()` 才移除队伍并启动（`BackgroundAgentRunner.swift:151-157`）；`JobsPanel` 只展示 `JobStore`、`ResidentJobStore` specs、unknown recovery、DPP dead letters（`JobsPanel.swift:100-175`），不展示 `ResidentQueueStore.entries`。
- `ResidentQueueStore.statusRows()` 已包含 `state/position/ownerPID/claimToken` 等且无 prompt（`:195-227`）；`GET /resident/status` 已嵌入 `queue`（`ResidentJobCoordinator.swift:273-280`、`AutomationServer.swift:454`），但缺 `GET /resident/queue`/取消路由；W-04 claim 状态机已有（`ResidentQueueTakeoverCore.swift`）。

### 6.2 设计契约

**新增/扩展 Foundation-only `Features/Jobs/ResidentQueueControlCore.swift`（或扩展 `ResidentQueueTakeoverCore.swift`，进 harness）**：

```swift
nonisolated enum ResidentQueueControlCore {
    static let cap = 50
    enum CancelDecision: Equatable {
        case allowed(clearStaleClaim: Bool)
        case denied(code: String)           // entry-running | claim-active | entry-not-found
    }
    static func canEnqueue(currentCount: Int) -> Bool          // < cap; 满返回 queue-full
    static func cancelDecision(claim: ResidentQueueTakeoverCore.Claim?,
                               now: Date, bootID: String,
                               timeout: TimeInterval = ResidentQueueTakeoverCore.defaultTimeout) -> CancelDecision
    static func clearPlan(entries: [ResidentQueueStore.Entry], claims: [UUID: Claim], ...) -> (removable: [UUID], skipped: [String: String])
}
```

- **入队**：容量 50；满时 `ResidentQueueStore.enqueue` 返回 `Result<UUID, EnqueueError>.failure(.queueFull)`（不再 `removeFirst`）；`BackgroundAgentRunner.run` 在 `waitForSlot` 前检查失败，返回 `Outcome(ok:false, error:"queue-full", jobID:nil)`，不创建 JobStore/job；`enqueue` 内部保留 `entries` 顺序（priority 小优先仍由 `ordered()` 排）。
- **取消规则（真值表）**：

| claim/状态 | 取消/清空结果 |
|---|---|
| 无 claim（queued） | 允许，移条目、清 claim（若有） |
| claim 存在且 `state == .running` | 拒绝 `entry-running`（运行中只能走作业自己的取消/控制） |
| claim `state == .claimed` 且同 boot 且未过期 | 拒绝 `claim-active`（另一个活跃 owner 持有） |
| claim `state == .claimed`/`.queued` 已过期或 boot 不同 | 允许，清 stale claim + 移条目 |
| claim 损坏/不可解码 | 若 mtime 超过 timeout 才允许清理；否则拒绝 `claim-active`（保守） |
| 条目不存在 | `entry-not-found` |

- **Store**：`ResidentQueueStore: ObservableObject`，`@Published private(set) var entries: [Entry]`；`enqueue` 返回 `Result`；新增 `cancel(id:ownerPID:bootID:now:) -> Result<Void, CancelError>`、`clearCancellable(...) -> (removed:Int, skippedRunning:Int, skippedActive:Int)`；保留内部 `remove(_:)` 供 runner 自己移除刚拿槽位的条目（不误删运行中条目），但 `complete`/`releaseClaim`/claim 变更都 `objectWillChange.send()` 或由 entry 更新触发刷新；`statusRows()` 继续不返回 prompt。
- **桥**：
  - `GET /resident/queue` → `{ok, count, cap, items: statusRows}`（只读；与 `/resident/status.queue` 同源，不泄 prompt）。
  - `POST /resident/queue/cancel` `{id, ownerPID?, bootID?}` → 成功 `{ok:true, id, state:"cancelled", claimCleared:bool}`；失败 `{ok:false, code:"entry-not-found"|"entry-running"|"claim-active"|"invalid-input", error:"Error: …"}`。
  - `POST /resident/queue/clear` → `{ok, removed, skippedRun, skippedActive}`，只清可取消条目；既有 DEBUG `POST /resident/queue/debug` 保留测试用 `clear`/状态注入语义（仅自动化/调试），文档标注；`POST /resident/queue/simulate` 批量入队若超 cap 返回 `queue-full` 并保持前 50 条不变。
  - `ep(...)` + `BRIDGE.md` + `tests/check-routes.py` 同步。
- **UI**：`JobsPanel` 增加 `Waiting Queue` 区块（`@ObservedObject queueStore = ResidentQueueStore.shared`）：显示 `count/cap`、最多 5 行（position、title、taskName、origin、priority、enqueued 相对时间、state chip，`claimed/running` 显示 owner 状态但不显示 prompt），每行 `Cancel` 按钮仅可取消时可点（否则禁用并带 `accessibilityHint` 说明），顶部 `Clear queued`；空态不占空间；AX id：`jobs.queue.section`、`jobs.queue.row.<id>`、`jobs.queue.cancel.<id>`、`jobs.queue.clear`。快照 `residentqueue`（fixture 覆盖 queued、stale claimed、running 三态，取消按钮禁用态可见）。
- **清理**：`removeCompetitor...` no; queue cleanup just original.

### 6.3 验收、风险与回退

- **Harness**：`canEnqueue` 0/49/50/51；取消真值表（无 claim、过期、boot 变化、active claimed、running、损坏、不存在）；`clearPlan` 区分 counts；`enqueue` 结果类型；`statusRows` 无 prompt 字段；旧队列数组解码保持。
- **定向 E2E `resident-queue-control`（≥14 checks）**：`/resident/queue/simulate` 入队 2 条 → `GET /resident/queue` 顺序/字段且无 prompt 哨兵值；`cancel` queued 成功、状态移除；`debug writeclaim claimed 未过期` → `cancel` 拒绝 `claim-active` 且条目保留；`writeclaim claimed ageSeconds=120` → `cancel` 成功并清 claim；`markRunning` → `cancel` 拒绝 `entry-running`，`clear` 跳过运行中并保留；填满 50 条（批量 simulate）→ 第 51 条返回 `queue-full` 且最旧仍在、count=50；`residentqueue` 快照 PNG；清理队列（debug clear）并核对文件。
- **回归**：`resident-queue`、`resident-queue-takeover`、`resident`、`resident-unknown-recovery`、`task-triggers`。
- **风险/回退**：从“静默挤掉旧项”改为拒绝是行为变化，错误会显式返回给后台触发者/通知；运行中取消不杀进程（明确边界）；claim 文件修改与 UI publish 的时序用 Core 真值表 + E2E；可回退 UI 隐藏/恢复旧入队语义，但保留状态查询；不新增数据库/进程。

---

## 7. ⑤ VideoPro V-09：渠道交付包完整性校验（P1，M）

### 7.1 用户场景与现状依据

**用户场景**：V-07/V-08 导出的渠道包已带 manifest（画幅、封面、字幕/章节 sidecar 与哈希），但用户把包拷贝、上传或隔天再打开时，文件可能缺失、被替换、被误改；现有代码没有“验证这份交付包是否完整、哪一项坏了”的入口，只能重新导出或人工比对。

**当前源码复核（2026-12-18）**：
- `VideoChannelExportCore.Manifest` / `ManifestRecord` / `CoverFile` / `SidecarRecord` 已记录路径、字节数、SHA-256、status（`VideoChannelExportCore.swift:95-180`）；`decode` 在 `:415-465`；`manifestStatus` 在 `:397-413`；服务写完 manifest 后直接返回路径（`VideoChannelExportService.swift:320-338`），没有 verify 命令。
- `VideoProCommands` 的 `channelExport` 外无交付包校验动作（`VideoProCommands.swift:459` 附近）；`VideoChannelExportSheet` 只有导出表单/结果（`VideoChannelExportSheet.swift`）。
- 已有 `sha256File` 流式实现（`VideoChannelExportService.swift:401`）可复用思路，但 V-09 应在独立 `Service` 内实现可取消的流式校验，不依赖打开工程；不修改导出/时间线/素材。

### 7.2 设计契约

**新增 Foundation-only `Features/VideoPro/VideoDeliveryVerifyCore.swift`（进 harness）**：

```swift
nonisolated enum VideoDeliveryVerifyCore {
    struct FileFact: Equatable { var exists: Bool; var bytes: Int64; var isSymlink: Bool; var sha256: String? }
    struct Issue: Equatable, Codable { var code: String; var severity: String; var path: String?; var message: String }
    struct Report: Equatable {
        var ok: Bool; var schema: String?; var deep: Bool
        var checkedFiles: Int; var missingCount: Int; var sizeMismatchCount: Int
        var hashMismatchCount: Int; var unsafePathCount: Int; var statusIssueCount: Int
        var issues: [Issue]; var summary: String
        var bridgeJSON: [String: Any]
    }
    static let supportedSchema = "video-channel-export/1"
    static func safeRelativePath(_ raw: String) -> Bool   // 非空、非绝对、无 ..、反斜杠拒绝
    static func verify(manifest: VideoChannelExportCore.Manifest, files: [String: FileFact],
                       deep: Bool) -> Report
}
```

**校验真值表**：

| 条件 | issue code | severity | 计入 |
|---|---|---|---|
| manifest schema ≠ `video-channel-export/1` | `manifest-schema-unsupported` | error | statusIssue |
| `manifest.status != "done"` | `manifest-not-done` | error | statusIssue |
| `records.isEmpty` | `manifest-empty` | error | statusIssue |
| channel status ≠ `done` | `record-not-done` | error | statusIssue |
| `record.file` / cover path / sidecar file 非法或逃逸/符号链接 | `unsafe-path` | error | unsafePath |
| done 的 channel/cover/sidecar 文件不存在 | `missing-file` | error | missing |
| `byteCount` 与磁盘不一致 | `size-mismatch` | error | sizeMismatch |
| `deep && sha256` 与磁盘不一致 | `hash-mismatch` | error | hashMismatch |
| done 记录缺少 sha256/byteCount 或格式非 hex | `missing-digest` | error | statusIssue |
| sidecar status `skipped` 且有 `errorCode` | 无 issue（info 可选） | info | — |
| sidecar status `failed`/`cancelled`/`pending` | `sidecar-not-done` | error | statusIssue |
| `projectChangedDuringRun == true` | `project-changed-during-run` | warning | —（`ok` 仍可 true? 设计：仅 warning；但如用户要严格可显示） |
| sidecars = nil（旧 manifest） | 不报错（兼容 V-07） | — | — |

`ok = error 数为 0`；`summary` 例如 `"ok · 42/42 files verified"` 或 `"3 problems · 2 missing · 1 mismatch"`。路径安全：所有 manifest 引用的路径均须 `safeRelativePath`；Service 在读取前用 `resolvingSymlinksInPath`/逐级检查组件拒绝 symlink 或逃逸。

### 7.3 服务、桥、UI 与快照

- **Service `VideoDeliveryVerifyService`**：
  - `verify(directory:, deep:) async -> [String: Any]`：解析并标准化目录；要求目录存在且直接包含 `manifest.json`（否则 `not-found`/`manifest-not-found`）；读取/解码失败 `manifest-invalid`；读取 manifest 前后的规则；文件信息通过 `FileManager` 取 `.isRegularFileKey/.fileSizeKey/.isSymbolicLinkKey`；`deep` 时用 `FileHandle` 1MB 分块流式 SHA-256（`SHA256` incremental via `CryptoKit` `SHA256()` update）并在循环中检查 `Task.isCancelled`，取消返回 `{ok:false, code:"cancelled", error:"Error: cancelled"}`；全程只读，不写文件/不修复/不创建临时文件。
  - **不遍历整个目录做 orphan 检测**（避免把用户附加文件误报），只验证 manifest 引用文件；可额外统计 `unreferencedFiles` 但不作为错误。
- **桥**：`POST /video/channel-export/verify {directory, deep?:bool=true}` → `{ok, directory, manifestPath?, schema?, deep, checkedFiles, counts..., issues, summary}` 或错误码 `not-found`/`manifest-not-found`/`manifest-invalid`/`cancelled`；`ep(...)` + `BRIDGE.md` + 无需改 `editVideoPro` 的 action 列表（保持工具夹具不变）；可选在 `VideoChannelExportSheet` 加按钮；如后续要在 `editVideoPro` 暴露，仅扩展 action 参数并同步 `video-pro-actions.py`，本版先桥+UI。
- **UI**：`VideoChannelExportVerifySheet`：目录路径字段 + “Choose Folder…”（`NSOpenPanel` 仅目录）+ “Verify SHA-256” 勾选（默认开）+ Verify/Cancel 按钮；结果区显示 ok/issue 计数、逐条 issue（code、path、message），长任务可取消；入口在 `VideoChannelExportSheet` 的“Verify Existing Pack…”按钮与 VideoPro 菜单；不显示视频内容/素材路径之外敏感信息。AX id：`video.channelVerify.sheet`、`video.channelVerify.directory`、`video.channelVerify.deep`、`video.channelVerify.run`、`video.channelVerify.result`。快照 `videochannelverify`（固定 fixture 展示通过 + 缺失 + 哈希不一致三类）。
- **错误码**：`invalid-input`、`not-found`、`manifest-not-found`、`manifest-invalid`、`manifest-schema-unsupported`、`manifest-not-done`、`manifest-empty`、`record-not-done`、`sidecar-not-done`、`unsafe-path`、`missing-file`、`size-mismatch`、`hash-mismatch`、`missing-digest`、`cancelled`。

### 7.4 验收、风险与回退

- **Harness**：每个 issue 真值表（schema/status/empty/record/sidecar/unsafe/missing/size/hash/missing digest/warning）；`deep=false` 跳过 hash；旧 manifest 无 sidecars；`safeRelativePath`（绝对、`..`、反斜杠、空、URL 编码）；`ok` 只在零 error 时为真；报告 JSON 无正文。
- **定向 E2E `video-delivery-verify`（≥14 checks，真实 2s 素材 + sidecars 导出）**：生成 channelExport 包（含字幕/章节）→ verify 通过、`checkedFiles` 与 manifest 数量一致；篡改 channel mp4 同字节（flip 一字节）→ `hash-mismatch`；删除 cover → `missing-file`；改坏 sidecar → hash mismatch；manifest 路径改 `../escape` → `unsafe-path`；把 manifest.status 改为 failed → `manifest-not-done`；`deep:false` 对同字节篡改不报 hash 但保留 missing；不存在目录/无 manifest/坏 JSON → 稳定错误码；验证前后整包树哈希不变；`videochannelverify` 快照 PNG；清理工作目录。
- **回归**：`video-channel-export`、`video-delivery-sidecars`、`video-parity`、`video-export-diagnosis`。
- **风险/回退**：大文件深校验耗时 → 流式分块 + 取消 + 进度/忙碌指示；旧 manifest 兼容；软链接/路径穿越不跟随；校验不自动修复，避免二次破坏；可回退移除 UI/桥入口，导出路径不变。

---

## 8. ⑥ ImagePro I-08：`.desimage` 原子保存、备份与恢复（P1，M）

### 8.1 用户场景与现状依据

**用户场景**：用户在 ImagePro 编辑多层工程，按 ⌘S/保存工程时当前实现直接在目标目录上 `createDirectory` 并逐个覆盖 `manifest.json`、`layers/*.png`、`masks/*.png`；写入中途失败/崩溃会把原工程改坏，删除的旧图层文件仍残留，保存后无法回到上一版；工程损坏时 `openProject` 只提示错误，无法从备份恢复。

**当前源码复核（2026-12-18）**：
- `ImageEditorSession.saveProject(to:)` 调 `writeProjectPackage(to:)`（`ImageEditorSession.swift:584-589`）；`writeProjectPackage` 直接对 `url` 创建 `layers/`、`masks/` 并覆盖 manifest/PNG，无临时目录、无 `.bak`、无回读校验（`ImageEditorSession.swift:650-732`）。
- `openProject(from:)` 读取 manifest + layers/masks，失败只 flash 返回（`ImageEditorSession.swift:592-646`）；`ImageProjectAuditService.audit`（`ImageProjectAuditService.swift:20-95`）只读现有目录，不检查备份；`ImageProjectAuditCore` 已有审计码与 50MB/500MB 限制（`ImageProjectAuditCore.swift`）。
- `ImageEditorCommands` 的 `project` op 支持 `save|open|audit|collect`（`ImageEditorCommands.swift:138-160`），无 `recover`。

### 8.2 设计契约

**新增 Foundation-only `Features/ImagePro/ImageProjectSaveCore.swift`（进 harness）**：

```swift
nonisolated enum ImageProjectSaveCore {
    static let backupSuffix = ".bak"
    static let corruptSuffix = ".corrupt"

    struct ExpectedSet: Equatable { var manifest: Bool; var layers: Set<String>; var masks: Set<String> }
    enum RecoveryAction: Equatable { case clean, restoreBackupAvailable, unrecoverable }
    struct RecoveryState: Equatable {
        var targetValid: Bool; var backupValid: Bool
        var action: RecoveryAction; var orphanTemps: [String]
    }
    static func expectedSet(for manifest: ImageEditorProjectManifest) -> ExpectedSet
    static func missingFiles(expected: ExpectedSet, present: Set<String>) -> [String]
    static func extraFiles(expected: ExpectedSet, present: Set<String>) -> [String]
    static func backupURL(for target: URL) -> URL                    // <target>.bak
    static func tempURL(for target: URL, id: UUID = UUID()) -> URL   // .<name>.tmp-<uuid>
    static func recoveryState(targetValid: Bool, backupValid: Bool, tempNames: [String]) -> RecoveryState
    static func validateManifest(_ manifest: ImageEditorProjectManifest) -> String?  // nil=valid；复用现有校验+图层/文件约束
}
```

- **保存流程（`ImageProjectPackageService`/抽取 `writeProjectPackage`）**：
  1. 捕获当前文档的 `manifest`（沿用现有全部字段：版本/画布/crop/workingSpace/bitDepth/sourceProfileName/activeLayerID/layers/groups/source/psdAdjustment 等）与 `layers`/`masks` CGImage 快照；拒绝目标路径为符号链接或目标父目录不存在/不可写（`invalid-input`/`target-symlink`）。
  2. 在目标同父目录创建全新临时包 `.<name>.tmp-<uuid>`，写 `manifest.json`（pretty/sorted）与所有需保存的 `layers/<uuid>.png`、`masks/<uuid>.png`；**写前清空临时目录**，只写新工程需要的文件；任何写失败 → 删除临时目录，返回 `save-failed`，目标原样不动。
  3. **独立回读校验**：重新 `decode` 临时 manifest、`validationError()`/`validateManifest` 通过；`expectedSet` 与临时目录实际文件集合一致（无缺失/多余）；每个 layer/mask PNG 用 `ImageTransforms.load` 读出非空且宽度/高度 >0（可加文件大小>0）；校验失败 → 删除临时目录、返回 `verification-failed`。
  4. **替换**：若目标存在且是合法目录：先将旧 `<target>.bak`（如存在）移除（只在临时包已验证后）；将目标 `moveItem` 到 `<target>.bak`；将临时包 `moveItem` 到目标；若第二步失败 → 将 `.bak` 移回目标并清理临时包，返回 `swap-failed`（旧目标保持）；成功后保留 `.bak`（最近一版完整旧工程），返回 `SaveResult { ok:true, path, backupPath, verified:true, fileCount, bytes }`。若目标不存在 → 临时包直接 `moveItem` 到目标。
  5. `ImageEditorSession.saveProject(to:)` 只在成功后设置 `projectURL`/`markSaved`/清 draft/flash；失败保留旧状态；桥 `editImage {action:"project", op:"save"}` 返回原有 `{ok,path}` 并加 `verified/backupPath/fileCount`。`saveProject` 公共签名保持 Bool（或内部返回结果，调用方更新）。
- **恢复流程**：新增 `recover(path:, confirm:)`（服务）：
  - 校验目标当前状态（`loadManifest` + `expectedSet` 文件存在 + `ImageTransforms.load` 可解）；校验 `.bak` 同标准；若目标有效 → `ok:true, recovered:false, state:"clean"`（不清备份）。
  - 若目标缺失/损坏且 `.bak` 有效：`confirm != true` → `confirm-required`（不写盘）；`confirm=true` → 将存在但损坏的目标移动到 `<target>.corrupt-<uuid>`（保留，不删除），把 `.bak` `moveItem` 到目标并重新校验；成功返回 `{ok:true, recovered:true, backupUsed:true, corruptPath?}`；备份无效/不存在 → `recovery-unavailable`/`backup-invalid`，不修改任何文件。不会自动决定使用备份（需用户/桥显式 confirm）。
  - 新增 `POST /image/project/recover {path, confirm?:bool}` 和 `editImage project op=recover`；`POST /image/project/audit` 同响应增可选 `backupAvailable/backupValid`?（不破坏旧字段；audit 只读可读取 `.bak` 检查或保持独立）。`ImageProjectAuditSheet`/Project Health 增加“Backup”行（存在/大小/有效）与 `Restore Backup…` 按钮（确认框）；打开损坏工程失败时若发现有效 backup，提示到 Project Health 恢复。
  - **错误码**：`invalid-input`、`project-not-found`、`target-symlink`、`save-failed`、`verification-failed`、`backup-failed`、`swap-failed`、`confirm-required`、`recovery-unavailable`、`backup-invalid`、`recover-failed`、`corrupt-backup-failed`。

### 8.3 验收、风险与回退

- **Harness**：`expectedSet`（调整层无 bitmap、mask、crop/bitDepth 保持）、缺失/多余文件检测、`recoveryState` 真值表（target/backup 有效无效 × temp 残留）、`validateManifest`、备份/临时/损坏路径生成（无路径穿越、无同名覆盖）、旧工程 manifest 解码不变。
- **定向 E2E `image-project-save`（≥16 checks）**：新建含多层/蒙版/crop 工程 → 保存成功、目标可打开、无临时目录残留；加一层/改 crop/删一层再保存 → `.bak` 精确等于旧工程树（哈希对比）、新目标只有新层且无已删层的陈旧 PNG、重开正常；目标损坏（删 manifest/改 PNG 字节）→ audit/检查显示损坏、`recover` 无 confirm 返回 `confirm-required`、confirm 后旧备份恢复到目标且损坏目标保存在 `.corrupt-*`；模拟中断态（目标缺失 + 有效 `.bak` + 残留临时目录）→ `recover` 成功且不触碰其它文件；父目录只读/不可写 → save 失败且旧目标字节树哈希不变；符号链接目标拒绝；`imageprojectsave` 快照 PNG；清理临时目录/工程。
- **回归**：`image-project-collect`、`image-object-preservation`、`image-crop`、`image-export-integrity`、`imagepro-e2e` 相关保存/打开；`tests/targeted.json` 旧 `image-*` 区域。
- **风险/回退**：备份占空间（每工程保留最近 1 份 `.bak`；错误文案/文档说明）；跨卷/重命名失败回滚不丢旧包；只对保存引入临时目录，不改变工程格式/旧文件读取；不自动删 `.corrupt`/`.bak`；可回退为直接写目标（保留旧备份文件），但默认不这样做。

---

## 9. ⑦ 办公 O-10：PDF 打开前只读兼容预检（P1，M）

### 9.1 用户场景与现状依据

**用户场景**：用户在 PDF 工作台里准备填表、添加字段、flatten、OCR、涂黑、加水印或设密码，但只有到点击操作后才因加密/锁定/签名域/无文本层被拒或得到模糊提示；不知道文件有没有附件、表单里是否含签名字段、哪些动作输出新文件会丢失什么。O-09 的 `/documents/preflight` 只覆盖 docx/pptx/xlsx，`OFFICE-SUPPORT` 中 PDF 仍是分散的局部拒绝条件。

**当前源码复核（2026-12-18）**：
- `OfficePreflightCore.kind(forExtension:)` 只识别 `docx/pptx/xlsx`（`OfficePreflightCore.swift:97-107`）；`OfficePreflightService` 只接受 ZIP 包（`OfficePreflightService.swift:65-115`）；`POST /documents/preflight` 只收 Office 路径（`AutomationServer.swift:650`、`4738`）。
- PDF 已有能力与拒绝条件分散：`PDFWorkbenchModel.isLocked`（`PDFWorkbenchModel.swift:24`）、`formFlattenRefusal` 检查 encrypted/locked/signature（`:507-515`）；`PDFFormFlattenCore.refusal`（`PDFFormFlattenCore.swift:22-30`）；`PDFFormCreator` 拒绝 encrypted/locked/signed（`PDFFormCreator.swift:55-73`）；`PDFOCRCore.refusal`（`PDFOCRCore.swift:44-50`）；`PDFSecurity.swift:21-35` 的 `securityRefusal` 复用 `formFlattenRefusal`；`PDFRedactionVerifier`/`PDFWorkbenchModel` 有批注/字段/页数读取但无统一只读报告。
- `PDFViewerView` 工具条/菜单有 Compare/Security/OCR/Compress 等入口，无“Compatibility”预检入口；`OfficePreflightSheet` 可作为 UI/桥模式参考。

### 9.2 设计契约

**新增 Foundation-only `Features/Browsing/PDFPreflightCore.swift`（进 harness）**：

```swift
nonisolated enum PDFPreflightCore {
    enum FeatureStatus: String, Sendable { case supported, readonly = "read-only",
        preserved, limited, unsupported, info }
    struct Feature: Equatable, Sendable { var code, title: String; var status: FeatureStatus; var detail: String }
    struct Diagnostic: Equatable, Sendable { var code: String; var severity: String; var message: String }
    struct ActionRisk: Equatable, Sendable {
        var action: String; var allowed: Bool; var severity: String
        var code: String?; var message: String
    }
    struct Input: Equatable {
        var encrypted: Bool; var locked: Bool
        var pageCount: Int; var scannedPages: Int; var textPages: Int
        var annotationCounts: [String: Int]
        var fieldCounts: [String: Int]          // text/checkbox/radio/choice/signature/button
        var hasSignatureFields: Bool
        var attachmentCount: Int?               // nil = 未能确定（不伪造 0）
        var hasOutline: Bool
        var scanLimited: Bool
    }
    struct Report: Equatable, Sendable {
        var kind: String = "pdf"; var features: [Feature]; var diagnostics: [Diagnostic]
        var actionRisks: [ActionRisk]; var canOpen: Bool; var editLevel: String
        var warnings: Int; var errors: Int; var summary: String
        var bridgeJSON: [String: Any]
    }
    static func assess(_ input: Input) -> Report
}
```

**特性/状态规则**：
- `encrypted` → `.limited`：“source is encrypted; edits may not preserve encryption / save as new file”；
- `locked` → `.readonly`：“password required before editing”；`canOpen = true`（PDFKit 可读取/显示，若解析失败另报错误）；`editLevel = "read-only"`；
- `signature-fields` → `.limited`：“signature fields present; form creation/flatten/OCR/redact/watermark blocked to avoid invalidating signatures”；
- `form-fields` → `.supported`，detail 列出 text/checkbox/radio/choice 数量及 read-only signature/button 数量；有可编辑字段可提示表单可填；
- `annotations` → `.supported`/`.limited`，列出类型/数量（如 Square/Highlight/FreeText/Ink），说明 flatten 栅格化失去文本；
- `attachments` → `count == nil` 时 `.info`（“attachment status could not be determined”），`0` 可省略或 `.supported`；`>0` `.preserved`/`.limited` “rewrites/redaction may drop attachments”；
- `text-layer` / `no-text-layer`：`textPages == 0 && scannedPages > 0` → `no-text-layer` `.limited`（OCR 可生成可搜索副本）；部分页面无文本 → `partial-text-layer` `.info`；有文本 → `.supported` info；
- `scan-limit-exceeded` diagnostic warning，`scanLimited=true`，`summary` 提示只扫描前 N 页/批注。
- **动作风险矩阵（与既有拒绝条件一致，不改现有执行路径）**：

| action | allowed / code / message |
|---|---|
| `view` | 总是 `allowed=true`；`locked` 附 `requires-password` info |
| `annotate`, `fill-forms`, `page-organize` | `locked` → `allowed=false, code="pdf-locked"`；`encrypted` → `allowed=true, severity="warning", code="encrypted-copy"`（可能另存失去加密/需新口令）；签名域 → `allowed=true, warning code="signature-risk"` |
| `create-forms` | `encrypted`/`locked` → `false, code="pdf-secured"`（对应 `PDFFormCreator`）；`hasSignatureFields` → `false, code="pdf-signed"` |
| `flatten-forms` | `encrypted`/`locked`/`hasSignatureFields` → `false, code="pdf-encrypted"|"pdf-locked"|"pdf-signed"`（对应 `PDFFormFlattenCore`） |
| `ocr-searchable` | `encrypted`/`locked`/`hasSignatureFields` → `false, code="ocr-refused"`（对应 `PDFOCRCore`） |
| `redact`, `watermark`, `set-password` | `encrypted`/`locked`/`hasSignatureFields` → `false, code="pdf-secured"`（对应 `securityRefusal`/`formFlattenRefusal`）；无文本层时 `ocr-searchable` 提示可用于 OCR |
| `compress` | `encrypted`/`hasSignatureFields` → `allowed=true, severity="warning", code="content-rewrite-risk"`（输出新文件，不阻断）；`locked` → `false, code="pdf-locked"` |

`editLevel`：`locked` → `"read-only"`；`encrypted || hasSignatureFields || scanLimited` → `"limited-edit"`；否则 `"full-editor"`（仅表示预检未发现受限特征，不承诺任意 PDF 编辑）。`canOpen=false` 仅用于解析失败/页数 0/非 PDF；`errors/warnings` 计数与 `summary` 稳定。**Report 不返回任何页面文本、表单值、注释内容或附件名/内容**，只返回计数/类型码/说明。

### 9.3 服务、桥、UI 与文档

- **Service `PDFPreflightService.inspect(path:)`**：`PDFDocument(url:)` 在后台/非主线程路径（遵照 `PDFBatchStore` 的 PDFDocument 后台使用纪律，主线程只接结果），校验存在/可读/页数；读取 `isEncrypted/isLocked`；逐页最多 300 页、累计 5000 条 annotation、200 个表单字段；页面文本仅判断 `page.string` 是否非空并计数（不保留文本）；字段类型用现有 `PDFWorkbenchModel` 同款 `PDFAnnotationWidgetSubtype`/`PDFFormFieldCore` 分类，签名域检测 `widgetFieldType == .signature`；附件计数用一次有界 `CGPDFDictionary` 扫描 `/Names`→`/EmbeddedFiles`（以及 `/AF`），失败/超限返回 `attachmentCount=nil` 并记 `attachment-scan-unavailable` info（不猜 0）；返回 `[String:Any]` 含 `ok, path, readOnly:true, sizeBytes, report fields, summary`；错误码 `not-found`、`invalid-pdf`、`scan-limit-exceeded`（`scanLimited` 仍返回报告 vs 取消？设计：超限不失败，设 `scanLimited=true` 并返回已扫描报告，`ok:true`；文件完全打不开 `invalid-pdf`）。
- **桥**：`POST /documents/pdf/preflight {path}`（只读，不返回正文/附件名/字段值）；`ep(...)` 文档 + `BRIDGE.md` + `OFFICE-SUPPORT.md` 增 v0.9.37 O-10 段落（说明 PDF 预检和边界）；`check-routes.py` 覆盖。
- **UI**：`PDFViewerView` 工具条/安全菜单增加 `Compatibility…` 按钮打开 `PDFPreflightSheet`：顶部文件级 `editLevel` 与类型计数（页数/批注/表单/签名/加密/附件/文本层）；特性列表按状态着色；动作风险列表显示哪些会阻断及原因；扫描超限提示；只读不提供“修复”按钮；AX id `pdf.preflight.button`、`pdf.preflight.sheet`、`pdf.preflight.feature.<code>`、`pdf.preflight.action.<action>`；快照 `pdfpreflight`（fixture 覆盖普通文本 PDF、加密/锁定、签名域、无文本层四组）。
- **错误码**：`invalid-input`、`not-found`、`invalid-pdf`、`read-failed`；报告内诊断码 `encrypted`、`locked`、`signature-fields`、`no-text-layer`、`partial-text-layer`、`attachment-status-unknown`、`scan-limit-exceeded`。

### 9.4 验收、风险与回退

- **Harness**：`assess` 特性真值表（普通/锁定/加密/签名/无文本/部分文本/附件 nil/scanLimited）、`editLevel` 规则、动作风险与既有 `PDFFormFlattenCore/PDFFormCreator/PDFOCRCore/PDFSecurity` 拒绝一致、summary/counts、Feature 稳定排序；测试对象绝不包含文本内容字段。
- **定向 E2E `pdf-preflight`（≥14 checks，使用 `xcrun swift` PDF 夹具或现有工具生成）**：普通带文本+批注 PDF → `editLevel=full-editor`、annotations 计数、actionRisks 正常；含表单字段 PDF → 字段类型计数；含签名域 PDF → `signature-fields` + form-create/flatten/ocr/redact blocked 一致；无文本层扫描 PDF → `no-text-layer` + OCR 提示；加密/锁定 PDF（现有 PDF 夹具/密码）→ locked read-only / encrypted limited；不存在的路径/非 PDF/坏文件 → 错误码；`POST /documents/pdf/preflight` 只读（源 mtime/字节不变，响应不含测试正文哨兵）；`pdfpreflight` 快照 PNG；清理夹具。
- **回归**：`pdf-compare`、`pdf-visual-compare`、`pdf-redaction-verify`、`pdf-security`、`pdf-ocr`、`pdf-form-controls`、`pdf-form-create`、`pdf-form-flatten`、`office-preflight`（确保 O-09 不变）。
- **风险/回退**：PDFKit 扫描大文件耗时 → 后台任务+页/批注/字段上限+取消；加密/签名判断与既有逻辑可能有细微差异 → 0-day 用真实夹具对齐，动作矩阵只做提示不改变现有拒绝执行；附件计数不确定返回 nil 而非 0；可回退隐藏入口/路由，不改变 PDF 编辑与安全导出；`OFFICE-SUPPORT` 只追加当前事实。

---

## 10. 跨条目契约、状态机与错误码

### 10.1 共享 Core 与文件地图

| 条目 | 新增/扩展 Foundation-only Core（进 `tests/run.sh` SOURCES） | 关键接线文件 |
|---|---|---|
| P-09 | 新增 `Features/Promotion/PromotionReportArchiveCore.swift` | `PromotionReportArchiveService.swift`、`PromotionReportArchiveSheet.swift`、`PromotionView.swift`、`AutomationServer+Jobs.swift`、`AutomationServer.swift`、`docs/BRIDGE.md` |
| P-08 | 新增 `Features/Promotion/CompetitorHistoryCore.swift` | `PromotionCompetitorChecker.swift`、`PromotionStore.swift`、`PromotionMarketWatchSection.swift`、新 `CompetitorHistorySheet.swift`、`AutomationServer+Jobs.swift` |
| B-08 | 扩展 `Features/UserScripts/ExtensionCapabilityCore.swift` | `Plugin.swift`、`PluginStore.swift`、`PluginBackgroundRuntime.swift`、`MSExInstaller.swift`、`PluginPermissionViews.swift`、`AutomationServer+Extensions.swift` |
| A-08 | 新增 `Features/Agent/SkillPackageAuditCore.swift` | 新 `SkillPackageImportService.swift`、`SkillPackageImportSheet.swift`、`SkillStore.swift`、`AgentSkillsView.swift`、`AutomationServer+AgentData.swift` |
| F-08 | 新增 `Features/Agent/PageProtocol/DPPStudioReceiptHistoryCore.swift` | 新 `DPPStudioReceiptHistoryStore.swift`、`DPPStudioReceiptHistorySheet.swift`、`DPPStudioExecutionService.swift`、`DPPStudioExecutionCore.swift`、`DPPStudioSheet.swift`、`AutomationServer.swift` |
| W-09 | 新增 `Features/Jobs/ResidentQueueControlCore.swift`（或同文件扩展） | `ResidentQueueStore.swift`、`BackgroundAgentRunner.swift`、`ResidentJobCoordinator.swift`、`JobsPanel.swift`、`AutomationServer.swift`/`AutomationServer+ResidentQueue.swift` |
| V-09 | 新增 `Features/VideoPro/VideoDeliveryVerifyCore.swift` | 新 `VideoDeliveryVerifyService.swift`、新 `VideoChannelExportVerifySheet.swift`、`VideoChannelExportSheet.swift`、`MultiTrackEditorView.swift`、`AutomationServer.swift` |
| I-08 | 新增 `Features/ImagePro/ImageProjectSaveCore.swift` | 新 `ImageProjectPackageService.swift`、`ImageEditorSession.swift`、`ImageEditorCommands.swift`、`ImageProjectAuditService.swift`/`ImageProjectAuditSheet.swift`、`AutomationServer.swift` |
| O-10 | 新增 `Features/Browsing/PDFPreflightCore.swift` | 新 `PDFPreflightService.swift`、`PDFPreflightSheet.swift`、`PDFViewerView.swift`、`AutomationServer.swift`、`docs/OFFICE-SUPPORT.md` |

**不新增 Agent 工具名**；如需让 Agent 能力可发现，只扩展现有 `editVideoPro`/`promotionReport`/`editImage` 文档或桥，不改 `toolDefs` 夹具。每个新 Core 文件由 `tests/run.sh` SOURCES 列出并配 `tests/main.swift` 用例。

### 10.2 持久化与兼容矩阵

| 条目 | 数据位置 | 新增字段/格式 | 旧数据策略 | 写策略 | 同步 | 回退 |
|---|---|---|---|---|---|---|
| P-09 | `StorageRoot/promotion/reportSnapshots/<uuid>.json` | 新 `Snapshot` schema v1（后续新增字段 `decodeIfPresent`） | 无旧快照；忽略未知扩展字段不崩 | 原子写；同 ID 不覆盖；导出临时目录→校验→改名 | 不进入 promotion 同步 | 删除文件/隐藏入口，实时报告不变 |
| P-08 | `StorageRoot/promotion/competitorHistory.json` | `schemaVersion` + `entries` map；`ChangeRecord.legacy` Optional | 旧数据用 source 的 last 字段 seed 一条 legacy；源 JSON 模型不改 | 原子写 + 写前 `.bak`；损坏回退空 | 不同步（源本身仍按既有 promotion 同步） | 删历史文件/隐藏 UI，检查仍工作 |
| B-08 | 既有 `Plugin` 持久化（`PluginStore.save`） | `Plugin.grantedOptionalPermissions: [String]?`，手写 `decodeIfPresent` | 缺键 = 空授予；stale 在读取时过滤 | 随 PluginStore save；更新安装交集过滤 | 无新增同步 | 清空字段即回到未授予拒绝 |
| A-08 | 技能目录 + `StorageRoot/skill-backups/imports/<safeName>/<timestamp>/` + 现有 skill-backups/history | 每技能最近 1 份导入完整备份（目录含 manifest/文件）；无新插件字段 | 旧技能/旧历史不变；旧 history 照常读取 | staging → 备份旧 → 原子替换；失败恢复 | 技能同步文件仍按既有 `agent_skills`；备份本地 | 保留旧 importArchive 入口/备份目录 |
| F-08 | `StorageRoot/dpp/studio-receipts.json` | 新 JSON 数组，StoredReceipt 新增字段 Optional+`decodeIfPresent` | 旧无文件=空；损坏回退空并标 warning | 原子写 + `.bak`；上限 50 | 本地不同步 | 清空/隐藏历史，执行回执仍返回 |
| W-09 | 既有 `jobs.residentQueue.json` / `residentQueueClaims/` | 内存对象公开 + 取消结果；队列条目 JSON 不变 | 旧数组直接解码 queued（W-04 已有） | 既有原子写；`cancel/clear` 校验后删 | 本地（既有） | 恢复旧入队行为/隐藏 UI；claim 仍有效 |
| V-09 | 无持久化（只读） | 无 | 支持 V-07 无 sidecars / V-08 有 sidecars manifest | 绝不写盘 | 不涉及 | 隐藏入口，导出不变 |
| I-08 | 目标 `.desimage` + 同父目录 `<target>.bak`/`.corrupt-*`/临时 `.tmp-*` | 无 manifest schema 变化（沿用 v1 字段） | 旧项目直接可开；`,bak` 不存在时正常 | 临时包写完校验→备份旧→原子换入；恢复需 confirm；损坏目标移 `.corrupt-*` | 本地文件 | 回退直接写/忽略备份；旧工程仍可打开 |
| O-10 | 无持久化（只读） | 无 | 既有 PDF 文件/编辑路径不变 | 绝不写盘 | 不涉及 | 隐藏按钮/路由，原操作不变 |

**持久化通用红线**：所有新 Optional 字段手写 `decodeIfPresent`；写文件前保留 `.bak`（覆盖前）；JSON 日期使用一致的 `SyncJSON`/既有编码器口径；不把大位图/正文写入 JSON；错误路径不得留下半写入的目标文件；旧文件损坏不崩溃、不自动覆盖用户数据。

### 10.3 安全与隐私不变量

- **不泄密**：F-08 历史/桥/快照不含 fill/select 值、页面文本、Cookie；P-08 摘要只含既有 `lastChangeSummary` 同级的截断文本并仅本地；P-09 快照不含凭据（报告字段本身已有）；O-10 报告只含计数/类型码不含 PDF 文本/表单值/附件名；V-09/A-08 错误文案不回显文件内容。
- **路径安全**：A-08 用 `ArchiveKit.unsafeMemberPath`/`isLink`/staging 二次校验；P-09/V-09/I-08 拒绝 `..`/绝对路径/符号链接逃逸；O-10/P-08 输入路径存在性校验。
- **不自动执行/不自动重放**：F-08 只记录不回放；A-08 只导入不执行脚本；P-08 仍只读页面、不点击表单；P-09 导出不联网；O-10 只读；I-08 只在显式 recover confirm 后切换备份；W-09 运行中条目不取消。
- **不扩大权限**：B-08 仅显式授予 optional 子集；A-08 不越过用户/代理；F-08 不绕过 F-07 票据/白名单；P-09/P-08 不新增同步域；不发真实平台动作。
- **测试隔离**：所有新 E2E 用封闭 dataDir，不登录外部站点；假 HTTP 仅登记并清理；不改用户 `me.siwi.Desire.automation` 之外偏好；不触碰 `/Applications/Desire.app`；全部后台/自动，不请求授权/不守屏。

### 10.4 统一错误码表（新增部分）

| 域 | 稳定 code（成功 `ok:true`；失败 `ok:false, error:"Error: <code>"`，桥有 `error` 前缀） |
|---|---|
| P-09 | `invalid-input`, `invalid-period`, `snapshot-too-large`, `report-not-found`, `invalid-snapshot`, `report-exists`, `output-exists`, `write-failed`, `verification-failed`, `snapshot-delete-failed` |
| P-08 | `invalid-input`, `source-not-found`, `check-failed`, `history-unavailable`（仅读取损坏 warning 内部） |
| B-08 | `invalid-input`, `plugin-not-found`, `optional-not-declared`, `permission-unsupported`, `invalid-optional-permission`；运行时保持 `permission-not-declared`/`permission-optional-not-granted`/`permission-unsupported`/`permission-host-scope-denied` |
| A-08 | `not-found`, `unsupported-package`, `missing-skill-file`, `ambiguous-package`, `unsafe-package-path`, `archive-link-rejected`, `too-many-files`, `package-too-large`, `invalid-skill-name`, `skill-exists`, `warnings-require-confirmation`, `install-failed`, `backup-failed`, `backup-not-found`, `backup-invalid`, `restore-failed` |
| F-08 | `invalid-input`, `receipt-not-found`, `confirm-required`, `clear-failed`；回执内沿用 F-07 既有码 |
| W-09 | `invalid-input`, `entry-not-found`, `entry-running`, `claim-active`, `queue-full`, `cancel-failed` |
| V-09 | `invalid-input`, `not-found`, `manifest-not-found`, `manifest-invalid`, `manifest-schema-unsupported`, `manifest-not-done`, `manifest-empty`, `record-not-done`, `sidecar-not-done`, `unsafe-path`, `missing-file`, `size-mismatch`, `hash-mismatch`, `missing-digest`, `cancelled` |
| I-08 | `invalid-input`, `project-not-found`, `target-symlink`, `save-failed`, `verification-failed`, `backup-failed`, `swap-failed`, `confirm-required`, `recovery-unavailable`, `backup-invalid`, `recover-failed`, `corrupt-backup-failed` |
| O-10 | `invalid-input`, `not-found`, `invalid-pdf`, `read-failed`；诊断/action 风险码见 §9.2 |

### 10.5 UI 线框、AX 与本地化

```
⑧ P-09 Weekly Reports (PromotionView → PromotionReportArchiveSheet)
┌ Weekly Reports ───────────────────────────────────────────────────────────┐
│ Period [7 days ▾]  [Freeze Report]                                       │
│ 2026-12-18 10:00 · 12-11~12-18 · 已发 4 · 已测 11/12 · 缺失 1 · 2a9f…   │
│ [Export Pack…] [Delete]                                                   │
│ # 运营周报（12-11 ~ 12-18）                                                │
│ ## 目标进度 …  ## 平台表现 …  ## 指标口径与覆盖 …  ## 实验 …             │
└───────────────────────────────────────────────────────────────────────────┘

⑧ P-08 Competitor History
┌ Competitor History · Market (v2.3) ──────────────────────────────────────┐
│ [Changes only ☑]  2026-12-18 09:20  changed  +2 / -1                     │
│ + pricing: Pro $19 → $21                                                  │
│ - legacy plan $9                                                          │
│ 2026-12-17 18:00  unchanged                                               │
│ 2026-12-16 09:00  baseline · First snapshot (42 lines)                   │
└───────────────────────────────────────────────────────────────────────────┘

① B-08 Optional permissions (PluginPermissionViews)
Optional permissions (explicit grant; never automatic)
  tabs       High   Granted     [Revoke]
  storage    Low    Not granted [Grant]
  history    Medium Unsupported (not available in Desire)

② A-08 Skill import preview
SkillImportPreviewSheet · weekly-report.skill · 14 files · 1.2 MB
⚠ undeclared-placeholder  {{week}}  ·  ✖ unsafe-package-path  ../evil.md
[ ] Replace existing skill (backup will be kept)   [Install Anyway] [Cancel]

③ F-08 Studio history
DPPStudioReceiptHistorySheet · 12 local runs · [Copy Summary] [Clear History…]
2026-12-18 10:22 · opsRefresh · example.com · ok · postcondition verified
2026-12-18 10:20 · opsRefresh · plan-stale · blocked

④ W-09 Waiting Queue (JobsPanel)
Waiting Queue 3/50                                   [Clear queued]
#1 Background: research     scheduled  queued  p0  [Cancel]
#2 Background: report       scheduled  running p0  (cancel disabled)

⑤ V-09 Delivery verify
VideoChannelExportVerifySheet · folder ChannelExports/launch-… / [Verify]
✖ missing-file  covers/15.png
✖ hash-mismatch x/demo-1080p.mp4 (manifest sha ≠ disk)
[Verify SHA-256 ☑] [Choose Folder…] [Cancel]

⑥ I-08 Project save
Project Health · demo.desimage · Backup: valid (2.1 MB, 10:18) [Restore Backup…]
Save: verified 7 files · 12.4 MB · backup demo.desimage.bak

⑦ O-10 PDF Compatibility
PDFPreflightSheet · document.pdf · limited-edit · 7 features
⚠ encrypted · ⚠ signature-fields · ⚠ attachments 2
Actions: create-forms ✖ pdf-signed · flatten-forms ✖ pdf-signed · ocr ✓
[Close]
```

所有新增可见字符串三语（en / zh-Hans / zh-Hant）；AX id 采用各节列出的稳定标识，关键按钮提供 label/hint；新增视图遵循三语/强调色 `.tint` 规则，不用 `Color.accentColor`，不为局部状态引 `UserDefaults.standard`。

---

## 11. 统一验证矩阵、性能预算与第 0 天 Go/No-Go

### 11.1 验证矩阵

| 层 | 覆盖 | 通过线 |
|---|---|---|
| Harness | 9 个新增/扩展 Core（P-09/P-08/B-08/A-08/F-08/W-09/V-09/I-08/O-10）+ 旧数据解码/真值表/错误码/静态闸门 | `bash tests/run.sh` 全过；新增 Core 文件加入 SOURCES；本地化键/What's New/路由/约定/定向登记全过 |
| 定向 E2E（每项新脚本，后台 `--no-activate` 封闭实例） | `promotion-report-snapshot`、`promotion-competitor-history`、`extension-optional-permissions`、`skill-import-preflight`、`dpp-studio-receipt-history`、`resident-queue-control`、`video-delivery-verify`、`image-project-save`、`pdf-preflight` | 各自新增检查全过（目标 ≥12–16 checks/项）；不触碰安装版、不占前台、不请求授权、不改真实平台；`tests/targeted.json` 新增 9 个 area 并过 `check-targeted.py` |
| 回归（按改动面） | `promotion-*` 相关、`operations-loop`、`extension-capability`/`plugin-permissions`/`extension-*`、`skill-contract`/`skill-history`/`sync-skills`、`dpp-studio-execution/trial/preview`、`resident-queue*`/`resident*`/`task-triggers`、`video-channel-export`/`video-delivery-sidecars`/`video-parity`/`video-export-diagnosis`、`image-project-collect`/`image-object-preservation`/`image-crop`/`image-export-integrity`、`office-preflight`/`pdf-*` | 相关回归通过；环境跳过单列并说明；不为“确认”重跑已绿检查 |
| 发版 / 文档 | CHANGELOG、What's New 0.9.37 ≥3 条三语、`check-localization-coverage`、`check-routes`、`check-conventions`、`check-whatsnew --require 0.9.37`、`release-gates.sh 0.9.37`、`release.sh 0.9.37` | 仅用户明确说「发」后执行；未说「发」不冻结/不打 tag；默认本地双架构稳定签名；警告记录非阻塞 |

### 11.2 五维能力证据映射

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-09 | `periodDays` + 快照 schema | Service 捕获 Store + `PromotionReport.markdown` 同 `now` | 冻结列表/详情/只读 Markdown | 快照 JSON 落盘，重启可列/导出；旧快照不可变 | 非法周期/超大/损坏跳过；导出失败临时清理、不覆盖 |
| P-08 | 来源 URL + 每次检查 diff | Checker/OperationsLoop → Store → 本地 history | 时间线 + 增删摘录 + legacy chip | `competitorHistory.json` 原子/`.bak`，重开保留 | 损坏回退空；URL 变更重置 baseline；源删除清历史 |
| B-08 | manifest `optional_permissions` + 显式授予 | Core → PluginStore 持久化 → runtime gate | Optional 区块状态与 Grant/Revoke | `Plugin.grantedOptionalPermissions` 往返；更新求交 | 未声明/不支持/越界原子拒绝；撤销立即拒绝；legacy 兼容 |
| A-08 | 包清单/大小/路径 + 契约诊断 | preview→confirm→staging→backup→swap→reload | 预览 Sheet（blockers/warnings/风险/备份） | 备份目录可 restore；SkillHistory 旧/新版本 | 路径/链接/超大阻断；同名确认；失败回滚旧技能 |
| F-08 | 已知票据触发记录 | execute 内部记录→Store→文件 | 历史列表/详情/复制摘要 | 本地 JSON 重开可读；上限50 | 未知 ticket 不写；损坏回退空；清理显式确认 |
| W-09 | 队列容量/claim 状态 | Store Observable + cancel/clear + UI | Waiting Queue 区块 + 按钮禁用态 | 队列/claim 既有文件；重开保留 | 满队列 `queue-full` 不丢旧；运行/活跃 claim 拒绝取消 |
| V-09 | manifest 状态/哈希 + deep 开关 | 独立只读 Service → 流式哈希/路径检查 | Verify Sheet 问题列表/计数 | 无持久化；重开仍可验 | 缺失/篡改/越界/未完成稳定报错；取消不残留 |
| I-08 | manifest + 当前图层 | package writer → verify → backup → swap | Project Health 备份/恢复 + 保存结果 | 目标 + `.bak` + `.corrupt-*` 独立可校验 | 写失败/校验失败/swap 失败回滚；损坏需 confirm 恢复 |
| O-10 | PDF 文件特征/权限位 | PDFKit 只读检查 → 持久化无 → Core Report | PDF Compatibility Sheet/按钮 | 只读无持久化；打开同一文件结果一致 | 坏 PDF/锁定/扫描超限稳定报告；不改源 |

### 11.3 性能/资源预算

- **P-09**：周报生成 O(posts+experiments+interactions)，单次冻结目标 ≤2000 帖/2MB Markdown/5MB JSON；列表只读元数据，不加载全部大快照；导出 3 文件按块校验，单文件上限 5MB。
- **P-08**：每源 40 条 ×（摘要 ≤1KB + 摘录 ≤6KB）≈ 280KB 最大；实际远小；diff O(lines)；历史写文件小 JSON；不阻塞页面检查结束后主线程轻量。
- **B-08**：矩阵与 optionalState 常量/线性（权限数 <20）；grant/revoke O(optional)；RPC gate O(1)/O(权限数)。
- **A-08**：zip 清单/目录枚举先行，上限 200 文件/16MB 总/4MB 单文件；复制+校验 O(bytes)，安装在同目录 staging 原子移动；不执行内容。
- **F-08**：每条存储 ≤8KB，最多 50 条（文件 ≤400KB）；`sanitizedURL`/记录 O(steps ≤20)；无网络/模型。
- **W-09**：队列 ≤50 条；取消/清空 O(50)+小文件；`statusRows` 不读 prompt 内容；不新增轮询（Observable 变更驱动）。
- **V-09**：深度校验按 1MB 分块流式 SHA-256，O(bytes) 内存常数；单包大文件不整读入内存；可取消；`deep=false` 仅 stat；无网络。
- **I-08**：保存写临时包额外一份磁盘空间（已有工程大小级）；校验逐文件解码 PNG；备份 1 份；不复制用户原图外的非项目文件；失败清理临时目录。
- **O-10**：最多扫描 300 页/5000 批注/200 字段，`page.string` 仅判空不落盘；附件字典扫描有界；后台执行不卡主线程；单文件读取流式/不写临时。

### 11.4 第 0 天 Go/No-Go（编码前先做，失败则裁剪/顺延该项并记录）

1. **P-09**：确认 `PromotionStore` 公开数组可在 Service 捕获；验证 `PromotionReport.markdown` 与 `coverage` 同 `now` 数字一致；验证 `StorageRoot` 本地目录不会进 promotion 同步；确认现有报告 Markdown 含 URL/标题的脱敏边界与测试断言不冲突。
2. **P-08**：确认 `SyncPromotion` 不因新本地历史文件改动；验证 `PromotionCompetitorChecker` 的手动/OperationsLoop 两条路径都经过同一 `recordCompetitorCheck`；确认真实 `URL` 规范化比较方式；检查 `OperationalLoop` 测试现有断言不被 `recordCompetitorCheck` 签名变化破坏。
3. **B-08**：审计随包/目录/测试 fixture 的 `optional_permissions`（是否已有依赖自动授予的包）；确认 `Plugin` 现有 Codable/旧 JSON 样本可无损加字段；确认 `PluginStore.update`/`MSExInstaller` 的更新路径能保留交集；确认后台 `chrome.*` RPC 每次 gate 读取最新 plugin 对象（赋予撤销立即生效）。
4. **A-08**：确认 `ArchiveKit.listZip/list` 对 `isLink` 的识别/`unzip -l` 输出边界，必要时补 `zipinfo`/目录遍历；验证现 `.skill` 导出包（目录技能 + 单 md）经过新预检仍可安装；确认 `SkillStore.reload()` 后技能名与目录名规则保持；确认现有 `SkillHistoryStore` 对目录技能只存 SKILL.md 的边界（故需完整导入备份）。
5. **F-08**：确认 `DPPStudioExecutionService.execute` 所有返回路径可统一收口到 `record`；确认 E2E 能通过现有假站点/fixture 走 local fill/select/click；确认 `DPPStudioExecutionSheet`/`DPPStudioSheet` 生命周期可插入历史 Sheet；验证 `pageURL` 去 query 不破坏现有 bridge 字段（新增字段而非替换旧 receipt JSON）。
6. **W-09**：审计 `ResidentQueueStore.enqueue/remove/clear` 的全部调用点（runner、debug/simulate、测试）；确认 `BackgroundAgentRunner` 能处理 Result 失败；确认 `ResidentJobCoordinator` 的 `statusRows`/`queue` 字段不包含 prompt；确认测试批量入队方式不触发真实 agent。
7. **V-09**：确认 `VideoChannelExportCore.decode` 兼容 v0.9.35/v0.9.36 两版 manifest（无 sidecars/有 sidecars）；确认真实导出的 record/cover/sidecar 哈希与字节字段齐全；确认桥路径不依赖打开的 VideoPro 会话；验证 2s 素材装包后篡改/删除测试可重复。
8. **I-08**：确认 `ImageEditorSession.writeProjectPackage` 捕获的 manifest 字段与 `ImageEditorProject` 全部一致（含 crop/vectorMask/textSpec/shapeSpec/adjust/proFilters/style/source/psdAdjustment）；确认 `ImageTransforms.load` 对 8/16bit PNG 可校验；确认目录 `moveItem` 同卷原子及备份路径与 `.desimage` 扩展兼容；验证现有 image 测试（crop/object/collect）保存路径仍读回成功。
9. **O-10**：确认 PDFKit 在当前 OS 对 `isEncrypted/isLocked/page.string/annotations/widgetFieldType` 的行为与 `PDFFormCreator/PDFFormFlattenCore/PDFOCRCore` 拒绝逻辑一致；确认附件 `/Names/EmbeddedFiles` 有界读取可用且失败返回 nil；确认真实 PDF 夹具可由 `xcrun swift` 或现有工具生成；确认 `PDFViewerView` 工具条入口不遮挡现有按钮且离屏快照可拍。

---

## 12. 批次、依赖与提交顺序（用户说「按默认开始」后）

| 批次 | 条目 | 依赖 | 提交/验证 |
|---|---|---|---|
| 批 0 | §11.4 第 0 天 Go/No-Go 1–9；`feat/v0.9.37` 基线确认（从 `main` / `5145189a`） | 无 | 0-day 笔记写入后续 §15 实施记录（§14 规划检查记录不回改）；不改产品 |
| 批 A（运营主线） | P-09（旗舰）→ P-08 | P-09 依赖 P-07 数据模型/现有报告；P-08 依赖现有 Checker/Store；相互独立提交 | `feat(promotion): P-09 ...`、`feat(promotion): P-08 ...`；各自 harness + 新 E2E + 运营回归 |
| 批 B（浏览器/Agent） | B-08、A-08 | B-08 承接 B-06；A-08 复用 `ArchiveKit`/`SkillContractCore`/`SkillHistoryStore` | 各自 commit；harness + `extension-optional-permissions` / `skill-import-preflight`；回归 `extension-*`/`plugin-*`/`skill-*` |
| 批 C（融合/自动化） | F-08、W-09 | F-08 承接 F-07 的 Receipt；W-09 承接 W-04 的 claim/statusRows | 各自 commit；harness + `dpp-studio-receipt-history` / `resident-queue-control`；回归 `dpp-studio-*`、`resident*`、`task-triggers` |
| 批 D（专业交付） | V-09、I-08、O-10 | 均复用各自模块已有导出/工程/PDF 基础 | 各自 commit；harness + 各自新 E2E；回归各自主题与 `office-preflight` |
| 批 E（收口） | 本地化三语、What's New 0.9.37（≥3 条三语亮点）、CHANGELOG `[Unreleased]`、BRIDGE/OFFICE-SUPPORT/ROADMAP/BACKLOG/§15 回填、静态闸门、相关回归 | 所有条目 | 文档/收口 commit；等用户明确说「发」后才跑 `release-gates.sh 0.9.37` + `release.sh 0.9.37` |

**提交拆分规则**：一个已验证条目一个 commit；共享文件（`AutomationServer.swift`、`docs/BRIDGE.md`、`Localizable.xcstrings`）按 hunk/条目拆或按条目顺序提交，不混 unrelated；不把测试/docs 混入另一功能 commit（每项各自的测试随该项 commit）。每项新 Core 写入 `tests/run.sh` SOURCES，`tests/targeted.json` 加对应 area；新桥路由进 `ep(...)`、`check-routes.py` 校验；新快照注册 `panelSnapshot` 并在对应 fixture 内 `init` 备好数据（离屏规则）。

---

## 13. 开放问题、风险与后续迭代路线

### 13.1 待用户拍板/默认开放问题（不说则按默认 D1–D12 实施）

- **P-09 导出形态**：默认 `report.md` + `report.json` + `manifest.json` 三文件；是否还需要 `report.csv` 指标明细？默认不加，保留后续小项。
- **P-08 历史保留范围**：默认每源 40 条/摘录 6KB、仅本机不同步；是否希望把历史一起同步到其他设备？默认不（避免改同步载荷/LWW 冲突）。
- **B-08 授予入口**：默认只做扩展详情页/桥的显式 Grant/Revoke，不实现页面 `chrome.permissions.request` 弹窗；若需要扩展自行请求，可在后续独立设计。
- **A-08 同名替换**：默认默认不覆盖（`skill-exists`），显式确认并自动备份；是否保留 UI “恢复上一版导入”按钮？默认提供（`restore-last`）。
- **W-09 满队列**：默认拒绝新入队（`queue-full`）而不是移除最旧；若用户更希望保留最旧或自动丢弃，需另行确认。
- **I-08 备份数量**：默认保留最近 1 份 `<target>.bak`；是否需多代历史备份？默认否（可由 `SkillHistoryStore` 模式另议）。
- **O-10 范围**：默认只出只读报告/动作风险，不改变 PDF 现有拒绝执行；是否要把动作风险直接禁用手势入口？默认不改现有编辑/导出路径，只显示提示。
- **真实平台/大规模能力**：`P-01/P-02/P-04` 真实平台 L3/L4、`I-06`、`V-05/V-06`、`O-07`、`F-06`、`W-07` 继续候补，不在本版。

### 13.2 主要风险登记

| 风险 | 触发/检测 | 缓解/回退 |
|---|---|---|
| P-09/P-08 新增本地文件与既有同步/备份交互 | 发版前重跑 `promotion-*`/sync 回归；核对 `StorageRoot` 目录 | 本地文件不加入 `SyncPromotion`，不改服务端白名单；旧 JSON 兼容；快照/历史损坏回退 |
| P-09 周报哈希在日期/编码上不稳定 | Harness 重算哈希 + E2E 冻结后再生成比较 | canonical JSON 排序 + 秒级时间戳 + UTF-8；失败只影响 `verification`，不静默标 ok |
| P-08 摘录泄露/文件膨胀 | 限制行/字节/条数；E2E 检查不返回全文 | 本地不上传；截断标记；回退 hidden UI |
| B-08 授权后运行时未即时生效或旧包回归 | E2E 在同一 background context 前后测 gate；harness legacy | gate 每次读最新 PluginStore；授予/撤销即时；legacy 保持 allow；回退清空字段 |
| A-08 zip 解压工具差异/路径穿越 | 0-day `ArchiveKit.list`/`unzip -l` 检查；E2E `../` 与 link 条目 | 预检阶段先拒；staging 后二次校验拒绝 link；不执行脚本；回退旧 import 路径但保留备份 |
| F-08 持久化敏感值/状态污染 | E2E 哨兵值不出现于 history/bridge/文件；sanitize URL | 只存脱敏字段；未知 ticket 不写；损坏回退空；可清空/隐藏 |
| W-09 队列行为变化影响后台触发 | 回归 `resident-queue*`/`task-triggers`；E2E 满队列/取消边界 | `BackgroundAgentRunner` 显式返回 queue-full；运行中拒绝取消；debug 注入只测试用 |
| V-09 校验假阴性/路径逃逸 | Harness 真值表 + E2E 同字节篡改/缺失/`../` | 流式 SHA-256、路径 resolve 检查、status 必做；不修复只报告 |
| I-08 保存/恢复丢文件或覆盖源 | E2E 旧树哈希、失败只读目录、损坏/中断恢复；harness recovery 真值表 | 写临时→verify→backup→swap；失败 rollback；recovery 要 confirm；不删 `.corrupt` |
| O-10 PDFKit 行为差异/扫描慢 | 0-day 真夹具与既有 refusal 对照；300 页/5000 批注上限 | 报告只读提示，不改既有执行路径；超限标 scan-limited；附件不确定返回 nil |
| 整体范围过大（9 项） | 每项独立 commit + 定向仅跑改动面；发现结构项超时按 0-day 裁减 | 固定裁剪顺序：先 P-09（旗舰）→ P-08 → B-08/A-08 → F-08/W-09 → V-09/I-08/O-10；任一项 0-day 不通过则顺延并记录，不半交 |

### 13.3 后续与候补池（不因本版未取而丢弃）

- **运营**：P-01 四平台 L3 只读预演（Discourse 可控实例优先，真实账号需用户明确授权）、P-02 真实 L4 可证明发布/回复与 unknown 恢复、P-04 多账号调度/配额/团队审计、P-05 证据矩阵随改动维护；本版 P-08/P-09 为本地历史与冻结交付，不宣称平台已验证。
- **其他主题**：B-01/B-02/B-03/B-05/B-06/B-07 回归维护；A-01..A-06 维护与 A-07 运营上下文回归；F-04/F-05/F-07 维护与 F-06 表达式暂缓；W-03/W-04/W-05/W-06 维护与 W-07 持久 Webhook 暂缓；V-01..V-08 维护与 V-05 HDR/V-06 嵌套独立 spike；I-01..I-07 维护与 I-06 RAW/CMYK/PatchMatch/分块独立 spike；O-01..O-09 维护、O-05 矩阵随本版 O-10 更新、O-07 50k/公式引擎/自由白板独立评估；P-08/P-09 本次纳入，未取的合理分析候选全部留在 `docs/ROADMAP-BACKLOG.md`，后续按真实样本/证据分批纳入。
- **文档**：`docs/ROADMAP-BACKLOG.md` 为 9 个新编号建立候选/状态；后续 §15 实施记录在实施后回填提交与验证数字；分析报告原文不改写，只追加后续结论链接；`ROADMAP.md`/`README.md` 更新为规划中状态。

---

## 14. 规划检查记录（2026-12-18）

- 基线 `main` / `5145189a`（v0.9.36 已发版，tag `v0.9.36` → `52fe5d28` / 构建 677；`release/v0.9.36` 与 main 已推送，工作区干净）。分支 `feat/v0.9.37` 仅新增规划与索引。
- 已读：`docs/VERSION-PLANNING.md`、`docs/ROADMAP.md`、`docs/ROADMAP-BACKLOG.md`、`docs/ROADMAP-0.9.36-PLAN.md`（含 §12.3）、`docs/ANALYSIS-*-2026-12-16.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md`、`docs/OFFICE-SUPPORT.md`。
- 当前源码核实（2026-12-18，精确行号见各节）：
  - P-09：`PromotionReport.swift:9-14` 纯实时函数；`AutomationServer+Jobs.swift:829-840`/`PromotionView.swift:221-245` 调实时；`PromotionStore.swift:33-42` 无报告快照键/目录。
  - P-08：`PromotionCompetitor.swift:7-20` 仅 last 字段；`PromotionStore.swift:758-768` 覆盖；`PromotionCompetitorChecker.swift:64-75`；`PromotionMarketWatchSection.swift:54-110` 无历史 UI。
  - B-08：`Plugin.swift:57-58` optional 仅声明；`ExtensionCapabilityCore.swift:247-263` optional 未授予拒绝；`PluginBackgroundRuntime.swift:768-783` 已接 gate；`PluginStore.swift:77-83,123-135` 无授予方法；`AutomationServer.swift:828-829` 仅 capabilities 读路由。
  - A-08：`SkillStore.swift:454-549` 导入无预检/同名先删后拷/成功后才 snapshot；`AgentSkillsView.swift:375,393,424` 直接导入；`AutomationServer.swift:8255-8280` 桥直接导入；`ArchiveKit.swift:10-20,298-330` 已有 `Entry.isLink`/`unsafeMemberPath`。
  - F-08：`DPPStudioExecutionService.swift:22-27,189-367,404-409` pending 内存/execute 无历史；`DPPStudioSheet.swift:48,229-233,874` 仅临时 State；`PageActionLedger.swift:1-30` 内存环 100。
  - W-09：`ResidentQueueStore.swift:10-29,32-43,47-52,195-227` 非 Observable/静默丢旧/无 UI；`BackgroundAgentRunner.swift:151-157` enqueue 后等待；`JobsPanel.swift:100-175` 不含队列；`AutomationServer.swift:454,456` 状态/调试路由。
  - V-09：`VideoChannelExportCore.swift:95-180,397-465` manifest 结构与 decode；`VideoChannelExportService.swift:320-338` 导出返回路径；`VideoProCommands.swift:459` 仅导出动作；无 verify 端点。
  - I-08：`ImageEditorSession.swift:584-589,650-732` 直接写目标；`ImageEditorCommands.swift:138-160` project op 无 recover；`ImageProjectAuditService.swift:20-95` 只读 audit。
  - O-10：`OfficePreflightCore.swift:97-107` 仅 docx/pptx/xlsx；`OfficePreflightService.swift:65-115` ZIP-only；`PDFWorkbenchModel.swift:24,507-520`、`PDFFormFlattenCore.swift:22-30`、`PDFFormCreator.swift:55-73`、`PDFOCRCore.swift:44-50`、`PDFSecurity.swift:21-35` 分散拒绝条件；无 PDF preflight 入口/路由。
- 本规划稿只新增 `docs/ROADMAP-0.9.37-PLAN.md` 并更新 `docs/ROADMAP.md`/`docs/ROADMAP-BACKLOG.md`/`docs/README.md` 的规划状态；**未改产品代码、未构建/未跑测试、未发版、未推送**。下一步等用户确认范围或说「按默认开始」。


---

## 15. 实施记录（2026-12-18）

### 15.1 状态与提交

- 分支 `feat/v0.9.37`，基线 `39653ab1`（§14 规划稿）。用户「按默认开始」后按默认 D1–D12 实施八主题九项，每项独立提交，共享文件（`AutomationServer.swift`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`）按条目顺序拆分暂存，测试随对应功能提交；文档/What's New/CHANGELOG/本地化收口随后提交。**未冻结、未打 tag、未上传资产、未发版**（等用户明确说「发」）。
- 九项提交：P-09 `83e78184`、P-08 `74f81b08`、B-08 `5aafcb97`、A-08 `18063e89`、F-08 `89a46289`、W-09 `6edfabd1`、V-09 `d579e337`、I-08 `78f6c1b0`、O-10 `f189e145`。

### 15.2 实现与偏差

- **P-09**：`PromotionReportArchiveCore/Service/Sheet` 按契约落地；快照本地 `promotion/reportSnapshots/<uuid>.json`，导出 `report.md`/`report.json`/`manifest.json` 先临时目录回读校验再移入、重复目录拒绝 `output-exists`；运营页入口 + `promotionreportsnapshot` 快照；5 个桥路由。未新增同步域或工具。
- **P-08**：`CompetitorHistoryCore/Storage/Sheet` 落地；每源最多 40 条、摘录 20 行/160 字符/6000 字节，本地 `promotion/competitorHistory.json` + `.bak` 与损坏回退；`PromotionStore.updateCompetitorSource(url:)` URL 变化清空旧快照保留旧历史，`removeCompetitorSource` 清历史；legacy 迁移不伪造 hash/摘录；桥 `check`/`history` 与时间线 Sheet。
- **B-08**：`ExtensionCapabilityCore` 增加 optional 状态/授予/撤销/闸门；`Plugin` 采用手写 `CodingKeys`/`decodeIfPresent` 兼容旧 JSON（新字段 Optional）；`PluginStore.update` 与 `MSExInstaller` 更新保留交集；`PluginPermissionList/Sheet` 改为显式传入 `PluginStore` 观察并支持 Grant/Revoke；桥 `/extensions/optional-permissions`、能力预检 `grantedPermissions`、插件摘要字段与快照。未实现 `chrome.permissions.request`，未支持 host pattern 授予。
- **A-08**：`SkillPackageAuditCore/Service` 与预览 Sheet 落地；zip/`.skill`/目录/单 md 预检只读，路径/链接/多根/大小上限阻断，同名需 `confirmReplace`、warning 需 `allowWarnings`，完整旧技能备份保留最近 1 份，staging 校验后原子 swap，失败回滚与 `restore-last`；`SkillStore.importArchive`/URL 导入路径复用服务，`AgentSkillsView` 点击导入先预览；桥 preview/restore-last 与快照。**踩坑修复**：`/var` 与 `/private/var` 前缀不一致导致 staging 文件集合比较误报 `ambiguous-package`，已统一 `standardizedFileURL` 后取相对路径。
- **F-08**：`DPPStudioReceiptHistoryCore/Store/Sheet` 落地；已知票据的返回路径（含消费后的 `ticket-consumed`、阻断、失败、成功）记录脱敏回执，未知 `ticket-missing` 不写；不存 fill/select 值，URL 去 userinfo/query/fragment，上限 50、最新在前；本地 JSON 原子写 + `.bak` 与损坏回退警告；桥 executions/clear（确认）与 `receiptID/stored` 字段；**偏差说明**：`ticket-consumed` 属已知票据返回路径，按 §5.2 契约写入一条 `ok=false` 历史（不是“不新增历史”）。
- **W-09**：`ResidentQueueControlCore` 与 `ResidentQueueStore` Observable/取消/清空边界落地；满 50 拒绝新入队 `queue-full`（不再挤掉最旧）且 runner 显式失败；running 永不取消/清理，活跃异主 claim 拒绝，stale/跨 boot claim 可清；队列 UI 区与桥 `GET /resident/queue`、`cancel`、`clear` 返回计数；调试状态回显 `bootID` 便于测试活跃 claim（同 boot）。
- **V-09**：`VideoDeliveryVerifyCore/Service/VerifySheet` 落地；只读校验 schema/status/路径安全/符号链接/缺失/字节/流式 SHA-256（1MB 分块可取消），兼容无 sidecars 旧 manifest，`projectChangedDuringRun` 仅警告；桥 `verify`、交付页入口与快照。**测试说明**：真实导出时会异步探测媒体源并同步 `sources` 时间戳，E2E 在导出前等待探测完成，避免把正常异步探测误记为“导出期间工程变化”。
- **I-08**：`ImageProjectSaveCore/PackageService` 落地；写临时包→回读校验→保留 `.bak`→swap，失败回滚、符号链接目标拒绝、拒绝无效 manifest；`recover` 需 `confirm`，有效目标保持 clean，损坏目标移至 `.corrupt-*` 后从有效 `.bak` 恢复，不自动删除备份/损坏副本；审计失败响应也带 `backupAvailable/backupValid`，审计 Sheet 加恢复入口；桥 recover 与快照。
- **O-10**：`PDFPreflightCore/Service/Sheet` 落地；后台 PDFKit 只读扫描（最多 300 页、5000 批注、200 字段），返回特性/诊断/动作风险/编辑级别，不返回正文、字段值或附件名；附件 0 可省略（按契约 nil 才给 info），超限标记 `scanLimited`；`PDFViewerView` 增加 Compatibility 入口，桥与 `pdfpreflight` 快照；文档 `OFFICE-SUPPORT.md` 已补。

### 15.3 验证结果

- **Harness/静态闸门**：`bash tests/run.sh` **8559/0**；本地化覆盖 **9113** 键三语齐全、格式串 0 问题、What's New 43 条最新 **0.9.37**、路由/约定/定向登记（308 areas）/忽略规则/process contract 全过。
- **Debug 构建**：arm64 Debug **clean build**（固定 DerivedData、`CODE_SIGNING_ALLOWED=NO`；测试前 adhoc 重签）**BUILD SUCCEEDED**，0 条代码编译警告（`grep warning:` 零命中）；后续 WebKit 下载状态修复后增量构建通过（0 error/warning）。
- **新增定向 E2E（扩展后计数）**：P-09 `promotion-report-snapshot` **16/16**、P-08 `promotion-competitor-history` **12/12**、B-08 `extension-optional-permissions` **14/14**、A-08 `skill-import-preflight` **17/17**、F-08 `dpp-studio-receipt-history` **12/12**、W-09 `resident-queue-control` **14/14**、V-09 `video-delivery-verify` **14/14**、I-08 `image-project-save` **16/16**、O-10 `pdf-preflight` **16/16**；全部后台封闭实例自动运行。
- **回归批（41 个相关 area）**：`promotion-*`（metrics-provenance/readiness/interaction-evidence/publication/accounts、sync-promotion、operations-loop）、`extension-*`（capability/options/commands/event-queue、plugin-permissions）、`skill-*`（skill-history/skill-contract/sync-skills）、`dpp-studio-*`（execution/trial/preview、dpp-forms）、`resident*`（resident-queue/resident-queue-takeover/resident/resident-unknown-recovery/task-triggers）、`video-*`（channel-export/delivery-sidecars/parity/export-diagnosis）、`image-*`（project-collect/object-preservation/crop/export-integrity）、`office-preflight`/`pdf-*`（compare/visual-compare/redaction-verify/security/ocr/form-controls/form-create/form-flatten）。同一实例批次 39/41 通过；`resident` 与 `pdf-form-create` 因前序 area 留下 resident specs/活动 PDF 标签在共享实例中失败，单独在全新封闭实例复跑分别 **13/13**、**15/15** 通过（非本版功能回归）。
- **边界/跳过**：未跑真实平台 L3/L4、不发真实网络/平台动作；`release-gates.sh`/`release.sh` 未运行（按约定等用户「发」）；未触碰 `/Applications/Desire.app`，未改用户偏好/档案。


### 15.4 补充修复（2026-12-18）

- **WebKit 下载活动状态误报为已暂停**：用户反馈下载文件正常落盘，但面板显示「已暂停 — 无续传断点；恢复将从头开始 67%」且进度条为强调色。根因是活动 `WKDownload` 不在 `activeTasks`/`rustDownloads` 中，`DownloadRecoveryCore` 只认 `hasActiveTask`，把「state=inProgress、isPaused=false、hasResumeAction=true」的在跑行落入 `pausedRestartRequired`；`DownloadPanel` 因此显示暂停文案、进度条却走 `appAccent`。修复：存在活动 `resumeAction` 或 `hasActiveTask` 的在跑行归为 `transferring`（不改变暂停/断点/恢复语义）。新增 harness 用例与 `download-tab-switch` E2E 断言；harness **8559/0**，定向回归 `download-tab-switch` 8/8、`download-recovery` 14/14、`download-resume` 8/8（新封闭实例单跑，`download-recovery` 会把 `rustEngineDisabled` 留在同实例）、`download-queue` 7/7 + `download-queue-restart` 8/8 全过。文件本身正常，属显示状态修正。


- **更新后每次输入一次钥匙串密码**：`securityd` 日志证实每次应用内替换后出现 `ACL partition mismatch`（client cdhash 每次构建变化），用户点“始终允许”只记录当次 cdhash。根因是自签 `Desire Local Signing` 无 Team ID，macOS 26 的 keychain partition 绑定 cdhash；新增 `UpdateSigningPolicyCore`（同叶子/同 Team/自签→Apple Team `F8JZTX6J52` 过渡/旧自签回滚）供 v0.9.37 自签桥梁版接受后续 Apple 签名更新；需用新生成的 Apple Development 证书签 v0.9.38 起版本。详见 `docs/SIGNING.md` 与 harness **8559/0**。


- **标签很多时新开标签不在可见范围**：顶部标签栏水平滚动视图加 `ScrollViewReader` + pill 位置/视口宽度偏好，仅在选中 pill 越出可视区时滚动到居中（避免点可见标签时无故跳动），新标签/切换/恢复均跟随；垂直标签栏完整列表与窄窗图标列同样滚动到选中项。Debug 构建通过。


### 15.5 发版记录（2026-12-18）

- 用户明确说「发」。`scripts/release-gates.sh 0.9.37` 在 main（`98ca6f1d`）执行并提交回执 **`e8723af4`**：`releaseBuild=passed`（增量 Release 构建零警告）、`smoke=passed` 48/48，其余闸门按默认 skipped。
- `scripts/release.sh 0.9.37` 从 main 创建并推送 `release/v0.9.37`，冻结提交 **`bf2ce175`**（版本 0.9.37 / 构建 **678**；CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8559/0**（本地化 9113 键、What's New 43 条最新 0.9.37、静态闸门全过）、`scripts/check-rust.sh`（fmt/clippy/test）全过。
- 签名使用旧稳定自签身份的 `~/.config/desire-signing/env.sh`（`Desire Local Signing`，root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）作为 v0.9.36→v0.9.37 桥梁；新 Apple Development 证书已导出到 `~/.config/desire-signing/apple-env.sh`（Team `F8JZTX6J52`，identity SHA-1 `5080CCBB…`），留给 v0.9.38 起切换以消除每次更新后的钥匙串授权。
- `release-local.sh` 双架构 Release 构建各 0 警告、签名、打包并上传/回验：arm64 `Desire-v0.9.37-macos-arm64.zip` **74,427,482 B** SHA-256 `1802eaa8ab80a2f9098063e5cddf207dfb3aaa5f55efd961c7d1f90a48897ccf`；x86_64 `Desire-v0.9.37-macos-x86_64.zip` **78,072,102 B** SHA-256 `e0581dbc2fa3362762541bc61dd1c94ecdb88e7fbd730ad6041f13ffbfb0ba68`；`SHASUMS256.txt` **195 B** SHA-256 `e8fc959d27db8c7f14f853671a6455bb0771c3cd2d3c130bf7e32c87398ab246`；`rollout.json` **35 B** SHA-256 `3d722a45850359c34116912bf3eb38a4229141d8545008f2a38a3c731e9f157c`。远端 digest 与本地/本地校验三方一致，arm64/x86_64 解包版本与架构通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）。
- tag `v0.9.37` → `bf2ce175d7970e4aa5d3260a70527bfa913f36ff`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.37 ；`release/v0.9.37` 已 ff 合回 main 并推送；发版后 docs 回填（本文件/ROADMAP/README/BACKLOG/AGENT-HISTORY）与清理见下。
- 发版包含实施后的三项补充修复：WebKit 活动下载误标已暂停 `9166546b`、标签栏大量标签自动滚动到选中项 `98ca6f1d`、更新签名身份过渡策略 `a1879f17`；未改 `/Applications/Desire.app`，已清理隔离偏好域 `me.siwi.Desire.automation` 与测试临时目录。
