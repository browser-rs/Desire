# v0.9.31 规划稿（2026-12-16）—— 解释得清 · 等得明白 · 恢复得住

> **状态**：**已发版**（2026-12-17，tag `v0.9.31` → `a37d4652` / 构建 **672**，本地双架构稳定签名；闸门回执 `f2414e4b`，见文末发版记录）。**分支**：`feat/v0.9.31` 实施，`release/v0.9.31` 冻结并推 tag，已 ff 合回 main 并推送。
> **基线**：v0.9.30 已发版（tag `v0.9.30` → `1e235233` / 构建 **671**）；规划基线 `main` / `5381c4c8`。
> **主题**：① 权限决定解释（A-01，P0 旗舰）；② 工作流失败分类与业务终态（F-02，P0）；③ 未知副作用恢复指引（W-02，P1）；④ 下载恢复状态说明（B-02，P1）；⑤ XLSX 公式缓存/重算状态诚实（O-02，P1 小项）。
> **参考分析**：[Agent 分析](ANALYSIS-AGENT-2026-12-16.md) A-01、[Fusion 分析](ANALYSIS-FUSION-2026-12-16.md) F-02、[Automation 分析](ANALYSIS-AUTOMATION-2026-12-16.md) W-02、[Browser 分析](ANALYSIS-BROWSER-2026-12-16.md) B-02、[Office 分析](ANALYSIS-OFFICE-2026-12-16.md) O-02；[后续候补池](ROADMAP-BACKLOG.md)「主题方向 A：解释与恢复」；[跨模块分析](IMPROVEMENT-ANALYSIS-2026-12-16.md) R2/R5/R8。本稿取项前已按当前 `main` grep/读码复核，原始分析结论不改写。
> **交付清单（实际已运行）**：`approval-explain` **13/13**、`workflow-failure` **12/12**、`resident-unknown-recovery` **13/13**、`download-recovery` **14/14**、`xlsx-formula-status` **13/13**；均已在 `tests/targeted.json` 登记，实际结果与五维证据见 §10.1。
> **最终闸门**：`scripts/release-gates.sh 0.9.31` 回执 `f2414e4b`（Release 增量构建零警告 + 冒烟 **48/48**；harness/190/agentEval/perf 默认 skipped）；`release.sh` 自带 `tests/run.sh` **8001/0**、What's New/本地化/路由/约定与 `scripts/check-rust.sh` 全过；`release-local.sh` 双架构 Release 0 警告、稳定签名、上传与 digest/解包/签名校验通过，详见文末发版记录。
> **范围守卫**：五项都是"把已有机制解释清楚/补最小缺口/保留安全边界"，不新增大引擎、不改审批优先级/不自动放权、不自动重放 unknown、不重写下载/回合/分支/Reader 架构、不新增同步域、不重开 App Sandbox、不触碰安装版。容量不足的固定裁剪顺序：O-02（最小）→ B-02 → W-02；A-01/F-02 为主线不可半项。
> **不做**：表达式 DSL/断点续跑；持久 Webhook 投递/幂等键；Studio 动作试跑；HDR/RAW/自由画布/50k 公式引擎；全量记忆/压缩重写；新 Agent 工具或新同步域。

## 1. ① A-01 权限决定解释（P0 旗舰 · theme ② Agent）

**用户场景**：用户在能力页把某工具设为 Allow / 在本站 Allow，下一次执行仍弹出确认；需要知道"是哪条规则/哪个守卫"决定了结果，而不是猜设置没保存。旧历史记录也要诚实显示没有保存依据。

**现状依据（PARTIAL）**：`ApprovalPolicy.effectiveRule`（`Features/Agent/ApprovalPolicy.swift:64`）统一站点/全局匹配；`ApprovalPolicyStore.recordHistory`（`:138`）只存自由文本 `decision/source`；`ApprovalHistoryEntry`（`ApprovalHistoryEntry.swift:4`）无原因码；`AgentSessionStore.gate`（`AgentSessionStore.swift:5854`）已有完整分支与真实 resolver，`requestApproval`（`:6131`）挂起审批但 `PendingToolApproval`/`PendingApprovalSnapshot` 没有结构化原因；`ToolApprovalBar` 与能力页 `approvalHistorySection`（`AgentCapabilitiesView.swift:640`）只展示文本。不能从"当前策略"重建历史解释。

**设计契约**：
- 新增 Foundation-only `ApprovalDecisionCore`（进 harness）：`Outcome(allowed|denied|needsConfirmation)`、稳定 `ReasonCode` 枚举与 `Explanation(outcome, reasonCodes[], effectiveMode, policyScope(site|global), policyDecision(allow|deny))`；`make(...)` 去重并按固定顺序排序；未知/未来原因码解码时忽略但保留状态可读。
- 在真实 `gate` 分支生成快照：分支执行时的 `siteHost`、`effectiveRule`、`ToolGateCore.mode` 组合写入 `explanation`；不得让 UI 重算策略。至少覆盖：hook 拒绝、注入污点、跨回合污点、购买/破坏性强制确认、full access、只读、站点/全局 deny、恢复授权/拒绝、批量放行、DPP 站点拒绝/放行、站点 auto-operate、autoEdit/guard review、runCommand 二进制白名单、工具 whitelist、站点/全局 allow、危险级/强制确认/默认询问。站点 allow + forceConfirm 同时记录"站点规则允许 + 强制确认"；站点 deny 覆盖全局 allow 记录实际 deny 原因。
- 持久化：`ApprovalHistoryEntry` 加 Optional `explanation`（手写 `decodeIfPresent` 兼容旧记录，旧记录 `nil`）；`PendingToolApproval` / `PendingApprovalSnapshot` 加 Optional `explanation`；不保存参数正文/网页内容/敏感值。`ApprovalPolicyStore.recordHistory` 新增可选 `explanation`，所有审批/挂起路径传入真实快照；UI 解析/历史重开回显路径复用。
- UI：`ToolApprovalBar` 增加"决定依据"区（逐条本地化原因，`approval.decision.reasons`），旧恢复快照无原因时显示缺失说明；能力页历史行显示原因摘要，旧行显示"No decision reasons saved for this history entry."；不提供一键解除上层守卫/扩权按钮。显示顺序固定且不泄漏秘密。
- 桥：`GET /approvals/history` 每行新增 `explanation`（outcome/reasonCodes/effectiveMode/policyScope/policyDecision），旧记录 `null`；`/agent/approvals` 待批行加 `explanation`；`/approvals/simulate` 仍走真实 `gate`（可验证）。快照 `approvalreasons` 可拍。
- 错误/回退：规则解析/审批结果不变；只加只读解释，删掉 UI/桥字段不影响策略与历史旧记录。

**验收矩阵**：核心真值表（site allow+forceConfirm、site deny 压全局 allow、危险级、污点、guard review、恢复/批量/白名单）、旧历史 JSON 缺字段解码、pending 快照往返；E2E `/approvals/policy/mode` allow/deny/ask + `/approvals/simulate` + `/approvals/history`/`/agent/approvals` 断言 `explanation` 实际分支、旧历史缺省、敏感值不出现、UI 离屏快照与三语文案。

**风险与回退**：分支多易漏传——用 Core 统一构造 + 明确默认 nil；不改变任何 `gate` 判断顺序；任何 E2E 失败先核对 resolver 与快照是否同源。量大不可裁剪到只改 Core（必须有真实接线+UI+bridge）。

## 2. ② F-02 工作流失败分类与业务终态（P0 · theme ③ Fusion）

**用户场景**：工作流已点击提交但成功信号没出现，作者需要知道是没找到按钮、多个同名按钮、页面跳转登录、断言失败、超时，还是动作可能已发生但结果未知；不能因为一次超时又自动重点击。

**现状依据（PARTIAL）**：`WorkflowPlayer.StepResult`（`WorkflowPlayer.swift:27`）只有 `ok/message/assertionType/attempts`；`run`（`:61`）与 `performStepWithRetry`（`:192`）把失败写成自由文本；`WorkflowRunStep`（`Workflow.swift:255`）无分类/副作用标记；`perform`（`:237`）的 `click/input/select` 脚本对 `text:`/CSS 取第一个匹配且不报告多匹配；`WorkflowAssertCore` 只判定断言；运行面板/历史仅显示 message；重试循环对所有失败一律重试。

**设计契约**：
- 新增 Foundation-only `WorkflowFailureCore`（进 harness）：`FailureCode` = `invalid-input|precondition-unmet|target-not-found|ambiguous-target|navigation-failed|assertion-failed|timed-out|outcome-unknown|cancelled`；`Classification(code, pageActionAttempted, outcomeKnown, retryable)`。分类规则：输入/参数/vars/无交互窗口 → invalid-input/precondition-unmet；目标不存在 → target-not-found；选择器/文本匹配到多个可见候选 → ambiguous-target；导航/切换标签失败 → navigation-failed；断言/if 条件失败 → assertion-failed；等待/加载超时 → timed-out；动作脚本在可能已派发后失败（JS error/click failed）或动作已发生但后续无法确认 → outcome-unknown；取消 → cancelled。`pageActionAttempted` 表示当前步骤是否可能已产生副作用；`outcomeKnown=false` 至少覆盖 outcome-unknown 及"已有页面动作 + 后续超时/断言未确认"；`retryable` 对未派发动作/可安全读取步骤为真，对可能已派发动作的失败为假。
- 播放器接线：`StepResult` 在失败时生成 `classification`；`WorkflowRunStep` 加 Optional 字段（`failureCode`, `pageActionAttempted`, `outcomeKnown`, `retryable`，旧 JSON 可读）；`performStepWithRetry` 读取分类：只对 `retryable && !pageActionAttempted` 失败继续重试；可能已派发页面动作的失败不自动重点击；`outcome-unknown` 保留"已可能产生副作用"含义。该分类不改变成功路径/脚本语义；`click`/`input`/`select` 目标解析改为显式返回多匹配（不猜点）；旧唯一目标行为保持。
- 作者可见结果：运行结果与历史对失败步骤显示本地化分类标签、原始 message、安全重试建议/outcome 未确认警示（如"A page action already ran — verify the outcome before retrying"）；不显示输入值；加 AX 标识 `workflow.run.failure.code` / `workflow.history.failure.code`。作者可在步骤编辑器对只读步骤设 retry；重试受上述限制；不新增模型工具名。
- 持久化/桥：`WorkflowRunRecord`/`WorkflowRunStep` 增加可选字段兼容旧历史；`GET /workflow/runs` 与 `/workflow/list` 摘要带分类；`/workflow/run` 返回结果含 classification；离线/定时/Webhook 路径同播放器。
- 回退：旧 message 仍保留；分类/字段 Optional，旧历史可读；若新分类误判先修正 Core 映射，不削弱 unknown 不自动重点击规则。

**验收矩阵**：纯逻辑分类全码表与新旧 JSON；假站点触发元素缺失、两个同名按钮、登录重定向、等待超时、点击后断言失败/成功信号迟到；断言失败前已有页面动作时 `outcomeKnown=false` 且不自动重试；坏输入零导航/零页面动作；运行历史/桥字段核对。

## 3. ③ W-02 未知副作用恢复指引（P1 · theme ④ Automation）

**用户场景**：后台作业在"工具调用 started"后进程退出/中断，重启后用户需要看到哪个作业/工具/参数摘要处于 unknown、为什么不能自动重试，并明确选择"已完成，继续后续"/"未完成，允许重试"/"取消此任务"；不能自动重放未知外部动作。

**现状依据（PARTIAL）**：`SideEffectLedgerCore`（`SideEffectLedgerCore.swift:8/47/83/102`）已有 started→unknown 对账与 `needsConfirmation`；`JobCheckpointCore`（`JobCheckpointCore.swift:155/174`）标 `.unknown`；`ResidentJobCore.resumeDecision`（`ResidentJobCore.swift:87`）对 unknown 返回 `needsUserResume`；`BackgroundAgentRunner` 记录 started/completed ledger；`ResidentJobStore` 持久化 ledger/checkpoint。但 `/resident/status` 只给计数/摘要，`JobsPanel` resident 段只有标题/阶段，没有按条目的恢复指引与显式人工核对动作，也没有审计动作记录。

**设计契约**：
- 新增 Foundation-only `UnknownRecoveryCore`（进 harness）：从 `SideEffectLedgerEntry`（unknown/started 且未解决）+ `JobCheckpoint`（phase unknown/needsApproval 带 pendingCall，含缺失 ledger 时的合成条目）+ `ResidentJobSpec` 生成 `RecoveryItem`（callID/jobID/title/tool/argsDigest/status/updatedAt/reason/guidance），按时间新→旧；`Action = completed|retry|cancel`；`resolve` 返回新 ledger + 新 checkpoint + 审计字段；严格规则：
  - `completed`：ledger→completed 并写 resolution（action/source/resolvedAt），匹配 checkpoint 标记 call 完成、清 pendingCall、phase→interrupted（后续由既有 resume 机制/用户恢复继续，不自动重置历史）；
  - `retry`：仅当用户显式选择：ledger→failed（下次 verdict=run 允许重试），checkpoint 清 pendingCall、phase→interrupted；不自动启动/不重复外部调用；
  - `cancel`：ledger→failed + resolution cancel，checkpoint→failed（reason=user cancelled after unknown）；spec 保留供审计但不可自动续；
  - 未解决前所有 unknown/started 仍禁止自动执行，重复/非法 callID/动作拒绝且零写；resolution 字段 Optional 手写 decodeIfPresent 保留旧 ledger 解码。
- Store/桥：`ResidentJobStore` 新增按 Core 计算的 unknown items 查询与 `resolveUnknown(callID:action:source:)` 原子更新 ledger/checkpoints 并持久化；`ResidentJobCoordinator` 暴露 `unknownRecovery` 摘要；`GET /resident/status` 与 `/resident/away-summary` 新增脱敏 `unknownSideEffects` 行（不含参数原文/秘密）；新增 `POST /resident/unknown/resolve`（`callID/action/jobID?/source?`）；DEBUG 仅自动化 `POST /resident/unknown/simulate` 造未知条目供 E2E（不进 Agent 工具）。
- UI：JobsPanel resident 段新增「Unknown side effects — check before retrying」区，显示标题/工具/摘要/时间/原因与三个显式按钮（Completed / Allow Retry / Cancel），AX id `jobs.unknown.completed|retry|cancel.<callID>`；说明不会自动重放；空/加载/失败提示三语，动作后刷新。
- 验证与边界：纯逻辑真值表、旧 JSON 兼容、重复/非法动作零部分写、completed/retry/cancel 转换、ledger 审计无敏感参数、桥/UI 隐藏参数；不承诺外部副作用可撤销（cancel 只停后续/不再恢复），不改变 unknown 自动禁止重放规则。

**验收矩阵**：核心状态迁移/去重/迟到 checkpoint/合成缺 ledger；种子 unknown → `/resident/status` 有 items → 非法动作拒绝 → completed 后 ledger/checkpoint/items 正确；retry 后 ledger failed 且仍不自动运行；cancel 终态；脱敏；离屏快照 `residentunknown`。

## 4. ④ B-02 下载恢复状态说明（P1 · theme ① Browser）

**用户场景**：用户暂停大文件后立刻恢复、重启再恢复；需要分辨"等并发名额/等时段窗口/正在保存断点/断点未到，恢复请求已登记/暂停（可续传）/只能从头重下/正在传输/失败"，而不是一律显示"正在下载"或假装已续传。

**现状依据（PARTIAL）**：`DownloadItem`（`DownloadItem.swift:7`）已有 state/isPaused/isQueued/resumeData/resumeUnavailable/portableResume/engine/rustCheckpoint；`DownloadStore` 维护 `pendingResumeIDs`（`:94`）、`pause/resume/performResume/restartFromSource/storeResumeData`（`:406/:423/:461/:506/:1706`）；`DownloadPanel.statusLine`（`DownloadPanel.swift:907`）仅按四态+isPaused 拼文案；`restartFromSource` 目前删除行并新建下载 ID；`/downloads` 只回 state/paused/queued/bytes/total。没有统一恢复状态/保字节/重启后续传语义，UI 与桥需同源。

**设计契约**：
- 新增 Foundation-only `DownloadRecoveryCore`（进 harness）：输入 `Facts(state,isPaused,isQueued,isWaitingForWindow,hasResumeData,resumeUnavailable,hasRustCheckpoint,portableResume,engine,downloadedBytes,hasPendingResumeRequest,hasResumeAction,hasActiveTask)` → `RecoveryState(phase, keepsPartialBytes, resumableAfterRestart, canResume)`。阶段：`queued|waiting-window|transferring|pause-requested|checkpoint-pending|paused-resumable|paused-session-only|paused-restart-required|resume-requested|completed|failed`。规则：排队/窗口优先；暂停且 resumePending→resume-requested（等待 checkpoint，不显示正在传输）；暂停且无断点/resumeUnavailable→paused-restart-required（说明恢复会从头开始且不保留已下字节）；URLSession/WebKit 断点到→paused-resumable/paused-session-only（后者提示重启后需重下）；Rust checkpoint→paused-resumable（portable）；暂停后断点未到→checkpoint-pending（保存断点中）；活动传输→transferring；完成/失败明确；`keepsPartialBytes`/`resumableAfterRestart` 与阶段一致。未知/不一致字段按保守语义（不宣称可续传）。
- Store 接线：`pendingResumeIDs` 改 `@Published private(set)` 供 UI 即时重绘；`recoveryState(for:)` 生成 Facts（含 activeTasks/resumeAction 状态）；取消/删除原子清 pending 意图（迟到 checkpoint 不得复活）；`restartFromSource` 改为**同一下载 ID** 重置断点/进度/partial 后重挂传输入口（保留文件名/来源/隐私标记），失败才标 failed；恢复请求只登记一次，暂停/恢复以最后有效意图为准。保留现有 Rust/URLSession/WebKit 能力与持久化字段（不改历史编码）。
- UI：`DownloadPanel.statusLine` 改用 `store.recoveryState(for:)` 的分阶段本地化文案（保留百分比/速度/剩余时间）；暂停/等待断点/恢复请求/从头重下等状态可见；加 AX id `downloads.recovery.<id>`；旧行默认无回归。`/downloads` 每行新增 `recoveryPhase`/`keepsPartialBytes`/`resumableAfterRestart`/`pendingResume`/`hasResumeData`/`resumeUnavailable`（均非秘密）；不新增工具。
- 回退：仅新增纯逻辑与展示字段+同 ID 修复；现有下载引擎/断点/文件校验不变；若同 ID 重启影响某个后端，可保留旧新建行为但不得宣称同 ID（需在实现记录说明）。

**验收矩阵**：真值表覆盖所有阶段与矛盾事实；本地假 Range 服务器脚本延迟/断连/忽略 Range 控制暂停-立即恢复-完成；断言同一下载 ID、无重复传输、最终字节/SHA 一致、取消/删除后迟到 checkpoint 不复活、重开只有元数据不冒充 active、UI 文案与桥字段一致；`/downloads` 字段不泄漏凭据。

## 5. ⑤ O-02 XLSX 公式缓存/重算状态诚实（P1 小项 · theme ⑦ Office）

**用户场景**：用户打开带公式的 xlsx 看到单元格数值，需要明确知道这是文件保存的缓存值、不是 Desire 计算的；写回公式后文件通知 Excel/LibreOffice 重算（`fullCalcOnLoad`），Desire 不伪造新计算值。

**现状依据（PARTIAL）**：`SpreadsheetReader.Sheet` 有 `formulas`（key=A1，`CellFormula{text,shared,array}`，`SpreadsheetReader.swift:35`）；`readXLSX`（`:72`）返回缓存值 `rows`/displayRows；`SpreadsheetXLSXWriter.workbookXMLWithRecalc`（`:472`）写 `calcPr fullCalcOnLoad="1"`；Viewer 有 `formulaAt`（`:1290`）与开关/`fx` 标识但只说显示公式，没有把"缓存值 vs 文件重算设置 vs 共享/数组只读"汇总为可见状态；`/spreadsheet` 只返回 formulas 文本；读取端不解析 workbook `calcPr`。

**设计契约**：
- 新增 Foundation-only `SpreadsheetFormulaCore`（进 harness）：`CalcSettings(hasCalcPr, fullCalcOnLoad, calcMode, calcId)`；`parseCalcSettings(workbookXML:)`（属性顺序/自闭合/缺失安全，只读不修改）；`Summary(formulaCount, sharedCount, arrayCount, cachedDisplayCount, status, recalcOnOpen)`；`Status = noFormulas | cachedOnly | recalcOnOpen | recalcManual`；`summarize(formulas, calc)` 输入 formula ref 列表/shared/array 标志，计算稳定状态。规则：无公式 → noFormulas；`calcMode="manual"` → recalcManual；`fullCalcOnLoad=true` → recalcOnOpen；否则 cachedOnly。永不计算/改写缓存值，只展示真实来源。`SpreadsheetReader.Sheet` 加 `calcSettings`（默认空）与由 `readXLSX` 解析；旧调用方 nil/默认兼容。
- Viewer：保存每表 `sheetCalcSettings`；工具栏/状态栏显示本地化公式状态 chip（含公式数/共享数组只读提示/缓存值/待外部重算说明；`spreadsheet.formula.status` AX id + help）；单元格 formula `fx` tooltip 说明"缓存值，Desire 不计算"；切换"Formulas"仍显示公式文本；保存成功后同步 `fullCalcOnLoad=true` 状态；CSV/TSV noFormulas 不显示。文案三语，不展示假计算值。
- 桥/工具：`GET /spreadsheet` 新增 `calcSettings` 与 `formulaSummary`（旧字段 `rows/displayRows/formulas` 原样保留）；`readSpreadsheet` 结果摘要（若适用）不改；`SpreadsheetXLSXWriter` 已有 `fullCalcOnLoad` 保持；不新增工具名。
- 回退：只读解析+显示；损坏/缺失 workbook.xml 的 `calcPr` 降级 cachedOnly；不改变 Reader 的缓存读取与 Writer 已有行为；超过上限/排版不触碰。

**验收矩阵**：核心 calcPr 解析（单/双引号/属性乱序/自闭合/缺失/manual/fullCalcOnLoad）、summary 真值表；夹具含公式+缓存值+共享/数组；`/spreadsheet` 字段回读；写回编辑后 workbook `fullCalcOnLoad="1"`、未编辑 XML/公式/缓存保护；CSV 不显示；旧表缺字段兼容；离屏快照 `sheetformulastatus`。

## 6. 跨模块契约、错误码与兼容

| 项 | 新持久/协议字段（全部 Optional 兼容旧数据） | 错误/原因码 | 回退 |
|---|---|---|---|
| A-01 | `ApprovalHistoryEntry.explanation`、`PendingApprovalSnapshot.explanation`、`/approvals/history` explanation、`/agent/approvals` explanation | 已知 ReasonCode 枚举；旧记录 nil 显示缺失说明 | 只读展示，不改变 gate 结果/规则 |
| F-02 | `WorkflowRunStep.failureCode/pageActionAttempted/outcomeKnown/retryable`、`/workflow/run` results 增字段 | invalid-input/precondition-unmet/target-not-found/ambiguous-target/navigation-failed/assertion-failed/timed-out/outcome-unknown/cancelled | 旧 message 保留；分类可从 Core 重算 |
| W-02 | `SideEffectLedgerEntry.resolvedAction/resolvedBy/resolvedAt`（Optional）、`/resident/status` unknownSideEffects、`POST /resident/unknown/resolve` | invalid-call / invalid-action / unknown-guard（拒绝零写） | 不自动重放规则不变；动作可 audit |
| B-02 | `/downloads` 行 recovery 字段（派生、不持久）；`restartFromSource` 同 ID | 无新增持久错误码；阶段枚举 `paused-restart-required` 等 | 引擎回退保守显示，不破坏既有 resumeData |
| O-02 | `GET /spreadsheet` 新增 `calcSettings/formulaSummary`；Reader calcSettings 内存字段 | `calc-invalid` 不抛错：缺/坏 calcPr 降级 cachedOnly | 不修改公式/缓存/样式 |

统一原则：秘密/参数原文/网页内容/输入值不进入新历史/桥/UI/快照；桥模型输出用 JSONSerialization 安全清洗；不新增 Agent 工具；新增 DEBUG-only seed/resolve 仅自动化桥；静态闸门 `tests/run.sh`、本地化、`check-routes`、约定巡检在每项提交前通过。

## 7. 状态机 / 真值表摘要

- **A-01**：`gate` 分支 → `Explanation(outcome, reasons, effectiveMode, scope, policyDecision)`；站点 allow + forceConfirm 至少 `[sitePolicyAllow, forceConfirm]`；站点 deny 压全局 allow `[sitePolicyDeny]`；未知/旧记录 explanation=nil 不得伪造。
- **F-02**：`(ok=false, kind, message, priorAction) → code, pageActionAttempted, outcomeKnown, retryable`；只有 `retryable && !pageActionAttempted` 才允许重试；`ambiguous-target` 不点击；`outcome-unknown` 绝不自动重重点击；旧历史缺字段正常解码。
- **W-02**：`unknown/started ledger + checkpoint` → item → 用户 action：`completed`(ledger completed/resolution, checkpoint interrupted) / `retry`(ledger failed, checkpoint interrupted) / `cancel`(ledger failed+resolution, checkpoint failed)；未解决前自动续跑只看到 needsUserResume。
- **B-02**：`Facts` 优先级 `queued > waiting-window > completed/failed > paused+resumePending > paused+resumeUnavailable > paused+checkpointPending/rust/portable > transferring`；同 ID `restartFromSource` 重置进度/partial，迟到 checkpoint 在 cancel 后丢弃。
- **O-02**：`CalcSettings(fullCalcOnLoad, calcMode)` + formulas → status `noFormulas | recalcManual | recalcOnOpen | cachedOnly`；缓存值原样来自文件，不产生新值。

## 8. 实施批次与验收矩阵

| 批次 | 内容 | 验收出口 |
|---|---|---|
| A1 | A-01 权限决定解释 | Core truth table + 旧 JSON + UI/bridge + `approval-explain` ≥12 + Debug build |
| A2 | F-02 工作流失败分类 | Core truth table + fake-site E2E `workflow-failure` ≥12 + 新旧历史回归 + Debug build |
| B1 | W-02 未知副作用恢复 | Core transitions + E2E `resident-unknown-recovery` ≥12 + 脱敏 + Debug build |
| B2 | B-02 下载恢复状态 | Core phases + Range/fake-server E2E `download-recovery` ≥12 + 现有 download 回归 + Debug build |
| C | O-02 公式缓存/重算 | Core parse/summary + xlsx E2E `xlsx-formula-status` ≥10 + writer/regression + Debug build |
| D | 收口 | CHANGELOG/What's New/ROADMAP/AGENTS-HISTORY/backlog/analysis links + 本地化/静态闸门 + harness + Debug/Release build；用户说「发」才发布 |

每项独立提交；每项结束跑自身定向 + harness + Debug 构建；回归只跑相关现有套件（`webhook/approval/workflow/download/spreadsheet` 相关），不每项跑 190/agent-eval。发版仍按 `VERSION-PLANNING.md` §4/§5，本地稳定签名双架构默认轨道；发版前 `release-gates.sh 0.9.31`。

## 9. 第 0 天 Go/No-Go 与 DoD

- **G-A**：先写 `ApprovalDecisionCore` 真值表并让历史/快照旧数据通过；不改变 gate 优先级。通过则继续，否则降级为只读解释并记录。
- **G-F**：可确定地从现有失败消息/步骤阶段分类且假站点不出现自动重复点击；若多匹配检测破坏旧回放则保留旧行为并仅做分类标注（在实施记录写明）。
- **G-W**：可在不接入真实模型的情况下用 DEBUG 种子与桥验证 unknown→action 全链，且原 `resident`/`job-resume`/`jobs-*` 回归全过。
- **G-B**：假 Range 服务器可复现暂停→立即恢复；若同 ID restart 引起现有下载回归，保留旧行为并只做状态显示，记录偏差。
- **G-O**：calcPr 解析与 summary 不依赖新依赖、不改 XML；若 Reader 变更影响旧表解析则降级只读 summary。
- **DoD**：Core Foundation-only 进 `tests/run.sh` SOURCES；每项 `tests/targeted.json` 登记；新增 UI 三语/AX/可见结果；桥/工具文档 ep 同步；旧 JSON/旧工程/旧表/旧历史兼容；`.bak`/zip 规则不破坏；不触安装版/不重开沙箱/不泄密；harness 全过、Debug/Release 构建通过；文档与候补池/分析报告结论链接回填；发版等用户明确说「发」。

## 10. 实际记录

- 2026-12-16：完成当前源码复核与规划稿；准备按默认范围在 `feat/v0.9.31` 实施。实施/验收数字待各项完成后回填。

### 10.1 实施记录（2026-12-16）

**状态**：五项全部落地并各自提交在 `feat/v0.9.31`；**已发版**（2026-12-17，tag `v0.9.31` → `a37d4652` / 构建 672，见文末发版记录）。基线：`main` `bd70eb8c`（v0.9.31 规划提交）；开发分支本地提交未推送后经发版合入 main 并推送。

| 条目 | 提交 | 定向验收 | 实际结果与五维证据（声明/配置 → 执行接线 → 用户可见结果 → 持久化/重开 → 异常恢复） |
|---|---|---|---|
| A-01 权限决定解释（P0 旗舰） | `555721e6` | `approval-explain` | **13/13**。`ApprovalDecisionCore`（`Outcome`、稳定 `ReasonCode`、`Explanation` 规范化/去重/固定排序、未知码容错解码）进 harness；真实 `AgentSessionStore.gate` 分支把站点/全局规则、实际 allow/deny、forceConfirm、访问档、污点、危险守卫、hook、恢复/批量、DPP、自动编辑、白名单等真实分支写入 `explanation`；`ApprovalHistoryEntry`/`PendingToolApproval`/`PendingApprovalSnapshot` 新增 Optional `explanation` 并手写 Codable 兼容旧记录（缺省如实显示未保存依据）；`ToolApprovalBar`、恢复条与能力页历史显示本地化原因列表（无扩权按钮）；桥 `/approvals/history`、`/agent/approvals`、`/approvals/simulate` 保持同源，离屏快照 `approvalreasons`；不保存参数原文/秘密。 |
| F-02 工作流失败分类与业务终态（P0） | `b465db4e` | `workflow-failure` | **12/12**。`WorkflowFailureCore` 分类 `invalid-input/precondition-unmet/target-not-found/ambiguous-target/navigation-failed/assertion-failed/timed-out/outcome-unknown/cancelled` 并生成 `pageActionAttempted/outcomeKnown/retryable`；断言失败优先于目标缺失（`assert: selector-exists` 报 assertion-failed）；click/input/select 脚本收集可见匹配，多个目标返回 `ambiguous-target` 且不点击；`performStepWithRetry` 仅对 `retryable && !pageActionAttempted` 继续，可能已派发页面动作的失败不再自动重点击；`WorkflowRunStep` 新增 Optional 分类字段兼容旧历史；运行结果/历史行显示本地化失败说明与安全重试提示（AX ids `workflow.run.failure.code` / `workflow.history.failure.code`）；桥 `/workflow/run`、`/workflow/runs`、离线/定时/Webhook 共用，快照 `workflowfailure`；回归 workflow-params/assert/flow/webhook/vars 通过。 |
| W-02 未知副作用恢复指引（P1） | `81997b20` | `resident-unknown-recovery` | **13/13**。`UnknownRecoveryCore` 由 ledger + checkpoints 生成脱敏 unknown/started 条目（含合成缺 ledger 的调度检查点）并提供 `completed/retry/cancel` 原子解决（completed→ledger completed/resolved + checkpoint interrupted；retry→ledger failed + checkpoint interrupted；cancel→ledger failed/resolved + checkpoint failed；非法/未知/已解决拒绝且零写）；`SideEffectLedgerEntry` 新增 Optional `resolvedAction/resolvedBy/resolvedAt` 兼容旧账本，审计不存参数原文/秘密；`ResidentJobStore`/`ResidentJobCoordinator` 暴露脱敏 `unknownSideEffects` 到 `/resident/status` 与 `/resident/away-summary`；新增 `POST /resident/unknown/resolve`、DEBUG 自动化 `POST /resident/unknown/simulate`；JobsPanel 新增「Unknown side effects — check before retrying」区与 Completed / Allow Retry / Cancel 按钮（AX `jobs.unknown.<callID>.*`），unknown 仍绝不自动重放；快照 `residentunknown`；harness core 全过。 |
| B-02 下载恢复状态说明（P1） | `e5c842e3` | `download-recovery` | **14/14**。`DownloadRecoveryCore` 阶段/保字节/重启后续传语义统一推导（queued/waiting-window/transferring/checkpoint-pending/paused-resumable/paused-session-only/paused-restart-required/resume-requested/completed/failed）并接入 `DownloadPanel.statusLine`（保留百分比/速度/ETA，AX `downloads.recovery.<id>`）与 `/downloads` 新字段（派生、无持久新字段）；`restartFromSource` 与 URLSession 行 `resumeAction`/`attachURLSessionTask` 保持同一下载 ID 并重置 partial，立即恢复/取消清 `pendingResumeIDs`（迟到断点不复活），`cancelAll` 同步清理；Rust 下载引擎在无显式代理参数时对回环 URL 直连（hyper-util macOS 系统代理忽略 ExceptionsList，否则系统代理开启/失效时本机下载全失败）；回归 `download-resume` 8/8、`download-queue` 7/7 + 跨重启 8/8、`download-validator` 5/5、`spreadsheet-writeback` 27/27 通过。 |
| O-02 XLSX 公式缓存/重算状态诚实（P1 小项） | `cd4c0e90` | `xlsx-formula-status` | **13/13**。`SpreadsheetFormulaCore` 容错解析 workbook `<calcPr>`（属性乱序/单双引号/自闭合/缺失安全）并汇总普通/共享/数组/缓存展示数与 `cachedOnly/recalcOnOpen/recalcManual/noFormulas`（manual 优先于 fullCalcOnLoad）；`SpreadsheetReader.Sheet` 带 Optional 默认 `calcSettings`；`SpreadsheetViewerView` 按表显示本地化公式状态 chip（`spreadsheet.formula.status`）与缓存值/只读说明，保存成功同步 `fullCalcOnLoad=true`，不计算/伪造缓存值，CSV/TSV 不显示；`GET /spreadsheet` 新增 `calcSettings/formulaSummary`（旧 `rows/displayRows/formulas` 保持）；快照 `sheetformulastatus`；回归 `spreadsheet-writeback` 27/27 通过。 |

- **纯逻辑 harness / 静态闸门**：`bash tests/run.sh` 通过——**8001 项 0 失败**；本地化覆盖 **8268 键**三语齐全，What's New **37 条**最新 0.9.31，约定巡检 **1563 文件**零违规，桥路由文档检查通过。
- **定向**：`bash tests/run-targeted.sh download-recovery xlsx-formula-status` 通过（14/14、13/13）；A-01/F-02/W-02 自测分别 13/13、12/12、13/13；相关回归 `download-validator` 5/5、`download-resume` 8/8、`download-queue` 7/7 + 跨重启 8/8、`spreadsheet-writeback` 27/27 全过。
- **构建**：`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Debug build CODE_SIGNING_ALLOWED=NO` 通过（改动后增量编译，日志无 warning/error）；未运行 Release/clean 双架构构建，发版前由闸门执行。
- **Rust**：改动仅 `crates/ext/download/src/lib.rs` 的回环代理旁路；`cargo fmt --check`、`cargo clippy -p desire-ext-download --all-targets -- -D warnings`、`cargo test -p desire-ext-download` **11/11** 通过；发版时仍由 `scripts/check-rust.sh` 做全工作区门。
- **边界与回退**：A-01 旧历史 `explanation=nil` 显示缺失说明、不重建当前策略；F-02 旧历史读回按 Core 重算分类仅作展示，unknown 不自动重点击；W-02 cancel 只停后续/不再恢复，不承诺撤销已发生外部副作用；B-02 恢复字段全部派生，不改历史编码，`/downloads` 不泄漏凭据；O-02 永不本地计算公式；本版无新 Agent 工具、无新同步域、不触碰安装版/不重开沙箱。
- **环境口径**：本机系统代理指向未监听端口（127.0.0.1:10809），Rust 下载测试因此暴露 loopback 代理旁路缺口并在本版修复；`download-recovery-e2e.py` 为覆盖 URLSession 异步断点路径临时把 `/sidecar/override` 指向无效路径，收尾恢复原路径并断言可用。

## 发版记录（2026-12-17）

- 用户明确说「发」。`origin/main` 先经 `gh api` 与 SSH `ls-remote` 核对为 `5381c4c8`（HTTPS git fetch 连接超时，按既有做法用 SSH 远端同步 `origin/main`）；`feat/v0.9.31` 与 `origin/main` 无分叉，`git merge --ff-only feat/v0.9.31` 合入 main（`a91a1a5d`）。在 main 跑 `scripts/release-gates.sh 0.9.31`：Release 增量构建零警告、冒烟 **48/48** 通过，回执提交 `f2414e4b`（harness/190/agentEval/perf 默认 skipped）。
- `scripts/release.sh 0.9.31` 从 main 创建 `release/v0.9.31`，冻结提交 `a37d4652`（版本 0.9.31 / 构建 **672**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步），推送 release 分支；脚本内 `tests/run.sh` **8001/0**、`scripts/check-rust.sh`（fmt/clippy/test）全过、What's New 0.9.31 闸门与回执校验通过。
- `scripts/release-local.sh 0.9.31 --from build` 加载 `~/.config/desire-signing/env.sh`，以稳定证书 `Desire Local Signing`（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）签名；Xcode 27.3 构建 arm64/x86_64 Release 各 0 警告，本机无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）。上传并回验：arm64 `Desire-v0.9.31-macos-arm64.zip` **70,855,972 B** SHA-256 `174a77fea6a513f7629684d5e9a77ed70e5d94a87328ae9b72dcf58781426127`、x86_64 `Desire-v0.9.31-macos-x86_64.zip` **74,174,606 B** SHA-256 `11fce291eb8dce781dfd834124ca97362ba0a6cf38b9893e848fb60e26a22d94`、`SHASUMS256.txt` 195 B SHA-256 `b11b1704ebb746d4a0daf90307ee83a6217ced1f2ab82aa00e62eb186815ffcc`、`rollout.json` 35 B SHA-256 `1cea5c76c024979c1ae1db6af3865c9ab09d610ccab6f7ef1a5ddab2d279bab7`；远端 digest 与本地一致，解包/版本/架构/签名通过；差量包未构建（可选资产，客户端回退全量）。tag `v0.9.31` → `a37d46522d613985e6d807ffc1803e94a65421db`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.31 。
- 发版后 `release/v0.9.31` 已 ff 合回 `main` 并推送；文档回填推送后清理隔离偏好域并核对用户 `aiActiveProfileID`/无残留测试进程与假端点。**经验**：本地双架构轨道 arm64 + x86_64 构建合计约 33 分钟（16GB 机器 x86_64 约 13 分钟），发布前保持无并发构建/测试；`release.sh` 的 freeze 提交在 release 分支，main 在合并后带入版本号/CHANGELOG/website；发版前 receipt 与 release 冻结提交分属两个 SHA（receipt 在 main、tag 指 release 分支）。
