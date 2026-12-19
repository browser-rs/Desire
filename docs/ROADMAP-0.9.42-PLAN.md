# v0.9.42 规划稿（2026-12-19）—— 查得清 · 带得走 · 收得回

> **状态**：**规划中（待用户过目/确认）**。基线：`main` / `2bb2df29`（v0.9.41 已发版，tag `v0.9.41` → `b53e610b` / 构建 **682**；闸门回执 `2d2b85ae`，harness **9068/0**，本地化 **9739** 键，What's New **47** 个版本记录最新 0.9.41，双架构 Release 各 0 警告）。本轮规划在 `feat/v0.9.42` 分支，仅新增规划与索引文档；**未改产品代码、未构建/未跑测试、未推送、未发版**。发版沿用 Apple Development 签名（Team `F8JZTX6J52`，`~/.config/desire-signing/apple-env.sh`），闸门/发版按既有 `release-gates.sh` + `release.sh` 本地双架构流程。
> **主题**：八个产品主题全部覆盖，每主题一项：**⑧ 运营 P-14（P0 旗舰，发布审计包导出与独立核验）+ ① 浏览器 B-13（过滤订阅更新历史与回滚）+ ② Agent A-13（模型服务档案健康检查与连接诊断）+ ③ 融合 F-13（DPP 选择器健康回归对比与自包含审核包）+ ④ 自动化 W-14（待跑队列来源级暂停与按来源取消）+ ⑤ VideoPro V-14（混音方案跨项目迁移包）+ ⑥ ImagePro I-13（`.desimage` 工程整理副本）+ ⑦ 办公 O-15（Office 批注/修订/宏清理副本）**。
> **参考与取项**：承接 [ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §12.3 候补池、[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) 及对各主题源码的重新 grep/读码复核（见各项 §N.2）。历史分析报告（`ANALYSIS-*`、`IMPROVEMENT-ANALYSIS-*`、`OPERATIONS-*`）只作取项方向辅助参考，不是事实结论或范围约束；合理候选不因本版未取而丢弃，继续留在候补池按迭代完善。
> **核实先于规划**：已逐项核对现有实现，避免重复造能力：报告包导出/核验已有 `PromotionReportArchiveService`/`PromotionReportPackVerifyCore`、Studio 回执导出已有 `DPPStudioReceiptExportService`、过滤订阅清单迁移已有 `FilterListManifestCore`/`FilterListStore.manifestExportEntries`、模型档案连接测试已有 `AIConnectivity.probeChat`（仅当前/草稿）、选择器健康证据已有 F-12、全局队列暂停已有 W-10、混音方案已有 V-03、`.desimage` 原子保存/恢复/备份历史已有 I-08/I-09、Office 文档属性脱敏已有 O-14、备份历史已有 O-12/O-13、DOCX 单条批注删除/简单修订 accept/reject 已有。本版只补“跨快照/跨项目/跨来源/审计/清理副本”的真实缺口，不重复既有 Store/格式。
> **不做**：不新增同步域或后端 19 域白名单变更；不新增 Agent 工具名（`toolDefs` 保持 351，不改 `agent-eval` 用例数）；不新增 Rust 提取器/sidecar 命令；不做真实平台登录/公开动作/联网自动巡检（E2E 只用 loopback 假端点/本地文件）；不改 Office/VideoPro/ImagePro 底层渲染/编码/合成引擎；不原地清理或覆盖用户源文件/源工程；不重开 App Sandbox；不新增后台轮询；不触碰 `/Applications/Desire.app`、不要求前台/授权窗/守屏。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-14** 运营发布审计包导出与独立核验 | P0 旗舰，承接 P-09/P-10/P-13/OPS-2/3 | M–L | `PromotionPublicationAuditCore/Service/Sheet` + 发布 attempt 快照脱敏审计包（不含正文/标题）/manifest/校验/桥/快照 |
| ① 浏览器基础 | **B-13** 过滤订阅更新历史与回滚 | 承接 B-04、`FilterListStore`、`FilterListManifestCore` | M | `FilterListHistoryCore` + 原始规则历史（每列表 3 代）+ 差异预览/确认回滚/更新前快照/桥/Sheet/快照 |
| ② Agent 基础 | **A-13** 模型服务档案健康检查与连接诊断 | 承接 A-10、`AIConnectivity`、fallback/bypass | M | `ModelProfileHealthCore/Store/Service/Sheet` + 非密钥配置指纹 + 分类结果/延迟/角色（active/fallback/bypass）+ 桥/快照 |
| ③ 融合 | **F-13** DPP 选择器健康回归对比与自包含审核包 | 承接 F-11/F-12、`DPPStudioValidationCore` | M–L | `DPPSelectorHealthDiffCore` + `DPPAdapterCheckupCore/Service` + 快照 diff/审核包导出与独立核验（只读） |
| ④ 自动化 | **W-14** 待跑队列来源级暂停与按来源取消 | 承接 W-09～W-13、`BackgroundAgentRunner` | M | `ResidentQueueSourceControlCore` + 来源暂停集合（持久化）+ enqueue/等待者放行闸门 + 批量取消（确认）/桥/UI/快照 |
| ⑤ VideoPro | **V-14** 混音方案跨项目迁移包 | 承接 V-03 `VideoMixSnapshotCore` | M | `VideoMixTransferCore/Service` + `desire-video-mix/1` JSON 包 + 按名/类型轨道映射预览 + rename/skip/replace + 一步 undo/桥/Sheet/快照 |
| ⑥ ImagePro | **I-13** `.desimage` 工程整理副本 | 承接 I-07/I-08/I-09/I-12 | M | `ImageProjectCompactCore/Service/Sheet` + 只读孤儿文件预览 + 仅复制 manifest/被引用图层与蒙版到新包 + 回读校验/桥/快照 |
| ⑦ 办公能力 | **O-15** Office 批注/修订/宏清理副本 | 承接 O-12/O-13/O-14、DOCX/PPTX 现有补丁器 | M–L | `OfficeCleanupCore/Service/Sheet` + DOCX 批注/修订（accept 或 reject）/宏、PPTX 旧式批注/宏、XLSX 宏清理；源只读输出新文件/回读校验/桥/快照 |

### 0.2 范围守卫与容量裁剪

- **必做**：八主题各一项；P-14 为 P0 旗舰；每项含 Foundation-only Core（尽量进 harness）、定向 E2E、相关回归、三语/AX、桥文档/快照；共享文件按项拆 hunk 单独提交。
- **容量不足裁剪顺序（固定、不半交）**：`O-15 → I-13 → V-14 → W-14 → F-13 → A-13 → B-13 → P-14`。P-14 除非第 0 天核验失败，否则不裁；被裁条目整项顺延到候补池并在 §14 记录，不留下半截桥/半截 UI/半截迁移。
- **明确不做**：不改变同步域/后端白名单；不新增 Agent 工具名；不新增 Rust 提取器（保留 `scripts/check-rust.sh`）；不把审计/审核包变成自动执行/自动恢复通道；不清理/改写源文件、源工程、源过滤列表；不写密钥/正文/页面值/网络响应体到新历史或导出包；不引入真实平台动作、自动升级/自动回滚/后台轮询。
- **数据安全**：所有新增持久字段 Optional + 手写 `decodeIfPresent`/`encodeIfPresent`（过滤历史 meta、模型健康记录、队列来源暂停偏好、混音迁移包新旧兼容等）；安全/清理/另存类输出必须新文件、临时写+回读/`unzip -t`/校验后原子移入，失败清理，不覆盖源；覆盖已有输出必须显式 `overwrite:true`/`confirm:true`。

### 0.3 已拍板/默认决策（未获回复时按默认执行）

- **D1（范围与提交）**：八主题八项各一项；每项独立 commit；共享文件（`AutomationServer.swift`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、docs 等）按项拆 hunk，不把无关改动捆一起。
- **D2（P-14 审计包）**：只从现有 `PromotionPublicationStore.attempts` 生成；**包内绝不包含 title/body/密码/Cookie/请求头/完整 origin 路径**；只保留状态/时间/hash/远程编号/公开 URL 清洗值/ledger 摘要；默认按 `createdAt` 过滤最近 30 天、可选账号；不改变 attempt/journal/审批/发布链；导出生成不可变目录 + `manifest.json`，verify 只读。
- **D3（B-13 过滤历史）**：每次替换前保留原始 ABP 文本快照（最多每列表 3 代，单版本 ≤8MB，存储 `StorageRoot/filter-history/<list-id>/<entry-id>/`，原子目录写）；回滚必须 `confirm:true` 且先用临时 identifier 编译候选，失败零改动；回滚前再快照当前为 `before-rollback`；回滚刷新 `lastUpdated` 避免 7 天自动更新立刻覆盖；不保存编译后 JSON 副本（只存原始规则文本与 meta）。
- **D4（A-13 健康检查）**：只显式触发（UI/bridge），不后台轮询；默认并发 3、单档 8s 超时（可调 1–30s）；只存最近一次结果与**非密钥配置指纹**（endpoint 做哈希，不存明文；不存 API key/header 值/响应体），篡改/过期/删除档案后标 stale 并忽略/清理；不改 active/fallback/bypass 配置、不自动切换、不发聊天请求之外的写操作。检查请求复用 `AIConnectivity` 的请求构造/流式判通语义。
- **D5（F-13 健康 diff/审核包）**：diff 只在同一适配器的两份健康快照之间做（默认 previous-fresh → latest-fresh，可显式选快照 ID），按 target `path` 对齐；状态严重度 `visible < hidden < ambiguous < missing < invalid`，仅输出脱敏字段与聚合变化；审核包导出不自动升级/执行适配器，verify 只读；不保存页面正文/输入值/rect/URL query/原始错误文本；包含 adapter.json 仅供审核，不触发安装。
- **D6（W-14 来源控制）**：`sourceKey` 来自 W-13（可选，无 key 条目不参与来源控制）；**来源暂停 = 新入队拒 `source-paused` + 已排队条目不被启动，但不取消/不停止运行中、不影响其它来源**；全局暂停/排序/取消/claim/容量 50 规则不变；来源暂停集合本机偏好持久化（最多 64 个，键 ≤128 无控制字符）；按来源批量取消需 `confirm:true`，只取消当前可取消项，运行中/活跃异主 claim 跳过并计数；恢复来源即唤醒等待者。
- **D7（V-14 混音迁移）**：导出 `desire-video-mix/1` JSON 包（扩展名 `.dvmix` 或 `.json` 均可，内容以 schema 为准），只含方案/轨道描述符（名称/类型/顺序/增益/静音/独奏），不含媒体路径/片段/音频；导入预览按名称+类型唯一映射轨道，支持 `rename`（默认）/`skip`/`replace`（需确认）；应用只添加/更新混音方案（最多 12），一次 commit/一步 undo，不改当前轨道设置、不动未知 opaque 条目；计划 10 分钟过期/重读校验。
- **D8（I-13 整理副本）**：只复制 manifest + manifest 期望的图层/蒙版文件，跳过其它未引用文件；源包只读不改；新输出包必须通过 exact 校验与图层/蒙版可解码校验；默认不覆盖已有输出，`overwrite:true` 仅允许替换已有合法 `.desimage` 目录（临时替换、失败回滚）；源内含符号链接/缺失期望文件拒绝。
- **D9（O-15 清理副本）**：只处理 `.docx/.pptx/.xlsx`；DOCX 支持清批注 + 修订（`accept`/`reject` 二选一 + 复杂修订跳过警告）+ 移除 VBA 宏部件；PPTX 支持清旧式批注 + 宏（遇到现代 threaded comments 时 `removeComments` 拒绝 `unsupported-modern-comments`，仅清宏可用）；XLSX 本版仅支持清宏；输出必须新文件，保留正文/未编辑部件，临时重打包+`unzip -t`+回读校验后原子移入；不改源/`.bak`/历史。
- **D10（验证与发版）**：功能落地时跑自身定向 E2E + 相关回归 + harness；不每项全量 190/agent-eval；发版由用户明确说「发」后按 `docs/VERSION-PLANNING.md` §5 执行 `release-gates.sh` + `release.sh` 本地双架构；构建/发版期间不改仓库不并发测试。

### 0.4 开放问题（不阻塞按默认开工）

1. P-14 审计包是否需要可选包含标题（默认**否**，只留 contentHash）；本版默认严格不含标题/正文。
2. B-13 历史保留 3 代是否调整（默认 3；按磁盘占用后续可改偏好）；本地自定义列表历史仅来自重新编译前快照。
3. A-13 是否把健康结果写入导出报告（默认为本地状态 + 桥/Sheet，不单独做审计包）；超时默认 8s。
4. F-13 审核包是否包含完整 adapter.json（默认**包含**，另附 manifest 哈希；只读不安装）。
5. W-14 来源暂停是否阻塞已排队项启动（默认**阻塞且保留**，恢复后继续；不是删除队列）。
6. V-14 冲突默认策略 `rename`（与模型档案/图像预设导入一致）；`replace` 需确认并保留已有方案 ID。
7. I-13 是否在无孤儿文件时也允许另存整理副本（默认允许，返回 `alreadyCompact:true` 与新副本）。
8. O-15 是否清理批注/修订/宏时保留数字签名说明（默认保留宏以外内容，清理可能使签名失效，回执写 `signature-invalidated` 警告，不做签名修复）。

---

## 1. ⑧ 运营 P-14：运营发布审计包导出与独立核验（P0 旗舰，M–L）

### 1.1 用户场景

运营负责人/合规/团队交接需要证明“哪个账号在什么时候创建了哪条发布审阅、是否最终提交、结果状态/回执对象 ID/失败或 unknown 原因/是否被节奏护栏拦截”，并能把这组证据发给同事或归档后独立核验未被改动。当前本地 `PromotionPublicationStore` journal 保存 100 条尝试，但只能通过桥/面板查看当前 attempt，不能按时间范围/账号导出不可变审计包，也没有独立校验包完整性的入口；直接用现有 `/promotion/publications` 还会带出标题（`publicationJSON` 的 `title`）。同时用户不能把正文贴进审计材料。

### 1.2 现状依据（2026-12-19 `main` `2bb2df29` 复核）

- **EXISTS**：`PromotionPublicationAttempt` 已有 `id/accountID/postID/origin/username/title/body/categoryID/bindingHash/contentHash/createdAt/state/updatedAt/submittedAt/code/approvedUntil/ledger/remotePostID/remoteTopicID/verifiedURL/jobID`（`Features/Promotion/PromotionPublicationAttempt.swift:3-31`）；`PromotionPublicationStore` 以 `storage/promotion.publications.local.json` 落盘，单文件最多 100 条（`PromotionPublicationStore.swift:10-17`，`PromotionPublicationCore.swift:5-6`）；`create`/`approveAndSubmit`/`reconcile` 维护状态与 ledger（`PromotionPublicationStore.swift:78-125,143-233`）；`PromotionPublicationSheet` 只展示当前 attempt 的审批/核对动作（`PromotionPublicationSheet.swift:5-103`）。
- **EXISTS（可复用模式）**：周报归档与交付包已实现同目录新文件夹 + 临时目录 + 逐文件回读 + `manifest.json`（`PromotionReportArchiveService.swift:138-232`）；报告包已实现只读 manifest/schema/字节/SHA 核验（`PromotionReportPackVerifyCore.swift:10-13,61-...`）；Studio 回执导出实现临时目录+回读+manifest 验证（`DPPStudioReceiptExportService.swift:26-109`）。
- **MISSING**：无 publication audit 的纯逻辑导出/校验 Core、无 `GET/POST /promotion/publications/audit*`、无审计 Sheet、无 `promotionpublicationaudit` 快照；`AutomationServer+PromotionPublication.publicationJSON` 当前暴露 `title`（`App/AutomationServer+PromotionPublication.swift:5-30`），尚无脱敏审计输出。现有桥 `/promotion/publications`（`AutomationServer.swift:1265`）只返回全量 attempts，无日期/账号过滤、无包校验。

### 1.3 设计契约

**新增 Foundation-only `Features/Promotion/PromotionPublicationAuditCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum PromotionPublicationAuditCore {
    static let schema = "promotion-publication-audit/1"
    static let manifestSchema = "promotion-publication-audit-pack/1"
    static let maxEntries = 100
    static let maxDateRangeDays = 366
    static let maxAuditBytes = 2 * 1024 * 1024
    static let maxMarkdownBytes = 2 * 1024 * 1024
    static let maxManifestBytes = 64 * 1024
    static let maxIssues = 50

    struct Entry: Codable, Equatable, Sendable {
        var attemptID: UUID
        var accountID: UUID
        var postID: UUID
        var username: String
        var origin: String            // 仅 scheme://host[:port]，无路径/查询
        var categoryID: Int
        var contentHash: String
        var bindingHash: String
        var state: String
        var code: String?
        var createdAt: Date
        var updatedAt: Date
        var submittedAt: Date?
        var approvedUntil: Date?
        var remotePostID: Int?
        var remoteTopicID: Int?
        var verifiedURL: String?      // 去 userinfo/query/fragment，长度 ≤512
        var ledgerStatus: String?
        var ledgerCallID: String?
        var ledgerUpdatedAt: Date?
        var jobID: UUID?
    }

    struct Summary: Codable, Equatable, Sendable {
        var total: Int
        var byState: [String: Int]
        var verified: Int
        var outcomeUnknown: Int
        var pendingModeration: Int
        var rejected: Int
        var invalidated: Int
        var needsApproval: Int
        var ledgerByStatus: [String: Int]
    }

    struct Audit: Codable, Equatable, Sendable {
        var schema: String
        var generatedAt: Date
        var periodStart: Date
        var periodEnd: Date
        var accountID: UUID?
        var redaction: String          // "no-body-no-title-no-secrets"
        var summary: Summary
        var entries: [Entry]
    }

    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidPeriod = "invalid-period"
        case noAttempts = "no-attempts"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }

    static func sanitizedOrigin(_ raw: String) -> String
    static func sanitizedURL(_ raw: String?) -> String?
    static func entries(from attempts: [PromotionPublicationAttempt],
                         periodStart: Date, periodEnd: Date,
                         accountID: UUID? = nil) -> [Entry]
    static func summary(_ entries: [Entry]) -> Summary
    static func makeAudit(entries: [Entry], periodStart: Date, periodEnd: Date,
                          accountID: UUID?, now: Date) -> Audit?
    static func auditJSON(_ audit: Audit) -> Data?   // sortedKeys, withoutEscapingSlashes
    static func auditMarkdown(_ audit: Audit) -> Data?
    static func entriesSHA256(_ entries: [Entry]) -> String  // canonical JSON 哈希
}
```

- 过滤：`entryCreatedAt` 取 `createdAt`；`periodStart <= createdAt < periodEnd`；区间必须 `periodStart < periodEnd` 且跨度 ≤366 天；`accountID` 可选精确过滤；最多 100 条；无条目 → `no-attempts`；`entries` 按 `createdAt` 升序、同时间按 `attemptID` 字符串稳定排序。
- 脱敏硬约束：`Entry` 结构本身没有 `title`/`body`/账号 Cookie/header/密钥字段；`origin` 只保留 `scheme://host[:port]`（去掉用户信息、路径、查询、fragment），`verifiedURL` 同样剥离 query/fragment/凭据并截到 512；`code` 保留稳定错误码（不含上游响应原文）；`bindingHash`/`contentHash` 保留已有哈希；`jobID` 只留 UUID。`auditMarkdown` 用固定列：时间/账号(短 ID 或 username)/状态/code/remote IDs/ledger；不含正文。
- 导出包：`PublicationAudit-<UTC yyyyMMdd-HHmmss>/` 内含：
  - `audit.json`（`Audit` schema + entries + summary）
  - `audit.md`（人类可读摘要，表格最多 100 行）
  - `manifest.json`（`manifestSchema`，`schema`、`generatedAt`、`entryCount`、`entriesSHA256`、`files:[{path,bytes,sha256}]`，文件固定 `audit.json`/`audit.md`，总额 ≤`maxManifestBytes`）
  - 约束：不能覆盖已有目录；父目录必须存在；临时目录 `.PublicationAudit-<...>.tmp-<uuid>` 写完后逐文件回读校验 manifest/hash/schema 再原子改名；失败清理临时目录。
- 校验 Core：`verify(manifestData:auditData:markdownData:extraFiles:) -> VerifyReport`（或 service 读文件后调用纯逻辑）：校验 manifest schema/字段/entryCount 与 audit summary 一致、`entriesSHA256` 重算一致、文件字节/哈希、audit schema、entries 排序/脱敏字段（若发现意外 `title`/`body` key 直接失败 `forbidden-field`）、额外文件只报 warning `extra-files`；issue 最多 50 条，错误使用稳定 code：`invalid-manifest`、`unsupported-schema`、`missing-file`、`bytes-mismatch`、`sha-mismatch`、`entries-sha-mismatch`、`count-mismatch`、`forbidden-field`、`invalid-json`、`extra-files`。
- Service `PromotionPublicationAuditService`（`@MainActor` 或仅文件 IO 小逻辑）：读取 `PromotionPublicationStore.shared.attempts` 生成条目；`export(directory:from:to:accountID:now:)`；`verify(path:)` 只读目录（解析前检查目录/隐藏文件/额外文件；不写任何文件）。
- 桥端点（`AutomationServer+PromotionPublicationAudit.swift` + `AutomationServer.swift` ep/routes）：
  - `GET /promotion/publications/audit/preview` `from?/to?/accountID?`（默认最近 30 天；返回 `{ok, periodStart, periodEnd, entryCount, summary, redaction}`，只读、无正文）
  - `POST /promotion/publications/audit/export` `{directory:string, from?:number(epoch), to?:number, accountID?:uuid}`；成功 `{ok, folderPath, manifestPath, entryCount, summary, bytes, files:[{path,bytes,sha256}]}`；失败 `{ok:false, code, error:"Error: <code>"}`
  - `POST /promotion/publications/audit/verify` `{path:string}`；成功 `{ok, entryCount, summary, entriesSHA256, warnings, issues}`；失败同样带 `ok:false, code/issues`（verify 失败仍返回 `ok:false` + `issues`）。
  - 路由登记到 ep 文档、`docs/BRIDGE.md`、`tests/targeted.json`。
- UI：`PromotionPublicationAuditSheet`（SwiftUI）从 `PromotionAccountManagementPanel` 顶部按钮 `Publication Audit…` 打开；顶部标题“Publication Audit” + 说明“Exported packs never include post body, title, cookies or keys.”；日期范围 `from`/`to`（默认最近 30 天，DatePicker），账号 Picker（All Accounts / 各账号名）；只读预览卡片显示 attempt 数、状态计数（verified/unknown/pending/rejected/invalidated/needs approval）、ledger 计数；`Export…` 按钮调 `NSOpenPanel` 选父目录→调用 service→显示生成文件夹/文件数/字节/哈希；`Verify Pack…` 选择目录→显示验证结果/issue 列表（最多 50）。状态用 `@State`，不写 store。AX ID：`ops.audit.sheet`、`ops.audit.from`、`ops.audit.to`、`ops.audit.account`、`ops.audit.preview`、`ops.audit.export`、`ops.audit.verify`、`ops.audit.result`、`ops.audit.issues`。新增 `PromotionPublicationAuditFixtureView` 快照 `promotionpublicationaudit`（固定 6 条摘要/验证成功与失败示例）。

### 1.4 状态机、真值表与错误码

| 条件 | 行为/结果 |
|---|---|
| `from/to` 缺省 | 最近 30 天（`to=now`，`from=now-30d`） |
| `from >= to` 或跨度 >366d | `invalid-period`，零写 |
| 过滤后 0 条 | `no-attempts`，不创建目录 |
| 已有同名输出目录 | `output-exists`，零写 |
| 父目录不存在/不是目录 | `invalid-input`（`directory` 必需） |
| 导出写入临时失败 | 清临时目录，`write-failed` |
| 临时包回读/manifest 校验失败 | 清临时目录，`verification-failed` |
| verify 目录缺 `manifest.json`/`audit.json`/`audit.md` | `ok:false`，`missing-file` issue |
| verify manifest/文件哈希不匹配 | `ok:false`，`sha-mismatch`/`bytes-mismatch`/`entries-sha-mismatch` |
| verify 包内出现 `title`/`body`/`cookie` 等 forbidden key | `ok:false`，`forbidden-field` |
| verify 额外文件 | `ok:true`（若无错误）+ warning `extra-files` |
| 导出/校验过程 | `PromotionPublicationStore`/attempts/ledger/发布状态零修改；不触发任何网络/平台动作 |

### 1.5 UI 线框

```
┌─ Publication Audit ───────────────────────────────────────────┐
│ [说明] Exported packs never include post body, title, cookies │
│ From [2026-11-19 ▾]  To [2026-12-19 ▾]  Account [All ▾]       │
│ ┌ Preview ───────────────────────────────────────────────────┐ │
│ │ 12 attempts · verified 7 · unknown 1 · pending 1 · ...    │ │
│ │ ledger: completed 6 · started 0 · unknown 1                │ │
│ └────────────────────────────────────────────────────────────┘ │
│ [Export Audit Pack…]  [Verify Pack…]	                         │
│ Result: PublicationAudit-20261219-143000 · 4 files · 8.4 KB   │
│ Verify: PASS (warnings 0) / issues list (severity/code/path)  │
│                                            [Close]             │
└────────────────────────────────────────────────────────────────┘
```

### 1.6 性能与安全预算

- 最多 100 条 attempts；audit.json/markdown 生成/解析单次 < 200ms（纯值+字符串拼接）；文件写入限 2MB/包，临时目录清理失败不影响源；导出包不写日志中的正文/标题；日志只记条目数/字节/输出目录路径。
- 安全：不把 `title`/`body` 写入 manifest/audit；`Entry` 结构无字段可意外编码；verify 对 JSON 逐 key 扫描 forbidden keys；不跟随符号链接输出/输入；不覆盖已有目录；不改 journal/attempt/ledger；不产生任何公开动作。

### 1.7 实现拆解与验收矩阵

- Core：`PromotionPublicationAuditCore.swift` 进 `tests/run.sh` + `tests/main.swift` 新增 `testPromotionPublicationAuditCore`：period/filter/order/summary/state counts/origin+URL 清洗/forbidden key/entriesSHA 稳定/verify 篡改检测/manifest 校验。
- Service：`PromotionPublicationAuditService.swift` 实现导出、verify、目录创建/回滚/权限/额外文件。
- UI/桥：`PromotionPublicationAuditSheet.swift` + `AutomationServer+PromotionPublicationAudit.swift` + ep/routes/snapshot fixture/三语/AX。
- 定向 E2E：`tests/promotion-publication-audit-e2e.py`（targeted `promotion-publication-audit`）：fixture 创建/审批/失败/unknown/rejected/needsApproval 状态；预览过滤/计数；导出目录结构与 manifest 哈希；包内 sentinel 标题/正文/敏感字段不出现；verify 正常/缺文件/改字节/坏 schema/forbidden key/额外文件 warning；输出冲突/坏 period；不改 attempts/journal；`promotionpublicationaudit` 快照 PNG；目标 ≥18 项。
- 回归：`promotion-publication`、`promotion-receipt-revocation`、`promotion-report-snapshot`、`promotion-report-pack-verify`、`promotion-cadence`、`promotion-accounts`。
- 风险/回退：导出失败不影响发布 journal；verify 误报可用宽限 `extra-files` 仅 warning；若审计格式需要新增字段只增不改 schema 版本。

### 1.8 风险与回退

- 误把正文/标题/凭据写入：`Entry` 字段白名单 + forbidden-field 校验 + E2E sentinel；导出仅从已持久化 attempts 读取，不重新读取页面/Keychain。
- 包被篡改误判通过：manifest 覆盖两文件字节/SHA + entriesSHA + 重新计算 summary；verify 每次读盘重算，绝不缓存结果。
- 性能/磁盘：100 条上限、2MB 上限、无网络；失败目录清理；不触碰源 journal。
- 兼容：审计 schema 新文件，不影响旧 attempt JSON；`submittedAt` 等 Optional 已兼容。

---

## 2. ① 浏览器 B-13：过滤订阅更新历史与回滚（M）

### 2.1 用户场景

社区过滤列表每 7 天自动更新；某次上游更新误杀正常站点、规则编译掉大量规则或出现坏规则时，用户需要看这台机器上该订阅之前保存的版本（时间/规则数/字节/来源），预览相对当前的变化并确认回滚，回滚失败不能把当前可用列表弄坏；自动更新失败/网络异常不能留下半更新状态或破坏历史。当前 `FilterListStore` 更新时直接覆盖 `filters/<id>.txt` 并替换 canonical compiled identifier，没有版本历史或回滚入口；过滤订阅清单迁移仅覆盖“订阅清单配置”，不保存原始规则版本。

### 2.2 现状依据（2026-12-19 `main` `2bb2df29` 复核）

- **EXISTS**：`FilterListStore` 维护内置/自定义 URL/本地列表，7 天 `updateInterval`、主源+镜像尝试、HTML/空列表拦截、编译 sanitize 回退、安装/移除到 controller（`Features/ContentBlocking/FilterListStore.swift:15,45-64,221-253,582-645,662-790`）；原始规则写 `StorageRoot/filters/<id>.txt`（`:798-802`），`compile` 直接按 canonical identifier 删除/重编译（`:728-766`）；`FilterListCore` 有名称/URL/本地文本上限（`FilterListCore.swift:7-9,75-112`）。
- **EXISTS（可复用/需区分）**：过滤订阅清单预览/应用与事务回滚已有 `FilterListManifestCore`（`FilterListManifestCore.swift:6-12,149-260,338-370`）；桥 `/filters`、`/filters/manifest`、`/filters/custom`、`/filters/refresh` 已存在（`AutomationServer.swift:1038-1046`）。
- **MISSING**：无 `FilterListHistoryCore`/目录/回滚 API/UI；`rawFileURL` 当前仅单文件，`updateList`/`fetchAndCompile` 直接覆盖（`:641,590-600`）；无历史 diff/确认恢复/失败回滚；`_filters` panel 无 History 入口。

### 2.3 设计契约

**新增 Foundation-only `Features/ContentBlocking/FilterListHistoryCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum FilterListHistoryCore {
    static let maxVersionsPerList = 3
    static let maxRawBytes = 8 * 1024 * 1024
    static let maxSampleLines = 40
    static let maxHistoryTotalBytes = 64 * 1024 * 1024

    struct VersionMeta: Codable, Equatable, Sendable {
        var id: String                 // backup-<UTC yyyyMMdd-HHmmss>-<uuid8>
        var capturedAt: Date
        var reason: String             // update | before-rollback
        var sourceHost: String
        var bytes: Int
        var lineCount: Int
        var ruleLineCount: Int         // 非空非注释行数
        var sha256: String
        var ruleCount: Int?            // 编译后规则数（来自旧 meta）
    }

    struct HistoryFailure: Error, Equatable, Sendable {
        // invalid-id / invalid-meta / content-too-large / invalid-utf8 / ...
    }

    enum RestorePhase: String, Equatable, Sendable { case probe, saveCurrent, install, verify }
    struct DiffSummary: Equatable, Sendable {
        var addedRules: Int
        var removedRules: Int
        var unchangedRules: Int
        var sampleAdded: [String]       // ≤maxSampleLines，仅规则行
        var sampleRemoved: [String]
        var truncated: Bool
    }

    static func validateID(_ raw: String) -> Bool      // 防路径穿越
    static func makeID(now: Date, uuid: UUID = UUID()) -> String
    static func parseID(_ raw: String) -> Date?
    static func sha256Hex(_ data: Data) -> String
    static func ruleLines(_ raw: String) -> [String]  // 去掉空行/注释（! 开头）且 trim
    static func rawStats(_ raw: String) -> (bytes: Int, lineCount: Int, ruleCount: Int)
    static func diff(current: String, version: String) -> DiffSummary  // 多重集行差异，线性；预览不保证顺序级 diff
    static func prune(_ versions: [VersionMeta], now: Date, totalBytes: Int) -> [String] // 只留最新 maxVersions 且总量预算；返回淘汰 ID
    static func validateMeta(_ meta: VersionMeta, raw: Data) -> Bool  // bytes/sha/大小/utf8
}
```

- 存储：`StorageRoot/filter-history/<listID>/<versionID>/{meta.json,rules.txt}`；版本写入走同父临时目录 `.tmp-<uuid>` → 写两文件并回读 bytes/sha 校验 → rename；`meta.json` 只含上述字段（无 API key/cookie/页面文本）；每列表最多 3 个有效版本，超出按 `capturedAt` 淘汰最旧；所有目录名/ID 通过 `validateID`；损坏/缺文件版本列 `valid:false`，不可恢复（`invalid-history`），不删除其它有效版本。
- 历史时机：
  1. `FilterListStore.updateList`/`fetchAndCompile` 成功写入新 raw 之前，对**旧 raw 文件**生成一个 `update` 快照（旧 raw 不存在或空则无需快照；相同 sha 不重复存）；快照失败返回 `history-write-failed`，**不覆盖旧 raw/canonical**（当前可用列表保持）；
  2. 恢复成功写入回滚前当前 raw 为 `before-rollback`（若当前 raw 合法且与目标不同）；
  3. 只有 `update`/`before-rollback` 两种原因；`update` 前旧 raw 快照的 `ruleCount` 从当前 `ListMeta` 取；不存编译 JSON 副本。
- 回滚事务（`FilterListStore.restoreFilterListHistory(id:entryID:confirm:now:)`）严格按阶段：
  1. `confirm == false` → `.failure("confirm-required")`，零读? 可先校验 ID；先校验 list 存在、entryID 合法、meta+content 存在且 sha/bytes/utf8 校验（不合法 `invalid-history`）；
  2. `updateTasks[id]?.cancel()` 并递增 `historyGeneration[id]`，让进行中的旧更新在 install 前检查 generation 丢弃；等待/取消不写状态；
  3. **probe compile**：用 `filterlist-<id>-restore-<uuid8>` 临时标识调用现有 `attempt`/sanitize 编译候选（不触碰 canonical/raw/controller）；失败删除 probe 返回 `compile-failed`，零改动；成功删除 probe；
  4. 若 `probe` 成功：保存当前 raw 为 `before-rollback` 历史（失败 `history-write-failed`，零改动）；原子写候选 raw 到 `rawFileURL(id)`（写失败 `write-failed`，可恢复旧 raw 内容，不编译/不安装）；
  5. 用 canonical identifier 编译候选（与现有 `compile` 同路径；因 probe 已成功，正常确定性成功）；若编译失败：尝试把旧 raw 写回并重编译旧 raw（best-effort），返回 `rollback-failed` 且内存 active 保持旧（不调用 install）；
  6. 成功后 `install`/`addEverywhere`/`markMeta(lastUpdated: now, ruleCount)`，清 `errorText`，列表状态 `ruleCount` 更新；返回 `{ok, id, entryID, ruleCount, restoredAt, backupHistoryID?}`；`lastUpdated=now` 避免 7 天内再次覆盖（用户可手动 Force Refresh）。
- 读取 API：`historyEntries(for id:) -> (valid:[VersionMeta], invalid:[InvalidEntry])`；桥 `GET /filters/history?id=` 返回 meta+valid/current 摘要；`GET /filters/history/diff?id=&entryID=` 只读 diff（不传 entryID 用上一条历史或当前？规定 entryID 必填；返回 added/removed/ruleCounts/samples，无原文正文全量）。
- 桥端点：
  - `GET /filters/history?id=<listID>` → `{ok,id,current:{bytes,lineCount,ruleLineCount,ruleCount,lastUpdated?},entries:[{id,capturedAt,capturedAtISO,reason,sourceHost,bytes,lineCount,ruleLineCount,ruleCount?,sha256,valid,errorCode?}],invalidCount}`
  - `GET /filters/history/diff?id=<listID>&entryID=<id>` → `{ok,entryID,summary:{addedRules,removedRules,unchangedRules,sampleAdded,sampleRemoved,truncated},currentRuleCount,versionRuleCount}`
  - `POST /filters/history/restore` `{id,entryID,confirm:true}` → `{ok,id,entryID,ruleCount,restoredAt,historyEntryID}`；失败 `{ok:false,code,error:"Error: <code>"}`
  - `POST /filters/history/clear` `{id,confirm:true}` → 删除该列表历史目录（不删 active raw/compiled/meta），返回 `{ok,removed}`
  - 原有 `/filters` 响应可增加 `historyCount`/`settings`（不改现有字段语义）；ep 与 `docs/BRIDGE.md`/targeted 登记。
- UI：`FilterListHistorySheet`：从 AdBlock/FilterList 列表行菜单 `History…` 打开；顶部列表名/当前规则数/更新时间；历史行显示时间、规则数、字节、原因、valid/invalid badge；选中行展示 diff 摘要（+N/−M 规则、sample 折叠/展开、截断提示），`Restore…` 按钮确认弹窗（说明只影响本列表规则，不删除当前 raw 备份；恢复前会保存当前为 before-rollback；失败保持当前）→ 调 store；`Clear History…` 确认清空历史；错误/回执行；AX ID `filter.history.sheet/list/row/diff/restore/clear/result`。新 `FilterListHistoryFixtureView` 快照 `filterlisthistory`。
- 目标/选择器：不新增工具名；仅桥/UI/Store。

### 2.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| 无历史 | entries=[]；不报错 |
| 更新成功且旧 raw 有效不同 | 新增 `update` 历史（保留最多 3），active/raw 换新 |
| 更新失败/候选 HTML/空/编译失败 | 原有 raw/active 不变；不产生新历史（或删除 pending 临时） |
| 历史条目 meta 丢/坏/hash 不符 | 列 `valid:false`，回滚 `invalid-history` |
| 回滚缺 confirm | `confirm-required`，零写 |
| 候选回滚规则编译失败 | `compile-failed`，canonical/active/raw 均不变 |
| 回滚保存当前历史失败 | `history-write-failed`，零写 |
| 回滚成功 | raw/canonical/controller 换旧版本，新增 `before-rollback` 历史，`lastUpdated=now` |
| 回滚时更新任务在跑 | cancel + generation 丢弃；旧回调不得覆盖恢复后的列表 |
| 用户重复刷新 | 每成功换版最多保留 3，淘汰最旧；相同内容不重复记录 |
| 清空历史 | 删历史目录；active/raw 保留 |
| 单版本 >8MB | 更新时跳过/不写历史并返回 `history-write-failed`（不覆盖旧 raw） |

错误码统一 `{ok:false, code, error:"Error: <code>"}`：`invalid-input`、`list-not-found`、`history-not-found`、`invalid-history`、`confirm-required`、`compile-failed`、`history-write-failed`、`write-failed`、`rollback-failed`。

### 2.5 UI 线框

```
┌─ Filter List History · EasyList China ─────────────────────────┐
│ Current: 52,140 rules · updated 2026-12-19 10:00 · raw 2.1 MB  │
│ ┌ 2026-12-19 10:00 · update · 52,140 rules · 2.1 MB · valid ┐  │
│ │ 2026-12-12 09:58 · update · 51,880 rules · valid          │  │
│ └ 2026-12-05 09:57 · update · 50,900 rules · invalid        ┘  │
│ Diff vs current: +412 / −268 rule lines (sample 12 shown)      │
│ [Restore This Version…]  [Clear History…]            [Close]   │
│ Confirm: Restore “2026-12-12…”? Current rules are saved first.  │
└────────────────────────────────────────────────────────────────┘
```

### 2.6 性能与安全预算

- 单版本原始文本 ≤8MB；3 代/列表；diff 在 `Task.detached(.utility)` 或 Core 后台计算，主线程只接收结果；更新读取/哈希/写历史不阻塞 UI（列表主 actor 只更新状态）；一次刷新文件 IO+哈希 ≤300ms（2MB 级别），diff/compile 允许异步；历史目录总量上限 64MB，超限 prune 最旧并记诊断日志。
- 安全：历史只含公开规则文本+meta，不含 cookie/登录态/页面内容；ID/路径防穿越（仅 `[a-z0-9-]`，前缀匹配）；临时目录原子 rename；不跟随 symlink；清空/回滚需确认；回滚不删除旧历史；不自动重试/自动回滚。

### 2.7 实现拆解与验收矩阵

- Core：`FilterListHistoryCore.swift` + harness `testFilterListHistoryCore`：ID 生成/校验/穿越拒绝、统计/规则行、diff 多重集与样本/截断、prune 3 代/总量、meta+raw 校验/坏 sha/坏 utf8。
- Store/Service：`FilterListHistoryService.swift`（存储目录、原子写、prune、导出目录映射、试编译 helper）或在 `FilterListStore` 内调用 core；`FilterListStore` 的 `fetchAndCompile/updateList/restore` 加 generation token 与历史 hook；`AdBlockPanel`/filter list 行加 History 入口；`FilterListHistorySheet`。
- 桥：`AutomationServer.swift` 新 ep/routes、`AutomationServer+FilterHistory.swift`；`docs/BRIDGE.md`；targeted `filter-list-history`。
- 定向 E2E `tests/filter-list-history-e2e.py`：本地 HTTP 假规则源（v1/v2/v3，有效 ABP 规则；可切 HTML/空/超限）添加自定义 URL 列表 → 刷新产生历史；diff 预览；回滚确认后规则数/状态/历史；缺 confirm/坏历史/坏 meta/坏 sha/编译失败（写坏规则历史手工构造）零改动；cleanup 清历史；重启后历史持久化；快照 `filterlisthistory` PNG；目标 ≥18 项；所有请求 loopback 假端点，不碰真实网络。
- 回归：`filter-list-manifest`、`filter-lists-custom`、`site-adblock`、`filter-lists`（如 registry 名不同以 `--list`/targeted 实际为准）。

### 2.8 风险与回退

- 回滚编译 canonical 失败：probe 先成功 + 旧 raw 保留 + best-effort 回滚；失败返回明确错误、不安装新 compiled（当前内存 active 保持旧）。
- WebKit 缓存与 canonical identifier：恢复后 canonical 与 raw 一致；重启从 canonical/raw 重载；不删其他列表。
- 自动更新并发：generation token 防止旧更新回写；`updateTasks` cancel；历史写入失败阻止覆盖旧 raw；不存编译 JSON 省磁盘。
- 已知边界：diff 只按规则行多重集统计（不声称顺序最小 diff）；本地列表仅在重编译前快照；不提供跨设备同步。

---

## 3. ② Agent A-13：模型服务档案健康检查与连接诊断（M）

### 3.1 用户场景

用户配置了多个模型服务档案（OpenAI/DeepSeek/自定义网关，可能还有 active/fallback/bypass 路由），当主服务报错或切换前想知道“哪些档案配置可用、哪些缺 Key、哪些端点超时/401/5xx、延迟多少、上次检查是否过期”，现在设置页只有当前/草稿的单个 `Test Connection`，逐行只有 Key 状态；没有批量检查、分类诊断、角色/过期标识、持久结果或桥/快照。此能力只做诊断，不自动切换/保存/改端点，不把密钥或响应体带出。

### 3.2 现状依据（2026-12-19 `main` `2bb2df29` 复核）

- **EXISTS**：`AIProviderProfile` 定义 `id/name/endpoint/model/modelList/headers/isBuiltin/apiFormat/keychainAccount/contextWindowTokens/updatedAt`（`Features/Agent/AIProviderProfile.swift:11-45`），`AgentPreferenceStore` 管理 profiles/activeProfileID/hasKeyByProfile/fallback/bypass/删除/Key 读取（`AgentPreferenceStore.swift:12-24,259,440-445,955`）；模型档案列表/activate/export/import/fallback/bypass 桥已存在（`AutomationServer.swift:965-989`）。
- **EXISTS（可复用/需区分）**：`AIConnectivity.probeChat` 已统一构造云端流式请求（OpenAI/Anthropic 端点补全、Bearer/x-api-key、opencode header、自定义 headers 过滤、HTTP 200 首行判通、错误响应最多 200 字回显；`AIConnectivity.swift:63-143`）；设置页 `testConnection()` 仅测当前或正在编辑的草稿档案（`AgentSettingsSection.swift:1974-2003`），`serviceRow` 只显示 Key 状态（`:1455-1543`）。
- **MISSING**：无批量 `ModelProfileHealthCore/Store/Service`、无健康结果分类/延迟/配置指纹/stale 概念、无健康桥端点与 Sheet/snapshot、无 active/fallback/bypass 角色摘要；`AIConnectivity` 返回展示字符串，不提供结构化代码/延迟/不泄漏响应体的健康结果。

### 3.3 设计契约

**新增 Foundation-only `Features/Agent/ModelProfileHealthCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum ModelProfileHealthCore {
    static let schemaVersion = 1
    static let maxProfiles = 64
    static let maxFileBytes = 128 * 1024
    static let defaultTimeout: TimeInterval = 8
    static let timeoutRange: ClosedRange<TimeInterval> = 1...30
    static let maxConcurrent = 3
    static let maxResponseDetail = 0        // 不保存响应体

    enum Category: String, Codable, Equatable, Sendable {
        case ok
        case missingKey = "missing-key"
        case invalidConfig = "invalid-config"
        case unauthorized = "unauthorized"        // 401/403
        case notFound = "not-found"              // 404
        case rateLimited = "rate-limited"        // 429
        case serverError = "server-error"        // 5xx
        case httpError = "http-error"            // 其他非 200
        case timeout
        case networkError = "network-error"
        case invalidResponse = "invalid-response"
        case unknown
    }

    struct ProfileSnapshot: Codable, Equatable, Sendable {
        var profileID: UUID
        var fingerprint: String          // SHA-256(非密钥配置)；不存 raw endpoint/headers/key
        var hasKey: Bool
        var category: Category
        var httpStatus: Int?
        var latencyMs: Int?
        var checkedAt: Date
    }

    struct File: Codable, Equatable, Sendable {
        var version: Int
        var profiles: [ProfileSnapshot]
    }

    struct ConfigIssue: Equatable, Sendable {
        var code: String                 // invalid-endpoint | missing-model | missing-key | reserved-header | duplicate-endpoint
        var profileID: UUID
    }

    static func fingerprint(profile: AIProviderProfile, hasKey: Bool) -> String
        // hash: apiFormat raw + full endpoint (hashed, never stored) + model +
        //       sorted header names (no values) + keychainAccount + hasKey
    static func configIssues(profile: AIProviderProfile, hasKey: Bool) -> [ConfigIssue]
    static func classify(httpStatus: Int?) -> Category
    static func classify(error: Error) -> Category   // timeout vs network vs invalid response
    static func prune(_ profiles: [ProfileSnapshot], existingIDs: Set<UUID>?) -> [ProfileSnapshot]
    static func summary(_ snapshots: [ProfileSnapshot]) -> [String: Int]
    static func bridgeJSON(_ snapshot: ProfileSnapshot, profile: AIProviderProfile,
                           hasKey: Bool, activeID: UUID?, fallbackID: UUID?, bypassID: UUID?,
                           now: Date = Date()) -> [String: Any]
}
```

- 配置指纹：用 `CryptoKit.SHA256`；输入按固定顺序长度分隔（类似 `PromotionPublicationCore.hash`）：`format.rawValue`, 原始 endpoint（**整段参与哈希但不落盘**，避免 query/token/路径差异被误判同一配置且不显示原文）, model, headers **键名排序**（不取 value）, keychainAccount, `hasKey ? "1" : "0"`；不包含 profile.name（改名不应失配）或 `updatedAt`；不存任何密钥/header 值/响应体。指纹变化 → 旧结果 `stale:true`；读取时不把旧结果当当前成功。Key 读取只走非交互路径（`AgentPreferenceStore.loadAPIKey(profileID:interactive:false)`/已缓存 `hasKeyByProfile`，见 `AgentPreferenceStore.swift:667,699`），不弹系统授权窗、不写入/修改 Keychain。
- 配置校验（无需网络）：空/非法 URL/非 http(s) → `invalid-endpoint`；model 空 → `missing-model`；`hasKey == false` → `missing-key`（运行检查时不发请求，分类 `missing-key`）；`headers` 含 `authorization`/`content-type`（Anthropic 含 `x-api-key`/`anthropic-version`）→ 仅 warning `reserved-header`；两个 profile 同 endpoint+model 且都启用？→ warning `duplicate-endpoint`（仅摘要，不阻断检查）。
- 健康检查行为：只对通过基本配置校验的 profile 发一次最小流式 chat 探针（复用/抽取 `AIConnectivity` 的请求构造逻辑，OpenAI/Anthropic 端点补全、自定义 headers 过滤；`max_tokens=10`；HTTP 200 收到首行即 `ok`，不等生成完成）；记录 `latencyMs`（从请求开始到首行/响应/错误）；不保存上游响应体/错误原文；分类：HTTP 401/403 `unauthorized`、404 `not-found`、429 `rate-limited`、5xx `server-error`、其他非 200 `http-error`、超时 `timeout`、连接失败 `network-error`、响应非 HTTP/空行 `invalid-response`。请求超时 `timeout` 1–30s（默认 8s），并发最多 3（任务组/队列），总上限 32 个 profile/次；检查中再次调用 → `check-in-progress`。检查不修改 profile/active/fallback/bypass/Keychain/同步域。
- 存储：`StorageRoot/model-health.json`（`File` schema v1）原子写 + `.bak`；只保留 ≤64 条，按 `profileID` 去重（新覆盖旧），profiles 删除/同步移除后由 snapshot 过滤/保存时 prune；坏 JSON/未知 version → `loadWarning="corrupt-model-health"`，不阻断设置/聊天，下次检查覆盖重写；`profiles` 文件仅在显式启动检查后写。
- 桥端点（`AutomationServer+ModelProfileHealth.swift` + `AutomationServer.swift`）：
  - `GET /ai/profiles/health`（只读，无网络/无 Keychain 明文）：`{ok,results:[{profileID,name,host,model,format,hasKey,active,fallback,bypass,fingerprint,checkedAt?,checkedAtISO?,category?,httpStatus?,latencyMs?,stale}],summary:{...},loadWarning?}`；未检查过的 profile 返回 `category:"unchecked"`/`stale:false`（不伪造 ok）。
  - `POST /ai/profiles/health/check` `{profileIDs?:[uuid], timeoutSeconds?:double (1-30 default 8)}`：显式触发；成功 `{ok,checked,results:[...],summary,startedAt,finishedAt}`；失败 `{ok:false,code,error:"Error: <code>"}`；未知 ID → `profile-not-found`；空 profileIDs/未配置 → `profiles-empty`；并发中 → `check-in-progress`。响应绝不含 API key/header value/上游正文。
  - 不新增 toolDefs；ep/BRIDGE/targeted 登记；新 `ModelProfileHealthSheet` fixture 快照 `modelprofilehealth`。
- UI：`ModelProfileHealthSheet`：设置页模型服务区标题旁 `Check Services…` 按钮打开；顶部说明“只测试连通性，不切换当前/备用/旁路服务，不保存密钥或响应内容。”；表头/行：角色 badge（Active/Fallback/Bypass/—）、名称、host · model、Key badge、结果 badge（OK / Missing key / Unauthorized / Timeout / Server 500 / Stale / Unchecked）、latency、last checked、单行 `Check`；顶部 `Check All`、关闭；检查中进度/禁用按钮；错误/notice；AX ID `agent.health.sheet/checkAll/row/check/result`；snapshot `modelprofilehealth`。

### 3.4 状态机、真值表与错误码

| 条件 | 结果/分类 |
|---|---|
| 未检查过 | `unchecked`，不显示成功/失败 |
| 指纹与档案当前配置不一致 | 旧结果显示 `stale:true`；`Check All` 重新检查 |
| `hasKey=false` | 不发网络，分类 `missing-key`（latency nil） |
| 非法 endpoint/空 model | 不发网络，分类 `invalid-config`（service 结果附 configIssues 摘要/桥 validation） |
| HTTP 200 且收到流首行 | `ok`，记录 latency |
| HTTP 401/403 | `unauthorized` + status |
| HTTP 404 | `not-found` |
| HTTP 429 | `rate-limited` |
| HTTP 5xx | `server-error` |
| 其他非 200 | `http-error` + status |
| 超时 | `timeout` |
| 连接失败/DNS/TLS | `network-error` |
| 响应非 HTTP/流为空 | `invalid-response` |
| 并发检查进行中 | `check-in-progress`，不改已有结果 |
| 检查结束 | 只写 `model-health.json`，不改 profiles/active/fallback/bypass/Keychain/同步 |
| 坏 health 文件 | loadWarning=`corrupt-model-health`，可重新检查覆盖 |

错误码：`invalid-input`、`profiles-empty`、`profile-not-found`、`check-in-progress`、`write-failed`（持久化失败时结果仍可返回内存？规定：写盘失败返回 `{ok:false,code:"write-failed"}` 但检查结果不污染旧存储；或返回结果+warning？选 `write-failed` 不改旧文件，检查本身无副作用）。

### 3.5 UI 线框

```
┌─ Model Service Health ─────────────────────────────────────────┐
│ Checks connectivity only. Never switches services or shows keys.│
│ [Check All]                                   [Close]           │
│ ● Active  OpenAI         host · gpt-4o     Key ✓  OK 182 ms 10:02│
│ ○ Fallback DeepSeek      host · deepseek   Key ✓  Timeout     — │
│ ○ —       My gateway     host · model      Key ✗  Missing key — │
│ ○ —       Old endpoint   host · model      Key ✓  Unauthorized  │
│ Footer: 4 profiles · last check 10:02 · checking…               │
└────────────────────────────────────────────────────────────────┘
```

### 3.6 性能与安全预算

- 单次最多 32 个档案（超出取前 32/显式 profileIDs 上限 32），并发 3，单超时 ≤30s（默认 8）；检查不阻塞主线程（async、请求异步），主 actor 只聚合；每个请求仅 `max_tokens=10` 最小消息，流式首行即停；结果文件 ≤128KB，64 条上限，原子写+.bak。
- 安全：不存/不返回 key、header 值、上游响应正文、完整 endpoint 明文（仅 host 展示 + hash 指纹）；只支持已配置 profile，不用任意 URL 接口；不自动后台检查；不改变 active/fallback/bypass/Keychain/同步；不写 profile updatedAt；检查因用户显式操作/封闭测试触发。

### 3.7 实现拆解与验收矩阵

- Core：`ModelProfileHealthCore.swift` 进 harness + `testModelProfileHealthCore`：fingerprint 忽略改名/header 值变化、对 endpoint/model/format/header 名/key 有无敏感；config issues；HTTP 状态/错误分类；prune 64/未知 ID；bridgeJSON 不含 endpoint/header/key；summary。
- Service/Store：`AIConnectivity` 抽出可测试的 `probeChatOutcome`/请求构造（保持 `probeChat` 原字符串语义兼容）；`ModelProfileHealthService.swift` 批量并发/超时/分类/防并发/只读 profile/Keychain 读取；`ModelProfileHealthStore.swift` 持久化/损坏降级/删除 profile hook（AgentPreferenceStore.deleteProfile 调 remove）。
- UI/桥：`ModelProfileHealthSheet.swift`、`AgentSettingsSection` 入口、`AutomationServer+ModelProfileHealth.swift`、ep/routes/BRIDGE/fixture `modelprofilehealth`/三语/AX。
- 定向 E2E `tests/model-profile-health-e2e.py`（targeted `model-profile-health`）：loopback 假 OpenAI/Anthropic HTTP server（200 流式首行、401、500、慢响应超时、无响应）、通过 `/ai/profiles` 建 5 个档案（含无 key、坏 endpoint、自定义 header）；`GET health` 未检查/字段齐全；`POST check` 分类/延迟/active/fallback/bypass 标记；无 key 不发请求（server 计数 0）；请求 body 形状/headers 正确且响应无密钥/响应 sentinel；并发检查/未知 ID 错误；重启后结果持久化但改 endpoint 后 stale；删除 profile 清结果；检查前后 active/fallback/bypass/profiles 字节不变；`modelprofilehealth` 快照 PNG；目标 ≥18 项。
- 回归：`model-profile-portable`、`model-pin`、`profile-offscreen`/settings 相关、`agent-settings`?（以实际 registry 为准）。

### 3.8 风险与回退

- 请求构造漂移：抽公共构造函数/保持 `probeChat` wrapper，回归现有 Test Connection/模型请求测试；探测只读。
- 密钥泄漏：只传内存 key 到请求，不写日志/响应/文件；指纹不含 header value；E2E 哨兵扫描。
- 慢端点/并发：超时/并发/数量硬上限；异步不阻塞主线程；检查进行中禁用/拒绝重复；失败不影响聊天/设置。
- 兼容：`model-health.json` 新文件独立；坏文件仅 warning；旧 profile 缺 apiFormat 按 openai 处理。

---

## 4. ③ 融合 F-13：DPP 选择器健康回归对比与自包含审核包（M–L）

### 4.1 用户场景

站点改版后适配器选择器可能由可见变缺失/歧义/无效；F-12 只保存脱敏快照并展示单条详情，用户需要知道“相对上次正常预览，哪些选择器新坏了、哪些恢复了、计数怎么变”，并能导出一个包含适配器定义、校验摘要、最近健康快照与回归 diff 的自包含审核包发给适配器作者/团队复核；收到审核包时应能只读核验完整性和内容一致性，绝不自动安装/升级/执行适配器。当前 `DPPSelectorHealthSheet` 只列快照卡片；`DPPAdapterHistoryDiffCore` 比较适配器历史版本；`DPPStudioReceiptExportService` 只导出 Studio 执行回执，不包含选择器健康/适配器定义。

### 4.2 现状依据（2026-12-19 `main` `2bb2df29` 复核）

- **EXISTS**：`DPPSelectorHealthCore` 定义快照/目标证据/计数/append/prune/latestFresh/canonicalFingerprint/bridgeJSON（`Features/Agent/PageProtocol/DPPSelectorHealthCore.swift:7-209`）；`DPPSelectorHealthStore` 记录显式预览（仅已安装匹配指纹）并保存 `StorageRoot/dpp/selector-health.json`（`DPPSelectorHealthStore.swift:71-105`）；`DPPSelectorHealthSheet` 展示快照列表与目标状态（`DPPSelectorHealthSheet.swift:4-89`）；桥 `GET /dpp/adapters/selector-health`、`POST .../clear` 已存在（`App/AutomationServer+DPPSelectorHealth.swift:14-57`）；`DPPAdapterHistoryDiffCore/Service` 比较历史适配器（`DPPAdapterHistoryDiffService.swift:32-113`）；`DPPStudioReceiptExportService` 提供新目录/临时/回读/manifest 导出模式（`DPPStudioReceiptExportService.swift:26-109`）；`DPPStudioValidationCore.validate` 生成校验报告（`DPPStudioValidationCore.swift`）。
- **MISSING**：`DPPSelectorHealthCore` 无快照间 diff/回归汇总；无选择器健康审核包 schema/导出/verify；`DPPSelectorHealthSheet` 无基线/当前选择/导出/验证入口；桥无 diff/checkup 端点；无 `dppadaptercheckup` 快照。

### 4.3 设计契约

**A. Foundation-only `Features/Agent/PageProtocol/DPPSelectorHealthDiffCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum DPPSelectorHealthDiffCore {
    static let severityOrder: [String] = ["visible", "hidden", "ambiguous", "missing", "invalid"]
    static let maxChanges = 200
    struct Change: Codable, Equatable, Sendable {
        var path: String
        var role: String
        var selector: String
        var fromState: String?
        var toState: String?
        var fromCount: Int?
        var toCount: Int?
        var fromVisible: Int?
        var toVisible: Int?
        var direction: String        // appeared | disappeared | regressed | improved | changed
        var severity: String         // info | warning | error
    }
    struct Summary: Codable, Equatable, Sendable {
        var appeared: Int
        var disappeared: Int
        var regressed: Int
        var improved: Int
        var changed: Int
        var newMissing: Int
        var newInvalid: Int
        var newAmbiguous: Int
        var recovered: Int
        var visibleDelta: Int
        var truncated: Bool
    }
    struct Report: Codable, Equatable, Sendable {
        var adapterName: String
        var baselineID: UUID
        var currentID: UUID
        var baselineCapturedAt: Date
        var currentCapturedAt: Date
        var baselineFingerprint: String
        var currentFingerprint: String
        var fingerprintChanged: Bool
        var summary: Summary
        var changes: [Change]
    }
    static func compare(adapterName: String, baseline: Snapshot, current: Snapshot) -> Report
    static func stabilityOf(_ state: String) -> Int   // visible0 hidden1 ambiguous2 missing3 invalid4
    static func bridgeJSON(_ report: Report) -> [String: Any]
}
```

- 对齐键：target `path`（每快照内若重复 path 取首个并计 warning `duplicate-path`；不存在的旧/新 path 生成 appeared/disappeared）；状态方向：新状态严重度 > 旧 → `regressed`，< → `improved`，相等但 count/visible 变 → `changed`；仅新快照有 → `appeared`（严重度 >=ambiguous 算 warning/error 并按状态计入 newMissing/newInvalid/newAmbiguous），仅旧有 → `disappeared`（按旧状态计 recovered? 消失不等于恢复，单列 disappeared）。visibility/count 数字变化不改变方向时 `changed`。
- 默认基线/当前选择：`DPPSelectorHealthStore.entries(for: name)` 最新序；`current = latest fresh`；`baseline = 次新的 fresh 快照`（优先同指纹；若无同指纹但存在旧快照，可选 `fingerprintChanged:true` 并仍允许对比，UI 显示提示）；不足 2 个可比较快照返回 `no-baseline`。`maxChanges=200`，截断 `truncated`；不包含 rect/URL/页面文本/原始错误。
- **B. Foundation-only `DPPAdapterCheckupCore.swift`（进 `tests/run.sh`）**
  - schema `"dpp-adapter-checkup/1"`；pack schema `"dpp-adapter-checkup-pack/1"`；上限：`maxAdapterBytes=1MB`、`maxHealthEntries=10`、`maxAuditBytes=2MB`、`maxMarkdownBytes=2MB`、`maxManifestBytes=64KB`、`maxIssues=50`。
  - `Checkup` JSON：`{schema, generatedAt, adapter:{name,version?,hosts,pathPrefixes,notes?,opsVersion?,protocolBody}, validation:{valid,errors,warnings,errorsCount,warningsCount}, health:{snapshots:[Snapshot]（复用 F-12 Codable 脱敏结构，全部 ≤10 条按时间倒序）, latestFingerprint?}, diff:{available:Bool, report?:Report}, summary:{targetCount,states:[...],healthCount,newMissing,newInvalid,recovered}}`；**不包含** adapter `sourceURL` 查询/用户信息（脱敏 origin 或省略）、签名私钥/密钥、页面文本/输入值/rect/URL query/完整错误文本；`protocolBody` 保留原适配器定义（仅公开定义，供审核；若含下载规则也随 adapter 字段白名单序列化，保持与 DPPAdapter 可解码字段一致）。
  - `makeCheckup(adapter: DPPAdapter, validation: Report, entries: [Snapshot], baselineID/currentID?)` 纯逻辑；`checkupMarkdown`；`validateForExport` 校验大小/字段/versions/ids；`verifyPack(manifestData:checkupData:markdownData:adapterData:extraFiles:)` 校验 manifest schema/文件字节/SHA/checkup schema/摘要一致/无 forbidden key/额外文件 warning，返回 `{ok, issued: [Issue], adapterName?, generatedAt?, summary?}`。
  - 导出包目录 `DPPAdapterCheckup-<sanitizedName>-<UTC yyyyMMdd-HHmmss>/`（名只能安全字符/截断 40）；文件：`adapter.json`、`checkup.json`、`checkup.md`、`manifest.json`（files 固定 3 个、`checkupDigest`/entrySHA 可选）；目标目录父存在/不存在冲突 `output-exists`；临时目录读取校验后 rename；任何错误清理。
  - Service `DPPAdapterCheckupService`：`export(directory:name:)` 读取已安装适配器、验证报告、health entries、最新 diff（无 baseline 时 diff.available=false / code no-baseline 写入 summary 不阻断导出）；`verify(path:)` 只读；绝不写适配器/历史/健康存储。
  - 桥端点：
    - `GET /dpp/adapters/selector-health/diff?name=<adapter>&baseline=<id?>&current=<id?>`：返回 `{ok, adapterName, baseline:{id,capturedAtISO,fingerprint}, current:{...}, fingerprintChanged, summary, changes:[...], truncated}`；无足够快照 `{ok:false, code:"no-baseline"}`；未知适配器/快照 `adapter-not-found`/`snapshot-not-found`；不传 id 默认最新/次新 fresh（同指纹优先）。
    - `POST /dpp/adapters/checkup/export` `{name:string, directory:string}` → 生成包返回 `{ok, folderPath, manifestPath, adapterName, healthCount, hasDiff, files:[{path,bytes,sha256}]}`；错误 `invalid-input`、`adapter-not-found`、`output-exists`、`write-failed`、`verification-failed`、`checkup-too-large`。
    - `POST /dpp/adapters/checkup/verify` `{path:string}` → 只读 `{ok, adapterName?, generatedAt?, healthCount?, hasDiff?, warnings, issues}`；失败带 issues（`missing-file`/`bytes-mismatch`/`sha-mismatch`/`unsupported-schema`/`invalid-json`/`forbidden-field`/`count-mismatch`）。
  - UI：`DPPAdapterCheckupSheet`（或扩展 `DPPSelectorHealthSheet` 顶部按钮 `Adapter Checkup…` 打开独立 Sheet）：适配器名、hosts/path、validation 摘要、最近快照时间/选择器状态计数、diff 摘要（新增回归/恢复/计数变化列表最多 50 行）、`Export Checkup Pack…`（选父目录）与 `Verify Pack…`（选目录）；AX ID `dpp.checkup.sheet/export/verify/result/issues/diff`；`DPPSelectorHealthSheet` 底部新增 `View Checkup / Regression…` 按钮与当前/基线 Picker（默认自动）；新 fixture `DPPAdapterCheckupFixtureView` 快照 `dppadaptercheckup`；旧 `dppselectorhealth` 快照保持。
  - 目标 0-day：确认健康快照与 `DPPAdapter` Codable 稳定序列化/验证报告桥字段；检查包大小上限可被大 protocol 触发并明确拒绝（或可裁剪 health 目标数？按上限拒绝 `checkup-too-large`）。

### 4.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| <2 个同适配器快照 | diff `no-baseline`；审核包 `hasDiff=false` 仍可导出（或要求? 默认允许，摘要写 no-baseline） |
| 快照指纹不同 | diff 仍生成，`fingerprintChanged:true`/UI 提示；包 summary 标出 |
| selector 从 visible → missing | `regressed` + `newMissing` + severity error |
| missing → visible | `improved` + `recovered` + severity info |
| 新出现 target 且 missing/invalid/ambiguous | `appeared` + newMissing/newInvalid/newAmbiguous |
| 旧 target 不再出现 | `disappeared`（不冒充 recovered） |
| 仅 count/visibleCount 变且状态相同 | `changed`（非回归，severity info/warning） |
| 快照/目标超限 | LCS 截断 changes ≤200/truncated=true；导出 health 快照上限 10/目标 200 沿用 F-12 上限 |
| 审核包 schema/文件被篡改 | verify `ok:false` + issue；零写 |
| 包内出现页面文本/rect/query 等 forbidden key | verify `forbidden-field` |
| 导出同名目录存在 | `output-exists`，零写 |
| 现代? 不涉及 | 不触发适配器执行/安装/历史变更 |

错误码：`invalid-input`、`adapter-not-found`、`snapshot-not-found`、`no-baseline`（diff 专用）、`output-exists`、`write-failed`、`verification-failed`、`checkup-too-large`、`unsupported-schema`、`invalid-json`、`missing-file`、`bytes-mismatch`、`sha-mismatch`、`forbidden-field`、`count-mismatch`。

### 4.5 UI 线框

```
┌─ Adapter Checkup · demo ───────────────────────────────────────┐
│ Validation: valid 0 error · 1 warning · 2 hosts · /compose     │
│ Latest health: 2026-12-19 10:02 · visible 3 · missing 1 · ...  │
│ Regression vs 09:40:  +1 missing (views.list.item)  −1 recovered│
│ ┌ Changes ───────────────────────────────────────────────────┐ │
│ │ ERROR  views.list.item  visible→missing (.job-card→.card) │ │
│ │ INFO   views.list.fields.dup ambiguous→visible (.dup)     │ │
│ └────────────────────────────────────────────────────────────┘ │
│ [Export Checkup Pack…] [Verify Pack…]                 [Close]  │
│ Result: DPPAdapterCheckup-demo-20261219-100500 · manifest ✓   │
└────────────────────────────────────────────────────────────────┘
```

### 4.6 性能与安全预算

- 健康稳定快照 ≤10 条/适配器、目标 ≤200；diff 纯 O(targets) 哈希 map，<20ms；审核包总大小 ≤4MB（adapter ≤1MB、checkup ≤2MB、md ≤2MB，manifest ≤64KB），超限在构建/导出阶段拒绝；导出临时目录写回读校验，单次 ≤300ms 级（不含用户目录 IO）。
- 安全：只读 store/adapter/health；报告/审核包字段白名单，不包含页面文本/输入值/rect/URL query/完整错误文本/签名私钥；adapter sourceURL 去查询/凭据；verify 不安装、不修改任何 store；输出路径拒绝符号链接/已存在目录/不可写；不新增网络/自动触发。

### 4.7 实现拆解与验收矩阵

- Core：`DPPSelectorHealthDiffCore.swift`、`DPPAdapterCheckupCore.swift` 进 SOURCES/harness：compare 状态/方向/计数/截断/指纹变化/缺失 baseline；checkup make/encode/markdown/校验/forbidden key/hash/manifest verify；`testDPPSelectorHealthDiffCore`、`testDPPAdapterCheckupCore`。
- Store/Service/UI/桥：`DPPAdapterCheckupService.swift`；`DPPAdapterCheckupSheet.swift`；`DPPSelectorHealthSheet` 增加 diff/checkup 入口；`AutomationServer+DPPAdapterCheckup.swift` + ep/routes/BRIDGE/targeted；新 fixture/snapshot `dppadaptercheckup`；三语/AX。
- 定向 E2E `tests/dpp-adapter-checkup-e2e.py`（targeted `dpp-adapter-checkup`）：安装适配器 + fixture 页，预览记录 snapshot A（visible/hidden/ambiguous/missing/invalid），改变 DOM（移除/重复/隐藏）再预览 B；`/selector-health/diff` 检查 regressed/recovered/new counts/指纹；导出审核包→目录/文件/manifest/hash→verify 通过；篡改 checkup/文件/缺文件/坏 schema/注入 forbidden key → verify 失败；包不含页面哨兵文本/输入值/URL query/rect；导出冲突/不存在 adapter 错误；适配器/健康文件不变；`dppadaptercheckup` 快照 PNG；目标 ≥18 项。
- 回归：`dpp-selector-health`、`dpp-studio-preview`、`dpp-studio-trial`、`dpp-adapter-history`、`dpp-adapter-history-diff`、`dpp-studio-receipt-export`。

### 4.8 风险与回退

- 审核包体积：adapter 大/健康多 → 明确上限拒绝并提示；如实际需要后续加裁剪选项，不在首版静默丢字段。
- 回归判定主观性：severity/方向规则固定并文档化；状态相同仅计数变化不标 regression；disappeared 不冒充 recovered。
- 安全：包包含 adapter 定义属公开配置但可能含用户自定义 notes/loginURL；主定义/notes 白名单处理，URL 剥离 query；verify 只读；不执行/不安装。
- 兼容：F-12 健康文件/schema/桥完全不变，新 diff/checkup 仅附加；旧快照缺字段不会导致 diff 崩溃（使用安全解码）。

---

## 5. ④ 自动化 W-14：待跑队列来源级暂停与按来源取消（M）

### 5.1 用户场景

定时任务/feed/webhook/后台事件某单一来源可能连续产生噪音或失败任务；W-13 已有 pending 同源去重与每来源 5 条上限，但用户若想“先暂停这个来源，不要它再入队也不要它已排队的条目启动，但不影响其它来源，也不停止正在运行的任务”，目前只能全局暂停队列（牵连所有来源）或逐条取消；同时需要按来源一次取消剩余可取消项（不动运行中/活跃 claim）并在重启后保留来源暂停状态。当前 `ResidentQueueStore` 只有全局 `isPaused`，`BackgroundAgentRunner.waitForSlot/wakeQueueWaiters` 只检查全局暂停与槽位；`ResidentQueueSectionView` 只显示来源文本和全局暂停/清空。

### 5.2 现状依据（2026-12-19 `main` `2bb2df29` 复核）

- **EXISTS**：`ResidentQueueStore.Entry` 已有可选 `sourceKey/dedupeKey`（`Features/Jobs/ResidentQueueStore.swift:27-82`），`enqueue` 用 `ResidentQueueDedupeCore.decide` 做 duplicate→queue-full→source-limit（`:106-138`，`ResidentQueueDedupeCore.swift`）；全局 `isPaused` 持久化 `jobs.residentQueuePaused`、只阻止出队（`ResidentQueueStore.swift:85-104`）；`cancel` 单条、`clearCancellable` 批量全队列（`:154-220`）；`BackgroundAgentRunner.waitForSlot`/`wakeQueueWaiters` 检查 `ResidentQueueControlCore.startDecision` 与队列顺序（`BackgroundAgentRunner.swift:85-156`）；`statusRows` 输出 sourceKey/dedupeKey（`ResidentQueueStore.swift:408-440`）；桥 `/resident/queue`、`/resident/queue/simulate` 等及 `residentqueuededupe` 快照/UI（`AutomationServer.swift:455-461`）。
- **MISSING**：无来源暂停集合/持久化/校验、无 `source-paused` 入队错误/决策分支、无按来源批量取消 API/UI/测试；等待者/runner 不识别来源暂停；来源暂停不随重启持久化；UI 来源行仅文本无控制。

### 5.3 设计契约

**新增 Foundation-only `Features/Jobs/ResidentQueueSourceControlCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum ResidentQueueSourceControlCore {
    static let maxPausedSources = 64
    static let sourceKeyMaxLength = ResidentQueueDedupeCore.sourceKeyMaxLength

    enum Decision: Equatable, Sendable {
        case start
        case waitPaused
        case waitSourcePaused
        case waitSlots
        case disabled
    }
    enum SourceError: String, Error, Equatable, Sendable {
        case invalidSource = "invalid-input"
        case tooManyPaused = "too-many-paused-sources"
        case sourcePaused = "source-paused"
    }
    struct Gate: Equatable, Sendable {
        var isPaused: Bool
        var isSourcePaused: Bool
        var isEnabled: Bool
        var runningCount: Int
        var maxConcurrent: Int
    }
    static func normalized(_ raw: String?) -> String?   // reuse rules trim/≤128/no control
    static func validatedPauseSet(_ raw: [String]) -> Result<[String], SourceError>
    static func decision(_ gate: Gate) -> Decision       // disabled > sourcePaused(wait-paused?优先级定义)
    static func cancelPlan(entryIDs: [UUID], claimed: [UUID: ClaimStateSnapshot]) -> CancelPlan
    // CancelPlan { cancellable:[UUID], skippedRunning:Int, skippedActive:Int, staleCleared:Int }
}
```

- 优先级/真值：`disabled` 最高（返回 disabled 不等待）；随后 `isPaused` → `waitPaused`；随后 `isSourcePaused` → `waitSourcePaused`；随后 `runningCount >= max(1,maxConcurrent)` → `waitSlots`；否则 `start`。来源暂停**不回退为取消**，暂停中的 waiter 保留并不断被尝试；恢复来源调用 `wakeQueueWaiters()` 按队列顺序启动；暂停期间其它来源 waiter 跳过暂停来源并可使用空闲槽位（不能因排在前方的暂停来源阻塞后面）。全局暂停继续优先于来源暂停（UI 可同时显示两个状态）。
- 入队顺序：`ResidentQueueStore.enqueue` 先 normalize sourceKey/dedupeKey；若 sourceKey 属于暂停集合 → `.failure(.sourcePaused)`（新 `EnqueueError` case），不改队列/不持久化；否则进入 W-13 `ResidentQueueDedupeCore.decide`（duplicate→queueFull→sourceLimit→enqueue）。无 sourceKey 不受来源暂停影响，保持旧全局行为。
- 来源暂停持久化：`ResidentQueueStore` 增加 `@Published private(set) var pausedSources: Set<String>`，偏好键 `jobs.residentQueuePausedSources`（`AppPrefs.defaults.stringArray`，读取时 `validatedPauseSet` 过滤非法/去重/排序，超过 64 保留排序前 64 并记诊断）；`setSourcePaused(sourceKey:paused:) -> Result<Void, SourceError>`：规范化非法 `invalid-input`；加新键且已满 64 → `too-many-paused-sources`；写偏好、发布状态、调用 `BackgroundAgentRunner.shared.wakeQueueWaiters()`（恢复）及 `ResidentJobCoordinator.shared.queuePauseChanged()`（需要时刷新协调器）；不改 entries/claims/global isPaused。删除/取消所有条目不清暂停集合（由用户显式恢复）。
- `BackgroundAgentRunner`：`waitForSlot(queueID:)` 读取该 queueID 对应 entry 的 `sourceKey`（若存在）判断 source paused，`ResidentQueueControlCore.startDecision` 扩展可选 sourcePaused 或直接委托 `ResidentQueueSourceControlCore.decision`；`waitForSlot` 循环需在 `waitSourcePaused` 时也挂 waiter（不返回 false；条目被删除才 false）；`wakeQueueWaiters` 按队列顺序遍历，遇到暂停来源 waiter 保留在 `remaining`（不消耗 start 配额），其余按 `decision` 决定启动/等待；`resume` 完成后唤醒满足者。`waitQueueWaiters`/暂停变化不会重复 resume 同一 waiter。
- 按来源取消：`ResidentQueueStore.cancelPending(sourceKey:confirm:now:) -> Result<BulkCancelResult, BulkCancelError>`：需 `confirm:true`（`confirm-required`），规范化/非空（`invalid-input`）；遍历 `entries` 中 `sourceKey == normalized` 的项，复用现有 claim 判定（running 永不取消、活跃异主 claim 跳过、stale claim 允许清理、过期损坏 claim 与 `clearCancellable` 同规则）；只从 `entries` 移除可取消项并清 claim 文件；一次 persist；返回 `{sourceKey, removed, skippedRunning, skippedActive, remainingForSource}`；不停止运行中任务；不删其它来源；不改 dedupe key 存储；唤醒 waiters。无匹配条目返回 `removed:0`（ok:true，不报错）。
- 桥（`AutomationServer+ResidentQueue.swift` + `AutomationServer.swift` ep/routes）：
  - `GET /resident/queue` 响应增加 `pausedSources:[sorted]`、`sourceCounts` 同源过滤不受影响；每行保留 sourceKey/dedupeKey；可加 `sourcePaused` bool（UI）。
  - `POST /resident/queue/source/pause` `{sourceKey:string, paused:bool}`：成功 `{ok, sourceKey, paused, pausedSources}`；错误 `invalid-input`、`too-many-paused-sources`；不要求 confirm（可随时恢复；暂停安全）。
  - `POST /resident/queue/source/cancel` `{sourceKey:string, confirm:true}`：成功 `{ok, sourceKey, removed, skippedRunning, skippedActive, remainingForSource, queue}`；缺 confirm `confirm-required`；错误 `invalid-input`。
  - `/resident/queue/simulate` 新增对 `source-paused` 的返回（code=`source-paused`，无写入）；`queued` 行继续不含 prompt；`/state`/bridge route 文档/ep/targeted 登记。
  - UI：`ResidentQueueSectionView` 来源摘要/行新增暂停 badge 与 `Pause Source`/`Resume Source` 按钮、`Cancel Pending Source…` 按钮（确认弹窗显示将取消 N 条、运行中/活跃 claim 会跳过）；连通用 `onToggleSourcePause`/`onCancelSource` 回调；快照 fixture `residentqueuesource`。
  - 新增错误码：`source-paused`、`too-many-paused-sources`、`confirm-required`、`invalid-input`。

### 5.4 状态机、真值表与错误码

| 条件 | 入队 | 已在队列等待者 | 运行中 |
|---|---|---|---|
| 全局暂停 | 允许入队（除非满/重复/上限/来源暂停） | 不启动（waitPaused） | 继续运行 |
| 来源暂停，新来源项 | 拒绝 `source-paused`，零写 | — | — |
| 来源暂停，已有 pending | 该源新入队拒绝 | 不启动（waitSourcePaused），保留在队列；其它来源可启动 | 继续运行；来源暂停不撤销 |
| 来源暂停 + 全局暂停 | 同上拒绝/保留 | 不启动（全局优先） | 继续 |
| 来源恢复 | 可入队 | 唤醒，按 priority/时间排序启动 | 不干扰 |
| 无 sourceKey 条目 | 不受来源暂停影响 | 正常启动 | 正常 |
| 暂停来源第 65 个 | `too-many-paused-sources`，集合不变 | — | — |
| 按来源取消缺 confirm | `confirm-required` | 队列/claim 不变 | 不变 |
| 按来源取消遇到 running/活跃 claim | — | 跳过并计数，不删 claim | 继续运行 |
| 取消 stale claim | 可清理并移除条目 | 唤醒 waiters | 不受影响 |
| 重启后 | 重新加载 pausedSources；仍拒绝/跳过 | 重启恢复队列按暂停集合继续 | checkpoint 语义不变 |

### 5.5 UI 线框

```
┌─ Jobs · Waiting Queue ─────────────────────────────────────────┐
│ 7 pending · cap 50 · pausedSources 1 [scheduled:weekly ●]       │
│ [Pause Queue] [Clear Queue]                                     │
│ scheduled:weekly  (paused)  [Resume] [Cancel Pending…]          │
│   • Background: weekly report  · pos 1 · source scheduled:weekly│
│ scheduled:other   (active)  [Pause] [Cancel Pending…]           │
│   • Background: other job     · pos 2 · queued                  │
└────────────────────────────────────────────────────────────────┘
```

### 5.6 性能与安全预算

- 队列 ≤50 条；来源集合 ≤64；启动/暂停/批量取消 O(entries + pausedSources) ≤ 50/64 常量级，主线程 <1ms 纯内存，持久化 AppPrefs 数组及时写；不新增文件 watcher/网络；不扫描磁盘；无 prompt 回显（响应行/错误不返回 prompt）。
- 安全：只允许规范化键（≤128、无控制字符/空白规范）；来源暂停不影响认证/审批/运行中任务；批量取消遵守 claim 安全规则不杀 running；不改任务状态/不删除作业台账；偏好键只存公开 sourceKey，不含 prompt/密钥。

### 5.7 实现拆解与验收矩阵

- Core：`ResidentQueueSourceControlCore.swift` 进 harness + `testResidentQueueSourceControlCore`：normalized/校验/异常控制字符/超长/暂停集合去重/上限 64；Gate 真值表（disabled/global/source/slots 优先顺序）；cancelPlan 对 running/active/stale/corrupt 判定；wakeOrder 跳过暂停来源且不阻塞其它来源（纯函数目标）。
- Store/Runner：`ResidentQueueStore` 暂停集合读写/`setSourcePaused`/`cancelPending`/`enqueue` 新错误/`statusRows` 来源状态；`BackgroundAgentRunner.waitForSlot/wakeQueueWaiters` 支持 sourcePaused；`ResidentQueueControlCore` 兼容（可委托新 Gate）；`ResidentQueueSectionView` 来源控制 UI/fixture；桥/`AutomationServer.swift` ep/routes/BRIDGE。
- 定向 E2E `tests/resident-queue-source-e2e.py`（targeted `resident-queue-source`）：封闭实例模拟队列条目（scheduled:weekly 两条、scheduled:other 一条）；暂停 weekly → payload pausedSources、每行 sourcePaused、模拟新 weekly 入队 `source-paused` 且队列计数不变、other 仍可入队/未被暂停；cancel weekly 缺 confirm→`confirm-required`；给 weekly 一条写 running claim → cancel 返回 removed/skippedRunning、running 条目保留；stale claim 可清；restart 后 pausedSources 持久化且新入队仍拒绝；resume 后可入队；超过 64 个暂停键错误；无 sourceKey 条目不受影响；`residentqueuesource` 快照 PNG；检查响应无 prompt sentinel；目标 ≥16 项。
- 回归：`resident-queue`、`resident-queue-control`、`resident-queue-pause`、`resident-queue-order`、`resident-queue-dedupe`、`resident-queue-takeover`。

### 5.8 风险与回退

- Runner 等待者死锁：`waitSourcePaused` 必须挂起在 waiters 且恢复/取消/删除时都 wake；E2E/回归 + 单元真值表；如果 runner 集成风险过大，可降级为“来源暂停只拦新入队 + 批量取消 + UI”，但需在 §14 记录偏差（不静默半交）。
- 暂停集合无限增长/坏偏好：上限 64、读取过滤非法、规范化；偏好损坏回退空集（不阻断启动）。
- 误取消运行中：复用 claim/cancel 判定并验证 running 拒绝；批量取消不直接清 claim active；stale/corrupt 规则与现有 `clearCancellable` 一致。
- 不新增任务引擎/调度器/审批；不改变 W-13 去重/来源 5 上限。

---

## 6. ⑤ VideoPro V-14：混音方案跨项目迁移包（M）

### 6.1 用户场景

用户在一个视频工程里调好了“Voice Lead”“Music Focus”等混音方案（轨道静音/独奏/增益），希望把选中的方案带到另一个工程/机器复用，不想复制整个工程或媒体；不同工程的轨道 UUID 不同，现有方案按 `trackID` 应用会全部 missing，不能跨项目直接复用。需要导出只含方案/轨道描述符的便携 JSON 包、在目标工程预览时按名称+类型匹配轨道、允许用户显式映射/冲突处理，并一次性加入目标工程（一步 undo），不改变当前播放/轨道设置、不包含媒体/片段/路径。

### 6.2 现状依据（2026-12-19 `main` `2bb2df29` 复核）

- **EXISTS**：`VideoMixSnapshot` 定义 `schemaVersion=1,id,name(≤60),createdAt,tracks:[VideoMixTrackState(trackID,muted,solo,gainDB)]`，编解码校验增益范围/名称（`Features/VideoPro/VideoMixSnapshot.swift:95-185`）；`VideoMixSnapshotCore` 支持 capture/save（上限 12、重名拒绝）/rename/remove/apply（按 track UUID 匹配，缺失轨计数、text 忽略；`VideoMixSnapshotCore.swift:7-10,53-206`）；`TimelineCore.Track` 有 `kind/name`（`TimelineCore.swift:123-126`）；`VideoEditorStore` mix 方法一次 `commit`/undo（`VideoEditorStore.swift:1245-1298`）；`VideoMixSnapshotsSheet` 有保存/应用/更新/重命名/删除 UI（`VideoMixSnapshotsSheet.swift:6-120,314-321`）；`VideoProjectPackCore` 有内容寻址/校验/remap 模式（`VideoProjectPackCore.swift:7-331`）。
- **MISSING**：无混音方案导出/导入 pack schema、无轨道描述符/跨项目映射、无预览 plan/冲突处理/apply API/UI/快照；现有 snapshot apply 只按 UUID，不能直接跨工程；`VideoMixSnapshotsSheet` 无 Export/Import 按钮。

### 6.3 设计契约

**新增 Foundation-only `Features/VideoPro/VideoMixTransferCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum VideoMixTransferCore {
    static let schema = "desire-video-mix/1"
    static let maxFileBytes = 1024 * 1024
    static let maxSnapshots = 12
    static let maxTracksPerSnapshot = 128
    static let maxInputBytes = 1024 * 1024
    static let maxPlanAge: TimeInterval = 600

    struct PortableTrack: Codable, Equatable, Sendable {
        var name: String             // 去控制字符/trim/≤128
        var kind: String             // "audio" | "video"
        var order: Int               // 该 kind 在工程中的序号（0 起，映射提示）
        var muted: Bool
        var solo: Bool
        var gainDB: Double
    }
    struct PortableSnapshot: Codable, Equatable, Sendable {
        var name: String
        var tracks: [PortableTrack]
    }
    struct Pack: Codable, Equatable, Sendable {
        var schema: String
        var exportedAt: Date
        var snapshots: [PortableSnapshot]
    }
    enum Failure: Error, Equatable, Sendable { ... }
    struct Mapping: Equatable, Sendable {
        var snapshotIndex: Int
        var trackIndex: Int
        var targetTrackID: UUID
    }
    struct PreviewTrack: Equatable, Sendable {
        var trackIndex: Int
        var portableName: String
        var kind: String
        var state: String            // matched-name | matched-index | ambiguous | unmatched | unsupported-kind
        var candidateTrackIDs: [UUID]
        var proposedTrackID: UUID?
    }
    struct PreviewSnapshot: Equatable, Sendable {
        var index: Int
        var name: String
        var status: String           // ready | mapping-required | name-conflict | too-many | invalid | empty
        var conflictExistingID: UUID?
        var tracks: [PreviewTrack]
    }
    struct Plan: Equatable, Sendable {
        var id: UUID
        var createdAt: Date
        var expiresAt: Date
        var packSHA256: String
        var snapshots: [PreviewSnapshot]
        var totalExisting: Int
    }
    enum ConflictPolicy: String, Sendable { case rename, skip, replace }

    static func portablePack(project: TimelineCore.Project, snapshotIDs: Set<UUID>,
                             now: Date = Date()) -> Result<Pack, Failure>
    static func encode(_ pack: Pack) -> Data?   // sortedKeys; no media paths
    static func decode(_ data: Data) -> Result<Pack, Failure> // max bytes/schema/limits/unique names/轨道范围/name 规范
    static func plan(pack: Pack, packSHA: String, project: TimelineCore.Project,
                     now: Date = Date()) -> Plan
    static func resolveMapping(_ track: PreviewTrack, choices: [UUID]) -> ...
    static func apply(project: TimelineCore.Project, pack: Pack, plan: Plan,
                      mappings: [Mapping], selectedIndices: Set<Int>,
                      policy: ConflictPolicy, confirmReplace: Bool,
                      now: Date = Date()) -> Result<ApplyResult, Failure>
    // ApplyResult { project, addedNames, renamedNames, replacedNames, skippedNames, mappedTracks:[UUID:UUID] }
}
```

- 导出：
  - 从当前打开 `TimelineCore.Project` 取选中 snapshot；为每个 snapshot track 找当前 project 对应 `TimelineCore.Track`（若项目轨道已删则跳过？现有 snapshot 可能有 missing track；导出前应剔除不存在 track 并 warning? 选择：只导出仍存在的 audio/video tracks；若全无轨道 -> snapshot empty 仍可导出？`PortableSnapshot.tracks` empty 允许? 导入无意义; 规定若某方案无有效轨道则导出拒绝 `empty-snapshot` 或跳过? 选跳过并返回? Simpler: export validates selected nonempty and each snapshot at least one existing audio/video track; otherwise `empty-snapshot` failure). `name` 规范化/长度 ≤60; 保留顺序按项目轨道顺序（audio/video only；text 不含）；`order` = 该 kind 在工程所有 tracks 中的 ordinal（0-based audio/video；用于索引 fallback）；不允许 `name` 空? 轨道 name 可能为空；规范化 `name` trim/控制字符→空则用 `Track <order+1>` 作为 portableName? Better include `name` as trimmed raw (may empty) + order; mapping by name only if non-empty; fallback by kind+order if unambiguous and names unusable/absent? Plan specify `PortableTrack.name` cleaned ≤128 (可空字符串), UI显示 fallback "Track #n"; matching:
      1. same kind + nonempty normalized name == target track normalized name: if exactly 1 → `matched-name`; if >1 → `ambiguous` with candidates.
      2. if no name match and kind+order exists unique in target and target track has same kind: propose `matched-index`? Cross-project track ordering could match but risky; make it **proposal** status `matched-index` requiring user confirm? UI can show proposed; apply accepts explicit mapping/proposed? Let's define `matched-index` only when no name matches and target has exactly one track of same kind at that ordinal and portable name is empty OR no same-name target? To avoid silently mismatching named tracks, use `matched-index` only if target same kind count equals source snapshot's kind count? Simpler: propose only for tracks with **empty portable name**; for named tracks no name match → `unmatched`. Good.
      3. target track kind differs/only text → `unsupported-kind`/unmatched.
    - 导出轨道描述符均属于当前工程实际轨道；重名 snapshots 不允许 (existing core prevents); pack schema check.
  - File: user chooses output path (default `<project.title>-mix.dvmix.json` or `.json`? Define `.json` file; document extension not required; service requires target `.json`? Avoid extension restriction for JSON pack? Existing model profile pack uses JSON path maybe .json; choose allow any file? Better require lastPathComponent non-empty and not directory, default `MixPack.json`; no overwrite; temp atomic write + readback decode verify; max 1MB; no media paths/URLs/track IDs in pack.
- 导入预览：
  - Service `VideoMixTransferService.plan(packPath:session/current store)` reads file ≤1MB, `decode`, computes `Plan` from target `VideoEditorStore.shared.project` (current open editor; require open session `no-session` or `file` target similar; maybe bridge accepts `session?`/`file?` like other video endpoints); plan stored in memory max 16 plans, 10min expiry; pack hash stored; target conflict detection: existing snapshot names (`case-insensitive?` use exact normalized whitespace? Use exact cleaned name like core) → PreviewSnapshot `name-conflict` with existingID; total existing + selected new > 12 → status `too-many` or apply rejects if exceed; snapshot selection in UI default all non-invalid/non-conflict? preview returns all; user picks.
  - Track mapping: preview includes candidate track IDs/name/kind/order? Preview JSON returns target track list? It can include `targetTracks:[{id,name,kind,order}]` maybe once top-level to map UI; not sensitive (project track names), okay. Each PreviewTrack shows proposedTrackID if matched-name or index; mapping-required if unambiguous absent? For each snapshot track with no proposed mapping → preview status `mapping-required` unless user supplies mapping or skips snapshot; maybe user can skip individual snapshot, but for included snapshot every track must map? Could allow unmapped tracks ignored with warning? Better strict: every exported track in selected snapshot must map to target track via proposed or explicit mapping; otherwise apply rejects `unmapped-track`/`mapping-required`. UI lets choose target track per source track (Picker audio/video target tracks) or skip snapshot. If a snapshot has empty tracks? decode rejects empty tracks? require at least 1 track per snapshot maybe.
  - Apply: inputs `planID`, `selectedIndices` (default all ready?), `mappings` explicit overrides, `policy` rename/skip/replace, `confirmReplace` (required if any replace/conflict? replace needs confirm true else `confirm-required`), `packSHA256` plan match; validates plan not expired (`plan-expired`), pack snapshot file? plan stores parsed pack in memory, preview file hash; apply by planID uses in-memory pack; maybe no need re-read path; plan expires. Validate selected snapshots:
    - statuses: skip invalid/too-many; for each selected: all tracks mapped to valid target track of same kind; explicit/proposed mapping validated against target track existence/kind; duplicate target track mapping in same snapshot? Allowed? Multiple source tracks to same target likely ambiguous; reject `mapping-conflict`.
    - name conflict: `rename` auto generates unique name appending " Imported"/" Imported 2" ≤60 (trim base), new UUID; `skip` skips snapshot; `replace` requires `confirmReplace:true`, replaces existing snapshot name preserving existingID/createdAt? Similar preset replace: preserve existing snapshot ID and createdAt? Existing snapshot replace update tracks & name; plan define preserve existing ID/createdAt and replace tracks with mapped states; still one commit; if existing opaque entry with same name? opaque not visible by name; ignore.
    - capacity: total valid snapshots after ops ≤12 else `too-many-snapshots` (preview marks too-many; apply rejects rather than silently skip? skip policy maybe still capacity; fail explicit).
    - build new snapshot states per selected portable snapshot using mapped `targetTrackID` from map; validate gains bounds/finite (already decode validated; revalidate target mapping); create `VideoMixSnapshot` new UUID/createdAt now (or preserve? new import new id; replace preserve existing id/createdAt); append at end preserving existing entries incl opaque (`VideoMixSnapshotCollection.entries`); if no changes (all skipped/replace identical?) return no change/no undo; else `VideoEditorStore` commit once (undo one); does not change current track mix or selection; update draft dirty as existing project edit? `VideoEditorStore.commit` likely marks draft changed; okay. Source project/file unchanged; no media access.
  - Could apply imported snapshots directly to current mix? No, only add snapshots; user can then Apply snapshot.
- UI `VideoMixPackSheet` or extend `VideoMixSnapshotsSheet`:
  - Add buttons `Export Selected…` (in snapshot sheet ellipsis/menu or header: selected snapshot only? Multi-select complicated; plan supports export all visible or selected list? Simpler `Export Pack…` exports **all** snapshots of current project; spec core supports selected IDs for bridge/tests. User wants selected maybe; UI sheet can show checkbox selection? Keep UI: `Export Mix Pack…` exports selected snapshot if selection exists? `VideoMixSnapshotsSheet` currently list single selected; add "Export All…" and row context "Export This…" maybe. Plan define export all snapshots default; maybe `Export…` opens save panel and exports all valid snapshots; if none -> error. Also `Import Mix Pack…` opens file panel → preview sheet `VideoMixImportPreviewSheet` with snapshot checkboxes/status/conflict policy Pickers and track mapping Pickers per row/name; Apply button; confirm replace; result summary; AX IDs; snapshot `videomixpack` fixture.
  - Bridge: `POST /video/project/mix/export` `{path:string, session?:uuid, file?:string, snapshotIDs?:[uuid] (default all)}` returns `{ok,path,bytes,sha256,snapshotCount,trackCount}`; `POST /video/project/mix/import/preview` `{path:string, session?:uuid, file?:string}` returns `{ok,planID,expiresAt,packSHA256,snapshots:[PreviewSnapshot + tracks],targetTracks:[{id,name,kind,order}],existingCount}`; `POST /video/project/mix/import/apply` `{planID, selectedIndices?, mappings?, policy?, confirmReplace?}` returns receipt/added/rename/replace/skip names/undo; errors `invalid-input`, `invalid-pack`, `unsupported-schema`, `file-too-large`, `empty-snapshot`, `no-snapshot-selected`, `plan-not-found`, `plan-expired`, `plan-stale`, `mapping-required`, `mapping-conflict`, `confirm-required`, `too-many-snapshots`, `name-conflict`? (rename/skip/replace handles; replace confirm missing), `write-failed`, `verify-failed`.
  - No video media paths in pack: E2E sentinel scan.

### 6.4 状态机、真值表与错误码

| 场景 | 预览/应用结果 |
|---|---|
| 包 schema 错/未来版本/坏 JSON/超限 | `invalid-pack`/`unsupported-schema`/`file-too-large` |
| 快照轨道同名唯一匹配 | `matched-name`，proposedTrackID；ready |
| 同名多候选 | `ambiguous`，candidateTrackIDs；需显式映射 |
| 无可按名匹配且轨道名为空、同 kind 序号唯一 | `matched-index` 提案；需确认或可直接 ready? 规定 `proposedTrackID` + status mapping-required? UI shows suggestion requiring/auto? To keep usable, treat as proposed and ready? Cross-project index risk; let's treat as `matched-index` proposed but **requires user confirm**? Simpler: status `mapping-required` unless same-kind track count equals source same-kind count and names empty? Hmm. Let's define `matched-index` as ready proposal with UI dropdown editable; user can accept by leaving; okay; document rule explicit: only when portable name empty and target same-kind ordinal exists; avoids named mismatch. ready allows proposed. Fine.
| 无匹配 | `unmatched` → mapping-required；无显式映射 apply 拒绝 `mapping-required` |
| 目标同名方案 | `name-conflict`；rename/skip/replace |
| 替换但无 confirmReplace | `confirm-required`，零改动 |
| 加入后超过 12 个方案 | `too-many-snapshots`，零改动 |
| 方案全被跳过/无选择 | `no-snapshot-selected` 或 no-op success? Define apply with empty selected -> `no-snapshot-selected` |
| 应用成功 | 方案列表新增/重命名/替换，一次 commit/undo；当前混音不变；opaque 保留 |
| 计划过期 | `plan-expired`，需重新预览 |
| 源/目标工程修改后 plan? | plan tied to target store project revision? Could mark `plan-stale` if target project tracks changed since plan (store revision/undo count/project hash?) At least revalidate mappings on apply; store projectSnapshotDigest of track IDs/names/kinds at preview; if changed → `plan-stale`? Good to define. `VideoEditorStore` has revision maybe; plan include targetTracksSignature and apply checks current tracks signature == plan → else `plan-stale`. |
| 文件名冲突/已有输出 | `output-exists`/invalid-input；临时写+verify；失败清 |

### 6.5 UI 线框

```
┌─ Mix Snapshots ─────────────────────────────── [Import Pack…] [Export All…] ┐
│ Existing list ... [Apply] [Update] [Rename…] [Delete]                     │
├─ Import Mix Pack ───────────────────────────────────────────────────────────┤
│ Pack: VoicePresets.dvmix.json · 2 snapshots · 4 tracks                     │
│ [x] Voice Lead   ready       [Select all] [Skip]                           │
│   Voice (audio) → [Voice ▾]   Music (audio) → [Music ▾]                    │
│ [x] Music Focus  name-conflict  Policy [Rename ▾]                          │
│   (rename → “Music Focus Imported”)                                        │
│ Conflict policy: (•) Rename ( ) Skip ( ) Replace                           │
│ [ ] Confirm replacing existing snapshots (only for Replace)                │
│ [Cancel] [Apply 2 Snapshots]  Result: added 1 · renamed 1 · undo 1 step    │
└────────────────────────────────────────────────────────────────────────────┘
```

### 6.6 性能与安全预算

- 包 ≤1MB、方案 ≤12、轨道 ≤128/方案；编码/解码/plan 纯内存 O(tracks)，<50ms；计划/预览存内存最多 8/16 个、10 分钟过期，不把 preview 写盘；应用一次 project commit（<10ms）；不触碰媒体/磁盘（除 pack 文件读写与现有工程保存由用户后续保存）；临时导出文件+回读校验、最大 1MB。
- 安全：包不含媒体路径/URL/片段/音频/源工程路径/UUID（轨道映射用描述符，导出不含 trackID；即使有也只是 UUID 非密钥，但设计明确不含 UUID 约束更易隐私）；不执行媒体加载；不覆盖已有输出（默认）；replace 需确认；导入只改方案库不动当前混音；失败零改动；不新增同步域。

### 6.7 实现拆解与验收矩阵

- Core：`VideoMixTransferCore.swift` 进 harness + `testVideoMixTransferCore`：export portable descriptors（按 kind 排序/声音视频过滤/text 不含）、decode 校验 schema/大小/名称/轨道/增益/重复名/空轨道、plan 匹配名称唯一/ambiguous/index提案/unmatched/conflict/too-many、apply rename/skip/replace confirm/映射冲突/容量/opaque 保留/一步变化；无媒体路径字段。
- Service/Store/UI/Bridge：`VideoMixTransferService.swift`（文件读/写/计划/apply 调 store；VideoEditorStore 加 import 方法一次 commit）；`VideoMixSnapshotsSheet` Import/Export 入口与 `VideoMixImportPreviewSheet`；`AutomationServer+VideoMixTransfer.swift` ep/routes/BRIDGE/targeted；`videomixpack` snapshot。
- 定向 E2E `tests/video-mix-pack-e2e.py`（targeted `video-mix-pack`）：打开 project A（含 Voice/Music audio + 文本轨）保存 mix snapshots；export pack 到临时文件→schema/无媒体路径无 trackID sentinel；project B 打开（同名轨道，不同 UUID），preview → matched-name；apply → snapshots 添加/一步 undo、apply imported snapshot 生效到 B、当前混音未变；重名 conflict rename/skip/replace confirm 测试；改目标轨道/候选缺失 mapping-required/mapping-conflict；坏包/未来 schema/过大/重复名/计划过期/修改项目 stale；超过 12 方案拒绝；源文件/原工程字节不变；`videomixpack` 快照 PNG；目标 ≥18 项。
- 回归：`video-mix-snapshots`、`video-project-pack`、`video-project-relink`、`video-project-save-history`、`video-parity`。

### 6.8 风险与回退

- 轨道映射误配：只对同名唯一或空名+同 kind 序号提案；其它必须显式映射；同名多候选标 ambiguous；apply 校验目标轨存在/类型/无重复映射；`plan-stale` 防止项目轨道变动后错配。
- 12 方案上限/静默丢：preview 标 too-many，apply 明确拒绝；rename 截断 60 并确保不含不合法控制字符；不覆盖 existing 名。
- 媒体泄漏：portable struct 字段白名单无路径/媒体；E2E sentinel；只读写 pack 文件；导出/导入不改当前播放/音频输出。
- 可回退：若跨项目映射 UI 过重，可先交付 bridge + 自动同名映射 + 简单 Sheet；不半交 pack 校验/确认。当前方案默认完整。

---

## 7. ⑥ ImagePro I-13：`.desimage` 工程整理副本（M）

### 7.1 用户场景

`.desimage` 是目录包：多层画布/导入/裁剪/保存/恢复可能留下不再被 manifest 引用的旧图层 PNG、蒙版 PNG、临时/杂项文件；包打开与普通保存可能仍容忍额外文件（非 exact 校验），但工程变大、拷贝/备份/共享携带无用文件，甚至让人误以为包坏了。用户需要一个只读预览看哪些文件未被引用、浪费多少字节，并能另存一个**整理后的新 `.desimage` 副本**：只包含 manifest + 被当前 manifest 引用的图层/蒙版文件，内容/可编辑性保持，源包不动、失败不破坏目标。

### 7.2 现状依据（2026-12-19 `main` `2bb2df29` 复核）

- **EXISTS**：`.desimage` 包布局 `manifest.json` + `layers/<uuid>.png` + `masks/<uuid>.png` 及宽松解码/版本校验（`Features/ImagePro/ImageEditorProject.swift:14-104`）；`ImageProjectSaveCore.expectedSet(for:)`、`missingFiles`、`extraFiles`（`ImageProjectSaveCore.swift:9-55`）；`ImageProjectPackageService.inspectPackage(root, exact:)` 在 `exact:false` 打开/恢复时允许额外文件、`exact:true` 拒绝额外文件（`ImageProjectPackageService.swift:61-100`）；保存写临时目录并校验 exact（`:102-180`）；打开 `.desimage` 走非 exact，恢复/备份历史逻辑已有（`:272-490`）；`ImageProjectAuditCore` 报告缺失层/蒙版/链接源但无孤儿文件清单；审计 Sheet/桥已有 `/image/project/audit`。
- **MISSING**：无 `ImageProjectCompactCore/Service`、无 `/image/project/compact/preview|apply`、无整理副本 Sheet/快照；审计不列未引用文件与清理收益；无“仅复制期望文件到新包并 exact 校验”的服务。

### 7.3 设计契约

**新增 Foundation-only `Features/ImagePro/ImageProjectCompactCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum ImageProjectCompactCore {
    static let maxFiles = 5000
    static let maxTotalBytes: Int64 = 2 * 1024 * 1024 * 1024
    static let maxListedOrphans = 200

    struct Scan: Equatable, Sendable {
        var keptFiles: [String]        // manifest + expected layer/mask sorted
        var orphanFiles: [String]      // present regular files - expected, sorted, ≤maxListedOrphans
        var missingFiles: [String]
        var symlinkFiles: [String]
        var orphanCount: Int
        var orphanBytes: Int64
        var totalBytes: Int64
        var alreadyCompact: Bool       // orphanCount == 0 && !missing && no symlink
        var truncated: Bool
    }
    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case projectNotFound = "project-not-found"
        case invalidPackage = "invalid-package"
        case missingFiles = "missing-files"
        case symlinkRejected = "symlink-rejected"
        case invalidOutput = "invalid-output"
        case outputExists = "output-exists"
        case tooLarge = "too-large"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }
    static func scan(manifest: ImageEditorProjectManifest, presentFiles: [String: Int64],
                     symlinks: Set<String>) -> Result<Scan, Failure>
    static func validateOutput(source: URL, output: URL, overwrite: Bool) -> Result<URL, Failure>
    static func safeRelativePath(_ raw: String) -> String? // 拒绝绝对/.. /隐藏? expected paths known
}
```

- `scan`：输入 manifest 已通过 `ImageProjectSaveCore.validateManifest`；期望集合用 `expectedSet(for:)`（manifest + 有效 hasBitmap/非 adjustment 的 `layers/<id>.png` + hasMask 的 `masks/<id>.png`）；`presentFiles` 由 Service 递归枚举包内普通文件（不跟符号链接，遇到任意 symlink 拒绝或列 `symlinkFiles` → 整包拒绝 `symlink-rejected`；隐藏文件/临时文件视为 orphan 但不在结果中列? 列 orphan relative paths 可能含隐藏；safe display; 清理副本不复制）；`missing` 非空返回 `.missingFiles`（不允许整理一个损坏包）；`keptFiles` 升序，orphan 最多列 200+truncated；`orphanBytes` 全部孤儿字节（尽量精确）；不修改源。
- `validateOutput`: 源路径标准化；输出必须 `.desimage` 目录名扩展（`pathExtension.lowercased()=="desimage"`），不能等于源，不能在源包内部/源包内路径；不能是 `.bak`/隐藏历史目录（`.<name>.history`）/源同父的隐藏临时前缀；父目录存在且目录；拒绝 symlink 输出（含父），拒绝输出是普通文件（若 overwrite true 也只允许已有目录 `.desimage`？规定：无 overwrite 时任何存在 → `output-exists`；overwrite true 时仅允许已有目录且非 symlink，否则 `invalid-output`）；输出与打开 editor 目标? Service 可拒绝当前打开源路径比较由 UI；核心只按传入 source。
- Service `ImageProjectCompactService` (`@MainActor`)：
  - `preview(path:)`：校验路径存在目录/非 symlink；读取 `manifest.json` ≤? 1MB？ decode `ImageEditorProjectManifest` + validate；枚举普通文件/符号链接（用 `FileManager` resource keys `.isRegularFileKey/.isSymbolicLinkKey/.fileSizeKey`，不解析 symlink）；调用 `scan`；返回 JSON `{ok, path, layerCount, expectedCount, keptCount, orphanCount, orphanBytes, totalBytes, alreadyCompact, truncated, orphanFiles:[{path,bytes}] (≤200)}`；任何读取错误映射 `invalid-package`/`project-not-found`。
  - `apply(path:output:overwrite:now:)`：
    1. preview/scan 确认源合法、无缺失、无 symlink、大小/文件数上限（>5000 文件或 >2GB → `too-large`）；已 compact 允许继续（结果 `alreadyCompact:true`, removed 0）；
    2. `validateOutput`；父目录存在；若 output exists & !overwrite → `output-exists`；output exists & overwrite 需是目录；
    3. 在 output 父目录建临时目录 `.\(output.lastPathComponent).compact-<uuid>`；只从源复制 `manifest.json` + 每个 expected layer/mask 文件到临时目录（使用 `FileManager.copyItem` 或 1MB buffer stream copy，不跟随 symlink；逐个校验目标 byte size == source size、source file sha256 == copied sha256? 读回校验字节优先；复制 manifest 后重新 decode/validate；不复制任何 orphan）；
    4. 用 `ImageProjectPackageService.inspectPackage` **exact:true** 校验临时包（需要为其暴露 `inspectPackage` 或复用内部 helper；实现可在 Service 调用类似 existing `inspectPackage` logic via new internal static helper access；另外逐个 `ImageTransforms.load` 验证 layer/mask 可读）；
    5. 安装：output 不存在 → atomic move temp→output；output 存在（overwrite）→ 先将旧目录 move 到父目录隐藏临时 `.backup-<uuid>`，再 move 新包；成功后删除旧备份；若 move 新包失败则恢复旧备份并清理 temp，返回 `write-failed`；若输出已存在且检查失败 rollback；验证 install 后 exact/可读（失败恢复旧）；
    6. 返回 receipt `{ok, source, output, keptFiles:Int, removedFiles:Int, removedBytes:Int, totalBytes:Int, alreadyCompact:Bool, files:[kept relative], warnings?}`；不修改源包任何文件/mtime；不修改当前打开 editor；失败清理所有临时目录/备份。
  - `preview` 必须只读（不改源/不建输出）；并发/取消？文件操作可通过 `Task.detached` 做扫描/复制避免阻塞主线程；UI 可显示 busy；同一时间可拒绝重复或简单串行。
- 桥（`AutomationServer+ImageProjectCompact.swift` + `AutomationServer.swift` ep/routes）：
  - `POST /image/project/compact/preview` `{path}` → `{ok, path, layerCount, expectedCount, keptCount, orphanCount, orphanBytes, totalBytes, alreadyCompact, truncated, orphanFiles:[{path,bytes}]}`；错误 `project-not-found`/`invalid-package`/`missing-files`/`symlink-rejected`/`too-large`。
  - `POST /image/project/compact/apply` `{path, output, overwrite?:bool}` → receipt + `output`；错误 `invalid-input`/`project-not-found`/`invalid-package`/`missing-files`/`symlink-rejected`/`too-large`/`invalid-output`/`output-exists`/`write-failed`/`verification-failed`。
  - 文档/BRIDGE/targeted/`imagesourcerelink` 类似；snapshot `imageprojectcompact`。
- UI：`ImageProjectCompactSheet`：从 `ImageProjectAuditSheet` 新增 `Compact Copy…` 按钮（传入当前 `.desimage` 路径）打开；加载即调用 preview，显示当前包文件/字节、被引用/孤儿数量（orphan 列表最多 200 带大小，超过显示 truncated）、`alreadyCompact` note；按钮 `Save Compact Copy…` 打开 NSSavePanel（`.desimage` 目录输出? save panel chooses directory path; use NSOpenPanel canChooseDirectories= true? For package directory, NSOpenPanel directory selection or save panel with name; simplest `NSSavePanel` with canCreateDirectories, nameFieldStringValue `name-compact.desimage`, treat returned URL as package directory path，不依赖 UTType）→ 调 service → 结果/错误；已有输出 overwrite 通过确认弹窗传 overwrite；不自动覆盖；AX ID `image.compact.sheet/preview/save/result/orphan.row`。Fixture `ImageProjectCompactFixtureView` 快照 `imageprojectcompact`。

### 7.4 状态机、真值表与错误码

| 场景 | 行为 |
|---|---|
| 包不存在/不是目录/外层 symlink | `project-not-found`/`invalid-package` |
| manifest 缺失/坏/版本不支持 | `invalid-package` |
| 期望文件缺失 | `missing-files`（预览与 apply 都拒绝；不“修复”丢层） |
| 包内存在 symlink（任意文件/子目录） | `symlink-rejected`，不跟随/不复制 |
| 孤儿文件 0 个 | preview `alreadyCompact:true`；apply 可写新副本（removed 0） |
| 孤儿文件 >0 | 列 ≤200 个路径+bytes，truncated 标志；apply 只复制 expected |
| 文件数 >5000 或总字节 >2GB | `too-large`，零写 |
| 输出等于源/在源内/错误扩展/父不存在/符号链接 | `invalid-output` |
| 输出已存在无 overwrite | `output-exists` |
| 输出已存在 overwrite=true 且为合法目录 | 临时新旧交换；失败恢复旧目录；成功后删备份 |
| 输出已存在但不是目录/符号链接 | `invalid-output`（即使 overwrite） |
| 复制/回读/hash 失败 | `write-failed`/`verification-failed`，清理临时目录，旧输出/源不变 |
| 成功 | 新包 exact 校验通过、图层/蒙版可解码、源 bytes/mtime 不变 |

### 7.5 UI 线框

```
┌─ Project Compact Copy ─────────────────────────────────────────┐
│ Source: Poster.desimage · 3 layers · 4 files · 28.4 MB         │
│ Orphans: 2 files · 12.1 MB  (select list, up to 200)           │
│  layers/old-uuid.png                     8.2 MB                │
│  junk.tmp                                 3.9 MB                │
│ Compact output will keep manifest + referenced layers/masks.   │
│ Source files are never changed.               [Close]          │
│ [Save Compact Copy…]                                           │
│ Result: saved Poster-compact.desimage · 16.3 MB · removed 2    │
└────────────────────────────────────────────────────────────────┘
```

### 7.6 性能与安全预算

- 文件数 ≤5000、总字节 ≤2GB；扫描/复制在后台 Task（不阻塞主线程），单文件流式 1MB buffer 复制+sha256/byte 回读；预览读取文件元数据，不加载图像内容（除 apply 校验 `ImageTransforms.load` 每个引用层/蒙版加载，受既有图像加载限制；max object? 任何单个图层很大时按现有 load 能读；若某层无法解码 `verification-failed`）；预计 100MB 包复制/校验 <1s（SSD，后台）；UI busy 防重复。
- 安全：源只读；不复制孤儿/隐藏/临时/符号链接；路径穿越/symlink 拒绝；输出不覆盖已有除非显式 overwrite；overwrite 临时交换失败回滚旧输出；不改当前 editor 会话；无网络/无密钥；源路径/文件名日志仅诊断。

### 7.7 实现拆解与验收矩阵

- Core：`ImageProjectCompactCore.swift` 进 harness + `testImageProjectCompactCore`：expected set（bitmap/mask/adjustment/不存在的层）、orphan 分类/排序/截断/字节、missing/symlink、输入 manifest 校验、输出路径规则（同源/内部/扩展/父目录/已有/overwrite/符号链接/历史目录）。
- Service/UI/Bridge：`ImageProjectCompactService.swift` 复用 `ImageProjectPackageService` 的 `inspectPackage` 逻辑（把 private helper 提为 internal static 或新增同逻辑调用，确保 exact 校验不复制代码漂移）；`ImageProjectCompactSheet.swift`；`ImageProjectAuditSheet` 新增 `Compact Copy…` 回调/入口；`AutomationServer+ImageProjectCompact.swift` ep/routes/BRIDGE/targeted；fixture/snapshot。
- 定向 E2E `tests/image-project-compact-e2e.py`（targeted `image-project-compact`）：打开图片编辑器创建多层/蒙版保存 `.desimage` 关闭/或保留；向包内手工写入孤儿层/蒙版/杂项文件、记录源全部文件 hash/mtime；preview 只读列出孤儿/bytes/alreadyCompact=false；apply 生成新 `.desimage`，新包 exact 无孤儿、打开新包图层/像素/蒙版一致、apply 源包字节/mtime 未变；无孤儿源 preview alreadyCompact/apply 新副本；缺失层/symlink/manifest 坏拒绝；输出已存在/overwrite/错误扩展/源内拒绝；写失败/校验失败（只读目录/坏 bitmap 模拟）清理；`imageprojectcompact` 快照 PNG；目标 ≥16 项。
- 回归：`image-project-save`、`image-project-history`、`image-project-history-manage`、`image-project-collect`、`image-link`、`image-export-integrity`。

### 7.8 风险与回退

- 误删数据：只复制 expected 集合输出新包，源不改；missing/symlink/坏 manifest 严拒；输出临时+exact 校验；overwrite 备份回滚；不删孤儿源文件。
- 路径/符号链接安全：枚举不通过 symlink 进入；拒绝包内任意 symlink；输出/父路径检查；避免 `standardizedFileURL` 解析 symlink 误导。
- 性能：后台文件 IO/哈希、文件数/大小上限；预览不加载像素；大包内存低；超限明确拒绝。
- 兼容：`.desimage` manifest 格式不变；旧工程字段宽松解码；新包仍由现有打开/保存逻辑读取；不引入新包格式版本。

---

## 8. ⑦ 办公 O-15：Office 批注/修订/宏清理副本（M–L）

### 8.1 用户场景

用户要把 `.docx/.pptx/.xlsx` 发给外部/归档时，文档属性 O-14 已能脱敏，但正文里的批注、修订历史、VBA 宏仍会暴露内部讨论/修改痕迹或携带可执行宏；用户需要一个预览/清理副本：先看到批注数、修订数（简单/复杂）、宏部件、是否含现代 threaded comments（无法安全清理时明确拒绝/警告），再生成新文件：保留正文和未涉及部件，DOCX 可选择接受或拒绝修订、移除批注与宏；PPTX 移除旧式批注与宏；XLSX 移除宏；清理后自己回读校验，源文件绝不修改。现有 DOCX 修订 accept/reject 和单批注删除已存在但只能逐条/原地操作；PPTX 单批注删除只支持旧式；没有统一清理副本预览/输出/回执。

### 8.2 现状依据（2026-12-19 `main` `2bb2df29` 复核）

- **EXISTS**：`DocxRevisionCore` 解析简单修订/批注（非嵌套单段，`Features/Office/DocxRevisionCore.swift:7-121`），提供 accept/reject 纯变换（`:122-190`）；`DocxTextPatcher.deleteComment(file:id:)` 删除单条批注的正文锚点/comments.xml/commentsExtended（`DocxTextPatcher.swift:275-333`），`editRevisions(file:action:ids:)` 一次解包/重打包 accept/reject（`:683-732`）；`DocxRevisionPanel` 有 Accept/Reject All 但原地修改+`.bak`。
- **EXISTS**：`PPTXCommentPatcher` 增删单条旧式 PPTX 批注，写回 `ppt/commentAuthors.xml`/comments/slide rels/Content_Types 并回读校验（`PPTXCommentPatcher.swift:7-235`）；`PPTXCommentCore` 解析/生成 comments/authors/rels/现代 threaded 识别（`PPTXCommentCore.swift:6-...`）；`hasModernCommentPart` 存在（`PPTXCommentPatcher.swift:240-250`）；`OfficeMetadataCore.validateOutput` 已有输出守卫（同扩展名、非源/`.bak`/隐藏历史目录、父目录存在、覆盖需 overwrite、拒绝目录/符号链接；`OfficeMetadataCore.swift:77-112`）；`OfficeMetadataService.sanitizePayload` 有临时解压、重打包、`unzip -t`、临时副本回读校验、原子移入的完整模式（`OfficeMetadataService.swift:243-382`）。
- **MISSING**：无统一 `OfficeCleanupCore/Service` 批处理清理副本；DOCX 无批量清所有批注（包括 comments.xml/commentsExtended/commentsIds/people/rels/Content_Types 清理）、无清理前计数预览；PPTX 无批量清旧式批注/拒绝现代 threaded 的统一入口；无移除 `vbaProject.bin` 及 rels/Content_Types 引用；无 `/documents/cleanup/preview|apply`、无清理 Sheet/回执/快照/定向 E2E。

### 8.3 设计契约

**新增 Foundation-only `Features/Office/OfficeCleanupCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum OfficeCleanupCore {
    enum RevisionsMode: String, Codable, Sendable { case accept, reject }
    struct Options: Equatable, Sendable {
        var removeComments: Bool = false
        var revisionsMode: RevisionsMode? = nil   // nil = 不动修订
        var removeMacros: Bool = false
        var keepComments? no
    }
    struct Preview: Equatable, Sendable {
        var kind: String                          // docx | pptx | xlsx
        var commentCount: Int                     // docx comments.xml 条目 / pptx 旧式 comments
        var modernCommentCount: Int               // pptx 现代 threaded comments 部件/条目
        var revisionCount: Int                    // docx simple revisions
        var complexRevisionCount: Int             // docx nested/complex skipped
        var macroParts: [String]                  // word/vbaProject.bin 等相对路径（只列固定白名单）
        var hasSignatures: Bool
        var capabilities: [String: Bool]          // removeComments/removeRevisions/removeMacros
        var warnings: [String]                    // modern-comments-present, complex-revisions-present, signatures-invalidated
    }
    struct RemovedCounts: Codable, Equatable, Sendable {
        var comments: Int
        var revisionsAccepted: Int
        var revisionsRejected: Int
        var revisionsSkipped: Int
        var macros: Int
    }
    enum Failure: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case unsupportedType = "unsupported-type"
        case encryptedOrLegacy = "encrypted-or-legacy-format"
        case invalidPackage = "invalid-package"
        case modernCommentsUnsupported = "unsupported-modern-comments"
        case invalidOutput = "invalid-output"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }
    static func validateOptions(_ options: Options, kind: String, preview: Preview) -> Failure?
    static func previewXML(kind: String, documentXML: String?, commentsXML: String?,
                            commentsExtendedXML: String?, commentsIdsXML: String?,
                            peopleXML: String?, pptxCommentFiles: [String: String],
                            macroParts: [String], hasSignatures: Bool) -> Preview
    // or service builds Preview from parsed parts; core pure helpers:
    static func docxCommentCounts(documentXML: String, commentsXML: String?) -> (total: Int, anchors: Int)
    static func removeAllDocxCommentMarkup(documentXML: String) -> String  // 删除 commentRangeStart/End/commentReference 及空 run? 保留 run 中其它内容；不删正文文字
    static func docxCleanupFiles(...) -> [String: String?] // 修改/删除的 parts map (nil = 删除 part)
    static func removeMacroReferences(relsXML: String, typesXML: String, macroPart: String, relationshipType: String) -> (rels: String, types: String)
    static func removeAllPPTXComments(...) ...
    static func validateOutput(...) // wrap OfficeMetadataCore.validateOutput
}
```

- 支持矩阵（预览/服务强制）：
  - `.docx`：`removeComments`：删除正文 commentRangeStart/End/commentReference 及其空 run，删除 `word/comments.xml`、`commentsExtended.xml`、`commentsIds.xml`、`people.xml` 文件，删除 `word/_rels/document.xml.rels` 中全部 comments/commentsExtended/commentsIds/people relationships，删除 `[Content_Types].xml` 对应 Override；保留正文文字/批注范围之间文本；统计 comments count。`revisionsMode`：对可接受的**简单**修订调用现有 `DocxRevisionCore.accept/reject`（ids:nil）；复杂/嵌套/表格修订跳过并计数 `revisionsSkipped` + warning `complex-revisions-kept`（整体仍成功但回执明确未清干净的部分；不冒充全部清理；`verification` 只断言 simple 修订清零/跳过数与 preview 一致）。`removeMacros`：删除 `word/vbaProject.bin`（及 `word/vbaData.xml` 如存在？固定白名单 + 其 relationships/Content_Types Override；文档扩展是 docx 但测试可含 fake vba part）；不删其它嵌入对象。
  - `.pptx`：`removeComments`：若预览 `modernCommentCount > 0` 或检测到现代 threaded comment 部件 → 拒绝 `unsupported-modern-comments`（仅当请求 removeComments；仅 removeMacros 仍可执行）；否则删除所有旧式 comments 部件、`ppt/commentAuthors.xml`、相关 slide rels（comments relationship）、Content_Types 中 comment/comments/commentAuthors Override，保留幻灯片正文/文本；`removeRevisions` 对 pptx 不支持（`options.revisionsMode != nil` → `invalid-input`/`unsupported-type`? 使用 `invalid-input` code `revisions-unsupported`? Add code? Better `invalid-input` with message; preview capabilities false; UI disables）。`removeMacros` 删除 `ppt/vbaProject.bin`/`ppt/vbaData.xml`? fixed vba; rels/types。
  - `.xlsx`：本版仅 `removeMacros` 删除 `xl/vbaProject.bin`? Workbook macro relationship/content types; `removeComments`/`revisionsMode` → `invalid-input`（capability false）；预览展示 comments? xlsx comments maybe not touched; UI disabled.
  - 宏移除：删除已知宏 part 与其 `.rels`（如有 `vbaProject.bin.rels`? include? safest remove `*.bin.rels`? fixed patterns：`word/_rels/vbaProject.bin.rels`, `ppt/_rels/vbaProject.bin.rels`, `xl/_rels/vbaProject.bin.rels`），从对应 part rels XML 移除 `relationshipType` 含 `/vbaProject` 的 `<Relationship .../>`，从 `[Content_Types].xml` 移除 `PartName`/`Extension` 对应 vbaProject Override/Default? Only Override `/word/vbaProject.bin` etc; Default bin maybe shared; don't remove default bin if other .bin exists? Remove Override only to avoid breaking other bin; verify no macro parts remain / no vba relationships. Warnings `macros-removed`? receipt counts. Also `hasSignatures` (presence `_xmlsignatures/` or `signature` parts) → warning `signature-invalidated` on any cleanup modification (do not attempt signature fix).
  - Output/verification: Service reads source zip via `ArchiveKit.listZip`/`extractZip` (or own unzip temp dir like OfficeMetadataService) to temp dir; performs XML transforms/removals; repack via `/usr/bin/zip`; `unzip -t`; verify temp copy by re-reading with **same preview logic** (comments/revisions/macros counts as requested; body sentinel? verify text? service can compare core body content? Do not parse full doc text; verify required parts gone/simple revisions gone/macro gone and source body part bytes? For unchanged parts—revisions changes document.xml; comments cleanup changes document.xml; other parts preserved by only touching selected files. Verify by comparing list of zip entries and that unmodified parts byte-equal to source except allowed modified parts? Good strong check: service records all source entries; after transforms, every entry not in allowed modified/removed set must equal source bytes; verify this in temp output before install; plus expected parts removed; return verification errors if mismatch). Then atomically move temp file to output; `overwrite:true` allowed only existing regular file same ext (reject dir/symlink/source/.bak/history via validateOutput); default output-exists; rollback on install failure? temp file + replace existing with backup? Use `FileManager.replaceItemAt` after preserving old? Existing OfficeMetadataService replaces direct after validation; safe: if overwrite and replace failure old may remain; use temp backup for overwrite? Plan can reuse metadata pattern: after verification, if exists `replaceItemAt`/else move; failure clean temp; source never modified; on overwrite failure old untouched by replaceItemAt semantics (atomic).
- UI：`OfficeCleanupSheet` opened from `DocumentViewerView` header `Clean Copy…` (next to `Document Properties…`; for docx/pptx/xlsx); loads preview read-only: kind, comment count, revision count simple/complex badges, macro parts count, modern comment warning, signature warning; toggles `Remove comments`, `Remove tracked changes` with Picker Accept/Reject, `Remove macros` (disabled/unsupported per capabilities), keep title? no; actions `Save Clean Copy…` NSOpenPanel; overwrite confirmation if exists; result summary counts/warnings/output bytes/sha; errors; AX IDs `office.cleanup.sheet/removeComments/revisionsMode/removeMacros/save/result/warnings`; fixture/snapshot `officecleanup`.
- Bridge:
  - `POST /documents/cleanup/preview` `{path}` → `{ok, kind, commentCount, modernCommentCount, revisionCount, complexRevisionCount, macroParts, hasSignatures, capabilities:{removeComments,removeRevisions,removeMacros}, warnings}`；错误（not-found/unsupported/legacy/invalid-package）。
  - `POST /documents/cleanup/apply` `{path, output, removeComments?:bool, revisionsMode?:"accept"|"reject", removeMacros?:bool, overwrite?:bool}` → `{ok, output, kind, removed:{comments,revisionsAccepted,revisionsRejected,revisionsSkipped,macros}, bytes, sha256, warnings}`；无任一 option → `invalid-input`；不支持的选项/现代评论 → 错误；输出守卫 `invalid-output`/`output-exists`；失败无残留临时。
  - ep/BRIDGE/targeted。
- Output guards reuse `OfficeMetadataCore.validateOutput` (same ext, not source/.bak/history, parent exists, symlink/directory reject, existing require overwrite).

### 8.4 状态机、真值表与错误码

| 场景 | 预览 | Apply 结果 |
|---|---|---|
| DOCX 无批注/修订/宏 | counts 0 | options 任意合法→写副本 removed 0；无选项 `invalid-input` |
| DOCX 批注含 commentsExtended/ids/people | 统计 comments | 清理后所有批注标记/部件/rels/types 消失；正文文本保留 |
| DOCX 简单修订 | revisionCount N, complex 0 | accept → 保留插入删删除；reject → 还原；`revisionsAccepted/Rejected=N`，输出无 simple 修订 |
| DOCX 复杂/嵌套/表格修订 | complex >0 | warning `complex-revisions-kept`；skipped 计数；回执不声称全清；verify 只断言 skipped 数与预览一致 |
| PPTX 旧式批注 | commentCount>0 modern0 | removeComments 清所有旧式 comment/authors/rels/types；正文保留 |
| PPTX 现代 threaded 评论 + removeComments | modern>0 | 预览 warning `modern-comments-present`；apply → `unsupported-modern-comments` 零写；removeMacros-only 可成功 |
| PPTX removeRevisions 请求 | capabilities false | `invalid-input`（或 `unsupported-type`? 规定 `invalid-input` + message `revisions-not-supported-for-pptx` 作为 metadata? use error code `invalid-input`） |
| XLSX 仅 removeMacros | capabilities removeComments false/removeRevisions false | 其它 option 请求 `invalid-input`；macro 清理可用 |
| 宏部件存在 | macroParts list | removeMacros 后 part+rels+Content_Types 引用消失；计数 macros n；其它部件字节保留 |
| 签名部件存在 | `hasSignatures=true`；若任何清理写则 warning `signature-invalidated` | 不尝试保留签名；回执警告 |
| 输出=源/.bak/历史目录/错误扩展/目录/符号链接/缺父目录 | — | `invalid-output` 零写 |
| 输出已存在无 overwrite | — | `output-exists` 零写 |
| 临时重打包/`unzip -t`/回读/未改部件字节比对失败 | — | `write-failed`/`verification-failed`，清临时；源/旧输出不变 |
| 成功 | — | 新文件 bytes/sha256；源 mtime/bytes 不变 |

错误码：`invalid-input`、`not-found`、`unsupported-type`、`encrypted-or-legacy-format`、`invalid-package`、`unsupported-modern-comments`、`invalid-output`、`output-exists`、`write-failed`、`verification-failed`。

### 8.5 UI 线框

```
┌─ Clean Copy · report.docx ─────────────────────────────────────┐
│ Preview: comments 2 · revisions 3 (complex 1) · macros 1       │
│ ⚠ 1 complex revision will be kept · Digital signature may break│
│ [x] Remove comments (2)                                        │
│ [x] Remove tracked changes  (•) Accept ( ) Reject   [1 kept]   │
│ [x] Remove macros (word/vbaProject.bin)                        │
│ Output will be a new file. Source is never modified. [Close]   │
│ [Save Clean Copy…]                                             │
│ Result: report-clean.docx · comments 2 · revisions 2 · macros 1│
└────────────────────────────────────────────────────────────────┘
```

### 8.6 性能与安全预算

- 文件大小沿用 Office zip 预检限制（≤100MB/5000 文件/单 metadata parts 256KB），文档 XML 本身可较大；解包/写回后台执行（不阻塞主线程），`unzip -t`/回读二次解包 ≤30s 超时；临时目录清理；XML 变换用现有正则/核心 bounded（避免 NSRange 陈旧/大回溯；复杂度线性）；单文件预计 <1s（典型）<5s（大文档）；回读逐部件字节比对 O(总大小)。
- 安全：输出必须新文件，源/`.bak`/历史永不覆盖；清理批注/修订只作用于副本；宏 part 仅按固定白名单移除，不执行宏；不解析外链/不联网；`ArchiveKit.unsafeMemberPath`/符号链接拒绝/加密旧格式拒绝；日志不写正文；回执不含敏感内容；签名失效仅警告不宣称保持有效；复杂修订不静默丢弃（跳过计数+warning）。

### 8.7 实现拆解与验收矩阵

- Core：`OfficeCleanupCore.swift` 进 harness + `testOfficeCleanupCore`：DOCX 批注计数/去标记/parts 删除与 rels/types 清理、简单修订 accept/reject 与复杂跳过计数、宏/rels/types 清理、PPTX 旧式/现代识别与清理、XLSX 仅宏 capability 校验、options 校验、警告与计数、宏 relationship type 过滤不破坏其它 rels。
- Service/UI/Bridge：`OfficeCleanupService.swift`（解包、parts 变换、重打包、回读/未改部件字节校验、输出守卫、原子安装）；`OfficeCleanupSheet.swift`、`DocumentViewerView` 入口；`AutomationServer+OfficeCleanup.swift` ep/routes/BRIDGE/targeted；fixture/snapshot `officecleanup`/三语/AX。
- 定向 E2E `tests/office-cleanup-copy-e2e.py`（targeted `office-cleanup-copy`）：构造 DOCX fixture（正文 sentinel、批注含 reply/commentsExtended、commentsIds/people?、简单 ins/del、复杂嵌套修订、fake vbaProject.bin + rel + Override、signature part）→ preview 计数/能力/warnings；apply removeComments+reject revisions+removeMacros → 新文件 `unzip -t` 通过、正文 sentinel/未改部件字节保留、批注 markers/comments/commentsExtended/commentsIds/people/rels/types 清除、简单修订消失/内容按 reject 还原、宏 part/rel/Override 清除、复杂修订保留+skipped 计数+warning、源文件 bytes/mtime 不变；accept mode；PPTX 旧式批注清理 + 宏清理、现代 threaded 评论 reject/仅宏成功；XLSX 宏清理 & 不支持选项拒绝；输出=源/.bak/历史/错扩展/目录/symlink/缺父目录/已存在无 overwrite/overwrite 正常；bad zip/legacy/OLE/加密拒绝；无选项 invalid-input；`officecleanup` 快照 PNG；目标 ≥18 项。
- 回归：`office-metadata-sanitize`、`docx-revisions`、`docx-comment`、`docx-edit`、`pptx-comments`、`pptx-edit`、`office-backup-history`、`office-preflight`。

### 8.8 风险与回退

- 误删正文/破坏 XML：只对白名单 parts 做有限变换；复杂修订跳过计数；unzip -t + 未修改 part 字节比对 + 回读；源只读+新文件。
- 宏/关系清理遗漏或过度：只删固定 vbaProject 相关 part/relationship type/Override；不删其它 `.bin`/媒体；验证无残留 vba rel/part；宏不执行。
- PPTX 现代评论：检测到则拒绝 removeComments，不尝试半清理；旧式清理需清 commentAuthors 与 slide rels/types；无残留悬空 rel。
- 兼容：docx/pptx/xlsx 现有 XML 工具/包结构不改；使用现有 `ArchiveKit`/`ProcessTimeout`/输出守卫；回执字段与 O-14 风格一致；签名失效警告诚实，不宣称数字签名保持。

---

## 9. 跨条目契约与工程约定

### 9.1 新增/变更共享文件与拆分

- `apps/macos/Desire/App/AutomationServer.swift`：每项各自 ep 行、route case、snapshot fixture block、snapshot ep 名称 token（`promotionpublicationaudit`、`filterlisthistory`、`modelprofilehealth`、`dppadaptercheckup`、`residentqueuesource`、`videomixpack`、`imageprojectcompact`、`officecleanup`）按项拆分提交。
- `Localizable.xcstrings`：每项三语键（导出/导入/清理/验证/确认弹窗/错误/说明/AX 相关）按项追加；英文键不重复造同义不同词；新增串必须三语完整。
- `tests/main.swift`：新增 8 个 Core 测试函数/块；`tests/run.sh` 添加 8 个 Core 源文件；
  `tests/targeted.json` 新增 8 个 area：
  - `promotion-publication-audit`、`filter-list-history`、`model-profile-health`、`dpp-adapter-checkup`、`resident-queue-source`、`video-mix-pack`、`image-project-compact`、`office-cleanup-copy`。
- `docs/BRIDGE.md`、`docs/ARCHITECTURE-DECISIONS.md` 按项追加；`docs/MODULE-VIDEOPRO.md`（V-14）、`docs/MODULE-IMAGEPRO.md`（I-13）、`docs/OFFICE-SUPPORT.md`（O-15）、`docs/OPERATIONS-PUBLICATION-PIPELINE.md`（P-14）在收口时追加；`docs/ROADMAP-0.9.42-PLAN.md` 新建并回填索引。
- 新文件默认用 file-system-synchronized group 自动入 target，不改 pbxproj 文件列表；只更新版本号时由 release 脚本处理。

### 9.2 性能预算汇总

| 条目 | 数据上限/超时 | 主线程目标 | 存储/输出上限 |
|---|---|---|---|
| P-14 | 100 attempts、区间 ≤366d、包 ≤2MB | 导出/校验 <300ms（文件 IO 可后台） | `PublicationAudit-<UTC>/` 3 文件 |
| B-13 | 8MB/版本、3 代/列表、总量 64MB | diff/compile 后台；更新不阻塞 UI | `filter-history/<id>/<entry>/` |
| A-13 | 32 档案/次、并发 3、超时 1–30s（默认 8） | 异步、不阻塞 | `model-health.json` ≤128KB/64 条 |
| F-13 | 快照 10/适配器、目标 200/快照、changes 200、包 ≤4MB | diff <20ms；导出 <300ms | `DPPAdapterCheckup-…/` 4 文件 |
| W-14 | 队列 50、来源暂停 ≤64、键 ≤128 | 内存判定 <1ms | AppPrefs `jobs.residentQueuePausedSources` |
| V-14 | 包 ≤1MB、12 方案、128 轨/方案、plan 10min | 纯内存 <50ms/一步 commit | `MixPack-<UTC>.json`/用户 `.json` |
| I-13 | ≤5000 文件、≤2GB、列 200 孤儿 | 扫描/复制后台、预览只读元数据 | 新 `.desimage` 仅 expected |
| O-15 | 源 ≤100MB/5000 文件、unzip 30s、回执小 | 解包/重打包/回读后台 | 新 `.docx/.pptx/.xlsx` 同扩展名 |

### 9.3 静态/文档矩阵

- 每项：Core Foundation-only 进 `tests/run.sh`；`tests/main.swift` 对应测试；目标 E2E 登记 `tests/targeted.json`；桥 ep/routes 登记并 `check-routes.py`；本地化 `check-localization-coverage.py` 三语无死键；`check-localized-formats.py` 占位顺序；`check-conventions.py` 0 违规；新 UI AX ID/帮助文案；启动/退出/构建不触碰 `/Applications/Desire.app`。
- 所有新持久字段 Optional/手写编解码；不使用 `UserDefaults.standard`（W-14 用 `AppPrefs.defaults`）；Store 业务逻辑、View 纯渲染；`Error: ` 前缀统一错误；`JSONSerialization` 带 `.fragmentsAllowed`（如用到）；不在 Swift 文件里新增 `Color.accentColor`/`ForEach(indices)` 等违规。

---

## 10. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 10.1 五维能力证据（每项按此验收，不只看 UI/字段）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-14 | `schema`/entry 白名单/period 校验 | Store→Core→Service→桥/Sheet | Sheet 预览计数/导出目录/验证结果 | 包文件可独立 verify；attempt/ledger 不改 | 失败清理临时目录；包冲突/缺文件/篡改可定位；发布状态零改变 |
| B-13 | history schema/meta/限制/ID 校验 | 更新/回滚接入 `FilterListStore`+Runner generation | History 列表/diff/Restore 确认/回执 | 历史目录重启可读；active raw/compiled 持久化 | 坏版本/编译失败/写历史失败零破坏；当前可用列表保持 |
| A-13 | profile 指纹/配置校验/分类枚举 | `AIConnectivity` 结构化探针→Service→Store→桥/Sheet | Sheet 每个档案状态/延迟/角色/stale | `model-health.json` 重启保留/指纹变 stale/删除清理 | 坏文件告警；超时/并发/未知 ID 错误；不改 profile/active/key |
| F-13 | diff/checkup schema/limit/白名单 | 快照 Store→Diff/Checkup Core→Service→桥/Sheet | 回归列表/审核包导出/验证结果 | 包可重开 verify；健康/适配器 store 不改 | 缺 baseline/坏包/篡改/超限明确失败；verify 只读 |
| W-14 | 来源键规范化/暂停集合/Gate 真值 | 入队 + Runner waiter + 批量取消→Core/Store/桥/UI | Pause/Resume/Cancel Pending Source 与计数 | AppPrefs 暂停集合重启保留；队列/claim/优先级不丢 | 运行中/活跃 claim 不取消；满 64/坏偏好安全；waiters 恢复 |
| V-14 | pack schema/decode 校验/冲突策略 | VideoEditorStore→Transfer Core/Service→桥/Sheet | 导出文件、导入预览映射/冲突/应用结果 | 导入方案随工程保存；opaque 保留；一 undo | 坏包/过期/stale/映射冲突/容量拒绝零改动；源工程不变 |
| I-13 | manifest/expected/scan/output 规则 | 只读扫描→临时复制→exact 校验→原子输出 | 孤儿列表/字节/整理结果 | 新包可被 ImagePro 打开/save/重开；源包不变 | 缺层/symlink/坏包/输出冲突/overwrite 回滚；失败清理 |
| O-15 | options/capabilities/parts 白名单 | 解包→Core XML 清理→重打包/回读→新文件 | 预览计数/选项/结果/警告 | 输出可被对应 reader 打开/重新 preview 计数清零 | 现代评论/坏包/复杂修订计数/未改部件校验/输出冲突；源不变 |

### 10.2 定向 E2E 与回归矩阵（目标数；落地实测回填）

| 条目 | 新/更新定向 E2E | 直接回归 | Harness ≥ |
|---|---|---|---|
| P-14 | `promotion-publication-audit` ≥18 | `promotion-publication` 40、`promotion-receipt-revocation` 18、`promotion-report-snapshot`、`promotion-report-pack-verify`、`promotion-cadence`、`promotion-accounts` | 20 |
| B-13 | `filter-list-history` ≥18 | `filter-list-manifest`、`filter-lists-custom`、`site-adblock` | 18 |
| A-13 | `model-profile-health` ≥18 | `model-profile-portable`、`model-pin`、`profile-offscreen`/`profile-target` | 18 |
| F-13 | `dpp-adapter-checkup` ≥18 | `dpp-selector-health`、`dpp-studio-preview`、`dpp-studio-trial`、`dpp-adapter-history`、`dpp-adapter-history-diff`、`dpp-studio-receipt-export` | 20 |
| W-14 | `resident-queue-source` ≥16 | `resident-queue`、`resident-queue-control`、`resident-queue-pause`、`resident-queue-order`、`resident-queue-dedupe`、`resident-queue-takeover` | 16 |
| V-14 | `video-mix-pack` ≥18 | `video-mix-snapshots`、`video-project-pack`、`video-project-relink`、`video-project-save-history`、`video-parity` | 18 |
| I-13 | `image-project-compact` ≥16 | `image-project-save`、`image-project-history`、`image-project-history-manage`、`image-project-collect`、`image-link`、`image-export-integrity` | 16 |
| O-15 | `office-cleanup-copy` ≥18 | `office-metadata-sanitize`、`docx-revisions`、`docx-comment`、`docx-edit`、`pptx-comments`、`pptx-edit`、`office-backup-history`、`office-preflight` | 22 |

- 所有 E2E 自动/封闭/后台（`--no-activate`，不要求前台），loopback 假端点在 `try/finally` 清理并核对端口/进程；不碰 `/Applications/Desire.app`；不改用户真实偏好/活动档案；环境不满足退出码 3 不计通过；每项自己的定向检查跑一次并记录，不全量 190/agent-eval/perf。
- 发版默认闸门：`release-gates.sh 0.9.42`（增量 Release 0 警告记录 + smoke 48/48）；若实现触达共享启动/Agent 回合/审批/WebView 容器，按 §4.2 加对应回归/点名；不默认 perf。

### 10.3 第 0 天 Go/No-Go（编码前最小验证，失败则裁剪/顺延并记录）

| 条目 | 第 0 天检查（本地/只读/临时） | Go 条件 | No-Go 处置 |
|---|---|---|---|
| P-14 | 核对 `PromotionPublicationAttempt` 旧 JSON/可选 `submittedAt` 兼容、`PromotionPublicationStore` journal 上限/并发锁、报告包验证模式 | 旧 attempt 解码不丢；导出不含 title/body 的 Core 夹具可测；verify 可抓篡改 | 若 journal 并发读取无法安全快照，改从 `attempt` 快照（仍只读）并在 §14 记录；不半交 |
| B-13 | 实测 WKContentRuleList 临时 probe identifier 编译/删除与 canonical 编译；读 `fetchAndCompile`/`compile` 时序 | 临时 probe 可编译任意历史文本；失败不改 canonical/内存 active；历史目录写入/回读可测 | 若 WebKit 临时标识不稳，改为先捕获旧 raw/编译 canonical 并验证失败回滚 raw 路径，记录偏差；不交无回滚保护版本 |
| A-13 | 抽取 `AIConnectivity` 请求构造函数；用 loopback 假端点确认流式首行/401/超时分类；检查 Keychain 读取路径 | 分类稳定、无响应体/密钥外泄；并发/超时可用；profile 不改 | 若请求构造抽取风险大，保留 `probeChat` 不变新增 `probeChatHealth` 共用请求 builder 测试；不宣称复用 |
| F-13 | 核对 `DPPSelectorHealthCore.Snapshot` Codable 与 bridgeJSON；确认 adapter `DPPAdapter` 编解码白名单；快照 diff 纯逻辑夹具 | 同适配器两快照 diff 方向稳定；包导出/verify 可测；无敏感字段 | 若审核包包含 adapter.json 出现版本兼容问题，先导出 adapter 摘要+protocol（记录版本），不半交 verify |
| W-14 | 核对 `BackgroundAgentRunner.waitForSlot/wakeQueueWaiters` waiter 生命周期与取消/暂停边界；偏好数组读写 | 暂停来源等待者不阻塞其它来源、恢复可唤醒、不误撤 running | 若 waiter 改动风险超预期，先交来源暂停准入+按来源取消+持久化（runner 启动门控记偏差后续），不破坏现有队列 |
| V-14 | 构造含 audio/video/text 轨和方案的双工程夹具；核对 `TimelineCore.Track` 顺序/名称、`VideoMixSnapshotCollection` opaque 保真、VideoEditorStore commit/undo | 两工程映射/冲突/一步 undo 可测；opaque 不丢；无媒体字段 | 若跨项目映射 UI 来不及，先交 pack 格式+同名映射+桥/confirm 主体，UI 简化但功能完整记录；不交无校验导入 |
| I-13 | 实测 `.desimage` 非 exact 打开容忍 orphan、exact 保存校验；枚举 symlink/目录、复制/回读速度 | 无孤儿源/带孤儿源/损坏源分支可测；exact 新包可被 ImagePro 打开 | 若 exact helper 无法复用，抽公共 `ImageProjectPackageInspector` 保持单一实现；不复制分叉校验 |
| O-15 | 构造带批注/简单+复杂修订/宏/现代 PPTX 评论的最小 OOXML 样本；核对现有 DocxRevisionCore 跳过清单与 PPTXCommentPatcher 检查 | 预览计数准确；DOCX/PPTX/XLSX 能力矩阵可测；输出可重新读取/未改部件字节一致 | 若 PPTX 旧式批量清理涉及太多 rels 变体，先交 DOCX 完整清理 + XLSX/PPTX 宏清理（清晰记录限制），不半交不做检测的清理 |

---

## 11. 批次、依赖与提交顺序（用户说「按默认开始」后）

1. **批 A（运营/浏览器）**：P-14 发布审计包（P0 旗舰）+ B-13 过滤历史；独立提交/构建/定向测试。P-14 依赖 PromotionPublicationStore/ReportPack 模式；B-13 依赖 FilterListStore/ManifestCore。
2. **批 B（Agent/融合）**：A-13 模型健康 + F-13 健康 diff/审核包；A-13 依赖 `AIConnectivity`/AgentPreferenceStore；F-13 依赖 F-12 健康 Store/DPPAdapterHistoryDiff 模式。
3. **批 C（VideoPro/ImagePro）**：V-14 混音迁移 + I-13 工程整理副本；V-14 依赖 VideoMixSnapshot/TimelineCore；I-13 依赖 ImageProject save/package service。
4. **批 D（自动化/Office）**：W-14 队列来源控制 + O-15 Office 清理副本；W-14 依赖 W-13 sourceKey/BackgroundAgentRunner；O-15 依赖 DocxTextPatcher/PPTXCommentPatcher/OfficeMetadataCore 输出守卫。
5. **收口**：八项各自回归、本地化三语、What's New 0.9.42 ≥3 条三语、CHANGELOG `[Unreleased]` 8 条、规划 §14 实施记录/§14.1 交付矩阵、ROADMAP/BACKLOG/README/AGENT-HISTORY/模块文档/桥文档回填、静态门、Debug 构建 0 警告；每项独立提交；`main` 不冻结；未获「发」前不推送/不发版。

- 依赖关系：P-14 无跨项新依赖；B-13 复用 FilterListStore/Manifest 事务但不改其语义；A-13 抽出请求构造共享但保持 `probeChat` 行为；F-13 只读 F-12/DPPAdapter 数据；W-14 扩展现有 queue/runner；V-14 复用 VideoMixSnapshotCollection；I-13 复用 ImageProjectPackage 校验；O-15 复用 Office metadata 输出校验/DocxRevisionCore/PPTXCommentCore。不新增通用框架/第二套队列/第二套包格式基础库。
- 共享文件拆分：`AutomationServer.swift` 每项 ep/routes/snapshot token/fixture hunk；`Localizable.xcstrings` 按项键；`tests/main.swift`、`tests/run.sh`、`tests/targeted.json` 按项块；`docs/BRIDGE.md`/`ARCHITECTURE-DECISIONS.md` 按项段落。

---

## 12. 开放问题、风险登记与候补池

### 12.1 开放问题（不阻塞默认实现，见 §14 记录决定）

- P-14 默认严格不含 title/body 是否影响审计可读性（默认按 D2 安全优先，contentHash + 远程 ID 可核对）。
- B-13 每列表 3 代/8MB/64MB 上限是否合适；是否需要“只看当前/上一版”简化；默认全保留 3 代。
- A-13 是否将结果导出为报告包（本版不做独立包，仅本地+桥/Sheet）；每次检查是否覆盖上次结果（默认仅保留最近一次，历史由诊断日志不存）。
- F-13 审核包是否把 adapter.json 作为必需文件（默认必需；verify 校验其 JSON/摘要，不安装）。
- W-14 来源暂停是否阻止新入队（默认阻止 `source-paused`，比仅延迟启动更可控；恢复可重新排队）。
- V-14 导入时是否需要允许“部分轨道跳过”（默认不：选中方案内轨道必须全部映射；用户可跳过整个方案）。
- I-13 无孤儿是否允许另存（默认允许，`alreadyCompact:true` 直接复制）。
- O-15 PPTX 是否应支持现代 threaded comments 清理（本版明确不支持并拒绝，留后续独立项；不半清）。

### 12.2 风险总表

| 风险 | 影响 | 缓解/回退 |
|---|---|---|
| 八项同时改共享桥/本地化/测试文件冲突 | 构建/提交混乱 | 固定批次/独立提交/hunk 拆分；先 Core→Service→UI→桥→测试；每项落地即验证 |
| 新导出/清理能力破坏源数据 | 用户文件丢失 | 只读源/新输出/临时写+回读/校验/失败清理/overwrite confirm/备份交换；E2E 源字节/mtime 断言 |
| 历史/健康/暂停持久化损坏 | 启动失败或误行为 | 独立新文件/偏好键；损坏 warning/过滤回退；旧文件缺键 Optional 兼容；不阻断主流程 |
| 敏感数据泄漏到审计/审核/健康/混音包 | 隐私事故 | 字段白名单/结构无敏感字段/endpoint hash/无响应体/无媒体路径/E2E sentinel + forbidden-field 校验 |
| 回滚/暂停/整理/清理半成品 | 应用状态不一致 | 事务边界：先探测/临时目录/回读/回滚；失败零改动；复杂修订/不支持格式明确拒绝或计数警告 |
| WebKit 编译/临时 identifier 行为不稳 | B-13 回滚失败或旧列表丢失 | 第 0 天实测 probe compile；先快照旧 raw/保留旧 compiled；失败恢复旧 raw；必要时记录偏差降级但不静默 |
| 运行等待者死锁/误取消 | W-14 队列卡住/任务被杀 | Gate 真值表+waiters 生命周期测试；running/活跃 claim 拒绝逻辑复用；E2E/回归 |
| 审核包/审计包格式漂移 | 旧包无法 verify | schema 固定、字段 Optional/未知字段兼容策略、verify 不缓存；只增不改版本 |
| UI 入口/本地化/桥登记漏 | 静态门红或运行不可达 | 每项 checklist：ep/routes/BRIDGE/targeted/SOURCES/main/loc/AX/snapshot/回归；最终静态门 |

### 12.3 候补池/未取合理候选（不丢弃）

- 本版未取但保留于 [ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md)：P-01/P-02/P-04/P-05 真实平台 L3/L4 与多账号团队（需用户授权/真实账号）；B-14 订阅清洗规则/扩展更新回滚（本版先做过滤列表历史）；A-14 技能使用效果导出/审批历史审计包；F-14 DPP Studio 自包含试跑/修复建议；W-15 任务配置变更历史/断点续跑增强；V-15 代理缓存清理策略/混音方案跨项目批量比较；I-14 图像工程模板/RAW/HDR spike；O-16 PDF 属性脱敏/批注修订区段清理扩展。分析报告合理候选继续作为后续规划参考，不因本版未选而丢弃。

---

## 13. 规划检查记录（2026-12-19）

- 已按 `docs/VERSION-PLANNING.md` §3 核对：八主题全部覆盖（每主题一项）；范围守卫/裁剪顺序/默认决策/开放问题/可选轨道/统一验证矩阵/五维证据/第 0 天 Go-No-Go/风险/候补池齐全；每项含用户场景、现状 file:line 证据（EXISTS/PARTIAL/MISSING）、设计契约、状态机/真值表/错误码、UI 线框、性能/安全预算、实现拆解与验收矩阵、风险回退、依赖。
- 源码复核基准：`main` `2bb2df29`（v0.9.41 已发版 tag `v0.9.41` → `b53e610b` / 构建 682；harness 9068/0、本地化 9739 键、What's New 47 个版本记录最新 0.9.41）。进入实现前按类型/API/字符串再次 grep 复核。
- 只改规划/索引文档；未改产品代码、未构建、未跑测试、未推送、未发版；`git diff --check` 通过（提交前复核）；本次不改历史规划稿/分析报告原文，新增本稿并在索引/候补池标注规划状态。

## 14. 实施记录（2026-12-19，已按默认开工，待用户说「发」）

> **状态**：八主题八项已在 `feat/v0.9.42`（基线 `main` `2bb2df29` / v0.9.41 tag `b53e610b` 构建 682，规划提交 `69fab97a`）完成实施、定向 E2E、相关回归、harness 与 Debug 构建（0 警告），每项独立提交；**未推送、未跑 Release 闸门、未发版**，等用户明确说「发」后按 `docs/VERSION-PLANNING.md` 发版流程走闸门与本地双架构 Apple Development 签名上传。
>
> **提交**：P-14 `36bee769`、B-13 `e7ac641e`、A-13 `250de9ff`、F-13 `8b0a19a9`、W-14 `34961aa3`、V-14 `8e208108`、I-13 `2ec6e527`、O-15 `f7f8e5e2`；收口文档（CHANGELOG/What's New/本稿 §14/ROADMAP/BACKLOG/README/AGENT-HISTORY）单独提交。共享文件（`AutomationServer.swift`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`docs/BRIDGE.md`、`docs/ARCHITECTURE-DECISIONS.md`）按项拆 blob/hunk 提交；每项提交含自身 Core/Service/UI/桥/本地化键/定向 E2E/模块文档。

### 14.1 交付矩阵（实际结果）

| 条目 | 提交 | 实际交付 | 定向 E2E 实测 | 相关回归实测 |
|---|---|---|---|---|
| P-14 | `36bee769` | `PromotionPublicationAuditCore/Service/Sheet` + Bridge；白名单 Entry 无 title/body/cookie/header/key、origin/verifiedURL 脱敏；`/promotion/publications/audit/preview|export|verify`；`PublicationAudit-<UTC>/{audit.json,audit.md,manifest.json}`；`promotionpublicationaudit` 快照 | `promotion-publication-audit` **25/25** | `promotion-publication` 40/40、`promotion-report-pack-verify` 全过 |
| B-13 | `e7ac641e` | `FilterListHistoryCore/Service/Sheet` + `FilterListStore` 捕获/回滚事务（probe compile、before-rollback、generation 取消）；`/filters/history|history/diff|history/restore|history/clear`；`filterlisthistory` 快照 | `filter-list-history` **20/20** | `filter-list-manifest` 24/24、`filter-lists-custom` 全过 |
| A-13 | `250de9ff` | `ModelProfileHealthCore/Store/Service/Sheet` + `AIConnectivity.probeChatOutcome`；非密钥指纹、并发 3/超时 1–30s（默认 8）、最多 32、无 key 不发请求；`/ai/profiles/health|health/check`；`model-health.json` 持久化；`modelprofilehealth` 快照 | `model-profile-health` **21/21** | `model-profile-portable` 全过 |
| F-13 | `8b0a19a9` | `DPPSelectorHealthDiffCore` + `DPPAdapterCheckupCore/Service/Sheet` + Bridge；按 path 回归 diff/指纹变化；`DPPAdapterCheckup-*/{adapter.json,checkup.json,checkup.md,manifest.json}` 导出与只读 verify；`dppadaptercheckup` 快照 | `dpp-adapter-checkup` **27/27** | `dpp-selector-health` 22/22、`dpp-adapter-history-diff` 25/25 全过 |
| W-14 | `34961aa3` | `ResidentQueueSourceControlCore`、`ResidentQueueStore` 来源暂停/按来源取消/64 上限/持久化；`BackgroundAgentRunner` waiter 门控；`/resident/queue/source/pause|cancel`；Jobs UI 来源控制；`residentqueuesource` 快照 | `resident-queue-source` **16/16** | `resident-queue` 全过、`resident-queue-pause` 全过、`resident-queue-dedupe` 15/15 全过 |
| V-14 | `8e208108` | `VideoMixTransferCore/Service/Sheet` + Bridge；`desire-video-mix/1` 便携包（≤1MB、无媒体路径/UUID）、预检映射与冲突策略/10min plan/一步 undo；`/video/project/mix/export|import/preview|import/apply`；`videomixpack` 快照 | `video-mix-pack` **30/30** | `video-mix-snapshots` 全过、`video-project-pack` 全过 |
| I-13 | `2ec6e527` | `ImageProjectCompactCore/Service/Sheet` + Bridge；只读预览孤儿/字节、仅复制 manifest+expected 层/蒙版、exact 校验/原子安装/overwrite 备份恢复；`/image/project/compact/preview|apply`；`imageprojectcompact` 快照 | `image-project-compact` **24/24** | `image-project-save` 全过、`image-project-history` 全过 |
| O-15 | `f7f8e5e2` | `OfficeCleanupCore/Service/Sheet` + Bridge + 三个查看器入口；DOCX 批注/简单修订 accept|reject/宏、PPTX 旧式批注/宏（现代 threaded 拒绝 removeComments）、XLSX 仅宏；重打包+`unzip -t`+回读/未改部件哈希/语义校验；`officecleanup` 快照 | `office-cleanup-copy` **33/33** | `office-metadata-sanitize` 22/22、`docx-revisions` 全过、`pptx-comments` 全过 |

### 14.2 实现决定与偏差记录

- **P-14**：Markdown 表格转义改为统一在行级只执行一次（避免用户名/origin 的双重 `\|` 转义）；审计包与预览只读，不改 attempts/journal、不触发布动作。E2E 通过向封闭实例播种 journal 后 hermetic 重启验证已持久化 attempts 的导出/校验路径（不绕过产品 journal 读取）。
- **B-13**：每列表最多 3 个有效版本（8MB/版本、64MB 总量），损坏/缺文件只标 invalid 不删除；更新前捕获旧 raw，回滚先 probe compile 再保存 `before-rollback` 后以 canonical id 编译安装，失败保持旧列表；E2E 以 loopback 可切换订阅源验证 3 代裁剪/diff/restore/clear。
- **A-13**：指纹只含非密钥配置与 header 名哈希；空 `profileIDs` 返回 `profiles-empty`（与未配置一致），未知 ID `profile-not-found`，非数字 timeout `invalid-input`；显式 check 只写 `model-health.json`，不改 profiles/active/fallback/bypass/Keychain；无 key/坏配置不发请求。
- **F-13**：审核包 `files` 回执含 4 项（adapter/checkup/markdown 的摘要 + manifest.json 摘要），manifest 内仍固定 3 文件；导出未知适配器/未知快照返回 `adapter-not-found`/`snapshot-not-found`；只读 verify 对缺失目录返回 `ok:false` + `missing-file` issue（不写盘）；forbidden key 扫描覆盖注入的页面文本键。
- **W-14**：`ResidentQueueSourceControlCore.normalized` 统一规范并拒绝控制字符/超长来源键；来源暂停集合经 `AppPrefs.defaults` 持久化（≤64），暂停来源新入队 `source-paused` 零写、已排队 waiter 保持不阻塞其它来源；按来源取消复用 running/活跃 claim 判定，stale/损坏 claim 可清。E2E 通过全局暂停固定队列避免 runner 自动消费待测行，并跨 hermetic 重启验证暂停集合持久化。
- **V-14**：包 `exportedAt` 归一化到整秒，匹配 ISO-8601 编解码回读校验（修复导出回读误判）；导入计划绑定目标工程轨道签名，目标轨道变动后 `plan-stale`；冲突 replace 需 `confirmReplace` 且保留现有 snapshot ID；不修改当前混音。
- **I-13**：文件枚举对 `/var` 临时目录的 `/private/var` 前缀做归一化，避免把正常临时包误判越界；孤儿统计包含隐藏/临时文件但只复制 expected 集合；输出父目录必须存在且拒绝隐藏/历史/符号链接/源内路径；覆盖先隐藏备份+验证失败恢复。
- **O-15**：临时目录枚举同样做 `/private` 前缀归一化；不复制/保留任何未改部件以外的变更，重打包后二次解包逐文件哈希+语义回读；现代 threaded 批注请求 removeComments 拒绝 `unsupported-modern-comments`（仅宏仍可清），复杂修订保留计数并 warning `complex-revisions-kept`，签名存在 warning `signature-invalidated`。
- **本地化**：为避免静态字符串符号冲突，去掉/合并仅差省略号的键（如 `Clean Copy`/`Clean Copy…`），统一使用非省略号标题键并让动作按钮复用；新增 127 条功能键 + 8 条 What's New 三语键。
- **开放问题**：按 §0.3/§12.1 默认处理；未新增同步域/Rust 工具/第二套队列或包格式；未触碰 `/Applications/Desire.app`、App Sandbox 或真实账号/发布。

### 14.3 验证与收尾

- 定向 E2E：八项新套件全部通过（P-14 **25/25**、B-13 **20/20**、A-13 **21/21**、F-13 **27/27**、W-14 **16/16**、V-14 **30/30**、I-13 **24/24**、O-15 **33/33**）。
- 相关回归实跑全过：`promotion-publication`、`promotion-report-pack-verify`、`filter-list-manifest`、`filter-lists-custom`、`model-profile-portable`、`dpp-selector-health`、`dpp-adapter-history-diff`、`resident-queue`、`resident-queue-pause`、`resident-queue-dedupe`、`video-mix-snapshots`、`video-project-pack`、`image-project-save`、`image-project-history`、`office-metadata-sanitize`、`docx-revisions`、`pptx-comments`（均以独立封闭实例 `--no-activate` 运行；未重跑无关全量/190/agent-eval/perf）。
- `tests/run.sh`：**9197 项，失败 0 项**（新增 8 Core 测试块与全部 Core 源文件；本地化覆盖 9865 键三语齐全、无死键；本地化格式串 1196 键 0 问题；约定巡检 1825 文件零违规；定向登记表 348 改动面全有效；What's New 48 个版本记录最新 0.9.42；路由/工具/截图等静态门全过）。
- Debug 构建：`xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Debug build CODE_SIGNING_ALLOWED=NO` 成功、**0 警告**（`/tmp/desire-v0942-build7.log`；未跑 Release 构建，闸门留待用户说「发」）。
- 清理/边界：所有 E2E 使用封闭实例/临时目录/loopback 假端点并在脚本内清理；未触碰用户正式版、真实偏好与 `/Applications/Desire.app`；分支 `feat/v0.9.42` 未推送、未合并、未发版。
- 收口文档：`CHANGELOG` `[Unreleased]` 8 条、`WhatsNewCatalog` 0.9.42 四条三语、本稿 §14、`docs/ROADMAP.md`/`docs/README.md`/`docs/ROADMAP-BACKLOG.md`/`docs/AGENT-HISTORY.md`、`docs/BRIDGE.md`/`docs/ARCHITECTURE-DECISIONS.md` 与模块专章（MODULE-VIDEOPRO/MODULE-IMAGEPRO/OFFICE-SUPPORT/OPERATIONS-PUBLICATION-PIPELINE）均已回填。

## 15. 发版记录（2026-12-19，用户「发」）

- 用户明确说「发」。`feat/v0.9.42`（`032739b2`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.42` 在 main 提交回执 **`74d17a5d`**（针对 `032739b2`：`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped），回执提交后推送 `main`。
- `scripts/release.sh 0.9.42`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）创建/推送 `release/v0.9.42`，冻结提交 **`02cbab71`**（版本 0.9.42 / 构建 **683**，CHANGELOG 冻结 + website zh/en/llms/sitemap 同步；脚本内 `tests/run.sh` **9197/0**、本地化 **9865** 键、What's New **48** 个版本记录最新 0.9.42、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB07C4F1DC2A0403508874B6EBE6A98F04`，Team `F8JZTX6J52`）完成双架构 Release 构建（各 0 警告）与签名/打包/上传回验：arm64 `Desire-v0.9.42-macos-arm64.zip` **78,005,241 B** SHA-256 `8c77d0d455a8cc7ffacdf799661c6f0151567da5be52a51468b8f5ba0adf4662`；x86_64 `Desire-v0.9.42-macos-x86_64.zip` **81,988,793 B** SHA-256 `7dfb2c07fa02c577c938ee487d8d6715bde07cf9ad8277b83c734882b9b7a00f`；`SHASUMS256.txt` **195 B** SHA-256 `3197de8b7ef7f4a956c65f198a8cd24b3186abf8612e21a36680c89410287fef`；`rollout.json` **35 B** SHA-256 `0c1670c9800ac12325ee41046eee53385263aa454f291403d4f9f7f998fdc85f`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.42` → `02cbab71faed1bdfe0be73d5c496f8d4732cc498`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.42 ；`release/v0.9.42` 已 ff 合回 main 并推送 `main`；本规划稿/ROADMAP/README/BACKLOG/AGENT-HISTORY 发版后回填提交在 main（tag 仍指 `02cbab71`）。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/构建进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。
