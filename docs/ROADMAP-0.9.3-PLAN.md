# v0.9.3 规划稿（2026-12-08）—— 七大主题首版：AI 编辑器深水区 · 办公真编辑 · 七线并进

> **状态（2026-12-08）**：**已发版**（提交 `17ca2d8d` / 构建 **644** / tag **`v0.9.3`**；
> 云端 run [48035023729](https://github.com/browser-rs/Desire/actions/runs/48035023729)
> 四作业全绿，双架构 **32m03s / 63m23s**，合计 **67m30s**）。
> **真实差量**：v0.9.2→v0.9.3 arm64 **6.3MB** / x86_64 **7.1MB**
> （全量 59.1 / 61.5MB）。
> **11 项主交付全部落地**：①-1 下载队列跨重启（8/8）、②-1 跨会话归档检索
> （17/17）、③-1 离屏档案/容器继承（14/14，pagewatch 回归 15/15）、④-1 数据集
> 快照差异（11/11）、⑤-1 Smart Cut（11/11）+ ⑤-2 Auto-reframe（15/15）、
> ⑥-1 蒙版工作站/批量抠图/enhance auto/预设统一（mask 节 17/17）、⑥-2 大图护栏
> 入口收口（300MP resize/canvassize 被拒）、⑦-1 表格写出（12/12）、⑦-2 PPTX
> （24/24）、⑦-3 Markdown 工作台（12/12）。**可选轨道**：DPP 适配器更新检查
> （dpp-adapter 20/20）、Rust odt/epub 提取器（cargo 10/10；sidecar 39/39）+
> 发版 clippy 门禁；Website 0.9.3 发版页未单独做，顺延到 v0.9.4 的 Website 轨道。
> **闸门（全绿）**：harness **5361/0**、190 全量 **191/191**（解锁复跑，
> 17:39:40→17:51:31 约 **11:51**）、agent-eval **186/186**、perf-probe Release
> **7/7**（冷启动 **247ms**、41 标签恢复 44ms、懒建 0）、release 冒烟 **39/39**、
> Release clean **零警告**、cargo fmt/clippy 零警告、本地化 **6100 键**三语齐全。
> 锁屏期间那次 190 的唯一失败（MUSCLE12 借用前台）已复测通过。
> **已知边界**：upscale 超 250MP 是拒绝而非分块放大（验收允许"拒绝或降采样"）；
> Vision 主体路径无合成 E2E（批量抠图用可检出的人形剪影覆盖）；聊天/电子书
> 的 Markdown 渲染器保持原样（本版只统一了 `MarkdownHTMLCore` 的表格/图片）。
> 基线：v0.9.2 发版提交 `ed1e8f6a`；发版提交 `17ca2d8d`（tag `v0.9.3`）。
> 版本号规则（`docs/ROADMAP.md:2601`）：0.9 段继续 → **0.9.3**。
>
> **为什么现在扩到七主题**（2026-12-08 用户定规）：VideoPro / ImagePro / 办公能力
> 已经是产品面最大的三块（合计 30+ 万行、独立入口、独立命令面与评估集），但此前
> 一直寄居在"替人干活/工具"主题下，没有独立路线图，导致专业编辑器与办公能力只能
> "顺手做"。从本版起它们是**一等主题**，与浏览器、Agent、融合、替人干活并列：
> ① 浏览器基础 ② Agent 基础 ③ 浏览器 + Agent 融合 ④ 浏览器替人干活
> ⑤ VideoPro ⑥ ImagePro ⑦ 办公能力；贯穿 = ⑧ 可靠性与质量 ⑨ 可发现性。
>
> **本版三件事**：① 把 Vision/转写这类"已在本机"的 AI 做成**成品工作流**
> （Smart Cut、自动重构、抠图/蒙版工作台）；② 把办公从"看得见"推到"写得出、改得动"
> （先修表格保存损坏数据的 P0，再补 PPTX 写出与 Markdown 编辑）；③ 四旧主题各取
> 一项，保持主线不停。
>
> **核实先于规划**（2026-12-08 四路只读审计 + 逐条 grep）：已明确剔除"看起来缺、
> 实际已存在"的候选——VideoPro 的转写/字幕烧录/代理/关键帧/调色/批量；ImagePro 的
> 抠图 `cutout`、主体/色彩/亮度选区、精修、16-bit P3、`.desimage`；办公的 PDF 批注/
> 表单/页面管理、表格单元格编辑、Office 互转；Agent 的会话分支、记忆同步（BGE 向量
> + BM25 降级）、自动路由；浏览器的标签概览搜索。下面每项都按"用户场景 → 现状依据
> （file:line）→ 设计契约 → 实现拆解 → 验收 → 风险"展开。
>
> **不做**：passkey（Apple 账号未续费）、MCP server 工具面补齐、Remote/iOS 新能力、
> 插件商店、生成式图像/视频模型（本机扩散 1–2GB，v0.8.86 已拍板否决；本版继续用
> Vision + Core Image + 端上转写）。**任何"新增同步域"的候选本版都不做**（DPP 适配器
> 同步、审批规则同步、定时任务同步）：服务端域白名单只有 19 个
> （`crates/api/src/modules/sync/sync_model.rs:23-43`），加域要服务端部署，且 DPP
> 同步在 v0.9.2 已明确顺延。

---

## 0. 主题地图与范围守卫

| # | 主题 | 现状成熟度 | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础 | 高（下载/标签组/隐私/媒体/WebApps 均成体系） | 下载队列跨重启（0.9.2 回归面） | 地址栏候补下拉、Site Data 跨档案作用域 |
| ② | Agent 基础 | 高（304 工具、MCP 双向、记忆/技能/调度/成本） | 跨会话归档检索与读取 | 语义索引补 reading list/eBook、会话回收站 |
| ③ | 融合 | 高（DPP 事件/断点/页面观察/工作流） | 离屏工作继承 profile/container（账号安全） | 就地改写选区、DPP 适配器更新检查 |
| ④ | 替人干活 | 高（定时/链/crew/后台作业/研究/内容运营） | 数据集快照差异 | crew 账本与中断续跑、mission 模式 |
| ⑤ | VideoPro | 专业剪辑 45 动作，**AI 只到转写** | Smart Cut（文本驱动剪辑）+ Auto-reframe | 场景切分、自动调色匹配、多机位 |
| ⑥ | ImagePro | 专业修图 57 动作，AI 只到 Vision 选区 | 抠图/蒙版工作台 + 大图安全收口 | 对象移除 2.0、持久历史、RAW |
| ⑦ | 办公 | 查看/转换强，写出弱且有数据 bug | 表格写出 P0 + PPTX 写出/编辑 + Markdown 编辑器 | docx 段落编辑、PDF 签名/扁平化、公式引擎 |

**范围守卫**（时间不够时按此顺序裁）：必做 = ⑦-1 表格写出（数据完整性，P0）、
⑤-1 Smart Cut、⑦-2 PPTX 写出（旗舰）；可裁剪 = ⑥-2 大图收口、⑦-3 Markdown、
⑤-2 Auto-reframe；四旧主题各一项不裁（框架要求）。本稿共 **11 项**（①1 ②1 ③1
④1 ⑤2 ⑥2 ⑦3）+ 贯穿墙钟 + 三条可选轨道各 1 项（可裁剪）。任何一项落地前先确认
`tests/targeted.json` 有对应定向检查。

**已拍板（2026-12-08 用户）**：
1. **PPTX 先最小可用**：本期只做标题/要点/备注/图片页；表格页与主题色后续。
2. **Markdown 先独立编辑器**：源码 + 实时预览 + 导出；统一电子书 md 渲染留后续。
3. **表格保留**：未编辑的工作表原样保留（公式/样式不丢）；编辑过的表按值写出并在
   UI 明示 + `.bak` 兜底——不引入完整 xlsx 对象模型。

---

## 可选轨道（用户 2026-12-08 增补，不占七主题配额）

三条持续轨道；v0.9.3 各取 1 项（均标"可裁剪"，容量不足时整轨顺延并在发版记录
里注明）。

### ⑩ DPP 持续完善

**每版固定动作**：盘点适配器契约 / Studio / spec+SDK / 网站文档 / 桥端点 / 测试
夹具，决定本版取 1 项还是"无变更"。

**本版取**：**适配器更新检查**——适配器已记录 `sourceURL`/`installedAt`/
`verifiedAt`（`DPPAdapter.swift:28-39`），设置页只有 Verify；新增
`checkForUpdate(name:)`（拉取记录源、SHA-256 比对）+ 每行"检查更新 / 更新"
（HTTPS-only、显式 Apply、保留启用态），桥 `/dpp/adapters/check-update|update`；
与 Skills 的更新检查 UX 同构（`AgentSkillsView.swift:390-415`）。

**后续池**：Studio 表单/预览增强、spec 版本化与一致性夹具、`website/dpp`
适配器画廊、跨设备同步（服务端域白名单，未排）。

### ⑪ Website 定期更新

**发版日检查清单（每个 tag 必跑）**：① 版本号（`release.sh` 自动改
`website/index.html`）；② 下载链接指向新 tag、SHASUMS 链接；③ What's New 亮点与
截图；④ FAQ 可见块与 JSON-LD 同步（`tools/check_faq_sync.py`）；⑤ `sitemap.xml`
lastmod；⑥ `website/dpp` 的 spec/sdk 版本；⑦ `gallery/skills` 索引；
⑧ `llms.txt` 与 `404.html`；⑨ IndexNow 推送（`scripts/indexnow-ping.sh`）。

**每季度**：截图与功能亮点刷新、SEO/性能/可访问性巡检、坏链检查。

**本版取**：0.9.3 发版页——What's New 三条亮点 + 三张新截图（VideoPro Smart Cut、
ImagePro 抠图工作台、办公 PPTX）。

### ⑫ desire-tools（Rust 扩展）及时丰富

**现状**：`crates/ext` 六个 crate（core/fetch/download/extract/proxy/run），随包
`desire-tools` sidecar；`extract` 已覆盖 docx/pptx/xlsx/xls/xlsb/ods/csv；
`sidecar-e2e.py` 覆盖握手/调用/兜底；协议版本在 `crates/ext/core/src/lib.rs`。

**每版至少 1 个**：新提取器/工具 + `sidecar-e2e` 用例 + `tool-catalog-e2e` 登记；
无则记录"本版无"。

**本版取**：`extract` 新增 **odt 或 epub 之一**（文本/结构提取，带测试夹具）+
sidecar 协议能力声明；顺带把 **release 的 Rust 闸门补 clippy**（与 CI 同口径，
本轮就是因此漏了 4 条）。

**后续池**：eml/msg、HTML 正文提取、下载器 DASH/断点续传增强、代理 WebSocket、
`run` 超时/沙箱、协议版本化。

---

## 一、浏览器基础能力

### 1. 下载队列跨重启（P1 · 回归修复）

**用户场景**：并发上限内排着队的下载，重启浏览器后仍在"等待空位"，而不是变成
"已暂停"被"全部恢复"一次性拉起（绕过 v0.9.2 刚立的并发闸门）。

**现状依据**：`isQueued` / `isWaitingForWindow` 是**内存态**（`DownloadItem.swift:33-38`
明确注释不入 `HistoryItem`）；`HistoryItem` 只存 id/文件名/字节/状态/`isPaused`/
`portableResume`/限速（`DownloadStore.swift:1660-1694`），`toDownloadItem()` 不恢复
队列标记（`:1713-1726`）。于是重启后排队行变成 `isPaused && !isQueued`：渲染成
Paused，`Resume All` 把它们当"用户暂停"直接拉起——0.9.2 的"排队≠暂停"在重启后
失效（`DownloadStore.swift:478-482`）。

**设计契约**：`HistoryItem` 增 optional `isQueued` / `isWaitingForWindow`
（`decodeIfPresent`，旧 blob 默认 false/nil），`toDownloadItem()` 恢复；启动泵
（`resumeQueuedIfPossible`）与开窗守卫仍是唯一放行口，恢复的排队行**不得**自动
批量启动；桥 `/downloads` 的 `queued` 已是 E2E 真值，补 `waitingForWindow`。

**验收**：`tests/download-queue-restart-e2e.py` **8/8**：上限 1、三个慢夹具 →
1 传输 + 2 排队 → 桥退出 → 同 dataDir 重启 → 原排队行仍是 `queued`（或被启动泵
放行一个），不会伪装成用户暂停；任意时刻在传 ≤1。原 `download-queue` 7/7 不回归。
**边界**：quit 与 WebKit 的排队回调仍有毫秒级竞态，极端时可能少恢复一行排队行
（核心"不伪装成暂停/不越闸"已由断言覆盖）；已把排队标记在 `markQueued` 时立即
落盘并纳入 history 过滤。

**风险**：旧历史解码兼容；数组顺序只保证展示顺序，不当优先级；绝不启动即全放。

## 二、Agent 基础能力

### 1. 跨会话的归档检索与读取（P1）

**用户场景**：三个月前一段长会话被压缩归档，现在要"上次那个方案在哪"——会话
列表搜索、`readConversation`、语义检索都应能找到归档里的原话，而不是只说
"No matches"。

**现状依据**：当前会话内的查找已含归档（0.9.2 件 4，
`AgentPanel.swift:944-950`，归档读取 `AgentSessionStore.swift:1087-1093`）；但
`ConversationStore.search` 与摘要只扫 `conv.messages`、`transcript(id:)` 只遍历活
消息（`ConversationStore.swift:89-150`）；Agent 工具与桥都走这条路
（`BrowserToolProvider+PageTools.swift:1267-1287`、`/conversations/search`）；语义
会话索引也只有最近 200 × 40 条活消息（`SemanticIndexSources.swift:24-59`）。

**设计契约**：`ConversationStore` 的搜索/摘要/转写合并
`conversation-<id>.archive`（按会话缓存、限量、按消息 id 去重），命中标记
`archived`；`transcript(id:)` 带归档段与 `archived` 标记；`.conversation` 语义源
索引归档回合（沿用隐私开关）；桥与工具输出带 `archivedCount`/`archived`。无归档
时输出与今天逐字节一致。

**验收**：harness：归档合并/去重/摘要纯逻辑（挨着现有 `AgentMessageSearch`/
`AgentConversationExport` 用例）；E2E：极小预算压出归档 → 独有标记不在活消息 →
`/conversations/search?q=` 命中且带 `archived` → `readConversation` 含原话 →
语义重建后也能搜到。无付费模型调用。

**风险**：每次搜索读归档要缓存并限量；ArchiveGC 截断后"找不到"必须如实；
已删会话的归档不得泄露。

## 三、浏览器 + Agent 融合能力

### 1. 离屏页面工作继承 profile / container（P1 · 账号安全）

**用户场景**：定时工作流、页面监视、数据集采集在后台跑时，应当用**用户当前
档案/容器的登录态**；不能在默认档案里抓（抓不到登录页，甚至用错账号）。

**现状依据**：定时工作流固定 `WKWebsiteDataStore.default()`
（`WorkflowScheduledRunner.swift:4-6,21-23`）；数据集采集同（`DatasetCollector.swift:35-38`）；
Page Watch 的离屏 webview 用默认 `WKWebView(frame:)`（`PageWatchStore.swift:294-299`）；
四类持久模型（`Workflow`/`PageWatch`/`DatasetSpec`/`ScheduledTask`）都没有
`profileID`/`containerID`（各文件一览，grep 0）；而窗口/标签的档案上下文早已存在
（`TabManager.swift:438,1128-1130`、`ProfileStore.swift:91-103`）。

**设计契约**：四个模型增 optional `profileID`（数据集/监视再带 `containerID`），
创建/记录/排程时从创建窗口捕获，nil = 维持 Default；离屏 webview 按
`ProfileStore/ContainerStore` 的 data store 构造；档案被删 → 回落 Default 并在
行上/作业详情明示（不静默）；桥 payload 带档案名。

**验收**：新 E2E：夹具按档案种一个可区分 cookie；窗口切到 Work 档案 → 建监视/
工作流/数据集 → 跑离屏 → 夹具收到 Work cookie；Default 档案跑同一任务不带该
cookie（无跨档案泄漏）。harness：运行上下文解析优先级（存储档案 > 目标窗口 >
Default）。

**风险**：跑错档案 = 账号错配——UI/作业详情必须显式标档案；旧 nil 行保持现状；
档案删除的回落要有提示。

## 四、浏览器替人干活的能力

### 1. 数据集快照差异（P2）

**用户场景**：每天采集同一份榜单/价格表，回执要直接说"新增 3、下架 1"，而不是
只有一个总行数。

**现状依据**：定时数据集采集已经写**带时间戳的多份快照**
（`AgentScheduler.swift:1144-1166`、`DatasetCollector.swift:107-127`），但回执/
`lastResult` 只报行数（`:122-126`）；`DatasetSpecStore` 只存 spec 不存快照元数据；
`Features/Datasets` 无 diff 逻辑（grep 0）；`DatasetSpec` 已有 `dedupeKey` 与去重
助手（`DatasetSpec.swift:28-37`）可做身份。

**设计契约**：每次命名 spec 采集后持久化"上次快照路径/行数/时间 + 有界键集"
（dedupeKey，无则整行哈希）；与上次比较，回执/任务 `lastResult`/通知/数据集行
显示 `+N added / -M removed`；首跑显示"无基线"；桥 `/dataset/diff?name=`；
键集有上限（如 5000 行）。

**验收**：harness **5296/0**（身份=dedupe 列/整行、去重保序、键集截断、重排不算
差异、无基线/截断摘要）；E2E `dataset-diff-e2e.py` **11/11**：桥保存命名规格 →
首次采集 `baseline` → 夹具增删各一行 → 二次 `+1/-1` → `GET /dataset/diff` 一致
（rows/keys）→ 规格列表/删除。定时任务路径复用同一 `collectNamedDataset`
（lastResult/通知带 diff）。

**风险**：dedupeKey 变化 → 退整行身份并文档化；重排不得产生假差异；大表截断。

## 五、VideoPro（专业 AI 视频编辑器）

> 现状盘点（审计）：40 个 Swift 文件、15,306 行、**45 个命令动作**（
> `VideoProCommands.swift:32-351`，能力清单 `:381-484`；漂移测试
> `tests/video-pro-actions.py` 45/45/45）；时间线/多轨/关键帧/调色/LUT/标题/转场/
> 音频（响度/ducking）/字幕（转写/翻译/烧录）/代理/导出队列/预设/标记齐备。
> **AI 现状只到"转写与翻译"**：没有镜头理解、剪辑决策、跟踪、生成。

### 1. 文本驱动的智能剪辑 / Smart Cut（P1 · 旗舰）

**用户场景**：一镜到底的口播/访谈/录屏，删掉停顿、口误和长静音；10 分钟素材
一键压到 6 分钟，粗剪从半小时变 10 秒，之后再做精剪。

**现状依据**：转写产出带时间段的片段（`VideoTranscriber.swift:135-167`，
`TranscriptionSegment(start:end:text:)`）；字幕落轨的时间换算已有
（`SubtitleTiming.offset`：片段起点 + 源内入点 ÷ 速度，`SubtitleTiming.swift:7-29`）；
精剪原语齐备（`TimelineCore.rippleDelete/rippleTrim/splitClip`，
`TimelineCore.swift:958-1038,1098-1139`）。**缺口**：全仓无 `silence` /
`smart cut` / 文本剪辑实现。

**设计契约**
- 纯逻辑 `SmartCutCore`（Foundation-only）：输入 `[TranscriptionSegment]` +
  可选静音区间（波形分析），输出 `[Range]` keep 区间。
  参数：`leadIn`（默认 0.12s）、`leadOut`（0.12s）、`minKeep`（0.4s）、
  `minSilence`（0.35s）、`mergeGap`（0.25s）。
- 命令 `smartcut`（`VideoProCommands` 顶层动作）：`apply|preview`；
  `preview` 返回将被删除的区间清单与预计节省时长（不动物料）。
- 应用：对**视频轨 + 关联音频**在每个 keep 区间边界 split，删除 gap，
  ripple 收拢；整次操作一个 undo 步；保留标记/字幕的时间重映射。
- UI：检查器"智能剪辑"卡片（滑杆 + 删除段列表 + 预演条 + Apply）。
- 工具/桥：`editVideoPro` 描述加 `smartcut`；桥 `/video/edit` 同步；能力页
  自动跟上；`tests/video-pro-actions.py` 三处漂移兜底。

**实现拆解**：新文件 `SmartCutCore.swift`（核心 + 时间映射）、
`VideoEditorStore.smartCut(...)`（应用与 undo）、`VideoProCommands` 分支、
`MultiTrackEditorView` 卡片、tests 入册（`tests/run.sh` SOURCES + `main.swift`
表驱动用例）。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | keep/gap 数学：留白、最短段、最短静音、mergeGap、source-in/speed、空输入、单段、全静音 |
| E2E | ffmpeg 生成"说话-静音-说话-静音"夹具 → smartcut → 导出时长/切点（±1 帧）；undo 恢复像素级工程 JSON |
| agent-eval | 新用例或并入 E56–E59：模型调 `smartcut` → `frame` 复核首帧 |
| 回归 | 190 的 VideoPro 块（字幕/关键帧/精剪）不回归 |

**风险与回退**：阈值因素材而异——默认保守 + 全部可参数化；`preview` 先看不改；
不做自动删词（文本级编辑下一版），避免误删整句。**依赖**：转写需语言包（已有
TCC/包检查路径）；无转写时回退"仅静音检测"或明确报错。

### 2. AI 自动重构 / Auto-reframe（P2 · 竖屏交付）

**用户场景**：横屏素材一键出 9:16 竖屏，主体（人/产品）始终在画面内，不用手打
关键帧。

**现状依据**：Vision 前景蒙版只在 ImagePro 用（`ImageAICore.subjectMask`，
`ImageAICore.swift:13-61`）；VideoPro 关键帧模型与渲染链路齐备
（`TimelineCore.swift:186-277`、`VideoEditorStore.keyframedTransform`
`VideoEditorStore.swift:2442-2462`）；**缺口**：无视频主体跟踪/自动重构（全仓无
`autoreframe`/tracking；v0.8.89/0.8.90/0.8.91 连续顺延）。

**设计契约**：`AutoReframeCore`（纯逻辑）：帧框 → 目标画布归一化 → 平滑
（滑动窗口 + 最小位移阈值 + 速度限制）→ 关键帧序列（positionX/Y/scale）。
命令 `autoreframe`：`clip`、`canvas`（16:9/9:16/1:1）、`smoothing`、`strength`；
无主体：不写关键帧 + `Error: No subject found`。
UI：检查器按钮 + 预览（前 3 秒）；可 undo。

**实现拆解**：帧采样（`AVAssetImageGenerator`，复用 `VideoThumbnailCache` 的
节奏，最多 60 帧/分钟）→ Vision（`VNGenerateForegroundInstanceMaskRequest`）→
`AutoReframeCore` → `VideoEditorStore` 写关键帧。

**验收**：harness 映射/平滑/钳制/无主体；E2E 合成"移动主体"视频导出竖屏，抽
3 帧断言主体 bbox 在安全区；`/videopro/diag` 记录采样数与耗时（60s 素材 ≤ 8s）。

**风险**：Vision 偶发丢帧——沿用上一帧框 + 平滑；无主体不写；这是"构图建议"，
不覆盖用户手打关键帧（已有则要求确认）。

## 六、ImagePro（专业 AI 图片编辑器）

> 现状盘点（审计）：53 个 Swift 文件、17,566 行、**57 个命令动作**；图层/24 混合
> 模式/蒙版/组/样式、选区/蒙版精修、画笔/修饰/液化、形状/文字、裁剪/透视/自由
> 变换、调色（曲线/HSL/分离色调/渐变映射）、滤镜/LUT、PSD 导入（8/16-bit）、
> 16-bit P3、`.desimage`、撤销/重做（像素预算）、批处理、动作录制回放。
> **AI 现状**：Vision 主体/人脸/文档增强 + Core Image 放大——**没有生成式模型**。

### 1. AI 抠图 / 蒙版工作台（P1 · 旗舰）

**用户场景**：商品图/人像批量去背景出透明 PNG；主体选区一键变图层蒙版继续修。

**现状依据**：内核已存在（`ImageAICore.subjectMask/cutout` `ImageAICore.swift:13-95`；
命令 `cutout` `ImageEditorCommands.swift:308-330`；UI Remove Background
`ImageEditorView.swift:267-278`），但都是**单张、手工**：没有"主体 → 图层蒙版"
一步命令（`addMask` 只在图层面板 UI `ImageEditorLayersPanel.swift:423-438`）；
批量回放明确跳过 cutout/portrait/等（`ImageActionReplay.swift:203-208`）；
`autoEnhance` 只有文件工具、编辑器无入口（`capabilityActions`
`ImageEditorCommands.swift:1794-1805` 无 `autoenhance`）；调整预设库有两套
（编辑器写 `ImageAdjustPresetStore`，批量读 `ImageEditPresetStore`，后者无生产
写入方 `BrowserToolProvider+Jobs.swift:389-395`）。

**设计契约**
- 命令 `mask`：`source=selection|subject|color|luminance`、`target=layerMask|newLayer`、
  `feather/refine`；复用 `applyRefinedLayerMask/addRefinedLayer`
  （`ImageEditorDocument.swift:902-935`）。
- 批量：`batchEditImages` 增加 `cutout`（透明 PNG + manifest + 可选联系表），
  走 `ImageBatchJobStore`（后台、取消、逐文件失败计数）；AI 动作不再静默跳过。
- 编辑器动作 `enhance op=auto` + 工具栏/能力页入口；统一预设库（批量读编辑器那套）。
- 三语、`editImage` 描述与桥同步（能力清单手工维护，漏加会被评估集抓）。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | mask 合成边界（选区/蒙版/羽化）；预设库合并后序列化 |
| E2E | `select subject → mask layerMask`：主体内 alpha=255 / 外 0；`lookImage mask` bbox 对齐；批量 N 张 → N 个透明 PNG + manifest；预设路径可用 |
| 回归 | 150/300MP 大图、抠图单张、动作回放不回归 |

**风险**：Vision 无主体 → `Error:` 不写蒙版；批量单文件失败不影响其他；
16-bit 源在 mask 路径的位深按现有 8-bit 工作副本（已在审计中标注，UI 明示）。

### 2. 大图安全收口（P2 · 可靠性）

**用户场景**：打开/放大/改画布不会把内存打爆；超过阈值给明确确认/拒绝而不是
卡死或 OOM。

**现状依据**：`LargeImageGuard` 只覆盖打开/放置/新建三条交互路径；
`resize`/`canvassize`/`enhance upscale` 与批量加载**绕过护栏**
（`ImageEditorCommands.swift:382-406,820-860`、`ImageBatchEditStore.swift:65-68`、
`ImageActionReplay.swift:373-390`）；200MP 实测 RSS 8.7GB
（`LargeImagePolicy.swift:15-21`）；分块渲染原型已结论"不集成"
（`docs/ROADMAP-0.8.91-PLAN.md:491-509`）。

**设计契约**：所有改分辨率的入口统一走 `LargeImageGuard`（同一 confirm/reject
sheet 与桥 `/image/large/pending|answer`）；`upscale` 超过阈值时降采样+分块放大
（只在超阈值启用 `tools/tile-spike.swift` 的 `TiledCanvas`）；批量/回放加载前
按文件头预检，超限跳过并记 manifest。

**验收**：harness 覆盖"入口 × 阈值"矩阵；E2E 300MP 的 resize/upscale 被拒或
降采样；200MP RSS 记录进 `/image/state`；现有 largeimage/history/batch 用例不回归。

## 七、办公能力（表格 / PPT / 文档 / Markdown / PDF / 白板）

> 现状盘点（审计）：PDF 最强（批注、AcroForm **文本**字段、页面旋转/删除/移动/
> 抽取、检索、大纲、另存）；白板真编辑 + PNG/PDF/HTML/.board/Markdown 导出；
> docx 可读可新建（textutil）但不能改；JSON 查看器可格式化/保存（带 .bak）。
> **真 bug**：表格保存会写坏 .xlsx；**真缺口**：PPTX 无写出器、Markdown 无编辑器、
> 白板 HTML 导出丢 flow/mindmap。

### 1. 表格写出不丢数据（P0 · 数据完整性）

**用户场景**：在 Desire 里直接改 .xlsx 单元格并保存；改错能回滚；不会因为"保存"
把工作簿变成 CSV 文本。

**现状依据**：`SpreadsheetViewerView.save()` 无分支地调用
`SpreadsheetBuffer.csvText` 写回原文件（`SpreadsheetViewerView.swift:117-134`）：
`.xlsx` 变 CSV 字节（损坏，只有 .bak 可救），`.tsv` 变逗号；切工作表 `load()`
重置唯一 buffer（`:337-349`、`:83-113`）；`exportXLSX` 只写当前表值级
（`:137-149`、`SpreadsheetXLSXWriter.swift:8-137`）；Agent `editDocument` 拒绝
.xlsx（`BrowserToolProvider+DOMTools.swift:4374-4378`）。

**设计契约**
- `save()` 按源格式：csv→逗号、tsv→制表符、xlsx→工作簿写出器；永不把 CSV 写进
  .xlsx；保留 .bak 与原子写。
- 多 sheet 写出器：`workbook.xml` + `sheetN.xml`；**未编辑的 sheet/zip 部件原样
  保留**（公式/样式不丢），编辑过的表按值写出并在状态栏明示"值级保存"。
- 多 sheet buffer 缓存，切表不丢编辑；`exportXLSX` 写全部 sheet。
- Agent `editDocument` 支持 .xlsx（同一写出器，值级；TSV 按制表符）。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 多表写→读回两表；TSV 序列化含 tab；未编辑 sheet 部件字节保留 |
| E2E | 改表 1→切表 2→改→保存→重开两处都在；`unzip -t` 通过；`.tsv` 无逗号；`.bak` 存在 |
| 回归 | CSV 编辑/导出、表格查看、Office 批量不回归 |

**风险**：xlsx 对象模型只做"值 + 保留未编辑部件"，不解析公式/样式；编辑表的
公式/样式会丢（UI 明示 + .bak 兜底）。**迁移**：无。

### 2. 演示文稿工作台：从"能读"到"能写能编"（P1 · 旗舰）

**用户场景**：让 Agent 把一份调研/周报直接做成可编辑的 10 页 .pptx；在应用里
改标题/要点/备注再导出；把白板一键变成演示稿。

**现状依据**：`PresentationReader`/`PresentationReaderCore` 能读标题/要点/备注并
转 md/html/docx/rtf/pdf；`PresentationViewerView` 只读；`DocumentConvert.formats`
不含 pptx，`convertPresentation` 只把 pptx 当**源**
（`DocumentConvert.swift:22,56-99`）。全仓无 pptx 写出器（zip 打包模式可复用
`SpreadsheetXLSXWriter`/`EbookEPUBExporter`）。

**设计契约**
- 纯逻辑 `PresentationWriter`（**最小可用子集**：幻灯片顺序/标题/多级要点/备注/
  图片页；表格页与主题色后续；Foundation-only 核心进 harness）；打包用临时目录 +
  `/usr/bin/zip`。
- 编辑器：幻灯片列表 + 标题/要点/备注编辑 + 新增/删除/排序 + 导出 .pptx；
  用自家 `PresentationReader` 回读互验。
- Agent 工具 `exportPresentation`（Markdown outline / slide spec → pptx）+
  查看器"导出 PPTX…"；白板"导出 PPTX"：note/table → 文本/表格页，
  chart/mermaid/flow/mindmap/image → 逐块 PNG 页（`BoardRenderService`）。
- 顺手修 `WhiteboardHTMLExport` 的 flow/mindmap 分支（同一导出面）。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | writer → `PresentationReader` 回读：页数/顺序/标题/要点层级/备注逐项相等（中文/空备注/20+ 页） |
| E2E | Agent 生成 5 页 → 回读 → 打开查看器；白板混合板导出 pptx 回读页序；`unzip` 内含 `ppt/presentation.xml`、`slideN.xml`、notes |
| 手工 | PowerPoint/LibreOffice 打开（发版前一次） |

**风险**：OOXML 子集不承诺主题/动画/复杂版式（工具描述明示）；同名不覆盖；
写失败保留临时目录并报路径。

### 3. Markdown 工作台（P2）

**用户场景**：浏览器里直接新建/编辑 .md（笔记/README/发布稿），实时预览表格与
图片，导出 PDF/docx。

**现状依据**：`.md/.markdown` 路由到电子书阅读器（`BrowsingActions.swift:198-201`），
只读；两个渲染器各缺一块——`MarkdownHTMLCore` 有图片无表格，
`MarkdownRendererView` 有表格无图片；无编辑器类型（全仓无
`MarkdownEditor`/`MarkdownPreview`）。

**设计契约**：独立 `.md` 文档视图（源码编辑 + 实时预览 + 撤销 + 保存/.bak）——
**独立编辑器先行**；渲染器统一（表格与图片都支持、电子书阅读器同引擎）留后续。
`convertDocument` 支持 md 源与 `md ↔ docx`（docx→md 用 Rust extractor，md→docx
用 `DocumentText`）；Agent `writeFile/editFile` 可写 md。

**验收**：harness 表格/图片渲染与转义；E2E 打开含表格+图片的 .md → 编辑 → 保存 →
重开断言；转 docx 回读标题/表格；电子书 md 阅读与聊天气泡表格不回归；10k 行
输入主线程探针无卡顿。

## 候补池（已核实，未排期）

以下条目来自本轮四路审计，证据充分但未进 0.9.3 的 11 项；下一版按容量取用：

| 主题 | 候补 | 一句话依据 |
|---|---|---|
| ① | 地址栏候补下拉 | `Toolbar` 已有 `AddressSuggestionsModel` 与键盘选择，但列表视图没挂上去（`Toolbar.swift:506-543`；AGENTS 同条） |
| ① | Site Data 跨档案/容器/网页应用 | `SiteDataManager` 已支持任意 store（`SiteDataManager.swift:16-57`），设置页写死 Default（`PrivacySettingsSection.swift:365-367`） |
| ① | 分屏配对跨重启 | `splitPartnerID` 只在运行时（`TabManager.swift:373-375`），`SavedTab` 无字段 |
| ② | 语义索引补 reading list / eBook 高亮 | `SemanticSource` 只有 5 源（`SemanticIndexCore.swift:17-22`），阅读列表/电子书零命中 |
| ② | 会话回收站（30 天） | 删除即刻删活档与归档（`ConversationStore.swift:152-166`），UI 明说不可撤销 |
| ③ | 就地改写选区（AI 改文案） | 选区只有解释/翻译/词典（`SelectionAssistMode.swift:5-8`），无 Range 句柄/apply/undo |
| ③ | DPP 适配器更新检查 | 适配器记录 `sourceURL`（`DPPAdapter.swift:28-39`），设置页只有 Verify，无 check-update |
| ④ | crew 账本 + 中断续跑 | crew 是内存单例、非 Codable（`AgentCrewStore.swift:17-60`），重启即丢；workers 只读，续跑风险可控 |
| ④ | 作业面板搜索/批量/暂停 | 日志跟随已做，仍无文本搜索/批量取消/命令暂停（`JobsPanel.swift`） |
| ④ | mission 模式 | 无 Mission/游标概念；产品语义与副作用去重大，明确**不进** 0.9.3 |

## 八、贯穿（可靠性与质量）

- **发版日墙钟 ≤10 分钟**（第三次承接）：190 当前 **11:52**（v0.9.2 基线）；本轮
  只做"条件等待"改造并**独立双跑**，目标 ≤10 分钟、191/191 两次；改动逐点登记
  `tests/targeted.json`。
- **可发现性**：新命令/工具全部进能力页、`editVideoPro`/`editImage` 描述、桥端点
  描述；`tests/*-actions.py` 漂移检查与评估登记随实现更新。
- **三语**：新 UI 文案 en/zh-Hans/zh-Hant 齐全（`check-localization-coverage.py`）。
- **无障碍**：新按钮/滑杆/列表的 AX 标签与键盘路径；幻灯片列表、批量抠图、
  智能剪辑卡片各做一次 AX 走查。
- **性能预算**：Smart Cut 10 分钟素材 ≤2s（不含转写）；Auto-reframe 60s 素材
  采样 ≤8s；PPTX 20 页写出 ≤2s；批量抠图单张 ≤1.5s；大图 guard 判定 O(1)。
- **文档**：AGENTS 增补本轮约束（Smart Cut 的留白语义、PPTX 子集边界、xlsx
  值级保存的明示、Markdown 统一渲染器）；`docs/OFFICE-SUPPORT.md` 校正
  `editSpreadsheet` 旧名与 xlsx 编辑边界。

## 统一验证矩阵

| 主题项 | harness | 定向 E2E | agent-eval | 性能/回归 |
|---|---|---|---|---|
| ⑤-1 Smart Cut | SmartCutCore 表驱动 | 说话/静音夹具 + undo | 新动作调用 + `frame` 复核 | 10min ≤2s；VideoPro 块 |
| ⑤-2 Auto-reframe | 框→关键帧/平滑 | 移动主体竖屏抽帧 | 可选 | 采样 ≤8s/60s |
| ⑥-1 抠图工作台 | mask 合成 | subject→mask、批量 N 张 | `editImage` 能力清单 | 单张 ≤1.5s；大图不回归 |
| ⑥-2 大图收口 | 入口×阈值矩阵 | 300MP resize/upscale | — | 200MP RSS |
| ⑦-1 表格写出 | 多 sheet/TSV/部件保留 | 改两表→保存→重开 | `editDocument` xlsx | CSV/批量回归 |
| ⑦-2 PPTX | writer↔reader 回读 | Agent 生成→回读；白板导出 | `exportPresentation` | 20 页 ≤2s；手工打开 |
| ⑦-3 Markdown | 表格/图片渲染 | 编辑/保存/转 docx | 写 md | 10k 行输入 |
| ①-1 下载队列持久化 | 历史编解码 | 退出/重启 + 队列闸门 | — | download-resume |
| ②-1 归档检索 | 合并/去重 | 压缩→搜索/读取/语义 | 工具路径 | 无归档逐字节一致 |
| ③-1 离屏 profile | 解析优先级 | 档案 cookie 三入口 | — | 无跨档案泄漏 |
| ④-1 数据集差异 | DatasetDiff | 两次采集 + 定时回执 | — | 重排不误报 |

## 批次与依赖（草案）

1. **批 A（P0/旗舰先行）**：⑦-1 表格写出 → ⑤-1 Smart Cut。理由：数据完整性
   优先；Smart Cut 依赖转写，链路独立。
2. **批 B（办公写出）**：⑦-2 PPTX 写出/编辑 → 白板导出 PPTX（复用 writer）。
   依赖 ⑦-1 的 zip 打包经验，但代码不耦合。
3. **批 C（图片 AI）**：⑥-1 抠图/蒙版工作台 → ⑥-2 大图收口。
4. **批 D（旧主题 + 竖屏）**：①-1 下载队列跨重启、②-1 归档检索、
   ③-1 离屏 profile 继承、④-1 数据集差异、⑤-2 Auto-reframe（可裁剪）。
5. **批 E（文档面）**：⑦-3 Markdown 工作台（可裁剪）。
6. **贯穿**：墙钟独立双跑（不与其他批混）。
7. **收口**：CHANGELOG、What's New 0.9.3、本地化、AGENTS、全量闸门 + 发版。

每批独立提交、独立构建；每项落地即在 `tests/targeted.json` 登记定向检查。

## 发版闸门（沿用 + 三条可选轨道）

- harness 全绿；190 全量 191/191（墙钟达标）；agent-eval 全绿；Release clean
  零警告；perf-probe Release 7/7；release 冒烟；本地化三语；What's New
  `--require 0.9.3`；每项独立提交。
- **DPP**：规划稿里有"本版 DPP 变更或明确无"的结论。
- **Website**：发版日清单逐项过（版本/下载/SHASUMS/FAQ 同步/sitemap/What's New）。
- **desire-tools**：Rust 改动过 `cargo fmt --check` + `clippy -D warnings` +
  对应 crate 测试；推送后扫 `gh run list` 确认 CI 绿。
