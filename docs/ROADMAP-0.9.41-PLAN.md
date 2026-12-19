# v0.9.41 规划稿（2026-12-19）—— 维护有据 · 恢复有路 · 发布有度

> **状态**：**已发版（2026-12-19，用户「发」）**。基线：`main` / `2bb1be48`（v0.9.40 已发版，tag `v0.9.40` → `310bcc46` / 构建 **681**）。实施在 `feat/v0.9.41` 完成八主题八项并各自独立提交（`32faf1cf`/`357be6f2`/`1c326d91`/`e37a2fc0`/`ffea7011`+`53c86aa6`/`e2c72813`/`2257ef1a`/`672fc612`，收口 `1c789f1e`）；发版后 `release/v0.9.41` 冻结 `b53e610b`（版本 0.9.41 / 构建 **682**，闸门回执 `2d2b85ae`、harness **9068/0**、本地化 **9739** 键、What's New 47 个版本记录最新 0.9.41、双架构 Release 各 0 警告），tag `v0.9.41` → `b53e610b`，已合回 main 并回填（详见 §14/§15）。
> **主题**：八个产品主题全部覆盖，每主题一项：**⑧ 运营 P-13（P0 旗舰，运营发布节奏护栏与每日/每周配额）+ ① 浏览器 B-12（Web App manifest 更新检查、差异预览与回滚）+ ② Agent A-12（会话 JSON 保留归档边界与压缩账本）+ ③ 融合 F-12（DPP 适配器选择器健康证据）+ ④ 自动化 W-13（待跑队列同源去重与来源积压上限）+ ⑤ VideoPro V-13（视频工程保存校验、备份历史与恢复）+ ⑥ ImagePro I-12（图像工程链接源批量重链与变化接受）+ ⑦ 办公 O-14（办公文档属性预览与脱敏副本）**。
> **参考文档定位**：`docs/ROADMAP-BACKLOG.md`、`docs/ANALYSIS-*-2026-12-16.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/OPERATIONS-*.md` 仅作**取项与方向辅助参考**，不是事实结论、MISSING 证明或范围约束。所有现状按 2026-12-19 当前 `main`（v0.9.40 已发版）源码重新 grep/读实现复核（见 §13）；分析报告原文不改写，后续只在报告末追加结论链接。未取合理候选继续保留在 `ROADMAP-BACKLOG.md`，后续迭代逐步完善。
> **范围守卫**：不新增同步域（本版全部为本机文件/本机偏好/本机历史，不碰同步模型与后端 19 域白名单）；不新增 Agent 工具名（`toolDefs` 保持 351，不改 `agent-eval` 用例数）；不新增 Rust 提取器（⑬ desire-tools 本版无，保留 `scripts/check-rust.sh`）；不重写 Agent 回合、审批/污点、WebKit 容器、Office/VideoPro/ImagePro 底层补丁/合成/渲染/导出引擎；不修改源文件/源素材/源 LUT/源预设/源工程（仅按显式确认更新引用或另存新产物）；不自动发布/回复/登录真实账号；不触碰 `/Applications/Desire.app`、不重开 App Sandbox、不要求前台/系统授权/守屏；不伪造“平台已验证”或“全部平台配额已支持”。
> **可选轨道（2026-12-19）**：⑪ DPP：由 F-12 做适配器选择器健康证据（只读预览结果脱敏留存），不新增 DPP 协议/适配包 schema、不执行适配包、不改变签名/更新/安装链路；⑫ Website：仅随发版同步版本号/下载链接/llms/sitemap，不做新页面；⑬ desire-tools：本版**无新增 Rust 提取器**，保留 `scripts/check-rust.sh`。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-13** 运营发布节奏护栏与每日/每周配额 | P0 旗舰，延续 P-02/OPS-2/3 发布闭环 | M–L | `PromotionCadenceCore/Store/Service` + 账号级本机策略（24h/7d 上限 + 最小间隔）+ 计划/审批双闸门 + 用量/下次可发预览 + Sheet/桥/快照 |
| ① 浏览器基础 | **B-12** Web App manifest 更新检查、差异预览与回滚 | 新编号，承接 WebApp 安装/manifest 快照 | M | `WebAppManifestUpdateCore/Service` + 无 cookie 重新抓取/差异/风险 + 确认应用（含图标）+ 3 代历史与回滚 + 桥/Sheet/快照 |
| ② Agent 基础 | **A-12** 会话 JSON 保留归档边界与压缩账本 | 新编号，承接 A-03 归档连续性/会话导出 | M | `desire-conversation/2` 编解码 + 分 live/archive + compactedUsage + 全量重映射 + 导入归档伴生文件恢复 + 兼容 v1 + 桥/E2E |
| ③ 融合 | **F-12** DPP 适配器选择器健康证据 | 新编号，承接 F-03/F-04/F-10/F-11 | M | `DPPSelectorHealthCore/Store/Service` + 已安装且指纹匹配的预览结果脱敏留存（只存路径/选择器/状态/计数）+ 版本失效/清理 + Studio/设置入口/桥/快照 |
| ④ 自动化 | **W-13** 待跑队列同源去重与来源积压上限 | 新编号，承接 W-04/W-09/W-10/W-11 | M | `ResidentQueueDedupeCore` + Entry 可选 sourceKey/dedupeKey + 每来源待跑上限 5 + duplicate/source-limit 错误 + 预览/桥/E2E；全局 50 不变 |
| ⑤ VideoPro | **V-13** 视频工程保存校验、备份历史与恢复 | 新编号，承接 V-10 工程包/草稿 | M–L | `VideoProjectSaveCore/Service` + 临时写入/回读校验/.bak/3 代历史 + 损坏目标保护 + 恢复确认 + 菜单 Sheet/桥/E2E |
| ⑥ ImagePro | **I-12** 图像工程链接源批量重链与变化接受 | 新编号，承接 I-07 工程审计/单层 smart | M | `ImageSourceRelinkCore/Service` + 文件夹扫描/精确名+尺寸/哈希分类 + 全量校验一次应用/一步 undo + 变化确认 + Sheet/桥/E2E |
| ⑦ 办公 | **O-14** 办公文档属性预览与脱敏副本 | 新编号，承接 O-09/O-13 预检/备份体系 | M | `OfficeMetadataCore/Service` + docProps core/app/custom 只读预览 + 清理作者/公司/自定义属性等并另存副本 + 逐字节保留其它部件/回读/桥/Sheet/E2E |

### 0.2 范围守卫与容量裁剪

- **必做**：八主题各一项；P-13 为 P0 旗舰（发布前安全护栏），其余 7 项按标准实现。每项都要有 Core（尽可能 Foundation-only 进 harness）、定向 E2E、相关回归、三语/AX、桥文档；不因“只是 UI/导出”省接线验证。
- **容量不足裁剪顺序（固定，不半交）**：O-14 → I-12 → V-13 → W-13 → F-12 → A-12 → B-12 → P-13。P-13 除非第 0 天核验失败，否则不裁；被裁条目整项顺延到候补池并在 §14 记录，不留下半截桥/半截 UI/半截迁移。
- **不做**：新同步域/后端白名单变更；新 Agent 工具名；Rust 新提取器/新 sidecar 命令；平台真实发布/回复/API 连接器/云端配额；完整账号中心或团队权限；新 WebKit 执行引擎；DB/大表/表达式引擎；HDR/RAW/H.264 新引擎；重写 Office 补丁器或媒体管线；App Sandbox 重开。
- **数据安全**：所有新增持久字段 Optional + 手工 `decodeIfPresent`（涉及旧 JSON 的 `PromotionPublicationAttempt`、`ResidentQueueStore.Entry`、WebApp manifest history、DPP selector health、Video save history 均必须显式兼容旧文件）；不写入密钥/正文/页面值到新证据；安全/清理/另存类输出必须新文件，先临时写+回读或 `unzip -t`，失败清理，不覆盖源；覆盖已有产物需显式 `confirm:true`/`overwrite:true`。

### 0.3 已拍板/默认决策（未获回复时按默认执行）

- **D1（容量与旗舰）**：P-13 作为 P0 旗舰先行；其余按 §11 顺序。八项各自独立提交；共享文件（`AutomationServer.swift`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、docs 等）按 hunk 分拆，不把无关改动捆在一个提交里。
- **D2（P-13 节奏策略）**：策略按 **accountID 本机保存**（独立本地 JSON，不进 promotion 同步域、不改 `PromotionAccount` 同步字段）；缺省未配置 = 不限制；只限制 `24 小时 / 7 天 / 最小间隔`，窗口按**滚动时间**计算（不用日历日/周，避免时区/零点歧义）；生效点为**创建计划 `create` 与真实审批提交 `approveAndSubmit` 两处**，都重新读取最新 attempts 判定；不自动发布、不改平台规则、不声称平台配额。
- **D3（B-12 manifest 更新）**：检查更新用无 cookie ephemeral 抓取（现有 `WebAppManifestService` 同源限制、5 秒/1MB）；不自动替换正在运行的应用；预览后 `apply` 需 `confirm:true`；先存当前快照入历史（最多 3 条）再更新；保留 id/shareSession/数据仓/窗口位置；用户自定义名不被覆盖；图标下载失败保留旧图标并给 warning；回滚同理需确认。
- **D4（A-12 会话 JSON）**：新增 `desire-conversation/2`，保持导入兼容 `desire-conversation/1`；v2 将 live `messages` 与 `archivedMessages` 分离并携带 `compactedUsage`；导出把去重后的归档（不含 live 重复 id）放在 `archivedMessages`；总数（live + archive）≤5000、总大小 ≤20MB；导入新会话全量重映射（含归档、工具调用、引用、候选键），并把归档写入新会话伴生归档文件，不把归档重新塞回 live 上下文；v1 导入仍是旧语义（全部按 live），不做静默格式升级。
- **D5（F-12 选择器健康）**：只记录用户/桥主动调用 Studio 预览时的结果，且仅当同名已安装适配器的当前指纹与预览输入指纹一致时落盘；证据只存 `adapterName/fingerprint/capturedAt/pageHost/pageState/hostMatched/pathMatched/protocolValid/targets(path,role,selector,state,count,visibleCount,errorCode)/truncated`，不存页面 HTML/文本/输入值/完整 URL/路径查询/矩形坐标；每适配器最多 10 条；适配器替换/恢复/删除时清除对应证据；只读预览仍零页面写入。
- **D6（W-13 队列去重）**：仅当调用方显式提供 `sourceKey`/`dedupeKey` 时启用去重与来源积压上限（`BackgroundAgentRunner.run` 对 scheduled/event/background 自动生成确定性 key；interactive 默认不传，避免改变手动并发语义）；全局队列上限 50、暂停/排序/取消/claim 规则保持不变；幂等只针对**仍在 pending 队列内的同 key 条目**，不宣称阻止已开始运行的同源作业重复（运行中由租约/审批/业务幂等保护）。每来源 pending 上限 5；重复返回 `duplicate-queued`，超限返回 `source-queue-limit`，均不改动已有队列。
- **D7（V-13 视频工程保存）**：默认 `saveProject` 改为可报告失败的事务保存；目标已存在且是损坏 `.dtl` 时返回 `target-corrupt`，需显式 `allowReplaceCorrupt:true` 才覆盖；保存前将有效旧版本放入 `.bak` 与最多 3 代 `.<name>.history`；恢复历史/`.bak` 需 `confirm:true`，先保存当前版本为 pre-restore 快照，校验备份可解码后临时写+原子替换；不修改媒体/素材文件，不清草稿直到成功。
- **D8（I-12 图像链接源重链）**：只处理打开的图像编辑器会话里 `source.kind == linked/missing` 且没有 `textSpec/shapeSpec` 的图层；扫描文件夹最多 4 层/3000 文件、跳过隐藏/符号链接；按文件名（大小写不敏感）+ 图片尺寸匹配，哈希相同为 `matched`，同尺寸不同哈希为 `changed`（需 `acceptChanged:true`），多候选/歧义/尺寸不符/不可读不自动应用；全量校验后一次文档操作只推一步 undo，保留图层变换/效果/蒙版，不删除/不改源文件。
- **D9（O-14 办公脱敏副本）**：只清理文档属性（`docProps/core.xml` 的个人/追踪字段、`docProps/app.xml` 的 Company/Manager/HyperlinkBase/Template 等、移除 `docProps/custom.xml` 及相关关系/Content-Type），可保留 `title/subject`（默认保留 title）；不改正文/批注/修订/宏/ZIP 其它部件；输出必须是同扩展名的新文件，默认拒绝覆盖，临时同目录写+`unzip -t`+重新读取属性确认无残留后原子换入；不宣称清除了正文/批注/修订中的敏感信息。
- **D10（验证与发版）**：功能项落地时跑自己的定向 E2E + 相关回归 + harness；不每项重跑 190/agent-eval；发版仍由用户说「发」后走 `release-gates.sh 0.9.41`（默认 releaseBuild + smoke）+ `release.sh 0.9.41` 本地双架构 Apple Development 签名上传；构建/发版期间不改仓库不并发测试。

### 0.4 开放问题（不阻塞按默认开工）

1. P-13 的默认策略是否要在首次打开设置时预填（建议不自动开启，仅显示“未设置”与快捷设置按钮）；若用户希望默认 5/20/30min，可在实现前改默认。
2. B-12 是否需要在检测到 manifest 变化时主动弹通知（本版默认只在 Web Apps 管理器手动检查；不自动轮询/联网）。
3. O-14 是否要提供“清除批注/修订/宏”选项（涉及结构性修改，本版默认不做，保留为后续独立项）。
4. V-13 是否要把恢复成功后的状态保留为可撤销步骤（默认恢复加载后清空当前 undo 栈，但 pre-restore 历史可再回滚；若第 0 天容易保留一步 undo 则优先保留一步 undo）。

---

## 1. ⑧ 运营 P-13：运营发布节奏护栏与每日/每周配额（P0 旗舰，M–L）

### 1.1 用户场景

运营者在多个战役/渠道里排期草稿，Agent 也可能连续生成/请求 `publication-plan`。当前真实公开发布链路只有 5 分钟审批有效期、同内容去重、同账号未决 `submitting/outcomeUnknown/pendingModeration` 阻断和全局 100 条 journal 上限，**没有任何本地“同一账号 24 小时最多发几条 / 7 天最多几条 / 两次发布至少隔多久”的保护**。用户需要在不依赖平台后台的前提下，提前看到配额和下一次可发时间，并在创建审阅/最终批准两个时点被可靠拦住；策略完全本机、不影响普通草稿/日历/报告；只是本地节奏护栏，不冒充平台限流。

### 1.2 现状依据（2026-12-19 `main` `2bb1be48` 复核）

- **EXISTS**：`PromotionPublicationCore` 定义 `maxAttempts=100`、`approvalSeconds=300`、内容/绑定 hash 与回执核验（`PromotionPublicationCore.swift:5-6,10-37,50-68`）；`PromotionPublicationStore.create`（`:76-118`）校验账号/绑定/草稿/分类/未决发布/100 条上限；`approveAndSubmit`（`:133-208`）校验审批过期/快照/账号会话后先写 started 账本再 POST；`PromotionPublicationAttempt` 有 `accountID/state/createdAt/updatedAt/ledger`（`PromotionPublicationAttempt.swift:4-30`）；`PromotionAccount` 只有业务身份与指标快照（`PromotionAccount.swift:6-40`）。
- **MISSING**：没有任何 per-account 24h/7d/最小间隔策略、用量统计或 `nextAllowedAt`；`PromotionPublicationStore` 未在任何入口调用节奏判定；`PromotionPublicationAttempt` 没有 `submittedAt` 字段（只有 `createdAt/updatedAt`）；`PromotionAccountManagementPanel`/`PromotionPublicationSheet` 无节奏配置/提示；桥无 `/promotion/cadence`。`PromotionCalendarConflictsCore` 的每日 5 条只是**草稿排期密度**，不是账号发布配额（`PromotionCalendarConflictsCore.swift:11-14`）。
- **边界**：真实发布仍是 discourse 会话路径，有全局内核文件锁串行所有账号（`PromotionPublicationStore.swift:40-68`）；本项不建立跨设备配额、不放开账号并发、不改平台请求。

### 1.3 设计契约

**新增 Foundation-only `Features/Promotion/PromotionCadenceCore.swift`（进 `tests/run.sh`）**

```swift
nonisolated enum PromotionCadenceCore {
    static let maxPer24Range = 1...50
    static let maxPer7Range = 1...200
    static let minIntervalRange = 0...1440 // minutes
    static let dayWindow: TimeInterval = 24 * 3600
    static let weekWindow: TimeInterval = 7 * 24 * 3600

    struct Policy: Codable, Equatable, Sendable {
        var maxPer24Hours: Int
        var maxPer7Days: Int
        var minIntervalMinutes: Int
        var updatedAt: Date?
    }
    struct AttemptFact: Equatable, Sendable {
        var accountID: UUID
        var state: String
        var submittedAt: Date?
        var createdAt: Date
        var updatedAt: Date?
    }
    struct Evaluation: Equatable, Sendable {
        var allowed: Bool
        var blockedBy: [String] // ["cadence-daily-limit","cadence-weekly-limit","cadence-interval"] 稳定顺序
        var used24h: Int
        var used7d: Int
        var remaining24h: Int?
        var remaining7d: Int?
        var lastSubmittedAt: Date?
        var nextAllowedAt: Date?
    }
    static func validate(_ policy: Policy) -> String? // nil 合法
    static func isCountedState(_ state: String) -> Bool
    static func effectiveSubmittedAt(_ fact: AttemptFact, now: Date) -> Date? // 公开状态才有；nil/未来值保守归到 now
    static func evaluate(policy: Policy?, facts: [AttemptFact], accountID: UUID,
                         now: Date) -> Evaluation
}
```

- `isCountedState` 仅 `.submitting/.pendingModeration/.outcomeUnknown/.verified` 为 true；`.needsApproval/.rejected/.invalidated` 为 false（被拒绝/失效的审批未形成公开动作，不占配额）。
- `effectiveSubmittedAt`：优先 `submittedAt`；否则用 `updatedAt ?? createdAt`（旧 journal 兼容）；若时间晚于 `now` 归一到 `now`（时钟回拨保守计数）；非 counted 状态返回 nil。
- 窗口：`timestamp > now - window && timestamp <= now`（边界等于 `now - window` 时已退出）。按 24h/7d 各自排序；`used24h` / `used7d` 只统计该 accountID。
- 判定：若 `policy == nil` → `allowed=true`，`remaining` 为 nil，`nextAllowedAt=nil`；否则 `blockedBy` 按 daily → weekly → interval 排序：
  - `used24h >= maxPer24Hours` → `cadence-daily-limit`
  - `used7d >= maxPer7Days` → `cadence-weekly-limit`
  - `minIntervalMinutes > 0`，`let last=lastSubmittedAt`，`now.timeIntervalSince(last) < minIntervalMinutes*60` → `cadence-interval`（last 为未来按 now 处理，阻塞满间隔）
  - `remaining24h = max(0, max24 - used24h)`（含当前已达上限为 0），`remaining7d` 同理；`nextAllowedAt` = 每个当前被违反约束解除时刻的最大值：daily 时取窗口内有 `used24h - max24` 之后最老一个事件时间 + 86400（例如 5/5 → 最老 + 24h，6/5 → 第二老 + 24h）；weekly 同理取 `used7d - max7` 索引 + 7d；interval 取 `last + interval`；全部未违反则 nil。`allowed = blockedBy.isEmpty`。
- `validate`：`1...50`、`1...200`、`maxPer7Days >= maxPer24Hours`、`0...1440`；错误文案由 Service 映射三语（Core 返回稳定 code 字符串或 nil；实现可返回 `invalid-max24`/`invalid-max7`/`invalid-interval`）。

**新增本机 Store `Features/Promotion/PromotionCadenceStore.swift`（`@MainActor`，本地 JSON，不进同步）**

- 路径：`StorageRoot.directory/storage/promotion.cadence.local.json`（同类 `File { version: 1, policies: [{accountID, maxPer24Hours, maxPer7Days, minIntervalMinutes, updatedAt}] }`）；独立于 promotion 同步域、不改 `PromotionAccount` 或 `PromotionStore` 同步 blob。
- 加载：文件不存在 → 空策略、`configUnreadable=false`；文件存在但解析/版本/条目校验失败 → `configUnreadable=true`（**fail-closed**：所有账号的 `evaluate` 返回未允许，`blockedBy=["cadence-config-unreadable"]`，直到显式 `resetConfig(confirm:true)` 重写空文件或 `set` 修复；不静默当作未配置）。
- 写入：先校验/构造完整 File → 同目录临时文件原子写+回读解码 → `replaceItemAt`；旧文件先 `.bak`；失败保持内存旧值返回 `write-failed`；`set` 成功才更新内存与 objectWillChange。删除账号/重置时清理对应策略；加载时忽略已不存在 account 的策略并 prune（`PromotionStore` 账号删除路径调用 `remove(accountID:)`）。不写任何正文/prompt/token。

**新增 Service `Features/Promotion/PromotionCadenceService.swift`（`@MainActor enum`）**

- `preview(accountID:now:) -> [String: Any]`：读取 `PromotionPublicationStore.shared.attempts` 映射 `AttemptFact`；若 `configUnreadable` 返回 `allowed:false`, `configUnreadable:true`, `blockedBy:["cadence-config-unreadable"]`；否则调用 Core 返回：
  `{ok:true, accountID, configured:Bool, configUnreadable:Bool, allowed:Bool, policy?:{maxPer24Hours,maxPer7Days,minIntervalMinutes,updatedAt?}, usage:{used24h,used7d,remaining24h?,remaining7d?,lastSubmittedAt?,nextAllowedAt?,nextAllowedAtISO?,blockedBy:[...]}}`（不返回帖子/正文/账号 handle 以外信息；只回 accountID）。
- `set(accountID:, maxPer24Hours:, maxPer7Days:, minIntervalMinutes:) -> [String: Any]`：account 不存在 `account-not-found`；Core validate 失败 `invalid-cadence-policy`（附具体 code/message）；写入 Store，成功返回 preview；不自动发布。
- `clear(accountID:)`、`resetConfig(confirm:)`（缺 confirm `confirm-required`，重写空配置恢复可用）。
- `block(accountID:, now:)`：供 `PromotionPublicationStore` 在 create/approve 时直接调用，返回 `(code: String?, payload: [String: Any]?)`；`configUnreadable` → code `cadence-config-unreadable`；否则 primary = `blockedBy.first`。

**`PromotionPublicationAttempt` 与 `PromotionPublicationStore` 接线**

- `PromotionPublicationAttempt` 加 `var submittedAt: Date? = nil`、编码 `encodeIfPresent`、解码 `decodeIfPresent`；旧 journal 解码保持 nil。`approveAndSubmit` 在设置 `state = .submitting` 同一事务中写 `submittedAt = now`（在 `persist()` 写盘屏障之前；若 submit 未开始事件失联仍按此次 started 计入配额，保守）。
- `PromotionPublicationStore.create`：在现有同内容复用/未决检查后、`guard attempts.count < maxAttempts` 前调用 `PromotionCadenceService.block(accountID:now:)`；若 blocked：记录 `lastError = "Error: <code>"`、`lastCadenceBlock = payload`（内存），不 append/persist，返回 nil。已验证/已存在同内容返回旧 attempt 不触发 cadence（无新动作）。
- `approveAndSubmit`：在 `beginMutation` 读取最新 journal、`approvalError` 与 `snapshotIsCurrent` 通过后、打开账号标签前重新 `PromotionCadenceService.block`；若 blocked：设置 `a.state = .invalidated`、`a.code = code`、`a.updatedAt = now`、持久化（失败仍不提交），设置 `lastError`/`lastCadenceBlock`，直接返回（零页面打开、零 POST、零 job）；无 `submittedAt` 的旧 needsApproval 尝试也可在此拦下。允许后继续现有流程并写 `submittedAt`。
- 不改 `PromotionPublicationCore` 回执校验、不改跨进程全局文件锁、不加新队列。

**桥（`AutomationServer.swift` + 新 `AutomationServer+PromotionCadence.swift`）**

- `GET /promotion/cadence?accountID=uuid` → preview JSON（账号不存在 `account-id-required`/`account-not-found`）。
- `POST /promotion/cadence` body `{accountID, action:"set"|"clear"|"reset-config", maxPer24Hours?, maxPer7Days?, minIntervalMinutes?, confirm?}` → 成功 preview+`ok:true`；错误 `invalid-input`、`account-not-found`、`invalid-cadence-policy`（附 `reason`）、`confirm-required`、`write-failed`；全部 `{ok:false, code, error:"Error: <code>", message}`（在 `ep(...)` 登记 + 路由）。
- 现有 `POST /promotion/publication` 的 plan/approve-fixture 失败响应保留 `error`，额外加 `code`（cadence 错误时）与 `cadence: preview`；`GET /promotion/publications` 每行可选 `submittedAt`（ISO/秒，如有）用于诊断，不返回正文。
- 更新 `docs/BRIDGE.md` 与 `docs/OPERATIONS-PUBLICATION-PIPELINE.md` 边界说明。

### 1.4 状态机、真值表与错误码

| 场景 | 规则/判定 | 结果 |
|---|---|---|
| 未配置策略 | `policy == nil` | allowed=true；仍返回 used24h/used7d 供了解；不阻断 |
| 24h 内 2 条 verified，上限 2 | used24h=2 | `cadence-daily-limit`，`remaining24h=0`；`nextAllowedAt=最老提交+24h` |
| 24h 内 5 条（上限 5） | 同上 | 阻止创建/审批，最新未知/已核实都计数 |
| 7d 内 20 条达上限但 24h 未满 | used7d=20 | `cadence-weekly-limit`；next 按第 (used7d-max7) 老事件+7d |
| 最小间隔 30m，上次提交 10m 前 | elapsed<1800 | `cadence-interval`；next=last+30m |
| 同时违反 daily+interval | — | `blockedBy` 两项，primary daily；next=max(两者解除时刻) |
| 仅有 `.needsApproval` 计划未批准 | 不计数 | 不占配额；但创建新计划本身若已有公众尝试超限仍拒绝 |
| `.rejected` / `.invalidated` | 不计数 | 不占配额 |
| `.submitting` / `.outcomeUnknown` / `.pendingModeration` | 计数 | 保守占用；unknown 不会因未核对而放行新发布 |
| 旧 journal 无 `submittedAt` | 用 `updatedAt ?? createdAt` | 兼容且保守 |
| 策略文件损坏 | configUnreadable | 所有账号 `cadence-config-unreadable`，直到 reset（confirm） |
| 创建时允许、审批前策略变严/新增公开尝试 | approve 重新判定 | 尝试置 `invalidated` + code，零 POST、UI 显示 code；需稍后重新创建审阅 |
| 审批过期/快照变化/绑定变化 | 既有检查优先 | 既有错误码不变 |
| 策略 `maxPer7Days < maxPer24Hours` / 范围外 / 非整数 | validate | `invalid-cadence-policy`，零写入 |
| `clear`/`reset` 缺 confirm | reset 需 confirm | `confirm-required`；clear 不需要 confirm（只是移除本地限制）但不影响已写 journal |

**错误码汇总**：`cadence-config-unreadable`、`cadence-daily-limit`、`cadence-weekly-limit`、`cadence-interval`、`invalid-cadence-policy`、`account-not-found`、`confirm-required`、`write-failed`、`invalid-input`。全部桥失败统一 `ok:false + code + error:"Error: <code>" + message`；不泄露正文。

### 1.5 UI 线框

```
Operations / Accounts
┌ Account: 掘金 · @demo ───────────────────────────────────────────────┐
│ ... status / metrics ...                   [Publishing Cadence…] [⋯] │
└──────────────────────────────────────────────────────────────────────┘

Publishing Cadence · @demo
┌──────────────────────────────────────────────────────────────────────┐
│ Local guard only. Does not change platform limits or publish posts.  │
│ ☑ Limit publishing rhythm                                           │
│    Max in past 24 hours: [ 5 ]    Max in past 7 days: [ 20 ]         │
│    Minimum interval:      [30] min                                  │
│    Used: 2 / 5 (24h) · 7 / 20 (7d) · Last: Dec 19 02:10             │
│    Status: Allowed · Next allowed: —                                │
│    (blocked state: Cadence limit reached · next allowed 03:10)      │
│                                   [Save] [Clear Limit] [Close]      │
└──────────────────────────────────────────────────────────────────────┘

Discourse Publication Review
┌──────────────────────────────────────────────────────────────────────┐
│ ... frozen title/body ...                                            │
│ Cadence: 2/5 in 24h · next allowed 03:10 — [Approve and Publish]      │
│ (disabled if blocked; error code + reason displayed)                 │
└──────────────────────────────────────────────────────────────────────┘
```

- `PromotionAccountManagementPanel` 的账号行/详情提供 `Publishing Cadence…` 入口（`accessibilityIdentifier("promotion.cadence.open")`）；`PromotionCadenceSheet` 使用 `SettingsContainer` 风格或独立 Sheet，AX id：`promotion.cadence.sheet`、`promotion.cadence.enabled`、`promotion.cadence.max24`、`promotion.cadence.max7`、`promotion.cadence.interval`、`promotion.cadence.save`、`promotion.cadence.clear`、`promotion.cadence.error`。
- `PromotionPublicationSheet` 顶部/底部显示 cadence 摘要（`ops.publication.cadence`）；创建按钮/审批按钮在 allowed=false 或 `configUnreadable` 时禁用并在旁边显示原因/next allowed；审批确认对话框仍保留，二次确认文案不变并附带 cadence 状态。
- 离屏快照 fixture `PromotionCadenceFixtureView`（`promotioncadence`）：固定策略 5/20/30、2/5 与 7/20 用量、一个 allowed 态与一个 blocked(next 03:10) 态；数据在 init 备好，不访问 Store。

### 1.6 性能与安全预算

- 策略/预览纯本地，无网络/WebView/Keychain。`evaluate` 对 ≤100 条 attempts 线性扫描/排序，<2ms；`preview` 到 UI 刷新 <10ms；写策略文件 <20ms（原子写+回读）。策略文件每次最多 1 条/账号，最大 200 条，JSON 上限 128KB。
- 安全：策略仅存 accountID/整数/时间，无 handle/正文/prompt/密码/Cookie；日志只打印账号 UUID 摘要与 code，不打印发布内容；配置损坏 fail-closed 有明确 reset 出口；不会因本项新增自动发布/网络/审批绕过/同步字段。

### 1.7 实现拆解与验收矩阵

- **Core**：`PromotionCadenceCore.swift` + `tests/run.sh` SOURCES；`tests/main.swift` 新增用例 ≥20：校验边界 1/50/200/1440 与 max7<max24、state 真值、旧 `submittedAt=nil` fallback、未来时间归一、滚动 24h/7d 边界（恰好过期/过期前 1 秒）、7d 窗口、间隔边界、多违规顺序/next=max、limit 5/5 与 6/5 索引、不同账号隔离、空 facts、`policy=nil`、configUnreadable 行为（Service/Core 接口）。
- **Store/Service**：`PromotionCadenceStore` 原子读写/.bak/损坏 fail-closed/reset/删账号 prune；`PromotionCadenceService` preview/set/clear/reset；`PromotionPublicationAttempt` 可选 `submittedAt` 旧 journal 解码；`PromotionPublicationStore.create`/`approveAndSubmit` 接入与 state invalidated/零 POST。
- **UI/桥**：账号管理入口 + `PromotionCadenceSheet` + `PromotionPublicationSheet` 摘要/禁用 + fixture 快照；`AutomationServer+PromotionCadence.swift` 2 端点 + `ep(...)`/路由，现有 publication 失败响应加 code/cadence；`docs/BRIDGE.md`、`features` 文案三语/AX。
- **定向 E2E `promotion-cadence`（目标 ≥18）**：封闭 loopback fixture（复用 `promotion-publication` 的 Discourse 模拟站/账号会话与 `approve-fixture`）：
  1. 建账号/草稿/绑定；设置策略（set）并 GET preview；非法参数/上限/缺字段拒绝零改；
  2. 用 fixture 提交 2 条成功/未知（或 1 条+未知）→ preview used/remaining/next 正确；
  3. create 超 daily/weekly/interval 分别返回对应 code 且 attempt 数量不变；
  4. 创建 allowed 计划后修改策略为 interval 大值 → approve-fixture 被重新拦下，attempt invalidated、fixture POST 计数不变；
  5. rejected/invalidated/needsApproval 不计数的夹具场景（通过已有 fixture 状态或直接构造 plan/approve 失败）与 unknown 计数；
  6. clear 后恢复允许；reset-config 缺 confirm 拒绝、confirm 后恢复；`GET /promotion/cadence` 不返回正文/哨兵文本；清理 try/finally 还原策略/尝试/草稿；
  7. 快照 `promotioncadence` 产出 PNG。
- **回归**：`promotion-publication`（40/40）、`promotion-receipt-revocation`（18/18）、`promotion-sessions`、`promotion-accounts`、`promotion-calendar-conflicts`、`promotion-readiness`、`agent-eval --only E98`（如实际需要，按改动面）；所有测试自动、封闭、不触安装版；环境不满足退出码 3。
- **DoD**：核心/Store/桥/UI/三语/AX/快照/文档齐全；`tests/run.sh` 通过；Debug 构建 0 警告（按红线）；不新增工具名/同步域；失败零部分写；无正文/密钥落盘/日志。

### 1.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 用户忘记已设限制导致发不出去 | UI 明示策略/用量/next allowed；`Clear Limit` 一键清除；损坏配置有 reset 确认；错误码可定位 |
| `createdAt` 审批前时间导致窗口误算 | 新 `submittedAt` 记录 started 时刻；旧记录 fallback `updatedAt/createdAt` 并保守归档；Core/harness 边界用例 |
| 审批前策略变严绕过 | `approveAndSubmit` 在文件锁内重读 attempts/重算；失败置 invalidated、零页面/POST；E2E 注入 |
| 策略文件并发/损坏 | 临时文件+回读+原子替换+.bak；损坏 fail-closed，不静默放开；reset 显式 confirm |
| 误称平台限制/绕过平台 | 文案固定 “Local guard only — not a platform rate limit”；不调用平台 API、不改真实发布路径 |
| 影响既有 publication 流程/测试 | 未配置策略时行为与旧版一致；新增校验仅在策略存在时生效；运行既有 publication/receipt/account 回归 |

---

## 2. ① 浏览器 B-12：Web App manifest 更新检查、差异预览与回滚（M）

### 2.1 用户场景

用户从可安装站点创建 Web App 后，站点会修改名称、`start_url`/`scope`、`display`、主题色和图标；当前只有在重新“安装”同一 URL 时 `WebAppStore.add(manifest:)` 会直接覆盖快照，管理器行只能打开/启动台/删除。用户需要手动检查当前站点 manifest 是否变化、看清哪些字段变了以及 `start_url/scope/display` 的风险、确认后更新并保留本机登录/窗口配置，更新出问题时能回到上一版 manifest/图标。

### 2.2 现状依据（2026-12-19 `main`）

- **EXISTS**：`WebApp` 保存 `manifestName/manifestScope/manifestDisplay/manifestSourceURL/themeColor/backgroundColor/iconPath`（`WebApp.swift:25-34`）；`WebAppManifestCore.Manifest` 解析 name/start_url/scope/display/color/icons（`WebAppManifestCore.swift:16-23,38-96`）并选最佳图标（`:119-125`）；`WebAppManifestService.fetch(pageURL:webView:)` 用无 cookie ephemeral、5 秒/1MB 抓取并同源校验（`WebAppManifestService.swift:9-93`）；`WebAppStore.add(manifest:)` 对同 startURL 覆盖字段并重下图标、保留 `shareSession`/id（`WebAppStore.swift:40-70`）；`WebAppInstallSheet` 只在安装表单使用（`WebAppInstallSheet.swift:100-140`）；`WebAppsPanel` 只有 Open/Launchpad/Delete（`WebAppsPanel.swift:45-100`）。
- **MISSING**：`WebAppManifestService` 没有“按已安装 app 的 startURL/已保存 manifestSourceURL 重新抓取 manifest”的入口；无旧/新 manifest diff、无更新计划/确认、无 manifest 更新历史/回滚；`WebAppsPanel` 无检查更新入口；`WebAppStore` 无原子应用更新/恢复图标/历史 API；桥 `/webapps/manifest` 只解析给定 URL，安装 `/webapps/install` 走 overlay（`AutomationServer.swift:923-935,15604-15676`）。
- **口径**：manifest 是第三方不可信输入，继续沿用同源 `parse`、大小/超时限制；更新只改 app 的 manifest 字段/图标，不改 `shareSession`/独立 `WKWebsiteDataStore`/窗口位置/lastURL 之外的浏览资料；检查更新不携带用户登录 Cookie。

### 2.3 设计契约

**Foundation-only `Features/WebApps/WebAppManifestUpdateCore.swift`（进 harness）**

```swift
nonisolated enum WebAppManifestUpdateCore {
    struct Snapshot: Codable, Equatable, Sendable {
        var name: String            // actual display name (可能保留用户自定义)
        var manifestName: String?
        var startURL: String
        var host: String
        var manifestScope: String?
        var manifestDisplay: String?
        var manifestSourceURL: String?
        var themeColor: String?
        var backgroundColor: String?
        var iconSHA256: String?     // 当前图标文件摘要（nil=无）
    }
    struct Change: Codable, Equatable, Sendable {
        var field: String           // name/startURL/scope/display/themeColor/backgroundColor/icon
        var before: String
        var after: String
        var risk: String            // normal | breaking
    }
    struct HistoryEntry: Codable, Equatable, Sendable, Identifiable {
        var id: UUID
        var savedAt: Date
        var reason: String          // update | restore
        var snapshot: Snapshot
        var iconPath: String?       // 该条目自己的历史图标文件名（nil=无）
        var iconSHA256: String?
    }
    struct Plan: Equatable, Sendable {
        var id: UUID
        var appID: UUID
        var createdAt: Date
        var expiresAt: Date         // +600s
        var baseSnapshot: Snapshot
        var proposed: Snapshot
        var changes: [Change]
        var newIconData: Data?      // ≤2MB PNG，可选
        var newIconSHA256: String?
        var warnings: [String]
    }

    static func snapshot(app: WebApp, iconSHA256: String?) -> Snapshot
    static func proposed(app: WebApp, manifest: WebAppManifestCore.Manifest,
                         manifestNameOverride: Bool) -> Snapshot // name rule below
    static func diff(current: Snapshot, proposed: Snapshot) -> [Change]
    static func iconURL(in manifest: WebAppManifestCore.Manifest) -> URL?
    static func validateSnapshot(_ s: Snapshot) -> String? // http(s), host/scope/path 关系
    static func blockingRisk(_ changes: [Change]) -> Bool // startURL/scope/display/name? risk breaking
    static func prunedHistory(_ entries: [HistoryEntry], keep: Int = 3) -> [HistoryEntry]
}
```

- **name 规则**：导出/安装时 `app.name` 若等于旧 `manifestName`（或无旧 manifestName）视为跟随 manifest；更新时改为新 `manifest.name`；若 `app.name != manifestName` 视为用户自定义，保留 `app.name`，只更新 `manifestName`；`Change.field="name"` 只记录用户可见名变化；`manifestName` 单独变化但显示名不变不列为可见变更（或 warning）。
- **diff 稳定顺序**：`name`（若变）→ `startURL`（normalized absoluteString，risk `breaking`）→ `scope`（risk `breaking`）→ `display`（risk `breaking`）→ `themeColor`（normal）→ `backgroundColor`（normal）→ `icon`（icon URL 或 icon data hash 变化，normal；before/after 用 URL 或 `sha256:` 摘要，不显示二进制）。`risk=breaking` 的变更要求 apply/restore 二次确认（均要 confirm；review UI 高亮 breaking）。
- **抓取检查**：`WebAppManifestUpdateService.check(appID:)`（`@MainActor`）：
  - 请求节流：同一 app 正在检查时返回 `check-in-progress`；无自动轮询；
  - 取 app 的 `startURL` URL；若 `manifestSourceURL` 为合法 http(s) 且与 startURL 同源，优先通过新增的 `WebAppManifestService.fetchManifest(at: sourceURL, pageURL: startURL)` 直接无 cookie 抓取（复用 fetchData 限制 5s/1MB + 同源解析）；否则回退 `WebAppManifestService.fetch(pageURL: startURL, webView: nil)`（抓 HTML 找 link[rel=manifest]）。失败 → `{ok:false, code:"manifest-unavailable"}`，不修改 app。
  - 解析得到 `Manifest`；计算 proposed snapshot；若 `proposed.iconURL` 可获取且与当前 `iconSHA256` 不同（或 iconPath nil），下载 icon（≤2MB）。图标失败仅 warning `icon-fetch-failed`，不阻止预览；check 成功仍返回 changes（可能只有 warning + 图标不可用）；若 changes 为空且无图标待更新 → `updateAvailable:false, changes:[]`。
  - 计划内存表 `plans[appID]`（单 app 仅一个有效 plan，新检查替换旧 plan；过期 10 分钟；不持久化）；planID UUID；返回 `{ok:true, updateAvailable:Bool, planID?, changes, warnings, current, proposedSummary}`（不返回 HTML/完整原文；`before/after` 字段是 manifest 声明值，允许本地 UI 展示；桥不含图标 bytes）。
  - 防止过期/竞态：apply/restore 前重新核对当前 app 的 `Snapshot` 摘要与 `plan.baseSnapshot`（含 iconSHA）；`WebAppStore` 变化/其它更新使 `plan-stale`；plan 过期 `plan-expired`；全程不调用外部服务/不写任何东西直到 apply。

**应用更新与历史 `WebAppManifestUpdateService` + `WebAppManifestHistoryStore`**

- 历史根：`StorageRoot.directory/WebApps/manifest-history/<appID>/`；结构 `manifest.json`（`File { version:1, entries:[HistoryEntry...] }`） + `icon-<entryID>.png`（可选）。最多保留 3 条（含当前恢复操作产生的条目；prune 时删无引用 icon 文件）；删除 app 时删整个目录与记录。历史文件写入用临时文件+原子替换+旧 `.bak`；单条 manifest 解码失败标 invalid 跳过（不阻断其他条目）。
- `apply(appID:, planID:, confirm: Bool)`：
  1. plan 存在且未过期，`confirm == true`（缺则 `confirm-required`）；重读 app 与当前 icon 摘要，匹配 baseSnapshot（否则 `plan-stale`，丢弃 plan）；若 app 不存在 `webapp-not-found`。
  2. 先把当前 app snapshot+当前图标复制入 history（`reason:"update"`；图标缺失仍可，iconPath nil）；history 写入失败 `history-write-failed`，app 零改；再生成新的图标：若 `newIconData` 存在且解码有效，写同目录 temp 后替换 `WebApps/icons/<appID>.png`（保留旧图标如失败）；若 `newIconData == nil` 或写入失败则保留旧图标并 warning `icon-kept-old`；若 iconURL 未变且摘要未变不下载。
  3. 更新 `WebAppStore`：保留 id/createdAt/shareSession/createdAt/windowFrame/launcherPath/lastVisitedAt；更新 `name`（按规则）、`manifestName/startURL/host/manifestScope/manifestDisplay/manifestSourceURL/themeColor/backgroundColor`；若 `lastURL` 不在新范围 `isInScope` 内清空 `lastURL/lastVisitedAt`（防止后来 scope 扩大复活旧页）；iconPath 指向原有/新图标；调用 `save()`（现有 DiskStore；为更新失败保护，apply 前 history 已落，save 采用现有持久化；实现阶段可加 `DiskStore.saveWithBackup` 到 WebAppStore 以保留上一份 apps 表，需测试旧数据兼容）。若 `launcherPath != nil`，异步调用 `installLauncher(for:)` 刷新图标/名（失败仅 warning `launcher-refresh-failed`，不影响 app 字段）。
  4. 返回 `{ok:true, app:webAppDict(app), changes, warnings}`；不重建 data store、不注销登录。
- `history(appID:)` → 列表（newest first，含 `valid`、`iconAvailable`、`savedAt`、`reason`、`name/startURL/scope/display/themeColor` 摘要）；`restore(appID:, entryID:, confirm:true)`：校验 entry 可解码且 snapshot 合法（http(s)/host/scope）；先将在用状态作为 `pre-restore` 条目保存（失败 `history-write-failed` 不恢复）；复制历史 icon（若有效）到 temp 替换当前图标（缺失保留旧图标+warning）；按 snapshot 恢复字段/name/iconPath；处理 lastURL 范围；保存 + 刷新 launcher；返回 `{ok:true, app, warning?}`。Restore 不改变 id/shareSession/data store。

**桥（`AutomationServer.swift` + 新 `AutomationServer+WebAppManifest.swift`）**

- `POST /webapps/manifest/check` `{id}` → `{ok, updateAvailable, planID?, changes:[{field,before,after,risk}], warnings, current:{...}}`；错误 `webapp-not-found`、`manifest-unavailable`、`check-in-progress`。
- `POST /webapps/manifest/apply` `{id, planID, confirm:true}` → `{ok, app, changes, warnings}`；错误 `webapp-not-found`、`plan-not-found`、`plan-expired`、`plan-stale`、`confirm-required`、`history-write-failed`、`write-failed`。
- `GET /webapps/manifest/history?id=uuid` → `{ok, entries:[...], invalidCount, cap:3}`；`POST /webapps/manifest/restore` `{id, entryID, confirm:true}` → 同上错误 + `restore-failed`；`POST /webapps/manifest/restore` 提供 `clear-history`? 不做；历史由 prune/删除 app 清理。
- 现有 `/webapps` 行保持向后兼容（`webAppDict` 不改必需字段；可选 `hasManifestHistory` 供 UI 显示）；`ep(...)` 登记 + 路由 + `docs/BRIDGE.md`。

### 2.4 状态机、真值表与错误码

| 场景 | 变化/判定 | 结果/动作 |
|---|---|---|
| 无网络/manifest 缺失/坏 JSON/跨源 | fetch/parse 失败/拒绝 | `manifest-unavailable`；app/历史/图标不变 |
| 新 manifest 与当前完全一致（含 icon URL/摘要） | changes 空 | `updateAvailable:false`；不创建 plan，不写盘 |
| 仅名称/主题色/背景色/图标变化 | normal changes | 计划可申请/确认；名称按自定义规则；图标暂存内存 |
| `startURL`/`scope`/`display` 变化 | breaking changes | 计划标 breaking；UI 需二次确认；仍可通过 apply（confirm 必须 true） |
| 图标下载失败但字段更新 | warning `icon-fetch-failed` | check 成功、changes 非空；apply 保留旧图标并 warning |
| apply 前 app 被另一次安装/恢复/字段改变 | baseSnapshot 不符 | `plan-stale`；零修改 |
| plan 10 分钟过期 | 过期 | `plan-expired`；需重新 check |
| 目标历史写入失败 | 目录不可写/解码失败 | `history-write-failed`；app/图标零改 |
| 恢复历史条目损坏/符号链接 | 校验失败 | 条目标 invalid 不可选；手动 entry restore `invalid-history` |
| 历史超过 3 条 | prune | 删除最旧条目及孤立 icon；不影响当前 app |
| 用户自定义名 | `name != manifestName` | 更新时保留名字，仅更新 manifestName；不产生 name change |
| `lastURL` 不在新 scope | 清空恢复点 | 窗口配置/shareSession/data store 保持 |
| 图标输入非图片/过大 | 解码/限制失败 | 保留旧图标 + warning；字段仍可更新 |
| 删除 app | cleanup | 删 History 记录/图标目录与实际 icon；不影响其他 app |

**错误码汇总**：`webapp-not-found`、`manifest-unavailable`、`check-in-progress`、`plan-not-found`、`plan-expired`、`plan-stale`、`confirm-required`、`history-write-failed`、`write-failed`、`invalid-history`、`restore-failed`、`invalid-input`。桥统一格式；失败不修改 app/图标/历史（除明确已保存的条目）。

### 2.5 UI 线框

```
Web Apps
┌ YouTube Mock ───────────────────────────────────────────── [Check Update] [Open ▾] [Launchpad ▾] [Delete] ┐
└───────────────────────────────────────────────────────────────────────────────────────────────────────────┘

Manifest Update · YouTube Mock
┌──────────────────────────────────────────────────────────────────────────────┐
│ Checking manifest… / Up to date / Manifest unavailable                       │
│ Changes (2)                                                                  │
│  ~ display: standalone → minimal-ui                        [breaking]        │
│  ~ themeColor: #0F0F0F → #C00000                                             │
│  ~ icon: old sha → new sha (new icon downloaded)                             │
│ Warnings: icon-fetch-failed (will keep current icon)                         │
│ Manifest History   [Refresh]                  [Manifest History…] [Close]    │
│  • Dec 19 02:10 · update · 2 changes                      [Restore…]         │
│  • Dec 18 19:30 · restore · …                              [Restore…]         │
│                    [Check Again] [Apply Update…]                             │
└──────────────────────────────────────────────────────────────────────────────┘
```

- `WebAppsPanel` 行新增 `Check Update`（或 `⋯` 菜单内）按钮；打开 `WebAppManifestUpdateSheet(appID:)`，检查结果分 `changes` 行（before→after/risk 徽标）、warning、`Apply Update…`；breaking 变更弹 `confirmationDialog` 明确说明会改变启动页/作用域/显示模式并需确认；`Manifest History…` 展开/切换历史列表，每条 `Restore…` 弹确认（先自动保存当前为 pre-restore）。AX ids：`webapp.manifest.check`、`webapp.manifest.sheet`、`webapp.manifest.apply`、`webapp.manifest.history`、`webapp.manifest.change.<field>`、`webapp.manifest.restore.<id>`、`webapp.manifest.error`。
- 离屏快照 fixture `WebAppManifestUpdateFixtureView`（`webappmanifestupdate`）：固定 app、2 条 normal + 1 breaking changes、warning、3 条历史（1 invalid）与两态按钮；数据 init 备齐。

### 2.6 性能与安全预算

- 检查更新：单次 fetch manifest ≤1MB/5s + icon ≤2MB/5s，均 ephemeral 无 cookie；不读取 app 的 WKWebsiteDataStore；不自动轮询；内存只保留一个 plan/app（icon ≤2MB，过期或替换释放）；历史最多 3 条（JSON <64KB + icon 每 ≤2MB，写前校验路径/符号链接）；apply/restore 主操作 <150ms（不计 launcher 异步刷新）。
- 安全：manifest 解析保持同源 start_url/scope、路径包含、颜色白名单、http(s)；不执行页面脚本；不写入外部 URL/HTML 到磁盘；历史/桥只暴露字段摘要，不返回完整 manifest 原文/图标二进制（check 返回 change 文本；可接受）；图标文件与历史图标使用固定 appID/entryID 文件名并校验 PNG 魔数/解码。

### 2.7 实现拆解与验收矩阵

- **Core**：`WebAppManifestUpdateCore.swift`（snapshot/proposed/diff/risk/validate/prune/name 规则）+ harness ≥18：name 自定义/跟随、7 字段 diff 稳定顺序、normal/breaking、icon hash、scope/lastURL、history prune 3、无效快照校验、计划 base/snapshot 相等判断等。
- **Service/Store**：`WebAppManifestService.fetchManifest(at:pageURL:)` 复用无 cookie fetch；`WebAppManifestUpdateService` check/apply/history/restore、plan 内存过期、icon 暂存/备份/恢复；`WebAppManifestHistoryStore` 原子 JSON/.bak/icon 文件/清理；`WebAppStore.applyManifestSnapshot`（或内部 update 方法）保留 id/shareSession/windowFrame/launcher；`WebAppsPanel` 入口 + Sheet + fixture + 三语/AX。
- **桥/文档**：`AutomationServer+WebAppManifest.swift` 4 端点 + `ep(...)`/路由；`docs/BRIDGE.md` 速记与示例；`docs/ARCHITECTURE-DECISIONS.md` 记录 manifest 更新无 cookie/历史回滚边界；`AGENTS.md` 若发现通用规则仅收口时补。
- **定向 E2E `webapp-manifest-update`（目标 ≥18，自起本地 fixture server）**：
  - 安装 manifest v1 应用；检查无变化 `updateAvailable:false`；
  - 切换服务器 manifest v2（改 name/theme/scope/display/icon）与 icon 字节；check 返回 changes/risk、planID；确认 app/icon 未变；
  - apply 缺 confirm/错 plan/过期（可等/改时钟不可控则通过 service harness 过期 + 桥错 plan）/stale（check 后重新 install 改变 app）拒绝且零修改；
  - 正常 apply：`/webapps` 字段/图标字节/launcher 刷新（如可验证）变化，shareSession/id/frame 保持；lastURL 出 scope 清空；
  - 历史 list 包含当前旧版；restore 缺 confirm/正确恢复 → 字段/图标回到旧版，pre-restore 条目存在；应用新图标失败场景（fixture 图标 404）→ warning/旧图标保留；
  - 无 manifest/坏 JSON/跨源 → `manifest-unavailable`；删除 app 清理 history/icon；无 cookie 验证（服务器记录 Cookie 为空）；快照 `webappmanifestupdate` PNG；清理 fixture 文件/应用。
- **回归**：`webapp-manifest` 11/11、`webapp-window` 27/27、`webapp-notifications`、`webapp-launcher`；不触碰主浏览器标签/安装逻辑。
- **DoD**：上述通过；不新增工具名/同步域；旧 `WebApp` JSON 兼容（新字段均 Optional）；三语/AX/文档/快照完成；零未清理临时文件。

### 2.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 抓取将已登录页面换掉或带 cookie | 只用 ephemeral 无 cookie、`manifestSourceURL` 同源校验、startURL fallback；测试服务器断言无 Cookie |
| 用户自定义 name 被覆盖 | `manifestName` 对比规则 + Core/测试；仅跟随名更新 |
| scope/startURL 改变破坏登录或恢复点 | 保留 data store/shareSession；清理旧 lastURL；preview 标 breaking + confirm；history 可取回 |
| 图标更新失败/损坏 | 内存下载+解码校验；失败保留旧 icon + warning；历史备份旧 icon；apply 失败不改 app |
| 历史/plan 泄漏 manifest 原文或图标过大 | plan 仅内存、过期释放；历史 JSON 只字段摘要 + 单独图标文件；大小上限 |
| `WebAppStore.save` 异步写失败 | 实现时补充 backup/写回读或至少使用 DiskStore 备份；失败返回 write-failed 并保留历史可恢复；测试覆盖 |

---

## 3. ② Agent A-12：会话 JSON 保留归档边界与压缩账本（M）

### 3.1 用户场景

用户把长会话 JSON 导出给另一台机器/备份再导入。当前导出会把压缩归档的旧轮次与 live 消息拍平成 `messages`；导入后所有旧轮次被当成 live，下一次请求可能再次被压缩/踢出，原归档与 `compactedUsage` 账本丢失，统计与恢复语义变形。需要 v2 导出格式把 live/归档分离、保留压缩费用账本，导入恢复为“当前 live + 伴生归档”，并兼容旧 v1 文件。

### 3.2 现状依据（2026-12-19 `main`）

- **EXISTS**：`AgentConversationCodec` `format="desire-conversation/1"`、`maxBytes=20MB`、`maxMessages=5000`、Envelope `messages/answerVariants`、`export/decode/remap`（`AgentConversationCodec.swift:13-17,56-110`）；`AgentSessionStore.exportConversationJSON` 读 `archivedMessages()` 后 `all = archived.filter(!liveIDs) + messages` 放进同一 `messages` 列表（`AgentSessionStore.swift:2788-2798`）；`importConversationJSON` 解码、remap、仅用 `remapped.messages` 建新会话、设置 `answerVariants`，未恢复归档/compactedUsage（`:2802-2820`）；归档存在伴生文件 `conversation-<uuid>.archive`（`:1287-1291`），compact 写入 `compactedUsage`（`:1171-1206`），加载时若无 ledger 会从归档推导（`:2589-2592`）。
- **MISSING**：v2 格式/可选 `archivedMessages/compactedUsage`；导出分离 live/archive；跨 live+archive 统一重映射；导入写归档伴生文件/恢复 ledger；`AgentConversationCodec` 对 v1/v2 兼容与新限额总和；桥文档/E2E 尚未覆盖归档分离。
- **边界**：不迁移/不重写任何现有会话文件；只影响用户主动导出/导入；不引入同步/工具名/新存储路径。

### 3.3 设计契约

**`AgentConversationCodec.swift`（Foundation-only，进 harness）**

```swift
static let format = "desire-conversation/2"
static let legacyFormat = "desire-conversation/1"
static let maxBytes = 20 * 1024 * 1024
static let maxMessages = 5_000 // v2: messages + archivedMessages total

nonisolated struct Envelope: Codable {
    var format: String
    var exportedAt: Date
    var title: String
    var model: String?
    var profileID: String?
    var messages: [AgentMessage]                  // v2 = live only; v1 兼容同旧语义
    var archivedMessages: [AgentMessage]?         // v2 可选；旧文件缺省 nil
    var compactedUsage: UsageLedger?              // v2 可选；旧文件 nil
    var answerVariants: [String: [AnswerVariant]]?
}
```

- **导出**：`export(title:model:profileID:messages:archivedMessages:compactedUsage:answerVariants:)` 总是写 `format = "desire-conversation/2"`；写入前 `archived = archivedMessages.filter { !liveIDs.contains($0.id) }`（去重且不重复 live）；`live.count + archived.count ≤ maxMessages`、`messages` 非空、总编码后 ≤maxBytes，否则抛出 `tooManyMessages/tooLarge/empty`；`archivedMessages`/`compactedUsage` 为空 codable 处理为 nil/省略（旧读端仍会因 format=2 拒绝，属明确不兼容；新版读旧 v1）。
- **解码** `decode(_:)`：
  - 先检查字节上限/JSON/declared format；`legacyFormat` 或 `format` 均允许，其它 → `unsupportedFormat`；JSON 无 format 或坏 → corrupt。
  - 用自定义 decode（Envelope 自定义 decodeIfPresent for `profileID/model/archivedMessages/compactedUsage/answerVariants`）容纳旧缺键；`messages` 必须非空（`empty`），v2 总数 `messages.count + (archivedMessages?.count ?? 0) ≤ maxMessages`，超限 `tooManyMessages`；v1 仍 `messages.count ≤ maxMessages`。
  - 深层校验：不让负计数？`AgentMessage` Codable 自带；`compactedUsage` 只信任 `UsageLedger` 解码；不做内容二次解释（不泄露/不加日志）。
- **重映射** `remap(_ envelope) -> Remapped`:
  - 统一收集 live + archived 的所有 message id、toolCall id；生成 `Remapped { messages, archivedMessages, compactedUsage?, answerVariants }`，所有 id/引用/tool_call/tool_call_id/quote messageID/answerVariants key 与 variant id 都映射到新值（跨 live/archive 也映射，保证 quote 指向归档消息时仍指向新归档 id；若 quote 目标不在两者中保留旧值/按现有规则）；
  - 归档不混入 live；`remap` 不丢 `compactedUsage`。
- **导入** `AgentSessionStore.importConversationJSON`:
  - decode → remap；构造新 `Conversation`（新 UUID、title/当前 profileID、messages=live、answerVariants、`compactedUsage = remapped.compactedUsage`；若 ledger nil 且 archived 非空可用 `UsageLedgerCore.contributions(from: remapped.archivedMessages)` 保守推导？**选择**：保留文件显式 nil 不伪造费用；旧版无 ledger 的 v1 导入后可在 load 时从 archive 推导；新 v2 导出应保留真实 ledger；测试断言导出再导入统计/账本一致）；
  - **归档写盘**：若 `remapped.archivedMessages` 非空，用新会话 id 的 archive key（`conversation-<newUUID>.archive`）以 `DiskStore.saveWithBackup`（覆盖前 .bak；新文件无旧内容）写入，再 `DiskStore.flushSync()` 确保桥/下一条请求前可读；若为空，不创建空归档文件；若旧 v1 导入无 archive，则无归档。
  - 顺序：all decode/remap/ledger 校验完成 → 写 archive（如有）→ `conversationStore.save(conversation)` → `invalidateArchiveCache`? 新 UUID 无缓存 → 若 `switchTo` 加载；失败清理新建 conversation/archive（文件删除，避免半成品）并抛错；`switchTo=false` 同样落盘但不切换。当前 live 会话不受影响。
- **桥/文档**：`GET /agent/conversations/json` 描述改为 `desire-conversation/2`（live messages + archivedMessages + compactedUsage），`POST /agent/conversations/import` 接受 v1/v2；`docs/BRIDGE.md` 边界速记；不改工具名/工具 schema/会话存储格式。

### 3.4 状态机、真值表与错误码

| 输入/场景 | 结果 |
|---|---|
| v1 JSON（现有格式） | 接受；消息全部按 live；无归档/无 compactedUsage；旧测试语义不变（`format` 输出以后为 v2） |
| v2 live + archived + compactedUsage | 导出/导入后 live/archived 分离，id 全部重映射，ledger 保留 |
| archived 与 live 有重复 id（人工文件） | 导出时去重（archived 中同 id 丢弃）；导入 remap 按统一 id map 不产生重复 id；总数仍按输入上限校验 |
| live=0, archive>0 | `empty`（要求至少一条 live） |
| live>5000 或 live+archive>5000 | `tooManyMessages`，零新会话/零文件 |
| 字节 >20MB | `tooLarge` |
| format 缺失/未来版本/坏 JSON | `unsupportedFormat`/`corrupt` |
| compactedUsage 损坏/缺键 | decode 报 corrupt（或 Optional nil 根据实际编码；手工 decode 对 present 坏值抛错） |
| 导入归档写盘/会话保存失败 | 清理本次新会话/归档（不切会话），返回错误，已有会话不变 |
| 再导入同一份文件 | 新会话、新 id；不串旧会话；归档文件独立 |
| `switchTo=false` | 创建并保存新会话与归档，不改变当前 live 会话 |

**错误码**（沿用 CodecError bridge 文案）：`unsupportedFormat`、`tooLarge`、`tooManyMessages`、`empty`、`corrupt`；桥 `agent/conversations/import` 现有错误格式保持；补 `archive-write-failed`（若实现将写盘错误表面化）。所有失败零新会话/零残留归档。

### 3.5 UI/交互

- 现有会话导出/导入 UI（JSON）不变；导入提示/错误使用三语更新文案说明 v1/v2；导出文件格式升级；会话列表导入后正常显示 live 消息；归档通过既有 `AgentArchiveSheet` 查看/恢复（新导入会话的 archive 计数正确）。
- 桥返回不包含额外敏感信息；归档导入不输出正文到日志。
- 不新增独立 Sheet；仅更新文案/错误说明与测试夹具。

### 3.6 性能与安全预算

- 编解码 5000 条/20MB 上限与旧一致；`remap` 线性 O(n)，使用字典；内存峰值 <约 3×输入（实现可接受，20MB 上限）；导出/导入不发起网络/不调用模型。
- 安全：不导出/导入密钥/Cookie（`AgentMessage` 既有 redaction/格式外字段不含 secret）；与现有导出相同的脱敏边界；归档文件权限沿用 DiskStore；不覆盖已有会话 id（新 UUID）；不破坏现有 `.archive.json` 格式（仍为 `[AgentMessage]` 数组）。

### 3.7 实现拆解与验收矩阵

- **Codec/Core**：更新 `AgentConversationCodec.swift`（自定义 Envelope 解码/导出/remap），保持 Foundation-only；`AgentSessionStore.exportConversationJSON/importConversationJSON`；`tests/main.swift` 扩展 `testAgentConversationCodec` ≥12 新断言：v1 接受/v2 接受、live+archive 分离、总数上限、over-limit、future format、empty live、archived de-dup、tool/quote/variant 跨 live/archive remap、ledger 保留、缺失 Optional、坏 ledger、同文件两次导入。
- **桥/E2E**：更新 `tests/agent-json-e2e.py`：现有 v1 夹具导入仍通过；新增 v2 夹具（archive+compactedUsage）→ 导入后 `/agent/context` archive 计数、live 消息仅 live、ledger/cost 字段正确；再用 `/agent/conversations/json?id` 导出断言 format v2、messages/archivedMessages/compactedUsage、ids 重映射；同一导出再导入一致；删除新建会话/归档/备份清理；不泄露 archive 到 `/agent/messages` live。
- **回归**：`context-continuity`（30? 实际）、`agent-json`、`agent-archive` 相关；`tests/run.sh`；Debug 构建 0 警告；不改工具名/评估用例。
- **DoD**：v1/v2 往返与旧文件兼容通过；失败零残留；三语/错误文案/文档；不新增持久化字段到 Conversation（不改现有存档 JSON 键结构）；无敏感数据进入日志。

### 3.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 旧版本 app 不能读 v2 导出 | 明确格式版本拒绝并提示升级；不伪装 v1；需要旧兼容时只支持 v1 导入或未来提供“兼容导出”开关（本版不做） |
| 导入归档写盘半成品 | 先 remap/校验后写 archive + conversation，失败清理新 id 文件；测试坏/断开场景 |
| 压缩账本与归档重复计费 | 导入写 ledger + archive 与 session 加载推导规则一致；E2E 对比 `/agent/stats`/context；ledger 为空旧 v1 保持旧推导 |
| 工具/引用跨归档 id 断链 | remap 统一 id map + harness 覆盖归档 quote/tool call；重复导入重映射 |
| 大 JSON/内存 | 20MB/5000 总上限与旧相同；先 decode 后分配，错误早退 |

---

## 4. ③ 融合 F-12：DPP 适配器选择器健康证据（M）

### 4.1 用户场景

适配包作者/用户在 Studio 预览当前页面，看到哪些选择器命中、隐藏、缺失或歧义；关闭 Studio 或切页后这些证据消失，只剩“健康失败次数”计数或一个 `verifiedAt` 时间，难以知道哪些 selector 在真实页面上失效、是否来自当前版本适配器。需要把每次**显式只读预览**的目标结果变成可回看的脱敏健康快照（按适配器版本指纹），用于验证/修复适配包。

### 4.2 现状依据（2026-12-19 `main`）

- **EXISTS**：`DPPStudioPreviewService.preview` 只读目标预览返回 `PreviewResult { urlHost, hostMatched, pathMatched, pageState, protocolValid, targets, truncated }`（`DPPStudioPreviewService.swift:9-30,51-135`）；`DPPStudioValidationCore.TargetResult` 派生 `displayState invalid/missing/ambiguous/visible/hidden` 与计数（`DPPStudioValidationCore.swift:479-552`）；`previewJSON` 只用于响应；`DPPAdapterStore.Health` 持久化成功/失败计数、最近错误、失败类别、自动停用（`DPPAdapterStore.swift:74-125`）；`DPPAdapter.verifiedAt` 仅保存最近核对时间（`DPPAdapter.swift:39-41`）；`DPPStudioSheet` 有 `previewResult` 内存态和保存指纹（`DPPStudioSheet.swift:52,749-770,914-950`）；`DPPStudioReceiptHistory` 只记本地受控执行回执，不记预览（`DPPStudioReceiptHistoryCore.swift`）。
- **MISSING**：没有任何选择器级健康历史/持久化/快照/桥端点；`DPPAdapterStore` 替换/恢复/删除没有清理任何 selector evidence；Studio 预览关闭即丢；`DPPSettingsSection`/Sheet 无查看入口；`DPPStudioPreviewService` 结果未关联适配器指纹（仅预览输入）；无 `selectorHealth` 相关桥/Ep/快照。
- **边界**：不做自动后台扫描/不自动访问页面；仅把用户主动调用 Studio/桥预览的结果在匹配已安装适配器时保存；不替代 F-04/F-07/F-11，不修改 DPP 协议/适配包/签名/更新链路。

### 4.3 设计契约

**Foundation-only `Features/Agent/PageProtocol/DPPSelectorHealthCore.swift`（进 harness）**

```swift
nonisolated enum DPPSelectorHealthCore {
    static let maxSnapshotsPerAdapter = 10
    static let maxTargets = 200
    static let maxSelectorLength = 240
    static let snapshotLifetime: TimeInterval = 30 * 24 * 3600

    struct TargetEvidence: Codable, Equatable, Sendable {
        var path: String
        var role: String
        var selector: String
        var state: String       // visible|hidden|ambiguous|missing|invalid
        var count: Int
        var visibleCount: Int
        var errorCode: String?  // invalid-selector/selector-error（规范化，不含页面内容）
    }
    struct Snapshot: Identifiable, Codable, Equatable, Sendable {
        var id: UUID
        var adapterName: String
        var fingerprint: String   // 与 DPPStudioValidationCore.fingerprint 同源（proto/name/hosts/pathPrefixes）
        var capturedAt: Date
        var pageHost: String
        var pageState: String
        var hostMatched: Bool
        var pathMatched: Bool
        var protocolValid: Bool
        var targets: [TargetEvidence]
        var counts: Counts { visible/hidden/ambiguous/missing/invalid }
        var truncated: Bool
    }
    struct File: Codable { var version: Int; var snapshots: [Snapshot] }
    static func fromPreview(result: DPPStudioPreviewService.PreviewResult, adapterName: String,
                            fingerprint: String, capturedAt: Date) -> Snapshot
    static func normalizedTarget(_ target: DPPStudioValidationCore.TargetResult) -> TargetEvidence
    static func append(_ snapshot: Snapshot, to existing: [Snapshot]) -> [Snapshot] // 同适配器同指纹保留最近 10；跨指纹可保留但标记 stale
    static func prune(_ snapshots: [Snapshot], now: Date) -> [Snapshot]
    static func latestFresh(_ snapshots: [Snapshot], adapterName: String, fingerprint: String) -> Snapshot?
    static func bridgeJSON(_ snapshot: Snapshot, freshFingerprint: String?) -> [String: Any]
}
```

- `TargetEvidence` 仅从 `TargetResult` 取 `path/role/selector/displayState.rawValue/count/visibleCount`；`error` 归一化为 `invalid-selector`（若原错误为 `invalid-selector`/本地化失配）否则 `selector-error`；**绝不保存** `rect`、URL path/query、页面文本/HTML/input 值、完整 `error.localizedDescription`。
- `pageHost` 只存 host（lowercased，空为 `""`），来自 `PreviewResult.urlHost`；`pageState` 只在 `ready/loading/unsupported` 等已知集合内，否则 `unknown`；`selector` 截断到 240 字符并去除控制字符；`targets` 最多 200 条（超出置 `truncated=true`），`state` 只允许 5 个值；`counts` 由 Core 计算。
- `append`：按 `adapterName` 过滤，添加新 snapshot 后保留最新 10 条（按 capturedAt 倒序，同时间按 id 稳定）；`prune` 删除 >30 天旧记录（最多 10/适配器）；新 snapshot 与旧不同 fingerprint 仍可保留（供历史对照），但 `latestFresh` 只认 fingerprint 完全相等且 adapterName 相同的最近一条；`freshFingerprint` 用于 UI/桥标 `stale`（不改旧记录）。**适配器替换/恢复/删除**时 Service 显式清除该适配器所有快照（避免把旧版本当新版本证据）。

**Store/Service `Features/Agent/PageProtocol/DPPSelectorHealthStore.swift`**

- 文件 `StorageRoot.directory/dpp/selector-health.json`；`File {version:1, snapshots:[...]}`；原子写 + `.bak`（沿用 DPPStudioReceiptHistoryStore 风格：临时写+替换/失败保留旧）；加载坏/未知版本 → 空 + `loadWarning="corrupt-selector-health"`（这是观测证据，损坏不阻止 DPP 功能；UI 显示不可读；不影响发布/适配器启用）。`@Published private(set) var snapshots`、`loadWarning`。
- `record(result: PreviewResult, adapterName:, protocol:, hosts:, pathPrefixes:, now:)`：先查 `DPPAdapterStore.shared.adapters.first(where: { $0.name == adapterName })`；仅当存在且 `DPPStudioValidationCore.fingerprint(protocol:adapter.protocolBody,name:adapter.name,hosts:adapter.hosts,pathPrefixes:adapter.pathPrefixes) == 输入 fingerprint` 才记录（避免保存未保存草稿/旧草稿）；不满足返回 `false`（不写盘）。成功 append/prune + 写盘；最多 10/适配器，总文件上限 256KB。
- `clear(adapterName:)` 删除该适配器所有快照并写盘；`clearAll?` 可提供 confirm；`latestFresh(for adapterName:, fingerprint:)`；`invalidate(adapterName:)` 清空（由 `DPPAdapterStore` 的 replace/restore/delete 调用——在 `persistImport`/`restore`/`remove` 等路径加 `DPPSelectorHealthStore.shared.clear(adapterName: name)`；测试纳入）。
- `DPPStudioPreviewService`：在成功返回 PreviewResult 前/后不自动写；由调用方（Studio/桥服务）调用 `record`？为让所有入口一致，在 `preview` 返回前若 `let adapter = DPPAdapterStore.shared.adapters.first(where: name==...)` 且 fingerprint==当前已装 fingerprint，则调用 `DPPSelectorHealthStore.shared.record(...)`；非已安装/未保存名字不记录。`DPPStudioSheet` 显示 `latestFresh`/本次 preview counts；预览失败不写证据。

**桥（`AutomationServer.swift` + 新 `AutomationServer+DPPSelectorHealth.swift`）**

- `GET /dpp/adapters/selector-health?name=...[&limit=...]`：name 可选（不传返回所有已装适配器的最新摘要，按名称排序）；返回 `{ok:true, name?, entries:[{id,adapterName,fingerprint,capturedAt,capturedAtISO,pageHost,pageState,hostMatched,pathMatched,protocolValid,counts,targets,truncated,fresh:Bool}], staleCount, invalidCount?}`；`fresh` 由当前已装适配器指纹计算；不存在的 adapter 返回 `adapter-not-found`? 无记录返回 `entries:[]` + `fresh:false`; 桥不得返回 prompt/页面值/rect/完整 URL。
- `POST /dpp/adapters/selector-health/clear` `{name, confirm:true}`：requires confirm；清 adapter 记录；返回 `{ok:true, cleared:N}`；不删适配器；缺 confirm `confirm-required`。
- `ep(...)` 登记 + 路由；`docs/BRIDGE.md` 速记。

### 4.4 状态机、真值表与错误码

| 场景 | 判定 | 结果 |
|---|---|---|
| 预览一个未安装/名称不匹配的草稿 | `adapterName` 不在 store 或指纹不符 | 返回预览结果但不保存证据（不污染已装 adapter） |
| 预览当前已装 adapter 且输入指纹匹配 | 匹配 | 记录 snapshot；fresh latest；counts/truncated 正确 |
| 预览页面 hostMatched=false 或 pageState=unsupported | 仍可记录 | snapshot 保留 host/pageState 事实；targets 可能空；不把失败伪装成健康 |
| 单个 selector querySelector 无效 | TargetResult invalid / error | state=`invalid`, errorCode=`invalid-selector`，无页面错误原文 |
| 多选择器命中 | ambiguous | 记录 state=ambiguous/count/visibleCount；不自动执行动作 |
| 页面有值/rect/URL query | 忽略 | 快照只保存允许字段；E2E 哨兵断言不出现 |
| 保存后 adapter 被 import 替换 | DPPAdapterStore 替换清理 | selector health 清空；必须重新预览 |
| 保存后 adapter restore/删除 | 同上清理 | 无旧版本证据残留 |
| 文件损坏/版本未知 | loadWarning | UI 显示不可用；DPP 正常运行/不阻断；清空后重写 |
| 超过 10 条或 >30 天 | append/prune | 只保留最近 10/30 天内；旧文件清理 |

**错误码**：`adapter-not-found`（query 指定未知 adapter）、`confirm-required`、`invalid-input`、`write-failed`、`history-unreadable`（仅告警/桥 metadata，不阻止预览）；失败不写部分条目。

### 4.5 UI 线框

```
DPP Studio · 预览
┌ Targets Preview ──────────────────────────────────────────────────────┐
│ Last saved health: 2026-12-19 02:18 · 6 visible · 1 hidden · 1 ambiguous │
│ (missing 2 · invalid 0)                       [View Selector Health…]  │
│ ... live preview rows ...                                              │
└────────────────────────────────────────────────────────────────────────┘

Selector Health · adapter "demo"
┌────────────────────────────────────────────────────────────────────────┐
│ Latest 2026-12-19 02:18 · host example.com · fresh (v3)   [Clear…]    │
│ ✓ visible   views.list.item      .card           count 8  visible 8    │
│ ⚠ ambiguous views.compose.title  #title          count 2  visible 2    │
│ ✕ missing   views.compose.body   .editor          count 0              │
│ History: 3 snapshots (stale 1)                                         │
│ Read-only selector health; never stores page text or form values.     │
└────────────────────────────────────────────────────────────────────────┘
```

- `DPPStudioSheet` 预览区增加最近保存健康摘要与按钮打开 `DPPSelectorHealthSheet`；`DPPSettingsSection` 适配器行显示 health 徽标/菜单入口；`DPPSelectorHealthSheet` 展示 entries（最新 fresh/stale 徽标、counts、target 状态列表、history）与 `Clear Evidence…` 确认；AX ids：`dpp.selectorHealth.open`、`dpp.selectorHealth.sheet`、`dpp.selectorHealth.entry.<id>`、`dpp.selectorHealth.target.<index>`、`dpp.selectorHealth.clear`。三语。
- 快照 fixture `DPPSelectorHealthFixtureView`（`dppselectorhealth`）：固定 2 个 snapshot（1 fresh，1 stale）、visible/hidden/ambiguous/missing/invalid 行与计数，数据 init 备好。

### 4.6 性能与安全预算

- 预览已经存在的只读页面查询；新增只有结果记录 <2ms（map 200 项）+ JSON 写 <10ms；文件 ≤256KB、每 adapter ≤10 条；无额外网络/页面访问/无自动后台任务。
- 安全/隐私：只存选择器字符串（作者配置的 CSS）与状态/计数，不存 `rect`、URL path/query、页面文本/HTML/input 值/错误原文/适配器源码；桥/快照输出同样限制；清理旧证据；`selector` 控制字符去除与长度上限；不改变 DPP 执行/审批/签名。

### 4.7 实现拆解与验收矩阵

- **Core/Store/Service**：`DPPSelectorHealthCore.swift`（Foundation-only，进 harness）+ `DPPSelectorHealthStore.swift` + Service/调用点（`DPPStudioPreviewService` 匹配已装后记录；`DPPAdapterStore` 替换/恢复/删除清理）；`DPPStudioSheet`/`DPPSettingsSection`/`DPPSelectorHealthSheet`/fixture/三语/AX。
- **桥/文档**：`AutomationServer+DPPSelectorHealth.swift` 2 端点 + `ep(...)`/路由；`docs/BRIDGE.md`；`docs/ARCHITECTURE-DECISIONS.md` 记录“证据只读脱敏、随指纹/替换失效、不自动扫描”。
- **定向 E2E `dpp-selector-health`（目标 ≥16）**：本机 fixture 页面 + 已装测试适配器 import；通过 `/dpp/studio/preview` 预览（含 visible/hidden/ambiguous/missing/invalid 夹具）→ GET health 返回 snapshot/counts/targets/fresh；断言不含页面哨兵文本/input 值/URL query/rect；未安装 adapter 预览不记录；替换同 adapter（内容/fingerprint 变）→ 旧记录清空/需重新预览；restore/delete 清理；clear 无 confirm 拒绝、confirm 清空；坏文件加载告警但不阻塞 DPP 预览（可注入）；快照 `dppselectorhealth` PNG；清理 app/页面/文件。
- **回归**：`dpp-studio-preview`（现有 20+）、`dpp-studio-trial`、`dpp-studio-execution`、`dpp-studio-receipt-history`、`dpp-adapter-history`、`dpp-adapter-history-diff`；不改协议/适配包格式；无新工具名。
- **DoD**：harness/定向/回归；不保存敏感页面信息；不改预览只读行为；旧/新适配器/history 解码兼容；三语/AX/桥文档/快照；Debug 0 警告。

### 4.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 预览结果记录引入页面内容泄漏 | Core 白名单字段 + 规范化错误码；E2E 哨兵扫桥/持久化/日志；不存 rect/URL |
| 未保存草稿污染正式健康记录 | 只在已装同名且 fingerprint 匹配时写；否则不落盘 |
| 适配器更新后旧证据误导 | 替换/恢复/删除显式清空；指纹不同标 stale/不算 fresh |
| 预览/Studio 性能变差 | 只做内存 copy/小 JSON 写入、限制 10 条/200 目标；无额外页面查询 |
| 存储损坏影响 DPP | 仅告警并继续运行；清空可恢复；不阻断启用/审批 |
| DPP 回归面大 | 只改 preview 返回后的记录与 store 生命周期 hook，不改查询脚本/执行/审批；跑全套 dpp-studio/适配器回归 |

---

## 5. ④ 自动化 W-13：待跑队列同源去重与来源积压上限（M）

### 5.1 用户场景

定时任务、事件触发和工作流同时触发时，`BackgroundAgentRunner.run` 每个回合都会先 `enqueue` 到 `ResidentQueueStore`（即使有槽位），同一任务/工作流因重试、重复事件或用户连点可能留下多条相同待跑条目；当前最多只能靠 50 全局上限，重复条目可占满队列挤掉其它来源。需要在不改变全局 50/暂停/排序/取消/claim 规则的前提下，对**仍在 pending 的同源同请求**去重，并对同一来源的 pending 积压设上限（默认 5），给调用方明确 `duplicate-queued`/`source-queue-limit`。

### 5.2 现状依据（2026-12-19 `main`）

- **EXISTS**：`ResidentQueueStore.enqueue` 只检查 `ResidentQueueControlCore.canEnqueue`（`ResidentQueueStore.swift:56-70`、`ResidentQueueControlCore.swift:7,28-30`）；`Entry` 有 id/title/prompt/taskName/originRaw/priority/enqueuedAt（`:25-35`）；`statusRows` 不写 prompt（`:334+`）；`ResidentQueueStore` 持久化到 `jobs.residentQueue` 并带 claim 文件；`BackgroundAgentRunner.run` 无条件 enqueue，然后等待槽位、移除条目、启动 Job/ResidentSpec（`BackgroundAgentRunner.swift:206-255`）；`ResidentQueueOrderCore` 排序/唤醒、`ResidentQueueControlCore` 暂停/取消/容量均已稳定（W-09/10/11）；`AgentScheduler`/`WorkflowScheduledRunner` 可能多次投递同名任务。
- **MISSING**：队列条目无 `sourceKey`/`dedupeKey`；无重复 pending 检测/来源配额；`EnqueueError` 只有 `queueFull`；`enqueue` 不返回已有条目；桥 `/resident/queue/simulate` 不能传来源/去重键；`/resident/queue` 无来源计数；无对应 harness/E2E。
- **边界**：去重仅覆盖**未出队 pending 条目**；条目拿到槽位即 `remove`，运行中由 `ResidentJobSpec.idempotencyKey`/租约/账本保护，不能把“pending 去重”宣传成全局至多一次。暂停/排序/取消/claim/满 50 语义不变；不新增队列/不改 `ResidentQueueCore` 并发槽（1–3）。

### 5.3 设计契约

**Foundation-only `Features/Jobs/ResidentQueueDedupeCore.swift`（进 harness）**

```swift
nonisolated enum ResidentQueueDedupeCore {
    static let perSourcePendingCap = 5
    static let dedupeKeyMaxLength = 128
    static let sourceKeyMaxLength = 128

    enum Decision: Equatable, Sendable {
        case enqueue
        case duplicate(existingID: UUID)
        case queueFull
        case sourceQueueLimit
    }
    struct EntryKey: Equatable, Sendable {
        var id: UUID
        var sourceKey: String?
        var dedupeKey: String?
    }
    static func normalized(_ raw: String?) -> String? // trim/lowercase? 保留大小写? 用 trim 不 lowercase 避免 hash 键依赖; 截断? 拒绝超长
    static func requestKey(taskName: String, prompt: String, origin: String) -> String // SHA-256(长度分隔) 输出 "rq-<hex>"，不含 prompt 明文
    static func sourceKey(taskName: String, origin: String) -> String // "\(origin):\(normalized taskName)"，最大长度内
    static func decide(current: [EntryKey], cap: Int, perSourceCap: Int,
                       sourceKey: String?, dedupeKey: String?) -> Decision
    static func countsBySource(_ entries: [EntryKey]) -> [String: Int]
}
```

- `decide` 顺序：1) 若 `dedupeKey` 非空且 `current.contains(where: { $0.dedupeKey == dedupeKey })` → `.duplicate(existingID)`；2) `current.count >= cap` → `.queueFull`；3) 若 `sourceKey` 非空且同 source 的 pending 数 >= perSourceCap → `.sourceQueueLimit`；否则 `.enqueue`。同一 request 已存在且队列也满时优先 duplicate（不增加/不删除现有）；无 source/dedupe key 的旧调用走原 queue-full/成功路径。
- key 规范化：`normalized` trim whitespace/newlines，空→nil；超过 maxLength 拒绝（Service 返回 `invalid-key`，不是静默截断导致碰撞）；`requestKey` 对 `taskName/prompt/origin` 用长度分隔编码+SHA-256（不把 prompt 写进 key）；`sourceKey` 由 taskName+origin 生成（trim 后，若空 taskName 用 `"untitled"`），只用于队列内控制；不替代 `ResidentJobSpec.idempotencyKey`。
- `Entry` 持久化新增 Optional `sourceKey: String?`, `dedupeKey: String?`，手写 `init(from:)` 用 `decodeIfPresent`，自定义 `encode` 用 `encodeIfPresent`；旧 JSON 缺键=nil；`ResidentQueueCore.encode/decode` 仍用 JSONEncoder/Decoder 可兼容（需要 Entry 自定义）。`statusRows()` 新增 `sourceKey` 可显示（不含 prompt；sourceKey 可能含任务名，不含正文）；不返回 dedupeKey? 可以返回 `hasDedupe` 或 hash 前缀? 测试不依赖；返回 `dedupeKey` 可能是 hash 无敏感；`sourceKey` 可能暴露任务名（UI已有 taskName）；可返回。
- `ResidentQueueStore.enqueue(title:prompt:taskName:origin:priority:enqueuedAt:sourceKey:dedupeKey:)` 默认 nil 保持旧行为；在持久化前调用 `ResidentQueueDedupeCore.decide`；失败返回：
  - `.duplicate(let id)` → `.failure(.duplicateQueued)`（`EnqueueError` 加 case，`rawValue="duplicate-queued"`；同时提供 `func duplicateID(for dedupeKey: String) -> UUID?` 供诊断/桥；不返回/不改已有）
  - `.sourceQueueLimit` → `.failure(.sourceQueueLimit)`（`"source-queue-limit"`）
  - `.queueFull` → `.failure(.queueFull)`（旧）
  - 成功构造 Entry 追加；`enqueue` 的返回类型仍 `Result<UUID, EnqueueError>` 避免大幅改调用方；错误枚举保留 rawValue 字符串。
- `BackgroundAgentRunner.run`：为 `scheduled`、`event`、`background` 默认计算 `sourceKey=sourceKey(taskName:taskName,origin:origin.rawValue)`、`dedupeKey=requestKey(...)`；`.interactive` 默认 nil（除非调用方显式传 key? 加可选参数 `sourceKey:/dedupeKey:` 默认 nil；显式可传）；`ResidentQueueStore.shared.enqueue(...)` 的 failure 映射为 `Outcome(ok:false,error:error.rawValue, jobID:nil)`，不再硬编码 `"queue-full"`；`defer remove` 只有在成功 enqueue 后才设置（保留当前逻辑）。重试路径如果上一 attempt 仍 pending，会被 duplicate 拦截，不等待/不启动第二个 Job；一旦已出队/running，本机制不阻止（由上层调度/租约/幂等键）。
- `AgentScheduler`/`WorkflowScheduledRunner` 无需改签名即可获得默认 key；`RunTrace`/job source 不变；`ResidentQueueStore.remove/cancel/clear/claim` 不改。
- 桥更新 `/resident/queue`（`countsBySource`/items含 sourceKey?）、`/resident/queue/simulate` 支持 `sourceKey`/`dedupeKey`（或 `request` helper? 保持显式字符串），失败返回 `{ok:false, code:"duplicate-queued"|"source-queue-limit"|"queue-full", existingID?}`；新增只读 `GET /resident/queue/dedupe?`? 不需要，`GET /resident/queue` 已可诊断；`POST /resident/queue/simulate` 单个 batch 中若第二条与第一条同 dedupeKey → duplicate；`ep(...)`/`docs/BRIDGE.md` 更新。

### 5.4 状态机、真值表与错误码

| 场景 | 判定 | 结果 |
|---|---|---|
| 无 sourceKey/dedupeKey | 旧逻辑 | 按 50 cap/成功，行为与旧版一致（既有测试不变） |
| pending 已有同 dedupeKey | duplicate | `duplicate-queued`，已有条目/顺序/claim 不变；不新建 |
| pending 同 sourceKey 达 5 条 | sourceQueueLimit | `source-queue-limit`，已有 5 条不变；其它 source 仍可入 |
| pending 总数 50 | queueFull（无更高优先 duplicate） | `queue-full`，旧行为；最旧保留 |
| 同 dedupeKey 的条目已被取消/移除/拿到槽位 | 不在 pending | 新请求可入队（不阻止运行中重复） |
| 同一批 simulate 两条相同 dedupeKey | 第一条入，第二条 duplicate | 第二条不入 |
| 旧 Entry JSON 缺 key | nil | 可加载；新条目带 key 后与旧值不冲突 |
| dedupe/source key 空字符串 | 规范化为 nil | 视为无去重/无来源，不报错；超长/控制字符 → invalid-input（桥） |
| 请求带 dedupeKey 但无 sourceKey | 只去重 | 不受来源配额限制 |
| 来源 5 条中有条运行中已出队 | 只计 pending | 运行中不计入 source pending；新请求按剩余 pending 判断（可能允许） |
| 队列暂停/排序/取消 | 复用既有 | 去重/配额不改变既有规则；暂停时仍可去重阻止重复堆积 |

**错误码**：`queue-full`（既有）、`duplicate-queued`、`source-queue-limit`、`invalid-input`（非法 key/参数）；桥/夹具 error 前缀 `Error: ` 统一；失败零修改。

### 5.5 UI/线框

- `ResidentQueueSectionView`/JobsPanel 队列行可显示来源徽标（`sourceKey` 最后段或 taskName 已显示，避免冗长；不显示 prompt 正文）；顶部显示 `pending 3 · per source ≤5`；无需新面板；当 `duplicate-queued`/`source-queue-limit` 由手动测试/桥触发时，已有错误 toast/日志可读（UI 不自动触发）。
- 桥/测试 fixture 不新增快照？可复用 `residentqueue` 固定 fixture 增加一行来源/重复计数？W-13 计划加一个轻量 fixture snapshot `residentqueuededupe` 展示 source 3/5、重复拦截解释与重复行标；若容量不足可复用现有并测试桥即可；为一致性要求新增 `ResidentQueueDedupeFixtureView` 与 `residentqueuededupe` 快照（可选但纳入 DoD）。三语/AX id `residentqueue.dedupe.source`, `residentqueue.dedupe.cap`.

### 5.6 性能/安全预算

- `decide` 对 ≤50 条 O(n) <1ms；key SHA-256 纯 CPU 微秒级；持久化不变（每次入队原子写队列文件）；`sourceKey/dedupeKey` 长度 ≤128，文件大小增加忽略；无网络/无额外进程。
- 安全：dedupeKey 是 hash，不存额外 prompt 副本；`Entry` 本已存 prompt（既有），不新增；statusRows 不返回 prompt；错误不回显 prompt；运行/审批/租约规则不弱化；不改全局并发槽。

### 5.7 实现拆解与验收矩阵

- **Core/Harness**：`ResidentQueueDedupeCore.swift` 进 `tests/run.sh`；`tests/main.swift` ≥12：dedupe 命中/取消后重入/同 key 队列满优先 duplicate/source 5 cap 与不同 source 隔离/无 key 透传/旧 Entry 解码/长度边界/requestKey 确定性且不含明文/sourceKey 规范化/countsBySource；回归现有 resident queue harness 检查。
- **Store/Runner/桥**：`ResidentQueueStore.Entry` 手写 Codable；enqueue 新参数+错误；`BackgroundAgentRunner` 自动 key 与错误映射；`AutomationServer+ResidentQueue` simulate/status 更新与 `ep(...)`；`ResidentQueueSectionView` 来源摘要 + fixture（可选）；三语/AX。
- **定向 E2E `resident-queue-dedupe`（目标 ≥15）**：暂停队列后 simulate 两条同 sourceKey/dedupeKey → 第二条 duplicate、count 不变；填满同来源 5 条后第 6 条 `source-queue-limit`，另一来源仍可入；取消首条后同 dedupeKey 可再入；无 key 的既有满 50 仍 `queue-full`（与 `resident-queue-control` 保持一致）；旧 JSON 兼容（可写旧格式条目/桥加载）；错误不含 prompt 哨兵；快照 PNG（若新增）。
- **回归**：`resident-queue`、`resident-queue-control`、`resident-queue-pause`、`resident-queue-order`、`resident-queue-takeover`、`task-run-history`/`task-run-archive`（BackgroundAgentRunner 改动面）；后台运行无新进程/网络；不触安装版。
- **DoD**：Core/Store/Runner/桥/UI/三语/AX/文档；旧队列 JSON 兼容；全局 50/暂停/排序/取消/claim 回归通过；不新增队列/工具名/同步域。

### 5.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 误把应运行的任务当重复拦截 | 仅 pending 去重；成功入队出队后不再拦；interactive 默认不传 key；E2E 取消/出队重入/不同 source 验证；如需可关 key 回退旧行为 |
| 重复触发仍占满全局队列（不同来源） | 来源上限只针对相同 sourceKey；其它来源仍受 50 全局；UI 明示计数；不改变 W-09 满队列拒绝 |
| 旧队列文件解不开 | 自定义 decodeIfPresent + 旧格式/旧新混合 E2E；不修改旧 key 路径 |
| BackgroundAgentRunner 改动影响既有任务链/通知 | 只在 enqueue 前加 key 与错误映射；`queue-full` 保持；跑全部 resident queue + task 回归；失败可移除自动 key 恢复旧逻辑 |
| 来源 key 含敏感/过长 | 仅任务名+origin；max 128；桥不返回 prompt；错误不含内容 |

---

## 6. ⑤ VideoPro V-13：视频工程保存校验、备份历史与恢复（M–L）

### 6.1 用户场景

用户长时间剪辑后按 ⌘S/桥 `save`：当前 `saveProject` 只做 JSON 编码后 `try? data.write(.atomic)`，失败静默、不验证回读、不留备份；目标文件被外部改坏/半截时再次保存直接覆盖。草稿只应对崩溃恢复，不替代版本回退。需要保存可验证成功/失败、保留上一版 `.bak` 与最多 3 代历史、损坏目标保护、从历史/`.bak` 确认恢复；不改素材文件，不清草稿直到保存成功。

### 6.2 现状依据（2026-12-19 `main`）

- **EXISTS**：`TimelineCore.Project` Codable；`VideoEditorStore.saveProject(to:)` 仅 `syncProjectSources()` + `try? JSONEncoder().encode` + `try? data.write(.atomic)`（`VideoEditorStore.swift:2031-2036`）；`loadProject(from:)` 解码失败直接 return、无错误反馈（`:2038-2043`）；`MultiTrackEditorView.saveProject()` 由 NSSavePanel 选 URL 调 store（`:1453-1459`）；`VideoProCommands` `save` 使用 store（:`507?`/`523?` 需实现时定位）；`VideoEditorDraft` 3 秒防抖草稿保存在 `VideoProDrafts`，save/load/remove/restore（`VideoEditorDraft.swift:8-55`，`VideoEditorStore.swift:457-488`）；`VideoEditorStore.loadProjectSnapshot` 清 undo 并重建 sources/preview（`:2045-2063`）；已有 `VideoProjectPack` 自包含打包/校验（V-10）与 `.dtl` 基础路径。
- **MISSING**：save 的路径/JSON/写盘错误、回读校验、目标损坏检测、`.bak`/多代历史、restore 命令/Sheet/桥、`.bak`/历史 prune；无关当前 store 仍是直接写文件；损坏目标会静默覆盖；无 E2E 覆盖保存失败/回滚。
- **边界**：`.dtl` 工程 JSON 只含工程结构/素材引用，不含媒体二进制；本项不修改素材/代理文件，不改 `VideoProjectPack` 格式；保存/恢复不改项目语义（同 `TimelineCore.Project` Codable 版本）；草稿行为保持，仅保存成功/保存失败的分支需与草稿一致。

### 6.3 设计契约

**Foundation-only `Features/VideoPro/VideoProjectSaveCore.swift`（进 harness）**

```swift
nonisolated enum VideoProjectSaveCore {
    static let maxProjectBytes = 64 * 1024 * 1024
    static let maxHistoryEntries = 3
    static let historyStampFormat = "yyyyMMdd-HHmmss"
    enum SaveError: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case invalidExtension = "invalid-extension"  // 非 .dtl
        case invalidPath = "invalid-path"            // 空/NUL/目录/symlink/父目录不存在
        case tooLarge = "too-large"
        case encodeFailed = "encode-failed"
        case targetCorrupt = "target-corrupt"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }
    struct Receipt: Equatable, Sendable {
        var target: String
        var bytes: Int
        var sha256: String
        var backupPath: String?
        var historyID: String?
        var warnings: [String]
    }
    struct HistoryEntry: Identifiable, Codable, Equatable, Sendable {
        var id: String       // backup-<timestamp>-<uuid> or pre-restore-...
        var savedAt: Date
        var bytes: Int
        var sha256: String
        var reason: String   // save / restore
        var valid: Bool?     // listing 派生，不持久/可省略
    }
    static func validateTarget(_ raw: String) -> Result<URL, SaveError>
    static func encodeValidated(_ project: TimelineCore.Project) -> Result<(data: Data, sha: String), SaveError>
    static func decodeValidate(_ data: Data) -> Result<TimelineCore.Project, SaveError>
    static func backupURL(for target: URL) -> URL // target.appendingPathExtension("bak")
    static func historyDirectory(for target: URL) -> URL // parent/appendingPathComponent(".<filename>.history", isDirectory: true)
    static func parseHistoryID(_ name: String) -> Date?
    static func pruned(_ entries: [HistoryEntry], keep: Int = 3) -> [HistoryEntry]
    static func pruneOrder(_ ids: [String]) -> [String] // 删最旧
}
```

- 目标校验：展开 `~` 标准化；非空/NUL；扩展名 `.dtl`（大小写不敏感）；父目录存在且为目录；目标不能是目录或符号链接（检查父目录/目标）；目标已存在可读文件；大小上限 64MB。历史目录命名固定 `.\(target.lastPathComponent).history`（与 Office/Image 风格一致）；条目文件 `backup-<timestamp>-<uuid>.dtl`，最多 3 个；`.bak` = `target.appendingPathExtension("bak")`（`foo.dtl.bak`）。
- `encodeValidated`：`JSONEncoder`（可沿用默认，不改格式兼容）→ `decodeValidate` 回读校验（成功且对象相等? 比较关键字段/Equatable `TimelineCore.Project`）；返回 bytes+sha256。写前数据大小 ≤64MB。
- **Service `Features/VideoPro/VideoProjectSaveService.swift`（`@MainActor`）**

  - `save(target:, project:, allowReplaceCorrupt: Bool = false) -> Result<Receipt, SaveError>`：
    1. validateTarget；encodeValidated（失败 `encode-failed`/`too-large`，不改盘）。
    2. 若目标存在：读取现有数据并 `decodeValidate`；无效 → 若 `!allowReplaceCorrupt` 返回 `target-corrupt`（零写）；若允许则标记 oldCorrupt，跳过把损坏内容作为历史（但可保留为 `.corrupt`? 不覆盖/移走? 保留旧目标直到替换；为回退可 rename? 设计：把旧损坏文件复制到 history 作为 `pre-replace-corrupt` 或 `.bak` 前不验证；安全起见旧损坏文件保留到 `target.bak`? 简单：覆盖前将旧数据复制到 `.bak` 即使损坏（保留取证），历史上限不要求有效；返回 warning `previous-target-corrupt`）；若有效：oldData+sha 记下。
    3. 在目标同目录写临时文件 `.<filename>.save-<uuid>.tmp`，写入 newData（`.atomic`/直接写）+ 回读 `decodeValidate` 与 sha 匹配；失败清理 temp 返回 `verification-failed`/`write-failed`。
    4. 若有有效旧目标：先创建/确保 history 目录；把当前 `.bak`（若存在且有效？若损坏可忽略/覆盖？`rotateBak`：若 `.bak` 存在，复制/move 到 history `backup-...dtl`（保留其字节，不要求旧 .bak 有效？如果无效历史列表标 invalid）；prune 3；然后把 oldData 写到 `.bak` 临时+原子替换；若任一步失败清理新建 temp/未完成历史，返回 `write-failed`，目标未动。若无旧目标/旧目标损坏：不把损坏目标作为有效 `.bak`? 若有旧损坏文件，先复制到 `.bak`（warning）；历史条目标记 invalid via list decode。
    5. 用 `FileManager.replaceItemAt(target, withItemAt: temp)` 或 rename/atomic（若目标不存在 move temp）；失败清理 temp 返回 `write-failed`（target 保持旧）。
    6. 替换后回读目标 `decodeValidate` + sha 比对；失败尝试用 oldData 原子恢复（若有）或删除新文件（若无旧目标），返回 `verification-failed`/`write-failed`；成功返回 Receipt（backupPath/historyID/warnings）。
  - `listBackups(target:) -> [HistoryEntry]`：读 `.bak` 与 history 目录，校验每条 decode（valid 标记，损坏条目标 invalid 不阻止列表），按时间倒序；最多 returns 3 history + `.bak` 信息；无则空。
  - `restore(target:, entryID:, confirm: Bool, project: inout...)`? Service returns `Result<(project: TimelineCore.Project, receipt: Receipt), SaveError>`:
    - confirm true；解析 entryID：`"bak"`= `.bak` 或 history id；读备份字节、decodeValidate（失败 `invalid-backup`）；先读取当前目标状态：若当前目标有效，执行一次保存式历史快照（当前版本写入 `pre-restore-<timestamp>-<uuid>.dtl` 历史条目；若当前损坏，复制为 `.bak`? 至少不静默丢，返回 warning `previous-target-corrupt`）；然后写恢复数据（同 save 的 temp+校验+replace 流程，但历史 reason `restore`）；成功返回 decoded project 和 receipt；失败保持当前目标不变（若当前有效）；Store 层收到成功后 `loadProjectSnapshot(project)`（清 undo 栈；或可保留一步 undo 到 restore 前 project? 默认清空，历史可再恢复；按 D8 开放问题）；`noteProjectFile(target.path)`；清草稿 for source key；不修改素材。
  - `saveProject` Store wrapper：`func saveProject(to url: URL, allowReplaceCorrupt: Bool = false) -> Result<VideoProjectSaveService.Receipt, ...>`；成功更新 `projectFileURL`/draft key/clear draft（现有多数逻辑在 VideoProCommands 中需要重构到 store 或 service；确保 bridge/UI/草稿一致）；失败保留草稿与当前状态。
- **命令/桥**：
  - `VideoProCommands` `/video/edit` `save` 改为 `store.saveProject` 返回 `{ok:true, path, bytes, sha256, backup?, history?}` 或错误 `{ok:false, code, error:"Error: <code>"}`；新增 `save` 参数 `allowReplaceCorrupt?:bool`（默认 false）；保留旧成功字段（`ok/path` 等）。
  - 新命令 action `backups`? `POST /video/project/backups` `{file?:string, session?:uuid}` 返回 `{ok:true, entries:[{id,savedAt,bytes,sha256,valid,kind:"bak"|"history"}], bak:{...}?}`；`POST /video/project/backups/restore` `{file/session, entryID, confirm:true}`，成功 `{ok:true, project:...摘要?, receipt...}`；或者沿用 `/video/edit` actions `backups`/`restorebackup`? Label separate endpoints better docs; plan specify separate `/video/project/backups` & `/video/project/backups/restore` or as actions in `/video/edit`? For consistency with VideoPro relink endpoints, use `POST /video/project/backups` list and `POST /video/project/backups/restore`; target editor session via `session/file` body like `/video/project/relink`; if `file` given find live editor matching path; restore requires target file path? Need target URL from session `projectFileURL` or body `target`? To save/read backups, target is existing `.dtl` path; service resolves session's saved project file path (`store.projectFileURL`) or explicit `target`? For list/restore, require target path (file) and optional session? Simpler API: `{target:string}` (for `.dtl` on disk) and if session matching exists restore loads into it; UI passes current projectFileURL. If no saved project yet no backups. Plan clear:
    * `POST /video/project/backups` `{target:string}` read-only list; errors invalidPath/invalid-extension.
    * `POST /video/project/backups/restore` `{target, entryID:"bak"|<id>, confirm:true}` validates; performs file restore + if open editor session matching target exists loads project (or if no live editor just file restore); returns `{ok:true, restored:{...}, project? summary}`.
  - UI: `MultiTrackEditorView` save error alert with code; when target-corrupt show dialog "Replace corrupted project? (previous kept as .bak)" allowing `allowReplaceCorrupt`; add toolbar/menu `Project Backups…` opens `VideoProjectBackupsSheet` (list `.bak` + history entries with valid/invalid, timestamps, sizes; `Restore…` confirm; `Refresh`; error inline); no backups empty state. AX ids `video.backups.open`, `video.backups.sheet`, `video.backups.restore.<id>`, `video.backups.error`. Snapshot fixture `videoprojectbackups` fixture view fixed entries.
- 草稿与保存：保存失败不清 draft；成功后清当前 draft（现有 `VideoProCommands.save` 与 `MultiTrackEditorView` 需统一走 store method）；恢复成功更新 projectFileURL/draft key（清 draft? restore is explicit load; clear draft for target to avoid stale overwriting restored on restart; yes）。
- 素材/路径不变；`saveProject` 同步/IO? 临时写+copy 64MB 在 main 可能卡顿；plan第0天决定若 >150ms 可异步到 background but must serialize with store; default synchronous for small .dtl (<5MB typical), 64MB cap; UI progress optional; document performance.

### 6.4 状态机、真值表与错误码

| 场景 | 判定 | 结果 |
|---|---|---|
| 新目标不存在 | encode/validate 成功 | 临时写+回读→移入目标；无 `.bak`/历史；Receipt |
| 目标存在且有效 | 旧数据 decode 有效 | 旧 `.bak` 轮入 history（最多 3），旧目标写入 `.bak`，替换目标；旧目标/history 可恢复 |
| 目标存在但损坏，`allowReplaceCorrupt=false` | decode 失败 | `target-corrupt`；目标/`.bak`/历史不变 |
| 目标损坏，`allowReplaceCorrupt=true` | 允许 | 旧损坏保留 `.bak`/历史（可标 invalid），替换新目标；warning |
| 编码大小 >64MB | tooLarge | `too-large`；零写 |
| 临时写/回读失败 | 校验/解码不符 | `verification-failed`/`write-failed`，清理 temp，目标/历史/.bak 不变 |
| `.bak`/历史轮换写失败 | 文件系统错误 | `write-failed`，清理本次历史/temp，目标未替换 |
| 替换后回读失败 | 旧有效可回滚 | 用旧数据原子回滚/恢复，返回 `verification-failed`，目标回到旧版（若恢复失败返回 `write-failed` 并保留 `.bak` 供手工恢复） |
| 历史 restore 缺 confirm | confirm=false | `confirm-required` |
| restore 备份损坏/非 `.dtl` | decode 失败 | `invalid-backup`；当前不变 |
| restore 有效 | 当前有效 | 当前快照为 pre-restore 历史；备份内容写回目标并回读；加载到打开 session、清 undo/草稿；返回成功 |
| restore 当前损坏 | 当前无效 | 损坏当前保存到 `.bak`/warning；备份写回；成功 |
| 历史超过 3 | prune | 删最旧 history 文件，保留 `.bak` 与最新 3 |
| 无备份/无 `.bak` 列表 | 空 | `entries:[]`；restore `backup-not-found` |
| 保存 success 但草稿清理时序 | draft 仅成功后清 | 失败保留 draft；恢复后清 draft（防重启覆盖恢复） |
| 非 `.dtl` / 目录 / symlink / 缺失父目录 | validateTarget | `invalid-extension`/`invalid-path`；零写 |

**错误码**：`invalid-input`、`invalid-extension`、`invalid-path`、`too-large`、`encode-failed`、`target-corrupt`、`write-failed`、`verification-failed`、`confirm-required`、`input-error`? 用 `invalid-input`；`backup-not-found`、`invalid-backup`、`restore-failed`。统一 `Error: <code>`。

### 6.5 UI 线框

```
VideoPro · 文件
┌ Save Project (⌘S) → NSSavePanel .dtl ───────────────────────────────────┐
│ (error: 目标损坏，需确认) [Replace Corrupted Project…] [Cancel]           │
│ (error: write-failed / verification-failed，草稿保留)                     │
└──────────────────────────────────────────────────────────────────────────┘

Project Backups · myvideo.dtl
┌──────────────────────────────────────────────────────────────────────────┐
│ Current: myvideo.dtl · 1.2 MB · saved 02:18                             │
│ .bak: Dec 19 02:10 · 1.1 MB · valid                        [Restore…]   │
│ History:                                                                 │
│  backup-20261219-020400-…dtl · valid · Dec 19 02:04       [Restore…]   │
│  backup-20261219-015500-…dtl · invalid (decode-failed)     [—]           │
│  placeholder: backups are local; media files are never modified         │
│                                                   [Refresh] [Close]      │
└──────────────────────────────────────────────────────────────────────────┘
```

- `VideoProjectBackupsSheet` 从编辑器文件菜单/备份历史入口打开；列出 `.bak`（若有）与历史（最多 3）；invalid 行禁用 Restore、显示原因；恢复前确认文案说明将替换当前工程、当前版本会另存为 pre-restore 历史；错误内联。AX id `video.backups.*`。三语。
- 快照 fixture `VideoProjectBackupsFixtureView`（`videoprojectbackups`）：固定 `.bak` + 3 历史（1 invalid），数据 init 备好，不读写实际文件。

### 6.6 性能与安全预算

- `.dtl` 上限 64MB；编码/回读/临时写/历史复制在本地同步（典型项目 <5MB，<100ms；上限 64MB 时可能数百 ms，必要时实现后台但保持操作串行；测试普通项目 <200ms）。历史条目最多 3 + `.bak`，磁盘占用约 4×工程大小，prune 控制；`save` 失败不残留 temp（`defer` 清理）。
- 安全：路径校验（NUL/父目录/symlink/目录/扩展）；不跟随符号链接写；只在目标同目录+历史目录写；不写媒体/不调用 ffmpeg/不改工程格式；恢复先校验再覆盖；不记录工程内容/路径外的敏感日志；`.bak`/历史文件权限沿用用户文件系统。
- 与草稿：保存成功才清 draft；失败保留；恢复成功清 draft 防重启后备覆盖；不破坏现有 draft 3s/恢复测试。

### 6.7 实现拆解与验收矩阵

- **Core**：`VideoProjectSaveCore.swift` 进 `tests/run.sh`；harness ≥16：目标校验（空/NUL/非 dtl/目录/symlink/缺父）、encode 回读、大小上限、bak/history 命名/prune 3/旧格式条目排序、corrupt 判定、历史 id 解析。
- **Service/Store**：`VideoProjectSaveService` 事务、`.bak`/history 轮换、恢复/pre-restore、错误回滚；`VideoEditorStore` 保存/恢复包装与 draft/undo/projectFileURL 维护；`VideoProCommands` save 参数/响应与 backups/restore endpoints；`MultiTrackEditorView` 保存错误/损坏确认 + Backups Sheet + fixture；三语/AX。
- **定向 E2E `video-project-save-history`（目标 ≥18，自起/现有封闭实例）**：用 `/video/edit new/addclip?` 建最小工程（可用图片/小视频夹具）→ save 到临时 `.dtl` 成功；修改标题/片段再 save → 生成 `.bak` 与历史；list backups 字段/valid；第三/第四次 save prune 到 3；损坏目标文件后 save 无 allow → `target-corrupt` 且原字节不变；allowReplaceCorrupt → 成功并 warning；write/verify 失败可通过不可写目录/只读? 或 symlink 目标验证 `invalid-path`；restore 缺 confirm → 拒绝；恢复合法历史 → 当前工程变回、pre-restore 条目出现、草稿清空；恢复坏备份 → `invalid-backup` 不变；模拟桥 `/video/edit state`/`load` 验证恢复后工程可加载；不修改素材文件 hash；快照 `videoprojectbackups`；清理临时目录/文件。
- **回归**：`video-project-pack` 20/20、`video-project-relink`、`video-lut-health`、`video-channel-export`、`video-parity`、`video-preview-lifecycle`（若可用）、`video-mix-snapshots`、`video-media-pool`；现有 `/video/edit save` 调用者测试；`tests/run.sh`; Debug 0 警告。不改媒体/导出核心。
- **DoD**：Core/Service/Store/命令/桥/Sheet/三语/AX/快照文档；旧 `.dtl` 可保存/加载；失败零部分写；不触碰素材文件；无新工具名/同步域。

### 6.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 新保存事务引入丢工程风险 | 写前 encode+decode 验证；temp+回读+原子替换；替换后复核失败回滚 oldData；失败后 `.bak` 保留；E2E 注入损坏/不可写/恢复 |
| 保存变慢影响 UI | 64MB 上限/典型项目异步预算；第 0 天测量编码/回读/写/-copy；大项目可用后台串行化，保留操作状态；不改变同步调用契约前先测 |
| 现有保存/load/草稿行为回归 | 仅保存成功清草稿；失败保留；恢复清草稿；既有 video tests/手动 smoke；可回退 UI 到旧保存但保留备份？若事务实现失败整项顺延不半交 |
| 损坏目标被覆盖导致取证丢失 | 默认拒绝 `target-corrupt`；显式 allow 前将旧字节复制 `.bak`/history（即使无效）并 warning |
| 历史目录污染/符号链接 | 文件名固定格式、validateTarget 拒绝 symlink、历史目录内只删本程序认识的 id 文件；不递归删除其它文件 |

---

## 7. ⑥ ImagePro I-12：图像工程链接源批量重链与变化接受（M）

### 7.1 用户场景

用户将项目里链接的智能对象源图移动到别的目录/备份盘后打开 `.desimage`，工程审计会报 `missing-linked-source`/`changed-linked-source`，但现有 relink/update 命令只作用于**当前活动图层**（`smart` action），不能对全工程多个链接源扫描文件夹、批量预览匹配、确认变化后一次应用；逐层手工操作易漏/难撤销。需要项目级批量重链：扫描文件夹、按精确文件名+图片尺寸+哈希分类、变化需显式接受、全量校验后一次应用（一步 undo），保持图层变换/效果/蒙版，绝不改源文件。

### 7.2 现状依据（2026-12-19 `main`）

- **EXISTS**：`LayerSource` 有 `kind embedded/linked/missing`、`fileName/pixelWidth/pixelHeight/sha256/embeddedPNG/bookmark/linkedPath/createdAt`（`LayerSourceCore.swift:6-38`）；`LayerSourceCore.link/status/replacing`（`:70-134`）；`ImageProjectAuditCore` 统计 linked/missing/changed/unreadable、`collect` 可嵌入源（`ImageProjectAuditCore.swift:108-230`、`ImageProjectAuditService.swift:71-260`）；单层 `ImageEditorCommands` `smart` mode `relink/update/link` 仅 `document.activeLayer`，`replaceBitmap`+`setLayerSource`（`ImageEditorCommands.swift:2270-2316`、`ImageEditorDocument.swift:1820-1847,2045-2049`）；`ImageEditorDocument` 有完整 undo 快照/自定义 `pushHistory`（`ImageEditorDocument.swift:360-380`）；`ImageEditorSession.resolve` 支持 session/file 路由（`ImageEditorSession.swift:22-44`）。
- **MISSING**：无项目级批量 relink Core/Service/Sheet/桥；无文件夹扫描/多候选分类/`acceptChanged` 批量；无一次 pushHistory 的全层更新方法；审计 service 虽检测 missing/changed 但不能修复；无对应 E2E/snapshot。
- **边界**：仅 linked/missing 且无 textSpec/shapeSpec 的图层（有文字/形状规格的层保持只读/不纳入，避免破坏规格）；不改嵌入源；不写/删源文件；不改画布/蒙版/变换/效果；单层既有 `smart` 行为保留；`acceptChanged` 只接受同尺寸同文件名但不同哈希的替换（不改变对象位置/尺寸）；保持源路径/bookmark。

### 7.3 设计契约

**Foundation-only `Features/ImagePro/ImageSourceRelinkCore.swift`（进 harness）**

```swift
nonisolated enum ImageSourceRelinkCore {
    static let maxScanFiles = 3000
    static let maxScanDepth = 4
    static let maxCandidates = 8
    static let maxPlanAge: TimeInterval = 600
    static let maxPreviewRows = 200
    static let allowedExtensions = ["png","jpg","jpeg","tif","tiff","webp","bmp","gif"]

    struct SourceRef: Equatable, Sendable {
        var layerID: UUID; var layerName: String
        var fileName: String; var kind: String; var linkedPath: String?
        var sha256: String; var pixelWidth: Int; var pixelHeight: Int
    }
    struct Candidate: Equatable, Sendable {
        var relativePath: String; var path: String
        var width: Int; var height: Int; var sha256: String; var bytes: Int
    }
    enum MatchState: String, Codable, Sendable {
        case matched, changed, ambiguous, missing, invalid, unreadable, unsupportedLayer
    }
    struct Row: Identifiable, Equatable, Sendable {
        var id: String { layerID.uuidString }
        var layerID: UUID; var layerName: String; var fileName: String
        var currentStatus: String
        var state: MatchState
        var candidates: [Candidate]
        var messageCode: String?
    }
    struct Plan: Equatable, Sendable {
        var id: UUID; var createdAt: Date; var expiresAt: Date
        var folder: String
        var rows: [Row]
        var truncated: Bool
    }
    static func scan(folder: URL, sources: [SourceRef], acceptChanged: Bool,
                     now: Date) -> Result<Plan, ScanError>
    static func classify(source: SourceRef, candidates: [Candidate]) -> (MatchState, Candidate?, String?)
    static func validateMapping(layerID: UUID, path: String, source: SourceRef,
                                acceptChanged: Bool, files: [Candidate]) -> (ok: Bool, code: String?)
}
```

- 扫描：Service/Enumeration 用 FileManager enumerator（`.skipsHiddenFiles`，深度 ≤4，最多 3000 个普通文件，跳过 symlink/目录，不接受 NUL/越界），按扩展名筛选后对候选文件尝试 `ImageTransforms.load(from:)`（得到 pixelWidth/height 与可读性），读取 Data 计算 `LayerSourceCore.hash`；文件大小上限沿用单层图像可读（若图太大解码失败→不可读候选忽略/记录）；只扫描一个 folder（UI NSOpenPanel 选目录；桥 folder path 校验 dir exists/non-dir/symlink? 目录本身不能 symlink? standardize/resolved 后检查；不遍历出 folder 外）。
- `classify`：源仅 kind linked/missing and !unsupported；候选按 `fileName` locale-insensitive case/Unicode 比较（`candidate.path.lastPathComponent` 与 `source.fileName`）归组；若无候选 → `.missing`/`no-candidate`；若候选数 > `maxCandidates` 截断但标 ambiguous；过滤有效候选（可读图片）：
  - 若恰好一个候选的 `sha256 == source.sha256` 且尺寸等于 source → `.matched`（即使同目录另有不同内容同名候选？若存在多个且仅一个 hash 匹配，选该匹配? 让用户知道有歧义? 规则：hash 精确匹配唯一 → matched；多个相同 hash 副本 → 选路径排序第一个，warning `multiple-identical-copies` 可记录? 简化：多个相同 hash 视为 matched 但 candidates 列表展示；取排序第一；若存在多个不同合格内容 → ambiguous);
  - 否则若无 hash 相同：若恰好一个候选且尺寸 == source.pixelWidth/height → `changed`（需要 acceptChanged；候选可应用；否则 preview 阻止）或若 `acceptChanged==false` still state changed/blocked message `changed-requires-accept`; 若多个尺寸相同候选 → `ambiguous`；若唯一候选但尺寸不符 → `invalid` code `dimension-mismatch`；不可读/无效图片 → `unreadable`/`invalid`；若无有效候选（0 可读）→ missing/invalid。
  - 如果源当前是 changed（文件仍在但 hash 不同）但用户扫描文件夹发现原 hash 匹配候选（旧内容）? Source `status` changed; plan can relink to matching original hash? `classify` accepts source current status and compares candidate hash to `source.sha256`; if exact match → matched (will restore original pixels); if candidate equals current existing linkedPath different hash → matched? current file hash differs from source hash; new candidate path may be same existing; classify changed if not hash equal; good. Only include rows for sources whose current `status` != .unchanged OR missing/unreadable OR changed? For linked source unchanged no need row. For missing/changed/unreadable include; for embedded skip; for spec layer unsupported? include row unsupported? maybe skip. Row currentStatus string from `LayerSourceCore.status` (unchanged/changed/missing/unreadable).
  - `acceptChanged=false`: plan rows `.changed` visible but apply will reject unless acceptChanged true (Service check); allow preview with changed rows marked need accept; `acceptChanged` maybe passed preview to label? Plan stores rows; apply takes acceptChanged bool and verifies.
- Plan in memory per session (or keyed sessionID) with expiry 10 min; contains folder path, rows; up to 200 rows; candidate path list; no candidate data bytes. Apply body `{session/file, planID, mappings:[{layerID,path}], acceptChanged?:bool, confirm:true?}`: require confirm? Editing doc with undo is reversible; existing smart commands don't require confirm? But `acceptChanged` explicit; for safety apply requires explicit mappings and maybe `confirm:true` if any accepted changed? Service can require `acceptChanged==true` when mapping row state changed (not `confirm`; mappings explicit enough; plan says acceptChanged flag). Let's require `confirm:true` for batch apply? Plan could require `confirm:true`; UI has Apply button/confirmation dialog showing changes; bridge tests need confirm. For consistency with batch services (B-11 etc) but image edits typically no confirm. Use **explicit mappings + acceptChanged** enough; UI Apply button; plan not require confirm for ordinary matched, only `acceptChanged` required for changed; for changed candidate UI toggle "Accept changed sources". Fine.
- Apply validation: plan exists/unexpired; for each mapping layerID exists in current document, source kind linked/missing, no textSpec/shapeSpec (otherwise `unsupported-layer`); path must be one of preview candidates in matching row and still exists regular file non-symlink; reload image/dimensions/hash; if candidate hash != source.sha256: require acceptChanged==true and dimensions equal source pixelWidth/Height; if candidate hash == original and dims equal -> matched; if dims mismatch reject `dimension-mismatch`; all mappings before any mutation; reject duplicate layer IDs/empty mappings `invalid-input`; if source row missing? compute fresh; load all CGImages into memory; then document method `applySourceRelinkBatch(_ updates: [(layerID: UUID, image: CGImage, source: LayerSource)], title: "Relink Linked Sources")`:
  - guard all layerIDs exist and source kinds eligible; push **one** full history snapshot (via `pushHistory` once; note `pushHistory` private but method inside document). For each update: `bitmaps[id]=image`; preserve `layers[index].source = LayerSourceCore.replacing(existing, with: newSource)`; keep layers' offset/scale/rotation/effects/masks/textSpec? unsupported mode already rejects specs; do not clear masks; do not alter active layer/selection; `compositeCache=nil`; `revision`? `commit()` once increments revision/replay? `commit` maybe just revision+? Need check `commit`; plan says call commit once (avoid multiple undo). Undo snapshot restores layers/bitmaps/masks/sources; verify undo returns status missing/changed and pixels.
  - New source creation: `LayerSourceCore.link(url:fileName? preserve original? For moved file same name; fileName = url.lastPathComponent or original? Existing single relink uses new URL lastPathComponent; use candidate lastPathComponent (same normalized name likely original case maybe candidate case); `pixelWidth/height` from loaded image; `LayerSourceCore.replacing(existing, with: linked)` preserves createdAt; bookmark+linkedPath updated; source kind linked.
  - Do not delete/rename source files; no write to metadata/project unless user saves later.
- UI: `ImageSourceRelinkSheet` opened from image editor Tools/File menu or Audit Sheet button `Relink Linked Sources…`; folder chooser; Scan button calls Service via session; table rows: layer name, file, current status, matched state/candidate, action checkbox (matched/changed allowed; ambiguous/missing/invalid disabled), acceptChanged toggle/caption; Apply button disabled until selected valid; after apply show result count and allow undo in editor; errors inline. If no linked sources → empty state. AX ids `image.sourceRelink.open`, `.sheet`, `.chooseFolder`, `.scan`, `.apply`, `.acceptChanged`, `.row.<layerID>`. Snapshot fixture `ImageSourceRelinkFixtureView` (`imagesourcerelink`) fixed rows all states, init.
- Bridge: `POST /image/project/sources/relink/preview` `{folder, session?, file?}` → `{ok:true, planID, expiresAt, folder, rows:[{layerID,layerName,fileName,currentStatus,state,candidates:[{path,width,height,sha256,bytes}],messageCode?}], truncated}`; errors `invalid-input`, `editor-not-open`, `folder-not-found`, `not-directory`, `scan-limit`? scanning limits mark truncated; `attempt-failed`; `POST /image/project/sources/relink/apply` `{planID, mappings:[{layerID, path}], acceptChanged?:bool, session?, file?}` → `{ok:true, applied:Int, layerIDs:[...], acceptedChanged:Int, warnings?}`/errors `plan-not-found`/`plan-expired`/`invalid-input`/`layer-not-found`/`unsupported-layer`/`candidate-not-in-plan`/`file-unreadable`/`dimension-mismatch`/`changed-not-accepted`/`apply-failed`。`ep`/routes/docs BRIDGE/MODULE-IMAGEPRO; bridge does not return source bytes/HTML.

### 7.4 状态机、真值表与错误码

| 源/候选场景 | 分类/结果 |
|---|---|
| embedded / 不变 linked | 不生成待处理行（或 skipped）；永不改 embedded |
| linked/missing 且有唯一候选同文件名、尺寸、sha256 | `matched`，可勾选应用 |
| 同上但多个副本相同 hash | `matched`（候选列表显示，取规范排序首项；可先选） |
| 唯一候选同文件名、同尺寸、不同 hash | `changed`；未 `acceptChanged` apply 拒绝；接受后应用并更新 sha256 |
| 唯一候选同文件名、不同尺寸 | `invalid`/`dimension-mismatch`，不可应用 |
| 多个不同内容候选同文件名 | `ambiguous`，需用户无法自动选 → 不应用（保留 row/candidates）；可用单层 relink 手动 |
| 0 候选/不可读/坏图 | `missing`/`unreadable`/`invalid`，不应用 |
| 候选文件是符号链接/隐藏/超深度/超 3000 | 扫描跳过/truncated；不自动应用 |
| plan 过期/已应用/文档变化 | `plan-expired`/`plan-not-found`/stale 校验失败 `candidate-not-in-plan`；零改 |
| 映射含重复 layerID / 空 | `invalid-input` |
| 图层带 textSpec/shapeSpec | `unsupported-layer`，不进入/不可应用 |
| 应用成功 | 全量更新，一步 undo；undo 恢复旧 source/bitmap/status；源文件哈希不变 |
| 候选与计划后文件被改/删除 | apply 重新加载/哈希校验失败 `file-unreadable`/`changed-after-plan`（可加 code；使用 `candidate-changed`），零改 |

**错误码**：`invalid-input`、`editor-not-open`、`folder-not-found`、`not-directory`、`plan-not-found`、`plan-expired`、`layer-not-found`、`unsupported-layer`、`candidate-not-in-plan`、`file-unreadable`、`dimension-mismatch`、`changed-not-accepted`、`candidate-changed`、`apply-failed`。统一错误格式；所有失败零修改（含当前文档 undo 不变）。

### 7.5 UI 线框

```
ImagePro · Relink Linked Sources
┌────────────────────────────────────────────────────────────────────────────┐
│ Folder: [/Volumes/Backup/Images      ] [Choose…] [Scan]                     │
│ 3 linked source(s) need attention · [x] Accept changed sources (same size)  │
│ [x] hero.png     layer "Hero"      missing → matched  /Backup/hero.png      │
│ [x] logo.png     layer "Logo"      changed → changed  /Backup/logo.png ⚠     │
│ [ ] banner.png   layer "Banner"    missing → ambiguous  (2 candidates)      │
│ [ ] icon.png     layer "Icon"      changed → invalid  (dimension mismatch)  │
│                                          [Apply 2 Relinks] [Close]           │
└────────────────────────────────────────────────────────────────────────────┘
```

- `ImageProjectAuditSheet`/editor 菜单入口；选中行仅 matched/changed（changed 需 acceptChanged）；扫描中/应用进度；应用后 state 关闭/留在 sheet 显示结果；错误内联；AX ids above。fixture `imagesourcerelink` 固定 rows/candidates。
- 三语；不新增工具名；无同步域。

### 7.6 性能与安全预算

- 扫描最多 3000 文件/深度 4；每个候选解码/哈希最多 50MB? 图像 source 大小本身可能大；限制单候选解码尺寸/沿用 `ImageTransforms.load`（必要时跳过过大图并标 unreadable）；扫描在后台 Task 执行，不阻塞主线程；preview 行 ≤200，候选每行 ≤8；apply 只在主线程加载选定图/更新 document（先后台校验? 可同步读取少量候选；如有需后台准备，控制主线程批量 <500ms/大图例外）。Plan 大图/大量候选需第0天测量。
- 安全：只读源文件/文件夹；不写/不删/不改权限；只读目录扫描不跟随 symlink 出界；文件名比较不区分大小写；路径必须在扫描 folder 内；不返回文件内容/图像字节；不触碰嵌入源/文本形状；应用后仅改内存文档（用户保存决定）；undo 恢复；无网络/无 Keychain/无同步。

### 7.7 实现拆解与验收矩阵

- **Core**：`ImageSourceRelinkCore.swift` 进 `tests/run.sh`；harness ≥20：同名大小写/Unicode、hash matched、changed 同尺寸、hash 相同多副本、多候选 ambiguous、尺寸不符、0候选、不可读、unsupported layer、scan 上限/深度/隐藏/symlink（纯逻辑输入可测分类/排序/截断）、plan expiry、mapping 校验/`changed-not-accepted`/候选不在 plan/候选改后 hash。
- **Service/Document/UI/桥**：`ImageSourceRelinkService` 文件夹枚举/图片加载/哈希/plan 内存/apply 校验；`ImageEditorDocument.applySourceRelinkBatch` 一次 pushHistory/commit；`ImageSourceRelinkSheet` + 菜单入口 + fixture + 三语/AX；`AutomationServer+ImageSourceRelink.swift` 2 端点 + `ep`/路由；`docs/BRIDGE.md`、`docs/MODULE-IMAGEPRO.md` 边界。
- **定向 E2E `image-source-relink`（目标 ≥18）**：用临时 PNG 创建带 2 linked 层（经由 `/image/edit smart link`）的编辑器会话；移动/改名源文件→`/image/project/audit` missing；在文件夹放候选；preview → rows state `matched`；apply 无 `acceptChanged` 对 changed 拒绝、正确应用后 `smartsource`/工程 audit 恢复 unchanged；再制造 changed 文件（同尺寸不同字节）→ preview changed、未 accept 拒绝、accept 应用；制造多候选 ambiguous → apply 拒绝；尺寸不符 invalid；源文件字节哈希前后不变；`/image/edit undo` 恢复应用前状态（source missing/changed、bitmap 回来）；无 editor/invalid folder 错误；快照 `imagesourcerelink` PNG；清理临时文件/session。
- **回归**：`image-link-e2e`（单层 smart relink/update）、`image-project-collect`、`image-project-health`、`image-project-save/history`、`image-brush-preset`、`image-export-integrity`；`tests/run.sh`；Debug 0 警告。
- **DoD**：Core/Service/Document/桥/UI/三语/AX/快照/文档；源/嵌入层不变；一次 undo；无新工具名/同步域；旧 `.desimage` manifest 解码不变。

### 7.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 批量替换错的源/破坏图层 | 精确文件名+尺寸+hash 分类；ambiguous/invalid 不自动应用；changed 显式 accept；全量校验后一次应用；E2E 校验像素/undo/源 hash |
| 大图扫描/哈希卡主线程 | 后台扫描+限制 3000/深度4/候选8；结果只存路径；apply 前再次校验；第0天测典型/大文件耗时，超预算降级同步/前台提示但整项不半交 |
| 纹理层/文字形状层规格丢失 | 仅处理无 textSpec/shapeSpec 的 linked/missing；unsupported-layer 拒绝；保留 masks/transform/effects |
| 候选在预览后被改/删 | apply 重新加载+hash/尺寸校验；失败零改；plan 10min 过期 |
| 兼容性/现有单层命令回归 | 不改 `smart` 单层命令；复用 LayerSourceCore/audit；跑 image-link/audit/collect 回归；失败可移除批量入口保留单层 |

---

## 8. ⑦ 办公 O-14：办公文档属性预览与脱敏副本（M）

### 8.1 用户场景

用户准备把 `.docx/.pptx/.xlsx` 发给外部/公开发布，文件里可能带有作者名、最后修改者、创建/修改时间、公司、经理、模板/超链接基础路径以及文档自定义属性（客户名/内部编号等）。当前预检只报告宏/嵌入/外链/修订等兼容特性，没有文档属性查看/清理；用户需要只读预览将要清理的字段，并“另存脱敏副本”（不修改原文件、不改正文/批注/修订），确认输出可打开且属性无残留。

### 8.2 现状依据（2026-12-19 `main`）

- **EXISTS**：`OfficePreflightCore/Service` 只读扫描 ZIP 部件/关键 XML，输出特性/诊断（宏/嵌入对象/外链/修订/内容控件/域/批注/图表/共享公式/条件格式/合并单元格/冻结窗格等）与 `scan-limit` 边界（`OfficePreflightCore.swift:114-260`、`OfficePreflightService.swift:20-87`）；`ArchiveKit.listZip/extractZip` 及 Office 补丁器已有 `zip` 重打包+`unzip -t` 模式（`DocxTextPatcher.swift:485-510` 等）；`PresentationReader` 只读取 `docProps/core.xml` 的 `dc:title`（`PresentationReader.swift:92-96`）；`OfficeBackupHistoryCore/Service` 管理 `.bak`/历史但仅针对编辑保存（`OfficeBackupHistoryService.swift`）；`DocumentViewerView` 有 Compatibility 按钮/Sheet。
- **MISSING**：无 `docProps/core.xml`、`docProps/app.xml`、`docProps/custom.xml` 的属性预览/脱敏清理；无 `OfficeMetadataCore/Service`/桥 `/documents/metadata/*`/Sheet/快照；`OfficePreflightCore` 不检查/不展示自定义属性；`DocumentViewerView` 无文档属性入口；无 E2E。测试仅有 office-preflight 等；无 fixture 检查属性残留。
- **边界**：只处理 OOXML 包中的文档属性部件，不改正文/批注/修订/宏/嵌入对象/媒体/外链内容；保持其它 ZIP 部件逐字节不变（除 docProps 替换/移除及对应关系/Content_Types/rels 必要更新）；仅 `.docx/.pptx/.xlsx`，旧 `.doc/.ppt/.xls`/加密/OLE 明确拒绝；输出必须新文件（不原地、不写 `.bak` 到源），失败清理临时文件。

### 8.3 设计契约

**Foundation-only `Features/Office/OfficeMetadataCore.swift`（进 harness）**

```swift
nonisolated enum OfficeMetadataCore {
    static let maxMetadataPartBytes = 256 * 1024
    static let maxParsedFields = 64
    static let maxCustomProperties = 64
    static let maxPropertyValueChars = 1024

    struct Field: Identifiable, Equatable, Sendable {
        var id: String { key }
        var key: String          // creator,lastModifiedBy,created,modified,revision,lastPrinted,keywords,category,contentStatus,title,subject,company,manager,hyperlinkBase,template,custom
        var label: String        // 本地化 label key/或 UI 用 switch key
        var valuePreview: String // 标准字段允许的短预览；自定义属性只显示名字列表
        var present: Bool
    }
    struct CustomProperty: Equatable, Sendable { var name: String; var valueLength: Int } // 不返回 value
    struct Snapshot: Equatable, Sendable {
        var kind: String          // docx/pptx/xlsx
        var fields: [Field]
        var customProperties: [CustomProperty]
        var hasPersonalMetadata: Bool
        var warnings: [String]    // e.g. custom-xml-present, rels-missing, malformed-part-skipped
    }
    struct SanitizeOptions: Equatable, Sendable {
        var keepTitle: Bool = true
        var keepSubject: Bool = true
    }
    enum Error: String, Error, Equatable, Sendable {
        case invalidInput = "invalid-input"
        case unsupportedType = "unsupported-type"
        case encryptedOrLegacy = "encrypted-or-legacy-format"
        case invalidPackage = "invalid-package"
        case metadataTooLarge = "metadata-too-large"
        case invalidOutput = "invalid-output"
        case outputExists = "output-exists"
        case writeFailed = "write-failed"
        case verificationFailed = "verification-failed"
    }

    static func parseCore(_ xml: String, kind: String) -> (fields: [Field], warnings: [String])
    static func parseApp(_ xml: String) -> (fields: [Field], warnings: [String])
    static func parseCustom(_ xml: String) -> (properties: [CustomProperty], warnings: [String])
    static func sanitizeCoreXML(_ xml: String, kind: String, options: SanitizeOptions) -> String
    static func sanitizeAppXML(_ xml: String) -> String
    static func validateOutput(source: URL, output: URL, overwrite: Bool) -> Result<URL, Error>
    static func stripElements(_ xml: String, tags: [String]) -> String // 保命名空间根/结构，无敏感字段
    static func isCustomOnlyRemoved(...) // 组装/校验辅助
}
```

- 属性字段：
  - **core.xml**：读取/清理 `dc:creator`、`cp:lastModifiedBy`、`dcterms:created`、`dcterms:modified`、`dcterms:lastPrinted`、`cp:keywords`、`cp:category`、`cp:contentStatus`、`dc:description`、`cp:revision`；保留 `dc:title`（若 keepTitle）/`dc:subject`（若 keepSubject）默认；清理 `identifier`/`language`? 只清个人/追踪字段；为稳定/隐私，清理列表固定 `creator,lastModifiedBy,created,modified,lastPrinted,revision,keywords,category,contentStatus,description`；保留 title/subject 可选；标准字段预览只显示截断原值（≤120 字符，用于 UI/本地桥；E2E 用哨兵值确认输出无残留，但桥 preview 返回 valuePreview——这是本地隐私走查用途，注意文档说明不写日志；或者为更谨慎，自定义属性不返回值，标准字段显示；可接受）。
  - **app.xml**：清理 `Company`、`Manager`、`HyperlinkBase`、`Template`、`Application`? 保留 `Application`/`AppVersion`/统计字段? 应用名不算个人，但可能泄露内部软件；清理 `Company/Manager/HyperlinkBase/Template`；`Application/AppVersion` 可保留（或可选清除? 规范固定清理上述 4 个 + 预览列出）。`AppVersion` 可能 profiling? 不承诺匿名化；明确边界。
  - **custom.xml**：预览只显示属性名列表（不返回值，避免 UI/桥泄密）；清理时**整个部件移除**（含 `_rels/.rels` 中指向 custom-properties 的关系与 `[Content_Types].xml` 中 Override）。若 custom.xml 不存在但关系存在/坏，warning/normalize。
  - **基础文档属性**：不承诺改动 ZIP 之外或数字签名有效性（若签名/加密/宏：preflight warnings；清理后签名必然失效，注明“输出不保留数字签名”；不执行宏；不修改宏/正文）。若输出含 macros，保留宏部件/关系（只改属性），warning `macros-preserved`（不宣称匿名化宏）。如用户只想要无元数据，可后续独立清宏；本版不删宏。
- **Service `Features/Office/OfficeMetadataService.swift` (`@MainActor enum`)**
  - `inspect(path:) -> [String: Any]`：校验文件存在/普通非 symlink；扩展名 kind `.docx/.pptx/.xlsx`，拒绝 legacy/OLE；`ArchiveKit.listZip` 失败 `invalid-package`；部件数/总大小沿用 preflight 上限（5000/100MB）；逐部件 `unsafeMemberPath`/isLink 拒绝；读取 docProps core/app/custom（大小 ≤256KB/part；超限 `metadata-too-large`）；用 XMLParser 或等价受控解析（Foundation XMLParser；禁止外部实体/网络）提取字段；返回 `{ok:true, path, kind, fields:[{key,present,valuePreview?}], customProperties:[{name,valueLength}], hasPersonalMetadata, warnings, readOnly:true}`；不返回正文/其他 ZIP 内容；**不写盘**；坏 XML → warning `malformed-core` 等但可仍 inspect 可用字段。
  - `sanitize(path:, output:, options:{keepTitle,keepSubject,...}, overwrite: Bool = false) -> [String: Any]`：
    1. `inspect` 同等源校验（复用 helper）；`validateOutput`: source/output 展开标准；output 不能是 source、`.bak` 路径、历史目录内；扩展名必须与 source 相同；父目录存在且为目录；output 不能是目录或 symlink；若存在且 `!overwrite` → `output-exists`；若 overwrite 仅允许普通文件（不跟随 symlink）。
    2. 解压到同父目录临时目录（`FileManager` 创建 temp dir + `ArchiveKit.extractZip` 到 temp；不写源目录之外的任意路径，校验成员路径；或逐条目读取/写 zip；采用现有 Office 模式：解压→改 XML→删除 custom→更新 rels/content types→重打包+`unzip -t`）。
    3. 重写 `docProps/core.xml`（存在则按 options 清字段，不存在则不凭空创建？若清除无变化可不写；保留原有 XML 根/namespace，deprecated字段用安全 XML 转义；可生成最小合法 coreProps 保留 title/subject），`docProps/app.xml` 清 4 字段（保留原有其他节点/统计），删除 `docProps/custom.xml` + `_rels/.rels` 对应 Relationship + `[Content_Types].xml` Override；其它所有 ZIP 条目保持原字节/路径（避免损坏）；重打包（`zip -q -r` 含条目，避免 `__MACOSX/.DS_Store`；`unzip -t -q` 校验）。
    4. `inspect` 输出副本确认 `hasPersonalMetadata == false`、保留 title 行为匹配、无 custom props、`ArchiveKit.listZip` 成功；失败清理输出/临时文件并返回 `verification-failed`；成功原子移动到 output（若 overwrite 用 `replaceItemAt`；新输出用 `moveItem` 同卷；父目录存在），返回 `{ok:true, output, kind, removedFields, removedCustomCount, keptTitle, bytes, sha256, warnings}`；**源文件哈希/mtime 不变**。
  - `preview` UI 可复用 `inspect` 返回的 snapshot；不包含正文。错误统一 `Error: code`.
- **UI**：
  - `DocumentViewerView`（docx/pptx/xlsx 打开时）新增 `Document Properties…` 按钮/菜单（与 Compatibility 并列），打开 `OfficeMetadataSheet(path:onDone?)`；Sheet 顶部文件/kind、说明“仅预览/清理文档属性；不改正文、批注、修订、宏”；字段列表（存在/不存在，标准字段值预览，custom 只显示名称列表/数量）+ warnings（macros、signed? malformed）；选项 `Keep title`/`Keep subject`；按钮 `Save Sanitized Copy…` 打开 NSSavePanel（默认 `<name>-sanitized.<ext>`，同目录/Downloads? 同目录或用户选；若已存在提示覆盖/另存）、`Close`；结果 inline；错误 inline；`OfficeMetadataSheet` 使用 AX ids `office.metadata.open`、`.sheet`、`.field.<key>`、`.keepTitle`、`.keepSubject`、`.save`、`.error`。
  - `OfficePreflightSheet` 可选入口 `Document Properties…`（同一 Sheet）? 不必须；主入口在 DocumentViewerView toolbar/⋯ 菜单，PDF 不适用；三语。
  - 离屏 fixture `OfficeMetadataFixtureView`（`officemetadata`）：固定 snapshot（core 6 字段、app company/manager、2 custom names、macro warning）与 sanitize 结果摘要，数据 init 备好，不读文件。
- **桥**：
  - `POST /documents/metadata/inspect` `{path}` → inspect JSON；错误码同 Service（`invalid-input`, `not-found`, `unsupported-type`, `encrypted-or-legacy-format`, `invalid-package`, `metadata-too-large`, `unreadable`? 使用 `not-found`/`invalid-package`；symlink 拒绝 `invalid-input`? 用 `invalid-input` 或 `unsupported-type`? 定义 stable `invalid-input`）。
  - `POST /documents/metadata/sanitize` `{path, output, overwrite?:bool, keepTitle?:bool, keepSubject?:bool}` → sanitize JSON；错误 `invalid-input`, `not-found`, `unsupported-type`, `encrypted-or-legacy-format`, `invalid-package`, `metadata-too-large`, `invalid-output`, `output-exists`, `write-failed`, `verification-failed`；`ep(...)`/routes；`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md` 更新。
  - 不新增 Agent 工具名；PDF metadata 不支持（明确只 docx/pptx/xlsx）。

### 8.4 状态机、真值表与错误码

| 场景 | 判定 | 结果 |
|---|---|---|
| docx/pptx/xlsx 含 creator/lastModifiedBy/company/custom | inspect 字段 present/custom names | 返回只读 snapshot；不写盘 |
| 无 docProps/core.xml 或 app.xml | 部件缺失 | fields 空/present false；sanitize 仍可成功（不创建无意义部件或保留缺失；无 custom 无删除） |
| custom.xml 存在且有 2 属性 | inspect custom names 2 | sanitize 删除 custom part + rels/Content-Type，输出 inspect custom 0 |
| malformed core XML | XML 解析失败 | inspect warning `malformed-core` 并尽量展示可读字段；sanitize 替换为安全最小 core（只保留 title/subject?）或拒绝？设计：sanitize 若 core.xml 不可解析且含未知内容，**拒绝 `invalid-package`** 避免破坏/丢信息；用户可先处理坏文件；测试明确 |
| 只改标题保留 title/subject | options | 输出 title/subject 仍在；个人字段全无；自定义属性无 |
| 输出等于源/`.bak`/历史目录/错扩展名/目录/symlink/缺父目录 | validateOutput | `invalid-output`，零写源 |
| 输出已存在无 overwrite | output-exists | 拒绝；overwrite 普通文件成功替换（替换后仍回读校验；失败保留旧输出? 原子写入 temp→replace 保证） |
| 源是 .doc/.ppt/.xls 或 OLE/加密 | inspect/sanitize | `encrypted-or-legacy-format` |
| 源损坏 ZIP/缺关键部件 | `ArchiveKit.listZip` 失败/非法路径 | `invalid-package`；零写 |
| 含宏/数字签名 | sanitize warnings `macros-preserved`/`signature-invalidated` | 属性清理成功，注明不执行宏/签名失效（不修改宏部件） |
| 属性部件 >256KB/部件超限 | `metadata-too-large` | 拒绝；不改源 |
| 输出回读仍有个人字段/custom/坏 zip | verificationFailed | 清理 temp/output，返回 `verification-failed`；源不变 |
| 重打包失败/临时写失败 | writeFailed | 清理临时；源/已有输出不变 |

**错误码**：`invalid-input`、`not-found`、`unsupported-type`、`encrypted-or-legacy-format`、`invalid-package`、`metadata-too-large`、`invalid-output`、`output-exists`、`write-failed`、`verification-failed`。所有失败 `{ok:false, code, error:"Error: <code>", message}` + 三语；零部分写。

### 8.5 UI 线框

```
Document Properties · report.docx
┌────────────────────────────────────────────────────────────────────────────┐
│ Document metadata only — body, comments, revisions and macros are untouched │
│ Personal metadata found: 6 field(s)                                         │
│  present  creator           “Alice”                                         │
│  present  lastModifiedBy    “Bob”                                           │
│  present  company           “Internal Co”                                   │
│  present  manager           “Carol”                                         │
│  present  created/modified  …                                               │
│  custom   2 propert(ies): project, customerCode  (values hidden)             │
│ Warnings: macros preserved · electronic signatures will not verify         │
│ [x] Keep title   [x] Keep subject                                           │
│                              [Save Sanitized Copy…] [Close]                 │
│ (result: Saved sanitized copy · 4 fields removed · 2 custom properties removed)│
└────────────────────────────────────────────────────────────────────────────┘
```

- `DocumentViewerView` 工具栏/菜单入口；`OfficeMetadataSheet` 列出字段/自定义名称/警告/选项/另存；NSSavePanel 选输出路径；覆盖已存在文件先确认（overwrite true）；错误内联；成功提示输出路径 + “源文件未修改”。AX ids above；三语。
- fixture `OfficeMetadataFixtureView` (`officemetadata`) fixed data。

### 8.6 性能与安全预算

- 文档属性 XML 读取 ≤256KB/part、部件/总包沿用 preflight 上限（5000/100MB）；解压/重打包是 Office 常规步骤，典型小文档 <500ms；大文档受 100MB 上限限制；临时目录同父目录保证原子 move/replace；输出 sha256 计算流式或一次性（≤100MB）。不常驻缓存/不扫描正文。
- 安全：只读源；不跟随 symlink/成员越界/绝对路径（ArchiveKit/zip 模式 + 校验）；XML 解析禁用外部实体/DTD/网络（Foundation XMLParser 默认无外部解析但显式 `shouldResolveExternalEntities=false`）；不执行宏/不打开 Office；不记录属性值到日志（只记字段 key/计数/错误 code）；自定义值不返回桥/UI（只显示名称/长度）；输出新文件，不覆盖源/`.bak`/历史；错误/临时清理；不宣称清除正文/批注/修订中的隐私或数字签名有效性（警告）。

### 8.7 实现拆解与验收矩阵

- **Core**：`OfficeMetadataCore.swift` 进 `tests/run.sh`；harness ≥22：core/app/custom 解析（命名空间/缺字段/多语言/自定义名称/非法 XML/超长）、sanitizeXML 清除指定字段+保留 title/subject/其他节点、转义、custom 删除/保留策略、output 路径校验（source/`.bak`/历史目录/错扩展/目录/symlink/父不存在/overwrite）、错误码真值、未知/空 XML 安全行为。
- **Service/UI/桥**：`OfficeMetadataService.inspect/sanitize`（解包/重写/rels+Content_Types 清理/重打包/`unzip -t`/回读）；`DocumentViewerView` 入口 + `OfficeMetadataSheet` + fixture；`AutomationServer+OfficeMetadata.swift` 2 端点 + `ep`/routes；`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`；三语/AX。
- **定向 E2E `office-metadata-sanitize`（目标 ≥18）**：用最小/真实临时 docx/pptx/xlsx 夹具（ZIP 写入 core/app/custom 及 rels；可用 Python 现场造最小 OOXML/ZIP）：
  - inspect 返回个人字段/custom 名称而不泄漏 custom 值（置哨兵值并断言 bridge JSON 不含自定义 value）；只读 source hash/mtime 不变；
  - sanitize 输出新文件：ZIP 可读、`unzip -t` 成功、`inspect` 输出 hasPersonalMetadata false/custom 0/title 保留按选项；输出原始 bytes 不含哨兵作者/公司/自定义值；源文件字节/mtime 完全相同；
  - 输出等于源/`.bak`/错扩展/目录/symlink/缺父目录 → `invalid-output`；已存在无 overwrite `output-exists`，overwrite true 成功；缺参数/非法类型/legacy/加密/OLE/坏 zip 各错误；坏 core XML 拒绝不改；宏文档保留宏部件+warning；
  - 快照 `officemetadata` PNG；清理临时文件。
- **回归**：`office-preflight`、`office-backup-history-manage`、`docx-edit`、`pptx-edit`、`spreadsheet-writeback`、`docx-textbox`/`pptx-slides` 等 Office 套件（按改动面）；`tests/run.sh`；Debug 0 警告。
- **DoD**：Core/Service/UI/桥/三语/AX/快照/文档；只改 docProps + rels/content types；源不改、输出新文件、失败零残留；不新增工具名/同步域/PDF 支持。

### 8.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 重打包破坏复杂 Office 文件 | 只替换 docProps/自定义关系 + Content_Types，其他条目原字节复制；`unzip -t` + 回读 inspect；用真实/复杂夹具；失败清理不改源；必要时退回只读 inspect 并整项顺延 |
| 删除 custom 关系不彻底/遗留 Content_Types | Core 测试多种 rels 命名/无 rels；输出 inspect 确认 custom 0 + ZIP 校验；E2E 哨兵 bytes 扫描 |
| XML 解析/重写丢 title/subject 或破坏命名空间 | 受控正则/元素修改保留根/命名空间；harness 覆盖 namespace/多语言/转义；malformed core 拒绝而非硬写 |
| 输出覆盖已有文件/符号链接穿越 | validateOutput 拒绝 symlink/目录/错误路径；temp 同目录+原子移动/替换；overwrite 仅普通文件 |
| 用户误以为清除了正文/批注/修订/签名 | UI/文档/警告明确“仅文档属性，不清理正文/批注/修订，签名将失效”；不宣称完整匿名化 |

---

## 9. 跨条目契约与工程约定

### 9.1 新增/变更共享文件与拆分

- **Foundation-only Core 进 harness**：`PromotionCadenceCore.swift`、`WebAppManifestUpdateCore.swift`、`AgentConversationCodec.swift`（扩展）、`DPPSelectorHealthCore.swift`、`ResidentQueueDedupeCore.swift`、`VideoProjectSaveCore.swift`、`ImageSourceRelinkCore.swift`、`OfficeMetadataCore.swift`；全部加入 `tests/run.sh` SOURCES，用例加到 `tests/main.swift`；每个 Core 不 import AppKit/WebKit/SwiftUI（必要 CryptoKit/Foundation 允许，按项目先例）。
- **Store/Service 共享**：`WebAppStore.swift`、`DPPAdapterStore.swift`（仅替换/恢复/删除清理 hook）、`ResidentQueueStore.swift`（Entry encode/decode 兼容/k 参数）、`AgentSessionStore.swift`/`AgentConversationCodec.swift`、`VideoEditorStore.swift`、`ImageEditorDocument.swift`/`ImageSession`、`PromotionPublicationStore.swift`/`PromotionPublicationAttempt.swift`、`AutomationServer.swift`+各 `AutomationServer+*.swift`。
- **注册与静态门**：新桥端点全部 `ep(...)` 登记 + 路由，`docs/BRIDGE.md` 同步；新增 E2E 登记 `tests/targeted.json`（新建 area 名：`promotion-cadence`、`webapp-manifest-update`、`agent-json` 更新已有? 新 `agent-archive-json` 或更新 agent-json；`dpp-selector-health`、`resident-queue-dedupe`、`video-project-save-history`、`image-source-relink`、`office-metadata-sanitize`）；不新增 Agent 工具名/不改 agent-eval；`tests/check-routes.py` 等静态门过。
- **持久化兼容**：所有新增可选字段手写 `decodeIfPresent`/`encodeIfPresent`；`promotion.cadence.local`、WebApp history、DPP selector health、Video save history、queue Entry 均带 schema version/损坏处理；不新建同步域、不改 `PromotionAccount`/`Profile`/sync schema/sidecar Rust。
- **错误与文案**：所有新桥错误统一 `{ok:false, code, error:"Error: <code>", message}`；`Error: ` 前缀只给工具/桥文本，Core 错误码为稳定 ASCII；三语 `Localizable.xcstrings` 补齐（按既有 `l10n_add.py` 方式，不合并仅标点不同键）；AX ids/HTML离线快照注册 `panelSnapshot` fixture，数据在 init 备好，不依赖前台/网络。
- **数据安全**：不把 prompt/页面文本/输入值/Cookie/密钥写入新证据/日志/导出；新历史/备份仅本地文件；覆写前备份/临时文件+回读；输出另存类必须新文件且不改为覆盖源；读取路径展开/存根/符号链接/越界校验；用户既有文件零触碰。所有实现遵守 AGENTS「通用编码红线」：`let` 未变异、`.fragmentsAllowed` 若 JSONSerialization 标量、错误类型不用 `Result<_, String>`、清理临时文件。

### 9.2 性能预算汇总

| 条目 | 预算（普通样本） | 上限/测量 |
|---|---|---|
| P-13 | preview/evaluate <2ms；写策略 <20ms | attempts ≤100；策略文件 ≤128KB；第 0 天测 100 条 |
| B-12 | check 依赖网络 5s/1MB+2MB/icon；apply/history <150ms | plan 最多 1/app，icon ≤2MB，history ≤3；无自动轮询 |
| A-12 | 20MB/5000 条 codec 既有量级；remap 线性 | 20MB/5000（live+archive）；内存峰值复核 |
| F-12 | preview 不变 + 记录 <2ms/写 <10ms | 10 条/adapter，200 targets，256KB JSON |
| W-13 | decide <1ms；enqueue 原写盘不增 | 50 全局/5 来源；key ≤128 |
| V-13 | 典型 `.dtl` <200ms；64MB 上限 | 3 历史+`.bak`；第 0 天测 64MB/IO |
| I-12 | 后台扫描 ≤3000文件/4层；preview 行 ≤200/候选8 | 主线程 apply 仅选定图片；第 0 天测大图/多文件 |
| O-14 | 属性读取 ≤256KB/part；sanitize 典型 <500ms | 包 ≤100MB/5000 parts；复用 Office 范围 |

### 9.3 静态/文档矩阵

- 新增/变更活跃文档：`docs/BRIDGE.md`（全部新端点 + 错误码 + 边界速记）、`docs/ARCHITECTURE-DECISIONS.md`（新规则：P-13 本地发布配额/不冒充平台；B-12 manifest 更新无 cookie/历史回滚；A-12 v2 归档边界；F-12 selector health 脱敏/指纹失效；W-13 pending 去重边界；V-13 保存事务/备份；I-12 批量重链；O-14 属性脱敏边界）、`docs/OPERATIONS-PUBLICATION-PIPELINE.md`/`OPERATIONS-ACCOUNT-SYSTEM.md`、`docs/MODULE-VIDEOPRO.md`、`docs/MODULE-IMAGEPRO.md`、`docs/OFFICE-SUPPORT.md`；`AGENTS.md` 仅在发现通用规则时收口（当前不新增红线，只保留索引）。
- Analysis 报告原文不改写，实施/收口只在原文末尾追加 “后续结论（v0.9.41 …）”链至规划 §15/§14；`ROADMAP-BACKLOG.md` 状态从 `已纳入 v0.9.41 规划` 更新到 `已交付（提交/规划链接）`，新增候补记录；`ROADMAP.md`/`README.md` 更新下一版状态。

---

## 10. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 10.1 五维证据（每项按此验收，不只看 UI/字段）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常/恢复 |
|---|---|---|---|---|---|
| P-13 | 账号级策略 set/clear + 范围校验 | create + approve 双闸门，attempts 重读 | 配额/用量/next allowed/错误原因 | 策略本地 JSON 重开保留 | 过期/快照/取消/未知/损坏 fail-closed/reset |
| B-12 | check/apply/history/restore 端点与 UI | 无 cookie fetch→diff→confirm→WebAppStore+icon | 变化/风险/图标/历史列表 | app 字段/图标/历史重开保留 | 过期/stale/坏图标/坏条目/清理 |
| A-12 | v2 export/import 选项/格式 | export 分离→remap→archive 写盘→load | live/archive 计数/usage/导出 | 归档伴生文件重开保留 | v1 兼容/坏 JSON/超限/写失败零残留 |
| F-12 | selector-health GET/clear + Studio 触发 | 已装 fingerprint 匹配才记录 | counts/targets/stale/历史 | JSON 重开保留 | 坏文件告警/替换清理/未安装不写 |
| W-13 | sourceKey/dedupeKey 入队 | Runner 自动生成+decide；暂停/满语义不变 | 队列计数/重复错误/UI 来源 | 队列 JSON 旧新兼容 | 取消后重入/满队列/损坏/恢复 |
| V-13 | save/backups/restore | 事务保存/轮换/恢复 | 保存错误/备份列表/恢复 | `.bak`/history 重开列表 | 损坏目标/写失败/回读失败/无效备份 |
| I-12 | preview/apply relink | 扫描→分类→全量校验→一次 undo | rows 状态/候选/apply 结果 | 文档 sources/undo/源文件不变 | 歧义/变化/过期/尺寸/不支持层 |
| O-14 | inspect/sanitize | docProps 解析→脱敏副本→ZIP 校验 | 属性预览/结果/警告 | 输出重开 inspect 无个人属性 | 坏 XML/输出冲突/不可写/宏/签名说明 |

### 10.2 定向 E2E 与回归矩阵（目标数；落地实测回填）

| 条目 | 新/更新定向 E2E | 直接回归 | Harness ≥ |
|---|---|---|---|
| P-13 | `promotion-cadence` ≥18 | `promotion-publication` 40、`promotion-receipt-revocation` 18、`promotion-sessions`、`promotion-accounts`、`promotion-calendar-conflicts`、`promotion-readiness` | 20 |
| B-12 | `webapp-manifest-update` ≥18 | `webapp-manifest` 11、`webapp-window` 27、`webapp-notifications`、`webapp-launcher` | 18 |
| A-12 | `agent-json` 扩展/新增 archive JSON ≥16 | `context-continuity`、`zombie-repro`（如适用）、`agent-json` 旧 v1 | 12 |
| F-12 | `dpp-selector-health` ≥16 | `dpp-studio-preview`、`dpp-studio-trial`、`dpp-studio-execution`、`dpp-studio-receipt-history`、`dpp-adapter-history`、`dpp-adapter-history-diff` | 14 |
| W-13 | `resident-queue-dedupe` ≥15 | `resident-queue`、`resident-queue-control`、`resident-queue-pause`、`resident-queue-order`、`resident-queue-takeover`、`task-run-history`、`task-run-archive` | 12 |
| V-13 | `video-project-save-history` ≥18 | `video-project-pack`、`video-project-relink`、`video-lut-health`、`video-channel-export`、`video-parity`、`video-preview-lifecycle`、`video-mix-snapshots` | 16 |
| I-12 | `image-source-relink` ≥18 | `image-link-e2e`（单层）、`image-project-collect`、`image-project-health`、`image-project-save`、`image-project-history`、`image-export-integrity` | 20 |
| O-14 | `office-metadata-sanitize` ≥18 | `office-preflight`、`office-backup-history-manage`、`docx-edit`、`pptx-edit`、`spreadsheet-writeback`、`docx-textbox`、`pptx-slides` | 22 |

- 所有 E2E 自动/封闭/后台（`--no-activate` 不需前台），假端点在 `try/finally` 清理（`pgrep fake_|eval-fixture` 核验），不碰 `/Applications/Desire.app`、不触碰用户偏好（`aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`）；环境不满足退出码 3 不算通过也不失败；重启/安装版/真实平台 L3/L4 不在自动门禁。
- 发版默认闸门：`release-gates.sh 0.9.41`（增量 Release 0 警告记录 + smoke 48/48）；不默认跑 190/agent-eval/perf（本版不改 Agent 回合执行/审批/污点/WebView 容器/启动；P-13 仅发布计划/审批前置 guard，按需可点名 `promotion-*` 回归；若实现中触达 Agent 回合/审批核心或启动路径，按 §4.2 改为点名）。

### 10.3 第 0 天 Go/No-Go（编码前最小验证，失败则裁剪/顺延并记录）

| 条目 | 第 0 天检查（本地/只读/临时） | Go 条件 | No-Go 处置 |
|---|---|---|---|
| P-13 | 核对 `PromotionPublicationAttempt` 旧 journal 可解码、attempt 状态与 `submittedAt` 接线点；写 Core 边界夹具（时间/未知/损坏配置） | 旧 journal 兼容、create/approve 两处可在锁内重读并有零 POST 注入 | 若 approve 锁/状态机接线风险过大，先交 preview/plan guard + 记录审批 guard 差异，不半交 |
| B-12 | 本地 server 抓 manifest（同源/相对 URL/重定向/Cookie 空）；`WebAppStore` 字段更新不破共享资料；图标写/读 | 无 cookie fetch 成功且 stale/confirm 可测；旧 WebApp JSON 可解码 | 若 launcher 刷新不可控，保留字段/icon 更新 + warning，launcher 后续刷新；整项不裁 |
| A-12 | 构造 v1/v2 JSON（含 archive/quote/tool/ledger）；验证 new id archive 文件写入/重开读取、旧 v1 导入不回归 | remap/总数/错误、归档写盘与清理可测 | 若 archive 写盘无法同步确认，先用现有 `DiskStore.saveWithBackup`+flush 并记录风险；不改导出为不兼容 v2 前先确认测试覆盖 |
| F-12 | 核对已装 adapter fingerprint 与 preview 结果可匹配；替换/恢复/删除 hook 是否集中 | 仅已装匹配记录；替换后清空可验证；页面哨兵不泄漏 | 若 store hook 分散不可靠，降级仅记录/展示本次 Studio 内存快照、标注不持久化；不半交持久化 |
| W-13 | 核对 BackgroundAgentRunner 所有入队点与既有测试（暂停/满50/排序/取消/claim）；Entry 旧 JSON 可解码 | 无 key 旧行为不变；新 key 去重/来源 cap 可注入 | 若自动 key 影响现有任务链/重试不可控，先只暴露显式 key + 桥/模拟，默认 Runner 自动 key 延后（记录偏差），不破坏旧流程 |
| V-13 | 测量 `.dtl` encode/decode/临时写/历史复制；验证 `replaceItemAt`/回滚在 root/临时盘可用 | 典型 <200ms、失败回滚与恢复加载可测；草稿不丢 | 若替换原子性/性能不达标，先做 `.bak`+简单临时写+校验（不做 3 代复制）并记录裁剪；不交无校验的写盘 |
| I-12 | 测 3000 文件扫描/大图加载/哈希耗时；验证 `ImageEditorDocument` 一次 pushHistory/恢复/`commit` 行为 | 扫描不阻塞、undo 一步恢复、候选分类可测 | 若 3000/大图超时，降低扫描上限/改后台串行并在桥分页预览（记录偏差）；不自动选歧义 |
| O-14 | 最小 OOXML ZIP 改造 + `zip` 重打包/`unzip -t`/XMLParser 解析；检查 rels/Content_Types 变体 | 输出可回读且 sentinel 无残留、源不变、所有错误分支可测 | 若重打包不能稳定保真，先只交付只读 inspect/预览（不写清理）并记录“清理功能顺延”，不半交破坏文件 |

## 11. 批次、依赖与提交顺序（用户说「按默认开始」后）

1. **批 A（旗舰/高风险安全）**：P-13（Core/Store/Service/Publication guard/桥/Sheet/E2E）+ 0-day 核验。独立提交。
2. **批 B（文件/版本恢复）**：V-13（视频保存事务/备份/恢复）与 B-12（WebApp manifest 更新/历史）；可并行设计但顺序提交、各自独立构建/测试。共享 WebApp/Video store 改动分文件拆分。
3. **批 C（项目/数据迁移）**：I-12（图像批量重链）、A-12（会话 JSON v2）、O-14（Office 属性脱敏副本）；各自独立 Core→E2E；互不共享核心。
4. **批 D（自动化/融合护栏）**：W-13（队列去重）、F-12（DPP selector health）。
5. **收口**：八项各自的回归、本地化三语、CHANGELOG `[Unreleased]` 8 条、What's New 0.9.41 ≥3 条三语、规划 §14 实施记录/§14.1 交付矩阵、`ROADMAP-BACKLOG` 状态、活跃文档（BRIDGE/ARCHITECTURE-DECISIONS/OPERATIONS/MODULE/OFFICE-SUPPORT）、静态门（routes/conventions/targeted/ignored/action-surface）、Debug 构建 0 警告；每项独立提交；未获「发」前不推送/不发版。
- 共享文件拆分：`PromotionPublicationAttempt/Store`、`AgentConversationCodec/SessionStore`、`ResidentQueueStore/BackgroundAgentRunner`、`WebAppStore/WebAppManifestService`、`VideoEditorStore/VideoProCommands/MultiTrackEditorView`、`ImageEditorCommands/Document/ImageProjectAuditSheet`、`AutomationServer.swift` 路由/ep、`Localizable.xcstrings` 按项 hunk；不要等最后一次性提交大杂烩。
- 依赖关系：P-13 无跨项依赖；B-12 依赖 WebAppManifestService（已存在）；A-12 依赖 AgentConversationCodec/Store（已存在）；F-12 依赖 DPPStudioValidationCore fingerprint/PreviewService（已存在）；W-13 依赖 ResidentQueueStore/Runner（已存在）；V-13 依赖 TimelineCore.Project/VideoEditorDraft（已存在）；I-12 依赖 LayerSourceCore/ImageEditorDocument/ImageEditorSession（已存在）；O-14 依赖 ArchiveKit/OfficePreflightCore 限制方案（已存在）。不新增跨项共享底层库，不引入通用框架。

## 12. 开放问题、风险登记与候补池

### 12.1 开放问题（不阻塞默认实现，见 §14 记录决定）

- P-13 是否给新账号默认启用 5/20/30 策略（默认不启用，用户自行 set；本稿默认按不预填）。
- B-12 是否需要 app 行“有更新”徽标轮询（不做自动网络检查；只手动）。
- A-12 是否需要“兼容 v1 导出”开关（默认只 v2；旧版明确拒读）。
- F-12 是否要把 selector health 展示为设置页常驻徽标（默认 Studio 预览区 + 适配器行入口；不新增后台轮询）。
- W-13 来源 pending cap 值 5 是否可配置（固定 5，硬上限；不做设置页避免扩散）。
- O-14 是否支持清除批注/修订/宏选项（本版固定只文档属性；后续独立项）。
- V-13 恢复后是否保留一步 undo（先按默认清 undo，pre-restore 历史可回滚；第 0 天若易保留则保留）。

### 12.2 风险总表

| 风险 | 影响 | 缓解/回退 |
|---|---|---|
| 八项同时做导致共享文件冲突 | 构建/提交混乱 | 固定批次/独立提交/hunk 拆分；先批 A/B/C/D 串行；0-day 不通过整项顺延 |
| 新 guard 误拦现有发布/任务 | 业务中断 | P-13 未配置零行为变化；W-13 无 key 零行为变化；新增 key 仅 Runner 指定来源；E2E/回归覆盖旧流程；可移除自动 key 回退 |
| 迁移/导出版本破坏兼容 | 旧数据/旧客户端读不了 | 新字段 Optional + 手工 decodeIfPresent；v1 导入保留；v2 明确版本拒绝；历史/队列/证据损坏隔离 |
| 备份/恢复/另存半成品或损坏文件 | 数据损坏 | 临时文件+回读/`unzip -t`+原子替换；失败回滚/清理；源不覆盖；E2E 故障注入 |
| 证据/导出泄露敏感内容 | 隐私 | 字段白名单与脱敏；不存页面文本/值/rect/完整 URL；custom 值不返回；日志不写正文/属性值；E2E 哨兵扫描 |
| 新 UI/桥登记漏 | 运行时静默失败/静态门红 | 每项实现后更新 `ep`/routes/BRIDGE/targeted/SOURCES/本地化；最终静态门/快照全过 |

### 12.3 候补池/未取合理候选（不丢弃）

- 保留在 `docs/ROADMAP-BACKLOG.md` 的未取合理候选：B-12+ 之后的过滤订阅更新回滚/规则历史、扩展更新回滚与权限审计；A-12+ 的技能使用效果/模型档案健康、审批历史导出；F-12+ 的适配器自动修复建议/选择器候选推荐、DPP Studio 导入导出自包含审核包；W-13+ 的后台作业历史导出清理、工作流步骤断点续跑；V-13+ 的混音方案跨项目、素材代理清理策略；I-12+ 的笔刷/文字预设扩展与 HDR/RAW 独立 spike；O-14+ 的批注/修订/宏清理、PDF 文档属性；P-13+ 的按渠道/跨设备配额、官方 Connector 授权与团队角色。分析报告（`OPERATIONS-*`、`ANALYSIS-*`、`IMPROVEMENT-*`）中未取合理建议继续作为后续排期参考，不因本版未选而丢弃。

## 13. 规划检查记录（2026-12-19）

- 已按 `docs/VERSION-PLANNING.md` §3 核对：八主题全覆盖（每主题一项）；范围守卫/裁顺序/默认决策/开放问题/可选轨道/验证矩阵/第 0 天 Go-NoGo/候补池齐全；每项含用户场景、源码证据（file:line）、设计契约、状态/真值/错误码、UI 线框、性能安全预算、实现拆解/验收矩阵、风险回退、依赖。
- 源码复核基准：`main` `2bb1be48`（v0.9.40 已发版）。证据链接与行号以当前 `main` 为准；进入实施前按类型/API/字符串再次 grep 复核（行号会漂移）。
- 只改规划/索引文档；未改产品代码、未构建、未跑测试、未推送、未发版；`git diff --check` 通过（提交前复核）；本次不改历史规划稿/分析报告原文，新增本稿并在索引/候补池标注规划状态。

## 14. 实施记录（2026-12-19，已按默认开工，待用户说「发」）

> **状态**：八主题八项已在 `feat/v0.9.41` 分支（基线 `main` `357be6f2`，v0.9.40 已发版）完成实施、定向 E2E、相关回归、harness 与 Debug 构建（0 警告），每项独立提交；**未推送、未跑 Release 闸门、未发版**，等用户明确说「发」后按 §15 与 `docs/VERSION-PLANNING.md` 走本地双架构 Apple Development 签名流程。
>
> **提交**：规划 `23a90f69`；P-13 `32faf1cf`、B-12 `357be6f2`、A-12 `1c326d91`、F-12 `e37a2fc0`、W-13 `ffea7011` + 测试补全 `53c86aa6`、V-13 `e2c72813`、I-12 `2257ef1a`、O-14 `672fc612`；W-13 测试补全与收口文档单独提交。共享文件（`AutomationServer.swift`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`docs/BRIDGE.md`、`docs/ARCHITECTURE-DECISIONS.md`）按项拆 hunk 提交；每项提交含自身 Core/Service/UI/桥/本地化/定向 E2E/文档。

### 14.1 交付矩阵（实际结果）

| 条目 | 提交 | 实际交付 | 定向 E2E 实测 | 相关回归实测 |
|---|---|---|---|---|
| P-13 | `32faf1cf` | `PromotionCadenceCore/Store/Service/Sheet`；`GET/POST /promotion/cadence`；`create`/`approveAndSubmit` 双闸门（被拦返回 `cadence` 或 `invalidated` 零页面/零 POST）；`promotioncadence` 快照 | `promotion-cadence` **41/41** | `promotion-publication`、`promotion-receipt-revocation`、`promotion-sessions`、`promotion-accounts`、`promotion-calendar-conflicts`、`promotion-readiness` 全过 |
| B-12 | `357be6f2` | `WebAppManifestUpdateCore/Service` + 历史 Store/Sheet；无 Cookie manifest 抓取与稳定 diff；确认应用/恢复、3 代历史含图标；`webappmanifestupdate` 快照 | `webapp-manifest-update` **33/33** | `webapp-manifest` 11/11、`webapp-window` 27/27、`webapp-launcher` 17/17、`webapp-notifications` 8/8 |
| A-12 | `1c326d91` | `desire-conversation/2` live/archive/compactedUsage 分离；跨 live+archive 全量重映射；导入伴生归档先校验写入、失败清理；兼容 v1 | `agent-json` **35/35** | `context-continuity` 24/24 |
| F-12 | `e37a2fc0` | `DPPSelectorHealthCore/Store/Sheet` + 桥；仅显式预览与已安装适配器规范指纹一致时记录脱敏证据；每适配器 ≤10/30 天；替换/恢复/删除清空；损坏仅告警 | `dpp-selector-health` **22/22** | `dpp-studio-preview`、`dpp-studio-trial`、`dpp-studio-execution`、`dpp-studio-receipt-history`、`dpp-adapter-history` 20/20、`dpp-adapter-history-diff` 25/25 全过 |
| W-13 | `ffea7011` + `53c86aa6` | `ResidentQueueDedupeCore`；`Entry` 可选 sourceKey/dedupeKey 兼容旧 JSON；pending 去重/全局 50/来源 5 判定顺序；Runner 后台来源默认键；队列 UI/桥计数 | `resident-queue-dedupe` **15/15**（补全容量/行字段断言后） | `resident-queue`、`resident-queue-control`、`resident-queue-pause`、`resident-queue-order` 15/15、`resident-queue-takeover` 12/12 全过 |
| V-13 | `e2c72813` | `VideoProjectSaveCore/Service/Sheet`；保存事务临时写+回读+`.bak`/3 代历史轮换；损坏目标保护与 `allowReplaceCorrupt`；备份列表/确认恢复/pre-restore/编辑器重载 | `video-project-save-history` **29/29** | `video-project-pack`、`video-project-relink`、`video-lut-health`、`video-channel-export`、`video-parity`、`video-preview-lifecycle`、`video-mix-snapshots` 全过 |
| I-12 | `2257ef1a` | `ImageSourceRelinkCore/Service/Sheet`；文件夹扫描同名+尺寸+哈希分类；`acceptChanged` 与 apply 前哈希/尺寸复核；一次性批量应用一步 undo；源文件只读 | `image-source-relink` **21/21** | `image-link`、`image-project-collect`、`image-project-save`、`image-project-history`、`image-export-integrity` 全过 |
| O-14 | `672fc612` | `OfficeMetadataCore/Service/Sheet`；只读属性预览（自定义值不回传）；脱敏副本清 core/app/custom 及 rels/Content_Types、保留 title/subject/正文/批注/修订/宏；临时重打包+`unzip -t`+回读校验；源不改 | `office-metadata-sanitize` **22/22** | `office-preflight`、`office-backup-history-manage`、`docx-edit`、`pptx-edit`、`spreadsheet-writeback`、`docx-textbox`、`pptx-slides` 23/23 全过 |

### 14.2 实现决定与偏差记录

- **F-12 指纹规范**：`DPPAdapter.decode` 加载时会给 `protocolBody.warnings` 附加来源戳 `adapter: <name>`；桥里提交的原始协议体没有该戳，直接比较会误判 mismatch。`DPPSelectorHealthCore.canonicalFingerprint` 仅在健康证据比较与 `fresh/stale` 判定中忽略该来源戳（保留真实 warnings 差异），适配器历史/已验证指纹语义不变；E2E 覆盖原始桥指纹与已安装适配器一致、指纹不符仍不记录。
- **W-13 来源上限**：固定 pending 5，不做设置页；`interactive` 调用默认无键保持旧并发语义；只对 pending 队列去重，不声称阻止运行中重复。
- **V-13 恢复**：恢复成功加载编辑器并清草稿；当前撤销栈按默认不保留一步，当前版本已先存为 `pre-restore` 历史可再回滚（符合 §0.4 默认）。
- **B-12 检查**：只做手动检查，不新增后台轮询/通知；相对 `startURL` manifest 以 manifest URL 为基准解析。
- **A-12 导入**：归档写失败返回错误并清理新会话/残留归档，不静默降级为纯 live；v1 保持旧语义不静默升级。
- **O-14 输出**：失败清理临时目录/临时包，源文件与 `.bak`/历史永不覆盖；两处检查器 bug 已在实施期修复（归档成员大小写比较、`kind` 返回扩展名而非去尾字符）。
- **开放问题**：按 §0.3 默认处理，未新增同步域/工具名/Rust 提取器；未触碰 `/Applications/Desire.app`、App Sandbox、真实发布/登录。

### 14.3 验证与收尾

- 定向 E2E：八项新套件全部通过（数字见 §14.1）；相关回归按 §10.2 列表实跑全过（WebApp 通知在独立实例单跑通过，避免 launcher 重启实例干扰）。
- `tests/run.sh`：**9068 项，失败 0 项**（新增 Core 全部进 `SOURCES` + `tests/main.swift`；含 F-12 canonical fingerprint、W-13 queue dedupe、V-13 save format/prune、I-12 relink classification、O-14 metadata parse/sanitize 断言）。
- 静态门：约定巡检 1794 文件零违规；本地化覆盖 **9739 键**（三语齐全、无死键）；本地化格式串 1157 键 0 问题；定向登记表 340 改动面全有效；What's New **47** 个版本记录最新 **0.9.41**（0.9.41 四条亮点，校验脚本通过）。
- Debug 构建：`xcodebuild ... -configuration Debug build CODE_SIGNING_ALLOWED=NO` 成功、**0 警告**（实施期与收口后再验证；未跑 Release 构建，闸门留待用户说「发」）。
- 清理：测试使用封闭实例/临时目录，未触碰用户真实偏好与 `/Applications/Desire.app`；结束时无残留 dev/fake 进程与监听。
- 收口文档：`CHANGELOG` `[Unreleased]` 8 条、`WhatsNewCatalog` 0.9.41 四条三语、本稿 §14、`ROADMAP.md`/`README.md`/`ROADMAP-BACKLOG.md`/`AGENT-HISTORY.md`、模块专章（MODULE-VIDEOPRO/MODULE-IMAGEPRO/OFFICE-SUPPORT）已回填；未推送、未发版。


## 15. 发版记录（2026-12-19，用户「发」）

- 用户明确说「发」。`feat/v0.9.41`（`1c789f1e`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.41` 在 main 提交回执 **`2d2b85ae`**（针对 `1c789f1e`：`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped）。
- `scripts/release.sh 0.9.41`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）创建/推送 `release/v0.9.41`，冻结提交 **`b53e610b`**（版本 0.9.41 / 构建 **682**，CHANGELOG 冻结 + website zh/en/llms/sitemap 同步；脚本内 `tests/run.sh` **9068/0**、本地化 **9739** 键、What's New **47** 个版本记录最新 0.9.41、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB…`，Team `F8JZTX6J52`）完成双架构 Release 构建（各 0 警告）与签名/打包/上传回验：arm64 `Desire-v0.9.41-macos-arm64.zip` **77,082,547 B** SHA-256 `ab68223556112f35d09f37e938fe64056ac0ce7939b05368b8c7b13ce130625d`；x86_64 `Desire-v0.9.41-macos-x86_64.zip` **80,961,065 B** SHA-256 `c56ae9f0e84a74ede37ac438fed57dcd20e215c0e1e7a76dddf9609eaebbabb0`；`SHASUMS256.txt` **195 B** SHA-256 `d422096c3978bbd79b7cb1a2ec01d7c8e9ed565da07e506a30ce1ca19d75ca63`；`rollout.json` **35 B** SHA-256 `3ee66090e1ac655076285ecf6501b4d28f7a3a865aeaaf5b327223d327bba314`。远端 digest 与本地校验三方一致；解包版本/架构/签名（Apple Development Team `F8JZTX6J52`）通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.41` → `b53e610b4caef505e8d92e2114297bcb70df7f31`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.41 ；`release/v0.9.41` 已 ff 合回 main 并推送；本规划稿/ROADMAP/README/BACKLOG/AGENT-HISTORY 发版后回填提交在 main（tag 仍指 `b53e610b`）。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/构建进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。
