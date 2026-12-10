# v0.9.13 规划稿（2026-12-10）—— 关掉应用，也能继续干

> **状态**：**已发版**（2026-12-11）。发版提交 **`3fe947a1`**（构建 **654**），
> tag **`v0.9.13`**，云端 run
> [48574061926](https://github.com/browser-rs/Desire/actions/runs/48574061926)
> 四作业全绿（arm64 1h10m49s / x86_64 56m52s / Rust 3m38s / publish 4m11s，
> 总约 1h20m03s）。资产：arm64 **65,149,405 B**、x86_64 **67,957,184 B**；
> 增量包 **6,332,602 / 8,272,780 B**；`SHASUMS256.txt` 424 B、`rollout.json`
> 35 B；SHASUMS 四行与 GitHub asset digest 一致。相对 v0.9.12 全量 **+254,050 / +263,797 B**。
> 首次云端 run `48561281103` 因审计发现 N1–N3（逐工具检查点/副作用账本/
> 租约/审批续跑未接线）在构建阶段取消；随后以 `480ddc1a`/`b9393838`/`4b58f1a4`
> 补齐主链路后重发，详见 `docs/BROWSER-GAP-ANALYSIS-2026-12-10.md` §10。
> **已落提交**：`6a63396e` 纯逻辑核心、`b042a3fd` 常驻运行链、
> `255ea48e` DPP 事件日志、`4125a2fb` DOCX/PDF、`ce79204e` Image 效果、
> `bd4b8caa` 智能对象、`e1a1c4ff` 关键帧曲线、`5216774b` 文档/三语、
> `0a2a0849` watch 事件开关、`fb2ce5e1`/`1b573263`/`440ae375` 定向 E2E、
> `5a7eeca0` 启动器选最新构建、`b684807b` 下载跨重启续传、
> `0d3defdf` 图层样式缓存。
> **已过闸门**：harness **6035/0**；v0.9.13 定向 E2E **26/26**；下载跨重启
> E2E **6/6**；190 全量 **187/191**（4 项提醒/日历因新构建身份的 TCC 授权弹窗
> 等待用户点击，非产品失败）；release 冒烟 **39/39**；Debug clean build **零警告**；
> 本地化 **6706 键**三语齐全；桥路由清单一致。常驻逐工具接线已由代码审计确认，
> 进程级 kill/restart 自动化仍列为下一版 N15。
> **边界（如实记录）**：下载是“重启后自动续传”，不是关闭期间在后台传输
> （没有切 background URLSession）；launchd 真机唤醒续跑用 `POST /resident/
> simulate` + 唤醒时刻做了自动化断言，没有在 `/Applications` 正式包上跑真
> launchd；Image 外阴影/发光的扩边仍受图层位图边界限制（新效果已渲染，缓存
> 已加）；DPP `auto` drain 的无人值守回合由 harness 策略与 journal E2E 覆盖，
> 没有跑真实模型回合。
> **版本号**：0.9 段继续 → **0.9.13**。
> **主题分布**：①1 ②1 ③1 ④1 ⑤1 ⑥2 ⑦2 = **9 项**；⑧可靠性 1 项
> （检查点/幂等/租约）；⑨可发现性贯穿；可选轨 ⑩ DPP（事件常驻契约）、
> ⑪ Website（发版日清单 + 常驻边界说明）、⑫ Rust（本版不新增）。
> **已拍板（2026-12-10，用户四项选择）**：
> - **主方向**：**常驻执行 v2**。应用退出/重启后，长任务、下载与页面监视继续；
>   形成“退出前移交 → LaunchAgent 唤醒 → 隐藏实例续跑 → 完成通知”的闭环。
> - **浏览器/融合**：**DPP 事件常驻**。页面事件/页面监视在应用关闭后仍能落盘、
>   去重、按站点同意档位唤醒；敏感动作不在无人值守时自动放行。
> - **专业编辑器**：四项全做——Video 关键帧曲线/转场、Image 图层效果/智能对象、
>   DOCX 修订/批注、PDF 注释/flatten。
> - **可靠性**：**任务检查点/崩溃续跑**，与常驻主方向共用一套检查点与幂等账本。
> **本版一句话**：把“应用开着才干活”改成“关掉也能把已经开始的事做完”，
> 同时让事件驱动的自主执行有日志、有去重、有审批边界。

---

## 0. 主题地图与范围守卫

| 主题 | 现状 | 本版条目 | 明确不做 |
|---|---|---|---|
| ① 浏览器基础 | 下载/标签/会话恢复齐全；`WKDownload` 进程内，直连下载默认 URLSession | **①-1 直连下载跨退出续传与完成通知** | 不承诺 WebKit 下载、签名 URL、DRM 流 |
| ② Agent 基础 | 回合/工具/审批齐全；后台 agent 一次性、退出即失败 | **②-1 Agent 作业跨退出续跑与审批队列** | 不自动重放有副作用工具 |
| ③ 融合 | DPP 事件仅活页面；PageWatch 离屏不注入协议 | **③-1 DPP 事件常驻与事件日志** | 不后台轮询任意站点 |
| ④ 替人干活 | JobsPanel 有列表/取消/重试/中断区；无“离开后还在跑”视图 | **④-1 常驻作业中心与离开后摘要** | 不做第二套任务系统 |
| ⑤ VideoPro | 关键帧/8 种 easing/8 种转场/曲线模型与渲染已存在 | **⑤-1 关键帧曲线视图 + 转场手柄** | 不做节点合成器/自定义 bezier |
| ⑥ ImagePro | 投影/描边/发光、24 混合、蒙版、扁平组、`.desimage` 已存在 | **⑥-1 图层效果补齐；⑥-2 嵌入光栅智能对象** | 不做链接文件/PSD SoLd/嵌套组 |
| ⑦ 办公 | DOCX 修订整段只读、批注只读无锚点；PDF 注释部分 CRUD、无 flatten | **⑦-1 DOCX 修订/批注；⑦-2 PDF 注释/flatten** | 不做签名、表单 flatten、XFA |
| ⑧ 可靠性 | `TurnCheckpointCore` 只回放只读调用；JobStore 中断即失败 | **⑧-1 检查点 + 租约 + 幂等账本** | 不承诺任意工具可重放 |
| ⑨ 可发现性 | 设置搜索/What's New 有登记 | 常驻状态、作业中心、四个编辑器入口 | — |

**必做**：②-1、③-1、④-1、⑧-1、①-1、⑤-1、⑥-1、⑥-2、⑦-1、⑦-2。
**可裁剪（容量不足按序砍）**：⑥-2 → ⑤-1 → ①-1 → ⑥-1（砍①-1 时设置页明确
“WebKit 下载不跨退出”）。
**绝不砍**：②-1、③-1、⑧-1、⑦-1；这些是“可托付”底线。
**不做**：签名/公证、Passkeys、扩展商店/nativeMessaging、Web Push、DRM、
Windows/Linux、完整 iOS 浏览器、表单 flatten、数字签名、任意 click 回滚。

## 核查先于规划：看起来缺、实际已有

| 候选 | 实际状态 | 本版处理 |
|---|---|---|
| Video 关键帧/转场 | 五属性关键帧、8 种 easing、CRUD/重基/500 上限、8 种转场、重叠时长、内建/CI 合成器均已存在（`TimelineCore.swift:188-341,617-671`；`VideoEditorStore.swift:2588-2693`） | 只补**曲线视图/多属性叠层/复制粘贴/吸附**与转场时间线手柄；不改渲染模型 |
| Image 图层效果 | 投影/描边/外发光已存在（`ImageEditorTool.swift:105-119`；`ImageEditorRaster.swift:1610-1656`），UI/桥/持久化齐全 | 只补内阴影/颜色叠加/斜面/扩边/缓存与 `mergeDown` 修复 |
| PDF 注释 | 高亮/下划线/便签/箭头/矩形的新建、列表、删除已存在（`PDFWorkbenchModel.swift:390-466`） | 补墨迹、颜色/备注/位置编辑与**注释 flatten 副本** |
| DOCX 批注 | `readDocument` 经 Rust 提取器读 author+text（`crates/ext/extract/src/lib.rs:945-975`） | 补 ID/锚点/日期/正文标记；批注写操作留候补 |
| 常驻唤醒 | 0.9.9 已有 LaunchAgent `--wake-due`，只跑 due 定时任务 + PageWatch；plist 无自动退出参数（`WakeScheduleCore.swift:62-84`；`ScheduledWakeController.swift:109-114`） | v2 扩到在跑作业续跑 + DPP 事件 + 自动退出；不改“不是 daemon、睡眠/关机不保证” |
| 中断作业恢复 | `JobRecord.interrupted/resumable` 已有，手动 Resume 只对带 `CommandSpec` 的 command（`JobResumeCore.swift:6-8`） | v2 加 Agent 作业 spec/检查点/租约；不把“重跑命令”冒充“进程续跑” |
| 下载恢复 | 暂停行可跨重启 hydrate，手动 Resume；默认 URLSession，WebKit 行无断点（`DownloadStore.swift:63-73,952-1004`） | 直连下载改后台会话并自动续；WebKit 行明确不支持 |
| DPP 事件 | 活页面 MutationObserver/emit、防抖/限频/决策已有；事件回合默认 `.user` 来源（`PageEventHub.swift:186`） | 加 journal/游标/离屏注入/无人值守 origin；修安全缺口 |
| 通知 | 作业/下载/任务的本地通知已有；held 行只在内存（`ProactiveNotificationStore.swift:10-11,110-115`） | 持久化 held 摘要，退出不丢 |

---

## 一、浏览器基础：直连下载跨退出续传（①-1 · P1）

**用户场景**：用户从页面/SDK 发起一个大文件下载（模型、视频素材、安装包），
等不及先退出 Desire；希望下载不中断，重新打开时已经完成或继续，而不是从零开始。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- 下载台账 EXISTS：`HistoryItem` 持久化在 `desire.downloadHistory`
  （`DownloadStore.swift:32,952-963`）；非进行中/暂停/排队行才落盘
  （`:958-960`），**未暂停的在跑行退出即丢**。
- URLSession EXISTS 但为 `.default` + store delegate
  （`DownloadStore.swift:63-73`）；全仓无 background session /
  `sessionSendsLaunchEvents` / `discretionary`。
- 断点 PARTIAL：暂停/恢复本进程可用（`:342-356,359-406`），暂停行跨重启
  hydrate resumeData/Rust checkpoint（`:986-1004`），但恢复要手动；
  WebKit 行无法跨重启（`DownloadItem.swift:43-52`）。
- Rust 下载是 stdin 驱动的 `desire-tools download` 子进程
  （`SidecarClient.swift:313-418`；`crates/tools/src/main.rs:120-146`），
  父进程退出即 EOF；尚无独立后台服务。
- 结论：台账/暂停恢复 EXISTS；**在跑行跨退出、自动续传、后台会话 MISSING**。

**设计契约**：
- 新增 `DownloadResidencyCore`（Foundation-only）：
  - 行分类：`directHTTP`（可后台）、`webkit`（不可跨进程）、
    `ruster`（有 checkpoint）、`paused`（有人工暂停意图）。
  - 输出动作：`startBackground / resumeBackground / waitForUser /
    markInterrupted(reason) / skip`；同一 URL+目标路径去重。
  - 约束：人工暂停的行**不自动恢复**（保留用户意图）；只有“应用退出导致
    中断”的行自动续。
- `DownloadStore`：
  - 直连下载改用 `URLSessionConfiguration.background(
    withIdentifier: "me.siwi.Desire.downloads")`，稳定 identifier；
    delegate 处理 `handleEventsForBackgroundURLSession`；
  - 入队/开始时立即持久化活动行（不再只存暂停/排队行），带
    `resumeData`/Rust checkpoint/目标路径/ETag/Last-Modified；
  - 启动时自动恢复“退出中断”的直连行；失败（服务器不支持 Range/文件已变）
    回退从头下载并记一次通知，不无限重试；
  - WebKit 行：退出标记 `interrupted`，文案“重新打开页面后可继续”，
    不假装能后台续传。
- Rust 下载：退出前 `pause` 并保存 checkpoint，停掉 sidecar；下次启动
  hydrate 后手动/自动恢复；不在退出后留下孤儿 stdin 服务。
- 通知：完成/失败复用 `ProactiveNotificationStore`；held 摘要持久化
  （见 ⑧），退出后重开补发一次。
- UI：下载面板行状态增加“后台继续中 / 重启后继续 / 此类型不支持跨退出”；
  设置 ▸ 下载新增“退出后继续直连下载”（默认开，仅 `/Applications` 且
  非封闭实例真正启用）。
- 桥：`GET /downloads/residency` 回显分类/队列；`POST /downloads/resume`
  （已有暂停/恢复端点保持）。

**实现拆解**：Core 分类/去重 → 后台 URLSession + 活动行持久化 → 启动恢复/
幂等 → WebKit/Rust 边界 → UI/通知 → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 分类/动作矩阵；人工暂停不自动恢复；URL+路径去重；Range 失败回退；旧 HistoryItem 解码 |
| 定向 E2E | 本地 fixture 大文件 → 开始下载 → 优雅退出 → 重开自动续/完成；人工暂停→退出→重开仍暂停；WebKit 行标不支持；重复启动不产生第二份文件；通知恰好一次 |
| 回归 | `download-resume`/`download-queue`/暂停秒恢复/无痕下载不回归 |
| 安全 | 不把签名 URL/凭据写日志；不覆盖用户已有文件；失败不无限重试 |

**风险与回退**：背景 URLSession 在 macOS 的完成回调时机依系统调度，不能承诺
“退出期间立即弹通知”——文案写“系统后台传输，重开收尾”；服务器不支持 Range
→ 从头下载并提示；Rust sidecar 退出可能丢 checkpoint → 退出前显式 pause。
回退：关闭开关只用原前台下载路径。

**依赖**：`DownloadStore`、`SidecarClient`、`ProactiveNotificationStore`、
`ResidentModeStore`。

---

## 二、Agent 基础：作业跨退出续跑（②-1 · P0 旗舰）

**用户场景**：用户让 Agent 跑一个 20 分钟的研究/整理任务，或定时任务在后台
启动了一个长回合；用户要关机/退出。希望已经完成的步骤不白做，重开或到点后
从上一个安全边界继续；需要审批的步骤停下来通知用户，而不是在隐藏实例里
等 120 秒自动拒绝。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- `BackgroundAgentRunner` EXISTS：单并发、headless TabManager、
  强制 `.confirmChanges`、600s 墙钟、审批 120s 自动拒绝
  （`BackgroundAgentRunner.swift:60-63,80-82,102-103,149-167`）；
  跑完删除隐藏会话（`:186-192`），**无持久 spec**。
- `TurnCheckpointCore` EXISTS：`turnActive` + pending tool call 检查点，
  但只回放**只读**调用（`TurnCheckpointCore.swift:14-37`；
  `AgentSessionStore.swift:1528-1560`）。
- 退出路径不取消作业/下载，只刷新 wake、收 sheet、flush 会话/同步
  （`DesireApp.swift:601-632`）；命令子进程可能成孤儿
  （`BackgroundCommandStore.swift:166-238`）。
- 重启恢复把所有 active ledger job 标 failed（`BackgroundCommandStore.swift:62-66,
  620-634`）；`resumable` 仅 `kind == .command && hasSpec`
  （`JobResumeCore.swift:6-8`）；Resume 是重新起一个新 job（`retryOf`），
  不是进程检查点（`BackgroundCommandStore.swift:470-488`）。
- Wake 只跑 due 定时任务/页面监视（`ScheduledWakeController.swift:109-114`）；
  plist 只含 `/usr/bin/open … --background --wake-due`，无
  `--exit-after-tasks`（`WakeScheduleCore.swift:62-84`）。
- 审批无人应答 600s 自动拒绝（`UserPromptCenter.swift:11-16`）。
- 结论：runner/检查点骨架 EXISTS；**作业 spec、跨退出租约、写工具幂等、
  审批队列、隐藏实例自动退出 MISSING**。

**设计契约**：
- 新增 `ResidentJobCore`（Foundation-only）：
  - `JobSpec{id, kind, origin(scheduled|event|background|interactive),
    prompt/sessionID/profileID, allowedTools, budget, checkpointID,
    idempotencyKey, createdAt}`；持久化 `jobs.agentSpecs`，上限 100。
  - 可续跑判定：有 spec + 有检查点 + 未超过预算/年龄；交互回合默认
    `needsUserResume`（前台卡片），后台/定时/事件默认 `autoResume`。
- 新增 `ResidentLeaseCore`（Foundation-only）：
  - 租约 `{jobID, ownerPID, bootID, startedAt, heartbeatAt}`；
    心跳 5s，30s 无心跳可抢占；同一 job 只能一个属主；
    前台启动可抢占 stale 租约，隐藏实例不抢活的前台租约。
- `TurnCheckpointCore` v2：
  - 每次**工具结果落盘后**写检查点：消息 id、toolCallID、结果摘要、
    下一个待执行调用；工具执行前写 `started`，成功后写 `completed`。
  - 恢复只从 `completed` 之后继续；`started` 未完成 → 标 `unknown`，
    有副作用工具（`sendEmail`/DPP outbound/购买/写文件命令）不自动重试，
    转为待用户确认。
  - 检查点原子写（tmp+rename）、版本号、旧版本可读、损坏回退最近
    completed + 通知。
- 新增 `SideEffectLedgerCore`（Foundation-only）：
  - `{callID, tool, argsHash, status(started|completed|failed|unknown),
    at}`；用于去重与审计；同一 `callID` 已完成则跳过。
  - 只对能稳定序列化的工具启用；不可序列化/交互工具不自动续。
- `BackgroundAgentRunner`：
  - 启动前持久化 spec；每步写检查点；退出/崩溃后由隐藏实例
    `--wake-resume` 接管；
  - 审批边界：不等待 120s；写 `needsApproval` 检查点 + 通知 +
    结束本实例，用户批准后从该边界继续；
  - 隐藏实例强制 `.background` origin（出站/购买直接拒绝），
    危险工具需要审批；不使用 per-site grant 自动放行；
  - 结束后仍删除隐藏会话，但检查点/spec 先落盘；成功/失败写
    `JobRecord` 与通知。
- 退出/唤醒：
  - `applicationShouldTerminate` 对 resumable 作业写 handoff
    （spec + 检查点 + 下次唤醒时刻），不阻塞退出；对不可恢复的
    子进程先 pause/terminate，避免孤儿；
  - `WakeScheduleCore` 支持“续跑唤醒”时刻（now+10s 的 one-shot）
    与既有 due 时刻取最早；plist 继续只允许 `/Applications`；
  - 隐藏实例加 `--exit-after-tasks`：队列空且无用户窗口时退出；
    用户打开窗口则保留。
- 桥：`GET /resident/jobs`、`POST /resident/jobs/{id}/resume|cancel`、
  `POST /resident/approvals/{id}`；`/state.resident` 增
  `running/needsApproval/interrupted` 计数。
- 交互回合：退出时标 paused；下次启动显示“继续上次回合”卡片，
  用户点一次才续（不自动发请求）。

**实现拆解**：Core ×3 → 检查点 v2/账本 → runner spec/审批队列 →
退出 handoff + wake 续跑 + 隐藏实例退出 → 桥/UI/E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | spec 解码/上限；租约心跳/抢占/双属主拒绝；检查点版本/损坏回退；`started` 未完成不自动重试；幂等键去重；交互/后台 origin 判定 |
| 定向 E2E | 长后台回合：完成 2 个只读工具后 SIGTERM → 隐藏实例续跑 → 第 1 个工具不重复、总数正确；写工具后崩溃 → 标 unknown + 待确认；审批边界暂停并通知；租约竞争只跑一份；`--exit-after-tasks` 退出 |
| 回归 | 定时任务/PageWatch/wake-schedule/jobs-recovery/jobs-panel 不回归；既有 `.confirmChanges` 与出站拒绝保持 |
| 安全 | 隐藏实例不能发信/下单/自动批准；审批队列不因 per-site grant 放行；检查点不含密钥/正文超限 |

**风险与回退**：写工具重放是最大风险——只从 completed 继续，started 一律
unknown；检查点频繁写影响性能——每工具一次、原子写、可配置上限；隐藏实例
受 TCC/App Nap/登录会话限制——失败写原因并通知，不无限重试；租约文件损坏
→ 保守不自动跑。回退：关闭“退出后继续”即恢复 0.9.12 的 interrupted + 手动 Resume。

**依赖**：`BackgroundAgentRunner`、`TurnCheckpointCore`、`JobStore`/
`BackgroundCommandStore`、`ScheduledWakeController`、`WakeScheduleCore`、
`ProactiveNotificationStore`、`AgentSessionStore` 的 origin gate。

---

## 三、融合：DPP 事件常驻（③-1 · P0 旗舰）

**用户场景**：用户给聊天/工单/库存页面开了 DPP 事件同意，退出 Desire 后
页面出现新消息/审批/价格变化；希望事件被记录，并在允许的档位下唤醒一次隐藏实例
处理；敏感动作（发信、提交、下单）不在无人值守时自动执行。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- 事件只来自活标签页注入的 `desire-protocol.js` MutationObserver
  （`UserScripts/desire-protocol.js:377-448`；`WebView.swift:1858-1888`）；
  `desire.emit` 走 SDK 直报（`UserScripts/desire-sdk.js:56-70`）。
- 事件类型 `appear/text-change/compare`（`DPPEventCore.swift:13-79`）；
  3s 防抖 + 单 host 10/60s 限频（`PageEventPolicy.swift:9-13`；
  `PageEventHub.swift:123-144`）；`decisions` 仅内存 200 条（`:32-44,164-173`）。
- PageWatch 离屏 webview **不注入用户脚本**（`PageWatchStore.swift:316-324`），
  因此看不到 DPP 事件；PageWatch 有 12s 观察窗与内容摘要（`:316-381`）。
- Wake 只计算定时任务 + PageWatch 的下一次检查（`WakeScheduleCore.swift:27-54`），
  不包含事件日志。
- **安全性缺口**：事件回合经 `sendMessage` 默认 `.user` 来源
  （`PageEventHub.swift:186`；`AgentSessionStore.swift:1459-1460`），
  绕过后台出站/购买拒绝（`:3587-3624`）；审批无人回答 600s 自动拒绝
  （`UserPromptCenter.swift:11-16`）；per-(host, action) grant 可能自动放行
  之前批准过的危险/出站动作（`AgentSessionStore.swift:5120-5133`）。
- 结论：事件基建 EXISTS；跨退出事件日志/离屏注入/事件级幂等 MISSING；
  无人值守审批策略 PARTIAL。

**设计契约**：
- 新增 `DPPEventJournalCore`（Foundation-only）：
  - 记录 `{id, watchID, host, event, detailJSON(≤2KB), observedAt, fingerprint}`；
    指纹 = host + event + 规范化 detail 的 SHA-256。
  - 游标按 `(watchID, fingerprint, 时间桶)` 去重；保留 7 天/最多 1000 条；
    容量淘汰最旧；损坏文件回退空日志并留诊断。
  - 提供 `append/due/markDelivered/prune/stats`。
- 新增 `DPPEventResidentCore`（Foundation-only）：
  - 输入站点 events 档位（`off/draft/auto`）、事件年龄、站点/动作 grants；
    输出 `recordOnly / queueDraft / runUnattended / drop(reason)`。
  - **事件来源永不视为 `.user`**：无人值守一律 `.background`；即使前台，
    outbound/purchase/danger 仍强制审批，不因 per-site grant 自动放行。
  - 单次唤醒最多处理 5 条、每条独立预算；超时/失败写审计。
- `PageWatchStore`：事件型 watch 在离屏加载时注入 `desire-protocol.js`
  + SDK，等待 8–12s 观察窗，收集 `desireProtocolEvent`/`desire.emit`
  并写 journal；不点击、不提交、不执行 action，除非策略判定。
- `PageEventHub.handleEvent` 同时写 journal（活页面路径），并给事件回合传
  `origin: .background`（或新增 `.event` 映射到 background 工具策略）。
- `WakeScheduleCore` 把“有事件型 watch 且 journal 有待处理”纳入下一次唤醒；
  隐藏实例启动后 `drainJournal()`，按档位处理，跑完退出。
- 桥：`GET /dpp/events/journal?host=&limit=`、`POST /dpp/events/drain`
  （E2E 模拟，不真唤醒）；`GET /dpp/events/recent` 保留。
- 协议文档：`docs/DPP-PROTOCOL.md` 增加“事件常驻契约”（离屏观察窗、日志、
  去重、无人值守审批、绝不自动放行出站）；`tools/dpp-validate.py` 加
  `events` 常驻字段检查。

**实现拆解**：Core ×2 → journal store（文件、原子写）→ PageWatch 注入/观察 →
PageEventHub 接线 → Wake 计算/隐藏实例 drain → 桥/E2E → 协议文档/validator。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 指纹稳定/去重/淘汰/损坏回退；`off/draft/auto` 判定；事件来源永不放行 outbound/purchase；单批上限 |
| 定向 E2E | 本地 fixture 页面启动即 emit → watch 离屏注入 → journal 落盘 → 隐藏实例 drain → 按 auto 跑一回合；重复检查不重复入账；danger action 被拒并通知；`.background` 来源断言 |
| 回归 | 活页面 DPP 事件防抖/限频/决策不变；PageWatch 内容 diff/动作/历史不回归；wake-schedule 既有用例全绿 |
| 安全 | 事件回合不能借 per-site grant 自动发信/下单；审批无人应答不执行；日志不含正文/密码 |

**风险与回退**：离屏注入改变 PageWatch 的页面世界（脚本可能影响页面）——只在
事件型 watch 注入，失败回退纯内容检查；事件风暴——宿主限频 + journal 上限；
重复处理——指纹 + 游标 + 交付标记；隐藏实例无 UI——审批转队列，不假装成功。
回退：关闭站点事件同意即停止注入与 drain。

**依赖**：`PageWatchStore`、`PageEventHub`、`PageEventPolicy`、
`ScheduledWakeController`、`WakeScheduleCore`、`AgentSessionStore` 的 origin gate、
`OutboundCore`/`PurchaseCore`。

---

## 四、替人干活：常驻作业中心（④-1 · P1）

**用户场景**：用户退出再打开，想知道“我不在的时候跑了什么、哪些还在跑、
哪些卡在审批、哪些失败了”；不想翻每个面板找状态。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- `JobsPanel` EXISTS：列表、Interrupted 区、暂停/恢复/重试
  （`JobsPanel.swift:203,315-336`）、详情、菜单栏入口、通知深链
  （`NotificationRouter.swift:120`）；iOS `RemoteJobsView` 只读列表。
- 桥 `/jobs` 已有 `interrupted/resumable` 计数
  （`AutomationServer+Jobs.swift:9-55`）；`/state.resident` 只回显
  登录项/菜单栏/`pausedWhileQuit`（`ResidentModeStore.swift:146-158`）。
- 通知：作业/下载/任务/页面监视都有本地通知，但 held 行只在内存，
  进程退出即丢（`ProactiveNotificationStore.swift:10-11,110-115`）。
- 无统一“离开后摘要”/审批队列 UI；无 job 级“后台继续”开关。
- 结论：作业面板 EXISTS；常驻视图/审批队列/离开后摘要 MISSING。

**设计契约**：
- `JobsPanel` 顶部新增“Away / 常驻”区：
  - `Running in background`（隐藏实例租约/当前步骤）；
  - `Waiting for approval`（作业、工具、预览摘要、批准/拒绝）；
  - `Completed while away`（本次离开期间完成，未读徽标）；
  - `Interrupted`（既有，补原因/是否可续）。
- 菜单栏 `MenuBarQuickEntryController` 显示小徽标/计数；点击打开 JobsPanel；
  通知动作：Open / Retry / Cancel / Approve（批准类只在完整预览可用时出现）。
- 设置 ▸ Background 新增：
  - `Continue after quit` 总开关（默认开；仅 `/Applications` 真正注册）；
  - 分类开关：Commands / Downloads / Agent jobs / DPP events；
  - 诚实文案：睡眠/关机不保证；隐藏实例不弹窗；敏感动作等用户批准。
- 通知持久化：`ProactiveNotificationStore` 的 held/digest 落盘
  （`resident-held.json`），重开补发一次；按 jobID/eventID 去重。
- 桥：`GET /resident/status`（leases/jobs/approvals/lastWake/nextWake）、
  `POST /resident/approvals/{id}`、`GET /resident/away-summary`。
- 可发现性：设置搜索登记 Resident / Job Center / Approvals；What's New
  讲“关掉后继续”的边界；空状态引导。

**实现拆解**：resident status store → JobsPanel Away 区/菜单栏徽标 →
审批队列（复用 pending approval 快照）→ held 通知持久化 → 桥/E2E →
三语/设置搜索。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| 定向 E2E | 起后台作业 → 退出 → 隐藏实例跑完 → 重开 JobsPanel “Completed while away”一条；审批挂起显示卡片，批准后继续；held 通知重开补发一次不重复 |
| UI | 窄窗不竖排；AX label/角色完整；徽标不遮挡标题；面板快照可断言 |
| 回归 | JobsPanel 过滤/详情/取消/重试；通知深链；RemoteJobsView 不回归 |
| 安全 | 审批卡显示工具+目标+参数摘要；不允许“全部批准”绕过 outbound/purchase |

**风险**：常驻状态与真实租约不同步——以 lease/journal 为真相，UI 只读；
通知过多——按 job/事件聚合，不逐工具弹；隐藏实例与前台同时写面板状态——
单属主租约。回退：关闭总开关隐藏 Away 区。

**依赖**：②-1、③-1、⑧-1；`JobsPanel`、`ProactiveNotificationStore`、
`MenuBarQuickEntryController`。

---

## 五、VideoPro：关键帧曲线 + 转场手柄（⑤-1 · P1）

**用户场景**：镜头推拉/淡入淡出已经能打关键帧和选转场，但想在时间线上直接看到
多条属性曲线、复制/粘贴关键帧、对齐节拍；转场想有可拖拽的时长手柄和实时预览，
而不是只在检查器里改数字。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- 关键帧 EXISTS：`TimelineCore.Keyframe` 五属性
  （positionX/Y/scale/rotation/opacity）、8 种 easing、求值/CRUD/trim-split 重基/
  500 帧上限（`TimelineCore.swift:188-341`）；store 编辑
  （`VideoEditorStore.swift:588-670`）；检查器已有属性切换、easing 菜单、
  时间线关键帧道拖拽/删除（`MultiTrackEditorView.swift:2182-2341`）。
- 渲染 EXISTS：`layerSamples` 已把变换/透明度写成 transform/opacity ramp，
  内建与 CI 合成器共用（`VideoEditorStore.swift:2588-2693`）。
- 转场 EXISTS：8 类型（`TimelineCore.swift:617-630`）、同轨相邻片段重叠几何
  （`:648-671`）、类型菜单 + 时长滑杆（`MultiTrackEditorView.swift:896-963`）、
  音频自动交叉淡化（`TimelineCore.swift:1422-1446`）。
- 缺口 PARTIAL：关键帧只有单属性检查器与单行拖拽，**无曲线视图/多属性叠层/
  复制粘贴/吸附**；转场时长由片段重叠推导（`TimelineCore.swift:1400-1417`），
  **时间线上无手柄/预览**；自定义 bezier 需要逐帧求值，当前 30fps 采样后线性
  ramp（`VideoEditorStore.swift:2638-2644`）。
- 0.9.4 规划明确把“关键帧曲线编辑器”留在候补池（`docs/ROADMAP-0.9.4-PLAN.md:39`）。
- 结论：模型/渲染 EXISTS；曲线编辑与转场手柄 MISSING；不改时间线不变量。

**设计契约**：
- 新增 `KeyframeCurveCore`（Foundation-only）：
  - 将选中片段的关键帧按属性分组为曲线点；提供时间/值吸附网格、
    复制/粘贴载荷（含相对时间）、批量删除、属性可见性；
  - **不新增曲线类型**：继续用现有 8 种 easing；曲线视图只做可视化与编辑，
    渲染仍走 `Keyframe.value(at:)`；
  - 相邻关键帧同值时显示平线；越界/重复时间按现有 `setKeyframe` 规则覆盖。
- UI：检查器“曲线”页（仅选中视频/文字片段）显示 5 属性可切换曲线；
  拖动点改值/时间、右键 easing、⌘C/⌘V、删除；时间线关键帧道保留。
- 转场：在相邻片段重叠区画可拖拽手柄（左右边界），拖动等价于现有
  `setCrossDissolve(duration:)` 的钳制规则；悬停显示类型/时长；点击打开类型
  菜单；**不新增独立 Transition 对象**，保持重叠语义。
- 桥/工具：`editVideoPro keyframe` 扩展 `copy/paste/list`（不改变现有
  `add/move/remove/clear`）；`transition` 已存在，state 增加
  `transitionDuration` 只读回显；能力清单/工具描述同步。
- 文档：VideoPro 段补曲线编辑边界（仅编辑，不改渲染模型）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 曲线分组/相对时间复制粘贴/吸附/同值平线/越界钳制；现有 keyframe easing/重基不回归 |
| 定向 E2E | 打 3 个关键帧 → 曲线视图拖动 → 导出抽帧值与 `Keyframe.value` 一致；复制到另一片段；转场手柄拖动后时长/时间线长度符合钳制；undo 一步恢复 |
| 回归 | `video-pro-e2e.py` 关键帧/转场/ducking 全绿；多机位/智能剪辑/导出不回归 |
| UI | 窄窗检查器不竖排；曲线点可命中；AX label 完整 |

**风险与回退**：曲线视图直接改模型可能产生大量 undo——拖动期间 `record:false`
+ 一次 commit；转场手柄移动右片段会改变后续片段位置——沿用现有钳制与拒绝；
自定义 bezier 不在本版，避免逐帧合成器改动。回退：隐藏曲线页，保留现有检查器。

---

## 六、ImagePro：图层效果 + 智能对象（⑥-1/⑥-2 · P1/P2）

### ⑥-1 图层效果补齐与合并修复

**用户场景**：做海报/商品图时给图层加内阴影、颜色叠加、斜面和发光，效果要
随图层变换、被蒙版裁剪、合并/导出后仍在。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- 图层模型 EXISTS：`ImageEditorLayer` 含 visibility/opacity/blend/offset/
  scale/rotation/skew/lock/style/textSpec/adjust/filter/proFilter/mask/group/
  isAdjustment/shapeSpec/fillOpacity/clipping（`ImageEditorTool.swift:212-254`）；
  24 混合模式（`ImageEditorBlend.swift:3-24`）；组是扁平容器，无嵌套/组蒙版/
  组透明度（`ImageEditorDocument.swift:1913-1918`）。
- 图层效果 PARTIAL：`ImageLayerStyle` 只有投影/描边/外发光
  （`ImageEditorTool.swift:105-119`），渲染在 `ImageEditorRaster.styled()`
  （`:1610-1656`）；UI/桥/持久化齐全（`ImageEditorLayersPanel.swift:195-252`、
  `ImageEditorCommands.swift:1948-1965`）。缺内阴影、颜色叠加、斜面、
  多重描边、效果混合；阴影/模糊会被图层位图边界裁剪。
- 已知 bug：`mergeDown` 直接画原始位图，丢失 style 和 mask
  （`ImageEditorDocument.swift:1078-1116`）；PSD 导出把 mask 烘进 RGBA 又写
  channel -2，重导入可能二次遮罩（`ImageEditorDocument.swift:790-794`；
  `PSDWriter.swift:118-121`）。
- 结论：效果骨架 EXISTS；缺失效果/合并/PSD mask 修复 MISSING。

**设计契约**：
- `ImageLayerStyle` 扩展（Codable 向后兼容，旧文件缺键用默认值）：
  `innerShadow`（radius/opacity/offset/color）、`colorOverlay`
  （color/opacity/blend）、`bevel`（size/depth/angle/highlight/shadow）；
  可选 `gradientOverlay` 作为可裁剪项；先不做多重描边/渐变。
- 渲染：`styled()` 先铺颜色叠加，再画斜面/描边/发光/阴影；效果面按
  `radius+offset` 扩边，避免裁剪；输出裁回图层 bounds；样式结果加缓存
  （key = style + bitmap revision），避免 96MP 显示路径每次重算。
- 合并/导出：`mergeDown` 必须走 `preparedBitmap`（style+mask）；PSD 导出
  修正双重遮罩（RGBA 不再预乘 mask，mask 只写 channel -2）。
- 桥/工具：`layer op=style` 扩展新参数与完整 state 回显；`editImage`
  描述同步；能力清单跟上。
- 测试：补 `styled()` 单测（当前 raster 不在 harness，需要把效果几何/缓存
  key 抽成 Foundation-only 的 `LayerEffectCore`，渲染仍走 CoreImage）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 新 style 字段旧文件解码；扩边/裁回；缓存 key；`mergeDown` 保留 style/mask；PSD mask 只写一次 |
| 定向 E2E | 加内阴影/颜色叠加/斜面 → 导出 PNG 像素符合预期；合并后效果不丢；PSD 导出重导入 mask 不二次变暗 |
| 回归 | 现有投影/描边/发光、24 混合、蒙版、PSD 组/蒙版、大图护栏不回归 |
| 性能 | 96MP 显示路径样式缓存命中；连续滑杆一次 undo |

**风险**：CoreImage 效果在超高位图上的内存/耗时——缓存 + 预览降采样；
扩边改变图层 bounds 语义——只扩渲染面，不改文档 bounds；新效果在 PSD
导出中只能烘焙，不能写效果层——文档写明。

### ⑥-2 嵌入光栅智能对象

**用户场景**：放置 logo/截图/产品图后，想之后替换源文件而保留位置、缩放、
蒙版和图层效果；不希望每次替换都重新摆放。

**现状依据（MISSING）**：全仓无 smart/linked/embedded；`place` 直接栅格化成
普通位图（`ImageEditorDocument.swift:1538-1557`）；PSD 导入/导出明确不承诺
（`PSDLayerParser.swift:6-9`；`PSDWriterCore.swift:5-7`）；图层已有非破坏
变换/效果/蒙版（`ImageEditorTool.swift:216-220`；`ImageEditorRaster.swift:312-336`）。

**设计契约**：
- 新增 `LayerSource`（Foundation-only）：`{embeddedPNG: Data?, fileName,
  originalPixelSize, sha256, createdAt}`；不存绝对路径（或只存
  security-scoped bookmark，读失败标 Missing）。
- 图层新增 `isSmartObject`/`source`；放置图片时可选“作为智能对象”；
  “替换内容/重新载入”只换源像素，保留变换/效果/蒙版/混合/不透明度；
  源缺失 → Missing 缩略图 + Relink。
- 大小限制：单对象 ≤50MB（压缩后）、总工程嵌入 ≤500MB；超限回退普通位图
  并提示；导入 PSD 的智能对象仍按普通位图（不解析 SoLd/SoLE）。
- 桥：`layer op=smart`（`replace/reload/relink/status`）；state 回显
  `isSmartObject/sourceName/missing`；UI 图层行徽标 + 双击编辑/替换。
- 文档：ImagePro 段注明“嵌入光栅子集，不是 Photoshop 智能对象”。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | LayerSource 编码/哈希/缺失；替换保留变换/效果/mask；大小上限；旧工程解码 |
| 定向 E2E | 放置 PNG 为智能对象 → 改位置/加效果 → 替换另一张 PNG → 位置/效果/mask 不变；删除源文件 → Missing + Relink 恢复；导出 PNG/PSD 正常 |
| 回归 | 普通放置/图层/PSD 导入导出/撤销不回归 |
| 安全 | 不读取任意路径；嵌入数据不进日志/同步明文；超限回退 |

**风险**：工程文件膨胀——压缩 + 上限；替换后像素尺寸不同——按原变换缩放，
显示比例变化；PSD 语义不承诺——导出烘焙并说明；内存——替换时释放旧位图。

---

## 七、办公：DOCX 修订/批注与 PDF 注释（⑦-1/⑦-2 · P1）

### ⑦-1 DOCX 修订/批注

**用户场景**：收到带修订和批注的合同/方案，想在不离开 Desire 的情况下看清
谁改了什么、接受/拒绝修订，并看到批注锚点；不希望编辑器悄悄跳过或改坏修订文本。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- 段落/单元格编辑 EXISTS：`DocxParagraphCore.swift:22-44` 正则解析
  `w:p/w:t`，只保留首个 run 格式（`:48-91`）；写回 `.bak` + `unzip -t`
  + 原子替换（`DocxTextPatcher.swift:92-153`）。
- 修订 PARTIAL：含 `<w:ins `/`<w:del ` 的整段/单元格只读，理由
  “tracked changes”（`DocxParagraphCore.swift:36-40`；
  `DocxTableCore.swift:61-71`）；无 accept/reject、无 `w:delText`、
  无 author/date/id。
- 批注 PARTIAL：`readDocument` 经 Rust 提取器读 `comments.xml` 的
  author+text（`crates/ext/extract/src/lib.rs:945-975`；
  `BrowserToolProvider+DOMTools.swift:3661-3668`）；无 ID/锚点/日期；
  正文 `w:commentRangeStart/End` 未检测，段落仍可编辑，锚点会漂移。
- 表格结构编辑不拒绝含修订的表（`DocxTableEditCore.swift:45-50`），
  克隆行不剥离 `w:ins/w:del`（`:198-212`），可能产生孤儿批注。
- 文档已写明“不写修订/批注”（`docs/OFFICE-SUPPORT.md:9,35-37`）。
- 结论：读取骨架 EXISTS；修订元数据/接受拒绝/批注锚点 MISSING；
  表格修订安全边界 PARTIAL。

**设计契约**：
- 新增 `DocxRevisionCore`（Foundation-only）：
  - 解析 `w:ins/w:del` 的 `w:id/w:author/w:date` 与 runs（`w:t`/`w:delText`），
    输出 `Revision{id,kind,author,date,text,paragraphIndex,runRange}`。
  - `accept`：`w:ins` 解包为普通 run，`w:del` 删除；`reject`：`w:ins` 删除，
    `w:del` 转回 `w:t`。只支持**非嵌套、非表格属性、单段落内**的简单修订；
    嵌套/混合/域/控件 → 整段拒绝并给原因。
  - 批注解析：`comments.xml` 的 id/author/date/text + 正文
    `commentRangeStart/End/commentReference` 锚点；**只读展示**，
    不新增/回复/删除（写批注留候补）。
- `DocxParagraphCore` 暴露 `revisions/comments` 元数据；含批注锚点的段落
  仍可编辑，但编辑后重新校验锚点，无法保持则拒绝并提示。
- `DocxTableEditCore` 对含修订的表拒绝结构编辑（新增 `hasTrackedChanges`）；
  克隆行剥离 `w:ins/w:del` 与批注 ID。
- 新命令/桥/工具：`editDocument docxRevisions`（`list/accept/reject`，
  `ids` 或 `all`），`GET /documents/docx/revisions`、
  `POST /documents/docx/revisions`；写前 `.bak`、写后 `unzip -t`、
  未编辑 part 字节保留。
- UI：文档编辑器段落行显示修订徽标/作者/时间；菜单“接受/拒绝此段/全部”；
  批注列表只读并可跳转锚点。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 解析 author/date/text；accept/reject 简单 ins/del；嵌套/表格/域拒绝；批注锚点往返；损坏 XML 不崩 |
| 定向 E2E | 构造 `w:ins/w:del` + comments fixture → 列表 → accept all 后 `w:ins` 消失、文本保留；reject 后恢复原文；`.bak`/`unzip -t`；批注锚点仍可定位 |
| 回归 | 段落/页眉页脚/表格单元格编辑不回归；表格结构编辑对无修订表行为不变；DOCX parts 端点兼容 |
| 安全 | 不新增/删除批注；不编辑含复杂修订的段落；写失败不破坏原文件 |

**风险**：正则 XML 改写对命名空间前缀/嵌套敏感——先把 fixture 做全；
接受/拒绝会改变 run 结构，可能丢格式——保留首个 run 的 `rPr`，其余尽力；
批注锚点漂移——编辑前后校验，不能保持就拒绝。回退：只读模式（本版之前行为）。

---

### ⑦-2 PDF 注释/flatten

**用户场景**：审阅 PDF 时补荧光笔/墨迹批注，改颜色和备注；交付前把注释
“烧”进一份副本，收件人不需要 PDF 阅读器的注释面板。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- 注释 CRUD PARTIAL：高亮/下划线、便签、箭头/线、矩形的新建
  （`PDFWorkbenchModel.swift:390-448`）、列表（`:451-459`）、删除
  （`:462-466`）；侧栏只支持跳转/摘录/删除（`PDFViewerView.swift:758-797`）。
- 缺墨迹（`PDFAnnotation(.ink)`）、注释文本/颜色/位置编辑、作者/日期/回复。
- flatten MISSING：全仓无 PDF flatten；`PDFToolEngine` 只合并/拆分/旋转/导出
  （`Features/Tools/PDFToolEngine.swift:8-12`），`PDFRasterizer` 整页栅格化
  （`Features/Tools/PDFRasterizer.swift:4-7`）。
- 表单：`PDFWorkbenchModel` 读写 + `PDFFormBulkCore` 批量；保存 UI 另存
  （`:598-608`），桥 `save=true` 原地写**无 `.bak`**
  （`AutomationServer.swift:8743-8748`）——本版一并修正。
- 结论：注释编辑 PARTIAL；flatten MISSING；表单 flatten/签名明确不做。

**设计契约**：
- 新增 `PDFAnnotationCore`（Foundation-only）：注释模型
  `{id,page,type,rect,color,contents,author,modified}`、颜色/文本校验、
  墨迹点集简化/边界、flatten 计划（页序/跳过 widget/link）。
- `PDFWorkbenchModel`：
  - 新增墨迹工具（`PDFAnnotation(.ink)`，路径点采样 + 最小距离）；
  - 选中注释可改颜色/备注/位置（移动后更新 bounds）；
  - 保存前若源文件是临时下载 → 仍另存；桥 `save=true` 先写 `.pdf.bak`。
- flatten：只做**注释 flatten 副本**——新建 PDF，逐页把页面内容与
  非 widget 注释绘制到新页（`PDFPage.draw` + `PDFAnnotation.draw`），
  保留页尺寸/旋转；不 flatten 表单字段、不 flatten 签名、不保留
  可编辑注释/链接；输出文件名 `<name>-flattened.pdf`，不覆盖源文件；
  如 PDFKit 绘制不保真，回退“栅格化副本”并在 UI/文件名明示。
- UI：注释工具补充墨迹/颜色/备注；菜单“导出注释副本…”；flatten 前确认
  “文本将不再可搜索/可编辑注释会丢失”。
- 桥：`GET/POST /pdf/annotations`（list/update/addInk/delete）、
  `POST /pdf/flatten`（`output` 必填；`confirm:true`）。
- 文档：`docs/OFFICE-SUPPORT.md` 更新 PDF 注释/flatten 边界。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 墨迹点简化/边界；颜色/文本校验；flatten 计划跳过 widget/link；输出路径校验 |
| 定向 E2E | 打开 fixture → 加高亮/墨迹 → 改颜色/备注 → 保存副本 → 重开断言；flatten 副本页数/尺寸一致，注释在页面上但注释对象为 0；源文件不变；桥 save 产生 `.bak` |
| 回归 | 表单读写/批量、页面旋转/删除/抽取、摘录、另存不回归；加密/损坏 PDF 明确报错 |
| 安全 | 不覆盖源文件；不 flatten 表单/签名；不宣称文本可搜索 |

**风险**：PDFKit 注释绘制在部分生成器上不一致——fixture 覆盖多类型；
flatten 后文本层丢失——UI 明确告知；加密 PDF 拒绝；性能大文档分页处理。

---

## 八、可靠性：检查点 + 租约 + 幂等（⑧-1 · P0）

**用户场景**：进程崩溃/强杀/断电后，已经完成的步骤不丢、不重复执行副作用；
同一作业不会被前台和隐藏实例同时跑。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- `TurnCheckpointCore` 只持久化 `turnActive`/pending tool call，恢复只回放
  只读调用（`TurnCheckpointCore.swift:14-37`；
  `AgentSessionStore.swift:1528-1560`）。
- `JobRecord.interrupted/resumable` 已有（`JobRecord.swift:144-147`）；
  `recoverInterrupted` 把所有 active job 标 failed
  （`BackgroundCommandStore.swift:620-634`）。
- 调度器 `lastFiredAt` 在 delivery 之后保存（`AgentScheduler.swift:1338,1352`），
  崩溃窗口会重复触发；`/jobs/run` 无幂等键
  （`AutomationServer+Jobs.swift:87-115`）；`retry` 仅拒绝“仍在跑”
  （`BackgroundCommandStore.swift:470-476`）。
- 通知 held 行只在内存（`ProactiveNotificationStore.swift:10-11,110-115`）。
- 结论：检查点/中断语义 PARTIAL；租约/幂等键/崩溃注入 MISSING。

**设计契约**：
- 新增 `JobCheckpointCore`（Foundation-only）：
  - 版本化 schema `{version, jobID, kind, phase, completedSteps,
    pendingCall, results, artifacts, budgetUsed, updatedAt}`；
  - 原子写（tmp+rename）、大小上限（如 2MB/作业）、校验和；
  - 旧版本/损坏 → 回退最近 completed，不自动重放 `started`。
- 新增 `SideEffectLedgerCore`（Foundation-only）：
  - 记录 `callID/tool/argsHash/status/at`；`completed` 去重，
    `started` 未完成 → `unknown` 等待人工确认；
  - 只对白名单工具启用；`sendEmail`/购买/DPP outbound 永不在恢复时自动重试。
- 新增 `ResidentLeaseCore`（Foundation-only）：心跳/过期/抢占/双属主拒绝；
  隐藏实例与前台共用。
- 幂等：`/jobs/run` 与 `/jobs/retry` 接受 `idempotencyKey`（或缺省由
  spec 哈希生成）；同键返回已有 job，不新建；调度器在 delivery **前**
  写 `lastFiredAt` + run 记录 `scheduledFor`，崩溃后按已记录状态补一次。
- 通知：held/digest 持久化，按 jobID/eventID 去重；退出不丢。
- 崩溃注入测试：在工具执行前/后、检查点写前/后、租约续期前 SIGKILL，
  重启断言不重复副作用。
- 文档：`docs/ARCHITECTURE.md` 增加常驻作业状态机/租约/检查点一节。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | schema 版本/损坏回退/大小上限；账本去重/unknown；租约过期/抢占/双属主；幂等键同键同 job |
| 定向 E2E | kill -9 在工具前/后 → 重启状态正确；重复 `/jobs/run` 同键只创建一个；两个实例竞争只一个执行；held 通知只补发一次 |
| 回归 | 既有 JobResume/JobWatch/调度补跑/下载暂停恢复不回归 |
| 安全 | 检查点不含密钥/完整正文；账本 argsHash 不存敏感原文；unknown 不自动执行 |

**风险**：检查点写频率/磁盘——每工具一次、上限、异步写但退出前 flush；
unknown 语义复杂——UI 明确列出待确认；幂等键冲突——返回已有 job 并提示。
回退：关闭常驻即只用现有中断/手动 Resume。

---

## 九、可发现性（贯穿）

- 设置搜索登记：Resident、Job Center、Approvals、Download Residency、
  Video Keyframe Curves、Image Layer Effects/Smart Objects、
  DOCX Revisions、PDF Annotations/Flatten。
- What's New ≥4 条：关掉后继续、DPP 事件常驻、视频曲线/转场、办公修订/PDF 注释。
- Onboarding/设置文案：明确“什么会在退出后继续、什么不会”（睡眠/关机、
  WebKit 下载、敏感动作审批）。
- 三语（en/zh-Hans/zh-Hant）完整；AX label/角色；窄窗不竖排。
- 文档：ARCHITECTURE/BRIDGE/DPP-PROTOCOL/OFFICE-SUPPORT 同步；
  CHANGELOG Unreleased。

---

## 可选轨道

- **⑩ DPP**：更新 `DPP-PROTOCOL.md` 事件常驻契约 + `tools/dpp-validate.py`
  检查；不加新适配器。与 ③-1 同一项，不重复计数。
- **⑪ Website**：发版日清单（版本/下载/SHASUMS/What's New/sitemap/IndexNow）
  + 常驻边界说明（退出后继续什么、不继续什么）；不新建营销页。
- **⑫ Rust**：本版不新增 crate/提取器。常驻/下载复用现有 `desire-tools`
  sidecar 与 checkpoint；办公星标解析在 Swift，避免重复实现。

---

## 统一验证矩阵

| 闸门 | 内容 | 通过标准 |
|---|---|---|
| harness | 新增 `ResidentJobCore`/`ResidentLeaseCore`/`JobCheckpointCore`/`SideEffectLedgerCore`/`DPPEventJournalCore`/`DPPEventResidentCore`/`DownloadResidencyCore`/`KeyframeCurveCore`/`LayerEffectCore`/`LayerSourceCore`/`DocxRevisionCore`/`PDFAnnotationCore` | 全绿；旧用例不回归；预计 +180–260 条 |
| 定向 E2E | 长作业退出/续跑/审批；下载跨退出；DPP 离屏事件；Video 曲线/转场；Image 效果/智能对象；DOCX 修订；PDF 注释/flatten | 每项独立脚本；不真实发信/下单/写用户文件 |
| 桥/路由 | `/resident/*`、`/dpp/events/journal|drain`、`/downloads/residency`、`/documents/docx/revisions`、`/pdf/annotations|flatten` | `ep()` + `check-routes` 一致；无发送旁路 |
| 工具 | `editVideoPro keyframe copy/paste`、`editImage layer style/smart`、`editDocument docxRevisions`、`editTimeline` 状态字段 | toolDefs ↔ 提示词索引 ↔ 桥零差异 |
| UI | JobsPanel Away 区、菜单栏徽标、设置开关、四个编辑器入口 | 三语；AX；SettingsSearch；窄窗不竖排 |
| 旧数据 | 旧 `.dtl`/`.desimage`/`.docx`/PDF/JobRecord/PageWatch/outbound | 可读/不崩；不重写未编辑内容 |
| 安全 | 事件/后台 origin 不能自动出站；未知副作用不重试；flatten 不碰签名/表单；下载不覆盖 | 逐条断言 |
| 构建 | Debug clean build 零警告；Release 发版时 | `xcodebuild ... clean build \| grep warning:` 为空 |
| 回归 | 0.9.12 出站、0.9.11 购买、0.9.9 唤醒、0.9.8 恢复、Video/Image/Office 既有套件 | 相关定向套件全绿；190 仅在发版前跑一次 |

---

## 批次与依赖

1. **批 A（纯逻辑）**：ResidentJob/Lease/Checkpoint/SideEffect、DPPEventJournal/
   Resident、DownloadResidency、KeyframeCurve、LayerEffect/LayerSource、
   DocxRevision、PDFAnnotation + harness。
2. **批 B（常驻主链）**：TurnCheckpoint v2 → BackgroundAgentRunner spec/审批队列
   → 退出 handoff + wake 续跑 + 隐藏实例退出 → 下载后台会话。
3. **批 C（DPP 事件）**：PageWatch 离屏注入 → journal → drain → origin safety。
4. **批 D（编辑器）**：Video 曲线/手柄 → Image 效果/智能对象 → DOCX 修订/批注
   → PDF 墨迹/flatten。
5. **批 E（UI/文档）**：JobsPanel Away 区/菜单栏/设置/通知/三语/What's New/
   ARCHITECTURE/BRIDGE/DPP/OFFICE/CHANGELOG。

**依赖**：A 先于 B/C/D；B 的 ② 与 ⑧ 共用检查点/租约；④ 依赖 B/C 的状态；
③ 依赖 ⑧ 的 origin/幂等；⑤/⑥/⑦ 相对独立。

---

## 开放问题（建议默认值）

1. **交互回合退出后续跑**：建议**不自动续**，下次启动显示“继续上次回合”卡片；
   只有定时/事件/后台作业自动续。是否接受？
2. **下载范围**：建议只承诺直连 HTTP(S) 后台会话；WebKit 行明确“重新打开页面
   后可继续”，不假装跨退出。是否接受？
3. **审批无人值守**：建议不再等 600s，直接转“待批准”队列并通知；隐藏实例
   不自动批准任何敏感动作。是否接受？
4. **DPP 事件观察窗**：建议 8–12s、单次最多 5 条、7 天/1000 条日志；
   只在显式开启事件同意的站点注入。是否接受？
5. **Video 曲线**：建议只做视图/编辑/复制粘贴/吸附，继续用现有 8 种 easing，
   不做自定义 bezier。是否接受？
6. **Image 智能对象**：建议只做嵌入 PNG + 替换/重载，不做链接文件/PSD SoLd；
   单对象 50MB/工程 500MB 上限。是否接受？
7. **DOCX 批注**：建议 v1 批注只读（作者/日期/锚点），修订可接受/拒绝；
   新增/回复批注留候补。是否接受？
8. **PDF flatten**：建议只 flatten 非 widget 注释到新副本；优先矢量绘制，
   不保真时回退栅格化并明示；表单/签名不碰。是否接受？
9. **可选轨**：建议 DPP + Website 各 1 项，Rust 0 项。是否接受？
10. **发版闸门**：本版改 Agent/浏览器运行路径，发版前跑一次 190 全量；
    是否接受？

---

## 已验证 backlog（不进本版）

- 签名/公证、Passkeys、扩展商店/nativeMessaging、Web Push、DRM、Windows/Linux、
  完整 iOS 浏览器。
- SMTP/第三方邮件 API、定时直发、撤回、模板、通讯录补全。
- DOCX 批注新增/回复/删除、嵌套修订、表格结构修订、样式主题重算。
- PDF 表单 flatten、数字签名/证书、XFA、OCR 字段识别、注释回复。
- Video 自定义 bezier、逐帧运动模糊、节点合成、转场遮罩/不同轨转场。
- Image 链接智能对象、PSD SoLd/SoLE/图层效果写回、嵌套组/组蒙版/组混合。
- 独立后台 daemon/XPC、睡眠/关机期间准时执行、跨设备任务接力。
- 通用页面 click 回滚、跨源 iframe、第一方 Gmail/Slack/Notion 连接器。
- Rust 新提取器（本版不新增）。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- 定向 E2E：
- clean build：
- 190/agent-eval/perf（如跑）：
- 未跑项与原因：
- 裁剪项与原因：
