# v0.9.40 规划稿（2026-12-19）—— 查得明 · 理得净 · 搬得稳

> **状态**：**已发版**（2026-12-19，用户确认「发」）。基线：`main` / `e1df77a1`（v0.9.39 已发版，tag `v0.9.39` → `8313cfb7` / 构建 **680**；闸门回执 `9844736a`，harness **8747/0**，本地化 **9331** 键，What's New **45** 条最新 0.9.39）。本轮实现与验证见 §14/§14.5：八主题八项 + 用户反馈修复（新窗口分类、休眠唤醒静默重载、标签关闭 hover、设置页懒加载、划词就地卡按钮换行、Web App 原生标题栏），harness **8901/0**、本地化 **9545** 键、What's New **46** 条最新 **0.9.40**、Debug 0 警告；已按 Apple Development 签名（Team `F8JZTX6J52`，`~/.config/desire-signing/apple-env.sh`）发布：tag `v0.9.40` → `310bcc46` / 构建 **681**，闸门回执 `016121a2`，`release/v0.9.40` 已合回 main；双架构 Release 各 0 警告，详见 §15。
> **主题**：八个产品主题全部覆盖，每主题一项：**⑧ 运营 P-12（P0 旗舰，运营日历冲突预检与批量改期）+ ① 浏览器 B-11（下载库批量重链与失效记录清理）+ ② Agent A-11（MCP 工具清单快照与变更审查）+ ③ 融合 F-11（DPP 适配包历史差异与回滚预检）+ ④ 自动化 W-12（定时任务运行历史导出与保留清理）+ ⑤ VideoPro V-12（LUT 体检与缺失 LUT 重链）+ ⑥ ImagePro I-11（图像预设库统一迁移包）+ ⑦ 办公 O-13（办公备份历史清理与历史版本导出）**。
> **参考文档定位**：`docs/ROADMAP-BACKLOG.md`、`docs/ANALYSIS-*-2026-12-16.md`、`docs/OPERATIONS-*.md`、`docs/OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md` 仅作**取项与方向辅助参考**，不是事实结论或固定范围。所有现状按 2026-12-19 当前 `main`（v0.9.39 已发版）源码重新 grep/读实现复核（见 §13）；分析报告原文不改写，后续只在报告末追加结论链接。未取合理候选继续保留在 `ROADMAP-BACKLOG.md`，后续迭代逐步完善。
> **范围守卫**：不新增同步域（全部为本机文件/本机偏好/本机历史，不碰同步模型与后端白名单）；不新增 Agent 工具名（`toolDefs` 保持 351，不改 `agent-eval` 用例数）；不新增 Rust 提取器（⑬ desire-tools 本版无，保留 `scripts/check-rust.sh`）；不重写 Agent 回合、WebKit、Office/VideoPro/ImagePro 底层补丁/合成/渲染/导出引擎；不修改源文件/源素材/源 LUT/源预设之外的任何用户文件（重链/导出只写历史引用或新产物，清理由显式 confirm 保护）；不自动发布/回复/登录真实账号；不触碰 `/Applications/Desire.app`、不重开 App Sandbox、不要求前台/系统授权/守屏；不伪造“已验证”或“平台已核验”。
> **可选轨道（2026-12-19）**：⑪ DPP：F-11 只做适配包历史差异与回滚风险预检，不新增 DPP 协议/适配包 schema、不执行适配包、不改变更新/签名/安装链路；⑫ Website：仅随发版同步版本号/下载链接/llms/sitemap，不做新页面；⑬ desire-tools：本版**无新增 Rust 提取器**，保留 `scripts/check-rust.sh`。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-12** 运营日历冲突预检与批量改期 | 新编号，承接 `PromotionCalendar`/`PromotionRunbook`/P-06/P-11，**P0 旗舰** | M–L | `PromotionCalendarConflictsCore/Service` + 8 类冲突/到期体检 + 批量改期只读建议/确认应用 + 日历 Sheet/桥 |
| ① 浏览器基础 | **B-11** 下载库批量重链与失效记录清理 | 新编号，承接 B-09/B-10/下载历史 | M | `DownloadLibraryCore/Service` + 选目录扫描/候选消歧/全量校验后一次更新 + 清理缺失历史行（不删文件）+ Sheet/桥 |
| ② Agent 基础 | **A-11** MCP 工具清单快照与变更审查 | 新编号，承接 MCP 客户端/风险分级/工具刷新 | M–L | `MCPToolInventoryCore/Store` + 每服务器工具基线/最新摘要（仅名称/风险/哈希）+ added/removed/schema/description/risk 变更 + Sheet/桥 |
| ③ 浏览器 + Agent 融合 | **F-11** DPP 适配包历史差异与回滚预检 | 新编号，承接 F-10 历史快照/回滚 | M | `DPPAdapterHistoryDiffCore/Service` + 当前↔历史/历史↔历史结构化差异与风险标记 + 只读 Sheet/桥 |
| ④ 自动化 | **W-12** 定时任务运行历史导出与保留清理 | 新编号，承接 W-03/W-11/`AgentScheduler.runs` | M | `TaskRunArchiveCore/Service` + JSON 导出（默认元数据、内容可选脱敏截断）+ 终端历史清理预览/确认 + Sheet/桥 |
| ⑤ VideoPro | **V-12** LUT 体检与缺失 LUT 重链 | 新编号，承接 ColorGrading/LUT 管理/V-10 | M–L | `VideoLUTHealthCore/Service` + 工程 LUT 健康状态/缺失/损坏体检 + 选目录候选匹配/批量重链/清除失效引用（一步 undo）+ Sheet/桥 |
| ⑥ ImagePro | **I-11** 图像预设库统一迁移包 | 新编号，承接四类预设 Store（调整/导出/文字/画笔） | M–L | `ImagePresetPackCore/Service` + `desire-image-presets/1` 统一 JSON 包 + 校验/冲突策略 rename/skip/replace + 预览/应用 + Sheet/桥 |
| ⑦ 办公能力 | **O-13** 办公备份历史清理与历史版本导出 | 新编号，承接 O-12 多代历史/恢复 | M | `OfficeBackupHistoryCore/Service` 扩展 + 单条删除/清无效/历史版本另存新文件 + Sheet/桥 |

### 0.2 范围守卫与裁剪顺序

- **必做**：上述八项各自可独立提交、独立验证；每项至少一个 Foundation-only Core 进 harness + 一个定向 E2E area + 回归；新桥端点用 `ep(...)` 登记并进 `docs/BRIDGE.md`；新 UI 三语 + AX + 离屏快照；不新增 Agent 工具名。
- **容量不足裁剪顺序（固定，不半交）**：I-11 → A-11 → V-12 → B-11 → F-11 → W-12 → O-13 → P-12。P-12 是 P0 旗舰，除非第 0 天核验失败否则不裁；任一条目裁剪时整项顺延并在 §14 记录，不留下半截桥/半截 UI。
- **不做**：不新增同步域/后端模型/DPP 协议/适配包字段/Rust 提取器；不做日历外部日历同步/自动发布；不做下载文件删除/自动下载/跨盘内容搜索；不做 MCP 工具自动启用/禁用/改审批；不做 DPP 适配包自动安装或回滚；不做任务链调度/预算策略修改；不做视频 LUT 全局替换/渲染静默降级改造；不做图像预设云同步/渲染引擎改造；不做 Office 备份格式/轮换上限改造（仍 3 份）或恢复链路改造。
- **测试全自动红线**：所有新 E2E 在封闭实例后台运行；不弹系统授权、不要求前台/守屏；环境不足走退出码 3 跳过（不算通过）；不触安装版、不写用户真实存储、假端点/临时目录按脚本 id 清理；不并发构建与测试。

### 0.3 默认决策（用户说「按默认开始」即按此实施）

- **D1（P-12 日历冲突与改期）**：`PromotionCalendarConflictsCore`（Foundation-only）提供只读冲突报告（8 类：`same-platform-day`、`same-campaign-day`、`daily-density`、`campaign-start-collision`、`runbook-publish-unscheduled`、`overdue-draft`、`overdue-runbook`、`unscheduled-draft`；严重级 `warning`/`info`；`dailyDraftLimit=5`、`maxIssues=200`；按本地日历 `startOfDay` 归日，排序确定、ID 稳定）。批量改期预览只处理 `.draft` 且不写状态：对选定草稿按原排期（空排期最后）顺序，从 `max(原日期, 今天)` 起逐日尝试最多 `maxShiftDays`（1–30 默认 14），选择首个不再触发 `same-platform-day`/`same-campaign-day`/`daily-density` 的日期；无解标 `no-slot`。应用只接受显式 `proposals[{postID, plannedFor}]` + `confirm:true`，全量校验（草稿/日期不早于今天/无重复/应用后所选草稿无上述三类冲突）后一次持久化，仅改 `plannedFor`/`updatedAt`，不改状态、不发布、不新增同步字段；失败零修改。
- **D2（B-11 下载库批量重链/清理）**：只针对已完成且当前文件缺失的非无痕下载行（最多 500 个目标）；用户选一个文件夹递归扫描（≤4 层、≤3000 个普通文件、跳过隐藏/符号链接/目录），按小写文件名匹配候选；单候选或按已有字节基线筛到唯一候选后，复用 B-10 规则校验（普通文件/可读/非符号链接/非 `path-in-use`；有 SHA 基线时流式 SHA-256 重算），全部通过才 `matched`；多候选 `ambiguous`（最多展示 8 个，由用户显式选一个）；0 候选 `missing`；校验失败 `invalid`（携带 B-10 code）。应用 `mappings[{id,newPath}]` 全量重新校验，唯一 id/path；全过后在内存一次更新 `fileURL`/`filename`、清 `missingFiles`、一次 `saveHistory()`，失败零修改；不写/不删任何下载文件。清理缺失记录只删“已完成、非无痕、文件缺失”的下载历史行（可传 `ids` 子集），需 `confirm:true`，不删文件；进行中/暂停/排队/文件仍在行绝不删除。
- **D3（A-11 MCP 工具清单）**：`MCPToolInventoryCore`（Foundation-only）保存每服务器工具快照，仅存 `name`、规范化 `inputSchemaJSON` 的 SHA-256、`description` 的 SHA-256、`readOnlyHint`/`destructiveHint` 与**注解派生风险**（`MCPToolRisk.classify(requireApproval:false)`，`readonly < sideEffect < dangerous`）；不存完整 description/schema/密钥/token/env。首次成功连接/刷新建立基线（无变更）；之后每次成功工具表更新只更新 latest，与 baseline 计算变更 `added/removed/schema-changed/description-changed/risk-changed`（`risk-changed` 标注 `increased/decreased/changed` 与 from/to），绝不自动推进基线、不自动启停工具、不改审批/服务器配置。`accept` 需 `confirm:true` 才把 latest 设为新 baseline；服务器删除清其记录；第一份快照保留全部工具（含被禁用工具）但 diff 不把用户禁用开关当服务器变更；每快照最多 256 个工具并按名称排序，超出记 `truncated=true`；摘要持久化在 `DiskStore` 键 `mcp.toolInventory`（损坏回退空 + `loadWarning`，下次成功快照重建基线）。
- **D4（F-11 DPP 历史差异）**：`DPPAdapterHistoryDiffCore` 比较两份已解码 `DPPAdapter`（目标历史快照 vs 默认当前适配器，或 `base` 指定的另一历史快照）：输出 metadata 字段变化（`version/opsVersion/format/notes/packageHash` 等；忽略 `installedAt/verifiedAt` 等时间戳，`sourceURL` 只记 changed 不输出 query）、`hosts` 与 `pathPrefixes` added/removed、`protocolBody` 各集合（views/pages/sections/signals/events/auth/context/ignore/actions）added/removed/changed、`download` 是否变化；风险标记：`hosts-expanded`、`path-prefix-removed`、`new-actions`、`actions-changed`、`ignore-removed`、`download-rules-changed`、`ops-version-changed`（warning/info 分组）。每集合最多列 50 条、总 200 条，超出 `truncated=true`。只读，无网络、不执行协议/适配包、不改适配器/历史/启用状态；回滚仍走 F-10 既有 confirm/pin 流程；无效快照 `invalid-backup`，目标/基线不存在分别 `history-not-found`/`adapter-not-found`。
- **D5（W-12 运行历史导出/清理）**：`TaskRunArchiveCore`（Foundation-only）导出 JSON schema `desire-task-runs/1`，含 `exportedAt/includeContent/filters/count/runs`；过滤 `name/status/from/to`；`runs` 字段白名单：`id/taskName/firedAt/finishedAt/status/success/attempts/catchUp/scheduledFor/promptTokens/completionTokens/model/origin/traceID/error`（error 最大 500 字符并脱敏）；`prompt/context/output` 仅在 `includeContent:true` 时输出，且过 `JobLogRedactor` 脱敏并以 4,000 字符截断（附 `contentTruncated` 标记）；默认不输出任何提示/输出/上下文；无匹配运行返回 `no-runs`。清理策略 `name/olderThanDays/status/keepLatestPerTask(1–10 默认 1)` 至少一个过滤（否则 `empty-policy`）；仅清理 `finishedAt != nil` 且 `status ∈ {delivered, success, failed, missed}` 的记录，`finishedAt==nil`/`queued`/未知状态永不删；每任务保护最新 `keepLatestPerTask` 条候选；预览只读返回可删/保护/保留计数；应用需 `confirm:true`，按当前 runs 重算后一次移除并 `saveRuns()`，只动 `agent-task-runs`，不改任务定义/启用/预算/链/审计配置；导出默认拒绝已存在输出（`overwrite:true` 才覆盖），原子写新文件。
- **D6（V-12 LUT 体检/重链）**：`VideoLUTHealthCore/Service` 汇总工程所有片段的非空 `colorGrade.lutPath`（唯一引用，记录引用片段 id/数量），按状态分类 `ok`（可读普通文件且 `ColorGrading.loadLUT` 解析成功，附 dimension/title）、`missing`（不存在）、`unreadable`（符号链接/目录/不可读）、`invalid`（存在但不是有效 `.cube`）。健康检查/预览只读；选文件夹递归扫描（≤4 层、≤3000 文件、仅 `.cube`、跳过隐藏/符号链接/目录），用完整文件名或去掉 `ColorGrading.importLUT` 的 8 位十六进制内容前缀后的逻辑名匹配；候选必须可读且解析成功，多个 `ambiguous`（最多 8 个），无 `missing`，坏候选 `invalid`。重链 `mappings[{fromPath,newPath}]` 仅允许当前非 `ok` 的引用；全量校验源/映射唯一/候选有效后，用 `ColorGrading.importLUT` 复制进受管 `VideoProLUTs`（源文件不动）再读取校验，更新所有引用该旧路径的片段 `colorGrade.lutPath`（保留 `lutIntensity` 与其余调色字段）并通过 `VideoEditorStore` 一次 commit/undo/草稿保存；失败不提交（清理未使用的临时受管副本）。另提供明确确认的清除失效引用：只对选定的非 `ok` 路径把 `lutPath` 置空、`lutIntensity=1`（保留其余调色），一步 undo；不删除 LUT/媒体文件。正常播放/导出的 LUT 读取逻辑不改（仍按原行为渲染），只把问题显式呈现。
- **D7（I-11 图像预设迁移包）**：`ImagePresetPackCore`（Foundation-only）schema `desire-image-presets/1`，JSON 顶层 `{schema, exportedAt, appVersion?, presets:{adjust, export, text, brush}}`；只导出四类预设字段，不含图片/图层/路径/文本内容/密钥；文件 ≤1MB，单 section 上限 adjust/export/text 各 100、brush 50、总计 300，名称 trim 后 1–80 字符；违反结构/大小/schema 返回 `invalid-pack`/`unsupported-schema`/`file-too-large`/`too-many-items`。预览校验每个条目：adjust 用 `ImageAdjustParams.clamped` 且限制曲线/渐变/HSL 数组长度、未知 `filterRaw` 无效；export 校验 format/profile 枚举、bitDepth，数值 clamp；text 复用 `ImageTextPresetCore` 字段范围；brush 用 `ImageBrushPresetCore.normalizedName/isReservedName` + `ImageBrushSettings.clamped`；无效条目列 `invalid` 与原因不导入，重复名称后者 `duplicate-name`。冲突策略：`rename`（默认，追加 ` (Imported)`/` (Imported 2)`…，新 UUID）、`skip`（跳过同名）、`replace`（仅显式 `conflictPolicy:"replace"` 且 `confirm:true`，保留现有条目 ID 原地更新；不覆盖内置画笔）。匹配/替换只作用于四个预设 Store，不修改当前文档/图层/导出状态；应用前全量校验并计算上限（brush/每类 100），失败零变更；导出默认拒绝已存在文件（`overwrite:true` 才覆盖），原子写，预览/应用不一致通过 `packHash`/`expectedSHA256` 校验（`pack-changed`）。
- **D8（O-13 办公备份历史管理）**：`OfficeBackupHistoryCore/Service` 扩展，仅 `.docx/.pptx/.xlsx`，仍最多 3 份历史、固定 `.bak` 轮换/恢复语义不变：`delete` 需 `confirm:true`，删除 `<target>.history/` 内指定合法 `entryID` 对应条目目录（有效或无效均可删），不碰目标/`.bak`/其他条目；`clearInvalid` 需 `confirm:true`，仅删历史目录中经现有 `unzip -t` 判定为无效（文件缺失/损坏/非 OOXML）且 ID 合法的条目，保留有效条目，返回 `removedIDs/remaining/invalidRemaining`；`export` 将指定**有效**历史条目复制为新的输出文件，输出路径展开/标准化后不能是目录/符号链接，父目录必须存在，不能等于目标/`.bak`/位于历史目录内，扩展名必须与目标一致，默认已存在则 `output-exists`（`overwrite:true` 才可替换普通文件）；先写同目录临时文件、校验 zip、原子换入，失败清临时文件并返回 `write-failed`，绝不改目标/`.bak`/历史。新增错误码 `invalid-output`、`output-exists`、`write-failed`；原有 `invalid-input/unsupported-type/confirm-required/history-not-found/invalid-backup/restore-failed` 保持。
- **D9（五维证据与验证）**：每项独立 commit；纯逻辑 Core Foundation-only 进 `tests/run.sh` SOURCES；每项新增定向 E2E area 登记 `tests/targeted.json`；只跑定向 + 相关回归 + harness，不跑全量 190（未触页面/启动/Agent 回合语义）；测试全自动/后台/封闭，环境不足退出码 3 跳过不算通过；新增离屏夹具注册 `panelSnapshot` 且数据在 `init` 备好；不新增工具名/不改 `tool-names` 夹具。
- **D10（可发现性与文档）**：新桥端点全部在 `AutomationServer.swift` 用 `ep(...)` 登记并同步 `docs/BRIDGE.md`；P-12 更新 `docs/ARCHITECTURE-DECISIONS.md` 运营相关小节；A-11/F-11 更新 MCP/DPP 相关文档或 `ARCHITECTURE-DECISIONS.md`；B-11 更新下载/桥文档；W-12 更新任务运行历史文档；V-12 更新 `docs/MODULE-VIDEOPRO.md`；I-11 更新 `docs/MODULE-IMAGEPRO.md`；O-13 更新 `docs/OFFICE-SUPPORT.md`；全部新 UI 三语 en/zh-Hans/zh-Hant + AX 标识 + 快照 fixture。
- **D11（发布）**：v0.9.40 发版不在规划阶段执行；用户说「发」后才按既有本地轨道 `scripts/release-gates.sh 0.9.40` → `scripts/release.sh 0.9.40`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`，Apple Development Team `F8JZTX6J52`）；`release/v0.9.40` 分支隔离与文档回填按 `docs/VERSION-PLANNING.md`。

### 0.4 已核实剔除（2026-12-19，不再重复规划）

| 被误认为缺口/已经存在的能力 | 当前已存在及源码依据 | 本版只做什么 |
|---|---|---|
| 运营日历月视图/今日队列/单条改期/Runbook 生成 | `PromotionCalendar.swift:7-179`（entries/todayQueue/monthGrid/weekCount）；`PromotionCalendarSection.swift:68-265`（月网格/日详情/单条改期菜单）；`PromotionStore.swift:687-689`（单条 reschedule）；`PromotionRunbook.swift:8-150`；桥 `/promotion/campaign/generate`、`/promotion/post` | P-12 只补**冲突/到期体检报告、批量改期预览与确认应用**；不改日历展示、不改发布/状态机 |
| 下载单条重链/完整性核验/缺失缓存/行删除 | B-09 `DownloadVerificationService`/`DownloadRelinkCore`；B-10 `DownloadRelinkService.relink`、`DownloadStore.applyRelink`（`DownloadStore.swift:1173-1179`）、`DownloadPanel` 缺失行 `Locate File…`（`DownloadPanel.swift:1054-1120`）；`remove(id:)`/`clearFinished`（`:1050-1069`） | B-11 只补**选目录批量匹配/消歧/一次应用**与**只清缺失历史行**；不改单条重链判定、不写/删文件 |
| MCP 连接/工具刷新/风险注解/审批/参数守卫/日志 | `MCPStore.swift:56` cachedTools、`:286-288` list_changed、`:457-479` refreshTools、`:630-690` connect；`MCPToolRisk.swift:7-36`；`MCPServer.swift:8-52`；设置页工具列表/风险（`AgentSettingsSection.swift:2043-2300`）；桥 `/mcp*` | A-11 只补**持久化工具清单基线与变更审查**；不改连接/审批/守卫/工具启用逻辑、不改工具名 |
| DPP 适配包导入/更新监控/备份/恢复/签名 pin | `DPPAdapter.swift:8-72`；`DPPAdapterHistoryCore.swift:5-171`；`DPPAdapterHistoryStore.swift:151-220`；`DPPAdapterHistorySheet.swift:4-235`；F-10 桥 `AutomationServer.swift:1370-1371` | F-11 只补**历史↔当前/历史↔历史只读差异与风险标记**；不改回滚/导入/更新链路 |
| 定时任务运行记录/失败分类/重放/成本预算/条件/链 | `AgentScheduler.swift:728-823`（RunRecord/runs/recordRun/maxRuns=100）；`TaskRunHistoryCore.swift:5-62`；`AgentTasksView.swift:1454-1523`（运行 Sheet）；`JobLogRedactor.swift:8-21`；桥 `/agent/tasks/runs*` | W-12 只补**导出 JSON 与历史清理预览/确认**；不改调度/投递/重试/预算/链/审批 |
| VideoPro LUT 导入/应用/导出/LUT 烘焙/工程包 | `ColorGrading.swift:13-232`（loadLUT/importLUT/缓存）；`VideoEditorStore.swift:1006-1134`（export/apply/import/remove LUT）；`MultiTrackEditorView.swift:3189-3250,3387-3435`；`VideoProjectPackCore.swift:131-132,248-252` | V-12 只补**工程 LUT 健康体检、缺失/损坏候选重链、显式清除失效引用**；不改渲染/导出 LUT 读取语义、不动源素材 |
| ImagePro 四类预设的保存/应用/删除与既有单类导入导出 | `ImageProPresetStore.swift:16-50`；`ImageExportPresetStore.swift:19-38`；`ImageTextPreset.swift:5-20` + `ImageTextPresetStore.swift:6-40`；`ImageBrushPreset.swift:5-12` + `ImageBrushPresetStore.swift:7-35`；`ImageEditorCommands.swift:747-905,1780-1925`；既有 `image-brush-preset` 测试 | I-11 只补**统一迁移包、校验/冲突预览/策略应用**；不改变现有单类命令、渲染、内置画笔 |
| Office 多代备份轮换/列表/恢复/写入点统一 | `OfficeBackupHistoryCore.swift:7-171`；`OfficeBackupHistoryService.swift:9-376`；`OfficeBackupHistorySheet.swift:4-235`；O-12 写入点（查看器/面板/桥/工具） | O-13 只补**历史单条删除/清无效/有效版本另存**；不改轮换上限/恢复事务/写入点 |
| 分析报告/候补池中的真实平台能力 | 四平台真实 L3/L4 仍 `not_run`；本版全部为本机确定性能力 | 不宣称平台已验证；真实账号/发布/回复候选继续留在候补池 |

---

## 1. ⑧ 运营 P-12：运营日历冲突预检与批量改期（P0 旗舰，M–L）

### 1.1 用户场景与现状依据

**用户场景**：运营在发布战役前把多条草稿排进同一周，常出现同平台同一天两条草稿、同一战役同一天多平台撞车、某天草稿过密、战役开始日撞车、Runbook 发布步骤当天却没有对应渠道草稿等情况。现在只能在月历上肉眼比对，且今日队列的改期菜单只有“明天/下周/清除日期”三条固定操作；拖动/逐条改期无法预演会不会引入新冲突。需要一个只读“冲突体检”，给出冲突条目与原因，并能批量生成避让日期的改期建议，确认后一次应用。

**当前源码核实（2026-12-19，main `e1df77a1`）**：
- `PromotionCalendar` 已有汇总与展示纯逻辑：`Entry`/`Day` 定义（`apps/macos/Desire/Features/Promotion/PromotionCalendar.swift:7-63`），`entries(posts:campaigns:now:calendar:)`（`:65-112`）、`todayQueue`（`:115-129`）、`monthGrid`（`:131-156`）、`weekCount`（`:159-171`）；**没有**冲突检测、密度阈值或批量改期建议。
- 数据字段具备：`PromotionPost.plannedFor`/`campaignID`/`platform`/`status`/`publishedAt`（`PromotionPost.swift:151-169`）；`PromotionCampaign.startsAt/runbook/status/platforms`（`PromotionCampaign.swift:8-49`）；`PromotionRunbookStep.offsetDays/kind/platform/capability/isDone`（`PromotionRunbook.swift:8-88`），日期由 `PromotionRunbook.date(for:start:calendar:)` 计算。
- 改期目前只有单条 UI 菜单：`PromotionCalendarSection.swift:93-125` 今日队列行 `Menu` 仅 Tomorrow/Next week/Clear date；月网格/日详情 `:151-265` 无冲突标记或批量建议；`PromotionStore.reschedule(postID:to:)`（`PromotionStore.swift:687-689`）仅转 `updatePost` 单条写 `plannedFor`（`:182-210`）；`generateCampaign` 生成草稿（`:594-618`）不检查冲突。
- 桥 `/promotion/state`、`/promotion/campaigns`、`/promotion/campaign/generate`、`/promotion/post` 已存在（`AutomationServer.swift:1229-1232,1296`），**没有** `/promotion/calendar/conflicts` 或改期预览/应用端点。
- 相关纯逻辑测试已有 `tests/main.swift:3490-3560`（`testPromotionCalendarAndRunbook`）；新增冲突规则可平行扩展。

### 1.2 设计契约

**新增 `apps/macos/Desire/Features/Promotion/PromotionCalendarConflictsCore.swift`（Foundation-only，进 `tests/run.sh`）**
- 常量：`maxIssues = 200`、`dailyDraftLimit = 5`、`defaultMaxShiftDays = 14`、`maxShiftDaysRange = 1...30`、`keepLatest...` 不适用。
- `enum Severity: String, Codable { case warning, info }`；`enum IssueCode: String, Codable { case samePlatformDay = "same-platform-day", sameCampaignDay = "same-campaign-day", dailyDensity = "daily-density", campaignStartCollision = "campaign-start-collision", runbookPublishUnscheduled = "runbook-publish-unscheduled", overdueDraft = "overdue-draft", overdueRunbook = "overdue-runbook", unscheduledDraft = "unscheduled-draft" }`。
- `struct Issue: Identifiable, Equatable, Sendable { id: String; code: IssueCode; severity: Severity; date: Date?; platform: String?; campaignID: UUID?; postIDs: [UUID]; stepIDs: [UUID]; messageKey: String; params: [String: String] }`；`id` 由 `code` + 排序后的 `postIDs/stepIDs/campaignID` 确定性拼成（不含本地化文案）。
- `struct RuleConfig { dailyDraftLimit: Int = 5; maxIssues: Int = 200 }`；`struct Report { generatedAt: Date; issues: [Issue]; counts: Counts; truncated: Bool }`，`Counts { warning, info, total }`。
- `static func report(posts: [PromotionPost], campaigns: [PromotionCampaign], now: Date = Date(), calendar: Calendar = .current, config: RuleConfig = .init()) -> Report`，规则（全部用 `calendar.startOfDay(for:)` 归日）：
  1. **same-platform-day**（warning）：`.draft` 且 `plannedFor != nil`，同一 `platform`（trim，大小写不敏感归一化比较）同一本地日 ≥2 条；`postIDs` 按 `plannedFor`/`id` 排序，`date` 为该日，`platform` 保留首条展示名，`params` 含 `count`。
  2. **same-campaign-day**（warning）：`.draft` 且 `campaignID != nil`，同一战役同一本地日 ≥2 条（跨渠道也算）；`postIDs` 排序、`campaignID`、`date`、`count`。
  3. **daily-density**（warning）：同一本地日所有有 `plannedFor` 的 `.draft` 数量 ≥ `dailyDraftLimit`（默认 5）；`postIDs` 排序、`date`、`count`。
  4. **campaign-start-collision**（warning）：`status.isOpen` 且 `startsAt != nil` 的战役，同一本地日 ≥2 个；`campaignID` 记首个、`params` 含 `campaignIDs` 排序（逗号分隔/UUID 串）、`count`、`date`。
  5. **runbook-publish-unscheduled**（warning）：`status.isOpen` 战役的未完成 `.publish` 步骤，其日期（`PromotionRunbook.date(for:start:)`）≥ 今天；在同一战役中存在同日 `.draft`，且步骤 `platform` 为空或与草稿 `platform` 大小写不敏感相同；若不存在 → warning，`stepIDs=[step.id]`、`campaignID`、`date`、`platform`。
  6. **overdue-draft**（warning）：`.draft` 且 `plannedFor` 的本地日 < 今天；每帖一条，`postIDs=[post.id]`、`date=startOfDay(plannedFor)`、`platform`。
  7. **overdue-runbook**（warning）：`status.isOpen` 战役中未完成（`PromotionRunbook.isComplete == false`）且日期本地日 < 今天的步骤；每步一条。
  8. **unscheduled-draft**（info）：`.draft` 且 `plannedFor == nil`；每帖一条，`date=nil`。
  - 同一输入不得重复；排序：severity（warning 前 info）→ `date` 升序（nil 最后）→ `code.rawValue` → `id`；超过 `maxIssues` 截断并置 `truncated=true`；`counts` 统计截断后（另提供 `totalFound`? 简化：`truncated` 标志，`counts` 统计输出条目，见测试）。
- `struct Proposal: Equatable, Sendable { postID: UUID; fromDate: Date?; toDate: Date; shiftedDays: Int? }`；`enum SuggestFailure: String, Error { case invalidInput = "invalid-input", postNotFound = "post-not-found", notDraft = "not-draft", noSlot = "no-slot" }`。
- `static func suggestReschedule(posts: [PromotionPost], campaigns: [PromotionCampaign], postIDs: [UUID], now: Date = Date(), maxShiftDays: Int = 14, calendar: Calendar = .current) -> Result<SuggestResult, SuggestFailure>`，`SuggestResult { proposals: [Proposal]; unresolved: [Unresolved] }`；`Unresolved { postID, title, code: "no-slot" }`：
  - 校验 `postIDs` 非空、唯一、不超过 100 个、每个存在且 `.draft`、`maxShiftDays` 在 1...30；否则整体失败。
  - 在副本上按（`plannedFor ?? now`，`id`）排序逐个处理：`base = max(startOfDay(original ?? now), startOfDay(now))`；对 `shift in 0...maxShiftDays` 试 `candidate = calendar.date(byAdding: .day, value: shift, to: base)`；仅当该草稿放到 `candidate` 后不产生涉及它的 `same-platform-day` / `same-campaign-day` / `daily-density`（把已放置的先前 proposal 当作已排期草稿）时采用；找到则更新副本并产出 `Proposal`（`shiftedDays` = `calendar.dateComponents([.day], from: startOfDay(original ?? now), to: candidate).day`；原空排期记 nil 或 0，统一为 `Int?`，原 nil → nil）；找不到则记 `Unresolved(postID,title,"no-slot")`，副本保持原日期。
  - 纯函数，不修改输入；`proposals` 与 `unresolved` 按处理顺序确定；不改变状态/其他字段。
- `enum ApplyFailure: Error, Equatable { case invalidInput, postNotFound(UUID), notDraft(UUID), duplicatePost(UUID), pastDate(UUID), conflictRemaining([String]) }`；`static func applyReschedule(posts: [PromotionPost], proposals: [(postID: UUID, date: Date)], now: Date = Date(), calendar: Calendar = .current) -> Result<[PromotionPost], ApplyFailure>`：
  - 非空、数量 ≤100、postID 唯一（重复 `duplicatePost`）、目标均存在且 `.draft`、目标本地日 ≥ 今天（`pastDate`）。
  - 在副本应用全部日期（归一到 `startOfDay`）；对“已选草稿集合”检查 `same-platform-day`/`same-campaign-day`/`daily-density`：若产生任一涉及任一已选草稿的问题，返回 `.conflictRemaining(issueIDs)`（**整批拒绝**，不部分写）；否则返回更新后的数组（仅 `plannedFor` 改变，`updatedAt` 由 Store 层置新时间）。

**新增 `PromotionCalendarConflictService.swift`（`@MainActor enum`）**
- `report() -> [String: Any]`：调用 Core `report(posts: store.posts, campaigns: store.campaigns, now: Date())`，映射桥字典（含 `generatedAt`、`counts`、`issues`，每条含 `id/code/severity/date/dateISO/platform?/campaignID?/postIDs/stepIDs/messageKey/params`）。
- `preview(postIDs: [UUID]?, maxShiftDays: Int = 14) -> [String: Any]`：`postIDs` 为空时自动取当前 `report()` 中涉及草案的 warning 集合（`same-platform-day`/`same-campaign-day`/`daily-density`/`overdue-draft` 的 postIDs 去重）；调用 Core suggest；返回 `proposals`（`postID/title/platform/fromDate/fromDateISO/toDate/toDateISO/shiftedDays`）与 `unresolved`、`beforeCounts`、`maxShiftDays`；只读。
- `apply(proposals: [(postID: UUID, date: Date)], confirm: Bool) -> [String: Any]`：`confirm == true` 否则返回 `confirm-required`；调用 Core apply；成功调用 `PromotionStore.applyCalendarReschedule([UUID: Date], now: Date)`（新增：一次性更新对应 `.draft` 的 `plannedFor` 与 `updatedAt`，`persistPosts()` 一次）；返回 `ok:true`、`count`、`updated:[{postID,plannedFor}]`、`conflictsBefore`、`conflictsAfter`。失败映射 `post-not-found/not-draft/duplicate-post/past-date/conflict-remaining`（附 `remainingIssueIDs`），零修改。
- 日期解析辅助：桥接受 `plannedFor: "yyyy-MM-dd"`，按 `Calendar.current` 解析为本地 `startOfDay`（与既有 `/promotion/post` 语义一致；解析失败 `invalid-input`）；`/reschedule/preview` 由 Service 读 `store.posts/campaigns`。

**`PromotionStore.swift` 新增**
- `@discardableResult func applyCalendarReschedule(_ changes: [UUID: Date], now: Date = Date()) -> Int`：只更新存在且 `status == .draft` 的帖子（校验由 Service 先完成；此处再防御）；修改 `plannedFor` 与 `updatedAt`；有变化则 `persistPosts()` 一次并返回更新条数；不动 `status/body/campaignID/url/metrics`。

**桥（`AutomationServer.swift` 增加 `ep(...)` 与路由）**
- `GET /promotion/calendar/conflicts` → `{ok:true, generatedAt, counts:{warning,info,total}, issues:[...], truncated}`（只读，无参数）。
- `POST /promotion/calendar/reschedule/preview` `{postIDs?:[uuid], maxShiftDays?:int (1-30 default 14)}` → `{ok:true, proposals:[...], unresolved:[...], maxShiftDays, beforeCounts}`；无匹配 `proposals` 仍 `ok:true`；错误 `invalid-input`、`post-not-found`、`not-draft`。
- `POST /promotion/calendar/reschedule/apply` `{proposals:[{postID:uuid, plannedFor:"yyyy-MM-dd"}], confirm:true}` → `{ok:true, count, updated:[{postID, plannedFor}], conflictsBefore, conflictsAfter}`；错误 `invalid-input`、`confirm-required`、`post-not-found`、`not-draft`、`duplicate-post`、`past-date`、`conflict-remaining`（`code` + `Error: ` 前缀统一由桥补；`message` 三语本地化）。
- 不新增 Agent 工具名；不修改既有 `/promotion/post` 与同步域。

**UI**
- `PromotionCalendarSection.swift` header 行（现有 `Calendar` 标题与月份切换之间）增加冲突状态按钮：当有 warning 时显示 `Conflicts (N)` 与橙色 `exclamationmark.triangle`，info 仅在无 warning 时显示中性计数（如 `Checks (N)`）；无 issue 时可省略或显示绿色 `No conflicts` 小徽标（设计默认仅 warning 时显示按钮，始终可点通过 toolbar help）。
- 新增 `Features/Promotion/PromotionCalendarConflictsSheet.swift`：
  - 打开时调 `report()`；顶部摘要 `N warnings · M info`、刷新按钮；按日期/严重级分组列表，行显示日期/渠道/标题、issue 本地化说明、关联帖子/战役/步骤 ID 摘要；不可操作状态只读。
  - 底部按钮 `Suggest Reschedule…`（用默认冲突草案或 sheet 内已勾选的行；显示预览表：新日期、原日期、顺延天数、状态 `no-slot` 不可选）；`Apply Reschedule…`（仅选中有提案行；弹出确认文案说明“只改草稿计划日期，不发布、不改状态”；确认后调用应用，刷新报告并显示结果）；
  - 提供 `Close`；错误内联展示；`accessibilityIdentifier`：`promotion.calendar.conflicts.button`、`promotion.calendar.conflicts.sheet`、`promotion.calendar.conflicts.suggest`、`promotion.calendar.conflicts.apply`、`promotion.calendar.conflicts.row.<id>`；新文案 en/zh-Hans/zh-Hant。
- `PromotionView` 现有日历直接嵌入，不需新窗口；`PromotionCalendarSection` 的 `@State private var showConflicts = false` + `.sheet(isPresented:)`。
- 离屏夹具 `PromotionCalendarConflictsFixtureView`（固定在 `init` 构造 4 条冲突（同平台同日、同战役同日、Runbook 缺草稿、密度）、2 条 info（未排期）与 2 条建议行），注册快照 `promotioncalendarconflicts`。

### 1.3 状态机、真值表与错误码

| 场景 | 规则/判定 | 结果 |
|---|---|---|
| 同平台同日 2 条未发草稿 | `same-platform-day` | warning；报告列两条 postID；日历 header `Conflicts (1)` |
| 同战役同日 2 条（跨平台） | `same-campaign-day` | warning；独立 issue；可与上条共存 |
| 同日 5 条草稿（跨平台） | `daily-density`（阈值 5） | warning；含全部 5 个 postID；4 条不报 |
| 两个 open 战役同日 startsAt | `campaign-start-collision` | warning；`params` 含 campaignIDs |
| open 战役 publish 步骤日 ≥今天，无同日同渠道草稿 | `runbook-publish-unscheduled` | warning；关联 stepID/campaignID |
| 同上但步骤 `platform` 为空，有同日任意草稿 | 不报 `runbook-publish-unscheduled` | 已覆盖 |
| 草稿计划日 < 今天 | `overdue-draft` | warning；每帖一条 |
| open 战役未完成步骤日 < 今天 | `overdue-runbook` | warning；每步一条 |
| 草稿 `plannedFor == nil` | `unscheduled-draft` | info；每帖一条 |
| 改期预览：原日冲突，+1 日空闲 | `suggestReschedule` | proposal `toDate=+1`，`shiftedDays=1` |
| 改期预览：连续 14 天均冲突 | 前 14 天逐日尝试失败 | `unresolved` 含 `no-slot`，不改日期 |
| 改期应用：任一目标为已发/不存在/过去日期/重复 | Core apply | 整批拒绝，零修改 |
| 改期应用：应用后所选草稿仍触发三类草稿冲突 | `conflict-remaining` | 整批拒绝，返回 remainingIssueIDs |
| 改期应用：合法 + `confirm:true` | Store batch | 一次持久化，仅 `plannedFor/updatedAt` 变；状态/发布/内容不变 |
| 改期应用：缺少 confirm | Service | `confirm-required`，零修改 |

**错误码汇总**：`invalid-input`（空/坏参数/坏日期/超过 100 个）、`confirm-required`、`post-not-found`、`not-draft`、`duplicate-post`、`past-date`、`conflict-remaining`、`no-slot`（仅预览 unresolved 结果，不作为桥顶层错误）、`write-failed`（Store 持久化失败时返回，内存状态保持且下次尝试重写）；所有失败返回 `{ok:false, code, error:"Error: <code>", message}`，零部分写。

### 1.4 UI 线框

```
┌─ Operations / Calendar ────────────────────────────────────────────────┐
│ [‹]  2026年12月  [今天]  [›]                     [⚠ Conflicts (3)]     │
│ ┌─ Today ───────────────────────────────────────────────────────────┐   │
│ │ 2 overdue                                                        │   │
│ │ ☐ 草稿A · 掘金 · 待发           [改期 ▾] [发送给 Agent]          │   │
│ └──────────────────────────────────────────────────────────────────┘   │
│  一 二 三 四 五 六 日                                                    │
│  … 12/20 标记 ⚠（同平台 2 条）…                                         │
└────────────────────────────────────────────────────────────────────────┘

┌─ Conflicts & Schedule Check ───────────────────────────────────────────┐
│ 3 warnings · 1 info                         [Refresh] [Close]          │
│ ── 2026-12-20 · 掘金 ───────────────────────────────────────────────   │
│ ⚠ Same platform, same day: 2 drafts linked (草稿A, 草稿B)            │
│ ⚠ Campaign "v0.9.40" has 2 drafts on 2026-12-20                         │
│ ── 2026-12-22 · 小红书 ──────────────────────────────────────────────  │
│ ⚠ Publish runbook step has no draft scheduled that day                  │
│ ── Info ───────────────────────────────────────────────────────────────  │
│ ℹ Draft without a planned date: 草稿C                                  │
│ ── Suggested Reschedule ─────────────────────────────────────────────  │
│ [x] 草稿A   2026-12-20 → 2026-12-21 (+1d)                               │
│ [x] 草稿B   2026-12-20 → 2026-12-21 (+1d)                               │
│                                 [Suggest Reschedule…] [Apply…] [Close] │
└────────────────────────────────────────────────────────────────────────┘
```

### 1.5 性能与安全预算

- 纯本地；无网络/无 WebView/无 Keychain。`report` 用字典按 `startOfDay` 分组，O(N log N)（排序），N≤2000 条时 <20ms；`maxIssues=200` 截断控制输出。
- `suggestReschedule` 最坏 100 个草稿 × 31 天 × 检查（按日/平台/战役计数）；实现用分组计数避免 O(N²)，<30ms；`maxShiftDays` 限制 1–30、批量上限 100。
- `apply` 仅接受显式提案，全部校验后一次修改/一次 `persistPosts()`；不自动发布/不改状态；历史同步沿用 `promotion` 域既有 `updatedAt` 持久化，不新增同步字段/域。
- 错误不泄漏无关数据；日志不写正文；issue ID 与参数不含敏感信息。

### 1.6 实现拆解与验收矩阵

- **Core**：`PromotionCalendarConflictsCore.swift`（Foundation-only）加入 `tests/run.sh` SOURCES；单测覆盖 8 类规则、阈值/边界（4/5/6 条、同日/跨日/时区/零点）、排序/截断/稳定 ID、`suggestReschedule` 跳过已占用日/无解/上限、`applyReschedule` 全量失败分支与仅改 `plannedFor`。
- **Service/Store**：`PromotionCalendarConflictService.swift`；`PromotionStore.applyCalendarReschedule`；桥字典映射与日期解析。
- **UI**：`PromotionCalendarSection.swift` header 冲突入口；`PromotionCalendarConflictsSheet.swift` + `FixtureView`；三语与 AX。
- **桥/文档**：`AutomationServer.swift` 3 个 `ep(...)` + 路由；`docs/BRIDGE.md` 速查；`docs/ARCHITECTURE-DECISIONS.md` 运营日历冲突/改期边界，`docs/ROADMAP`/`AGENT-HISTORY` 收口时回填。
- **Harness（目标 ≥20）**：新增规则/改期/应用纯逻辑断言；已有 `testPromotionCalendarAndRunbook` 不回归。
- **定向 E2E `promotion-calendar-conflicts`（目标 ≥18）**：封闭实例；`/promotion/campaign/generate` + `/promotion/post` 种子造出同平台同日、同战役同日、密度、Runbook/过期/未排期场景（必要时用 `/promotion/post` 补 plannedFor）→ `GET conflicts` 计数/字段/排序/截断；`POST reschedule/preview` 建议日期与 `no-slot`；`POST reschedule/apply` 无 confirm 拒绝、非草稿/过去日期/重复/仍冲突拒绝零修改、合法确认后 `/promotion/state` 中仅 `plannedFor/updatedAt` 变化且 `status` 不变；范围 seed 清理。
- **回归**：`promotion-sessions`、`promotion-accounts`、`promotion-readiness`、`promotion-report-snapshot`（按 `tests/targeted.json --list` 实际名选取；不跑需真实平台/本地 API 的检查）。
- **DoD**：上述通过；无新增工具名；无 `Color.accentColor`/`UserDefaults.standard` 违规；错误码/三语/AX/快照/文档齐全；不自动发布/不改同步域。

### 1.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 规则误报/漏报导致运营困惑 | 规则集中 Core + 全分支 harness；文案说明规则边界；只作预检，不阻断普通保存/发布 |
| 跨时区/夏令时/零点归日错误 | 全部用传入 `Calendar.startOfDay` 与 `date(byAdding:.day)`；测试含 UTC 与固定时区夹具；不使用日历组件差直接加减秒 |
| 批量改期无限循环或性能爆炸 | 上限 100 草稿/30 天；分组计数；超限 `invalid-input`；`no-slot` 不改日期 |
| 改期部分成功/状态被误改 | Core 先全量验证再返回新数组；Store 一次赋值/一次持久化；只改 `plannedFor/updatedAt`；confirm 必填；E2E 断言状态/正文/发布字段不变 |
| 同步/旧数据兼容 | 不新增字段；旧 posts/campaigns 原样解码；`updatedAt` 既有 LWW |
| 与现有单条改期/生成流程冲突 | 不改 `/promotion/post`、`reschedule`、`generateCampaign`；仅新增报告/预览/应用入口 |

### 1.8 依赖与顺序

- 无前置依赖；复用既有 Promotion 模型/Store/Runbook/Calendar；不依赖其它 v0.9.40 条目。作为 P0 旗舰放批次 A 首个实现与提交。

---

## 2. ① 浏览器 B-11：下载库批量重链与失效记录清理（M）

### 2.1 用户场景与现状依据

**用户场景**：用户把 Downloads 文件夹整体搬到外置盘/改名子目录后，下载历史里几十条已完成记录都显示缺失；B-10 只能逐条点 `Locate File…` 手动选文件，且没有一键清理早已不存在文件的历史行。需要选择新文件夹批量匹配缺失记录、对同名多候选消歧、确认后一次应用；对找不到的旧记录，允许确认后只清理下载历史行（绝不删磁盘文件）。

**当前源码核实（2026-12-19）**：
- 数据与持久化：`DownloadItem` 字段（`DownloadItem.swift:7-23`：id/filename/fileURL/totalBytes/downloadedBytes/state/error/sourceURL/isPaused/sha256 等）；`DownloadStore` 的 `remove(id:)`/`clearFinished()`（`DownloadStore.swift:1050-1069`）、`saveHistory()`/`loadHistory()`（`:1083-1128`）、`applyRelink(id:newURL:)`（`:1173-1179`，仅单条 completed 更新 fileURL/filename + `missingFiles.remove` + `saveHistory`）、`missingFiles` 后台扫描（`:1196-1232`）、`HistoryItem`（`:1994-2068`，旧字段手写 decodeIfPresent）。
- 单条重链：`DownloadRelinkCore`（`DownloadRelinkCore.swift:5-145`）定义 Failure/Target/Observation/Plan/plan；`DownloadRelinkService.relink`（`DownloadRelinkService.swift:71-140`）只做单条、校验目标与基线、更新 Store、不写文件；`DownloadPanel` 缺失行按钮 `Locate File…`（`DownloadPanel.swift:1054-1120`）逐条触发。
- 桥已有 `POST /downloads/relink`（`AutomationServer.swift:478`、路由 `:6365`）与 `/downloads/remove`（`:480`）；无批量预览/应用/清缺失端点。
- 缺口（MISSING）：无“选择目录→扫描候选→匹配缺失行→消歧→批量应用”流程；无按缺失状态批量清历史行（`remove(id:)` 仅单条、`clearFinished` 会清所有完成行包括文件仍在的）。

### 2.2 设计契约

**新增 `apps/macos/Desire/Features/Downloads/DownloadLibraryCore.swift`（Foundation-only，进 `tests/run.sh`）**
- 常量：`maxTargets = 500`、`maxScanFiles = 3000`、`maxScanDepth = 4`、`maxAmbiguousCandidates = 8`。
- 类型：
  - `struct Target { id: UUID; filename: String; totalBytes: Int64; downloadedBytes: Int64; sha256: String? }`（由 Store 从 completed 非无痕缺失行构造）。
  - `struct Candidate { path: String; name: String; bytes: Int64?; readable: Bool; regular: Bool; symlink: Bool }`。
  - `enum State: String { case matched, ambiguous, missing, invalid }`。
  - `struct Item { id: UUID; filename: String; oldPath: String?; state: State; reason: String?; candidate: Candidate?; candidates: [Candidate] }`。
  - `struct Summary { matched: Int; ambiguous: Int; missing: Int; invalid: Int; scannedFiles: Int; truncatedScan: Bool; targetTruncated: Bool }`。
  - `struct PlanError: Error { code: String }`。
- `static func scanFileList(candidates: [String], target: Target, pathInUse: Set<String>, probe: (String) -> CandidateProbe) -> (State, Candidate?, [Candidate], String?)` 纯匹配/过滤逻辑；或拆 `matchCandidates` 纯函数：
  - 候选池由 Service 提供（已枚举文件并读取 lstat attributes；lstat 结果 `bytes/readable/regular/symlink`）。
  - 以 `target.filename` 小写匹配 `candidate.name.lowercased()`；0 → `.missing`。
  - 命中候选全部为不可用（非普通/符号链接/不可读）→ `.invalid`，`reason` 取 `not-regular-file`/`unreadable`（优先）。
  - 按已记录字节基线过滤：若 `baselineBytes` 非 nil，保留 `bytes == baselineBytes` 的可读普通候选；若过滤后 0 个 → `.invalid` `size-mismatch`（若原本至少有一个可读候选）；若过滤后多个（且无 sha）→ `.ambiguous`；若唯一候选且存在 sha 基线 → 交由 Service probe 流式校验：匹配 → `.matched` (`reason = "verified"`)，哈希不符 → `.invalid` (`digest-mismatch`)；无 hash 基线且字节一致 → `.matched` `reason = "size-only"`；无字节/无 hash 基线 → `.matched` `reason = "no-baseline"`（沿用 B-10 口径，但仅针对当前缺失行）。
  - `pathInUse` 包含其他 completed 非无痕行的 fileURL 标准化路径（排除当前 target 自身旧路径）；候选命中即 `.invalid` `path-in-use`（若唯一/多个候选均占用则 invalid；若部分占用可过滤掉占用候选，剩一个 matched，剩多个 ambiguous）。
  - `validateMapping(target: CandidateValidationInput, newPath: String, pathInUse: Set<String>, expectedBaseline...)` 用既有 `DownloadRelinkCore.plan`/`evaluate` 保持一致；Service 层复用 `DownloadRelinkCore` 与 `DownloadVerificationService.probe` 做全量校验（hash 按 1MB 流式，不缓存文件内容）。
- 纯 `static func uniqueTargets(...)` 构造/去重与结果摘要计数；`static func validateBatchMappings(mappings: [(id: UUID, path: String)]) -> Result<Void, PlanError>`（非空、unique id、unique 标准化 path、≤500）用于 Service 前置。

**新增 `apps/macos/Desire/Features/Downloads/DownloadLibraryService.swift`（`@MainActor enum`）**
- `preview(folder raw: String) async -> [String: Any]`：
  - 校验/展开目录（`invalid-input`/`folder-not-found`/`not-directory`）；读取 `store.downloads` 中 `state == .completed && !isPrivate` 且 `fileURL` 不存在（`FileManager.fileExists` false 或 fileURL nil）的行，最多 500（超过置 `targetTruncated`）。
  - 后台（`Task.detached`/非主线程）枚举目录：`FileManager.enumerator` 限制深度 4、跳过隐藏/符号链接/目录，最多 3000 个普通文件（超限停止 + `truncatedScan`），只保留 basename 与目标文件名（小写）有交集的文件以降低内存；对每个目标按 Core 规则匹配；若记录 sha 基线且唯一候选，调用 `DownloadVerificationService.probe`（1MB 流式）校验；**不修改任何文件/Store**。
  - 返回 `{ok:true, folder: standardizedPath, generatedAt, items:[{id, filename, oldPath?, state, reason?, candidate?:{path,bytes}, candidates?:[{path,bytes}]}], summary}`；`candidate` 仅给 `${path,bytes}`（不泄漏内部属性）。
- `apply(mappings: [(id: UUID, path: String)]) async -> [String: Any]`：
  - 前置 `validateBatchMappings` 失败 → `invalid-input`；逐项从 Store 找 completed 非无痕行（不存在 `download-not-found`；非 completed/无痕 `not-completed`）；若旧文件现在存在且 `replace == false`（批量固定 false）→ `file-still-present`；目标路径用 `DownloadRelinkCore.normalizePath` 标准化，校验 `DownloadRelinkCore.validateTarget`（`target-missing`/`not-regular-file`/`unreadable`）、`pathInUse`（其他 completed 非无痕行）；基线通过 `DownloadRelinkCore.baseline` + `DownloadVerificationService.probe`（有 sha 必流式算；无 sha 用文件大小）；调用 `DownloadRelinkCore.plan` 试图得到 `sizeOnly/noBaseline/verified`；任一失败立即返回对应 code（**零修改**）。
  - 全部通过后 `store.applyRelinkBatch(pairs)`（一次更新 `fileURL`、`filename`、`missingFiles`、`saveHistory()` 一次）；返回 `{ok:true, applied:[{id,path,filename,state}], count}`。
- `clearMissing(ids: [UUID]?, confirm: Bool) async -> [String: Any]`：缺少 confirm → `confirm-required`；`ids` 为 nil 时取 Store 当前所有 completed、非无痕且文件缺失的行；指定 ids 时逐项校验存在、completed、非无痕、文件缺失（否则 `not-missing`/`not-completed`/`download-not-found`，整批拒绝零修改）；调用 `store.removeMissingDownloads(ids: Set<UUID>, checkMissing: true)`；返回 `{ok:true, removed:[uuid], count, remaining}`；不删磁盘文件。
- `DownloadStore` 新增：
  - `@discardableResult func applyRelinkBatch(_ pairs: [(id: UUID, url: URL)]) -> Int`：全部先校验存在且 completed，再一次性改 `fileURL`/`filename`、移除 `missingFiles` 对应 id，最后 `saveHistory()` 一次。
  - `@discardableResult func removeMissingDownloads(ids: Set<UUID>) -> Int`：只删除 id 在集合中且 completed 非无痕且文件缺失的行，返回删除条数；更新 `missingFiles`/`saveHistory()` 一次；不动 in-progress/paused/queued/private 行。
- 既有 `DownloadRelinkService.relink` / `DownloadRelinkCore` 判定与单条行为不改；若 `DownloadRelinkService` 内部 probe 逻辑可提取共享 helper，仅重构不改变结果。

**桥（`AutomationServer.swift` + `docs/BRIDGE.md`）**
- `POST /downloads/library/preview` `{folder:string}` → `{ok:true, folder, generatedAt, items:[...], summary}`；错误 `invalid-input`、`folder-not-found`、`not-directory`。
- `POST /downloads/library/apply` `{mappings:[{id:uuid,path:string}]}` → `{ok:true, applied:[...], count}`；错误 `invalid-input`、`download-not-found`、`not-completed`、`file-still-present`、`path-in-use`、`target-missing`、`not-regular-file`、`unreadable`、`size-mismatch`、`digest-mismatch`、`write-failed`。
- `POST /downloads/library/clear-missing` `{ids?:[uuid], confirm:true}` → `{ok:true, removed:[uuid], count, remaining}`；错误 `confirm-required`、`invalid-input`、`download-not-found`、`not-completed`、`not-missing`、`write-failed`。
- 既有 `/downloads/relink` 不变；所有错误统一 `{ok:false, code, error:"Error: …", message}`。

**UI**
- `DownloadPanel` 顶部工具区（现有清理/筛选附近）增加 `Repair Library…` 按钮，带缺失数量徽标（`store.missingFiles.count`），并在缺失行快捷入口保留单条 `Locate File…`。
- 新增 `Features/Downloads/DownloadLibraryRepairSheet.swift`：
  - 顶部说明“只更新下载历史记录，不会修改或删除磁盘文件”；`Choose Folder…`（NSOpenPanel 目录）→ 调 Service preview，在后台显示进度；
  - 摘要 `Matched N · Ambiguous M · Missing K · Invalid J`；列表分组显示匹配/多候选/缺失/无效；每行显示 filename、oldPath 摘要、状态徽标；`matched` 默认勾选（可取消）；`ambiguous` 行提供候选 Picker（候选≤8，显示 path/bytes），用户选定后变为可勾选；`missing`/`invalid` 显示原因（三语）；
  - 底部 `Apply Relinks`（调用 apply，成功后刷新 `missingFiles`/列表，提示更新条数；失败显示 code/message，零修改）、`Clear Missing Records…`（确认 alert，说明仅清下载历史行、不删文件；确认后调用 clearMissing；若指定行 current 缺失状态变化则拒绝）、`Close`。
  - 状态/错误使用本地化；AX：`downloads.library.repair`、`downloads.library.sheet`、`downloads.library.folder`、`downloads.library.apply`、`downloads.library.clearMissing`、`downloads.library.row.<id>`。
- 离屏夹具 `DownloadLibraryFixtureView`（`init` 固定 4 类状态 + 1 组多候选），注册快照 `downloadlibrary`。

### 2.3 状态机、真值表与错误码

| 目标状态 | 条件 | 结果 |
|---|---|---|
| `matched` | 唯一同名候选，普通可读，字节/记录 SHA 基线全部通过（或无基线） | 可应用；应用后更新 fileURL/filename、清 missingFiles |
| `ambiguous` | 同名候选 ≥2 个（按字节过滤后仍多个） | 不自动选；UI 显式选择候选后才可映射；apply 仍全量校验 |
| `missing` | 目录扫描后无同名候选 | 保持缺失；可被 `clear-missing` 移除历史行 |
| `invalid` | 候选存在但非普通/不可读/大小不符/哈希不符/路径被占用 | 不可应用；显示 code；不改历史 |
| `file-still-present`（apply） | 应用前旧文件又出现 | 拒绝整批 `file-still-present` |
| `path-in-use` | 候选路径已被另一 completed 非无痕行占用 | 不进入 matched；已选则整批拒绝 |
| 多映射部分失败 | 任一映射校验失败 | 全批拒绝，零修改（不部分更新） |
| `clear-missing` 指定行含非缺失/进行中 | 任一不符合 | 整批拒绝 `not-missing`/`not-completed`，零修改 |
| 无 `confirm` 清理 | confirm != true | `confirm-required`，零修改 |
| 目录不存在/不是目录/超过 500 目标 | 参数/环境 | `folder-not-found`/`not-directory`/`invalid-input`；扫描 >3000 文件置 `truncatedScan` 不报错 |
| 目标含 SHA 且候选篡改 | probe 流式哈希不符 | `invalid`/`digest-mismatch`；全批 apply 拒绝 |

**错误码**：`invalid-input`、`folder-not-found`、`not-directory`、`download-not-found`、`not-completed`、`file-still-present`、`path-in-use`、`target-missing`、`not-regular-file`、`unreadable`、`size-mismatch`、`digest-mismatch`、`not-missing`、`confirm-required`、`write-failed`。

### 2.4 UI 线框

```
┌─ Downloads ─────────────────────────────────────────────────────────────┐
│ [Search] [All ▾] [Clear Finished]               [Repair Library… (2)]   │
│ ── missing rows ───────────────────────────────────────────────────────  │
│ ⚠ archive-2026.zip  File deleted  [Locate File…] [Remove]               │
│ ⚠ plan.pdf          File deleted  [Locate File…] [Remove]               │
└─────────────────────────────────────────────────────────────────────────┘

┌─ Repair Download Library ───────────────────────────────────────────────┐
│ Only history references are updated; files on disk are never changed.   │
│ Folder: /Volumes/Backup/Downloads   [Choose Folder…]                    │
│ Matched 1 · Ambiguous 1 · Missing 1 · Invalid 1                         │
│ [x] archive-2026.zip    matched · verified (65 MB)                      │
│ [ ] plan.pdf            ambiguous · 2 candidates [../New/plan.pdf ▾]   │
│ [ ] old.iso             missing                                         │
│ [ ] broken.dmg          invalid · digest-mismatch                       │
│                          [Clear Missing Records…] [Apply Relinks] [Close]│
└─────────────────────────────────────────────────────────────────────────┘
```

### 2.5 性能与安全预算

- 只读扫描：深度 ≤4、文件 ≤3000、目标 ≤500；后台 `Task.detached` 枚举/stat；主线程仅收结果；哈希只对唯一候选且仅有 SHA 基线的目标执行，1MB 分块流式（复用 `DownloadVerificationService.probe` 的既有预算：不把大文件读进内存；可能耗时但可取消/不阻塞 UI）。
- 不修改/不删除任何下载文件；不自动重新下载；不联网；不读文件内容除非有记录 SHA 基线做核验；路径只做标准化/本地展示。
- `missingFiles` 后台扫描缓存与应用后同步维护；应用/清理一次 `saveHistory()`，避免每条写盘；无新持久化字段、旧 `HistoryItem` 完全兼容。
- 安全：不跟随符号链接（`lstat` 判类型）；目录枚举跳过隐藏；`path-in-use` 防两条历史指向同一文件；批量全量校验；清理必须 confirm。

### 2.6 实现拆解与验收矩阵

- **Core**：`DownloadLibraryCore.swift`（Foundation-only）进 SOURCES；测试匹配状态矩阵、候选过滤/上限、path-in-use、基线组合、批量 mapping 去重校验。
- **Service/Store**：`DownloadLibraryService.swift`（扫描后台、probe 复用、apply/clear）；`DownloadStore.applyRelinkBatch/removeMissingDownloads`；桥路由。
- **UI**：`DownloadPanel` 入口 + `DownloadLibraryRepairSheet` + fixture；三语/AX。
- **文档**：`docs/BRIDGE.md`、下载/架构决策小节（若需在 `ARCHITECTURE-DECISIONS.md` 追加 B-11 边界）。
- **Harness（目标 ≥18）**：Core 状态/错误/基线/filter 断言；回归 `DownloadRelinkCore`/`DownloadVerificationCore` 既有测试。
- **定向 E2E `download-library-repair`（目标 ≥16）**：封闭实例；创建小文件/下载历史夹具（通过既有 seed/下载或 `/downloads` 测试辅助方式；按现有 download E2E 风格准备临时文件）→ 移走/改名文件 → preview 目录 matched/ambiguous/missing/invalid；apply 多映射含一个失败时全部不更新；合法 apply 后 `/downloads`/`missingFiles` 更新且重启持久化；clear-missing 无 confirm 拒绝、指定含有效行拒绝、confirm 只删缺失历史行且磁盘文件/其他行不变；快照 `downloadlibrary`。
- **回归**：`download-relink`、`download-integrity`、`download-queue`、`download-recovery`、`download-resume`、`download-tab-switch`（按 `--list` 选；不触真实 Downloads/用户数据）。
- **DoD**：以上通过；不写/不删文件；`download` 旧历史兼容；无新工具名；三语/AX/文档/快照完成。

### 2.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 错挂同名但内容不同的文件 | 有字节/哈希基线必须全匹配；多候选一律 ambiguous 让用户显式选；apply 再全量校验；失败零修改 |
| 扫描大目录卡主线程/耗内存 | 后台枚举、深度/文件数上限、按目标文件名预筛、流式哈希、进度/禁用重复点击 |
| 误删仍需要的历史或磁盘文件 | clear-missing 只删 completed 非无痕且文件缺失历史行；指定 ids 全量校验；confirm；从不调用删除文件 API；回归 `download-*` |
| 与应用后缓存/持久化不一致 | 成功路径一次更新数组 + 清 `missingFiles` + `saveHistory()`；失败不调用 Store；E2E 重启/读取验证 |
| 与单条 B-10 语义漂移 | 复用 `DownloadRelinkCore` 与 `DownloadVerificationService.probe`，不重写判定；单条 `/downloads/relink` 回归 |
| 目录为大文件/符号链接攻击面 | `lstat`/跳过符号链接/隐藏/目录；拒绝非普通候选；只读用户选定目录 |

### 2.8 依赖与顺序

- 承接 B-09/B-10；无其它条目依赖；放批次 B，可与 A-11 并行独立提交/验证，共享 `tests/main.swift`/`AutomationServer.swift` 分 hunk 提交。

---

## 3. ② Agent A-11：MCP 工具清单快照与变更审查（M–L）

### 3.1 用户场景与现状依据

**用户场景**：用户配置了多个 MCP 服务器（HTTP 或 stdio），服务器升级/切换后工具表可能在无人察觉时变化：新增危险工具、删除工具、改输入 schema、改 description（可能含提示注入“工具投毒”）、改只读/破坏性注解或风险等级。目前连接时只刷新内存 `cachedTools`，设置页只看到当前工具/风险，重启即忘，也没有“上次基线 vs 现在”的变更审查。需要一个本地工具清单基线，记录每次成功工具表变化并在设置页/桥审查，显式确认后才更新基线；绝不自动改工具启停/审批。

**当前源码核实（2026-12-19）**：
- 服务器配置与风险：`MCPServer` 字段（`Features/MCP/MCPServer.swift:8-52`：id/name/url/isEnabled/authToken/transport/command/env/disabledTools/requireApproval/inheritEnvironment/allowSampling/allowRoots/rootDirectories/argumentGuards）；`MCPToolRisk.classify(readOnlyHint:destructiveHint:requireApproval:)` 与 `MCPToolRiskRegistry`（`MCPToolRisk.swift:7-36`）；`MCPTool`（`MCPClient.swift:4-12`：name/description/inputSchemaJSON/readOnlyHint/destructiveHint）。
- 刷新/连接路径：`MCPStore` `cachedTools`（`MCPStore.swift:56`）、`notifications/tools/list_changed` 触发 `refreshTools`（`:286-288`）、`refreshTools` 更新 `cachedTools/statuses/rebuildTools`（`:457-479`）、HTTP `connect` 成功写 `cachedTools`（`:640-690`，失败清空 `:697`）、stdio 连接同样写 `cachedTools`（`:720+`）；`toolRisks(for:)`/`toolNames(for:)` 供 UI（`:555` 等）。
- UI/桥：设置页 `MCPServersSection` 展示服务器/工具列表/风险/审批/日志（`AgentSettingsSection.swift:2043-2300`）；桥 `/mcp`、`/mcp/reconnect`、`/mcp/log`、`/mcp/catalog` 等（`AutomationServer.swift:1195-1216,1375-1377`）；**无**基线持久化、清单快照、diff 或审查按钮（MISSING）。
- 已有 MCP E2E：`mcp-edit`、`mcp-catalog`、`mcp-oauth`、`mcp-reverse`（`tests/targeted.json`）；可用本地假 HTTP MCP 服务。

### 3.2 设计契约

**新增 `apps/macos/Desire/Features/MCP/MCPToolInventoryCore.swift`（Foundation-only，进 `tests/run.sh`）**
- 常量：`schemaVersion = 1`、`maxTools = 256`、`maxNameLength = 128`、`maxSchemaBytes = 1_000_000`（超出记录摘要仍允许但截断前缀? 定义：`schemaDigest` 对 UTF-8 `inputSchemaJSON` 的规范化字符串做 SHA-256；若原始 >1MB 则仅取前 1MB + 长度分隔后哈希，并标记该工具 `truncatedSchema=true`? 简化：不允许超过 1MB 的 schema 影响摘要：`digest(prefix)` + `length`；快照仍只存 digest，不存 schema）。
- 类型：
  - `struct Snapshot: Codable, Equatable, Sendable { capturedAt: Date; tools: [ToolRecord]; truncated: Bool }`；`ToolRecord: Codable, Equatable, Sendable { name: String; schemaDigest: String; descriptionDigest: String; readOnlyHint: Bool?; destructiveHint: Bool?; annotationRisk: String }`；`annotationRisk` = `MCPToolRisk.classify(readOnlyHint:..., destructiveHint:..., requireApproval:false).rawValue`。
  - `struct Input { name: String; description: String; schemaJSON: String; readOnlyHint: Bool?; destructiveHint: Bool? }`。
  - `struct Change: Codable, Equatable, Sendable { tool: String; kinds: [String] /* added|removed|schema-changed|description-changed|risk-changed */; fromRisk: String?; toRisk: String?; riskDirection: String? /* increased|decreased|changed */ }`。
  - `struct Diff: Equatable, Sendable { baselinePresent: Bool; changes: [Change]; counts: [String: Int]; truncated: Bool }`。
  - `struct Record: Codable, Equatable, Sendable { serverID: UUID; serverName: String; baseline: Snapshot?; latest: Snapshot?; baselineCapturedAt: Date?; latestCapturedAt: Date? }`；`struct File: Codable { version: Int; records: [Record] }`（顶层数组便于 Codable；version=1）。
- 纯函数：
  - `static func canonicalJSONDigest(_ raw: String) -> String`：尝试 `JSONSerialization.jsonObject` → 递归排序键的 canonical 序列化（对象键字典序、数组保持顺序、数字/布尔/空规范）→ UTF-8；解析失败回退 `raw.trimmingCharacters(in:.whitespacesAndNewlines)`；取 SHA-256 小写 hex（可用 `CryptoKit.SHA256` 或既有纯 Swift 实现；若 harness 限制 import 则内联 SHA-256/复用既有 helper，按实现时选）。
  - `static func makeSnapshot(inputs: [Input], capturedAt: Date = Date()) -> Snapshot`：按 `name` 字典序去重（重名保留首个，排序稳定）；名称 trim；过滤空名/超过 `maxNameLength` 的（超过截断到 128? 保守过滤并 `truncated=true`? 定义：空名跳过，超长名截断为前 128 并仍算截断）；最多 256 个，超出排序后取前 256 并 `truncated=true`。
  - `static func diff(baseline: Snapshot?, latest: Snapshot) -> Diff`：baseline nil → `baselinePresent=false`, changes=[], counts 全 0；否则按 name 对齐：仅 latest → added；仅 baseline → removed；都有的比较 schemaDigest/descriptionDigest/annotationRisk + readOnlyHint/destructiveHint（任意 hint 变化归入 `risk-changed`，fromRisk/toRisk 记录 `annotationRisk` 以及 hint 变化？保留提示：`hintChanged: Bool` 可选；简化 `risk-changed` 当 `annotationRisk` 变化或 hints 变化；`riskDirection` 按风险等级 `dangerous(3)>sideEffect(2)>readonly(1)` 比较；hint 变但等级相同 → `riskDirection="changed"`）。单工具可同时有 schema-changed/description-changed/risk-changed，合并到一个 `Change` 的 kinds 数组（顺序固定 added/removed/schema-changed/description-changed/risk-changed）；`counts` 统计各 kind 发生次数及 `riskIncreased`；按 tool 名称排序；单快照最大 256，diff 自然 ≤256+256，无额外截断（或 `truncated = baseline.truncated || latest.truncated`）。
  - `static func kindLabel` 由 UI 本地化映射，Core 只输出稳定 raw code。
- `MCPToolInventoryStore.swift`（`@MainActor final class ObservableObject`）：
  - `static let shared`、`DiskStore` key `mcp.toolInventory`；`@Published private(set) var records: [UUID: Record]`、`@Published private(set) var loadWarning: String?`；`init` 从 `DiskStore.load(File.self, key:)` 恢复（旧键缺失空；version 非 1 或解码失败 → 空 + `loadWarning="corrupt-inventory"`，不崩溃；保留文件待下次覆盖）。
  - 提供 `record(for serverID:)`、`currentChanges(for serverID:)`、`allSummaries()`、`observe(server: MCPServer, tools: [MCPTool])`：
    * 用 `MCPToolInventoryCore.makeSnapshot` 从 tools 生成 latest；若缓存 lastObserved 与新 snapshot 内容相同（可比较 tools 摘要+name）则仅更新时间? 定义：每次成功观察都更新 latest（更新时间戳），但若与现有 latest 相同只更新 `capturedAt`；若 record 不存在或 baseline nil → 首次记录：`baseline = latest`、`baselineCapturedAt = latest.capturedAt`，无变更；否则保留 baseline 不变，只更新 latest，计算 diff；
    * 不自动 `accept`；保存 File 到 DiskStore（异步防抖，现有 DiskStore 语义）；`remove(serverID:)` 删记录并保存；`accept(serverID:, confirm:)` 仅当 confirm true；若 latest nil → 失败 `no-snapshot`；否则 baseline=latest，baselineCapturedAt=latest.capturedAt，保存，返回清除后 summary。
  - 在 `MCPStore` 所有成功 set cachedTools 处调用 `MCPToolInventoryStore.shared.observe(server:..., tools:)`（connect HTTP/stdio、refreshTools；失败清 cachedTools 不观察；建议抽私有 `setCachedTools(_:for:)` 统一并替换现有写入点，避免漏点）；`removeServer` 调 `inventory.remove(serverID:)`；`setEnabled` 不删除记录；改 server name/URL 保留同 id 基线并在 record 更新 `serverName`（避免仅改名就伪装全新）；`MCPServer` 配置修复/重连成功后重新观察并与旧基线比较。
  - 存储隐私：File 不存 `authToken`、OAuth token、env、headers、description 原文、schema 原文；只存 name/digests/hints/risk/timestamps。`Store` 只读 Digest，无 Keychain。
- `MCPStore` 辅助：暴露 `allTools(for serverID:) -> [MCPTool]`（当前 cachedTools）给 Service 构造 summary；`observe` 由 Store 内部调用，不自读 Keychain。

**桥（`AutomationServer.swift` + `docs/BRIDGE.md`）**
- `GET /mcp/inventory`（query `server?:string`）→ `{ok:true, servers:[{server, serverID, baselineAt?, latestAt?, toolCount, baselineCount, truncated, pending, counts:{added,removed,schemaChanged,descriptionChanged,riskChanged,riskIncreased}, changes:[{tool,kinds,fromRisk?,toRisk?,riskDirection?}]}], totalPending}`；未知 server 名 → `server-not-found`；无记录服务器仍返回 summary（`baselineAt` null/`pending:false`, `toolCount` current cached count or 0）。只读。
- `POST /mcp/inventory/accept` `{server:string, confirm:true}` → `{ok:true, server, baselineAt, cleared:true, pending:false}`；错误 `invalid-input`、`server-not-found`、`confirm-required`、`no-snapshot`、`write-failed`。只更新清单基线，不修改服务器启用、`disabledTools`、`requireApproval`、审批记录/守卫/令牌。
- 服务（`MCPService.swift` 或新 `MCPToolInventoryService.swift` `@MainActor enum`）解析 server 名（与现有 `/mcp` 名称匹配一致，大小写? 使用精确/现有 canonical helper），构造桥字典；无网络请求。

**UI**
- `MCPServersSection.swift`：每个 server 行或工具区新增 `Tool Inventory…` 按钮（若有 pending changes 显示橙色徽标 `Tool Changes (N)…`；无变更时显示 `Tool Inventory…`，保留现有 Edit/Logs/Reconnect/Trash 布局不挤压）；同时展示基线时间/最新时间可选小字在 sheet 内。
- 新增 `Features/MCP/MCPToolInventorySheet.swift`：
  - 顶部服务器名/基线时间/当前工具数/truncated 提示；
  - 若 `pending==false`：显示 `No changes since baseline.` 与当前工具数；
  - 有变更：分组/列表按 tool 排序显示 Added/Removed/Schema changed/Description changed/Risk changed 标签；risk changed 显示 `read-only → asks every time` 等本地化风险标签与 `Risk increased` 橙色/红色徽标；不显示完整 description/schema 原文（只提示哈希变化）；
  - 按钮：`Refresh`（重读 inventory/diff，若当前有连接刷新由外部 reconnect 触发；不主动打网络? 只读当前 store；说明）、`Accept Current as Baseline…`（确认 alert：仅更新比较基线，不会启用/禁用工具或改变审批；确认调 accept）；`Close`；错误内联；
  - AX：`mcp.inventory.sheet`、`mcp.inventory.accept`、`mcp.inventory.row.<tool>`；三语。
- 离屏夹具 `MCPToolInventoryFixtureView`（init 固定基线/最新含 added/removed/schema/description/risk-increased 5 类变更），注册快照 `mcptoolinventory`。

### 3.3 状态机、真值表与错误码

| 情形 | Store 动作 | baseline | latest | pending/变更 |
|---|---|---|---|---|
| 服务器首次成功连接/刷新 | observe 首次 | 设为该快照 | 同快照 | false / 无变更 |
| 再次刷新工具表与基线完全相同（含空白/JSON 键序不同） | observe 更新 latest | 不变 | 规范化摘要相同 | false（不误报） |
| 服务器新增工具 | observe | 不变 | 新快照 | true `added` |
| 服务器删除工具 | observe | 不变 | 新快照 | true `removed` |
| 工具 inputSchema 结构/字段变化 | observe | 不变 | 新快照 | true `schema-changed` |
| description 文本变化 | observe | 不变 | 新快照 | true `description-changed` |
| readOnlyHint/destructiveHint 或注解风险升级 | observe | 不变 | 新快照 | true `risk-changed` + `riskDirection=increased` |
| 用户切换 `disabledTools` 开关 | 不触发 observe | 不变 | current tools 仍全量 | 不产生 diff |
| 用户改 `requireApproval`（服务器级） | `annotationRisk` 仍按 requireApproval=false 计算；不影响清单 diff | 不变 | 不变 | 不误报；UI 仍显示审批配置 |
| 用户重连失败 | 仅清 cachedTools，不 observe（旧 latest 保留供审查） | 保留 | 保留 | 维持上次状态 |
| 点击 Accept（confirm true） | baseline=latest | 更新 | 不变 | pending=false；不改任何工具/服务器配置 |
| Accept 无 confirm / 无快照 | 拒绝 | 不变 | 不变 | 错误码 |
| 删除服务器 | remove 记录 | 清空 | 清空 | 不再列出 pending |
| 存储损坏/未知版本 | 初始化空 + loadWarning | 空 | 空 | 下次成功连接重新建基线，不产生伪变更 |
| >256 工具 / 超长名/空名 | makeSnapshot 截断/过滤 | 截断后快照 | 同 | `truncated=true` 提示；diff 只对快照内容 |

**错误码**：`invalid-input`、`server-not-found`、`confirm-required`、`no-snapshot`、`write-failed`；桥失败统一格式。

### 3.4 UI 线框

```
┌─ Settings › MCP Servers ────────────────────────────────────────────────┐
│ [x] local-http   http://127.0.0.1:3000/mcp   ready · 12 tools          │
│                     ⚠ Tool Changes (3)…  [Edit…] [Logs…] [⟳] [🗑]      │
│ ┌─ MCP Tool Inventory — local-http ───────────────────────────────────┐ │
│ │ Baseline 2026-12-18 10:00 · Latest 2026-12-19 09:12 · 14 tools      │ │
│ │ ── Changes (3) ──────────────────────────────────────────────────── │ │
│ │ + newTool              added                                        │ │
│ │ ~ search               schema-changed · description-changed         │ │
│ │ ! writeThing           risk-changed: read-only → asks every time    │ │
│ │                                                [Risk increased]     │ │
│ │                                                                    │ │
│ │ [Refresh]              [Accept Current as Baseline…] [Close]        │ │
│ └────────────────────────────────────────────────────────────────────┘ │
└─────────────────────────────────────────────────────────────────────────┘
```

### 3.5 性能与安全预算

- 每个服务器快照最多 256 工具；只存名称+3 个摘要+注解/风险（单条 <300B，全部 <100KB/服务器）；`observe/diff` O(N) <5ms，后台连接回调切 MainActor；`DiskStore` 异步保存不阻塞 UI。
- 摘要计算对 schema/description 做 canonical/SHA-256；不保存/不返回完整 description/schema/权限 token/env/headers；不读 Keychain；不改变工具审批/启用；`accept` 需确认且只写基线。
- 每次成功刷新/连接调用 observe；去重相同摘要避免无意义写；损坏文件回退不崩；旧配置无键兼容。
- 错误不泄漏服务器令牌；日志只记 server name+计数；新端点不触发网络；测试用 loopback 假 MCP 服务，结束清理。

### 3.6 实现拆解与验收矩阵

- **Core**：`MCPToolInventoryCore.swift`（Foundation-only）进 SOURCES；harness 测 canonical digest 键序无关、7 类 diff/合并/风险方向、截断/重名/空名、File Codable 往返/兼容。
- **Store/Service**：`MCPToolInventoryStore.swift`；`MCPStore` 抽出统一 `observeTools` 调用点（HTTP/stdio connect、refreshTools、remove 清理）、`allTools(for:)`；`MCPToolInventoryService.swift` 桥字典。
- **UI**：`MCPServersSection` 按钮/徽标；`MCPToolInventorySheet.swift` + fixture；三语/AX。
- **桥/文档**：`AutomationServer.swift` 2 个 `ep(...)` + 路由；`docs/BRIDGE.md`；`docs/ARCHITECTURE-DECISIONS.md` MCP 清单审查边界（不改变审批/启用、不存全文）。
- **Harness（目标 ≥18）**：Core 全分支 + Store 状态转换（可用纯逻辑 helper 测）。
- **定向 E2E `mcp-tool-inventory`（目标 ≥16）**：脚本起本地假 MCP HTTP 服务（随机 loopback 端口，仅测试期间，收尾关闭）；`/mcp/add` 配置→等待连接→GET inventory 基线无变更；假服务切换工具表（新增/删除/schema/description/risk 注解变化）→ `/mcp/reconnect`→GET inventory 显示各类变更/riskIncreased；约 300ms 后无额外误报；用户 `/mcp/tools` 禁用不产生 diff；`/mcp/inventory/accept` 无 confirm 拒绝、confirm 后 pending 清零且工具仍禁用/审批配置不变；再变更→再审查；`/mcp/remove` 后 inventory 不含该服务器；快照 `mcptoolinventory`；清理假服务与配置。
- **回归**：`mcp-edit`、`mcp-catalog`、`mcp-oauth`、`mcp-reverse`、`tool-catalog`（按 `--list` 相关；不触真实外部 MCP/网络）。
- **DoD**：以上通过；无新工具名/eval 用例；无敏感字段落盘/返回；三语/AX/快照/文档完成。

### 3.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 工具列表格式变化导致虚假变更 | schema digest 规范化 JSON 键序/空白；description 规范化 trim；夹具验证等价 JSON 不报 |
| 变更审查被误解为自动安全决策 | 只存基线+提示；不自动改启用/审批/守卫；文档/文案明确；accept 需 confirm |
| 工具 description 提示注入/敏感文本持久化 | 只存 SHA-256 摘要，不存原文、不渲染服务器文本；桥只返回摘要变化标记；sentinel 测试 |
| 漏接某条 cachedTools 更新路径 | 第 0 天枚举 `MCPStore.swift` 所有 `cachedTools[...] =` 写入点，抽统一 setter/observe helper；单测/E2E 验证 connect+refreshTools+stdio；实现时静检 grep 所有写入 |
| 存储膨胀/损坏 | 256/服务器上限、名称限长、摘要固定长度；DiskStore 键损坏回退空+warning；删除 server 清记录 |
| 密钥泄漏 | Snapshot/Record 白名单字段；不读 authToken/token/keychain/env；E2E 哨兵 token 不进桥响应/文件 |

### 3.8 依赖与顺序

- 依赖既有 MCPStore/MCPClient/MCPToolRisk；无其它主题依赖；批次 B，独立 commit 与验证。

---

## 4. ③ 融合 F-11：DPP 适配包历史差异与回滚预检（M）

### 4.1 用户场景与现状依据

**用户场景**：DPP 适配包多次更新后，用户想回滚到旧版，但不知道旧版和当前版本到底差什么（hosts 扩大/缩小、pathPrefixes 变化、协议动作新增/移除、下载规则变化、opsVersion 变化等）。F-10 只提供历史列表与确认回滚，没有只读差异/风险预检。需要在不修改任何适配器/历史的前提下，查看当前↔选定历史版本（或两个历史版本之间）的结构化差异和风险标记，再决定是否走原有回滚流程。

**当前源码核实（2026-12-19）**：
- 适配包模型：`DPPAdapter`（`Features/Agent/PageProtocol/DPPAdapter.swift:8-72`）字段 `format/name/hosts/pathPrefixes/protocolBody/notes/sourceURL/installedAt/opsVersion/loginURL/verifiedAt/download/version/packageHash`；`DesireProtocol` 字段 `protocolVersion/profile/pageType/pages/auth/sections/ignore/views/signals/actions/events/context/contentMain/warnings/revisedAt`（`DesireProtocol.swift:17-55`）。
- F-10 历史：`DPPAdapterHistoryCore`（`DPPAdapterHistoryCore.swift:5-171`）schema/image/manifest/pruned；`DPPAdapterHistoryStore.history`/`restore`/`loadEntry`（`DPPAdapterHistoryStore.swift:88-220`）只读校验与回滚；`DPPAdapterStore.adapters`（`DPPAdapterStore.swift:19-21`）。
- 桥已有 `GET /dpp/adapters/history` 与 `POST /dpp/adapters/history/restore`（`AutomationServer.swift:1370-1371`，路由 `:3703,3708`），无 diff 端点；UI `DPPAdapterHistorySheet`（`DPPAdapterHistorySheet.swift:4-235`）列表仅 `Restore…` 按钮，无 Compare（MISSING）。
- 既有回归 `dpp-adapter-history`（20/20）、`dpp-adapter`、`dpp-adapter-health`、`dpp-adapter-signing`、`dpp-consistency`。

### 4.2 设计契约

**新增 `apps/macos/Desire/Features/Agent/PageProtocol/DPPAdapterHistoryDiffCore.swift`（Foundation-only，进 `tests/run.sh`）**
- 常量：`maxEntriesPerSection = 50`、`maxTotalEntries = 200`。
- 类型：
  - `struct NamedDiff: Equatable, Sendable { added: [String]; removed: [String]; changed: [String]; truncated: Bool }`（每集合排序；截断至 50 并置 truncated）。
  - `struct FieldChange: Equatable, Sendable { field: String; before: String; after: String }`（仅标量/哈希/短文本；value 截断 200 字）。
  - `struct RiskFlag: Equatable, Sendable { code: String; severity: String /* warning|info */; detail: String }`。
  - `struct Report: Equatable, Sendable { adapterName: String; base: String /* "current" 或 entryID */; targetID: String; baseLabel: String; targetLabel: String; metadata: [FieldChange]; hosts: NamedDiff; pathPrefixes: NamedDiff; protocolScalars: [FieldChange]; views: NamedDiff; pages: NamedDiff; sections: NamedDiff; signals: NamedDiff; events: NamedDiff; auth: NamedDiff; context: NamedDiff; actions: NamedDiff; ignore: NamedDiff; downloadChanged: Bool; downloadFields: [FieldChange]; riskFlags: [RiskFlag]; truncated: Bool }`。
- 纯比较函数 `static func diff(base: DPPAdapter, baseLabel: String, target: DPPAdapter, targetID: String, targetLabel: String) -> Report`：
  - `adapterName = target.name`；`metadata` 比较 `format/name/version/opsVersion/loginURL/notes/packageHash`（`sourceURL` 只输出 `sourceURL changed` 布尔？按 D4 不输出 query：加 `sourceURLChanged: Bool` 字段到 Report 或 metadata 只写 `sourceURL` 不展示原值；决定 Report 增加 `sourceURLChanged: Bool`）；忽略 `installedAt/verifiedAt/download`（download 单独）与 `protocolBody`（单列）；`notes` 比较时只存 `changed` 或截断摘要，避免长文本；简化 `metadata` value 用字符串化（nil→""；notes 截断 80/200）。
  - `hosts`/`pathPrefixes`/`ignore`：按字符串原值（hosts 大小写不敏感比较？保留原显示；按 lowercased key 比较更稳，但显示原值。定义按去空白原值精确匹配，大小写变化算 added+removed? 可能噪声；按原值即可，文档说明；测试固定小写）。
  - `protocolScalars`：`protocolVersion/profile/pageType/contentMain`（nil/值变化输出）；`views/pages/sections/signals/events/auth/context/actions`：
    * 字典集合（views/pages/sections/signals/auth/context/events）：keys 集合 added/removed；同名键比较规范 JSON（`JSONEncoder` `.sortedKeys` 或自定义 canonical）不同 → changed；
    * `actions` 是数组：以 `name` 为键（重复名按顺序? 现有协议按 name 唯一；若重复取最后一个/标记；按 name 建字典，比较同 name 的 canonical JSON；新增/删除/改变）。
    * `ignore` 用 NamedDiff（忽略数组按原值集合，changed 不适用）。
  - `downloadChanged`：比较 `download` 编码 canonical；`downloadFields` 比较 top-level keys（若 DownloadRules 字段可用 Codable/canonical；可将两个字典 JSON 顶层 keys 变化 added/removed 或 changed，字段名固定如 `allowedExtensions/subdirectory/sizeLimit` 按实现实际字段枚举；实现时读 `DPPAdapter+Download.swift` 确定字段名；至少 `downloadChanged` 必需）。
  - `riskFlags` 规则（确定性顺序）：`hosts-expanded` warning（hosts.added 非空）；`path-prefix-removed` warning（pathPrefixes.removed 非空 → 适配范围扩大）；`new-actions` warning（actions.added 非空）；`actions-changed` warning（actions.changed 非空）；`ignore-removed` warning（ignore.removed 非空）；`download-rules-changed` warning（downloadChanged）；`ops-version-changed` info（base.opsVersion != target.opsVersion）；`source-url-changed` info（sourceURLChanged）；`version-changed` info（version 变化）。无网络/执行。
  - 截断：所有 NamedDiff 每类上限 50；全部集合总条目（added+removed+changed 计数）>200 时按固定顺序填至 200 并置 `truncated=true`（简化：每类 50 上限已足够，总上限另在返回字典层统计；Core `Report.truncated` = 任一 NamedDiff.truncated || 总条目 > 200，超过 200 时截断后面的集合列表并置 true）。确定性排序：added/removed/changed 各自 sorted()。
  - `static func encodeJSON`? Service maps Report to bridge JSON.
- **Helper 读取快照**：`DPPAdapterHistoryStore` 新增 `static func snapshotAdapter(adapterName: String, entryID: String) -> (adapter: DPPAdapter?, errorCode: String?)` 或 `loadValidAdapter`：复用 loadEntry 校验（ID/manifest/bytes/hash/decode/valid）返回 `.success(DPPAdapter)` 或 `.failure("history-not-found"/"invalid-backup")`；不改 restore；历史文件只读。当前适配器从 `DPPAdapterStore.shared.adapters.first { $0.name == name }` 取；不存在 → `adapter-not-found`（若 base=current）；目标历史快照无效/缺失分别 `history-not-found` / `invalid-backup`；base 历史无效同样错误。
- **Service `DPPAdapterHistoryDiffService.swift`（`@MainActor enum`）**：
  - `diff(name: String, targetID: String, base: String? = nil) -> [String: Any]`：校验参数（name/targetID 非空、ID 合法；否则 `invalid-input`/`history-not-found`）；base nil 或 `"current"` → 当前适配器；否则读取 base 历史快照；调用 Core diff；返回 `{ok:true, name, base, targetID, baseLabel, targetLabel, metadata, hosts, pathPrefixes, protocol:{protocolScalars, views, pages, sections, signals, events, auth, context, actions, ignore}, download:{changed, fields}, riskFlags, sourceURLChanged, truncated}`。不修改 Store/历史/启用状态、不写盘、无网络。
- **桥**：`GET /dpp/adapters/history/diff?name=<adapter>&id=<historyEntryID>&base=<current|historyEntryID>`（`base` 可省略 = current）→ 上述 JSON；错误 `invalid-input`、`adapter-not-found`、`history-not-found`、`invalid-backup`。在 `AutomationServer.swift` 加 `ep(...)` + 路由；`docs/BRIDGE.md` 同步。
- **UI**：
  - `DPPAdapterHistorySheet` 每行在 Restore 旁增加 `Compare` 按钮（`accessibilityIdentifier("dpp.adapter.history.compare.\(id)")`），点击设置 `@State private var compareEntry: CompareRequest?` 弹 `DPPAdapterHistoryDiffSheet(adapterName:, targetID:, base: "current")`；可选 Base Picker 在 diff sheet 内提供 `Current` + 其他有效历史条目 ID（加载列表后）。
  - 新增 `DPPAdapterHistoryDiffSheet.swift`：标题 `Compare · <adapter>`；顶部 Base/Target Picker/标签、版本/时间（若可得）、刷新/关闭；风险标记区（warning 橙色/红，info 灰）；差异分区：Metadata、Hosts、Path Prefixes、Protocol scalars、Views、Pages、Sections、Signals、Events、Auth、Context、Actions、Ignore、Download；每区显示 `+ added`（绿）/`- removed`（红）/`~ changed`（灰）列表与 `truncated` 提示；无差异显示 `No differences.`；只读，无 Restore 按钮（回滚仍由历史 sheet Restore 入口执行）；错误内联；AX `dpp.adapter.history.diff.sheet`、`.row`、`.base`、`.target`；三语。
  - 离屏夹具 `DPPAdapterHistoryDiffFixtureView`（init 固定含 hosts added/pathPrefixes removed/actions added/views changed/download changed/risk flags 的 Report），注册快照 `dppadapterhistorydiff`。

### 4.3 状态机、真值表与错误码

| 情形 | 结果 |
|---|---|
| 当前适配器 vs 历史版本相同内容（忽略安装/验证时间） | report 各 diff 为空、riskFlags 空、truncated=false |
| 目标历史 hosts 新增 | `hosts.added` + `riskFlags` 含 `hosts-expanded` warning |
| 目标历史 pathPrefixes 删除/范围变大 | `pathPrefixes.removed` + `path-prefix-removed` warning |
| 目标历史新增/修改动作 | `actions.added/changed` + `new-actions`/`actions-changed` warning |
| target version/opsVersion 变化 | metadata field change + info flag `version-changed`/`ops-version-changed` |
| `sourceURL` query 变化 | `sourceURLChanged=true`，不输出 query 原文，info flag `source-url-changed` |
| `download` 规则变化 | `download.changed=true` + `download-rules-changed` warning + 实际字段变化 |
| 两个历史版本 base=historyID | baseLabel=该 ID，目标=另一 ID；当前适配器可不参与（且当前可不存在？base 为历史时不要求当前存在） |
| target ID 不存在/非法 | `history-not-found` / `invalid-input` |
| target 历史损坏/校验失败 | `invalid-backup`，不输出内容 |
| base=current 但当前适配器已删除 | `adapter-not-found` |
| base=history 且无效 | `history-not-found`/`invalid-backup` |
| 条目超过 50/200 | 对应区 `truncated=true`，输出有界 |
| 任意调用 | 只读；不改变适配器、历史、启用状态，不执行、不联网 |

**错误码**：`invalid-input`、`adapter-not-found`、`history-not-found`、`invalid-backup`。

### 4.4 UI 线框

```
┌─ Adapter History — Discourse ───────────────────────────────────────────┐
│ ▸ 2026-12-18 15:40 · update · v2 · 18 KB     [Compare] [Restore…]      │
│ ▸ 2026-12-18 14:05 · draft-replace · v1     [Compare] [Restore…]       │
│ ▸ 2026-12-18 12:10 · invalid (hash-mismatch)                           │
└─────────────────────────────────────────────────────────────────────────┘

┌─ Compare · Discourse ───────────────────────────────────────────────────┐
│ Base: [Current ▾]   Target: [backup-20261218-154000-1234abcd ▾]        │
│ ⚠ hosts-expanded   ⚠ new-actions   ⚠ download-rules-changed             │
│ ── Hosts ──────────────────────────────────────────────────────────────  │
│ + juejin.cn                                                            │
│ ── Path Prefixes ──────────────────────────────────────────────────────  │
│ − /entry/                                                              │
│ ── Actions ────────────────────────────────────────────────────────────  │
│ + followUser    ~ likePost                                              │
│ ── Download ──────────────────────────────────────────────────────────  │
│ changed · fields: allowedExtensions, sizeLimit                          │
│                                              [Refresh] [Close]          │
└─────────────────────────────────────────────────────────────────────────┘
```

### 4.5 性能与安全预算

- 适配包 JSON ≤2MB（既有上限），历史读取校验后解码一次；diff O(元素数)（≤ 常规包几百项）<50ms；输出集合各截 50/总 200 条。
- 纯本地只读；不执行协议/脚本/动作、不联网、不写适配器/历史/偏好；不触发 `dppAdaptersChanged`。
- `sourceURL` 不输出 query/fragment；`notes`/metadata 值截断；不返回无关文件/密钥；错误只含稳定 code/message。
- 无效/损坏条目安全失败，不崩；不改变 F-10 restore 的 confirm/pin/disable 语义。

### 4.6 实现拆解与验收矩阵

- **Core**：`DPPAdapterHistoryDiffCore.swift` 进 SOURCES；harness 测空差异/所有集合 added/removed/changed/忽略时间戳/风险 flags/截断/sourceURL 隐私/两历史比较。
- **Store/Service**：`DPPAdapterHistoryStore` 暴露只读有效快照读取 helper（不重写 restore）；`DPPAdapterHistoryDiffService.swift`；桥。
- **UI**：`DPPAdapterHistorySheet` Compare 按钮/状态；`DPPAdapterHistoryDiffSheet.swift` + fixture；三语/AX。
- **桥/文档**：`AutomationServer.swift` `ep(...)` + 路由；`docs/BRIDGE.md`；`docs/ARCHITECTURE-DECISIONS.md` F-11 边界；DPP 文档如需。
- **Harness（目标 ≥16）**。
- **定向 E2E `dpp-adapter-history-diff`（目标 ≥14）**：用 `/dpp/adapters/draft` 或 import 安装 v1 后覆盖为 v2（触发 F-10 历史快照），读 `/dpp/adapters/history` 取 id；`GET history/diff` 返回预期 hosts/actions/views/download/riskFlags 差异；无变更重编返回空 diff；无效/不存在 id 错误；base=另一历史 id 可比较两历史；调用前后 `/dpp/adapters`、history 列表及文件哈希不变；快照 `dppadapterhistorydiff`；清理测试适配器/历史（测试 adapter 删除）。
- **回归**：`dpp-adapter-history`、`dpp-adapter`、`dpp-adapter-health`、`dpp-adapter-signing`、`dpp-consistency`、`dpp-update-monitor`。
- **DoD**：通过；只读无副作用；错误码/三语/AX/快照/文档完成；不新增协议字段/工具名。

### 4.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 时间戳/来源字段造成“假差异” | 排除 installedAt/verifiedAt；sourceURL 只标 changed；夹具验证 |
| 差异误判被当作安全认证 | 文案/文档明确“只读差异提示，不是安全签名/平台验证”；回滚仍走 F-10 pin/confirm/默认禁用 |
| 大包/大量变更拖慢 UI | 单包既有 2MB 上限；集合/总条数截断；纯本地 |
| 敏感 URL/notes 泄漏 | sourceURL 不返回 query；metadata 值截断；桥只读本地授权请求；{ok:false} 不返回文件内容 |
| 误改历史/适配器 | Service 无写操作；E2E 校验文件与列表 hash 不变；不调用 restore/import/toggle |
| 读取损坏历史导致崩溃 | helper 复用 loadEntry 校验与解码错误处理，返回 `invalid-backup` |

### 4.8 依赖与顺序

- 依赖 F-10 历史格式/存储（已发）；无其它依赖；批次 C，独立提交。

---

## 5. ④ 自动化 W-12：定时任务运行历史导出与保留清理（M）

### 5.1 用户场景与现状依据

**用户场景**：无人值守任务运行记录最多保留 100 条，重启/长期使用会滚掉旧记录；用户想归档一段时间/某个任务的成败、token 用量和错误，或清理 90 天前的旧运行历史以减小历史噪音。现在运行历史 Sheet 只能看每任务最近 20 条、展开提示词、查看 Trace 或重放，没有导出/清理；且导出的提示词/输出可能包含敏感信息，不能默认全量泄漏。需要导出 JSON（默认最小元数据、内容可选脱敏截断）并支持安全的清理预览/确认（永不删正在运行/未结束/排队记录，不碰任务定义与调度）。

**当前源码核实（2026-12-19）**：
- `AgentScheduler.RunRecord` 字段（`Features/Agent/AgentScheduler.swift:728-757`：id/taskName/firedAt/finishedAt/status/success/error/attempts/prompt/output/catchUp/scheduledFor/promptTokens/completionTokens/model/context/origin/traceID）；`@Published private(set) var runs`（`:759`）；`recordRun` 插入/上限 `maxRuns=100`（`:809-823`）；启动加载 `runsKey="agent-task-runs"`（`:1118`）；`seedRun` 供 E2E（`:964-973`）。
- 现有运行历史 UI：`AgentTasksView.swift` 私有 `AgentTaskRunsSheet`（`:1454-1523`）每任务 `prefix(20)`、展开 prompt、Trace、重放（重放走 `rerun` 既有 60s 冷却/任务状态检查）；无导出/清理。
- 纯逻辑/脱敏：`TaskRunHistoryCore`（`TaskRunHistoryCore.swift:5-62`，失败分类/重放计划）；`JobLogRedactor.redact`（`Features/Jobs/JobLogRedactor.swift:8-21`，Authorization/password/api_key/token/sk-/ghp_/xox 脱敏）；`SecretRedactor`（`Features/Agent/SecretRedactor.swift:47-79`，形态与已知 key 屏蔽；本项不读 Keychain）。
- 桥：`GET /agent/tasks/runs`（`AutomationServer.swift:1133,8195`，limit max 100，返回字段含 prompt/output/context）；`POST /agent/tasks/runs/seed`（`:1132,8167`）；`POST /agent/tasks/rerun`（`:1134,8221`）；**无**导出/清理端点，无清理方法（MISSING）。
- 回归已有 `task-run-history`、`task-spend`、`task-forecast`、`task-dag`、`task-triggers`、`task-conditions`。

### 5.2 设计契约

**新增 `apps/macos/Desire/Features/Agent/TaskRunArchiveCore.swift`（Foundation-only，进 `tests/run.sh`）**
- 常量：`schemaVersion = 1`、`schemaName = "desire-task-runs/1"`、`maxErrorChars = 500`、`maxContentChars = 4000`、`terminalStatuses = ["delivered","success","failed","missed"]`、`maxCleanupItems = 100`。
- 类型：
  - `struct RunSnapshot: Codable, Equatable, Sendable { id: String; taskName: String; firedAt: Date; finishedAt: Date?; status: String; success: Bool?; error: String?; attempts: Int; prompt: String?; output: String?; catchUp: Bool?; scheduledFor: Date?; promptTokens: Int?; completionTokens: Int?; model: String?; context: String?; origin: String?; traceID: String? }`。
  - `struct ExportFilter: Equatable, Sendable { taskName: String?; status: String?; from: Date?; to: Date?; includeContent: Bool = false; limit: Int? }`。
  - `struct ExportPayload: Equatable, Sendable { schema: String; exportedAt: Date; includeContent: Bool; filters: [String: String]; count: Int; runs: [[String: Any]]? }` → 为便于 harness/帧编码，定义 `struct ExportedRun: Codable, Equatable, Sendable` 白名单字段（可选值用 encodeIfPresent 省略/按明确方式）；顶层 `struct ExportFile: Codable { schema, exportedAt, appVersion: String?, includeContent, filters: Filters, count, runs:[ExportedRun] }`，`Filters: Codable { name?, status?, from?, to? }`。`ExportedRun` 字段：`id, taskName, firedAt, finishedAt?, status, success?, error?, attempts, catchUp?, scheduledFor?, promptTokens?, completionTokens?, model?, origin?, traceID?, prompt?, context?, output?, contentTruncated?`。日期用 ISO8601 字符串（在编码字典层转换或 `ExportedRun` 存 String 日期；为纯逻辑确定性，`ExportedRun` 用 `Date` 并让 Service 用 ISO8601 encoder? JSONEncoder `.iso8601` 可用；Core 提供 `makeExportFile` 返回结构 + `encode(_:) -> Data` 用 JSONEncoder dateEncodingStrategy .iso8601 + `.sortedKeys` + prettyPrinted? prettyPrinted not sorted? Apple supports both; use `.sortedKeys` + `.prettyPrinted`; 测试 decode 断言）。`filters` 的日期也 ISO 字符串 or epoch? 保持 `name/status/from/to` 字符串 ISO。
  - `static func filter(_ runs: [RunSnapshot], filter: ExportFilter) -> [RunSnapshot]`：taskName trim 大小写不敏感精确；status raw 精确/大小写不敏感？统一小写匹配；from/to 包含边界（`firedAt >= from`, `<= to`）；保持输入顺序（newest first）；limit 1...100 截断。
  - `static func makeExportFile(runs: [RunSnapshot], filter: ExportFilter, now: Date = Date(), appVersion: String? = nil) -> ExportFile?`：先 filter；空结果返回 nil（Service → `no-runs`）；对每行：error = `truncate(redact(error), 500)`；若 `includeContent`：prompt/context/output 各自 `truncate(redact(...), 4000)`，任一条超长则 `contentTruncated=true`（可选字段）；否则三字段为 nil 且不出现在 JSON；`redact` 使用 `JobLogRedactor.redact` 并补充 Bearer/private-key 形态（或复用 `SecretRedactor.redact(text, knownKeys:[])` 但 Core 需 Foundation-only；实现时把 `JobLogRedactor` 纳入 SOURCES 或把脱敏规则集中在 Core 并调用 JobLogRedactor；不读 Keychain）；`count = runs.count`。
  - `enum CleanupError: String, Error { case invalidInput = "invalid-input", emptyPolicy = "empty-policy" }`；`struct CleanupPolicy: Equatable, Sendable { taskName: String?; olderThanDays: Int?; status: String?; keepLatestPerTask: Int = 1 }`；`static func validate(_ policy: CleanupPolicy) -> CleanupError?`：`taskName` 可选 trim；`olderThanDays` 若非 nil 必须 1...3650；`status` 若非 nil 必须非空且在已知状态集合（`delivered/queued/missed/success/failed/prompt?` 实际 statuses；允许任意非空? 定义允许 `delivered/success/failed/missed/queued`，其它 `invalid-input`）；`keepLatestPerTask` 1...10；至少一个过滤条件（taskName/olderThanDays/status 任一非 nil；否则 `empty-policy`）。
  - `struct CleanupPlan: Equatable, Sendable { eligibleIDs: [String]; removed: [ExportedRunSummary?] -> 简化为 [(id,taskName,status,firedAt)]; removedCount; remainingCount; protectedCount; keptLatestCount; }`（用 Codable struct `CleanupCandidate { id, taskName, status, firedAt }`）；`static func cleanupPlan(_ runs: [RunSnapshot], policy: CleanupPolicy, now: Date = Date()) -> CleanupPlan`：
    * 先验证（调用方已 validate；纯函数仍返回 plan，policy 无效由 Service 先拦截）。
    * 候选基础：`finishedAt != nil && terminalStatuses.contains(status)`；`status` 过滤可选；`taskName` 可选大小写不敏感；`olderThanDays`：`firedAt < now.addingTimeInterval(-Double(days) * 86_400)`；注意 `scheduledFor`/finishedAt 不参与日期判定。
    * 每任务按 firedAt 降序、id 排序：前 `keepLatestPerTask` 个候选（或所有运行？用匹配候选中的最新 N 个）保护，不计入删除并计入 `keptLatestCount`；其余候选为 eligibleIDs；`protectedCount` = 总运行中不满足基础条件（未结束/非终态/不匹配过滤）的数量？定义 `protectedCount` = 因未结束/非终态/不匹配过滤而不在候选的数量；`remainingCount = runs.count - removedCount`。
    * 返回按 firedAt 升序或原顺序确定排序。
  - `static func applyCleanup(_ runs: [RunSnapshot], ids: Set<String>) -> [RunSnapshot]`? Service 用 `AgentScheduler.removeRuns(ids:)`；Core 提供 `remainingRuns` 过滤测试。
- **Service `TaskRunArchiveService.swift`（`@MainActor enum`）**：
  - `runsSnapshot()` 从 `AgentScheduler.shared.runs` 映射成 Core `RunSnapshot`（日期/字段复制；不读 Keychain）。
  - `export(path raw: String, filter: ExportFilter, overwrite: Bool) -> [String: Any]`：
    * 规范化路径（`invalid-input` 空/NUL）；URL standard; 若已存在：目录/符号链接 → `invalid-input`? use `invalid-input` or `output-exists`? 定义 `invalid-input` for bad path, `output-exists` exists file and !overwrite; if overwrite && directory/symlink reject `invalid-input`; parent directory must exist `invalid-input`.
    * 构造 ExportFile；无匹配 → `no-runs`；序列化 `Data`（pretty+sortedKeys, ISO8601, ≤~2MB）；写临时同目录文件后原子替换/移入（`Data.write(options:.atomic)` 即可；失败 `write-failed`）；成功返回 `{ok:true, path, count, bytes, includeContent, exportedAt}`；不修改 runs/tasks。
  - `cleanupPreview(policy) -> [String: Any]`：validate；映射 runs；plan；返回 `{ok:true, removedCount, remainingCount, protectedCount, keptLatestCount, candidates:[{id,taskName,status,firedAt,firedAtISO}], policy}`；只读。
  - `cleanup(policy, confirm) -> [String: Any]`：confirm true；validate；plan 基于当前 runs 重算；若 eligible 空返回 `{ok:true, removed:0, remaining:runs.count, ...}`；调用 `AgentScheduler.shared.removeRuns(ids:)`（新增 `@discardableResult func removeRunRecords(ids: Set<UUID>) -> Int`：只移除 `runs` 中 id 且仍满足? Service 传入的 ids 均来自刚计算的 plan；为防竞态在 MainActor 下无并发；移除后 `saveRuns()` 一次；不动 tasks/active runs）→ 返回 `{ok:true, removed, removedIDs:[...], remaining, keptLatest, ...}`；失败 `write-failed`? DiskStore save 异步无返回值，返回 ok 并更新内存；若需要可记录。清理只影响 `runs`，不改任务。
  - `AgentScheduler` 新增只读辅助 `func runRecordSnapshots()`? Service 直接读 `runs`（同 MainActor）即可；`removeRunRecords(ids:)`。
  - 注意：`AgentScheduler.runs` 上限 100，导出最多 100 条；不存在分页/导出全历史 beyond current store（文档说明只能导出当前保留历史；旧已滚掉记录不能恢复）。
- **桥（`AutomationServer.swift` + `docs/BRIDGE.md`）**：
  - `POST /agent/tasks/runs/export` `{path:string, name?:string, status?:string, from?:ISO8601, to?:ISO8601, includeContent?:false, overwrite?:false}` → `{ok:true, path, count, bytes, includeContent, exportedAt}`；错误 `invalid-input`、`no-runs`、`output-exists`、`write-failed`。
  - `POST /agent/tasks/runs/cleanup/preview` `{name?:string, olderThanDays?:int 1-3650, status?:string, keepLatestPerTask?:int 1-10}` → `{ok:true, removedCount, remainingCount, protectedCount, keptLatestCount, candidates:[...], policy}`；错误 `invalid-input`、`empty-policy`。
  - `POST /agent/tasks/runs/cleanup` 同参数 + `confirm:true` → `{ok:true, removed, removedIDs, remaining, keptLatest, protectedCount}`；错误 `confirm-required`、`invalid-input`、`empty-policy`。
  - 日期解析 ISO8601 支持带/不带小数秒；非法 `invalid-input`；不新增 Agent 工具名；旧 `/agent/tasks/runs`/seed/rerun 不变。
- **UI**：
  - `AgentTaskRunsSheet` 底部（现有 sheet 内）增加 `Export History…`、`Clean Up…` 按钮（`accessibilityIdentifier`: `task.runs.export`、`task.runs.cleanup`）。Export 使用新小面板/直接 NSSavePanel + `includeContent` Toggle（默认 off，警告文案“prompts/outputs may contain sensitive data; redacted and truncated”）；保存面板确认后调用 Service（写失败/已存在提示；overwrite 用面板确认过则 true）。
  - 新增 `TaskRunCleanupSheet.swift`：策略行 `Older than [30/90/180 days ▾]`、`Keep latest [1/3/5 ▾]`、可勾选 `Only this task`（默认当前 task.name 传入？用户从任务运行 Sheet 打开默认该任务；提供 Toggle “All tasks” 可清全部，默认保留当前任务过滤更安全；明确显示过滤）；调用 preview 显示 `Will remove N runs · keep latest M · protected K · remaining R` 与候选列表（时间/任务/状态）；按钮 `Remove N Runs…` 弹确认 alert（说明仅删运行历史，不影响任务配置/预算派生数据；建议先导出），确认调用 cleanup 并刷新 Sheet/主视图；错误内联。AX ids。
  - 离屏夹具 `TaskRunArchiveFixtureView`（init 固定 cleanup preview 列表 + export 摘要）注册 `taskrunarchive`；三语/AX/本地化。
  - `AgentTasksView` 主列表不需要改布局；运行 Sheet 按钮即可发现。

### 5.3 状态机、真值表与错误码

| 场景 | 判定 | 结果 |
|---|---|---|
| 默认导出（includeContent=false） | 白名单 | JSON 仅元数据；`prompt/context/output` 键缺席；`error` 脱敏截 500 |
| includeContent=true 长文本/含哨兵 token | redact + 4000 截断 | 文本脱敏、`contentTruncated=true`；原 runs 未变 |
| 过滤 name/status/from/to 无匹配 | filter 结果空 | `no-runs`，不写文件 |
| 输出路径已存在且 overwrite=false | 文件存在 | `output-exists`，不覆盖；overwrite=true 原子替换普通文件 |
| 输出路径目录/符号链接/父目录不存在 | 路径校验 | `invalid-input`/`write-failed`（约定：目录/父目录不存在 `invalid-input`） |
| 清理策略全空 | 无 name/olderThanDays/status | `empty-policy`，零修改 |
| `finishedAt == nil`（运行中/未知） | 非候选 | 永不在 removedIDs，计入 protectedCount |
| status=`queued` | 非 terminalStatuses | 永不删（即使 finishedAt 非 nil） |
| 运行成功/失败/错过且超龄 | 候选，除每任务最新 keepLatest 外 | 进入删除；应用后 runs 移除并 `saveRuns` |
| 每任务最近 1 条命中了过滤 | keepLatestPerTask=1 | 保留该条并标 keptLatestCount，不删 |
| 清理应用无 confirm | 校验 | `confirm-required`，零修改 |
| 清理应用后 | 只动 `agent-task-runs` | `/agent/tasks/runs` 数量减少；task 定义/预算/启用/trace 不变；导出文件/任务配置不动 |

**错误码**：`invalid-input`、`no-runs`、`output-exists`、`write-failed`、`empty-policy`、`confirm-required`。

### 5.4 UI 线框

```
┌─ Run history · nightly ─────────────────────────────────────────────────┐
│ [!] failed · 2026-12-18 02:00 · schedule … [prompt] [Trace] [Replay]    │
│ ...                                                               [Done]│
│ [Export History…] [Clean Up…]                                          │
└─────────────────────────────────────────────────────────────────────────┘

┌─ Clean Up Run History ──────────────────────────────────────────────────┐
│ Scope: [ ] All tasks   (default: nightly only)                          │
│ Remove runs older than [90 days ▾] · Keep latest [1 ▾] per task         │
│ Preview: Will remove 2 runs · keep latest 1 · protected 0 · remaining 3 │
│ ┌ 2026-10-01 02:00 · nightly · success                                   │
│ ┌ 2026-10-02 02:00 · nightly · failed                                    │
│                                                                         │
│ ⚠ Removes run history only. Task settings, budgets and chains stay.    │
│                                   [Remove 2 Runs…] [Refresh] [Close]    │
└─────────────────────────────────────────────────────────────────────────┘
```

### 5.5 性能与安全预算

- runs ≤100（Store 上限）；导出/筛选/清理 plan O(N log N)（按任务分组排序）<5ms；导出输出 ≤ 100 × (元数据 + 可选 3×4000 字符) ≈ 1–2MB；`Data.write(.atomic)` 不阻塞主线程（可放后台/异步，但 2MB 很快；Service可异步）；不读 Keychain/不联网。
- 隐私：默认不含 prompt/context/output；includeContent 显式用户勾选，先脱敏（`JobLogRedactor`+形态规则）再截断，仅写入用户选定路径；桥响应不返回内容原文；错误/日志不打印内容；测试用哨兵 `sk-…`/Authorization 断言不出现。
- 清理只动内存 runs 与 `agent-task-runs`，不碰 tasks/链/预算配置/通知；keepLatest 保护 + terminal/finishedAt 双重白名单 + confirm + preview；派生 spend/audit 变化在 UI 明确提示；源导出文件不被清理影响。
- 输出路径安全：展开 ~、去 NUL、目录/符号链接拒绝；默认不覆盖；原子写；失败不落半文件。

### 5.6 实现拆解与验收矩阵

- **Core**：`TaskRunArchiveCore.swift`（Foundation-only；依赖 `JobLogRedactor` 需将其加入 harness SOURCES 或复制脱敏正则；优先新增参数/调用现有 Foundation-only 文件并加入 `tests/run.sh`）进 SOURCES；harness 测过滤/白名单字段/默认无内容/脱敏截断/编码 JSON schema/清理策略校验/候选白名单/keepLatest/空策略/顺序。
- **Service/Store**：`TaskRunArchiveService.swift`；`AgentScheduler.removeRunRecords(ids:)`；桥 3 端点。
- **UI**：`AgentTaskRunsSheet` 导出/清理按钮 + 导出保存/选项 + `TaskRunCleanupSheet.swift` + fixture；三语/AX；`tests/targeted.json` 新 area；快照 `taskrunarchive`。
- **文档**：`AutomationServer.swift` `ep(...)` + 路由；`docs/BRIDGE.md`；`docs/ARCHITECTURE-DECISIONS.md` 运行历史导出/清理边界；AGENT-HISTORY 收口。
- **Harness（目标 ≥18）**。
- **定向 E2E `task-run-archive`（目标 ≥16）**：封闭实例；`/agent/tasks/runs/seed` 建不同 task/status/at（含成功/失败/queued）→ 导出默认：文件存在/schema/字段白名单、prompt/context/output 缺失、error 已脱敏截断、过滤 count；includeContent=true：哨兵 token 被 `[redacted]`、长文本截断标记；输出已存在拒绝/overwrite 成功；cleanup/preview 显示候选/keepLatest/protected 且 `/agent/tasks/runs` 不变；cleanup 无 confirm 拒绝；confirm 后旧终态删除、queued/最新保留、`/agent/tasks` 任务定义不变；导出/清理后重读 run 列表一致；快照 `taskrunarchive`；清理测试 seed runs/task/文件。
- **回归**：`task-run-history`、`task-spend`、`task-forecast`、`task-dag`、`task-triggers`、`task-conditions`。
- **DoD**：通过；无新工具名/不改调度/预算；哨兵不泄漏；三语/AX/快照/文档齐全。

### 5.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 导出默认泄漏提示词/输出/API Key | 默认 metadata-only；includeContent 显式 opt-in；脱敏+截断；E2E 哨兵值断言；不读 Keychain |
| 清理误删运行中/排队/最新记录 | 仅 terminalStatuses && finishedAt != nil；keepLatestPerTask 默认 1（1–10）；preview + confirm；E2E 断言 queued/最新保留 |
| 清理后成本/审计数字变化被误解 | UI 文案与文档明确“派生统计来自 runs”；建议先导出；不修改预算/任务配置 |
| 导出文件写入失败/覆盖用户文件 | 路径校验、默认 output-exists、原子写、失败不落半成品；overwrite 仅显式 |
| 日期/时区过滤边界错误 | ISO8601 解析、from/to 包含边界；测试固定 UTC 日期；`olderThanDays` 按 seconds 与 firedAt |
| 清理与调度并发修改 runs | MainActor 串行：Service 在 MainActor 读 plan 并直接调用 removeRunRecords；重算 plan；不异步拆分突变 |
| 旧 run 数据/缺少字段 | `RunSnapshot` 逐字段可选映射；Core 只使用存在字段；旧 `runs` 解码既有 Optional；不改 `agent-task-runs` 结构 |

### 5.8 依赖与顺序

- 依赖既有 `AgentScheduler.runs`/`TaskRunHistoryCore`/`JobLogRedactor`；无其它条目依赖；批次 C，独立提交与回归（不启真实模型回合；只用 seed/假数据）。

---

## 6. ⑤ VideoPro V-12：LUT 体检与缺失 LUT 重链（M–L）

### 6.1 用户场景与现状依据

**用户场景**：VideoPro 工程引用了受管目录或外部路径的 `.cube` LUT；素材/工程搬到另一台机器或清理 `VideoProLUTs` 后，某些 LUT 文件丢失或损坏。当前渲染在 `gradedLayer` 里读取 LUT 失败只写日志、按无 LUT 渲染，用户看到调色突然变平却不知道哪个片段的哪条 LUT 失效，逐条片段重新选择 LUT 也很麻烦。需要工程级 LUT 体检（正常/缺失/不可读/无效+引用片段数），支持选文件夹批量匹配同名候选并一次性重链到受管 LUT 目录（一步 undo），或显式清除失效引用。

**当前源码核实（2026-12-19）**：
- LUT 解析/缓存/受管导入：`ColorGrading.loadLUT(path:)` 缓存读取（`Features/VideoPro/ColorGrading.swift:182-216`，失败抛错）；`ColorGrading.importLUT(from:)`（`:218-232`）复制到 `StorageRoot/VideoProLUTs`，命名为 `8 位内容哈希前缀-原文件名`，已在目录内直接返回；`ColorGrading.apply` 消费 LUT（`:16+`）。
- 调色模型/编辑：`TimelineCore.ColorGrade.lutPath/lutIntensity`（`TimelineCore.swift:1894-1941`）；`VideoEditorStore.exportLUT`（`:1006-1064`）、`applyLUTToClips(ids:path:)`（`:1069-1116`，校验/导入/一次 `commit` 一步 undo）、`importColorLUT(from:on:)`（`:1118-1127`）、`removeColorLUT`（`:1129-1134`）；`gradedLayer` 读取失败只打日志并按 `lut=nil` 渲染（`:2660-2675`）。
- UI：`MultiTrackEditorView` 调色检查器（`:3103-3250`）有 `Choose LUT…`/`Remove LUT`/`Export LUT…`/`Apply LUT to All Clips`，无状态/健康检查/批量修复；`VideoProjectPackCore` 已收集 `grade.lutPath` 打包/打开映射（`VideoProjectPackCore.swift:131-132,248-252`）。
- 缺口（MISSING）：无工程级 LUT 存在性/有效性报告、无缺失 LUT 选目录批量匹配重链、无显式清除失效引用；正常播放/导出仍保持原行为不静默改语义。

### 6.2 设计契约

**新增 `apps/macos/Desire/Features/VideoPro/VideoLUTHealthCore.swift`（Foundation-only，进 `tests/run.sh`）**
- 常量：`maxRefs = 256`、`maxScanFiles = 3000`、`maxScanDepth = 4`、`maxAmbiguous = 8`；状态 `enum Status: String { case ok, missing, unreadable, invalid }`。
- 类型：
  - `struct Reference: Equatable, Sendable { pathKey: String /* 标准化后的路径（展开~、standardizedFileURL.path） */; rawPath: String; clipIDs: [UUID]; clipCount: Int }`。
  - `struct HealthEntry: Equatable, Sendable { pathKey, rawPath, clipIDs, clipCount, status, errorCode: String?, title: String?, dimension: Int? }`；`errorCode`: `missing-file` / `unreadable` / `invalid-cube`。
  - `struct HealthSummary: Equatable, Sendable { total: Int; ok: Int; missing: Int; invalid: Int; unreadable: Int; affectedClips: Int; truncated: Bool }`。
  - `struct Candidate: Equatable, Sendable { path: String; name: String; title: String?; dimension: Int?; error: String? }`。
  - `enum MatchState: String { case matched, ambiguous, missing, invalid }`；`struct RelinkItem { pathKey, rawPath, clipCount, state, candidate: Candidate?, candidates: [Candidate], reason: String? }`。
- 纯函数：
  - `static func normalizePath(_ raw: String) -> String?`（空/NUL → nil；展开 ~ 后 standardized path）。
  - `static func logicalName(for basename: String) -> String`：若 basename 匹配 `^[0-9a-fA-F]{8}-` 且剩余非空（且剩余包含 `.` 或小写结尾 `.cube`）则返回去掉前缀的剩余部分；否则原样。用于匹配受管导入的 `hash8-original.cube` 到候选 `original.cube`。
  - `static func references(from clips: [(id: UUID, lutPath: String)]) -> [Reference]`：过滤空/仅空白路径，按 `normalizePath` 归并（无法标准化则 trim 原串作为 key），clipIDs 去重排序，取首条 rawPath，按 pathKey 排序；最多 256（超出 `truncated` 由 Service 标记/丢弃后续并报告）。
  - `static func matchCandidates(for ref: Reference, candidates: [Candidate]) -> (MatchState, Candidate?, [Candidate], String?)`：候选池中 `name.lowercased()` 等于原 basename 小写或 `logicalName(原 basename)` 小写且候选 `error == nil`（解析成功）者；无名称匹配 → `missing`；有名称匹配但全部 `error != nil` → `invalid` reason `candidate-invalid`；唯一有效 → `matched`；≥2 有效 → `ambiguous`（候选按 path 排序，最多 8）；若存在不健康候选和有效候选同时出现，只把有效候选作为 matched/ambiguous，忽略坏候选？定义：过滤 `error == nil`；若 0 有效但存在同名 → invalid；若多个有效 ambiguous。候选可按 `dimension` 与旧引用已知维度过滤？旧引用无解析结果无法知维度；匹配仅名称，匹配后由用户确认/应用校验；如果一个目录里同名多个维度，ambig 让用户选。`RelinkItem.reason` 描述 `logical-name-match` 等。
  - `static func validateMappings(_ mappings: [(fromPath: String, newPath: String)]) -> Result<Void, PlanError>`：非空、≤256、fromPath normalize 唯一、newPath normalize 唯一? 同一 newPath 映射多个 fromPath 是否允许？D6 未禁止；允许同一 newPath 给多个旧引用（用户可能想统一），但 `mapping-conflict` 若同一 fromPath 重复或 newPath 为空；定义 `mapping-conflict` 仅重复 fromPath；同 newPath 去重 import 并复用到多旧引用。newPath 规范化后可相同。
  - `static func clearPathSet(invalid: [String], references: [Reference], targets: [String]) -> Result<Set<String>, PlanError>` 校验 selected targets 均存在于 refs 且非 ok（由 Service 用 health 状态判断；Core 仅纯映射）。
- `VideoLUTHealthService.swift`（`@MainActor enum`）：
  - 目标编辑器解析复用 VideoPro 现有 pattern（`VideoEditorStore` active targeted by `session`/`file`；参考 `VideoProCommands.swift` / V-11 service 的 target 解析 helper；错误 `no-session`/`session-not-found` 按既有桥约定）。
  - `health(session:file:) -> [String: Any]`：取 store 的 project 所有 clips（`allVideoClipIDs` 或遍历 `store.project.tracks`），收集 `clip.colorGrade?.lutPath` 非空；Core refs；对每个唯一 ref 在后台（非主线程）检查：
    * 文件不存在 → `missing`/`missing-file`；
    * 存在但目录/符号链接/非 regular/不可读（FileHandle 打开失败）→ `unreadable`/`unreadable`；
    * 普通可读：调用 `ColorGrading.loadLUT(path:)`（解析成功拿到 title/dimension → `ok`；失败 → `invalid`/`invalid-cube`）。
    返回 `{ok:true, summary, entries:[{path, pathKey, clipIDs, clipCount, status, errorCode?, title?, dimension?}]}`；只读、无写、无网络；≤256 引用；每项分析在后台，UI 不卡。
  - `preview(folder raw, session?, file?) async -> [String: Any]`：
    * 校验目录（`invalid-input`/`folder-not-found`/`not-directory`）；先做 health 得到非 `ok` refs（`missing/invalid/unreadable`；若全 ok 返回空 items summary）；
    * 后台枚举文件夹（深度≤4、≤3000 普通文件、跳过隐藏/符号链接/目录），收集 `.cube` 文件并对每个解析（`ColorGrading.loadLUT`）得到 `Candidate(path,name,title,dimension,error)`；同名逻辑匹配仅针对非 ok refs；每项输出 `{path,pathKey,clipIDs,clipCount,state,candidate?,candidates?,reason?}`；不写任何文件/状态；`summary` 计数。
    * 解析大量候选可能耗时；限制 3000 文件且仅 `.cube`；后台任务可取消（若 UI 关闭/重复请求）并设置截断标记。
  - `apply(mappings: [(fromPath: String, newPath: String)], session?, file:) async -> [String: Any]`：
    * 校验目标 editor；`validateMappings`；先读 health（或 ref 集合）：每个 `fromPath` 必须存在且状态非 `ok`（`lut-not-found` 若不存在 / `lut-ok` 若健康）；规范化 `newPath`；对每个唯一 newPath 校验文件存在、普通、可读、非符号链接、`.cube`、`ColorGrading.loadLUT` 成功（`candidate-missing` / `candidate-invalid`）；**全部校验通过后**，对每个唯一 newPath 调 `ColorGrading.importLUT(from:)`（仅复制到受管目录；原文件不动）并再次 `loadLUT` 校验；得到 `[oldPathKey: managedPath]`；
    * 若 import 期间失败（极少）清理本次新建且未被引用的受管文件? 记录 `apply-failed`，不 commit；可跟踪导入前是否已存在，失败时尝试移除新建副本（不删已有）；文档/测试验证源文件不变；
    * 调用 `VideoEditorStore.applyLUTRelinks(mappingByOldPath: [String: String])`（新增）更新项目：对每个 clip 的 `colorGrade.lutPath` 非空，用 `normalizePath` 查映射，若命中则替换为受管路径（保留 `lutIntensity` 及其他字段，`preset` 等不变）；一次复制 project、修改、`commit(updated)`（既有一步 undo/草稿保存）；返回 `{ok:true, applied:[{fromPath,newPath: managedPath, clipsUpdated, title, dimension}], updatedClips, summaryAfter}`。若没有任何 clip 匹配（并发变化）→ `lut-not-found` 不 commit；失败不部分写。一个 mapping 对应多个旧引用时复用 managed 路径；`updatedClips` 按受影响 clip 去重计数。
    * `fromPath` 显示原路径字符串；匹配用 `normalizePath`。
  - `clear(paths:[String], confirm:Bool, session?, file:) -> [String: Any]`：confirm 必须 true；目标 editor；对每个 path 规范化，必须存在于 refs 且当前非 `ok`（不存在 `lut-not-found`；健康 `lut-ok`）；调用新 Store 方法 `clearLUTPaths(Set<String>)`：对命中 clips 设置 `grade.lutPath = ""`、`grade.lutIntensity = 1`，保留其他调色字段（`ColorGrade.normalize` 结果），一次 `commit` 一步 undo；不删除任何文件；返回 `{ok:true, cleared:[pathKey], updatedClips, summaryAfter}`；若 paths 为空 `invalid-input`。
  - `VideoEditorStore` 新增 `applyLUTRelinks(mappingByOldPath:) -> Int`、`clearLUTPaths(_ pathKeys:) -> Int`（都 `commit(updated)` 一次；参考 `applyLUTToClips`/`removeColorLUT` 保留其他字段）。若 `ColorGrading.loadLUT` 的缓存锁在后台调用安全（已有 NSLock/`nonisolated(unsafe)` 缓存，需第 0 天验证并发访问无数据竞争；必要时把解析放 MainActor 或加锁安全封装，不改变缓存语义）。
- **桥（`AutomationServer.swift` + `docs/BRIDGE.md`）**：
  - `GET /video/project/luts/health?session=&file=` → `{ok:true, summary, entries}`；错误 `no-session`/`session-not-found`/`invalid-input`。
  - `POST /video/project/luts/relink/preview {folder, session?, file?}` → `{ok:true, folder, items, summary}`；错误 `invalid-input`、`folder-not-found`、`not-directory`、`no-session`、`session-not-found`。
  - `POST /video/project/luts/relink/apply {mappings:[{fromPath,newPath}], session?, file?}` → `{ok:true, applied, updatedClips, summaryAfter}`；错误 `invalid-input`、`mapping-conflict`、`lut-not-found`、`lut-ok`、`candidate-missing`、`candidate-invalid`、`apply-failed`、`no-session`。
  - `POST /video/project/luts/clear {paths:[string], confirm:true, session?, file?}` → `{ok:true, cleared, updatedClips, summaryAfter}`；错误 `invalid-input`、`confirm-required`、`lut-not-found`、`lut-ok`、`no-session`。
  - 端点复用 `/video/edit` 既有 targeting 参数与错误习惯；不新增 Agent 工具名（`videoEdit` 动作列表不变）。
- **UI**：
  - `MultiTrackEditorView` 调色检查器 LUT 区（`:3207-3250` 附近）：
    * 当前片段 `clip.colorGrade.lutPath` 非空且健康状态非 ok 时显示红/橙提示 `LUT missing/invalid`（可经共享 health 结果或单路径检测；为避免渲染/主线程 IO，打开面板/工程变更后异步体检并缓存 `@State`）；提供按钮 `Project LUT Health…`（AX `video.lut.health`）打开 Sheet；`Apply LUT to All Clips` 等既有按钮不变。
  - 新增 `VideoLUTHealthSheet.swift`：
    * 顶部摘要 `N LUTs · OK A · Missing B · Invalid C · Unreadable D · Affected clips K`；
    * 列表显示每引用：状态徽标（OK 绿/other 红橙）、title/dimension（若可得）、引用片段数、path 摘要；非 ok 行可勾选；
    * `Scan Folder…` 选目录→preview，显示候选/ambiguous Picker/缺失/无效；勾选 matched 默认；`Apply Relinks` 调用 apply 后刷新 health 并提示更新片段数；`Clear Selected LUT References…` 确认 alert（说明仅移除这些片段的 LUT 引用并保留其他调色，不删除文件）；`Refresh`、`Close`；错误内联；
    * 一键“可撤销”说明；修改走 store commit，一步 undo 回退；AX ids `video.lut.health.sheet`、`.scan`、`.apply`、`.clear`、行 id。
  - 离屏夹具 `VideoLUTHealthFixtureView`（init 固定 ok/missing/invalid + preview matched/ambiguous + clipCount），注册快照 `videoluthealth`。
- 1.3 真值表：状态分类（missing/unreadable/invalid/ok）、逻辑名匹配（hash8 前缀去/不去、大小写、非 cube 忽略）、候选 0/1/多个/坏、apply 全量校验/`lut-ok`/`lut-not-found`/mapping 冲突、clear 仅非 ok、undo/不改 intensity/其他字段/不删文件、重复引用归并、>256 引用截断、目录缺失/非目录/扫描上限、错误码。
- 1.4 UI 线框。
- 1.5 性能与安全预算：refs ≤256；扫描深度≤4/≤3000 文件/仅 `.cube`；后台解析/可取消；缓存按 mtime 复用；不把大 LUT/视频读入内存（`.cube` 文本解析既有上限）；apply import 由 `ColorGrading.importLUT` 复制文件（≤大小由 LUT 自身限制/常规）；一次 commit 一步 undo；不改 Media/源 LUT；不联网；路径标准化/符号链接拒绝；错误不泄漏文件内容；无新持久字段（工程保存既有 colorGrade）。
- 1.6 实现拆解/验收：Core、Service、Store 两方法、Sheet/Fixture、MultiTrackEditorView 入口、store lifecycle（`draft`/`undo` 保持一致），桥 ep/routes；harness ≥18；E2E `video-lut-health` ≥18（需要 ffmpeg 时按已有跳过口径；用临时 LUT/最小视频或图片片段工程；在封闭 dataDir 创建 LUT 引用→删除/移动受管 LUT 文件→health→preview→apply→undo/clear→快照）；回归 `video-lut-export`、`video-project-pack`、`video-project-relink`、`video-media-pool`、`video-parity`、`video-export-diagnosis`；DoD 通过/无工具名/无新持久字段/三语/AX/文档。
- 1.7 风险：误判合法 LUT/缓存陈旧（loadLUT 缓存按 mtime，health 调用即重查；换文件 mtime 变化）；错误替换/部分应用（全量验证后单次 commit，失败取消，undo 可恢复；保留 intensity/其他调色）；受管前缀匹配错误（测试 hash8-original 与 original）；主线程解析卡顿（后台任务/限流/缓存）；原文件被移动（importLUT 只复制，不删除/移动；失败保护）；与工程保存/重链冲突（延用 TimelineCore `commit`、草稿保存/undo 机制；不在渲染线程改）；清除操作不可逆? 有 undo + confirm；并提示只清引用。
- 1.8 依赖与顺序：依赖 ColorGrading/TimelineCore/VideoEditorStore/V-11 targeting 模式；无其它依赖；批次 D。

### 6.3 错误码汇总

`invalid-input`、`no-session`、`session-not-found`、`folder-not-found`、`not-directory`、`mapping-conflict`、`lut-not-found`、`lut-ok`、`candidate-missing`、`candidate-invalid`、`apply-failed`、`confirm-required`。

### 6.4 UI 线框

```
┌─ Color Grading › LUT ───────────────────────────────────────────────────┐
│ LUT: cinematics.cube  [Choose LUT…]                                    │
│ ⚠ Missing LUT · 3 clips affected       [Project LUT Health…]           │
│ [Remove LUT] [Export LUT…] [Apply LUT to All Clips]                    │
└─────────────────────────────────────────────────────────────────────────┘

┌─ Project LUT Health ───────────────────────────────────────────────────┐
│ 4 LUTs · OK 2 · Missing 1 · Invalid 1 · Affected clips 5                │
│ ┌ ✓ cinematic.cube (33³) · 2 clips                                     │
│ ┌ ✓ look.cube (17³) · 1 clip                                           │
│ ┌ ⚠ old.cube · missing · 3 clips   [x]                                 │
│ ┌ ⚠ bad.cube · invalid-cube · 1 clip [ ]                               │
│ Folder: /Volumes/Backup/LUTs  [Scan Folder…]                           │
│  old.cube → matched /Backup/LUTs/old.cube (33³)  [x]                   │
│                              [Apply Relinks] [Clear Selected…] [Close] │
└─────────────────────────────────────────────────────────────────────────┘
```

### 6.5 风险与回退（补充表）

| 风险 | 缓解/回退 |
|---|---|
| 受管 LUT 名带哈希前缀导致目录匹配失败 | `logicalName` 去 `^[0-9a-fA-F]{8}-` 后匹配原文件名；harness/E2E 覆盖带前缀与不带前缀 |
| 候选同名但内容/维度不同 | 解析验证 `.cube`；多个有效候选 ambiguous，用户显式选择；apply 再校验 |
| 只应用一半/undo 状态错 | 先全量校验，Store 单次 commit（沿用 applyLUTToClips 模式）；失败零提交；E2E 校验 undo 回原路径与 intensity |
| 后台解析与 `ColorGrading` 缓存锁竞态 | 第 0 天验证缓存锁并发安全；必要时后台只做文件枚举/读取，解析回串行队列或加锁封装，不改变 loadLUT 结果 |
| 清除误清正常 LUT | 仅允许当前 health 非 ok 路径；health 再校验；confirm；有 undo；不删文件 |
| 渲染/导出行为回归 | 不改 `gradedLayer`/`ColorGrading.apply`/导出逻辑；只新增健康读取与状态更新；回归 `video-lut-export`/`video-parity`/`video-project-pack` |

---

## 7. ⑥ ImagePro I-11：图像预设库统一迁移包（M–L）

### 7.1 用户场景与现状依据

**用户场景**：ImagePro 有四类可复用预设：调整预设（`ImageAdjustPreset`）、导出预设（`ImageExportPreset`）、文字样式预设（`ImageTextPreset`）、画笔预设（`ImageBrushPreset`）。换机或分享时目前只能分别处理：调整/导出预设虽然桥命令支持原始 JSON 导出/导入，但没有校验/预览/冲突处理且直接覆盖同名；文字/画笔预设完全不能导入导出。需要一套统一打包格式，能预览四类预设、发现无效/冲突，按重命名/跳过/替换策略安全导入，导出的包不包含图片/图层/路径/敏感内容。

**当前源码核实（2026-12-19）**：
- 调整预设：`ImageAdjustPreset`/`ImageAdjustPresetStore`（`Features/ImagePro/ImageProPresetStore.swift:5-50`，key `imagepro.adjustPresets`，`save` 同名覆盖）；`ImageAdjustParams` 字段与 `clamped`（`ImageEditPipelineCore.swift:8-150`）；桥 `case "preset"`（`ImageEditorCommands.swift:834-905`）支持 save/apply/list/delete/export/import，其中 export/import 直接 `JSONEncoder().encode(store.presets)` / 解码数组并循环 `store.save`（无确认、无预览、直接覆盖、无输出存在检查）。
- 导出预设：`ImageExportPreset`/`ImageExportPresetStore`（`ImageExportPresetStore.swift:5-38`，key `imagepro.exportPresets`，`save` 同名覆盖）；桥 `case "exportpreset"`（`ImageEditorCommands.swift:747-816`）同样直接 JSON 读写覆盖。
- 文字预设：`ImageTextPreset`（`ImageTextPreset.swift:5-20`）、`ImageTextPresetStore`（`ImageTextPresetStore.swift:6-40`，key `imagepro.textPresets`，`ImageTextPresetCore.make` 规范化/范围）；桥 `textStyle`（`ImageEditorCommands.swift:1880-1925`）仅 list/save/apply/delete，无 export/import。
- 画笔预设：`ImageBrushPreset`（`ImageBrushPreset.swift:5-12`）、`ImageBrushPresetCore`（`ImageBrushPresetCore.swift:6-66`，maxCount=50、reservedName/唯一名称/clamped）、`ImageBrushPresetStore`（`ImageBrushPresetStore.swift:7-35`，key `imagepro.brushPresets`）；桥 `brushPreset`（`ImageEditorCommands.swift:1780-1845`）仅 list/save/apply/delete，无 export/import。
- UI：调整面板预设栏（`ImageEditorAdjustmentsPanel.swift:25-30` 等）、文字/画笔预设菜单（`ImageEditorView.swift:674-708,1072-1091`）、导出选项预设菜单（`ImageEditorView.swift:1508-1550,1658-1672`）；无统一预设库/迁移入口（MISSING）。
- 已有 harness：`ImageTextPresetCore` 测试（`tests/main.swift:5543-5602`）、画笔预设测试（`:22473+`）。

### 7.2 设计契约

**新增 `apps/macos/Desire/Features/ImagePro/ImagePresetPackCore.swift`（Foundation-only，进 `tests/run.sh`）**
- 常量：`schema = "desire-image-presets/1"`、`maxFileBytes = 1_000_000`、`maxNameLength = 80`、`maxAdjust = 100`、`maxExport = 100`、`maxText = 100`、`maxBrush = 50`、`maxTotal = 300`；曲线点数上限 16、gradientMapStops 8、hslBands 8。
- 类型：
  - `struct Pack: Codable, Equatable, Sendable { schema: String; exportedAt: String; appVersion: String?; presets: Sections }`；`Sections { adjust:[ImageAdjustPreset]; export:[ImageExportPreset]; text:[ImageTextPreset]; brush:[ImageBrushPreset] }`（复用现有模型；`ImageAdjustPreset`/`ImageExportPreset` 是普通 struct Codable；`ImageTextPreset`/`ImageBrushPreset` 是 nonisolated Sendable）。编码/解码保持字段兼容，缺失 section 视为空数组？严格定义：`presets` 必须存在，缺 section 按空数组（`decodeIfPresent` or Optional default? 为兼容未来包，缺失 section = 空；未知字段忽略）。
  - `enum Section: String, CaseIterable { case adjust, export, text, brush }`；`enum ConflictPolicy: String { case rename, skip, replace }`。
  - `struct ItemIssue: Equatable, Sendable { section: Section; index: Int; name: String; reason: String }`（reason codes：`empty-name`、`name-too-long`、`duplicate-name`、`reserved-name`、`invalid-filter`、`invalid-value`、`invalid-color`、`unsupported-format`、`limit-reached`、`too-many-items`、`duplicate-id?` 忽略 id）。
  - `struct Conflict: Equatable, Sendable { section: Section; name: String; existingName: String; policyResult: String? /* skip 时 nil；rename 后 finalName；replace 标 replace */ }`。
  - `struct Plan: Equatable, Sendable { sectionCounts: [Section: Int]; validBySection: [Section: [Int]]; invalid: [ItemIssue]; conflicts: [Conflict]; totalValid: Int; totalInvalid: Int; packHash: String }` — 但 Core 帧处理 `Pack` 后返回可直接应用的数据；Swift 字典 key enum Codable 不用于桥，仅内部。
  - `struct ValidationResult { normalized: Sections; plan: ... }`：为简单清晰，定义 `struct PreparedItem { section; index; normalizedName; finalName /* rename 后 */; action: "add"|"replace"|"skip"; existingID: UUID?; rawIndex: Int }` 和 `struct Validation { normalized: PackSections; items: [PreparedItem]; invalid: [ItemIssue]; conflicts: [Conflict]; counts: Counts }`。实际实现可调整内部类型，契约包含行为。
- 纯函数：
  - `static func digest(_ data: Data) -> String`（SHA-256 hex；与 A-11 共用私有 helper 或各自实现；Foundation/CryptoKit）。
  - `static func decodePack(from data: Data) throws -> Pack`：先检查 `data.count <= maxFileBytes` 否则 `PackError.fileTooLarge`；JSONDecoder 解码 `Pack`；`schema != schemaName` → `.unsupportedSchema`；缺失/坏 JSON → `.invalidPack`；section 数量和 > 上限 → `.tooManyItems`；返回。`enum PackError: String, Error, Equatable { invalidPack = "invalid-pack", unsupportedSchema = "unsupported-schema", fileTooLarge = "file-too-large", tooManyItems = "too-many-items" }`。
  - `static func encodePack(adjust: [ImageAdjustPreset], export: [ImageExportPreset], text: [ImageTextPreset], brush: [ImageBrushPreset], exportedAt: Date, appVersion: String?) -> Data`：schema/exportedAt ISO8601/appVersion omit nil/presets 四数组；JSONEncoder `.sortedKeys` `.prettyPrinted`（不写图片等）；空数组保留；模型字段原样（ID/createdAt 包含但导入忽略）。导出前 Ensure counts ≤ limits? 若现有 store 超限（brush max50 已有；adjust/text/export 理论上 >100）则导出报错 `too-many-items`? 定义导出也拒绝超限或截断？为不丢数据，导出错误 `too-many-items` 并提示；但默认 store 不可能超 brush；adjust/export/text 无 cap 但实际用户少；Service 在 export 时若超过 cap 返回 `too-many-items`（同时 UI 提示）；完善。
  - `static func normalize(section:, preset:) -> Result<NormalizedItem, ItemIssue>`：
    * 名称 trim；空 → empty-name；>80 → name-too-long；`adjust`：`params = ImageAdjustParams.clamped(preset.params)`；check arrays lengths (`curvePoints/count`, `curveRed`, `curveGreen`, `curveBlue` ≤16, `gradientMapStops` ≤8, `hslBands` ≤8) else `.invalid-value`; check colorHex stops `#RRGGBB`? 用 helper validHex；filterRaw 若非 nil 必须 `ImageFilterPreset(rawValue:) != nil` else invalid-filter；输出 normalized preset with new id? Core leaves id; Service assigns. `export`：format ∈ `png,jpg,webp,heic,tiff,psd,ora`; profile ∈ `preserve,srgb,p3,adobe`; bitDepth ∈ {0,8,16}; clamp quality 0.3...1, scale 0.1...3, dpi 0...1200, outputSharpen 0...1; invalid enum → `invalid-value`; `text`：name trim; `weight`/`alignment` 等使用 `ImageTextPresetCore` 已有规范化/范围（若 make 只能从 `ImageTextSpec` 创建，抽 `ImageTextPresetCore.normalize(preset:)` 或复用 Range 常量；数值 clamp、颜色 hex 验证、alignment/weight 非法值回退默认还是 invalid？定义非法枚举 `invalid-value`，数值 clamp 并纳入 normalized；`fontName` 最长 200 字符截断/拒绝? 截断到 200；`text` 不含文字内容字段，安全）；`brush`：`ImageBrushPresetCore.normalizedName`、`isReservedName` → reserved-name、`settings.clamped`；name trim 长度限制；输出 normalized。
    * 有效条目有 `normalized`；数值变化是否记 invalid? 不记 invalid，算 normalized（preview 可显示 normalized count? 简化只在条目上标记 `normalized=true` 可选；Plan 有 `normalizedCount` 或仅字段归一。为测试明确：Core 记录 `normalized` 字段变化? 增加 `struct PreparedItem { normalized: Bool }`）。
  - `static func plan(imported: Sections, existing: ExistingSets, policy: ConflictPolicy) -> Plan`：`ExistingSets` 由 Service 提供四类 Store 现有名称/id（`[(id:UUID,name:String)]`）和当前计数；对每 section 按输入顺序：
    * 先 normalize；无效记 `invalid` 跳过；
    * 输入内部同名（大小写不敏感）：后出现的记 invalid `duplicate-name`（首个保留）；或在 rename 下自动改名？为可预测，输入内部重复一律 `duplicate-name` invalid；
    * 与现有名称冲突（大小写不敏感）：`rename` → 生成最终名：原名称 + ` (Imported)`，已占用则 ` (Imported 2)`…（80 字符限制：若超长先截断基础名再拼后缀，后缀计入 80）；`skip` → `action=skip`（不算 invalid，但计入 skipped）；`replace` → `action=replace`，记录 existingID，最终名=规范化后的导入名? 规范化名与现有名大小写可能不同；replace 保留 existing ID 并更新名称/字段为导入规范化名（可能存在其他项与改名冲突？replace 只针对同名；若导入名与现有大小写不同仍视为同名；最终名称用导入名 trim）。
    * 新名称（无冲突）：`action=add`，最终名=导入名；
    * 上限：每 section 当前数量 + add/replace 净增（skip 不减；replace 不增）不得超过对应 max（brush 50，其余 100）；超出条目记 `limit-reached` invalid（不引入替换导致的临时超限；顺序处理，容量用尽后续 add invalid；replace 不增加总数，允许）；总计 maxTotal=300（可通过 per section 上限相加 350 >300；总上限按所有 section 现有 total + add 净增 ≤300，超出 `limit-reached`）；norm. `too-many-items` 已在 decode 保证导入总数 ≤300? pack 最大 350? 定义 pack 校验 maxFile 和各 section 上限即可；总上限按导入后总量 ≤300（现有+新增）；超过的 add item invalid limit-reached。
    * `plan` 输出按 section 顺序/输入顺序确定；`packHash` 由调用方从原始文件 bytes 计算（可在 Service/preview 计算）。`apply` 生成应用操作列表（add/replace/skip）供 Service 执行。
  - `static func encodePack`/`decodePack`/`plan` 纯逻辑可 harness 全测；模型复用现有 structs（已存在）。
- **Service `ImagePresetPackService.swift`（`@MainActor enum`）**：
  - `summary()` 可给 UI 显示四类计数（新端点？可 `GET /image/presets/summary` optional；不必须；UI 直接读 stores。桥只需 export/preview/apply。UI 直接调用 Service 方法读 stores）。
  - `export(path raw: String, sections: [String]? = nil, overwrite: Bool = false) -> [String: Any]`：校验路径（展开~、NUL、目录/符号链接拒绝 `invalid-output`? 使用统一错误码 `invalid-input`/`output-exists`/`write-failed`; 计划：`invalid-input` 空/目录/父目录不存在/符号链接，`output-exists` 已存在且 !overwrite，`no-presets` 所选 section 全空，`too-many-items` 现有超过 cap）；解析 sections（缺省四类，未知 → invalid-input）；读取 stores（`ImageAdjustPresetStore.shared.presets` 等；不修改）；`encodePack`；若必填 section 全部空 → `no-presets`；写临时文件（同目录）→ 原子替换/移动（若 !overwrite 用 `Data.write(to:options:[.atomic, .withoutOverwriting])`? `.withoutOverwriting` Foundation Data.WritingOptions? macOS has `.withoutOverwriting`? There is `Data.WritingOptions.withoutOverwriting` on Apple platforms? To be safe: check exists then `write(options:.atomic)`; minor TOCTOU acceptable local? Better use `FileManager.createFile` exclusion? Plan says pre-check + atomic write + overwrite only explicit; failure cleanup; tests existing output rejection). Return `{ok:true, path, bytes, packHash, counts:{adjust,export,text,brush,total}}`；不修改预设置。
  - `preview(path raw: String, conflictPolicy: ConflictPolicy = .rename) -> [String: Any]`：读文件（存在普通非目录，≤1MB → `file-too-large`; 读取失败 `invalid-pack`? define `invalid-input` for file missing? Use `invalid-pack` for read/parse? Plan error codes: `invalid-input` bad path, `invalid-pack`, `unsupported-schema`, `file-too-large`, `too-many-items`; missing file `invalid-input`; read/decode error `invalid-pack`）；`decodePack`；`packHash` = SHA256 raw data；调 Core `plan` 需要 stores 现有；返回 `{ok:true, packHash, conflictPolicy, counts:{...}, valid:{adjust:n,...}, invalid:[{section,index,name,reason}], conflicts:[{section,name,existingName,action,finalName?}], normalizedCount, existingBefore:{...}, sectionsPresent:[...]}`；只读（无 Store 修改）。`policy` invalid → `invalid-input`.
  - `apply(path raw, conflictPolicy, confirm, expectedSHA256?) -> [String: Any]`：与 preview 同样的读取/校验；若 `policy == .replace && confirm != true` → `confirm-required`；若 `expectedSHA256` 非空且不等于当前 `packHash` → `pack-changed`；调 Core plan；按 section 应用：
    * 对每条 prepared item：`skip` 不写；`add` 新建预置（保留 normalized 值，**新 UUID**，createdAt now；adjust `ImageAdjustPreset(id:UUID(), name:finalName, params:normalized.params, filterRaw:..., createdAt:now)`；export 同理；text/brush 新 UUID）；`replace` 保持 existingID，写入 normalized 字段 + finalName（brush settings clamped）；需用 Store 新增内部/公开方法 `applyImported(_:)` 或直接给 stores 的 setter? `presets` 在 adjust/export 是 `@Published var`（可写），text/brush 是 `private(set)`；为一致性在四个 Store 各加 `@discardableResult func applyImport(_ items: [ImportedPresetOperation]) -> ...`? 简化：新增内部方法 `func replaceEntries(add: [Preset], replace: [(id: UUID, preset: Preset)])` / 或 `func mergeImported(...)`；每 Store 一次性构造新数组并赋值（一次 didSet 保存），保留原顺序（新增放前面? 现有 save 插前；定义新增插入到数组最前，按输入顺序逆序插或最后统一排列；replace 保持原索引）。实现细节：Service 构造每个 store 的新 `presets` 数组：replace 按 existingID 更新原位；add 按输入顺序前置；skip 原样；赋值一次（调整/导出 `presets` setter 公开；text/brush 加 `func replaceAllForImport(_ newPresets:)` internal 方法）。所有四个 Store 全量 plan 验证后依次应用；每个 Store didSet 各保存一次 key；无文档状态改变。
    * 全部无写失败点（内存赋值不抛错；DiskStore 异步）；返回 `{ok:true, packHash, conflictPolicy, applied:{adjust:{added,replaced,skipped},...}, invalid:[...], normalizedCount}`；`preview` 后文件变化通过 packHash 拒绝。
  - 不修改既有 `/image/edit` 单类命令，旧 raw import/export 保持兼容（但用户新 UI 走统一库）。
- **桥（`AutomationServer.swift` + `docs/BRIDGE.md`）**：
  - `POST /image/presets/export` `{path:string, sections?:[adjust|export|text|brush], overwrite?:bool (default false)}` → `{ok:true, path, bytes, packHash, counts}`；错误 `invalid-input`、`no-presets`、`too-many-items`、`output-exists`、`write-failed`。
  - `POST /image/presets/import/preview` `{path:string, conflictPolicy?:rename|skip|replace}` → `{ok:true, packHash, conflictPolicy, counts, valid, invalid, conflicts, normalizedCount}`；错误 `invalid-input`、`invalid-pack`、`unsupported-schema`、`file-too-large`、`too-many-items`。
  - `POST /image/presets/import/apply` `{path:string, conflictPolicy?:rename|skip|replace, confirm?:bool, expectedSHA256?:string}` → `{ok:true, packHash, conflictPolicy, applied, invalid, normalizedCount}`；错误 `invalid-input`、`invalid-pack`、`unsupported-schema`、`file-too-large`、`too-many-items`、`confirm-required`、`pack-changed`、`payload-changed`? no。
  - `GET /image/presets/summary` optional not required; UI can read stores; skip extra endpoint to keep scope. Snapshot fixture.
- **UI**：
  - `ImageEditorView` 顶部/工作区现有 `Menu`（`:321+` 或 `:378`）增加 `Preset Library…` 菜单项；如更贴近预设入口，可在调整面板预设栏/文字/画笔预设菜单增加 `Manage Presets…` 统一打开同一 Sheet（至少顶部菜单一项；不改变现有预设应用行为）。`@State private var showPresetLibrary = false` + `.sheet`。
  - 新增 `ImagePresetLibrarySheet.swift`：
    * 顶部四类计数（Adjust/Export/Text/Brush）与说明“Packages contain preset values only; no images, layers or document content.”；
    * 导出区：四类 checkbox（默认全选）+ `Export Pack…`（NSSavePanel `.json`；若已存在面板确认覆盖后传 overwrite=true）；调用 Service 显示成功（count/bytes/packHash 短显）；
    * 导入区：`Choose Pack…` 文件选择（`.json`）→ 调 preview 显示 pack 摘要：各类有效/跳过/无效数、冲突列表（名称 → 动作/新名）、无效原因列表；冲突策略 Picker `Rename`/`Skip`/`Replace`（Replace 警告“会覆盖同名现有预设”）；`Apply Import` 按钮（Replace 时确认 alert；传 `expectedSHA256=packHash`）；成功显示结果并刷新计数；错误内联；
    * `Close`；AX `image.presetLibrary`、`.export`、`.importPreview`、`.policy`、`.apply`、`.sheet`；三语（注意本地化 key 不能只差省略号冲突；复用现有 presets 文案）。
  - 离屏夹具 `ImagePresetPackFixtureView`（init 固定 summary + preview 冲突/无效行），注册快照 `imagepresetpack`。
- 1.3 真值表：schema/大小/上限错误；每类规范化规则/无效原因；冲突策略结果（rename/skip/replace/内置保留名/上限）；导入内部重复名称；apply 含 replace 无 confirm 拒绝；packHash 变化拒绝；导出空 section 错误；输出存在/overwrite；不修改文档/图层；Store 持久化；错误码。
- 1.4 UI 线框。
- 1.5 性能与安全预算：包 ≤1MB/≤300 预置；parse/plan <50ms（300 条内存模型/clamp）；无图像/二进制；无网络；不读 Keychain；不改变文档/图层/撤销栈；导出不覆盖默认；导入只写四个预设键；替换保留 ID；内置笔刷只读；无效条目不写；读写原子/临时清理；存储体积受上限约束。
- 1.6 实现拆解/验收矩阵：Core（含新增 `ImageTextPresetCore.normalize` 若需要）、Service、Store import apply helpers、Sheet/Fixture、ImageEditorView menu、桥 ep/routes；harness ≥22（四类 normalize/plan/conflict/skip/replace/limit/pack encode-decode 往返/未知 schema/超限/重复）; E2E `image-preset-pack` ≥18（先通过 `/image/edit` 建四类预置 → 导出四类 pack 文件 → 清? 不清 stores；新文件名导入 preview rename/skip/replace；验证 `/image/edit` preset/exportpreset/textStyle/brushPreset list 变化与 apply/delete 仍工作；无效 pack 文件/超大/未知 schema/路径；哨兵图片/图层/路径文本不出现在 pack；文档状态/图层数不变；快照 `imagepresetpack`；清理导入预置/文件）；回归 `image-brush-preset`、`image-export-integrity`、`image-filter-stack`、`image-batch-retry`（按相关）；DoD。
- 1.7 风险与回退：旧命令行为不改；Store 替换保留 ID 避免引用错乱；名称大小写/重名/80 字符截断；无效条目不导入/全量可预测；brush 上限/内置保留；超限/大文件不 OOM（先 file size 再解码）；导出原子/不覆盖；packHash 防预览后变化；JSON 仅模型字段无敏感数据（负向哨兵测试）；四 Store 顺序写非跨 key 事务（全量内存校验后才赋值，单 store 写成功不抛错；若后续实现出现可失败点先在内存准备全部数据）。
- 1.8 依赖与顺序：复用四类模型/Store/规范化 Core；无它项依赖；批次 E（最大跨 Store 项）。

---

## 8. ⑦ 办公 O-13：办公备份历史清理与历史版本导出（M）

### 8.1 用户场景与现状依据

**用户场景**：Office 多代备份历史（O-12）已经能把 `.docx/.pptx/.xlsx` 每次保存前轮换进最多 3 份隐藏历史并恢复，但列表只能恢复：损坏/无效历史条目一直占位，想删掉单条旧版本或一键清无效没有入口；想把某个历史版本另存出来交给别人/归档也没有按钮，只能恢复后另存再切回（有风险）。需要在只读列表之外提供删除单条、清无效、把指定有效历史版本另存为新文件，同时绝不碰当前文档与固定 `.bak`。

**当前源码核实（2026-12-19）**：
- `OfficeBackupHistoryCore`：`maxHistory=3`、`supportedExtensions`、`historyDirectory/backupURL/entryID/parseDate/validateEntryID/entryDirectory/entryFileURL/pruned/summary/classify`（`OfficeBackupHistoryCore.swift:7-171`）。
- `OfficeBackupHistoryService`：`beginBackup/commitBackup/rollbackBackup`（`:82-210`）、`listHistory`（`:211-277`，逐条 `isValidOOXML` 校验，返回 history/invalidCount/totalBytes/maxHistory）、`restore`（`:279-376`，confirm、校验 ID/路径、先 beginBackup、临时文件原子替换、失败 rollback）。**无** delete/clear-invalid/export。
- UI `OfficeBackupHistorySheet`（`OfficeBackupHistorySheet.swift:4-235`）：仅 Restore 按钮 + Refresh/Close；fixture（`:264-305`）；桥 `POST /documents/backups`、`POST /documents/backups/restore`（`AutomationServer.swift:675-676,5034-5038`）无管理端点。
- 回归：`office-backup-history`（17/17）、`office-conflict-coverage`、`office-source-conflict`、`docx-edit`、`pptx-edit`、`spreadsheet-writeback` 等。

### 8.2 设计契约

**扩展 `OfficeBackupHistoryCore.swift`（Foundation-only）**
- 新增 `enum OutputFailure: String, Error { case invalidOutput = "invalid-output", outputExists = "output-exists" }`。
- `static func validateOutputPath(_ raw: String, target: URL) -> Result<String, OutputFailure>`：
  - trim 非空、不含 NUL（→ invalidOutput）；展开 ~ 后 `URL(fileURLWithPath:).standardizedFileURL`；若 target 不支持（非 docx/pptx/xlsx）→ 由 Service 先返回 `unsupported-type`（Core 仅路径）；检查标准化 path 不等于 target 标准化 path、不等于 `backupURL(for: target)` 标准化 path、不位于 `historyDirectory(for: target)` 内（使用 path 前缀加 `/` 避免 `/a.history2` 误匹配）；输出路径若已存在：目录/符号链接 → invalidOutput（普通文件存在性由调用方决定是否 overwrite→outputExists）；父目录存在且是目录（否则 invalidOutput）；扩展名 lowercased 必须等于 target.pathExtension.lowercased()（否则 invalidOutput）；返回标准化 path。
- `static func removableIDs`/`classify` 辅助：`static func invalidEntries(target: URL, entries: [EntryInfo], validator: (URL) -> Bool) -> [String]`? Service 可使用现有 `isValidOOXML` 与 list 结果，Core 提供纯 `invalidEntryIDs(from:)` 依据 `EntryInfo.valid` 或 `invalidReason`；实现按 listHistory 已有结构（`EntryInfo.valid`/`invalidReason`）在 Core 加 `static func invalidIDs(_ entries: [EntryInfo]) -> [String]` 返回 valid==false 且 ID 合法排序。
- 可能无需改 Core 结构；新增 `validateOutputPath` 单元测试。

**扩展 `OfficeBackupHistoryService.swift`**
- 常量/消息映射新增错误 code：
  - `invalid-output`（对应 `Operations` 错误消息：不是合法新文件路径/扩展不符/位于目标/历史目录/是目录或符号链接）
  - `output-exists`（输出已存在且未 overwrite）
  - `write-failed`（复制/校验/换入失败）
- 新方法：
  - `static func deleteHistory(path rawPath: String, backupID: String, confirm: Bool) async -> [String: Any]`（或 sync + async 包装保持一致；现有 `listHistory`/`restore` async；使用 async 方便统一路由）：
    * confirm != true → `failure("confirm-required", ...)`；
    * path 空/非法 → `invalid-input`；`!isSupported` → `unsupported-type`；
    * `validateEntryID(backupID)` 失败 → `invalid-input`（或 `history-not-found`? 约定 ID 非法 `invalid-input`；有效 ID 但条目不存在 `history-not-found`）；
    * `entryDirectory` 确保位于 historyDirectory 子路径（含 `/` 检查），目录存在且非符号链接？若不存在 → `history-not-found`；若是符号链接/非目录 → `invalid-input`? 保护：拒绝 `invalid-input`/`history-not-found`；移除该条目目录（`FileManager.removeItem`）仅此目录；失败 → `write-failed`；返回 `{ok:true, deleted:true, historyID, removed:1, remaining, invalidRemaining?, totalBytes?}`（重新 list 或轻量统计剩余条目数量；避免额外 zip 校验? 返回 remaining 数量即可；可由后续 `/documents/backups` 读取详细）。不触碰 target/.bak/其他条目。
  - `static func clearInvalidHistory(path rawPath: String, confirm: Bool) async -> [String: Any]`：
    * confirm 检查；路径/支持类型检查同；读取 history 目录枚举合法 entryID 目录，逐条用现有 `isValidOOXML` 判定（与 listHistory 一致：文件缺失/非普通/解压失败/非合法 zip）；只删除 `valid == false` 的条目；**只删除目录名通过 `validateEntryID` 且有对应目录的无效条目**；不碰无法识别的目录名/非历史文件；返回 `{ok:true, removed, removedIDs, remaining, invalidRemaining:0? 重算后剩余无效数量}`；若没有无效条目返回 removed=0 ok。
  - `static func exportHistory(path rawPath: String, backupID: String, output rawOutput: String, overwrite: Bool) async -> [String: Any]`：
    * 目标类型/路径校验；`validateEntryID` → 不存在 → `invalid-input` / `history-not-found`；用 `entryFileURL` + 包含检查确保在历史目录内；若条目文件缺失或 `isValidOOXML` 失败 → `invalid-backup`（先对源 zip 校验；无效条目不可导出）；
    * `validateOutputPath(rawOutput, target: target)` 失败 → code；若输出已存在：目录/符号链接已由 validateOutputPath 拒绝（invalid-output）；普通文件且 !overwrite → `output-exists`；overwrite true 允许；父目录写权限? 写入失败时 `write-failed`；
    * 后台执行（`Task.detached` 或 async 非主线程）流式复制（1MB chunk）到同目录临时文件 `.<outputName>.desire-export-<uuid>.tmp`；复制后校验大小/`isValidOOXML(temp)`（失败清理 temp，`invalid-backup` 或 `write-failed`）；若 overwrite && 目标存在：`FileManager.replaceItemAt` 原子替换（失败清理 temp + `write-failed`）；否则 `moveItem`（若目标被并发创建失败清理 temp + `output-exists`/`write-failed`）；成功返回 `{ok:true, historyID, output: finalPath, filename, bytes}`；不触碰 target/.bak/history；源条目保持原样。
    * 流式复制辅助可以复用 `FileHandle` chunk 1MB；不把大文件整读内存。
- 现有 `restore`/`begin/commit/rollback` 不变；`listHistory` 返回结构保持，可在 `history` 行继续含 `valid/invalidReason` 等；新增端点不改列表字段（UI 使用现有 + 错误/成功消息）。
- `OfficeBackupHistoryService` 错误消息函数为新增 code 提供三语本地化 key（或 Service 返回 code + message localized via `String(localized:)`）。
- **桥（`AutomationServer.swift` + `docs/BRIDGE.md`）**：
  - `POST /documents/backups/delete` `{path, id, confirm:true}` → `{ok:true, deleted, historyID, remaining}`；错误 `invalid-input`、`confirm-required`、`unsupported-type`、`history-not-found`、`write-failed`。
  - `POST /documents/backups/clear-invalid` `{path, confirm:true}` → `{ok:true, removed, removedIDs, remaining}`；错误同上（无 history-not-found 单条；路径/类型/confirm）。
  - `POST /documents/backups/export` `{path, id, output, overwrite?:false}` → `{ok:true, historyID, output, filename, bytes}`；错误 `invalid-input`、`unsupported-type`、`history-not-found`、`invalid-backup`、`invalid-output`、`output-exists`、`write-failed`。
  - 在 `AutomationServer.swift` 现有 675-676 ep 附近加 3 条 ep + 路由 `5034-5038` 附近；`docs/OFFICE-SUPPORT.md` 增加 O-13 边界。
- **UI**：
  - `OfficeBackupHistorySheet.swift`：payload 不变；行视图（`:130-200`）：
    * 有效行：保留 `Restore…`；新增 `Export…`（NSSavePanel 默认文件名 `\(target base)-\(id).\(ext)`；保存后调用 Service export，若面板已确认覆盖传 overwrite=true，否则 false；成功/失败 message；AX `office.backupHistory.export.<id>`）；新增 `Delete`（红色/次按钮，点击弹确认 alert；确认调用 delete，刷新列表；AX `office.backupHistory.delete.<id>`）；
    * 无效行：`Restore…`/`Export…` 禁用（保留说明 invalid reason）；`Delete` 可用（删除无效条目，仍 confirm）；或全部行均有 Delete；
    * 底部：`Clear Invalid (N)…` 按钮当 invalidCount>0（确认 alert 说明只清无效条目，有效条目/当前文件/.bak 不动；调用 clear-invalid 刷新）；`Refresh`、`Close` 保留；有效行/无效行操作期间 `busyID` 禁用；
    * 成功消息、错误消息本地化；截图里按钮可能多，布局保持 sheet 640×480、行可滚动；底部说明更新提到“导出会创建新文件，不改变当前文档与 .bak”。
    * `OfficeBackupHistoryFixtureView` 更新注入数据可含动作状态（目前仅展示列表；不需要额外字段）；增加 fixture 供新按钮可见，不实际弹 NSSavePanel（fixture 静态展示即可；测试用 bridge）；保留快照名 `officebackuphistory`。
  - 本地化：新增按钮/确认/错误文案三语，注意 key 与已有 `"Backup History"` 等不产生仅省略号/标点差异冲突（例如 `Export Backup…` 与已有相同 key 复用；检查 `check-localization-coverage.py` / Swift 符号生成，避免重名）。
- **真值表/错误码**：
  - 删除：confirm false → confirm-required 零修改；未知/不存在 → history-not-found；有效/无效条目均可删（仅历史目录内该条目）；删除后 remaining 减；target/.bak/其他历史不动。
  - 清无效：仅 `listHistory` 判定 invalid 的合法 ID 条目删除；有效条目 0 修改；返回 removedIDs；无无效条目 ok removed 0；不删非历史目录/非合法 ID 目录。
  - 导出：有效源 + 合法新输出 → 文件字节与源条目一致、zip 有效、目标/`.bak`/历史不变；无效源 → invalid-backup；输出等于 target/.bak/历史目录内/目录/符号链接/错误扩展/父目录缺失 → invalid-output；已存在未 overwrite → output-exists；overwrite=true 普通文件 → 替换；复制/校验失败清 temp + write-failed。
  - 既有 restore/list/写入轮换行为不变（回归）。
- **UI 线框**：
```
┌─ Backup History — report.docx ──────────────────────────────────────────┐
│ Current .bak: valid (214 KB) · 3 backups · 412 KB                      │
│ ── backup-20261218-154000-1234abcd · 2026-12-18 15:40 · 214 KB ────── │
│    [Restore…] [Export…] [Delete]                                        │
│ ── backup-20261218-140500-5678abcd · valid · 210 KB ────────────────── │
│    [Restore…] [Export…] [Delete]                                        │
│ ── backup-20261218-121000-9abcdef0 · invalid (hash/zip) ────────────── │
│    [Delete]                                                            │
│ [Refresh] [Clear Invalid (1)…]                                 [Close] │
└─────────────────────────────────────────────────────────────────────────┘
```
- 性能与安全：历史最多 3 条，每条 OOXML；`listHistory`/`clearInvalid` `unzip -t` 10s 超时后台；`export` 后台流式复制 1MB chunk、回读 `unzip -t` 校验、临时文件同目录、失败清理；不阻塞主线程；路径严格 containment/扩展校验；不覆盖源/目标/`.bak`；`delete`/`clearInvalid` confirm；不改文件权限/不联网/无新存储字段/旧数据/旧恢复兼容。
- 实现拆解/验收矩阵：Core validateOutputPath helper；Service 3 方法 + 复制/校验 helper；Sheet + fixture + 桥 ep/routes；harness ≥16（路径真值：target/.bak/history/子路径/错误扩展/父目录不存在/目录/符号链接/空/NUL；invalidIDs；删除/清理纯分类若可抽）；E2E `office-backup-history-manage` ≥16/18（真实临时 docx/pptx/xlsx 夹具或既有最小 OOXML 生成；制造 3 份历史含一份无效：通过重复保存/写入或直接清除？测试可写临时 OOXML zip 到历史目录；调用 `/documents/backups` 确认列表；export 成功字节比对与 zip 校验；源 target/.bak/历史 hash 前后不变；output-exists/invalid-output（target/.bak/历史/目录/错误扩展）拒绝；overwrite 成功；delete 无 confirm 拒绝/成功删除/其余不动；clear-invalid 只删无效；restore 仍然可用；快照 `officebackuphistory`；清理临时目录）；回归 `office-backup-history`、`office-conflict-coverage`、`office-source-conflict`、`docx-edit`、`pptx-edit`、`spreadsheet-writeback`；DoD 通过；文档更新 `docs/OFFICE-SUPPORT.md`/`BRIDGE.md`。
- 风险与回退：误删/路径穿越 → ID/containment 校验只删直接子目录；清无效误伤有效 → 复用现有 unzip 校验、严格 invalid 判定；导出坏文件/半成品 → 先源校验+临时复制+回读+原子换入、失败清理；覆盖错误目标 → validateOutputPath 排除 target/.bak/history/目录/symlink、默认 output-exists；并发/恢复冲突 → 导出只读源、删除/清无效只碰历史目录，建议用户先关闭编辑；`OfficeBackupHistoryService` 后台任务错误返回原 receipt 不变；UI busy 状态防重复点击；旧文件无历史正常空态。
- 依赖与顺序：依赖 O-12（已发）的目录/校验 helper；无其它条目依赖；批次 D。

---

## 9. 跨条目契约与工程约定

### 9.1 错误回执与状态码

- 所有新桥端点失败统一返回 `{"ok": false, "code": "<stable-code>", "error": "Error: <stable-code>", "message": "<本地化说明>"}`；成功 `ok: true`；code 一律小写连字符；`Error:` 前缀由桥统一补，不在 Service 重复；不泄露密钥/文件内容/完整 URL query。
- 破坏性/写操作确认：P-12 改期应用、B-11 清理缺失、A-11 accept、W-12 清理、O-13 删除/清无效 必须 `confirm:true`（缺失 `confirm-required`）；I-11 replace 冲突策略、V-12 clear 需 `confirm:true`；只读 preview/health/diff/conflicts 零写入；O-13 export / W-12 export / I-11 export 默认拒绝覆盖（`output-exists`，`overwrite:true` 才允许普通文件替换）。
- 路径参数统一 `(raw as NSString).expandingTildeInPath` + `standardizedFileURL`；空/NUL/目录/符号链接按各条目规则拒绝；确认路径 containment 用带 `/` 前缀检查；错误不要返回绝对路径以外的敏感值（路径本身可在 message 显示，不写入其他用户数据）。
- 所有 Store 变更失败零修改：先全量校验再单批次提交/持久化；E2E 断言失败前后状态/文件哈希不变。

### 9.2 存储与兼容

| 条目 | 新存储/文件 | 旧数据兼容 |
|---|---|---|
| P-12 | 无新存储/字段；复用 `PromotionPost.plannedFor/updatedAt`、`persistPosts()` | 旧 posts/campaigns 原样解码；不改同步域；`/promotion/post` 兼容；无计划字段处理不变 |
| B-11 | 无新字段；复用 `downloadHistory`/`HistoryItem`/`missingFiles` | 旧 HistoryItem 手写 decodeIfPresent 不变；无下载历史→空；无痕行不入历史/不被清理 |
| A-11 | `DiskStore` 键 `mcp.toolInventory`（`File {version, records}`）；新键可选 | 旧安装无键→空；损坏/未知版本→空+`loadWarning`；新字段未来 `decodeIfPresent`；不存 token/key |
| F-11 | 无新存储；只读现有 `dpp-adapter-history` JSON | F-10 旧历史条目/无效状态原格式可读；不改变 manifest schema |
| W-12 | 无新存储；导出用户指定新 JSON 文件；清理写回现有 `agent-task-runs` | 旧 `RunRecord` Optional 字段兼容；导出不写 `agent-task-runs`；清理只删现有键条目 |
| V-12 | 无新字段；复用 `colorGrade.lutPath/lutIntensity` 与 `VideoProLUTs` 受管目录 | 旧工程 `.dtl`/`.dtlpack` JSON 原样解码；无 LUT 路径正常；V-11 旧工程兼容 |
| I-11 | 无新存储键；外部 `.json` 包；导入写入四个既有预设键 | 旧四类预设 JSON/Store 原样可读；保持既有单类命令导出格式兼容；无需迁移旧键 |
| O-13 | 无新存储；复用 `.<name>.history` 与固定 `.bak` | O-12 旧历史/旧 `.bak` 原样可列/恢复；旧非 OOXML 扩展 `.bak` 行为不变；导出只写新文件 |

- 全部新增 Codable 字段若后续加入均为 Optional + 手写 `decodeIfPresent`（本次 A-11 新键自包含 version，无旧数据需解码新字段）。
- `DiskStore` 异步防抖写由既有 Store 维护；不新增同步域、不修改服务端 `sync_model.rs` 白名单、不修改 `crates/`。

### 9.3 安全与隐私红线

- 不触碰 `/Applications/Desire.app`、不重开 App Sandbox、不要求前台/授权/守屏；测试用封闭实例、假端点/临时目录按脚本 id 清理；不并发构建与测试。
- 不新增 Agent 工具名（保持 351；不改 `agent-eval` CASES/`tests/tool-names` 夹具）；不新增 Rust 提取器/不改 `crates/` 功能（保留 `check-rust.sh` 既有质量门）。
- 不存/不回传 API Key、密码、Cookie、OAuth token、env、网页正文：A-11 只存工具名/摘要/提示位；W-12 默认不导出 prompt/context/output，可选内容先脱敏+截断且不读 Keychain；I-11 包不含图片/图层/路径/文字；F-11 不输出 sourceURL query；V-12 不读/不写用户媒体内容；O-13 不传输历史文档内容（只复制用户指定路径）。
- 不自动执行/发布/回复/登录/安装：P-12 只改草稿计划日期不发布；A-11 不改工具启用/审批；F-11 不执行/不 restore 适配包；V-12 不改渲染/导出行为/不删文件；I-11 不改当前文档/图层/导出选项；O-13 不恢复除非显式 Restore；B-11 不改/不删下载文件；W-12 不改调度/预算。
- 所有文件输出默认拒绝覆盖（除显式 `overwrite:true` 或 NSSavePanel 确认后 UI 传参）；先校验/临时写/回读/原子换入（O-13/W-12/I-11 适用）；清理/删除严格限定各自历史目录/键，不碰用户其他文件。
- 本地化：新 UI 文案 en/zh-Hans/zh-Hant 三语齐全；避免仅省略号/标点差异造成 Swift 本地化符号冲突；`Color.accentColor`、`UserDefaults.standard`、`ForEach(indices)` 等既有检查规则全部遵守。

### 9.4 性能预算汇总

| 条目 | 预算 |
|---|---|
| P-12 | 报告 O(N log N)，N≤2000 <20ms；改期 ≤100×31 天计数 <30ms；输出 ≤200 issues；只读预览 |
| B-11 | 扫描 ≤4 层/≤3000 文件/≤500 目标；后台枚举；SHA 仅唯一候选且有基线时 1MB 流式；不读大文件入内存；不写文件 |
| A-11 | 工具 ≤256/服务器；快照仅名+摘要+风险（<100KB/服务器）；diff <5ms；canonical 摘要 SHA-256；不保存描述/ schema 原文；
| F-11 | 包 ≤2MB；读取/解码/diff <50ms；单集合 ≤50、总 ≤200 输出；纯只读 |
| W-12 | runs ≤100；筛选/计划 <5ms；导出输出 ≤~2MB；单文本字段 4,000 字符截断；原子写；不阻塞主线程（可后台） |
| V-12 | 引用 ≤256；扫描 ≤4 层/≤3000 文件；后台枚举/解析可取消；缓存复用；一次 commit/undo；不写/删源文件 |
| I-11 | 包 ≤1MB/≤300 条；解码/校验 <50ms；上限 enforce；四 Store 各一次赋值；不碰文档/图层 |
| O-13 | 历史 ≤3 条；list/clear `unzip -t` 10s 超时后台；export 1MB 流式复制+回读校验+原子换入；不阻塞主线程 |

### 9.5 文档与可发现性

- `AutomationServer.swift` 新端点全部 `ep(...)` 登记 + 路由；同步 `docs/BRIDGE.md`（速查表/边界/错误码示例）；P-12/F-11/W-12/A-11 边界写入 `docs/ARCHITECTURE-DECISIONS.md` 对应追加小节；V-12 `docs/MODULE-VIDEOPRO.md`；I-11 `docs/MODULE-IMAGEPRO.md`；O-13 `docs/OFFICE-SUPPORT.md`；B-11 下载/桥文档；模型/评测说明按需。
- 本地化：新增文案三语进 `Localizable.xcstrings`（逐字节往返配方按既有规则），过 `check-localization-coverage.py` / Swift 生成无冲突；UI AX 标识统一命名并在 E2E 或快照可辨。
- 快照 fixture 注册 `panelSnapshot` + `/panel/snapshot` 名称清单更新：`promotioncalendarconflicts`、`downloadlibrary`、`mcptoolinventory`、`dppadapterhistorydiff`、`taskrunarchive`、`videoluthealth`、`imagepresetpack`（`officebackuphistory` 复用现有快照更新 fixture）。fixture 数据在 `init` 备好（离屏渲染铁律）。
- 不新增工具名/不改 `agent-eval`；收口时 `WhatsNewCatalog` 0.9.40 ≥3 条三语亮点、CHANGELOG `[Unreleased]` 按项由 `changelog.py add` 添加、`docs/README.md`/`ROADMAP.md`/`BACKLOG.md`/`AGENT-HISTORY.md`/plan §14 回填；发版由用户说「发」后按 `docs/VERSION-PLANNING.md`。

---

## 10. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 10.1 验证矩阵（预计目标，实施后回填实际数字）

| 条目 | Harness（目标） | 定向 E2E（目标） | 相关回归（按 `--list` 复核） | 环境跳过/注意 |
|---|---|---|---|---|
| P-12 | `PromotionCalendarConflictsCore` ≥20 | `promotion-calendar-conflicts` ≥18 | `promotion-sessions`、`promotion-accounts`、`promotion-readiness`、`promotion-report-snapshot` | 封闭 dataDir；不登录真实平台；fixture 仅本机；不弹 TCC/不占前台 |
| B-11 | `DownloadLibraryCore` ≥18 | `download-library-repair` ≥16 | `download-relink`、`download-integrity`、`download-queue`、`download-recovery`、`download-resume`、`download-tab-switch` | 临时假文件/目录；不触真实 Downloads；结束清理临时目录；无假服务端口泄漏 |
| A-11 | `MCPToolInventoryCore` ≥18 | `mcp-tool-inventory` ≥16 | `mcp-edit`、`mcp-catalog`、`mcp-oauth`、`mcp-reverse`、`tool-catalog` | 本地 loopback 假 MCP 服务随机端口；收尾关闭/清配置；不访外网 |
| F-11 | `DPPAdapterHistoryDiffCore` ≥16 | `dpp-adapter-history-diff` ≥14 | `dpp-adapter-history`、`dpp-adapter`、`dpp-adapter-health`、`dpp-adapter-signing`、`dpp-consistency`、`dpp-update-monitor` | 全本地 JSON 适配包夹具；不联网/不执行适配器；测试后清理测试适配器及历史 |
| W-12 | `TaskRunArchiveCore` ≥18 | `task-run-archive` ≥16 | `task-run-history`、`task-spend`、`task-forecast`、`task-dag`、`task-triggers`、`task-conditions` | 仅 seed runs/临时文件；不启动真实模型回合；清理 seed/任务/文件 |
| V-12 | `VideoLUTHealthCore` ≥18 | `video-lut-health` ≥18 | `video-lut-export`、`video-project-pack`、`video-project-relink`、`video-media-pool`、`video-parity`、`video-export-diagnosis` | 需 ffmpeg/ffprobe 的检查按既有跳过口径；临时 `.cube`/最小工程；不改源素材；不占前台 |
| I-11 | `ImagePresetPackCore` ≥22 | `image-preset-pack` ≥18 | `image-brush-preset`、`image-export-integrity`、`image-filter-stack`、`image-batch-retry` | 封闭 dataDir；临时 pack JSON；哨兵图片/图层/路径不泄漏；清理导入预置/文件 |
| O-13 | `OfficeBackupHistoryCore` 扩展 ≥16 | `office-backup-history-manage` ≥16 | `office-backup-history`、`office-conflict-coverage`、`office-source-conflict`、`docx-edit`、`pptx-edit`、`spreadsheet-writeback` | 临时 docx/pptx/xlsx 夹具；zip/unzip 校验；不触真实 Office 文件；不占前台 |

**发版级（等用户说「发」后才做）**：按 `docs/VERSION-PLANNING.md` §4.2，本版未改 WebView/启动/Agent 回合/审批/页面生命周期路径，因此发版默认只跑 `scripts/release-gates.sh 0.9.40`（Release 增量构建 + 冒烟 48/48；警告非阻塞）+ `scripts/release.sh 0.9.40` 内置 harness/What's New 0.9.40/`check-rust.sh`/本地化静态检查；190、agent-eval、perf 按改动面默认 skipped（如实现中改到对应敏感面，按规则点名重跑一次并记录）；Apple Development Team `F8JZTX6J52`，不重做签名切换/回放；`release/v0.9.40` 独立分支 + tag 由发布脚本创建。

### 10.2 五维能力证据映射（实施时逐项填“已验证/未验证/不适用”+证据）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-12 | 新桥 3 端点/Core 规则、`PromotionCalendarConflictsSheet` | Core report/suggest/apply → Service → Store.applyCalendarReschedule | 日历 header 冲突计数、Sheet 冲突列表、改期建议/确认应用 | `plannedFor` 写回既有 posts，`updatedAt` 变更，重启/`/promotion/state` 可读 | 非法/冲突/缺 confirm 零修改；冲突剩余整批拒绝；只读报告不崩 |
| B-11 | `/downloads/library/*` 3 端点 + Sheet 入口；`applyRelinkBatch/removeMissingDownloads` | Service 扫描+probe+校验 → Store 批量提交 | 缺失计数徽标、Repair Sheet 匹配/多候选选择、Apply/Clear 结果 | `HistoryItem.fileURL/filename` 持久化，重启缺失缓存重扫；清理后行消失 | 目录不存在/多候选/哈希失败/并发存在/path-in-use 零修改；取消/失败不改文件 |
| A-11 | `mcp.toolInventory` 键 + 2 端点 + 设置页徽标/Sheet | MCPStore 成功工具更新调 InventoryStore.observe；Service 桥；Sheet 读 diff | 服务器行变更徽标、工具清单变更列表、风险/描述/schema 变更与 Accept | DiskStore 持久化基线/最新；重启仍显示 pending；remove 清记录 | 损坏回退空+warning；连接失败不覆盖；accept 无 confirm/无快照拒绝；不超过 256 截断 |
| F-11 | `GET /dpp/adapters/history/diff` + History Compare 入口 + Diff Sheet | Service 读当前/历史快照 → Core diff → 桥/UI | 历史行 Compare、差异分区与风险标记、截断提示 | 只读不修改；历史条目仍由 F-10 存储持久 | 无效/损坏/缺失目标/基线返回稳定错误不崩；无副作用 |
| W-12 | 3 端点 + Export/Cleanup Sheet；`TaskRunArchiveCore` | Service 读 AgentScheduler.runs → Core 计划/导出 → removeRunRecords | 运行历史 Sheet 导出保存、清理预览/确认结果 | 导出文件独立；清理写回 `agent-task-runs`，重启后 runs 保持减少 | 无匹配/已存在/坏路径/无 confirm/空策略拒绝；运行中/queued/最新保护；写失败清临时 |
| V-12 | `/video/project/luts/*` 4 端点 + 调色检查器健康提示/Sheet；Store 两方法 | Service 健康/预览/apply/clear → `ColorGrading.importLUT`/loadLUT → commit | LUT 状态徽标、工程健康列表、缺失重链与清除、undo | 工程 colorGrade.lutPath 由既有 draft/保存持久化；受管 LUT 目录文件可重开 | 目录/候选/映射失败零提交；缺失/坏 cube 报错；undo 回退；不删源文件 |
| I-11 | 3 端点 + Preset Library Sheet；`desire-image-presets/1` | Core decode/validate/plan/encode；Service 读写四个 Store | 预设库计数、导入预览冲突/无效列表、策略应用、导出保存 | 四个既有预设键持久化，重启/菜单仍可用 | schema/大小/上限/无效/重复确认拒绝；replace 留 ID；导出不覆盖/原子写；packHash 变化拒绝 |
| O-13 | 3 端点 + History Sheet 按钮/确认；Core path 校验 | Service 校验/复制/回读/原子换入/删除/清理 → 既有历史目录 | 历史行导出/删除/Clear Invalid、成功与错误消息 | 删除/清理改写历史目录；重启列表反映；导出新文件独立 | confirm/路径错误/无效源/已存在/写失败返回明确失败；临时文件清理；目标/.bak/其他条目不变 |

### 10.3 第 0 天 Go/No-Go（编码前先做，失败则裁剪/顺延并记录）

| 条目 | 0-day 检查（本地、只读/临时文件） | Go 条件 | No-Go 处置 |
|---|---|---|---|
| P-12 | 用现有 `PromotionStore` 夹具在 harness 原型 `report`/`suggest`；核对 `/promotion/post` 日期解析与 `persistPosts` 同步行为 | 规则真值/排序/截断稳定；改期不触状态/发布；Store 批量更新一次持久化可行 | 若 `/promotion/post` 日期时区与本地 `Calendar.current` 不一致，统一按既有解析器抽公共 helper 并记录；若 Runbook 测试种子无法通过桥造，E2E 只覆盖草案规则+harness 覆盖 Runbook，不删规则 |
| B-11 | 用临时目录+小文件/大文件桩验证目录枚举上限、probe 复用、`applyRelinkBatch` 一次持久化 | 状态真值/哈希失败零修改；现有单条 `/downloads/relink` 回归可跑；无文件写删 | 若 `DownloadRelinkService` probe 不可复用，抽共享异步 probe helper（不改变单条行为）；若 Store 历史测试写入口缺失，用现有 downloads 测试辅助/桥；不静默重写 Store |
| A-11 | 起本地假 MCP HTTP 服务，打印 `MCPStore` 所有 `cachedTools` 写入点；原型 snapshot/diff | 成功 connect/refreshTools/stdio 三条路径都能 observe；canonical digest 对缩进/键序不误报；无 token 落盘 | 若 stdio 路径无法统一 hook，抽 `setCachedTools` 并逐点替换后 grep 复核；若 SHA 摘要依赖在 harness 受限，用纯 Swift SHA-256 helper 并单测；不得漏点 |
| F-11 | 用 `DPPAdapterHistoryStore` 现有夹具读取历史快照；编码 canonical 比较 | 能只读解出 adapter 并 diff；现有 history/restore 回归不受影响；无效条目返回 invalid-backup | 若 `loadEntry` 只能私有访问，新增只读 `validSnapshot` helper 不动 restore；若某字段无 Equatable，用 canonical JSON 比较并记录 |
| W-12 | 用 `seedRun` 生成旧/新/queued 记录，原型导出筛选/脱敏/清理 plan；检查 `AgentScheduler` 写入点 | 仅 MainActor 改 runs；清理只动 `agent-task-runs`；任务/预算配置不变；默认导出不含内容 | 若 `JobLogRedactor` 不在 harness SOURCES，添加 Foundation-only 文件进 SOURCES 或把脱敏正则集中 Core 并保持等价断言；若 `seedRun` 无法造 queued finishedAt nil，补测试 seed 参数或直接写 fixture JSON 进 harness |
| V-12 | 造最小 `.cube` 文件验证 `ColorGrading.loadLUT`/`importLUT` 命名/缓存；检查 `commit`/undo/draft 一次提交 | 健康状态真值/逻辑名匹配稳定；apply 全量校验后可一步 undo；不改 `.cube` 源文件 | 若后台 `ColorGrading.loadLUT` 缓存并发不安全，改为后台枚举+串行解析队列（记录耗时可接受）；若无法在 E2E 稳定造缺失 LUT，使用临时工程夹具文件/删除受管副本并断言 health，不触碰真实数据 |
| I-11 | 用四类现有 Store 夹具编码/解码包，验证 `ImageAdjustParams.clamped`、`ImageTextPresetCore` 范围、画笔 reserved/maxCount | 四类模型往返字段不丢；冲突/上限/无效规则稳定；不触文档/图层 | 若 `ImageTextPreset` 规范化缺入口，在 `ImageTextPresetCore` 增纯 normalize helper 并测；若 Store 只有 `private(set)`，增加内部/公开 import 应用 helper；保持旧 `/image/edit` 行为 |
| O-13 | 用临时 OOXML/docx 与历史目录夹具验证 `unzip -t`、路径校验、临时复制/原子替换、失败回滚 | 有效/无效/路径真值稳定；现有 list/restore 回归通过；导出不改目标/.bak/历史 | 若 `unzip -t` helper 私有不可用，抽共享 `isValidOOXML` 或复制到 Core/Service（保持 10s 超时）；若 E2E 无法通过桥快速造多代历史，构造临时 history 夹具后用现有 bridge 读取验证 |

---

## 11. 批次、依赖与提交顺序（用户说「按默认开始」后）

| 批次 | 条目 | 依赖 | 提交/验证 |
|---|---|---|---|
| 批 A | ⑧ P-12 旗舰 | 无 | 单独 commit；harness + `promotion-calendar-conflicts`；回归 `promotion-sessions`/`promotion-accounts`/`promotion-readiness`/`promotion-report-snapshot` |
| 批 B | ① B-11、② A-11 | 各自复用 B-09/B-10 与 MCPStore/MCPToolRisk；彼此独立 | 各自 commit；各自 harness + E2E + 回归；不并行共享实例状态 |
| 批 C | ③ F-11、④ W-12 | F-11 依赖 F-10 历史存储；W-12 依赖 AgentScheduler/JobLogRedactor | 各自 commit；各自 harness + E2E + 回归；W-12 只用 seed 不启真实模型 |
| 批 D | ⑤ V-12、⑦ O-13 | V-12 依赖 ColorGrading/TimelineCore/VideoEditorStore；O-13 依赖 O-12 | 各自 commit；各自 harness + E2E + 回归；V-12 临时 LUT/媒体按环境跳过规则 |
| 批 E | ⑥ I-11 | 依赖四类 ImagePro 预设模型/Store/Core | 单独 commit；harness + `image-preset-pack` + 回归 |
| 批 F（收口） | 本地化三语、What's New 0.9.40 ≥3 条三语、CHANGELOG `[Unreleased]` 8 条、plan §14 实施记录、`ROADMAP.md`/`README.md`/`BACKLOG.md`/`AGENT-HISTORY.md`/`BRIDGE.md`/模块文档、`tests/targeted.json`、工具/路由静态检查、Debug 构建、最终 `git diff --check` | 全部条目完成 | 单独 commit；`check-conventions.py`、`check-routes.py`、本地化覆盖、`check-whatsnew.py` 仅发版时；不推送/不发版直至用户说「发」；发版按既有本地 Apple Development 流程 |

**提交拆分规则**：一个已验证条目一个 commit（实现 + 该项测试 + 文档/本地化按项可随项或收口）；共享文件（`AutomationServer.swift`、`docs/BRIDGE.md`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`ROADMAP` 等）按条目 hunk/顺序拆分暂存，不混 unrelated；新 Core 文件加入 `tests/run.sh` SOURCES；每项新 E2E 脚本登记 `tests/targeted.json`；不把实现混入规划/收口 commit；不自动发版。

---

## 12. 开放问题、风险登记与后续候选池

### 12.1 待用户拍板/默认开放问题（不说则按 D1–D11 实施）

- **P-12 规则默认**：`dailyDraftLimit=5`、Runbook publish 缺草稿检查是否覆盖空 `platform` 步骤（默认覆盖）；改期默认最多顺延 14 天（可传 1–30）；是否希望自动应用建议？默认不，必须预览后显式确认；是否把 `overdue` 也视为 warning？默认是。
- **B-11 扫描范围**：默认单文件夹递归 4 层；是否支持多个文件夹/全盘搜索？默认不（避免大扫描/隐私）；是否删除无文件缺失行时连无痕行一起清？默认不动无痕行；Apply 是否需 confirm？默认不需要（与 B-10 一致，非破坏性重构历史且全量校验；若用户希望可加确认）。
- **A-11 清单范围**：默认记录服务器所有工具（含被禁用工具），diff 不把用户禁用开关算变更；是否显示 description 原文？默认只显示摘要变化，不持久化/不渲染原文；首次连接是否自动基线？默认是。
- **F-11 默认比较基准**：默认当前适配器；支持选历史为 base；默认不展示 sourceURL 原文（仅 changed 布尔）；是否在 diff 里提供一键恢复？默认不，回滚仍走 F-10 Restore 流程。
- **W-12 导出格式/范围**：默认 JSON；是否要 CSV/Markdown？默认 JSON schema 可被脚本消费；默认清理按任务保留最新 1 条、`olderThanDays` 1–3650；导出是否默认包含错误字段？默认包含（脱敏/截断），不含 prompt/context/output。
- **V-12 健康范围**：默认只检查工程引用的 LUT（不扫描未引用目录）；重链只接受非 `ok` 引用；是否自动把原缺失替换物保留？默认复制进受管目录（源文件不动）；默认提供 Clear Missing References 但需 confirm。
- **I-11 冲突默认与会话**：默认 `rename`（追加 `(Imported)`），`skip`/`replace` 可选，`replace` 需要 confirm；默认导出的包包含四类全部预设（UI 可取消勾选）；是否保留原 UUID？默认新分配 UUID，replace 保留现有 ID；是否支持格式扩展（如旧单类数组自动升级）？默认仅接受 `desire-image-presets/1`，旧命令仍独立可用。
- **O-13 导出扩展名/覆盖**：默认必须与目标同扩展名；`overwrite:true` 仅覆盖普通输出文件、绝不覆盖 target/`.bak`/历史；删除是否允许删有效条目？默认允许（单条 confirm）；清无效只删合法 ID 无效条目。
- **签名**：v0.9.40 沿用 v0.9.39 的 Apple Development（Team `F8JZTX6J52`），无身份迁移/回放；发版按既有闸门/本地流程。

### 12.2 主要风险登记

| 风险 | 触发/检测 | 缓解/回退 |
|---|---|---|
| P-12 规则误报/改期引入新冲突 | Core 真值/E2E 冲突剩余拒绝 | 规则集中 Core、重叠规则分列不合并；apply 全量校验+整批拒绝；只改 `plannedFor`；不发布/不改状态 |
| B-11 错挂/误清历史 | 同名不同文件/多候选/清理测试 | 基线（字节/SHA）校验；多候选 ambiguous；apply 全量校验零修改；clear 只删 completed 非无痕缺失行且 confirm；绝不删磁盘文件 |
| A-11 工具摘要误报/漏报/敏感内容落盘 | 假 MCP 变更 E2E + 哨兵 token | canonical JSON digest；统一 observe helper 覆盖 connect/refresh/stdio；只存摘要；不存 description/schema/token；损坏回退 |
| F-11 假差异/隐私/误改历史 | 夹具 canonical/时间戳忽略/E2E 哈希不变 | 忽略时间戳；sourceURL 仅 changed；只读 Service；不调用 restore/import；截断上限 |
| W-12 导出泄漏/误删运行记录 | 哨兵脱敏测试/清理边界 | 默认不导出内容；可选脱敏+截断；terminalStatuses+finishedAt+keepLatest+confirm；不碰任务/预算配置；原子写 |
| V-12 匹配错误/破坏项目/并发缓存 | `.cube` 夹具/E2E undo/源文件哈希 | 逻辑名匹配 + 解析校验 + 全量应用；一次 commit/undo；源不删改；缓存并发 0-day 验证；不改渲染读取逻辑 |
| I-11 覆盖预设/包污染/模型校验疏漏 | 四类往返/冲突/无效/哨兵测试 | 统一 schema/大小/上限/规范化；默认 rename；replace 需 confirm 且保留 ID；仅白名单模型字段；原子导出；旧命令回归 |
| O-13 删错历史/导出坏文件/覆盖目标 | 路径真值/zip 校验/源哈希不变 E2E | ID/containment 校验；清无效仅 unzip 判定；临时复制+回读+原子换入；拒绝 target/`.bak`/history 输出；confirm |
| 测试环境前台/锁屏/授权/假端点残留 | 新 E2E 全部后台封闭、无 AX 前台依赖；环境不足退出 3 | 不请求系统授权/不守屏；V-12 需 ffmpeg 时按既有跳过；收尾清假 MCP 服务/临时目录/seed/适配器/文件；不触安装版 |
| 范围过大/共享文件冲突 | 8 项独立提交 + 每项定向检查；0-day 失败按 §0.2 裁剪顺序 | 固定裁剪顺序 I-11→A-11→V-12→B-11→F-11→W-12→O-13→P-12；不半交；共享文件分 hunk 提交；不改同步域/后端/Rust |

### 12.3 后续与候补池（不因本版未取而丢弃）

- **运营**：P-01 四平台只读预演（真实平台需用户明确授权/测试账号）、P-02 真实 L4 发布/回复与 unknown 恢复、P-04 多账号配额/团队审计、P-05 验证矩阵维护；P-12 只做本地预检/改期，不升级真实平台 L3/L4。
- **其他主题后续候选（未取/分析候选不丢弃）**：P-11 全局身份历史导出、A-10 单档案导出、W-11 优先级分组、V-11 更多自动重链策略、I-10 历史保留策略；以及暂缓 spike F-06 有限表达式/断点续跑、W-07 持久 Webhook 投递、V-05 HDR/HLG、V-06 嵌套序列/总线、I-06 RAW/CMYK/PatchMatch/超大图分块、O-07 50k 流式/公式引擎/自由白板；B-10/F-10/V-11/I-10/O-12 后续小项中，B-11/F-11/V-12/I-11/O-13 已纳入 v0.9.40 规划；A-11/W-12/P-12 为新增候选。所有未取合理候选保留在 `docs/ROADMAP-BACKLOG.md`，按样本/证据逐步纳入后续迭代。
- **文档**：`ROADMAP-BACKLOG.md` 为 8 个新编号建档（B-11/A-11/F-11/W-12/V-12/I-11/O-13/P-12）并标 `已纳入 v0.9.40 规划`；分析报告原文不改写，后续只追加结论链接；实施后回填本稿 §14 与 `AGENT-HISTORY.md`；发版后同步 `ROADMAP.md`/`README.md`/BACKLOG 状态。

---

## 13. 规划检查记录（2026-12-19）

- 基线：`main` / `e1df77a1`（v0.9.39 已发版：tag `v0.9.39` → `8313cfb7` / 构建 **680**，闸门回执 `9844736a`，harness 8747/0，本地化 9331 键，What's New 45 条最新 0.9.39，Apple Development Team `F8JZTX6J52`）。规划分支 `feat/v0.9.40`（从 main 创建）；本轮只新增/更新规划与索引文档，未改产品代码、未构建/未跑测试、未发版、未推送。
- 已读：`docs/VERSION-PLANNING.md`、`docs/ROADMAP.md`、`docs/README.md`、`docs/ROADMAP-BACKLOG.md`、`docs/ROADMAP-0.9.39-PLAN.md`（§14/§15）、`docs/ANALYSIS-*-2026-12-16.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/OPERATIONS-*.md`、`docs/SIGNING.md`、`docs/OFFICE-SUPPORT.md`、`docs/MODULE-VIDEOPRO.md`、`docs/MODULE-IMAGEPRO.md`、`docs/ARCHITECTURE-DECISIONS.md`、`docs/BRIDGE.md`。
- 当前源码核实（2026-12-19，`git grep`/读实现；精确位置见各节）：
  - **P-12**：`PromotionCalendar.swift:7-179`（entries/todayQueue/monthGrid/weekCount）；`PromotionCalendarSection.swift:68-265`（月网格/日详情/单条改期菜单）；`PromotionStore.swift:182-210,594-618,687-689`（updatePost/generateCampaign/reschedule）；`PromotionPost.swift:151-169`、`PromotionCampaign.swift:8-49`、`PromotionRunbook.swift:8-150`；`AutomationServer.swift:1229-1232,1296`（已有 promotion 端点，无冲突/批量改期）；`tests/main.swift:3490-3560`。
  - **B-11**：`DownloadItem.swift:7-23`；`DownloadStore.swift:1050-1069,1083-1128,1173-1179,1196-1232,1994-2068`；`DownloadRelinkCore.swift:5-145`、`DownloadRelinkService.swift:71-140`；`DownloadPanel.swift:1054-1120`；`AutomationServer.swift:478-480,6365`；无 library 端点/批量方法。
  - **A-11**：`MCPServer.swift:8-52`；`MCPToolRisk.swift:7-36`；`MCPClient.swift:4-12`；`MCPStore.swift:56,286-288,457-479,630-697`（cachedTools 写入/刷新/连接）；`AgentSettingsSection.swift:2043-2300`；`AutomationServer.swift:1195-1216,1375-1377`；无 inventory/diff/baseline。
  - **F-11**：`DPPAdapter.swift:8-72`；`DesireProtocol.swift:17-55`；`DPPAdapterHistoryCore.swift:5-171`；`DPPAdapterHistoryStore.swift:88-220`；`DPPAdapterHistorySheet.swift:4-235`；`AutomationServer.swift:1370-1371,3703-3708`；无 diff 端点/按钮。
  - **W-12**：`AgentScheduler.swift:728-823,964-973,1118`；`AgentTasksView.swift:1454-1523`；`TaskRunHistoryCore.swift:5-62`；`JobLogRedactor.swift:8-21`；`SecretRedactor.swift:47-79`；`AutomationServer.swift:1132-1134,8167-8221`；无 export/cleanup。
  - **V-12**：`ColorGrading.swift:16-232`（apply/loadLUT/importLUT/缓存）；`TimelineCore.swift:1894-1941`；`VideoEditorStore.swift:1006-1134,2660-2675`；`MultiTrackEditorView.swift:3103-3250,3387-3435`；`VideoProjectPackCore.swift:131-132,248-252`；`VideoProCommands.swift:1204-1328`；无 health/relink/clear。
  - **I-11**：`ImageProPresetStore.swift:5-50`；`ImageExportPresetStore.swift:5-38`；`ImageTextPreset.swift:5-20`、`ImageTextPresetStore.swift:6-40`、`ImageTextPresetCore.swift:5+`；`ImageBrushPreset.swift:5-12`、`ImageBrushPresetCore.swift:6-66`、`ImageBrushPresetStore.swift:7-35`；`ImageAdjustParams.clamped`（`ImageEditPipelineCore.swift:8-150`）；`ImageEditorCommands.swift:747-905,1780-1845,1880-1925`；`ImageEditorView.swift:674-708,1072-1091,1508-1672`；无统一 pack/preview。
  - **O-13**：`OfficeBackupHistoryCore.swift:7-171`；`OfficeBackupHistoryService.swift:9-376`（begin/commit/rollback/list/restore，无 delete/clear/export）；`OfficeBackupHistorySheet.swift:4-235,264-305`；`AutomationServer.swift:675-676,5034-5038,14580`；无管理端点/按钮。
- **本规划稿只新增 `docs/ROADMAP-0.9.40-PLAN.md` 并更新 `docs/ROADMAP.md`/`docs/ROADMAP-BACKLOG.md`/`docs/README.md` 的规划状态；未改产品代码、未构建、未跑测试、未发版、未推送。下一步等用户确认范围或说「按默认开始」。**


---

## 14. 实施记录（2026-12-19，feat/v0.9.40）

> 状态：八项实现、定向 E2E、相关回归、harness、Debug 构建与文档收口已完成；2026-12-19 用户说「发」后已合并 main、推送并发布 v0.9.40（tag `v0.9.40` → `310bcc46` / 构建 681，见 §15）。

### 14.1 交付与提交

- 分支基线：`main` `e1df77a1`（v0.9.39 已发版）；规划提交 `d733b35d`（`docs/ROADMAP-0.9.40-PLAN.md` + 索引）。
- 八项独立提交（按实现顺序）：
  - P-12 `51672cc7`：`PromotionCalendarConflictsCore/Service/Sheet` + 8 类规则/排序截断/建议避让/全量校验/确认应用 + `PromotionStore.applyCalendarReschedule` + 桥/快照；`promotion-calendar-conflicts` **33/33**。
  - B-11 `8a7de814`：`DownloadLibraryCore/Service` + 目录扫描/多候选消歧/基线复核/批量原子重链/clear-missing + Sheet/桥/快照；`download-library-repair` **28/28**。
  - A-11 `208f750d`：`MCPToolInventoryCore/Store/Service/Sheet` + `MCPStore.setCachedTools` 全写入点接线/摘要基线/变更审查/accept 确认 + 桥/快照；`mcp-tool-inventory` **25/25**。
  - F-11 `7c4eef26`：`DPPAdapterHistoryDiffCore/Service/Sheet` + 历史只读快照 diff/风险 flags/截断 + Compare 入口/桥/快照；`dpp-adapter-history-diff` **25/25**。
  - W-12 `bc280f0c`：`TaskRunArchiveCore/Service/Sheet` + 元数据/脱敏内容导出（原子/不覆盖）+ cleanup preview/confirm + `AgentScheduler.removeRunRecords` + 桥/快照；`task-run-archive` **27/27**。
  - V-12 `1774ab2a`：`VideoLUTHealthCore/Service/Sheet` + 健康分类/去 hash8 逻辑名匹配/受管导入/全量校验一次 commit+undo/clear + 调色检查器提示/桥/快照；`video-lut-health` **36/36**。
  - I-11 `d998e791`：`ImagePresetPackCore/Service` + `desire-image-presets/1` 四类预设包/规范化/无效原因/冲突 rename/skip/replace/packHash + `ImagePresetLibrarySheet` + 四 Store import helper + 桥/快照；`image-preset-pack` **25/25**。
  - O-13 `886f7663`：`OfficeBackupHistoryCore/Service` 扩展 + delete/clear-invalid/export（路径守卫/流式复制/回读校验/原子换入）+ History Sheet 按钮/确认 + 桥；`office-backup-history-manage` **18/18**。
- 验证期修复提交：`8c9f51f6`（A-11 可空基线时间戳）、`59c2434b`（F-11 嵌套 `DesireProtocol.ProtocolAction` 类型限定）、`94d5729e`（I-11 `Result` 错误类型/冲突 action/本地化键冲突）、`804f8720`（harness/E2E 夹具与契约期望对齐）。
- 收口提交（CHANGELOG `[Unreleased]` 8 条 / What's New 0.9.40 / 本地化 / docs 回填 / 本稿 §14）见 `feat/v0.9.40` 顶部 docs commit。

### 14.2 验证矩阵（实测）

| 条目 | Harness（实际） | 定向 E2E（实际） | 相关回归（实际） |
|---|---|---|---|
| P-12 | `PromotionCalendarConflictsCore` 用例通过（全套 8901/0（含反馈修复新增检查）） | `promotion-calendar-conflicts` 33/33 | `promotion-readiness`、`promotion-sessions`、`promotion-accounts` 均通过 |
| B-11 | `DownloadLibraryCore` 18 项通过 | `download-library-repair` 28/28 | `download-relink` 23/23、`download-integrity` 14/14 通过 |
| A-11 | `MCPToolInventoryCore` 21 项通过 | `mcp-tool-inventory` 25/25 | `mcp-edit`、`mcp-catalog`、`mcp-reverse`（18/18）通过 |
| F-11 | `DPPAdapterHistoryDiffCore` 用例通过 | `dpp-adapter-history-diff` 25/25 | `dpp-adapter-history` 20/20、`dpp-adapter` 28/28 通过 |
| W-12 | `TaskRunArchiveCore` 用例通过 | `task-run-archive` 27/27 | `task-run-history` 13/13 通过 |
| V-12 | `VideoLUTHealthCore` 证明用例通过 | `video-lut-health` 36/36 | `video-project-relink` 32/32、`video-project-pack` 20/20、`video-lut-export` 17/17 通过 |
| I-11 | `ImagePresetPackCore` 用例通过 | `image-preset-pack` 25/25 | `image-brush-preset` 12/12、`image-export-integrity` 16/16、`image-filter-stack` 25/25、`image-batch-retry` 20/20 通过 |
| O-13 | `OfficeBackupHistoryCore` 扩展用例通过 | `office-backup-history-manage` 18/18 | `office-backup-history` 17/17、`office-conflict-coverage` 11/11、`office-source-conflict` 17/17、`docx-edit` 30/30、`pptx-edit` 27/27、`spreadsheet-writeback` 27/27 通过 |

- 收口时：`bash tests/run.sh` **8900/0**（反馈修复后 **8901/0**）（本地化 **9545** 键三语齐全、What's New **46** 条最新 **0.9.40**、routes/conventions/targeted/ignored/action-surface 等静态门全过）；Debug 构建（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Debug build CODE_SIGNING_ALLOWED=NO`）`** BUILD SUCCEEDED **` **0 警告**。
- 未跑：release-gates / Release 双架构构建 / `release.sh` / 190 / agent-eval / perf（按需，等用户说「发」后执行）；未推远端。

### 14.3 偏差与边界记录

- I-11 Core 在 Foundation-only/harness 边界内用只含预设字段值的 DTO（不含 `id/createdAt`）编码/解码；add 分配新 UUID，replace 保留现有 ID，旧 `/image/edit` 单类命令与内置画笔不变；名称截断、重复/无效/上限条目只跳过不半写。V-12 clear 会把仅剩 LUT 且其它调色全中性的 `colorGrade` 规范化为 nil（等价于无调色），有 exposure/其它字段时保留；整批一次 commit/undo。W-12 cleanup `remainingCount = runs.count - removedCount`、`protectedCount` 统计所有不满足过滤/终态条件的运行（按规划契约，不是按任务过滤后的子集）；导出默认仅元数据，内容可选脱敏+截断。A-11 只存摘要/风险不存描述或 schema 原文，连接失败不覆盖已有快照。F-11 不输出 sourceURL 原文仅 changed 布尔，忽略时间戳，不调用 restore。P-12 只改草稿 `plannedFor/updatedAt`，不发布不改状态。B-11 不写/不删下载文件，clear 只删 completed 非无痕缺失行且需确认。O-13 仅 `.docx/.pptx/.xlsx`，输出不能等于当前文件/`.bak`/历史目录，默认 `output-exists`，临时文件失败清理，不碰当前文档/`.bak`/其它条目。
- 测试环境：全部定向 E2E 后台/封闭实例、`--no-activate`；未触碰 `/Applications/Desire.app`；清理测试目录、假 MCP 进程与 `me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`。

### 14.4 后续候补（不丢弃）

分析/候补文档中未取但合理的候选继续保留在 `docs/ROADMAP-BACKLOG.md`：P-12 更丰富的运营日历联动/批量撤销、B-11 多目录扫描与更高上限、A-11 工具描述差异高亮与导出、F-11 一键跳转 F-10 Restore、W-12 CSV/Markdown 导出与定时归档、V-12 未引用 LUT 目录体检、I-11 旧单类预设包升级与选择导出、O-13 批量另存/历史容量策略等，后续按真实样本与证据逐步纳入后续迭代。


### 14.5 用户反馈修复（2026-12-19）

- `412155c9` `fix(browser): open plain window.open and target=_blank in tabs`：修正新窗口分类——只有 `windowFeatures` 显式声明 width/height/x/y 才走 `PopupWindowController`（crates.io OAuth 等仍保留真弹窗与 `window.opener`）；普通 `target=_blank` 与无尺寸 `window.open`（Google 搜索结果/广告等）统一转新标签；宿主转标签时短暂抑制页面弹窗探针的 null 误报；新增 `new-window-policy` E2E（7/7），更新 `network-monitor-gesture`（5/5）与 `popup-block`（20/20，补齐 v0.9.22 读响应体保留手势的期望），`tab-close-pinned` 8/8、`tab-restore-safety` 12/12、`tab-restore-forward` 16/16 全过；`tests/main.swift` 增加 `PopupPolicyCore.hasExplicitWindowFeatures` 检查（harness 8901/0）。
- `61c93496` `fix(tabs): suppress false renderer crash banner during suspension wake`：挂起清页后旧内容进程的延迟退出若落在唤醒恢复窗口内（`restoreRace`），改为静默重载并记诊断，不设 `contentProcessCrashed`、不显示“渲染进程崩溃——页面已自动恢复”横幅；真实崩溃与 10 秒循环保护不变。
- `1dbeb44e` `style(tabs): add circular hover background to tab close button`：标签关闭 X 在 hover 时叠加圆形底色并加深、命中区扩大到 20×20。
- `9553fa6a` `perf(settings): lazy-load settings sections and trim root observation`：`SettingsContainer` 改用 `LazyVStack`，`SettingsSection` 内容延迟到 body 求值；`SettingsView` 仅保留根部实际读取的 `settings` 观察，其余子 Store 由各自分区观察。Debug 实测设置窗口出现约 **0.78s → 0.26s**（`--activate` 同机单次测量；command 0.424s → 0.052s）。
- 复验：`bash tests/run.sh` **8901/0**（本地化 9545 键、What's New 46 条最新 0.9.40、全部静态门过）；Debug 构建 `** BUILD SUCCEEDED **` 0 警告；`popup-block` 20/20、`new-window-policy` 7/7、`network-monitor-gesture` 5/5、`tab-restore-safety` 12/12、`tab-restore-forward` 16/16、`tab-close-pinned` 8/8 通过；未推送/未发版。
- `6ac91660` `fix(selection): wrap in-place card actions so labels stay legible`：划词翻译/解释就地卡固定 340pt 宽下 6 个动作按钮被压缩成单字省略号，底部改为 `FlowRow` 自动换行 + 标签 `lineLimit(1).fixedSize()`，进度指示移入标题行，悬浮避让改为 `height - 336`；封闭实例中文选词“with TRAE”触发翻译卡实测 6 个按钮完整显示两行（AX 全标签、整窗截图目视），Debug 构建 0 警告。
- `46e5af24` `fix(webapps): replace custom header with native titlebar`：Web App 窗口去掉 `.hiddenTitleBar` + 自绘浏览器式工具条（会形成红绿灯在上、返回到关闭在下的双层头），只保留原生标题栏（红绿灯 + 页面标题），返回/前进/刷新/缩放/关闭由 `CommandBus`（仅 key 的 Web App 窗口）与触控板手势承担；`webapp-window` 27/27、`webapp-manifest` 11/11；封闭实例截图目视确认，Debug 构建 0 警告。

---

## 15. 发版记录（2026-12-19）

- 用户明确说「发」。`feat/v0.9.40`（`74ab664d`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.40` 回执提交 **`016121a2`**（针对提交 `74ab664d`：`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped）；`release/v0.9.40` 冻结提交 **`310bcc46`**（版本 0.9.40 / 构建 **681**，CHANGELOG/website zh/en/llms/sitemap 同步），已 ff 合回 main 并推送（发布时 main=`310bcc46`）。
- `scripts/release.sh 0.9.40`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）脚本内 `tests/run.sh` **8901/0**、本地化 **9545** 键、What's New **46** 条最新 0.9.40、`check-rust.sh`（fmt/clippy/test）全过、闸门回执/版本断言通过。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB…`，Team `F8JZTX6J52`）完成双架构 Release 构建（各 0 警告）与签名/打包/上传回验：arm64 `Desire-v0.9.40-macos-arm64.zip` **76,404,130 B** SHA-256 `a0c9a1dee00cb4dde82971e25be2b7f287280d6c66ee6c31a576aa61d0cdc6a7`；x86_64 `Desire-v0.9.40-macos-x86_64.zip` **80,240,172 B** SHA-256 `f2792b1e4abc0949c42739e4d5ae1e94a51c4abeaf640dbb292c8eb3491e4d42`；`SHASUMS256.txt` **195 B** SHA-256 `da21b802064230dfdb716dd1a3bfc88e8c405a1c8d2837f3accab79e4acf73df`；`rollout.json` **35 B** SHA-256 `fa3f225bb9af55bc18172320f8f40eb6f4886ffbc494ffa8c6dee18dc9a66d14`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）。
- tag `v0.9.40` → `310bcc46340419a7efaf8b74f9bc8a7c15589fc1`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.40 ；发版后回填 `ROADMAP.md`、`README.md`、`ROADMAP-BACKLOG.md`、`SIGNING.md`、`AGENT-HISTORY.md` 与本稿 §15。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/测试进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。
