# v0.9.46 规划稿（2026-12-21）—— 找得着 · 保得真 · 接得上

> **状态**：**已发版（2026-12-21，tag `v0.9.46` → `e9e97137` / 构建 **687**；闸门回执 `c81d614b`；`release/v0.9.46` 已合回 main）**。八项均完成实现、harness/定向 E2E/回归/静态门与 Debug 构建验证；分支 `feat/v0.9.46`（基线 `main` / `d42bac84`，规划提交 `e961e2a5`）。发版签名说明：Apple Development 证书当日被吊销，按 `legacy-rollback` 用旧稳定自签 `Desire Local Signing` 发布（见 §17）。详见 §16/§17。
> **基线**：`main` / `d42bac84201976aefd177d2bc82c7b3ed9632d47`。**v0.9.45 已发版**（2026-12-20，tag `v0.9.45` → `503b3702` / 构建 **686**；闸门回执 `66b0702d`，harness **10164/0**，本地化 **10495** 键，What's New **51** 条最新 **0.9.45**，八项 E2E 344/344，Debug clean build 0 警告，双架构 Release 各 0 警告；见 [ROADMAP-0.9.45-PLAN.md](ROADMAP-0.9.45-PLAN.md) §16/§17）。**当前 `main` 另含两组未发版先行专项**（2026-12-21）：VideoPro 专业化首批+第二批（`f90ac1b9`、`18a49bd2`、`ea86a29d`；文档 `9ebc6b36`）与 APIDebug 优化专项（`bbd98c13`；文档 `d42bac84`）；定向登记已 **377** 面、本地化 **10505** 键、`CHANGELOG.md [Unreleased]` 已有其条目、What's New 仍 **51** 条最新 0.9.45（未发版）；见 §9。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) 候选池（§2.9 v0.9.45 审计发现）、[IMPROVEMENT-ANALYSIS-2026-12-16.md](IMPROVEMENT-ANALYSIS-2026-12-16.md)、[ANALYSIS-THEMES-2026-12-16.md](ANALYSIS-THEMES-2026-12-16.md) 及七份主题分析、[OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md](OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md)、[VIDEOPRO-PROFESSIONAL-UPGRADE.md](VIDEOPRO-PROFESSIONAL-UPGRADE.md)、[APIDEBUG-IMPROVEMENTS.md](APIDEBUG-IMPROVEMENTS.md)。分析/候补文档只作取项辅助参考，不是事实结论或范围约束；2026-12-21 对 `main` `d42bac84` 重新逐主题 grep/读码复核，选出并引用候选 ID：**B-17、A-18、F-18、W-18、V-18、I-17、O-21、P-19**；未取的合理候选（B-18、A-17、F-17、V-19、I-18、O-19、O-20、P-18）与先行专项剩余路线留在 §14.3 与候补池后续迭代逐步完善。
> **版本号规则**：0.9 段内按 patch 0.9.46 排；每个已验证条目独立 commit；不推送/不合 main/不发版直到用户明确说「发」。
> **主题**：八主题各 ≥1 新项：⑤ **V-18** 时间线 In/Out 点与范围导出（**P0 旗舰**）+ ① **B-17** Reader 视图内查找与打印一致 + ② **A-18** 会话 fork 谱系与分支导航 + ③ **F-18** DPP Action 参数契约审批前预检 + ④ **W-18** 触发决策日志与 webhook runId 关联 + ⑥ **I-17** `.desimage` 帧序列/逐帧延时往返 + ⑦ **O-21** CSV/TSV 方言（分隔符/编码/BOM/换行）保留 + ⑧ **P-19** Runbook 自定义步骤/备注/手动完成记录。可选轨道：⑪ DPP 由 ③ F-18 承担（§10 盘点），⑫ Website 无改版，⑬ desire-tools 无 Rust 改动。
> **核实先于规划（已排除“看起来缺、实际已存在”与不重复事项）**：
> - `TimelineCore.Project`/`VideoExportVerification.expected`/`VideoExportAttempt`/`VideoExportQueue` 已有 `range` 导出参数、期望时长校验与队列存储；`VideoEditorStore` 的源/片段 In Point/Out Point 是**源内裁剪**（`SourceMonitorSheet`/`VideoEditorToolView`），不是时间线范围——V-18 只补 Project 持久化/UI/范围导出/重试/parity 范围支持，不重做导出引擎或源裁剪。
> - `BrowserState` 已有 `isReadingMode`/`readerContent`/`readerTitle`，`ReaderView` 已有独立 `WKWebView` + `ReaderController`，`FindBar` 已有大小写/整词/跨标签查找；B-17 只补共享 controller、reader 目标路由与打印目标，不重做提取/排版/查找栏。
> - `Conversation` 已有手写 Codable + 可选字段先例，`forkConversation` 已复制历史并追加说明；A-18 只补可选 `forkOrigin`、谱系 Core、导航 UI/桥，不从旧标题前缀猜谱系，不改消息复制/系统提示/继承语义。
> - `pageAction` 执行期已有 required/number/boolean 校验（`BrowserToolProvider+DOMTools.swift:1461-1481`），`DPPStudioValidationCore`/`/dpp/studio/validate` 已存在；F-18 只把同一规则抽为 Foundation-only Core、前移到审批前/复用执行期/补桥与快照，不改 `ProtocolParam` schema、审批规则、风险分级或执行链。
> - `TaskTriggerCenter`/`WebhookTriggerServer` 已有节流/条件/验签/重放/单条 `lastSkipReason`/单条 auth failure，`WorkflowRunRecord`/`WorkflowStore.recordRun` 已有 `traceID`；W-18 只补本地脱敏决策日志与 `runId` 贯穿，不重建队列/投递引擎，不存 body/token/签名/条件值。
> - `ImageEditorDocument` 已有 `frameSequence`/`frameDelays` 与帧编辑/动画导出，`ImageEditorProjectManifest` 已有容错 Optional 解码与 `.desimage` 保存/恢复/压缩/草稿复用；I-17 只补 manifest 往返/校验/恢复，不重做帧时间线或动画导出。
> - `SpreadsheetReader.readCSV` 已有分隔符嗅探与 UTF-8/GB18030 回退，`SpreadsheetViewerView.save` 目前固定按扩展名写字（CSV 逗号/TSV 制表符、UTF-8、LF、无 BOM）；O-21 只保留读取方言并在保存/回写时使用，不改 xlsx 写回、批量转换/Agent 默认工具输出。
> - `PromotionRunbookStep` 已有 `note`/`doneAt`/`offsetDays`/`kind`/`platform`/`capability`，`PromotionStore.setRunbook`/`markRunbookStep` 与日历/冲突/业务包白名单已包含字段；P-19 只补编辑校验 Core、Store 方法、Runbook Sheet 编辑/新增/删除/备注与桥，不加 step 字段、不改模板生成与发布自动派生。
> - 先行项（VideoPro 专业化首批+第二批、APIDebug 优化专项）已在 `main` 且未发版，§9 记录，不重复实现、不计入八项配额。
> **不做**：不新增/修改同步域与后端白名单（服务端 19 域不变）；不新增 Agent 工具名（`toolDefs` 保持 **351**，不改 `tests/agent-eval.py` CASES/工具名夹具；V-18 新增的是既有 `editVideoPro` 的动作名，不改工具清单）；不新增 Rust 提取器/sidecar 命令；不重开 App Sandbox；不做 F-17 声明来源/优先级规则改动、不做 B-18/A-17/V-19/I-18/O-19/O-20/P-18；不自动发布/回复/调用真实模型/登录真实平台；不覆盖/删除源文件、源工程、源文档、源表格、源 PDF、源媒体；不触 `/Applications/Desire.app`；不要求前台驻留/系统授权窗/锁屏值守；不自动发版。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑤ VideoPro | **V-18** 时间线 In/Out 点与范围导出 | **P0 旗舰**；承接 `TimelineCore.Project`、`VideoEditorStore` 导出/重试/parity、`VideoProCommands`、`MultiTrackEditorView` | M–L | `TimelineRangeCore` + Project Optional `rangeStart/rangeEnd` + Store 标记/清除/元数据提交 + 导出/重试/队列/parity 按范围 + 时间线 In/Out 控件与区域叠加 + 桥 `range` 动作/状态/导出响应 + 快照 |
| ① 浏览器基础 | **B-17** Reader 视图内查找与打印一致 | 承接 Reader 独立 webview/`ReaderController`、`FindBar`、`ContentView` 查找路由、`BrowsingActions.printPage` | S–M | `ReaderTargetCore` + `BrowserState.readerController` 共享 + ReaderController 查找/清除/打印操作 + FindBar/跨标签/打印路由 + `/reader` 状态扩展 + `/reader/find` 桥 + 快照 |
| ② Agent 基础 | **A-18** 会话 fork 谱系与分支导航 | 承接 `Conversation` 手写 Codable、`forkConversation`、`AgentWindowSidebar`/`AgentHistoryListView`/`AgentPanel` | M | `ConversationForkCore` + Conversation Optional `forkOrigin` + fork 写入谱系 + 侧栏/历史/聊天头分支标识与父/兄弟导航 + `/conversations` 元数据 + `POST /conversations/fork`/`GET /conversations/lineage` + 快照 |
| ③ 浏览器+Agent 融合 | **F-18** DPP Action 参数契约审批前预检 | 承接 `DesireProtocol.ProtocolAction/ProtocolParam`、`AgentSessionStore.gate`、`BrowserToolProvider+DOMTools` 执行校验、`DPPStudioValidationCore` | M | `DPPActionArgumentCore`（唯一参数规则）+ 审批门禁前 preflight（失败零审批/零执行）+ 执行期复用 + `/dpp/action/preflight`、`/protocol/inspect` 参数摘要、`/dpp/studio/validate` 可选示例参数 + 快照 |
| ④ 替人干活 | **W-18** 触发决策日志与 webhook runId 关联 | 承接 `TaskTriggerCenter`、`WebhookTriggerServer`、`AgentScheduler.triggerEvent`、`WorkflowScheduledRunner`/`WorkflowPlayer`、`WorkflowStore.recordRun` | M | `TriggerDecisionLogCore/Store`（本地、脱敏、≤200）+ 任务/工作流触发决策落账 + task/workflow webhook 响应 `runId` 与运行历史关联 + 决策 Sheet/快照 + 桥读/清 |
| ⑥ ImagePro | **I-17** `.desimage` 帧序列/逐帧延时往返 | 承接 `ImageEditorProjectManifest` 容错解码、`ImageEditorDocument.restoreProject`、`ImageEditorSession` 保存/草稿、`FrameSequenceEditCore` | M | `ImageFrameRoundtripCore` + Manifest Optional `frameSequence/frameDelays` + 保存/恢复/草稿/压缩沿用 + 损坏帧降级提示 + `/image/edit` 状态兼容 + 回读断言 |
| ⑦ 办公能力 | **O-21** CSV/TSV 保存保留原始方言（分隔符/编码/BOM/换行） | 承接 `SpreadsheetReader.readCSV`/`sniffDelimiter`、`SpreadsheetBuffer`、`SpreadsheetViewerView.save/saveAs` | S–M | `SpreadsheetTextDialectCore`（检测/编码/不可编码拒绝）+ Sheet 携带方言 + Viewer 保存按方言写 + 失败零写/`.bak` 保持 + 桥回归 |
| ⑧ 运营能力 | **P-19** Runbook 自定义步骤/备注/手动完成记录 | 承接 `PromotionRunbookStep`（已有字段）、`PromotionStore.setRunbook/markRunbookStep`、`PromotionRunbookSheet`、日历/冲突/业务包 | M | `PromotionRunbookEditCore` + Store 步骤增改删移/备注/完成方法（一次持久化）+ Sheet 编辑器/备注/进度/确认 + `/promotion/runbook*` 桥 + 快照 |

### 0.2 范围守卫与容量裁剪

- **必做**：八主题各一项（共 8 项，V-18 为 P0 旗舰）；每项独立 Core（Foundation-only，或明确复用既有 Foundation-only 模块）进 `tests/run.sh`、独立定向 E2E、相关回归、三语/AX、桥端点/快照（适用时）、CHANGELOG 与模块文档；共享文件按项拆 hunk 独立提交。
- **容量不足裁剪顺序（固定、不半交）**：`P-19 → O-21 → B-17 → W-18 → F-18 → I-17 → A-18 → V-18`。V-18 除第 0 天 Go/No-Go 失败外保底；被裁条目整项顺延到 §14.3 候补池并记录，不留下半截桥/半截 UI/半截导出/半截字段。
- **明确不做**：不改 `crates/`、同步域/19 域白名单、Agent 工具名清单（351）；不接真实平台/浏览器账号/真实模型；不删除或覆盖用户源文件/工程/文档/表格/媒体；不在 F-18 改动审批风险分级/策略优先级/站点授权语义（仅前置参数校验）；不在 A-18 改 fork 历史复制范围或恢复归档/记忆/审批继承；不在 V-18 改编码/导出引擎/预览合成语义；不在 I-17 改 `.desimage` 版本号或帧编辑/导出算法；不在 O-21 改 xlsx 写回或把 CSV 读取改成新格式；不在 P-19 自动发布/回复/发通知。

### 0.3 已拍板/默认决策（未获回复按此执行）

- **D1（提交与范围，默认）**：八主题八项；每项一个独立 commit；共享文件（`AutomationServer.swift`、新增 `AutomationServer+V0946Fixtures.swift`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、docs）按项拆 hunk；不推送/不合 main/不发版直到用户明确说「发」。构建时 `SWIFT_ENABLE_BATCH_MODE=NO` 作为 xcodebuild build-setting 参数，不并发构建与测试。
- **D2（V-18）**：`TimelineCore.Project` 新增 Optional `rangeStart: Double?` / `rangeEnd: Double?`（CodingKeys + `decodeIfPresent`/`encodeIfPresent`；nil 不写键，旧 `.dtl`/工程包/草稿不变）；单位秒、时间线绝对时刻。`TimelineRangeCore`（Foundation-only）定义 `minRangeSeconds = 0.05`；`effective(start:end:duration:)` 仅当两端均存在、有限、`0 ≤ start < end ≤ duration + 1e-6` 且 `end-start ≥ 0.05` 才返回有效范围（越界/单端/无效一律视为无范围/全片导出，不拒绝旧工程打开）；`validate(start:end:duration:)` 严格拒绝非有限/越界/过短（`invalid-range`）；`markIn(currentStart:currentEnd:at:duration:)` 将 In 钳到 `0...(duration-min)`，若已有 Out 且 `Out - In < min` 则清空 Out 并返回 `clearedOut=true`（不猜新 Out）；`markOut` 对称（Out 钳到 `min...duration`，若已有 In 且 `Out - In < min` 则清空 In 并返回 `clearedIn=true`）；`setRange` 严格校验写两端；`clear` 置 nil。Store 新增 `markInAtPlayhead()/markOutAtPlayhead()/setRange(start:end:)/clearRange()`，经新 `commitMetadata`（`pushUndo` + 替换 `project` + `scheduleDraftSave`，**不调用 `rebuildPreview()`**，因为范围不影响合成输入）提交；每次范围编辑一步 undo。`VideoEditorStore.export()` 传 `effectiveRange`；`ExportRetryContext` 增 `range`；`retryExport()` 传同 range；`startExportTask` 成功后记 `lastExportRange`；`exportReport()` 增 `range/retryRange/lastRange/exportDuration`；`runParityCheck` 用 `lastExportRange ?? effectiveRange`，`VideoParityService.run` 增 `range:`，参考帧取 `range.start + t`、导出帧取 `t`，期望时长/采样时间按范围时长，`AudioLoudness.measureMix` 增 `range: CMTimeRange?` 参数按范围测混音响度。桥 `VideoProCommands` 新增顶层动作 `range`（`op: status|set{in,out}|mark{edge,at?}|clear`）；`export` 动作/`exportRange` 优先级：请求 body 显式 `in/out`（任一出现即按显式，`in` 缺省 0、`out` 缺省 duration，严格校验，非法返回 `invalid-range` 且不建 job）> 工程 `effectiveRange` > 全片（nil）；导出响应增 `range` 与 `exportDuration`（既有 `duration` 仍为工程总长）；`queue:true` 入队保存有效 range；状态 payload 顶栏增 `range`；同步 `VideoProCommands.actionNames`、`Definitions.swift` 的 `editVideoPro` 描述、`AutomationServer.swift:620` `/video/edit` 文档三处（`tests/video-pro-actions.py`）；时间线工具条/标尺加 In/Out/Clear 按钮、范围读数、范围区域叠加与可拖边界（钳制、不交叉），键盘 `i`/`o`（无冲突时）与快捷键速查登记；导出按钮提示/范围 chip；范围不约束预览播放（仅导出作用域，界面明示）；未知/无效持久范围按全片导出并在 UI 显示 `Invalid saved range ignored`。桥/快照 `videotimelinerange`；错误码 `invalid-range/range-too-short/project-too-short/no-editor/not-found`。
- **D3（B-17）**：`BrowserState` 增 `let readerController = ReaderController()`（普通引用，不进 `@Published`，不触发懒建）；`ReaderView` 改接收共享 `controller`（`SelectedTabContent` 传 `tab.browser.readerController`，移除局部 `@StateObject`）；`ReaderController` 增 `isReady`（attach 置 false、ReaderWebView `didFinish` 置 true、dismantle 置 false）、`find(query:caseSensitive:wholeWord:backwards:wraps:) async -> FindOutcome`（标准 `WKWebView.find` 配 count/snippet JS；整词复用 `WebView.wholeWordFindJS`，`unsupported` 时退回标准查找）、`clearFind()`、`printOperation(with:) -> NSPrintOperation?`。`ReaderTargetCore`（Foundation-only）定义 `findTarget(isReadingMode:readerReady:hasPage:)`、`printTarget(isReadingMode:isLoading:readerReady:hasPage:)`（阅读模式加载中/未就绪 → `.none`，**绝不回退隐藏原页**）与 `steppedIndex(current:count:backwards:)`；`ContentView` 的 `performFindAll/Next/Previous`、`showFindBar/hideFindBar` 在 `isReadingMode` 时用 `ReaderTargetCore` 路由到共享 controller（未就绪给 0/Not found），普通页保持原路径；`BrowsingActions.printPage()` 用 `ReaderTargetCore.printTarget`：`.reader` → controller 的 `printOperation(with:)` 运行、`.page` → 原 webview、`.none` → 无操作；`ReaderView` 标题工具条加 Find 按钮（调用传入的 `onFind`，`SelectedTabContent` 接 `content.showFindBar()`），AX `reader.find`。`CrossTabFindStore.scanMatches` 对处于阅读模式且 readerReady 的标签扫描 reader webview（未就绪跳过，不碰隐藏原页）；`openAndFind` 保持选中标签路径，查找由 FindBar/controller 接管。`GET /reader` 增 `readerReady`、`printTarget`、`find`（`{count,currentIndex,hasMatch,snippet}`，初始零值）；新增 `POST /reader/find {query, action?: "all"|"next"|"previous"|"clear", caseSensitive?, wholeWord?}`（读选中标签的 reader controller，执行同一 Controller 方法，返回结果；仅改查找高亮/滚动，不写 DOM/数据）。快照 `readerfindprint`（固定阅读 surface + FindBar 计数 + 查找/打印目标标注）。错误码 `not-reading/reader-not-ready/invalid-query`。Agent `printPage` 工具仍操作传入 webview（文档注明边界，不在本项扩）。
- **D4（A-18）**：`Conversation` 新增 `struct ForkOrigin: Codable, Equatable { var parentConversationID: UUID; var parentMessageID: UUID?; var forkedAt: Date }` 与 `var forkOrigin: ForkOrigin? = nil`（CodingKeys + `decodeIfPresent`/`encodeIfPresent`；旧会话缺键 nil）。`forkConversation(from:in:)` 改为调用 `ConversationForkCore.makeBranch(source:messageID:now:)`：复制 `source.messages[...index]` 前缀 + 既有系统说明消息、标题仍 `Fork: <source.title>`、新 id/createdAt/updatedAt、`forkOrigin` 写入；其余字段不继承（不复制 archive/usage/plan/budget/approval/directive/profile 等，保持既有语义）；`ConversationForkCore`（Foundation-only）同时提供校验/谱系导航：`parentID(of:)`、`siblings(of:orderedBy:)`（按 createdAt 升序、id 稳定 tie-break）、`pathToRoot(id:in:maxDepth:)`（有环/自引/超深截断并标 `hasCycle`/`truncated`）、`summary(for:in:)` → `{parent: {id,title}?, parentMissing: Bool, siblingIndex: Int?, siblingCount: Int, childrenCount: Int, rootID: UUID, depth: Int, isLegacyFork: Bool?}`；缺父/父在回收站/已删除 → `parentMissing=true`（不崩、不改子会话）；`hasCycle` 时 UI 显示 "Invalid fork link" 并按根处理。Store `ConversationStore` 保存/加载/回收站/删除/恢复均自然保留 `forkOrigin`；删除父不级联；恢复父恢复可解析；`AgentConversationCodec`（`desire-conversation/2` 导出/导入）明确剥离 `forkOrigin`（导入后为 nil，避免悬空父 ID；本地会话文件保留）；bridge 新增 `POST /conversations/fork {conversationID, messageID}`（`ConversationForkCore.makeBranch` + `AppState.live?.conversationStore` 保存，返回 `{ok,id,title,parentConversationID,parentMessageID,createdAt}`；需存在源/消息，不切会话）、`GET /conversations/lineage?id=`（返回 `summary` + `parent`/`siblings` 行 `{id,title,updatedAt,isCurrent}` + `path`）、`GET /conversations` 每行仅当存在时增 `forkParentID`/`forkOriginMessageID`（向后兼容）；错误码 `invalid-input/not-found/message-not-found/save-failed`。UI：`AgentWindowSidebar` 行与 `AgentHistoryListView.ConversationRow` 在有 `forkOrigin` 时显示分支小图标与副标题 `From: <父标题>`（缺失显示 "Source conversation unavailable"），右键/上下文菜单加 `Go to Parent`/`Siblings…`（在侧栏/历史列表执行 `loadConversation` 并 `onActivateChat`）；`AgentPanel` 聊天内容顶部（主消息列上方）在阅读分支会话时显示谱系条：`Forked from <父标题> · Branch 2/3` + `Parent` + `‹`/`›` 按钮（用谱系 summary，缺失父时只显示缺失说明 + 兄弟导航仍可用）；AX `agent.lineage.bar`、`agent.lineage.parent`、`agent.lineage.prev`、`agent.lineage.next`、`agent.conversation.forkBadge`；无 `forkOrigin` 的旧/非分支会话零 UI 变化。快照 `conversationforklineage`（固定父子/三兄弟树 + 谱系条与列表徽标）。
- **D5（F-18）**：`DPPActionArgumentCore`（Foundation-only）作为唯一参数规则：输入 `action: DesireProtocol.ProtocolAction?`（或 name + params map）、`args: [String: Any]`；`normalizeValue(_:)` 将 `Bool`/`NSNumber(CFBoolean)`/数值/字符串规范为模板字符串（`true/false`、整数无 `.0`、字符串原样；兼容直接传入的字符串 "true"/"false"/数字字符串）；`validate(action:args:) -> Result<[String: String], Failure>` 检查 ① 动作存在（`unknown-action`）② 所有 `params[key].required==true` 已提供（`missing-required`，按 key 排序返回列表）③ 声明 `type=="number"` 的值可解析为有限 `Double`（`invalid-number`）④ 声明 `type=="boolean"` 的值为 `true`/`false`（大小写不敏感，`invalid-boolean`）；不拒绝未知参数（保持既有执行语义，未用参数不参与模板）；错误文案统一 `Action '<name>' ...` 且不回显敏感值（仅 key/期望类型，最大长度截断）。执行期 `BrowserToolProvider+DOMTools` 的 `pageAction` 改用 Core 校验与规范 args 做 `fillTemplates`（消除与审批前双份规则；布尔 JSON 值此前 `String(describing:)` 得 "1" 的主题顺带修正）。审批前 preflight：`AgentSessionStore` 新增 `pageActionPreflightError(_:tab:) -> String?`（解析 `name`/`args`；仅当目标标签 `pageProtocolChecked == true` 且 `effectiveProtocol` 非 nil 时校验：未知动作/缺参/类型错返回错误文案；无协议或未检查完成返回 nil 保持原审批/执行报错路径）；在三条真实执行路径 gate 前调用：`runTurn` 主循环在 `tc`/`risk` 之后、outbound/purchase/actionNotes 评估与 `gate`（`:4420-4526`）之前、子代理分支 `:5070` 前、`runInspectorToolCall` `:6492` 前；preflight 失败时**不进入 gate/requestApproval、不设置 `pendingApproval`、不评估 outbound/purchase/actionNotes/PageActionLedger、不执行工具**，各路径直接写工具结果消息（主循环/子代理 `[pageAction blocked before approval: <Error>]`；inspector 返回同文案字符串）并 `ApprovalPolicyStore.recordHistory(toolName:"pageAction", decision:"blocked (DPP action preflight)", source:"dpp preflight")`，回合继续；合法调用/无协议页/未就绪页保持原审批与策略优先级不变（`ApprovalOutcome` 枚举不改）。`DPPStudioValidationCore` 校验入口支持可选 `action` + `args`（`validate(..., preflightAction:preflightArgs:)`，不传时报告不变），报告增 `actionPreflight`（`{action, valid, code?, message?, normalizedArgCount?}`）；bridge `POST /dpp/action/preflight`（`{protocol?:object|protocolText?, action, args?, host?, pathPrefixes?}`：提供 protocol 时按其解码校验，缺省取当前活动页 `effectiveProtocol`；只读返回 `{ok, valid, action, code?, message?, missing?:[string], invalid?:[string]}`）；`POST /dpp/studio/validate` 接受可选 `action`/`args` 并回传 `actionPreflight`；`GET /protocol/inspect` 的 action 行增 `params`（`[{name,type?,required?,description?}]` 只读声明，不含值）；快照 `dppactionpreflight`（固定 valid/缺必填/类型错/未知动作样例）。错误码 `unknown-action/missing-required/invalid-number/invalid-boolean/invalid-input/no-protocol`。
- **D6（W-18）**：`TriggerDecisionLogCore`（Foundation-only）定义 `Entry: Codable, Equatable { id: UUID; at: Date; surface: "task"|"workflow"; targetID: UUID; targetName: String (≤120); source: String ("folder"|"feed"|"deeplink"|"webhook"|"schedule"|"manual"|"unknown"); outcome: String ("fired"|"queued"|"accepted"|"throttled"|"filtered"|"conditions-unmet"|"signature-invalid"|"signature-missing"|"timestamp-invalid"|"replay-detected"|"credentials-unavailable"|"disabled"|"busy"|"invalid"|"ignored"); reasonCode: String? (固定机器码 ≤64); detail: String? (白名单安全摘要 ≤160，无换行/控制字符); runID: UUID? }`；`append(entry,to:maxEntries=200)` 去重/裁剪保留最新；`safeDetail(_:)` 仅接受白名单文本（固定原因码/计数，不传入原始 body/header/签名/token/条件值/URL query）；`summary(entries:)` 统计。Store `TriggerDecisionLogStore`（`@MainActor ObservableObject`）：`@Published private(set) var entries`（新→旧）、`@Published private(set) var loadWarning: String?`；`DiskStore.load/save([Entry], key: "agent-trigger-decisions")`，损坏忽略置空 + warning；`record(...)` 写内存+防抖保存；`clear(confirm:)` 清空落盘。贯穿：`TaskTriggerCenter.fire` 每次调用记录 `disabled/throttled/fired`（`fired` 带 `AgentScheduler.triggerEvent` 返回的 runID）；`triggerEvent` 改返回 `UUID?`（创建 runID 并显式传入 `deliver(task:runID:...)`，运行历史 `RunRecord.id` 即可关联）；`scheduleFolderFire`/`feedDidUpdate`/`handleDeeplink` 在 `fire` 外记录过滤/无效/未命中原因；`WebhookTriggerServer.handleTask` 对每个目标在 404/401/重放/条件未命中/429/触发结果处记录决策（使用固定 reasonCode；`fired` 时 200 响应体增 `runId`；401/429 响应结构不变）；`handleWorkflow` 在每次结果记录决策（server-level 无目标输入无效不记或 `outcome:"invalid"`），202 前预生成 `let runID = UUID()` 并传给 `WorkflowScheduledRunner.run(workflow, trigger:"webhook", inputs: values, runID: runID)`，响应 202 体为 `{ok:true, accepted:true, workflowID, runId}`，`WorkflowPlayer.run` 增 `runID: UUID? = nil`（`let runID = explicitRunID ?? UUID()`），`WorkflowRunRecord.id == 202.runId`（`WorkflowStore.recordRun` 仍按既有 nil→id 填 traceID）；已入队但后来被 429/条件/验签拒绝的请求不消费重放 key/不占并发（保持既有逻辑）。决策日志为本地文件，不新增同步域，不进包/导出。桥：`GET /agent/tasks/triggers/decisions`（可选 `taskID`/`workflowID`/`surface`/`limit?` ≤200，新→旧，返回脱敏 `Entry` 与 `count`；不含 body/token/签名）、`POST /agent/tasks/triggers/decisions/clear {confirm:true, taskID?, workflowID?}`；`task` 触发条 `GET /agent/tasks/triggers` 仍含 `lastSkipReason`（兼容），可加 `recentDecisionCount`。UI：`AgentTasksView` 触发器区加 `Trigger Log…` 按钮打开 `TriggerDecisionLogSheet`（列表：时间/目标名/来源/结果徽标/原因码/短 runID；按 target/source 简筛选；Refresh；Clear 需确认；空态说明本地脱敏日志最多 200 条、不记请求体/密钥）；AX `tasks.triggerLog.open`、`tasks.triggerLog.clear`；快照 `triggerdecisions`。错误码 `invalid-input/confirm-required/not-found/clear-failed`。
- **D7（I-17）**：`ImageEditorProjectManifest` 新增 Optional `frameSequence: [UUID]? = nil`、`frameDelays: [Double]? = nil`（自定义解码 `decodeIfPresent`，nil 编码省略；`version` 保持 1，旧工程/旧包照常打开；新增字段由现有 `.desimage` 保存/打开/压缩/草稿 restructure 自动携带）。`ImageFrameRoundtripCore`（Foundation-only）：`sanitize(frameSequence:frameDelays:layerIDs:)` 规则——sequence 非空、≤`FrameSequenceEditCore.maxFrames`、每项唯一且存在于 `layerIDs`（允许 adjustment/普通/文字/形状层，与 `frameSequenceFrames` 同源）→ 保留；否则 frameSequence=nil、frameDelays=nil 并返回 `droppedFrames` 警告码；sequence 有效但 delays 非 nil 且数量不符/含非有限或超出 `minDelay...maxDelay` → 保留 sequence、`frameDelays=nil` 并返回 `invalidDelays` 警告；`snapshot(model)` 返回编码用数据。`ImageEditorDocument.restoreProject` 恢复 layers/bitmaps/masks 后按 sanitize 结果设置 `frameSequence/frameDelays`（替换当前无条件 nil）；`ImageEditorSession.currentProjectManifest()` 写入 `document.frameSequence`/`document.frameDelays`；打开工程（`openProjectPackage`）与结构化草稿恢复统一走 manifest → restoreProject；损坏 frame 字段只丢弃帧信息并返回非阻塞提示（`openProject`/`restore` 结果增 `frameWarning`，flash 本地化提示），**不阻止打开工程/图层**；旧像素草稿无 manifest 仍回退且无帧；`ImageProjectCompactCore`/`ImageProjectPackageService` 因 manifest Codable 自动保留字段（压缩副本/保存历史/体检不丢）；`ImageEditorCommands` `frames` 命令与 `ImageEditorView` 的 `Edit Frame Sequence…` 启用条件保持不变（恢复帧后自然可用）。桥：`/image/edit` `action:"state"`（现有 `frameSequenceCount` 等）补齐 `frameDelays` 摘要与 `frameWarning`（可选，仅加载后提示一次）；`frames op list` 现有返回已含 `frames/frameDelays/hasSequence` 用于回读。无新持久化文件/目录/同步域。
- **D8（O-21）**：新增 `Features/Agent/SpreadsheetTextDialectCore.swift`（Foundation-only，进 `tests/run.sh`）：`struct SpreadsheetTextDialect: Equatable { encoding: Encoding (utf8|gb18030); delimiter: Character (",",";","\t"); hasUTF8BOM: Bool; newline: Newline (lf|crlf|cr); trailingNewline: Bool }`；`detect(from data: Data) -> (dialect: SpreadsheetTextDialect, text: String)?`（解码顺序：UTF-8 BOM→UTF-8；否则 UTF-8 严格；否则 GB18030；分隔符复用现有首行非引号计数规则（`, ; \t`，默认逗号）；换行按首行之外统计 CRLF/CR/LF 多数，混合按 CRLF > LF > CR 保守；`trailingNewline` 看文本是否以任一换行结束）；`encode(rows:[[String]], dialect:) -> Data?`（RFC4180 引号转义同 `SpreadsheetBuffer.delimitedLine`；行间用方言换行；按 `trailingNewline` 追加结尾换行；UTF-8 BOM 按 dialect；GB18030 用 `String.Encoding(rawValue: 0x8000_0632)` 编码，任一字段无法编码返回 nil）；`summary(dialect)` 生成稳定键（"comma|semicolon|tab", "utf8|gb18030", "bom", "crlf|lf|cr"）。`SpreadsheetReader.Sheet` 增 `var textDialect: SpreadsheetTextDialect? = nil`；`readCSV` 改为调用 `SpreadsheetTextDialectCore.detect` + 既有 `parseDelimited`（结果行/上限行为不变），填入 dialect；xlsx/其它构造保持 nil。`SpreadsheetBuffer.csvText/tsvText/text` 保持默认行为（Agent/批量工具/导出兼容）。`SpreadsheetViewerView`：加载 CSV/TSV 时保存 `@State activeTextDialect: SpreadsheetTextDialect?`（xlsx 清 nil）；`save()` 对非 xlsx **先**用 `SpreadsheetTextDialectCore.encode(rows: buffer.rows, dialect: dialect ?? defaultForExtension)` 生成 Data（默认 dialect 与现行为一致：逗号/制表符 UTF-8 LF 末尾换行）；编码失败（`nil`）→ flash `Some cells cannot be represented in the source encoding (<encoding>); file not saved` 并 return（**不创建 `.bak`、不写文件**）；成功后再走既有 `.bak` 复制 + 原子写 Data（非字符串）；成功后闪 `Saved (<delimiter>, <encoding>, <newline>; backup: .<ext>.bak)` 或本地化等价；保存后保留原 dialect（不改为 UTF-8）。另存/导出逻辑不变（`exportXLSX`）；`state` 读取仍通过现有 `/spreadsheet/panes/action` 驱动真实 viewer。错误码/提示码：`encoding-unsupported`（保存拒绝，文件不变）；不可编码字段错误消息含 `row N column M`（不输出单元格原文）。
- **D9（P-19）**：`PromotionRunbookEditCore`（Foundation-only）：`maxSteps=40`、`titleMax=120`、`noteMax=2000`、`platformMax=40`、`capabilityMax=32`、`offsetDays` 范围 `-30...365`；`Failure: String` 固定码 `invalid-title/invalid-offset/invalid-kind/invalid-platform/invalid-capability/invalid-note/too-many-steps/duplicate-step/step-not-found/cannot-move/invalid-input`；`Patch { title: String?; offsetDays: Int?; kind: PromotionRunbookStep.Kind?; platform: String?; capability: String?; note: String? }`（nil = 不改；空字符串清除 platform/capability/note 并规范为 `""`/nil；`capability` 非空需匹配 `^[A-Za-z][A-Za-z0-9_-]{0,31}$`；platform 去空白、无控制字符、≤40；title 去空白 1...120；note 去首尾空白后 ≤2000、去控制字符除换行；offsetDays 显式拒绝越界不自动夹取）；`addStep(to:draft:now:)` 生成新 UUID、`isDone=false/doneAt=nil`、验证后追加（超 40 拒绝）；`updateStep(in:id:patch:)` 保留 id/isDone/doneAt，apply patch 后整体重验；`removeStep(in:id:)` 返回剩余（保序）；`moveStep(in:id:direction: .up/.down)` 边界返回 `cannot-move`；`markStep(in:id:done:now:)` 置 `isDone`/`doneAt`（done=true 且原 nil → now；false → nil；**不改变** publish 自动满足派生）；`progress(steps:campaignID:posts:)` 复用 `PromotionRunbook.progress/isComplete/isSatisfied`；`normalizeExisting` 用于读取旧数据时不改写（只校验编辑请求）。Store `PromotionStore` 新增 `@discardableResult func addRunbookStep(campaignID:title:offsetDays:kind:platform:capability:note:now:) -> Result<PromotionRunbookStep, PromotionRunbookEditCore.Failure>`、`updateRunbookStep(campaignID:stepID:patch:now:) -> Result<PromotionRunbookStep, Failure>`、`removeRunbookStep(campaignID:stepID:) -> Result<PromotionCampaign, Failure>`、`moveRunbookStep(campaignID:stepID:direction:) -> Result<PromotionCampaign, Failure>`、`markRunbookStepChecked(campaignID:stepID:done:now:) -> Result<PromotionRunbookStep, Failure>`（保留既有 `markRunbookStep` 兼容签名委托新实现）；所有方法在 main actor 校验→修改 campaigns[idx].runbook→`updatedAt=now`→`persistCampaigns()` 一次；失败零修改（不写盘/不更新 updatedAt）；`setRunbook`（模板生成替换）保持现有语义与 UI 警告。UI `PromotionRunbookSheet` 升级：空态保留模板生成器；已有步骤顶部增 `Add Step…`；每步行显示标题/平台/日期/capability/状态、**备注摘要**（非空时一行 truncated + hover 全文）、`auto` 徽标（发布由已发帖满足时 checkbox 禁用）、编辑（铅笔）→ `RunbookStepEditorSheet`（字段：Title、Kind Picker、Offset days TextField+Stepper（显示相对日期）、Platform（campaign.platforms 列表 + 自定义输入/空=跨渠道）、Capability（可选，空=无）、Note TextEditor 0..2000 带计数）、Move Up/Down、Delete（确认弹窗，说明仅移除该步骤不影响已发帖/指标）；保存/错误内联；模板 `Regenerate…` 保持覆盖前警告；AX `ops.runbook.add`、`ops.runbook.step.edit`、`ops.runbook.step.note`、`ops.runbook.step.delete`、`ops.runbook.step.moveUp`、`ops.runbook.step.moveDown`、`ops.runbook.step.save`。桥（`AutomationServer+PromotionRunbook.swift`）：`GET /promotion/runbook?campaignID=` → `{ok, campaignID, updatedAt, steps:[{id,offsetDays,title,kind,platform,capability,isDone,doneAt,note,autoSatisfied,complete,dueAt}], progress:{done,total}}`；`POST /promotion/runbook/step/add {campaignID,title,offsetDays?,kind?,platform?,capability?,note?}`（默认 offsetDays 0、kind prepare）→ `{ok, step, progress}`；`POST /promotion/runbook/step/update {campaignID,stepID,title?,offsetDays?,kind?,platform?,capability?,note?}`（字段缺席不改，空串清除可空字段）→ `{ok, step, progress}`；`POST /promotion/runbook/step/remove {campaignID,stepID}`；`POST /promotion/runbook/step/move {campaignID,stepID,direction:"up"|"down"}`；`POST /promotion/runbook/step/mark {campaignID,stepID,done}`；错误统一 `{ok:false, code:<failure code>, error:"Error: <code>"}`；不返回/不改密钥、设备本地会话、发布状态。快照 `promotionrunbookedit`（固定步骤+备注+编辑器状态）。回归 `promotion-calendar-conflicts`、`promotion-business-pack`、`promotion-post-revisions`。**P-17 业务包已含 `note/doneAt` 白名单，编辑后的步骤随包导出/导入往返**。
- **D10（验证与发版）**：每项落地时跑自身 harness + 新定向 E2E + 相关回归，数字回填本稿；因 F-18 触及审批 gate、A-18 触及会话数据/列表、B-17 触及 ContentView/WebView 查找路由，v0.9.46 发版时在默认 `releaseBuild + smoke` 之外，按 `VERSION-PLANNING.md §4.2` 点名补跑 **190 全量与 agent-eval（英文口径）各一次**（环境不可用按既有 exit 3/跳过记录；产品失败不得发版）；perf 不跑（未改启动/恢复/页面生命周期），harness/本地化/What's New 由 `release.sh` 自带；用户说「发」后按既有 release 分支/本地双架构 Apple Development 签名流程。

### 0.4 开放问题（不阻塞按默认开工）

1. V-18 的 In/Out 是否同时约束预览播放（默认否：仅导出范围，界面明示；播放/循环行为不变）；范围是否要求帧边界对齐（默认否：秒级连续值，校验最小 0.05s）；显式桥 `in/out` 非法时是否必须报错而非静默全片（默认 `invalid-range` 报错，更安全；旧测试无非法显式范围依赖）。
2. B-17 打印是否要提供离屏 PDF 测试入口（默认不加产品导出入口；E2E 验证目标解析与操作可构造，实际打印面板由 UI 手工过目，不宣称自动跑过打印对话框）；跨标签查找是否扫描未就绪 reader（默认跳过，避免触碰隐藏原页）。
3. A-18 是否为旧版已存在的 fork（仅有标题前缀/系统说明、无 `forkOrigin`）推断谱系（默认不推断，保持 legacy 无谱系；避免误连）；是否把分支树改成列表缩进层级（默认保持现有时间分组平铺 + 徽标/导航条，降低布局回归）；导出/导入 JSON 是否携带谱系（默认剥离，避免跨设备悬空 ID）。
4. F-18 是否拒绝未知 action 参数（默认不拒绝，保持既有执行语义；只校验 required/type）；preflight 是否先于 per-action deny/站点授权（默认在进入 `requestApproval` 前、且先于任何允许规则；**拒绝历史记录 `blocked (DPP action preflight)`，不弹审批**；合法调用策略不变）；页面协议尚未解析完成时是否拦截（默认不拦截，走原路径）；布尔参数接受字符串 "true"/"false" 与 JSON bool（兼容既有模板填充）。
5. W-18 决策日志是否保留原始 skip reason 文本（默认只保留固定 reasonCode + 安全 detail（计数/白名单短语），不存 body/header/签名/token/条件值/URL query）；是否记录 404/无效 token 探测（默认对无对应目标的请求不落目标级日志，避免噪声/被用作探测放大器；仅记已解析目标的决策）；是否同步/导出日志（默认仅本地，不新增同步域/不进入业务包）。
6. I-17 帧数据无效时是拒开工程还是丢弃帧（默认丢弃帧字段并提示，工程/图层照常打开）；是否把帧延时写入 `image-project-audit` 报告（默认不改审计结构）；是否保留旧像素草稿帧（默认旧草稿无帧，结构化草稿/工程保存/压缩副本保留）。
7. O-21 源方言为 GB18030 且用户输入无法编码字符时是否自动改存 UTF-8（默认拒绝保存并提示，保留源文件与 `.bak` 不变；不乱改编码）；是否在保存时统一引号风格（默认只比较/保留分隔符/编码/BOM/换行，不承诺未编辑文件字节完全一致）；是否改变 `/spreadsheet` 只读接口（默认不改，viewer 内部使用方言）。
8. P-19 是否允许编辑模板生成的步骤（默认全部步骤可改 title/offset/kind/platform/capability/note；publish 自动满足仍按帖子派生，清空 platform 则退出手动）；步骤删除是否需要确认（默认需要）；是否把 Runbook 纳入配置历史（默认不新增历史存储，P-17 包已覆盖快照；不扩同步字段）；capability 是否白名单限制（默认只收合法 token 字符，不限制为当前固定能力名，避免锁死未来运营能力）。

---

## 1. ⑤ VideoPro V-18：时间线 In/Out 点与范围导出（P0 旗舰，M–L）

### 1.1 用户场景

用户剪一条 3 分钟视频，只想导出其中 00:12–00:30 的片段发给同事或上传短平台：今天只能把时间线拆成多段各自导出或整条导出后再用别的工具裁，且导出失败重试/队列/parity 都不记得“这次导出的是哪一段”。用户希望在时间线上按播放头设 In/Out 点（I/O），看到范围高亮；点击导出时只导出该范围，重试仍用同一范围，工程保存/重开保留 In/Out（或明确清除），导出回读与 parity 都按该范围核对时长/帧/响度。

### 1.2 现状依据（2026-12-21 `main` `d42bac84` 复核）

- **导出引擎与回读已支持 range（EXISTS）**：`Features/VideoPro/VideoExportVerification.swift:133-157` `expected(project:preset:targetHeight:forceAudioOnly:range:)` 按 `range.end - range.start` 计算期望时长；`:248-340` `VideoExportAttempt.run` 将 `range` 传给 `VideoExportEngine.export` / `VideoEditorStore.exportRaw` 并在回读校验用同一 `range`；`Features/VideoPro/VideoExportQueue.swift:68-88` `Entry.range` 与 `enqueue(range:)` 已存在；`VideoProCommands.swift:2124-2129` `exportRange` 已解析请求 `in`/`out`（缺省全片，非法静默返回 nil），`:2835`/`:2886` 导出及 `queue:true` 路径使用它。
- **Project/Store/UI 缺口（MISSING）**：`Features/VideoPro/TimelineCore.swift:649-720` `Project` 字段与手写 Codable 只有 title/sources/markers/canvas/loudnessTarget/multicam/tracks/mixSnapshots，无时间线范围字段；`VideoEditorStore.swift:3516-3531` `export()` 固定 `range: nil`；`:3533-3544` `retryExport()` 固定 `range: nil`；`:276-282` `ExportRetryContext` 无 range；`:3546-3565` `startExportTask` 接受 range；`:690-751` `VideoProCommands` 状态 payload 无 range/export range 字段；`VideoProCommands.swift:757-770` `actionNames` 没有 range 动作；`MultiTrackEditorView.swift:1226-1360` 导出栏只有 `Export Timeline` 调用 `store.export()`（:1303），`:1760-1925` 时间线标尺/标记/键盘处理没有 In/Out；`VideoEditorStore.swift:3667-3722` `runParityCheck` 以 `range: nil` 期望全片时长，`:3708` 前后采样；`VideoParityService.swift:17-120` 参考帧按导出相对时间采样，`AudioLoudness.swift:43-49` `measureMix` 无范围参数——范围导出后 parity 会以全片期望判失败或比较错帧。
- **既有 In Point/Out Point 不是时间线范围（EXISTS，勿混淆）**：`MultiTrackEditorView.swift:2589-2660` `SourceMonitorSheet` 与 `VideoEditorToolView.swift:130-220` 的 In/Out 用于源素材/片段裁剪并写入 clip `sourceStart`；V-18 新增时间线范围字段，不改这两处。
- **工程持久化/包/草稿自动沿用 Codable（EXISTS）**：`.dtl` 保存/打开、`VideoProjectPackCore`、`VideoEditorDraft`、`save`/`load` 均经 `TimelineCore.Project` Codable；新增 Optional 字段 nil 时 `encodeIfPresent` 省略键，旧工程/测试 fixture 字节与行为不变。

### 1.3 设计契约

- **Core（Foundation-only）** `Features/VideoPro/TimelineRangeCore.swift`（新进 `tests/run.sh` SOURCES）：
  - 常量 `minRangeSeconds = 0.05`、`tolerance = 0.000_001`；`enum RangeError: String { invalidInput, notFinite, outOfBounds, tooShort, projectTooShort }`（桥映射 `invalid-range`）；`struct RangeEdit { var start: Double?; var end: Double?; var clearedOut: Bool; var clearedIn: Bool }`。
  - `static func effective(start: Double?, end: Double?, duration: Double) -> (start: Double, end: Double)?`（两端齐备、有限、`duration > 0`、`start >= 0`、`end <= duration + tolerance`、`end - start >= minRangeSeconds - tolerance`；`end` 超出 tolerance 内按 `duration` 处理）。
  - `static func validate(start: Double, end: Double, duration: Double) -> Result<(start: Double, end: Double), RangeError>`（严格，不合法不裁剪）。
  - `static func markIn(currentStart: Double?, currentEnd: Double?, at: Double, duration: Double) -> Result<RangeEdit, RangeError>`：`duration < minRangeSeconds` → `.projectTooShort`；`start = min(max(0, at), duration - minRangeSeconds)`；若 `let end = currentEnd`, `end <= start + minRangeSeconds - tolerance` → `end = nil, clearedOut = true`（交叉或间距不足时清空 Out）；否则保留 end。`markOut` 对称：`end = min(max(at, minRangeSeconds), duration)`；若已有 start 且 `end <= start + minRangeSeconds - tolerance` → `start = nil, clearedIn = true`。
  - `static func setRange(start: Double, end: Double, duration: Double) -> Result<(start: Double, end: Double), RangeError>`（= validate）；`static func clearing() -> RangeEdit { nil, nil, false, false }`。
  - `static func rangeDuration(_ range: (start: Double, end: Double)?, projectDuration: Double) -> Double`。
- **Model**：`TimelineCore.Project` 增 `var rangeStart: Double? = nil`、`var rangeEnd: Double? = nil`；`CodingKeys` 增两 case；`init(from:)` `decodeIfPresent(Double.self, ...)`；`encode(to:)` `encodeIfPresent`；init 增加默认参数保持既有调用 compile；`TimelineCore.projectRange(_ project: Project) -> (start: Double, end: Double)?` 调用 `TimelineRangeCore.effective(..., duration: projectDuration(project))`；`TimelineCore.withRange(_:start:end:duration:)` 纯构造（无效不改变 project）；不改 `projectDuration`（仍为总时长）。
- **Store** `VideoEditorStore`：
  - `var effectiveRange: (start: Double, end: Double)? { TimelineCore.projectRange(project) }`。
  - `private func commitMetadata(_ newProject: TimelineCore.Project)`：与 `commit` 同一步 undo 入栈、替换 `project`、`scheduleDraftSave()`，**不重建预览合成**；保持 `selectedClipID`/`multiSelection`/playhead；`undo()/redo` 现有流程恢复 Project（包含 range）。
  - `@discardableResult func markInAtPlayhead() -> Result<TimelineRangeCore.RangeEdit, TimelineRangeCore.RangeError>`、`markOutAtPlayhead()`（用 `playhead` 与 `projectDuration`，成功调用 `commitMetadata(project.withRange(...))`；若返回 clearedOut/clearedIn，UI 用于提示）；`func setRange(start:end:) -> Result<...>`、`func clearRange()`（`commitMetadata`）；`func rangeSummary() -> [String: Any]`（status/诊断共用：`in/out/effective/exportDuration`）。
  - `export()` 使用 `range: effectiveRange`；`ExportRetryContext` 增 `let range: (start: Double, end: Double)?`；失败/取消保存 context 带 range；`retryExport()` 传 `context.range`；`startExportTask` 成功存 `lastExportRange = range`；`noteExportSuccess(destination:observation:range: (start: Double, end: Double)? = nil)` 增可选参数并存 `lastExportRange`（桥显式导出也记录）。
  - `exportReport()` 增 `range`：`{in: Double?/null, out: Double?/null, effective: {start,end}?/null, exportDuration: Double, retryRange: {start,end}?/null, lastRange: {start,end}?/null}`。
  - Parity：`runParityCheck` 取 `let range = lastExportRange ?? effectiveRange`；`expectedDuration` 使用 `VideoExportVerification.expected(..., range: range).durationSeconds`；`sampleTimes` 用该时长；`VideoParityService.run` 增 `range: (start: Double, end: Double)?`：参考帧采样时间 `(range?.start ?? 0) + time`，导出帧采样 `time`；`AudioLoudness.measureMix(composition:audioMix:range:)`（新默认 nil，内部 `CMTimeRange(start: range?.start ?? .zero, duration: range?.duration ?? composition.duration)`），导出音频测量仍从 0 开始；`parityOp` 响应增 `range`。
- **Bridge** `VideoProCommands`：
  - `apply` 增 `case "range": return try rangeOp(body, store: store)`；`rangeOp`：`op = status|set|mark|clear`（默认 status）；`set` 需 `in`/`out` 数，`TimelineRangeCore.validate` → 失败抛 `VideoProError(code:"invalid-range", message:"Error: invalid-range")`；成功 `store.setRange`；`mark` 需 `edge:"in"|"out"`，`at` 缺省 `store.playhead`；成功返回 `{ok:true, range: store.rangeSummary(), clearedOut?, clearedIn?}`；`clear` 调 `store.clearRange()`；`status` 只读返回 `{ok:true, range: store.rangeSummary()}`。
  - `exportRange(body:duration:projectRange:)`：若 body 含 `"in"` 或 `"out"` 任一键 → `in = number(body["in"]) ?? 0`、`out = number(body["out"]) ?? duration`，经 `TimelineRangeCore.validate`，失败返回 `.failure(.invalid-range)`（调用方返回 `{ok:false, code:"invalid-range", error:"Error: invalid-range"}`，**不启动导出/不入队**）；否则返回 `projectRange ?? nil`（nil = 全片；保持原 `VideoEditorStore.exportRaw`/`VideoExportAttempt` 对 nil 的全片语义）；`export` 动作、`queue:true` 路径共用该结果；成功响应增 `"range": {start,end}` 或 `null`、`"exportDuration": rangeDuration`，既有 `duration` 仍为 `TimelineCore.projectDuration`；`noteExportSuccess(..., range: range)` 传入；`VideoExportQueue` 条目 `bridgeJSON` 已含 range 保持并确保 `queue` 列表字段完整。
  - 状态 payload（`VideoProCommands.swift:690-751`）顶栏增 `"range": store.rangeSummary()`；`actionNames`（:757）增 `"range"`；`Definitions.swift` 的 `editVideoPro` 描述与 `AutomationServer.swift:620` `/video/edit` 的 `Actions:` 列表同步；`docs/BRIDGE.md` 增 `range`/`export in/out`/parity 范围示例；不新增 HTTP 路由（全部走既有 `/video/edit` 动作集，`tests/video-pro-actions.py` 三处一致）。
- **UI** `MultiTrackEditorView`：
  - 时间线工具条/标尺上方新增 `TimelineRangeBar`：`In`、`Out`、`Clear` 按钮，范围文本（`Range 00:12.00 – 00:30.00 · 18.00s` / `Full timeline` / 在加载项目后若保存范围非法显示 `Invalid saved range ignored`）；AX `video.range.in/out/clear/label`；按钮读取 `store.effectiveRange` 与 `store.playhead`，调用 Store 方法；`clearedOut/clearedIn` 时显示短提示 `Out point cleared (must be after In)`（本地化）；禁用态：无项目/时长 ≤0 禁用，Clear 无标记禁用。
  - 标尺与轨道画布叠加 `RangeOverlay`：半透明强调色填充 In..Out、竖直边界线、标尺上的可拖手柄（拖动即以 0.01s 粒度更新预览，结束提交 `setRange`；拖动跨过另一边时钳制到 minRange 边界；取消手势恢复原值）；标尺/轨道滚动时叠加位置随 `pixelsPerSecond` 与 offset 计算（复用现有 `TimelineViewportCore` 可见桶；不参与合成重建）。
  - 导出栏 `exportRow` 的 `Export Timeline` 帮助文案在有效范围时显示 `Exports 00:12.00 – 00:30.00 (18.0s)`，按钮旁加小 chip `Range 18.0s`（AX `video.export.rangeChip`）；完成态/失败态显示范围信息；`VideoExportStatusView` 重试沿用 context range；导出队列列表（若 UI 显示）增 range 摘要。
  - 键盘：`EditorTimeline.onKeyPress` 增 `i`→`markInAtPlayhead()`、`o`→`markOutAtPlayhead()`；更新 `MultiTrackEditorView.swift:769` 快捷键速查（`I`/`O`）与 `docs/MODULE-VIDEOPRO.md`。
  - 不做：不改预览合成/播放/时间线片段操作；不改标记（marker）语义；不改面向通道/动图/帧序列导出（它们已有各自 start/end 字段）。
- **Fixture/快照**：`VideoTimelineRangeFixtureView`（固定 2 轨项目 + range 00:12–00:30 + 工具条/叠加层/导出 chip）注册 `AutomationServer+V0946Fixtures.swift`，`/panel/snapshot?name=videotimelinerange`。

### 1.4 状态机、真值表与错误码

| 操作/输入 | 前置 | 结果 | 副作用/返回 |
|---|---|---|---|
| `range set {in,out}` | 有效数值、`duration>0`、`0≤in<out≤duration`、时长≥0.05 | 写两端 | 一步 undo、草稿保存、状态更新；`ok:true, range` |
| `range set` 非法（非有限/负/out≤in/超 duration/过短） | 任意 | 拒绝 | `invalid-range`，project 不变、不建 job |
| `mark in at` | 无 Out，`at` 在 0..duration | In=clamp(at,0,duration-min) | Out 仍 nil；`ok:true, range.effective:null`（待设 Out） |
| `mark in at` | 已有 Out 且 `Out - In < min` 或 In≥Out | In=钳制值，Out=nil | `clearedOut:true`；提示；undo 可回退 |
| `mark out at` | 对称 | Out=clamp(at,min,duration)，必要时清 In | `clearedIn:true` 提示 |
| `mark in/out` | duration < min 或 非有限 | 拒绝 | `invalid-range`/`project-too-short`；不动 |
| `clear` | 有/无范围 | 两侧 nil | 幂等；有变化才入 undo；`ok:true` |
| 载入项目含无效 range | `.dtl` JSON | 保留原始字段解码 | `effectiveRange=nil`（按全片导出/显示）；不拒开项目；UI 标注无效 |
| `export()`（UI） | 有效 range | 传 range 导出 | expected/verify 按范围时长；成功 `lastExportRange` |
| `export()`（UI） | 无/无效 range | 传 nil | 全片（与旧行为一致） |
| bridge `export` 带显式 `in/out` | 合法 | 使用显式范围（覆盖 project range） | 响应含 `range/exportDuration`；不改 project 字段 |
| bridge `export` 带显式 `in/out` | 非法 | 拒绝 | `invalid-range`；不建 job/不写文件/不入队 |
| bridge `export` 无 `in/out` | project 有有效 range | 用 project range | 同上 |
| bridge `export` 无 `in/out` | project 无有效 range | 全片 | 与旧行为一致（`range:null`） |
| 导出失败/取消 → retry | `lastExportRetry` 含 range | 以原 project 快照 + 原 range 重试 | 新 job；不自动重试；成功后 `lastExportRange` 同 range |
| `queue:true` | range 合法 | 队列条目保存 range | 执行时按 range 导出/回读 |
| `parity` | 有 `lastExportRange` | 参考帧 `start+t`，导出帧 `t`，音频按 range 量 | 报告按范围时长；响应含 `range` |
| `parity` | 无 lastRange（从未导出/手动 dest） | 用 effectiveRange 或全片 | 既有行为兼容 |

- 错误码（桥 `{ok:false, code, error:"Error: <code>"}` 或 VideoPro 既有 `error` 字段）：`invalid-range`、`range-too-short`、`project-too-short`、`no-editor`、`not-found`。UI 提示不走错误码，只显示本地化短句。

### 1.5 UI 线框（文字）

```
┌─ VideoPro · Timeline ──────────────────────────────────────────────┐
│  [In] [Out] [Clear Range]   Range 00:12.00 – 00:30.00 · 18.00s     │
│ ├───────────────────────────────────────────────────────────────┤ │
│ │ 0:00       0:12 ▮══════════════════════════════▮ 0:30     3:00 │ │
│ │  V1  [clip A──────][clip B─────────────────────────────────]  │ │
│ │  A1  [music─────────────────────────────────────────────────]  │ │
│ └───────────────────────────────────────────────────────────────┘ │
│  … Export Timeline  [Range 18.0s]   (tooltip: Exports 00:12–00:30)  │
└────────────────────────────────────────────────────────────────────┘
```

- 无范围状态：`Range` 区仅 `In` `Out` 按钮 + `Full timeline`。
- 仅设 In 或 Out 待配对：显示 `In 00:12.00 · Out not set` / `Out 00:30.00 · In not set`，导出仍是全片，Clear 可用。
- 无效保存范围：`Range` 区显示橙色 `Saved range is invalid — exporting full timeline`（本地化）。

### 1.6 性能与安全预算

- 标记/清除/拖动提交只修改 Project 两个 Optional 字段：`commitMetadata` 不触发 `rebuildPreview`，主 actor 工作 O(1)（不含草稿防抖序列化；序列化沿用既有 3s 防抖）；拖动过程只更新 `@State` 预览覆盖层，不写 Project、不重建合成，结束才提交；单次操作主 actor 预算 ≤16ms（不含保存）。
- 范围导出复用现有导出/回读/临时文件/原子落盘/取消/失败诊断，不新增编码或缓存；范围时长校验在 `VideoExportVerification.expected` 内（既有）；UI 叠加绘制只覆盖可见范围，按 `TimelineViewportCore` 可见桶裁剪（不遍历屏外片段）。
- 不改源媒体/工程文件；导出仍先写隐藏临时文件并回读验证后原子移入；失败/取消清理临时文件；无网络/密钥/日志正文泄漏；导出响应/诊断仅路径/时间/校验元数据。

### 1.7 实现拆解与验收矩阵

- 文件：新增 `Features/VideoPro/TimelineRangeCore.swift`；修改 `Features/VideoPro/TimelineCore.swift`（Project 字段/helper）、`VideoEditorStore.swift`（range 状态/方法/export/retry/parity）、`VideoParityService.swift`（range 采样）、`AudioLoudness.swift`（measureMix range）、`VideoProCommands.swift`（range 动作/exportRange/状态/actionNames）、`Definitions.swift`（editVideoPro 描述）、`MultiTrackEditorView.swift`（工具条/叠加/导出 chip/快捷键）、`Features/Agent/BrowserToolProvider+Definitions.swift`（仅描述文本）、`AutomationServer+V0946Fixtures.swift`、`AutomationServer.swift`（ep 文档/Actions 字段/快照 token）；`docs/BRIDGE.md`、`docs/MODULE-VIDEOPRO.md`；`tests/v0946_timeline_range_harness.swift`、`tests/video-timeline-range-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`。
- **Harness（目标 ≥24）**：`TimelineRangeCore.effective/validate/markIn/markOut/setRange/clear` 真值表（含 NaN/∞/负数/0 时长/边界 0 与 duration/duration<min/等值/交叉清空/钳制）；minRange 0.05；`Project` 旧 JSON 无 range 键解码 nil、有 range 精确 roundtrip、nil 时编码不出现 `rangeStart/rangeEnd`、无效范围 effective nil；`VideoExportVerification.expected(range:)` 时长（与 Core 共享口径）；`VideoParityCore.validatedTimes` 用范围时长；`rangeDuration` 边界。
- **定向 E2E `video-timeline-range`（目标 ≥22）**：封闭实例 + 本地 3s 测试视频（复用既有视频夹具生成）；打开工程/插入片段；`POST /video/edit {action:"range",op:"set",in:0.5,out:1.5}` → 状态 `range` 与 `GET /video/state` 一致、`duration` 仍 3s；`set` 非法返回 `invalid-range` 且状态不变；`mark` 交叉清空返回 `clearedOut`；`clear` 后全片；`export` 到 /tmp 用范围 → 成功、ffprobe/回读时长 ≈1.0s ± 容差、像素/音轨存在、响应 `range/exportDuration` 与 `duration` 区分；显式 `in/out` 覆盖 project range 成功且不改 project；显式非法 `in/out` 不产生文件/Job；`save` 工程 → `load` 重开后 `range` 保留且 `effective` 正确；失败/取消（如目标冲突或 DEBUG hold 取消）→ retry 仍用相同 range；`queue:true` → 队列条目含 range 且完成产物时长按范围；`parity` 在范围导出后通过（`times` 相对范围，参考帧/音频范围一致）；无效手写 `.dtl`（range out>duration）打开后 `effective=null`、导出全片、提示字段存在；`API /panel/snapshot name=videotimelinerange` 生成 PNG；清理临时目录与工程。
- 回归：`videopro`、`video-export-diagnosis`、`video-parity`、`video-project-pack`、`video-project-save-history`、`video-preview-lifecycle`、`video-workspace-performance`。静态门：`video-pro-actions.py`、`check-routes.py`、`check-targeted.py`、`check-conventions.py`、本地化/What's New。
- **第 0 天 Go/No-Go**：最小 Project JSON 旧/新 roundtrip + 真实 2s 媒体用 `exportRaw` range 导出并由 `VideoExportVerification.inspect` 验证时长/轨道；验证 `VideoParityService.run` 范围采样与 `AudioLoudness.measureMix` range 可编译运行；若现有导出回读在 range 下不一致或 parity 无法可靠扩展 → 整项顺延（不半交只持久化不导出/不 parity 的版本）。

### 1.8 风险与回退

- **兼容**：新增字段 Optional + `decodeIfPresent`/`encodeIfPresent`，nil 不写键；旧 `.dtl`/工程包/草稿/混音快照/Recipe 不变；读旧项目零警告。新字段进入 project fingerprint：设 range 后既有导出 parity 视为 stale（预期，提示重新导出/检查），未设 range 的旧工程指纹不变。
- **回归面**：`VideoProCommands.actionNames` 三处同步（漏一处 `video-pro-actions.py` 失败）；导出 `range` 语义改为显式非法报错可能影响依赖“静默全片”的调用方——文档明示；`exportReport`/`state` 只增键。
- **性能**：range 元数据提交不重建预览；拖动仅本地预览、结束提交；范围叠加按可见桶；不改导出性能。
- **误操作/数据**：`markIn/Out` 交叉清空另一边并提示（undo 可回退）；`clear` 幂等；范围不影响源媒体/工程保存路径；无效范围不阻塞打开。
- **回退**：若 parity 范围扩展风险超预期，Day-0 前决定整项顺延或仅保留导出范围并显式禁用 range parity？本稿要求整项（含 parity），不满足即顺延并记录，不静默降级；实现后每项独立 commit 可整体 revert。

---

## 2. ① 浏览器基础 B-17：Reader 视图内查找与打印一致（S–M）

### 2.1 用户场景

用户在 Reader 阅读模式读长文，按 ⌘F 查一个术语：今天查找栏搜索并高亮的是被遮住的**原页面**（含导航/广告），Reader 正文没有命中高亮，计数/片段也不对；按 ⌘P 打印/存 PDF 时输出的同样是隐藏原页而不是 Reader 排版。用户需要在 Reader 模式下查找、上一个/下一个、大小写/整词、跨标签扫描与打印都针对当前 Reader 文档；未进入阅读模式、Reader 正在加载或已退出时行为与今日一致。

### 2.2 现状依据（2026-12-21 `main` `d42bac84` 复核）

- **Reader 是独立 WKWebView + controller（EXISTS）**：`Features/Browsing/WebView.swift:124` `BrowserState`；`:293` `isReadingMode`；`:423-427` `readerTitle/readerContent/readerBaseURLString`；`Views/SelectedTabContent.swift:807-825` 阅读模式渲染 `ReaderView`；`Features/Reader/ReaderView.swift:30-32` `@StateObject private var readerController = ReaderController()`；`:660-740` `ReaderWebView` 创建独立 `WKWebView`、`controller.attach(wv)`、`didFinish` 重绘高亮；`ReaderController.swift:8-18` 仅弱引用 `webView` 与高亮/朗读/翻译方法，无 find/print/ready 状态。
- **查找栏固定在标签内容上方但总作用于原 webView（EXISTS / 错目标）**：`Views/SelectedTabContent.swift:129-153` 无条件显示 `FindBar`；`Views/ContentView.swift:1264-1385` `showFindBar/hideFindBar/performFindAll/performFindNext/performFindPrevious/runWholeWordFind` 全部调用 `tab.browser.webView`（:1292、:1317、:1332、:1362、:1381 等），不判断 `isReadingMode`；`WebView.swift:1132-1245` 提供 `findCountJS/findSnippetJS/wholeWordFindJS/wholeWordClearJS`（通用 document JS，可复用到 reader webview）；`Features/Browsing/CrossTabFindStore.swift:50-72` `scanMatches` 遍历其他标签 `tab.browser.webView.evaluateJavaScript`，阅读模式标签会扫描隐藏原页；`openAndFind`（:82-100）同样只操作 `tab.browser.webView`。
- **打印固定原 webView（EXISTS / 错目标）**：`Features/Browsing/BrowsingActions.swift:351-361` `printPage()` 使用 `tab.browser.webView.printOperation(with: printInfo)`；菜单/快捷键 ⌘P 经 `AppCommands.swift:291` → `ContentView.printPage()`（:1393）→ `BrowsingActions.printPage()`；`Toolbar.swift:1359` 同一 action；`Features/Agent/BrowserToolProvider+PageTools.swift:2287-2292` 的 Agent `printPage` 工具独立操作传入 webview（本项不改，文档注明边界）。
- **已存在但无共享入口**：`Views/ContentView+Toolbar.swift:99-108` / `SelectedTabContent` 已有 `ReaderView` 所需回调；`AutomationServer.swift:1286` `GET /reader` 已返回阅读状态（`readerState` :16356+ 含 style/title/contentChars），但没有 `readerReady/printTarget/find`，也没有可驱动 reader 查找的桥端点。

### 2.3 设计契约

- **Core（Foundation-only）** `Features/Reader/ReaderTargetCore.swift`（进 `tests/run.sh`）：`enum Target { reader, page, none }`（`rawValue` `"reader"|"page"|"none"`）；`static func findTarget(isReadingMode: Bool, readerReady: Bool, hasPage: Bool) -> Target`（阅读模式：ready→reader，未 ready→none；非阅读：hasPage→page，否则 none）；`static func printTarget(isReadingMode: Bool, isLoading: Bool, readerReady: Bool, hasPage: Bool) -> Target`（阅读模式且 !isLoading 且 ready→reader；阅读模式其他→none，**不回退 page**；非阅读有页→page）；`static func steppedIndex(current: Int, count: Int, backwards: Bool) -> Int`（count≤0→-1；current 钳到 0..count-1；wraps）；`ReaderFindOutcome { count: Int; currentIndex: Int; hasMatch: Bool; snippet: String; usedWholeWord: Bool; unsupportedWholeWord: Bool }` 纯结构供 controller/桥共用（Core 只含 target/index 逻辑）。
- **共享 controller**：`BrowserState` 增 `let readerController = ReaderController()`（不触发 `_webView` 懒建；随 `BrowserState`/tab 生命周期释放；新增 tab 即存在，不写磁盘）；`ReaderView` init 增 `controller: ReaderController` 参数（`@ObservedObject` 或 `let` 均可，controller 不发布 UI 状态）、删除 `@StateObject`；`SelectedTabContent.swift:807` 传 `tab.browser.readerController`；`ReaderWebView` `makeNSView` 调 `controller.attach(wv)`，Coordinator `didFinish` 调 `controller.markReady()`，`dismantleNSView` 调 `controller.detach(wv)`（并保留原 scroll 持久化）。
- **ReaderController**：
  - 状态：`private(set) var isReady = false`（attach 置 false 并清上轮查找状态；markReady 置 true；detach 置 false）；`private(set) var lastFind: ReaderFindOutcome?`；`private var wholeWordActive = false`。
  - `func find(query: String, caseSensitive: Bool, wholeWord: Bool, backwards: Bool, wraps: Bool) async -> ReaderFindOutcome?`（webView 不存在/未 ready 返回 nil）：trim 非空校验由调用方；`wholeWord && !wholeWordActive`（或 index 0）先调用 `WebView.wholeWordFindJS(query:caseSensitive:index:)` 取 `count/index/snippet`；若返回 `unsupported:true` → 清整词高亮、回退标准查找并置 `unsupportedWholeWord=true`；否则更新 lastFind 并用 `webView.find(query, configuration: WKFindConfiguration(caseSensitive:wraps:backwards))` 触发滚动高亮（结果与 JS 计数保持一致，若 `matchFound=false` 则 count 以 JS 为准但 hasMatch=false? 采用 `JS count` 作为显示，`find` 回调仅驱动滚动/确认）——具体实现可复用 `ContentView` 现有 `runWholeWordFind`/standard 查找逻辑抽成共享 helper（把 JS 构造/解析收敛到 `ReaderController` + 现有静态 JS，避免两份）。普通查找：`config.wraps = wraps`、`config.backwards = backwards`、`config.caseSensitive = caseSensitive`，随后 `evaluateJavaScript(WebView.findCountJS(...))` + `WebView.findSnippetJS(...)` 得 count/snippet；next/previous 时 `index = ReaderTargetCore.steppedIndex(current: lastFind?.currentIndex ?? 0, count: count, backwards:)`。返回 `ReaderFindOutcome`（`usedWholeWord`、`unsupportedWholeWord`）。
  - `func clearFind()`：`evaluateJavaScript(WebView.wholeWordClearJS())`；重置 `lastFind=nil`, `wholeWordActive=false`。
  - `func printOperation(with printInfo: NSPrintInfo) -> NSPrintOperation?`：`guard isReady, let webView else { return nil }`；返回 `webView.printOperation(with: printInfo)`（不自动 `.run()`；由调用方运行）。
- **ContentView 查找路由**：`showFindBar`/`hideFindBar` 不变 UI 状态；`hideFindBar` 清 `findString/findSnippet/findHasMatch/findMatchCount/findCurrentIndex`，按 `ReaderTargetCore.findTarget` 清对应 webview（reader → `controller.clearFind()`；page → 既有 JS 清整词；none → 无）；`performFindAll`：`guard let tab = tabManager.selectedTab, !findString.isEmpty`；`let target = ReaderTargetCore.findTarget(isReadingMode: tab.browser.isReadingMode, readerReady: tab.browser.readerController.isReady, hasPage: !tab.isOnNewTabPage)`；`.reader` → `Task { let outcome = await controller.find(... wholeWord: findWholeWord, backwards: false, wraps: false); 主线程更新 findHasMatch/count/current/snippet; 若 outcome?.unsupportedWholeWord == true { findWholeWord = false; 重查 } }`；`.none` 且 isReadingMode → 重置零状态（不访问原 webView）；`.page` → 现有代码原样；`performFindNext/Previous` 同理 `.reader` 调 `controller.find(... backwards: next?false:true, wraps:true)` 更新计数与索引；`.none` 清零；整词模式统一由 controller/JS 结果驱动（reader 使用现有 `WebView.wholeWordFindJS`；page 保持既有 `runWholeWordFind` 行为；共用 `ReaderTargetCore.steppedIndex` 若适用不强制改 page 既有测试结果）。跨标签 `CrossTabFindStore.scanMatches`：对每个 tab 若 `isReadingMode && readerController.isReady` 用 `tab.browser.readerController.webView` 执行 `scanJS`；阅读模式未 ready 跳过（不创建/读取隐藏页 webView）；普通 tab 保持现有 `webView` 路径；`openAndFind` 只负责选中标签（保留既有查找状态由 FindBar 管理；不再对阅读模式标签直接 evaluate 原 webView）。
- **打印路由** `BrowsingActions.printPage()`：取 selectedTab；`guard let tab, !tab.isOnNewTabPage else` 兼容；`let target = ReaderTargetCore.printTarget(isReadingMode: tab.browser.isReadingMode, isLoading: tab.browser.isReaderLoading, readerReady: tab.browser.readerController.isReady, hasPage: true)`；构造 printInfo 同现有；`.reader` → `tab.browser.readerController.printOperation(with: printInfo)?.run()`；`.page` → 现有 `tab.browser.webView.printOperation(with: printInfo).run()`；`.none` → return（不打印隐藏原页）。`ContentView.printPage`/`Toolbar` 入口不变（都走 `BrowsingActions`）。
- **UI**：`ReaderView` 工具条（现返回/字号/朗读/摘要等）加 `Find` 图标按钮（`magnifyingglass`，help "Find in Reader" / localization，`onFind` 回调），`SelectedTabContent` 传 `onFind: { content.showFindBar() }`；`FindBar` 在阅读模式下的可见性与样式不变（仍位于内容上方，因目标改为 reader，计数/片段/高亮来自正文）；`FindBar` 无需新参数；若 `wholeWord` 不支持自动退回时 `findWholeWord` 置 false 由 ContentView 更新。AX `reader.find`。
- **桥**：`GET /reader` 既有响应（`readerState`）新增字段：`readerReady: Bool`、`printTarget: String`（由 `ReaderTargetCore.printTarget` 计算当前选中标签）、`find: {count:Int,currentIndex:Int,hasMatch:Bool,snippet:String}`（无查找时 0/-1/false/""；来自 `readerController.lastFind` 映射，`currentIndex` 无命中用 -1 或 0 与 UI 对齐；计划固定 `-1` 无命中）。新增 `POST /reader/find {query:string, action?: "all"|"next"|"previous"|"clear", caseSensitive?:bool, wholeWord?:bool}`：目标必须为选中标签且 `isReadingMode && readerReady`，否则 `{ok:false, code:"not-reading"|"reader-not-ready", error:"Error: <code>"}`；`query` 空或 >200 字符（clear 除外）→ `invalid-query`；调用 controller 同一 `find/clear` 方法（`action` 默认 all；all/next/previous 都返回更新后的 `{ok:true, target:"reader", count, currentIndex, hasMatch, snippet, wholeWord}`；clear 返回 `{ok:true, target:"reader", count:0, currentIndex:-1, hasMatch:false, snippet:""}`）；仅滚动/高亮，不写页面 DOM 数据/存储/网络。`ep` 文档 + `BRIDGE.md` 同步。
- **Fixture/快照**：`ReaderFindFixtureView`（固定 reader 样式 HTML 画面 + 查找条 `count=3 1/3` + snippet + `Find target: Reader · Print target: Reader` 标注）注册 `readerfindprint`。

### 2.4 状态机、真值表与错误码

| 场景 | findTarget | 查找行为 | printTarget | 打印行为 |
|---|---|---|---|---|
| 非阅读、普通页 | `.page` | 现有 `tab.browser.webView` 查找/整词/计数 | `.page` | 现有原页打印 |
| 非阅读、新标签页/无页 | `.none` | 清零，不创建 webView | `.none` | 无操作 |
| 阅读模式、已加载（ready） | `.reader` | `readerController` 查找/JS 计数/整词/片段 | `.reader` | reader webView `printOperation` |
| 阅读模式、正在加载（isLoading）或未 ready | `.none`（find 在 reader ready 前也 `.none`） | 清零，不触碰隐藏原页 | `.none` | 无操作（不回退原页） |
| 退出阅读模式/关闭标签 | 按当前状态 | `hideFindBar` 清原状态；controller detach 使 ready=false | `.page`/`.none` | 回到原页/无操作 |
| Reader 整词 JS `unsupported` | `.reader` | 回退标准查找，`findWholeWord=false` | — | — |
| 跨标签扫描：其他 tab 阅读中且 ready | — | 扫描 reader webView 计数/片段 | — | — |
| 跨标签扫描：其他 tab 阅读中未 ready | — | 跳过（0），不读取隐藏原页 | — | — |
| `/reader/find` 非阅读/未就绪/空 query | — | — | — | 返回 `not-reading`/`reader-not-ready`/`invalid-query`，零副作用 |

- 错误码：`not-reading`、`reader-not-ready`、`invalid-query`（桥）；UI 不弹错误，仅 FindBar 显示 Not found/计数。

### 2.5 UI 线框（文字）

```
ReaderView 工具条:  ‹ Back   [🔍 Find]   A-  A+   …   (摘要/翻译)
┌─ Find in page… ─────────────────────────────────────────────────┐
│ [ magnifier  term        ]  W  Aa   1 / 3    ‹  ›   ⧉   Done   │
│    …context snippet from Reader content…                        │
└─────────────────────────────────────────────────────────────────┘
（Reader 正文中当前命中高亮；查找栏之上仍是标签内容，不再影响隐藏原页）
```

### 2.6 性能与安全预算

- 查找仅操作当前 reader webview（阅读模式已加载文档）；计数/片段 JS 与现有页面查找同款单次 `evaluateJavaScript`，防抖沿用 FindBar `onChange` 逐次请求（可保留现有行为；异步结果带 query 代次/序号校验，旧结果不覆盖新输入——新增 controller 内部 `findRevision`，每次 find 开始 `&+=1`，回调前比对，旧回调丢弃）。
- 共享 controller 弱引用 webview，不持有 tab/视图；不创建隐藏原页 webview（阅读模式分支在访问 `webView` 前判断）；不改变 `BrowserState` 懒建规则；无网络/存储写入；打印由用户显式触发（E2E 不调用 `.run()`，避免模态面板占前台）。
- 跨标签扫描对阅读中就绪标签读 reader webview；未就绪跳过，不触发懒建。

### 2.7 实现拆解与验收矩阵

- 文件：新增 `Features/Reader/ReaderTargetCore.swift`；修改 `Features/Reader/ReaderController.swift`、`ReaderView.swift`、`Features/Browsing/WebView.swift`（BrowserState 属性 + isReadingMode 相关无改动）、`Features/Browsing/CrossTabFindStore.swift`、`BrowsingActions.swift`、`Views/ContentView.swift`、`Views/SelectedTabContent.swift`、`App/AutomationServer.swift`（`/reader` 响应 + `/reader/find` ep/route + snapshot token）、`AutomationServer+V0946Fixtures.swift`；`docs/BRIDGE.md`；`tests/v0946_reader_target_harness.swift`、`tests/reader-find-print-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`；本地化/AX。
- **Harness（目标 ≥16）**：`findTarget/printTarget` 全真值表（8 组合 + isLoading 组合）；`steppedIndex` 绕回/越界/count 0/负 current；`ReaderFindOutcome` 字段与 `unsupportedWholeWord` 回落真值；确保无 reading mode 之下不触碰 page 的选择逻辑。
- **定向 E2E `reader-find-print`（目标 ≥18）**：本机 loopback 静态页（正文含唯一词 "reader-target-word"，原页另有广告/导航含 "ad-only-word" 且正文不含）；后台封闭实例 `/navigate` 打开 → 借用前台 `with_foreground()`（同 `reader-colors-e2e.py`；借不到 exit 3，不计通过）执行 `toggleReader` 进入阅读模式；`GET /reader` 断言 `readingMode`、`readerReady:true`、`printTarget:"reader"`；`POST /reader/find {query:"reader-target-word"}` → `target:"reader"`, count ≥1, hasMatch true, snippet 含该词；`query:"ad-only-word"` → count 0/hasMatch false（证明没有搜隐藏原页）；next/previous 索引变化/绕回；`wholeWord:true` 返回 `wholeWord` 结果或 `unsupportedWord` 回落；`caseSensitive` 真值；`action:"clear"` 清零；非阅读标签 `/reader/find` 返回 `not-reading`；退出 reader 后 `GET /reader printTarget:"page"` 且页面查找行为不变（通过现有 `/command toggleFind` 或 controller? 不依赖前台时只断言状态；页面查找回归由既有 `agent-find`/页面查找覆盖）；`/panel/snapshot name=readerfindprint` PNG；清理临时页与状态。打印不实际弹面板：断言 `printTarget` 与（可选）通过 `/reader` 信息确认 readerReady；文档写明打印对话框由人工复核（不假装自动跑过）。
- 回归：`reader-target`、`reader-colors`、`reader-typography`、`agent-find`（部分 reader 用例可能借前台/锁屏跳过，按环境记录，不冒充通过）。静态门同上。
- **第 0 天 Go/No-Go**：最小验证——`BrowserState` 增 controller + ReaderView 共用后在后台封闭实例能进入阅读模式并 attach（`/reader` 可读到 ready）；对 reader webview 执行 `findCountJS` 得到正文计数且原页计数不同；`controller.printOperation(with:)` 返回非 nil（不 `.run()`）；若 ReaderView 重建/切换字号导致 controller 失联或无法访问 webview → 修正设计（如注册表）后再开工，不半交。

### 2.8 风险与回退

- **懒建/生命周期**：共享 controller 挂在 `BrowserState` 上不创建 webview；`ReaderView` 重建（字号/主题 `.id`）会 detach/attach 同一 controller，`attach` 清 ready/lastFind，`didFinish` 重新 ready；查找请求带 revision 防旧回调覆盖；关闭标签释放 controller（weak webView，无环）。
- **行为兼容**：非阅读模式路径代码保持（保留现有 `performFind*` page 分支）；`FindBar` UI 不变；跨标签扫描对阅读模式标签改为 reader webview，原页文本不再被搜到（预期修复）；页面查找回归失败说明改动越界。
- **打印边界**：阅读模式加载中/未就绪时打印为无操作（不回退原页）；人工验证打印输出需用户过目（自动化不弹打印面板）；Agent `printPage` 工具仍操作当前 webView（文档说明）。
- **回退**：Core/路由独立；每项独立 commit 可整体 revert；不影响页面查找缓存/整词测试原用例。

---

## 3. ② Agent 基础 A-18：会话 fork 谱系与分支导航（M）

### 3.1 用户场景

用户在长会话中从某条消息 fork 出新分支做另一方向试验，继续聊十几轮后想回到父会话看原上下文，或比较同一父会话下的多个分支；今天分支只有 "Fork: …" 标题和一段系统提示，父会话找不到、兄弟分支看不出、消息 fork 入口完成后只提示“去会话列表找”。用户需要：fork 时记录来源会话与消息；会话列表/历史列表显示分支来源徽标与副标题；当前分支聊天顶部显示 `Forked from <父> · Branch 2/3`，可一键回到父会话或切换兄弟分支；父会话被删除/移入回收站时明确显示不可用而不崩溃；旧会话（无来源信息）保持原样。

### 3.2 现状依据（2026-12-21 `main` `d42bac84` 复核）

- **模型无谱系字段（MISSING）**：`Features/Agent/Conversation.swift:3-14` 字段（id/title/createdAt/updatedAt/pinnedAt/deletedAt/messages/inputHistory/planSteps/turnActive/directive/budgetStopLevel/pendingApproval/queuedMessages/profileID/contextPackIDs/modelProfileID/planMode/workingDirectory/answerVariants/lastCompaction/compactedUsage），无 fork 来源；`:55-115` 手写 `CodingKeys`/`init(from:)`/`encode(to:)` 全部 Optional + `decodeIfPresent` 模式可直接扩展。
- **fork 只复制消息与标题（EXISTS / 无关联）**：`Features/Agent/AgentSessionStore.swift:2542-2565` `forkConversation(from:in:)` 读 `conversationStore.conversation(for:)`，复制 `source.messages[...index]`，标题 `Fork: \(source.title)`，追加系统消息说明，保存新会话并返回 id；无 parentID/messageID 记录；`AgentPanel.swift:1144-1148` fork 完成后只设 `forkNote` 提示去列表找；`AgentPanel.swift:1451-1462` 显示该提示。
- **列表/历史 UI 平铺（EXISTS）**：`Features/Agent/AgentWindowSidebar.swift:272-350` 按时间分组的原生 List，行/右键仅 Open/Rename/Delete；`AgentHistoryListView.swift:466` 遍历 `group.items`、`:576-660` `ConversationRow` 显示标题/当前/置顶/live 徽标等，无来源信息；`AgentPanel.swift:200-224` 主聊天区（`mainContent`）无谱系条。
- **Store/回收站/导出边界（EXISTS）**：`ConversationStore.swift:43-67` loadAll/save 走 Codable；`:229` 等删除/trash/restore/purge 仅按 id 操作；`.archive.json` 伴生归档独立不受影响；`AutomationServer.swift:1076-1077` `GET /agent/conversations/json` 与 `POST /agent/conversations/import` 走 `AgentConversationCodec`（`desire-conversation/2`）；`AutomationServer.swift:471` `GET /conversations` 现有条目无 fork 字段；无 `/conversations/fork`、`/conversations/lineage` 端点。
- **导出/导入测试基础（EXISTS）**：`tests/agent-json-e2e.py` 通过 `/agent/conversations/import` 造夹具会话并用 `/conversations/delete` 清理，证明 E2E 可在封闭实例自动造/删会话（A-18 E2E 可复用）。

### 3.3 设计契约

- **Model** `Conversation`：
  - 新增 `nonisolated struct ForkOrigin: Codable, Equatable, Sendable { var parentConversationID: UUID; var parentMessageID: UUID?; var forkedAt: Date }`（置于 Conversation.swift 内/同模块）；`var forkOrigin: ForkOrigin? = nil`；`CodingKeys` 增 `.forkOrigin`；`init(from:)` `decodeIfPresent(ForkOrigin.self, forKey:.forkOrigin)`；`encode(to:)` `encodeIfPresent`。Roundtrip 保留；旧会话文件缺键 nil；nil 时 JSON 不写键（与旧文件同形）。
- **Core（Foundation-only）** `Features/Agent/ConversationForkCore.swift`（进 `tests/run.sh`）：
  - `static func makeBranch(source: Conversation, messageID: UUID, now: Date = Date(), newID: UUID = UUID()) -> Result<Conversation, Failure>`：`Failure { invalidMessage, selfOrigin? }`；找到 `index`；`messages = Array(source.messages[...index]) + [AgentMessage(role:.system, content: String(localized: "Forked from conversation \(source.title) — history above is a copy; new turns continue here."))]`（消息文案由 UI 层传或 Core 用 `String(localized:)` 与现有完全相同；保留 title `String(localized: "Fork: \(source.title)")`——注意 fork 时 localized 解析与原实现同路径，harness 断言结构/前缀）；新 `Conversation(id:newID,title:...,createdAt:now,updatedAt:now,messages:...)`，`forkOrigin = ForkOrigin(parentConversationID: source.id, parentMessageID: messageID, forkedAt: now)`；**不复制** inputHistory/planSteps/turnActive/directive/budgetStopLevel/pendingApproval/queuedMessages/profileID/contextPackIDs/modelProfileID/planMode/workingDirectory/answerVariants/lastCompaction/compactedUsage（保持既有 fork 语义——旧实现仅复制消息 + 新标题/时间；如旧实现因 `Conversation` init 默认值恰好带出其它默认字段，以现有字段默认 nil 为准）。
  - `static func parentID(of conv: Conversation) -> UUID?`；`static func siblings(of id: UUID, in conversations: [Conversation]) -> [Conversation]`：按共同 `forkOrigin?.parentConversationID` 分组（父自己不在内），排序 `(forkedAt, id.uuidString)` 升序；`static func lineageSummary(for id: UUID, in conversations: [Conversation]) -> Summary?`：找不到当前会话时 nil；`Summary { currentID; parent: ParentRef? (id,title,available); parentMissing: Bool; rootID: UUID; depth: Int; truncated: Bool; hasCycle: Bool; siblingIndex: Int?; siblingCount: Int; siblings: [SiblingRef]; childrenCount: Int; isFork: Bool }`；父缺失（不在 `conversations` 活跃列表）→ `parentMissing=true, parent=nil`；循环（A→B→A 或自指）时 `hasCycle=true`，导航在检测到重复时将当前路径截断且 parent 仍可解析到已存在对象（仅做展示，不修改数据）；深度上限 64；`isFork = conv.forkOrigin != nil`；旧版 fork（无 forkOrigin）`isFork=false`（不推断）。
  - `static func pathToRoot(id:in:) -> [UUID]`（含当前，截断/环保护）。
- **Store** `AgentSessionStore.forkConversation(from:in:)`：保留签名 `@discardableResult func forkConversation(from messageID: UUID, in conversationID: UUID) -> UUID?`；内部改用 `ConversationForkCore.makeBranch`（取 `conversationStore.conversation(for:)`，过期消息 id 返回 nil 保持）；`conversationStore.save(branch)`；返回 `branch.id`；其余逻辑不变（不切换当前会话，保持既有行为）。`ConversationStore` load/save/trash/restore/purge 无需字段特判（Codable 带走）；`rename`/`setPinned` 只改对应字段不丢 `forkOrigin`。`AgentConversationCodec`（导出/导入 `desire-conversation/2`）明确**不序列化/不恢复 `forkOrigin`**（导出 payload 无该键；导入构造 Conversation 后 `forkOrigin=nil`；避免悬空父 ID 与跨设备误连）；`AgentArchive`/归档伴生文件无影响。
- **UI**：
  - `AgentWindowSidebar` 行：`AgentWindowSidebarRow`（同文件/邻近）在有 `forkOrigin` 时标题前/后加 `arrow.triangle.branch` 小图标（help "Forked conversation"，AX `agent.conversation.forkBadge`），行副标题（若有空间）显示 `From: <父标题>`（`ConversationForkCore.summary` 取父标题，父缺失显示 "Source conversation unavailable"）；右键菜单在 Open 后追加 `Go to Parent`（父存在才显示；调 `sessionStore.loadConversation(parentID)` + `onActivateChat()`）与 `Siblings` 子菜单/`Previous Sibling`/`Next Sibling`（同父至少 2 个时显示；调 load + activate）；多选模式不受影响。
  - `AgentHistoryListView.ConversationRow`：同样加 fork 徽标与 `From:` 副标题（现有行副标题区追加；不破坏当前/置顶/运行中徽标布局）；行 context menu/操作加 `Go to Parent`/分支导航（与侧栏共用一个小 helper/view `ConversationLineageMenuItems`）。历史页搜索/分组逻辑不变。
  - `AgentPanel` 主内容顶部（message list 上方，若当前会话有 `forkOrigin` 且非空白/空态）：`ConversationLineageBar`：`Forked from <父标题|Source conversation unavailable> · Branch <i>/<n>` + 按钮 `Parent`、`‹`、`›`；无兄弟时隐藏前后按钮；按钮 action：父/兄弟存在 → `store.loadConversation(id)`（会话已 load 流程）；不存在禁用或隐藏；父缺失提示文案保持可见；AX `agent.lineage.bar`、`agent.lineage.parent`、`agent.lineage.prev`、`agent.lineage.next`、`agent.lineage.label`；不改变 `mainContent` 骨架/滚动（条高 ≤22pt，消息区剩余自适应）。
  - `AgentWindowSidebar`/`AgentHistoryListView` 行需要编辑的 `Conversation` 单调小高度；不引入新 Store/观察中心；`AgentPanel` 通过 `conversationStore.conversations` 计算 summary（已有 `@ObservedObject`/state 传递，按现有模式取）。
  - 三语键：`Forked from %@`, `Source conversation unavailable`, `Forked conversation`, `Go to Parent`, `Branch %1$lld/%2$lld`, `Invalid fork link` 等；与既有 `Fork: %@`/系统说明不冲突；`Localizable.xcstrings` 注意大小写/省略号碰撞。
- **Bridge**：
  - 新增 `POST /conversations/fork {conversationID: uuid, messageID: uuid}`：通过 `AppState.live?.conversationStore`（或 `ConversationStore()` 读盘? 与现有 `/conversations` 一致用 `AppState.live?.conversationStore`）取源会话，`ConversationForkCore.makeBranch`，保存；返回 `{ok:true, id, title, parentConversationID, parentMessageID, createdAt, updatedAt}`；源/消息不存在 `not-found`/`message-not-found`；不切换任何 live session/不触发模型；错误 `invalid-input/not-found/message-not-found/save-failed`。
  - 新增 `GET /conversations/lineage?id=<uuid>`：返回 `lineageSummary` + `parent`/`siblings` 排名（含 current），缺父/环节点如实；不存在 `not-found`；只读。
  - `GET /conversations` 每行仅当有 `forkOrigin` 时增 `forkParentID`/`forkOriginMessageID`（字符串 uuid；无来源不出现键或 null？统一仅存在时加，保持旧测试无额外必有键；tests 可断言）；`GET /conversations/search` 结果不变（或可选不改）。
- **Fixture/快照**：`ConversationForkFixtureView`（固定父会话 + 三分支 + 当前 branch 2/3 + 列表徽标 + 谱系条）→ `conversationforklineage`。

### 3.4 状态机、真值表与错误码

| 场景 | 结果 |
|---|---|
| fork 有效源+消息 | 新会话复制消息前缀 + 系统说明，title `Fork: <源标题>`，`forkOrigin={parentID,messageID,forkedAt}`，保存；返回新 id |
| fork 源不存在 / 消息不存在 | 返回 nil（UI 原行为）；桥 `not-found`/`message-not-found`；零写入 |
| 旧会话 JSON 无 `forkOrigin` | 解码 nil；UI 不显示徽标/谱系条；不推断来源 |
| 有 `forkOrigin` 且父在活跃列表 | summary.parent 有 id/title/available=true；兄弟按 forkedAt,id 排序；导航可用 |
| 父被 trash/删除/永久删除 | 子仍存在且 `forkOrigin` 保留；summary.parentMissing=true；列表显示来源不可用；子会话内容/消息不受影响；兄弟导航仍可用（若还有其他兄弟） |
| 父恢复（restore） | 子重新可解析父与分支；数据未改 |
| 循环/自指 `forkOrigin`（手改坏数据） | summary.hasCycle=true、path 截断；UI 显示 `Invalid fork link` 并按根处理；不崩溃、不写回数据 |
| 子会话导出 JSON / 再导入 | 导出 payload 不含 `forkOrigin`；导入后新会话 `forkOrigin=nil`；消息内容/候选/归档/用量保持既有往返 |
| 删除/静音分支 | 只操作目标 id；不影响父/兄弟；归档伴生文件按既有 |
| 桥 fork 成功 | 保存并通过 `/conversations/lineage` 立即可读；不修改 live 当前会话 |

- 错误码：`invalid-input/not-found/message-not-found/save-failed`。

### 3.5 UI 线框（文字）

```
Agent 窗口侧栏                          聊天区顶部（当前为分支）
┌──────────────────────────┐   ┌────────────────────────────────────────┐
│ ⋔ Fork: 发布流程讨论  2/3 │   │ ⑂ Forked from 发布流程讨论 · Branch 2/3 │
│   From: 发布流程讨论      │   │              [Parent]   [‹]  [›]        │
│ …                        │   ├────────────────────────────────────────┤
│ 发布流程讨论             │   │   …messages…                           │
└──────────────────────────┘   └────────────────────────────────────────┘
```

### 3.6 性能与安全预算

- `ConversationForkCore` 纯 O(n) 分组/路径（n 活跃会话通常 <几百）；summary 在 UI 仅对当前会话/可见行计算，避免每行全量扫描多次（可在列表层按父 id 索引一次或调用 O(n) 小集合；不新增全局缓存/持久索引）。不改 Conversation 文件体积（仅可选小对象）；不改自动保存频率。
- 不新增网络/同步键/工具名；fork 不复制归档/用量/密钥（保持既有最小继承）；桥只返回会话 id/标题/谱系元数据，不返回消息正文；无敏感信息泄漏；不自动切换 live 会话（桥测试不污染运行回合；E2E 清理自己创建的会话）。
- `AgentConversationCodec` 剥离 `forkOrigin` 避免跨设备悬空引用/隐私关系泄漏（父子标题仅在本地读取）。

### 3.7 实现拆解与验收矩阵

- 文件：新增 `Features/Agent/ConversationForkCore.swift`；修改 `Conversation.swift`、`AgentSessionStore.swift`（forkConversation 调用 Core）、`ConversationStore.swift`（如需导出/删除辅助）、`AgentWindowSidebar.swift`、`AgentHistoryListView.swift`、`AgentPanel.swift`、`Features/Agent/AgentConversationCodec.swift:12`（导出/导入剥离 `forkOrigin`）、`App/AutomationServer.swift`（ep/route + `/conversations` 列表字段 + snapshot token）、新增 `App/AutomationServer+ConversationLineage.swift` 或内联 case、`AutomationServer+V0946Fixtures.swift`；`docs/BRIDGE.md`；`tests/v0946_conversation_fork_harness.swift`、`tests/conversation-fork-lineage-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`；本地化/AX。
- **Harness（目标 ≥20）**：makeBranch 复制前缀含该消息、追加系统消息、不复制其它字段、title/forkOrigin 正确；无效 messageID；老 `Conversation` JSON 无键 nil；带 forkOrigin roundtrip；siblings 排序（forkedAt 相同按 id）；summary 父存在/缺失/回收站（不在列表）；depth/path/cycle/self-parent/截断；childrenCount；`isFork`；编码 nil 省略键。
- **定向 E2E `conversation-fork-lineage`（目标 ≥18）**：封闭实例用 `/agent/conversations/import` 造源会话（3 条消息，记录 id）；`POST /conversations/lineage?id=源` → `isFork:false`；`POST /conversations/fork {conversationID, messageID}` → 新 id，`GET /conversations/lineage?id=新` 父=源、parentMessageID 正确、siblingCount=1；`/conversations` 行出现 `forkParentID`；再 fork 同源得第二分支 → siblingCount=2、排序正确、索引 current 正确；源会话 trash 后 lineage parentMissing=true 且新会话仍可查、消息数不变；restore 后 parent 恢复；`/agent/conversations/json?id=新` 导出不含 forkOrigin；再 import 得到无 forkOrigin 新会话（lineage isFork false）；`GET /conversations/lineage` 错误 id → not-found；`POST /conversations/fork` 无效 messageID → message-not-found 零新增；`/panel/snapshot name=conversationforklineage` PNG；`finally` 删除创建的全部会话（含导入/分支/父）并清理。
- 回归：`agent-json`、`agent-find`、`agent-variants`（若列表/行布局受影响）、`memory-profile`（会话 profile 字段不变），以及 `AgentHistoryListView`/侧栏相关冒烟（若有）。静态门同上。
- **第 0 天 Go/No-Go**：最小 harness（makeBranch/lineage）通过；封闭实例用 `/agent/conversations/import` 造会话 + 新 `/conversations/fork` 保存并可经 `/conversations` 读到；确认 Conversation JSON 新字段旧文件解码兼容、`AgentConversationCodec` 可显式剥离；若桥导入/删除路径不支持新分支清理或 Concurrent 保存冲突 → 调整设计/整项顺延，不半交。

### 3.8 风险与回退

- **兼容**：Optional 字段 + `decodeIfPresent`；旧会话/搜索结果/归档不受影响；`AgentConversationCodec` 剥离 forkOrigin 需更新相关快照断言（先确认 `agent-json` 允许未知缺键/导出 schema 未强制新键）；不推断旧 fork 保持零迁移风险。
- **列表性能/布局**：不改 List 分组模型；徽标/副标题按现有行副标题样式；父标题解析对每行调用 summary O(n²) 最坏（几百会话）可接受但避免在 body 循环里多次全量扫描——实现时在侧栏/历史页按 `conversations` 预建 `parentTitleByID` 一次（纯计算不持久）。
- **删除/回收站**：父删除不级联，子显示不可用；恢复后自动恢复；循环坏数据不崩。
- **回退**：独立字段/组件；不改 fork 消息复制语义；每项独立 commit 可 revert。

---

## 4. ③ 融合 F-18：DPP Action 参数契约审批前预检（M）

### 4.1 用户场景

用户让 Agent 在当前页执行一个 DPP 声明的 `pageAction`，但模型漏传必填参数或把 number/boolean 写错。今天系统先弹审批卡（用户阅读动作名后点“允许”），随后执行期才报 `missing required argument(s)` / `expects a number`——用户被无意义地打断、审批历史被合法“允许”污染，模型还得重试。用户希望：参数不合法时在审批前直接得到与执行期一致的明确错误（不弹审批、不执行、不写审批轨迹）；合法调用仍走原有审批/站点授权/风险分级；Studio 校验也能用样例参数预检动作契约。

### 4.2 现状依据（2026-12-21 `main` `d42bac84` 复核）

- **执行期已有参数校验（EXISTS）**：`Features/Agent/BrowserToolProvider+DOMTools.swift:1418-1481` `case "pageAction"` 解析 `action` 后，`:1448-1481` 对 `action.params` 检查 `required` 缺失与 `type == number/boolean`（`Double("\(value)")`/`Bool("\(value)")`；错误文案含 `got '\(value)'`）；`:1482+` 解析 run 步骤与模板 `{param}` 填充。
- **审批发生在执行校验前（MISSING preflight）**：`Features/Agent/AgentSessionStore.swift:6081` `gate(toolCall:risk:forceApproval:actionNotes:)` 做钩子/污点/策略/站点授权/白名单/风险升级，最终 `requestApproval`（:6416）挂起审批；`gate` 调用点 `:4526`（runTurn 主循环，在 outbound/purchase 评估之后）、`:5070`（子代理分支）、`:6492`（`runInspectorToolCall`）均在 `toolProvider.execute` 之前；审批/允许规则只看工具名/站点/风险，不解析 `pageAction` 的 `name`/`args` 或页面协议参数。
- **模型与校验核心（EXISTS）**：`Features/Agent/PageProtocol/DesireProtocol.swift:265-385` `ProtocolAction`（name/params/run/effects/danger…）与 `ProtocolParam { type: String?; description: String?; required: Bool? }`（无 enum/默认值）；`DPPStudioValidationCore.swift:1-80+` 只做协议/表单结构诊断与 action plan，不接收调用参数；`AutomationServer.swift:1339` `GET /protocol/inspect` 已列出 actions（name/description/effects/danger，未含 params），`:1489` `POST /dpp/studio/validate` 已存在，`/dpp/studio/preview` 等不接收 sample args。
- **布尔参数现状**：执行期 `let value = actionArgs[key]` 来自 JSON `[String: Any]`（`JSONSerialization` 中布尔为 `NSNumber`，`String(describing:)` 可能得到 `1`/`0`，`Bool("1")` 为 nil），因此 JSON 布尔值可能被误判 `expects a boolean`——F-18 Core 的规范化顺带修正，需在 harness 覆盖。
- **审批结果结构（EXISTS）**：`AgentApproval.swift:14-18` `enum ApprovalOutcome { allowedOnce, allowedAlways, denied }`；`ApprovalPolicyStore.swift:138-150` `recordHistory(toolName:decision:source:host:explanation:)`（explanation 可空）；改动应尽量不动 `ApprovalOutcome` 现有 case 语义，避免扩散到所有 switch。

### 4.3 设计契约

- **Core（Foundation-only）** `Features/Agent/PageProtocol/DPPActionArgumentCore.swift`（进 `tests/run.sh`）：
  - `enum Failure: String { unknownAction = "unknown-action", missingRequired = "missing-required", invalidNumber = "invalid-number", invalidBoolean = "invalid-boolean", invalidInput = "invalid-input" }`；`struct Issue { let code: Failure; let key: String?; let message: String }`；错误消息与现有执行文案一致（`Action '\(name)' missing required argument(s): \(missing.sorted().joined(separator: ", "))`、`Action '\(name)' argument '\(key)' expects a number, got '\(boundedValue)'`、`... expects a boolean, got '\(boundedValue)'`（`boundedValue` 取 `String(describing:)` 截断 40，避免异常超长；不输出审批/日志原文）；`unknown-action` → `Unknown action '\(name)'. Available: …`（截断）。
  - `static func normalizedString(_ value: Any) -> String`：`Bool` → "true"/"false"；`NSNumber` 检测 `CFGetTypeID(number) == CFBooleanGetTypeID()` → "true"/"false"，否则整数无 `.0`（`number.doubleValue` 有限且整数值用 Int 字符串，其余最短十进制/`String(describing:)`）；`String` 原样；其它 `String(describing:)`。
  - `static func validate(action: DesireProtocol.ProtocolAction?, actionName: String, args: [String: Any]) -> Result<[String: String], Issue>`：`action == nil` → unknownAction（若提供 available 列表则附在 message）；`params` 校验：缺 required → missingRequired（汇总所有缺失键，排序）；对提供的每个声明参数按 `type?.lowercased()`：`"number"` → 规范化字符串可解析为有限 `Double`（使用 `Double(s)`；拒绝 "nan"/"inf" 非有限）；`"boolean"` → 规范化为 "true"/"false"（接受 Bool/字符串 true/false 大小写不敏感；其它拒绝）；其它/未声明类型不校验（保持既有）；未知 key 忽略但保留在返回的规范化字典中？模板填充只用到 key；返回规范化后的所有 key（字符串）；空 actionName → invalidInput。
  - 纯逻辑附加：`static func missingRequired(params:args:) -> [String]`、`static func describeParams(_ params: [String: ProtocolParam]?) -> [[String: Any]]`（bridge `/protocol/inspect` 与 snapshot 用：name/type/required/description，排序稳定）。
- **执行期统一**：`BrowserToolProvider+DOMTools` `pageAction` 在取到 `action` 后调用 `DPPActionArgumentCore.validate(action:actionName:args: actionArgs)`；失败返回 `Self.fail(issue.message)`（与原失败语义一致，文案略去原值回显长度差—见兼容说明）；成功用返回 `normalizedArgs` 作为 `actionArgs`（`fillTemplates`/run 逻辑不改）；删除本地重复的 required/type 校验块。注意：解析 `name` 缺失/非字符串仍走原有 “Unknown action…” 或 `invalid-input` 语义（Core 空名 invalidInput → fail 文案）。
- **审批前 preflight**（`AgentSessionStore`）：
  - 新增 `private func pageActionPreflightError(_ toolCall: AgentToolCall, tab: Tab?) -> String?`（MainActor）：仅 `toolCall.function.name == "pageAction"`；解析 `toolCall.function.arguments` JSON 得 `name` 与 `args`；只有目标标签 `pageProtocolChecked == true` 且 `effectiveProtocol != nil` 时才用 `effectiveProtocol.actions.first(where:)` + `DPPActionArgumentCore.validate` 校验（失败返回 `issue.message`）；`effectiveProtocol == nil` 或协议尚未检查完成返回 nil（走既有审批/执行路径，由执行期 Core 报同一错误）；不触 DOM/页面写入。
  - 在三条真实工具执行 gate 前接入（**不进入** `gate`/`requestApproval`、不设置 `pendingApproval`、不写 outbound/purchase/actionNotes/PageActionLedger、不执行工具）：`runTurn` 主循环在解析到工具调用 `tc` 并算出 `risk` 之后、outbound/purchase 评估与 `gate` 调用（`:4420-4526`）之前调用；失败时追加 tool 消息 `content: "[pageAction blocked before approval: \(message)]"`（带 `toolCallId`/`toolName`）、`ApprovalPolicyStore.shared.recordHistory(toolName:"pageAction", decision:"blocked (DPP action preflight)", source:"dpp preflight")`、`checkpointSave()`，然后 `continue`；子代理分支（`:5070` 前）同样拦截并写 tool 结果；`runInspectorToolCall`（`:6492` 前）直接返回 `[pageAction blocked before approval: \(message)]` 字符串，不进入 `gate`。合法调用/无协议页/未就绪页保持原审批与策略优先级不变（hook/taint/deny/site grant/whitelist/风险升级等对合法调用照旧；`ApprovalOutcome` 枚举不改）。
  - `simulateApprovalForTesting`（`:6646`）是桥测试钩子，不改；其 `pageAction` 模拟需自行提供合法参数。
- **Studio validate/桥**：
  - `DPPStudioValidationCore.validate` 增加可选参数 `preflightAction: String? = nil`、`preflightArgs: [String: Any]? = nil`（默认 nil，报告结构不变）；提供 `preflightAction` 时在 `Report` 增 `actionPreflight: ActionPreflight?`（`action/valid/code/message/missing/invalid`；内部从解码后的协议 actions 找 action 调 Core；协议不可读时 `valid=false` code `no-protocol`）；`Report.bridgeJSON` 仅在非 nil 时加 `actionPreflight` 键（旧调用/旧测试无此键）。
  - `POST /dpp/studio/validate` body 增可选 `action:string`、`args:object`；传 `action` 时透传并回 `actionPreflight`（无 `action` 时响应与旧完全一致）。
  - 新 `POST /dpp/action/preflight`：接受 `{protocol?:object|protocolText?:string, name?/host?/pathPrefixes?, action:string, args?:object}`；若 body 带 `protocol`/`protocolText`：按 Studio validate 同路径解析协议（解码失败返回 `{ok:true, valid:false, code:"no-protocol", message:...}`？或 `{ok:false, code:"invalid-input"}`？统一只读返回 `ok:true` + `valid`/`code`/`message`；非法参数类型 `ok:false, code:"invalid-input"`）；否则取活动标签 `effectiveProtocol`（无协议 → `ok:true, valid:false, code:"no-protocol"`）；用 Core 校验；响应 `{ok:true, valid:Bool, action, code?, message?, missing?:[String], invalid?:[String], normalizedArgCount:Int, source:"provided|page"}`；零写/零审批/零页面/零 DOM。
  - `GET /protocol/inspect` 的 actions 数组每项增 `params`（`DPPActionArgumentCore.describeParams(action.params)` 只读；无 params 返回 `[]`）；ep 文档/BRIDGE 同步。
- **UI/Fixture**：`DPPActionPreflightFixtureView`（固定协议动作：`opsCompose` 需 `topic:string` + `count:number` + `confirm:boolean`，展示 4 条预检结果 valid/missing/number/boolean）→ `dppactionpreflight`；`DPPStudioSheet` 校验区若已有 action plan，可在诊断中展示参数契约摘要（只读，用 `describeParams`；不改编辑控件；若实现成本高可仅桥+快照，计划要求 Studio 校验区至少显示每个 action 的 required/typed 参数摘要，供作者自查，纯展示）。

### 4.4 状态机、真值表与错误码

| 调用情形 | preflight 结果 | 审批 | 执行 | 历史 |
|---|---|---|---|---|
| 有效 action+args，正常审批策略 | nil | 原流程（requestApproval/策略/站点授权） | 原执行 | 原记录 |
| 缺 required 参数 | `missing-required` | 不弹、不挂起 | 不执行 | 记 `blocked (DPP action preflight)`，无 allowed/denied |
| number 参数非数字/NaN/Inf | `invalid-number` | 不弹 | 不执行 | 同上 |
| boolean 参数非 true/false（JSON bool 合法） | `invalid-boolean` | 不弹 | 不执行 | 同上 |
| action 名不在当前协议 | `unknown-action` | 不弹 | 不执行 | 同上 |
| 当前页无协议/协议未解析完成 | nil（不拦截） | 原流程 | 原执行（执行期报 unknown/invalid） | 原记录 |
| 非 pageAction 工具 | nil（不参与） | 原流程 | 原执行 | 原记录 |
| Studio validate 带 action/args | 回 `actionPreflight` | 无 | 无 | 无 |
| `/dpp/action/preflight` 带 protocol | 只读校验，返回 valid/code | — | — | — |
| 执行期绕过 preflight（测试/极端） | 执行期仍用 Core 校验，同一错误 | — | 失败 | 无 |

- 错误码：`unknown-action`、`missing-required`、`invalid-number`、`invalid-boolean`、`invalid-input`、`no-protocol`。

### 4.5 UI 线框（文字）

```
审批前（缺参）：
  Agent 回合 ── pageAction {name:"opsCompose", args:{topic:"…"}}
  └─ 不弹审批卡；工具结果: [pageAction blocked before approval: Action 'opsCompose' missing required argument(s): count]

Studio 校验（可选样例）：
  Action Contract
  opsCompose   topic:string*   count:number*   confirm:boolean
  Preflight [Sample args…]  →  ✗ missing-required: count   (不写入/不执行)
```

### 4.6 性能与安全预算

- preflight 每次 pageAction 多一次 JSON 解析 + 字典/协议 action 查找（O(params) ≤ 几十键），主 actor <1ms；不访问页面/DOM/网络；协议缓存复用 `effectiveProtocol`。
- 错误文案不回显完整参数值（截断 40 且仅原执行文案已有语义；审批历史不写参数值）；`recordHistory` 仅工具名/固定 decision/source，无参数/结果；bridge `/protocol/inspect` 的 `params` 只返回声明（type/required/description）不返回值。
- 执行期与审批前共用 Core 单点规则（不复制校验）；不新增审批 outcome case 扩散：通过 helper 在三条执行路径早拦截（`ApprovalOutcome` 枚举保持不变，减少全仓 switch 回归面）。
- 与 Agent 回合/审批/污点共享核心：发版按 D10 运行 190 + agent-eval；实现期每步回归审批相关定向（policy/approval/batch/memory? 具体 targeted 面：`agent-policy-transfer`、`agent-tool-toggle`、`agent-eval` 不进每次；`dpp-*` 回归）。

### 4.7 实现拆解与验收矩阵

- 文件：新增 `Features/Agent/PageProtocol/DPPActionArgumentCore.swift`；修改 `Features/Agent/BrowserToolProvider+DOMTools.swift`（pageAction 校验替换）、`Features/Agent/AgentSessionStore.swift`（preflight 包装 + 三处调用点）、`Features/Agent/PageProtocol/DPPStudioValidationCore.swift`、`Features/Agent/PageProtocol/DPPStudioSheet.swift`（校验区参数摘要展示）、`App/AutomationServer.swift`（ep/route/`/protocol/inspect` actions params/`/dpp/studio/validate`/snapshot token）、`App/AutomationServer+V0946Fixtures.swift`；`docs/BRIDGE.md`、`docs/DPP-PROTOCOL.md`（注明 params 校验位置/语义，不改协议版本）；`tests/v0946_dpp_action_argument_harness.swift`、`tests/dpp-action-preflight-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`；本地化/AX。
- **Harness（目标 ≥22）**：`normalizedString` 对 Bool/NSNumber(bool)/Int/Double/极大数/字符串/NSNull；validate：unknown/missing 多键排序/number 合法与非法（NaN/Inf/空串/中文）/boolean 字符串与 JSON bool/未声明类型忽略/未知额外 key 忽略/空名；describeParams 排序稳定/空；既有执行语义（原文案格式/缺失列表）；`ProtocolAction` 解码含 params；Studio validate 不传 action 输出键不变、传 action 加 `actionPreflight` 且零副作用。
- **定向 E2E `dpp-action-preflight`（目标 ≥20）**：loopback 页面带 DPP 协议（声明 `opsCompose`：`topic` required string、`count` required number、`confirm` boolean；另一个 `opsRefresh` 无参）：
  - 桥：`POST /dpp/action/preflight`（带 protocol JSON）valid/unknown/missing/number/boolean → `valid`/`code` 正确、不改页面/Store；不带 protocol 读取活动页 effectiveProtocol；`GET /protocol/inspect` actions 含 params；`POST /dpp/studio/validate` 带 action+args 回 `actionPreflight`（不带时响应无该键）；`/panel/snapshot name=dppactionpreflight` PNG。
  - Agent 审批前：在封闭实例中用脚本化模型/fake OpenAI（复用现有 DPP/E2E agent 夹具路径，Day-0 确认；或调用 `runInspectorToolCall` 桥入口 `POST /dpp/...`? 若无桥入口，使用 `POST /agent/...` 模拟工具调用已有测试钩子？设计需确认：可用现有 `agent-eval` 风格 fake provider 发 `pageAction` missing-arg 调用，断言**不出现** pending approval / `GET /approvals` 无新增、工具结果含 `[pageAction blocked before approval: …missing required…]`、回合继续；然后发合法调用断言照常弹审批/允许后执行成功（或通过站点逐动作授权放行）；断言审批历史仅记录 blocked 行（无 allowed/denied）。页面/协议在 fake 模型中用本地 server 的 DPP 页面。）
  - 执行期：如果直接通过 Agent 合法参数执行，仍会用 Core 规范化（JSON bool true 通过；错误类型执行期报同样错误）；回归 `dpp-studio-*`。
  - 清理本地页面/fake 端点/会话/临时文件。
- 回归：`dpp-studio-preview`、`dpp-studio-execution`、`dpp-studio-trial`、`dpp-studio-repair`、`dpp-forms`、`dpp-recovery`、`dpp-adapter`（协议解码不回归）；审批相关 `agent-policy-transfer`、`agent-tool-toggle`；静态门 + 本地化。
- **第 0 天 Go/No-Go**：最小 harness（Core 真值）；用本地 DPP 页面 + 现有工具调用测试路径验证：缺参 pageAction 在 `runTurn` gate 前被 `pageActionPreflightError` 拦截且未调用 `requestApproval`、未写 pendingApproval、历史记 blocked；合法调用仍走审批；Studio validate 带 action 返回 `actionPreflight`；若无法在当前架构中于审批前稳定拿到 `effectiveProtocol`（如页面协议异步未就绪）或早拦截破坏既有审批测试 → 调整（限定仅在 `pageProtocolChecked` 且有协议时预检）并验证后继续，仍不行则整项顺延。

### 4.8 风险与回退

- **审批语义**：只拦截“协议已就绪 + 参数不合法”的 pageAction；合法调用/无协议/非 pageAction 零变化；preflight 放在 outbound/purchase/actionNotes/gate 之前，失败零副作用/零挂起；`simulateApprovalForTesting` 不受影响。若 190/agent-eval 发现异常，先修/必要时回退 preflight 包装并保留 Core（但 Core 变更同样要过回归）。
- **文案兼容**：执行期错误文案在带值处可能因规范化略变（如 JSON bool true 之前报 expects boolean，现在通过——这是修复）；既有 DPP 测试断言错误文案/值需同步检查（不改断言语义，仅正确化）；`/protocol/inspect` 多 `params` 键（additive），旧测试按子集断言。
- **性能/安全**：O(params) 主 actor；不读 DOM/值；历史只记固定行；桥只返回声明。
- **回退**：独立 Core + 包装；每项独立 commit；若 preflight 引发审批回归且短时间不能定位，可 revert preflight 部分回到原审批后校验，但需要整项记录偏差（不允许半交隐藏）。

---

## 5. ④ 自动化 W-18：触发决策日志与 webhook runId 关联（M）

### 5.1 用户场景

无人值守任务在文件夹/订阅源/深链/webhook 触发后，用户只看到任务卡里一条 `Last skip: …`（下一次覆盖前一次），不知道昨晚 webhook 到底有没有进来、是被节流/条件筛掉/验签/重放还是真的触发了；工作流 webhook 收到 202 只有 `workflowID`，无法立刻把这次请求和运行历史/排障关联起来。用户希望：有一份本机脱敏的最近触发决策日志（≤200 条）可以查看/清除；每个 webhook 接受响应返回 `runId`，能对上 `/workflow/runs` 或任务运行历史里的那条记录；日志不泄露请求体/签名/令牌/条件值。

### 5.2 现状依据（2026-12-21 `main` `d42bac84` 复核）

- **触发链只有单条最新状态（PARTIAL）**：`Features/Agent/TaskTriggerCenter.swift:96-119` `fire(taskID:kind:force:context:)` 仅做节流判断后 `noteTriggered` + `AgentScheduler.triggerEvent`，返回 Bool；节流仅写日志不落任何可查状态；`:130-152` feed 过滤只 `noteFeedDrops`/`noteSkipReason` 覆盖单条；`:155-164` deeplink 未命中直接 false 不留痕；`:166-221` `summary`（`GET /agent/tasks/triggers`）只暴露 `lastSkipReason` 等。`Features/Agent/AgentScheduler.swift:260-291` `triggerEvent` 无返回 runID；`:281-289` `noteSkipReason` 只存最后一个原因（300 字符，写 `tasks[index].trigger?.lastSkipReason`）；`AgentScheduler.swift:774-805` `RunRecord` 已有 id/status/traceID/prompt/context 等（运行历史已实现）；`Features/Agent/AgentTasksView.swift:1128-1146` 仅显示 `lastSkipReason`。
- **Webhook 服务决策分散且 202 无 runId（MISSING 关联）**：`Features/Agent/WebhookTriggerServer.swift:270-345` `handleTask` 对 token/签名/时间戳/重放/条件/节流分别 `noteSkipReason` + 响应 401/200/429；`:318` 调 `TaskTriggerCenter.fire`；`:350-450` `handleWorkflow` 验签/重放/preflight/payload/并发后 `:429-437` 返回 `202` 仅 `{ok,accepted:true,workflowID}`，随后 `Task { _ = await WorkflowScheduledRunner.run(workflow, trigger:"webhook", inputs: values) }`，未传 runID；`WebhookTriggerServer.swift:150-165` 内存 auth 失败摘要只存每工作流最后一条。
- **工作流运行记录已有 ID（EXISTS）**：`Features/Workflows/WorkflowScheduledRunner.swift:19-32` `run(workflow:trigger:inputs:traceID:)` 调 `WorkflowPlayer.run`；`WorkflowPlayer.swift:65-70` `let runID = UUID()`，`:183-204` 构造 `WorkflowRunRecord(id: runID, … traceID: traceID)` 并 `WorkflowStore.shared.recordRun`；`WorkflowStore.swift:883-900` `recordRun` 若 `traceID == nil` 设为 `run.id`，裁剪/落盘；`Workflow.swift:243-255` `WorkflowRunRecord { id, workflowID, workflowName, startedAt, durationMs, ok, results, screenshotPath, trigger, traceID? }`；`AutomationServer.swift:539` `GET /workflow/runs?id?/name?&limit?` 已可查运行历史。
- **无决策日志存储/UI/桥（MISSING）**：`grep /trigger.*decision` 0；`TaskTriggerCenter`/`WebhookTriggerServer` 无 `[Entry]` 存储；无 `triggers/decisions` 端点；`AgentTasksView` 无触发日志入口。

### 5.3 设计契约

- **Core（Foundation-only）** `Features/Agent/TriggerDecisionLogCore.swift`（进 `tests/run.sh`）：
  - `struct Entry: Codable, Equatable, Sendable { let id: UUID; let at: Date; let surface: String; let targetID: UUID; let targetName: String; let source: String; let outcome: String; let reasonCode: String?; let detail: String?; let runID: UUID? }`；常量 `maxEntries = 200`、`targetNameMax = 120`、`detailMax = 160`、`reasonCodeMax = 64`；枚举常量字符串（surface `task|workflow`；source `folder|feed|deeplink|webhook|schedule|manual|unknown`；outcome `fired|queued|accepted|throttled|filtered|conditions-unmet|signature-invalid|signature-missing|timestamp-invalid|replay-detected|credentials-unavailable|disabled|busy|invalid|ignored`）。
  - `static func sanitizedName(_:)`（trim、collapse 换行、截断 120）；`static func safeDetail(_ raw: String?) -> String?`：只允许字母数字/空格/`._-:()[]#/` 与中文（过滤控制字符/换行/大段符号/疑似含 `=`/`:`? 更简单：只保留白名单短语与数字计数；调用方只传生成好的固定文本，Core 仍做长度/控制字过滤，拒绝含 `\n\r\t`、截断 160、去连续空白）；`append(_ entry: Entry, to entries: inout [Entry], max: Int = maxEntries)`（insert at 0；超 cap 丢弃尾部；同 id 不重复）；`filtered(entries:surface:targetID:limit:)`；`summary(entries:)`（按 outcome/source 计数）。
  - 固定 reasonCode 建议：`throttled`、`disabled`、`filtered`、`conditions-unmet`、`signature-missing`、`invalid-signature`、`timestamp-stale`、`replay-detected`、`credentials-unavailable`、`busy`、`not-found`、`payload-too-large`、`decode-failed`、`queued`、`fired`、`accepted`、`deeplink-unmatched`、`path-unreadable`。
- **Store** `Features/Agent/TriggerDecisionLogStore.swift`（`@MainActor final class TriggerDecisionLogStore: ObservableObject`）：`static let shared`；`@Published private(set) var entries: [Entry] = []`；`@Published private(set) var loadWarning: String?`；init 读 `DiskStore.load([Entry].self, key: "agent-trigger-decisions") ?? []`（解码失败 nil → 空 + `loadWarning = "trigger-decision-log-unreadable"`）；`func record(surface:targetID:targetName:source:outcome:reasonCode:detail:runID:)` 构造 Entry、清洗、`TriggerDecisionLogCore.append`、`DiskStore.save(entries, key:)`；`func clear(taskID: UUID? = nil, workflowID: UUID? = nil)` 过滤/清空并保存；`func entries(surface:targetID:limit:)`；不写日志正文。
- **贯穿**：
  - `AgentScheduler.triggerEvent(taskID:reason:context:) -> UUID?`（改返回；内部 `let runID = UUID()`; `deliver(task: task, runID: runID, promptOverride:…, catchUp:false, scheduledFor: Date())`；返回 runID；现有调用方丢弃返回值兼容，`@discardableResult`）；`deliver` 保持既有 run 记录创建/保存。
  - `TaskTriggerCenter.fire(...)`: 当任务不存在/禁用 → 记录 `outcome:"disabled"`/`reasonCode:"disabled"`（仅 task 存在时；无 task 直接 return false 不记）；节流失败 → 记录 `outcome:"throttled"`/`reasonCode:"throttled"`；成功 → `let runID = AgentScheduler.triggerEvent(...)`，记录 `outcome:"fired"`/`reasonCode:"fired"`/`runID`，返回 true。注意保持函数返回 Bool 与调用方行为不变。`scheduleFolderFire` 路径 `fire` 会记录 disabled/throttled/fired；文件夹不可读（`startMonitor` open<0）记录 `surface:"task"`, `source:"folder"`, `outcome:"ignored"`, `reasonCode:"path-unreadable"`；feed 全过滤在 `scheduleFeed` 记录 `outcome:"filtered"`, `reasonCode:"filtered"`, `detail:"dropped \(n)"`（不写项文本）；deeplink 未命中在 `handleDeeplink` 记录 `ignored`/`deeplink-unmatched`（仅当请求名非空；找不到 task 时 targetID 未知 → 不记目标级？无 target 可省略；仅在存在同名 disabled 任务时记 disabled）。
  - `WebhookTriggerServer.handleTask`: 对各分支记录（task 已解析后）：disabled → `disabled`；签名失败/重放/时间戳失败 → `signature-invalid`/`replay-detected`/`timestamp-invalid`；条件未命中 → `conditions-unmet`；节流/未触发 → `throttled`；`fire` 成功 → `fired` + runID（`TaskTriggerCenter.fire` 内部已记录 fired？避免双记：由 `fire` 统一记 fired/throttled/disabled，`handleTask` 只记 fire 之前的鉴权/条件/重放/disabled? disabled 在 handleTask 最前，fire 不会再记；throttled fire 记；fired fire 记；handleTask 只在 401/重放/条件/404 等前置分支记，避免重复。计划写清"唯一记 fired/throttled/disabled 在 TaskTriggerCenter.fire；handleTask 只记进入 fire 前的拒绝/条件/重放/签名/disabled 分支，disabled 分支由 handleTask 记一次"）。200 fired 响应增 `"runId": runID`? `fire` 返回 Bool 不返 runID；为了从 `handleTask` 拿 runID：将 `fire` 增加可选 out 或新方法 `fireWithDecision(...) -> (fired: Bool, runID: UUID?)`，原 `fire` 包装保持 Bool 给其他调用方；`handleTask` 用新方法拿 runID 放响应/日志（不双记）。简单契约：新增 `@discardableResult func fireWithDecision(...) -> (fired: Bool, runID: UUID?)`，`fire` 调它返回 `.fired`；决策记录在 `fireWithDecision` 内一次；`handleTask` 200 fired 响应 `{ok:true, fired:true, runId:<uuid>}`（无 runID 则省略），429/200 conditions-unmet 结构不变。
  - `WebhookTriggerServer.handleWorkflow`: 各拒绝分支记录 `surface:"workflow"`, `targetID: workflow.id`, `targetName: workflow.name`, `source:"webhook"`, outcome/reason（`signature-invalid`/`replay-detected`/`credentials-unavailable`/`disabled`/`invalid`（preflight/payload）/`busy`（429））；接受 202 前 `let runID = UUID()`，记录 `outcome:"accepted"`, `reasonCode:"accepted"`, `runID`；响应 `{ok:true, accepted:true, workflowID, runId}`；Task 调 `WorkflowScheduledRunner.run(workflow, trigger:"webhook", inputs: values, runID: runID)`；`WorkflowScheduledRunner.run` 增 `runID: UUID? = nil` 透传 `WorkflowPlayer.run(..., runID: runID)`；`WorkflowPlayer.run` 增 `runID explicitRunID: UUID? = nil`，`let runID = explicitRunID ?? UUID()`；记录 `WorkflowRunRecord.id` 即 202 `runId`（`traceID` 仍由 `recordRun` 按既有逻辑为 id）；并发计数/429 不消费重放/不占并发保持现状。
  - `TaskTriggerCenter.summary`（`/agent/tasks/triggers`）可加 `lastDecisionAt`/`recentDecisionCount`（additive，可选）；`AgentTasksView` 行显示 `lastSkipReason` 保持。
- **UI**：`AgentTasksView` 触发器区（`lastSkipReason` 附近/任务详情）新增 `Trigger Log…` 按钮（AX `tasks.triggerLog.open`），弹出 `TriggerDecisionLogSheet`：标题 "Trigger Decisions"、说明 "Local, redacted, newest first · up to 200"; `@ObservedObject var log = TriggerDecisionLogStore.shared`；列表行：时间（相对/绝对 format）、targetName、surface/source 标签、outcome 徽标（绿色 fired/accepted、橙色 throttled/conditions-unmet、红色签名/重放/busy、灰色 ignored/disabled）、reasonCode、detail、runID 短 UUID（可复制/若 surface workflow 点按无跳转也可）；顶部筛选 `All/Tasks/Workflows` + `Refresh` + `Clear…`（确认弹窗）；空态 "No trigger decisions yet"；加载警告显示；AX `tasks.triggerLog.list/clear/row`；关闭按钮。快照 `triggerdecisions`（固定 entries 多 outcome）。
- **Bridge**：`GET /agent/tasks/triggers/decisions?taskID=&workflowID=&surface=&limit=` → `{ok:true, entries:[{id,at(ISO),surface,targetID,targetName,source,outcome,reasonCode?,detail?,runID?}], count, total, loadWarning?}`（新→旧；limit 默认 50 cap 200；不返回 body/token/签名/条件值）；`POST /agent/tasks/triggers/decisions/clear {confirm:true, taskID?, workflowID?}` → `{ok:true, removed:Int, remaining:Int}`（缺 confirm 返回 `confirm-required`）；`ep` 文档 + BRIDGE。
- **错误码**：`invalid-input`、`confirm-required`、`not-found`、`clear-failed`。

### 5.4 状态机、真值表与错误码

| 触发场景 | 日志 outcome/reason | 响应/行为 |
|---|---|---|
| 任务 folder 触发成功（节流通过） | `fired`/`fired` + runID | AgentScheduler run 记录生成；`fire` true |
| folder 节流拦截 | `throttled`/`throttled` | 无投递；`fire` false |
| 任务禁用/不存在 | 禁用存在 → `disabled`/`disabled`；不存在不记 | 无投递；false |
| folder 路径不可读 | `ignored`/`path-unreadable` | 无 monitor；无 crash |
| feed 条目全被过滤 | `filtered`/`filtered` detail `dropped N` | 不投递不占节流 |
| deeplink 无匹配（同名任务存在但禁用） | `disabled`/`disabled` | false；找不到同名任务不记 |
| task webhook 验签失败/重放/时间错 | `signature-invalid`/`replay-detected`/`timestamp-invalid` | 401，不占并发/不消费重放 |
| task webhook 条件未命中 | `conditions-unmet`（detail 失败字段名/数量? 固定 `conditions-unmet`，不存 body 值） | 200 `{fired:false}` 不变 |
| task webhook 接受触发 | `fired`/`fired` + runID | 200 `{ok:true, fired:true, runId}` |
| task webhook 节流 | `throttled` | 429 不变 |
| workflow webhook 接受 | `accepted`/`accepted` + runID | 202 `{ok,accepted,workflowID,runId}`；run 历史 id == runId |
| workflow webhook 验签/重放/凭据不可用/preflight/payload/disabled | 对应 outcome/reason | 401/503/422/400 等结构不变 |
| workflow webhook 并发忙 | `busy`/`busy` | 429 不变（不消费重放/不占并发） |
| 日志损坏/截断 | `loadWarning`，entries 空/有效部分 | 不阻塞启动/触发 |
| 清除 | 按范围删除并保存 | 返回 removed/remaining；无 confirm 拒绝 |
| 日志超过 200 | 保留最新 200 | 旧条目丢弃 |

- 错误码：`invalid-input`、`confirm-required`、`not-found`、`clear-failed`。

### 5.5 UI 线框（文字）

```
Agent Tasks ▸ Trigger Log…（Sheet）
┌─ Trigger Decisions ────────────────────────────────────────────────┐
│ Local · redacted · newest first · 12 / 200      [All] [Tasks] [Workflows] │
│ 12:30:05  deploy hook   task  webhook  ● fired  fired       run 3F2A…  │
│ 12:29:40  daily feed    task  feed     ● filtered filtered  dropped 3        │
│ 12:28:11  publish flow  wf    webhook  ● accepted accepted  run 8C1B…  │
│ …                                                                  │
│                                             [Refresh] [Clear…] [Done] │
└────────────────────────────────────────────────────────────────────┘
```

### 5.6 性能与安全预算

- 每条决策一次 O(1) 内存插头 + 既有 DiskStore 防抖落盘（200 条小 JSON，≤~60KB）；日志永不存 body/header/signature/token/条件值/查询串/提示词/上下文；targetName 截断 120、detail 白名单 ≤160、reasonCode 固定码；清理只删日志，不影响任务/工作流/运行历史/其他配置。
- `AgentScheduler.triggerEvent` 返回 runID 不改变投递/重试/预算/污点逻辑；`WorkflowPlayer` 显式 runID 仅替换内部 `UUID()` 生成，默认参数保持所有旧调用行为；202 响应多一个字段（客户端可忽略）；webhook 并发/重放/429 语义完全保持（仅在已有分支记录日志）。
- 无新同步域/工具名；决策日志不进备份/业务包/导出；桥只读返回脱敏字段；`recordHistory`/日志不输出正文。

### 5.7 实现拆解与验收矩阵

- 文件：新增 `Features/Agent/TriggerDecisionLogCore.swift`、`TriggerDecisionLogStore.swift`、`TriggerDecisionLogSheet.swift`、`TriggerDecisionFixtureView.swift`；修改 `TaskTriggerCenter.swift`、`AgentScheduler.swift`（triggerEvent 返回 runID / deliver 显式 runID）、`WebhookTriggerServer.swift`、`WorkflowScheduledRunner.swift`、`WorkflowPlayer.swift`、`AgentTasksView.swift`、`App/AutomationServer.swift`（ep/route/snapshot token）、`AutomationServer+V0946Fixtures.swift`；`docs/BRIDGE.md`；`tests/v0946_trigger_decision_log_harness.swift`、`tests/trigger-decision-log-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`；本地化/AX。
- **Harness（目标 ≥20）**：`append` cap 200/去重/顺序；`safeDetail` 过滤控制字符/换行/超长/疑似敏感（含 `=`、`Authorization`、`token`、`signature` 示例被截断或拒？定义行为：仅长度/控制字符清理 + 调用方固定短语，harness 断言长度/无换行/固定短语通过）；`filtered` surface/targetID/limit；`summary` 计数；`Entry` Codable roundtrip（旧字段缺失安全？Entry 新结构非持久兼容旧无文件）；`triggerEvent` runID?（Core 不依赖 AgentScheduler；逻辑测试由 E2E）; reason/outcome 常量表。
- **定向 E2E `trigger-decision-log`（目标 ≥20）**：封闭实例：创建 folder 任务（临时目录）+ webhook 任务（带条件/签名）通过现有桥 `/agent/tasks/create`、`/agent/tasks/webhook/signing`；触发 folder 文件改变/等待/手动桥触发（如现有 `task-triggers` 用法）→ `/agent/tasks/triggers/decisions` 出现 fired + runID，且 `/agent/tasks/runs`?（侧重 run history 存在该 runID：现有 `/agent/tasks/runs` 或 `/agent/runs`? 用现有任务运行历史端点确证 runId 对应；若桥只 `/agent/tasks/triggers` 无 runs 端点，则用 decision 中 runID 与任务运行历史桥/日志断言；计划要求 runID 可在任务运行历史查询 API/存储里定位——先查现有端点名实现时确定）；连续触发触发节流 → `throttled` 条；创建 workflow（webhook enabled）通过现有桥 `/workflows`/`workflow` 路由（确认现有 create 端点）；POST hook 带合法签名 → 202 含 `runId`（uuid），`GET /workflow/runs?id=workflowID` 中对应记录 `id == runId`；错误签名/重放/条件未命中等分别 401/200 并产生对应日志条目；日志响应不含哨兵 body/token/签名（测试在 body 放 sentinel 断言不出现在 decisions 响应/日志文件）；`clear` 无 confirm 拒绝、confirm 后清空范围并落盘；重启实例?（封闭实例重启由现有 E2E 框架？可只断言 DiskStore 文件存在/重新读取? 计划写"若套件支持重启实例则复读，否则通过清空后重新加载 store 验证持久化"）; `/panel/snapshot name=triggerdecisions` PNG；清理任务/工作流/临时目录/日志范围。
- 回归：`task-triggers`、`webhook-trigger`、`workflow-webhook`、`task-run-history`、`task-conditions`、`workflow-failure`；静态门 + 本地化。
- **第 0 天 Go/No-Go**：验证 `WorkflowPlayer.run` 增可选 runID 后既有 `workflow-webhook`/`task-triggers` 测试通过；本地起 task/workflow webhook 真触发一次并断言 202 runId 对应 run 记录 id；`TriggerDecisionLogStore` 落盘/重载；若改 `WorkflowPlayer` 签名破坏多处调用面或 webhook 测试结构不允许加字段（是否严格断言 202 键集合？Day-0 查现有测试）→ 调整响应（最少加 `runId` 需既有测试兼容）或整项顺延。

### 5.8 风险与回退

- **敏感信息**：日志只存固定 reasonCode + 安全 detail + 名称/id/runID；调用点不传 body/header/token/签名/条件值；bridge 不返回原请求；harness/E2E sentinel 覆盖。targetName 是用户任务/工作流名称（可含敏感？用户自己命名；仍截断 120，不写 prompt）。
- **现有 webhook 语义**：仅加日志与 202/200 响应 `runId` 字段；验签/重放/并发/429/条件/响应码全保持；`TaskTriggerCenter.fire` 返回 Bool 保持给其他调用方；DiskStore 防抖失败不阻塞触发（日志尽力而为，`loadWarning` 损坏回退）。
- **性能**：日志 O(1) 插头 + 既有防抖；无高频轮询（仅触发时写；UI Sheet 打开时读取已发布数组）。
- **回退**：决策日志独立文件/Store/UI/桥；runID 贯穿为小改动（WorkflowPlayer 可选参数）；每项独立 commit 可整体或分开 revert；不触同步/备份。

---

## 6. ⑥ ImagePro I-17：`.desimage` 帧序列/逐帧延时往返（M）

### 6.1 用户场景

用户把一组动画帧导入 ImagePro，编辑帧顺序（move/delete/duplicate）、给个别帧设延时，保存为 `.desimage` 工程（或依赖崩溃草稿），关闭再打开：今天 `frameSequence`/`frameDelays` 只活在内存，重开后帧序列清空，“Edit Frame Sequence…”被禁用，逐帧动画只能重新导入/重排。用户需要工程保存/重开、压缩副本、结构化草稿都保留帧顺序与逐帧延时；旧工程（无帧字段）正常打开且不强制变帧序列；损坏帧数据不阻塞打开。

### 6.2 现状依据（2026-12-21 `main` `d42bac84` 复核）

- **帧状态仅内存（EXISTS）**：`Features/ImagePro/ImageEditorDocument.swift:75-79` `@Published private(set) var frameSequence: [UUID]? = nil` / `frameDelays: [Double]? = nil` / `suggestedFrameAnimationDuration`；`:1267-1293` `frameSequenceFrames()` 与 `commitFrameSequence(title:ids:delays:)`（校验 maxFrames/延时范围，写 frameSequence/frameDelays）；`:300-325` `importAnimatedFrames` 初始化帧序列/延时；`:126-150` 快照 struct 含帧字段供 undo，`:500-506` undo 恢复；`:763-765` `restoreProject` 末尾**固定** `frameSequence = nil; frameDelays = nil; suggestedFrameAnimationDuration = nil`；`:773-790` `restoreProjectForDraft` 复用同路径。
- **工程/草稿 manifest 不含帧（MISSING）**：`Features/ImagePro/ImageEditorProject.swift:14-45` `ImageEditorProjectManifest` 字段（version/canvas/crop/workingSpace/bitDepth/activeLayer/layers/groups）无 frame 字段；`:107-140` 自定义 `init(from:)` 用 `AnyCodingKey` + `decodeIfPresent`（缺失安全），编码合成会省略 nil；`ImageEditorSession.swift:839-879` `currentProjectManifest()` 仅从 document.layers 构 LayerRecord/groups，无 frame；`:823-836` `saveProjectPackage` 使用该 manifest；`:760-800` `openProjectPackage` 解码 manifest → `document.restoreProject`；`:1144` 结构化草稿 manifest 同函数（`ImageEditorDraftCore` 的草稿 envelope 只带 manifest+bitmaps/masks，无单独帧字段）；`ImageProjectCompactCore`/`ImageProjectPackageService` 按 manifest 透传。
- **UI 启用条件（EXISTS）**：`Features/ImagePro/ImageEditorView.swift:530-556` `Edit Frame Sequence…` `.disabled(session.document.frameSequence == nil)` 与 `ImageFrameSequenceSheet`；`Features/ImagePro/ImageEditorCommands.swift:1336-1405` `/image/edit` 的 `frames` 命令 `op list|move|delete|duplicate|delay|reset` 已返回 `frames/count/hasSequence/frameDelays`；`:2664` 状态含 `frameSequenceCount`；`FrameSequenceEditCore` 校验上限/延时范围。

### 6.3 设计契约

- **Model** `ImageEditorProjectManifest`：新增 `var frameSequence: [UUID]? = nil`、`var frameDelays: [Double]? = nil`（保持 `currentVersion = 1`；旧文件缺键 nil）；自定义 `init(from:)` 增 `frameSequence = (try? raw.decodeIfPresent([UUID].self, forKey: AnyCodingKey("frameSequence"))) ?? nil`、`frameDelays` 同理；合成 `encode(to:)` 对 Optional 使用 `encodeIfPresent`（若实测合成编码行为需显式 `encodeIfPresent` 则手写编码只在非 nil 时写；**验证旧项目/无帧项目字节不新增键**）；`ImageEditorProjectManifest` 的 `Equatable` 包含新字段。
- **Core（Foundation-only）** `Features/ImagePro/ImageFrameRoundtripCore.swift`（进 `tests/run.sh`）：
  - `struct Sanitized { frameSequence: [UUID]?; frameDelays: [Double]?; warning: Warning? }`，`enum Warning: String { droppedFrames = "frames-invalid"; invalidDelays = "frame-delays-invalid" }`。
  - `static func sanitize(frameSequence: [UUID]?, frameDelays: [Double]?, layerIDs: Set<UUID>, maxFrames: Int = FrameSequenceEditCore.maxFrames, minDelay: Double = FrameSequenceEditCore.minDelay, maxDelay: Double = FrameSequenceEditCore.maxDelay) -> Sanitized`：若 sequence == nil → 返回 nil/nil（若 frameDelays 非 nil 但无 sequence → 两者 nil + `.invalidDelays`? 定义 warning `.invalidDelays` 或直接丢弃无 warning；计划：无 sequence 时 delays 丢弃并 warning `.invalidDelays`）；sequence 空/数量 > maxFrames/有重复/含不存在 layerID → sequence=nil, delays=nil, warning `.droppedFrames`；sequence 有效：若 delays == nil → 保留 sequence, delays=nil；若 delays.count != sequence.count 或含非有限或 < minDelay 或 > maxDelay → 保留 sequence, delays=nil, warning `.invalidDelays`；否则保留两者。`static func snapshot(sequence:delays:) -> (sequence:[UUID]?, delays:[Double]?)`（写 manifest 前的可选规范化，nil 不写）。
  - `static func manifestFieldsEqual(_:)`? 测试辅助无需生产；保持 `sanitize` 唯一规则。
- **Document** `ImageEditorDocument.restoreProject(...)`：恢复 layers/bitmaps/masks/groups 后调用 `ImageFrameRoundtripCore.sanitize` 用 `manifest.frameSequence/frameDelays` 与 `Set(layers.map(\.id))`；设置 `frameSequence = san.frameSequence; frameDelays = san.frameDelays; suggestedFrameAnimationDuration = san.frameSequence == nil ? nil : FrameSequenceEditCore.uniformDelay ?? ...`（保持现有导入动画时 `suggestedFrameAnimationDuration` 的来源；若 manifest 未保存该 suggested 值，则按首个 delay 或 `FrameAnimationCore.defaultDuration` 取合理默认——定义：保留既有规则 `frameDelays?.first` 或 `FrameSequenceEditCore.defaultDelay`，不新增 manifest 字段；建议 `suggestedFrameAnimationDuration = nil` 也可，但动画导出默认时长依赖它？`FrameAnimationSheet` 用 `sourceDelays: document.frameDelays` 优先；设置 `suggestedFrameAnimationDuration = san.frameDelays?.first.map(clamped)` 若存在，否则 nil 保持旧 sheet 默认，不扩持久字段。计划写：suggested 不持久化，恢复时按 delays 首值（钳制）或既有默认推导，不改导出逻辑）。`restoreProjectForDraft` 复用；`openProjectPackage` 后若 `sanitize.warning != nil` 在 flash 提示（本地化："Frame sequence ignored (invalid data)" / "Frame delays reset (invalid data)"），并记录 `lastFrameWarning` 供桥 state；其他正常打开。`currentProjectManifest()` 写 `frameSequence: document.frameSequence`、`frameDelays: document.frameDelays`（nil 省略）；`saveProjectPackage`/压缩/历史保存自然携带；草稿（`ImageEditorDraftCore` envelope manifest 同函数）保存/恢复携带。
- **Undo/草稿/兼容**：帧编辑操作已经 `pushHistory` 并更新 document；保存工程/草稿后重开恢复；旧像素草稿（无 manifest）无帧字段→ nil，不伪造；`ImageEditorDocument.reset`/`replaceImage` 清帧（既有 :764-765 语义保留在 reset 等路径；仅 `restoreProject` 改为从 manifest 恢复，不影响 `reset`/新图换图）。
- **Bridge**：`/image/edit` `action:"state"`（`ImageEditorCommands` state payload）已有 `frameSequenceCount`；补 `frameDelays: [Double]?`（仅非 nil 时? 为稳定总是给 `frameDelays` 数组或 null）与 `frameWarning: String?`（最近一次加载帧降级警告；新文档/保存后清 nil）；`frames` 命令保持不变（`list` 返回 `frames/count/hasSequence/frameDelays`），用于重开回读；不新增 HTTP 路由/工具名。
- **UI**：`ImageFrameSequenceSheet` 与 `ImageEditorView` 的 `Edit Frame Sequence…` 启用条件保持（恢复后自然可用）；加载有帧工程后不再禁用；若有 `frameWarning` 显示短通知（现有 `flashDraftNotice`/`flash` 模式，本地化）；快照无需新增 UI 布局（可选复用现有；计划不新增 snapshot，验证走桥+现有 sheet/命令）。

### 6.4 状态机、真值表与错误码

| 场景 | 保存/恢复结果 |
|---|---|
| 普通图像（无帧）保存/重开 | manifest 无 frame 键；恢复 nil；`Edit Frame Sequence` 仍禁用；旧行为不变 |
| 导入动画帧 → 调序/删帧/改延时 → 保存 `.desimage` → 重开 | manifest 含 sequence+delays；恢复相同顺序/帧延时；`frames op list` 一致；动画导出按原延时 |
| 统一延时（frameDelays=nil）保存/重开 | sequence 保留；delays nil（默认时长）；`frameDelays` UI Reset Timing 仍禁用 |
| 结构化崩溃草稿恢复 | manifest 含帧字段 → 帧顺序/延时恢复；保存/放弃清草稿后不残留 |
| 旧 `.desimage`（无 frame 键） | 解码 nil；layer/crop 等照常；无帧 |
| manifest sequence 空/超 max/重复/含不存在层 id | 丢弃 sequence+delays，`frames-invalid` 提示；工程/layers 正常打开 |
| manifest delays 数量不符/NaN/Inf/超 min-max | 保留 sequence，delays=nil，`frame-delays-invalid` 提示；帧默认时长 |
| manifest 有 delays 无 sequence | delays 丢弃提示，sequence nil |
| 压缩副本/历史保存/工程包复制 | manifest 原样保留帧字段（读回校验一致） |
| `frames` 编辑操作 | 原有校验/undo 不变；保存后走 manifest |

- 错误/提示码：`frames-invalid`、`frame-delays-invalid`（加载非阻塞 warning，不是失败）；`frames` 命令既有错误码（`no-sequence/too-many-frames/invalid-delay/...`）不变。

### 6.5 UI 线框（文字）

```
ImagePro 重开 .desimage（含帧序列）：
  Export ▾  …  Edit Frame Sequence…  (可用)
  ┌─ Edit Frame Sequence ───────────────────────────────┐
  │ Frame 1 (0.12s)  Frame 2 (0.08s)  Frame 3 (0.12s)   │
  │ [Reset Timing] [Preview] [Done]                      │
  └──────────────────────────────────────────────────────┘
（若帧数据损坏：打开项目成功 + 顶部短提示 "Frame sequence ignored (invalid data)"）
```

### 6.6 性能与安全预算

- manifest 只增加两个可选小数组（帧 id ≤120、delay ≤120，JSON ≤ ~6KB），读写沿用现有包/草稿/压缩流程；不复制位图/不改 PNG；主 actor 开销可忽略；大工程保存/打开路径不变。
- `sanitize` 在 restoreProject 内 O(layers + frames)；不阻塞打开；损坏数据只降级不抛异常；不修改源图片/工程其他字段；不写日志正文（只有 warning code）。
- 与 `.desimage` 旧版本前向兼容：新增 Optional 字段不影响旧 reader（旧版本忽略未知键）；不增同步域/工具名。

### 6.7 实现拆解与验收矩阵

- 文件：新增 `Features/ImagePro/ImageFrameRoundtripCore.swift`；修改 `ImageEditorProject.swift`（字段/解码/编码确认）、`ImageEditorDocument.swift`（restoreProject 帧恢复 + suggested）、`ImageEditorSession.swift`（currentProjectManifest 写帧 + openProject/草稿恢复 warning）、`ImageEditorCommands.swift`（state 增 delays/warning）；`docs/MODULE-IMAGEPRO.md`；`tests/v0946_image_frame_roundtrip_harness.swift`、`tests/image-frame-roundtrip-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`；本地化。
- **Harness（目标 ≥20）**：sanitize 真值表所有行（含边界 maxFrames/minDelay/maxDelay、空、重复、缺失 id、NaN/Inf、delays 数量错）；manifest 无帧编码不含键、有帧精确 roundtrip、错误类型键容错（非数组 → nil 不崩）；旧 fixture JSON 无帧解码 nil；`frameSequenceFrames` 恢复后顺序/名字/延时一致（需以 Foundation-only 结构测试；Document 部分由 E2E 覆盖）。
- **定向 E2E `image-frame-roundtrip`（目标 ≥18）**：用本地多帧 PNG/GIF 夹具经桥 `/image/edit` 打开/导入动画帧 → `frames op list` 初始 → `move`/`delete`/`duplicate`/`delay` 改帧序与延时 → `save` 为 `.desimage` → 关闭/新开会话 `load` 同工程（或重启? 封闭实例内新 session）→ `frames op list` 与保存前逐项一致（id/顺序/delays）；`state.frameSequenceCount` 正确；保存后压缩副本（现有 `/image/project/compact`? 查 endpoint/命令；用现有 image-project-compact E2E 路径或直接复制 manifest 验证）保留帧并可读；结构化崩溃草稿：编辑帧后不保存等草稿落盘（现有 draft 测试手法）→ 新会话恢复草稿 → 帧序列/延时保留；旧 `.desimage`（手写无帧字段/用旧 fixture）打开成功、`hasSequence:false`；手写坏帧 manifest（不存在层 id / 数量错 / delay NaN）→ 打开成功、`frames list` 空/无 delay、state `frameWarning` 非空、图层/渲染正常；无帧普通图片重开仍无帧；清理临时工程/草稿/输出；回归。
- 回归：`image-frame-edit`、`image-animated-import`、`image-animation`、`image-layered-draft`、`image-project-save`、`image-project-history`、`image-project-compact`、`imagepro`；静态门 + 本地化。
- **第 0 天 Go/No-Go**：最小 manifest JSON 编码验证（无帧不写键/有帧 roundtrip）+ `restoreProject` 恢复帧后 `frameSequenceFrames()` 与写入一致；`openProjectPackage`/草稿恢复路径可触发 warning 且不阻塞图层恢复；若 manifest 合成编码会把 nil Optional 写成 null/或旧文件不再可解码 → 手写 encode 只写非 nil 并回归 `image-project-save`；不行则整项顺延。

### 6.8 风险与回退

- **字节兼容**：确认合成 Encodable 对 `nil` Optional 是否省略键；如果不确定，显式实现 `encode(to:)` 仅非 nil 写（保持旧项目/旧 fixture 字节/测试断言）。manifest 版本保持 1（读宽容，旧版忽略新键）。
- **状态一致性**：`restoreProject` 不再无条件清空帧，需确认 `reset`/`replaceImage`/`adopt` 等“换图/新建”路径仍正确清帧（它们不经过 restoreProject 或需显式清）；`restoreProjectForDraft` 同样恢复；保存/草稿/压缩/历史均经 manifest 不丢。
- **坏数据**：仅丢弃帧字段 + warning，不抛错不阻塞图层；测试覆盖。
- **回退**：独立 Core/字段；每项独立 commit 可 revert；不触碰 `.desimage` 版本号/包布局。

---

## 7. ⑦ 办公能力 O-21：CSV/TSV 保存保留原始方言（S–M）

### 7.1 用户场景

用户打开一个从业务系统导出的 CSV/TSV（分号分隔、UTF-8 BOM、CRLF 换行，或 GB18030 中文编码），在 Desire 表格查看器里改了几个单元格并保存：今天读入时能正确识别分隔符/GB18030，但保存时固定写逗号（`.csv`）/制表符（`.tsv`）、UTF-8 无 BOM、LF 换行，导致原系统再导入失败/中文在 Excel 里乱码/行尾变化。用户希望保存时沿用源文件的分隔符、编码、BOM 与换行风格；若新输入含目标编码无法表示的字符，明确提示并拒绝保存，不破坏源文件。

### 7.2 现状依据（2026-12-21 `main` `d42bac84` 复核）

- **读取已有嗅探/回退（EXISTS）**：`Features/Agent/SpreadsheetReader.swift:47-61` `readCSV`：utf8 失败回退 GB18030（`0x8000_0632`），`sniffDelimiter(text)` 嗅探 `, ; \t`，`parseDelimited` 解析，`capped` 截断，`Sheet` 仅返回 rows/rowNumbers 等（`:15-40` 无方言/编码字段）；`:263-279` `sniffDelimiter` 只看首行非引号内候选计数，默认 `,`；xlsx 路径不使用。
- **保存固定格式（MISSING 保留）**：`Features/Browsing/SpreadsheetViewerView.swift:277-365` `save()`：非 xlsx 分支（:350-355）`case "tsv": SpreadsheetBuffer.tsvText(rows: buffer.rows).write(to: fileURL, atomically: true, encoding: .utf8)`；`default: csvText(...).write(... encoding:.utf8)`；`:327-348` 先备份 `.csv.bak`（copy 原文件）再写；`SpreadsheetBuffer.swift:83-131` `delimitedLine/delimitedLine(quote RFC4180)`、`text(rows:delimiter:)` 以 `\n` join + 末尾 `\n`；无 BOM/编码/换行参数；`:217-270` 加载路径记录 `originalBuffers/sheetFormulas/...` 但不记录方言；`:175-190` 新文档/切换重置。
- **现有自动桥路径（EXISTS）**：`AutomationServer.swift:1156` `POST /spreadsheet/panes/action` 真实 viewer 支持 `sort/filter/edit/save`，实现 `:18136+`；`/spreadsheet` 只读解析接口（:1154）保持独立；`SpreadsheetBuffer.csvText/tsvText/text` 还被 Agent 工具/批量导出等复用（默认行为必须保持）。
- **数据量/安全**：`SpreadsheetLimitsCore.savePolicy` 超限阻止保存（:286-296）保持；CSV `.bak` 复制在写前；损坏/失败错误消息现有。

### 7.3 设计契约

- **Core（Foundation-only）** `Features/Agent/SpreadsheetTextDialectCore.swift`（进 `tests/run.sh`）：
  - `enum Encoding: String { utf8, gb18030 }`；`enum Newline: String { lf, crlf, cr }`；`struct SpreadsheetTextDialect: Equatable { var encoding: Encoding; var delimiter: Character; var hasUTF8BOM: Bool; var newline: Newline; var trailingNewline: Bool }`；`static func defaultDialect(forExtension ext: String) -> SpreadsheetTextDialect`（`tsv` → `\t`；其余 `,`；utf8、无 BOM、lf、trailingNewline true——与现有默认输出一致）。
  - `static func detect(from data: Data) -> (dialect: SpreadsheetTextDialect, text: String)?`：检测 UTF-8 BOM (`EF BB BF`)：有则 BOM=true、剩余按 UTF-8 解码（失败返回 nil 或回退？若 BOM 存在但非法 UTF8 → 返回 nil，保持读取失败行为）；无 BOM：尝试严格 UTF-8；失败用 GB18030 (`String.Encoding(rawValue: 0x8000_0632)`)；编码失败 nil。分隔符：复用首行引号外 `, ; \t` 计数最大者（复用逻辑移入 Core 供 Reader 调用，或 Core 调相同实现：`SpreadsheetReader.sniffDelimiter` 委托 Core `sniffDelimiter(_:)` 保持测试行为）；换行：扫描文本行统计 `\r\n`/`\n`/`\r`（引号外优先，简单扫描引号状态；多数者；混合 fallback crlf > lf > cr）；`trailingNewline` = 文本以 `\n` 或 `\r` 结尾；空文本/单行无换行默认 lf、trailingNewline 按实际（空文本 false? 默认 true for new? 以检测为准）。返回原始 `text`（不改变行解析）。
  - `static func encode(rows: [[String]], dialect: SpreadsheetTextDialect) -> Data?`：用与 `SpreadsheetBuffer.delimitedLine` 相同规则转义（可把该函数提升到 Core 或调用同一实现；避免两份转义差异——计划将 `delimitedLine` 规则实现于 Core，`SpreadsheetBuffer.delimitedLine` 委托它保持 harness 原断言）；行间用 `\r\n`/`\n`/`\r`；按 `trailingNewline` 决定末尾是否追加换行（空 rows → 空字符串/Data 或 `\n`? 定义 rows.isEmpty → 空 Data（无内容），trailing 不适用；单行按规则）；编码：utf8 → UTF-8（若 hasUTF8BOM 前加 BOM 字节）；gb18030 → 用 GB18030 编码整串，失败返回 nil（不可表示）；**不生成 UTF-16 等**（读取原本不支持）。
  - `static func summaryKey(_ dialect: SpreadsheetTextDialect) -> String`（`"\(delimiterLabel)|\(encoding.rawValue)|\(bom ? "bom" : "nobom")|\(newline.rawValue)"`）与 `delimiterLabel`（comma/semicolon/tab）。纯逻辑。
- **Reader**：`SpreadsheetReader.Sheet` 增 `var textDialect: SpreadsheetTextDialect? = nil`（默认 nil，保持所有现有 memberwise 调用；`readCSV` 使用 Core.detect 得 dialect 并填 `Sheet.textDialect`；行解析/GB18030/上限/rowNumbers 行为不变（若 Core.detect 与旧解码选择有差异，如 BOM 先去 BOM 再解析? 现有 `parseDelimited` 首行若含 U+FEFF 会带入首格；采用 Core.detect 的 text 是否去 BOM：**保持现有文本内容语义**——解码 UTF-8 带 BOM 的 String 实际含 `\u{FEFF}`；为不改现有单元格值，Core.detect 返回的 text 与当前 `String(data:encoding:.utf8)` 相同（包含 BOM 字符）？Swift UTF8 decode 不自动去 BOM（通常保留）。计划明确：detect 返回 text 与旧路径相等，分隔符/换行检测跳过开头 BOM 字符；保存写数据时若 hasUTF8BOM 加回字节前缀；这样旧行为/现有测试不变）。
- **Viewer**：`SpreadsheetViewerView` 增 `@State private var activeTextDialect: SpreadsheetTextDialect?`（在 `load` 完成时 `activeTextDialect = sheet.textDialect`；xlsx/非 CSV-TSV 置 nil；文件切换/重新加载更新；`reset`/新建清 nil）；`save()`：
  - 在创建 `.bak` **之前**为新 CSV/TSV 生成数据：`let dialect = activeTextDialect ?? SpreadsheetTextDialectCore.defaultDialect(forExtension: ext)`；`guard let data = SpreadsheetTextDialectCore.encode(rows: buffer.rows, dialect: dialect) else { flash(localized "Some cells cannot be saved in the source encoding (...); file not saved"); return }`（不建 `.bak`/不写；文案不含单元格值；`encoding-unsupported` 桥/状态可由现有邀请？仅 flash + 可选状态字段 `lastSaveError`? 现有 flash 只有 UI；E2E 如何断言拒绝？通过返回? `save` 是 UI 方法，桥 `/spreadsheet/panes/action` save 返回可能带 flash? 查实现返回字段，可让 `SpreadsheetViewerView` 暴露 `lastSaveError` 或 panes action 返回 `{ok:false, code:"encoding-unsupported"}`? 需检查 `spreadsheetPanesAction` 实现是否返回 view state/flash；计划定义在 Viewer 增 `@State private var lastSaveCode: String?` 并把 flash/error 在可诊断状态（`/spreadsheet/panes` 已有? 不一定）。为 E2E 可验证：在 `POST /spreadsheet/panes/action` 的 save 响应中返回 `saved: Bool` / `code`（现有 automation-only 诊断接口允许增字段），或断文件字节不变 + `.bak` 不存在即可证明零写；同时 flash 文案人工可见。计划写：桥 action save 返回 `{ok:true, saved:true, dialect:summaryKey}` 或 `{ok:false, code:"encoding-unsupported"}`；若现有响应结构无这些字段则在 `AutomationServer` panes action 包装只增键，不改 UI 语义。）
  - 成功 → 再按既有流程：非 xlsx 复制 `.bak`（若文件存在；copy 前 remove 旧 `.bak` 保持现有），`try data.write(to: fileURL, options: .atomic)`（Data 写原子替换，避免 String 编码路径），`hasUnsavedChanges=false`，`dirtySheets.removeAll()`，`originalBuffers=sheetBuffers`，flash 本地化 `Saved (<delimiter>, <encoding>, <newline>; backup: .<ext>.bak)`（不写原内容）；保持 `activeTextDialect = dialect`（即使源方言 GB18030 成功也继续 GB18030）。
  - xlsx 分支完全不变；超限阻止保存（:286-296）在编码前保持；读缓存/切换 sheet 不影响 activeTextDialect（CSV/TSV 单表）。
  - `exportXLSX` 不变（xlsx 总是 UTF-8 值导出）；`Agent`/批量工具默认序列化保持 `SpreadsheetBuffer.csvText/tsvText/text` 行为。
- **桥/诊断**：`/spreadsheet` 只读接口保持原字段不变（可增 `dialect: {delimiter,encoding,bom,newline}` additive? 只读接口可选；计划：为可发现性/测试可增 `textDialect` 字段仅 CSV/TSV）；`/spreadsheet/panes/action` save 路径结果可增 `dialect`/`saved`/`code`（不破坏现有字段）。
- **错误码**：`encoding-unsupported`（保存拒绝）、`write-failed`（既有）；UI 提示 `Some cells cannot be saved in the source encoding; file not saved`（三语）。

### 7.4 状态机、真值表与错误码

| 源文件 | 读取 dialect | 编辑 | 保存结果 |
|---|---|---|---|
| `,` + UTF-8 LF 无 BOM | comma/utf8/nobom/lf/trailing=true | 普通编辑 | 与原格式一致；`.bak` 原始字节；flash 方言 |
| `;` + UTF-8 CRLF 无 BOM | semicolon/utf8/nobom/crlf | 编辑 | 写分号+CRLF；原字节不变；读回仍解析为同表 |
| `,` + UTF-8 BOM + CRLF | comma/utf8/bom/crlf | 编辑 | 写回 BOM+CRLF；首格无 BOM 污染 |
| `,` + GB18030 + LF | comma/gb18030/nobom/lf | 编辑中文可编码字符 | GB18030 写回；字节可被 GB18030 解码验证 |
| TSV `.tsv` tab + LF | tab/utf8/… | 编辑 | 制表符；不写 CSV |
| GB18030 源 + 输入 emoji/不在字符集内容 | comma/gb18030/… | 编辑 | `SpreadsheetTextDialectCore.encode` nil → 拒绝保存、flash、**不建 `.bak`、源字节不变** |
| 源文件无编辑直接保存 | 检测 dialect | — | 按方言重序列化（不承诺逐字节同原引号风格；格式/编码/换行保留） |
| xlsx 保存 | nil | 编辑 | 既有 xlsx 补丁逻辑不变 |
| 旧/无 dialect 状态（异常） | defaultForExtension | — | 与旧行为一致（逗号/制表符 UTF-8 LF 末尾换行） |

- 错误码：`encoding-unsupported`（桥/诊断保存）；其它读取/写入错误沿用现有 `Save failed: …`。

### 7.5 UI 线框（文字）

```
表格查看器底部状态：
  保存成功：Saved (semicolon, UTF-8 BOM, CRLF; backup: .csv.bak)
  编码不支持：Some cells cannot be saved in the source encoding (GB18030); file not saved
（工具栏保存按钮/⌘S 不变；原文件在拒绝时未改且无新 .bak）
```

### 7.6 性能与安全预算

- 读取一次额外扫描文本首行+换行计数 O(n)（文本已解码到内存；n ≤ viewer 上限行/列，行数据本来 O(n)）；保存一次编码 O(rows × cols)，与现有字符串 join 同量级；主线程/后台：现有 `load` 在后台队列读并回主线程；`save` 在主线程但既有行为，数据量受 viewer 上限保护；不新增后台并发。
- 不改 xlsx/批处理/Agent 默认；不写日志内容/单元格值；错误提示只含行列号；保留 `.bak` 逻辑与原子写；超限阻止保存仍在；源文件只读直到显式保存。
- 方言检测不引入第三方库；GB18030 用系统 Foundation encoding 常量（与读取相同）。

### 7.7 实现拆解与验收矩阵

- 文件：新增 `Features/Agent/SpreadsheetTextDialectCore.swift`；修改 `SpreadsheetReader.swift`（Sheet.textDialect、readCSV 用 Core、sniffDelimiter 委托/共享）、`SpreadsheetBuffer.swift`（delimitedLine 委托 Core 规则保持 API 不变）、`SpreadsheetViewerView.swift`（activeTextDialect + save 用 encode/write Data + flash 方言/错误）、`AutomationServer.swift`（/spreadsheet 可选 dialect + panes action save 结果 additive；无新路由）；`docs/OFFICE-SUPPORT.md`（CSV/TSV 方言保留说明）；`tests/v0946_spreadsheet_dialect_harness.swift`、`tests/spreadsheet-dialect-preserve-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`；本地化。
- **Harness（目标 ≥20）**：detect：五种编码/BOM/分隔符/换行/trailing 真值（含带引号内换行/分隔符、首行注释? 按现有 sniff 规则一致）、空文本/单行无换行、非法数据 nil；encode：引号转义（逗号/引号/换行/分号/tab）、三种换行、trailing 开关、UTF-8 BOM 字节序列、GB18030 中文往返与不可表示字符返回 nil、rows 空；summaryKey；`SpreadsheetBuffer.delimitedLine/csvText/tsvText` 旧行为不变（默认 LF/末尾换行，逐字符）。
- **定向 E2E `spreadsheet-dialect-preserve`（目标 ≥16）**：用临时文件 + 封闭实例现有 `/spreadsheet/panes/action`（真实 viewer）：
  - 分号+CRLF+无 BOM CSV：open → edit 一格 → save → 文件中分隔符仍 `;`、行尾 `\r\n`、UTF-8 无 BOM、值更新、`.csv.bak` 含原始字节；
  - UTF-8 BOM+CRLF：保存后前 3 字节 `EF BB BF`、首格无 BOM 重复、CRLF；
  - GB18030 中文 CSV（写入 GB18030 字节）：open/edit 中文/保存后文件可按 GB18030 解码且值正确、非 UTF-8 回退；
  - GB18030 + 编辑 emoji（不可编码）：save 被拒（响应/flash code `encoding-unsupported`）、文件 SHA/字节不变、**无 `.bak` 创建**（或旧 bak 未被替换）；删除 emoji 再保存成功；
  - `.tsv` tab+LF 保持 tab/LF；纯 LF 保持 LF；读取 `GET /spreadsheet` 返回 `textDialect` 与文件一致；
  - xlsx 保存回归（不在此 E2E 细测，交回归）；清理临时目录。
- 回归：`spreadsheet-writeback`（xlsx 写回/读上限/编辑/保存）、`spreadsheet-format`、`office-batch-retry`；静态门 + 本地化。
- **第 0 天 Go/No-Go**：确认 Foundation GB18030 编码可用（中文 string → Data → decode 相同）；验证当前 `SpreadsheetReader.readCSV` 对 BOM 的行为与 Core.detect 文本一致（首格是否含 FEFF；确保保存后首格不重复 BOM）；验证 `POST /spreadsheet/panes/action` save 返回值可增键且真实 viewer 保存走 `SpreadsheetViewerView.save`；若 GB18030 编码在 Darwin Foundation 失败/或现有测试依赖固定逗号/UTF-8（需评估更新断言是否合理）→ 调整或整项顺延，不半交只读取不保存。

### 7.8 风险与回退

- **兼容**：默认 `SpreadsheetBuffer` 输出不变；无方言状态回退默认；`Sheet` 新字段默认 nil 不影响其他构造/工具；`/spreadsheet` 只增可选字段；xlsx 完全不改。
- **数据保持边界**：不承诺未编辑时逐字节相同（引号策略/空行可能规范化），只保证分隔符/编码/BOM/换行/trailing 与内容语义；文档明示。GB18030 不可编码拒绝保存避免静默改 UTF-8 或丢字符。
- **BOM/首格**：detect 与 parse 必须协调（BOM 字符不进入首格值或保存时不重复）；Day-0 验证并由 E2E 断言。
- **回退**：独立 Core/状态；每项独立 commit；失败拒绝路径零写（`.bak` 不变）；不影响 xlsx/批量。

---

## 8. ⑧ 运营 P-19：Runbook 自定义步骤/备注/手动完成记录（M）

### 8.1 用户场景

运营同学为发布战役生成了 Runbook 模板，但实际流程有额外步骤（例如“让设计确认封面图”“社群预热”），需要在某些步骤记录备注（“等待法务回复”“改用周四发布”），临时跳过/补做后希望留下手动完成时间；今天 Runbook 只能按固定模板生成、勾选完成，无法增删改步骤、无法写备注、也无法通过自动化桥批量维护。用户希望：在 Runbook Sheet 内新增自定义步骤、编辑任意步骤的标题/相对日期/类型/平台/能力/备注、调整顺序、删除（确认）、勾选手动完成并记录时间；发布步骤仍由已发帖状态自动满足；改动持久化并进入既有业务台账包/日历/冲突预检；桥可读写。

### 8.2 现状依据（2026-12-21 `main` `d42bac84` 复核）

- **模型字段已备（EXISTS）**：`Features/Promotion/PromotionRunbook.swift:8-87` `PromotionRunbookStep`：`id/offsetDays/title/kind(.prepare/.publish/.followUp/.metrics/.review)/platform/capability?/isDone/doneAt/note`，手写容错 `init(from:)`（全部容错）；`:89-192` `PromotionRunbook.steps(template:version:platforms:start:calendar:)` 只按模板生成固定步骤、`date/isSatisfied/isComplete/progress` 纯函数。
- **Store 只有整表覆盖与勾选（PARTIAL）**：`Features/Promotion/PromotionStore.swift:694-702` `setRunbook(_:steps:)` 整表替换；`:704-717` `markRunbookStep(_:stepID:done:)` 仅改 isDone/doneAt/updatedAt（未校验步骤归属/范围，无新增/编辑/删除/移动/备注方法）；持久化 `persistCampaigns()`（既有 `.bak`/DiskStore 路径沿用）。
- **UI 只有生成/勾选（MISSING 编辑）**：`Features/Promotion/PromotionRunbookSheet.swift:6-240` 头部生成模板/开始日期/预览/重新生成；已有步骤列表 `existingSteps`（进度/行 checkbox/auto 徽标/标题/平台/日期/capability，**不显示 note、无编辑/新增/删除/移动**）；`PromotionView.swift:98` 打开 sheet；`PromotionCalendarSection.swift:265-268` 日历条目勾选调用同 store。
- **已有字段被周边消费（EXISTS，必须保持兼容）**：`Features/Promotion/PromotionBusinessPackCore.swift:365-368` `runbookStepKeys = ["id","offsetDays","title","kind","platform","capability","isDone","doneAt","note"]`（P-17 包已允许/校验这些字段，导出/导入可往返）；`PromotionCalendar.swift:96-120` 从 `campaign.runbook` 生成日历 entries（按 `offsetDays` + `isComplete`/`isSatisfied`）；`PromotionCalendarConflictsCore` 对 publish 无排期草稿等冲突检查；无 `/promotion/runbook*` 桥端点（grep 0）；`PromotionRunbookSheet` 仅 UI。
- **持久化/同步边界**：`PromotionCampaign` 已含 `runbook: [PromotionRunbookStep]?` 并随既有 promotion 数据（Campaigns 持久化/同步模型）保存；本项**不新增字段/不新增同步域**，只是让已有字段可编辑。

### 8.3 设计契约

- **Core（Foundation-only）** `Features/Promotion/PromotionRunbookEditCore.swift`（进 `tests/run.sh`）：
  - 常量 `maxSteps = 40`、`titleMax = 120`、`noteMax = 2000`、`platformMax = 40`、`capabilityMax = 32`、`offsetDaysRange = -30...365`；`enum Failure: String { invalidInput, invalidTitle, invalidOffset, invalidKind, invalidPlatform, invalidCapability, invalidNote, tooManySteps, duplicateStep, stepNotFound, cannotMove }`（映射桥 `code`）。
  - `struct Patch { var title: String? = nil; var offsetDays: Int? = nil; var kind: PromotionRunbookStep.Kind? = nil; var platform: String? = nil; var capability: String? = nil; var note: String? = nil }`（nil = 不改；`platform/capability/note` 传空串 = 清空，规范为 `""`/nil；capability 非空需 `^[A-Za-z][A-Za-z0-9_-]{0,31}$`；platform trim 后不含控制字符/换行 ≤40；title trim 后 1...120；note 去首尾空白、去除 `\r`、允许换行但 ≤2000；offsetDays 显式范围拒绝不钳制）。
  - 纯函数：`normalizeDraft(title:offsetDays:kind:platform:capability:note:) -> Result<Normalized, Failure>`；`addStep(to steps:, draft:, now:, newID: UUID = UUID()) -> Result<[PromotionRunbookStep], Failure>`（`isDone=false, doneAt=nil`，追加末尾；id 重复拒绝）；`updateStep(in steps:, id:, patch:) -> Result<[PromotionRunbookStep], Failure>`（保留 id/isDone/doneAt，只改 patch 字段，应用后重验；步骤不存在 `stepNotFound`）；`removeStep(in steps:, id:) -> Result<[PromotionRunbookStep], Failure>`；`moveStep(in steps:, id:, direction: .up/.down) -> Result<[PromotionRunbookStep], Failure>`（越界 `cannotMove`；等长重排）；`markStep(in steps:, id:, done:, now:) -> Result<[PromotionRunbookStep], Failure>`（done=true 原 doneAt nil → now；done=false → doneAt=nil；其余保留）；`progress(steps:, campaignID:, posts:) -> (done: Int, total: Int)` 委托 `PromotionRunbook.progress`；`validateExisting` 仅用于读取校验？不做自动修改旧数据。
- **Store** `PromotionStore`（保持 main actor）：
  - 新增 `@discardableResult func addRunbookStep(_ campaignID: UUID, title: String, offsetDays: Int = 0, kind: PromotionRunbookStep.Kind = .prepare, platform: String = "", capability: String? = nil, note: String = "", now: Date = Date()) -> Result<PromotionRunbookStep, PromotionRunbookEditCore.Failure>`；`updateRunbookStep(_ campaignID: UUID, stepID: UUID, patch: PromotionRunbookEditCore.Patch, now: Date = Date()) -> Result<PromotionRunbookStep, ...>`；`removeRunbookStep(_ campaignID: UUID, stepID: UUID, now: Date = Date()) -> Result<PromotionCampaign, ...>`；`moveRunbookStep(_ campaignID: UUID, stepID: UUID, direction: PromotionRunbookEditCore.MoveDirection, now: Date = Date()) -> Result<PromotionCampaign, ...>`；`markRunbookStepChecked(_ campaignID: UUID, stepID: UUID, done: Bool, now: Date = Date()) -> Result<PromotionRunbookStep, ...>`；既有 `markRunbookStep(_:stepID:done:) -> PromotionCampaign?` 保留签名，内部用 `markRunbookStepChecked`（失败返回 nil，不再接受未知 stepID 静默成功——若现有实现已要求 stepID 存在则一致）；`setRunbook` 保持（模板替换/清除）。每个成功方法：定位 campaign（失败 `invalidInput`）、修改 `campaigns[idx].runbook`、`campaigns[idx].updatedAt = now`、调一次 `persistCampaigns()`；失败零修改零落盘。
  - 并发/回滚：main actor 顺序执行；`persistCampaigns` 既有 DiskStore/同步语义；不触碰帖状态/发布记录/其他字段。
- **UI** `PromotionRunbookSheet`（保持现有空态模板生成器 + 已有步骤布局）：
  - 头部已有步骤时增 `Add Step…` 按钮（AX `ops.runbook.add`）；`existingSteps` 列表中每行：checkbox（auto 满足的 publish 步骤禁用并显示 auto）、kind 图标、标题、平台、日期（`PromotionRunbook.date` 基于 campaign.startsAt）、capability、**note 行**（非空时显示 `note` 单行截断 + hover 全文 + 可点击打开编辑）；行尾按钮/菜单：`Edit…`（铅笔）、`Move Up`、`Move Down`、`Delete…`（红色，确认弹窗说明“仅移除步骤，不影响已发帖/指标”）；AX `ops.runbook.step.edit/delete/moveUp/moveDown/note`。
  - `RunbookStepEditorSheet`（新增，或内嵌 modal，宽 ~520）：标题 `Add Step`/`Edit Step`；字段 Title TextField（≤120 计数）、Kind Picker（5 种本地化 label）、Offset Days TextField/Stepper（-30...365，旁显示相对日期，参考 campaign.startsAt）、Platform（Picker：campaign.platforms 各项 + `Cross-channel` 空 + 可选 `Custom…` 文本输入；实际编辑按文本可空实现即可；简单：TextField + campaign.platforms 快捷 chip）、Capability 可选 TextField（空=none）、Note TextEditor（≤2000 计数）；Save 校验失败内联显示本地化错误映射（`invalid-title` 等）；Cancel 不写；AX `ops.runbook.step.title/kind/offsetDays/platform/capability/note/save/cancel`。
  - 模板生成流程/警告保持（Regenerate 覆盖当前步骤并清 checkmarks 提示）；已有步骤如需改开始日期仍走原 `Generate Runbook` 流程（不在本项改）。进度显示用 Store 后自动刷新（`@ObservedObject store` 已发布 campaigns? 确认 PromotionRunbookSheet 用 `liveCampaign` 计算；`store.campaigns` 变更会驱动）。
  - 三语键 + 本地化覆盖；注意 `%lld` 格式参数顺序。
- **Bridge**（`App/AutomationServer+PromotionRunbook.swift` + `AutomationServer.swift` ep/route）：
  - `GET /promotion/runbook?campaignID=<uuid>` → `{ok:true, campaignID, updatedAt, steps:[{id,offsetDays,title,kind,platform,capability,isDone,doneAt,note,autoSatisfied,complete,dueAt}], progress:{done,total}}`（`autoSatisfied=PromotionRunbook.isSatisfied`, `complete=isComplete`, `dueAt` = campaign.startsAt 存在时 `PromotionRunbook.date` ISO8601；不含密钥）；不存在 campaign `not-found`。
  - `POST /promotion/runbook/step/add` params `campaignID:uuid, title:string, offsetDays?:int (default 0), kind?:string, platform?:string, capability?:string, note?:string` → `{ok:true, step:{...}, progress:{...}}`。
  - `POST /promotion/runbook/step/update` params `campaignID:uuid, stepID:uuid, title?:string, offsetDays?:int, kind?:string, platform?:string, capability?:string, note?:string`（仅传提供的字段；空串清除 platform/capability/note）→ `{ok:true, step, progress}`。
  - `POST /promotion/runbook/step/remove` params `campaignID, stepID` → `{ok:true, removedStepID, steps, progress}`。
  - `POST /promotion/runbook/step/move` params `campaignID, stepID, direction:"up"|"down"` → `{ok:true, steps, progress}`。
  - `POST /promotion/runbook/step/mark` params `campaignID, stepID, done:bool` → `{ok:true, step, progress}`。
  - 错误 `{ok:false, code:<core code>, error:"Error: <code>"}`（`invalid-input/invalid-title/invalid-offset/invalid-kind/invalid-platform/invalid-capability/invalid-note/too-many-steps/duplicate-step/step-not-found/cannot-move/not-found`）；所有写操作一次持久化；不触发发布/回复/通知/同步域变更。
- **Fixture/快照**：`PromotionRunbookEditFixtureView`（固定 campaign + 3 步含 note/auto + 编辑状态预览）→ `promotionrunbookedit`。

### 8.4 状态机、真值表与错误码

| 操作/输入 | 前置 | 结果 |
|---|---|---|
| add 有效 | campaign 存在、steps <40、字段合法 | 新 step（新 id，isDone false，doneAt nil）追加末尾；updatedAt 更新；一次保存 |
| add 第 41 步 | 已有 40 | `too-many-steps`；零改 |
| add/update title 空/全空白/>120 | 任意 | `invalid-title`；零改 |
| offsetDays < -30 或 >365/非整数 | 任意 | `invalid-offset`；零改 |
| kind 非法字符串 | 任意 | `invalid-kind`；零改 |
| platform 含控制字符或 >40 | 任意 | `invalid-platform`；零改 |
| capability 含非法字符/非 token | 任意 | `invalid-capability`；零改 |
| note >2000（去首尾空白后） | 任意 | `invalid-note`；零改 |
| update 设置 platform/capability/note 为空串 | step 存在 | 清为空/ nil；保留 id/isDone/doneAt；重验其他字段 |
| remove 存在 | step 存在 | 移除并保序；一次保存；不影响 posts |
| move 在边界（首上移/末下移） | step 存在 | `cannot-move`；零改 |
| move 合法 | 步骤 ≥2 | 交换相邻；保序其余；一次保存 |
| mark done=true | step 存在 | isDone=true；doneAt 若 nil 设 now；若已 true 保持原 doneAt；updatedAt 更新 |
| mark done=false | step 存在 | isDone=false；doneAt=nil |
| publish 步骤已发帖 | 任意 | autoSatisfied=true；checkbox 禁用；UI 显示 auto；手动 isDone 不改自动判定 |
| publish 步骤平台清空/改非已发平台 | — | autoSatisfied=false，可手动勾选 |
| 模板 Regenerate | 已有步骤 | 原行为：替换全部（清 checkmark），显示警告 |
| 读取旧 campaign runbook 缺 note/doneAt | 解码容错 | 正常读取；编辑时按现有默认（nil/""）处理；不批量改写 |
| P-17 pack 导出/导入含编辑后步骤 | — | 现有白名单允许 id/offsetDays/title/kind/platform/capability/isDone/doneAt/note，往返一致 |
| 日历/冲突预检 | — | 新增/移动/改 offset 的步骤自然出现在日历条目；publish 无排期冲突仍按现有规则 |

- 错误码：`invalid-input/invalid-title/invalid-offset/invalid-kind/invalid-platform/invalid-capability/invalid-note/too-many-steps/duplicate-step/step-not-found/cannot-move/not-found`。

### 8.5 UI 线框（文字）

```
┌─ Launch Runbook · <campaign> ──────────────────────────────┐
│ 3 of 6 done                          [Add Step…] [Regenerate…] │
│ ┌─────────────────────────────────────────────────────────┐ │
│ │ [x] ☑ Publish on X            平台 X  12-21 10:00       │ │
│ │      备注：等待法务确认（点击编辑）                      │ │
│ │      [Edit] [↑] [↓] [Delete…]                          │ │
│ ├─────────────────────────────────────────────────────────┤ │
│ │ [ ] ☐ 让设计确认封面图（自定义）  跨渠道 12-20          │ │
│ │      note: 改动后同步给设计  [Edit] [↑] [↓] [Delete…]    │ │
│ └─────────────────────────────────────────────────────────┘ │
│ [Close]                                                     │
└─────────────────────────────────────────────────────────────┘
```

### 8.6 性能与安全预算

- 步骤 ≤40，编辑/校验 O(steps) 微小；每次改动一次 `persistCampaigns()`（沿用既有防抖/备份路径）；不新增文件/索引/通知；无网络/模型调用。
- 校验防注入/控制字符；note 纯文本界面显示（SwiftUI Text，不解析 HTML/不执行）；桥错误不回显 note/标题原文；不触碰密钥/账号会话/发布记录；不自动发布/通知。
- 不改 `PromotionRunbookStep` schema/`PromotionCampaign` 字段；旧同步/业务包/日历/冲突兼容。

### 8.7 实现拆解与验收矩阵

- 文件：新增 `Features/Promotion/PromotionRunbookEditCore.swift`、`Features/Promotion/PromotionRunbookStepEditorSheet.swift`（若从原 Sheet 拆分）、`PromotionRunbookEditFixtureView.swift`、`App/AutomationServer+PromotionRunbook.swift`；修改 `PromotionStore.swift`（步骤方法）、`PromotionRunbookSheet.swift`（列表/按钮/备注/编辑/删除/移动/确认）、`App/AutomationServer.swift`（ep/route/snapshot token）、`AutomationServer+V0946Fixtures.swift`；`docs/BRIDGE.md`、`docs/OPERATIONS-SYSTEM-PLAN.md`/相关运营文档按需追加；`tests/v0946_promotion_runbook_edit_harness.swift`、`tests/promotion-runbook-edit-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`；本地化/AX。
- **Harness（目标 ≥20）**：normalize/validate 全失败码边界；add 上限/追加新 id；update 只改提供字段/清空语义/保留 isDone/doneAt；remove 保序/不存在；move up/down/边界/单步；mark done/undone/doneAt 幂等；progress 与自动 publish 满足一致；旧 step 缺 note 容错；P-17 step keys 与模型字段一致（不新增字段）。
- **定向 E2E `promotion-runbook-edit`（目标 ≥18）**：封闭实例通过现有桥创建 campaign（`/promotion/campaign/generate` 或现有夹具）、平台 [X,V2EX]；`POST /promotion/runbook/step/add` 自定义步骤（offset 2、kind followUp、platform ""、note）→ `GET /promotion/runbook` 返回步骤与 `dueAt`；`update` 改标题/offset/note/capability → 回读正确；`mark done=true` → isDone/doneAt 非空；`mark false` → doneAt null；`move up/down` 改顺序，边界返回 `cannot-move`；非法 title/offset/note/kind/capability 返回对应 code 且台账不变；删除步骤回读少一条且已发帖/其它 campaign 字段不变；创建帖并标记发布 → publish 步骤 `autoSatisfied=true`；`/panel/snapshot name=promotionrunbookedit` PNG；业务包回归：`/promotion/business/export` 后再导入（或导出校验含 note）与 P-17 pack 白名单一致；日历冲突：新增 publish 步骤无草稿→冲突报告含 `runbook-publish-unscheduled`（通过 `/promotion/calendar/conflicts` 断言）；清理创建的 campaign/帖/文件。
- 回归：`promotion-calendar-conflicts`、`promotion-business-pack`、`promotion-post-revisions`、`promotion-cadence`（campaign 持久化/日历入口）；静态门 + 本地化。
- **第 0 天 Go/No-Go**：最小 harness 通过；现有桥创建 campaign + runbook 读写端点实现路径可行；确认 P-17 业务包 regex/keys 接受 `note/doneAt`（已核实 keys 列表）；若 `persistCampaigns` 失败无法回滚内存/同步冲突或现有 `markRunbookStep` 测试依赖未知 stepID 静默返回 campaign → 保持兼容包装并更新断言；不可行则整项顺延。

### 8.8 风险与回退

- **兼容**：不加字段/不改模板生成/自动满足逻辑；旧 campaign 解码容错；P-17 包与日历/冲突沿既有字段；`markRunbookStep` 旧签名保留；`setRunbook` 清空/替换语义不变。
- **持久化**：每次方法只一次 `persistCampaigns` 并更新 updatedAt；失败路径零改；表单校验在 UI/Core/Store 三层同一 Core（不复制规则）。
- **UI 布局**：Runbook Sheet 固定 580×620 可能行变多/备注占高：列表用 ScrollView（已有），编辑器独立 sheet/popover；窄窗可用；AX 稳定。
- **回退**：独立 Core/Store 方法/UI 编辑组件/桥；每项独立 commit；不改模型与同步。

---

## 9. 先行已落地项（2026-12-21，`main` 已有，未发版）

> 这两组是 v0.9.45 发版后直接提交/合入 `main`（HEAD `d42bac84`）的先行专项，**不在本版八项配额内、不重复实现**；v0.9.46 发版时随版本一起交付。它们各自有独立专项文档与验证记录，规划不替其补写/改写历史。

### 9.1 VideoPro 专业化首批 + 第二批（`f90ac1b9`、`18a49bd2`、`ea86a29d`；文档 `9ebc6b36`）

- 工作区重排（固定顶栏/素材侧栏/节目监视器/检查器/独立时间线，可拖动分栏、隐藏素材/检查器、时间线独立纵向滚动）；独立 `VideoPlaybackClock`（30Hz 只驱动播放头/时码/必要视图，文档/素材/片段树不订阅）；最新目标 seek 队列（16ms 合并、一个执行中+一个最新待处理、切换 item 取消+代次拒绝旧回调）；连续调色/抠像/标题预览 100ms 合并，松手最终值保留一步 undo；`VideoExportAttempt`/预览票据/导出仍原片；`TimelineViewportCore` 256px 桶可见范围与预加载边界、固定 160pt 轨头、标尺只绘窗口范围、保留主选中/正在手势片段；`ea86a29d` 预览合成提交改用当前播放目标，避免构建期间新跳转被旧位置覆盖。
- 验证记录（专项文档）：Debug 构建通过（非 clean/Release）；定向 `video-workspace-performance` 23/23、`video-preview-lifecycle` 18/18、纯逻辑 5/5；1000 时钟通知文档通知 0/循环 0.956ms、1000 seek 合并 999→执行 1 次落 5s、100 次调色 1 次构建且最终值/撤销正确（**合成探针，不是 1000 路解码/UI FPS 基准**）；真实工作区离屏快照已核对；未跑 Release/全量套件。
- 剩余专业化主线（不属本版八项）：实时效果预览图/解码帧缓存与代理质量档、双监视器/媒体 bin/检查器完整重排/工作区记忆、纵向轨道虚拟化/锚点缩放/拖动事务、ripple/roll/slip/slide/轨道锁定/范围选择/组/关键帧统一事务、预览导出质量与工程可靠性（见 `VIDEOPRO-PROFESSIONAL-UPGRADE.md` 与 §14.3）。

### 9.2 APIDebug 优化专项（`bbd98c13`；文档 `d42bac84`）

- HTTP UI/桥发送统一为 Store 持有的可取消 Task 与 UUID 代次守卫（旧结果/错误/历史/收尾无权写工作区；桥停止在服务端释放前返回）；SSE 收尾只影响匹配代次流；响应下载到 URLSession 临时文件后仅载入 2MB 预览（仍完成完整下载，**非 2MB 网络/磁盘硬限额**），UTF-8 合法截断不误判二进制、真实坏字节保留 Base64 路径；JSON 美化后台执行/按响应代次缓存/取消传播，正文原生只读 NSTextView/NSScrollView；WebSocket 握手完成后才 Connected、单条接收 2MB 上限；请求/响应原生 VSplitView 可拖动分配高度；三语术语修正。
- 验证记录：核心定向 35/35、定向 `api-debug-reliability` 20/20、既有 `api-debug` 23/23；真实 1440×900 逻辑点工作区离屏快照已核对；本地化 10505 键；Debug/资源构建通过（未跑 clean/Release/全量套件；不宣称高吞吐 SSE 性能或 FPS 基准）。
- 剩余 APIDebug 候补（§14.3）：SSE 字节解析离开主 actor 与事件/行/日志总字节预算/批量发布；多请求标签页与会话生命周期、未保存草稿保护、收藏分组/环境隔离、响应搜索与快捷键；HTTP 分阶段计时/重定向链/证书连接诊断/响应文件另存/大响应临时磁盘预算；WebSocket 关闭码/二进制消息/重连策略与真实负载基准。

---

## 10. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

- **⑪ DPP（本版盘点 1 项，由 ③ F-18 承担，不另立条目）**：范围 = Action 参数契约预检 Core/审批前预检/执行期复用/Studio validate 可选示例参数/`/dpp/action/preflight`/`/protocol/inspect` 参数摘要；**不改** DPP 协议版本、`DesireProtocol`/`ProtocolParam` schema、适配器包格式与存储、适配器选择优先级/合并来源规则（F-17 留候补）、安装/启用/健康逻辑、审批风险分级与站点授权语义。DPP 测试面：新增 `dpp-action-preflight` + 回归 `dpp-studio-preview`、`dpp-studio-execution`、`dpp-studio-trial`、`dpp-studio-repair`、`dpp-forms`、`dpp-recovery`、`dpp-adapter`；静态 `dpp-consistency`（若可用）与 `video-pro-actions` 等不回归。
- **⑫ Website**：本版无站点改版内容；发版日按既有清单由 `release.sh` 对齐版本号/下载链接/SHASUMS/What's New/sitemap/llms.txt/IndexNow，不改 FAQ/页面文案。
- **⑬ desire-tools（Rust 扩展）**：本版无 Rust 改动（不新增提取器/工具/命令，`toolDefs` 保持 **351**，不改 `tests/agent-eval.py` CASES/工具名夹具/`tests/check-capture-actions.py`）；`release.sh` 仍跑 `scripts/check-rust.sh`（fmt/clippy/test）。

---

## 11. 贯穿、跨条目契约与工程约定

### 11.1 可靠性与可发现性

- **可靠性**：八项各配 Foundation-only Core（新文件加入 `tests/run.sh` SOURCES）+ 独立新定向 E2E + 相关回归；新 harness 文件 `tests/v0946_*_harness.swift` 由 `tests/main.swift` 调用；写盘/工程/保存/日志全部沿用“临时/原子写 + 回读/校验 + 失败零改或回滚”；新持久字段一律 Optional + `decodeIfPresent`/`encodeIfPresent`，旧文件缺键安全；损坏本地数据降级并给可读 warning，不阻塞主流程；源文件/工程/会话/活动/媒体/台账只读或按既有保存路径。
- **可发现性**：新桥端点/参数/错误码在 `AutomationServer.swift` `ep(...)` 与 `docs/BRIDGE.md` 同步；新 UI 元素 AX identifier 与三语（en/zh-Hans/zh-Hant）；新增 `tests/targeted.json` 定向登记（8 个新区域：`video-timeline-range`、`reader-find-print`、`conversation-fork-lineage`、`dpp-action-preflight`、`trigger-decision-log`、`image-frame-roundtrip`、`spreadsheet-dialect-preserve`、`promotion-runbook-edit`）；`AutomationServer+V0946Fixtures.swift` 注册 6 个离屏快照夹具（`videotimelinerange`、`readerfindprint`、`conversationforklineage`、`dppactionpreflight`、`triggerdecisions`、`promotionrunbookedit`）并同步 `panelSnapshot` switch/`/panel/snapshot` ep 列表；`WhatsNewCatalog` 新增 `0.9.46` 条目 ≥3 条三语亮点（建议 4 条）；`CHANGELOG.md [Unreleased]` 逐项 `scripts/changelog.py add`；`Localizable.xcstrings` 三语齐全、无死键、无大小写/省略号符号碰撞。
- **隐私/安全**：W-18 日志脱敏白名单、F-18 不回显参数原文/不写审批正文、A-18 导出剥离 forkOrigin、V-18 只读写工程/导出范围、B-17 不碰原页、I-17 只读源图、O-21 拒绝不可编码保存不改写编码、P-19 校验控制字符；所有 E2E 用封闭实例 + loopback/本地临时夹具；不要求前台驻留/授权窗；`reader-find-print` 若需借用前台沿用 `with_foreground()`，借不到 exit 3 跳过且不冒充通过。

### 11.2 共享文件与拆分

| 共享文件 | 涉及条目 | 拆分/顺序约定 |
|---|---|---|
| `App/AutomationServer.swift` | 全部（ep/route/snapshot token）；F-18（`/protocol/inspect` 参数+validate）；W-18（decisions 路由+202）；A-18（conversations 列表字段+fork/lineage）；B-17（`/reader` 扩展+`/reader/find`）；O-21（可选 dialect 字段/panes save 结果） | 每项单独 hunk/commit；新增功能路由尽量放独立 extension 文件：`AutomationServer+ConversationLineage.swift`、`AutomationServer+DPPActionPreflight.swift`、`AutomationServer+TriggerDecisions.swift`、`AutomationServer+PromotionRunbook.swift`；`/reader`/`/image/edit`/`/video/edit` 既有文件内小 hunk 按项提交 |
| `App/AutomationServer+V0946Fixtures.swift` | B-17/A-18/F-18/W-18/V-18/P-19 | 新增文件一次或按项追加，注册开关 + `panelSnapshot` token 列表 |
| `Localizable.xcstrings` | 全部新 UI/错误/快照 | 每项添加各自键 en/zh-Hans/zh-Hant；用逐字节 JSON 往返脚本；避免仅大小写/省略号差异键碰撞（`GenerateStringSymbols` 失败）；新增后跑 `check-localization-coverage.py` / `check-localized-formats.py` |
| `tests/main.swift`、`tests/run.sh` | 八项 Core/harness | 每项添加 SOURCES 行 + `testV0946...()` 调用；按项提交避免冲突 |
| `tests/targeted.json` | 8 新区域 | 每项一个 area 条目（脚本 + 断言名/节）随该条目提交；`check-targeted.py` 校验 |
| `docs/BRIDGE.md`、`MODULE-VIDEOPRO.md`、`MODULE-IMAGEPRO.md`、`OFFICE-SUPPORT.md`、`DPP-PROTOCOL.md`、运营文档 | 相关项 | 各条目实现时同步更新（追加/修订当前事实，不改历史规划结论） |
| `Features/VideoPro/VideoProCommands.swift` + `BrowserToolProvider+Definitions.swift` + `AutomationServer.swift:620` ep | V-18 新增 `range` 动作 | 三处同步 + `actionNames`，`tests/video-pro-actions.py` 必过；不新增 Agent 工具名（仅既有 editVideoPro 描述） |
| `Features/Agent/AgentSessionStore.swift` | A-18（forkConversation 小 hunk）与 F-18（preflight 包装+三调用点） | 分开 commit；先 A-18 后 F-18（或反之）避免同一提交混两项；各自跑相关回归 |
| `Features/Agent/WebhookTriggerServer.swift` / `WorkflowPlayer.swift` / `WorkflowScheduledRunner.swift` | W-18 | 单条目内改动，不影响其他项 |
| `Features/ImagePro/ImageEditorProject.swift` / `Document` / `Session` | I-17 | 单条目；不触及其他 ImagePro 布局 |
| `Features/Browsing/SpreadsheetViewerView.swift` / `SpreadsheetReader.swift` / `SpreadsheetBuffer.swift` | O-21 | 单条目；`SpreadsheetBuffer` 旧 API 行为必须不变（委托 Core 规则保持输出一致） |
| `Features/Promotion/PromotionStore.swift` / `PromotionRunbookSheet.swift` | P-19 | 单条目；保留旧 `markRunbookStep` 签名 |

### 11.3 统一约定

- Swift 5 语言模式、默认 MainActor 隔离；Model 纯 struct/enum Codable；Core Foundation-only（不引 AppKit/SwiftUI/WebKit；可引 Foundation）；Store `@MainActor ObservableObject`；View 纯渲染；不新增 `UserDefaults.standard`（必须 `AppPrefs.defaults`）；不使用 `Color.accentColor`（`.tint`/`appAccent`）；不写 `ForEach(x.indices, id: \.self)`；禁止在 View body 读 Keychain/执行持久化；错误桥统一 `{ok:false, code, error:"Error: <code>"}`（VideoPro/现有命令按既有格式）；`JSONSerialization` 标量带 `.fragmentsAllowed`；新本地化键三语；新 UI 但无新窗口/新沙箱。
- 不新增 Agent 工具名/同步域/Rust 命令；`toolDefs` 351；不改服务端 19 域白名单；不改 `tests/agent-eval.py` CASES 数量（F-18/W-18 通过现有桥/E2E 夹具验证，不新增评估用例除非现有 CASES 需要？本版明确不改 CASES）。
- 兼容：新 Optional 字段 nil 不写键（V-18 Project、A-18 Conversation、I-17 manifest 必须验证旧 fixture 编码/解码不回归）；新桥响应只增键或新端点；旧测试断言若因正确行为（如范围导出、布尔参数、空参数错误、CSV 方言）需要更新，按既有模式更新并记录偏差，不放松核心断言。

---

## 12. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 12.1 五维能力证据（每项验收按此）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| V-18 | Project Optional 字段 / `TimelineRangeCore` 有效性与标记规则 | Store `markIn/Out/set/clear` + export/retry/queue/parity 传 range + 桥 `range`/export | 时间线 In/Out 按钮/叠加、范围 chip、导出时长按范围、重试同范围 | `.dtl`/工程包/草稿保存 range，重开保留；无效忽略 | 非法 range 拒绝/交叉清空提示/失败临时文件清理/parity stale 检测/retry 保持范围 |
| B-17 | `ReaderTargetCore` 目标真值 / `ReaderController.isReady` | Controller 查找/清除/打印操作 + ContentView 查找路由 + BrowsingActions 打印 + CrossTabFindStore | 阅读模式 FindBar 命中正文计数/片段、整词/大小写、⌘P 打印 reader | 无新持久化；阅读状态不跨重启（既有） | 未就绪不触碰隐藏页/不进打印；整词不支持回退；旧回调不覆盖新查询 |
| A-18 | `Conversation.ForkOrigin` Optional / Core 树/环/缺失规则 | forkConversation 写谱系 + 侧栏/历史/聊天头导航 + `/conversations` 元数据 + fork/lineage 桥 | 分支徽标、From 副标题、谱系条父/兄弟导航 | 会话文件保存/重开保留 `forkOrigin`；回档/恢复保留；JSON 导出剥离 | 父删除/回收站/缺父显示不可用；循环坏数据不崩；旧会话/旧 fork 不误判 |
| F-18 | `DPPActionArgumentCore` 规则 / Studio 可选 sample | 执行期复用 Core；审批前 preflight（runTurn/子代理/inspector）；`/dpp/action/preflight`、validate、inspect params | 缺参/类型错直接工具错误不弹审批；Studio 可预检参数契约 | 无新持久化（审批历史新增 blocked 行按既有上限/落盘） | 无协议/未就绪不拦截；非法参数零审批/零执行/零副作用；合法调用原策略不变 |
| W-18 | `TriggerDecisionLogCore` schema/脱敏/cap | TaskTriggerCenter/WebhookTriggerServer 落账 + runID 传入 WorkflowPlayer + 决策 Sheet/桥 | 任务/工作流触发日志 Sheet 与 runId 响应；决策条目可见/可清 | DiskStore 本地日志（≤200）重载/损坏降级；runId 对应工作流/任务运行历史 | 损坏日志置空+warning；清空确认；401/429/条件/验签/重放错误响应不变；日志不存敏感原文 |
| I-17 | manifest Optional frame 字段 / sanitize 规则 | session 保存/打开/草稿/压缩写读 manifest + document 恢复 | 重开后帧序列/逐帧延时恢复、帧编辑器可用；坏数据提示 | `.desimage` 与结构化草稿保存/重开/压缩往返；旧工程无帧兼容 | 缺层/重复/超限/坏延时丢弃并提示，不阻塞图层打开；源图不变 |
| O-21 | `SpreadsheetTextDialectCore` 检测/编码规则 | Reader 填 dialect + Viewer save 用 encode 写 Data/拒绝不可编码 | 保存保持分隔符/编码/BOM/换行；错误提示不写文件 | 保存后文件字节方言保持；`.bak` 保留原字节 | 不可编码拒绝且无 `.bak`/零写；超限阻止；xlsx/默认工具不变 |
| P-19 | `PromotionRunbookEditCore` 校验/上限/字段规则 | Store 步骤 add/update/remove/move/mark 一次持久化 + Sheet 编辑器 + `/promotion/runbook*` 桥 | 新增/编辑/删除/排序/备注/手动完成时间与进度；auto 派生保留 | 写入 campaign.runbook 持久化并进入业务包/日历；重开可见 | 非法输入/越界/超 40/不存在步骤拒绝零改；删除确认；模板替换警告 |

### 12.2 定向 E2E 与回归矩阵（目标数；落地实测回填）

| 条目 | 新定向 E2E（area / 目标） | 直接回归（现有 targeted area） | Harness 目标 |
|---|---|---|---|
| V-18 | `video-timeline-range` ≥22 | `videopro`、`video-export-diagnosis`、`video-parity`、`video-project-pack`、`video-project-save-history`、`video-preview-lifecycle`、`video-workspace-performance` | ≥24 |
| B-17 | `reader-find-print` ≥18 | `reader-target`、`reader-colors`、`reader-typography`、`agent-find` | ≥16 |
| A-18 | `conversation-fork-lineage` ≥18 | `agent-json`、`agent-find`、`agent-variants` | ≥20 |
| F-18 | `dpp-action-preflight` ≥20 | `dpp-studio-preview`、`dpp-studio-execution`、`dpp-studio-trial`、`dpp-studio-repair`、`dpp-forms`、`dpp-recovery`、`dpp-adapter`、`agent-policy-transfer`、`agent-tool-toggle` | ≥22 |
| W-18 | `trigger-decision-log` ≥20 | `task-triggers`、`webhook-trigger`、`workflow-webhook`、`task-run-history`、`task-conditions`、`workflow-failure` | ≥20 |
| I-17 | `image-frame-roundtrip` ≥18 | `image-frame-edit`、`image-animated-import`、`image-animation`、`image-layered-draft`、`image-project-save`、`image-project-history`、`image-project-compact`、`imagepro` | ≥20 |
| O-21 | `spreadsheet-dialect-preserve` ≥16 | `spreadsheet-writeback`、`spreadsheet-format`、`office-batch-retry` | ≥20 |
| P-19 | `promotion-runbook-edit` ≥18 | `promotion-calendar-conflicts`、`promotion-business-pack`、`promotion-post-revisions`、`promotion-cadence` | ≥20 |

- 共 8 个新定向 E2E（目标合计 ≥150；实际数字实施后回填）、8 个新 harness 文件（目标 ≥162 断言）。所有新 E2E 封闭/自动/background；loopback 仅本地页面/媒体/表格/PDF 协议夹具；`try/finally` 清理自己创建的会话/任务/工作流/工程/表格/临时目录；`reader-find-print` 借用前台沿用既有 `with_foreground()`（借不到 exit 3，按环境跳过不冒充通过）；不触 `/Applications/Desire.app`。
- 静态门（每项及收口）：`check-routes.py`、`check-targeted.py`、`check-conventions.py`、`check-localization-coverage.py`、`check-localized-formats.py`、`check-whatsnew.py --require 0.9.46`、`video-pro-actions.py`、`check-capture-actions.py`、`check-instance-targeting.py`、`check-eval-registry.py`、`check-ignored-sources.py`、`tests/run.sh`。
- 发版闸门（按 `VERSION-PLANNING.md` §4.2）：`scripts/release-gates.sh 0.9.46` 默认 Release 增量构建 + smoke；**因 F-18（审批 gate）/A-18（会话模型与列表）/B-17（ContentView/WebView 查找路由）触及共享核心，按规范点名补跑** `scripts/release-gates.sh 0.9.46 --only 190,agentEval`（或分别 `run-190.sh`/`agent-eval.py` 并写入回执）一次；harness/本地化/What's New 由 `release.sh` 自带；perf 不跑（未改启动/恢复/页面生命周期）；Rust 由 `check-rust.sh` 跑；所有结果按实际回填，环境跳过/锁屏/无前台项如实记录。

### 12.3 第 0 天 Go/No-Go（编码前最小验证，失败整项顺延并记录）

| 条目 | 第 0 天检查 | Go 条件 | No-Go 处置 |
|---|---|---|---|
| V-18 | Project 旧/新 JSON roundtrip + 真实 2s 媒体 `exportRaw(range:)` 回读验证时长/轨道 + parity range 采样与 `AudioLoudness.measureMix(range:)` 最小编译/运行 | 导出范围回读/edit 引擎接受 range、Project 旧文件不变、parity 范围可行 | 导出/parity 无法可靠支持 → 整项顺延，不半交 |
| B-17 | BrowserState 共享 controller + ReaderWebView attach/ready；对 reader webview 执行 `findCountJS` 得正文计数且与原页不同；`printOperation(with:)` 返回非 nil（不 run） | 共享 controller 可用、查找目标切换真值成立、打印操作可构造 | 无法共享/无法访问 reader webview → 调整设计（注册表）仍失败则顺延 |
| A-18 | `makeBranch`/lineage harness；封闭实例 `/agent/conversations/import` 造会话 + 新 fork/lineage 桥保存/读取；旧 Conversation JSON 兼容 | fork 落盘可查、旧会话解码 nil、回收站缺父不崩 | 无法在封闭实例造/cleanup 会话或编码破坏旧文件 → 顺延 |
| F-18 | Core 真值 harness；本地 DPP 页 + 脚本化模型/现有测试路径：缺参 pageAction 在 gate 前被 `pageActionPreflightError` 拦截，无 pendingApproval/无 requestApproval/历史 blocked；合法调用仍审批 | 审批前可拿 effectiveProtocol 并拦截无效参数；合法策略不变 | 架构无法在审批前稳定拿协议或破坏审批测试 → 限定条件调整后仍失败 → 顺延 |
| W-18 | `WorkflowPlayer.run` 可选 runID 后现有 webhook/触发测试；真触发 workflow webhook 得 202 runId == `/workflow/runs` record.id；日志落盘/重载 | runId 贯穿与响应兼容、日志可存/可清、现有状态码/限流不变 | 改签名/响应字段破坏现有测试且不可兼容 → 顺延 |
| I-17 | manifest 无帧不写键/有帧 roundtrip；restoreProject 恢复帧后 `frameSequenceFrames()` 一致；旧/坏数据降级不阻塞打开 | 保存/恢复/草稿/压缩链路可保留帧且旧工程兼容 | 编码兼容/恢复路径不可控 → 顺延 |
| O-21 | Foundation GB18030 编码可用并往返；BOM/首格行为与旧 `readCSV` 一致；真实 viewer `save` 走新 encode 且 `/spreadsheet/panes/action` 可断言 | 方言检测/编码/拒绝真值成立、xlsx/默认工具不变 | GB18030 无法编码或现有测试/保存路径不可控 → 顺延 |
| P-19 | Core harness；桥创建 campaign + 步骤增改删移/备注/完成一次持久化；P-17 keys 白名单/日历/冲突兼容 | 编辑/校验/一次保存/自动派生/包往返均成立 | 持久化/自动派生/包兼容不可控 → 顺延 |

---

## 13. 批次、依赖与提交顺序（用户说「按默认开始」后）

1. **批 A（旗舰）**：`V-18` 时间线 In/Out 与范围导出（Core→Store→导出/重试/parity→桥/动作三处同步→UI/快照→E2E/回归）。单独先行，避免与其它项共享文件冲突；Day-0 验证后开工。
2. **批 B（① 浏览器 + ② Agent）**：`B-17` Reader 查打一致 + `A-18` 会话 fork 谱系；独立提交。B-17 依赖 BrowserState/Reader/ContentView；A-18 依赖 Conversation/Codable/侧栏/历史/AgentPanel；两项互不依赖但 A-18 与 F-18 都触 `AgentSessionStore.swift`（不同区域、分开提交、各自跑相关回归）。
3. **批 C（③ 融合 + ④ 自动化）**：`F-18` DPP Action 参数预检 + `W-18` 触发决策日志/runId；独立提交。F-18 依赖 DesireProtocol/AgentSessionStore/DOMTools/Studio；W-18 依赖 TaskTriggerCenter/WebhookTriggerServer/WorkflowPlayer/WorkflowStore。
4. **批 D（⑥ ImagePro + ⑦ 办公）**：`I-17` 帧序列往返 + `O-21` CSV/TSV 方言保留；独立提交。I-17 依赖 manifest/Document/Session；O-21 依赖 Reader/Buffer/Viewer。
5. **批 E（⑧ 运营）**：`P-19` Runbook 编辑；独立提交。
6. **收口**：8 项各自定向/回归 + 静态门 + 本地化（三语/无碰撞）+ 6 快照 + `docs/BRIDGE.md`/模块/办公/DPP/运营文档 + `CHANGELOG.md [Unreleased]` 逐项 `changelog.py add` + `WhatsNewCatalog` 0.9.46 ≥3 条三语 + 本稿 §16 实施记录（后续实施时追加）；每项独立 commit（不混 unrelated）；不推送/不发版直到用户明确说「发」；`release/v0.9.46` 由发版脚本创建，tag 钉在验证过 SHA。

- **依赖关系**：V-18/B-17/A-18/F-18/W-18/I-17/O-21/P-19 八项互不改对方核心/存储格式（除共享 `AutomationServer.swift`/本地化/测试接线，按 hunk 拆）；A-18 与 F-18 都碰 `AgentSessionStore.swift` 但不同方法/行区，先提交 A-18（会话模型/fork）再 F-18（gate 包装）或反之均可，但必须分 commit 且跑完各自回归；V-18 的 `range` 是新 VideoPro 动作名，不影响既有动作名/E2E；F-18 的参数规则在 Core/执行期/审批前唯一来源。
- **容量不足裁剪顺序**：`P-19 → O-21 → B-17 → W-18 → F-18 → I-17 → A-18 → V-18`；V-18 除 Day-0 失败保底；被裁整项顺延并回填候补池，不半交。

---

## 14. 开放问题、风险登记与候补池

### 14.1 开放问题（不阻塞默认开工）

见 §0.4 的 8 组默认；若用户过目时希望调整（如 V-18 是否绑定预览播放/是否显式桥非法报错、B-17 是否做离屏打印 PDF 校验、A-18 是否推断旧 fork、F-18 是否拒绝未知参数和是否先于 deny 规则、W-18 是否记录 404/无效 token、I-17 无效帧是否拒开、O-21 不可编码是否自动另存 UTF-8、P-19 是否仅允许编辑自定义步骤/是否记录配置历史），可在实施前改动而不影响其余条目结构。

### 14.2 风险总表

| 风险 | 影响 | 触发/检测 | 缓解/回退 |
|---|---|---|---|
| V-18 Project 新字段破坏旧工程/包/测试字节 | 兼容/回归 | 旧 `.dtl`/工程包 load、video-project-pack/save-history 测试 | Optional + encodeIfPresent（nil 不写键）；Day-0 旧 JSON roundtrip；不改 version/导出引擎 |
| V-18 显式非法 range 从静默全片改为报错 | 调用方兼容 | 既有 E2E 若传非法 in/out | 明示错误码；检查现有测试无非法依赖；文档更新；必要时保留合法解析语义 |
| V-18 parity 范围/音频采样不一致 | 验收失败 | 范围导出后 parity | `AudioLoudness.measureMix(range:)` + 参考帧 `start+t` + 导出帧 `t`；Day-0 实测；失败整项顺延 |
| B-17 共享 controller 在 ReaderView 重建/字号切换失联 | 查找/打印失效 | 重挂载后 `/reader` ready/find | controller 归 BrowserState，attach/detach/ready 生命周期；revision 丢弃旧回调；E2E 覆盖重挂？至少快照/切字号 verify（可加） |
| B-17 阅读模式误触隐藏原页/懒建 | 生命周期违规 | 意外 WebView 创建/预检断言 | find/printTarget `.none` 不回退；路径先判 isReadingMode 不访问 webView；跨标签跳过未就绪 |
| B-17 打印只能人工目视 | 验收边界 | 自动化无法弹打印面板 | E2E 验证目标解析 + `printOperation` 可构造返回非 nil；人工复核写明，不假装打印对话框已跑 |
| A-18 列表/历史 body 解析父标题 O(n²) 或布局回归 | 性能/UI | 大量会话/行高 | 预建父标题索引一次；行副标题复用现有样式；不改为树；回归 agent-json/列表 |
| A-18 旧坏数据环/父缺失导致崩溃或错误导航 | 稳定性 | 环/缺父 harness+E2E | Core 环/深度保护与 parentMissing 标记；不修改数据；显示不可用/Invalid |
| A-18 会话导出带悬空 forkOrigin | 跨设备错误谱系 | `/agent/conversations/json` 导入 | Codec 显式剥离；E2E 断言导出无 forkOrigin/导入 nil |
| F-18 preflight 破坏审批策略/测试 | 审批安全/回归 | dpp/审批回归 + 190/agent-eval | 仅拦截已就绪协议参数错误；合法调用原 gate 路径；早拦截 helper 不改 ApprovalOutcome；若回归先定位/必要时回退 preflight |
| F-18 错误文案/布尔规范化改变既有测试 | 回归断言 | 既有 DPP/执行测试 | 文案保持既有主体（值截断）；布尔规范化是修复；按实际更新断言并记录 |
| W-18 决策日志泄漏请求内容 | 隐私 | E2E sentinel/代码审查 | 固定 reasonCode + 白名单 detail；调用点不传原文；日志仅本地；harness 过滤 |
| W-18 webhook 响应加 runId/改 WorkflowPlayer 签名影响既有测试 | 回归 | task/webhook/workflow 测试 | 可选参数默认 nil；响应只增键；Day-0 验证；循环/并发/429 语义保持 |
| I-17 manifest 合成编码写 null 或旧项目字节变化 | 兼容 | 旧工程 roundtrip | 必要时手写 encode 仅非 nil；Day-0 检查；不改 version |
| I-17 restoreProject 不再清帧导致换图残留 | 状态错误 | adopt/reset/换图测试 | 仅 restoreProject 从 manifest 恢复；新图/reset 路径继续清帧；E2E 回归 image-pro |
| O-21 方言检测与旧读取不一致/BOM 污染首格 | 数据正确 | harness + E2E BOM | Core.detect 保持 text 与旧解码一致；BOM 只在写字节加；检测跳过 BOM；Day-0 对比 |
| O-21 不可编码时误建 `.bak`/部分写 | 数据完整性 | E2E 字节/`.bak` 断言 | 先 encode 校验，失败直接 return；成功后才 backup+原子写 Data；失败零写 |
| P-19 编辑破坏自动 publish 满足/日历/包 | 业务正确性 | promotion 回归 | 保留 `isSatisfied/isComplete` 纯函数；不加字段；P-17 keys 验证；回归日历冲突/业务包 |
| P-19 未知 stepID 行为变化破坏既有测试 | 回归 | promotion E2E | 保留旧 `markRunbookStep` 签名与返回类型；先检查现有调用断言；根据实际补兼容 |
| 共享 `AutomationServer`/本地化/测试接线冲突 | 构建/闸门红 | 逐项 hunk、check-routes、本地化扫描、check-targeted | 按项提交；`AutomationServer+V0946Fixtures` 与 extension 分离；本地化逐字节往返；`GenerateStringSymbols` 碰撞单键/改引用 |
| 大构建内存/警告病理 | 构建耗时/失败 | clean build/Release | 不并发构建/测试；`SWIFT_ENABLE_BATCH_MODE=NO` 作为 xcodebuild build-setting；以 clean build `warning:` 判断；发版前清理 |

### 14.3 候补池（本版未取，后续迭代逐步完善）

以下为 2026-12-20 v0.9.45 审计与 2026-12-21 先行专项盘点中**未纳入本版**的合理候选（不是承诺；后续取项前按候选 ID 重新 grep/读码复核，不因本版未选而丢弃）：

| 主题 | 后续候选（建议 ID） | 现状证据要点 | 后续方向 |
|---|---|---|---|
| ① 浏览器 | **B-18** 书签健康重定向预览/批量更新/撤销 | `BookmarkLinkChecker` 已检出 redirected，`BookmarkHealthSheet.swift:146-169` 仅提示 manual；`BookmarkStore.update` 已有 | 预览目的地址/差异、批量更新确认、undo、桥/快照 |
| ① 浏览器 | **B-19**（APIDebug 后续）多请求标签页/草稿保护/收藏分组/环境隔离/响应搜索与快捷键 | `Features/APIDebug/*`；已做取消/代次/2MB 预览/原生响应视图；`APIDEBUG-IMPROVEMENTS.md` 后续列表 | 会话隔离、draft 持久化、响应搜索、快捷键整组；不改网络引擎 |
| ① 浏览器 | **B-20**（APIDebug 后续）SSE 解析移出主 actor + 字节/事件预算 + 批量发布；HTTP 分阶段计时/重定向链/证书诊断/响应另存/大响应磁盘预算；WebSocket 关闭码/二进制/重连/真实负载基准 | 同上专项文档后续列表；当前仅功能 E2E | 独立性能/协议条目，先基准后阈值 |
| ② Agent | **A-17** 月度用量/成本报告与本地导出核验 | `UsageStats`/`CostBudgetCore` 已按月/模型派生；`AgentStatsView` 只有 7/30 天视图无月报导出；`AutomationServer.usageStats` 只有 totals/days | 白名单月报 Core（月/模型/已知未知成本/turns/cache）+ `usage-report/1` 包+verify，不输出正文 |
| ③ 融合 | **F-17** DPP 生效声明来源/优先级检查器 | `DPPAdapterStore.adapter(for:)` 按名称 `.min` 选首个匹配；`DesireProtocol.merged` 页面覆盖/站点补齐无来源/遮盖记录；`/protocol/inspect` 只给 adapter 名 | 只读 provenance：每个 effective view/action/signal/event 来自 page/site/frame/adapter，列出被遮盖项与原因；不改合并规则/协议 |
| ⑤ VideoPro | **V-19** 工程内自定义调色 Look 预设库 | `ColorPreset` 固定枚举，`TimelineCore`/`VideoEditorStore` 无工程自定义 look 集合 | Project Optional 自定义预设（仅滑杆参数、保留 LUT 引用语义）、CRUD/应用/迁移/undo；不改渲染引擎 |
| ⑤ VideoPro | **V-20**（专业化后续）实时效果预览图/解码帧缓存/代理质量档；纵向轨道虚拟化/锚点缩放/拖动事务；双监视器/媒体 bin/检查器重排/工作区记忆；ripple/roll/slip/slide/轨道锁定/范围选择/组/关键帧统一事务；预览导出质量与工程可靠性 | `VIDEOPRO-PROFESSIONAL-UPGRADE.md` 剩余主线（已落地工作区/时钟/seek/连续效果合并/可见裁剪/固定轨头） | 按该文档验收指标（交互 P95/生成次数/内存/帧率/撤销）逐项立项，先真实负载基准，不宣称“全部完成” |
| ⑥ ImagePro | **I-18** 单图导出水印与预览 | `ImageWatermarkRenderer` 仅 Agent 工具使用；导出 Sheet/桥无 watermark 参数 | 导出参数+预览+格式守卫，非破坏性（不写回源/工程） |
| ⑦ 办公 | **O-19** XLSX 工作表新增/复制/重命名/删除/重排 | `SpreadsheetViewerView` sheet tabs 只切换；`SpreadsheetXLSXWriter` 假设 sheetN 序号/结构；需关系解析前置 | 结构项先评估（rels/workbook.xml/Content_Types + 20k 上限 + 回读），关系解析先行 |
| ⑦ 办公 | **O-20** PPTX 插入文字页 | `PresentationViewerView` 仅 Insert Image Slide；`PPTXSlideStructureCore.inserting` 可复用但需处理隐藏继承/rels/Types/独立回读 | 文本页 XML/rels/types/顺序与回读验证，不遮挡/破坏现有页 |
| ⑧ 运营 | **P-18** 实验决策证据快照与本地决策历史 | `PromotionExperiment.Report` 即时重算；`PromotionStore.setExperimentDecision` 只覆盖最新决策字段（`PromotionExperiment.swift`/`PromotionStore`） | 快照/哈希/理由/历史时间线，保留决策不可变与只读核验；不自动改指标/结论 |
| 全局暂缓 | F-06/W-07/V-05/V-06/I-06/O-07/P-01/P-02/P-04/P-05 | 原候补池门槛/独立 spike/真实平台 L4 授权 | 原条件不变；不纳入本版 |

### 14.4 实施顺序/DoD

- 每项落地顺序：Core（Foundation-only，先写 harness 断言）→ Store/Service（持久化/事务/恢复）→ 桥/ep（路径安全/错误码/脱敏）→ UI/Sheet/Fixture/AX/三语 → 定向 E2E + 相关回归 + snapshot PNG → docs/CHANGELOG/What's New；逐项独立 commit，独立可回退。
- **DoD**：Core 进 `tests/run.sh` 且 harness 全过；新定向 E2E 全过（环境不可用 exit 3 不算通过，单独记录）；相关回归全过；`bash tests/run.sh` 静态门（routes/targeted/conventions/localization/What's New/视频动作表/捕获动作/实例寻址/eval 登记/ignored sources）全过；Debug clean build 0 error/0 warning；新增桥/ep/BRIDGE/快照 token/AX/三语齐全无碰撞；不改同步域/Rust/toolDefs；无源文件/密钥/正文泄漏；用户未说「发」不推送/不发版。

---

## 15. 规划检查记录（2026-12-21）

- 已按 `docs/VERSION-PLANNING.md` §3 核对：规划稿含状态头/基线/参考分析/版本号规则/主题分布/核实先于规划/不做；八主题各 ≥1 新项（① B-17、② A-18、③ F-18、④ W-18、⑤ V-18 P0 旗舰、⑥ I-17、⑦ O-21、⑧ P-19）；主题地图/范围守卫/已拍板默认 D1–D10/开放问题/可选轨道（⑪ 由 F-18 承担、⑫⑬ 本版无）/跨条目契约/UI 线框/状态机与真值表/错误码/性能安全预算/五维能力证据/统一验证矩阵/第 0 天 Go-No-Go/批次依赖/风险表/候补池/DoD 齐全；先行专项（VideoPro/APIDebug）单列 §9 不重复、不计配额。
- 2026-12-21 重新读码复核基线：`main` `d42bac84`（v0.9.45 已发版，tag `v0.9.45` → `503b3702` / 构建 686；闸门回执 `66b0702d`；harness 10164/0、本地化 10495 键、What's New 51 条最新 0.9.45；当前 `main` 含未发版 VideoPro/APIDebug 先行专项，定向登记 377 面、本地化 10505 键；`CHANGELOG [Unreleased]` 已有先行条目）。新取候选 ID B-17/A-18/F-18/W-18/V-18/I-17/O-21/P-19 已核对未在既有版本占用；未取候选 B-18/A-17/F-17/V-19/I-18/O-19/O-20/P-18 与先行后续保留在 §14.3 与 [ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md)。
- 本稿只新增规划与索引/候补状态文档（未改产品代码、未构建、未跑测试、未推送、未发版）；后续进入实施前按本稿 §12.3 第 0 天 Go/No-Go 再做最小验证。


## 16. 实施记录（2026-12-21）

**状态**：八项已实现并完成定向验证；未推送、未发版；分支 `feat/v0.9.46`（基线 `main` `d42bac84`，规划提交 `e961e2a5`）。

- **V-18 时间线 In/Out 与范围导出**：`TimelineRangeCore`（Foundation-only）+ `TimelineCore.Project` 可选 `rangeStart/rangeEnd`（手写 decodeIfPresent/encodeIfPresent）+ `VideoEditorStore` 范围状态/上次导出/重试上下文 + 导出/队列/parity 范围贯穿与严格显式 in/out 校验 + `POST /video/edit action:"range"`/state/exportReport/export/queue/parity 字段 + 时间线 In/Out/Clear 控件与可拖拽范围覆盖层；修复范围导出 writer 会话从前导零点起算导致的 `duration-mismatch`（由范围起点 `CMTime` 建会话）。定向 E2E **30/30**。
- **B-17 Reader 查找/打印一致**：`ReaderTargetCore` + `ReaderController` 共享 `tab.browser.readerController`、find 结果/ready 状态、find 栏与打印目标路由；`/reader` 增 `readerReady/printTarget/find`，新增 `POST /reader/find`；修复既有 `wholeWordFindJS` 反斜杠少一层导致 `\p{L}` 被吞成 `p{L}`、整词匹配退化为子串匹配的缺陷（并修正转义替换串）。定向 E2E **14/14**。
- **A-18 会话 fork 谱系与分支导航**：`Conversation` 可选 `forkOrigin`（旧文件缺键 nil）+ `ConversationForkCore` + `ConversationLineageBar`/列表分支徽标/父与兄弟导航/来源缺失提示 + `POST /conversations/fork`、`GET /conversations/lineage`、列表 `forkParentID/forkOriginMessageID` + `conversationforklineage` 快照。定向 E2E **21/21**。
- **F-18 DPP Action 参数契约审批前预检**：`DPPActionArgumentCore`（与执行期/Studio/只读桥共用；修复 JSON 数字 0/1 被 `as? Bool` 误桥接为布尔的缺陷）+ 三条 Agent 执行路径审批前拦截（回 blocked 消息、历史 `blocked (DPP action preflight)`、不弹审批/不执行）+ `DPPStudioValidationCore` 可选 `actionPreflight` 与 Studio 契约摘要 + `POST /dpp/action/preflight`、`/protocol/inspect` params、`/dpp/studio/validate` action/args + `dppactionpreflight` 快照。定向 E2E **25/25**。
- **W-18 触发决策日志与 runId**：`TriggerDecisionLogCore/Store`（本地脱敏 ≤200 条、损坏回退+loadWarning、DiskStore 落盘）+ 任务/工作流触发决策分支记录 + `AgentScheduler.triggerEvent -> UUID?`/`fireWithDecision` + 任务 webhook 200 `runId`/工作流 202 `runId` 对齐运行记录 id + `TriggerDecisionLogSheet`/AgentTasksView `Trigger Log…` + `GET/POST /agent/tasks/triggers/decisions(/clear)` + `triggerdecisions` 快照。定向 E2E **30/30**。
- **I-17 帧序列/延时 .desimage 往返**：`ImageFrameRoundtripCore` + manifest 可选 `frameSequence/frameDelays`（无帧工程不写键）+ `restoreProject` 校验与降级 warning + Session 加载提示 + `/image/edit state` `frameWarning` + 压缩副本/草稿携带。定向 E2E **15/15**。
- **O-21 CSV/TSV 方言保留**：`SpreadsheetTextDialectCore`（分隔符/编码/BOM/换行/末尾换行检测与编码；修复 CRLF 在 Swift `Character` 中合并导致的换行统计/末尾判断错误）+ `SpreadsheetReader.Sheet.textDialect` + Viewer 保存按原方言 Data 原子写回、不可编码（GB18030 无法表示时）拒绝且零写（不建 `.bak`/不改源）+ `/spreadsheet` `textDialect` 与保存响应 dialect/saved/code。定向 E2E **22/22**。
- **P-19 Runbook 自定义步骤/备注/手动完成**：`PromotionRunbookEditCore` + `PromotionStore` 步骤增改删/移动/手动完成（保留旧 `markRunbookStep` 签名）+ `PromotionRunbookSheet` 头部 Add Step/行内编辑/上移下移/删除确认/备注 + `PromotionRunbookStepEditorSheet` + `GET/POST /promotion/runbook*` + `promotionrunbookedit` 快照。定向 E2E **33/33**。

**验证汇总**：
- 纯逻辑单测（`bash tests/run.sh`）：**10351/0**；本地化覆盖 **10587** 键、格式串检查 1321 键 0 问题；What's New **52** 个版本记录最新 **0.9.46**；静态门（routes/targeted 385 面/conventions/capture-actions/video-pro-actions/instance-targeting/ignored-sources）全过。
- 八项新定向 E2E：**190/190**（V-18 30、B-17 14、A-18 21、F-18 25、W-18 30、I-17 15、O-21 22、P-19 33）。
- 回归定向（本轮实测）：`task-triggers` 34/34、`webhook-trigger` 14/14、`task-conditions` 15/15、`workflow-webhook` 31/31、`dpp-studio-execution` 15/15、`dpp-studio-preview` 22/22、`image-project-save` 16/16、`spreadsheet-writeback` 27/27、`promotion-calendar-conflicts` 33/33、`find` 10/10、`dpp-forms` 19/19。
- Debug 构建（`xcodebuild build`，非 clean）：通过，**0 error / 0 warning**（最后一次增量修改后重编通过）。clean Release 闸门/190/agent-eval/perf 发版时按 §12.2 执行，本轮未跑、不宣称。
- 期间发现并修复的产品/实现问题：范围导出 writer 会话起点；DPP 数字 0/1 布尔桥接；Reader 整词 JS 正则反斜杠；CSV/TSV 方言 CRLF Swift `Character` 粒度；P-19 桥 kind 大小写匹配（`followUp`）；接线编译修复若干。
- 边界与清理：未新增 Agent 工具名（toolDefs 351）/同步域/Rust 命令；源文件/工程/媒体只读；未触碰 `/Applications/Desire.app`；E2E 均封闭实例/本地夹具/临时目录清理，偏好按隔离域运行。

---

## 17. 发版记录（2026-12-21）

- 用户明确说「发」。`feat/v0.9.46`（含八项、划词卡片拖动修复、悬浮球反馈，最终提交 `37efe328`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.46` 在 main 提交回执 **`c81d614b`**（针对 `37efe328`：`releaseBuild=passed` 增量 Release 构建 **零警告**、`smoke=passed` **48/48**；harness/190/agentEval/perf 在默认回执中 skipped，harness 由 `release.sh` 重跑，190/agentEval 按 §12.2 补跑记录见下）。
- `scripts/release.sh 0.9.46` 创建并推送 `release/v0.9.46`，冻结提交 **`e9e97137a39c56ae13060355cb3f01ab0f8f52f6`**（版本 0.9.46 / 构建 **687**；CHANGELOG 冻结 + website zh/en/llms.txt/sitemap + pbxproj 同步；脚本内 `tests/run.sh` **10351/0**、本地化 **10591** 键（格式串 1321 键 0 问题）、What's New **52** 条最新 0.9.46、`scripts/check-rust.sh` fmt/clippy/test 全过、闸门回执/版本同步断言通过）。
- **签名事件**：本机 Apple Development 证书（SHA-1 `5080CCBB…`，Team `F8JZTX6J52`）于 2026-12-21 17:54（UTC+8）被 Apple 吊销（OCSP `revoked`；疑似同 Apple ID 的 Xcode 自动签名在 MacBook 上新建/替换证书导致旧证书吊销）。首次 Apple Development 签名后 Gatekeeper 判定信任失败并把 arm64 包移入废纸篓，触发 `arm64 sidecar 握手失败`、未建 tag。按 `UpdateSigningPolicyCore` 既有 `legacy-rollback` 兼容规则，改用 `~/.config/desire-signing/env.sh` 的旧稳定自签 `Desire Local Signing`（叶子 SHA-256 `7dee3410d9e3d744e30390e11c0206f6cf12f00b5418dbe8664f57d3c6a88465`）重跑 `scripts/release-local.sh 0.9.46 --from build --reuse-build`：复用 x86_64 产物、重建 arm64、双架构签名/打包/上传/回验通过；v0.9.45（Team F8JZTX6J52）→ v0.9.46 被策略接受（`legacy-rollback`），首次读钥匙串可能多授权一次；待重新生成/导出 Apple Development 证书后，下版可按 `apple-team-transition` 切回 Apple 签名。
- `release-local.sh` 完成双架构 Release 构建（arm64/x86_64 各 **0 警告**）与签名/打包/上传/回验：arm64 `Desire-v0.9.46-macos-arm64.zip` **82,270,860 B** SHA-256 `a9bbb06468a05e5ee34e793fab265e5de1cb91917519da7553b331e74a6ade6b`；x86_64 `Desire-v0.9.46-macos-x86_64.zip` **86,520,111 B** SHA-256 `3652a1373473d10eb7b355b5f9e27ce894382e535b51c7d2745e40598fcd01eb`；`SHASUMS256.txt` **195 B** SHA-256 `8375592ad51c664f3b644859610cef500ffc407c9064d74a85a06982d008993f`；`rollout.json` **35 B** SHA-256 `7e0622a6994e91d243da263d6e0b9906c244f1b7327ceae6c5991239b42d6284`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）。
- tag `v0.9.46` → `e9e97137a39c56ae13060355cb3f01ab0f8f52f6`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.46 ；`release/v0.9.46` 已 ff 合回 main 并推送；文档回填本文件 §16/§17、`docs/ROADMAP.md`/`docs/README.md`/`docs/ROADMAP-BACKLOG.md`/`docs/AGENT-HISTORY.md`/`docs/SIGNING.md`（tag 仍指 `e9e97137`）。
- **补跑（发版后按 §12.2；不追改 tag 内回执）**：`bash tests/run-190.sh` → `execution-e2e` **ALL PASS（190 项）**；`python3 tests/agent-eval.py --cleanup` → 评估结果 **347/347 通过**（封闭实例、英文口径；临时档案/测试会话清理、原活动档案恢复）。两项均通过；发版回执 `c81d614b` 仍保留当时 `190=skipped/agentEval=skipped` 的原始记录。
- **发版后证书修复与重签**：本机重新通过 Xcode 自动签名生成 Apple Development 证书 `9243E9F9…`（Team `F8JZTX6J52`，有效期至 2027-12-21），p12 更新到 `~/.config/desire-signing/apple-env.sh` 并验证签名/侧车握手通过；随后用户确认，用 `DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh bash scripts/release-local.sh 0.9.46 --from package` 重签并覆盖上传 v0.9.46 双架构资产（tag `e9e97137` / 版本 0.9.46 / 构建 687 / 回执 `c81d614b` 不变；新资产为 Apple Development 新证书签名，以上资产大小/SHA-256 已为最终重签值），后续版本继续使用新 Apple 证书。
