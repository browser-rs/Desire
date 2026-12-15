# v0.9.26 规划稿（2026-12-15）—— 找得全 · 控得住 · 导得出

> **状态**：实施完成、待发版（分支 `feat/v0.9.26`；基线 v0.9.25 发版提交 `0be7bc78`，构建 666）。
> **交付清单与定向验证**：③-1 工作流 2.1（`workflow-flow` 17/17 + workflow-assert 17/17 + E95）；
> ②-1 searchFiles（`workspace-search` 14/14 + E94）；④-1 任务触发条件（`task-conditions` 15/15）；
> ④-2 通知历史（`notification-history` 11/11）；①-1 阅读排版（`reader-typography` 10/10）；
> ⑤-1 视频帧序列导出（`video-frame-export` 17/17，回归 video-animation-export 16/16 通过）；
> ⑥-1 帧序列编辑器（`image-frame-edit` 14/14）；⑦-1 XLSX 大表（`xlsx-large-sheet` 13/13）；
> ⑫-1 Rust `.xps/.oxps`（crate 43 测试通过，sidecar-e2e 62/62）。
> 回归：image-animated-import 12/12、image-animation 9/9、spreadsheet-writeback 27/27、
> spreadsheet-format 9/9、xlsx-structure 17/17、xlsx-conditional 18/18、xlsx-chart 8/8、
> xlsx-chart-write 13/13、workflow-edit 15/15、reader-target、webhook-trigger 14/14、
> task-run-history 13/13 全部通过。
> **本地闸门**：harness 7534 项全过（批次 A/B/C 核心 + 回归）；Debug 构建零警告。
> 版本号规则：0.9 段 patch 递增（下一版 `0.9.26`）。
> **主题**：① 阅读模式排版自定义；② 工作区全文搜索 `searchFiles`；③ **工作流 2.1：条件分支 +
> 循环（旗舰）**；④ 任务触发条件表达式 + 通知历史中心；⑤ 视频导出图片序列；⑥ 帧序列编辑器；
> ⑦ XLSX 大表支持（20,000 行）。贯穿 ⑧：可靠性/测试/文档收口；⑨：工具索引/桥描述/三语/AX。
> 可选轨：⑩ DPP 盘点（本版无核心变更，登记 1 项候补）；⑪ Website 发版日清单；⑫ Rust
> `.xps`/`.oxps`（OpenXML Paper Specification）提取。
> **本版旗舰（P0）**：工作流 2.1——工作流第一次具备控制流：if/else 条件分支与 repeat N 循环
> （可嵌套、有上限、失败可诊断、历史可回看），让录制/编辑的工作流能处理"有时有、有时没有"的页面。
> **核实先于规划**：对候补池与 deferred 项逐条在当前 `main` 重新 grep 取证（类型名/API/字符串三写），
> 并复核了 10 项「看起来缺、实际已存在」（§0.3），行号以 `0be7bc78` 为准。
> **不做**：纯文本缩放（WebKit 无公开 textZoom，CSS 注入副作用大，继续候补）；PatchMatch
> 内容识别填充（L 级）；PDF 内容流级涂黑与 PDF 图像/版面级对比（本版不做）；DOCX 域代码/文本框
> 编辑（M–L，留候补）；PPTX 批注编辑；视频去隔行（SDK 无公开 deinterlace CI 滤镜）、视频防抖
> （spike 未过）、嵌套序列/10-bit HDR、动图 WebP 写出（平台/编解码成本）；白板自由画布、扩展商店/
> 真 Service Worker、剪贴板触发、应用内评估运行器、DPP Studio 动作试跑（有副作用需设计审批，
> 本版不做）。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（2026-12-15 取证） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 很高。书签/历史导入导出、网页 .webarchive 保存、阅读列表离线、工作区快照、页面查找大小写/全词都在；ReaderSettings 只有字号/主题/行距（`ReaderSettings.swift:5-8`），CSS 固定 `-apple-system, Georgia, serif` + `max-width:680px`（`ReaderView.swift:563-567`） | ①-1 阅读模式排版自定义（字体族/页宽/对齐 + 站点覆盖） | 纯文本缩放、下载限速、书签/历史标签编辑 |
| ② Agent 基础 | 很高。readFile/writeFile/editFile/listDirectory、技能历史、记忆、审批、调度、MCP prompts/resources、会话分支都在；没有工作区内容搜索工具（`searchFiles` 0 命中） | ②-1 工作区全文搜索工具 `searchFiles` | 应用内评估运行器、归档浏览页、MCP 资源索引 |
| ③ 浏览器 + Agent 融合 | 高。工作流可录制/编辑/定时/断言/失败截图/运行历史；Step.Kind 只有 7 种线性步骤（`Workflow.swift:41-43`），回放是固定顺序 `for`（`WorkflowPlayer.swift:45-63`），无条件/循环 | **③-1 工作流 2.1：条件分支 + 循环（旗舰）** | 跨标签工作流、变量提取与表达式、循环 until |
| ④ 浏览器替人干活 | 高。任务触发有 folder/deeplink/feed/webhook + 订阅关键词 any/all（`AgentScheduler.swift:84-107`、`EventTriggerCore.swift:64-91`）；通知只有内存 heldLines 30 行（`ProactiveNotificationStore.swift:25-36`），无历史 | ④-1 任务触发条件表达式、④-2 通知历史中心 | 触发条件编辑器表达式、通知动作自定义、Webhook 签名校验 |
| ⑤ VideoPro | 很高。多轨/字幕/调色/降噪/去闪烁/多机位/代理/导出预设/GIF-APNG 都在；帧抽取向内只服务 GIF/APNG（`VideoAnimationExporter.swift:46-59`），**没有图片序列导出**（0 命中 `exportframes`） | ⑤-1 视频导出图片序列（PNG/JPEG · 范围/fps/宽度） | 去隔行、视频防抖、嵌套序列/10-bit HDR、ProRes 4444 alpha |
| ⑥ ImagePro | 很高。动图逐帧延时导入/导出在（`ImageEditorDocument.swift:75-79`）；但没有帧序列列表编辑/重排/删帧/单帧延时修改（`FrameAnimationSheet.swift:6-34` 只有导出参数），`Snapshot` 也未存 `frameSequence/frameDelays`（`ImageEditorDocument.swift:138-148`） | ⑥-1 帧序列编辑器（排序/复制/删除/单帧延时/预览） | 动图 WebP 写出、PatchMatch、PSD 16-bit |
| ⑦ 办公 | 高。PDF 文本对比、PPTX 裁剪/结构/图片、DOCX 段落/词句/表格、XLSX 公式缓存/结构/条件格式/图表都在；表格查看器硬上限 **5,000 行 × 100 列**（`SpreadsheetViewerView.swift:182-185,210`），大表瓶颈在读取与保存保护 | ⑦-1 XLSX 大表支持（20,000 行；xlsx 按格补丁保留未见尾部） | PDF 图像级对比、DOCX 域/文本框、PPTX 批注、XLSX 公式引擎 |

### 0.2 范围守卫

- **必做**：③-1（旗舰）；②-1、④-1、⑤-1、⑦-1 四项主线；⑧ 收口（本地化/文档/静态闸门）。
- **应做**：④-2、⑥-1、①-1、⑫-1。
- **可裁剪（按此顺序）**：①-1（仅排版 UI）→ ⑥-1（帧序列编辑器）→ ④-2（通知历史）→ ⑫-1（Rust
  xps）→ ⑤-1 的 JPEG 格式（只留 PNG）→ ⑦-1 的 20k 放宽（退回 10k 并记录）。
- **不做**：见状态头「不做」；任何需要系统授权弹窗/人工守屏的检查不进自动路径；不重开 App Sandbox；
  不为单版改动跑 190 全量（按需 `--only`）。
- **容量原则**：任何 3 天内未闭环的应做项移入下一版候补池，不硬塞；旗舰 ③-1 先落地。

### 0.3 已剔除的「看起来缺、实际已存在」（2026-12-15 复核）

1. **书签/历史导入导出**——`BookmarkImportService.swift:40`（Safari/Chrome/Firefox/HTML）+
   `BookmarkPanel.swift:124-126`（HTML/JSON/CSV）；`HistoryPanel.swift:232-233` + `BrowserImport/`。
2. **会话分支**——`AgentSessionStore.swift:2289` `forkConversation(from:in:)`、
   `AgentMessageBubble.swift:340` 气泡菜单；不重做。
3. **网页本地归档**——`BrowsingActions.swift:671` `savePage` 写 `.webarchive`；
   `BrowserToolProvider+Definitions.swift:2084` `savePage` 工具。
4. **阅读模式行距/主题/站点记忆**——`ReaderSettings.swift:5-8` 已有字体大小/主题/行距，
   `ReaderView.swift:244-286` 已有三套菜单与 Remember for this site；本版只补字体族/页宽/对齐。
5. **选区布尔组合**——`ImageCanvasView.swift:1859-1861` 的 Shift/Option 组合与
   `ImageEditorRaster.SelectionCombine`（`:1181`）已支持 add/subtract/intersect。
6. **XLSX 原生图表写入**——`SpreadsheetViewerView.swift:649`「Insert Chart」+
   `XLSXChartWriterCore.swift`（bar/line/pie，另存新文件）；只读图表 `XLSXChartReader.swift:39`。
7. **工作区快照**——`WorkspacePanel.swift` + `WorkspaceStore.swift` 已支持命名保存/恢复/归档；
   别在浏览器主题里重复做。
8. **页面内查找大小写/全词**——`FindBar.swift:10-70`、`WebView.swift:1111-1142`
   （JS 整词/计数）；已有能力。
9. **DPP Studio 视图试跑**——`DPPStudioSheet.swift:675-742` 已有 Run on Current Tab（视图抽取
   JS）；缺的是动作试跑（有副作用，需审批设计，本版不做）。
10. **应用内封面/导出预设/工作流监控**——`VideoExportPresetStore.swift`、`WorkspaceStore.swift`、
    `DPPAdapterUpdateMonitor.swift` 均在；不在候补里重复排。

### 0.4 已拍板 / 开放问题

> 沿用 2026-12-15「按默认开始」的默认口径；下表列出本版 6 个开放问题与建议默认，用户可直接回
> 「按默认开始」或逐项改。

| # | 问题 | 默认建议 | 备选 |
|---|---|---|---|
| 1 | 旗舰工作流 2.1 的控制流范围？ | **if/else 分支 + repeat N 次**（标记步；嵌套 ≤5、循环 ≤50、总执行步 ≤500）；不做 while/条件循环/变量表达式 | 只做 if/else；或加 setVariable/提取变量（范围更大） |
| 2 | ⑦ XLSX 大表上限与方法？ | **查看器/读取上限 20,000 行 × 100 列**；xlsx 仍按格补丁保存（未载入尾部原样保留），CSV/TSV 超上限只读且阻止覆盖 | 10,000 行保守档；或 50,000 行并做分块流式（L 级，本版不排） |
| 3 | ⑥ 帧序列编辑器改什么？ | 只改序列顺序/复制/删除（保留图层）/单帧延时/重置 + 预览；不改像素、最多 120 帧；撤销快照纳入 frameSequence/frameDelays | 同时允许直接改图层顺序；或只提供只读列表 |
| 4 | ⑩ DPP 本版取什么？ | **本版无 DPP 核心变更**（盘点确认 Studio 视图试跑/更新检查/验签/表单类型都在）；记录 Studio 动作试跑为候补 | 做 DPP Studio 动作试跑（需动作审批交互，M–L） |
| 5 | ⑫ Rust 新提取格式？ | **`.xps`/`.oxps`**（固定文档 XAML `Glyphs/@UnicodeString`，按 FixedPage 分页） | `.chm`（需 CHM 解包）/`.djvu`（OCR 才有意义）/`.pages`（私有格式） |
| 6 | ① 阅读排版默认项？ | 字体族（system/serif/sans/mono）、页宽（narrow 560 / normal 680 / wide 820）、对齐（left/justify）+ 站点覆盖；默认保持当前观感 | 加自定义配色/暗色对比度/朗读语音扩展 |

---

## ① 浏览器基础

### ①-1 阅读模式排版自定义（P2）

**用户场景**：长文阅读时用户希望换字体（衬线/无衬线/等宽）、控制正文行宽、两端对齐；并在
特定站点记住这套排版而不是全局改。现在只能调字号/主题/行距，字体与版心写死在 CSS。

**现状依据（PARTIAL）**：
- EXISTS：`ReaderSettings` 只有 `fontSize`/`theme`/`lineSpacing`（`ReaderSettings.swift:5-8`），
  `load/save/load(host:)/saveForSite/clearSiteOverride` 覆盖全局与站点（`:12-62`）；
  `ReaderView` 工具栏有行距/主题/站点菜单（`ReaderView.swift:244-286`），`wrappedHTML` 生成 CSS
  （`:533-583`）。
- MISSING：`fontFamily` / `contentWidth` / `textAlign` 字段与菜单、CSS 变量、站点覆盖键、桥
  读写与状态回显（grep `fontFamily`/`max-width: 680` 只在 CSS 常量）。
- PARTIAL：`ReaderView` 的更新键 `"\(fontSize)-\(theme)-\(lineSpacing)"`（`:385`）未含新字段。

**设计契约**：
- 纯逻辑 `ReaderTypographyCore`（Foundation-only，进 harness）：
  - `FontFamily { system, serif, sans, mono }` → CSS 值；`.system` 输出当前的
    `-apple-system, Georgia, serif`（默认不变）；`.serif`=Georgia, "Times New Roman", serif；
    `.sans`=-apple-system, "Helvetica Neue", sans-serif；`.mono`=ui-monospace, Menlo, monospace。
  - `PageWidth { narrow(560), normal(680), wide(820) }`（px；`max-width`）。
  - `TextAlign { left, justify }`（默认 left）。
  - `sanitized(settings) -> ReaderSettings`（枚举外/非有限值回默认）；`cssVariables(settings) -> String`；
    `effective(global:site:)` 合并；`siteOverride(settings)` 差异键（只写与全局不同的项）。
- `ReaderSettings` 增字段：`fontFamily`、`pageWidth`、`textAlign`（Optional 读取 + 默认值，旧偏好
  缺键安全）；`load/save/load(host:)/saveForSite/clearSiteOverride` 全接；站点键 `reader.site.<host>.fontFamily|pageWidth|textAlign`。
- UI：`ReaderView` 工具栏加「字体」菜单（System/Serif/Sans/Mono）与「版心」菜单（Narrow/Normal/
  Wide + Justify toggle）；更新键带新字段；站点 Remember 把新字段一并钉住；AX id
  `reader.font.*` / `reader.width.*` / `reader.align.*`。
- 桥：`GET /reader/settings`（effective + global + site override，`host?`）、`POST /reader/settings`
  （`fontFamily?/pageWidth?/textAlign?/fontSize?/lineSpacing?/theme?/forSite?:bool`）；
  `POST /reader/settings/clear-site {host}`；`GET /reader` 增加 `style` 摘要。

**实现拆解**：
1. `ReaderTypographyCore.swift`（Foundation-only，`tests/run.sh` SOURCES，harness +10）。
2. `ReaderSettings.swift` 字段/读写/站点覆盖；`ReaderView.swift` 菜单、CSS、更新键。
3. 桥 `AutomationServer` ep/handler；本地化键；AX。

**验收矩阵**：
- harness +10：默认 CSS 不变（`.system`/680/left）；四枚举 CSS 映射；页宽枚举值；sanitized
  夹取/非法回默认；全局+站点 effective 合并；旧偏好缺键加载默认；saveForSite 只写差异键；
  clearSiteOverride 后回全局；update key 随新字段变化；对齐 justify CSS。
- E2E `reader-typography` 12：打开本地长文 → 开启阅读模式 → `GET /reader/settings` 默认值 →
  POST 改 serif/wide/justify → `/reader` 返回 style/页面计算样式（`max-width`、`font-family`、
  `text-align`）变化 → 站点 Remember 后 `/reader/settings?host=` 回显 → 改全局不改站点 →
  clear-site 回全局 → 非法枚举值被拒（error）→ 旧键兼容。
- 回归：`reader` 既有 E2E；无 CSS 回归（默认输出逐字节等价，harness 锁定）。

**风险与回退**：站点偏好键缺键安全（Optional + 默认）；CSS 注入把用户内容当 HTML 的既有边界
不变（新值只来自枚举，绝不拼用户字符串）；回退 = 隐藏新菜单并忽略新键（默认观感不变）。

**依赖与顺序**：批 B；只依赖 Reader 自身，可与 ②-1 并行。

---

## ② Agent 基础

### ②-1 工作区全文搜索工具 `searchFiles`（P1）

**用户场景**：Agent 在用户工作区/项目目录里找代码/文档关键字时，只能 `listDirectory` 列一堆文件
再逐个 `readFile`，或 `runCommand grep`（受 allowlist/审批/输出截断影响）。希望一个原生、只读、
带行号与上下文、遵守工作区访问闸门的 `searchFiles` 工具。

**现状依据（MISSING）**：
- EXISTS：`readFile`（`BrowserToolProvider+Definitions.swift:102`）、`writeFile`（`:95`）、
  `listDirectory` 递归/glob（`:112`）、`editFile`（`:1661`）；访问闸门 `AgentWorkspace.resolve`
  （`AgentWorkspace.swift:57-95`）；文件编码解码在 `FileReadCore.swift`；工作区模型
  `AgentWorkspace.swift:16-51`。
- MISSING：全仓 0 命中 `searchFiles`/`searchWorkspace`；无 `POST /workspace/search` 桥端点。

**设计契约**：
- 纯逻辑 `WorkspaceSearchCore`（Foundation-only，进 harness）：
  - `Query { text, mode: literal|regex, glob: String?, caseSensitive: Bool, wholeWord: Bool,
    contextLines: Int(0...2), maxResults: Int(1...200) }`
  - 校验：空 query 拒绝；regex 长度 ≤200、拒绝嵌套量词（`(…[+*]…)+/*`）、编译失败返回错误；
    glob 支持 `*`/`?`/`**` 与文件名/相对路径匹配（fnmatch 风格，纯 Swift）；
  - 扫描：跳过隐藏目录与默认忽略集（`.git`/`.hg`/`.svn`/`node_modules`/`.build`/`.swiftpm`/
    `DerivedData`/`__pycache__`/`.DS_Store`）；不跟随符号链接；单文件 >2MB 或含 NUL 视为二进制
    跳过；总扫描文件 ≤5000、读取字节 ≤20MB；编码 UTF-8（可识别 BOM/UTF-16/GB18030，复用
    `FileReadCore` 的解码函数）；行号/列号 1-based；每个 match 带 `line`, `column`, `text`,
    `before/after`（context）；按相对路径排序、文件内按行号升序；上限截断标 `truncated` 与
    `matchesTruncated/filesTruncated`。
  - `Result { matches, filesScanned, filesSkipped, binarySkipped, bytesScanned, truncated }`。
- 工具 `searchFiles`（只读）：`{query, path?, mode?:literal|regex, glob?, caseSensitive?:bool,
  wholeWord?:bool, context?:0|1|2, maxResults?:int}`；`path` 缺省工作区，按 `AgentWorkspace.resolve`
  解析/限制；输出 Markdown 列表（`相对路径:行号: 命中行` + 上下文缩进）；无命中返回
  `No matches for "…" in …`；失败统一 `Error: ` 前缀；写清 "source files are never modified"。
- 桥：`POST /workspace/search`（相同参数；返回 `ok/matches/filesScanned/filesSkipped/truncated/
  bytesScanned` 与 `error`）；`ep(...)` 文档；工具描述同步；`tests/fixtures/tool-names.txt` 刷新
  （`check-capture-actions.py --fix`，349→350）。
- 评估：新增 `E94 searchFiles`（脚本模型在隔离工作区种文件后调用 searchFiles，断言命中文件/行号/
  内容；`check-eval-registry` 保持 0 问题）。

**实现拆解**：
1. `WorkspaceSearchCore.swift` + 解码/glob 纯函数（harness +12）。
2. `BrowserToolProvider` 新 toolDef + dispatch 实现（复用 `AgentWorkspace.resolve`）；
   `BrowserToolProvider+Definitions.swift` 描述；能力页自动出现。
3. 桥 handler/ep；`tests/workspace-search-e2e.py` + `targeted.json` 登记 `workspace-search`；
   `tests/agent-eval.py` E94 + fixture；本地化（若有 UI 文案）。

**验收矩阵**：
- harness +12：literal/case/wholeWord；regex 命中与非法/超长/嵌套量词拒绝；glob（`*.md`、
  `**/*.swift`）；context 0/1/2；忽略 `.git/node_modules`；二进制跳过；行号/列号正确；
  maxResults 截断；大小上限计数；排序稳定；解码 UTF-8/GB18030/UTF-16（复用纯解码）。
- E2E `workspace-search` 12：在工作区写入嵌套文本/二进制/忽略目录 → 桥 `POST /workspace/search`
  各断言；相对路径；不存在路径报错；受工作区访问限制路径被拒（`Path … outside`）；无命中返回
  empty；limit/truncated；源码不变（mtime/hash）；UI snapshot 若提供工具卡（跳过不影响）。
- E94：假模型调用 `searchFiles`，回执有期望路径:行号；失败路径返回 `Error:` 与不崩溃。
- 回归：`check-capture-actions`、`check-routes`、`check-eval-registry`、`readFile`/`listDirectory`
  现有 E2E。

**风险与回退**：大目录扫描耗 CPU/内存——同步执行在工具调用预算内，文件/字节硬上限 + 默认忽略集 +
只读；正则回退用 NSRegularExpression 前先跑纯校验，防灾难性回溯；符号链接不跟随防环；
回退 = 隐藏工具定义/桥端点，纯逻辑文件保留。

**依赖与顺序**：批 A（与 ④-1 并行）；无跨模块依赖。

---

## ③ 浏览器 + Agent 融合（旗舰）

### ③-1 工作流 2.1：条件分支与循环（P0 · 旗舰）

**用户场景**：真实页面并不总是同一条直线：有时弹 Cookie/登录提示要跳过，有时"加载更多"要重复
点，某段落只在特定页面出现。现在工作流只有 7 种线性步骤（navigate/click/input/select/key/
waitFor/assert），无法表达"如果有…才…"或"重复 3 次"，用户只能录多条工作流或失败。希望工作流
支持 **if/else 条件分支 + repeat N 次循环**，可嵌套、有硬上限、失败可读、历史可回看，旧工作流
零迁移。

**现状依据（MISSING）**：
- EXISTS：`Workflow.Step.Kind` 仅 7 种线性类型（`Workflow.swift:41-43`）；断言模型/校验
  `Workflow.Assertion`（`:60-74`）与 `WorkflowAssertCore`（v0.9.25）；回放 `WorkflowPlayer.run`
  按 `for (index, step) in steps.enumerated()` 顺序执行、失败即停（`WorkflowPlayer.swift:45-66`）；
  编辑校验/插入 `WorkflowEditCore.Failure` 与 `inserted`（`WorkflowEditCore.swift:11-24,122-130`；
  maxSteps=200 `:24`）；编辑器插入菜单/校验文案
  （`WorkflowStepEditorSheet.swift:457,489`）；运行历史 `WorkflowStore.runs`。
- MISSING：Step kind 无 if/else/repeat、无 `repeatCount`、无程序计数器/跳转表/循环栈；回放无
  嵌套执行；编辑器无块缩进/插入/校验；Skill 导出无控制流描述；桥/工具/测试无控制流。

**设计契约**：
- **模型**（`Workflow.swift`）：
  - `Step.Kind` 增：`.ifCondition`（断言条件）、`.elseBranch`、`.endIf`、`.repeatBlock`、
    `.endRepeat`；
  - `Step` 增 `var repeatCount: Int? = nil`（Optional，旧文件缺键安全；`.repeatBlock` 要求 1…50）；
  - `.ifCondition` 复用 `assertion`（7 种断言全部可用；selector 类复用 `selectors`）；
  - 语法规则：`ifCondition`↔`endIf` 配对、`elseBranch` 可选且最多一次、`repeatBlock`↔`endRepeat`
    配对、嵌套 ≤5、步骤总数 ≤200（含标记步）、空块允许但需成对；`.repeatBlock` 为空则仍执行
    0 次循环体并继续。
- **纯逻辑 `WorkflowFlowCore`**（Foundation-only，进 harness）：
  - `compile(steps:) -> Result<Program, Failure>`：校验配对/顺序/嵌套/断言/重复次数；生成
    `Program { steps, jumps: [Int: Int], elseJumps: [Int: Int], repeatEnds: [Int: Int] }`；失败
    `Failure { orphanMarker, unmatchedIf, unmatchedRepeat, duplicateElse, tooDeep, invalidAssertion,
    invalidRepeatCount, executionLimit }`。
  - 运行时状态机 `FlowState { program, pc, frames:[Frame], executed:Int }`：
    - `enum Action { runStep(index: Int); evaluateCondition(index: Int, assertion: Workflow.Assertion,
      selectors:[String]); finish; fail(FlowFailure) }`
    - `mutating func start() -> Action`；`mutating func afterCondition(matched: Bool) -> Action`；
      `mutating func afterStep(ok: Bool) -> Action`。
    - 语义：条件为真执行 then 块，遇 `elseBranch` 跳到对应 `endIf` 之后；条件为假跳到 `elseBranch`
      后（无 else 则 `endIf` 后）；`endIf` 继续；`repeatBlock` 压栈并执行体，`endRepeat` 迭代未满
      跳回 `repeatBlock` 之后，满则弹栈继续；每次执行计入 `executed`，超 500 → `.fail(.executionLimit)`；
      体步骤失败立即 `.fail(.stepFailed(index:))` 不再进入下一次迭代。
  - 条件求值使用 `WorkflowAssertCore.evaluate`（与断言步同一口径）；条件步骤自身产出一条
    `StepResult`（kind `.ifCondition`，`assertionType` 填条件类型，message 含 taken/else），但不产生
    截图；失败/超限由 `WorkflowPlayer` 返回失败步与截图（沿用 v0.9.25）。
- **回放**（`WorkflowPlayer.swift`）：
  - `run` 改为驱动 `WorkflowFlowCore.FlowState`；普通/断言/条件步骤走现有 `perform`/`pageSnapshot`；
    条件步骤用现有 `perform(.assert)` 或 `pageSnapshot + evaluate`；循环体重复执行时结果按执行顺序
    追加（同一 `Workflow.Step` 可多次出现；保留原 step.index/kind），结果上限 500 条；
    失败/超限时结束并记录历史（trigger 不变；manual/offscreen/scheduled 全路径生效）。
  - 敏感步骤仍在循环前预检拒绝（`WorkflowScheduledRunner` 现有规则不变）。
- **编辑/校验**（`WorkflowEditCore.swift`、`WorkflowStore.swift`、`WorkflowStepEditorSheet.swift`）：
  - `inserted` 允许插入 5 种标记步（`ifCondition` 必须带合法 assertion；`repeatBlock` 默认
    `repeatCount=2` 或参数 1…50）；`updated` 支持改 `repeatCount`/assertion；
    `replaceSteps` 调用 `WorkflowFlowCore.compile` 校验平衡；
  - 编辑器：插入菜单新增 `If condition…` / `Else` / `End If` / `Repeat…` / `End Repeat`；步骤列表
    按块嵌套显示缩进（`depth` 由纯逻辑计算）与图标；条件步复用 assertion 编辑器；循环步有次数
    Stepper（1–50）；错误文案列在 sheet 底部；`WorkflowSkillExport` 输出伪代码/分段说明（skill
    仍保留 `if`/`repeat` 语义文本）。
- **桥/工具/状态**：
  - `GET /workflow/list` 的 `stepDetails` 增 `repeatCount`（assertion 已有）；`POST /workflow/edit`
    `insert` 支持新 kind + `repeatCount`；`POST /workflow/run` / `run-offscreen` 结果按执行顺序返回
    （含重复步骤）；`ep(...)` 与 `runWorkflow`/工作流工具描述更新；`video-pro-actions` 不受影响。
  - 运行历史 `WorkflowRunRecord` 继续存全部执行结果；失败截图沿用。

**实现拆解**：
1. `Workflow.swift` 模型 + Optional `repeatCount`；旧步骤/旧工作流解码测试。
2. `WorkflowFlowCore.swift` 纯状态机 + 校验（harness +18）。
3. `WorkflowEditCore` / `WorkflowStore` / `WorkflowPlayer` / `WorkflowScheduledRunner` 接入。
4. `WorkflowStepEditorSheet` 块渲染/插入/编辑；`WorkflowPanel`/`WorkflowRunSheet` 适配重复结果。
5. `AutomationServer+AgentData` workflowEdit/list/run payload；`WorkflowSkillExport`；本地化。
6. `tests/workflow-flow-e2e.py` + `targeted.json` 登记 `workflow-flow`；`workflowedit` 面板快照夹具
   加入带块的嵌套示例；回归 `workflow-assert` 17/17、`workflow-edit`。

**验收矩阵**：
- harness +18：compile 合法嵌套/else/重复；orphan/未闭合/重复 else/深度 6/步骤超 200/非法
  assertion/次数 0/51 拒绝；if 真走 then 跳过 else；if 假走 else；无 else 假跳过整块；嵌套 if；
  repeat 3 执行 3 次；repeat 1 一次；嵌套 repeat；repeat 内 if；if 内 repeat；零执行/空循环体；
  执行上限 500 返回 fail；失败即停不再迭代；条件求值结果正确传入。
- E2E `workflow-flow` 16：本地 fixture 页（计数器按钮 + 条件显示元素）→ 编辑插入 if/else/
  repeat → `POST /workflow/run` 真跑：条件真/假分支、repeat 3 次点击后计数=3、嵌套/循环内断言、
  循环内失败提前停止并记录失败步/截图、执行上限错误、非法编辑（不配对/缺断言/重复 else）被拒且
  文档不变、桥 `run-offscreen` 同样支持、保存重开保留块结构、`workflowedit` 快照、`workflow-assert`
  回归 17/17、`workflow-edit` 回归。
- 评估：新增 `E95 workflow-flow`（脚本模型/桥驱动 workflow run 带 if/repeat，验证返回结果顺序与
  执行次数；`check-eval-registry` 0 问题）。
- 静态：`check-routes`、localization、tool fixture（若描述变更）、`workflow-assert`。

**风险与回退**：
- 无限循环：纯逻辑执行上限 500 + 单循环 50 + 嵌套 5，超限失败而非挂死；循环内等待/导航仍受
  `waitForElement` 超时/SessionGuard 约束；敏感步骤循环体在定时路径仍被预检拒绝。
- 旧数据兼容：`repeatCount` Optional + 旧解码夹具；旧工作流没有标记步，`compile` 直接通过，
  行为逐字节保持（现有 `workflow-assert` 17/17 回归锁住）。
- 历史膨胀：结果上限 500；失败截图仍只留最近 10 张；循环重复步在 UI 明确显示原始步号。
- 回退 = 移除 5 个 kind 的 UI 插入与回放对标记步的支持（旧数据仍可解码），保留纯逻辑文件。

**依赖与顺序**：批 A 第一项（P0）；依赖 v0.9.25 的 assert/历史/截图（已在 main）；后续 ④-1 的
条件测试可复用其纯逻辑编译器思路但互不依赖。

---

## ④ 浏览器替人干活

### ④-1 任务触发条件表达式（P1）

**用户场景**：订阅源任务现在只能用标题/摘要关键词 any/all，无法排除噪音词、无法按正则/字段
筛选；Webhook 触发对 payload 完全照单全收，部署/支付类 webhook 无法只对"event=deploy 且
branch=main"的请求触发任务。希望在触发层用简单的条件规则先过滤，不匹配就连任务都不投递。

**现状依据（PARTIAL / MISSING）**：
- EXISTS：`AgentScheduler.TaskTrigger` 有 `kind/value/debounceSeconds/minIntervalSeconds/keywords/
  keywordMode/token`（`AgentScheduler.swift:84-107`）；feed 过滤在
  `EventTriggerCore.filterFeedItems`（`EventTriggerCore.swift:64-91`，只做 any/all 子串）；
  `TaskTriggerCenter.feedDidUpdate` 调用过滤并 `noteFeedDrops`（`TaskTriggerCenter.swift:122-137`）；
  webhook 请求处理直接 `fire`（`WebhookTriggerServer.swift:160-185`）；任务编辑触发 UI 有
  关键词/模式字段（`AgentTasksView.swift:566-598,744-762`）。
- MISSING：`excludeKeywords`、正则/字段条件、webhook JSON 条件、跳过原因透出、条件测试入口
  （grep `condition` 在 TaskTrigger/EventTriggerCore 近旁 0 命中）。

**设计契约**：
- **模型**（`AgentScheduler.TaskTrigger`，Optional 字段旧任务缺键安全）：
  - `var excludeKeywords: [String]? = nil`（feed：任一命中即排除；大小写不敏感子串；≤20 条/条
    ≤100 字）
  - `var conditions: [TaskTriggerCondition]? = nil`（≤8 条，AND 全过才触发；适用于 feed 与
    webhook）：
    `TaskTriggerCondition { path: String; op: String; value: String?; caseSensitive: Bool? }`
    - `path`：点/方括号路径（如 `event`、`pull_request.branch`、`labels[0].name`、`title`），
      feed 的 JSON 对象字段固定 `title/summary/link/author/publishedAt`；webhook 为任意 JSON body；
      长度 ≤120，段数 ≤8；
    - `op`：`equals/notEquals/contains/notContains/exists/notExists/gt/lt/gte/lte/matchesRegex`
      （8+2；gt/lt/gte/lte 对数字；其余对字符串；`matchesRegex` 复用正则安全校验）；
    - 缺 `value` 时 `exists/notExists` 合法，其余拒绝；`value` ≤300；大小写默认不敏感（webhook
      数值不受影响）。
- **纯逻辑 `TaskConditionCore`**（Foundation-only，进 harness）：
  - `parse(path:) -> [Segment]`；`value(in: Any, path:) -> MatchValue`（missing/null/string/number/
    bool/array/object 类型描述）；`validate(conditions:exclude:) -> Failure?`；
  - `evaluate(conditions, payload: Any) -> Evaluation { matched: Bool, failures: [String] }`
    （失败原因带 rule index/path/op，不含敏感值全文，截断 80 字）；
  - `evaluateFeed(items:keywords:keywordMode:excludeKeywords:conditions:) -> (kept, dropped, reasons)`
    （保留 v0.9.21 的 keyword 过滤；exclude 优先；conditions 对每篇 title/summary/link/author/
    publishedAt 求值）；
  - `evaluateWebhook(conditions, body: String, contentType: String?) -> Evaluation`：非 JSON body
    且有条件 = 不匹配（原因 `body is not JSON`）；JSON 解析失败不崩溃。
- **接入**：
  - `TaskTriggerCenter.feedDidUpdate` 改用新过滤；不匹配的 item 不触发，记录 `lastSkipReason`
    （任务级最近一次跳过原因，不进日志正文）；`TaskTrigger` 增 `lastSkipReason` 持久字段？
    放 `ScheduledTask`/trigger 运行态（可选持久，桥可见）。
  - `WebhookTriggerServer.handle`：token 匹配后先 `evaluateWebhook`；不匹配返回 HTTP 200
    `{"ok":true,"fired":false,"reason":"conditions-unmet"}`（不进上下文/不占节流）；匹配才 fire；
    原有 404/405/413/429 语义不变。
  - 任务编辑 UI（`AgentTasksView.swift`）：feed 加 "Exclude keywords" 输入；feed/webhook 加
    "Conditions" 编辑区（行：path / op Picker / value / caseSensitive 开关 / 删除；Add Condition，
    上限 8；无字段时隐藏）；校验错误就地显示。
  - 桥：`GET /agent/tasks/triggers` 返回 `excludeKeywords/conditions/lastSkipReason`；
    `POST /agent/tasks/conditions/test {name, payload?:object|string, feed?:{title,summary,link,...}}`
    返回 `{ok, matched, failures}`（不触发、不写历史）；`ep(...)` 更新。

**实现拆解**：`TaskTriggerCondition.swift` + `TaskConditionCore.swift`（harness +14）；模型与
`EventTriggerCore` 扩展；`TaskTriggerCenter`/`WebhookTriggerServer`/任务编辑历史 skip reason；
`AgentTasksView` 编辑 UI；桥 test/triggers；`tests/task-conditions-e2e.py` + targeted；本地化。

**验收矩阵**：
- harness +14：路径解析（点/数组/非法）；值类型（string/number/bool/null/missing/array）；op 全表
  （equals/contains/exists/gt/regex/caseSensitive）；AND 多条件；失败原因带 path/op；feed 排除词+
  关键词 any/all 组合；空条件恒过；webhook 非 JSON/坏 JSON；正则非法/超长拒绝；数量/长度上限；
  evaluateFeed 不修改输入；敏感值不回显。
- E2E `task-conditions` 14：创建 webhook 任务带 conditions（`event=deploy` + `branch=main`）→
  用真实 token POST JSON 匹配触发（返回 fired=true、历史+1）→ 不匹配返回 fired=false 且不投递、
  lastSkipReason 可读 → `conditions/test` 各种 op → 非法 path/op 创建/更新被拒 → feed 任务有
  excludeKeywords/conditions（通过 `/agent/tasks/conditions/test` feed 或直接 feed 触发路径）→
  触发列表回显条件 → 任务卡/编辑器快照。
- 回归：`webhook-trigger` 14/14、`task-triggers` 现有、`task-run-history` 13/13。

**风险与回退**：条件解析失败/非 JSON 不投递（宁可不触发也不误触发）；条件值不回显到历史/日志；
旧任务 `excludeKeywords/conditions=nil` 行为与原来完全一致；回退 = 忽略新字段（旧关键词路径保留）。

**依赖与顺序**：批 B；复用 `workflow-assert` 的正则校验工具（可共享纯函数）；独立于 ③-1。

### ④-2 通知历史中心（P2）

**用户场景**：后台任务失败、定时摘要、订阅提醒等主动通知发过就没了；用户错过系统通知无法回看。
现在只有内存里的 heldLines（30 条，重启丢），Agent Inbox 只派生当前待处理项，没有"通知历史"。

**现状依据（MISSING / PARTIAL）**：
- EXISTS：`ProactiveNotificationStore` 的 `heldLines`（内存，cap 30，`ProactiveNotificationStore.swift:25-36`）、
  `deliver/admit/hold/flushDigest`（`:54-123`）、测试端点 `/notifications/test`、`/notifications/flush`、
  `/notifications/policy`（`AutomationServer.swift:977-986`）；Agent Inbox 消费 `heldLines`
  （`AgentInboxCollector.swift:44`）。
- MISSING：通知历史持久化、查询/筛选/清理 UI 与桥端点、通知投递结果记录。

**设计契约**：
- 纯逻辑 `NotificationHistoryCore`（Foundation-only，进 harness）：
  - `Record { id: UUID, title: String, body: String, tier: String (routine|urgent), outcome:
    delivered|held|digest, createdAt: Date, source: String? }`
  - `append(records, new, cap: 200)`（新→旧，裁剪最旧；同 id 去重）；`filter(records, query,
    tier?, outcome?, limit)`；`redacted(record, previewsRedacted)`（已按发送内容存，二次保护）；
    `clear(records, olderThanDays?)`。
- Store `NotificationHistoryStore`（DiskStore key `notifications.history`，cap 200，旧文件缺键安全）；
  与 `ProactiveNotificationStore` 接线：
  - `deliver`：无论 direct/held 都记录 `outcome`（held 记录 held；直接发记录 delivered）；
  - `flushDigest`：额外记录一条 `outcome=digest` 的摘要记录（标题 "Notification Digest"，正文按
    实际发送内容），不删除旧 held 记录（它们是历史事实）；
  - `deliverJob`/`deliverTaskFailure`/`deliverFolder` 等现有路径都走 `deliver`/`hold`，确保不漏；
  - 记录正文遵循 `previewsRedacted`（已脱敏后的 body 才落盘）；单条 title ≤200、body ≤2000；
    `resetBudgetAndHeldForTesting` 清空 held 同时清历史（仅自动化桥调用）。
- UI `NotificationHistorySheet`：最新在前列表（标题/正文/时间/tier/outcome chip）、搜索框、tier/
  outcome 过滤 chip、清空（确认）、空态；入口：设置 ▸ 通用 ▸ 通知区「通知历史…」按钮 + Agent Inbox
  头部按钮；AX ids `notif.history.sheet/search/clear/row.*`；离屏快照 fixture `notificationhistory`
  （样例记录，不依赖真实通知）。
- 桥：`GET /notifications/history?q=&tier=&outcome=&limit=`（默认 50，≤200）、
  `POST /notifications/history/clear`（全部或 `olderThanDays`）；`ep(...)` 文档。

**实现拆解**：`NotificationHistoryCore.swift` + `NotificationHistoryStore.swift`（harness +10）；
`ProactiveNotificationStore` 接线；`NotificationHistorySheet.swift` + 设置/收件箱入口；桥 ep/handler；
`tests/notification-history-e2e.py` + targeted；本地化/AX；快照。

**验收矩阵**：
- harness +10：append/cap 200/新→旧/去重；filter 文本/tier/outcome/limit；redaction 不泄漏；
  clear 全部/按天；坏 JSON 回空；old record 缺 source 解码；digest 记录；title/body 截断；稳定排序。
- E2E `notification-history` 12：调 `/notifications/test` urgent → 历史 delivered；开免打扰后
  routine → held；`/notifications/flush` → digest 记录；GET history 过滤 q/tier/outcome/limit；
  清空后为空；超过 cap 200 只留最新；脱敏模式正文不含敏感词；设置页入口可见（快照）；Agent
  Inbox 不影响；`ep` 返回结构。
- 回归：`proactive notification`/`MUSCLE11` 相关、`notification` policy 测试、release-smoke 相关项。

**风险与回退**：历史落盘含通知正文——遵守 `previewsRedacted` 且只在用 `ProactiveNotificationStore`
投递的通道记录；`resetBudgetAndHeldForTesting` 清空避免跨 E2E 污染；旧数据/缺键安全；回退 =
关闭记录（不写文件）并隐藏 UI/桥（纯逻辑保留）。

**依赖与顺序**：批 B（可与 ④-1 并行）；触摸通知 store 时只追加，不改既有闸门语义。

---

## ⑤ VideoPro

### ⑤-1 导出图片序列：PNG / JPEG 帧序列（P1）

**用户场景**：用户/Agent 想把时间线某段（已调色/文字/转场/去闪烁）导出成帧序列，交给 ImagePro
批处理、训练/演示/拼图，或作为下次导入的图片序列。现在只能导出 mp4/m4a/gif/apng；视频抽帧只有
内部 `frame` 命令（单帧）。希望「Export Frame Sequence…」按范围/fps/宽度/格式输出编号图片到目录。

**现状依据（MISSING）**：
- EXISTS：`VideoEditorStore.composed(for:)` 统一合成（`VideoEditorStore.swift:1733`）；
  `VideoAnimationExportCore` 的范围夹取/取帧时间点/宽度缩放纯逻辑
  （`VideoAnimationExportCore.swift:56-84`）；`VideoAnimationExporter` 用
  `AVAssetImageGenerator` 带自定义 videoComposition 逐帧取图并写 PNG
  （`VideoAnimationExporter.swift:46-150`）；`exportanimation` 命令/UI
  （`VideoProCommands.swift:456,2104`、`MultiTrackEditorView.swift:1115`）。
- MISSING：`exportframes` 0 命中；无图片序列导出核心/服务/UI/命令；`ImageSequenceCore` 只有导入
  （`ImageSequenceCore.swift:3`）。

**设计契约**：
- 纯逻辑 `FrameSequenceExportCore`（Foundation-only，进 harness）：
  - `Format { png, jpg }`；`MaxWidth { source, w320, w480, w640, w960, w1280, w1920 }`（或整数
    校验：source 或 320…1920 的 160 倍数? 直接枚举更安全）；
  - `Plan { format, start, end, fps, maxWidth, frameCount, width?, height? 动态由采样时定? }`；
    `plan(rangeStart:rangeEnd:timelineDuration:fps:maxWidth:format:)`：范围夹到 [0,duration]，
    start<end，时长 ≤120s，fps 1–60（默认 12），frameCount ≤1800，超限拒绝（不静默截断）；
  - `frameTimes(plan:) -> [Double]`（含首不含尾）；`fileName(prefix:index:)`（1-based
    `prefix_00001.png`；prefix 消毒：保留字母数字/._-，去路径字符，空→`frame`，最大 64）；
    `validateDestination(path, existingEntries:)`（不存在=可创建；存在且非空=拒绝；只允许目录）；
    `scaledSize(width:height:maxWidth)`（source 原尺寸，否则按宽等比只缩不放? 允许放大? 保持
    "maxWidth" 语义：只缩不放；若指定宽度小于源才缩；同 VideoPro 动画语义）。
- `FrameSequenceExporter`（nonisolated async）：复用从 `VideoAnimationExporter` 抽出的
  `TimelineFrameSampler`（同一条 `composed(for:)` 合成、同 `AVAssetImageGenerator` +
  videoComposition、同 renderSize/宽度归一化），逐帧生成 CGImage；PNG 用
  `AnimationImageWriter.writePNG`；JPEG 用 `NSBitmapImageRep`/CGImageDestination quality 0.5…1
  （默认 0.9）；按序号写文件；支持取消（Task cancellation）与进度回调；失败/取消清理本次已写文件
  （不删用户已有文件——目标目录一开始要求空）；成功后返回 `Result { directory, prefix, format,
  frames, width, height, start, end, fps }`；不修改工程/片段；无音频。
- 命令/桥/工具：VideoPro 命令 `exportframes {directory, prefix?, start?, end?, fps?, format?:png|jpg,
  quality?, maxWidth?:source|320|480|640|960|1280|1920}`；`actionNames`、`editVideoPro` 工具描述、
  桥 `POST /video/edit` ep 描述三处同步（`video-pro-actions.py` 闸门）；
  `VideoProCommands` 同步执行并进 Jobs 台账（`.media`，detail `PNG · 12fps · 480px · 48 frames`）。
- UI：导出菜单「Export Frame Sequence…」→ `FrameSequenceSheet`：范围（默认整条）、fps Stepper
  （1–60，默认 12）、格式 Picker PNG/JPEG（JPEG 时 quality 滑杆）、最大宽度 Picker（Source/320/
  480/640/960/1280/1920）、前缀 TextField（默认工程名消毒）、目标目录选择（NSOpenPanel 选目录；
  校验空目录提示）；进度条/取消；完成后显示帧数/目录并在 Finder 显示；AX ids；错误文案三语。
  `Export Animation…` 与 `Export Frame Sequence…` 共用范围校验帮助纯逻辑（内部可复用）。

**实现拆解**：
1. 抽出 `TimelineFrameSampler`（`VideoAnimationExporter` 改用它，行为不变，回归 `video-animation-export` 16/16）。
2. `FrameSequenceExportCore.swift`（harness +12）、`FrameSequenceExporter.swift`、`FrameSequenceSheet.swift`。
3. `VideoProCommands` `exportframes` + actionNames + 工具/桥描述；`MultiTrackEditorView` 菜单/sheet；
   Jobs 台账；localization/AX。
4. `tests/video-frame-export-e2e.py` + `targeted.json` 登记 `video-frame-export`；快照
   `videoframes`（`FrameSequenceSheet` 夹具）。

**验收矩阵**：
- harness +12：默认计划（12fps/整条/PNG/source）；范围夹取；空时间线/start≥end 拒绝；>120s
  拒绝；fps 0/61 拒绝；>1800 帧拒绝；帧时间含首不含尾；文件名 1-based/prefix 消毒/扩展名；
  目标目录存在且非空拒绝/不存在允许；maxWidth 枚举与缩放只缩不放；JPEG quality 夹取。
- E2E `video-frame-export` 14：4 秒测试片 → `exportframes` 1 秒 5fps 480px PNG → 目录 5 个
  `frame_00001.png…`，PNG 尺寸 480×270、可解码非空；JPEG 同样帧数/尺寸且文件可被 ImageIO 读；
  fps/宽度影响帧数/尺寸；范围夹取（start=-1,end=99）；调色片段导出不崩；非空目录被拒；
  非法参数（fps/格式/宽度/空目录）返回 error 且不落文件；导出不改工程片段/时长；取消/失败清理
  （可用非法目标目录触发）；UI 弹层离屏快照；`video-pro-actions` 静态闸门；回归
  `video-animation-export` 16/16。

**风险与回退**：长时间线/多轨渲染耗时——上限 120s/1800 帧 + 取消；目标目录原子性（先要求空目录，
失败清理新写文件）；JPEG 质量/尺寸只影响输出不改工程；PNG 空间大（上限兜底）；回退 = 移除命令/
菜单（抽出的 sampler 保留给动画导出，原路径不变）。

**依赖与顺序**：批 C；依赖 v0.9.25 的 `TimelineFrameSampler` 抽取（在 ⑤-1 首步完成）；
回归锁住 GIF/APNG。

---

## ⑥ ImagePro

### ⑥-1 帧序列编辑器：排序 / 复制 / 删除 / 单帧延时（P2）

**用户场景**：从聊天保存的动图导入为帧序列后，用户想删掉多余的帧、把某帧复制成停留更久、调整
顺序，或给每帧单独设延时；现在「Frame Animation」弹层只能选格式/顺序/统一时长/是否用源延时，
没有逐帧列表，也没有排序/删帧/改单帧延时；撤销也恢复不了序列（`Snapshot` 没存）。

**现状依据（MISSING / PARTIAL）**：
- EXISTS：`frameSequence`/`frameDelays` 状态与导入（`ImageEditorDocument.swift:75-79,296-317`）；
  导出按 `frameSequence` 与 `frameDelays`（`FrameAnimationExport.swift:54-141`）；
  `FrameAnimationSheet` 只有格式/顺序/时长/循环/Use source timing（`FrameAnimationSheet.swift:6-120`）；
  `ImageEditorCommands.swift:1299-1330` `exportanimation`；`ImageEditorDocument.reorderLayers`
  只重排图层不碰 frameSequence（`:1238`）；`Snapshot` 字段（`:138-148`）不含 frameSequence/frameDelays。
- MISSING：帧列表/移动/复制/删除/单帧延时编辑/预览/重置；撤销恢复序列；桥 `frames` op。

**设计契约**：
- 模型与文档方法（`ImageEditorDocument`）：
  - `Snapshot` 增 `frameSequence: [UUID]?`、`frameDelays: [Double]?`（Optional，旧解码安全），
    `pushHistory` 捕获、`restore` 恢复；
  - 方法（全部 `pushHistory` 一次可撤销，max 120 帧）：
    - `moveFrame(from:to:)`（重排 `frameSequence` 与 `frameDelays` 同步；图层顺序不变）；
    - `deleteFrame(at:)`（从序列与 delays 移出；图层保留）；
    - `duplicateFrame(at:)`（复制该层位图与元数据为新 layer/bitmap，插到其后；延迟复制；
      超 120 拒绝）；
    - `setFrameDelay(at:seconds:)`（0.02…10；`frameDelays` 若为 nil 先展开为 count 个当前
      统一时长再改；长度与序列对齐）；
    - `resetFrameDelays()`（清空 frameDelays，回到统一/源 modal 默认）；
    - `frameList()` 返回 `[Frame]`（id/name/delay/visible?）。
  - 非帧序列文档（frameSequence nil）按当前可见像素层惰性构造只读列表？为了编辑器通用性：
    对无 `frameSequence` 的文档，允许按钮把当前可见层初始化为帧序列（`initFrameSequence()`），
    或列表直接展示可见层但编辑首个操作时建立 frameSequence；计划：编辑器只对已有 frameSequence
    开放（动图导入/显式构建），导出仍兼容无序列文档。
- 纯逻辑 `FrameSequenceEditCore`（Foundation-only，进 harness）：
  - `Frame { id: UUID, name: String, delay: Double? }`
  - `move(_ frames:, from:, to:) -> [Frame]?`；`remove(_:at:)`；`duplicate(_:at:)`；
    `setDelay(_:at:seconds:)`（nil→展开统一默认）；`resetDelays(_:)`；`delaysAligned(_:count:)`；
    `validate(frames:)`（1…120，delay 0.02…10，ID 唯一）；`previewPlan(frames:loop:)`。
- UI `FrameSequenceSheet`（从导出菜单/图像菜单「Edit Frame Sequence…」打开）：
  - 左侧/列表：每帧缩略图（`document.frameComposite(layerID:)` 缩放）、序号、名称、延时
    Stepper/TextField（0.02–10s）、上移/下移、复制、删除；底部 Reset Timing、Play/Stop 预览
    （Timer 按每帧延时切 `previewIndex` 展示缩略大图）、Done；超过 120 帧禁用复制并提示；
    空序列禁止删最后一帧；AX ids `image.frames.sheet/frame.*/moveUp/moveDown/dup/delete/delay/
    reset/play`；保存/reset 即时更新文档（可撤销）；
  - 导出弹层 `FrameAnimationSheet` 在存在 `frameDelays` 时仍显示 Use source timing（已改过的
    延时同样生效）；无序列时行为不变。
- 桥：`image/edit` 新增 `action:"frames"`：`op:"list"` 返回帧列表+delays+count；`op:"move"
  {from,to}`、`op:"delete" {index}`、`op:"duplicate" {index}`、`op:"delay" {index,seconds}`、
  `op:"reset"`；返回 `{ok, frames:[{id,name,delay}], frameDelays, count}`；`image` 工具描述更新
  （action/op 清单），桥 `ep` 更新。

**实现拆解**：`FrameSequenceEditCore.swift`（harness +10）；`ImageEditorDocument` Snapshot/方法与
`ImageEditorCommands` `frames` op；`FrameSequenceSheet.swift` + 导出菜单入口 + 快照
`imageframes`；`tests/image-frame-edit-e2e.py` + targeted；本地化/AX；回归 `image-animated-import`
12/12、`image-animation` 9/9。

**验收矩阵**：
- harness +10：move 前后/越界；delete 保留其他帧；duplicate 插到其后/上限 120；delay 从
  nil 展开/夹取/非法；reset；validate 120/121/重复 ID/延时越界；delays 对齐；空帧拒绝；move
  同时重排 delay；文件名/预览计划稳定。
- E2E `image-frame-edit` 12：导入 3 帧（延时 0.05/0.2/0.05）→ `frames list` 3 帧 → move 0→2
  后 frameDelays 同步重排 → duplicate 后 4 帧且新帧延时复制 → delay 改 1.0 → exportanimation
  GIF 读回顺序/延时对应 → delete 后 2 帧 → reset 清空 → undo 恢复序列与延时 → 超 120 帧拒绝 →
  非序列普通图报错或空 → 快照；导出回归 `image-animated-import` 12/12、`image-animation` 9/9。

**风险与回退**：撤销快照内存增大（序列最多 120 个 ID/延时，可忽略）；删除只动序列不动图层避免
数据丢失；复制图层位图复用同一 CGImage（不可变，安全）；旧工程缺键安全；回退 = 隐藏「Edit Frame
Sequence…」/frames 命令，导出逻辑未变（仍读序列与延时）。

**依赖与顺序**：批 C（在 ⑥-2 v0.9.25 已落地的 frameDelays 之上）；与 ⑤-1 可并行。

---

## ⑦ 办公能力

### ⑦-1 XLSX 大表支持（20,000 行，P2）

**用户场景**：用户导出的订单/日志型 xlsx 常有 6k–15k 行；现在查看器硬截断 5,000 行（
`SpreadsheetViewerView.swift:183`），并且第 5,001 行起看不到、编辑/筛选不完整，很多表直接
打不开全貌。希望把可编辑上限提到 20,000 行，xlsx 保存继续按格补丁保留未载入尾部；CSV/TSV
超过上限仍只读并阻止覆盖，避免数据丢失。

**现状依据（PARTIAL / MISSING）**：
- EXISTS：查看器 LazyVStack 渲染（`SpreadsheetViewerView.swift` 已有虚拟化行）、行上限 5,000
  （`:182-185,210,306-310`）、`SpreadsheetBuffer` 编辑缓冲、xlsx 按格补丁保存保留未载入行
  （`:223-275`）、`SpreadsheetReader.readXLSX/readCSV` maxRows 参数（`SpreadsheetReader.swift:45,72`）、
  `parseSheet` rowCap（`:310-316`）。
- MISSING：20,000 行上限、统一的 `SpreadsheetLimitsCore` 常量/只读判定、大表性能验证与真实
  6k+ 行 E2E；当前上限散落在 4 处硬编码 `5_000`。

**设计契约**：
- 纯逻辑 `SpreadsheetLimitsCore`（Foundation-only，进 harness）：
  - `static let viewerMaxRows = 20_000`、`viewerMaxCols = 100`、`maxDisplayFormatCells = 1_000_000`；
  - `rowCapHit(rowCount: Int, maxRows: Int = viewerMaxRows) -> Bool`；`columnCapHit`；
  - `savePolicy(isXLSX: Bool, rowCapHit: Bool, columnCapHit: Bool) -> SavePolicy { .allowed,
    .blockedCSVOverflow, .blockedColumnOverflow }`：
    - xlsx：永远 .allowed（按格补丁保留未载入尾部；公式/结构约束照旧）；
    - CSV/TSV：超行/超列 → 对应 blocked（提示"表格超过可编辑视图上限，为避免数据丢失阻止保存"）。
  - `readLimits(isXLSX:)` / `statusMessage` 文案键。
- 查看器/读取接线：
  - `SpreadsheetViewerView` 4 处 5_000 → `SpreadsheetLimitsCore.viewerMaxRows`；rowCapHit/columnCapHit
    用核心判定；状态条显示「Showing 20,000 of N rows（xlsx 保存保留其余 / CSV 只读）」；
  - `SpreadsheetReader.readXLSX/readCSV` 调用方传 20_000；`parseSheet` 默认 rowCap 提到 20_000
    （或明确由 readXLSX 传 `maxRows+1`，确保 20,000 行后能检测截断）；`displayRows` 仍只在
    `cellCount ≤ 1M` 时展开，超过回退原始值（已有 guard 沿用）；
  - 性能：10,000×10 xlsx 载入 <3s（本机 Debug 基线记录在规划稿/测试 limit 内），20,001 行正确
    截断并显示提示；内存峰值目标 <500MB。
- 桥/状态：`GET /spreadsheet` 已有 maxRows/maxCols 参数；新增 reviewer 可观测状态字段？查看器
  状态通过 UI 快照/桥？既有 `xlsx-structure-e2e` 等走桥 + UI？本项 E2E 可通过 UI 快照/AX 或桥
  `GET /spreadsheet` + 文件回读验证；不新增端点。

**实现拆解**：`SpreadsheetLimitsCore.swift`（harness +8）；`SpreadsheetViewerView` 常量/文案/状态条；
`SpreadsheetReader` 默认/参数；`tests/xlsx-large-sheet-e2e.py`（Python 生成 6,000×5 xlsx，走
`/open-file`/查看器状态或桥读 + 保存补丁验证尾部保留 + 20,001 行截断提示）+
`targeted.json` 登记 `xlsx-large-sheet`；本地化。

**验收矩阵**：
- harness +8：常量 20k/100/1M；rowCapHit 19,999/20,000/20,001；columnCapHit；savePolicy xlsx
  永远 allowed、CSV 超行/超列 blocked、正常 allowed；status 文案键；limits 参数透传；displayRows
  上限 guard；trim 边界。
- E2E `xlsx-large-sheet` 12：生成 6,000 行 × 5 列 xlsx → 打开查看器显示 6,000 行（不再截断）
  → 跳到最后一行/筛选 → 编辑某单元格保存 → `.bak`、`unzip -t`、回读第 6,000 行与新增值、
  第 1 行保留、样式/公式/行号保留 → 20,001 行 fixture 显示截断提示且 xlsx 保存不破坏未载入行
  → CSV 20,001 行保存被阻止且提示 → 载入 10k 行耗时预算内 → 快照/状态条文字。
- 回归：`spreadsheet-writeback`、`spreadsheet-format`、`xlsx-structure`、`xlsx-conditional`、
  `xlsx-chart`。

**风险与回退**：内存/卡顿——20k 行×最多 100 列 + displayRows 1M 上限；如需更保守可退 10,000
并记录；CSV 无原 XML 只能阻止覆盖保存（既有安全策略延续）；xlsx 公式/共享公式只读约束不变；
回退 = 常量降回 5,000（纯逻辑一处改）。

**依赖与顺序**：批 C；独立于 ⑤/⑥；测试 fixture 用 Python 生成避免依赖 Excel。

---

## 可选轨道

### ⑩ DPP 持续完善（本版无核心变更）

- **盘点（2026-12-15）**：一期/二期/三期核心（协议解析、四形态抽取、pageAction、事件驱动、
  审批/逐动作 deny、Studio 适配包编辑/视图试跑、验签/信任表、更新检查、下载规则、表单字段
  类型校验 `FormFillPlan.validationErrors`、桥 `/dpp/*`）均在；v0.9.25 刚做状态勘误。
- **本版结论**：无协议/核心变更，不占七主题配额；只做一次状态核对（确认
  `DPP-IMPLEMENTATION-STATUS.md` 无新过期项；`DPP-PROTOCOL.md` 保持 normative）。
- **候补**：DPP Studio 动作试跑（对选中 action 在当前页 dry-run/执行并显示步骤结果，需明确
  副作用与审批提示；M–L，留下一版）。

### ⑪ Website 发版日清单

- 每次 tag 当天：`release.sh` 自动同步 zh/en 版本号、llms.txt、sitemap 首页 lastmod；人工/脚本
  复核下载包文件名/大小/SHA256SUMS 与 Release 一致；What's New 0.9.26 亮点≥3 条与
  `WhatsNewCatalog` 对齐（中文+英文页）；FAQ JSON-LD 用 `tools/check_faq_sync.py`；产品页新
  特性截图（工作流 2.1/任务条件/通知历史/视频帧导出/帧序列编辑）选 1–2 张；线上 URL 复核版本号
  与下载 HEAD/SHA。
- 季度 SEO/可访问性巡检若到期一并做（本版不强制）。部署仍是手工步。

### ⑫ desire-tools：Rust `.xps` / `.oxps` 提取（P2）

**用户场景**：Windows 打印/WPS 导出的 `.xps`/`.oxps` 固定文档交给 Agent `readDocument` 现在
报不支持；希望只读提取每页文字（不执行任何内容、不写文件）。

**现状依据（MISSING）**：`crates/ext/extract/src/lib.rs:92-112` 的扩展分发只有 xlsx/docx/pptx/
odt/odp/odg/rtf/epub/html/mhtml/csv/eml/emlx/msg/mbox/srt/vtt/ass/ssa/ipynb/ics/vcf；无 xps/oxps
（grep 0 命中）；Swift `DocumentText.supportedExtensions`（`DocumentText.swift:10`）与
`readDocument` 路由同样未列。

**设计契约**：
- Rust `extract`：`xps(file) -> (text, pageCount)`：
  - XPS 是 ZIP 容器：读 `FixedDocumentSequence.fdseq`（命名空间 opc；用现有 quick-xml 解析
    `DocumentReference/@Source`，路径相对 `FixedDocumentSequence.fdseq` 或包根，做 `../` 归一）、
    逐个 `.fdoc` 的 `PageContent/@Source`、再读对应 `.fpage`；
  - 每页按 XML 顺序抽 `<Glyphs UnicodeString="...">` 的 UnicodeString（XML 属性反转义；空/缺失
    忽略），补 `text:p` 风格换行（Glyphs 之间按 `Origin`/`AdvanceWidths`? 不做版面推断，逐
    Glyphs 拼文本，`BidiLevel` 忽略）；页间输出 `## Page N`；只读包内上述 XML，不读媒体/不执行
    宏/不联网；坏包/缺 fdseq 返回明确 `ExtError::Failed`；`.oxps` 同 XPS 容器；
  - 分发：`"xps" | "oxps" => ("xps", xps(file)?.0, None, pages as usize?...)`；结果额外字段
    `pageCount`（与现有 `slideCount` 分开，不混用）；summary/unsupported 列表更新。
  - Rust 单测（+2）：多页 fdseq→fdoc→fpage 抽取顺序/属性反转义/缺失页容错；坏包报错；不读其他
    部件（放 `secret.txt` 不含入）。
- Swift：`DocumentText.supportedExtensions` 加 `xps`/`oxps`；`readDocument` 的 sidecar 分支加入
  返回 `Document text (xps/oxps, name)` + 文本 + `Pages: N`；工具描述列格式；`sidecar-e2e.py`
  加桥级断言（构造最小 xps zip → kind=xps/pageCount/text/不含 secret）；`cargo fmt/clippy/test`。
- 推送 Rust 改动后按规矩扫 `gh run list` 确认 CI（clippy）绿（发版闸门默认不含 clippy）。

**验收矩阵**：Rust crate 测试 41→43；`sidecar-e2e` 60→62（xps/oxps 抽文与 kind/pageCount）；
`readDocument` 路由（可加桥/E2E 断言）；`check-routes`/工具夹具（若工具描述只改 readDocument
描述不新增工具则无需 fixture 计数变化）；坏包/加密/空页错误文案。

**风险与回退**：XPS 内部路径大小写/`../` 归一——用标准 path 归一且限包内；Glyphs 字符串可能
含多行/控制字符——清洗/截断沿用 extract 通用规则；只读 content XML 不碰外部实体（quick-xml
不解析 DTD/实体）；回退 = 移除分支（不认识扩展名报 unsupported）。

**依赖与顺序**：批 D（最后）；独立于 UI，Rust 构建/测试成本低。

---

## 贯穿 ⑧ 可靠性与质量 / ⑨ 可发现性

- **纯逻辑进 harness**：新增 `ReaderTypographyCore`、`WorkspaceSearchCore`、`WorkflowFlowCore`、
  `TaskConditionCore`、`NotificationHistoryCore`、`FrameSequenceExportCore`、
  `FrameSequenceEditCore`、`SpreadsheetLimitsCore` 全部 Foundation-only，SOURCES 同步；旧快照/
  旧偏好/旧工程缺键安全（Optional + 默认）。
- **定向 E2E**：每项新 area 进 `tests/targeted.json`；新增 E94/E95 登记 `agent-eval.py` +
  `check-eval-registry`；`tests/fixtures/tool-names.txt` 刷新（新 `searchFiles` 等），
  `video-pro-actions.py` 三处同步 `exportframes`；桥端点 `ep(...)` 与 `tests/check-routes.py`。
- **本地化/无障碍**：所有新 UI 三语（`Localizable.xcstrings`），AX ids；离屏快照：
  `workflowedit`（带块）、`videoanimation`/新 `videoframes`、`notificationhistory`、`imageframes`。
- **文档**：`BRIDGE.md` 新端点速查（`/workspace/search`、`/reader/settings`、`/agent/tasks/conditions/test`、
  `/notifications/history*`、`/video/edit exportframes`、`/image/edit frames`、`/workflow/edit`
  新 kind）；`OFFICE-SUPPORT.md` XLSX 20k 边界；`AGENT-HISTORY.md` v0.9.26；`ROADMAP.md` 行；
  规划稿状态回填；DPP 状态核对；Website 清单。
- **发版闸门**：遵循 2026-12-13 收窄口径——`scripts/release-gates.sh 0.9.26` 默认 Release 增量
  零警告 + Release 冒烟 48+ 项；本版改了工作流回放/任务触发路径 → 可按需点名 `--only 190` /
  `agentEval`（视改动面定；功能项验收在落地时完成并记入本稿）；不发版前不跑全量 190（按需）。
  Rust 改动由 `release.sh` 的 `scripts/check-rust.sh` 覆盖，推送后看 CI clippy。

---

## 统一验证矩阵

| 项 | 纯逻辑 harness | 定向 E2E | 评估/其他 | 回归 |
|---|---|---|---|---|
| ③-1 工作流 2.1（旗舰） | `WorkflowFlowCore` +18 | `workflow-flow` 16 | E95 | `workflow-assert` 17/17、`workflow-edit` |
| ②-1 searchFiles | `WorkspaceSearchCore` +12 | `workspace-search` 12 | E94 | 工具夹具/路由、readFile |
| ④-1 任务条件 | `TaskConditionCore` +14 | `task-conditions` 14 | — | `webhook-trigger` 14/14、`task-triggers` |
| ⑤-1 视频帧导出 | `FrameSequenceExportCore` +12 | `video-frame-export` 14 | 快照 `videoframes` | `video-animation-export` 16/16 |
| ⑦-1 XLSX 大表 | `SpreadsheetLimitsCore` +8 | `xlsx-large-sheet` 12 | 性能预算 | `spreadsheet-writeback`、`xlsx-structure`、`xlsx-conditional` |
| ④-2 通知历史 | `NotificationHistoryCore` +10 | `notification-history` 12 | 快照 | 通知 policy/收件箱 |
| ⑥-1 帧序列编辑 | `FrameSequenceEditCore` +10 | `image-frame-edit` 12 | 快照 `imageframes` | `image-animated-import` 12/12、`image-animation` 9/9 |
| ①-1 阅读排版 | `ReaderTypographyCore` +10 | `reader-typography` 12 | — | `reader` 现有 |
| ⑫-1 Rust xps | crate 41→43 | `sidecar` 60→62 | `readDocument` 路由 | `check-rust.sh` |
| 静态 | harness 全绿（本地化/格式/评估登记/动作表/工具夹具/约定/定向登记/路由） | — | 最终 Debug 零警告 | — |

---

## 批次与依赖

- **批 A（P0，先做）**：③-1 工作流 2.1 旗舰（模型+核心+回放+编辑器+桥+E2E）→ ②-1 `searchFiles`
  （纯逻辑/工具/桥/E94）。两项相互独立，③-1 优先合入。
- **批 B（P1）**：④-1 任务条件表达式 → ④-2 通知历史中心 → ①-1 阅读排版；可并行拆分提交。
- **批 C（P1/P2）**：⑤-1 视频帧序列导出（先抽 `TimelineFrameSampler`，回归动画导出）→ ⑥-1 帧
  序列编辑器 → ⑦-1 XLSX 大表。
- **批 D（可选轨）**：⑫-1 Rust `.xps/.oxps` → ⑩ DPP 状态核对 + ⑪ Website 清单 →
  ⑨ 收口（What's New 0.9.26 ≥3 条三语、CHANGELOG、ROADMAP/规划稿/BRIDGE/OFFICE/AGENT-HISTORY、
  本地化/静态闸门/最终 Debug 零警告）。
- 每个条目独立 commit（开发期只提交 `feat/v0.9.26`，不推送）；发版按 `VERSION-PLANNING §5`：
  合并 `origin/main` → ff `main` → `scripts/release-gates.sh 0.9.26` → 提交回执 →
  `scripts/release.sh 0.9.26`（仅在用户明确说「发」后）。

---

## 发版闸门（按 2026-12-13 口径）

- **功能项验收在落地时完成**：只跑自己的定向检查 + harness，数字记进本稿。
- **调度前**：`scripts/release-gates.sh 0.9.26`（Release 增量零警告 + 冒烟，全自动）→ 回执提交；
  `release.sh` 未见有效回执拒绝调度。
- **按需闸门**：本版改了工作流回放路径（③-1）、任务触发路径（④-1）、通知 store（④-2）→ 视
  改动面点名 `--only 190,agentEval`；未动 WebView 创建/页面生命周期 → perf 默认 not_run + 原因。
- harness / Rust（fmt + clippy + 测试）/ What's New 由 `release.sh` 自带；本地化
  `check-localization-coverage.py` 在收口时必跑。
- Website 发版日清单（⑪）在发版当天逐项核；DPP 文档核对（⑩）随收口提交。
- 只在用户说「发」之后调度；runner 固定 `xcode-27`；`gh` 用 `/opt/homebrew/bin`；不管道 watch。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- agent-eval（E..）/定向 E2E（逐区数字）：
- 190 / 冒烟 / perf（回执逐项；`not_run` 的写原因）：
- clean build：
- 未跑项与原因：
- 裁剪项与原因：
- Website 清单与部署：

---

## 附：候补池（本版不做，下一版从这里取）

> 2026-12-15 用类型名 / API 名 / 字符串三种写法 grep 复核；取用时仍要重新核对行号。
> 已剔除的「看起来缺、实际已存在」见 §0.3。

| 候选 | 状态 | 证据 | 量级 |
|---|---|---|---|
| 纯文本缩放（只放大文字） | MISSING | 只有 pageZoom + minFontSize（`Settings.swift`/`TabManager.swift`）；WebKit 无 textZoom | M |
| 应用内评估运行器 | PARTIAL | 只有夹具导出；运行器在 `tests/agent-eval.py` | M |
| 会话归档浏览/恢复页 | PARTIAL | 归档只在搜索预览（`AgentPanel.swift:1316-1344`）与 `readConversation` 标记 | M |
| 动图 WebP 写出 | 平台限制 | ImageIO 无目标类型（`FrameAnimationCore.swift:15-16`）；ffmpeg 需另验证帧时序 | M–L |
| 内容识别填充升级（PatchMatch） | PARTIAL | 相邻矩形克隆（`ImageEditorRaster.swift:1484-1505`） | L |
| PDF 图像/版面级对比 | PARTIAL | v0.9.25 只做文本级（`PDFCompareCore.swift`） | L |
| PDF 内容流级涂黑 | PARTIAL | 整页栅格化（`PDFSecurity.swift:82-113`） | L–XL |
| DOCX 域代码 / 文本框编辑 | PARTIAL | `DocxParagraphCore.swift:7-48`/`:102-118` 明确只读 | M–L |
| PPTX 批注编辑 | MISSING | 读取/编辑只有文本/表格/图片/结构（`PresentationViewerView`/`PptxTextPatcher`） | M |
| 表格 50k+ 流式只读 / 超大表 | PARTIAL | 本版到 20k（`SpreadsheetLimitsCore` 计划） | L |
| 视频去隔行 | MISSING | SDK 无公开 deinterlace CI 滤镜（前版核实） | M |
| 视频防抖 | SPIKE 未过 | 估计器不可靠；已知轨迹 74.9% | L（重做） |
| 嵌套序列 / 10-bit HDR | MISSING | `TimelineCore` 无字段 | XL / M–L |
| 白板自由画布 | MISSING | 有序块列表（`WhiteboardSpec.swift:4-10`） | L |
| 扩展商店 / 真 Service Worker | PARTIAL | 本地导入 + 常驻 webview | XL / L |
| 剪贴板触发 | 不排 | macOS 15+ 程序读剪贴板会弹粘贴确认 | S + 设计 |
| DPP Studio 动作试跑 | MISSING | Studio 只试跑 view 抽取（`DPPStudioSheet.swift:675-742`）；动作有副作用需审批设计 | M–L |
| 阅读自定义配色 / 朗读扩展 | PARTIAL | `ReaderSettings.Theme` 固定 4 档（`ReaderSettings.swift:10-15`）；`ReaderSpeechService` 已有 | S–M |
| 跨标签工作流 / 工作流变量 | MISSING | Workflow Player 只在单 webView 顺序执行（`WorkflowPlayer.swift:45-66`） | M |
| 本版已排 | ③-1/②-1/④-1/④-2/⑤-1/⑥-1/⑦-1/①-1/⑫-1 | 见上 | — |


---

## 附：v0.9.26 发版记录（2026-12-15）

- 分支/提交：`feat/v0.9.26`（批 A `045c7421`、批 B `95432db0`、批 C/D `6177798c`、计划状态 `b40de93b`）→ main 回执 `6a09de0e` → 独立 `release/v0.9.26`（`4cad4f80` bash 3.2 全角变量修复、`1fc728b3` 回执失效范围收窄、发版提交 `e28354a0`）。
- 发版提交/构建号：`e28354a0` / 构建 **667**。
- 云端 run：`49508815278` —— Preflight、Rust quality gate、Build arm64、Build x86_64、Create tag and publish 全 success（约 97 分钟），tag `v0.9.26` 由云端在已验证 SHA 创建。
- tag/资产/SHA-256：tag `v0.9.26` → `e28354a0`；Release 资产 `Desire-v0.9.26-macos-arm64.zip`（69 MB，sha256 `063bb3f9…`）、`x86_64.zip`（72 MB，`350ffa99…`）、两份 `v0.9.25→v0.9.26` delta zip（`d43373d4…`/`7696a2b2…`）与 `SHASUMS256.txt` 一致；`release/v0.9.26` 已 ff 进 main 并合入 `feat/v0.9.27`。
- harness：7534 项 0 失败；Rust quality gate 通过；定向 E2E 记录见本稿验证矩阵。
- 未跑项：Release 资产 `ditto -x -k` + codesign 实机解包核对因网络下载过慢未完成（资产 SHA 与 SHASUMS/云端 digest 已一致）；Website 发版日清单待改版当天执行。
