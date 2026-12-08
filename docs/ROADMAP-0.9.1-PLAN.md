# v0.9.1 规划稿（2026-12-08）—— 观察与账本：找得到原话 · 看得见变化 · 算得清成本

> **状态（2026-12-08）**：**已发版**（`ea961603` / 构建 642 / tag `v0.9.1`；云端 run [47978392953](https://github.com/browser-rs/Desire/actions/runs/47978392953) 四作业全绿）。基线 `6899a9dc`。
> 本稿 **9 项**：① 1 项、② 2 项、③ 1 项、④ 1 项，贯穿 2 项 + 审计修复 1 项 +
> 外部闸门 1 项。已交付 7 项 + 审计批：件 5 页面监视历史（E2E 15/15）、件 4 DPP
> 事件诊断（DPP E2E 22/22）、件 1 跨标签查找片段（E2E 10/10；规划后复核发现
> 跨标签**查找**早已存在，改为补片段）、件 2 定时任务用量/日预算（E2E 15/15）、
> 件 3 缩略图缓存、件 7 解包超时 + ARCHITECTURE 校正、件 9 审计 P0/P1 修复合批。
> 最终闸门：harness **5248/0**、Debug 构建**零警告**、190 全量 **191/191**
>（墙钟 **12:10**）、本地化 **6051 键**三语齐全、What's New `--require 0.9.1` 通过。
> **件 6 墙钟瘦身顺延**：本批未改套件等待语义（基线 12:10 已记录；达到 ≤10 分钟
> 需要独立双跑窗口，不能混在功能批收口里）；件 8 passkey 仍等 Apple 账号续费。
> 0.8.97–0.9.0 连续四版在铺能力面（网络栈 → MCP → DPP 委托）；这一版不铺新面，
> 把**已经跑起来的东西变得可查、可算、可找**：跨标签查找片段、定时任务用量账本、
> 页面监视变更历史、DPP 事件诊断；另清两笔旧账（文档/解包超时）。
>
> 版本号规则（`docs/ROADMAP.md:2601`）：0.9 段刚开始，下一版 = 0.9.1。
>
> **核实先于规划**（2026-12-08 逐条 grep 复核，教训同 0.9.0：MISSING 断言必须
> 全仓、按类型名查）——本轮剔除了四个看似待办、实际已交付的候选：
> ① 挂起标签二级释放（`TabManager.swift:634-665`：`deepSuspendIfNeeded` 已做
> 快照 LRU + webview 骨架重建，`deepRebuildCap = 6`）；
> ② 标签组颜色死控件（`TabGroupPanel.swift:10-12,155-170` 已接线，
> `ContentView+TabBar.swift:206` 的 `onSetGroupColor` 也在）；
> ③ `BlockedElementRule` 匹配过宽（`BlockedElementRule.swift:28-36` 已是后缀点分
> 语义，注释写明旧 `contains` 已修）；
> ④ 数值走势图（`PageWatchSettingsSection.swift:300-330` 已有 `Sparkline`）。
> 仍然真实缺失的才进本稿。**不做**：MCP server 工具面补齐（75 个硬编码工具，
> 缺 DPP/断点/网络等新工具——是一次独立迁移，单列）、DPP 适配器跨设备同步
> （要动服务端域白名单）、`UpdateChecker.seenTag`（需产品拍板）、iOS 新能力
> （Apple 账号未续费）、passkey 实现（外部闸门）。

## 一、浏览器基础能力

### 1. 跨标签查找结果带片段（P2）

**现状依据**：⌘F 的"其他标签"popover 已存在（`CrossTabFindStore` +
`FindBar.otherTabsPopover`，v0.7.14 查找增强）——原稿把它误判成缺失，规划后复核
纠正：跨标签**查找**已在，缺的是**可辨认性**。popover 每行只有标签名 + 命中计数
（`FindBar.swift:146-160`），用户仍要逐个标签点开才知道"是不是这句话"；集中搜索
（⌘⇧F）只搜标题/URL，不补这个场景。

**增量**

- `CrossTabFindStore.scanJS`：在同一次 TreeWalker 扫描里同时返回 `{count,
  snippet}`（首个命中前后各 40–60 字符，空白压成单空格；WKWebView 返回的 JSON
  字符串/字典两种形态都解析）。
- popover 行在标签名下加一行片段（`lineLimit(1)`），点击行为不变（仍跳到该标签
  并执行查找）。
- 桥：`POST /find/other-tabs {"q","exclude?"}` 返回每个标签的计数与片段（面板
  与 E2E 共用同一扫描；跨窗口沿用 `liveManagers()` 既有范围）。
- 计数 JS（`countJS`）保留给 `openAndFind`，不改查找语义。

**验收**：本地 fixture 两标签（A 命中 1 次、B 命中 2 次）→ 端点返回两条、计数
正确、片段含关键词与上下文、长度受控；按标签排除后只剩一条；
`tests/cross-tab-find-e2e.py` **10/10**；既有 FindBar 点击跳转不变；`190` 不回归。

**风险与回退**：片段提取只在选中标签之外发生，扫描失败/超时按"无命中"跳过（不
阻塞 popover）；正则转义沿用 `countJS` 的同一实现；片段不落盘。

## 二、Agent 基础能力

### 2. 定时任务用量账本与日预算（P1）

**现状依据**：定时任务（`AgentScheduler.swift:19-65`）只有 `lastResult`；
运行记录 `RunRecord`（`:519-539`）有状态/错误/输出，但**没有 token 与模型**；
`AgentTasksView` 的任务行只显示 `lastResult`（`:792`）。结果是无人值守任务
（每日简报、死链巡检、模板作业）跑了多少、花了多少、当月累计多少，全不可见；
`AgentScheduler` 全文件 grep `budget` 零命中——任务也没有任何消费上限，
模型侧失控（反复重试/长回合）只能靠人发现。

**增量**

- `TurnOutcome`（`AgentSessionStore.swift:407-414`）加可选 `promptTokens`、
  `completionTokens`、`model`；在回合收尾（`:2651`）用本回合增量填充（现有
  `usagePromptTokens/usageCompletionTokens` 累计值取前后差）。
- `RunRecord` 加可选 `promptTokens`/`completionTokens`/`model`（Optional = 旧
  run 文件解码安全，`agent-task-runs` 里已有同类先例 `catchUp`/`scheduledFor`）；
  `finishRun` 落账。
- `ScheduledTask` 加可选 `dailyTokenBudget`（0/nil = 不限）。投递前按"今天该任务
  所有 run 的 prompt+completion"求和（纯逻辑 `TaskSpend`，Foundation-only），
  达到预算则**不投递**、记一条 `skipped (daily budget)` run、`lastResult` 说明，
  并只发一次 routine 通知（`lastBudgetNoticeDay` 可选字段记住当天已提示，
  次日自然恢复）。`TaskRunAudit` 把 `skipped` 单列（不算 failed/missed，
  否则成功率与失败通知会被预算跳过污染）。
- 任务行显示：今日 tokens / 近 30 天 tokens / 估算费用（复用 `modelPrices`
  精确匹配、无单价不显示 `$0` 的既定口径）；桥 `GET /agent/tasks` 增
  `usage`/`dailyTokenBudget` 字段，`POST /agent/tasks/create` 接受
  `dailyTokenBudget`。
- 不做"单回合硬停"：那要改 `runTurn` 的步骤边界与预算交互，留给后续；本项
  只保证"跨运行累计有上限、花销看得见"。

**验收**：假端点固定 usage → `/agent/tasks/fire` 一次 → run 记录带
prompt/completion/model 与费用；把 `dailyTokenBudget` 设为低于已用量 → 再
`fire` 不再产生模型请求、run 状态为 `skipped (daily budget)`、通知只发一次；
旧 run JSON（无新键）可解码；harness 覆盖 `TaskSpend` 求和/跨日切分/上限；
`190` 与 agent-eval 不回归。

**风险与回退**：用量口径与 `AgentUsage` 不一致——只复用消息上的
`promptTokens/completionTokens`；预算误杀正常任务——默认 nil 不限，只有显式
配置才生效；通知风暴——每任务每天只提示一次（沿用既有通知分级）。

### 3. 消息附件缩略图缓存（P2 · 性能）

**现状依据**：用户消息里的图片在 `UserBubble.attachmentPreview` 里
**每次 body 求值都 base64 解码 + `NSImage(data:)` 一次**
（`AgentMessageBubble.swift:216,277-279`）；流式回复每 80ms
（`AgentSessionStore.swift:3063,3089`）刷新消息数组，长会话里贴过图的用户
消息会被反复重解码。审计 P2 的"每 80ms 重解码"项仍然成立。

**增量**

- 共享 `NSCache<NSString, NSImage>`（按 data URI 的 SHA-256 作键，成本上限
  约 64MB / 100 张），命中直接复用；解码放到后台任务，首帧占位，完成后回填。
- 解码命中/未命中计数进统一日志（`category == "ui"`，debug 级），供本机
  验证；不新增持久化、不改消息落盘格式。

**验收**：贴 5 张图 + 触发一段长流式回复 → 日志里每个 URI 只出现一次
`thumbnail decode`，后续都是 `hit`；滚动/流式无可感卡顿；构建零警告；
既有会话（无图/旧图）显示不变。

**风险与回退**：缓存键碰撞——用 SHA-256 不用 `hashValue`；内存增长——`NSCache`
自动驱逐 + 成本上限；后台解码晚于视图销毁——弱引用回填。

## 三、浏览器 + Agent 融合能力

### 4. DPP 事件诊断与演练（P1）

**现状依据**：v0.9.0 让页面事件支持对象形态（text-change / 每事件去抖 /
数值跨线），但**为什么没触发**不可见：
`PageEventHub.handleEvent`（`PageEventHub.swift:80-130`）在 mode=off、防抖窗口、
限频三处直接 `return`，只写统一日志；`firedEvents` 环形缓冲只有 30 条
（`:35-47`）且只记已派发事件；DevTools DPP 面板的 "Fired events" 也只读它
（`DevToolsDPPPanel.swift:275-300`）；桥没有事件查询/演练端点。站点作者
（含本站 DPP 演示场）只能靠猜或翻日志。

**增量**

- `PageEventHub` 增加**决策记录**环形缓冲（最近 200 条）：`{at, host, name,
  outcome, detail, nextAllowedIn?}`，outcome 覆盖
  `fired / suppressedOff / debounced / rateLimited / noDeliveryTarget`；三处
  early-return 与派发点都落一条（含去抖剩余秒数）。
- 桥：`GET /dpp/events/recent?host=` 返回决策记录；
  `POST /dpp/events/simulate {"host","name","detail?"}` 走与页面事件**完全相同**
  的入口（模式、去抖、限频、审批全照旧），用于演练 draft/auto；mode=off 时
  只记录不派发，绝不绕过审批。
- DevTools DPP 面板：事件区改为"声明 + 决策流"两段，决策行带 outcome 徽标与
  抑制原因；加一个 Simulate 按钮（预填当前标签 host 与声明事件名），点一次
  即走上面端点。
- 纯逻辑（环形缓冲裁剪、outcome 文案、去抖剩余秒数）抽 Foundation-only 小
  类型进 harness。

**验收**：`tests/dpp-e2e/event_e2e.py` 扩展——mode=off 触发 → `/dpp/events/recent`
出现 `suppressedOff` 且无回合；切 draft → 出现 `fired` 且回合启动；防抖窗口内
第二次触发 → `debounced`；超过窗口限频 → `rateLimited`；`simulate` 在 draft 下
能启动回合、在 off 下不启动；既有 monitor 场景 17/17 与 190 不回归。

**风险与回退**：决策缓冲带来内存/日志噪声——固定 200 条、只在内存、不落盘；
`simulate` 被当成后门绕过审批——它走同一 `handleEvent`，审批与模式不变；
环形缓冲写入频率高——只在事件到达时写，不进 80ms 热路径。

## 四、浏览器替人干活的能力

### 5. 页面监视变更历史（P1）

**现状依据**：`PageWatch` 只存**最近一次** `previousText`、变化次数与时间
（`PageWatch.swift:15-30`）；变化时 diff 只是一句字符数变化
`"chars N → M"`（`PageWatchStore.swift:199-215`，`previousText` 随即被覆盖）；
监视中心每行只显示 lastAlert/lastAnalysis（`PageWatchCenterSheet.swift:60-110`）。
用户看到"变了 3 次"却不知道**改了什么**，也无法回看上一处改动；数值历史
（`valueHistory`，封顶 60）有走势图，但文字变更没有对应物。

**增量**

- `PageWatch` 加可选 `history: [ChangeRecord]`（Optional = 旧文件解码安全）：
  `{at, addedChars, removedChars, excerpt, value?}`，每 watch 保留最近 12 条、
  每条 excerpt 封顶 4KB（首处差异前后各若干行，长行截断），整体不撑大落盘。
- 新增 Foundation-only `PageWatchDiff`：对基线/新文本做逐行比较，产出
  added/removed 行摘要与首处差异摘录；沿用 `PageWatchNoise.normalize` 的噪声
  过滤（时间戳/计数不参与），保证不会把噪声记成历史。
- 变更时追加记录（与 `changeCount`/通知/桥事件同一处），数值盯梢同时把
  本次 `value` 写进记录。
- 监视中心行可展开"Changes"：时间 + `+N/−M` + 摘录；提供 "Ask Agent" 按钮把
  该条 diff 送进当前 Agent 会话（复用既有发送路径，不新增模型调用点）。
- 桥：`GET /watches/history?name=` 返回记录；`GET /watches` 保持轻量不塞历史。

**验收**：fixture 页三次内容（A→B→C，中间一次只有时间戳变化）→ 基线不记、
B 记 1 条、纯时间戳变化**不记**、C 记第 2 条；excerpt 含实际增删行；超过 12
条裁旧；旧 `page-watches` JSON 可解码；`Ask Agent` 能把 diff 送进会话；
harness 覆盖 `PageWatchDiff` 与裁剪；`190` 不回归。

**风险与回退**：历史膨胀——12 条 × 4KB 上限 + 只在变化时写；diff 误报——沿用
噪声归一，先只做"行级增删"不做字符级；Ask Agent 产生额外回合——按钮显式
触发、不进自动路径。

## 五、贯穿（可靠性 / 工程 / 可发现性）

### 6. 发版日墙钟瘦身（承接 0.9.0 件 11，P2 · **本批顺延**）

> **本批未做（2026-12-08）**：实测基线 `190` 全量 **191/191 · 12 分 10 秒**
>（`real 730.34`）。达到 ≤10 分钟需要改动 98 处等待语义并做至少两轮全量对照，
> 不能与功能批共用一次收口窗口；保持 0.9.0 的"独立验证窗口"结论顺延，基线已
> 记录，下一批专做。

**现状依据**：`RELEASE-RETRO.md:73` 明列"套件瘦身/降低固定 sleep（当前 ~15
分钟是发版日最大单项）"未做；`execution-e2e.py` 有 98 处 `time.sleep`、
`agent-eval.py` 有 74 处，其中大量是固定 1–3 秒等落盘/等回合。0.9.0 因
"改等待语义需要独立验证窗口"顺延，本版仍未取得该窗口。

**增量**

- 只改**等待实现**：桥就绪、回合结束、文件落盘、事件到达改为条件轮询
  （带超时上限），不动任何断言与用例数量。
- 先盘点 top 20 长等待点，按块改；每次改一处，该块定向跑两次再收。
- 目标：`190` 全量 ≤10 分钟、`agent-eval` ≤30 分钟（0.9.0 基线：190 ~15 分钟）。

**验收**：`190` 两次均 191/191、agent-eval 两次均 186/186；墙钟达标；无新增
flake；改动点逐条登记在 `tests/targeted.json` 的 `full`/对应 area。

**风险与回退**：等得不够造成假阴性——每个改点双跑，出现抖动即回退该处；条件
永远不满足导致超时——统一上限并保留原失败信息。

### 7. 文档与脚本收尾（P2）

**现状依据**（逐条已验证）：

- `docs/ARCHITECTURE.md:14` 还写着"**135 个 Swift 文件 / ~21,868 行**"、
  `:18` 还写着"App Sandbox（network.client/server）"——实际是 **1163 个
  Swift 文件 / 280,732 行**（2026-12-08 统计），Sandbox 早已有意关闭
  （AGENTS.md「App Sandbox 有意关闭」）。这份文档现在会主动误导新读者。
- `MSExInstaller.swift:27-35` 用 `ditto` 解包后 **`waitUntilExit()` 无超时**；
  损坏/畸形压缩包或 ditto 卡住时，安装流程会无限挂起（0.9.0 审计 R4-15 仍在）。
- 0.9.0 件 10 余项复核结论：TabGroupPanel 颜色 / BlockedElementRule 已修，
  容器 dataStore 残留是有注释的设计（`ContainerStore.swift:46-50`），
  DevTools 死文件结论已过期——不再重复动；只保留"死代码复扫"一项，按**类型名**
  grep（0.9.0 的教训：按文件名判死会误删 `PerformancePanel`）。

**增量**

- 重写 `ARCHITECTURE.md` 的"现状"部分：当前规模、Sandbox=OFF、四层结构、
  主要模块清单、构建/测试入口；目标架构与演进路线保留但标注日期，避免再漂移。
- 抽一个 Foundation-only `ProcessTimeout`（`run(executable:arguments:timeout:)`
  → 超时 terminate/kill + 收集 stderr），`MSExInstaller` 解包用它（默认 30s），
  超时抛可读 `MSExError`；harness 用 `/bin/sleep` 测超时路径。
- 死代码复扫：先 grep 类型名 + 全仓引用，逐个确认后删；每删一批跑一次干净
  构建；不确定的留档不删。
- 复核 R4 尾巴里仍成立的项（如 `ci.yml` 选包确定性）只记录结论，不为了"清账"
  制造改动。

**验收**：`ARCHITECTURE.md` 数字与 `find/wc` 实测一致、Sandbox 描述正确；
`MSExInstaller` 超时单测通过（`/bin/sleep 5` + 0.2s 超时 → 受控报错）；
删除项零引用、构建零警告；`tests/run.sh` 全绿。

**风险与回退**：删代码误伤 Preview/运行时——先 grep 类型名再删、每批构建；
文档重写范围失控——只动"现状"与过时数字，不重写历史章节。

### 8. Passkey：外部闸门记录（P1 · 无实现）

**现状依据**：`PASSKEYS.md:3` 仍为"暂不支持（代码已移除，等待 Apple 授权后
按本文档重建）"；用户 2026-12-07 明示开发者账号**暂时未续费**。本版不写任何
passkey 代码，避免"合了也发不出"的半成品。

**增量**：无。保持 `PASSKEYS-APPLE-REQUEST.md` 与 `PASSKEYS.md` 的申请/重建
配方为最新；账号续费后单独开版实现。

**验收**：`git diff` 无 passkey 相关代码改动；文档链接仍可达。

### 9. 审计 P0/P1 修复批（P1 · 2026-12-08 追加）

> 规划后四路只读审计（浏览器/Agent/融合/自动化）回报了一批**已复核的真缺陷**。
> 只把**一处修复即可闭环、且用户会立刻撞到**的六项放进本版；作业队列/Remote/
> 同步等需要单独验证窗口的缺陷列进"后续审计候选"，不混进来。

**现状依据与增量**

1. **历史"清除今天/昨天/本周/本月"删反了方向**（P0）：面板把区间起点算好后调
   `store.removeAll(before: threshold)`（`HistoryPanel.swift:588-605`），语义是
   "删掉早于今天/昨天的全部"——与菜单标签相反；桥的 `/history/clear` 用的是
   `removeAll(after: since)`（`AutomationServer.swift:3990-3994`，方向正确）。
   修：面板改用 `after` 语义；"昨天"用 `[昨天零点, 今天零点)` 的显式区间
   （`HistoryStore` 加 `removeAll(from:to:)`）。
2. **历史去重向导操作的是另一个 store**（P1）：`HistoryDedupeSheet` 自己
   `HistoryStore()`（`HistoryPanel.swift:619-632`），默认档案下列表不刷新、非默认
   档案下改错桶。修：sheet 接收面板的 store（`@ObservedObject` 注入），完成后用
   `completedKeys` 从待处理组里移除。
3. **Safari 书签导入丢叶子**（P1）：`BookmarkImportService.parseSafariChildren`
   要求每个叶子有顶层 `Title`（`:132-146`），真实 Safari 的标题在
   `URIDictionary.title`，于是只剩空文件夹。修：删除这套旧解析，改用已在用的
   `SafariBookmarksParser.parse(plist:)`（`SafariBookmarksParser.swift:47-58`
   已正确处理 `URIDictionary`），导入后叶子齐全。
4. **技能编辑器保存时丢元数据**（P1）：编辑已有技能时先 `stripFrontmatter`
   （`AgentSkillsView.swift:707-708`），保存走 `SkillAuthoring.markdown`
   （`:734-746`）只重写 `name/description`——原文件的 `vars:`/`tools:`/
   `triggers:` 被静默删除，参数化技能随即失效。修：`SkillAuthoring.markdown`
   接受并保留原文其余 frontmatter 行；编辑器编辑态把原 frontmatter 的额外行
   传入保存；harness 覆盖 `vars/tools` 行保留。
5. **记忆导入按钮在空库时被禁用**（P1）：`AgentMemoryView.swift:183-192` 用
   `facts.isEmpty && summaries.isEmpty` 同时禁了"导入"和"清空"——而"空库导入
   备份"正是最需要它的场景。修：导入只看"是否有可导入文件/始终可点"，清空保留
   原条件。
6. **错过的定时任务不进收件箱**（P1）：无活会话时 run 记 `status:"missed"`
   （`AgentScheduler.swift:895-907`），而 Inbox 只收 `failed`
   （`AgentInboxCollector.swift:22-27`）——任务静默消失。修：Inbox 的 run 过滤
   同时收 `missed`（错误文案已有），不新增通知路径避免重复打扰。

**验收**：每项至少一条可重复的定向检查——
① 桥造三条不同日期的历史 → 面板"清除今天"后只剩今天以前的（用桥断言条目数；
   若面板入口难驱动，抽 `HistoryClearRange` 纯逻辑进 harness 并把面板接到它）；
② 新建第二档案造重复项 → 去重后当前列表立即变化且另一档案不变；
③ Safari fixture plist（叶子只有 `URIDictionary.title`）→ 导入条数 == 叶子数；
④ harness：`SkillAuthoring.markdown` 带 `vars/tools` 额外行 → 输出保留；
⑤ 清空记忆后导入按钮仍可点（UI 可桥断言 `isEnabled` 不可得时用代码走查 +
   手动清单）；
⑥ 无活会话触发一次任务 → `/inbox` 出现该 run。
构建零警告；`190` 与 agent-eval 不回归。

**后续审计候选（本版不做，已记录）**：JobWatch 忙碌时预占 resume、排队依赖只在
命令结束时 drain、重启只对账 `.command` 作业、DPP 自动停用后无法重新启用、
Remote `fireTask` 用 remove+add 而非 `fireNow`、同步游标按活动档案清理、
MCP server 工具面滞后——各自需要独立验证窗口。

## 批次与顺序

1. **件 5 监视变更历史**（纯逻辑 + store + UI + 桥 + E2E，独立可交付）
2. **件 4 DPP 事件诊断**（事件环 + 桥 + DevTools + E2E，独立）
3. **件 9 审计 P0/P1 修复批**（六项小修，每项单独提交 + 定向检查）
4. **件 1 跨标签正文查找**（纯逻辑 + 面板 + 桥 + E2E）
5. **件 2 定时任务用量/预算**（TurnOutcome + RunRecord + UI + E2E；依赖件 5 的
   假端点夹具可复用）
6. **件 3 缩略图缓存**（独立性能项，构建 + 手动/日志验证）
7. **件 6 墙钟瘦身**（独立验证窗口，最后做，双跑）
8. **件 7 文档/超时收尾**（可穿插，最后统一构建与 harness）
9. 收口：CHANGELOG（`scripts/changelog.py add`）、What's New、本地化、AGENTS
   增补、190 全量 + agent-eval + Release clean + perf-probe。

## 不做什么（本版明确排除）

- **MCP server 工具面补齐**：`MCPService.swift` 75 个硬编码工具，缺
  `networkBreakpoints`/`saveDPPAdapter`/`trafficLog`/`mockResponse`/容器/
  `readURL` 等（2026-12-08 grep 各 0 命中），但这是一次工具面迁移（要定
  "通用执行网关"的审批语义），不塞进本版。
- **DPP 适配器/监视规则跨设备同步**：要动服务端 `DOMAINS` 白名单与部署。
- **动态成本路由 / 多模型并行**：暂无证据表明是当前瓶颈。
- **iOS Remote 新能力**：Apple 账号未续费，等续费。
- **翻译 2.0 剩余部分**：缓存/旁路/站点自动双语/导出均已落地（2026-12-08
  复核），不再重复立项。
- **`UpdateChecker.seenTag` 行为变更**：需要产品拍板（保留/弃用），本版不动。

## 发版闸门（沿用 0.9.0，不降级）

- harness `tests/run.sh` 全绿；本版新增纯逻辑用例随之入册。
- 190 全量 191/191（含 MUSCLE12 借前台）；agent-eval 186/186（含 E38/E39/E40）。
- Release clean 零警告；perf-probe Release 7/7；release 冒烟；本地化三语齐全；
  What's New `--require 0.9.1` 通过。
- 每个实现项独立提交；改套件等待语义的提交单独提交并双跑。
