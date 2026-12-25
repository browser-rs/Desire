# v0.9.53 规划稿（2026-12-25）—— 带得全 · 签得真 · 印得准

> **状态**：**已发版（2026-12-25，tag `v0.9.53` → `5bb2e259` / 构建 694 / 闸门回执 `11056de5`）**。分支 `release/v0.9.53` 已冻结并合回 `main` 推送；八项实现与验证见 §14、发版记录见 §15（harness 10896/0、新定向 E2E 135/135、稳定自签双架构 Release 各 11 条警告非阻塞、冒烟 48/48、本地化 11608 键、What's New 59 条最新 0.9.53）。规划提交见 `main` `1afec3f0`。
> **基线**：v0.9.52 已发版（2026-12-24，tag `v0.9.52` → `3ee9f252` / 构建 693 / 闸门回执 `c246d118`，文档回填 `49276f39` 已推送）；当前 `main` = `49276f39`，工作区 clean，`origin/main` 同步。本稿按 `49276f39` 逐项 grep/读码复核并给出 `file:line`。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) §2.17 候补池与各版「后续路线」、[ROADMAP-0.9.52-PLAN.md](ROADMAP-0.9.52-PLAN.md) §12.2 候补池、§3 各主题方向、[VERSION-PLANNING.md](VERSION-PLANNING.md)。分析/候补只作取项辅助，不是事实结论或范围约束；本版新增候选登记 `docs/ROADMAP-BACKLOG.md` §2.18。
> **版本号规则**：0.9 段内按 patch 排 `0.9.53`；planning 提交只在文档/索引，不预占实现。
> **主题**：八主题各 1 项（① **B-26** 书签可移植导出/导入保真与合并标签保留 / ② **A-24** 记忆 JSON 备份导出/导入统一与预览流纳管（**P0 旗舰**）/ ③ **F-24** DPP 适配器本地 Ed25519 签名导出包（兼 ⑪）/ ④ **W-25** 定时任务配置 JSON 往返补全与迁移包触发恢复 / ⑤ **V-25** VideoPro 导出队列持久化、重启中断标记与队列管理 / ⑥ **I-24** ImagePro 批量修图预设与统一预设包 v2 `batch` 段 / ⑦ **O-26** XLSX 打印区域/页面设置解析与表格打印保真 / ⑧ **P-25** 运营指标导入旧→新 diff 预览、计划确认与一步撤销）。贯穿 ⑨ 可靠性/质量与 ⑩ 可发现性随所有条目交付；⑪ DPP 由 F-24 承担（本地签名密钥，不改协议/信任/固定版本语义）；⑫ Website 本版无改版（发版日只做同步清单）；⑬ desire-tools 本版无 Rust 改动。
> **核实先于规划（已核实存在，不重复立项）**：书签导出/导入、去重向导与健康报告（`BookmarkStore.swift:549-624,443-485`、`BookmarkHTMLParser.swift:1-113`、`BookmarkImportService.swift:5-204`、`BookmarkImportDedupe.swift`、`BookmarkImportDedupeSheet.swift`、`BookmarkHealthReportCore/Service`）；记忆导入预览/容量门禁/撤销（`MemoryImportPreviewService.swift`、`MemoryImportPlanCore.swift`、`MemoryImportPreviewSheet.swift`、`MemoryImport.swift`、`MemoryKB.swift`）；DPP 适配器签名校验/信任/固定版本/更新预检/Studio 草稿库（`DPPAdapterSigningCore.swift:10-76`、`DPPAdapterTrustStore.swift`、`DPPAdapterUpdatePreviewService.swift`、`DPPStudioDraftService.swift`）；定时任务编辑/迁移包/DAG/配置历史（`AgentScheduler.update`、`AutomationPackCore/Service.swift`、`TaskDAGCore`、`TaskConfigHistoryStore`）；VideoPro 导出诊断/回读校验/失败重试/草稿库（`VideoExportVerification.swift:248-400`、`VideoExportQueue.swift:1-230`、`VideoDraftLibrary.swift`）；ImagePro 统一预设包 v2 五段（`ImagePresetPackV2Core/Service.swift`）、批量修图 override/resume（`ImageBatchEditManifestCore/Store.swift`）；XLSX 结构/公式改写/保护/冻结/条件格式（`XLSXSheetStructureCore/Service.swift`、`XLSXFormulaRewriteCore.swift`、`XLSXSheetProtectionCore.swift`、`SpreadsheetStructureCore.swift`）；运营指标口径/覆盖/导入/审计/健康持久化（`MetricProvenanceCore.swift`、`PromotionMetricsImport.swift`、`PromotionMetricsImportSheet.swift`、`PromotionAccountHealthStore.swift`）。
> **不做**：不新增同步域（服务端 19 域白名单固定）；**不新增 Agent 工具名**（`tests/check-capture-actions.py` 工具名夹具不变）；不重开 App Sandbox；不引入第三方依赖；不做 Website 改版；不做 Rust/desire-tools 变更；不自动覆盖用户源文件/源书签/源工程；不把未确认的预览变成写操作；不自动发布/删除/改期；不宣称平台 L3/L4；不改 DPP 远程安装必须已信任签名的既有规则。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| # | 主题 | 基线成熟度（2026-12-25 `49276f39`） | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础能力 | 高：书签树/标签/搜索/去重/死链体检/备份/同步；**导出三格式字段不齐**（JSON/CSV 无 tags、HTML 无 `ADD_DATE`，JSON/CSV 无标签列）；合并导入丢 tags（`mergeImportedTree`/`mergeImported`）；无独立可移植预览/冲突处理/一步 undo；桥无书签导出 | **B-26** 书签可移植导出/导入保真：`desire-bookmarks/1`（title/url/folder/tags/addedAt 白名单+checksum）+ HTML `ADD_DATE`/`TAGS` 往返 + CSV 5 列 + 预览 `new/duplicate/conflict/invalid`（冲突默认 skip，可逐行 `merge` 并集标签/更新标题，保留既有 id/文件夹）→ planID+confirm+stale → 一步 undo；修复两类合并导入保留 tags；桥 4 端点 | 书签与阅读列表互转、书签快照版本历史、导入大包流式进度 |
| ② | Agent 基础能力 | 高：记忆导入预览/容量门禁/撤销（A-16，仅 Markdown 可解析）；**JSON 备份导出与导入形态分裂**：`exportJSON()` 产出对象 `{profile,facts,exportedAt}`，`importFacts(fromJSON:)` 期望顶层数组且不保留 pinned/source；导入预览 Sheet 文件类型只认纯文本；导出仅 Markdown（画像/摘要不参与事实还原） | **A-24（P0 旗舰）** 记忆 JSON 备份闭环：`desire-memory/1` 导出（事实白名单含 pinned/category/scope/source/createdAt；兼容旧对象/数组形态解码）+ `MemoryImportPreviewService` 自动识别 JSON 走同一 A-16 预览/分类/容量/apply/一步 undo；`importFacts(fromJSON:)` 修成兼容两形态；UI 导出菜单 Markdown / JSON Backup、导入 Sheet 接受 `.json`；桥 preview 接受 `path(.json)`/`json` 字符串 | 记忆画像/摘要可选恢复（需合并策略）、记忆分类统计、技能批量导出包、按任务模型路由 |
| ③ | 浏览器 + Agent 融合 | 高：DPP 适配器签名校验/信任/固定版本/更新预检/Studio 草稿库；**导出只有裸 JSON**（`exportPackage` 写 `exportedCopy()`，无签名）；应用内无签名生成（仅测试脚本 `dpp-sign-adapter.swift`）；`AppSecrets` 无签名密钥槽 | **F-24** DPP 适配器本地签名导出包（兼 ⑪）：应用本机 Ed25519 发布者密钥存 `AppSecretsVault`（Optional `dppSigningKey`、永不外泄/不进备份/同步/桥）、生成指纹并本机信任；导出菜单可选「Sign & Export」产出标准签名信封（与现有 verify/远程安装/trust/pin 完全兼容）；Trust Sheet 显示「本机签名密钥」指纹/复制/旋转（确认）；桥 `export{signed:true}` + `GET/POST /dpp/signing-key` | 批量更新检查中心 UI、Studio 草稿导入/导出、签名包分发文档与画廊校验 |
| ④ | 自动化 | 高：任务/工作流五模式/时区/触发/DAG/配置历史/运行历史/迁移包 W-19；**`exportJSON`/`importJSON` 往返缺字段**（timeZone/trigger/contextPackIDs/retryLimit/builtin/jobTemplate；导入忽略 `isEnabled`）；**W-19 pack 导出保留 deeplink trigger 但 `apply` 丢弃**（构造 `ScheduledTask` 未传 trigger，且 `restoreTasks` 后未 `TaskTriggerCenter.reload()`） | **W-25** 任务配置 JSON 往返补全（`desire-tasks/2`：above 字段 + contextPacks 按名解析 + trigger 仅 deeplink/非秘密字段其余标 redacted；兼容 v1 `{tasks}`）+ 迁移包 deeplink 触发恢复 + `restoreTasks`/导入后 `TaskTriggerCenter.reload()`；冲突仍按名 skip；导入响应带 warnings/details | 任务分组/标签/搜索、任务模板库、Webhook 条件 UI、运行历史对比 |
| ⑤ | VideoPro | 高：导出预设/范围导出/失败诊断/回读校验/局部重试/队列串行；**队列与重试负载只在内存**（`VideoExportQueue` 注释明示重启不保留）；无队列管理 UI（仅单任务 exportRow）；Jobs 详情与 JobControl 无 `videopro` 分支（取消/查看不路由） | **V-25** 导出队列持久化（`desire-video-export-queue/1`，持久 entry 状态+受限大小工程快照≤1.5MB/条、≤20 条；重启时 queued/running→`interrupted` 不自动重跑；`requeue` 显式重开新 Job；损坏回退 `.bak`）+ `VideoExportQueueSheet` 队列管理 + Job 详情 `videopro` 分支 + JobControl 取消路由 + 桥 `exportqueue op=requeue|clear-finished` 与状态字段 | 工程多标签切换器、工程内标题/路径修复、草稿自动清理策略、失败重试策略配置 |
| ⑥ | ImagePro | 高：统一预设包 v2 五段（adjust/export/text/brush/watermark）+ 资产 + 撤销；批量修图 manifest v2 override/resume/Overrides Sheet；**批量修图无命名预设**（Sheet 只能选 adjust 预设，format/quality/longEdge/cutout/recursive 每次手填）；v2 预设包无 batch 段 | **I-24** 批量修图预设（`ImageBatchEditPreset` + Store，保存当前 Sheet 参数/递归为命名预设，≤50；Batch Edit Sheet 选择/保存/删除；自包含操作含 adjustJSON）+ 统一预设包 v2 新增 Optional `batch` 段（旧 v2/v1 包缺键安全，`maxTotal` 380→430 且旧包哈希不变；preview/apply/undo/verify/计数/指纹纳入 batch；要求旧版拒绝新含 batch 包并写明） | 批量修图 Job 详情逐项列表化（已有 Overrides）、多格式批量导出队列、修图前后对比视图、批量 EXIF 预设 |
| ⑦ | 办公能力 | 高：XLSX 读写/结构增删改名/公式改写/保护/冻结/条件格式/图表读写；**打印完全忽略页面设置**：`printTable` 把已加载 buffer 拼成一张 HTML 表（不解析 `Print_Area`/`Print_Titles`/`pageSetup`/`pageMargins`/`printOptions`）；全仓无 pageSetup/printOptions 解析 | **O-26** XLSX 打印区域/页面设置解析与打印保真：纯逻辑 `XLSXPrintSetupCore`（definedNames `_xlnm.Print_Area` / `_xlnm.Print_Titles`、`pageMargins`、`pageSetup` orientation/paperSize/fitTo*/scale、`printOptions` gridLines/headings/centered；范围规范化/越界裁剪）；Viewer 打印按区域取行列、方向/页边距入 `NSPrintInfo`、跨页重复标题行、网格线/行列标题选项、超出已加载范围提示；桥只读 `GET /documents/xlsx/print-setup` 返回解析+实际渲染摘要 | 页眉页脚 oddHeader/oddFooter、标题列横向重复、多区域分页增强、图表/透视删除引用重写、工作表复制保留关系 |
| ⑧ | 运营能力 | 高：指标 CSV/TSV 导入（来源/窗口/缺失≠0）、口径覆盖、周报、业务包、健康持久化、提醒/ICS；**导入预览只有新值**（无旧→新对比/是否覆盖提示）；`recordImportedMetrics` 同日同来源窗口原地覆盖无快照/无 undo；帖子修订历史不含 metrics | **P-25** 指标导入 diff 预览与一步撤销：纯逻辑 plan（按既有 `sameProvenance`/同日规则分类 `unchanged/replace/append/invalid` + before/after + 可比性提示 + planHash + 10min TTL）；预览 Sheet 旧→新列与动作徽标；`apply` 需 planID/planHash/confirm（旧直接 apply 兼容并记 undo）；导入前快照受影响帖 `metrics`/`metricHistory` 持久化一层 undo（冲突 `undo-conflict` 零写）；桥 preview/apply/undo 与状态字段 | 健康检查定时提醒、竞品/提及来源健康、运营洞察 UI、指标导入多文件批处理 |
| ⑨ | 可靠性/质量 | 每版随交 | 所有项目五维证据（声明/配置→执行接线→可见结果→持久/重开→异常恢复）+ Core harness + 定向 E2E + 回归；fail-closed；零写回滚；旧数据缺键安全 | 持续 |
| ⑩ | 可发现性 | 每版随交 | 新 UI 进既有菜单/工具栏/Sheet、AX 标识、三语 Localizable；新桥端点进 `ep(...)`/`docs/BRIDGE.md`；新 Sheet 用 `DesireSheetScaffold`；`tests/targeted.json` 登记新面积 | 后续批次继续 |

### 0.2 范围守卫与容量裁剪

- **必做（不可整项裁）**：八主题各 1 项；A-24 作为 P0 旗舰先做 Day-0 与全路径复核；每项必须是真实用户闭环（不是只加按钮或只加接口）。
- **可裁剪顺序（容量不足由后往前顺延，须在主题地图/实施/发版记录明确记录，不得静默缺主题）**：P-25 → O-26 → I-24 → V-25 → W-25 → F-24 → B-26。A-24 不整项裁；若 Day-0 发现风险超出：
  - A-24 缩为「`desire-memory/1` 导出 + 预览服务接受 JSON 文件走既有 A-16 流程 + 导入 Sheet 允许 `.json`」；桥 `json` 内联参数与 `importFacts(fromJSON:)` 兼容修复可分批，但必须显式记录未覆盖面。
  - F-24 缩为「本机签名密钥 + 签名导出 + 桥 signed 参数 + Trust Sheet 指纹展示」；密钥旋转可顺延但不得宣称支持。
- **本版明确不做**：
  - B-26 不改书签同步 LWW 语义/墓碑；不自动联网抓标题；不抓站点 favicon；不导入 Chrome/Safari 原生二进制书签（沿用现有多格式解析器）；`merge` 冲突只并标签/更新标题，不移动既有文件夹、不改既有 id/已读时间；不删用户文件。
  - A-24 不导入画像/摘要（只读展示画像摘要，`profile` 不写入）、不改变 A-16 的 200 条容量/不淘汰/10 分钟 plan/一步 undo 语义、不改记忆同步域与 Markdown 格式、不自动合并冲突、不把 JSON 备份当同步载荷；不迁移 usage/usageCount/lastUsedAt/origin/sourceConversationID（只保留 content/category/pinned/scope/source）。
  - F-24 不改 DPP 协议字段/签名算法/信任模型/固定版本/远程安装必须已信任规则；**私钥永不离开本机 Keychain/文件钥匙串、不进备份/同步/日志/桥响应/导出包**；不自动把其他机器的指纹设为信任；不自动签名远程下载；不实现发布者身份/证书链。
  - W-25 不改调度时钟/补跑/DAG/配置历史语义；不导出 webhook token/signingSecret/previousSigningSecret；folder/feed/webhook 触发只标 redacted 不迁移（与 W-19 pack 一致）；不自动启用/替换同名任务（按名 skip，legacy v1 保持原 enabled 行为）；不迁移运行历史/最近触发时间。
  - V-25 不自动续跑中断导出（必须用户 Requeue）；不持久化未完成临时文件；不持久化进度/日志全文；不保存工程正文超过 1.5MB 的条目（`requeue-unavailable`）；不改导出编码/回读/原子落盘语义；队列仍串行；持久化仅本机 `storage/video.exportQueue.json`（不进同步/备份）。
  - I-24 不改变现有批量修图支持格式（仍是 jpeg/png/heic）与像素算法/输出目录/命名；不改单图导出预设五段语义与顺序；v2 schema 保持 `desire-image-presets/2`（新增 Optional `batch` 段，旧版读新含 batch 包会 `invalid-pack` 属已知边界）；批量预设不嵌入水印/EXIF 参数；不自动把 adjust 预设内容改名迁移（保存时把当前 adjust 参数内联成 adjustJSON 自包含）。
  - O-26 不写回/修改 xlsx 页面设置，不新增页面设置编辑 UI；不解析页眉页脚 `oddHeader/oddFooter` 内容（仅返回原始是否非空提示或忽略——本版不解析，列为后续）；不实现标题列横向重复（只在桥返回 `titleColumns`，打印仅纵向重复标题行）；不自动缩放列宽/分页精确模拟 Excel；不解析图表/透视打印配置。
  - P-25 不改指标口径/覆盖算法/周报；不改同日覆盖判定规则（复用 `sameProvenance` + 同日）；不跨来源/窗口合并；undo 只保留最近一层且为本地记录（不进同步/备份）；undo 不改 `updatedAt` 以外的帖子正文；不删除快照；不改变既有 `/promotion/metrics` 单条记录路径；不自动导入未匹配行。

### 0.3 已拍板 / 默认决策（用户未另行指示按此执行）

- 版本规划遵循 `docs/VERSION-PLANNING.md`：八主题各 1 项、贯穿随交、每项独立提交、不推送/不发版；本规划阶段只写文档与索引。
- **B-26**：新增纯逻辑 `BookmarkPortableCore`（Foundation-only，进 harness）：schema `desire-bookmarks/1`（JSON：`{schema, exportedAt, appVersion, count, bookmarks:[{title,url,folder,tags?,added}], checksum}`；保留 `bookmarks` 键与 `folder` 字符串以兼容旧轻量导入）；字段白名单 `title/url/folder/tags/added`（`added` = `Bookmark.updatedAt`，ISO8601；不含 id/children/来源元数据）；上限 4MB / 20000 条；URL 非空（`http(s)` 优先，其余保留但预览标 `invalid` 若空）、title 空回退 URL、tags trim 去重去空、folder 段 trim 去空；checksum = SHA-256(sortedKeys canonical JSON of `bookmarks`)；解码兼容旧 `{bookmarks:[{title,url,folder,added}]}`（缺 tags 视为空）。`BookmarkPortableCore` 负责 `parse(format:)`（JSON/CSV/HTML）→ `[Entry]`、规范化 URL（复用 `BookmarkImportDedupe.normalize`）、预览分类：`new`（URL 不在库且文件内首次）、`duplicate`（同 URL 且标题/tags/文件夹一致）、`conflict`（同 URL 但存在标题/tags 差异）、`invalid`（空 URL/超长标题>500/文件夹段超长）；`Plan`（planID、planHash 覆盖现有书签指纹 + 规范化条目、计数、条目行含现有 id/差异字段）。`BookmarkPortableService`（`@MainActor`）导出支持 `json/csv/html`（CSV 列 `title,url,folder,added,tags`，tags 以 `;` 连接并 CSV 转义；HTML 写 `ADD_DATE="<unix>"` 与 `TAGS`，保持 `<DT><A …>` 结构）；导入 `preview(path)` 只读（≤4MB、非符号链接、普通文件）、`apply(planID,planHash,confirm:true,resolutions:[{index,action:"skip"|"merge"}])`：复核 store 指纹与 planHash（`stale-plan`）、`merge` 仅在冲突行允许（非冲突行 `invalid-resolution`）、一次 `replaceForPortableApply`（先构造新树+预编码成功再提交，保留既有目录/id，冲突 merge 合并 tags/替换非空 title 并盖新 `updatedAt` 以便同步传播）并记录内存一层 undo 快照、`undo()` 恢复精确树（仅当书签未被外部改变，否则 `undo-conflict`）；`BookmarkImportService` 轻量 JSON/CSV 解析同步支持 tags/added 列；`BookmarkHTMLParser` 解析 `ADD_DATE` → `Bookmark.updatedAt`（缺失回退原逻辑）；HTML 导出新增 `ADD_DATE`；修复 `BookmarkStore.mergeImportedTree`（`BookmarkStore.swift:448-453`）与 `mergeImported`（`:474-480`）复制 `tags`（并保留源 `updatedAt` 非 nil 时的值，nil 时 now）；桥（`AutomationServer+V0953.swift`）`POST /bookmarks/export {path,format?:json|csv|html,overwrite?}`、`POST /bookmarks/import/preview {path}`、`POST /bookmarks/import/apply {planID,planHash,confirm:true,resolutions?}`、`POST /bookmarks/import/undo {}`；既有 `POST /bookmarks/import`（HTML 直导）语义不变；UI：`BookmarkPanel` Export 菜单三项走 portable 服务（字段更全、保留现有菜单名 HTML/JSON/CSV），Import 菜单新增 `Portable…` 打开 `BookmarkPortableImportSheet`（`DesireSheetScaffold` 640×560：计数、冲突行差异（标题/tags，默认 Skip，可切 Merge）、Apply 按钮、结果 Undo 按钮、错误提示），其余既有 Import 源继续原路径但 JSON/CSV/HTML 解析升级后 tags/added 自动保留。
- **A-24**：新增纯逻辑 `MemoryPortableCore`（Foundation-only，进 harness）：schema `desire-memory/1`：`{schema, exportedAt, appVersion, count, profile:{name,language,style,customInstructions}, facts:[{content, category, pinned, scope, source?, createdAt}], checksum}`；facts 白名单字段；上限 1MB / 500 条 / 单条 2000 字符；checksum = SHA-256(canonical sortedKeys of facts)；`parse(data:) -> Result<ParsedExport, Failure>` 兼容：① `desire-memory/1`；② 旧对象 `{profile, facts:[{content,category?,pinned?,scope?,createdAt?}], exportedAt}`；③ 旧顶层数组 `[{content,category?,scope?}]`（`importFacts` 形态）；返回 `ParsedExport { format: "portable-v1"|"legacy-object"|"legacy-array", profile: ProfileInfo?, facts: [MemoryImport.ParsedFact], bytes, warnings }`；遇到未知 schema 返回 `.unsupportedSchema`，坏 JSON `.invalidJSON`，超限 `.tooLarge`，空事实 `.emptyFacts`（沿用 `MemoryImportPlanCore.Failure` 扩展新码 `invalid-json`/`unsupported-schema`）；scope 原样经既有 `makePlan` 校验（非法 scope 进 `invalidScope` 桶，不自动升级 global）。`MemoryImportPlanCore.Failure` 新增 `case invalidJSON = "invalid-json"`, `case unsupportedSchema = "unsupported-schema"`（错误码稳定）。`AgentMemoryStore.exportJSON()` 改为用 `MemoryPortableCore.encode(...)` 输出 `desire-memory/1`（含 `profile`/`facts`/`exportedAt`/`schema`/`checksum`，旧读取方按对象键仍可读）；`importFacts(fromJSON:)` 改为经 `MemoryPortableCore.parse` 同时接受对象与数组，保留 pinned/category/scope/source（不再静默返回 0），仍按近重复跳过。`MemoryImportPreviewService.preview` 新增 `json: String? = nil` 参数（与 `markdown`/`path` 三选一且互斥；`invalid-input`）并把 `path` 分支自动按扩展名 `.json` 或内容首非空白 `{`/`[` 走 JSON 解析（Markdown 路径保持原样），`sourceName`/`sourceBytes` 正常填充，Markdown 限制 `maxMarkdownBytes` 对 JSON 同样适用；`MemoryImportPreviewService` 新增 `pendingPlan` 字段 `sourceFormat` 以便桥/UI 展示（`portable-v1`/`legacy-object`/`legacy-array`/`markdown`）；`apply`/`undo` 完全复用（不改容量/淘汰/undo 记录/墓碑语义；`createdAt` 不写入、`origin="import"` 既有逻辑不变）。UI：`AgentMemoryView` 工具栏 Export… 改为 `Menu`（`Export Markdown…` 现有逻辑；`Export JSON Backup…` 写 `Desire-记忆备份-<yyyyMMdd-HHmm>.json` 到 Downloads，通过 `MemoryPortableCore.encode` 导出）；`MemoryImportPreviewSheet`：Choose File 允许 `[.plainText, .utf8PlainText, .json, .data]`（或 `UTType.json` + plain）；标题/副标题说明「Markdown 或 JSON 备份」；预览顶部显示来源格式 chip 与画像摘要只读行（不导入）；错误码文案补 `invalid-json`/`unsupported-schema`；桥：`POST /memory/import/preview` 参数新增 `json?:string`（与 markdown/path 互斥）；`GET/POST /memory/export` 保持既有行为（POST/GET 默认写 JSON 文件、`?format=markdown` 返回 markdown），新增 `GET /memory/export?format=json&inline=1` 返回 `{ok, format:"json", schema, json, bytes}`（不写文件；用于桥自检与迁移）；导入预览响应新增 `sourceFormat` 与 `schema` 字段（不影响既有字段）。
- **F-24**：`DPPAdapterSigningCore` 新增纯函数：`generateSigningKey() -> (privateKeyBase64: String, publicKeyBase64: String, fingerprint: String)`（Curve25519.Signing.PrivateKey raw 32B、`fingerprint = "sha256:" + SHA256(pub)` 与现有 `fingerprint(publicKeyBase64:)` 同口径）；`signPayload(_ canonicalPayloadData: Data, privateKeyBase64: String) -> (signatureBase64: String, publicKeyBase64: String, fingerprint: String)?`（签名对象 = SHA-256(payload 字节) 的 32 字节，与 `PluginPackageCore.verifySignature`/`tests/tools/dpp-sign-adapter.swift:19-45` 完全一致）；`buildSignedEnvelope(payloadObject: [String:Any], privateKeyBase64:) -> Data?`（canonical sortedKeys payload 内嵌原 JSON 对象 + `signature`/`publicKey`/`keyFingerprint`，写出 sortedKeys JSON）。`AppSecrets` 新增 Optional `dppSigningKey: String?`（base64 raw 私钥；手写 `decodeIfPresent`/`encodeIfPresent`，加入 `isEmpty` 判定；永不进备份/同步/桥/日志）；`AppSecretsVault` 新增 `dppSigningKeySnapshot() -> String?`（仅内存缓存，不触发读取）、`ensureDPPSigningKey() async -> (publicKeyBase64, fingerprint)?`（`ensureLoadedForUse` 后无键则生成并 `commit` 写回 vault，失败返回 nil；`isWritable` 检查）、`rotateDPPSigningKey() async -> (publicKeyBase64, fingerprint, previousFingerprint: String?)?`（先读旧指纹再替换并写回）、`dppSigningPublicKeyInfo() async -> (publicKeyBase64, fingerprint)?`（不生成，只读）。新键生成/旋转时自动把新指纹写入 `DPPAdapterTrustStore.shared.trust(fingerprint:label:"This Mac")`（本地信任，便于本机 verify；用户可在 Trust Sheet Revoke）；旧指纹保留信任（用户可手动吊销）。`DPPAdapterStore` 新增 `exportSignedPackage(named:to:privateKeyBase64:) throws -> (url: URL, fingerprint: String)` 与 `static signedExportData(for:privateKeyBase64:) throws -> (data: Data, fingerprint: String)`（复用 `exportedCopy()` 清理本地溯源/遥测，再包信封；未签名 `exportData(for:)` 保持原字节与语义不变）。UI：`DPPSettingsSection` 适配器行导出按钮改为 `Menu`（`Export JSON (Unsigned)…` 原逻辑、`Export Signed Package…` 调用 vault + 签名导出，失败 `exportError`）；`DPPPublisherTrustSheet` 顶部新增 `My Signing Key` 卡片：显示指纹（可选中复制）+「Copy Public Key」+「Rotate Key…」（确认后旋转并提示新指纹已本机信任）+「Create Key」若尚未生成；Trust 列表不变（本机标签 `This Mac` 可 Revoke）。桥（`AutomationServer+V0953.swift`）：`POST /dpp/adapters/export` 新增 `signed?:bool`（默认 false 保持原响应；true 时需密钥已生成或自动生成——默认不自动生成：未生成返回 `code:"signing-key-missing"`，先 `POST /dpp/signing-key`）；响应新增 `signed:true, fingerprint, keyFingerprint, publicKeyBase64`（无私钥）；`GET /dpp/signing-key` 返回 `{ok, exists, fingerprint?, publicKeyBase64?, trustedSelf?}`；`POST /dpp/signing-key {action:"ensure"|"rotate",confirm?:bool}`（rotate 需 `confirm:true`；返回新指纹/公钥；`confirm-required`）；`POST /dpp/adapter-trust` 既有 trust/revoke/pin/unpin 不变；远程安装/`verifiedPayload`/`enforcePin`/更新预检语义不变。
- **W-25**：新增纯逻辑 `TaskPortableCore`（Foundation-only，进 harness；**不引用 `AgentScheduler` 类型**，用 DTO）：schema `desire-tasks/2`；`TaskRow { name, prompt, isEnabled, builtin?, jobTemplate?, retryLimit?, dailyTokenBudget?, timeZone?, deferInQuietHours?, chainTo?, dependsOn?, contextPacks?, trigger?: {kind:"deeplink", value, debounceSeconds?, minIntervalSeconds?, keywords?, keywordMode?, excludeKeywords?, requireTimestamp?}, recurrence: {kind: "everyMinutes"|"daily"|"weekly"|"monthly"|"once", minutes?, hour?, minute?, weekday?, day?, at?}, redacted: [String] }`；`Pack { schema, exportedAt, appVersion, tasks: [TaskRow] }`；`encode`/`decode`：接受 v2（校验 schema）与 legacy v1（`{"tasks":[{name,prompt,isEnabled,everyMinutes|daily|weekly|monthly|onceAt,chainTo?,dependsOn?,jobTemplate?,dailyTokenBudget?,deferQuiet?}]}`，未知键忽略）；校验 name 1–120、prompt ≤64KB UTF-8、recurrence 合法（minutes 1–10080，hour 0–23，minute 0–59，weekday 1–7，day 1–28，onceAt ISO）否则该行 `invalid-recurrence`；builtin 仅允许 `weeklyReport/dailyBrief/promotionMentionScan/operationsLoop/bookmarkLinkCheck` 否则该行标 `invalid-builtin` 跳过；`redacted` 只是说明不参与导入；限 200 条 / 1MB。`AgentScheduler.exportJSON()` 改为输出 `desire-tasks/2`（使用 `TaskPortableCore`；`trigger` 仅 `.deeplink` 导出并过滤 `token/lastSkipReason` 等运行态，`.folder/.feed/.webhook` 不导出并在 `redacted` 标 `trigger.folder` 等；`contextPacks` 由 `ContextPackStore.shared.packs` 按 `task.contextPackIDs` 映射为名称数组，缺名忽略；`builtin`/`jobTemplate`/`retryLimit`/`timeZone`/`isEnabled` 全量导出）；`AgentScheduler.importPortable(_ text:) -> TaskPortableImportReceipt { added, skipped:[{name,reason}], warnings:[String] }`（新方法；`importJSON` 保留旧签名并内部调用，返回 `(added, skippedNames)` 兼容旧调用/测试）：构建全部 drafts（含 `ScheduledTask` 字段：`builtin` 由 `addBuiltin` 允许值决定走 `addBuiltin` 路径以保留内置语义，普通行走显式 `ScheduledTask(...)` 并 `isEnabled` 按 v2 字段/legacy 默认 true，`timeZone` 校验 IANA 失败则置 nil + warning `invalid-timezone`，`contextPacks` 名称解析到 `ContextPackStore.shared` 现有 id（按当前 `profileID` 可见优先，否则任意同名），缺名 warning `dropped-context-pack:<name>`，`trigger` 仅 deeplink 且不覆盖已有同名触发；名称冲突按名 skip（reason `name-conflict`））；一次性 `restoreTasks(old + created)`（抑制逐条配置捕获、一次配置历史捕获），若任何任务有 trigger 调 `TaskTriggerCenter.shared.reload()`；chainTo/dependsOn 仅在目标存在于最终任务集时保留，否则清空并 warning `dropped-reference:<name>→<target>`；一次成功才返回。`AutomationPackService.apply` 修复：构造任务时把 `entry.trigger`（`AutomationPackCore.TriggerEntry.kind == "deeplink"`）映射为 `ScheduledTask.TaskTrigger(kind:.deeplink, value:…, debounceSeconds:…, minIntervalSeconds:…, keywords:…, keywordMode:…, excludeKeywords:…, requireTimestamp:…)`；在 `restoreTasks` 后若创建任务含 trigger 调 `TaskTriggerCenter.shared.reload()`（当前 `AutomationPackService.swift:109-122` 丢弃 trigger 且无 reload）。UI：`AgentTasksView` Export/Import 菜单项保持入口；导入提示含 warnings 数（`Imported N task(s)…` + `, K warning(s)`）；Export/Import help 文案更新；桥 `POST /agent/tasks/import {json}` 返回新增 `details:[{name,reason}]`、`warnings`（保留 `ok/added/skipped` 字段名与旧语义）；`GET /agent/tasks/export` 返回 `{json}`（内容为 v2）。
- **V-25**：新增纯逻辑 `VideoExportQueueCore`（Foundation-only，进 harness）：文件 schema `desire-video-export-queue/1`：`{schema, savedAt, entries: [PersistedEntry], payloads: [String: PersistedPayload]}`；`PersistedEntry { id, title, destination, state, progress?, errorCode?, stage?, guidance?, retryable?, issues?, attempts, retryOf?, retriedBy?, verified, rangeStart?, rangeEnd?, presetName, payloadOmitted: Bool }`；`PersistedPayload { projectJSON: String?, presetName, codec, height, frameRate, videoBitrateKbps, audioBitrateKbps, destination, rangeStart?, rangeEnd? }`；上限 `maxEntries = 20`、`maxPayloadBytes = 1_500_000`、`maxFileBytes = 12_000_000`；`onLoad(file, now:) -> (entries, payloads, warnings)`：schema 不符/解码失败返回空 + `corrupt`；`queued`/`running` → `state = "interrupted"`（`retryable = false`，`errorCode = "interrupted"`，`guidance = "interrupted"`），`done/cancelled` 可保留终态（`done` 保留最近，最多 20 条），`failed` 保留（可 retry/requeue）；`trim(entries, payloads)` 丢弃超 20 的最旧终态（优先 done/cancelled，从不丢 running/interrupted/failed 除非超硬上限）；`save` 前若 `projectJSON.utf8.count > maxPayloadBytes` 则 `projectJSON=nil, payloadOmitted=true`；`encode`/`decode`（sortedKeys、`savedAt` ISO8601）。`VideoExportQueue`：`init` 调 `loadPersisted()`（`DiskStore.loadWithBackup` key `video.exportQueue`；解码失败回退空并记 `loadWarning = "corrupt-export-queue"`；`.bak` 由 `saveWithBackup` 维护）；加载后 entries 按 `onLoad` 处理（不自动启动任务；对 interrupted 条目 best-effort 清理匹配 `.<destName>.<jobID前8>.partial.<ext>` 的临时文件）；`persist()` 在 enqueue/状态迁移（running/done/failed/cancelled/interrupted）/retry/requeue/cancel/finish 时调用 `DiskStore.saveWithBackup`（**不**在进度回调里写盘；进度只更新内存）；`Payload` 在入队/重试时由 `TimelineCore.Project` 编码 JSON（`JSONEncoder` sortedKeys）落盘，≤1.5MB 才保存；`requeue(jobID:) -> Result<UUID, RetryError>` 仅接受 `interrupted`/`cancelled`（且未 retriedBy、有 payload）；无 payload 返回 `retryUnavailable`（`code:"requeue-unavailable"` 或新增 `RetryError.requeueUnavailable`）；新 Job `retryOf` 原 job、`traceID` 沿用；`clearFinished()` 从内存/持久化移除 `done/cancelled`（不删 JobStore 台账/产物）；`retry(jobID:)` 保持既有语义（只 failed 未重试）；`cancel(_:)` 对 queued/running 生效，对 interrupted 拒绝/忽略。`VideoExportQueue.Entry.bridgeJSON` 新增 `presetName`、`requeueable`、`payloadAvailable`；`/video/edit` state `exportQueue` 自动带出。UI：`MultiTrackEditorView.exportRow` 在导出按钮旁增加 `Queue (N)…` 按钮打开 `VideoExportQueueSheet`（`DesireSheetScaffold` 760×520，`@ObservedObject queue`）：行显示 title/state（含 Interrupted/Failed 徽标）/progress/destination/preset/errorCode/guidance，按钮 Cancel、Retry（failed）、Requeue（interrupted/cancelled 且 payloadAvailable）、Show in Finder（仅 done 且有文件）；顶部 `Clear Finished`；空态；`loadWarning` 提示；AX `video.exportQueue.open` / `.sheet` / `.row.<job>` / `.requeue`。`Jobs`：`JobDetailView` 新增 `job.source == "videopro"` 分支 `VideoExportJobSummaryView`（读 `VideoExportQueue.shared.entries.first(id==job.id)` + `JobRecord`：destination、verified、range、preset、取消/重试/重排/Show in Finder）；`JobControl.cancel` 新增 `job.source == "videopro"` 路由到 `VideoExportQueue.shared.cancel(id)`（运行中/排队返回成功提示；终态/不存在错误提示）。桥（`AutomationServer+V0953.swift` 或视频扩展）：`POST /video/edit {"action":"exportqueue","op":"requeue","job":uuid}`、`op:"clear-finished"`；`op:"list"` 行新增字段；`op:"cancel"`/`"retry"` 不变；`/video/state exportQueue` 带新字段。
- **I-24**：新增纯逻辑 `ImageBatchEditPresetCore`（Foundation-only，进 harness）：`BatchPreset { id: UUID, name: String, operation: ImageBatchEditManifestCore.Operation, recursive: Bool, createdAt: Date }`（`Operation` 已是 Codable；保存时调用方把当前 adjust 预设参数解析内联成 `adjustJSON`，`presetName` 保留作显示/回退）；校验 `name` 1–60、去重（不区分大小写）、`operation` 复用 `overrideValidationCode`（format jpeg/png/heic、quality 0…1、longEdge 16…20000 或 nil、cutout→png、presetName ≤120、filterRaw ≤200、adjustJSON ≤16KB）且 `recursive` 任意；上限 50；`upsert`（同名覆盖保留 id/createdAt，新名插入）、`delete`、`find`；`normalize` 去空白/去重 tags? 无。Store：`ImageBatchEditPresetStore`（`@MainActor ObservableObject`，`DiskStore` key `imagepro.batchEditPresets`，`@Published private(set) var presets`；`save(name:operation:recursive:) -> Result<BatchPreset, Failure>`、`delete(id:)`、`preset(named:)`；损坏文件回退空）。UI：`ImageBatchEditSheet` 新增「Batch preset」`Menu`（选择已有预设 → 立即套用到 Sheet 字段 format/quality/longEdge/cutout/recursive/adjust preset（若 presetName 存在且本机有该 adjust 预设则选中；否则保留并提示已内联参数）；`Save Current as Preset…` 弹小输入（用 `DesireSheetScaffold` 或 alert？默认用现有简单 `NSAlert` 输入名——与 AgentTasksView 导出命名一致；**注意 Sheet 规范**：主导 Sheet 仍是 `DesireSheetScaffold`，保存命名用 alert 不改主 Sheet 结构）；`Delete Preset…` 若选中预设）；`ImageBatchEditStore.start` 新增可选 `recursive` 已存在；无需改 Store.start 逻辑（预设只是填 Sheet 字段）。v2 预设包：`ImagePresetPackV2Core`：`Sections` 新增 `var batch: [BatchEntry]`（`BatchEntry { name, format, quality, longDouble?… }` 字段与 `BatchPreset` operation 白名单一致 + `recursive`；`decodeIfPresent` 缺省 `[]`；`CodingKeys` 加 `batch`；`total` 加 `batch.count`）；`Counts` 新增 `var batch: Int`（`decodeIfPresent` 缺省 0；`init(sections:)` 计；`total` 含 batch）；`maxBatch = 50`，`maxTotal = 430`（原 380 + 50；旧包计数 ≤380 不受影响）；`packHash` 的 countLine **不改格式**（`adjust|export|text|brush|watermark|total`，老包 batch=0 时 total 不变 → 哈希不变；含 batch 的新包 total 自然变化）；`validate` 增加 `c.batch <= maxBatch`、`c.total <= maxTotal`、batch 条目校验（名字唯一（不区分大小写）、format 限 jpeg/png/heic、quality 0…1、longEdge 16…20000、cutout→png、字符串长度/JSON 上限、recursive）；`countsJSON` 增加 `"batch"`。Service：`storeSections` 从 `ImageBatchEditPresetStore.shared.presets` 映射 batch entries；export 后重编码 counts 含 batch；`existingFingerprint` 增加 `batchNames` 参数/纳入（旧 plan 仅内存本次预览生成，旧测试不固定 hash）；`preview` 生成 batch plan（复用 `ImagePresetPackV2Core` 内纯 plan：existing names vs incoming → rename/skip/replace，`PreviewItem.section == "batch"`，`resulting.batch`/`total` 计入，`preset-limit` 包含 batch）；`apply` 快照/恢复/写入 `ImageBatchEditPresetStore.shared`（失败回滚同五 Store 语义：所有 store 先计算 next 再统一赋值，写盘由各 store didSet 完成；batch 走 `applyImportedForPack(next)` 同模式）；`undo` 恢复 batch；`verify` 返回 counts 含 batch；`loadSource` 兼容旧 v2（无 batch）/v1/v1 水印；旧版应用读含 batch 的 v2 包会因 `counts.total` 多出 batch 而 `invalid-pack`（写入文档边界）。UI：`ImagePresetLibrarySheet` 显示 Batch 计数/参与导入项（现有 v2 section 展示按 items 渲染自然带出 batch）；桥：现有 `/image/presets/pack/v2/*` 自动覆盖 batch；新增 `GET /image/batch-edit/presets`、`POST /image/batch-edit/presets/save {name,operation,recursive?}`、`POST /image/batch-edit/presets/delete {id}`（`AutomationServer+V0953.swift`）；错误码 `invalid-name/duplicate-name?（同名合并覆盖）/preset-limit/invalid-format/invalid-quality/invalid-long-edge/invalid-cutout-format/invalid-adjust/preset-not-found/invalid-input/write-failed`。
- **O-26**：新增纯逻辑 `XLSXPrintSetupCore`（Foundation-only，进 harness）：`CellRange { firstRow, firstCol, lastRow, lastCol }`（1-based；整行/整列展开为上界 1_048_576/16_384，但解析保留 kind `cells|rows|cols` 并钳制到 `maxRows=20000`/`maxCols=200` 渲染窗口）；`Orientation: portrait|landscape`；`Margins { left, right, top, bottom, header, footer }`（英寸，默认 0.7/0.7/0.75/0.75/0.3/0.3，负值/超 10 忽略 + warning）；`PrintOptions { horizontalCentered, verticalCentered, gridLines, headings }`；`Setup { printAreas: [CellRange] (≤8，超出 warning+截断), titleRows: [ClosedRange<Int>], titleColumns: [ClosedRange<Int>], orientation?, paperSize?, fitToWidth?, fitToHeight?, scale?, margins?, printOptions?, warnings }`；解析输入：`workbookXML`（`<definedNames>` 中 `_xlnm.Print_Area` / `_xlnm.Print_Titles`，按 `localSheetId`(0-based) 关联；支持引号/未引号表名、`$` 绝对引用、多区域逗号分隔、`Print_Titles` 的行/列组合）；`sheetXML`（`<pageMargins>`、`<pageSetup orientation paperSize fitToWidth fitToHeight scale>`、`<sheetPr><pageSetUpPr fitToPage>`、`<printOptions>`；属性缺失为 nil）；`effectiveOrientation`（pageSetup.orientation ?? portrait）；`buildTable(rows:[[String]], physicalRowNumbers:[Int], headers? , setup) -> PrintTable { sections: [{rows: [[String]], repeatedTitleRows: [[String]]}], rowsIncluded, columnsIncluded, truncated, warnings }`：按 `printAreas` 的首个区域（多区域生成多 section，每 section 独立表，section 间分页）；无区域 = 全部已加载行列；标题行（`titleRows` 物理行号）作为每 section 的 `repeatedTitleRows`（若不在区域也包含，但去重若区域首行已是标题行则直接用 thead）；`truncated` 当区域上界 > 已加载物理行/列；`printHTML(table:setup, escape:) -> String` 纯函数（HTML 转义、`@page`/table CSS：`gridLines` 控制边框、`headings` 生成列字母表头行与行号列、`horizontalCentered` → 表格居中、`landscape` 写入 `@page { size: landscape; }`，页边距由 `NSPrintInfo` 传入不写 CSS；标题行放 `<thead>` 跨页重复）。IO 辅助：`SpreadsheetReader.printSetup(of url: URL, sheetIndex: Int) -> (setup: XLSXPrintSetupCore.Setup?, sheetXML: String?, warnings)`（复用 `unzipEntry` 读 `xl/workbook.xml` + 目标 sheet XML）。Viewer：`printTable()` 改为读取当前 sheet setup（优先缓存；否则 `SpreadsheetReader.printSetup`），构造 `PrintTable`（用 `buffer.rows` + `sheetRowNumbers[activeSheetIndex]`，CSV 无 setup 走旧行为），HTML 由 `XLSXPrintSetupCore.printHTML`；`NSPrintInfo` 复制 `NSPrintInfo.shared`：`orientation` 按 setup（横向 `.landscape`）、`leftMargin/rightMargin/topMargin/bottomMargin` 由 inches×72 钳制 0…3in 覆盖（仅在 setup.margins 非 nil 时）；`printCoordinator` 使用该 printInfo；若 `warnings`/`truncated` 非空在 `statusNote` 提示并附加在 HTML 底部小字（不进模型数据）；无 setup 时行为与现状一致。桥（`AutomationServer+V0953.swift`）：`GET /documents/xlsx/print-setup?path=&sheet=1`（只读；`sheet` 1-based 默认 1）：返回 `{ok, path, sheet, sheetName, setup: {printAreas:[{ref,firstRow,firstCol,lastRow,lastCol}], titleRows, titleColumns, orientation, paperSize?, fitToWidth?, fitToHeight?, scale?, margins?, printOptions?, warnings}, applied: {rowsIncluded, columnsIncluded, sectionCount, repeatedTitleRows, truncated, htmlBytes, warnings}}`；不返回完整 sheet 内容/单元格原文；错误 `invalid-input/path-invalid/not-found/not-xlsx/malformed-workbook/invalid-sheet`；不写盘、不备份。不改 `printTable` 以外既有导出/保存路径；不新增写入端点。
- **P-25**：新增纯逻辑 `PromotionMetricsImportPlanCore`（Foundation-only，进 harness）：`Entry { rowIndex, postID, action: "unchanged"|"replace"|"append"|"invalid", before: Snapshot?, after: Snapshot, notes: [String] }`（`Snapshot { views?, likes?, comments?, provenance: MetricProvenance?, at: Date? }`；`notes` 可比性提示 `source-mismatch`/`window-changed`/`legacy-source`/`missing-value`）；`classify(row:post:now:)` 规则严格等价 `PromotionStore.recordImportedMetrics`：`prov = row.provenance`（`observedAt` 缺省 `row.date ?? now`；window 倒置行级 invalid）；若 post 有同日（`Calendar.current.isDate(snap.at, inSameDayAs: date)`）且 `MetricProvenanceCore.sameProvenance(snap.provenance, prov)` 的快照 → `replace`（逐字段仅更新非 nil；比较 views/likes/comments 与 provenance 全等 → `unchanged`），否则 `append`；before 取当前 `post.metrics` + 匹配快照/`latestSnapshot`；after 为应用后的 `metrics` 与对应快照；`invalid` 当 post 已被删/`recordImportedMetrics` 会返回 nil（缺席 post 由调用方分 unmatched）。`Plan { planID, createdAt, expiresAt(600s), planHash, postsFingerprint, sourceSHA256, counts{replace,append,unchanged,invalid,unmatched}, entries:[Entry] (≤200), parsedRows, skipped, errors, delimiter }`；`planHash` 覆盖 `postsFingerprint`（受影响帖子 id + `metrics` + `metricHistory` + `updatedAt` 的 canonical 哈希）+ 全部 entries 规范化内容 + counts；`makePlan(parsed:posts:now:)`；`evaluate(patternFrom:)` 扫描全部 matched rows 计数（>200 条目仍全量写回，entries 展示截断 `truncated:true`）。`UndoRecord { importID, createdAt, posts: [{ postID, metricsBefore: PromotionPost.Metrics?, metricHistoryBefore: [MetricSnapshot], metricsAfterHash, metricHistoryAfterHash }] }`（本地 `DiskStore.saveWithBackup` key `promotion.metricsImportUndo`；只存受影响帖；若编码 >1MB 则不写 undo，`undoAvailable=false`）；`undoEligibility(record, posts)`：所有帖存在且当前 metrics/metricHistory 的 canonical hash == 记录 afterHash → eligible；否则 `conflict`。`PromotionMetricsImportService`（`@MainActor`）：`preview(text:) -> Result<Plan, Failure>`（零写，解析失败沿用 `PromotionMetricsImport.parse` errors 与 `delimiter`；空文本 `invalid-input`；无匹配行也返回 plan 可展示 counts/errors 但不可 apply `nothing-to-apply`）；`apply(planID, planHash, confirm:true, now:)`：校验 confirm/TTL/planHash/store postsFingerprint 重新计算一致（`stale-plan`）→ 一次 `PromotionStore.applyImportedMetrics(entries:, importID:)`（新方法：单次遍历修改所有命中帖、单次 `persistPosts()`，失败/无变更不写；保留 `recordImportedMetrics` 旧入口语义不变）→ 写 UndoRecord（`undoAvailable`）；`applyLegacy(text:, now:)` 为旧 `apply:true` 直接路径服务（内部 `preview`+`apply` 忽略 plan 校验但用法同上，记录 undo；结果字段兼容旧响应）；`undo(confirm:true)`：读记录 → eligibility → 恢复 metrics/metricHistory → `persistPosts()` → 清记录；错误码：`invalid-input/plan-not-found/plan-expired/stale-plan/confirm-required/nothing-to-apply/undo-unavailable/undo-conflict/write-failed`（`Failure` 枚举）。UI：`PromotionMetricsImportSheet` 改为调用 Service：加载文件 → `preview(text:)` → 表格列 `Match | Source | Before → After | Action`（replace 橙色、append 绿色、unchanged 次要、invalid 红；Before/After 显示 views/likes/comments 与 provenance 摘要；底部 counts + errors/skipped）；按钮 `Import N Changes`（需 replace+append>0；若 plan 需 confirm 直接按钮即 confirm）；结果提示含 imported/replaced/appended/unchanged/skipped 与 `Undo` 按钮（`store` 一步 undo，确认后调用 service.undo，显示恢复计数）；禁用态与错误码文案；Sheet 尺寸略增（建议 720×600，`DesireSheetScaffold`）；既有 bridge `POST /promotion/metrics/import`（`apply:true` 无 planID）继续通过 service.applyLegacy 并返回兼容字段（`ok, applied, rows, imported, matched, unmatched, skipped, failed, errors, delimiter` + 新增 `replaced, appended, unchanged, undoAvailable`）；新增桥（`AutomationServer+V0953.swift`）：`POST /promotion/metrics/import/preview {text}`、`POST /promotion/metrics/import/apply {planID,planHash,confirm:true}`、`POST /promotion/metrics/import/undo {confirm:true}`；preview 响应保留既有 `preview` 条目的 `provenance/url/title/views/likes/comments/date/matchedPostID/matchedTitle` 并新增 `before:{views?,likes?,comments?,sourceKind?,windowStart?,windowEnd?}`, `after:{...}`, `action`, `notes`，顶层新增 `planID/planHash/expiresAt/counts`（旧 `matched/unmatched/skipped/errors/delimiter/rows` 保留）；`/promotion/metrics/import` 旧 `apply:true` 行为兼容（测试 `promotion-metrics-provenance-e2e.py` 的断言字段不变）；DEBUG `POST /diag/promotion-metrics-undo/reset` 清内存计划与 undo 记录（仅测试夹具）。

### 0.4 开放问题（不阻塞按默认开工）

1. B-26 冲突行 `merge` 是否更新既有书签的 `updatedAt`：**是**（盖 now，保证同步 LWW 把合并后的 tags/标题推到其他设备）；`skip` 不动。是否需要 `replace` 整条替换（覆盖标题+清空 tags）——默认**不做**（`merge` 只并集/补空标题即可满足迁移）。
2. B-26 HTML 导出是否写 `LAST_MODIFIED`：默认只写 `ADD_DATE`（见字段白名单 `added` 单一时间）；导入时 `LAST_MODIFIED` 若存在且 `ADD_DATE` 缺失则回退使用。
3. A-24 JSON 导出是否包含 `summaries`：默认**不包含**（会话摘要属于对话正文衍生，体积/隐私；现状 `exportJSON` 也不含；后续可按需新增 `includeSummaries`）。画像在 JSON 导出中包含、导入预览只读展示不写入。
4. A-24 `createdAt` 是否保留：**不保留**（`applyImport` 统一 now、`origin=import`；保留会改 `MemoryImportPlanCore` 哈希/undo 语义，列为后续）；导出仍携带 `createdAt` 供人工查看/未来兼容。
5. F-24 密钥保存位置：放 `AppSecretsVault`（`AppSecrets.dppSigningKey`，与 AI Key/同步密钥同一 Keychain 条目/文件钥匙串），导出/导入走同一线路；不另建 Keychain 条目（避免多次授权）。生成/旋转仅在用户显式操作/桥调用时触发（启动不读 Keychain）。
6. F-24 自动信任本机指纹：**是**（标签 `This Mac`）；旋转后新指纹自动信任，旧指纹保留信任（用户可吊销；UI 提示）。
7. W-25 v2 导入是否保留 `isEnabled`：**是**（备份/迁移往返语义；legacy v1 缺键默认 true 保持旧行为）；同名冲突 skip 不替换；`builtin` 导入走 `addBuiltin`（仅允许内置白名单），不支持的 builtin 跳过并报 `invalid-builtin`。
8. W-25 `trigger` 迁移范围：仅 `.deeplink`（与 W-19 pack 一致）；`.folder` 本机绝对路径与 `.feed`/`.webhook`（含 token/秘密）只标 `redacted`，不导出、不导入；导入后 `TaskTriggerCenter.reload()` 让 deeplink 立即生效。
9. V-25 `requeue` 对 `failed` 条目是否也允许：默认**不**（失败仍走 `retry`，语义区分）；`interrupted`/`cancelled` 走 `requeue`；`cancelled` 需 payload 仍在（取消时原实现 `payloads.removeValue`—`VideoExportQueue.swift:205` 取消即清负载；v0.9.53 取消时保留持久化无 payload 快照？设计：`cancelled` 条目 payload 保留到持久化（除非超限），内存仍清；`requeue` 可用）。若 Day-0 发现语义复杂，缩为仅 `interrupted` 可 requeue 并记录。
10. V-25 中断条目启动时是否清理半成品临时文件：best-effort 删除匹配 `.<destination>.lastPathComponent.<jobID前8>.partial.<ext>` 的隐藏文件（只删该命名模式、只在同目录、失败忽略）；不删目标文件。
11. I-24 `maxTotal` 380→430：不改 `packHash` 格式（`total` 已含 batch）；旧包（batch=0）哈希不变；旧版应用读含 batch 包会 `invalid-pack`（文档写明「含批量预设的包需 v0.9.53+」）。
12. I-24 Batch preset 名称大小写冲突：同名（不区分大小写）保存即覆盖（保留原 id/createdAt），与现有 adjust/export 预设一致。
13. O-26 多打印区域：支持最多 8 个区域、各自成页（section）；超出截断并 warning；`Print_Titles` 行重复实现（纵向），列只解析/返回不横向重复（HTML 打印限制，文档写明）。
14. O-26 打印页边距/方向：通过 `NSPrintInfo` 设置（系统打印面板可再改）；`fitToWidth/fitToHeight/scale` 解析但不强制缩放 HTML（避免分页失真）——仅返回并在提示中显示；是否用 CSS zoom 默认**不做**。`printOptions.headings/gridLines/horizontalCentered` 生效；`verticalCentered` 只解析不生效（文档写明边界）。
15. P-25 旧 `POST /promotion/metrics/import {apply:true}` 无 planID：保留直接 apply（应用前隐式建 plan 校验 store 未变，仍写 undo）；返回旧字段 + 新增字段；新 UI/新桥用 preview→apply。
16. P-25 undo 记录持久化：`DiskStore.saveWithBackup` key `promotion.metricsImportUndo`（重启后仍可撤销；只保留最近一层；超 1MB 放弃 undo 并 `undoAvailable=false`）；不进同步/备份。

### 0.5 本版先决条件（基线检查）

| 项目 | 状态 | 说明 |
|---|---|---|
| `main` 基线 | `49276f39`（v0.9.52 发版回填） | clean，`origin/main` 同步；无未发版修复并入 |
| 本版触及的回归面 | 书签/备份/HTML 解析、记忆导入预览、DPP 签名/信任/适配器、任务导入/迁移包/触发、VideoPro 导出队列/诊断、ImagePro 预设包 v2、XLSX 结构/写回、运营指标口径 | 实施后按 §11 回归清单逐项跑相关 area，不并发构建/测试 |
| 构建环境 | 本机 Xcode 27.3、无 Rosetta 已知事实；Debug 构建 `CODE_SIGNING_ALLOWED=NO`（证书吊销期间按机器 memory 做法） | 本版不改签名/发版流程 |

---

## 1. ① 浏览器基础 B-26：书签可移植导出/导入保真与合并标签保留（M）

### 1.1 用户场景

用户要把书签从旧 Mac 迁到新环境（或备份/整理）：现在导出 JSON/CSV 丢标签，HTML 丢添加时间，导入回库后标签也丢（浏览器/备份合并路径同样丢），而且导入前看不到同 URL 是重复还是有差异、不能选择合并标签，也没有一步撤销。用户希望在书签面板导出带标签/添加时间的可移植文件（JSON/CSV/HTML），导入前看到 new/duplicate/conflict/invalid 与差异，冲突默认跳过、可选合并标签，应用后可一步撤销；从 Chrome/Safari/HTML/备份合并进来的标签也不再丢失。

### 1.2 现状依据（2026-12-25 `49276f39` 复核）

- **EXISTS** 书签模型与标签：`Bookmark.swift:3-24`（`tags: [String]?` Optional、`updatedAt` LWW 时间戳）；`BookmarkStore` 已有标签编辑/去重并集（`BookmarkDedupeCore`）。
- **EXISTS** 导出（字段不齐）：`BookmarkStore.swift:549-568` `exportJSON()` 写 `title/url/folder/added`（**无 tags**）；`:570-592` `exportCSV()` 同 4 列（**无 tags**）；`:594-624` `exportToHTML()` + `:604-625` `generateBookmarksHTML` 写 `TAGS` 但**无 `ADD_DATE`**；三者都直接用 `NSSavePanel`，无共享 Core。
- **EXISTS** 导入解析：`BookmarkImportService.swift:59-108` `importFromLightFormat`（JSON/CSV 只读 `title/url/folder`，**忽略 tags/added**）；`BookmarkHTMLParser.swift:48-68,98-112` 解析 `TAGS` 但**不解析 `ADD_DATE`**；`BookmarkImportService.swift:5-204` Safari/Chrome/Firefox/HTML/JSON/CSV 六源；`BookmarkImportDedupe.swift:27-41,43-77` URL 归一与去重计划；`BookmarkImportDedupeSheet.swift:6-105` 去重向导（只 skip/keepAll，无 conflict 合并）；`BookmarkPanel.swift:510-522,237-241` 导入向导与落库（`saveImported` 直接追加，无 undo）。
- **MISSING** 合并丢 tags：`BookmarkStore.swift:443-460` `mergeImportedTree` 的 `stamp`（`:448-453`）重新构造 `Bookmark(id:title:url:children:updatedAt:)` **未复制 tags**；`:465-485` `mergeImported` 的 `leaves.map`（`:477-478`）同样丢 tags；`BrowserImportService.swift:213` 走 `mergeImportedTree`；`BackupService.swift:266-297` 备份 merge 走 `mergeImported`。
- **MISSING** 可移植核心与服务/桥：无 `BookmarkPortableCore/Service`；`AutomationServer.swift:579-589` 书签端点仅有 list/add/remove/update/import/dedupe/health，**无 `/bookmarks/export` 与预览/一步 undo**；`AutomationServer.swift:18939-18978` `importBookmarksBridge` 只解析 HTML 走 dedupe，无 tags/added 保真、无 undo。
- **EXISTS** 回归锚点：`tests/main.swift:9698-9767` `testBookmarkHTMLParser`（TAGS/嵌套/空标题/未闭合）；`tests/bookmark-dedupe-e2e.py`；`tests/backup-e2e.py`。

### 1.3 设计契约

- **Core（`BookmarkPortableCore.swift`，Foundation-only，进 harness）**：
  - `schema = "desire-bookmarks/1"`；`Entry { title, url, folder: [String], tags: [String], added: Date? }`；`Pack { schema, exportedAt, appVersion, count, bookmarks: [Entry], checksum }`；`checksum = sha256(canonical(sortedKeys, 排除 checksum 字段))`。
  - `makePack(entries:appVersion:now:) -> Result<Pack, Failure>`：校验数量 ≤20000、字节 ≤4MB、title 非空回退 url、url 非空非纯空白 ≤4096、folder 段 ≤255、tags 每项 trim/去重/≤40 字符/≤50 个、added 可选 ISO8601；失败 `empty-invalid`/`too-many`/`too-large`/`invalid-entry`/`write-failed`。
  - `parseJSON(_ data:) -> Result<[Entry], Failure>`：接受 `desire-bookmarks/1`（校验 checksum）与 legacy `{bookmarks:[{title,url,folder,added}]}`（folder 为字符串 `"A/B"`）；也接受顶层 `[Entry-like]` 数组（容错）；`parseCSV` 按表头名取列（兼容旧 4 列 `title,url,folder,added` 与新 5 列 `…,tags`；tags 以 `;` 分隔）；`parseHTML` 复用 `BookmarkHTMLParser`（新增 `ADD_DATE` 解析 → `updatedAt`；缺失回退）。
  - `normalizeURL = BookmarkImportDedupe.normalize`；`makePlan(entries:existing:now:) -> Plan`：分类 `new`（规范化 URL 不在 existing 且文件内首次）、`duplicate`（同 URL 且 title/tags/folder 一致）、`conflict`（同 URL 且 title/tags/folder 有差异；`existingID`、`differences` 字段说明差异字段）、`invalid`（空/非法 title/url/folder 超长）；文件内重复后者标 `duplicate`（`withinFile`）。`Plan { planID, createdAt, expiresAt(600s), planHash, storeFingerprint, counts{new,duplicate,conflict,invalid}, entries: [PlanEntry] }`；`PlanEntry { index, entry, classification, existingID?, differences }`；`planHash` 覆盖 `storeFingerprint`（现有全部书签 id+url+title+tags+folder 哈希）+ 全部 entries。
  - `applyPlan(existing:plan:resolutions:) -> Result<ApplyPreview, Failure>`：仅 `new` 与 `conflict(+merge)` 写入；`merge` 保留既有 id/文件夹/位置，`tags = 有序并集(existing.tags, incoming.tags)`，title 若 incoming 非空覆盖，`updatedAt = now`；`new` 按 folder 路径插入树（沿用 `folder` 重建逻辑，缺失文件夹新建）；返回新树 + `{added, merged, skipped, invalid}`；其他行原样保留；失败 `invalid-resolution`/`nothing-to-apply`。
- **Service（`BookmarkPortableService`，`@MainActor`）**：`export(to:format:overwrite:) -> Receipt { path, bytes, sha256, count, format }`（拒绝符号链接/默认不覆盖；JSON 写 `BookmarkPortableCore.encode`，CSV 5 列，HTML 写 `ADD_DATE`/`TAGS` 的 Netscape 格式）；`preview(path) -> Result<Plan, Failure>`（只读：普通文件非符号链接 ≤4MB；按扩展名/html 内容/CSV 逗号/JSON 首字符自动选解析器；零写）；`apply(planID,planHash,confirm:true,resolutions) -> Receipt { added, merged, skipped, invalid, undoAvailable }`（confirm 检查 → 重新计算 storeFingerprint 与 planHash 一致否则 `stale-plan` → 构造新树并预编码校验后一次 `replaceForPortableApply`+`save()` → 记录内存 undo 快照；`nothing-to-apply` 不写）；`undo() -> Receipt { restored }`（仅当当前书签树指纹 == apply 后指纹，否则 `undo-conflict` 零写；恢复精确旧树并 `save()`；清 undo）；`resetForTesting()`。
- **Store 修复**：`BookmarkStore.mergeImportedTree` 的 `stamp` 复制 `tags` 并保留 `node.updatedAt ?? now`（保持 LWW）；`mergeImported` 的 leaves 复制 `tags` 与 `updatedAt ?? now`；新增 `replaceForPortableApply(_ tree: [Bookmark])`（`bookmarks = tree; rebuildURLIndex(); save()`）；`BookmarkImportService.importFromLightFormat` 读 tags/added（JSON 行 `tags` 数组/字符串、`added`；CSV 按表头映射，author 兼容旧 4 列）并设置 `Bookmark.leaf(tags:)` + `updatedAt`；`BookmarkHTMLParser` 新增 `ADD_DATE`/`LAST_MODIFIED` 解析（unix 秒，非法忽略），导出 `generateBookmarksHTML` 写 `ADD_DATE="<unix>"`。
- **桥（`AutomationServer+V0953.swift`）**：`POST /bookmarks/export {path,format?:json|csv|html,overwrite?}`；`POST /bookmarks/import/preview {path}`；`POST /bookmarks/import/apply {planID,planHash,confirm:true,resolutions?:[{index,action:"skip"|"merge"}]}`；`POST /bookmarks/import/undo {}`。既有 `POST /bookmarks/import` 语义不变；全部新端点进 `v0953EndpointCatalog`、`docs/BRIDGE.md`、`tests/targeted.json`。
- **UI**：`BookmarkPanel` Export 菜单 HTML/JSON/CSV 改走 `BookmarkPortableService.export`（`NSSavePanel` 后调用，仍用现有菜单名）；Import 菜单新增 `Portable…` 打开 `BookmarkPortableImportSheet`（`DesireSheetScaffold` 640×560：文件路径/计数、`new/duplicate/conflict/invalid` 卡、冲突列表（标题/tags 差异，行内 Picker Skip/Merge 默认 Skip）、footer `Import N`、结果回执 + `Undo` 按钮、错误码文案）；AX `bookmark.import.portable` / `.sheet` / `.conflict.toggle.<index>` / `.apply` / `.undo`。

### 1.4 状态机、真值表与错误码

状态机：`idle → previewed(planID, TTL 600s) → applied(undoAvailable) → undone`（再次 apply 重新 preview；store 变更/过期 → `stale-plan`/`plan-expired` 零写）。

| 文件条目 vs 库内 | 条件 | 分类/动作 |
|---|---|---|
| URL 不在库且文件内首次 | 合法字段 | `new`（apply 插入对应 folder 路径） |
| URL 不在库，文件内出现过 | 同 URL 后续 | `duplicate`（不写） |
| URL 在库 | title/tags/folder 全一致 | `duplicate`（不写） |
| URL 在库 | 任一差异 | `conflict`：默认 skip；resolution `merge` → 并集 tags、覆盖非空 title、保 id/folder、盖 `updatedAt` |
| 空/超长 url、title 超 500、folder 段超 255 | - | `invalid`（不写；预览展示） |
| 冲突行传 `merge` 以外 / 非冲突行传 `merge` | - | `invalid-resolution` 零写 |
| apply 时库内书签已变化（指纹/planHash 不符） | - | `stale-plan` 零写 |
| apply 无可写行（全 duplicate/skip） | - | `nothing-to-apply` 零写 |
| undo 时书签又被外部改动 | 树指纹不符 | `undo-conflict` 零写 |
| 导入后 tags | `mergeImportedTree`/`mergeImported` | tags 随树复制、不丢；`updatedAt` 保留源或 now |
| 旧导出 JSON（无 tags）/ 旧 HTML（无 ADD_DATE） | - | 兼容解析，tags=[]、added=nil（apply 后 updatedAt=now） |

错误码（桥统一 `{ok:false, code, error:"Error: <code>", message?}`）：`invalid-input`、`path-invalid`、`file-exists`、`read-failed`、`too-large`、`too-many`、`invalid-entry`、`invalid-pack`（checksum 不符）、`invalid-resolution`、`nothing-to-apply`、`confirm-required`、`plan-not-found`、`plan-expired`、`stale-plan`、`undo-unavailable`、`undo-conflict`、`write-failed`。

### 1.5 UI 线框（文字）

```
书签面板 Import 菜单                  书签可移植导入 Sheet（640×560）
┌───────────────────────────┐        ┌─────────────────────────────────────────────┐
│ Safari / Chrome / Firefox │        │  Import Bookmarks                    [Close]│
│ HTML File… / JSON File…   │        │  bookmarks.desire.json · 128 items          │
│ CSV File…                 │        │  ┌ New 80 · Duplicate 40 · Conflict 8 · Invalid 0 ┐│
│ Portable…          ← 新增 │        │  └────────────────────────────────────────────┘│
└───────────────────────────┘        │ Conflicts (default: Skip)                   │
                                     │  ▸ Rust Guide      https://…/rust            │
                                     │      tags: +rust +wasm  title: –            │
                                     │      [Skip ▾ / Merge]                       │
                                     │  …                                          │
                                     │  [Cancel]                    [Import 88]     │
                                     │  After apply: Imported 88 · Merged 8 [Undo] │
                                     └─────────────────────────────────────────────┘
```

### 1.6 性能与安全预算

- 预览/应用 O(N+M)（N 文件条目、M 现有书签）；10k 条目哈希/分类目标 <300ms；文件上限 4MB/20000 条；只读预览零写、不联网。
- 安全：不执行任何 HTML/JS（仅属性解析）；URL 不做网络请求；写文件/替换前构造并校验新树（失败零写）；`NSSavePanel`/桥路径拒绝符号链接目标（防写穿）；大字段截断/上限；undo 快照仅内存（重启 `undo-unavailable`，与 B-25 一致）。
- 隐私：导出只含用户自己的书签字段；不带来源 ID/设备信息；预览行截断显示 ≤160 字符 URL/标题。

### 1.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `BookmarkPortableCore.swift`（Pack/checksum/parse JSON/CSV/HTML/plan/applyPlan/folder 重建/并集 tags）；进 `tests/run.sh` SOURCES + `tests/main.swift` `testV0953Core` 分节 | harness：checksum 篡改拒绝；legacy JSON/CSV 兼容；tags/added 往返；分类真值表（new/duplicate/conflict/invalid、within-file）；merge 并集/保 id/保 folder；HTML 导出含 `ADD_DATE`/TAGS 且解析往返；`mergeImportedTree`/`mergeImported` tags 复制；坏输入/超限 |
| Service | `BookmarkPortableService` + Store `replaceForPortableApply`/fingerprint；`BookmarkImportService`/`BookmarkHTMLParser` 升级 | 单测/桥 E2E：export 3 格式（JSON/CSV/HTML）→ preview → 冲突 merge → apply → undo 精确恢复；stale-plan/undo-conflict/confirm-required 零写 |
| UI/桥 | BookmarkPanel 菜单、`BookmarkPortableImportSheet`（Scaffold）、桥 4 端点（V0953 扩展）、三语/AX/快照 | 新增 `tests/v0953-e2e.py --only bookmark-portable` 并登记 area `bookmark-portable`（≥14 checks：导出三格式字段、preview 分类、merge apply、undo、拒绝、桥错误码、离屏快照 `bookmarkportable`）；`check-routes` 通过（V0953 epDict 文档+dispatch）；`check-sheet-scaffold` 不退 |
| 回归 | 书签既有路径 | `bookmark-dedupe`、`backup`（种子 8 域与导入）、`tests/main.swift:9698` HTML parser、`BookmarkImportDedupeSheet` 行为不变、同步/墓碑不变 |

**依赖与批次**：Core（批 1）→ Service/Store/解析器/桥（批 2）→ UI/E2E（批 3）。不依赖其它七项。

### 1.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 合并 tags 改变既有书签 `updatedAt` 触发同步覆盖其他设备标签 | merge 只并集/保留既有 id，新 `updatedAt` 让 LWW 把并集推出去而非丢数据；无 merge 的行完全不写；E2E 校验 skip 行 untouched |
| folder 重建路径与现有折叠/特殊字符不一致 | folder 段 trim/去空/长度限制；与 legacy `importFromLightFormat` 的 `"/"` 切分语义一致；harness 覆盖多级/空段 |
| 旧导出 JSON/CSV 回导回归 | 解析器双兼容（旧 4 列/旧对象）；回归 `backup-e2e`/HTML parser；导出字段只增不减 |
| 大文件/恶意 HTML 卡顿 | 4MB/20000 条上限、解析线性扫描、无 JS 执行；超限直接拒绝 |
| 写文件覆盖用户文件 | 默认 `file-exists` 拒绝，`overwrite:true` 才覆盖；拒绝符号链接；原子写（先构造成功再写） |

---

## 2. ② Agent 基础 A-24：记忆 JSON 备份导出/导入统一与预览流纳管（M，P0 旗舰）

### 2.1 用户场景

用户换 Mac 或重置记忆前，想把 Agent 记忆导出成可长期保存的 JSON 备份，再在新机器导入：现在「导出」只有 Markdown（画像/摘要带不回来，且导入只解析 `###` 事实节），桥的 `exportJSON()` 导出对象格式，而 `importFacts(fromJSON:)` 只吃顶层数组、还丢 `pinned/source`，导入预览 Sheet 的文件选择器甚至不认 `.json`，导出的 JSON 根本走不通安全预览/撤销流程。用户希望：导出 `desire-memory/1` JSON 备份（事实白名单含 pinned/category/scope/source/createdAt + 画像），导入时用同一个预览 Sheet 选择 `.json`（或粘贴 JSON/`path`），看到熟悉的 new/duplicate/needsReview/invalidScope 分类与容量 X/200，确认后写入并同样支持一步 undo；`importFacts(fromJSON:)` 也能正确解析两种形态。

### 2.2 现状依据（2026-12-25 `49276f39` 复核）

- **EXISTS** 记忆模型：`MemoryModels.swift:4-13` `UserProfile`；`:17-44` `MemoryFact`（`content/category/pinned/scope/source/usage*/profileID/origin/sourceConversationID`）；`:221-229` `MemoryArchive {profile, facts, summaries, …}`；`MemoryImport.swift:21-66` `MemoryImport.parse` 只解析 `### 事实/偏好/习惯/纠正` 节（`## 画像`/`## 会话摘要` 跳过）；`MemoryKB.swift:38-99` `render` 写画像/事实/摘要。
- **EXISTS** A-16 导入预览/容量/undo：`MemoryImportPreviewService.swift:80-150` `preview(markdown:path:profileID:)`（只接受 Markdown 文本或文件，`MemoryImport.parse` 于 `:95,131`）、`:155-220` `apply`（planID/planHash/confirm/selectedIndices/stale-plan）、`:222-236` `undo`；`MemoryImportPlanCore.swift:33-51` `Failure` 码集合、`:419-486` `planHash`/`makePlan`、`:491-523` 选择校验、`:557-600` undo 资格；`AgentMemoryStore.swift:702-780` `applyImport`（origin=import、不淘汰、一次 save、undo 记录于本地键 `memory.importUndo` `MemoryImportPlanCore.swift:39`）、`:787-820` `undoImport`。
- **MISSING / 形态不一致**：`AgentMemoryStore.swift:633-650` `exportJSON()` 产出对象 `{profile:{name,language,style,customInstructions}, facts:[{content,category,pinned,scope,createdAt}], exportedAt}`；`:652-668` `importFacts(fromJSON:)` 期望顶层 `[[String:Any]]` 数组、只读 `content/category/scope`（忽略 pinned/createdAt/source，喂入 `exportJSON()` 输出静默返回 0）；**无调用方**（全仓 grep 仅定义）。`AutomationServer+AgentData.swift:960-965` `exportMemory()` 把该 JSON 写文件；`AutomationServer.swift:8935-8943` `/memory/export` 路由（POST/GET 写文件、GET `format=markdown` 返回 markdown）。`MemoryImportPreviewSheet.swift:459-467` `chooseFile` 只允许 `[.plainText, .utf8PlainText]`；Sheet 副标题/输入区只写 Markdown（`:90-110`）。`AutomationServer+MemoryImport.swift:143-166` preview 桥只读 `markdown?/path?`；`AutomationServer.swift:900-902` 端点文档。
- **MISSING** JSON 备份可读/可迁移 schema 与 `MemoryPortableCore`；UI 导出 JSON 入口（`AgentMemoryView.swift:174-179,215-227` 仅 Markdown 导出）；JSON 预览归入同一 Sheet/桥。

### 2.3 设计契约

- **Core（`MemoryPortableCore.swift`，Foundation-only，进 harness）**：
  - `schema = "desire-memory/1"`；`Pack { schema, exportedAt, appVersion, count, profile: ProfileDTO, facts: [FactDTO], checksum }`；`ProfileDTO { name, language, style, customInstructions }`；`FactDTO { content, category, pinned, scope, source?, createdAt? }`（白名单；不导出 usage*/origin/sourceConversationID/profileID/updatedAt/id）；`checksum = sha256(canonical(sortedKeys of {profile, facts}))`。
  - `makePack(profile:facts:appVersion:now:) -> Result<Pack, Failure>`：过滤空 content、截断/拒绝 >2000 字符（拒绝该条并计数 `dropped`）、facts ≤500、字节 ≤1MB；`encode`（pretty+sortedKeys、ISO8601 带毫秒可选）。
  - `parse(data:now:) -> Result<ParsedExport, Failure>`：① schema 为 `desire-memory/1`：校验 checksum（不符 `invalid-pack`）、profile 解码、facts 校验（缺 content 跳过并 warning、超 2000 字跳过、>500 → `too-large`）；② `format=legacy-object`：对象含 `facts` 数组（`profile` 可选读，`exportedAt` 忽略）；③ `format=legacy-array`：顶层数组；检查字节 ≤1MB；输出 `ParsedExport { format, schema?, profile: ProfileDTO?, facts: [MemoryImport.ParsedFact], warnings, dropped, bytes }`（category 缺省 `fact`、scope 缺省 `global`、pinned 缺省 false、source trim 空→nil）。
  - `MemoryImportPlanCore.Failure` 新增 `.invalidJSON = "invalid-json"`、`.unsupportedSchema = "unsupported-schema"`（不影响既有码）。
- **Store**：`AgentMemoryStore.exportJSON()` 改为经 `MemoryPortableCore.makePack(profile: profileSnapshot, facts: factsSnapshot…)` 输出 `desire-memory/1` 字符串（保留 `profile/facts/exportedAt` 键供旧读取；`facts` 字段名不变）；`importFacts(fromJSON:)` 改为 `MemoryPortableCore.parse` → 对每个 fact 调 `addFact(content:category:scope:origin:"import")` 并写 `pinned/source`（新增私有 helper 或 `addFact` 后回写；重复由 `addFact` 既有近重复跳过），返回新增条数；接受对象与数组。`pendingImportContext`/`applyImport`/`undoImport` 不改（`MemoryImport.ParsedFact` 为已有类型）。
- **Service**：`MemoryImportPreviewService.preview(markdown: String?, path: String?, json: String? = nil, profileID: UUID?)`（四个重载参数保持旧调用兼容；三选一互斥，`invalid-input`）：`json` 非 nil → `MemoryPortableCore.parse(Data(json.utf8))`；`path` 分支：读文件（原有符号链接/普通文件/大小检查 ≤1MB），若扩展名 `.json` 或内容首个非空白字符为 `{`/`[` → JSON parse，否则 Markdown `MemoryImport.parse`；`markdown` 分支保持 Markdown；`emptyFacts` 若事实为空；`Plan.sourceName`/`sourceBytes` 沿用；Plan 结构不变（复用 `makePlan`），不需要新分类；Service 增加 `lastPreviewFormat` 或把 `sourceFormat` 放入返回（用 `Plan` 不变，新增 `func previewFormat(for planID:) -> String?` 或在 Sheet 记录——桥响应新增 `sourceFormat` 由 Service 新增字段 `planFormats[UUID: String]`），`discard/clearPlans` 同步清理；`apply/undo` 完全不变。
- **UI**：`AgentMemoryView` 工具栏 Export… 改为 `Menu`：`Export Markdown…`（现有 `exportKnowledgeBase()`）、`Export JSON Backup…`（写 `StorageRoot.requiredDownloadsDirectory/Desire-记忆备份-yyyyMMdd-HHmm.json`，用 `memory.exportJSON()`）；button label 仍 `Export…` + `Menu`；AX `memory.export.open`。`MemoryImportPreviewSheet`：Choose File 允许 `[.plainText, .utf8PlainText, .json, .data]`（`.json` 用 `UniformTypeIdentifiers` import；Sheet 已 import）；输入区文案「Markdown or JSON backup exported from Desire memory, up to 1 MB and 500 facts.」；「Paste Markdown」文案改「Paste Text or JSON」（`loadPreview` 自动判形状，需 Service 对 `markdown:` 分支也做自动检测？——`markdown` 分支保持 Markdown 以不改语义，粘贴 JSON 走新 `json:` 参数：`loadPreview` 里若首非空白为 `{`/`[` 调 `preview(json:)` 否则 `preview(markdown:)`）；预览顶部显示来源格式 chip（`JSON backup` / `Legacy JSON` / `Markdown`）与只读画像摘要（昵称/语言/语气/自定义指令非空时一行，注明「Profile is shown for reference and is not imported」）；错误码文案补 `invalid-json`/`unsupported-schema`/`invalid-pack`。`loadInitialIfNeeded` 支持初始 `initialPath` `.json`。
- **桥（`AutomationServer.swift` 既有路由 + `AutomationServer+MemoryImport.swift` 扩展）**：`POST /memory/import/preview` 新增 `json?:string`（与 markdown/path 互斥；多给 `invalid-input`）；响应新增 `sourceFormat`（`json-v1|legacy-object|legacy-array|markdown`）与 `schema?`（`desire-memory/1`）；`GET /memory/export?format=json&inline=1` → `{ok:true, format:"json", schema:"desire-memory/1", json, bytes, count}`（不写文件；`inline` 不传时保持既有写文件行为；`format=markdown` 不变）；`POST /memory/export` 保持写文件（文件内容为新 `desire-memory/1`）；`POST /memory/import/apply|undo` 不变。更新 `ep(...)` 文档与 `docs/BRIDGE.md`。
- **错误码**：复用 `MemoryImportPlanCore.Failure` 全部码 + 新增 `invalid-json`、`unsupported-schema`、`invalid-pack`（checksum 不符；新增到失败枚举，桥 `code`/`error:"Error: <code>"` 同格式）。UI 文案对应。

### 2.4 状态机、真值表与错误码

状态机：`idle → previewed(Plan, format, TTL 600s) → applied(undo record) → undone`；JSON/Markdown 同一状态机。

| 输入 | 识别 | 分类/结果 |
|---|---|---|
| `desire-memory/1` JSON（本版导出） | checksum 校验通过 | 进入 `makePlan`（new/duplicate exact|near/needsReview/invalidScope 不变） |
| 旧对象 `{profile, facts, exportedAt}` | `legacy-object` | 同上；pinned/category/scope/source 保留（旧导出无 source） |
| 旧顶层数组 `[{content,category,scope}]` | `legacy-array` | 同上；category 缺省 fact、scope 缺省 global、pinned false |
| Markdown 知识库 | `markdown` | 既有 `MemoryImport.parse` 行为不变 |
| JSON 语法错 | - | `invalid-json` 零写 |
| schema 非 `desire-memory/1` | - | `unsupported-schema` 零写 |
| checksum 不符 / 被篡改 | - | `invalid-pack` 零写 |
| 文件 >1MB / facts >500 | - | `too-large` 零写（文件路径在解析前；数组超 500 解析后） |
| 空事实 / 无有效内容 | - | `empty-facts` 零写 |
| 某 fact 的 scope 非法 | - | 该行进 `invalidScope`（不自动升级 global），其余照常 |
| 与既有近重复 / needsReview | - | `duplicate` / `needsReview`（不导入），`new` 才可导入 |
| 档案容量 200 已用 | 选中 > 可用 | `cap-exceeded`；可取消选择/子集 |
| apply 前后既有事实变化 | planHash/指纹不符 | `stale-plan` 零写 |
| apply 后 undo | 导入事实被改/删或档案不一致 | `undo-unavailable`/`undo-conflict` 零写；成功移除并写墓碑 |
| `importFacts(fromJSON:)` 对象/数组 | 兼容两形态 | 跳过近重复；pinned/source 保留；返回新增数（不再静默 0） |

错误码：`invalid-input`、`not-found`、`too-large`、`empty-facts`、`invalid-json`、`unsupported-schema`、`invalid-pack`、`invalid-plan`、`stale-plan`、`plan-expired`、`confirm-required`、`cap-exceeded`、`not-importable`、`empty-selection`、`undo-unavailable`、`undo-conflict`、`write-failed`。

### 2.5 UI 线框（文字）

```
记忆管理工具栏 Export… ▾（新 Menu）          导入预览 Sheet（700×600）
┌────────────────────────────────┐        ┌──────────────────────────────────────────────┐
│ Export Markdown…               │        │  Import Memory Knowledge Base         [Close]│
│ Export JSON Backup…  ← 新增    │        │  [Choose File…]  Markdown or JSON backup…   │
└────────────────────────────────┘        │  ┌ JSON backup · desire-memory/1 · 88 facts ┐│
Import…（既有按钮）                        │  │ Profile: 小明 · zh-Hans（for reference;   ││
                                          │  │           not imported）                  ││
                                          │  └────────────────────────────────────────────┘│
                                          │  New 80 · Duplicate 5 · Needs review 2 · …   │
                                          │  Capacity 112/200   [Cancel]     [Import 80] │
                                          └──────────────────────────────────────────────┘
```

### 2.6 性能与安全预算

- 解析/哈希 1MB JSON 线性；preview/plan 复用 200/500 上限；apply 一次 `save()`；无网络。
- 安全：JSON 不执行任何脚本/不解析 HTML；校验 checksum/schema；路径拒绝符号链接；`profile` 只读展示不写入，不把 `usage/sourceConversationID` 导出（避免泄露会话标识）；不写同步 tombstone 之外数据由既有 `applyImport` 管；undo 只删该次导入的 id 且写墓碑（用户预期删除）；不记录/不展示完整导入正文（预览截断 ≤160）。
- 隐私：导出文件落 Downloads（用户主动选择/桥显式 path），提示用户保管；桥响应 `inline=1` 返回 JSON 时仅本地 8799；预览不返回完整事实正文（保持 `contentPreview`）。

### 2.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `MemoryPortableCore.swift` + `MemoryImportPlanCore.Failure` 新码；SOURCES + `testV0953Core` 分节 | harness：makePack 字段白名单/校验和/超限；parse 三种形态；checksum 篡改 `invalid-pack`；未知 schema；坏 JSON；pinned/scope/source/category 保留；legacy 数组 `importFacts` 语义；空事实 |
| Store/Service | `AgentMemoryStore.exportJSON/importFacts`；`MemoryImportPreviewService.preview(json:)` 与 path 自动判型、`previewFormat`；桥 preview/export inline | E2E：导出 JSON → 校验 schema/checksum/pinned → 预览 `sourceFormat=json-v1` 分类 → apply → undo；legacy object/array 导入；Markdown 回归；错误码（篡改/坏 JSON/unknown schema/confirm/stale/cap/undo-conflict）零写 |
| UI/桥 | AgentMemoryView Export Menu、MemoryImportPreviewSheet（.json/粘贴 JSON/格式 chip/画像只读）、桥文档、三语/AX/快照 | 新 area `memory-json-backup`（放 `tests/v0953-e2e.py --only memory-json-backup`，≥14 checks；含离屏快照 `memoryimportpreview` 仍可拍——已有 fixture 复用或新 fixture）；`check-sheet-scaffold` 不退；本地化三语 |
| 回归 | A-16 全流程与技能/记忆既有 | `memory-import-preview`、`memory-scope`、`memory-profile`、`memory-provenance`、`backup`（agentMemory 域导出/导入走 `MemoryArchive` 编解码不变）；`sync` 记忆域不变 |

**依赖与批次**：Core（批 1）→ Store/Service/桥（批 2，旗舰先做）→ UI/E2E（批 3）。无跨项依赖（B-26 只共享「预览/一步 undo」模式）。

### 2.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 改动 `exportJSON` 破坏既有 JSON 消费方 | 新 schema 保留 `profile/facts/exportedAt` 同名字段；`importFacts`/`parse` 双兼容；桥 `/memory/export` 文件路径/返回字段不变；回归 `memory-import-preview-e2e`（`GET /memory/export?format=markdown`） |
| 旧对象/数组 JSON 被静默当成 Markdown 解析 | `path` 分支按扩展名/首字符自动判型；粘贴按首非空白字符；`invalid-json` 明确报错（不再返回 0 条/空事实混淆）；解析失败零写 |
| checksum 使人手改 JSON 后无法导入 | 仅 `desire-memory/1` 强制 checksum（修改后可去掉 `checksum`/降为 legacy-object 形态或用导出重生成）；错误信息明确；文档说明 |
| `importFacts` 绕过预览直接写 | 仅保留为程序 API（无 UI 调用），保留近重复跳过与上限（`addFact` 既有容量语义）；文档标注「UI 走预览流」 |
| 画像/摘要误导入/丢失 | 导出含画像、导入只读展示不写入；摘要不导出（文档写明）；后续可加显式选项 |
| 大 JSON/恶意输入 | 1MB/500/2000 字符上限、线性解析、不执行内容；路径符号链接拒绝；错误码统一 |

---

## 3. ③ 浏览器 + Agent 融合 F-24：DPP 适配器本地 Ed25519 签名导出包（M，兼 ⑪ DPP）

### 3.1 用户场景

用户自己写/改了 DPP 适配包，想分享给别人或放到静态托管：现在导出只有裸 JSON（无签名），别人用 URL 安装会被「URL 包必须带签名信封」拒绝，本地导入也显示未签名；应用内没有生成密钥/签名的入口（只有测试脚本 `dpp-sign-adapter.swift`）。用户希望应用内一键生成本机发布者密钥（存在安全存储、永不外泄），导出时可选「签名导出」，对方仅需信任你的公钥指纹即可 URL 安装/验证；Trust Sheet 能看到自己的指纹、复制公钥、旋转密钥（旧指纹可手动吊销）。

### 3.2 现状依据（2026-12-25 `49276f39` 复核）

- **EXISTS** 签名信封/验证：`DPPAdapterSigningCore.swift:10-76` 仅 `parseEnvelope`/`canonicalJSON`/`fingerprint`/`verify`/`payloadHashHex`（**无签名生成**）；`PluginPackageCore.swift:185-196` `verifySignature` 用 `Curve25519.Signing.PublicKey.isValidSignature(signature, for: SHA256 digest bytes)`；`tests/tools/dpp-sign-adapter.swift:19-45` 测试 CLII 才生成 `Curve25519.Signing.PrivateKey()` 并签 `SHA256(canonical payload)`。
- **EXISTS** 导出/导入/信任：`DPPAdapterStore.swift:647-663` `exportPackage`/`exportData` 写 `adapter.exportedCopy()` 裸 JSON（`DPPDownloadRulesEditing.swift:156-172` 剥 sourceURL/installedAt/verifiedAt/packageHash/download 遥测）；`:435-456` `importFile`、`:489-525` `prepareUpdatePayload`（签名状态 `signed-trusted/signed-untrusted/invalid-signature/malformed`）、`:563-580` `verifiedPayload`（远程必须签名且信任，本地允许未签名）；`DPPAdapterTrustStore.swift:10-72` keys/pins + `trust/revoke`；`DPPPublisherTrustSheet.swift:7-110` 信任/钉住 UI；`AutomationServer.swift:1503-1504,3991-4010` `/dpp/adapter-trust`；`:4184-4198,1534` `/dpp/adapters/export` 仅 name/path；`DPPSettingsSection.swift:606-623` 导出用 NSSavePanel（无菜单选项）。
- **MISSING** 应用内密钥存储：`AppSecrets.swift:11-54` 仅 `aiKeys/aiChecked/sync/workflowWebhookKeys`（无签名密钥）；`AppSecretsVault.swift:24-55,135-230` 无对应 getter/生成/旋转；全仓 `Curve25519` 仅 `PluginPackageCore.swift:192`（verify）与测试脚本（无 `PrivateKey` 应用代码）。
- **EXISTS** 回归锚点：`tests/dpp-adapter-signing-e2e.py`（外部 `dpp-sign-adapter` 签名/信任/固定版本）、`tests/dpp-adapter-e2e.py:173`、`tests/release-smoke.py:451`（export 响应字段）、`tests/v0948-deep-e2e.py:264-266`。

### 3.3 设计契约

- **Core（`DPPAdapterSigningCore.swift` 扩展，Foundation-only，已进 harness）**：`generateSigningKey() -> SigningKeyInfo { privateKeyBase64, publicKeyBase64, fingerprint }`（Curve25519；指纹口径 = `"sha256:"+sha256(pub raw hex)` 与现有 `fingerprint(publicKeyBase64:)` 一致）；`signDigest(payloadData: Data, privateKeyBase64: String) -> (signatureBase64: String, publicKeyBase64: String, fingerprint: String)?`（`message = SHA256(payloadData)` 32 字节；不匹配返回 nil）；`signedEnvelope(payloadObject: Any, privateKeyBase64: String) -> Data?`：payload 须 JSON 容器；canonical payload 字节 `canonicalJSON(payloadObject)`；用 `signedEnvelope(payloadData:canonicalPayloadObject:…)` 构造 `{"payload": payloadObject, "signature": …, "publicKey": …, "keyFingerprint": …}` 以 sortedKeys 输出（与 `dpp-sign-adapter.swift` 字节兼容：`parseEnvelope`→`verify` 必须 `.signed`/`.unknownKey` 而非 `.invalidSignature/.malformed`）；`verify(envelope:trustedFingerprints:)` 不变。
- **Secrets/Vault**：`AppSecrets` 新增 `var dppSigningKey: String? = nil`（Optional；`CodingKeys` 加；`init(from:)` `decodeIfPresent`；`encode` `encodeIfPresent`；`isEmpty` 纳入）；`AppSecretsVault`：`dppSigningKeySnapshot() -> String?`（内存 cache，未加载返回 nil，不触发 Keychain）；`ensureDPPSigningKey() async -> SigningKeyInfo?`（`ensureLoadedForUse()`；`isWritable` 检查；无键→`generateSigningKey()`→`commit`（写 vault 返回 false 则 nil）；返回 info；不打印私钥）；`rotateDPPSigningKey() async -> (info: SigningKeyInfo, previousFingerprint: String?)?`（读旧指纹→生成新→`commit`→返回）；`dppSigningPublicKeyInfo() async -> (publicKeyBase64, fingerprint)?`（不生成）。生成/旋转成功后调用 `DPPAdapterTrustStore.shared.trust(fingerprint:label:"This Mac")`（旧指纹不动）。
- **Store**：`DPPAdapterStore.exportSignedPackage(named:to:privateKeyBase64:) throws -> (url: URL, fingerprint: String)`；`static signedExportData(for adapter: DPPAdapter, privateKeyBase64: String) throws -> (data: Data, fingerprint: String)`：`exportedCopy()` → `JSONEncoder`（sortedKeys/prettyPrinted/withoutEscapingSlashes）→ JSON 对象 → `DPPAdapterSigningCore.signedEnvelope` → 写 `destination ?? defaultExportURL`（默认文件名 `name.json` 不变，内容为信封；`atomic`）；`exportData(for:)` 未签名保持原样。`importFile`/`installFromURL`/`prepareUpdatePayload`/`enforcePin` 不改；本地导入签名信封时既有 `verifiedPayload` 已按 `.signed/.unknownKey` 解包（`invalidSignature` 拒绝、`malformed` 拒绝）。
- **UI**：`DPPSettingsSection`：适配器行导出按钮改为 `Menu`（系统 `Menu` + `HoverIcon` 样式沿用现有 `settings export`）：
  - `Export JSON (Unsigned)…` → `exportAdapter(adapter)` 原逻辑；
  - `Export Signed Package…` → `Task { @MainActor in if let info = await AppSecretsVault.shared.ensureDPPSigningKey() … }` → savePanel → `adapters.exportSignedPackage` → 成功提示/错误 `exportError`（`signing-key-missing` 不会发生因 ensure 生成；vault 不可写错误文案）；
  - `DPPPublisherTrustSheet` 顶部新增 `My Signing Key` `DesireSectionCard`：`@State signingInfo: (publicKeyBase64, fingerprint)?`（onAppear 通过 `await AppSecretsVault.shared.dppSigningPublicKeyInfo()` 获取，不生成）；未生成显示 `No signing key on this Mac` + `Create Key` 按钮；已生成显示指纹（可选中复制）、`Copy Public Key`、`Copy Fingerprint`、`Rotate Key…`（`NSAlert` 确认：旧指纹仍信任、新指纹自动本机信任；调用 rotate → 刷新）；`Trusted Publisher Keys` 列表不变（`This Mac` 标签记录可 Revoke）。
- **桥（`AutomationServer+V0953.swift`）**：`POST /dpp/adapters/export` 兼容扩展 `signed?:bool`（默认 false）：true 时若 `dppSigningKeySnapshot` 无键且未加载/vault 不可写 → `{ok:false, code:"signing-key-missing", error:"Error: signing-key-missing"}`；否则调用 `signedExportData` 写 path（无 path → defaultExportURL）返回 `{ok:true, name, path, bytes, sha256?, signed:true, fingerprint, keyFingerprint, publicKeyBase64}`（未签名保持旧字段 `{ok,name,path,bytes}`）；`GET /dpp/signing-key` → `{ok, exists, fingerprint?, publicKeyBase64?, trustedSelf}`（不读私钥明文；`exists` 用 vault snapshot，不触发 Keychain 读取——若尚未 preload 且 cache 为空，`exists` 可能 false；为准确：`ensureLoadedForUse()` 仅当桥显式 GET 时调用并返回 `loaded` 状态，文档说明会读 vault 一次）；`POST /dpp/signing-key {action:"ensure"|"rotate", confirm?:bool}`（rotate 缺 confirm → `confirm-required`）→ `{ok, action, fingerprint, publicKeyBase64, previousFingerprint?}`；`POST /dpp/adapter-trust` 不变。`ep(...)`/`v0953EndpointCatalog`/`docs/BRIDGE.md` 同步。
- **错误码**：`invalid-input`、`signing-key-missing`、`confirm-required`、`write-failed`、`vault-unavailable`；签名包导入沿既有 `unsignedRemote/invalidSignature/untrustedKey/versionPinned/needsConfirmation/checksumMismatch`。

### 3.4 状态机、真值表与错误码

状态机（本机密钥）：`absent → active(fingerprint F1, trusted This Mac)`；`active → rotating → active(F2, trust F2 + 保留 F1)`；无 `revoked` 本地状态（吊销在 Trust Store 单独操作；吊销后仍可导出但对方未信任则 `unknownKey`）。

| 场景 | 输入/状态 | 结果 |
|---|---|---|
| `GET /dpp/signing-key` 未生成 | vault 无 `dppSigningKey` | `{exists:false, trustedSelf:false}`，不生成 |
| `POST /dpp/signing-key ensure` | 无键 | 生成 Ed25519、写 vault、Trust Store `This Mac`；返回指纹/公钥（无私钥） |
| `POST /dpp/signing-key ensure` | 已有键 | 幂等返回当前指纹/公钥，不重写 |
| `POST rotate confirm:false` | - | `confirm-required` 零改 |
| `POST rotate confirm:true` | 有旧键 | 新键写 vault；旧指纹信任保留；返回 `previousFingerprint` |
| `export signed:true` 无键 | 未 ensure | `signing-key-missing` 零写 |
| `export signed:true` 有键 | exportedCopy 清理后签 SHA256(payload) | 写标准信封；`parseEnvelope`+`verify(trusted:{self})` = `.signed(self)`；未信任机器=`.unknownKey(self)`；篡改 payload=`invalidSignature` |
| `export signed:false`/缺省 | - | 旧裸 JSON 字节/响应不变 |
| 远程安装该签名包 | 对方信任指纹 | 正常安装（新包默认禁用）；未信任 `untrustedKey`；篡改 `invalidSignature` |
| 本地导入该签名包 | - | `verifiedPayload` 解包（`.signed`/`.unknownKey` 通过，`invalidSignature`/`malformed` 拒绝） |
| 私钥可见性 | 任何桥/日志/备份/导出 | 只存在 `AppSecrets` vault；`bridgeState`/`export`/`signing-key` 响应不含私钥字段；备份域 `settings`/`agentPrefs` 不读 AppSecrets |

错误码：`invalid-input`、`signing-key-missing`、`confirm-required`、`vault-unavailable`、`write-failed`；导入仍 `unsignedRemote/invalidSignature/untrustedKey/versionPinned/needsConfirmation/checksumMismatch`。

### 3.5 UI 线框（文字）

```
DPP 设置 · 适配器行                    Publisher Trust & Version Pins（680×640）
┌────────────────────────────────┐    ┌──────────────────────────────────────────────┐
│ juejin           [↻][↑▾][⏱][…] │    │ My Signing Key                               │
│                          ↑ Menu │    │  sha256:9f12…  [Copy Fingerprint] [Copy Key] │
│  ├ Export JSON (Unsigned)…      │    │  [Rotate Key…]                               │
│  └ Export Signed Package…       │    │  (未生成: [Create Key])                      │
└────────────────────────────────┘    │ Trusted Publisher Keys                       │
                                      │  This Mac · sha256:9f12…           [Revoke] │
                                      │  WomenQiang · sha256:ab…           [Revoke] │
                                      └──────────────────────────────────────────────┘
```

### 3.6 性能与安全预算

- 签名/验证 Ed25519 μs 级；vault 读写仅显式操作触发一次 Keychain 读/写；不启动预读签名密钥；生成/旋转只写一条 vault（与现有 `commit` 同一合并条目）。
- 安全：私钥仅 `AppSecrets.dppSigningKey`（Keychain 条目 `app-secrets-v1` 或封闭模式 `FileKeychain`）；不在日志/错误/桥响应/导出包/备份/同步出现（E2E 哨兵字符串扫描响应与包体）；`signedExportData` 复用 `exportedCopy()` 不导出本机路径/遥测；未签名导出保持旧行为不倒退；不改变远程安装信任要求（仍必须 trusted）。
- 兼容：`AppSecrets` 旧 vault 缺 `dppSigningKey` 解码 nil（`decodeIfPresent`），不破坏已有密钥读取；`export` 旧字段不变。

### 3.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `DPPAdapterSigningCore` 新增 generate/sign/envelope；harness `testV0953Core` | harness：生成公钥/指纹匹配；`signedEnvelope` → `parseEnvelope` → `verify` `.signed`（信任）/`.unknownKey`（未信任）；改 payload `invalidSignature`；base64 坏/公钥坏 nil；与 `dpp-sign-adapter.swift` 相同输入互验；旧 `verify` 测试全过 |
| Store/Vault | `AppSecrets.dppSigningKey` + `AppSecretsVault` 3 函数 + Trust 自动信任 + `DPPAdapterStore.exportSignedPackage` | E2E：`ensure` 幂等/旋转旧指纹保留/私钥不进桥/磁盘哨兵；导出信封文件用外部 `verify` 等价检查；`importFile` 接受；`prepareUpdatePayload`/URL 安装信任语义不变 |
| UI/桥 | DPPSettingsSection 导出菜单、DPPPublisherTrustSheet My Signing Key、桥 export signed / signing-key / trust | 新 area `dpp-signed-export`（`tests/v0953-e2e.py --only dpp-signed-export`，≥12 checks：ensure 生成、指纹一致、签名导出生效、signed-trusted 校验、篡改拒绝、旋转、私钥哨兵、UI 字段/快照）；三语/AX；`check-conventions` 通过 |
| 回归 | DPP 签名/信任/预检/导出 | `dpp-adapter-signing`、`dpp-adapter`、`dpp-adapter-history-diff`、`dpp-adapter-update-prefs`、`dpp-adapter-checkup`、`release-smoke`（export 无 signed 字段保持）；`backup` 不受影响 |

**依赖与批次**：Core（批 1）→ Vault/Store/桥（批 2）→ UI/E2E（批 3）。不依赖其它七项。

### 3.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 私钥泄露（日志/桥/备份/导出） | 仅存 vault；响应白名单字段；E2E 哨兵扫描；`AppSecrets` 不进 Backup/Sync（既有边界）；代码审查新增输出点 |
| 旧 vault 解码失败/丢密钥 | `Optional + decodeIfPresent/encodeIfPresent`；harness 旧 vault JSON 解码往返；`AppSecrets.isEmpty` 更新不影响 `aiKeys/sync/workflowWebhookKeys` |
| Keychain 授权窗/无权限导致导出挂起 | 仅显式导出/GET signing-key 时 `ensureLoadedForUse()`（后台任务读，不阻塞主线程）；vault 不可写/失败返回 `vault-unavailable`/nil；不自动生成于启动 |
| 签名信封与既有校验不兼容 | 复用与 `dpp-sign-adapter.swift` 完全一致的口径（canonical sortedKeys、SHA256 digest 签名、keyFingerprint 格式）；harness 互验 + 既有 `dpp-adapter-signing` 回归 |
| 旋转后旧包验证失败 | 旧指纹保留信任；用户可手动 Revoke；UI 明示「新指纹已本机信任、旧指纹保留」 |
| 本地未签名导入语义被误改 | `verifiedPayload`/`importFile` 不改；`signed:false` 字节级不变；回归 `dpp-adapter-e2e`/`release-smoke` |

---

## 4. ④ 自动化 W-25：定时任务配置 JSON 往返补全与迁移包触发恢复（M）

### 4.1 用户场景

用户要把定时任务迁到另一台 Mac 或在重装前备份：现在「Export Tasks…」导出的 JSON 缺时区、事件触发、Context Pack、重试上限、内置类型、命令模板，导入也不看 `isEnabled`、丢失 `jobTemplate`，而「Automation Pack」虽然导出保留了 deeplink 触发，导入应用时却把它丢掉——迁过去后触发器和时区全没了。用户希望：任务 JSON 导出/导入完整保留上述配置（秘密触发动机/本机路径仍按 pack 规则脱敏/不迁移），旧导出文件仍能导入；迁移包导入恢复 deeplink 触发并立即生效。

### 4.2 现状依据（2026-12-25 `49276f39` 复核）

- **PARTIAL** 任务 JSON 往返：`AgentScheduler.swift:667-691` `exportJSON()` 仅 name/prompt/isEnabled/recurrence/chainTo/dependsOn/jobTemplate/dailyTokenBudget/deferQuiet（**缺** `timeZone`(`:81`)、`trigger`(`:76`)、`contextPackIDs`(`:74`)、`retryLimit`(`:63`)、`builtin`(`:41`)）；`:694-750` `importJSON` 只读 name/prompt/recurrence/dailyTokenBudget/chainTo/dependsOn/deferQuiet（**忽略导出里的 `isEnabled` 与 `jobTemplate`**），调用 `add()`（`:737`，`:365-395` 强制 `isEnabled: true` 于 `:379`），通过 `setChain/setDependencies` 逐条写（DAG 引用不存在时返回错误忽略）；`:301-307` `setTrigger` 会 `TaskTriggerCenter.shared.reload()`，但 `restoreTasks`（`:310-320`）不 reload。
- **PARTIAL** 迁移包：`AutomationPackCore.swift:48-68` `TaskEntry` 含 timeZone/dependsOn/trigger/retryLimit/dailyTokenBudget/jobTemplate/builtin/redacted；`:106-133` `sanitize(task:)` 导出 `.deeplink` 触发（folder/feed/webhook 标 redacted）；`AutomationPackService.swift:96-118` `apply` 构造 `ScheduledTask` **未传 `trigger`**（`entry.trigger` 被丢弃），`:122` `restoreTasks(old + createdTasks)` 后无 `TaskTriggerCenter.shared.reload()`。
- **EXISTS** 触发/内置语义：`AgentScheduler.swift:93-142` `TaskTrigger`（deeplink/folder/feed/webhook + keywords/conditions/token/secret/rotation）；`:784-830` `addBuiltin` 白名单 `weeklyReport/dailyBrief/promotionMentionScan/operationsLoop/bookmarkLinkCheck` + workflow/dataset kind；`AgentScheduler.swift:1391-1395` `setContextPacks`；`ContextPackStore.swift:14-18,37-55` packs/packs(for:)/create。
- **EXISTS** UI/桥/测试：`AgentTasksView.swift:104-105,499-518,564-565` Export/Import 菜单与 `NSOpenPanel/NSSavePanel`；`AutomationServer.swift:496-497,6930-6939` `/agent/tasks/export|import`；`tests/automation-pack-e2e.py:45-90`、`tests/backup-e2e.py:107-151`（v1 `{tasks:[{name,prompt,everyMinutes}]}` 导入回归）。

### 4.3 设计契约

- **Core（`TaskPortableCore.swift`，Foundation-only，进 harness，不依赖 AgentScheduler 类型）**：
  - `schema = "desire-tasks/2"`；`TaskRow`（字段见 §0.3 W-25）；`TriggerRow { kind ("deeplink"), value, debounceSeconds?, minIntervalSeconds?, keywords?, keywordMode?, excludeKeywords?, requireTimestamp? }`；`RecurrenceRow { kind, minutes?, hour?, minute?, weekday?, day?, at? }`；`Pack { schema, exportedAt, appVersion, tasks: [TaskRow] }`；`maxTasks=200`、`maxBytes=1_000_000`、`maxPromptBytes=65_536`、`maxNameChars=120`。
  - `encode(pack) -> Data?`（sortedKeys；ISO8601 日期）；`decode(_ data:) -> Result<Decoded, Failure>`：接受 `schema=="desire-tasks/2"` 或 legacy 无 schema `{"tasks":[…]}`（也兼容 `schema` 字段缺失/`desire-tasks/1`—若出现则按 v1 解码）；返回 `[TaskRowDraft { row, issues: [String] }]`，逐行校验：name/prompt 空或超长 → `invalid-name`/`invalid-prompt`；recurrence 非法/缺 → `invalid-recurrence`；builtin 不在 allowlist → `invalid-builtin`；`isEnabled` 缺省 true；时间 `onceAt` 解析失败 → `invalid-recurrence`；整体超限 `too-large`/`too-many`/`invalid-pack`。
  - `sanitizeTrigger(kind, value, …) -> (TriggerRow?, redacted: [String])`（deeplink 保留非秘密字段；folder/feed/webhook 返回 nil + redacted 标记；deeplink value 空 → 忽略 + redacted `trigger.deeplink`）；`normalizeContextPacks(names:)`（trim/去重/≤20/名称 ≤120，空丢弃）。
- **Scheduler**：`AgentScheduler.exportJSON()`（用 `TaskPortableCore` 编码）：以 `tasks` → `TaskRow`（`contextPackIDs` 用 `ContextPackStore.shared.packs`（全量只读）按 id 找 name，找不到的记 `redacted` `contextPack:<uuid前8>` 不导出 UUID；`.deeplink` trigger 导出；`isEnabled` 原值；`builtin` 原值；其余字段全量；`appVersion` 取 Bundle）；`AgentScheduler.importPortable(_ text:) -> TaskPortableImportReceipt`（`struct { added: Int, skipped: [(name: String, reason: String)], warnings: [String] }`）：`TaskPortableCore.decode` → 逐行处理：同名（不区分大小写）已存在或本批重复 → skip `name-conflict`/`duplicate-in-batch`；`builtin` 行：`addBuiltin` 允许的 kind 构造带 builtin 的 `ScheduledTask`（isEnabled 按行；不调用 `addBuiltin` 避免二次 append，直接构造 `ScheduledTask(id:name:prompt:builtin:recurrence:isEnabled:createdAt:lastFiredAt:lastResult:... )` 参考 `addBuiltin` 的 prompt 展示与字段；workflow/dataset kind 的 builtin 不在导出 allowlist 内所以不会出现）；普通行构造 `ScheduledTask(id: UUID(), name, prompt, builtin:nil, recurrence, isEnabled: row.isEnabled, createdAt: now, lastFiredAt: now, chainTo: nil, deferInQuietHours: row.deferInQuietHours, retryLimit: row.retryLimit, dailyTokenBudget: row.dailyTokenBudget, jobTemplate: row.jobTemplate, timeZone: validIANA(row.timeZone), dependsOn: nil, contextPackIDs: resolved)`；timeZone 非法/未知 → nil + warning `invalid-timezone:<name>`；`jobTemplate` 若 `JobTemplateStore.shared.templates` 无该名 → 仍保留字符串并 warning `unknown-job-template:<name>`（字段是名称，运行前会校验——按现有行为）；`contextPacks` 按名称解析（优先 `packs(for: task profileID)` 否则全量 `ContextPackStore.shared.packs` 同名首个）→ ids，未知 warning `dropped-context-pack:<name>`；`trigger` deeplink → `TaskTrigger(kind:.deeplink, value:…, …)`（不覆盖已有同名任务，因为是新任务）；batch 插入：`let old = tasks; tasks = old + created`（经 `restoreTasks(old + created)` 一次 save + 一次配置历史捕获；`restoreTasks` 内部 `configCaptureSuppressed` 逻辑保持）；引用解析：对新建任务（以及其引用到新建任务）`chainTo/dependsOn` 目标须存在于最终任务集（排除自身），否则清空并 warning `dropped-reference:<name>→<target>`，然后用 `TaskDAGCore` 校验全图（保存前；若环 → 清空该批所有新建任务的 chainTo/dependsOn 或拒绝整批 `dag-invalid` 零写——默认拒绝整批零写，错误作为 `Failure` 返回？设计：`importPortable` 返回 `Result<TaskPortableImportReceipt, TaskPortableCore.Failure>`，`dag-invalid` 整批零写）；任何 deque 有 deeplink trigger → `TaskTriggerCenter.shared.reload()`。`importJSON(_ text:)` 保留签名：调用 `importPortable`，成功返回 `(added, skipped.map(\.name))`（旧测试/调用兼容）；更新 `AgentScheduler.update` 的字段（不变）。
- **迁移包修复**：`AutomationPackService.apply` 构造 `ScheduledTask` 时设 `trigger`：若 `entry.trigger?.kind == "deeplink"` 且 value 非空 → `TaskTrigger(kind:.deeplink, value:, debounceSeconds:, minIntervalSeconds:, keywords:, keywordMode:, excludeKeywords:, requireTimestamp:)`；`restoreTasks` 后若 `createdTasks.contains(where: { $0.trigger != nil })` → `TaskTriggerCenter.shared.reload()`；`AutomationPackCore` 的 `buildPlan`/hash/校验不变。
- **UI**：`AgentTasksView` Export Tasks…/Import Tasks… 入口与菜单保持不变；`importTasksJSON` 使用 `importPortable`，提示 `Imported N task(s)` + 跳过数（保留）+ 新增 `· K warning(s)`（无 warning 不显示）；`exportTasksJSON` 写 `exportJSON()`（v2）；按钮 help「Export task configs (timezone, triggers, packs, retries; secrets/paths redacted)…」；AX 不变。
- **桥（`AutomationServer.swift` 既有路由）**：`GET /agent/tasks/export` 返回 `{json}`（v2；字段文档更新）；`POST /agent/tasks/import {json}` 调用 `importPortable`，成功 `{ok:true, added, skipped:[names], details:[{name,reason}], warnings}`，失败 `{ok:false, code, error:"Error: <code>", message?}`（`invalid-pack/invalid-input/too-large/too-many/dag-invalid`）；`POST /automation/pack/*` 字段不变（修复触发恢复属行为修复）。
- **错误码**：`invalid-input`、`invalid-pack`、`unsupported-schema`、`too-large`、`too-many`、`invalid-recurrence`、`invalid-builtin`、`dag-invalid`；行级 skip reasons `name-conflict`/`duplicate-in-batch`/`invalid-name`/`invalid-prompt`/`invalid-recurrence`/`invalid-builtin`。

### 4.4 状态机、真值表与错误码

状态机（单行导入）：`decoded → validated → inserted(pendingDraft) → committed(restoreTasks + config capture + optional trigger reload)`；任一步整批失败零写（不 `restoreTasks`）。

| 场景 | 结果 |
|---|---|
| v2 导出不勾触发 | 行含 name/prompt/isEnabled/…/timeZone/retryLimit/contextPacks/redacted；无 token/secret |
| v2 导出 deeplink 触发 | 行 `trigger:{kind:"deeplink",value,…}`；导入恢复并 `TaskTriggerCenter.reload()` |
| v2 导出 folder/feed/webhook 触发 | 行无 `trigger`，`redacted` 含 `trigger.folder/feed/webhook`；导入后无触发（不迁移秘密/本机路径） |
| v1 `{tasks:[{name,prompt,everyMinutes}]}`（无 isEnabled） | 可导入，isEnabled=true（旧行为）；返回 added/skipped 兼容 |
| v2 `isEnabled:false` | 导入后任务禁用（保留） |
| 同名已存在 / 批内重名 | skip，`details` 记 reason；其余行照常导入 |
| builtin 不在 allowlist | skip `invalid-builtin`（整批不失败） |
| timeZone 非法 IANA | 置 nil + warning `invalid-timezone` |
| contextPacks 名称在目标机不存在 | 丢该 id + warning `dropped-context-pack:<name>` |
| chainTo/dependsOn 指向不存在任务 | 清空引用 + warning `dropped-reference`；若全图仍有环 → 整批 `dag-invalid` 零写 |
| 迁移包 pack apply 含 deeplink | 恢复 trigger 并 reload（修复） |
| 迁移包每任务默认禁用 | 不变（`isEnabled:false`，与 W-19 一致） |
| 导出→导入往返 | 同名冲突 skip；可在空任务环境完整还原（含时区/触发/重试/预算/模板/Context Pack/defer） |

错误码：`invalid-input`、`invalid-pack`、`unsupported-schema`、`too-large`、`too-many`、`invalid-recurrence`、`invalid-builtin`、`dag-invalid`、`write-failed`；行级 reasons 见上。

### 4.5 UI 线框（文字）

```
定时任务页（AgentTasksView）            导入结果提示（既有 importNote 文本扩展）
┌──────────────────────────────────┐   ┌────────────────────────────────────────────┐
│ Tasks        [Export Tasks…]     │   │ Imported 6 task(s), skipped 1 · 2 warning(s)│
│              [Import Tasks…]     │   │  skipped: Old Daily (name-conflict)         │
│              [Automation Pack…]  │   │  warnings: dropped-context-pack:Site Notes  │
└──────────────────────────────────┘   └────────────────────────────────────────────┘
导出 JSON（desire-tasks/2）片段：
{"schema":"desire-tasks/2","tasks":[{"name":"Morning","prompt":"…","isEnabled":true,
 "daily":[8,30],"timeZone":"Asia/Shanghai","retryLimit":2,"dailyTokenBudget":50000,
 "contextPacks":["Release Notes"],"trigger":{"kind":"deeplink","value":"run-morning"},
 "redacted":[]},{"name":"Webhook Job","prompt":"…","isEnabled":true,"everyMinutes":60,
 "redacted":["trigger.webhook"]}]}
```

### 4.6 性能与安全预算

- 200 任务/1MB 上限；导入 O(T²) DAG 校验（T≤200，<10ms）；单次 `restoreTasks` 一次 save，一次配置历史捕获；不写运行历史。
- 安全：导出永不含 webhook token/signingSecret/previousSigningSecret/trigger.lastSkipReason/本机绝对路径（folder）；`redacted` 明示哪些未导出；导入不导出/不导入 `targetSessionID`/profileID/containerID（本机绑定）；suspend 状态不迁移（lastFiredAt 设为 now 防止立即补跑）；链/依赖校验防环；导入只写任务配置不改调度时钟；桥输入校验 utf8/大小。

### 4.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `TaskPortableCore.swift`（schema v2/v1 解码/校验/sanitizeTrigger/limit）；SOURCES + `testV0953Core` | harness：v2 往返（全字段/时区/触发/redacted/contextPacks 名称）；v1 兼容；无效 recurrence/builtin/names；超限；校验和不需要（不过度） |
| Scheduler/Service | `exportJSON`/`importPortable`/`importJSON` 兼容；`AutomationPackService.apply` trigger 恢复 + reload；`restoreTasks` 后 reload | E2E：导出含新字段且无秘密；空库导入 v2 → 字段/时区/触发/Context Pack 恢复（`TaskTriggerCenter` 生效：`GET /agent/tasks` 或触发列表可见）；isEnabled:false 保留；同名 skip；v1 导入兼容；pack apply 后 deeplink 触发恢复；删任务后重新导入往返 |
| UI/桥 | AgentTasksView 提示/help；桥 import 响应 details/warnings；三语 | 新 area `task-portable`（`tests/v0953-e2e.py --only task-portable`，≥12 checks；含 `automation-pack` 回归）；`check-routes` 通过；本地化 |
| 回归 | 任务编辑/迁移包/备份/触发 | `task-edit`、`automation-pack`、`backup`（`/agent/tasks/import` v1 进出）、`task-dag`、`task-triggers`、`task-config-history`、`task-conditions` |

**依赖与批次**：Core（批 1）→ Scheduler/Service/桥（批 2）→ UI/E2E（批 3）。与 A-24 无直接依赖。

### 4.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 导出/导入泄密（webhook token/secret） | 白名单 DTO + 仅 deeplink + `redacted` 标记；E2E 哨兵扫描导出字符串不含 token/secret 名值；回归 `task-edit` 保留秘密 |
| v1 导入行为回归/旧测试失败 | `importJSON` 保持签名与 `(added, skipped:[String])` 返回；v1 缺 isEnabled 默认 true；`backup-e2e`/`automation-pack-e2e` 回归 |
| 导入启用意外任务/立即触发 | 不迁移 lastFiredAt（设 now）；链/依赖/环校验；isEnabled 按导出行；文档写明；`dailyTokenBudget/retryLimit` 只在既有范围校验（<=0 归 nil） |
| deeplink 触发恢复不生效（中心未 reload） | 任何创建 trigger 的导入/恢复后显式 `TaskTriggerCenter.shared.reload()`；E2E 断言触发命中 |
| 引用/DAG 破坏 | 引用目标不存在丢弃并 warning；存在环整批 `dag-invalid` 零写；harness/harness 校验 |
| Context Pack 名称歧义/跨档案 | 优先当前 profile 可见 packs，再全量；找不到丢弃 warning；导出不泄 UUID |

---

## 5. ⑤ VideoPro V-25：导出队列持久化、重启中断标记与队列管理（M）

### 5.1 用户场景

用户晚上一次排队导出多个片段/预设，第二天发现应用重启/崩溃过：队列与失败重试参数全没了，也不知道哪些导出被中断；编辑器里也没有地方查看/取消/重排队列。用户希望队列状态与重试参数重启后仍在，未完成的任务标「已中断」并可手动重新排队（不自动跑），在导出条/队列 Sheet/Jobs 详情里能查看、取消、重试、重排、清理已完成。

### 5.2 现状依据（2026-12-25 `49276f39` 复核）

- **EXISTS** 内存队列：`VideoExportQueue.swift:4-7` 注释明示「队列与重试负载只在内存（重启不保留）」；`:12-68` `Entry`；`:71-76` `Payload`（`TimelineCore.Project` + `VideoExportPreset` + destination + range）；`:78-80` `entries/tasks/payloads`；`:87-102` `enqueue`；`:104-128` `retry`（仅 failed 且未 retriedBy）；`:131-133` `cancel`；`:135-195` `startTask`（`gate` 串行）；`:198-214` `finishFailure`（取消时 `payloads.removeValue` 于 `:205`）。
- **EXISTS** 桥/状态：`VideoProCommands.swift:2532-2559` `exportqueue op list|cancel|retry`；`:796-797` state `queue/exportQueue`；`:409` action 表；`:2503-2506`、`:3016-3022` `queue:true` 入队；`VideoEditorStore.swift:4367-4369` 诊断 exportQueue；`VideoExportVerification.swift:248-340` `VideoExportAttempt.run`（临时文件→回读校验→原子落盘）、`:198-225` `VideoExportHold`（DEBUG 门闩）；`JobStore.swift:19-20,34-40` `ops.jobs` 持久化 JobRecord（无项目/预设/区间负载）。
- **MISSING** 持久化/中断标记/重排/清理：`VideoExportQueue` 无 DiskStore/UserDefaults；无 `requeue`/`clearFinished`；`JobDetailView.swift:94-150` 仅 `image-batch-edit/image-batch-watermark/office-batch/videoBatch` 分支**无 `videopro` 分支**；`JobControl.swift:7-70` 仅 image-batch-edit/watermark/office-batch/videoBatch/batchTool 路由（`videopro` 落到末尾通用/drop）；`MultiTrackEditorView.swift:1330-1478` 导出条单任务 `exportState`（失败 `VideoExportStatusView` retry），无队列入口。
- **EXISTS** 回归锚点：`tests/video-export-diagnosis-e2e.py:1-110`（队列条目/重试/取消/state exportQueue）。

### 5.3 设计契约

- **Core（`VideoExportQueueCore.swift`，Foundation-only，进 harness）**：schema 与上限见 §0.3 V-25。`PersistedEntry`/`PersistedPayload`/`PersistedFile` 全 Codable（手写 `decodeIfPresent` 可选字段）；`encode(file) -> Data?`（sortedKeys；`savedAt` ISO8601）；`decode(_ data:) -> Result<PersistedFile, Failure>`（schema 不符 `unsupported-schema`、坏 JSON `invalid-pack`、>12MB `too-large`）；`applyLoad(file:now:) -> LoadResult { entries, payloads, warnings, changed }`：过滤无效 destination/空 id；`queued/running` → `interrupted`；`retryable=false`，`errorCode="interrupted"`，`stage="load"`，`guidance="interrupted"`；`done` 保留（`progress=1`）；`failed` 保留；`cancelled` 保留；`trim`：按 entries 顺序保留最多 20（超限优先丢最旧 done/cancelled；若仍超丢最旧任意非 running）；`payloads` 仅保留被保留且状态 ∈ {queued, running→interrupted, failed, cancelled} 的条目，清理孤儿；`sanitizePayload(projectJSON:maxPayloadBytes:) -> (json: String?, omitted: Bool)`；`recordState` 枚举校验；`RetryError` 由 Queue 保留并扩展 `requeueUnavailable`（raw `"requeue-unavailable"`）。
- **Queue（`VideoExportQueue.swift`）**：
  - `loadPersisted()`：`DiskStore.loadWithBackup(PersistedFile.self, key: "video.exportQueue")`；nil/坏 → `loadWarning = "corrupt-export-queue"`（存在文件但解码失败才标；文件不存在静默）；成功 → `VideoExportQueueCore.applyLoad` → 恢复 `entries`（映射 `Entry`，补 `presetName`、`payloadOmitted`、`payloadAvailable`）；对 `payloads` 中 `projectJSON` 解码回 `TimelineCore.Project` + `VideoExportPreset` 重建 `Payload`（解码失败丢弃该 payload 标 `payloadOmitted`）；`interrupted` 条目 best-effort 删除同目录隐藏临时文件 `.<dest lastPathComponent>.<jobID prefix8>.partial[.ext]`；不启动任务；`tasks/payloads` 仅对恢复的 payload 有内存 `Payload` 但**不**自动 `startTask`（requeue 才启动）。
  - `persist()`：构造 `PersistedFile`（entries + 仅活跃状态 payload：`Payload` 编码 `TimelineCore.Project` 为 JSON 字符串 `String(data:, utf8)`；>1.5MB → nil + `payloadOmitted=true`；`preset` 拆字段存）；`DiskStore.saveWithBackup(file, key: "video.exportQueue")`（500ms 防抖；调用点：enqueue、retry、cancel、startTask 状态切换 running/cancel/finish、requeue、clearFinished、load 后如 changed 回写一次）。
  - `enqueue`：现有 + `persist()`。
  - `retry(jobID:)`：现有语义（failed 且未 retriedBy 且有 payload）不变；成功后 `persist()`；注意重启后 failed 有恢复 payload 可 retry；无 payload → `retryUnavailable`。
  - `requeue(jobID:) -> Result<UUID, RetryError>`：entry 存在且 state ∈ {interrupted, cancelled}、retriedBy==nil、内存 payload 可用（或 load 时从 payloads 恢复）；否则 `requeueUnavailable`；新 Job（`retryOf: jobID`、`traceID` 沿用）、标记原 entry `retriedBy=newJob`、内存移除原 payload、新 entry state queued（保留 attempts=1、range、destination）；`persist()`；`startTask`。若目标文件已存在 → 让 `VideoExportAttempt` 按既有 `output-conflict` 失败（不预判覆盖；不删目标）。
  - `clearFinished() -> Int`：移除 `done/cancelled` 条目及 payload；`persist()`；返回移除数。
  - `cancel(_ job:)`：可取消 queued/running（现状）；interrupted 无任务可取消忽略；取消时**保留**内存 payload 直到终态写盘（修改 `:205` 取消即移除 payload 的行为：`cancelled` 保留 payload 以支持 requeue，除非超限/内存清理策略——内存最多保留最近 N 个 payload（如 10），超出最旧丢弃；简单：保留到 clearFinished 或 trim）。
  - `bridgeJSON`：新增 `presetName: String`、`payloadAvailable: Bool`、`requeueable: Bool`（state interrupted/cancelled 且 payloadAvailable 且 retriedBy==nil）、`payloadOmitted: Bool`。
- **Job 集成**：`JobControl.cancel(_:)`：`if job.source == "videopro"`：若 entry 存在且 state queued/running → `VideoExportQueue.shared.cancel(id)` 返回成功消息；否则失败提示（用 `JobStore.shared.job(id:)` 校验状态）。`JobDetailView`：`if job.source == "videopro"` 显示 `VideoExportJobSummaryView(job: job, entry: VideoExportQueue.shared.entries.first { $0.id == job.id })`（`@ObservedObject queue`）：title/destination/verified/range/preset/state/errorCode/guidance + 按钮 Cancel/Retry/Requeue/Show in Finder（done 且文件存在）；缺 entry（旧 JobRecord，来自 v0.9.52 前）显示通用字段 + 提示。
- **UI**：`MultiTrackEditorView.exportRow`：在导出按钮附近加 `Queue (N)…` `HoverIcon`/按钮（N=entries.count，>0 高亮）；`.sheet(isPresented: $showExportQueue)` 打开 `VideoExportQueueSheet`（`@ObservedObject private var queue = VideoExportQueue.shared`）：`DesireSheetScaffold` 760×520；列表按 entries 顺序（运行/排队在上，终态在后或保持原顺序？设计：保持 enqueue 顺序，顶部统计）；每行：state 徽标（Queued/Running/Interrupted/Failed/Done/Cancelled + 颜色）、title、preset、destination（截断中段）、progress/errorCode/guidance、attempts、range；行内按钮（条件显示）：Cancel（queued/running）、Retry（failed）、Requeue（interrupted/cancelled 且 requeueable）、Show in Finder（done 且存在文件）；顶部 `Clear Finished`（有终态时可用，确认？无破坏文件只清记录——直接执行，可在回执显示计数）；空态；`loadWarning` 提示条；AX `video.exportQueue.open` / `.sheet` / `.row.<job>` / `.cancel` / `.retry` / `.requeue` / `.clearFinished`。
- **桥（`AutomationServer+V0953.swift` 路由到 VideoPro）**：`POST /video/edit {"action":"exportqueue","op":"requeue","job":uuid}` → `{ok:true, job:newID, retryOf:oldID, destination}` / `{ok:false, code, error}`；`op:"clear-finished"` → `{ok:true, removed}`；`op:"list"` 行新增字段；`op:"cancel"` 对 interrupted/cancelled 返回 `{ok:false, code:"cancel-unavailable"}`；`op:"retry"` 不变（failed）；`/video/state exportQueue` 自动带新字段；`GET /state` 无变化。
- **错误码**：`invalid-job`、`job-not-found`、`retry-unavailable`、`requeue-unavailable`、`cancel-unavailable`、`invalid-input`、`corrupt-export-queue`（loadWarning）。

### 5.4 状态机、真值表与错误码

状态机：`queued → running → done | failed | cancelled`；启动加载：`queued/running → interrupted`；`failed →(retry)→ queued(new job, retriedBy)`；`interrupted|cancelled →(requeue)→ queued(new job, retriedBy)`；`done|cancelled →(clearFinished)→ removed`（仅记录，不删文件）。

| 场景 | 结果 |
|---|---|
| 入队 2 个，退出前未跑 | 磁盘 `video.exportQueue.json` 含 2 entries + payload；重启后均 `interrupted`、不自动跑 |
| 重启后 `requeue` | 新 Job `retryOf` 原 job；串行执行；原 entry `retriedBy` 记录；原 entry 不再 requeueable |
| `failed` 重启后 | 保留 failed + payload；`retry` 仍可用（新 Job `retryOf`）；不可 `requeue`（`requeue-unavailable`） |
| 工程 >1.5MB | payload 不落盘，`payloadOmitted=true`、`payloadAvailable=false`；重启后 interrupted 但 `requeue-unavailable`（打开工程重新导出） |
| 超过 20 条 | trim 丢最旧 done/cancelled；不丢 running/interrupted/failed |
| 文件损坏 | `loadWithBackup` 回退 `.bak`；都坏 → 空队列 + `loadWarning="corrupt-export-queue"`；桥/UI 显示 |
| `clear-finished` | 移除 done/cancelled 记录；产物文件与 JobStore 记录不动 |
| Jobs 详情取消 videopro | 路由到队列 cancel；终态提示不可取消 |
| 取消运行中 | 既有临时文件清理/目标不产生；entry `cancelled` 保留 payload（可 requeue） |
| 重启后重排目标已存在 | `VideoExportAttempt` 报 `output-conflict`，entry `failed`，不覆盖既有文件 |

### 5.5 UI 线框（文字）

```
MultiTrackEditorView 导出条               Export Queue Sheet（760×520）
┌─────────────────────────────────┐     ┌──────────────────────────────────────────────────┐
│ [Preset ▾] [Export Timeline] [Queue (2)…]│ Export Queue                          [Close]│
└─────────────────────────────────┘     │ [Clear Finished]  loadWarning?                │
Job Detail（source=videopro）            │ ┌──────────────────────────────────────────────┐│
┌─────────────────────────────────┐     │ │ ● Interrupted  night-a.mp4 · 1080p · 0:12–0:30││
│ Export: night-a.mp4  [Cancel]    │     │ │   /Users/me/Movies/night-a.mp4               ││
│ [Requeue] [Show in Finder]       │     │ │   interrupted              [Requeue]         ││
└─────────────────────────────────┘     │ ├──────────────────────────────────────────────┤│
                                        │ │ ✓ Done         night-b.mp4 · 1080p · verified ││
                                        │ │   [Show in Finder]                           ││
                                        │ └──────────────────────────────────────────────┘│
                                        └──────────────────────────────────────────────────┘
```

### 5.6 性能与安全预算

- 持久化仅在状态迁移/入队/重排/清理时（非进度）；文件上限 12MB、条目 ≤20、单 payload ≤1.5MB；`saveWithBackup` 500ms 防抖异步写；load 线性解码；不阻塞主线程（DiskStore load init 同步但 <12MB 可接受）。
- 安全/隐私：队列文件只在本机 `storage/`，不进同步/备份；不含秘密（工程 JSON 是用户本地工程内容——与草稿 `.dtl` 同属本地存储；路径仅本机）；桥 list 不返回工程正文（只元数据/字段）；不自动执行恢复队列（防崩溃循环重启自动启动导出）；requeue 失败不删目标文件；`.bak` 回退防损坏丢队列。

### 5.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `VideoExportQueueCore.swift`（schema/decode/applyLoad 中断/trim/sanitize/limits）；SOURCES + `testV0953Core` | harness：queued/running→interrupted；done/failed/cancelled 保留；>20 trim；payload 超 1.5MB omitted；坏 schema/坏 JSON/孤儿 payload 清理；encode→decode 往返 |
| Queue/Jobs | `VideoExportQueue` load/persist/requeue/clearFinished/cancel 保留 payload/bridgeJSON；`JobControl`/`JobDetailView` videopro 分支 | E2E：入队（DEBUG hold/小夹具）→ 退出/重启 → list interrupted + requeue 成功产出（verified）→ done；failed retry 回归；payloadOmitted 不可 requeue；损坏回退；Jobs 取消路由；清理已完成 |
| UI/桥 | `VideoExportQueueSheet`（Scaffold）、exportRow 入口、`VideoExportJobSummaryView`、桥 exportqueue 新 op、三语/AX/快照 | 新 area `video-export-queue`（`tests/v0953-e2e.py --only video-export-queue`，≥14 checks；需自重启封闭实例，参照 `backup-e2e.py` 的 launch_fresh/quit_app；不占前台）；`check-sheet-scaffold` 不退；本地化 |
| 回归 | 导出诊断/重试/取消/范围导出/批量 | `video-export-diagnosis`（重试/取消/hold/state exportQueue 字段兼容）、`video-timeline-range`、`videopro`、`video-pro-page`、`video-batch-retry`、`video-channel-export` |

**依赖与批次**：Core（批 1）→ Queue/Jobs/桥（批 2）→ UI/E2E（批 3）。与其它项无依赖。

### 5.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 持久化工程快照体积/敏感 | 上限 1.5MB/条、12MB 文件、≤20 条；不进同步/备份；桥不返回正文；超限 omitted 不 requeue |
| 启动自动重跑导致反复崩溃/重复导出 | 加载只标 interrupted 不启动任务；requeue 显式用户/桥动作；不自动删除目标 |
| 序列化 `TimelineCore.Project` 兼容旧工程 | 直接 Codable 编码（与 `.dtl` 同类型）；解码失败丢 payload 标 omitted；harness 往返 |
| 现有导出诊断 E2E 因字段/状态变化失败 | `retry`/`cancel` 语义保持；`bridgeJSON` 只增字段；取消不再立刻清 payload 不影响输出（临时清理仍在 attempt） |
| 损坏文件导致启动报错/卡死 | `loadWithBackup` + 捕获解码失败 → 空队列 + warning；写盘异步防抖 |
| JobControl 取消路由影响其它 source | 仅在 `source == "videopro"` 分支新增；其它分支不变；回归 |

---

## 6. ⑥ ImagePro I-24：批量修图预设与统一预设包 v2 `batch` 段（M）

### 6.1 用户场景

用户经常对一批图片用同一套批量修图参数（格式/质量/长边/抠图/adjust 预设/是否递归），现在每次都要手填，也不能把这套配方随统一预设包迁到另一台 Mac（v2 包只有 adjust/export/text/brush/watermark 五段）。用户希望：在批量修图 Sheet 里把当前参数保存为命名预设、下次一键套用/删除；导出统一预设包 v2 时把批量预设一并带出（含计数/校验），在另一台机器 preview/apply/undo 且旧包仍兼容。

### 6.2 现状依据（2026-12-25 `49276f39` 复核）

- **EXISTS** 批量修图：`ImageBatchEditManifestCore.swift:26-47` `Operation {format,quality,longEdge,presetName,filterRaw,cutout,adjustJSON}`；`:167-169` `currentVersion=2`、`supportedFormats=["jpeg","png","heic"]`；`ImageBatchEditStore.swift:111-149` `start(folder:format:quality:longEdge:recursive:presetName:inlineAdjust:cutout:…)`（把 adjust 预设/内联解析后写入 `operation.adjustJSON`）；`ImageBatchEditSheet.swift:9-10,91-104` 只从 `ImageAdjustPresetStore` 选 adjust 预设；`:44-106` format/quality/longEdge/cutout/recursive 手填（`recursive` 仅传 Store，不在 Operation/预设里）；`ImageBatchEditOverridesSheet.swift:234-238` 同样只选 adjust 预设。
- **EXISTS** 预设模式与 v2：`ImageProPresetStore.swift:6-40` `ImageAdjustPreset`/`ImageAdjustPresetStore`（DiskStore key `imagepro.adjustPresets`，upsert-by-name 模式）；`ImageExportPresetStore.swift:5-40` 同模式；`ImagePresetPackV2Core.swift:7-23` `schema="desire-image-presets/2"`、`maxAdjust=100/…/maxTotal=380/maxPresetsJSONBytes=2_000_000`；`:36-105` `Counts`（5 字段 + total，手写 decodeIfPresent）；`:107-160` `Sections`（5 段手写 decodeIfPresent）；`:194-241` `counts/encodePresets/decodePresets/packHash`（countLine `adjust|export|text|brush|watermark|total`）；`:243-260` `existingFingerprint(generic:watermarkNames:)`；`:299-350` `validate(manifest:sections:assets:presetsData:)`；`ImagePresetPackV2Service.swift:161-179` `storeSections`；`:206-330` export；`:503-615` preview；`:706-825` apply；`:843-870` undo；`:862-888` verify/countsJSON；`AutomationServer+V0950.swift:26-34,511-524` v2 五端点；`ImagePresetLibrarySheet.swift:22,91-150` 导入导出 UI。
- **MISSING** 批量修图预设 store/模型/UI；v2 `batch` 段与计数/校验/服务纳入。
- **EXISTS** 回归锚点：`tests/v0950-e2e.py:257-330`（v2 export/counts/verify/preview/apply/undo 断言 `total==3`、`items==3`、`assetCount==1`）；`tests/image-preset-pack-e2e.py:161-162`（v1）；`tests/v0952-e2e.py image-batch-overrides`。

### 6.3 设计契约

- **Core（`ImageBatchEditPresetCore.swift`，Foundation-only，进 harness）**：`BatchPreset { id, name, operation: Operation, recursive: Bool, createdAt }`（复用 `ImageBatchEditManifestCore.Operation`，`Operation` 已 Codable/Equatable/Sendable）；`BatchEntry`（pack 用同一字段集 `name, format, quality, longEdge?, presetName?, filterRaw?, cutout, adjustJSON?, recursive`）转换函数 `entry(from:)`/`preset(from:id:createdAt:)`；`Failure` 码 `invalid-name/duplicate-name?（upsert 不报）/preset-limit(50)/invalid-format/invalid-quality/invalid-long-edge/invalid-cutout-format/invalid-preset-name/invalid-filter/invalid-adjust/invalid-input`；`validate(name:operation:recursive:) -> Failure?`：name trim 1–60、operation `overrideValidationCode`（复用 `ImageBatchEditManifestCore.overrideValidationCode`：format ∈ supportedFormats、quality 0…1、longEdge 16…20000、cutout→png、presetName ≤120、filterRaw ≤200、adjustJSON ≤16_384 且若是 JSON 字符串需为对象/可解码 ImageAdjustParams? —不强制解码以免旧参数；只长度）；`upsert(presets:name:operation:recursive:now:)`（同名不区分大小写覆盖保留 id/createdAt；新名插入头部；超 50 拒绝 `preset-limit`）；`delete(presets:id:)`；`sort`；`applyEntries(presets:incoming:existingNames:policy:)`（rename/skip/replace 冲突计划：同 v2 其他段语义，`PlanItem { index, name, finalName, action, existingID?, reason? }`；重复名 within-pack → `duplicateName`；`resultingCount` 上限 50）。
- **Store（`ImageBatchEditPresetStore.swift`）**：`@MainActor final class`，`@Published private(set) var presets: [BatchPreset]`，`DiskStore` key `imagepro.batchEditPresets`（读损坏回退空）；`save(name:operation:recursive:) -> Result<BatchPreset, Failure>`、`delete(id:)`、`preset(named:)`、`applyImportedForPack(_:)`（整组替换，用于 v2 apply/undo，与 `ImageTextPresetStore.applyImported` 同模式）。
- **v2 预设包（`ImagePresetPackV2Core.swift` + `ImagePresetPackV2Service.swift`）**：
  - `Sections` 新增 `var batch: [BatchEntry]`（`BatchEntry` 定义在 `ImagePresetPackV2Core` 或 `ImagePresetPackCore`；`CodingKeys` 加 `.batch`；`init(from:)` `decodeIfPresent ?? []`；`encode` 自动含；`init` 默认 `[]` 保持源兼容）；`total` 加 batch.count。
  - `Counts` 新增 `var batch: Int = 0`（`CodingKeys` 含 batch；`init(from:)` 默认 0；`total` 解码默认 = adjust+export+text+brush+watermark+batch；`init(sections:)` 计 batch）；`countsJSON` 增加 `"batch"`；`maxBatch = 50`；`maxTotal = 430`。
  - `packHash` 不变（countLine 仍 6 段，`total` 已含 batch → 旧包 batch=0 哈希逐字节相同；新包哈希变化）；`contentHash(presetsData:assets:)` 不变（presetsData 变化即变）。
  - `validate`：`c.batch <= maxBatch`、`c.total <= maxTotal`；`sections.batch` 逐项校验（name 1–60 唯一 ci、format 三格式、quality 0…1、longEdge 16…20000、cutout→png、presetName/filterRaw/adjustJSON 上限、recursive bool）→ `invalid-preset`/`duplicate-name`；`manifest.counts == c` 强校验（含 batch；旧含 batch 新包在旧版会被 `invalid-pack` 拒——已知边界文档）。
  - `existingFingerprint(generic:watermarkNames:batchNames:)`：新增参数（默认 `[]` 保持源兼容调用）；纳入 `batch|name.lowercased()`（按名排序）；调用处 `storeSections`/`currentFingerprint` 传入 `ImageBatchEditPresetStore.shared.presets.map(\.name)`。
  - Service：`storeSections()` 增加 `batch: presets.map { BatchEntry(...) }`；export 的 sections 编码/counts 自动含；`loadSource`/`verify` 自动含；`preview`：计算 batch plan（`ImageBatchEditPresetCore.applyEntries` 或内联 plan：existing names vs incoming），生成 `PreviewItem(section:"batch", …)` 并计入 `resulting.batch`/`resulting.total`；总上限校验包含 batch（`preset-limit`）；`planHash` 输入 `canonicalItems` 自动含 batch items；`apply`：`previous.batch` 加入 UndoSnapshot；所有 Store 包括 batch 计算 next；`applyImportedForPack` 写入 batch；撤销恢复 batch；返回 `appliedCount/skippedCount` 含 batch；`undo` 恢复 batch；`verify` 返回 counts 含 batch；旧 v1/v1 水印兼容（batch 默认空）。
- **UI**：`ImageBatchEditSheet`：在 adjust preset 行下方新增 `Batch preset` 行：`Menu`（picker 列出 `presetStore.presets` 名称 + 分隔 + `Save Current as Preset…` + 若有选中 `Delete “<name>”`），选择预设 → 套用 format/quality/longEdge/cutout/recursive/adjust 预设（若 `presetName` 在本机 `ImageAdjustPresetStore` 存在则选中该名；否则清空 adjust 选择但保留 preset（内联 adjustJSON 由保存时已解析？——**注意** Sheet 没有内联 adjust 字段；保存预设时用与 `ImageBatchEditStore.start` 相同解析逻辑把当前 adjust 预设参数写入 `adjustJSON`/`filterRaw`；选择预设时只回填 UI 可编辑的字段（format/quality/longEdge/cutout/recursive/presetName），若 presetName 在 adjust store 找不到，`start()` 会回退 `inlineAdjust` nil 而 `adjustJSON` 不会传给 Store.start（Store.start 只有 `inlineAdjust` 参数）——因此需给 `ImageBatchEditStore.start` 增加可选 `inlineAdjustJSON`/或扩展 `presetAdjustRaw`? 设计：`ImageBatchEditStore.start` 新增可选 `operationAdjustJSON: String? = nil, operationFilterRaw: String? = nil`（默认 nil 保持旧行为），优先级 inlineAdjust > operationAdjustJSON > adjust 预设；Sheet 选择 batch preset 时保存选中预设的 `adjustJSON/filterRaw`（若 presetName 解析失败则用其内联），`start()` 传之；这样跨机即使没有同名 adjust 预设也能复现参数）；`Save Current as Preset…`：`NSAlert` 输入名称（校验/覆盖提示）→ 调 store.save（含解析当前 adjust → adjustJSON）；`Delete Preset…` 确认；`start()` 成功后不关闭（现有）；Sheet 状态变量 `batchPresetName`。`ImagePresetLibrarySheet`：v2 计数/列表显示自动含 batch（`countChip` 加 Batch 项；`sectionTitle` 映射补 "batch" → "Batch Edit"；导入预览 items 渲染补 batch 中文/英文名）；`ImageBatchEditOverridesSheet`：可选增加从 batch preset 选择？默认**不做**（覆盖是单项参数，用 adjust 预设即可），列入后续。
- **桥（`AutomationServer+V0953.swift`）**：`GET /image/batch-edit/presets` → `{ok, count, limit:50, presets:[{id,name,format,quality,longEdge?,presetName?,filterRaw?,cutout,adjustJSON?,recursive,createdAt}]}`（仅预设元数据，不含图片）；`POST /image/batch-edit/presets/save {name, operation:{format,quality?,longEdge?,presetName?,filterRaw?,cutout?,adjustJSON?,recursive?}}` → `{ok, preset, count}` / 错误码；`POST /image/batch-edit/presets/delete {id}` → `{ok, count}` / `preset-not-found`；`POST /image/batch-edit/presets/delete {name?}` 可选按名；既有 `/image/presets/pack/v2/*` 自动含 batch（文档更新）。
- **错误码**：`invalid-input/invalid-name/preset-limit/invalid-format/invalid-quality/invalid-long-edge/invalid-cutout-format/invalid-preset-name/invalid-filter/invalid-adjust/preset-not-found/write-failed`；v2 既有 `invalid-preset/duplicate-name/preset-limit` 复用。

### 6.4 状态机、真值表与错误码

状态机（预设）：`无 → 保存(同名覆盖保 id) → 选中套用 → 删除`；v2 包：`export → preview(rename/skip/replace per item; batch 同规则) → apply(全 store 计算+写盘，失败回滚) → undo(恢复全部含 batch)`。

| 场景 | 结果 |
|---|---|
| Sheet 保存新预设 | 名称 1–60、唯一（同名覆盖）；operation 校验通过；≤50；写入 DiskStore；Sheet 选中该预设 |
| 预设名重复（不分大小写） | 覆盖现有（保 id/createdAt；更新 operation/recursive） |
| 预设超 50 | `preset-limit` 零写 |
| 参数非法（质量 1.5 / longEdge 8 / cutout+jpeg） | 对应错误码拒绝，无预设 |
| 选择预设套用 | Sheet 字段/recursive/adjust 选中（或内联参数）；`start` 使用预设值 |
| v2 导出（含 batch presets） | `manifest.counts.batch == n`、`total` 含 batch；`presets.json` 含 `batch` 数组；`verify` 通过；`packHash` 校验通过 |
| 旧 v2 包（无 `batch` 键） | 解码 `batch=[]`、`counts.batch=0`、`total` 不变、`packHash` 仍匹配；preview/apply 只显示原五段（`v0950` 断言保持） |
| v1 包 | 兼容归一化（batch 空）；行为不变 |
| 包含 batch + 冲突 | preview 生成 section `batch` 的 rename/skip/replace 项；`requiresConfirmReplace` 若 replace 含 batch |
| apply 含 batch | 写入 `ImageBatchEditPresetStore`；undo 恢复旧 batch 列表；计数/结果含 batch |
| 旧版应用读含 batch 包 | `counts.total` 多出 → 旧版 `invalid-pack`（边界写明：「含批量预设的包需 v0.9.53+」） |
| batch 包重复名（pack 内） | `duplicate-name` 拒绝整包 |
| batch 项非法参数 | `invalid-preset` 拒绝整包 |

### 6.5 UI 线框（文字）

```
Batch Edit Folder（560×470 → 略增高度）        Preset Library（既有 Sheet，计数行）
┌────────────────────────────────────────┐    ┌────────────────────────────────────────┐
│ Format [JPEG|PNG|HEIC]   Quality ──●── │    │ [Adjust 6] [Export 4] [Text 5] [Brush 3]│
│ Long edge [ auto ]  pixels             │    │ [Batch 2] [Watermark 2]    ← 新增 Batch  │
│ ☐ Include subfolders  ☐ Cutout (PNG)   │    │ Export v2 Pack / Import Pack …          │
│ Adjust preset [None ▾]                 │    └────────────────────────────────────────┘
│ Batch preset  [None ▾]  ← 新增          │
│   ├ Web Small Batch                     │
│   ├ Portrait PNG Batch                  │
│   ├ ───────────                         │
│   ├ Save Current as Preset…             │
│   └ Delete “Web Small Batch”…           │
└────────────────────────────────────────┘
```

### 6.6 性能与安全预算

- 预设 ≤50、每项 ≤几 KB（adjustJSON ≤16KB）；v2 包上限 12MB 不变（batch 只增文本，无资产）；preview/apply/undo O(presets)；无像素处理。
- 安全：预设只含参数不执行代码、不含路径（adjustJSON 是数值）；导出/导入不写用户图片；apply 失败回滚（先算 next 再统一赋值 + 各 Store 写盘；batch 用 `applyImportedForPack` 一次替换）；`adjustJSON` 长度上限防膨胀；旧包读新包边界文档化。

### 6.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `ImageBatchEditPresetCore.swift`（BatchPreset/validation/upsert/delete/plan/entry 转换）+ `ImagePresetPackV2Core` batch 段/counts/maxTotal/validate；SOURCES + `testV0953Core` | harness：校验真值；upsert 保 id/同名覆盖/上限；v2 旧包（无 batch）往返 hash 不变、counts 不变；含 batch 包 encode/decode/counts validate 篡改拒绝；batch 重复名/非法项；`existingFingerprint` 含 batch 名 |
| Store/Service | `ImageBatchEditPresetStore` + `ImageBatchEditStore.start` 内联 JSON 参数 + `ImagePresetPackV2Service` 纳入 batch（export/preview/apply/undo/verify/指纹/countsJSON）；桥 3 端点 | E2E：保存预设→list→Sheet 套用（经桥或 UI）→start 产物参数生效（overrides/manifest 断言）；v2 export 含 batch→verify→preview 冲突 rename/skip/replace→apply→undo；旧 v2 包无 batch 回归（v0950 断言）；错误码 |
| UI/桥 | BatchEditSheet Batch preset 菜单保存/删除/套用；PresetLibrary 计数/名称；桥文档/三语/AX/快照 | 新 area `image-batch-presets`（`tests/v0953-e2e.py --only image-batch-presets`，≥14 checks；离屏快照 `imagepresetpack` 复用/或新 fixture `imagebatchpresets`）；`check-sheet-scaffold` 不退；本地化 |
| 回归 | 批量修图/预设包 | `v0950-e2e.py --only image-preset-pack-v2`、`image-preset-pack`、`image-batch-overrides`、`image-batch-retry`、`image-batch-exif` |

**依赖与批次**：Core（批 1）→ Store/Service/桥（批 2）→ UI/E2E（批 3）。与其它项无依赖。

### 6.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 改 v2 schema 破坏旧包/旧测试 | `batch`/`Counts.batch` 全 `decodeIfPresent` 默认空/0；`packHash` 格式不变（旧包哈希逐字节一致）；`v0950` 回归验证 total/items/assetCount 不变；`maxTotal` 仅放宽 |
| 旧版读新含 batch 包报错不友好 | 文档写明「含批量预设的包需 v0.9.53+」；旧版返回既有 `invalid-pack` 不崩溃（已回归） |
| 跨机 adjust 预设缺失导致参数不同 | 保存时把 adjust 参数解析内联进 `adjustJSON`/`filterRaw`；`start` 优先 inlineJSON 再回退按名解析；E2E 用无同名 adjust 预设的包验证参数仍生效 |
| apply 部分写入/回滚不完整 | 先计算所有 Store next 与校验；batch 用 `applyImportedForPack`；失败清理新资产/恢复旧值（沿用 v2 apply 语义）；undo 恢复全五+batch |
| 预设名/参数注入/膨胀 | 名称长度/字符校验；adjustJSON 长度上限；只接受已定义字段；导出不写脚本/路径 |

---

## 7. ⑦ 办公能力 O-26：XLSX 打印区域/页面设置解析与表格打印保真（M）

### 7.1 用户场景

用户打开带打印区域（Print Area）、横向/页边距/网格线/打印标题行设置的 .xlsx，点「打印」希望按文件里定义好的区域和方向、边距、网格线、重复标题行输出；现在打印只是把已加载整张表拼成一个 HTML 表，完全忽略页面设置，打出来横竖不对、不是打印区域、翻页没标题行。用户希望打印尊重打印区域/方向/页边距/网格线/行列标题选项与跨页重复标题行；没有设置时保持现行为，桥可只读查询解析结果。

### 7.2 现状依据（2026-12-25 `49276f39` 复核）

- **EXISTS** 打印现状：`SpreadsheetViewerView.swift:752-756` 打印按钮（⌘P）；`:806-845` `printTable()` 把 `buffer.headers` + `buffer.rows` 拼成单张 `<table>` HTML → `WKWebView.loadHTMLString` → `PrintCoordinator` `webView.printOperation(with: NSPrintInfo.shared).run()`（`:835-844`）；无 setup/区域/方向/边距处理。
- **MISSING** 页面设置解析：全仓 grep `pageSetup|printOptions|pageMargins|Print_Area|Print_Titles|oddHeader|oddFooter` 无任何解析/模型（仅 `XLSXFormulaRewriteCore.swift:642-654,728-729` 扫 `definedName` 公式时遇到 `_xlnm` 不区分、`XLSXSheetStructureCore.swift:253-254` 的 definedName 公式扫描）；`SpreadsheetStructureCore.swift:48-72` `Structure/Edit` 仅 merges/columns/frozen/rowHeights/hyperlinks（无 page setup）；`SpreadsheetReader.swift:24-39` `Sheet` 无 print 字段；`:179-195` `unzipEntry` 可读任意 part。
- **EXISTS** XML 解析素材/IO：`SpreadsheetReader.swift:74-96` `sheetRefs/sheetList`（workbook+rels）；`XLSXSheetStructureCore.swift:84-113` xmlUnescape/parseRels/parseWorkbook；`tests/xlsx-structure-e2e.py`、`tests/v0950-e2e.py` make_xlsx 夹具生成器可复用。
- **MISSING** 桥只读查询与打印模型/HTML 纯逻辑。

### 7.3 设计契约

- **Core（`XLSXPrintSetupCore.swift`，Foundation-only，进 harness）**：
  - 类型：`CellRange`（1-based，`kind: .cells|.rows|.cols`，`ref` 规范化 `A1:D20`/`1:3`/`A:C`）；`Margins`（6 个 Double 英寸，默认 0.7/0.7/0.75/0.75/0.3/0.3，非法值忽略 + warning）；`PrintOptions`（`horizontalCentered/verticalCentered/gridLines/headings` Bool 默认 false，属性 `1`/`true` 识别）；`Setup { printAreas: [CellRange] (≤8), titleRows: [ClosedRange<Int>], titleColumns: [ClosedRange<Int>], orientation: "portrait"|"landscape"?, paperSize: Int?, fitToWidth: Int?, fitToHeight: Int?, scale: Int? (10–400 合法否则 nil+warning), margins: Margins?, printOptions: PrintOptions?, warnings: [String] }`；`RowSource { values: [[String]], physicalRowNumbers: [Int] }`（`physicalRowNumbers` 可与 buffer 的 `sheetRowNumbers` 对齐；空时按 1...count）。
  - `parseDefinedNames(workbookXML:sheetIndex:sheetName:) -> (areas:[CellRange], titleRows:[ClosedRange<Int>], titleColumns:[ClosedRange<Int>], warnings:[String])`：解析 `<definedNames>…</definedNames>` 中 `<definedName name="_xlnm.Print_Area" localSheetId="N">…</definedName>` 与 `_xlnm.Print_Titles`；`localSheetId` 0-based 与 sheet 顺序对齐（Viewer 的 `activeSheetIndex` 1-based → 传 `sheetIndex-1`；若 workbook 无 localSheetId 匹配则用名字前缀匹配 `'SheetName'!` 回退）；`Print_Area` 可含多个逗号分隔区域（≤8，超出丢尾 + warning `print-area-truncated`）；`Print_Titles` 支持行 `'S'!$1:$3`、列 `'S'!$A:$B`、行列组合（逗号分隔）；解析引号表名（`'My Sheet'`、`''` 转义）、`$`、大小写列；无效引用忽略 + warning `invalid-print-area`/`invalid-print-titles`。
  - `parseSheet(sheetXML:) -> (orientation: String?, paperSize: Int?, fitToWidth: Int?, fitToHeight: Int?, scale: Int?, margins: Margins?, printOptions: PrintOptions?, warnings:[String])`：`<pageMargins>` 属性、`<pageSetup>` 属性（`orientation` 仅 portrait/landscape；`scale` 10–400 钳/校验）、`<printOptions>` 属性；`<sheetPr><pageSetUpPr fitToPage="1">` 仅记录在 warnings/不参与（`fitToPage` 语义仅当存在时提示 `fit-to-page-ignored`？——不，不产生噪音；忽略）；缺标签为 nil（不报 warning）；属性非法忽略 + warning `invalid-page-setup`/`invalid-print-options`。
  - `parse(workbookXML:sheetXML:sheetIndex:sheetName:) -> Setup`。
  - `makeTable(source:setup:maxRows:maxCols:) -> PrintTable { sections: [Section { rangeRef: String?, rows: [[String]], repeatedTitleRows: [[String]] }], rowsIncluded: Int, columnsIncluded: Int, sectionCount: Int, truncated: Bool, warnings: [String] }`：无 `printAreas` → 单 section 全部已加载行（保留旧行为：首行视作表头？——旧 printTable 把 `headers` 当 `<th>`；新模型：Section 另带 `rows`，若沿用表头则 `PrintTable`/`printHTML` 接收 `headerRows: [[String]]`? 简化：`sections[].rows` 包含全部行，`printHTML` 把 `repeatedTitleRows` 放 `<thead>`，若无标题行且原表有 headers（调用方传 `source.values` 含 header 首行）则把首行作 `<thead>` 保持旧观感——由参数 `firstRowIsHeader: Bool` 控制：XLSX Viewer 旧实现 `buffer.headers` 是首行；`makeTable` 的 `headerRowCount = 1 if firstRowIsHeader && no titleRows?` 设计：保留字段 `headerRows: [[String]]`（= titleRows 内容或首行表头或空），`bodyRows` 不含表头；直接构造清晰。重新定：`Section { rangeRef: String?, headerRows: [[String]], rows: [[String]] }`；`makeTable(..., firstRowIsHeader: Bool)`: header 选择优先级 titleRows（物理行在数据中时提取）> firstRowIsHeader（源第一行）> 无；若 titleRows 已在 rows 中则从 body 移除；若区域限定不包含首行但 firstRowIsHeader 且无 titleRows → 不自动加表头（打印区域即所见）。）；区域裁剪：`printAreas` 多区域 → 多 section（每区域按行列边界切 source；仅取已加载范围；区域越界/超已加载 → `truncated=true` + warning `print-area-truncated-to-loaded`；`titleColumns` 仅透传（`PrintTable.titleColumnsSummary`）不重复；`maxRows=20000`/`maxCols=200` 上限保护；行号物理映射：用 `physicalRowNumbers` 判断行是否落在 `titleRows`/区域范围（行号缺失的回退索引 1-based）。
  - `printHTML(table: PrintTable, setup: Setup, pageTitle: String, escape: (String)->String) -> String`（纯函数，接收 escape 或内部实现 HTML 转义）：生成完整 HTML；`@page { size: A4 landscape; margin: 0; }`（方向按 `effectiveOrientation`；纸张仅提示不精确映射）；CSS：`table { border-collapse: collapse; width: 100%; }`；`gridLines` true → `th,td { border:1px solid #bbb; padding:4px 6px; }`，false → `padding:4px 6px; text-align:left;`（无边框）；`headings` true → 表头行第一格空 + 列字母（A..），每行前置物理行号（需 row 带行号——`makeTable` 输出 `rows: [[String]]` 时若 headings 需要物理行号：Section 增 `physicalRowNumbers: [Int]` 与 `headerPhysicalRowNumbers`? 简化：`makeTable` 始终携带 `rowNumbers: [Int]` 供 printHTML headings 使用）；`horizontalCentered` → `table { margin-left:auto; margin-right:auto; }`；`verticalCentered` 不实现（warning 说明 `vertical-centered-not-applied`? 不噪音：文档写明）；section 间 `<div style="page-break-after: always;"></div>`（最后一节不加）；标题行放 `<thead>`（HTML 打印跨页重复）；底部 truncated/warnings 以 `<p class="note">` 附注。
- **IO 辅助（`SpreadsheetReader.swift` 扩展）**：`static func printSetup(of url: URL, sheetIndex: Int) -> (setup: XLSXPrintSetupCore.Setup?, sheetXML: String?, sheetName: String?, warnings: [String])`：`unzipEntry(url, "xl/workbook.xml")` + `sheetRefs` 定位 part → `unzipEntry(part)` → `XLSXPrintSetupCore.parse`；非 xlsx/缺件返回 nil + warning。
- **Viewer**：`printTable()` 用 `SpreadsheetReader.printSetup(of: fileURL, sheetIndex: activeSheetIndex)` 取 setup；用 `buffer.rows` + `sheetRowNumbers[activeSheetIndex]` 构造 `source`（若为 CSV/无 setup → setup 默认空、`firstRowIsHeader: true`、区域全表 → 与旧输出等价：单 section、表头 `<th>`、无边框? 旧 CSS 有边框 + padding + `tr 避免跨页断`——旧 CSS `table { border-collapse; width:100% } th,td { border:1px solid #bbb; padding:4px 6px } th { background:#eee } tr { page-break-inside: avoid }`；新 `printHTML` 默认 gridLines=?? 对无 setup 情况默认 `gridLines=true` 以保持旧观感（`printHTML` 参数 `defaultGridLines: Bool` 或 Setup 无 printOptions 时 gridLines 默认 true 以兼容；设计：**缺省（printOptions 无 gridLines 键）时 gridLines=true 保持旧观感**；显式 `gridLines="0"` → 无边框；`headings` 缺省 false））；`makeTable(..., firstRowIsHeader: true)`；HTML = `printHTML(...)`；`NSPrintInfo`：`let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo.shared`；若 setup.orientation == "landscape" → `info.orientation = .landscape`；if let m = setup.margins → `info.leftMargin = m.left*72` 等（钳 0…216pt/3in）；`PrintCoordinator` 持有该 `printInfo` 在 `didFinish` 用它 `printOperation(with: info)`（不再 `NSPrintInfo.shared` 单例）；若有 warnings/truncated → `statusNote = ...` 且 HTML 附注；未设置 setup 时与旧行为一致（除 `<meta charset>`/CSS 细节微调）。
- **桥（`AutomationServer+V0953.swift`）**：`GET /documents/xlsx/print-setup?path=&sheet=`（`sheet` 1-based 默认 1；只读不写/不备份）：解析 setup；若 `compute=1`（默认 1）调用 `SpreadsheetReader.readXLSX(from:sheetIndex:)`? 为避免重读/大表开销：`applied` 摘要仅做 `makeTable` 需要 buffer——服务可用 `SpreadsheetReader.readXLSX(from:sheetIndex:limits:?)`（已有）取 rows/rowNumbers（默认 read limits）计算 `rowsIncluded/columnsIncluded/sectionCount/repeatedTitleRows/truncated/htmlBytes`；返回 `{ok,path,sheet,sheetName,setup:{…}|null,applied:{rowsIncluded,columnsIncluded,sectionCount,repeatedTitleRows,truncated,htmlBytes,warnings},warnings}`；不含单元格正文；错误 `invalid-input/path-invalid/not-found/not-xlsx/malformed-workbook/invalid-sheet`。`ep`/BRIDGE 同步。
- **不做**：不改保存/写回/导出 xlsx；不解析 oddHeader/oddFooter（列入后续）；标题列不横向重复；fitTo/scale 不强制缩放；verticalCentered 不生效（文档写明）。

### 7.4 状态机、真值表与错误码

状态机：只读解析；无持久化状态变化（打印面板系统模态）。

| 文件内容 | 解析/打印结果 |
|---|---|
| 无 print area / pageSetup / printOptions | `setup.printAreas=[]`；单 section 全表；默认网格线 true；方向/边距继承系统 `NSPrintInfo`；与旧输出等价 |
| `_xlnm.Print_Area` 单区域 `'S'!$A$1:$D$20` | 只打印该区域已加载行/列；索引按物理行列（`$` 忽略） |
| 多区域（≤8） | 每区域一个 section、section 间分页；>8 截断 + warning |
| `_xlnm.Print_Titles` 行 `$1:$2` | 每 section `<thead>` 含物理行 1–2 内容（若在已加载数据中；否则全空/从数据取到的部分），body 不重复这些行 |
| `Print_Titles` 列 `$A:$A` | 解析并在 `setup.titleColumns`/桥返回；不横向重复（边界） |
| `pageSetup orientation="landscape"` | `NSPrintInfo.orientation = .landscape`；HTML `@page size: landscape` |
| `pageMargins left="0.5" …` | `NSPrintInfo` 边距 = 值×72pt（钳 0…216）；缺失默认 0.7/0.7/0.75/0.75/0.3/0.3 或继承系统（仅当 `<pageMargins>` 存在时应用） |
| `printOptions gridLines="1" headings="1" horizontalCentered="1"` | 表格边框、列字母表头+行号列、表格水平居中 |
| `gridLines="0"` 显式 | 无边框 |
| 打印区域上界超出已加载行/列（如 5000 行但 reader 截断） | 只含已加载部分；`truncated=true` + 提示「Print area extends beyond loaded rows/columns」 |
| 非法区域/非法方向/非法 scale | 忽略该项 + warning；其余设置生效；不崩溃 |
| 非 xlsx（csv/tsv） | 无 setup，旧行为（首行表头） |
| 加密/坏 zip/缺 sheet | 桥错误码；Viewer 打印退化为旧行为 + statusNote |

错误码（桥）：`invalid-input`、`path-invalid`、`not-found`、`not-xlsx`、`malformed-workbook`、`invalid-sheet`；Viewer 降级提示字符串 `print-setup-fallback`。

### 7.5 UI 线框（文字）

```
表格查看器工具栏                          打印输出（系统打印面板）
┌─────────────────────────────────┐      ┌────────────────────────────────────────┐
│ [保存][xlsx][🖨 ⌘P][预检][…]     │      │  Page 1（Landscape, margins 0.5in）    │
└─────────────────────────────────┘      │  ┌────────────────────────────────┐    │
状态栏（有解析提示时）                     │  │ A    B       C       D   ← headings │
┌─────────────────────────────────┐      │  │ 1  Name  Qty   Price   Total   ← th │
│ Print area A1:D20 · Landscape · │      │  │ 2  Apple  2     3.00    6.00        │
│ repeat rows 1:1 · truncated     │      │  │ 3  …                               │
└─────────────────────────────────┘      │  └────────────────────────────────┘    │
                                          │  Page 2: thead (row 1) repeats        │
                                          └────────────────────────────────────────┘
```

### 7.6 性能与安全预算

- 纯解析正则/字符串扫描 O(XML 大小)（sheet 通常 <10MB）；`makeTable` O(rows×cols) 且受 `maxRows=20000/maxCols=200` 与已加载 buffer 限制；打印 HTML 由 WKWebView 处理（既有）。
- 安全：打印 HTML 所有单元格过 `escape`（沿用 `SpreadsheetViewerView.escapeHTML` 语义：`& < > "`）；`pageTitle` 转义；不执行单元格内容/宏；桥不返回单元格数据（仅计数/区域/HTML 字节数）；不写文件不备份；非法 XML/区域 fail-soft 忽略 + warning，不崩溃。

### 7.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `XLSXPrintSetupCore.swift`（definedNames/sheet 解析、范围解析、makeTable、printHTML）；SOURCES + `testV0953Core` | harness：Print_Area 单/多/引号表名/绝对引用/越界；Print_Titles 行/列/组合；pageSetup/margins/printOptions 解析与非法值 warning；makeTable 区域裁剪/标题行 thead/truncated/行号映射/多 section；printHTML 转义/边框/headings/居中/分页/纵向 `@page`；无设置默认网格线 |
| IO/Viewer/桥 | `SpreadsheetReader.printSetup`、`SpreadsheetViewerView.printTable`/`NSPrintInfo`/statusNote、桥 `GET /documents/xlsx/print-setup`（V0953 扩展） | E2E：生成 xlsx 夹具（print area + titles + landscape + margins + gridLines/headings/horizontalCentered）→ `GET print-setup` 断言 setup 与 applied（rowsIncluded/columnsIncluded/sectionCount/repeatedTitleRows/truncated/warnings/htmlBytes）；无设置/坏区域/多区域/truncated/非 xlsx/坏 sheet 错误码；Viewer 打印路径无法自动化打印面板——以 Core+桥覆盖，实机观感交用户过目（诚实记录） |
| 文档/本地化 | 新 area `xlsx-print-setup`（`tests/v0953-e2e.py --only xlsx-print-setup`，≥12 checks）；`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md` 打印边界（title columns/fitTo/oddHeader 限制）；三语提示 | `check-routes` 通过；`check-sheet-scaffold` 不受影响（无新 Sheet）；本地化检查 |
| 回归 | XLSX 结构/写回/条件/保护 | `xlsx-structure`、`spreadsheet-writeback`、`xlsx-sheet-delete-rewrite`、`xlsx-sheet-protection`、`xlsx-conditional`、`spreadsheet-format`（CSV 打印旧行为） |

**依赖与批次**：Core（批 1）→ IO/Viewer/桥（批 2）→ E2E/文档（批 3）。不依赖其它项。

### 7.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 解析错 definedName 导致打印空白/错位 | 形如未知/非法区域忽略并退回整表 + warning；harness 覆盖引号/空格/绝对引用/多区域；单元测试真值表 |
| 破坏旧打印观感/CSV 打印 | 无 setup 时默认网格线+首行表头+全表；`printHTML` 保持旧 CSS 基本观感；`spreadsheet-format`/手工对比 |
| `NSPrintInfo` 全局单例被修改影响其他打印 | 使用 `NSPrintInfo.shared.copy()` 副本设置方向/边距，不改单例；其它打印（网页/文档）不受影响 |
| HTML 打印对 CSS 支持差异（`@page landscape`/thead 重复） | 方向同时走 `NSPrintInfo.orientation`；标题行用 `<thead>`（WebKit 支持跨页表头）；限制（列标题/fitTo）在文档写明不宣称 |
| 大表/超大打印区域内存/耗时 | 仅用已加载 buffer；maxRows/maxCols 上限；区域裁剪在 Core 内完成；越界 truncated 不循环到 1,048,576 行（解析时 rows 上界钳到已加载/20000） |
| 桥被用来读单元格数据 | 桥只返回区域坐标/计数/字节数，不返回单元格文本；HTML 仅 DEBUG? 不返回 HTML 本身 |

---

## 8. ⑧ 运营能力 P-25：运营指标导入旧→新 diff 预览、计划确认与一步撤销（M）

### 8.1 用户场景

用户从平台导出一份 CSV/TSV 报表导入指标：现在点「Import Matched」前只看到新值和匹配帖子，不知道哪条会覆盖今天的旧快照（同来源同窗口）、旧值是多少、哪些是追加；导入后发现覆盖错了/文件选错了也没有撤销办法（运营帖子修订历史不含指标）。用户希望预览里每行显示旧→新对比、动作（新增/同名覆盖/无变化）和可比性提示，确认后一次性应用，并支持一步撤销恢复到导入前（若期间被改动则拒绝）。

### 8.2 现状依据（2026-12-25 `49276f39` 复核）

- **EXISTS** 解析/匹配/覆盖规则：`PromotionMetricsImport.swift:11-39` `Row/ParseResult`（url/title/views/likes/comments/date/sourceKind/sourceLabel/observedAt/windowStart/windowEnd/note）；`:41-160` `parse(text:)`；`:284-306` `match(row:posts:)`；`PromotionStore.swift:998-1029` `recordImportedMetrics`（同日 && `MetricProvenanceCore.sameProvenance` 覆盖 `metricHistory[snapIdx]` 与 `posts[idx].metrics`，否则 append；返回帖子）；`MetricProvenanceCore.swift:191-200` `sameProvenance`（sourceClass + windowStart/windowEnd 相等）；`:154-175` `sourceClass`；`:242-289` `compare`；`:223-240` `observation`；`PromotionPost.swift:67-75` `Metrics`、`:110-120` `MetricSnapshot`、`:164-165` `metrics/metricHistory`；`:37` `postsKey="promotion.posts"`，`:1111` `persistPosts`。
- **EXISTS** 预览/桥：`PromotionMetricsImportSheet.swift:12-26` `Match { row, post }`、`:56-60` matched 计数、`:109-166` 表头/行只显示新值、`:168-190` `load`、`:192-219` `importMatched`（直接循环 `recordImportedMetrics`，无 undo）；`AutomationServer+Jobs.swift:907-944` `metricProvenanceFromBody`、`:946-991` `promotionMetricsImport`（dry-run `preview` 只含新值/匹配；apply 循环覆盖）、`:993-1011` coverage；`AutomationServer.swift:1458-1460` ep 文档；`:3340-3344` dispatch；`tests/promotion-metrics-provenance-e2e.py:130-200`（dry-run 字段断言/apply 字段断言）。
- **MISSING** 旧→新 diff/动作分类/plan/undo：`PromotionPostRevisionCore.swift:20-32` 修订快照只含 title/body/plannedFor/variantLabel/evidenceRefs（**不含 metrics**），无指标 undo/回执；全仓无 metrics import undo/diff（grep）。
- **EXISTS** 回归锚点：`tests/main.swift:3734-3777` `testPromotionMetricsImport`；`tests/promotion-metrics-provenance-e2e.py`。

### 8.3 设计契约

- **Core（`PromotionMetricsImportPlanCore.swift`，Foundation-only，进 harness）**：类型与规则见 §0.3 P-25；关键函数：
  - `classify(row: Row, post: PromotionPost, now: Date) -> Entry?`（post 不匹配由调用方过滤）：`prov` 规范化（`observedAt ?? row.date ?? now`；window 倒置→ invalid 行）；查找 `post.metricHistory.firstIndex(where: Calendar.current.isDate($0.at, inSameDayAs: date) && MetricProvenanceCore.sameProvenance($0.provenance, prov))`；`before` = 匹配快照（replace 候选）或 `PostSnapshot(metrics: post.metrics, latestSnapshot: post.metricHistory.last)`；`action`：有匹配快照且应用后 fields/provenance 无变化 → `unchanged`；有匹配快照 → `replace`；无匹配 → `append`（若 `post.metrics` 已有非 nil 且新值与 latest 全等且日期同为今日？仍按规则 append 新快照——保持与 `recordImportedMetrics` 一致：只有同日同来源窗口才覆盖，否则 append；`unchanged` 仅对 replace 情况判定）；`notes`：`source-mismatch`（当有匹配日期快照但 provenance 不同 → 说明会 append 不覆盖）、`window-changed`、`legacy-source`（sourceClass legacy）、`missing-value`（row 未提供该 metric 且 before 有值 → after 保留 before 会计入 before）；`after` 计算规则与 `recordImportedMetrics` 完全同构（逐字段仅覆盖非 nil；provenance 换新；metrics.collectedAt=date、provenance=prov）。
  - `postsFingerprint(_ posts: [PromotionPost], affected: Set<UUID>) -> String`：canonical(sortedKeys) 编码受影响帖的 `id/metrics/metricHistory/updatedAt` 哈希；`makePlan(parsed:posts:now:) -> Plan`（`postsFingerprint` 覆盖**全部** posts 中受影响集合 + 每条 entry 的行内容/action/before/after + counts；`sourceSHA256` = text 哈希可选；`planID`、`expiresAt=now+600`、`entries` 截断 200 + `truncated`，counts 全量计数）；`planHash` 稳定。
  - `UndoRecord { importID, createdAt, posts: [PostUndo { postID, metricsBefore: PromotionPost.Metrics?, metricHistoryBefore: [PromotionPost.MetricSnapshot], metricsAfterHash: String, historyAfterHash: String }] }`；`undoEligibility(record:posts:) -> .eligible|.unavailable|.conflict`（帖存在且 hash 等）；`encode/decode UndoRecord`（`decodeIfPresent` 可选字段）。
  - `encodeUndo/decodeUndo`；`maxUndoBytes = 1_000_000`。
- **Store（`PromotionStore.swift` 扩展）**：`applyImportedMetrics(entries: [PromotionMetricsImportPlanCore.Entry], importID: UUID, now: Date) -> Result<MetricsApplyOutcome, MetricsApplyError>`：单次遍历：对每个 `replace`/`append` entry 按与 `recordImportedMetrics` 相同逻辑修改 `posts[idx].metricHistory` / `posts[idx].metrics` / `updatedAt = now`；`unchanged` 不写；任何 entry post 不存在 → 失败零写（先校验全部存在再改副本）；构造新 posts 副本后 `posts = next; persistPosts()` 一次；返回 `{replaced, appended, unchanged, affectedPostIDs}`；不写删除墓碑。`recordImportedMetrics` 保留原实现（单条工具/兼容）。`persistMetricsUndo(_ record: UndoRecord?)`：`DiskStore.saveWithBackup`/`remove(key: "promotion.metricsImportUndo")`（key 常量在 PlanCore 或 Store）；读取用 `DiskStore.loadWithBackup`；编码超 1MB 时由 Service 决定不写。
- **Service（`PromotionMetricsImportService`，`@MainActor`）**：`static let shared`；内存 `plans: [UUID: Plan]`（TTL 600、FIFO ≤8）、`lastUndo: UndoRecord?`（懒加载自 DiskStore）；`preview(text:) -> Result<Plan, Failure>`：`PromotionMetricsImport.parse`（错误沿用；空文本/空行 `invalid-input`；无匹配行也返回 plan）；对 `parsed.rows` 做 `match` + `classify`（需要访问 `PromotionStore.shared.posts`）；`apply(planID:planHash:confirm:now:) -> Result<Receipt, Failure>`：confirm/TTL/planHash 校验 → 重算 `postsFingerprint` 一致否则 `stale-plan` → 过滤可应用 entries（replace/append）无则 `nothing-to-apply` → `PromotionStore.shared.applyImportedMetrics` → 生成 UndoRecord（对每个受影响帖记录 before + after hash）→ 若编码 ≤1MB 写 DiskStore 并 `undoAvailable=true`，否则 `undoAvailable=false`；`applyLegacy(text:now:) -> Result<LegacyReceipt, Failure>`：内部 `preview` → 忽略 planID/过期立即 `apply` 路径（复用同一实现 `performApply(plan:)`）；返回兼容字段 `{imported（总可应用行）, replaced, appended, unchanged, skipped, unmatched, failed, errors, delimiter, undoAvailable, planID?}`；`undo(confirm:now:) -> Result<UndoReceipt {restoredPosts, restoredRows}, Failure>`：confirm → 读 `lastUndo ?? DiskStore` → `undoEligibility`（unavailable/conflict）→ 对每帖恢复 `metrics/metricHistory` → `persistPosts()`（一次）→ 清内存+DiskStore undo → 返回；`undoStatus() -> Bool`；`resetForTesting()`（清内存计划/undo + DiskStore remove）；`Failure` 枚举 rawValue code：`invalid-input/plan-not-found/plan-expired/stale-plan/confirm-required/nothing-to-apply/undo-unavailable/undo-conflict/write-failed/invalid-undo`。
- **UI**：`PromotionMetricsImportSheet` 重写数据流：`@State plan: PromotionMetricsImportPlanCore.Plan?`（或 Service 返回）、`@State receipt`、`@State undoMessage`、`@State error`；`load` 调 `PromotionMetricsImportService.shared.preview(text:)`（保留解析错误/`fileName`）；表格显示 `Match | Source | Before → After | Action`（`Before`/`After` 紧凑显示 `views/likes/comments` 与来源/窗口摘要；Action 徽标：`New`/`Replace`/`Unchanged`（中文按三语）+ delta 文本）；顶部计数卡：rows/matched/unmatched/replace/append/unchanged/invalid + errors；按钮 `Import N Changes`（`N = replace+append`；disabled N==0 或 isWorking）；`applyCurrent()` 调 `apply(planID,planHash,confirm:true)`；成功显示回执文本 + `Undo` 按钮（若有 undoAvailable；点击后调 `undo(confirm:true)` 并显示恢复结果，禁用/清空）；关闭/重新选文件时释放 plan；错误码本地化文案（新码）；Sheet 高度 560→600、宽 660→720（`DesireSheetScaffold`）；AX `promotion.metrics.sheet` / `.apply` / `.undo` / `.row.<index>`。
- **桥（`AutomationServer+V0953.swift` + 既有 `/promotion/metrics/import` 兼容）**：
  - `POST /promotion/metrics/import/preview {text}` → `{ok:true, applied:false, planID, planHash, expiresAt, rows, matched, unmatched, skipped, errors, delimiter, counts:{replace,append,unchanged,invalid}, truncated, preview:[{...旧字段, before:{views?,likes?,comments?,sourceKind?,windowStart?,windowEnd?,at?}, after:{...}, action, notes}], previewCount}`；只读零写。
  - `POST /promotion/metrics/import/apply {planID, planHash, confirm:true}` → `{ok:true, applied:true, imported, replaced, appended, unchanged, skipped, unmatched, failed, errors, delimiter, undoAvailable}` / 错误码。
  - `POST /promotion/metrics/import/undo {confirm:true}` → `{ok:true, restoredPosts, restoredRows, importID}` / 错误（`confirm-required/undo-unavailable/undo-conflict/write-failed`）。
  - 既有 `POST /promotion/metrics/import`：保留 `apply?:bool`；`apply==false` 时返回旧结构（新增 `planID/planHash/expiresAt/counts` 及 preview 新字段，旧字段 `preview[…].provenance/views/…` 不变）；`apply==true`：若传 `planID`+`planHash` → 走 plan apply（确认 `confirm` 可缺省视为 true？——设计：桥 apply 端点要求 `confirm:true`；既有 `/promotion/metrics/import {apply:true}` 不要求 confirm 以兼容旧测试，走 `applyLegacy`）；响应保留 `ok/applied/rows/imported/matched/unmatched/skipped/failed/errors/delimiter` + 新字段；`GET /promotion/metrics/import/undo-status` → `{ok, undoAvailable, importID?, createdAt?}`；DEBUG `POST /diag/promotion-metrics-undo/reset`。
  - `ep(...)`/`v0953EndpointCatalog`/`docs/BRIDGE.md` 同步；更新 `AutomationServer.swift:1459` 文档说明。
- **错误码**：`invalid-input`、`plan-not-found`、`plan-expired`、`stale-plan`、`confirm-required`、`nothing-to-apply`、`undo-unavailable`、`undo-conflict`、`write-failed`。

### 8.4 状态机、真值表与错误码

状态机：`idle → previewed(Plan, TTL 600s) → applied(UndoRecord 持久) → undone`；`applied` 后再次 preview/apply 覆盖 undo 为最新一层；plan 单次使用（apply 后移除）。

| 场景 | 动作/结果 |
|---|---|
| 新帖无历史 | `append`；before=无/空；After=新快照 + metrics |
| 同日同来源同窗口已有快照，值相同 | `unchanged`（不写） |
| 同日同来源同窗口已有快照，部分字段不同 | `replace`；before=旧快照字段；After=新值（仅行提供的字段覆盖，未提供保留） |
| 同日但来源/窗口不同 | `append`；`notes: ["source-mismatch"|"window-changed"]` |
| 不同日 | `append`；`notes: ["source-mismatch"?]`（若同日快照来源不同） |
| 未匹配行 | `unmatched`（不导入） |
| 行内坏数字/坏日期/倒置窗口/不支持来源 | `skipped` + errors（沿用 parse 校验，整行跳过） |
| apply 无 confirm | `confirm-required` 零写 |
| apply 前帖子被改/删除 | `stale-plan` 零写 |
| apply 时无可应用行 | `nothing-to-apply` 零写 |
| apply 成功后 | 一次 persistPosts；undo record 落盘；`undoAvailable` |
| undo 时帖子指标又被改/删 | `undo-conflict` 零写（保留 undo? 设计：保留以便用户查看？——冲突后保留记录但再次 undo 仍 conflict；或清除？默认保留，返回 conflict；用户可再次 preview 覆盖） |
| undo 成功 | 恢复受影响帖 metrics/metricHistory 原值（其余不动）；`persistPosts` 一次；清 undo；再次 undo `undo-unavailable` |
| 重启后 undo | 从 DiskStore 读 undo 记录可用（若未超限/未冲突） |
| 旧 apply:true 路径 | 兼容字段；同样写 undo；`imported` 计数同旧（匹配成功行数） |

错误码见 §8.3。

### 8.5 UI 线框（文字）

```
Import Metrics Sheet（720×600）
┌──────────────────────────────────────────────────────────────────────────────┐
│ Import Metrics                                                     [Choose…] │
│ metrics-2026-12-24.csv · rows 12 · matched 10 · unmatched 2 · invalid 0     │
│  Action: New 4 · Replace 3 · Unchanged 3      [errors…]                      │
│ ┌──────────────────────────────────────────────────────────────────────────┐ │
│ │ Post            Source    Before → After              Action   Δ         │ │
│ │ Launch post     csv       – → 321 / 12 / 3            New      +321/~    │ │
│ │ Recap post      csv       290 / 8 / 1 → 321 / 12 / 3  Replace  +31/+4/+2 │ │
│ │ Old post        csv       120 / 2 / 0 → 120 / 2 / 0   Unchanged  —       │ │
│ └──────────────────────────────────────────────────────────────────────────┘ │
│  [Cancel]  [Import 7 Changes]                                                │
│  Applied: replaced 3 · appended 4 · unchanged 3   [Undo Import]              │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 8.6 性能与安全预算

- 解析/分类 O(rows × posts)（rows ≤2000，posts 通常 <500；`match` 现有逻辑）；plan/undo JSON ≤1MB 上限；apply 一次遍历 + 一次 `persistPosts`；undo 一次遍历 + 一次 persist；无网络。
- 数据完整性：before/after 只含指标/来源元数据（不含正文）；undo 记录只存受影响帖的 metrics/metricHistory（不整库快照）；冲突检测防覆盖新改动；`applyImportedMetrics` 先全量校验再改副本，失败零写；`stale-plan` 防并发；undo 编码 >1MB 放弃并明示；不把 undo 记录进同步/备份/业务包。

### 8.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `PromotionMetricsImportPlanCore.swift`（classify/plan/fingerprint/undo eligibility/codec/limits）；SOURCES + `testV0953Core` | harness：classify 真值（new/append/replace/unchanged/invalid、同日同来源窗口、来源不同 append、未提供字段保留）；before/after 正确；planHash/stale 输入变化；undo eligibility（eligible/conflict/unavailable）；编码往返/截断 |
| Store/Service | `PromotionStore.applyImportedMetrics`/undo 存取；`PromotionMetricsImportService` preview/apply/applyLegacy/undo/reset；桥 preview/apply/undo/undo-status/旧 import 兼容 | E2E：preview 分类与 before/after；未 confirm/stale/plan-expired/nothing-to-apply 零写；apply 后指标更新 + 一次 undo 恢复（含重启后 undo 可用）；改动后 undo-conflict 零写；旧 `/promotion/metrics/import apply:true` 兼容字段回归；重建并发冲突；`/promotion/state` 校验 |
| UI/桥 | PromotionMetricsImportSheet 列/按钮/Undo/错误；桥文档/三语/AX/快照 | 新 area `promotion-metrics-diff-undo`（`tests/v0953-e2e.py --only promotion-metrics-diff-undo`，≥14 checks；快照经现有 `metricprovenance` 或新 fixture）；`check-sheet-scaffold` 不退；本地化 |
| 回归 | 指标口径/覆盖/报告/导入 | `promotion-metrics-provenance`（dry-run/apply 旧字段断言）、`promotion-report-snapshot`、`promotion-account-health` 不受影响 |

**依赖与批次**：Core（批 1）→ Store/Service/桥（批 2）→ UI/E2E（批 3）。不依赖其它项。

### 8.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 新 apply 规则与旧 `recordImportedMetrics` 不一致 | classify 严格按 `sameProvenance` + `Calendar.isDate(inSameDayAs:)` + 仅覆盖非 nil 字段；harness 与旧函数对照真值；`recordImportedMetrics` 不改 |
| undo 恢复覆盖用户后续编辑 | `undoEligibility` 以 metrics/metricHistory hash 比对，改动即 `undo-conflict` 零写；记录仅受影响帖；不恢复正文/其他字段 |
| 旧 E2E/桥字段被破坏 | 保留旧响应键与 preview 条目旧字段；`apply:true` 兼容路径；回归 `promotion-metrics-provenance`；`ep` 文档更新但路径不变 |
| undo 记录膨胀/损坏 | 1MB 上限放弃 undo（`undoAvailable=false`）；`DiskStore` `.bak` + 解码失败当无 undo（`undo-unavailable`，不崩溃） |
| 计划表内存/过期 | TTL 600s、FIFO ≤8；过期 `plan-expired`；单次使用 |
| `planHash` 依赖日期时区 | 同日比较用 `Calendar.current`（与旧行为一致）；hash 仅本地校验不跨机；E2E 用固定日期常量（沿用现有测试方式） |

---

## 9. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

### ⑪ DPP：F-24 承担（本地签名导出包）

- 本版新增应用内 Ed25519 密钥（存 `AppSecrets` vault、只本机）、签名导出信封与 Trust Sheet 管理；**不改** `DPP-PROTOCOL.md` 字段、签名校验格式（沿用 `DPPAdapterSigningCore`/`PluginPackageCore.verifySignature`）、信任/固定版本/更新检查/Studio 草稿/执行审批语义；不新增同步域、不自动信任他人指纹。
- 共享触点：`DPPAdapterSigningCore`、`AppSecrets`/`AppSecretsVault`、`DPPAdapterStore.exportSignedPackage`、`DPPSettingsSection`（导出菜单）、`DPPPublisherTrustSheet`、桥 `/dpp/adapters/export`（signed 参数）与 `/dpp/signing-key`；回归 `dpp-adapter-signing`、`dpp-adapter`、`dpp-adapter-history-diff`、`dpp-adapter-update-prefs`、`dpp-adapter-checkup`、`release-smoke`。
- 文档：`docs/DPP-PROTOCOL.md` 签名小节补「应用内本地签名导出」说明；`docs/DPP-IMPLEMENTATION-STATUS.md` 更新。

### ⑫ Website：本版无改版

- 不发版不改站点；发版日仅执行既有站点清单：版本号、下载链接、SHASUMS、What's New 截图/文案、sitemap/llms/FAQ 同步（由 release 既有脚本/清单完成）。不新增页面/重构 SEO。

### ⑬ desire-tools：本版无 Rust 改动

- 不新增 Rust 提取器/工具/下载器/代理能力，不改 `crates/` 与 sidecar；`scripts/check-rust.sh`（fmt/clippy/test）仍按发版流程既有规则执行（无改动不新增专项）；不在本版规划 sidecar-e2e 新面。

---

## 10. 跨条目契约、批次与依赖

### 10.1 跨条目共享契约

- **工具/桥边界**：不新增 Agent 工具名（`tests/check-capture-actions.py` 工具名夹具不变）；新桥端点集中放 **`AutomationServer+V0953.swift`**（`v0953Endpoint(method:path:query:body:)` + `v0953EndpointCatalog()`，在 `AutomationServer.swift` 注册 `eps.append(contentsOf: v0953EndpointCatalog())` 并在 dispatch 入口调用 `v0953Endpoint`；文档用 `epDict(...)` 与现有 v0950–v0952 模式一致，不改 `tests/check-routes.py` 的 `EXTENSION_SOURCES` 名单——该脚本对未扫描文件不报错；仍跑 `check-routes` 确认主文件路由不变）。端点清单：
  - B-26：`POST /bookmarks/export`、`POST /bookmarks/import/preview`、`POST /bookmarks/import/apply`、`POST /bookmarks/import/undo`。
  - A-24：扩展 `POST /memory/import/preview`（`json?`）、`GET /memory/export?format=json&inline=1`；`GET /memory/import/undo-status` 可选不加；apply/undo 不变。
  - F-24：扩展 `POST /dpp/adapters/export`（`signed?`）、`GET /dpp/signing-key`、`POST /dpp/signing-key`。
  - W-25：扩展 `GET /agent/tasks/export`（v2 内容）、`POST /agent/tasks/import`（响应 `details/warnings`）；`/automation/pack/apply` 行为修复。
  - V-25：扩展 `POST /video/edit exportqueue`（`op=requeue|clear-finished`；`list` 新字段）、`/video/state exportQueue` 字段。
  - I-24：扩展 `/image/presets/pack/v2/*`（batch 段）；新增 `GET /image/batch-edit/presets`、`POST /image/batch-edit/presets/save`、`POST /image/batch-edit/presets/delete`。
  - O-26：`GET /documents/xlsx/print-setup`。
  - P-25：`POST /promotion/metrics/import/preview`、`POST /promotion/metrics/import/apply`、`POST /promotion/metrics/import/undo`、`GET /promotion/metrics/import/undo-status`、DEBUG `POST /diag/promotion-metrics-undo/reset`；扩展 `/promotion/metrics/import` 响应字段。
  全部进 `epDict`/`docs/BRIDGE.md` 与 `tests/targeted.json`（登记 8 个新 area）。
- **持久化兼容**（全部 Optional + 手写 `decodeIfPresent`；文件写前备份/读回/原子替换）：
  - B-26：新导出 schema 兼容旧导入；B-26 不新增持久化文件（undo 内存）。
  - A-24：`desire-memory/1` + legacy 双解析；不新增持久化文件（沿用 `memory.importUndo`）；`AppSecrets` 旧 JSON 缺键兼容。
  - F-24：`AppSecrets.dppSigningKey` Optional；旧 vault 解码 nil。
  - W-25：任务 JSON 无新文件；`ScheduledTask` 不加字段（复用现有字段）。
  - V-25：新文件 `storage/video.exportQueue.json`（`DiskStore.saveWithBackup/loadWithBackup`，`desire-video-export-queue/1`）；不进同步/备份。
  - I-24：新文件 key `imagepro.batchEditPresets`（DiskStore，损坏回退空）；`ImagePresetPackV2Core` `Sections.batch`/`Counts.batch` Optional 缺省空/0；`maxTotal` 放宽；`packHash` 对旧包不变。
  - O-26：无持久化。
  - P-25：`storage/promotion.metricsImportUndo.json`（`DiskStore.saveWithBackup/loadWithBackup`，≤1MB；不进同步/备份）。
- **错误前缀与错误码**：模型可见 Agent 工具失败统一 `Error: ` 前缀（本版基本不改 Agent 工具面；`/memory/import/*` 延续既有 `{ok:false, code, error:"Error: <code>"}`）；各条错误码登记如上并与测试断言一致；新错误码进 `docs/BRIDGE.md`。
- **UI/本地化/规范**：所有新/改 Sheet 用 `DesireSheetScaffold`（`BookmarkPortableImportSheet`、`VideoExportQueueSheet`、既有 `MemoryImportPreviewSheet`/`PromotionMetricsImportSheet`/`ImageBatchEditSheet`/`DPPPublisherTrustSheet` 仍 Scaffold）；三语 Localizable（英文键 + zh-Hans + zh-Hant；批量前 rg 新键避免省略号/大小写撞键；占位符顺序与英文一致）；强调色只用 `.tint`/`appAccent`；偏好只经 `AppPrefs.defaults`（本版主要用 DiskStore/Keychain）；AX 标识按各条命名并在 E2E 使用；不修改聊天正文布局/侧栏滑动/原生 toolbar 排版既有模式。
- **可发现性**：新入口在对应特征内（BookmarkPanel Import 菜单 Portable…；AgentMemoryView Export Menu；DPPSettingsSection 导出菜单 + Trust Sheet；AgentTasksView 既有 Export/Import；VideoPro exportRow Queue 按钮 + Jobs 详情；ImageBatchEditSheet Batch preset 菜单 + Preset Library 计数；Spreadsheet 打印/状态栏提示；PromotionMetricsImportSheet 列/撤销）；桥/Sheet 文档同步；`WhatsNewCatalog` 只在发版前按 ≥3 条三语补充，不提前写；`docs/AGENT-HISTORY.md` 按版本追加。

### 10.2 批次与顺序

| 批次 | 内容 | 独立提交/验证 |
|---|---|---|
| 批 1（纯逻辑/夹具，不碰运行路径） | B-26 `BookmarkPortableCore`；A-24 `MemoryPortableCore` + `MemoryImportPlanCore.Failure` 新码；F-24 `DPPAdapterSigningCore` 签名/信封函数；W-25 `TaskPortableCore`；V-25 `VideoExportQueueCore`；I-24 `ImageBatchEditPresetCore` + `ImagePresetPackV2Core` batch/counts/validate；O-26 `XLSXPrintSetupCore`；P-25 `PromotionMetricsImportPlanCore` | 每项独立提交；`tests/run.sh` SOURCES 增量 + `tests/main.swift` `testV0953Core` 分节；只跑相应纯逻辑断言；不称完成（无 UI/接线） |
| 批 2（接线/Store/Service/桥，按风险先 A-24/F-24/P-25/V-25） | A-24 Store exportJSON/importFacts + Service preview(json/path 自动) + 桥；F-24 AppSecrets/Vault + Trust 自动信任 + exportSignedPackage + 桥；P-25 Store applyImportedMetrics/undo 存取 + Service + 桥 + 旧 import 兼容；V-25 Queue load/persist/requeue/clearFinished/cancel 保留 payload + JobControl/JobDetail 分支 + 桥；B-26 Service/解析器/BookmarkStore 合并修复 + 桥；W-25 Scheduler export/importPortable + Pack trigger 修复 + 桥；I-24 PresetStore + Store.start 内联参数 + v2 Service 纳入 batch + 桥；O-26 SpreadsheetReader.printSetup + 桥 | 每项独立提交 + 对应定向 E2E 接线断言；A-24 后跑 `memory-import-preview`；F-24 后跑 `dpp-adapter-signing`/`dpp-adapter`；P-25 后跑 `promotion-metrics-provenance`；V-25 后跑 `video-export-diagnosis`；B-26 后跑 `bookmark-dedupe`/`backup`；W-25 后跑 `automation-pack`/`task-edit`/`task-triggers`；I-24 后跑 `image-preset-pack-v2`/`image-batch-overrides`；O-26 后跑 `xlsx-structure`/`spreadsheet-writeback`；不并发构建 |
| 批 3（UI/E2E/文档/收口） | B-26 BookmarkPanel/`BookmarkPortableImportSheet`；A-24 AgentMemoryView Export Menu/`MemoryImportPreviewSheet` 接受 JSON；F-24 DPPSettingsSection 菜单/`DPPPublisherTrustSheet` My Signing Key；W-25 AgentTasksView 提示/help；V-25 `VideoExportQueueSheet`/exportRow/`VideoExportJobSummaryView`；I-24 BatchEditSheet Batch preset 菜单/PresetLibrary；O-26 Viewer 打印接线/statusNote；P-25 `PromotionMetricsImportSheet` diff/undo；各 docs/三语/AX/离屏快照；全量 harness（全 SOURCES） | 各项目标 E2E 数字记入 §14；全量 harness 期望 ≥10821+新增全过；Debug 构建 0 error（尽量 0 warning）；静态检查 routes/conventions/sheet-scaffold/localization/format/targeted/check-capture-actions 通过 |
| 发版（用户明确说「发」后） | 合 main/release 分支闸门等按 `VERSION-PLANNING`/AGENTS；本规划不调度 | 不在此阶段执行 |

- 批 1/2 不要并发构建；长 harness/Release 构建后台等待通知，构建期间不改仓库/不并发测试（遵守机器 memory）。每项一个提交；本规划提交只含计划+索引文档。
- 可裁剪时优先保留 A-24 的完整用户闭环；其余按 §0.2 顺序与主题地图/实施记录显式记录短缺。

---

## 11. 统一验证矩阵、五维证据与 Day-0 Go/No-Go

### 11.1 五维证据（每项必须随交）

| 维度 | 要求 |
|---|---|
| 1 声明/配置 | 新契约/端点/参数/限制/错误码写进代码注释 + `docs/BRIDGE.md`/`OFFICE-SUPPORT.md`/`DPP-PROTOCOL.md`/`DPP-IMPLEMENTATION-STATUS.md`；不宣称未实现能力（O-26 不宣称标题列/oddHeader/fitTo 缩放；F-24 不宣称发布者身份；V-25 不宣称自动续跑） |
| 2 执行接线 | Store/UI/桥/Service 真正调用新 Core/Service；静态检查 routes、`tests/run.sh` SOURCES、`tests/targeted.json` 登记；无死代码；不改既有工具名夹具 |
| 3 可见结果 | 模型工具结果/桥 JSON/UI 结果与文案符合设计；三语/AX/离屏快照按项验证（B-26 Import Sheet；A-24 导出菜单/格式 chip/画像只读；F-24 导出菜单/My Signing Key；W-25 导入提示；V-25 Queue Sheet/Job 详情；I-24 Batch preset 菜单/预设库计数；O-26 状态栏提示；P-25 diff 列/撤销按钮） |
| 4 持久/重开 | 会落盘项（A-24 memory 导出/undo、F-24 vault 密钥、V-25 `video.exportQueue.json`+`.bak`、I-24 `imagepro.batchEditPresets`+v2 pack、P-25 `promotion.metricsImportUndo`）重启/重开/独立读取验证；旧文件缺键/旧 schema 解码兼容（A-24 legacy JSON、F-24 旧 vault、V-25 `.bak`/坏文件、I-24 旧 v2/v1 包、P-25 旧 apply 字段） |
| 5 异常恢复 | 失败/超限/损坏/stale/取消/回滚/零写逐项断言（B-26 checksum/stale/confirm/undo-conflict；A-24 坏 JSON/unknown schema/checksum/confirm/stale/cap/undo-conflict；F-24 signing-key-missing/confirm-required/篡改 invalidSignature；W-25 dag-invalid/超限/非法时区/引用丢弃；V-25 坏队列回退/payloadOmitted/requeue 目标冲突；I-24 旧包兼容/含 batch 篡改/回滚/undo；O-26 非法区域忽略/truncated/缺 sheet；P-25 confirm/stale/undo-conflict/undo 超限） |

### 11.2 每项验收矩阵摘要

| 条目 | Harness Core | 定向 E2E（新增 area） | 主要回归 |
|---|---|---|---|
| B-26 | Pack/checksum/三格式 parse/分类/merge/undo 计划/合并 tags | `bookmark-portable`（≥14） | `bookmark-dedupe`、`backup`、`testBookmarkHTMLParser` |
| A-24 | 三形态 parse/checksum/白名单/失败码 | `memory-json-backup`（≥14） | `memory-import-preview`、`memory-scope`、`memory-profile`、`memory-provenance`、`backup` |
| F-24 | 生成/签名/信封/verify/指纹/篡改 | `dpp-signed-export`（≥12） | `dpp-adapter-signing`、`dpp-adapter`、`dpp-adapter-history-diff`、`dpp-adapter-update-prefs`、`release-smoke` |
| W-25 | v2/v1 解码/校验/sanitizeTrigger/limits | `task-portable`（≥12） | `automation-pack`、`task-edit`、`task-dag`、`task-triggers`、`task-config-history`、`backup` |
| V-25 | schema/applyLoad/trim/payload 上限/往返 | `video-export-queue`（≥14，自重启） | `video-export-diagnosis`、`videopro`、`video-timeline-range`、`video-batch-retry`、`video-pro-page` |
| I-24 | 预设校验/upsert/plan；v2 batch/counts/validate/hash 兼容 | `image-batch-presets`（≥14） | `image-preset-pack-v2`、`image-preset-pack`、`image-batch-overrides`、`image-batch-retry` |
| O-26 | definedNames/sheet 解析/范围/makeTable/printHTML | `xlsx-print-setup`（≥12） | `xlsx-structure`、`spreadsheet-writeback`、`xlsx-sheet-protection`、`xlsx-conditional`、`spreadsheet-format` |
| P-25 | classify/plan/hash/undo eligibility/codec | `promotion-metrics-diff-undo`（≥14） | `promotion-metrics-provenance`、`promotion-report-snapshot`、`promotion-account-health` |

> 注：以上回归 area 名称来自 `tests/targeted.json`（2026-12-25 核对存在）；实施时如 area 名变化以当时的 `--list` 为准并在 §14 记录。新 E2E 统一放 `tests/v0953-e2e.py`（`--only <area>` 分节，与 v0952 一致），`tests/targeted.json` 每项登记一个 area。

### 11.3 静态/全量门与 Day-0 Go/No-Go

- 每项开始前做 **Day-0 快照**（不改代码，先核实本稿 `file:line` 与符号/真实行为；行号漂移以符号/功能为准并更新规划证据）：
  - **A-24（最高优先）**：重读 `AgentMemoryStore.exportJSON/importFacts`、`MemoryImportPreviewService.preview` 全部调用点、`MemoryImportPlanCore.makePlan/planHash/applyFacts/undoEligibility`、`AutomationServer+MemoryImport.swift` 与 `AutomationServer.swift:8935-8943`；确认 `MemoryImport.ParsedFact` 字段与 `makePlan` 输入完全够用（不新增字段）；确认导出桥 `/memory/export` 现有文件路径返回被测试依赖（`memory-import-preview-e2e.py:237` 仅 GET markdown）；确认 `MemoryImportPreviewSheet` 的 `initialPath` 入口与 `MemoryImportPreviewFixtureView` 快照不回归。**No-Go**：若 `makePlan`/`applyImport` 需改字段才能保留 pinned/source（该字段已在 `ParsedFact` 与 `applyFacts` 中），先把改动控制在 Service 侧或显式记录；若坏 JSON/未知 schema 导致既有 Markdown 预览测试失败，先跑 `memory-import-preview` 回归。
  - **F-24**：确认 `AppSecretsVault` 加载/写入路径（`ensureLoadedForUse`/`commit`/`isWritable`）与封闭模式 `FileKeychain` 行为；确认 `signedEnvelope` 与 `DPPAdapterSigningCore.parseEnvelope`/`verify`、`tests/tools/dpp-sign-adapter.swift` 字节口径一致（用 harness 互验）；确认 `DPPAdapterStore.exportData` 被 `tests/release-smoke.py:451` 依赖的响应字段；确认 `DPPPublisherTrustSheet` 现有结构可加卡片。**No-Go**：若把密钥放 `AppSecrets` 导致 vault 写入破坏已有 AI Key/同步令牌（`AppSecrets` 编解码回归失败），改为独立 Keychain account `dpp-signing-key-v1`（同一 `KeychainService`，封闭模式同走 `FileKeychain`）并记录；若签名口径与 verify 不一致以 verify/`PluginPackageCore` 为准。
  - **P-25**：核实 `PromotionMetricsImportSheet`、`AutomationServer+Jobs.promotionMetricsImport` 的所有字段被 `tests/promotion-metrics-provenance-e2e.py:130-200` 断言；确认 `PromotionStore.recordImportedMetrics` 同日/来源/窗口逻辑与 `PromotionPost.latestMetrics`/`latestProvenance` 实现；确认 `PromotionStore` posts 持久化 key/`persistPosts` 可被 Service 调用；确认 `DiskStore.saveWithBackup/loadWithBackup` 在封闭 dataDir 下路径。**No-Go**：若旧 apply 响应难以兼容（如 `skipped` 计数含义），保持旧路径输出原字段不变、新字段只增不改旧值；若 undo 记录写盘导致 debounce 与重启测试竞态，改用 `DiskStore` 写后等待或接受测试用显式 flush；若无法可靠判断“同日”跨时区，按现有 `Calendar.current` 语义并在备注说明。
  - **V-25**：确认 `VideoExportQueue` 的 `Payload` 可用 `JSONEncoder` 编码 `TimelineCore.Project` 且大小合理（用一个小工程样本测）；确认 `DiskStore.saveWithBackup`/`loadWithBackup`；确认 `tests/video-export-diagnosis-e2e.py` 对 `exportQueue` 字段/queue 重试/取消的断言与重启行为不冲突（现有测试单实例内不会重启）；确认 `JobDetailView`/`JobControl` 分支插入点。**No-Go**：若 `TimelineCore.Project` 编码体积普遍超 1.5MB，改存 `projectFileURL` + 提示重新打开（`payloadOmitted`），requeue 仅对未超限/可从工程文件重载者；若自重启 E2E 在 CI/锁屏不稳，拆为两段或标环境跳过（`EnvSkip`）。
  - **W-25**：确认 `AgentScheduler.exportJSON/importJSON` 调用点（UI、桥、`backup-e2e`、`automation-pack-e2e`）与 `ContextPackStore.packs` 可读；确认 `TaskDAGCore` 校验函数签名（`AgentScheduler.swift:566-578` 用法）；确认 `TaskTriggerCenter.shared.reload()` 幂等/开销；确认 `AutomationPackService.apply` `entry.trigger` 字段与 `TaskTrigger` 映射。**No-Go**：若 DAG 校验无法在构造前完成，先插入后校验失败则回滚 `restoreTasks(old)` 零写（仍算零写）；若 `builtin` 构造与 `addBuiltin` 语义分歧，先只导入非 builtin 任务并在 JSON 导出保留 builtin（导入跳过 `invalid-builtin`/`builtin-unsupported` 并记录）或显式实现 `addBuiltin` 等价。
  - **I-24**：确认 `ImagePresetPackV2Core` 及 `ImagePresetPackV2Service` 各点（`existingFingerprint` 调用、`Counts` 等值比较、`v0950-e2e` 断言 total/items/assetCount）、`ImageBatchEditSheet` 与 `ImageBatchEditStore.start` 的参数传递、`ImageAdjustPresetStore.preset(named:)` 解析逻辑；确认 `ImageBatchEditOverridesSheet` 不需要联动。**No-Go**：若 `Counts` 加 batch 导致 `v0950` 断言 `total==3` 失败（旧 pack 无 batch 时应仍为 3，若失败先修 `init(sections:)`/decode 默认）；若 `Sessions` 等值/`packHash` 对旧包变化，立即回退到「batch 仅在新 schema version 3 或 manifest 标志位」方案或延后该项并记录。
  - **O-26**：确认 `Sheet` 读取 `SpreadsheetReader.readXLSX` 的行数上限与 `sheetRowNumbers` 含义；确认 `SpreadsheetViewerView.printTable` 在当前 sheet 切换/受保护表的行为；确认 `NSPrintInfo.shared.copy()` 可用与 `PrintCoordinator` 生命周期；生成夹具用 Python zip 写 workbook.xml/sheet1.xml（参考 `tests/v0950-e2e.py make_xlsx`）并核对 Excel/LibreOffice 对 `_xlnm.Print_Area` 的本地化属性（`localSheetId` 0-based）。**No-Go**：若 `readXLSX` 截断行数很低导致打印区域普遍截断，则打印时按需读完整 sheet（有行上限保护）或明确提示；若 HTML 打印 `@page landscape` 不生效，以 `NSPrintInfo.orientation` 为准并文档说明。
  - **B-26**：确认 `BookmarkStore.mergeImportedTree/mergeImported` 调用点（`BookmarkPanel`/`BrowserImportService`/`BackupService`）与 `BookmarkHTMLParser` 测试；确认 `BookmarkImportService.importFromLightFormat` 旧格式列数假设；确认书签面板菜单与 `BookmarkImportDedupeSheet` 不冲突；确认 `BookmarkStore` scope/store 读写与 `replaceForSync` 类似原子替换可行。**No-Go**：若 `merge` 冲突并集标签导致同步/去重测试回归，先只做导出/导入保真 + 合并 tags 修复并把冲突 merge 降为 skip-only 并记录；若 HTML 导出加 `ADD_DATE` 破坏旧 parser 测试，兼容属性顺序/引号并回归 `testBookmarkHTMLParser`。
- 实现完成每项后按 `VERSION-PLANNING` 第 4 节把定向数字记入本稿 §14；全量 harness 只在最终收口跑一次全 SOURCES（构建耗时长，后台等通知）；Debug 构建验收（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`、`CODE_SIGNING_ALLOWED=NO` 作为 xcodebuild build-setting 参数，遵守机器 memory 不并发）；不重跑已绿检查（除非改动触达）。
- 发版只由用户明确说「发」触发；届时按 AGENTS + VERSION-PLANNING：合 main、`scripts/release-gates.sh 0.9.53`（Release 增量+冒烟）、`release.sh 0.9.53`。本版触及 Agent 记忆导入（A-24）、任务导入（W-25）、DPP 适配器导出/信任（F-24）、VideoPro 导出队列（V-25），发版按 §4.2 评估是否跑 190/agent-eval（由发版执行时核定并记录）；不额外要求前台授权。

---

## 12. 风险登记、候补池与完成定义（DoD）

### 12.1 全局风险登记

| 风险 | 影响项 | 缓解/回退 |
|---|---|---|
| JSON 形态/checksum 兼容破坏既有导入或旧导出被拒 | A-24、B-26、W-25 | 双形态解析 + 旧测试回归；checksum 仅新 schema；错误码明确；导出保持旧键名 |
| 私钥泄露/Keychain 授权阻塞 | F-24 | vault Optional 槽、白名单响应、哨兵扫描、仅显式操作读 vault；失败降级 `vault-unavailable`/独立 Keychain account 备选 |
| 导入启用任务/恢复触发造成意外执行或 DAG 环 | W-25 | 白名单字段、不迁移 lastFiredAt、引用校验、环整批拒绝零写、reload 幂等 |
| 队列持久化体积/崩溃循环自动导出 | V-25 | 1.5MB/条、12MB 文件、≤20 条、只标 interrupted 不自动跑、requeue 显式、`.bak` 回退 |
| v2 预设包 schema 改动破坏旧包/旧测试 | I-24 | Optional `batch`、`packHash` 不变、`maxTotal` 放宽、`v0950` 回归、旧版读新包边界文档化 |
| 打印解析错区域导致空白/错误输出 | O-26 | 非法忽略退化 + warning；无 setup 走旧行为；harness 真值 + 桥 applied 摘要；限制文档写明 |
| 指标覆盖/撤销竞争或恢复错误数据 | P-25 | 与旧规则同构 classify；planHash/store 指纹 stale；undo 冲突零写；只影响 metrics/metricHistory；旧字段兼容 |
| 本地化/格式/键冲突/Sheet 规范 | 全部新 UI | 批量前 `rg` 检查新键（省略号/大小写撞键）；en/zh-Hans/zh-Hant；`check-localized-formats`；`DesireSheetScaffold` 基线不退化；只用 `.tint`/`AppPrefs.defaults` |
| 构建机时/并发/长时测试 | 流程 | 批 1 纯逻辑分段；批 2/3 定向；不并发 xcodebuild/harness；长构建后台等通知；不在构建期间改仓库；新桥端点集中 `AutomationServer+V0953.swift` 避免主文件大改（机器 memory） |
| 未发版修复混入/回归 | 基线 | 基线 `49276f39` 已发版回填、工作区 clean；本版不改 URLBar/WebApp 全屏/Agent 窗口 titlebar 逻辑 |

### 12.2 候补池（未进入本版，后续逐步完善）

- B-26 后续：书签与阅读列表互转、书签快照版本历史、导入大包流式进度、书签导出格式（含附件/图标）。
- A-24 后续：记忆画像/摘要可选恢复（合并策略）、记忆分类统计筛选、技能版本标签/批量导出包、按任务模型路由/降级链。
- F-24 后续：批量更新检查中心 UI、DPP Studio 草稿导入/导出、签名包分发文档与网站画廊校验、发布者身份（多密钥）管理。
- W-25 后续：任务分组/标签/搜索、任务模板库、Webhook 条件 UI、运行历史对比、folder/feed 触发迁移（需路径映射 UI）。
- V-25 后续：工程多标签切换器、工程内标题/路径修复、草稿自动清理策略、导队列优先级/并发配置、队列与 Jobs 统一历史视图。
- I-24 后续：批量修图 Job 详情逐项列表化、多格式批量导出队列、修图前后对比视图、批量 EXIF 预设、批量水印与批量修图预设合并迁移。
- O-26 后续：页眉页脚 `oddHeader/oddFooter` 解析、标题列横向重复、fitTo/scale 实际缩放、多区域分页增强、图表/透视删除引用重写、工作表复制保留关系/图表。
- P-25 后续：健康检查定时提醒、竞品/提及来源健康、运营洞察（`PromotionInsights`）页面展示、指标导入多文件批处理/历史视图。
- 既有候补：DPP 更新渠道/批量更新（需评估同步域）、审批策略模板/MCP 写操作预览、任务条件触发 UI、ImagePro 任务链模板、P/运营平台 L2–L4（需真实授权与测试账号）、书签/历史导入导出统一报告历史。
- 所有候补只保留在规划/backlog，不是本版承诺；进入后续版本前重新 grep/读码取证。

### 12.3 规划/实施 DoD

- 规划阶段（本提交）：只改 `docs/ROADMAP-0.9.53-PLAN.md`、`docs/ROADMAP.md`、`docs/README.md`、`docs/ROADMAP-BACKLOG.md`；无代码/测试/本地化/构建改动；`git status` 只含这几份文档；不推送/不合 main/不发版。
- 实施阶段每项 DoD：Core harness 全过并登记 `tests/run.sh` SOURCES；定向 E2E 新增并登记 `tests/targeted.json`；静态门（`check-routes`、`check-conventions`、`check-sheet-scaffold`、localization/format、`check-targeted`、`check-capture-actions` 工具名不变）通过；五维证据与偏差写入本稿 §14；独立提交（一功能一提交，别混）；Debug 构建成功；不新增未声明依赖/同步域/工具名；失败/回退路径有测试证明零写。
- 版本收口 DoD：八项全部验证或按裁剪规则显式记录短缺；全量 harness 数字、定向 E2E 数字、Debug 构建、回归记录进 §14；然后等待用户「发」走发布流程。

---

## 13. 规划检查记录（2026-12-25）

- 基线：工作区 `main` = `49276f39`（`docs(v0.9.52): backfill post-release records`），clean；v0.9.52 已发版（tag `v0.9.52` → `3ee9f252` / 构建 693 / 闸门回执 `c246d118`）；`origin/main` 同步。未改任何产品代码/测试/CI/本地化；只读 grep/读码核对并给 `file:line`；四组 Explore 子代理调研结果均经本机 grep/读码复核。
- 候选 ID 核对（避免与历史重复）：`B-26`、`A-24`、`F-24`、`W-25`、`V-25`、`I-24`、`O-26`、`P-25` 全仓 `docs/*.md` 未使用；八主题各 1 项；⑪ 由 F-24 承担，⑫ 无改版、⑬ 无 Rust 改动。
- 既有机制复核（避免重复立项）：
  - 书签：`BookmarkStore.swift:549-624,443-485`、`BookmarkHTMLParser.swift:48-68,98-112`、`BookmarkImportService.swift:59-108,190-203`、`BookmarkImportDedupe.swift:27-77`、`BookmarkImportDedupeSheet.swift`、`BookmarkPanel.swift:122-138,510-522`、`AutomationServer.swift:579-589,18939-18978`、`BackupService.swift:266-297`、`BrowserImportService.swift:213`、`tests/main.swift:9698-9767` → 导出字段缺 tags/ADD_DATE、合并丢 tags、无可移植预览/undo。
  - 记忆：`AgentMemoryStore.swift:633-668,702-820`、`MemoryImportPreviewService.swift:80-236`、`MemoryImportPlanCore.swift:33-51,419-523`、`MemoryImport.swift:21-66`、`MemoryKB.swift:38-99`、`MemoryImportPreviewSheet.swift:90-110,459-467`、`AutomationServer+AgentData.swift:960-965`、`AutomationServer.swift:8935-8943`、`AutomationServer+MemoryImport.swift:143-166`、`MemoryModels.swift:4-44,221-229`、`tests/memory-import-preview-e2e.py` → exportJSON 对象 vs importFacts 数组、预览仅 Markdown、Sheet 仅纯文本。
  - DPP：`DPPAdapterSigningCore.swift:10-76`、`PluginPackageCore.swift:185-196`、`tests/tools/dpp-sign-adapter.swift:19-45`、`DPPAdapterStore.swift:435-456,489-525,563-580,647-663`、`DPPDownloadRulesEditing.swift:156-172`、`DPPAdapterTrustStore.swift:10-72`、`DPPPublisherTrustSheet.swift:7-110`、`DPPSettingsSection.swift:606-623`、`AppSecrets.swift:11-54`、`AppSecretsVault.swift:24-55,135-230`、`AutomationServer.swift:1503-1504,1534,3991-4010,4184-4198`、`tests/dpp-adapter-signing-e2e.py` → 无应用内密钥/签名导出。
  - 任务：`AgentScheduler.swift:24-152,365-395,667-750,784-830,1391-1395,301-320`、`AutomationPackCore.swift:48-68,106-133`、`AutomationPackService.swift:96-122`、`ContextPackStore.swift:14-55`、`AgentTasksView.swift:104-105,499-518`、`AutomationServer.swift:496-497,6930-6939`、`tests/automation-pack-e2e.py:45-90`、`tests/backup-e2e.py:107-151` → JSON 往返缺字段、pack apply 丢 trigger 且无 reload。
  - VideoPro：`VideoExportQueue.swift:4-7,12-135,198-214`、`VideoProCommands.swift:796-797,2532-2559,3016-3022`、`MultiTrackEditorView.swift:1330-1478`、`VideoEditorStore.swift:3737-3760,4367-4369`、`JobControl.swift:7-70`、`JobDetailView.swift:94-150`、`VideoExportVerification.swift:198-225,248-340`、`JobStore.swift:19-20,34-40`、`tests/video-export-diagnosis-e2e.py` → 队列仅内存、无队列 UI、无 videopro Job 分支。
  - ImagePro：`ImageBatchEditManifestCore.swift:26-60,167-169`、`ImageBatchEditStore.swift:111-149`、`ImageBatchEditSheet.swift:9-10,91-106`、`ImageBatchEditOverridesSheet.swift:234-238`、`ImageProPresetStore.swift:6-40`、`ImageExportPresetStore.swift:5-40`、`ImagePresetPackV2Core.swift:7-23,36-160,194-350`、`ImagePresetPackV2Service.swift:161-179,206-330,503-615,706-888`、`ImagePresetLibrarySheet.swift:22,91-150`、`tests/v0950-e2e.py:257-330` → 无 batch 预设/v2 无 batch 段。
  - 办公：`SpreadsheetViewerView.swift:752-756,806-845`、`SpreadsheetReader.swift:24-39,74-96,179-195`、`SpreadsheetStructureCore.swift:48-72`、`XLSXFormulaRewriteCore.swift:642-654,728-729`（全仓无 pageSetup/printOptions/pageMargins/Print_Area/Print_Titles 解析）、`tests/v0950-e2e.py` make_xlsx 夹具、`tests/xlsx-structure-e2e.py`、`tests/spreadsheet-writeback-e2e.py` → 打印忽略页面设置。
  - 运营：`PromotionMetricsImport.swift:11-39,41-160,284-306`、`PromotionMetricsImportSheet.swift:12-26,56-60,109-166,168-219`、`PromotionStore.swift:37,998-1029,1111`、`AutomationServer+Jobs.swift:907-991`、`AutomationServer.swift:1458-1460,3340-3344`、`MetricProvenanceCore.swift:154-200,223-289`、`PromotionPost.swift:67-75,110-120,164-165`、`PromotionPostRevisionCore.swift:20-32`、`tests/promotion-metrics-provenance-e2e.py:130-200`、`tests/main.swift:3734-3777` → 预览无旧→新对比、覆盖无快照/无 undo。
- 与上一版/历史未冲突：v0.9.52 已发版并在 main；未复用其已交付功能作为本版成果；未改历史规划稿；未写入 `[Unreleased]` CHANGELOG（规划阶段按规则不写）；未改 `tests/targeted.json`/`Localizable.xcstrings`（实施时再写）；新 area 名（`bookmark-portable`/`memory-json-backup`/`dpp-signed-export`/`task-portable`/`video-export-queue`/`image-batch-presets`/`xlsx-print-setup`/`promotion-metrics-diff-undo`）与 `tests/targeted.json` 现有 432 area 无冲突。
- 下一步：等待用户确认或说「开始」后按批 1→2→3 实施（新建 `feat/v0.9.53` 分支）；本规划 commit 不推送。

---

## 14. 实施记录（2026-12-25，feat/v0.9.53，实施阶段）

- **分支/基线**：自 `main` `49276f39` 切 `feat/v0.9.53`；规划提交 `1afec3f0`（未推送）；实施全部在 `feat/v0.9.53` 工作区，分项提交（见 `git log feat/v0.9.53`），未推送/未合 main/未发版。
- **批 1（八 Core，独立提交）**：`BookmarkPortableCore.swift`、`MemoryPortableCore.swift`（+ `MemoryImportPlanCore.Failure` 三新码）、`DPPAdapterSigningCore` 本地签名扩展、`TaskPortableCore.swift`、`VideoExportQueueCore.swift`、`ImageBatchEditPresetCore.swift`、`XLSXPrintSetupCore.swift`、`PromotionMetricsImportPlanCore.swift`；全部加入 `tests/run.sh` SOURCES；`tests/main.swift` 新增 `testV0953Core()` 覆盖八项真值表。
- **批 2/3（接线 + UI + 桥 + 本地化）**：B-26 `BookmarkPortableService`/`BookmarkPortableImportSheet`/`BookmarkPanel` 菜单/`BookmarkStore` 导出改走服务 + `mergeImportedTree`/`mergeImported` 保留 tags + `replaceForPortableApply` + `BookmarkHTMLParser.flatEntries`/`ADD_DATE` + `BookmarkImportService` 保真；A-24 `AgentMemoryStore.exportJSON` 产 `desire-memory/1`（空档案也产合法 pack）与 `importFacts` 双形态、`MemoryImportPreviewService` JSON/自动判型/profile 摘要、`MemoryImportPreviewSheet` `.json`/粘贴 JSON/格式 chip、`AgentMemoryView` Export 菜单 JSON Backup、桥 preview/export inline；F-24 `AppSecrets.dppSigningKey`、`AppSecretsVault` ensure/rotate/publicInfo + 自动信任、`DPPAdapterStore.exportSignedPackage`、`DPPSettingsSection` 签名导出菜单、`DPPPublisherTrustSheet` My Signing Key、桥 signing-key + export signed；W-25 `AgentScheduler` v2 导出/`importPortable`/`importJSON` 兼容、`AutomationPackService` 恢复 deeplink trigger + reload、`AgentTasksView` 提示、桥 import 响应扩展；V-25 `VideoExportQueue` 持久化/加载中断/requeue/clearFinished/cancel 保留 payload/`VideoExportQueueSheet`/`MultiTrackEditorView` Queue 入口/`JobDetailView`+`JobControl` videopro 分支/桥 exportqueue 新 op + 无编辑器可用；I-24 `ImageBatchEditPresetStore`/Batch Edit Sheet 预设菜单/`ImageBatchEditStore.start` 内联 JSON/`ImagePresetPackV2Core`+`Service` batch 段/桥 3 端点；O-26 `XLSXPrintSetupCore`/`SpreadsheetReader.printSetup`/`SpreadsheetViewerView` 打印按设置/桥只读端点；P-25 `PromotionStore.applyImportedMetrics`/`undoImportedMetrics`、`PromotionMetricsImportService`、Sheet 重写、桥 preview/apply/undo/undo-status + `/promotion/metrics/import` 兼容扩展；新桥端点集中在 `App/AutomationServer+V0953.swift`（`v0953EndpointCatalog` 进 `GET /` 目录），三语键通过 `Localizable.xcstrings`，AX 按规划命名。
- **验证数字**：
  - 全量 harness：**10896 项，失败 0 项**（含 `testV0953Core` 八节）；`tests/run.sh` 末尾静态门全过（本地化 11600 键 / 格式 1453 键 0 问题、What's New 58 最新 0.9.52、工具 351 不变、conventions 2153 零违规、Sheet 200/200、targeted 440 面、routes 清单通过、capture-actions/video-pro-actions PASS）。
  - 新定向 E2E（`tests/v0953-e2e.py`，封闭 hermetic 实例 + 桥，无前台/无联网）：**135/135** — bookmark-portable 20/20、memory-json-backup 20/20、dpp-signed-export 15/15、task-portable 19/19、video-export-queue 16/16（自重启同 dataDir）、image-batch-presets 14/14、xlsx-print-setup 11/11、promotion-metrics-diff-undo 20/20。
  - Debug 构建：`xcodebuild … -configuration Debug build CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO` → **BUILD SUCCEEDED**（arm64，exit=0）；改动文件零新增警告（仅存量 3 条 warning 在未改文件）。git diff 含 `Localizable.xcstrings` +2250 行。
  - 桥 / 文档：`docs/BRIDGE.md` 新增「v0.9.53 新端点与字段（2026-12-25）」；`docs/AGENT-HISTORY.md` 新增 v0.9.53 实施沉淀；`CHANGELOG.md` `[Unreleased] › Added` 八条（`scripts/changelog.py verify` 通过）；`docs/ROADMAP-BACKLOG.md` §2.18 已登记。
- **偏差/边界**：
  1. 新 UI（BookmarkPortableImportSheet、VideoExportQueueSheet、MemoryImportPreviewSheet 新增区、DPP My Signing Key、Batch preset 菜单、PromotionMetricsImportSheet、AgentMemoryView Export 菜单、AgentTasksView 提示）未逐一面做 AX 自动化/离屏快照；已用 `DesireSheetScaffold`、编译通过并由桥/核心 E2E 覆盖业务流（与计划中「可复用 fixture 就拍」的软要求相比有短缺，记为后续打磨）。
  2. `xlsx-print-setup` 只读桥断言 + harness 真值（`makeTable`/`printHTML` 多区域/标题列/转义/截断）；Viewer 打印路径按 setup 生效已编译但未在 E2E 里真实弹打印对话框（无前台/需要打印对话）。
  3. `image-batch-presets` 未跑真实图片批量导出流程（桥 + v2 包往返 + harness 已覆盖操作/计划/应用/撤销）；`ImageBatchEditSheet` 预设套用逻辑只经编译与核心覆盖。
  4. W-25 同名任务按规划 skip（不做 replace 策略）；V-25 `requeue` 目标已存在时不覆盖，由 `VideoExportAttempt` 报 `output-conflict`；`failed` 重启后只 `retry` 不 `requeue`（按规划）。
  5. A-24 空档案导出为合法的 `desire-memory/1`（`count=0`、空 facts，导入按 `empty-facts` 拒绝）；`desire-memory/1` 可解码但 checksum 不符按 `invalid-pack` 拒绝；仅当 pack 结构本身解码失败而 `facts` 数组仍可读时降级为 legacy-object 并记 `checksum-not-verified` warning（手工删字段容错）。
  6. `DiskStore` 新增 `saveRawDataWithBackup`/`loadRawData`/`loadRawDataBackup`（通用能力，用于 V-25 队列与 P-25 undo 的原始字节 + `.bak`），未改既有 `saveWithBackup` 语义。
- **未做/顺延**：`run-190`、`agent-eval`、perf、What's New 0.9.53 与双架构 Release 闸门/发布等用户明确说「发」后执行；规划稿 §15 待发版回填。
- **提交**：见 `feat/v0.9.53` 分支 `git log`（分项提交：Core / 各功能接线与测试 / 文档）；未推送。

---

## 15. 发版记录（2026-12-25）

- 用户说「发」。`feat/v0.9.53` 快进合入 `main`（`1afec3f0` → `46c6ff15` 实现与测试 → `75efe0c9` 文档回填 → `3f62fd82` What's New 0.9.53 与三语）；`scripts/release-gates.sh 0.9.53` 回执提交 **`11056de5`**（`releaseBuild=passed` 增量 Release 构建通过、警告 11 条非阻塞；`smoke=passed` 48/48；`harness/190/agentEval/perf` 按闸门口径 skipped，harness 由 release.sh 复跑）。补 What's New 0.9.53（4 条亮点：书签与记忆备份、适配器签名与任务配置、导出队列与批量修图预设、表格打印与指标新旧对比；+8 三语键，本地化 11608 键、What's New 59 条最新 0.9.53）。
- `scripts/release.sh 0.9.53` 创建并推送 `release/v0.9.53`，冻结提交 **`5bb2e2597cbff514c0e3630e347020654dd89a25`**（版本 0.9.53 / 构建 694）；脚本内 harness **10896/0**、本地化 **11608** 键、What's New **59** 条最新 0.9.53、Rust fmt/clippy/test 全过；website zh/en `softwareVersion`、`llms.txt`、`sitemap.xml` 版本同步断言通过。
- 稳定自签 `Desire Local Signing`（`~/.config/desire-signing/env.sh`，未启用已吊销 Apple 证书）双架构 Release 成功（各 11 条非阻塞警告）：arm64 **86,949,569 B** `03b818f2791deec205b1602a26c567c8bb64cf297d5ddf1d3aec6459723ac4b7`；x86_64 **91,482,593 B** `e442ea2b85ec8250fb940c4385e11ffab27eb604f90448f95e5a68fe1bea7e38`；`SHASUMS256.txt` 195 B `cf1fd1a275d67f7d2eb56cd1e07fc2d77193584907559bc8085448ad9bfefa99`；`rollout.json` 35 B `4f2cd75827d4c409ffe1e7ea54bff39bce2a1ed09f3170e89f1fb368298017d1`。无 Rosetta 跳过 x86_64 sidecar/CLI 执行握手，架构与签名已校验；上传回验 arm64/x86_64/SHASUMS 三方 digest 一致、解包版本 0.9.53 / 架构正确。
- tag `v0.9.53` → `5bb2e2597cbff514c0e3630e347020654dd89a25`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.53 ；`release/v0.9.53` 已合回 `main` 并推送（tag 与 release 分支均指向 `5bb2e259`）。发布过程未触碰 `/Applications/Desire.app`；未跑 190 全量/agent-eval/perf（本版改动为八项独立功能面的新 Core/UI/桥，未改浏览器/Agent 回合循环/启动路径；新定向 E2E 135/135 与 harness 10896/0 已覆盖当版改动面，按 §4.2 记 skipped）。
