# v0.9.38 规划稿（2026-12-18）—— 带得走 · 核得清 · 改得稳

> **状态**：**已发版**（2026-12-18，tag `v0.9.38` → `ef6a0519` / 构建 **679**；本机 Apple Development 签名双架构构建上传，闸门回执 `90e04344`、冒烟 48/48；发版记录见 §15）。基线：`main` / `6a7dc7be`（v0.9.37 已发版，tag `v0.9.37` → `bf2ce175` / 构建 **678**）；八项按默认 D1–D11 在 `feat/v0.9.38` 逐项提交并完成本地验证（实现提交与验证数字见 §14），37→38 签名过渡真实回放 15/15。
> **主题**：八个产品主题全部覆盖，每主题一项：**⑧ 运营 P-10（P0 旗舰，交付包独立核验）+ ① 浏览器 B-09（下载文件完整性基线核验）+ ② Agent A-09（技能目录整树版本快照与回滚）+ ③ 融合 F-09（Studio 本地执行回执脱敏审核包）+ ④ 自动化 W-10（待跑队列暂停/恢复与取消等待者）+ ⑤ VideoPro V-10（工程素材自包含收集包 `.dtlpack`）+ ⑥ ImagePro I-09（`.desimage` 多代备份历史与指定恢复）+ ⑦ 办公 O-11（源版本冲突保护全写入口覆盖）**。
> **参考文档定位**：`docs/ROADMAP-BACKLOG.md`、v0.9.37 规划稿 §13.3、`docs/ANALYSIS-*-2026-12-16.md`、`docs/OPERATIONS-*.md`、`docs/SIGNING.md` 仅作**取项与方向辅助参考**，不是事实结论或固定范围；所有现状按 2026-12-18 当前 `main` 源码复核（见 §13），分析报告原文不改写、后续只在报告末追加结论链接；未取合理候选保留在 `ROADMAP-BACKLOG.md`。
> **范围守卫**：不新增同步域（全部为本机文件/本机偏好/本机队列，不碰同步模型与后端白名单）；不新增 Agent 工具名（`toolDefs` 保持 351，不改 `agent-eval` 用例数）；不新增 Rust 提取器（⑬ desire-tools 本版无，保留 `scripts/check-rust.sh`）；不重写 Agent 回合、DB/队列引擎、WebKit/Office/VideoPro/ImagePro 底层引擎；不触碰 `/Applications/Desire.app`、不重开 App Sandbox、不要求前台/系统授权/守屏；不做真实平台 L3/L4、不登录真实账号、不自动发布/回复/私信；不伪造“已验证”或“无缺失”。
> **可选轨道（2026-12-18）**：⑪ DPP：F-09 承接 Studio 回执历史做脱敏审核包导出，不新增协议/适配包 schema，DPP 一致性回归随 F-09；⑫ Website：仅随发版同步版本号/下载链接/llms/sitemap，不做新页面；⑬ desire-tools：本版**无新增 Rust 提取器**，保留 `scripts/check-rust.sh`。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-10** 周报交付包独立核验 | 新编号，承接 P-09，**P0 旗舰** | M | `PromotionReportPackVerifyCore/Service` + 只读 pack 校验（manifest/schema/文件字节/哈希/快照一致性）+ Verify Sheet/桥 |
| ① 浏览器基础 | **B-09** 下载文件完整性基线与核验 | 新编号，承接 B-02/下载检查 | M | `DownloadVerificationCore/Service` + `HistoryItem.sha256` 可选持久化 + 校验 Sheet/桥 |
| ② Agent 基础 | **A-09** 技能目录整树版本快照与回滚 | 新编号，承接 A-08/A-06 | M–L | `SkillTreeHistoryCore` + `SkillHistoryStore` 目录级版本（含 companion 文件）+ 文件变更 diff + 原子回滚 |
| ③ 融合 | **F-09** Studio 本地执行回执脱敏审核包 | 新编号，承接 F-08 | S–M | `DPPStudioReceiptExportCore/Service` + `receipts.json`/`receipts.md`/`manifest.json` 新目录包 + 桥/Sheet 按钮 |
| ④ 自动化 | **W-10** 待跑队列暂停/恢复 + 取消等待者 | 新编号，承接 W-09/W-04 | M | `ResidentQueueControlCore` 启动闸门 + 暂停偏好持久化 + `waitForSlot` 可暂停/可取消 + UI/桥 |
| ⑤ VideoPro | **V-10** 工程素材自包含收集包 `.dtlpack` | 新编号，承接 V-07/V-09 | M–L | `VideoProjectPackCore/Service` + 素材/LUT 内容寻址收集 + `project.dtl`/`manifest.json` + 只读校验/打开映射 |
| ⑥ ImagePro | **I-09** `.desimage` 多代备份历史与指定恢复 | 新编号，承接 I-08 | M | `ImageProjectBackupHistoryCore/Service` + 3 代历史备份轮换 + 列表/指定恢复 + 既有 `.bak`/recover 兼容 |
| ⑦ 办公能力 | **O-11** 源版本冲突保护全写入口覆盖 | 新编号，承接 O-03/O-10 | M | 统一 `OfficeSourceSnapshot` 接入 `DocxRevisionPanel`/`PPTXCropSheet`/`PresentationViewerView` 删除批注 + 冲突另存/重载/取消 + 桥/快照 |

**容量与批次**：P-10 旗舰先行；不增第九项，八项各自独立提交、独立验证、随交定向 E2E/harness/回归；若某项第 0 天 Go/No-Go 失败，按 §11.4 裁剪该整项并在规划稿记录，不做半项。

### 0.2 不做与非目标

- **不重做已存在能力**：不重新规划 P-09 冻结/导出本身、V-09 渠道交付包校验、I-08 单份 `.bak` 原子保存/恢复、A-08 导入预检/整目录一次备份、F-08 回执记录/清空/脱敏入库、W-09 取消/满队列拒绝、O-03 已覆盖的三个文本编辑器、O-10 PDF 预检；只在各自剩余缺口上补闭环（见 §0.4）。
- **不改变底层引擎/限额**：不改 `DownloadStore` 多引擎状态机与断点恢复；不改 `SkillStore` 导入预检大小上限（200 文件/4MB/16MB 沿用为历史快照上限）；不改 `TimelineCore`/导出引擎/ImagePro 图层模型/Office ZIP 部件结构；不改 250MP、XLSX 20k 护栏。
- **不新增同步域**：P-10 校验只读本地包；B-09 sha256 本地历史；A-09 历史在 `StorageRoot/skill-backups/`；F-09 回执包只写用户目录；W-10 暂停标志只在本机偏好；V-10/I-09 为本地文件；O-11 仅本机文件保护。全部不写 `Sync*`、不进 `PromotionStore` 同步域、不改服务端模型。
- **不扩大网络/权限/平台动作**：不联网核验、不调用真实账号、不上传任何导出包；B-09/F-09 绝不改源文件/回执历史；V-10/I-09/Office 写入只落新文件或显式确认的恢复/保存，不覆盖源工程/源文件；不读取/记录密钥、填充值、附件正文。
- **明确不做/暂缓**：`F-06` 有限表达式、`W-07` 持久 Webhook 投递、`V-05/V-06` HDR/嵌套序列、`I-06` RAW/CMYK/PatchMatch/超大图分块、`O-07` 50k 流式/公式引擎/自由白板、`P-01/P-02/P-04` 真实平台与团队化；继续留在候补池，不因本版未取丢弃。

### 0.3 默认决策（用户说「按默认开始」即按此实施）

- **D1（P-10 校验形态）**：pack 固定为 `manifest.json` + `report.md` + `report.json` 三文件；`schema` 必须为 `promotion-report-pack/1`；校验只读、不修复、不重写，`report.md` 必须逐字节等于 `report.json` 内快照的 `markdown` UTF-8，`report.json` 必须通过 `PromotionReportArchiveCore.verify(snapshot)`，且 `snapshot.id/contentSHA256/periodDays` 与 manifest 一致；大小上限沿用 P-09（manifest 64KB、md 2MB、json 5MB）；额外未知文件只报 warning、不使 `ok=false`。
- **D2（B-09 基线时机）**：Rust 引擎完成时已有的 `sha256` 继续保存；WebKit/URLSession 不在下载完成时自动做全量哈希——用户在「Verify File…」中首次显式「Record Baseline」才计算并保存 SHA-256；校验/记录基线只在后台流式读文件，1MB 分块，可取消，不写源文件；旧 `HistoryItem` 缺 `sha256` 继续解码为 `nil`。
- **D3（A-09 版本格式）**：树快照目录 `StorageRoot/skill-backups/tree-history/<safeName>/<versionID>/`，`versionID = tree-<UTC yyyyMMdd-HHmmss-SSS>-<uuid8>`；每份 `manifest.json` + `files/` 镜像；最多保存最近 10 个树版本，连续相同内容快照去重；既有 `.md` 单文件历史保持可读可恢复（`restore` 只写 `SKILL.md`，并先给当前树做快照）；树恢复替换整目录、失败回滚；上限 200 文件 / 4MB 单文件 / 16MB 总量。
- **D4（F-09 审核包）**：导出到用户选定已存在目录下的新文件夹 `StudioReceipts-<UTC yyyyMMdd-HHmmss>/`，内含 `receipts.json`（schema `dpp-studio-receipts-export/1`）、`receipts.md`、`manifest.json`（schema `dpp-studio-receipts-pack/1`，逐文件 bytes/SHA-256），从既有 ≤50 条脱敏回执派生，永不包含 fill/select 值，`platformVerified` 固定 `false`；已存在目标 `output-exists` 不覆盖；历史为空 `history-empty`。
- **D5（W-10 暂停语义）**：暂停只阻止**尚未开始的待跑队列条目**出队与启动，不停止已在运行的作业，不删除队列条目；暂停状态持久化在 `AppPrefs.defaults` 键 `jobs.residentQueuePaused`（默认 false）；启动时若暂停，`adoptPersistedQueue` 跳过接管并保留队列；恢复时唤醒等待者并触发 `resumePending`；取消/清空/移除队列条目必须让对应 `waitForSlot(queueID:)` 等待者立即醒来并返回 `queue-cancelled`（不得在条目删掉后仍启动）。
- **D6（V-10 包格式与范围）**：输出为全新目录 `<name>.dtlpack`，结构 `manifest.json`（`video-project-pack/1`）+ `project.dtl` + `files/<sha256>.<ext>`（素材与 LUT 内容寻址，重复内容只存一份）；引用范围 = 工程 `sources` + 所有 clip `sourceURL` + 所有非空 `colorGrade.lutPath`；缺失/不可读引用阻断 `missing-media`/`unreadable-media`，不静默跳过；不设固定总大小上限，但需检查目标卷可用空间（总量 + 64MB 余量，`insufficient-space`），流式 1MB 复制+哈希，临时目录验证后改名，不覆盖已有输出；打开 pack 时把引用映射到包内文件，不修改源素材/原工程。
- **D7（I-09 备份历史）**：保留现有固定 `.bak` 与 `recover(confirm:true)` 语义；新增与目标同父目录的隐藏目录 `.<targetName>.history/`，每次成功保存时把旧 `.bak` 轮换进历史（最多保留 3 份，最新 `.bak` 之外），失败时滚动回滚旧 `.bak`/目标；历史条目损坏不崩溃、列表中标注；指定历史恢复需 `confirm:true`，先复制并校验到临时目录，再按同一原子换入流程把当前目标保留为 `.bak` 并让选中的历史版本成为目标，失败回滚。
- **D8（O-11 冲突覆盖）**：三个未覆盖的原位写入入口统一使用 `OfficeSourceSnapshot`：`DocxRevisionPanel`（修订接受/拒绝、添加/回复/删除批注）、`PPTXCropSheet`（裁剪保存）、`PresentationViewerView`（删除批注）；打开时抓 stamp，写前检查 `sourceStillMatches()`，冲突弹 `OfficeSourceConflictSheet` 提供「重载 / 另存副本 / 取消」，另存基于打开时快照执行补丁，不把旧索引套到外部新版本；`PresentationViewerView` 的 `replaceImage` 是输出新文件、不改源，不在本项强制范围（保留为后续）。
- **D9（五维证据与验证）**：每项独立 commit；Core Foundation-only（P-10/F-09/V-10/I-09/B-09/A-09/W-10/O-11 可测部分进 harness，新增文件同步 `tests/run.sh` SOURCES）；每项登记一个定向 E2E area（`tests/targeted.json`）；只跑改动面 + harness + 相关回归；测试全部后台/封闭/自动，不触安装版、不要求前台/授权/守屏；环境不足走退出码 3/跳过，跳过不算通过。
- **D10（可发现性与文档）**：新桥端点全部在 `AutomationServer.swift` 用 `ep(...)` 文档化，并同步 `docs/BRIDGE.md`（O-11 同步 `docs/OFFICE-SUPPORT.md`，A-09 同步技能历史文案，V-10 同步 `docs/MODULE-VIDEOPRO.md`，I-09 同步 `docs/MODULE-IMAGEPRO.md`，W-10 同步 `docs/ARCHITECTURE-DECISIONS.md` 中相关队列决策或追加小节）；新 UI 全部三语 `Localizable.xcstrings`（en/zh-Hans/zh-Hant）与 AX 标识；离屏快照夹具注册 `panelSnapshot` 并保证 init 备好数据；不新增工具名、`tests/tool-names` 夹具不变。
- **D11（发布签名）**：v0.9.38 发版不在此规划阶段执行；当用户说「发」后，按 `docs/SIGNING.md` 使用 `DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`（Apple Development，Team `F8JZTX6J52`，identity SHA-1 `5080CCBB…`）签名，发布前用 v0.9.37→v0.9.38 临时副本/假 feed 回放验证 `UpdateSigningPolicyCore` 接受过渡，再做闸门/构建/上传。

### 0.4 已核实剔除（2026-12-18，不再重复规划）

| 被误认为缺口/已经存在的能力 | 当前已存在及源码依据 | 本版只做什么 |
|---|---|---|
| P-09 导出包生成时回读校验 | `PromotionReportArchiveService.export` 写后回读 md/json/manifest、校验哈希与快照（`PromotionReportArchiveService.swift:179-224`） | P-10 只做**事后**对已有目录的独立只读核验，不重做导出 |
| 渠道交付包校验范式 | `VideoDeliveryVerifyCore/Service` + `/video/channel-export/verify`（v0.9.37 V-09） | P-10 借鉴结构但不复用渠道 schema；各自独立格式/错误码 |
| 下载安全/哈希检查 | `DownloadInspector.inspect` 已算 size/SHA-256/codesign/quarantine、`DownloadInspectionSheet` 展示；`DownloadItem.sha256` 内存字段（`DownloadItem.swift:23`） | B-09 补**基线持久化+对比状态**，不重写 Inspector；现有 /downloads/inspect 行为不变 |
| 技能版本历史/恢复 | `SkillHistoryStore` 已有 `.md` 快照/10 份/行 diff/恢复（`SkillHistoryStore.swift:35-130`；`SkillHistorySheet.swift`）；A-08 已有整包导入备份 | A-09 补 companion 文件的**整树**快照与整目录恢复，兼容旧 `.md` 版本 |
| Studio 回执历史与脱敏 | `DPPStudioReceiptHistoryCore/Store/Sheet` 已有记录/50 条上限/清空/复制摘要（v0.9.37 F-08） | F-09 只补审计包文件导出（JSON/MD/manifest），不重放入库/脱敏逻辑 |
| 待跑队列可见/取消/满拒绝 | `ResidentQueueStore` + `ResidentQueueControlCore` + `ResidentQueueRowsView` + 桥（v0.9.37 W-09） | W-10 只补暂停/恢复与取消等待者（不重做取消真值表/容量） |
| 图片工程原子保存/单份 `.bak` 恢复 | `ImageProjectSaveCore`/`ImageProjectPackageService.save/recover`（v0.9.37 I-08） | I-09 只加多代历史轮换/列表/指定恢复，既有 `.bak`/recover 不改契约 |
| 办公源冲突保护基线 | `OfficeSourceVersionCore/IO`、`OfficeSourceSnapshot`、`OfficeSourceConflictSheet`；`DocxParagraphEditorView`、`PresentationTextEditorSheet`、`PPTXCommentSheet` 已接入 | O-11 只覆盖尚未接入的修订/裁剪/删批注入口，不重写快照/补丁核心 |
| 视频工程保存/加载/重链 | `VideoEditorStore.saveProject/loadProject/relinkSource`、`TimelineCore.Project.sources`/`SourceRef`/`ColorGrade.lutPath` 已存在 | V-10 只补自包含收集包/校验/打开映射，不改时间线/导出引擎 |

---

## 1. ⑧ 运营 P-10：周报交付包独立核验（P0 旗舰，M）

### 1.1 用户场景与现状依据

**用户场景**：运营把 P-09 导出的 `PromotionReport-…` 目录发给主管/归档/拷贝到另一台 Mac；几个月后打开前想确认包没有缺文件、没有改字节、`report.md` 与 `report.json` 一致、manifest 没骗人。P-09 只在**导出当时**回读校验（`PromotionReportArchiveService.swift:202-218`），没有事后核验命令；拷贝/解压/云同步后损坏无法发现。

**当前源码复核（2026-12-18，main `6a7dc7be`）**：
- `PromotionReportArchiveCore` 已有 `Snapshot`、`Meta`、`sha256Hex`、`makeSnapshot`、`verify(snapshot)`、`encode/decode`（`PromotionReportArchiveCore.swift:64-135,180-295`）；`verify` 重算 `markdownSHA256` 与 canonical `contentSHA256`。
- 导出 pack 结构写死在 `PromotionReportArchiveService.export`：`schema = "promotion-report-pack/1"`、`snapshotID/createdAt/periodStart/periodEnd/periodDays/snapshotContentSHA256/files[{path,bytes,sha256}]`（`PromotionReportArchiveService.swift:179-198`）；`files` 仅 `report.md`、`report.json`。
- 桥只有 `/promotion/reports/freeze|list|detail|export|delete`（`AutomationServer.swift:1294-1298,2851-2859`）；`PromotionReportArchiveSheet` 只有 `Export Pack…`/`Delete`/`Copy Markdown`（`PromotionReportArchiveSheet.swift:110-130`）；无任何目录核验函数/端点/UI。

### 1.2 设计契约

新增 **Foundation-only（+ CryptoKit）`Features/Promotion/PromotionReportPackVerifyCore.swift`（进 `tests/run.sh`）**：

```swift
nonisolated enum PromotionReportPackVerifyCore {
    static let schema = "promotion-report-pack/1"
    static let maxManifestBytes = 64 * 1024
    static let maxMarkdownBytes = 2 * 1024 * 1024
    static let maxReportJSONBytes = 5 * 1024 * 1024

    enum Severity: String, Codable, Sendable { case error, warning }
    struct Issue: Codable, Equatable, Sendable {
        var severity: Severity
        var code: String
        var path: String
        var detail: String
    }
    struct Report: Equatable, Sendable {
        var ok: Bool
        var schema: String?
        var snapshotID: UUID?
        var checkedFiles: Int
        var missingCount: Int
        var sizeMismatchCount: Int
        var hashMismatchCount: Int
        var warningCount: Int
        var errorCount: Int
        var issues: [Issue]
    }
    static func verify(manifestData: Data, markdownData: Data, reportJSONData: Data) -> Report
}
```

**核验真值表（全部按序检查，聚合所有问题，最多 50 条 issue）**：

| 检查 | 不通过 code | 备注 |
|---|---|---|
| manifest 解码/JSON 对象；schema == `promotion-report-pack/1` | `manifest-invalid` / `unsupported-schema` | schema 不匹配不猜版本兼容 |
| `snapshotID` UUID、`snapshotContentSHA256` 为 64 hex、`periodDays` 1…90、`files` 恰含 `report.md`/`report.json` 各一次 | `invalid-manifest-entry` | 未知/重复路径/绝对路径/`..` 都拒绝 |
| `report.md` 大小 ≤2MB、`report.json` 大小 ≤5MB | `file-too-large` | 先看磁盘字节数再读 |
| 每个文件实际字节 == manifest.bytes | `size-mismatch` | 累计 `sizeMismatchCount` |
| 每个文件 SHA-256 == manifest.sha256 | `hash-mismatch` | 流式或整数据（≤5MB）；累计 `hashMismatchCount` |
| `report.json` 解码 `PromotionReportArchiveCore.Snapshot` 且 `verify(snapshot)` 为真 | `snapshot-invalid` | 复用核心校验，不重复实现哈希口径 |
| `snapshot.id == manifest.snapshotID`、`snapshot.contentSHA256 == manifest.snapshotContentSHA256`、`snapshot.periodDays == manifest.periodDays` | `snapshot-mismatch` | 防 manifest 与内容拼接 |
| `Data(snapshot.markdown.utf8) == report.md` 字节且 `snapshot.markdownSHA256 == sha256(report.md)` | `report-md-mismatch` | 防两份文件内容分叉 |
| 目录内额外文件（非三件套） | `unexpected-file`（warning） | 不阻断 `ok`；列出相对路径 |

`ok = errorCount == 0`；`checkedFiles` = 实际找到并读取的固定文件数（0…2）；`missingCount/sizeMismatchCount/hashMismatchCount` 为单项合计。

**Service `PromotionReportPackVerifyService`（@MainActor，只读）**：
- `static func verify(directory rawDirectory: String) -> [String: Any]`：
  - 目录必须存在且是目录（`not-found` / `not-directory`）；否则 `{ok:false, code, error:"Error: code"}`。
  - `manifest.json` 缺失 → `missing-file`（Report）或顶层错误？统一返回 Report 风格 `{ok:false, code:"manifest-not-found", issues:[…]}`；为 UI 体验，顶层保留 `ok/code/issues` + Report 字段。
  - 拒绝符号链接的 `manifest.json`/`report.md`/`report.json`（`unsafe-path`），拒绝 manifest 中任何非固定文件名/越界路径。
  - 先 `attributesOfItem` 检查大小（>上限直接 `file-too-large`，不读入无限内容），读取三文件，调用 Core `verify`；额外文件扫描顶层目录（不含隐藏临时文件则忽略 `.DS_Store`）添加 warning。**不写任何文件、不修复、不修改 mtime**。

**错误码总表（P-10）**：`invalid-input`（空目录）、`not-found`、`not-directory`、`manifest-not-found`、`manifest-invalid`、`unsupported-schema`、`invalid-manifest-entry`、`missing-file`、`unsafe-path`、`file-too-large`、`size-mismatch`、`hash-mismatch`、`snapshot-invalid`、`snapshot-mismatch`、`report-md-mismatch`、`unexpected-file`（warning）、`read-failed`。

### 1.3 接口、UI 与接线

- **桥**（全部 `ep(...)` 文档化、同步 `docs/BRIDGE.md`）：
  - `POST /promotion/reports/verify-pack` `{directory:string}` → `{ok, schema?, snapshotID?, checkedFiles, missingCount, sizeMismatchCount, hashMismatchCount, warningCount, errorCount, issues:[{severity,code,path,detail}], code?, error?}`；不修改目录。
- **UI**：`PromotionReportArchiveSheet` 操作行新增 `Verify Pack…` 按钮（AX `promotion.reports.verify`）；`NSOpenPanel.canChooseDirectories = true` 选已有 pack 目录；结果用 `PromotionReportPackVerifySheet`（新文件 `Features/Promotion/PromotionReportPackVerifySheet.swift`，>50 行独立文件）展示：状态图标（通过/失败）、`snapshotID` 前 12 位、checked/missing/size/hash/warning/error 计数、issues 列表（severity 着色）。AX：`promotion.reports.verify.sheet`、`promotion.reports.verify.result`、`promotion.reports.verify.file`、`promotion.reports.verify.close`。三语文案键同步。
- **离屏快照**：`promotionreportverify`（固定通过 + 缺文件 + hash mismatch 的 Report 夹具，数据在 `init` 备好），在 `AutomationServer.panelSnapshot` 注册；快照 PNG 校验 >100x100。

### 1.4 验收、风险与回退

- **Harness（`tests/main.swift` 新增 tests）**：纯 Core 真值表（合法 pack；manifest schema 错；缺/重复 files；非法路径；md byte mismatch；json snapshot 篡改；manifest snapshotID/contentSHA/periodDays 与 report 不一致；报告 md 与 snapshot markdown 不一致；size/hash mismatch；文件上限；warning 不计 error；issues 截断/聚合计数）；pack 字节前后不变。目标 ≥18 checks。
- **定向 E2E `promotion-report-pack-verify`（≥16 checks）**：用现有 `/promotion/reports/freeze` + `/promotion/reports/export` 生成真实 pack；`POST verify-pack` → `ok=true`、checkedFiles=2、errorCount=0；改 `report.md` 一字节 → `hash-mismatch`/`ok=false`；删除 `report.md` → `missing-file`；篡改 manifest schema → `unsupported-schema`；改 manifest snapshotID（保持文件哈希不变）→ `snapshot-mismatch`；将 report.json 改成坏 JSON 并同步更新 manifest hash/size → `snapshot-invalid`（Python 重算 manifest）；符号链接 `report.md` → `unsafe-path`；额外 README.md → `ok=true` + warning；核验前后目录全部文件哈希/mtime 不变；`promotionreportverify` 快照 PNG；清理临时目录/快照文件。
- **回归**：`promotion-report-snapshot`（P-09 导出/冻结）、`promotion-metrics-provenance`、`promotion-readiness`。P-10 只读，不改 P-09 生成格式；若 P-09 已发版格式字段有变，必须保持 `promotion-report-pack/1` 兼容。
- **性能预算**：pack ≤ ~7MB；三文件读取+SHA ≤150ms（M 系列本机）；列表 issues 上限 50；无网络、无同步、无后台任务。
- **风险/回退**：JSON 编码日期/顺序差异 → 只比较语义字段和 byte hash，不比较 JSON 文本格式；manifest 字段类型宽松导致误判 → 严格 Codable + 未知字段忽略；额外文件误报阻塞 → 仅 warning；可整体隐藏 `Verify Pack…` 按钮/保留桥只读，不影响 P-09 导出/列表。依赖：P-09 已有 pack 格式；无其他条目依赖。

---

## 2. ① 浏览器 B-09：下载文件完整性基线与核验（P1，M）

### 2.1 用户场景与现状依据

**用户场景**：用户下载安装包/压缩包/素材后，几天后想确认本地文件仍然完整（未被截断/改坏），或文件移到外置卷/被清理后想知道状态。当前面板只在后台扫描 `missingFiles`（仅存在性），Rust 引擎路径内存里有 `sha256`，重启后并不持久化；`DownloadInspectionSheet` 手动计算 SHA-256 但没有“预期基线”对比。

**当前源码复核（2026-12-18）**：
- `DownloadItem.sha256: String?` 仅在 Rust 完成路径由 `result["sha256"]` 赋值（`DownloadItem.swift:23`；`DownloadStore.swift:1518-1523,1673-1715`）；`HistoryItem` 无 `sha256` 字段，`toDownloadItem` 也不恢复（`DownloadStore.swift:1969-2048`）。
- `DownloadStore.missingFiles`/`scanFilePresence` 只判断 `fileExists`（`DownloadStore.swift:1160-1200`）；`DownloadPanel` 的 `Inspect…` 仅传 URL 给 `DownloadInspectionSheet`（`DownloadPanel.swift:749,811-812,1087`；`DownloadInspectionSheet.swift:1-22`），`DownloadInspector.inspect` 计算 SHA-256 但没有 expected/baseline（`DownloadInspector.swift:8-90`）。
- 桥已有 `POST /downloads/inspect`（`AutomationServer.swift:474,6117`）仅单次文件检查，无 `/downloads/verify`。

### 2.2 设计契约

新增 **Foundation-only `Features/Downloads/DownloadVerificationCore.swift`（进 harness）**：

```swift
nonisolated enum DownloadVerificationCore {
    struct Baseline: Equatable, Sendable {
        var bytes: Int64?
        var sha256: String?
    }
    enum Observation: Equatable, Sendable {
        case present(bytes: Int64, sha256: String)
        case unreadable
    }
    enum State: String, Codable, Sendable {
        case verified           // 有基线 hash 且匹配
        case sizeOnly           // 无基线 hash，但记录的字节数匹配（如实说仅大小）
        case noBaseline         // 旧记录/无字节无 hash
        case missing            // 文件不存在
        case sizeMismatch       // 记录字节数不匹配
        case digestMismatch     // 记录 hash 不匹配
        case unreadable         // 非普通文件/无权限/读取失败
    }
    static func normalizedDigest(_ raw: String?) -> String? // 64 hex 小写，否则 nil
    static func evaluate(baseline: Baseline, observation: Observation?) -> State
}
```

**状态真值表**：

| baseline.bytes | baseline.sha256 | observation | state |
|---|---|---|---|
| any | any | nil | `missing` |
| any | any | `.unreadable` | `unreadable` |
| nil | nil | 任意 present | `noBaseline` |
| bytes 不匹配 | any | present | `sizeMismatch`（大小先判） |
| 匹配/ nil | 有 sha 且不等于 actual | present | `digestMismatch` |
| 匹配/ nil | 有 sha 且等于 actual | present | `verified` |
| 有 bytes 且匹配 | nil | present | `sizeOnly` |
| nil | 有 sha 且匹配 | present | `verified` |

**持久化**：`HistoryItem` 新增 `var sha256: String?`（只读 `decodeIfPresent(String.self, forKey:.sha256)`，写入用 `encodeIfPresent` 或合成可选字段自动省略；同时 `init(_ item)` 取 `normalizedDigest(item.sha256)`）；`toDownloadItem` 恢复 `item.sha256 = normalizedDigest(sha256)`；`DownloadStore` 新增 `func recordSHA256(id: UUID, sha256: String) -> Bool` 更新内存 `downloads[i].sha256` 并调用既有私有 `saveHistory()`（若条目存在且 completed）。下载完成时 Rust 引擎已有 hash 自动保存；WebKit/URLSession 为 nil 直到用户显式记录基线。

**`DownloadVerificationService`（新文件 `Features/Downloads/DownloadVerificationService.swift`，@MainActor）**：
- `static func verify(id: UUID, recordBaseline: Bool) async -> [String: Any]`：
  - 查找条目（无则 `{ok:false, code:"download-not-found", error:"Error: download-not-found"}`；入参非法由桥校验）。
  - 记录基线（expected bytes = `downloadedBytes > 0 ? downloadedBytes : totalBytes > 0 ? totalBytes : nil`，sha = `normalizedDigest(item.sha256)`）。
  - 在 `Task.detached(priority: .utility)` 读取文件属性+1MB 分块 `SHA256`；文件不存在/非普通文件/打不开/读错分别归 `missing`/`unreadable`；取消/失败返回 `{ok:false, code:"verify-cancelled"/"read-failed"}`。不修改文件。
  - 计算 `state = DownloadVerificationCore.evaluate(baseline:observation:)`；若 `recordBaseline == true` 且 observation 为 `.present`，保存 `sha256` 到条目基线（若下载还在进行？拒绝：只允许 completed/paused? 契约只允许 `state == .completed`，否则 `not-completed`），重算 `state`（此时有 hash -> `verified`）；`baselineRecorded` 表示此次是否写入/已存在基线。
  - 返回：`{ok:true, id, state, expected:{bytes?, sha256?}, actual:{bytes?, sha256?}, baselineRecorded: Bool, completed: Bool}`。
- 不自动启动后台全量哈希；`DownloadStore.scanFilePresence` 保持原语义，不因本功能新增主线程 I/O。

### 2.3 接口、UI 与接线

- **桥**：`POST /downloads/verify` `{id:uuid, recordBaseline?:bool}` → 上述结果；`ep` 描述同步 `docs/BRIDGE.md`。
- **UI**：`DownloadPanel` 已完成行右键菜单在 `Inspect…` 旁新增 `Verify File…`（AX `downloads.verify.open`）；打开新 `DownloadVerificationSheet`（`Features/Downloads/DownloadVerificationSheet.swift`，>50 行独立文件），参数为条目 id + store。初始自动调用 verify（不记录基线）；显示状态（绿色 verified/sizeOnly、橙色 noBaseline、红色 missing/sizeMismatch/digestMismatch/unreadable）、expected vs actual bytes/SHA-256（actual 可复制）、`Record Baseline`（仅在 `.present` 且无基线/hash 变更时可用，AX `downloads.verify.record`）、`Recheck`、`Reveal in Finder`（文件存在时可用）、`Close`。绝不写源文件，不改下载列表状态 `state`；记录基线后可提示“已记录基线”。
- **离屏快照**：`downloadverify`（固定 verified/digest-mismatch/no-baseline 夹具在 init 备好），注册 `panelSnapshot`；AX id 包括 `downloads.verify.sheet`、`downloads.verify.state`、`downloads.verify.record`。
- **本地化**：所有新文案三语补齐。

### 2.4 验收、风险与回退

- **Harness**：Core 状态真值表全分支（missing/unreadable/noBaseline/sizeMismatch/digestMismatch/verified/sizeOnly，hash 优先级、bytes 优先、normalizeDigest 非法/大写）；`HistoryItem` 旧 JSON（无 sha256）解码不失败 + 往返；`DownloadItem` 与历史转换保留 hash。目标 ≥15 checks。
- **定向 E2E `download-integrity`（≥14 checks）**：封闭实例用本地假 HTTP 服务触发小文件下载（沿用现有下载测试 fixture；或先路径下载文件）→ 拿到 completed 行；无基线调用 `/downloads/verify`（recordBaseline=false）→ `state=noBaseline` 且 actual sha 正确；recordBaseline=true → 记录并 `verified`，历史 `GET /downloads` 或重启后（如测试允许）仍带 hash；篡改文件同字节一字节 → `digestMismatch`；截断 → `sizeMismatch`；删除 → `missing`；`GET /downloads` 行字段不破坏；检查文件哈希前后除故意篡改外不变；`downloadverify` 快照 PNG；不联网、用本机假端点收尾清理。
- **回归**：`download-tab-switch`（v0.9.37 活动状态）、`download-recovery`、`download-resume`、`download-queue`、`download-queue-restart`；旧下载历史 JSON 兼容（`DownloadHistory`/`DownloadStore` 既有测试）。
- **性能/资源**：大文件哈希在 detached、1MB 分块、不阻塞主线程；额外一次读盘按用户动作触发；无后台常驻任务；SHA-256 读取失败返回 unreadable 不崩溃；外置卷卸载时文件不存在按 missing 处理。
- **风险/回退**：旧 WebKit/URLSession 行只有 size 基线 → 明确显示 `sizeOnly` 而非 `verified`，避免虚假保证；基线只在用户确认时写入；可隐藏菜单项/禁用 recording 回退到现有 Inspect/仅存在性检查，不影响下载流程。

---

## 3. ② Agent A-09：技能目录整树版本快照与回滚（P1，M–L）

### 3.1 用户场景与现状依据

**用户场景**：技能可以是目录，含 `SKILL.md` + reference/template/script 等 companion 文件（A-08 导入/同步/技能契约都支持 companion）。现在版本历史只存 `SKILL.md` 文本：修改或删除 companion 文件不会形成版本；恢复旧版只改 `SKILL.md`，旧 companion 新版本残留/缺失无法回到完整旧状态。

**当前源码复核（2026-12-18）**：
- `SkillHistoryStore` 以单个 `.md` 文件存版本，上限 10；`snapshot(skillName:content:)`、`snapshotIfSkillFile(relativePath:content:)` 只在 `.md` 或 `<name>/SKILL.md` 时写快照（`SkillHistoryStore.swift:29-68`）；`versions` 只枚举目录下 `.md` 文件（`78-95`）；`restore` 只写 `SKILL.md`（`111-130`）。
- `/skills/file/write` 后调用 `snapshotIfSkillFile`（只快照 md），`/skills/file/delete` 无任何快照（`AutomationServer.swift:802-803,8276-8281`；`AutomationServer+AgentData.swift:2678-2687`）；`SkillPackageImportService` 仅 `snapshotFile` 旧/新 `SKILL.md`（`327,363,619`）；`SkillCandidateStore`/`AgentSkillsView` 也只 snapshot 文本。
- `SkillPackageAuditCore` 已有安全限制/路径规范化/上限（200 files、4MB/file、16MB total；`SkillPackageAuditCore.swift:7-10,160-167`）；`SkillHistorySheet` 只显示单个文本 diff。

### 3.2 设计契约

新增 **Foundation-only `Features/Agent/SkillTreeHistoryCore.swift`（进 harness）**：

```swift
nonisolated enum SkillTreeHistoryCore {
    static let schemaVersion = 1
    static let maxFiles = 200
    static let maxFileBytes = 4 * 1024 * 1024
    static let maxTotalBytes = 16 * 1024 * 1024
    static let keepCount = 10

    struct FileEntry: Codable, Equatable, Sendable {
        var path: String      // 相对 skill 目录，正斜杠，无 .. / 绝对路径
        var bytes: Int
        var sha256: String
    }
    struct Manifest: Codable, Equatable, Sendable {
        var schemaVersion: Int
        var skillName: String
        var savedAt: Date
        var files: [FileEntry]
        var contentSHA256: String
    }
    struct VersionInfo: Equatable, Sendable {
        var id: String
        var skillName: String
        var savedAt: Date
        var bytes: Int
        var fileCount: Int
        var sha256: String
    }
    enum ChangeKind: String, Codable, Sendable { case added, removed, changed, unchanged }
    struct FileChange: Codable, Equatable, Sendable {
        var path: String
        var kind: ChangeKind
        var oldBytes: Int?
        var newBytes: Int?
        var oldSHA256: String?
        var newSHA256: String?
    }
    static func versionID(date: Date, existing: Set<String>) -> String // tree-yyyyMMdd-HHmmss-SSS-<uuid8>
    static func validateManifest(_ manifest: Manifest) -> String?
    static func contentHash(files: [FileEntry]) -> String  // 按 path 排序后拼接 path|bytes|sha256 的 SHA-256
    static func diffFiles(previous: [FileEntry], current: [FileEntry]) -> [FileChange]
    static func pruned(_ entries: [VersionInfo], keep: Int = keepCount) -> [String]
    static func validateFileName(_ path: String) -> Bool
}
```

- **树快照布局**：`StorageRoot/skill-backups/tree-history/<safeName>/<versionID>/` 下 `manifest.json` + `files/<relative path>`；只复制普通文件；遇到符号链接/路径越界/文件数或大小超限返回稳定错误 `unsafe-entry`/`too-many-files`/`package-too-large`；写入同目录临时目录 `.<id>.tmp-<uuid>` → 读回 manifest 校验 → 改名；成功后按 `savedAt` 保留最近 10 个树版本（只删 tree 目录，不删旧 `.md` 历史）。
- **去重**：当前树快照 `contentSHA256` 与最新树版本相同则不再新增，返回已有版本（`deduped=true`）。
- **旧 `.md` 兼容**：`SkillHistoryStore.Version` 扩展为 `kind: .legacyMarkdown | .tree`、`fileCount: Int`；`versions(for:)` 合并旧 `.md` 文件与 tree 版本，按 `savedAt` 倒序；旧 `.md` ID 仍是文件名（`validateRestore` 兼容）；tree ID 以 `tree-` 开头且只能用 `validateVersionID` 字符集；旧 `.md` 的 `diff`/`restore` 行为保持不变（`restore` 只写 `SKILL.md`，但先给当前技能树做一次 tree 快照，确保 companion 不至于丢失）。
- **树 diff**：`diff(skillName:versionID:)` 对新树版本返回 `files: [FileChange]`（added/removed/changed/unchanged，按 path 排序，二进制仅大小/hash）；`SKILL.md` 仍产出已有 line diff；旧 `.md` 返回原 `DiffResult` 且 `files` 为空/仅 SKILL.md。
- **树恢复**：校验 manifest/每个文件 hash/size/无 symlink/路径安全；先将当前树 `snapshotTree`（失败仍可继续？不——恢复前备份失败应中止，返回 `backup-failed` 不改目标）；将版本 `files/` 复制到目标技能目录同父级临时目录 `.<name>.restore-<uuid>` 并校验；用 `FileManager.replaceItemAt`/rename 事务：当前目录改名 `.<name>.restore-old-<uuid>`（不存在则跳过）→ 临时目录改名目标 → reload 校验 → 删除旧目录；任一步失败恢复旧目录并清理临时；返回恢复后 `VersionInfo`。`/skills/versions/restore` 不重放执行脚本，只恢复文件。

**触发快照的写路径**（统一 `SkillHistoryStore.snapshotTreeIfNeeded(forSkillAt:)`）：
1. `/skills/file/write`：若路径首段是已存在技能目录（`<name>/...`）→ `snapshotTree(name)`；若是单文件 `<name>.md` 技能 → 旧 `snapshot`；写入后 reload 再快照。
2. `/skills/file/delete`：删除前找到所属技能（路径首段目录或 `<name>.md`）→ 删除前/后按现状快照；若删除后技能仍存在则记录删除后的树，否则不新增；旧版行为不回退。
3. `SkillStore.importArchive` / `SkillPackageImportService` 安装/替换成功后：目录技能 tree 快照，单 md 旧 `.md` 快照（保留 A-08 整包备份独立存在）。
4. `SkillCandidateStore` adopt/patch、`AgentSkillsView` 编辑/新建、`SkillStore` 远程更新替换、候选 patch、技能撤销等已调用 `SkillHistoryStore.snapshot*` 的地方改/补 tree 快照；不得对每个 companion 重复触发两次（去重兜底）。
5. `/skills/versions/snapshot` 对目录技能走 tree 快照、对单 md 走旧快照；桥响应增加 `kind/fileCount/bytes/sha256`。

### 3.3 接口、UI 与接线

- **桥**（扩展既有响应向后兼容，不改路由名）：
  - `GET /skills/versions?name=` → 每行增加 `kind:"tree"|"legacy"`、`fileCount`、`bytes`、`sha256`、`savedAtISO`。
  - `GET /skills/versions/diff?name=&id=` → 保留 `added/removed/truncated/diff` 行级字段（SKILL.md），新增 `kind`、`files:[{path,kind,oldBytes?,newBytes?,oldSHA256?,newSHA256?}]`；旧 `.md` 版本 `files` 为空/仅单文件。
  - `POST /skills/versions/restore` `{name,id}` → 成功 `{ok, name, backedUp:true, kind, version:{id,savedAt,fileCount,bytes,sha256}}`，失败稳定 code（`invalid-name`/`invalid-version`/`version-not-found`/`skill-not-found`/`unsafe-entry`/`backup-failed`/`restore-failed`/`verify-failed`）。
  - `POST /skills/versions/snapshot` `{name}` → `{ok, name, id, kind, fileCount, bytes, sha256, deduped}`。
- **UI**：`SkillHistorySheet` 版本列表每行显示日期 + 文件数/大小（tree）或原 bytes（legacy），当前版本标记沿用；右侧 tree 版本顶部显示 SKILL.md 行 diff，下方「Files」区列出 `added/removed/changed` 徽标与路径、大小/hash 摘要；旧 `.md` 布局保持；恢复确认弹窗对 tree 明确提示“会用该版本替换整个技能目录（含 companion 文件），当前版本先保存快照”，legacy 保持原提示。AX：`skill.history.version.<id>` 保留，新增 `skill.history.files`、`skill.history.file.<path>`、`skill.history.restore`。
- **离屏快照**：`skillhistory`（固定 tree + legacy 版本与文件变更夹具），注册 `panelSnapshot`；快照数据 init 备好。
- **本地化**：所有新文案三语；`docs/BRIDGE.md`、`docs/MODULE-RUST-EXT.md`（若技能文档在别处则更新对应、至少 BRIDGE）同步。

### 3.4 验收、风险与回退

- **Harness**：manifest 编解码/校验、路径规范化拒绝 `..`/绝对/重复、上限 200/4MB/16MB、contentHash 稳定性/排序、versionID 格式/递增冲突、diffFiles 分类（新增/删除/修改/未变/二进制）、prune 保留最新 10、legacy 版本与 tree 版本合并排序/ID 校验、去重逻辑、legacy 解码兼容。目标 ≥18 checks。
- **定向 E2E `skill-tree-history`（≥16 checks）**：封闭实例创建目录技能（`/skills/file/write` 写 `demo/SKILL.md` + `demo/reference.md` + `demo/notes.md`）→ 自动 tree 快照出现在 `/skills/versions`（kind tree、fileCount≥3）；修改 `reference.md`、`notes.md` 内容，删除 `notes.md`；再写一个版本；`diff` 显示 changed/removed 文件；恢复最早版本 → 整个目录恢复（含已删 notes.md、旧 reference 内容），当前状态被保存为新版本（恢复前快照）；旧 `.md` 单文件技能 `/skills/versions` 仍可列/恢复；`/skills/file/write` 单 md 仍走 legacy；损坏某个 tree manifest/文件后 list 跳过/错误不崩溃（如可注入）；`skillhistory` 快照 PNG；清理测试技能与历史目录/使用封闭 dataDir。
- **回归**：`skill-import-preflight`、`skill-contract`、`skill-history` 既有单测、`skills` 相关 E2E（`skill-patch`/`skill-gallery` 等看到的名字先跑 `run-targeted.sh --list` 确认实际 area）；A-08 导入备份/恢复仍通过；同步 `skills` 域不受影响（历史目录在 `skill-backups` 不在同步目录）。
- **性能**：≤16MB/200 文件复制，1MB 分块；快照在后台/主线程? `SkillHistoryStore` @MainActor 原同步读写小文件；本项在写路径后同步目录复制可能最大 16MB，需 async Task 或保持文件小；契约：单文件读写可同步，目录快照用 `Task.detached` 在后台复制后回主线程发布版本（写路径响应可等待完成或返回 `snapshotPending`? 为保证一致性，bridge 调用等待 async 结果，UI 操作异步；不阻塞主线程长任务）。计划中明确：`snapshotTree` async 化或 `Task.detached` 复制；E2E 等待 bridge 返回即可。
- **风险/回退**：旧历史目录结构兼容（只新增 `tree-history/`，不改旧 `history/`）；恢复剪枝只删自己目录、不碰用户源；symlink/大小超限返回错误不写；回退可仅保留旧 `.md` 历史路径（隐藏树 UI/停用 tree 快照），不影响技能读写/导入。依赖 A-08 `SkillPackageAuditCore` 限制与 `SkillStore` 目录语义。

---

## 4. ③ 融合 F-09：Studio 本地执行回执脱敏审核包（P1，S–M）

### 4.1 用户场景与现状依据

**用户场景**：团队审计/复核需要把 Studio 本地执行历史带出应用（归档、贴到工单、发给同事）；目前只能点 `Copy Summary` 复制前 20 条纯文本，无法导出完整结构、步骤、哈希清单，也没有可读 Markdown 报告。

**当前源码复核（2026-12-18）**：
- `DPPStudioReceiptHistoryCore` 已定义 `StoredReceipt`/`StoredStep`（最多 50 条，最新在前，URL 已脱敏、永不存 fill/select 值）和内部 `encode/decode`（`DPPStudioReceiptHistoryCore.swift:7-217`）；`DPPStudioReceiptHistoryStore` 有 `bridgeList`/`clear`/`record`，无文件导出（`DPPStudioReceiptHistoryStore.swift:27-95`）。
- `DPPStudioReceiptHistorySheet` 只有 `Copy Summary`（前 20 条纯文本）与 `Clear History`（`DPPStudioReceiptHistorySheet.swift:26-31,176-184`）；桥只有 `GET /dpp/studio/executions`、`POST /dpp/studio/executions/clear`（`AutomationServer.swift:1342-1343`）。

### 4.2 设计契约

新增 **Foundation-only（+ CryptoKit）`Features/Agent/PageProtocol/DPPStudioReceiptExportCore.swift`（进 harness）**：

```swift
nonisolated enum DPPStudioReceiptExportCore {
    static let exportSchema = "dpp-studio-receipts-export/1"
    static let packSchema = "dpp-studio-receipts-pack/1"
    static let maxExportBytes = 2 * 1024 * 1024

    struct Generated: Equatable, Sendable {
        var receiptsJSON: Data
        var receiptsMarkdown: Data
        var manifest: [String: Any] // 或 Codable Manifest
        var receiptCount: Int
    }
    static func generate(receipts: [DPPStudioReceiptHistoryCore.StoredReceipt],
                         exportedAt: Date = Date()) -> Generated?
    static func markdown(_ receipts: [DPPStudioReceiptHistoryCore.StoredReceipt],
                         exportedAt: Date) -> String
}
```

- **`receipts.json`** 顶层 `{schema, exportedAt(ISO), count, platformVerified:false, receipts:[…]}`，每条沿用 `StoredReceipt.bridgeJSON` 字段（id/actionName/host/pagePath/planHash/ticketID?/startedAt/finishedAt/ok/code?/postcondition/steps/stepsCount/okSteps/failedSteps/platformVerified:false），只含脱敏字段；按历史顺序（最新在前）；**不得出现任何 `fill/select` 值**（模型里本就没有，Core 再做白名单键过滤：仅允许上述键）。
- **`receipts.md`**：标题 `# DPP Studio local execution receipts`、生成时间、`platformVerified: false` 声明、表格（完成时间/action/host/pagePath/planHash 前 12/ok/code/postcondition/steps ok/total）与每条步骤明细（index/op/selector/status/code）；Markdown 表格/反引号/竖线转义，单行长度截断（selector 200/action 120/code 80 沿用），空历史不生成（Service 返回 `history-empty`）。
- **`manifest.json`**：`{schema:"dpp-studio-receipts-pack/1", exportedAt, count, platformVerified:false, files:[{path:"receipts.json",bytes,sha256},{path:"receipts.md",bytes,sha256}]}`；不包含 manifest 自身。
- 大小：50 条上限、总 ≤2MB（超限 `export-too-large`，理论上不会触发，仍防御）。

**Service `DPPStudioReceiptExportService`（@MainActor）**：
- `static func export(directory rawDirectory: String) -> [String: Any]`：目录必须已存在且为目录；历史非空；生成三文件；目标目录下新建 `StudioReceipts-<UTC yyyyMMdd-HHmmss>/`（若同名已存在 `output-exists` 不覆盖）；写同级临时目录 `.<name>.tmp-<uuid>` → 写三文件 → 独立回读每个文件 bytes/SHA 与 manifest 一致 → 原子改名最终目录；失败清理临时、不碰原目录；返回 `{ok, folderPath, manifestPath, receiptCount, files:[{path,bytes,sha256}]}`。只读 `DPPStudioReceiptHistoryStore.shared.receipts`，不修改/不清理历史。
- 错误码：`invalid-input`、`history-empty`、`output-exists`、`write-failed`、`verification-failed`、`export-too-large`。

### 4.3 接口、UI 与接线

- **桥**：`POST /dpp/studio/executions/export` `{directory:string}` → 上述结果；`ep` 文档更新，`docs/BRIDGE.md` 同步。现有 `/dpp/studio/executions`、`/clear` 不变。
- **UI**：`DPPStudioReceiptHistorySheet` header 在 `Copy Summary` 旁加 `Export Audit Pack…`（AX `dppstudio.receipts.export`）；`NSOpenPanel` 选目录；完成后 `message` 显示路径/条数；失败显示错误码/消息。按钮在历史为空时禁用。三语文案补齐。
- **离屏快照**：新增 `dppstudioreceiptexport` 或复用 `dppstudioreceipts` 的 fixture 增加导出按钮展示？因夹具视图是 `DPPStudioReceiptHistoryFixtureView`，若 sheet 按钮改动影响现有 fixture 可扩展其 demo；新建 `DPPStudioReceiptExportFixtureView`（固定导出结果）更清晰，注册 `panelSnapshot` name `dppstudioreceiptexport`。
- DPP 可选轨：不改协议/schema/适配器；DPP 一致性回归随 F-08 receipt history 用例。

### 4.4 验收、风险与回退

- **Harness**：`generate` 空/1/50 条、`receipts.json` 白名单键集合（出现任何未允许键/值字段即失败）、`markdown` 转义/截断/含 steps、manifest bytes/sha 一致、日期 ISO 稳定、大小上限。目标 ≥12 checks。
- **定向 E2E `dpp-studio-receipt-export`（≥12 checks）**：用既有 F-08 local execution 流程（或已有 debug/fixture 路径，先按 `dpp-studio-receipt-history-e2e.py` 复用）产生成功/阻断/后置失败回执（含哨兵填充值）；调用导出 → 目录三文件存在、receiptCount 与历史一致、JSON 可解码且 `platformVerified=false`、整包字符串不含哨兵值、`receipts.md == 表格` 关键字段存在、manifest 每文件 bytes/sha 与磁盘一致；再次导出同秒/同名 → `output-exists`；历史清空后导出 → `history-empty`；导出不改变 `GET /dpp/studio/executions` 数量；`dppstudioreceiptexport` 快照 PNG；清理输出。
- **回归**：`dpp-studio-receipt-history`、`dpp-studio-execution`、`dpp-studio-trial`、`dpp-studio-validate`（DPP 一致性含在既有集合中）。
- **风险/回退**：脱敏值泄漏 → Core 白名单键构造而非透传任意字典；`StoredReceipt` 字段扩展时旧导出测试会拦截新键，迫使显式审核；路径/symlink/输出已存在同 P-09；回退可隐藏导出按钮/保留桥禁用，不影响历史记录/显示/清空。
- **性能**：≤50 条 JSON/MD/哈希 <100ms；无网络；导出目录只读历史。

---

## 5. ④ 自动化 W-10：待跑队列暂停/恢复与取消等待者（P1，M）

### 5.1 用户场景与现状依据

**用户场景**：用户正在专注/演示/赶稿，待跑队列里堆了自动化任务，想暂时不让新的后台任务开始，但不删除它们、也不打断正在运行的作业；空闲后一键恢复继续。另：用户取消队列中某个刚排队的任务时，当前可能只删了队列行，但等待槽位的 `run` 协程仍会在有槽位后启动它（“取消不彻底”）。

**当前源码复核（2026-12-18）**：
- `ResidentQueueStore` 持有 `entries`（落盘 `jobs.residentQueue`）、`enqueue`/`remove`/`cancel`/`clearCancellable`/`ordered`、`statusRows`；无暂停标志/暂停方法（`ResidentQueueStore.swift:35-155,286-343`）。
- `BackgroundAgentRunner.run` 先 `enqueue` 拿 queueID（151-157），`defer remove(queueID)`，然后 `await waitForSlot()`（78-88,159）；`waitForSlot` 只等 `runs.count >= maxConcurrent`，没有 pause/队列条目存在性检查；取消队列行不会唤醒/终止等待者。
- `ResidentJobCoordinator.adoptPersistedQueue` 按 `ordered()` 逐条 claim/标记 running/执行（79-115）；`resumePending` 同时处理 `adoptPersistedQueue` 与自动恢复 specs（41-70）；无暂停门。
- `ResidentQueueRowsView`/`JobsPanel` 仅展示行、取消/清空（`ResidentQueueRowsView.swift:4-87`；`JobsPanel.swift:124-153`）；桥 `GET /resident/queue`、`POST /resident/queue/cancel|debug|simulate|clear`（`AutomationServer.swift:455-458,6691-6728`；`AutomationServer+ResidentQueue.swift:6-20`）。

### 5.2 设计契约

**`ResidentQueueControlCore`（Foundation-only 扩展，进 harness）**：

```swift
struct StartGate: Equatable, Sendable {
    var isPaused: Bool
    var isEnabled: Bool
    var runningCount: Int
    var maxConcurrent: Int
}
enum GateDecision: String, Equatable, Sendable { case start, waitPaused, waitSlots, disabled }
static func startDecision(_ gate: StartGate) -> GateDecision
// isPaused && isEnabled -> waitPaused；runningCount >= maxConcurrent -> waitSlots；!isEnabled -> disabled；否则 start
static func canStart(_ gate: StartGate) -> Bool { startDecision(gate) == .start }
```

**暂停状态**：
- `ResidentQueueStore` 新增 `@Published private(set) var isPaused: Bool`；初始化 `AppPrefs.defaults.object(forKey: "jobs.residentQueuePaused") as? Bool ?? false`；`func setPaused(_ paused: Bool)` 持久化到 `AppPrefs.defaults`（单一真相，走 AppPrefs 不直接 UserDefaults），并让 `ResidentJobCoordinator.shared.queuePauseChanged()` 处理副作用（见下）。
- 暂停不改变 `entries`、不取消/删除、不改变 row 的 state；`GET /resident/queue` 顶层增加 `paused` 布尔；`ResidentJobCoordinator.bridgeState()` 增加 `queuePaused`；`statusRows()` 结构不变（避免破坏 W-09 断言）。
- 桥新增 `POST /resident/queue/pause` `{paused:bool}` → `{ok:true, paused}`（必须 bool，缺省 invalid-input）；`ep` 同步。
- `ResidentJobCoordinator`：新增 `func queuePauseChanged()`：若 `!isPaused` 则 `BackgroundAgentRunner.shared.resumeQueueWaiters()`，并在 `!resuming` 时 `Task { await resumePending() }`；`adoptPersistedQueue()` 开头 `guard !ResidentQueueStore.shared.isPaused else { return }`。`resumePending` 中的 `drainEvents` 若产生新 run 会经 `run` 入队并停在 waitForSlot（不丢）；暂停时已有 `runs`（running）继续。

**等待者/取消语义**：
- `BackgroundAgentRunner.waitForSlot(queueID: UUID? = nil) async -> Bool`（返回是否获准继续）：循环判断 `ResidentQueueControlCore.startDecision(...)`；`.disabled` 返回 false；`.start` 返回 true；`.waitPaused`/`.waitSlots` 将 continuation 与 `queueID` 登记到 `waiters` 后挂起；若 `queueID != nil` 且等待期间队列条目已被删（`ResidentQueueStore.shared.entries` 无此 id），醒来后直接返回 false（调用方 `run` 返回 `Outcome(ok:false, error:"queue-cancelled", jobID:nil)`，不会启动后台任务）。
- `BackgroundAgentRunner.resumeQueueWaiters()`：遍历 waiters，按当前 gate 条件恢复可启动者（有 queueID 的还须条目仍存在；被删的直接恢复让调用方返回 false）；`releaseSlot` 继续调用它。
- `ResidentQueueStore.remove/cancel/clearCancellable/clear` 在修改 entries 后调用 `BackgroundAgentRunner.shared.resumeQueueWaiters()`（主线程同模块，直接调用；命名可叫 `wakeQueueWaiters()`），确保取消条目立即让对应等待者退出、不等槽位。`clear`/`cancel` 对活跃 claim/running 的拒绝语义（W-09）不变。
- 并发/挂起安全：`waiters` 用 `[Waiter]` 结构 `{id, queueID?, continuation}`（主线程隔离）；取消/恢复时只 resume 对应 continuation 一次；`run` 中 `defer` 清 queue 条目/claim 不变；已删除条目的 `remove(queueID)` no-op 不报错。
- 暂停持久化：重启后 `isPaused=true` 时 `applicationDidLaunch`→`resumePending`→`adoptPersistedQueue` 直接返回，队列条目保留；恢复后 `resumePending` 才接管。新 `run` 在暂停期间入队并挂起等待，不丢任务（直到恢复或取消该条目）。

**错误码/字段**：桥 `pause` 非法参数 `invalid-input`；等待取消内部 `queue-cancelled`；现有 `queue-full`/`entry-not-found`/`entry-running`/`claim-active` 不变。

### 5.3 接口、UI 与接线

- **桥**：`GET /resident/queue` 增 `paused`；新增 `POST /resident/queue/pause`; `ep` 文档 + `docs/BRIDGE.md`；`POST /resident/queue/debug` status 可包含 `paused`（debug 不影响生产）。
- **UI**：`ResidentQueueRowsView` 新增 props `paused: Bool`、`onTogglePause: ((Bool)->Void)?`；header 显示状态徽标 `Paused` 与按钮 `Pause Queue`/`Resume Queue`（AX `jobs.queue.pause`）；`JobsPanel.waitingQueueSection` 在 `queueStore.isPaused || !queueStore.entries.isEmpty` 时显示（含空队列时显示 0/50 与暂停按钮，允许提前暂停）；暂停时行仍可单取消/清空；`queueNote` 文案反馈。新增/修改本地化三语。
- **离屏快照**：扩展 `ResidentQueueFixtureView` 展示 paused 状态（或新增 `residentqueuepaused` fixture）并注册 `panelSnapshot`；确认 AW 无前台依赖。
- **文档**：`docs/ARCHITECTURE-DECISIONS.md` 新增/补充「常驻队列暂停只影响待跑条目；取消必须唤醒等待者」决策（如果已有近似条目则追加，不重写历史）。

### 5.4 验收、风险与回退

- **Harness**：`startDecision` 全组合真值表（paused/enabled/running==maxConcurrent 边界）；旧 `cancelDecision`/`canEnqueue` 回归保持；暂停偏好键读写（用测试隔离传递/独立 key 避免污染用户偏好）；等待者取消状态判定（若抽 pure `waitAction(queueExists:gate:)` 可测）。目标 ≥12 checks。
- **定向 E2E `resident-queue-pause`（≥12 checks）**：封闭实例 `GET /resident/queue` 默认 `paused=false`；`POST /pause {paused:true}` → 返回 true 且 GET 顶层 `paused=true`；`POST /resident/queue/simulate` 入队 2 条 → 仍保留在 items 且 paused=true；单条 cancel 仍成功移除；`POST /pause {paused:false}` → paused=false；`GET /resident/queue` 与 `statusRows` 字段兼容；`POST /pause` 缺参数 → invalid-input；`residentqueuepaused` 快照 PNG；清理队列/恢复 pause=false 后再结束（避免污染后续测试）。
- **回归**：`resident-queue-control`（W-09）、`resident`、`task-triggers`、后台 Agent 相关（按 `run-targeted.sh --list` 确认实际 area）；`BackgroundAgentRunner`/coordinator 改动需至少跑既有 resident/queue 回归；不得影响启用/禁用 runner/超时/审批。
- **风险/回退**：等待者 continuation 重复 resume/泄漏 → 用主线程数组唯一 id 移除后 resume；暂停导致任务长期挂起 → 用户恢复/取消/退出处理（退出进程结束，队列条目持久化；不自动跑）；`run` 调用方取消（Task cancellation）→ 可在 waitForSlot 捕获取消后清理（契约要求取消队列条目唤醒，同时尽量响应 Task.isCancelled 返回 false）。回退：只保留暂停偏好/按钮（停用等待者逻辑）或整体隐藏暂停 UI，现有队列取消/容量语义不变。依赖 W-09 Store/桥与 `BackgroundAgentRunner.waitForSlot` 调用点（159/236/418 全部适配）。

---

## 6. ⑤ VideoPro V-10：工程素材自包含收集包 `.dtlpack`（P1，M–L）

### 6.1 用户场景与现状依据

**用户场景**：剪完一个项目要把 `.dtl` 交给同事/换一台 Mac/归档；现在 `.dtl` 只存绝对路径，素材移动/删除后媒体池标 missing，只能手动逐个 relink；想让工程“带得走”，打包成一个自包含目录并可校验/打开。

**当前源码复核（2026-12-18）**：
- `.dtl` 保存只 `JSONEncoder().encode(project)`（`VideoEditorStore.swift:1907-1921`；bridge `VideoProCommands.swift:507-519,560-571`；UI `MultiTrackEditorView.swift:244-248,1433-1447`）；打开时从 `sources` 重建媒体池并标 `isMissing`（`VideoEditorStore.swift:1432-1443`），缺失靠手动 `relinkSource`（1479-1493）。
- `TimelineCore.Project` 有 `sources: [SourceRef]?`（path/displayName/duration/...）、track clips `sourceURL: URL?`、`ColorGrade.lutPath`（`TimelineCore.swift:576-612,21-??,1857`）；LUT 路径来自托管目录（`VideoEditorStore.swift:1068-1094`）；无 collect/pack/verify 功能（全仓 `grep video.*collect` 无匹配）。
- 对比 ImagePro I-07 已有 collect（`ImageProjectAuditService.collect`）和 I-08 atomic save 模式可复用思路，但 VideoPro 无现成包格式。

### 6.2 设计契约

新增 **Foundation-only `Features/VideoPro/VideoProjectPackCore.swift`（进 harness）**：

```swift
nonisolated enum VideoProjectPackCore {
    static let schema = "video-project-pack/1"
    static let maxReferences = 5000
    static let chunkSize = 1_048_576
    struct Reference: Codable, Equatable, Sendable {
        var kind: String        // "media" | "lut"
        var originalPath: String
        var packedPath: String  // "files/<sha256>.<ext>"
        var bytes: Int64
        var sha256: String
    }
    struct Manifest: Codable, Equatable, Sendable {
        var schema: String
        var createdAt: Date
        var appVersion: String
        var projectTitle: String
        var projectSHA256: String
        var totalBytes: Int64
        var files: [Reference]
    }
    struct Issue: Codable, Equatable, Sendable { var severity: String; var code: String; var path: String; var detail: String }
    struct VerifyReport: Equatable, Sendable { /* ok, schema, checkedFiles, missingCount, sizeMismatchCount, hashMismatchCount, unsafePathCount, warningCount, errorCount, issues */ }

    static func gatherReferences(project: TimelineCore.Project) -> [ReferenceInput] // originalPath, kind
    static func packedName(sha256: String, extension ext: String) -> String
    static func validatePackedPath(_ path: String) -> Bool
    static func remap(project: TimelineCore.Project, manifest: Manifest, packRoot: URL) -> TimelineCore.Project? // 全部引用映射成功才返回
    static func verify(manifest: Manifest, projectData: Data, files: [(path: String, bytes: Int64, sha256: String)]) -> VerifyReport
}
```

- **收集范围**：`project.sources` 中每个 `path`、所有 tracks/clips 的 `sourceURL?.path`（非 nil/file URL）、所有非空 `colorGrade.lutPath`；按标准化绝对路径去重；记录 `kind`（lut 为 `"lut"`，其余 `"media"`）；若引用不存在/不是普通文件/不可读 → 预检返回 `missing-media`/`unreadable-media` 与路径列表，不创建任何输出；若同一路径同时出现 media/lut 以 media 优先？不实际发生；若源文件是目录拒绝。
- **包结构**：
  - `manifest.json`（pretty sorted keys，日期 ISO/秒；`files` 按 originalPath 排序，每项包含 originalPath/packedPath/bytes/sha256/kind；`projectSHA256` = `project.dtl` 字节 SHA-256；`totalBytes` = 唯一 packed 文件字节和；重复原路径去重；相同内容不同原路径映射到同一 packedPath 不重复写）。
  - `project.dtl`：保存原始 `project` JSON（保留原始路径，映射靠 manifest）。
  - `files/<sha256>.<ext>`：内容寻址；扩展名取原路径小写安全扩展名（1–10 字母数字），否则 `bin`；符号链接读取目标内容但记录原路径；按 1MB 流式复制并同步 SHA-256；不修改源。
- **收集事务**：`output` 规范化路径，父目录必须存在；`output` 已存在 → `output-exists`；目标或父目录 symlink 拒绝 `unsafe-path`；预检总字节 + 对照父目录卷 `volumeAvailableCapacityForImportantUsage`（不可得时退化为跳过检查）小于 `totalBytes + 64MB` → `insufficient-space`；在同父目录建临时目录 `.<name>.tmp-<uuid>`，逐文件流式复制+哈希到临时 `files/`，写上述三文件，独立回读验证所有 packed 文件 bytes/SHA、project 哈希、decode/remap 成功；最后 `moveItem` 临时目录到 output（若期间出现同名则 `output-exists` 并清理临时）。失败清理临时、输出不存在/原工程不变；成功后返回 `{ok, folderPath, manifestPath, projectSHA256, fileCount, totalBytes, files}`。
- **校验**（只读）：`verify(directory, deep=true)`：目录/`manifest.json` 必须存在；schema 必须 `video-project-pack/1`；`files` 路径必须 `files/<64hex>.<safeExt>`、相对且不逃逸、无 symlink；`project.dtl` 大小/哈希匹配；每个 manifest 文件存在且 bytes 匹配，`deep=true` 时流式 SHA-256 匹配；额外/缺失/非法 manifest 稳定 issue 码：`not-found`、`not-directory`、`manifest-not-found`、`manifest-invalid`、`unsupported-schema`、`invalid-manifest-entry`、`unsafe-path`、`missing-file`、`size-mismatch`、`hash-mismatch`、`project-mismatch`、`mapping-failed`、`read-failed`。`ok = errorCount == 0`。不写任何文件。
- **打开**：`VideoProjectPackService.loadProject(directory)`：先 `verify(deep:true)` 必须 ok；读 `project.dtl` 解码 `TimelineCore.Project`；`remap` 把 `project.sources[].path`、每个 clip `sourceURL`（匹配原路径 -> 包内绝对路径）、每个 clip `colorGrade.lutPath` 映射到 `packRoot + packedPath`；若存在任何未映射引用 → `mapping-failed`；调用 `VideoEditorStore.loadProjectSnapshot(_:)`（从现有 `loadProject` 抽出公共加载逻辑，保持 `loadProject(from:)` 行为不变）并 `noteProjectFile(nil)`/保留 pack 路径状态（只读来源，不覆盖包内文件；保存到 `.dtl` 时路径指向包内，明确提示/文档）。不修改包文件/源文件。

### 6.3 接口、UI 与接线

- **桥**（新增独立端点，`ep` 文档化，同步 `docs/BRIDGE.md`、`docs/MODULE-VIDEOPRO.md`）：
  - `POST /video/project/pack` `{output:string, session?:uuid, file?:string}` → `{ok, folderPath, manifestPath, projectSHA256, fileCount, totalBytes, files:[{kind,originalPath,packedPath,bytes,sha256}]}`；按 `/video/edit` 同规则解析目标编辑器（缺省 active，session/file 不匹配报错）。
  - `POST /video/project/pack/verify` `{directory:string, deep?:bool (default true)}` → VerifyReport JSON（不依赖打开编辑器）。
  - `POST /video/project/pack/open` `{directory:string, session?:uuid, file?:string}` → `{ok, sessionID, projectTitle, fileCount, remappedRefs}`；目标编辑器不存在则报错（与 `/video/edit` 同语义）。
- **UI**：`MultiTrackEditorView` 文件按钮区增加 `Export Project Pack…`（AX `video.projectPack.export`）与 `Open Project Pack…`（AX `video.projectPack.open`）；导出用 NSSavePanel 让用户输入 `.dtlpack` 路径（或选父目录 + 名）；打开用 NSOpenPanel 选 `.dtlpack` 目录；导出/打开为异步（`Task`）且工具栏显示进行中/结果消息；校验失败显示 report 摘要（错误码/缺失/哈希）；不阻塞主线程。新文案三语；`VideoProjectPackSheet` 可复用结果展示；必要时新 `VideoProjectPackFixtureView` 注册 `videoprojectpack` 快照。
- 可选/依赖：不改 `VideoChannelExport`（V-07/V-09）；LUT 是包内文件后 `ColorGrading.loadLUT` 用绝对路径可读；`ProxyMediaStore` 不进包（可再生，manifest 不记录代理）。

### 6.4 验收、风险与回退

- **Harness**：`gatherReferences` 去重/sources+clips+LUT 排序；`packedName` 扩展名规范化/非法变 `bin`；`validatePackedPath` 拒绝 `..`/绝对/非 `files/`/坏 hash；`remap` 映射所有 source URL/`SourceRef`/`lutPath` 且缺一项返回 nil；`verify` 真值表（合法、schema 错、missing、size、hash、project-mismatch、unsafe path、重复/空 files）；manifest encode/decode；`pruned`/limits。目标 ≥16 checks。
- **定向 E2E `video-project-pack`（≥16 checks）**：ffmpeg 生成 2s mp4 + 小图/小 `.cube` LUT；通过 `/video/edit` 建工程（addclip/addimage/color lut?）；调用 pack → 新目录存在、manifest schema、files 哈希/字节正确、project.dtl 解码且 remap；源文件字节不变、输出目录原不存在；二次 pack 同 output → `output-exists`；修改 pack 内文件一字节 → verify `hash-mismatch`；删除一个 packed 文件 → `missing-file`；改 manifest 路径 `../x` → `unsafe-path`/`invalid-manifest-entry`；移动/删除原始素材后 `pack/open` 仍载入工程且 source URL 指向包内文件（`/video/edit state` 或 `/video/state` 检查 clips/sources 可读）；源缺失时 collect 阻断 `missing-media` 且无输出残留；`videoprojectpack` 快照 PNG（若加夹具）；清理输出与临时。
- **回归**：`video-channel-export`、`video-delivery-verify`、`video-channel-sidecars`（按实际 area）、`videopro` 工程保存/加载/导出相关既有测试（`video-pro` 或 `video-parity` 等，先用 `--list` 确认）；`TimelineCore`/project Codable 回归；只读 LUT/源不被修改。
- **性能/资源**：大素材流式 1MB 复制+哈希，不读整个文件进内存；单线程顺序复制，不并发多文件避免磁盘抖动；复制可取消（Task.isCancelled 时清理临时，不留半成品）；不设置硬大小上限但预检剩余空间、错误可见；`verify` 对超大素材 `deep=false` 可只查 existence/size（UI 可用 deep=true 与进度说明）。
- **风险/回退**：移动/修改素材并发的 TOCTOU → 复制时读出的字节哈希与实际复制字节同源计算，失败/大小变则 `read-failed`；路径含特殊字符/同名不同内容 → 内容寻址哈希+扩展名，manifest 映射原路径；符号链接目标 → 读目标内容但 manifest 记原路径，安全路径检查拒绝包内链接；回退：隐藏 Export/Open 按钮/端点只读保留，`.dtl` 正常保存/加载不受影响。
- 依赖：I-07 collect 的原子临时目录+回读范式（代码不共享，仅设计参考）；`TimelineCore.Project.sources` 可选旧工程兼容；`MulticamCore.Group` 若有额外源路径，gather 也遍历其引用路径（实现时以 `grep` 复核字段，第 0 天确认）。

---

## 7. ⑥ ImagePro I-09：`.desimage` 多代备份历史与指定恢复（P1，M）

### 7.1 用户场景与现状依据

**用户场景**：用户连续多天编辑 `.desimage` 工程，每次都成功保存；今天误覆盖后想回到前天/上一个版本。I-08 只保留最近 1 份固定 `<target>.bak`，再 save 一次就把它覆盖了，旧版本不可找回。

**当前源码复核（2026-12-18）**：
- `ImageProjectPackageService.save` 每次仅删旧 `.bak`、把旧目标移到 `.bak`、再把临时包换入（`ImageProjectPackageService.swift:175-216`）；`backupStatus` 只读固定 `.bak`（227-234）；`recover` 只处理固定 `.bak`（236-330）；`ImageProjectSaveCore` 仅 `backupSuffix ".bak"`/`backupURL`/`recoveryState`（`ImageProjectSaveCore.swift:6,56-82`）。
- `ImageProjectAuditSheet` 只显示单份备份/恢复（`ImageProjectAuditSheet.swift:89-112`）；桥 `/image/project/recover` 仅 `path/confirm`（`AutomationServer.swift:581,1522-1528`）。

### 7.2 设计契约

新增 **Foundation-only `Features/ImagePro/ImageProjectBackupHistoryCore.swift`（进 harness）**：

```swift
nonisolated enum ImageProjectBackupHistoryCore {
    static let maxHistory = 3
    struct EntryID: Equatable, Sendable { var raw: String /* backup-yyyyMMdd-HHmmss-SSS-uuid8 */ }
    struct EntryInfo: Equatable, Sendable {
        var id: String
        var savedAt: Date
        var valid: Bool
        var bytes: Int?
        var fileCount: Int?
        var layerCount: Int?
    }
    static func historyDirectory(for target: URL) -> URL // 同父目录 .<targetName>.history
    static func makeEntryID(date: Date, uuid: UUID = UUID()) -> String
    static func validateEntryID(_ id: String) -> Bool // 无 /、..、只允许安全字符
    static func entryURL(historyDir: URL, id: String) -> URL?
    static func parseDate(from id: String) -> Date?
    static func pruned(_ entries: [EntryInfo], keep: Int = maxHistory) -> [String] // 返回要删除的最旧 id
    static func selectEntry(_ entries: [EntryInfo], id: String) -> EntryInfo? // valid 才可选
    static func recoveryPlan(hasTarget: Bool, hasBak: Bool, bakValid: Bool, requested: EntryInfo?) -> ...
}
```

- **轮换规则**：固定 `.bak` 仍是“最近一次保存的上一版”，语义与 I-08 完全一致；新增历史保留更早的 2–3 份（`maxHistory=3` 除此之外的旧 `.bak`）。
  - 保存已有目标时，**在现有 remove/移动 `.bak` 之前**：若 `.bak` 存在，创建 `historyDir`（0700 默认即可），生成新 `entryID`，把旧 `.bak` 整体 `moveItem` 到 `historyDir/<id>`（即使旧 `.bak` 损坏也移动保留，不丢数据）；记录 `rotatedEntry`。`historyDir` 创建/移动失败 → 回退 `backup-failed`，目标与 `.bak` 不动。
  - 之后保持 I-08：`move target -> .bak`；`move temp -> target`。
  - 失败回滚：若 `move temp -> target` 失败，先尽量把 `.bak` 移回 target（恢复旧目标），再把 `rotatedEntry` 移回 `.bak`；若 `move target -> .bak` 失败，把 `rotatedEntry` 移回 `.bak`，target 不动；回滚失败返回 `rollback-failed`（并保留 `rotatedEntry`/临时位置路径供排查）而不是静默丢数据。
  - 保存成功后才 `prune` 历史到 3 份（按 `savedAt` 旧→新删最旧；删除失败不把已成功保存标失败，只记录 `historyPruneWarning`/返回中说明；下次保存再清理）。
  - 首次保存（无目标）不产生 `.bak`/历史；临时包验证失败不碰任何备份。
- **列表**：`backupHistory(path)` 只读，返回 `{ok, path, backupAvailable, backupValid, history:[EntryInfo], invalidHistoryCount}`；每个 entry 用 `inspectPackage` 只读验证（可复用 `ImageProjectSaveCore`/service 内部 helper），解析目录名时间 id；忽略无关/临时文件；按时间倒序；不写盘、不修复。
- **指定恢复** `recover(path: rawPath, confirm: Bool, backupID: String? = nil)`：
  - `backupID == nil`：完全走现有 I-08 逻辑（`.bak` 优先），响应不变。
  - `backupID != nil`：校验 id/entry 存在且 valid（否则 `backup-not-found`/`backup-invalid`）；`confirm=false` → `confirm-required`；将选中 entry 复制到临时目录 `.<target>.restore-tmp-uuid` 并 `inspectPackage(exact:false)` 验证；验证失败 `restore-failed`/不改目标。目标存在时执行与保存同款的轮换换入：旧 `.bak` 轮换到历史（保留数据）→ 目标移至 `.bak` → 临时包移至目标 → 验证目标有效；任何失败按上述回滚（target 恢复、`.bak` 恢复）。成功后返回 `{ok:true, recovered:true, backupUsed:true, source:"history", historyID, backupPath:<.bak>, state:"restored"}`；不删除选中的历史 entry（保留版本列表）。
  - 不自动修改/创建/删除其他历史条目（成功后可 prune 到 3，注意选中 entry 可能刚被复制保留，当前 target 原样进入 `.bak`；旧的 `.bak` 已轮换）。
- 兼容：旧工程无 `.history` 目录 → 空列表；`.bak`/旧 recover 结果互不影响；新增错误码：`backup-not-found`、`backup-invalid`、`restore-failed`、`rollback-failed`、`history-failed`（列表/轮换失败返回，不覆盖原码）。

### 7.3 接口、UI 与接线

- **桥**：
  - 新增 `POST /image/project/backups` `{path:string}` → `{ok, backupAvailable, backupValid, history:[{id,savedAt,valid,bytes?,fileCount?,layerCount?}], invalidHistoryCount}`；`ep` 文档 + `docs/BRIDGE.md` + `docs/MODULE-IMAGEPRO.md`。
  - `POST /image/project/recover` 原参数 `{path, confirm}` 保留；新增可选 `backupID:string`；返回额外 `source/historyID/backupPath`（不破坏旧断言）。`POST /image/project/audit` 输出增加 `historyCount`/`historyInvalidCount`（附加字段）。
  - `/image/edit` project op 仍 `save|open|audit|collect|recover`（backups 用独立路由；不改既有 op 校验或新增 `op=backups`？也可支持 `op=backups` 兼容；默认独立路由即可）。
- **UI**：`ImageProjectAuditSheet` 在现有 `.bak` 区块下显示历史列表（`historyCount` 条、日期、valid/invalid、每行「Restore…」按钮 AX `image.project.history.restore.<id>`；整体 AX `image.project.history.list`）；点击需确认 alert（提示当前目标会保留为 `.bak`、选中历史版本成为当前）；恢复后刷新 audit；消息显示结果。`ImageProjectSaveFixtureView` 可扩展展示历史行或新 `imageprojecthistory` fixture 注册 `panelSnapshot`；三语本地化补齐。
- 不新增 Agent 工具；不触碰用户工程直到显式确认；历史目录放在工程同父目录（隐藏名，不进入同步/备份域）。

### 7.4 验收、风险与回退

- **Harness**：entryID 格式/解析/拒绝非法 id；`historyDirectory`/`entryURL` 路径安全；prune 保留最新 3（时间相同用 id 稳定排序）；selectEntry 仅 valid；recoveryPlan 分支；旧 `recoveryState` 全量回归。目标 ≥14 checks。
- **定向 E2E `image-project-history`（≥16 checks）**：按现有 I-08 fixture 创建工程并连续保存 4 次（每次改不同层/颜色，记录每版树哈希）→ 检查 `.bak` == 第 3 次树、history 含第 1/2 次（≤3）；`POST /image/project/backups` 列出 valid entries；`recover backupID` 需 `confirm=true`（先 false → `confirm-required` 目标不变）；确认恢复指定历史版本 → 目标树 == 该历史树、旧当前目标进 `.bak`、历史条目仍在；篡改历史包 manifest/文件 → list valid=false 且恢复 `backup-invalid`/`backup-not-found`；损坏后保存 → 旧 `.bak` 轮换仍保留/不崩溃；旧 I-08 `recover`（无 backupID）仍工作；symlink target 拒绝；`imageprojecthistory` 快照 PNG；清理目录。
- **回归**：`image-project-save`（I-08 全量 16/16）、`image-project-audit`/`image-project-collect`（I-07）、`image-object-preservation` 若相关；不改变 `.desimage` 内容格式与保存返回字段。
- **性能/空间**：轮换 rename 同卷 O(1)，不复制大包；指定恢复复制一份包到临时（与包大小成正比，流式/FileManager copy 由系统优化），可接受；最多 3 份额外磁盘占用；列表只读 inspect 包（校验结构，不读全部像素？`inspectPackage` 当前会检查 mask/layer PNG 能否 load，可能读文件；≤3 份，后台/主线程? `ImageProjectAuditService` 原本同步；计划在桥/服务保持轻量，若大包导致卡顿可只先读 manifest？设计：列表 validity 检查可复用 `inspectPackage`，但 `image-project-history` 运行在 bridge 后台? `AutomationServer` 主线程调用；为安全设上限 3 份、只读必需文件。记录性能预算：3 份列表 <300ms（典型），不阻塞 UI 长任务可用 async 改造；不增加缩略图/像素缓存。）
- **风险/回退**：回滚失败路径可能遗留历史目录临时包 → 返回明确 `rollback-failed` 并保留文件路径，不删除；历史目录与目标同父级可能被用户清理 → 不崩溃；旧 `.bak` 损坏被轮换到历史不影响 `.bak` 最新保存行为；回退可关闭历史轮换/列表仅保留 `.bak`（新目录不参与现有恢复），I-08 行为不受影响。

---

## 8. ⑦ 办公 O-11：源版本冲突保护全写入口覆盖（P1，M）

### 8.1 用户场景与现状依据

**用户场景**：用户用 DOCX 修订面板接受/拒绝修订、增删/回复批注，或用 PPTX 图片裁剪、从查看器删除批注时，外部程序（WPS/Word/PowerPoint/同步客户端）同时改了同一个文件；当前这些局部入口直接读-改-写并覆盖 `.bak`，没有打开时快照对比、冲突提示或另存副本，可能把外部的新改动覆盖掉。

**当前源码复核（2026-12-18）**：
- `OfficeSourceSnapshot` 已实现“打开时 stamp + 临时副本 + `currentCheck()` + `saveCopy(to:apply:)`”（`OfficeSourceVersionIO.swift:128-186`）；`OfficeSourceVersionCore/IO` 已有 SHA-256/stamp/`precheck`（`OfficeSourceVersionCore.swift:7-92`；`OfficeSourceVersionIO.swift:1-125`）。
- 已接入冲突保护的仅：`DocxParagraphEditorView`（`…:29,131-145,363-420`）、`PresentationTextEditorSheet`（`…:20,57-72,252-360`）、`PPTXCommentSheet`（`…:18,90-104,109-190`）。
- **未覆盖**：
  - `DocxRevisionPanel` 的 `addReply`/`addComment`/`deleteComment`/`apply` 直接 `writeBackup()` + `DocxTextPatcher.addReply/addComment/deleteComment/editRevisions(file: fileURL, ...)`，无 stamp/冲突检查（`DocxRevisionPanel.swift:196-270`）；
  - `PPTXCropSheet.save()` 直接 `PresentationImageCropper.crop(... inPlace: true)`，无 stamp/冲突检查（`PPTXCropSheet.swift:109-140`）；
  - `PresentationViewerView.deleteComment` 直接 `PPTXCommentPatcher.delete(... inPlace: true)`，无 stamp/冲突检查（`PresentationViewerView.swift:471-489`）。
- 桥侧各 Office 写端点已统一走 `OfficeSourceVersionIO.precheck(body, at:)`（`AutomationServer+Office.swift` 多处，如 386/431/545/…/1016/1061），支持可选 `expectedSha256` 返回 `source-changed`；缺口在 UI 本地写入口。

### 8.2 设计契约

新增共享逻辑（尽量少新文件，抽 Foundation-only 纯判定更易 harness）：
- `OfficeSourceVersionIO` 增加纯函数/辅助：
  ```swift
  enum ConflictGuard {
      static func check(expected: Stamp?, current: SourceState) -> OfficeSourceVersionCore.Check
      static func canWrite(_ check: OfficeSourceVersionCore.Check) -> Bool // 仅 .match
  }
  static func stampFile(...) // 复用 stamp(at:)
  ```
  UI 侧每个入口持有 `@State private var sourceSnapshot: OfficeSourceSnapshot?`、`conflictStamp: Stamp?`、`showConflict=false`。
- **统一写前/写后流程**：
  1. 打开/加载数据时创建 `OfficeSourceSnapshot(sourceURL: fileURL)`（同时抓打开时的 HTML/XML 与原始文件副本）；失败显示明确错误，不进入可写状态。
  2. 每次原位写入前调用 `sourceStillMatches()`：`snapshot.currentCheck()`；`.changed(_, current)` 设置 `conflictStamp=current`、`showConflict=true`，返回 false（不写、不改 `.bak`）；`.missing`/`.unreadable` 显示错误，不写。
  3. 通过后再按现有实现写 `.bak` 并执行补丁；补丁前再次检查（双检，沿用已覆盖编辑器的模式）；若二次检查冲突同样中止且不改目标（不残留本次 `.bak`? 现有已覆盖编辑器有备份清理；本项实现时按该模式，冲突时不覆写有效旧 `.bak` 或回滚备份，确保原文件不变）。
  4. `.sheet(isPresented:$showConflict)` 使用现有 `OfficeSourceConflictSheet`（传入 `fileName`、`opened: snapshot.stamp`、`current: conflictStamp`、`onReload` 重新 load/关闭 sheet、`onSaveCopy` 调 `snapshot.saveCopy(to:)` 在用户选的新路径上执行同一补丁、`onCancel` 关闭）。
  5. “另存副本”：`snapshot.saveCopy(to: output)` 在打开时快照的临时副本上执行相同补丁（对修订/批注调用对应 `DocxTextPatcher`，对裁剪调用 `PresentationImageCropper.crop(inPlace: true)`? 在副本上做原地裁剪/或 inPlace=false 输出到 work 路径；对删批注在副本上调用 `PPTXCommentPatcher.delete(inPlace:true)`），不把旧索引套到已经变化的外部文件；用户取消保存面板则不写。
- **覆盖入口清单（本项验收必须全部有冲突提示）**：
  | 入口 | 补丁调用 | 另存副本实现 |
  |---|---|---|
  | `DocxRevisionPanel` 接受/拒绝修订 | `DocxTextPatcher.editRevisions(file:ids:action:)` | snapshot 副本上同一调用 |
  | `DocxRevisionPanel` 添加/回复/删除批注 | `addComment/addReply/deleteComment` | snapshot 副本上对应调用 |
  | `PPTXCropSheet` 应用裁剪 | `PresentationImageCropper.crop(from:slideIndex:pictureIndex:crop:inPlace:true)` | 副本上执行并写用户指定新 `.pptx` |
  | `PresentationViewerView` 删除批注 | `PPTXCommentPatcher.delete(from:slideIndex:idx:inPlace:true)` | 副本上 delete 后另存用户指定路径 |
- 不改变补丁/裁剪/批注核心逻辑、既有 `.bak` 命名、已覆盖三个编辑器的行为；`PresentationViewerView.replaceImage` 输出新文件不改源，排除（记录在 §0.2/后续）。

### 8.3 接口、UI 与接线

- **桥**：不改既有端点/参数；检查/补充确认 `docx/revisions`、`docx/comment`、`docx/comment/reply`、`docx/comment/delete`、`pptx/crop-image`、`pptx/comments` 全部接受 `expectedSha256` 并在不匹配时返回 `source-changed`（若某个路由缺 precheck，本项接线补齐）；`ep` 描述保持准确；`docs/OFFICE-SUPPORT.md` 更新“修订/裁剪/删批注同样有冲突保护；冲突时只可重载/另存副本/取消”。
- **UI**：上述三个入口加冲突 sheet（复用 `OfficeSourceConflictSheet`）+ 结果消息；AX 沿用 `office.conflict.title/save-copy/reload/cancel`，三个入口各自新增按钮 AX 如 `pptx.crop.apply` 已有、冲突 sheet 内通用 ID 即可；`DocxRevisionPanel` 现有 AX 命名补充 `docx.revision.add/reply/delete/apply` 等以便自动/AX 驱动（如已有则保持）。
- **离屏快照**：新增 `officeconflict` fixture（固定 `OfficeSourceConflictSheet` 数据，在 init 备好）注册 `panelSnapshot`；便于视觉检查冲突 sheet。
- 三语文案补齐；`docs/OFFICE-SUPPORT.md` 同步边界。

### 8.4 验收、风险与回退

- **Harness**：`OfficeSourceVersionIO`/guard 不匹配/匹配/missing/unreadable、stamp 生成稳定、snapshot 副本校验；如抽取 `OfficeEditConflictPolicy` 纯逻辑测分支；现有 Office source version tests 回归。目标 ≥10 checks（若现有测试已覆盖核心，则新增 UI 入口策略/另存路径校验）。
- **定向 E2E `office-conflict-coverage`（≥14 checks）**：用 fixture 生成 DOCX/PPTX；对每个受影响桥端点发送带过期 `expectedSha256` 的写请求 → 返回 `source-changed`、文件字节/哈希不变、不产生新 `.bak` 破坏；匹配 `expectedSha256` 时原操作成功；`officeconflict` 快照 PNG；若可在封闭实例用 AX/桥触发 UI 的 `DocxRevisionPanel`/`PPTXCropSheet` 流程，验证外部修改文件后操作弹 `OfficeSourceConflictSheet`（若 AX 不可用，至少验证共享 snapshot/guard 服务与桥 + 夹具；实际 UI 点击链为手动/前台项，不在自动路径强求）；源文件校验 `unzip -t` 等既有 Office 用例回归。
- **回归**：`office-preflight`、`pdf-preflight`、`docx-paragraph`、`pptx-text`、`pptx-crop`、`pptx-comment`、`docx-comment`（按 `tests/targeted.json` 实际名字运行相关 area）；Office 编辑返回/备份行为不变，旧文件兼容。
- **风险/回退**：冲突二次检查与补丁之间仍有微小窗口（与现有 O-03 一致，不宣称强事务锁；补丁失败时保留/恢复 `.bak`、目标不变）；snapshot 临时副本清理由 `deinit` 处理；另存副本路径不得与源相同、存在时先备份/按现有 Office 另存语义（不覆盖源）；可回退为保留桥 precheck 与已覆盖三入口，隐藏/停用新增入口冲突 UI，不影响读取/桥。
- 依赖：O-03 `OfficeSourceSnapshot`/`OfficeSourceConflictSheet`；无跨项依赖（E2E 可与现有 Office fixtures 共用但不共享状态）。

---

## 9. 跨条目契约、状态机与错误码

### 9.1 共享 Core 与文件地图

| 条目 | 新 Core（Foundation-only，harness） | Store/Service/UI/桥 |
|---|---|---|
| P-10 | `Features/Promotion/PromotionReportPackVerifyCore.swift` | `PromotionReportPackVerifyService.swift`、`PromotionReportPackVerifySheet.swift`（含 fixture）、`PromotionReportArchiveSheet` 加按钮、`AutomationServer.swift` + BRIDGE |
| B-09 | `Features/Downloads/DownloadVerificationCore.swift` | `DownloadVerificationService.swift`、`DownloadVerificationSheet.swift`（含 fixture）、`DownloadStore`/`DownloadItem`/`DownloadPanel`、`AutomationServer.swift` + BRIDGE |
| A-09 | `Features/Agent/SkillTreeHistoryCore.swift` | `SkillHistoryStore`/`SkillHistoryCore` 扩展、`SkillHistorySheet`、`SkillPackageImportService`/`SkillStore`/`SkillCandidateStore`/`AgentSkillsView` hook、`AutomationServer+AgentData.swift` + BRIDGE |
| F-09 | `Features/Agent/PageProtocol/DPPStudioReceiptExportCore.swift` | `DPPStudioReceiptExportService.swift`、`DPPStudioReceiptHistorySheet` 加导出按钮、fixture、`AutomationServer.swift` + BRIDGE |
| W-10 | `Features/Jobs/ResidentQueueControlCore.swift` 扩展 | `ResidentQueueStore.swift`、`BackgroundAgentRunner.swift`、`ResidentJobCoordinator.swift`、`ResidentQueueRowsView.swift`、`JobsPanel.swift`、`AutomationServer+ResidentQueue.swift`/`AutomationServer.swift` + BRIDGE |
| V-10 | `Features/VideoPro/VideoProjectPackCore.swift` | `VideoProjectPackService.swift`、`VideoEditorStore`（open snapshot/映射）、`MultiTrackEditorView`、`VideoProCommands`/`AutomationServer` + BRIDGE/MODULE-VIDEOPRO |
| I-09 | `Features/ImagePro/ImageProjectBackupHistoryCore.swift` | `ImageProjectPackageService` 轮换/列表/指定恢复、`ImageProjectAuditSheet` 历史列表、`ImageProjectSaveFixtureView` 或新 fixture、`AutomationServer` + BRIDGE/MODULE-IMAGEPRO |
| O-11 | `Features/Office/OfficeSourceVersionCore.swift`/`IO` 扩展（或新 guard） | `DocxRevisionPanel`、`PPTXCropSheet`、`PresentationViewerView` + `OfficeSourceConflictSheet` 复用/fixture、`AutomationServer+Office.swift`（precheck 复核）+ OFFICE-SUPPORT |

**文件组织规则**：一文件一类型；新 View >50 行独立文件；`private struct` 夹具若 >50 行单独 fixture 文件；所有 Core 同步进 `tests/run.sh` SOURCES（按既有 `main.swift` 引入方式）；`tests/targeted.json` 新增 area；新 UI 快照在 `AutomationServer.panelSnapshot` 注册且 fixture init 固定数据。

### 9.2 持久化与兼容矩阵

| 条目 | 新增持久数据/格式 | 兼容/迁移 | 不进同步 |
|---|---|---|---|
| P-10 | 无新写数据（只读目录） | pack schema 固定 `promotion-report-pack/1`；旧 pack 可校 | 是 |
| B-09 | `HistoryItem.sha256: String?`（DiskStore JSON） | 缺键 decode 为 nil；`encodeIfPresent`；不改变原 history 文件键名/结构 | 是 |
| A-09 | `skill-backups/tree-history/<safeName>/<versionID>/{manifest.json,files/}` | 旧 `skill-backups/history/<safeName>/*.md` 保留可读/可恢复；新目录不进 `skills` 同步目录 | 是 |
| F-09 | 用户目标目录导出包（文件夹） | `receipts.json`/manifest schema v1；`StoredReceipt` 字段向后兼容 | 是（用户自管文件） |
| W-10 | `AppPrefs.defaults` 布尔键 `jobs.residentQueuePaused` | 缺键 false；不写原 `jobs.residentQueue` 数组格式；旧队列文件原样解码 | 是（本机偏好） |
| V-10 | 用户目标目录 `.dtlpack/`（manifest/project.dtl/files） | 新格式 v1；`.dtl` 自身不变，旧工程加载路径 `sources` 可选逻辑不变 | 是 |
| I-09 | 目标父目录 `.<name>.history/backup-…/`（≤3 份） | 旧工程无历史目录→空；`.bak`/`.desimage` 格式不变；旧 recover 不变 | 是 |
| O-11 | 无新持久化（冲突时只读/另存新文件） | 旧 `.bak`/源文件行为不变；已覆盖三入口不变 | 是 |

**全局编码兼容**：任何新增 Codable 字段 Optional + 手写 `decodeIfPresent`；日期用 ISO8601 UTC 展示/秒或毫秒时间戳明确；路径写入前 `standardizedFileURL`/`resolvingSymlinksInPath` 校验；错误码字符串稳定，UI 本地化映射不拼英文错误当唯一信息。

### 9.3 统一安全与隐私不变量

1. **只读优先**：校验/列表/导出（P-10/F-09/V-10 verify/I-09 backups/audit）绝不写被检查目录或源文件；写操作只落用户显式选定输出/目标并先写临时、回读验证、原子改名，失败不改旧目标。
2. **源文件保护**：V-10 不移动/修改源素材；I-09 轮换用 rename 并回滚；O-11 冲突时不写源/不覆盖有效 `.bak`；B-09 不改下载文件。
3. **脱敏**：F-09 永不写 fill/select 值（模型无值 + 导出字段白名单）；A-09 历史只复制技能目录内普通文件，不读密钥/外部；P-10/V-10 只读包内文件，不跟随 symlink 逃逸。
4. **路径安全**：拒绝符号链接目标/路径穿越/绝对路径；报告/issues 只返回相对路径（P-10/V-10）或用户输入原始路径（本地）；临时目录用固定前缀同父级并在失败清理。
5. **无网络/无平台动作**：本版所有条目离线；不调用模型、不调用真实平台、不上传导出包；不触碰 `/Applications/Desire.app`、不重开 App Sandbox。
6. **测试隔离**：封闭实例 `--data-dir`；不触碰真实用户目录/偏好；不写用户技能目录/工程/下载目录以外的位置；测试后按脚本记录的 id 清理，保留不确定数据并在汇报说明；不删 `*.archive.json`。

### 9.4 统一错误码表（本版新增/涉及）

| code | 条目 | 触发 |
|---|---|---|
| `invalid-input` | 所有桥 | 参数缺失/格式非法（uuid/path bool 等） |
| `not-found` / `not-directory` | P-10/V-10/I-09 | 目标目录不存在/不是目录 |
| `manifest-not-found` / `manifest-invalid` / `unsupported-schema` | P-10/V-10 | 包 manifest 缺失/解析失败/schema 不认识 |
| `invalid-manifest-entry` / `unsafe-path` | P-10/V-10 | manifest 条目非法/越界/符号链接路径 |
| `missing-file` / `file-too-large` / `size-mismatch` / `hash-mismatch` | P-10/V-10 | 文件缺失/超限/字节/哈希不一致 |
| `snapshot-invalid` / `snapshot-mismatch` / `report-md-mismatch` | P-10 | 快照校验失败/字段与 manifest 不一致/md 与 snapshot 不一致 |
| `unexpected-file`（warning） | P-10 | 包目录额外文件 |
| `download-not-found` / `not-completed` / `read-failed` / `queue-cancelled`(内部) | B-09 | 条目不存在/非完成/读文件失败 |
| `invalid-name` / `invalid-version` / `version-not-found` / `skill-not-found` / `unsafe-entry` / `too-many-files` / `package-too-large` / `backup-failed` / `restore-failed` / `verify-failed` | A-09 | 技能历史/恢复 |
| `history-empty` / `output-exists` / `write-failed` / `verification-failed` / `export-too-large` | F-09/P-10/V-10 | 导出/写入/回读校验失败 |
| `output-exists` / `missing-media` / `unreadable-media` / `insufficient-space` / `project-mismatch` / `mapping-failed` | V-10 | 收集/打开 |
| `backup-not-found` / `backup-invalid` / `rollback-failed` | I-09 | 历史恢复/回滚 |
| `source-changed` / `source-missing` / `source-unreadable` | O-11 桥与 UI | 源版本冲突（沿用 O-03） |
| `queue-paused`（仅文档语义，不新增错误返回） | W-10 | 暂停时不返回失败；等待挂起直到恢复/取消 |

**错误响应约定**：桥失败统一包含 `ok:false`、稳定 `code`、`error:"Error: \(code)"`（或 `Error: <message>`）；UI 用本地化文案+code 提示；禁止把密钥/填充值/正文放进错误详情。

### 9.5 UI 线框（ASCII）

**P-10 校验结果 sheet**
```
┌─ Verify Report Pack ───────────────────────────────┐
│  [✓] Verified   PromotionReport-1a2b3c4d-…         │
│  Snapshot: 1A2B3C4D-…   Files checked: 2/2         │
│  Missing 0 · Size 0 · Hash 0 · Warnings 1 · Errors 0│
│  ┌ Issues ────────────────────────────────────────┐ │
│  │ WARN unexpected-file  README.md                │ │
│  └────────────────────────────────────────────────┘ │
│                                      [Close]       │
└────────────────────────────────────────────────────┘
```

**B-09 下载核验 sheet**
```
┌─ Verify File ──────────────────────────────────────┐
│  installer.dmg                                     │
│  State: [Digest mismatch] / [Verified] / [Size only]│
│  Expected bytes: 12,345,678   SHA-256: 7d3e…        │
│  Actual bytes:   12,345,678   SHA-256: 9a11…        │
│  ( ) No baseline hash recorded — [Record Baseline]  │
│  [Recheck] [Reveal in Finder]               [Close] │
└────────────────────────────────────────────────────┘
```

**A-09 技能历史 sheet**
```
┌─ Version History · my-skill ───────────────────────┐
│ 2026-12-18 10:15 · 3 files · 12 KB  [tree][current]│
│ 2026-12-17 18:02 · 2 files · 8 KB   [tree]         │
├───────────────────────────┬────────────────────────┤
│ SKILL.md diff (+3 -1)     │ Files                  │
│ …                         │ changed reference.md   │
│                           │ removed notes.md       │
│                           │ added assets/a.png      │
│                           │          [Restore…]    │
└───────────────────────────┴────────────────────────┘
```

**F-09 导出/ W-10 队列表头**
```
DPPStudioReceiptHistorySheet: [Copy Summary] [Export Audit Pack…] [Clear History…] [Close]
JobsPanel Waiting Queue: [Pause Queue / Resume Queue]  0/50  (Paused badge)
```

**V-10 导出/打开包**：MultiTrackEditorView 文件栏 `Open Project Pack…` / `Export Project Pack…`，导出结果消息 `Packed N files (X MB) → …dtlpack · manifest verified`。

**I-09 备份历史（ImageProjectAuditSheet 底部）**
```
History (3)
  2026-12-17 09:10  valid  2.4 MB / 6 files  [Restore…]
  2026-12-16 21:05  valid  2.4 MB / 6 files  [Restore…]
  2026-12-15 12:00  invalid —                  [—]
```

**O-11 冲突 sheet**：复用现有 `OfficeSourceConflictSheet`（标题/opened/current/Reload/Save Copy/Cancel），三个入口仅新增调用与消息，不新建第二种冲突 UI。

### 9.6 可发现性/本地化/AX 清单

- 新桥端点：`POST /promotion/reports/verify-pack`、`POST /downloads/verify`、`POST /dpp/studio/executions/export`、`POST /resident/queue/pause`、`POST /video/project/pack`、`POST /video/project/pack/verify`、`POST /video/project/pack/open`、`POST /image/project/backups`（另 `/image/project/recover` 加 `backupID`）；A-09/F-09/W-10 扩展响应字段；全部进 `ep`/BRIDGE（`check-routes.py` 校验）。
- 新/扩展离屏快照：`promotionreportverify`、`downloadverify`、`skillhistory`、`dppstudioreceiptexport`、`residentqueuepaused`、`videoprojectpack`、`imageprojecthistory`、`officeconflict`；均需在 `panelSnapshot` 列表与 fixture init 准备数据。
- 新本地化键：三语补齐（en/zh-Hans/zh-Hant），不把既有已发布文案改动到破坏旧测试；harness 现覆盖本地化键检查（`check-localization-coverage.py`），实现后必跑并记录数字。
- 新 AX identifier：按 §1–8 局部分配 `promotion.reports.verify*`、`downloads.verify.*`、`skill.history.*`、`dppstudio.receipts.export`、`jobs.queue.pause`、`video.projectPack.*`、`image.project.history.*`、复用 `office.conflict.*`；UI 可见按钮均有 label/help。
- 文档：`BRIDGE.md`、`OFFICE-SUPPORT.md`、`MODULE-VIDEOPRO.md`、`MODULE-IMAGEPRO.md`、必要时 `ARCHITECTURE-DECISIONS.md`（队列暂停/恢复语义）；CHANGELOG `[Unreleased]` 按条目 `scripts/changelog.py add`，What's New 0.9.38 至少 3 条三语亮点；规划稿 §实施记录与 `AGENT-HISTORY.md` 实现后回填（实施阶段）。

### 9.7 性能/资源预算（先基线后阈值）

| 条目 | 操作规模 | 预算/实现约束 |
|---|---|---|
| P-10 | pack ≤7MB；3 文件 | 流式/整读 ≤150ms；不写盘；issues ≤50 |
| B-09 | 大文件哈希 | detached 1MB 块、可取消；不阻塞主线程；无后台自动全量哈希；读取失败不崩溃 |
| A-09 | ≤16MB/200 文件/10 版 | 后台复制/哈希，≤500ms 典型；不阻塞 UI；超限稳定错误 |
| F-09 | ≤50 回执 | <100ms；≤2MB；无网络 |
| W-10 | 队列 ≤50 | gate 判定 O(1)；等待者唤醒 O(n) 主线程；持久化偏好单个 Bool；不改队列文件写频率 |
| V-10 | 大素材多 GB | 1MB 流式复制+SHA；单线程顺序 I/O；预检空间；验证 `deep=false` 可跳过哈希；复制期间不阻塞 UI（后台任务） |
| I-09 | 3 份历史/包 | rename O(1) 轮换；列表 ≤3 份 validity 检查；避免读入像素大缓存；指定恢复复制必要时用户可接受延迟并反馈进度/忙状态 |
| O-11 | 单文件摘要 | 沿用 `OfficeSourceVersionIO` 1MB 流式 SHA；打开/写前各一次；冲突检查只读 |

### 9.8 Definition of Done（每项统一）

1. 设计契约中的 Core 类型/错误码/真值表全部落地；新 Core 进 `tests/run.sh` SOURCES 且 harness 全过。
2. 桥端点/扩展字段 `ep` 文档化、`BRIDGE.md` 更新、`check-routes.py` 过；无新工具名（`tool-names` 夹具不变）。
3. UI 三语文案、AX id、快照 fixture/注册完成；无主线程阻塞；无 `Color.accentColor`/`UserDefaults.standard`/`ForEach(indices)` 违规（`check-conventions.py` 过）。
4. 定向 E2E 至少达到各项矩阵目标 checks 且从干净封闭实例可重复通过；相关既有回归全过（记录实际 area 与数字）。
5. 失败/边界：缺失、损坏、篡改、symlink、越界、旧数据兼容、取消/中断、无权限/不可读均有稳定错误码或跳过说明；源/旧工程/旧历史不被破坏。
6. 变更独立 commit（实现+对应测试随项提交；本地化/docs/收口另 commit），未混 unrelated；不改历史已发版文档内容，除规划状态与 §实施记录回填。
7. 文档/CHANGELOG/What's New 在收口批完成；发版前按 `VERSION-PLANNING.md` §4/§5 与 `SIGNING.md` 走 Apple 签名回放与闸门，用户明确说「发」之前不发版/不推送 feat 分支（测试与验证均在本地封闭实例）。

---

## 10. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 10.1 验证矩阵（预计目标，实施后回填实际数字）

| 条目 | Harness（目标） | 定向 E2E（目标） | 相关回归（按 `--list` 复核实际名） | 环境跳过/注意 |
|---|---|---|---|---|
| P-10 | `PromotionReportPackVerifyCore` ≥18 | `promotion-report-pack-verify` ≥16 | `promotion-report-snapshot`、`promotion-metrics-provenance`、`promotion-readiness` | 全自动/后台/无网络 |
| B-09 | `DownloadVerificationCore` + HistoryItem 兼容 ≥15 | `download-integrity` ≥14 | `download-tab-switch`、`download-recovery`（残留 rustEngineDisabled 需隔离）、`download-resume`（新实例）、`download-queue`、`download-queue-restart` | 本地假 HTTP 下载；不触真实 Downloads；结束清假服务/端口 |
| A-09 | `SkillTreeHistoryCore` + legacy/diff ≥18 | `skill-tree-history` ≥16 | `skill-import-preflight`、`skill-contract`、技能历史/补丁/画廊相关既有 area | 封闭 dataDir；测试技能/历史在 dataDir；清理按记录 id |
| F-09 | `DPPStudioReceiptExportCore` ≥12 | `dpp-studio-receipt-export` ≥12 | `dpp-studio-receipt-history`、`dpp-studio-execution`、`dpp-studio-trial/validate` | 用既有 local execution 夹具，不触真实平台 |
| W-10 | `ResidentQueueControlCore`/gate ≥12 | `resident-queue-pause` ≥12 | `resident-queue-control`、`resident`、`task-triggers`、后台 runner 相关 | 测试后恢复 pause=false、清队列；不启真实模型回合 |
| V-10 | `VideoProjectPackCore` ≥16 | `video-project-pack` ≥16 | `video-channel-export`、`video-delivery-verify`、视频工程保存/加载/导出相关 | 需要 ffmpeg/ffprobe（已有跳过口径）；临时目录在 dataDir/tmp；不覆盖源 |
| I-09 | `ImageProjectBackupHistoryCore` ≥14 | `image-project-history` ≥16 | `image-project-save`、`image-project-audit`/collect、图像工程相关 | 封闭 dataDir；临时工程目录；清理全部输出 |
| O-11 | `OfficeSourceVersionCore/IO` guard ≥10 | `office-conflict-coverage` ≥14 | `office-preflight`、`pdf-preflight`、docx/pptx 编辑/裁剪/批注相关 | 封闭实例；AX 前台不可用的 UI 步骤跳过并单列，不伪造通过 |

**发版级（等用户说「发」后才做）**：`release-gates.sh 0.9.38`（增量 Release 构建，警告非阻塞 + Release 冒烟 48/48）→ `release.sh 0.9.38`（harness 全量、本地化键检查、What's New 0.9.38 ≥3 三语亮点、`check-rust.sh`）；改动触达浏览器/Agent 运行路径（W-10、A-09 等）按规范决定是否点名单次 190/agent-eval；`EVAL_E*` 本地条件、锁屏跳过；签名按 D11 切 `apple-env.sh` 并在发布前做 37→38 回放；不跑 perf（非本版启动/页面生命周期改动；如需要 `--only perf` 全自动后台）。功能项定向数字在实现时记录 §11 实施记录，不在发版时重跑。

### 10.2 五维能力证据映射（实施时逐项填“已验证/未验证/不适用”+证据）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-10 | 桥/UI 按钮可调用；schema 明确 | Service 读目录→Core 校验；ep 注册 | Verify Sheet/桥返回 issues 计数 | 只读不改 pack；重开同目录结果稳定 | 缺文件/篡改/schema/快照不一致/符号链接/额外文件 |
| B-09 | 新桥字段/按钮；`HistoryItem.sha256` Optional | DownloadStore 记录/读取 hash→Service 流式校验 | Sheet 显示 expected vs actual 状态 | hash 写入历史、重启/旧 JSON 兼容 | 文件缺失/改字节/截断/不可读/大文件取消 |
| A-09 | `SkillHistoryStore` tree 格式/触发点 | 写入/删除/导入/恢复 hook→tree 快照/diff/restore | Sheet 显示 tree 版本/文件变更/恢复确认 | tree 版本磁盘保留 10、旧 `.md` 兼容 | 超限/symlink/损坏 manifest/恢复失败回滚 |
| F-09 | `POST /dpp/studio/executions/export` + 按钮 | Store 回执→Core 生成→Service 临时目录/回读 | Sheet 导出结果/路径/条数 | 目录包三文件、manifest 哈希可复核 | 空历史/目标存在/写失败/无值泄漏 |
| W-10 | `paused` 桥字段/偏好键/UI 按钮 | waitForSlot/adopt/remove/cancel 全接线 | 队列头 Paused/暂停恢复按钮 | 偏好持久化；重启跳过 adopt | 取消等待者返回 queue-cancelled；恢复唤醒；损坏队列可解码 |
| V-10 | pack 桥/按钮/manifest schema | gather→复制→verify→remap/open | 导出结果/校验报告/打开映射后素材可读 | manifest/project/files 包持久化、可重开校验 | 缺媒体/不可读/空间不足/output-exists/篡改/映射缺失 |
| I-09 | backups 桥/列表 UI/可选 backupID | save 轮换→历史；recover 指定版本 | 历史列表/恢复按钮/结果消息 | 历史目录 3 份 + `.bak` + 旧工程兼容 | 损坏历史/非法 id/confirm 缺失/换入失败回滚 |
| O-11 | 入口 button/sheet + 桥 expectedSha256 | snapshot 检查/双检/另存副本接线 | 冲突 sheet 显示 opened/current 并可重载/另存 | 无新存储；源文件不变、`.bak` 保持 | changed/missing/unreadable/取消/另存路径冲突 |

### 10.3 第 0 天 Go/No-Go（编码前先做，失败则裁剪/顺延并记录）

| 条目 | 0-day 检查（本地、只读/临时文件） | Go 条件 | No-Go 处置 |
|---|---|---|---|
| P-10 | 用 P-09 已生成真实 pack 做最小 Core `verify` 原型；核对 manifest 字段/日期/编码 | 合法 pack 判 ok；单字节/缺文件/坏 schema 判失败 | 若 pack 字段无法无歧义校验，缩小到仅 schema+哈希+快照校验并记录偏差 |
| B-09 | 取现有 `HistoryItem` JSON 样本 + 旧无 sha 样本；用临时文件测流式 SHA/截断/同字节改 | 旧样本解码成功；新可选字段往返；状态真值无歧义 | 若旧数据/多引擎状态混淆，先只做显式条目验证/记录，不自动挂后台 |
| A-09 | 用 A-08 skill 导入测试样本（含 companion/link/超限）验证树枚举/路径安全/staging；核对现有 skill history 旧 `.md` | 正常树复制+旧历史共存；危险条目可拒 | 若旧历史迁移风险高，先独立 `tree-history` 并存（旧路径完全不动），必要时缩小触发点到 import/file-write |
| F-09 | 取 F-08 回执 JSON/桥输出，确认白名单键集合稳定无敏感值 | 能构造 receipts.json/md/manifest 且字段完整 | 若字段变动频繁，锁定导出字段白名单并测试；极端可只导出 JSON |
| W-10 | 阅读 `BackgroundAgentRunner.waitForSlot` 所有调用点（run/resume/其他）并用假 continuation 原型验证暂停/取消唤醒 | 取消条目等待者不会启动；恢复/释放均能唤醒；不重复 resume | 若 `resume` 等非队列调用点语义冲突，缩小到仅 `run` 队列等待者 + 队列暂停门，记录其他调用不变 |
| V-10 | 用真实 `.dtl` + 2s 视频/图片/LUT 试验 gather/remap；核 `TimelineCore.Project`/Multicam 是否还有未列路径 | 所有引用可枚举并映射；缺项可阻断；临时包回读通过 | 若有额外不可收集引用（如字体），在 manifest scope 明确排除或缩小范围并记录 |
| I-09 | 用现有 I-08 save 测试序列检查 4 次保存后 `.bak`/临时目录/错误注入回滚点 | 轮换 rename 可逆；失败回滚旧目标/旧 `.bak` | 若回滚组合过复杂，降级为只保留历史副本不改现有 `.bak` 事务（新历史只读副本）并记录 |
| O-11 | 跑现有冲突编辑器模式阅读三个未覆盖面板/查看器；确认 bridge precheck 是否已齐全部端点 | 三个入口均可注入 snapshot/guard；桥 stale 返回 source-changed | 若某入口补丁不可在副本执行另存，单独记录并缩到其余入口或仅提示 |

---

## 11. 批次、依赖与提交顺序（用户说「按默认开始」后）

| 批次 | 条目 | 依赖 | 提交/验证 |
|---|---|---|---|
| 批 A | ⑧ P-10 旗舰 | 无（依赖 P-09 已发版） | 单独 commit；harness + `promotion-report-pack-verify`；回归 promotion-report/provenance/readiness |
| 批 B | ① B-09、⑦ O-11 | 无（各自独立；B-09 依赖现有 DownloadStore） | 各自 commit；harness + 各自 E2E + 各自回归；不同时占同一实例状态 |
| 批 C | ② A-09、⑥ I-09 | A-09 承接 A-08；I-09 承接 I-08 | 各自 commit；harness + E2E + 回归；A-09 改 Skills 写路径需跑技能相关回归，I-09 跑 image-project-save/audit |
| 批 D | ③ F-09、④ W-10 | F-09 承接 F-08；W-10 承接 W-04/W-09 | 各自 commit；harness + E2E + 回归；W-10 改动 runner/coordinator 需做 `resident`/queue 回归 |
| 批 E | ⑤ V-10 | V-10 依赖 `TimelineCore.Project` 路径字段（无其他项） | 单独 commit；harness + `video-project-pack` + 视频导出/校验回归 |
| 批 F（收口） | 文档/本地化/What's New 0.9.38（≥3 条三语）/CHANGELOG `[Unreleased]`/`ROADMAP`/`ROADMAP-BACKLOG`/`AGENT-HISTORY`/plan §实施记录/Docs 同步；最终检查 | 全部条目完成 | 单独 commit；`check-conventions.py`、`check-routes.py`、本地化覆盖、`git diff --check`；等用户明确说「发」才跑闸门/发版；发版按 D11 切 Apple 签名并回放 37→38 |

**提交拆分规则**：一个已验证条目一个 commit（实现 + 其单元/定向测试随该项）；共享文件（`AutomationServer.swift`、`docs/BRIDGE.md`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`）按条目 hunk/顺序拆分暂存，不混 unrelated；不把实现项混入规划/收口 commit。每项新 Core 写入 `tests/run.sh` SOURCES，`tests/targeted.json` 加 area，E2E 新脚本放 `tests/` 并登记（`check-targeted.py` 校验）。收口后不自动发版，等用户「发」。

---

## 12. 开放问题、风险登记与后续候选池

### 12.1 待用户拍板/默认开放问题（不说则按 D1–D11 实施）

- **P-10 额外文件**：默认 warning 不阻断；若希望严格（任何额外文件即失败）可改默认，但会误伤用户放的 README/校验笔记。
- **B-09 基线时机**：默认只在显式「Record Baseline」/Rust 已有 hash 时记录；是否希望下载完成自动全量哈希？默认不（大文件 I/O 成本），可在后续设置项讨论。
- **A-09 树历史保留**：默认 10 个树版本（同旧 `.md` 上限），旧 `.md` 历史不自动迁移；是否把旧历史也转成树版本？默认不，避免改写既有历史。
- **F-09 导出范围**：默认导出全部 ≤50 条，不提供按时间筛选/单条导出；如需要可后续扩展。
- **W-10 暂停语义**：默认暂停仅阻止待跑条目出队（已运行/正在等槽位的任务挂起直到恢复或取消），不禁用 runner 总开关、不自动取消；若希望暂停同时取消等待者需另行确认。
- **V-10 包体**：默认包含所有 sources/clips/LUT 并阻断缺失；不含代理/字体；是否允许 `skipMissing` 生成“部分包”？默认不（自包含包必须完整）。
- **I-09 历史份数/命名**：默认 3 份隐藏目录 `.<name>.history`；是否希望在 UI 暴露手工删除/清理？默认只列/恢复/自动轮换，不做手动清理（后续可加）。
- **O-11 覆盖边界**：默认只覆盖三个未保护的原位写入口；`PresentationViewerView.replaceImage`（写新文件）不纳入；若后续发现更多原位写入口按检查清单补。
- **签名切换**：v0.9.38 必须切 Apple Development（D11）；发版前 37→38 回放是硬前置，在用户说「发」后执行；不在本规划阶段改签名/发布。

### 12.2 主要风险登记

| 风险 | 触发/检测 | 缓解/回退 |
|---|---|---|
| P-10 校验误报/漏报 | 真实 pack fixture + 篡改 E2E；manifest 字段日期/字节顺序 | Core 严格按 byte hash+快照 verify；保留只读、失败不修复；可回退隐藏按钮，桥保留只读 |
| B-09 大文件卡顿/旧数据不兼容 | 大文件哈希后台流式测试、旧 history JSON 解码；外置卷场景 | 1MB 分块 detached+可取消；Optional decode；sizeOnly 不虚报 verified |
| A-09 树恢复破坏技能目录/旧历史 | 旧 `.md` 版本回归、symlink/超限/恢复失败 E2E | 恢复前快照+临时 staging+回滚；tree-history 与旧 history 分离；触发点 0-day 逐一核对 |
| F-09 脱敏泄漏/导出包不一致 | 白名单键断言 + 哨兵值 E2E；manifest 回读 | 不用任意字典透传；manifest 逐文件 bytes/sha；不修改历史/不重放 |
| W-10 等待者泄漏/重复唤醒/取消不彻底 | 0-day 原型 + 取消/恢复/超时 E2E + 既有队列回归 | 主线程 waiter 表唯一 id/一次性 resume；暂停偏好默认 false；必要时降级为仅暂停队列 UI 不动等待者 |
| V-10 大包复制中断/空间不足/映射失败 | ffmpeg 2s E2E + 缺媒体/篡改/空间测试；0-day 检查额外引用 | 临时目录+回读校验+失败清理；空间预检；打开前 deep verify；只支持已审计路径字段，额外引用明确报 mapping-failed |
| I-09 保存/回滚覆盖旧版本/历史损坏 | 4 次保存/损坏历史/备份恢复 E2E；harness 回滚分支 | 轮换 rename 可逆；失败回滚目标/`.bak`；列表跳过损坏不改；可回退仅保留 `.bak` 与禁用历史 |
| O-11 副本另存越界/UI 冲突逻辑漏入口 | 0-day 逐入口核对 + stale expectedSha E2E + 现有 Office 回归 | 复用 `OfficeSourceSnapshot.saveCopy`；冲突不写/不覆盖；AX 不可用跳过并记录，不伪造 |
| 范围过大（8 项） | 每项独立 commit + 定向检查；0-day 任一失败按裁剪顺序 | 固定裁剪顺序：F-09 → W-10 → V-10 → I-09 → A-09 → O-11 → B-09 → P-10；任一项不半交，顺延并记录 |
| 签名切换导致已装 37 升级拒绝 | 发版前 37→38 回放/`UpdateSigningPolicyCore` 实算 | 使用 `apple-env.sh` 指纹/Team 正确；不静默 ad-hoc；发版后核验资产/证书 |

### 12.3 后续与候补池（不因本版未取而丢弃）

- **运营**：P-01 四平台只读预演（Discourse 可控实例优先，真实账号另行授权）、P-02 真实 L4 发布/回复与 unknown 恢复、P-04 多账号调度/配额/团队审计、P-05 证据矩阵持续维护；P-10 只解决本地交付包核验，不宣称真实平台验证。
- **其他主题**：F-06 有限表达式/断点续跑、W-07 持久 Webhook 投递、V-05 HDR/HLG、V-06 嵌套序列/总线、I-06 RAW/CMYK/PatchMatch/超大图分块、O-07 50k 流式/公式引擎/自由白板继续暂缓独立 spike；`O-05` 矩阵随 O-11 同步维护；下载/技能/视频/图像/办公的合理后续小项（如 P-10 的 pack 导入回放、A-09 历史导出、V-10 增量 pack、I-09 历史清理 UI、B-09 自动基线设置）保留在 `ROADMAP-BACKLOG.md` 候补池，后续按样本/证据逐步纳入。
- **文档**：`ROADMAP-BACKLOG.md` 为 8 个新编号建档并标 `已纳入 v0.9.38 规划`；分析报告原文不改写，后续只追加结论链接；实施后回填本稿 §13 实施记录与 `AGENT-HISTORY.md`；发版后同步 `ROADMAP.md`/`README.md`/BACKLOG 状态。

---

## 13. 规划检查记录（2026-12-18）

- 基线：`main` / `6a7dc7be`（v0.9.37 已发版：tag `v0.9.37` → `bf2ce175` / 构建 678，闸门回执 `e8723af4`，harness 8559/0，本地化 9113 键，文档回填 `6a7dc7be`）。规划分支 `feat/v0.9.38`；本轮只新增/更新规划与索引文档，未改产品代码、未构建/未跑测试、未发版、未推送。
- 已读：`docs/VERSION-PLANNING.md`、`docs/ROADMAP.md`、`docs/README.md`、`docs/ROADMAP-BACKLOG.md`、`docs/ROADMAP-0.9.37-PLAN.md`（含 §13.3）、`docs/ROADMAP-0.9.36-PLAN.md`（§12.3）、`docs/ANALYSIS-*-2026-12-16.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md`、`docs/SIGNING.md`、`docs/OFFICE-SUPPORT.md`。
- 当前源码核实（2026-12-18，`git grep`/读实现，精确位置见各节）：
  - **P-10**：`PromotionReportArchiveCore.swift:64-135,180-295`（Snapshot/verify/encode/decode）；`PromotionReportArchiveService.swift:179-224`（导出一体校验，无独立 verify）；`AutomationServer.swift:1294-1298,2851-2859`（仅 freeze/list/detail/export/delete）；`PromotionReportArchiveSheet.swift:110-130`（无 Verify 按钮）。
  - **B-09**：`DownloadItem.swift:23`（sha256 内存字段）；`DownloadStore.swift:1518-1523,1673-1715,1969-2048`（Rust 赋值、HistoryItem 无 sha 持久化）；`DownloadStore.swift:1160-1200`（存在性扫描）；`DownloadPanel.swift:1080-1100`、`DownloadInspectionSheet.swift:1-22`、`DownloadInspector.swift:8-90,114`（无基线比较/桥仅 inspect）。
  - **A-09**：`SkillHistoryStore.swift:29-68,78-130`（仅 `.md` 快照与 SKILL.md 恢复）；`AutomationServer.swift:802-803,8276-8281`（file write/delete）；`AutomationServer+AgentData.swift:2678-2687`（仅 snapshotIfSkillFile）；`SkillPackageImportService.swift:327,363,619`（只 snapshotFile SKILL.md）；`SkillHistorySheet.swift:1-170`（单文本 diff）；`SkillPackageAuditCore.swift:7-10,160-167`（限制常量）。
  - **F-09**：`DPPStudioReceiptHistoryCore.swift:7-50,181-217`（StoredReceipt/encode/decode 内部）；`DPPStudioReceiptHistoryStore.swift:27-95`（仅 bridgeList/clear/record）；`DPPStudioReceiptHistorySheet.swift:26-31,176-184`（仅 Copy Summary/Clear）；`AutomationServer.swift:1342-1343`（仅 list/clear）。
  - **W-10**：`ResidentQueueStore.swift:35-155,286-343`（无暂停、队列操作）；`BackgroundAgentRunner.swift:78-88,151-161`（waitForSlot 仅槽位/无取消）；`ResidentJobCoordinator.swift:41-115`（adopt 无暂停门）；`ResidentQueueControlCore.swift:1-48`（仅容量/取消判定）；`JobsPanel.swift:124-153`、`ResidentQueueRowsView.swift:4-87`（无暂停 UI）；`AutomationServer.swift:455-458,6691-6728`（无 pause 路由）。
  - **V-10**：`VideoEditorStore.swift:1414-1443,1479-1493,1907-1921`（sources/missing/relink/save/load 路径）；`TimelineCore.swift:576-612,1857`（Project/SourceRef/lutPath）；`VideoProCommands.swift:507-519,560-571`（save/load）；`MultiTrackEditorView.swift:244-248,1433-1447`（UI 按钮）；全仓无 `.dtlpack`/project pack collect/verify（如 `grep -R "dtlpack\|project.*pack"` 无匹配）。
  - **I-09**：`ImageProjectSaveCore.swift:6,56-82`（固定 `.bak`）；`ImageProjectPackageService.swift:175-216,227-330`（单份备份轮换/recover）；`ImageProjectAuditSheet.swift:89-112`（仅单份备份 UI）；`AutomationServer.swift:581,1522-1528`（recover 仅 path/confirm）。
  - **O-11**：`DocxRevisionPanel.swift:196-270`（writeBackup+direct patcher，无 snapshot）；`PPTXCropSheet.swift:109-140`（crop inPlace:true，无 snapshot）；`PresentationViewerView.swift:471-489`（deleteComment inPlace:true，无 snapshot）；`OfficeSourceVersionIO.swift:128-186`（已有 snapshot）；已覆盖入口仅 `DocxParagraphEditorView.swift:29,131-145,363-420`、`PresentationTextEditorSheet.swift:20,57-72,252-360`、`PPTXCommentSheet.swift:18,90-104,109-190`。
- **本规划稿只新增 `docs/ROADMAP-0.9.38-PLAN.md` 并更新 `docs/ROADMAP.md`/`docs/ROADMAP-BACKLOG.md`/`docs/README.md` 的规划状态；未改产品代码、未构建、未跑测试、未发版、未推送。下一步等用户确认范围或说「按默认开始」。**

---

## 14. 实施与验证记录（2026-12-18，按默认 D1–D11 完成，待发版）

> **状态**：实施阶段记录（发版见 §15）；八项全部实施并完成本地定向验证，分支 `feat/v0.9.38`（基线 `main` `6a7dc7be`，规划提交 `44bcf1c7`），后续已 ff 合并 main 并以 `DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`（Apple Development，Team `F8JZTX6J52`）完成回放、闸门与发版。

### 14.1 逐项提交与实际检查

| 条目 | 提交 | 主要落点 | 新定向 E2E（实际通过/总数） |
|---|---|---|---|
| P-10 | `f5e189e0` | `PromotionReportPackVerifyCore/Service/Sheet`、`PromotionReportArchiveSheet`、`/promotion/reports/verify-pack`、`promotionreportverify` 快照 | `promotion-report-pack-verify` **14/14** |
| B-09 | `154fb7c0` | `DownloadVerificationCore/Service/Sheet`、`HistoryItem.sha256` Optional、`/downloads/verify`、`downloadverify` 快照 | `download-integrity` **14/14** |
| A-09 | `2eaf3def` | `SkillTreeHistoryCore`、`SkillHistoryStore` 整树版本/diff/原子恢复、`/skills/versions*`、`skillhistory` 快照 | `skill-tree-history` **18/18** |
| F-09 | `a86bea0e` | `DPPStudioReceiptExportCore/Service`、审核包导出按钮/Sheet、`/dpp/studio/executions/export`、`dppstudioreceiptexport` 快照 | `dpp-studio-receipt-export` **12/12** |
| W-10 | `4565b237` | `ResidentQueueControlCore` 启动闸门、`jobs.residentQueuePaused`、`waitForSlot(queueID:)` 等待者取消、`/resident/queue/pause`、`residentqueuepaused` 快照 | `resident-queue-pause` **8/8** |
| V-10 | `b53f0885` | `VideoProjectPackCore/Service`、`.dtlpack` 收集/校验/打开映射、`/video/project/pack|verify|open`、`videoprojectpack` 快照 | `video-project-pack` **20/20** |
| I-09 | `e0acf409` | `ImageProjectBackupHistoryCore`、`ImageProjectPackageService` 3 代历史轮换/列出/指定恢复、`/image/project/backups`、`imageprojecthistory` 快照 | `image-project-history` **15/15** |
| O-11 | `e07f3519` | `DocxRevisionPanel`、`PPTXCropSheet`、`PresentationViewerView` 接入 `OfficeSourceSnapshot`/冲突 Sheet/另存副本；桥 `expectedSha256`；复用 `officeconflict` 快照 | `office-conflict-coverage` **11/11** |

### 14.2 验证数字（本地封闭实例）

- **Harness / 静态门**：`bash tests/run.sh` **8617/0**（本地化 **9184** 键三语齐全；What's New **44** 条最新 **0.9.38**；conventions/routes/capture-actions/targeted 等静态门全过）。
- **新定向 E2E**：见 §14.1（全部通过；影子/临时文件均只在封闭 `dataDir` 内，测试后清理）。
- **相关回归**（实际运行并记录）：`promotion-report-snapshot` 16/16、`promotion-metrics-provenance` 14/14、`promotion-readiness` 26/26；`download-tab-switch` 8/8、`download-recovery` 14/14、`download-resume` 8/8、`download-queue` 8/8；`skill-history` 通过、`skill-import-preflight` 17/17；`dpp-studio-receipt-history` 12/12；`resident-queue-control` 14/14、`resident-queue-takeover` 12/12、`resident` 13/13、`task-triggers` 31/31（另有 3 项因锁屏环境跳过，非产品失败）；`video-delivery-verify` 14/14、`video-channel-export` 17/17；`image-project-save` 16/16、`image-project-collect` 17/17；`office-source-conflict` 17/17、`pptx-image-crop` 18/18、`docx-revisions` 12/12、`pptx-comments` 14/14。
- **构建**：完整 Debug 构建通过（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Debug CODE_SIGNING_ALLOWED=NO build` → `BUILD SUCCEEDED`，日志无 Swift 编译警告）。本机 `xcode-select` 指向 CLT，且本地调试构建关闭签名以避免钥匙串授权弹窗；Release/签名/闸门未在实施阶段执行。

### 14.3 实施口径与偏差

- **A-09**：`tests/skill-history-e2e.py` 对目录技能的旧断言随整树版本语义更新（单文本 diff 断言改为树版本 + 文件变更断言）；旧 `.md` 历史仍可读可恢复，只写 `SKILL.md`。
- **O-11**：`PresentationViewerView.replaceImage` 按 D8 仍是输出新文件、不在本项强制范围；三个面板/查看器共用既有 `OfficeSourceConflictSheet` 与 `OfficeSourceSnapshot`，未新增重复冲突 UI；快照复用既有 `officeconflict`，未新造夹具。
- **实际检查数 vs 规划目标**：部分新 E2E 实际断言数低于 §10.1 规划预估（P-10 14、W-10 8、I-09 15、O-11 11），但覆盖矩阵要求的场景并通过；设计稿保留原预估、以本节实际数字为准。
- **过程修正**：`tests/run.sh` 在拆分提交时一度丢失可执行位，已在逐项提交重建时恢复为 `100755`；`AutomationServer.swift` 的 `/panel/snapshot` 快照名文档行在收口提交补齐；P-10 的 `Verify Pack…` 与 `Verify Pack` 本地化符号冲突改为 `Choose Pack Folder` 面板标题后消除。
- **未做/待用户「发」**：未推送 `feat/v0.9.38`、未合并 main、未跑 `release-gates.sh` / `release.sh`、未做真实 37→38 回放与 Apple 签名发布；保留候选与不做项见 §12.3，后续按需纳入。

---

## 15. 发版记录（2026-12-18）

- 用户明确说「发」。`feat/v0.9.38`（`b86c78a7`）已 ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.38` 回执提交 **`90e04344`**（测试提交 `b86c78a7`；`releaseBuild=passed` 增量 Release 构建通过、1 处（日志计 2 行）非阻塞警告 `DownloadVerificationService.swift:78` main actor 隔离 `chunkSize`；`smoke=passed` 48/48；harness/190/agentEval/perf skipped）。
- **37→38 签名过渡回放（发布前）**：真实 v0.9.37 自签 Release 资产解包后在封闭实例 + 假 feed 中运行，临时 Apple-signed v0.9.38 副本作新包，`POST /update/install` 成功替换并重启；**15/15** 通过，应用日志命中 `apple-team-transition`，安装包 `TeamIdentifier=F8JZTX6J52`，未触碰 `/Applications/Desire.app`。
- `scripts/release.sh 0.9.38`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）创建并推送 `release/v0.9.38`，冻结提交 **`ef6a0519`**（版本 0.9.38 / 构建 **679**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8617/0**、本地化 9184 键、What's New 44 条最新 0.9.38、`scripts/check-rust.sh`（fmt/clippy/test）全过、闸门回执/版本同步断言通过。
- `release-local.sh` 使用 Apple Development 身份（identity SHA-1 `5080CCBB…`，Team `F8JZTX6J52`）完成 arm64/x86_64 Release 构建、签名、打包、上传与回验：arm64 `Desire-v0.9.38-macos-arm64.zip` **74,839,688 B** SHA-256 `650e13c1734dc1758be08f836f136855f748a14004acc4588bf74311003347c2`；x86_64 `Desire-v0.9.38-macos-x86_64.zip` **78,522,556 B** SHA-256 `2546f149a9c2f95575b277b72351dd22adfa300111ec74a323c9ebe320236f3f`；`SHASUMS256.txt` **195 B** SHA-256 `e1149d109f2885f1854ef5d2093cf25db32272fa4b3da31f54f8cfabefc8cafc`；`rollout.json` **35 B** SHA-256 `d2cb785696ded0ebb4f0d407d3392aec4389df5ef58a2b21541a7ae3b18eb930`。远端 digest 与本地/本地校验三方一致；arm64/x86_64 解包版本/架构通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；两架构 `codesign --verify --deep --strict` 通过，证书 `Apple Development: WenQiang Zhao (FXD98A98Q5)` / Team `F8JZTX6J52`；两架构 Release 各有 1 处（日志 2 行）非阻塞警告：`DownloadVerificationService.swift:78` main actor 隔离 `chunkSize`，后续可清；差量包未构建（可选）。
- tag `v0.9.38` → `ef6a05199f5cda00a09c679ae540adcb69237cc8`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.38 ；`release/v0.9.38` 已 ff 合回 main 并推送（main = `ef6a0519`）；发版后回填本稿 §15、`ROADMAP.md`、`ROADMAP-BACKLOG.md`、`README.md`、`SIGNING.md` 与 `AGENT-HISTORY.md`。
- 清理测试痕迹：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/测试进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。
