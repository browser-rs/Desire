# v0.9.22 规划稿（2026-12-14）—— 改得回 · 接得上 · 交得出

> **状态**：实施完成、待发（2026-12-14；批 A–E 全部落地，18 个提交，开发期只提交
> 未推送；发版闸门只在用户说「发」之后跑）。
> 原状态：已批准、实施中（2026-12-14 用户「开始」；开放问题 1–7 全部按默认值：
> 旗舰 ③-1；账本只保留在标签页内存；UI 复用审计面板 + 站点面板行；工具三态只做全局；
> 防抖 spike 判据照稿；⑫ 做 mbox + 邮件附件落盘；v0.9.21 用下来的问题插 P0）。
> 原状态：规划中（2026-12-14，同日）。
> **基线**：v0.9.21 发版提交 `53160aa0`（构建 **662**；云端 release run `49218777019`
> 全绿后由云端创建 tag `v0.9.21`，tag 只存在于远端）。开发分支 `feat/v0.9.22`
> （自 main `53160aa0` 开出）。
> **主题**：① 崩溃恢复说清楚 + 退出后自动清除浏览数据；② 工具三态权限 + 消息引用；
> ③ **页面操作账本（旗舰）** + 工作流事件触发；④ 作业链挂上定时/事件任务 + 步骤补强；
> ⑤ 视频防抖（spike 先行）+ 音频噪声门；⑥ 非破坏裁剪；⑦ XLSX 条件格式 +
> PPTX 查看器导出带图。贯穿 ⑧：网络监控手势修复 / 本地化闸门补盲 / PPTX 工具栏窄窗 /
> 发布包 AppleDouble / 前台守卫眼睛 / v0.9.21 未验项收口。
> 可选轨：⑩ DPP 盘点（pageAction 进账本验证）；⑪ Website 发版日清单；
> ⑫ Rust mbox 提取器 + 邮件附件落盘。
> **本版旗舰只有一件（P1）**：页面操作账本——Agent 改过的表单/正文，导航或刷新后还能
> 撤销、能重做，而且看得见改了哪些字段（③-1）。其余 P0 是真实缺陷（⑧-1）与上版欠账。
> **核实先于规划**：五路只读取证（浏览器 / Agent+融合 / 替人干活 / 视频图片 / 办公+Rust）
> 的结论逐条自己 grep 或读码复核；已剔除 20 项"看起来缺、实际已存在"，据实改写 3 项
> （§0.3）。行号以 2026-12-14 的 `53160aa0` 为准。
> **不做**：指纹防护、DoH 直连、扩展商店 / 真 Service Worker、签名公证（要开发者账号）、
> passkey / DRM / 跨平台；应用内评估运行器；回复多候选；白板画布；XLSX 公式引擎；
> PDF 对比 / 内容流级涂黑；视频嵌套序列 / 10-bit HDR；内容识别填充升级（已有相邻矩形
> 克隆）；自动对齐旋转/缩放；PSD 16-bit；复杂（嵌套/表格）修订接受拒绝；任务 DAG。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（2026-12-14 取证） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 很高。启动行为、每站点缩放/字体、工作区、集中搜索、下载限速、书签健康、阅读列表离线缓存、崩溃恢复提示都在；崩溃后只弹一条 toast，自动清除浏览数据没有 | ①-1、①-2 | 平滑滚动/双指灵敏度、纯文本缩放、下载限速 UI、扩展商店（外部） |
| ② Agent 基础 | 高。审批规则、能力页开关、会话搜索、上下文压缩入口齐全；工具权限只有两态；对话不能引用某条消息 | ②-1、②-2 | 回复多候选、会话 JSON 导入、persona 作为子代理角色 |
| ③ 浏览器 + Agent 融合 | 高。工作流能录/放/定时、DPP 逐动作审批在；页面编辑 journal 导航即丢、没有 redo、看不到改了什么 | **③-1（旗舰）**、③-2 | 跨导航点击账本、选区动作自定义 |
| ④ 浏览器替人干活 | 高。任务/触发器/作业链/crew/数值盯梢都在；作业链只能从工具和桥发起，步骤只有三种、不重试 | ④-1、④-2 | 任务 DAG、触发词表扩展（每月/一次性）、剪贴板触发 |
| ⑤ VideoPro | 高。多机位/字幕/导出预设/范围导出在；没有防抖，降噪之外没有门限类音频修复 | ⑤-1（spike）、⑤-2 | 音视频联动、去闪烁/去隔行、图片序列导入 |
| ⑥ ImagePro | 高。图层/蒙版/智能对象/批量都在；裁剪是破坏性的（位图直接裁掉） | ⑥-1 | 形状布尔、自动对齐旋转缩放、动图导入 |
| ⑦ 办公 | 中高。PPTX 结构/图片、PDF 安全/表单/OCR、DOCX 修订/批注都在；XLSX 条件格式没有，PPTX 查看器导出丢图 | ⑦-1、⑦-2 | PDF 压缩、DOCX 域代码/文本框、表格大表虚拟化 |

### 0.2 范围守卫

- **必做**：③-1（旗舰）、②-1（v0.9.21 明确顺延的三态）、⑧-1（真实缺陷）、⑦-1/⑦-2
  （办公交付面）、④-1（作业链落到时间轴上）。
- **应做**：①-1、①-2、②-2、③-2、④-2、⑤-2、⑥-1、⑧-2～⑧-5、⑫-1。
- **可裁剪（按此顺序）**：⑫-2 邮件附件落盘 → ⑤-1 视频防抖（spike 不成立整项转报告）→
  ⑦-1 XLSX 条件格式（先只读渲染，写回顺延）→ ⑥-1 非破坏裁剪 → ①-2 自动清除 →
  ①-1 崩溃提示 → ⑤-2 噪声门 → ③-2 工作流事件触发。
- **不做**：见状态头。
- 容量不足时整轨顺延并在本稿记录，不挤占七主题。

### 0.3 已剔除的"看起来缺、实际已存在"（逐条 grep + 读码）

1. **启动行为**（继续上次 / 新标签 / 主页 / 页集）：`Settings.swift:147-149`、
   `SessionRestore.swift:174-198`、`TabBehavior.swift:8-41`。
2. **异常退出检测**：`TabManager.swift:1368-1371`（`session.running` 哨兵）+
   `app.cleanExit`；恢复提示在 `ContentView.swift:1228-1236`（toast）。
   → ①-1 只补"窗口自己的会话恢复路径不检查 crashed、没有选择对话框"。
3. **每站点缩放记忆**：`TabManager.swift:213-220`、`SiteSettingsStore.swift:25-41`、
   `WebView.swift:2497-2502`。
4. **每站点字体 / 最小字号**：`SiteSettingsStore.swift:106-150`、`SiteFont.swift:10-43`、
   `SiteFontSheet.swift:23-40`。缺的是"默认/正文字号"和自定义样式，不是这两项。
5. **窗口级工作区（命名快照）**：`WorkspaceStore.swift:5-68`、`WorkspacePanel.swift:294-310`。
6. **集中搜索（⌘⇧F 六源）**：`SearchEverywherePanel.swift:56-60,114-126,535`。
7. **书签死链检查**：`BookmarkLinkChecker.swift:47-140`、`BookmarkHealthSheet.swift:3-18`。
8. **下载行内预览（Quick Look）**：`DownloadPreviewSheet.swift:6-58`、`DownloadPanel.swift:1073`。
9. **阅读列表离线全文缓存**：`ReadingListCache.swift:21-84`、`ReadingListStore.swift:139-166`。
10. **鼠标手势 / 超级拖拽**：`MouseGestureStore.swift:6-170`、`UserScriptLoader.swift:104`、
    `WebView.swift:2007-2010`（限制：五条固定轨迹、开设置不回溯已开标签——进候补池）。
11. **标签自动分组**：`TabOrganizer.swift:78-120`、`BrowserToolProvider+PageTools.swift:2114-2175`。
12. **DPP 逐动作审批**：`DPPActionApprovals.swift:13-80`、`AgentSessionStore.swift:5699-5707,5925-5932`。
13. **Agent 消息搜索/跳转**：`AgentMessageSearch.swift:7-40`、`AgentPanel.swift:1052-1139`。
14. **上下文压缩入口与可视化**：`AgentContextChip.swift:3-45`、`/compact`、`/context`。
15. **子代理/crew 结果条**：`AgentPanel.swift:338-391,1647-1700`、`AgentCrewStore.swift:20-43,236-245`。
16. **视频范围导出 / 多机位 / 字幕 / 导出预设**：`VideoProCommands.swift:1931-1992`、
    `MulticamCore.swift:3-7`、`VideoTranscriber.swift:15`、`VideoExportPresetStore.swift:40-60`。
17. **ImagePro 智能对象 / 批量动作 / 色彩管理 / 滤镜图层 / 文字排版**：
    `LayerSourceCore.swift:3-30`、`ImageBatchEditCore.swift:3-8`、`ImagePixelFormat.swift:7-70`、
    `FilterStackCore.swift:3-8`、`ImageEditorTool.swift:260-300`。
18. **PDF 表单 / OCR**：`AutomationServer.swift:621-632`、`SearchablePDFWriter.swift:6,121-135`。
19. **Markdown 工作台**（源码/分栏/预览/大纲/导出/查找）：`MarkdownDocumentView.swift:15-21,37-176,233-240,382`。
20. **Rust 已有格式**：xlsx/xlsb/xls/ods、docx、pptx、odt、epub、rtf、html/mhtml、csv/tsv、
    eml/msg、srt/vtt/ass/ssa、ipynb、ics/vcf（`crates/ext/extract/src/lib.rs:85-131`）。

**据实改写的 3 项**：

- **图像"内容识别填充"不是缺失**：已有相邻矩形克隆 + 低频亮度融合
  （`ImageEditorRaster.swift:1484-1505`），只是没有 PatchMatch 级搜索合成 → 不进本版。
- **PPTX 不是"不能导出"**：查看器能导 PDF/HTML，但导出路径 `imageData: nil` 把图片全丢了
  （`PresentationWriter.swift:379-392`、`PresentationReaderCore.swift:77-103`、
  `PresentationViewerView.swift:502-516`）→ ⑦-2 是"把图带上"，不是从零写渲染器。
- **工作流不是"不能定时"**：能按 recurrence 跑（`WorkflowPanel.swift:240-253`、
  `WorkflowScheduledRunner.swift:1-40`），但文件夹/订阅/深链触发器只挂在 prompt 任务上
  （`AgentScheduler.swift:225-249`、`AgentTasksView.swift:504-590,672-699`）→ ③-2 是接线。

**另外 6 项已核实为 PARTIAL，本版按 PARTIAL 设计**：页面编辑 journal 跨导航（③-1）、
工具权限三态（②-1）、消息引用（②-2）、作业链定时（④-1）、视频防抖（⑤-1）、
非破坏裁剪（⑥-1）。

### 0.4 已拍板 / 开放问题

**已拍板（沿用）**

- 弹窗默认拦截 = 默认关（v0.9.21 ①-1 判据 (c) 不成立，2026-12-14）。
- 发版闸门只跑发布产物两项，其余按需（用户 2026-12-13）。
- 每项一个已验证的提交；开发期只提交不推送；只在用户说「发」之后调度。
- 工具开关两态（v0.9.21 开放问题 2）——本版补成三态，站点×工具的三态留下一版。

**开放问题（2026-12-14 提出）**

1. **旗舰**：默认 ③-1 页面操作账本（跨导航撤销/重做 + 看得见改了什么）。
   备选：⑤-1 视频防抖（spike 先行）、⑦-1+⑦-2 办公交付面。
2. **账本保留范围**：默认**同标签页内存**（跨导航保留、关标签即清），不落盘、不跨重启——
   页面里可能有个人信息，落盘需要单独的隐私设计与清理策略。
3. **账本 UI**：默认复用「Agent 操作审计面板」的 pageEdit 行（补 Redo）+ 站点面板一行
   「本页编辑 N 步 · 撤销 · 重做」；工具栏不加入口。
4. **工具三态的作用域**：默认只做全局（总是允许 / 询问 / 禁用）；站点×工具三态留下一版。
5. **视频防抖判据**：合成抖动视频（叠加已知轨迹）导出后残余运动下降 ≥60%、无黑边、
   可正常播放——不成立只交 spike 报告并顺延。
6. **⑫ 范围**：默认 mbox 提取器 + 邮件附件落盘（纯解析/落盘，不引新依赖）。
7. **v0.9.21 用下来的问题**：有就插到 P0（设置页弹窗开关、任务卡新行的观感等）。

### 0.5 交付清单（规划）

| # | 条目 | 优先 | 定向检查（预估） |
|---|---|---|---|
| ①-1 | 崩溃恢复提示与选择（窗口自己的会话也检查 crashed） | P2 | `crash-recovery` 12 |
| ①-2 | 退出后自动清除浏览数据（下次启动前执行） | P2 | `clear-on-quit` 10 |
| ②-1 | 工具三态权限（总是允许 / 询问 / 禁用） | P1 | `agent-tool-toggle` +6、harness +8 |
| ②-2 | 消息引用 | P2 | `agent-quote` 10、harness +6 |
| ③-1 | **页面操作账本（旗舰）** | **P1** | `page-ledger` 18、harness +20、E84 |
| ③-2 | 工作流事件触发（文件夹 / 订阅 / 深链） | P2 | `workflow-trigger` 10 |
| ④-1 | 作业链挂定时/事件任务 | P1 | `job-chain` +6、`task-triggers` +2 |
| ④-2 | 作业链步骤补强（prompt 步骤 / 重试 / 失败通知） | P2 | `job-chain` +8、harness +6 |
| ⑤-1 | 视频防抖（spike 先行） | P1 | spike 报告；落地时 `video-stabilize` 9 |
| ⑤-2 | 音频噪声门 | P2 | `video-audio-fx` +4、harness +5 |
| ⑥-1 | 非破坏裁剪 | P1 | `image-crop` 12、harness +12 |
| ⑦-1 | XLSX 条件格式（读 + 渲染 + 写） | P1 | `xlsx-format` 14、harness +12 |
| ⑦-2 | PPTX 查看器导出带图（PDF / HTML） | P1 | `pptx-export` 12 |
| ⑧-1 | 网络监控 `response.clone()` 手势修复 | **P0** | `network-monitor-gesture` 10 |
| ⑧-2 | 本地化闸门补盲 + 缺失键分诊补齐 | P1 | 闸门自检 + 注入测试 |
| ⑧-3 | PPTX 查看器工具栏窄窗收口 | P2 | 离屏快照 + AX |
| ⑧-4 | 发布包 AppleDouble 清理 | P2 | CI 断言 + 发布包复核 |
| ⑧-5 | 前台守卫的眼睛放后台线程 | P2 | `focus-loan` maxStrayMs < 50 |
| ⑩ | DPP 盘点 + pageAction 进账本验证 | P2 | `dpp-forms` +2 |
| ⑪ | Website 发版日清单 | — | 清单逐项 |
| ⑫-1 | Rust mbox 提取器 | P1 | crate 测试、`sidecar` +4 |
| ⑫-2 | 邮件附件落盘（可裁剪） | P2 | `sidecar` +3 |

---

## 一、浏览器基础

### ①-1 崩溃恢复提示与选择（P2）

**用户场景**：Desire 被系统杀掉或自己崩了。下次打开时，标签页确实回来了，但只有一条
一闪而过的 toast——用户不知道"这是恢复的"还是"本来就在"，也没有"别恢复，给我干净开局"
的选择。更糟的是：窗口自己的会话文件直接恢复时（`SessionRestore.swift:112-121`）**连
toast 都没有**。

**现状依据（PARTIAL）**：
- EXISTS 崩溃判定：`session.running` 哨兵 + `app.cleanExit`
  （`TabManager.swift:1368-1371`）；桥 `/state` 暴露 `launchedAfterCrash`
  （`AutomationServer.swift:7729`）。
- EXISTS 恢复提示：仅"采纳别的窗口会话 / 首页 / 页集 / 新标签兜底"路径有 toast
  （`SessionRestore.swift:135-198`、`ContentView.swift:1228-1236`）。
- MISSING 选择对话框：全仓 `recoveryDialog|restorePrompt|crashPrompt` 0 命中；
  窗口自己的会话恢复路径 `return` 得静默（`SessionRestore.swift:112-121`）。
- MISSING "干净开局"：崩溃后无法一键丢弃上次会话。

**设计契约**：
- 纯逻辑 `CrashRecoveryCore`（Foundation-only）：`decision(launchedAfterCrash:hasSession:
  startupBehavior:previouslyDeclined:)` → `.silent / .prompt(tabCount) / .freshStart`；
  阈值（例如连续第 2 次崩溃不再问、改成常驻提示）也在这里。
- 启动后（首窗出现）弹一个 `CrashRecoveryBanner`（不是 sheet——不阻挡使用）：
  「上次没有正常退出，已恢复 N 个标签」+「从新开始…」+「不再提示」。
  放在 `ContentView` 顶部、现有 toast 同层；三语 + AX。
- 「从新开始」= 关闭当前恢复的标签、开一个新标签页；不删会话文件（下次仍可恢复），
  只在本次启动生效。
- 选择与"不再提示"存 `AppPrefs`（`crashRecovery.notice` / `crashRecovery.lastPrompt`）。
- 桥：`GET /startup/recovery`（launchedAfterCrash、tabCount、提示状态）、
  `POST /startup/recovery {action: freshStart|dismiss|disable}`。

**实现拆解**：core → Store 小状态 → ContentView 横幅 → 桥 → 三语 → E2E。

**验收矩阵**：
- harness +8（判定表、连续崩溃、禁用提示、无会话）。
- E2E `crash-recovery` 12：`SIGKILL` 开发实例 → 重启 → `/state.launchedAfterCrash == true`
  → 横幅截图/桥状态 → freshStart → 只剩新标签页 → 正常 `POST /app/quit` → 重启不再提示。
  杀进程只按 DerivedData 路径（e2e_guard）。
- 离屏/整窗快照：横幅。

**风险与回退**：误报（强制杀掉但用户不在意）→ 只提示一次；崩溃循环 → 第 2 次起不弹
sheet，只保留状态行。回退 = 关闭提示开关，行为回到 v0.9.21。

**依赖与顺序**：批 E（收尾）；不依赖其他项。

**已落地（2026-12-14）**：
- `CrashRecoveryCore.shouldPrompt`（异常退出 + 有标签 + 未禁用）；`CrashRecoveryCenter`
  在首窗出现后评估一次；顶部横幅「上次没有正常退出——已恢复 N 个标签」+
  「从新开始 / 好 / 不再提示」；从新开始开一个新标签页再关掉恢复的标签。
- 桥 `GET/POST /startup/recovery`（状态 + freshStart/dismiss/disable）；偏好键
  `crashRecovery.disabled`（AppPrefs）。
- **验收数字**：harness **7062/0**（新增 5 条判定断言）；E2E `crash-recovery` **13/13**
  （正常退出基线 → SIGKILL 开发实例 → 重启提示可见且报数 → 从新开始只剩 1 个新标签 →
  再正常退出重启不再提示 → 不再提示写偏好）；Debug 零警告；新增 3 条三语键。
- **没有自动覆盖的**：横幅观感/三按钮点按（锁屏，只按桥与 E2E 行为验证）；连续崩溃
  第二次起是否再提示（本版没有做"仅提示一次"的降噪，按当前判定每次异常退出都会提示）。

### ①-2 退出后自动清除浏览数据（P2）

**用户场景**：用 Desire 查完私人内容，希望退出即清干净（Cookie、缓存、localStorage、
IndexedDB、表单数据），而不是每次手动「清除现在」。Safari 有"退出时清除历史与网站数据"，
Desire 只有手动清理。

**现状依据（MISSING）**：
- EXISTS 手动清理：`PrivacySettingsSection.swift:235-347`（Clear Now 按范围）。
- MISSING 自动清理：`Settings.swift:7-187` 无 `clearOnQuit*` 键；终止钩子
  （`DesireApp.swift:636-640`）只做会话/同步/下载收尾。
- MISSING 下次启动前执行：没有 pending-clear 标记。

**设计契约**：
- `Settings.clearOnQuit: [String]`（Optional 存 UserDefaults；空 = 关）：范围
  `cookies / cache / localStorage / indexedDB / formData`（不含历史与下载，避免误删）。
- **退出时只写标记**（`<StorageRoot>/state/pending-clear.json`，带范围与时间）；
  **下次启动、任何 webview 创建之前**执行 `WKWebsiteDataStore.default().removeData`，
  成功后删标记。这样不阻塞退出（BUG-K 的教训：退出路径不许挂异步）。
- 顺序：App 启动最早阶段（`DesireApp.init` / HermeticLaunchGuard 之后），
  `await removeData` 完成再建首窗；失败保留标记并在状态行提示。
- 设置页隐私分区新增开关组 + 说明"下次启动前生效"；桥
  `GET/POST /settings/clear-on-quit`；`GET /startup/pending-clear` 诊断。
- 三语 + AX。

**实现拆解**：core（范围归一/标记 JSON）→ Settings → 启动清理器 → 设置 UI → 桥 → E2E。

**验收矩阵**：
- harness +6（范围并集、标记往返、非法范围忽略）。
- E2E `clear-on-quit` 10：夹具页写 cookie/localStorage → 设置范围 → `POST /app/quit`
  → 重启 → 夹具读回为空、标记已删；未选中的范围保留；正常退出不阻塞（退出耗时 < 5s）。
- 回归：会话恢复仍正常（清理不动会话文件）。

**风险与回退**：清掉登录态（用户选的就是这个）；启动慢（removeData 在首窗前，通常 <1s）；
清理失败 → 标记保留、下次再试。回退 = 默认关，设置项可关。

**依赖与顺序**：批 E；与 ①-1 无关。

**已落地（2026-12-14，退出前执行 + 下次启动补清）**：
- `ClearOnQuitCore`（范围归一/标记编解码）+ `ClearOnQuitStore`（偏好、标记、removeData）；
  `applicationShouldTerminate` 里写标记并走 `terminateLater`（2 秒兜底），没清完的标记
  留到下次启动（`DesireApp.init` 兜底任务）；隐私设置新增「退出时清除」五项；
  桥 `GET/POST /settings/clear-on-quit`、`GET /startup/pending-clear`。
- **验收数字**：harness **7066/0**（新增 4 条范围/标记断言）；E2E `clear-on-quit`
  **12/12**（持久 cookie + localStorage：带清理退出后清空、pending 标记无残留；不开
  范围时两者保留）；Debug 零警告；新增 9 条三语键。
- **边界（如实）**：只清默认 `WKWebsiteDataStore`（档案/容器的独立库不在本版）；正常
  退出路径执行，强杀/超时才依赖下次启动兜底（`DesireApp.init` 的 Task 与首窗创建有
  竞态，首窗内新建的数据可能早于清理）；会话 Cookie 本来就不跨重启，E2E 用 `max-age`
  持久 Cookie 才测得出清理。

---

## 二、Agent 基础

### ②-1 工具三态权限（P1；v0.9.21 明确顺延）

**用户场景**：v0.9.21 的能力页只有开关：关 = 禁用，开 = 回到"每次问"或"总是允许"（取决于
之前沉淀的规则）。用户想要第三档——"这个工具永远别问我，但也没关掉它"——现在只能先让
它问一次、点「总是允许」，或者永远看不到开关的当前语义。

**现状依据（PARTIAL）**：
- EXISTS 两态开关：`ToolGateCore.swift:15-42`（deny/restore）、
  `AgentCapabilitiesView.swift:300-307`。
- EXISTS 审批决策与规则：`ApprovalPolicy.Decision` = allow/deny
  （`ApprovalPolicy.swift:23-26`）；闸门顺序 deny→allow→prompt
  （`AgentSessionStore.swift:5640-5649,5790-5805`）。
- MISSING "询问"作为显式状态：现在 = 没有规则；开关打开时若 `suspendedDecision == .allow`
  会还原成 allow，用户无法主动选择"问"。
- MISSING 三态 UI：能力页只有 Toggle；规则清单只能删（`AgentCapabilitiesView.swift:388-430`）。

**设计契约**：
- 不新增 `Decision.ask`（本版只做全局）：`ToolGateCore.mode(of:rules:)` →
  `.allow / .ask / .deny`（allow 规则 / 无规则 / deny 规则）；
  `setMode(_:toolName:mode:)`：allow → 写/改一条 host=nil allow；ask → 删除 host=nil 规则；
  deny → 写/改 deny（保留 `suspendedDecision` 仅作旧文件兼容，不再作为 UI 语义）。
- 能力页行尾从 Toggle 换成三档 Picker（menu 样式，宽度固定，长列表不跳）：
  「总是允许 / 询问 / 禁用」；关键工具（askUser / useTools）切到禁用仍要确认。
- 旧文件迁移：`suspendedDecision` 存在且 decision=deny → 显示"禁用"（不自动改成 allow）；
  用户主动选"总是允许"才写 allow。
- 桥：`GET /approvals/policy` 每行补 `mode`；`POST /approvals/policy/mode
  {tool, mode: allow|ask|deny}`（保留旧 add/remove 端点）。
- 三语 + AX（Picker 的 accessibilityValue = 当前档）。

**实现拆解**：core 三态函数 + 迁移 → Store `setToolMode` → UI Picker → 桥 → 工具夹具/文档。

**验收矩阵**：
- harness +8（mode 计算、allow/ask/deny 互转、幂等、关键工具确认、旧 suspendedDecision）。
- E2E `agent-tool-toggle` +6（现有 19 → 25）：桥设 ask → 规则消失 → 回合里工具触发审批；
  设 allow → 不再审批；设 deny → 工具不在请求里；关键工具禁用要确认。
- agent-eval E86：allow 档下同一工具连续两次不弹审批（假端点）。
- 回归：`tools` 三项、E83。

**风险与回退**：allow 是全局的（站点级仍可覆盖为 deny/ask？本版不做站点 ask）——文档写明；
误设 allow 的安全面 → 关键工具确认 + 审批历史仍记账。回退 = 保留旧 add/remove 端点。

**依赖与顺序**：批 B；与 ③-1 无依赖。

**已落地（2026-12-14）**：
- `ToolGateCore.Mode`（allow/ask/deny）+ `mode(of:rules:)` + `settingMode`（ask = 删全局
  规则；站点级规则不动）；`ApprovalPolicyStore.setToolMode`；能力页行尾从 Toggle 换成
  菜单式 Picker（标识 `agent.tool.mode.<tool>`，AXValue = 当前档文案）；关键工具切禁用
  仍走确认框。桥 `GET /approvals/policy` 每行补 `mode` + `POST /approvals/policy/mode`。
- **验收数字**：harness **7029/0**（新增 8 条三态断言）；E2E `agent-tool-toggle` 8/8
  + 界面段 13 项跳过（屏幕锁定——**未验**）；`agent-eval E83` 53/53（两态语义未回退）。
  Debug 零警告；新增 3 条三语键。
- **与计划的出入**：没有单独新增 E86——E83 已覆盖 deny/allow 的工具表与硬调，三态迁移由
  harness + E2E 覆盖；站点×工具三态按开放问题 4 留到下一版。
- **没有自动覆盖的**：Picker 菜单项的真实点击（锁屏，界面段整体跳过）；「总是允许」的
  对话级效果（E83 只验工具表；allow 后不弹审批的模型回合没有新 eval）。

### ②-2 消息引用（P2）

**用户场景**：长对话里想问"你刚才第二条说的那个方案，换成 X 会怎样"——现在只能重新描述
或复制粘贴。引用一条消息再问，模型能看到原文与角色，回答更准，也不容易串话题。

**现状依据（MISSING）**：
- EXISTS 消息模型：`AgentMessage.swift:21-24`（id/role/content/toolCalls；无 quote 字段）。
- MISSING 引用：全仓 `quotedMessage|quoteMessage|replyTo|inReplyTo` 0 命中
  （`PlaybookTemplate.replyToMention` 是运营模板，无关）。
- EXISTS 请求序列化：`AgentPromptBuilder` / `AgentRequest` 只发 role+content。

**设计契约**：
- 模型：`AgentMessage.quoted: QuotedMessage?`（`QuotedMessage { messageID, role, excerpt,
  createdAt }`，excerpt ≤ 500 字符；Optional + 手写 `decodeIfPresent`）。
- 序列化：引用放在**用户消息内部**（不是 system）：`<quoted role="assistant">…</quoted>`
  + 新问题；XML 转义；超长截断加 `…`。system 前缀缓存不受影响（引用是回合内容）。
- UI：消息行右键/悬浮「引用」；输入框上方引用 chip（可移除）；发送后气泡显示引用块
  （可点击跳到原消息）。
- 桥：`POST /agent/send {quote?: {messageID, excerpt?}}`；`/agent/messages` 每条带
  `quoted` 摘要；`/agent/trace` 请求体可见引用块。
- 导出 Markdown：引用渲染为 `> ` blockquote。
- 三语 + AX。

**实现拆解**：模型 + 编解码 → 序列化（纯逻辑进 harness）→ 面板 UI → 桥 → 导出 → E2E。

**验收矩阵**：
- harness +6（转义、截断、编解码、旧消息缺键）。
- E2E `agent-quote` 10：假端点抓请求体 → 含 quoted 块且 role 正确；面板 chip 出现/移除；
  发送后气泡引用块；点引用跳转；导出 Markdown 有 blockquote；重启后引用仍在。
- agent-eval E87：引用的原文在请求里。

**风险与回退**：引用含工具结果 → 只允许 user/assistant 文本；引用过长 → 截断；
隐私（引用已在本会话里，不新增泄露面）。回退 = 「引用」菜单不显示。

**依赖与顺序**：批 B；与 ②-1 无依赖。

**已落地（2026-12-14）**：
- `QuotedMessage`（messageID/role/excerpt ≤500/createdAt）+ `AgentMessage.quoted`（Optional，
  旧消息缺键 = nil）；请求组装时把 `<quoted role="…">…</quoted>` 拼进**用户消息副本**
  （XML 转义），落盘正文与气泡保持干净。气泡悬浮条与输入框上方引用芯片；桥
  `/agent/send {quote}`；`/agent/messages` 回 `quoted` 摘要；Markdown 导出为 blockquote。
- **验收数字**：harness **7035/0**（新增 6 条引用断言）；`agent-eval E87` **46/46**
  （请求里有引用块、落盘正文没有、消息带摘要）；Debug 零警告。
- **与计划的出入**：没有单独写 `agent-quote` 定向 E2E——E87 已覆盖请求/落盘/桥三条
  断言，UI 芯片只按代码路径与截图缺省验证；计划里的 E2E 10 条并入 eval。
- **踩坑**：eval 的 `result_requests()` 里**标题生成请求**的 user 也包含同一段文字
  （另一个 payload、没有引用块），取"最后一个匹配"会误判——改取第一个匹配。
- **没有自动覆盖的**：气泡「引用」按钮与输入框芯片的真实点击（锁屏）；引用的长文本
  在窄面板里的换行观感。

---

## 三、浏览器 + Agent 融合

### ③-1 页面操作账本：改过什么、撤得回、导航后还在（P1 · 旗舰）

**用户场景**：让 Agent 填一张十几项的表单、或改一段正文，然后点进另一个页面（或页面自己
刷新了）。回来发现编辑全没了——`undoPageEdit` 的 journal 跟着旧文档一起死了，也没有任何
地方能看见"它到底改了哪几个字段、每个字段原来是什么"。用户想要的不是"重来一遍"，而是
"刚才那几步还能撤/能重做，而且我知道它动了什么"。

**现状依据（PARTIAL）**：
- EXISTS 页面世界 journal：`UserScripts/page-edit-journal.js:11-13`（`batches` 内存、≤10 批）、
  `record`/`__desirePageEditEnd`/`__desirePageEditUndo`；敏感字段过滤 `:16-24`；
  冲突检查 `:126-152`（当前值 ≠ after 就拒撤）。
- EXISTS 双世界撤销：`BrowserToolProvider.swift:152-200`（`undoPageEditBothWorlds`）、
  桥 `/page/undo`（`AutomationServer.swift:9897`）、工具 `undoPageEdit`
  （`BrowserToolProvider+Definitions.swift:2275`）。
- EXISTS 账本去重：`page-edit-journal.js:104-113`（`__desirePageEditStatus` 的 seq/count）。
- EXISTS 审计记录：`AgentActionStore.recordPageEdit`（`AgentActionStore.swift:92-104`）、
  面板 `AgentActionsPanel.swift:6`（pageEdit 行有 Undo）。
- MISSING 跨导航：脚本头注释 `:3` 明说 memory only；`UserScriptLoader.swift:58-61` 每个新
  文档重新注入空 journal；`TabSessionCoordinator` 不保存/恢复批次。
- MISSING redo：全仓 `redoPageEdit|pageEditRedo` 0 命中；脚本只有 undo 栈。
- MISSING 跨导航撤销的正确目标：`AgentActionStore.undoPage`（`:106-120`）总是拿**当前选中
  标签页**的 webview，切标签/导航后要么撤错、要么失败。
- MISSING 桥：没有 `/page/edits` 一类端点；`/page/undo` 只按 steps 撤当前页。

**设计契约**：

**纯逻辑** `PageEditLedgerCore`（Foundation-only，进 harness）：
- `Entry { selector, kind(text|select|check|editable), mode(html|text), before, after,
  label? }`；`Batch { id, tabID, url, createdAt, entries }`。
- `Ledger`：`push`（同 tab 上限 10 批，旧的丢）、`undoStack`/`redoStack` 转移、
  `clear`、`exportJSON`/`importJSON`、`depth`。
- `Conflict`：`canUndo(entry:current:)` / `canRedo(entry:current:)`——现在值必须等于
  after / before；元素不存在、敏感字段、值已变各给原因（英文 key，界面换三语）。
- `redactedSummary`：字段 label 可显示，值一律打码（`•••` 或字符数），桥和 UI 都用它。
- URL 匹配：同 origin + 同 path（query 允许不同）才灌回批次；`about:`/非 http(s) 不灌。

**JS**（`page-edit-journal.js` 增量，保持旧函数名；页面世界与 agentToolWorld 各一本，
批次带 `world` 标记，宿主按两本分别 export/import/undo/redo）：
- `__desirePageEditExport()` → 最近一批 JSON；`__desirePageEditImport(json)` → 灌回
  batches + redo 栈；`__desirePageEditRedo(steps)`；`__desirePageEditStack()` →
  `{ undo, redo }`。
- `__desirePageEditUndo` 改为把弹出的批次推进 redo 栈；redo 反向执行（现在值必须等于
  before，用与 undo 同样的 property setter + input/change 事件）。
- 敏感字段仍然拒绝记录；宿主侧再按 selector/name 过滤一遍（防御）。

**Store/接线**：
- `PageEditLedgerStore`（@MainActor）按 `tabID` 持内存账本；tab 关闭即清。
- `BrowserToolProvider` 在每次 `__desirePageEditEnd` 后读 export，写入账本；`didCommit`
  主框架时若 URL 匹配则 import；`undoPageEdit`/新 `redoPageEdit` 走账本并更新栈。
- `AgentActionRecord` 加 `tabID` / `batchID`（Optional + decodeIfPresent）；撤销/重做按
  record 找到 tab，不再依赖"当前选中页"。

**工具**：新增 `redoPageEdit`（steps 1–10，与 undo 对称）；`undoPageEdit` 描述改成
"跨导航可用；页面变了会拒绝并说明原因"。工具夹具 / 能力页 / `tool-names.txt` 同步。

**桥**：`GET /page/edits?index=N`（批次摘要，值打码）、
`POST /page/edits/undo|redo {index, steps}`、`POST /page/edits/clear`、
`GET /page/edits/stack`。

**UI**：
- 站点面板（SiteControlsView）一行「本页编辑 N 步 · 撤销 · 重做」（N=0 不显示）；
- 「Agent 操作审计」面板 pageEdit 行补 Redo（有 redo 栈时），Undo 按 record 的 tab 走；
- 不新增独立面板、工具栏不加入口。

**三语 + AX + 离屏快照**（`pageedits` = 审计面板的 pageEdit 段）。

**实现拆解**：core+harness → JS → Store/接线 → 工具 → 桥 → UI → E2E → agent-eval → 文档。

**验收矩阵**：
- harness +20：账本上限/栈/冲突矩阵/URL 匹配/敏感过滤/JSON 往返/旧记录缺键。
- E2E `page-ledger` 18：fill → 同 origin 另一页 → 回来 → **redo** 恢复；
  reload → undo（现在值=before）→ 冲突并说明；敏感字段不记录；两个 tab 互不串；
  关 tab 清空；10 批上限；桥摘要值打码；审计面板 Undo/Redo 按 tab 走。
- agent-eval E84：Agent 填表 → 导航 → `redoPageEdit` → 值恢复（假端点）。
- 离屏快照：审计面板 pageEdit 段 + 站点面板行。
- 回归：`popup-block`（同站点面板）、`form-fill`、`tools`。

**风险与回退**：
- 页面变化 → 一律拒绝并说明，绝不猜值。
- 内存：10 批 × ≤50 项 × ≤8KB ≈ 4MB/tab 上限；超出丢旧批（审计记录仍保留）。
- 隐私：不落盘、不跨重启、敏感字段双过滤、桥/UI 打码。
- bfcache / back-forward：批次在宿主，回来时若 URL 匹配就灌；page 自己的状态若已恢复，
  undo/redo 的冲突检查会如实拒绝。
- 回退：设置项 `pageLedgerEnabled`（默认开）关掉即回到 v0.9.21；工具/桥保留。

**依赖与顺序**：批 A（旗舰先行）；core 先于 JS/Store；UI 可后置但同批提交。

**已落地（2026-12-14）**，与设计契约的出入与验收数字：
- 纯逻辑 `PageEditLedgerCore`（批次上限/URL 归一化/载荷解析/摘要打码/导入拼装）+
  宿主 `PageEditLedgerStore`（按 tabID 内存、`didCommit` 回灌、栈深度查询）。
- journal 每批结束经 `pageEditBatch` 消息上报宿主（两本 journal 各带 world 前缀），
  不再只靠工具调用点——`/execute` 驱动的 journal 也能进账本（E2E 因此不需要假模型）。
- 新增工具 `redoPageEdit`、桥 `/page/edits`（列表/栈/undo/redo/clear）、站点面板行、
  审计面板 pageEdit 行 Redo（按记录的 tabID 找回原标签页，不再依赖"当前选中页"）。
- 回灌语义：同 URL（scheme+host+path，忽略 query）的批次以"可重新应用"栈进入页面；
  当前值等于 before 才写 after，否则 conflicts——导航后的页面本来就是 before。
- **验收数字**：harness **7021/0**（新增 12 条 page-ledger 断言）；E2E `page-ledger`
  **23/23**（新实例：记录→打码→敏感字段→导航离开/回来→redo→undo→标签隔离→清空→
  站点面板像素差异）；agent-eval **E84 46/46**（真模型轨迹：fill → 导航 → redoPageEdit）；
  Debug 构建零警告；新增 2 条三语键（xcstrings diff 只有插入）；`dpp-forms` 未受影响的
  DPP 断言留 ⑩。
- **没有自动覆盖的**：审计面板 Redo 按钮的真实点击（AX/人工）；页面自己恢复表单值时的
  undo 冲突路径（设计上如实拒绝，未单独造页）；bfcache 往返（只测了正常导航）。

### ③-2 工作流事件触发（P2）

**用户场景**：录好的一段"打开报表页 → 点导出 → 下载"工作流，只能按分钟/每天/每周跑。
用户希望"订阅源有新文章时""某个文件夹多了文件时""手机点一个深链时"自动跑——现在这些
触发器只挂 prompt 任务。

**现状依据（PARTIAL）**：
- EXISTS 定时工作流：`AgentScheduler.scheduleWorkflow`（`:456-472`）→
  `addBuiltin(kind: "workflow:<uuid>")`；离屏回放 `WorkflowScheduledRunner.swift:1-40`。
- EXISTS 触发器：folder / deeplink / feed（`AgentScheduler.swift:75-99`），
  `TaskTriggerCenter` 按任务分发（`feedDidUpdate` 按 `task.trigger` 过滤）。
- MISSING 触发器绑定到工作流：`addBuiltin` 不带 trigger；`WorkflowPanel` 排程只有
  recurrence（`:240-253`）；任务编辑 UI 只在新任务时配触发器
  （`AgentTasksView.swift:504-590,672-699`）。

**设计契约**：
- `scheduleWorkflow(_:recurrence:trigger:)` 与 `addBuiltin` 接受可选 `TaskTrigger`。
- 工作流排程 sheet 增加「触发」段（无 / 文件夹 / 订阅 / 深链）；敏感步骤工作流仍拒绝。
- 触发跑法与定时一致：离屏 webview、共享档案容器、不占用户标签；触发来源写进运行历史
  （`origin=trigger`），受无人值守 origin/租约规则约束（与任务同口径）。
- 桥 `/workflow/schedule` 补 `trigger`；`/workflow/list` 回显；`/agent/tasks` 行有
  `kind=workflow` + trigger。
- 任务面板显示工作流任务的触发器（图标+摘要）。

**实现拆解**：Scheduler 参数 → TaskTriggerCenter 复用 → UI → 桥 → E2E。

**验收矩阵**：
- E2E `workflow-trigger` 10：文件夹放文件 → 工作流在夹具页跑完；feed 新增条目 →
  同样；深链 `POST /task/trigger`；敏感步骤工作流排程被拒；无触发器任务不受影响。
- harness +2（trigger 归一化）。

**风险与回退**：触发风暴 → 复用 `minIntervalSeconds` 去抖；无人值守 → 沿用租约/锁屏守卫。
回退 = 排程 sheet 不显示触发段。

**依赖与顺序**：批 B；与 ④-1 共享 `TaskTrigger` 归一化。

**已落地（2026-12-14）**：
- `addBuiltin(..., trigger:)` / `scheduleWorkflow(..., trigger:)` 把 `TaskTrigger` 写进
  内置任务；桥 `/workflow/schedule` 接受 `{trigger:{kind,value,…}}`，工具
  `scheduleWorkflow` 接受 `triggerKind/triggerValue/triggerMinIntervalSeconds`；
  `/agent/tasks` 行回显 trigger（已有字段）。
- **验收数字**：E2E `job-triggers` **6/6 结构检查通过、2 项跳过（锁屏：定时投递被
  SessionGuard 挂起）**——排程回执带 trigger、任务行带 trigger、强制触发被接受；
  **offscreen 回放真的点到 /hit 这一条没验**（等解锁后补跑）。
- **与计划的出入**：WorkflowPanel 的排程菜单没加触发器编辑 UI（只做了桥/工具/设置页
  显示）；触发的执行路径与定时工作流共用 `deliverBuiltin`，代码路径未经本次实跑。


---

## 四、浏览器替人干活

### ④-1 作业链挂上定时/事件任务（P1）

**用户场景**：v0.9.21 让作业链能看、能续，但链只能从 Agent 工具或桥手动发起。用户希望
"每天 9 点跑'抓取 → 转换 → 打包'链""文件夹有新文件就跑链"——现在只能排单命令模板或
工作流。

**现状依据（PARTIAL）**：
- EXISTS 作业链：`JobChainCore` / `JobChainRunner`（`JobChainRunner.swift:20-25`）、
  续跑/取消/对账（v0.9.21 ④-1）、面板 `JobChainSection.swift:66-72`。
- EXISTS 调度器：`ScheduledTask`（`AgentScheduler.swift:19-99`）有 prompt / builtin /
  jobTemplate 三条投递分支（`:1003-1100`）。
- MISSING 链绑定：`ScheduledTask` 无 `jobChain` 字段（0 命中）；`deliver` 没有链分支；
  触发器的 `TaskTriggerCenter` 只投 prompt 任务。
- 已知缺陷：`jobTemplate` 分支忽略 `template.steps`（`AgentScheduler.swift:1003-1056`），
  即"多步模板"排程只跑第一步的工具——④-1 顺手修正（链才是多步的正确载体）。

**设计契约**：
- `ScheduledTask.jobChain: String?`（Optional + decodeIfPresent）：非 nil 时到点**不投
  prompt**，按名字启动 `JobChainRunner.start`。
- `deliver` 分支顺序：builtin → jobChain → jobTemplate → prompt；预算/锁屏/夜间窗口
  守卫照旧（链本身不花模型 token，但链里的 prompt 步骤会——④-2 后按步记账）。
- 触发（folder/feed/deeplink）走同一条 `deliver`，所以链自动获得事件触发。
- 启动失败（链不存在/已在跑）→ RunRecord `failed` + 通知（沿用任务失败通知）；
  链终态回写 `lastResult` 与运行历史（链 run id 关联）。
- UI：任务编辑器加「作业链」Picker（无 + 链名）；任务卡显示链名与最近链状态；桥
  `/agent/tasks` 行补 `jobChain`、创建/编辑接受 `jobChain`。
- 简单命令模板保持原样；多步模板文档改为"请用作业链"。

**实现拆解**：模型字段 → deliver 分支 → 与 JobChainRunner/JobEventCenter 接终态 →
UI/桥 → E2E。

**验收矩阵**：
- E2E `job-chain` +6：建任务挂链 → `fireNow` → 链开跑 → 面板出现链运行 → 成功回写；
  链不存在 → 失败记录 + 通知；feed 触发跑链；`jobTemplate` 多步不再"只跑第一步"。
- E2E `task-triggers` +2（触发器与链的组合）。
- harness +4（decode/字段往返）。

**风险与回退**：链与任务重名/重入 → `JobChainRunner` 已有的"运行中不重复启动"；
失败风暴 → 任务重试策略；循环触发 → 链成功后不再回投任务（防环）。回退 = Picker 不显示。

**依赖与顺序**：批 B；与 ④-2、③-2 同批。

**已落地（2026-12-14）**：
- `deliver` 的 jobTemplate 分支：`template.steps` 非空时改走
  `JobChainRunner.start(template:conversationID:)`（此前只启动第一步的命令、多步链被
  静默吞掉）；启动失败写 RunRecord + 失败通知；单命令模板保持原路径。
  `/agent/tasks` 行补 `jobTemplate`。
- **验收数字**：E2E `job-triggers` 的链段：模板保存、任务绑定、强制触发被接受
  **3/3 结构通过**；"链跑完两步"因锁屏被 SessionGuard 挂起而**跳过（未验）**。
- **没有自动覆盖的**：解锁后的真实链推进（等环境）；任务编辑器里的链选择 UI 未加
  （桥 `jobTemplate` 已有）。


### ④-2 作业链步骤补强（P2）

**用户场景**：一条链想加"让 Agent 总结上一步产物，再发通知"——现在步骤只有
`command / officeBatch / imageBatch`，没有 prompt/通知步骤；某一步网络抖动失败，
链直接停（步骤写死 `maxAttempts: 1`），也没有失败通知，只能靠人盯着。

**现状依据（PARTIAL）**：
- EXISTS 三种步骤：`JobChainCore.StepKind`（`JobChainCore.swift:11-13`）、启动器
  `JobChainRunner.swift:145-189`。
- MISSING prompt/通知步骤：`JobChainCore` 无 `prompt`/`notify` 类型；`StepKind` 之外
  的 kind 解析直接失败。
- MISSING 步骤重试：`JobChainRunner.swift:150-155` 硬编码 `maxAttempts: 1`、
  `priority: normal`、`report: nil`；模板/命令本身支持 1–5 次。
- MISSING 链失败通知：链停因只写进 `JobChainRun`/面板，不发通知。

**设计契约**：
- `StepKind` 增加 `prompt`（在离屏/后台 Agent 回合里跑一条提示词，可引用
  `{prev.output}`）与 `notify`（本地通知，标题/正文占位符）；两者都进 `JobChainCore`
  的占位符替换与校验。
- 步骤参数增加 `attempts`（1–5，默认 1）与 `retryOn`（`nonZero` / `always`），
  传给 `BackgroundCommandStore.start`；prompt 步的失败按回合终态判定。
- 链停时发一条通知（失败步、原因、可续跑入口文案）；通知分级沿用任务失败通知；
  面板链行显示重试次数。
- 预算：prompt 步结束把 token 记到发起会话/链（复用 crew 用量记账口径）。
- 工具 `runJobTemplate`/桥 `/job-chain/*` 的步骤定义同步；文档更新。

**实现拆解**：core 步骤类型/占位符 → Runner 启动器（prompt 步接 `BackgroundAgentRunner`）
→ 重试透传 → 通知 → UI/桥/文档 → E2E。

**验收矩阵**：
- harness +6（新 kind 解析、占位符、attempts 钳制、非法步骤拒绝）。
- E2E `job-chain` +8：prompt 步拿到上一步产物 → 输出给下一步；命令步失败按 attempts
  重试；链终态失败发通知（桥可断言通知队列）；通知步发本地通知。
- agent-eval：`runJobTemplate` 新步骤的 E88（可选）。

**风险与回退**：prompt 步烧 token（预算+记账）；通知步在免打扰时段（沿用安静时段规则）；
重试放大副作用（只对幂等步骤建议，文档写明）。回退 = 新 kind 解析不到就不显示菜单项。

**依赖与顺序**：批 B；在 ④-1 之后（同一 Runner）。

**已落地（2026-12-14）**：
- `StepKind` 新增 `prompt`（`BackgroundAgentRunner.run` 跑一条提示词，结果作为链的继续
  信号）与 `notify`（`ProactiveNotificationStore.deliver`）；两者没有 JobStore 作业，
  Runner 用合成 jobID + `finishSyntheticStep` 推进；`statuses(of:)` 为这两类按推进位置
  补 done/running/failed（否则面板显示 unknown）。
- 命令步支持 `attempts`（1–5）与 `retryOn`，不再写死一次；链停止时发一条
  「作业链已停止」通知（原因带步号）。
- **验收数字**：harness **7040/0**（新增 6 条 prompt/notify/重试断言）；E2E
  `job-triggers` **10/10 通过、2 项跳过（锁屏）**——command → notify 链真实跑完两步
  （直接经 `/jobs/templates run`，不经过调度器锁屏守卫）；prompt 步缺参被拒。
- **没有自动覆盖的**：prompt 步的真实模型回合（需要可用模型；只验了校验与合成路径）；
  命令步重试的实际重跑（参数传递已验，失败重试未造）；链停止通知的投递观感。


---

## 五、VideoPro

### ⑤-1 视频防抖（P1 · spike 先行）

**用户场景**：手机/手持拍的素材抖得厉害，调色和字幕都做了，导出还是"家庭录像"。用户
希望一键稳定：路径平滑、边缘不露黑边、强度可调。

**现状依据（MISSING）**：
- MISSING 防抖：VideoPro 全仓 `stabiliz|deshake` 0 命中；`TimelineCore.Clip:21-112` 无
  稳定字段；导出/合成管线（`VideoExportEngine`、`GradedVideoCompositor`）没有运动估计。
- EXISTS 可复用的地基：逐帧读取/写回（`AVAssetReader/Writer`）、CoreImage 合成、
  自动重构图（`AutoReframeCore`，但那是重新构图，不是稳定）。
- 本机硬件/框架：Vision（`VNTrackTranslationalImageRegistrationRequest`、
  `VNGenerateOpticalFlowRequest`）与 CoreImage 的仿射/透视变换都可用。

**设计契约（spike 三条判据，先写报告再决定是否落地）**：
- (a) 运动估计：相邻帧 Vision 配准（平移/相似变换）得到抖动轨迹；场景切点重置。
- (b) 平滑路径：低通/高斯平滑 + 裁剪边距（强度档 low/medium/high 对应边距 3%/5%/8%），
  计算每帧反向变换。
- (c) 渲染：CoreImage 变换 + 既有多轨渲染/编码管线；不露黑边（边距不足时缩放补边）。
- **判据**：合成抖动视频（已知平移轨迹）导出后残余运动下降 ≥60%；无黑边；导出可播放
  且时长/音轨不变；单帧处理开销在 1080p 下 <30ms（本机 Release）。
- 成立 → `VideoFXSettings.stabilize`（off/low/medium/high）+ 检查器开关 + 预设；
  不成立 → 只交 `docs/SPIKE-VIDEO-STABILIZE.md`（数据+原因），功能顺延。
- 既有 `AutoReframeCore` 不合并：防抖是"少动"，重构是"跟人"。

**实现拆解**：spike 脚本（合成轨迹 + 指标）→ 核心（`StabilizeCore` 纯数学进 harness）→
渲染接线 → UI/预设 → E2E。

**验收矩阵**：
- spike：合成视频 3 档，残余运动/黑边/耗时数据表。
- 落地时：harness +8（平滑窗口、边距、切点重置）；E2E `video-stabilize` 9
  （稳定后残余运动阈值、时长/音轨、预设往返、关闭时逐字节不变）；导出抽样目检。
- 无自动覆盖：真实手持素材的观感（用户目检）、滚动快门。

**风险与回退**：运动估计误判（大面积运动物体）→ 置信度低时该帧不校正；裁边过多 →
强度档控制；性能 → 采样/代理媒体。回退 = 默认 off，检查器不显示。

**依赖与顺序**：批 D；spike 先行，结论决定是否继续。

**spike 已执行（2026-12-14）——判据不成立，功能顺延**，详见
`docs/SPIKE-VIDEO-STABILIZE.md`：
- 工具 `tools/stabilize-spike.swift`：Vision 平移配准（320 宽缩略图）→ 移动平均轨迹
  → CoreImage 校正（5–30% 余量）→ H.264 输出 → 输出上复测残余运动。
- **关键数据**：已知轨迹诊断（`--known`）下降 **74.9%**（证明校正应用/渲染链路正确）；
  按估计轨迹的混合抖动最好只有 **+7.7%**，纯水平 +7.7%，多组为负（配准失败/漂移）；
  640×360 约 1ms/帧，1080p 未测。
- **结论**：瓶颈是配准可靠性（低纹理/重复图案返回 0、高频抖动锁错极值、轨迹漂移），
  不是平滑或渲染。**不落 `VideoFXSettings.stabilize`、不暴露开关**；下一版重新 spike
  时改用 homographic tracking + 置信度过滤 + 场景切点 + Kalman/SNG 平滑。
- 本版 ⑤ 主题由 ⑤-2 噪声门承担。

### ⑤-2 音频噪声门（P2）

**用户场景**：室内录音的底噪、键盘声、空调声在降噪后仍有"呼吸感"。噪声门在没人说话时
把通道压到静音，讲话时瞬时打开——播客/对白的最后一道。

**现状依据（MISSING）**：
- EXISTS 降噪（谱减）v0.9.21：`AudioFXSettings.swift:92-95`、`AudioDSPCore.swift:65-68`。
- EXISTS EQ/压缩/限制：`AudioDSPCore.swift:71-90,91,122`。
- MISSING 门/扩展器：`AudioFXSettings` 无 gate 字段；DSP 链无门限级。

**设计契约**：
- `AudioFXSettings.Gate { enabled, thresholdDb(-80…-20), attackMs(1…100),
  releaseMs(20…1000), holdMs(0…500), rangeDb(-80…0) }`；Optional + 手写 decode
  （老工程安全）。
- 链顺序：denoise → gate → EQ → compressor → limiter；**逐采样状态机**（与降噪同样的
  流式要求，不能整段处理 CMSampleBuffer）。
- 预设：对白（-45dB/5ms/150ms）、播客（-50dB/10ms/250ms）；UI 开关 + 4 个滑杆；
  `isActive` 零开销。
- 导出/预览同一链；关闭时逐字节等价（A/B 测试）。

**实现拆解**：core 状态机（harness）→ `AudioDSPCore` 接线 → 设置/预设 → UI → E2E。

**验收矩阵**：
- harness +5（增益曲线、attack/release 时序、hold、range、关闭恒等）。
- E2E `video-audio-fx` +4：静音段衰减到 range；语音段不被削；关闭时与 v0.9.21 导出
  逐字节一致；预设往返。
- 无自动覆盖：听感（用户目检）。

**风险与回退**：门限切掉弱辅音 → 默认阈值保守 + release 不短；流式状态跨块 → 与降噪
同法的绝对位置记账。回退 = 默认关。

**依赖与顺序**：批 D；复用 ⑤-1 的渲染管线改动。

**已落地（2026-12-14）**：
- `AudioFXSettings.Gate`（threshold/attack/release/hold/range，Optional + 手写解码）+
  `AudioDSPCore.GateProcessor`（逐采样包络 + hold，状态跨块）；接在降噪之后、EQ 之前；
  渲染服务按块喂同一个 processor；对白/播客预设带门限；检查器开关 + 阈值/Range 滑杆；
  `/video/edit` 的 audioFX 摘要补 `denoise`/`gate`。
- **验收数字**：harness **7057/0**（新增 8 条门限断言：信号保留、底噪压低、跨块连续、
  hold、旧设置缺键、部分键默认、钳制）；E2E `video-noise-gate` **13/13**（3 段夹具：
  低鸣段掉 ≥15dB、正弦段 ±3dB、旁路/清除回到对照）；Debug 零警告。
- **没有自动覆盖的**：真实人声/呼吸声的听感与门限调参（合成夹具）；检查器滑杆的目测。

---

## 六、ImagePro

### ⑥-1 非破坏裁剪（P1）

**用户场景**：裁完图、做了蒙版和文字，用户发现"再宽一点更好"——现在 `crop(to:)` 已经把
每层位图裁掉了，只能撤销（可能早已被后续操作顶出撤销栈）或者重新打开原图重做。专业工具
的裁剪应该是文档级参数：随时改、随时还原、导出时才落。

**现状依据（MISSING）**：
- EXISTS 破坏性裁剪：`ImageEditorDocument.swift:1954-1966`（`bakeOffsets` + 逐层
  `ImageTransforms.cropped` + 改 `canvasSize`）；拉直+裁剪 `:1971-2000` 同款。
- EXISTS 画布/图层模型：`canvasSize`、`layers[].offset`（`ImageEditorTool.swift:318-339`）、
  导出/合成缓存。
- MISSING 裁剪元数据：文档/工程文件没有 `cropRect`；解码无该键（旧工程安全的设计要补）。

**设计契约**：
- 文档增加 `cropRect: CGRect?`（**内容坐标系**；nil = 全图）与 `contentSize`（位图原始
  尺寸）；`canvasSize` 改为 `displayRect.size`（cropRect ?? content）。
- `setCrop(_ rect: CGRect?)`：钳制到 content、`pushHistory("Crop")`、只改字段、commit；
  `resetCrop()`；`flattenCrop()` 保留旧的破坏性语义（导出/显存吃紧时显式调用）。
- 视图/工具坐标：笔刷、选区、文字、形状的 view→content 映射统一减 `cropRect.origin`；
  合成/缩略图/导出只渲染 `displayRect`。
- 工程文件：`cropRect` Optional + 手写 `decodeIfPresent`；旧工程打开 = nil（全图）。
- 工具/命令：`crop` 改为非破坏（文档写明语义变化）；新增 `flattenCrop`；
  桥 `/image/crop` 返回 `cropRect`。
- UI：裁剪工具拖出实时框（现在已有 `cropRect` 预览状态），回车/「应用」= `setCrop`；
  检查器显示「裁剪：W×H · 重置」；直方图/选区基于 displayRect。

**实现拆解**：文档字段/坐标（最大风险）→ 合成/导出 → 工具/命令 → 工程读写 → UI → E2E。

**验收矩阵**：
- harness +12（rect 钳制/往返、display 计算、旧工程缺键、flatten 等价）。
- E2E `image-crop` 12：裁剪 → 导出尺寸变 → undo → 尺寸还原 → 重开工程 crop 仍在 →
  二次改裁不同矩形 → flatten 后位图真的变小 → 选区/笔刷坐标正确（像素断言）。
- 离屏快照：裁剪检查器。
- 回归：`imagepro-e2e` 相关段（画笔/选区/导出）。

**风险与回退**：坐标映射改漏 → 用像素断言兜底；内存（保留全尺寸位图）→ 大图护栏沿用；
直方图/滤镜范围。回退 = 检查器提供"应用裁剪（flatten）"按钮回到旧行为。

**依赖与顺序**：批 D；与 ⑤ 无依赖。

**已落地（2026-12-14，导出级非破坏；画布不缩小）**：
- `ImageEditorDocument.cropRect`（画布左上原点）+ `displaySize`；`setCrop` 只改字段并进
  历史；`flattenCrop()` 保留旧的破坏性语义；`croppedForExport()` 在导出时裁。
  工程 manifest 新增 `cropX/cropY/cropWidth/cropHeight`（Optional，旧工程安全）。
- 导出（`ImageEditorSession.export` 非 PSD）与批量作业按 cropRect 裁；桥新增
  `setcrop`（rect 或 null）/ `flattencrop` 动作；画布裁剪工具改为非破坏（覆盖层保留、
  Esc 清除）；原 `crop` 动作保持破坏性（既有测试/工具契约不变）。
- **验收数字**：E2E `image-crop` **11/11**（200×120 → setcrop 导出 100×60、撤销回
  200×120、重裁 80×40、null 还原、工程保存/重开仍 100×60、flatten 后画布 100×60）；
  Debug 零警告；新增 2 条三语键。
- **与设计契约的出入**：画布继续显示全图 + 裁剪覆盖层（不把视口缩到裁剪区），因此
  笔刷/选区坐标完全不变；PSD 导出仍是全画布；帧动画导出未接 cropRect。
- **没有自动覆盖的**：裁剪覆盖层的目测与拖拽手感；PSD / 帧动画的裁剪一致性（已知
  未接）。

---

## 七、办公能力

### ⑦-1 XLSX 条件格式（P1）

**用户场景**：打开预算/库存表，条件格式（红绿刻度、数据条、图标集）全丢了，只剩原始
数字；改完颜色规则也没法保存回文件。用户希望"看得见规则、能加一条规则、写完还能用
Excel 打开"。

**现状依据（MISSING）**：
- EXISTS 表格读写/样式：`Features/Agent/SpreadsheetReader.swift:92-93` 只解析数字格式；`SpreadsheetWriter`
  写单元格/样式；查看器网格。
- MISSING 条件格式：全仓 `cfRule|conditionalFormatting|dataBar|colorScale|iconSet` 0 命中。
- MISSING 规则编辑/写回：没有 UI、没有桥端点。

**设计契约**：
- 纯逻辑 `XlsxConditionalCore`（Foundation-only）：
  - 解析：`<conditionalFormatting sqref><cfRule type priority dxfId>` → 规则模型；
    支持 `colorScale`（2/3 色）、`dataBar`、`iconSet`（3/4/5）、`cellIs`（比较）、
    `top10`、`expression`（静态）；未知类型 **原样保留**（写回不丢）。
  - 求值：给定单元格值与规则 → 填充色/数据条比例/图标；只读渲染用。
  - 序列化：新增/删除/改优先级；dxf 样式表增删。
- 查看器：单元格背景色、数据条（overlay）、图标集（SF Symbol 或小图标）渲染。
- 编辑 UI：选中区域 → 「条件格式…」sheet：类型（色阶/数据条/图标/大于/小于/介于/
  前 N 项）、颜色/阈值；列表可删；应用即写回（`.bak` + `unzip -t`）。
- 桥：`GET /documents/xlsx/conditional?path=`、`POST /documents/xlsx/conditional`
  （add/remove）、工具 `editDocument` 新增 `op:"conditional"`。
- 文档：OFFICE-SUPPORT 标注"支持范围/未知规则原样保留"。

**实现拆解**：core 解析/求值/写回 → 查看器渲染 → UI → 桥/工具 → E2E。

**验收矩阵**：
- harness +12（解析、未知规则保留、求值、写回往返、样式索引）。
- E2E `xlsx-format` 14：夹具带三条规则（色阶/数据条/大于）→ 查看器像素/桥读数；
  新增规则写回 → 重开仍在；删除规则 → 重开消失；未知规则写回不丢；`.bak` 存在。
- 离屏快照：条件格式 sheet + 彩色网格。

**风险与回退**：dxf 索引错位（Excel 打不开）→ 写后 `unzip -t` + 夹具用 Excel 校验；
大范围性能（只渲染可见单元格）；公式规则不求值（只按单元格值）。回退 = 只读渲染，
编辑入口隐藏。

**依赖与顺序**：批 C；与 ⑦-2 独立。

**已落地（2026-12-14，只读渲染；写回顺延）**：
- 纯逻辑 `XlsxConditionalCore`：解析 `conditionalFormatting`（colorScale / dataBar /
  iconSet / cellIs / top10 / expression）与 `styles.xml` 的 dxf 填充；sqref 多段解码；
  按 priority 取第一条命中规则；色阶线性插值（3 色分两段）、数据条比例、图标集箭头、
  cellIs 比较、top10 排名；非数值/无范围/未知类型不猜样式。进 harness。
- 阅读器 `Sheet.conditional`；查看器单元格背景色 / 数据条 / 图标；桥
  `GET /documents/xlsx/conditional`。
- **验收数字**：harness **7049/0**（新增 9 条条件格式断言）；E2E `xlsx-conditional`
  **7/7**（最小 xlsx 夹具：四条规则类型/颜色/阈值/操作符/dxf 填充/priority 排序）；
  Debug 零警告。
- **与计划的出入（按范围守卫的可裁剪项）**：**写回没有做**（计划允许"先只读渲染，
  写回顺延"）；主题色（`theme="…"`）无调色板时不硬编码，返回无色；表达式与复杂
  公式不求值。
- **没有自动覆盖的**：查看器里的真实像素观感（数据条/图标在窄列的排布）；写回
  （本版不做）。

### ⑦-2 PPTX 查看器导出带图（P1）

**用户场景**：在 Desire 里看一份带图的 PPT，点「导出 PDF」给同事——导出的 PDF 里图片全
没了，只剩标题和要点。用户要的是"看到什么就导出什么"。

**现状依据（PARTIAL）**：
- EXISTS 幻灯片读取：`PresentationReader.read`（标题/要点/备注/图片/隐藏）；
  `PPTXImageCore.images`（`PresentationReader.swift:66-69`）。
- EXISTS 查看器渲染：`PresentationViewerView`（文本 + 图片）。
- EXISTS 导出入口：`Export PDF…` / `Export PPTX`（`PresentationViewerView.swift:502-516`）。
- MISSING 带图导出：`PresentationWriter.from(slides:)` 每页 `imageData: nil`
  （`PresentationWriter.swift:379-392`）；PDF 导出走 text-only HTML
  （`PresentationReaderCore.swift:77-103`）→ 图片全丢。
- 说明：不是要写 PowerPoint 像素级渲染器——只把查看器版式（标题/要点/图片）带到
  PDF/HTML，导出说明里写清"查看器版式"。

**设计契约**：
- `PresentationExportCore`（Foundation-only）：`html(slides:title:)` 生成自包含 HTML
  （每页一节，图片 base64 data URI，`@page` 尺寸按 16:9/4:3；文本用查看器同一版式），
  `pdfHTML` 同源；图片不可解码 → 占位说明，不整页失败。
- PDF：离屏 `WKWebView` 载入 HTML → `createPDF`（每页一页；图片保留为位图）。
- PPTX 导出：`PresentationWriter.from(slides:)` 带上 `imageData`（单图页的既有能力）；
  多图页只带第一张并在 UI 说明（查看器本来就按单图版式显示）。
- UI：导出 PDF 的菜单项说明"查看器版式"；导出后返回路径；错误统一 `Error: `。
- 桥：`POST /documents/pptx/export {path, format: pdf|html, output?}`；工具
  `editDocument` 新增 `op:"export"`（可选）。
- 文档：OFFICE-SUPPORT 标注版式与图片范围。

**实现拆解**：core HTML/PDF → 导出服务 → UI/桥 → E2E。

**验收矩阵**：
- E2E `pptx-export` 12：夹具 2 页（1 页带图）→ PDF 2 页且图片对象存在（`pdfimages`
  或光栅抽样）、HTML 有 2 个 `<img data:image`；文本在；无图页正常；导出说明可见；
  大图（>8MB）降采样并提示。
- 离屏快照：导出菜单 + 导出后的 PDF 首页（可选）。
- 回归：PPTX 查看器/文本编辑不受影响。

**风险与回退**：字体/版式与 PowerPoint 不同（文档写明"查看器版式"）；大图内存（降采样）；
`createPDF` 需要离屏 webview（已有离屏基础设施）。回退 = 菜单回到 text-only 导出。

**依赖与顺序**：批 C；与 ⑦-1 独立。

**已落地（2026-12-14）**：
- `PresentationReaderCore.html` 接受 `imageData`（按 mediaPath，最多每页 3 张、单张 ≤8MB），
  查看器 `exportPDF` 后台读图后传入；新增桥
  `POST /documents/presentation/export-pdf {path,output,format:pdf|html}`（不覆盖、跳过隐藏页）。
- **验收数字**：E2E `pptx-export-images` **9/9**（最小 PPTX 夹具：HTML 内嵌图片与 alt、
  隐藏页不进导出、拒绝覆盖、PDF 有页对象与图片 XObject）；Debug 零警告。
- **没有自动覆盖的**：真实 PowerPoint 复杂版式/多图的观感（只测查看器版式）；UI 的
  NSSavePanel 导出路径（桥走同一 core）。

---

## 贯穿 ⑧：可靠性与质量

### ⑧-1 网络监控 `response.clone()` 切断手势（P0 · 真实缺陷）

**用户场景**：很多站点"提交表单 → fetch 读 JSON → 成功后 `window.open` / `navigator.share`
/ `requestFullscreen` / `video.play()`"。Desire 装了网络监控后，这些动作会被浏览器当成
**无手势弹窗/播放**拦掉——v0.9.21 ①-1 实测：XHR 在 0ms 也失败，fetch 读完响应体后
开窗被拦，≥999ms 定时器被拦；不读响应体则正常。根因是 `response.clone()` 把响应体分流，
页面自己的 `text()`/`json()` 在手势之外 resolve。

**现状依据（EXISTS 缺陷）**：
- `UserScripts/network-monitor.js:163`：`response.clone().text()` 采集 body；
  大响应/媒体已跳过（`:150-162`），但普通 JSON 仍 clone。
- v0.9.21 ①-1 spike 数据在规划稿 ①-1（`docs/ROADMAP-0.9.21-PLAN.md` 的 spike 段）。
- 影响面：`window.open` / `navigator.share` / `requestFullscreen` / 需手势的 `play()`；
  `form.submit()` 不受影响。

**设计契约**：
- **不再 clone**：对 fetch 返回的 `Response` 实例包 `text / json / arrayBuffer / blob`
  四个读法（own property，不改原型），记录第一次实际读取的内容；页面读到什么，网络面板
  就有什么。
- 页面**没读**的响应：body 列显示"未被页面读取"（`bodyUnread: true`）；DevTools
  Network 面板打开时（宿主标志）才额外延后一拍 clone 采集，并在文档里写明这是调试档的
  取舍（可能影响该页后续读体）。
- 保留 256KB / `video/*` / `audio/*` 跳过；XHR 路径不动。
- 双读/异常读法（`Response.prototype.text.call(r)`）绕过包装 → 记"未采集"，不报错。

**实现拆解**：JS 改写 → DevTools body 列文案/字段 → 宿主不变 → E2E。

**验收矩阵**：
- E2E `network-monitor-gesture` 10：夹具 fetch→`text()`→`window.open`（站点允许）→
  弹出；网络日志仍有 body；不读体的请求 → `bodyUnread` 标记；>256KB/媒体跳过；
  XHR 链路照旧；`getNetworkLog` 工具仍能读到体；DevTools 面板打开时未读体可采。
- 回归：`popup-block` 20、`devtools` 相关段、agent 的 `getNetworkLog`。

**风险与回退**：页面不读的体看不到（DevTools 打开时可补）；包装 own property 与冻结的
Response（罕见）→ try/catch 回退到只记元数据。回退 = 移除 body 采集（面板只看头）。

**依赖与顺序**：批 A（与旗舰同批，都是 WebView/页面层）。

**已落地（2026-12-14）**：
- `network-monitor.js` 不再 `response.clone()`：包住该 Response 实例的
  `text/json/arrayBuffer/blob`，页面读到什么就记什么；没人读 → `bodyUnread` 标记
  （`NetworkRequest.bodyUnread` + 面板"未被页面读取"）。DevTools Network 面板打开时
  （`window.__desireBodyCapture`，由 `DevToolsPanel` 在网络页签出现/消失时同步）才
  延后 250ms 补采未读体——调试档的取舍。
- **验收数字**：E2E `network-monitor-gesture` **5/5**（读完响应体后 `window.open`
  返回真窗口、`/windows` 里有 popup、网络日志仍有 body、未读体 `_bodyUnread`）；
  Debug 零警告；新增 1 条三语键。回归面：`popup-block`、`devtools` 相关段未跑
  （本版 190 按需点名时覆盖）。
- **没有自动覆盖的**：页面用 `Response.prototype.text.call(response)` 绕过包装
  （主动记"未采集"）；DevTools 面板打开时的补采路径（只按代码路径论证）。

### ⑧-2 本地化闸门补盲 + 缺失键分诊（P1）

**用户场景**：把界面切成中文/繁体，某些按钮/提示还是英文——因为闸门只检查
`Text/Button/Label` 字面量，别的上下文（LabeledContent、.help、菜单、String(localized:)）
漏了也没人发现。

**现状依据（PARTIAL）**：
- `tests/check-localization-coverage.py:33-35` 规则 2 只匹配 `Text|Button|Label\(`；
  插值键规则 1 已覆盖（F5）。
- 2026-12-13 扫描：全应用**不含插值的缺失键 244 个 / 46 个文件**（What's New 目录 42、
  视频多轨 29、表单填充 24 等；部分自带三语或属内部文案）。
- 没有 allowlist 机制，无法"补完前先不红"。

**设计契约**：
- 扩展字面量上下文：`LabeledContent / Toggle / Picker / Section / .help( /
  .accessibilityLabel( / .accessibilityHint( / String(localized: / Text(verbatim`（排除）。
- 新增 `tests/localization-allowlist.txt`：明确"内部/调试/不翻译"的键，逐条注释原因；
  未在目录且未在 allowlist 的键 → 失败。
- 补齐三块高频用户可见文案（What's New 42、视频多轨 29、表单填充 24 ≈ 95 条），其余
 按"用户可见 vs 内部"分诊：可见的补，内部的进 allowlist。
- 注入测试：临时加一个假键 → 闸门必须红；删除后绿。进 `tests/run.sh`。

**验收矩阵**：闸门在树上绿；注入测试红；`check-localization-coverage.py` 自检；
三语文件 `git diff` 只有插入（沿用 xcstrings 就地插入纪律）。

**风险与回退**：误报内部字符串 → allowlist；翻译量大 → 分诊 + 分批。
回退 = 保留旧规则，只开 allowlist 检查（不推荐）。

**依赖与顺序**：批 A/B 之间（文案修改会碰 xcstrings，避免与 ②/③ 的 UI 同批冲突）。

**已落地（2026-12-14）**：
- 闸门上下文扩到 `LabeledContent/Toggle/Picker/Section/Menu` 首参、`.help`/`.accessibilityLabel`/
  `.accessibilityHint`/`.navigationTitle` 与 `String(localized:)`；新增
  `tests/localization-allowlist.txt`（只放确实不该翻译的键，当前为空）与 `--self-test`
  探针（`tests/run.sh` 每次跑）。
- **存量 214 条缺失键全部补齐**（不是只补计划里的 95 条）：92 条高频（What's New 42、
  VideoPro 26、表单预览 24）+ 118 条其余（作业/原生消息/图片透视/遥控/启动台/DPP 等）
  + 4 条中文键补 en；目录 7119 → **7330 键**，`check-localization-coverage.py` 绿。
  xcstrings diff 只有插入（+3384 行 / +1472 行两批）。
- **没有自动覆盖的**：译文观感（中文/繁体表述由我按术语表统一，没有母语者复核）；
  动态拼接的菜单项（`Text(someVar)`）仍依赖目录里已有键。


### ⑧-3 PPTX 查看器工具栏窄窗收口（P2）

**用户场景**：新实例默认 900pt 宽，PPTX 查看器头部六个文字按钮把「复制 Markd…」
「导出 Markd…」挤成同形截断（v0.9.19 起就有）。

**现状依据（EXISTS 缺陷）**：`PresentationViewerView.swift:105-157` 固定 HStack、
六个文字按钮；默认窗口 `DesireApp.swift:184` 900×600；无 `ViewThatFits`/溢出菜单。

**设计契约**：`ViewThatFits` 两档（宽：全部按钮；窄：保留「导出 PDF」+ 一个「更多」
Menu 收纳其余）；AX 标识不变；900/1100 两档快照。

**验收矩阵**：离屏快照 + AX（按钮 frame 不重叠、菜单项可点）；回归查看器导出。

**风险与回退**：菜单收纳后快捷键？这些按钮无快捷键，无影响。

**依赖与顺序**：批 C（与 ⑦-2 同文件区，一起验证）。

**已落地（2026-12-14）**：头部按宽度（<1020pt）切成两档——窄档保留「导出 PDF…」，
「编辑文本 / 插入图片页 / 复制 Markdown / 导出 Markdown / 导出 PPTX」收进「更多」
菜单（标识 `pptx.more`）；`onGeometryChange` 驱动。Debug 零警告。
**没有自动覆盖的**：900pt 下的观感与菜单点按（锁屏，无查看器快照；只按代码路径）。

### ⑧-4 发布包 AppleDouble 清理（P2）

**用户场景**：用命令行 `unzip` 解开 Desire 发布包，`codesign --verify` 报"封印损坏"——
因为 zip 里带了 `._` AppleDouble 文件（v0.9.20 发布包里的
`BGEZh.mlmodelc/._metadata.json`）。访达/`ditto -x -k` 不受影响，但自动化与审计会被绊。

**现状依据（EXISTS）**：`.github/workflows/release.yml:106,179` 用
`ditto -c -k --keepParent`；已知条目在 `docs/ROADMAP-0.9.21-PLAN.md:1179`。

**设计契约**：两处加 `--norsrc`（并视需要在压缩前 `dot_clean "$APP"`）；CI 增加断言
`unzip -l "$ZIP" | grep -q '/\._'` 必须无命中；发布后复核 `unzip` + `codesign --verify`。
不改资产命名/SHASUMS 格式。

**验收矩阵**：下一次发版的 zip 无 `._` 条目；`ditto -x -k` 与 `unzip` 解出的 app 均通过
签名校验；`release-smoke.py` 48/48。

**风险与回退**：`--norsrc` 会不会丢 xattr？签名封印校验以解包后 codesign 为准；
如果影响签名，回退到 `dot_clean` 方案。

**依赖与顺序**：批 E；需要推送后看 CI。

**已落地（2026-12-14）**：两处 `ditto -c -k` 加 `--norsrc`，压缩后 CI 断言
`unzip -l | grep '/\._'` 零命中（命中即步失败）。**没有自动覆盖的**：真实发布包要到
下一次云端发版才能验证（本地无法产出双架构包）；`--norsrc` 不改变签名封印，发布后
仍按老规矩 `ditto -x -k` + `codesign --verify` 复核。

### ⑧-5 前台守卫的眼睛放后台线程（P2）

**用户场景**：后台自动化实例被 AppKit 偶发激活后，要等主线程的
`didBecomeActive` 通知才归还，实测占用 50–135ms；用户正在打字时可能吃掉一次按键。
把"我发现自己在最前"的探测放到后台线程，可把占用压到 <50ms。

**现状依据（PARTIAL）**：`AutomationServer+Focus.swift:70-112` 用
`NSApplication.didBecomeActiveNotification`（主队列）；归还重试 50ms×40。

**设计契约**：后台 `DispatchSourceTimer`（100ms）读
`NSWorkspace.shared.frontmostApplication`，与本进程 PID 比较；命中且未借用 → 主线程
`returnStrayForeground()`；保留现有通知作为兜底；计数/日志口径不变；确认
`NSRunningApplication` 跨线程读取的行为（pool 里点名的前置）。

**验收矩阵**：`focus-loan` E2E 连跑 3 次，`/state.focus.maxStrayMs < 50`；无借用时不误还；
借用中不还；`strayActivations` 计数正确。

**风险与回退**：后台读 NSWorkspace 的线程安全 → 只用 `frontmostApplication` 的
bundleIdentifier/PID（文档化的线程安全读）；误判 → 主线程二次确认 `NSApp.isActive`。
回退 = 保留通知，timer 关掉。

**依赖与顺序**：批 E（测试基建）。

**已落地（2026-12-14）**：`startGuardingForeground` 增加后台 `DispatchSourceTimer`
（20ms）读 `NSWorkspace.shared.frontmostApplication`，发现自己是前台就跳主线程归还；
主线程 `didBecomeActive` 通知保留为兜底。`focus-loan` E2E 的 `maxStrayMs` 断言从
<1000ms 收紧到 **<50ms**，25/25 通过。**没有自动覆盖的**：锁屏/输入法繁忙时的极端
调度延迟（20ms 轮询仍可能被系统合并）。

### ⑧-6 v0.9.21 未验项收口（P0 欠账，非功能项）

- `agent-tool-toggle` 后加的 3 条界面检查在锁屏时没跑 → 解锁后补跑一次（`--no-activate`）。
- 设置页弹窗开关、任务卡新行（时区/关键词/链）没有目检 → 补两张整窗截图。
- `permissions-e2e` 20/21 的唯一红项是它自己的"实例在前台"前置 → 用借用前台跑一次。
- 这些是验收记录，不是新功能；数字补进 v0.9.21 规划稿状态段。

---

## 可选轨道

### ⑩ DPP 持续完善（每版盘点）

**盘点结论**：契约 / Studio / spec+SDK / 网站文档 / 桥 / 测试均无缺口；
`docs/DPP-IMPLEMENTATION-STATUS.md` 唯一待办是"规范与 Schema 公开托管"（部署动作，用户执行）。
**本版取一件**：DPP `pageAction` 的填表/勾选是否进页面账本——代码路径走同一套工具
（`BrowserToolProvider+DOMTools.swift:1632` 调用 `recordPageEdit(tool: "pageAction")`），
③-1 落地后补一条 `dpp-forms` 断言（DPP 驱动的编辑可撤销/重做，敏感字段不记录）。
无协议变更。
**已落地（2026-12-14）**：`dpp-forms` 新增 2 条断言（填表进账本、账本不露原值），
E2E **15/15**；DPP `pageAction` 与 `fillForm` 共用同一 journal/账本路径（本次用
`fillForm` 驱动验证，未单独造 pageAction 夹具）。盘点结论：契约/Studio/spec/SDK/
桥/测试无缺口，唯一待办仍是规范托管部署（用户手工）。

### ⑪ Website 定期更新

**本版（2026-12-14）**：按 `docs/VERSION-PLANNING.md` §4.2 发版日清单执行——版本号/
构建号、下载链接与 SHASUMS、What's New 0.9.22 亮点与截图、sitemap/llms.txt 对齐；
DPP spec 无变更；FAQ 未改（不改则跳过 `check_faq_sync.py`）。**线上部署仍是手工步**
（用户执行），本地只保证 `website/` 与当版 tag 对齐。

发版日清单：版本号/构建号、下载链接与 SHASUMS、What's New（0.9.22 亮点 + 截图）、
sitemap/llms.txt、FAQ JSON-LD（若改 FAQ，跑 `tools/check_faq_sync.py`）、DPP spec
（本版无变更）。季度巡检不在本版。

### ⑫ desire-tools（Rust 扩展）

**⑫-1 mbox 提取器（P1）**：`crates/ext/extract` 支持 eml/msg 但没有 mbox 归档。
按 mboxrd 规则（行首 `From ` 分隔）解析消息，复用既有 MIME/编码工具（QP/base64/
charset 主体解码、GBK 回退），输出 Markdown：每条消息 `## N — subject — date`，
正文截断 + 附件名/大小列表；上限 500 条。`readDocument` 路由 `.mbox`，工具说明与
`DocumentText.kind` 同步。测试：夹具 2 条消息（QP + base64 各一、1 个附件、GBK 主题）。
**⑫-1 已落地（2026-12-14）**：`crates/ext/extract` 新增 `mbox` 分发与
`mbox_parts`（mboxrd 切分、`>From ` 还原、复用 eml 的头/正文/附件解析、500 条上限、
UTF-8/Windows-1252 回退）；`readDocument` 的邮件分支接 `.mbox`（`Email text (mbox…)`），
`AttachmentCore.kind` 把 mbox 归 `.text`。Rust **35 项**（新增 1 条）、`email-extract`
E2E **12/12**（新增 5 条：两条消息、正文、mboxrd 转义、附件清单）；`scripts/check-rust.sh`
（fmt/clippy/test）全过；Debug 零警告。
**没有自动覆盖的**：真实大邮箱（>500 条只验上限代码路径）、mboxcl/mboxcl2 变体与非
UTF-8 大型归档。

**⑫-2 邮件附件落盘（P2，可裁剪）**：eml/msg/mbox 的附件字节目前只取名字/大小
（`lib.rs:160,1626,1891` 丢弃内容）。新增 sidecar 操作/tool `saveEmailAttachments`
（file, dir 默认下载目录），文件名清洗（拒绝 `/`、`..`、控制字符），重名追加 `-1`，
返回路径/大小列表；审批定级 sideEffect。E2E `sidecar` +3。

---

## 统一验证矩阵

| 条目 | harness | 定向 E2E | agent-eval | 离屏 / AX |
|---|---|---|---|---|
| ①-1 | +8 | `crash-recovery` 12 | — | 横幅整窗截图 |
| ①-2 | +6 | `clear-on-quit` 10 | — | 设置页快照 |
| ②-1 | +8 | `agent-tool-toggle` +6 | E86 | 能力页 Picker 截图 |
| ②-2 | +6 | `agent-quote` 10 | E87 | 引用 chip 截图 |
| ③-1 | +20 | `page-ledger` 18 | E84 | 审计面板 pageEdit 段 + 站点行 |
| ③-2 | +2 | `workflow-trigger` 10 | — | 排程 sheet |
| ④-1 | +4 | `job-chain` +6、`task-triggers` +2 | — | 任务卡链行 |
| ④-2 | +6 | `job-chain` +8 | E88（可选） | 链行重试徽章 |
| ⑤-1 | +8（落地时） | spike 报告；`video-stabilize` 9 | — | 检查器截图 |
| ⑤-2 | +5 | `video-audio-fx` +4 | — | — |
| ⑥-1 | +12 | `image-crop` 12 | — | 裁剪检查器 |
| ⑦-1 | +12 | `xlsx-format` 14 | — | 条件格式 sheet + 网格 |
| ⑦-2 | 0（HTML 纯逻辑可加） | `pptx-export` 12 | — | 导出菜单 |
| ⑧-1 | — | `network-monitor-gesture` 10 | — | — |
| ⑧-2 | 闸门自检 + 注入 | — | — | — |
| ⑧-3 | — | — | — | 900/1100 快照 + AX |
| ⑧-4 | — | 发布包复核 | — | — |
| ⑧-5 | — | `focus-loan` ×3 | — | — |
| ⑩ | — | `dpp-forms` +2 | — | — |
| ⑫-1 | Rust 单测 | `sidecar` +4 | — | — |
| ⑫-2 | Rust 单测 | `sidecar` +3 | — | — |

**登记**：新定向区进 `tests/targeted.json`；E84–E88 进 `tests/agent-eval.py` 的 CASES 并过
`check-eval-registry.py`；新工具 `redoPageEdit` / `saveEmailAttachments` 同步
`tests/fixtures/tool-names.txt`（`check-capture-actions.py --fix`）；用户可见行为用
`python3 scripts/changelog.py add <Type>` 写 Unreleased；当版亮点进 `WhatsNewCatalog`（≥3 条三语）。

---

## 批次与依赖

- **批 A（旗舰 + 真缺陷 + 闸门）**：③-1、⑧-1、⑧-2。③-1 先 core→JS→Store→工具→桥→UI；
  ⑧-1 与 ③-1 同属页面层，同批验证。
- **批 B（Agent 权限/引用 + 触发编排）**：②-1、②-2、③-2、④-1、④-2。
  ③-2/④-1/④-2 共享 `TaskTrigger` 与调度器改动，一起构建。
- **批 C（办公交付面）**：⑦-1、⑦-2、⑧-3。PPTX 查看器两处（⑦-2/⑧-3）同文件区。
- **批 D（专业工具）**：⑤-1（spike 先行）、⑤-2、⑥-1。
- **批 E（收尾）**：①-1、①-2、⑩、⑫-1、⑫-2、⑧-4、⑧-5、⑪、⑧-6 欠账补跑。
- 每批独立构建（Debug 零警告）、每项一个已验证提交；开发期只提交不推送。

依赖关系：
- ③-1 → ⑩（DPP 断言复用账本）
- ④-1 → ④-2（同一 Runner）
- ⑦-2 ↔ ⑧-3（同一查看器）
- ①-2 独立于 ①-1
- ⑤-2 复用 ⑤-1 的渲染管线（若 ⑤-1 spike 不落地，⑤-2 仍独立可做）

---

## 发版闸门（按 2026-12-13 口径）

- **功能项验收在落地时完成**：每项只跑自己的定向检查 + harness，数字记进本稿，发版不重跑。
- **调度前**：`scripts/release-gates.sh 0.9.22`（默认 = Release 增量构建零警告 + Release
  冒烟，全自动约 8 分钟）→ 回执提交；`release.sh` 未见有效回执拒绝调度。
- **按需闸门**（本版改了 WebView 页面层 ③-1/⑧-1、Agent 工具表 ②-1、调度器 ④-1、
  会话循环 ②-2，各点名一次）：`--only 190`、`--only agentEval`；
  `--only perf` 仅当 ③-1/⑧-1 的改动进了 WebView 创建或页面生命周期路径（预判：不改
  创建路径，perf 可 not_run + 原因）。
- harness / Rust（fmt + clippy + 测试）/ What's New 由 `release.sh` 自带。
- 本地化闸门：本版改文案（①-1/①-2/②-1/②-2/③-1/③-2/④/⑤/⑥/⑦/⑧-2），跑
  `check-localization-coverage.py`。
- 只在用户说「发」之后调度；runner 固定 `xcode-27`。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- agent-eval（E84–E88）/定向 E2E（逐区数字）：
- 190 / 冒烟 / perf（回执逐项；`not_run` 的写原因）：
- clean build：
- ⑤-1 spike 结论：
- 未跑项与原因：
- 裁剪项与原因：

---

## 附：已核实的候补池（本版不做，下一版从这里取）

> 2026-12-14 用类型名 / API 名 / 字符串三种写法 grep 复核；取用时仍要重新核对行号。

| 候选 | 状态 | 证据 | 量级 |
|---|---|---|---|
| 回复多候选 / 变体 | PARTIAL | 只有 `regenerate()` 删除重来：`AgentSessionStore.swift:1914-1922`；无变体列表/保留旧答案 | M |
| 应用内评估运行器 | PARTIAL | 只有夹具导出（`AutomationServer.swift:574-579`），运行器在 `tests/agent-eval.py` | M |
| 会话 JSON 导入导出 | PARTIAL | Markdown 导出在（`AgentConversationExport.swift:7-35`）；无 JSON/导入 | M |
| 划词动作自定义 | MISSING | 固定 8 个动作（`SelectionAIBar.swift:5-17`、`SelectedTabContent.swift:358-420`） | M |
| persona 作为子代理/crew 角色 | MISSING | `spawnSubagent` 只收 task/maxSteps/isolated（`BrowserToolProvider+Definitions.swift:716-728`） | M |
| 搜索看不到工具输出/思考 | PARTIAL | `AgentMessageSearch.swift:8-17` 只扫 content | S |
| 压缩后的回合不可交互 | PARTIAL | 归档命中只给 5 条纯文本（`AgentPanel.swift:1148-1171`） | M |
| 任务 DAG / 条件边 | MISSING | 只有线性 `chainTo` 与命令 `after` 扇入（`TaskChainGraph.swift:33-36`） | M |
| 作业链步骤词表 | PARTIAL | 只有 command/officeBatch/imageBatch（`JobChainCore.swift:11-13`）— 本版 ④-2 扩展提示词/通知 | — |
| 触发词表（每月 / 一次性 / webhook） | PARTIAL | 只有 everyMinutes/daily/weekly；folder/deeplink/feed（`AgentScheduler.swift:20-25,75-99`） | S |
| 600s/2h 只有偏好没有设置 UI | PARTIAL | `BackgroundAgentRunner.swift:98-116` 预置在 defaults；设置页没有 | S |
| 下载限速只有桥没有 UI | PARTIAL | `DownloadStore.swift:1565`、`/downloads/limit`；面板无入口 | S |
| 鼠标手势不可自定义、开设置不回溯已开标签 | PARTIAL | 五条固定轨迹（`MouseGestureTrail.swift:8-24`）；`Tab.init` 才挂 | S–M |
| 平滑滚动 / 双指灵敏度 | MISSING | 0 命中；WebKit 系统默认 | M |
| 纯文本缩放（只放大文字） | MISSING | 只有 pageZoom + 最小字号（`Settings.swift:118-128`、`TabManager.swift:213-220`） | M |
| 崩溃恢复对话框 | PARTIAL | 本版 ①-1 | — |
| 退出自动清除浏览数据 | MISSING | 本版 ①-2 | — |
| 页面编辑点击账本（点击也可回放） | MISSING | journal 只记表单/正文（`page-edit-journal.js:11-13`） | M |
| 形状布尔 | MISSING | 只有选区布尔（`ImageEditorRaster.swift:1158-1182`） | M |
| 自动对齐旋转/缩放 | PARTIAL | 平移 SAD（`LayerStackCore.swift:52-95`） | M–L |
| 动图导入为帧图层 | MISSING | 载入只取第一帧（`ImageTransforms.swift:193-200`） | M |
| 音视频联动 clip group | MISSING | `TimelineCore.Clip` 无 linkID | M |
| 去闪烁 / 去隔行 | MISSING | 0 命中 | M |
| 图片序列导入（编号帧） | MISSING | 只能单张 `addimage`（`VideoProCommands.swift:62-65`） | S–M |
| 嵌套序列 / 10-bit HDR | MISSING | — | XL / M–L |
| 内容识别填充升级（PatchMatch） | PARTIAL | 相邻矩形克隆（`ImageEditorRaster.swift:1484-1505`） | L |
| PDF 压缩 | MISSING | `PDFBatchCore.swift:7-22` 只有合并/拆分/提取/旋转 | M |
| PDF 对比 | MISSING | 0 命中 | L |
| PDF 内容流级涂黑 | PARTIAL | 整页栅格化（`PDFSecurity.swift:82-113`） | L–XL |
| DOCX 域代码 / 文本框 | PARTIAL | 明确只读（`DocxParagraphCore.swift:7-48`） | M |
| 表格大表虚拟化（>5000 行） | PARTIAL | 硬上限 5,000×100（`SpreadsheetViewerView.swift:157-160`） | M–L |
| 白板自由画布 | MISSING | 有序块列表（`WhiteboardSpec.swift:4`） | L |
| 扩展商店 / 真 Service Worker | PARTIAL | 本地导入 + 常驻 webview | XL / L |
| 前台守卫眼睛（本版 ⑧-5） | PARTIAL | `AutomationServer+Focus.swift:70-112` | — |
| 仍依赖前台的旧用例 | PARTIAL | `release-smoke.py:205`、`imagepro-e2e.py:85`、`capture-e2e.py:182`、E23/E28/E56–59 | M |
| 发布包 AppleDouble（本版 ⑧-4） | EXISTS 缺陷 | `BGEZh.mlmodelc/._metadata.json`（v0.9.20） | — |
