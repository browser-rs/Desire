# v0.9.27 规划稿（2026-12-15）—— 串得起来 · 找得回来 · 签得可信

> **状态**：**已发版（2026-12-16，tag `v0.9.27` → `28243a52`，构建 668；本地双架构构建上传，
> 无云端 run）**。**基线**：v0.9.26 已发版（tag `v0.9.26` → `e28354a0`，构建 667，云端
> run `49508815278` 四作业全绿）。`release/v0.9.27` 已合回 main。
> **分支**：`feat/v0.9.27`（从 main 切出，开发期只提交不推送；已合入 v0.9.26 release 冻结）。
> 版本号规则：0.9 段 patch 递增（下一版 `0.9.27`）。
> **主题**：① 阅读器自定义配色；② 会话归档浏览与恢复；③ **工作流 2.2：跨标签页 + 页面变量
> （旗舰）**；④ Webhook HMAC 签名校验；⑤ 透明画布 + ProRes 4444（Alpha）导出；⑥ PSD 16-bit
> 导出往返；⑦ PPTX 批注读取与写入；⑫ Rust Visio `.vsdx` 文本提取。贯穿 ⑧ 可靠性/测试/文档收口；
> ⑨ 工具索引/桥描述/三语/AX。
> 可选轨：⑩ DPP 盘点（本版无核心变更，登记 Studio 动作试跑候补）；⑪ Website 发版日清单；
> ⑫ Rust `.vsdx`（Visio 绘图文本提取）。
> **本版旗舰（P0）**：工作流 2.2——工作流第一次能串页：打开新标签、切回原页/句柄页、关闭页；
> 从页面提取文本/输入值/属性/标题/URL 存进页面变量，并在导航 URL、输入值、断言期望里用
> `{{name}}` 插值。可嵌套/循环，但变量值绝不进入运行历史或日志。
> **核实先于规划**：对候补池逐条在当前 `feat/v0.9.27` 基线重新 grep（类型名/API/字符串三写），
> 并复核 7 项「看起来缺、实际已存在」的边界（§0.3），行号以当前基线为准。
> **不做**：视频去隔行（SDK 无公开 CI deinterlace）、视频防抖（spike 未过）、嵌套序列/10-bit HDR；
> PatchMatch 内容识别填充、PDF 内容流级涂黑、PDF 图像/版面级对比、DOCX 域代码/文本框编辑、
> XLSX 公式引擎、表格 50k+ 流式只读；白板自由画布、扩展商店/真 Service Worker、剪贴板触发、
> 应用内评估运行器；DPP Studio 动作试跑（有副作用，需先设计审批）。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（2026-12-15 基线取证） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 很高。阅读模式有字号/行距/字体族/版心/对齐与站点覆盖（`ReaderSettings.swift:5-13`、`ReaderTypographyCore.swift`）；主题只有 auto/light/sepia/dark 四档写死，无自定义配色（`ReaderView.swift:601-623` 的 `themeCSS`）；朗读语速/声音已有（`ReaderSpeechSettings.swift:5-37`、`ReaderSpeechSettingsView.swift`） | ①-1 阅读器自定义配色（背景/正文/强调色 + 对比度提示 + 站点覆盖） | 纯文本缩放、下载限速、朗读逐句高亮 |
| ② Agent 基础 | 很高。消息压缩会把裁出的轮次写进伴生归档 `conversation-<id>.archive.json`（`AgentSessionStore.swift:944-959`）；归档只在会话查找里显示前 20 条命中（`AgentPanel.swift:1318-1344`）并被 `recallConversation`/导出合并，**没有归档列表页/恢复动作**（`archivedMessages()` 只读，`AgentSessionStore.swift:1237-1241`） | ②-1 会话归档浏览与恢复（列表/搜索/统计/恢复到会话，恢复前留 `.bak`） | 应用内评估运行器、归档时间范围筛选 |
| ③ 浏览器 + Agent 融合 | 高。工作流 2.1 有 if/else/repeat、断言与历史，FlowState 可驱动普通步骤（`WorkflowFlowCore.swift:39-91`）；但 Step.Kind 只有 navigate/click/input/select/key/waitFor/assert + 5 个控制流标记（`Workflow.swift:43-51`），Player 只拿**一个 webView** 跑（`WorkflowPlayer.swift:41-153`），没有打开/切换标签、没有页面变量或插值 | **③-1 工作流 2.2：跨标签 + 页面变量（旗舰）** | 变量表达式/函数、循环 until、跨窗口工作流 |
| ④ 浏览器替人干活 | 很高。触发器支持 folder/deeplink/feed/webhook + 排除词 + AND 条件（`AgentScheduler.swift:84-110`）；Webhook 本机监听有 token、条件评估、节流（`WebhookTriggerCore.swift:6-70`、`WebhookTriggerServer.swift:171-210`），但**不验签**（无 HMAC/签名 header；body 到手已解码成 String，原始字节丢失） | ④-1 Webhook HMAC 签名校验（`X-Desire-Signature-256` + 密钥管理/轮换 + 401） | 时间戳防重放、多密钥轮换窗口、通知动作自定义 |
| ⑤ VideoPro | 很高。导出预设只支持 h264/hevc/prores422/audio（`VideoExportPreset.swift:6-25,42-50`）；导出引擎走 AVAssetReader/Writer 32BGRA（`VideoExportEngine.swift:87,133,141,323-326`）；画布背景 `background` 只认 `#RRGGBB`（`TimelineCore.swift:860-867`），透明合成路径缺（`GradedVideoCompositor` 的 `GradedBackground` 无 alpha，`VideoEditorStore.swift:2128-2141`） | ⑤-1 透明画布 + ProRes 4444（Alpha）导出（先 spike 验 alpha 链路） | 去隔行、防抖重做、ProRes 4444 XQ/10-bit |
| ⑥ ImagePro | 很高。PSD 导入解析支持 8/16 位（`PSDLayerParser.swift:6,51`），但导出写死 8-bit（`PSDWriter.swift:3-11,105`、`PSDWriterCore.swift:96,112` 的 `depth: 8`），16 位文档导出会降级并提示 `downgradedTo8Bit` | ⑥-1 PSD 16-bit 导出往返（16 位文档写 16-bit PSD，8 位路径不变） | 内容识别填充升级（PatchMatch）、PSD 16-bit 智能对象完整写回 |
| ⑦ 办公能力 | 高。PPTX 文本/表格/图片/结构/裁剪/隐藏页/顺序都在，读取只取标题/要点/备注/图片（`PresentationReader.swift:17-68`、`PresentationReaderCore.swift:6-21`）；`PptxTextPatcher` 可整文件重打包（`:95-181`），但 **PPTX 批注（legacy `p:cmLst`）没有读写** | ⑦-1 PPTX 批注读取与写入（查看/新增/删除 + 作者 + `.bak`） | PDF 图像级对比、PDF 内容流涂黑、DOCX 域/文本框、XLSX 公式引擎 |
| ⑫ desire-tools（Rust） | 高。extract 支持 odt/odp/odg/epub/xps/oxps/pptx/docx/xlsx/邮件/字幕等（`crates/ext/extract/src/lib.rs` dispatch；xps 在 `:673-756`）；**没有 Visio `.vsdx`**（grep `vsdx|visio` 0 命中） | ⑫-1 `.vsdx`/`.vsdm` 文本提取（按页抽 `<Text>`，跳过 media/solution） | 更多 OOXML 格式、PDF 结构提取 |

### 0.2 范围守卫

- **必做**：③-1（旗舰，P0）；②-1、④-1、⑦-1、⑤-1（P1 主线）。
- **应做**：①-1、⑥-1、⑫-1（P2）；⑧⑨ 收口（本地化/文档/静态闸门/评估 E96）。
- **可裁剪（按此顺序）**：①-1（仅配色 UI 不做站点覆盖 → 再整项后移）→ ⑥-1（只保 8-bit 导出并记录）→
  ⑤-1（若 alpha spike 失败则整项裁剪，记录证据）→ ⑫-1（本版无 Rust 变更并说明）→ ⑦-1 的“新增”
  （只读批注先落地）。
- **不做**：见状态头「不做」；任何需要系统授权弹窗/人工守屏的检查不进自动路径；不重开 App Sandbox；
  不为单版改动跑 190 全量（按需 `--only`）；不在每次 push 触发全量 CI（沿用 2026-12-15 流程：
  release 分支 + preflight 快速失败 + 警告不阻塞）。
- **容量原则**：先合旗舰③-1；任何 3 天内未闭环的应做项移入候补池；每项独立 commit。

### 0.3 已剔除的「看起来缺、实际已存在」（2026-12-15 复核）

1. **阅读字号/行距/字体/版心/对齐与站点覆盖**——v0.9.26 ①-1 已做（`ReaderSettings.swift:5-13`、
   `ReaderTypographyCore.swift`、`GET/POST /reader/settings`）；本版只补**自定义配色**，不重复做排版。
2. **朗读语速/声音**——已有 `ReaderSpeechSettings`（`ReaderSpeechSettings.swift:5-37`）与
   `ReaderSpeechSettingsView`；不列入本版。
3. **书签标签编辑/导入导出**——`Bookmark.tags` + `BookmarkStore.setTags/addTags/removeTags`
   （`Bookmark.swift:12`、`BookmarkStore.swift:239-256`）与 HTML TAGS 往返已有；不列入本版。
4. **会话归档数据与搜索预览**——归档写入/读取已有（`AgentSessionStore.swift:944-959,1237-1241`、
   `ConversationStore.swift:112-128`、`AgentPanel.swift:1318-1344`）；缺的是**归档列表/恢复**，
   不是归档存储本身；不重写归档存储或 ArchiveGC。
5. **PPTX 文本编辑/图片裁剪/结构**——已有 `PptxTextPatcher.update`（`PptxTextPatcher.swift:95`）、
   `PresentationImageCropper`、`PresentationSlideStructure`；本版只做批注，不动这些路径。
6. **PSD 16-bit 读取**——`PSDLayerParser` 已支持 8/16 位（`PSDLayerParser.swift:6,51`）；只有**写出**
   降级 8-bit；本版只改写出与往返验证，不改导入解析边界。
7. **工作流条件/循环**——v0.9.26 ③-1 的 `WorkflowFlowCore` 已落地（`WorkflowFlowCore.swift`）；
   本版 ③-1 只加“普通步骤类型 + 运行上下文”，不改编译器的配对/嵌套/执行上限语义。

### 0.4 已拍板 / 默认选择（用户未另行指示时按此执行）

- **①-1 配色**：主题增加 `.custom` 一档，默认自定义背景 `#FBF7EE`、正文 `#2B2620`、强调/链接
  `#2F6FEB`；支持 HEX `#RRGGBB`/`#RGB` 归一化与对比度提示（WCAG 对比 < 3:1 显示警告但不拒绝保存）；
  站点覆盖与 0.9.26 排版一致只写差异键；旧偏好缺键安全。
- **②-1 归档恢复**：默认“恢复全部归档”→ 合并到当前会话并把归档移出（先写
  `conversation-<id>.archive.json.bak`），按 id 去重、归档在前按 createdAt 排序；不删除备份文件。
- **③-1 变量/跨标签**：变量语法只支持 `{{name}}`（无表达式/函数）；名字 `[A-Za-z_][A-Za-z0-9_]*`
  ≤32 且不接受 `main`（保留给主标签）；值截断 ≤4000 字符；提取值绝不进运行历史/日志/错误文案；
  跨标签步骤只在手动/桥/工具运行可用，定时/离屏预检直接拒绝；`openTab` 打开后切到新标签，
  标签留在窗口里由用户/`closeTab` 处理。
- **④-1 签名**：header 名 `X-Desire-Signature-256`，值 `sha256=<hex>`，HMAC-SHA256
  key = secret 字符串 UTF-8、消息 = **原始请求体字节**；缺失/错误返回 HTTP 401；无 secret 的旧任务
  行为不变；先不做时间戳重放窗口（仅回环监听，文档写明）。
- **⑤-1 透明/ProRes**：画布背景支持 `"transparent"`（小写哨兵，归一化后保存）；新增预设 codec
  `prores4444`（`.mov`、无码率）；非 prores4444 编码透明画布按黑底合成；先做 alpha spike，
  AVAssetWriter 若丢 alpha 则停止本项并记录证据（不硬塞）。
- **⑥-1 PSD 16-bit**：16 位文档导出 PSD depth=16（通道大端 16-bit，蒙版同深按 8→16 扩展）；
  8 位文档输出与现在逐字节一致；`downgradedTo8Bit` 仅在无法保持 16 位时置真。
- **⑦-1 PPTX 批注**：先支持 legacy OOXML `p:cmLst` + `ppt/commentAuthors.xml`
  （读/增/删/改作者名）；现代 threaded comments 部件原样保留并在读取结果标 unsupported（不写坏）。
- **⑫-1 Visio**：支持 `.vsdx`/`.vsdm`（zip + `visio/pages/pages.xml` 顺序 + `pageN.xml` 的
  `<Text>` 文本；跳过 `visio/media`/`visio/solutions`/`validation.xml`），pageCount 额外字段。
- **流程**：遵循 2026-12-15 新发版流程（独立 `release/v<版本>` 分支、preflight、警告不阻塞），
  只测改过的；本版新增 E96，不默认跑全量 190。

---

## ① 浏览器基础

### ①-1 阅读器自定义配色（P2）

**用户场景**：长文阅读喜欢暖色/护眼底或低亮度配色，但现有四档主题（auto/light/sepia/dark）不能调；
希望自己选背景色、正文色和链接/强调色，并能按站点记住（例如文档站用白底、小说站用暖色）。

**现状依据（PARTIAL）**：
- EXISTS：`ReaderSettings` 四档 `Theme` 与站点覆盖（`ReaderSettings.swift:5-13,49-108`）；
  `ReaderView.wrappedHTML` 的 `themeCSS` 按四档硬编码（`ReaderView.swift:601-623`）；
  `GET/POST /reader/settings` 与 `GET /reader` style 摘要（v0.9.26 ①-1）。
- MISSING：`custom` 主题、背景/正文/强调色字段、HEX 校验/对比度提示、自定义配色 CSS、站点
  覆盖新键与编辑器 UI；grep `customColors`/`customBackground` 0 命中。

**设计契约**：
- 纯逻辑 `ReaderThemeCore`（Foundation-only，进 harness）：
  - `Color` 校验/归一化：`normalizeHex(_:) -> String?`（`#RGB`→`#RRGGBB` 大写，`#RRGGBB` 原样大写）；
  - `Palette { background, text, accent: String }` 默认 `#FBF7EE/#2B2620/#2F6FEB`；
  - `contrastRatio(text:background:) -> Double`（WCAG 2.1 相对亮度）与 `warning(palette)`（<3:1 提示）；
  - `sanitized(palette)`（非法回默认）；`css(theme:palette:) -> String`：
    `.custom` 时生成 `body/color/background/a color/pre,code/blockquote`（其中 pre/code 由
    background+text 按 8% 混色、blockquote 65%）且**其余四档输出与现有 `themeCSS` 逐字节相等**；
  - `values` 扩展 `customPalette`（Optional/默认 palette），站点差异包含 custom 三键。
- `ReaderSettings`：`Theme` 加 `custom`；字段 `customBackground/customText/customAccent`（Optional
  存储，读取缺键回默认）；keys `reader.custom.background|text|accent` 与站点
  `reader.site.<host>.customBackground|...`；`load/save/load(host:)/saveForSite/clearSiteOverride`
  全接（站点仍只写差异）。
- UI：`ReaderView` 主题菜单加 “Custom…” 打开 `ReaderColorsSheet`（三个 ColorPicker + HEX TextField +
  “Reset to defaults” + 对比度警告 + 预览色块；Apply 立即保存）；AX ids
  `reader.colors.sheet/background/text/accent/reset/apply/contrastWarning`；站点 Remember 同步。
- 桥：`GET /reader/settings` 的 global/effective 增 `customColors`（background/text/accent + contrast）；
  `POST /reader/settings` 接受 `customBackground/customText/customAccent`（非法值 error），
  `POST /reader/settings/clear-site` 一并清；`GET /reader` style 摘要加 custom 颜色（仅 custom 主题）。
- 本地化三语/AX；离屏快照 `readercolors`。

**实现拆解**：`ReaderThemeCore.swift`（harness +10）→ `ReaderSettings` 字段/站点键 → `ReaderColorsSheet` +
`ReaderView` 菜单/CSS/更新键 → 桥与文档 → `tests/reader-colors-e2e.py`（12）+ targeted。

**验收矩阵**：
- harness +10：默认四档 CSS 与旧输出逐字节一致；custom CSS 含三色与派生色；HEX 归一化/非法回
  默认；对比度计算与 <3 警告；sanitized；站点差异只写变化键；旧偏好缺新键默认；theme `.custom`
  往返；更新键随 custom 变化；站点 effective 合并。
- E2E `reader-colors` 12：打开长文 → 阅读模式 → 默认主题 CSS 不变；POST 自定义三色 → `/reader`
  style 与页面重载后 computed 样式（`/execute` 读 reader DOM 或 style 摘要）变化；站点 Remember
  只写差异；clear-site 回全局；非法 HEX 被拒且不改偏好；低对比度返回 warning 但可保存；重置默认；
  快照 `readercolors`；回归 `reader-typography` 10/10、`reader-target`。

**风险与回退**：自定义颜色可能低对比不可读——只警告不阻止并保留默认；CSS 注入仍只用枚举/校验
后的 hex，绝不拼任意字符串；站点键缺键安全；回退=隐藏 Custom 菜单并忽略 custom 键（默认四档不变）。

**依赖与顺序**：批 B（与④-1并行）。

---

## ② Agent 基础

### ②-1 会话归档浏览与恢复（P1）

**用户场景**：长时间会话压缩后，早期轮次被挪进伴生归档；目前只能靠查找看到片段或让模型
`recallConversation`，用户想直接浏览“被归档的早期对话”、搜索、统计，并一键恢复到当前会话继续；
误恢复时要有备份。

**现状依据（PARTIAL）**：
- EXISTS：归档文件 key `conversation-<id>.archive.json`（`AgentSessionStore.swift:944-959`）；
  `archivedMessages()` 读盘（`:1237-1241`）；`ConversationStore.archivedMessages(for:)` 带 10s 缓存
  （`ConversationStore.swift:112-128`）；查找面板归档命中只显示前 20 条预览（`AgentPanel.swift:1318-1344`）；
  `ContextCompaction.mergingArchive` 去重、`ArchiveGC.truncateArchive` 封顶；`recallConversation`
  工具可读归档（`BrowserToolProvider+DOMTools.swift:2178`）。
- MISSING：归档列表/搜索 UI、恢复/清理接口、备份语义；无 `AgentArchiveCore`。
**设计契约**：
- 纯逻辑 `AgentArchiveCore`（Foundation-only，进 harness；可用 `AgentMessage`，源文件已在
  `tests/run.sh:36`）：
  - `filter(_ messages:[AgentMessage], query:String) -> [AgentMessage]`（匹配正文/思考/工具名/工具
    参数；空 query 全留；大小写不敏感）；
  - `stats(_ messages:) -> Stats`（total/user/assistant/tool、oldest/newest createdAt）；
  - `preview(_ message: String, maxChars: Int=200)`（清洗换行/截断）；
  - `restorePlan(archived:[AgentMessage], live:[AgentMessage]) -> RestorePlan`：按 id 去重、
    归档在前并按 createdAt 稳定排序合并，返回 `messages/restoredCount/skippedDuplicateIDs`；
  - `maxPreview=200`、`maxBridgeMessages=200`、`isArchiveKey(_:)`/`backupKey` 纯函数校验。
- Store `AgentSessionStore`：
  - `archiveSummary() -> (count: Int, stats: ...)`；`restoreArchivedMessages() -> Result<Int, ArchiveRestoreError>`：
    读归档、`restorePlan`、先 `DiskStore.saveWithBackup(archived, key: archiveKey)` 保留
    `conversation-<id>.archive.json.bak`、写合并后的当前会话（`messages = plan.messages; saveCurrentConversation()`）、
    `DiskStore.remove(key: archiveKey)` 并清缓存；空归档返回失败原因；当前无会话失败；
  - 现有 `archiveDroppedTurns`/`compactedHistoryMarker`/`recallConversation` 路径不改。
- UI `AgentArchiveSheet`（`Features/Agent/AgentArchiveSheet.swift`）：标题/总数/按角色统计、搜索框、
  时间线列表（角色 chip、时间、预览、工具名/推理折叠）、`Copy All`、`Restore to Conversation`
  （确认弹窗说明“会先备份归档文件，恢复后归档移入当前会话”）、空态/错误；入口：AgentPanel 头部
  会话菜单（或 `.toolbar`）`Archived Turns…`（仅在当前会话有归档时可用）；AX ids
  `agent.archive.sheet/search/restore/row.*`；离屏快照 `agentarchive`（夹具样例，不读真实磁盘）。
- 桥：`GET /agent/archive`（当前窗口会话或 `window` 指定；返回 `conversationId/count/stats/messages`
  最近 200 条含截断预览与 `truncated`）、`POST /agent/archive/restore`（执行恢复，返回
  `ok/restoredCount/backupPath`；无归档/无会话 error）、`POST /agent/archive/clear`（先写 `.bak`
  后清空归档，供用户清理，不删备份）。不返回完整敏感内容给日志（预览沿用清洗）。
- 文档：`BRIDGE.md` 新端点、`AGENT-HISTORY.md`。

**实现拆解**：`AgentArchiveCore.swift`（harness +10）→ Store 恢复/清理方法与 DiskStore `.bak` →
`AgentArchiveSheet` + AgentPanel 入口 + 快照 → 桥端点/ep → 本地化/AX → `tests/archive-browser-e2e.py`（14）+
targeted；回归会话导出/查找/压缩。

**验收矩阵**：
- harness +10：filter 命中正文/思考/工具；stats 计数/最老最新；preview 截断/换行；restorePlan
  去重/排序（归档在前、同 id 只留一份、live 顺序不变）；空归档/空 live；ID 集合；backup key 校验；
  isArchiveKey 拒绝非归档；max 截断稳定；时间序稳定。
- E2E `archive-browser` 14：在隔离实例当前会话写入归档（3 条含工具/推理）→ `GET /agent/archive`
  列表/统计/搜索；`POST /restore` 后当前消息含归档且顺序正确、归档文件删除、`.archive.json.bak`
  存在且内容等于原归档、再次 restore 报无归档；重复 id 不翻倍；`POST /clear` 留备份并清空；
  无会话/不存在会话 error；桥预览截断；`agentarchive` 快照；回归 `conversation-*` / `agent-find`。

**风险与回退**：恢复合并可能重复/乱序——纯逻辑去重排序 + 备份；归档/会话落盘异步（DiskStore
防抖）——桥测试等写入落盘或在同 actor 连续操作；大归档——桥列表 cap 200、UI 虚拟化；
回退=隐藏入口与桥端点，保留归档数据格式。

**依赖与顺序**：批 A（可与③-1并行，旗舰优先）。

---

## ③ 浏览器 + Agent 融合（旗舰）

### ③-1 工作流 2.2：跨标签页 + 页面变量（P0 · 旗舰）

**用户场景**：真实流程常跨页：列表页点开一个新标签读订单号，再回到原页把它填进搜索/表单；
或从页面摘一段文字作为后面输入/断言。现在工作流只在录制时的单个 webView 里跑，跨页只能
`navigate` 覆盖当前页，且无法把页面数据带到下一步。希望工作流能**开新标签/切标签/关标签**，
**抽取文本/输入值/属性/标题/URL 为变量**，并在 URL、输入值、断言期望里用 `{{变量}}`。

**现状依据（MISSING）**：
- EXISTS：Step 模型（`Workflow.swift:25-56`）与 `Kind`（`:43-51`，7 种页面步骤 + 5 种控制流）；
  `WorkflowFlowCore` 状态机/执行上限 500/失败即停（`WorkflowFlowCore.swift:9,39-91`）；`WorkflowPlayer.run`
  单 webView 驱动（`WorkflowPlayer.swift:41-153`）；`perform`/`script` 只处理单 webView（`:153-365`）；
  编辑器/校验/桥 `workflow/edit`（v0.9.26 加 `replace` 与流校验）；工具/桥/历史（v0.9.25/26）；
  定时/离屏预检拒绝敏感步（`WorkflowScheduledRunner.swift`）。
- MISSING：跨标签步骤与 Tab 宿主抽象、页面变量存储/抽取/插值纯逻辑、编辑器字段、桥/工具/快照、
  离屏/定时对跨标签的预检拒绝、评估 E96；grep `WorkflowVars`/`openTab`/`extract` 在 `Features/Workflows`
  0 命中。

**设计契约**：
- **模型（`Workflow.swift`）**：
  - `Step.Kind` 增：`openTab`、`switchTab`、`closeTab`、`extract`（旧数据零迁移）；
  - `Step` 增 Optional 字段（旧文件缺键安全）：`variableName: String? = nil`（extract 目标变量名 /
    openTab 可选标签句柄）、`extractMode: String? = nil`（`text`|`value`|`attribute`|`title`|`url`）、
    `extractAttribute: String? = nil`；
  - `WorkflowLogic.isValid` 新规则：`openTab` 要 http(s) URL 或含合法 `{{name}}` 模板；
    `extract` 要合法 variableName + 合法 mode + 非 title/url 时合法 selector、attribute 模式要非空
    extractAttribute（≤64）；`switchTab` 要非空 value（`main` 或合法句柄名）；`closeTab` 恒真。
- **纯逻辑 `WorkflowVarsCore`**（Foundation-only，进 harness）：
  - `maxVariables=32`、`maxValueLength=4000`、`maxNameLength=32`、`maxUrlLength=8000`；
  - `isValidName(_:)`（`[A-Za-z_][A-Za-z0-9_]*`，≤32，拒绝 `main`）；`isValidTabHandle`；
  - `interpolate(_ template:String, values:[String:String]) -> Result<String, Failure>`：
    替换 `{{name}}`（允许 `{{ name }}` 两侧空白；支持 `\{{` 转义成字面量 `{{`）；未知/非法变量名返回
    `.undefinedVariable(name)`/`.invalidTemplate`；输出封顶 8000；
  - `referencedVariables(in steps:)`（扫描 navigate/openTab 的 url、input/select/key 的 value、
    assert/if 的 assertion.expected；用于编辑器提示/校验但**不因未知变量阻止保存**）；
  - `sanitizeExtractValue(_ raw:String) -> String`（text 模式折叠连续空白；trim；按 4000 截断）；
  - `describe(kind:index:variableName:valueLength:truncated:) -> String`（固定安全摘要，例如
    `extract → token (12 chars)`，绝不包含提取值）。
- **Tab 宿主与回放（`WorkflowPlayer.swift`）**：
  - 新 `@MainActor protocol WorkflowTabHost`：`var currentWebView: WKWebView { get }`、
    `func openTab(url: URL) async -> WKWebView?`、`func activate(_ webView: WKWebView) -> Bool`、
    `func close(_ webView: WKWebView) -> Bool`；`TabManagerWorkflowHost` 适配器在手动/桥/工具路径
    由当前 `TabManager` 构造（新标签选中断；`activate`/`close` 按标签对象定位，不依赖下标快照）；
  - `WorkflowPlayer.run(_:values:in:host:trigger:)` 增可选 `host: WorkflowTabHost? = nil`（旧调用
    默认 nil 保持编译/行为）；`FlowState` 本身不改：extract/openTab/switchTab/closeTab 都作为
    `runStep` 普通步骤经 `perform` 执行；运行上下文持有 `variables:[String:String]` 与
    `tabHandles:[String:WKWebView]`（最多 32）、`mainWebView`（初始 webView）；
  - `openTab`：`url` 先插值，调 `host.openTab`；成功把当前执行 webView 切到新标签并等待加载
    （10s 超时）；`variableName` 存进 `tabHandles`；无 host/失败→步骤失败；新标签留在窗口；
  - `switchTab`：`main` = 初始主 webView，否则查 `tabHandles`；调 `host.activate`；找不到/无 host
    失败；`closeTab`：当前非主标签且 host 可关则关并切回 `mainWebView`；试图关主标签失败；
  - `extract`：用现有 `pageSnapshot`/JS 取目标（text=innerText、value=input value、attribute=指定属性、
    title=document.title、url=location.href）；元素不存在/属性缺失失败；结果经
    `sanitizeExtractValue` 存入变量（超变量数上限失败）；**提取值不进 StepResult.message/历史/日志**；
  - 插值：`perform` 前对 navigate/openTab 的 url、input/select/key 的 value、assert/if 条件的
    `expected` 做 `WorkflowVarsCore.interpolate`；未知变量步骤失败并报变量名（不回显模板值）；
    selectors 不插值（防止把数据拼成选择器）；条件求值也用 interpolate 后的 expected；
  - 失败/循环/执行上限：沿用 FlowState 语义与 500 执行上限；循环中重复 extract 覆盖同名变量；
  - 定时/离屏（`WorkflowScheduledRunner`）：预检遇到跨标签步骤时记录失败运行历史（类似敏感步预检，
    message “scheduled/offscreen runs cannot open or switch tabs”）；`WorkflowPlayer` 在 host nil 时
    遇到跨标签步骤也返回明确失败。
- **编辑/校验/桥/UI**：
  - `WorkflowEditCore`：`inserted` 允许 4 个新 kind；`updated` 支持 `variableName/extractMode/
    extractAttribute`；`replace` 校验新规则；`WorkflowLogic` 校验；
  - `WorkflowStepEditorSheet`：插入菜单加 Open Tab / Switch Tab / Close Tab / Extract；详情区按 kind
    显示字段（openTab URL；switchTab target；extract 变量名/模式/选择器/属性），列表图标/摘要；
  - 桥 `workflow/edit` update/insert/replace 接受新字段；`workflow/list` stepDetails 回显；
    `workflow/run`/`run-offscreen` 结果按执行顺序（跨标签仅在手动 `run` 且带 host 时支持，离屏报错）；
    `runWorkflow`/`listWorkflows` 工具描述与桥 ep 更新；
  - 运行历史：`WorkflowRunRecord` 只存固定 message（`extract → name (N chars)`），不落变量值/插值后 URL。
- **评估/测试**：E96 `workflow-vars`（本地两页夹具：列表页 → openTab 新页 → extract 订单号 →
  switchTab main → input `{{order}}` → assert text-present `{{order}}`，验证结果顺序/最终字段/
  历史不含订单号值）；harness `WorkflowVarsCore` +16；E2E `workflow-vars-e2e.py` 18 项（见验收）；
  回归 `workflow-flow` 17/17、`workflow-assert` 17/17、`workflow-edit` 15/15。

**验收矩阵**：
- harness +16：名字校验/保留 main；模板插值（单/多/空白/转义/未知/超长/非法）；抽取清洗截断；
  引用变量扫描覆盖 url/value/expected；安全摘要不含值；变量上限/值上限常量。
- E2E `workflow-vars` 18：两页本地夹具；`openTab` 真的开新标签；`extract text/value/attribute/title/url`
  各一；`switchTab main` 后输入 `{{var}}` 真写入；导航 URL `{{var}}`；断言 expected `{{var}}`；
  未定义变量步骤失败且不回显值；元素缺失 extract 失败；变量值不进 `GET /workflow/runs`/返回 message；
  `closeTab` 关闭非主标签并回主标签；关主标签失败；循环内 extract 覆盖；`run-offscreen` 对含
  `openTab` 工作流预检拒绝并写失败历史；非法编辑（空变量名/非法 mode/缺 selector/缺属性）被拒；
  桥 stepDetails 回显新字段；编辑器快照（带 extract/openTab 行）；回归 workflow-flow/assert/edit。

**风险与回退**：跨标签生命周期（标签关闭后的 webView 释放、切换下标漂移）——句柄持有 WKWebView
引用并按对象激活/关闭，不缓存下标；弹窗拦截/无 host 给明确失败；变量值可能敏感——绝不落盘/日志/
历史，错误只报变量名；旧工作流无新 kind 行为逐字节保持；回退=隐藏插入与桥新字段、按旧单 webView
路径执行（变量相关步骤报不支持）。

**依赖与顺序**：批 A 第一项（P0）。依赖 v0.9.26 的 FlowCore/FlowState、工作流编辑与历史。

---

## ④ 浏览器替人干活

### ④-1 Webhook HMAC 签名校验（P1）

**用户场景**：本机 webhook 部署/CI 回调只靠 URL token，防止伪造/误触发需要验签；希望为每个
webhook 任务配置签名密钥，发送方对原始 body 计算 HMAC-SHA256 放 `X-Desire-Signature-256`，
缺失/错误直接 401，不进条件/不触发/不占节流。

**现状依据（MISSING/PARTIAL）**：
- EXISTS：`TaskTrigger` 字段 token，Webhook 监听、token 匹配、请求体 16KB 上限、条件评估、
  200/404/405/413/429 语义（`AgentScheduler.swift:84-110`、`WebhookTriggerCore.swift:6-70`、
  `WebhookTriggerServer.swift:171-210`）；`TaskTriggerCenter` 条件与 lastSkipReason（v0.9.26）。
- MISSING：签名密钥字段/生成轮换、HMAC 校验纯逻辑、原始 body 字节透传、401 响应、签名 UI/桥；
  grep `hmac|signature|X-Desire-Signature` in Webhook/AgentScheduler 0 命中；server `receive` 只把
  body 转 String（`WebhookTriggerServer.swift:161-165`）。

**设计契约**：
- 模型：`AgentScheduler.ScheduledTask.TaskTrigger` 增 `var signingSecret: String? = nil`（Optional
  旧任务缺键安全；nil=不验签）。
- 纯逻辑 `WebhookSignatureCore`（Foundation-only + CryptoKit，进 harness）：
  - `headerName = "X-Desire-Signature-256"`、`newSecret() -> String`（32 随机字节→64 小节 hex）、
    `normalizedSecret(_:) -> String?`（32...128 hex）、`secretHint(_:)`（末 4 位）、
    `signature(body: Data, secret: String) -> String`（`"sha256=" + HMAC<SHA256>(body).hex`，
    key=`Data(secret.utf8)`）、`verify(header: String?, body: Data, secret: String) -> Bool`（要求
    `sha256=` + 64 hex，常数时间比较字节；格式错/缺失 false）；
  - `status401` 响应体常量 `{"ok":false,"error":"invalid signature"}`。
- 监听器（`WebhookTriggerServer.swift`）：
  - `receive` 解析 header 字典（content-length/content-type/`x-desire-signature-256`），把
    `rawBody: Data` 与 `body: String` 一起传入 `handle`；
  - `.task(id)` 分支先取任务 trigger：若 `signingSecret` 非空：先验签；失败→HTTP 401（reason
    Unauthorized）、`AgentScheduler.noteSkipReason(taskID: "signature-invalid")`、直接 return，
    **不评估条件、不触发、不改 lastTriggeredAt/节流**；成功后走原条件→context→fire；无 secret
    任务忽略签名 header，行为不变；
  - `respond` 支持 401 (`Unauthorized`)；错误文案固定不回显密钥/签名。
- 桥/工具/UI：
  - `POST /agent/tasks/webhook/signing` `{name, action: enable|disable|rotate|set, secret?}`：enable
    无 secret 则生成；rotate 生成新值；set 校验 `normalizedSecret`；返回 `{ok, signingRequired,
    signingSecret}`（仅在 enable/rotate/set 成功时回显一次新值；disable 回 `signingRequired:false`）；
  - `GET /agent/tasks/triggers` 行增 `signingRequired`/`signingSecretHint`（**不返回完整 secret**）；
    `POST /agent/tasks/create` trigger 接受 `signingSecret`（显式传入需合法）或 `requireSignature:true`
    自动生成；
  - `AgentTaskEditorSheet` Webhook 区加 "Require HMAC signature" 开关与密钥显示/复制/轮换；
    任务卡 Webhook URL 行旁显示 "Signed" 徽标 + 复制签名密钥按钮（本地可见）；AX ids；
  - `ep(...)`/`bridge` 文档更新；不改 `WebhookTriggerCore.match` 的 404/405/413 语义。

**实现拆解**：`WebhookSignatureCore.swift`（harness +12）→ `TaskTrigger` 字段/创建解析/桥 signing
端点 → `WebhookTriggerServer` raw body+验签+401 → UI 表单/卡片 → `tests/webhook-signature-e2e.py`
（15）+ targeted；回归 `webhook-trigger` 14/14、`task-conditions` 15/15。

**验收矩阵**：
- harness +12：新密钥长度/hex；normalizedSecret 合法/非法；HMAC 已知向量（固定 body/secret 的
  `sha256=` 期望值）；verify 正确/大小写/缺前缀/错长度/错 body/缺 header；常数时间 bool；hint 末 4；
  空 secret 不启用；body 原始字节（含非 UTF8 字节验证只按字节）；签名头格式。
- E2E `webhook-signature` 15：启用签名（生成/显式 secret）→ 合法签名触发 200 fired=true；无/
  错签名 401 且不触发/不更新 lastTriggeredAt/不节流（紧接着合法请求仍触发）；非 UTF-8 body
  按原始字节验；条件不匹配+合法签名返回 conditions-unmet；验签失败优先于条件；rotate 后旧签名
  401、新签名通过；disable 后无签名可触发；triggers 仅返回 `signingRequired`/hint 不含完整 secret；
  任务卡/表单快照；非法 secret 被拒；回归 webhook-trigger 14/14、task-conditions 15/15。

**风险与回退**：密钥泄露——桥列表不回显全文，明文只在本机任务存储/UI；签名比较必须常数时间；
旧任务无 secret 零回归；非 UTF8 body 保留原始 Data；回退=隐藏 signing 端点/开关并忽略字段。

**依赖与顺序**：批 B（与①-1并行）。

---

## ⑤ VideoPro

### ⑤-1 透明画布 + ProRes 4444（Alpha）导出（P1）

**用户场景**：导出带透明背景的文字/贴纸/合成片段给剪辑软件叠层；现只有黑/纯色画布和
H.264/HEVC/ProRes422，透明区域无法保留。希望画布可选透明，并新增 ProRes 4444 预设导出带 alpha
的 `.mov`，其余编码继续黑底/不透明。

**现状依据（PARTIAL/MISSING）**：
- EXISTS：`Canvas.background` 只认 `#RRGGBB`，nil=黑（`TimelineCore.swift:817-875`）；
  `GradedBackground` 无 alpha、自定义合成器底色是 opaque 黑（`GradedVideoCompositor.swift:33-38`、
  `VideoEditorStore.swift:2128-2141`）；`VideoExportPreset.Codec` 仅 h264/hevc/prores422/audio
  （`VideoExportPreset.swift:6-15,42-50`）；导出引擎 32BGRA/AVAssetReaderWriter（`VideoExportEngine.swift:87,133,141,323-326`）；
  文字/图片小视频内部已用 ProRes 4444 alpha（`VideoEditorStore.swift:2275-2402`）。
- MISSING：透明背景哨兵/配置、GradedBackground alpha、导出预设 `.prores4444`、透明导出路径验证、
  画布/预设 UI 与桥/工具描述。

**设计契约**：
- **先做 alpha spike**（作为实现第 1 步）：用 AVAssetWriter ProRes 4444 + 32BGRA + 自定义合成器
  导出透明帧，`ffprobe` 看像素格式与抽取帧 alpha；若 AVAssetWriter/合成器无法保留 alpha（全 255）
  则停止本项、记录证据并把本项移入下版候补（其余 ④⑥⑦ 等不受影响）。
- `TimelineCore.Canvas`：`background` 支持 `"transparent"`（大小写不敏感归一化保存为
  `"transparent"`）；`isTransparent`；`backgroundComponents` 对 nil/transparent 仍 nil，新增
  `backgroundIsTransparent`；`clamped()` 接受哨兵不再误归 nil。
- 合成：`GradedBackground` 增 `alpha: Double = 1`（默认 1 保持现有）；`gradedBackgroundFor` /
  `cgBackgroundFor` / 指令 `backgroundColor`：transparent 返回 clear/alpha0，black 保持 alpha1；
  `GradedVideoCompositor` 用带 alpha 的 `CIColor`；只要画布透明就强制走自定义合成器路径
  （即使无调色）以保证 alpha 逐层保留；`VideoEditorStore` preview 同口径。
- 预设：`VideoExportPreset.Codec` 增 `prores4444`（`fileExtension="mov"`、`codecType=.proRes4444`、
  fileType `.mov`、无 AverageBitRate/码率钳 0）；内置预设加 `"ProRes 4444 (Alpha)"`（height 0,
  bitrate 0）；`VideoExportEngine` 对 prores4444 确保输入/输出 32BGRA 与 alpha 不丢；透明画布用
  非 prores4444 编码时按黑底合成（不报错，UI/文档说明）。校验命令 `exportpreset` 接受
  `prores4444`；`video/edit` `canvas {background:"transparent"}` 与 `exportpreset` 描述、工具
  `editVideoPro`/`editTimeline` 描述同步（`video-pro-actions.py` 不新增动作，仅参数）。
- UI：`CanvasMenu` 画布背景加 “Transparent” 选项/色块；`VideoExportPreset` 编辑/选择支持新内置
  预设；导出结果仍是 `.mov` 进历史/Jobs。
- 测试：harness +10（`VideoAlphaCore` 或扩展现有纯测试：Canvas 透明归一化/大小写/非法；预设
  codec/fileExtension/clamped/bitrate0/解码旧预设缺键）；E2E `video-alpha-export` 14（透明画布+
  ProRes4444 导出 `.mov`，ffprobe 像素格式含 alpha，抽帧 PNG 透明角 alpha=0 而中心像素 alpha=255；
  非透明画布同预设 alpha 全 255；透明画布+h264 仍可导出黑底；预设 save/list/apply/exportpreset
  回显；非法背景/非法 codec 被拒；离屏快照/工具描述静态检查；回归 `video-export`/`video-preset`
  /`frame-export`）。

**风险与回退**：AVAssetWriter/内置合成器可能丢 alpha 或强制 BGRA 不透明——spike 先行，失败就裁剪；
ProRes4444 文件大（无码率控制，符合编码特性）；颜色矩阵/透明边缘——抽帧像素对比验收；回退=移除
codec/透明选项，默认路径不变。

**依赖与顺序**：批 C 第一项（spike 先跑，结果决定后续）。

---

## ⑥ ImagePro

### ⑥-1 PSD 16-bit 导出往返（P2）

**用户场景**：16 位 TIFF/PNG 打开编辑后导出 PSD，现在被降级成 8 位（`downgradedTo8Bit` 提示），
专业修图丢失位深；希望 16 位文档导出 PSD 保持 depth=16 并由 PSD 导入解析往返验证；8 位不变。

**现状依据（PARTIAL）**：
- EXISTS：`PSDLayerParser` 明确支持 8/16 位解析（`PSDLayerParser.swift:6,51,207` 的
  `bytesPerSample = depth / 8`）；`ImageEditorDocument.pixelFormat.bitDepth`（`:88`）保留 16 位工作；
  `PSDWriter` 渲染 8-bit RGBA（`PSDWriter.swift:3-11,105,208-226`）；`PSDWriterCore` 头/层写死
  `depth: 8`（`:96,112`）；`PSDWriter.Result.downgradedTo8Bit` 告知降级。
- MISSING：depth 参数与 16-bit 通道编码/蒙版深度、16-bit `rgba16Bytes` 渲染、16 位往返测试。
**设计契约**：
- `PSDWriterCore`：`Document` 增 `depth: Int = 8`（仅支持 8/16，非法拒绝/补 8）；文件头/图层头
  depth 写 `doc.depth`；16-bit 通道按 PSD 规范大端每样本 2 字节（raw/RLE 现有路径适配，保持压缩
  0 或 RLE 正确）；蒙版通道按同深度输出（8→16 时 `v*257`）；纯逻辑 `PSDDepthCore`/扩展
  `PSDWriterCore` 测试编码顺序。
- `PSDWriter`：若 `document.pixelFormat.bitDepth > 8`：用 16-bit CGContext 渲染合成/图层直通
  16-bit RGBA（un-premultiply 16 位），mask 仍渲染灰度 8/16 再扩展；`Result.downgradedTo8Bit =
  false`；8-bit 文档完全走现有路径/结果不变；超 30k px/100MP 限制不变。
- UI/提示：PSD 导出结果/工具回执保持 `downgradedTo8Bit` 字段（16 位导出为 false）；文档/工具
  描述更新（16-bit PSD 支持）。
- 测试：harness +8（depth 头/通道字节序/蒙版扩展/8-bit 兼容/非法 depth）；E2E `psd-16bit` 12：
  生成 16-bit PNG fixture → 打开编辑器（state 位深 16）→ 导出 PSD → 文件头 depth==16、合成/图层
  通道长度与像素值断言（Python 读 PSD 头/通道）、`PSDLayerParser`（通过重新打开/桥 state 或
  roundtrip 导入）读到图层；16 位带 mask/layer 导出；8 位图仍 depth=8；导出不覆盖原 PSD 前留
  `.psd.bak`；超限拒绝；回归 `psd` 导入/导出既有 E2E（如 `imagepro-e2e`）。

**风险与回退**：PSD 16-bit 兼容性/字节序错会坏文件——严格按 PSD 规范大端并用自己的 parser
往返+外部 `file`/ImageIO 检查下限；内存 16 位双倍——保持 100MP 上限且逐层转换；回退=常量关回
8-bit（保留 `downgradedTo8Bit` 提示），8-bit 路径零回归。

**依赖与顺序**：批 C（可与⑤/⑦并行）。

---

## ⑦ 办公能力

### ⑦-1 PPTX 批注读取与写入（P1）

**用户场景**：审阅演示文稿时想在 Desire 里直接看到每页批注，并添加/删除批注而不必开 PowerPoint；
批注随文件保存，作者/时间可见，其它部件（媒体/版式/其他页）原样保留。

**现状依据（MISSING/PARTIAL）**：
- EXISTS：`PresentationReader.read` 按 presentation 顺序读幻灯片、备注/图片（`PresentationReader.swift:17-68`）；
  `PresentationSlide` 字段（`PresentationReaderCore.swift:6-21`）；`PptxTextPatcher` 解包→改 XML→
  `/usr/bin/zip` 重打包→`unzip -t` 的可靠补丁手法（`PptxTextPatcher.swift:95-181`）；查看器幻灯片
  操作/上下文菜单（`PresentationViewerView.swift:8,274,340,370`）。
- MISSING：PPTX 批注（legacy `p:cmLst` / `ppt/commentAuthors.xml` / slide rels / `[Content_Types].xml`）
  读取/写入/删除、模型/UI/桥/工具描述；grep `comment` 在 `Features/Office` Presentation/PPTX 文件 0 命中。

**设计契约**：
- 纯逻辑 `PPTXCommentCore`（Foundation-only，进 harness）：
  - `Comment { id:Int, authorId:Int, author:String, text:String, date:String?, slideIndex:Int }`；
  - `parseAuthors(xml) -> [Int:String]`；`parseComments(xml, slideIndex) -> (comments:[Comment], nextIdx:Int)`；
  - `escapeXML/unescape`；`commentXML(id:authorId:idx:date:text:)`（含 `<p:pos>` 可选；文本 escape；
    `dt` ISO-8601）；`authorsXML` 增补作者（id=现有最大+1）；`commentPartPath(slideIndex:, existing:)`
    （`ppt/comments/commentN.xml`，新号 = 现有最大+1；作者表 `ppt/commentAuthors.xml`）；
  - `validate(text:author:)`（text trim 非空 ≤2000；author ≤80，默认 "Desire User"）；`deleteComment(xml, idx)`；
    `relsPatch(relsXML, commentPart:)` 加/找 `.../comments` 关系；`contentTypesPatch` 加 Override；
  - 现代 threaded comments（`ppt/comments/modernComment*.xml` / `p188:cm`）识别：若存在则读取标记
    `modernUnsupported = true`，写入操作拒绝（不破坏原部件），保留原字节。
- 读取：`PresentationSlide` 增 `comments: [PPTXCommentCore.Comment] = []`、`commentsUnsupported: Bool = false`；
  `PresentationReader` 根据 slide rels 找 comments 部件（`Target` 含 `comments/comment`），解析
  authors+comments；`PresentationReaderCore.html/markdown` 在 includeComments=true（默认）且有批注时
  追加 `Comments: Author: text`（无批注时输出与现有逐字节一致）；`/documents/presentation` 返回
  comments/commentsUnsupported；`readPresentation` 工具描述更新。
- 写入：新增 `PPTXCommentPatcher`（复用 `PresentationImageCropper` 的 temp unzip/zip 模式：unzip 到
  temp → 校验/更新 `ppt/commentAuthors.xml`、`ppt/comments/commentN.xml`、slide rels、
  `[Content_Types].xml` → zip → `unzip -t` → `PresentationReader.read` 回读 → 默认原地先留
  `.pptx.bak` 或 `output` 新文件；其它部件逐字节不变；失败清理 temp 并保留源）。支持 add / delete
  （按 idx；删除空 comment 部件可保留/清理 rels 可选，首版保留空部件）；作者缺省本机用户名→
  "Desire User"。
- UI：`PresentationViewerView` 幻灯片区显示批注列表（作者/日期/文本、空态不占位），幻灯片/批注
  操作菜单加 “Add Comment…”（`PPTXCommentSheet`: 文本/作者/保存/取消）与批注行右键/按钮 “Delete”；
  AX ids `pptx.comments.section/add/sheet/text/author/save/delete/row.*`；离屏快照 `pptxcomments`。
- 桥：`POST /documents/pptx/comments` `{path, slide, op:add|delete, idx?, text?, author?, inPlace?,
  output?}`（返回 `ok,path,backup?,comments`）；`GET /documents/presentation` 已含 comments；
  `ep(...)` 与 `BRIDGE.md`/`OFFICE-SUPPORT.md` 更新。
- 测试：harness +14；E2E `pptx-comments` 14：PowerPointWriter 生成 deck → 添加批注（新作者/已有
  作者）→ 检查 `comment1.xml`/authors/rels/contentTypes、其他部件字节不变、`.pptx.bak`、`unzip -t`；
  readPresentation 回读作者/文本/日期；再加第二条、删除首条；output 新文件源不变；空文本/越界
  slide/不存在 idx 被拒且文件不变；现代批注存在时 add 被拒并保留原字节；UI 快照；回归
  `pptx-image-crop` 18/18、presentation 读写既有 E2E。

**风险与回退**：PPTX XML 命名空间/关系写错会损坏——只做最小部件补丁、unzip -t + parser 回读、
`.pptx.bak`；现代批注格式不认识→只读标记/写入拒绝不破坏；回退=隐藏批注 UI/桥，读取字段默认空。

**依赖与顺序**：批 C。

---

## 可选轨道

### ⑩ DPP 持续完善（本版无核心变更）

盘点适配器契约/版本映射/gallery：跑 `python3 tools/dpp_consistency.py --check-gallery` 确认通过；
本版不改 DPP 行为，不新增动作试跑（有副作用需审批设计）；候补池登记“DPP Studio 动作试跑”
留待后续设计。

### ⑪ Website 发版日清单

发版当天逐项：版本号/下载链接/SHASUMS/What's New 截图/FAQ JSON-LD/sitemap/dpp spec+gallery/
llms.txt 与 tag 对齐；release.sh 同步 zh/en/llms/sitemap 版本字段，部署为手工步。

### ⑫ desire-tools：Rust Visio `.vsdx` 文本提取（P2）

**用户场景**：用户工作区有 Visio 流程图/架构图 `.vsdx`，希望 Agent 用 `readDocument` 读取其中的
形状文本，而不是只能打开 Visio 或截图。

**现状依据（MISSING）**：`crates/ext/extract/src/lib.rs` dispatch 无 vsdx/vsdm（grep 0 命中）；
`DocumentText.supportedExtensions`（`DocumentText.swift:10-12`）无 vsdx；sidecar-e2e 无 Visio 用例。

**设计契约**：
- `extract`：`"vsdx" | "vsdm" =>` 调用 `vsdx(path)`；zip 读 `visio/pages/pages.xml` 取页顺序/名称
  （`<Page ... NameU/Name>`），按 `visio/pages/pageN.xml` 抽 `<Text>` 文本（quick-xml，实体/换行
  清洗、collapse blank lines），输出每页 `## Page N — name`，`pageCount` 额外字段；忽略
  `visio/media/*`、`visio/solutions/*`、`visio/validation.xml`、关系/脚本，不执行宏（vsdm 只读
  `visio/pages`，忽略 `vbaProject.bin`）；缺失/损坏/无页返回 ExtError；页数 cap 200。
- Swift：`DocumentText.supportedExtensions` 加 `vsdx/vsdm`；`readDocument` 特殊路由与 xps 同路径
  sidecar，追加 `Pages: N`；工具描述更新（tool-names 不变）。
- 测试：crate `xps_tests` 风格新增 `vsdx_tests` +3（两页文本顺序/跳过 media 与 vba/坏包无页报错），
  crate 43→46；`sidecar-e2e.py` +2（vsdx/vsdm 或 vsdx+坏包）→64；`readDocument` 桥侧断言 Pages。

**风险与回退**：Visio XML 命名空间/文本节点嵌套——按 local-name Text 收集；只读 XML 不碰外部实体；
返回纯文本可能包含形状名/图层标签——照常展示；回退=移除 dispatch 分支（不支持扩展名报错）。

**依赖与顺序**：批 D（Rust 改动，推送后看 CI clippy；无 Swift UI）。

---

## 贯穿 ⑧ 可靠性与质量 / ⑨ 可发现性

- **纯逻辑进 harness**：新增 `WorkflowVarsCore`（+16）、`AgentArchiveCore`（+10）、
  `WebhookSignatureCore`（+12）、`ReaderThemeCore`（+10）、`VideoAlpha`/PSD depth 纯测试（+10/+8）、
  `PPTXCommentCore`（+14）；全部 Foundation-only 同步 `tests/run.sh` SOURCES；旧数据 Optional/缺键安全。
- **定向 E2E**：每项新 area 进 `tests/targeted.json`：`workflow-vars`、`archive-browser`、
  `webhook-signature`、`reader-colors`、`video-alpha-export`、`psd-16bit`、`pptx-comments`；
  `sidecar` 续加 vsdx；新增 E96 `workflow-vars` 登记 `tests/agent-eval.py` + `check-eval-registry.py`。
- **本地化/无障碍**：新 UI 三语（`Localizable.xcstrings`），AX ids；离屏快照：
  `workflowedit` 更新（新 kind 行）、`agentarchive`、`readercolors`、`pptxcomments`。
- **文档**：`BRIDGE.md`（`/agent/archive*`、`/agent/tasks/webhook/signing`、新 workflow/edit 字段、
  `/documents/pptx/comments`、`/video/edit canvas/exportpreset`、`/reader/settings` 配色）、
  `OFFICE-SUPPORT.md`（PPTX 批注/PSD16）、`AGENT-HISTORY.md` v0.9.27、`ROADMAP.md` 行、规划稿状态；
  DPP 状态核对；Website 清单。
- **发版闸门**：沿用 2026-12-15 流程：独立 `release/v0.9.27` 分支、preflight 快速失败、警告不阻塞；
  `scripts/release-gates.sh 0.9.27` 默认 Release 增量 + 冒烟；本版改动工作流回放/Webhook/归档
  store 路径，按需点名 `--only 190`/`agentEval`（功能验收在落地时完成并记入本稿）；不每次全量 190。
  Rust 改动由 `release.sh` 的 `scripts/check-rust.sh` 覆盖，推送后看 CI clippy。

---

## 统一验证矩阵

| 项 | 纯逻辑 harness | 定向 E2E | 评估/其他 | 回归 |
|---|---|---|---|---|
| ③-1 工作流 2.2（旗舰） | `WorkflowVarsCore` +16 | `workflow-vars` 18 | E96 + 快照 `workflowedit` | `workflow-flow` 17/17、`workflow-assert` 17/17、`workflow-edit` 15/15 |
| ②-1 会话归档 | `AgentArchiveCore` +10 | `archive-browser` 14 | 快照 `agentarchive` | 会话导出/查找/压缩 |
| ④-1 Webhook 签名 | `WebhookSignatureCore` +12 | `webhook-signature` 15 | 任务卡/表单快照 | `webhook-trigger` 14/14、`task-conditions` 15/15 |
| ①-1 阅读自定义配色 | `ReaderThemeCore` +10 | `reader-colors` 12 | 快照 `readercolors` | `reader-typography` 10/10、`reader-target` |
| ⑤-1 透明画布/ProRes4444 | 预设/画布纯测试 +10 | `video-alpha-export` 14 | ffprobe/抽帧 alpha | `video-export`、`video-preset`、`frame-export` |
| ⑥-1 PSD 16-bit | PSD depth 纯测试 +8 | `psd-16bit` 12 | PSD 头/通道解析 | PSD 导入/导出现有 |
| ⑦-1 PPTX 批注 | `PPTXCommentCore` +14 | `pptx-comments` 14 | 快照 `pptxcomments` | `pptx-image-crop` 18/18、presentation 既有 |
| ⑫-1 Rust vsdx | crate 43→46 | `sidecar` 62→64 | `readDocument` 路由 | `check-rust.sh` |
| 静态 | harness 全绿（本地化/格式/评估登记/动作表/工具夹具/约定/定向登记/路由） | — | 最终 Debug/Release 构建通过 | — |

---

## 批次与依赖

- **批 A（P0，先做）**：③-1 工作流 2.2 旗舰（模型+WorkflowVarsCore+TabHost/回放+编辑器+桥+E96+
  `workflow-vars`）→ ②-1 会话归档浏览与恢复（AgentArchiveCore+Store+Sheet+桥）。
- **批 B（P1）**：④-1 Webhook HMAC 签名校验 → ①-1 阅读自定义配色（可并行提交）。
- **批 C（P1/P2）**：⑤-1 透明画布+ProRes4444（alpha spike 第一，失败即裁剪）→ ⑥-1 PSD 16-bit →
  ⑦-1 PPTX 批注读取与写入。
- **批 D（可选轨/收口）**：⑫-1 Rust `.vsdx` → ⑩ DPP 盘点 + ⑪ Website 清单 → ⑨ 收口
  （What's New 0.9.27 ≥3 条三语、CHANGELOG、ROADMAP/规划稿/BRIDGE/OFFICE/AGENT-HISTORY、
  本地化/静态闸门/最终构建零警告；开分支 `feat/v0.9.27` 只提交不推送）。
- 每项独立 commit；发版按 `docs/VERSION-PLANNING.md §5`（2026-12-15 版）：先合 main/在 main 跑
  `scripts/release-gates.sh 0.9.27` 提交回执 → `scripts/release.sh 0.9.27` 自动建
  `release/v0.9.27`、冻结/推分支/触发云端；只在用户明确说「发」后调度；main 继续下一版。

---

## 发版闸门（按 2026-12-15 口径）

- **功能项验收在落地时完成**：每项只跑自己的定向检查 + harness，数字记进本稿。
- **调度前**：`scripts/release-gates.sh 0.9.27`（Release 增量构建 + 冒烟，全自动；警告只记录不阻塞）
  → 回执提交；`release.sh` 未见有效回执拒绝调度。
- **按需闸门**：本版改了工作流回放（③-1）、Webhook（④-1）、归档 store（②-1）→ 视改动面点名
  `--only 190,agentEval`；未动 WebView 创建/页面生命周期 → perf 默认 not_run + 原因。
- harness / Rust（fmt+clippy+test）/ What's New 由 `release.sh` 自带；本地化
  `check-localization-coverage.py` 在收口时必跑。
- Website 发版日清单（⑪）在发版当天逐项核；DPP 文档核对（⑩）随收口提交。
- 云端固定 `xcode-27` / Xcode 27.1；先 preflight 单测再双架构构建；逐 job 监控早失败；不管道 watch。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- agent-eval（E96）/定向 E2E（逐区数字）：
- 190 / 冒烟 / perf（回执逐项；`not_run` 写原因）：
- clean build（警告数记录，不阻塞）：
- 未跑项与原因：
- 裁剪项与原因（含 alpha spike 结论）：
- Website 清单与部署：

---

## 附：候补池（本版不做，下一版从这里取）

> 2026-12-15 用类型名/API 名/字符串三种写法 grep 复核；取用时重新核对行号。

| 候选 | 状态 | 证据 | 量级 |
|---|---|---|---|
| 纯文本缩放（只放大文字） | MISSING | 只有 pageZoom + minFontSize；WebKit 无 textZoom | M |
| 应用内评估运行器 | PARTIAL | 运行器在 `tests/agent-eval.py`；无应用内 UI | M |
| 通知动作自定义 | MISSING | `NotificationRouter` 动作固定（OPEN_DOWNLOAD/SHOW_IN_FINDER/RETRY_TASK 等） | M |
| 时间戳重放防护/多密钥窗口 | MISSING | Webhook 只做 URL token（本版加单一 HMAC，未加时间戳） | S–M |
| 动图 WebP 写出 | 平台限制 | ImageIO 无目标类型（`FrameAnimationCore.swift:15-16`） | M–L |
| 内容识别填充升级（PatchMatch） | PARTIAL | 相邻矩形克隆（`ImageEditorRaster.swift:1484-1505`） | L |
| PDF 图像/版面级对比 | PARTIAL | v0.9.25 只做文本级（`PDFCompareCore.swift`） | L |
| PDF 内容流级涂黑 | PARTIAL | 整页栅格化（`PDFSecurity.swift:82-113`） | L–XL |
| DOCX 域代码 / 文本框编辑 | PARTIAL | `DocxParagraphCore.swift:7-48`/`:102-118` 明确只读 | M–L |
| 表格 50k+ 流式只读 / 超大表 | PARTIAL | 本版到 20k（`SpreadsheetLimitsCore.swift`） | L |
| XLSX 公式引擎 | MISSING | 只读缓存值；公式编辑要求 Excel 重算（`SpreadsheetReader.swift:7-8`） | L |
| 视频去隔行 / 防抖 | MISSING/SPIKE | SDK 无公开 deinterlace CI 滤镜；防抖估计器不可靠 | M/L |
| 嵌套序列 / 10-bit HDR | MISSING | `TimelineCore` 无字段 | XL / M–L |
| 白板自由画布 | MISSING | 有序块列表（`WhiteboardSpec.swift:4-10`） | L |
| 扩展商店 / 真 Service Worker | PARTIAL | 本地导入 + 常驻 webview | XL / L |
| DPP Studio 动作试跑 | MISSING | Studio 只试跑 view 抽取；动作有副作用需审批设计 | M–L |
| 本版已排 | ③-1/②-1/④-1/①-1/⑤-1/⑥-1/⑦-1/⑫-1 | 见上 | — |


---

## 附：v0.9.27 实施与验证记录（2026-12-15）

- 分支/提交：`feat/v0.9.27`；批 A 旗舰工作流 2.2 `4a1770e6`、归档 `7e27c4d5`；批 B Webhook HMAC `596e3b1a`、阅读器配色 `93a5f839`；批 C 透明画布/ProRes 4444 `ac341bed`、PSD 16-bit `ac7a4845`、PPTX 批注 `f6cfe00e`；批 D Rust Visio/文档收口（本提交）。
- alpha spike：ProRes 4444 + 32BGRA + CI 透明帧通过（ffprobe `yuva444p12le`，角落 alpha 0/中心 255），未触发裁剪。
- harness：**7622 项，失败 0 项**（本地化 / 格式 / What's New / 评估登记 / 动作表 / 工具夹具 / 约定 / 定向登记 / 路由全过）。
- Rust：`cargo test -p desire-ext-extract` 46 项全过；DPP 一致性 `tools/dpp_consistency.py --check-gallery` 通过（本版无 DPP 核心变更；Studio 动作试跑留在候补池）。
- 定向 E2E：
  - `workflow-vars` 18/18 + E96 49/49；回归 `workflow-flow` 17/17、`workflow-assert` 17/17、`workflow-edit` 15/15。
  - `archive-browser` 18/18；回归 `agent-find` 16/16、`archive-search` 17/17、`agent-json` 22/22。
  - `webhook-signature` 20/20；回归 `webhook-trigger` 14/14、`task-conditions` 15/15。
  - `reader-colors` 11/11（解锁后复跑，含进入阅读模式/换配色/light 重载）；回归 `reader-typography` 10/10、`reader-target` 7/7。
  - `video-alpha-export` 12/12；回归 `video-frame-export` 17/17、`video-animation-export` 16/16、`video-pro-e2e.py canvas` 39/39、`video-pro-e2e.py export` 20/20。
  - `psd-16bit` 11/11；回归 `imagepro-e2e --section psd` 4/4。
  - `pptx-comments` 14/14；回归 `pptx-image-crop` 18/18、`pptx-export-images` 9/9、`pptx-export` 24/24。
  - `sidecar` 64/64（新增 vsdx/vsdm 与 readDocument Pages 断言）。
- 快照：`workflowedit`（含 openTab/extract/switchTab/closeTab 行）、`agentarchive`、`readercolors`、`pptxcomments` 均可拍。
- 构建：最终 Debug 构建零警告（Xcode 27.3 自动更新后 SDK 变更期间重编一次；CI/Release 仍固定 xcode-27/Xcode 27.1）。
- 未跑项与原因：发版闸门（Release 增量 + 冒烟）与按需 190/agentEval 待用户说「发」后按 `docs/VERSION-PLANNING.md` 执行；Website 发版日清单（⑪）待发版当天逐项核。
- 裁剪项：无（⑤ alpha spike 通过，未裁剪）。

---

## 附：v0.9.27 发版记录（2026-12-16）

- 发版提交/构建号：`28243a52` / 构建 668（`release/v0.9.27`；tag `v0.9.27` 指向同一提交，已 ff 合回 main）。
- 发布方式：本地双架构构建上传（`scripts/release-local.sh`，不依赖 GitHub hosted runner；`release.sh --cloud` 保留原云端轨道备用）。云端 run `49565308290`/`49579829916` 均因 hosted `xcode-27` 容量不足被取消，无云端发布。
- 资产（GitHub Release `v0.9.27`，2026-12-16 用旧证书重签后重新发布）：
  - `Desire-v0.9.27-macos-arm64.zip`：69,223,909 B，SHA-256 `8bda179e2907aaf30030bdfb73475265c45cc2638686abfa792bfe77c988b4c5`
  - `Desire-v0.9.27-macos-x86_64.zip`：72,387,904 B，SHA-256 `069e341bf6fcfdfac4f3180fc4b6896a0bfc3d0182bd480bf287d06e246ec50a`
  - `SHASUMS256.txt`、`rollout.json`（100%）；远端 digest 三方一致。差量包未构建（可选资产，客户端回退全量）。
- 签名与自动更新：首轮本地包因本机无 `MACOS_SIGNING_P12` 落成 ad-hoc，旧版 v0.9.26 自动更新报 “updated app is not signed with a certificate”；删除首轮 Release 后，经批准用一次性加密 workflow 从 GitHub secrets 取回旧 `DesireLocalSigning` 存本机（`~/.config/desire-signing/env.sh`，0600，不进仓库），`release-local.sh` 自动加载并默认拒绝无稳定身份的发布（仅 `--allow-adhoc` 放行），再用原证书 `Desire Local Signing`（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）重签双架构并重新发布 `v0.9.27`（tag 仍指向 `28243a52`）。x86_64 无 Rosetta 跳过 sidecar 执行握手，架构/签名校验通过；发布包 arm64 解包后冒烟 **48/48**。
- 闸门：回执 `0735da0e`（Release 增量零警告 + 冒烟 48/48）；按需 190/agentEval 未跑（本版改动以定向 E2E/harness 覆盖，按 §4.2 选择）；Website 版本号/llms/sitemap 已由 `release.sh` 同步，站点部署与其余发版日清单项待手工完成。
- 流程沉淀：`scripts/release-local.sh`（build/package/publish/verify 可 `--from` 续跑）；`scripts/release.sh` 默认本地、`--cloud` 备用；文档已回填 `AGENTS.md`、`docs/VERSION-PLANNING.md`、`docs/SIGNING.md`、`docs/ROADMAP.md`、`docs/AGENT-HISTORY.md`。
