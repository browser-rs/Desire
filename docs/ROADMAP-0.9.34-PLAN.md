# v0.9.34 规划稿（2026-12-17）—— 查得准 · 接得稳 · 保得真

> **状态**：**已发版**（2026-12-17，tag `v0.9.34` → `2bcf5c09` / 构建 **675**；闸门回执 `f6fccf48`；本地双架构稳定签名发布）。七主题八项（B-05 / A-03 + A-04 / F-04 / W-05 / V-01 / I-03 / O-06）已落地并完成构建、定向验证与发版；实施结果与偏差见 §14，后续补全见 §14.1，发版记录见 §14.2。
> **主题（七大主题全覆盖）**：① 浏览器基础 **B-05**；② Agent 基础 **A-03**（主线）＋ **A-04**（随附小项）；③ 浏览器 + Agent 融合 **F-04**；④ 替人干活与后台自动化 **W-05**；⑤ VideoPro **V-01**；⑥ ImagePro **I-03**；⑦ 办公能力 **O-06**（附 O-05 矩阵维护）。
> **参考文档的定位**：`docs/ANALYSIS-*.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/ROADMAP-BACKLOG.md` 只作为**取项与方向辅助参考**，不是事实结论、不是固定范围、也不是交付承诺；其中“MISSING/候选”均可能已过时或已实现。进入本稿的每一项都以当前源码、桥/工具面与可自动验证的产物为准；分析报告原文不改写，实施/收口后仅追加链接。**合理但本版未取的候选不丢弃**：全部保留在候补池并按真实样本/证据逐步排入后续迭代，见 §13。
> **基线**：v0.9.33 已发版（2026-12-17，tag `v0.9.33` → `35672d0f` / 构建 **674**；闸门回执 `d5b9880e`；本地双架构稳定签名发布；`main` 发版回填 `8971c43f`）。本稿源码事实复核基线为 `main` / `8971c43f`；行号会随实现漂移，进入实施前按类型/API/字符串重新查仓。
> **范围守卫**：不新增同步域、不改同步协议/冲突仲裁规则、不重建统一任务平台；不重写 Agent 回合/压缩/归档/审批算法；不新增 Agent 工具名；不新增 DPP schema、不自动执行 Studio 动作、不绕过审批；不改变研究简报的模型编排目标；不重写 VideoPro 编码器/时间线/混音系统；不把图像编辑器改成第二套坐标/图层架构；不重新实现 Word/PPT 排版引擎、不改变白板有序块模型、不改 Markdown 渲染为完整 GFM；不重开 App Sandbox、不触碰 `/Applications/Desire.app`。
> **不做（保留候选，见 §13）**：B-06、A-06、F-05、F-06、W-04、W-07、V-05、V-06、I-04、I-06、O-07；不做持久 Webhook/幂等、有限表达式、30fps HDR/HLG、嵌套序列、RAW/CMYK/超大图分块、50k 流式表/公式引擎/自由白板。I-04（大图内存估算/实测）本轮不做，留给后续测量迭代；O-05 的 Markdown/白板行随 O-06 更新，但兼容矩阵持续维护本身仍在候补池。
> **容量与裁剪顺序（不删主题）**：先完成七主题各自主线的最小闭环，再补增强项；若容量吃紧依次收窄：A-04 随附项 → W-05 证据面板细交互 → V-01 音频对照（保留抽帧对照） → O-06 白板 PDF 分页增强（保留解析/回读/错误显式） → F-04 逐字段拾取器 → B-05 逐域按钮（保留分类与桥字段）；**任何情况下不得砍掉 B-05 分类、A-03 预算恢复、F-04 零写预览、W-05 失败来源可见、V-01 导出等价抽帧、I-03 裁切对象/蒙版与缩放导出一致、O-06 插入修复/表格核心/回读这些用户可见结果**。

## 0. 主题地图、取项与默认决策

| 主题 | 当前基线事实（已复核） | 本版落点 | 明确不做（保持后列） |
|---|---|---|---|
| ① 浏览器基础 | 同步已有逐域状态/失败隔离/401 重试一次/退避；但 `DomainStatus.failed(String)` 只有原始串，自动失败不刷新全局 `lastError`，状态指示器对后台逐域失败可能仍绿；无分类、下一步或逐域重试 | **B-05（P1）**：结构化失败分类 → 可执行下一步 + 逐域安全重试 + 指示器诚实 | 不改同步协议/后端域/冲突仲裁；不做离线队列/新同步引擎；B-06 后列 |
| ② Agent 基础 | 压缩/归档/恢复/摘要/语义摘要已全；但恢复无预算估计、不更新占用、不处理摘要备注，`lastCompaction` 不可见；“哪些保留了”只有计数；未知成本在主 UI 被省略，预算设置不显示实时未知态；压缩后归档轮次用量从统计/预算消失 | **A-03（P1 主线）**：最近压缩记录/保留与归档可解释 + 预算内选择性恢复；**A-04（随附小项）**：已知/部分/未知费用与未定价预算态诚实 + 归档用量不丢 | 不重写压缩/摘要/归档搜索算法；不自动恢复全部归档；不猜价格/不把未知当 $0；A-06 后列 |
| ③ 浏览器 + Agent 融合 | Studio 已有 `Validate` 与只读抽取测试，但 `DPPOpsContract.report` 对非 ops 协议直接返回空；错误是无 code/path 的字符串；无页面目标命中/可见性预览、无 host/path 匹配与页面就绪检查；`verifiedAt` 在未验证保存时也写成当前时间；拾取器只接在 Agent 工具上 | **F-04（P1）**：Foundation 校验 Core（错误码/路径/严重级）+ 只读目标预览/零写入 + 拾取器接线 + `verifiedAt` 诚实 | 不做动作试跑/自动执行/审批绕过（F-05 后列）；不新增 DPP schema；不注入任意脚本 |
| ④ 自动化交付与运营 | 研究简报已有来源、引文逐句核验、引用范围清理、预算/失败计数；但论断只检数字范围与列表项引用，失败/门控来源和未核验引文只计数不列出；抓取时间实际是成文时间；发布/更新时间为未解析原串；候选截断与搜索失败静默；成文后无回读核验 | **W-05（P1）**：论断—引用—来源可核查证据报告 + 失败/门控/未核验引文可见 + 发布/更新/抓取时间分开 + 写后回读 | 不做语义蕴含裁判/自动判真假；不重新设计抓取/搜索编排；不新增 Agent 工具名；W-04/W-07 后列 |
| ⑤ VideoPro | 预览/导出共用合成，但预览默认代理、1080 短边封顶、画布帧率且不做整轨响度；导出按预设尺寸/帧率并可走 `composed(for:)` 响度；`exportRaw` 走原始 `buildComposition`；无产品内预览—导出对照或抽帧/采音报告；已有结构性输出校验只查时长/轨道/尺寸 | **V-01（P1）**：共享导出准备计划 + 按需导出等价抽帧/响度对照报告 + 预览↔导出差异显式 + 不阻断正常导出 | 不做 HDR/新编码器/混音重写（V-05/V-06 后列）；不自动每次导出跑对照；不把代理预播放算成导出缺陷 |
| ⑥ ImagePro | `setCrop` 非破坏且保留对象规格；但破坏式 `crop(to:)` 只裁 `bitmaps` 不裁 `masks`、不移动文字/形状/矢量蒙版坐标；旋转/缩放文字有意烘焙为像素未成矩阵；缩放导出在 `scale != 1` 时丢掉 crop；项目解码漏 `psdAdjustment`；无对象保持回读 | **I-03（P1）**：几何变换 Core + 裁切/蒙版/对象坐标一致 + 缩放导出保留裁切 + 工程重开保持 + 对象保持矩阵与回读 | 不重建图层/坐标架构；不承诺旋转缩放对象保持可编辑（明确降级矩阵）；I-04/I-06 后列 |
| ⑦ 办公能力 | Markdown 预览/保存/大纲/导出已有，白板有块模型/评论/多格式导出；但 Markdown 导出用 `<h/`<p>`/`<ul` 猜 HTML、相对图片在 docx/rtf/pdf 失效、表格/行内代码解析有缺陷、PDF 切片可切块；白板 Agent `insert` 实际整板替换、`.board` 导入丢评论、导出表格/评论/渲染错误/12k 高度截断未诚实；无产物回读语料 | **O-06（P1）**：共享 Markdown 表格/行内语义核心 + 源类型/资源解析 + 白板插入/评论保存与导出一致 + 块边界分页 + 独立回读（附 O-05 文档更新） | 不改白板有序块模型/自由坐标；不做完整 GFM/Word 排版引擎；不重构文本编辑 UI；O-07 后列 |

### 0.1 默认决策（D1–D12，可改；未改按此开工）

- **D1 七主题全覆盖**：每个主题至少一项主线交付；② 的 A-04 为随附小项，资源不足时允许按 §0 裁剪顺序顺延而不影响主题覆盖。
- **D2 不新增同步域/不改协议**：B-05 只在客户端 `Features/Sync` 内分类、展示与触发既有逐域同步；本地 dirty 标记、冲突 LWW 仲裁、401 刷新重试一次、5s→300s 退避语义全部保留；逐域重试不清本地数据、不绕冲突解决、不放大自动重试。
- **D3 压缩恢复不静默超预算**：A-03 默认只恢复“能装进当前有效预算”的归档轮次；超预算需显式选择/确认且返回明确状态；全部恢复后归档清空时自动移除本次压缩备注（只认宿主生成的压缩备注标记），部分恢复保留备注并说明。
- **D4 Studio 预览严格只读**：F-04 默认零页面写入、零事件派发、零滚动；显式“高亮”只复用已有临时高亮路径且不改表单值/存储；只读当前活动标签的顶层文档，不做跨源 iframe 抓取、不接受请求内任意 JS，只接受有上限的 selector 列表；不设置审批/策略状态。
- **D5 研究核验只做机械证据**：W-05 报告“引用编号存在 + 来源可读/失败 + 引文对正文逐句命中 + 时间来源分别展示”，**不宣称语义蕴含或自动判真假**；未核验引文逐条列出；不调用额外模型做裁判；不修改已有来源正文或删改用户内容。
- **D6 导出对照不阻断导出**：V-01 默认导出流程零额外开销；对照由用户/桥显式触发；默认参考帧走“导出等价”路径，预览→导出差异只显式列出（代理/分辨率上限/帧率/响度/alpha 展平），不把代理差异误报为引擎不一致；超时/过期导出有明确错误码。
- **D7 图像对象保持有声明矩阵**：I-03 只保证纯平移/非破坏裁切/蒙版与矢量蒙版/工程往返的可编辑保持；旋转/缩放对象在烘焙时仍按现有设计降级为像素层，并在矩阵与测试中声明，不当作回归；不改非破坏 `setCrop` 语义；不扩大 250MP 护栏。
- **D8 办公格式边界诚实**：O-06 共享解析/分页核心只保证 Swift 预览与导出链的一致；PPTX 白板保持为可读大纲形态（修重复标题/单元格内容/渲染告警，不承诺完整表格样式）；PDF 保持 A4 逐页输出，若块边界分页原型未过 Go 则退回既有切片并明确标注分页边界说明；DOCX 不新增自研 Word 引擎。
- **D9 成本诚实且不重复计数**：A-04 任何未知/部分未知不得显示为 $0 或“安全未封顶”；价格来源（自定义/内置/未知）显式；压缩归档用量进入统计与预算但恢复原消息后必须从归档账本扣除，清空归档不回退已发生用量。
- **D10 兼容红线**：新增持久字段一律 Optional + 手写 `decodeIfPresent`；旧数据缺键不失败，不伪造新语义；不迁移同步域；`.bak` 先于原地写；不记录秘密/提示词正文/原文到新诊断字段；所有新 UI 文案三语入 `Localizable.xcstrings`、不排序键。
- **D11 测试只自动、封闭、按改动面**：新 Core 进 `tests/run.sh` SOURCES 与 `tests/main.swift`；每项一个定向 E2E 登记 `tests/targeted.json`；只跑相关回归；环境跳过单列（退出码 3/`EnvSkip`），不触安装版、不抢前台、不请求系统授权；截图/快照用离屏 fixture。
- **D12 可选轨**：⑩ DPP 轨不新增 schema/动作执行，仅 F-04 Studio 只读校验；⑪ Website 本版无操作；⑫ Rust 本版无 `crates/` 改动（纯 macOS Swift 侧）。

## 1. ① B-05 同步失败知道下一步（P1 · Browser）

**用户场景**：后台同步失败了，同步指示仍是绿色；打开设置只看到某域一行“⚠ github：timed out”或“Server update required”；用户不知道这是网络抖动、登录过期、服务端版本过旧还是本地数据被拒，不知道会不会自动重试、点“Sync Now”是否会把所有域一起重跑、是否需要先解决冲突；点了“Use Local”但失败时面板直接收起，看不出其实没解决。

**现状依据（PARTIAL）**：`SyncStore.DomainStatus` 只有 `.ok(Date)` / `.failed(String)`（`SyncStore.swift:33-36`），且只是内存态（`:46`）；`lastError` 明确只在手动同步失败时刷新（`:42-44`、`:865-868`），后台逐域失败不影响 `SyncStatusIndicator` 的 `hasError`（`SyncStatusIndicator.swift:8-14`、`SyncHealth.swift:6-27`）。`SyncAPIError` 只分 `unauthorized` / `server(String)` / `network(String)`（`SyncAPIClient.swift:4-23`），HTTP 状态码与信封 code 被并进普通字符串（`:406-436` 一带）。逐域失败隔离、冲突后 dirty 重标、401 刷新重试一次、退避已有（`SyncStore.swift:843-863`、`:1457-1487`、`:1557-1568`、`:298-306`、`:310-335`）；`syncNow` 只做整轮，重试退避状态私有；`pendingTombstoneCounts` 只显示待删数（`:1427-1445`），没有本地待推标记的逐域结构化说明。设置页错误行只渲染原始 subtitle（`SyncSettingsSection.swift:523-529`），逐域只显示原始 `⚠ message`（`:651-670`）；冲突 `resolveConflict` 失败返回 `false` 被 UI 忽略并照常收起行（`SyncStore.swift:1291-1350`、`SyncSettingsSection.swift:969-975`）。

**设计契约**：
- 新增 Foundation-only `Features/Sync/SyncFailureCore.swift`（进 harness）：
  - `Stage: String { push, pull, auth, decrypt }`
  - `FailureKind: String { offline, timeout, auth, rateLimited = "rate-limited", serverTransient = "server-transient", rejected, schema, decrypt, serverUpdateRequired = "server-update-required", conflict, legacyUnknown = "legacy-unknown" }`
  - `Action: String { retry, signIn = "sign-in", reauthorize, updateServer = "update-server", resolveConflict = "resolve-conflict", checkConnection = "check-connection", wait, none }`
  - `classify(input:)`：输入为结构化字段（`stage`、`HTTP status?`、`envelopeCode?`、`urlErrorCode?`、`isDecodingError`、`isVaultUnreadable`），**不解析本地化 message 文本来猜类型**。优先级真值表：

| 输入事实（自上而下） | kind | autoRetry（沿用现有退避） | 建议 action | 说明 |
|---|---|---|---|---|
| 401 / auth stage 在既有刷新+单次重试后仍失败 | `auth` | 否 | `sign-in` | 保留既有 refresh 一次；不循环登录 |
| 密钥库不可读/解密失败（reauthorize 状态） | `decrypt` | 否 | `reauthorize` | 不把密钥问题当网络抖动 |
| `URLError.notConnectedToInternet` / `networkConnectionLost` | `offline` | 是（既有退避） | `check-connection` | 离线跳过逻辑不变；仅展示下一步 |
| `URLError.timedOut` | `timeout` | 是 | `retry` | 同域重试只重置该域退避 |
| HTTP 429 | `rateLimited` | 是 | `wait`（可手动 retry） | 展示下次重试时间；不叠加并发请求 |
| HTTP 5xx | `serverTransient` | 是 | `retry` | 其它域不受影响 |
| 明确“服务端需更新”信封/状态 | `serverUpdateRequired` | 否 | `update-server` | 沿用现有提示语义但单独分类 |
| 解码/协议版本不匹配 | `schema` | 否 | `update-server`（或检查版本） | 不自动重试同一不兼容请求 |
| 其它 HTTP 4xx / 业务拒绝（非冲突） | `rejected` | 否 | `retry`（手动） | 保留原文详情；不自动风暴 |
| 冲突未决 | `conflict` | 否 | `resolve-conflict` | 打开已有冲突区，不用重试代替冲突解决 |
| 旧持久/未知值或无法归类 | `legacyUnknown` | 仅按现有逻辑 | `retry`（不承诺自动） | UI 显示具体原文与“未分类”标签 |

  - `FailureRecord: Equatable { kind, rawMessage, at, retryable, attempts, nextRetryAt, action, pendingDirty: Bool, pendingDeletes: Int }`；`nextStepText` 只给本地化短句键，不在 Core 输出中文硬编码。
  - 安全：`rawMessage` 保持已有脱敏文案；不出错误请求 URL/查询串/token/响应正文；桥只输出上述字段与既有 `status.ok/error` 形状，保留 `lastError`。
- Store/接线（`SyncStore`）：
  - 保留 `DomainStatus.ok/failed` 原含义供现有消费者，新增 `domainFailures: [SyncDomain: FailureRecord]` 与 `lastConflictResolutionError: String?`；自动/手动失败都写入结构化记录，成功清该域记录；`lastError` 仍只在手动失败刷新。
  - `retry(domain:) throws`：校验 signed-in、域 enabled、存在可重试记录或该域 dirty；用现有 per-domain 同步路径**只跑该域**，仅清该域退避/失败记录，不修改其它域状态、不强制推冲突、不清本地 dirty；若整轮正在 `isSyncing` 返回 `sync-busy`；失败后记录重新写入并保留新 `attempts/nextRetryAt`；不新增第二套调度器。
  - 失败分类接入 `SyncAPIClient` 错误类型扩展（增加可选 `status: Int?`、`serverCode: String?`、`retryAfter`），旧 `errorDescription` 文案保持；`SyncCycleOutcome` 携带结构化失败供桥/日志使用（日志只写 kind/status/stage，不写秘密）。
  - `SyncHealth`/指示器输入加入 `failedDomainCount`（错误色当且仅当有失败域或全局错误；仅后台失败时不再假绿；不弹窗打扰）。
  - `resolveConflict` 失败时保留冲突行，写入 `lastConflictResolutionError`；仅成功才移除；错误同时用于 UI 与桥。
- UI（`SyncSettingsSection.swift`，可拆 `SyncDomainFailureRow.swift`）：
  - 同步状态区新增“失败 N 个域”摘要（AX `sync.failures.summary`）；每域行显示状态胶囊（可重试/需登录/需处理冲突/需更新服务端/已拒绝）+ 一句下一步 + 最近失败时间 + 手动尝试次数 + 本地待推标记/待删数 + 展开的原始错误（AX 子元素）；按 `action` 显示按钮：`Retry`（AX `sync.domain.<domain>.retry`）、`Sign In…`（复用既有登录弹窗）、`Re-authorize`（复用密钥迁移授权）、`Resolve…`（切到冲突区并滚动到行）、`Update Server`（说明页/既有提示）、`Check Connection`（只给说明，不弹系统网络面板）。不新增自动化放权或后台重登。
  - 冲突行操作结果显示失败文案，不关闭；`Sync Now` 保持全量，不替代逐域 Retry。
  - 线框：
    ```
    Sync · 1 domain needs attention                         [Sync Now]
    ┌─────────────────────────────────────────────────────────────┐
    │ ⚠ Bookmarks · Couldn't reach the server                    │
    │   Offline or connection lost · tried 2 times · next retry  │
    │   in 30s · 3 local changes waiting · 1 pending delete      │
    │   [Check Connection]  [Retry]             ▸ Details         │
    ├─────────────────────────────────────────────────────────────┤
    │ ⚠ History · Sign-in expired                                │
    │   [Sign In…]                              ▸ Details         │
    ├─────────────────────────────────────────────────────────────┤
    │ ✓ Reading List · synced just now                           │
    └─────────────────────────────────────────────────────────────┘
    ```
  - 快照 fixture `syncfailures`（固定 5 种 kind/action 行，数据 `init` 备好可离屏拍）；新文案三语；AX id 固定；不改变同步面板原有分栏结构。
- 桥/文档：`GET /sync/status` 在每域既有键（`enabled/dirty/status:{ok|error}/...`）基础上新增 `failure` 对象（上述字段；无失败为 `null`）、`pendingDeletes`；顶层加 `failureCount`、`retryBusy`；不删除/改名旧键。新增 `POST /sync/retry`，参数 `domain: string`，成功 `{ok:true,domain,started:true}`，错误 `invalid-query`、`invalid-domain`、`not-signed-in`、`domain-disabled`、`sync-busy`、`retry-not-applicable`、`not-found`；`ep()`/`docs/BRIDGE.md` 同步。`GET /sync/health` 兼容增补失败计数。

**实现拆解**：① `SyncFailureCore` + harness；② `SyncAPIError` 结构化字段与 classify 接线、Store failure 记录/单域重试/冲突失败保留/健康输入；③ 设置页失败摘要/逐域行/动作/AX/快照/三语；④ `/sync/status` 扩展、`/sync/retry`、`ep`/桥文档；⑤ `tests/sync-failure-nextstep-e2e.py` + `targeted.json` 注册 `sync-failure-nextstep`；⑥ 回归 `sync-conflict`、现有 sync 相关 harness 与静态门。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 16+ classifier 用例覆盖真值表；401 刷新后仍失败→auth；429/5xx/offline/timeout 可自动重试且 action 正确；schema/decrypt/update-server 非自动；legacy 未知不冒认；`pendingDirty/pendingDeletes` 映射；旧 `status` 形状 JSON 兼容 |
| E2E（`sync-failure-nextstep-e2e.py` ≥12） | 假同步服务/可控网络故障：后台逐域失败后 `/sync/status` 出现 `failure.kind`/`action`/`nextRetryAt` 且指示器失败态（非 `lastError` 假绿）；设置页 `syncfailures` 快照可见；单域 `POST /sync/retry` 只发起该域、其它域状态/游标/dirty 不变，非法 domain/未登录/忙/不适用错误码正确；离线重试不丢本地改动、恢复后同数据同步成功；401 触发一次刷新重试后失败分类 auth，不循环；冲突 Use Local 失败时行保留、错误文案可见且可通过桥观察，成功才移除并重推；旧版 status 字段仍被兼容读取 |
| 回归 | `sync-conflict`、sync 相关 harness、`run.sh` 静态门；不跑全量 agent-eval |

**边界/不宣称**：不修复后端同步服务本身；不改变自动重试节奏与最大次数（只暴露下次时间与分类）；不保证离线时能重试成功；不自动解决冲突/自动强制本地覆盖；不处理多设备租约/队列；逐域重试仍走现有 LWW 语义。

## 2. ② A-03 压缩/归档连续：看清保留与按预算恢复（P1 主线 · Agent）

**用户场景**：长对话被自动压缩后，用户只看到“压缩已启用”和几个数字，不知道刚才哪些轮次被保留、摘要来自机械还是语义、多少轮进了归档；想找回一周前讨论过的约束去归档面板点“恢复”，结果所有消息一次性倒回、占用没更新、摘要备注和原文重复，下一次请求或回合又立刻把它们压走；重开后更不知道上次什么时候压过。

**现状依据（PARTIAL）**：压缩/归档/搜索/摘要/恢复主体已具备：`compactNow` 分层微压缩→块丢弃→语义摘要→归档→替换为摘要备注+保留轮次（`AgentSessionStore.swift:1133-1184`），请求侧压缩与各类触发已接（`:2767-2816`、`:3456-3460`、`:3559-3572`、`:3969-3980`）；归档有去重/GC/搜索/恢复/清理（`:946-966`、`:1243-1304`、`AgentArchiveCore.swift:9-163`），恢复 UI/桥/召回已有（`AgentArchiveSheet.swift:7-297`、`ConversationRecall.swift:14-53`、`AutomationServer+Agent.swift:227-324`）。缺口：`restoreArchivedMessages()` 直接 `plan.messages = ...` 全量合回，不估算预算、不刷新 `updateContextFraction`，也不处理已有 `[compacted history]` 备注（`:1261-1284`）；`AgentArchiveCore.restorePlan` 只有全量合流（`AgentArchiveCore.swift:94-126`）；最近一次压缩的摘要文本/前后字符/保留与丢弃身份/原因只在局部变量与日志，UI 仅“保留产物数/摘要字符/压缩已启用”（`:1218-1224`），`archiveSummary()` 未被 UI/桥使用（`:1254-1257`）；上下文弹层是纯文本（`AgentContextChip.swift:42-78`）；无实时压缩/归档结构化桥端点（`/ai/context-budget` 只返回配置，`AutomationServer.swift:5137-5165`）。

**设计契约**：
- 跨 A-03/A-04 新增两个 Foundation-only 纯 Core（进 harness）：
  - `Features/Agent/CompactionContinuityCore.swift`：`CompactionRecord: Codable, Equatable`，字段 `version: Int = 1`、`at: Date`、`trigger: String`（`auto/manual/overflow`）、`targetBudget: Int`、`beforeChars: Int`、`afterChars: Int`、`keptCount: Int`、`droppedCount: Int`、`digestSource: String`（`mechanical/semantic`）、`retentionCount: Int`，**不保存原文/摘要正文/引文**；`archiveStats: {count, totalBytes, oldestAt?, newestAt?}` 只读派生。
  - `RestorePlanner`：输入 `liveMessages`（仅按其编码后字符/角色摘要供估算，不复制正文到报告）、`archivedMessages`、`budgetChars`、`selectedIDs: [UUID]?`、`allowOverBudget: Bool`；输出 `selectedIDs`（保持原归档顺序）、`omittedForBudget`、`estimatedAddedChars`、`estimatedTotalChars`、`fitsBudget`、`summaryNoteWillBeRemoved`、`summaryNoteCount`、`remainingAfter`；`fit` 模式按归档原始顺序从**最新**向旧选直到可用余量（可用余量 = `max(0, effectiveBudget - estimatedLiveChars - safetyReserve)`，`safetyReserve` 用现有请求组装估算函数并暴露常量）；`overBudget` 仅在显式 `allowOverBudget` 时允许并如实返回 `fitsBudget=false`；空归档/无匹配 IDs 返回稳定失败码。`summaryNoteWillBeRemoved` 当且仅当恢复后归档为空且存在宿主生成的压缩备注（按已有 `compactedHistoryMarker` 识别；不误删普通 system 消息）。
  - 真值表：无归档→`archive-empty`；选中 IDs 不在归档→`stale-selection`；fit 选空（预算无余量）→ `no-room`（不偷偷删 live 消息）；全量可容纳→全部恢复、归档清空、删压缩备注（若存在）、占用刷新；部分恢复→只移除已恢复 IDs、归档重写并保留 `.bak`、备注保留；`allowOverBudget=true` 且确认→恢复、如实标记 `fitsBudget=false` 且 UI 明示“下一次请求/回合可能再次压缩”；写入失败→恢复原消息/归档不变（先备份再替换，失败返回 `write-failed`）。
  - 归档局部恢复：保存剩余归档用现有 `DiskStore.saveWithBackup`（`.bak`），全量恢复沿用现有备份并移除归档；`restoreArchivedMessages(ids:allowOverBudget:)` 旧无参调用保留兼容默认（默认 fit 模式并返回结果；旧桥无参默认 fit；如现有 E2E 期望全量可显式 `mode:"all"` 时需要 fit 放不下则报 over-budget 提示——进入实施前用现有测试核对调用点兼容）。
- 持久字段（Optional + 手写 `decodeIfPresent`）：`Conversation.lastCompaction: CompactionRecord?`；旧会话 nil → UI 显示“尚无压缩记录（旧会话）”，不编造时间/计数；`compactNow` 成功替换消息并落盘时写入记录（`trigger` 由调用点传 `auto/manual/overflow`），请求侧临时压缩不改写该持久记录；`ArchiveSheet` 的归档统计从归档文件现场派生（条目数/字节/首末时间，不上传正文）。若 `Conversation` 结构有手写 `CodingKeys`，补键与 `decodeIfPresent`，缺失旧键不失败。
- Store/服务：`@Published private(set) var lastCompaction: CompactionRecord?`、`archiveStats` 计算属性供 UI/桥；`restorePreview(ids:budget:allowOverBudget:)` 纯估算无写；`restoreArchivedMessages(ids:allowOverBudget:)` 返回结构化结果（恢复数/剩余/被预算省略/删备注/占用后），成功后 `updateContextFraction(force: true)`、`saveCurrentConversation()`、清对应 archive cache、发流式刷新版本；失败不改 `messages`/归档。`contextOverviewText` 追加最近压缩摘要（计数/时间/触发/摘要来源）与“查看归档”提示，不塞原文。
- UI：
  - `AgentContextChip` 弹层：占用/预算行下加“最近压缩”小节（时间、触发、保留 N / 归档 M、摘要来源、保留产物数），按钮 `View Archive`（AX `agent.context.archive.open`）经现有面板 sheet 路径打开 `AgentArchiveSheet`；无记录显示旧会话占位；不展示摘要正文/归档正文。
  - `AgentArchiveSheet`：顶部归档统计（条数、总量、最早/最新时间）；恢复区显示 `Restore preview`：默认 fit 方案 `Restore N fitting (M omitted for budget)`、`estimatedAddedChars`、`fitsBudget` 徽标、如果有备注将移除则列出；行支持多选/全选（恢复按钮文案 `Restore Selected (N)`，AX `agent.archive.restore`、`agent.archive.preview`、行 `agent.archive.row.<index>`）；超预算选择时确认弹窗明确“可能在下一次请求/回合被再次压缩”，确认后才 `allowOverBudget`；`Clear Archive` 保持现有并显示将清空 N 条；任何失败弹可见错误不静默。无归档禁用恢复并显示原因。
  - 线框：
    ```
    Context · 72% of 128k · Compaction active                 [View Archive]
    Last compaction: auto · 2 min ago
      kept 18 turns · archived 42 turns · 34.2k → 11.8k chars · semantic summary
      retention items: 3 · trigger budget 76.8k
    ┌ Archive · 42 items · 96 KB · oldest Dec 3 · newest 2 min ago ─────┐
    │ Restore preview: 42 fit in budget · +34,200 chars · fits          │
    │ Summary note will be removed when archive is empty               │
    │ [x] That's a preference...        [x] Keep all paths...          │
    │ [ ] …                                                             │
    │                                        [Restore Selected (42)]    │
    └───────────────────────────────────────────────────────────────────┘
    ```
  - 快照 fixture：`contextcompaction`（固定 `CompactionRecord`/占用数据，init 备好）、`archiverestore`（固定归档列表 + fit/超预算两种预览，init 备好可离屏拍）；AX id：`agent.context.compaction.summary`、`agent.archive.stats`、`agent.archive.preview.summary`、`agent.archive.restore.confirm` 等；新文案三语（含错误文案）。
- 桥/文档：新增 `GET /agent/context`（活动会话？参数 `conversationID?`；无会话 `no-conversation`）：返回 `{occupancy, budget, compacted, overStuck, lastRetentionCount, lastCompaction: CompactionRecord+archiveStats|null, archive:{count,totalBytes,oldestAt,newestAt}}`，不含正文；`POST /agent/archive/restore` 扩展参数 `ids?:[uuid]`、`allowOverBudget?:bool`、`mode?: "fit"|"all"`，返回既有 `ok/restored` 兼容键 + `remaining/omittedForBudget/fitsBudget/removedSummaryNote/occupancyAfter`，错误 `archive-empty/stale-selection/no-room/restore-over-budget/write-failed/no-conversation`；`GET /agent/archive` 增补 `stats/preview` 形状但保留旧键；`ep()`/`docs/BRIDGE.md` 同步。不新增 Agent 工具名；`recallConversation` 行为不变。

**实现拆解**：① `CompactionContinuityCore` + harness（记录校验、归档统计、fit/partial/all/over 真值表、备注识别、失败回滚）；② `Conversation.lastCompaction` 可选字段与旧解码、`compactNow` 三触发传 `trigger` 并写记录、请求侧不改记录；③ Store `restorePreview`/局部恢复/占用刷新/备份与失败原子性；④ UI Context 弹层/Archive Sheet/AX/快照/三语；⑤ `/agent/context`、`/agent/archive/restore` 扩展、`ep`/文档；⑥ `tests/context-continuity-e2e.py` + `targeted.json` 注册 `context-continuity`；⑦ 回归 `archive`/`compaction` 相关 harness、`context-packs-e2e`（如触达请求组装则单跑一次）、静态门。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 记录编码/缺键旧对象；fit 选择顺序与预算边界（恰好装下/差 1 字符）；`no-room` 不删 live；`summaryNoteWillBeRemoved` 仅归档清空+宿主标记；`allowOverBudget` 只响应该标志；归档统计/写失败回滚；`trigger` 映射；`restoreArchivedMessages` 旧调用行为覆盖 |
| E2E（`context-continuity-e2e.py` ≥14） | 长假会话（可用既有测试消息注入/回合驱动）触发持久压缩后 `/agent/context` 返回 `lastCompaction` 计数/trigger/时间、`archive.count>0`、占用下降；重启同 dataDir 后记录/归档仍在；`/agent/archive/preview` 返回 fit 预估；默认恢复只恢复能装下的部分（占用不超预算、剩余归档保留且 `.bak` 存在）、恢复后 `contextFraction` 更新且无重复摘要；显式全量恢复在放不下时返回 `restore-over-budget`，`mode:"all"` 或确认 `allowOverBudget` 后成功并提示；归档清空后压缩备注移除、非压缩 system 备注保留；无归档/坏 ids/无会话错误码；`contextcompaction`、`archiverestore` 快照可见；恢复失败注入下 live/归档不变 |
| 回归 | 现有压缩/归档 harness、`context-packs-e2e`、必要 Agent 相关定向检查；不跑全量 agent-eval；若改请求组装仅跑点名的上下文回归 |

**边界/不宣称**：不改摘要生成算法、压缩阈值/触发条件、归档 GC 上限与搜索/召回逻辑；不恢复单条消息的“编辑后”版本（归档是当时原文）；不保证恢复后永不再压缩（超预算确认时如实提示）；不将归档正文写进新桥端点/诊断字段；旧会话压缩记录缺失不伪造回溯。

## 3. ② A-04 已知/未知费用诚实与归档用量不丢（随附小项 · Agent）

**用户场景**：用户给部分模型配了自定义单价、部分没配；主对话头部在未定价时直接不显示金额，设置里的成本预算也不显示当前已花/是否生效，所以用户不知道 $ 预算此刻其实拦不住；压缩后同一会话的 token/费用和预算日累计突然变小，让用户以为花得更少；自定义清空沿用内置估算也没有标注来源。

**现状依据（PARTIAL）**：`AgentUsage.hasUnpriced` 存在时总 `usd=nil` 不伪造 `$0`（`AgentUsage.swift:8-20,33-61`），`UsageStats` 有 `unpricedTokens`/按日/模型 `cost=nil`（`UsageStats.swift:74-78,149-172`），`CostBudgetCore` 只在已知时评估 80%/100%、nil 跳过（`CostBudgetCore.swift:8-68`），`CostBudgetMonitor` 有未知通知/快照 `{unknown:true}`（`CostBudgetMonitor.swift:45-67,117-218`）；价格模型 `ModelPrice.cost -> Double?`、目录来源 `custom/builtIn/unknown` 已有（`ModelPrice.swift:8-20`、`ModelPriceCatalogCore.swift:8-59`）。缺口：主头部未定价时省略金额（`AgentHeaderView.swift:350-364`）、面板 chip 只显 tokens（`AgentPanel.swift:35-40,329-350`）、成本预算设置只读配置不显示 snapshot（`AgentSettingsSection.swift:2705-2775`）、`costPreflight` 对未知只返回 nil 无警告（`AgentSessionStore.swift:680-694`）、价格设置副标题说留空=未知但查找会回落内置目录且来源被丢弃（`AgentSettingsSection.swift:1258`、`AgentPreferenceStore.swift:351-357`）；统计只扫 `conversation.messages`（`UsageStats.swift:99-106`），`compactNow` 把丢弃轮次移归档后用量立刻消失（`AgentSessionStore.swift:1123-1128,1171-1177`），预算随之低估；轨迹无金额时只显示 tokens、`≥` 不完整标记仅在有金额时出现（`AgentTraceView.swift:457-461`）。

**设计契约**：
- 价格/展示纯 Core（Foundation-only，进 harness）：`AgentCostPresentationCore.swift`
  - `PriceSource: String { custom, builtIn = "built-in", unknown }`；`resolveSource(custom: Double?, builtIn: Double?)`：custom 有值→custom，否则 builtIn→builtIn，否则 unknown（只暴露既有查找结果来源，不改变查找优先级）。
  - `CostState: known|partial|unknown`；`CostSummary { state, totalUSD: Double?, knownUSD: Double?, unpricedTokens: Int, unpricedCalls: Int, unpricedModels: [String], inputTokens/outputTokens, priceSource? }`。真值表：全部调用有价→`known,totalUSD` 有值、`knownUSD==totalUSD`；有价+无价→`partial,totalUSD=nil`、`knownUSD` 只标“已定价部分”、非零 unpriced 计数/模型；只有无价或没有可定价 token→`unknown,totalUSD=nil`、`knownUSD=nil` 或按实际部分；零用量→known $0 仅当确为零用量（不把无价零调用当未知）。**保持既有 `usd`/`cost` 空值语义**，新字段只补呈现；任何调用方不得把 `knownUSD` 当总额。
  - `BudgetState { normal, nearLimit, blocked, unknownUnenforced, notConfigured }` 由 `CostBudgetCore` + `CostBudgetMonitor` 的已知/未知事实组合；`unknownUnenforced` 必须携带 `unpricedModels/unpricedTokens` 与所需动作键；预算硬停仍只在已知时生效，不阻断未知模型，但 UI 明示“成本守卫未启用（当前模型未定价）”。
- 归档用量账本（与 A-03 共用，但独立提交）：`Conversation.compactedUsage: UsageLedger?`（Optional + 手写 `decodeIfPresent`）；`UsageLedger` 按模型存 `inputTokens/outputTokens/cachedTokens?`（沿用现有 usage 字段命名与实际字段，不存 USD，不用当前价格回写历史）；纯函数 `movedToArchive(live:)`/`restoredFromArchive(ids:)` 与 `UsageTotals.total(live:ledger)` 保证：压缩丢弃轮次→从 live 移入 ledger 一次；局部/全量恢复→把对应消息用量从 ledger 扣回一次；清空归档→**不回退** ledger（已发生用量仍计入统计与预算）；重复调用幂等（按消息 id 集合/版本防重复加减，具体以消息用量字段与操作日志参数在 Core 内校验）。`UsageStats.derive`、`CostBudgetMonitor`、当前会话头部/统计聚合把 live + ledger 相加；旧会话 `compactedUsage == nil`：打开会话加载归档时可由归档消息一次性补记 ledger 并保存（不臆造），全库未打开旧会话不做启动全扫，文档明示这一旧数据边界。`AgentUsage.of` 会话展示包含归档用量（同一会话不双计），`/agent/messages` 既有 tokens 字段保持并增补成本状态字段。
- 接线与 UI：
  - `AgentUsage`/`UsageStats` 扩展 `CostSummary` 派生字段（既有 `usd/cost` 保持 nil 语义）；头部与面板成本 chip 三态文案：`已知 $x.xx` / `部分未定价 · N tok` / `未定价 · N tok`，有已知部分时明确前缀“已定价部分”，不把部分当总额；有配置预算且当前模型未定价时，输入区/头部显示一次不打扰的守卫警告（AX `agent.cost.budget.unenforced`），`costPreflight` 返回 `budgetEnforceable: Bool` 与 `unknownReason` 信息供 UI。
  - 设置→成本预算节显示 `CostBudgetMonitor.snapshot()` 实时状态：日/月已花（已知部分标明）、限额、百分比/是否阻断、`unknownUnenforced` 时列出未定价模型与 tokens 并保留“不硬阻断”说明；不新增通知弹窗。价格表每行显示来源徽标 `Custom / Built-in estimate / Not set`，副标题改为准确描述“自定义优先；留空则使用内置估算；内置也没有则显示 tokens、不算 $”。
  - 轨迹/统计视图统一经 `CostSummary` 渲染：无金额时显示 tokens 与 `Unknown`/`Partial` 标记；`≥` 只表示真实不完整信息，按统一规则补齐/移除误显；成本分解 popover 既有“未定价”文案保持并加模型列表。
- 桥/文档：`/agent/stats` 与 `/agent/messages`/`/agent/windows` 增补 `costState`、`knownUSD`、`unpricedTokens`、`unpricedCalls`、`unpricedModels`、`priceSource`（若按模型）等可选字段；`/agent/cost-budget` 的 `unknown`/snapshot 扩展 `state/unpricedModels/unpricedTokens/enforceable` 且保留旧键；价格相关桥若无现有查询端点只扩设置导出/状态，不新增工具名；`ep()`/`docs/BRIDGE.md` 同步。
- 线框：
  ```
  Chat header: 12,480 tok · Partial pricing (3 calls unpriced) ⓘ
  Composer warning (budget configured, current model unpriced):
    Cost guard inactive: current model has no price. Tokens are still recorded.
  Settings › Cost Budget:
    Today   $1.20 of $5.00 (24%)   [known part]
    This month  Unknown — no hard stop (2 models unpriced: fast-x, local-y)
  Price table: gpt-x   $3 / $15  [Custom]
               fast-x  —        [Not set]
  ```
  - 快照 fixture `agentcoststates`（固定 known/partial/unknown/unknownUnenforced 四态，init 备好数据）；AX `agent.cost.state`、`agent.cost.budget.snapshot`、`agent.cost.price.source.<model>`；新文案三语。
- 实现拆解：① 成本展示/来源/预算态 Core + harness；② `UsageLedger` Core + `Conversation.compactedUsage` 可选字段、压缩/恢复/清空移动与旧归档懒补记、统计/预算/AgentUsage 接入（与 A-03 协同但独立提交）；③ UI 头部/chip/警告/预算节/价格来源/轨迹统一；④ 桥字段扩展 + `ep`/文档；⑤ 定向 E2E 用例并入 `context-continuity-e2e.py` 或单独 `cost-budget-honesty-e2e.py` 并登记（推荐单独 `cost-budget-honesty` ≥12，避免一个脚本承担两项）；⑥ 回归 `agent-stats`/成本预算相关 harness、必要统计/设置回归、静态门。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | `CostState` known/partial/unknown/零用量；partial 的 `totalUSD=nil` 且 `knownUSD` 不被当总额；`PriceSource` 自定义/内置/未知；`BudgetState` 四态+unknown 载荷；`UsageLedger` 压缩→恢复→再压缩→清空不双计、缺旧键解码、旧归档懒补记；`UsageStats` 合并 live+ledger 确定性 |
| E2E（`cost-budget-honesty-e2e.py` ≥12） | 假模型脚本生成用量：已知价头/统计金额正确；注入未定价模型后 `/agent/stats`、`/agent/messages`、面板头部/成本分解显示 `partial/unknown` 且不出现伪造总额；配置日/月成本预算后设置节显示已花/限额/`unknownUnenforced`（含未定价模型）；价格表来源徽标自定义/内置/未设置且副标题文案一致；长会话触发压缩后统计与预算已花不下降，恢复归档后不双计，清空归档后已发生用量仍保留；`agentcoststates` 快照可见 |
| 回归 | `AgentUsage`/`UsageStats`/`CostBudgetCore`/`context-packs` 等 harness、相关统计设置定向；不跑全量 agent-eval |

**边界/不宣称**：不改计价公式/币种/费用上限逻辑；不引入在线价格源或估算未知模型；不给未知模型伪造保守金额；不因未知而阻断对话；不改既有 `usd`/`cost` 对外空值语义（只增字段/展示）；不做跨设备用量合并。

## 4. ③ F-04 DPP Studio 只读校验与目标可见预览（P1 · 融合/DPP）

**用户场景**：用户在 Studio 改了适配器 JSON 或表单，点 Validate 看到几行零散错误，不知道在协议哪一处、严重级是什么；保存草稿后适配器看起来“已验证”，其实从没在页面上试过；站点改版后想知道每个选择器当前能命中几个、是否可见、当前标签是否匹配 hosts/pathPrefixes；希望点一下从页面拾取选择器，但又不想 Studio 偷偷点按钮/填表单/触发动作。

**现状依据（PARTIAL/MISSING）**：Studio 已有 Validate（`DPPStudioSheet.swift:91`、`:620-630`）与只读 Test extraction（`:178-214`、`:675-700`，明确不运行 compose/publish/reply），表单采集（`:218-326`），草稿保存（`:645-673`、`DPPAdapterStore.swift:509-522`）。结构校验只有 name/hosts/prefixes（`DPPAdapterAuthoring.swift:9-23`）；`DPPOpsContract.report` 只针对 ops，非 ops 在 `DPPOpsContract.swift:112-113` 直接返回空诊断，错误全是 `[String]`（无 severity/code/path）；协议解码警告未被 Studio 消费（`DesireProtocol.swift:506-660`）。`verifiedAt: Date()` 在保存时无条件写入（`DPPStudioSheet.swift:657`）。`DPPAdapterVerifier` 只对单个匹配标签查 `views[*].item` 数量（`DPPAdapterVerifier.swift:37-53`、`DPPSettingsSection.swift:343-366`），无字段/信号/可见性/歧义/host 匹配与页面就绪；无目标命中预览。拾取器/Javascript 高亮能力已存在但未接 Studio：`WebView.swift:497,505,2196-2240`、`element-picker.js:16,58-62`、`dom-tools.js:724-745`（`highlight` 工具），Agent 工具 `pickElement`（`BrowserToolProvider+DOMTools.swift:2592-2623`）；`PageActionPreviewCore` 已有只读动作步骤摘要（`PageActionPreviewCore.swift:7-56`，仅审批卡用）。桥只有 `/dpp/adapters/draft` 保存+校验（`AutomationServer.swift:3169-3210`）、`/page/extract`、`/panel/snapshot?name=dppstudio`（`:12892-12938`），无无写入校验/目标预览端点。

**设计契约**：
- 新增 Foundation-only `Features/Agent/PageProtocol/DPPStudioValidationCore.swift`（进 harness）：
  - `Severity: String { error, warning, info }`
  - `Diagnostic: Equatable, Codable { severity, code, path, message }`；`Report { diagnostics, errorsCount, warningsCount, valid: Bool, actionPlans: [ActionPlan]? }`。
  - `validate(protocol: DesireProtocol?, structural errors from DPPAdapterAuthoring, download errors/warnings from download rules validation, decodeWarnings: [String], rawJSONError: String?)`：合并现有各校验结果并映射稳定 code/path；纯函数不访问文件/网络/Store。规则：非法 JSON→`protocol-unreadable` path `protocol` error；解码警告→`decode-warning` path `protocol.warning[i]` warning（逐条保留原消息，不改写原文）；结构：`adapter-name-empty`、`adapter-host-invalid`、`path-prefix-invalid`；ops 已有规则映射 `ops-action-run-empty`、`ops-action-run-not-array`、`ops-compose-missing`、`ops-publish-missing`、`ops-reply-missing`、`ops-placeholder-invalid`、`ops-signal-missing`、`ops-minus-view-unknown` 等（逐一映射现有 `DPPOpsContract.Report` 文本产生点，进入实施前先列全表，不改 ops 规则本身）；非 ops 通用检查：无 views→`no-views` warning、view item 空/空白→`view-item-empty` error、field selector 空白→`field-selector-empty` error、action 空名/重名→`action-name-empty`/`action-name-duplicate` error、action `run` 存在但非数组→`action-run-not-array` error、未知顶层/视图键由解码警告给 warning；下载规则错误/警告映射 `download-rule-invalid`/`download-rule-warning`；步骤 DSL 解析错误复用 `PageActionPreviewCore` 的错误→`step-plan-invalid` error 并带步骤 path；`actionPlans` 对每个 action 的 run 步骤产出只读摘要（复用 `PageActionPreviewCore`，敏感值沿用其脱敏；没有任何执行语义）。错误顺序稳定：errors 按 path 字典序+code，warnings 保留来源顺序后一次性排序，同 path/code 去重仅保留首条。**不静态判断 CSS 选择器语法**（运行时预览负责 `selector-invalid`）。
  - `PreviewModel`：`selectorRows: [TargetRow]`（按协议路径稳定顺序：views item/fields、preconditions、signals、actions 中引用的 selector），`TargetStatus: found|multiple|visible|missing|invalid` 约定：给定 `count/visibleCount/error` 派生：`invalid` 当 JS 异常；`missing` count=0；`visible` count≥1 且 visibleCount≥1；`multiple` count>1 且无可见? 更清晰为 `hit` 枚举 + 独立 `count/visibleCount`：`status {missing, found, invalid}`，`visibility {visible, hidden}`；final 判定 = `invalid`（异常）> `missing`（count0）> `ambiguous`（count>1）> `visible`（count≥1 visible≥1）> `hidden`（count≥1 全隐藏）。列：`path, role("view-item"|"field"|"precondition"|"signal"|"action-step"), selector, status, count, visibleCount, rect?{x,y,w,h}`（只返回首个匹配的取整矩形，页面坐标；不返回元素文本/属性/HTML），`error?`（仅选择器解析错误本地化键/短码）。`hostMatched`、`pathMatched`（用适配器现有 `matches(url:)` 或等价纯函数拆分 host/path 判断，路径空前缀匹配规则与运行一致），`pageState {ready, loading, no-tab, unsupported}`；`protocolValid: Bool` 供 UI 提示“协议校验未通过仍可看目标命中，但不可保存为已验证”。选择器去重但保留多个 path 引用（同一 selector 多处共享一个结果，rows 仍按 path 列出但复用查询结果）。
  - 上限/校验：请求里能够由服务端从协议推导 selectors（主路径）时不在外部接受任意 selector 列表；若允许显式 selectors 调试，最多 64 条、每条 ≤512 字符、去空白拒绝空串、拒绝控制字符；总响应 rows 上限 256，超出标记 `truncated:true` 只保留前 256。选择器在页面中的查询只读，不拼接进 JS 源码：用 `callAsyncJavaScript` 参数名（字典键=包装函数形参名）传 JSON 值（字符串序列化用 `.fragmentsAllowed`），脚本仅 `document.querySelectorAll` + `getBoundingClientRect` + `getComputedStyle`/`checkVisibility` 可见性（无写入/无事件/无滚动）。
- 桥/端点：
  - `POST /dpp/studio/validate`：body `{protocolText?: string, protocol?: object, name?, hosts?: [string], pathPrefixes?: [string], downloadEnabled?: bool, downloadRules?: object}`；执行上述纯 Core；**零 Store 写、零网络、零 WebView**；返回 `{ok:true, valid, errors, warnings, actionPlans?}` 或请求形状非法 `invalid-query`。错误可点定位由 UI 的 path 字段处理。
  - `POST /dpp/studio/preview`：body `{protocol: object, name?, hosts?: [string], pathPrefixes?: [string], highlight?: bool}`（主路径 selectors 从协议推导；可选 `selectors?: [string]` 仅调试且受限）。校验协议 JSON；active tab 不存在→`no-tab`（`ok:false`）；有活动标签但 origin 不可访问→`unsupported`；始终只读当前活动标签顶层 document；返回 `{ok:true, urlHost, pathMatched, hostMatched, pageState, protocolValid, targets:[…], truncated, compatibility:{ dialogBanner? } }`，不返回全 URL 查询参数/页面正文/cookie；`highlight:true` 仅在显式请求时执行已有临时高亮（滚动并闪描边，仍不填值/不点/不提交/不写 storage/不派发业务事件；默认 `false`）。`ep()`/`docs/BRIDGE.md` 同步。
  - `POST /dpp/adapters/draft` 保留；保存不再由服务端无条件盖 `verifiedAt`（若 body 带 `verified:true` 也须校验与最新预览指纹一致？更简：draft 端点只接受可选 `verifiedAt` 且不自行生成，由 Studio 在“校验+预览通过后未再修改”时传入当前时间；旧调用不传则新草稿 `verifiedAt=nil`，已有适配器编辑未验证则清空；旧保存后自动 `Date()` 的 Studio 路径删除）。`verifiedAt` 语义 = 最近一次在匹配页面成功预览/验证且协议与 hosts/prefixes 指纹未变；手动编辑任何选择器/顶层字段后清 Studio 本地 `lastPreview`；管理器展示“从未验证/已验证/上次验证”仍有既有健康页。不做自动停用阈值变更。
- Studio UI（`DPPStudioSheet` + 可拆 `DPPStudioValidationView.swift` / `DPPStudioPreviewSection.swift`）：
  - Validate 结果面板分组 Errors / Warnings / Info，行内显示 severity 图标 + path（等宽截断，hover 完整）+ message；顶部摘要 `N errors · M warnings`；`valid` 状态与之前逻辑一致，Save as draft 在 errors>0 时仍禁用（保持现有）；点击 diagnostic path 对表单/JSON 模式定位（JSON 模式按 path 段高亮？若实现成本高，至少显示复制 path，不大改编辑器）。
  - 新增只读目标预览区：顶部状态条 `Active tab: example.com — matches adapter hosts` / `Host does not match (adapter: a.com; current: b.com)` / `Page is still loading — targets may change`；按钮 `Refresh Preview`（AX `dppstudio.preview.refresh`，空/表单编辑后手动触发或 debounce，不自动在每次键入狂查）；表格列：Path / Selector（截断等宽）/ Status（Found ×N、Multiple ×N、Visible/Hidden、Missing、Invalid）/ Rect / Action；行内 `Highlight` 按钮仅在 hostMatched 且 found/multiple 时可用（调用 preview `highlight:true` 或专用同一只读路径；视觉提示 1.5s）; 顶部明确标签 `Read-only preview — does not fill, click, submit, or change page data.`；不提供 Execute/Run 按钮（F-05 后列）。
  - 选择器字段拾取：Studio 结构化表单中的 selector 输入行（views item/fields/preconditions/signals/action steps 若可枚举）旁加 `Pick` 按钮（AX `dppstudio.pick.<path>`），点击设 `browser.elementPickIntent = .dppStudio`（复用已有 `onDPPStudioPick` 回调），收到选择器写回该字段并清除本地 verified 标记；关闭 sheet 取消意图；JSON 模式提供顶部“Pick selector”按钮，把拾取结果填入只读 `pickedSelector` 栏并带 Copy 按钮（不尝试在自由 JSON 文本里定位）。不改变 Agent `pickElement` 行为/工具契约。
  - 线框：
    ```
    Studio — Acme Jobs                                          [Validate] [Save Draft]
    ┌ Validation: 1 error · 2 warnings ──────────────────────────────────┐
    │ ✕ views.list.item            view-item-empty   Selector is empty   │
    │ ⚠ protocol.warning[0]        decode-warning    Unknown field …     │
    └────────────────────────────────────────────────────────────────────┘
    ┌ Target preview (read-only) ───────────────────── [Refresh Preview] ┐
    │ Active tab: acme.example — host matches, path matches   Read-only │
    │ Path                 Selector          Status       Rect      Act  │
    │ views.list.item      .job-card         Multiple ×4  —          [Highlight]
    │ views.list.title     .job-title        Visible ×4   (12,40…)   [Highlight]
    │ views.detail.salary  .salary           Missing ×0   —          —   │
    │ views.detail.bad     [[bad              Invalid      —          —   │
    └────────────────────────────────────────────────────────────────────┘
    ```
  - 快照 fixture `dppstudiovalidation`、`dppstudiopreview`（固定诊断/目标行，数据 `init` 备好）；AX ids：`dppstudio.diagnostics.summary`、`dppstudio.diagnostic.<index>`、`dppstudio.preview.status`、`dppstudio.preview.readonly`、`dppstudio.target.<path>`、`dppstudio.target.highlight.<path>`、`dppstudio.pick.<path>`；新文案三语。
- 兼容/安全：无新持久字段/无新同步域；`DPPAdapter.verifiedAt` 是既有可选时间字段语义澄清，旧适配器保存的旧时间保留显示（不追溯改旧值）；预览默认零写入、零输入/点击/提交事件、零存储写入、零滚动，E2E 用页面事件哨兵与 MutationObserver 断言；不跨源 iframe、不执行页面提供的脚本、不在后台标签跑；不返回页面正文/cookie；错误路径/消息不包含秘密；不自动启用适配器、不改健康连续失败阈值；highLight 仅是显式临时视觉路径。

**实现拆解**：① `DPPStudioValidationCore` + harness（bundle 协议夹具、诊断映射/排序/去重、目标行去重/上限/状态真值、fingerprint）；② `/dpp/studio/validate`、`/dpp/studio/preview` + 只读提取脚本 + 桥护栏/上限 + `ep`/文档；③ Studio 诊断/目标预览/只读指示/错误状态/`verifiedAt` 指纹与保存路径；④ 拾取器接线/Highlight 显式动作/三语/AX/快照；⑤ `tests/dpp-studio-preview-e2e.py` + `targeted.json` 注册 `dpp-studio-preview`；⑥ 回归 `dpp-forms`、`dpp-adapter`、`dpp-adapter-health`、`dpp-consistency`、静态门。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 诊断映射覆盖所有已映射 code/path（非 ops 不再空）；顺序稳定、同 path/code 去重、errors/warnings 计数；JSON 坏/解码警告/下载规则/step DSL；目标状态真值（invalid/missing/ambiguous/visible/hidden）、选择性去重、上限截断、fingerprint 变化检测；actionPlans 脱敏不泄值、无执行语义 |
| E2E（`dpp-studio-preview-e2e.py` ≥14） | 假页面 fixture（唯一/多个/缺失/非法 selector、隐藏节点、登录墙/加载中、另一 host）；`POST /dpp/studio/validate` 对坏 JSON/非 ops 字段/ops 缺失返回结构化 diagnostics 且不写 Store、不访问页面；`POST /dpp/studio/preview` 返回 hostMatched/row counts/visible/rect/status，选择器错误为 invalid；预览前后页面 `window.__writes` 哨兵（input/click/submit/change）计数 0、`document.body.innerHTML`/DOM mutation 计数 0（默认 highlight=false）、scrollY 不变；目标命中不影响页面 URL/历史；无活动标签/不支持页面错误码；显式 highlight=true 仅滚动/临时样式且仍无表单/事件/存储写（在可用环境断言，否则单独检查）；Studio 保存草稿未预览时 `verifiedAt` 为空/旧值，预览通过后保存才写入，改字段再保存清空；`dppstudiovalidation`/`dppstudiopreview` 快照可见；非 ops 协议显示诊断与目标行 |
| 回归 | `dpp-forms`、`dpp-adapter`、`dpp-adapter-health`、`dpp-consistency`、`run.sh` 静态门；不跑全量 agent-eval |

**边界/不宣称**：不做动作试跑/执行/结果回执（F-05）；不保证所有 CSS selector 语法与服务端假阳性（运行时异常回报 invalid）；不验证跨源 iframe/Shadow DOM/closed shadow（预览只顶层 document，UI 说明边界）；不自动修复选择器；不改变适配器健康自动停用算法、不提高权限；不把 `verifiedAt` 当运行时健康保证（只表示最近预览匹配）。

## 5. ④ W-05 研究简报论断—来源—时间可核查（P1 · 自动化/研究简报）

**用户场景**：用户拿到一份研究简报，里面 `[2]` 标了引用但那个来源其实登录墙打不开，或者整段结论没有引用；摘要说有 5 条引文未核验却看不到是哪 5 条；来源列表只有标题/域名，用户分不清页面写的发布日期、更新时间与系统什么时候抓的，也不知道有多少候选被预算悄悄略过、搜索是否失败过；转交给别人前想确认产出的 `brief.md`/JSON 与内存一致、旧简报升级后还能不能解读。

**现状依据（PARTIAL/MISSING）**：模型与核心已有 `ResearchBriefSource`（id/title/url/domain/publishedAt 原串/fetchedAt/excerpt/gated/note，`ResearchBriefModels.swift:29-43`）、`ResearchBriefPoint`（sourceID/point/quote/verified，`:50-56`）、`ResearchBriefDocument`（sections markdown/points/计数/状态，`:58-93`）；`parsePoints` 对引文 `verifyQuote` 做归一化包含核验（`ResearchBriefCore.swift:46-63,168-172`）；`sanitizeReferences` 只清越界 `[n]`、`flagUncitedBullets` 只查列表项数字引用（`:100-155`）；`render` 输出来源计数（排除 gated/note）与未核验/越界/未引用/截断/错误计数（`:177-252`）；Composer 在成文时构造来源、`fetchedAt: Date()` 是成文时间而非抓取完成时间（`ResearchBriefComposer.swift:51-69`）、把未核验引文只计数（`:93`）；Service 截断搜索候选（`ResearchBriefService.swift:244`）、吞掉搜索异常返回空（`:219-238`）、失败来源记自由 `note`（超时/http-404/empty/budget/gated）且重定向后用最终 URL 覆盖原请求（`:244-292` 一带）；Fetcher 从 meta 读发布时间为未解析原串、无更新/时区区分（`ResearchBriefPageFetcher.swift:68-88`）；Store 写 `meta.json`/`brief.md`/`sources.json` 但无写后回读（`ResearchBriefStore.swift:52-70`）；UI 只有来源数/未核验徽标与来源行标题/域名/gated/note（`ResearchBriefsPage.swift:154-217`），无证据面板/失败归因/时间；桥 `/research/briefs*` 返回文档 JSON 与 markdown（`AutomationServer.swift:8103-8230`）。

**设计契约**：
- 模型增量（全部 Optional + 手写 `decodeIfPresent`，旧文档缺键正常解码，不迁移/不改旧 `brief.md`）：
  - `ResearchBriefSource.failureKind: String?`（标准化失败类）；`requestedURL: String?`（发生重定向时保留请求前 URL）；`updatedAtRaw: String?`（页面 meta 提供的更新时间原串，独立于 `publishedAt`）；`fetchedAtIsActual: Bool?`（新写入 `true` 表示 `fetchedAt` 为抓取完成实际时刻；旧文档 nil 不冒称为抓取时间）。
  - `ResearchBriefDocument.skippedCandidates: Int?`（超出候选/深度预算未抓取数）；`searchFailureCount: Int?`（搜索异常次数，原接口吞异常仍保留但改为计数+记录可见提示，不中断流程）；`readback: ResearchReadback?`（`{at: Date, ok: Bool, issues: [String], documentVersion: Int}`，只记录校验摘要，不存正文；旧 nil 不宣称已回读）。
  - 原 `note` 保留兼容；`gated` 保留兼容。
- 新增/扩展 Foundation-only `Features/ResearchBrief/ResearchEvidenceCore.swift`（进 harness；不改 `ResearchBriefCore` 既有公共行为之外的必要扩展）：
  - `FailureKind` 映射旧 note：`fetch-login`（gated/note login）、`fetch-timeout`、`fetch-http-404`（其它 HTTP 需要实际 status 存码：新增 kind 按实际 4xx/5xx 细分 `fetch-http` 并在 message/note 保留原状态文本？更减：`fetch-http` 通用 + 旧 404 映射为 `fetch-http`，note 保留原串；为了可读，core 可保留原 note 展示）、`fetch-empty`、`fetch-budget`、`fetch-invalid-url`、`fetch-search-failed`、`unknown`。新失败统一写入 `failureKind`，`note` 仍写人类可读原串。
  - `TimeInfo {publishedDate: Date?, publishedRaw: String?, publishedHadTimezone: Bool, updatedDate: Date?, updatedRaw: String?, fetchedAt: Date, fetchedAtIsActual: Bool, briefCreatedAt: Date}`；`parseFlexibleTimestamp` 支持 ISO8601 带时区、RFC 822/1123、`yyyy-MM-dd HH:mm[:ss] [ZZZ]`、纯日期 `yyyy-MM-dd`（纯日期只给日期不做 0 点伪装？输出 `precision: day|instant`），不臆造缺失时区；无法解析保留原串标“原始标注”；显示逻辑不用相对“N 天前”当事实，只显示绝对时间/“早于简报 N 天”；不推断事件日期（页面未明确标注事件时间时不生成）。
  - `ClaimEvidence`：把最终 `sections` 的 Markdown 正文按块/句/列表项解析为 claim 单元（保留稳定序号/分节，纯文本解析规则覆盖段落、列表项、引号块；表格行内引用作为所属段落引用合并，代码块不当作论断；避免把标题当 claim）；为每个单元抽取 `[n]` 引用（支持 `[1,2]`? 按现有语法数字方括号，兼容逗号分隔引用解析若现有允许；不把 URL/脚注误认）。`citationIDs` 去重按序；`status`: `cited`（至少一个有效引用、没有无效引用且所引来源都 readable）／`cited-unverified-source`（有引用但任一被引来源为 gated/failed/empty 无正文）／`invalid-ref`（只含越界引用，已被清理但来源单元仍可见）／`uncited`（无引用）／`mixed`? 需真值表清晰：
    - 无任何引用 token→`uncited`
    - 有 token 但全部越界→`invalid-ref`
    - 有效引用 ≥1 且含越界 token→`partial-invalid-ref`（同时列出越界）
    - 有效引用全部指向可读来源→`cited-readable`（若引用来源有 verified point 则附 quoteEvidence; 不声称语义蕴含）
    - 有效引用中有 gated/failed 无正文来源→`cited-unavailable-source`
  - `QuoteFinding {sourceID, sourceTitle, point, quote, verified, status}`：所有 `document.points` 中 `verified == false` 逐条列出（不截断，最多按现有生成点数）；附带该来源 title/domain。`SourceCoverage`: `total, readable, gated, failed, skippedCandidates, searchFailureCount, uniqueDomains, citedSourceIDs, uncitedSourceIDs`；`EvidenceReport {claims: [ClaimEvidence], quoteFindings: [QuoteFinding], coverage, times: [TimeInfo], droppedRefs, unverifiedQuotes, uncitedClaims, uncitedBullets, ... }`；由 `document` 确定性派生（不依赖新持久字段；旧文档也能产出，只是新失败 kind/时间/跳过计数为 legacy 未知）。桥/UI 返回 claim 文本可以（文档本身已是用户可见），但 `meta` 日志不写正文/引文。
  - 引用—引文关系诚实：`ClaimEvidence` 对每个 cited source 列出该来源的 `verifiedQuotes`（来自 points），UI 标“该来源有已核验引文”，不声称该 claim 逐字来自该 quote；若同一 claim 文本包含 todo 或 quote 命中也只作为“机械命中”信息；总报告明确 `semanticEntailmentChecked: false` 或文字说明，不假称已证实论断。
  - `render(_:)` 扩展（新写/用户显式导出时生效；旧 brief.md 不重写）：保留既有标题/元信息/分节/宿主重建来源列表/说明；增加“核查摘要”与“来源状态”小节：来源行追加状态标签（readable/gated/failed kind）、`Published`/`Updated`（原串或规范化）/`Fetched`（仅当 `fetchedAtIsActual==true`；旧值标 `Recorded`）/重定向 `Requested → Final`；失败/门控来源逐条列出；未核验引文逐条列出 `来源 + point + quote`；>`未引用来源`列表与 `无引用论断` 计数（可为节选/全部? 为了简洁：未引用论断列首条 20 个并标注总数，完整在 JSON/UI；但“不只报引用数量”要求可见；UI 完整，Markdown 列全部无引用论断的编号+摘录前 80 字，避免 brief 膨胀；写清楚截断规则）。保留旧 Notes 计数向后兼容字段；确定性的 zh/en 文案。
- 服务/时间/重复：
  - `ResearchBriefComposer`/`PageFetcher`：`PageFetcher` 返回 `finalURL`、`requestedURL`、`publishedRaw`、`updatedRaw`、实际完成时间 `fetchedAt`；Composer 用实际抓取时间，旧 `fetchedAt` 语义修复（新文档 `fetchedAtIsActual=true`）；`requestedURL` 仅在 final 与 requested 不同时写；`publishedAt` 保留原串；`updatedAtRaw` 写 meta 的更新时间（区分现有 `og:updated_time` 不要混进 published；先验证现有抓取 selector 的表：`article:published_time`/`date` 当前作为 published，“og:updated_time”当前也被放 published 的 bug 需拆到 updated 或保持原字段？设计：published 优先 `article:published_time`/`datePublished`/`date`；updated 用 `article:modified_time`/`dateModified`/`og:updated_time`；两者都不猜，若只有 `og:updated_time` 则 published 为空 updated 有值；进入实现时核对现有 meta 读取单例并加测试）。
  - 候选/去重：Service 统计超出 `limit` 的候选为 `skippedCandidates`（不存被跳过 URL 列表，避免膨胀）；搜索失败计数 `searchFailureCount` 而非假装无结果；seed/final URL 规范化去重（去掉 fragment、host 小写、尾斜杠规范化；不猜测跨域 canonical/独立作者）：重复 seed/重定向到已抓 URL 标记 `duplicate` 并合并，不再抓第二次；来源保留 requestedURL；统计 `uniqueDomains`；不声称“独立来源”。
  - 写后回读：`ResearchBriefStore.save` 写 `meta.json`/`brief.md`/`sources.json` 后独立读回解析并比对文档 id、计数、章节数、来源数、状态与生成的 markdown 关键结构（标题/来源锚点/核查摘要存在；旧文件无需回读）；成功写 `readback{ok:true}` 到 `meta.json`（要不要二次写导致回读不一致？设计：先写 payload 三文件→读回比对 payload→若通过再把带 `readback` 的 meta 原子重写并再次读回 id/readback 标记；任何读回/写失败把文档状态置 `error:"readback-failed"` / `"write-failed"`，不报告 ready；正文文件不写坏，沿用原子写与 `.bak` 规则）。
- UI `ResearchBriefsPage.swift`（可拆 `ResearchEvidencePanel.swift`）：
  - 顶部覆盖摘要条：`N sources · R readable · F failed/gated · U uncited claims · V unverified quotes · X candidates skipped` + 状态徽标（如果 `readback.ok==false` 显示错误）；主区域分段/标签“Brief / Evidence / Sources”或同一详情内三个 section（保持现有风格，避免大改导航）：Brief 保留现有 Markdown；Evidence 列无引用/引用失效/引用不可用来源的论断行（编号、节标题、claim 截断、引文状态、可展开/复制），以及“未核验引文”每条的来源/point/quote/原因；Sources 每行显示标题、域名、状态（Readable/Gated/Failed + failureKind 本地化文案）、Published/Updated/Fetched 时间标签（`Fetched` 旧数据不写实际时间，写 `Recorded`）、requested→final（若重定向）、原文链接与失败原因；旧文档显示 `Legacy record` 提示；明确说明“证据为机械核对：引用编号、来源可读性与逐句引文命中；未做语义蕴含判断”。
  - 线框：
    ```
    Research Brief · “AI browser automation”
    5 sources · 3 readable · 1 gated · 1 failed · 2 uncited claims · 1 unverified quote
    [Brief] [Evidence] [Sources]                         [Export .md] [Export .json]
    Evidence
      ⚠ Uncited claim  §2 ¶3   “Local-first tools reduce…”                 [Copy]
      ✕ Citation unavailable  §3 ¶1  cites [4] — Source 4 (login wall)
      ✓ Quote verified  Source 2 “…” — claim §1 ¶2 cites [2] (quote in source)
      Unverified quote  Source 3  point “…” quote “…”  (not found in excerpt)
    Sources
      [2] Example Blog · example.com · Readable
          Published: 2025-03-02 · Updated: — · Fetched: 2026-12-17 10:02
      [4] Members Only · forum.example · Gated (login) · Requested: /post/7 → /login
    ```
  - 快照 fixture `researchbriefevidence`（固定含 failed/gated/uncited/unverified/redirect/time 的文档，init 备好）；AX `research.evidence.summary`、`research.evidence.claim.<index>`、`research.evidence.quote.<index>`、`research.sources.row.<id>`、`research.sources.time.<id>`；新文案三语。
- 桥/文档：`GET /research/briefs/state` 保留现有文档 JSON 与 `markdown`，新增派生 `evidence`（claims/quoteFindings/coverage/times）、`readback`；`GET /research/briefs` 列表新增 `coverage` 摘要/`readbackOK` 字段（保留旧键）；`toexcerpts` 仍只输出 verified quotes（不把未核验引文塞给下游）；`ep()`/`docs/BRIDGE.md` 同步。无新 Agent 工具名。

**实现拆解**：① Optional 模型字段与旧解码 + 失败 kind/时间解析/evidence 派生/render 扩展 Core + harness；② Fetcher/Composer/Service：实际抓取时间、published/updated 分离、requestedURL、失败 kind、候选/搜索计数、URL 去重、Store 写后回读与失败态；③ UI 摘要条/Evidence/Sources 面板/AX/快照/三语；④ 桥 `state`/list 扩展与 `ep`/文档；⑤ `tests/research-evidence-e2e.py` + `targeted.json` 注册 `research-evidence`；⑥ 回归 `research-brief-e2e`、harness 旧 Core 用例、静态门。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 旧 `ResearchBriefSource/Document` 缺新字段解码；旧 note→failureKind 映射（gated/timeout/http-404/empty/budget/http/未知）；时间解析 ISO8601/RFC1123/带时区/纯日期/非法原串/时区不臆造、published vs updated 不混；claim 解析/引用状态真值（uncited/invalid-ref/partial-invalid/cited-readable/cited-unavailable-source）、URL/代码块不误认；未核验引文逐条列出；覆盖统计（readable/gated/failed/skipped/search fail/uniqueDomains/cited/uncited）；render 确定性含新节且旧字段兼容；readback 比对成功/失配检测 |
| E2E（`research-evidence-e2e.py` ≥14） | 本地假页面（登录墙、404、超时、重复/重定向 seed、正常多时间 meta 页面）+ 假模型/受控 compose 输出（含无引用段、越界引用、伪造引文、合法引文）：完成简报后 `/research/briefs/state` 返回 `evidence` 计数与逐条未核验/无引用/不可用来源、来源时间区分 `published/updated/fetched/requestedURL/failureKind`、`skippedCandidates/searchFailureCount` 准确；`brief.md` 读回含核查摘要与未核验条目、与 JSON 计数一致；`sources.json`/`meta.json`/`brief.md` 写后回读标记 `ok:true`；旧格式简报文件仍可读/派生证据且不写新 `fetchedAtIsActual`；写失败/读回失配注入显示 `readback-failed`/`write-failed` 不报 ready；`researchbriefevidence` 快照可见；`toexcerpts` 仍只含 verified |
| 回归 | `research-brief-e2e`、Research Core/Composer harness、静态门；不跑全量 agent-eval；假端点按登记+收尾清理，不占真实端口 |

**边界/不宣称**：不做语义蕴含/事实核查/自动重写简报；不改变搜索深度/抓取页数与模型提示词目标（除元数据分离与失败显示所需）；不追抓所有重定向/不解析 JS 渲染日期（沿用现有 WKWebView 读取）；不保证页面 meta 时间准确，只如实分开展示来源/原始值与抓取时间；旧简报不做全量迁移/不自动改写 brief.md；不把未核验引文当证据输出到 `toexcerpts`。

## 6. ⑤ V-01 VideoPro 预览/导出对齐证据（P1 · VideoPro）

**用户场景**：用户调完调色、透明画布、LUT、音频响度后预览看起来对，导出后发现颜色/透明边/响度有差异；或不确定是预览用了代理/低分辨率/没做整轨响度导致看起来不同，还是导出引擎真的错了。现在只能靠开发者跑 Python E2E；用户/自动化需要产品内、按需的“导出等价抽帧 + 响度对照”报告，明确哪些差异属预览预期、哪些是导出缺陷。

**现状依据（PARTIAL）**：预览/导出共享 `buildComposition`/视频配置构造器（`VideoEditorStore.swift:2392-2409,2472-2508`），预览有代理表（`:1949-1955`）、1080 短边封顶（`:1971-1977,3717-3734`）与预览票/版本提交（`:1939-1988,2005-2021`），预览不做整轨响度；导出 `VideoExportEngine` 用 `composed(for:)` 应用 loudness 两遍并支持透明画布按背景展平（`VideoEditorStore.swift:2083-2096`、`VideoExportEngine.swift:37-51,74-86,93-138`），但 `exportRaw` 直接调 `buildComposition`（`VideoEditorStore.swift:3569-3575`），`frameImage` 也只调原始 `buildComposition` 且 `fullResolution` 只返 base 尺寸、不应用预设尺寸/alpha/响度（`:3688-3735`）；`VideoExportVerification` 只核时长/轨道/尺寸/可读性（`VideoExportVerification.swift:132-194,261-369`）；`exportReport` 只含元数据（`VideoEditorStore.swift:3341-3368`）；`VideoProCommands` 用 `POST /video/edit` 动作表（`AutomationServer.swift:1519-1521`、`VideoProCommands.swift:752-760`），帧命令只返回预览 PNG（`VideoProCommands.swift:2463-2484`）；已有 Python E2E 做预览/导出差阈值（`tests/video-pro-e2e.py:718-724` 等）但非产品能力。

**设计契约**：
- 共享导出准备（消除参考与真实导出的配置漂移）：抽取纯配置生成/共享 helper `VideoExportPreparationCore`（Foundation-only，进 harness）与 `VideoExportPlan`：由 project/preset/targetHeight/forceAudioOnly/range 产生 `{renderSize, frameRate, expectsAlpha, flattenBackground, usesProxy:false, usesComposedLoudness:true, expectedDuration, targetHeight}`；`renderSize` 复用 canvas `exportSize(presetHeight:)`/natural 换算（与引擎同源函数，不复制第二套舍入规则）；验证真值表：画布横/竖按短边、只缩不放、无画布按高度比例、纯音频忽略画面尺寸、alpha 期望由编码器/预设决定。导出路径 `VideoExportAttempt`（含 raw / engine 分支）与 parity 参考共同消费 `VideoExportPlan`；修正 `exportRaw` 在视频导出时同样走 `composed(for:)`（应用 loudness）与画布背景展平准备（若某预设本身透传/无重编码，则 plan 明确 `transcode=false` 分支，不假装处理）；`frameImage` 增加可选的 `exportEquivalent` 内部路径（参考使用 plan 尺寸/帧率/展平/合成，非预览口径），保持默认预览口径和现有 `frame` 命令输出不变。进入实施先 Go：核对 raw 与 engine 分支的职责，避免改变纯音频/直通导出的预期；若 raw 分支是专门旁路，则 plan 标记 `path: raw/engine` 且 parity 参考按同 path 生成，不能参考一套导出一套。
- 新增 Foundation-only `VideoParityCore.swift`（进 harness；核心算术只接收帧缓冲/指标，不解码媒体）：
  - `Thresholds { maxMeanAbsDiff: Double, maxAudioDeltaDB: Double }`，默认 `6.0`（0...255 平均绝对差，与既有 E2E 口径对齐）、`1.0 dB`；请求可覆盖但 clamp 到合法范围（画面 `0.5...32`、音频 `0.1...6`），非法值报 `invalid-query` 不悄悄改？clamp vs reject：设计拒绝超出范围更明确。
  - `FrameComparison`：输入同尺寸下 sRGB/RGBA8 像素（应用层由 AVAssetImageGenerator 抽出参考/导出帧后统一转成 8-bit sRGB 与背景展平规则）；输出 `{meanAbsDiff, p99AbsDiff, maxAbsDiff, passed}`；`passed = meanAbsDiff <= maxMeanAbsDiff`（p99/max 仅报告不单独否决，避免有损编码边缘尖峰误报）；尺寸不等→`size-mismatch` 错误不计算假指标；空帧/解码失败→`frame-decode-failed`。alpha 期望时额外比较 alpha 通道不合入背景（`alphaMeanAbsDiff` 报告，默认纳入 mean？设计：`expectsAlpha` 时对 RGBA 四通道算差，否则合成到 `flattenBackground` 后比较 RGB；在报告注明比较模式）。
  - `AudioComparison`：参考混音（export-equivalent composition 的 `composed(for:)` 音频）与导出音频分别测 `integratedLUFS`/`truePeakDBTP`（复用 `AudioLoudness`，缺文件测量则在同一文件补只读 AVAssetReader 实现）；输出 `{referenceIntegrated, exportIntegrated, deltaLU, referenceTruePeak, exportTruePeak, deltaTruePeakDB, passed}`；`passed = |deltaLU| <= maxAudioDeltaDB`；无音频轨/静音：两侧都无/低于测量下限→`skipped:true, reason:"no-audio"`，单侧缺失→`audio-track-mismatch` 错误；不凭响度差自动改增益。
  - `ParityReport: Codable/Equatable`：`{kind:"export-equivalent", checkedAt, destination, projectRevision, exportRevision, stale: Bool, thresholds, frames:[FrameComparison], audio: AudioComparison?, passed: Bool, failureCodes:[String], declaredPreviewDifferences:[String], sourceSummary}`；`declaredPreviewDifferences` 从 plan 对比预览 plan 产生（`proxy` 若代理启用/可用、`previewResolutionCap` 若预览尺寸≠导出尺寸、`previewFrameRate` 若不同、`previewSkipsLoudness` 若工程设了 loudness、`previewSkipsAlphaFlatten` 若画布透明且导出具背景/编码器不同、`previewUsesProxy`）；`failureCodes`: `frame-diff-exceeds-threshold`、`size-mismatch`、`frame-decode-failed`、`audio-diff-exceeds-threshold`、`audio-track-mismatch`、`no-video-track` 等；**不阻断/不修改导出文件**。
- Store/命令：
  - `VideoEditorStore` 在导出成功时记录内存 `lastExportContext {destination, exportedAt, projectRevision, presetName}`（不新持久；项目修改后 revision 改变；重启后无上下文）；`exportReport()` 现有键不变，追加 `lastParity` 摘要与 `canParity: Bool`（或仅 `lastParity:null`）；新增 `runParityCheck(destination: URL? = nil, times: [Double]? = nil, thresholds: Thresholds? = nil) async -> ParityReport/Error`：默认目标 `lastExportContext.destination`，若当前 projectRevision != lastExportContext.projectRevision 返回 `stale-export`（提示重新导出；不误报失败指标）；无导出上下文且无显式 destination→`no-export`；显式 `destination` 绕过 stale（报告 `stale:false, context:"explicit-destination"`，仍比较当前工程）；目标不存在/不可读→`output-unreadable`；当前工程空/参考合成失败→`reference-failed`；执行样本时刻默认从导出时长/项目时长取 3 个：`max(0.05, min(duration-0.05, duration*0.15))`、`duration/2`、`max(0.05, min(duration-0.05, duration*0.85))`，或调用方提供 `times` 最多 8 个、每个须在 `[0,duration)` 否则 `invalid-time`（不静默丢弃）；逐帧顺序解码、比较后释放，控制峰值内存；同时测量音频对照（若 project 无音频则 skipped/by request `audio:false`?  design default include audio when tracks; allow `includeAudio?: bool` default true）。
  - 新命令 `POST /video/edit` action `"parity"`（加入 `VideoProCommands.actionNames`，与 `state`/`apply` 同步；`capabilities` 自动含）：参数 `destination?: string`、`times?: [number]`、`maxMeanAbsDiff?: number`、`maxAudioDeltaDB?: number`、`includeAudio?: bool`；结果直接返回 `ParityReport`（或 `{ok:true, report:...}`？现有 action 返回结构对齐：报告顶层 `ok:true` + `report` 键 + 关键摘要 `passed`；错误 `ok:false, code` + message）；`ep()` 说明在 `/video/edit` action 表或单独备注；`docs/BRIDGE.md` 同步。`GET /videopro/diag`/`/state.exportReport` 自动带 `lastParity`。无新路由名，不改 `/video/edit` 其它动作返回结构。
  - 测试缝：在 DEBUG 下可注入 `parity` 的显式 destination/阈值与非常短 fixture（现有夹具视频/生成样本），无需前台；E2E 用现有桥和临时文件即可。
- UI（`VideoExportFailureView` 或新增 `VideoParitySheet.swift` 由导出状态行打开）：
  - 导出成功/已校验后，导出队列/状态行显示 `Check Export Parity…` 按钮（AX `video.export.parity.open`；无导出文件禁用；导出后项目已修改时文案/提示 `Re-export needed` 不发送过期对比）；点击运行（异步，运行中 spinner/可取消只停 UI 等待不杀底层？简单运行中禁用重复触发，最多一个 in-flight），完成后弹出 `VideoParitySheet`。
  - Sheet 内容：标题 `Export Parity · Passed/Failed` + destination basename + 时间；`Reference: export-equivalent (full resolution, export loudness, no proxy)` 说明；帧表列 Time / Reference / Export 尺寸 / Mean diff / P99 / Max / Status；音频行 `Reference -14.2 LUFS · Export -14.1 LUFS · Δ 0.1 dB`（无音频显示 Skipped）；`Preview differences (not parity failures)` 列表逐条解释代理/分辨率/帧率/响度/alpha 展平；阈值来源行；失败时列出 `failureCodes` + 本地化恢复建议（重新导出/检查预设/托盘使用 `Retry` 等，不自动改工程）；“Run Again” 按钮；复制报告摘要（不复制媒体内容）；键值不展示文件绝对路径之外的敏感内容（路径本身可显示为文件名）。
  - 线框：
    ```
    Export Parity · Passed                               [Run Again] [Done]
    clip-export.mp4 · checked 10:42 · reference: export-equivalent
    Frames
      Time    Size        Mean   P99   Max   Status
      0.6s    1920×1080   1.8    9     31    Pass
      3.0s    1920×1080   2.1    10    28    Pass
      5.4s    1920×1080   1.9    8     24    Pass
    Audio   Reference -14.2 LUFS · Export -14.1 LUFS · Δ 0.1 dB (limit 1.0)  Pass
    Preview ↔ Export differences (declared, not failures)
      · Preview used proxy media for this clip
      · Preview capped short side at 1080 (export 1920×1080)
      · Preview skips project loudness target
    ```
  - 快照 fixture `videoparity`（固定报告 passed + 一条 failed/declared differences 场景，init 备好）；AX `video.parity.sheet`、`video.parity.summary`、`video.parity.frame.<index>`、`video.parity.audio`、`video.parity.differences`、`video.parity.run`；新文案三语。
- 兼容/边界：无新持久字段/不改项目文件格式/不写导出文件/不产生新临时文件残留（比较缓冲内存释放）；只读导出与源素材；不改变预览默认分辨率/代理策略/导出编码器枚举/alpha 规则；`frame` 命令默认结果不变（仅内部可选 exportEquivalent 参数不暴露给旧调用）；`exportRaw` 行为修复若触达现有导出测试须先声明为修复并回归；不自动判定裁剪/变速等编辑语义错误，只比当前工程生成的参考与导出像素/音频；音视频时间基准以导出时长与请求时刻为准，抽帧容差 `.zero` 但允许 1 帧内？设计：`AVAssetImageGenerator` requestedTimeTolerance 设为半帧/zero? 为减少编码后期帧时间戳舍入，参考与导出均按同一秒时间戳取帧，容差设 `1/(2*fps)` 秒并在报告中记录实际参考/导出 time？要可重复：抽取时用 `requestedTimeToleranceBefore/After = .zero` 可能因视频末帧/封装时间戳取不到 exact 帧；用 `tolerance = 1 frame duration` and report tolerance? Existing tests sample frame; choose tolerance 0 and fixture regular 30fps; Go verifies. If frame decode fails at edge, user times default inside. State in risk: codec keyframe seeking may impact; use AVAssetImageGenerator exact with tolerance zero gives decode-accurate frames.

**实现拆解**：① `VideoExportPreparationCore`/`VideoParityCore` 纯逻辑 + harness（plan 真值表、阈值校验、帧/音频比较、failure codes、差异声明）；② 导出准备共享 helper 接入 `VideoExportAttempt`/`exportRaw`/参考帧路径，核对现有导出回归；③ 像素/音频比较服务（AVAssetImageGenerator 顺序取帧转 sRGB/RGBA8、背景展平、`AudioLoudness`/文件音轨读取、内存释放）；④ Store `lastExportContext`/revision/`runParityCheck`/错误码、`VideoExportReport` 增补；⑤ `VideoProCommands` `parity` 动作 + `actionNames`、`ep`/文档；⑥ UI 按钮/Sheet/AX/快照/三语；⑦ `tests/video-parity-e2e.py` + `targeted.json` 注册 `video-parity`；⑧ 回归 `video-pro-e2e`（全量含既有预览/对照）、`video-alpha-export`、`video-frame-export`、`video-lut-export`、`video-mix-snapshots`、`video-preview-lifecycle`。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 导出 plan 尺寸/帧率/alpha/响度/raw-vs-engine 真值表；帧比较同尺寸 identity=0、单通道 1 级差、阈值边界、尺寸不等/空帧错误；alpha 模式 vs RGB 展平；音频 Δ 边界/静音 skipped/单侧缺失错误；阈值越界 `invalid-query`；`declaredPreviewDifferences` 各场景；报告 failureCodes/汇总 passed 真值 |
| E2E（`video-parity-e2e.py` ≥14） | 夹具：红蓝/色块+身份 LUT+透明画布+双频音频；导出后 `POST /video/edit {"action":"parity"}` 返回 passed、尺寸/帧数/timestamps 正确、阈值生效、音频 delta 在界内；修改阈值到极低（或显式 destination 指向另一颜色的导出文件）得到 failed 且 `frame-diff-exceeds-threshold`/`audio-diff-exceeds-threshold`；导出后改工程再 parity 默认目标返回 `stale-export`，显式 destination 可对照并标 explicit context；无导出/坏路径/不支持时间/坏阈值错误码；`/video/edit` state `capabilities` 含 `parity`；`exportReport.lastParity` 在运行后出现、导出其它动作键不变；`videoparity` 快照可见；正常导出未被自动 parity 拖慢（运行前后 exportReport/耗时口径）；不占前台/不请求系统授权 |
| 回归 | `video-pro-e2e`（至少核心全量，记录已知代理预览旧项若复现）、`video-alpha-export`、`video-frame-export`、`video-lut-export`、`video-mix-snapshots`、`video-preview-lifecycle`、`video-export-diagnosis`、静态门 |

**边界/不宣称**：不替代编码器/色彩管理正确性认证，不证明所有设备播放器一致；只在当前工程、当前导出预设、当前本机解码路径上给出可复现指标；不改预览默认体验（代理/1080 仍为性能设计）；不自动修改工程或重导出；不支持 HDR/10bit 色深对照（V-05 后列）；不保证显式 destination 与其它工程匹配，报告只如实对照；不承诺跨重启保留上次导出上下文（无持久字段，重启后需显式 destination）。

## 7. ⑥ I-03 ImagePro 对象重编辑保持矩阵与裁切/蒙版对齐（P1 · ImagePro）

**用户场景**：用户在 ImagePro 里给图片加了可编辑文字/形状与蒙版，非破坏裁切并缩放导出后，发现导出丢了裁切；再把裁切“应用到图层（flatten crop）”后，蒙版错位、文字/形状回到原坐标、重开工程 PSD 调整元数据也不见；用户需要清楚哪些变换会保持可编辑对象、哪些按设计烘焙为像素，并通过工程重开/再编辑/导出保持对齐。

**现状依据（PARTIAL）**：非破坏裁切 `setCrop` 只改 `cropRect` 并压撤销，不碰画布/位图/规格（`ImageEditorDocument.swift:2282-2296`），`croppedForExport` 消费它（`:2307-2310`）；对象模型/规格已有（`ImageEditorTool.swift:226-292`：文本 anchor/inkBox/pathLayerID/pathGeometry、形状 from/to/归一化 `pathContours`；矢量蒙版归一化层内坐标 `VectorMaskCore.swift:6-8,51-65` 与栅格应用 `ImageEditorRaster.swift:262-268`）；工程读写/恢复已带 crop/bitmaps/masks/text/shape/vector specs（`ImageEditorProject.swift:14-103,112-194`、`ImageEditorSession.swift:584-730`、`ImageEditorDocument.swift:707-765`）。缺口（代码确认）：破坏式 `flattenCrop()` 清 crop 后 `crop(to:)`，而 `crop(to:)` 只裁 `bitmaps` 不裁 `masks` 也不平移/重映射 `textSpec`/`shapeSpec`/`pathGeometry`（`ImageEditorDocument.swift:2299-2329`），`straightenAndCrop` 至少裁了 masks（`:2331-2358`）；`bakeLayerGeometry` 对旋转/缩放的文字/形状有意烘焙成像素（`:1921-1976`）；`ImageEditorSession.export` 当 `scale != 1` 时用未裁切 `composite` 计算尺寸并缩放（`:1180-1195` 一带），丢 `cropRect`；工程解码 `LayerRecord.init(from:)` 漏解 `psdAdjustment`（`ImageEditorProject.swift:145-194`，字段 `:67` 写入 `Session.swift:682`）；桥 `state` 只有 shape/vector 摘要（`ImageEditorCommands.swift:2438-2485`）；现有 E2E 只测维度/undo/重开/合成样例/导出提示，没有规格保持断言（`image-crop-e2e.py:116-174`、`imagepro-e2e.py:865-901`、`image-vector-mask-e2e.py:132-150`、`image-export-integrity-e2e.py:108-170`）。

**设计契约**：
- 新增 Foundation-only `Features/ImagePro/ImageGeometryTransformCore.swift`（进 harness；纯矩形/点/归一化几何，不碰 CGImage）：
  - 坐标模型明确并写入注释：绝对画布像素坐标（text `anchorX/anchorY/inkBox`、shape `fromX/fromY/toX/toY`、`cropRect`/mask rect 等）与相对层位图的归一化点（`pathContours`、vector mask normalized points，范围可超出 0...1 时的明确策略）。
  - `translate(point/rect, by: dx, dy)`、`subtractCropOrigin`；`remapNormalizedPoints(points, oldSize: width, height, cropRect, newSize)`：旧绝对坐标 = u*oldW, v*oldH；新归一化 = (oldAbs - cropOrigin)/newW,newH；不 clamp 到 0...1（裁剪后的部分由画布/渲染裁掉，避免改变未出界部分形状）；若新尺寸为 0 拒绝。
  - `canvasAfterCrop(oldCanvas, cropRect)` 校验 cropRect 整数像素、非空、在旧画布内（对齐现有规范化规则；非法返回 `crop-invalid` 复用现有错误，不新造无意义码）。
  - `textSpecAfterCrop`（平移 anchor/inkBox；路径文字/`pathLayerID/pathGeometry` 随所属层归一化重映射；保持相对关系）、`shapeSpecAfterCrop`（平移 from/to；归一化 pathContours 重映射）、`vectorMaskAfterCrop`、`rasterMaskAfterCrop`（栅格蒙版按同 cropRect 裁切尺寸）；
  - `scaledExportSize(croppedSize, scale)`：先裁切尺寸再乘 scale，与现有导出尺寸规则/取整一致（进入实施时对齐 `ImageEditorSession` 现有取整规则并用夹具锁定）；`cropCompositedDimensions(cropRect, scale)` 真值表：scale=1 保持 crop 尺寸、scale=1.5/0.5 基于 crop 尺寸不放大未裁区域；非法 scale≤0 现有校验拒绝。
  - 矩阵枚举 `PreservationOutcome: String { preserved, remapped, declaredBaked, unsupported }` 与规则（文档 + Core 可查表驱动测试/桥字段）：操作 `setCrop`（非破坏）→对象规格 `preserved`、蒙版 `preserved`、cropRect 生效于导出；`flattenCrop`/`crop(to:)` → 纯平移文字/形状 `remapped`（规格保持可编辑且对齐）、路径/形状归一化点 `remapped`、栅格蒙版随裁切、矢量蒙版 `remapped`；带旋转/缩放的文字/形状由既有 `bakeLayerGeometry` → `declaredBaked`（烘焙为像素层，不再保留可编辑规格）；隐藏层/不可见对象同样按坐标规则保持其可编辑状态；工程保存/重开 → 上述规格/蒙版/`psdAdjustment` `preserved`；无“自动恢复已裁掉的可编辑规格”（破坏式裁切仅保留裁切后坐标系中的对象几何，裁剪范围外像素/对象内容丢弃）。
  - `persistence` 清理：核对并修复 `LayerRecord` 解码 `psdAdjustment`（Optional `decodeIfPresent`），与写入对称；不改工程 schema 版本（不新增必填键）。如 `psdAdjustment` 为既有非 Optional 字段，旧文件缺键安全性须在 Core/测试证明（新增字段才 Optional，旧字段已有写入；读取缺失保持默认 nil/空，不使旧工程失败）。
- 文档/导出接线（`ImageEditorDocument`/`ImageEditorSession`/相关导出）：
  - `crop(to:)` 统一走 Core：裁 `bitmaps` **与 `masks`**、平移所有绝对对象规格、重映射归一化路径/矢量蒙版；`flattenCrop`/`straightenAndCrop` 若走各自路径，确保同样处理或共用同一 helper（旋转拉伸的 straighten 语义按现有变换保留，本项只保证其裁切阶段对象/蒙版规则一致并有测试）；`crop` 后撤销/重做快照按现有机制（进入实施先查 undo 保存的数据是否包含 specs/masks，缺失则加入快照，确保 undo 能恢复）。
  - 缩放导出修复：`ImageEditorSession.export` 的任何格式/缩放分支先取 cropped source（`cropRect` 消费），再按 `scaledExportSize` 缩放；PNG/JPEG/PSD/ORA/帧动画各自路径核对（已有 `croppedForExport` 的路径复用，不写重复逻辑）；导出为新文件语义/既有覆盖确认交互保持不变；安全新产物规则不变。
  - 工程保存/加载修复 `psdAdjustment` 解码；若发现其它已写未读字段，仅记录到矩阵后续，不在本项扩表（先测本项目列出的）。
  - 桥 `state`（`/image` 现有命令）扩展只读字段（不破坏旧键）：每个 layer/selection 摘要加 `cropRect`、`hasMask`/mask 尺寸、`vectorMask` 点数/归一化范围、`textSpec`（anchor/inkBox/pathLayerID）、`shapeSpec`（from/to/pathContours 或摘要哈希+完整点数）、`psdAdjustmentPresent`；只用于本地编辑/测试断言，不输出像素/base64；备注：shape 点可能多，摘要包含 hash + 首尾/边界框避免 payload 爆炸，但测试需要坐标时对 fixture 小对象给完整 contours（设点数/总量上限，超限只给 bbox+hash）以可控。也在 `state` 输出 `objectPreservation` 派生矩阵摘要（每 layer 对象类别/outcome）供 UI/桥观察；如不想增加 UI，至少桥可见。
  - 可选 UI 状态提示：在破坏式裁切/旋转烘焙触发的确认或状态文案中说明“旋转/缩放后的文字/形状将栅格化（已声明行为）”，复用现有关键文案即新三语；不重构编辑器 UI。若现有 flattenCrop 无确认，按现有交互不强行新增弹窗（避免改变动作流），在矩阵文档/工具返回/可访问提示中可查。设计明确：不新增确认弹窗，只把矩阵与降级文案接到现有导出/状态提示（进入实施查现有提示位置再定）。
- 无新持久字段（工程文件已有字段仅修读取）；无新同步域；无新错误码（复用现有 crop/rect/scale/export 校验码，桥新增 `objectPreservation` 描述字段）。
- 线框（只在现有编辑器状态/检查信息中体现，不新增大面板）：
  ```
  Image · 2400×1600 · Crop (200,120,1600,1000) · Scale 50% → export 800×500
  Object preservation check (derived)
    Text “标题”      editable · remapped by crop
    Shape · arrow    editable · remapped by crop
    Vector mask      remapped · 42 points
    Raster mask      cropped with canvas
    Text (rotated)   baked to pixels on transform (declared)
  ```
  快照 fixture `imageobjectmatrix`（固定矩阵行，init 备好数据可离屏拍）；AX `image.preservation.summary`、`image.preservation.row.<index>`、`image.crop.exportSize`；新文案三语。
- 测试/验收：harness 覆盖 Core 几何真值（平移/裁切/归一化重映射含部分出界/负坐标/多尺寸、蒙版裁切、缩放导出尺寸、矩阵查表、psdAdjustment 旧键解码）；E2E `image-object-preservation-e2e.py` ≥16：桥构造/打开最小工程（偏移文字、形状+路径、栅格蒙版、矢量蒙版、旋转文字）；`setcrop` 非破坏导出尺寸/内容区域正确、清除 crop 恢复全图且对象规格不变；`flattencrop`（或现有 crop 命令）后检查蒙版裁切对齐（像素采样）、文字/形状再渲染与裁切前对应区域一致、对象仍可编辑改文案后再导出位置正确；矢量蒙版点数重映射+渲染对齐；旋转文字按矩阵烘焙为像素/规格移除（断言声明行为，不报错）；工程保存→关闭→重开 `state` 规格/蒙版/`psdAdjustmentPresent` 一致、再编辑位置不变；`scale != 1` 导出 PNG/JPEG 尺寸=crop×scale 且内容不是未裁全图缩放（通过角落色/尺寸断言）；PSD/ORA 导出保持既有 notice 与 crop 尺寸；非法 crop/scale 现有错误；`imageobjectmatrix` 快照可见；失焦/前台不依赖（后台桥即可）。
- 实现拆解：① `ImageGeometryTransformCore` + harness；② `crop(to:)`/`flattenCrop`/`straightenAndCrop` 蒙版与规格/归一化重映射 + undo 快照核对；③ 缩放导出修复与各格式分支核对；④ `LayerRecord` `psdAdjustment` 解码修复；⑤ 桥 `state` 扩展/矩阵摘要 + 文档 `ep`（如桥文档有 image state 描述）；⑥ 三语/AX/快照（若加派生 UI 摘要）；⑦ `tests/image-object-preservation-e2e.py` + `targeted.json` 注册 `image-object-preservation`；⑧ 回归 `image-crop`、`image-vector-mask`、`image-export-integrity`、`image-alpha-trim`、`image-ora` 及 `imagepro-e2e` 相关段落（如时间允许跑全量记录已知旧项）、静态门。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 几何函数：平移/裁切/归一化 remap 正反算、部分出界不 clamp 失真、0 尺寸拒绝；蒙版裁切真值；缩放导出尺寸取整；矩阵每操作/对象 outcome 与文档一致；`LayerRecord` 缺 `psdAdjustment` 旧 JSON 解码；旧工程字段兼容 |
| E2E（`image-object-preservation-e2e.py` ≥16） | setCrop 非破坏导出/清 crop 复原/规格不变；破坏式裁切后栅格蒙版与矢量蒙版对齐、文字/形状仍可编辑且渲染位置正确；路径文字/路径轮廓归一化重映射；旋转文字按声明烘焙；保存/重开规格/蒙版/psdAdjustment 保持、再编辑正确；crop+scale 导出 PNG/JPEG 尺寸与内容正确，PSD/ORA 保持既有提示与尺寸；非法 crop/scale 错误；`imageobjectmatrix` 快照可见；后台运行无需前台/授权 |
| 回归 | `image-crop`、`image-vector-mask`、`image-export-integrity`、`image-alpha-trim`、`image-ora`、`imagepro-e2e` 相关分段、静态门；不跑无关视频/Agent 套件 |

**边界/不宣称**：不实现旋转/缩放后仍可编辑对象（明确烘焙矩阵）；不保留裁剪范围外的像素/对象（破坏式裁切语义）；不改 `setCrop` 非破坏体验；不改 250MP 护栏/降采样/大图策略（I-04 后列）；不保证 PSD 写回矢量蒙版（既有边界）；不新增对象类型/矢量编辑功能。

## 8. ⑦ O-06 Markdown/白板产物保持与回读（P1 · Office，附 O-05 矩阵）

**用户场景**：用户在 Markdown 工作台或白板里写长文/放长表格/中文/相对路径图片/代码块，点导出 Word/PDF/HTML，或把白板存 `.board`、使用 Agent 插入块、加评论再导入/导出；结果 Word/PDF 丢图或截断长代码、表格含转义竖线就错列、含 `<p>` 的 Markdown 被当 HTML 直通、白板 Agent `insert` 把整板替换、`.board` 导入丢评论、PDF 中卡片被页边界切开且 12k 截断/渲染错误无提示。用户需要产物可独立回读、限制可解释、文件不被悄悄改坏。

**现状依据（PARTIAL/MISSING）**：Markdown 工作台源/分屏/预览/大纲/查找/保存（`.bak`）/导出已有（`MarkdownDocumentView.swift:9-597,315-370`、`MarkdownHTMLCore.swift:5-293`、`MarkdownOutlineCore.swift:9-127`）；但预览用 `baseURL` 解析相对图片而 Word 导出直接传原文给 `DocumentText.exportDocument`（`MarkdownDocumentView.swift:349`）、`exportPDF`/`convertMarkdown` 渲染 `baseURL: nil`（`:363-365`、`DocumentConvert.swift:75-82`）；`exportDocument` 用 `content.contains("<h") || contains("<p>") || contains("<ul")` 判已是 HTML（`DocumentText.swift:45-60`），`looksLikeMarkdown` 只认 `#`~`###`（`:100-112`）；表格 `tableCells` 按所有 `|` 切且无 `\|` 反转义、丢对齐/不要求分隔行（`MarkdownHTMLCore.swift:68-90,171-189`），而 `convertTable` 生成 `\|`（`DocumentConvert.swift:359-365`）；行内替换先换行内代码再全局加粗/链接（`MarkdownHTMLCore.swift:203-223`），围栏代码丢语言/接受任意闭合符（`:16-26`）；PDF 为固定 A4 切片（`DocumentConvert.swift:249-294`，固定 400ms 等待、`baseURL:nil`），无打印样式/避切逻辑；DOCX/RTF 走 `textutil`（`DocumentText.swift:42-98`）无结构回读。白板：`WhiteboardSpec`（block/comment/schema `desire-board/1`/maxBlocks 60、`WhiteboardSpec.swift:6-52,60-283`）、评论模型/Store/UI/各导出已有（`WhiteboardComment.swift:5-42`、`WhiteboardStore.swift:7-267`、`WhiteboardPanel.swift:105-711`、`WhiteboardHTMLExport.swift:6-170`、`WhiteboardPDFExport.swift:9-54`、`WhiteboardPDFLayout.swift:7-29`、`WhiteboardPPTXExport.swift:9-107`、`BoardRenderService.swift:12-248`）；缺口：Agent `whiteboard` 工具 `insert` 定义/guard 接受但写入只分支 `append` 否则 `store.set(WhiteboardSpec(...))` 整板替换（`BrowserToolProvider+DOMTools.swift:920-990`、定义 `Definitions.swift:201-212`），与桥 `insert` 不一致；`.board` 导入本地/社区重建 `WhiteboardSpec(title:blocks:)` 丢 comments（`WhiteboardPanel.swift:570-590`、`BoardGallerySheet.swift:125-145`），导出不读 comments；HTML 导出 note 纯转义不渲染 Markdown、表格 `omittingEmptySubsequences:true` 丢空单元、板标题只进 `<title>`（`WhiteboardHTMLExport.swift:17-42,108-141`）；PDF 整板栅格切片可切块、忽略 `rendered.errors`、12,000pt 高度截断无提示（`WhiteboardPDFExport.swift:9-54`、`BoardRenderService.swift:230-246`）、render cache 键不含 block `height`（`:49-54`）；PPTX 拼接文本丢结构、标题推断复制首 bullet、忽略渲染错误（`WhiteboardPPTXExport.swift:31-107`）；桥 `/whiteboard/export` 仅 png/pptx，`.board` 导入导出 UI-only（`AutomationServer.swift:9385-9434`、`WhiteboardPanel.swift:499-509`）；`docs/OFFICE-SUPPORT.md:63` Markdown 行缺边界且无白板行。

**设计契约**：
- 新增/扩展 Foundation-only 共享 Core（进 harness；Markdown 目录）：
  - `MarkdownTableCore.swift`：`parse(lines:)` 语义只认“表头行 + 分隔行（每格 `:?-{3,}:?`，至少一格）”；支持行首/尾可选 `|`；切格尊重反斜杠转义 `\|` 与行内代码 span（code span 内 `|` 不切）；单元格保留空串（不丢空列/空格）；反转义 `\|`→`|` 仅用于渲染文本；保留列对齐 `left/center/right/none`；列数取表头与正文最大值（短行补空，不截断长行）；不支持转义时明确按普通段落处理无分隔行的管道开头块（修复误判）；`serialize` 生成规范 Markdown（转义 `|`→`\|`、空单元保留、对齐行）供白板 Markdown 导出。`MarkdownHTMLCore` 用本 Core 渲染表格/对齐属性；`WhiteboardHTMLExport`、`WhiteboardPPTXExport`（取规范行/格）、`RemoteBoardContent.parseTableRows`、`WhiteboardSpec.markdownExport` 全部改用；面板前端表格渲染若与夹具不符按可构建源修正并更新 bundle，进入实施先定位构建入口，若仅二进制 bundle 则先记边界不伪称预览一致。
  - 行内/围栏渲染修正（`MarkdownHTMLCore` 或拆 `MarkdownInlineCore.swift`）：行内先切出代码 span 为占位（保留转义，不参与后续强调/链接/图片替换），再处理图片/链接/粗体/斜体；围栏代码记开围栏字符+长度+info string（class `language-<sanitized>`，白名单化 class 值/HTML 转义），闭合须同字符且长度≥开围栏；未知/缺失语言无 class；缩进代码块不新增（声明不支持）；表格/列表/引用/标题、安全 URL 策略保持现有规则不扩大。
  - `MarkdownExportHTMLCore`/资源解析：显式 `SourceKind: String { markdown, html, plainText, auto }`；`resolve(extension/content)`：有文件扩展名 `.md/.markdown`→markdown、`.html/.htm`→html、其它→plainText/auto；不再用 `<h`/`<p>`/`<ul` 子串猜 HTML；仅当显式 `.html` 或内容裁剪后以 `<!doctype html`/`<html`（忽略大小写与 BOM）开始才按 HTML 直通；`looksLikeMarkdown` 至少认 `#` 1–6、围栏、表格、引用、列表、行内强标记（仍仅 as fallback）；`DocumentText.exportDocument`/`DocumentConvert.convertMarkdown` 接 `sourceKind` 与 `baseURL`（MarkdownDocumentView 传源文件目录/current doc URL；转换工具按源扩展名显式传 markdown）；`md → txt` 保持原文复制并明确是“原 Markdown 文本”，不宣称去标记。
  - 资源嵌入 `MarkdownAssetEmbedder`：遍历生成/直通 HTML 中的 `<img src>`（不解析 `http(s)://`/`data:` 原样保留；本地相对路径按 baseURL 解析为标准化文件 URL，仅允许存在文件；读取上限单图 ≤20MB、总 ≤64MB，拒绝符号链接逃逸？应用默认文件权限，仍校验解析目录/存在且是常规文件，避免目录/设备文件；超出/缺失不中断，保留 alt 文本并记录 `[missing image: …]`/warning 列表返回调用方）。对 DOCX/RTF/HTML/PDF 导出把本地图转 data URI（读取 MIME 按扩展或 `UTType`，不猜成可执行内容），PDF 传给 WKWebView 的 HTML 内嵌图片可离线加载；远程图保持 URL（可能需网络，文档声明）；不自动下载/上传。
  - `DocumentExportResult { ok, warnings: [ExportWarning], sourceKindUsed, embeddedImageCount, skippedImageCount }`；`DocumentText.exportDocument` 可保留旧 Bool 包装调用新接口；MarkdownDocumentView 导出完成据 warnings 显示非阻塞提醒/若 `ok=false` 弹错误；转换工具 `Outcome` 增补 message 含警告摘要（不改成功结构）。
- PDF 分页（Markdown + 白板共用纯规划）：
  - 新增 Foundation-only `PrintPaginationCore.swift`：输入 `contentHeight`、`pageContentHeight`、`atomicRects: [{top,bottom}]`（有序、非重叠或可忽略嵌套由收集端只给原子单元；不可越界/需校验下限）；输出 `[PageSlice{top,height}]` 覆盖 `[0,contentHeight]` 连续不重叠；贪心：当前页起点 `start`，目标底 `limit=start+pageH`；若存在完整可放入的下一原子边界 `b ∈ (start,limit]`→页底 `b`；否则若下一个原子单元 `top < limit < bottom`：若该单元高度 > pageH 允许在 `limit` 切开（标记 `splitAtomic` 并在结果附 splits 索引），否则页底设为该 `top`（把单元整体挪下一页），若 `top==start` 且单元≤pageH 必可放入（不空页）；若已无原子则按 pageH；最终页 `height=contentHeight-top`（不足页高保持内容高或补白由渲染器负责）；输出 totalPages、splitCount、`fallsBack`。Core 校验/确定性测试：全原子可放不切；跨页卡片整体移下一页；超高表格/代码原子按页切并标 split；零/负尺寸处理明确错误/退让；原子顺序乱序防御（排序/忽略非法）；页数不增无谓空白（除避切留白）。
  - Markdown：渲染 HTML 用现有 `MarkdownPreviewHTML.document` + print CSS（`html,body margin 0; body width: pageWidth?` 现有文档 CSS 扩展、`@page` 不依赖打印通道、`pre { white-space: pre-wrap; overflow-wrap: anywhere; }` 防长代码横向裁切、`table { width:100%; max-width:100%; }`、`img { max-width:100%; height:auto; }`），在 `DocumentConvert.renderHTMLToPDF(_:baseURL:)` 等待布局稳定（`document.fonts.ready` 等 + 所有 `img` 加载，带超时上限如 5s，不无限等）后，用 JS 收集块级原子单元矩形（顶层 block children + `table tr` + `pre` 行整体策略：pre 若 > pageH 作为可切原子，若单 `<pre>` 行太长只允许页边界切并报告 split—页内不裁行；block 级收集要在 render 坐标内扣除 body top），按核心算 slices，再用既有 `WKPDFConfiguration.rect` 逐片渲染（验证坐标空间与现有一致；不切块边界）。如 Go 发现坐标不一致，退回现有等距切片并在导出结果/文档标 `pagination: geometric-fallback`（不静默假称无切块）；块边界规划是可解释改进。
  - 白板 PDF：`BoardRenderService` 返回 `cardRects`（渲染时查询 `.wb-card` 的 top/bottom 相对画布顶部；同时检查 `rendered.errors` 与 snapshot 高度是否触及 12,000 上限），`WhiteboardPDFExport` 用 `PrintPaginationCore` 以卡片为原子、超高卡允许切并返回 `complete/warnings/splitCount/truncated`；`WhiteboardPDFExport` 新结果类型 `{data, pages, complete, warnings, truncated}` 供 Panel 与桥展示；若高度被 12,000pt 截断→ `complete=false, truncated=true`，UI 明确提醒“内容过长已截断，请拆分白板/导出 HTML”，桥返回 `truncated:true`，不静默成功；`BoardRenderService` cache key 加 block `height`（及影响渲染的字段核全）避免改高度复用旧图；PDF 仍栅格（不宣称可搜索文本）但可加标题/页码？保持标题元数据，不改渲染架构；`required` 失败传播。
  - 白板渲染/导出统一：`WhiteboardBlockPresentation`（Foundation-only）产出的模型供 HTML/Markdown/PPTX：note 用 `MarkdownHTMLCore` 渲染（HTML 输出内嵌 CSS 与预览一致的字体栈；Markdown 导出保留 note 的 Markdown 原文/规范表格？设计：note 原文即 Markdown，Markdown 导出按 `# 标题`、block 标题、note 原文、表格规范序列化、图 data URI、chart/flow/mindmap/mermaid 围栏代码块含 info 字串；HTML 用现有安全渲染+标题；HTML 可见 `<h1>` 板标题与每块标题；表格走共享 Core 保留空格/对齐；chart/mermaid 无渲染资源时保留为带标签代码/降级说明而非空白）；comments 导出：新增参数 `includeComments: Bool = false` 默认保持旧输出兼容；为 true 时 HTML/Markdown/PDF 末尾追加“Comments”节（按评论既有顺序，标 block 序号/文本，不输出内部 ID/作者秘密；若评论模型含 author 文本可按现有 UI 展示），PPTX 放演讲者备注或尾页纯文本（如实现复杂至少 HTML/Markdown/PDF；PPTX 在边界声明或补 notes）；`.board` 导出/导入始终含评论。
  - 白板 `.board`/Agent 修复：`Whiteboard` Agent tool 写入按 `action` 真分支：`render` 整板新建、`append` 追加、`insert` 用现有 `insertingBlocks` 1-based index + `maxBlocks` 校验且保留原块/顺序/评论/标题（`from:"extract"` 同样）；错误文案/现有失败前缀 `Error: ` 保留；round-trip：本地/社区导入新建或替换时构造 `WhiteboardSpec(title:blocks:comments:schemaVersion:)` 保留 comments/schema/块 UUID；追加模式保留导入块+其绑定的评论（blockID 命中）和无绑定评论，报告跳过的冲突/无主评论不静默；导入提示/状态含 comments 保留/跳过数；`.board` 解析沿用现有 `WhiteboardSpec` 解码与校验（`make(from:)`/Codable 已有 `schemaVersion`），损坏/超 60 块/坏图沿用现有错误，不新增 schema。`/whiteboard/export` 扩 `format` 支持 `png|pptx|html|markdown|pdf|board`（`comments=1` 可选）统一调同一导出函数并返回导出结果/警告/truncated 字段；`POST /whiteboard` 新增 action `import` `{spec:<对象>, mode:"new"|"replace"|"append"}`?` 需评估是否与现有 action 名冲突（如已有 `get/render/...` 无 import）；返回 `{ok,blocks,commentsPreserved,commentsSkipped,skippedReason?}`，写操作沿用 Store undo/持久化；`ep()`/`docs/BRIDGE.md` 同步。如 UI 导入也走同一 handler 防两套逻辑。
  - DOCX/RTF 独立回读：先测 `textutil` HTML→DOCX 实际结构；测试 fixture Markdown 含中文标题、2 个表格（含转义竖线和空单元）、多级列表、围栏代码/长代码行、粗体/斜体/行内代码、链接、相对图片（小 PNG）与 data URI 图、超过一页长文档。用 `unzip` 检查 `word/document.xml` 中表格 `w:tbl/w:tr/w:tc`、单元格文本、标题/粗体/链接关系、`word/media/*` 图片文件与 rels、文本全量包含中文/代码/表内容；若 textutil 丢结构/图片：导出结果返回明确 `warnings`/`unsupported` 说明并在 UI/文档标注边界，不假称保留；不新建第二套 Word 引擎。PDF 回读用现有 `tests/tools/pdf-text-main.swift`（PDFKit）核页数、文本含中文/表/代码、图片页存在（可渲染）与块边界规划无卡片/表行被切（通过文本页内容或测试标记位置断言，必要时对页边界位置做像素/文字行检测）；DOCX 转 PDF 路径 `htmlToPDF` 同样传 baseURL/嵌图/分页公平（现有的 PDF 暴露保持一致）。
  - 线框/UI：MarkdownDocumentView 导出菜单项目不变，导出后若 warnings 显示 sheet/inline 状态条（`markdown.export.warning`）列出缺失/超限图片、DOCX 降级边界、分页 fallback；白板导出菜单加 `Include Comments` 选项（默认 off，AX `whiteboard.export.includeComments`）；导出完成/错误用现有 status/alert 展示 `complete/truncated/warnings`；PDF 超 12k 截断提醒（`whiteboard.export.truncated`）；Agent 工具插入结果文案正确。快照 fixture `markdownpreservation`（渲染后的长表/代码/图片/导出 warning 状态固定数据 init 备好）、`whiteboardpreservation`（标题+混合块+评论+导出告警状态固定数据）；AX `markdown.export.warning`、`whiteboard.export.includeComments`、`whiteboard.export.warning`、`whiteboard.preservation.summary`；新文案三语。
- 文档/O-05：`docs/OFFICE-SUPPORT.md` 更新 Markdown 行（明确预览与导出共用语料、相对图片在本地导出内嵌限制、GFM 子集/不支持缩进代码、PDF 分页策略/栅格、DOCX 经 textutil 的实测保留与降级边界、回读测试引用）；新增 Whiteboard 行/表（模型/顺序/评论/`.board` schema 与同步图片占位限制、各导出格式保真与降级、截断/错误提示、回读测试引用）；`docs/BRIDGE.md` 同步新桥参数。

**实现拆解（按可独立验证的小步）**：① 共享 `MarkdownTableCore`/行内围栏修正 + `DocumentExportHTMLCore`/源类型/资源嵌入 + harness（旧渲染测试全绿）；② Markdown PDF 打印 CSS/等待/`PrintPaginationCore`/块边界切片 + 坐标 Go；③ 白板 HTML/Markdown/PPTX 共享 presentation/表格/标题/错误/评论可选导出 + `.board` 导入评论/Agent insert 修复 + Store/桥导入导出统一；④ 白板 PDF 卡片边界规划/截断与渲染错误显式传播/缓存键修复；⑤ DOCX/RTF 结构/图片独立回读与边界处理、MarkdownDocumentView 导出 warning UI、白板 comments 选项/告警 UI、三语/AX/快照；⑥ `/whiteboard/export` 扩格式与 `/whiteboard` import、`ep`/桥文档/OFFICE-SUPPORT；⑦ E2E：`tests/office-preservation-e2e.py`（Markdown 语料+白板保存/导出/导入/insert/评论/分页/回读 ≥20 检查）或拆分两份更清晰（推荐 `markdown-preservation` 与 `whiteboard-preservation` 各自登记，避免脚本过大）；⑧ 回归 `markdown-workspace`、`pdf-export-pages`、`pptx-export`、`whiteboard-image`、`whiteboard-*`、`office-batch-retry`（若触达转换路径跑 `job-chain` 转换小项）、静态门。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 表格真值：转义 `\|`/代码 span `|`/空单元/对齐/无分隔行非表/列数补齐/Markdown 序列化往返；行内代码内 `**x**` 不转强调/围栏信息与闭合规则；源类型扩展与内容检测（含 `<h` 正文不误判 HTML、Markdown 含 `<p>` 代码块）；资源嵌入相对/缺失/超限/远程保留/非法路径；分页规划核心覆盖/无重叠/不切小单元/超高拆分/乱序防御/页数；白板 presentation 空单元/标题/评论渲染；Agent insert 真值 vs 旧 bug 回归；`.board` 评论/块 UUID/schema 保留或追加规则；PPTX 不重复标题/格子内容；缓存键高度变化；render errors/truncated 传播 |
| E2E（`markdown-preservation-e2e.py` ≥14 与 `whiteboard-preservation-e2e.py` ≥16） | Markdown：打开含中文/长表（转义竖线/空单元/对齐）/长代码/相对图+data URI 图/含 `<p>` 代码块的 md，预览/源保存一致；导出 html/docx/rtf/pdf 后独立回读（`unzip` DOCX XML/media、PDFKit 文本/页数/图片）确认文本/表格/代码/图/中文保真或返回明确边界警告；缺图/超限图 warning 可见且不崩；PDF 页数合理、块/表行无跨页切割（或 fallback 明确）；长文档多页；源文件 `.bak`/未变；`markdownpreservation` 快照可见；中文/英文/繁体 UI 文案无缺失。白板：桥/面板混合块（表空单元/转义竖线、note Markdown、图、mermaid、chart）导出 HTML/Markdown/PDF/PPTX/`.board` 并读回内容、标题只一次、空格/评论（includeComments on/off）；`.board` 导出→导入（new/replace/append）保留块顺序/UUID/评论/schema 与跳过评论报告；Agent tool `insert` 保留原块与顺序（桥等价），extract insert 正确；渲染错误 fixture/超高板返回 warnings/`complete:false`/`truncated:true` 并 UI 告警；超高卡片分页不切小卡片/超高卡拆分标记；导出缓存高度变更重渲；`whiteboardpreservation` 快照可见；`.board` 坏文件/超限沿用拒绝 |
| 回归 | `markdown-workspace`、`pdf-export-pages`、`pptx-export`、`whiteboard-image`、`agent-tool-toggle` 相关 whiteboard tool 检查（如触达工具描述/行为）、`office-batch-retry`（若触达 DocumentConvert）或转换小项、静态门（含 tool-names 夹具：无新工具名，仅修 insert 分支不改定义） |

**边界/不宣称**：不改白板有序块/自由坐标（O-07 后列）；Markdown 仍为现有 GFM 子集（不支持缩进代码、完整 CommonMark/脚注/数学）；DOCX/RTF 经系统 `textutil` 的保真受系统能力限制，超限/不保留处明确告警并记录矩阵，不新建完整 Word/RTF 排版引擎；PDF 保持 A4 栅格 WebView 渲染/白板栅格（不宣称可搜索/重排）；白板 PDF 可能因避切留白，12k 上限仍存在但截断必须显式可见；不保证远程图片离线导出（保留 URL）；不把评论默认塞进旧导出（显式选项/`.board` 始终保留）；不改同步白板图片占位/上限；不新增 Office 格式。

## 9. 跨条目契约、错误码、兼容与文件地图

### 9.1 新增持久字段/文件一览（全部 Optional + 手写 `decodeIfPresent`）

| 条目 | 新增持久内容 | 旧数据/缺失时行为 |
|---|---|---|
| B-05 | 无（`domainFailures`/冲突失败错误仅内存态；`DomainStatus` 形状保留） | 旧无结构字段显示 legacy-unknown；桥旧键保留；不迁移同步数据 |
| A-03 | `Conversation.lastCompaction: CompactionRecord?` | nil 显示“尚无压缩记录（旧会话）”；不伪造计数/时间；不改变 messages/归档文件格式 |
| A-04 | `Conversation.compactedUsage: UsageLedger?`（按模型 tokens，不存 USD） | nil 不双计；打开旧会话时可由现有归档懒补记一次；未打开旧会话不启动全扫；价格仍按当前设置/内置计算，历史不写死 USD |
| F-04 | 无新字段；`DPPAdapter.verifiedAt` 既有可选字段语义改为仅预览通过后保存写入 | 旧适配器旧时间保留展示不追溯；旧草稿无验证显示从未验证；无同步域变更 |
| W-05 | `ResearchBriefSource.failureKind/requestedURL/updatedAtRaw/fetchedAtIsActual: Optional`；`ResearchBriefDocument.skippedCandidates/searchFailureCount: Optional`、`readback: ResearchReadback?` | 缺键解码正常；旧文档按 note 映射/时间显示旧语义（`fetchedAtIsActual nil` 不宣称抓取时间、无 readback 不宣称回读）；旧 brief.md 不自动改写 |
| V-01 | 无（`lastExportContext`/`lastParity` 仅内存；重启后需显式 destination） | 旧工程/桥字段不变；`exportReport` 只追加键；`lastParity: null` |
| I-03 | 无新字段（工程既有 `psdAdjustment` 仅补读取与 `decodeIfPresent`；schema 不变） | 旧工程缺字段/旧文件解码不失败；蒙版/规格重映射无持久版本变更 |
| O-06 | 无（`.board` 继续 `desire-board/1`，评论/schema 已在模型；Markdown 源格式不变；导出告警仅响应/内存） | 旧 `.board` 无 comments 解码为空；旧导出默认行为不变（includeComments 默认 false）；旧 Markdown 文件不动，仅修复后续导出呈现/回读 |

### 9.2 稳定错误码/状态码

- 通用/桥：`invalid-query`、`not-found`、`no-window`、`invalid-job`、`no-conversation`、`sync-busy`、`write-failed`、`output-unreadable`、`invalid-time`、`truncated`（报告标志而非错误）。
- B-05：失败 kind `offline/timeout/auth/rate-limited/server-transient/rejected/schema/decrypt/server-update-required/conflict/legacy-unknown`；action `retry/sign-in/reauthorize/update-server/resolve-conflict/check-connection/wait/none`；桥错误 `invalid-domain`、`not-signed-in`、`domain-disabled`、`sync-busy`、`retry-not-applicable`、`not-found`。
- A-03/A-04：恢复/归档 `archive-empty`、`stale-selection`、`no-room`、`restore-over-budget`、`write-failed`、`no-conversation`；成本态 `known/partial/unknown`；预算态 `normal/near-limit/blocked/unknown-unenforced/not-configured`；价格来源 `custom/built-in/unknown`。
- F-04：诊断 code（见 §4 列表：`protocol-unreadable/decode-warning/adapter-name-empty/adapter-host-invalid/path-prefix-invalid/no-views/view-item-empty/field-selector-empty/action-name-empty/action-name-duplicate/action-run-not-array/step-plan-invalid/download-rule-invalid/download-rule-warning/ops-*`）；运行时目标 `missing/found/invalid` + `visible/hidden`（`ambiguous` 为组合判定 `count>1`）；错误 `no-tab/unsupported/invalid-query`；`verifiedAt` 语义指纹。
- W-05：失败 kind `fetch-login/fetch-timeout/fetch-http/fetch-empty/fetch-budget/fetch-invalid-url/fetch-search-failed/unknown`；claim 状态 `uncited/invalid-ref/partial-invalid-ref/cited-readable/cited-unavailable-source`；错误 `write-failed/readback-failed`；覆盖计数键。
- V-01：预览差异键 `proxy/preview-resolution-cap/preview-frame-rate/preview-skips-loudness/preview-alpha-flatten`；失败码 `frame-diff-exceeds-threshold/size-mismatch/frame-decode-failed/audio-diff-exceeds-threshold/audio-track-mismatch/no-video-track`；错误 `no-export/stale-export/output-unreadable/reference-failed/invalid-time/invalid-query`。
- I-03：沿用现有 crop/scale/export 错误（如 `crop-invalid` 若现有码不同则以现有为准，不新增虚构）；矩阵 outcome `preserved/remapped/declared-baked/unsupported`；状态字段 `objectPreservation`。
- O-06：导出结果字段 `complete/warnings/truncated/splitCount/pagination: "block"|"geometric-fallback"`；Markdown 源类型 `markdown/html/plain-text`；导入结果 `commentsPreserved/commentsSkipped`；桥 import 错误沿用现有白板校验错误 + `invalid-spec`/`no-spec`（按现有命名核对）；不新增工具名。

### 9.3 安全/敏感数据/兼容红线

- **B-05**：分类不解析/展示 token、Authorization、查询串；新桥不含以上；自动重试节奏不增频；逐域重试不清本地改动、不重推未决冲突、不自动登录；401 刷新仅既有一次。
- **A-03/A-04**：`CompactionRecord`/`/agent/context`/诊断只含计数/时间/来源类型，不含原文/摘要正文/引文；恢复先备份、失败不改 live/归档；不默认超预算；成本不显示伪总额/不猜价；`UsageLedger` 只存 token 计数且不写 USD；不把成本/用量上传外部。
- **F-04**：预览默认零写、零事件、零滚动、零存储；只读活动顶层文档；selector 数量/长度/总响应上限；脚本参数用字典绑定/JSON 编码不拼接；不执行原型/action；不返回页面正文/cookie/完整 URL 查询；高亮仅显式且复用临时视觉、不改值/不触发业务事件；不绕过审批/自动启用；`verifiedAt` 不等于运行健康。
- **W-05**：证据报告只由本地文档/已有简报派生，不额外调模型做裁判；不把原文/引文写日志；不把未核验引文用于 `toexcerpts`；时间解析不臆造时区/事件日；旧文档不自动重写；网络抓取策略/超时/页数上限沿用现有，不引入新的远程下载面。
- **V-01**：只读导出/源素材，不修改输出/工程；报告不含像素/音频原始数据；不自动上传；本地路径仅在显式 bridge 调用读取，仅返回指标/错误；不因检测自动重导/改增益/改工程；阈值不隐藏失败。
- **I-03**：裁切/变换只作用文档对象，不改源图片文件；导出仍走安全新产物/既有提示规则；工程保存延续 `.bak`/原子写；不输出像素/base64 到新桥状态；不改变 250MP 护栏/降采样政策；破坏式语义不静默宣称可恢复被裁内容。
- **O-06**：Markdown 预览/导出继续转义/安全 URL 过滤，不因新渲染器放开脚本/危险协议；资源嵌入只读常规本地文件、单图/总量上限、不跟随特殊文件/设备；不自动抓远程图；导出写新文件/既有保存 `.bak` 不变；`.board` 导入沿用解码/上限校验，不执行内容中的 Mermaid 脚本/任意 HTML；PDF 渲染 WKWebView 只加载宿主生成 HTML/数据；桥导入导出不泄内存外秘密；新 UI 文案三语。
- **全项**：新持久 Optional + `decodeIfPresent`；不改同步域白名单/服务端；不重开沙箱；测试不触 `/Applications/Desire.app`；不跑需要用户授权/前台的检查。

### 9.4 文件地图（预计改动）

| 条目 | 新增（预计） | 修改（预计） |
|---|---|---|
| B-05 | `Features/Sync/SyncFailureCore.swift`、`SyncDomainFailureRow.swift`（可并入）、`tests/sync-failure-nextstep-e2e.py` | `SyncAPIError`/`SyncAPIClient.swift`、`SyncStore.swift`、`SyncModels.swift`、`SyncHealth.swift`、`SyncStatusIndicator.swift`、`SyncSettingsSection.swift`、`AutomationServer.swift`、`docs/BRIDGE.md`、`tests/targeted.json`、`tests/main.swift`、`tests/run.sh` |
| A-03 | `Features/Agent/CompactionContinuityCore.swift`、`tests/context-continuity-e2e.py` | `AgentSessionStore.swift`、`Conversation` 模型/持久化、`AgentArchiveSheet.swift`、`AgentContextChip.swift`、`AgentArchiveCore.swift`（兼容扩展）、`AutomationServer+Agent.swift`、`AutomationServer.swift`、`docs/BRIDGE.md`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json` |
| A-04 | `Features/Agent/AgentCostPresentationCore.swift`、`UsageLedgerCore.swift`（可合并单文件类型拆）、`tests/cost-budget-honesty-e2e.py` | `AgentUsage.swift`、`UsageStats.swift`、`CostBudgetCore.swift`、`CostBudgetMonitor.swift`、`AgentPreferenceStore.swift`、`AgentSettingsSection.swift`、`AgentHeaderView.swift`、`AgentPanel.swift`、`AgentTraceView.swift`、`AgentSessionStore.swift`、`AutomationServer+Agent.swift`、`AutomationServer.swift`、`docs/BRIDGE.md`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json` |
| F-04 | `DPPStudioValidationCore.swift`、`DPPStudioValidationView.swift`、`DPPStudioPreviewSection.swift`、`tests/dpp-studio-preview-e2e.py` | `DPPStudioSheet.swift`、`DPPOpsContract.swift`（暴露映射所需报告）、`DPPAdapterStore.swift`（若 draft 保存入口）、`WebView.swift`（拾取回调接线，不改协议）、`AutomationServer.swift`、`docs/BRIDGE.md`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json` |
| W-05 | `ResearchEvidenceCore.swift`、`ResearchEvidencePanel.swift`、`tests/research-evidence-e2e.py` | `ResearchBriefModels.swift`、`ResearchBriefCore.swift`、`ResearchBriefComposer.swift`、`ResearchBriefService.swift`、`ResearchBriefPageFetcher.swift`、`ResearchBriefStore.swift`、`ResearchBriefsPage.swift`、`AutomationServer.swift`、`docs/BRIDGE.md`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json` |
| V-01 | `VideoExportPreparationCore.swift`、`VideoParityCore.swift`、`VideoParityService.swift`、`VideoParitySheet.swift`、`tests/video-parity-e2e.py` | `VideoEditorStore.swift`、`VideoExportEngine.swift`/`VideoExportQueue.swift`（按 plan 传参/raw 分支核对）、`VideoExportVerification.swift`（参考辅助可共用解码）、`AudioLoudness.swift`（如补文件测量）、`VideoProCommands.swift`、`VideoExportFailureView.swift`、`AutomationServer.swift`（状态/命令若需文档）、`docs/BRIDGE.md`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json` |
| I-03 | `ImageGeometryTransformCore.swift`、`tests/image-object-preservation-e2e.py` | `ImageEditorDocument.swift`、`ImageEditorSession.swift`、`ImageEditorProject.swift`、`VectorMaskCore.swift`（若需共享重映射 helper）、`PSDWriter.swift`/`OpenRasterIO.swift`/`FrameAnimationExport.swift`（仅核对复用导出源，不改格式）、`ImageEditorCommands.swift`、`Localizable.xcstrings`（若加矩阵文案）、`docs/BRIDGE.md`（若补 state 字段说明）、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json` |
| O-06 | `MarkdownTableCore.swift`、`MarkdownExportHTMLCore.swift`、`MarkdownAssetEmbedder.swift`、`PrintPaginationCore.swift`、`WhiteboardBlockPresentation.swift`、`MarkdownPreservationSnapshot.swift`/`WhiteboardPreservationSnapshot.swift`（若快照）、`tests/markdown-preservation-e2e.py`、`tests/whiteboard-preservation-e2e.py` | `MarkdownHTMLCore.swift`、`MarkdownDocumentView.swift`、`DocumentText.swift`、`DocumentConvert.swift`、`WhiteboardSpec.swift`、`WhiteboardHTMLExport.swift`、`WhiteboardPDFExport.swift`、`WhiteboardPDFLayout.swift`、`WhiteboardPPTXExport.swift`、`BoardRenderService.swift`、`RemoteBoardContent.swift`、`WhiteboardPanel.swift`、`BoardGallerySheet.swift`、`BrowserToolProvider+DOMTools.swift`（insert 分支）、`AutomationServer.swift`、`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/pptx-export-e2e.py`/既有白板检查若断言更新 |

### 9.5 风险登记与回退矩阵

| 风险 | 概率/影响 | 缓解/Go 检查 | 回退 |
|---|---|---|---|
| B-05 把未知错误误分类导致错误重试风暴 | 中/高 | 只按结构化状态/错误类型分类；legacy/unknown 不改变现有自动逻辑；退避不变；离线/拒绝/认证不自动循环；单域重试只走既有路径 | 分类/UI 独立于既有同步；保留旧 raw 展示路径，异常可退回仅展示原文（不退回静默） |
| A-03 恢复触发二次压缩/丢备注/双写 | 中/高 | Day 0 原型覆盖压缩→恢复→重压→清空状态机；剩余归档先 `.bak` 再替换；失败不改 live；请求组装回归点名；备注仅匹配宿主 marker | 恢复功能可退回旧整批恢复并保留新预览/记录；不自动迁旧会话 |
| A-04 归档用量双计/旧会话偏差 | 中/高 | ledger 纯 Core 幂等测试 + 消息 ID/操作状态校验；只有打开旧会话才懒补记；所有总额经单一 `UsageTotals` helper；`usd` 语义不变 | 新展示字段/ledger 均可回退：旧字段保持 nil 语义；可停用 ledger 合并回到旧统计并标注 |
| F-04 预览脚本写入页面/注入/XSS | 低/高 | 只读查询脚本无赋值/事件/滚动；参数通过 callAsyncJavaScript 字典绑定不拼接；selector 长度/数量上限；仅活动顶层文档；E2E 哨兵/MutationObserver 断言零写 | 预览为独立只读模块；可禁用/隐藏高亮按钮；校验 Core 与保存流程独立可留 |
| F-04 静态校验与 ops 现有规则不一致 | 中/中 | 映射层不改 `DPPOpsContract` 规则；harness 与旧规则用例双跑；未知键只 warning；运行 selector 语法不在静态判 | 保留旧字符串错误兼容输出可选；UI 隐藏新分组仍可回旧 Validate |
| W-05 断言“可核查”被误解为语义证实/时间误解析 | 中/中 | UI/文档/桥明示 `semanticEntailmentChecked:false`；时间带 precision/原串回显；无时区不造时刻；确定性测试；旧值不冒认实际抓取 | 模型字段 Optional/Core 派生独立；render 新节失败可回旧 renderer；`toexcerpts` 不变 |
| V-01 阈值误报/漏报、参考与导出不同源、编码延迟 | 中/高 | 共享 export plan 与路径，参考按真实导出 path；Go 用夹具测两次方差与阈值边界；显式报告阈值/尺寸/差异；尺寸不等不算分；只给 opt-in 报告不阻断导出 | 隐藏/延后 `parity` 动作但保留导出修复；`lastParity` 仅增键可忽略；不改变导出默认路径 |
| V-01 修 `exportRaw` 响度/展平导致既有导出行为变化 | 中/高 | Day 0 核对 raw/engine/passthrough 分支与现有测试；若 raw 是特意旁路则 plan 按 path 对齐参考而非强行统一；回归 `video-*` 全跑 | 不改 raw 分支，仅 plan 标记 path；或回退共享准备对 raw 的接线保留 parity 显式 |
| I-03 坐标重映射规则算错造成蒙版/对象错位 | 中/高 | Day 0 最小夹具先验证归一化/偏移/旋转/裁剪边界；Core 正反算与确定性；旧工程解码测试；多导出格式核对 | 几何修复独立提交可回退；未修复前保持既有声明边界；不迁工程格式 |
| I-03 undo/快照未含蒙版规格导致裁切后撤销异常 | 中/中 | 进入实施先查撤销快照结构补规格/蒙版；E2E 加 undo/redo 断言 | 若快照结构风险大，先禁破坏式裁切撤销承诺？不，保留既有行为并单列修复；至少不新增损坏 |
| O-06 共享表格/行内语义改变旧渲染导致回归 | 中/中 | 先写旧行为夹具与新语义对照；只修明确 bug（转义/空单元/代码 span/围栏/对齐），旧测试同步核验；白板 HTML/PPTX 与 Markdown 共用 Core 一次改两处同验 | 新 Core 可按入口逐步切换（先 Markdown 后白板）；失败回旧函数保留旧行为（但文档标边界） |
| O-06 PDF 块边界/坐标空间不一致或性能退化 | 中/高 | Day 0 核实 WKPDF rect 与 CSS px 坐标/滚动/页面高度；规划 Core 单测；超时/图片加载上限；若失败走 `geometric-fallback` 显式标注不假称 | 保留现有切片并显式 fallback；块规划独立可关；白板仍 raster 只加告警 |
| O-06 DOCX textutil 不保留表格/图片 | 中/中 | Day 0 unzip 检查结构；若不保真则返回明确 warnings/矩阵边界、UI 提示；不承诺做不到的保真 | 文档/导出警告声明边界；表格/图片保留边界不宣称完整 Word 保真 |
| 跨项范围膨胀（8 项变更面大） | 中/高 | 独立提交逐项验收；共享文件（AutomationServer/Localizable/tests main/run.sh）按前次教训先提交前一项再改后一项；容量裁剪顺序先削增强不删主题；不并行长构建与测试 | 任一项 Go 失败则降级该增强/保留显式边界并把剩余放 §13 候补，不合并半成品 |

## 10. 统一验证矩阵、性能预算与五维证据

### 10.1 命令与基线

- **harness**：新增 Core 全进 `tests/run.sh` SOURCES（预计新增：`SyncFailureCore`、`CompactionContinuityCore`、`AgentCostPresentationCore`/`UsageLedgerCore`、`DPPStudioValidationCore`、`ResearchEvidenceCore`、`VideoExportPreparationCore`/`VideoParityCore`、`ImageGeometryTransformCore`、`MarkdownTableCore`/`MarkdownExportHTMLCore`/`MarkdownAssetEmbedder`/`PrintPaginationCore`/`WhiteboardBlockPresentation`），`tests/main.swift` 对应测试；基线 v0.9.33 harness **8119/0**、本地化 8492 keys、What's New 39 条（最新 0.9.33）；新增文案三语后覆盖/格式/静态门必须绿。
- **静态门**：`tests/check-routes.py`（新桥端点/`ep`）、`tests/check-capture-actions.py --fix`（工具名夹具无新工具名，保持）、本地化覆盖/格式、conventions、What's New 不触（发版前才做）；新路由不要漏 `ep()`/`docs/BRIDGE.md`；新持久字段人工核对 `decodeIfPresent`。
- **构建**：每项/每批 Debug 构建零警告（调整后 clean build 仅不影响结论的增量边界说明；若下"零警告"结论按 AGENTS.md clean build grep 口径），不将构建与 harness/定向测试并发（本机 16GB 教训）。
- **定向 E2E 登记**（`tests/targeted.json` 新增建议 key）：`sync-failure-nextstep`、`context-continuity`、`cost-budget-honesty`、`dpp-studio-preview`、`research-evidence`、`video-parity`、`image-object-preservation`、`markdown-preservation`、`whiteboard-preservation`；全部全自动/封闭/后台，不依赖前台和系统授权；环境跳过单列。
- **回归**（按改动面，不跑全量）：§1–§8 各自列的定向回归 + `tests/run.sh`；共享核心触达（B-05 SyncStore、A-03/A-04 压缩/统计/请求组装、F-04 DPPStudio/WebView 拾取、W-05 研究管线、V-01 导出准备、I-03 文档/导出、O-06 渲染/转换/白板）按项点名单跑一次并记录数字，失败先读日志找根因、不先归环境。

### 10.2 性能预算（先记基线，再守上限；不凭预算取代实测）

| 条目 | 预算/验证方式 |
|---|---|
| B-05 | 分类纯函数 O(kind) 微秒级；`/sync/status` 只序列化内存字段无新增网络；单域重试只跑该域一遍现有同步；UI 行数 O(domains)，快照不挂网络 |
| A-03 | `RestorePlanner` O(archive count) 无模型/网络调用，典型 10k 条 <100ms（harness 计时记录）；`/agent/context` 本地内存/归档统计（归档统计避免每次全读大文件，可按归档元数据/缓存；如读统计超 20ms 缓存失效策略注明）；恢复仅读写必要文件一次，不额外全库扫描 |
| A-04 | ledger 更新 O(models) per compaction/restore；UsageStats 聚合与现状同阶（增按模型字典合并）；无每 token 钩子/无网络；额度评估无额外渲染 |
| F-04 | 纯 validate 典型 100 actions <20ms（harness 计时）；preview 单次 JS 查询 64 selectors 在本地页面目标 <100ms 返回（不阻塞主线程长任务，结果回主 actor 更新）；请求/响应大小受 64/256 上限；无网络 |
| W-05 | evidence 派生 O(claims+sources) 典型 <50ms（harness 计时）；render 线性；无额外模型调用；写后回读仅多一次本地读写（磁盘小文件 <100ms 目标，失败不隐藏）；抓取页数/超时沿用现状 |
| V-01 | 默认导出零新增工作（无自动 parity）；显式 parity 默认最多 3 个抽帧（上限 8），1080p 比较顺序解码/释放，目标在测试夹具 ≤10s 完成；不把整段视频读入内存或一次性保留全部帧；音频测量复用现有读取，不复制整轨浮点数组缓冲超过单段测量所需 |
| I-03 | 几何重映射 O(objects+masks)；纯 Core 微秒–毫秒级；像素裁剪沿用现有路径，不新增整幅拷贝（蒙版/props 变换外）；不改变大图安全策略/峰值内存上限；导出缩放仍单次 resize |
| O-06 | 表格/行内解析 O(document)；分页规划 O(blocks+pages)；资源嵌入单图 ≤20MB/总量 ≤64MB 且顺序读取不并发堆叠；PDF 渲染等待有上限（如 5s）避免卡死；不因同步块增加导出次数（仍单 WebView 渲染+按页切片）；白板渲染缓存键修复不增加重复渲染 |

### 10.3 五维能力证据矩阵（声明/配置 → 执行接线 → 用户可见结果 → 持久化/重开 → 异常恢复）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| B-05 | FailureKind/Action 表；逐域桥字段 | `SyncStore` 写入分类/单域 retry 走既有 adapter；`SyncHealth` 输入失败域 | 设置失败摘要/逐域下一步按钮/指示器非假绿/冲突失败文案 | 内存态状态重开后从新同步重建（不伪持久） | 离线/401/5xx/拒绝/冲突/忙错误码；重试不丢 dirty、不自动强推、冲突失败保留行 |
| A-03 | `CompactionRecord`、RestorePlanner 真值、`Conversation.lastCompaction` | `compactNow` 三触发写记录；Store 恢复预览/局部恢复/占用刷新/备份 | Context 弹层最近压缩 + Archive 统计/预览/恢复确认/失败提示 | 记录 Optional 落盘重开仍在；归档剩余 `.bak`；旧会话缺记录占位 | no-room/over-budget 拒绝或确认、stale-selection、写失败回滚；budget cluster 回归 |
| A-04 | CostState/BudgetState/PriceSource 表；`UsageLedger` 移账规则 | Usage/Stats/CostBudgetMonitor 合并 live+ledger；preflight 返回可执行标志；UI 三态/预算节/来源 | 头部/面板/chip/预算设置/价格表/轨迹显示已知/部分/未知与未定价模型，不出现伪总额 | `compactedUsage` Optional 重开保持；旧会话懒补记；清空不回退 | 未知预算不硬阻断但明示未启用；非法/缺失价格显示 tokens；账本双计测试；旧键桥兼容 |
| F-04 | Diagnostic code/path/severity; TargetRow/status 真值；指纹 | Validate/Preview Core + 只读 JS；Studio 结果/刷新/拾取/Highlight；draft `verifiedAt` 指纹 | Studio 分组诊断 + host/路径/页面状态 + 目标命中/可见/矩形 + 只读标签 + 保存验证状态 | 不新增持久；`verifiedAt` 仅验证后写入; 旧适配器保持 | no-tab/unsupported/协议非法仍可看预览；选择器异常 invalid；零写哨兵；错误定位；不绕过审批 |
| W-05 | failureKind/claim 状态/coverage/time 模型 | Fetcher 返回 final/requested/times；Composer/Service 记录失败/跳过/搜索计数/去重；Store 回读；UI Evidence/Sources；桥 | 证据摘要条、未引用/不可用引文列表、未核验引文条目、失败/门控来源与时间标签、重定向、回读失败态 | Optional 字段旧解码；旧简报派生证据且不伪造抓取时间/不自动改 brief.md | 抓取失败/搜索失败/越界引用/写失败/读回失配均可见且不报 ready；`toexcerpts` 仅 verified |
| V-01 | ExportPlan 真值、ParityReport、阈值、差异声明 | 共享 plan 接导出与参考；顺序取帧/响度测量服务；Store stale/revision/错误；`parity` 命令与 Sheet | 导出状态行 Check Export Parity；Sheet 帧表/音频/声明差异/阈值/失败建议；`exportReport.lastParity` | 无持久；重启无上下文需显式 destination；旧工程/报告键不变 | no-export/stale-export/output-unreadable/invalid-time/reference-failed；尺寸/解码/音频轨错误精确；不阻断/不改文件 |
| I-03 | 几何 transform/矩阵、缩放导出规则 | `crop(to:)`/`flattenCrop`/`straightenAndCrop` 走 Core；导出先 crop 后 scale；`LayerRecord` 解码；state 矩阵 | 裁切后蒙版/文字/形状对齐且可再编辑；缩放导出尺寸/内容正确；工程重开规格/`psdAdjustment` 保留；矩阵可查 | 无新字段，旧工程解码兼容；保存/重开/再编辑证据；`.bak`/导出新文件 | 非法 crop/scale 拒绝；旋转/缩放按声明烘焙不报假错；撤销/重做覆盖；无源文件修改；护栏不变 |
| O-06 | 表格/行内/源类型/嵌入/分页/白板 presentation 规则 | 共享 Core 接 Markdown 预览导出、白板 HTML/MD/PDF/PPTX、Agent insert、`.board` 导入、桥导出入；Store/Panel 告警 | 长表/中文/代码/图正确导出，DOCX/PDF 独立回读；白板块顺序/UUID/评论保持、插入不替换、告警/截断可见、评论可选导出 | Markdown 源保存 `.bak`；`.board` schema 1 评论往返；旧导出默认行为兼容 | 缺图/超限 warning、坏/超限 `.board` 拒绝沿用、渲染错误/12k 截断显式、导入冲突评论报告；零静默数据丢失 |

## 11. 批次、依赖与第 0 天 Go/No-Go

**建议批次与提交节奏（每项独立提交；共享文件不混下次项）**：

1. **B1 低耦合先落地**：F-04（③）→ B-05（①）。两者互不依赖；先做 F-04 或 B-05 都行，各自 Core+harness → 桥 → UI/快照 → E2E → 回归；共享 `AutomationServer`/`Localizable` 分两次提交。
2. **B2 ② 连续性主线**：A-03（②）→ A-04（②）。A-04 复用 A-03 的压缩/恢复接线但独立提交；**Day 0 先做 A-03/A-04 状态机原型**（压缩→归档→局部/全量恢复→重压→清空→统计/ledger 不双计），通过再动手；若 A-04 受阻按裁剪顺序先交付 A-03（主题仍覆盖）后补 A-04。
3. **B3 内容可信与证据**：W-05（④）→ V-01（⑤）。两者独立；V-01 **Day 0 先做导出 plan/参考像素阈值 Go**（导出后抽帧稳定性、RAW vs engine 路径、sRGB/展平/响度差异），通过再扩 UI；W-05 先夹具+假模型路径。
4. **B4 图像保持**：I-03（⑥）。**Day 0 先做几何变换夹具 Go**（归一化/裁切/部分出界/旋转烘焙矩阵、缩放导出 bug 复现），Core 通过再改文档/导出；共享文档核心触达全部 `image-*` 回归。
5. **B5 办公产物**：O-06（⑦，含 O-05 文档）。**Day 0 两个 Go**：(a) Markdown 表格/行内/源类型/资源嵌入夹具；(b) PDF 块边界坐标与切片、`textutil` DOCX 结构/图片实测；做最宽的一项放最后，若分页或 DOCX 结构不达预期按 §8 边界显式降级（回退旧行为+告警，不交半成品 UI）。白板 insert/评论/表格可先独立提交或与 O-06 同一提交序列（遵循每项独立提交：O-06 是单主题项，内部可按小步提交）。
6. **收口**：全套改动后每项按验收矩阵跑定向/回归；harness 全量 + 静态门；在规划稿追加 §14 实施记录（日期、提交、验收数字、偏差）；更新 `ROADMAP.md`/`ROADMAP-BACKLOG.md`/`AGENT-HISTORY.md`/`docs/OFFICE-SUPPORT.md`/`docs/BRIDGE.md`；发版仍等用户明确说「发」并按 `docs/VERSION-PLANNING.md` 走闸门。

**依赖关系**：B-05 仅触 `Features/Sync` + 设置页 + 桥；F-04 仅触 DPP Studio/WebView 拾取回调/桥，**无新增 DPP schema/自动动作**；A-03/A-04 共享 AgentSession 压缩/恢复/统计路径，必须一起设计但分提交；W-05 只触研究简报管线/页面/桥；V-01 触导出准备，**必须先核对 raw/engine 分支与既有 `video-*` 回归**；I-03 触 `ImageEditorDocument`/导出核心，必须点名单回归；O-06 触 `MarkdownHTMLCore`/`DocumentConvert`/白板导出/Agent insert，必须确认不改变 Office 批量转换既有契约并跑 `office-batch-retry`/转换回归；任何项不新增同步域/不改后端 `crates/`。

**第 0 天 Go/No-Go 清单（失败处理见各项风险/边界）**：
- [ ] A-03/A-04：`Conversation` 可选字段旧 JSON 往返；RestorePlanner fit/partial/all/over/备注规则 harness；`UsageLedger` 五步状态机（压缩→局部恢复→全量恢复→再压缩→清空）无双计；压缩/请求组装旧回归。
- [ ] F-04：活动 WKWebView 只读 selector 查询返回值/异常/矩形边界与宿主匹配、参数绑定无注入；xvfb? macOS 封闭实例 local fixture 零写哨兵通过；selector 上限与 host/path 匹配真值。
- [ ] W-05：旧/新 Research 文档编解码；本地 fixture 页面 + 受控 compose 输出产生 claim/quote/failed/time/duplicate 全场景；brief.md/sources.json/meta.json 回读注入失败可检出；既有 `research-brief-e2e` 不回归。
- [ ] V-01：导出等价参考帧与导出抽帧在夹具上稳定（重复运行 diff 方差可接受、阈值合理）；确认 raw/engine 分支与响度/alpha 展平/尺寸同源方案；`frame` 旧命令输出不变。
- [ ] I-03：最小工程夹具包含偏移文字/路径形状/栅格蒙版/矢量蒙版/旋转文字；确认 `crop(to:)`/蒙版/归一化 remap/undo 快照/缩放导出 bug 复现；harness 几何正反算通过。
- [ ] O-06：`WKWebView.pdf(configuration:)` 逐片 rect 与 JS 块矩形坐标一致且无裁字/空白页（否则走显式 geometric fallback）；`textutil` HTML→DOCX 结构/图片 unzip 实测（否则声明边界+告警）；Markdown 表格/行内核心旧测试与新夹具；白板 Agent insert 修复/评论导入的最小桥验证。
- [ ] 环境：确认当前分支 `main` 干净基线 `8971c43f`；封闭实例/自动化环境可按规范启动，不触碰用户正式版与偏好；无并发长构建/harness。

## 12. DoR / DoD 与检查清单

**DoR（开始实施前）**：
- [ ] 用户明确说「按默认开始」或确认本规划（默认决策 D1–D12 未改即按此）；从 `main` 建 `feat/v0.9.34` 分支。
- [ ] 每项源码复核在实施前按类型/API/字符串重新查仓（行号可漂移）；冲突/现状变化时先改规划再动手。
- [ ] 已列清每项的新持久 Optional 字段 + `decodeIfPresent` 方案；无新同步域/后端改动；无新 Agent 工具名；所有新桥端点 `ep()`/`docs/BRIDGE.md` 预设。
- [ ] 第 0 天 Go/No-Go 项有最小夹具/原型与通过出口；若失败，按规划边界降级/顺延，不隐藏半成品。
- [ ] 环境基线：验证用户偏好 `aiActiveProfileID` 与偏好文件指纹；测试全自动封闭、按改动面、无用户授权前台步骤。

**DoD（每项完成定义）**：
- [ ] 实现与描述一致：声明/配置 → 执行接线 → 用户可见 → 持久化/重开 → 异常恢复五维证据都有对应层级的可复核结果（Core harness/定向 E2E/回归/回读）；不靠 state 字段或配置回显冒充完成。
- [ ] 新增纯逻辑进 `tests/run.sh` SOURCES + `tests/main.swift`；每个新 E2E 在 `tests/targeted.json` 注册并跑过；相关回归通过或如实记录环境/旧失败（先找根因、不当新回归掩盖）。
- [ ] Build 验证：Debug 构建零警告（或按规范的 clean 口径复核）；如触达 Release 条件分支另跑对应 Release 编译检查；**未构建不报完成**。
- [ ] 静态门绿：routes/`ep`/docs、tool-names 夹具（无新工具名）、本地化覆盖与格式、conventions、WHAT'S NEW 仅发版时；`Localizable.xcstrings` 不排序、新键三语。
- [ ] 安全/兼容红线：Optional+`decodeIfPresent`；`.bak`/原子写/安全新产物；无秘密进入桥/日志/快照/新字段；不触安装版、不重开沙箱、测试不借前台/权限；旧数据/旧桥键兼容。
- [ ] 单提交/可追溯：每项独立提交（不混共享文件未完成 hunk）；提交信息清晰；不手工改版本/构建号/tag；发版等用户说「发」。
- [ ] 记录：在 `docs/ROADMAP-0.9.34-PLAN.md` 追加 §14 实施记录（提交、验收数字、偏差/边界说明）；按流程更新 backlog/roadmap/AGENT-HISTORY/OFFICE-SUPPORT/BRIDGE；不改写旧历史结论。

**检查清单（收尾前逐项打勾）**：
- [ ] 七主题主线均落地且用户可见闭环；A-04 若顺延有明确记录与候补保留。
- [ ] 所有新 UI 有 AX id/快照 fixture（固定数据 `init` 备好、离屏可拍）、三语文案；快照不要求前台。
- [ ] 新桥端点/字段在 `docs/BRIDGE.md` 与 `ep()` 同步；`tests/check-routes.py` 通过；/video/edit actionNames 与 apply 零差异。
- [ ] 新 E2E 全自动封闭后台，环境跳过单列；假端点/临时文件/端口按规范清理；不占真实服务端口；不复活测试数据到用户范围。
- [ ] 测试后清理隔离域 `defaults delete me.siwi.Desire.automation` 并复核用户偏好指纹/`aiActiveProfileID` 未变；无残留开发实例/假端点进程。
- [ ] 已知边界写入规划/文档/UI 提示（不宣称不具备的能力）；旧分析报告仅追加后续链接不改写。

## 13. 后续迭代路线与逐步完善清单（合理项不丢）

### 13.1 后续分批建议（相对阶段，不预占版本号）

- **第一批（本版收口后优先讨论）**：
  - **I-04 大图提示可信**：8/16bit、单/多层实测与估算误差、250MP 拒绝边界不变；补 `LargeImageGuard` 传 bitDepth/layers、估算拆分与 `/image` 诊断；先测再改数字，不降护栏。
  - **A-06 技能可复用且不过时**：选一技能做版本/权限/失败用例，查 `SkillStore`/评估入口；限定权限完成任务、版本回滚、失败用例一致；不按提示词长度评优。
  - **B-06 扩展能力兼容提示**：基于既有能力声明，安装前声明↔实际 API 对照、未知能力明示；不承诺完整 Chrome 生态。
  - **F-05 Studio 动作试跑（原型前置）**：F-04 本版完成只读校验后，按审批/副作用语义做带审批的运行计划与审计原型；不直接执行动作、不绕审批；先过原型评审再排期。
- **第二批（证据/维护/专业深化）**：
  - **O-05 兼容矩阵持续维护**：本版 O-06 已更新 Markdown/白板边界并带样本/回读线索，后续随触达继续维护五维矩阵。
  - **A-03/Usage 旧数据回溯边界**：如用户样本显示旧会话/归档用量误差显著，再评估轻量迁移/扫描策略（不做全库启动扫描）。
  - **W-04 队列接管**：仅触达队列/租约时纳入；复用 `ResidentJob` 机制，先双封闭进程/唯一拥有者/无重复外部动作证据。
  - **V-05 HDR/HLG、V-06 嵌套序列、I-06 RAW/CMYK/PatchMatch/超大图分块、O-07 50k 只读流式/公式引擎/自由白板**：均保持独立 spike 门槛（用户样本、数据模型、平台/性能出口、失败回退），不捆绑进常规版本主线。
  - **F-06 有限表达式/断点续跑、W-07 持久 Webhook 投递/幂等**：保留暂缓门槛（F-01/02 稳定 + 真实需求；W-01/02/03 稳定 + 断电/重启需求），不先造第二套队列/任意脚本。

### 13.2 逐项保留与暂缓理由（对应参考文档，仅辅助参考）

| 候选 | 状态（v0.9.34 规划） | 理由/下一步 |
|---|---|---|
| B-05 | 纳入本版 | 逐域失败有基础状态但不可操作，理论轻量高收益；保留后端/协议不改 |
| B-06 | 保留 | 与扩展安装改动绑定；需先核能力声明覆盖，独立主题容量让位 |
| A-03 | 纳入本版主线 | 现有压缩/归档强但恢复可瞬间再压且不可解释；聚焦记录+预算恢复，不改算法 |
| A-04 | 纳入本版随附 | 与 A-03 用量/上下文账本天然衔接；小范围高价值；容量紧可顺延 |
| A-06 | 保留 | 需选真实技能样本与评估契约，先做技能/权限调查 |
| F-04 | 纳入本版 | 只读校验/预览补齐 Studio 安全验证缺口；不扩动作执行（F-05 后列） |
| F-05 | 暂缓（F-04 后原型） | 动作试跑需审批/副作用语义接入；先有本版只读与目标预览 |
| F-06 | 暂缓（门槛） | F-01/02 稳定后、真实表达式需求；禁止任意脚本求值 |
| W-04 | 保留（触达队列时） | 先有队列/租约真实变更成本；复用 ResidentJob，不上新队列 |
| W-05 | 纳入本版 | 研究结果核验是自动化交付信任主线；只做机械证据不冒称语义裁判 |
| W-07 | 暂缓（门槛） | 需 W-01/02/03 稳定 + 真实断电/重启需求；不先造持久投递 |
| V-01 | 纳入本版 | 预览/导出已有共享合成但差异不可见且 E2E 独占；产品内按需证据闭环；不改编码器 |
| V-05/V-06 | 暂缓（独立 spike） | HDR 需真 10bit 样本/平台核对；嵌套时间线语义复杂 |
| I-03 | 纳入本版 | 裁切蒙版/对象/缩放导出是真实一致性 bug；矩阵声明旋转烘焙边界；不改图层架构 |
| I-04 | 保留（本版未取） | 大图估算与实测有价值；需独立测量计划与 bitDepth/layers 传递，先保证 I-03 变换正确 |
| I-06 | 暂缓（独立 spike） | RAW/CMYK/分块各自需真实样本与色彩/性能契约 |
| O-05 | 部分随 O-06 更新，持续维护 | 矩阵认证需源码+外部样本；本版更新 Markdown/白板行并持续维护 |
| O-06 | 纳入本版 | Markdown/白板产物保持与回读缺口明确（相对图/表格/插入/评论/分页/截断）；限格式边界不改引擎 |
| O-07 | 暂缓（独立评估） | 50k 流式/公式引擎/自由白板每个都需独立样本与性能出口 |

### 13.3 本版可选轨与边界

- **⑩ DPP 轨**：无新增 DPP schema/健康协议/执行能力；F-04 仅 Studio 只读校验与目标预览（活动标签顶层 document、零写默认、显式临时高亮），不做动作试跑/审批/自动启用；DPP 健康分类与自动停用阈值保持 v0.9.33。
- **⑪ Website 轨**：本版无操作（不更新站点/发版页；发版步骤仍手工）。
- **⑫ Rust 轨**：本版无 `crates/` 改动；B-05 不改同步协议/后端域，其余均为 macOS Swift 侧与现有桥/文档；若实施中出现非预期 Rust 需求，先停下改规划再决定，不顺手扩轨。

## 14. 实施前开放决策与检查记录

**开放决策（已有默认，未改按默认开工）**：
1. **A-04 是否随本版**：默认纳入（② 随附小项），若想更瘦可顺延至后续；不影响 A-03 主题覆盖。
2. **F-04 高亮范围**：默认 default 零写零滚动 + 显式 `highlight:true` 才临时描边/滚动；若要求绝对零 DOM 变更，可把 Highlight 仅保留为元素框 2D 外框（需另设 WebView overlay 方案）——默认按复用现有临时高亮的轻量方案，E2E 用默认零写与显式高亮分离断言。
3. **B-05 逐域重试按钮文案/动作集合**：按 D2 表实现；`Update Server` 不自动更新服务端，只显示说明/既有提示链接；`Check Connection` 仅说明不弹系统面板。
4. **V-01 阈值与方法**：默认 `maxMeanAbsDiff=6/255`（对齐既有 E2E 口径）、`maxAudioDeltaDB=1.0`，参考走导出等价路径；如 Day 0 数据显示编码器方差需要调整，记录样本与理由后改默认并在规划/文档同步，不在代码里暗改。
5. **W-05 渲染附录长度**：默认完整列出失败/门控来源与未核验引文；无引用论断在 `brief.md` 中按“编号+节+摘要前 80 字”限长列出、JSON/UI 完整，具体上限实现时按夹具确定并写文档（不隐藏计数）。
6. **O-06 白板 PDF 截断策略**：保留 12,000pt 上限但必须显式 `truncated/complete:false` 告警；不尝试把超长板自动分块渲染（quote 高复杂度放后续），HTML 导出作为无截断替代并在告警中提示。
7. **I-03 破坏式裁切 UI 提示**：不强行新增确认弹窗；矩阵降级说明接到现有状态/导出提示（若现有流程无合适提示位，至少桥 state/文档与测试矩阵可查，UI 细节实施时按现有交互最小接线）。
8. **本地化**：全部新界面文案/错误/告警三语（zh-Hans/en/zh-Hant），沿用 `Localizable.xcstrings` 保留键顺序与逐字节往返配方；不新增仅英文 key。

**规划检查记录（2026-12-17）**：
- 基线 `main` / `8971c43f`（v0.9.33 已发版本回填）；设计前已读 `docs/VERSION-PLANNING.md`、`docs/README.md`、`docs/ROADMAP.md`、`docs/ROADMAP-BACKLOG.md`、七份 `docs/ANALYSIS-*-2026-12-16.md`、`docs/ANALYSIS-THEMES-2026-12-16.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/OFFICE-SUPPORT.md` 及 v0.9.33 规划/实施记录。
- 对七项主线与 A-04 逐项在当前源码核对关键 `file:line` 与现有测试/桥面；确认不重复既有能力（Studio Validate/只读抽取已有但非 ops 校验/目标预览缺失；同步逐域状态/退避已有但分类/重试缺失；压缩/归档已有但恢复预算/记录缺失；视频导出校验已有但预览导出证据缺失；图像 `setCrop` 非破坏已有但破坏式裁切/缩放导出/解码有 bug；Markdown/白板主体已有但相对图/表格/插入/评论/分页/告警有缺口）。
- 本稿只新增规划文档（并按流程更新 ROADMAP/BACKLOG），**未改实现代码、未建分支、未构建/跑测试、未发版**；后续若用户说「按默认开始」再按 §11/§12 执行。

> **实施记录**：待实施后在此追加（按 v0.9.33 风格记录每项提交、验收数字、偏差/旧环境观察与收口信息；本版规划稿状态仍在规划中）。

## 14. 实施记录（2026-12-17）

**实现提交**：`ed03907d feat(v0.9.34): implement seven-theme follow-up (B-05/F-04/A-03/A-04/W-05/V-01/I-03/O-06)`（分支 `feat/v0.9.34`；收口文档另提交）。A-04 与 A-03 同轮实现但独立逻辑与桥字段。

**逐项交付与验收数字**：

| 条目 | 交付摘要 | 验证 |
|---|---|---|
| ① B-05 | `SyncFailureCore`（分类/下一步/逐域重试纯规则）、`SyncFailureRecord` 内存态、API 结构化错误、逐域 `retry(domain:)`、`/sync/status.failure`/`/sync/retry`、设置失败摘要/逐域按钮/快照 `syncfailures`、失败健康输入与冲突失败保留 | harness 分类/真值测试通过；`sync-failure-nextstep-e2e.py` **19/19**；定向回归未跑（本轮仅新增面） |
| ② A-03 | `CompactionContinuityCore`、`Conversation.lastCompaction`（Optional 手写 Codable）、压缩记录（tier1 机械/块压语义）、按预算 `RestorePlanner`/fit/partial/over 保护、归档 `preview`、`/agent/context`、`/agent/archive/restore` 扩展、Archive Sheet 预览/勾选/超预算确认、Context 弹层摘要/View Archive、快照 `contextcompaction`/`archiverestore` | harness 通过；`context-continuity-e2e.py` **22/22** |
| ② A-04 | `UsageLedgerCore` + `Conversation.compactedUsage`（按日+模型）、压缩/恢复/清空账本移动、`AgentUsage` 已知/部分/未知字段、`AgentCostPresentationCore` 三态/来源/预算态、头部/面板/设置预算快照/价格来源、`/agent/context`/`/agent/messages`/`/agent/stats`/`/agent/cost-budget` 字段、预算未启用警告 | same E2E 内成本/账本检查通过；harness 通过 |
| ③ F-04 | `DPPStudioValidationCore`（结构化诊断/ops 映射/选择器提取/目标状态/指纹）、`DPPStudioPreviewService`（只读 JS/活动标签/上限/host+path）、`/dpp/studio/validate`、`/dpp/studio/preview`、draft `verifiedAt` 改为显式、Studio 诊断/预览/拾取/Highlight、快照 `dppstudiovalidation`/`dppstudiopreview` | harness 通过；`dpp-studio-preview-e2e.py` **21/21**（默认零写/事件/滚动哨兵、显式 highlight、错误码、verifiedAt、快照） |
| ④ W-05 | `ResearchEvidenceCore`（claim 状态真值/失败归因/时间解析/机械证据附录/URL 归一化）、模型可选字段、Fetcher 实际抓取时间与 published/updated 分离/请求 URL、Composer/Service 失败候选与去重/回读、Store 写后回读（失配置 failed/readback-failed）、UI Evidence/时间/状态、桥 state/list 字段 | harness 通过；`research-evidence-e2e.py` **12/12** |
| ⑤ V-01 | `VideoParityCore`（阈值/帧差/音频差/采样/声明差异/报告）、`VideoParityService`（导出等价参考合成、AVAssetImageGenerator 逐帧 RGBA 比较、AudioLoudness 对照）、`runParityCheck`（默认最近导出 + stale-export、显式 destination）、`noteExportSuccess` 上下文、`POST /video/edit action=parity`、导出状态按钮/`VideoParitySheet`、快照 `videoparity`、`exportReport.lastParity/canParity` | harness 通过；`video-parity-e2e.py` **17/17**（真实 H.264 导出通过、错色文件失败、stale、错误码、快照） |
| ⑥ I-03 | `ImageGeometryTransformCore`（几何/矩阵/缩放导出尺寸）、`crop(to:)` 裁栅格蒙版+平移文字/形状/路径/重映射归一化矢量蒙版+路径轮廓、`straightenAndCrop` 同步、`ImageEditorSession.export` 缩放基于 cropped source、`LayerRecord` 补解 `vectorMask`/`psdAdjustment`、桥 state `cropRect`/`textAnchor`/`shapeGeometry`/`vectorMask.pointData`/`psdAdjustmentPresent` | harness 通过；`image-object-preservation-e2e.py` **19/19**（非破坏/缩放导出/蒙版/规格/矢量蒙版/重开） |
| ⑦ O-06（附 O-05） | `MarkdownTableCore`（共享表格解析/序列化/转义/空单元/对齐）、`MarkdownExportCore`（显式源类型/本地相对图 data URI/缺失·越界·超限 warnings/纯文本 HTML）、`MarkdownHTMLCore`（表格对齐属性/行内代码保护/围栏 info+闭合规则/带 <p> 不误判 HTML/打印 CSS）、`DocumentText` HTML 直接写 prepared HTML、`DocumentConvert`/MarkdownDocumentView 传源类型与 baseURL、白板 Agent `insert` 真插入、`.board` 导入保留评论/追加合并、HTML 共享表格/note Markdown/可见标题/评论附录、PPTX 共享表格/去重标题、PDF `pdfResult` 渲染错误+12k 截断告警+缓存键含 height / 面板提示、桥调试与 docx/PDF 导出读回；`docs/OFFICE-SUPPORT.md` 更新 Markdown/白板行与边界 | harness 通过；`office-preservation-e2e.py` **9/9** |

**总体验证**：harness **8240/0**（本地化覆盖 8662 键三语齐全、What's New 39 条结构正常、routes/工具名/约定巡检零违规；`video-pro-actions` 61/61/61）；Debug 构建 `xcodebuild ... build CODE_SIGNING_ALLOWED=NO` **BUILD SUCCEEDED，0 条代码警告**；定向七套 E2E 全部通过（19/21→21/21、22/12/17/19/9）。既有相关回归（`--no-activate`，同一轮）**14/14 套全过**：dpp-forms、dpp-adapter、dpp-adapter-health、video-alpha-export、video-frame-export、video-export-diagnosis、image-crop、image-vector-mask、image-export-integrity、image-ora、markdown、pptx-export、pdf-export-pages、archive-search（共 248 个 ✓，0 失败）。未发版、未合并 main、未更新版本号/CHANGELOG 冻结/What's New（等「发」）。

**偏差与已知边界（诚实记录）**：
- **F-04**：Studio 以 JSON 编辑器为主体，拾取器采用“Pick Selector → 只读选择器栏 + Copy”轻量接线而非逐字段按钮；E2E 未对 `about:blank`/不支持页做前端预览断言（Service 保留 `unsupported` 分支，活动页为普通 HTTP 页面夹具）。
- **A-04**：成本 UI 更新集中在头部/面板成本条/预算设置快照/价格来源；成本分解 popover 与轨迹视图未全部改接归档账本（统计、预算、`/agent/context`/`/agent/messages`/`/agent/stats` 已含账本）；归档账本旧会话懒补记在加载/播种时为内存+保存路径，未做全库回溯迁移。
- **W-05**：E2E 用 DEBUG 夹具种入含可读/门控/失败来源的简报验证 state/list/回读/toexcerpts；生产 Composer/Fetcher/Service 改动经编译与 Core/harness 验证，未在 E2E 跑真实网络抓取或假模型全文流水线；未增加 `researchbriefevidence` 离屏快照 fixture（Evidence UI 已实现）。
- **V-01**：未新增独立 `VideoExportPreparationCore` 文件；参考路径使用 `VideoEditorStore.composed(for:)`（导出等价响度/预设尺寸），但未重构 `exportRaw`/导出管线为共享同一 plan；若直接导出旁路与参考配置不同（如设了响度目标但走 raw），parity 会如实报告差异。`video-parity-e2e.py` 的无预设夹具通过 17/17；alpha/响度专项对照留给既有 video 回归/后续统一。
- **I-03**：UI 仅桥 state 暴露矩阵/几何字段，未新增对象保持检查面板或旋转烘焙确认弹窗；`psdAdjustment` 重开保持由工程解码/harness 覆盖，E2E 未额外创建 PSD 调整层。
- **O-06**：`textutil` DOCX/RTF 实测仍会扁平化表格/不保留本地图片（E2E 日志 `w:tbl=False/media=False`），已在 `docs/OFFICE-SUPPORT.md` 写明边界并给出 warning；本轮未实现块边界 PDF 分页规划（PDF 保留 A4 几何切片 + 打印 CSS/字体图片等待）；未扩展 `/whiteboard/export` 全格式/导入桥，`.board` 评论导入/追加在 UI 路径修复并由静态/编译校验，E2E 以 HTML/Agent insert/PPTX/PDF 告警为主；`whiteboard HTML` includeComments 默认 false 以保持旧输出兼容。
- **提交粒度**：因多主题共享 `AutomationServer` / `Localizable.xcstrings` / `tests/main.swift` / `tests/run.sh` / `targeted.json`，本轮实现合并为一个功能提交 `ed03907d`（设计规划 `c8b66d92` 独立），与 v0.9.33 的逐项提交不同；后续修复建议按项补提交，不混改。

### 14.1 后续补全（2026-12-17，待发版期间继续丰富）

**提交**：`f2ce923e fix(v0.9.34): unify video raw export loudness and verify audio parity`、`b515f09b feat(v0.9.34): enrich cost/evidence/image/whiteboard verification surfaces`（均基于 `feat/v0.9.34`，未发版/未合并 main）。

- **内置 desire:// 泄漏修复**：`38adb763` 修复测试中 `/new-tab desire://tools/videoEditor` 触发 WebKit LaunchServices 打开正式版 VideoPro 的问题（`InternalURLPolicy` + `TabManager.addTab` 内部路由 + `Tab.init`/恢复守卫 + WebView 策略 cancel + 去掉重复 open）；新增 harness 8254/0、Debug 0 警告、video-parity 17/17，运行前后正式版 PID 不变且无 LaunchServices open 日志。
- **V-01**：`exportRaw` 改走 `composed(for:)`（与预设/引擎/parity 参考一致的整轨响度），`video-parity-e2e.py` 加入真实音频片段并断言参考/导出 LUFS、Δ 在阈值内与 `passed`（**17/17**）。
- **A-04**：`CostBreakdown.derive` 接收 `UsageLedger`，归档用量独立成 `archived` 组；成本分解 popover 按 "Archived" 标签展示，桥 `/agent/cost-breakdown` 传 `session.compactedUsage` 并补 `knownUSD/unpricedTokens/unpricedCalls/unpricedModels`；context-continuity **24/24**（含全恢复后 archived 组消失/计价回流断言）。
- **W-05**：拆分 `ResearchBriefDetailView`（页面与快照共用、props/callbacks 零 Store 依赖），新增 `ResearchBriefEvidenceFixtureView` 与 `/panel/snapshot?name=researchbriefevidence`；research-evidence **13/13**。
- **I-03**：`ImageGeometryTransformCore.matrix()` + `/image/state` 新增逐层 `objectPreservation` 与全量 `preservationMatrix`，新增 `ImageObjectMatrixFixtureView` 与 `/panel/snapshot?name=imageobjectmatrix`；image-object-preservation **21/21**。
- **O-06**：新增 `WhiteboardImportCore`（`.board` 解码/schema 拒绝、new/replace/append 合并、评论绑定/整板保留与重复/无主跳过原因、maxBlocks）；本地导入与 Gallery 改用同一 Core；桥新增 `POST /whiteboard action=import`；`/whiteboard/export` 扩展 `html|markdown|pdf|board`（`comments=1`/`includeComments`），Markdown/PDF 支持评论附录（`WhiteboardSpec.markdownExport(includeComments:)`、`WhiteboardPDFExport.pdfResult(board:includeComments:)`），面板增加 `Include Comments` 开关（默认关）；office-preservation **18/18**（含 .board/HTML/Markdown/PDF 导出回读、桥 import append 评论保留/跳过与拒绝码）。
- **F-04**：E2E 增加无 URL 新标签页 `pageState=unsupported/targets=[]` 断言，并让夹具通过独立新标签定位（避免同实例前序用例切换标签影响）；dpp-studio-preview **22/22**。
- **补全后总验证**：harness **8252/0**（本地化新增 13 键三语齐全、静态门零违规）；Debug 增量构建 **BUILD SUCCEEDED，0 条代码警告**；定向补测 6 套全过（context-continuity 24、research-evidence 13、image-object-preservation 21、office-preservation 18、dpp-studio-preview 22、video-parity 17）。
- **仍未关闭的边界**：DOCX/RTF 仍受 `textutil` 限；PDF 仍 A4 几何切片（`PrintPaginationCore`/块边界规划未实现）；F-04 仍是轻量只读拾取栏；A-04 轨迹视图未接账本；W-05 E2E 仍为 DEBUG 夹具；O-06 `.board` 导入 UI 路径与桥共享 Core 经 harness/桥 E2E 验证但未单独自动化 UI 点击。归档账本全库回溯迁移仍未做。

### 14.2 发版记录（2026-12-17）

- 用户明确说「发」。`feat/v0.9.34`（含收口、补全与发版准备提交，HEAD `aa98140d`）已 ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.34` 回执提交 **`f6fccf48`**（`releaseBuild=passed` 增量 Release 构建零警告 + `smoke=passed` **48/48**；harness/190/agentEval/perf 默认 skipped）。
- `scripts/release.sh 0.9.34` 从 main 创建并推送 `release/v0.9.34`，冻结提交 **`2bcf5c09c120b811e5d36e31db072d5203a568a3`**（版本 0.9.34 / 构建 **675**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8254/0**（本地化 **8681** 键三语齐全、What's New **40** 条最新 0.9.34、约定/路由/定向登记静态闸门通过）、`check-rust.sh`（fmt/clippy -D warnings/test）全过、闸门回执校验通过。
- `release-local.sh` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）完成双架构 Release 构建（arm64/x86_64 均 **0 警告**）、签名、打包、上传与回验：
  - arm64 `Desire-v0.9.34-macos-arm64.zip` **72,208,157 B** SHA-256 `2bd215e9194b23b7c263013b0c1bc912eeb11c8aa92126d18cd63256cc913ac7`
  - x86_64 `Desire-v0.9.34-macos-x86_64.zip` **75,671,411 B** SHA-256 `2b0aae24f85632b5178080388e849e4242b257a9db249775f5107b1cf6dc79e8`
  - `SHASUMS256.txt` **195 B** SHA-256 `6aee8106d9fd2a656e745d32a51c629a8422512a0e67a578569d8fb95b0fce1f`
  - `rollout.json` **35 B** SHA-256 `a8fb05adf662f46d506e7bec83141ca3f3202dd04881eea95e817fbd9bcbb2d9`
  - 远端资产 digest 与本地/三方一致；arm64/x86_64 解包版本/架构通过；x86_64 sidecar 架构校验通过（本机无 Rosetta 跳过执行握手）；差量包未构建（可选）。
- tag `v0.9.34` 指向 `2bcf5c09`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.34 ；`release/v0.9.34` 已 ff 合回 `main` 并推送（回填前 main = `2bcf5c09`）；发版回填更新 `ROADMAP-0.9.34-PLAN.md`、`ROADMAP.md`、`ROADMAP-BACKLOG.md` 与 `AGENT-HISTORY.md`。
- 发版后清理隔离偏好域（`defaults delete me.siwi.Desire.automation`），核对用户 `me.siwi.Desire aiActiveProfileID` 仍为 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`、无残留 dev/fake/xcodebuild 进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。
