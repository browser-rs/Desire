# v0.8.91 规划稿（2026-12-04）—— 页面到成片：截得全 · 贴得住 · 讲得出 · 把欠的补齐

> **主题叙事**：0.8.85–0.8.90 连续六版把 ImagePro 与 VideoPro 做成了专业工具
> （57 个修图动作、49 个剪辑命令、配方与离线渲染），但创作链的**前半段**还是
> 老样子：截图只有"整屏框选"一种捕获、结果只有"存/复制"两个去向；菜单里的
> "Full-Page Screenshot"存下来的其实是 PDF；白板导出的 PNG 要自己去找地方打开。
> 三个点名过的模块久未动——截图（11-10 以来 1 次提交）、白板（10-15 以来
> 5 次）、悬浮球（10-20 以来 4 次）。编辑器做出来的能力，接不进
> "页面 → 素材 → 作品"这条链。另一头是欠账：0.8.84 计划的 E41–E44、0.8.88 计划的
> E52–E55 都不在评估登记表里，版本索引却按"已交付"写着；200MP 分块渲染自
> 0.8.88 起两次顺延后无人认领；Safe Browsing 连续四版"下一版评估"。
>
> 本版两件事：**把链路接上**（整页长图 / 窗口捕获 / 贴图 / GIF → 白板与两个
> 编辑器 → 一句话"做成讲解视频"）与**把欠的补齐**（评估补洞 + 登记自检、
> 旁路记账、大图护栏、Safe Browsing 给结论）。
>
> **规模**：17 件（Track A 四主题 13 + Track B 收口 4），五批实施（批 1 = 探针）。
>
> **规划前核实（HEAD `16c7e1fd`，v0.8.90 已发版，tag 已在远端）**——以下
> **已存在，不重做**（路径相对 `apps/macos/Desire/`）：
> - **截图**：区域框选 + 9 种标注（`Features/Screenshot/Screenshot.swift:13-22`）、
>   OCR（文本/表格/翻译，`ScreenshotOverlay.swift:279-353`）、网页分享卡
>   （`ScreenshotOverlayView.swift:700-716`）、保存后自动在当前标签打开
>   （`BrowsingActions.swift:303-307`）、**整页 PDF**（`captureFullPage`，
>   `BrowsingActions.swift:355-372`）与整页 PDF 入书架（`:392` 起）。
> - **白板**：PNG / PDF / HTML / .board 导出俱全（`WhiteboardPanel.swift:422-449`、
>   `578-604`）、模板、读板与单块编辑、图库。
> - **VideoPro**：图片片段 `addimage`（Ken Burns / 转场 / 标题动画 / 配方 / LUFS，
>   v0.8.89–90）；SRT/VTT 导入成文字片段与 `exportsubtitles`
>   （`VideoProCommands.swift:246`、`258`）；**文字已烧录进导出**
>   （`VideoEditorStore.swift:1714-1917` 的 `textClipVideo` / `writeClipVideo`——
>   `:2503` 那段"暂不进导出"是 0.8.48 的陈旧注释，见 S12）。
> - **ImagePro**：57 个 `editImage` 动作 + `state.capabilities`；仿制/修复/涂抹/
>   液化/透视/内容识别填充都已具备。
> - **Agent**：回合检查点（`TurnCheckpointCore.swift`）、旁路记账主体
>   （`AgentMessage.swift:74` 的 `bypassUsage`）、建议式路由（`RoutingAdvice.swift`）、
>   上下文分层（压缩/预算/转存）、305 个工具定义。
> - **浏览器**：站点级静音与出声图标（`TabAudioControl.swift`、`TabBar.swift:532-536`）、
>   Media 菜单（全部静音 / 取消静音 / 跳到出声标签，`App/AppCommands.swift:249-255`）、
>   工具栏分享按钮（`Toolbar.swift:1242`）、打印（`BrowsingActions.swift:281-293`）、
>   PDF 查看器、密码生成/HIBP/导出、容器与档案隔离、标签工作区/挂起/概览。
> - **朗读**：Reader / PDF 工作台 / 电子书三处实时 TTS
>   （`ReaderSpeechService.swift:11`、`PDFWorkbenchModel.swift:560`、
>   `EbookReaderModel.swift:637`）——**都不落盘**。
>
> **口径纪律**：截图/贴图/GIF 的断言一律从**产物文件**读（PNG/GIF 解码尺寸、
> ffprobe 帧），窗口级行为（置顶、跨 Space、不夺焦点）用 `CGWindowList` 实测；
> TTS 落盘、整页 PNG 上限、Now Playing、选窗命中四个黑箱**最小宿主探针先行**，
> 结论进 AGENTS.md；讲解视频全部确定性验收（假模型只回固定分镜），不用
> "听起来不错"当验收；系统语音属环境依赖（0.8.87 翻译的语言包教训）——装不上就
> 如实写，不把 mock 当真引擎。

## 存量收口（审计实锤，随批 2–5 修）

| # | 缺口 | 证据 | 影响 |
|---|------|------|------|
| S1 | **整页截图名不副实**：菜单叫截图、存的是 PDF；全仓无整页 PNG | `App/AppCommands.swift:284` → `CommandDispatcher.swift:390` → `BrowsingActions.swift:355-372`（`createPDF` + "Save Full Page PDF" 面板）；桥 `fullPageScreenshot` 同为 PDF（`AutomationServer.swift:5634-5649`） | 长图发不出去（社交/文档要 PNG）；菜单文案误导 |
| S2 | **截图只有整屏一种捕获，结果只有存/复制** | `ScreenshotCapture.swift:36`（`SCContentFilter(display:)`）；`ScreenshotResult` 仅 cancelled/saved/copied/failed（`Screenshot.swift:99-105`）；全仓无贴图（"pin/贴图"只命中两个 `.floating` 面板） | 无窗口捕获、无贴图——对照 Snipaste/Shottr/CleanShot 是日常刚需 |
| S3 | **无 GIF 录制** | `WindowRecorder.swift:8-13` 只出 MP4 且只录浏览器窗口；GIF 仅工具箱"视频转 GIF"（`MediaConvertToolView.swift:6`） | 演示动图要两步 |
| S4 | **页面右键只有三组且无兜底** | `PageContextMenu.swift:36-110`：图片/链接/选区三组，其余 `return`；无返回/前进/重载、搜索选中、翻译选中、保存图片为、共享 | 日常右键得回工具栏 |
| S5 | **媒体控制只会"静音"**：无播放/暂停、无媒体键、无 Now Playing | Media 菜单只有三项（`App/AppCommands.swift:249-255`）；0.8.80 计划里的"播放暂停"未交付（`ROADMAP-0.8.80-PLAN.md:78`）；`MPNowPlaying`/媒体键零命中 | 想暂停某个后台标签的声音，只能切过去点 |
| S6 | **评估编号空洞**：E41–E44（0.8.84 计划）、E52–E55（0.8.88 计划）不在 CASES；E32/E33 无定义 | `tests/agent-eval.py:4227-4283`；`ROADMAP-0.8.84-PLAN.md:139-141`、`:246`；`ROADMAP-0.8.88-PLAN.md:101-105`、`:278-280`；E42/E43 的主题已由 `tests/perf-probe.py:82`、`:138-156` 在桥级覆盖，但未登记 | 索引按"已交付"写、文件里没有；修图新能力无 Agent 级回归 |
| S7 | **旁路记账两处漏记** | `ResearchBriefService.swift:298-305`（`collectText` 无 `onUsage`）；`Agent/SelectionAssistService.swift:8` 自述"暂不计入"，四处调用同款（`OCRTranslationModel.swift:23`、`ReaderSummaryModel.swift:37`、`AutomationServer.swift:2446`、`:12049`） | 研究简报/划词总结的 token 不进成本 |
| S8 | **工具目录计数漂移** | `AgentToolCatalog.swift:5` 写"已 283 个"；`BrowserToolProvider+Definitions.swift` 实有 305 个 `AgentToolDef(`；无断言 | 文档失真（上一次是 106 漏了 76） |
| S9 | **无旁白落盘、无自动字幕** | 三处 TTS 均为实时播放；VideoPro 字幕只能导入外部 SRT（`VideoProCommands.swift:246`）；全仓无 `import Speech` | 讲解类视频做不了 |
| S10 | **素材互通断链** | 截图→白板只有 OCR 文本 note（`ScreenshotOverlayView.swift:774-778`）；白板导出后无"进编辑器/进时间线"去向；图片右键无"加入 VideoPro" | 六个版本的编辑器成果接不进创作链 |
| S11 | **大图无打开护栏、每笔整图重渲染** | 落笔 `ImageCanvasView.swift:1124-1156` → `ImageEditorRaster.swift:410` → `ImageEditorDocument.swift:1145`；只有草稿降频按 50MP 分档（`ImageEditorSession.swift:765`）；200MP RSS 峰值 8.7GB（v0.8.88 实测） | 超大图有 OOM 风险 |
| S12 | **陈旧注释与死配置** | `VideoEditorStore.swift:2503-2508`（"文字暂不进导出"已不成立）；`ResponsiveConfig.swift:16` + `ThrottlePreset.swift`（`networkThrottle` 存而不用、无 UI 引用） | 误导排查与审计（本次审计即被带偏一次） |
| S13 | **Safe Browsing 连续四版"下一版评估"** | `ROADMAP-0.8.82-PLAN.md:231`、`ROADMAP-0.8.83-PLAN.md:193-194`；全仓零实现 | 长期悬而未决 |

## Track A — 四主题（13 件）

### ① 浏览器基础（截图与日常，6 件）

**1. 整页截图（PNG 长图）**（S1，P0）
- **现状依据**：S1。`createPDF` 已被验证能取到整页滚动内容
  （`AutomationServer.swift:5632` 注释），只差"转成图"。
- **增量**：
  - `FullPageCapture`：`createPDF` → PDFKit 按 2× 渲染位图 → PNG。上限策略抽成
    纯函数 `LongImagePolicy`（进 harness）：高度 >20000px 先降到 1×、仍超限则
    **分段多张**（`-01/-02`），不静默截断。
  - 菜单拆两项：「整页截图（PNG）」与「整页 PDF…」（`captureFullPage` 保留原行为）；
    PNG 保存后走既有"当前标签打开"路径，可继续标注/裁剪/进 ImagePro。
  - 桥 `POST /screenshot/fullpage {index, format}`；Agent `screenshot` 工具加
    `fullPage`（回文件路径 + 尺寸）。
  - 诚实边界：懒加载/无限滚动页只能截到**已加载**内容——截取前后文档高度差
    >5% 时回执标 `truncated: true`。
- **验收**：三屏高、每屏不同色块的 fixture → PNG 高 = 文档高 × scale（±2px），
  三段色块位置与逐屏 `takeSnapshot` 抽样一致（≤2/255）；超长 fixture → 多张且
  总高守恒；两个菜单项产物类型各自正确；错误回执走 `Error:`。

**2. 贴图（Pin）**（S2，P0，旗舰）
- **现状依据**：S2。
- **增量**：
  - 截图工具条新增「贴到屏幕」→ `PinnedImagePanel`：无边框 `NSPanel`
    （`.floating`、`canJoinAllSpaces` + `fullScreenAuxiliary`、不随应用失活隐藏）。
    交互：拖动、滚轮缩放（0.1–8×，以光标为锚）、⌘+滚轮调不透明度、旋转、
    右键菜单（复制/另存/OCR/取色/进白板/在 ImagePro 中编辑/加入 VideoPro/关闭）、
    双击收成边缘小圆点。
  - `PinStore`（Store 层）：列表、位置、缩放、不透明度；**跨重启不恢复**（贴图是
    临时物，启动清空）。来源三类：截图结果、剪贴板图片（快捷键）、图片文件拖入。
  - 桥 `GET /pins`、`POST /pins {create|update|close|closeAll}`、`POST /pins/ocr`；
    OCR 复用 `VisionOCRService`。
- **验收**：桥建 3 张 → `/pins` 3 条且 `CGWindowListCopyWindowInfo` 里 3 个置顶窗；
  缩放 2× 后窗口尺寸 = 2×（±0）；OCR 文本 = fixture 文字；`closeAll` 后窗口数 0；
  全屏 Space 上仍可见（激活后 `CGWindowList` onscreen 实测）；**创建贴图后
  `NSApp.keyWindow` 仍是浏览器主窗**（不打断正在输入的字）。

**3. 窗口捕获**（S2，P1）
- **现状依据**：`ScreenshotCapture.captureScreen` 只按显示器取图；窗口级过滤器
  仅 `WindowRecorder.swift:81` 用于录屏。
- **增量**：`WindowPickerOverlay`——`SCShareableContent` 窗口列表按鼠标位置命中
  （过滤自身 overlay 与最小化窗口）→ 高亮框 → 点击后
  `SCContentFilter(desktopIndependentWindow:)` 去阴影捕获 → 进**现有**截图 overlay
  走标注。截图态按 Space 在"区域 / 窗口"间切换（与系统截图同手感）。
- **验收**：以 Desire 自己的设置窗为目标 → 产物尺寸 = 该窗 frame × scale（±0）、
  四角无桌面像素；窗口列表不包含 overlay 自己；无屏幕录制权限时走既有 TCC 懒请求。

**4. GIF 录制**（S3，P1）
- **现状依据**：S3。
- **增量**：`GIFRecorder`：区域框选 / 窗口（复用件 3 的选窗）→ ScreenCaptureKit 流
  → 10/15/20 fps 档、时长上限 30s、长边封顶 1280 → ImageIO GIF 编码（有 ffmpeg 时
  改走 palettegen 两遍调色，探测路径同 `MediaExporter`）。入口：截图菜单
  「录制 GIF…」+ 悬浮球；产物存下载目录，完成条可复制/拖走。
- **验收**：动画窗口录 3s @10fps → GIF 帧数 30±1、无限循环、ffprobe 可解析；
  取消/超时退出无 `.partial` 残留；无权限时明确报错并给系统设置入口。

**5. 右键菜单补全 + 系统分享**（S4，P1）
- **现状依据**：S4；`NSSharingServicePicker` 目前只在工具栏分享按钮与摘录面板。
- **增量**：
  - 菜单构造抽成纯模型 `PageContextMenuModel.items(for:)`（Foundation，进 harness），
    `PageContextMenu.show` 只负责弹出。
  - 页面空白处（现在直接 `return`）：返回/前进/重新加载、共享…、整页截图（件 1）、
    整页 PDF、打印、检查元素、做成讲解视频（件 12）。
  - 选区：用默认引擎搜索 / 翻译 / 共享…；链接：共享链接… / 在新窗口打开；
    图片：保存图片为… / 共享图片… / 复制图片 / 加入 VideoPro。
  - 所有动作**复用既有函数**（搜索引擎模板、`SelectionAssistService`、
    `copyImageToClipboard`），不引入第二套实现。
  - **实施前先核实**：输入框内 WKWebView 自带的编辑菜单覆盖到哪里——已覆盖的
    不重复造。
- **验收**：harness 对 `Info` 的 7 种组合断言条目序列；fixture 页上弹出的菜单经
  `tools/axdump.swift` 能读到新条目；搜索/翻译/分享各走通一次（桥或截图佐证）。

**6. 出声标签中心 + 媒体键**（S5，P1）
- **现状依据**：S5。Media 菜单只能静音/取消静音/跳转，暂停不了声音。
- **增量**：① 工具栏**条件出现**的扬声器菜单（任一标签出声才显示，不占固定槽位、
  不改默认布局——0.8.83 的既定约束）：列出出声标签，逐个**暂停/静音**或跳转，
  「全部暂停」；Media 菜单补「暂停全部标签」；② Desire 在前台时，媒体键
  （播放/暂停）转发给最近一个出声标签；
  ③ **Now Playing 探针先行**：宿主能否为 WKWebView 内播放注册
  `MPNowPlayingInfoCenter` 并响应 `MPRemoteCommandCenter`——不成立就只做 ①②。
- **验收**：两个 fixture 标签同时出声 → 菜单 2 条；「全部静音」后 `Tab` 状态与
  页面 `muted` 一致；前台触发播放键 → 活动出声标签 `paused` 翻转（桥 `/execute`
  读回）；探针结论进 AGENTS.md。

### ② Agent 基础（3 件）

**7. 评估补洞：E52–E55 + E41–E44 处置**（S6，P0）
- **现状依据**：S6。
- **增量**：
  - 按原定义补写（本地门控 `EVAL_E52..E55=1`）：
    E52 选区精修（fixture → `refineselect` → 蒙版面积单调、边缘色差下降）；
    E53 调整预设/快照（保存 → 改图 → 应用/恢复 → 参数相等、像素一致）；
    E54 批处理 Job（150 张 → 完成 + 取消两条路径、manifest 条数）；
    E55 PSD 导入（生成器 fixture → 图层/透明度/混合/蒙版逐项，损坏回退合成图）。
  - E41–E44 处置表：E42/E43 的主题已由 `tests/perf-probe.py` 在桥级覆盖（在 CASES
    注释与 ROADMAP 索引登记"由 perf-probe 覆盖"，不重复写）；E41（资源工具契约）、
    E44（内存压力后的挂起/释放）**先查 `tests/execution-e2e.py` 是否已有断言**，
    没有就补写；E32/E33 登记为"未使用编号"。
  - **立规矩**：E 编号存在的唯一判据 = `tests/agent-eval.py` 的 CASES 里有这一行；
    规划稿/索引写"E-xx 已交付"必须附 CASES 行号或"由 X 套件覆盖"的出处。
- **验收**：`--only E52,E53,E54,E55` 全绿；全量由 204 增至 208+；
  `tests/check-eval-registry.py` 进 `tests/run.sh`（ROADMAP 索引里状态为"已"的行
  出现的 E 编号，必须在 CASES 或"已覆盖/未使用"清单里）。

**8. 旁路记账补全**（S7，P1）
- **现状依据**：S7。
- **增量**：研究简报 `completePrompt` 与 `SelectionAssistService.stream` 补
  `onUsage`（kind：`research`、`selectionAssist`），落到既有的
  `recordBypassUsage`；统计页旁路分类出现新 kind；删掉"暂不计入"的注释。
- **验收**：E68——假端点回显 usage → 触发一次划词总结与研究简报 →
  `/agent/stats` 该会话的旁路记录各 +1、kind 正确、金额按各自模型计价。

**9. 契约同步与目录防漂移**（S8，P0 / P2）
- **现状依据**：S8。
- **增量**：新能力进工具面——`screenshot {fullPage}`、`pinImage`、`recordGIF`、
  `makeExplainer`、素材去向（件 10），名字以 `toolDefs` 为准；全部走 `Error:`
  失败约定与审批定级矩阵（截图/录屏读取屏幕内容，按既有 `screenshot` /
  `startRecording` 的定级；`makeExplainer` 写文件 + 起后台任务 = sideEffect）；
  `capabilities` 自发现；漂移对账从 VideoPro 命令表扩到截图/贴图命令表。
  `AgentToolCatalog.swift:5` 的硬编码"283"改为引用实际计数。
- **验收**：`tests/tool-catalog-e2e.py` 新增"分组摘要总数 == toolDefs 实际条数"；
  假端点抓请求体，`tools` 条数 == 系统提示词索引行数（既有手法）。

### ③ 融合（2 件）

**10. 素材互通：白板/截图/图片 → ImagePro / VideoPro**（S10，P0）
- **现状依据**：S10；白板 PNG 导出本身已有（不重做）。
- **增量**：
  - 统一去向菜单 `CreativeHandoff`（enum + 构型函数，进 harness）：
    在 ImagePro 中打开 / 进白板（image 块）/ 加入 VideoPro（作图片片段）/
    贴到屏幕 / 发到手机 / 另存。
  - 挂载点：截图完成条；白板导出菜单；图片右键（件 5）；ImagePro 导出面板
    （"导出并加入 VideoPro"）。
  - 白板进 VideoPro 两种成片模式：整板一张 / **逐块一张**（每块一个图片片段，
    默认 3s + Ken Burns + 擦除转场）。
- **验收**：E70——`POST /whiteboard/export {format:"png", perBlock:true}` → N 个
  文件；逐个 `addimage` → `state` 片段数 = 块数；导出逐段中点抽帧与对应块 PNG
  差异 ≤8/255（v0.8.90 图片片段同口径）；截图 → 贴图 → "在 ImagePro 中编辑" →
  `/image/state` 文档尺寸 = 截图像素尺寸。

**11. 悬浮球能力盘 2.0**（P1）
- **现状依据**：`BallCapability` 16 项（`Agent/BallCapability.swift:7-26`），2×2
  槽位 + 长按展开全量；10-20 以来 4 次提交。
- **增量**：新能力入盘——整页截图、贴图（剪贴板图片一键贴屏）、录 GIF、做成
  讲解视频；长按全量盘按簇分组（截取/创作/阅读/下载/工具）；设置页同步新项
  （现有槽位配置只补新项，**实施前先核实** `AgentBallSettingsView` 现状）。
- **验收**：桥或设置页列出的能力数 = `BallCapability.allCases.count`；选中新能力
  触发对应动作（"贴图"读剪贴板 → `/pins` +1）；`tools/axdump.swift` 走查新项
  有名字；i18n 三键齐。

### ④ 替人干活（2 件）

**12. 讲解视频：网页 → 旁白 + 画面 + 字幕成片**（S9，P0，旗舰）
- **现状依据**：S9。积木齐全（`getPageText` / `readPdf` / `screenshotElement` /
  白板 PNG 导出 / `TimelineCore` / 配方 / 导出预设），缺的是**编排**与 **TTS 落盘**。
- **增量**（四层）：
  - a. **`SpeechFileWriter`**：`AVSpeechSynthesizer` 缓冲写出 → `AVAssetWriter`
    （AAC 48 kHz 立体声 .m4a）；词/句级时间戳；按语言挑声音（优先增强音质，回退
    默认；无该语言声音 → `Error:` 并指到系统设置）。**先做最小宿主探针**：结束
    信号、时间戳单位、macOS 27.2 下的行为、不产生弃用警告的 API 选型。
  - b. **`ExplainerStoryboard`**（Foundation，Codable）：
    `segments[{title, narration, visual(.section(selector) | .screenshot | .card(bullets))}]`
    ——**模型唯一的产出物**；宽松 JSON 解析；纯函数校验（段数 3–12、每段旁白
    ≤120 字）。
  - c. **`ExplainerComposer`**：逐段 TTS 落盘 → 实测时长 → 画面（页面分区裁剪 /
    整屏快照 / 文字卡片经白板 note 块快照）→ **进程内直接构建
    `TimelineCore.Project`**（逐段显式 start；不经 `editTimeline` 的首尾相接语义）
    → 竖屏 9:16 或横屏配方 → 预设导出。后台 Job（JobStore 台账 + 进度 + 取消 +
    完成通知 + 会话备注），**立刻返回任务 id**（`downloadMedia` 模式）。
  - d. **入口与契约**：Agent 工具 `makeExplainer {source, length: 30|60|90, canvas}`、
    桥 `POST /explainer` + `GET /explainer/{id}`、页面右键、悬浮球能力、命令面板；
    产物进产物面板，可"在 VideoPro 中打开"继续精剪。
- **验收**（E67，确定性）：假模型只回固定分镜 → 产物 mp4 的画布/帧率/含音轨
  （ffprobe）；段数 = 分镜段数（逐段中点抽帧对画面源，差异 ≤ 阈值）；每段时长 =
  对应旁白音频时长 + 0.4s（±0.15s）；导出音频 RMS > −40 dBFS、`ebur128` I =
  −16 ±1 LU；SRT 条目 = 句数、末条 end ≤ 片长；取消无 `.partial`；
  **模型调用次数 = 1**；无该语言语音时 `Error:`（回合不静默结束）。
- **诚实边界**：旁白是**系统语音**（不是神经网络配音）；画面是截图/卡片，不是
  AI 生成镜头；无限滚动页只取已加载内容；不做数字人/口型。

**13. 批量成片**（P1）
- **增量**：`makeExplainer` 接受多来源（书签文件夹 / 标签组 / 多个 URL）→ 每源
  一条，串行进 JobStore（复用 `VideoExportQueue` 的串行语义，重试走 JobStore 的
  既有策略）；失败不中断批次，产出 `manifest.json`（成功/失败/原因）；完成通知带
  "打开所在文件夹"。
- **验收**：3 个 fixture 页 → 3 个 mp4 + manifest；第 2 个故意失败（无正文）→
  第 3 个照常完成、manifest 标明原因；中途取消 → 已完成保留、未开始的不留残件。

## Track B — 收口（4 件）

**14. ImagePro 大图护栏 + 分块渲染 spike**（S11，P0 小件 + spike）
- **现状依据**：S11。
- **增量**：
  - `LargeImagePolicy`（纯函数，进 harness）：像素数 → 普通 / 确认（显示预计常驻
    内存 = 像素 × 4B × 图层数）/ 建议降采样打开 / 拒绝。阈值：>100MP 确认，
    >250MP 拒绝并给"降采样打开"（200MP 实测可开但 RSS 8.7GB）。打开、置入、
    新建画布三条路径都过它。
  - 分块渲染 spike（先量后做）：1024² 分块 copy-on-write 落笔原型，对照 96MP
    热态 6–15ms 与 200MP RSS 峰值。**达标线 = RSS 峰值减半且 96MP 不回退**；
    不达标只交护栏 + 结论，不硬上。
- **验收**：harness 覆盖四档与边界；150MP 合成图打开 → 出现确认 → 选降采样 →
  文档尺寸 = 降采样后尺寸；>250MP → 拒绝且文案指路；spike 数字进 docs
  （Release 口径）。

**15. 陈旧注释与死配置清理**（S12，P2）
- **增量**：改写 `VideoEditorStore.swift:2503-2508`（文字经 `textClipVideo` 烧录，
  两条导出路径都含）；删除 `ResponsiveConfig.networkThrottle` 与 `ThrottlePreset`
  （旧配置宽松解码，缺键取默认）；"响应式模式"的遗留项改为"网络节流**不做**"。
- **验收**：Release clean 零警告；harness 加一条旧配置解码；全仓
  `grep networkThrottle` 零命中。

**16. Safe Browsing 立项评估**（S13，决策件，半天）
- **增量**：产出 `docs/SAFEBROWSING-DECISION.md`，三方案逐列对比：
  A Google Safe Browsing API（密钥分发、ToS、隐私声明、配额）；
  B 第三方域名黑名单进现有过滤列表基建 `FilterListStore`（OpenPhish / PhishTank /
  StevenBlack 的**商用许可逐个核**；数十万条 host 后缀表的加载耗时与内存）；
  C 自托管后端做隐私保留查询（需部署变更）。必须写明：与"无用户许可不上传任何
  数据"的相容方式（默认关、opt-in）、误拦处置（**警告页** + 继续/白名单，而不是
  静默 block）、离线更新通道、验收口径。
- **验收**：文档含许可/隐私/成本三列；ROADMAP 索引里 Safe Browsing 的状态从
  "下一版评估"变为"已评估：立项到 v0.8.92"或"已评估：关闭 + 理由"。

**17. 可发现性与闸门**
- What's New v0.8.91（三语；五条亮点：整页截图/贴图/GIF、右键菜单、讲解视频、
  素材互通、大图护栏）；快捷键进快捷键设置（整页截图、贴图、录 GIF；沿
  `keyboardShortcutStore`，下次启动生效）；i18n 三键齐 +
  `tests/check-localized-formats.py`。
- 套件：新 `tests/capture-e2e.py`（整页 PNG / 窗口 / 贴图 / GIF，本地门控：需屏幕
  录制权限 + 前台激活）；`video-pro-e2e.py` 加 explainer 节；`imagepro-e2e.py`
  加护栏节；harness、agent-eval 全量、190 全量（全新 `--data-dir`）、Release clean
  零警告、`perf-probe.py --strict`（Release 口径）。
- **目测清单交给用户**（数据链路绿 ≠ 看得见）：0.8.90 欠的五个面（画布菜单 /
  构图检查器 / 转场胶囊 / 标题动画选择器 / 配方）+ 本版新面（截图工具条与窗口
  高亮、贴图右键菜单、右键各组、出声菜单、悬浮球全量盘、讲解视频产物卡）。

## 不做（本版，已核实或已拍板）

- **跨应用滚动截图拼接**（只做 Desire 网页整页 + 区域/窗口/整屏/GIF）。
- **语音转文字**（给已有视频自动配字幕）：`Speech` 框架的权限与语言包依赖，另立
  spike；本版用"旁白即字幕"覆盖讲解视频这条路径。
- **录屏增强**（系统音频/摄像头/画中画）——`WindowRecorder` 现状不动。
- **下载限速**：`URLSessionDownloadTask` 无节流 API，内置下载器做不了；ffmpeg
  直连虽有 `-limit_rate` 但只覆盖一条路径——**不做只对一半下载生效的开关**，
  从候选清单移除。
- **Now Playing** 若探针否决则不做（件 6）。
- **VideoPro**：EQ/降噪/限幅/混响、色键、稳定器/运动跟踪、多机位、HDR/Log、
  轨道锁定/独奏、富文本/形状贴纸、GIF/APNG/图片序列导出、MP4 章节轨（已否）。
- **ImagePro**：钢笔、智能对象、内容识别缩放、HDR/全景、RAW 开发面板、PSD 写出、
  画布旋转/标尺、全屏模式/HUD、Finder/Share 扩展；PSD 真实样张与 RAW 仍受环境
  限制（本机无样张）。
- **白板**：自由手绘（既定不做）、多人协作、多页板数据模型（"逐块成片"不改
  数据模型）。
- **DevTools** Sources/Timeline/Audit；**userscript** 的 GM_* 与 `@match` 管理器；
  **Office** 公式引擎/docx 段落编辑。
- **跨设备**：密码/支付卡/技能/自定义引擎/模型档案同步、Remote 通用文件上传、
  iOS 产物预览、后端 blob 存储、APNs、Widget——**建议作为 v0.8.92 主题**
  （缺口已审计实锤，见候选池）。
- Chrome 商店安装、纯文本缩放（spike 否）、iOS 改密（设计上 Mac-only）、
  passkey（等 Apple entitlement）、Android Remote（定稿不做）、对话跨设备同步
  （用户 2026-09-24 决定）、重开沙盒（既定）。

**长期搁置（给出触发条件，不再每版抄一遍"不做"）**：OTLP 导出（触发：用户要接
可观测后端）；语义级记忆冲突（触发：冲突队列里 `related` 类误报率有数据支撑改造；
现状 `MemoryConflict.swift:4-8` 明示非语义）；MCP / Intents / ShareCard / Research /
Datasets / Office / Excerpts / Activity 等久未改动的目录（不因"久未动"而立项）。

## v0.8.92 候选池（审计已核实，供下版选材）

- **跨设备 2.0**：同步已有 16 域（`SyncModels.swift:7-38`，服务端白名单一致），
  缺的是——密码与支付卡的 E2E 同步域（沿 `domainAdapters` checklist）；技能同步；
  自定义搜索引擎与模型档案（现仅 `agent_prefs` 提示词）；Remote 通用文件上传到
  Agent 工作目录（现仅照片，`RemoteControlStore.swift:2449-2453`）+ 后端 blob
  端点；iOS 产物预览（`ArtifactsView.swift:218` "暂不支持预览"）。
- **回归实例后台化 / 无头模式**（2026-12-05 实测后排入，v0.8.91 未做）：浏览器类套件
  现在要求实例全程占着前台（`--activate` + 约 18 个文件 40 处 `isActive` 闸），用户在用
  机器时跑不了。方向（用户定）：默认后台，哪一步需要前台就借用、用完立刻还给用户原来的
  应用——不要求完全不影响用户；无头作为可选档，两者不冲突。已量清的事实：未激活实例上
  导航 / JS / 新标签 / 截图 / 合成输入都即时可用（AGENTS.md「后台实例浏览器端点失效」在
  当前构建上不复现）；真正依赖前台的只有套件自己的闸、应用内 27 处 `NSApp.activate`、
  CommandBus 的 key 窗口守卫，以及**窗口被遮挡或离开屏幕后页面被 WebKit 判成 hidden**
  （rAF 0 帧/秒、定时器降到约 1/10）。无头档的坑：AppKit 会把屏外窗口拉回屏内；
  `--automation` 是用户自己开桥的方式，后台/无头必须是独立启动参数。未做：借用/归还的
  桥端点、套件闸改"主窗就绪"、哪些用例依赖 rAF 的清单（先在后台跑一轮拿）。
- **回归改成按改动定向**（2026-12-05 用户定调）：每个修复配一个定向检查，全量只在明确要求时
  跑；依赖前台焦点的检查（新窗口成为 key 窗口、投递目标切换、悬停）在后台化落地之前不作
  回归依据。带着走的欠账：MUSCLE4 提醒完成闭环两项失败（未定性）、MUSCLE12A 及其后的检查
  （本轮中止后没跑）、E11 / E67 未定性、AGENTS.md「后台实例浏览器端点失效（2026-11-19）」
  的结论在当前构建上不复现（随后台化一并改写）、桥的非 inline `/screenshot` 与
  `/screenshot/fullpage` 仍默认落用户主目录（`~/desire_automation.png`、`~/desire_fullpage.pdf`）。
- **后端本地开发栈**：无 `docker-compose.yml` / Makefile，一键起 MySQL+Redis+API
  缺失；`build-api.sh` 无迁移校验步。
- **DevTools 2.0**：现有 Console/Network/Element/Application/Performance/DPP 六面板，
  缺 Sources 调试器、Timeline、Storage/Audit——先 spike WKWebView 调试接口可行性。

## 批次

1. **探针先行**（半天内）：TTS 落盘、整页 PNG 上限与内存、Now Playing、选窗命中
   ——四个最小宿主，结论进 AGENTS.md；不成立的按"不做"处理并回改本稿。
2. **截图四件**：1 整页 PNG → 3 窗口捕获 → 2 贴图 → 4 GIF（`capture-e2e.py`
   随批先红后绿）。
3. **Agent 补洞与右键**：7 评估补洞 → 8 旁路记账 → 5 右键菜单 → 6 出声中心 →
   9 契约同步。
4. **讲解视频**：12a `SpeechFileWriter` → 12b/c 分镜与合成 + E67 → 13 批量 →
   10 素材互通 → 11 悬浮球。
5. **收口**：14 大图护栏 → 15 清理 → 16 Safe Browsing 评估 → 17 What's New /
   i18n / 套件 / 190 / Release clean → 目测清单。

## 风险

- **TTS 落盘与音色（最高）**：`AVSpeechSynthesizer` 写文件路径在 macOS 27.2 的
  行为、中文语音是否已下载——批 1 探针不成立则讲解视频**整件顺延**（或降级为
  "无旁白的字幕版"并如实标注），不假装。
- **屏幕录制权限与自动化**：窗口捕获 / GIF / 贴图的 E2E 都依赖 TCC 屏幕录制权限
  与前台激活（后台实例浏览器端点不可跑的既有约束）；CI 不可跑，全部本地门控。
- **整页 PNG 的内存**：2× 渲染 20000px 长图是数百 MB 级位图——上限与分段是硬
  约束，harness 表驱动。
- **贴图的窗口层级**：`.floating` + 全屏辅助 Space 在全屏应用之上的行为需实测；
  贴图不得夺 key window（验收有专条）。
- **右键菜单回归**：与 WKWebView 自带编辑菜单的边界先核实；新条目全部复用既有
  动作函数。
- **讲解视频时长对齐**：旁白实测时长与片段时长不同步会**累积漂移**——逐段显式
  start + padding 常量化，E67 按段断言。
- **分块渲染 spike 可能无收益**（96MP 热态已 6–15ms）：设达标线，不达标只交护栏。

## 闸门（发版前）

- 四个探针结论先于实现落文档；不成立的项改"不做"并回改本稿。
- 新套件/新节全绿；E52–E55、E67–E70 本地门控全绿；`check-eval-registry.py` 进
  `tests/run.sh` 并通过。
- harness、190 全量（全新 `--data-dir`）、Release clean 零警告、
  `perf-probe.py --strict`（Release 口径）。
- CHANGELOG 只走 `scripts/changelog.py`；发版只在用户说"发"时触发。
- 目测清单随发版说明一并交付用户。

## 实施记录（2026-12-04 起，分支 `feat/v0.8.91`，只提交未推送）

### 提交与验证

| 件 | 提交 | 验证 |
|---|---|---|
| 规划稿 | `23096168` | — |
| 1–6 截图四件 / 右键菜单 / 出声中心 | `3afe2599` | 新 `tests/capture-e2e.py`（整页 PNG / 贴图 / 右键 / 出声全绿；窗口与 GIF 两节因开发构建没有屏幕录制权限，只验证了权限错误回执） |
| 7–9 评估补洞 / 旁路记账 / 契约同步 | `0df989a9` | E41 / E44 / E52–E55 / E68 首次实跑；`tests/check-capture-actions.py` 对账 |
| 16 Safe Browsing 决策 | `5dbcceff` | 决策稿（B 案，排到 v0.8.92） |
| 白板离屏渲染修复 | `b70a3726` | 同 webview 连续 7 次渲染全过 |
| 封闭实例窗口位置守卫 | `5edd44be` | 日志见 `dropped saveFrame(usingName:)`；偏好文件指纹跨套件不变 |
| 12–13 讲解视频 + 批量 | `4c5beeee` | E71 68/68、E67 61/61、E69 59/59 |
| 15 清理 | `a19d9c9a` | 暂存树独立验证：干净构建零警告、harness 4550/0 |
| 10 素材互通 | `1ffb482e` | E70 64/64；暂存树独立验证：干净构建零警告、harness 4565/0 |
| 11 悬浮球能力盘 2.0 | `751e4d59` | `capture-e2e.py ball` 11/11；暂存树独立验证：干净构建零警告、harness 4572/0 |
| 14 大图护栏 + spike | `52c407d3` | `imagepro-e2e.py --section largeimage` 11/11（锁屏、未激活的实例上跑通）；harness 4585/0 |
| 17 收口 | `8d718296` | What's New 三语、CHANGELOG 空行、ROADMAP 索引行、AGENTS.md 沉淀 |
| 右键菜单回归（件 5） | `dcc4bdde` | capture-e2e 右键节 18/18（新增 5 条）；暂存树独立验证：干净构建零警告、harness 4585/0 |
| 素材互通 → 白板目标（件 10） | `dfc22e8e` | 后台桥核对：有活跃会话时会话板 0→1 个 image 块、`__default` 不变；独立验证同上。E70 全量待前台 |
| 悬停预览唤醒懒建标签 | `5573c2ae` | 独立验证同上；perf-probe 复跑待前台 |
| 评估集路径与前提 | `b67ead84` | 仅测试文件：语法 + 登记表 + 格式串检查；E23 / E26 / E27 / E69 待前台复跑 |
| 封闭实例下载目录 | `1fe54155` | 后台桥核对 6/6；独立验证同上。190 全量待前台 |
| 收口文档 | 本提交 | CHANGELOG、AGENTS.md 沉淀、本节、ROADMAP 索引行 |

**提交卫生的事故与修正**：件 15 的提交里混进了件 10 的一处测试期望（右键图片菜单 12 条），
工作区里 harness 是绿的、HEAD 单独跑是红的（4550 项失败 1 项）。已 amend 成 `a19d9c9a`
（把那处挪回工作区、归进件 10）。此后每次提交前都对**暂存树**在独立 worktree 里跑一遍
干净构建 + harness。暂存脚本是按路径写 blob 的——`tests/agent-eval.py` 的可执行位
（100755）曾被它写成 100644，`dfc22e8e` / `5573c2ae` / `b67ead84` 三个提交是发现后重写的
（内容与已验证的树逐字节一致，只差模式位）。

### 前台回归补跑（2026-12-05）与收尾修复

用户同意占用前台后跑了一轮（190 → capture-e2e 全量 → axdump 走查 → agent-eval 全量 →
perf-probe）。**下面是修复之前那一轮的数字**；修复之后的复跑见"未能验证"。

- **190 全量两次都没跑完——真因在环境，不在代码**。封闭实例的下载仍然写进真实的
  `~/Downloads`（"保存到下载"是封闭模式唯一漏掉的旁路）；adhoc 开发构建每次重签都是
  TCC 眼里的新身份，首次访问"下载"文件夹要用户点一次授权窗。用户不在时窗口没人点，
  WebKit 下载回调里的 sandbox extension 签发停在内核，主线程与桥一起失联，直到进程被杀
  （两次各 7 分钟）。证据链：`sample` 的主线程栈底 `__mac_syscall` ←
  `_sandbox_extension_issue`；tccd 日志里 `AUTHREQ_RESULT authValue=2 authReason=2` 出现在
  用户点"允许"的那一刻，`muscle-dl.txt` 随即落盘；独立探针对 `/private/tmp/x` 签发
  0.04ms、对 `~/Downloads/x` 挂住。处置见 `1fe54155`（下载目录跟随 data-dir，评估集导出
  与批量下载的同类漏网一并收掉）。
- **第一次卡死里还叠着一个真回归**：件 5 让"页面空白处"也弹宿主菜单，监听挂在捕获阶段，
  页面自己 `preventDefault` 也被压过——Agent 的 `rightClick` 走真实事件链，190 的 fixture
  明明自己处理了，宿主菜单照样弹出（应用自己的停滞采样
  `<dataDir>/health/stall-*.txt` 里主线程停在 `PageContextMenu.show`）。处置见 `dcc4bdde`。
- **perf-probe 6/7（Debug 口径）**：冷启动首窗 219ms / 审计 384ms（预算 700ms），41 标签
  恢复 39ms；失败项"懒建意外建必须为 0"实测 1——fault 栈指向悬停预览读 webView
  （`5573c2ae`）。
- **agent-eval 全量 305/313**，8 条失败：

  | 断言 | 定性 | 处置 |
  |---|---|---|
  | E70 文件 → 白板 | 产品缺陷（件 10）：图片落到兜底板，有活跃会话时看不到 | `dfc22e8e` |
  | E69 工作区闸门 | 190 留下的"完全访问"档位（套件间状态泄漏，隔离偏好域是共享的） | `b67ead84` |
  | E23 / E26 / E27 | 用例写死用户真实路径，封闭实例下必败；E27 开头还会删用户真实的翻译缓存 | `b67ead84` |
  | E67 逐段中点抽帧平均差 ≤ 10 | **未定性**：实测 `[1.88, 11.14, 2.13, 3.75]`，一段略超；单跑 61/61 是过的 | 待复跑 |
  | E11 一条指令出板 + 收尾 | **未定性**：依赖生产站点 `desire.mankong.icu/demo/` 与 DPP 声明注入（固定等 3 秒） | 待复跑（网络抖动会假阳性，至少两次） |

- **没问题的部分**：capture-e2e 全量 93 项、失败 1 项（失败的是"屏幕录制权限已授予"这个
  环境前置）；axdump 走查（悬浮球全量盘的五个分簇、大图确认框的文案与三个按钮）都对；
  用户偏好与钥匙串的指纹全程不变。测试此前留在用户真实 `~/Downloads` 里的产物
  （`muscle-dl.txt`、7 个 `白板-EVAL-E70-*`、`Research` 下 3 份简报）已逐项核对内容后清掉。

### 验收口径的调整（与上文规划不一致处）

1. **白板进 VideoPro 的像素比对用不带动效的排法**（`motion:false`）：运动镜头的中间帧已经
   缩放，和块 PNG 逐像素对不上；默认排法只做结构断言（关键帧与转场）。
2. **E70「三段画面两两不同 > 20」改为「每段离自己的块 PNG 最近」**：便签与表格都是白底
   深色字，192×108 缩略图上两两只差 8.9/255，真实存在的段界会被旧判据判没。
3. **空工程进幻灯片时先把画布钉成 1920×1080 + `#141418`**（规划未提）：不钉的话画布跟着
   首个图片片段的像素尺寸走（1280 宽的块会得出竖长画布），导出尺寸随块的高度变。
4. **「发到手机」只对网图出现**：手机通道只传文本与链接，不传文件。
5. **大图护栏**：缩小副本的目标是「不超过确认线（100MP）」；「确认后打开 150MP 原图」
   没有做成自动化用例（本机 16GB，那一步正是护栏要拦的东西）；确认框的**外观文案**在
   实施期间是锁屏，只经桥验证了流程（问什么、答什么、结果对不对），没有目测。
6. **悬浮球「录 GIF」没有 E2E**：选目标层没有桥侧取消入口，入口在未授权时还会弹系统
   授权窗；归目测。
7. **`networkThrottle` 的残留命中**只在回归测试的 fixture / 笔记和历史规划稿里，产品代码
   已清干净。

### 分块渲染 spike：结论是不集成

独立原型 `tools/tile-spike.swift`（`swiftc -O`，单进程，只量光栅核；不是应用内数字）。
两种后端的历史都按「每步一份独立快照」记，快照后各落 20 笔：

| | 96MP 整图 | 96MP 分块 | 200MP 整图 | 200MP 分块 |
|---|---|---|---|---|
| 落笔中位 / p90（ms，热态 350 笔） | 0.012 / 0.027 | 0.48 / 0.79 | 0.0085 / 0.016 | 0.48 / 0.72 |
| 载入后峰值（MB） | 374 | 376 | 771 | 775 |
| 两份快照后峰值（MB） | 1107 | 527 | 2297 | 927 |

- **内存那一半达标线成立**：快照多的场景峰值减半以上；没有快照时两者一样（基础位图就是
  全部）。
- **笔速那一半不成立/看不出**：分块每笔固定多约 0.47ms（最多碰 4 个瓦片上下文；去掉
  `flush` 仍是 0.53ms，不是测量假象），是整图路径的 40 倍。相对应用 96MP 热态 6–15ms
  是 +3~8%，但原型覆盖不到那 6–15ms 的主要成分。
- **原型覆盖不到 8.7GB 峰值的主要来源**（合成 / 蒙版 / 导出缓冲 / 视图后备存储），而集成
  要重写 `ImageEditorDocument` 的像素存储与全部消费方。投入产出不成立，**本版只交护栏**。
- 触发条件（再做 spike 时）：拿到 200MP 的应用内内存剖析、且确认快照/合成是大头。

### 未能验证 / 交给用户目测

- **屏幕录制权限未授予**（开发构建）：窗口捕获与 GIF 录制的真实录制链路没跑过
  （系统设置 → 隐私与安全性 → 屏幕录制 → 勾选开发构建的 Desire，重启实例后
  `python3 tests/capture-e2e.py`）。
- **修复之后的复跑（2026-12-05；改为定向，不再每次全量——用户定调：每版改动有限，全量把
  时间花在没改的功能上，也定位不了问题）**：
  - `perf-probe.py` 7/7（Debug 口径）：首窗 207ms / 审计 413ms（预算 700ms），41 标签恢复
    47ms，懒建意外建 0 个——悬停预览的修复（`5573c2ae`）确认。
  - 190 全量当天跑过一轮：82 项通过；MUSCLE4「提醒完成闭环」两项失败（出现在新身份的
    "提醒事项"授权窗之后，未定性；本版没改 SystemIntegration）；MUSCLE12A 中止——它的判据
    是"新窗口成为投递目标"，实例不在前台时永远等不到，其后的检查（MUSCLE13 起）没跑。
    **依赖前台焦点的检查在用户使用机器时失败不算产品失败**，不作回归依据；第二轮全量停跑。
  - agent-eval 全量没复跑；E11 / E67 两条未定性的定向复测被发版打断，仍未定性。（12-06 补记：已在 v0.8.92 定性并修复——测试缺访问档前置；E11 另有产品回归，见 `ROADMAP-0.8.92-PLAN.md` 件 11。）
  - 五个修复各自做过独立验证（干净构建 + harness）和不依赖前台的行为核对。Release 口径的
    `--strict` 仍需把脚本改成跑 Release 产物（现有脚本固定跑 Debug）。
- **目测清单**（数据链路绿 ≠ 看得见）：
  - 0.8.90 欠的五个面：画布菜单 / 构图检查器 / 转场胶囊 / 标题动画选择器 / 配方；
  - 本版：截图工具条与窗口高亮、贴图右键菜单、页面右键各组、出声菜单、悬浮球全量盘
    （分簇布局在小窗口里的缩放）、讲解视频产物卡、ImagePro 大图确认框（三档文案与按钮）。

## 附：审计附注（2026-12-04，只读审计）

- **投入分布（11-10 → 12-01 的提交数）**：Agent 442 / ImagePro 171 / VideoPro 101 /
  Downloads 81 / Tabs 41 / Browsing 41 / Translation 35。
- **久未改动**：Interception、Containers、Sidebar（10-05）、Intents（10-06）、
  SystemIntegration（10-17）、WebApps、BrowserImport、ShareCard、Research（10-22）、
  Datasets（10-29）、Office（10-30）、Excerpts、Activity（11-02）、MCP（10-05）；
  Sync / Remote / iOS / crates 均停在 11-28。
- **代码卫生**：全仓 `TODO|FIXME|XXX|HACK` 开发者标记为 0（仅
  `DPPOpsContract.swift:364` 是在校验用户输入里的 TODO 占位）——欠账不在注释里，
  在规划记录与评估登记表里，所以本版把"登记自检"做成闸门。
