# v0.9.49 规划稿（2026-12-22）—— 管得严 · 改得顺 · 记得住

> **状态**：**已发版（2026-12-22，tag `v0.9.49` → `58f696a9` / 构建 690；闸门回执 `cf586bcf`；`release/v0.9.49` 已合回 main 并推送）**。基线 `main` / `a781c8ab`；规划 `efbdb482` → 实施 `6223773d` → 文档 `dff3882d`/`43f59839` → What's New `b8a91ac8` → 闸门回执 `cf586bcf` → 冻结 `58f696a9`。八主题八项全部落地：harness **10583/0**、本地化 **11045** 键、What's New **55** 条最新 0.9.49、8 个新定向 E2E **92/92**、相关回归全过、`v0948-deep` **87/87**、双架构 Release 各 **0 警告**；发版细节、资产与验证见 §16（实施记录见 §15）。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md)（§3 后续方向、§2.12 v0.9.48 规划取项与后续）、[ROADMAP-0.9.48-PLAN.md](ROADMAP-0.9.48-PLAN.md) §14.2 候补池、[ANALYSIS-THEMES-2026-12-16.md](ANALYSIS-THEMES-2026-12-16.md) 及七份主题分析报告、[VERSION-PLANNING.md](VERSION-PLANNING.md)。分析与候补只作取项辅助，不是事实结论或范围约束；本稿 2026-12-22 对基线 `main` `a781c8ab` 逐项 grep/读码复核并给 `file:line`，确认无重复机制后才立项。
> **版本号规则**：0.9 段内按 patch 排 `0.9.49`；规划提交只在文档/索引，不预占实现；用户说「开始」后从规划提交后的 `main` 建 `feat/v0.9.49`，每项独立提交/独立构建；不推送、不合 main、不发版直到用户明确说「发」。
> **主题**：八主题各 1 项（① B-22 书签健康巡检计划与报告导出 / ② A-20 会话草稿与排队消息集中管理 / ③ F-20 DPP 更新偏好与发布者信任/版本钉住管理（P0 旗舰，兼 ⑪ DPP 盘点）/ ④ W-21 定时工作流完整周期编辑与无损更新 / ⑤ V-21 颜色 Look 批量套用与一步撤销 / ⑥ I-20 批量水印预设包导出/导入与冲突预览 / ⑦ O-22 XLSX 工作表隐藏/取消隐藏与可见性保护 / ⑧ P-21 运营日历到期提醒、免打扰与去重）。贯穿 ⑨ 可靠性/质量与 ⑩ 可发现性随所有条目交付；⑪ 由 F-20 承担本轮 DPP 盘点；⑫ Website 本版无改版（发版时只做站点版本/下载/SHASUMS/What's New 同步）；⑬ desire-tools 本版无 Rust 改动、不新增提取器/工具。
> **已核实存在（不重复立项，作为复用基础）**：B-18 书签重定向预览/批量更新/一步撤销、书签手动死链检查与清理向导（`BookmarkLinkChecker` / `BookmarkHealthSheet`）；A-19 会话 `inputDraft` / `queuedDraftRecords` 跨重启恢复与队列就地编辑（`Conversation.swift` / `AgentSessionStore.swift` / `AgentQueuedMessagesStrip.swift`）；F-19 更新预检/差异/风险/planHash/签名与固定版本校验、`DPPAdapterTrustStore` 信任/钉住存储及桥 `/dpp/adapter-trust`；W-20 定时工作流非敏感输入与 needs-review 预检，且 `ScheduledTask.Recurrence` 模型已支持 everyMinutes/daily/weekly/monthly/once；V-19/V-20 工程内 Look 与跨工程 Look 迁移包，`VideoEditorStore.effectiveSelection` 与多选已存在；I-19 批量水印 manifest/补跑/取消与本地水印预设；O-19 XLSX 工作表增/复制/改名/删除/移动与 Reader 稳定解析；P-20 运营日历冲突体检与 `.ics` 导出、`ProactiveNotificationStore` 通知闸/免打扰/预算/脱敏。以上均**不是本版新功能**，本版只补其明确缺口。
> **不做**：不新增同步域（服务端 19 域白名单固定）；不新增 Agent 工具名/不扩大工具面（不改变现有工具 schema 语义；必要时只扩展示有桥端点）；不重开 App Sandbox；不自动发布/删除/安装；不把任何“建议/预览”变成无确认写；不重写下载/同步/审批/Excel 公式引擎；不引入新第三方依赖；不做 Website 改版；不做 Rust/desire-tools 新能力。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| # | 主题 | 基线成熟度（2026-12-22 `a781c8ab`） | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础能力 | 高：标签/会话/下载/历史书签/隐私/WebApps/站点设置/CLI；书签健康只能手动检查，结果只在内存，不导出报告、不按计划巡检 | **B-22** 书签健康巡检计划（每日/每周一次、限额、单次补跑）+ 自校验报告导出 | 书签导入导出统一格式、健康报告历史对比 |
| ② | Agent 基础能力 | 高：会话/fork/搜索/导出/归档/草稿与队列恢复；草稿与排队消息无跨会话集中视图，历史列表无草稿标识 | **A-20** 会话草稿与排队消息集中管理（草稿中心：筛选/预览/打开/安全丢弃，不泄露图片 base64 或附件正文） | 多窗口草稿实时同步、跨设备草稿（需同步白名单设计）、草稿/附件批量导出 |
| ③ | 浏览器 + Agent 融合（兼 ⑪ DPP） | 高：DPP 协议/优先级/Studio/审批/健康证据/更新预检/信任与钉住内核；信任/钉住/忽略更新只有桥或内核，无设置页管理；更新通知不能忽略某个版本 | **F-20** DPP 更新偏好（忽略某包摘要/清除忽略）+ 发布者信任与版本钉住管理 Sheet + 预检/导入提示（P0 旗舰；不改协议、签名、优先级、固定版本拒绝语义） | 更新渠道/批量更新、适配器批量检查与兼容性报告、spec/SDK 文档增量 |
| ④ | 自动化 | 高：任务/工作流/定时/输入预检/触发日志/队列；`WorkflowScheduleSheet` 只有每小时/每日 09:00/18:00 三个 preset，编辑已有周/月/一次性计划会被保存成每小时 | **W-21** 定时工作流完整五模式周期编辑（分钟间隔/每日/每周/每月/一次性）+ 无损更新（保留任务 ID/触发/上次结果，不静默降级） | 工作流/任务条件组合、错峰/时区批量编辑 |
| ⑤ | VideoPro | 高：多轨/调色/Look/迁移包/范围导出/字幕；Look 只能单片段应用，多选后无批量套用入口 | **V-21** 颜色 Look 批量套用到多选视觉片段（一步撤销、无效/非视觉跳过分类、零写失败） | Look 缩略图预览、全局 Look 库、混音式批处理 |
| ⑥ | ImagePro | 高：画布/预设包/导出/批量编辑/批量水印 manifest；水印预设只能本机保存，不能导出/导入，换机要重建，图片水印依赖绝对路径 | **I-20** 批量水印预设目录包导出/导入（受管图片水印资产、哈希/预览/冲突策略/容量门禁/一步撤销） | 水印预设与通用预设包合并、逐图水印参数、任务链模板 |
| ⑦ | 办公能力 | 高：XLSX 读写/冻结/合并/条件格式/工作表增删改移；工作表隐藏状态被忽略，隐藏表仍显示为 tab，打开时可能选到隐藏表 | **O-22** XLSX 工作表隐藏/取消隐藏、至少一张可见保护、隐藏状态在改名/移动/复制/删除中保持，Reader/Viewer/桥报告可见性 | XLSX 公式跨表引用安全重写（本版仍拒绝）、图表/绘图复制、工作表保护 |
| ⑧ | 运营能力 | 高：台账/日历/冲突/ICS 导出/回执/账号隔离；没有到点提醒，用户只能自己看今日队列，通知体系虽有免打扰与预算但未接入运营日历 | **P-21** 运营日历到期提醒（每日可配时间、今日/逾期草稿与未完成 Runbook 摘要、每日一次去重、走既有通知闸/脱敏/点击进入运营工作台） | ICS 导入对照、多日历选择、提醒时间多档、真实平台 L2/L3/L4（需用户授权与测试账号） |
| ⑨ | 可靠性/质量 | 每版随交 | 所有项目按五维证据（声明/配置→执行接线→可见结果→持久/重开→异常恢复）随交 harness/Core + 定向 E2E + 回归；静态门与三语检查；失败关闭与零写回滚 | 持续 |
| ⑩ | 可发现性 | 每版随交 | 新入口全部进现有 Sheet/菜单、AX 标识、三语 Localizable 键、help 提示；新桥端点进 ep 目录/`docs/BRIDGE.md`/`check-routes`；What's New 非本阶段 | 后续批次继续 |

### 0.2 范围守卫与容量裁剪

- **必做（不可裁）**：八主题各 1 项；F-20 作为 P0 旗舰先做 0-day 与安全边界验证；每项都必须是真实用户闭环（不是只加按钮）。
- **可裁剪顺序（容量不足由后往前顺延，须在主题地图/发版记录明确记录，不得静默缺主题）**：P-21 → I-20 → V-21 → O-22 → W-21 → B-22 → A-20；F-20 不裁，若其 0-day 无法在不改变信任/固定版本语义下闭环则缩为“忽略更新偏好 + 只读信任/钉住列表”，信任/钉住修改继续只走桥，并记录偏差。
- **本版明确不做**：不把书签报告上传/同步、不在后台常驻帮你巡检（仅应用运行期间由用户启用计划）；不把草稿/排队消息加入会话导出/搜索/统计/同步；不绕过 DPP 的 `verifiedPayload` / `enforcePin` / `version-pinned` / 历史快照；不清空事件触发器；不把 V-21 做成调色混音/模板混合；I-20 不移动/覆盖源图片、不导出绝对路径、不自动同步；O-22 不新增公式重写/图表复制/隐藏行列；P-21 不自动改期/发布/发送提醒到外部服务，不新增同步域。

### 0.3 已拍板 / 默认决策（用户未另行指示按此执行）

- 版本规划遵循 `docs/VERSION-PLANNING.md`：八主题各 1 项、贯穿随交、每项独立提交、不推送/不发版；本规划阶段只写文档与索引。
- **B-22**：计划默认关闭；启用后每日或每周在用户配置的本地时间检查一次（应用未开不后台跑，下次启动只补一次，不堆叠）；只复用现有 `BookmarkLinkChecker`（HEAD/Range GET，上限 50/100/200）；报告只包含汇总 + 死链/重定向条目（不导出健康 URL 全清单），JSON 自校验 hash；导出不自动删书签。
- **A-20**：草稿中心只读列出所有未删除会话中 `inputDraft` / `queuedDraftRecords` / 旧 `queuedMessages`；打开走已有 `loadConversation`；丢弃仅对**未被任何 live session 装载**的会话开放（活跃会话请在会话里改）；清除同时清旧 `queuedMessages` 字段并保留 `.bak`；不回传图片 base64/附件正文。
- **F-20**：信任/版本钉住只暴露现有语义（trust/revoke/pin/unpin）；忽略更新只影响自动通知/徽标，不阻止手动预检与安装，不改变签名/固定版本校验；忽略以远程包规范化摘要绑定，内容变化自动重新提示；新偏好为本地普通配置，不参与同步/备份云端密钥。
- **W-21**：完整周期沿用现有 `ScheduledTask.Recurrence` 五模式；更新已有计划保留 task id、`lastFiredAt`、`lastResult`、`trigger`、时区等既有字段，只改 recurrence + workflow inputs/signature；已有 weekly/monthly/once 打开 Sheet 原样回显，保存不得降级；不新增工具名。
- **V-21**：批量目标来自 `effectiveSelection`（多选优先）；只对视频轨片段应用调色（text/audio 跳过并报告）；全部无变化不提交 undo；任一目标失效则整批拒绝零写；所有变更一次 `commit` = 一步 undo。
- **I-20**：目录包 `desire-image-watermark-presets/1`（`manifest.json` + `presets.json` + `images/<sha256>.<ext>`），图片水印资产内容寻址受管复制、≤2MB/张、≤8MB/包、总预设 ≤30；旧/缺失图片资产在导出/导入预览中明确拒绝或跳过（默认拒绝整包）；默认冲突 rename，replace 需确认；不覆盖源文件。
- **O-22**：只支持 `.xlsx`，只做**工作表级**隐藏（`state="hidden"`）/取消隐藏；隐藏/显示不触碰单元格内容和样式；任何操作后必须保留至少一张可见表；`veryHidden` 原样保留且仅在取消隐藏时显式显示；不新增隐藏行列。
- **P-21**：本地通知提醒默认关闭；启用后每日在配置时间检查一次，只提醒今日/逾期草稿与未完成 Runbook（不提醒已发/已完成/战役节点）；每日最多一次，空列表不弹；走 `ProactiveNotificationStore` 免打扰/预算/预览脱敏；不写系统日历、不联网、不发外部消息。

### 0.4 开放问题（不阻塞按默认开工）

1. B-22 周检具体星期：默认周一 09:00（配置可改 1=周日…7=周六 的 Calendar 口径）；报告是否还要 Markdown 人类版：默认只做自校验 JSON，Markdown 留后续。
2. A-20 是否允许在草稿中心编辑草稿正文：默认不编辑，只打开/丢弃（避免跨窗口覆盖）；活跃会话已有编辑 UI。
3. F-20 “忽略更新”是否跨设备同步：默认只本机；不新增同步域。是否给适配器做更新渠道：默认不做，留后续。
4. W-21 一次性任务过去时间：已禁用旧一次性任务仅显示不再保存；新建/启用一次性必须晚于当前时间。
5. V-21 多选混合轨道：默认只应用视频轨，text/audio 明确显示跳过数；不做确认弹窗（选中多片段+文案“Apply to N Clips”已足够）。
6. I-20 图片水印包：未带图片资产或哈希不匹配的条目默认整包预览失败（`image-asset-missing`/`image-asset-mismatch`），不做部分导入；这是安全优先选择。
7. O-22 全部表都隐藏的异常工作簿：默认打开时显示第一张表只读预览 + 提示并用菜单取消隐藏；不改原文件直到显式保存/结构操作。
8. P-21 提醒内容是否含帖子标题：默认通知标题固定为“运营日历提醒”+ 计数/类型摘要（走既有预览脱敏；不把正文写进通知）；工作台队列显示完整条目。

---

## 1. ① 浏览器基础 B-22：书签健康巡检计划与报告导出（M）

### 1.1 用户场景

- 用户有几百个书签，希望每周自动体检一次死链/跨站重定向，而不是每次手工点「Start Check」；也不希望应用没开时后台偷偷联网。
- 用户排查后想把这次检查结果保存成可核对的报告（例如发给同事/留档），又不想导出一份包含全部书签和隐私 URL 的清单，或误触删除/更新书签。
- 现有检查结果只在内存，重启就消失；没有计划的启用/停用、下次运行时间、最近一次计划执行状态。

### 1.2 现状依据（2026-12-22 `main` `a781c8ab` 复核）

- **EXISTS（检测与内存态）**：`BookmarkLinkChecker` 为 `@MainActor final class ObservableObject`，持有 `isRunning/total/checked/dead/redirected/lastReportAt`（`Features/Bookmarks/BookmarkLinkChecker.swift:10-31`）；`start(store:urls:limit:session:)` 只接受显式调用，内部 4 并发 `probeAll`（`:38-84,162-185`），完成后发 routine 通知并写会话备注。
- **EXISTS（手动 UI）**：`BookmarkHealthSheet` 提供 `Start Check`/`Check Again`（`BookmarkHealthSheet.swift:83,103,343-345`），上限 50/100/200，仅展示并清理死链/更新重定向，不自动删。
- **EXISTS（桥）**：`GET /bookmarks/health`、`POST /bookmarks/health/check`、`POST /bookmarks/health/cleanup`（`App/AutomationServer.swift:587-589,5311-5332`），均无计划与报告导出。
- **EXISTS（存储）**：`BookmarkStore` 负责书签树与 save（`Features/Bookmarks/BookmarkStore.swift:373-410`），本项不写书签树。
- **MISSING/PARTIAL**：全仓无 `BookmarkHealthSchedule*` / 健康报告 `Report` 编码/导出/校验；无计划 due/catch-up 逻辑、无下次运行显示、无报告文件落盘与哈希验证。`BookmarkHealthSheet` 也没有导出按钮或计划入口。

### 1.3 设计契约

**新文件（Foundation-only Core 进 `tests/run.sh` SOURCES 与 `tests/main.swift`）**

1. `Features/Bookmarks/BookmarkHealthScheduleCore.swift` — `nonisolated enum BookmarkHealthScheduleCore`
   - `Frequency: String, Codable { case daily, weekly }`；`Schedule: Codable, Equatable, Sendable { enabled, frequency, weekday (1...7, weekly 用), hour (0...23), minute (0...59), limit (50|100|200) }`；提供 `normalized(_:) -> Schedule?`（越界/NaN/非法 limit 归 nil 或钳制；计划默认 `enabled=false`）。
   - `isDue(schedule, now, lastScheduledAt, calendar) -> Bool`：仅 `enabled`；计算最近一个计划时刻（当日/本周 weekday 的 hour:minute；dense 计算），若 `lastScheduledAt == nil` 则第一次到点执行；若上次在本次计划时刻之前则到期；错过多个周期只返回布尔一次（不堆叠）。
   - `nextRun(after:schedule, now, calendar) -> Date?`：供 UI/桥显示下次计划；禁用返回 nil。
   - `describe(schedule, calendar) -> String`? 文案在 UI 用本地化拼接，Core 不产本地化文本，只给限制常量 `limits = [50,100,200]`。
2. `Features/Bookmarks/BookmarkHealthReportCore.swift` — `nonisolated enum BookmarkHealthReportCore`
   - 常量：`schema = "desire-bookmark-health/1"`、`maxEntries = 500`、`maxTitleChars = 200`、`maxURLChars = 2048`。
   - `Entry: Codable, Equatable { bookmarkID: UUID?, title: String, url: String, status: Status // dead|redirected, reason: String?, destination: String? }`；`Report: Codable, Equatable { schema, generatedAt: Date (seconds), checked: Int, deadCount: Int, redirectedCount: Int, limit: Int, entries: [Entry], contentHash: String }`。
   - `make(checked:dead:redirected:limit:generatedAt:) -> Report`：只收异常条目（dead/redirected），按探测原顺序；标题/URL 截断到上限；`contentHash = sha256(canonicalJSON(reportWithoutHash))`（按字段名排序、无 pretty 或固定 pretty 规范化、日期 epoch 秒；`JSONEncoder` sortedKeys + `.secondsSince1970`）；`verify(_ data: Data) -> Result<Report, Failure>`（解码/字段范围/schema/hash 全等）。
   - 错误码：`invalid-report`、`unsupported-schema`、`too-many-entries`、`hash-mismatch`。
   - `markdownSummary` 不做（开放问题默认 JSON only）。

**Store / Monitor / Service**

3. `Features/Bookmarks/BookmarkHealthMonitor.swift` — `@MainActor final class BookmarkHealthMonitor: ObservableObject`
   - `static let shared`；`@Published private(set) var schedule: Schedule`；`@Published private(set) var lastScheduledAt: Date?`；`@Published private(set) var lastRunOutcome: String?`（`completed|empty|skipped-busy|failed`）；持久化键：`bookmark.healthSchedule`（Data JSON，手写 decode 缺键/损坏回落默认 disabled + 保留错误日志，不崩）、`bookmark.healthLastScheduledAt`（Double）。
   - 启动 `start()` 注册小时级 Timer（或复用主线程 timer，每 60s tick 与 DPP monitor 类似，开销极低）；`runIfDue(now:)` 仅当 schedule enabled + `isDue` + `!BookmarkLinkChecker.shared.isRunning` + `AppState.live != nil`；到期调用 `BookmarkLinkChecker.shared.start(store:limit:session:nil)`（若返回 0 → `empty`，更新 lastScheduledAt 防每分钟重试；若正在跑 → `skipped-busy` 不推进 lastScheduledAt? 默认不推进，下一 tick 重试；为防止卡死设置最多 3 次后推进）。`BookmarkLinkChecker` 增加可选 `source`/完成回调或 `@Published lastCompletedAt`，Monitor 观察 `lastReportAt` 记录 `lastScheduledAt=now`、`lastRunOutcome=completed`；检查内部不并发第二份。
   - `updateSchedule(_:) -> Result<Void, ScheduleError>`：Core 校验并保存；禁用时停 timer；启用时 `runIfDue` 仅到点（不立即跑）；不写书签；`setSchedule` 不改书签树。
   - `runScheduledNowForTesting()` 仅 DEBUG/桥诊断触发同一 `runIfDue(force: true)` 路径（仍要求 schedule.enabled 或允许强制调试）。
4. `Features/Bookmarks/BookmarkHealthReportService.swift` — `@MainActor enum`
   - `currentReport(now:) -> Result<Report, ReportError>`：从 `BookmarkLinkChecker.shared` 当前最近结果（`lastReportAt != nil` 且非 running）+ `checked/dead/redirected` 构造；无结果 `no-report`；正在跑 `report-running`；条目超限 `too-many-entries`（不会发生因 limit≤200）。
   - `export(to url: URL, overwrite: Bool, confirm: Bool, now:) -> Result<ExportReceipt, ReportError>`：路径必须是绝对路径、不能是目录/符号链接；父目录必须存在且可写（或自动创建父目录？默认父目录不存在 `write-failed`）；目标存在且 `overwrite=false` → `output-exists`；`overwrite=true` 但 `confirm != true` → `confirm-required`（UI/桥确认）；写临时文件 `*.tmp-\(uuid)`，编码 canonical JSON，回读 `verify` 校验通过；若目标存在先备份 `.bak`（`FileManager` 原子替换）；失败清理临时文件且不动旧目标；返回 `{url, sha256, bytes, counts}`。
   - 不调网络、不改 BookmarkStore、不写同步。

**UI**

5. `Features/Bookmarks/BookmarkHealthScheduleSheet.swift` — `DesireSheetScaffold`（iOS 不可用，macOS SwiftUI；标题 `Bookmark Health Schedule`，约 520×480）
   - Toggle `Enabled`（默认关）；Frequency segmented `Daily`/`Weekly`；weekly 时 Weekday Picker（Sunday…Saturday 本地化）；Hour/Minute Picker 或 DatePicker components hour/minute；Limit Picker 50/100/200；只读行“Next check: …”“Last scheduled check: …/status”；说明文案：仅 Desire 运行时检查，重开最多补一次，不自动删/改书签，结果只在内存（需要保存点 Export Report）。
   - Save 校验（Core）→ 调 Monitor.updateSchedule → 关闭；错误 inline `DesireSheetNotice(kind:.error)`；AX 标识 `bookmark.health.schedule.*`。
6. 修改 `BookmarkHealthSheet`：
   - 标题栏 actions/头部加 `Schedule…` 按钮（打开上面的 Sheet）和 `Export Report…` 按钮（`checker.lastReportAt != nil && !checker.isRunning` 才可用；点击 NSSavePanel 默认文件名 `desire-bookmark-health-<yyyyMMdd-HHmmss>.json`，默认 `.json`；调用 Service export；若返回 `output-exists` 弹确认覆盖，确认后带 `overwrite:true, confirm:true` 重试；成功后 `DesireSheetNotice(kind:.success)` 含文件名与哈希前 12 位 + `Reveal in Finder` 按钮；失败显示本地化错误）。
   - 计划状态若 enabled，在初始页/摘要页显示一行下次检查时间；不改变现有 Check/cleanup/redirect UI。
   - AX 标识：`bookmark.health.schedule.open`、`bookmark.health.report.export`、`bookmark.health.report.reveal`。

**桥（新增到 `AutomationServer+V0949.swift` + ep 目录 + `docs/BRIDGE.md`，`tests/check-routes.py` 同步扫描）**

- `GET /bookmarks/health/schedule` → `{ok, schedule:{enabled,frequency,weekday,hour,minute,limit}, nextRunAt(epoch|null), lastScheduledAt(epoch|null), lastRunOutcome?}`（只返回配置/状态，不返回书签内容）。
- `POST /bookmarks/health/schedule {enabled?, frequency?, weekday?, hour?, minute?, limit?}` → 校验/保存并返回同上；错误 `invalid-schedule`；不触发立即检查（除 `runNow`? 默认不设 runNow，避免混淆）。
- `POST /bookmarks/health/report {path, overwrite?:bool, confirm?:bool}` → 导出当前最近报告；返回 `{ok, path, sha256, bytes, checked, dead, redirected, limit, generatedAt}`；错误 `no-report` / `report-running` / `invalid-path` / `output-exists` / `confirm-required` / `write-failed` / `verify-failed`。
- DEBUG 仅 `POST /diag/bookmark-health/run-scheduled` → 调 Monitor 同一 `runIfDue(force:true)`；返回 `{ok, started, checked?, queued?}`（E2E 用；不开放生产）。

### 1.4 状态机、真值表与错误码

**计划状态机**：`disabled` --enable→ `enabled(idle)` --tick due→ `running` --checker completion→ `idle`；*running 期间 tick* → 记录 `skipped-busy` 不并发；*检查失败/空* → 记录 outcome 并回 `idle`；*disable* → 停 timer 但不清历史报告。

**真值表**

| 输入 | 条件 | 结果 |
|---|---|---|
| schedule.enabled=false | tick | 不运行、不写 lastScheduledAt |
| schedule.enabled=true | 未到 nextRun | 不运行 |
| schedule.enabled=true | 到点且无书签可检（start 返回 0） | 记录 `empty` + lastScheduledAt=now；不通知、不生成报告 |
| schedule.enabled=true | 到点且 checker.isRunning | 记录 `skipped-busy`，不推进 lastScheduledAt；连续 3 tick 后推进避免死循环 |
| schedule.enabled=true | 到点且正常 | 启动一次 checker；完成后 `lastScheduledAt` 更新；报告可从 checker 结果导出 |
| 应用关闭期间错过多次 | 下次启动 | `isDue` 为真只跑一次，不补多次 |
| Export 当前 running 或无 lastReportAt | 点击导出/桥 | `report-running` / `no-report`；零写 |
| Export 目标已存在 | overwrite=false | `output-exists`；零写 |
| Export 目标已存在 | overwrite=true, confirm=false | `confirm-required`；零写 |
| Export 目标为 symlink/目录/相对路径 | — | `invalid-path`；零写 |
| Export 写一半失败 | — | 清理临时文件、旧目标保留、`write-failed` |
| 回读 verify 失败 | — | 不替换旧目标（若新文件则删除），`verify-failed` |
| 报告 JSON 被改动/缺字段 | 解码/verify | `hash-mismatch` / `invalid-report` / `unsupported-schema` |

**稳定错误码**：`invalid-schedule`（Config 校验失败）、`no-report`、`report-running`、`invalid-path`、`output-exists`、`confirm-required`、`write-failed`、`verify-failed`；报告解码层：`invalid-report`、`unsupported-schema`、`too-many-entries`、`hash-mismatch`。所有错误信息以 `Error: ` 前缀返回桥（沿用桥约定）。不改动书签操作的既有错误码。

### 1.5 UI 线框（文字）

```
Bookmark Health Sheet
┌────────────────────────────────────────────────────────────┐
│ 🩺 Bookmark Health                      [Schedule…] [Close] │
│ Probe bookmarks for dead links and cross-site redirects;  │
│ nothing is deleted without confirmation.                   │
│  ┌───────────────────────────────────────────────────────┐ │
│  │ Next scheduled check: Tomorrow 09:00 (weekly)         │ │
│  └───────────────────────────────────────────────────────┘ │
│  ⋯ existing summary / dead links / redirect sections ⋯     │
│  [Check Again]                  [Export Report…] [Remove] │
└────────────────────────────────────────────────────────────┘

Bookmark Health Schedule Sheet (Scaffold)
┌────────────────────────────────────────────────────────────┐
│ ⏰ Bookmark Health Schedule                         [Cancel] │
│ Runs once per day/week while Desire is open; a missed     │
│ run is caught up once on next launch. Never edits bookmarks.│
│  [x] Enabled                                                │
│  Repeat: ( Daily | Weekly )   Weekday: [Monday ▾]           │
│  Time: [09]:[00]              Limit: [100 ▾]                │
│  Next check: …   Last scheduled run: …                     │
│  [error notice if any]                        [Save]       │
└────────────────────────────────────────────────────────────┘
```

### 1.6 性能与安全预算

- 计划解析/`isDue` O(1)（Calendar 计算）；报告生成 O(n) n≤200（limit 上限 200，maxEntries 500 留余量）；JSON 编码/回读 ≤1MB；tick 60s 一次仅比较日期；无网络开销，网络只在到期时复用 checker 现有 4 并发/8s 超时/12s 资源上限。
- 只写本地选定路径；报告不含 cookies、HTML、健康 URL 列表、其他书签；标题/URL 截断；不把报告标题/URL 写进日志或通知（通知仍用既有计数摘要）。
- 导出临时文件 raw 0600 当时权限由系统默认；替换前保留 `.bak`；对目标 symlink/目录拒绝；不跟随符号链接写；不触碰 `/Applications` 等红线位置；`--automation` 计划 Timer 不默认触发网络（仅显式 enable + 调试路由）。
- `AppPrefs.defaults` 只用于计划/时间戳（或 DiskStore 数据键）；若用 DiskStore，不进入同步/备份域之外的新域。

### 1.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core（harness） | Schedule 校验/归一、due/next/catch-up（日、周、跨日、多周未跑一次）、Report 造/编码/解码/哈希/截断/篡改 | `BookmarkHealthScheduleCore` 与 `BookmarkHealthReportCore` 断言加入 `testV0949Core`；`tests/run.sh` SOURCES |
| Store/Monitor | schedule 持久化/重启读回、损坏回落、enabled/disabled、empty/busy 状态、单次补跑、不并发 checker | harness 只测 Core；E2E 实测 `/bookmarks/health/schedule` 重启/状态 |
| Service | 导出路径校验、overwrite/confirm、`.bak`、临时写、verify、失败零残 | E2E 写现有文件/坏路径/symlink/读回篡改 |
| UI | Schedule Sheet 全部控件/保存/错误；Health Sheet 两个新按钮与状态；三语/AX | 快照 `bookmarkhealthschedule`、AX 操作/截图；缺报告按钮禁用 |
| 桥 | 3+1 端点、ep 目录、BRIDGE、check-routes | `v0949` E2E：GET/POST schedule、report 校验、错误码、run-scheduled |
| 定向 E2E | `bookmark-health-report`：本地假 HTTP 站点（200/404/跨站 302），手动/计划检查→导出→verify→overwrite confirm→无书签写入；重启确认计划/结果状态；回归 `bookmark-redirects`、`bookmarks` 相关、`dpp`? 无 | 新定向全绿 + 既有书签/清理/重定向回归 |

**验收量化**：harness 新增 ≥18 断言；定向 E2E `bookmark-health-report` ≥12 断言；0 网络泄漏（只打本地 fixture 端口）；导出报告哈希自校验成功；违规写 0；计划不触发任何书签 `updatedAt` 变化。

### 1.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 定时检查产生意外网络或重复巡检 | 默认 disabled；仅用户启用；应用未开不跑；单次补跑；无并发；`--automation` 保护 |
| 报告泄露隐私或体积过大 | 只导异常摘要，不导健康 URL/cookies；字段截断；≤1MB/500 条；本地用户选路径；不写同步/日志 |
| 覆盖已有报告造成数据损失 | 默认拒绝覆盖 `output-exists`；必须 overwrite+confirm；覆盖前 `.bak`；临时写+回读+校验失败保留旧文件 |
| 计划状态损坏导致启动循环 | 解码失败回落 disabled 并清坏数据/记录；不自动启用；单 tick 失败不重试爆炸 |
| 改动 `BookmarkLinkChecker` 破坏 B-18/健康清理 | 只增量加状态/完成读取与可选 source，不改 probe/classify/清理/重定向核心；回归书签 E2E |

**依赖与顺序**：无前置；复用 `BookmarkLinkChecker`、`BookmarkHealthSheet`、`DesireSheetScaffold`、`ProactiveNotificationStore`。排在批次 5/6（与代理/Office 并行，避免与 F-20 同文件冲突；共享 `AutomationServer+V0949.swift` 按条目追加片段）。

---

## 2. ② Agent 基础 A-20：会话草稿与排队消息集中管理（M）

### 2.1 用户场景

- 用户在多个会话里写过半截草稿、引用或排队消息（A-19 已跨重启保留），但切走后只能逐个打开历史找；历史列表不显示哪个会话有草稿或多少条排队消息。
- 用户想快速查看所有未发送内容、打开对应会话继续编辑，或丢弃某个已不再需要的草稿/队列；不希望草稿中心的查看/丢弃把活跃会话里正在输入的内容冲掉，也不希望把图片/附件正文展示到列表或桥。

### 2.2 现状依据（2026-12-22 `main` `a781c8ab` 复核）

- **EXISTS（数据）**：`AgentInputDraft`（text/quoted/images/attachments/updatedAt，`Conversation.swift:4-42`）与 `AgentQueuedDraft`（id/text/images/attachments/quote/origin/createdAt，`:44-78`）；`Conversation.inputDraft`、`queuedDraftRecords` 为 Optional 手写 decodeIfPresent（`:102-104,152,182-183,211-212`）。
- **EXISTS（保存/恢复）**：`AgentSessionStore.saveCurrentConversation()` 写入 `conv.inputDraft` / `queuedDraftRecords`（`AgentSessionStore.swift:2834-2918`）；`persistQueueIfNeeded`（`:2058`）与恢复（`:2742-2748`）；旧 `queuedMessages: [String]` 仍兼容。
- **EXISTS（面板内编辑）**：`AgentQueuedMessagesStrip` 支持逐条编辑/立即执行/删除/清空（`AgentQueuedMessagesStrip.swift:5-100`），仅当前会话。
- **MISSING/PARTIAL**：`ConversationStore` 只有 `conversations` 列表/`save`/`rename`/`trash`（`ConversationStore.swift:59,281,222`），无跨会话草稿聚合/查询/清空 API；`AgentHistoryListView` 搜索只按标题/活消息正文（`AgentHistoryListView.swift:568-590`），列表行不显示 draft/queued 徽标；无草稿中心 Sheet/桥端点。`AgentDraftInbox` 只是 Toolbox 输出的瞬时转交器（`AgentDraftInbox.swift:5-24`），与持久化草稿无关，命名需避让。

### 2.3 设计契约

**纯逻辑 Core**：`Features/Agent/AgentConversationDraftCenterCore.swift` — `nonisolated enum AgentConversationDraftCenterCore`

- 输入对 `Conversation`（已存在模型）生成 `ConversationSummary`：
  - `conversationID/title/updatedAt`；`hasDraft: Bool` = `inputDraft` 存在且（text 非空或 quoted/images/attachments 任一非空）；`draftPreview: String?`（去掉换行/控制字符后取前 120 字符；空则 `[image]`/`[attachment]`/`[quoted]` 或 nil）；`draftImageCount/draftAttachmentCount`；`queuedCount`（`queuedDraftRecords` 非空则计数，否则旧 `queuedMessages` 计数）；`queuedPreview: [QueuedPreview]`（最多前 3 条，每条 id?（旧记录无 id 则 nil）、text 前 80 字、imageCount、attachmentCount、hasQuote、origin）；`draftUpdatedAt`（inputDraft.updatedAt 或队列 record.createdAt 最新）；`hasAnything`。
  - 规则：排除空草稿（A-19 保存时已有空态 nil，但旧数据可能全空）；排除 `deletedAt != nil`（调用方传活跃列表）；不读取 `images` 的 base64 内容（只计数）；附件只计数/不读 `text` 正文；`inputDraft.text` 截断显示；不包含系统/模型提示。
- `filter(summaries, query:)`：大小写不敏感匹配标题、draftPreview、queuedPreview（不含附件正文/base64）；搜索空=全部；按 `draftUpdatedAt ?? updatedAt` 倒序、再 id 稳定排序；最多返回 200 条（`maxItems=200`）。
- `clear(conversation:mode:) -> Result<Cleared, ClearFailure>`：`mode = .draft | .queue | .all`；返回 `Cleared { draft: Bool, queued: Int, updated: Conversation }`；如果对应项不存在返回 `.nothing`（不写）；清除 `.draft` 置 `inputDraft=nil`；`.queue` 置 `queuedDraftRecords=nil` 且 `queuedMessages=nil`；`.all` 二者全清；保持 `messages/planSteps/title/...` 与所有 Optional 字段逐项不变（roundtrip 断言）；不触碰附件文件/归档文件。
- `summaryText` 不生成；UI 做本地化。

**Store / Service**：`Features/Agent/AgentConversationDraftCenterService.swift` — `@MainActor enum`
- `snapshot(query:, includeAllProfiles?) -> [Summary]`：从 `ConversationStore.shared.conversations` 取活跃会话（可按当前 `AgentSessionStore` profile 过滤；无参数默认全部/按调用方）；调用 Core；不读取归档/不做全文搜索。
- `isLive(conversationID:) -> LiveInfo?`：通过 `AgentScheduler.shared.liveSessions()` 查该会话是否被任意窗口装载（复用 `AgentHistoryListView` 的 live 逻辑思路，带 window title/busy）；供 UI 标记与拒绝丢弃。
- `discard(conversationID:, mode:, confirm:) -> Result<DiscardReceipt, Failure>`:
  - `confirm != true` → `confirm-required`；
  - 会话不存在/已删除 → `conversation-not-found`；
  - `isLive != nil` → `conversation-active`（零写；提示打开会话操作，避免与活跃保存竞争）；
  - 调用 Core 计算 updated；若 `nothing` → `no-draft`；
  - 写盘：使用 `DiskStore.saveWithBackup(updated, key: "conversation-\(id)")`（备份现有 `.json.bak`）后更新 `ConversationStore.conversations` 内存并发布；对写盘失败/回读不一致（Service 可 `DiskStore.load` 校验，若异步防抖则用 `flush`/同步 helper——0-day 核对 DiskStore 提供同步回读或改为直接原子写+备份）返回 `write-failed` 且恢复内存旧值；不删归档、不改其他会话。
  - `ConversationStore` 新增 `applyDraftClear(_ updated: Conversation)` 或 `save` 复用（保留内存 upsert + 排序不变？清除草稿不应改变会话 `updatedAt` 排序？默认保持原 updatedAt 不变，只改 draft 字段——避免“丢弃草稿把会话顶到最前”；Core 不改 updatedAt；`ConversationStore` 保存后按当前排序规则可能不重排，保证列表顺序不跳）。
- 不修改 session 内当前会话；E2E 需等 500ms debounce/重启验证。

**UI**：`Features/Agent/AgentConversationDraftsSheet.swift` — `DesireSheetScaffold`（640×600，`scrollsContent` 默认可滚动，标题 `Drafts & Queued Messages`，副标题说明仅本机未发送内容；打开不会发送）
- 顶部 SearchField（`agent.drafts.search`）+ scope segmented `All / Draft / Queued`（可选简单 Picker）。
- 列表行（`agent.drafts.row.<conversationID>`）：标题、更新时间、徽标 `Draft` / `N queued`、草稿预览 1–2 行、附件/图片计数摘要（不显示正文）、若活跃显示 `Open in <window>` 徽标；按钮 `Open`（调 `onOpen(id)` 关闭 sheet 并由 history onSelect 加载）与 `Discard…` 菜单（Draft / Queue / All；活跃会话禁用并 help 说明先去会话里清空，或只保留 Open）。丢弃点击先弹确认 alert（说明将清空数量和无法恢复？有 `.bak` 但 UI 可写“清除本地未发送内容，不会删除已发送消息/归档”），确认后调 Service，显示成功 notice 并刷新列表；错误 notice 显示 `conversation-active` 等本地化消息。
- 空态 `DesireSheetEmptyState` 风格（无草稿时提示“Drafts you type in any conversation appear here.”）。
- 修改 `AgentHistoryListView`：
  - Header 增加 `Drafts` 按钮（图标 `square.and.pencil`，如有草稿可显示数量 badge；AX `agent.drafts.open`），点击 `.sheet` 打开上面的 Sheet；sheet 的 `onOpen` 调 `onSelect(id)`（必要时先切回聊天）；Sheet 关闭后刷新。
  - ConversationRow 增加紧凑草稿/队列徽标（`Draft`、`N queued`，AX `agent.history.draftBadge.<id>`），数据由 `AgentConversationDraftCenterCore` 摘要得出；不改变现有行高/标题/右键行为；现有历史搜索仍按旧逻辑，不把草稿纳入会话全文搜索（避免语义变更）。
- 三语：所有新文案进 `Localizable.xcstrings`；`DesireSheetNotice/EmptyState` 复用现有组件；AX 标识如上述。

**桥（`AutomationServer+V0949.swift`；DEBUG 播种）**

- `GET /agent/drafts?query=&profile=` → `{ok, count, items:[{conversationID,title,updatedAt,hasDraft,draftPreview?,draftImageCount,draftAttachmentCount,queuedCount,queued:[{textPreview,imageCount,attachmentCount,hasQuote,origin}],active,window?}]}`；仅计数/截断预览，绝不含 `images` base64、附件 `text`、归档全文；最多 200 条。
- `POST /agent/drafts/discard {conversationID, mode:"draft"|"queue"|"all", confirm:true}` → `{ok, draft:bool, queued:int, conversationID}`；错误 `confirm-required`、`conversation-not-found`、`conversation-active`、`no-draft`、`invalid-mode`、`write-failed`。
- DEBUG 仅 `POST /diag/conversation-drafts {action:"seed"|"clear", conversationID?, title?, draft?, queued?}`：写入独立数据目录的会话文件（不触碰当前会话；参数限制大小/数量，不含真实用户数据），用于 E2E 构造草稿/旧 `queuedMessages`/活跃/非活跃组合。

### 2.4 状态机、真值表与错误码

**UI/服务状态**：`idle → loading(snapshot) → ready(list) → confirming(mode,id) → discarding → success/error → ready`；`open` 直接回调历史页加载会话。

**真值表**

| 场景 | 结果 |
|---|---|
| 非活跃会话，有 draft，mode=draft，confirm=true | 清 `inputDraft`，保留队列/消息/标题/updatedAt；返回 draft=true, queued=0；写 `.bak` |
| 非活跃会话，有 queue，mode=queue | 清 `queuedDraftRecords` + 旧 `queuedMessages`，保留草稿；返回 queued=旧/新队列数 |
| 非活跃会话，mode=all | 全清；返回数量；保留已发消息/归档/计划/审批快照 |
| 活跃会话（任意窗口 live） | `conversation-active`，零写；UI 禁用/提示打开会话 |
| 不存在/已软删会话 | `conversation-not-found`，零写 |
| confirm 缺失/false | `confirm-required`，零写 |
| 没有匹配草稿/队列 | `no-draft`，零写 |
| 写盘前/后失败 | 内存不变（或回滚），旧文件/`.bak` 保留，`write-failed` |
| 旧会话只有 `queuedMessages` 无 `queuedDraftRecords` | 摘要 queuedCount=旧数组数、preview 取文本；丢弃清 `queuedMessages` |
| 草稿 images/attachments 很大 | 摘要只计数量/截断文本；不读 base64 内容进 UI/桥 |
| 查询无命中 | count=0/空态；不改数据 |

**错误码**：`confirm-required`、`conversation-not-found`、`conversation-active`、`no-draft`、`invalid-mode`、`invalid-query`（超长）、`write-failed`。

### 2.5 UI 线框

```
Drafts & Queued Messages (Sheet)                [Close]
┌──────────────────────────────────────────────────────────┐
│ 🔎 Search drafts…                  [All] Draft  Queued   │
│  ┌────────────────────────────────────────────────────┐  │
│  │ Release notes follow-up            [Draft] 2 queued│  │
│  │ "Need to verify the pricing table before sending…"  │  │
│  │ ✎ 2 images · 📎 1 attachment · queued: 2           │  │
│  │                       [Open]  [Discard ▾]           │  │
│  ├────────────────────────────────────────────────────┤  │
│  │ Weekly report draft        (Open in Window 2)      │  │
│  │ "[Quoted] ..."                          [Open]     │  │
│  └────────────────────────────────────────────────────┘  │
│  [empty: Drafts you type in any conversation appear here]│
└──────────────────────────────────────────────────────────┘

History header: [History  3]  ... [Drafts 2] [Select] [...] 
History row:    title   [Draft] [2 queued]  updatedAt
```

### 2.6 性能与安全预算

- `snapshot` O(会话数)；不扫描归档文件、不解析 base64、不复制附件；最多 200 行；预览截断 120 字，队列预览最多 3 条×80 字；单次调用不读盘（ConversationStore 内存是最新草稿来源）。
- 丢弃只允许非活跃会话；活跃检查覆盖所有窗口 `liveSessions`；写入前 `.bak`，回读/失败回滚；不清归档、不删附件引用文件（避免误删已引用内容）；不更新 `updatedAt`/不触发同步墓碑；不参与同步域。
- 桥不返回原始图片/附件内容；日志不记录草稿正文/附件名；删除操作要求 `confirm:true` 且幂等（重复丢弃返回 `no-draft`）。

### 2.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | 摘要/过滤/数量/预览截断/不读 base64/clear 三模式/保留字段/旧 queuedMessages | `AgentConversationDraftCenterCore` 加入 `tests/run.sh` SOURCES + `testV0949Core` |
| Service | snapshot/live 检测/active 拒绝/保存回滚/`.bak`/内存同步 | E2E：seed 2 会话（1 active/1 inactive）+ 旧格式 + rich images/attachments；GET 无 base64；discard active 拒绝；inactive 后文件/内存/重启生效 |
| UI | History header 按钮/行徽标；Drafts Sheet 搜索/筛选/打开/丢弃确认/空态/错误 | 快照 `agentdraftcenter`; AX/点击；触发丢弃后重启恢复；活跃禁用/提示 |
| 桥 | GET /agent/drafts、POST discard、DEBUG seed | 字段白名单断言（响应字符串不含 `data:image`、附件正文）；错误码；重复丢弃 no-draft |
| 定向 E2E + 回归 | `agent-draft-center`；回归 `agent-draft-persistence`（A-19）、`agent-chat-outline`、会话导出/搜索、`conversation-fork*` | 新定向全绿，旧草稿/队列恢复与聊天 UI 不回归 |

### 2.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 丢弃活跃对话草稿导致运行中输入丢失 | `conversation-active` 拒绝；UI 对活跃行禁用丢弃并提示先打开会话；所有窗口 live 检查 |
| 写失败/崩溃造成会话文件坏 | `saveWithBackup` 保留 `.bak` + 原子替换 + 回读；失败恢复内存；损坏字段旧解码已宽容 |
| 隐私（草稿/附件内容进桥/快照） | 只输出计数/截断预览；不读 base64/附件正文；E2E 字符串断言；日志不记正文 |
| 列表/徽标性能或界面回归 | 摘要只遍历内存；200 条上限；不改历史搜索/行高；回归历史列表快照/AX |
| 旧会话 `queuedMessages` 与新 `queuedDraftRecords` 不一致 | 摘要以 records 优先、否则旧数组；丢弃 queue 同时清两者；Core 断言旧格式清空后再读为 nil |

**依赖与顺序**：依赖 A-19 数据结构与 `ConversationStore`/`AgentScheduler` live 查询；不改 `AgentSessionStore` 保存逻辑（仅可能提取共存 helper）；排在 A-19 之后，和 B-22 并行；避免与 F-20 共享文件（`AgentHistoryListView` 只加 UI 入口，F-20 在 Settings）。

---

## 3. ③ 融合 F-20：DPP 更新偏好与发布者信任/版本钉住管理（L，P0 旗舰；兼 ⑪ DPP 盘点）

### 3.1 用户场景

- 用户遇到适配器更新预检（F-19）后：想暂时忽略某个已知有问题的更新、不被每日检查反复打扰；想撤销/信任某个发布者公钥、管理当前适配器的版本钉住（最低允许版本），而不是只能调用桥端点。
- 用户导入/更新一个已签名但来自未信任公钥的远程适配包时，当前只得到 `untrusted-key` 错误；希望在确认指纹后通过 UI 明确信任该发布者，再重试预检/安装。签名无效/未签名/低于固定版本必须继续被拒绝，不能被“信任”绕过。
- 运维/迁移设置页时需要解释：当前哪些公钥被信任、哪些适配器钉住何版本、哪个更新被忽略以及如何恢复提示。

### 3.2 现状依据（2026-12-22 `main` `a781c8ab` 复核）

- **EXISTS（信任/钉住内核）**：`DPPAdapterTrustStore` 持有 `keys`（fingerprint/label/trustedAt）与 `pins`（adapterName→version），持久化 `dpp.adapterTrustKeys`/`dpp.adapterPins`，提供 `trust/revoke/pin/unpin/pinnedVersion/bridgeState`（`Features/Agent/PageProtocol/DPPAdapterTrustStore.swift:8-72`）；桥 `GET/POST /dpp/adapter-trust` 已存在（`AutomationServer.swift:1502-1503,3965-3967`）。
- **EXISTS（校验与拒绝语义）**：`DPPAdapterStore.prepareUpdatePayload` 计算 `signatureState`/`signerFingerprint`/`pinState`，安装共用 payload（`DPPAdapterStore.swift:489-525`）；`verifiedPayload` 拒绝 `unsignedRemote`/`untrustedKey`/`invalidSignature`（`:560-580`）；`enforcePin` 拒绝 incoming version ≤ pinned（`:582-589`）；`installPreparedRemoteUpdate` 只持久化已校验预览（`:526-535`）。
- **EXISTS（更新检查/通知）**：`DPPAdapterUpdateMonitor` 每小时 tick，按日 due 检查 https source，notify `updateAvailable`（`DPPAdapterUpdateMonitor.swift:55-121`）；`DPPAdapterUpdateChecker.Result` 只有 name/status/message（`DPPAdapterUpdates.swift:8-14`），未带远端摘要/版本；无 ignored 存储/跳过通知逻辑。
- **PARTIAL（UI 缺失）**：`DPPSettingsSection` 适配器行有启停/Verify/Check Update/Export/History/Selector Health/Delete（`DPPSettingsSection.swift:348-445`），更新报告有 Review Update/Install Update（`:502-555`），但无信任/钉住管理入口、无忽略更新入口、无撤销钉住/信任 UI；`DPPAdapterUpdatePreviewSheet` 只显示 `Signature`/`Pin` 文本（`DPPAdapterUpdatePreviewSheet.swift:31-40`）。
- **MISSING**：`ignore` 摘要存储、忽略后的通知/徽标语义、信任管理 Sheet、版本钉住管理 UI、untrusted key 错误后的显式信任引导；`DPPAdapterUpdateChecker` 不返回 digest。

### 3.3 设计契约

**纯逻辑 Core**：`Features/Agent/PageProtocol/DPPAdapterUpdatePrefsCore.swift` — `nonisolated enum DPPAdapterUpdatePrefsCore`

- `IgnoreEntry: Codable, Equatable { digest: String (64 hex lowercase), version: Int?, ignoredAt: Date }`；`Prefs { ignored: [String: IgnoreEntry] }`（key=adapter name，最多 100 项；adapter name 非空长度≤80；digest 必须 64 hex，version 若存在 ≥1）。
- `validDigest(_:) -> Bool` / `canonicalDigest(_:) -> String?`（lowercased trim；拒绝非 hex/长度≠64）。
- `shouldIgnore(prefs, name, remoteDigest) -> Bool`：仅 digest 完全相等时忽略；**不修改**其他适配器；版本号相同但 digest 不同 → 不忽略（内容变了重新提示）。
- `setIgnored(_ prefs, name, digest, version?, now) -> Prefs`（替换旧 ignore for name；超 100 项移除最旧 ignoredAt 或拒绝 `prefs-limit`——Core 返回 Result 更好）；`clearIgnored(_ prefs, name) -> Prefs`。
- `decode/encode`：手写 `decodeIfPresent`，旧/缺失/损坏项丢弃不崩，不合法 digest 过滤；schema 版本字段可选 `schemaVersion=1`（或固定 key 校验）。不存任何密钥/远端正文。

**Store**：`Features/Agent/PageProtocol/DPPAdapterUpdatePrefsStore.swift` — `@MainActor final class ...: ObservableObject`
- `static let shared`；`@Published private(set) var prefs: Prefs`；持久化 `DiskStore.load/save` key `"dpp.updatePrefs"`（或 AppPrefs data；用 DiskStore 普通本地配置，不进同步/备份域；与 TrustStore 一致）；`init` 载入 recovers corruption to empty。
- `ignoredDigest(for name:) -> String?`；`ignore(name:, digest:, version?) -> Result<Void, Failure>`；`clear(name:)`；`isIgnored(name:, digest:) -> Bool`；`allIgnored() -> [(name, IgnoreEntry)]`；`bridgeState()` 返回 `{ignored: ...}`（仅 digest前缀? 返回完整 digest 给本地桥/设置 UI 可接受；不涉及秘密；决定返回 digest 完整方便调试，但文档说明本地配置）。
- 修改 `DPPAdapterUpdateChecker.Result`：增加 `remoteDigest: String?`、`remoteVersion: Int?`（默认 nil；兼容现有构造/Equatable）；`check` 成功后用 `DPPAdapterUpdateCore.digest(remote)`（规范化 packager digest，非 raw bytes——注意当前更新比较用 `DPPAdapterUpdateCore.hasUpdate(local:remote:)` 的规范化 digest；忽略也应绑定规范化 remote digest；注释清晰）。失败/upToDate 也返回可选 digest（upToDate 可不忽略）。
- 修改 `DPPAdapterUpdateMonitor`：`checkNow` 成功后 `reports` 记录结果；`notifyUpdates` 对 `updateAvailable` 且 `DPPAdapterUpdatePrefsCore.shouldIgnore` 命中时跳过通知/不写 notifiedDays（或记录不通知）；`payload()` 每行增加 `ignored: Bool`、`remoteDigestPrefix?`、`remoteVersion?`；`checkNow`/`payload` 不产生系统通知。`checkNow` 仍真实检查（发现内容变化/新 digest 自动解除忽略提示）。
- 修改 `DPPAdapterUpdatePreviewService` / `DPPAdapterStore`：不改信任/固定版本/安装语义。`preview`/`apply` 报错类型保留；`ImportError.untrustedKey(fingerprint)` 消息包含指纹（已有）；预览 Sheet 增加可选 `pinState`/`signatureState` 说明。可导出 `DPPAdapterUpdatePreviewCore.validateRemoteName` 不变。

**UI**

1. `Features/Agent/PageProtocol/DPPPublisherTrustSheet.swift` — `DesireSheetScaffold`（680×620，标题 `Publisher Trust & Version Pins`，副标题说明“公钥用于验证远程更新包；固定版本只允许升级到更高版本；改动不改协议/适配包内容”）
   - Section `Trusted Publisher Keys`：列出 `DPPAdapterTrustStore.shared.keys` 按 fingerprint 排序，每行显示 label（无则“Unnamed key”）、fingerprint（等宽、中间截断/可复制）、trustedAt；`Revoke` 按钮 → 确认 alert（说明撤销后该发布者签名的新/旧更新会报 untrusted-key；不删除已安装适配器）→ `revoke(fingerprint:)`；空态 `DesireSheetEmptyState` 说明通过导入/更新错误中的指纹或下方“Trust Fingerprint…”添加。
   - Section `Manual Trust…`：TextField fingerprint + optional label；校验 `sha256:` + 64 hex（或 64 hex；统一规范化 lowercase 带/不带前缀与 TrustStore key 一致——0-day 核对实际 key 格式：`DPPAdapterSigningCore` 输出 `sha256:<hex>` 或 hex？按代码为准，Core helper `isValidFingerprint` 支持实际格式）；`Trust…` 按钮 → 确认 alert（显示完整指纹）→ `trust(fingerprint:label:)`；错误 inline（`invalid-fingerprint`/`already-trusted`? 可幂等更新 label）。
   - Section `Version Pins`：列出有 `sourceURL` 的适配器（以及已有 pin 的）逐行显示名称、当前安装版本（`adapter.version` 或“未声明”）、pin 状态（`pinned ≥ N` / `unpinned`）；提供 `Pin Current`（当前 version 非 nil 时可用，写入 `pin(name:version)`；若 version nil 禁用并 help 说明）；已有 pin 显示 `Unpin`；若历史版本可列出（可选使用 `DPPAdapterHistoryStore` 有效快照版本去重，最多 8）+ 选择某个版本 `Pin vN`（若不做历史下拉则至少当前版本 + unpin；0-day 核对 API；计划默认支持当前版本与有效历史版本的 Menu，找不到历史则只当前/手动输入禁用）。
   - 变化立即刷新；不修改任何适配器/不触发更新检查；AX 标识 `dpp.trust.*`, `dpp.pin.*`；sheet AX `dpp.trust.sheet`。
2. 修改 `DPPSettingsSection`：
   - `Third-Party Adapters` 区域按钮行增加 `Trust & Pins…` 按钮（AX `dpp.trust.open`）打开 Sheet；显示已信任公钥数/已钉住数紧凑摘要（`N keys · M pinned`）。
   - 适配器行：若 pinned 显示锁图标/“min vN”徽标（help 说明固定版本）；若 `updateMonitor.reports[name].status == .updateAvailable` 且被 ignore，更新图标变灰且 help 显示“Update ignored — content matches an ignored package”，报告弹层显示 `Ignored` 与 `Show Again` 按钮（调用 prefs clear，重新出现提示；不安装）；若 updateAvailable 未忽略，在报告弹层增加 `Ignore This Update` 按钮（需要 report.remoteDigest；调用 prefs.ignore）。错误 alert 若是 `untrusted-key(fingerprint)` 增加按钮 `Trust Signer…` → 打开 Trust Sheet 并预填指纹/或确认框（确认后才 trust；取消零写）。
   - 保持 `Review Update…`/`Install Update` 语义；不自动 trust、不自动 pin、不自动 install。
3. 修改 `DPPAdapterUpdatePreviewSheet`：
   - `Signature`/`Pin` 行展示具体状态（`signed-trusted`/`signed-untrusted`/`invalid-signature`/`unsigned-local-only` 等）与“Trusted key”/“Untrusted key”；若 `pinState` 为 `upgrade`/`same`/`downgrade` 显示说明；增加 `Pin Current…`? 预检是在更新前，目标当前安装版本；在预检页可提供 `Pin Installed Version` 或跳转 Trust Sheet；保持安装按钮只按现有 confirm/risk 门控。若签名来自未知 key 但预检在 prepare 阶段已拒绝，不会到此 Sheet；本地 signed-untrusted 夹具（如 DEBUG）显示提示但不自动安装/仍需显式 confirm。
   - 忽略更新入口也可放在此 Sheet footer `Ignore This Update`? 需要 remoteDigest/version；可在预览页 footer 放 `Ignore` 次按钮，点击保存后 dismiss 并提示；不改安装规则。默认放在 Settings 报告弹层 + preview sheet 可选。为减少 UI 面，计划：Settings 报告弹层 + preview sheet 各一个 ignore 按钮（共用 `updatePrefs.ignore`）。

**桥 / 文档**

- 新增 `GET /dpp/adapters/update-prefs` → `{ok, ignored:[{name,digest,version?,ignoredAt}]}`；
- `POST /dpp/adapters/update-prefs {action:"ignore"|"clear", name, digest?, version?}`（ignore 仍需 valid digest；clear 幂等）→ 返回 prefs state；错误 `invalid-input`、`adapter-not-found`（ignore 对已装适配器? 允许对任意未来 adapter name? 限制已存在适配器避免垃圾：`adapter-not-found`）、`prefs-limit`、`invalid-digest`、`confirm-required`? clear 无需 confirm（只影响提示）但文档说明；ignore 不改适配器/信任/钉住。
- 扩展 `GET /dpp/adapters/update-monitor` payload 行 `ignored`/`remoteDigestPrefix`/`remoteVersion`；现有 `/dpp/adapter-trust` 维持原语义（已有 ep/文档补 UI 说明）；不改已有端点参数。
- 更新 `docs/BRIDGE.md`、ep 目录（`AutomationServer+V0949.swift` `v0949EndpointCatalog` merged into GET /）；`tests/check-routes.py` 扫描新文件；不新增同步域、不写 Keychain。

### 3.4 状态机、真值表与错误码

**忽略状态机（每适配器）**：`no-ignore` --ignore(digest)→ `ignored(digest)` --remote digest changes→ `stale-ignore(not matching; effectively active)` --clear→ `no-ignore`；`stale-ignore` 在下次 successful check 时被新 updateAvailable 提示，旧 ignore 记录保留直到用户 clear/新 ignore 覆盖。

**信任/钉住状态机**：`no keys` --trust(valid fingerprint, confirm)→ `trusted` --revoke(confirm)→ `no keys`；`unpinned` --pin(version>0)→ `pinned(N)` --unpin→ `unpinned`。所有写操作要求用户显式点击/确认；非确认桥 action 返回码。

**真值表**

| 场景 | 行为/结果 |
|---|---|
| 适配器更新 remote digest == ignored.digest | 自动检查不弹通知；Settings 报告标记 `ignored`；手动 Review/Install 仍可用（若签名/固定版本/confirm 合法） |
| remote digest != ignored.digest | 不忽略，重新提示 updateAvailable（旧 ignore 不匹配） |
| ignore 对未安装适配器/非法 digest | `adapter-not-found` / `invalid-digest`；零写 |
| ignore 超过 100 项 | `prefs-limit`；零写（不淘汰旧记录，安全优先） |
| clear ignored 不存在 name | 幂等成功、prefs 不变 |
| trust 指纹非法/格式错 | `invalid-fingerprint`；零写；不触发 network |
| trust 现有指纹（改 label） | 更新 label/保留 trustedAt? 幂等；不重复建 key |
| revoke 不存在指纹 | 幂等成功/不变（或 `not-found`；默认幂等 true 返回 `changed:false`） |
| pin 无 version 的适配器/version ≤0 | `adapter-version-missing` / `invalid-version`；零写 |
| incoming version ≤ pinned | 既有 `version-pinned` 拒绝（F-19 不变，不因 UI/ignore 放宽） |
| remote signed-untrusted | `untrusted-key(fingerprint)`；UI 提供 Trust Signer… 确认后才写入 trust；零自动信任；重试需用户重新触发预览 |
| remote unsigned（remote=true） | 既有 `unsigned-remote` 拒绝；不因 trust/ignore 放行 |
| 固定版本后更新仍高版本 | 允许预检/安装（pin 是下限，按现有语义；UI 文案准确解释） |

**错误码**：新增偏好层 `invalid-digest`、`prefs-limit`、`adapter-not-found`、`invalid-fingerprint`、`adapter-version-missing`、`invalid-version`、`confirm-required`（仅 UI 交互保护用）；沿用 DPP 现有 `untrusted-key`/`version-pinned`/`unsigned-remote`/`invalid-signature`/`plan-expired`/`plan-changed` 等，不改变其语义。

### 3.5 UI 线框（文字）

```
DPP Settings · Third-Party Adapters
[Author…] [Import] [URL] [Trust & Pins…]   N keys · M pinned
Adapter row: [toggle] v2ex  hosts…  [min v3 🔒]  [verify] [check-update (gray if ignored)] [export] [history] [health] [delete]
Update report popover:
  Update available · A newer package is available…
  [Review Update…] [Install Update] [Ignore This Update]   (or Ignored + [Show Again])

Publisher Trust & Version Pins (Sheet)
┌──────────────────────────────────────────────────────────┐
│ 🔐 Publisher Trust & Version Pins                 [Close] │
│ Trusted Publisher Keys                                   │
│  sha256:ab12…  Sample Publisher   trusted 2026-12-22    │
│                                              [Revoke]    │
│  (empty) No publisher keys trusted yet.                  │
│  Add fingerprint: [sha256:…                           ]  │
│  label: [optional]                              [Trust]  │
│ Version Pins                                             │
│  v2ex   installed v2   [min v2 🔒]  [Unpin]             │
│  juejin installed v1   unpinned     [Pin Current]       │
└──────────────────────────────────────────────────────────┘
```

### 3.6 性能与安全预算

- Prefs ≤100 条 JSON <64KB；读取/写入 O(1)/O(n) 极小；不存密钥包/私钥/公钥正文；仅 fingerprint/label/trustedAt 既有存储 + digest/version/ignoredAt 新存储。
- 信任只能来自显式确认；从错误弹窗 `Trust Signer…` 必须展示完整指纹并要求确认；不允许从远程响应自动 trust；不改 `verifiedPayload`/`enforcePin`/`installPreparedRemoteUpdate` 任何放行条件；所有渲染文本截断 label≤80、fingerprint 校验格式；忽略 digest 精确匹配（无前缀/模糊匹配避免误忽略）。
- 设置页更新报告轮询不额外网络；检查仍由现有 `checkNow` 触发；忽略不阻断检查（才会发现 digest 变化）；UI 在 `--automation` 不弹系统通知已有守卫不变。
- 新文件/端点不引入后台线程/大文件；`DPPSettingsSection` 是大文件，计划把新 Sheet/核心放独立文件，设置页只加按钮/状态引用，避免整文件大改；桥逻辑放 `AutomationServer+V0949.swift`。

### 3.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | Ignore prefs 校验/规范化/相等/限额/编解码旧/损坏宽容；fingerprint/version 校验 helpers | `DPPAdapterUpdatePrefsCore` 进 `tests/run.sh` SOURCES + `testV0949Core`；harness 断言 digest mismatch、超限、损坏、非 hex、序列化往返 |
| Store/Checker 接线 | Result 增 digest/version；Monitor 跳过忽略通知、payload ignored；Prefs Store 持久化 | E2E：装 fixture 适配器/本地签名包→check 产生 digest→ignore→monitor/check 报告 ignored、无新通知历史；内容变化新 digest→恢复提示；重启 ignore 仍在；clear 后恢复 |
| Trust/Pin UI | Trust Sheet 列表/信任/撤销/钉住/解除；Settings 入口与摘要；错误 untrusted-key 的 Trust Signer 确认；preview sheet 状态/忽略按钮 | 快照 `dpptrust`；AX 操作 trust/revoke/pin/unpin + alert 确认；无自动写断言；桥状态核对；既有 `dpp-adapter-signing`、`dpp-adapter-update-preview`、`v0948-deep` 回归 |
| 桥/文档 | update-prefs 端点、monitor payload 扩展、ep 目录、BRIDGE | `check-routes.py`；E2E 桥 ignore/clear/错误码；响应无密钥/包内容 |
| 定向 E2E | `dpp-adapter-update-prefs`：本地签名 fixture 包 + `POST /diag/dpp/update/preview-local`/正式 trust/pin；验证 ignore 不阻断手动安装、untrusted 仍拒绝、pin 仍拒绝、UI 快照/状态 | 新定向 ≥14 断言；0 自动 trust / 0 自动 install / 0 签名绕过 |

### 3.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 信任/固定版本语义被 UI 绕过 | 不改 Store 校验函数；E2E 断言 untrusted/unsigned/version-pinned 仍拒绝；所有 trust/pin 仅显式动作+确认 |
| 忽略逻辑误隐藏重要安全更新 | 忽略仅匹配精确规范化 digest；不阻止手动预检；内容变化即失效；UI 显示 ignored 状态与 Show Again；Clear 后恢复提示 |
| 忽略列表无限增长/损坏 | 100 上限拒绝写入；decodeIfPresent + 过滤非法项；损坏回落空；Core tests |
| Settings 巨型 SwiftUI 文件回归/编译慢 | 新 Sheet/Store 独立文件；只增量改 Settings 行与按钮；构建不并发；跑截图/AX 回归 |
| 指纹/标签格式与既有存储不一致 | 0-day 核对 `DPPAdapterSigningCore` 输出与 TrustStore key 格式；Core 规范化/校验；读取后展示原样 |
| `untrusted-key` 流程 UX 让用户误以为可自动信任 | 错误 alert 二级确认展示完整指纹 + 明确“仅未来包验证”，默认按钮 Cancel；不自动重试/安装 |

**依赖与顺序**：依赖 F-19（已完成）与现有 TrustStore/HistoryStore/UpdateMonitor；`DPPAdapterUpdateChecker.Result` 新字段需回归现有调用/测试。0-day 先核实际 fingerprint 格式、remote digest 计算与 `DPPAdapterHistoryStore` API；若 `untrusted-key` 未携指纹则只补错误携带指纹（不改拒绝）。批次 1（旗舰先做 0-day + Core/Store/桥），UI 批次 2；与其余项无共享源码冲突（除 `AutomationServer+V0949.swift` 追加）。

---

## 4. ④ 自动化 W-21：定时工作流完整周期编辑与无损更新（M）

### 4.1 用户场景

- 用户把工作流排到每周一 09:00、每月 1 号或某个一次性时间，打开「Schedule…」时却只能看到每小时/每日 09:00/18:00 三个 preset，且保存后周期被悄悄改成每小时；用户希望所有已有 `ScheduledTask.Recurrence` 模式都能在 UI 里编辑、预览下一次运行、保存后不丢任务信息。
- 用户已有带输入配置（W-20）、事件触发器、上次运行结果/失败重试设置的定时工作流；编辑周期时不应清空输入/触发器或换 task id 导致历史断档。

### 4.2 现状依据（2026-12-22 `main` `a781c8ab` 复核）

- **EXISTS（模型五模式）**：`AgentScheduler.ScheduledTask.Recurrence` 已支持 `everyMinutes/daily(weekday?)/weekly(weekday,hour,minute)/monthly(day,hour,minute)/once(at:)`（`Features/Agent/AgentScheduler.swift:20-28`）；`recurrenceText` 与 `ScheduleDue` 调度支持（`:127-...`，`Features/Agent/ScheduleDue.swift:15` 起；`scheduleRule` `AgentScheduler.swift:1868`）。
- **EXISTS（存储 API 但不保身份）**：`scheduleWorkflow(_:recurrence:trigger:inputs:)` 先 `removeWorkflowSchedule` 再 `addBuiltin`（`AgentScheduler.swift:577-600`），更新会换 task id/清 `lastFiredAt/lastResult` 以及未传的 trigger；`workflowSchedule(for:)`/`removeWorkflowSchedule` 已存在（`:601-610`）。
- **PARTIAL（Sheet 降级缺陷）**：`WorkflowScheduleSheet` 只有 `interval` 三选一 `hourly/daily09/daily18`（`Features/Workflows/WorkflowScheduleSheet.swift:9,47-54`）；`recurrenceKey` 把 weekly/monthly/once/其它 everyMinutes 全映射到 `"hourly"`（`:116-123`）；`recurrence` 只有 hourly/daily09/daily18（`:124-130`）；保存调用 `scheduleWorkflow(workflow, recurrence:inputs:)` 会覆盖原周期并清 trigger（`:132-144`）。这是本项要修的真实缺口。
- **EXISTS（输入预检）**：`WorkflowScheduleInputCore`（`WorkflowScheduleInputCore.swift:46-100`）与 `WorkflowScheduleSheet` 的 edges；保存必须继续走 `normalizedOverrides`/signature。
- **EXISTS（桥部分支持）**：`GET /workflow/schedules` 返回 recurrenceText/inputs/ready/reason（`AutomationServer+AgentData.swift:1232-1275`），`POST /workflow/schedule` 只接受 `everyMinutes`/`dailyAt`（`:1276-1345`）；无 weekly/monthly/once 结构入参，编辑已有自定义周期后通过桥也只能降级。

### 4.3 设计契约

**纯逻辑 Core**：`Features/Workflows/WorkflowScheduleRecurrenceCore.swift` — `nonisolated enum WorkflowScheduleRecurrenceCore`
- 直接使用 `AgentScheduler.ScheduledTask.Recurrence` 作为模型；提供 `Draft: Equatable, Sendable` 或直接校验函数：
  - `validate(_ recurrence, now, calendar) -> Result<Void, Failure>`：
    - everyMinutes: `n ∈ 5...10080`（沿用桥 min 5 与一周上限；若现有值 <5 或 >10080 编辑时展示但保存提示 `interval-out-of-range`；0/负非法）；
    - daily: hour `0...23`, minute `0...59`；
    - weekly: weekday `1...7`（Calendar 口径 1=Sunday），hour/minute 同上；
    - monthly: day `1...28`, hour/minute；
    - once: date 必须严格 > now（新建/保存要求未来；已禁用的过期 once 允许读取展示但 `save` 返回 `once-in-past`——UI 显示“Expired”并让用户选择新时间或换成其它模式）。
  - `roundTrip(_ recurrence) -> Draft`/`toRecurrence` 不丢模式；`isLossless` 测试入口。
  - `nextDescriptionParts`? 不需要；计算下一次触发可复用 `ScheduleDue.next` 或 `TaskCalendar.upcoming`? 0-day 核对公开 API；Core 提供简单 `nextRun(after:recurrence, now, calendar) -> Date?`（用 calendar 计算；对 everyMinutes 用 now + max(5,n)，对 daily/weekly/monthly/once 用日历 components；不与 `ScheduleDue` 重复调度语义，仅 UI 预览——可调用现有 ScheduleDue/TaskCalendar，避免分歧）。计划默认调用 `AgentScheduler.ScheduleDue` 的现有纯逻辑或 `TaskCalendar.upcoming`（0-day 核对签名）。
  - `needsReview`/inputs 校验继续由 `WorkflowScheduleInputCore` 负责，不复制。
- `mergeWorkflowSchedule(existing: ScheduledTask?, recurrence, inputs, workflow, now) -> ScheduleUpdatePlan`? 可以在 Core 中描述保存计划（保留 id/trigger/lastFiredAt/lastResult/retryLimit/dependsOn/timeZone 等，只替换 recurrence + inputs + signature），但 `ScheduledTask` 是 AgentScheduler 内部类型，Core 可接受/返回 `ScheduledTask`（跨文件 internal 可用）。或仅在 Store 实现保字段，不放进 Core；计划规定 Store 方法实现并用 harness 测试一个纯字段保留 helper? Core 只校验；Store 测试通过 E2E/unit maybe harness can build ScheduledTask? It's nested in @MainActor class but `nonisolated struct`? `ScheduledTask` declared inside `final class AgentScheduler`; can be used in Core? Better Core not depend on AgentScheduler; define its own `RecurrenceSpec` enum mirroring? Duplication risk. Alternative put `validate` in `WorkflowScheduleInputCore`? It already references Workflow. Hmm harness includes AgentScheduler? `tests/run.sh` SOURCES includes app files that are Foundation-only; AgentScheduler imports Combine/Foundation maybe in harness? Past harness includes many Swift files but not SwiftUI; `AgentScheduler.swift` may be in SOURCES? Let's check tests/run.sh SOURCES. Could see if AgentScheduler is included. But plan can define Core independent `WorkflowRecurrenceSpec` enum and conversion in Store to ScheduledTask.Recurrence. That is clean Foundation-only.
  - `WorkflowRecurrenceSpec: Equatable, Sendable { case everyMinutes(Int), daily(hour:Int,minute:Int), weekly(weekday:Int,hour:Int,minute:Int), monthly(day:Int,hour:Int,minute:Int), once(at: Date) }`; validation; `summaryKey`; conversion in Store. Tests all boundaries/roundtrip. Good.
  - `validate` returns Failure enum codes: `interval-out-of-range`, `invalid-time`, `invalid-weekday`, `invalid-day`, `invalid-date`, `once-in-past`; message localized in UI.
- `inputs`: no change to `WorkflowScheduleInputCore` except maybe helper `displayDefaults`? Keep.

**Store / Scheduler**
- `AgentScheduler` 新增 `@discardableResult func updateWorkflowSchedule(_ workflow: Workflow, recurrence: ScheduledTask.Recurrence, trigger: ScheduledTask.TaskTrigger? = nil, inputs: [String: String]? = nil, preserveTriggerIfNil: Bool = true) -> ScheduledTask?`:
  - 用现有 `WorkflowScheduleInputCore.normalizedOverrides` 校验并仅保留显式输入（filter empty? 沿用 `scheduleWorkflow` 逻辑）；失败返回 nil。
  - 查找 existing = `workflowSchedule(for: workflow.id)`；若存在：在**同一 task** 上修改 `recurrence`、`workflowInputs`、`workflowInputSignature`、可选 `trigger`（若传 nil 且 preserveTriggerIfNil 则保留原 trigger）；保留 `id/name/builtin/createdAt/lastFiredAt/lastResult/isEnabled/dependsOn/pendingSince/retryLimit/timeZone/profileID/containerID/...`；保存一次；返回更新后的 task。若不存在：走现有 `addBuiltin`（设置 inputs/signature；trigger 按参数）。
  - 现有 `scheduleWorkflow` 可委托到 updateWorkflowSchedule（保持 bridge/tool 行为；但修正未传 trigger 时保留既有 trigger 吗？对 bridge 显式传 trigger 或不传：现有语义可能希望不传清 trigger。计划：`scheduleWorkflow` 保持旧签名/兼容，内部新建或调 update 默认 `preserveTriggerIfNil: false`? Avoid breaking existing tests expecting trigger nil clears? Likely no tests. Simpler: `scheduleWorkflow` calls `updateWorkflowSchedule(..., preserveTriggerIfNil: trigger != nil)`? Hmm. Plan can state `scheduleWorkflow` remains behavior-compatible for new schedules; UI uses new `updateWorkflowSchedule` preserving existing trigger. Bridge uses `updateWorkflowSchedule` with `preserveTriggerIfNil: body["trigger"]==nil`. Good. We'll make explicit: legacy `scheduleWorkflow` retained for existing callers; new update path used by sheet and `/workflow/schedule` when `preserveTrigger` default true to avoid clearing triggers on recurrence-only edits. Need not overfocus.
  - 当编辑已有触发事件的任务且改周期：保留 trigger，运行由 OR/触发? Existing engine supports trigger + recurrence; untouched.
- 修改 `WorkflowScheduleSheet` 状态：`mode` enum + fields; onAppear 从 existingTask 精确回填（all 5 modes）；显示触发/时区只读信息（若 existing.trigger != nil 显示“Keeps existing trigger”）；显示下次运行时间（Core/next）；保存调用 `scheduler.updateWorkflowSchedule(workflow, recurrence: spec→Recurrence, inputs: explicit)`；不传 trigger → 保留；成功后 onChanged；Remove 保持。
- 修改 `WorkflowPanel` 的 `schedule(workflow, _ recurrence)`（`:333` 等）和菜单（`:267-280`）：
  - 快捷项保留但都走 update（避免清 trigger/重建 task）；在菜单/Sheet 提示完整周期在 `Schedule…`；选中已有计划时可按模式高亮或至少不覆盖错误。
  - `WorkflowPanel` 当前有 `Picker` lines 565/575 maybe schedule inputs? Don't disturb; ensure new Sheet used.

**UI 线框**（`WorkflowScheduleSheet` 改版，Scaffold 620×680，内容可滚动）
```
Schedule “<workflow>”
Repeat: ( Every N minutes | Daily | Weekly | Monthly | Once )
  everyMinutes: [N] minutes (5–10080)
  daily: [09]:[00]
  weekly: [Monday ▾] [09]:[00]
  monthly: Day [1] (1–28) [09]:[00]
  once: [2026-12-25 09:00]  (future only)
Next run: Mon, Dec 28 2026 09:00 (local)
[existing trigger note: Event trigger kept; publishing/quiet-hours settings unchanged]
Non-sensitive inputs …
[notice needs-review / sensitive / warnings]
[Remove Schedule]                         [Save Schedule]
```
- All new labels use `String(localized:)`/Text; AX IDs `workflow.schedule.mode`, `.interval`, `.weekday`, `.hour`, `.minute`, `.day`, `.once`, `.nextRun`, `.save`, `.remove`.

**桥 / 文档**
- `GET /workflow/schedules`: 每行增加 `taskID`（uuid string）, `recurrence: {kind:"everyMinutes"|"daily"|"weekly"|"monthly"|"once", everyMinutes?, hour?, minute?, weekday?, day?, at? (ISO8601)}`（同时保留 `recurrence` text key? Key collision: existing `recurrence` is text! Need avoid breaking contract. Rename new structured field `recurrenceSpec` or make `recurrence` object? Existing clients/tests expect `"recurrence": task.recurrenceText` likely. Keep `recurrence` text and add `"schedule": {...}` or `"recurrenceSpec": {...}`. Choose `schedule` object. Plan explicit `schedule:{kind,...}` and `timeZone?`, `trigger` kind/value? Only safe metadata; don't leak webhook token/secret! Important: `trigger` for webhook contains token/signingSecret — do not return secrets. Return only `triggerKind` / `hasTrigger` boolean. Good security note.
- `POST /workflow/schedule`: accept optional structured `schedule` object `{kind, everyMinutes?, hour?, minute?, weekday?, day?, at?}`; keep legacy `everyMinutes`/`dailyAt`; validate via Core and map to Recurrence; inputs as existing; trigger if provided uses existing rules (webhook token etc.) else preserve existing when updating. Return `{ok, workflowID, taskID, name, recurrence: text, schedule:{...}, nextRunAt?}`. Invalid `{error:"Error: interval-out-of-range" etc}`? Bridge convention existing returns `error` string; use `error` with `Error: ` prefix? Existing workflowSchedule returns `["error": "..."]` without Error prefix? Wait prior docs says error prefix; existing code returns `["error":"provide everyMinutes..."]`. Plan follow existing style/check tests; specify stable codes in `code` maybe. Use `{ok:false, code, error:"Error: ..."}` for new validation while keep old errors? Could mention preserve existing behavior, add `code`.
- No new Agent tool name; existing `scheduleWorkflow` tool (if any) unchanged; bridge only for automation/E2E. `docs/BRIDGE.md` update `/workflow/schedule`, `/workflow/schedules`. No synced fields.

### 4.4 状态机、真值表与错误码

**编辑状态机**：`idle(load existing)` → `editing(mode)` → `validating` → `saving` → `saved/closed` 或 `error(editing)`；`remove` → `removed/closed`。

**真值表**

| 现有周期/操作 | 打开 Sheet 回显 | 保存（不改模式） | 保存（改模式） |
|---|---|---|---|
| everyMinutes(15) | Every N=15 | 保持 15 | 新值 |
| daily(9,30) | Daily 09:30（不再四舍五入到 09/18） | 09:30 | 新值 |
| weekly(2,9,15) | Weekly Monday 09:15 | 保持 weekly | 合法新值 |
| monthly(28,23,59) | Monthly day 28 23:59 | 保持 monthly | 合法新值 |
| once(未来) | Once 显示日期/时间 | 保持 once | 未来新值 |
| once(过去，已禁用) | Once Expired（只读提示） | `once-in-past` 拒绝/零写 | 改成未来/其它模式可保存 |
| 非法值（hour 24 / weekday 0 / day 29 / interval 1 / at 过去） | UI 钳制/提示 | 拒绝并 inline 显示，不调 Scheduler | — |
| 已有 trigger/webhook + 只改周期 | 显示 keeps trigger | trigger 原样保留（含 token/secret） | 保留，除非桥显式传新 trigger |
| 已有 workflowInputs + 只改周期 | 输入回显 | 输入/签名保留或按当前显式覆盖重新签名 | — |
| 工作流定义改了（signature mismatch） | needs-review notice | 保存后签名更新（用户显式重存即审核）；否则调度仍按既有 needs-review 阻断 | — |
| 无现有 schedule，新保存 | 默认 hourly | 新建 task | — |

**错误码**：`interval-out-of-range`、`invalid-time`、`invalid-weekday`、`invalid-day`、`invalid-date`、`once-in-past`、`invalid-schedule`、`sensitive-steps`/`sensitive-input-forbidden`/`unknown-input`/`missing-required-input`/`invalid-input`/`too-many-inputs`（来自 `WorkflowScheduleInputCore`，保持不变）、`workflow-not-found`、`could-not-schedule`。

### 4.5 UI 线框

```
Workflow Schedule Sheet (replaces 3-preset picker)
┌──────────────────────────────────────────────────────────┐
│ ⏰ Schedule “Load more”                           [Close] │
│ Runs off-screen without the model; only non-sensitive     │
│ declared inputs can be set.                               │
│ Repeat: [Every N minutes] Daily  Weekly  Monthly  Once    │
│   Every [15] minutes (5–10080)                            │
│   Next run: in 15 minutes (local)                         │
│ [notice: existing trigger kept / workflow definition changed]│
│ Non-sensitive inputs [city____] [limit____]               │
│ [error notice]                                            │
│ [Remove Schedule]                     [Save Schedule]     │
└──────────────────────────────────────────────────────────┘
```

### 4.6 性能与安全预算

- 校验/日期计算 O(1)；下一次运行仅本地 Calendar；无网络/无文件扫描；sheet 输入 ≤ workflow declared inputs（沿用 `WorkflowInputsCore.maxInputs`）；不增加持久字段（沿用 Optional `workflowInputs/workflowInputSignature`）；不写敏感值（Core 拒绝 sensitive steps/inputs 保持）。
- 更新已有任务不重建 id、不丢 trigger/依赖/时区/预算/追加字段；保存单次 `save()`；不改其他任务；不写同步新域（schedules 域既有备份/同步语义不变）。
- 不向桥/日志返回 trigger 的 token/signingSecret；`GET /workflow/schedules` 只返回 recurrence 文本+structured schedule+ready/reason+hasTrigger 等安全字段；保存校验进日志不打印 inputs 全文（保留 key only? 保守不记）。
- 兼容旧调用：legacy `everyMinutes`/`dailyAt` 仍接受；已有 JSON 字段手写 decode 不新增必需键。

### 4.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `WorkflowRecurrenceSpec` 五模式校验/转换/roundtrip/有效期/nextRun helper | `WorkflowScheduleRecurrenceCore` 进 harness `testV0949Core`；所有边界/过去/闰月/12 月/周日=1 |
| Scheduler | `updateWorkflowSchedule` 保留 id/trigger/lastFiredAt/lastResult/依赖；不传 trigger 保留；合法显式 trigger 更新；inputs/signature 重算 | E2E：建 workflow + 输入 + 周计划 + trigger/上次结果→改月计划→taskID 不变、trigger/结果保留、inputs 生效；重启文件一致 |
| UI | Sheet 五模式回显/编辑/next/错误/Remove/Save；WorkflowPanel 菜单走安全更新 | 快照/ AX 编辑 weekly/monthly/once 并保存；不出现降级；needs-review 提示 |
| 桥 | GET schedule 新字段、POST schedule 结构化入参/legacy 兼容；状态回归 | E2E 断言结构化 schedule/无 secret 字段/错误码；旧 bridge 调用仍可用 |
| 定向 E2E + 回归 | `workflow-schedule-recurrence`；回归 `workflow-schedule-inputs`、`v0948-features`、workflow 执行/触发/任务列表 | 新定向 ≥14 断言；已有 W-20/A-19 行为不回归 |

### 4.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 保存时误清 trigger/输入/上次结果 | 新 update 方法字段级更新，不 remove+add；E2E 字段断言；桥省略 trigger 保留；旧 scheduleWorkflow 保留兼容给新建 |
| 时区/日期计算与调度器不一致 | UI 预览复用现有 `ScheduleDue`/`TaskCalendar` 逻辑（0-day 核对）；保存后以调度器 evaluator 为准；不新增时区编辑 |
| 过去的一次性任务导致死循环或无法保存 | 禁用过期 once 显示只读，不允许原样保存；新建/修改必须 future；Core 断言 |
| 桥结构化字段破坏旧测试/客户端 | 新增字段不替换 `recurrence` 文本；legacy 入参保持；回归现有桥/工具已知夹具 |
| Sheet 高度/滚动在小窗口截断 | Scaffold 内容滚动、紧凑控件；快照检查 652/800/小高度；AX 可访问 |

**依赖与顺序**：复用 W-20 `WorkflowScheduleInputCore` 与 `WorkflowScheduleSheet`；独立于其余项，批次 3 前后做；与 A-20 共享 Agent 目录但不同文件（不改 Conversation/History）。

---

## 5. ⑤ VideoPro V-21：颜色 Look 批量套用与一步撤销（M）

### 5.1 用户场景

- 用户调好一条片段的调色并存成工程内 Look（V-19），想把同一 Look 套给同一场景/多个轨道片段；现在只能在检查器逐条选片段再 Apply，多选后菜单只作用于当前片段。
- 用户多选 5 个片段点一次 Look，期望一次生效、一次 ⌘Z 全部回退；同时希望跳过文字/音频片段并明确告知，别对无效目标报错中断，也不要生成多余 undo 步骤。

### 5.2 现状依据（2026-12-22 `main` `a781c8ab` 复核）

- **EXISTS（单片段）**：`TimelineCore.ColorLookCore.apply(project:lookID:clipID:)` 只校验一个 clip（`Features/VideoPro/ColorLookCore.swift:133-145`）；`VideoEditorStore.applyColorLook(_:on:)` 调 `TimelineCore.setColorGrade` 后 `commit`（`VideoEditorStore.swift:964-971`）；`TimelineCore.setColorGrade` 返回新 Project（`TimelineCore.swift:2204-2211`），`commit` 推一次 undo 并重建预览/保存草稿（`VideoEditorStore.swift:485-497`）。
- **EXISTS（多选状态）**：`VideoEditorStore.multiSelection`、`effectiveSelection`（多选优先，否则单选）已实现（`VideoEditorStore.swift:387-391`）；`select(clipID:additive:range:)` 支持 ⌘/⇧ 多选（`:394-410`）；`TimelineCore.clipIDs(in:between:and:)` 支持同轨区间（`TimelineCore.swift:2489-2495`）。
- **PARTIAL（UI 仍单片段）**：`MultiTrackEditorView` 的 Look 菜单直接 `store.applyColorLook(look.id, on: clip.id)`（`MultiTrackEditorView.swift:3639`）；`ColorLookSheet` Apply 只传当前片段（`ColorLookSheet.swift:57-62`）；无批量 Core/桥方法/错误分类。`TimelineCore.Track.Kind` 有 text/video/audio（`TimelineCore.swift` 轨模型）；只视频轨有画面，文字/音频不应套调色。
- **MISSING**：多选批量计划/跳过分类/一步 undo 原子提交/返回计数；无批量桥端点或测试。

### 5.3 设计契约

**纯逻辑 Core**：`Features/VideoPro/ColorLookBatchCore.swift` — `nonisolated enum ColorLookBatchCore`

- `Failure: Error, Equatable { lookNotFound, clipNotFound(UUID), noTargets, noEligibleTargets }`；`code` 映射 `look-not-found`/`clip-not-found`/`no-targets`/`no-eligible-targets`。
- `Outcome { appliedIDs: [UUID], unchangedIDs: [UUID], skippedNonVisualIDs: [UUID], project: TimelineCore.Project, changed: Int }`（`changed = appliedIDs.count`）；`orderedTargets` 按项目轨道顺序 + clip.start + clip.id 稳定。
- `plan/apply(project:lookID:targetIDs:[UUID]) -> Result<Outcome, Failure>`：
  1. `targetIDs` 去重保序；空 → `noTargets`；取 look（经 `ColorLookCore.sanitized`；不存在 → `lookNotFound`）；
  2. 对每个 targetID 找 `TimelineCore.clip(project, withID:)`；**任一不存在 → `clipNotFound` 整批失败零写**（防止陈旧选择产生部分应用）；
  3. 轨道 `kind == .video` 才 eligible；`.text/.audio` → `skippedNonVisualIDs`；若 eligible 为空 → `noEligibleTargets`（零写）；
  4. 对每个 eligible clip：`ColorGrade.normalize(look.grade)` 与 current normalized 相等 → `unchangedIDs`，不写；否则按稳定顺序把该 clip 的 `colorGrade` 设为 look.grade（通过 `TimelineCore.setColorGrade` 一次构造新 project，保证所有其他字段/片段/轨原样保留）；最终若 `changed == 0` 返回 `Outcome(changed:0, project:原 project)`，Store 不 `commit`；
  5. 返回 `project`（只改 eligible 片段的 colorGrade），`appliedIDs` 只含有变化的片段；`skippedNonVisualIDs`/`unchangedIDs` 排序稳定。
- 不对 Look 本身做修改、不触碰 LUT 文件、不改时间线/关键帧/蒙版/文字轨。

**Store**

- `VideoEditorStore` 新增 `@discardableResult func applyColorLookToSelection(_ lookID: UUID) -> Result<ColorLookBatchCore.Outcome, ColorLookBatchCore.Failure>`（或 `applyColorLook(_:to:)` 明确命名避免重载混淆；计划用 `applyColorLookBatch(_ lookID:, clipIDs: [UUID]? = nil)`，`nil` 用 `effectiveSelection`）：
  - 计算 targets = clipIDs ?? effectiveSelection；调 Core；失败返回（不改 project/undo/save）；成功且 `changed > 0` → 一次 `commit(outcome.project)`（一次 undo、预览重建一次、草稿保存一次）→ 返回 outcome；成功 `changed == 0` → 不调用 commit、不推 undo、只返回 outcome（UI 提示已一致）；`multiSelection`/`selectedClipID` 保持不变（commit 内有清理无效 selection 的现有逻辑）。
  - 可选 `@Published private(set) var colorLookNotice: String?` 反馈最近批量结果；下次操作清空。不改现有单片段 `applyColorLook(_:on:)` 行为。
- UI 调用点：
  - `MultiTrackEditorView` 调色菜单：`let targets = store.effectiveSelection`；`Button` 标题在多选（`targets.count > 1`）时显示 `Apply "<look>" to N Clips`（AX `video.colorLook.batch.<lookID>`），点击 `store.applyColorLookBatch(look.id)`；单片段沿用原单片段快速路径（或也走 batch 但 outcome 1）；错误 inline/notice 显示（无视频片段提示 `No video clips selected`、目标失效提示刷新）。
  - `ColorLookSheet`：Apply 按钮 targets 用有效选择；按钮标题/help 显示 “Apply to N selected” 或 “Apply to current clip”；批量一次 commit，成功提示 “Applied to N clip(s), skipped M non-visual, K unchanged”；UI 仍在当前 clip 检查器内不强制关闭 sheet。
  - 其他 Look 应用入口（若有）统一走 batch helper；不新增菜单项/不改变单片段选择。

**桥**

- `POST /video/color-look/apply-batch {lookID:uuid, clipIDs:[uuid]?, session?:uuid, file?:string}` → 解析当前 `VideoEditorStore`（复用 `/video/color-look-pack/*` 的 store 解析逻辑）→ 调 `applyColorLookBatch`；成功 `{ok:true, applied, unchanged, skipped, changed, undoAvailable:true/false}`（ID 数组或计数？返回计数 + IDs 太小；返回 counts `applied/unchanged/skipped` 稳定，便于 E2E）；错误 `look-not-found`/`clip-not-found`/`no-targets`/`no-eligible-targets`/`invalid-input`，错误带 `Error: ` 前缀。没有 clipIDs 使用当前 `effectiveSelection`（但桥显式传更稳定；允许两者）。
- 用于 E2E 需先可构造 project/Look：复用现有 V-19/V-20 fixture 路由/`/diag` 或新增 DEBUG 路由 `POST /diag/video-color-look/apply-batch`? 检查已有 `video-color-look-e2e.py` 如何做；计划要求实现前 0-day 核对现有 store/fixture 入口，若不能通过桥设置 project，就在 `AutomationServer+V0949.swift` 加 DEBUG 辅助 `POST /diag/video-color-look/state` 返回当前 project 的 clip IDs/Look IDs 并允许 seed fixture project（仅 `--automation`/DEBUG，不写用户数据）供 E2E。不会新增生产工具。

### 5.4 状态机、真值表与错误码

**Store 状态**：`editing` --batch request-- `validating(no mutation)` → 失败：`editing`（project/undo/preview 不变）；成功 changed>0：`commit` 一次 → `editing (undoStack +1)`；成功 changed=0：`editing`（undoStack 不变）。

**真值表**

| 目标状态 | 结果 |
|---|---|
| 3 个视频 clip 初始不同 grade，选 2 个未含 Look | `applied=2, unchanged=0, skipped=0`；一次 commit；undo 恢复两者原 grade |
| 选 3 个视频，其中 1 个已等于 Look | `applied=2, unchanged=1, skipped=0`；已一致的片段不被写入/不进 applied |
| 选 2 视频 + 1 文字 + 1 音频 | 视频应用；`skipped=2`；成功不报错 |
| 仅文字/音频目标 | `no-eligible-targets`；零写、无 undo |
| targetIDs 空 | `no-targets`；零写 |
| 任一 targetID 不存在（陈旧选择） | `clip-not-found`；整批拒绝零写（不部分应用） |
| lookID 不存在/空 | `look-not-found`；零写 |
| 所有 eligible 已一致 | 成功 `changed=0`；不 commit、不增加 undo |
| 超 200 个目标 | 不设任意上限（project 规模已在）；UI 依据实际；性能 O(n) 线性 |
| 撤销/重做 | 一次 `undo()` 恢复整批原 Project；`redo` 再次整批应用（现有 undo 栈） |

**错误码**：`look-not-found`、`clip-not-found`、`no-targets`、`no-eligible-targets`、`invalid-input`（桥参数格式错误）；无写失败路径（内存 commit）。

### 5.5 UI 线框

```
Inspector · Color Grading (multi-select 3 clips)
┌───────────────────────────────────────────────────────┐
│ 🎨 Color Grading   3 clips selected                   │
│ [Preset ▾] [Apply “Warm Film” to 3 Clips] [Choose LUT…]│
│ (look menu)                                           │
│   Warm Film                                           │
│   Cool Night                                          │
│   Save Current as Look… / Manage Looks…               │
│ result notice: Applied to 2 clips · 1 unchanged · 1 skipped │
└───────────────────────────────────────────────────────┘

Color Looks Sheet (multi-select)
┌───────────────────────────────────────────────────────┐
│ Warm Film   [Apply to 3 Clips] [Rename] [Delete]      │
│ …                                                     │
└───────────────────────────────────────────────────────┘
```

### 5.6 性能与安全预算

- 批量复制 Project（Swift value semantics）O(片段数)；目标数来自当前选择，无额外渲染；只在 `changed > 0` 触发一次 `commit`/预览重建（比逐条重建更省）；无磁盘/网络/权限变化。
- 只修改视频轨 `colorGrade`；文字/音频、蒙版、关键帧、音量、Look 列表、LUT 引用完全保持；失败/无变化不推 undo。
- 桥不返回项目/素材路径等额外隐私；只返回计数。代码路径不引入全局状态/新工具名/新同步字段。

### 5.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `ColorLookBatchCore` 计划/筛选/分类/原子 project 变换/unchanged 不写/失败零写 | 加入 `tests/run.sh` SOURCES + `testV0949Core`；harness 断言应用数/跳过/unchanged/未知 clip/look/无目标/项目字段不变 |
| Store | `applyColorLookBatch` 单 commit/一步 undo/无变化不 commit/notice | E2E：构造 3 视频+1 文字+1 音频，应用→undo→redo；project 字段与 clip 数组不变；`canUndo` 变化 1 次 |
| UI | Inspector 菜单/LOok Sheet 多选文案+调用+结果提示；AX | 快照 `videocolorlookbatch` 或现有颜色 look fixture 更新；AX 点击批量/Undo；单片段旧行为回归 |
| 桥 | apply-batch 端点、ep/BRIDGE、DEBUG state/seed 若需要 | E2E 桥调用：计数/错误码/undo 后状态/无变化 changed=0 |
| 定向 E2E + 回归 | `video-color-look-batch`；回归 `video-color-look`、`video-color-look-pack`/`v0948-deep`、`video-lut-health`、`video-mixpack` | 新定向 ≥12；旧 E2E 全绿；undo/preview 回归 |

### 5.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 误改文字/音频或影响其他片段 | Core 只对 `.video` 轨 eligible；按 id 精确更新；断言非目标 clip 全字段相等 |
| 多选陈旧（切轨/删除后）导致部分写 | 任一 target 不存在 → 整批拒绝零写；UI 重新选择 |
| 多一次 undo/预览重建造成卡顿 | changed=0 不 commit；batch 只 commit 一次；回归性能/预览 |
| 现有单片段路径/USO 行为回归 | 保留 `applyColorLook(_:on:)` 单路径不动；UI 单片段仍同路径；回归颜色 look 测试 |

**依赖与顺序**：依赖 V-19/V-20 既有模型与多选基础设施；独立 Core 文件，批次 4/5 与 B-22 并行；不改 Look 包格式/服务（V-20 回归）。

---

## 6. ⑥ ImagePro I-20：批量水印预设包导出/导入与冲突预览（M–L）

### 6.1 用户场景

- 用户在两台 Mac/两个项目间复用一组批量水印参数（含文字水印与 logo 图片水印），现在预设只在本机 `DiskStore`（`imageWatermarkPresets`）里，图片水印还指向本机绝对路径；换机/给别人用只能重新填，且容易漏。
- 用户希望把选中的水印预设导出成一个可移交目录包（不泄露本机绝对路径），在另一台机器预览冲突/容量/无效项，选择 rename/skip/replace 应用，且应用失败不写坏现有预设、可一步撤销；坏包/缺图片/哈希不符必须拒绝。

### 6.2 现状依据（2026-12-22 `main` `a781c8ab` 复核）

- **EXISTS（预设与作业）**：`ImageBatchWatermarkStore.Preset {id,name,params,updatedAt}`、`@Published presets`、`ensurePresetsLoaded`/`savePreset`（同名更新，上限 30，name≤40，校验 `ImageWatermarkValidation.code`，`DiskStore.save(presets,key:"imageWatermarkPresets")`）、`removePreset`（`Features/ImagePro/ImageBatchWatermarkStore.swift:82-127`）；`ImageBatchWatermarkSheet` 有 Preset Picker / Save Preset / Delete Preset（`ImageBatchWatermarkSheet.swift:41-118`）；批量作业 manifest/补跑/取消（I-19）已存在。
- **EXISTS（水印参数限制）**：`ImageWatermarkParams`（kind text/image、text、imagePath、position 0...8、opacity 0.05...1、scale 0.02...0.15、rotation -180...180、tile、tileSpacing 0.1...0.5、colorHex）与 `ImageWatermarkValidation.code`（空文本/缺图片/非法参数）（`Features/ImagePro/ImageWatermarkCore.swift:5-90`）；`ImageWatermarkRenderer` 渲染、`ImageBatchWatermarkStore` 批处理。
- **EXISTS（可复用模式）**：`ImagePresetPackCore/Service/Sheet`（I-11）已做 JSON 预设迁移包（schema、限额、preview/plan/policy/apply/校验，`Features/ImagePro/ImagePresetPackCore.swift:1-180`；服务 `ImagePresetPackService.swift`）；但它只覆盖 adjust/export/text/brush，**不含 watermarked preset**，且仅 JSON 无外部资产。
- **MISSING**：水印预设的 pack 目录格式/manifest/图片资产内容寻址/绝对路径剥离；导出/导入预览/冲突策略/一步撤销；图片水印资产受管复制/回滚；桥端点与测试；`ImageBatchWatermarkStore` 无批量替换/快照 API。

### 6.3 设计契约

**包格式（目录）**：`DesireWatermarkPresetPack-<yyyyMMdd-HHmmss>/`
- `manifest.json`：`{schema:"desire-image-watermark-presets/1", exportedAt:"<UTC ISO8601>", appVersion:string, presetCount:int, imageAssets:[{sha256, bytes, ext}], contentHash:"<sha256>"}`；`contentHash` 覆盖规范化 `presets.json` 字节 sha + 按 sha 排序的资产 sha/bytes/相对路径列表；`manifest` 文件 ≤64KB。
- `presets.json`：`{presets:[PackPreset]}`，`PackPreset {name, kind:"text"|"image", text? (text kind), imageAsset?:{sha256, ext}, opacity, scale, rotation, tile, tileSpacing, colorHex, position}`；**绝不写本机绝对 `imagePath`/原文件名/UUID/createdAt**；文本水印 text≤`ImageWatermarkValidation`/合理 500 字；name 去首尾空白 1...40 且去重（case-insensitive）。
- `images/<sha256>.<ext>`：仅被 image 预设引用资产；扩展名白名单 `png|jpg|jpeg|tiff|heic|webp`（按 source 实际解码验证，不信任扩展名）；每张 ≤2,000,000 字节、全集 ≤8,000,000 字节、≤10 张；文本预设不含资产；最多 30 预设（与 Store 一致）。`ext` 不参与路径拼接（固定由 sha + 白名单 ext 组合，禁止 `/`/`..`）。
- 导出时若图片水印预设引用文件缺失/不可读/超限/解码失败 → 整次导出失败 `watermark-image-unavailable`（不静默导出坏预设）；若预设列表为空/全部无效 → `no-presets`；已有同名导出目录绝不覆盖（建新目录，如冲突时间戳追加 `-2`）。

**Core**：`Features/ImagePro/ImageWatermarkPresetPackCore.swift` — `nonisolated enum`
- `Encode`/`Decode`/`validatePack(presetsData:assets:) -> Result<Pack, Failure>`（纯逻辑+结构体校验，不触文件系统；资产内容哈希校验在 Core 可接收 `[String: Data]` 或 Service 传已读数据；Foundation-only 可 import CryptoKit 需要? 用 SHA256 helper 或 Service 提供 hash; 与 `ImagePresetPackCore` 用 `CryptoKit` 可接受）。
- `failure codes`：`invalid-pack`、`unsupported-schema`、`file-too-large`、`too-many-presets`、`too-many-assets`、`invalid-preset`、`duplicate-name`、`image-asset-missing`、`image-asset-mismatch`、`image-asset-too-large`、`assets-too-large`、`no-presets`、`watermark-image-unavailable`。
- `Plan`：输入 existing presets `(name,id)`、incoming pack、policy（rename/skip/replace, default rename）、existing count；输出 `planID`（内存不持久）、`planHash`（canonical incoming+existing+policy）、`items:[PlanItem {incomingIndex,name,finalName,action:add|replace|skip|rename,existingID?,asset?:sha}]`、`counts{new,renamed,replaced,skipped,invalid?}`、`conflicts`、`requiresConfirmReplace: Bool`、`assetPlan`（哪些新资产需写入/已有同 sha 复用）；容量检查：应用后 unique presets 数 = existing − replaced同名 + add/rename ≤30，否则 `preset-limit` 整批拒绝；重名 rename 生成唯一名（`Name (Imported)` → `Name (2)` 风格，沿用 ImagePresetPackCore uniqueName 规则/可复用 helper；标题 ≤40）。参数用 `ImageWatermarkParams.clamped` 规范化并验证；验证失败项进 `invalid` 并整批拒绝？按开放问题默认整包预览失败? We said failure for missing/mismatch; invalid preset entry -> `invalid-preset` whole pack reject（安全）。Maybe allow preview list invalid with zero items apply; plan simpler: decode/validate pack fails on any invalid preset; conflict plan handles valid pack. Good.
- `apply` 校验 `planID` 存在/TTL 10 分钟/planHash==expected/current store unchanged（existing names+count 与 plan 构造时指纹一致，否则 `plan-changed`/`stale-plan`）；replace 需 `confirmReplace:true`（否则 `confirm-required`）；返回 `ApplyPlan { nextPresets:[Preset] (id 保留 for replaced? 新 UUID for add/rename), newAssetSHA... }`；保留已有未涉及 preset 的顺序/对象；导入新项按 pack 顺序置顶/append? 与 Store 当前 `insert(at:0)` 习惯：新增/重命名放最前（按 pack 顺序保持），替换保持原位置/原 id? 与 V-20 类似：replace 保留现有 id/位置但更新 params/name/updatedAt；新增生成新 UUID 追加在前（maybe pack order）; `updatedAt = now`。**Core 输出** 由服务写盘；旧资产文件清理只清理本次新写入且未被 nextPresets 引用的文件。
- **资产受管目录**：`StorageRoot/ImageWatermarkPresets/assets/<sha256>.<ext>`（或 `StorageRoot/watermark-preset-assets`；0-day 核对 StorageRoot 目录约定）。Service 复制图片资产（读源文件 → 验证大小/解码 → sha256 → 若目标已存在同 sha 同 ext 且大小/哈希一致复用；否则写临时文件+回读验证+rename）；图片水印 `imagePath` 指向该受管文件路径（绝对路径由本机生成，不出现在导出包）。
- **Service**：`Features/ImagePro/ImageWatermarkPresetPackService.swift` — `@MainActor enum`
  - `export(toParent: URL, selectedIDs: [UUID]? = nil) -> Result<ExportResult, Failure>`：默认全部 presets（或选中？UI 先做全部导出+预览数量；可支持 selectedIDs 留扩展）。验证每项/读取图片/计算哈希，生成临时目录，写 manifest/presets/assets，`manifest` contentHash 回读校验；最终改名成新目录（`fm.moveItem` 原子），失败清理临时目录；返回 `{url, presetCount, assetCount, contentHash}`，绝不覆盖已有目录。
  - `preview(packURL: URL) -> Result<Preview, Failure>`：目录安全校验（拒绝 symlink/路径逃逸；只读白名单文件：manifest.json/presets.json/images/*；上限 64KB/1MB/8MB；拒绝目录不存在/非目录；校验 schema/hash/asset 存在/大小/sha/解码）；读取当前 store presets 生成 `Plan`（内存 plan 存 10min，UUID；同一 pack 多次预览生成新 plan/cleanup 过期）；返回 counts/conflicts/planHash/planID/assets summary，**零写**（不复制资产、不改 store）。
  - `apply(planID, planHash, policy?, confirmReplace?) -> Result<ApplyResult, Failure>`：校验 plan 存在/未过期/planHash/confirmReplace if needed/current store 与 plan 快照一致（current presets fingerprints）；写入新资产复制（先临时/验证，再落受管路径）；构造 nextPresets 并调用 `ImageBatchWatermarkStore.shared.replacePresetsForPackApply(nextPresets)`（新增方法保存一次 `DiskStore.saveWithBackup`/`DiskStore.save`？Store existing uses `DiskStore.save`; add method with `saveWithBackup` maybe existing presets key has `.bak`? We'll define saveWithBackup if supported or pre-copy old data; update `@Published` and save; on failure restore old presets/delete newly created unreferenced assets）；服务保存 `lastUndo` 内存快照（one-step，not persisted? Plan state UI `Undo Import` button). Return counts/names/undoAvailable.
  - `undoLastApply() -> Result<UndoResult, Failure>`：恢复 previous `presets`（含 IDs/参数/顺序/updatedAt）到 store 保存；清理本次新写入且不被 restored presets 引用的受管资产；只允许最近一次（栈深 1 或允许多次？默认最近 1 次，和 V-20 一步撤销；连续 apply 覆盖 undo snapshot）；`no-undo` 错误。
  - 清理/过期 plans 10min；不自动删除旧资产（除 undo 清理本次未引用新文件）；不触碰源图片/已有输出/Watermarked 作业目录。
- **Store 修改**：`ImageBatchWatermarkStore` 新增 `func replacePresetsForPackApply(_ presets: [Preset])`（内部规范化/过滤不合规/≤30，更新 `@Published` + DiskStore；返回 Bool?）或 `func restorePresetsFromPackUndo(_:)`；保持 `ensurePresetsLoaded` 行为/私有初始化已调用；不改变现有 `savePreset/removePreset` 的并发语义（主线程执行）。

**UI**

- `ImageBatchWatermarkSheet` 增加 actions/footer 小按钮：`Export Presets…`（AX `image.batchWatermark.presets.export`）→ NSOpenPanel 选目录 -> Service export(toParent:)（新建 `DesireWatermarkPresetPack-<timestamp>` 子目录）→ `DesireSheetNotice` 成功路径/计数+`Reveal in Finder`；失败本地化错误；存储空时 disabled/提示。
- `Import Presets…`（AX `image.batchWatermark.presets.import`）→ NSOpenPanel 选 pack 目录 → Service preview → 打开新 `ImageWatermarkPresetPackSheet`（`DesireSheetScaffold` 640×600）：
  - 标题 `Import Watermark Presets`，副标题 schema/时间/预设数/资产数摘要；无效/损坏错误直接 notice（不打开可应用状态）；
  - 冲突策略 Picker `Rename conflicts`（默认）/`Skip conflicts`/`Replace conflicts`（change 重新 preview/plan 或 Core re-plan locally; simpler Sheet calls Service `replan(packURL, policy)`? Could include `preview` accepts policy? Plan define `Service.replan(planID, policy)` or preview recompute; UI segment changes -> call `preview` with policy? Simpler `preview(packURL:policy:)` param; but plan says preview generated before policy. Add `preview(planID:policy:) -> Plan` pure? Let's define Service `preview(packURL: policy: ConflictPolicy = .rename)` so policy part of planHash; UI re-calls preview on change or core re-plan. Good; revise above preview signature include `policy`. `apply(planID, planHash, confirmReplace)`.)
  - 列表 items: finalName/action badge/conflict source or `new`/`skip`; counts 摘要; replace 时显示确认 Toggle `I understand N preset(s) will be replaced`（confirmReplace 必须 true；否则禁用 Apply）；容量不足 notice；
  - footer `Cancel` + `Apply N Preset(s)`（AX `image.watermarkPack.apply`）；成功关闭并显示 notice + `Undo Import` 按钮（在主 Sheet 或 pack Sheet? main Sheet notice with Undo button; maybe keep simple main sheet `Undo Last Import` button when `undoAvailable`）。
- UI text三语、AX IDs.

**桥（`AutomationServer+V0949.swift`）**
- `POST /image/batch-watermark/presets/export {parent?:string}` → 新目录（默认 `AutomationOutput`? For E2E require parent path; production UI uses panel; bridge allow `parent` mandatory safe path; no overwrite）。Return `{ok, path, presetCount, assetCount, contentHash}`；errors `invalid-input`/`no-presets`/`watermark-image-unavailable`/`write-failed`.
- `POST /image/batch-watermark/presets/preview {packURL:string, policy?:"rename"|"skip"|"replace"}` → `{ok, planID, planHash, policy, counts, conflicts[], items[], requiresConfirmReplace, expiresAt?}`（不含资产 bytes/base64；只路径摘要/hash/action/name）；错误 `invalid-pack`/`unsupported-schema`/`image-asset-missing`/`image-asset-mismatch`/`image-asset-too-large`/`assets-too-large`/`duplicate-name`/`invalid-preset`/`preset-limit`/`no-presets`.
- `POST /image/batch-watermark/presets/apply {planID, planHash, confirmReplace?:bool}` → `{ok, added, renamed, replaced, skipped, presetCount, undoAvailable:true}`；错误 `plan-not-found`/`plan-expired`/`plan-changed`/`confirm-required`/`preset-limit`/`write-failed`.
- `POST /image/batch-watermark/presets/undo {}` → `{ok, restoredCount, presetCount}`；error `no-undo`; idempotent? second returns no-undo.
- Extend DEBUG `/diag/image-batch-watermark/preset` listing maybe include image kind/asset path? Existing action list already returns text/kind; add `imagePath`? Not necessary; E2E can seed a text preset with image kind? `watermarkParams` parser handles imagePath; use existing debug route plus temp image file. Plan note E2E fixtures.
- Bridge doc/check-routes.

### 6.4 状态机、真值表与错误码

**导入状态机**：`idle` --choose pack→ `previewing` --fail→ `error(no plan)` / --ok→ `previewed(planID,policy)` --change policy→ `previewing` --apply(valid planHash/confirm)→ `applying` --write fail→ rollback/new assets cleaned + `error` ; --ok→ `applied(undoAvailable)` --undo→ `previewed/idle restored`；plan 10min 过期 -> `plan-expired`，需重新 preview；导出独立 `exporting → done/error` 不覆盖旧目录。

**真值表**

| 场景 | 结果 |
|---|---|
| 导出 2 文本 + 1 图片水印（图片存在） | 新目录含 manifest/presets/images/<sha>；presets 无绝对 imagePath；contentHash 可校验；源文件不在包内拷贝内容之外变化 |
| 导出时图片预设源文件缺失/不可解码/超 2MB | 整次失败 `watermark-image-unavailable`/`image-asset-too-large`（不生成半包/不覆盖） |
| 导出目录已存在（同时间戳） | 生成唯一新名（不覆盖），旧包不动 |
| 导入包缺 manifest/presets/schema 错 | `invalid-pack`/`unsupported-schema`；零写 |
| 包内资产被替换/删除（sha/bytes 不符） | `image-asset-mismatch`/`image-asset-missing`；零写 |
| 包内路径逃逸/symlink/额外文件 | `invalid-pack`/拒绝（不读外部）；零写 |
| 预设名与现有冲突且 policy=rename | 新名唯一（≤40）；不覆盖现有 |
| policy=skip | 冲突项计入 skipped；不写该项；其余应用 |
| policy=replace 且 confirmReplace=false | `confirm-required`；零写（连新项也不写） |
| policy=replace 已确认 | 现有同名替换（保留/更新？默认保留现有 id/位置，更新 params/name，updatedAt now）；新增项添加；总容量校验 |
| 应用后总数 >30 | `preset-limit`；整批拒绝零写 |
| 应用后回读/写失败 | 恢复原 presets，清理本次新写入资产，`write-failed` |
| 连续两次导入后一次 undo | 恢复最近一次导入前状态（one-step）；`undoAvailable` 状态正确；第二 undo `no-undo` |
| 重启应用 | 已导入 presets 持久化并从 `DiskStore` 读回；管理资产路径存在；撤销不可跨重启（内存快照默认） |
| 导出空预设/全部无效 | `no-presets`；零写 |

**错误码**：上列完整；统一 `Error:` 前缀于桥（按桥约定，实际桥响应 `error` 字段可带 code；UI 用本地化 message；Core `code` 稳定）。

### 6.5 UI 线框

```
Batch Watermark Sheet (updated footer)
┌──────────────────────────────────────────────────────────┐
│ 💧 Batch Watermark                               [Close] │
│ Source Folder [____________] [Choose Folder…]            │
│ Preset [Text Logo ▾] … params … [Save Preset] [Delete]   │
│ [Export Presets…] [Import Presets…]  [Undo Last Import]  │
│ notice: Imported 3 preset(s). [Undo]  / errors           │
│                                              [Start Batch]│
└──────────────────────────────────────────────────────────┘

Import Watermark Presets (Scaffold Sheet)
┌──────────────────────────────────────────────────────────┐
│ 📦 Import Watermark Presets                      [Cancel] │
│ pack: DesireWatermarkPresetPack-… · 4 presets · 2 images │
│ Conflicts: ( Rename | Skip | Replace )                    │
│  + Warm Logo (new)                                         │
│  ~ Copyright (rename → Copyright (Imported))               │
│  – Old Mark (skip)                                         │
│  ! Replace 1 existing preset  [ ] I understand …            │
│ [invalid/limit notice]                         [Apply 3]  │
└──────────────────────────────────────────────────────────┘
```

### 6.6 性能与安全预算

- 包大小上限：manifest 64KB、presets JSON 1MB、单图 2MB、总资产 8MB、总预设 30、资产文件 ≤10；解析/哈希 O(总资产字节)，同步 Service 在主线程？大文件哈希/拷贝应放后台 Task/IO 队列，UI 用 `ProgressView`/主线程不阻塞；E2E 小文件；0-day 确认不在 MainActor 长时间读 8MB 可接受但计划异步执行 Service IO 后回主线程 store 更新（或 `Task.detached` 读/哈希，主线程仅提交）。规则：不在视图 body 中做 IO/哈希。
- 安全：目录拒绝 symlink/越界路径；只读白名单文件名/扩展；不用用户控制的 `ext` 作为路径；复制的资产放受管目录内容寻址，权限普通用户；预览零写（不复制图、不改 store）；apply 前再次校验 planHash/TTL/store 指纹/容量；replace 需显式 toggle+confirmReplace；失败回滚/清理新资产；不删除源图、不覆盖已有输出/包；不导绝对路径；JSON 输出不包含图片 base64。
- 性能：Store 30 个预设内存小；列表/diff O(30)；资产复制幂等按 sha 复用；无网络。

### 6.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | Pack schema/encode/decode/validate/policy/conflict/planHash/limits/uniqueName/asset hash | `ImageWatermarkPresetPackCore` 进 `tests/run.sh` SOURCES + `testV0949Core`；harness 断言全部错误码/冲突/上限/哈希/规范化/路径逃逸 |
| Store/Service | 导出写目录+哈希回读；预览零写/plan TTL；资产复制/验证/回滚；应用 replacePresets + undo 快照；重启保留 | E2E：文本+图片预设导出→另开隔离 dataDir 或重启→preview→apply（rename/skip/replace confirm）→重启验证→undo；坏包/篡改/缺图/超限/失败 rollback |
| UI | Sheet 按钮/导入预览/策略/确认/Undo/错误；Scaffold/AX/三语 | 快照 `imagewatermarkpack`；AX 点击；禁用态/替换确认；旧 Sheet 布局回归 |
| 桥 | 4 端点、ep/BRIDGE/check-routes | E2E 桥全流程 + 错误码 + 响应不含 base64/绝对源路径（源路径不出现） |
| 定向 E2E + 回归 | `image-watermark-preset-pack`；回归 `image-batch-watermark`、`v0948-features/deep`、`image-export-watermark`、`image-batch-retry`、`image-preset-pack` | 新定向 ≥16 断言；旧 E2E 全绿 |

### 6.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 图片资产路径逃逸/恶意包覆盖文件 | 目录只在新建 pack/受管 assets；白名单文件名；sha 验证；拒绝 symlink/`..`；不经用户 ext 拼路径；预览零写 |
| 导入破坏现有预设/超 30/部分写 | 全量plan校验；单次原子替换+`.bak`/回读；失败恢复旧 presets 并清本次新资产；容量不足整批拒绝 |
| 机器间图片解码差异/HEIC 等 | 0-day 核对支持格式与 `ImageTransforms.load`/CGImageSource；导出验证解码，失败整包拒绝；包记录 ext/sha |
| UI 卡顿（8MB 哈希） | 哈希/复制不在视图 body，放后台任务后回主线程更新；小包 E2E；UI 进度/忙碌禁用 |
| 撤销误删已引用资产 | 只删本次新写入且不在 restored presets 引用的文件；已有 sha 文件复用不删；一步快照内存 |

**依赖与顺序**：复用 I-11 pack 服务模式、I-19 预设/作业模型；需 0-day 核对 `StorageRoot` 路径/资产目录策略与 `ImageTransforms` 可解码校验；批次 5/6 与 V-21 并行；不改批量作业执行/Agent 工具路径（仅新增预设 pack 管理）。

---

## 7. ⑦ 办公能力 O-22：XLSX 工作表隐藏/取消隐藏与可见性保护（M）

### 7.1 用户场景

- 用户的 xlsx 含辅助表/数据源表，想在工作簿里隐藏这些工作表，只保留展示表 tab；当前 O-19 只支持增/复制/改名/删除/移动，隐藏 state 未建模，隐藏表仍以普通 tab 显示，打开工作簿还可能默认落在隐藏表上。
- 用户取消隐藏某张表、或隐藏当前表后应自动切到相邻可见表；必须至少保留一张可见表；隐藏表改名/移动/复制/删除时不要意外变成可见/丢失隐藏状态/破坏 workbook；重新打开/桥读取时可见性准确。

### 7.2 现状依据（2026-12-22 `main` `a781c8ab` 复核）

- **EXISTS（结构管理）**：O-19 `XLSXSheetStructureCore.SheetRef {relationshipID,sheetID,name,partPath,ordinal}` 无可见性字段（`Features/Office/XLSXSheetStructureCore.swift:11-17`）；`parseWorkbook` 只解析 relation/name/sheetId（`:125-160`），没有读取 `<sheet state="hidden|veryHidden">`；`rename/reorder/add/duplicate/delete` 仅按关系改写 workbook XML（`:236-460`）。
- **EXISTS（IO/回读）**：`XLSXSheetStructureService.Op` 只有 add/duplicate/rename/delete/move（`XLSXSheetStructureService.swift:8-14`），`perform` 解包→改 XML→重打包→`unzip -t`→独立回读（`:72,259-317`），原地保存走备份历史/回滚；`inspect` 返回 `[SheetRef]`（`:55-71`）。
- **EXISTS（Reader/Viewer）**：`SpreadsheetReader.sheetList(of:)` 直接返回所有 workbook sheets 的 `(index,name)`（`Features/Agent/SpreadsheetReader.swift:70-80`），`sheetRefs(of:)` 复用 parseWorkbook（`:83-92`）；`SpreadsheetViewerView.load()` 设置 `sheets = SpreadsheetReader.sheetList(of: fileURL)`（`Features/Browsing/SpreadsheetViewerView.swift:197-205`），tab 栏 `ForEach(sheets)` 全显示、当前 `activeSheetIndex` 默认/操作后只按 count 夹紧（`:108,958-1010`、`performSheetOp:943-951`）；菜单无 hide/show。
- **EXISTS（桥）**：`GET /spreadsheet/sheets` 返回 `sheets`（partPath/name/sheetId/ordinal）无 `state/visible`（`AutomationServer+V0948.swift:242-249,664`）；`POST /documents/spreadsheet/sheet-op` ops add/duplicate/rename/delete/move（`:665`）。
- **MISSING/PARTIAL**：`XLSXSheetStructureCore` 不识别/不改 `state`、无 last-visible 保护；`SpreadsheetViewerView` 不做可见 tab 过滤/隐藏操作/默认可见表选择；删除唯一可见表（但还有隐藏表）目前仅 `lastSheet` 按总表数判断不够；无 `hide/show` 桥 op/错误码/测试。

### 7.3 设计契约

**Core：`Features/Office/XLSXSheetStructureCore.swift` 扩展**
- 新 `enum Visibility: String, Codable, Equatable, Sendable { case visible, hidden, veryHidden }`；`SheetRef` 增加 `var visibility: Visibility = .visible`（旧构造默认 visible；所有构造/比较/输出更新；bridge JSON 加 `visibility`/`visible`）。
- `parseWorkbook` 解析每个 `<sheet>` 的 `state` 属性：缺失/`visible` → `.visible`；`hidden` → `.hidden`；`veryHidden` → `.veryHidden`；其它未知值 → `.failure(.malformedWorkbook)`（安全拒绝）。`WorkbookInfo` 保持 sheets；helpers `hasVisibleSheet`, `firstVisibleOrdinal`, `visibleCount`.
- 新 Failure cases：`lastVisibleSheet`（code `last-visible-sheet`）、`invalidSheetState`（`invalid-sheet-state` 或归 malformed；计划用 `last-visible-sheet` + `invalid-sheet-state`）。
- `hide(workbookXML:relsXML:ordinal) -> Result<String, Failure>`：ordinal 1-based 存在校验；读取 info；若目标不是 visible → `.invalidSheetState`? UI hide only visible; if hidden -> no-op? Define: target `.hidden`/`.veryHidden` → success unchanged? Safer failure `invalid-sheet-state` / `sheet-already-hidden`; include code `sheet-not-visible`? Let's define specific errors: `sheet-not-visible` (hide already hidden), `sheet-not-hidden` (show visible), `last-visible-sheet`. Plan truthful. `hide`: if target visibility != .visible → `.sheetNotVisible`; if visibleCount <= 1 → `.lastVisibleSheet`; else rewrite target `<sheet>` tag adding/replacing `state="hidden"` while preserving attributes byte-wise (remove existing state attr if any then append ` state="hidden"` before `/>`; keep `name`, `sheetId`, `r:id` etc).
- `show(workbookXML:relsXML:ordinal) -> Result<String, Failure>`：目标必须 hidden/veryHidden（visible → `.sheetNotHidden`）；重写 tag 去掉 `state` 属性（或 `state="visible"`? 去掉最干净、默认 visible）；返回 XML。不检查 last-visible（显示增加可见数）。
- `rename/reorder/add/duplicate/delete` 更新：
  - rename/reorder 保留原 tag 的 `state` 属性原样；
  - add 新 tag 无 `state`（visible）；duplicate 新 tag 必须**无 `state`**（复制隐藏源时新表默认可见；明确写入测试）；保留源其他关系/内容不变；
  - delete：如果目标 visible 且 visibleCount<=1 → `.lastVisibleSheet`（即使总表 >1 有隐藏表也不能删唯一可见表）；目标 hidden/veryHidden 删除允许（只要总表 >1 保留 `lastSheet`）；删除其他正常。
  - `SheetRef.visibility` 用于 Service 回读验证。
- `sheetTags` 正则/属性改写需保留其他未知属性/顺序；不改变 worksheet 部件本身（只改 workbook.xml `sheet` 标签；worksheet 内容/rels 不动）；`calcChain` 清理/`applyRecalc` 现有逻辑保留（hide/show 不改公式，不需要 clearCalcChain? hide/show 只改 workbook state，无内容/公式变化；`perform` 仍可走 applyRecalc 但不必要；保持不触发重算可减少文件变动；plan specify hide/show only writes workbook.xml and repacks, does not modify calcChain/cells；0-day verify).
- Core `sheetList`? `SpreadsheetReader.sheetList` 兼容保留返回所有 sheets（含隐藏？现有工具/Markdown 读取按 ordinal；不改变现有 API 行为）；新增 `sheetInventory(of:) -> [(ref: SheetRef)]` or `sheetVisibility(of:) -> [Int: Visibility]`；Viewer uses `SpreadsheetReader.sheetRefs(of:)` to derive all sheets + visibility; `Sheet` read by ordinal unchanged. Bridge returns all including hidden with visibility.

**Service/Viewer**
- `XLSXSheetStructureService.Op` 增加 `hide(Int)`, `show(Int)`；`perform` 调 Core hide/show；verify 回读 `parseWorkbook` 验证目标 state 和至少一张 visible；错误映射中文案；backup/rollback/atomic write 复用现有（原地修改失败回滚、独立 output 不改源）。
- `SpreadsheetViewerView`：
  - 状态：`sheetRefs: [XLSXSheetStructureCore.SheetRef]`（完整含 ordinal/visibility），`sheets` 保留可见 tab 列表 `[(index:Int,name:String)]`（index=原 ordinal，保证 `load()`/sheetBuffers/原始 API 按 ordinal 一致）。`load()` 对 xlsx：`sheetRefs = SpreadsheetReader.sheetRefs(of: fileURL)`；`sheets = sheetRefs.filter(.visible).map{(ordinal,name)}`；若原 `activeSheetIndex` 对应隐藏表/不存在 → 选择最接近/首个可见表 ordinal；若 visible 为空（异常工作簿）→ `allHiddenWorkbook = true`、`sheets` 暂列第一张供只读预览/提示、`activeSheetIndex=1`、禁止直接保存？Plan: viewer shows banner "No visible worksheets in this workbook" and menu `Unhide Sheet` allows show one; `load()` still reads sheet 1; normal save (cell edits) should be disabled until at least one visible? Better disable editing/save while all hidden (`allSheetsHidden` guard) to avoid corrupting; after Unhide via context menu allowed; show banner. E2E covers.
  - tab 栏只渲染可见 `sheets`；当前 `activeSheetIndex` 为 ordinal；`performSheetOp` 成功后重读 `sheetRefs`（用 outcome.sheets 含 visibility）并重建 `sheets` 与 `activeSheetIndex`：hide 当前 -> 切换到原位置相邻的可见表（优先后一张/前一张，服务/View 计算 `nextVisibleOrdinal`）；show 成功 -> 目标成为可见并激活；delete visible 后 -> 相邻可见；rename/move -> 保持当前 ordinal 对应的可见表（move 只改顺序，ordinal 重排后需按 sheetId/partPath 追当前表？现有 O-19 用 ordinal activeAfter 计算；计划要求 move 后保持同一张表而不是按旧序号错位——Viewer 记录 current partPath/sheetId 映射新 ordinal，0-day 核对现有 move 行为；至少不能选到隐藏表）。
  - 菜单：现有 Add/Duplicate/Rename/Move/Delete + `Hide Sheet`（AX `spreadsheet.sheet.hide`，target current visible；若仅剩一张可见则 disabled，help “At least one worksheet must remain visible”）+ `Unhide Sheet` 子菜单列出 `sheetRefs.filter(visibility != .visible)`（label 带 `(Hidden)`/`(Very Hidden)`，AX `spreadsheet.sheet.unhide.<ordinal>`；无隐藏表时 disabled）。
  - `performSheetOp` 调用 Service；错误 alert/flash 使用 `Failure.message`（`last-visible-sheet` 明示）；成功后清缓存重载当前表并保留 dirty 保护（沿用 O-19：先保存 dirty 当前表，失败 abort）。
  - 桥/工具读取/保存：`SpreadsheetXLSXWriter` 写回保持 workbook.xml 不改（验证是否 writer 重新生成 workbook? 0-day 核对：若 writer 仅替换 worksheet XML 则 state 保留；若重写 workbook 需保持 state；计划要求保存单元格不得丢失 state，补测试）。

**桥/文档**
- `GET /spreadsheet/sheets {path}`：每个 sheet 增 `visibility: "visible"|"hidden"|"veryHidden"`、`visible: bool`（保持旧字段 partPath/name/sheetId/ordinal 不变）。
- `POST /documents/spreadsheet/sheet-op`：`op` 增加 `"hide"|"show"`，用 `sheet` 1-based ordinal；成功返回 `outcome.sheets` 带 visibility；错误码新增 `last-visible-sheet`、`sheet-not-visible`、`sheet-not-hidden`、`invalid-sheet-state`；现有 add/duplicate/rename/delete/move 行为扩展保留 state（duplicate 新表 visible；delete 唯一可见拒绝）。
- 不新增 Agent 工具名/参数语义改变（`spreadsheet` 工具仍按 ordinal 读取所有表；`GET /spreadsheet/sheets` 是观测面）；更新 `docs/BRIDGE.md`、ep 目录；`tests/check-routes.py`。

### 7.4 状态机、真值表与错误码

**可见性状态机（每表）**：`visible` --hide(且可见数>1)→ `hidden` --show→ `visible`；`veryHidden` --show→ `visible`（保留原 veryHidden 只有读/写入不主动创建；隐藏新/复制表写 `hidden`）；禁 `visible(唯一)` --hide/delete→ 拒绝。**文件操作状态**：读取→校验→备份→临时包写→`unzip -t`→回读 verify→原子替换/提交备份；任何失败回滚。

**真值表**

| 操作/状态 | 结果 |
|---|---|
| parse `<sheet state="hidden">` | `SheetRef.visibility=.hidden`，Viewer tab 不显示，桥返回 hidden |
| parse `state="veryHidden"` | `.veryHidden`（不出现在可见 tabs；Unhide 子菜单可见并标明 very hidden；show 后 visible） |
| parse 未知 state 值/缺失 `state` | 缺失/visible → `.visible`；未知值 → `malformed-workbook` 失败（不改文件） |
| 隐藏 1 of 3 可见表 | 成功；workbook tag `state="hidden"`；其他字段/部件字节不变；Viewer 当前切相邻可见；`visibility` 回读 hidden |
| 隐藏唯一可见表（其它都是 hidden） | `last-visible-sheet` 拒绝零写；UI Hide disabled |
| 隐藏已隐藏表 | `sheet-not-visible`（或幂等？定义 reject 明确） |
| 取消隐藏 hidden/veryHidden | 成功；去掉 `state`；变 visible 并可激活；`lastVisible` 不适用 |
| 显示已可见表 | `sheet-not-hidden`；零写 |
| 复制隐藏表 | 新表 visible（源保持 hidden）；新表名唯一；新 tag 无 state |
| 复制可见表 | 新表 visible；现有行为不变 |
| 重命名/移动隐藏表 | state 保持不丢；移动后顺序按 workbook `sheets` 排，不把隐藏变可见 |
| 删除唯一可见表（还有隐藏表） | `last-visible-sheet` 拒绝零写（即使总表>1） |
| 删除隐藏表（总表>1 且有可见） | 成功；其余可见性保持；若删除后只剩 1 可见正常 |
| 删除最后一张表（总表 1） | `last-sheet`（现有）拒绝 |
| 全部表 hidden/veryHidden 的异常工作簿打开 | Viewer 只读预览首表 + banner + 禁用普通保存/单元格编辑；Unhide 菜单可选一张 show 后恢复 |
| 保存单元格编辑（Writer） | 不改 workbook.xml state；重新打开隐藏表仍 hidden；0-day 核对 Writer 保留 workbook |
| 结构操作失败（写/verify/回读） | 原文件不变（`.bak`/备份历史回滚）；内存 model 不切换；错误提示 |

**错误码**：新增 `last-visible-sheet`、`sheet-not-visible`、`sheet-not-hidden`、`invalid-sheet-state`（Core/Service）；复用 `invalid-index`、`malformed-workbook`、`malformed-package`、`last-sheet`、`formula-reference`、`unsupported-content`、`too-many-sheets`、`unsupported-file`、`io-failed`、`same-path`、`output-exists`、`write-failed`。

### 7.5 UI 线框

```
Spreadsheet Viewer tabs (with hidden sheet in workbook)
┌──────────────────────────────────────────────────────┐
│ Sheet1  Sheet3   ⋯                                   │
│  (Sheet2 state="hidden" is not shown)                │
│  ⋯ (cell grid for active visible sheet)             │
└──────────────────────────────────────────────────────┘
Sheet menu (⋯):
  Add Sheet / Duplicate Sheet / Rename Sheet…
  ─────────────────────
  Hide Sheet                      (disabled if last visible)
  Unhide Sheet ▸  Sheet2 (Hidden)
                  Secret (Very Hidden)
  Move Left / Move Right
  Delete Sheet…
Banner (all-hidden abnormal workbook): ⚠ No visible worksheets… use Unhide Sheet
```

### 7.6 性能与安全预算

- hide/show 只改 workbook.xml 的 sheet 标签并重打包；O(表数/包大小)，沿用 O-19 解包/回读/大小限制；不解析/重写 worksheet 内容；不新增临时文件残留；原子写+`.bak`/备份历史回滚。
- 隐藏不是加密/安全边界：UI 说明“隐藏只影响标签显示，不保护工作表数据”；不宣称权限保护（工作表保护留后续）；桥/读取仍可访问隐藏表（工具按 ordinal），不泄露到外部/同步。
- 校验：parse 严格，未知 state 拒绝；任何操作后 `visibleCount >=1` 验证；duplicate 隐藏源不继承隐藏状态；不触碰公式/命名区域引用检测（改名/删除仍按 O-19 拒绝公式引用）；不破坏共享字符串/样式/图表。
- 文件兼容：旧 xlsx 无 state 正常 visible；输出 OOXML 属性顺序无碍；`.xlsx` only。

### 7.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `Visibility` 解析、hide/show、rename/move/add/dup/delete 可见性保持、last-visible guard、duplicate visible、unknown state 拒绝 | `XLSXSheetStructureCore` 扩展 + harness `testV0949Core`（多 fixture XML 断言；`visibility` roundtrip/失败码） |
| Service/IO | Op hide/show、备份/原子写/rollback、独立回读含 visibility、Writer 保存单元不丢 state | E2E：真实 xlsx fixture（3+ 表/隐藏表）解包 assert workbook.xml；hide/show 成功/拒绝；Writer 保存后 state 保留；失败回滚 |
| Reader/Viewer | sheetRefs/可见 tabs 过滤、active 可见选择/相邻切换、菜单 Hide/Unhide/disabled/空警告、AX/三语 | 快照 `xlsxsheetvisibility`；AX 操作 hide/show/删除最后可见/隐藏表改名；重启/重开文件 active 首可见；旧 O-19 菜单回归 |
| 桥/文档 | sheets visibility 字段、sheet-op hide/show/错误码、ep/BRIDGE/check-routes | E2E 桥调用 assert 字段/错误码/文件重开；`v0948` O-19 回归测试兼容（新字段不破坏旧断言） |
| 定向 E2E + 回归 | `xlsx-sheet-visibility`（新增）；回归全部 spreadsheet/XLSX E2E（list from targeted.json: `xlsx-sheet-management`、spreadsheet-*、freeze/hidden-rows/merges/conditional/formula/CSV/writeback） | 新定向 ≥16；旧全部通过；无公式/隐藏行列行为变化 |

### 7.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 隐藏表仍被 View 保存/结构操作选到或公式引用丢失 | Viewer 过滤可见 tabs + ordinal 映射，active 始终可见；test sheetIdentity 追踪；core checks |
| 删除/隐藏后没有可见表导致 Excel 打不开 | 所有路径检查 visibleCount；delete last visible / hide last visible 拒绝；异常全隐藏输入只读并允许显式 unhide |
| duplicate/rename/move 丢 state 或把隐藏变可见 | SheetRef 显式 visibility；按 tag 属性改写并保留其余属性；独立断言每种 op 的 state |
| Writer 重写 workbook 导致隐藏状态丢失 | 0-day 核对 `SpreadsheetXLSXWriter` 保存路径；E2E 保存单元后 parse workbook 断言 state；若需修 Writer 则只保留/写回 workbook.xml 原字节或保留 state |
| UI/主题/菜单破坏旧工作表管理/AX | 增量菜单项保留旧 identifier；回归 O-19 E2E 与快照；隐藏仅影响标签显示文案清晰 |

**依赖与顺序**：依赖 O-19（XLSXSheetStructureCore/Service/Reader/Viewer 已落地）；0-day 先做多表含 state fixture/Writer 行为核对；批次 2/3 先行（修改 Office 核心，与其余项解耦）；注意与 F-20 等共享 `AutomationServer+V0949.swift` 追加片段。

---

## 8. ⑧ 运营能力 P-21：运营日历到期提醒、免打扰与去重（M）

### 8.1 用户场景

- 用户每天打开运营工作台才看到今日待办；希望在设定的本地时间收到一次简洁提醒（例如 09:00），包含今天到期/已过期的草稿与未完成 Runbook 步骤数量与少量标题，不再靠记忆。
- 用户可能锁屏/专注模式/通知预览脱敏；提醒必须遵守全局免打扰时段与每日 routine 预算，锁屏时进摘要而非丢失；同一天不重复提醒；应用当天没开则下次启动只补当天一次，不补历史堆积；点击通知能到运营日历（至少打开运营工作台），不要打开无关面板或自动发布/改期。

### 8.2 现状依据（2026-12-22 `main` `a781c8ab` 复核）

- **EXISTS（日历队列/条目）**：`PromotionCalendar.entries(posts:campaigns:now:calendar:)` 汇总草稿/已发/战役/未完成 Runbook（`Features/Promotion/PromotionCalendar.swift:65-113`）；`todayQueue` 过滤草稿/未完成 Runbook 且 day ≤ today、按 overdue 优先（`:115-129`）；`Entry` 有 id/date/kind/title/platform/overdue/done（`:27-53`）。
- **EXISTS（UI 入口与既有 Sheet）**：`PromotionCalendarSection` 显示今日队列/月视图/冲突/ICS 导出（`PromotionCalendarSection.swift:5-44,46-135`），无提醒配置/状态入口；`PromotionView` 通过 Agent 窗口 `.promotion` 目的地渲染（`Features/Agent/AgentWindowRoot.swift:127-137`; `AgentWindowDestination` 在 `:5` 起）。
- **EXISTS（通知基础设施）**：`ProactiveNotificationStore.deliver(title:body:tier:)` 处理锁屏/模式/免打扰/每日 routine 预算/预览脱敏并记入 `NotificationHistoryStore`（`ProactiveNotificationStore.swift:60-120`；`NotificationPolicy.shouldHoldRoutine:46`、`previewsRedacted:32`）；`NotificationRouter.handleAction` 统一路由类别/深链（`App/NotificationRouter.swift:60-115`），现有深链 categories：update/agent/download/explainer/task/web/job。
- **MISSING**：全仓无 `PromotionReminder*`/运营提醒配置/状态/每日去重；无运营提醒通知类别/深链路由；`PromotionCalendarSection` 无入口；无桥端点/测试。运营自动化 `OperationsLoop` 是每日循环记录不是到点提醒（不重复实现其逻辑）。

### 8.3 设计契约

**Core**：`Features/Promotion/PromotionReminderCore.swift` — `nonisolated enum PromotionReminderCore`
- `Config: Codable, Equatable, Sendable { enabled: Bool = false, hour: Int = 9, minute: Int = 0 }`；`normalized`（hour 0...23/minute 0...59，非法返回 nil/默认）；存储键 `promotion.reminderConfig`（AppPrefs data JSON，手写 decodeIfPresent 缺键/坏值回落默认 disabled；本机普通配置，不新增同步域）。
- `State: Codable { lastEvaluatedDay: String?, lastDeliveredDay: String?, lastOutcome: String?, lastFiredAt: Date? }`（本地持久化 JSON key `promotion.reminderState`；`dayKey` 用 Calendar 本地 `yyyy-MM-dd`；只存摘要状态，不存标题/正文）。
- `EntryReminder { id, title, kind, overdue, date }`? 只从 `PromotionCalendar.Entry` 计算；`digest(entries:dueDay:calendar:)` 收集 queue-like due 条目：filter `(kind == .draft || kind == .runbook) && !done` 且 `calendar.startOfDay(date) <= startOfDay(now)`；按 overdue 优先/date/title/id 排序；取前 `maxPreview=3` 标题（截断 60 字）+ `dueCount/overdueCount`；`Summary { dayKey, total, overdue, titles:[String], entryIDs:[String] }`（`entryIDs` 用于去重指纹，不持久标题）。
- `isDue(config, state, now, calendar) -> Bool`：enabled；`now` 的本地分钟 ≥ hour*60+minute；且 `state.lastEvaluatedDay != dayKey`（每日只评估一次）且 `state.lastDeliveredDay != dayKey`；如果已到点且未评估/未送，true；为避免当天晚些新条目在已提醒后再弹，使用 lastEvaluatedDay 阻止第二次（即使空）。若应用整天未开，下次启动后当天晚些 `isDue` 为 true → 只补当天一次（不补昨天）；`state` 记录 dayKey 后不再补。
- `makeDecision(config, state, entries, now, calendar) -> Decision`：`skip(reason: disabled/before-time/already-evaluated)` / `empty(dayKey)` / `notify(summary, dayKey)`；通知 body 由 UI/Store 本地化生成计数摘要，不包含标题内容? 可含 top titles？开放问题默认 body 只含数量/类型 + 最前 1? 为隐私与脱敏默认 body = 本地化模板 "2 due today, 1 overdue — open Operations calendar"（不含标题；摘要预览可在 UI 内看）。Core 返回 `Summary` counts; Store builds body safely. `titles` maybe not used in notification; UI could use? No need, remove titles from Summary to avoid leak; but reminders useful with titles. ProactiveNotificationStore replaces body with "Open Desire for details." if previewsRedacted; when not redacted titles helpful. Could include titles in body via Store based on policy? Policy is inside store; `NotificationPolicy.previewsRedacted` public var; Store can build body with titles if !redacted? But `deliver` applies redaction itself. Simpler include count + titles in body string; `deliver` will redact if policy requires. User default likely redacted? Privacy safe. Plan: Core Summary includes `previewTitles` (up to 3, 60 chars); Store builds body; deliver applies policy redaction. Good.
- `record...` helpers produce new State (`markEvaluated(dayKey, outcome, now)`; `markDelivered(dayKey, now)`), pure `nextState`.
- 空队列：`empty` 仍记录 lastEvaluatedDay=dayKey，防止每分钟重复评估；`lastDeliveredDay` 不变。
- Timezone/Calendar: local Calendar.current; config hour/minute local; no timeZone customization (后续候补).

**Store**：`Features/Promotion/PromotionReminderStore.swift` — `@MainActor final class PromotionReminderStore: ObservableObject`
- `static let shared`；`@Published private(set) var config: Config`；`@Published private(set) var state: State`；`@Published private(set) var lastSummary: Summary?`；加载/保存 UserDefaults via `AppPrefs.defaults`（data JSON + 手写 decode 容错）；Timer 每 60s tick（或在 app 生命周期注册；参考 DPPUpdateMonitor/AgentScheduler）；`start()` 幂等；`setConfig(enabled,hour,minute) -> Result<Void, Core.Failure>`（校验，保存；enabled true 且当天还没评估/到点则可调用 `runIfDue`—或者 tick 下一分钟触发；计划 setConfig 后立即 `runIfDue()` 若已过点且 enabled 会自动发送，可能用户刚开启就弹；明确：setConfig 仅在 tick 或 `runNow` 触发，不立即自动弹出；打开 UI 后到下一次 tick ≤60s）。
- `runIfDue(now: Date = Date())`：取 `PromotionStore.shared.posts/campaigns` → `PromotionCalendar.entries` → Core decision：
  - skip disabled/before-time/already-evaluated → return status (no writes)
  - empty → state = markEvaluated(dayKey,"empty") save；no notification
  - notify(summary) → 调新通知方法 `ProactiveNotificationStore.shared.deliverPromotionReminder(title:body:summary:)` (or generic extension with deepLink) → 记录 NotificationHistoryStore source `"promotion"`；state markEvaluated + markDelivered；保存；`lastSummary=summary`。
- `runNowForTesting()` / `POST /promotion/reminders {runNow:true}` calls `runIfDue(force: true?)`? Need not bypass "before time" maybe debug route can override `now` or force. For E2E deterministic: bridge `POST /diag/promotion-reminder/run {now?:epoch, force?:bool}`? Better normal endpoint supports `runNow:bool` which evaluates with current time ignoring schedule hour but still respects enabled/already-evaluated? For test we want deterministic seed posts then set enabled+hour/minute and call `runIfDue(forceBeforeTime:true, now:)`? We can add DEBUG-only `POST /diag/promotion-reminder/evaluate {now?:epoch, force?:bool}` to run same decision path with injected timestamp and force enabled; then check history/state. Production UI could have "Send Test Reminder" maybe not; avoid bypass. Plan: DEBUG route for E2E plus normal `POST /promotion/reminders` config GET/POST with optional `runNow?:true` at current time (only if due/evaluated false). Good.
- Notification integration:
  - `ProactiveNotificationStore` add `func deliverPromotionReminder(title: String, body: String, dayKey: String)` or refactor `deliver` with optional `deepLink: String? = nil`, `source: String? = nil`, `category: String? = nil`. To respect policy/admit, implement via existing `deliver`/`admit` and record source `promotion`, category `PROMOTION_REMINDER`, userInfo `["deepLink":"promotion.calendar"]`, notification identifier deterministic `desire.promotion.reminder.<dayKey>` (system replaces same-day notification if repeated; our state already prevents) — must modify `deliverNow` generic post currently userInfo deepLink agent (line 302); add parameter `userInfo`/`category` to internal `post` and `deliverNow`, default preserves existing behavior. Use routine tier (will respect quiet hours/budget; held summary shows it in digest). Record NotificationHistoryStore with source `"promotion"`.
  - `NotificationRouter`: add branch for identifier prefix `desire.promotion.` / category `PROMOTION_REMINDER`: open Operations workbench calendar. Need mechanism: add `NotificationCenter.Name.openPromotionCalendar` and post; `AgentWindowRoot` can observe `.onReceive` and call `switchDestination(.promotion)`; if no window/agent panel not open, call `NotificationRouter.ensureAgentPanel()` then post after small delay? Existing `ensureAgentPanel` toggles panel if not shown; store can receive event. Plan specify button click: `ensureAgentPanel`; post `.openPromotionCalendar`; `AgentWindowRoot` listens and switch destination `.promotion`; if no receiver, ensureAgentPanel opens (event posted after? could use `NotificationCenter.default.post` plus `DispatchQueue.main.async` retry or `AgentWindowOpenIntentStore`?). Keep plan concise: raise `NotificationCenter.default.post(name: .openOperationsCalendar)` and add observer in `AgentWindowRoot` (exists while panel window open) + if panel not open `ensureAgentPanel()` before posting (same actor next runloop). Good enough.
  - No new notification action buttons (or "Open Calendar" default click). Existing NotificationActionCore categories fixed 4 for custom; don't add category to its config; `NotificationRouter` still handles custom category identifier. Register category? For default click (no action buttons), `categoryIdentifier` can be `PROMOTION_REMINDER` without registering? UNNotificationCategory optional; identifier can still pass to router; but to be safe register empty category via `UNUserNotificationCenter.current().setNotificationCategories` would overwrite existing categories if not included—avoid. Use identifier prefix `desire.promotion.` and no categoryIdentifier? `NotificationRouter` checks identifier prefix. Good; content.userInfo deepLink promotion.calendar. User click default triggers `didReceive` with default action; route by identifier. Avoid touching fixed categories.

**UI**：`Features/Promotion/PromotionReminderSheet.swift` — `DesireSheetScaffold` 或 popover? Plan Sheet 460×420:
- 日历 header 增加 `Reminder…`/bell 按钮（AX `promotion.calendar.reminder.open`），带状态小点/图标（enabled?）；打开 Sheet：
  - 标题 `Calendar Reminders`，副标题说明本地提醒、只提醒今日/逾期草稿与未完成 Runbook、遵守免打扰/预算、不自动改期/发布；
  - Toggle `Daily reminder`；Time Picker hour/minute（enabled 时可用）；只读状态行：Next reminder（今天 time 若未过且未评估，或明天 time）、Last outcome（delivered/empty/held? `ProactiveNotificationStore` only returns held internally; our store can record delivered vs empty; if deliver held we can't know from `deliver` API returns void. Could modify `deliver` return outcome or record history; simpler record outcome `delivered` even if held? Honest: add `ProactiveNotificationStore.deliver` return `DeliveryOutcome`? Changing return type void → `@discardableResult func ... -> Bool` may break? Swift callers ignoring return fine; but protocol? just method. Or add new `deliverWithOutcome` internal; plan can specify `deliverPromotionReminder` returns `admitted: Bool` and record source/outcome; not essential UI. Keep status "Last evaluated: ... · Sent" if lastDeliveredDay==today else "No items/disabled". Don't claim system delivered when held; use "Notified (subject to notification settings)"? Fine.)
  - Save/Cancel; no "Send test" button (avoid spam) — maybe a note preview "Today: N due/overdue" live calculated read-only to reassure. Good: show queue count from `PromotionCalendar.todayQueue(PromotionStore.shared...)` (read-only) and a preview of what would be included (counts only) not triggering notification.
- Where else? Maybe Settings? Calendar Section only is discoverable; no Settings search update needed? Add Settings search entry? Not necessary but cross-cutting ⑩ could mention setting search? This is not in Settings. Fine.

**桥**：
- `GET /promotion/reminders` → `{ok, config:{enabled,hour,minute}, state:{lastEvaluatedDay,lastDeliveredDay,lastOutcome,lastFiredAt?}, dueToday:{total,overdue,titles?}?` only counts? No ledger content; return counts + titles? local bridge could leak post titles; better counts only for GET state; E2E can inspect NotificationHistoryStore via `/notifications/history`? Existing route maybe. We'll return config/state + `todayDue`/`todayOverdue` counts (no titles).
- `POST /promotion/reminders {enabled?, hour?, minute?, runNow?:bool}` → validate/save; if runNow true calls `runIfDue` with force? Define runNow evaluates immediately ignoring clock time but still honors config.enabled & per-day dedupe; returns `{ok, config, state, outcome:"notified"|"empty"|"skipped"}`. Not a tool; no schedule/auto publish.
- DEBUG `POST /diag/promotion-reminder/evaluate {now?:epoch, force?:bool}` to run same path with injected now (E2E); `GET` maybe no seed; use existing promotion post/campaign routes `/promotion/post`, `/promotion/campaign/generate` or debug seed. Plan: E2E creates posts/campaign via existing bridge (draft plannedFor today/overdue) and run schedule; avoid writing real user data via isolated `--data-dir`.
- Also `NotificationHistoryStore` history includes source `"promotion"`; existing `/notifications/history` route? Search? Could E2E call internal endpoint if exists; verify 0-day. If not, add DEBUG route? We can rely on `/promotion/reminders` state/outcome + `ProactiveNotificationStore.heldLines`/history route if exists; plan note 0-day.

### 8.4 状态机、真值表与错误码

**每日状态机**：`disabled` → enabled；tick 每分钟：`before-time(skip)` → `due & not evaluated` → decision:
- `empty` → state.lastEvaluatedDay=dayKey, outcome=empty → 今日结束（不通知）
- `notify` → deliver via notification gate → state.lastEvaluatedDay & lastDeliveredDay=dayKey, outcome=notified → 今日结束
- 已 evaluated → skip 今日；跨日 dayKey 变化重置可再次评估。
- 若应用未运行至次日/多日：重启后仅按今日（current local day）判断；昨天不补。`lastEvaluatedDay` 昨天 ≠ 今日 → 今日到点才可。

**真值表**

| 场景 | 结果 |
|---|---|
| config.enabled=false | tick 不评估/不写状态/不通知（即使有逾期） |
| enabled，当前分钟早于 hour:minute | skip；不写 lastEvaluatedDay |
| enabled，到点，今日队列空 | state=empty dayKey（只写一次）；不通知；当天剩余 tick skip |
| enabled，到点，有今日/逾期草稿或未完成 Runbook | 调用通知（routine），state delivered dayKey，outcome=notified；通知体计数/预览（政策脱敏后可能替换）；NotificationHistory 记 source=promotion |
| 同一天再次 tick/启停开关/runNow | `already-evaluated` skip；不重复通知 |
| 同一天新加一条逾期草稿 | 当天不再提醒（每日一次承诺）；次日再提醒 |
| 次日到点 | 因 dayKey 不同重新评估/通知；昨日状态不阻止 |
| 应用关闭错过昨天、当天 09:00 之后启动（enabled） | 当次 tick 到点（now≥time）且今日未评估 → 只发今日一次，不补昨天 |
| 应用 09:00 前启动，等 tick 到点 | 正常发送一次 |
| 锁屏/免打扰/专注模式/routine 预算满 | `ProactiveNotificationStore` 扣进摘要/预算，不绕闸；状态仍标记 notified（已进入通知管线）；held 摘要随后按现有机制补推 |
| 预览脱敏开启 | body 由 `ProactiveNotificationStore` 替换为通用文案；NotificationHistory 保存脱敏后 body |
| 点通知 | `NotificationRouter` 路由到运营工作台日历目的地（category/identifier + deepLink）；不触发发布/改期/网络 |
| config 损坏/越界 | 读回默认 disabled；POST 越界返回 `invalid-time` 零写 |
| runNow=false | 只保存配置不发送 |
| runNow=true 未启用 | `disabled` skip（不发送）；或启用同一请求后按 enabled 评估（定义按新配置+当天去重） |
| 无 `PromotionStore`/App 未就绪（测试/启动早期） | safe skip/no session；不崩；不写半状态 |

**错误码**：`invalid-time`（hour/minute 越界）、`invalid-config`、`disabled`（runNow 未启用）、`no-promotion-store`（内部/桥失败）；返回状态值 `notified|empty|skipped`；无网络/发布错误路径。

### 8.5 UI 线框

```
Promotion Calendar header
[📅 Calendar] [Conflicts] [Export ICS] [🔔 Reminder…]   ‹ Dec 2026 ›
                                  (sheet)
Calendar Reminders (Scaffold)
┌──────────────────────────────────────────────────────────┐
│ 🔔 Calendar Reminders                          [Cancel]  │
│ Reminds you once a day while Desire is running. Respects │
│ quiet hours and notification budget. Never changes posts. │
│  [x] Daily reminder                                       │
│  Time: [09]:[00]  (local)                                 │
│  Today: 2 due · 1 overdue · 0 runbook steps               │
│  Next reminder: Tomorrow 09:00                            │
│  Last outcome: Notified today / No due items / Off        │
│                                              [Save]       │
└──────────────────────────────────────────────────────────┘
```

### 8.6 性能与安全预算

- tick 每 60s 仅在 enabled 时计算 `PromotionCalendar.entries`（当前月/所有 posts/campaigns，规模既有内存集合）O(posts+steps)；只在非 evaluated 时；无网络/文件/IO 重活；state/config JSON 很小（<1KB）。
- 通知走 `ProactiveNotificationStore` 统一闸门（锁屏、免打扰、routine 每日预算、预览脱敏、通知历史）；不绕过、不改现有通知类别配置（fixed 4 categories 不动）；不新增同步域；不包含账号/cookie/正文；无自动发布/改期/发送/删除；不写 EventKit。
- 每天最多一次发送 + 一条通知历史；空队列不通知；通知正文截断标题≤3 条/每条≤60 字 + 计数；敏感预览脱敏由现有 policy 处理；点击只导航到本地工作台。

### 8.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | Config 校验/归一、dayKey/本地时间、isDue/decision、empty/deliver 状态迁移、去重/跨日/过去不补 | `PromotionReminderCore` 进 harness `testV0949Core`；覆盖 enabled/disabled、before time、empty、已发同天、次日、亏欠昨天、月底/DST 边界（本地日 key） |
| Store/Notification | config/state 持久化/重启、Timer tick、runIfDue 走 PromotionCalendar.todayQueue 逻辑、deliver routine/source/held | E2E：seed 草稿/Runbook（今日/逾期/已完成/未来）→ 配置时间/runNow → 只发一次；重启同天不重发；次日/force 再发；空队列不通知；损坏回落 disabled |
| 通知路由 | `PROMOTION_REMINDER`/identifier 路由 + AgentWindowRoot 监听切 `.promotion`；通知历史 source | E2E/路由单测：`POST /notifications/action` 或动作路由模拟 → 运营目的地/不误开其它面板；NotificationHistory 有 source=promotion；预览脱敏断言 |
| UI | Calendar header 按钮/Sheet 配置/今日计数/Next/Last/错误/保存；AX/三语 | 快照 `promotionreminders`；AX 开关/时间/保存；旧 Calendar/ICS/冲突 UI 回归；小窗口不裁 |
| 桥/文档 | GET/POST `/promotion/reminders`、DEBUG evaluate、ep/BRIDGE/check-routes | E2E 桥全流程/错误码/无标题泄漏/配置越界零写 |
| 定向 E2E + 回归 | `promotion-calendar-reminders`；回归 `promotion-calendar-ics`、`promotion-calendar-conflicts`、`v0948-features`、notifications 相关 | 新定向 ≥14 断言；旧运营/通知测试全绿 |

### 8.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 提醒骚扰/重复/误发 | 默认关闭；每日一次状态持久；空队列不通知；到点才评估；跨天重置；锁屏/免打扰/预算走既有闸；runNow 明确 |
| 泄漏标题/正文/账号 | 通知体只含计数+截断标题；`ProactiveNotificationStore` 脱敏；不含正文/账号/cookie；不新增同步；日志不记标题 |
| 点击通知去错面板/自动动作 | 新 identifier 路由分支只打开运营工作台日历；不触发发布/改期；无网络调用；如无窗口先 ensureAgentPanel 再发事件 |
| 定时器生命周期/主线程卡顿 | 轻量 60s timer 仅 enabled 且未评估时；O(posts) 内存计算；start 幂等；deinit 取消；应用未就绪 safe skip |
| 旧通知/类别配置回归 | 不改 fixed 4 类 NotificationActionCore 配置；新通知默认类别空/不改注册；回归通知动作/历史测试；0-day 核对 NotificationRouter/ProactiveNotificationStore 扩展点 |

**依赖与顺序**：依赖 P-20 `PromotionCalendar` / `PromotionCalendarSection` 与通知基础设施；0-day 核对 `NotificationRouter` 对无类别/identifier prefix 的处理、通知历史/桥测试入口、AgentWindowRoot 事件方式；批次 6/7（最后收尾），与 F-20 通知相关但不共享类别配置（F-20 不新增通知类型）。

---

## 9. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

| 轨道 | 本版取值 | 说明/出口 |
|---|---|---|
| ⑪ DPP 持续完善 | **取 1 项：F-20（兼 ⑪ DPP 盘点）** | F-20 延续 F-19 更新预检的供应链安全闭环：补更新忽略偏好与信任/版本钉住管理 UI；不改 DPP 协议 schema、签名算法、优先级、适配器合并规则、`verifiedPayload`/`enforcePin` 拒绝语义、同步域；盘点结论写入 §14 规划检查与后续实施记录（若实施完成后有规则变化再补 `AGENTS.md`/`ARCHITECTURE-DECISIONS.md`）。Harness：`DPPAdapterUpdatePrefsCore`；E2E `dpp-adapter-update-prefs` + 回归 `dpp-adapter-update-preview`/`dpp-adapter-signing`/`v0948-deep`。 |
| ⑫ Website 定期更新 | **本版无改版** | 不新增/改 website 页面、FAQ/JSON-LD/画廊；发版时按 `docs/VERSION-PLANNING.md` §5/website 清单仅同步版本号、下载链接、SHASUMS、What's New、sitemap/IndexNow（由发版流程统一处理，不在本规划实施范围）。 |
| ⑬ desire-tools（Rust 扩展） | **本版无 Rust 改动/无新提取器/工具** | 不新增 extractor/代理/沙箱能力，不动 `crates/` 与 sidecar；PoC 不涉 Rust；发版时 `scripts/check-rust.sh` 仍照常运行作为既有闸门（无变更）。后续新格式 extractor 保留 BACKLOG §2.9/§3.4 原门槛。 |

## 10. 贯穿、跨条目契约与工程约定

### 10.1 可靠性与质量（⑨）

- **不静默写/确认与回滚**：B-22 导出需覆盖确认 + `.bak`；A-20 活跃会话拒绝清除 + `.bak`；F-20 信任/钉住/忽略显式动作与确认，不改校验收紧/绕过；W-21 保留任务字段、不静默降级；V-21 任一 target 失效整批零写；I-20 全量 validate + 10min planHash + replace confirm + 回滚清理新资产；O-22 每次操作后可见表 ≥1 + 备份/原子写/回读；P-21 去重/状态损坏回落 disabled、通知走既有闸。
- **数据兼容**：所有新增持久字段（B-22 schedule/lastScheduledAt、A-20 无新字段但沿用 Optional draft/queued 字段、F-20 prefs ignored map、W-21 沿用可选 workflowInputs/signature 无新必需键、V-21 无新工程字段、I-20 无工程字段/仅 store presets + 受管资产、O-22 workbook XML 标准 state 属性、P-21 config/state JSON）全部 Optional/手写 `decodeIfPresent` 或独立新键默认值；旧文件旧 JSON 缺键/损坏不崩；不改变既有字段编码键/顺序。
- **尺寸与边界**：列表/预览上限（A-20 200 条/预览 120+80 字；B-22 报告 500 条/200 limit；F-20 prefs 100；I-20 30 预设/10 图/2MB/图/8MB 总；O-22 255 表沿用 O-19；P-21 3 标题/60 字）；尺寸超限明确失败关闭，不截断后仍宣称完整。
- **生命周期/取消/并发**：B-22 checker 不并发、Monitor timer 幂等；A-20 active 会话不写；F-20 monitor check 进行中不重复；W-21 保存单次主线程；V-21 一次 commit；I-20 plan 10min TTL，写临时/回滚；O-22 现有 Service 原子/回滚；P-21 timer 60s 轻量、状态单写。所有 IO/哈希/大复制不在 SwiftUI body，不在主线程重活；按需任务取消/失效安全。
- **测试全自动**：只用 CLI 桥/封闭实例/本地假端点（`launch-hermetic.sh --data-dir`），不触 `/Applications/Desire.app`、不请前台授权、不占用户端口；`--automation` 下不弹真实系统通知/不自动联网计划（E2E 用 DEBUG 路由/假服务）；清理按测试记录的 id/路径，不改真实偏好/会话/书签；环境跳过（exit 3）不算通过/失败，单独记录。

### 10.2 可发现性（⑩）

- 8 项各有明确入口/入口改进（B-22 Health Sheet 按钮；A-20 History header/行徽标；F-20 Settings 区域按钮/报告弹层；W-21 现有 Schedule Sheet/菜单；V-21 现有 Color Grading/Color Look Sheet；I-20 Batch Watermark Sheet；O-22 Spreadsheet tab 菜单；P-21 Promotion Calendar header）。不新增顶层菜单或独立窗口。
- **三语**：所有新/改可见字符串用 `String(localized:)`/`Text` 标准本地化，键进 `apps/macos/Desire/Localizable.xcstrings` 三语（en/zh-Hans/zh-Hant），不造只差省略号/大小写冲突的键；不手改已有已发布语言；新增/改动时按现有本地化工具检查覆盖/格式/符号冲突。
- **AX/help/快照**：新按钮/Sheet/行加稳定 `accessibilityIdentifier`（计划中列出），提供 `.help`；关键 UI 加离屏/快照 fixture 以覆盖（`dpptrust`、`agentdraftcenter`、`bookmarkhealthschedule`、`promotionreminders`、`imagewatermarkpack`、`xlsxsheetvisibility`、`videocolorlookbatch`，必要时在 `AutomationServer` snapshot switch 注册），不依赖截屏/电竞级前台。
- **桥与文档**：新端点登记 `ep` catalog（`AutomationServer+V0949.swift` 的 `v0949EndpointCatalog` 并入 `GET /`）、`docs/BRIDGE.md` 端点说明/示例/错误码；`tests/check-routes.py` 静态扫描；旧端点新字段向后兼容（不删除/不改旧 key 语义）；不新增 Agent 工具名（现有 `scheduleWorkflow` 桥结构化字段属桥；新工具→不做）。
- **版本沉淀（实施后执行，本阶段不做）**：`CHANGELOG` 用 `scripts/changelog.py add` 逐项写 Unreleased；What's New ≥3 条三语（≥0.9.49）；`docs/ROADMAP/README/BACKLOG/AGENT-HISTORY` 回填实际数字/提交/偏差；发版待用户说「发」。

### 10.3 共享文件、新目录与工程约定

- 新 Core 全部 Foundation-only 文件（仅 Foundation/CryptoKit/无 SwiftUI/AppKit），加入 `tests/run.sh` SOURCES + `tests/main.swift` 的 `testV0949Core`（或按文件独立函数并在 main 调用；确保 `tests/run.sh` 能编过）。新 Core/.swift 均按 file-system-synchronized group 自动入 Xcode 工程，无需改 pbxproj。
- 新文件建议清单（实施可合并同域私有小类型，但遵守一文件一类型与目录归属）：
  - `Features/Bookmarks/BookmarkHealthScheduleCore.swift`、`BookmarkHealthReportCore.swift`、`BookmarkHealthMonitor.swift`、`BookmarkHealthReportService.swift`、`BookmarkHealthScheduleSheet.swift`
  - `Features/Agent/AgentConversationDraftCenterCore.swift`、`AgentConversationDraftCenterService.swift`、`AgentConversationDraftsSheet.swift`
  - `Features/Agent/PageProtocol/DPPAdapterUpdatePrefsCore.swift`、`DPPAdapterUpdatePrefsStore.swift`、`DPPPublisherTrustSheet.swift`
  - `Features/Workflows/WorkflowScheduleRecurrenceCore.swift`（修改 `WorkflowScheduleSheet.swift` 等）
  - `Features/VideoPro/ColorLookBatchCore.swift`（修改 store/view）
  - `Features/ImagePro/ImageWatermarkPresetPackCore.swift`、`ImageWatermarkPresetPackService.swift`、`ImageWatermarkPresetPackSheet.swift`
  - 扩展 `Features/Office/XLSXSheetStructureCore.swift`/`Service`、`Features/Browsing/SpreadsheetViewerView.swift`、`Features/Agent/SpreadsheetReader.swift`
  - `Features/Promotion/PromotionReminderCore.swift`、`PromotionReminderStore.swift`、`PromotionReminderSheet.swift`
  - `App/AutomationServer+V0949.swift`（新路由 handlers + `v0949EndpointCatalog`；挂在 `AutomationServer.swift` route 扩展/`GET /` catalog 末尾；不要塞进巨型主文件大段）
- 共享文件（`AutomationServer.swift`、`Localizable.xcstrings`、`tests/targeted.json`、`tests/run.sh`、`tests/main.swift`、`docs/BRIDGE.md`）按项小步追加/提交，避免并发编辑同段；`AutomationServer+V0949.swift` 按条目分区追加，集成时一次合入。
- 不新增 App Sandbox/entitlements/TCC 请求；不引入第三方依赖；不改后端/同步域/服务端白名单；不触碰用户 `/Applications/Desire.app`、默认域偏好与真实服务端口。

### 10.4 跨条目契约与依赖

- **共享基座**：
  - 通知：F-20/P-21 都走 `ProactiveNotificationStore`，但 F-20 不新增通知类别，P-21 只新增 `PROMOTION_REMINDER` 深链分支（不改 fixed 4 类配置）；若合并实现，先 F-20 后 P-21 修改通知文件，避免双方同时改 `ProactiveNotificationStore` 的 `deliver` 默认分支（可只加可选参数默认保持旧行为）。
  - 会话/Agent：A-20 只读/清除非活跃会话草稿，不改 `AgentSessionStore` 的消息循环/预算/导出/搜索；W-21 只改工作流调度任务视图/字段；F-20 在 DPP PageProtocol；三者共享 Agent 目录但文件独立。
  - Office：O-22 改 `SpreadsheetReader.sheetList` 不破坏旧签名（新增 inventory API），所有 XLSX/CSV 回归必须跑；B-22/其他不改 Office。
  - AutomationServer：所有新路由在 `+V0949`，`AutomationServer.swift` 只增加单个 switch 调用/catalog 追加与 snapshot switch 可选；减少大文件重编。
- **用户数据写入边界**：B-22 报告文件只写用户选择路径、A-20 会话 `.json.bak`、I-20 受管资产/新目录、O-22 工作簿原地或新输出、F-20 本地 prefs、W-21 任务 JSON、V-21 内存工程草稿、P-21 本地配置/状态；每项写前校验、写后回读或原子替换、失败保留旧有效数据。
- **不与既有功能冲突**：不新增 Agent 工具名（`tests/check-capture-actions.py --fix` 不需更新工具名夹具；若 `scheduleWorkflow` 工具描述不改则 tool-names 不变；所有新入口走 UI/Store/桥）；不改 `Routing`/`EndpointCatalog` 旧条目参数；不动 sync domain whitelist；不改 DPP 协议 schema/SDK；不改 WhatsNew 结构（发版前更新）。

---

## 11. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 11.1 五维能力证据（每项验收按此）

| 条目 | ① 声明/配置 | ② 执行接线 | ③ 用户可见结果 | ④ 持久化/重开 | ⑤ 异常恢复 |
|---|---|---|---|---|---|
| B-22 | Schedule/Report schema+limit+hash 声明；默认 disabled | Health Sheet/桥→Monitor→Checker→ReportService→文件 | Schedule Sheet 状态/Next；Health Sheet Export 按钮/收据/Reveal；错误 notice | 计划与 lastScheduledAt 重启读回；报告文件回读 verify；结果内存仅本次（重启无报告需重检） | 坏 schedule 回落 disabled；running/无报告拒绝；非法路径/覆盖确认/写失败保留旧文件；篡改 verify 拒绝 |
| A-20 | Core 摘要/过滤/clear 模式/上限；不读 base64 | History header/行徽标→Sheet→Service→ConversationStore `.bak` 更新→磁盘 | Sheet 列表/预览/徽标/空态；Open 加载会话；丢弃确认与结果 notice | 丢弃后会话文件/重启列表消失，其他字段保留；恢复的草稿/队列仍由 A-19 读回 | 活跃会话拒绝、不存在/无草稿/写失败零写；旧 queuedMessages 可读/可清；响应无附件正文 |
| F-20 | Prefs schema/digest 精确匹配/信任/钉住校验；新字段 Optional | Checker.Result digest→Monitor ignore 过滤→Settings/Preview/Trust Sheet→TrustStore/PrefsStore；桥 | Settings 入口/徽标/报告 Ignore；Trust Sheet 信任/撤销/钉住；untrusted-key 确认；更新通知不再重复 | ignore/trust/pin 重启保留；损坏忽略项清理；内容变更 digest 不再匹配 | 非法 digest/指纹/版本/超限拒绝零写；untrusted/unsigned/pin 仍拒绝；不自动信任/安装 |
| W-21 | RecurrenceSpec 五模式校验/过期 once 拒绝；沿用输入签名 | Sheet 回填/编辑→updateWorkflowSchedule→同 task 更新→Scheduler 既有 due/fire→runner inputs | Sheet 准确回显/Next/错误/needs-review；保存后任务列表/周期正确；菜单不丢 trigger | task JSON/重启回读周期/输入/trigger/lastResult/id 保留；next 计算一致 | 越界/过去 once/敏感输入/签名变更阻断保存或运行；无降级、无部分更新 |
| V-21 | Batch Core 目标分类/原子 project/unchanged/no-eligible | Inspector/Color Look Sheet→Store.applyColorLookBatch→Core→一次 commit→undo | 菜单/Sheet 显示 N Clips/跳过提示/结果 notice；Undo 一次恢复 | 工程草稿保存包含批次后的 grade；重开保留；undo 栈按现有草稿策略 | 缺 look/clip/无视觉目标零写；无变化不增 undo；非目标片段不变；桥错误详情 |
| I-20 | Pack schema/资产哈希/限额/冲突/planHash/TTL；受管目录 | Sheet 导出/导入→Service 读/校验/写临时→Preview Sheet→apply→Store presets 更新+undo；桥 | 导出收据；Preview 冲突/策略/替换确认/Apply/Undo；错误提示；空态 | 导出包重开/他机导入后预设与图片水印路径可用（受管）；重启 store 保留；undo 仅会话 | 缺/篡改/超限/坏图/路径逃逸拒绝；写失败恢复旧预设并清新资产；replace 未确认零写 |
| O-22 | SheetRef.Visibility + parse schema + last-visible 规则 | Core hide/show/各 op 保持→Service 备份/回读 verify→Reader/Viewer 过滤 tabs/菜单→桥 | 隐藏表不出现在 tabs；Hide/Unhide 菜单/禁用/提示；异常全隐藏只读警告；保存后重开可见性一致 | workbook XML state 原样保存；重启/重开 tabs 与 active 可见；Reader 按 ordinal 可读；Writer 保存不丢 state | 未知 state/最后可见删除/隐藏拒绝零写；写/verify 失败回滚旧文件；异常全隐藏不崩溃可恢复 |
| P-21 | Config/State schema/时间范围/每日一次/仅草稿与 Runbook | Calendar header Sheet→Store→PromotionCalendar.entries/todayQueue→Core decision→Deliver→NotificationRouter/AgentWindow | 入口/Sheet 配置/今日计数/Next/Last；到点只通知一次；点击到运营工作台；免打扰/预算/脱敏生效 | config/state 重启保留；同天不重复；次日重新；跨天/空队列状态正确 | 坏配置下载 disabled；锁屏/免打扰走摘要；无 store/越界安全跳过/拒绝；不写发布/改期/网络 |

### 11.2 定向 E2E 与回归矩阵（目标；实测在实施后回填）

| 新定向检查面 | 类型 | 核心断言 | 现有回归（需跑；按改动面名单） |
|---|---|---|---|
| `bookmark-health-report` | 新 E2E + Core | 本地假 HTTP 200/404/302→计划启用/到期/错过多周期一次补跑/重启状态→报告导出 JSON/hash/verify/覆盖 confirm/失败保留旧文件→无书签修改/无额外网络 | 书签 CRUD/dedupe/health/redirects（`bookmark-redirects` 等）、同步字段不写 |
| `agent-draft-center` | 新 E2E + Core | 隔离实例 seed 活跃+非活跃+旧格式+富草稿/队列→GET 白名单/无 base64/计数→Sheet 快照/AX→丢弃确认/活跃拒绝/成功/重启后列表清空/其他消息保留 | `agent-draft-persistence`、`agent-chat-outline`、会话导出/搜索/归档 |
| `dpp-adapter-update-prefs` | 新 E2E + Core | 本地签名 fixture 包→trust/pin/ignore 存储/重新检查 digest 变化/清除→Monitor 忽略不通知/手动预览安装仍受签名/pin 门禁→Trust Sheet 快照/AX→untrusted-key 确认流→prefs 重启保留 | `dpp-adapter-signing`、`dpp-adapter-update-preview`、`v0948-deep`、`dpp-adapter-history*` |
| `workflow-schedule-recurrence` | 新 E2E + Core | 建 workflow+输入+周计划+trigger→Sheet 回显/改月/一次性未来/过去拒绝→任务 id/trigger/结果保留/重启→桥结构化/legacy 兼容→needs-review 仍阻断→无工具名变更 | `workflow-schedule-inputs`、`v0948-features`、workflow/trigger/schedule 相关 |
| `video-color-look-batch` | 新 E2E + Core | 建多轨 project/Look→批量 2/3 视频+文字/音频→计数/项目非目标不变→一步 undo/redo→unchanged 不增 undo→未知 clip/no-targets 零写→UI 快照/AX/桥 | `video-color-look`、`video-color-look-pack`、`v0948-deep`、`video-lut-health`、`video-mixpack` |
| `image-watermark-preset-pack` | 新 E2E + Core | 文本+图片预设导出→他目录/重启导入→preview 冲突 rename/skip/replace confirm→资产受管路径/无绝对路径泄→篡改/缺图/路径逃逸/超限拒绝→apply+undo→旧预设无损 | `image-batch-watermark`、`v0948-features/deep`、`image-export-watermark`、`image-preset-pack`、`image-batch-retry` |
| `xlsx-sheet-visibility` | 新 E2E + Core | 3+表 fixture 含 hidden/veryHidden→parse/Viewer tabs 只显示 visible/active 首可见→hide/show→最后可见保护→dup 隐藏表 visible/rename/move 保 state/delete hidden 与 delete visible 边界→Writer 保存后 state 保留→备份回滚/桥字段/错误码 | `xlsx-sheet-management`、全部 spreadsheet/XLSX E2E（freeze/hidden columns/merges/conditional/formula/CSV/writeback/pane） |
| `promotion-calendar-reminders` | 新 E2E + Core | 隔离数据 seed 今日/逾期草稿+未完成/已完成 Runbook+未来→配置时间/runNow/到点判断→每日一次/次日/空队列→通知历史 source=promotion/脱敏/免打扰 held→点击路由运营工作台→配置损坏/越界→UI 快照/AX/桥 | `promotion-calendar-ics`、`promotion-calendar-conflicts`、`v0948-features`、notification history/actions 相关 |

**统计目标**：新增 8 个定向检查面（每面 ≥12 断言，合计 ≥110 条 E2E 断言）；Core harness 新增约 75–100 断言（不含现有）；回归至少上述 30 个相关面，全部按改动面在实施期逐项跑（不全量重跑无关套件；发版闸门规则不变）；若某面环境跳过（如通知受限）要写原因且不充通过；规划稿实施后回填实际数字/跳过项。

### 11.3 第 0 天 Go/No-Go（编码前最小验证，失败整项顺延/缩范围并记录）

| 条目 | 0-day 最小验证 | Go 判据 / 失败处理 |
|---|---|---|
| B-22 | 临时目录写最小 Schedule/Report JSON，启动本地 HTTP fixture（200/302/404）调 Checker；核对 `BookmarkLinkChecker` 完成观察方式与 `DiskStore`/AppPrefs 存储键；尝试导出到已存在文件走 `.bak`+回读 | 观察完成/E2E 可驱动、报告哈希可验证、覆盖确认/失败零写；若 checker 完成回调无法稳定观察 → 改 `start` 返回/新增 `onComplete` 小钩子不改 probe；若 macOS 沙盒/权限限制报告路径 → 只允许用户选目录且桥写临时受限记录并说明 |
| A-20 | 在隔离 dataDir 写 2 个 Conversation（含 draft/queue/旧 queuedMessages），跑 Core 摘要/clear；核实 `DiskStore.saveWithBackup` 实际行为/回读时机与 `AgentScheduler.liveSessions()` 判定 | 旧/新格式可读、active 拒绝、非活跃清除持久化、响应不含 base64；若 `DiskStore` 防抖无法立即回读 → 改用同步原子写/读回或等待+断言文件，必要时缩为只 UI/Service 不改存储实现 |
| F-20 | 读 `DPPAdapterSigningCore` 指纹格式/测试 fixture；本地签名包 untrusted/trusted/pin 流程；`DPPAdapterUpdateChecker.Result` 增 `remoteDigest` 编译与 monitor payload；TrustStore keys/pins 访问路径 | 指纹格式一致、digest 可计算、untrusted/unsigned/pin 拒绝不变、prefs 可持久化；若无法拿到 remote digest 稳定值 → 用规范化 DPPAdapter JSON digest（`DPPAdapterUpdateCore.digest`）并在 Core/E2E 一致；保存键不做迁移 |
| W-21 | 用现有 `AgentScheduler` 建 weekly/monthly/once 任务（或读 task JSON）核对 `ScheduleDue`/`recurrenceText` 与 `WorkflowScheduleSheet` 回填；核 `ScheduledTask` struct 是否 internal/需复制 | 五模式保存/重启/调度一致、不降级、trigger/ID 保留；若 `ScheduledTask` 不可在 Core 直接引用 → Core 用独立 `RecurrenceSpec` + Store 映射（已计划），若 `TaskCalendar` 预测函数 API 不稳 → Next 仅用本地 Calendar helper 且保存后由 scheduler 文本验证 |
| V-21 | 在现有 `video-color-look-e2e.py` fixture 构造多选 project，调用新 Core 应用/undo；核 `commit` 与 Undo 栈/多选清理；确认桥如何定位项目 store | 一次 commit/undo 生效、非视频片段不变、changed=0 不增 undo；若桥无项目 fixture 入口 → 加 DEBUG `/diag/video-color-look/state` 只读/seed 不改生产路径；若多选 inspector 布局无法容纳按钮 → 放现有菜单项并保证 AX 可点 |
| I-20 | 用临时 1 张 png/文本预设编写 pack 目录/哈希/预览/apply；核对 `StorageRoot` 目录与受管资产位置；测试 symlink/路径逃逸/超限；核 `DiskStore.saveWithBackup` 对 presets key 是否可用 | pack 往返/资产受管/冲突/apply/undo；若 `StorageRoot` 不宜放受管资产 → 用 `StorageRoot/ImageWatermarkPresetAssets`（同根）并记录；若 DiskStore 备份不适用 → 服务先读旧 Data 写 `.bak` 再 save，保证失败恢复 |
| O-22 | 用现有 O-19 fixture 生成 3 表含 `state="hidden"`/`veryHidden`；验证 Core parse/hide/show/后续 add/dup/rename/move/delete 的 workbook XML；验证 `SpreadsheetViewerView` 切换 ordinal/Writer 保存不丢 state | visibleCount≥1/各 op 保持/Reader 回读/Writer state 保留；若 Viewer 现有 `sheets`/ordinal 结构迁移风险高 → 先抽 `SheetInventoryCore` 映射并在 Viewer 内部保留 `allSheetRefs`（不改 Writer 逻辑）；若 Writer 不保留 state → 修保存路径或保存前拒绝并记录 |
| P-21 | 用临时 PromotionStore fixture（今日/逾期草稿/Runbook）跑 Core decision/state；调 `ProactiveNotificationStore.deliver` 与 `NotificationHistoryStore`/`NotificationRouter.handleAction` 验证 source/deepLink 路由路径；核对 AgentWindowRoot `.promotion` 切换方式 | 每日一次/空/跨日/脱敏/免打扰/点击到运营工作台；若 generic `deliver` 不能带 category/deepLink → 增加重载默认保持旧行为或用专用 `deliverPromotionReminder` 复用 admit/hold；若 AgentWindowRoot 监听/路由不可行 → 通知点击至少打开 Agent 工作台并在 `NotificationCenter` 事件后切 `.promotion`（记录验证方式） |

**门禁**：每项 0-day 结果写入实施记录（提交/规划 §16 增补；本规划阶段不执行），失败不进入实现；不写只有按钮没有持久/接线/异常路径的半项。

---

## 12. 批次、依赖与提交顺序（用户说「开始」后）

> 创建 `feat/v0.9.49` 从规划提交后的 `main` HEAD；每批完成独立构建/测试/提交；不并发构建与测试；按改动面跑定向 E2E 与回归；长构建后台等通知。

| 批次 | 内容 | 顺序/依赖 | 交付物与提交建议 |
|---|---|---|---|
| 0 | 0-day Go/No-Go（8 项最小夹具/核对；先 F-20、O-22、I-20、P-21 高风险项） | 无；先读现有 API/fixture | 0-day 结果记入 `docs/AGENT-HISTORY.md`（及实施记录）；不提交半成品 |
| 1 | **F-20 旗舰**：Core+PrefsStore/Checker digest/Monitor→Bridge→Settings/Trust Sheet/AX；回归 `dpp-*`/通知 | 先做 Core/Store 验证安全不回归；再 UI；可与 0-day 其他项并行（不并发构建） | 独立提交：Core+harness；Store/Monitor/桥；UI/Sheet/测试；`dpp-adapter-update-prefs` E2E |
| 2 | **O-22**：Core Visibility/parse+op → Service/backup/回读 → Reader/Viewer tabs/菜单/异常全隐藏 → 桥/回归 spreadsheet | 修改 Office 核心先做，跑 O-19 全套回归 | 独立提交：Core+harness；Service；Viewer/Reader；桥+E2E |
| 3 | **W-21**：RecurrenceSpec Core → Scheduler update 保字段 → Sheet/菜单 → 桥 → E2E | 复用 W-20；改 workflows/AgentScheduler 单独提交 | 独立提交；回归 workflow/schedule/trigger；`workflow-schedule-recurrence` |
| 4 | **V-21**：ColorLookBatch Core → Store batch/undo → Inspector/Sheet UI → 桥/DEBUG → E2E | 依赖既有 VideoPro 模型；独立 | 独立提交；回归 video-color-look/pack；`video-color-look-batch` |
| 5 | **A-20**：DraftCenter Core → Service/ConversationStore 保存 → Sheet/History 入口/徽标 → 桥/E2E | 依赖 ConversationStore/liveSessions；独立 | 独立提交；回归 A-19/历史/导出；`agent-draft-center` |
| 6 | **B-22**：Schedule/Report Core → Monitor/Service/Checker 观察 → Sheet/Health UI → 桥/E2E | 独立；先 checker/E2E fixture | 独立提交；回归书签/健康/重定向；`bookmark-health-report` |
| 7 | **I-20**：Pack Core → Service/资产/Store apply+undo → Sheet/UI → 桥/E2E | 依赖 ImagePresetPack 模式；需先 0-day 资产目录 | 独立提交；回归 image-batch-watermark/preset-pack；`image-watermark-preset-pack` |
| 8 | **P-21**：Reminder Core → Store/Timer/Notification 扩展/Router/AgentWindow 事件 → Calendar Sheet/入口 → 桥/E2E | 依赖通知/工作台；最后做减少共享 `ProactiveNotificationStore` 冲突 | 独立提交；回归 promotion/notification；`promotion-calendar-reminders` |
| 9 | 收尾（不自动发版）：静态门/全 harness 一次；按需 `run-190`/`agent-eval`（若改到评估相关；本版预计不新增工具名但 W-21 改调度可评估触发面，实施时核对）；本地化/三语/What's New 仅记录待发版前；更新实施记录/AGENT-HISTORY/BRIDGE/必要规则；等用户「发」才走 release 闸门 | 全项完成后 | 文档/测试/提交；不推送/不 tag/不 release |

**并行注意**：`AutomationServer+V0949.swift` 按区域追加避免冲突；`Localizable.xcstrings` 逐项追加（不要排序）；`tests/targeted.json` 每项登记；`tests/main.swift` 共享 `testV0949Core` 分段提交；同一时间只跑一个构建/测试（遵守构建不并发约定）；长构建/测试按后台等待通知执行。

---

## 13. 风险登记、候补池与 DoD

### 13.1 风险总表（跨条目）

| 风险 | 影响面 | 概率/影响 | 缓解/回退 |
|---|---|---|---|
| F-20 信任/钉住/忽略 UI 改变安全语义或误信任 | 供应链安全 | 低/高 | 不改 verifiedPayload/enforcePin/installPreparedUpdate；所有写需显式动作+确认；核心断言 untrusted/unsigned/pin 仍拒绝；忽略只抑通知；0-day 核对 fingerprint/digest |
| 安全类改变让用户以为“忽略/取消固定=自动更新” | 误操作 | 中/中 | 文案准确说明最低版本/忽略不等于安装；UI 保留手动 Review/Install 与风险确认；测试覆盖错误码 |
| B-22 定时检查意外联网/隐私报告 | 浏览器隐私 | 中/中 | 默认关闭、仅运行期、limit/单次补跑、报告仅异常摘要、确认覆盖/`.bak`、无同步、本地路径校验 |
| A-20 活跃草稿被清/大附件导致内存或响应泄露 | 会话数据/隐私 | 中/高 | liveSessions 拒绝、非活跃+`.bak`+读回；只输出计数/截断文本；不读 base64/附件正文；限制条数 |
| W-21 更新周期导致 trigger/输入/结果丢失或调度不一致 | 自动化 | 中/高 | 新增字段级 update 方法保 id/trigger；不传 trigger 保留；Next 复用现有 ScheduleDue；harness/E2E 回读/重启；旧 scheduleWorkflow 兼容 |
| V-21 批量改错非视频/陈旧多选部分写入 | 工程数据 | 中/中 | Core 明确 eligible、缺失 target 整批拒绝、单 commit；断言非目标未变；回归既有单片段/LUT |
| I-20 恶意包路径逃逸/大图片/资产覆盖/回滚失败 | 文件安全 | 中/高 | 目录白名单/拒绝 symlink/路径校验/内容寻址；大小/数量上限；临时写+回读+哈希；apply 前 plan/store 指纹/confirm；失败恢复旧 presets 并清新资产；E2E 恶意包 |
| O-22 隐藏表丢失/可见表全无导致文件打不开 | 办公文件 | 中/高 | parse 严格与 `last-visible-sheet` 全路径；duplicate 新表 visible；Writer/state 0-day 验证；备份/回读/回滚；全隐藏输入只读恢复 |
| P-21 重复提醒/骚扰/泄露标题或点击到错处 | 通知体验/隐私 | 中/中 | 默认关、每日状态持久、空不弹、走既有免打扰/预算/脱敏；固定标题+计数/截断；新 router 分支只导航；不发布/不改期/不联网 |
| 共享大文件（AutomationServer/Settings/Viewer/通知）回归或重编慢 | 开发效率/稳定性 | 中/低 | 新逻辑独立文件+按条目追加；不并发构建测试；回归面清单；大文件构建后台等待 |
| 测试环境跳过来自锁屏/通知权限/无前台 | 验证偏差 | 中/中 | E2E 尽量桥/DEBUG/离屏快照；通知在 `--automation` 不依赖系统弹窗；环境跳过记 exit 3 并单列；重要行为用 Core+本地 history/state 断言；条件好时复测 |

### 13.2 候补池（本版未取，后续迭代逐步完善）

- **B-22 后续**：书签健康报告 Markdown 人类版/历史对比、书签导入导出统一格式、健康检查站点限速/自定义并发。
- **A-20 后续**：多窗口草稿实时同步、跨设备草稿（需同步白名单设计）、草稿/附件批量导出、草稿中心逐条队列编辑。
- **F-20 后续**：适配器更新渠道/批量更新、适配器兼容性报告、DPP spec/SDK 文档站点更新（Website/DPP 轨道）；保持不做自动安装。
- **W-21 后续**：时区编辑器/错峰批量、工作流/任务模板迁移包统一、W-19 可选 replace；一次性任务历史归档。
- **V-21 后续**：Look 缩略图预览、全局 Look 库、混合/混音式批处理、多选保存 Look。
- **I-20 后续**：水印预设与通用图像预设包合并、批量水印逐图参数、任务链/预设同步（不新增同步域前仅本地包）。
- **O-22 后续**：XLSX 跨表公式引用安全重写（仍先做保守 parser/拒绝边界）、图表/绘图复制、工作表保护/隐藏行列、O-07 独立评估。
- **P-21 后续**：运营日历 ICS 导入对照/多日历选择、多档提醒时间、运营提醒通知动作自定义、真实平台 L2/L3/L4（需用户明确授权与测试账号，不因未取丢弃）。
- **其他旧候补**：B/C/F/W/V/I/O/P 旧候补、V-05/V-06/F-05/F-06/W-07/I-06/O-07 独立 spike、O-05 文档维护、P-05 持续维护、Website 改期、Rust extractor 新格式等按 `ROADMAP-BACKLOG.md` 原门槛保留；分析报告合理候选逐步完善不丢弃。

### 13.3 Definition of Done（每项通用）

- [ ] 0-day Go/No-Go 通过并记录；失败按规则顺延/缩范围，不静默交付。
- [ ] Foundation-only Core 进 `tests/run.sh` SOURCES + `tests/main.swift` 断言通过；Core 无 SwiftUI/AppKit（纯逻辑/模型；IO 在 Service/Store）。
- [ ] 五维证据：声明/配置 → 执行接线 → 用户可见结果 → 持久化/重开 → 异常恢复逐层有断言/实测。
- [ ] 新定向 E2E 通过（`tests/targeted.json` 登记 + `check-targeted.py`）；相关回归通过；环境跳过单列（exit 3 不算通过）；失败复测/定位，不先归环境。
- [ ] 新/改 Sheet 全部 `DesireSheetScaffold`；`check-sheet-scaffold.py` 0 基线；三语 Localizable 覆盖/格式/符号冲突检查通过；AX 标识/help/快照。
- [ ] 新桥端点/字段 `ep(...)`、`docs/BRIDGE.md`、`check-routes.py` 一致；不新增工具名；不破坏旧端点/旧参数。
- [ ] 新持久字段 Optional/独立键 + 手写 decodeIfPresent/损坏回落；旧文件/旧任务/旧会话/旧工程/旧 xlsx 可读；损坏/超限/越界/路径攻击明确失败关闭且零写/不覆盖旧有效数据；适用时 `.bak`/回读/`unzip -t`/回滚。
- [ ] Debug clean build 0 error（本地尽量 0 warning；按 2026-12-15 规则警告非阻塞但发版前清零）；不并发构建测试；构建/测试后检查无残留进程/8799/假端点、不触碰 `/Applications/Desire.app`、不污染真实偏好/用户数据（清理按脚本记录）。
- [ ] `CHANGELOG` Unreleased 用 `scripts/changelog.py add` 逐项记录；`AGENT-HISTORY` 实施与偏差；规划稿实施记录回填提交/定向数字；必要时 AGENTS/ARCHITECTURE-DECISIONS 沉淀通用规则；发版前 What's New ≥3 条三语与本地化/站点同步；未说「发」不推送/不合/main/不 tag/不发版。
- [ ] 全部完成后统一 `bash tests/run.sh`、静态门（route/targeted/conventions/localization/changelog/whatsnew）、按需 `run-190`/`agent-eval` 一次并记录；发版走 `docs/VERSION-PLANNING.md` §4/§5、稳定自签 `env.sh`（`DESIRE_SIGNING_ENV` 不设 Apple env）、release 分支隔离、本地双架构构建/签名/上传回验/闸门回执。

---

## 14. 规划检查记录（2026-12-22）

- 已按 `docs/VERSION-PLANNING.md` §3 检查：状态头（规划中/基线 `a781c8ab`/参考分析/版本号规则/主题地图/核实先于规划/不做）、八主题各 1 项（B-22/A-20/F-20/W-21/V-21/I-20/O-22/P-21）、可选轨道 ⑪ F-20（兼盘点）、⑫ 无改版、⑬ 无 Rust、贯穿 ⑨⑩、每项用户场景/现状依据（file:line）/设计契约/状态机真值表错误码/UI 线框/性能安全预算/实现拆解与验收矩阵/风险回退/依赖顺序、统一验证矩阵/五维证据/0-day Go-No-Go/批次/风险/候补池/DoD 齐全。
- 2026-12-22 复核基线：`main` `a781c8ab` 干净（`git status` clean，`main` 与 origin/main 同步），v0.9.48 已发版（tag `v0.9.48` → `42cc1276` / 构建 689 / 闸门回执 `31aa9d4a`）；v0.9.49 未见既有实现/旧规划稿占用；新候选 ID B-22/A-20/F-20/W-21/V-21/I-20/O-22/P-21 经 `rg` 全仓确认未占用（旧 `B-19/B-20` 等未用亦不借用；本版显式新增）。
- 核实先于规划剔除的已存在能力：B-18 redirect apply/undo、书签手动检查/清理（B-22 只做计划+报告）；A-19 draft/queue 持久化与会话内队列编辑（A-20 只做跨会话草稿中心，不重做恢复）；F-19 更新预检/差异/风险/签名/pin 校验与 TrustStore 桥（F-20 只做 ignore 偏好与 trust/pin 管理 UI，不改校验）；W-20 工作流非敏感输入/签名/needs-review 与 Recurrence 模型五模式（W-21 只修 Sheet 降级与无损更新）；V-19/V-20 Look 与迁移包、多选基础（V-21 只做批量应用/undo）；I-19 水印预设/作业、I-11 通用预设包（I-20 只做水印预设 pack 含图片资产管理）；O-19 工作表结构管理/Reader/Writer（O-22 只做工作表隐藏/取消隐藏与 visibility 保持，不做公式重写/隐藏行列）；P-20 ICS 导出/冲突与通知基础设施（P-21 只做日历提醒，不重做 ICS/发布）。
- 本稿只新增/更新规划与索引文档，未改产品代码/测试/CHANGELOG/website/配置，未建分支、未构建、未跑测试、未推送、未发版；后续实施前按 §11.3 做 0-day 并记录。


## 15. 实施记录（2026-12-22，未发版）

- `feat/v0.9.49` 从 `efbdb482` 创建，实施提交 `6223773d`；八项一次实施完成（实现范围与 §1–§8 契约一致）：B-22/B-22 计划与报告、A-20 草稿中心、F-20 更新忽略+信任/钉住管理、W-21 五模式周期编辑与原地更新、V-21 Look 批量/一步 undo、I-20 水印预设目录包、O-22 XLSX visibility、P-21 运营提醒。
- 新增 Core 文件均进 `tests/run.sh` SOURCES 与 `testV0949Core`；桥端点集中在 `AutomationServer+V0949.swift`（`v0949EndpointCatalog` 并入 `GET /`，`tests/check-routes.py` 扫描扩展）；本地化新增 150 个三语键（10887 → 11037）；定向登记新增 8 面（398 → 406）。
- 验收实测：harness **10583/0**；`v0949-e2e.py`：B-22 **14/14**、A-20 **11/11**、F-20 **7/7**、W-21 **11/11**、V-21 **12/12**、I-20 **13/13**、O-22 **12/12**、P-21 **12/12**（合计 92/92）；回归 `v0948-features` 27/27、`video-color-look` 23/23、`dpp-adapter-signing` 9/9、`spreadsheet-writeback` 27/27、`spreadsheet-format` 9/9、`sheet-design` 23/23；`v0948-deep` **87/87**（首次运行因本机锁屏 82/87，解锁后复跑全过）；Debug 构建 0 error / 0 warning；静态门 conventions/sheet-scaffold/targeted/localization/format/routes 通过。
- 偏差/后续：新 UI Sheet 已接 `DesireSheetScaffold` 并通过编译/静态巡检，但未逐项的 AX 点击/离屏快照 E2E；`run-190`/`agent-eval`/What's New 0.9.49/发版闸门与上传等待用户说「发」；不改同步域/工具名/Rust。



## 16. 发版记录（2026-12-22）

- 用户说「发」。`feat/v0.9.49` 快进合入 `main`（规划 `efbdb482` + 实施 `6223773d` + 文档 `dff3882d`/`43f59839` + What's New `b8a91ac8`）；`scripts/release-gates.sh 0.9.49` 回执提交 **`cf586bcf`**（`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；`190/agentEval/perf/harness` 按闸门口径 skipped，harness 由 release.sh 复跑）。
- `scripts/release.sh 0.9.49` 从 main 创建并推送 `release/v0.9.49`，冻结提交 **`58f696a934320a945778f65cd08f3e80122ed42c`**（版本 0.9.49 / 构建 **690**；CHANGELOG 冻结、pbxproj 版本号、website zh/en、llms.txt、sitemap 同步）；脚本内 harness **10583/0**、本地化 **11045** 键、What's New **55** 条最新 0.9.49、Rust fmt/clippy/test 全过。
- 本地双架构构建/签名/打包/上传/回验（稳定自签 `~/.config/desire-signing/env.sh` = **Desire Local Signing**，`DESIRE_SIGNING_ENV` 未设）：arm64 Release 0 警告，x86_64 Release 0 警告；arm64 主程序/sidecar/CLI 架构校验通过；x86_64 无 Rosetta 环境跳过 sidecar/CLI 执行握手（架构与签名校验通过）；`ditto` 打包后 SHA-256 三方一致、解包版本/架构校验通过。
- 资产（GitHub Release v0.9.49）：`Desire-v0.9.49-macos-arm64.zip` **83,854,673 B** SHA-256 `921b8101369eec48e6ac8c3a7b9b5943c94a151c9cc94e971f559e7c3bf07502`；`Desire-v0.9.49-macos-x86_64.zip` **88,160,652 B** SHA-256 `76693f715f85c1360a3afe91bdcde4f19ad37d3f06b3e67a44b2a341fe22b1e4`；`SHASUMS256.txt` **195 B** SHA-256 `ee0b1caa6816e7796c6caec9d2b1c211f5b0b3c07c643bb05af3def8786aa932`；`rollout.json` **35 B** SHA-256 `9716134d2a3c40e1ebc3ccbd3ea46a79f11b164b14c47d1d2f7bb40dd3ce6b1c`。tag `v0.9.49` → `58f696a934320a945778f65cd08f3e80122ed42c`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.49 。
- 验证汇总：harness 10583/0；新定向 92/92；回归 `v0948-features` 27/27、`video-color-look` 23/23、`dpp-adapter-signing` 9/9、`spreadsheet-writeback` 27/27、`spreadsheet-format` 9/9、`sheet-design` 23/23、`v0948-deep` 87/87（首次锁屏 82/87 解锁后全过）；本地化 11045 键三语齐全、格式 1386 键 0 问题；What's New 55 条最新 0.9.49；Debug 构建 0 error / 0 warning；静态门 conventions/sheet-scaffold/targeted/routes/CHANGELOG 通过。
- 清理与边界：`defaults delete me.siwi.Desire.automation`；确认无残留测试进程/8799 监听（`defaults read me.siwi.Desire aiActiveProfileID` 原域无该键，未触碰）；未触碰 `/Applications/Desire.app`；未新增同步域/工具名/Rust 能力。遗留：新 Sheet 未逐项 AX/快照 E2E；`run-190`/`agent-eval`/perf 未跑（闸门口径 skipped）；后续迭代路线见 §13.2。
