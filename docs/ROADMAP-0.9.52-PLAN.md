# v0.9.52 规划稿（2026-12-24）—— 收得住 · 迁得全 · 改得稳

> **状态**：**已发版（2026-12-24，tag `v0.9.52` → `3ee9f252` / 构建 693 / 闸门回执 `c246d118`）**。分支 `release/v0.9.52` 已冻结并合回 `main` 推送；八项实现与验证见 §14、发版记录见 §15（harness 10821/0、新定向 E2E 138/138、稳定自签双架构 Release 各 10 条警告非阻塞、冒烟 48/48、本地化 11475 键）。规划提交见 `main` `87a6d870`。
> **基线**：v0.9.51 已发版（2026-12-24，tag `v0.9.51` → `2222a668` / 构建 692 / 闸门回执 `ba202eb5`）；规划时 `main` = `9a26345b`（发版回填 `306bfe70` 之后 2 个未发版修复：FULL ACCESS 徽章 `2d74ab7d`、Agent 窗口默认不透明 titlebar `9a26345b`），工作区 clean，`origin/main` 同步。本稿按 `9a26345b` 逐项 grep/读码复核并给出 `file:line`。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) §2.16 候补池与各版「后续路线」、[ROADMAP-0.9.51-PLAN.md](ROADMAP-0.9.51-PLAN.md) §12.2 候补池、§3 各主题方向、[VERSION-PLANNING.md](VERSION-PLANNING.md)。分析/候补只作取项辅助，不是事实结论或范围约束；本版新增候选登记 `docs/ROADMAP-BACKLOG.md` §2.17。
> **版本号规则**：0.9 段内按 patch 排 `0.9.52`；planning 提交只在文档/索引，不预占实现。
> **主题**：八主题各 1 项（① **B-25** 阅读列表迁移/导入导出与安全清空 / ② **A-23** 技能开关与停用门禁（**P0 旗舰**）/ ③ **F-23** DPP Studio 草稿库管理与草稿对比 / ④ **W-24** 定时任务原地编辑与无损更新 / ⑤ **V-24** VideoPro 未命名草稿按会话隔离与草稿恢复清单 / ⑥ **I-23** 图像批量修图逐图参数覆盖与取消后恢复 / ⑦ **O-25** XLSX 删除工作表引用安全改写为 `#REF!` / ⑧ **P-24** 运营账号健康检查结果持久化与批量检查）。贯穿 ⑨ 可靠性/质量与 ⑩ 可发现性随所有条目交付；⑪ DPP 盘点由 F-23 承担（不改协议/签名/优先级）；⑫ Website 本版无改版（发版日只做同步清单）；⑬ desire-tools 本版无 Rust 改动。
> **核实先于规划（已核实存在，不重复立项）**：阅读列表（`ReadingListItem.swift:4-30`、`ReadingListStore.swift:28-303`、`ReadingListFilter.swift`、`ReadingListTags.swift`、`ReadingListPanel.swift:64-113`）；Safari 书签解析与浏览器导入（`SafariBookmarksParser.swift:8-58`、`BrowserImportService.swift:123-219`、`BrowserImport.swift:6-85`）；技能库/契约/历史/效果（`SkillStore.swift:25-60,396-432,476-508`、`SkillHistoryCore/Store`、`SkillContractService`、`SkillEffectReportCore`、`AgentSkillsView.swift:540-670`、`AgentPromptBuilder.swift:121-130`、`BrowserToolProvider.swift:41-95`、`AgentSessionStore.swift:219,1578-1582,2504-2516,3254,3372,5133,5531`）；DPP Studio 草稿（`DPPStudioDraftCore.swift:8-140,452-554`、`DPPStudioDraftStore.swift:150-271`、`DPPStudioDraftService.swift:175-430`、`DPPStudioSheet.swift:754-830,1330-1480`、`DPPStudioDraftReviewSheet.swift`、`AutomationServer+DPPStudioDrafts.swift`）；定时任务编辑（`AgentScheduler.swift:24-152,301-353,365-400,511-557,653-666,798-810,1003-1050,1886`、`AgentTasksView.swift:604-1075,1083-1145`、`TaskConfigHistoryCore/Service`、`TaskConditionCore.validate`、`TaskDAGCore`、`AutomationServer.swift:1260-1289,8696`）；VideoPro 草稿（`VideoEditorStore.swift:50-75,353-355,585-620,2294-2374`、`VideoEditorDraft.swift:1-48`、`MultiTrackEditorView.swift:67-86,398-403,1693-1699`、`VideoProCommands.swift:48-53,509-526,576-577,691-702`）；图像批量修图（`ImageBatchEditManifestCore.swift:7-120,164-265`、`ImageBatchEditStore.swift:54-92,101-285,285-430,409+`、`ImageBatchEditCore.swift:18-86`、`JobDetailView.swift:14,90-100,348-364`、`ImageBatchEditManifestView.swift`、`ArtifactsPanel.swift:243-250`）；XLSX 结构/公式重写（`XLSXSheetStructureCore.swift:218-260,315-348,467-544`、`XLSXSheetStructureService.swift:295-400`、`XLSXFormulaRewriteCore.swift:7-56,165-460`、`SpreadsheetViewerView.swift:1024-1080`、`AutomationServer+V0948.swift:257-324`）；运营账号健康（`PromotionAccountHealth.swift:5-88`、`PromotionAccountHealthChecker.swift:7-80`、`PromotionView.swift:47-49,687-876`、`PromotionStore.swift:366-372`、`PromotionAccount.swift:6-45`、`PromotionIdentityHistoryStore.swift:1-75`、`AccountExecutionContextService.openScopedTab`）。以上仅作复用基础，本版只补明确缺口。
> **不做**：不新增同步域（服务端 19 域白名单固定）；**不新增 Agent 工具名**（`tests/check-capture-actions.py` 工具名夹具不变；F-23/W-24/P-24 只扩展现有桥/UI/参数，A-23 只改技能消费点）；不重开 App Sandbox；不引入第三方依赖；不做 Website 改版；不做 Rust/desire-tools 变更；不自动覆盖用户源文件；不把未确认的预览变成写操作；不自动发布/删除/改期；不宣称 L3/L4。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| # | 主题 | 基线成熟度（2026-12-24 `9a26345b`） | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础能力 | 高：阅读列表保存/标签/搜索/离线缓存/批量摘要；**无导出/导入/迁移**；Safari 导入把 Reading List 当书签文件夹；`Clear All` 无确认直接清条目+离线副本；`ReadingListItem` 无已读时间 | **B-25** 阅读列表导出/导入（`.desire-readinglist` + HTML 书签互认；预览去重/冲突 skip·replace/应用/一步 undo）+ Safari Reading List 导入正确归入阅读列表 + `Clear All` 确认 + 可选按筛选/未读/标签导出 | 阅读列表与书签互转、全文搜索/离线副本打包迁移、阅读进度跨设备修复 |
| ② | Agent 基础能力 | 高：技能库/契约/历史/效果/触发直通/同步；**技能无启停开关**，全部进提示词 `<skills>` 与 `useSkill`/`listSkills`/直通；▶ 记忆 `exportJSON()` 与 `importFacts(fromJSON:)` 形态不一致且导入预览只吃 Markdown | **A-23**（**P0 旗舰**）技能启用/停用：停用技能不进提示词/`useSkill`/`listSkills`/直通/精简；技能页切换与批量停用；持久化 `desire.skills.disabled`；只读桥；与技能同步/备份兼容 | 技能版本标签/批量导出包、记忆 JSON 备份导入、按任务模型路由、记忆分类筛选 |
| ③ | 浏览器 + Agent 融合 | 高：DPP 适配器签名/信任/更新预检/历史/Studio 草稿单条恢复；**20 条草稿只恢复当前 key 那一条**，无列表/切换/对比/清理；`DPPStudioDraftCore` 只有 draft-vs-installed diff | **F-23** Studio 草稿库：列出全部本机草稿（元数据）、恢复/切换、草稿↔草稿差异/风险对比、确认删除/清理损坏；复用 `DraftMeta`/`HistoryDiffCore`；不改安装/启用/签名语义 | DPP 适配器签名导出包、批量更新检查 UI、Studio 历史版本并排 |
| ④ | 自动化 | 高：任务/工作流五模式/时区/DST/触发决策/DAG/配置历史/运行历史；**任务创建后无法原地编辑**（`AgentTaskEditorSheet` 仅新建；改 prompt/时间需删了重建，丢 id/历史/链/依赖） | **W-24** 定时任务原地编辑（复用同一编辑器，`AgentScheduler.update` 保留 id/createdAt/运行态/webhook 密钥/链/依赖/历史，一次保存一次配置捕获）；编辑器补齐启用态、chain/依赖目标、挂载 Context Pack、步进（weekly）；桥 `POST /agent/tasks/update` | 任务分组/搜索、任务模板库、Webhook 条件 UI |
| ⑤ | VideoPro | 高：导出/Look/字幕/混音/备份/草稿恢复；**所有未保存工程共用 `"untitled"` 草稿键**（多标签/多窗口互相覆盖）；UI 新建/打开不更新 `projectFileURL`；无草稿清单/清理 | **V-24** 未保存草稿按会话隔离（`untitled-<sessionUUID>` + 旧 `untitled` 一次性迁移，对齐 ImagePro I-16）；UI `newProject`/`openProject` 同步项目归属；草稿恢复条显示会话工程标题；桥 `draft` 返回隔离键；草稿管理 Sheet（列出/恢复/丢弃/清理损坏） | 工程标签页切换器、工程内标题路径修复、导出队列持久化 |
| ⑥ | ImagePro | 高：批量水印逐图覆盖/批量修图 manifest/补跑/取消；**批量修图只有单一 `operation`**（无逐图 override）；取消后剩余项标 `cancelled` 且无恢复入口（仅补跑 failed）；无 `ImageBatchEdit` Sheet（仅 Agent/Artifacts 入口） | **I-23** 批量修图逐图参数覆盖（manifest v2：`Item.override` Optional + v1 兼容 + 有效参数解析 + 运行/补跑按项生效）+ 取消后「继续剩余项」（`resumeCancelled`：只重跑 `cancelled/pending`，保留 done 产物）；Overrides Sheet + 桥 | 批量修图 Job 详情列表化、多格式批量导出队列、修图前后对比视图 |
| ⑦ | 办公能力 | 高：XLSX 读写/结构增删改名/隐藏/公式重写/保护；**删除被引用工作表一律拒绝 `formula-reference`**，而 Excel 语义是删除并把引用改为 `#REF!`；跨表公式重写器只支持 rename | **O-25** XLSX 删除工作表引用安全改写为 `#REF!`：复用 `XLSXFormulaRewriteCore` 扫描器新增 `rewriteDelete`（普通/共享/数组/definedName/表公式/CF/DV；3D 与引号规范化；不支持载体 fail-closed 零写），桥/Viewer 删除确认前展示「将改写 N 处引用」，无确认仍拒；`formula-reference` 仅保留给无法安全改写的载体 | 图表/透视「删除公式重写」、工作表复制保留关系/图表、单元格锁定编辑 |
| ⑧ | 运营能力 | 高：日历/冲突/ICS/提醒/审计/身份历史；**账号健康检查结果只在 `@State` 内存**，按 host 键（同 host 两账号互相覆盖），离开页面/重启即失；无批量检查 | **P-24** 账号健康检查结果本地持久化（元数据白名单：state/detail/checkedAt/contextMode/bindingHashPrefix/code；按 `accountID+host`；上限 + 损坏回退 + `.bak`）+ 「Check All」顺序批量检查（限并发 1、可取消）+ 桥只读 list/clear | 健康检查定时提醒、竞品/提及来源健康、运营洞察展示 |
| ⑨ | 可靠性/质量 | 每版随交 | 所有项目五维证据（声明/配置→执行接线→可见结果→持久/重开→异常恢复）+ Core harness + 定向 E2E + 回归；fail-closed；零写回滚；旧数据缺键安全 | 持续 |
| ⑩ | 可发现性 | 每版随交 | 新 UI 进既有菜单/工具栏/Sheet、AX 标识、三语 Localizable；新桥端点进 `ep(...)`/`docs/BRIDGE.md`/`tests/check-routes.py`；新 Sheet 用 `DesireSheetScaffold`；`tests/targeted.json` 登记新面积 | 后续批次继续 |

### 0.2 范围守卫与容量裁剪

- **必做（不可整项裁）**：八主题各 1 项；A-23 作为 P0 旗舰先做 Day-0 与逐消费点清点；每项必须是真实用户闭环（不是只加按钮或只加接口）。
- **可裁剪顺序（容量不足由后往前顺延，须在主题地图/实施/发版记录明确记录，不得静默缺主题）**：P-24 → O-25 → I-23 → V-24 → F-23 → B-25。A-23、W-24 不整项裁；若 Day-0 发现风险超出：
  - A-23 缩为「停用技能不进提示词 `<skills>` + `useSkill`/`listSkills` 拒绝 + 技能页开关」；直通/精简/`/skills`/子代理/备份过滤可分批但必须全部覆盖或显式记录未覆盖面。
  - W-24 缩为「原地更新名称/prompt/周期/启用态/时区 + 保留运行态/链/依赖/密钥」；触发条件/Context Pack 编辑可顺延但不得宣称覆盖。
- **本版明确不做**：
  - B-25 不打包离线 `.webarchive`、摘要正文全文、阅读进度/已读状态或站点 Cookie；不导入任意 HTML 书签树（除 Safari Reading List 专项识别）；不自动联网抓标题/摘要；`Clear All` 只加确认不改同步 tombstone 语义。
  - A-23 不删除技能文件、不改技能同步载荷（停用是本地偏好，不同步）、不改 `SkillStore.skills` 的已安装集合语义（新增 `enabledSkills` 视图供消费点使用）、不改变技能触发/契约/历史/效果报告的既有结果、不自动停用。
  - F-23 不新增草稿加密/签名/云同步；不把草稿当作适配器安装/启用（仍走既有「保存为禁用草稿 + 显式启用」路径）；跨用户/跨设备草稿迁移不做；草稿对比只读、不自动合并/修复。
  - W-24 不改调度时钟/补跑/DAG 语义；不自动迁移/不重建任务（原地更新 id 不变）；不改 webhook token/签名密钥（保留现有）；builtin/工作流计划不走任务编辑 Sheet（保持原有 `scheduleWorkflow` 路径）；重命名不自动改 chainTo/dependsOn 引用（显式警告或拒绝，按 Day-0 核定）。
  - V-24 不改工程保存格式（`.dtl`/`.dtlpack`）与导出/渲染；不合并 ImagePro 草稿（仅对齐键语义）；不新增同步域；不改变单工程草稿恢复提示语气；草稿清理默认仅删未被任何工程 key 的孤儿草稿或用户确认后删。
  - I-23 不改像素算法/输出目录/命名规则；不覆盖源图；运行中作业拒绝改覆盖（`job-active`）；已 `done` 项不可改/不重跑；不把「继续剩余项」变成重跑 done 项；不改变基础批次默认参数语义；不新增 Agent 工具名（仅扩展现有 `batchEditImages` 参数可另评估，默认不加）。
  - O-25 不实现 `#REF!` 还原/撤销（保留 Office 备份历史即可回滚）；不处理图表/透视/OLE 等无法安全改写的载体（继续 `formula-unsupported` 零写）；不改 rename 路径、不改保护门禁、不解除密码；不改缓存/重算语义（沿用 `applyRecalc`）。
  - P-24 不存 Cookie/HTML/密钥/响应体；不自动定时检查/不自动切换账号/不发布；健康结论只作只读参考，不参与批准/发布授权；不改身份历史/绑定/Cookie；不新增通知。

### 0.3 已拍板 / 默认决策（用户未另行指示按此执行）

- 版本规划遵循 `docs/VERSION-PLANNING.md`：八主题各 1 项、贯穿随交、每项独立提交、不推送/不发版；本规划阶段只写文档与索引。
- **B-25**：新增纯逻辑 `ReadingListPortableCore`（Foundation-only，进 harness）：schema `desire-readinglist/1`（JSON）与 HTML 书签（Netscape `<!DOCTYPE NETSCAPE-Bookmark-file-1>`，重点互认 `ADD_DATE`/`TAGS`/`LAST_MODIFIED`）；条目白名单仅 `title/url/savedDate/isRead/summary/tags/urlHash`（不含 `cachedFile/cachedAt/progress/progressAt/updatedAt/id`）；导出支持「全部 / 仅当前筛选结果（含搜索/未读/离线/标签）/ 仅未读」；导入预览按规范 URL 分类 `new/duplicate/conflict/invalid`（duplicate=同 URL 已存在；conflict=同 URL 但标题/标签/摘要有差异，默认 `skip`、逐行可选 `replace`（更新 title/tags/summary，保留既有 id/已读/进度/离线缓存）；invalid=非 http(s) 或超长）并展示计数；应用要求 `planID + confirm:true` + 重算 hash/指纹（变化 `stale-plan` 零写），一次 `replaceAllForPortableApply` + `save()`，记录内存 undo（同 B-24 模式）；`Clear All` 加二次确认（`DesireSheetScaffold` 或 alert，含条目数与离线副本数，确认后仍调既有 `clearAll()` 保持 tombstone 语义）；`SafariBookmarksParser` 新增 `parseReadingList(plist:) -> [ImportedReadingListItem]` 或在 `BrowserImportService` 里把 `com.apple.ReadingList` 子树单独抽出为 `readingList: [ReadingListItemInput]`（预览计数 + 复选框「Reading List」默认勾，`perform` 写入 `ReadingListStore` 而不是书签树，去重按 URL；`Bookmarks` 的书签树不再含该列表）；桥 `POST /reading-list/export|preview|apply|undo` + `includeReadingList` 到 `/browser-import`（新端点放独立扩展文件，不改主 dispatch 大块）。
- **A-23**：`SkillStore` 新增 `@Published private(set) var disabledNames: Set<String>`（持久化 `AppPrefs.defaults` key `desire.skills.disabled`，JSON `[String]`），提供 `setEnabled(_:for:)` / `isEnabled(_:)` / `enabledSkills`（过滤 `skills`）与 `disabledNames` 清理（技能删除/重命名后 prune）；消费点统一改为 `enabledSkills`：提示词 `<skills>`（`AgentPromptBuilder.swift:121-130` 由输入方传），`useSkill`/`listSkills`（停用技能不可用、列表给「disabled」标注，`loadSkillText` 对停用技能返回 `Error: Skill '<name>' is disabled — enable it in Skills`），`triggerMatch`（停用不参与直通），`/skills` slash 命令，子代理 `subagentToolDefs` 提示，`scopedToolSpec`（停用不参与精简），`/skills` 列表与 `AgentDoctor`/备份只列/导出已启用？——备份仍导出全部技能文件（文件不变），仅提示词/工具面过滤；`SkillStore` 的停用集合不随技能同步域同步（由 `SyncSkills` 收集 `skills/` 文件，`disabled` 放偏好）；技能页卡片/右键菜单加启用开关与「Disable/Enable」、工具栏显示 `N disabled` 过滤；`GET /skills` 每项加 `enabled` 字段（不改变既有字段）；桥 `POST /skills/enabled {name, enabled}`；`promptStaticFingerprint` 纳入 `disabledNames` 哈希（否则同一轮内切换不刷新）；`SkillEffectReport`/`SkillContract` 仍对全部技能可用（只读体检不受停用影响）。
- **F-23**：`DPPStudioDraftCore` 新增 `DraftDiffResult` 之外的 `draftToDraftDiff(a: Draft, b: Draft)`（复用 `DPPAdapterHistoryDiffCore.diff(base: baseLabel/targetLabel)`，把两份草稿解析成 `DPPAdapter` 后对比；protocol-unreadable 单列；输出 `report/riskFlags/changeSummary/truncated`）；`DPPStudioDraftService` 新增 `listDetailed() -> [DraftMeta + installed/baseChanged/riskSummary]`、`diffKeys(aKey, bKey)`、`discard(key, confirm)` 复用既有 `bridgeDiscard`（必须 `confirm:true`）与 `DPPStudioDraftStore.list()`/`detail(key:)`；服务层不做删除以外的写；损坏/超限文件计 `skipped` 不阻塞（`loadWarning: partial-draft-store`）；UI：`DPPStudioSheet` 顶部 `actions` 区增加「Drafts…」按钮（数量角标）打开 `DPPStudioDraftLibrarySheet`（`DesireSheetScaffold` 720×600）：列表（名称/初始 host/baseName/更新时间/字节/是否 baseChanged/差异摘要胶囊）、行操作「Open」（加载该草稿到 Studio 表单并复用 `resumeDraft` 的字段装填，需先把当前未保存草稿按既有 autosave 逻辑 flush 或确认）、「Diff vs…」选择另一草稿或已装适配器（复用 `DPPAdapterHistoryDiffSheet` 渲染或 `DPPStudioDraftReviewSheet` 只读模式）、「Delete…」二次确认（`confirm`）、「Clean up corrupt」清损坏文件计数；列表为空给出空态；桥 `GET /dpp/studio/drafts/compare?a=&b=` 只读返回 diff/risk/changeSummary；`GET /dpp/studio/drafts` 元数据加 `baseChanged`（已有）与 `riskSummary`（不返回正文）。
- **W-24**：`AgentScheduler` 新增 `update(id: UUID, name: String, prompt: String, recurrence: Recurrence, isEnabled: Bool?, timeZone: String?, chainTo: String?, dependsOn: [String]?, trigger: ScheduledTask.TaskTrigger?, contextPackIDs: [UUID]?, deferInQuietHours: Bool?, retryLimit: Int?, dailyTokenBudget: Int?) -> Result<ScheduledTask, Failure>`（实现按字段白名单原地写，`id/createdAt/lastFiredAt/lastFiredAt 运行态/lastResult/lastTriggeredAt/lastBudgetNoticeDay/pendingSince/profileID/containerID/builtin/jobTemplate` 等保留；名称变更校验 DAG 图不破坏（`TaskDAGCore` 环/自指/未知）；webhook token/签名密钥沿用现值（不因 edit 重建）；重建/清空 trigger 时若 kind 与现值相同则保留 token/secrets，仅当显式切换 kind 才新建；`save()` 自动走 `TaskConfigHistoryStore.capture` 一次）；`AgentTaskEditorSheet` 支持可选 `editing: AgentScheduler.ScheduledTask?`：标题 `Edit Task`/`New Task`，预填所有字段（name/prompt/触发 kind+value+keywords+exclude+conditions+signing/timestamp、timeZone、deps、scheduleKind 支持 minutes/daily/weekly/monthly/once、deferQuiet、isEnabled、chainTo、contextPackIDs、retryLimit、dailyTokenBudget），保存走 `update`；任务卡（`AgentTaskCard`）options 菜单加「Edit…」打开同一编辑 Sheet；桥 `POST /agent/tasks/update {id|name, name?, prompt?, recurrence?...}` 与 `GET /agent/tasks` 返回字段不变（新增可选）；README/BRIDGE 记录；`/agent/tasks/create` 与 `scheduleTask` 工具不变。
- **V-24**：`VideoEditorStore.draftSourceKey` 改为 `projectFileURL?.path ?? "untitled-\(sessionID.uuidString)"`；`init` 的草稿检查在无 `projectFileURL` 时检查本会话键 + 一次性迁移旧 `"untitled"`（仅当本会话键不存在且旧文件存在，接管后删旧文件，对齐 `ImageEditorDraft.migrateLegacyUntitled`）；`newProject()` 内部 `noteProjectFile(nil)`（并把 `pendingDraftNotice=false`），`loadProject(from:)`/`saveProject(to:)`/`loadProjectPack` 统一维护 `projectFileURL`（UI 与桥同一条路，去掉桥里手动 `noteProjectFile` 的旁路）；`restoreDraft`/`discardDraft` 针对当前 `draftSourceKey`；新增 `VideoEditorDraft.list()` 列出草稿文件（key、modified、bytes、标题、`projectPath?`（从 .dtl 的 title/文件元数据无法还原路径时用 `VideoEditorDraftIndex` 旁路索引记录 key→title/projectPath，索引损坏回退扫描））；`VideoEditorDraftStore`（`ObservableObject` 或 static）提供 `listDrafts()`、`title(for:)`、`remove(key)`、`removeAllOrphans(liveKeys:)`；UI `MultiTrackEditorView` Project 区加「Drafts…」按钮打开 `VideoDraftLibrarySheet`（`DesireSheetScaffold` 560×460）：列表（标题/更新时间/大小/是否当前工程）、Open（载入草稿到当前会话，不自动写工程文件）、Delete（确认）、Clean Up（只删损坏 .dtl）；桥 `/video/edit draft op=list` 返回草稿列表（只元数据，不返回工程正文）；`draft op=status/save/restore/discard` 返回 `key` 为隔离键；旧 `"untitled"` 桥调用仍兼容（按当前会话键）。
- **I-23**：`ImageBatchEditManifestCore`：`version` 升为 2（`currentVersion = 2`，`legacyVersion = 1`）；`Item` 增加 Optional `override: Operation? = nil`（手写 `decodeIfPresent`/`encodeIfPresent`，旧 v1 文件缺键 nil）；`validate` 兼容 `version == 1 || version == 2`（v1 不因 version 被拒，读入后按 2 写出）；`effectiveOperation(for item, manifest)` = `item.override ?? manifest.operation`；`overrideValidation(for: operation)`（format 必须 supportedFormats、cutout 必须与 format 兼容、quality 0-1、longEdge 合理）；`setOverride(itemID:params:)`/`clearOverride`/`clearAllOverrides`/`setBaseOperation`（非终态/非运行中可改；done 项拒绝 `item-done`）；运行/补跑（`processItem` 的 `params/filterRaw/resolve` 改从 `effectiveOperation` 解析；无效 override 使该项失败 `invalid-override` 零输出）；`resumeCancelled`：新增 manifest `resumeIndices` = `cancelled ∪ pending`（仅上次作业被取消后剩余项；done/failed/skipped 不动），`ImageBatchEditStore.resume(jobID:) -> Result<RetryOutcome, RetryFailure>` 起新 Job（`retryOf` 原 job），只跑剩余项，保留 done 产物；`cancelPending` 仅在非 retry 取消路径继续标 cancelled；重试（`retryFailed`）保持只读 failed；UI：`ImageBatchEditSummaryView` 加「Continue Remaining (N)」按钮（`summary.cancelled + pending > 0` 且终态）、错误码 `invalid-override` 文案；`ImageBatchEditOverridesSheet`（`DesireSheetScaffold` 620×520）从 Job 详情或批量修图入口打开：列出 items 状态/有效参数来源（base/override/error）、Edit（format/quality/longEdge/cutout/adjust/preset）、Reset、Clear All；入口：ImagePro Canvas 菜单加「Batch Edit…」打开 `ImageBatchEditSheet`（folder/format/quality/longEdge/recursive/cutout/preset + Start，复用 Store.start）——或最小范围先只在 Job 详情给 Overrides/Continue；桥 `POST /image/batch-edit/override|override/clear|base-operation|resume`（新扩展文件）+ `/manifest` 返回 `version/override/effectiveSource`。
- **O-25**：`XLSXFormulaRewriteCore` 新增 `rewriteDelete(workbookXML:sheetParts:tableParts:otherParts:deletedSheet:newRef:"#REF!")`：复用现有 `rewriteFormula` 的 token 扫描，把 `Deleted!A1`/`Deleted!A1:B2`/`'Deleted'!A1`/3D `Sheet1:Deleted!A1`（3D 含被删表名）等改为 `#REF!`/`#REF!A1` 形式（按 Excel 语义：单格引用 → `#REF!`；区域引用 → `#REF!`；3D 范围断开按 Excel 行为或 fail-closed，Day-0 用最小样本核对并记录）；字符串/外部引用不动；definedName/表公式/CF/DV/共享/数组公式覆盖与 `rewriteRename` 同范围；图表/透视/外部链接等 `scanUnsupportedPart` 命中 → `formula-unsupported` fail-closed；`XLSXSheetStructureCore.delete` 新增 `rewriteReferences: Bool = false`（默认 false 保持旧调用语义，`true` 时不再以 `formulaReference` 预拒；若存在无法改写载体则 `formula-unsupported`）；`XLSXSheetStructureService.Op.delete(ordinal)` 改为 `delete(ordinal, rewriteReferences: Bool)`（默认 path：Viewer/桥显式 `confirm:true` + `rewriteReferences:true`，或沿用两段：先 preview 再 apply）；Service 增加 `deletePreview(path, ordinal) -> (referencingSheets:[String], referenceCount:Int, unsupported:[String])` 供确认弹层显示；Viewer 删除确认弹层：若有引用则显示「将改写 N 处引用为 #REF!」并需勾选确认；API `POST /documents/spreadsheet/sheet-op {"op":"delete","sheet", "confirm":true, "rewriteReferences":true}`（未传 `rewriteReferences` 时保持旧 `formula-reference` 拒绝，兼容旧 E2E `tests/v0948-deep-e2e.py:772-777`；或新增 `op:"delete-rewrite"` 更清晰——Day-0 定）；`Outcome` 返回 `formulaRewrite.stats` 并在 Viewer flash；写前 `.bak`/Office 备份/`unzip -t`/回读沿用；保护门禁（O-24）继续在最前。
- **P-24**：新增纯逻辑 `PromotionAccountHealthStoreCore`（Foundation-only）：`HealthRecord { accountID: UUID, host: String, state: String, detail: String, code: String?, contextMode: String?, bindingHashPrefix: String?, checkedAt: Date }`（白名单，无 Cookie/URL query/响应体）；`merge(records: new) -> [Record]` 按 `accountID+host` 取最新（同刻覆盖），每账号保留最近 1 条、总上限 200，按 `checkedAt` 倒序；`pruneDeletedAccounts(liveAccountIDs)`；`clear(accountID?)`；持久化 `DiskStore` key `promotion.accountHealth`（文件 `<dataDir>/storage/promotion.accountHealth.json`，写前 `.bak`、临时写+读回、损坏回退 `.bak` 并保留 corrupt 副本、`loadWarning`）；`PromotionAccountHealthStore`（`@MainActor ObservableObject`）读写/`record(assessment, accountID, host)`/`latest(accountID:host:)`/`clear`；`PromotionAccountHealthChecker.check` 返回不变（调用方写入 Store）；UI `PromotionView.dppOpsRow`：`accountChecks` 内存态改为 `@ObservedObject healthStore`，选择账号后展示持久化结果（含「checked at」相对时间 + stale 提示），「Check」保留；section 头加「Check All」顺序遍历启用的渠道+已选账号（并发 1、可取消、进度 N/M），每个结果即时落盘；账号删除时清理其健康记录（`PromotionStore.removeAccount` 调用 store prune）；桥 `GET /promotion/accounts/health`（只读，元数据）、`POST /promotion/accounts/health/clear {confirm:true, account?}`；不自动定时检查。

### 0.4 开放问题（不阻塞按默认开工）

1. B-25 导出格式：JSON 为主（含 tags/摘要/isRead/savedDate），HTML 为兼容书签管理器（`ADD_DATE`/`TAGS`）；是否同时支持 CSV——默认**不做**（tags 在 CSV 里丢失，且书签已各有 CSV）。若用户需要，可加 `title,url,tags,is_read,saved_date` 5 列。
2. B-25 Safari Reading List：`SafariBookmarksParser.parse` 当前把 `com.apple.ReadingList` 输出为名为 "Reading List" 的 folder（`SafariBookmarksParser.swift:19-23`）；本版新增独立 `parseReadingList`，书签树输出时把该子树排除（否则导入后书签里仍多一个重复文件夹）；`BookmarkImportService.importFromSafari()` 共用 parser，需同步排除该子树（回归 `main.swift:12105` 只测 BookmarksBar，不受影响）。
3. B-25 导入预览冲突语义：`duplicate`（同 URL 完全一致）与 `conflict`（同 URL 有差异）分开；`replace` 是否覆盖已读/进度——默认**不覆盖**（保留用户本地状态），仅更新 title/tags/summary。
4. A-23 停用技能是否仍可出现在「Skill Gallery/导入预览/契约体检」：是（只读设施不受影响）；只影响 Agent 运行时消费面。停用后 `useSkill` 的错误文案与是否提示可用技能列表——默认 `Error: Skill '<name>' is disabled — enable it in Skills`，不列其他技能名（避免诱导模型乱试）。
5. A-23 `SkillStore.enabledSkills` 与 `skills` 的公开字段：`skills` 保持全量（UI/历史/契约/备份用），新增 `enabledSkills`；`AgentSkillsView` 列表仍显示全部并带「Disabled」徽标；搜索可加 `state:` 过滤可后续。
6. F-23 草稿「Open」时当前 Studio 有未保存改动：默认先 flush 当前草稿（autosave）再装填，不弹确认（与既有 `resumeDraft` 一致）；若当前表单与任何草稿 key 无关（新建空白项），则直接切换。
7. F-23 草稿对比基准：默认选「另一草稿」或「已装适配器」二选一；结果用符号化 `changeSummary` + 结构化 diff 列表（复用 `DPPAdapterHistoryDiffSheet` 的渲染组件，若组件强耦合历史条目则新建只读 `DPPStudioDraftDiffSheet`，Day-0 定）。
8. W-24 重命名任务时 `chainTo`/`dependsOn` 引用：默认**拒绝改名**（`name-in-use-by-graph`/`rename-breaks-graph`）并提示先解开依赖，或提供「同步更新引用」选项；Day-0 用 `TaskDAGCore` 核验后二选一并写进测试。默认选**同时重写引用**（更像「编辑」而不是「删了重建」），但只重写本机任务内引用且保留 `TaskConfigHistory` 的 taskID。
9. W-24 编辑器支持周期：补齐 `weekly`（现有 `Recurrence` 五模式；Sheet 当前只有 minutes/daily/monthly/once，`AgentTasksView.swift:810-818`）；`once` 编辑后仍保持一次性，若时间已过去给出校验提示。
10. V-24 草稿清单来源：扫描 `VideoProDrafts/` 目录按 mtime 排序 + 旁路索引 `VideoProDrafts/index.json`（key→title/projectPath/updatedAt，损坏可重建）；不依赖工程正文标题（.dtl 可读但小文件可读 title，优先索引）。
11. V-24 是否把「未保存工程」重开时给一个 draft 提示条（已有 `pendingDraftNotice` 机制）扩展到显示标题——默认使用会话 `project.title`。
12. I-23 override 编辑界面：默认放在 Job 详情的 Overrides Sheet（以及批量修图入口旁的「Overrides…」按钮）；不要求用户在启动前逐图设置；运行前可编辑，运行中拒绝。
13. I-23 「继续剩余项」是否也覆盖上次失败项——默认**不**（失败留在 `failed`，仍由 `retryFailed` 处理）；「Continue」只补 `cancelled/pending`。
14. O-25 `delete-rewrite` 的 API 形状：默认保留 `op:"delete"` + `rewriteReferences:true`（未传 false → 旧 `formula-reference` 拒绝保持兼容），另提供只读 preview；`op:"delete"` 在 `rewriteReferences:false` 时对所有引用拒绝，旧 E2E 不变。
15. O-25 3D 引用含被删表（如 `Q1:Deleted!A1`）：Excel 行为为整个 3D 引用变 `#REF!`；默认按此实现并在 Day-0 用最小样本 + 手工开 Excel 核验；若不可确认则 fail-closed `formula-unsupported` 并记录。
16. P-24 健康记录保留策略：每账号每 host 1 条（最新），总上限 200；`check all` 并发 1 顺序执行（后台标签关闭后继续下一个），中途取消保留已完成项。

### 0.5 本版先决条件（`main` 上未发版修复纳入发布基线）

| 项目 | 提交 | 说明 |
|---|---|---|
| FULL ACCESS 徽章渲染 | `2d74ab7d` | Agent 原生 toolbar 自定义徽章 HStack(icon+Text)+padding 8+fixedSize；本版 A-23 技能页 toolbar 沿用该写法 |
| Agent 窗口默认 titlebar | `9a26345b` | NavigationSplitView 窗口 `titlebarAppearsTransparent=false` 保留 `fullSizeContentView`；本版 F-23/W-24/Agent 页面不改窗口 chrome |

---

## 1. ① 浏览器基础 B-25：阅读列表迁移/导入导出与安全清空（M）

### 1.1 用户场景

用户要把「稍后读」从旧 Mac / 旧浏览器带到新环境：现在阅读列表只能看、不能导出（除非整机备份），Safari 的 Reading List 导入后变成一堆书签文件夹，点「Clear All」没有确认就全清。用户希望：在阅读列表面板导出全部或当前筛选结果（JSON/HTML），导入前看到哪些是新的/重复的/冲突的，冲突可逐行 skip/replace，应用后可一步撤销；从 Safari 导入时 Reading List 正确进入阅读列表；清空前有确认并说明会清掉多少条目与离线副本。

### 1.2 现状依据（2026-12-24 `9a26345b` 复核）

- **EXISTS** 模型：`ReadingListItem { id,title,url,savedDate,isRead,updatedAt?,cachedFile?,cachedAt?,summary?,summarizedAt?,progress?,progressAt?,tags? }`（`apps/macos/Desire/Features/ReadingList/ReadingListItem.swift:4-30`）；标签逻辑 `ReadingListTags.normalize/parse/matches/all/toggling`（`ReadingListTags.swift`）；筛选 `ReadingListFilter.apply`（`ReadingListFilter.swift:23-45`）。
- **EXISTS** Store：`ReadingListStore`（`ReadingListStore.swift:5-354`）：`items`、`add(title:url:)` 按 URL 去重（`:28-36`）、`toggleRead`、`setTags/toggleTag`、`setSummary`、`setProgress`、`setCache/clearCache/cacheURL`、`cacheAll/cancelCacheAll`（`:192-260`）、`clearAll()`（`:295-303`，批量 tombstone + 删离线副本 + `items.removeAll()` + save）、`replaceForSync`、`load/save` DiskStore key `desire.readingList`、tombstone key `desire.readingList.deletions`。
- **EXISTS** UI：`ReadingListPanel`（`ReadingListPanel.swift:3-360`）工具条含离线缓存菜单、`Summarize All`、`Clear All`（`:103-104`，**无确认直接 `store.clearAll()`**）、Close；搜索/筛选/标签 chips；行右键菜单。无任何 Export/Import 入口（grep `export|import` 于 `Features/ReadingList/` 无命中）。
- **EXISTS** 导入管线：`BrowserImportSheet`（`BrowserImportSheet.swift:10-260`）勾选 Bookmarks / History / Homepage；`BrowserImportPreview { bookmarks:[Bookmark], history:[ImportedHistoryEntry], settings }`（`BrowserImport.swift:58-72`）；`BrowserImportReport`（`:74-85`）；`BrowserImportService.preview`（`BrowserImportService.swift:123-190`）与 `perform`（`:196-238`）只写 `BookmarkStore`/`HistoryStore`/`Settings`；`SafariBookmarksParser.parse` 把 `com.apple.ReadingList` 名映射为 "Reading List" 并作为普通 folder 输出（`SafariBookmarksParser.swift:19-23,36-46`）；`BookmarkImportService.importFromSafari()` 共用该 parser（`BookmarkImportService.swift:113-130`）。
- **EXISTS** 桥：`/reading-list` 系列（`AutomationServer.swift:652,675-682,795`）与浏览器导入桥（`:17089-17140` `importBrowsers/importPreview/importRun`）；备份域含 `readingList`（`BackupArchive.swift:24`、`BackupService.swift:71-73,298-310`，merge 只回填 title/url）。
- **MISSING** 阅读列表导出/导入/预览/冲突/undo、Safari Reading List 独立归属、`Clear All` 确认、按当前筛选导出。

### 1.3 设计契约

- **纯逻辑 `ReadingListPortableCore`（Foundation-only，进 `tests/run.sh` SOURCES）**：
  - `schema = "desire-readinglist/1"`；文件扩展名 `.desire-readinglist`（JSON，默认）；HTML 互认为 Netscape Bookmarks HTML 子集（`<DT><A HREF="..." ADD_DATE="..." TAGS="a,b">Title</A>`，嵌套 `<DL>` 可扁平化）。
  - `Entry`（手写 Codable）：`title: String`、`url: String`、`savedDate: Date?`、`isRead: Bool = false`、`summary: String?`、`tags: [String] = []`、`urlHash: String?`（规范 URL 的 SHA-256，可选校验）。**排除字段**：`id`、`cachedFile`、`cachedAt`、`progress`、`progressAt`、`updatedAt`、任何站点数据/正文。
  - `Pack`：`schema`、`createdAt`、`appVersion`、`count`、`items: [Entry]`、`checksum`（`sha256Hex(canonicalJSON(items))`，`.sortedKeys` 无空白，导出/导入同一编解码器）；上限 5000 条 / 2 MB。
  - 校验：`url` http/https、≤2048、无内嵌凭据（`url-credentials`）；`title` trim 后空则回退 host，截断 300；`tags` 归一（复用 `ReadingListTags.normalize`）≤30 个、各 ≤40；`summary` ≤2000。
  - `normalizedURL(_:)`：scheme/host 小写、去默认端口、去 fragment（保留 query？——保留 query，视为不同链接；写进 plan 说明）；去重键为规范化完整 URL。
  - `Plan`：`planID`、`packHash`、`storeFingerprint`（当前 items 的 `id|normalizedURL|title|isRead|tags|sha256(summary)` 排序哈希）、`entries: [PlanEntry]`、`counts(new/duplicate/conflict/invalid)`、`changed`。
  - `PlanEntry.status`：`new`（store 无同 URL）、`duplicate`（同 URL 且 title/tags/summary 等价）、`conflict`（同 URL 但 title/tags/summary 有差异，带 `existingID/existingTitle/differences:[title|tags|summary]`）、`invalid`（带 code：`invalid-url`/`url-credentials`/`invalid-title`/`too-long`）。
  - HTMLEntity decoder（`&amp;` 等）、ADD_DATE epoch 秒、TAGS 逗号分隔。
  - `parseHTML(_:) -> [Entry]`（宽容：忽略非 A 标签、嵌套层级，`ADD_DATE` 缺失用 nil）。
- **Service `ReadingListPortableService`（@MainActor）**：
  - `export(to url: URL, scope: Scope, format: Format, query: String, filter: ReadingListFilter, tag: String?, overwrite: Bool) -> Result<Receipt, Failure>`：`scope` = `.all | .filtered | .unread`；`filtered` 复用同一 `ReadingListFilter.apply`（与服务把 `ReadingListPanel` 的当前搜索/筛选/标签传进来）；写前检查扩展名（JSON 默认 `.desire-readinglist`，HTML 用 `.html`），存在且 `!overwrite` → `file-exists`；临时写 + 读回 + 校验 + 原子替换；不修改 store；零网络；返回 `count/bytes/sha256/path`。
  - `preview(packURL:) -> Result<Plan, Failure>`：读文件（JSON 或按扩展名/内容嗅探 HTML）→ 尺寸/条目上限 → schema/checksum → 校验 → 当前 store 指纹与分类；**零写、零网络**；整包错误：`invalid-schema`/`unsupported-version`/`pack-too-large`/`too-many-items`/`checksum-mismatch`/`empty-pack`/`read-failed`/`path-invalid`。条目级错误归 `invalid` 行。
  - `preview(html: String)`：与上同，供 HTML 预览（可选）。默认可只支持 `preview(packURL:)`（Day-0 决定是否暴露 inline）。
  - `apply(planID: UUID, confirm: Bool, resolutions: [Int: Resolution]) -> Result<ApplyReceipt, Failure>`：`confirm=true` 必需；重读 pack + 重算 hash + 重算 store 指纹（变化 `stale-plan` 零写）；`new` 生成新 `UUID`，`savedDate` 保留 pack 值（缺省 now）、`isRead` 保留；`duplicate` 跳过；`conflict` 默认 `skip`，`replace` 仅更新既有条目的 `title/tags/summary`（保留 `id/isRead/progress/cachedFile/cachedAt/savedDate`）；`invalid` 跳过；按 `savedDate` 降序插入（与 `add` 的展示顺序一致）；一次 `replaceAllForPortableApply` + `save()`；记录 `beforeItems` 到内存 `lastReceipt`；失败零写；不调用 `remove()`/不删离线缓存。
  - `undo() -> Result<UndoReceipt, Failure>`：恢复 `beforeItems` 精确快照并 `save()`；内存 receipt 重启失效 → `undo-unavailable`；不删离线缓存文件。
  - `clearAllConfirm` 仅是 UI 层确认；确认后调既有 `store.clearAll()`（保留 tombstone 同步语义）。
- **Safari Reading List 导入**：`SafariBookmarksParser` 新增 `parseReadingList(plist:) -> [(title: String, url: String)]`（从 `com.apple.ReadingList` 节点抽 leaf http/https，标题取 `URIDictionary.title` 回退 `Title`）；`parse(plist:)` 改为跳过 `com.apple.ReadingList` 节点（书签树不再混入；不影响其他文件夹）；`BrowserImportPreview` 增加 `readingList: [(title: String, url: String)] = []` 与 `readingListCount`；`BrowserImportSheet` 增加复选框 `includeReadingList`（默认按 `readingListCount > 0` 勾选）；`BrowserImportService.perform(..., readingListStore: ReadingListStore?, includeReadingList: Bool)` 写入 `readingListStore.add(title:url:)`（既有去重按 URL；已存在跳过计入 skipped）并在 `BrowserImportReport` 增 `readingListImported/readingListSkipped`；`BookmarkImportService.importFromSafari()` 因共用 parser 自动不再把阅读列表当书签；桥 `importPreview` 增 `readingList` 计数、`importRun` 增 `readingList` 布尔并传入 `readingListStore`。
- **UI（`ReadingListPanel`）**：
  - 工具条新增「Export…」菜单（全部 / 当前筛选结果 / 仅未读；JSON / HTML），AX `readingList.export`。
  - 「Import…」按钮（选 `.desire-readinglist`/`.html`）打开 `ReadingListImportSheet`（`DesireSheetScaffold` 620×560）：Choose File… → 预览计数胶囊（New / Duplicate / Conflict / Invalid）；列表行（标题/host/状态/差异摘要；冲突行 Skip/Replace 选择）；Apply 仅在 preview 有效时启用，点击二次确认；成功后显示 receipt + `Undo Import`；AX `readingList.import.sheet`、`.choose`、`.apply`、`.confirmApply`、`.undo`、`.close`。
  - `Clear All` 改为弹出确认（标题/说明「将清空 N 条阅读列表条目与 M 份离线副本，并同步删除」+ 取消/清空），AX `readingList.clear.confirm` / `readingList.clear.cancel`；确认后走既有 `store.clearAll()`。
  - 三语文案，新键检查省略号/大小写撞键。
- **桥（独立扩展 `AutomationServer+V0952.swift` 或并入现有 reading-list 扩展文件）**：
  - `POST /reading-list/export {path:string, scope?:all|filtered|unread, format?:json|html, query?:string, filter?:all|unread|offline, tag?:string, overwrite?:bool}` → `{ok, path, count, bytes, sha256, format}`。
  - `POST /reading-list/import/preview {path:string}` → `{ok, planID, packHash, storeFingerprint, counts, entries:[…]}`。
  - `POST /reading-list/import/apply {planID:uuid, confirm:true, resolutions?:[{index,action:"skip"|"replace"}]}` → `{ok, added, replaced, skipped, invalid, undoAvailable}`。
  - `POST /reading-list/import/undo {}` → `{ok, restored, count}`。
  - 浏览器导入桥 `importPreview`/`importRun` 新增字段（既有字段不变）。
  - 全部进 `ep(...)`、`docs/BRIDGE.md`、`tests/check-routes.py`。
- **持久化**：不新增 UserDefaults/同步域；只写导出文件与既有 `desire.readingList`；`ReadingListItem` schema 不变；导入的 `replace` 不新增字段。

### 1.4 状态机、真值表与错误码

状态机：`idle → previewing → previewReady(planID, packHash, fingerprint) → applying → applied(receipt) → undone`；错误从 `previewing/applying` 回 `idle` 或保留上一 preview（应用失败不改 store）；`stale-plan` 后需重新预览。

| 条目场景 | store 同 URL | 比较字段 | 预览状态 | 默认动作 | `replace` 动作 |
|---|---|---|---|---|---|
| 新链接 | 无 | - | `new` | 新增（新 UUID，保留 savedDate/isRead/summary/tags） | - |
| 同 URL 完全一致 | 有 | title/tags/summary 等价 | `duplicate` | 跳过 | - |
| 同 URL 标题/标签/摘要有差异 | 有 | 有差异 | `conflict` | `skip` | 更新 title/tags/summary；保留 id/isRead/progress/cachedFile/savedDate |
| 非 http(s) / 内嵌凭据 / 超长标题 | 任意 | - | `invalid` + code | 跳过 | - |
| 包内重复 URL | - | - | 整包失败 `duplicate-in-pack` | - | - |
| checksum 不符 | - | - | 整包失败 `checksum-mismatch` | - | - |

| 操作 | 前置 | 结果 |
|---|---|---|
| export scope=filtered | 面板传 query/filter/tag | 仅写筛选结果；0 条时仍写出空包（count=0）或 `empty-export`？默认写出空包 + count 0（与书签导出一致） |
| export 路径已存在 | `overwrite=false` | `file-exists`，零写 |
| preview | 任意 | 零写；返回 planID；不改 store/网络 |
| apply 缺 confirm | - | `confirm-required`，零写 |
| apply plan 过期（store/pack 变化） | - | `stale-plan`，零写，需重预览 |
| apply resolutions 非法 index/action | - | `invalid-resolution`，零写 |
| apply 无可写条目（全 skip/duplicate/invalid） | - | `nothing-to-apply`，零写 |
| undo 无 receipt | - | `undo-unavailable` |
| Clear All 取消确认 | - | 零变化 |

错误码：`invalid-schema`、`unsupported-version`、`pack-too-large`、`too-many-items`、`checksum-mismatch`、`duplicate-in-pack`、`empty-pack`、`invalid-url`、`url-credentials`、`invalid-title`、`too-long`、`path-invalid`、`read-failed`、`file-exists`、`write-failed`、`confirm-required`、`plan-not-found`、`stale-plan`、`invalid-resolution`、`nothing-to-apply`、`undo-unavailable`、`apply-failed`。

### 1.5 UI 线框（文字）

```
Reading List 工具条
┌──────────────────────────────────────────────────────────────┐
│ [⬇ Cache ▾] [✨ Summarize All] [Export ▾] [Import…] [Clear All] [Close] │
└──────────────────────────────────────────────────────────────┘
Export 菜单：All Items (JSON) / Current Filter (JSON) / Unread Only (JSON)
             All Items (HTML) / Current Filter (HTML)

Clear All 确认
┌──────────────────────────────────────────────┐
│ Clear Reading List?                          │
│ This removes 42 saved items and 6 offline    │
│ copies, and deletes them from other devices. │
│                    [Cancel]  [Clear All]     │
└──────────────────────────────────────────────┘

Import Reading List（DesireSheetScaffold 620×560）
┌──────────────────────────────────────────────────────────────┐
│ [Choose File…]  my-reading.desire-readinglist                │
│  New 3   Duplicate 2   Conflict 1   Invalid 0                │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ Design Systems      example.com/a      New               │ │
│ │ Regex Guide         example.com/b      Duplicate         │ │
│ │ Old Title           example.com/c      Conflict  title:…  │ │
│ │                                         [Skip ▾] [Replace] │ │
│ │ javascript:alert(1)                    Invalid (invalid-url)│ │
│ └──────────────────────────────────────────────────────────┘ │
│                               [Cancel]  [Apply Import…]       │
└──────────────────────────────────────────────────────────────┘
结果：✓ Imported 3 · replaced 1 · skipped 2   [Undo Import]
```

### 1.6 性能与安全预算

- Core 纯函数 O(n log n)，n ≤ 5000；pack ≤ 2 MB；preview/apply 读取/哈希 < 100 ms；不联网、不读 `WKWebsiteDataStore`、不抓页面标题/摘要。
- 导出/应用/撤销仅读写 `desire.readingList` 与单个 pack 文件；不读 `ReadingListCache/` 离线文件（只统计数量用于 Clear All 确认）；不使用 `UserDefaults.standard`。
- 安全：拒绝非 `.desire-readinglist`/`.html` 导出目标、拒绝目标符号链接；`url` 仅 http/https 且拒绝内嵌凭据；HTML 解析不做任意 JS/CSS 执行（纯文本扫描）；`replace` 需逐行选择 + 应用二次确认；失败零写；undo 精确恢复。
- 隐私：阅读列表 URL 可能含隐私 query，导出文档提示用户自行保管；pack 不含页面正文/离线副本/摘要以外的内容。

### 1.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `ReadingListPortableCore.swift`：schema/Entry/Pack/校验/规范化 URL/checksum/Plan 分类/apply 计划/undo 快照/HTML 解析编码；`tests/run.sh` SOURCES + `tests/main.swift` `testV0952Core` 分节 | harness：JSON roundtrip；HTML 解析/编码（ADD_DATE/TAGS/实体）；排除字段永不出现（无 cachedFile/progress/id/updatedAt）；非 http(s)/内嵌凭据/超长拒绝；重复 URL 整包拒绝；checksum 篡改；new/duplicate/conflict/invalid 分类；replace 保留 id/isRead/progress 的纯计划；顺序与 undo 快照；上限 |
| Store/Service | `ReadingListStore` 增加 `replaceAllForPortableApply(_:)` 单次保存与 `itemsSnapshotForPortable()`；`ReadingListPortableService` export/preview/apply/undo；`SafariBookmarksParser.parseReadingList` + `parse` 跳过 ReadingList；`BrowserImportPreview/Report/Service` 接入 readingList | Service 路径经桥 E2E；单次 `save()`；stale/confirm/resolutions；undo 恢复精确快照；重启后 undo 不可用；Safari fixture 预览计数正确且书签树不含 ReadingList |
| UI | 工具条 Export 菜单/Import 按钮/`Clear All` 确认；`ReadingListImportSheet`（`DesireSheetScaffold`）+ 三语/AX；离屏快照 | 新增 `tests/reading-list-migration-e2e.py` 并登记 `reading-list-migration`：≥14 checks（导出全部/筛选/未读、文件布局、字段白名单、预览分类、重复 skip、冲突 skip+replace 保留本地状态、undo、stale/confirm/checksum、Clear All 取消零变/确认清空、Safari Reading List 预览与导入归入阅读列表且书签树不含）；AX 快照；本地化/格式/Sheet 检查通过 |
| 回归 | 既有阅读列表/缓存/导入 | `reading-list-cache`、`backup` 相关 area 通过；`tests/main.swift` `testBrowserImportParsers`/`testReadingListFilter`/标签测试通过；`bookmarks` 导入不受影响 |

**依赖与批次**：无前置依赖；Core（批 1）→ Service/Safari 解析/桥（批 2）→ UI/E2E（批 3）；与 A-23 无共享代码。

### 1.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 用户误以为导出包含离线正文/摘要全文 | Sheet/菜单文案明确「只导出标题、链接、标签、摘要文字与已读/保存时间；不含离线副本与正文」；字段白名单测试 |
| Replace 覆盖用户本地改动 | 默认 `skip`；仅更新 title/tags/summary，保留 id/已读/进度/离线缓存；逐行选择 + 二次确认；一步 undo |
| Safari parser 改动破坏书签导入 | 只排除 `com.apple.ReadingList` 子树（其余路径不变）；回归 `main.swift:12105` 与书签导入 E2E |
| Clear All 误触仍丢数据 | 确认弹层明示条目数与离线副本数；取消零变；不改变 tombstone 语义 |
| 导入 pack 被手改/损坏 | schema/checksum/上限/URL 校验；整包或行级失败；预览零写；错误码清晰 |
| 大列表卡主线程 | 上限 5000/2 MB；导出/导入在后台执行（Service async），主线程只更新 UI |

---

## 2. ② Agent 基础 A-23：技能开关与停用门禁（M，P0 旗舰）

### 2.1 用户场景

用户装了一批技能（自带画廊、导入、蒸馏候选），大部分与自己无关。现在所有技能都会进入系统提示词的 `<skills>` 清单（最多 30 条）、`useSkill`/`listSkills` 可见、达到阈值后会直接触发「重复指令直通」自动加载，甚至参与按技能精简工具定义。用户希望像工具开关一样把不需要的技能停用（不删除文件），停用后模型看不到、不能加载、不会被直通；随时可重新启用，技能历史/契约/效果报告仍可查看。

### 2.2 现状依据（2026-12-24 `9a26345b` 复核）

- **EXISTS** 技能存储：`SkillStore.shared`（`SkillStore.swift:19-60`）单一 `@Published private(set) var skills: [Skill]`（`:73`），`Skill` 结构含 `name/description/url/directory?/sourceURL?/contentHash?/vars/declaredTools?`，**无 enabled/disabled 字段**；`reload()` 无条件加载全部 `.md`/目录（`:396-432`）；`body(for:)` 取盘上正文（`:547-550`）；持久化仅 `usageMetaKey`（`:80`）与 `sourceMetaKey`（`:373`），无停用集合。
- **EXISTS** 技能消费点（grep `SkillStore.shared.skills` 全仓）：
  - 提示词清单：`AgentSessionStore.swift:3254` `let skills = SkillStore.shared.skills.map { ($0.name, $0.description) }` → `AgentPromptBuilder.compose` 的 `<skills>` 段 `prefix(30)`（`AgentPromptBuilder.swift:121-130`）；子代理同样 `AgentSessionStore.swift:5133`；静态层缓存指纹只含 `SkillStore.shared.skills.count`（`:3372`）。
  - `useSkill`：`BrowserToolProvider+DOMTools.swift:2192-2209` → `BrowserToolProvider.loadSkillText(name:inputs:)`（`BrowserToolProvider.swift:41-95`，按 `skills.first(where:)` + `body(for:)`，失败返回 `Error: Skill not found: … Available: …`）。
  - `listSkills`：`BrowserToolProvider+DOMTools.swift:2235-2246` 列出全部 `skills`。
  - 直通：`SkillStore.triggerMatch(for:)`（`SkillStore.swift:219-229`）候选来自全部 `skills`；`AgentSessionStore.preloadSkillIfRepeated`（`:2504-2520`）要求 `skills.first(where:)` 命中且无 vars。
  - `/skills` slash 命令：`AgentSessionStore.swift:1578-1582` 列出全部技能。
  - 按任务精简工具：`SkillStore.scopedToolSpec(for:)`（`:174-181`）只查 `skills`；`AgentSessionStore.swift:5531` 纠正补丁取 `skills.first(where:)`。
  - 体检/列表/备份：`AgentDoctor.swift:170`、`BackupService.swift:529`、`AgentSessionStore.swift:1581`（slash）、`AutomationServer+AgentData.swift:2666-2684` `listSkills()` 桥、`SkillContractService`、`SkillEffectReport*`、`SkillHistoryStore` 均用全量 `skills`。
- **EXISTS** 技能页：`AgentSkillsView`（`AgentSkillsView.swift:19-230`）`@ObservedObject store = SkillStore.shared`，`filtered` 只按 searchText 过滤；`AgentSkillCard`（`:550-710`）卡片显示名称/描述/风险/健康，右键菜单 Use/Edit/Export/Share/Check Updates/Version History/Contract/Show in Finder，**无启停入口**；工具栏 Import/Gallery/Effect Report/New Skill（`:306-400`）。
- **MISSING** 停用状态模型与持久化、`enabledSkills` 视图、各消费点过滤、技能页开关/批量操作、`GET /skills` 的 `enabled` 字段与 `POST /skills/enabled` 桥、`promptStaticFingerprint` 对停用集合的敏感性。

### 2.3 设计契约

- **模型/Store（`SkillStore.swift` 扩展；纯逻辑可抽 `SkillGateCore` Foundation-only 进 harness）**：
  - `SkillGateCore`：`disabledNames(_ raw: [String]) -> Set<String>`（trim、去空、去重、保留大小写但匹配不区分大小写？——默认按精确技能名（技能名唯一且已排序），持久化原始名）；`prune(disabled: Set<String>, existing: [String]) -> Set<String>`（删除不存在技能名）；`partition(skills: [String], disabled: Set<String>) -> (enabled: [String], disabled: [String])`；`isBlocked(_ name: String, disabled: Set<String>) -> Bool`；`fingerprint(disabled: Set<String>) -> String`（排序后 SHA-256 前缀）。
  - `SkillStore`：`@Published private(set) var disabledNames: Set<String>`（初始化 `loadDisabledNames()`，key `desire.skills.disabled` 存 `[String]` JSON 于 `AppPrefs.defaults`，损坏/非数组回退空）；`var enabledSkills: [Skill] { skills.filter { !disabledNames.contains($0.name) } }`；`func isEnabled(_ name: String) -> Bool`；`@discardableResult func setEnabled(_ enabled: Bool, name: String) -> Bool`（不存在返回 false；写入/移除 + `saveDisabledNames()`）；`func setEnabled(_ enabled: Bool, names: [String]) -> Int`；`reload()` 末尾 `disabledNames = SkillGateCore.prune(disabled: disabledNames, existing: skills.map(\.name))`（删技能/改名自动清停用项，有变化时回写）；`triggerMatch` 只遍历 `enabledSkills`；`scopedToolSpec(for:)` 对停用技能返回 nil。
  - 停用集合**不随技能同步域同步**（`SyncSkills` 只扫 `skills/` 文件）；`sourceMeta` 不改；技能文件本身不动。
  - 语义：`skills` 仍是全量（UI 列表/历史/契约/效果报告/备份/同步用）；**所有 Agent 运行时消费点改用 `enabledSkills`**：
    - `AgentSessionStore.swift:3254` 与 `:5133` → `SkillStore.shared.enabledSkills.map`；
    - `BrowserToolProvider.swift:41-95` `loadSkillText`：开头 `guard SkillStore.shared.isEnabled(name) else { return Self.fail("Skill '\(name)' is disabled — enable it in Skills") }`（先于 not-found；`useSkill` 的 missing-name 错误中的 Available 列表也改用 `enabledSkills`）；
    - `BrowserToolProvider+DOMTools.swift:2192-2209` `useSkill` 错误里的 Available 用 `enabledSkills`（成功路径经 `loadSkillText` 自动拒绝）；
    - `:2235-2246` `listSkills` 只列 `enabledSkills`（若全停用给「No enabled skills installed」）；
    - `AgentSessionStore.swift:1578-1582` `/skills` slash 只列 `enabledSkills`（可附 `N disabled` 计数但不列名字）；
    - `AgentSessionStore.swift:2504-2520` 直通候选来自 `triggerMatch`（已过滤）+ 命中后 `skills.first(where:)` 保留（若停用则 `triggerMatch` 不会命中；双保险检查 `isEnabled`）；
    - `AgentSessionStore.swift:5531` 纠正补丁跳过停用技能；
    - `promptStaticFingerprint`（`:3360-3379`）把 `String(SkillStore.shared.skills.count)` 改为含 `SkillStore.shared.disabledFingerprint`（enabled 集合指纹），保证同一轮内切换停用即时刷新静态层（若跨轮缓存仍在）。
  - `AgentSkillsView`：卡片增加禁用态徽标（`Disabled` 胶囊，卡片降透明度）；右键菜单加「Disable」/「Enable」；卡片点击仍可预览正文（只读）；工具栏（`AgentSkillsView.swift:306-400`）加 `N disabled` 过滤 chip 或 menu（All / Enabled / Disabled）；搜索不变；批量操作（多选暂不做，单条切换即可；若加「Disable all non-matching」在菜单里需二次确认——默认不做）。
  - `GET /skills`（`AutomationAgent+AgentData.listSkills`）每项增加 `"enabled": Bool`（既有字段不变）；`POST /skills/enabled {name:string, enabled:bool}` → `{ok, name, enabled, disabledCount}`（未知技能 `error: "no such skill"`）；`reload` 后保持。
  - 不新增 Agent 工具名（工具名夹具不变）；技能页/桥/本地化三语；`SkillStore.enabledSkills` 是唯一过滤视图。
- **持久化**：仅 `AppPrefs.defaults` key `desire.skills.disabled`（`[String]` JSON，`decodeIfPresent` 容错）；不新增同步域；不写技能目录。

### 2.4 状态机、真值表与错误码

状态机（每技能）：`enabled` ⇄ `disabled`（切换即时持久化并触发 `skills`/`disabledNames` 发布；`reload()` 后按名字保留停用，技能删除后 prune）。

| 动作/场景 | 技能状态 | 结果 |
|---|---|---|
| `setEnabled(false, name)` | enabled | `disabledNames` 加入 name；持久化；`enabledSkills` 移除；提示词/useSkill/listSkills/直通/精简均不可见 |
| `setEnabled(false, name)` | disabled | 幂等，不重复写 |
| `setEnabled(false, 不存在)` | - | 返回 false，零写 |
| `setEnabled(true, name)` | disabled | 从集合移除；持久化；立即恢复所有消费面 |
| `reload()` 后 | disabled | 名字仍在技能列表 → 保持停用；名字已删/改名 → prune 并回写 |
| `useSkill(name)` | disabled | `Error: Skill '<name>' is disabled — enable it in Skills` |
| `listSkills` | 全 disabled | `No enabled skills installed` |
| 直通命中阈值 | disabled 技能有触发样本 | 不参与 `triggerMatch` |
| 提示词构建（同一轮内切换） | - | `promptStaticFingerprint` 变 → 重建 `<skills>` |
| 技能同步域 | - | 只同步 `skills/` 文件；停用偏好不随同步（另一端各自设置） |
| 备份/恢复 | - | 备份仍导出全部技能文件；停用偏好不在备份域内（可后续） |

错误码：`Error: Skill '<name>' is disabled — enable it in Skills`（工具文本，沿用 `Error: ` 前缀）；桥 `POST /skills/enabled` 失败 `error: "no such skill"`；无新持久化错误码（坏偏好回退空）。

### 2.5 UI 线框（文字）

```
技能页（AgentSkillsView）
┌──────────────────────────────────────────────────────────────┐
│ Skills  [🔍 Search…]   [All ▾]   [Import][Gallery][Effect Report][+ New]│
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ 📄 mux-audio-video                       [DIR] [⚠ risk]   │ │
│ │ 用 ffmpeg 合成视频轨与音频轨                                │ │
│ │ 右键：Use / Edit / Disable / Export / Share / …           │ │
│ ├──────────────────────────────────────────────────────────┤ │
│ │ 📄 old-scraper                [Disabled]                 │ │   ← 降透明度 + Disabled 胶囊
│ │ 抓取旧站点（已停用）                                        │ │
│ │ 右键：Enable / Preview / Edit / …                         │ │
│ └──────────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────────┘
```
`All / Enabled / Disabled` 过滤下拉；卡片右键菜单 `Disable`/`Enable`；AX `skill.toggle.<name>`、`skill.disabled.badge`、`skills.filter`。

### 2.6 性能与安全预算

- 停用集合为内存 Set（≤ 数百项），消费点过滤 O(1)/技能；`promptStaticFingerprint` 仅多一次排序哈希（≤ 1 ms）。
- 持久化 1 个偏好键（JSON 数组，≤ 几 KB）；`reload()` 时 pruned 一次写回。
- 不读取技能正文（除既有 `triggerMatch` 读 frontmatter 的显式样本）；不联网；不修改技能文件或同步载荷。
- 安全：停用仅收窄 Agent 能力面，不会放宽任何审批/权限；停用技能不可经 `useSkill`/直通绕过；`loadSkillText` 是所有加载路径的唯一入口（含直通），在此拦截最稳。

### 2.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `SkillGateCore.swift`：disabled 归一/去重/prune/partition/isBlocked/fingerprint；`tests/run.sh` SOURCES + `testV0952Core` 分节 | harness：归一/去重/空/大小写；prune 删除不存在项；partition；fingerprint 稳定排序；坏偏好回退 |
| Store | `SkillStore` disabledNames/enabledSkills/isEnabled/setEnabled/reload prune/triggerMatch 过滤/scopedToolSpec 过滤；`promptStaticFingerprint` 纳入 | 单测/桥 E2E：启用→停用→`GET /skills` enabled 字段变化；`reload` 后保持；删技能后 prune；`POST /skills/enabled` 幂等/未知技能拒绝；持久化重启保留 |
| 消费点 | `Bundle` 接线：`AgentSessionStore`（3254/5133/3372/1578/2504/5531）、`BrowserToolProvider.loadSkillText`、`+DOMTools` useSkill/listSkills、`triggerMatch` | E2E（scripted/假端点或桥）：停用技能不进提示词 `<skills>`（用假端点抓请求体断言）；`useSkill` 返回 disabled 错误；`listSkills` 不含；`triggerMatch` 不命中；重新启用后恢复；其它启用技能不受影响 |
| UI/桥 | `AgentSkillsView` 徽标/右键开关/过滤；`GET /skills` enabled；`POST /skills/enabled`；三语/AX；离屏快照 | 新增 `tests/skill-toggle-e2e.py` 并登记 `skill-toggle`：≥12 checks（列表 disabled 字段、开关持久化跨 reload、useSkill/listSkills/触发直通/提示词断言、effect report 仍含停用技能、未知技能/幂等、快照）；本地化/格式/Sheet 检查通过；`check-capture-actions.py` 工具名不变 |
| 回归 | 技能既有功能 | `skill-contract`、`skill-history`、`skill-tree-history`、`skill-effect-report`、`skill-import-preflight`、`sync-skills` 相关 area 通过；Agent 提示词静态缓存回归 |

**依赖与批次**：Core（批 1）→ `SkillStore` + 消费点（批 2，最风险，先跑 `agent-tool-toggle`/提示词相关）→ UI/桥/E2E（批 3）。不依赖其它七项。

### 2.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 漏改某个消费点导致停用技能仍被模型看见/加载 | Day-0 列全 `SkillStore.shared.skills` 引用清单逐点改；`loadSkillText` 单点拦截 + `enabledSkills` 视图；E2E 用假端点抓请求体断言 `<skills>` 不含停用名 |
| 静态层缓存不刷新（同轮内切换） | `promptStaticFingerprint` 纳入 disabled 指纹；E2E 覆盖 |
| 停用后用户困惑「技能去哪了」 | 技能页仍列出全部并标 Disabled 胶囊；`/skills` 与 `listSkills` 给出 `N disabled` 计数/提示可在 Skills 启用；右键 Enable 一键恢复 |
| 停用偏好污染同步/备份 | 偏好只存本机 `AppPrefs.defaults`，不进同步域/备份；技能文件不动；同步后名字仍匹配则保持停用 |
| 技能改名/删除残留停用项 | `reload()` 末尾 prune + 回写；无影响 |
| 压过工具开关/能力页语义 | 停用技能是技能层收窄，不改工具审批/权限；效果报告/契约仍可读 |

---

## 3. ③ 浏览器 + Agent 融合 F-23：DPP Studio 草稿库管理与草稿对比（M）

### 3.1 用户场景

用户在 Studio 里同时修改几个站点适配器草稿（自动保存最多 20 条），但只有与当前「底稿名+初始 host」匹配的那一条会被恢复；其它草稿既看不到也打不开，也没法删掉过期草稿。想比较两份草稿改了哪些 hosts/actions/风险，也没有入口。用户希望：在 Studio 打开「Drafts…」看到全部本机草稿，按需打开/恢复、删除、清理损坏文件，并能只读对比任意两份草稿（或一份草稿 vs 已装适配器）的差异与风险；草稿操作全程不安装/不启用/不改已装适配器。

### 3.2 现状依据（2026-12-24 `9a26345b` 复核）

- **EXISTS** 草稿模型/存储：`DPPStudioDraftCore`（`DPPStudioDraftCore.swift:8-140`）：`schema dpp-studio-draft/1`、`maxDrafts=20`、`maxDraftBytes=1MB`，`Draft { schema,key,baseName,initialHost,baseFingerprint,name,hostsRaw,pathPrefixesRaw,notes,protocolText,downloadEnabled,downloadText,updatedAt,contentHash }` 手写 `decodeIfPresent`；`draftKey(baseName:initialHost:)`（`:195-199` SHA-256 of `base|host` 或 `new`）；`DraftMeta { key,baseName,initialHost,baseFingerprint,name,hosts,updatedAt,bytes,contentHash }`（`:113-124`）；`draftAdapter(from:)`（`:394-417`）；`diff(draft:installed:)`（`:452-522` 复用 `DPPAdapterHistoryDiffCore`）；`changeSummary`（`:534+`）。
- **EXISTS** Store/Service/桥：`DPPStudioDraftStore.list()`（`DPPStudioDraftStore.swift:150-156` 返回全部 `metas` + skipped/warning）、`detail(key:)`（`:158-186`）、`save`（`:188-252`）、`remove(key:)`（`:254-269`）、`cleanupTempFiles`（`:271`）；`DPPStudioDraftService.bridgeList/bridgeDetail/bridgeSave/bridgeDiscard/bridgeDiff`（`DPPStudioDraftService.swift:175-430`）；桥路由已存在（`AutomationServer.swift:1522-1526,4053-4062`、`AutomationServer+DPPStudioDrafts.swift`）：`GET /dpp/studio/drafts`（元数据列表）、`GET /dpp/studio/drafts/detail?key=`、`POST /dpp/studio/drafts/save|discard|diff`。
- **EXISTS** Studio UI：`DPPStudioSheet`（`DPPStudioSheet.swift:30-880,1330-1480`）：`draftBanner`（`:754-778`）仅在 `resumeDraftCandidate`（=`loadDraft(baseName: draftBaseName, initialHost: draftInitialHost)` 且内容不同，`:1335-1342`）时显示 Resume/Discard；`resumeDraft()`（`:1404-1456`）装填字段；`discardResumeDraft()`（`:1458-1478`）；`draftStatusBlock`（`:801-830`）；Save Draft 按钮（`:823`）；无草稿列表/切换/对比/清理入口。
- **EXISTS** 历史差异渲染：`DPPAdapterHistoryDiffSheet`（`DPPAdapterHistoryDiffSheet.swift:4-13+`，init `adapterName:targetID:injected`）与 `DPPStudioDraftReviewSheet`（`DPPStudioDraftReviewSheet.swift:4-90`，Context 含 riskFlags/report/validation）。
- **MISSING** 草稿列表/切换/对比（draft↔draft）/损坏清理 UI、`draftToDraftDiff`、`compare` 桥端点、列表中的 `riskSummary` 摘要。

### 3.3 设计契约

- **Core（`DPPStudioDraftCore.swift` 扩展，Foundation-only 进 harness）**：
  - `static func draftToDraftDiff(base: Draft, target: Draft) -> DraftToDraftDiffResult`：把两份草稿经 `draftAdapter(from:)` 解析成 `DPPAdapter`；若任一 `protocol` 不可解析 → 结果 `protocolUnreadable` + `protocolIssues`（不抛错）；否则复用 `DPPAdapterHistoryDiffCore.diff(base: baseAdapter, baseKey: base.key, baseLabel: baseLabel, target: targetAdapter, targetID: target.key, targetLabel: targetLabel)`；附加 `baseChanged`（`baseChanged(draft: base, installed:)` / target 同理）、`riskFlags`（合并 report.riskFlags + 两草稿 `downloadUnreadable`/`protocolUnreadable`/`baseFingerprint` 变化标记）、`changeSummary`（`changeSummary(report)` 符号 token，不含正文）；不读写存储。
  - `static func listSummary(meta: DraftMeta, installed: DPPAdapter?) -> String?`：名称/改动计数/风险 token 的轻量字符串（或直接用 `draftToDraftDiff`/`diff` 的 `changeSummary`，Day-0 决定是否只对已加载草稿算，避免列表读 20 份大协议——默认 `bridgeList` 已有 `baseChanged`，列表行只显示 `baseName/name/hosts/updatedAt/bytes/baseChanged`，风险摘要打开后再算）。
  - `static func isDraftMetaValid` 复用 `validationFailure`/`decode`；损坏文件由 Store 跳过并计 `skipped`（已有）。
- **Service（`DPPStudioDraftService.swift` 扩展）**：
  - `listDetailed() -> BridgeListPayload`：在 `bridgeList()` 基础上不读正文（保持现状），仅确保 `drafts` 每项包含 `key/baseName/initialHost/name/hosts/updatedAt/updatedAtISO/contentHash/bytes/baseChanged`（已有）。
  - `diffKeys(aKey: String, bKey: String) -> Result`：`loadDetail(aKey)` + `loadDetail(bKey)`（均 `validKey`、存在、可解码、`validationFailure == nil`，否则 `invalid-key`/`draft-not-found`/`draft-invalid`/`draft-too-large`）；调 `DPPStudioDraftCore.draftToDraftDiff`；返回 `{ok, aKey, bKey, aName, bName, newAdapter?, protocolUnreadable, protocolIssues, baseChangedA/baseChangedB, reportJSON(复用历史 diff 的 JSON 输出，若可复用), riskFlags, changeSummary, truncated}`；只读零写。
  - `cleanupCorrupt() -> Result<Int, ServiceError>`：扫描 `DPPStudioDraftStore.root` 下不合法 key/解码失败/超限/哈希不符的 `*.json` 文件并移除（保留有效草稿与 `.tmp-*` 由 `cleanupTempFiles` 处理），只允许在 UI 二次确认后调用；计数返回；不改适配器。
  - 新增 `POST /dpp/studio/drafts/compare {a:string, b:string}`（只读）与 `POST /dpp/studio/drafts/cleanup {confirm:true}`（清理损坏文件）——放独立扩展文件 `AutomationServer+DPPStudioDrafts.swift`（已是独立文件，加两个 case），进 `ep(...)`、`docs/BRIDGE.md`、`tests/check-routes.py`；旧端点语义/返回字段不变（`/drafts` 可保留原字段，新增字段可选）。
- **UI**：
  - `DPPStudioSheet` 顶部 actions 区（现有 `host` 文本旁）加按钮「Drafts…」(count)（AX `dppstudio.drafts.open`），仅当 `!draftDisabled`（非快照/非只读入口）可用；打开 `DPPStudioDraftLibrarySheet`（`DesireSheetScaffold` 720×600，AX `dppstudio.draftLibrary`）：
    - 顶部计数：`N drafts` + `skipped corrupt: M`（若有 warning 显示 `partial-draft-store` 提示与「Clean Up Corrupt…」按钮，二次确认）。
    - 列表（`ScrollView` + `LazyVStack`）行：名称（`name`，空则「(untitled)」）+ `baseName`/`initialHost` 小字 + 更新时间相对/绝对 + 大小 + `baseChanged` 橙色徽标 + `installed` 匹配标记（同 `baseName` 已装适配器）；当前 Studio 正在编辑的草稿 key 标 `Current`。
    - 行操作：`Open`（先把当前 Studio 草稿按既有 autosave flush，再调用 `resumeDraft` 同款字段装填逻辑并关闭 Library；若当前有未保存改动且 key 不同——仍 flush 后切换，不丢草稿）、`Compare…`（弹出目标选择：另一条草稿或「Installed Adapter: <name>」→ 打开只读 `DPPStudioDraftDiffSheet`/复用 `DPPStudioDraftReviewSheet` 只读模式，显示 riskFlags + changeSummary + 结构化 diff 列表；AX `dppstudio.draftLibrary.compare`）、`Delete…`（NSAlert 确认，调 `DPPStudioDraftService.discard(key:)`；删除当前 Studio 正在编辑的草稿时同步清除 Studio 的 draft 跟踪状态）。
    - 空态：「No saved drafts」。
    - 关闭：Esc/Close；不改变 Studio 表单除非点了 Open。
  - 若 `DPPAdapterHistoryDiffSheet` 强耦合历史条目（需要 adapterName/targetID）则新建轻量 `DPPStudioDraftDiffSheet` 渲染相同 `DPPAdapterHistoryDiffCore.Report` 结构（Day-0 定；优先复用）。
  - 三语文案、AX 标识、`DesireSheetScaffold`。
- **持久化**：不新增存储格式/字段/同步域；读取 `StorageRoot/dpp-studio-drafts/` 既有文件；删除仅经 `DPPStudioDraftStore.remove`；损坏清理仅删不可解码/无效文件。

### 3.4 状态机、真值表与错误码

状态机：`Library.idle → Open(选草稿) → Studio 装填（draftRestored=true，字段与草稿一致）`；`Compare → 选目标 → diff 展示（只读）`；`Delete → 确认 → 条目消失（当前 Studio 若正在编辑则退回未恢复状态）`；`CleanUpCorrupt → 确认 → skipped 清 0`。

| 场景 | 前置 | 结果 |
|---|---|---|
| 列出草稿 | 任意 | 只读元数据（不含 notes/protocolText/downloadText）；损坏跳过计 `skipped` + `loadWarning` |
| Open 草稿 A | A 有效 | 把 A 的 baseName/initialHost/baseFingerprint/name/hosts/pathPrefixes/notes/protocolText/downloadEnabled/downloadText 装填进 Studio；`lastSavedDraftHash = A.contentHash`；`draftRestored=true`；`resumeDraftCandidate=nil`；Studio 不再显示旧 banner |
| Open 草稿 A，但 A 在打开期间被删 | 列表→点击 | `draft-not-found` 提示并刷新列表，Studio 不变 |
| Open 当前正在编辑的草稿 | key 相同 | 不重复装填（或按草稿重置表单），不产生坏状态 |
| Compare A vs B | 均有效 | 返回 diff/risk/changeSummary（无正文原文，仅结构化字段名/值摘要）；零写 |
| Compare A vs B，任一不可解析 | - | `protocolUnreadable=true` + issues，仍展示另一侧信息；不崩溃 |
| Compare A vs 已装适配器 | 已装存在 | 复用 `diff(draft:installed:)` |
| Delete A | 确认 | 删除文件；若 A 是当前 Studio 草稿 → 失去草稿跟踪（`lastSavedDraftHash` 重置、`draftRestored=false`），表单保留但不再对应已存草稿；若 A 被 `resumeDraftCandidate` 指向 → 清空 banner |
| Delete 取消 | - | 零写 |
| Clean Up Corrupt | 确认 | 只删无效文件，返回计数；有效草稿不变 |
| 草稿 >20 | 已有既有 prune | 列表显示 ≤20 条（`loadAll` 已裁旧） |
| 唯一草稿被删 | - | 列表空态；Studio 无 draft 跟踪 |

错误码：`invalid-key`、`draft-not-found`、`draft-invalid`、`draft-too-large`、`store-failed`、`too-many-drafts`（沿用 `DPPStudioDraftStore.StoreError`/`ServiceError`）；桥 `confirm-required`（cleanup/discard）；`partial-draft-store` 仅 warning 字段。

### 3.5 UI 线框（文字）

```
DPP Studio（顶部）
┌──────────────────────────────────────────────────────────────┐
│ DPP Studio        example.com      [Drafts… (3)] [Close]      │
│ ⚠ Unsaved draft from 12/24 10:02   [Resume Draft] [Discard]   │
│ … 表单 / 校验 / 预览 …                                         │
└──────────────────────────────────────────────────────────────┘

Draft Library（DesireSheetScaffold 720×600）
┌──────────────────────────────────────────────────────────────┐
│ Saved Drafts                                    3 drafts     │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ demo-v2   demo · example.com   12/24 10:12  4 KB  [base⚠]│ │
│ │                              [Open] [Compare…] [Delete…]  │ │
│ ├──────────────────────────────────────────────────────────┤ │
│ │ shop      shop · shop.example  12/23 22:40  6 KB  Current│ │
│ │                              [Open] [Compare…] [Delete…]  │ │
│ └──────────────────────────────────────────────────────────┘ │
│ ⚠ 1 corrupt file skipped                         [Clean Up…] │
│                                                   [Close]    │
└──────────────────────────────────────────────────────────────┘
```

### 3.6 性能与安全预算

- 草稿 ≤20、单草稿 ≤1 MB；列表只读元数据（Store 已有字节上限检查）< 50 ms；compare 读两份并解析协议（≤1 MB each）在后台 `Task.detached` 执行，完成回主线程；diff 输出沿用 `DPPAdapterHistoryDiffCore` 有界结构。
- 不联网、不执行草稿内任何内容、不安装/启用/保存适配器；`bridgeList` 不返回 notes/protocolText/downloadText；`compare` 只读且只回结构化摘要（不含完整协议原文，若 UI 需要则受限加载）。
- 删除/清理需确认；清理只删不合法文件，不碰有效草稿与适配器目录。

### 3.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `DPPStudioDraftCore.draftToDraftDiff/listSummary`；`tests/run.sh` SOURCES + `testV0952Core` 分节 | harness：两份有效草稿的 hosts/actions/views 增删改、metadata 变化、download 变化、riskFlags、changeSummary；任一侧 protocol 不可解析 → protocolUnreadable；baseChanged 标记；同草稿 diff 为空；键非法/缺失 |
| Service/桥 | `diffKeys`、`cleanupCorrupt`；`POST /dpp/studio/drafts/compare`、`/cleanup`；`GET /dpp/studio/drafts` 字段不变 | 桥 E2E：compare A/B 输出字段；A 不存在/invalid-key；cleanup 需 confirm、只删坏文件、有效草稿保留；所有操作后 `GET /dpp/adapters` 与历史不变；`ep`/BRIDGE/check-routes |
| UI | `DPPStudioDraftLibrarySheet`、`DPPStudioDraftDiffSheet`（或复用 Review Sheet）、`DPPStudioSheet` 入口与 Open 装填、删除同步 Studio 状态；三语/AX；离屏快照 `dppstudiodraftlibrary` | E2E 复用/扩展 `dpp-studio-draft` 或新增 `dpp-studio-draft-library`：≥12 checks（列表/Current/baseChanged/open 装填/diff/delete 确认与取消/清理损坏/快照/AX 存在）；本地化/格式/Sheet 检查通过 |
| 回归 | DPP 草稿与 Studio | `dpp-studio-draft`、`dpp-studio-preview`、`dpp-studio-repair`、`dpp-studio-execution`、`dpp-adapter-history`、`dpp-adapter-history-diff` 相关 area 通过 |

**依赖与批次**：Core（批 1）→ Service/桥（批 2）→ UI/E2E（批 3）；仅触 DPP Studio 文件，不依赖其它七项。

### 3.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 草稿 Open 覆盖 Studio 当前未保存改动 | 打开前先走既有 700ms autosave flush（或立即 `flushDraftNow`）；当前草稿已存为独立 key，不会丢；Library 不自动删除任何草稿 |
| 草稿对比读/回传正文泄露 | 只回结构化 diff/摘要/token；UI 不展示完整 protocolText；`ep` 描述明确只读；E2E 断言哨兵字符串不在响应 |
| 删除误删当前草稿 | NSAlert 显示名称与更新时间；删除后 Studio 退回无草稿跟踪而非损坏；被 `resumeDraftCandidate` 指向时清 banner；确认前零写 |
| 损坏文件清理误删有效草稿 | 只按 Store 自身判定（validKey + 可解码 + validationFailure==nil + key 匹配）判坏；确认后执行；E2E 造坏文件 + 有效文件断言保留 |
| 复用历史 diff UI 强耦合 | Day-0 检查 `DPPAdapterHistoryDiffSheet` 入参；不合适就新建轻量只读 Sheet 渲染同一 Report 结构 |
| 既有 `dpp-studio-draft` 回归 | 既有端点返回字段不变；列表/详情/放弃/diff 语义不变；Open 的装填与 `resumeDraft` 共用函数 |

---

## 4. ④ 自动化 W-24：定时任务原地编辑与无损更新（M）

### 4.1 用户场景

用户建了一个每天 9 点的定时任务，两周后想改 prompt 或改到 18 点：现在新建表单只能「New Task」，编辑只能删了重建——任务 id、创建时间、运行历史、链/依赖引用、配置历史、webhook 地址全部丢失。用户希望：在任务卡上直接「Edit…」打开同一个编辑器并预填全部字段，改完保存后任务身份/历史/链/依赖/webhook 密钥不变，只记录一次配置版本；也能编辑启用开关、时区、夜间顺延、依赖、Context Pack、重试次数和每日预算。

### 4.2 现状依据（2026-12-24 `9a26345b` 复核）

- **EXISTS** 任务模型：`ScheduledTask` 字段齐全（`AgentScheduler.swift:24-152`：`id,name,prompt,builtin?,recurrence,isEnabled,createdAt,lastFiredAt,chainTo?,deferInQuietHours?,lastResult?,targetSessionID?,jobTemplate?,retryLimit?,dailyTokenBudget?,lastBudgetNoticeDay?,profileID?,containerID?,contextPackIDs?,trigger?,lastTriggeredAt?,timeZone?,dependsOn?,pendingSince?,workflowInputs?,workflowInputSignature?`）；`Recurrence` 五模式（`everyMinutes/daily/weekly/monthly/once`）。
- **EXISTS** Scheduler 变更 API：`add(name:prompt:recurrence:targetSessionID:lastFiredAt:retryLimit:trigger:)`（`:365-400`）、`addBuiltin`（`:533-570`）、`scheduleWorkflow`（`:582-624` 原地更新已有 workflow 计划：保 id/trigger/上次结果/依赖）、`setTrigger`（`:301-306`）、`setQuietDeferral`（`:502-508`）、`updateFromRemote(name:prompt:minutes:hour:minute:)`（`:511-523` 只改 prompt/节奏，仅 Remote 用）、`remove/remove(named:)`（`:525,644`）、`setEnabled`（`:653-666`）、`setRetryLimit`（`:798`）、`setDailyTokenBudget`（`:805`）、`setChain`（`:1003-1035` 环检测 + `TaskDAGCore.hasCycle`）、`setDependencies`（`:1037-1050` `TaskDAGCore.validationError`）、`setTimeZone`（`:1886`）、`save()`（`:349-353` 写 DiskStore + `TaskConfigHistoryStore.shared.capture(tasks:)`）。
- **EXISTS** 配置历史：`TaskConfigHistoryCore.Config` 已覆盖 `agentScheduler` 全部可编辑字段（`TaskConfigHistoryCore.swift:36-58`）；`TaskConfigHistoryStore.capture(tasks:)`（`TaskConfigHistoryStore.swift:92-`）对同 hash 跳过、变更才记；`TaskConfigHistoryService.restore` 已有按快照恢复单任务（保留运行态/当前密钥）的逻辑（`TaskConfigHistoryService.swift:156-243`）。
- **EXISTS** UI：`AgentTaskEditorSheet`（`AgentTasksView.swift:604-1075`）只有新建：固定标题 `New Task`（`:652`），`save()` 总是 `store.add(...)`（`:970-1065`），字段覆盖 name/prompt/trigger kind+value+webhook 签名/keywords/exclude/conditions/timeZone/deps/scheduleKind(minutes/daily/monthly/once)/deferQuiet，**缺 weekly、isEnabled、chainTo、contextPackIDs、retryLimit、dailyTokenBudget**；`AgentTasksView` 只在 `.sheet(isPresented:$isCreating) { AgentTaskEditorSheet() }` 使用（`:55`）；`AgentTaskCard` options 菜单只有「Config History…」（`:1132-1138`）与时间线/运行历史入口；Snapshot 夹具 `agenttaskeditor` 用 `AgentTaskEditorSheet(initialTriggerKind:...)`（`AutomationServer.swift:13617-13632`）。
- **EXISTS** 桥：`GET /agent/tasks`、`POST /agent/tasks/create`、`remove/timezone/budget/trigger/chain/dependencies` 等（`AutomationServer.swift:1260-1289,8696+`）；**无 update 端点**。
- **MISSING** 任务原地编辑路径（Scheduler `update`、编辑器 editing 模式、任务卡 Edit 入口、桥 update、编辑器字段补齐）。

### 4.3 设计契约

- **Scheduler `update`（`AgentScheduler.swift`）**：
  - 签名：`enum UpdateFailure: Error, Equatable { case taskNotFound, invalidName, invalidPrompt, invalidRecurrence, nameConflict, graphInvalid(String), nameReserved, builtinReadOnly }`；`func update(id: UUID, name: String? = nil, prompt: String? = nil, recurrence: Recurrence? = nil, isEnabled: Bool? = nil, timeZone: String?? = nil, chainTo: String?? = nil, dependsOn: [String]?? = nil, trigger: ScheduledTask.TaskTrigger?? = nil, contextPackIDs: [UUID]?? = nil, deferInQuietHours: Bool? = nil, retryLimit: Int?? = nil, dailyTokenBudget: Int?? = nil) -> Result<ScheduledTask, UpdateFailure>`（双可选 `String??` 用于区分「不改」与「清空」；Day-0 可简化为显式 flags 结构体，保持清晰）。
  - 白名单更新可编辑字段；**永不动**：`id`、`createdAt`、`lastFiredAt`、`lastTriggeredAt`、`lastResult`、`lastBudgetNoticeDay`、`pendingSince`、`profileID`、`containerID`、`builtin`、`jobTemplate`、`targetSessionID`、`workflowInputs/workflowInputSignature`；`builtin != nil` 任务拒绝编辑（`builtinReadOnly`，工作流计划走既有排程 Sheet）。
  - 校验：`name` trim 非空、`prompt` trim 非空（非 builtin）；`name` 与其它任务重名 → `nameConflict`；改名时同步重写其它任务里 `chainTo == oldName` 与 `dependsOn` 含 `oldName` 的引用（同一事务，只在引用存在时改；用 `TaskDAGCore` 验证改后的图无环/无未知），若改名导致图无效 → `graphInvalid` 零写；`recurrence` 的 `everyMinutes` 保持既有最小校验（≥1 或按现有 `add` 的约束，Day-0 核对 `add` 无分钟校验但工具 clamp 5；Sheet 校验 ≥1/5 与现有一致）；`trigger` 若 `kind == .webhook` 且没给 token → **保留现有** `token/signingSecret/requireTimestamp/previous*`；若 `kind` 改变则新建 token（若 webhook）并清旧签名字段；若 `trigger == nil`（清空）则移除 trigger 并调用 `TaskTriggerCenter.shared.reload()`；`timeZone` 非法标识按既有 `TaskCalendar.resolvedTimeZone` 回退并返回 `valid=false` 信息（沿用 `setTimeZone` 语义，或校验后存原串）；`retryLimit` 走 `TaskRetryPolicy.resolvedLimit(taskValue:global:0)`；`dailyTokenBudget` 0/nil 清除。
  - 原子性：先在副本上构造并校验全部字段 + DAG/名称校验，再一次性写 `tasks[idx]`，`save()` 一次（自动配置历史捕获一次 `change`）；失败零写。
  - `chainTo`/`dependsOn` 也可通过既有 `setChain`/`setDependencies` 单独设置（保持 API 兼容）；`update` 内部复用其校验逻辑。
  - `TaskConfigHistoryStore`：`save()` 已有 `capture`；确保 `update` 期间 `configCaptureSuppressed` 行为正确（一次 capture）。
- **编辑器 `AgentTaskEditorSheet(editing: AgentScheduler.ScheduledTask? = nil, ...)`**：
  - 新增可选 `editing`（默认为 nil 保持现有调用/快照夹具兼容）；`init` 从 `editing` 预填全部 `@State`：`name/prompt`、`triggerKind/value/keywords/keywordMode/exclude/conditions/requireSignature/requireTimestamp`（签名密钥留空表示保留现值；UI 标注「留空 = 保留当前密钥」）、`taskTimeZone`、`selectedDeps`、`scheduleKind`（补 `weekly` + weekday 选择器 1=周日…7=周六，对齐 `Recurrence.weekly` 注释）、`deferQuiet`、新增 `isEnabled` 开关、`chainTo` 选择器（其它任务名/无）、`contextPackIDs` 多选（`ContextPackStore.shared.packs(for:)` 或全量列表）、`retryLimit`（nil=跟随全局/0-3）、`dailyTokenBudget`（可选整数）。
  - 标题 `editing == nil ? "New Task" : "Edit Task"`；保存：`editing` 时调 `store.update(id:...)`，失败把 `UpdateFailure` 映射为本地化文案显示在 `failureText`，不 dismiss；成功 dismiss。新建路径不变（`store.add` + 后续设置）。
  - `AgentTaskCard` options 菜单（`:1132-1138`）在「Config History…」前加 `Edit…`（`task.edit.open`）；打开 `.sheet(item: $editingTask) { AgentTaskEditorSheet(editing: $0) }`（`@State private var editingTask: AgentScheduler.ScheduledTask?`，`ScheduledTask` 已 `Identifiable`）。
  - 快照夹具 `agenttaskeditor` 保持可用（`editing:nil` 默认）。
- **桥**：`POST /agent/tasks/update {id?:uuid, name?:string（定位旧名）, newName?, prompt?, recurrence?: {everyMinutes|daily|weekly|monthly|onceAt}|minutes|hour+minute+weekday+monthlyDay+onceAt, isEnabled?, timeZone?, chainTo?, dependsOn?, contextPackIDs?, deferQuiet?, retries?, dailyTokenBudget?}` → `{ok, task:{…现有 GET /agent/tasks 行结构…}}`；错误 `task-not-found/invalid-name/invalid-prompt/name-conflict/graph-invalid/builtin-read-only/invalid-input`；不改 `/agent/tasks/create`、`/agent/tasks/export|import`。
  - `GET /agent/tasks` 返回结构不变（新字段若已有则保持；不删字段）。
  - 注：`exportJSON` 既有字段缺 `timeZone/trigger/contextPackIDs/profileID/retryLimit` 等，是否顺手修到与 `AutomationPack` 一致？——**不在本版范围**，记候补（§12.2）。
- **持久化**：任务 schema 不变（无新字段，仅更新现有字段）；配置历史沿用；不新增同步域。

### 4.4 状态机、真值表与错误码

```
Edit Sheet: open(editing=task) → 预填 → 修改 → Save → update() 校验
   ├─ 失败（name-conflict/graph-invalid/invalid-*）→ 留在 Sheet 显示错误，store 零写
   └─ 成功 → 原地更新 + save() 一次（配置历史记 1 版 change）→ dismiss → 卡片刷新
```

| 字段/场景 | 规则 |
|---|---|
| 改 name | trim；与其它任务重名 `nameConflict`；同步重写其它任务 `chainTo`/`dependsOn` 中的旧名并 `TaskDAGCore` 验图；任务 id 不变 |
| 改 prompt | 非空（trim）；原地覆盖；运行历史旧记录保留旧 prompt 快照 |
| 改 recurrence | 五模式任意切换；`once` 过去时间拒绝（复用 Sheet 现有校验）；`everyMinutes` ≥ 1（Sheet 与 `scheduleTask` 的 ≥5 口径以 `add` 为准，Day-0 统一） |
| 改 isEnabled | 直接写；不影响运行中 run |
| 改 timeZone | 空 = 本机（nil）；非法回退本机并按 `setTimeZone` 返回 valid 信息 |
| 改 deps / chainTo | `TaskDAGCore` 校验（自指/未知/环/超 5）失败 `graphInvalid` 零写；成功同时清 `pendingSince`（依赖等待态重置，与 `setDependencies` 一致） |
| 改 trigger | 同 kind webhook 保留 token/签名密钥/时间戳/轮换宽限；换 kind 旧密钥丢弃（或保留在 `latestOnly`，按 Day-0 定：换 kind 时若目标仍为 webhook 且无显式 token 则新生成）；清空 trigger 调 `TaskTriggerCenter.reload` |
| 改 contextPackIDs / retryLimit / dailyTokenBudget | 白名单写；0/nil 清理；`retryLimit` 走 resolvedLimit |
| 编辑 builtin 任务 | 拒绝 `builtinReadOnly`（工作流定时走 WorkflowScheduleSheet） |
| 编辑中任务被删/改名 | `taskNotFound` 提示并关闭 Sheet（或提示刷新） |
| 改配置后的配置历史 | 自动捕获 1 次 `change`（同 hash 不重复；`prune` 沿用 5/任务 200 全局） |
| 运行中编辑 | 允许（调度下次触发用新值；当前 run 用快照）；不取消运行 |

错误码：`task-not-found`、`builtin-read-only`、`invalid-name`、`invalid-prompt`、`name-conflict`、`graph-invalid`、`invalid-recurrence`、`invalid-timezone?`（非法时区按既有回退不报错，或返回 `valid:false`）、`invalid-input`。

### 4.5 UI 线框（文字）

```
任务卡（AgentTaskCard）
┌──────────────────────────────────────────────────────────────┐
│ [✓] 每日简报   每天 09:00 · Asia/Shanghai · ⏱ …  [▶][⟳][⋯]   │
│     Prompt…                                                   │
│     ⋯ 菜单：Edit… / Config History… / Run history / …          │
└──────────────────────────────────────────────────────────────┘

Edit Task（DesireSheetScaffold 540×760，与 New Task 同一 Sheet）
┌──────────────────────────────────────────────────────────────┐
│ Edit Task                                                     │
│ Name [每日简报            ]                                   │
│ Prompt [ ………………………………………………………… ]                                     │
│ Event trigger [Webhook ▾] …（同现有；HMAC 密钥留空=保留当前）    │
│ Time zone [Asia/Shanghai]                                     │
│ Depends on [fetchA, fetchB ▾]   Chain to [None ▾]             │
│ Context packs [Weekly ▾]   Retry limit [auto ▾]  Daily tokens [___] │
│ Interval [Minutes][Daily][Weekly][Monthly][Once]              │
│ …                                                            │
│ [□ Enabled] [□ Defer runs inside quiet hours]                │
│                               [Cancel]  [Save]               │
└──────────────────────────────────────────────────────────────┘
```

### 4.6 性能与安全预算

- `update` O(tasks)（≤数百任务）；改名重写引用一次遍历；`TaskDAGCore` 校验 O(tasks+deps)；`save()` 与现有相同（DiskStore 防抖 + 配置历史 capture ≤256KB/任务）。
- 不改调度/触发引擎热路径；不触发额外运行/通知；桥 update 只做一次 store 写。
- 安全：webhook `token/signingSecret/previous*` 不从桥返回（`GET /agent/tasks` 既有脱敏口径不变，Day-0 核对）；编辑器签名密钥输入不落日志/不写错误信息；改 kind 时不静默复制旧密钥到新 kind（除非目标 kind 也是 webhook 且用户留空——Day-0 明确）。任务配置历史仍不含密钥（W-15 已有保证）。

### 4.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `AgentScheduler.update` 纯校验可抽 `TaskEditCore`（Foundation-only：字段校验/名称冲突/引用重写/图校验/trigger 合并规则）进 harness；Scheduler 执行写 | harness：改名重写 chainTo/dependsOn、环/自指/未知拒绝、builtin 拒绝、trigger 同 kind 保留密钥/换 kind 规则/清空、retryLimit/budget 归一、recurrence 五模式校验、任务字段白名单保留运行态 |
| Store/桥 | `AgentScheduler.update`；`POST /agent/tasks/update`；配置历史一次 capture | 桥 E2E：update 后 id/createdAt/lastFiredAt/runs 不变；name/prompt/cycle/timeZone/isEnabled/deps/chain/budget/retry 生效并跨 `GET /agent/tasks` 与重启持久；改名后引用任务仍有效、DAG 校验；builtin/不存在/重名错误码；webhook 密钥不被清空/不被返回；配置历史增加 1 条且恢复可用 |
| UI | `AgentTaskEditorSheet(editing:)` 预填/保存/错误显示/weekly/新字段；`AgentTaskCard` Edit… 菜单；三语/AX；离屏快照 | E2E（扩展 `task-config-history` 或新增 `task-edit`）：≥12 checks（列表/菜单/打开编辑 Sheet 预填/改 prompt+周期+时区保存/任务 id 与 runs 保留/改名重写依赖/builtin 无 Edit/快照）；本地化/格式/Sheet 检查通过 |
| 回归 | 任务既有行为 | `task-config-history`、`task-dag`、`task-triggers`、`task-conditions`、`task-spend`、`task-forecast`、`task-run-history`、`workflow-schedule-recurrence` 相关 area 通过 |

**依赖与批次**：Core（批 1）→ Scheduler `update`/桥（批 2）→ 编辑器/卡片/E2E（批 3）；与 A-23/F-23 无共享代码。

### 4.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 编辑改坏 DAG/链导致调度死锁 | 改名同步重写引用 + `TaskDAGCore` 校验；失败零写并留在 Sheet 提示；E2E 覆盖环/自指/未知/重名 |
| 编辑覆盖 webhook 密钥/token | 同 kind 保留；UI 留空=保留；桥不返回密钥；E2E 断言 token 不变 |
| 丢失运行态/历史/配置历史 | 白名单原地写；id/createdAt/lastFiredAt/lastResult/pendingSince 等不动；`save()` 一次只记一版 |
| 编辑器字段不全误导 | 补齐 weekly/isEnabled/chain/deps/contextPacks/retry/budget；未支持字段（targetSessionID）保留原值不展示或展示只读 |
| 既有新建路径/快照夹具回归 | `editing` 默认 nil，新建路径代码不改；`agenttaskeditor` 夹具不变；回归 `agenttaskeditor` 快照 |
| builtin/工作流计划被误编辑 | 明确拒绝并提示走工作流排程 Sheet；卡片对 builtin 隐藏 Edit 或置灰 |

---

## 5. ⑤ VideoPro V-24：未命名草稿按会话隔离与草稿恢复清单（M）

### 5.1 用户场景

用户开两个 VideoPro 标签（或两个窗口）各自做未保存的剪辑：现在所有未保存工程共用同一个 `"untitled"` 草稿键，B 的 3 秒自动保存会覆盖 A，崩溃后恢复的是错的工程；从界面「Open Project」打开工程后草稿键还停在旧值，`New Project` 不清 `projectFileURL`。用户希望：每个未保存会话的草稿互不覆盖；界面打开/新建与桥行为一致；在「Drafts…」里看到已恢复的未命名/工程草稿并选择恢复或删除。

### 5.2 现状依据（2026-12-24 `9a26345b` 复核）

- **EXISTS** Store：`VideoEditorStore`（`VideoEditorStore.swift:43+`）有 `sessionID = UUID()`（`:51`）、`liveSessions` 弱注册表（`:49-56`）、`projectFileURL`（`:58`）、`draftSourceKey` = `projectFileURL?.path ?? "untitled"`（`:64`）；`noteProjectFile(_:)`（`:71-76`）在给 url 时设 `pendingDraftNotice = VideoEditorDraft.exists(for: url.path)`；`init` 末尾 `if VideoEditorDraft.exists(for: "untitled") { pendingDraftNotice = true }`（`:353-355`）；`scheduleDraftSave()` 3s 防抖写 `draftSourceKey`（`:585-597`）；`restoreDraft()`（`:599-613`）、`discardDraft()`（`:616-620`）；`saveProject(to:)`（`:2294-2310`）成功后 `noteProjectFile(target)` 并删旧键草稿；`restoreProjectBackup`（`:2313-2328`）；`loadProject(from:)`（`:2332-2337`）**不调用 `noteProjectFile`**；`loadProjectSnapshot`（`:2339-2355`）不清 `projectFileURL`；`newProject()`（`:2363-2374`）**不调用 `noteProjectFile(nil)`** 也不清 `pendingDraftNotice`。
- **EXISTS** 草稿文件：`VideoEditorDraft`（`VideoEditorDraft.swift:8-48`）`directory = StorageRoot/VideoProDrafts`、`url(for:)` FNV-1a 64 位 hash（非逆向）、`save/load/remove/exists/modified`；无 list/title/索引；注释写「未保存工程 = "untitled"」。
- **EXISTS** UI：`MultiTrackEditorView`（`MultiTrackEditorView.swift:67-86`）`pendingDraftNotice` 显示恢复条（Restore/Discard）；Project 区 `New Project` 调 `store.newProject()`（`:398-400`，不清 file 归属）、`Open Project…` 调 `openProject()`（`:1693-1699`）→ `store.loadProject(from: url)` 后**不调 `noteProjectFile`**；`saveProject()` 经 `store.saveProject`；无草稿清单 UI。
- **EXISTS** 桥：`VideoProCommands` `"draft"` op status/save/restore/discard（`VideoProCommands.swift:509-526`）返回 `key/exists/pending/modified`；`state` 返回 `sessions` 含 `session/file`（`:691-702`）；`new` 调 `store.newProject(); store.noteProjectFile(nil)`（`:48-49`）；`load` 调 `store.loadProject(from:)` + `noteProjectFile(url)`（`:576-577`）；`loadProjectPack` 调 `noteProjectFile(nil)`（`VideoEditorStore.swift:2357-2361`）。
- **对照**：ImagePro 已在 I-16 修复同类问题：`ImageEditorSession.draftSourceKey` 未命名 = `"untitled-\(id.uuidString)"`（`ImageEditorSession.swift:150-154`），旧 `"untitled"` 一次性迁移 `ImageEditorDraft.migrateLegacyUntitled(to:)`（`ImageEditorDraft.swift:654-663`）。
- **MISSING** 未命名草稿按会话隔离、UI 新建/打开同步 `projectFileURL`、旧 `untitled` 迁移、草稿清单/恢复/清理、桥草稿列表。

### 5.3 设计契约

- **键隔离（`VideoEditorStore`）**：
  - `var draftSourceKey: String { projectFileURL?.path ?? "untitled-\(sessionID.uuidString)" }`。
  - `init` 末尾：若无 projectFileURL（新建实例）检查 `VideoEditorDraft.exists(for: draftSourceKey)` → `pendingDraftNotice = true`；**旧键迁移**：若 `sessionID` 对应的键没有草稿且 `VideoEditorDraft.exists(for: "untitled")` → 尝试 `VideoEditorDraft.migrateLegacyUntitled(to: draftSourceKey)`（读旧工程 JSON、写新键、删旧文件），成功则 `pendingDraftNotice = true`；仅第一个初始化且无自己键的会话会接管旧草稿；并发多会话时用锁/主线程顺序保证只迁移一次（`@MainActor` 已串行）。
  - `func noteProjectFile(_ url: URL?)`：设 `projectFileURL = url`；若 url 非 nil → `pendingDraftNotice = VideoEditorDraft.exists(for: url.path)`（保持不变）；若 url nil → 不清 `pendingDraftNotice`?——`newProject` 本身清；`noteProjectFile(nil)` 后 `draftSourceKey` 变回本会话键。
  - `newProject()`：`noteProjectFile(nil)` + `pendingDraftNotice = false`（并保证新工程不再继承旧键草稿；不删除旧工程路径草稿，那是既有行为在 `saveProject` 才删）。
  - `loadProject(from url:)`：读成功后调用 `noteProjectFile(url)`（`pendingDraftNotice = VideoEditorDraft.exists(for: url.path)`），与桥的 `load` 行为一致；`VideoProCommands` 的 `load` 去掉重复 `noteProjectFile`（或保留幂等）；`loadProjectSnapshot` 不动 `projectFileURL`（由调用方决定）；`loadProjectPack` 保持 `noteProjectFile(nil)`。
  - `restoreDraft()`：`load(for: draftSourceKey)` 成功后把 `project` 载入、保留当前 `projectFileURL`（若草稿对应工程路径键，恢复后仍是该工程）；清草稿与 `pendingDraftNotice`（既有逻辑）。
  - `discardDraft()`：删当前 `draftSourceKey`。
  - `scheduleDraftSave()` 3s 防抖写 `draftSourceKey`（不变）；`saveProject` 成功删旧键/新键草稿（现有 `previousKey` 逻辑保留，自动适配新键）。
- **草稿清单（`VideoEditorDraft` + `VideoEditorDraftStore`）**：
  - `VideoEditorDraft` 增加：`static func allEntries() -> [Entry]`（扫描 `VideoProDrafts/*.dtl`，解析 JSON 取 `project.title`、失败标 corrupt；`Entry { keyHash, url, title, modified, bytes, corrupt: Bool }`）；`static func migrateLegacyUntitled(to:) -> Bool`（旧 `"untitled"` → 新键，使用 `url(for:)` 旧键定位）；`static func removeAllCorrupt() -> Int`（只删解析失败的 `.dtl`，跳过隐藏/临时文件）；保留 `save/load/remove/exists/modified` 签名（现接受 `sourceKey`，内部 `url(for:)` hash——新键是字符串 key 同样 hash，不冲突）。可加旁路索引 `index.json`（`keyHash → { sourceKey, title, modified }`）以在 `.dtl` 无法解码时/未打开时显示工程路径与标题；索引损坏回退扫描；`save` 时更新索引（best-effort）。
  - 新增 `@MainActor final class VideoDraftLibrary`（或 static struct）：`entries()` 合并索引 + 扫描，按 modified 倒序；`remove(keyHash:)`；`cleanCorrupt()`；`title/currentKey` 辅助。仅本地文件，不联网。
  - UI `VideoDraftLibrarySheet`（`DesireSheetScaffold` 560×460，AX `video.drafts.sheet`）：由 Project 区「Drafts…」按钮打开（AX `video.drafts.open`）；列表行：标题（`project.title` 或「Untitled」）+ 修改时间 + 大小 +（当前会话当前键标 `Current`）+ 是否对应已保存工程（索引里有工程路径则显示文件名）；操作 `Open`（载入该草稿到当前编辑器：`store.loadDraft(keyHash:)`——把 `.dtl` 内容设为当前 `project`，保留/清空 `projectFileURL` 按草稿来源；不自动写工程文件；关闭 Sheet）、`Delete`（确认）；顶部 `Clean Up Corrupt`（有损坏时显示，确认后删）；空态。
  - 桥 `POST /video/edit {"action":"draft","op":"list"}` → `{ok, drafts:[{keyHash,title,modified,bytes,corrupt,current}], corruptCount}`（只元数据，不返回工程正文）；`draft op=status` 增加 `entries` 计数可选；`state.sessions` 已含 session/file，不改；新增 `POST /video/edit {"action":"draft","op":"open","keyHash":...}`（载入草稿到当前会话，返回 `{ok,key}`，不写工程文件）——Day-0 决定是否暴露给桥（至少 list 供 E2E 断言；open 可留 UI 或一并暴露）。
- **持久化**：草稿仍是 `VideoProDrafts/*.dtl`（hash 文件名）；新增 `VideoProDrafts/index.json`（可选索引，损坏可删可重建）；不新增同步域；不改 `.dtl` 工程格式。

### 5.4 状态机、真值表与错误码

```
会话 A（untitled-sessionA）──edit──▶ 3s──▶ 写 VideoProDrafts/<hash("untitled-A")>.dtl
会话 B（untitled-sessionB）──edit──▶ 3s──▶ 写 VideoProDrafts/<hash("untitled-B")>.dtl   （互不覆盖）
旧版本遗留 untitled.dtl（hash("untitled")）──首个无己键会话 init──▶ 迁移到本会话键并删旧文件
UI Open Project(url) ──▶ loadProject + noteProjectFile(url) ──▶ draftSourceKey = url.path（草稿按工程路径）
UI New Project ──▶ newProject（projectFileURL=nil, pending=false）──▶ draftSourceKey = untitled-<session>
Save Project(url) ──▶ noteProjectFile(url) + 清旧键草稿 + 清新键草稿
```

| 场景 | 前置 | 结果 |
|---|---|---|
| 会话 A 编辑后崩溃 | A 键草稿存在 | 下次该会话？——会话 UUID 每次新进程新建，故"恢复旧未命名草稿"改为在 `pendingDraftNotice`/Drafts 清单里出现并可 `Open`；新会话不会自动恢复他人草稿（防串工程） |
| 两个未命名会话同时编辑 | - | 各自写各自键；互不覆盖 |
| 旧 `untitled` 存在且新会话无己键 | 首次 init | 迁移旧草稿到本会话键并删旧文件；`pendingDraftNotice=true` |
| 旧 `untitled` 存在，已有某个会话认领 | 后续初始化 | 不迁移（旧文件已删） |
| Open Project 后有未保存编辑 | `draftSourceKey=url.path` | 草稿写工程路径键；重开该工程 `noteProjectFile` 提示恢复（既有语义） |
| New Project | - | `projectFileURL=nil`，键回 `untitled-<session>`，`pendingDraftNotice=false`，不弹恢复条 |
| Drafts 清单 Open 一条草稿 | 有效 .dtl | 载入为当前工程；`projectFileURL` 设 nil（未命名）或按索引保存的工程路径恢复（Day-0：默认 nil，避免后续保存误写原工程；若索引记录工程路径则显示提示） |
| Drafts 清单 Open 损坏 .dtl | .dtl 不可解析 | 不变更当前工程，提示「corrupt draft」；Clean Up 可删 |
| Clean Up Corrupt | - | 只删不可解析 `.dtl`，返回计数 |
| 草稿很多（如 50 个） | - | 列表按 modified 倒序；清理旧孤儿可后续（不本版） |
| 桥 `draft op=restore/discard` | 当前会话键 | 与 UI 一致 |
| `draft op=list` | - | 返回元数据列表（不含工程正文） |

错误码：`not-found`（要打开的草稿已删）、`corrupt`（`.dtl` 不可解析）、`invalid-key`、`write-failed`（沿用现有桥错误文本 `Error: …` 约定；UI alert 本地化）。

### 5.5 UI 线框（文字）

```
VideoPro Project 区（MultiTrackEditorView 侧栏）
Project
  New Project
  Open Project…
  Save Project…
  Drafts…            ← 新增（badge N）
  Project Backups…
  …

Drafts（DesireSheetScaffold 560×460）
┌──────────────────────────────────────────────────────────────┐
│ Drafts                                                 2     │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ 未命名工程          12/24 10:32   4.2 KB  Current         │ │
│ │                              [Open]          [Delete…]    │ │
│ ├──────────────────────────────────────────────────────────┤ │
│ │ 产品发布剪辑         12/23 21:05   12 KB   promo.dtl     │ │
│ │                              [Open]          [Delete…]    │ │
│ └──────────────────────────────────────────────────────────┘ │
│ ⚠ 1 corrupt draft                              [Clean Up…]  │
│                                                   [Close]    │
└──────────────────────────────────────────────────────────────┘
```

### 5.6 性能与安全预算

- 草稿目录扫描 O(files)（文件小，.dtl 元数据解析 JSON ≤ 数 MB；上限 200 文件截断并提示）；3s 防抖不变；`draftSourceKey` 计算 O(1)。
- 不改变预览/导出/工程保存路径；草稿文件仅本地 `StorageRoot/VideoProDrafts`；不联网。
- 安全：草稿读取 JSON 解析失败不崩溃（标 corrupt）；不执行草稿内任何内容；删除需确认；不删源媒体/已保存工程。

### 5.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `VideoEditorDraft` 扩展：`listEntries()/migrateLegacyUntitled/removeAllCorrupt/url(for:)` 一致性 + 索引编解码纯逻辑可抽 `VideoDraftIndexCore`（Foundation-only 进 harness） | harness：key hash 稳定、旧键/新键不冲突、迁移后旧文件删除新文件可解码、损坏 `.dtl` 标记 corrupt 且 Clean 只删它、索引 roundtrip/损坏回退、列表排序 |
| Store | `VideoEditorStore` draftSourceKey 隔离、init 迁移、newProject/loadProject/noteProjectFile 同步、restore/discard、`loadDraft(keyHash:)`；草稿索引写 | 单测/桥 E2E：两会话各自 save 写不同 key；UI 路径 `new`/`load` 后 `projectFileURL` 同步；旧 `untitled` 迁移；重启后桥 `/video/edit draft op=list` 列出元数据且不返回 .dtl 正文 |
| UI | Project 区 `Drafts…`；`VideoDraftLibrarySheet`；三语/AX；离屏快照 `videodraftlibrary` | 新增 `tests/video-draft-isolation-e2e.py` 并登记 `video-draft-isolation`：≥12 checks（两会话草稿隔离、旧 untitled 迁移、UI/bridge 一致性、list/open/delete/corrupt cleanup、重启后草稿仍在、快照）；本地化/格式/Sheet 检查通过 |
| 回归 | VideoPro 草稿与工程 | `video-pro-page`、`video-project-save-history`、`video-project-pack`、`video-timeline-range`、`video-clip-replace` 相关 area 通过；`video-project-save-history` 的 saved-project 草稿清理不变 |

**依赖与批次**：Core/Store（批 1）→ 桥/清单（批 2）→ UI/E2E（批 3）；不依赖其它七项。

### 5.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 新会话读不到旧未命名草稿（UUID 变化） | 旧 `untitled` 一次性迁移到首个无己键会话；此后草稿清单「Drafts…」全局可见并可 Open；不自动串工程 |
| 会话 A 的草稿被会话 B 打开后保存覆盖 | Open 默认以未命名（`projectFileURL=nil`）载入，不绑定 A 的工程；保存需用户显式选择路径 |
| UI 与桥行为分叉（projectFileURL 不同步） | 把 `noteProjectFile` 收进 `loadProject/newProject/saveProject` 内部，桥去掉旁路；E2E 同时走桥与 UI 语义 |
| 迁移竞态（两个会话同时 init） | `@MainActor` 串行；迁移先读旧键→写新键→删旧键，失败保留旧键不丢数据 |
| 索引损坏/过期 | 索引只作标题/路径补充，列表以扫描为准；损坏忽略/重建；不删任何 `.dtl` |
| 既有保存/备份流被草稿键变化影响 | `saveProject` 的 previousKey/newKey 清理逻辑已按 `draftSourceKey` 泛化；回归 `video-project-save-history` |

---

## 6. ⑥ ImagePro I-23：图像批量修图逐图参数覆盖与取消后恢复（M）

### 6.1 用户场景

一个文件夹里 50 张图批量转 WebP/压缩：大多数用同一套参数，但两张横幅需要不同长边、一个产品图要 PNG 透明输出；现在只能拆成多批。另一个常见情况：300 张批到 40 张时用户要出门点了取消，回来想继续剩下的 260 张，但 manifest 把剩余项标成 `cancelled`，只有「Retry Failed」能补跑失败项，没有「继续剩余」。用户希望：像批量水印一样能给单张图设覆盖参数（format/quality/长边/抠图/调整预设），运行/补跑按项生效；取消后能一键继续剩余项，done 的产物不重跑。

### 6.2 现状依据（2026-12-24 `9a26345b` 复核）

- **EXISTS** manifest：`ImageBatchEditManifestCore`（`ImageBatchEditManifestCore.swift:7-120`）`Operation { format, quality, longEdge?, presetName?, filterRaw?, cutout, adjustJSON? }`（`:25-46`）、`Item { id, sourceRelativePath, outputRelativePath?, state, errorCode?, attempts, lastAttemptAt? }`（`:48-69`，**无 override**）、`Manifest { version=1, batchID, folder, outputDirName, operation, createdAt, updatedAt, items }`（`:71-92`）、`Summary { total, done, failed, pending, cancelled, skipped }`（`:95-106`）、`ValidationFailure { manifestInvalid, invalidVersion, invalidPath, duplicateID }`（`:109-120`）、`currentVersion = 1`（`:116`）、`retryIndices` 只返 `.failed`（`:164-168`）、`mark`（`:188-219`）、`cancelPending`  pending→cancelled（`:221-231`）、`validate` 要求 `version == currentVersion`（`:235-257`）、`expectedDimensions/verifyReadback`（`:287-330+`）。
- **EXISTS** Store：`ImageBatchEditStore`（`ImageBatchEditStore.swift:9-92` 声明 + `ManifestView` 含 `operation/items/summary` bridgeJSON）：`start(folder:format:quality:longEdge:recursive:presetName:inlineAdjust:cutout:conversationID:traceID:)`（`:101-140`，`supportedFormats = ["jpeg","png","heic"]`，cutout 仅 png）、`retryFailed(jobID:)`（`:153-184` 只跑 failed，新 Job `retryOf` 原 job）、`manifestView`（`:200-222`）、`writeManifest`（`:238-253` .bak + pretty sortedKeys + atomic）、`cancel`（`:256-260`）、`execute`（`:285-407`：逐项 `processItem`；done/failed 用 `mark`；取消时 `cancelPending` + `JobStore.finish(.cancelled)`）、`processItem`（`:409-500`：大图护栏、`ImageTransforms.load`、`resolvedParams(for: operation)`、`ImageTransforms.resized`、格式写盘、`verifyReadback`）。
- **EXISTS** Core 校验：`ImageBatchEditCore.validationError(folder:format:)`（`ImageBatchEditCore.swift:24-33`）、`supportedFormats`（`:22`）、`inputFiles/outputURL`（`:36-86`）。
- **EXISTS** 桥/UI：`POST /image/batch-edit/retry`、`GET /image/batch-edit/manifest`（`AutomationServer.swift:594-595,1704-1730`）；`JobDetailView` 对 `source=="image-batch-edit"` 显示 `ImageBatchEditSummaryView`（`JobDetailView.swift:93-100`，`canRetry: summary.failed > 0`；`reloadImageBatch`/`retryImageBatch` `:348-364`）；`ImageBatchEditSummaryView`（`ImageBatchEditManifestView.swift:1-54`）只有 Retry Failed/Show Output；`JobControl` 取消（`JobControl.swift:21`）；入口：Agent `batchEditImages` 工具（`BrowserToolProvider+Jobs.swift:421-470`）、`ArtifactsPanel.reprocessImages`（`ArtifactsPanel.swift:243-250` 硬编码 jpeg 0.9）、`JobChainRunner`；**无批量修图 UI Sheet、无逐图 override、无 resume**。
- **对照**：批量水印（I-22，v0.9.51）已实现逐图 `override` + OverridesSheet：
  - `ImageBatchWatermarkManifestCore.swift:22-23` `var override: ImageWatermarkParams?`、`:165-231` `overrideValidationCode/effectiveParams/effectiveSource/setOverride/clearOverride/clearAllOverrides/setBaseOperation`、schema v2 兼容 v1 `decodeIfPresent`。
- **MISSING** 批量修图逐图 override（manifest v2）、取消后继续剩余项、Overrides Sheet/桥/入口。

### 6.3 设计契约

- **Core（`ImageBatchEditManifestCore.swift`）**：
  - `currentVersion = 2`、`legacyVersion = 1`、`schema` 可保持整数 version（不改字段名；或加 `schema` 字符串？——沿用现有 `version` 整数：v1 读入后按 2 编码写出，`validate` 接受 `version == 1 || version == 2`；`mark`/`retryIndices` 不变）。
  - `Item` 追加 `var override: Operation? = nil`（手写 `CodingKeys`/`decodeIfPresent`/`encodeIfPresent`；`init` 默认 nil；`Equatable` 自动）。
  - `static func effectiveOperation(for item: Item, manifest: Manifest) -> Operation`：`item.override ?? manifest.operation`。
  - `enum OverrideFailure: Error, Equatable, Sendable { case itemNotFound, itemDone, jobActive, invalidOverride(String), invalidParams(String) }`（code:`item-not-found/item-done/job-active/invalid-override/invalid-params`）。
  - `static func overrideValidationCode(for operation: Operation) -> String?`：format 必须 `jpeg/png/heic`（`invalid-format`）；`quality` 0...1（`invalid-quality`）；`longEdge` nil 或 16...20000（`invalid-long-edge`）；`cutout && format != "png"`（`invalid-cutout-format`）；`presetName`/`filterRaw`/`adjustJSON` 可空（preset 不存在在运行时按现有 `resolvedParams` 回退 base/内联——或按 `invalid-preset` 校验？默认只校验结构，不存在 preset 在运行时不报错、按既有逻辑；写进文档）。
  - `static func effectiveSource(for item: Item) -> String { item.override == nil ? "batch" : "custom" }`（若 override 无效，运行前/运行中判失败 `invalid-override`，不静默回退，对齐水印 I-22）。
  - `static func setOverride(itemID: UUID, operation: Operation?, in manifest: inout Manifest) -> Result<Void, OverrideFailure>`（不存在 `itemNotFound`；done `itemDone`；nil = 清空 override；非 nil 校验 `invalidOverride(code)` 后 `clamped` 写入）；`clearOverride(itemID:in:)`；`clearAllOverrides(in:) -> Int`（跳过 done）；`setBaseOperation(_ operation: Operation, in manifest: inout Manifest) -> Result<Int, OverrideFailure>`（校验 `invalidParams`；返回受影响的无 override 非 done 项数；保存新基础参数）。
  - `static func resumeIndices(_ manifest: Manifest) -> [Int]`：`state == .cancelled || state == .pending`（保持原顺序）；`static func retryIndices` 保持只 `.failed`。
  - `validate`：允许 v1/v2；v2 若 `item.override != nil` 不强制有效（无效 override 在运行时按 `invalid-override` 失败并可被 Overrides 编辑修正——或 validate 拒绝？水印 I-22 的做法：运行前 `overrideValidationCode` 非 nil → 该项失败 `invalid-override` 零输出；manifest 仍可加载以便用户在 Overrides Sheet 修正。沿用）。
  - `Manifest.decode` 兼容 v1（缺 override 键 nil）；编码写出 v2。
- **Store（`ImageBatchEditStore`）**：
  - `ManifestView` 增 `version`、每项 `override` 是否存在 + `effectiveSource` + `invalidOverrideCode`（bridgeJSON 新增字段，旧字段不变）。
  - `execute`：对每个 index，`let op = effectiveOperation(for: item, manifest: manifest)`；若 `overrideValidationCode(for: op) != nil` → 直接标 `.failed` + `.invalidOverride`（新增 ErrorCode `invalidOverride = "invalid-override"`），不读源/不写输出；否则用 `resolvedParams(for: op)`/`filterRaw`/`format`/`quality`/`longEdge`/`cutout` 走 `processItem`（`processItem` 参数从 `operation` 派生）。
  - `resume(jobID:) -> Result<RetryOutcome, RetryFailure>`：校验 job 存在/`source=="image-batch-edit"`/非 active/有 manifest 输出目录；`let indices = resumeIndices(manifest)` 非空否则 `.noRemainingItems`（新增 `RetryFailure.noRemainingItems` code `no-remaining-items`）；新 Job `retryOf: jobID`；`launchRetry(... isRetry:true)`（对 `cancelled/pending` 项重跑；`mark(.done/.failed)` 更新；不触碰 done/failed/skipped）；原 job 记录不变。
  - `updateOverride(jobID: UUID, itemID: UUID, operation: Operation?) -> Result<Void, OverrideFailure>` / `updateBaseOperation(jobID:operation:)`：要求 job 存在、`source=="image-batch-edit"`、非 active（`jobActive`）；读 manifest、调 Core、`writeManifest`（.bak + 原子）。`manifestView` 同步。
  - `cancel` 语义不变；取消后 manifest 的 pending→cancelled 保留（`resume` 依据）。
  - `retryFailed` 保持只 failed。
- **UI**：
  - ImagePro Canvas 菜单（`ImageEditorView.swift:484-491`，Batch EXIF / Batch Watermark 旁）新增「Batch Edit…」打开 `ImageBatchEditSheet`（`DesireSheetScaffold` 560×460）：选择文件夹（NSOpenPanel directory）、格式 Picker（jpeg/png/heic）、quality slider、longEdge 可选（空=原尺寸）、recursive toggle、cutout toggle（且 format 非 png 时禁用并说明）、调整预设 popup（`ImageAdjustPresetStore.shared.presets` 可选）、Start 按钮 → `ImageBatchEditStore.shared.start(...)`（conversationID:nil）→ 关闭 Sheet（Job 在 Jobs 面板看）。（若 Day-0 发现 Sheet 超出容量，最小可裁剪为只在 Job 详情提供 Overrides + Continue，但入口仍建议保留最小 Sheet；放可裁剪列表。）
  - `ImageBatchEditSummaryView`：`canRetry` 同时看 `summary.failed > 0`；新增 `canResume: summary.cancelled + summary.pending > 0` 按钮 `Continue Remaining (N)`（AX `jobs.imageBatch.resume`）；新增 `Overrides…` 按钮（AX `jobs.imageBatch.overrides`）打开 `ImageBatchEditOverridesSheet`。
  - `ImageBatchEditOverridesSheet`（`DesireSheetScaffold` 620×520）：列出 items（source 相对路径/状态/有效来源 base|custom|invalid code）；选中行编辑：format picker、quality、longEdge、cutout、preset；`Set Override`、`Reset`（回 base）、`Clear All`；顶部显示 base operation 摘要 + `Edit Base…`（内联修改 format/quality/longEdge/cutout/preset 并 `updateBaseOperation`）；作业活动时全部禁用并提示；done 项只读。
  - `JobDetailView`：`reloadImageBatch` 后把 `canResume`/overrides 回调接线；job 结束态刷新。
- **桥**（独立扩展文件，如 `AutomationServer+V0952.swift`）：`POST /image/batch-edit/override {jobID, itemID, operation?:{format?,quality?,longEdge?,cutout?,presetName?,filterRaw?,adjustJSON?}}`、`POST /image/batch-edit/override/clear {jobID, itemID}`、`POST /image/batch-edit/base-operation {jobID, operation}`、`POST /image/batch-edit/resume {jobID}`；返回 `{ok, …}` 错误码同 `OverrideFailure`/`RetryFailure`（`invalid-job/not-image-batch/job-active/item-not-found/item-done/invalid-override/invalid-params/manifest-missing/manifest-invalid/no-remaining-items`）；`GET /image/batch-edit/manifest` 增 `version/override/effectiveSource/invalidOverrideCode`（旧字段不变）。全部进 `ep`/BRIDGE/check-routes。
- **持久化**：manifest v2（`Edited/manifest.json` + `.bak` 沿用）；旧 v1 读入兼容、下次写入升 v2；不新增 UserDefaults/同步域；不覆盖源图。

### 6.4 状态机、真值表与错误码

```
job: pending → running ──done/failed per item──▶ done/failed
                │
                └─ cancel ─▶ remaining pending→cancelled；job=cancelled
                                   │
                                   └─ resume ─▶ new job (retryOf) 只跑 cancelled+pending ─▶ done/failed
running: override edit rejected (job-active)；终态非 done 项可改；done 不可改
```

| 场景 | 前置 | 结果 |
|---|---|---|
| 运行某 item | 无 override | 用 `manifest.operation`（base） |
| 运行某 item | 有效 override | 用 override（format/quality/longEdge/cutout/preset/adjust） |
| 运行某 item | invalid override（如 cutout+format=jpeg） | 该项 failed `invalid-override`，零输出，其他项不受影响 |
| 运行某 item | override 带不存在的 presetName | 按 `resolvedParams` 既有逻辑（preset 找不到则无调整，不报错；或 Day-0 校验存在性→ `invalid-override`；默认沿用现有 `resolvedParams` 行为） |
| 编辑 override | job 非 active，item 非 done | 校验后写 manifest（.bak+原子） |
| 编辑 override | job active | `job-active` 零写 |
| 编辑 override | item done | `item-done` 零写 |
| 清空 override | 同上 | 回 base |
| 修改 base operation | job 非 active | 写 base；无 override 的项受影响，有 override 的项不变 |
| 补跑失败项 | failed 非空 | 新 Job 只跑 failed（沿用 `retryFailed`） |
| 继续剩余项 | cancelled/pending 非空 | 新 Job 只跑 cancelled/pending；done 产物 hash/mtime 不变；failed 不重跑 |
| 继续剩余项 | 无剩余 | `no-remaining-items` 零写 |
| 取消后立即 resume | 新 job 运行中 | 第二次 resume 对原 job 仍可（但原 job 终态）— 默认以 `retryOf` 原 job 定位，运行中拒绝 `job-active`（新 job active 时旧 manifest 仍可读） |
| 旧 v1 manifest | 读取 | 兼容（无 override）；下次写入 v2 |
| 大图/坏文件 | 任意 | 既有 `large-image-limit`/`load-failed` 不变 |

错误码：`invalid-job`、`not-image-batch`、`job-active`、`item-not-found`、`item-done`、`invalid-override`（带子原因 `invalid-format/invalid-quality/invalid-long-edge/invalid-cutout-format`）、`invalid-params`、`manifest-missing`、`manifest-invalid`、`no-remaining-items`、`no-failed-items`（既有）。

### 6.5 UI 线框（文字）

```
Batch Edit（DesireSheetScaffold 560×460）
┌──────────────────────────────────────────────────────────────┐
│ Batch Edit Images                                             │
│ Folder [ /Users/me/Photos          ] [Choose…]                │
│ Format [JPEG ▾]  Quality [──●── 0.90]                          │
│ Long edge [      ] px (empty = original)   [✓] Include subfolders │
│ [ ] Cutout (PNG only)          Preset [ None ▾]               │
│                                        [Cancel]  [Start]      │
└──────────────────────────────────────────────────────────────┘

Job Detail（image-batch-edit）
┌──────────────────────────────────────────────────────────────┐
│ Edited 40/300 · 0 failed · 260 remaining                      │
│ Manifest: …/Edited/manifest.json (backup on rewrite)          │
│ [Continue Remaining (260)] [Overrides…] [Show Output]         │
└──────────────────────────────────────────────────────────────┘

Per-image Overrides（DesireSheetScaffold 620×520）
┌──────────────────────────────────────────────────────────────┐
│ Base: JPEG q0.90 · longEdge — · adjust "Web"     [Edit Base…] │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ a.jpg    done      batch                                   │ │
│ │ b.jpg    cancelled custom  (PNG q1.0 longEdge 1600)       │ │
│ │ c.jpg    pending   invalid (invalid-cutout-format)        │ │
│ └──────────────────────────────────────────────────────────┘ │
│ Selected: format [PNG ▾] quality [1.0] longEdge [1600]        │
│           cutout [✓] preset [None ▾]                           │
│                    [Set Override] [Reset] [Clear All] [Close] │
└──────────────────────────────────────────────────────────────┘
```

### 6.6 性能与安全预算

- manifest ≤ 数百 KB；override 校验 O(1)；覆写 manifest 走 .bak + 原子；run 循环 O(items)；`resume` 不重读 done 项（不加载其像素）。
- 不改变像素算法/输出命名/校验；不覆盖源图；大图护栏在每个 item 前保持。
- 安全：override 只来自本地 UI/桥（本地自动化鉴权面同现有）；不执行任意代码；`operation` JSON 字段白名单；路径仍 `resolveInside(folder, relative:)` 校验。

### 6.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `ImageBatchEditManifestCore` v2/override API/`resumeIndices`/校验；`tests/run.sh` + `testV0952Core` 分节 | harness：v1 解码→v2 编码→再解码；override roundtrip；`effectiveOperation`；`overrideValidationCode` 各分支；`setOverride/clearOverride/clearAll/setBaseOperation` 状态门（done/itemNotFound）；`resumeIndices` 只 cancelled+pending；`validate` v1/v2/坏路径/坏 ID；`invalidOverride` 不进 validate 拒绝但运行时判失败 |
| Store/Service | `ImageBatchEditStore` 逐项 effective operation、`invalid-override` 失败零输出、`resume`、override/base 更新（job-active 拒绝）、manifestView 新字段 | 桥 E2E：运行带 override 混批（PNG/JPEG 不同输出正确）；invalid override 项 failed 且无输出、其余成功；取消后 resume 只补剩余且 done 产物 hash/mtime 不变；done 项/active 拒绝改；v1 manifest 兼容；`.bak` 存在 |
| UI/桥 | `ImageBatchEditSheet` 入口、`ImageBatchEditSummaryView` Continue/Overrides、`ImageBatchEditOverridesSheet`；4 个新桥端点；三语/AX；离屏快照 `imagebatchoverrides` | 新增 `tests/image-batch-overrides-e2e.py` 并登记 `image-batch-overrides`：≥14 checks（override set/clear/base、运行生效、invalid 失败、resume、job-active/item-done 拒绝、manifest v1 兼容、快照）；本地化/格式/Sheet 检查通过；`check-capture-actions.py` 工具名不变 |
| 回归 | 批量修图/水印/批处理 | `image-batch-retry`、`image-watermark-overrides`、`image-batch-exif`、`image-batch-exif-retry` 相关 area 通过 |

**依赖与批次**：Core（批 1）→ Store/桥（批 2）→ UI/E2E（批 3）；与 I-22 水印实现同模式但不改水印。

### 6.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| v1 manifest 被误拒/写坏 | `validate` 接受 1/2；解码 `decodeIfPresent`；写前 `.bak` + 临时文件 + 原子（沿用 `writeManifest`）；harness 往返覆盖 |
| invalid override 静默回退到 base 导致输出不符预期 | 运行前校验，非法项直接 failed `invalid-override` 零输出；E2E 断言无文件生成 |
| resume 重跑 done 项覆盖产物 | `resumeIndices` 只取 cancelled/pending；E2E 对比 done 输出 hash+mtime 不变 |
| 运行中改参数竞态 | `job-active` 拒绝；UI 活动时禁用按钮；Store 再校验一次 |
| 改动现有 `retryFailed`/取消语义回归 | 保留 `retryIndices` 与 `cancelPending` 行为；`retryFailed` 路径不动；回归 `image-batch-retry` |
| Overrides Sheet 过大拖累容量 | 可裁剪顺序靠后：先交付 override Core/Store/桥 + Job 详情 Overrides/Continue；Batch Edit 入口 Sheet 按时间可顺延并记录 |

---

## 7. ⑦ 办公能力 O-25：XLSX 删除工作表引用安全改写为 `#REF!`（L）

### 7.1 用户场景

工作簿里 `Summary` 用公式引用 `RawData`；用户想删掉 `RawData`，Excel 的做法是删除工作表并把引用改成 `#REF!`（用户随后可修正公式），而 Desire 现在一律拒绝 `formula-reference`。用户希望：删除前知道有多少公式引用会被改写成 `#REF!`（哪些表、多少处），确认后完成删除；引用所在公式由 tokenizer 安全改写，字符串/外部引用不动，图表/透视等无法安全处理的载体仍然明确拒绝且零写；操作仍走 Office 备份历史可回滚。

### 7.2 现状依据（2026-12-24 `9a26345b` 复核）

- **EXISTS** 结构核心：`XLSXSheetStructureCore`（`XLSXSheetStructureCore.swift`）：`delete(...)` 在 `:526-528` 检查 `sheetReferences(target.name, in: allFormulaText(...))` 即返回 `.formulaReference`；`:251-258` `allFormulaText` 汇总 sheet XMLs + `<definedNames>`；`rename`（`:315-348`）已支持 `rewriteFormulaReferences: Bool`，为 false 时见引用拒绝、为 true 时放行（由 Service 做改写）；`duplicate`（`:467-512`）拒绝 `sourceRelsXML` 含 `<Relationship` 或 drawing/legacyDrawing/tableParts/controls/pivotTable/oleObjects/extLst；`Failure` code 含 `formulaReference="formula-reference"`、`unsupportedContent="unsupported-content"` 等（`:32-64`）。
- **EXISTS** 公式重写器：`XLSXFormulaRewriteCore`（`XLSXFormulaRewriteCore.swift:7-56`）`Failure { formulaUnsupported, formulaSyntax, formulaRewriteLimit }`；`rewriteFormula(_ raw:oldName:newName:rewrittenCount:)`（`:165-296`）手写 tokenizer：双引号字符串原样跳过（支持 `""` 转义）、单引号标识符/3D（`'Sheet 1:Sheet 2'!`）、大小写不敏感 `equalsSheet`、外部引用 `isExternal`（`[Book]`）不动、引号规范化 `quotedName`；`containsReference`（`:298`）；`scanUnsupportedPart`（`:404-449`：图表/透视等 `sheet="X"` 属性或 `<f>/<formula>` 引用旧表 → `formulaUnsupported`）；`rewriteRename(workbookXML:sheetParts:tableParts:otherParts:oldName:newName:) -> Plan`（`:451+`：处理 worksheet `<f>/<formula>/<formula1>/<formula2>`、workbook `<definedName>`、tables `<calculatedColumnFormula>/<totalsRowFormula>`、CF/DV，统计 `Stats { formulaElements, definedNames, tableFormulas, conditionalFormulas, validationFormulas, rewrittenReferences, changedParts }`，`maxTotalXMLBytes=128MB`、`maxFormulaReferences=500_000`）。
- **EXISTS** Service：`XLSXSheetStructureService.Op`（`XLSXSheetStructureService.swift:7-15`：`add/duplicate/rename/delete/move/hide/show`）；`perform`（`:52-420+`）：unzip → 保护门禁（O-24）→ 按 op 变换 → zip + `unzip -t` + 独立回读；`rename` 分支（`:295-340`）调 `XLSXFormulaRewriteCore.rewriteRename`；`delete` 分支（`:342-362`）调 `XLSXSheetStructureCore.delete(... allSheetXMLs: try allSheetXMLs(excluding: ordinal))` 并删部件；`Outcome { outputURL, sheets, formulaRewrite: Stats? }`（`:17-21`）；写前 Office 备份历史/失败回滚（`:50-120`? 由 `OfficeBackupHistoryService.beginBackup/commit/rollback` 包裹，见 `perform` 外层）。
- **EXISTS** Viewer/桥/测试：`SpreadsheetViewerView.deleteSheetPrompt()`（`:1031-1045`）提示「A backup is kept…」，`performSheetOp(.delete(...))`（`:1047-1080`），`flash` 已支持 `outcome.formulaRewrite` 文案（`:1070-1077`）；桥 `spreadsheetSheetOp`（`AutomationServer+V0948.swift:257-324`）：`op:"delete"` 要求 `confirm:true`，返回 `formulaRewrite` stats；`POST /documents/spreadsheet/sheet-op` 文档（`AutomationServer.swift` 附近）；旧 E2E `tests/v0948-deep-e2e.py:772-777` 断言「O-19 formula reference rename refused…」实际调的是 `op:"rename"` 未带 rewrite 参数（`rename` 拒绝）——注意核对：测试标题写 rename；harness `tests/main.swift:46234` 断言 `XLSXSheetStructureCore.rename` 无 rewrite 时 `.formulaReference`；`tests/main.swift:46630` 断言 `delete` 的 `lastVisibleSheet`。
- **MISSING** `rewriteDelete`（把引用改为 `#REF!`）、`delete` 的 `rewriteReferences` 开关与 preview、Service/桥/Viewer 的确认提示与统计、公式删除改写的 harness/E2E。

### 7.3 设计契约

- **Core（`XLSXFormulaRewriteCore.swift` 扩展）**：
  - 复用现有 tokenizer，新增 `static func rewriteDeleteFormula(_ raw: String, deletedName: String, rewrittenCount: inout Int, unsupportedCount: inout Int) throws -> String`：
    - 命中被删表名的单元格引用（`Deleted!A1`、`'Deleted'!A1`、`Deleted!A1:B2`、`'Deleted'!A1:B2`、`$Deleted!$A$1`?——Excel 公式中工作表名不带 `$`，只需 `Deleted!` 前缀）→ 输出 `#REF!`（区间引用 `Deleted!A1:B2` → `#REF!`；Excel 实际把整个引用替换成 `#REF!` 错误字面量，区域引用会变成 `#REF!` 而非 `#REF!:B2`——Day-0 用最小样本核对真实 Excel 输出并记录；若区域变 `#REF!` 则一个引用计数 1）；
    - 3D 引用含被删表（`Sheet1:Deleted!A1` 或 `Deleted:Sheet3!A1` 或 `'Sheet 1:Deleted'!A1`）：Excel 行为是该 3D 引用整体变 `#REF!`；默认整体替换为 `#REF!` 并计数 1；如果 Day-0 无法确认则 `throw .formulaUnsupported("3D reference through deleted sheet")` fail-closed；
    - 字符串字面量、外部工作簿引用（`[Book]Deleted!A1`）、普通函数名/文本不动；
    - 源码里 `#REF!` 已是错误字面量不动；
    - 引号规范化：若被删表名含空格/特殊字符，`'Deleted Name'!A1` → `#REF!`；大小写不敏感匹配。
  - 新增 `static func previewDelete(workbookXML:sheetParts:tableParts:otherParts:deletedName:) -> DeletePreview`：不写、不抛（或返回 `Result`）：`referencingParts: [String]`、`referencingSheets: [String]`（`allFormulaText` 扫描出的 sheet 名，用于 UI 提示）、`referenceCount: Int`、`unsupported: [String]`（`scanUnsupportedPart` 命中项）、`truncated`。
  - 新增 `static func rewriteDelete(workbookXML:sheetParts:tableParts:otherParts:deletedName:) throws -> Plan`：流程与 `rewriteRename` 对称——先总量上限检查 → 扫描 `otherParts` 的 `scanUnsupportedPart`（含被删表名 → `formulaUnsupported`）→ 改写 workbook `<definedName>`、tables、CF/DV、所有 worksheet `<f>/<formula>`（包括被删 sheet 自身不参与，调用方不传被删 sheet XML？——调用方传删除后的 sheet 集合；被删表的公式随部件删除）→ 统计 `Stats`（复用 `rewriteFormulaElements` 通用化：rename 与 delete 共用扫描器，delete 用不同替换回调）。
  - 保持 `rewriteRename` 行为不变（回归 O-23 harness/E2E）。
- **结构核心（`XLSXSheetStructureCore.delete`）**：
  - 签名扩展为 `delete(workbookXML:relsXML:contentTypesXML:ordinal:sheetXMLs:rewriteReferences: Bool = false)`；`rewriteReferences == false` 保持现有 `formulaReference` 拒绝（旧调用/旧测试不变）；`rewriteReferences == true` 时不再做 `sheetReferences` 预拒（引用由 Service 的 `rewriteDelete` 改写；若存在无法改写载体由 Service 抛 `formula-unsupported` 零写）；`lastSheet`/`lastVisibleSheet` 校验保持在前。
- **Service（`XLSXSheetStructureService`）**：
  - `Op.delete(Int, rewriteReferences: Bool` 默认 false 以保持旧行为？——Swift enum 关联值无默认；用 `case delete(Int, rewriteReferences: Bool = false)` 可带默认值？Swift 枚举 case 不支持默认关联值；改为新增 `case deleteWithRewrite(Int)` 或保留 `delete(Int)` 并在 `perform` 增加参数 `rewriteReferences: Bool = false`。**默认决策**：`perform(path:op:output:rewriteReferences: Bool = false)`（外部调用默认 false = 旧行为；Viewer/桥显式 `rewriteReferences:true`），`Op.delete(Int)` 保持；`previewDelete(path:ordinal:) -> DeletePreview`（只读：读 workbook/rels/parts 不过保护门禁？preview 仍需只读；返回 `referencingSheets/referenceCount/unsupported/protected`）；`delete` 分支：保护门禁（O-24）→ 若 `rewriteReferences` 为 false 且存在引用 → 抛 `formula-reference`（可带 `preview` 信息？保持 code）；若为 true：先在原包部件上计算 `rewriteDelete`（被删 sheet 部件排除），写回改写后的部件，再按现有逻辑删 sheet 部件/rels/contentTypes，`clearCalcChainIfNeeded` + `applyRecalc`，`Outcome.formulaRewrite = stats`；若 `rewriteDelete` 抛 `formulaUnsupported`/`formulaSyntax`/`formulaRewriteLimit` → 映射为 `Failure("formula-unsupported"/"formula-syntax"/"formula-rewrite-limit", …)` 零写（不进入 zip/备份提交）。
  - `perform` 仍用 Office 备份历史 + 回滚（既有）；无引用时 `rewriteReferences:true` 直接删（stats 全 0）。
- **Viewer（`SpreadsheetViewerView`）**：
  - `deleteSheetPrompt()`：先调 `XLSXSheetStructureService.previewDelete(path:ordinal:)`：若有 `unsupported` 非空 → 提示「无法安全改写引用（图表/透视等）：…」并禁用删除（或点删除后显示错误）；否则若有 `referenceCount > 0` → 弹确认说明「删除 “RawData” 会把 N 处引用（Summary 等）改写为 #REF!」+ 勾选确认 + 删除；无引用走现有确认；删除调用 `performSheetOp(.delete(activeSheetIndex), activeAfter:, rewriteReferences: true)`；`flash` 用 `outcome.formulaRewrite.rewrittenReferences` 文案（已有）。
  - `performSheetOp` 增参数 `rewriteReferences: Bool = false`（仅删除传 true；其它 op 不变）。
- **桥（`spreadsheetSheetOp`，`AutomationServer+V0948.swift:257-324`）**：
  - `op:"delete"` 增可选 `rewriteReferences?:bool`（默认 false：保持旧行为——对引用拒绝 `formula-reference`，兼容旧测试/脚本；true：改写为 `#REF!` 并返回 `formulaRewrite`）；可选 `preview?:bool` 或新增 `op:"delete-preview"` → 只读返回 `{ok, referencingSheets, referenceCount, unsupported, protected}`（`sheet` 1-based）。
  - 返回 `formulaRewrite`（已有，含 `rewrittenReferences` 等）。
  - `ep` 描述、`docs/BRIDGE.md` 更新；`tests/check-routes.py` 通过。
- **持久化/产物**：只写目标 xlsx（原地经 Office 备份历史 + `.bak`，或 `output` 另一路径时同样校验）；`#REF!` 是 Excel 标准错误字面量，写入 `<f>` 文本（如 `<f>#REF!+1</f>` 或 `SUM(#REF!,A1)`——Day-0 用样本验证 Excel 可打开/重算缓存写入由 `applyRecalc` 标 fullCalcOnLoad）；缓存值 `<v>` 可保留旧值或清空？——`applyRecalc` 设置 `fullCalcOnLoad`，旧 `<v>` 可能陈旧；默认保留原 `<v>` 不动（Excel 打开即重算；与 rename 路径一致）。保护门禁/加密/坏包行为不变。

### 7.4 状态机、真值表与错误码

```
Delete Sheet (Viewer/桥)
 ├─ previewDelete（只读）
 │    ├─ unsupported 非空 → 拒绝（formula-unsupported）零写
 │    ├─ referenceCount > 0 → 确认弹层「N 处引用将改为 #REF!」
 │    └─ referenceCount == 0 → 普通删除确认
 └─ perform(.delete, rewriteReferences:true/false)
      ├─ 保护（sheet/workbook lock）→ sheet-protected 零写（最前）
      ├─ 表数/最后可见表校验 → last-sheet/last-visible-sheet 零写
      ├─ rewriteReferences=false 且有引用 → formula-reference 零写
      ├─ rewriteReferences=true → rewriteDelete
      │     ├─ formula-unsupported/formula-syntax/formula-rewrite-limit → 零写
      │     └─ 成功 → 删部件 + zip + unzip -t + 回读 → 备份提交
```

| 公式载体/引用形态 | rewriteDelete 结果 |
|---|---|
| worksheet `<f>` 普通/共享/数组：`RawData!A1` | `#REF!`（整引用）；计数 +1 |
| 区间：`RawData!A1:B2` / `SUM(RawData!A1:B2)` | `#REF!` → `SUM(#REF!)`（Day-0 核对 Excel 行为并记录） |
| 带引号/空格：`'Raw Data'!A1` | `#REF!` |
| 大小写差异：`rawdata!A1` | `#REF!`（`equalsSheet` 不区分大小写） |
| 字符串字面量 `"RawData!A1"` | 不动 |
| 外部工作簿 `[Book.xlsx]RawData!A1` | 不动 |

| 其它载体 | rewriteDelete 结果 |
|---|---|
| workbook `<definedName>` 公式 | 改写；计数 |
| tables `<calculatedColumnFormula>` / `<totalsRowFormula>` | 改写；计数 |
| 条件格式/数据验证公式 | 改写；计数（与 O-23 同范围） |
| 图表/透视缓存引用 `sheet="RawData"` 或 `<f>` 含 `RawData!` | `formula-unsupported` 零写 |
| 外部链接/OLE/controls 等 | 若引用被删表 → `formula-unsupported` 零写；不引用则不触碰 |
| 被删表自身的公式 | 随部件删除，不扫描/不改写 |

| 操作 | 结果 |
|---|---|
| `delete` 无改写 + 有引用 | `formula-reference` 零写（旧行为） |
| `delete` 无改写 + 无引用 | 直接删除（旧行为） |
| `delete` 改写 + 有引用 + 支持载体 | 删除 + 引用改 `#REF!` + 返回 stats |
| `delete` 改写 + 不支持载体 | `formula-unsupported` 零写 |
| `delete` 保护表/结构保护 | `sheet-protected` 零写（O-24 优先） |
| `delete` 最后表/最后可见表 | `last-sheet`/`last-visible-sheet` 零写 |
| `delete-preview` | 只读；不改文件；返回统计/unsupported/protected |
| 改写后公式语法检查 | tokenizer 对未闭合字符串/坏公式 → `formula-syntax` 零写 |

错误码：`formula-reference`（未启用改写且存在引用）、`formula-unsupported`、`formula-syntax`、`formula-rewrite-limit`、`sheet-protected`（O-24）、`last-sheet`、`last-visible-sheet`、`invalid-index`、`malformed-workbook`、`unsupported-file`、`io-failed`、`verify-failed`、`backup-failed`。

### 7.5 UI 线框（文字）

```
SpreadsheetViewer 工作表菜单 / 删除确认
┌──────────────────────────────────────────────┐
│ Delete worksheet “RawData”?                  │
│ Summary 等 2 张表有 7 处公式引用它；删除后，  │
│ 这些引用会被改写为 #REF!（可用 Office 备份    │
│ 历史回滚）。                                  │
│ [ ] 我已知晓并继续                            │
│                      [Cancel]  [Delete]      │
└──────────────────────────────────────────────┘
（不支持载体时）
┌──────────────────────────────────────────────┐
│ 无法安全删除：RawData 被图表/透视等引用       │
│ （formula-unsupported）。文件未改动。         │
│                           [OK]               │
└──────────────────────────────────────────────┘
```

### 7.6 性能与安全预算

- 重写与 rename 同量级：总量 ≤128 MB、引用 ≤500k；`previewDelete` 只扫 XML 文本（不写、不 zip）；正常工作簿 < 100 ms。
- 写前 Office 备份历史 + 临时目录改动 + `zip` + `unzip -t` + 独立回读；失败零写回滚。
- 安全：不改被删表以外的结构；不删除/不修改图表等不支持载体（fail-closed）；不解除保护/加密；`#REF!` 是标准错误字面量，不引入宏/外部链接；脚本/公式内容不执行。

### 7.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `XLSXFormulaRewriteCore.rewriteDeleteFormula/rewriteDelete/previewDelete`；`XLSXSheetStructureCore.delete(rewriteReferences:)`；`tests/run.sh` + `testV0952Core` 分节 | harness：单格/区间/引号/大小写/3D/字符串/外部引用改写真值；多表/definedName/table/CF/DV 统计；图表/透视 `formula-unsupported`；未闭合字符串 `formula-syntax`；`#REF!` 已有不动；`rewriteRename` 回归；`delete(rewriteReferences:false)` 仍 `formulaReference`；`previewDelete` 只读 |
| Service/桥 | `XLSXSheetStructureService.perform(rewriteReferences:)`/`previewDelete`；`spreadsheetSheetOp` `op:"delete"` + `rewriteReferences` 与 `op:"delete-preview"`；返回 `formulaRewrite` stats | 桥 E2E：构造含 Summary←RawData 公式的 xlsx；`delete-preview` 只读统计；`delete` 默认仍 `formula-reference` 零写；`delete + rewriteReferences:true + confirm` 后重开文件公式为 `#REF!`、工作表数减 1、备份历史有版本、`unzip -t` 通过；图表引用文件 `formula-unsupported` 零写；保护表 `sheet-protected` 零写；最后表/最后可见表拒绝；`.bak`/回读 |
| UI | `SpreadsheetViewerView.deleteSheetPrompt` 引用统计确认/不支持提示；`performSheetOp` 传 rewrite；三语/AX；离屏/快照按需 | E2E：Viewer 删除带引用表（AX 确认弹层内容/勾选后删除成功）；不支持载体提示且文件未变；静态检查/本地化 |
| 回归 | XLSX 结构/改写/保护/公式 | `xlsx-structure`、`xlsx-sheet-visibility`、`xlsx-sheet-formula-rename`、`xlsx-sheet-protection`、`xlsx-formula-status`、`spreadsheet-writeback`、`xlsx-conditional` 相关 area 通过；`v0948-deep-e2e` 既有拒绝断言（rename）不变 |

**依赖与批次**：Core（批 1）→ Service/桥（批 2）→ Viewer/E2E（批 3）；依赖既有 `XLSXFormulaRewriteCore`/`XLSXSheetStructureService`；不改保护/结构既有行为。

### 7.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| `#REF!` 改写语义与 Excel 不符（尤其区域/3D） | Day-0 造最小 xlsx 用 Excel/Numbers/LibreOffice 核对（记录真实输出：单格 `#REF!`、区域 `#REF!` 还是 `#REF!A1`、3D 行为）；按核对结果实现并写进 harness；无法确认的形态 fail-closed `formula-unsupported` |
| 漏掉公式载体导致改写不完整 | 复用 O-23 已覆盖的 worksheet/definedName/table/CF/DV 扫描器 + `scanUnsupportedPart`；`rewriteDelete` 与 `rewriteRename` 共用遍历器，只换替换逻辑；E2E 多载体样本 |
| 图表/透视/外部链接带引用被静默改坏 | `scanUnsupportedPart` 命中 → `formula-unsupported` 零写（比“改一半”安全）；E2E 断言文件字节不变 |
| 旧调用/旧测试被改坏 | `rewriteReferences` 默认 false；`op:"delete"` 不传仍 `formula-reference`；`rewriteRename` 不动；回归 O-23/O-24 全过 |
| 保护表/加密/坏包 | 保护门禁保持最前（O-24）；加密/坏包沿用现有拒绝；失败零写与备份回滚 |
| 缓存值陈旧 | `applyRecalc` 设 fullCalcOnLoad（与 rename 一致）；文档说明由 Excel 重算 |

---

## 8. ⑧ 运营能力 P-24：运营账号健康检查结果持久化与批量检查（M）

### 8.1 用户场景

用户发布前挨个点「Check」看各渠道账号是否登录/可发布：现在结果只存在 `PromotionView` 的 `@State` 内存里，切页或重启就没了；同一 host 多个账号结果互相覆盖；也没有「全部检查」。用户希望：检查结果按「账号+host」持久保存（只存状态/时间/依据码，不存 Cookie/页面内容），离开页面/重启后仍能看到上次结论与检查时间（过期标 stale），并能一键按顺序检查所有已配置账号的渠道、显示进度、中途取消；也可以清除历史。

### 8.2 现状依据（2026-12-24 `9a26345b` 复核）

- **EXISTS** 判定纯逻辑：`PromotionAccountHealth`（`PromotionAccountHealth.swift:5-88`）：`State { ready, loginRequired, adapterMissing, adapterDisabled, contextInvalid, noSignal, unknown }`（`:8-28`）、`Assessment { state, detail, checkedAt?, contextMode?, contextReceipt?, code? }`（`:30-49`）、`declaredState(adapter:enabled:)`（`:51-70`）、`evaluate(loginMatched:accountItems:composerFound:)`（`:72-90`）。
- **EXISTS** 执行体：`PromotionAccountHealthChecker.check(channel:accountID:adapter:)`（`PromotionAccountHealthChecker.swift:8-68`）：`AccountExecutionContextService.openScopedTab(accountID:url:reason:"account-health")` 在账号隔离容器后台打开 composer → 等加载 → 校验上下文 → `evaluateJavaScript` 只读查登录信号/账号视图/composer → 返回 `Assessment`（含 `checkedAt`、`contextReceipt`，失败 `contextInvalid` 带 code）；`defer { scoped.close() }`。
- **EXISTS** UI 状态（全内存）：`PromotionView`（`PromotionView.swift`）`@State private var accountChecks: [String: PromotionAccountHealth.Assessment]`（`:47`）、`@State checkingHosts: Set<String>`（`:48`）、`@State healthAccountSelections: [String: UUID]`（`:48`）；`dppOpsRow(_ channel:)`（`:706-876`）按 `host` 展示 `accountChecks[host]`（`:759`）、登录引导（Open Login Page/Re-check）、账号选择菜单（`ops.health.account`）、Check 按钮（`ops.health.check`）、Author…（DPP Studio）；`checkAccount(channel:host:adapter:accountID:)`（`:863-874`）写 `accountChecks[host]`；渠道来源 `PromotionChannel.presets.filter(\.isEnabled)`（`:687`）。**键是 host 不是 accountID**，多账号同 host 覆盖；无持久化、无批量、无清除。
- **EXISTS** 持久化/桥模式：`PromotionIdentityHistoryStore`（`PromotionIdentityHistoryStore.swift:1-75`）DiskStore key + prune + loadWarning + clear；`PromotionStore.removeAccount`（`PromotionStore.swift:366-372`）现有清理挂钩（cadence/unbind）；桥 `/promotion/accounts/*`（`AutomationServer.swift:1386-1390,2989-2997`）；`AccountExecutionContextCore.Context` 提供 `bindingHashPrefix`/`origin`/`platform`（`AccountExecutionContextCore.swift:46-70`，不进桥的 `containerID`）。
- **MISSING** 健康记录持久化模型/Store、按账号键、`Check All` 批量、桥只读 list/clear、过期 stale 展示、删除账号清理。

### 8.3 设计契约

- **Core（`PromotionAccountHealthStoreCore.swift`，Foundation-only，进 harness）**：
  - `schema = "desire-promotion-account-health/1"`；`Record { accountID: UUID, host: String, state: String, detail: String, code: String?, contextMode: String?, bindingHashPrefix: String?, checkedAt: Date }`（Codable 手写，全部 `decodeIfPresent` 容错；**禁止字段**：Cookie/URL/HTML/响应体/token/containerID；`detail` 截断 300）；`File { schema, records: [Record] }`。
  - `static let maxRecords = 200`、`static let maxDetailChars = 300`、`static let staleAfter: TimeInterval = 24*3600`（过期阈值供 UI 提示，不改数据）。
  - `normalize(host:)`（trim lowercase 去尾点）；`recordKey(accountID:host:)`；`merge(existing: [Record], incoming: Record) -> [Record]`：同 key 保留较新 `checkedAt`（相等取 incoming），按 `checkedAt` 倒序，每账号每 host 最多 1 条（合并后），总数 > `maxRecords` 裁最旧；`pruneDeletedAccounts(records, liveAccountIDs) -> [Record]`；`clear(records, accountID: UUID?) -> [Record]`；`latest(records, accountID:, host:) -> Record?`；`isStale(record, now:, maxAge:)`；`load(bytes:)` 解码失败返回 nil（由 Store 处理 `.bak`/corrupt）；`encode(records)`（`.sortedKeys`、ISO8601 或时间戳——与 Store 同一编解码器）。
- **Store（`PromotionAccountHealthStore`，`@MainActor ObservableObject`）**：
  - `static let shared`；`@Published private(set) var records: [PromotionAccountHealthStoreCore.Record] = []`；`@Published private(set) var loadWarning: String?`；持久化 `DiskStore` key `promotion.accountHealth`（`DiskStore.directory/promotion.accountHealth.json`，`.bak` 备份 + 临时写 + 读回 + 原子替换，损坏回退 `.bak` 并保留 `corrupt-*` 副本，对齐 `VideoLookLibraryStore`/`PromotionIdentityHistoryStore` 模式；不用 `UserDefaults.standard`）。
  - `record(assessment:host:accountID:now:)`：从 `Assessment` 抽白名单字段（`state.rawValue/detail/code/contextMode/contextReceipt?.bindingHashPrefix/checkedAt ?? now`）→ `merge` → persist；`latest(accountID:host:) -> Record?`；`clear(accountID: UUID?) -> Int`；`removeAccount(_ id: UUID)`；`prune(liveAccountIDs:)`（启动/账号删除时调用；`PromotionStore.removeAccount` 中调用 `PromotionAccountHealthStore.shared.removeAccount(id)`）。
  - 启动时加载；无记录/损坏回退空并 `loadWarning = "corrupt-history"`。
- **批量检查（`PromotionAccountHealthBatch` 或 `PromotionView` 内协调器，@MainActor）**：
  - 输入：`[(channel: PromotionChannel, accountID: UUID, host: String)]`——只对「启用的渠道 + 已选账号（`healthAccountSelections[host]` 或每 host 唯一活跃账号；未选账号的渠道跳过并在结果里标 `skipped-no-account`）」；顺序执行：并发 1，逐个 await `PromotionAccountHealthChecker.check`；每完成一个立即 `store.record(...)` 并更新 UI；`@Published progress: (done, total)`；`@Published isRunning`；`cancel()` 在当前检查结束后停止（不再开下一个），已完成项保留。
  - UI `dppOpsRow`：`accountChecks` 移除；改为 `@ObservedObject private var healthStore = PromotionAccountHealthStore.shared`；选中账号后读取 `healthStore.latest(accountID:host:)`（若选择账号为空则 `latest(anyAccount:host:)` 回退/提示「Select Account…」）；行内显示状态 + `detail`（截断）+ 相对时间（`checkedAt`）+ `Stale` 徽标（>24h）；Check 按钮触发单个检查 → `healthStore.record`；`Check All` 按钮在 DPP Ops section 头（`ops.health.checkAll`），运行中显示进度 `N/M` + Cancel；渠道未选账号时按钮 tooltip 说明。
  - 多账号同 host：选择菜单切账号时展示各自记录（键含 accountID）；未选时展示该 host 最新一条（带 handle 标签）。
  - `PromotionView` 离开再回来/重启：`healthStore.records` 仍在。
- **桥（独立扩展文件或 `AutomationServer+PromotionAccountsSnapshot.swift` 旁）**：
  - `GET /promotion/accounts/health` → `{ok, records:[{accountID, host, state, detail, code?, contextMode?, bindingHashPrefix?, checkedAt, stale}], count, loadWarning?}`（只读；`detail` 白名单截断；不含 Cookie/HTML/keys/containerID）。
  - `POST /promotion/accounts/health/clear {confirm:true, account?:uuid}` → `{ok, cleared}`（缺 confirm `confirm-required`）。
  - 批量检查不新增桥（UI 触发，或可选 `POST /promotion/accounts/health/check {accountID, host}` 供 E2E 驱动？——E2E 可通过 `GET` 读记录并用现有 `AccountExecutionContext` 夹具/或新增只读/测试端点；默认**不新增** check 桥，E2E 用 `healthStore` 写入路径经真实 Checker 难自动化（需要真实页面/适配器）——参照 `PromotionAccountHealth` 的既有 harness 测试 + 用一个本地 fixture 适配器页面（127.0.0.1:8877）走 `PromotionAccountHealthChecker.check` 可行性 Day-0 评估；若不可行，桥加 `POST /promotion/accounts/health/record` 仅 DEBUG? 不——改为 E2E 通过 `POST /promotion/accounts/health/check` 真实调 Checker（本地 fixture 页面 + 测试适配器 + 账号容器，应可在封闭实例全自动）。**默认增加** `POST /promotion/accounts/health/check {accountID, host}`：执行一次只读检查并落盘，返回 record（不发布，打开后台标签后关闭）；`POST .../check-all` 可选不做（UI 批量顺序调 check 或本地编排）。Day-0 确认本地 fixture 走通。
  - 进 `ep`/BRIDGE/check-routes。
- **持久化**：新增 `<dataDir>/storage/promotion.accountHealth.json`（独立本地文件，不进同步域、不进运营业务包、不进备份域）；`PromotionStore.removeAccount` 清理对应记录。

### 8.4 状态机、真值表与错误码

```
Check(accountID, host) → PromotionAccountHealthChecker.check → Assessment
   → healthStore.record (merge by accountID+host, cap 200, .bak+readback+atomic)
Check All → for each (channel, accountID) sequential → check → record → progress++ → 结束/取消
View → latest(accountID, host) → 显示 state/detail/checkedAt（>24h 标 Stale）
```

| 场景 | 结果 |
|---|---|
| 单账号 Check 成功 | 写入 record（state/detail/checkedAt/contextReceipt.bindingHashPrefix）；更新 UI |
| 单账号 Check 失败（contextInvalid/noSignal/…) | 同样写入（state + code），供 UI 显示原因 |
| 同账号同 host 再次检查 | 覆盖为最新（较新 checkedAt） |
| 同 host 两个账号 | 两条记录并存（key=accountID+host）；选择账号切换显示 |
| 账号被暂停/停用 | 记录保留；检查按现有 Checker 返回 contextInvalid/…；`removeAccount` 才清 |
| 账号删除 | `removeAccount(id)` 删该账号记录 |
| 记录 >200 | 裁最旧 |
| 记录 >24h | 仍显示，`stale=true` 徽标 |
| 文件损坏 | 回退 `.bak`；无 `.bak` → 空 + `loadWarning`；保留 corrupt 副本 |
| Clear all/account | confirm 必需；删除后零写其它域 |
| Check All 中取消 | 当前检查完成（或取消任务）后停止，不再开下一个；已完成记录保留 |
| Check All 无已选账号渠道 | 跳过该渠道并计 skipped；UI 提示先选账号 |
| 启动时账号已删 | `prune(liveAccountIDs)` 清理孤儿记录 |

错误码：`confirm-required`、`invalid-input`（缺/非法 accountID/host）、`no-such-account`（可选）、`check-in-progress`（同账号并发检查可选拒绝——默认允许覆盖，不引入复杂锁）；文件错误在 Store 内 `loadWarning = "corrupt-history"`。

### 8.5 UI 线框（文字）

```
DPP Ops section
┌──────────────────────────────────────────────────────────────┐
│ DPP Ops (6)                                   [Check All] [⟳] │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ X · myhandle  x.com            [myhandle ▾] [Check] [Author…]│
│ │ ✓ Ready · Account view returned 3 item(s) · 2 min ago     │ │
│ ├──────────────────────────────────────────────────────────┤ │
│ │ 掘金 · main         juejin.cn    [main ▾] [Check] [Author…]│ │
│ │ ⚠ Login required · … · 3 h ago  [Stale]                   │ │
│ │   [Open Login Page…] [Re-check After Login]               │ │
│ └──────────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────────┘
Check All 运行中： [Check All] → [⏳ 2/5 · Cancel]
```

### 8.6 性能与安全预算

- 记录 ≤200 条、每条 ≤1 KB → 文件 ≤200 KB；加载/合并 O(n log n) < 10 ms；每次检查写文件走 `.bak` + 临时写 + 读回（< 10 ms）。
- 检查仍由既有 `PromotionAccountHealthChecker` 在后台标签只读执行（打开→等→读→关）；批量并发 1，不占前台（`openScopedTab` 默认 `makeActive:false`）；不读 Keychain、不发布。
- 安全/隐私：只存 `state/detail(截断)/code/contextMode/bindingHashPrefix/checkedAt`；**不存** Cookie/HTML/URL(query)/响应体/token/containerID；`bindingHashPrefix` 是已有可对外摘要；文件 `0600` 目录 `0700`（沿用 Storage 代码风格）；不参与审批/发布授权；不进同步/业务包/备份。

### 8.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `PromotionAccountHealthStoreCore.swift`：Record/File/normalize/recordKey/merge/prune/clear/latest/isStale/encode/decode；`tests/run.sh` SOURCES + `testV0952Core` 分节 | harness：白名单字段（不含禁区键）；同 key 取新、同 host 多账号并存、200 上限裁旧、删账号清理、clear all/单账号、stale 边界、损坏/未知字段回退、encode/decode 同一编解码器 |
| Store/服务 | `PromotionAccountHealthStore`（.bak/临时写/读回/损坏回退）；`record/latest/clear/removeAccount`；`PromotionStore.removeAccount` 调用；批量协调器顺序/进度/取消 | 单测/桥 E2E：record→GET 输出；重启实例后记录仍在；损坏文件回退 `.bak`；`POST .../clear` confirm 门禁；删账号后记录清理；批量顺序与取消 |
| UI/桥 | `PromotionView.dppOpsRow` 接 Store（按 accountID+host 显示/相对时间/Stale/Check All 进度与 Cancel）；桥 `GET /promotion/accounts/health`、`POST .../health/clear`、`POST .../health/check`；三语/AX | 新增 `tests/promotion-account-health-e2e.py` 并登记 `promotion-account-health`：≥14 checks（本地 fixture 适配器+账号容器 Check 落盘、GET 白名单/无哨兵、多账号同 host 并存、重启持久、stale、clear confirm、删账号清理、未知账号/非法输入、批量/取消编排经桥或 UI CRUD 快照）；本地化/格式/Sheet 检查通过 |
| 回归 | 运营账号/健康/身份 | `promotion-accounts`、`promotion-account-context`、`promotion-sessions`、`promotion-identity` 相关 area 通过；`PromotionAccountHealth` 既有 harness 测试通过 |

**依赖与批次**：Core（批 1）→ Store/桥（批 2）→ UI/批量/E2E（批 3）；依赖既有 Checker/上下文，不改发布/审批。

### 8.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 持久化泄露账号隐私 | 严格白名单 Record + 截断 detail；E2E 哨兵扫描（Cookie/HTML/token 不出现在文件与桥响应）；不进同步/备份/业务包；文件 0600 |
| 同 host 多账号覆盖 | 键改 `accountID+host`；选择账号切换显示；E2E 双账号断言 |
| Check All 占前台/卡界面 | 顺序后台标签（`makeActive:false`）、进度显示、可取消；不弹系统授权；检查仍走既有 Checker |
| 损坏文件阻塞加载 | 回退 `.bak`/空 + `loadWarning`，保留 corrupt 副本；不崩溃 |
| 删账号残留记录 | `PromotionStore.removeAccount` 调 `removeAccount`；启动 prune；E2E 覆盖 |
| 本地 fixture 适配器检查不可自动化 | Day-0 用 127.0.0.1:8877 fixture 页 + 测试适配器 + 账号容器跑通 `POST .../health/check`；若 Checker 依赖前台则改由 UI 单元/E2E 走 harness+桥 record 路径并记录跳过原因（不假装已验证） |

---

## 9. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

### ⑪ DPP：本版无协议/签名/优先级变更（F-23 为盘点项）

- 本版不改 `DPP-PROTOCOL.md` 字段、适配器签名/信任/更新偏好/pin/planHash/一次性票据/审批语义，不新增同步域。
- F-23 只读扩展 Studio 草稿库（列表/打开/对比/删除/清理损坏），复用 `DPPStudioDraftCore.draftAdapter`/`DPPAdapterHistoryDiffCore`；草稿保存/启用/安装路径不变。
- 共享触点：`DPPStudioSheet`（入口按钮/Drafts 区）与 `DPPStudioDraftService`；回归 `dpp-studio-draft`、`dpp-studio-preview`、`dpp-studio-repair`、`dpp-studio-execution`、`dpp-adapter-history*`、`dpp-adapter-signing`。

### ⑫ Website：本版无改版

- 不发版不改站点；发版日仅执行既有站点清单：版本号、下载链接、SHASUMS、What's New 截图/文案、sitemap/llms/FAQ 同步（由 release 既有脚本/清单完成）。不新增页面/重构 SEO。

### ⑬ desire-tools：本版无 Rust 改动

- 不新增 Rust 提取器/工具/下载器/代理能力，不改 `crates/` 与 sidecar；`scripts/check-rust.sh`（fmt/clippy/test）仍按发版流程既有规则执行（无改动不新增专项）；不在本版规划 sidecar-e2e 新面。

---

## 10. 跨条目契约、批次与依赖

### 10.1 跨条目共享契约

- **工具/桥边界**：不新增 Agent 工具名（`tests/check-capture-actions.py` 工具名夹具不变）；新增桥端点：B-25 4 个（`/reading-list/export|import/preview|import/apply|import/undo`）+ browser-import 字段；F-23 2 个（`/dpp/studio/drafts/compare|cleanup`）；W-24 1 个（`/agent/tasks/update`）；I-23 4 个（`/image/batch-edit/override|override/clear|base-operation|resume`）；O-25 `sheet-op` 扩展 + 可选 `/documents/spreadsheet/sheet-op` preview 形状；P-24 3 个（`GET /promotion/accounts/health`、`POST .../health/clear|check`）；A-23 扩展 `GET /skills` 字段 + `POST /skills/enabled`；V-24 扩展 `/video/edit draft op=list|open`。全部进 `ep(...)`、`docs/BRIDGE.md`、`tests/check-routes.py` 与 `tests/targeted.json`（登记新 area）。
- **持久化兼容**：所有可选字段/新文件缺键安全：A-23 `desire.skills.disabled`（容错回退空）；I-23 manifest v2 兼容 v1 + `Item.override` Optional `decodeIfPresent`；O-25 `delete(rewriteReferences:)` 默认 false；P-24 新独立文件 `promotion.accountHealth.json`（`.bak` + 读回 + 损坏回退）；V-24 新键 `untitled-<sessionID>` + 旧 `untitled` 迁移 + 可选索引；B-25 新 pack schema；F-23 无新文件；W-24 无新字段。JSON 写前 `.bak`/临时写/读回/原子替换；绝不覆盖源文件。
- **错误前缀与错误码**：模型可见 Agent 工具失败统一 `Error: ` 前缀（A-23 `Error: Skill '<name>' is disabled — enable it in Skills`）；桥错误统一 `{ok:false, code, error:"Error: <code>", message?}`；各条错误码在本稿登记并与测试断言一致；新错误码进 `docs/BRIDGE.md`。
- **UI/本地化/规范**：新 Sheet 全部 `DesireSheetScaffold`（`check-sheet-scaffold.py` 基线不退化）；三语 Localizable（英文键 + zh-Hans + zh-Hant，避免省略号/大小写撞键，格式占位顺序与英文一致）；强调色只用 `.tint`/`appAccent`；偏好只经 `AppPrefs.defaults`；AX 标识按各条命名并在 E2E 使用；不修改聊天正文布局/侧栏滑动/原生 toolbar 排版既有模式（A-23 卡片徽标沿用胶囊样式；W-24 Edit 入口用既有 HoverMenu/菜单；F-23/V-24/I-23/B-25 Sheet 用既有 scaffold）。
- **可发现性**：新入口在对应特征内（ReadingList 工具条、Skills 页卡片/菜单与过滤、DPP Studio 顶部 actions、Task 卡片 options 菜单、ImagePro Canvas 菜单/Job 详情、Spreadsheet 工作表菜单/删除确认、Promotion DPP Ops 头部）；桥/Sheet 文档同步；`WhatsNewCatalog` 只在发版前按 ≥3 条三语补充，不提前写 release；`docs/AGENT-HISTORY.md` 按版本追加。

### 10.2 批次与顺序

| 批次 | 内容 | 独立提交/验证 |
|---|---|---|
| 批 1（纯逻辑/夹具，不碰运行路径） | B-25 `ReadingListPortableCore` + Safari parseReadingList 夹具；A-23 `SkillGateCore`；F-23 `DPPStudioDraftCore.draftToDraftDiff`；W-24 `TaskEditCore`（字段校验/引用重写/图校验/trigger 合并）；V-24 `VideoDraftIndexCore`/`VideoEditorDraft` 扩展；I-23 manifest v2 override/`resumeIndices`；O-25 `rewriteDelete/previewDelete` + `.xlsx` 夹具生成 helper；P-24 `PromotionAccountHealthStoreCore` | 每项独立提交；`tests/run.sh` SOURCES 增量 + `tests/main.swift` `testV0952Core` 分节；只跑相应纯逻辑断言；不称完成（无 UI/接线） |
| 批 2（接线/Store/Service/桥，按风险先 A-23/O-25/W-24/P-24） | A-23 `SkillStore` disabled/enabledSkills + 全部消费点接线 + 桥；O-25 Service/Viewer/桥改写；W-24 `AgentScheduler.update` + 桥；P-24 `PromotionAccountHealthStore` + Checker 接线 + 桥；B-25 Service + Safari 导入接线 + 桥；F-23 Service/桥；V-24 Store 键隔离/迁移 + 桥；I-23 Store `resume`/override + 桥 | 每项独立提交 + 对应定向 E2E 接线断言；A-23 后跑 `agent-tool-toggle`/`skill-*` 回归；O-25 后跑 `xlsx-*` 回归；W-24 后跑 `task-*` 回归；其余按项回归；不并发构建 |
| 批 3（UI/E2E/文档/收口） | B-25 ReadingListPanel/ImportSheet/Clear 确认；A-23 AgentSkillsView 开关/徽标/过滤；F-23 DraftLibrarySheet/DiffSheet/Studio 入口；W-24 编辑器 editing 模式/任务卡 Edit；V-24 DraftLibrarySheet/Project 入口；I-23 BatchEditSheet/Summary 按钮/OverridesSheet；O-25 Viewer 删除确认/引用统计；P-24 PromotionView Check All/持久显示/Stale；各 docs/三语/AX/离屏快照；全量 harness（全 SOURCES） | 各项目标 E2E 数字记入 §14；全量 harness 期望 ≥10757+新增全过；Debug 构建 0 error（尽量 0 warning）；静态检查 routes/conventions/sheet-scaffold/localization/format/targeted/check-capture-actions 通过 |
| 发版（用户明确说「发」后） | 合 main/release 分支闸门等按 `VERSION-PLANNING`/AGENTS；本规划不调度 | 不在此阶段执行 |

- 批 1/2 不要并发构建；长 harness/Release 构建后台等待通知，构建期间不改仓库/不并发测试（遵守机器 memory）。每项一个提交；本规划提交只含计划+索引文档。
- 可裁剪时优先保留 A-23/W-24 的完整用户闭环；其余按 §0.2 顺序与主题地图/实施记录显式记录短缺。

---

## 11. 统一验证矩阵、五维证据与 Day-0 Go/No-Go

### 11.1 五维证据（每项必须随交）

| 维度 | 要求 |
|---|---|
| 1 声明/配置 | 新契约/端点/参数/限制/错误码写进代码注释 + `docs/BRIDGE.md`/OFFICE 等；不宣称未实现能力（O-25 只宣称 `#REF!` 改写范围与 fail-closed；P-24 不宣称健康=可发布授权；V-24 不宣称自动恢复他人未命名草稿） |
| 2 执行接线 | Store/UI/桥/Service 真正调用新 Core/Service；静态检查 routes、`tests/run.sh` SOURCES、`tests/targeted.json` 登记；无死代码；不改既有工具名夹具 |
| 3 可见结果 | 模型工具结果/桥 JSON/UI 结果与文案符合设计；三语/AX/离屏快照按项验证（B-25 ImportSheet/Clear 确认；A-23 技能页徽标/开关；F-23 Draft Library/Diff；W-24 Edit Sheet；V-24 Draft Library；I-23 Overrides/Continue；O-25 删除确认；P-24 Check All/健康行） |
| 4 持久/重开 | 会落盘项（B-25 pack、A-23 偏好、P-24 健康文件、I-23 manifest v2、V-24 草稿/索引、P-24 文件、O-25 xlsx 产物、W-24 任务文件/配置历史）重启/重开/独立读取验证；旧文件缺键/旧 schema 解码兼容（A-23 坏偏好、I-23 v1 manifest、V-24 旧 untitled、O-25 旧调用默认 false、P-24 坏文件回退） |
| 5 异常恢复 | 失败/超限/损坏/stale/取消/回滚/零写逐项断言（B-25 checksum/stale/confirm/undo；A-23 未知技能/坏偏好/消费点拒绝；F-23 草稿缺失/损坏/清理；W-24 图无效/重名/builtin/密钥保留；V-24 损坏草稿/迁移失败不丢；I-23 job-active/invalid-override/resume 不重跑；O-25 formula-unsupported/保护/最后表零写；P-24 文件损坏/删账号清理） |

### 11.2 每项验收矩阵摘要

| 条目 | Harness Core | 定向 E2E（新增 area） | 主要回归 |
|---|---|---|---|
| B-25 | 字段白名单/URL/HTML/checksum/Plan 分类/apply 计划/undo 快照/上限 | `reading-list-migration`（≥14） | `reading-list-cache`、`backup`、`testBrowserImportParsers`、`testReadingListFilter` |
| A-23 | disabled 归一/prune/partition/fingerprint | `skill-toggle`（≥12） | `skill-contract`、`skill-history`、`skill-tree-history`、`skill-effect-report`、`skill-import-preflight`、`sync-skills`、`agent-tool-toggle` |
| F-23 | draft-to-draft diff/不可解析/baseChanged/risk | `dpp-studio-draft-library`（≥12；复用 draft E2E 风格） | `dpp-studio-draft`、`dpp-studio-preview`、`dpp-studio-repair`、`dpp-studio-execution`、`dpp-adapter-history*` |
| W-24 | TaskEdit 字段/引用重写/图校验/trigger 合并 | `task-edit`（≥12） | `task-config-history`、`task-dag`、`task-triggers`、`task-conditions`、`task-spend`、`task-forecast`、`task-run-history` |
| V-24 | 键 hash/迁移/索引/list/corrupt | `video-draft-isolation`（≥12） | `video-pro-page`、`video-project-save-history`、`video-project-pack`、`video-timeline-range`、`video-clip-replace` |
| I-23 | manifest v2/v1/override 校验/effective/resumeIndices | `image-batch-overrides`（≥14） | `image-batch-retry`、`image-watermark-overrides`、`image-batch-exif*` |
| O-25 | rewriteDelete 真值/载体/unsupported/delete 开关/preview | `xlsx-sheet-delete-rewrite`（≥14） | `xlsx-structure`、`xlsx-sheet-visibility`、`xlsx-sheet-formula-rename`、`xlsx-sheet-protection`、`xlsx-formula-status`、`spreadsheet-writeback`、`xlsx-conditional` |
| P-24 | Record 白名单/merge/prune/clear/stale/codec | `promotion-account-health`（≥14） | `promotion-accounts`、`promotion-account-context`、`promotion-sessions`、`promotion-identity` |

> 注：以上回归 area 名称来自 `tests/targeted.json`；实施时如 area 名变化以当时的 `--list` 为准并在 §14 记录。新 E2E 文件统一放 `tests/`（可集中 `tests/v0952-e2e.py` 或分文件；`tests/targeted.json` 每项登记一个 area，按既有 `run-targeted.sh` 约定）。

### 11.3 静态/全量门与 Day-0 Go/No-Go

- 每项开始前做 **Day-0 快照**（不改代码，先核实本稿 `file:line` 与符号/真实行为；行号漂移以符号/功能为准并更新规划证据）：
  - **A-23（最高优先）**：全仓重新 grep `SkillStore.shared.skills` 与 `SkillStore\.shared`；确认每个消费点（提示词 `<skills>`/子代理/静态缓存指纹/`useSkill`/`listSkills`/`triggerMatch`/直通/`/skills` slash/`scopedToolSpec`/纠正补丁/`AgentDoctor`/备份/`listSkills` 桥/契约/效果/历史）是否已全部改用 `enabledSkills`；确认 `SkillStore.shared` 无其它隐藏读写（如 `@ObservedObject` 视图遍历 `.skills` 展示——UI 全量显示是预期）；确认 `AppPrefs.defaults` 序列化 `[String]` 往返。写一个假端点脚本（`tests/agent-eval` 风格或 Debug 桥抓请求体）抓系统提示词断言停用技能名不出现。**No-Go**：若某消费点绕过 `SkillStore`（自行读 skills 目录），先收口到 `SkillStore` 或显式列入未覆盖并在文档/UI 标注，不得宣称全消费面拦截。
  - **O-25**：手工构造最小 `.xlsx`（Summary 公式 `RawData!A1`、`SUM(RawData!A1:B2)`、`'Raw Data'!A1`、`definedName`、table、CF、chart 引用），用 Excel/Numbers/LibreOffice 核验删除 RawData 后公式真实写法（`#REF!` 形态）；核实 `XLSXFormulaRewriteCore` 现有遍历器可复用点（`rewriteRename` 内 `rewriteFormulaElements` 等）；核实 `XLSXSheetStructureService.perform` 备份/回滚包裹位置。**No-Go**：若 3D/区域 `#REF!` 语义无法确认，则这些形态 fail-closed `formula-unsupported` 并缩小宣称；若存在绕过 `XLSXFormulaRewriteCore` 的写入口让引用漏改，则先收口或不宣称完整改写。
  - **W-24**：确认 `AgentScheduler.update` 与 `TaskConfigHistoryStore.capture`（`configCaptureSuppressed`）的交互、`setChain/setDependencies` 的 DAG 校验函数可复用、`WebhookTriggerServer` 对 token/secret 的依赖（改 trigger 是否需 reload）、`AgentTaskEditorSheet` 所有 `@State` 与 `save()` 路径、`AgentTaskCard` sheet 呈现位置；核实 `AgentTasksView` 是否已有 `@State editingTask` 冲突。**No-Go**：若改名重写引用无法原子完成（涉及多处 save/通知），则禁止改名改配置并显式提示（或首次保存后禁改），其余字段完整编辑。
  - **P-24**：确认 `StorageRoot.directory/storage` 路径（`PromotionIdentityHistoryStore` 用 `DiskStore.key` 实际落盘目录）与 `.bak` 回退是否可复用；确认本地 fixture 适配器 + 账号容器可全自动跑 `PromotionAccountHealthChecker.check`（`openScopedTab` 后台、无前台）；确认 `PromotionStore.removeAccount` 钩子；确认 `PromotionChannel.presets` host 来源。**No-Go**：若 Checker 检查强依赖前台/真实站点，则 E2E 用 harness + Store/桥 record 路径（标跳过原因），UI 检查留手测或不宣称自动覆盖。
  - **B-25/V-24/I-23/F-23**：分别确认 `ReadingListStore.save` 单次原子替换可加；Safari parser 改动对 `BookmarkImportService` 影响；`VideoEditorStore` init/`noteProjectFile` 所有调用点与旧 `untitled` 测试夹具；`ImageBatchEditStore.execute` 的 `manifest.operation` 使用点与 `resolvedParams`；`DPPAdapterHistoryDiffSheet` 是否可直接复用渲染草稿对比。**No-Go**：若某依赖不可复用/会破坏既有行为，缩范围或延后该项并记录，不硬改。
- 实现完成每项后按 `VERSION-PLANNING` 第 4 节把定向数字记入本稿 §14；全量 harness 只在最终收口跑一次全 SOURCES（构建耗时长，后台等通知）；Debug 构建验收（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`、`CODE_SIGNING_ALLOWED=NO` 作为 xcodebuild build-setting 参数，遵守机器 memory 不并发）；不重跑已绿检查（除非改动触达）。
- 发版只由用户明确说「发」触发；届时按 AGENTS + VERSION-PLANNING：合 main、`scripts/release-gates.sh 0.9.52`（Release 增量+冒烟）、`release.sh 0.9.52`。本版改动触及 Agent 技能消费点（A-23）、调度更新（W-24）、XLSX 写回（O-25），发版按 §4.2 评估是否跑一次 190 全量与 agent-eval（由发版执行时核定并在发版记录写明）；单人评估/eval/性能按当次改动面选择，不额外要求前台授权。

---

## 12. 风险登记、候补池与完成定义（DoD）

### 12.1 全局风险登记

| 风险 | 影响项 | 缓解/回退 |
|---|---|---|
| 停用技能仍经未覆盖消费点被模型看到/加载 | A-23 | Day-0 全仓清点 `SkillStore` 引用；`loadSkillText` 单点拦截 + `enabledSkills` 视图；假端点抓提示词断言；No-Go 时收口或显式记录 |
| `#REF!` 改写与 Excel 不一致或漏载体 | O-25 | Day-0 真实样本核对；共用 O-23 扫描器；不支持载体 `formula-unsupported` 零写；默认 `rewriteReferences:false` 兼容旧行为；备份历史回滚 |
| 任务编辑破坏 DAG/密钥/运行态 | W-24 | 白名单原地写 + 改名同步重写引用 + `TaskDAGCore` 校验；同 kind 保留 webhook 密钥；一次 `save()` 一次配置捕获；E2E 覆盖 |
| 草稿覆盖/迁移丢数据 | V-24 | 每会话键 + 旧键迁移先写后删 + 失败保留旧文件；清单 Open 不绑定原工程路径；`.dtl` 损坏标 corrupt 不崩；E2E 两会话隔离 |
| 批量修图 v1 manifest 被误拒/覆盖产物 | I-23 | 兼容解码 + `.bak`/原子写；invalid override 直接 failed 零输出；resume 只取 cancelled/pending；E2E done 产物 hash/mtime 不变 |
| 账号健康记录泄露隐私/覆盖/污染同步 | P-24 | 白名单字段 + 截断 + 0600；按 accountID+host；本地独立文件不进同步/备份/业务包；损坏回退；E2E 哨兵扫描 |
| 阅读列表导出丢字段/覆盖本地状态 | B-25 | 字段白名单测试；replace 只更新 title/tags/summary 保 id/已读/进度/缓存；默认 skip + 确认 + undo；Safari parser 回归 |
| 草稿对比泄露协议正文 | F-23 | compare 只回结构化 diff/摘要；UI 不展示完整原文；E2E 哨兵断言 |
| 本地化/格式/键冲突/Sheet 规范 | 全部新 UI | 批量前 `rg` 检查新键（省略号/大小写撞键）；en/zh-Hans/zh-Hant；`check-localized-formats`；`DesireSheetScaffold` 基线不退化；只用 `.tint`/`AppPrefs.defaults` |
| 构建机时/并发/长时测试 | 流程 | 批 1 纯逻辑分段；批 2/3 定向；不并发 xcodebuild/harness；长构建后台等通知；不在构建期间改仓库；新桥端点放独立扩展文件避免 `AutomationServer.swift` 整文件重编（机器 memory） |
| 未发版修复混入/回归 | 基线 | §0.5 记录 `2d74ab7d`/`9a26345b`；本版不改 URLBar/WebApp 全屏/Agent 窗口 titlebar 逻辑；发版 scope 包含这两个修复并统一验证不再重跑已绿项 |

### 12.2 候补池（未进入本版，后续逐步完善）

- B-25 后续：阅读列表与书签互转、离线 `.webarchive` 打包迁移、阅读进度/摘要批量重算、导入进度条（大包流式）。
- A-23 后续：技能版本标签/批量导出包、记忆 JSON 备份导入修复（`exportJSON`/`importFacts` 形态统一进 A-16 预览流）、按任务模型路由/降级链、成本会话级上限、记忆分类统计筛选、技能停用偏好进备份/同步（需评估）。
- F-23 后续：DPP 适配器签名导出包（应用内 Ed25519 签名）、批量更新检查 UI、草稿历史版本并排、草稿导入/导出（跨设备、脱敏）。
- W-24 后续：任务分组/标签/搜索、任务模板库、Webhook 条件 UI、`/agent/tasks/export|import` 补齐 timeZone/trigger/contextPackIDs/retryLimit、任务复制、运行历史对比。
- V-24 后续：VideoPro 工程多标签切换器、工程内标题/路径修复、导出队列持久化、草稿自动清理策略（按年龄/数量）。
- I-23 后续：批量修图 Job 详情逐项列表化、多格式批量导出队列、修图前后对比视图、批量修图 preset 目录包（并入统一预设包 v2 的 export 段）。
- O-25 后续：图表/透视「删除公式重写」（需 OOXML 关系级改写）、工作表复制保留关系/图表、单元格锁定编辑、`rewriteRename` 与 `rewriteDelete` 的统一遍历器抽取。
- P-24 后续：健康检查定时提醒、竞品/提及来源健康、运营洞察（`PromotionInsights`）页面展示、指标导入旧→新 diff 与撤销。
- 既有候补：书签导入导出统一格式/报告历史；DPP 更新渠道/批量更新（需评估同步域）；审批策略模板/MCP 写操作预览；任务条件触发 UI；ImagePro 任务链模板；P/运营平台 L2–L4（需真实授权与测试账号）。
- 所有候补只保留在规划/backlog，不是本版承诺；进入后续版本前重新 grep/读码取证。

### 12.3 规划/实施 DoD

- 规划阶段（本提交）：只改 `docs/ROADMAP-0.9.52-PLAN.md`、`docs/ROADMAP.md`、`docs/README.md`、`docs/ROADMAP-BACKLOG.md`；无代码/测试/本地化/构建改动；`git status` 只含这几份文档；不推送/不合 main/不发版。
- 实施阶段每项 DoD：Core harness 全过并登记 `tests/run.sh` SOURCES；定向 E2E 新增并登记 `tests/targeted.json`；静态门（`check-routes`、`check-conventions`、`check-sheet-scaffold`、localization/format、`check-targeted`、`check-capture-actions` 工具名不变）通过；五维证据与偏差写入本稿 §14；独立提交（一功能一提交，别混）；Debug 构建成功；不新增未声明依赖/同步域/工具名；失败/回退路径有测试证明零写。
- 版本收口 DoD：八项全部验证或按裁剪规则显式记录短缺；全量 harness 数字、定向 E2E 数字、Debug 构建、回归记录进 §14；`main` 上未发版修复回归通过；然后等待用户「发」走发布流程。

---

## 13. 规划检查记录（2026-12-24）

- 基线：工作区 `main` = `9a26345b`，clean；v0.9.51 已发版（tag `v0.9.51` → `2222a668` / 构建 692 / 闸门回执 `ba202eb5`）；`origin/main` = `9a26345b`（同步）。未改任何产品代码/测试/CI/本地化；只读 grep/读码核对并给 `file:line`。
- 候选 ID 核对（避免与历史重复）：`B-25`、`A-23`、`F-23`、`W-24`、`V-24`、`I-23`、`O-25`、`P-24` 全仓 `docs/*.md` 未使用（仅 `RUST-TOOLS-DESIGN.md` 出现 `P-256`（密码学曲线名），与 `P-25` 无关）；八主题各 1 项；⑪ 由 F-23 盘点承担，⑫⑬ 无功能变更。
- 既有机制复核（避免重复立项）：
  - 阅读列表：`ReadingListItem.swift:4-30`、`ReadingListStore.swift:28-303`、`ReadingListFilter.swift:23-45`、`ReadingListTags.swift`、`ReadingListPanel.swift:64-113`、`BrowserImportService.swift:123-238`、`SafariBookmarksParser.swift:19-23`、`BackupService.swift:298-310` → 无 export/import/迁移、无 Clear All 确认、Safari ReadingList 归书签。
  - 技能：`SkillStore.swift:25-60,73,396-432,547-550`、`AgentPromptBuilder.swift:121-130`、`BrowserToolProvider.swift:41-95`、`BrowserToolProvider+DOMTools.swift:2192-2246`、`AgentSessionStore.swift:219,1578-1582,2504-2520,3254,3372,5133,5531`、`AgentSkillsView.swift:306-400,550-710` → 无 enabled/disabled、消费点全量。
  - DPP Studio 草稿：`DPPStudioDraftCore.swift:8-140,394-522`、`DPPStudioDraftStore.swift:150-271`、`DPPStudioDraftService.swift:175-430`、`DPPStudioSheet.swift:754-830,1335-1342,1404-1478`、`DPPStudioDraftReviewSheet.swift`、`AutomationServer+DPPStudioDrafts.swift` → 20 条草稿只恢复当前 key 一条；无列表/对比/清理。
  - 定时任务编辑：`AgentScheduler.swift:24-152,301-353,365-400,502-557,653-666,798-810,1003-1050,1886`、`AgentTasksView.swift:55,604-1075,1083-1145`、`TaskConfigHistoryCore.swift:36-58`、`TaskConfigHistoryStore.swift:58-110`、`AutomationServer.swift:1260-1289,8696` → 无 update/编辑 UI/桥。
  - VideoPro 草稿：`VideoEditorStore.swift:50-75,353-355,585-620,2294-2374`、`VideoEditorDraft.swift:8-48`、`MultiTrackEditorView.swift:67-86,398-403,1693-1699`、`VideoProCommands.swift:48-53,509-526,576-577` → `"untitled"` 共用键、UI 不同步 projectFileURL、无草稿清单；对照 `ImageEditorSession.swift:150-154`、`ImageEditorDraft.swift:654-663`。
  - 批量修图：`ImageBatchEditManifestCore.swift:7-120,164-265`、`ImageBatchEditStore.swift:54-92,101-285,285-430`、`ImageBatchEditCore.swift:18-86`、`JobDetailView.swift:93-100,348-364`、`ImageBatchEditManifestView.swift`、`ArtifactsPanel.swift:243-250`、`AutomationServer.swift:594-595`；对照 `ImageBatchWatermarkManifestCore.swift:22-23,165-275 + ImageBatchWatermarkStore.swift:362-429` → 无 override、无 resume、无 sheet。
  - XLSX 删除引用：`XLSXSheetStructureCore.swift:251-258,315-348,513-544`、`XLSXSheetStructureService.swift:7-21,295-400`、`XLSXFormulaRewriteCore.swift:7-56,165-460`、`SpreadsheetViewerView.swift:1031-1080`、`AutomationServer+V0948.swift:257-324`、`tests/v0948-deep-e2e.py:772-777`、`tests/main.swift:46234,46630` → 删除被引用表直接 `formula-reference` 拒绝；rewrite 只支持 rename。
  - 账号健康：`PromotionAccountHealth.swift:5-88`、`PromotionAccountHealthChecker.swift:8-68`、`PromotionView.swift:47-49,687-876`、`PromotionStore.swift:366-372`、`PromotionIdentityHistoryStore.swift:1-75`、`AccountExecutionContextCore.swift:46-70` → 健康结果仅 `@State` 内存按 host；无持久化/批量/桥。
- 与上一版/历史未冲突：v0.9.51 已发版并在 main；未复用其已交付功能作为本版成果；未改历史规划稿；未写入 `[Unreleased]` CHANGELOG（规划阶段按规则不写）；未改 `tests/targeted.json`/`Localizable.xcstrings`（实施时再写）；未改 `main` 上 `2d74ab7d`/`9a26345b`。
- 下一步：等待用户确认或说「开始」后按批 1→2→3 实施（新建 `feat/v0.9.52` 分支）；本规划 commit 不推送。

---

## 14. 实施记录（2026-12-24，feat/v0.9.52）

- **分支**：`feat/v0.9.52`（自规划提交 `87a6d870` 切出；基线 `main` = `9a26345b` 含 `2d74ab7d`/`9a26345b` 两个未发版修复）。未推送/未合 main/未发版。
- **八项落地摘要**：
  - **B-25 阅读列表迁移/导入导出与安全清空**：新增 `ReadingListPortableCore`（schema `desire-readinglist/1`、字段白名单、URL 规范化/校验、checksum、HTML 编解码、Plan 分类/apply 计划/undo 快照）、`ReadingListPortableService`（export/preview/apply/undo，原子写 `.bak`+读回、字节哈希校验、冲突 skip/replace 保留 id/isRead/progress/cachedFile/savedDate、一次内存 undo）、`ReadingListStore.replaceAllForPortableApply`；`ReadingListPanel` 导出菜单（全部/当前筛选/仅未读 × JSON/HTML）、导入 Sheet `ReadingListImportSheet`（预览计数/冲突逐行 Skip-Replace/二次确认/撤销）、清空确认；`SafariBookmarksParser.parseReadingList` 且 `parse` 跳过 `com.apple.ReadingList`、`BrowserImport*` 接入阅读列表导入；桥 `/reading-list/export|import/preview|import/apply|import/undo` + `import/preview|run` 字段扩展。
  - **A-23 技能开关与停用门禁（P0）**：`SkillGateCore`（归一/prune/partition/fingerprint）+ `SkillStore.disabledNames/enabledSkills/isEnabled/setEnabled`（`desire.skills.disabled`，reload prune，不删文件/不进同步）；消费点全部改走 `enabledSkills`/`isEnabled`（提示词 `<skills>`、子代理、静态指纹、`useSkill`/`listSkills`、重复直通、`triggerMatch`、`scopedToolSpec`、纠正补丁、`/skills` slash）；`useSkill` 对停用返回禁用错误；`AgentSkillsView` 卡片启停/禁用徽标/启用-停用筛选/计数；桥 `GET /skills` 增 `enabled/disabledCount`、`POST /skills/enabled`、DEBUG `GET /diag/skills-section`（`AgentPromptBuilder.skillsSection` 与 compose 同源）。
  - **F-23 DPP Studio 草稿库管理与草稿对比**：`DPPStudioDraftCore.draftToDraftDiff`（复用适配器历史 diff；任一侧协议不可解析 → `protocolUnreadable`+issues；`notes` 自由文本只标 changed 不回显原文）；`DPPStudioDraftService.compare/cleanupCorrupt`（仅删无效草稿文件）；`DPPStudioDraftLibrarySheet` + `DPPStudioDraftDiffSheet` + `DPPStudioSheet`「Drafts…」入口（打开装填/对比/删除确认/清理损坏）；桥 `POST /dpp/studio/drafts/compare|cleanup`。
  - **W-24 定时任务原地编辑与无损更新**：`TaskEditCore`（字段校验/改名引用重写/图校验/trigger 合并纯逻辑）+ `AgentScheduler.update(id:edit:)`（白名单原地写、保留 id/createdAt/运行态/内置标记、同 kind webhook 保留 token/签名密钥/时间戳/轮换宽限、换 kind 清旧签名按需新 token、改名重写其它任务 chainTo/dependsOn、`TaskDAGCore` 校验、一次 save 一次配置捕获、失败零写）；`AgentTaskEditorSheet(editing:)` 预填+启用/星期/链到/上下文包/重试/预算字段 + 任务卡「Edit…」；桥 `POST /agent/tasks/update`。
  - **V-24 VideoPro 未命名草稿按会话隔离与草稿恢复清单**：`VideoDraftIndexCore` + `VideoDraftLibrary`（索引 `VideoProDrafts/index.json`、扫描校验/损坏标记、list/open/delete/cleanup）；`VideoEditorDraft.migrateLegacyUntitled` 一次性迁移；`VideoEditorStore.draftSourceKey` 改 `untitled-<sessionID>`、`loadDraftFromLibrary`（内存工程/不写工程文件/`projectFileURL=nil`）、save/restore/discard/project 流程同步 `VideoDraftLibrary`；`VideoDraftLibrarySheet` + Project「Drafts…」入口；桥 `POST /video/edit action:draft` 新增 `list/open/delete/cleanup`（`actionNames`/工具描述/桥文档三处同步）。
  - **I-23 图像批量修图逐图参数覆盖与取消后恢复**：`ImageBatchEditManifestCore` v2（`Item.override: Operation?` 手写 Codable、v1 兼容解码/写 v2、`overrideValidationCode/effectiveOperation/effectiveSource/resumeIndices/setOverride/clearOverride/clearAllOverrides/setBaseOperation`、`OverrideFailure` 细分码）；`ImageBatchEditStore.execute` 按项 effective op、无效 override 项 `invalid-override` 零输出失败、`resume`（新 Job 只跑 cancelled/pending、done 产物保留）、`updateOverride/updateBaseOperation/clearAllOverrides/manifestSnapshot`、manifestView 新字段；`ImageBatchEditSheet`（ImagePro 菜单「Batch Edit a Folder…」）、`ImageBatchEditOverridesSheet`、`ImageBatchEditSummaryView` 增「Continue Remaining / Overrides…」；`JobDetailView` 接线；桥 `/image/batch-edit/override|override/clear|base-operation|resume`。
  - **O-25 XLSX 删除工作表引用安全改写为 `#REF!`**：`XLSXFormulaRewriteCore.rewriteDeleteFormula/rewriteDelete/previewDelete`（单格/区间/引号/大小写/3D 含被删表 → `#REF!`；字符串/外部/已有 `#REF!` 不动；未闭合字符串 `formula-syntax`；图表/透视等不支持载体 `formula-unsupported` fail-closed；CDATA/嵌套标记 fail-closed）；`XLSXSheetStructureCore.delete(rewriteReferences:)`（默认 false 保持 `formula-reference`）；`XLSXSheetStructureService.perform(rewriteReferences:)`/`previewDelete`（以删除后的 workbook 为底改写、`formula-unsupported|syntax|rewrite-limit` 映射、备份历史与回滚；修复删除顺序与预览相对路径解析）；`SpreadsheetViewerView` 删除确认先 `previewDelete`（不支持载体阻断；展示引用数；确认后 `rewriteReferences:true`）；桥 `sheet-op` 增 `delete-preview`/`rewriteReferences` 与 `formulaRewrite` 统计。
  - **P-24 运营账号健康检查结果持久化与批量检查**：`PromotionAccountHealthStoreCore`（白名单 Record/merge/prune/clear/latest/isStale/encode/decode）+ `PromotionAccountHealthStore`（`Promotion/account-health.json`、`.bak`+临时写+读回+原子替换+损坏回退/`corrupt-*`、0600）；`PromotionStore.removeAccount` 清理记录；`PromotionView` 接 Store（持久显示/相对时间/Stale 徽标/Check All 顺序批量/进度/Cancel）、`canonicalHost(of:)`；桥 `GET /promotion/accounts/health`、`POST .../health/clear|check`。
- **偏差/边界**：
  - B-25：导出/导入 `urlHash` 作可选校验但不强校验（无 hash 的旧包可读）；`savedDate` 归一化到秒（与 ISO-8601 编码一致）；Safari 导入只覆盖 `com.apple.ReadingList` 的 http/https 叶子。
  - A-23：`GET /skills` 仍返回全量技能（UI/历史/契约/效果报告用），仅运行时消费面走 `enabledSkills`；`/skills` slash 无启用技能时给出「All skills are disabled」提示。
  - F-23：草稿对比对 `notes` 差异只标 `(changed)` 不回显自由文本；`compare` 复用适配器历史 diff 的结构字段（同名/路径/协议/下载/风险标记）；cleanup 仅删 `dpp-studio-drafts/*.json` 中无法读取/无效的文件。
  - W-24：`AgentScheduler.update` 的 trigger 同 kind 合并逻辑在 Scheduler 内实现（`TaskEditCore.mergeTrigger` 为独立纯逻辑规则并有 harness 覆盖）；E2E 未覆盖 `onceAt`/`monthlyDay` 原地改期（harness 覆盖校验）；改名后其它任务的 `pendingSince` 清空。
  - V-24：旧全局 `untitled` 仅由首个无己键会话（init 时）迁移；新进程打开草稿清单不自动恢复旧草稿（防串工程）；`open` 默认 `projectFileURL=nil`（不误覆盖原工程）；E2E 未做跨进程重启断言（清单/索引由 Core/桥断言，重启由 harness/Store 落盘覆盖）。
  - I-23：无效 override 错误码桥返回 `code:"invalid-override"` + `reason`（与 I-22 水印一致）；`OverrideFailure.code` 对子原因归并为 `invalid-override`/`invalid-params`；`presetName` 不存在在运行时按既有 `resolvedParams` 行为（不报错）；E2E 用清单文件直接种无效 override 验证运行时失败（因桥校验拒绝写入无效覆盖）。
  - O-25：3D 区间包含被删表时整体改 `#REF!`（与 Excel 一致）；不支持载体只扫描 `xl/` 下非 worksheet/table 的 XML（图表/透视等）fail-closed；`delete-preview` 只读不写备份；保护表/最后表/最后可见表行为沿用 O-24/O-22。
  - P-24：`POST .../health/check` 对未知账号返回 `no-such-account`、未知 host 返回 `invalid-input`；真实页面检查依赖账号容器与适配器，E2E 覆盖 adapterMissing/adapterDisabled/noSignal 与持久化/白名单/清理路径；`stale` 边界由 harness Core 覆盖（E2E 只断言 `stale:false`）；批量 Check All 为 UI 协调器（顺序、每项落盘、取消后不开下一个），桥无批量端点。
- **验证数字（2026-12-24）**：
  - 全量 harness `bash tests/run.sh`：**10821/0**（含新增 `testV0952Core` 八项 Core 断言；此前一次失败 5 项已修：B-25 标题回退/凭据校验顺序、W-24 改名 fixture 有环改用无环图、V-24 corrupt 排序、O-25 旧 rename 期望带引号）。
  - 新定向 E2E `tests/v0952-e2e.py`（封闭实例，8 area）：**reading-list-migration 26/26、skill-toggle 15/15、dpp-studio-draft-library 13/13、task-edit 18/18、video-draft-isolation 13/13、image-batch-overrides 19/19、xlsx-sheet-delete-rewrite 17/17、promotion-account-health 17/17**（合计 138/138）。
  - 静态检查：localization-coverage 11467 键全齐（0 缺译/0 未入目录/0 死键）、check-localized-formats 1435 键 0 问题、check-conventions 2140 文件零违规、check-sheet-scaffold 198/198、check-routes inventory ok、check-capture-actions PASS（工具面 351 不变）、video-pro-actions PASS、check-targeted 432 面有效、check-instance-targeting PASS、check-whatsnew 结构正常。
  - Debug 构建：`xcodebuild … -configuration Debug build`（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`、`CODE_SIGNING_ALLOWED=NO`、`COMPILER_INDEX_STORE_ENABLE=NO`）**BUILD SUCCEEDED**（0 error；本轮共修 11 处编译错误：`Type 'ShapeStyle' has no member 'accentColor'` ×2、`Result<_, String>` 非法 ×4、缺 `UniformTypeIdentifiers` import ×1、`VideoDraftLibrary.refresh` 默认参数 main-actor 隔离 ×1、`AgentSkillCard` 参数顺序 ×2、`ReadingListPortableCore.Failure.message` 缺失 ×1）。
  - CHANGELOG `[Unreleased]` 八条 Added 已用 `scripts/changelog.py add` 写入并 `verify` 通过；`docs/BRIDGE.md` 已追加 v0.9.52 端点段；`tests/targeted.json` 登记 8 个新 area（432 面）；未触碰 `/Applications/Desire.app`，测试实例经 `tools/launch-hermetic.sh --fresh` 起、跑完 `/app/quit` 并清理 dataDir。
- **未做/顺延项**：本版无新增 Agent 工具名、无新同步域、无 Rust/Website 改动；B-25 离线副本打包迁移/导入进度条、A-23 停用偏好进备份同步、F-23 草稿历史版本/导入导出、V-24 草稿重命名与自动清理旧孤儿、I-23 批量多格式导出队列、O-25 3D 区间部分改写语义、P-24 滑窗定时自动检查均留在候补池。发版需用户明确说「发」后按 AGENTS 发布流程执行（含 Release 闸门与 190/agent-eval 按改动面核定）。

---

## 15. 发版记录（2026-12-24）

- 用户说「发」。`feat/v0.9.52` 快进合入 `main`（`d926f14c` → What's New/本地化 `e7059c30`）；`scripts/release-gates.sh 0.9.52` 回执提交 **`c246d118`**（`releaseBuild=passed` 增量 Release 构建通过、警告 10 条非阻塞；`smoke=passed` 48/48；`190/agentEval/perf/harness` 按闸门口径 skipped，harness 由 release.sh 复跑）。
- `scripts/release.sh 0.9.52` 创建并推送 `release/v0.9.52`，冻结提交 **`3ee9f2527a141eae84bc7a7733a39477c42de3e9`**（版本 0.9.52 / 构建 693）；脚本内 harness **10821/0**、本地化 **11475** 键、What's New **58** 条最新 0.9.52、Rust fmt/clippy/test 全过；website zh/en `softwareVersion`、`llms.txt`、`sitemap.xml` 版本同步断言通过。
- 稳定自签 `Desire Local Signing`（`~/.config/desire-signing/env.sh`，未启用已吊销 Apple 证书）双架构 Release 成功（各 10 条非阻塞警告）：arm64 **86,425,585 B** `fff30015064cba96e170e4eccd5f59eda41e4df49876ac07511523dc2bb10222`；x86_64 **90,923,922 B** `b6faeaeb8f0e3dd90cbb0e7ffbcf26a0181e9cd85fcabfef1ce537ed0c6501f7`；`SHASUMS256.txt` 195 B `3b4eec1dd32b5d2c96ae33637faceac2539a8d3bc1f9c211516222da0aa6b139`；`rollout.json` 35 B `f60fbd4f7617ad8844f82a538ebacde4f180e143c235afcb44838eabce0e7acd`。无 Rosetta 跳过 x86_64 sidecar/CLI 执行握手，架构与签名已校验；上传回验 arm64/x86_64/SHASUMS 三方 digest 一致、解包版本 0.9.52 / 架构正确。
- tag `v0.9.52` → `3ee9f2527a141eae84bc7a7733a39477c42de3e9`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.52 ；`release/v0.9.52` 已合回 `main` 并推送（tag 与 release 分支均指向 `3ee9f252`）。发布过程未触碰 `/Applications/Desire.app`；未跑 190 全量/agent-eval/perf（本版改动为八项独立功能面的新 Core/UI/桥，未改浏览器/Agent 回合循环/启动路径；新定向 E2E 138/138 与 harness 10821/0 已覆盖当版改动面，按 §4.2 记 skipped）。
