# v0.9.2 规划稿（2026-12-08）—— 无人值守靠得住：队列不丢 · 停用可复 · 长聊可查

> **状态（2026-12-08）**：**已发版**（提交 `ed1e8f6a` / 构建 **643** / tag **`v0.9.2`**；
> 云端 run [47995620344](https://github.com/browser-rs/Desire/actions/runs/47995620344)
> 四作业全绿，双架构 **35m51s / 63m05s**，合计 ~67m）。
> **16 项交付**：件 1–9（件 8 墙钟部分完成）+ 增补 6 项（件 11–16）——
> 件 7 作业队列恢复（10/10 + 9/9）、件 5 DPP 自动停用恢复（9/9）、件 1 下载
> 队列真话（7/7）、件 2 标签组跨重启（5/5）、件 3 审批历史、件 4 归档回合
> 可搜索/导出、件 6 MCP 生命周期（6/6）、件 9 审计余项三件、件 11 作业详情
> 日志跟随、件 12 混合内容收口、件 13 DPP 逐动作放行清单、件 14 设置行窄窗、
> 件 15 加载空白期白块、件 16 前进后退组左缘；件 8 只完成轮询间隔一档。
> **最终本地闸门**：harness **5256/0**、190 全量 **191/191**（墙钟 **11 分 51 秒**）、
> agent-eval **186/186**、release 冒烟 **39/39**、Release clean **零警告**、
> perf-probe Release **7/7**、本地化 **6076 键**三语齐全、What's New
> `--require 0.9.2` 通过。
> 基线 `ea961603`（v0.9.1 发版提交）。
> **真实差量**：v0.9.1→v0.9.2 arm64 **5.2MB** / x86_64 **5.9MB**（全量 58.8 / 61.2MB）。
> 本稿 **10 项**：① 2 项、② 2 项、③ 2 项、④ 1 项，贯穿 2 项 + 外部闸门 1 项。
>
> v0.9.1 把"看得到"补齐（监视历史 / 事件决策流 / 任务用量）。这一版回到
> **无人值守的可靠性**：作业队列在会话忙、依赖跨类型、重启之后都不再静默卡死；
> 自动停用的 DPP 适配器能重新启用；下载队列不再伪装成"已暂停"、限速菜单不再对
> 做不到的引擎显示；审批与长会话归档有可查入口。另把 v0.9.1 顺延的**发版墙钟
> 瘦身**作为独立工程项（基线 12:10 已记录）。
>
> **核实先于规划**：以下每项均在 2026-12-08 对 HEAD 代码逐条复核；上一轮审计
> 报告中已在本版修掉的（历史清除方向、Safari 书签、技能元数据等）不再列入。
> **不做**：MCP server 工具面补齐、Remote/iOS 新能力、DPP 适配器跨设备同步、
> 插件商店、passkey 实现（账号未续费）。`UpdateChecker.seenTag` 仍需产品拍板。

## 一、浏览器基础能力

### 1. 下载队列状态与限速真话（P1）

**现状依据**：排队项在模型里就是"暂停 + 排队"（`DownloadItem.swift:29-32`、
`DownloadStore.swift:1143-1144`），所以 `groupedByStatus` 把排队行放进 Paused 节
（`:539-548`）；`resumeAll()` 只按 `isPaused` 遍历（`:476-479`），会把排队项
绕过并发闸门直接拉起来，且 `resume` 的 WebKit 路径在 `performResume` 里不受
`beginTransferIfAllowed` 约束（`:1481-1484`）。限速菜单对**每一行**都显示
（`DownloadPanel.swift:1087-1092`），但 `setSpeedLimit` 只对 Rust 下载
（`rustDownloads[id]`）发控制线（`DownloadStore.swift:1333-1346`）；WebKit 的
`WKDownload` 没有节流 API（`DownloadStore.swift:571-573` 注释已明说"勿做假 UI"）。

**增量**

- 下载行增加独立展示态 "Waiting for slot"（不并入 Paused）：`groupedByStatus`
  先分流 `isQueued`，Paused 节只留用户主动暂停的行；`pausedCount` 同步排除。
- `resumeAll()` 只恢复"用户暂停"的行；排队行的手动恢复统一走
  `beginTransferIfAllowed`（名额满则保持 Waiting，不放行、不假启动）。
- 限速菜单只对 Rust 引擎管理的行显示；WebKit/URLSession 行隐藏该项（或在
  菜单里以禁用项注明 "not supported by this transfer"），不再提供无效控制。
- 桥 `GET /downloads` 每行补 `queued`/`speedLimitSupported` 字段供 E2E。

**验收**：并发上限 1 时排 3 个下载 → 只有 1 个传输、另两行显示 Waiting 而不是
Paused；点 "Resume All" 不会同时启动排队项；WebKit 行的限速菜单消失，Rust 行
仍能限速；`download-resume` E2E 与 190 不回归。

**风险与回退**：队列原本借用暂停机制实现（`:650-655`）——只改展示与入口，不改
`isPaused` 的传输语义；Rust 行识别不到时宁可不显示限速，不误发控制线。

### 2. 标签组跨重启持久化与关标签清理（P2）

**现状依据**：`SavedTab.tabID` 被**刻意排除**在 Codable 外，解码时重新生成
（`TabManager.swift:1213-1239`：`CodingKeys` 无 `tabID`，`init(from:)` 里
`tabID = UUID()`）；`TabGroupStore` 持久化的成员正是这些 tab UUID
（`TabGroupStore.swift:7-10,85-91`）。于是每次重启后组内 ID 全部悬空。关标签
路径 `closeTab`（`TabManager.swift:863`）也不调用 `removeTabFromAll`——只有
窗口间移动调用（`TabWindowMove.swift:14`），关掉的标签继续计入组内。

**增量**

- `SavedTab` 增加 `tabID` 的 Optional 编解码：新文件写入真实 id，旧会话文件缺键
  时回落新 UUID（向后兼容，不破旧文件）。
- `Tab.init` 接受 `id: UUID = UUID()`；会话恢复 `apply(session:)` 用
  `saved.tabID` 建标签，组内 ID 跨重启对得上。
- `closeTab`/`closeOtherTabs` 统一 `TabGroupStore.removeTabFromAll(tab.id)`；
  关窗/归档路径遍历该窗口标签做同样清理（组是全局的，只清本窗 id）。
- 迁移：旧会话首次恢复仍是一代悬空，属一次性；恢复后立刻保存即写回稳定 id。

**验收**：建组含 2 标签 → 优雅退出 → 同 dataDir 重启 → 组仍显示 2 个成员且可
整组挂起；关闭其中一个标签 → 组行计数减 1；旧会话文件（无 tabID）能解码；
`190` 的标签/恢复块不回归。

**风险与回退**：标签 id 稳定后，任何"按 id 去重"的历史逻辑要确认不再依赖
"每次重启都新 id"；若出现问题，保留 optional 解码并回到恢复时重新映射。

## 二、Agent 基础能力

### 3. 审批历史面板（P2）

**现状依据**：`ApprovalPolicyStore` 保留最近 200 条历史（`ApprovalPolicyStore.swift:13-16,84-100`），
桥有 `GET /approvals/history`；但应用内只有规则清单
（`AgentCapabilitiesView.swift:283-341` 只渲染 `approvalStore.rules`），历史只能在
自动化客户端里看。

**增量**

- 能力页新增 "Recent decisions" 段（可折叠）：时间、工具、站点、allow/deny、
  来源（用户/桥/批量/DPP），支持只显示拒绝、清空历史（带确认）。
- 纯逻辑过滤（按 decision/source/时间窗）抽 Foundation-only 小类型进 harness；
  桥端点保持同一数据源。

**验收**：制造一次 allow 与一次 deny → 两行按时间出现，过滤只看拒绝、清空后
两处（UI/桥）都为空；harness 覆盖过滤；190 不回归。

**风险与回退**：历史是审计数据，清空必须显式确认；不改变规则本身。

### 4. 长会话归档回合可搜索、可导出（P2）

**现状依据**：压缩把旧消息移进伴生 `.archive`（`AgentSessionStore.swift:831-846,
1016-1030`，读取口 `archivedMessages()` `:1089-1092`），但面板查找只传
`store.messages`（`AgentPanel.swift:943`，`AgentMessageSearch.matches`），
Markdown 导出也只遍历活消息（`AgentConversationExport.swift:7-26`）。用户得到
"No matches" 或一份缺段落的导出，与"归档回合仍可 recall"的产品承诺不符。

**增量**

- 查找：活消息 + `archivedMessages()` 一起匹配；归档命中行带 "archived" 标记，
  点击只定位/提示（归档消息不在当前列表，不能假装能滚到）。
- 导出：按时间/id 合并 live 与 archive（按 message id 去重），在文件头注明
  "includes archived turns"；无归档时输出与今天完全一致。
- 桥 `/agent/messages` 增 `archivedCount`（只读计数，不返回正文）。

**验收**：用极小压缩预算制造归档 → 查找归档里的独有短语能命中且带标记；导出
Markdown 含该短语且无重复消息；无归档会话导出逐字节不变（夹具对比）；190 不回归。

**风险与回退**：合并顺序错乱——按 `createdAt`/文件原序稳定排序，id 去重；
归档读取失败按"无归档"处理，不阻塞查找/导出。

## 三、浏览器 + Agent 融合能力

### 5. DPP 自动停用可恢复（P1）

**现状依据**：适配器连续失败达到硬阈值会写入 `autoDisabled`
（`DPPAdapterStore.swift:98-101`），`adapter(for:)` 排除它（`:58-61`）；但
`setEnabled(true)` 只清 `disabled`（`:42-47`），`markVerified` 也不清
`autoDisabled`（`:254-266`）——设置页开关显示"已启用"而适配器永远不生效，
只能删除重导。注释 `:64-66` 明确写着"用户可重新启用"，实现没兑现。

**增量**

- `setEnabled(true, for:)` 同时清 `autoDisabled` 与失败计数（`failureCounts`/
  `Health.failureCount` 归零），并持久化。
- 手动 Verify（`markVerified`）成功也清 `autoDisabled`——体检就是"再给一次机会"。
- 设置页对 `autoDisabled` 行显示 "auto-disabled after repeated failures —
  enable or verify to retry"，开关状态以"实际生效"为准而不是仅 `disabled`。
- 桥 `POST /dpp/adapters/toggle` 复用同一路径。

**验收**：用夹具适配器连续 8 次失败 → 状态 autoDisabled；拨开关一次 → 恢复生效
且失败计数归零；再次失败 8 次 → autoDisabled，点 Verify 成功 → 恢复；190 与
DPP 套件不回归。

**风险与回退**：清计数后立即又失败会再次自动停用（预期）；不改硬阈值。

### 6. MCP 服务器可编辑、重名拒绝与日志尾（P2）

**现状依据**：`addStdioServer`/`addServer` **不查重名**（`MCPStore.swift:71-79,120-130`），
桥按名字解析会命中第一个，工具名冲突被静默丢弃（`:794-796`）；没有任何编辑
URL/command/env 的 store 方法，UI/桥只能删了重建；`POST /mcp/add` 加 stdio 后按
"第一个带 command 的服务器"找 id（`AutomationServer.swift:10697-10702`），可能
返回别的服务器。`serverNotices` 每服务器只有一条 200 字符字符串、收到新消息就
覆盖（`MCPStore.swift:26-27,234`），stdio stderr 只有 8 行内存尾
（`MCPStdioConnection.swift:16-17,95-101`）；设置页只显示 `statuses` 字符串。

**增量**

- `addServer`/`addStdioServer` 重名返回明确错误（大小写不敏感）；桥与 UI 都
  不再产生同名服务器。
- 新增 `updateServer(id:name:url:command:envPairs:)`：改端点/命令/环境变量并
  重连；桥 `POST /mcp/update`，设置行加 "Edit…" sheet（名称冲突则拒绝）。
- `POST /mcp/add` 直接返回刚创建的服务器 id（不再按 command 猜）。
- 每服务器日志环（最近 100 行，notifications + stderr 合并、带时间/方向），
  设置行可展开查看；桥 `GET /mcp/log?server=`。只保留内存，不落盘。

**验收**：同名添加被拒；编辑端点后 `/mcp` 状态重连且工具清单更新；stdio 添加
返回自己的 id；夹具服务器推送 3 条 notice + stderr → 日志尾按顺序可见；190 与
`mcp-reverse` 不回归。

**风险与回退**：编辑正在使用的服务器会短暂断开——重连后恢复工具表；env 含密钥
时不回显值，只显示键名。

## 四、浏览器替人干活的能力

### 7. 作业队列恢复与依赖编排（P1 · 旗舰）

**现状依据**（三处均已复核）：

1. **忙碌时预占 resume**：`JobEventCenter.maybeResume` 先
   `markResumeUsed(delivery.watch.id)` 再 `guard canResume`（`JobEventCenter.swift:224-227`），
   而 `canResume` 要求 `!sessionBusy`（`JobWatchCore.swift:206-212`）。会话正在跑
   回合时，唯一一次自动汇报/处置机会被白白消耗，且没有重置路径
   （`JobWatchStore.swift:120-123` 只置 true）。锁屏分支特意不消耗（`:214-222`），
   忙碌分支却消耗——与设计相悖。
2. **依赖只在命令结束时 drain**：排队命令在依赖未满足时入队
   （`BackgroundCommandStore.swift:126-131`），`drainQueue` 只从命令的
   finish/cancel/retry 调用（`:334-365` 定义，`:509,520` 调用）；依赖如果是
   office/video/research 作业，它们的终态走 `JobEventCenter.recordTerminal`，不会
   drain——队列一直等到某个无关命令结束。
3. **重启只对账 `.command`**：`recoverInterrupted` 过滤 `kind == .command`
   （`:543-551`），Office/Video/Image/Research 的活跃 job 落盘 `.running`，重启后
   永远不会终结，JobWatch 订阅也永不回落。

**增量**

- 忙碌不预占：`canResume` 通过后才 `markResumeUsed`；忙碌时把 watch 放入
  "待汇报" 集合，监听会话 `isProcessing` 变 false（或 15s 轮询）后重试一次；
  取消/失败路径不写 resumeUsed。
- `JobEventCenter.recordTerminal` 结束任何 kind 的 job 后调用
  `BackgroundCommandStore.shared.drainQueue()`；应用启动完成后再 drain 一次。
- `recoverInterrupted` 覆盖所有 kind：非 command 的活跃 job 标
  `Interrupted by app restart`，detail 带原 kind（office/video/research…），
  并触发 JobWatch 终态；不自动重启（避免重复副作用）。
- 纯逻辑（"哪些 active job 该被对账"、"依赖终态判定"）抽 Foundation-only
  小类型进 harness。

**验收**：会话忙时 job 完成 → `resumeUsed` 仍为 false，空闲后自动汇报一次；
命令依赖一个 office job → office 完成后命令自动启动；office/video 运行中重启
→ 行变 interrupted（不永久 running），订阅收到失败通知；190 与
`job-chain`/模板作业用例不回归。

**风险与回退**：忙碌重试可能反复排队——每 watch 只排一次、成功/失败即清；
非 command 对账只改状态，不删产物/日志。

## 五、贯穿（可靠性 / 工程）

### 8. 发版日墙钟瘦身（P2 · 承接 0.9.1 件 6 · **部分完成**）

> **2026-12-08 实做**：已把两个套件 `while time.time() < deadline` 轮询循环里的
> 1s/1.0s 间隔降到 0.25s（execution-e2e 36 处、agent-eval 6 处）；190 复跑
> **191/191 · 11 分 51 秒**（`13:10:34 → 13:22:25`），比 12:10 只快 19 秒。固定 settle
> sleep（=1.5/2/2.5s 约 30 处）与真实回合/浏览器操作仍占大头；要达 ≤10 分钟
> 需要逐点改条件等待并双跑，留待后续批次。

**现状依据**：v0.9.1 实测 `190` 全量 **191/191 · 12 分 10 秒**（`real 730.34`，
2026-12-08），目标 ≤10 分钟未达；`execution-e2e.py` 98 处 `time.sleep`、
`agent-eval.py` 74 处，大量固定 1–3 秒等落盘/等回合。本轮终于有独立窗口。

**增量**

- 只改**等待实现**：桥就绪、回合结束、文件落盘、事件到达改条件轮询（带超时
  上限），断言与用例数量零漂移。
- 先盘点 top 20 长等待点，按块改；每次改一处，该块定向跑两次再收。
- 目标：190 ≤10 分钟、agent-eval ≤30 分钟；每处改动登记在
  `tests/targeted.json` 的对应 area。

**验收**：190 两次均 191/191 且墙钟达标；agent-eval 两次均 186/186；无新增
flake；改动点逐条有双跑记录。

**风险与回退**：等得不够造成假阴性——每个改点双跑，抖动即回退该处；条件永远
不满足导致超时——统一上限并保留原失败信息。

### 9. 审计余项三件（P2）

**现状依据**（均已复核）：

- **后台定时任务污染对话历史**：`BackgroundAgentRunner` 把应用的
  `conversationStore` 传给隐藏会话（`BackgroundAgentRunner.swift:98-100`），
  收尾只 `clear(summarizeMemory:false)`（`:186`），会话文件仍在普通聊天列表里。
- **备用档案失败报错张冠李戴**：fallback 自己也失败时 `fail(retryError)`
  （`AgentSessionStore.swift:3297`）——显示的是主服务第二次的错误，备用服务的
  错误被吞掉；用户不知道发生过切换。
- **费用预算遇到未定价调用直接静默**：月度任一日有未定价调用 → `month=nil`
  （`CostBudgetMonitor.swift:36-41`），随后 `if let spent` 两处直接跳过
  （`:56,63`）——用户以为有护栏，其实永远不会响。

**增量**

- 后台任务使用独立的隐藏会话命名空间（或落定后按 id 删除自己创建的会话文件），
  不出现在正常聊天列表；Jobs 仍保留运行结果与日志。
- fallback 失败时报告 `"primary: … / fallback: …"` 两条原因（各自错误文本），
  并在本轮消息 `model`/备注标注实际服务；低于敏感度不新增字段。
- 预算监控在"有调用但成本不可知"时发一次（每天/每月各一次）提示
  `"cost unknown — add a price for <model>"`，而不是静默跳过；已知成本部分照常
  按阈值提醒。

**验收**：触发后台任务 → 正常会话列表不新增条目；构造主/备都失败 → 错误文本
同时含两边原因；给未定价模型设预算 → 收到"成本未知"提示且同一天不重复；
harness 覆盖错误拼接与提示去重；190/agent-eval 不回归。

**风险与回退**：隐藏会话删除只删脚本自己创建的 id；错误文本拼接不改变
`Error:` 前缀约定；提示走 routine 通知分级。

### 10. Passkey：外部闸门记录（无实现）

**现状依据**：`PASSKEYS.md:3` 仍为"暂不支持（等待 Apple 授权）"；账号未续费。
本版不写 passkey 代码；续费后单独开版按配方实现。

## 增补（2026-12-08 下午，用户实测驱动）

### 11. 作业详情日志跟随（P2）

**现状依据**：`JobDetailView` 只在打开时与点 Refresh 时读日志尾部（`BackgroundCommandStore.readTail`），
长作业要反复手点。

**增量**：`.task(id: jobID)` 在作业 active 期间每秒读一次尾部；终态退出循环后**再补读一次**
（最后一秒写入的行不漏）。其余字段仍随 `JobStore` 的发布刷新。

**验收**：运行中日志自动增长、无需 Refresh；作业结束后尾部含最后一行；构建零警告（已过）。
UI 动态外观留给用户过目。

### 12. 混合内容扫描收口（P2 · 用户报的假警告）

**现状依据**（用户实测："YouTube 重启浏览器的时候经常这样"，截图 = 地址栏橙色警告三角）：
复现出混合内容计数 1，枚举命中元素为 YouTube 视频页的 schema.org 微数据
`<link itemprop="url" href="http://www.youtube.com/@jawed">`——它**从不作为子资源加载**；
首页没有这条微数据，所以只有播放过视频的标签（重启恢复）才常亮三角。旧被动档
`link[href^="http:"]` 一把抓，把 canonical / alternate / preconnect / dns-prefetch /
微数据 / 图标全算进去了。

**增量**：被动档 link 改为 **rel 白名单**（preload / modulepreload / prefetch / manifest；
stylesheet 仍在主动档）；补上原本漏掉的 `video[poster]` / `track[src]` / `input[type=image]`；
微数据与无 rel 的 link 一律不算。

**验收**：`tests/mixed-content-selectors-e2e.py` **7/7**（把产品源码里的
`mixedContentScanInlineJS` 原样取出，在真实 DOM 上执行：微数据等 8 条不加载的 link →
0；真实子资源 → 主动 5 / 被动 8 / 总 13）。真页回归：YouTube watch 页
`link[href^="http:"]=1`（微数据仍在）而 `mixedContent=0`，**重启恢复同一页仍为 0**。

### 13. DPP 逐动作放行清单 UI（P2）

**现状依据**：`DPPActionApprovals`（host × frame host × action）只有桥
`GET /dpp/action-approvals` 可查，"本站始终允许"之后应用内没有入口查看/吊销。

**增量**：DPP 设置段末尾列出全部规则（`host · action`，副标题带声明来源 frame host），
每行 Revoke（与桥同一 store 入口）。三语条目随 `Localizable.xcstrings`。

**验收**：桥数据路径实测 allow → 列表出现 → 按 id revoke → 列表清空；构建零警告。
设置页行的视觉与点击留给用户过目。

### 14. 设置行窄窗布局（P2 · 用户实测）

**现状依据**（用户截图："设置 → 诊断，这些按钮布局乱了"）：`DiagnosticsRow` 把
5 个状态胶囊 + 3 个文字按钮全塞进 `SettingsRow` 的尾部；设置窗收窄后 SwiftUI
按可压缩比例分配宽度，每个控件只剩 ~40pt——胶囊与按钮文字逐字换行，整行被
撑到几百点高（截图里"导出…/内存快照"成了竖排红条）。

**增量**：`SettingsRow` 增加可选 **footer** 槽（标题/副标题下方，默认 EmptyView），
标题列保底 120pt；诊断行把状态胶囊移进 footer（`FlowRow` 自动换行），尾部只留
三个 28pt 图标按钮（Finder / 导出 / 内存快照，带 help + AX label）；
`StatusPill` 与 `SettingsCapsuleButton` 固定横排，任何情况下不再把文字压成竖排。

**验收**：AX 树实测 900×600 与 **700×600**：诊断行按钮 28×28、"启动 266 毫秒"
胶囊 71×14；同页 FolderPathRow 标题"截图保存位置"恢复 77×16 横排（此前被压成
13×96 竖排）。构建零警告。

### 15. 页面加载空白期白块（P2 · 用户实测）

**现状依据**（用户截图 2026-12-01 18:54）：窗口 2560×1332，内容区左上角一块
**纯白 900×558**，四周是深色窗口底色。900×558 = 默认窗口 900×632 减去 74pt
chrome —— 即标签的 WKWebView 停在启动时的默认尺寸，窗口变大后没有跟上，页面
还没画出来时露出的就是它的白底。

**增量**：① `WebView.makeWebView` 设 `underPageBackgroundColor =
.underPageBackgroundColor`（"页面内容背后的颜色"，跟随系统深浅色），
`BrowserWKWebView.viewDidChangeEffectiveAppearance` 里重设，空白期不再铺白；
② `WindowChromeGuard` 在窗口出现后补两轮布局（`async` + 0.5s）、`didResize` 标脏、
live resize 结束强制一轮，让漏掉窗口还原尺寸的 representable 在页面绘制前追上。

**验收**：构建零警告；`mixed-content` E2E **7/7**（导航加了 during-load 重试）；
`/diag/geometry` 在加载 / 新标签 / 缩放三条路径上 webview frame == 窗口内容区，
无回归。**诚实边界**：开发实例不恢复窗口 frame，原始 900×558 现场未能在本地
复现（三条路径 frame 全部正确），以用户安装版下次启动为准；
`underPageBackgroundColor` 对 `takeSnapshot` 的空白图无效（截图仍是白，
但那是快照面，不是屏幕合成面）。

### 16. 前进/后退组左缘"消失"（P2 · 用户实测）

**现状依据**（用户截图 + 澄清：比的是工具栏左侧内边距与右侧按钮的右边距）：
AX 实测返回按钮 22..50、更多按钮 868..892（900pt 窗口）——左侧外框 12pt、右侧 8pt，
但导航组的胶囊底色 `controlBackgroundColor` 在深色 `.bar` 上与底色完全相同
（0.146），胶囊不可见，左侧视觉边界退化成第一个图标（~28pt），右侧图标距边 ~13pt。
**不是几何回归**：工具栏 leading 12 / 胶囊内边距 10 自 2026-07-04 起没变；标签栏
76pt 红绿灯内边距是另一回事（用户已澄清与 tabbar 无关）。v0.8.95 修地址栏"背景没了"
时漏了同材质的导航胶囊。

**增量**：导航组改用地址栏同款可见胶囊（`Color.primary` 0.06 填充 + 0.12 细描边），
左缘落在 12pt，与右侧图标 ~13pt 的视觉边距一致。位置与宽度不变。

**验收**：构建零警告；AX 几何未变（左侧仍是 12pt 外框）。视觉由用户下次运行确认
（开发构建无录屏权限）。

## 批次与顺序

1. **件 7 作业队列恢复与依赖编排**（旗舰，先修静默丢失；夹具 E2E）
2. **件 5 DPP 自动停用恢复 + 件 6 MCP 生命周期**（融合面两个死胡同）
3. **件 1 下载队列真话 + 件 2 标签组持久化**（浏览器基础）
4. **件 3 审批历史 + 件 4 归档回合可查**（Agent 基础）
5. **件 9 审计余项三件**
6. **件 8 墙钟瘦身**（独立双跑窗口，最后做）
7. 收口：CHANGELOG、What's New、本地化、AGENTS、全量闸门 + 发版。

## 发版闸门（沿用）

- harness 全绿（新增纯逻辑用例入册）；190 全量 191/191；agent-eval 186/186。
- Release clean 零警告；perf-probe Release 7/7；release 冒烟；本地化三语齐全；
  What's New `--require 0.9.2` 通过。
- 每项独立提交；墙钟改动单独提交并双跑。
