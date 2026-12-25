# 代理工作笔记（按版本增补，只追加）

> 2026-12-13 从 `AGENTS.md` 整段搬来（AGENTS 瘦身），内容原样保留。每段是一个版本实施期的沉淀：边界口径、回归入口、当版踩坑。**通用规则已提炼进 `AGENTS.md`**；这里查"某个功能当初为什么这样做、用哪个定向区回归"。新版本继续按「vX.Y.Z 增补（日期）」追加到文末（按版本号排序），不改写历史结论；其中属于通用规则的，同步补进 `AGENTS.md` 对应小节。

## v0.8.91 实施沉淀（2026-12-04）

- **`addTab(url: "desire://…")` 只建标签、不开内页**：内页必须经 `InternalPages.open` /
  `openAnywhere` 路由（桥 `/new-tab` 也是加完标签再 open）。讲解视频「在 VideoPro 里
  打开」自件 12 起就是这么坏的——没开编辑器时静默等满 6 秒什么都不发生（E70 首跑抓到）。
  开内页一律 `InternalPages.openAnywhere(destination)`。
- **提交前对"暂存树"单独跑一遍**（件 15 的教训）：按内容拆分暂存时，件 10 的一处测试期望
  混进了件 15 的提交——工作区里 harness 是绿的，HEAD 单独跑是红的。流程：
  `git write-tree` → `git commit-tree` → worktree 里 checkout → 干净构建 + harness，
  绿了再 `git commit`（提交前再核一次 `write-tree` 没变）。
- **锁屏 = 什么都激活不了**：`open -a`、`NSRunningApplication.activate`、`tell app … to
  activate` 全部无效，`/state.isActive` 恒 false。排查先查
  `ioreg -n Root -d1 -a | grep -A1 IOConsoleLocked`（`<true/>` 即锁屏），再看用户输入空闲
  `ioreg -c IOHIDSystem | awk '/HIDIdleTime/'`（纳秒）——别把它误诊成"用户在用别的应用"。
  可行的激活姿势 = ZCode 先到前台（它是发起方）→ `open -a <开发实例路径>`。
- **能不依赖前台的验证就别依赖前台**：确认框这类 UI 留"桥能看、桥能答"的口子
  （`GET /image/large/pending` / `POST /image/large/answer`）；sheet 用 `beginSheetModal`
  （主线程不进模态循环，桥照常可用），不要 `runModal`。
- **测试断言别绑死环境**（本版四连踩）：① 路径两侧都取 realpath（`/tmp`→`/private/tmp`、
  `/var`→`/private/var`）；② 文案随系统语言变——按注入的标记（页面标题）认，别按英文原文；
  ③ 浮点回读别用精确相等（1920×0.03 回读是 57.599999999999994）；④ `/video/state` 的片段
  数组在顶层 `clips`，`tracks[i].clips` 只是条数。
- **系统剪贴板是用户的**：自动化要往里放图，用 `tools/pbkit.swift`（备份 → 写入 → 测完只在
  "剪贴板还是我们写的那份"时才还原 → 比指纹；任一类型读不出就不动剪贴板）。
  `tests/capture-e2e.py` 的 ball 节是范例。
- **截图目录默认是 `~/Pictures`**，隔离实例也往里写。菜单/悬浮球路径的整页截图用例前，
  先把隔离域的 `desire.screenshotFolder.path` 指到 /tmp——`--fresh` 会清掉它，所以顺序是：
  `--fresh` 起 → `POST /app/quit` → `defaults write me.siwi.Desire.automation
  desire.screenshotFolder.path -string /tmp/…` → 带同一个 dataDir 再起。
- **ImagePro 大图护栏**：判定在 `LargeImagePolicy`（纯逻辑进 harness；>100MP 先确认、
  >250MP 只给缩小副本；预计常驻 = 像素×4B×图层数×11 份），`LargeImageGuard` 读文件头、
  弹 sheet、走 ImageIO 缩略图路径做降采样解码。打开 / 置入 / 新建画布都过它；
  `ImageEditorSession.makeNewDocument` 是等得出结果的版本，命令入口用它。分块渲染 spike
  的结论是**不集成**（数字见 `docs/ROADMAP-0.8.91-PLAN.md` 实施记录）。
- **CoreGraphics 的两个测量陷阱**（spike 实测）：位图上下文会推迟光栅化，不 `flush()` 量到
  的只是命令记录；`makeImage()` 出来的图不急着拷——两次快照后 RSS 没动，要独立副本得自己
  画进一块新位图。
- **右键菜单的决定放在派发路径末尾，页面处理过的不接管**（件 5 回归，190 套件抓到）：
  件 5 让"页面空白处"也弹宿主菜单，但监听挂在 document 的**捕获阶段**——排在页面自己的
  `contextmenu` 处理器前面，页面调了 `preventDefault` 也被压过。Agent 的 `rightClick` 走
  真实事件链（`isTrusted`），190 的 fixture 明明自己处理了，宿主菜单照样弹出：
  `NSMenu.popUp` 是模态跟踪，主队列停摆，桥失联 7 分钟直到进程被杀。现状
  （`UserScripts/context-menu.js`）：window 捕获阶段只"上膛"——派发途中新增的冒泡监听在
  同一目标的同一阶段不触发、下一阶段才触发，所以它排在页面所有监听之后（含 window 上
  晚注册的）；`defaultPrevented` / `stopPropagation` = 页面自己管菜单。脚本合成的事件
  （`isTrusted=false`）只上报不拦，宿主也只拿它做干跑记录、不弹菜单。
  **排查手法**：主线程无响应时先找应用自己的停滞采样
  `<dataDir>/health/stall-*.txt`（看门狗 13 秒就落一份，栈底直接写着卡在哪）。
- **"发送到白板"的目标规则只有一条**：`AgentScheduler.shared.deliveryTarget?.conversationId`。
  `WhiteboardStore` 的 `conversationID: nil` 不是"当前会话"，是兜底的 `__default` 板——有
  活跃会话时白板面板显示的是会话板，追加进去的东西用户看不见。素材互通（件 10）第一版
  就踩在这里，E70 单跑还测不出（新实例没有活跃会话，两边都落 `__default`）——**凡是
  "当前会话的 X"，用例要先造出一个活跃会话再断言**（`/agent/new` 之后 `conversationId`
  仍是 nil，跑完一个回合才有）。
- **UI 读挂起标签的 URL 先看 `hasLiveWebView`**：鼠标悬到刚恢复的懒建标签上，悬停预览
  直接读 `tab.browser.webView` 会把 webview 建出来（perf-probe 的"懒建意外建 1"——光标
  正好停在恢复后的标签栏上）。写法统一成
  `hasLiveWebView ? (webView.url?.absoluteString ?? urlString) : urlString`。
- **封闭实例的下载目录跟随 `--data-dir`（`StorageRoot.downloadsDirectory`）**：此前"保存到
  下载"是封闭模式唯一漏掉的旁路——下载、整页截图、GIF、讲解视频、白板导出、研究简报全
  都写进用户真实的 `~/Downloads`（两天里测试在那里留了 7 个文件夹、4 个文件），而且
  **无人值守时首次访问会卡在系统的"访问下载文件夹"授权窗上**：adhoc 开发构建每次重签
  都是新的 TCC 身份，窗口没人点，WebKit 下载回调里的 sandbox extension 签发就停在内核
  （栈底 `__mac_syscall` ← `_sandbox_extension_issue` ← `download(_:decideDestinationUsing:)`），
  桥失联。190 套件两次"崩溃"都是它，不是代码。诊断链：`sample` 看主线程栈 →
  `/usr/bin/log show --predicate 'subsystem == "com.apple.TCC"'` 里找 `AUTHREQ_RESULT`（用户
  点允许的那一刻才出现）→ 用户回来后 `muscle-dl.txt` 当场落盘。独立探针：对
  `/private/tmp/x` 与 `~/Downloads/x` 各签一次 `sandbox_extension_issue_file`，前者 0.04ms、
  后者挂住。现状：39 处调用点（29 个文件）统一走 `StorageRoot.downloadsDirectory`（可选）/
  `requiredDownloadsDirectory`（非可选），桥 `/state.downloads` 报同一个目录——**套件里别再
  写死 `~/Downloads`**。同类漏网一起收掉：批量下载的根目录曾在 7 处用字符串拼 `"~/Downloads"`
  （现在 `BatchMediaPreferences.resolvedBaseDirectory`）；评估集导出写死了
  `~/Documents/DesireAgent`——"文稿"同样是受保护目录，190 的 MUSCLE33 步不带 path 调
  `/agent/eval-export`，下一个卡住的就是它（现在 `EvalExporter.defaultDirectory` = Agent 工作目录）。
  **新增"保存到某处"的功能时先问：封闭模式下它落哪。**
- **评估用例里写死的用户路径一律跟着实例走**（agent-eval E23/E26/E27 是存量，封闭闸门
  强制之后从没跑过）：转存文件查 `/state.agentWorkspace`/tool-results，会话与缓存查
  `STORAGE_DIR`（main() 已按 dataDir 重定向）。E27 开头的 `os.remove(cache_path)` 在老写法
  下删的是**用户真实的翻译缓存**。另：**访问等级是共享状态**——190 开头的
  `/access full` 不恢复会留在隔离偏好域里，E69 的工作区闸门就变成"不是图片文件"；
  190 收尾恢复原值，E69 自己也钉前提（完全访问就临时降档、结束恢复）。

## v0.9.1 增补（2026-12-08）

- **页面监视历史是"有界消费型"**：`PageWatch.history` 每条摘录 ≤4KB、每 watch
  最多 12 条（`PageWatchDiff.historyCap`），只在 `check()` 判定 changed 时追加；
  旧 `page-watches` 文件没有 `history` 键，Optional 解码安全。桥只提供
  `GET /watches/history?name=`，**不要**把历史塞进 `GET /watches`（列表要保持轻）。
- **定时任务用量/预算**：`RunRecord.promptTokens/completionTokens/model` 与
  `ScheduledTask.dailyTokenBudget/lastBudgetNoticeDay` 都是 Optional（旧文件解码）。
  预算在 `deliver()` 投递前按"今天该任务 run 之和"判定，超了记 `status="skipped"`
  并**不请求模型**；`TaskRunAudit` 不应把 skipped 算 failed。用量增量在
  `processLoop` 每次 `runTurn` 前后取 `usagePromptTokens/Completion` 差，别用
  会话累计值直接当单次用量。
- **DPP 事件决策流**：`PageEventHub.decisions` 200 条、只在内存；outcome 为
  `fired/suppressedOff/disabled/debounced/rateLimited/noDeliveryTarget`。`fired`
  必须在限频通过之后才记（此前限频拒收也会进 `firedEvents`，检查器误报）。
  `POST /dpp/events/simulate` 走同一 `handleEvent`，**不绕过**模式/审批。
- **跨标签查找片段**：`CrossTabFindStore.scanJS` 返回 `{count, snippet}` JSON；
  桥 `POST /find/other-tabs` 与 FindBar popover 共用 `scanMatches`。E2E 用固定
  端口 8878（实测随机高端端口会被 WebKit/代理链路拒绝导航），不要改回 0。
- **解包子进程**：`ProcessTimeout.run`（30s、terminate→SIGKILL）取代
  `ditto.waitUntilExit()`；新增外部命令解包时不要再用无超时的 `waitUntilExit`。
- **审计复核后的真 bug**：历史"清除今天/昨天/本周/本月"此前用 `removeAll(before:)`
  删反了；去重 sheet 曾自建 `HistoryStore()`（改错档案）；Safari 书签导入曾只认
  顶层 `Title`（真实叶子在 `URIDictionary.title`）；技能编辑器保存曾丢
  `vars/tools/triggers`；空记忆库曾禁用导入。这些均已修，回归点见
  `tests/main.swift` 与 `tests/pagewatch-history-e2e.py`。

## v0.9.2 增补（2026-12-08）

- **混合内容警告只数"真正会发请求的子资源"**（用户实测：YouTube 视频页重启恢复后
  地址栏常亮橙色三角）。根因是 YouTube 视频页的 schema.org 微数据
  `<link itemprop="url" href="http://www.youtube.com/@jawed">`——它从不加载，
  而旧的被动档 `link[href^="http:"]` 一把抓。**别再用"所有带 http 属性的元素"当
  判据**：`WebView.mixedContentScanInlineJS` 的 link 只认 rel 白名单
  （stylesheet/preload/modulepreload/prefetch/manifest），canonical/alternate/
  preconnect/dns-prefetch/微数据/图标都不算；补了 `video[poster]`、`track[src]`、
  `input[type=image]`。回归：`tests/mixed-content-selectors-e2e.py`（把源码里的
  扫描段原样取出，在夹具 DOM 上执行；**改选择器要同步改夹具期望值**）。
- **重启恢复的"假警告"类问题先看页面微数据/旁挂属性**：这类链接是元数据，不是
  资源；只有"真正 `src`/`href` 被浏览器请求"的元素才该进安全指示器。
- **作业详情跟日志**：`JobDetailView` 的 `.task(id:)` 每秒读尾部、终态退出后再补读
  一次（最后一秒写入的行不能漏）；不要改回"只靠 Refresh"。
- **逐动作放行清单**：`DPPActionApprovals`（host × frameHost × action）在 DPP 设置段
  可查可吊销，与桥 `GET /dpp/action-approvals` 同一 store；新增入口时别绕过
  `allow/revoke(host:frameHost:actionName:)`。
- **设置行尾部别堆控件**（用户实测：诊断行按钮被压成竖排单字）：`SettingsRow` 的
  尾部是"宽度可压缩"的槽位，塞 5 个状态胶囊 + 3 个文字按钮后，窄窗会把每个控件压到
  ~40pt、文字逐字换行。规矩：尾部只放 1–2 个控件（多个动作改图标按钮 + help/AX label）；
  多枚状态胶囊放 `SettingsRow` 的 **footer** 槽（副标题下方，`FlowRow` 换行）。
  标题列有 120pt 下限、`StatusPill`/`SettingsCapsuleButton` 固定横排——验证用 AX 树
  量矩形（`tools/axdump.swift` + AXSize），竖排的特征是宽 < 20 且高 > 60。
- **加载空白期的白块**（用户实测：大窗口里一块 900×558 纯白 = 默认窗口内容区）：
  webview 停在启动时的默认尺寸、页面又还没画出来。现状是四道兜底——
  `underPageBackgroundColor`（跟随深浅色的"页面背后颜色"）+
  `WindowChromeGuard` 在窗口出现/resize 后给 hosting view 补布局（`needsLayout`
  + live resize 结束强制一轮）+ `WindowFrameRestorer.nudgeContentLayout`（窗口
  从默认 900×600 还原到大 frame 后再补 0/0.12/0.45/1.0s 四轮）+
  `WebViewContainer.viewDidMoveToWindow`（webview 挂进窗口时 0/0.15/0.6/1.5s
  补布局并同步 webview frame）。**排查**：先量 `/diag/geometry` 的
  `webViewFrame` 与 `windows[].contentLayout` 是否相等（三条路径：加载中 /
  新标签 / 缩放）。复现大窗启动：先在大窗里正常退出一次让会话存下 frame，再用
  同一 data-dir 重启——`WindowFrameRestorer` 会把 frame 还原，这正是白块出现的
  时序；开发实例只拦 NSWindow 自动保存，不拦这套会话 frame。
- **v0.9.2 其余回归点**：作业队列（`jobs-recovery`/`jobwatch-busy`）、DPP 自动停用
  恢复（`dpp-recovery`）、下载队列（`download-queue`）、标签组（`tab-groups`）、
  MCP（`mcp-edit`）、审批历史/归档回合（harness 5256/0）。

## v0.9.3 增补（2026-12-08）

- **Smart Cut 的留白语义**：`SmartCutCore.plan` 的 leadIn/leadOut 是"语音前后各留
  多少"，minSilence 才决定哪些空隙算静音；删完必须走 `TimelineCore.smartCutDelete`
  （头/尾/中间三种切法 + 字幕/音频轨 ripple），**整次一个 undo**。UI 只做确认，
  真正的区间计算在纯逻辑里（harness）——别再在 UI 里另算一套。
- **Auto-reframe**：`AutoReframeCore` 只做归一化框 → 平滑/限速/cover 缩放 → 关键帧
  （positionX/Y 单位=目标画布像素，y 顶部原点归一化，positionY 正负别猜，harness 有
  符号断言）。`autoreframe` 命令负责 AVAssetImageGenerator 采样（~1fps、≤60 帧）+
  Vision；丢帧沿用上一帧框，全程无主体必须 `No subject found` 且不写帧；已有
  position/scale 关键帧时必须 `confirmOverwrite`；换画布与写帧同属一个 commit。
- **PPTX 是最小 OOXML 子集**，别把它当通用写出器：标题/多级要点/备注/单图页；
  不含主题编辑/动画/表格页；`PresentationWriter.write` 不负责"同名不覆盖"（工具/
  桥在调用前查存在）；白板导出是 note/table 文本页 + 图块逐页 PNG（BoardRenderService）。
- **xlsx 写回只替换编辑过的表**：`SpreadsheetXLSXWriter.update` 解压→换 sheetN.xml
  →重打包→`unzip -t`；未编辑表的公式/样式必须原样保留（E2E 断言 sheet2 公式）。
  `.bak` 在任何原地写之前生成。
- **Markdown 工作台的保存路径是 `MarkdownDocumentIO`**（原子写 + `<name>.md.bak`），
  桥 `/markdown/save` 与编辑器按钮共用；`.md/.markdown` 现在路由到
  `MarkdownDocumentView`（不再是电子书只读阅读器）。表格渲染统一在
  `MarkdownHTMLCore`（聊天/电子书的 `MarkdownRendererView` 仍是两套之一，未合并）。
- **离屏任务的档案继承**：Workflow/PageWatch/DatasetSpec/ScheduledTask 的
  `profileID/containerID` 是"创建时从窗口捕获"的 Optional；运行时解析优先级
  "有效档案 > 容器 > Default"，档案被删回落 Default 并显示橙色徽标。桥切档案必须
  同时写 `tabManager.profileID` 与 `profileDataStore`（只写后者时捕获拿到旧值）；
  已打开的标签保留旧 data store 是产品语义，要新登录态请开新标签。
- **大图护栏覆盖所有改分辨率的入口**（resize/canvassize/upscale + 批量/回放的头部
  预检）；无人值守路径（批量、回放）**不弹确认**，超限直接跳过并记失败原因。
  **upscale 超 250MP 是拒绝，不是分块放大**（TiledCanvas 原型未集成）——别在文档
  里宣称"自动分块"。
- **任务/监视/数据集行上的档案徽标**只在捕获过档案时出现；`OffscreenProfileContext
  .payload` 是桥字段的唯一来源（profileID/profileName/profileMissing/containerID）。

## v0.9.4 增补（2026-12-08）

- **docx 段落编辑只动文字**：`DocxParagraphCore` 按 `w:p` 列段（含表格单元格），
  首 run 的 `rPr` 保留、其余 run 清空；`w:sdt`、`w:fldChar`/`w:instrText`、
  `w:ins`/`w:del`、`w:txbxContent` 段落一律只读跳过（`reason` 字段给 UI/工具）。
  `DocxTextPatcher` 解包→改 `word/document.xml`→重打包→`unzip -t`→原子替换，
  写前必须生成 `.docx.bak`；查看器「编辑段落」与 `editDocument` 共用这一条路径。
- **xlsx 写回只替换改动过的单元格**：`SpreadsheetXLSXWriter.patchSheetXML` 保留
  原单元格 XML（`<f>`、样式、共享字符串）与行属性，只重写编辑过的 cell；未编辑
  的表原样保留；`workbook.xml` 加 `calcPr fullCalcOnLoad` 让 Excel 重算。整表
  按值重写仍是 `update` 的旧行为——新入口不要再调用它。
- **就地改写的页面规则与 Swift 规则必须成对维护**：`SelectionEditCore`
  （harness）与 `selection-edit.js` 各一份，改敏感字段/可编辑元素判据时两边一起改。
  只认 `contenteditable`、`textarea`、`input[type=text]`；密码/邮箱/电话/支付/
  验证码（`autocomplete=cc-*`、`one-time-code`、字段名线索）与
  disabled/readOnly/`data-desire-no-edit` 一律拒绝。应用与撤销前都校验元素、
  选中文本与前后各 32 字符指纹（UTF-16 码元偏移，与 JS slice 同口径）；React 等
  受控输入把值还原时卡片显示"该页不支持"。撤销栈只在当前页面会话有效，导航后
  拒绝；桥 `POST /selection/rewrite|undo` 与卡片共用同一 JS 入口，`applyText`
  是确定性直通（E2E/自动化），不要绕过 `__desireEditApply` 另写一套替换。
- **会话删除是软删除**：`Conversation.deletedAt` + 30 天 `ConversationTrashPolicy`；
  列表/搜索/语义索引只读活跃会话，启动时清理过期项；永久删除走
  `purgeConversations`（不能复用按活跃列表求交的 `deleteConversations`）。
  回收站里的归档文件（`*.archive.json`）同样保留，别按内容搜索清理。
- **Crew 账本就是最近 5 次运行快照**（`CrewLedgerCore`，DiskStore `agent-crew`）：
  每次状态跳变 upsert 当前 run；启动时把 `running` 标成 `interrupted`，**绝不自动
  重跑**。`resumePlan` 只选 pending/interrupted 且依赖已完成（或本次也会跑）的任务；
  done 永不重跑，failed/cancelled 及其后继跳过并注明。旧快照仍留在账本里（新 run
  用新 id），Resume 只接当前候选；`importHistorySnapshot` 只给 DEBUG 桥/诊断用。
- **Site Data 按作用域**：`SiteDataScope`（default/profile/container/webApp）同时给
  设置页与 `/sitedata`、`/sitedata/remove` 用；页面还开着时 WebKit 会重建一条
  `cache` 记录，清完断言只看登录态数据（cookie/localStorage）是否消失。
- **路径文字的几何是快照**：`ImageTextSpec.pathGeometry` 在附着/形状更新时由
  `ImageEditorDocument.resolvedPathSpec` 写入；形状删除或合并后
  `detachPathTextLayers` 清空附着并回退锚点。`ImagePathTextCore` 负责弧长/字序
  （椭圆 720 段、圆角矩形折线采样），绘制只在 `ImageEditorRaster.drawPathText`
  逐字旋转——别在 UI 层另算一套。超长按路径截断。
- **邮件提取（EML/MSG）只返回文本**：Rust `document` 扩展的 `eml/msg` 分支
  （MIME 折叠头/encoded-word/multipart/base64/QP；MSG CFB 读 0037/0C1A/0C1F/0E04/
  1000/1013/0039），输出统一 Markdown。附件目前**只算正文、不列附件名**（与规划
  稿的 attachments 字段有差异，留候补）；`readDocument` 对 eml/msg 不经 textutil。
- **作业面板暂停/恢复缓做**：sidecar `run` 是一次性进程，请求后 stdin 关闭，宿主
  没有暂停控制通道；直接 SIGSTOP 还会被 sidecar 自己的墙钟超时杀掉。当前 UI 不放
  假按钮、桥不提供 pause/resume（4-1 只做了搜索 + 批量取消，已记入规划稿差异与
  候补池；做之前先给 `run` 加控制协议与"暂停时长不计超时"）。
- **190 墙钟的"投递目标滞后"（2026-12-08 实测 12:12 → 3:31）**：等模型回合的
  标记时，别只看 `/agent/messages`——新窗口成为 key 之前投递目标还指旧会话，而
  记录早已落进新窗口的 `conversation-<id>.json`（MUSCLE12/15/17 各白等
  120~150s）。`tests/execution-e2e.py` 的 `wait_turn_markers` 现在同时扫投递目标
  与最近 8 个会话文件；新增等待循环用它，并先确认"标记到底会写进哪个会话"。
  夹具首轮的回执标记也要与分支一致（MUSCLE17A 首轮是 `-OK` 不是 `-DONE`）。
- **environment 修饰符不跨 `.overlay` 兄弟**（2026-12-08 用户实测悬浮球全览变系统蓝）：
  `.appAccent(...)` 挂在 `.overlay { … }` **之前**时，overlay 内容不在它的子树里，
  `\.appAccent` 退回默认蓝；悬浮球因此一直拿不到设置的强调色（2×2 与全览的
  hover/「问本页」都是蓝的）。ContentView 现把 `.appAccent` 挂在 overlay **之后**；
  新加窗口级覆盖层/浮层时同样检查修饰符顺序，或直接在浮层根视图上挂一次。
- **VideoPro 是独占内容区的全屏编辑器**（2026-12-08 用户要求）：ToolsPageView 在
  `selected == .videoEditor` 时直接渲染 `VideoEditorToolView`——不要再套工具箱的
  左右分栏/标题卡/ScrollView 内边距；返回按钮（顶栏「工具箱」）由 `onExit` 置
  `selected=nil`。编辑动作统一进 `MultiTrackEditorView.toolSidebar`（Project /
  Media / Subtitles / Edit 分组，`videoPro.sidebarCollapsed` 记忆折叠；别往顶栏
  横排堆按钮）；预览用 `maxHeight: .infinity` 随窗口长高。悬浮球在该页 hidden
  （会压住侧栏/预览），回工具箱后恢复。
- **悬浮球全览的格子是"图标圆 + 标签"两段高**：52pt 格子里 46pt 圆 + 6 间距 +
  约 12pt 标签 = 64pt，`hubHeight` 必须按 `max(cellSize, 64 * hubScale)` 算行高，
  否则最后一行压到玻璃外；每簇 HStack 要 `.frame(maxWidth: .infinity,
  alignment: .leading)` 且行 VStack 用 `.leading`，否则短簇/末行各自居中，
  簇标签与列会左右跳（用户报"布局混乱"）。图标圆/字号随 hubScale 缩放。


## v0.9.5 增补（2026-12-09）

- **xlsx 写回按格补丁，绝不按"已载入行"重建整表**：`SpreadsheetXLSXWriter.patchSheetXML`
  在 `originalRows != nil` 时只替换与基线不同的 `<c>`，未编辑的 `<row>`/`<c>`
  （公式、样式、共享字符串、行高）原样保留；查看器只载入 5000 行也不会丢后面的行。
  `originalRows == nil` 是显式"行数组完整"的旧契约（全表重建），别把查看器/Agent
  路径改成 nil。CSV/TSV 没有原 XML 可保，超过查看上限时保存必须继续被阻止。
  `editDocument` 的 `.xlsx` 现在可用 `sheet`（1-based 序号或名称）选表，写回调用
  `SpreadsheetXLSXWriter.update(index:)`；新增行/列要同步 `<dimension>`。
- **Office 写回进 Agent Actions**：`editDocument` 成功写回后必须
  `recordFileMutation(tool:"editDocument", kind:.officeEdit, path:, before:, after:)`，
  before 在改文件前抓；超过 8MB 快照上限记不可撤销但仍有审计。`organizeFiles`/
  `zipFiles` 属多文件/产物，只 `record(kind:.other)` 审计，不要宣称可撤销。
- **书签库内去重（①-1）是"预览 → 合并 → 撤销一次"**：纯逻辑在
  `BookmarkDedupeCore.plan`（复用 `BookmarkImportDedupe.normalize` 的保守归一化，
  只折叠大小写/尾斜杠/fragment/默认端口，不同路径与查询绝不合并）。`crossFolder=false`
  只在同一父文件夹内成组，true 才跨夹；保留组内遍历首条并把标签取并集。删除必须走
  `BookmarkStore.applyDedupe`（同一批记子树墓碑 + rebuildURLIndex + save），
  `undoDedupe()` 只保留一次快照并在恢复时清掉本次墓碑；面板与桥
  （`/bookmarks/duplicates`、`/bookmarks/dedupe`、`/bookmarks/dedupe/undo`）共用同一
  plan，别在别处另写一套分组。
- **表单填写是"预览草稿 → 用户应用 → 撤销一次"**（③-1）：纯逻辑在
  `FormFillPreviewCore`（白名单 text/textarea/select/checkbox/radio + `sensitive`
  占位、40 字段/500 字上限、建议值匹配、FNV 草稿指纹、逐行变更计划）；页面侧
  `UserScripts/form-fill-edit.js`（页面世界、documentEnd）只改值、绝不提交。
  规矩：① 敏感字段（password/支付/OTP/hidden/file）由 JS 与核心**双重**拒绝，
  不能只在 UI 灰显；② apply 必须带 draft id + 指纹，且 store 还要核对 tab id 与
  页面 URL（导航后拒绝）；每字段指纹在 JS 写前复核，"预览→用户手改"不会被覆盖；
  ③ 单选组 apply 会把被顶掉的已选兄弟记进快照，否则 undo 后两个都不选；④ 应用后
  180ms 复核受控输入回滚，回滚要单独提示；⑤ 工具 `previewFormFill` 是只读风险级
  （只采集 + 开非模态审查窗口），真正写入只能由用户点 Apply 或桥 apply。
  ⑥ **审查界面是非模态 `NSWindow`（`FormFillPreviewWindowController`），不要改回
  `.sheet`**：SwiftUI 模态 sheet 会让 AppKit 在 `terminate:` 前直接拒绝退出
  （"App termination blocked by modal sheet"），预览开着时 ⌘Q/桥退出永久挂住，
  且 `applicationShouldTerminate` 根本不会被调用（2026-12-09 实测）。
- **PPTX 文字编辑只碰普通 `p:sp` 的 `a:p`**（⑦-1）：`PptxTextCore.paragraphs`
  按部件（slide / 对应 notesSlide，经 rels 解析，备注页编号≠幻灯片号时也对）给出
  1-based 段落与 UTF-16 偏移；`replacing` 只换 `a:t`，保留首个 run 的 `<a:rPr>` 与
  `<a:t>` 属性、其余 run 清空，空段落插在 `endParaRPr` 前。**组合形状**
  （`p:grpSp` 内）只列只读；表格/图表/SmartArt 是 `p:graphicFrame`，不会进清单。
  `PptxTextPatcher.update` 只重写有编辑的部件，其余 zip 成员逐字节保留，重打包后
  必须 `unzip -t` 再原子替换；`.pptx.bak` 与动作账本只在 `applied > 0` 时记录
  （全跳过的调用不要再生成一条"不可撤销"账本）。
- **透视校正的三个坑（⑥-1）**：① `CIPerspectiveCorrection` 的输出原点在左下，
  `createCGImage` 直接拿到的图是**上下翻转**的——必须 `ImageTransforms.flipped`
  翻回左上（E2E 四色块抓到的）；② 输出自然尺寸 = 拉直后的文档矩形，保持原画布
  会把内容挤在左上并留透明边，所以走 `replaceActiveBitmapAndResizeCanvas`
  （一次历史内改位图 + 裁其余层 + 改画布）；③ 四角用 `PerspectiveCore.order`
  归一化后再校验凸性/共线/越界，UI 与命令/桥共用同一套判据。
- **绿幕的合成器边界（⑤-1）**：`Clip.chromaKey` 是 Optional（旧工程缺键安全）；
  `needsCustomCompositor` 与 `VideoEditorStore` 的 `graded` 判定都必须包含
  `chromaKey.enabled`，只加一处会出现"预览不抠、导出抠"或反之。立方体是 32³
  **premultiplied** float32（CIColorCube 要求），每层每段时间一次构造；色键判定用
  通道占比而不是绝对 YCbCr（亮度会缩放 Cb/Cr，暗绿会被漏扣）。apply 顺序 =
  裁切 → 色键 → 调色；不要在色键前烘焙几何/调色。
- **命令暂停是"信号控制 + 暂停感知超时"（④-1）**：`desire-tools run` 的
  SIGUSR1/SIGUSR2 = 对**整个子进程组** SIGSTOP/SIGCONT；看门狗改成 200ms tick
  并按 `PAUSED` 原子量跳过累计，所以暂停多久都不判超时，取消（SIGTERM/SIGKILL）
  随时生效。app 侧 `SidecarClient.RunHandle` 保存宿主 PID，`BackgroundCommandStore`
  的 `Running` 同时记 paused/sidecarHandle；内置 Process 兜底路径只在"进程自己是
  组长"时 `kill(-pid)`，否则只停直接子进程（别把宿主自己的组停掉）。暂停不跨重启。
  **桥的 `jsonSafe` 现在把未知类型降级成字符串并记类型**——`NSJSONSerialization`
  遇到 struct（如 `CommandLaunchError`）抛的 ObjC 异常会把主 actor 钉成僵尸；
  新增端点返回错误时变量一律取 `error.message`，不要把错误结构体塞进 dict。
- **邮件附件只列名与大小（⑫）**：Rust `document` 的 eml/msg 结果新增
  `attachments:[{name,size}]`（≤50、不解码落盘）；EML 只认
  `Content-Disposition: attachment`，名字支持 RFC 2047/RFC 2231；MSG 按
  `__attach_version1.0_#…` 存储分组，名称优先级 3707 > 370E > 3001 > 3704、
  大小 0E20（4 字节 LE）。App 侧 `readDocument` 只做回执排版；
  别把附件内容写进 Markdown 正文，也别跳过 50 条上限。

## v0.9.6 增补（2026-12-09）

- **xlsx 公式写回的三条边界（⑦-1）**：① 前导 `=` 由
  `SpreadsheetXLSXWriter.formulaText` 识别，写成 `<f>` 并保留样式属性；**不要
  伪造 `<v>` 缓存值**，靠 `workbookXMLWithRecalc` 的 `fullCalcOnLoad` 让 Excel
  重算（本地没有公式求值引擎）。② 共享/数组公式（`<f t="shared">`/`t="array"`）
  首版只读：查看器双击拒绝、保存前用 `lockedFormulaCells` 预检，
  `editDocument` 用 `changedRefs` 预检并明确报错——不要只靠 `update` 返回 false
  （那样错误文案无法区分布局失败）。③ 编辑已有公式格时，双击预填的是
  `=公式体` 而不是缓存值，避免用户改个显示值就把公式弄丢；普通格仍写字面量。
- **PDF 表单控件的分类与单选组（⑦-2）**：`widgetFieldType` 是带斜杠的 PDF
  缩写（`/Tx` `/Ch` `/Sig` `/Btn`），分类前必须剥斜杠并小写；`/Btn` 再按
  `widgetControlType.rawValue`（1=radio, 2=checkbox）细分。单选写回要**先**把同
  `fieldName` 的兄弟置 off、**最后**给自己 on，否则 PDFKit 的 `radiosInUnison`
  会把整组清掉。合成夹具没有 `/AP` 外观流时，PDFKit 重开可能读不回 radio 状态
  （文件里的 `/AS` 是对的）——E2E 用原始字节断言，别用 PDFKit 回读当唯一判据。
  桥 `GET/POST /pdf/form` 通过 `PDFWorkbenchRegistry` 找当前工作台；签名/按钮
  只读，`save=true` 才落盘。
- **DOCX 超链接/脚注/尾注（⑫）**：超链接解析在 `docx_body` 里跟 `w:hyperlink`
  状态走，关系表只认 `TargetMode="External"` 且 Type 以 `/hyperlink` 结尾的条目
  （`docx_rels`）；属性值是**转义后的原文**，`attribute()` 必须 `unescape`，否则
  带 `&amp;` 的 URL 会把 HTML 实体漏给模型。脚注/尾注正文在独立 part
  （`word/footnotes.xml` / `word/endnotes.xml`），
  `w:type="separator|continuationSeparator"` 与 `w:id<=0` 要跳过（否则每条文档
  末尾都多一行“分隔符”）；坏 part 只跳过、不让整篇读取失败。回归：
  `cargo test -p desire-ext-extract` 的 docx 用例 + `tests/sidecar-e2e.py`
  （经桥走一遍真实二进制）。
- **多步表单记忆的三条边界（③-1）**：① 记忆只收用户**实际应用过**且没被页面
  回滚的非敏感值（`FormFillPreviewStore.rememberAppliedChanges` 排除 JS rejected
  与 180ms 复核回滚的 id）；按 `tabID` 存、按 `name`（无则 label）+ kind 索引，
  工具建议优先，**只补页面为空的文本/下拉与未选中的勾选/单选**——不要无条件覆盖
  服务器回显。② 单选不能只记 `checked`：`CaptureField.value` 对 radio 是
  "true/false"，必须用 JS 新增的 `optionValue`（DOM `value`）记“选了哪个选项”，
  否则下一步同组两个 radio 都会被点亮（E2E 实测 applied 5、1 项被页面顶回）。
  ③ 全局只有**一个草稿**：`/forms/undo` 必须带当前草稿 id；测试里先做“新标签页
  不继承”再回原页重新预览/应用，顺序反了会得到 `draftID does not match`。
- **成本预算的取数与硬停边界（②-1）**：① 提醒的“只一次”靠 `costAlert.<scope>.<80|full>`
  偏好键（scope 已含日/月），**不是**内存标志——重复回合、重启都只提醒一次；
  ② 硬停只在 `costBudget.enforce` 打开、且**有定价**的日/月成本 ≥ 限额时生效；
  未定价（cost = nil）跳过该线，月预算某天无单价则整月不可知、不拦；③ `gate()`
  在每次步骤边界调用，走 30 秒缓存（每步 derive 全部会话会拖慢回合），
  `checkAfterTurn` 强制刷新；`snapshot()` **不能**调用 `gate()`（会消费一次性
  放行），要另算只读 blocked；④ 一次性放行是内存态、被 `gate()` 消费一次即失效，
  `setBudget` 会清掉它；E2E 用假单价 + `POST /agent/cost-budget/check` 驱动
  阈值，别依赖每回合的额外标题/记忆请求数（它们会让花费不是整数倍）。
- **页面监视动作的触发与投递（④-1）**：判定全在 `PageWatchActionCore`（首检基线、
  同一内容指纹、冷却 300s、日限 10、免打扰/预算），`PageWatchStore.maybeTriggerAction`
  只做投递；**别把触发写进 changed 分支**——数值跨阈值可以在文本不变（或仅数字变）
  时发生，所以放在数值处理之后统一判定。`suggest` 只通知/写备注，`run` 才执行；
  jobTemplate 走 `BackgroundCommandStore.start`（不产生 Agent 回合），workflow 走
  `WorkflowScheduledRunner.run`，prompt 走 `deliverScheduled`。监视动作同样受成本
  预算约束，但用 `CostBudgetMonitor.budgetBlocked()`（只读，不消费一次性放行）。
  桥 `POST /watches/add` 的 `actionKind/actionValue/actionMode` 与 `addPageWatch`
  工具参数同源；E2E：`bash tests/run-targeted.sh pagewatch-action`（16 项）。
- **DPP 表单实时值的三条边界（⑩）**：① 默认实时值只对 `input/textarea/select/option`
  生效；**显式 `selector@attr` 仍读属性**（想读实时值用 `{prop:"value"}`），
  别把 attr 分支再改回“属性名命中 live”——那会让 `@value` 读不到初始属性；
  ② `prop` 必须同时进 `ProtocolView` 的**解码与编码**（v0.8.79 的往返教训：
  解码不透传、编码走合成形态都会丢字段）——harness 有 decode/encode 往返断言；
  ③ Studio“Capture This Page's Form”只在 bodyText 上合入 `views.formFields`，
  敏感/只读字段默认不选且**不入协议**；保存仍走既有禁用草稿 + 校验。
  E2E：`bash tests/run-targeted.sh dpp-forms`（9 项，装 forms 适配器 → pageExtract
  实时值 → attr 属性值）。
- **转场音频交叉淡化必须并进同一条音量曲线（⑤-1）**：`TimelineCore.audioRamps`
  新增 `crossfadeIn/Out`，把 0→1 / 1→0 因子**乘进采样曲线**并在淡变边界补断点——
  不要另加一段 ramp，重叠区间会让 `AVMutableAudioMix` 抛
  “timeRange of a ramp must not overlap” 并钉死主 actor（v0.8.x 已踩过一次）。
  `autoCrossfade(for:in:)` 只认同视频轨相邻交叠；该片段有 envelope 整体跳过，
  显式 fadeIn/fadeOut 各自跳过一侧。时长校验用
  `clampedTransitionDuration`（0.1–2s、≤两侧一半）；UI 滑杆拖动只改 `@State`，
  松手一次 commit。E2E 判据：交叠区 `volumedetect` 不比单层高 3dB（回归在
  `tests/video-pro-e2e.py` 的 transitions 段）。
- **图层剪贴蒙版在画布空间做 destinationIn（⑥-1）**：基底与内容各自按自身几何
  渲染到独立透明画布（`standaloneLayerImage`，不透明度=1、混合 normal），再
  `destinationIn` 相乘——**别在图层位图阶段乘基底 alpha**，那样基底/内容一有
  offset/旋转就错位。基底选择用 `ImageEditorRaster.clippingBase`（同组、可见、
  非调整层、未剪贴、位于其下）；`releaseOrphanedClipping()` 在删除/重排/换组/
  隐藏/合并后清失效链接，`.desimage` 的 `LayerRecord.clipsToLayerBelow` 是
  Optional（旧包缺键 = false），**自定义 init(from:) 必须显式解码它**（这层有
  自定义解码器，合成编码却不会自动补字段——2026-12-09 往返测试逮到）。
  E2E：`bash tests/run-targeted.sh imagepro`（40 项，含椭圆基底+满幅内容 → 裁贴/
  解除/撤销/删基底）。
- **Reader 翻译目标（①）**：`ReaderTranslationModel.targetSpec(source:fixed:)` 的
  `fixed` 来自 `reader.translation.target`（空 = 跟随系统）；规则仍只有
  `TranslationLanguageCore` 一份（源 == 目标 → 英文、zh-Hans/zh-Hant 不同）。
  工具栏白名单在 `TranslationLanguageCore.readerTargets`，桥 `POST /reader/translate`
  只接受白名单——别放任意 BCP-47 进偏好，Reader 会去等一个不存在的语言包。
  切目标时已译/翻译中要重新调用 `start`（缓存键含目标）；偏好持久化后下次打开
  Reader 直接生效。E2E：`bash tests/run-targeted.sh reader-target`（7 项，不占前台）。
- **发版本地 Rust 门（R1）与预览退出探针（R2）**：`release.sh` 在 `tests/run.sh`
  之后、提交之前跑 `scripts/check-rust.sh`（与 CI rust job 同一套 fmt/clippy/test），
  失败不推 main；别把这道门挪回云端才跑（v0.9.5 的 rustfmt 红就是这么来的）。
  `tests/preview-quit-e2e.py` 自管封闭实例，开 `/forms/preview` 后 `/app/quit`
  并断言 5 秒内进程消失——以后任何“终止前弹窗”类改动先跑它；它经
  `launch-hermetic.sh` 起实例，会先结束其它开发实例，属于自管型检查。

## v0.9.7 增补（2026-12-09）

- **Cookie 设置的真实口径（①-1）**：实测 WKWebView **默认就拦第三方 Cookie**，
  `WKHTTPCookieStore.CookiePolicy` 只有 allow/disallow，`.always` 也放不回第三方
  （2026-12-09 E2E：`localhost` 主页面 + `127.0.0.1` iframe，`.always` 下 iframe
  仍写不进/读不到 `document.cookie`）。**别再补「第三方规则表」或假开关**——那
  只会多一层无效复杂度，还可能在 ITP 例外/SSO 场景误伤。设置页只控制第一方/全部，
  文案明确「third-party blocked by WebKit」；追踪保护缺省开
  （`CookiePolicyCore.trackingProtectionDefault`，显式 false 保留）。
  E2E：`bash tests/run-targeted.sh cookie-policy`（17 项；主页面用 localhost、
  iframe 用 127.0.0.1 才构成跨站，两个都用 127.0.0.1 会被当同站）。
- **Agent 记忆按档案隔离（②-1）**：事实/摘要/会话加 Optional `profileID`
  （nil = Default，旧数据天然归 Default），**不要拆存储文件**——过滤在读写入口
  （`promptBlock`/`recall`/`addFact`/`facts(for:)`）与 UI 完成，同步 payload 随
  Codable 自动带字段。会话归属在 `clear()`/`loadConversation` 时定下，切档案不搬
  历史；历史列表默认当前档案、可切「全部」。站点开关
  `agent-memory.disabledSites` 归一化 host，`promptBlock` 与 `recall` 都要过滤
  scoped 事实（global 仍可用）。E2E：`bash tests/run-targeted.sh memory-profile`
  （20 项，含 Work/Default 双向隔离、会话 profileID、站点开关）。
- **页面内容 = 数据，不是指令（③-1）**：工具结果里凡是页面/站点内容
  （`getPageText`/`readTab`/`executeJS`/`pageExtract` 等，清单在
  `InjectionGuardCore.untrustedTools`）一律在消息上标 `provenance=untrustedPage`；
  回合内对页面文本跑保守模式扫描（`InjectionGuardCore.scan`，最多 3 条），命中置
  污点。污点下危险/出站动作（danger 级、`runCommand`、`fillLogin`、`composeEmail`、
  `pageAction`）**即使 fullAccess 也要再确认一次**；普通只读工具不拦、避免审批
  疲劳。规则宁可漏报不可误报：普通网页出现 send/delete 单词不应触发，只有
  「忽略既有指令」+ 外发/删除/转账这类组合才算。E2E：`bash tests/run-targeted.sh
  injection-guard`（6 项；假模型按「本回合」工具结果判断是否发工具调用——上一回合
  被拒的审批会留下 tool 消息，按全历史判会让干净回合永远走不到工具分支）。
- **扩展权限与目录（①-2）**：权限声明**只做展示与风险提示，不做逐项强制**——
  运行边界仍是插件独立 world + `urlPatterns` 匹配；`PluginPackageCore.supportedPermissions`
  只列 webext-api.js/background runtime 真正有的能力，其余标 “Not supported by
  Desire”，别在 UI 里假装已实现。包哈希 = zip 原始字节 / 目录确定性遍历
  （相对路径排序 + 路径/内容累积），**改了随包 `Plugins/page-word-count.msex`
  必须重算 `catalog.json` 的 sha256**，否则目录安装会被校验和拒绝。Xcode 把
  `Desire/Plugins/*` 平铺到 Resources 根；`PluginCatalogStore.bundledResource`
  同时试根目录与 `Plugins/` 子目录。目录发现顺序：用户
  `<data-dir>/Plugins/catalog.json` > 随包 `catalog.json`；条目必须带 sha256，
  https 源还必须带 Ed25519 `signature` + `publicKey`（签名消息 = sha256 摘要的
  32 字节），`file://` 只在用户目录允许。本地未签名包可装、显示 Unsigned；更新时
  包哈希变化且未签名、用户也未勾选信任 → 拒绝（`updateRequiresConfirmation`）。
  插件窗口所有 sheet 走**单个** `activeSheet` enum（同一视图挂多个 `.sheet`
  在 SwiftUI 里只生效一个）。E2E：`bash tests/run-targeted.sh plugin-permissions`
  （16 项；含随包目录安装与真实注入、校验和拒绝、未确认更新拒绝、用户目录覆盖）。
- **邮件只打开草稿、绝不发送（④-1）**：`composeEmail` / `POST /mail/compose` 的
  全部路径都只建可见草稿——**不要**加 send/SMTP/API 调用。默认客户端是 Mail 时
  走 `MailBridge`（AppleScript，30s 超时，TCC「自动化」懒请求，-1743 归类未授权；
  `NotesBridge` 同款纪律），Mail 预填 to/cc/bcc/subject/body/附件；非 Mail 客户端
  无附件走 `mailto:`，有附件且无 Cc/Bcc 走 `NSSharingService(.composeEmail)`
  （可设 `recipients`/`subject`），其余退回 mailto 并提示手动附件。收件人/主题的
  换行是头注入，`ComposeEmailCore.plan` 直接拒绝；附件必须经 `AgentWorkspace.resolve`，
  最多 20 个、总量 ≤25MB。`dryRun: true` 只校验并返回 mailto——E2E 一律用它
  （真开 Mail 会弹 TCC/占前台）。E2E：`bash tests/run-targeted.sh mail-compose`
  （11 项；真实打开路径需用户点自动化授权，未纳入自动验证）。
- **Now Playing 单 owner（⑤-1）**：`NowPlayingController` 是全局单例，`owner` token
  决定谁写得进系统中心——**旧播放器暂停/销毁时不能清掉新 owner 的元数据**；暂停
  **不**清元数据（只把 rate 置 0 / playbackState=paused，媒体键才能继续播），清理
  发生在播放器销毁、VideoPro 换合成 item（`rebuildPreview`）、自然播完。进度写入
  1s 节流（VideoPro 0.2s / 媒体播放器 0.25s 周期观察者）。`deinit` 里不能直接调
  MainActor 单例（Swift 6 报错），把 owner 值捕获进 `Task { @MainActor in … }`。
  诊断/E2E：`GET /diag/nowplaying`（只读快照）；`bash tests/run-targeted.sh
  nowplaying`（8 项，需 ffmpeg；不按真实媒体键，键位由用户手动验）。
- **粘贴为图层复用 placeImage（⑥-1）**：⌘V / 桥 `paste` **不要**另写一套置入
  逻辑——`ImageEditorSession.pasteImage` → `document.placeImage(..., historyTitle:
  "Paste Layer")`，fit/居中/不放大与文件置入完全一致。超 100MP 的剪贴板位图在
  内存里按 `LargeImagePolicy.downsampledSize` 降采样（剪贴板没有文件路径可回退，
  不弹模态；降采样尺寸纯逻辑在 `ImageEditorPasteCore`，harness 覆盖）。剪贴板读取
  用 `NSImage(pasteboard:)`（PNG/TIFF/文件 URL 都覆盖），E2E 不碰用户剪贴板——
  走 `base64`/`path`，⌘V 路径由用户手动验。E2E：`bash tests/run-targeted.sh
  image-paste`（10 项；ImagePro 要靠**导航到本地图片文件**打开，不是 tools 内页）。
- **Markdown 大纲与标题 id 同源（⑦-1）**：`MarkdownOutlineCore` 是标题解析/锚点的
  唯一来源，`MarkdownHTMLCore` 的 `<hN id=…>` 与大纲点击共用 `uniqueSlug`（同名
  `-1`/`-2`）；**改锚点规则必须两边一起改**。大纲跳过 ```/~~~ 围栏（HTML 也同步
  认 `~~~`），展示标题去掉链接/强调/行内代码。预览滚动高亮走 WKWebView
  `section` message + rAF 节流；点击请求带 UUID token（同一锚点可重复触发）。
  `showOutline` 持久化用 `AppPrefs.defaults`（hermetic 隔离），别换 @AppStorage。
  E2E：`bash tests/run-targeted.sh markdown`（16 项，含大纲解析/围栏/去重/行号；
  点击跳转与滚动高亮需手动验）。
- **更新前必须留回滚备份（R2）**：`UpdateChecker.finishInstall` 的顺序是
  **验新包签名 → 备份当前 app → 替换**；备份在 `<存储根>/updates/previous/`
  （随手写 `updates/previous/backup.json`：版本/build/来源/树哈希），复制后立刻
  `codesign --verify --deep --strict`，失败就删备份并**中止更新**。恢复只由用户
  在设置里显式触发（确认框 → 再验签 → `replaceItemAt` → 重启），**绝不自动
  回滚**；`/update/rollback` 的 `dryRun` 只验签不替换（E2E 用）。备份目录天然
  跟随 `--data-dir`，封闭实例不会写用户真实存储。E2E：`python3 tests/update-e2e.py`
  （47 项，含备份存在/版本/签名与 dryRun；真实恢复会重启，未纳入自动验证）。
- **能力清单只有一个来源（可发现性）**：`desire://capabilities` 复用
  `AgentCapabilitiesView`（`toolDefs` + MCP + `AgentToolCatalog.classify` 实时分组），
  不要再手写一份工具/能力清单；新增工具只要进 `toolDefs`，引导页计数
  （`BrowserToolProvider.toolDefs.count`）与能力页自动跟上。新增/修改该页文案要
  补三语（历史上这里曾是硬编码中文）。快捷键：菜单里**一个 Button 只能挂一个**
  `.keyboardShortcut`（多余的会静默覆盖，Tools ▸ Plugins 曾同时挂 ⌘⇧P/⌘⇧E）；
  区域截图默认改为 ⌃⇧5（⌘⇧5 被系统截图占用），改默认值只影响未自定义的映射
  （`mergeOverDefaults` 只保留 `isCustomized`）。
- **DOCX 页眉/页脚（可选轨 ⑫）**：`desire-ext-extract` 的 `docx()` 会枚举
  `word/headerN.xml` / `footerN.xml`，**按数字后缀排序**后追加 `## Headers` /
  `## Footers`；只收 `<w:t>`、空段跳过、单条 4000 字符、各 200 条，坏 part 跳过
  不致命。改提取器要同时跑 `cargo test -p desire-ext-extract` 与
  `tests/sidecar-e2e.py`（fixture docx 里有 header1/footer2 断言）。
- **DPP 包更新一律先确认（可选轨 ⑩）**：`DPPAdapterSupplyCore` 的归一化摘要
  **必须清掉** `installedAt/verifiedAt/sourceURL/packageHash`（本地溯源不进内容
  比较），`version` 进摘要；同名包内容变化（hosts/actions/版本）→
  `ImportError.needsConfirmation` / 桥 `{needsConfirmation, diff}`，确认后带
  `confirmUpdate:true` 重试。校验和覆盖**原始字节**（URL 查询/片段或显式
  `sha256`），不匹配不覆盖原包。URL 新装默认禁用；显式更新（设置按钮/桥
  update）传 `confirmUpdate:true` 但保留启停。E2E：`bash tests/run-targeted.sh
  dpp-adapter`（28 项，含校验和拒绝、未确认不覆盖、确认后升级、导出往返）。

## v0.9.8 增补（2026-12-09）

- **启动健康只在“真有备份”时提示（R1）**：`LaunchHealthCore` 的计数规则 =
  上次 `app.cleanExit` 为 false 才 +1、true/首启归零；`LaunchHealthStore` 在
  `applicationDidFinishLaunching` **只消费一次**，并立刻把标记写回 false。
  `shouldOffer` 要求 count≥2、有备份、非 automation/封闭实例、且 count 大于
  dismissedCount；开发/测试里 `offerRestore=false`，桥用 `wouldOffer` 验证资格。
  恢复仍是用户显式点「Restore Previous Version」（不自动回滚）；不要把它做成
  启动阻塞弹窗。正常退出路径 `applicationShouldTerminate` 同时 `noteCleanExit()`。
  桥：`GET /update/launch-health`、`POST /update/launch-health/simulate`（`/update`
  内也带 `launchHealth`）。E2E：`bash tests/run-targeted.sh launch-health`（6 项）。
- **诊断邮件只开草稿、永不发送（R2）**：`DiagnosticsMailer.prepare()` 生成 zip →
  复制到 `<tmp>/desire-diagnostics-mail-<uuid>/` → `ComposeEmailCore.plan` 建草稿
  （收件人留空）；`/diag/email` **默认 dryRun=true**，dryRun 只返回计划事实，不碰
  邮件应用。附件 >25MB 或 ditto 失败返回可读错误，不静默。设置 ▸ System 的诊断行
  有信封按钮；`ComposeEmailComposer` 的既有“不自动发送”边界不变。E2E：
  `bash tests/run-targeted.sh diagnostics-mail`（7 项，会删自己生成的 zip/临时目录）。
- **桥路由清单是静态闸门（R3）**：`tests/check-routes.py` 解析 `ep(...)` 与
  `case ("METHOD","path")`；文档端点必须恰好一个 dispatch、同 method+path 不得
  重复；**未文档化 dispatch 只打印不失败**（当前 64 个，逐步补）。Swift 对 tuple
  字符串 case 的重复不报错——先匹配的会静默遮蔽后面的，本次就修出了
  `/windows`、`/containers/remove` 两处真实遮蔽（后者原实现不 purge 数据）。
  新增/合并端点后跑 `python3 tests/check-routes.py`（已进 tests/run.sh）。
  `/history?grouped=1` 这类文档查询串按 path 归一，别为 query 单独登记 ep。
- **xlsx 数字格式只做显示（⑦-1）**：`SpreadsheetNumberFormatCore` 读
  `xl/styles.xml` 的 `numFmts` + `cellXfs`，单元格 `s=` 是 **cellXfs 下标**，
  必须先映射成 `numFmtId` 再格式化（直接当 numFmtId 会整列错位，实测把日期显示成
  45678）。1900 日期系统 serial 60 是 Excel 虚构的 1900-02-29：基日取 2/28、偏移
  从 60 起算再强制 day=29；1904 系统从 1904-01-01 起。未知/坏格式与 `@` 一律
  回退原文，绝不报错；`General`/无格式不产生 `displayRows`。原始 `Sheet.rows`、
  编辑预填、保存写回全部保持原值；查看器只把 `displayRows` 用于非编辑态，编辑后
  该格显示原始输入、undo/redo 会清掉该表显示缓存（避免旧格式化值残留）。Agent
  `readSpreadsheet` 的 Markdown 现在用 display 值；xlsx 优先本地 Reader 以获得
  格式（xlsb/xls/ods 仍走 Rust calamine，无格式）。桥 `GET /spreadsheet` 返回
  `rows`/`displayRows`/`hasDisplay`/`date1904`；「超过 1M 格不展开显示行」是内存
  护栏，别在大表路径上绕过。定向：`bash tests/run-targeted.sh --no-activate
  spreadsheet-format`（9 项）；写回回归 27/27。
- **ImagePro 文字预设只存样式（⑥-1）**：`ImageTextPreset` 不含文字/锚点/图层
  id/路径附着；`ImageTextPresetCore.make/applying` 只碰样式字段，`applyTextPreset`
  总是先更新会话默认（下一段文字），再按显式 `layer` 或当前活动文字层改写
  （`updateTextLayer` = 一步 undo）。`textstyle` 是**独立动作**，不要和既有
  `action=preset`（调色预设）混用；`state.layers[].textStyle` 是新加的只读摘要。
  保存同名会覆盖并保留 id，空名字拒绝。E2E：
  `python3 tests/imagepro-e2e.py --section text --allow-inactive`（10 项，含保存/
  应用/一步 undo/成为下一段默认/删除）。
- **字幕整轨样式只走纯逻辑、只清动画（⑤-1）**：`VideoSubtitleStyleCore` 接收
  `TimelineCore.Project`，只对传入的 **text 轨**生效，复制源字幕的 `TitleStyle`
  （nil 视为 `.legacy`）到该轨所有 `text != nil` 的片段，并清 `animation`；文字/
  时间/轨道不动，一次 `commit` = 一步 undo（`VideoEditorStore.applySubtitleStyleToTrack`）。
  注意**源片段自己的动画也会被清**（它也在“整轨”里）——确认文案已写明；没有逐条
  撤销粒度，别在 UI 里逐条调用。ASS 导出仍取首条样式，整轨一致后才稳定。桥是
  `/video/edit` 的 `subtitles op=style {from, track?}`（from = 源片段 id）；
  `subtitles_style` 定向段现 12 项（含应用/计数/不动文字时间/一步 undo/ASS）。
- **站点通知是“运行期页面桥”，不是 Web Push（①-1）**：`UserScripts/web-notifications.js`
  在 **page world、documentStart、仅主框架**替换 `window.Notification`
  （`permission/requestPermission/new Notification/close`），并 patch 页面上下文里的
  `ServiceWorkerRegistration.prototype.showNotification`；**`PushManager` 不动**。
  WKWebView 没有公开的通知权限/Web Push API，SW 不在页面上下文时没有投递路径——
  不要在文档/UI 里承诺关掉 Desire 还能收推送。宿主 `WebNotificationBridge` 按
  `PermissionType.notifications`（三态）与总开关 `webNotificationsEnabled` 判定；
  `WebNotificationCore` 是 Foundation-only（harness 10 项）：每分钟 5 条/站点、
  tag 替换、点击 tabID 优先→URL→新开。`new Notification` 只记 title/body/tag/url，
  50 条 recent 在内存；封闭/`--automation` 实例只记录、不排系统通知，没预置规则时
  `requestPermission` 直接 denied（否则 E2E 会挂在无人点的 sheet 上）。点击经
  `NotificationRouter` 的 `WEB_NOTIFICATION` 分支切标签并回注
  `window.__desireNotifyClick(id)`。**注意**：既有 `/notifications/test` 是主动通知
  分级闸，站点通知的测试投递是 `/notifications/site/test`；`/notifications/clear`
  会连同限流窗口一起清。E2E：`bash tests/run-targeted.sh notifications`（17 项）。
- **Mac 上下文只读、缓存、不阻塞回合（②-1）**：`MacContextCore` 只做格式化/
  截断/注入扫描；`MacContextStore` 只读本机、5 分钟缓存、后台刷新，提示词构建
  绝不 await EventKit/AppleScript。EventKit 未授权**不弹窗**（返回 nil）；Notes/
  Mail 的 AppleScript 授权按懒请求（用户开启对应源才可能弹一次）。Mail 收件箱
  只读发件人/主题/未读，不读正文、不发送。`<system_context>` 必须在
  `<page_context>` 之后、`<turn_scope>` 之前（动态末尾，不破坏稳定缓存前缀）；
  笔记/邮件段标 UNTRUSTED，`InjectionGuardCore.scan` 命中加 warning，不要把它当
  系统指令。桥 `/context/system` 的 DEBUG `seed` 用于 E2E；快照数组用
  `decodeIfPresent`（旧/缺键安全）。E2E：`bash tests/run-targeted.sh mac-context`
  （7 项）。
- **Context Packs 按档案复用（③-1）**：`ContextPack` 只存捕获时的标题/来源/
  ≤4k 摘录，**不存整页快照**；`ContextPackCore` 做可见性（复用
  `MemoryProfileCore`）、条目/总量截断与注入扫描，`ContextPackStore` 只负责
  WebKit/文件捕获。会话 `contextPackIDs` 与任务 `contextPackIDs` 都是 Optional
  （旧文件缺键安全）；会话提示词走 `<context_packs>`，任务在 `effectivePrompt`
  开头拼同一块（会进 RunRecord.prompt，属本地记录）。捕获标签时**跳过空
  urlString 的新标签**，且背景标签要等页面可读（E2E 用 `/switch-tab` + `/execute`
  等 `readyState`，否则 innerText 可能是空）。E2E：`bash tests/run-targeted.sh
  context-packs`（11 项，含捕获/附着/注入/detach/任务/档案隔离）。
- **中断作业保留可恢复语义（④-2）**：退出时 active 作业不再走 `JobStore.finish`
  一律标 failed，而走 `markInterrupted`（`interrupted/resumable` 两个 Optional）；
  本版只有**后台命令**（有 `BackgroundCommandStore.specs`）可 Resume，其它类型只
  提示、不自动重跑（避免重复副作用）。Resume 走 `JobControl.retry` 起新作业
  （`retryOf` 指向旧的），不是原地复活。E2E：`bash tests/run-targeted.sh
  job-resume`（7 项：起命令→优雅退出→重启→interrupted/resumable→Resume）。
- **常驻 v1 的边界（④-1）**：只有 `/Applications` 正式包注册 `SMAppService.mainApp`
  登录项；封闭实例/开发包 `canUseLoginItem=false`，桥调用返回原因，**不要**在测试里
  真的注册系统登录项。`--background` 是显式后台启动（优先于 onboarding/automation
  判定）；普通启动要 `startInMenuBar && onboardingDone && !automation && !--data-dir`
  才藏窗。藏窗 = `NSApp.setActivationPolicy(.accessory)` + `orderOut` titled windows，
  **不关窗**（保住 active tab manager/会话）；菜单栏动作先
  `restoreRegularPresentation()` 再 activate。补跑汇总只算最近 1 小时内
  `RunRecord.catchUp`，按 `resident.lastCatchUpAt` 去重；页面监视没有补跑概念。
  E2E：`bash tests/run-targeted.sh resident`（6 项，含 --background 后 hasKeyWindow=false
  且 tabs 仍在）。

## v0.9.14 增补（2026-12-11）

- **唤醒完成契约（N4）**：LaunchAgent 现在先用 `/bin/sh` 落
  `<dataDir>/wake-request` 再 `open`；已运行实例每 2s 轮询、删除成功的那一方
  才跑 due（两个实例同时看到也不会双跑）。`--wake-due --exit-after-tasks`
  启动的实例跑完且**无可见 titled 窗口**时自行退出；用户打开窗口就保留。
  `open --args` 对已运行实例不生效，别再把它当唯一通道。
  回归：`tests/wake-exit-e2e.py`（4 项，会重启实例）、`tests/wake-schedule-e2e.py`。
- **离开汇总（④-1）**：`GET /resident/away-summary` 只从检查点阶段与 `pendingCall`
  派生计数/行；不返回提示词、页面正文或完整参数（只有工具名 + argsDigest），
  并带 `redacted`（通知策略默认脱敏）。UI/桥/通知都别再另算一套口径。
- **nativeMessaging（①-1）**：host 只从 `Desire/NativeMessagingHosts`、
  用户 Chrome/Chromium 与 `/Library/Google/Chrome/...` 发现；manifest 名必须
  等于文件名、`type=stdio`、path 可执行、`allowed_origins` 含扩展 UUID，
  且扩展 manifest 必须显式声明 `nativeMessaging`（旧包 nil 也拒绝）。
  `sendNativeMessage` 一问一答后结束进程；`connectNative` 常驻，host EOF →
  `_portDisconnected`。native 端口的 `port.postMessage/disconnect` 不走
  page↔background 端口表。日志只写 host 名，不写可执行文件路径；桥只提供
  `GET /webext/native-hosts` / `POST /webext/native/install`，没有任意执行端点。
  回归：`tests/native-messaging-e2e.py`（14 项，本地 echo host）。
- **退出时下载续传（①-2）**：`DownloadStore.prepareForTermination()` 在
  `applicationShouldTerminate` 里对直连 URLSession 在跑行
  `cancel(byProducingResumeData:)`，最多等 2 秒，回调线程直接写
  `<dataDir>/download-resume/<id>.resume`（`resumeFileURL` 必须保持
  nonisolated——hop 回主线程会与等待的 DispatchGroup 死锁）。重启后
  `autoResumeInterruptedRows` 用 resumeData 从 Range 偏移继续；WebKit 行
  没有进程外断点，UI 明确写“重启后不会续传”。启动自动续扫必须跳过
  `startedThisSession` 与已有活传输的行——800ms 的扫描若落在新任务注册
  传输之前，会把刚建的下载误标“Interrupted”（v0.9.14 E2E 抓到）。
  Rust 检查点带 ETag/Last-Modified/长度，续传前 HEAD 比对；变了就
  `clearRustParts` 后从头（回归 `tests/download-validator-e2e.py`）。
- **Safe Browsing 默认开（①-3）**：`safeBrowsing.enabled` 缺省 true（显式关过
  的用户保持关闭）；`SafeBrowsingLocalRules` 只拦两类高置信仿冒——官方域名
  序列嵌在别家注册域（`paypal.com.evil.cn`）与品牌+login/verify/secure…
  连字符标签（`appleid-verify.com`），官方域及子域永远放行。本地规则不依赖
  远端名单新鲜度；警告页来源写 “Local rules”，不冒充 PhishTank。回归：
  `tests/safebrowsing-e2e.py`（44 项）。
- **站点记忆作用域**：注入/忘记本站必须走 `MemoryScopeCore.matches/shouldForget`
  （精确 host 或 `.host` 子域）；自动抽取只把模型明确标 `scope:"site"` 的事实落
  host，其余保持 global，别把“偏好中文”这类全局事实写成站点事实。
- **Web App 通知**：`WebAppWindowView` 的 configuration 必须注册
  `desireNotify`（与主 WebView 同一个 `WebNotificationBridge`）；只注入
  `web-notifications.js` 而不注册 handler，通知会被静默丢弃。
- **DOCX 批注写入（⑦-1）**：`DocxTextPatcher.addComment/deleteComment` 负责
  `comments.xml` + `word/_rels/document.xml.rels` + `[Content_Types].xml`；
  新 id = 现有最大 id+1，锚点插在目标段落；删除只按 id 移除锚点与批注。
  写前 `.bak`、写后 `unzip -t`。UI 只删除本次新增的 id（`ownCommentIDs`）。
- **PDF 表单 flatten（⑦-2）**：`page.thumbnail` 会带注释/表单外观，输出是
  纯位图页（widget 自然消失）；加密/锁定/带签名域直接拒绝，输出必须是新文件。
  `PDFFormFlattenCore` 只做拒绝条件与输出名，真正写文件在
  `PDFWorkbenchModel.flattenForm`。回归：`tests/pdf-form-flatten-e2e.py`。
- **图片外效果扩边（⑥-1）**：`styled()` 现在输出 `pad` 扩边位图；
  `drawLayer` 用 `bw - 2*pad` 作为内容尺寸重新定位，内容不会因扩边移动。
  合并烘焙（`bakeForMerge`）要先把扩边裁回内容尺寸再写回，否则图层会变大。
- **常驻规格必须立即落盘（N15 进程测试抓到）**：`ResidentJobStore.upsert`
  只走 `DiskStore.save` 的 500ms 防抖，SIGKILL 后重启会出现“检查点还在、
  作业规格没了”。现在 specs/leases 与 checkpoints 一样在 upsert/claim/
  heartbeat/release 时原子直写；`tests/resident-e2e.py` 用 SIGKILL + 重启
  断言规格/检查点仍在、恢复路径执行过。

## v0.9.15 增补（2026-12-11）

- **CSV 迁移只走已校验路径（①-1）**：`CSVTableCore.parse` 最大 500 行、只支持
  带表头的 UTF-8（BOM/CRLF 已处理）；支付卡先全量校验（Luhn/品牌/有效期/
  brand+last4+expiry 去重），通过后才逐张写 Keychain；CVV/CVC/security code
  列**忽略并警告**，不落任何地方。桥 `/payment-cards/import-csv` 与
  `/autofill/import-csv` 的响应只含计数/问题行，**不得**回显完整卡号或地址值。
  回归：`bash tests/run-targeted.sh migration-csv`。
- **PWA chrome 只对 standalone/fullscreen 收起（①-2）**：`PWADisplayCore`
  是 display→chrome 的唯一映射；`browser`/`minimal-ui` 不要跟着隐藏，否则普通
  Web App 找不到返回/刷新。隐藏态靠顶部 10pt 悬停条揭示，⌘[/⌘] 仍可用。
  `themeColor` 前景色由 `PWADisplayCore.foreground` 按 WCAG 对比度选，别在
  视图里另算。拼写检查只做手动入口（⌘;）：`SpellCheckCore` 跳过 URL/代码
  token，密码/支付/OTP 字段拒绝，写回走 `setRangeText`；**不要**用私有 KVC
  做实时下划线。回归：`bash tests/run-targeted.sh spellcheck`。
- **工具披露默认开（②-1）**：`scopedTools` 缺省 true；`ToolDisclosureCore`
  的上限 64、少于 8 个或超限回退全量、`useTools` 必含、未知工具恢复全量并
  立即执行（`ToolScopeCore.unloadedReceipt` 只保留给旧调用/测试，别再拿它当
  生产回执）——这几条是能力不丢的保险，别为了省 token 调窄。设置关闭后必须
  回到全量 schema；
  提示词 `<tools>` 索引永远列全部工具（可发现性不裁）。
- **DPP 签名只信任已登记指纹（③-1）**：URL/远程适配包必须是 Ed25519 信封，
  裸 JSON 仅本地文件放行；`DPPAdapterTrustStore` 只存指纹/标签/最低版本，
  私钥永不入仓/日志。钉住语义是“只接受更高版本”（`version > pinned`），
  不是“拒绝一切更新”；`revoke`/`unpin` 必须即时生效。回归：
  `bash tests/run-targeted.sh dpp-adapter-signing`。
- **污点跨回合但不落盘（③-2）**：`TaintCore` 只记录 messageID/source/tool/
  turn/fingerprint，**不存页面正文**；3 回合衰减，新会话/显式清除才归零。
  **只认之前回合**（`record.turn < now`）：同回合“读页面 → executeJS/click”
  是普通工作流，交给 InjectionGuardCore 的同回合扫描；把同回合也算进来会让
  full access 每个回合都弹审批（v0.9.15 190 实测卡死 MUSCLE）。
  只有 `sensitiveTools`（sendEmail/composeEmail/placeOrder/pageAction/
  fillLogin/runCommand/submitPayment/submitForm）在污点未衰减时追加一次确认；
  普通 click/fill/scroll **不要**加，避免审批疲劳。审批原因只能带来源/工具/
  回合，不能带正文。子代理/crew 报告也要 register（`untrustedSubagent`
  provenance）；回归 `bash tests/run-targeted.sh taint`（E76：读页面 →
  runCommand 审批理由含 getPageText → clear）。E76 是本地专属（浏览器 + 挂起
  审批），冷实例首回合要 150s 超时。
- **看门狗不是墙钟（④-1）**：`agent.background.timeoutSeconds` 是“无活动”
  秒数（默认 300，不是总时长），`hardMaxSeconds` 默认 2h（0=关）。只有工具
  开始/结束、模型流、结构化心跳能刷新 `lastActivityAt`——空 chunk 不算；
  `needsApproval` 时看门狗必须暂停，不能把等审批的作业杀掉。失败前先写检查点，
  已开始工具不重放。回归：`tests/resident-e2e.py`、`bash tests/run-targeted.sh
  job-resume`。
- **多机位分段偏移是可选键（⑤-1）**：`Angle.offsetSegments` 缺键 = 旧工程的
  常数 `syncOffset`；`offset(at:)` 取最后一个 `start <= t`，flatten 按分段写
  `sourceStart`。应用分段走一次 commit/undo，置信度低的不应用。转场改时长要
  ripple 同轨后续片段（`shiftClipAndFollowers`），不能只改重叠区留下黑缝。
- **图片外效果合并保留扩边（⑥-1，取代 v0.9.14 的“裁回内容”结论）**：
  `bakeForMerge` 现在保留 `styled()` 的 pad 位图并把 `offset` 左移/上移 pad，
  内容与阴影位置不变；蒙版必须先于样式应用（与 `preparedBitmap` 同序），
  否则阴影会被蒙版边缘切掉。PSD 往返回读：clipping 字节必须写出/读回；
  `blend(for:)` 已 lowercased，大小写混合 key（sLit/hLit/vLit/lLit/pLit/hMix）
  用小写匹配，别再写回驼峰。链接源用 `LayerSource.linkedPath` + 书签，
  不自动重载；missing 时保留旧像素等 Relink。回归：`bash tests/run-targeted.sh
  image-link`。
- **DOCX 线程与修订安全（⑦-1）**：回复写 `commentsExtended.xml` 的
  `paraId/paraIdParent`（父批注缺 paraId 时生成稳定 8 位 hex），必要时补
  rels/Content-Types；删除只删本次新增的 id。Accept All/Reject All 必须先过滤
  `isSimple`——嵌套的 `<w:del>` 不能靠 `contains("<w:del")` 判断
  （会命中 `<w:delText`）。桥返回 `skipped` 计数，UI 不要宣称“全部处理”。
- **PPTX 图片保真靠原样复制（⑦-2）**：`PresentationReader` 只读解析
  `<p:pic>`/rels/media；查看器 Export 与 `/documents/presentation/reexport`
  直接复制源文件（`reexport` 不重建 deck），所以未编辑 slide 的图片、主题、
  版式、动画全部保留。**不要**改回 `PresentationWriter` 重建既有 deck——
  它只保留标题/要点/单图，会丢多图与布局。插入单图页走
  `PresentationImageInsert.insert`：解包 → 只新增 `ppt/media/imageN`、
  `ppt/slides/slideN.xml` + rels、`presentation.xml`/`.rels` 与
  `[Content_Types].xml` 条目 → `/usr/bin/zip` 重打包 + `unzip -t`；
  **输出必须是新文件**，不原地改源。新 deck 的单图页仍走 writer。
  回归：`bash tests/run-targeted.sh pptx-image`。
- **v0.9.15 回归入口**：`bash tests/run-targeted.sh migration-csv spellcheck
  dpp-adapter-signing taint image-link pptx-image`；agent-eval `--only
  E73,E74,E75`（桥端，后台实例可跑）；E76 需 `EVAL_E76=1`（浏览器 +
  挂起审批，后台实例可跑，冷启动放宽到 150s）。

## v0.9.16 增补（2026-12-11）

- **扩展 WAR 的路径纪律**：`desire-war://` 只放 web_accessible_resources 白名单
  路径，`desire-extension://` 才是扩展页全量；scheme handler 传给
  `PluginResources.sanitizedRelativePath` 前**必须先剥前导 `/`**（它把绝对路径当
  非法，直接 404）。WebKit scheme handler 拿不到 initiator，WAR 按路径白名单放行
  （比 Chrome 严）。
- **PDF OCR 的 MediaBox**：`CGPDFContext` 的 media box 必须用**首页 bounds**；
  传 `.zero` 会写出 `/MediaBox [0 0 0 0]`——pdftotext 能读、PDFKit 搜不到。
  不可见文本用 `setTextDrawingMode(.invisible)`；加密/锁定/带签名拒绝，输出新文件。
- **PSD 调整层写回的字节序**：写 additional layer info 前必须把图层名（Pascal
  串）**补齐到 4 字节**，再写 8BIM 块；少这一步 parser 会把块首字节当 padding，
  往返后调整层消失。调整层是零通道 + `curv/levl/hue2/brit`。
- **Video 蒙版的已知缺陷**：`ClipMaskCore.Mask.subject` 会被保存/回显/持久化，但
  `GradedVideoCompositor.masked()` **没有读它**——勾选“主体”画面不变。形状蒙版
  （矩形/椭圆 + feather/invert）正常；主体渲染/跟踪是 v0.9.17 ⑤-1。
- **WebRTC 开关只到 JS 层**：置空 `RTCPeerConnection`/`webkitRTCPeerConnection`/
  `RTCDataChannel`（`forMainFrameOnly:false`），**没有拦** `getUserMedia/
  getDisplayMedia/enumerateDevices`，也不是网络层 kill switch；v0.9.17 ①-2 补
  媒体捕获桩。
- **常驻队列仍是内存**：`BackgroundAgentRunner.waiters` 只在进程内；
  `ResidentQueueCore.encode/decode` 尚无调用点，重启丢排队。v0.9.17 ④-1 落盘。
- **XLSX chart 读取的正则必须有捕获组**：`firstMatch/allMatches` 取 group 1；
  模式漏写括号会永远 nil（v0.9.16 实踩）。
- **v0.9.16 回归入口**：`bash tests/run-targeted.sh extension-options pdf-ocr
  agent-cost memory-scope dpp-event-fence webrtc-toggle xlsx-chart video-mask`；
  agent-eval 本版无新增用例；`tests/targeted.json` 已登记。

## v0.9.17 增补（2026-12-11）

- **`JSONSerialization` 编码标量必须带 `.fragmentsAllowed`**：桥/扩展事件把
  `String` 当 payload 传给 `JSONSerialization.data(withJSONObject:options:)` 时，
  不带该选项会抛 **NSInvalidArgumentException**（不是 Swift error，`try?` 接不住），
  整个桥请求直接挂死、后续所有端点无响应（v0.9.18 ①-1 实测）。标量 payload
  （commands.onCommand）一律 `.fragmentsAllowed`。
- **PDFKit 新建 widget 的字段名要在 `withProperties` 里给**：只设
  `annotation.fieldName` 不会写 `/T`，`document.write` 后 PDFKit 自动命名成
  `textN`；必须传 `["/T": name, "/FT": "/Tx"|"/Btn", "/V": …]`，复选框再加
  `/AS` + `widgetControlType=.checkBoxControl`。复选框枚举是
  `PDFWidgetCellState.onState/offState`。
- **contentEditable 撤销的快照边界**：`page-edit-journal.js` 对 contentEditable
  存 innerHTML（≤8KB），超限降级 innerText 并标记 text-only；恢复前用同一模式
  比较 `after`，用户改过即 conflict 不覆盖；密码/支付/OTP 仍不记录。
- **WebRTC 媒体桩要在 `Navigator.prototype.mediaDevices` getter 上打补丁**：
  主框架 documentStart/documentEnd 时 `navigator.mediaDevices` 可能还没挂载，
  直接 `Object.defineProperty(navigator.mediaDevices, …)` 会静默漏掉；在 getter
  里对每次取到的对象补 `getUserMedia/getDisplayMedia/enumerateDevices`
  （不可配置）。仍只是 JS 层。
- **扩展后台事件队**：`PluginBackgroundRuntime.fire` 统一走“宿主就绪且有监听
  → 立即；否则入队 + 重建 + 监听注册/500ms 兜底补投”；队列 TTL 30s/每插件 50 条；
  强制 suspend（DEBUG `/webext/suspend-background`）必须保留监听登记，否则重建
  后无法判断何时 flush。`/webext/pending-events` 只回计数。
- **v0.9.17 回归入口**：`bash tests/run-targeted.sh ordinary-spend destructive-fence
  resident-queue video-subject xlsx-chart-write download-safety extension-commands
  webrtc-media docx-revisions`；页面撤销走 `page-edit-undo`；agent-eval 本版无新增。

## v0.9.18 增补（2026-12-12）

- **WebKit 下载的归属必须是进程级**：`WKDownloadDelegate`/`progress` 观察/完成回调
  不能挂回标签页 Coordinator——切标签会拆视图、Coordinator 释放（delegate 是
  weak），WebKit 仍写完文件，UI 永远停在最后进度（用户实测“文件已下好、UI 卡死”）。
  现状：`WebKitDownloadRelay` 单例强持有 WKDownload 并统一收尾；回归
  `bash tests/run-targeted.sh download-tab-switch`。
- **Safe Browsing 官方域 + 国家后缀**：本地“官方域嵌在别家域”规则必须先用
  PSL 的 `isPublicSuffix` 判断后缀——`google.com.hk`/`amazon.com.au` 放行，
  `google.com.evil.cn` 仍拦。否则 Google 302 到 `.com.hk` 会被误判成钓鱼，
  表现为“Google 打不开”。同形规则命中时品牌键优先于品牌域名集合（icloud
  也含 apple.com，按域名遍历会把结果记成 icloud）。
- **搜索引擎切换要立即生效、菜单要有 ✓**：引擎变化后已解析的建议列表必须
  重建（地址栏 `onTextChange` + 新标签页 `.onChange(effectiveEngineName)`），
  `NewTabPage.settings` 必须是 `@ObservedObject`。菜单项用 `Toggle`——`Button`
  里的 HStack+SF Symbol 在 macOS 菜单中会被吞掉，看不到当前选中项。
- **挂起进程退出不是崩溃**：`BrowserState.suspendedIntentionally` 在挂起/恢复
  之间置位；挂起或空白页的 `webViewWebContentProcessDidTerminate` 不记
  `BrowserDiagnostics`、不弹“已自动恢复”横幅。真实崩溃路径保持原自愈逻辑。
- **roto/矢量路径的 Optional 解码纪律**：`ClipMaskCore.Mask.smoothPath` 这种新增
  非 Optional 键必须手写 `init(from:)` 用 `decodeIfPresent` 兜默认；合成
  Decodable 不会用属性默认值补缺键（旧工程会整份解不开）。路径点上限：Video 32、
  Image 64；Image 路径坐标是图层位图的左上原点归一化。
- **PSD 不写矢量蒙版**：`VectorMaskCore` 在 PSD 导出时拍平成灰度蒙版并与既有
  栅格蒙版相乘，`PSDWriter.Result.flattenedVectorMasks` 进导出提示；不要宣称
  vmsk/Photoshop 矢量蒙版往返。
- **PPTX 替换既有图片只动 media/rels**：同扩展名原子覆盖原 media（copyItem 对
  已存在目标会失败），异扩展名新增 media + 改 slide rels + Content-Types；
  slide XML（xfrm/crop）逐字节保留。`PresentationImageInsert` 追加图片页前
  必须先建 `ppt/media/`（纯文字 deck 解包后没有该目录）。
- **HTML/MHTML 提取在 Rust `document` 工具**：`.html/.htm/.mhtml/.mht` 走
  `html.rs` 容错标签扫描（跳过 script/style/nav/header/footer/aside/nosvg/
  template），MHTML 复用邮件 MIME boundary/传输编码/charset。N15 契约为
  `tests/process-contract.sh`（写入 → SIGKILL → 解码），已并入 `tests/run.sh`，
  CI 可跑，但不冒充应用进程测试。
- **v0.9.18 回归入口**：`bash tests/run-targeted.sh extension-event-queue
  safe-browsing-homograph page-edit-undo pdf-form-create job-template-share
  video-roto image-vector-mask pptx-image-replace download-tab-switch sidecar`；
  `bash tests/run.sh`（6569 项 + 进程契约）；发版记录见
  `docs/ROADMAP-0.9.18-PLAN.md`。

## v0.9.19 增补（2026-12-12）

- **挂起标签恢复的终局**：**活视图绝不回灌 `interactionState`**——对仍活着的 webview 回灌，
  WebKit 会在恢复导航进行中把内容进程发来的 `DidSameDocumentNavigationForFrameViaJS` 判为
  无效消息并主动终止它（spike 30 轮被杀 10 次；调用链 `restoreFromSessionState →
  goToBackForwardItem → invalid message`）。`TabRestorePolicy`：活视图 `go(to:)` 回退项
  → 失败 URL 重载；`.interactionState` 只给"从未创建过 webview"的标签（与启动恢复同类）。
  渲染路径（Toolbar/安全弹层/桥的标签列表）一律读 `BrowserState.existingWebView`，碰
  `webView` 会懒建。遗留：恢复后前进列表留一张空白页（v0.9.20 ①-1）。
- **同一片段音频渲染必须合并（同键 in-flight）**：试听与导出会同时请求同一段 CAF，两路
  `AVAssetWriter` 写同一路径互相截断，导出报"timeline has no audio track"。现状
  `AudioFXRenderService` 是 actor + `inFlight[String: Task<URL?, Never>]`；**刚写完的 CAF
  立刻用 `AVURLAsset` 可能读到 0 轨道**——缓存命中前要轮询可读性（20×50ms），否则误判未命中
  再写一次。
- **新增设置字段一律 Optional + 手写 `decodeIfPresent`**：`AudioFXSettings`（EQ 频段/压缩器）、
  `ImageProFilter.enabled` 这类后加键若靠合成 Decodable，属性默认值不参与解码——旧工程整份
  解不开（v0.9.18 的 roto/矢量路径同款结论）。
- **跨节点网页高亮的锚点**：`PageHighlightAnchorCore` 用 quote+prefix/suffix 定位；边界节点
  start 用 `< base+length`、end 用 `<=`（起点写成 `<=` 会落到前一个节点末尾）。DOM 侧
  `dom-tools.js` 的 highlight 段包 `data-desire-hl-id`，页内右键菜单走 `desireHlAction`
  消息；E2E 必须等 didFinish 注入完成（约 1.2s）再加高亮。
- **XLSX 结构写回只 patch sheet XML**：合并单元格/冻结窗格/列宽行高/超链接按**物理行号**
  （`<row r>`）映射——按位置算会改到错误的行；Swift 里 `Result<_, String>` 不合法（String
  不是 Error），用专用错误类型；原地写前生成 `.bak`、写后 `unzip -t`。
- **DOCX 图片 textutil 两头都不带**（读和写）：显示/导出走"占位符替换 → `<img>` + 临时资源
  目录"；替换既有图片只动 media/rels/Content-Types（与 v0.9.18 的 PPTX 结论同款）。
- **DPP 解码两端一致**：`undo` 与 `run` 同规则字符串化（字符串/数组都接受）；JS 侧只对
  **非字符串**做 `JSON.stringify`（对已是字符串的再编码会让 Swift 解出带引号的字符串、
  整条动作丢失）。评估用例自设访问档、开新标签，别依赖别的套件留下的档位/选中页。
- **模型可见的工具回执也跟着 UI 语言**：`String(localized:)` 在 zh-Hans 实例上回中文
  （「已订阅…2 篇文章」），评估断言与假端点别只认英文（v0.9.19 的 E18 因此红了 2 条，
  见记忆 `agent-eval-locale`）。本地化闸门按占位符骨架匹配插值键（v0.9.19 F5）。
- **发版**：`release.sh` 只跑 harness / Rust / What's New；§4.2 的 190、agent-eval、发布包
  冒烟、perf-probe 是**手动闸门**，v0.9.19 调度前漏跑（事后补：190 191/191、发布包冒烟
  48/48、agent-eval 188/190），perf 未跑。另：规划稿的验收矩阵要对账 `tests/`——v0.9.19
  规划的 E77/E78/E22 扩展/`model-pin` 没交付。v0.9.20 的 H0/H7 把这两条收口（回执脚本 +
  验收欠账补齐）。

## v0.9.20 增补（2026-12-13）

- **测试必须全自动、发版只测改过的（用户 2026-12-13 明确，取代上文相关做法）**：
  ① 自动化路径里不许有任何步骤需要用户点「允许」（TCC 授权窗等）或守在窗口前——做不到
  的用别的方式实现，或从自动路径里删掉；不要再请用户点授权，也不要附"别锁屏/别动键鼠"
  这类前提。② 发版不每版重跑未修改功能的套件：自动闸门只有发布产物两项（Release 增量
  构建零警告 + Release 冒烟，`scripts/release-gates.sh <版本>` 默认，全自动），
  `check-gate-receipt.py` 只强制这两项；harness 由 `release.sh` 自带。190 全量 / agent-eval
  全量**不每版必跑**——功能项落地时跑一次自己的定向检查（`run-targeted.sh <区>` /
  `agent-eval --only E..`）并把数字记进规划稿即算数；改动落到共享路径（会话循环/审批与
  污点/WebView 容器/启动）才 `--only 190,agentEval` 追加。perf-probe 要前台，是手动项，
  不算发版前提。③ 已经绿过的阶段不为"确认"重跑：闸门失败先读日志修因，再 `--resume`
  只补未过的格。
- **闸门链"死在固定位置"先看脚本自己的退出码，别先找外部凶手**：`set -euo pipefail` 下
  `VAR=$(grep … | tail -1)` 的正则一旦对不上日志格式，grep 无匹配返回 1 → 赋值语句让整个
  脚本**静默退出**（EXIT trap 照跑、没有任何信号）。2026-12-13 闸门三次"死在 190 收尾"
  就是这个（190 的成绩行是 `execution E2E ALL PASS（191 项）`，不是 `N/N 通过`）；我误判成
  "被外部 SIGTERM 收割"，三轮从头重跑，每轮 190 其实都 191/191。规矩：提取成绩行的 grep
  一律 `|| true`；`bash -x` 尾部与 EXIT rc 先看，再谈别的。另：bash 的 EXIT trap 只有一个，
  后一个会替换前一个；trap 里调用的函数必须在装 trap **之前**定义（否则收尾半途中断、
  留下死锁）。
- **"新对话"清污点**：`AgentSessionStore.clear()` 收尾调 `clearTaint()`。此前 `clearTaint()`
  零调用点，跨回合污点（v0.9.15 ③-2）跨"新对话"存活——危险级工具在新会话里也多弹一次
  审批（agent-eval E21 排在读了跨源 iframe 的 E80 之后必挂 90s）。评估用例本身也要自开
  新会话，`run_case` 超时会点名卡住回合的审批工具。
- **封闭实例不弹系统授权窗**：`EventKitBridge.request` 在 `StorageRoot.isOverridden` 下对
  notDetermined 直接返回 `.suppressed`，不调 `requestFullAccess…`；190 的 MUSCLE4（提醒/日历
  读写 5 项）未授权时整块跳过（`env_guard` + `EnvSkip`），MUSCLE12 借不到前台同样跳过——
  这两类检查只在环境恰好具备时才有覆盖，是用户知情的取舍。
- **v0.9.20 回归入口**：`bash tests/run-targeted.sh iframe-tools image-stack pdf-security
  pptx-slides tab-restore-forward model-pin taint`；agent-eval `--only E77,E78,E79,E80,E81,E21`。
- **v0.9.20 发版（2026-12-13）**：main `5bf569e4` / 构建 661 / run `49081624979` 四作业全绿
  （80 分钟）/ tag `v0.9.20`。发版后核对资产时学到三件事：① **核对发布包要用 `ditto -x -k`
  解包，别用 `unzip`**——zip 里带 AppleDouble 旁路（`._metadata.json`），`unzip` 把它落成
  实体文件，`codesign --verify --strict` 立刻报"sealed resource is missing or invalid"，看着像
  发布包坏了，其实是解包方式的问题（`ditto` 解出来封印有效）；要确认就看 `unzip -l | grep
  '/\._'` 有没有条目。② **发布包冒烟要跑的是云端那份产物**——本机 Xcode 27.2、CI 27.1，
  不是同一个编译器；本地 Release 冒烟绿不代表发布包绿。做法：`gh release download` →
  `ditto -x -k` → `tools/launch-hermetic.sh --fresh --app <解包路径>` → `release-smoke.py --quit`
  （本次 48/48）。③ 发版后在已发的核心里发现一处崩溃（`MarkdownEditCore` 在 `İ` 之后偏移
  越界）——**接 UI 之前先把要用的纯逻辑拿真实字符过一遍**，纯逻辑进了 harness 不等于没有
  输入域上的坑（harness 夹具全是 ASCII）。

## v0.9.21 增补（2026-12-14）

主题「干得多、说得清」的八个条目全部落地（提交未推送；每项一个已验证的提交）：

- **④-1 作业链**（`1ad6170a`，旗舰）：多步链落盘（`JobChainRun`，错过的续跑点、停因、
  每步 jobID 与产物路径）、`resume` 可带补丁改失败步及之后的参数、取消链连带取消当前作业、
  启动对账；作业面板的「任务链」段（限高 210pt 自滚）。三处实测坑：启动即失败的步骤要
  接终态回调；只有链最靠后一步的终态能推进；自动推进时停链要往发起会话写备注。
  顺带发现并修了**退出挂起**（有 sheet 时 `terminate:` 在问 delegate 之前就中止，
  `c47e601f`）：收 sheet 放在发起终止之前，菜单「退出」走同一个入口。
- **②-1 工具逐个开关**（`18b410bd`）：能力页行尾开关 = 全局 deny 规则的写/删；原本"总是
  允许"的记在 `ApprovalPolicy.suspendedDecision`，打开时还原。关掉的工具不进请求
  （回合开始快照）、在飞旧请求被审批闸拒绝。行提示挂整行会盖掉开关自己的提示——外层
  `.help` 优先（详见决策日志）。
- **①-1 弹窗拦截**（`c3be7a38`）：`blockGesturelessPopups`（**默认关**，spike (c) 不成立）、
  `PopupPolicyCore` 决策表、引擎偏好五点同步、页面探针计数、站点面板「已拦截 N 个弹窗 ·
  本站始终允许」；补了 `target=_blank` 绕过站点弹窗规则的既有漏洞。**spike 数据与结论在
  规划稿 ①-1**；副产物：`/execute` 带用户手势（脚本点击可验手势路径），而
  `/editor/synthetic` 的真实 NSEvent 到不了宿主里的网页视图。
- **③-1 工作流步骤编辑**（`6817372c`）：`WorkflowEditCore` + 桥 `POST /workflow/edit` +
  编辑器 sheet（整份校验、失败整份不落）。
- **⑤-1 音频降噪**（`920fd960`）：谱减一级（默认关，强度 0–100%）；为它重写渲染管线
  （流式谱减 + CMSampleBuffer 自算时间戳）。见下「教训」。
- **⑥-1 逐帧动画导出**（`da3557ff`）：可见图层 → GIF / APNG（时长、循环、顺序）；动图
  WebP 本机 ImageIO 写不了。修了 GIFEncoder 的调色临时目录泄漏与 `frame_%05d.png` 命名约束。
- **⑦-2 DOCX 词句级格式**（`ce4d8455`）：按出现序号定位一段文字、拆 run、粗/斜/下划线；
  下划线关写显式 `none`（删标签等于继承样式）。
- **④-2 订阅关键词 + 任务时区**（`1b9f2181`）、**⑫ 字幕/笔记本/日历联系人提取器**
  （`c31ec697`）、**⑩ 填表字段类型校验**（`bb7278fc`）。

**教训（已进对应细则文档的只记入口）**：

- **按 `CMSampleBuffer` 分块的 DSP 不能用整段算法**：解码块 640–8192 帧不等，整段 STFT
  塞进块里会把块尾当"未覆盖"清零（正弦变小、噪声变大）；流式实现要按绝对位置记帧、
  只输出"已定稿"的采样，多输出一个 hop 会让下一帧的累加落到负下标（两次崩溃都这么来的）。
- **离屏快照里 `List` 画不出来**（NSTableView 系依赖窗口）——可拍的面板用 ScrollView +
  量出来的高度；`VStack` 有多余空间时会把子块居中，加 `Spacer(minLength: 0)` + `fixedSize`
  才贴顶。
- **`Localizable.xcstrings` 的键序不是字典序**：加键时就地插入（`/tmp/xcstrings-add.py`
  那套），改完 `git diff --stat` 只能是插入；整份 `sorted()` 会重写三万多行。
- **同一英文词在不同语境里不能共用一个键**："Format" 在工具页是动词（格式化），动画导出
  里是名词（格式）——后者用了 "Image format"。

**v0.9.21 回归入口**：`bash tests/run-targeted.sh job-chain agent-tool-toggle popup-block
workflow-edit video-audio-fx image-animation docx-edit task-triggers dpp-forms sidecar
webapp-window permissions-e2e tools`；harness `bash tests/run.sh`（7009 项）。

## v0.9.22 增补（2026-12-14）

主题「改得回 · 接得上 · 交得出」，18 个提交（`578cbf92` 规划稿 → `8a59c257` 收口），
开发期只提交未推送：

- **③-1 页面操作账本**（`d891ea38`，旗舰）：journal 批次经 `pageEditBatch` 消息落宿主
  `PageEditLedgerStore`（按 tab、内存、≤10 批），`didCommit` 按同 URL 回灌；`redoPageEdit`
  工具 + `/page/edits*` 桥 + 审计面板 Redo + 站点面板行。回灌批次进"可重新应用"栈，
  当前值等于 before 才写 after，否则 conflicts。**教训**：`before/after` 是异构 JSON
  （boolean/string），宿主不反序列化再编码，payload 逐字保留；双世界（page/agentTool）
  各一本，消息里带 world 标记。
- **⑧-1 网络监控**（`8e73db33`）：去掉 `response.clone()`，改为包住 Response 实例的
  `text/json/arrayBuffer/blob`——clone 会把响应体分流，页面自己的读取在手势之外
  resolve，`window.open/share/fullscreen/play` 被当成无手势拦掉。没人读的体标
  `bodyUnread`；DevTools Network 面板打开时才延后 250ms 补采（`__desireBodyCapture`）。
- **⑧-2 本地化**（`036c28e1`）：闸门补 `LabeledContent/Toggle/Picker/Section/Menu`、
  `.help`/无障碍标签/`String(localized:)`；存量 **214 条**缺失键全部三语补齐
  （7119→7330 键），新增 allowlist 与 `--self-test`。**教训**：xcstrings 键序是 Xcode
  插入序，用 `/tmp/xcstrings-add.py` 就地插入；`\'` 要反转义否则会造出假缺失键。
- **②-1 工具三态**（`ad4b9946`）：`ToolGateCore.Mode` allow/ask/deny，ask = 删全局规则；
  能力页 Toggle → 菜单 Picker；桥 `/approvals/policy/mode`。
- **②-2 消息引用**（`1c5c02ee`）：`QuotedMessage` + `AgentMessage.quoted`，引用块只拼进
  **请求副本**的用户消息，落盘正文干净；桥 `/agent/send {quote}`；导出 blockquote。
  **教训**：eval 的 `result_requests()` 里标题生成请求也含同一段 user 文本，取"最后一个
  匹配"会误判，取第一个。
- **③-2 工作流事件触发 / ④-1 定时跑链**（`0273a6d4`）：`addBuiltin/scheduleWorkflow`
  接受 `TaskTrigger`；`deliver` 的 jobTemplate 分支在 `steps` 非空时改走
  `JobChainRunner`（此前只跑第一步）。**教训**：锁屏时 `deliver` 一律挂起（SessionGuard），
  调度投递类检查在锁屏下只能跳过。
- **④-2 链步骤补强**（`3ff55f0f`）：`prompt`（BackgroundAgentRunner）与 `notify` 步骤
  用合成 jobID + `finishSyntheticStep` 推进；`statuses(of:)` 为这两类按位置补状态，
  否则面板显示 unknown；命令步支持 attempts/retryOn；链停发通知。
- **⑦-1 XLSX 条件格式**（`737708a0`，只读渲染）：色阶/数据条/图标集/cellIs/top10 +
  dxf 填充；写回按范围守卫顺延。**教训**：`Sheet` 的构造是 memberwise，新字段给默认值；
  主题色（`theme=`）没有调色板不硬编码。
- **⑦-2 PPTX 导出带图 + ⑧-3 窄窗**（`3997af75`）：`html` 接 `imageData`（≤8MB/张），
  桥 `/documents/presentation/export-pdf`；查看器 <1020pt 收进「更多」菜单。
- **⑤-2 噪声门**（`e637b6d2`）：`GateProcessor` 逐采样包络 + hold，状态跨块；命令步/
  渲染链都接；E2E 用 3 段（低鸣/正弦/低鸣）证明底噪掉 ≥15dB、正弦 ±3dB。
- **⑤-1 防抖 spike**（`eb2e779e`）：已知轨迹诊断下降 74.9%，按估计轨迹最好 +7.7%、多组
  为负——判据不成立，功能顺延（`docs/SPIKE-VIDEO-STABILIZE.md`）。**教训**：Vision 平移
  配准在低纹理/重复图案/高频抖动上不可靠；先验证"校正应用"再谈算法，别把配准噪声当
  成平滑窗口的问题。
- **⑥-1 非破坏裁剪**（`94f04b07`）：`cropRect` + `setCrop`/`flattenCrop`/`croppedForExport`；
  导出与批量按 cropRect 裁，工程 manifest 存四项；原 `crop` 保持破坏性以保证既有契约。
  边界：画布仍显示全图 + 覆盖层；PSD/帧动画未接 cropRect。
- **①-1 崩溃提示**（`c851722c`）：`CrashRecoveryCore` + `CrashRecoveryCenter`，顶部横幅
  「恢复了 N 个标签」+ 从新开始/好/不再提示；桥 `/startup/recovery`。E2E 用
  `pgrep -f -- --data-dir=…` 找开发实例并 SIGKILL（`pgrep` 的 pattern 以 `--` 开头必须
  加 `--` 分隔，否则被当成自己的选项）。
- **①-2 退出清理**（`a3b67347`）：退出时写 pending 标记 + `terminateLater`（2s 兜底），
  没清完下次启动补；范围 cookies/cache/localStorage/indexedDB/sessionStorage；隐私设置
  五项 + 桥。**教训**：WebKit 会话 Cookie 本就不跨重启，E2E 要用 `max-age` 持久 Cookie
  才测得出清理；macOS 没有 `allWebsiteDataStores`，只清默认库。
- **⑧-4 AppleDouble**（`101b4fc8`）：发布 zip 加 `--norsrc` + CI 断言无 `._` 条目。
- **⑧-5 前台守卫**（`101b4fc8`）：后台 20ms 轮询 `frontmostApplication`，`focus-loan`
  的 `maxStrayMs` 断言收紧到 <50ms（25/25 通过）。
- **⑫ mbox**（`42b1f40e`）：`mbox_parts`（mboxrd 切分、`>From ` 还原、复用 eml MIME/
  附件）、`readDocument` 路由、`AttachmentCore` 归 `.text`；Rust 35 项、`email-extract`
  12/12。
- **⑩/⑪**（`8a59c257`）：`dpp-forms` +2（填表进账本、不露值，15/15）；Website 发版日
  清单记录在规划稿（线上部署仍手工）。

**未验/欠账**：锁屏导致 `agent-tool-toggle` 界面 13 项、`job-triggers` 调度投递 2 项
跳过；⑧-3/⑤-2/⑥-1 的界面观感未目检；⑦-1 写回、⑫-2 邮件附件落盘未做；PSD/帧动画
未接 cropRect；退出清理只覆盖默认数据库。

**v0.9.22 回归入口**：`bash tests/run-targeted.sh page-ledger network-monitor-gesture
agent-tool-toggle job-triggers job-triggers video-noise-gate image-crop pptx-export-images
xlsx-conditional crash-recovery clear-on-quit email-extract focus-loan dpp-forms`；
agent-eval `--only E83,E84,E87`；harness `bash tests/run.sh`（7066 项）；Rust
`scripts/check-rust.sh`（35 项）。

## v0.9.23 增补（2026-12-15）

主题「挑得准 · 串得顺 · 收得全」。开发分支 `feat/v0.9.23`（自 main `6e1dd400` 开出）；
发版前只提交不推送。落地提交（按时间）：②-1 `adc7626d`、②-2 `47ae99a1`、④-1
`c57ef4a0`、④-2 `f60e9948`、⑤-1 `623357c7`、⑤-2 `5dcc5b93`、⑥-1 `28e71031`、⑦-1
`e37eed67`、⑦-2 `dcc5eea9`、③-1 `5fdb7e10`、①-1 `ce4bf6e7`、⑩ `eaf138e6`、⑧-2
`ae9d360d`、⑫-1 `0e6ffb8e`。

- **②-1 回复多候选**（`adc7626d`）：`AnswerVariant`/`AnswerVariantCore`（同内容去重、
  每轮上限 4 丢最旧、当前正文未捕获合成一项）；候选存 `Conversation.answerVariants`
  按用户消息 id（不是 AgentMessage 上——消息体不膨胀），`content` 仍恒等于当前版；
  `regenerate()` 先捕获旧版；气泡操作行「‹ 2/3 › 对比…」（不随 hover 隐藏）；对比
  sheet 用 `AnswerDiff` 行级着色；桥 `/agent/variants|select|regenerate`。顺手修掉
  v0.8.31 遗留的助手操作行 `CopyChip` 重复。E89 51/51。
- **②-2 会话 JSON 导出/导入**（`47ae99a1`）：`AgentConversationCodec`（desire-conversation/1；
  id 全重映射；工具调用/引用/候选/用量都在；20MB/5000 条上限）；会话列表右键导出 /
  头部导入；桥 `GET /agent/conversations/json`、`POST /agent/conversations/import`。
  **教训**：外层工具（Python uuid4）生成的候选 key 是小写 UUID，Swift `uuidString`
  大写——重映射前必须按 UUID 规范形归一，否则候选挂到不存在的消息上；E2E 首跑抓到。
  **教训**：会话文件在 `<dataDir>/storage/conversation-<id>.json`（DiskStore 目录），
  不是 `conversations/`。E2E 22/22。
- **④-1 每月/一次性节奏**（`c57ef4a0`）：`Recurrence.monthly(day 1–28)/once(at:)`；
  `ScheduleDue` 判定（一次性错过不补、一次性触发即禁用）；编辑器四档；桥
  `/agent/tasks/create` 接受 `monthlyDay`/`onceAt` + 新端点 `POST /agent/tasks/evaluate {now}`
  （模拟时钟，E2E 不必等 20s tick）。**教训**：锁屏时 feed 投递检查会被 SessionGuard
  挂起，E2E 里要按锁屏跳过（退出码 3）而不是判失败。
- **④-2 任务 DAG**（`f60e9948`）：`dependsOn`（≤5）+ `pendingSince`（落盘）；`TaskDAGCore`
  校验（自指/未知/上限/环，含 chainTo 混用）、就绪判定、`{{prev.<task>.output}}`
  渲染、超时 = 下一应跑时刻；到点只标记等待；`deliver(..., dagOutputs:)` 让命令模板
  参数也合并多前驱输出；桥 `evaluate` 模拟时钟 + `POST /agent/tasks/runs/seed` 注入
  前驱结果（锁屏下无法靠真回合产生 RunRecord）。**教训**：等待窗口从"发现到点"起算，
  不要用名义 scheduledAt，补跑迟到数小时会一上来就超时。E2E 15/15。
- **⑤-1 音视频联动**（`623357c7`）：`Clip.linkID`；`LinkedClipCore`（共用位移/裁量、
  组内最紧钳制）；move/trim 整组；split 成对分裂（左留原组、右共享新 linkID）；
  delete/deleteClips 带整组；复制/分离音频副本清 linkID；桥 `link`/`unlink`；片段角链
  环角标 + 右键菜单。ripple/smartCut/freezeFrame 按单轨处理（契约的"删除"落在
  deleteClip/deleteClips）。E2E 17/17。
- **⑤-2 图片序列**（`5dcc5b93`）：`ImageSequenceCore`（编号解析/自然排序/缺号/600 上限/
  fps 1–60）；`TimelineCore.appendImageSequence` 等长 still 追加；桥
  `addimagesequence`；素材栏「导入图片序列…」（NSAlert 输帧率）。E2E 11/11。
  **教训**：新增 `/video/edit` 动作要同步 `BrowserToolProvider+Definitions.swift` 的
  editVideoPro Actions 与 AutomationServer 的 ep 文档——`tests/video-pro-actions.py`
  是静态闸门。
- **⑥-1 矢量形状布尔**（`28e71031`）：`ShapeBooleanCore`（CGPath union/subtract/
  intersect/exclude、展平折线、面积/包围盒、归一化烘焙）；`ImageShapeSpec.pathContours`；
  烘焙成 kind "path" 新形状层（源隐藏、一步 undo、不可拆回）；even-odd `drawPath`；
  图层面板「布尔」菜单。E2E 25/25（四操作导出像素区域断言 + undo 还原）。
- **⑦-1 XLSX 条件格式写回**（`e37eed67`）：`XlsxConditionalCore` 序列化（cfRuleXML/
  stylesAddingDXFs/removingRules/apply 重解析自检）；`SpreadsheetXLSXWriter.patchConditional`
  （.bak/unzip -t/output）；桥 `POST /documents/xlsx/conditional`；Agent
  `editDocument op:"conditional"`；查看器「Conditional Formatting…」sheet + 新文件
  `SpreadsheetConditionalSheet`。**教训**：解析器把 rule type 统一小写（"cellis"），
  序列化 switch 必须先 lowercased 再匹配；否则回读再写就被当成未知类型拒绝。
  E2E 18/18。
- **⑦-2 PDF 压缩**（`dcc5eea9`）：`PDFCompressCore`（三档位/别名/像素钳制/报告）+
  `PDFCompressor`（栅格档 JPEG 往返嵌入、结构档 drawPDFPage、写完重开校验页数、
  输出≠源）；桥 `POST /pdf/compress`；查看器导出菜单「Compress…」sheet。E2E 13/13
  （pdftotext 验证结构档保留文字、栅格档不可提取）。
- **③-1 划词动作自定义**（`5fdb7e10`）：`SelectionActionCore`（默认 8 条/校验/排序/
  `{selection}` 渲染）+ `SelectionActionStore`（AppPrefs JSON）；划词条按启用+排序渲染
  （>5 个收「更多」）；自定义或改过提示词的内置动作把渲染后的提示词当用户消息发；
  设置侧栏「划词动作」；桥 `GET/POST /selection/actions`。E2E 12/12。
- **①-1 阅读列表批量离线缓存**（`ce4bf6e7`）：`ReadingListCacheCore` + Store `cacheAll()`
  （TaskGroup 并发 2、失败重试一次、排队中被删跳过并清理孤儿文件）+ `cancelCacheAll` +
  `autoCacheOnAdd`；`ReadingListCache` 离屏 webview 从单例改集合保活（并发 2 不再
  互相踩）。**教训**：`TaskGroup` 里改 MainActor store 的 @Published 属性要显式 `self.`，
  否则 Swift 6 模式警告（本项目 Debug 把警告当失败看）。E2E 11/11。
- **⑩ DPP 逐动作 deny**（`eaf138e6`）：`DPPActionApprovalCore`（deny 压过 allow、
  frameHost 维度独立）；`DPPActionApprovals.Rule.decision`（Optional）+ `denies()/deny()`；
  闸门在 allow/站点授权前检查 deny 直接 `.denied`；桥 `POST /dpp/action-approvals/deny`
  与 GET decision 字段。E2E dpp-forms 19/19。
- **⑧-2 PSD / 帧动画接 cropRect**（`ae9d360d`）：PSDWriter 合成/图层/栅格蒙版/矢量
  蒙版（先全画布栅格化再裁，避免压扁）/调整层尺寸按 cropRect；FrameAnimationExport
  每帧 croppedForExport。**教训**：PSD Document 的 width/height 必须与
  compositeRGBA 的实际像素尺寸一致——只裁字节不裁尺寸会被 PSDWriterCore 判
  invalidLayer 并静默写失败。image-crop E2E 14/14。
- **⑫-1 邮件附件落盘**（`0e6ffb8e`）：extract `attachmentsDir`（eml/msg/mbox 附件字节
  写到目录：消毒命名/重名 -1/不覆盖；msg 读 PT_BINARY 3701 流；JSON 带 path、data
  不进 JSON）；工具 `saveEmailAttachments` + 桥 `POST /documents/email/attachments`；
  Rust crate 38 tests、sidecar 58/58、email-extract +5。**教训**：工具名夹具必须
  `python3 tests/check-capture-actions.py --fix` 刷新（348 个）。

**v0.9.23 回归入口**：`bash tests/run-targeted.sh agent-variants agent-json task-triggers
task-dag video-linked-clips video-image-sequence image-shape-boolean xlsx-conditional
pdf-compress selection-actions reading-list-cache dpp-forms image-crop sidecar
email-extract`；agent-eval `--only E89`；harness `bash tests/run.sh`（7209 项）；Rust
`cargo test -p desire-ext-extract`（38 项）。

**踩坑与结论速记**：
- eval 登记表 `check-eval-registry.py` 会把新编号之间的空洞报出来：v0.9.23 从 E89
  起，E88 登记为 UNUSED（否则 harness 的登记闸门失败）。
- 锁屏期间所有提示依赖 SessionGuard（定时投递/锁屏跳过）；E2E 需要投递内容的检查
  按锁屏跳过，不判产品失败；本版新增的桥级 E2E 尽量不依赖投递。
- `video-pro-actions.py` / `check-capture-actions.py` / `check-routes.py` 都是静态
  闸门：新增动作或工具/桥端点必须同步文档与夹具，否则 harness 直接红。
- xcstrings 中英键要三语齐；带 `%ld`/`%@` 的键由插值骨架匹配，带 `\n` 的键在
  Swift 字面量里是转义，目录里存真实换行。
- Python 里写 Swift 字符串（ep 示例等）时 `\n` 会被 Python 展开成真实换行导致
  "Unterminated string literal"——构造 Swift 源码时注意转义。

**⑧-1 已收口（2026-12-15 解锁后）**：`agent-tool-toggle` **16/16 + 5 跳过**（先修过期
断言：三态 Picker 的 AXValue 是模式说明、菜单在后台会话不暴露 AXMenu；`36649d70`）、
`job-triggers` **12/12**（含两条投递检查）。目检实拍并修掉 3 个 UI 缺陷：裁剪覆盖层
不同步（`f6f55473`）、音频处理检查器向下弹出被裁（`cf87fcef`，改向上 + ScrollView）、
⑧-3 PPTX 窄窗收起正常。回归：image-crop 14/14、video-audio-fx 23/23、harness 7209/0。

**欠账（未验项）**：
- v0.9.23 新 UI 目检：任务卡 DAG 依赖 chip/「等待依赖完成」、条件格式 sheet、变体对比
  sheet（两栏 diff/正在显示/使用/交换/关闭）、联动片段角标（视频与音频右上链环）、
  「导入图片序列…」入口均实拍正常；仍未成图：任务编辑器四档/依赖菜单（任务页只能离屏
  快照，编辑 sheet 要侧栏窗口）、划词设置页（desire://settings 在标签页里是 unsupported
  URL，需菜单开设置窗）。
- agent-eval E90（②-2 可选）/E91（④-2 可选）未写（功能由桥 E2E + harness 覆盖）。
- v0.9.23 网站发版日清单（What's New 0.9.23 上线、下载链接）待发版时执行。
- 发版闸门回执（release-gates 0.9.23）未跑——只在用户说「发」之后跑。


## v0.9.25 增补（2026-12-15）

**主题「查得清 · 改得细 · 跑得稳」**（旗舰 ③-1 工作流 2.0）。全部在 `feat/v0.9.25` 落地；
harness 7433/0，Rust extract 41 项，Debug 零警告。落地汇总与验收数字见
`docs/ROADMAP-0.9.25-PLAN.md`「落地汇总」。

- **③-1 工作流 2.0**：`Workflow.Assertion`（7 种）+ `WorkflowAssertCore` 纯断言/summary/历史裁剪；
  `WorkflowPlayer` 返回 `runId`/`screenshotPath`/`assertionType`，失败时 `takeSnapshot` 存
  `workflow-runs/<wfID>/<runID>.png`；历史存 `WorkflowStore.runs`（每工作流 20、全局 200、失败截图
  留最近 10 张）；`WorkflowRunSheet`/`WorkflowHistorySheet`；桥 `/workflow/runs`、
  `/workflow/runs/clear`，`/workflow/edit` 支持 assertion。**经验**：`valueEquals` 的 detail 不能
  回显期望/实际值（敏感输入步会把 SECRET 写进运行历史持久化）；`GET /workflow/runs` 原来把空
  `body` 传给 handler，`?name=`/`limit=` 全部失效——GET 路由必须传 `query`（`workflowRuns` 同时
  兼容 query 的字符串 limit）。offscreen 模板回放要确保 fixture 页面真有可点击元素（load-more
  模板找 `text:Load more`）。
- **①-1 站点总览**：`SiteSettingsOverviewCore`（徽标/搜索/合并）+ `Model`（四 Store 适配与清理）+
  `View`（Settings ▸ Sites）；桥 `/settings/sites`、`/settings/sites/clear`。**经验**：
  `SiteAgentPreferenceCore.apply` 里 requireConfirmation 会压掉 autoOperate；`PermissionStore.setCamera`
  会同时写 camera 与 cameraAndMicrophone 两条规则，测试按真实存储语义断言。
- **②-1 技能历史**：`SkillHistoryCore`（UTC 文件名/保留 10 版/LCS diff/安全校验）+
  `SkillHistoryStore`（`skill-backups/history/<safeName>/`，恢复前先快照当前）+ `SkillHistorySheet`；
  保存/导入/更新/修补/恢复路径全部接快照；桥 `/skills/versions*`。**经验**：测试时间戳期望必须按
  UTC 算（DateFormatter 用 en_US_POSIX + UTC）。
- **②-2 会话查找 2.1**：`AgentMessageSearch.Query`（substring/regex、wholeWord、caseSensitive、
  fields）与 `compiled`（长度 200、嵌套量词拒绝、非法正则错误）+ 查找条 `.*`/全词/区分大小写/字段菜单；
  桥 `/agent/find` 参数扩展。**经验**：导入会话会重映射消息 id，E2E 不要拿导入前 id 断言命中。
- **④-1 任务运行历史 2.0**：`TaskRunHistoryCore`（分类/重放计划/冷却）+ RunRecord `context/origin` +
  `AgentScheduler.rerun`（每任务 60 秒冷却；先落 queued 记录再 `deliver`，锁屏/免打扰顺延时不丢历史；
  原记录不改）+ `AgentTaskRunsSheet`（失败分类 chip/提示词与上下文展开/Replay 确认）；桥
  `/agent/tasks/runs`、`/agent/tasks/rerun`。**经验**：重放还没跑时不要依赖 `deliver()` 同步建记录；
  冷却必须按任务维度（不同任务互不影响）。
- **⑤-1 视频导出 GIF/APNG**：`VideoAnimationExportCore`（范围夹取/≤30s/≤360 帧/fps 5–30/宽度白名单/
  循环 0–1000/取帧时间点/等比缩放）+ `VideoAnimationExporter`（同一 `VideoEditorStore.composed(for:)`
  合成 + AVAssetImageGenerator 带自定义 videoComposition）+ 共享 `AnimationImageWriter`/`AnimationAPNGWriter`
  （从 ImagePro 抽出，帧动画导出改用它）+ `GIFEncoder` 增加 `loop` 参数 + `VideoAnimationSheet`；
  命令 `exportanimation` 同步 actionNames/工具描述/桥 ep。**经验**：0.4s×5fps 的帧数是 2 不是 3
  （`ceil(span*fps - ε)`）；VideoPro 的 `action` 文档三处同步由 `video-pro-actions.py` 守门。
- **⑥-1 图层堆栈自动对齐旋转/缩放**：`LayerStackCore.Transform` + `downsampled` + `alignSimilarity`
  （先试纯平移，48/32 降采样粗搜角度 2°/缩放 0.02 联合平移，再整幅精修 0.5°/0.005，跳过越界样本与
  边缘 margin；低置信度回退平移）+ 文档层 solo 合成渲染（含 rotation/scale/offset）+ CGContext
  重采样 + `LayerStackSheet`；桥 `layer stack` 增 `transform`（缺省 false 兼容）/`align:"full"` 并返回
  transforms。**经验**：逐像素白噪会被双线性重采样模糊淹没（正确变换后残差仍高、错误缩放反而更
  匹配），测试 fixture 必须用平滑多频纹理+斑点；平移搜索不能用会要求"比零位移改善 70%"的旧
  `align`（已经对齐的候选会被误拒），也不要用稀疏采样（噪声下会过拟合假位移）；文档画布以前只画
  offset 忽略 rotation/scale，所以 E2E 必须走 solo composite。
- **⑥-2 动图逐帧延时**：`AnimatedFrameImportCore.perFrameDelays`（0.02–10 夹取、全同/数量不符→nil）+
  `ImageEditorDocument.frameDelays` + `FrameAnimationCore.Plan.frameDelays`（长度与每项范围校验，
  `delayCentiseconds([Double])`）+ GIF/APNG 写回逐帧延时 + `FrameAnimationSheet`「Use source timing」+
  命令 `uniform:true`/state 回显。**经验**：`validateDelays` 不能把 nil（不启用）当失败返回；
  固定 `(frameDuration: 0.5)` 时源延时优先，uniform 才用统一值；桥 E2E 源用 Python 生成三帧
  不同延时的 APNG 夹具。
- **⑦-1 PDF 对比**：`PDFCompareCore` + `PDFCompareService`（detached PDFKit）+ `PDFCompareSheet` +
  PDF 查看器导出菜单；`comparePDFs` 工具 + 桥 `/documents/pdf/compare` + E93。**经验**：
  PDFKit `page.string` 在抽取阶段就归一了空白（多空格/空行/首尾空格被折叠），所以
  `ignoreWhitespace=false` 在桥级无法与 true 产生差异；选项语义由核心/harness 覆盖。
- **⑦-2 PPTX 图片裁剪**：`PPTXCropCore`（Crop 0–49%、对边和 ≤98%、千分比 1/100000、只改指定
  `<p:pic>` 的 blipFill，插入位于 `<a:blip>` 后/`<a:stretch>` 前）+ `PresentationImageCropper`
  （临时解包/re-zip/`unzip -t`/PresentationReader 回读，默认原地 `.pptx.bak` 或另存）+ `PPTXCropSheet`
  + 查看器右键/桥 `/documents/pptx/crop-image` + `readPresentation.imageDetails[].crop`。**经验**：
  真实 PPTX 的 blipFill 元素是 `<p:blipFill>`（不是 `<a:blipFill>`）；对边和 0.49+0.49=0.98 是合法边界
  （至少留 2%），不是非法。
- **⑧-1 工作台矮窗收口**：`AgentWorkspaceView` 直接渲染 `AgentWindowRoot`（去掉自绘顶栏/工具条/分栏），
  `AgentEmptyStateView` 包进 `ScrollView`（矮窗口 652/800 高度 AX 实测输入栏不再被裁）；CHANGELOG +
  本段记录；`DPP-IMPLEMENTATION-STATUS.md` forms 行勘误为已实装（v0.9.21 `bb7278fc`），本版无 DPP
  协议变更。E90/E91 维持 `check-eval-registry.py` UNUSED 豁免（桥 E2E 覆盖）。
- **⑫-1 Rust `.odp/.odg`**：extract 新增 `odf_presentation_text`（按 `draw:page` 分页、抽 `text:p`/`text:h`/
  表格单元格、跳过 annotation/script/event-listener、不读 styles.xml）；分发 `odp`/`odg`；Swift
  `DocumentText.supportedExtensions` + `readDocument` 路由 + sidecar 桥级断言（60/60）。
- **v0.9.24 发版核对（2026-12-15，补记）**：tag `v0.9.24` → `380ce353` / 构建 665 / run
  `49424343002` 四作业绿；arm64 资产 SHA-256 与 `ditto -x -k` + codesign 通过；发布包 arm64 冒烟
  48/48；发版后 `main` 工作台修复未进入 380ce353 产物，随 v0.9.25 发布。

**v0.9.25 回归入口**：`bash tests/run-targeted.sh workflow-assert site-settings-center skill-history
task-run-history pdf-compare video-animation-export pptx-image-crop image-stack-autotransform
image-animated-import agent-find sidecar`（+ 旧 `image-stack`/`image-animation`）；harness
`bash tests/run.sh`（7433 项）；Rust `cargo test -p desire-ext-extract`（41 项）。

**v0.9.27 增补（2026-12-15）——主题「串得起来 · 找得回来 · 签得可信」**

- **③-1 工作流 2.2 跨标签 + 页面变量（旗舰）**：`WorkflowVarsCore` 纯逻辑（`{{name}}` 插值/两侧空白/`\{{` 转义/未知变量/输出封顶 8000、`[A-Za-z_][A-Za-z0-9_]*` 名字拒绝 `main`、extract 值清洗截断、安全摘要、引用扫描）+ `Step.Kind` 新增 `openTab/switchTab/closeTab/extract`（extract text/value/attribute/title/url，Step 新字段 Optional 旧数据零迁移）+ `WorkflowTabHost`/`TabManagerWorkflowHost`（按 WKWebView 对象定位，不缓存下标）+ `WorkflowPlayer` 运行上下文（变量与 tabHandles，变量值/展开 URL 不进结果/历史/日志，循环内重复 extract 覆盖，断言详情掩码）+ 离屏/定时预检拒绝跨标签；编辑器/桥/工具描述/`workflowedit` 快照更新。**经验**：打开的新标签不自动成为 `main`，`switchTab` 的 `main` 永远是初始 webView；`closeTab` 之后 current 回到 main（所以测试里不要先 switchTab main 再 closeTab）；Swift 多行字符串里 JS 正则 `\s` 必须写 `\\s`；extract 的文本值要按模式折叠空白，但属性/输入值原样保存 except trim。
- **②-1 会话归档浏览与恢复**：`AgentArchiveCore`（filter 正文/思考/工具名/参数、stats、preview 200 字符、restorePlan 归档在前按 createdAt 稳定排序/按 id 去重/live 顺序不变/restoredCount 只计新增、archiveKey/backupKey 校验）+ `AgentSessionStore` `archiveSummary/restoreArchivedMessages/clearArchivedMessages/archiveCount`（恢复先 `saveWithBackup` + `flushSync` 落出 `.archive.json.bak`，再合并/写会话/移除归档） + `AgentArchiveSheet`/AgentHeaderView 入口/`agentarchive` 快照/桥 `/agent/archive*`。**经验**：DiskStore 同 key 的防抖写/删会互相覆盖，备份与删除之间必须 `flushSync`；导入会话会重映射消息 id，E2E 写归档前要取导入后的真实 id；恢复后 `restoredCount` 不含 live 已存在的同 id 归档条目。
- **④-1 Webhook HMAC 签名校验**：`WebhookSignatureCore`（CryptoKit HMAC-SHA256、`sha256=`+64 hex 大小写接受/常数时间比较、32–128 hex 密钥、hint 末 4 位、401 响应常量）+ `TaskTrigger.signingSecret`（Optional）+ 监听器按原始 `rawBody` 验签（401 `signature-invalid` 不评估条件/不触发/不改 lastTriggeredAt/不占节流）+ 桥 `/agent/tasks/webhook/signing` 与任务创建 `signingSecret`/`requireSignature` + 任务编辑器开关/任务卡 Signed 徽标/复制/轮换。**经验**：验签必须在条件评估和 fire 之前；触发列表绝不返回完整密钥；E2E 非 UTF-8 body 需要独立任务（避免条件把空串过滤成 conditions-unmet）。
- **①-1 阅读器自定义配色**：`ReaderThemeCore`（HEX 归一化、WCAG 对比度/`<3` 警告、四档 CSS 原样 + custom 派生 pre/code 8% 与 blockquote 65%、mix）+ `ReaderTypographyCore.Values.customPalette` 与站点差异三键 + `ReaderColorsSheet`/`ReaderView` 主题菜单入口 + 桥 `customColors`/POST 校验/`/reader` style 仅 custom 带配色 + `readercolors` 快照。**经验**：`ReaderView` 不再自带 themeCSS switch，统一走 core 保持字节一致；ColorPicker 绑定需要 NSColor↔HEX 归一；前台阅读模式用例在锁屏环境下按约定 exit 3 跳过；解锁后复跑 `reader-colors` 11/11 与 `reader-typography` 10/10。
- **⑤-1 透明画布 + ProRes 4444 (Alpha)**：先跑 alpha spike（AVAssetWriter + 32BGRA + CI 透明帧 → ffprobe `yuva444p12le`，角落 alpha 0/中心 255）通过；`Canvas.background="transparent"` 哨兵（归一/`isTransparent`/`backgroundIsTransparent`）、`GradedBackground.alpha`、透明画布强制自定义合成器、非 prores4444 编码重建黑底工程、`VideoExportPreset.Codec.prores4444`（mov/码率强制 0/内置 ProRes 4444 (Alpha)）、CanvasMenu Transparent、桥/工具描述同步。**经验**：`GradedBackground` 显式 init 会被默认 MainActor 隔离污染 nonisolated 调用，结构体要标 `nonisolated`；ffmpeg 对 yuv420p 抽像素要用偶数 `crop=2:2`，1×1 会失败返回空。
- **⑥-1 PSD 16-bit 导出往返**：`PSDWriterCore.Document.depth`（8/16，非法归 8；16-bit 缓冲区直通大端 RGBA 每像素 8 字节；通道顺序 alpha,R,G,B；mask 8→16 按 v,v 扩展；composite raw 平面 R,G,B,A）+ `PSDWriter.rgba16Bytes`（16-bit CGContext 反预乘）与 `downgradedTo8Bit` 仅渲染失败回退时真 + `ImageEditorDocument.renderedLayerForPSD` 跟随文档位深。**经验**：16-bit CGContext `premultipliedLast` 默认内存就是大端字节序（`byteOrder16Big` 同结果）；CGImage 16-bit PNG 打开后文档 pixelFormat.bitDepth=16；带蒙版测试的取样像素必须在蒙版可见区（否则半透明/颜色全是 0）。
- **⑦-1 PPTX 批注读取与写入**：`PPTXCommentCore`（`p:cmAuthor`/`p:cm`/嵌套 p:text 解析、nextIdx、escape/unescape、commentXML/append/delete、作者表增补复用、rels/Content_Types 最小补丁、modernComment/p188:cm 识别）+ `PresentationReader` 读 slide rels 批注与 authors + Markdown/HTML 追加 Comments（无批注逐字节不变）+ `PPTXCommentPatcher`（只改批注相关部件、`.pptx.bak`、`unzip -t`、PresentationReader 回读、现代批注拒绝）+ 查看器批注区/`PPTXCommentSheet`/删除 + 桥 `/documents/pptx/comments` + `pptxcomments` 快照。**经验**：zip 会新增目录条目 `ppt/comments/`，E2E 比较 zip 条目要过滤目录；新批注部件编号必须用 `contentsOfDirectory` 扫 `ppt/comments`（FileManager enumerator 的路径前缀可能与临时目录 `/private/var` 不一致，导致每次覆盖 comment1.xml → 所有页读到同一份批注）；`slideActions` 的 `@ViewBuilder` 不能丢。
- **⑫-1 Rust Visio `.vsdx/.vsdm`**：extract 新增 `vsdx()`（`visio/pages/pages.xml` 顺序取 Name/NameU、`pageN.xml` 的 `<Text>` 节点，最多 200 页；忽略 media/solutions/validation/vba；`pageCount`）+ Swift `DocumentText.supportedExtensions`/`readDocument` 路由 `Pages:`；crate 46 项、`sidecar-e2e` +2（含 `/diag/tool-chain` readDocument Pages 断言）。**经验**：quick-xml 0.42 把 `&amp;`/`&lt;` 作为独立 `Event::GeneralRef` 发出（不在 Text 事件里），必须显式解码 `is_char_ref`/5 个 XML 内置实体，否则实体符号会静默消失。
- **发版与流程记录**：v0.9.26 云端 run `49508815278` 四作业全绿（preflight/Rust/arm64/x86_64/publish success），tag `v0.9.26` 指向 `e28354a0`（构建 667），Release 资产与 `SHASUMS256.txt` 一致，`release/v0.9.26` 已合回 main 并合入 `feat/v0.9.27`；v0.9.25 也已全绿发布（run `49488250663`）。本版 §⑩ DPP 无核心变更（`tools/dpp_consistency.py --check-gallery` 通过）；§⑪ Website 发版日清单待发版当天执行。**本机 Xcode 27.2 在会话中自动升级到 27.3（SDK 27.2→27.3）**，一次链接失败（找不到 27.2 SDK）后重编恢复；CI/Release 仍固定 xcode-27/Xcode 27.1。

**v0.9.27 发版记录（2026-12-16）**

- 用户「发」后按云端轨道出闸门回执 `0735da0e`（Release 增量零警告 + 冒烟 48/48）；`release.sh` 建 `release/v0.9.27` 并冻结 CHANGELOG、版本 0.9.27/构建 668（提交 `28243a52`）。云端 run `49565308290` 与 `49579829916` 均因 GitHub hosted `xcode-27` runner 容量不足（排队 15 分钟取消）失败，无 tag/Release；用户决定「改为本地 build 上传」。
- 新增 `scripts/release-local.sh`（本地 build → sign → package → publish → verify，支持 `--from build|package|publish|verify` 续跑；`release.sh` 默认调用本地，`--cloud` 保留原云端轨道）。本地坑沉淀：Xcode 沙盒 CoreML 编译不接受 `/tmp` 符号链接 DerivedData 路径（改 home DerivedData 通过）；rustup 官方源限速时用 rsproxy 镜像装 x86_64 target；16GB 机器 x86_64 whole-module Release 编译约 13 分钟并大幅换页，属预期；无 Rosetta 的机器跳过 x86_64 sidecar 执行握手（仍校验架构/签名）；shell 中文标点前的变量一律 `${VAR}`（bash 3.2）。
- 首次本地构建因本机无 `MACOS_SIGNING_P12` 落成 ad-hoc，旧安装 v0.9.26 点更新报 `Update signature check failed — updated app is not signed with a certificate`（`UpdateChecker` 要求新包与运行中的 app 叶子证书 DER 一致）。按用户要求先删掉首轮 `v0.9.27` Release/tag；随后经用户批准，用一次性 `ubuntu-latest` workflow 将现有签名 secrets 用本地一次性 RSA 公钥加密导出（明文不进日志/artifact，artifact 用完删除），存到 `~/.config/desire-signing/env.sh`（0600，不进仓库）。`release-local.sh` 现在自动加载该身份并默认拒绝无稳定证书的发布（只有 `--allow-adhoc` 才放行），避免再静默出 ad-hoc 包。
- 用原证书 `Desire Local Signing`（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）重签双架构并重新发布：`gh release create --target 28243a52` 建 tag `v0.9.27`，上传 `Desire-v0.9.27-macos-arm64.zip` 69,223,909 B（SHA-256 `8bda179e2907aaf30030bdfb73475265c45cc2638686abfa792bfe77c988b4c5`）、`Desire-v0.9.27-macos-x86_64.zip` 72,387,904 B（`069e341bf6fcfdfac4f3180fc4b6896a0bfc3d0182bd480bf287d06e246ec50a`）、`SHASUMS256.txt`、`rollout.json`；远端 digest 三方一致，解包+codesign+版本/架构校验通过，发布包 arm64 冒烟 **48/48**；差量包未构建（可选，客户端回退全量）。临时 `resign-release.yml` / `export-signing.yml` workflow 已移除。`release/v0.9.27` 已 ff 合回 main。

**v0.9.28 增补（2026-12-16）——主题「跑得稳 · 对得真 · 管得全」**

- **③-1 工作流 2.3：输入参数 + 步骤重试/超时（旗舰）**：`Workflow.inputs`（最多 16；名字复用 `WorkflowVarsCore.isValidName`；默认值 ≤4000；敏感输入禁默认值且只手动/桥提供，`runWorkflow` 工具拒绝敏感值；输入值不进结果/历史/日志；与 extract 变量名冲突校验）+ `WorkflowInputsCore` + 步骤 `retryCount`（0–3，300ms 间隔，总尝试上限 1000）与 `timeoutSeconds`（1–60，仅 navigate/openTab/waitFor；控制流拒绝）+ `WorkflowStepEditorSheet` 输入/时序区 + `WorkflowRunSheet` 输入表单 + 桥/工具/`workflowedit` 快照/定时离屏预检。**经验**：JSONSerialization 的 `NSNumber` 会把 bool 与 1 混淆，判定 `timeoutSeconds` 必须 `CFGetTypeID == CFBooleanGetTypeID`；敏感输入在表单里用 SecureField 且结果只回长度摘要。
- **④-1 Webhook 2.0**：`WebhookSignatureCore` 时间戳（`X-Desire-Timestamp` UNIX 秒，±300s；载荷 `"<ts>.<body>"`；`VerifyResult` 区分 missing/invalid/stale/invalidSignature）+ `ReplayGuard`（600s/2048 条，同 task+timestamp+signature 重放 `replay-detected`）+ `TaskTrigger.requireTimestamp/previousSigningSecret/previousSecretExpiresAt`；`/agent/tasks/webhook/signing` 加 `requireTimestamp`/`graceHours`(默认 24、钳 0–168、0 立即清旧)/`retire`；`disable` 清当前/旧密钥；任务表单/卡片开关、旧密钥 hint/到期/Retire。**经验**：验签顺序 timestamp→signature→replay→conditions；401 响应体保持单一通用体，差异只写 skip reason；旧任务缺字段必须 Optional 默认关。
- **①-1 网页纯文本缩放**：`SiteFont.textScale`（75–200，100 关；`textScaleChoices`/`clampTextScale`；resolve 支持站点 nil 跟随全局）+ `SiteSettings.textScale` Optional/detectIfPresent + `SiteSettingsStore.setTextScale`/global `defaultTextScale` + `site-font-inject.js` 以 `data-desire-minfont` 保存原内联值、`data-desire-font-base` 保存原计算字号，`max(base*scale/100, min)` 只改有自有文本元素、跳过 html/body、动态节点 250ms 观察器、关闭时完整还原并断开 observer；`SiteFontSheet`/General/桥 `/site-settings/font`/总览 token `text-scale:150%`/`setSiteFont`/`sitefont` 快照。**经验**：测试里导航要等 `location.href` 更新，否则会读到旧页面；JS 先 restore 旧标记再按新配置扫描，避免累计污染。
- **②-1 MCP 提示与资源工作台**：`MCPCatalogCore`（prompts/resources 解析+确定性排序、argument 必填/trim/4000 字符、未知忽略、messages 渲染、20k/60k 截断、文件名清理）+ `MCPStore` catalog/renderPrompt/readResourcePreview/refreshCatalog（HTTP+stdio；未知 URI 不调用服务器，refresh 失败保留旧缓存）+ 桥 `/mcp/catalog|prompt|resource|catalog/refresh` + `MCPCatalogSheet` 参数表单/预览/复制/插入 Agent 草稿/保存文件/刷新 + `mcpcatalog` 快照。**经验**：Preview 的 20,000/60,000 按字符计数；保存「插入草稿」必须送真正渲染文本而非让 Agent 再去调工具；刷新后 UI 需同步清掉已不存在的展开项。
- **⑤-1 调色 3D LUT 烘焙导出 + 跨片段复用**：`ColorLUT.cubeText`/`sanitizedCubeTitle`（TITLE 处理、红最快 `%.6f`、clamp）+ `ColorGrading.bakedLUT`（CI 工作色彩空间线性网格采样，走同一 `apply` 管线，含已有 LUT 按强度混合；全中性拒绝）+ `VideoEditorStore.exportLUT`（`.partial`+原子替换、覆盖前 `.bak`、不改原 grade）/`applyLUTToClips`（校验全部目标后再一次性 commit，一步 undo，保留滑杆/预设）+ 命令 `color op exportlut/applylut`（ids 或 allVideoClips:true）+ 调色检查器按钮/`video.lut.*` AX id。**经验**：`CIColorCube` 运行在 CI 工作空间线性值上，烘焙网格用 nil 色彩空间的 RGBAf 顶点直接得到工作空间映射；`applylut` 必须先于 colorOp 的 id 校验处理；`frame` 对比测试需用均值差阈值，避免 JPEG 微小量化差异。
- **⑦-1 PDF 视觉对比**：`PDFVisualDiffCore`（同尺寸 RGBA 位图、通道/alpha 阈值严格 >24、minChangedFraction 0.0005、8 连通域归一化 boxes 上限 8 + boxesOverflow、added/removed/unavailable/skipped 摘要 + Markdown）+ `PDFVisualDiffService`（PDFKit detached 逐页白底正方形 800px 渲染、400–1200 夹取、max 100 页后 skipped、按需 preview PNG、锁/不可读错误）+ 桥 `visual?:bool`（默认 false 不返回字段；true 加 visual，失败 visualError 不影响文本）+ `comparePDFs` visual 参数 + `PDFCompareSheet` Visual compare 开关默认开/Text-Visual tab/A-B-并排-覆盖+透明度+差异框/导出追加 + `pdfcompare` 快照。**经验**：PDFKit `page.draw(with:to:)` 写入 CGBitmapContext 后内存行序即 top→bottom（与 SwiftUI 一致）；复用文本对比结果，视觉失败不打断文本。
- **⑥-1 批量 EXIF / 隐私清理**：`ImageBatchEXIFCore`（Job/校验/关键词拆分去重 50×100/递归扫描跳过输出目录/不支持扩展 skipped/uniqueOutputURL -2 等/manifest 结构）+ `ImageBatchEXIFService`（detached，`ImageEXIF.writeCopy` 只读源写新目录，校验通过后才建输出目录，失败写 failures，manifest 已存在留 .bak）+ 桥 `/image/batch-exif` + ImagePro 菜单 `Batch EXIF / Privacy…` Sheet/`imagebatchexif` 快照。**经验**：`CGImageDestinationAddImageFromSource` 会继承源属性——删元数据必须显式传 `kCFNull`，字段要同时写 IPTC By-line/CopyrightNotice/ObjectName/Caption/Keywords（仅写 TIFF 会被 ImageIO 经 IPTC 继承覆盖），title 从 IPTC ObjectName 回读；JPEG 重新封装会有约 0.7/255 解码像素差，测试用均值阈值、PNG 可精确校验。
- **⑫-1 Rust `.fb2` + 扁平 ODF**：extract 新增 `fb2`（XML 声明/BOM 探测 UTF-8/UTF-16 LE/BE/windows-1251、标题/作者/递归 section 标题 `##`/`###`、p/subtitle/cite、GeneralRef 实体、跳过 binary/annotation、sectionCount）+ `fodt`/`fodp`/`fods`（单 XML `office:document` 根校验、命名空间按 local-name；fodt 段落+text:s/line-break、fodp 复用 `odf_presentation_xml` 出 Slide、fods 表格含重复行列与 maxRows/maxCols/sheets）+ `validate_xml` 良构检查；`readDocument` 路由/`DocumentText.supportedExtensions`/工具描述接入，显示 Sections:/Slides:/Sheets:；Rust 46→53、sidecar 66/66。**经验**：quick-xml 0.42 对 `&amp;` 等实体发 GeneralRef 事件；未闭合 XML 在 EOF 不自动报错，必须自己跟踪标签 depth。
- **发版与流程记录**：本版 8 项全部落地并独立提交；harness 7726/0、Rust check-rust.sh 全过、各定向/回归通过；DPP 一致性 13 包通过（本版无 DPP 核心变更）；Website 发版日清单待发版当天；**尚未发版**（等用户明确说「发」）；发版走本地稳定签名轨道（`~/.config/desire-signing/env.sh`，`scripts/release.sh 0.9.28`）。

**v0.9.28 发版记录（2026-12-16）**

- 用户说「发」后，`feat/v0.9.28` ff 合入 main；首次闸门 receipt 生成前发现 Release 产物选择问题：`tools/launch-hermetic.sh --release` 按 `.app` 目录 mtime 选最新，选了 `~/Library/Developer/Xcode/DerivedData/Desire-release-x86-v0.9.27` 的 x86_64 产物（无 Rosetta 上 LaunchServices `_LSOpenURLsWithCompletionHandler() failed with error -10669`），smoke 未能启动。修为按可执行文件 `Contents/MacOS/Desire` mtime 选最新（`0911084a`），重跑闸门回执 `1a8c3bf9`：releaseBuild **passed（增量 Release 零警告）**、smoke **48/48**；harness/190/agentEval/perf 按默认口径 skipped。
- `scripts/release.sh 0.9.28` 从 main 创建 `release/v0.9.28`，冻结 CHANGELOG/版本号（构建 **669**）/website 同步并推送（提交 `3f332630`），释放本地签名身份 `~/.config/desire-signing/env.sh`（`Desire Local Signing`，cert root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）；本地双架构构建第一次因 `--work` 默认 `/private/tmp/...` 被 Xcode 解析成 `/tmp/...` 符号链接路径，`CoreMLModelCompile` 沙盒报错 `Failed to modify path .../weight.bin ... permission 513`；改用 home DerivedData（`~/Library/Developer/Xcode/DerivedData/Desire-release-arm64-v0.9.28`、`Desire-release-x86-v0.9.28`）重跑 `scripts/release-local.sh 0.9.28 --from build`，arm64/x86_64 均零警告构建、稳定签名、打包、上传、回验通过（本地无 Rosetta 跳过 x86_64 sidecar 执行握手，仅校验架构/签名）。
- 发布：tag `v0.9.28` → `3f332630487cd296f808e15d9c05727e76288103`；资产 `Desire-v0.9.28-macos-arm64.zip` 69,638,162 B SHA-256 `83b39535687b696ac2fff66e30f9b6ca6ffabbb9dd1f1c2ce3b82e8cc663d0a8`、`Desire-v0.9.28-macos-x86_64.zip` 72,831,659 B SHA-256 `fe5d2b66a68e5adb894b6240fe86b264634246b46c2bf4f47ad6f2ffa55f14ca`、`SHASUMS256.txt` 195 B `bb77f90d66137c1c072ded197f4420e960b97806999a2fbc39e6f9d9937b90e2`、`rollout.json` 35 B `8ad5a47c082219cc3e75c2ba3becf216fe432da93fccf01a94d704dc851ae3eb`；远端 digest 与本地 `SHASUMS256.txt` 三方一致，解包+codesign+版本/架构校验通过；差量包为可选资产未构建（客户端回退全量）。`release/v0.9.28` 已 ff 合回 main 并推送。本版 §⑩ DPP 无核心变更（`tools/dpp_consistency.py --check-gallery` 通过）；§⑪ Website 版本号/llms/sitemap 已同步，线上部署为手工步；后续 main 可继续下一版开发。

**v0.9.29 增补（2026-12-16）——主题「管得细 · 串得活 · 交得出」**

- **③-1 工作流 2.4：Webhook 触发（旗舰）**：`Workflow.webhook` Optional（旧工程缺键 nil）与 `WorkflowWebhookCore`（`/workflow-hook/<token>`、payload 类型转换/未知键/必填/长度校验、敏感步骤/输入与跨标签步骤预检、路径/方法/大小 404/405/413 语义）；`WebhookTriggerServer` 复用任务监听端口分流双路由，按 workflow 单飞 + 全局 4 并发（429），`202` 异步离屏执行并记 `trigger="webhook"` 历史，输入值不进结果/历史/日志；编辑使工作流不再满足预检时自动降级禁用并 `reload`；`WorkflowWebhookSheet` 启用/复制 URL/轮换 token/阻塞原因，桥 `GET/POST /workflow/webhook` 与 `workflowwebhook` 快照；harness `WorkflowWebhookCore`、`workflow-webhook` 31/31。
- **①-1 自定义过滤列表**：`FilterListCore`（URL/名称/本地 ABP 文本校验、UTF-8/UTF-16 BOM、拒绝 HTML/超大/凭据 URL、ID 生成与文件名消毒）+ `FilterListStore` 自定义定义（`DiskStore filterLists.custom` 与 `filters/<id>.txt`）独立编译/启停/刷新/删除，编译失败保留定义和 error，删除只移除该列表规则不清空内置列表；`AddCustomFilterURLSheet` + `FilterListsSection` Add 菜单/本地文件导入/删除确认；桥 `POST /filters/custom|custom/remove|toggle` 与 `filterlists` 快照；`filter-lists-custom` 18/18。
- **②-1 站点 × 工具三态治理**：`ToolGateCore` 站点 helpers（归一化/覆盖清单/host 规则写删/全局不动）+ `ApprovalPolicyStore.setSiteMode/siteOverrides`；`POST /approvals/policy/site-mode` 与既有策略端点 `ep()` 文档；能力页工具行站点规则按钮（覆盖数徽标）→ `ToolSitePolicySheet`（当前 host 预填、Ask/Allow/Deny、危险工具风险提示、现有覆盖删除、ask 回落全局），`agentsitepolicy` 快照；`agent-site-policy` 12/12（不触碰 `AgentSessionStore` 审批闸）。
- **④-1 通知动作按钮自定义**：`NotificationActionCore`（4 类 × 8 动作固定顺序、隐藏配置归一/去重/非法拒绝/describe/稳定编码）+ `NotificationActionStore`（AppPrefs 持久化、变更后 `ProactiveNotificationStore.refreshCategories()` 重建全部 4 个 `UNNotificationCategory`，空动作类别仍注册）+ `NotificationActionSettingsSheet`（类别复选框、Reset Defaults、`notifaction.*` AX ids）+ 设置 Notifications `Action Buttons…` 入口；桥 `GET/POST /notifications/actions`、`/notifications/simulate` 按配置回显；`notificationsactions` 快照；`notification-actions` 13/13。
- **⑤-1 VideoPro 多轨音频混音**：`Track.solo/gainDB` Optional + `clampTrackGainDB`/`trackGainLinear` + `AudioMixCore`（`anySolo` 仅非空有声轨；`isAudible` 真值表 solo 覆盖 mute，text 不参与）；`buildComposition` 预览/导出共用：不可闻音轨整条不创建/插入（避免默认音量），可闻轨乘轨道线性增益（视频轨伴音也受 mute/solo/gain 控制）；`track op solo/gain`、`state` 输出 `solo/gainDB/audible`；轨道 header S/M/增益按钮 + 关闭提交的 `TrackGainPopover`；`video-audio-mixer` 30/30、`video-audio-fx` 23/23；工具/桥描述同步 `video-pro-actions`。
- **⑥-1 ImagePro OpenRaster `.ora`**：`OpenRasterCore`（stack.xml 构建/解析，混合 17 模式双向 + 7 个不支持回落 normal，data 路径与 zip 条目安全，层数/深度/画布上限，`planImport` 组/层/offset/opacity/visible/blend 映射）+ `OpenRasterIO`（导出按 PSD 式连续组嵌套/非连续组扁平化、跳过调整层/警告、`mimetype` 用 `zip -0` 未压缩、`mergedimage.png`、`unzip -t`、覆盖前 `.ora.bak`；导入校验 mimetype/stack/路径/大小，坏层跳过 warning，至少一层成功）；会话 `.ora` 打开/`loadFile`/导出、命令回执字段、导出菜单 `Export as OpenRaster…` 与导出选项、`BrowsingActions.imageExtensions` 加 `ora`；`image-ora` 21/21。
- **⑦-1 DOCX 文本框编辑与域指令只读检视**：`DocxParagraphCore` 改为轻量 XML 标签扫描器（配对嵌套 `w:p`、注释/CDATA/属性含 `>`/自闭合、直接 `w:t`/`w:instrText` 归属、祖先/后代结构标记）；文本框内纯文本段可编辑（`kind=textBox`、`isTextBox/textBoxDepth`、不可插入删除），外层 anchor reason `text box anchor`，域（`fieldInstruction` 拼接 `w:instrText`、trim、≤200+…）、内容控件、修订、表格、图片等只读；`replacing/inserting/removing/applying` 使用扫描范围，`replacing` 只改直接 `w:t`（保留首 run rPr、清空其余、自闭合/空段补 run）；`DocxTrackChangesCore` 跳过文本框并改用扫描范围；查看器 `Text box` badge/`Field:` 只读行、桥 `/documents/docx/parts` 新字段、`DocxTextPatcher.listing` 标记、`docxtextbox` 快照；`docx-textbox` 15/15，回归 `docx-parts/docx-edit/docx-paragraph-ops/docx-revisions/docx-comment/docx-images` 全过。
- **⑫-1 Rust MOBI/AZW/AZW3 提取**：`crates/ext/extract/src/mobi.rs` 解析 PalmDB 记录表/PalmDOC 头/MOBI 头/EXTH（标题/作者）、PalmDOC LZ77（literal/backref/space+char，越界拒绝，上限 16MB）、UTF-8/Windows-1252、KF8 版本/边界识别与 `textLength` 截断，加密/DRM 与 HUFF/CDIC 明确错误；`document` 分发 `mobi|azw|azw3` 回 `kind` + `format/title/author`，`readDocument` 路由/定义/`DocumentText.supportedExtensions` 与 Book 摘要；Rust 53→60 测试、`sidecar-e2e` 71/71、cargo fmt/clippy 通过。
- **验证/流程记录**：独立提交 ③-1 `e98af85b`、①-1 `fda45bd3`、②-1 `5c23d551`、④-1 `6712353d`、⑤-1 `f9d9a5aa`、⑥-1 `7381c71a`、⑫-1 `0a56f0e7` 与 ⑦-1 `f8254621`；Debug 构建通过；DPP 一致性 `tools/dpp_consistency.py --check-gallery` 通过（13 适配包）；Website 发版日清单待发版当天执行；**尚未发版**（等用户明确说「发」）。已知环境口径：`notification-history` 回归在锁屏下 urgent 通知进摘要（`SessionGuard.isScreenLocked`）导致两项失败，属环境不是产品回归；`agent-tool-toggle` 锁屏后后台复跑跳过界面段（8/8，退出码 3），首跑前台/并发 harness 时出现「取消筛选后整页回来」时序与前台占用两项，待解锁后复测。

**v0.9.29 发版记录（2026-12-16）**

- 用户说「发」后，`git fetch origin` 确认 `origin/main` 与 `main` 同为 `508ad84f`，把 `origin/main` 合入 `feat/v0.9.29`（无分叉）并 ff `main` 至 `5976e7b1`（包含此前地址栏修复 `e3db2239` 等）。`scripts/release-gates.sh 0.9.29` 在 main 生成并提交回执 `fbc12b5f`（`tests/.release-gates-0.9.29.json`）：**releaseBuild passed**（增量 Release 构建，4 条非阻塞警告）、**smoke 48/48**；harness/190/agentEval/perf 按默认口径 skipped。
- `scripts/release.sh 0.9.29` 自动创建 `release/v0.9.29`，冻结 CHANGELOG/版本号（0.9.29 / 构建 **670**）/website，提交 `2b08fc26` 并推送；脚本内 `tests/run.sh` **7835/0**、`scripts/check-rust.sh` 全过、What's New 0.9.29 闸门、闸门回执校验通过；`release-local.sh` 加载 `~/.config/desire-signing/env.sh`，用稳定证书 `Desire Local Signing`（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）签名；Xcode 27.3 构建 arm64/x86_64 Release（各 4 条非阻塞警告；本机无 Rosetta 跳过 x86_64 sidecar 执行握手，架构与签名已校验）、打包、上传并回验。
- 发布：tag `v0.9.29` → `2b08fc26198ff3c91e2e1b173ad412f44cbdf2d0`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.29；资产 `Desire-v0.9.29-macos-arm64.zip` 69,985,653 B SHA-256 `c6fde2077febe7ef7b9d090f65b8c0a3bdb2ca01f86853181a9622fb43c9c777`、`Desire-v0.9.29-macos-x86_64.zip` 73,210,264 B SHA-256 `f3f31052dcc120e2f914e2fc003de93a07d2839504f502d53760ebf7b45d9077`、`SHASUMS256.txt` 195 B 远端 digest `2aaf26352686b48ca6631676afc35524a8f2b7d0b4101f6cd7c3ae580437a5a6`、`rollout.json` 35 B 远端 digest `f59c69593ae82a616217c6ff0ae5c6a6aec3c53a3462bb9d57aa6def29d9313a`；远端 digest 与本地 `SHASUMS256.txt` 三方一致，解包/版本/架构/签名校验通过；差量包为可选资产未构建（客户端回退全量）。
- 收尾：`release/v0.9.29` 已 ff 合回 `main` 并 `git push origin main`；ROADMAP/AGENT-HISTORY/规划稿已回填发版记录。⑩ DPP 一致性 13 适配包通过（本版无 DPP 核心变更）；⑪ Website 版本号/llms/sitemap 随发版提交同步，线上部署为手工步。


## v0.9.30 增补（2026-12-16，运营专项OPS-1，未发版）

- 用户要求验证社媒/论坛运营、设计账号系统，并融合DPP/desire-tools与AI浏览器；首批指定掘金、知乎、V2EX、Discourse。完整设计与边界见 `OPERATIONS-SYSTEM-PLAN.md`、`OPERATIONS-ACCOUNT-SYSTEM.md`、`OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md`，四平台真实验证等级见 `OPERATIONS-VALIDATION-MATRIX.json`。
- OPS-1复用PromotionAccount和ContainerStore，新增device-local会话绑定；打开时显式传专用WKWebsiteDataStore，因为普通窗口Profile优先级可能覆盖仅传containerID的意图。prepare必须accountID，活动窗口/Default不再作为运营账号兜底。
- 准备前后核origin和可见登录身份，字段缺失或歧义先拒绝，DPP opsComposer优先，填后读回；仅记needsReview，不点击Publish，不将帖子变published。`promotionAccountSession`工具只暴露list/open/prepare，模型不能改身份规则。旧健康ready和手工published仍不算真实平台身份/发布证据。
- Debug无签名增量构建通过；原PrivacySettingsSection actor warning非阻塞，不宣称clean零警告。harness **7853/0**、process contract **8/8**；新定向 `promotion-sessions` **33/33**（16秒，后台、非默认窗口Profile、同origin双账号Cookie、错号/隐藏身份/字段歧义/页面改写/跳转拒绝、DPP字段、零发布请求）；本地化/路由/工具夹具/约定检查通过。
- 封闭startup四项核对通过；收尾实例退出、8799未占用、无假端点遗留，用户aiActiveProfileID及真实偏好mtime/hash前后未变。真实四平台登录/公开发布、附件、官方API连接器、全后台AccountContext与Agent端到端评估本次未跑，不把夹具成绩外推。


### v0.9.30 运营OPS-2增补（2026-12-16，未发版）

- 在OPS-1基础上增加Discourse新主题发布尝试：冻结账号/站点/用户名/标题正文/分类/绑定摘要，五分钟审阅；本地UI批准，模型只能生成计划。测试审批桥只允许封闭loopback，拒绝外站。
- 独立发布账本用.bak+原子写，并等待started落盘后才发非GET；全局内核文件锁保护多进程修改，持锁后重新读磁盘。复用SideEffectLedgerCore和Jobs，不新建调度队列；submitting重启转unknown，不自动重发。
- Discourse会话连接器固定current/csrf/posts/topic相对路径，WebKit隔离世界使用账号Cookie，拒绝重定向；CSRF不出脚本。独立读取原帖及匿名topic后核ID/首帖/作者/正文/标题/分类/公开可见，才记verified并更新同版本草稿；待审核、拒绝、回执不符/丢失明确区分。未知态只读核对，错误候选不污染对象引用。
- Debug增量构建通过（未clean/Release；原PrivacySettingsSection actor warning记录）；harness **7876/0**、process contract **8/8**；`promotion-publication` **40/40**（7秒，含启动/重启隔离门、内核锁、写前日志、丢回执、错误内容与私有结果、重启不重发、外站模拟审批拒绝）；三语/路由/约定/登记/CHANGELOG检查通过。
- 用户活动档案与真实偏好mtime/hash前后不变；开发实例退出、8799无占用、无假端点遗留。只测试本机Discourse协议形态夹具，不是完整Discourse服务或真实平台L3/L4；附件、API key/desire-tools连接器和Agent端到端评估仍未跑。设计与细节见 `OPERATIONS-PUBLICATION-PIPELINE.md`。


### v0.9.30 运营OPS-3增补（2026-12-17，未发版）

- promotionAccountSession增加publication-status/publication-reconcile，按accountID限定attempt；plan/status/reconcile返回脱敏结构化回执，区分历史verified和当前绑定/账号状态。无bind/approve/submit操作。
- E98脚本模型驱动真实Agent工具目录与分发，覆盖准备、冻结审阅、拒绝自批/改身份/错账号、断回执、重启只读恢复、解绑停止平台请求；**30/30，18秒**。重启后显式重新登录会话Cookie夹具，不声称登录态持久保证。
- Debug增量构建通过（原PrivacySettingsSection actor警告，未clean/Release）；工具/本地化/评估登记/约定/实例寻址检查通过。用户真实偏好指纹及活动档案不变，实例退出、8799无监听、无假端点遗留；仅本地协议夹具证据，非真实平台或商用模型自主策略评估。详见OPERATIONS-AGENT-VALIDATION.md。


### v0.9.30 运营OPS-4增补（2026-12-17，未发版）

- 新增只读账号身份核验Store与内存观测Model；账号面板、桥session verify、Agent同名工具verify接线。显式账号容器，唯一可见DOM核验；Discourse再固定GET会话用户，交叉核用户名与正整数ID，只返回脱敏观测。
- await后复核绑定/启用状态/origin，同账号并发拒绝，失败不沿用旧成功；临时后台标签关闭，内存观测不持久化、不授权发布、不自动确认stableID映射。其他平台明确DOM-only，旧渠道ready仍非账号身份证据。
- Debug增量构建通过（原PrivacySettingsSection actor警告，未clean/Release）；promotion-identity **25/25（5秒）**，扩充E98 **32/32（19秒）**；路由/工具目录/本地化/约定/实例寻址/登记检查通过。封闭startup四项、真实偏好不变与退出清理通过。真实平台与自主策略未验证；详见OPERATIONS-IDENTITY-VALIDATION.md。


### v0.9.30账号管理增补（2026-12-17，未发版）

- 运营页增加统一账号管理面板，复用原账号台账、隔离会话与身份观测；新建/UUID编辑/搜索筛选/启停/会话/核验/解绑/确认删除。旧仅新建Sheet替换为共享编辑器，旧行直接删除改为管理入口。
- 保存以revision拒绝过期编辑，保留ID/创建时间/最新指标；身份资料修改解绑，备注和主页可清空。停用轮换本地绑定revision，恢复不复活旧审阅；Cookie与发布回执保留，解绑不等于网站登出。
- CLI accounts/manage与operationsaccounts离屏快照接线；promotion-accounts **32/32（3秒）**，Debug增量构建通过（原actor警告，未clean/Release）；面板渲染与视觉检查通过。封闭startup与真实偏好不变、实例/假端点清理核对通过。详见OPERATIONS-ACCOUNT-MANAGEMENT.md；真实平台/团队权限/stableID确认映射仍不在本项验证范围。


### v0.9.30账号接入引导增补（2026-12-17，未发版）

- 配置Sheet改为独立SetupStore＋瞬时Draft，三步配置/登录/核验；草稿未保存、账号版本或绑定摘要变化时禁用打开/核验并隐藏旧观测。原生登录按钮选中专用标签并关闭配置/管理面板；桥测试保持后台。
- bind支持可选账号revision和bindingHash围栏，规范化等价保存复用原绑定，不再无故撤销审阅；显式停用invalidateEvidence保持原撤销语义。setup桥与表单离屏快照接线，不扩模型改绑定权限。
- Debug增量构建通过（原actor警告，未clean/Release）；promotion-setup **24/24（2秒）**，会话回归 **33/33（5秒）**、管理回归 **32/32（3秒）**。初次偏好指纹变化与测试退出后安装版独立启动相符，未记文件不变通过；安装版运行中独立复测两次均24/24，活动模型档案与真实plist mtime/hash均未变，未回写用户偏好。详见OPERATIONS-ACCOUNT-SETUP.md；真实平台与原生前台点击不外推。


### v0.9.30回执等待撤销竞态增补（2026-12-17，未发版）

- 根因：共享发布readback仅依赖入口上下文，网络await期间停用/解绑/删除后仍可能把旧结果记verified并反映到草稿。修复为回读前后复核snapshotIsCurrent，失效则outcomeUnknown/receipt-context-changed，保留对象引用和unknown账本，不标published、不重发。历史已完成证据不被抹去，已发请求不能撤回。
- Debug构建通过（原actor警告，未clean/Release）；新定向 **18/18（2秒）**，发布回归 **40/40（7秒）**。初次真实plist指纹变化伴随安装版退出，活动档案未变，原次文件不变不算通过；两次独立18/18复测分别核字节＋退出后12秒、mtime/hash，均未变。未回写用户偏好。细节见OPERATIONS-PUBLICATION-PIPELINE.md新增撤销围栏段；真实平台不外推。


### v0.9.30三平台编辑器预演增补（2026-12-17，未发版）

- 启用DPP可显式声明opsBodyEditor=codemirror5和opsTitleRequired=false，支持真CM5 Markdown与仅正文对象；native继续textarea/contenteditable纯文本。填后150ms重核身份/唯一目标/值/本地绑定，识别受控异步重置与hydration替换。测试发现隐藏CM输入被native误报成功，已排除CM5/CM6/Monaco内部输入。
- 五份未验证现场模板覆盖V2EX主题、知乎文章/回答、掘金CM5文章/短内容，不含发布动作，不入已验证画廊。官方文档核实范围与失败取证见OPERATIONS-OTHER-PLATFORMS.md；不以库兼容性替代线上DOM验证。
- Debug构建通过（原actor警告，未clean/Release）；新定向 **40/40（8秒）**，真实CM5.65.16 MIT发行版与来源/哈希保留；异步改动后的会话回归33/33（6秒），后续隐藏输入修复在新定向覆盖。DPP一致性13包、路由/工具/约定/实例寻址通过；真实偏好不变，实例与假端点收尾。真实平台L3/L4、附件/格式与服务器保存未验证。
## v0.9.30 增补（2026-12-16）

**主题「输入有约束 · 迁移可审阅 · 编辑可复用」**（旗舰 ③-1 类型化参数 + ④-1 Webhook 签名）。
七项全部在 `feat/v0.9.30` 落地、各自提交并通过定向验收；**已发版**（2026-12-16，tag `v0.9.30` →
`1e235233` / 构建 671，本地双架构稳定签名；闸门回执 `f2eb19cd`，见文末发版补记）。实际数字与构建记录见
`docs/ROADMAP-0.9.30-PLAN.md` §10「实际记录」与文末发版记录。

- **③-1 工作流 2.5 类型化参数（`17f747f7`）**：`Workflow.Input` 新增 Optional `type/choices/minimum/maximum`
  并手写 Codable；`WorkflowInputsCore` 统一声明校验、类型默认与规范化（number 严格语法/范围比较不重写、
  bool true/false、enum 精确、URL http/https 且禁 userinfo；敏感默认禁止保存）；表单类型控件/枚举 Picker/
  布尔三态与步骤编辑完整接线；手动、`/workflow/run`、离屏/定时、工作流 Webhook 与任务共用 resolver，
  类型化 Webhook number 要求 JSON 字符串（避免 NSNumber 丢精度）并报 `numeric-input-requires-string`，
  失败 400 返回 `error`+`errors` 行且不回显值/零导航。**经验**：`raw is Bool` / `NSNumber` 的 0/1 在 JSON
  桥里会被误当 boolean，命令参数解析需用 `CFBooleanGetTypeID()`（同版 C1 gain 命令也踩到并修复）；
  错误行的 `inputName`/字段稳定比拼接文案更适合夹具。
- **④-1 工作流 Webhook 签名/防重放/轮换（`8ee24f43`）**：`WorkflowWebhookSecret` 独立 vault 记录
  current/previous/到期；`WorkflowWebhookCore` 状态真值表与 HMAC-SHA256 `timestamp.rawBody` 验签，
  独立 `WorkflowReplayGuard`（与任务防重放隔离）、401 通用体、429 `Retry-After:1`、503
  credentialsUnavailable 绝不降级 token-only；enable/rotate/retire/set 失败补偿与待清引用持久化；
  Sheet 三区（监听/凭据/示例）、一次性密钥展示、指纹/宽限/停用确认；导出/复制剥离 secretRef/token 并禁用；
  `workflow-hook-signing` 40/40，任务侧 `webhook-trigger` 14/14、`webhook-replay` 25/25、
  `webhook-signature` 20/20 回归。**经验**：重放守卫必须在 202 接受后登记，否则忙碌 429 的重试会被误判重放；
  状态查询可包含带 token 的 URL 但不可有 `token` 字段（夹具断言按精确字段）；连续 accepted 请求要等运行
  结束再测 429。
- **①-1 过滤订阅清单迁移（`6e167da2`）**：`FilterListManifestCore` 手写容错解码、URL 规范化去重
  （scheme/host 小写、默认端口/去 fragment、保留 path/query）、四类分类与计划摘要；Store 10 分钟内存
  计划（revision/摘要/过期 stale-plan 409）、`enableImported` 只启用新增源、事务标记
  `filters/manifest-import-tx.json` + crash recovery、导出只含 URL 来源并报 `omittedLocalCount`；
  Settings 两个 Sheet + 桥 `GET/POST /filters/manifest` + `filtermanifest` 快照；`filter-list-manifest`
  24/24，`filter-lists-custom` 18/18 回归。**经验**：`JSONSerialization` 写对象里的标量同样要
  `.fragmentsAllowed`；重复/无效/已有原因分类要在 Core 固定，apply 不信任调用方列表而重算。
- **②-1 站点工具策略迁移（`e1b13b53`）**：`ApprovalPolicyTransferCore` 只导出/迁移 host 非空 allow/deny，
  严格 host 解析（拒 scheme/port/path/userinfo/通配/全点/IP 越界），预览分类 new/conflict/unchanged/
  unknown-tool/invalid-host/duplicate/shared；allow 必须显式 `selectedAllowEntryIDs`，apply 重新按计划
  校验摘要/revision；`ApprovalPolicy/last-transfer-backup.json` 目录 0700/文件 0600 写前备份，restore 仅
  回退 before/after 键并保留后来新建规则，删除备份失败回滚并返回 `backup-delete-failed`；能力页入口/
  桥 `POST /approvals/policy/transfer`/`agentpolicytransfer` 快照；`agent-policy-transfer` 23/23、
  `agent-site-policy` 12/12 回归。**经验**：策略测试要断言全局与 forceConfirm/DPP deny 不变，同时通过
  resolver 观测 allow/deny 生效；未知工具与非法条目整批拒绝不部分写。
- **⑤-1 VideoPro 混音快照（`3db9edd5`）**：`Project.mixSnapshots` Optional + `VideoMixSnapshotCollection`
  自定义 unkeyed 编解码：合法 v1 进 `VideoMixSnapshot`（二进/有限 gain 校验、false/0 归 nil），未知/坏版本
  原位 `opaque(JSONValue)` 保留并在编码时写回；`VideoMixSnapshotCore` 保存/更新/重命名/删除/应用按轨道
  UUID 匹配，缺轨计数、新轨保持现值、无变化不新增 undo、一次 commit 一步 undo；ui「Mix Snapshots…」、
  `video/edit action=mixsnapshot`、`videomixsnapshots` 快照；`video-mix-snapshots` 22/22，
  `video-audio-mixer` 30/30 回归。**经验**：JSON 桥的 `gainDB: 0` 也要按 CFBoolean 类型判断（0 曾被
  `raw is Bool` 拒绝）；opaque 未知条目的夹具测试应解析保存 JSON 而不是搜带空格字面串。
- **⑥-1 ImagePro 透明边裁切（`ab824557`）**：`ImageAlphaBoundsCore` 源精度 RGBA8/RGBA16 内容判定
  (`alpha*255 > threshold*maxAlpha`)、padding 相交 clamp、半开区间内容 rect、结果状态
  changed/unchanged/noContent；`ImageAlphaTrimStore` 后台 512×512 tile 扫描（每 tile ≤2MB、150ms 去抖、
  取消/代数/文档 revision 重试、100MP 拒绝、动图拒绝）；`setCrop` 一次 undo 不迁移对象；Sheet 阈值/边距/
  全画布/尺寸摘要与预览；OpenRaster 导出写 stack/层裁剪尺寸，同时修复 `ImageTransforms.cropped` 的
  Y 翻转假设（`CGImage.cropping(to:)` 实测左上原点）及导出 cropRect 不一致；`image-alpha-trim` 27/27，
  `image-crop` 14/14、`image-ora` 21/21 回归。**经验**：裁剪像素断言发现旧 helper 反向翻转；ORA 层名称
  来自原文件名（夹具别硬编码 "Base"），隐藏层/偏移场景要选真正被覆盖的像素检查。
- **⑦-1 XLSX 冻结窗格实际显示（`a3fb2229`）**：`SpreadsheetPaneLayoutCore`（Foundation-only 进 harness）
  四区 topLeft/top/left/main、原始 R/C、独立行号栏 34pt、隐藏列过滤、结构行高/列宽、前缀和+二分可见区、
  跨冻结边界合并只读降级、超 50%/单行超视口 `frozen-layout-fallback`；Viewer 接入四区渲染与统一
  原始 CellRef 编辑/命中，R=0 XLSX 首行随内容滚动且不参与排序/筛选（独立排序菜单），CSV/TSV 保留
  固定首行；降级横幅 + 恢复设置入口，放大自动恢复；诊断桥 `GET /spreadsheet/panes` +
  `POST /spreadsheet/panes/action` 注入视口/滚动、hitTest、真实排序/筛选/编辑/保存；离屏快照
  `sheetfrozenpanes`；`sheet-frozen-panes` 31/31，`spreadsheet-writeback` 27/27、`spreadsheet-format`
  9/9、`xlsx-structure` 17/17、`xlsx-large-sheet` 13/13 回归。**经验**：列宽 `<col min>` 是 1 基，
  `loadColumnWidths` 旧实现直接当 0 基导致首列丢宽度、滚动范围被算小；异步 load 期间切换文件可能把旧
  大表回灌新查看器，`SelectedTabContent` 必须 `.id(sheetURL)` 重建 Viewer；闭包诊断动作要随 layout
  rebuild 重新捕获当前 `fileURL`；R=0 无匹配时首行占位不应把空态判成有数据；视口高/宽夹取需在测试里
  按内容尺寸算，否则尝试滚动会被自然 clamp。
- **构建/闸门**：harness 7954/0（新增 Core 测试 + 静态闸门/本地化 8188 键/What's New 0.9.30 均通过）；
  Debug clean build 0 警告、Release 构建（arm64，前次 clean 后全量）0 警告；发版闸门 `f2eb19cd`（Release
  增量构建零警告 + smoke 48/48）与本地双架构 Release 0 警告签名上传已在发版补记记录。
  额外清理 `fix(v0.9.30): clear new-code compiler warnings`（`1fe9ba37`）处理 PrivacySettings 默认参数、
  trim tuple/enum 警告、capture self 与无用变量。**环境口径**：`workflow-edit` 默认前台实例跑出
  「全程没有占住前台」预期失败，`--no-activate` 下 15/15；其余相关回归全过。
- **已知边界（本版不宣称）**：冻结窗格只接现有 Structure 的冻结行/列、隐藏列、列宽/行高/合并/超链接，
  Core 支持隐藏行但现有 OOXML 结构模型尚不暴露；冻结视图降级不改 XML；R=0 行为变化已在 UI 状态条和
  三语文案说明。无 Rust 改动、无新同步域、无新 Agent 工具（`/spreadsheet/panes*` 仅自动化诊断）。

### v0.9.30 发版补记（2026-12-16）

- 用户明确说「发」。`feat/v0.9.30` ff 合入 main 后，在 main（`42ca102c`）跑 `scripts/release-gates.sh 0.9.30`：
  回执提交 `f2eb19cd`（`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；其余默认 skipped）。
- `scripts/release.sh 0.9.30` 从 main 建 `release/v0.9.30`，冻结提交 `1e235233`（版本 0.9.30 / 构建 671，
  CHANGELOG 冻结、website zh/en/llms/sitemap 同步），推 release 分支；脚本内 harness 7954/0、What's New、
  本地化/约定/路由静态门与 `check-rust.sh`（fmt/clippy/test）全过。`release-local.sh` 用稳定证书
  `Desire Local Signing`（root `f72cd37e...`）完成 arm64/x86_64 Release 构建（均 0 警告）、签名、打包、
  上传与回验：arm64 70,684,382 B（`895ae9de...`）、x86_64 73,994,949 B（`abd16542...`）、`SHASUMS256.txt`
  195 B、`rollout.json` 35 B；tag `v0.9.30` → `1e2352330ea27502dfafe1676523d23469f905b8`，Release
  https://github.com/browser-rs/Desire/releases/tag/v0.9.30 。差量包未构建（可选）。
- 发版后 `release/v0.9.30` ff 合回 main 并推送到 origin；`git fetch` 取回本地 tag。冻结偏好清理与用户
  `aiActiveProfileID` 核对正常。**经验**：`release-gates.sh` 的 Release 增量构建与 `release-local.sh` 的
  双架构全新 DerivedData 编译都会在 16GB 机器上耗时较长（本次 arm64 ~12 分钟、x86_64 约 13 分钟），
  期间不要并发跑会抢占构建/实例的测试；发版脚本各阶段幂等，可 `--from` 续跑。


## v0.9.31 增补（2026-12-16）

**主题「解释得清 · 等得明白 · 恢复得住」**（P0：A-01 权限决定解释 + F-02 工作流失败分类；P1：W-02 未知副作用恢复 + B-02 下载恢复状态 + O-02 XLSX 公式缓存/重算诚实）。
五项全部在 `feat/v0.9.31` 落地、各自提交、定向验收通过；**实施完成待发版**（用户尚未说「发」，未运行发版闸门、未签名/打包）。实际数字与五维证据见 `docs/ROADMAP-0.9.31-PLAN.md` §10.1。

- **A-01 权限决定解释（`555721e6`）**：`ApprovalDecisionCore`（`Outcome`/稳定 `ReasonCode`/`Explanation` 规范化去重排序 + 未知码容错解码）进 harness；真实 `AgentSessionStore.gate` 分支把站点/全局规则与 allow/deny、forceConfirm、访问档、污点、hook、购买/破坏性守卫、恢复/批量、DPP、自动编辑、白名单等执行时快照传给 `explanation`；`ApprovalHistoryEntry`/`PendingToolApproval`/`PendingApprovalSnapshot` Optional 字段手写 Codable 兼容旧记录；`ToolApprovalBar`、恢复条、能力页历史显示本地化原因与"旧记录未保存依据"；桥 `/approvals/history`、`/agent/approvals`、`/approvals/simulate` 同源，快照 `approvalreasons`；`approval-explain` 13/13。**经验**：`defaultAsk` 需在存在 `dangerousRisk` 时同样追加；敏感测试断言只检查 `explanation` 字段，不能扫整份含 `argumentsSummary` 的响应；旧历史 `explanation=nil` 不得用当前策略重建。
- **F-02 工作流失败分类（`b465db4e`）**：`WorkflowFailureCore` 九类失败码与 `pageActionAttempted/outcomeKnown/retryable`；断言失败判断需先于目标缺失（否则 `assert: selector-exists` 被误分 `target-not-found`）；click/input/select 脚本改 `querySelectorAll` + 可见过滤，多匹配返回 `ambiguous-target` 不点击；`performStepWithRetry` 只在 `retryable && !pageActionAttempted` 继续；`WorkflowRunStep` Optional 字段兼容旧历史；运行结果/历史本地化失败说明与 AX ids；`/workflow/run`、`/workflow/runs`、离线/定时/Webhook 同源；快照 `workflowfailure`；`workflow-failure` 12/12，workflow-params/assert/flow/webhook/vars 回归通过。**经验**：筛选/测试中导航到同 URL 不重载时计数器不清零，需显式重置；多处序列化（手动/离线 run）都要同步字段，别只补一处。
- **W-02 未知副作用恢复指引（`81997b20`）**：`UnknownRecoveryCore` 从 ledger + checkpoints 生成脱敏 unknown/started 条目（含合成缺 ledger 的调度 checkpoint），`completed/retry/cancel` 原子写 ledger/checkpoint 与 resolvedBy/resolvedAt 审计，非法/未知/已解决零写；`SideEffectLedgerEntry` Optional 解决字段兼容旧账本；`ResidentJobStore.resolveUnknown` 持久化；`/resident/status`、`/resident/away-summary` 增脱敏 `unknownSideEffects`，新增 `POST /resident/unknown/resolve` 与 DEBUG `POST /resident/unknown/simulate`；JobsPanel「Unknown side effects — check before retrying」区与按钮 AX ids；快照 `residentunknown`；`resident-unknown-recovery` 13/13。**经验**：不要只依赖真实运行会话造 unknown fixture（还要合成 checkpoint 缺 ledger），也不能在审计/桥/快照里放参数原文或秘密。
- **B-02 下载恢复状态说明（`e5c842e3`）**：`DownloadRecoveryCore` 派生阶段与 `keepsPartialBytes/resumableAfterRestart/canResume`，`DownloadPanel.statusLine` 与 `/downloads` 字段同源（AX `downloads.recovery.<id>`）；`restartFromSource` 与 URLSession `resumeAction`/`attachURLSessionTask` 保持同一下载 ID，`pendingResumeIDs` 公开不可变且 remove/cancel 清空；Rust 下载引擎在无显式 proxy 时对本机回环 URL 直连（hyper-util 的 macOS 系统代理读取忽略 ExceptionsList，系统代理指向未监听端口时本机下载全部 connect 失败）；`download-recovery` 14/14，`download-resume` 8/8、`download-queue` 7/7 + 跨重启 8/8、`download-validator` 5/5、`spreadsheet-writeback` 27/27 回归通过。**经验**：URLSession 行此前没有 `resumeAction`，立即暂停→恢复会卡住；挂起/断点阶段必须真实接线；E2E 用 `/sidecar/override` 临时禁用 sidecar 覆盖 URLSession 路径后必须恢复原路径并校验。
- **O-02 XLSX 公式缓存/重算状态诚实（`cd4c0e90`）**：`SpreadsheetFormulaCore` 容错解析 `<calcPr>` 并汇总公式/共享/数组/缓存展示数与 `cachedOnly/recalcOnOpen/recalcManual/noFormulas`（manual 优先），`SpreadsheetReader.Sheet` 加 `calcSettings`；查看器状态 chip（`spreadsheet.formula.status`）与缓存说明、保存成功同步 `fullCalcOnLoad=true`、不计算/伪造缓存值；`/spreadsheet` 增 `calcSettings/formulaSummary` 保留旧字段；快照 `sheetformulastatus`；`xlsx-formula-status` 13/13、`spreadsheet-writeback` 27/27 回归通过。**经验**：`calcPr` 缺失/单引号/属性和属性乱序都要容错；切文件后异步加载需重置每表状态。
- **验证/流程记录**：`tests/run.sh` **8001/0**（本地化 8268 键三语齐全、What's New 37 条最新 0.9.31、约定 1563 文件零违规、桥路由检查通过）；定向 `approval-explain` 13/13、`workflow-failure` 12/12、`resident-unknown-recovery` 13/13、`download-recovery` 14/14、`xlsx-formula-status` 13/13；回归 `download-validator` 5/5、`download-resume` 8/8、`download-queue` 7/7 + 跨重启 8/8、`spreadsheet-writeback` 27/27；Rust `fmt`/`clippy -D warnings`/`test -p desire-ext-download` 11/11；改动后 Debug 构建通过且日志无 warning/error。**尚未发版**：等用户明确说「发」后走 `release-gates.sh 0.9.31` + `release.sh 0.9.31`（本地稳定签名双架构），`check-rust.sh` 全工作区门在发版时执行。
- **已知边界（本版不宣称）**：A-01 只读解释，不改变 gate 优先级/不扩权；F-02 旧历史缺字段按 Core 重算仅展示，可能已派发动作的失败不会自动重试；W-02 `cancel` 只停止后续/不再恢复，不承诺撤销已发生的外部副作用；B-02 恢复字段均派生不改历史编码，Rust 引擎仅对无显式代理的回环地址直连；O-02 永不本地计算公式，只展示缓存值与重算设置。无新 Agent 工具、无新同步域、不触碰安装版/不重开沙箱。


### v0.9.31 发版记录（2026-12-17）

- 用户明确说「发」。`origin/main` 经 `gh api`/SSH `ls-remote` 核对 `5381c4c8`；`feat/v0.9.31` ff 合入 main `a91a1a5d`；`scripts/release-gates.sh 0.9.31` 回执提交 `f2414e4b`（Release 增量构建零警告 + 冒烟 **48/48**；harness/190/agentEval/perf 默认 skipped）。
- `scripts/release.sh 0.9.31` 建 `release/v0.9.31`，冻结提交 `a37d4652`（版本 0.9.31 / 构建 **672**，website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8001/0**、`scripts/check-rust.sh` 全过、What's New/本地化/路由/回执校验通过。`release-local.sh` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）构建双架构 Release（各 0 警告）、签名、打包、上传并回验：
  - arm64 `Desire-v0.9.31-macos-arm64.zip` 70,855,972 B SHA-256 `174a77fea6a513f7629684d5e9a77ed70e5d94a87328ae9b72dcf58781426127`
  - x86_64 `Desire-v0.9.31-macos-x86_64.zip` 74,174,606 B SHA-256 `11fce291eb8dce781dfd834124ca97362ba0a6cf38b9893e848fb60e26a22d94`
  - `SHASUMS256.txt` 195 B SHA-256 `b11b1704ebb746d4a0daf90307ee83a6217ced1f2ab82aa00e62eb186815ffcc`；`rollout.json` 35 B SHA-256 `1cea5c76c024979c1ae1db6af3865c9ab09d610ccab6f7ef1a5ddab2d279bab7`
  - 远端 digest 与本地一致，解包/版本/架构/签名校验通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）；tag `v0.9.31` → `a37d4652`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.31
- `release/v0.9.31` 已 ff 合回 main 并推送；发版回填已更新规划稿/路线图/候补池与本文件。**经验**：16GB 机器本地双架构 Release 构建约 33 分钟，期间不要并发跑构建/测试；release 分支隔离后 main 只带回冻结版本/CHANGELOG/website。

## v0.9.32 增补（2026-12-17）

**主题「改得安全 · 留得完整 · 说得明白」**（P0：V-02 预览取消生命周期 + O-03 DOCX/PPTX 源版本冲突；P1：O-04 PDF 涂黑自动验证 + I-02 PSD/ORA 导出降级摘要 + B-03 隐私作用域矩阵/WebApp 接线）。
五项全部在 `feat/v0.9.32` 落地、各自提交、定向验收通过；**实施完成待发版**（用户尚未说「发」）。实际数字与边界见 `docs/ROADMAP-0.9.32-PLAN.md` §16.1。

- **V-02 预览取消生命周期（`ed0a7835`）**：`VideoPreviewLifecycleCore` 票据/取消/取代/旧快照/释放计数；`rebuildPreview` 每 await 后校验、最终同一主 actor 同步提交（无 await 插在检查与替换 item 之间），`lastPreviewSources` 应用时才更新；`/video/state`/`/videopro/diag` 暴露 `previewLifecycle`，DEBUG `POST /video/preview/hold` 门闩；`video-preview-lifecycle` 16/16，video 回归通过。**经验**：同步提交点必须在最后一个 await 后、替换 item+seek 之前；徽标 `VideoPreviewStatusBadge` 复用离屏快照。
- **O-03 源文件版本冲突（`559236af`）**：`OfficeSourceVersionCore`/`IO` 流式摘要与 `OfficeSourceSnapshot` 临时副本，冲突 Sheet Reload/Save Copy/Cancel 接入三个编辑 Sheet；桥端点可选 `expectedSha256`、成功回 `sourceSha256`；冲突不碰源与旧 `.bak`；`office-source-conflict` 17/17。**经验**：同 mtime/size 替换必须靠摘要；冲突另存必须基于打开快照而不是当前外部版本；`SourceState` 类型在 IO 中需用类型别名暴露给内部签名（private typealias 会触发结果类型访问级错误）。范围边界：DocxRevisionPanel/PPTXCropSheet 仅桥守护。
- **O-04 PDF 涂黑验证（`97f9a099`）**：`PDFRedactionVerifyCore` + PDFKit 独立回读/暗采样；修 `PDFSecurity` 栅格页 `NSImage(cgImage:size:)` 用显示点数而不是 2x 像素尺寸（否则输出页被裁成白页/2x 页面），保留 2x 像素分辨率；失败删除输出并源不动；`/pdf/redaction/verify`、报告 Sheet、快照；`pdf-redaction-verify` 16/16。**经验**：验证采样要独立于写入对象；输出页 bounds 必须与原页点数一致；`PDFPage(image:)` 的逻辑尺寸决定页面缩放，不能只 `setBounds`。
- **I-02 PSD/ORA 降级摘要（`06441be6`）**：`ImageExportIntegrityCore` 稳定 NoticeCode/计数/桥 JSON；PSD/ORA result 增 notices，ORA 在 warning 产生点同步记 code；Session 报告 + 仅 hasLoss 弹 `ImageExportReportSheet`；桥统一 `exportReport` 保留旧字段；`image-export-integrity` 16/16。**经验**：不要从 warning 文本解析 code，就地记录结构化码；报告不含图层名/路径。
- **B-03 隐私作用域（`9b5e6fee`）**：`PrivacyScopeCore` 35 行矩阵 + `/privacy/scope` + Settings Sheet/快照；`WebAppWindowView` 接 `applyPrivacySettingsStore` + `registerWebView`；扩展/离屏显式 notApplied；`privacy-scope` 18/18，cookie/webapp/extension 回归通过。**经验**：WebRTC JS 脚本挂在已创建配置上，关闭限制后既有 WebApp 窗口需关闭重开才恢复；说明文案与矩阵按真实行为（新窗口/新标签）修正，不宣称重载即时撤销。
- **验证/流程记录**：harness 最终 **8044/0**（本地化 8355 键三语齐全、What's New 38 条最新 0.9.32、约定零违规、桥路由检查通过）；Debug 构建 0 告警；相关回归全过；**未发版**，等用户说「发」后走 `release-gates.sh 0.9.32` + `release.sh 0.9.32`。

### v0.9.32 发版记录（2026-12-17）

- 用户明确说「发」。`feat/v0.9.32` ff 合入 `main`（`fa67859f`）；`scripts/release-gates.sh 0.9.32` 在 `main` 运行并提交回执 `da03b030`（Release 增量构建零警告 + 发版冒烟 **48/48**；harness/190/agentEval/perf 默认 skipped）。
- `scripts/release.sh 0.9.32` 从 `main` 创建并推送 `release/v0.9.32`，冻结提交 **`7483fe63`**（版本 0.9.32 / 构建号 **673**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8044/0**（本地化 8355 键、What's New 38 条最新 0.9.32、约定 1575 文件零违规、桥路由文档检查通过）、`check-rust.sh`（fmt/clippy/test）全过、What's New/回执校验通过。
- `scripts/release-local.sh 0.9.32` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）完成双架构 Release 构建（各 0 警告）、签名、打包、上传与回验：arm64 `Desire-v0.9.32-macos-arm64.zip` **71,111,837 B** SHA-256 `80d338224d553d92662122c4244c59496d548d0f3ee86f01b5ef36aada50e21b`；x86_64 `Desire-v0.9.32-macos-x86_64.zip` **74,464,865 B** SHA-256 `b679fa271de1ea0a96f947475dd99205ad9a873a14e49a5a5baf6bb94f1ca294`；`SHASUMS256.txt` 195 B SHA-256 `bf583f0d27044398344072882359847eeeaf6dddf09e927b930582c3c8ac749a`；`rollout.json` 35 B SHA-256 `c4856895c5d8aeb1cc2025d73f5768971b882a13eac9f2d53eca5a0b5cc3a795`。远端资产 digest 与本地校验三方一致；解包后两架构版本/构建/架构/签名验证通过；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。tag `v0.9.32` → `7483fe63`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.32 。
- 发版后 `release/v0.9.32` 已 ff 合回 `main` 并推送（`origin/main` = `7483fe63`），本地/远端 tag 已核对；回填更新 `ROADMAP-0.9.32-PLAN.md` §16.2、`ROADMAP.md`、`ROADMAP-BACKLOG.md` 与本文件。**经验**：16GB 机器本地双架构 Release 构建约半小时量级（arm64 ~12 分、x86_64 ~13 分 + 签名/上传/验），构建期间不改仓库/不切分支/不并发测试；发版后先验远端 tag/assets digest，再 ff 合回 main 并回填。

## v0.9.33 增补（2026-12-17）

**主题「追得到因 · 补得上缺 · 续得下去」**（P0 旗舰 W-03；P1 B-01/A-02/F-03/V-04/I-05/W-06）。七主题七项全部在 `feat/v0.9.33` 落地、各自提交、定向验收通过；**实施完成待发版**（用户尚未说「发」）。实际数字、偏差与验收见 `docs/ROADMAP-0.9.33-PLAN.md` §14。

- **B-01 标签生命周期（`452a620b`）**：`TabLifecycleCore` 状态真值表/计数守恒/只读无 WebView 创建；`TabManager.lifecycleReport` 只用非创建属性；`GET /tabs/lifecycle`、`TabOverviewView` 胶囊 + Window「Tab Lifecycle…」+ `TabLifecycleSheet`（激活等待标签）；`tablifecycle` 快照；`tab-lifecycle` 19/19；`tab-restore-safety` 12/12、`tab-restore-forward` 16/16。**经验**：挂起空白新标签即使 `savedState` 存在也应判 `waitingNewTab`，不能因为有保存状态就报 `waitingActivation`。
- **A-02 记忆来源追溯（`bf317aba`）**：`MemoryProvenanceCore` Origin/Activation/ScopeMove 归一化；`MemoryFact` Optional `origin`/`sourceConversationID` 手写兼容；抽取/工具/显式写入带 origin，旧 `source` 保留；`MemoryProvenanceView` 显示档案/作用域/来源/激活并打开原会话；`MemoryScopeCorrectionSheet` 只允许 global/当前 host，二次确认、invalid/unchanged 拒绝、不自动升 global/不跨档案；`GET /memory` 增 provenance/`summaryRefs` 保留 `summaries`；`memory-provenance` 14/14；`memory-scope` 9/9、`memory-profile` 20/20。**经验**：不要用 `source` 标题猜会话/来源；scope 纠正必须明确用户选择并二次确认。
- **F-03 DPP 健康原因（`1107a064`）**：`DPPAdapterHealthCore` 分类 `site-layout/login-required/page-error/legacy-unknown`；只有 `site-layout` 计入 3/8 自动停用，登录墙/页面错误记录原因/计数/指引但不误停用；`DPPAdapterStore.Health` Optional `lastFailureKind/failureKinds/autoDisabledAt` 自定义 Codable 兼容旧记录；`collectPage` 区分空态/登录墙/执行失败；`DPPAdapterHealthBadge`、`/dpp/adapters` 字段、DEBUG `kind`、`dppadapterhealth` 快照；`dpp-adapter-health` 13/13、`dpp-recovery` 9/9。**经验**：`collectPage` 的报告点要覆盖单路径/分页/无限滚动所有出口，避免旧行为在分支里漏记；未知 kind 回落 site-layout。
- **W-03 运行关联 Trace（`ba7b762c`，P0）**：`RunTraceCore` 状态真值表 + 显式边图 + 缺引用 missing + 64 节点截断 + refs 白名单过滤；`RunTraceService` 只读组装现有 Store/checkpoint/UnknownRecovery；`RunTraceSheet` 三入口（JobDetail `jobs.trace`、任务历史 `task.run.trace.<id>`、工作流历史 `workflow.run.trace.<id>`）与 Job 详情嵌套；`GET /trace` 四选一 UUID、`invalid-query`/`not-found`；四类记录 Optional `traceID` 传播（定时触发→链/工作流/后台 agent→链步骤/重试复制）；列表行带 traceID；`runtrace` 快照；`run-trace` 27/27；回归 `job-chain` 58/58+E82、`task-run-history` 13/13、`task-triggers` 31/31（锁屏跳过 3 项）、`workflow-failure` 12/12、`resident-unknown-recovery` 13/13。**经验**：Trace 只按共享 traceID + 显式 `startedJobIDs`/`retryOf`/产物/审批/未知恢复边连接；旧 nil 以查询对象自身为根且不反向拉入父链；`coalesced` 未知副作用与 checkpoint 不要重复造确认节点；retry job 要在服务层挂回触发 run，否则会成为额外 root。
- **V-04 VideoPro 导出诊断/校验/重试（`20d82225`）**：`VideoExportDiagnosisCore` 阶段/失败码/指引/回读问题和容差（默认 max(0.35, 2 帧)）；`VideoExportAttempt` 统一管线：空时间线/缺失源/目标冲突预检→同目录隐藏临时文件（**保留原扩展名** `.partial.<ext>`，否则 AVURLAsset 回读报不可读）→`AVURLAsset` 回读校验→原子落盘，不覆盖既有文件；直接导出/预设/队列/分段共用；`VideoExportQueue` 失败项 `retry` 新 job(retryOf/traceID)、done 段不重跑；`VideoExportFailureView` + `exportReport` + 结构化 `exportQueue`（保留旧 `queue`/`export`）；DEBUG `/diag/video-export/hold`；`videoexportfailure` 快照；`video-export-diagnosis` 19/19；`video-alpha-export`/`video-frame-export`/`video-mix-snapshots`/`video-preview-lifecycle` 回归通过。**经验**：临时文件保留扩展名是回读兼容前提；目标冲突要在预检和 move 前双检；队列取消测试要等编码完成进入 hold（progress≈1）再取消，避免撞上引擎取消路径时序；`video-pro` 全量 201/202 的唯一失败为代理删除后预览回退原片（未改动代理/预览路径，属存量/环境观察）。
- **I-05 ImagePro 批量修图 manifest/取消/补跑（`77241814`）**：`ImageBatchEditManifestCore` 路径/计划/状态/校验/回读规则；`ImageBatchEditStore` 重写：`Edited/manifest.json` 初始+逐项原子更新前 `.bak`、失败清理本次目标、写后独立解码回读尺寸/格式/alpha、源只读；`JobControl.cancel` 分支；`retryFailed` 只补 failed（复用 manifest operation/额外 Optional `adjustJSON` 存非敏感参数，retryOf/traceID）；`POST /image/batch-edit/retry`、`GET /image/batch-edit/manifest`、JobDetail 摘要/Retry、`imagebatchdetail` 快照、DEBUG hold（含 `next:true` 预挂/`clear`）；`image-batch-retry` 20/20；`image-crop`、`image-alpha-trim`、`image-ora` 回归通过。**经验**：E2E 启动后再设置 hold 有竞争，调试门闩支持 `next:true` 才能在首项后确定性挂起；`imagepro --section tools --allow-inactive` 39/40 唯一失败为合成事件裁剪框拖拽（无前台依赖环境）。
- **W-06 Office 批量转换 manifest/取消/补跑（`6e378570`）**：`OfficeBatchManifestCore`；`OfficeBatchStore` 重写 `Converted*/manifest.json`+`.bak`、逐项转换/失败清理目标/输出大小回读、源只读、取消当前项完成后保留成果/剩余 cancelled；`JobControl.cancel` 分支；`retryFailed` 只补 failed、复用 format/recursive；`POST /office/batch/retry`、`GET /office/batch/manifest`、JobDetail/快照、DEBUG `/diag/office-batch/hold`（`next`/`clear`）；`office-batch-retry` 18/18；`office-source-conflict` 17/17；`job-chain` 核心链/E82 通过（测试期望已允许 officeBatch 输出目录新增 `manifest.json`/`.bak`）。**经验**：既有 job-chain 对 officeBatch 输出目录只列 `hello.pdf` 的断言需随 manifest 预期更新；Queue/Office manifest 共享恢复不变式但各自小 Core/Store，不抽平台。
- **验证/流程记录**：最终 `tests/run.sh` **8119/0**（本地化三语、What's New 最新 0.9.33、约定/路由/定向登记静态闸门、纯逻辑单测含七项 Core）；七项定向 `tab-lifecycle` 19/19、`memory-provenance` 14/14、`dpp-adapter-health` 13/13、`run-trace` 27/27、`video-export-diagnosis` 19/19、`image-batch-retry` 20/20、`office-batch-retry` 18/18；相关回归通过（见上）；Debug 构建 0 警告（`build` 已验，clean 复验在收口中）。**未发版**：未运行 `release-gates.sh 0.9.33` / `release.sh 0.9.33`，等用户明确说「发」；`feat/v0.9.33` 仅本地提交、未推送；用户偏好/安装版未触碰。

### v0.9.33 发版记录（2026-12-17）

- 用户明确说「发」。`feat/v0.9.33`（`636292ea`）已 ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.33` 回执提交 **`d5b9880e`**（`releaseBuild=passed` 增量 Release 构建零警告 + `smoke=passed` 48/48；harness/190/agentEval/perf 默认 skipped）。
- `scripts/release.sh 0.9.33` 创建并推送 `release/v0.9.33`，冻结提交 **`35672d0f56ae3e2e5cc465f9e6b2d87370e4a7d9`**（版本 0.9.33 / 构建 **674**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8119/0**（本地化 8492 键、What's New 39 条最新 0.9.33、约定/路由/定向登记静态闸门通过）、`check-rust.sh`（fmt/clippy -D warnings/test）全过、闸门回执校验通过。
- `release-local.sh` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）构建 arm64/x86_64 Release（均 **0 警告**）、签名、打包、上传与回验：arm64 `Desire-v0.9.33-macos-arm64.zip` **71,666,044 B** SHA-256 `a1c325aa54fb89a3f6e973433e50ff4ef5743e3fdc0bdd5c5a8a5ce7182492ab`；x86_64 `Desire-v0.9.33-macos-x86_64.zip` **75,059,977 B** SHA-256 `723b2529d6e6da03cc9d2a6ef0306063f6e7607832b8f70eeb9197553080060d`；`SHASUMS256.txt` **195 B** SHA-256 `6ac16f9d8d2f6dcf733f30eca79dd303355e2904c0ef6b3248c1be1c5b132704`；`rollout.json` **35 B** SHA-256 `f6171b3b84515886c79d3aa04ab52f9d8901398077a28526db4597819bc10a57`。远端 digest 与本地/三方一致；arm64/x86_64 解包版本/架构通过；x86_64 sidecar 架构校验通过（无 Rosetta 跳过执行握手）；差量包未构建（可选）。
- tag `v0.9.33` → `35672d0f`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.33 ；`release/v0.9.33` 已 ff 合回 main 并推送（`origin/main` = `35672d0f`）；发版回填更新 `ROADMAP-0.9.33-PLAN.md` §14.1、`ROADMAP.md`、`ROADMAP-BACKLOG.md` 与本文件。**经验**：本地双架构 Release 构建约半小时量级（arm64 ~12 分、x86_64 ~13 分 + 分发/签名/上传/验），构建期间不改仓库/不切分支/不并发测试；发版后先核远端 tag/assets digest，再 ff 合回 main 并回填；发版构建期间不要并发跑其他测试。

## v0.9.34 增补（2026-12-17）

- **范围与提交**：`feat/v0.9.34` 实现提交 `ed03907d`（规划 `c8b66d92`）；主题《查得准 · 接得稳 · 保得真》：B-05 同步失败分类/下一步/逐域重试、A-03 压缩/归档记录与预算内恢复、A-04 成本三态/预算未知态/归档用量账本、F-04 DPP Studio 只读校验与目标预览、W-05 研究简报证据/时间/失败来源/回读、V-01 VideoPro 导出等价抽帧/响度对照、I-03 ImagePro 几何保持/裁切蒙版/缩放导出/解码修复、O-06 Markdown/白板产物保持与回读（附 O-05 文档矩阵）。
- **验收**：harness **8240/0**（本地化 8662 键三语齐全、What's New 39 条结构正常、routes/action surface/约定零违规）；Debug 构建 **0 警告**；定向 E2E：sync-failure-nextstep **19/19**、dpp-studio-preview **21/21**、context-continuity **22/22**、research-evidence **12/12**、video-parity **17/17**、image-object-preservation **19/19**、office-preservation **9/9**；相关回归 14 套全过（dpp-forms / dpp-adapter / dpp-adapter-health / video-alpha-export / video-frame-export / video-export-diagnosis / image-crop / image-vector-mask / image-export-integrity / image-ora / markdown / pptx-export / pdf-export-pages / archive-search，共 248 ✓）。未发版、未合并 main。
- **可复用经验**：`Conversation` 新增 `lastCompaction`/`compactedUsage` 用 extension 手写 Codable + `decodeIfPresent`，保留 memberwise init 且旧会话安全；恢复归档时 `saveWithBackup` 写剩余归档 + `flushSync` 后才可被桥立即回读（清空归档也要冲刷 remove）；`readback` 标记写回后需二次解码确认；表格解析以“表头+分隔行”为条件并共享给 Markdown/白板导出，行内代码先占位保护；图像裁切需同时裁 masks、平移绝对规格、重映射归一化路径/矢量蒙版，缩放导出必须先取 cropped source；研究证据仅机械核验（引用编号/来源可读/逐字引文/时间分离），不做语义蕴含裁判；VideoPro parity 参考走 `composed(for:)`，直接导出旁路未统一前以显式 stale/差异报告为准。
- **边界**：DOCX/RTF 仍受 `textutil` 能力边界（表格/本地图可能不保留，warning 与 OFFICE-SUPPORT 已标明）；PDF 仍为 A4 几何切片非块边界规划；F-04 拾取器为只读选择器栏而非逐字段；A-04 成本分解 popover/轨迹视图未全面改接账本；W-05 E2E 用 DEBUG 夹具而非真实抓取/模型；未新增 Rust/同步域/Agent 工具名。
- **内置 URL 测试泄漏修复（2026-12-17）**：`38adb763`——`Tab.init` 在视图挂载前把 `desire://tools/videoEditor` 交给 `WKWebView.load`（`navigationDelegate` 尚为 nil），WebKit 按外部 scheme 调 LaunchServices 拉起 `/Applications/Desire.app` 并打开 VideoPro（实测跑 `video-parity` 时正式版被打开）。`InternalURLPolicy` 守卫 Tab/session 恢复，`TabManager.addTab` 路由内置 URL，WebView 策略遇 `desire://` cancel 并回调宿主机内页；`/new-tab` 与 research 命令去掉重复 open；回归测试 harness 8254/0、Debug 0 警告、video-parity 17/17，运行期间正式版 PID 不变且无 LaunchServices open 日志。
- **后续补全（2026-12-17，待发版期间）**：`f2ce923e`（`exportRaw` 走 `composed(for:)`，补齐视频音频 parity 测量，video-parity 17/17）与 `b515f09b`（A-04 成本分解 popover/桥接入归档账本，context-continuity 24/24；W-05 `researchbriefevidence` 快照与可复用详情视图，research-evidence 13/13；I-03 `objectPreservation`/`preservationMatrix` 桥字段与 `imageobjectmatrix` 快照，image-object-preservation 21/21；O-06 `WhiteboardImportCore` 统一本地/Gallery/桥 import、`/whiteboard/export` 扩 `html|markdown|pdf|board` 与 comments 附录、面板 Include Comments 开关，office-preservation 18/18；F-04 无 URL 页面 unsupported E2E，dpp-studio-preview 22/22）。补全后 harness **8252/0**、Debug 构建 0 警告；已关闭“成本分解未接账本 / W-05 缺快照 / V-01 exportRaw 未统一 / I-03 缺矩阵桥字段 / O-06 缺桥 import 与多格式导出”这几条；仍保留 DOCX textutil、PDF 仍几何切片、F-04 拾取器轻量、W-05 E2E 夹具、A-04 轨迹未接账本等边界。

### v0.9.34 发版记录（2026-12-17）

- 用户明确说「发」。`feat/v0.9.34`（含发版准备提交 `aa98140d`）已 ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.34` 回执提交 **`f6fccf48`**（`releaseBuild=passed` Release 增量构建零警告 + `smoke=passed` **48/48**；harness/190/agentEval/perf 默认 skipped）。
- `scripts/release.sh 0.9.34` 从 main 创建并推送 `release/v0.9.34`，冻结提交 **`2bcf5c09c120b811e5d36e31db072d5203a568a3`**（版本 0.9.34 / 构建 **675**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8254/0**（本地化 8681 键、What's New 40 条最新 0.9.34、静态闸门全过）、`check-rust.sh` 全过、闸门回执校验通过。
- `release-local.sh` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）完成 arm64/x86_64 Release 构建（均 **0 警告**）、签名、打包、上传与回验：arm64 `Desire-v0.9.34-macos-arm64.zip` **72,208,157 B** SHA-256 `2bd215e9194b23b7c263013b0c1bc912eeb11c8aa92126d18cd63256cc913ac7`；x86_64 `Desire-v0.9.34-macos-x86_64.zip` **75,671,411 B** SHA-256 `2b0aae24f85632b5178080388e849e4242b257a9db249775f5107b1cf6dc79e8`；`SHASUMS256.txt` **195 B** SHA-256 `6aee8106d9fd2a656e745d32a51c629a8422512a0e67a578569d8fb95b0fce1f`；`rollout.json` **35 B** SHA-256 `a8fb05adf662f46d506e7bec83141ca3f3202dd04881eea95e817fbd9bcbb2d9`。远端 digest 与本地/三方一致；arm64/x86_64 解包版本/架构通过；x86_64 sidecar 架构校验通过（无 Rosetta 跳过执行握手）；差量包未构建（可选）。
- tag `v0.9.34` → `2bcf5c09`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.34 ；`release/v0.9.34` 已 ff 合回 main 并推送；发版回填更新 `ROADMAP-0.9.34-PLAN.md` §14.2、`ROADMAP.md`、`ROADMAP-BACKLOG.md` 与本文件。
- 清理测试痕迹：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`，无残留 dev/fake/xcodebuild 进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。

## v0.9.35 增补（2026-12-17）

**主题「运营有据 · 行动有界 · 交付有证」**（八主题全覆盖、侧重运营能力）：A-07 账号执行上下文、P-06 内容就绪预检、B-07 页面素材→战役清单、P-03 互动上下文与回复证据、F-05 DPP Studio 动作计划与本地 fill-only 试跑、W-08 确定性每日运营循环、V-07 渠道多画幅导出包、I-04 大图内存预算、O-08 打印分页与 PDF 块边界。九项在 `feat/v0.9.35` 各自独立 commit（`af8a0b2b`/`cfa1b3f4`/`ad5b353e`/`6ffa00bf`/`1ee51023`/`e873d651`/`74fdb423`/`8f0dd197`/`bd55eb51`），共享文件按 hunk/分段过滤 staging（最终索引与工作树逐字节一致）。**实施完成待发版**：未冻结、未建 tag、未上传资产、未跑 release 闸门。

- **A-07（`af8a0b2b`）**：`AccountExecutionContextCore`/`Service` 隔离/临时容器，缺失/停用/解绑/改绑/跨源/访客窗 fail-closed，不外泄 Cookie/容器 UUID；公共扫描 ephemeral；`promotion-account-context` 26/26。
- **P-06（`cfa1b3f4`）**：`PromotionContentReadinessCore` 确定性 blocker/warning/fingerprint；`evidenceRefs` Optional；Prepare 阻断/Check Readiness/桥/工具；`promotion-readiness` 26/26。
- **B-07（`ad5b353e`）**：`CampaignAssetCatalogCore`/Service，右键动态子菜单→本地复制/变体/manifest（`.bak`/200 条/去重/相对路径）；旧 assets 兼容；`browser-campaign-capture` 24/24。
- **P-03（`6ffa00bf`）**：`InteractionEvidenceCore` + `PromotionInteraction` Optional 锚点/回复证据/`contextAssessment`；搜索片段不冒充 thread-bound、缺作者/线程/账号/错号/已回复/过期阻断；DPP/fallback 唯一可见目标填充才记 dpp-fill/fallback-fill；手动/Agent 标记永非平台核验；回复台证据/阻塞展示与 `/promotion/interaction/reply` fill 校验；`promotion-interaction-evidence` 32/32。**经验**：同一 URL 的错账号测试需先换 query 才不被旧去重吞掉；桥证据参数只接受 manual/agent，dpp/fallback 只能由真实填充路径产生。
- **F-05（`1ee51023`）**：`DPPStudioActionPlanCore`/`DPPStudioTrialService`；effects/danger 分类与审批提示，仅 `local`+全静态 `fill` 可试填；先校验唯一可见目标再填充；页面 unsupported/loading/host-mismatch 优先于其他阻断；receipt 无值；`/dpp/studio/action-plan|action-trial`、计划区、`dppstudiotrial` 快照；`dpp-studio-trial` 26/26。**经验**：阻断码优先级需先判页面状态与 host，否则 about:blank 等夹具页会被其他条件抢先归类。
- **W-08（`e873d651`）**：`OperationsRunCore` dayKey 步骤/幂等/部分失败/通知去重，状态原子写 `operations/loop-state.json`+`.bak`（仅 ID/计数/码）；新增无 query 夹具源与 `/promotion/loop|loop/run|competitor/source`、builtin `operationsLoop`、循环卡；`operations-loop` 15/15。**经验**：两个源 `searchURL` 相同时 Store 会去重导致 noquery 步缺失，夹具需独立 `/search-noquery`；通知去重条件应为 `currentTodo <= previousTodo`（否则待办变少会误以为有新变化重复通知）。
- **V-07（`74fdb423`）**：`VideoChannelExportCore`/Service + `/video/edit action=channelExport`；横屏 x/juejin/v2ex、竖屏 xiaohongshu、可选 square，15/50/85% 或自定义封面，顺序导出校验+manifest（`.bak`，成功/失败/取消都写，不覆盖已有输出），本地默认画布非官方规格；`video-channel-export` 17/17。
- **I-04（`8f0dd197`）**：`ImageMemoryBudgetCore` 8/16-bit/层/蒙版/选区/撤销/导出缓冲区间与假设，位深未知低置信；`/image/memory-estimate`、`state.memoryBudget`、`/image/large/pending` range/assumptions；旧阈值与 estimate 不变；`image-memory-budget` 17/17。**经验**：ImageIO 没有 `kCGImagePropertyBitsPerComponent`，用 `kCGImagePropertyDepth`；假设文案本地化后 E2E 断言按数量/置信/差值，不认英文原文。
- **O-08（`bd55eb51`）**：`PrintPaginationCore` 原子避切贪心+超高拆分；Markdown→PDF 用 DOM 块+`WKPDFConfiguration.rect`+PDF 切片合成 A4；白板用卡片 rects；超 2000/坐标不可用/合成失败回退几何切片并显式 `pagination=geometric-fallback`+warning；`office-pagination` 13/13。**经验**：白板 PDF 为栅格页，E2E 不要做文本抽取断言，改验页数/A4/PDF 有效性；fallback 必须可解释不能静默假成功。
- **验证/流程记录**：`tests/run.sh` **8421/0**（本地化 8903 键三语齐全、routes/capture-actions/video-pro-actions/conventions/targeted 291 areas 静态门全过）；Debug 构建 `** BUILD SUCCEEDED **` 0 error/0 warning；九项定向 E2E 全过（26/26、26/26、24/24、32/32、26/26、15/15、17/17、17/17、13/13）；相关回归 markdown 18/18、pdf-export-pages 5/5、office-preservation 18/18、dpp-studio-preview 22/22、image-crop 14/14、image-export-integrity 16/16、video-parity 17/17、promotion-* 全过。`docs/BRIDGE.md`/`OFFICE-SUPPORT.md`/CHANGELOG/ROADMAP 已回填；真实平台 L3/L4 仍 `not_run`，白板 PDF 栅格与几何 fallback 边界如实记录。**未发版**：等用户明确说「发」后按 `release-gates.sh 0.9.35` + `release.sh 0.9.35`（本地稳定签名双架构）。

### v0.9.35 发版记录（2026-12-17）

- 用户明确说「发」。`feat/v0.9.35`（`c39b0359`）先 ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.35` 首轮回执提交 `abe269cf`（测试提交 `c39b0359`；Release 增量构建零警告 + smoke 48/48；harness/190/agentEval/perf 默认 skipped）。
- 首次 `scripts/release.sh 0.9.35` 在 What's New 闸门失败（缺 0.9.35 亮点记录；当时未提交/未推送/未构建）：回滚未提交的冻结改动，在 `release/v0.9.35` 补 7 条三语亮点与 14 个本地化键（`82c3adf7`，本地化 8917 键、What's New 41 条最新 0.9.35），重跑闸门得最终回执提交 **`5deaa5c4`**（测试提交 `82c3adf7`；`releaseBuild=passed` 增量 Release 构建零警告 + `smoke=passed` 48/48）。
- 重跑 `scripts/release.sh 0.9.35` 成功：`release/v0.9.35` 冻结提交 **`807ce9ea`**（版本 0.9.35 / 构建 **676**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8421/0**、本地化 8917 键、What's New 41 条、`scripts/check-rust.sh`（fmt/clippy/test）全过、回执/版本断言通过。
- `release-local.sh` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）完成 arm64/x86_64 Release 构建（各 0 警告）、签名、打包、上传与回验：arm64 `Desire-v0.9.35-macos-arm64.zip` **73,195,230 B** SHA-256 `16b292d076734f789f0f0b163e3e25cf2f9d9fb1fc9fe842705c5e7e1093be50`；x86_64 `Desire-v0.9.35-macos-x86_64.zip` **76,765,247 B** SHA-256 `ceafc480f2e5706f7312c5f1c5079065a88cf2810a73166acaab900ebe43966c`；`SHASUMS256.txt` **195 B** SHA-256 `7b66d44f367b90e3c5da3bd79047a5390710a3fd5b2ecaa5e96d2c42c7590033`；`rollout.json` **35 B** SHA-256 `e22b13bd63032be0672c75b72d3683197c9ab0059524aff46c444f7bbde3dd0b`。远端 digest 与本地/三方一致；arm64/x86_64 解包版本/架构通过；x86_64 sidecar 架构与签名校验通过（无 Rosetta 跳过执行握手）；差量包未构建（可选）。
- tag `v0.9.35` → `807ce9ea12d210e886c57d46c8947f76fea1d424`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.35 ；`release/v0.9.35` 已 ff 合回 main 并推送（`main` = `807ce9ea`）；发版回填更新 `ROADMAP-0.9.35-PLAN.md` §15/§15.3、`ROADMAP.md`、`ROADMAP-BACKLOG.md`、`README.md` 与本文件。
- 清理测试痕迹：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/测试进程与 8799/8877/8798 监听；未触碰 `/Applications/Desire.app`。**经验**：发版前先跑 `tests/check-whatsnew.py --require <version>` 与本地化覆盖；What's New/本地化为源码变更，补后必须重跑 `release-gates.sh` 绑定新提交回执，再续跑 `release.sh`。

## v0.9.36 增补（2026-12-18）

**主题「算得准 · 交得全 · 接得稳」**（八主题各一项）：P-07 运营指标来源/观测窗口/缺失值诚实（P0 旗舰）、B-06 扩展能力契约与运行时权限闸门、A-06 技能契约体检、F-07 DPP Studio 受控本地执行（F-05 第二阶段）、W-04 待跑队列跨进程接管、V-08 渠道交付包字幕/章节伴随文件与清单校验、I-07 `.desimage` 工程预检与链接源收集、O-09 办公打开前兼容预检。八项在 `feat/v0.9.36` 各自独立 commit（`95b090a7`/`bb5fcbaf`/`e05a8f83`/`c07b1cf6`/`72b6c5b0`/`b110287d`/`1b98ab6e`/`ba7b7b4d`），文档与本地化 `b1771860`。**实施完成待发版阶段记录**：未冻结、未建 tag、未上传资产、未跑 release 闸门。

- **P-07（`95b090a7`）**：`MetricProvenanceCore` + Optional `MetricProvenance`（手写 `decodeIfPresent`）/记录来源窗口，nil 缺失≠0，跨来源/窗口/时间倒序不可比；指标编辑/CSV 导入来源/窗口/备注列与坏行跳过；`/promotion/metrics/import|coverage`、报告/实验/平台统计口径、`metricprovenance` 快照；`promotion-metrics-provenance` 14/14。
- **B-06（`bb5fcbaf`）**：`ExtensionCapabilityCore` 单一矩阵/评估/运行时 gate；未声明敏感命名空间/可选未授予/不支持/越界结构化拒绝，旧包 legacy 标记放行；安装前/已装视图、`/extensions/capabilities` 与 `extensioncapabilities` 快照；附带修复新装/启用插件 content script 未挂到已有 webview 配置（`PluginStore.installContentScriptUserScripts` + 实时刷新）；`extension-capability` 12/12，`plugin-permissions` 16/16。
- **A-06（`e05a8f83`）**：`SkillContractCore/Service` 只读体检（占位符/var/工具/附属文件/触发冲突/风险/超长正文）；`useSkill` 附 `Contract warnings`（≤6 码、不阻断）；技能 Sheet、`/skills/contracts`、`skillcontracts` 快照，不返回正文；`skill-contract` 8/8。
- **F-07（`c07b1cf6`）**：`DPPStudioExecutionCore/Service` prepare/approve/execute；local 非 danger 白名单 fill/select/click，风险 click/navigate/open/mcp/upload/pressKey/模板值阻断；`confirm=true`+`planHash` 一次性 120s 内存票据，目标变化/失败也消费不可重放，回执无值；`/dpp/studio/action-prepare|approve|execute`、Sheet、`dppstudioexecution` 快照；`dpp-studio-execution` 15/15。
- **W-04（`72b6c5b0`）**：`ResidentQueueTakeoverCore` + 条目级 O_EXCL claim/心跳/过期/接管，running 永不自动接管；`ResidentJobCoordinator` 先 claim+markRunning，仅 `outcome.jobID != nil` 才移除队列/complete，否则释放保留 queued；DEBUG `/resident/queue/debug`；`resident-queue-takeover` 12/12，`resident-queue` 11/11、`resident` 13/13。
- **V-08（`b110287d`）**：`channelExport` 支持 subtitles（srt/vtt/ass × all/bilingual）/chapters sidecars，写 `sidecars/` 并回读校验；`Manifest.sidecars` Optional 自定义 `decodeIfPresent` 兼容旧 manifest；skipped/failed/cancelled 状态；Sheet 选项与结果行、`videochannelexport` 快照；`video-delivery-sidecars` 12/12，`video-channel-export` 回归通过。
- **I-07（`1b98ab6e`）**：`ImageProjectAuditCore/Service` 只读 audit（manifest 版本/缺层/缺蒙版/活动层/链接源缺失/变更/不可读/legacy/50MB 与 500MB 限制）与 collect 仅写新包、changed 需 `acceptChanged`、回读无 linked、源工程/源文件不变；`/image/project/audit|collect`、Project Health Sheet、`imageprojecthealth` 快照；`image-project-collect` 17/17，`image-link`/`image-object-preservation`/`image-export-integrity` 回归通过。
- **O-09（`ba7b7b4d`）**：`OfficePreflightCore/Service` 只读 ZIP/XML 特性扫描与稳定错误码（不改文件/不返回正文）；docx/pptx/xlsx 查看器入口/Sheet、`/documents/preflight`、`officepreflight` 快照；修正 OFFICE-SUPPORT 过期结构编辑说明；`office-preflight` 7/7，`office-preservation`/`xlsx-structure`/`office-source-conflict` 回归通过。
- **验证/流程记录**：`tests/run.sh` **8490/0**（本地化 8990 键三语齐全、What's New 42 条最新 0.9.36、约定/路由/格式/定向 299 areas 全过）；Debug arm64 clean build **0 警告**；八项新增定向 E2E 14/12/8/15/12/12/17/7 全过；回归批 promotion-*/extension-*/skill-history/dpp-studio-trial+preview/task-triggers/video-channel-export/image-*/office-* 全过；`videopro-subtitles` 31/35（4 项系统 Speech 合成超时环境项，如实记录未通过）。`docs/BRIDGE.md`/`OFFICE-SUPPORT.md`/CHANGELOG/ROADMAP/README/本文件已回填；真实平台 L3/L4 仍 `not_run`。**发版记录见下。**

### v0.9.36 发版记录（2026-12-18）

- 用户明确说「发」。`feat/v0.9.36`（`b1771860`）已 ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.36` 提交回执 **`bd7c5b31`**（`releaseBuild=passed` 增量 Release 零警告 + `smoke=passed` 48/48；harness/190/agentEval/perf 按默认 skipped；回执记录 commit `b1771860`）。
- `scripts/release.sh 0.9.36` 从 main 创建并推送 `release/v0.9.36`，冻结提交 **`52fe5d28`**（版本 0.9.36 / 构建 **677**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8490/0**、本地化 **8990** 键、What's New 42 条、`scripts/check-rust.sh`（fmt/clippy/test）全过、回执/版本断言通过。
- `release-local.sh` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）完成 arm64/x86_64 Release 构建（各 0 警告）、签名、打包、上传与回验：arm64 `Desire-v0.9.36-macos-arm64.zip` **73,736,602 B** SHA-256 `9c39489d8fbdfb6c06dd20cdf1184473d7ecd9f69e91e39b5a2d026b36db19a9`；x86_64 `Desire-v0.9.36-macos-x86_64.zip` **77,321,109 B** SHA-256 `9429b93a89b0a596ddb3f9f1db110d6d9d0f067fc05ee3c773a51388220f8e95`；`SHASUMS256.txt` **195 B** SHA-256 `49811a7f97e9cbf2b1f188bb94d059bc24452f25e8cfb49ba6fc9786aa8c2aa2`；`rollout.json` **35 B** SHA-256 `44b67205008ba2d4b01576d4c30fc8aa1e5a9cf66a8e4f06893c86ded0a952e0`。远端 digest 三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.36` → `52fe5d283901133a492e34d6f56f2b6f1e724602`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.36 ；`release/v0.9.36` 已 ff 合回 main 并推送（main=52fe5d28）；发版后回填更新 `ROADMAP-0.9.36-PLAN.md` §14/§14.1、`ROADMAP.md`、`ROADMAP-BACKLOG.md`、`README.md` 与本文件。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/构建进程与 8799 监听；未触碰 `/Applications/Desire.app`。


## v0.9.37 增补（2026-12-18）

**主题「交得清 · 验得实 · 回得去」**（八主题九项）：P-09 运营周报冻结与可交付证据包（P0 旗舰）、P-08 本地竞品变化历史、B-08 扩展可选权限显式授予/撤销、A-08 技能包导入只读预检与原子替换、F-08 DPP Studio 本地执行回执历史、W-09 待跑队列可见/可取消/满队列显式拒绝、V-09 渠道交付包只读完整性校验、I-08 ImagePro `.desimage` 原子保存/备份恢复、O-10 PDF 打开前只读兼容预检。九项独立提交 `83e78184`/`74f81b08`/`5aafcb97`/`18063e89`/`89a46289`/`6edfabd1`/`d579e337`/`78f6c1b0`/`f189e145`；**尚未发版**（等用户明确说「发」）。

- **关键实现口径**：P-09 快照/导出仅本地文件、不进入同步，导出先临时校验后移入且不覆盖；P-08 历史仅本机（`.bak` + 损坏回退），URL 变更清旧快照保留旧历史，legacy 只种子一条不伪造 hash/摘录；B-08 `Plugin` 手写 `decodeIfPresent` 兼容旧 JSON，授权仅限已声明且受支持 API（不含 host pattern），撤销即时生效，legacy 包继续兼容；A-08 预览只读，同名需 `confirmReplace`、warning 需 `allowWarnings`，先备份完整旧技能（最近 1 份）再 staging/swap，失败回滚，`restore-last` 可回；F-08 已知票据所有返回路径（含 `ticket-consumed`）记脱敏回执，未知 `ticket-missing` 不写，永不保存 fill/select 值；W-09 满 50 返回 `queue-full` 不挤掉最旧，running/活跃 claim 不可取消，stale/跨 boot claim 可清；V-09 只读不修复，流式 SHA-256；I-08 临时包回读+`.bak`+原子 swap，`recover` 需 confirm 且保留 `.corrupt-*`；O-10 只读报告不返回正文/值，附件未知给 nil 不改旧执行路径。
- **当版踩坑**：
  - macOS `FileManager.enumerator` 在 `/var/folders/...` 路径下返回 `/private/var/...` 绝对路径；用 `resolvingSymlinksInPath().path` 当 base 会因前缀长度不一致把相对路径截错。A-08 staging 校验统一 `standardizedFileURL` 后取相对路径才修好。
  - `VideoEditorStore.addSourceFiles` 异步探测完成后会 `syncProjectSources()` 更新 `SourceRef.addedAt`，若导出与探测并发，`projectChangedDuringRun` 会合法地变成 true；V-09 E2E 导出前等待 `state.sources` 探测完成再断言完整包无警告。
  - Swift 编译在 `PluginPermissionSheet` 使用不存在的 `PluginStore.shared` 时只报 "failed to produce diagnostic"；该 Store 由 `PluginPanel` 持有，Sheet 必须显式注入 `@ObservedObject var store: PluginStore`。
  - 共享实例批量跑回归时 `resident-e2e` 要求 specs/checkpoints 各 1，前序 area 留下的 resident specs 会让它失败；`pdf-form-create` 也可能读到前序 PDF 标签状态。两个 area 单独在全新封闭实例复跑均通过（13/13、15/15）。
- **验证记录**：`tests/run.sh` **8559/0**（本地化 9113 键三语齐全、What's New 43 条最新 0.9.37、约定/路由/定向 308 areas 全过）；Debug arm64 clean build **0 警告**通过；九项定向 E2E `promotion-report-snapshot` 16/16、`promotion-competitor-history` 12/12、`extension-optional-permissions` 14/14、`skill-import-preflight` 17/17、`dpp-studio-receipt-history` 12/12、`resident-queue-control` 14/14、`video-delivery-verify` 14/14、`image-project-save` 16/16、`pdf-preflight` 16/16；41 个相关回归 area 全过（共享实例批 39/41，`resident` 13/13 与 `pdf-form-create` 15/15 单独复跑通过）；未跑真实平台 L3/L4，未运行 release 闸门/未发版。


### v0.9.37 补充修复（2026-12-18）

- **活动 WebKit 下载误标“已暂停”**：`DownloadRecoveryCore.evaluate` 只把 `hasActiveTask`（URLSession/Rust 字典）视为在跑，WKDownload 只有 `resumeAction`，导致 state=inProgress、isPaused=false 的行落入 `pausedRestartRequired`；面板显示「已暂停 — 无续传断点；恢复将从头开始 67%」且进度条用 `appAccent`（红色）而非暂停橙色，文件其实在正常下载并完成。修复为 `hasActiveTask || hasResumeAction` 时返回 `transferring`；暂停/断点/恢复分支不变。新增 harness 用例与 `download-tab-switch` E2E 断言；harness 8559/0；`download-tab-switch` 8/8、`download-recovery` 14/14、`download-resume` 8/8（必须新实例单跑，`download-recovery` 的 sidecar override 失败会留下 `rustEngineDisabled=true`）、`download-queue` 7/7 + `download-queue-restart` 8/8 全过。


### v0.9.37 补充记录：更新后钥匙串密码（2026-12-18）

- 用户反馈每次更新后需输入一次密码（两台设备）。`securityd` 日志：每次 `replaceItemAt` 后出现 `ACL partition mismatch: client cdhash:<new> ACL ("cdhash:…", "teamid:F8JZTX6J52", …)`，用户已多次点“始终允许”但下一次更新仍弹。根因是自签 `Desire Local Signing` 无 Apple Team ID，macOS 26 的 Keychain partition 对无 Team ID 应用按每次构建变化的 cdhash 授权；固定证书根只稳定 designated requirement，挡不住 partition 校验（`docs/SIGNING.md` 旧结论已更正）。
- 行动：新增 `UpdateSigningPolicyCore`/接入 `UpdateChecker`，v0.9.37 保持旧自签作为桥梁以兼容 v0.9.36 自动升级，同时允许旧自签叶子升级到绑定 Team `F8JZTX6J52` 的 Apple 签名包、同 Team 证书续期、回滚旧自签备份；Xcode 已生成新 Apple Development 证书（Team F8JZTX6J52，有效期至 2027-12-05），v0.9.38 起用它签名后 keychain partition 命中 `teamid:F8JZTX6J52`，不再每次更新弹授权。harness **8559/0**。


### v0.9.37 补充修复：标签栏滚动到选中项（2026-12-18）

- 顶部标签栏大量标签时新开标签/切换标签不会滚入视野：`TabBar` 水平 `ScrollView` 加 `ScrollViewReader`，用 `TabPillFramesPreferenceKey`/`TabScrollViewportWidthKey` 判断选中 pill 是否越出可视区，只在必要时居中滚动（避免点击可见标签时抖动）；`VerticalTabBarView` 完整 `List` 与窄窗 `compactList` 同样按选中项滚动。Debug 构建通过；临时实例 AX 实测 16 个标签新开末项后末 pill 进入可视区、切回首个标签后首 pill 进入可视区。


### v0.9.37 发版记录（2026-12-18）

- 用户明确说「发」。`main` 基线 `5145189a`；`feat/v0.9.37` 经 `98ca6f1d` 合入 main；`scripts/release-gates.sh 0.9.37` 在 main（`98ca6f1d`）提交回执 **`e8723af4`**（`releaseBuild=passed` 增量 Release 零警告 + `smoke=passed` 48/48；harness/190/agentEval/perf skipped）。
- `scripts/release.sh 0.9.37` 从 main 创建并推送 `release/v0.9.37`，冻结提交 **`bf2ce175`**（版本 0.9.37 / 构建 **678**；CHANGELOG `[Unreleased]` 冻结为 `[v0.9.37] - 2026-12-18`，website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8559/0**、本地化 **9113** 键、What's New 43 条最新 0.9.37、`scripts/check-rust.sh`（fmt/clippy/test）全过。
- 签名：默认用旧稳定自签 `~/.config/desire-signing/env.sh`（`Desire Local Signing`，root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）作为 v0.9.36→v0.9.37 桥梁；新 Apple Development 身份已导出到 `~/.config/desire-signing/apple-env.sh`（Team `F8JZTX6J52`，identity SHA-1 `5080CCBB…`），v0.9.38 起切换。发版时移除了本地 `.git/config` 中 `url.https://github.com/.insteadOf git@github.com:` 强制 HTTPS 重写，SSH fetch/push 经 `~/.ssh/config` 的 `github.com` → `ssh.github.com:443` 工作。
- `release-local.sh` 完成 arm64 + x86_64 Release 构建（各 0 警告）、稳定签名、打包、上传与回验：arm64 `Desire-v0.9.37-macos-arm64.zip` **74,427,482 B** SHA-256 `1802eaa8ab80a2f9098063e5cddf207dfb3aaa5f55efd961c7d1f90a48897ccf`；x86_64 `Desire-v0.9.37-macos-x86_64.zip` **78,072,102 B** SHA-256 `e0581dbc2fa3362762541bc61dd1c94ecdb88e7fbd730ad6041f13ffbfb0ba68`；`SHASUMS256.txt` **195 B** SHA-256 `e8fc959d27db8c7f14f853671a6455bb0771c3cd2d3c130bf7e32c87398ab246`；`rollout.json` **35 B** SHA-256 `3d722a45850359c34116912bf3eb38a4229141d8545008f2a38a3c731e9f157c`。远端 digest 与本地/本地校验三方一致；arm64/x86_64 解包版本/架构通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.37` → `bf2ce175d7970e4aa5d3260a70527bfa913f36ff`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.37 ；`release/v0.9.37` 已 ff 合回 main 并推送；发版后回填 `ROADMAP-0.9.37-PLAN.md` §15.5、`ROADMAP.md`、`ROADMAP-BACKLOG.md`、`README.md` 与本文件。清理 `me.siwi.Desire.automation`、用户 `aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`、无 dev/fake 残留；未触碰 `/Applications/Desire.app`。

## v0.9.38 增补（2026-12-18）

**主题「带得走 · 核得清 · 改得稳」**（八主题八项）：P-10 运营周报交付包独立只读核验（P0 旗舰）、B-09 下载文件完整性基线与核验、A-09 技能目录整树版本快照与恢复、F-09 Studio 本地执行回执脱敏审核包、W-10 待跑队列暂停/恢复与取消等待者、V-10 VideoPro 工程 `.dtlpack` 自包含收集包、I-09 ImagePro `.desimage` 多代备份历史与指定恢复、O-11 办公源版本冲突保护全写入口覆盖。八项在 `feat/v0.9.38`（基线 `main` `6a7dc7be`，规划提交 `44bcf1c7`）各自独立提交：`f5e189e0`/`154fb7c0`/`2eaf3def`/`a86bea0e`/`4565b237`/`b53f0885`/`e0acf409`/`e07f3519`；**尚未合并 main、未推送、未跑 release 闸门、未发版**（等用户明确说「发」后按 `docs/SIGNING.md` 切 `apple-env.sh` Apple Development 并做 37→38 回放）。

- **P-10（`f5e189e0`）**：`PromotionReportPackVerifyCore/Service` 对已导出 `promotion-report-pack/1` 目录只读核验 manifest schema、文件缺失/大小/SHA-256、`report.md` 与 `report.json` 快照一致性及 `PromotionReportArchiveCore.verify(snapshot)`，额外文件仅 warning、绝不修复/重写；新增 `POST /promotion/reports/verify-pack`、Verify Sheet/入口、`promotionreportverify` 快照；`promotion-report-pack-verify` 14/14。
- **B-09（`154fb7c0`）**：`HistoryItem` 新增 Optional `sha256`（`decodeIfPresent` 兼容旧存档）；`DownloadVerificationCore/Service` 后台 1MB 分块流式 SHA-256，状态 verified/sizeOnly/noBaseline/missing/sizeMismatch/digestMismatch/unreadable；仅显式 `recordBaseline=true` 且无 hash 基线时记录，绝不改下载文件；新增 `/downloads/verify`、核验 Sheet、`downloadverify` 快照；`download-integrity` 14/14。
- **A-09（`2eaf3def`）**：`SkillTreeHistoryCore` + `SkillHistoryStore` 整树快照（`tree-history/<safeName>/<versionID>/manifest.json + files/`，最多 10 版、同内容去重、200 文件/4MB 单文件/16MB 总量）、文件级 diff、确认后原子整目录恢复并先备份当前树，旧 `.md` 历史保持可读可恢复；扩展 `/skills/versions`、diff/restore 与 `skillhistory` 快照；`skill-tree-history` 18/18，既有 `skill-history` 断言随整树语义更新。
- **F-09（`a86bea0e`）**：`DPPStudioReceiptExportCore/Service` 从 ≤50 条脱敏回执导出新文件夹 `StudioReceipts-<UTC>/`（`receipts.json` `dpp-studio-receipts-export/1`、`receipts.md`、逐文件 bytes/SHA-256 的 `manifest.json` `dpp-studio-receipts-pack/1`）；白名单键构造、永不包含 fill/select 值、`platformVerified=false`、不覆盖已有目录、空历史 `history-empty`；新增 `/dpp/studio/executions/export`、按钮/Sheet、`dppstudioreceiptexport` 快照；`dpp-studio-receipt-export` 12/12。
- **W-10（`4565b237`）**：`ResidentQueueControlCore` 启动闸门 + `jobs.residentQueuePaused` 持久化；暂停只阻止未开始条目出队/接管，不删除条目/不停运行中；恢复唤醒等待者并触发 `resumePending`；`waitForSlot(queueID:)` 在对应条目取消/清空时立即返回 `queue-cancelled`；新增 `/resident/queue/pause`、Jobs 队列区按钮、`residentqueuepaused` 快照；`resident-queue-pause` 8/8。
- **V-10（`b53f0885`）**：`VideoProjectPackCore/Service` 收集 `sources` + clip `sourceURL` + 非空 `colorGrade.lutPath` 到内容寻址 `files/<sha>.<ext>`，输出新目录 `<name>.dtlpack`（`manifest.json` + `project.dtl`）；缺失/不可读阻断、空间预检、1MB 流式复制+哈希、临时目录校验后改名、不覆盖/不改源；只读校验与打开映射（不改包）；新增 `/video/project/pack|verify|open`、编辑器入口与 `videoprojectpack` 快照；`video-project-pack` 20/20。
- **I-09（`e0acf409`）**：`ImageProjectBackupHistoryCore` + `ImageProjectPackageService` 保留固定 `.bak`/`recover`，成功保存把旧 `.bak` 轮换进隐藏 `.<name>.history/`（最多 3 份），损坏历史标注不崩溃；列出历史 + 指定恢复需 `confirm:true`、先校验临时副本再原子换入、失败回滚；`/image/project/backups`、`/image/project/recover` 可选 `backupID`、审计 Sheet、`imageprojecthistory` 快照；`image-project-history` 15/15。
- **O-11（`e07f3519`）**：`DocxRevisionPanel`（修订接受/拒绝、批注添加/回复/删除）、`PPTXCropSheet`（裁剪保存）、`PresentationViewerView`（删除批注）统一接入 `OfficeSourceSnapshot` 与 `OfficeSourceConflictSheet`（重载/另存副本/取消），冲突不写、不覆盖有效 `.bak`、另存基于打开快照；对应桥端点支持 `expectedSha256`，过期返回 `source-changed`，复用既有 `officeconflict` 快照；`office-conflict-coverage` 11/11。
- **偏差/边界**：`PresentationViewerView.replaceImage` 按 D8 仍写新文件不纳入本项；部分新 E2E 实际断言数低于规划预估（见规划稿 §14.3）；A-09 更新既有 `skill-history-e2e.py` 目录技能断言；O-11 复用既有快照夹具。
- **验证/流程记录**：`tests/run.sh` **8617/0**（本地化 **9184** 键三语齐全、What's New **44** 条最新 0.9.38、约定/路由/格式/定向静态门全过）；完整 Debug 构建通过（`CODE_SIGNING_ALLOWED=NO`，无 Swift 编译警告）；八项新定向 E2E 14/14、14/14、18/18、12/12、8/8、20/20、15/15、11/11 全过；相关回归见规划稿 §14.2（`task-triggers` 3 项锁屏环境跳过，非失败）；`docs/BRIDGE.md`、`OFFICE-SUPPORT.md`、`MODULE-VIDEOPRO.md`、`MODULE-IMAGEPRO.md`、`ARCHITECTURE-DECISIONS.md`、CHANGELOG/ROADMAP/README/Backlog 与本文件已回填；未跑真实平台 L3/L4，未运行 release 闸门/未发版。

### v0.9.38 发版记录（2026-12-18）

- 用户明确说「发」。`feat/v0.9.38`（`b86c78a7`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.38` 回执提交 **`90e04344`**（测试提交 `b86c78a7`；`releaseBuild=passed` 增量 Release 构建通过、1 处（日志计 2 行）非阻塞警告 `DownloadVerificationService.swift:78` main actor 隔离 `chunkSize`，`smoke=passed` 48/48；harness/190/agentEval/perf skipped）。
- 37→38 签名回放（发布前）：真实 v0.9.37 自签 Release 资产解包后在封闭实例 + 假 feed 中运行，临时 Apple-signed v0.9.38 副本作新包，`POST /update/install` 成功替换并重启；**15/15** 通过，日志命中 `apple-team-transition`，安装包 `TeamIdentifier=F8JZTX6J52`，未触碰 `/Applications/Desire.app`。
- `scripts/release.sh 0.9.38`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）创建并推送 `release/v0.9.38`，冻结提交 **`ef6a0519`**（版本 0.9.38 / 构建 **679**；CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8617/0**、本地化 **9184** 键、What's New 44 条最新 0.9.38、`check-rust.sh` 全过、闸门回执/版本断言通过。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB…`，Team `F8JZTX6J52`）完成双架构构建/签名/打包/上传回验：arm64 `Desire-v0.9.38-macos-arm64.zip` **74,839,688 B** SHA-256 `650e13c1734dc1758be08f836f136855f748a14004acc4588bf74311003347c2`；x86_64 `Desire-v0.9.38-macos-x86_64.zip` **78,522,556 B** SHA-256 `2546f149a9c2f95575b277b72351dd22adfa300111ec74a323c9ebe320236f3f`；`SHASUMS256.txt` **195 B** SHA-256 `e1149d109f2885f1854ef5d2093cf25db32272fa4b3da31f54f8cfabefc8cafc`；`rollout.json` **35 B** SHA-256 `d2cb785696ded0ebb4f0d407d3392aec4389df5ef58a2b21541a7ae3b18eb930`。远端 digest 与本地/本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手；两架构各有 1 处非阻塞并发警告；差量包未构建（可选）。
- tag `v0.9.38` → `ef6a05199f5cda00a09c679ae540adcb69237cc8`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.38 ；`release/v0.9.38` 已 ff 合回 main 并推送（main=`ef6a0519`）；发版后回填 `ROADMAP-0.9.38-PLAN.md` §15、`ROADMAP.md`、`ROADMAP-BACKLOG.md`、`README.md`、`SIGNING.md` 与本文件。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/测试进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。

## v0.9.39 增补（2026-12-18）

**主题《找得回 · 迁得走 · 管得清》**（八主题八项）：P-11 运营账号身份观测历史与变更审计（P0 旗舰）、B-10 下载文件重新定位与基线继承、A-10 模型服务档案迁移包、F-10 DPP 适配包更新前快照与回滚、W-11 待跑队列手动排序与优先级唤醒、V-11 缺失素材批量重链预检与应用、I-10 ImagePro 备份历史清理与历史版本另存、O-12 办公文档多代保存备份历史与恢复。八项在 `feat/v0.9.39`（基线 `main` `6d9b0ef7`，规划提交 `561dc29c`）各自独立提交：`b8a3dbfd`/`c77b2632`/`f664e70f`/`45931818`/`405588ae`/`b0f4a5e8`/`494e2677`/`7f1c1a2a`；**尚未合并 main、未推送、未跑 release 闸门、未发版**（等用户明确说「发」后按 `docs/SIGNING.md` 用 Apple Development `~/.config/desire-signing/apple-env.sh` 发版）。

- **P-11（`b8a3dbfd`）**：`PromotionIdentityHistoryCore/Store` 记录显式 verify 的脱敏元数据（changeKind 分类、300s 去重、账号 20/全局 200、损坏回退+loadWarning、删账号清理）；`GET /promotion/accounts/identity-history`、`POST /promotion/accounts/identity-history/clear`、账号行徽标/历史时间线 Sheet、`operationsidentityhistory` 快照；`operations-identity-history` 29/29。
- **B-10（`c77b2632`）**：`DownloadRelinkCore/Service` 对 completed 缺失下载做目标/大小/有 hash 时流式 SHA-256 校验，成功后更新 fileURL/filename 继承基线、失败零修改；`POST /downloads/relink`、Download 面板 Locate File…、`downloadrelink` 快照；`download-relink` 23/23。
- **A-10（`f664e70f`）**：`ModelProfilePortableCore/Service` + `desire-model-profiles/1` 导出/导入预览/应用（敏感头/Key 剥离、无 Keychain、冲突 rename/skip、只追加新 id/keychainAccount、不改 active）；`/ai/profiles/export|import/preview|import/apply`、设置入口/`modelprofileimport` Sheet；`model-profile-portable` 19/19。
- **F-10（`45931818`）**：`DPPAdapterHistoryCore/Store` 覆盖更新/saveDraft 前快照（8 份、失败 abort、manifest/hash 校验）、确认回滚先存 pre-restore 且默认禁用、pin 校验、remove 清历史；`GET /dpp/adapters/history`、`POST /dpp/adapters/history/restore`、设置页历史 Sheet/`dppadapterhistory` 快照；`dpp-adapter-history` 20/20。
- **W-11（`405588ae`）**：`ResidentQueueOrderCore` 排序重写连续 priority 持久化；`wakeQueueWaiters` 按队列新顺序唤醒；`POST /resident/queue/reorder`、Jobs 排序菜单、`residentqueueorder` 快照；`resident-queue-order` 15/15。
- **V-11（`494e2677`）**：`VideoMediaRelinkCore/Service` 扫描（≤4 层/≤3000、跳过隐藏/符号链接）同名+大小+类型/时长/宽高消歧、预览只读、apply 全量校验一次提交一步 undo；`SourceRef/SourceMedia` Optional `fileSizeBytes`（旧工程 nil 兼容）；`/video/project/relink/preview|apply`、素材池 `Relink Missing`/Sheet、`videorelink` 快照；`video-project-relink` 32/32。
- **I-10（`b0f4a5e8`）**：`ImageProjectBackupHistoryCore` 扩展 + `ImageProjectPackageService` delete/clear-invalid/export（confirm/临时复制校验/不碰当前与 `.bak`/invalid 不可 export）；审计 Sheet 统计与操作、`imageprojecthistorymanage` 快照、三桥端点；`image-project-history-manage` 17/17。
- **O-12（`7f1c1a2a`）**：`OfficeBackupHistoryCore/Service` + 全部 `.docx/.pptx/.xlsx` 原位写入口统一 begin/commit/rollback，旧 `.bak` 轮换 `.<name>.history`（3 份）、失败回滚；list zip 校验/restore confirm+快照+临时校验原子替换+选中保留；`/documents/backups|restore`、三查看器入口/Sheet、`officebackuphistory` 快照；非支持扩展旧行为；`office-backup-history` 17/17。
- **验证/流程记录**：`tests/run.sh` **8747/0**（本地化 **9331** 键三语齐全、What's New **45** 条最新 0.9.39、静态门全过）；Debug 构建 **0 警告**；O-12 相关回归 16/16、V-11 相关回归 5/5；CHANGELOG `[Unreleased]` 8 条、docs/BRIDGE/OFFICE-SUPPORT/MODULE-VIDEOPRO/MODULE-IMAGEPRO/ARCHITECTURE-DECISIONS/ROADMAP/BACKLOG/README 已回填；未发版、未推送。

### v0.9.39 发版记录（2026-12-18）

- 用户明确说「发」。`feat/v0.9.39`（`2abfc815`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.39` 回执提交 **`9844736a`**（`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped）；`release/v0.9.39` 冻结提交 **`8313cfb7`**（版本 0.9.39 / 构建 **680**，CHANGELOG/website zh/en/llms/sitemap 同步），已 ff 合回 main 并推送（main=`8313cfb7`）。
- `scripts/release.sh 0.9.39`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）脚本内 `tests/run.sh` **8747/0**、本地化 **9331** 键、What's New **45** 条最新 0.9.39、`check-rust.sh`（fmt/clippy/test）全过、闸门回执/版本断言通过。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB…`，Team `F8JZTX6J52`）完成双架构 Release 构建（各 0 警告）与签名/打包/上传回验：arm64 `Desire-v0.9.39-macos-arm64.zip` **75,434,846 B** SHA-256 `475f14f5cb7388191086d8d6e7229f4e303b251b80f6e1c738023a116cd78065`；x86_64 `Desire-v0.9.39-macos-x86_64.zip` **79,183,278 B** SHA-256 `1471bb611bfb34ef5816810fd86c84b786a366ad796616bf597bfb6cd220c783`；`SHASUMS256.txt` **195 B** SHA-256 `21cb8b2988b68b3c2642d97cfe9d7042531417f3cd50881ef4127610441c2faf`；`rollout.json` **35 B** SHA-256 `60f59366bf387a9bb22e345db844dea3e56a18613240e1c40379c1c62c900fcf`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。
- tag `v0.9.39` → `8313cfb767a186a5e5365c2c8ec9132250cf734e`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.39 ；发版后回填 `ROADMAP.md`、`README.md`、`ROADMAP-BACKLOG.md`、`SIGNING.md`、`ROADMAP-0.9.39-PLAN.md` §15 与本文件。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/测试进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。


## v0.9.40 增补（2026-12-19）

**主题《查得明 · 理得净 · 搬得稳》**（八主题八项）：P-12 运营日历冲突预检与批量改期（P0 旗舰）、B-11 下载库批量重链与失效记录清理、A-11 MCP 工具清单快照与变更审查、F-11 DPP 适配包历史差异与回滚预检、W-12 定时任务运行历史导出与保留清理、V-12 VideoPro LUT 体检与缺失 LUT 重链、I-11 图像预设库统一迁移包、O-13 办公备份历史清理与历史版本导出。八项在 `feat/v0.9.40`（基线 `main` `e1df77a1`，规划提交 `d733b35d`）各自独立提交：`51672cc7`/`8a7de814`/`208f750d`/`7c4eef26`/`bc280f0c`/`1774ab2a`/`d998e791`/`886f7663`；验证修复 `8c9f51f6`/`59c2434b`/`94d5729e`/`804f8720`；**尚未合并 main、未推送、未跑 release 闸门、未发版**（等用户明确说「发」后按 `docs/SIGNING.md` 用 Apple Development 发版）。

- **P-12（`51672cc7`）**：`PromotionCalendarConflictsCore/Service/Sheet` 8 类冲突规则/严重度排序/最多 200 条、建议避让（`no-slot` 不静默）、应用全量校验并整批拒绝剩余冲突；仅改草稿 `plannedFor/updatedAt` 一次持久化，不发布不改状态；桥 `/promotion/calendar/conflicts|reschedule/preview|apply`、日历徽标/Sheet、`promotioncalendarconflicts` 快照；`promotion-calendar-conflicts` 33/33。
- **B-11（`8a7de814`）**：`DownloadLibraryCore/Service` 文件夹扫描（≤4 层/≤3000）按 basename 匹配 + 字节基线 + `DownloadRelinkCore.plan`/probe 校验，唯一/多候选/缺失/无效摘要；`applyRelinkBatch` 全量复核后一次提交且不写文件；`removeMissingDownloads` 需 confirm 仅清 completed 非无痕缺失行；桥 `/downloads/library/preview|apply|clear-missing`、Repair Sheet、`downloadlibrary` 快照；`download-library-repair` 28/28。
- **A-11（`208f750d` + `8c9f51f6`）**：`MCPToolInventoryCore/Store/Service/Sheet` 只存名称/schema/描述摘要与注解风险，canonical JSON 去键序误报；`MCPStore.setCachedTools` 覆盖 connect/stdio/refresh 写入点；`accept` 需 confirm 只换基线不改工具启用/审批；桥 `/mcp/inventory|inventory/accept`、设置页徽标/Sheet、`mcptoolinventory` 快照；`mcp-tool-inventory` 25/25。
- **F-11（`7c4eef26` + `59c2434b`）**：`DPPAdapterHistoryDiffCore/Service` 只读比较当前/历史元数据、hosts/pathPrefixes/协议集合/actions/ignore/download，风险 flags（hosts-expanded/path-prefix-removed/new-actions/actions-changed/ignore-removed/download-rules-changed/ops-version-changed/source-url-changed/version-changed）；每区 50/总计 200 截断，sourceURL 只 changed；`validSnapshot` 不改历史；桥 `/dpp/adapters/history/diff`、Compare 入口/Diff Sheet、`dppadapterhistorydiff` 快照；`dpp-adapter-history-diff` 25/25。
- **W-12（`bc280f0c`）**：`TaskRunArchiveCore/Service/Sheet` `desire-task-runs/1` 导出默认元数据、`includeContent` 脱敏+4000 字符截断、原子写/默认不覆盖；`cleanupPlan` 仅终态+finishedAt 且保留每任务最新 N 条，`remainingCount/protectedCount` 按全局 runs 口径；`AgentScheduler.removeRunRecords` 只删 runs 并保存一次；桥 `/agent/tasks/runs/export|cleanup/preview|cleanup`、Sheet、`taskrunarchive` 快照；`task-run-archive` 27/27。
- **V-12（`1774ab2a`）**：`VideoLUTHealthCore/Service/Sheet` 健康分类/去 hash8 逻辑名匹配/最多 256 引用与 8 候选；`applyLUTRelinks` 保留其余调色与强度、一次 commit/undo；`clearLUTPaths` 仅清非健康 `lutPath`、复位强度（其余中性时 grade 归一 nil）；桥 `/video/project/luts/health|relink/preview|apply|clear`、调色检查器提示/Sheet、`videoluthealth` 快照；`video-lut-health` 36/36。
- **I-11（`d998e791` + `94d5729e`）**：`ImagePresetPackCore/Service` `desire-image-presets/1` 四类值 DTO/规范化/无效原因/重复名/上限 300；冲突 rename/skip/replace（replace 需 confirm 保留 ID）、`packHash`/`expectedSHA256`、默认不覆盖原子导出；四 Store `applyImported`/一次赋值；桥 `/image/presets/export|import/preview|import/apply`、Preset Library Sheet、`imagepresetpack` 快照；`image-preset-pack` 25/25；本地化 key 冲突 `Export Presets…` 改 `Presets to Export`。
- **O-13（`886f7663`）**：`OfficeBackupHistoryCore/Service` `validateOutputPath` 拒绝 target/.bak/history/子路径/错扩展/缺父目录/目录/符号链接；delete/clear-invalid 需 confirm 且仅碰合法历史条目；export 流式复制+`unzip -t` 回读+原子换入、默认 `output-exists`、overwrite 普通文件；Sheet 行内 Export…/Delete/Clear Invalid (N)… 与确认；桥 `/documents/backups/delete|clear-invalid|export`；`office-backup-history-manage` 18/18。
- **验证/流程记录**：`tests/run.sh` **8900/0**（本地化 **9545** 键三语齐全、What's New **46** 条最新 **0.9.40**、静态门全过）；Debug 构建 **0 警告**；相关回归 A-11 mcp-edit/catalog/reverse、F-11 dpp-adapter-history 20/20+dpp-adapter 28/28、W-12 task-run-history 13/13、V-12 video-project-relink 32/32+pack 20/20+lut-export 17/17、I-11 image-brush-preset 12/12+export-integrity 16/16+filter-stack 25/25+batch-retry 20/20、O-13 office-backup-history 17/17+conflict-coverage 11/11+source-conflict 17/17+docx-edit 30/30+pptx-edit 27/27+spreadsheet-writeback 27/27 全过；CHANGELOG `[Unreleased]` 8 条、docs/BRIDGE/OFFICE-SUPPORT/MODULE-VIDEOPRO/MODULE-IMAGEPRO/ARCHITECTURE-DECISIONS/ROADMAP/BACKLOG/README 已回填；未发版、未推送。

- **用户反馈修复（2026-12-19）**：`412155c9` 新窗口分类（只有显式 width/height/x/y 才真弹窗，普通 `target=_blank`/无尺寸 `window.open` 转新标签；宿主转标签短暂抑制探针误报；`new-window-policy` 7/7、`popup-block` 20/20、`network-monitor-gesture` 5/5）、`61c93496` 休眠唤醒 `restoreRace` 静默重载不弹渲染进程崩溃横幅（`tab-restore-safety` 12/12、`tab-restore-forward` 16/16）、`1dbeb44e` 标签关闭按钮 hover 圆形底与 20×20 命中区（`tab-close-pinned` 8/8）、`9553fa6a` 设置页 LazyVStack + 延迟 SettingsSection 内容 + 减少根部观察（Debug 设置窗出现 0.78s→0.26s）；`tests/run.sh` **8901/0**、Debug 构建 0 警告；未推送/未发版。
- **划词就地卡动作按钮**（`6ac91660`）：`SelectionInPlaceCard` 固定 340pt 宽时 6 个动作按钮被 `HStack` 压缩成「本…」「相…」；底部动作区改 `FlowRow(spacing:6)` 自动换行、`cardButton` 标签 `lineLimit(1).fixedSize()` 保完整宽度，流式 `ProgressView` 移入标题行避免按钮跳动；`SelectedTabContent` 就地卡下方避让 `geo.size.height - 300` → `- 336` 留足两行按钮高度。封闭实例（中文）选词触发翻译卡实测 6 个按钮（本机翻译/相关内容/复制/朗读/进白板/追问）完整显示为两行（AX 树标签完整、整窗截图目视通过），Debug 构建 0 警告；未推送/未发版。
- **Web App 窗口原生标题栏**（`46e5af24`）：移除 `WindowGroup(id:"webapp")` 的 `.windowStyle(.hiddenTitleBar)` 与 `WebAppWindowView` 自绘 chrome（红绿灯下再叠一行返回/前进/刷新/标题/Safari/X 的双层头）；只保留原生红绿灯 + `.navigationTitle(title.isEmpty ? app.name : title)`，内容直接贴在标题栏下（与 Chrome 安装 Web App 一致）。导航能力不丢：`WebAppWindowView` 订阅 `CommandBus` 且仅在 `webView.window === NSApp.keyWindow` 时处理 goBack/goForward/reload/forceReload/stopLoading/zoomIn/zoomOut/actualSize/closeTab/closeWindow；监听器与 `reloadToken/canGoBack/canGoForward/currentURL` 等已死状态一并删除。`webapp-window` 27/27、`webapp-manifest` 11/11；封闭实例截图确认原生标题栏 + 页面直接衔接；Debug 构建 0 警告；未推送/未发版。

### v0.9.40 发版记录（2026-12-19）

- 用户明确说「发」。`feat/v0.9.40`（`74ab664d`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.40` 回执提交 **`016121a2`**（针对提交 `74ab664d`：`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped）；`release/v0.9.40` 冻结提交 **`310bcc46`**（版本 0.9.40 / 构建 **681**，CHANGELOG/website zh/en/llms/sitemap 同步），已 ff 合回 main 并推送（发布时 main=`310bcc46`）。
- `scripts/release.sh 0.9.40`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）脚本内 `tests/run.sh` **8901/0**、本地化 **9545** 键、What's New **46** 条最新 0.9.40、`check-rust.sh`（fmt/clippy/test）全过、闸门回执/版本断言通过。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB…`，Team `F8JZTX6J52`）完成双架构 Release 构建（各 0 警告）与签名/打包/上传回验：arm64 `Desire-v0.9.40-macos-arm64.zip` **76,404,130 B** SHA-256 `a0c9a1dee00cb4dde82971e25be2b7f287280d6c66ee6c31a576aa61d0cdc6a7`；x86_64 `Desire-v0.9.40-macos-x86_64.zip` **80,240,172 B** SHA-256 `f2792b1e4abc0949c42739e4d5ae1e94a51c4abeaf640dbb292c8eb3491e4d42`；`SHASUMS256.txt` **195 B** SHA-256 `da21b802064230dfdb716dd1a3bfc88e8c405a1c8d2837f3accab79e4acf73df`；`rollout.json` **35 B** SHA-256 `fa3f225bb9af55bc18172320f8f40eb6f4886ffbc494ffa8c6dee18dc9a66d14`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）。
- 用户反馈修复实测（实施期）：`new-window-policy` 7/7、`popup-block` 20/20、`network-monitor-gesture` 5/5、`tab-restore-safety` 12/12、`tab-restore-forward` 16/16、`tab-close-pinned` 8/8、`webapp-window` 27/27、`webapp-manifest` 11/11；划词就地卡按钮与 Web App 原生标题栏在封闭实例经 AX/整窗截图目视确认。190/agent-eval/perf 按 §4.2 默认 skipped（未改 Agent 回合/审批/WebView 容器/启动；浏览器反馈路径由定向 E2E 覆盖）。
- tag `v0.9.40` → `310bcc46340419a7efaf8b74f9bc8a7c15589fc1`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.40 ；发版后回填 `ROADMAP.md`、`README.md`、`ROADMAP-BACKLOG.md`、`SIGNING.md`、`ROADMAP-0.9.40-PLAN.md` §15 与本文件。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/测试进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。


## v0.9.41 增补（2026-12-19）

**主题《维护有据 · 恢复有路 · 发布有度》**（八主题八项）：P-13 运营发布节奏护栏与每日/每周配额（P0 旗舰）、B-12 Web App manifest 更新检查/差异预览/回滚、A-12 会话 JSON 归档边界与压缩账本、F-12 DPP 适配器选择器健康证据、W-13 待跑队列同源去重与来源上限、V-13 VideoPro 工程保存校验/备份历史与恢复、I-12 ImagePro 链接源批量重链、O-14 办公文档属性预览与脱敏副本。八项在 `feat/v0.9.41`（基线 `main` `357be6f2`，规划提交 `23a90f69`）各自独立提交：P-13 `32faf1cf`、B-12 `357be6f2`、A-12 `1c326d91`、F-12 `e37a2fc0`、W-13 `ffea7011` + 测试补全 `53c86aa6`、V-13 `e2c72813`、I-12 `2257ef1a`、O-14 `672fc612`；共享文件按项拆 hunk 提交；**尚未合并 main、未推送、未跑 release 闸门、未发版**（等用户明确说「发」后按 `docs/SIGNING.md` 本地双架构 Apple Development 签名流程发版）。

- **P-13（`32faf1cf`）**：`PromotionCadenceCore/Store/Service/Sheet` 账号级本机策略（滚动 24h/7d/最小间隔，缺省零行为变化、损坏 fail-closed），`create`/`approveAndSubmit` 双闸门重读用量（被拦返回 `cadence` 或置 `invalidated`、零页面/零 POST）；`GET/POST /promotion/cadence`、账号管理行 Publishing Cadence 入口、`promotioncadence` 快照；`promotion-cadence` **41/41**。
- **B-12（`357be6f2`）**：`WebAppManifestUpdateCore/Service` + 历史 Store/Sheet；无 Cookie ephemeral manifest 抓取（相对 URL 以 manifest URL 为基准）、稳定顺序 diff 与 breaking 标记、确认应用/恢复、最多 3 代 manifest/图标历史、新图标失败保留旧图标并告警；`/webapps/manifest/check|diff|apply|restore`、Web Apps 入口/Sheet、`webappmanifestupdate` 快照；`webapp-manifest-update` **33/33**。
- **A-12（`1c326d91`）**：`desire-conversation/2` 导出/导入分离 live `messages`、去重 `archivedMessages` 与 `compactedUsage`；兼容 v1；live+archive 总条数 ≤5000/字节 ≤20MB；remap 跨 live+archive 统一映射并去重人工重复 id；导入先校验写新会话伴生归档（失败清理）再保存切换；`agent-json` **35/35**。
- **F-12（`e37a2fc0`）**：`DPPSelectorHealthCore/Store/Sheet` 仅在显式预览且已安装适配器指纹匹配时记录脱敏选择器证据（`canonicalFingerprint` 忽略 `DPPAdapter.decode` 加载期来源戳，保留真实 warnings 差异）；每适配器 ≤10 条/30 天/≤256KB；替换/恢复/删除清空、坏文件 `corrupt-selector-health` 仅告警；`GET /dpp/adapters/selector-health`、`POST .../clear`、Studio/设置入口、`dppselectorhealth` 快照；`dpp-selector-health` **22/22**。
- **W-13（`ffea7011` + `53c86aa6`）**：`ResidentQueueDedupeCore`；`Entry` 可选 `sourceKey`/`dedupeKey` 手写 `decodeIfPresent` 兼容旧 JSON；pending 同 dedupeKey → 全局 50 → 同来源 5 顺序判定（`duplicate-queued`/`queue-full`/`source-queue-limit`），取消后重入；Runner 对 scheduled/event/background 默认生成不含 prompt 明文的本机键，interactive 默认无键；队列 UI/桥计数/快照 `residentqueuededupe`；`resident-queue-dedupe` **15/15**。
- **V-13（`e2c72813`）**：`VideoProjectSaveCore/Service/Sheet`；`.dtl` 保存走编码回读→临时写校验→`.bak` 与隐藏目录 3 代历史轮换→旧目标写 `.bak`→原子替换→替换后回读/失败回滚；损坏目标默认 `target-corrupt` 零写、`allowReplaceCorrupt` 才保留旧损坏字节；`POST /video/project/backups|restore` 确认恢复先存 `pre-restore` 并重载编辑器；Project Backups 入口、`videoprojectbackups` 快照；`video-project-save-history` **29/29**。
- **I-12（`2257ef1a`）**：`ImageSourceRelinkCore/Service/Sheet` 文件夹扫描（≤4 层/≤3000 文件，跳过隐藏与符号链接）按同名+尺寸+哈希分类，候选 ≤8/行 ≤200/plan 10 分钟；apply 重读候选校验 `candidate-changed`、`acceptChanged`、不可用状态拒批量；`ImageEditorDocument.applySourceRelinkBatch` 一次性更新并一步 undo，源文件只读；`/image/project/sources/relink/preview|apply`、审计/编辑器入口、`imagesourcerelink` 快照；`image-source-relink` **21/21**。
- **O-14（`672fc612`）**：`OfficeMetadataCore/Service/Sheet` 只读预览 `.docx/.pptx/.xlsx` core/app 字段与自定义属性名称/长度（不回传自定义值）；脱敏副本清除个人字段、app 隐藏属性、`docProps/custom.xml` 及 rels/Content_Types 引用，保留 title/subject（选项）与正文/批注/修订/宏（宏保留、签名失效仅警告）；临时解压重打包+`unzip -t`+回读校验再原子移入，源不变；`/documents/metadata/inspect|sanitize`、查看器入口、`officemetadata` 快照；`office-metadata-sanitize` **22/22**。
- **验证/流程记录**：八项新定向 E2E 全部通过；相关回归（`promotion-publication`/`promotion-receipt-revocation`/`promotion-sessions`/`promotion-accounts`/`promotion-calendar-conflicts`/`promotion-readiness`、`webapp-manifest` 11/11 + `webapp-window` 27/27 + `webapp-launcher` 17/17 + `webapp-notifications` 8/8、`context-continuity` 24/24、`dpp-studio-preview`/`trial`/`execution`/`receipt-history` + `dpp-adapter-history` 20/20 + `dpp-adapter-history-diff` 25/25、`resident-queue`/`control`/`pause`/`order` 15/15/`takeover` 12/12、`video-project-pack`/`relink`/`lut-health`/`channel-export`/`parity`/`preview-lifecycle`/`mix-snapshots`、`image-link`/`project-collect`/`project-save`/`project-history`/`export-integrity`、`office-preflight`/`backup-history-manage`/`docx-edit`/`pptx-edit`/`spreadsheet-writeback`/`docx-textbox`/`pptx-slides` 23/23）全过；`tests/run.sh` **9068/0**（本地化 **9739** 键三语齐全、What's New **47** 个版本记录最新 **0.9.41**（四条亮点）、静态门全过）；Debug 构建 **0 警告**；CHANGELOG `[Unreleased]` 8 条、`ROADMAP`/`ROADMAP-BACKLOG`/`README`/模块专章（`MODULE-VIDEOPRO`/`MODULE-IMAGEPRO`/`OFFICE-SUPPORT`）/`ROADMAP-0.9.41-PLAN.md` §14 已回填；未推送、未发版。


### v0.9.41 发版记录（2026-12-19）

- 用户明确说「发」。`feat/v0.9.41`（`1c789f1e`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.41` 在 main 提交回执 **`2d2b85ae`**（针对 `1c789f1e`：`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped）。
- `scripts/release.sh 0.9.41`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）创建/推送 `release/v0.9.41`，冻结提交 **`b53e610b`**（版本 0.9.41 / 构建 **682**，CHANGELOG 冻结 + website zh/en/llms/sitemap 同步；脚本内 `tests/run.sh` **9068/0**、本地化 **9739** 键、What's New **47** 个版本记录最新 0.9.41、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB…`，Team `F8JZTX6J52`）完成双架构 Release 构建（各 0 警告）与签名/打包/上传回验：arm64 `Desire-v0.9.41-macos-arm64.zip` **77,082,547 B** SHA-256 `ab68223556112f35d09f37e938fe64056ac0ce7939b05368b8c7b13ce130625d`；x86_64 `Desire-v0.9.41-macos-x86_64.zip` **80,961,065 B** SHA-256 `c56ae9f0e84a74ede37ac438fed57dcd20e215c0e1e7a76dddf9609eaebbabb0`；`SHASUMS256.txt` **195 B** SHA-256 `d422096c3978bbd79b7cb1a2ec01d7c8e9ed565da07e506a30ce1ca19d75ca63`；`rollout.json` **35 B** SHA-256 `3ee66090e1ac655076285ecf6501b4d28f7a3a865aeaaf5b327223d327bba314`。远端 digest 与本地校验三方一致；解包版本/架构/签名（Apple Development Team `F8JZTX6J52`）通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.41` → `b53e610b4caef505e8d92e2114297bcb70df7f31`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.41 ；`release/v0.9.41` 已 ff 合回 main 并推送；发版后回填本文件/规划稿 §15/ROADMAP/README/BACKLOG（tag 仍指 `b53e610b`）。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/构建进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。


## v0.9.42 增补（2026-12-19）

**主题《查得清 · 带得走 · 收得回》**（八主题八项）：P-14 运营发布审计包导出与独立核验（P0 旗舰）、B-13 过滤订阅更新历史与回滚、A-13 模型服务档案健康检查与连接诊断、F-13 DPP 选择器健康回归对比与自包含审核包、W-14 待跑队列来源级暂停与按来源取消、V-14 混音方案跨项目迁移包、I-13 `.desimage` 工程整理副本、O-15 Office 批注/修订/宏清理副本。八项在 `feat/v0.9.42`（基线 `main` `2bb2df29`，规划提交 `69fab97a`）各自独立提交：P-14 `36bee769`、B-13 `e7ac641e`、A-13 `250de9ff`、F-13 `8b0a19a9`、W-14 `34961aa3`、V-14 `8e208108`、I-13 `2ec6e527`、O-15 `f7f8e5e2`；收口文档单独提交。共享文件按项拆提交；**尚未合并 main、未推送、未跑 release 闸门、未发版**（等用户明确说「发」后按 `docs/SIGNING.md` 本地双架构 Apple Development 签名流程发版）。

- **P-14（`36bee769`）**：`PromotionPublicationAuditCore/Service/Sheet` + Bridge；从 attempts 派生白名单 Entry（无 title/body/cookie/header/key，origin 仅 scheme://host[:port]、verifiedURL 去凭据/query/fragment，≤366 天/100 条/稳定排序），Markdown 行级转义单次；`GET /promotion/publications/audit/preview`、`POST .../export|verify`，新目录 `PublicationAudit-<UTC>/{audit.json,audit.md,manifest.json}`（`promotion-publication-audit/1`、manifest `...-pack/1`），临时写→逐文件回读 verify→原子改名，不覆盖已有目录；verify 只读校验/额外文件 warning/forbidden key；运营账号管理面板 `Publication Audit` Sheet、`promotionpublicationaudit` 快照；`promotion-publication-audit` **25/25**。
- **B-13（`e7ac641e`）**：`FilterListHistoryCore/Service/Sheet` + `FilterListStore`；raw ABP+meta 快照 `StorageRoot/filter-history/<listID>/<entryID>/`（每列表 3 代/版本 ≤8MB/总量预算 64MB，损坏只标 invalid）；更新覆盖旧 raw 前捕获 `update`，相同 sha 去重；回滚先 confirm/entry 校验、取消更新并递增 generation、临时 probe identifier 编译通过后保存当前为 `before-rollback`，写回旧 raw 并以 canonical identifier 编译安装（失败恢复旧 raw，保持 active）；`GET /filters/history|history/diff`、`POST /filters/history/restore|clear`；列表行/设置页 History Sheet、`filterlisthistory` 快照；`filter-list-history` **20/20**。
- **A-13（`250de9ff`）**：`ModelProfileHealthCore/Store/Service/Sheet` + `AIConnectivity.probeChatOutcome`；非密钥配置指纹（格式/端点/模型/header 名排序/keychain account/hasKey 长度前缀哈希，不存 endpoint 明文/key/header 值/响应正文）；显式检查最多 32 档案、并发 3、timeout 1–30s 默认 8s、单飞防并发；无 key → `missing-key`、坏配置 → `invalid-config` 不发请求；200 流首行 `ok`、401/403/404/429/5xx/http-error/timeout/network-error/invalid-response；`GET /ai/profiles/health`、`POST .../check`；`StorageRoot/model-health.json` ≤128KB/64 条，坏文件告警；`Check Services…` Sheet/`modelprofilehealth` 快照；不改 profiles/active/fallback/bypass/Keychain；`model-profile-health` **21/21**。
- **F-13（`8b0a19a9`）**：`DPPSelectorHealthDiffCore` + `DPPAdapterCheckupCore/Service/Sheet` + Bridge；按 path 对比脱敏快照，状态严重度 visible<hidden<ambiguous<missing<invalid，输出 appeared/disappeared/regressed/improved/changed 与 newMissing/newInvalid/newAmbiguous/recovered/visibleDelta/truncated（≤200）；`GET /dpp/adapters/selector-health/diff`、`POST /dpp/adapters/checkup/export|verify`；导出 `DPPAdapterCheckup-<name>-<UTC>/{adapter.json,checkup.json,checkup.md,manifest.json}`（adapter sourceURL/loginURL 去凭据/查询、health ≤10、包 ≤4MB，临时写+回读 verify+原子改名）；未知 adapter/snapshot 返回 `adapter-not-found`/`snapshot-not-found`；只读 verify 校验 manifest/文件/哈希/计数/schema/forbidden 字段；`dppadaptercheckup` 快照；`dpp-adapter-checkup` **27/27**。
- **W-14（`34961aa3`）**：`ResidentQueueSourceControlCore` + `ResidentQueueStore`（`@Published pausedSources` 持久化 `jobs.residentQueuePausedSources`，规范化/长度/控制字符校验、≤64）；Gate 优先级 disabled > 全局暂停 > 来源暂停 > 槽位 > start；暂停来源新入队 `source-paused` 零写，`BackgroundAgentRunner.waitForSlot/wakeQueueWaiters` 保留该来源等待者且不阻塞其它来源；`cancelPending(sourceKey:confirm:now:)` 复用 claim 判定跳过 running/活跃 claim、清 stale/corrupt claim 一次 persist；`POST /resident/queue/source/pause|cancel`、JobsPanel/ResidentQueueSectionView 来源控制与 `residentqueuesource` 快照；`resident-queue-source` **16/16**。
- **V-14（`8e208108`）**：`VideoMixTransferCore/Service/Sheet` + Bridge；`desire-video-mix/1` 包只含方案名+轨道名/类型/顺序/静音/独奏/增益（≤1MB/12 方案/128 轨、无媒体路径/片段/UUID，`exportedAt` 整秒归一化）；`POST /video/project/mix/export|import/preview|import/apply`；内存 plan 10 分钟、按名称唯一/空名同 kind 序号/ambiguous/unmatched、目标工程轨道签名 `plan-stale`；apply 校验映射/类型/容量，rename/skip/replace（replace 需 confirmReplace，保留 snapshot ID），一次 `VideoEditorStore.commit` 一步 undo，不改当前混音且保留 opaque 条目；`VideoMixImportSheet`/`videomixpack` 快照；`video-mix-pack` **30/30**。
- **I-13（`2ec6e527`）**：`ImageProjectCompactCore/Service/Sheet` + Bridge；expectedSet 白名单，≤5000 文件/≤2GB、缺 manifest/期望文件/任意 symlink 拒绝；只读 preview 列 kept/orphan（≤200 列表、总字节）、alreadyCompact/truncated；apply 后台流式 copy+SHA-256/大小回读，复制 manifest+expected 层/蒙版，复用 `ImageProjectPackageService.inspectPackage(exact:true)` 与图像可解码校验；临时目录原子安装，覆盖先备份旧目录失败恢复，成功删除备份；输出守卫拒绝同源/源内/非 `.desimage`/隐藏/历史/symlink/缺父目录/既有普通文件，已有目录无 overwrite `output-exists`；枚举对 `/private` 临时路径归一化；`ImageProjectAuditSheet` `Compact Copy` 入口、`imageprojectcompact` 快照；`image-project-compact` **24/24**。
- **O-15（`f7f8e5e2`）**：`OfficeCleanupCore/Service/Sheet` + Bridge + 三查看器入口；DOCX 清 commentRange/Reference 与 comments/commentsExtended/commentsIds/people 部件/rels/Content_Types，简单修订 accept/reject（复杂/嵌套保留计数 `revisionsSkipped` + warning `complex-revisions-kept`），固定白名单宏清理（部件/rels/Overrides）；PPTX 清旧式批注/commentAuthors/rels/types，现代 threaded 评论请求 removeComments 拒绝 `unsupported-modern-comments`（仅宏可清）、不支持修订；XLSX 仅宏；签名存在 warning `signature-invalidated`；解包仅白名单变换→重打包+`unzip -t`→二次解包逐文件哈希/未改部件字节比对+语义回读后原子安装；输出复用 OfficeMetadata 守卫；`POST /documents/cleanup/preview|apply`、`officecleanup` 快照；`office-cleanup-copy` **33/33**。
- **验证/流程记录**：八项新定向 E2E 全部通过（P-14 25/25、B-13 20/20、A-13 21/21、F-13 27/27、W-14 16/16、V-14 30/30、I-13 24/24、O-15 33/33）；相关回归实跑全过（`promotion-publication` 40/40、`promotion-report-pack-verify`、`filter-list-manifest` 24/24、`filter-lists-custom`、`model-profile-portable`、`dpp-selector-health` 22/22、`dpp-adapter-history-diff` 25/25、`resident-queue`、`resident-queue-pause`、`resident-queue-dedupe` 15/15、`video-mix-snapshots`、`video-project-pack`、`image-project-save`、`image-project-history`、`office-metadata-sanitize` 22/22、`docx-revisions`、`pptx-comments`）；`tests/run.sh` **9197/0**（本地化 **9865** 键三语齐全、What's New **48** 个版本记录最新 **0.9.42**、静态门全过）；Debug 构建 **0 警告**；CHANGELOG `[Unreleased]` 8 条、`ROADMAP-0.9.42-PLAN.md` §14、`docs/ROADMAP.md`/`README.md`/`ROADMAP-BACKLOG.md`、`BRIDGE.md`/`ARCHITECTURE-DECISIONS.md` 与 MODULE-VIDEOPRO/MODULE-IMAGEPRO/OFFICE-SUPPORT/OPERATIONS-PUBLICATION-PIPELINE 已回填；未推送、未发版。


### v0.9.42 发版记录（2026-12-19）

- 用户明确说「发」。`feat/v0.9.42`（`032739b2`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.42` 在 main 提交回执 **`74d17a5d`**（针对 `032739b2`：`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped）。
- `scripts/release.sh 0.9.42`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）创建/推送 `release/v0.9.42`，冻结提交 **`02cbab71`**（版本 0.9.42 / 构建 **683**，CHANGELOG 冻结 + website zh/en/llms/sitemap 同步；脚本内 `tests/run.sh` **9197/0**、本地化 **9865** 键、What's New **48** 个版本记录最新 0.9.42、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB07C4F1DC2A0403508874B6EBE6A98F04`，Team `F8JZTX6J52`）完成双架构 Release 构建（各 0 警告）与签名/打包/上传回验：arm64 `Desire-v0.9.42-macos-arm64.zip` **78,005,241 B** SHA-256 `8c77d0d455a8cc7ffacdf799661c6f0151567da5be52a51468b8f5ba0adf4662`；x86_64 `Desire-v0.9.42-macos-x86_64.zip` **81,988,793 B** SHA-256 `7dfb2c07fa02c577c938ee487d8d6715bde07cf9ad8277b83c734882b9b7a00f`；`SHASUMS256.txt` **195 B** SHA-256 `3197de8b7ef7f4a956c65f198a8cd24b3186abf8612e21a36680c89410287fef`；`rollout.json` **35 B** SHA-256 `0c1670c9800ac12325ee41046eee53385263aa454f291403d4f9f7f998fdc85f`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.42` → `02cbab71faed1bdfe0be73d5c496f8d4732cc498`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.42 ；`release/v0.9.42` 已 ff 合回 main 并推送；发版后回填本文件/规划稿 §15/ROADMAP/README/BACKLOG（tag 仍指 `02cbab71`）。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/构建进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。

## v0.9.43 增补（2026-12-19）

**主题《改得稳 · 清得净 · 带得走》**（八主题八项 + 先行已落地悬浮球打开形式）：P-15 运营帖文案修订历史与安全恢复（P0 旗舰）、B-14 扩展更新前快照/差异预览/确认回滚、A-14 审批历史审计包导出与只读核验、F-14 DPP Studio 校验修复建议与安全草稿补丁、W-15 定时任务配置版本历史与安全回滚、V-15 VideoPro 代理缓存清理策略与安全清理计划、I-14 自定义图像模板库与 `desire-image-templates/1` 迁移包、O-16 PDF 文档属性/批注/附件清理副本；先行悬浮球打开形式 `bf4f0699`/`aebfb559`（`ball-open-modes` 18/18）。八项在 `feat/v0.9.43`（基线 `main` `aebfb559`，规划提交 `be1919aa`）各自独立提交：P-15 `d59494a4`、B-14 `b78182ff`、A-14 `f97c32a6`、F-14 `00a11a90`、W-15 `534e6cb7`、V-15 `5f803a4b`、I-14 `195f84b8`、O-16 `e03e781c`；悬浮球警告修复 `5ce8adee`、可选权限回归探针竞态修复 `8acef2b2`、共享接入/测试/本地化/桥文档 `341cdeaf`；**尚未推送、未合并 main、未跑 release 闸门、未发版**（等用户明确说「发」）。

- **P-15（`d59494a4`）**：`PromotionPostRevisionCore/Store/Service/Sheet` + `PromotionStore` 捕获/恢复 + `PromotionView` 入口 + Bridge；本地非同步 `promotion.postRevisions`（10/帖、200 全局、正文 256KB、hash 去重），只恢复 idea/draft 且需 confirm，保留 status/URL/publishedAt/指标/目标/活动，先存 before-restore；定向 `promotion-post-revisions` **37/37**。
- **B-14（`b78182ff`）**：`PluginHistoryCore/Service/Sheet` + `MSExInstaller` 两路更新/手改前捕获 + `PluginResources.importPackage` 临时目录原子替换/回滚 + `PluginStore.remove` 清历史；每插件 3 代、快照 ≤50MB、全局 120 条/256MB，权限/版本/资源 diff，恢复保留当前 id/启用/固定并授权重过滤；定向 `plugin-history` **51/51**。
- **A-14（`f97c32a6`）**：`ApprovalHistoryAuditCore/Service/Sheet` + `AgentCapabilitiesView` 入口 + Bridge；从 `ApprovalPolicyStore.history`（≤200）过滤导出 `approval-history-audit/1` 三文件包/manifest/entriesSHA，脱敏白名单无原始 decision/参数/hook 文案，只读 verify；定向 `approval-history-audit` **48/48**。
- **F-14（`00a11a90`）**：`DPPStudioRepairCore/Service` + Studio 诊断区 `Apply safe fix` + Bridge；诊断→建议映射（≤64），仅 name/hosts/pathPrefixes 无歧义规范化自动应用，回传内存草稿+重校验，不写 Store/不安装；Suggestion JSON 含 `action`；定向 `dpp-studio-repair` **37/37**。
- **W-15（`534e6cb7`）**：`TaskConfigHistoryCore/Store/Service/Sheet` + `AgentScheduler.save` 捕获/批量抑制 + `AgentTasksView` 入口 + Bridge；5/任务、200 全局、64KB prompt，排除运行态与 webhook 密钥，恢复保留运行态/当前密钥/图校验并先存 before-restore；`Recurrence` 标 `nonisolated` 消除非隔离 Equatable 警告，harness 增隔离 `ScheduledTask` stub；定向 `task-config-history` **57/57**。
- **V-15（`5f803a4b`）**：`ProxyCacheCleanupCore/Service/Sheet` + `ProxyMediaStore` 代理命名/按源移除 + `VideoEditorStore.openedSourcePaths()` + 多轨编辑器入口 + Bridge；策略（预算/年龄/孤儿/失效）预览、按代理文件 mtime 最旧优先淘汰、保护打开编辑器素材与 generating 代理、不跟随符号链接、只删代理目录普通文件，confirm 后逐项回执并更新 manifest/通知；定向 `video-proxy-cleanup` **41/41**。
- **I-14（`195f84b8`）**：`ImageTemplateCore/Store/Service/LibrarySheet` + 编辑器菜单/命令/会话接线 + Bridge；自定义模板（≤50、尺寸/可选背景/最多 12 起始文字/形状/调整层），`desire-image-templates/1` 包 ≤1MB 导出/导入预览/rename|skip|replace，应用复用现有层 API 与 `LargeImageGuard`、不触文档/工程；定向 `image-template-library` **30/30**。
- **O-16（`e03e781c`）**：`PDFCleanupCore/Service/Sheet` + `PDFViewerView` `Export Clean Copy…` + Bridge；只读预览计数，apply 用 PDFKit 重写新 `.pdf` 并按需以 CGPDF 增量 graft 保留未清 XMP/附件，清所选元数据/非 Widget 批注/附件/Widget/大纲，临时写回读校验（页/文本/元数据/批注/附件/raw 哨兵）后原子安装，源不变；加密/锁定/同路径/符号链接/扫描超限拒绝；定向 `pdf-cleanup` **44/44**。
- **共享/验证**：`341cdeaf` 接入桥路由/ep/8 个快照 fixtures/本地化 10071 键（三语齐全）/What's New 49 条最新 0.9.43/定向表 357 面/`tests/v0943_harness_stubs.swift`/`CHANGELOG [Unreleased]`/`BRIDGE`/`OFFICE-SUPPORT`；八项新 E2E 345/345、相关回归 19 面全过（含修测试探针竞态后的 `extension-optional-permissions` 14/14）、`tests/run.sh` **9333/0**、最终 Debug **clean build 0 警告 0 错误**；未推送、未发版。
- **追加用户反馈修复（2026-12-19）**：`9428379b` 划词就地卡可拖动（标题栏手柄 + `SelectedTabContent` 偏移/边界夹紧/复位）；`20a0720d` 悬浮球 Web Apps 面板改手机抽屉式 4 列图标网格（宽 336/最大高 420，保留搜索/管理/打开与状态点）；`f2bef6a7` CHANGELOG；`ball-open-modes` 18/18、`selection-actions`、`selection-rewrite` 全过；封闭实例整窗截图确认抽屉渲染，Debug 增量构建 0 警告。
- **实施沉淀**：① 新装扩展 `bg-eval` 探针需要等 background webview 加载，否则首次 JS 被丢；回归测试 `storage_probe` 改为轮询时重发探针（勿改产品权限闸门），修后 14/14；② 非隔离 Core 引用 @MainActor 内嵌 `Recurrence` 会触发“main actor-isolated conformance 不能用于 nonisolated 上下文”，将该纯值枚举标 `nonisolated` 即可消除；③ 跨 actor 域调用 `nonisolated static` 构造嵌套辅助结构时，helper 也需标 `nonisolated`（PDFCleanupService）；④ PDF XMP/附件保留走 CGPDF 增量 graft，PDFKit 重写会丢失未清部分；本地化 10071 键/三语/What's New 0.9.43 闸门通过。

### v0.9.43 发版记录（2026-12-19）

- 用户明确说「发」。`feat/v0.9.43`（`c9861f85`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.43` 在 main 提交回执 **`d4ff96af`**（针对 `c9861f85`：`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped），回执提交后推送 main。
- `scripts/release.sh 0.9.43` 创建/推送 `release/v0.9.43`，冻结提交 **`1764c0c5`**（版本 0.9.43 / 构建 **684**；CHANGELOG 冻结 + website zh/en/llms/sitemap + pbxproj 同步；脚本内 `tests/run.sh` **9333/0**、本地化 **10071** 键、What's New **49** 条最新 0.9.43、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB07C4F1DC2A0403508874B6EBE6A98F04`，Team `F8JZTX6J52`）完成双架构 Release 构建（arm64/x86_64 各 **0 警告**）与签名/打包/上传/回验：arm64 `Desire-v0.9.43-macos-arm64.zip` **79,222,564 B** SHA-256 `4942714352b5e1dd7ef0cc75264865c0c1df8b3f7df43dea193bf0e42e8dae4a`；x86_64 `Desire-v0.9.43-macos-x86_64.zip` **83,305,593 B** SHA-256 `fb9298545a2c63842b55e5684dcb6a0df5a5f5ccf96b0ba4cd06e0fc78a0b21c`；`SHASUMS256.txt` **195 B** SHA-256 `a10515054890645310dd9a0baf356f64877a33eff5423ff23e4407be3a5c87d4`；`rollout.json` **35 B** SHA-256 `9aea5035b04200f844a6797c57b56b97c17c28a25bfd8287f3ee38e6627d16da`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.43` → `1764c0c5af70e95525c32195e3b81027060775c1`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.43 ；`release/v0.9.43` 已 ff 合回 main 并推送；发版后回填本文件/规划稿 §16/§17、ROADMAP/README/BACKLOG（tag 仍指 `1764c0c5`）。
- 清理：已退出查看用封闭实例并删除临时数据；`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/构建进程与 8799 监听；未触碰 `/Applications/Desire.app`。

## v0.9.44 增补（2026-12-20）

**主题《补得全 · 验得实 · 回得稳》**（八主题八项 + 先行已落地 API 调试面板/VideoPro 独立全屏页）：P-16 运营回复模板库/变量预演/本地版本回滚（P0 旗舰）、B-15 过滤订阅规则清洗预览与安全另存、A-15 技能使用效果报告与本地导出、F-15 DPP Studio 失败选择器候选推荐与只读 DOM 证据、W-16 工作流配置版本历史与安全回滚、V-16 导出预设包迁移校验与冲突预览、I-15 批量 EXIF 清理失败补跑与 v2 manifest、O-17 Office 全故事区修订/批注与 PPTX 现代线程批注安全清理。分支 `feat/v0.9.44`（基线 `main` `f4af09f0`，规划提交 `fdfe7eb4`）八项独立提交（修复提交 `4b124973`）：P-16 `00873747`、B-15 `bd9d4109`、A-15 `3bea00d9`、F-15 `8fcdc9b2`、W-16 `b667eff8`、V-16 `816df1b3`、I-15 `d73209a3`、O-17 `0f9feb25`；**未推送、未合并 main、未发版**。

- **P-16（`00873747`）**：`PromotionReplyTemplateCore/Store/Service/Sheet/FixtureView` + `PromotionReplySheet` 菜单/预演；本地 `promotion.replyTemplates`/`promotion.replyTemplateHistory`（40 模板、每模板 5 版/全局 200、名称唯一、正文≤4000、占位符 5 种/≤12、按字段截断、未知保留、内容 hash 去重、坏 JSON 空+warning 不覆盖坏字节）；恢复/清历史需 confirm，恢复先存 before-restore 保留 id/createdAt；只替换回复草稿绝不发送；桥 `GET/POST /promotion/reply-templates|detail|save|delete|render|history|restore|clear-history`；快照 `promotionreplytemplates`；定向 `promotion-reply-templates` **41/41**。
- **B-15（`bd9d4109`）**：`FilterListCleanupCore/Service/Sheet/FixtureView` + `PrivacySettingsSection` 入口 + Bridge；5MB/200k 行上限、ABP 分类/选项白名单、丢弃样本≤100（不回显预览文本）、只读预览计划 10 分钟绑定源 hash；另存新 `.txt` 临时写/回读/原子改名与 `.bak` 回滚，另存新停用自定义列表复用 `FilterListStore.importCustomList`（编译失败保留定义并警告），原列表/历史不变；`POST /filters/cleanup/preview|apply|clear-plan`，快照 `filterlistcleanup`；定向 `filter-list-cleanup` **34/34**。
- **A-15（`3bea00d9`）**：`SkillEffectReportCore/Service/Sheet/FixtureView` + `AgentSkillsView` 入口 + Bridge；只读 `SkillStore.usage` 白名单（样本阈值 5，successRate nil 不伪造 0%），排序 failing-streak→healthy→insufficient→unused，且永不输出 triggers/原文/会话 ID；导出 `SkillEffectReport-<UTC>/{report.json,report.md,manifest.json}` 临时写→verify→原子安装不覆盖；`GET /skills/effect-report`、`POST .../export|verify`；快照 `skilleffectreport`；定向 `skill-effect-report` **43/43**。
- **F-15（`8fcdc9b2`）**：`DPPSelectorCandidateCore/Service/FixtureView` + Studio `Suggest Selectors`（Copy/Use 仅写草稿并重校验）+ Bridge；只读顶层 document（上限 2000 元素），白名单属性 `data-testid/id/name/aria-label/role/type`、唯一可见、评分优先级、≤12、未读 value/文本/HTML/query/cookie、不写 DOM/不猜 nth-child；`POST /dpp/studio/selector-candidates`；快照 `dppselectorcandidates`；定向 `dpp-selector-candidates` **30/30**。
- **W-16（`b667eff8`）**：`WorkflowConfigHistoryCore/Store/Service/Sheet/FixtureView` + `WorkflowStore` 全 mutator 前捕获/删除清历史/受控恢复 + `WorkflowPanel` 入口 + Bridge；每工作流 5 版/全局 200/单快照≤256KB、hash 去重、排除 webhook token/secretRef/previousSecretExpiresAt/运行态/录制/敏感输入值；恢复确认、保留 id/createdAt/当前密钥、预检失败禁用并警告、先存 before-restore、失败回滚；`GET/POST /workflows/config-history|detail|restore|clear`；快照 `workflowconfighistory`；定向 `workflow-config-history` **60/60**。
- **V-16（`816df1b3`）**：`VideoExportPresetPackageCore/Service/Sheet/FixtureView` + `VideoExportPresetStore.replacePresetsAtomically` + 编辑器菜单入口 + Bridge；`VideoPresetPack-<UTC>/{presets.json,manifest.json}`（schema `desire-video-export-presets/1`、`...-pack/1`），≤100 预设/≤1MB/名称唯一/范围合法，冲突 rename/skip/replace（内置名保护、replace 需 confirm 保留 id、pack-changed），Store `.bak`+临时写回读+回滚；旧 raw 兼容；`POST /video/export-presets/pack/export|preview|apply|verify`；快照 `videoexportpresetpack`；定向 `video-export-preset-pack` **32/32**。
- **I-15（`d73209a3`）**：`ImageBatchEXIFRetryCore/Service/FixtureView` + `ImageBatchEXIFCore` manifest v2 可选字段兼容 + Sheet `Retry N Failed…` + Bridge；只重试失败源仍存在项、唯一新输出不覆盖旧成功/源、attempts≤10、manifest `.bak`+临时回读原子替换、失败清理新输出；v1 缺 operation 拒绝；桥 `POST /image/batch/exif/retry`；快照 `imagebatchexifretry`；定向 `image-batch-exif-retry` **21/21**。
- **O-17（`0f9feb25`）**：`OfficeCleanupCore/StoryCore/Service/Sheet/FixtureView` + Bridge `removeModernComments`；DOCX 全故事区（document/header/footer/footnote/endnote）批注与简单修订 accept/reject 聚合计数/回读，清 comments/people/rels/Content_Types；PPTX opt-in 清理现代批注部件/rels/Content_Types/p188 标记，未知结构 fail-closed，默认拒绝；仍临时解包→重打包→`unzip -t`→逐文件回读与未改部件字节比对；快照 `officefullcleanup`；定向 `office-full-cleanup` **41/41**。
- **共享/验证**：`AutomationServer.swift` 全部路由/ep、`AutomationServer+V0944Fixtures.swift`、`Localizable.xcstrings` **10338** 键（修省略号符号碰撞）、`WhatsNewCatalog` **0.9.44** 4 条三语、CHANGELOG `[Unreleased]` 8 条 + 先行 API/VideoPro 条目、`BRIDGE`/`OFFICE-SUPPORT`/`README`/`ROADMAP`/`BACKLOG`、`targeted.json` **367** 面、`tests/run.sh` 8 个 Core + harness 函数（**9762/0**，+400 断言）；8 项新 E2E **302/302**；相关回归 35 面全过（含 `filter-list-history` 同秒排序修复后 20/20、`skill-tree-history` 树版本排序/恢复前快照确定性修复后连续 18/18）；Debug clean build 0 警告；未推送、未发版。
- **实施沉淀**：① 同一秒高并发时间戳仅到秒的目录 ID 不能用于 prune 排序，必须保存完整小数秒时间戳（FilterListHistoryCore meta JSON 改小数秒并兼容旧格式）；② macOS `/var`↔`/private/var`（以及 `/tmp`、`/etc`）比较要双侧归一且不依赖叶子存在（URL.standardizedFileURL 对缺失路径的 `/private` 处理不一致），写回保留原路径风格避免改变既有路径；③ 树版本列表按目录枚举顺序取 `.first` 做同内容去重不确定，需按 `savedAt/id` 排序，恢复前快照强制新建；④ 本地化符号生成禁止同文省略号成对键；④ `SWIFT_ENABLE_BATCH_MODE=NO` 可避免本机 giant `AutomationServer.swift` 批编译内存病理；⑤ `@MainActor` 枚举内嵌 DTO 需标 `nonisolated` 消除同步上下文调用警告；⑥ 重启测试必须在退出桥前缓存 app bundle 路径（退出后 `dev_bundle()` 为空）。

### v0.9.44 发版记录（2026-12-20）

- 用户明确说「发」。`feat/v0.9.44`（`6613a36b`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.44` 在 main 提交回执 **`f35214a7`**（针对 `6613a36b`：`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped），回执提交后推送 main。
- `scripts/release.sh 0.9.44`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）创建并推送 `release/v0.9.44`，冻结提交 **`29969aca`**（版本 0.9.44 / 构建 **685**，CHANGELOG 冻结 + website zh/en/llms/sitemap + pbxproj 同步；脚本内 `tests/run.sh` 9762/0、本地化 10338 键、What's New 50 条最新 0.9.44、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB07C4F1DC2A0403508874B6EBE6A98F04`，Team `F8JZTX6J52`）完成双架构 Release 构建（arm64/x86_64 各 **0 警告**）与签名/打包/上传/回验：arm64 `Desire-v0.9.44-macos-arm64.zip` **80,732,818 B** SHA-256 `7efe2ef9a506e3110add2238cbe73db0b5c80524db21f0c184b731dd5f9d05ea`；x86_64 `Desire-v0.9.44-macos-x86_64.zip` **84,924,054 B** SHA-256 `4943e94125e5fcf5da31d05f0c5bed626c4bbe04cda15388e970d8ec1b55978b`；`SHASUMS256.txt` **195 B** SHA-256 `26b4a2fc66a92167e994277cb5bbd5dd09f99f095d1d3cc9b878ebe2866ba923`；`rollout.json` **35 B** SHA-256 `84e90b46154c4d4141be3d46684e87313af20e04b9820f76a103bb9550ee0014`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.44` → `29969aca7e0966664302e1714165a9356dde52e1`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.44 ；`release/v0.9.44` 已 ff 合回 main 并推送；发版后回填本文件/规划稿 §16/§17、ROADMAP/README/BACKLOG（tag 仍指 `29969aca`）。
- 清理：已退出测试实例并清理隔离测试数据；`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`、偏好文件时间未变；无残留 fake 端点/构建进程；未触碰 `/Applications/Desire.app`。

## v0.9.45 增补（2026-12-20）

**主题《清得准 · 留得住 · 带得走》**（八主题八项）：P-17 运营业务台账本地导出/导入恢复包（P0 旗舰）、B-16 清除浏览数据作用域化与失败关闭、A-16 记忆知识库导入预览/冲突/容量门禁与撤销、F-16 DPP Studio 未保存草稿恢复与保存前差异/风险审查、W-17 视频批量逐项 manifest/失败补跑/取消、V-17 替换片段素材保留时间与特效、I-16 分层崩溃草稿与按文档隔离草稿键、O-18 PDF 工作台插入/追加页面并可撤销。分支 `feat/v0.9.45`（基线 `main` `cd615490`，规划提交 `2482eea9`）；**未推送、未合 main、未发版**。

- **独立提交**：P-17 `a8a32f07`、B-16 `ae1ee013`、A-16 `36d8c584`、F-16 `da10dbdd`、W-17 `f8da90e0`、V-17 `d1e3b26b`、I-16 `85419d43`、O-18 `b72f2d75`；共享接线/构建/本地化修复 `8b3dfa9c`；A-16 修复 `b59a9c33`；I-16 修复 `385f6874`；O-18 修复 `4f777ff0`；B/F/V E2E 夹具 `089091d4`；退出 sheet 修复 `49d97b68`；ImagePro/VideoPro 回归测试 `ae5491ff`；文档提交待发版前记录。
- **验证**：八项新定向 E2E **344/344**（P-17 64、B-16 58、A-16 55、F-16 26、W-17 25、V-17 49、I-16 31、O-18 36）；相关回归 35 面全过（promotion 5 面、privacy/sitedata/clear-on-quit 3 面、memory 3 面、DPP 5 面、jobs 3 面含 `job-chain` 58/58+E82 12/12、video 6 面、image 5 面、pdf 5 面）；harness **10164/0**；本地化 **10495** 键；What's New **51** 条最新 **0.9.45**（4 条三语）；Debug clean build **0 error / 0 warning**；定向登记 **375** 面。
- **实施中发现并修复**：① `/memory/facts/add` 将模型档案 ID 当作记忆档案 ID → 改用 `ProfileStore.shared.activeProfileID`；② 记忆 Markdown 导出的缩进“相关”互链被导入解析当事实 → 跳过缩进子项并入 harness；③ `applyImport` 用非确定性 JSONEncoder 键序重编码比对误报 `write-failed` → `.sortedKeys` 两次统一；④ ImagePro 色温/色调 `CITemperatureAndTint` 标量传参崩溃 → `CIVector(x: Kelvin, y: tint)`；⑤ 关闭 PDF 标签后 `PDFWorkbenchRegistry` 残留旧模型 → `TabManager.tearDown` 调用 `unregister(fileURL:)`；⑥ macOS 27 SwiftUI `.sheet` 在 `endSheet/close` 后因状态未清重新挂回，导致 AppKit “blocked by modal sheet” 中止退出 → 新增 `.desireDismissPanelsForTermination`，`Toolbar` 退出前清本地 sheet/popover 状态；⑦ 构建编码坑：本地化省略号同符号碰撞保留单键、A-16 ep 原串中 `"###` 提前闭合 raw string 已修；`SWIFT_ENABLE_BATCH_MODE=NO` 作为 xcodebuild 参数可避免大文件批编译内存/时长病理。
- **边界**：不新增 Agent 工具名（351）、不新增同步域/后端/Rust 命令；E2E 均封闭/本地夹具/无前台占住；源 PDF/图片/项目/媒体保持只读；未触 `/Applications/Desire.app`。

### v0.9.45 发版记录（2026-12-20）

- 用户明确说「发」。`feat/v0.9.45`（`7216f6db`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.45` 在 main 提交回执 **`66b0702d`**（针对 `7216f6db`：`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped），回执提交后推送 main。
- `DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh bash scripts/release.sh 0.9.45` 创建/推送 `release/v0.9.45`，冻结提交 **`503b3702`**（全 SHA `503b37021ce766d46cfd67c31b163eb8b94d592f`；版本 0.9.45 / 构建 **686**；CHANGELOG 冻结 + website zh/en/llms.txt/sitemap + pbxproj 同步；脚本内 `tests/run.sh` **10164/0**、本地化 **10495** 键、What's New **51** 条最新 0.9.45、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB07C4F1DC2A0403508874B6EBE6A98F04`，Team `F8JZTX6J52`）完成双架构 Release 构建（arm64/x86_64 各 **0 警告**）与签名/打包/上传/回验：arm64 `Desire-v0.9.45-macos-arm64.zip` **81,697,149 B** SHA-256 `5c88b981d84b651677c4fc106526f5a54c2d68f91f84ddd48662e382f384d38d`；x86_64 `Desire-v0.9.45-macos-x86_64.zip` **85,958,571 B** SHA-256 `5c9f05c73501e910f3e6239ca798561327642a5f03b93010ec1f97ea2d1714ad`；`SHASUMS256.txt` **195 B** SHA-256 `4df1ec560e67588e427a3b740fba4ad226e761a5b1ee9f45ec95921bdf948225`；`rollout.json` **35 B** SHA-256 `7b53cdd5222b561b62665a61884d0f41a1b86532e929f80f53b40e1b014972b6`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.45` → `503b37021ce766d46cfd67c31b163eb8b94d592f`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.45 ；`release/v0.9.45` 已 ff 合回 main 并推送；发版后回填本文件/规划稿 §16/§17、ROADMAP/README/BACKLOG（tag 仍指 `503b3702`）。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE` 的既有值（见实际操作核验）；无残留 dev/fake/构建进程与 8799 监听；未触碰 `/Applications/Desire.app`。

## VideoPro 专业化专项首批（2026-12-21，未发版）

- 基线 main `8e26ae43`，分支 `codex/videopro-workspace-performance`。重排可调整分栏工作区，独立30Hz播放时钟，最新目标seek队列，100ms连续效果预览合并；导出仍使用原片，旧预览票据/取消生命周期保持。
- Debug构建通过；定向 `video-workspace-performance` 18/18、`video-preview-lifecycle` 16/16。1000时钟更新文档通知0，1000seek合并为1且真实落到5秒，100次调色1次构建且最终值/撤销正确。合成1000片段探针不代表1000路解码或UI帧率。真实布局离屏快照已核对。
- 正式版偏好profile/mtime/SHA未变，测试后台封闭退出。首批不是整个专业编辑器完成；继续项见 `VIDEOPRO-PROFESSIONAL-UPGRADE.md`。

### VideoPro 专项第二批增补（2026-12-21，未发版）

- `18a49bd2` 固定160点轨头，片段视图与Canvas标尺按256像素桶加overscan裁剪；主选中/正在手势操作的片段保留，多选集合屏外不额外创建视图。没有纵向轨道虚拟化或区间索引，不宣称实测FPS提升。
- `ea86a29d` 修复预览任务提交恢复构建开始时旧播放位置：改取提交时最新目标，经同一seek队列定位；诊断增加实际playerTime。门闩回归挂起合成、0.25→1.25秒跳转、释放后验证播放器与播放头保持1.25秒。
- 最终Debug构建通过（非clean/Release）；定向工作区23/23、预览生命周期18/18；同核心纯逻辑5/5。1000片段窗口加overscan筛选26个，1000播放头更新文档通知0，1000跳转执行1次且落在5秒，100次调色预览构建1次并可一步撤销。固定轨头离屏快照已核对；正式版profile/mtime/SHA不变，8799释放，隔离偏好已清理。未推送/未合main/未发版。

## APIDebug 优化专项（2026-12-21，未发版）

- 用户要求先合main再优化API调试器。fetch后远端无新增，VideoPro四个提交快进合入本地main `9ebc6b36`；从此创建 `codex/apidebug-improvements`。APIDebug实现 `bbd98c13`，未推送/未合main/未发版。
- HTTP UI/桥发送统一为Store持有的可取消Task，代次隔离旧结果和收尾；SSE取消不再错误清HTTP；协议切换从View延迟onChange移入Store同步处理。响应通过临时文件仅读取2MB预览（仍完整下载，非网络/磁盘硬限额），合法UTF8截断边界不误判Base64。JSON后台美化带取消/响应代次缓存，原生只读文本视图显示正文；原生VSplit可调整请求/响应高度。WS delegate握手后再Connected，单消息2MB上限。
- Debug构建通过，核心定向35/35，新增可靠性E2E20/20、既有API E2E23/23；真实工作区快照已核对。Body误译及Headers/Auth/Response/Timeout三语补齐后资源构建与另一次封闭快照通过，本地化10505键。约定/路由/工具夹具/实例寻址/定向登记通过。
- 测试只用本地夹具、后台封闭实例；应用检查前后正式版profile/mtime/SHA不变，桥与临时服务已退出，隔离偏好清理。未跑clean/Release/全量，不宣称性能基准或高吞吐SSE已解决。后续见 `APIDEBUG-IMPROVEMENTS.md`。


## v0.9.46 增补（2026-12-21）

**主题《找得着 · 保得真 · 接得上》**（八主题八项）：V-18 时间线 In/Out 点与范围导出（P0 旗舰）、B-17 Reader 视图内查找与打印一致、A-18 会话 fork 谱系与分支导航、F-18 DPP Action 参数契约审批前预检、W-18 触发决策日志与 webhook runId 关联、I-17 `.desimage` 帧序列/逐帧延时往返、O-21 CSV/TSV 方言保存保留、P-19 Runbook 自定义步骤/备注/手动完成记录。分支 `feat/v0.9.46`（基线 `main` `d42bac84`，规划提交 `e961e2a5`）；**未推送、未合 main、未发版**。

- **实现**：八项 Core（均 Foundation-only，进 `tests/run.sh`）+ Store/Service/桥/UI/Snapshot Fixture（6 个：`conversationforklineage`、`dppactionpreflight`、`triggerdecisions`、`promotionrunbookedit` 及既有 `videotimelinerange`、`readerfindprint`）；新桥端点同步 `ep(...)`/`docs/BRIDGE.md`；无新 Agent 工具名（toolDefs 351）、无新同步域、无 Rust 改动。
- **验证**：纯逻辑单测 **10351/0**；本地化 **10587** 键（三语齐全/无死键/格式 1321 键 0 问题）；What's New **52** 个版本记录最新 **0.9.46**（4 条三语）；八项新定向 E2E **190/190**（30/14/21/25/30/15/22/33）；相关回归定向 `task-triggers` 34/34、`webhook-trigger` 14/14、`task-conditions` 15/15、`workflow-webhook` 31/31、`dpp-studio-execution` 15/15、`dpp-studio-preview` 22/22、`image-project-save` 16/16、`spreadsheet-writeback` 27/27、`promotion-calendar-conflicts` 33/33、`find` 10/10、`dpp-forms` 19/19；Debug `xcodebuild build` 通过 0 error / 0 warning（非 clean；clean Release 闸门待发版按规范跑）；静态门（routes/targeted 385/conventions/capture/video-pro-actions/instance-targeting/ignored-sources）全过。
- **实现期修复**：① 范围导出 `AVAssetWriter` 会话从范围起点 `CMTime` 建会话（否则从零起算输出时长不符/队列重试 `duration-mismatch`）；② `DPPActionArgumentCore.normalizedString` 先按 `CFGetTypeID == CFBooleanGetTypeID` 识别布尔（`JSONSerialization` 数字 0/1 经 `as? Bool` 会误桥接）；③ `wholeWordFindJS` 反斜杠层数修正（`\p{L}` 原被吞成 `p{L}` 导致整词匹配退化/替换串失转义）；④ CSV/TSV 换行/末尾检测改用 `unicodeScalars`（Swift `Character` 把 CRLF 合成单字素）；⑤ Runbook 桥 kind 大小写无关匹配（`followUp`）；另修复接线编译错误若干。
- **边界**：源工程/图片/CSV/媒体只读，失败零写/原子写；未触碰 `/Applications/Desire.app`；所有 E2E 封闭实例/临时夹具，隔离偏好已按流程清理；不宣称 Release 双架构构建/190/agent-eval 已跑（发版阶段执行）。
- **追加用户反馈（2026-12-21）**：划词就地卡拖动卡顿 → 参考 `AgentBallOverlay` 把拖动偏移/基准状态移入独立 `SelectionInPlaceCardDragContainer`（固定命名坐标空间 `selectionInPlaceCardDrag`、translation 起点 + 无动画 transaction，避免每帧更新 `SelectedTabContent` 整棵大视图）；`selection-rewrite` 19/19、`selection-actions` 12/12 回归通过，Debug 构建 0 error/0 warning。
- **追加用户反馈（2026-12-21，悬浮球）**：① 打开形式新增 `internalPages`（Built-in Pages），列出 `InternalPageKind.all` 的 `desire://` 内置页（标题/rawValue/URL 多词过滤），经本窗口 `TabManager` 打开（标签内页复用新标签页或开新标签，面板页直接唤起），`/agentball` 增 `mode:"internalPages"` / `internalPage`；② Web Apps 磁贴与内置页面行 hover 改原生液态玻璃（`.glassEffect(.regular.interactive(), in: .rect(cornerRadius: …))` + 弹簧缩放淡入），移除强调色平涂。

### v0.9.46 发版记录（2026-12-21）

- 用户明确说「发」。`feat/v0.9.46`（含八项、划词就地卡拖动修复、悬浮球 Built-in Pages/液态玻璃反馈，最终提交 `37efe328`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.46` 回执提交 **`c81d614b`**（针对 `37efe328`：`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped，harness 由 `release.sh` 重跑）。
- `scripts/release.sh 0.9.46` 创建/推送 `release/v0.9.46`，冻结提交 **`e9e97137a39c56ae13060355cb3f01ab0f8f52f6`**（版本 0.9.46 / 构建 **687**；CHANGELOG 冻结、website zh/en/llms.txt/sitemap 同步、pbxproj 升级；脚本内 `tests/run.sh` **10351/0**、本地化 **10591** 键（格式串 1321 键 0 问题）、What's New **52** 条最新 0.9.46、`scripts/check-rust.sh` fmt/clippy/test 全过、回执/版本断言通过）。
- **签名事件与回退**：本机 Apple Development 证书（SHA-1 `5080CCBB…`，Team `F8JZTX6J52`）于 2026-12-21 17:54（UTC+8）被 Apple 吊销（OCSP `revoked`；疑似同 Apple ID 的 Xcode 自动签名在 MacBook 上新生成/替换证书，导致旧证书被吊销）。首次 Apple Development 签名后 Gatekeeper 信任评估失败（`Trust evaluate failure: [leaf Revocation1]` / `SecStaticCode verification failed`）并把 arm64 `Desire.app` 移入废纸篓，随后 `arm64 sidecar 握手失败`；未创建 tag/Release。按 `UpdateSigningPolicyCore` 既有 `legacy-rollback` 兼容规则，改用 `~/.config/desire-signing/env.sh` 的旧稳定自签 `Desire Local Signing`（叶子 SHA-256 `7dee3410d9e3d744e30390e11c0206f6cf12f00b5418dbe8664f57d3c6a88465`）重跑 `DESIRE_SIGNING_ENV=~/.config/desire-signing/env.sh bash scripts/release-local.sh 0.9.46 --from build --reuse-build`：复用 x86_64 产物、重建 arm64，双架构 Release 构建（各 **0 警告**）→ 签名/打包/上传/回验通过。v0.9.45（Team `F8JZTX6J52`）→ v0.9.46 被策略接受（`legacy-rollback`），升级后首次读取钥匙串可能再授权一次；待 `~/.config/desire-signing/apple-env.sh` 更新新 Apple Development 证书后，下版按 `apple-team-transition` 切回 Apple 签名（详见 `docs/SIGNING.md`）。
- 资产：arm64 `Desire-v0.9.46-macos-arm64.zip` **82,270,860 B** SHA-256 `a9bbb06468a05e5ee34e793fab265e5de1cb91917519da7553b331e74a6ade6b`；x86_64 `Desire-v0.9.46-macos-x86_64.zip` **86,520,111 B** SHA-256 `3652a1373473d10eb7b355b5f9e27ce894382e535b51c7d2745e40598fcd01eb`；`SHASUMS256.txt` **195 B** SHA-256 `8375592ad51c664f3b644859610cef500ffc407c9064d74a85a06982d008993f`；`rollout.json` **35 B** SHA-256 `7e0622a6994e91d243da263d6e0b9906c244f1b7327ceae6c5991239b42d6284`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）。
- tag `v0.9.46` → `e9e97137a39c56ae13060355cb3f01ab0f8f52f6`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.46 ；`release/v0.9.46` 已 ff 合回 main 并推送；文档回填 `ROADMAP-0.9.46-PLAN.md` §16/§17、`ROADMAP.md`、`README.md`（docs 索引）、`ROADMAP-BACKLOG.md`、`SIGNING.md` 与本文件（tag 仍指 `e9e97137`）。
- 同日用户反馈追加已包含在本版：`37efe328`（悬浮球 `internalPages` 打开形式 + Web Apps/内置页面 hover 液态玻璃），`ball-open-modes` **21/21**；`ba416c32`（划词就地卡拖动隔离宿主），`selection-rewrite` 19/19、`selection-actions` 12/12。
- **补跑（发版后）**：`bash tests/run-190.sh` execution-e2e **ALL PASS（190 项）**；`python3 tests/agent-eval.py --cleanup` **347/347 通过**（封闭实例/英文口径；清理测试会话与临时档案、恢复原活动档案）。发版回执 `c81d614b` 保留当时 `190/agentEval=skipped` 原始记录，不追改 tag。
- **发版后证书修复与重签（2026-12-21 晚）**：已在本机通过 Xcode 自动签名换发新 Apple Development 证书 SHA-1 `9243E9F928CEC9363DB7224355A66A0BC1E542BA`（Team `F8JZTX6J52`，有效期至 2027-12-21），导出 p12 并更新 `~/.config/desire-signing/apple-env.sh`（旧配置备份 `apple-env.sh.revoked-5080.bak`，0600）；Debug app 副本重签 `codesign --verify`、Gatekeeper 放行、`desire-tools info` 握手均通过。随后用户确认用新证书重签覆盖 v0.9.46 发布资产：`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh bash scripts/release-local.sh 0.9.46 --from package` 双架构签名/打包/上传/回验通过（tag `e9e97137` / 版本 0.9.46 / 构建 687 / 回执 `c81d614b` 不变；最终资产大小/SHA-256 已替换为上方新值，arm64/x86_64 均 Apple Development Team `F8JZTX6J52` 签名）；后续版本继续用新 Apple 证书。

## Web App 启动器兜底图标修复（2026-12-21，未发版）

- 用户反馈：Web App 安装的启动器都是同一个图标（读不到站点图标时回退 `NSApp.applicationIconImage` = Desire 浏览器图标，所有启动器无法区分）。
- 修复：`WebAppLauncherInstaller.install` 在无图标时生成 `fallbackIcon(name:host:)`：按 `WebAppLauncher.fallbackMonogram`（名称前两词首字母 / 中文首字 / host 首字母，兜底 `W`）与 `fallbackHue`（FNV-1a 稳定色相）绘制圆角渐变字母图标，不再复用 Desire 图标；`WebAppStore.resolvedLauncherIcon` 等待 favicon 后重新读取最新 app，优先 manifest 图标，否则 favicon，最后才由 Installer 兜底；启动时 `refreshLaunchers` 会为既有启动器重写新图标。
- 验证：`tests/main.swift` 新增兜底徽标/色相 harness 断言；`tests/webapp-launcher-e2e.py` 新增两个无站点图标（localhost）启动器图标字节互异断言（18/18 通过）；Debug 增量构建 0 error / 0 warning；`tests/run.sh` harness **10355/0**（本地化 10591 键、What's New 52 条、静态门全过）；`webapp-launcher` E2E **18/18**；已用离屏生成的两张兜底图标（紫 AL / 金 BL）目视确认可区分。

## 弹窗/Sheet 视觉体系统一（2026-12-21，未发版）

- 新增 `Views/Components/DesireSheetScaffold.swift`（统一窗口背景、图标/标题/副标题/操作头、滚动内容、固定底栏、可选默认关闭键与自定义 accent）与 `DesireSectionCard.swift`（统一控制背景半透明卡片 + 细描边 + 连续圆角）。首批迁移：`WebAppInstallSheet`、`PasswordGeneratorSheet`、`PasswordEditorSheet`、`DownloadInspectionSheet`、`AddCustomFilterURLSheet`、`SiteFontSheet`；保留原功能、AX 标识与本地化键；新增 `DesireSheetScaffold`/`DesireSectionCard` 自动进入 file-system-synchronized 工程。
- 已登记下版规划输入：`docs/ROADMAP-BACKLOG.md` §2.11 B-21 `desire` CLI（无桥 open/search/internal + opt-in token 控制、打包/签名/校验）、U-01 弹窗/Sheet 统一视觉体系与分批迁移；`docs/ROADMAP.md` 同步。
- 验证：Debug 增量构建 0 error / 0 warning；`text-zoom` 15/15（含 `sitefont` 离屏快照）、`webapp-launcher` 18/18、`webapp-manifest-update` 33/33；`check-conventions`（1999 文件零违规）、`check-localization-coverage`（10595 键）、`check-localized-formats` 通过。剩余弹窗按 U-01 在下版规划中分批迁移。

## Web Apps 管理器与 Manifest 更新页界面重做（2026-12-21，未发版）

- 用户反馈 Web App 弹窗列表与更新页面太粗糙。`WebAppsPanel` 改为卡片式列表（图标/名称/域名/共享登录或隔离徽章/最近访问、搜索过滤、胶囊 Open 菜单与启动器/检查更新/删除紧凑动作、悬停高亮、空态与无结果态、DV 列表截断）；`WebAppManifestUpdateSheet` 改为头部 + 可滚动内容 + 固定底栏，状态摘要卡（Breaking 徽章/变更计数）、Changes 卡片（field 胶囊、before→after 行、风险胶囊、警告）、History 卡片（保存数/无效忽略、图标保存标记、Restore 按钮、空态）与页脚安全说明/Apply；`WebAppManifestUpdateSheet` 固定 760×680，`WebAppManifestUpdatePreview` 自适应离屏快照 720×600。
- 本地化新增 4 键（`Shared sign-in`/`Isolated`/`Changes`/`Breaking` 三语；本地化 10595 键）。验证：Debug 增量构建 0 error / 0 warning；`webapp-manifest-update` E2E 33/33、`webapp-launcher` E2E 18/18；离屏快照 `webappmanifestupdate` 与真实管理器 Sheet 截图目视确认布局/层级/滚动正常；`check-localization-coverage`/`check-localized-formats` 通过。

## v0.9.47 实施增补（2026-12-22，分支 `feat/v0.9.47`，未发版）

- **交付**：八主题八项 + U-01 全部落地（规划 `14ee9b1b`；提交 `7e67b60b` U-01A、`10f1bb92` B-21、`12e73f1b` A-17、`d12d0769` F-17、`8eedff03` I-18、`d495096f` V-19、`ed4f3600` O-20、`cc51a675` P-18、`72599f6f` W-19、`767d92e6` U-01B、`559b8462` 桥/测试/本地化/文档接线）。
- **验证**：harness **10476/0**；本地化 **10696** 键（三语覆盖/格式 1330 键 0 问题）；定向登记 **394** 面；新 E2E `desire-cli` 31/31、`monthly-usage-report` 11/11、`dpp-provenance` 13/13、`automation-pack` 15/15、`video-color-look` 23/23、`image-export-watermark` 11/11、`pptx-text-slide` 15/15、`promotion-experiment-decisions` 21/21、`sheet-design` 23/23；迁移回归抽跑 office-preflight 7/7、task-config-history 57/57、workflow-config-history 60/60、trigger-decision-log 30/30、promotion-runbook-edit 33/33、promotion-report-snapshot 16/16、office-backup-history 17/17、office-cleanup-copy 33/33；Debug 构建 0 error / 0 warning；未推送、未发版。
- **口径与实现要点**：
  - W-19 pack 的日期使用 ISO 字符串编码，`decodeAndVerify` 必须配同款自定义 dateDecodingStrategy（默认 JSONDecoder 期望秒数会让导出回读全失败）；导入只 skip/rename，无 replace，新任务禁用、新工作流 webhook 关闭/offerOff。
  - V-19 `ColorLook` 作为 `TimelineCore.Project` Optional 字段手写编解码，空列表归一回 nil；`.dtlpack` gatherReferences/remap 把 `colorLooks[].grade.lutPath` 与 clip LUT 同等收集/重映射；`VideoProCommands.actionNames` 与工具/桥 action 描述三处同步（video-pro-actions 64/64/64）。
  - I-18 把水印参数/校验拆到 Foundation-only `ImageWatermarkCore.swift`（harness 可测），稳定错误码 `watermark-empty-text/image-missing/unsupported-format/invalid-params/render-failed`；`ImageExportSheet` 用 Scaffold 760×580 替换旧 popover（旧 `ImageExportOptionsSheet` 退场），预览目前同步渲染（≤480 源 + 水印），导出仍只在最终栅格尺寸叠加。
  - P-18 历史裁剪 `prune` 同 `capturedAt` 必须保持原顺序（编码精度到秒，若按 UUID 次级排序会把同一秒内的新决策挤乱）；坏条目宽容跳过并 `loadWarning`；未就绪/不可比 confirm 校验前置于写入。
  - O-20 输出新 pptx、显式 `hidden:false`、独立回读与 `unzip -t`；`/documents/presentation` 回读是 Markdown 大纲（`slides` 为数量），不是结构化 bullet 数组。
  - U-01B 12 Sheet 迁移保留原 AX/业务逻辑；基线删除后 174 Sheet 文件 / 24 Scaffold / 150 legacy；`AutomationServer+V0947Fixtures.swift` 注册 6 个代表快照 + W-19/V-19/I-18/O-20 夹具。
- **未决**：发版（版本号/CHANGELOG 冻结/What's New 0.9.47/闸门回执/双架构 Release/本地化与 190/agent-eval）等用户说「发」；I-18 异步防抖预览与 V-19 Look LUT 跨机重链回归可后续加强。

- **发版（2026-12-22）**：用户说「发」。`feat/v0.9.47` 快进合入 main 并推送；`release-gates.sh 0.9.47` 回执 `eb63ffae`（Release 增量构建零警告 + 冒烟 48/48；harness/190/agentEval/perf skipped）。`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh bash scripts/release.sh 0.9.47` 建 `release/v0.9.47`，冻结提交 `caa8dc4dd32a2ca6ef110db68ce21a409250489f`（版本 0.9.47 / 构建 688；CHANGELOG、website zh/en、llms.txt、sitemap、pbxproj 同步）；脚本内 harness **10476/0**、本地化 **10704** 键、What's New **53** 个版本记录最新 0.9.47、Rust fmt/clippy/test 全过。本地 `release-local.sh` 用 Apple Development 新证书 `9243E9F928CEC9363DB7224355A66A0BC1E542BA`（Team F8JZTX6J52）双架构构建各 **0 警告**；arm64/x86_64 的 app、sidecar 与 `Contents/Helpers/desire` CLI 校验通过（无 Rosetta，x86_64 sidecar/CLI 跳过执行握手，架构与签名已校验）。资产：arm64 `Desire-v0.9.47-macos-arm64.zip` **83,067,343 B** `5e94f064fb0589f5ce8bd54f52e97a4bdd5e1f2177f02200bb0b9c21a4963108`；x86_64 `Desire-v0.9.47-macos-x86_64.zip` **87,335,375 B** `6145db4b5b7791c6b01a4fd6176777a7640233733b23400fe7098bc4d132b620`；`SHASUMS256.txt` 195 B `f11295ecc691366d85d57ca4131e8f1c6487cc1315d187ea6982985270b96542`；`rollout.json` 35 B `65f74b5f312aedf27b41fbb2ca31a6d520b2e97af287fc9a20a2a3ad8ab23e94`；远端三方 digest 一致、解包版本/架构/签名通过；tag `v0.9.47` → `caa8dc4d`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.47 ，`release/v0.9.47` 已合回 main 并推送；文档回填 §17/§18、ROADMAP/README/BACKLOG/本文件（tag 不变）；差量包未构建。

## v0.9.47 发版后 UI 修补（2026-12-22，未发版）

- 用户反馈：插件窗口、书签弹窗（顶部按钮间距小）、历史弹窗（顶部按钮不和谐）、Agent 任务列表弹窗 UI 粗糙；随后反馈 Web App 图标显示异常。
- **Web App 图标**：`WebAppManifestCore.bestIcon` 原把 `sizes:"any"` 的 SVG 记 2048 分，压过显式 512 PNG；改为优先带显式像素尺寸的位图、SVG 仅兜底，PNG 同尺寸加权；`WebAppManifestService.fetchManifest`/`WebAppStore.repairLowResolutionManifestIconIfNeeded` 在启动刷新时对所有 Web App（即使未安装启动器）检测 <128px 或缺失的缓存图标，重新抓 manifest 并按新规则更新缓存与启动器（一次标记 `webapp.iconRepair.v2.<id>`，SVG-only 站点不重复重写）。验证：真实 `https://portal.apps.mankong.icu/dashboard` 安装后落盘 512×512 PNG 与站点 `icon-512.png` 字节一致；模拟旧 48×48 缓存后重启自动恢复；`tests/main.swift` 新增 SVG `any` 不压过 512 PNG 与仅 SVG 兜底断言；`webapp-manifest` E2E 11/11。注：用户截图里的「任务调度」黑底紫闪电是 Vite+ 模板默认图标，非 Desire 渲染错误。
- **Sheet/窗口/面板统一**：新增 `HoverMenu`（与 `HoverIcon` 同 28×28 悬停按钮）与 `DesireSearchField`；`DesireSheetScaffold` 增 `scrollsContent:false` 供自管滚动面板；BookmarkPanel/HistoryPanel 迁移至 Scaffold（顶部工具栏统一分组/间距、卡片行、搜索框、选中底栏、空态、内嵌新建文件夹/编辑/批量标签/去重），BookmarkHealth/Dedupe/ImportDedupe、SemanticRelated、HistoryInsights、SearchHistory、ClipboardHistory、Activity、ElementBlock（含 Add Rule Sheet）迁移 Scaffold；PluginPanel 独立窗口重做（计数/搜索/统一 bordered 按钮、Enabled/Disabled 分区卡片、统一行操作与开关，窗口 760×640/min 700×480），PluginCatalog/History/Permission/Install/Editor Sheet 迁移 Scaffold；AgentTasksView 页头（返回/图标/计数/操作组）、AgentTaskCard、AgentTaskEditorSheet、AgentTaskRunsSheet、Crew 报告模板 Sheet 统一 Scaffold/卡片/按钮；保留桥、AX 标识与业务行为。
- 验证：Debug 增量构建多次 **0 error / 0 warning**；`desire-harness-ui-fix.log` pure logic **10478/0**；本地化 **10744** 键三语覆盖/格式 1335 键 0 问题；Sheet 巡检 174 文件 / 34 Scaffold / 140 legacy（基线同步减少 16 个文件）；约定 2030 文件零违规；`webapp-manifest` E2E 11/11；真实封闭实例目视/截图确认书签/历史/插件窗口/任务页布局正常，夹缝/裁切问题已修（书签顶部动作并入 ellipsis 菜单避免 Close 裁切、历史卡片补满宽度、插件 Catalog 文案本地化）。提交 `db23261a`（WebApp 图标）与 `b0e16b42`（UI 统一批次）。
- **Dock 图标恢复最小化窗口（2026-12-22）**：用户反馈窗口最小化后点 Dock 图标不弹回。复现：AX 设主窗 minimized 后 `open -g` 触发 reopen，窗口仍不上屏。根因：`applicationShouldHandleReopen` 只返回 `!hasVisibleWindows`（最小化时 `isVisible=false`），SwiftUI value-based WindowGroup 的 reopen 默认不会 deminiaturize 既有窗口。修复：delegate 从 `TabSessionCoordinator.liveManagers()` + `WindowSurfaceRegistry` 找用户主窗，发现 `isMiniaturized` 即 `deminiaturize(nil)` + `makeKeyAndOrderFront(nil)` + activate 并返回 false；无用户窗时兜底恢复最小化的非 NSPanel 普通窗口；真正无窗仍返回 true 让 SwiftUI 新建主窗。验证：Debug 增量构建 0 error/0 warning；封闭实例 AX 最小化后 `open -g` 重开窗口重新 on-screen（修复前无窗）。

## 弹窗/Sheet 视觉体系统一 · 第三批（2026-12-22，未发版）

- 工作流：`WorkflowPanel`（根面板/运行/历史）、`WorkflowStepEditorSheet`、`WorkflowWebhookSheet` 迁移 `DesireSheetScaffold`，运行与历史行卡片化，步骤编辑错误提示改 `DesireSheetNotice`，保留原字段/步骤/Webhook 桥与 `workflowedit` 快照。
- 阅读列表：`ReadingListPanel` 重写为 Scaffold + 搜索/筛选/标签/空态/卡片行，批量离线缓存与清理动作收敛到分组 `HoverMenu`，`ReadingListTagSheet` 迁移 Scaffold，保留原上下文菜单与自动缓存/删除语义。
- 密码：`PasswordPanel` 与 `PasswordArchiveSheet` 迁移 Scaffold，健康摘要与条目卡片化，顶部生成/健康检查/CSV/导入/导出/清空收敛为 `HoverIcon` + 分组菜单，保留响应式告警与归档式样。
- 广告拦截：`AdBlockPanel` 迁移 Scaffold，统计、站点与最近拦截卡片化，清空统计保留确认，保留统计/规则/桥接口。
- 基线：`sheet-migration-baseline.txt` 移除 5 个文件（174 个 `*Sheet` / 39 Scaffold / 135 旧 Sheet）；本地化新增 12 个键至 **10756**（三语齐全/格式 0 问题）；静态门 `check-sheet-scaffold` / `check-conventions` / `check-routes` 通过。
- 验证：Debug 增量构建 0 error / 0 warning；定向 E2E `workflow-edit` **15/15**、`reading-list-cache` **11/11**、`site-adblock` **8/8**（`--no-activate` 后台封闭实例，全程未占前台）。

## 弹窗/Sheet 视觉体系统一 · 第四批（Office / PDF，2026-12-22，未发版）

- Office：`OfficeMetadataSheet`（`OfficeMetadataContent` + 夹具复用 Scaffold，属性/自定义属性/警告/保留开关分区卡片化，字段行与 `office.metadata.*` 标识保留）、`OfficeSourceConflictSheet`（Scaffold + 冲突说明/版本摘要卡 + 底栏取消/另存/重载）、`PPTXCommentSheet` 与 `PPTXCropSheet`（Scaffold 表单卡片 + 提示条 + 固定底栏，保留 `pptx.comments.*` / `pptx.crop.*` 与冲突 Sheet）。
- PDF：`PDFCleanupSheet`（Scaffold，预览指标/选项/结果卡片化，关闭/导出保留 `pdf.cleanup.*`）、`PDFCompressSheet`（预设卡 + 压缩提示条 + 底栏）、`PDFPageInsertSheet`（Scaffold，页范围/位置表单与实时预检、`pdf.page.insert.*` 全保留）、`PDFPreflightSheet`（Scaffold 只读报告分区卡片 + 提示条，`pdf.preflight.*` 保留）。
- 基线：移除 8 个文件（174 个 `*Sheet` / 47 Scaffold / 127 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `pdf-compress`、`pptx-comments`、`pptx-image-crop` 18/18、`pdf-preflight`、`office-conflict-coverage`、`office-metadata-sanitize`、`pdf-cleanup`、`pdf-insert-pages` 36/36 全过（`--no-activate` 后台封闭实例）。

## 弹窗/Sheet 视觉体系统一 · 第五批（VideoPro，2026-12-22，未发版）

- `KeyframeCurveSheet`：Scaffold + 曲线卡片 + 复制/粘贴头操作 + 底栏关闭；Canvas 改用环境 `appAccent`（移除 `.accentColor`）。
- `VideoParitySheet`：Scaffold 报告卡片/空态/错误提示，保留 `video.parity.run` / `.error` 与夹具；`VideoParityFixtureView` 不变。
- `VideoProjectBackupsSheet`（`VideoProjectBackupsContent`）：Scaffold 列表卡片/空态/错误与消息提示、头部刷新/关闭与底栏历史说明，保留 `video.backups.*` 标识与夹具。
- `VideoChannelExportVerifySheet`：Scaffold 文件夹/深度校验卡片、消息提示、报告区与底栏校验/取消，保留 `video.channelVerify.*` 与夹具；`VideoDeliveryVerifyReportView` 共用不变。
- `VideoChannelExportSheet`：Scaffold 渠道/选项卡片、输出目录卡片、结果与 sidecar 卡片（移除嵌套 ScrollView），头部校验/关闭与底栏开始/取消，保留 `video.channelExport.*` 标识。
- `ProxyCleanupSheet`（`ProxyCleanupContent`）：Scaffold 策略卡片、统计/条目列表与底栏说明/重扫/清理，保留 `video.proxy.cleanup.*` 标识与夹具。
- 基线：移除 6 个文件（174 个 `*Sheet` / 53 Scaffold / 121 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `video-parity`、`video-channel-export`、`video-proxy-cleanup` 41/41（复测一次 41/41）、`video-delivery-verify`、`video-project-save-history` 29/29、`video-delivery-sidecars` 12/12 全过（`--no-activate` 后台封闭实例，隔离偏好与临时目录已清理）。

## 弹窗/Sheet 视觉体系统一 · 第六批（Promotion / Playbook，2026-12-22，未发版）

- 迁移 10 个 Sheet 到 `DesireSheetScaffold`：`MentionSourceEditorSheet`、`PromotionAccountSessionSheet`（三步卡 + 观察结果卡/提示）、`PromotionReadinessSheet`、`PromotionCompetitorEditorSheet`、`PromotionPrepareSheet`、`PromotionShareSheet`（渠道/文案/二维码卡片 + 底栏复制/打开）、`PromotionReportPackVerifySheet`（含夹具复用）、`PlaybookRunSheet`、`PromotionCampaignEditorSheet`、`PromotionPublicationSheet`；保留 `ops.*` / `promotion.reports.verify.*` 标识、确认对话框与全部审批/只读/身份围栏。
- 基线：移除 10 个文件（174 个 `*Sheet` / 63 Scaffold / 111 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `promotion-setup`、`promotion-readiness`、`promotion-report-pack-verify`、`promotion-report-snapshot`、`promotion-publication`、`promotion-accounts` 32/32 全过（`--no-activate` 后台封闭实例）。

## 弹窗/Sheet 视觉体系统一 · 第七批（跨模块小弹窗，2026-12-22，未发版）

- 迁移 11 个 Sheet 到 `DesireSheetScaffold`：`APIDebugSaveSheet`、`APIDebugCurlSheet`、`ScheduledDownloadSheet`、`DownloadPreviewSheet`（保留 QuickLook 全幅预览 + Show in Finder/关闭）、`ModeGuideSheet`、`LayerStackSheet`、`MCPGuardsSheet`、`JobChainResumeSheet`、`DiagnosticsUploadSheet`、`ConversationTrashSheet`、`WhatsNewSheet`。
- `DesireSheetScaffold` 新增可选 `titleIdentifier`（默认 nil），`JobChainResumeSheet` 用其保留 `jobs.chain.sheet.title` AX 标识。
- 基线：移除 11 个文件（174 个 `*Sheet` / 74 Scaffold / 100 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `conversation-trash`、`job-chain`（含 E82）、`api-debug` 23/23、`api-debug-reliability` 20/20 全过（`--no-activate` 后台封闭实例）。

## 弹窗/Sheet 视觉体系统一 · 第八批（Reader / Tabs / Notifications / Sync / Backup，2026-12-22，未发版）

- 迁移 6 个 Sheet 到 `DesireSheetScaffold`：`ReaderColorsSheet`（配色行卡片 + 对比度/错误提示 + 预览）、`ReaderHighlightsSheet`（高亮卡片、颜色菜单/复制/相关/删除/备注保留）、`TabLifecycleSheet`（生命周期行卡片 + `tabs.lifecycle.*` 标识保留）、`NotificationActionSettingsSheet`（动作矩阵卡片 + `notifaction.*` 标识保留）、`SyncQRLoginSheet`（二维码/状态居中 + 底栏取消/重新生成）、`BackupImportSheet`（模式/域勾选/口令卡片 + 底栏合并/替换）。
- 基线：移除 6 个文件（174 个 `*Sheet` / 80 Scaffold / 94 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `reader-colors`、`notification-actions`、`tab-lifecycle` 19/19 全过（`--no-activate` 后台封闭实例）。

## 弹窗/Sheet 视觉体系统一 · 第九批（归档/涂黑报告/动画/回顾/记忆/CSV，2026-12-22，未发版）

- 迁移 6 个 Sheet 到 `DesireSheetScaffold`：`ArchiveRulesEditorSheet`、`PDFRedactionReportSheet`（含 `pdf.redaction.*` 标识）、`FrameAnimationSheet`（含 `image.anim.*`）、`ReviewSheet`、`MemoryScopeCorrectionSheet`（含 `memory.scope.*`）、`CSVImportSheet`。
- 基线：移除 6 个文件（174 个 `*Sheet` / 86 Scaffold / 88 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `image-animation`、`pdf-redaction-verify` 16/16 全过（`--no-activate` 后台封闭实例）。

## 弹窗/Sheet 视觉体系统一 · 第十批（Sync / Notifications / Privacy / Download / Whiteboard，2026-12-22，未发版）

- 迁移 5 个 Sheet 到 `DesireSheetScaffold`：`SyncOnboardingSheet`（引导 checklist 增加可选 header 开关，快照夹具保持默认头）、`NotificationHistorySheet`、`PrivacyScopeSheet`、`DownloadVerificationSheet`、`BoardGallerySheet`。
- 基线：移除 5 个文件（174 个 `*Sheet` / 91 Scaffold / 83 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `notification-history`、`privacy-scope` 18/18、`download-integrity` 14/14 全过（`--no-activate` 后台封闭实例）。

## 智能体聊天窗口：排队多条编辑 / 回合折叠 / 消息条（2026-12-22，未发版）

- 用户三项反馈：① 排队消息支持多条且可修改；② 一轮对话的消息支持折叠展开（对齐 ZCode/Codex）；③ 聊天加截图中的左侧消息条与悬停预览卡。
- 排队：新增 `AgentQueuedMessagesStrip`（Props in / Callbacks out），逐条显示全部排队消息（滚动封顶），支持就地多行编辑保存/取消、删除、清空、立即执行，并显示引用/图片/附件角标；`AgentSessionStore` 的 `QueuedMessage.text` 改可变、新增 `updateQueuedMessage` 并持久化；修复 `runQueuedNow` 原先取消当前回合会清空其余排队项且丢失图片/附件/引用/来源/回调的问题。
- 折叠：新增 Foundation-only `AgentConversationOutlineCore`（按用户消息分轮、预览归一化/截断、耗时文案、消息→轮定位；进 `tests/run.sh` SOURCES + harness 断言）与 `AgentTurnSummaryBar`（已工作耗时/工具数/Working…，折叠显示最终回复预览）；`AgentPanel` 按轮渲染，用户消息始终可见、回复组默认展开可手动折叠，流式尾轮实时预览；查找/搜索跳转前自动展开目标折叠轮。
- 消息条：新增 `AgentMessageOutlineRail`（按轮刻度，悬停/点选预览卡显示提问+回复摘要+工具数/耗时+跳到这一轮；点击刻度展开折叠轮并滚动跳转，2.5 秒后收起选中卡；宽窗时对齐居中内容列左缘）。`DesireSheetScaffold` 先前新增的 `titleIdentifier` 继续保留。
- 调试/测试：`POST /diag/agent-queue`（DEBUG-only，seed/state/clear，发 bridge ep 文档）供 UI E2E；新增 `tests/agent-chat-outline-e2e.py` 并登记 `tests/targeted.json` 的 `agent-chat-outline`（借用前台、自动跳过首启引导、归还前台，34/34）；本地化新增 4 键并补全 3 个时长键中文译文（共 **10760** 键）；Debug 构建 0 error / 0 warning（首次全模块后增量）；`tests/run.sh` 纯逻辑 **10490/0**；定向 `agent-find` 16/16；目视核对排队条、折叠摘要条与消息条预览卡布局。

## Boss 直聘打开前后反复闪烁修复（2026-12-22，未发版）

- 现象：封闭实例访问 `https://www.zhipin.com/`（落到 `/shenzhen/?seoRefer=index`）后每约 1.1 秒整屏重载一次，帧采样交替出现整屏白帧（DOM 6412→29、`performance.now` 重置、`document.referrer` 等于当前 URL）。
- 根因定位：同一页面在裸 WKWebView（相同 UA/配置、无注入脚本）稳定不重载；逐个注入内置 UserScript 二分，锁定 `console-intercept.js`。站点 `security/121/geek/index.js` 与 `main.js` 的防调试逻辑把带陷阱的对象/函数传给 `console.log`（`toString` 计数、`this.div` 的 `id` getter 计数，≥2 次即调用页面重载）；旧钩子为了做预览对参数执行 `String()` / 属性读取，反复触发陷阱。单测验证 `String(obj)` 即足以触发，仅固定字符串 postMessage 或只做 `typeof` 不触发。
- 修复：`UserScripts/console-intercept.js` 日志路径改用无副作用 `typeof` / `Array.isArray` 类型标签（对象→`Object`、数组→`Array`、函数→`ƒ function`），保留对象句柄；`__desireConsole.describe` 只在显式展开时读 data descriptor（accessor 显示 `[getter]`）、DOM 元素用 `getAttribute('id'/'class')` 避开站点 getter；console 包装补 `name`/`length`/原生 `toString` 外观；未捕获 Promise 拒绝也只读 descriptor 的 message/stack。
- 验证：新增 `tests/console-trap-safety-e2e.py`（本地毒 getter/toString 陷阱页，页面不重载、计数 0、`/console` 仍收到字符串/原始值/安全对象占位、native 外观）**10/10**，登记 `tests/targeted.json` 的 `console-trap-safety`；本地裸 WebKit 注入全部内置脚本 + Boss 页面稳定；封闭 Desire 实例访问 Boss 首页连续 8 次采样 `performance.now` 单调增长、DOM 节点恒 6413、无重载、截图正常；Debug 增量构建 0 error / 0 warning。

## 弹窗/Sheet 视觉体系统一 · 第十一批（Image/Agent/FormAutofill/ContentBlocking/Promotion，2026-12-22，未发版）

- 迁移 10 个文件到 `DesireSheetScaffold`：`ImageExportReportSheet`、`ImagePrintSheet`、`SkillGallerySheet`、`PaymentCardsSection`（私有 `PaymentCardEditorSheet`）、`SkillContractSheet`、`DPPStudioExecutionSheet`、`FilterManifestExportSheet`、`AgentMemoryConflictSheet`、`ModelProfileImportSheet`、`PlaybookEditorSheet`；快照夹具（`SkillContractFixtureView`、`DPPStudioExecutionFixtureView`、`ModelProfileImportFixtureView`）保持不变，`image.export.report.*` / `dppstudio.execute.*` / `filter.manifest.export.*` / `agent.profiles.import.*` 等标识保留。
- 基线：移除 10 个文件（174 个 `*Sheet` / 101 Scaffold / 73 旧 Sheet）；本地化新增 1 键至 **10761**（三语齐全/格式零问题）；Debug 增量构建 0 error / 0 warning；定向 E2E `filter-list-manifest`、`image-export-integrity`、`skill-contract`、`dpp-studio-execution` 15/15、`model-profile-portable` 19/19 全过（`--no-activate` 后台封闭实例）。

## 弹窗/Sheet 视觉体系统一 · 第十二批（PDF/Agent/Browsing/Tabs/Promotion/APIDebug，2026-12-22，未发版）

- 迁移 10 个文件到 `DesireSheetScaffold`：`PromotionCampaignAssetsSheet`、`PDFSecuritySheets`（`PDFWatermarkSheet` 与 `PDFPasswordSheet`）、`ToolSitePolicySheet`、`SpreadsheetConditionalSheet`、`DatasetCollectSheet`、`AgentVariantCompareSheet`、`TabResourceCenterSheet`、`PromotionIdentityHistorySheet`、`APIDebugEnvironmentSheet`、`PromotionMetricsImportSheet`；保留 `watermark-*` / `lock-*` / `agent.sitePolicy.*` / `ops.identityHistory.*` 等 AX 标识、快照夹具与页面内确认对话框。
- 基线：移除 10 个文件（174 个 `*Sheet` / 111 Scaffold / 63 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `pdf-security`、`agent-site-policy`、`operations-identity-history`、`xlsx-conditional` 18/18、`dataset-diff` 11/11 全过（`--no-activate` 后台封闭实例）。

## 弹窗/Sheet 视觉体系统一 · 第十三批（Image/Agent/PageWatch/ContentBlocking/Browsing/Jobs，2026-12-22，未发版）

- 迁移 10 个文件到 `DesireSheetScaffold`：`ImageAlphaTrimSheet`、`ModelProfileHealthSheet`、`FormFillPreviewSheet`、`DPPAdapterHistorySheet`、`PageWatchCenterSheet`、`FilterManifestImportSheet`、`SpreadsheetStructureSheet`、`ImageFrameSequenceSheet`、`SkillHistorySheet`、`RunTraceSheet`；保留 `image.trim.*` / `agent.health.*` / `dpp.adapter.history.*` / `filter.manifest.import.*` / `image.frames.*` / `skill.history.*` / `run.trace.*` 等标识、HSplitView/双栏、确认框与快照夹具。
- 基线：移除 10 个文件（174 个 `*Sheet` / 121 Scaffold / 53 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `pagewatch`、`xlsx-structure`、`skill-history`、`image-alpha-trim`、`run-trace`、`dpp-adapter-history`、`model-profile-health`、`filter-list-manifest` 24/24 全过；`form-fill-preview` 56/58 的 2 项失败为既有中文界面断言（工具回执/导航错误文案为 zh-Hans，测试仍按英文子串匹配），不涉及本次可视化改动。

## 弹窗/Sheet 视觉体系统一 · 第十四批（VideoPro/Agent，2026-12-22，未发版）

- 迁移 3 个文件到 `DesireSheetScaffold`：`VideoClipReplaceSheet`（保留确认/错误提示与 `video.clip.replace.*`）、`SkillEffectReportSheet`（条目/校验结果卡片化与 `skills.effectReport.*`）、`DPPAdapterHistoryDiffSheet`（差异分区与 `dpp.adapter.history.diff.*`）；快照夹具保持不变。
- 基线：移除 3 个文件（174 个 `*Sheet` / 124 Scaffold / 50 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `video-clip-replace`、`skill-effect-report`、`dpp-adapter-history-diff` 25/25 全过（`--no-activate` 后台封闭实例）。

## 弹窗/Sheet 视觉体系统一 · 第十五批（Agent/Promotion/ImagePro，2026-12-22，未发版）

- 迁移 4 个文件到 `DesireSheetScaffold`：`SkillImportPreviewSheet`（汇总/阻断/契约/风险卡片与底栏安装，保留 `skill.import.*`）、`DPPStudioReceiptHistorySheet`（保留双栏回执列表/详情滚动与导出/清空确认）、`PromotionCadenceSheet`（策略控件/状态卡片与底栏，保留 `promotion.cadence.*`）、`ImageSourceRelinkSheet`（`ImageSourceRelinkContent` 迁移并复用夹具，保留 `image.sourceRelink.*`）。
- 基线：移除 4 个文件（174 个 `*Sheet` / 128 Scaffold / 46 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `promotion-cadence`、`skill-import-preflight`、`dpp-studio-receipt-history`、`dpp-studio-receipt-export`、`image-source-relink` 21/21 全过（`--no-activate` 后台封闭实例）。

## 弹窗/Sheet 视觉体系统一 · 第十六批（Promotion/Agent/MCP/ContentBlocking，2026-12-22，未发版）

- 迁移 4 个文件到 `DesireSheetScaffold`：`PromotionPublicationAuditSheet`（日期/账号筛选卡、摘要/校验结果卡与底栏导出/核验）、`DPPAdapterCheckupSheet`（适配器摘要/选择卡、变化行卡片）、`MCPToolInventorySheet`（基线卡/变化卡片/空态与底栏，保留 `mcp.inventory.*`）、`FilterListHistorySheet`（当前摘要/历史列表/选中详情卡片，保留确认对话框与 `filter.history.*`）。
- 基线：移除 4 个文件（174 个 `*Sheet` / 132 Scaffold / 42 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `mcp-tool-inventory`、`promotion-publication-audit`、`filter-list-history`、`dpp-adapter-checkup` 27/27 全过（`--no-activate` 后台封闭实例）。


## 弹窗/Sheet 视觉体系统一 · 第十七批（Promotion/Agent/ImagePro，2026-12-22，未发版）

- 迁移 5 个文件到 `DesireSheetScaffold`：`PromotionRunbookStepEditorSheet`（字段表单/字数与错误提示、保留 `ops.runbook.step.*`）、`DPPSelectorHealthSheet`（只读历史列表/空态、保留清空确认与适配器体检 Sheet）、`CompetitorHistorySheet`（双栏历史列表/详情、保留 changesOnly 与行标识）、`ImageProjectCompactSheet`（预览/孤儿列表/底栏另存与覆盖确认）、`ApprovalHistoryAuditSheet`（筛选区/预览卡/导出核验结果与问题列表）。
- 基线：移除 5 个文件（174 个 `*Sheet` / 137 Scaffold / 37 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `promotion-runbook-edit`、`dpp-selector-health`、`promotion-competitor-history`、`image-project-compact`、`approval-history-audit` 139/139 全过（`--no-activate` 后台封闭实例）。


## 弹窗/Sheet 视觉体系统一 · 第十八批（Agent/BrowserImport/ImagePro/VideoPro，2026-12-22，未发版）

- 迁移 5 个文件到 `DesireSheetScaffold`：`ApprovalPolicyTransferPreviewSheet`（迁移预览摘要/条目卡片/风险提示与底栏选择计数/应用取消，保留 `agent.policyTransfer.*`）、`DPPStudioDraftReviewSheet`（基础变化横幅/风险标记/差异滚动区与底栏保存取消，保留 `dppstudio.draftReview*`）、`BrowserImportSheet`（检测档案列表/预览/导入报告，保留 `CSVImportSheet` 嵌套弹窗）、`ImageBatchEXIFSheet`（源/输出目录与字段表单、清理开关、结果/补跑面板与底栏运行，保留 `imagebexif.*` 与 `image.batch.exif.*`）、`VideoMixImportSheet`（方案预览卡片/冲突策略/底栏应用，保留 `video.mixpack.import.*`）。
- 基线：移除 5 个文件（174 个 `*Sheet` / 142 Scaffold / 32 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `agent-policy-transfer`、`dpp-studio-draft`、`image-batch-exif`、`image-batch-exif-retry`、`video-mix-pack` 113/113 全过（`--no-activate` 后台封闭实例）；`BrowserImportSheet` 无独立 E2E，静态解析/编译与约定巡检通过。


## 弹窗/Sheet 视觉体系统一 · 第十九批（VideoPro/MCP/Promotion/Agent，2026-12-22，未发版）

- 迁移 5 个文件到 `DesireSheetScaffold`：`VideoMixSnapshotsSheet`（说明/保存行/快照列表与选中详情卡，保留导入 Sheet 与删除确认及 `video.mixsnapshot.*`）、`MCPCatalogSheet`（提示/资源卡片与刷新/底栏，保留 `mcp.catalog.*`/`mcp.prompt.*`/`mcp.resource.*`）、`PromotionReplySheet`（回复上下文/证据提示/模板预览与底栏操作，按预览展开调整高度并保留 `ops.reply.*` 与模板管理 Sheet）、`MulticamSheet`（多机位创建列表/机位卡/切点与底栏操作，保留三处确认/提示弹窗）、`AgentArchiveSheet`（头部统计与关闭、搜索条/提示条/归档列表/底栏恢复清空，保留 `agent.archive.*` 与恢复/清空确认）。
- 基线：移除 5 个文件（174 个 `*Sheet` / 147 Scaffold / 27 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `video-mix-snapshots`、`mcp-catalog`、`promotion-interaction-evidence`、`archive-browser`、`promotion-reply-templates` 132/132 全过（`--no-activate` 后台封闭实例）；`MulticamSheet` 无独立 E2E，静态解析/编译与约定巡检通过。


## 弹窗/Sheet 视觉体系统一 · 第二十批（ImagePro/ContentBlocking/VideoPro/Promotion/Excerpts，2026-12-22，未发版）

- 迁移 5 个文件到 `DesireSheetScaffold`：`ImageProjectAuditSheet`（路径/审计按钮、诊断滚动区、备份与历史列表及全部确认框，保留 `image.sourceRelink.open`/`image.compact.open`/`image.project.*`）、`FilterListCleanupContent`（内部迁移并复用清洗夹具：统计卡/样本/清理预览/底栏保存与取消，保留 `filters.cleanup.*`）、`VideoBulkRelinkSheet`（目录扫描行/候选映射列表/底栏应用，保留 `video.relink.*`）、`PromotionCalendarConflictsSheet`（摘要/刷新、冲突列表/建议改期/底栏操作，保留 `promotion.calendar.conflicts.*`）、`ExcerptBacklinkSheet`（摘录内容副标题与引用命中列表）。
- 基线：移除 5 个文件（174 个 `*Sheet` / 152 Scaffold / 22 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `filter-list-cleanup`、`image-project-collect`、`image-project-history-manage`、`promotion-calendar-conflicts`、`video-project-relink` 133/133 全过（`--no-activate` 后台封闭实例）；`ExcerptBacklinkSheet` 无独立 E2E，静态解析/编译与约定巡检通过。


## 弹窗/Sheet 视觉体系统一 · 第二十一批（Agent/ImagePro/Promotion，2026-12-22，未发版）

- 迁移 4 个文件到 `DesireSheetScaffold`：`MemoryImportPreviewSheet`（输入/预览/结果三态与动态底栏，保留 `memory.import.*` 与关闭时丢弃计划的清理）、`ImagePresetLibrarySheet`（四类计数胶囊/导出导入双栏/消息与替换确认，保留 `image.presetLibrary.*`）、`ImageTemplateLibrarySheet`（模板列表/捕获行/包按钮/导入预览与冲突确认，保留 `image.templates.*`）、`PromotionPostRevisionSheet`（时间线/差异详情双栏与底栏恢复/清空，保留 `promotion.post.revisions.*` 与两处确认对话框）。
- 巡检修正：`check-sheet-scaffold.py` 的 `SHEET_DEF` 改为要求 `Sheet` 前至少一字符，排除 `SpreadsheetReader.swift` 里的纯数据模型 `struct Sheet`（误报，不需要套 Scaffold），并补 self-test 用例；`SpreadsheetReader.swift` 从基线移除。
- 基线：移除 5 个文件（174→173 个 `*Sheet` 文件 / 156 Scaffold / 17 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `memory-import-preview`、`image-preset-pack`、`image-template-library`、`promotion-post-revisions` 147/147 全过（`--no-activate` 后台封闭实例）。


## 弹窗/Sheet 视觉体系统一 · 第二十二批（Browsing/Downloads/VideoPro，2026-12-22，未发版）

- 迁移 4 个文件到 `DesireSheetScaffold`：`PDFCompareSheet`（选项栏/双栏对比正文与底栏复制/导出，保留 `pdf.compare.*`）、`DownloadLibraryRepairSheet`（目录/摘要/列表/消息与底栏修复操作，保留 `downloads.library.*` 与缺失清理确认）、`VideoExportPresetPackSheet`（同时迁移 `VideoExportPresetPackExportContent` 与 `VideoExportPresetPackImportContent`，保留各自 AX 标识、导入校验与应用语义、导出/导入夹具）、`VideoLUTHealthSheet`（健康摘要/列表/建议重链与底栏操作，保留 `video.lut.health.*` 与清空确认）。
- 基线：移除 4 个文件（173 个 `*Sheet` / 160 Scaffold / 13 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `pdf-compare`、`download-library-repair`、`video-export-preset-pack`、`video-lut-health` 111/111 全过（`--no-activate` 后台封闭实例）。


## 弹窗/Sheet 视觉体系统一 · 第二十三批（VideoPro/Promotion/Agent，2026-12-22，未发版）

- 迁移 4 个文件到 `DesireSheetScaffold`：`VideoAnimationSheet`（内容视图使用 Scaffold，并把 `VideoAnimationSheetContent.swift` 合并进同文件避免基线条目误报，快照类型名不变）、`FrameSequenceSheet`（`FrameSequenceSheetContent`：格式/范围/帧率/宽度/前缀/目录与动态进度/底栏，保留 `video.frames.*` 与快照夹具）、`PromotionReplyTemplateSheet`（同时迁移 `ReplyTemplateHistoryView` 历史子面板：列表/详情双栏、底栏恢复清空与两处确认）、`AgentTraceView`（内嵌 `ruleDraftSheet` 与 `WorkflowSaveSheet` 迁移 Scaffold，保留 Trace 页面头与原有草稿保存语义）。
- 基线：移除 4 个文件（173 个 `*Sheet` / 164 Scaffold / 9 旧 Sheet）；Debug 增量构建 0 error / 0 warning；定向 E2E `video-animation-export`、`video-frame-export`、`promotion-reply-templates` 74/74 全过（`--no-activate` 后台封闭实例）；`AgentTraceView` 内嵌弹窗无独立 E2E，静态解析/编译与约定巡检通过。


## 弹窗/Sheet 视觉体系统一 · 第二十四批（内嵌 Sheet 七文件，2026-12-22，未发版）

- 迁移 7 个文件中的内嵌 Sheet 到 `DesireSheetScaffold`：`AgentSettingsSection`（`MCPEditSheet`/`MCPLogSheet`）、`AgentSkillsView`（`AgentSkillEditorSheet`/`AgentSkillPreviewSheet`/`SkillShareSheet`）、`PromotionView`（`PromotionGoalEditorSheet`/`PromotionPublishSheet`）、`ReaderView`（`ReaderSummarySheet`）、`GeneralSettingsSection`（`AddCustomEngineSheet`，顺手去掉重复的 keyword 输入块）、`SyncSettingsSection`（`ConflictAuditSheet`/`ConflictDetailsSheet`）、`MultiTrackEditorView`（`SourceMonitorSheet`）。
- 基线：移除 7 个文件（173 个 `*Sheet` 文件 / 171 Scaffold / 2 旧 Sheet，剩 `DPPStudioSheet` 与 `WebAppManifestUpdateSheet`）；Debug 增量构建 0 error / 0 warning；定向 E2E `mcp-edit`、`reader-find-print`、`promotion-publication`、`skill-import-preflight` 77/77 全过（`sync-conflict` 因本地同步 API 未起按约定 SKIP；`--no-activate` 后台封闭实例）。


## 弹窗/Sheet 视觉体系统一 · 第二十五批（DPP Studio/WebApp 收尾，2026-12-22，未发版）

- 迁移最后 2 个文件到 `DesireSheetScaffold`：`DPPStudioSheet`（主编辑器改为可滚动内容区，保留草稿横幅/表单/JSON 编辑/校验/预览/试跑/捕获/下载规则各区块与底栏保存/关闭及全部嵌套 Sheet 和状态监听）、`WebAppManifestUpdatePreview`（接入 Scaffold 并扩展可选 `leading` 自定义头部图标以保留 App 图标/字母徽标，保留状态卡/差异卡/历史卡与确认对话框）。
- 基线清零：173 个 `*Sheet` 文件 / 173 个已用 Scaffold / 0 旧 Sheet；Debug 增量构建 0 error / 0 warning；定向 E2E `dpp-studio-draft`、`dpp-studio-preview`、`dpp-studio-trial`、`dpp-studio-repair`、`webapp-manifest-update` 144/144 全过（`--no-activate` 后台封闭实例）。


## v0.9.48 实施记录（八主题八项，2026-12-22，未发版）

- 从 `main` `409d8dac` 带入规划提交 `9656a592` 建 `feat/v0.9.48`，实施提交 `dbad8c78`（44 文件，+7278/-117）。未推送/未合 main/未发版。
- **O-19 XLSX 工作表结构管理**：新增 `XLSXSheetStructureCore/Service`，解析 workbook/rels 定位真实 `xl/worksheets/sheetN.xml`（稳定 SheetRef），支持 add/duplicate/rename/delete/move，备份/原子写/`unzip -t`/回读/回滚、清 calcChain、拒绝公式引用/未支持部件/非法重名；`SpreadsheetReader`/`SpreadsheetXLSXWriter` 改为关系解析，`SpreadsheetViewerView` 工作表菜单落地并清缓存重载；桥 `GET /spreadsheet/sheets` + `POST /documents/spreadsheet/sheet-op`。偏差：Viewer/Panes 仍按 ordinal 重载全部缓存，不做公式跨表重写。
- **A-19 Agent 草稿/队列跨重启**：`Conversation` 手写 `decodeIfPresent` 新增 Optional `inputDraft`/`queuedDraftRecords`；`AgentSessionStore` 恢复/保存完整草稿与队列附件/引用/来源（兼容旧 `queuedMessages` 文本）；`AgentPanel` 450ms 防抖 + 切会话/提交前刷盘；DEBUG 桥 `/diag/agent-draft`。live E2E 只测 debug 读写，未做真实跨进程重启恢复。
- **B-18 书签重定向安全更新**：`BookmarkRedirectPlanCore`（分类/planHash/stale/选择校验/undo 冲突）+ `BookmarkLinkChecker.bookmarkID` + `BookmarkStore` plan/apply/undo + `BookmarkHealthSheet` 勾选/结果/撤销 + 三桥端点。undo 冲突/过期细节由 harness 覆盖。
- **F-19 DPP 更新预检**：`DPPAdapterUpdatePreviewCore/Service/Sheet` + `DPPAdapterStore.prepareRemoteUpdate`/`installPreparedRemoteUpdate` + `DPPSettingsSection`「Review Update…」+ 桥 `preview|apply`；单次下载、签名/固定版本、差异/风险、10 分钟计划、planHash/confirm/stale 校验；保留旧直接安装入口。未做 fake 签名远程包实际安装 E2E。
- **W-20 定时工作流输入**：`WorkflowScheduleInputCore` + `ScheduledTask` Optional `workflowInputs/workflowInputSignature` + `AgentScheduler` 到期预检/阻断记录 + `WorkflowScheduleSheet`/`WorkflowPanel` + 桥与既有 `scheduleWorkflow` 工具 `inputs`。拒绝敏感输入/步骤；未做到期触发 live E2E。
- **V-20 调色 Look 迁移包**：`VideoColorLookPackCore/Service/Sheet` + `ColorLookSheet` Export/Import 入口；目录包 schema `desire-video-color-look/1`、受管 LUT 内容寻址、限额、冲突策略 rename/skip/replace、packHash、一步 undo；无独立 live E2E。
- **I-19 批量水印作业**：`ImageBatchWatermarkManifestCore/Store/Sheet` + 本地参数预设 + `ImageEditorView` 菜单；Agent `batchWatermarkImages` 与 `JobControl.cancel` 统一委托 Store；manifest/避免覆盖/失败补跑/取消核心就绪。live E2E 覆启动/2 图完成/输出/无失败补跑；取消/坏图/部分失败补跑与 `JobDetailView` manifest 入口未接线/未 live 覆盖。
- **P-20 运营日历 ICS**：`PromotionCalendarICSCore/Service/Sheet` + `PromotionCalendarSection` 入口 + 预览/导出桥；RFC 5545 转义/75 octet 折行/CRLF/全天/UTC/确定性 UID、原子写/`.bak`/回读/SHA。live E2E 为空间历，填充日历/系统日历导入未验。
- 验证：harness **10517/0**（新增 `testV0948Core`）；`v0948-features` **26/26**（`--no-activate` 封闭实例，登记 397 面）；回归 `spreadsheet-writeback` 27/27、`spreadsheet-format` 9/9、`image-export-watermark` 11/11、`video-color-look` 23/23、`promotion-calendar-conflicts` 33/33；本地化 **10876** 键（新增 115 三语）、格式 1357 键 0 问题、conventions 2051 文件零违规、Sheet **178/178 Scaffold / 0 旧 Sheet**、工具名 351 一致、桥路由/定向/CHANGELOG 校验通过；Debug 构建 0 error / 0 warning。
- 待「发」后处理：`run-190`、`agent-eval`、What's New 0.9.48、`release-gates.sh 0.9.48`、双架构 Release/上传；`docs/BRIDGE.md` 已补 v0.9.48 段，但 `GET /` endpointCatalog 未补扩展路由；V-20/F-19/W-20/A-19/P-20/I-19 的 live 端到端缺口与 O-19 稳定 key 后续见规划稿 §16。


## v0.9.48 发版前深耕补齐（2026-12-22，提交 `7fdddf96`，未发版）

- **I-19**：`JobDetailView` 接入 `ImageBatchWatermarkSummaryView`（摘要/失败项/重试/Show Output）；任务启动/重试即写 `artifactURL`（运行中可读 manifest）；修复本地水印预设启动未加载（Store 初始化即 `ensurePresetsLoaded`）；新增 DEBUG 挂起门闩与预设辅助桥，`imagebatchwatermarkdetail` 快照；实测坏图部分失败→修复仅补失败项→无失败拒绝→3 图挂起 `/jobs/cancel`（1 done/2 cancelled/源不变）→预设跨重启保留。
- **V-20**：新增桥 `POST /video/color-look-pack/export|preview|apply`（父目录/包拒绝符号链接，`replace` 需 `confirmReplace`，`expectedPackHash` 防陈旧）；实测含受管 `.cube` 导出→预览哈希→rename 导入为 `Pack Warm (2)` 复用同字节 LUT→一步 undo→replace 未确认拒绝/确认替换→hash 过期与缺包拒绝。
- **F-19**：`DPPAdapterStore.prepareUpdatePayload` 统一签名/信任/固定版本/pin 状态；`ImportError` 映射错误码与过期计划清理；DEBUG `/diag/dpp/update/preview-local` 用本地签名包走同一预检/差异/安装路径；实测 v1→v2 安装、历史备份、钉住拒绝降级、篡改签名与撤销信任拒绝；harness 补全 untrusted/invalid/malformed/downgrade/nameMismatch/expired/name 校验。
- **W-20**：实测排程带 `inputs`→`/agent/tasks/evaluate` 模拟到期执行 3 步成功且历史无输入值→修改声明后 `needs-review` 阻断并写失败记录且不产生 workflow run→恢复声明成功→`scheduleWorkflow` 工具带 inputs 更新排程；harness 补敏感输入/步骤、needs-review、缺必填断言。
- **A-19**：DEBUG `/diag/agent-draft` 支持富草稿（引用/图片/附件）与 `seedQueue`/`reset`；实测导入 live 会话→富草稿+两条完整队列→草稿/队列不进会话 JSON 导出→同一封闭 dataDir 重启→打开保存会话后全字段恢复；harness 补 Conversation 富字段往返/旧文本兼容。
- **P-20**：实测真实草稿数据导出 ICS（CRLF/事件数/转义逗号分号/`SUMMARY`/每行 ≤75 UTF-8 字节/VALUE=DATE/确定性 UID）、已有文件拒绝、覆盖留同字节 `.bak`、非 `.ics` 拒绝。
- **O-19 / B-18**：实测公式引用重命名 `formula-reference` 源不变、最后工作表删除 `last-sheet` 源不变；B-18 未确认 apply 零写、undo 冲突 `undo-conflict`+ids 且保留人工改动。
- **端点目录/测试**：`GET /` 的 `endpointCatalog` 合并 `v0948EndpointCatalog()` 全部 19 路由（实测命中）；`check-routes.py` 同步扫描 `AutomationServer+V0948.swift`；新增 `tests/v0948-deep-e2e.py`（87 项，结尾重启封闭实例），登记 `v0948-deep` 398 面。
- **最终验证**：`tests/run.sh` **10526/0**；`v0948-features` **27/27**、`v0948-deep` **87/87**；回归 `workflow-params` 21/21、`dpp-adapter-signing` 9/9、`video-color-look` 23/23、`spreadsheet-writeback` 27/27、`spreadsheet-format` 9/9、`image-export-watermark` 11/11、`promotion-calendar-conflicts` 33/33、`image-batch-retry` 20/20；本地化 **10879** 键、格式 1359/0、conventions 2052 零违规、Sheet 178/178、定向 398、工具名 351 一致、routes/CHANGELOG verify 通过；Debug 增量构建 **0 error / 0 warning**。
- 仍留：F-19 真 HTTPS 外网拉取（本地签名夹具代替下载步骤）、A-19 空白面板重启后需打开会话（自动 `resumeLatestConversation` 属面板出现路径）、W-20/V-20/F-19 Sheet AX 驱动、O-19 稳定 key 缓存/公式引用重写；`run-190`/`agent-eval`/What's New/Release 闸门与双架构上传等说「发」后执行。

## v0.9.48 发版记录（2026-12-22）

- 用户说「发」。`feat/v0.9.48` 快进合入 `main`（含 What's New `6ecc0535`）；`scripts/release-gates.sh 0.9.48` 回执 **`31aa9d4a`**（`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；其余按需项 skipped）。
- `scripts/release.sh 0.9.48` 创建并推送 `release/v0.9.48`，冻结提交 **`42cc1276f2e2f91164e9a5c76104dfb2e33ae0ad`**（版本 0.9.48 / 构建 689；CHANGELOG 冻结 + website zh/en/llms/sitemap 同步）；脚本内 harness **10526/0**、本地化 **10887** 键、What's New **54** 条最新 0.9.48、Rust fmt/clippy/test 全过。
- **签名事件**：Apple Development 证书 `9243E9F9…` 再次被吊销（`CSSMERR_TP_CERT_REVOKED`，Gatekeeper 将 arm64 签名包移入废纸篓）。自此固定使用稳定自签 `Desire Local Signing`（`~/.config/desire-signing/env.sh`，默认），`apple-env.sh` 已封存为 `apple-env.sh.revoked-9243.bak`；v0.9.47（Apple Team）→ v0.9.48（旧自签）由 `UpdateSigningPolicyCore` 的 `legacy-rollback` 接受，首次读钥匙串可能多一次授权。
- 稳定自签续跑 `release-local.sh 0.9.48 --from package` + `--from publish` 完成上传/回验：arm64 `Desire-v0.9.48-macos-arm64.zip` **83,386,580 B** SHA-256 `a441b6f781b174549de26eb3dfc400007f60cb6b5d687bbc01cfc09feeccc415`；x86_64 `Desire-v0.9.48-macos-x86_64.zip` **87,663,331 B** SHA-256 `034f5ec41aff36bfcacb88e4e4985f5f302e5be91db6136cd5844513cad3ef79`；`SHASUMS256.txt` 195 B `74f27572d5a07ed9429aa98237aa2c25d32d536b6c10b5db8dd3cc9453300ce5`；`rollout.json` 35 B `4af3afc373f945bdb994b679f8f0500cb01d5b5e384ba871f9899d4eb66ace89`；double-arch Release 0 warnings。
- tag `v0.9.48` → `42cc1276f2e2f91164e9a5c76104dfb2e33ae0ad`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.48 ；`release/v0.9.48` 合回 main 并推送。清理 `defaults delete me.siwi.Desire.automation`；无残留进程/端口；未触碰 `/Applications/Desire.app`。文档回填见本节（main 后续提交）。


## v0.9.49 实施记录（八主题八项，2026-12-22，未发版）

- 从 `main` `efbdb482`（含 v0.9.49 规划提交）建 `feat/v0.9.49`，实施提交 `6223773d` 一次完成八主题八项，未推送/未合 main/未发版。实现范围：B-22 书签健康计划/自校验报告导出；A-20 会话草稿中心/安全丢弃；F-20 DPP 更新忽略偏好与信任/版本钉住管理 Sheet；W-21 定时工作流五模式周期编辑器与无损更新；V-21 Look 多选批量套用/一步 undo；I-20 批量水印预设目录包（受管图片资产/冲突预览/一步 undo）；O-22 XLSX 工作表隐藏/取消隐藏与可见性保护/异常全隐藏提示；P-21 运营日历每日提醒/去重/通知闸/点击路由。新增 8 个 Core 进 `tests/run.sh`，桥端点集中在 `App/AutomationServer+V0949.swift` 并合并 `GET /` 目录。
- 验证：harness **10583/0**（新增 `testV0949Core`，+57）；新定向 8 面合计 **92/92**（`bookmark-health-report` 14/14、`agent-draft-center` 11/11、`dpp-adapter-update-prefs` 7/7、`workflow-schedule-recurrence` 11/11、`video-color-look-batch` 12/12、`image-watermark-preset-pack` 13/13、`xlsx-sheet-visibility` 12/12、`promotion-calendar-reminders` 12/12）；回归 `v0948-features` 27/27、`video-color-look` 23/23、`dpp-adapter-signing` 9/9、`spreadsheet-writeback` 27/27、`spreadsheet-format` 9/9、`sheet-design` 23/23；`v0948-deep` **87/87**（首次运行因本机锁屏 82/87，解锁后复跑全过，确认锁屏守卫行为非回归）；本地化 **11037** 键（+150 三语）、格式 1386/0、conventions 2072 文件零违规、Sheet 183/183 Scaffold、定向登记 406 面、routes 清单通过；Debug 增量构建 0 error / 0 warning。
- 偏差/仍留：新 Sheet 尚未逐一面做 AX 自动化与离屏快照（已编译并通过 Scaffold 巡检，核心/桥/业务流由 E2E 覆盖）；`run-190`、`agent-eval`、What's New 0.9.49 与双架构 Release 闸门/发布等用户说「发」后执行；文档/索引回填与最终构建在收尾提交。


## v0.9.49 发版记录（2026-12-22）

- 用户说「发」。`feat/v0.9.49` 快进合入 `main`；`scripts/release-gates.sh 0.9.49` 回执提交 **`cf586bcf`**（`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；其余闸门 skipped）。
- `scripts/release.sh 0.9.49` 创建并推送 `release/v0.9.49`，冻结提交 **`58f696a9`**（版本 0.9.49 / 构建 690）；脚本内 harness **10583/0**、本地化 **11045** 键、What's New **55** 条最新 0.9.49、Rust fmt/clippy/test 全过。
- 稳定自签 `Desire Local Signing`（`~/.config/desire-signing/env.sh`）双架构 Release 各 0 警告：arm64 **83,854,673 B** `921b8101369eec48e6ac8c3a7b9b5943c94a151c9cc94e971f559e7c3bf07502`；x86_64 **88,160,652 B** `76693f715f85c1360a3afe91bdcde4f19ad37d3f06b3e67a44b2a341fe22b1e4`；`SHASUMS256.txt` 195 B `ee0b1caa6816e7796c6caec9d2b1c211f5b0b3c07c643bb05af3def8786aa932`；`rollout.json` 35 B `9716134d2a3c40e1ebc3ccbd3ea46a79f11b164b14c47d1d2f7bb40dd3ce6b1c`。无 Rosetta 跳过 x86_64 sidecar/CLI 执行握手，架构与签名已校验；上传回验三方 digest 一致、解包版本/架构通过。
- tag `v0.9.49` → `58f696a934320a945778f65cd08f3e80122ed42c`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.49 ；`release/v0.9.49` 合回 main 并推送。清理 `defaults delete me.siwi.Desire.automation`，无残留测试进程/8799；未触碰 `/Applications/Desire.app`。


## v0.9.50 实施沉淀（2026-12-22，feat/v0.9.50，实施阶段）

- 八主题八项实现：B-23 CLI `skill`/`help --json` 与随包指南；A-21 四工具变更预览/脱敏/planHash/120s 单次票据与审批历史 `actionPlanHash`；F-22 snapshot scope/代际 ref/locator/失效；W-22 时区+批量偏移预览/应用/undo；V-22 全局 Look 库；I-21 统一预设包 v2；O-23 XLSX 改名公式安全重写；P-22 多时段/星期提醒。
- 验证：harness **10637/0**；`tests/v0950-e2e.py` **67/67**（8 区，封闭实例桥，I-21 含真实 PNG 水印资产）；回归 `desire-cli` 31/31、`promotion-calendar-reminders` 12/12；本地化 11168 键、格式 1404/0；conventions 2085 零违规、Sheet 185/185、routes inventory ok、targeted 414；Debug arm64 0 error/0 warning。
- 注意：I-21 v2 通用四类仍用 v1 planner 总 300 上限（v2 总上限 380/水印 30）；图片资产路径已用真实 PNG 水印预设 E2E 跑通导出/导入/undo；打磨提交 `d8421fec` 补任务列表 id、恢复审批卡预览过期 UI、validate inputs、O-23 带引号 3D/表/CF/DV 断言；A-21 保留 fullAccess/已配置 allow 的旧语义，仅询问分支接预览/票据；F-22 失败副作用动作也会失效 ref（fail-closed）；What's New/版本号/发布闸门待用户说「发」。
- 规划稿 `ROADMAP-0.9.50-PLAN.md` §14 有完整偏差与回退记录；未推送/未合 main/未发版。

## v0.9.50 发版记录（2026-12-22）

- 用户说「发」。`feat/v0.9.50` 快进合入 `main`；`scripts/release-gates.sh 0.9.50` 回执提交 **`1248facb`**（`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；`190/agentEval/perf/harness` 按闸门口径 skipped，harness 由 release.sh 复跑）。
- `scripts/release.sh 0.9.50` 创建并推送 `release/v0.9.50`，冻结提交 **`80a81418`**（版本 0.9.50 / 构建 691）；脚本内 harness **10637/0**、本地化 **11176** 键、What's New **56** 条最新 0.9.50、Rust fmt/clippy/test 全过。
- 稳定自签 `Desire Local Signing`（`~/.config/desire-signing/env.sh`，未启用已吊销 Apple 证书）双架构 Release 各 0 警告：arm64 **84,251,525 B** `be9141ce4791308bc344dbcaff8d396dab2b5accd575b00fe5ea2ea16f2118f1`；x86_64 **88,610,216 B** `8d37b790e0000a78dd83806463008aeb4694a81e537d629c2777ed49d5af68fb`；`SHASUMS256.txt` 195 B `288e49c2af3fd1c2f0856070b637ec9299e887f7028dbf1fe28b8a9bb226fcac`；`rollout.json` 35 B `f8a512c4576b04219ce0a35f56e7f6ab342df426f883564aef341be1469e5aeb`。无 Rosetta 跳过 x86_64 sidecar/CLI 执行握手，架构与签名已校验；上传回验三方 digest 一致、解包版本/架构通过。
- tag `v0.9.50` → `80a81418bb3ff16e81fd659617d09502d29499cf`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.50 ；`release/v0.9.50` 合回 main 并推送；文档回填写入规划稿 §15 与索引。清理封闭实例与 `defaults delete me.siwi.Desire.automation`，无残留测试进程/8799；未触碰 `/Applications/Desire.app`。


## v0.9.51 实施沉淀（2026-12-24，feat/v0.9.51，实施阶段）

- 八主题八项（P0 F-21）：B-24 Web Apps 配置迁移包（`.desirewebapps` 字段白名单/预览/冲突/应用/undo）；A-22 侧栏会话全文搜索（标题+活消息+归档、snippet 范围、250ms 防抖、点击 `.agentJumpToMessage` 跳转、`GET /conversations/search/hits`）；F-21 任务页账本/接管/交还/收尾（`Conversation.taskPageLedger` Optional、工具 hook、`page-taken-over`、Peek 联动、5 桥端点、TaskPages chip/Sheet、用户页永不关）；W-23 DST 风险报告（`ScheduleDSTCore/Service`、只读桥/Sheet）；V-23 全局 Look 库包（目录包/LUT 校验/冲突/回滚/undo）；I-22 批量水印逐图覆盖（manifest v2 兼容 v1、`override`、失败项补跑、Overrides Sheet）；O-24 XLSX 保护（Reader/Writer/Viewer/editDocument/结构/conditional 门禁、保留 XML）；P-23 运营日历 ICS 导入对照 + 独立只读外部层。
- 验证：harness **10757/0**；`tests/v0951-e2e.py` **87/87**（webapp-pack 12、agent-sidebar-search 6、agent-task-pages 15、schedule-dst-report 9、video-look-library-pack 16、image-watermark-overrides 10、xlsx-sheet-protection 8、promotion-calendar-ics-import 11）；回归 8 面全过（page-snapshot-scope、xlsx-structure、xlsx-sheet-visibility、video-colorlook-library、image-watermark-preset-pack、webapp-organize、archive-search、workflow-schedule-recurrence）；本地化 11356 键（新增 77 + What's New 8 键）、格式 1422/0、Sheet 193/193、约定 2126 零违规、定向表 424 面、routes 1229 documented/1291 dispatch；Debug 增量构建 0 error/0 warning（最终改动后）。
- 偏差：A-22 侧栏仅 Return/Esc 键盘操作、文档快照主线程构建；F-21 finish 跳过窗口最后一张标签（`last-tab-in-window`），不自动收尾；V-23 E2E 未覆盖 LUT 资产（harness 覆盖）；O-24 workbook lockStructure 保守拦截所有结构操作；P-23 RRULE 不展开。发版前用户反馈 **Web App 全屏误收起浏览器导航栏**，根因 `ContentView.isSiteFullscreenWindow` 用 `window !== hosting` 把所有非宿主窗口全屏当站点整屏；已修 `e88e9e08`（只认 `WebCoreFullScreenWindow`）。

## v0.9.51 发版记录（2026-12-24）

- 用户说「发」；中途反馈 Web App 全屏 bug，修复 `e88e9e08` 后继续发版。`feat/v0.9.51` 快进合入 `main`；`scripts/release-gates.sh 0.9.51` 回执提交 **`ba202eb5`**（`releaseBuild=passed` 增量 Release 构建通过、警告 6 条非阻塞；`smoke=passed` 48/48；其余闸门 skipped）。
- `scripts/release.sh 0.9.51` 创建并推送 `release/v0.9.51`，冻结提交 **`2222a668`**（版本 0.9.51 / 构建 692）；脚本内 harness **10757/0**、本地化 **11356** 键、What's New **57** 条最新 0.9.51、Rust fmt/clippy/test 全过。
- 稳定自签 `Desire Local Signing`（`~/.config/desire-signing/env.sh`）双架构 Release 成功（各 6 条非阻塞警告）：arm64 **85,870,746 B** `a7dfc29bd8f0144dcefea33b16aad2ecd02c46f4d218062f622953495308c9c8`；x86_64 **90,334,656 B** `7b92e1894753d5afed7bafe5d22c67dda406aa63bbc0d509f4af1486c994e432`；`SHASUMS256.txt` 195 B `d37dead973b80ec50dae1bb06bd5853c3ff05158ca7e9d50633ca60f391263da`；`rollout.json` 35 B `d2b3da2b2898f1bb65ffe787d5e961941cd60fe665c08fc78a073529be2dc0da`。无 Rosetta 跳过 x86_64 sidecar/CLI 执行握手，架构与签名已校验；上传回验三方 digest 一致、解包版本/架构通过。
- tag `v0.9.51` → `2222a668f701aa0d94f777197f126a872d480a5b`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.51 ；`release/v0.9.51` 合回 `main` 并推送；文档回填规划稿 §14/§15 与索引。未触碰 `/Applications/Desire.app`。


## v0.9.52 实施沉淀（2026-12-24，feat/v0.9.52，实施阶段）

- 八主题八项（P0 A-23）：B-25 阅读列表迁移/导入导出与安全清空（`desire-readinglist/1`、预览/冲突 Skip-Replace/undo、Safari 阅读列表归入阅读列表）；A-23 技能开关与停用门禁（`desire.skills.disabled`、`enabledSkills` 消费面、`useSkill` 禁用错误、技能页开关/筛选、`/diag/skills-section`）；F-23 DPP Studio 草稿库（Drafts Sheet/草稿对比/清理损坏/不改适配器）；W-24 定时任务原地编辑（`TaskEditCore`+`AgentScheduler.update`、改名引用重写、同 kind 保留 webhook 密钥、配置历史一次捕获）；V-24 VideoPro 草稿按会话隔离（`untitled-<sessionID>`、旧 `untitled` 一次性迁移、Drafts 清单/Open 不写工程文件/cleanup）；I-23 批量修图逐图覆盖与取消后继续（manifest v2、`invalid-override` 零输出、`resume` 只跑 cancelled/pending、Overrides Sheet、Batch Edit Sheet）；O-25 XLSX 删除工作表引用安全改写 `#REF!`（`delete-preview`/`rewriteReferences`、图表 fail-closed、保护表拒绝、备份）；P-24 运营账号健康检查持久化（`Promotion/account-health.json`、白名单/合并/≤200/损坏回退、Check All/Cancel/Stale、桥 health 三端点）。
- 验证：harness **10821/0**；`tests/v0952-e2e.py` **138/138**（reading-list-migration 26、skill-toggle 15、dpp-studio-draft-library 13、task-edit 18、video-draft-isolation 13、image-batch-overrides 19、xlsx-sheet-delete-rewrite 17、promotion-account-health 17）；本地化 11467 键、格式 1435/0；conventions 2140 零违规、Sheet 198/198、routes ok、targeted 432、capture-actions/video-pro-actions PASS；Debug arm64 BUILD SUCCEEDED 0 error。
- 踩坑：`Result<_, String>` 不合法（本轮 DPP/ImageBatch 四处用 `ServiceError`/`EditGateError` 收口）；`Result.get()` 与标准库冲突（ReadingListPortableService 去掉自定义 extension 改 `case .success` 匹配）；`ShapeStyle.accentColor` 不存在（用 `appAccent`）；`SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY` 下 `.html` 需显式 `import UniformTypeIdentifiers`；`O-25` 删除改写必须用**删除后的 workbookXML** 为底（否则把删表结果盖回去）；`XLSXSheetStructureService.previewDelete` 枚举 `xl/` 解符号链接否则路径前缀多一层（`resolveResolvingSymlinksInPath`）；`B-25` checksum 的 canonicalData 必须与 pack 同 `dateEncodingStrategy = .iso8601` 且 savedDate 归整到秒（否则带亚秒日期 decode 校验失败）；`F-23` 草稿对比载荷不含 `notes` 原文（只标 changed）；`VideoDraftLibrary.refresh` 默认参数不能调用 main-actor 静态方法（改 `nil` 哨兵在函数体内解析）；`AgentSkillCard` 参数顺序必须与属性声明顺序一致。
- 规划稿 `ROADMAP-0.9.52-PLAN.md` §14 有完整偏差与验证记录；未推送/未合 main/未发版。

## v0.9.52 发版记录（2026-12-24）

- 用户说「发」。`feat/v0.9.52` 快进合入 `main`（`87a6d870` 规划 → `8cd12239` 实现+测试 → `d926f14c` 文档 → `e7059c30` What's New/本地化）；`scripts/release-gates.sh 0.9.52` 回执提交 **`c246d118`**（`releaseBuild=passed` 增量 Release 构建通过、警告 10 条非阻塞；`smoke=passed` 48/48；`190/agentEval/perf/harness` skipped）。
- `scripts/release.sh 0.9.52` 创建并推送 `release/v0.9.52`，冻结提交 **`3ee9f2527a141eae84bc7a7733a39477c42de3e9`**（版本 0.9.52 / 构建 693）；脚本内 harness **10821/0**、本地化 **11475** 键、What's New **58** 条最新 0.9.52、Rust fmt/clippy/test 全过。
- 稳定自签 `Desire Local Signing`（`~/.config/desire-signing/env.sh`）双架构 Release 成功（各 10 条非阻塞警告）：arm64 **86,425,585 B** `fff30015064cba96e170e4eccd5f59eda41e4df49876ac07511523dc2bb10222`；x86_64 **90,923,922 B** `b6faeaeb8f0e3dd90cbb0e7ffbcf26a0181e9cd85fcabfef1ce537ed0c6501f7`；`SHASUMS256.txt` 195 B `3b4eec1dd32b5d2c96ae33637faceac2539a8d3bc1f9c211516222da0aa6b139`；`rollout.json` 35 B `f60fbd4f7617ad8844f82a538ebacde4f180e143c235afcb44838eabce0e7acd`。无 Rosetta 跳过 x86_64 sidecar/CLI 执行握手，架构与签名已校验；上传回验三方 digest 一致、解包版本/架构通过。
- tag `v0.9.52` → `3ee9f2527a141eae84bc7a7733a39477c42de3e9`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.52 ；`release/v0.9.52` 已合回 `main` 并推送；文档回填规划稿 §14/§15 与索引。未触碰 `/Applications/Desire.app`。


## v0.9.53 实施沉淀（2026-12-25，feat/v0.9.53，实施阶段）

- 八主题八项（P0 A-24）：B-26 书签可移植导出/导入保真与合并标签保留（`BookmarkPortableCore/Service/ImportSheet`，`desire-bookmarks/1` + CSV 5 列 + HTML TAGS/ADD_DATE，preview new/duplicate/conflict/invalid + merge 并集 tags 保 id/folder + undo，修 `mergeImportedTree`/`mergeImported` 丢 tags，`BookmarkHTMLParser.flatEntries`/`ADD_DATE`，桥 4 端点）；A-24 记忆 JSON 备份导出/导入统一（`MemoryPortableCore` `desire-memory/1` 兼容旧对象/数组；`MemoryImportPreviewService.preview(json:)` 与 path 自动判型、`previewFormat`；`importFacts` 双形态；AgentMemoryView Export 菜单 JSON Backup；Sheet `.json`/粘贴 JSON/格式 chip/画像只读；桥 preview `json`/`sourceFormat`/`schema` + `GET /memory/export?format=json&inline=1`）；F-24 DPP 适配器本地 Ed25519 签名导出包（`AppSecrets.dppSigningKey` Optional + vault ensure/rotate/publicInfo + 本机自动信任 This Mac；`DPPAdapterStore.exportSignedPackage`；DPPSettingsSection 导出菜单 Signed/Unsigned；Trust Sheet My Signing Key 卡片；桥 `GET/POST /dpp/signing-key`、export `signed:true`）；W-25 定时任务 JSON 往返 `desire-tasks/2`（全字段 + trigger 仅 deeplink 其余 redacted + contextPacks 按名 + v1 兼容；`AgentScheduler.importPortable` 批量/DAG/restoreTasks/reload；`AutomationPackService.apply` 恢复 deeplink trigger + reload；`AgentTasksView` 提示 warnings；桥 import details/warnings）；V-25 VideoPro 导出队列持久化（`desire-video-export-queue/1`、`applyLoad` queued/running→interrupted 不自动跑、requeue/clearFinished/cancel 保留 payload、payload ≤1.5MB omitted、≤20 trim、`.bak` + 损坏回退；`VideoExportQueueSheet`、exportRow Queue 入口、Jobs videopro 详情/取消路由；桥 exportqueue requeue/clear-finished/list loadWarning，exportqueue 不要求开编辑器）；I-24 ImagePro 批量修图预设 + v2 `batch` 段（`ImageBatchEditPresetCore/Store`、Batch Edit Sheet 预设菜单、v2 Optional `batch` + Counts.batch + maxBatch 50/maxTotal 430 旧包 hash 不变、Service export/preview/apply/undo/verify 纳入、桥 3 端点）；O-26 XLSX 打印区域/页面设置解析与打印保真（`XLSXPrintSetupCore` Print_Area/Print_Titles/pageMargins/pageSetup/printOptions、`makeTable`/`printHTML`、Viewer 打印按设置、桥 `GET /documents/xlsx/print-setup`）；P-25 运营指标导入旧→新 diff 预览/计划确认/一步 undo（`PromotionMetricsImportPlanCore` classify/before-after/validate/undoEligibility/apply/undo；`PromotionMetricsImportService` preview/apply/applyLegacy/undo 落盘 `promotion.metricsImportUndo`；Sheet 旧→新列/Action/Undo；桥 preview/apply/undo/undo-status + 旧 `/promotion/metrics/import` 字段兼容扩展）。
- 验证：harness **10896/0**（新增 `testV0953Core`，八 Core 全覆盖）；`tests/v0953-e2e.py` **135/135**（bookmark-portable 20、memory-json-backup 20、dpp-signed-export 15、task-portable 19、video-export-queue 16（自重启封闭实例）、image-batch-presets 14、xlsx-print-setup 11、promotion-metrics-diff-undo 20）；本地化 11600 键、格式 1453/0；conventions 2153 零违规、Sheet 200/200、routes ok、targeted 440、capture-actions/video-pro-actions PASS；Debug arm64 BUILD SUCCEEDED 0 error。
- 踩坑：`DiskStore.saveWithBackup(Data)` 会把 Data 经 JSONEncoder 编成 base64 字符串（不是原始字节），新持久化文件改走新增 `DiskStore.saveRawDataWithBackup`/`loadRawData`/`loadRawDataBackup`（V-25 队列、P-25 undo）；本地化新键 `Before → After`/`(untitled)` 与既有 `Before/After`/`Untitled` 撞符号名（GenerateStringSymbols 报错），改为复用既有键、删除重复键；`TaskTrigger`/`TaskPortableCore.RecurrenceRow` 构造参数顺序（hour/minute 在 weekday/day 前；requireTimestamp 在 excludeKeywords 前）；`String(localized: "Delete \"%@\"…", name)` 缺 `String(format:)`；B-26 带 schema 的 JSON 校验失败必须原样报错（不可回退当 legacy 对象）；I-24 同名 upsert 保留既有大小写/id/createdAt 且 v2 `batchNext` 的 `rename` 动作等价 add；P-25 `apply` 校验失败不消耗计划；V-25 `exportqueue` 桥动作在无编辑器会话时也要可用（重启后 list/requeue）；`AutomationPackCore.TaskEntry.recurrence` 是 `AgentScheduler.ScheduledTask.Recurrence` 而 `TaskPortableCore` 是独立拷贝，两者字段名不同（v1 `everyMinutes`/`weekly` 三元数组 vs v2 `recurrence{kind,...}`）。
- 偏差/边界：新 Sheet 的 AX 自动化与离屏快照未逐一面做（Sheet 已用 Scaffold 并编译，核心/桥/业务由 E2E 覆盖）；`image-batch-presets` 用桥 + preset 包往返覆盖，未做真实图片批量导出 UI 流程；`xlsx-print-setup` 只读桥覆盖，打印 HTML 由 harness 断言；W-25 未做「同名任务改名覆盖」选项（按规划 skip）；V-25 requeue 目标已存在按 `output-conflict` 失败未做覆盖（按规划）；`image-batch-presets` 旧版读含 batch 包返回既有 `invalid-pack`（已在 BRIDGE 写明「含批量预设的包需 v0.9.53+」）。
- 规划稿 `ROADMAP-0.9.53-PLAN.md` §14 有完整验证矩阵与偏差记录；未推送/未合 main/未发版。

## v0.9.53 发版记录（2026-12-25）

- 用户说「发」。`feat/v0.9.53` 快进合入 `main`（`1afec3f0` 规划 → `46c6ff15` 实现+测试 → `75efe0c9` 文档回填 → `3f62fd82` What's New 0.9.53 与本地化）；`scripts/release-gates.sh 0.9.53` 回执提交 **`11056de5`**（`releaseBuild=passed` 增量 Release 构建通过、警告 11 条非阻塞；`smoke=passed` 48/48；`harness/190/agentEval/perf` skipped）。首次闸门在启动后中止（发现缺 What's New 0.9.53 条目，避免回执失效），补完并提交后重跑通过。
- `scripts/release.sh 0.9.53` 创建并推送 `release/v0.9.53`，冻结提交 **`5bb2e2597cbff514c0e3630e347020654dd89a25`**（版本 0.9.53 / 构建 694）；脚本内 harness **10896/0**、本地化 **11608** 键、What's New **59** 条最新 0.9.53、Rust fmt/clippy/test 全过；website zh/en `softwareVersion`、`llms.txt`、`sitemap.xml` 版本同步断言通过。
- 稳定自签 `Desire Local Signing`（`~/.config/desire-signing/env.sh`）双架构 Release 成功（各 11 条非阻塞警告）：arm64 **86,949,569 B** `03b818f2791deec205b1602a26c567c8bb64cf297d5ddf1d3aec6459723ac4b7`；x86_64 **91,482,593 B** `e442ea2b85ec8250fb940c4385e11ffab27eb604f90448f95e5a68fe1bea7e38`；`SHASUMS256.txt` 195 B `cf1fd1a275d67f7d2eb56cd1e07fc2d77193584907559bc8085448ad9bfefa99`；`rollout.json` 35 B `4f2cd75827d4c409ffe1e7ea54bff39bce2a1ed09f3170e89f1fb368298017d1`。无 Rosetta 跳过 x86_64 sidecar/CLI 执行握手，架构与签名已校验；上传回验 arm64/x86_64/SHASUMS 三方 digest 一致、解包版本 0.9.53 / 架构正确。
- tag `v0.9.53` → `5bb2e2597cbff514c0e3630e347020654dd89a25`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.53 ；`release/v0.9.53` 已合回 `main` 并推送；文档回填规划稿 §14/§15 与索引。未触碰 `/Applications/Desire.app`。
