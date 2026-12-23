# v0.9.51 规划稿（2026-12-24）—— 接得稳 · 查得清 · 带得走

> **状态**：**已发版（2026-12-24，tag `v0.9.51` → `2222a668` / 构建 692 / 闸门回执 `ba202eb5`）**。分支 `release/v0.9.51` 已冻结并合回 `main` 推送；八项实现与验证见 §14、发版记录见 §15（harness 10757/0、定向 E2E 87/87、稳定自签双架构 Release 各 6 条警告非阻塞、冒烟 48/48）。规划提交见 `main` `be86a6da`。
> **基线**：v0.9.50 已发版（2026-12-22，tag `v0.9.50` → `80a81418` / 构建 691 / 闸门回执 `1248facb`）；`origin/main` = `6c8c1080`（发版回填）。当前工作区 `main` = **`440e9be1`**，领先 `origin/main` 18 个未发布提交，含本版**先行专项**（见 §0.5）——APIDebug 工作台重做、Web Apps 悬浮球整理（拖拽排序/编辑/滑动）、地址栏 `desire://` 高亮、视频播放器悬浮控制条与捏合缩放、Agent 能力页性能与 Agent 窗口原生 `NavigationSplitView`/每页原生 toolbar/侧栏/大纲/快捷行。本稿按 `440e9be1` 逐项 grep/读码复核，确认无重复机制后立项。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) §2.14（F-21 保留候补）、§2.15、§3.1/§3.2 后续方向、[ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md)、[VERSION-PLANNING.md](VERSION-PLANNING.md)。分析/候补只作取项辅助，不是事实结论或范围约束；合理候选未进本版仍登记候补池（§12.2）。
> **版本号规则**：0.9 段内按 patch 排 `0.9.51`；planning 提交只在文档/索引，不预占实现。
> **主题**：八主题各 1 项（① **B-24** Web Apps 配置迁移包 / ② **A-22** 侧栏会话全文搜索与命中跳转 / ③ **F-21** Agent 任务页归属与显式交还/收尾（**P0 旗舰**）/ ④ **W-23** 定时任务/工作流夏令时（DST）风险预览与报告 / ⑤ **V-23** VideoPro 全局 Look 库导入/导出包 / ⑥ **I-22** ImagePro 批量水印逐图参数覆盖 / ⑦ **O-24** XLSX 工作表保护识别、只读降级与写回保留 / ⑧ **P-23** 运营日历 ICS 导入对照与只读外部事件层）。贯穿 ⑨ 可靠性/质量与 ⑩ 可发现性随所有条目交付；⑪ DPP 本版无功能变更；⑫ Website 本版无改版（发版时只做版本/下载/SHASUMS/What's New 同步）；⑬ desire-tools 本版无 Rust 改动。
> **核实先于规划（已核实存在，不重复立项）**：Web Apps 安装/编辑/排序/启动器/Manifest 更新（`WebApp.swift:8-34`、`WebAppStore.swift:12-260,313`、`WebAppsPanel.swift:40-105`、`AutomationServer.swift:1016-1032`、`AutomationServer+WebAppsOrganize.swift:10-79`）；会话搜索基础设施（`ConversationStore.swift:94-180` 的 title+live+archive 检索与 snippet、`AgentPanel.swift:1754-1795,2389-2391` 的 `.agentJumpToMessage` 跳转、`AgentHistoryListView.swift:202-220,590-608` 的 300ms 防抖）；页面接管锁/Peek/快照代际（`PeekCenter.swift:21-62,64-208`、`PageObservationCache.swift:71-85`、`PageSnapshotLedger.swift:8-35`、`BrowserToolProvider+Execution.swift:258-281`、`AgentScheduler.swift:184-198`）；任务时区与批量偏移（`TaskCalendar.swift:5-104`、`ScheduleTimeZoneCore.swift`、`AgentScheduler.swift:1861-1871`、`WorkflowScheduleSheet.swift`、`AgentTasksView.swift:1340-1350`）；工程 Look 迁移包与全局 Look 库（`VideoColorLookPackCore.swift:5-55`、`VideoColorLookPackService.swift:46-240`、`VideoLookLibraryCore.swift:4-146`、`VideoLookLibraryStore.swift:7-230`、`ColorLookSheet.swift:23-45`）；批量水印 manifest/预设包（`ImageBatchWatermarkManifestCore.swift:4-146`、`ImageBatchWatermarkStore.swift:175-360`、`ImageBatchWatermarkSheet.swift:6-154`、`ImageWatermarkPresetPackService.swift`）；XLSX 读取/按格补丁/结构服务/备份（`SpreadsheetReader.swift:12-162`、`SpreadsheetXLSXWriter.swift:169-239,499-640`、`SpreadsheetStructureCore.swift:48-134`、`XLSXSheetStructureService.swift:52-211`、`BrowserToolProvider+DOMTools.swift:5250-5362`）；运营日历 `.ics` 导出与内部冲突报告（`PromotionCalendarICSCore.swift`、`PromotionCalendarICSService.swift:25-95`、`PromotionCalendarICSExportSheet.swift:6-130`、`PromotionCalendarConflictService.swift:5-24`、`PromotionCalendarSection.swift:82-96`）。以上仅作复用基础，本版只补明确缺口。
> **不做**：不新增同步域（服务端 19 域白名单固定）；**不新增 Agent 工具名**（各条只扩展现有桥/UI/参数或新增只读桥端点，F-21 由任务结束钩子/显式 UI/桥触发）；不重开 App Sandbox；不引入第三方依赖；不做 Website 改版；不做 Rust/desire-tools 变更；不自动覆盖用户源文件；不把未确认的预览变成写操作；不自动发布/删除/改期。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| # | 主题 | 基线成熟度（2026-12-24 `440e9be1`） | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础能力 | 高：Web Apps 可安装/编辑/拖拽排序/启动器/Manifest 更新；**无**配置导出/导入/冲突预览；所有站点登录数据只能重登 | **B-24** Web Apps 配置迁移包（JSON pack，排除站点数据；预览/冲突 skip·replace/应用/一步 undo；不重建启动器） | Web Apps 图标/启动器资产迁移、按选择导出、批量迁移报告 |
| ② | Agent 基础能力 | 高：会话/记忆/技能/审批/历史；`ConversationStore.search` 能搜标题+正文+归档；侧栏搜索**只过滤标题**，无命中定位 | **A-22** 侧栏会话全文搜索（标题+活消息+压缩归档）→ 命中片段/角色/计数 → 点击跳转该会话该消息并打开查找框 | 搜索过滤（角色/日期/工具）、相关度排序、搜索历史、全窗口复用 |
| ③ | 浏览器 + Agent 融合 | 高：`SurfaceLock`/Peek/快照代际/ref 失效；**无**任务级页面账本、agent/user 归属、显式交还/收尾；只有 Peek 临时锁 | **F-21**（**P0 旗舰**）任务页归属账本 + 显式接管/交还（交还后旧 ref 失效/需重观察）+ 收尾计划（keep/close，用户页永不关闭）+ 任务页 Sheet/桥 | 多窗口任务工作区模板、跨重启会话恢复后的页面重认领、收尾策略预设 |
| ④ | 自动化 | 高：任务/工作流五模式、时区编辑/批量偏移（v0.9.50 W-22）、补跑；`TaskCalendar` 直接交给 `Calendar` 归一化，**无** DST 缺口/重叠识别与报告 | **W-23** DST 风险预览与报告：下一次运行窗口内 gap-shift / ambiguous 检测、任务风险徽标、报告 Sheet、只读桥；不改调度时钟语义 | 用户可选 fold 策略/自动规避、跨时区工作日历、节假日 |
| ⑤ | VideoPro | 高：全局 Look 库（v0.9.50 V-22）本地持久化 + LUT 管理；工程 Look 已有跨工程迁移包；**全局库无导入/导出** | **V-23** 全局 Look 库目录包导出/导入：manifest+looks+LUT 资产哈希、预览/冲突（rename·replace·skip）/容量门禁/一步 undo | 全局 Look 缩略图、按片段类型筛选应用、Look 标签与搜索 |
| ⑥ | ImagePro | 高：批量水印 manifest/失败补跑/取消/预设目录包 v2；manifest 只有单一 `operation`，**无逐图覆盖** | **I-22** 批量水印逐图参数覆盖：`Item.override` Optional 持久化、预计参数解析、运行/补跑按项生效、覆盖编辑 Sheet 与桥 | 逐图位置可视化拖拽、任务链模板、预设继承 |
| ⑦ | 办公能力 | 高：XLSX 读写/条件格式/结构增删改名/隐藏可见性/公式安全重写；**全仓无 `sheetProtection`/`workbookProtection` 处理**，保护表可被编辑与写回 | **O-24** 识别 sheet/workbook 保护、Viewer/结构操作/Agent 写回 fail-closed `sheet-protected` 零写、保留原保护 XML | 单元格级锁定/解锁编辑、workbook 保护细分、密码输入解锁（需明确加密边界，不承诺破解） |
| ⑧ | 运营能力 | 高：日历/冲突/ICS 导出/提醒/审计；ICS **只导出不导入**，无法对照外部日历，无外部只读事件层 | **P-23** 运营日历 ICS 导入对照（解析/匹配/冲突报告，零写）+ 可选只读外部事件层（独立文件、可清除、不并入本地条目） | RRULE 展开、多外部日历、双向写回（需显式授权与冲突确认） |
| ⑨ | 可靠性/质量 | 每版随交 | 所有项目五维证据（声明/配置→执行接线→可见结果→持久/重开→异常恢复）+ Core harness + 定向 E2E + 回归；fail-closed；零写回滚 | 持续 |
| ⑩ | 可发现性 | 每版随交 | 新 UI 进 Sheet/菜单/工具栏、AX 标识、三语 Localizable；新桥端点进 `ep(...)`/`docs/BRIDGE.md`/`tests/check-routes.py`；新 Sheet 用 `DesireSheetScaffold`；`tests/targeted.json` 登记新面积 | 后续批次继续 |

### 0.2 范围守卫与容量裁剪

- **必做（不可整项裁）**：八主题各 1 项；F-21 作为 P0 旗舰先做 Day-0 与回归基线；每项必须是真实用户闭环（不是只加按钮或只加只读接口）。
- **可裁剪顺序（容量不足由后往前顺延，须在主题地图/实施/发版记录明确记录，不得静默缺主题）**：P-23 → B-24 → W-23 → V-23 → I-22 → A-22。F-21、O-24 不整项裁；若 Day-0 发现风险超出：
  - F-21 缩为「任务页账本 + 显式接管/交还 + 收尾 keep/close 计划 + Agent 主工作台 Sheet/桥 + 工具闸」，Peek 集成/多入口可顺延但不得宣称完整覆盖三入口；用户页永不关闭与交还后旧 ref 失效不可裁。
  - O-24 缩为「sheetProtection 识别 + Viewer 只读降级 + 保存/editDocument 写回拒绝零写 + 保留原保护 XML」；`workbookProtection lockStructure` 的结构操作细则可顺延但不宣称。
- **本版明确不做**：
  - B-24 不迁移/导出 Cookie、站点存储、历史、下载、密码、会话；不重建启动器/图标文件；导入不自动打开应用、不联网抓 manifest；不覆盖同 URL 现有应用，除非用户逐行显式 `replace` 且可 undo；pack 文件损坏/超限/校验不符即整包拒绝。
  - A-22 不改聊天消息正文/流式 UI；不做语义/向量搜索；不读 base64 附件正文；不改变工具 `searchConversations` 与 `GET /conversations/search` 的既有返回字段/语义；不修改历史页现有搜索行为；不建持久化索引文件。
  - F-21 不改浏览器标签核心生命周期；不自动关闭未记录/用户拥有/用户接触过的页面；不新增工具名/同步域；不把所有标签纳入锁（旧会话/未记录标签行为保持不变）；不替代 DPP 自己的审批/票据流程；不存储页面正文或带 query/fragment 的完整 URL。
  - W-23 不改调度器时钟、补跑、`ScheduleDue`、任务执行语义；不自动修改任务时间/时区；不把 DST 报告变成自动修复；`everyMinutes` 不做偏移/规避。
  - V-23 不做云同步/团队库/在线市场；不导出工程 `.dtl`/工程内 Look 引用；不导出绝对路径或 LUT 二进制以外资产；不自动应用到时间线片段；不改既有工程 Look 迁移包格式/端点。
  - I-22 不覆盖源图；不改输出目录/命名规则；运行中的作业不允许改覆盖（`job-active`）；不改变基础批次默认参数语义；不新增 Agent 工具名（仅扩展既有 `batchWatermarkImages` 参数可另评估，默认不加）。
  - O-24 不实现密码校验/破解/解除保护；不修改保护哈希；不处理 IRM/加密工作簿/只读文件系统锁以外的文档加密；不提供保护创建 UI；不把降级宣称为加密安全边界。
  - P-23 不自动改期/写回本地日历；不展开 RRULE/RDATE/EXDATE（标记不支持并跳过/提示）；不访问网络 CalDAV；不把外部事件并入草稿/已发帖/战役/Runbook；不自动发布或通知外部事件。

### 0.3 已拍板 / 默认决策（用户未另行指示按此执行）

- 版本规划遵循 `docs/VERSION-PLANNING.md`：八主题各 1 项、贯穿随交、每项独立提交、不推送/不发版；本规划阶段只写文档与索引。
- **B-24**：单文件 JSON `.desirewebapps`，schema `desire-webapps-pack/1`，上限 500 应用 / 1 MB；导出仅 `name/startURL/shareSession/manualOrder?/manifest 安全快照`，校验 `startURL` http/https、无凭据、长度；`checksum = SHA-256(canonical apps JSON)`；预览按规范化 `startURL` 分类 `new/unchanged/conflict/invalid`，`conflict` 默认 `skip`、逐行可选 `replace`（保留既有 id/隔离数据仓/启动器路径）；应用要求 `planID + confirm:true`，再次校验 pack hash 与 store fingerprint（不符 `stale-plan` 零写）；一次内存 undo 恢复完整配置快照（不清 WebKit 数据仓、不删启动器文件）；全流程零网络。
- **A-22**：查询 trim 后 2–120 字符，大小写/变音不敏感子串；扫描标题+活消息+归档消息（归档走现有 10s 缓存/只读），标题命中优先、其次按会话 `updatedAt` 降序，会话内活消息倒序（新→旧）再归档倒序；最多 30 个会话、每会话 3 条消息命中、每条会话计数封顶 99、总命中封顶 999；侧栏 250ms 防抖 + 取消旧任务 + 后台快照计算，结果按 `conversationID/messageID` 保持选中；点击消息命中先加载会话再发 `.agentJumpToMessage`（复用现有 `conversationID/messageID/query` userInfo），标题命中仅切换会话；多选模式禁用搜索框；不改 `ConversationStore.search` 既有行为，新增只读桥 `GET /conversations/search/hits` 复用同一 Core 输出详细命中。
- **F-21**：任务页账本只记录「Agent 本次会话打开的标签」`openedByAgent=true, owner=agent` 与「Agent 碰过/Peek 锁过的既有标签」`owner=user, openedByAgent=false`；**仅**满足 `openedByAgent && owner==agent && state==active && !keepOnFinish && !userTouched && !needsReobserve` 的标签才进入 `close` 计划；其余一律 `keep`（用户页永不关闭，不确定即保留）；收尾前必须 `dryRun`/确认 Sheet 展示 close/keep 计划，桥执行要求 `confirm:true` 且计划过期（会话/标签变化）`finish-stale-plan` 拒绝；接管状态 `userTakeover` 下 Agent 变更类工具被拒绝（`Error: page-taken-over`），交还后调用 `PageObservationCache.invalidate(cause:"handback")` + `PageSnapshotLedger.invalidate(cause:"handback")`（旧 ref 走既有 `stale-ref`，不覆盖 v0.9.50 错误文案），`needsReobserve=true` 在下一次成功观察/导航后清除；账本作为 `Conversation.taskPageLedger: TaskPageLedger?` Optional + 手写 `decodeIfPresent`，旧会话缺键 nil；加载/会话切换时找不到 live 标签的条目标 `orphaned` 且永不据此执行关闭；Peek `present()` 记 `userTakeover`、`resolve()` 记交还并失效快照，SurfaceLock 既有检查保持在前、既有错误文案不变。
- **W-23**：新增纯逻辑 `ScheduleDSTCore`（Foundation-only）：对 `daily/weekly/monthly/once` 生成给定任务未来 8 次运行（或 365 天窗口内较早者），结合 `TimeZone.nextDaylightSavingTimeTransition` / 偏移变化检测 gap（春季不存在本地时刻）与 overlap（秋季重复本地时刻），用 `Calendar` 实际解析结果对照分类 `normal/gap-shifted/ambiguous-first/ambiguous-second/none`；`everyMinutes` 标 `interval-unaffected`；非法时区沿用 `resolvedTimeZone` 回退并标 `timezone-fallback`；报告只读、零写、不改变 `TaskCalendar.upcoming` 输出。任务卡/工作流排程预览出现风险时显示橙色徽标/行内提示；任务页 toolbar 增加「DST Report…」Sheet（可按 only-risks 过滤，不对任务自动改值）；桥新增只读 `GET /agent/tasks/dst-report`（可选 `taskID`/`days`）。
- **V-23**：新增全局库目录包 schema `desire-video-look-library-pack/1`（`manifest.json` + `looks.json` + `luts/<sha256>.cube`），复用 `VideoColorLookPackCore` 的哈希/校验思路但不改工程包 schema `desire-video-color-look/1` 与既有 `/video/color-look-pack/*` 行为；上限 100 Look、名称 ≤40、单 LUT ≤4 MB、总 LUT ≤16 MB、manifest ≤64 KB、looks.json ≤1 MB；导出全部全局 Look，不写绝对路径/源工程信息；预览校验 schema/版本/哈希/路径穿越/符号链接/重复名/容量（`new/identical/conflict/invalid`、`capacity-exceeded`）；冲突默认 `skip`，可选 `rename`（`VideoLookLibraryCore.uniqueName`）或逐行显式 `replace`；应用要求 `planID + confirm:true`，先把通过校验的 LUT 以临时文件 + SHA 校验复制进 `VideoProLUTs`，再原子写 `library.json`（`VideoLookLibraryStore` 既有 `.bak` + 读回），任一步失败回滚并清理新增未引用 LUT；一步 undo 恢复导入前 Look 快照并只删除本次新增且不再被引用的 LUT；不参与同步。
- **I-22**：`ImageBatchWatermarkManifestCore.Item` 追加 Optional `override: ImageWatermarkParams? = nil`（手写 `decodeIfPresent`/`encodeIfPresent`），`Manifest.schema` 升为 `image-batch-watermark/2` 且解码兼容 `/1`（旧文件无 `override` = nil）；有效参数 `effectiveParams = item.override ?? manifest.operation`，override 经 `ImageWatermarkParams.clamped` 并由 `ImageWatermarkValidation.code` 校验，非法 override 使该项失败 `invalid-override`（不静默回退到基础参数）；运行/补跑只读该解析结果；覆盖编辑在作业非运行态才允许（运行中 `job-active` 拒绝，done 项不可改/改了不重跑）；清空 override 恢复跟随基础参数；修改基础参数只影响无 override 的项；manifest 沿用 `.bak`/临时写/读回，不覆盖源图；UI 入口从批量水印 Sheet 的「Per-image Overrides…」进入 `ImageBatchWatermarkOverridesSheet`（列出项/状态/有效参数来源，Edit/Reset/Clear All）。
- **O-24**：新增 `XLSXSheetProtectionCore`：解析 worksheet `<sheetProtection>`（`sheet` 布尔按 XML 布尔 `1/true` 判定启用；`objects/scenarios` 等仅记录摘要，不改变规则）与 workbook `<workbookProtection lockStructure>`；`SpreadsheetReader.Sheet` 增加 `isProtected: Bool`（默认 false），`XLSXSheetStructureCore.WorkbookInfo` 增加 `structureProtected: Bool`，由 `XLSXSheetStructureService.inspect` / 桥输出；Viewer 对保护表显示只读锁条、禁用编辑/结构编辑按钮，`saveWithResult` 在任何备份/写入前拒绝 dirty 保护表 `sheet-protected`；`XLSXSheetStructureService.perform` 对目标保护表或 `lockStructure` 下的改名/复制/删除/隐藏/取消隐藏拒绝 `sheet-protected`（零写、无备份）；`XLSXSheetXLSXWriter.update` / `updateStructure` / 条件格式写回与 Agent `editDocument`（xlsx 单元格/条件格式分支）、`/documents/spreadsheet/sheet-op`、`/documents/xlsx/conditional` 在写前同门禁拒绝；未触碰的保护 XML 字节原样保留（补丁/重打包不删不改）；不校验/不修改密码哈希；禁止宣称加密安全，仅产品只读降级。
- **P-23**：新增纯逻辑 `PromotionCalendarICSImportCore`（RFC 5545 子集：行折叠/反转义、`VEVENT` 的 `UID/DTSTART/DTEND/DURATION/SUMMARY/DESCRIPTION/LOCATION`，`VALUE=DATE` 全天、`Z` UTC、`TZID` 时区、无时区 floating 按本机并标 `floating`；`RRULE/RDATE/EXDATE` 不展开，标 `recurrence-unsupported` 警告并跳过；忽略 `VTIMEZONE/VALARM` 等）；上限 2 MB / 5000 事件；对照匹配：同一本地日 + 折叠标题相同 → `matched`；同一天不同标题、或同标题不同日期、或时间重叠 → `conflict`（分 `same-day-different-title` / `same-title-different-day` / `time-overlap`）；其余 → `new`；预览零写；可选「存为只读外部层」写独立文件 `StorageRoot/Promotion/calendar-external.json`（schema `desire-promotion-external-calendar/1`，`sourceName/sourceSHA256/importedAt/events`，`.bak` + 临时写 + 读回，损坏回退/保留 corrupt 副本），应用要求 `confirm:true` 覆盖既有外部层；外部事件只在日历以只读徽标显示（显示开关偏好 `promotion.calendar.showExternalLayer` 默认 true），不可编辑/删除/改期/发送给 Agent；不触碰本地条目；清除外部层二次确认；桥新增 preview/import/GET external/clear 端点，既有导出端点不变。

### 0.4 开放问题（不阻塞按默认开工）

1. B-24 导入后图标与启动器：默认不生成/不联网；图标保持 nil（现有字母兜底），启动器由用户在管理器按需安装；若后续觉得体验缺口，单独做资产 pack，不混入本版。
2. B-24 `replace` 是否允许改 `shareSession`：允许但预览行显式警示「登录数据隔离方式改变，旧隔离数据保留在旧仓不迁移」；默认冲突动作仍是 `skip`。
3. A-22 归档扫描范围：默认扫描所有会话归档但用现有 10s 缓存 + 后台任务；若超大数据集（>400 会话/>4 万消息）首查延迟超预算，先限制归档仅对已加载/最近 N 个会话并在 UI 提示「归档命中可能不完整」，不得悄悄弃掉归档命中。
4. A-22 查询语法：默认单引号子串短语，不做 AND 多词/正则；若用户输入空白，按原样折叠比较；后续版本再评估多词。
5. F-21 用户接管判定：默认只在显式「Take over」/Peek 锁定时进入 `userTakeover`，并把任何用户对任务页的显式激活/修改记为 `userTouched=true`（该页永不自动关闭）；不把 agent 程序化选标签算作用户接触；若归因不确定，一律 `keep`。
6. F-21 收尾入口：默认放 Agent 原生 toolbar 的页面账本 chip + Sheet（浏览器侧栏沿用 Agent header 菜单入口），不改造聊天正文；`Finish` 确认前始终先展示计划。
7. W-23 `ambiguous` 默认判定：报告只陈述 `Calendar` 当前实际选中的 instant（较早 = `ambiguous-first`，较晚 = `ambiguous-second`），不替用户选择；若未来要改调度策略另立版本。
8. O-24 `sheet="0"`/无 `sheet` 属性的 `sheetProtection` 元素：默认视为未启用保护（不降级），但原样保留；`workbookProtection` 只认 `lockStructure=1/true`；若发现 WPS/Excel 变体属性命名差异，按 OOXML 标准且用真实样本回归。
9. P-23 外部事件匹配标题口径：默认按大小写/全半角/空白折叠后的 `localizedStandardCompare` 等值；冲突只报告、不自动改本地条目；外部层只存一个来源（覆盖式），多来源留到下版。
10. V-23 全量导出还是勾选导出：默认导出全部全局 Look（≤100）；若 UI 空间足够可加全选/反选，但不改变 pack 格式。

### 0.5 先行专项（`main` 已落地、未发版，纳入 v0.9.51 发布基线，不重复立项）

| 专项 | 提交 | 已交付要点 | 与八项的关系 |
|---|---|---|---|
| APIDebug 工作台重做 | `738fb784` / `4537808a` / `932b42e9` / `1b19bb1b` | `desire://apidebug` 原生多标签工作台、草稿跨重启、⇧⌘K Quick Open、cURL 复制/导入、标签右键、可折叠 JSON 预览树 | 本版不改 APIDebug；A-22/F-21 不触碰其状态 |
| Web Apps 悬浮球整理 | `23586b7d` | 拖拽手动排序 `manualOrder`、名称/URL 编辑、列表原生滑动编辑/删除、hover 只包图标 | B-24 复用 `WebAppStore`/`WebAppsPanel` 与 `manualOrder`；B-24 的 pack 入口放同一管理器 |
| 地址栏 `desire://` 高亮 | `fd45e4d2` | `URLBarSchemeCore` + 显示/编辑态强调色高亮 | 本版不改 URLBar；E2E 回归保留 |
| 视频播放器控制条/捏合缩放 | `ad8ef467` | 悬浮控制条自动隐藏、触控板捏合缩放窗口 | 与 V-23 同属 VideoPro，但 V-23 只动全局 Look 库/ColorLookSheet，互不耦合 |
| Agent 能力页性能与原生窗口布局 | `1aaf7454` / `010c946b` / `652eecb6` / `bedf79ac` / `43356606` / `09201e4c` / `a0c251f9` / `3cd5cafd` / `94f64e52` / `b0dae2e7` / `440e9be1` | 能力页复用会话库/异步用量；原生 `NavigationSplitView` + 标准 chrome；每页唯一原生 toolbar；快捷操作+上下文包单行横滑；侧栏单单位相对时间；`.plain` List + 原生 `.swipeActions` + 圆角灰选中；大纲刻度按时轮定位 + 高斯波浪 | A-22 复用 `AgentWindowSidebar` 搜索框/列表区域；F-21 在既有原生 toolbar 上加页面账本 chip，不改聊天正文/侧栏滑动 |

---

## 1. ① 浏览器基础 B-24：Web Apps 配置迁移包（S–M）

### 1.1 用户场景

用户换了 Mac、重装系统或清理环境后，需要把已安装的 Web Apps（名称、起始 URL、是否共享登录、顺序、manifest 安全快照）带到新环境；之前只能逐个回忆重新安装。用户希望在导出时明确**不带走任何 Cookie/站点数据/密码/历史**，导入前先看到「哪些是新的、哪些已存在且一致、哪些同名冲突、哪些无效」，冲突可逐行处理，应用后可以一步撤销；整个过程不自动打开应用、不自动生成启动器、不联网。

### 1.2 现状依据（2026-12-24 `main` `440e9be1` 复核）

- **EXISTS** `WebApp` 字段：`id/name/startURL/host/shareSession/createdAt/lastURL/lastVisitedAt/launcherPath/windowFrame/manifestName/manifestScope/manifestDisplay/manifestSourceURL/themeColor/backgroundColor/iconPath/manualOrder`（`apps/macos/Desire/Features/WebApps/WebApp.swift:8-34`）；`resumeURL`/`isInScope`（`:39-50`）。
- **EXISTS** `WebAppStore`：单例、`DiskStore` key `desire.webapps`（`WebAppStore.swift:12-30`）；`add(url:name:shareSession:)` 按完全相同 `startURL` 去重（`:30-42`）；`add(manifest:...)` 更新同 URL 的 manifest 快照并异步下图标（`:46-75`）；`remove` 清理清单/图标/启动器/隔离数据仓（`:131-159`）；`orderedApps`/`moveWebApp`/`applyWebAppOrder`（`:171-207`）；`editApp` 改 URL 时清 manifest 缓存/图标/历史（`:209+`）；`save()`（`:313`）。
- **EXISTS** UI/桥：`WebAppsPanel` 管理器 header/列表/搜索/编辑与 manifest 更新 Sheet（`WebAppsPanel.swift:40-105`）；桥 `/webapps` 系列与非破坏性 organize 端点（`AutomationServer.swift:1016-1032`、`AutomationServer+WebAppsOrganize.swift:10-79`）。
- **MISSING** 配置导出/导入：`WebAppStore.swift`/`WebAppsPanel.swift` 全仓 grep 无 `export`/`import`/pack/preview/undo 实现；无 pack schema、冲突预览、store 指纹、备份回滚；无对应桥端点。

### 1.3 设计契约

- **Pack 纯逻辑 `WebAppPackCore`（Foundation-only，进 `tests/run.sh` SOURCES）**：
  - `schema = "desire-webapps-pack/1"`；文件扩展名 `.desirewebapps`（UTF-8 JSON）；`maxApps = 500`、`maxBytes = 1_000_000`、`maxNameChars = 80`、`maxURLLength = 2048`。
  - `Entry`（Codable 手写）：`name: String`、`startURL: String`、`shareSession: Bool`、`manualOrder: Int?`、`manifest: ManifestSnapshot?`。
  - `ManifestSnapshot`：`name/scope/display/sourceURL/themeColor/backgroundColor`（全部 Optional，逐字段 `decodeIfPresent`；只导出既有字段，不抓取新 manifest；`sourceURL` 去掉 query/fragment 且仅 http/https；颜色仅接受 `#RRGGBB`/`#RRGGBBAA`，否则置 nil；`scope` 必须与 `startURL` 同源且路径包含，否则省略）。
  - `Pack`：`schema`、`createdAt`、`appVersion`、`appCount`、`apps: [Entry]`、`checksum`；`checksum = sha256Hex(canonicalJSON(apps))`（`JSONEncoder` `.sortedKeys` 无空白）；导出/导入两端同一编解码器（=.sortedKeys, 不 pretty，读回按同参数重算校验）。
  - **排除字段（永不进 pack）**：`id`、`host`（导入时派生）、`createdAt`、`lastURL`、`lastVisitedAt`、`launcherPath`、`windowFrame`、`iconPath`、任何 Cookie/站点数据/本地存储/IndexedDB/缓存/密码/历史/下载。
  - 校验：`name` trim 后 1–80；`startURL` 1–2048、`http/https`、`host` 非空、拒绝 `user:pass@`（`url-credentials`）；导出时 `startURL` 原样保留，比较/去重时使用规范 URL（scheme/host 小写、去默认端口）；包内规范化 `startURL` 重复 → 整包 `duplicate-in-pack`；`manifest.scope` 非法/越界/含非法字符时降级为 nil 并写入 plan `warnings`（不拒绝整包）；`manifest.sourceURL` 的 query/fragment 导出前剥离，非 http(s) 则置 nil。
  - `WebAppPackPlan`：`planID`（UUID）、`packHash`（pack 文件 SHA-256）、`storeFingerprint`（当前 apps 的 `id|normalizedStartURL|name|shareSession|manualOrder` 排序哈希）、`entries: [PlanEntry]`、`counts`（new/unchanged/conflict/invalid）、`orderWillChange: Bool`、`warnings: [String]`。
  - `PlanEntry.status`：`new`（store 无同规范 URL）、`unchanged`（同 URL 且 name/shareSession/manifest 快照相等；`manualOrder` 差异只计入 `orderWillChange`）、`conflict`（同 URL 但字段有差异，带 `existingAppID/existingName/differences:[name/shareSession/manifest]`）、`invalid`（条目校验失败带 `code`）。
- **Service `WebAppPackService`（@MainActor）**：
  - `export(to url: URL, overwrite: Bool = false) -> Result<PackReceipt, Failure>`：仅读取 `WebAppStore.shared.apps` 与 `orderedApps()`，按 `orderedApps()` 顺序写 `manualOrder = index`；写前检查目标：扩展名不存在则补 `.desirewebapps`；已存在且非 `overwrite` → `file-exists`；临时文件写 + 读回校验 + `replaceItemAt`/move；不修改 store；输出 `count/bytes/sha256/path`；零网络。
  - `preview(packURL:) -> Result<WebAppPackPlan, Failure>`：文件读 + 大小上限 + JSON 解码 + schema 校验 + checksum 重算 + URL/名称校验 + 当前 store 指纹与分类；**零写、零网络**；整包级错误（`invalid-schema`/`unsupported-version`/`pack-too-large`/`too-many-apps`/`checksum-mismatch`/`duplicate-in-pack`/`empty-pack`/`read-failed`/`path-invalid`）使预览失败；条目级校验失败（`invalid-url`/`url-credentials`/`invalid-name`）归为 `invalid` 行并带 code，不使整包失败。
  - `apply(planID: UUID, confirm: Bool, resolutions: [Int: Resolution] = [:], expectedPackHash: String? = nil) -> Result<ApplyReceipt, Failure>`：要求 `confirm=true`；取服务内缓存的 plan（不存在/超时 `plan-not-found`）；重新读取 pack + 重算 `packHash` + 重新计算 store 指纹；任一变化 → `stale-plan` 零写；逐行应用：`new` 生成新 `UUID`，`WebApp` 字段按包构建（`host` 从 URL 派生、`createdAt=now`、`lastURL/lastVisitedAt/launcherPath/windowFrame/iconPath=nil`）；`unchanged` 跳过；`conflict` 按 `resolutions[index]`，默认 `.skip`，`replace` 保留既有 `id`、隔离数据仓、启动器路径和 `iconPath`（若 manifest 字段变化，图标 retains? 若 scope/URL 未变保留旧图标；若 manifest 变化仅更新名称/颜色/scope/显示字段，不删除旧图标），更新 `name/shareSession/manualOrder`，`shareSession` 翻转时保留旧隔离数据仓；`invalid` 跳过；应用后按「包内顺序在前、既有不在包内的应用保持原相对顺序在后」重排并写 `manualOrder`（仅在 `manualOrder` 已存在或包内有 `manualOrder` 时；否则保持原排序字段语义）→ **一次 `replaceAllForPackApply` + `save()`**；记录 `beforeApps` 快照 + `addedAppIDs` + `replacedSnapshots` 到内存 `lastReceipt`（新 apply 覆盖旧 receipt）；失败零写（先在副本校验再替换）；不调用 `remove()`、不碰 WebKit 数据仓、不联网、不重建启动器。
  - `undo() -> Result<UndoReceipt, Failure>`：无非空 receipt → `undo-unavailable`；恢复 `beforeApps` 精确快照（含 `manualOrder`/manifest/字段）并 `save()`；不删除隔离数据仓/启动器文件/图标（不产生数据破坏）；成功后清空 receipt；返回恢复条数；进程重启 receipt 失效，UI 隐藏 undo 按钮。
  - 权限/安全：pack 只写用户选择的路径；不跟随符号链接（`URL.resourceValues` 检查 isSymbolicLink → `path-invalid`）；拒绝写入 `.app` 内部/只读目录由系统报 `write-failed`；不读取用户站点数据。
- **UI（`WebAppsPanel`）**：
  - header 的溢出菜单（`Menu`）增加 `Export Configuration…` / `Import Configuration…`，AX `webapp.pack.export` / `webapp.pack.import`。
  - `WebAppPackImportSheet`（`DesireSheetScaffold`，width 620 / height 560）：Choose Pack…（NSOpenPanel `.desirewebapps`/json）→ 预览；顶部 counts 胶囊（New / Unchanged / Conflict / Invalid / Order）；列表行（图标/名称/host/状态/差异摘要；冲突行提供 `Skip`/`Replace` Picker，Replace 时显示警示文案）；`Apply` 按钮仅在 preview 有效时启用，点击弹出二次确认（尤其 replace 行数 > 0）；成功后显示 receipt + `Undo Import`；错误行显示本地化错误。AX `webapp.pack.sheet`、`.choose`、`.preview`、`.row.<index>`、`.resolution.<index>`、`.apply`、`.confirmApply`、`.undo`、`.close`。
  - `WebAppsPanel` 可在导入成功后提示「Imported N apps」。
- **桥（`AutomationServer+WebAppsOrganize.swift` 或新 `+V0951` 扩展）**：
  - `POST /webapps/pack/export` `{path:string, overwrite?:bool}` → `{ok, path, count, bytes, sha256}`。
  - `POST /webapps/pack/preview` `{path:string}` → `{ok, planID, packHash, storeFingerprint, counts, orderWillChange, entries:[…], warnings}`（不返回原始文件内容）。
  - `POST /webapps/pack/apply` `{planID:uuid, confirm:true, resolutions?:[{index:int, action:"skip"|"replace"}]}` → `{ok, added, replaced, skipped, unchanged, invalid, undoAvailable}`。
  - `POST /webapps/pack/undo` `{}` → `{ok, restored, count}`。
  - 全部进 `ep(...)` 文档、`docs/BRIDGE.md`、`tests/check-routes.py` 静态闸门；桥路由放既有 webApps 扩展文件避免主文件大改触发 10 分钟整文件重编。
- **持久化**：不新增偏好/同步域/UserDefaults；仅 pack 文件与既有 `desire.webapps` 写入；所有读取 `decodeIfPresent` 旧数据兼容。

### 1.4 状态机、真值表与错误码

状态机：`idle → previewing → previewReady(planID, packHash, fingerprint) → applying → applied(receipt) → undone`；错误从 `previewing/applying` 回 `idle` 或保留上一 preview（应用失败不改变 store）；`stale-plan` 后 plan 作废需重新预览。

| 条目场景 | store 同 `startURL` | 字段比较 | 预览状态 | 默认动作 | `replace` 动作 |
|---|---|---|---|---|---|
| 新应用 | 无 | - | `new` | 新增（新 UUID） | - |
| 同 URL 完全一致 | 有 | name/shareSession/manifest 相同 | `unchanged` | 跳过（顺序仍可对齐） | - |
| 同 URL 名称不同 | 有 | 有差异 | `conflict` | `skip` | 更新 name，保留 id/data |
| 同 URL `shareSession` 不同 | 有 | 有差异 | `conflict` + 警示 | `skip` | 更新标记，旧隔离仓保留不迁移 |
| 条目校验失败 | 任意 | - | `invalid` + code | 跳过 | - |
| 包内重复 `startURL` | - | - | 整包失败 `duplicate-in-pack` | - | - |
| pack checksum 不符 | - | - | 整包失败 `checksum-mismatch` | - | - |

| 操作 | 前置 | 结果 |
|---|---|---|
| export 路径已存在 | `overwrite=false` | `file-exists`，零写 |
| preview | 任意 | 零写；返回 planID；不改 store/网络 |
| apply 缺 confirm | - | `confirm-required`，零写 |
| apply plan 过期（store/pack 变化） | - | `stale-plan`，零写，需重预览 |
| apply `resolutions` 非法 index/action | - | `invalid-resolution`，零写 |
| apply 无任何可写条目（全 skip/unchanged/invalid） | - | `nothing-to-apply`，零写 |
| undo 无 receipt | - | `undo-unavailable` |

错误码（桥 `code` + 本地化 message）：`invalid-schema`、`unsupported-version`、`pack-too-large`、`too-many-apps`、`checksum-mismatch`、`duplicate-in-pack`、`empty-pack`、`invalid-url`、`url-credentials`、`invalid-name`、`path-invalid`、`read-failed`、`file-exists`、`write-failed`、`confirm-required`、`plan-not-found`、`stale-plan`、`invalid-resolution`、`nothing-to-apply`、`undo-unavailable`、`apply-failed`。

### 1.5 UI 线框（文字）

```
WebApps 管理器（WebAppsPanel）
┌──────────────────────────────────────────────────────────────┐
│ Web Apps                                   [⋯ Export Configuration…] │
│                                            [⋯ Import Configuration…] │
│ [🔍 Search Web Apps…]                                        │
│  ▸ App 图标  Docs          docs.example.com      [Edit][Delete]│
│ ...                                                          │
└──────────────────────────────────────────────────────────────┘

Import Configuration Sheet（DesireSheetScaffold 620×560）
┌──────────────────────────────────────────────────────────────┐
│ Import Web Apps Configuration                                 │
│ 文件：MyWebApps.desirewebapps                                  │
│ [Choose Pack…]                                                │
│  New 3   Unchanged 2   Conflict 1   Invalid 0   Order changes 1│
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ [icon] Mail      mail.example.com       Unchanged         │ │
│ │ [icon] Docs      docs.example.com       Conflict ⚠        │ │
│ │        name: "Docs" → "Docs 2"     [Skip ▾] [Replace]     │ │
│ │ [icon] Notes     notes.example.com      New               │ │
│ │ [icon] Bad URL   javascript:…           Invalid (invalid-url)│ │
│ └──────────────────────────────────────────────────────────┘ │
│ ⚠ Replace keeps existing app ID & sign-in data; shareSession  │
│   changes do not migrate old isolated data.                    │
│                               [Cancel]  [Apply Import…]       │
└──────────────────────────────────────────────────────────────┘
确认后：✓ Imported 3 · replaced 1 · skipped 1      [Undo Import]
```

### 1.6 性能与安全预算

- Core 纯函数 O(n log n)，n ≤ 500；pack ≤ 1 MB；preview/apply 读取/哈希 < 50 ms（本机）；不联网、不访问 `WKWebsiteDataStore`、不打开 WebApp 窗口。
- 导出/应用/撤销均不做整库扫描（不读 `storage/conversation-*` 等）；不使用 `UserDefaults.standard`；不改 `WebApp` 磁盘 schema（不新增字段），pack 独立 schema 版本化。
- 安全：防路径穿越（导出仅接受 `.desirewebapps` 文件路径、非 symlink）；不导出凭据/站点数据；`startURL` 拒绝非 http(s) 与内嵌凭据；JSON 使用 Codable/JSONEncoder，不手拼；replace 需逐行显式选择 + 二次确认；应用失败零写。
- 隐私：pack 可能包含用户起始 URL（含路径），文档明确提示用户自行保管 pack 文件；不含 Cookie/token/query 以外的敏感数据（`manifestSourceURL` 的 query/fragment 导出前剥离）。

### 1.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `WebAppPackCore.swift`：schema/Entry/ManifestSnapshot/Pack/校验/规范化 URL/checksum/Plan 分类/apply 计划/undo 快照纯函数；`tests/run.sh` SOURCES + `tests/main.swift` `testV0951Core` 分节 | harness：合法 pack roundtrip；排除字段永不出现（无 cookies/lastURL/iconPath/launcherPath/windowFrame/id）；非 http(s)/内嵌凭据/超长名称拒绝；重复 URL 整包拒绝；checksum 篡改；new/unchanged/conflict/invalid 分类；replace 保留 id 的纯计划；顺序对齐与 undo 快照；上限 |
| Store/Service | `WebAppStore` 增加 `replaceAllForPackApply(_:)` 单次保存与 `appsSnapshotForPack()`；`WebAppPackService` export/preview/apply/undo；不调用 `remove()`/不碰数据仓；收尾/失败回滚 | Service 单元路径经桥 E2E；apply 一次 `save()`；stale/confirm/resolutions；undo 恢复精确快照；重启后 undo 不可用 |
| 桥/UI | 4 个桥端点 + `ep`/BRIDGE/check-routes；`WebAppsPanel` 菜单 + `WebAppPackImportSheet`（`DesireSheetScaffold`）+ 三语/AX；离屏快照 | 新增 `tests/webapp-pack-e2e.py` 并登记 `webapp-pack`：≥12 checks（导出/文件布局/字段白名单/预览分类/冲突 skip+replace/顺序/undo/stale/confirm/checksum/零网络）；AX 快照验证 sheet/行/禁用态；本地化/格式/Sheet 检查通过 |
| 回归 | 既有 Web Apps 流程不受影响 | `webapp-organize`、`webapp-manifest`、`webapp-launcher`、`webapp-window` 相关 area 通过；`webapp.manifest.check`/`webapp.swipe.*` 标识不变 |

**依赖与批次**：无前置依赖；Core（批 1）→ Service/桥/UI/E2E（批 2/3）；与 F-21/A-22 无共享代码。

### 1.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 用户误以为迁移包含登录/站点数据 | Sheet 副标题/导出帮助明确「不含 Cookie、登录、历史与站点数据」；pack 字段白名单测试；导出 receipt 提示只含配置 |
| Replace 覆盖错现有应用 | 默认 `skip`；冲突行需显式选择 + 二次确认；保留既有 id/data/launcher/icon；一步 undo 恢复快照 |
| 导入后图标/启动器缺失造成困惑 | Setup 文档与结果文案提示「图标与启动器不随配置迁移，可在管理器按需刷新/安装」；不静默联网抓取 |
| pack 文件被手改/损坏 | schema/校验和/上限/URL 校验；整包或行级失败；预览零写；错误码清晰 |
| 顺序对齐影响既有应用 | 仅应用时按「包内顺序 + 既有非包内应用原相对顺序」重排并提示 `orderWillChange`；undo 精确恢复 |
| 桥路径写越界/symlink | 拒绝非 `.desirewebapps` 扩展、拒绝符号链接目标；写临时文件后原子替换；失败回滚 |

---

## 2. ② Agent 基础 A-22：侧栏会话全文搜索与命中跳转（M）

### 2.1 用户场景

用户记得某次对话里说过/看过一句关键内容（可能已被上下文压缩进归档），但想不起标题。现在侧栏搜索框只能匹配标题，搜不到正文；历史页搜索只能搜活消息不能定位到具体消息；工具 `searchConversations` 有标题/正文/归档搜索和 snippet，但没有 `messageID`，也没接到侧栏。用户希望：在侧栏输入关键词，立即按会话分组展示命中片段与数量（含归档命中标记），点击某条命中就切到该会话、滚动到对应消息并打开查找框高亮关键词；输入时不卡主线程。

### 2.2 现状依据（2026-12-24 `main` `440e9be1` 复核）

- **EXISTS** 侧栏搜索框与标题过滤：`AgentWindowSidebar.swift:25-28` `@State searchText`/`multiSelectMode`；`:269-278` 搜索框（无防抖/无结果行）；`:298-305` `filtered` 注释明确「只按标题过滤（轻量切换器口径）；正文级搜索在历史页」；`:360-366` `selectConversation` 同步 `loadConversation` + `onActivateChat`。
- **EXISTS** 会话检索内核：`ConversationStore.swift:94-122` `SearchHit`（id/title/updatedAt/messageCount/snippet/matchedIn/archivedCount）；`:130-149` 归档读取 + 10s TTL 缓存；`:151-180` `search(_:limit:excluding:)` 扫描标题+活消息+归档并生成 snippet，**无 messageID/role/命中范围**，默认 `limit=5`，遍历 `conversations` 原顺序而非按命中排序。
- **EXISTS** 跳转管线：`AgentPanel.swift:1754-1795` 监听 `.agentJumpToMessage`（userInfo `conversationID/messageID/query`），支持当前会话直接展开轮次并滚动、切换会话时经 `pendingJumpMessageID` 等布局后滚动，同时设置 `findText/showFind/recomputeFind`；`:2389-2391` 通知名。
- **EXISTS** 历史页搜索：`AgentHistoryListView.swift:202-220` 300ms 防抖 + `debouncedQuery`；`:590-608` 过滤仅标题+活消息（不含归档、无消息定位）。
- **EXISTS** 桥：`AutomationServer.swift:406` `GET /conversations/search`（与 `searchConversations` 工具同路径，`limit` 默认 5），返回既有字段被工具/测试依赖；`AutomationServer.swift:5295-5302` 派发。
- **MISSING** 侧栏全文命中列表/消息级 `messageID`/跳转接线/后台快照与取消；历史页不受本版改动。

### 2.3 设计契约

- **纯逻辑 `AgentConversationSearchCore`（Foundation-only，进 harness）**：
  - 输入轻量 `SearchDocument`（`conversationID/title/updatedAt/messages:[Message]/archived:[Message]`；`Message { id, role:String?, content:String }`），不依赖 SwiftUI/WebKit；`query` 规则：trim 空白与换行后 2–120 字符（按 Character 算）；空/1 字符返回 `query-too-short`（侧栏显示提示不扫描）；>120 返回 `query-too-long`（UI 截断/提示）。
  - 匹配：折叠大小写与变音（`folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)`）后子串匹配；不解析多词/正则；snippet 由命中消息内容截取 ±60 字符（总 ≤200），返回 `matchRange`（折叠前/后统一按 UTF-16 offset 记录，供高亮安全构建，禁止对已变 `AttributedString` 用旧 range 修改——用一次性组件构建）。
  - 输出：`SearchResult { query, results: [ConversationResult], totalMatches, truncated, scannedConversations, archiveUnavailable }`；`ConversationResult { conversationID, title, updatedAt, titleHit: Bool, messageHitCount: Int (封顶 99), hits: [Hit] }`；`Hit { messageID: UUID?, role: String?, snippet, matchKind: .message|.archive|.title, matchRange?, updatedAt? }`。
  - 上限/排序：最多 30 个会话结果；每会话最多 3 条消息命中（标题命中单独 `titleHit` 不计入 hits）；总命中计数封顶 999；排序：`titleHit` 优先，其次 `updatedAt` 降序（同更新时间的按 conversationID 稳定序）；会话内消息命中按「活消息从新到旧→归档从新到旧」取前 3，但 `messageHitCount` 统计全部（封顶 99）。
  - `archived` 读取失败/损坏：跳过该会话归档并计入 `archiveUnavailable`，不影响标题/活消息命中；总扫描性能 O(总字符数)，无持久化索引文件。
- **Service/接线 `AgentConversationSearchService`（@MainActor）**：
  - 构建 `SearchDocument` 快照：从 `ConversationStore.conversations` 复制标题/ID/`updatedAt`/活消息 `id/role/content`；归档经 `ConversationStore.archivedMessages(for:)` 读取（复用 10s 缓存），只在首次/缓存失效时读盘；快照为 Sendable 值类型。
  - 侧栏 250ms 防抖（`searchDebounce` 参考历史页）：每次查询取消旧 `Task`；`Task.detached` 执行 Core 搜索（纯值传递），完成后回主线程校验 generation/query 未变再应用；输入期间主线程不做全量扫描（≤8 ms/次 UI 更新）；结果保留 `query`、选中 `conversationID/messageID`。
  - 结果刷新：会话删除/归档失效/新消息到达（`conversationStore.conversations` 发布变化）时，若搜索词非空则重新触发（仍防抖/可取消）；选中项若对应 `conversationID`/`messageID` 已不存在则清除选中，命中列表同步更新（不自动跳转）。
  - 点击跳转：`selectConversation(conv)` 加载会话（同步）→ 确认当前 `sessionStore.conversationId == conv.id` → `NotificationCenter.default.post(name: .agentJumpToMessage, object: nil, userInfo: ["conversationID": conv.id.uuidString, "messageID": messageID.uuidString, "query": query])`；`onActivateChat()` 保持。标题命中/无 `messageID` 仅选择会话。跳转流程复用既有 AgentPanel 处理（含 `pendingJumpMessageID` 与 `showFind`）。
  - 搜索与多选互斥：`multiSelectMode == true` 时搜索框 disabled（保留现有查询不影响多选列表）；退出多选后可继续搜索；搜索输入时不显示分组列表，改显示结果列表。
  - 不改 `ConversationStore.search`/`searchConversations` 工具/`GET /conversations/search` 的默认行为；新增只读桥 `GET /conversations/search/hits?q=&limit=`（`limit` 默认 30，最大 60）走同一 Service/Core，返回详细 JSON（含 `messageID/role/matchKind/snippet/counts`），供 E2E 与外部脚本核验，不写任何数据。
- **UI（`AgentWindowSidebar`）**：
  - 搜索框保留原外观，AX `agent.sidebar.search.field`；下方空态：`<2` 字符显示「输入至少 2 个字符搜索对话内容」；无结果显示「没有匹配的会话」+ 清除按钮。
  - 结果列表（替代 `groups`）：会话头行（标题 + 命中数胶囊 `N 处` + 归档标记 `归档` 若命中来自 archive + 选中圆角灰底沿用 `conversationRowBackground`）；每个消息命中行缩进（角色图标/简短角色名 + snippet 高亮关键词 + `归档` 小徽标）；行最大高度固定、单行省略（`lineLimit(1)`/2? 定 1 行 snippet 保持侧栏紧凑，hover 提示完整 snippet）。
  - 点击：会话头行 → 选择会话；命中行 → 跳转该消息。键盘：搜索框内 ↓ 进入结果高亮、↑/↓ 移动、Return 打开当前高亮（无高亮则第一条）、Esc 清除查询；鼠标 hover 同步高亮；高亮行 AX `agent.sidebar.search.selected`；结果行 AX `agent.sidebar.search.result.<n>`、命中 `agent.sidebar.search.hit.<n>.<m>`。
  - 不修改聊天区/侧栏滑动/选中行现有视觉（除搜索结果新增行样式）；新文案三语。
- **持久化**：无新持久化字段/文件；搜索词与选中项仅在视图内存；不改 `Conversation` 结构。

### 2.4 状态机、真值表与错误码

```
idle (query empty / <2 chars)
  └─ input >=2 chars ──▶ debouncing(250ms) ──▶ scanning(detached snapshot)
                                                    ├─ cancelled (new input / closed) ─▶ discard
                                                    ├─ ok ─▶ results (results, selected?)
                                                    └─ fail ─▶ results(empty/degraded) + archiveUnavailable
results ── click header ──▶ select conversation (stay results until query cleared? 保留结果，切换会话)
results ── click hit ──▶ select conversation → post .agentJumpToMessage → chat scrolls & find box opens
results ── Esc/clear ──▶ idle（恢复分组列表）
multiSelectMode ──▶ search field disabled（原多选列表不变）
```

| 输入/状态 | 结果 |
|---|---|
| 空串/空白/1 字符 | `query-too-short`，不扫描，显示提示 |
| >120 字符 | 截断到 120 或提示 `query-too-long`（默认 UI 限制输入 120，Core 返回 `query-too-long` 供保护） |
| 标题 + 正文都命中 | `titleHit=true`，消息命中照常列出，计数为消息命中数（不含标题） |
| 仅归档命中 | `matchKind=.archive`，结果带归档徽标，点击仍用归档消息 `messageID`；若消息已被清理出归档，刷新后命中消失/不跳转 |
| 归档读取失败 | `archiveUnavailable += 1`，不阻塞其它结果 |
| 无命中 | 空态 + 清除；零写 |
| 结果期间会话被删 | 重算后移除该会话；选中项失效则清空选中，不崩溃 |
| 点击命中但会话加载失败 | 仅切换/提示原错误，不发送无效通知；保持结果列表 |
| `multiSelectMode=true` | 搜索框禁用；输入不变；退出多选恢复 |
| 连续快速输入 | 旧任务被取消，仅最后一次查询结果生效（generation 校验） |

错误码/降级：`query-too-short`、`query-too-long`、`archive-unavailable`（计数非失败）、`conversation-unavailable`（点击时已删，UI 提示并刷新）。工具/桥无错误（只读搜索失败返回空结果 + 计数）。

### 2.5 UI 线框（文字）

```
侧栏（搜索态）
┌────────────────────────────────────────┐
│ [🔍 会议 纪要                 ✕]       │
├────────────────────────────────────────┤
│ 产品评审会议纪要            3 处  [归档] │
│   🧑 会议纪要里提到…下周上线… [归档]     │
│   🤖 我整理了纪要要点…                  │
│   🧑 另外纪要附录…                      │
├────────────────────────────────────────┤
│ 旅行计划                  1 处          │
│   🧑 不是标题命中，只有正文…              │
├────────────────────────────────────────┤
│ （无结果）没有匹配的会话       [清除]    │
└────────────────────────────────────────┘
搜索框下 ↓ 高亮首条，↑/↓ 移动，Return 打开，Esc 清除
```

### 2.6 性能与安全预算

- 防抖 250ms；每次查询在后台 detached 任务执行；40,000 条消息/约 10 MB 文本单次扫描目标 ≤150 ms（M 系列本机），主线程仅 ≤8 ms 复制快照/应用结果；取消后旧任务不应用结果。
- 快照只复制 `id/role/content`，不携带附件/base64/图片；不写磁盘索引；归档读取沿用 10s 缓存，避免每次击键读盘；结果上限（30 会话/3 命中/99 计数/999 总）保证内存 ≤ 数百 KB。
- 安全/隐私：仅本地会话数据；不把内容发送到网络/模型；桥只读端点不返回附件；snippet 截断避免整段敏感内容；不改既有工具返回字段；不引入 UserDefaults.standard。

### 2.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `AgentConversationSearchCore.swift`（文档/查询/折叠/命中/snippet/排序/上限/归档计数）；`tests/run.sh` + `testV0951Core` | harness：标题/活消息/归档命中；大小写/变音/中文；snippet matchRange；排序（标题优先→updatedAt）；每会话 3 条+总数封顶；<2 字符/>120；空文档/空内容；归档缺失降级；取消无关（纯函数幂等） |
| Store/Service | `AgentConversationSearchService.swift`（快照/归档缓存/防抖/取消/generation）；`ConversationStore` 新增只读 `searchDocuments()` 不改变 `search`；跳转通知复用 `.agentJumpToMessage` | 单测/桥 E2E：连续输入旧结果不覆盖新结果；归档会话命中；删除会话后结果清理；点击通知 userInfo 完整 |
| UI | `AgentWindowSidebar` 搜索态结果列表/键盘/空态/AX/三语；`selectConversation` + post 顺序；多选禁用 | E2E `agent-sidebar-search`（≥14）：AX 输入搜索、结果计数/归档徽标、点击命中跳转并打开查找框（断言 `findText`/当前会话/无错误）、标题命中仅切换、空态/短查询、多选禁用、Esc 清除、连续输入防抖、归档命中；离屏快照；本地化/AX 检查 |
| 桥/文档 | `GET /conversations/search/hits` + ep + BRIDGE + check-routes；回归 `GET /conversations/search` 返回字段不变 | 桥 E2E 校验详细 hits/字段/上限；check-routes 通过；旧 `archive-search`、`agent-chat-outline`、`agent-tool-toggle` 回归通过 |

**依赖与批次**：Core（批 1）→ Service/桥（批 2）→ UI/键盘/E2E（批 3）；可与 B-24 并行但串行构建；不依赖 F-21。

### 2.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 大库搜索卡主线程 | 快照 + 后台 detached + 250ms 防抖 + 取消 + 结果上限；预算超时则限制归档范围并提示，不静默丢命中；保留旧 `filtered` 可一键回退标题过滤 |
| 归档文件读取耗时/损坏 | 复用 10s TTL 缓存；损坏跳过并计 `archiveUnavailable`；首查慢不阻塞输入；不写任何归档 |
| 点击命中后跳转错位/重复通知 | 先加载会话确认 `conversationId` 再发通知，复用现有 `pendingJumpMessageID` 等待布局逻辑；E2E 覆盖同会话/切换会话两条路径 |
| 高亮 range 改坏 AttributedString | 一次性从 snippet+range 构建高亮文本（不基于原文 range 修改已变字符串），或使用现有安全查找高亮组件；单测/E2E 视觉回归 |
| 与多选/滑动冲突 | 多选模式禁用搜索框；结果列表复用 `.plain` List + 现有圆角选中背景；不改 `.swipeActions` 行代码；回归 `agent-chat-outline` |
| 旧工具/桥字段被破坏 | 不修改 `SearchHit`/`searchConversations` 默认返回；新字段只在新桥 `/hits` 与内部 Core 返回 |

---

## 3. ③ 浏览器 + Agent 融合 F-21：Agent 任务页归属与显式交还/收尾（L，P0 旗舰）

### 3.1 用户场景

Agent 跑一个任务时可能新开几个标签、复用用户已有标签、或在登录/验证码时请用户接管（Peek）。任务结束后现在没有账本：不知道哪些页是 Agent 开的、哪些是用户的；Agent 可能继续操作被用户接管的页面，或者用户不知道 Agent 还在用哪些页；想收尾时没法一键只关 Agent 自己开的页并保留用户页。用户希望：能看见本次任务涉及的页面和归属（Agent / 你 / 你已接管 / 已交还待重观察），可显式「接管」「交还」，交还后 Agent 必须重新观察（旧 ref 失效）才能操作，结束时先预览「将关闭/保留」清单再执行，**用户自己的页面永远不会被自动关闭**。

### 3.2 现状依据（2026-12-24 `main` `440e9be1` 复核）

- **EXISTS** 接管锁：`SurfaceLock`（`PeekCenter.swift:21-62`）维护 manager 级与 tab 级锁（`lockedTabs`），`lock(tab:reason:)` 同时 `PageObservationCache.shared.invalidate(webView:cause:"takeover")`，`reason(for:)` 查询；`BrowserToolProvider+Execution.swift:258-281` 在工具执行前检查 manager/tab 锁并返回 `Error: surface is being used by the user (peek: …)` / `Error: this page is being used by the user (peek: …)`（既有错误文案与 E2E 依赖）。
- **EXISTS** Peek 流程：`PeekCenter.present()`（`PeekCenter.swift:105-135`）记录 `targetTab` / `beforeSnapshot`，锁目标标签并注入回放脚本；`resolve(completed:extraNote:)`（`:168-208`）解锁、对比前后 URL、追加系统备注、回放用户动作摘要；`payload()`（`:210+`）暴露 locked 数；`showForApproval` 复用 presenting。
- **EXISTS** 快照失效/ref 代际：`PageObservationCache.shared.invalidate(webView:cause:)`（`PageObservationCache.swift:71-85`）；`PageSnapshotLedger.shared.invalidate(webView:cause:)`（`PageSnapshotLedger.swift:8-35`）递增代际并 JS `__desireInvalidateRefs`，旧 ref 在 v0.9.50 返回 `stale-ref`。
- **EXISTS** 调度租约：`AgentScheduler.tabLeases`（`AgentScheduler.swift:184-198`）仅做运行中 tab 引用计数（`isTabLeased` 用于自动关闭/恢复保护），不是任务/会话页归属，也不持久化。
- **EXISTS** 标签：`Tab` 有 `let id: UUID`（`TabManager.swift:8-9`）；`addTab`（`:884`）、`closeTab(at:)`（`:963-980` 等）、`closeTab` 同窗多个私有/公开方法；`tabs`/`selectedTab`（`:424,813`）。
- **EXISTS** 会话持久化：`Conversation` 手写 Codable + 全部新增字段 Optional `decodeIfPresent`（`Conversation.swift:80,147-200`）。
- **MISSING** 任务/会话级页面账本、owner/state/keepOnFinish/交还记录、收尾 close/keep 计划与执行、页面归属 UI/桥、Peek 与账本联动、工具闸对新状态的识别；`finish({keep})` 式策略从未实现。

### 3.3 设计契约

- **纯逻辑 `TaskPageLedgerCore`（Foundation-only，进 harness）**：
  - `PageOwner: String, Codable { case agent, user }`；`PageState: String, Codable { case active, userTakeover, finished, orphaned }`。
  - `Entry`：`tabID: UUID`、`owner: PageOwner`、`state: PageState`、`openedByAgent: Bool`、`createdAt: Date`、`lastActor: Actor (.agent/.user)`、`lastURL: String?`（仅 `scheme://host/path`，**剥离 query/fragment/userinfo**，截断 200）、`keepOnFinish: Bool`、`userTouched: Bool`、`needsReobserve: Bool`、`finishedAt: Date?`。
  - `Ledger`：`schema = "desire-task-page-ledger/1"`、`conversationID: UUID`、`entries: [Entry]`（上限 64；超出时先裁剪 `finished/orphaned` 中最旧条目；仍超限则不新增并返回 `ledger-full`）、`updatedAt`；手写 Codable 全部 `decodeIfPresent`（损坏/未知字段 → 空账本或跳过该条，`ledger-corrupt` 不崩溃）。
  - 事件方法（纯函数，返回新 Ledger + 可选错误）：
    - `noteAgentOpenedTab(tabID, url, at)`：新增 `owner=.agent, openedByAgent=true, state=.active, userTouched=false`；已有条目只更新 `lastURL/lastActor=.agent`（不覆盖 owner/openedByAgent/userTouched；若原状态是 userTakeover 不自动解除）。
    - `noteAgentUsedExistingTab(tabID, url, at)`：无条目时新增 `owner=.user, openedByAgent=false, state=.active`；已有条目只更新 `lastURL/lastActor=.agent`（不改变 owner/openedByAgent；若 state==userTakeover 不自动解开）。
    - `noteUserTouched(tabID, at)`：无条目时新增 `owner=.user, openedByAgent=false`；已有条目置 `userTouched=true, lastActor=.user`；不改变 state、不自动锁（避免干扰普通点击）；`userTouched` 页收尾永不自动关闭。
    - `noteTakeover(tabID, url, at)`：置 `state=.userTakeover, lastActor=.user`；无条目时建 `owner=.user, openedByAgent=false`（Peek 锁既有页）；**不置 `userTouched`**（显式接管/Peek 是临时控制权转移，可显式交还）；同步由 Service 调用 `SurfaceLock.lock(tab:reason:)`（保持旧 gate）。
    - `noteHandback(tabID, at)`：若 state == .userTakeover → `state=.active, needsReobserve=true, lastActor=.agent`；保留 owner/openedByAgent；不置 userTouched。
    - `noteObserved(tabID)` / `noteNavigated(tabID, url)`：清 `needsReobserve=false`；导航更新 lastURL。
    - `noteTabClosed(tabID)`：标记 `.finished`（保留条目以便幂等，裁剪时优先移除）。
    - `markKept(tabID, keep: Bool)`：用户/桥切换 `keepOnFinish`。
    - `markOrphaned(liveTabIDs: Set<UUID>)`：加载/切换会话时把不存在的 tabID 置 `.orphaned`（不删除、不关闭）。
  - `finishPlan(ledger, liveTabs: [TabRef], keep: Set<UUID>, finishedAt)` → `FinishPlan { planID, items: [PlanItem] }`；`TabRef { id, title, urlOriginPath }`；`PlanItem { tabID, title, action: .close|.keep|.alreadyClosed|.orphaned, reason: String }`；**判定顺序（fail-safe，命中即返回）**：
    1. `entry.state == .orphaned` → `orphaned`（不关闭）；entry 不在 liveTabs 或 `entry.state == .finished` → `alreadyClosed`（不关闭）。
    2. `keep.contains(tabID) || entry.keepOnFinish` → `keep(explicit-keep)`。
    3. `entry.owner == .user || !entry.openedByAgent` → `keep(user-owned)`。
    4. `entry.state == .userTakeover` → `keep(taken-over)`。
    5. `entry.userTouched || entry.lastActor == .user` → `keep(user-touched)`。
    6. `entry.needsReobserve == true` → `keep(handed-back-needs-reobserve)`。
    7. `entry.openedByAgent && entry.owner == .agent && entry.state == .active && !entry.keepOnFinish && !entry.userTouched && !entry.needsReobserve` → `close(agent-opened)`。
    8. 其他（含不确定归属）→ `keep(user-owned)`。
  - **语义约束**：`keep` 集合只能把条目从 `close` 改为 `keep`，**不能强制关闭** user-owned/userTouched/接管中/待重观察的条目（无 force-close 参数）；收尾执行前必须重新校验 planID；被用户交还的页需 Agent 重新观察（清 `needsReobserve`）后才可能进入 `close`；Peek 交还不置 `userTouched`，故 Agent 自己打开的页在重新观察后仍可被显式收尾关闭（用户可在 Sheet 勾选保留）。
  - `validate(plan, ledger)`：执行前重新计算 planID/hash 匹配，变化 → `finish-stale-plan` 零关闭。
- **Service `TaskPageLedgerService`（@MainActor，`shared`）**：
  - 当前会话账本读写：`ledger(for conversationID:)` 从 live session 的 `Conversation.taskPageLedger` 读取；无则内存懒创建；每次变更经 `AgentSessionStore` 的会话更新路径落盘（DiskStore 500ms 防抖既有机理；不改会话编码其他字段）；会话切换时调用 `markOrphaned(liveTabIDs:)` 并保持。
  - 会话/标签 ID 解析：`TabManager` 提供按 `id` 查 live tab 与安全关闭（按 id 查找后走既有 `closeTab(at:)`；避免 index 漂移，循环中每次按 id 重新查找；关闭失败记录 `close-failed` 而不继续错关）。
  - **工具接入点**：
    - 在 BrowserToolProvider 打开新标签的工具路径（`openInNewTab`/`newTab` 等，按实际工具名 Day-0 确认）调用 `noteAgentOpenedTab`；在 Agent 使用已有标签的导航/操作路径调用 `noteAgentUsedExistingTab`（记录以便归属展示；owner=user 永不自动关）。
    - 工具执行前（`BrowserToolProvider+Execution.swift:258-281` SurfaceLock 检查之后）：解析目标 tab（index / 显式 tabID / selectedTab 统一 helper），若账本条目 `state == .userTakeover` → `Error: page-taken-over (tab <id>)`（先保留 SurfaceLock 既有错误文案与检查顺序，保证旧 Peek E2E 不变）；若 `needsReobserve == true` 且工具属于观察/导航白名单（`getPageSnapshot`、`getPageText`/读类工具、`navigate`、`wait` 等 Day-0 核定）→ 成功后调 `noteObserved/noteNavigated` 清 flag；依赖 ref 的动作在交还后因 `PageSnapshotLedger.invalidate` 自然返回既有 `stale-ref`（不拦截成新错误，兼容 v0.9.50）；其它工具不因 `needsReobserve` 被额外拦截（避免破坏既有工具行为）。
    - 用户接触：标签栏用户点击/键盘切换/地址栏编辑等 UI 激活入口统一挂钩调用 `noteUserTouched`；agent 程序化选择标签走工具路径标记 `lastActor=.agent`，不触发该 hook。归因不确定时按用户处理（置 `userTouched=true`，fail-safe 宁可保留）；Day-0 列出全部入口并测试。
  - **显式操作**：`takeOver(tabID, conversationID)`：调 `SurfaceLock.shared.lock(tab:reason:"user takeover")`（记录本服务加的锁，便于交还时只解自己的）+ `noteTakeover`；`handBack(tabID, conversationID)`：若锁由本服务添加则解 `SurfaceLock` tab 锁（Peek 锁由 Peek 流程解开，不误解）+ `PageObservationCache.shared.invalidate(webView:cause:"handback")` + `PageSnapshotLedger.shared.invalidate(webView:cause:"handback")` + `noteHandback`；`finish(conversationID, keep: Set<UUID>, confirm: Bool)`：dry-run 生成 plan（存 service 内存 plan 缓存 TTL 120s + hash）；`confirm=true` 时重算校验 → 只关闭 `close` 项（user 页不碰）→ 更新账本 `finished`/保留项 `keepOnFinish` → 返回 receipt；`finish` 幂等：第二次 plan 为空/`nothing-to-finish`；`keep` 切换 `markKept`。
  - **Peek 联动**：`PeekCenter.present()` 在 `SurfaceLock.shared.lock(tab:)` 后调用 `TaskPageLedgerService.shared.notePeekTakeover(tabID)`（找当前 `AgentScheduler.shared.deliveryTarget?.conversationId`；无会话则仅 SurfaceLock）；`resolve()` 在解锁后调用 `notePeekHandback(tabID)`（若该 tab 仍在账本则 `needsReobserve=true` + invalidate 已有 unlock 里的 cache invalidate；补 `PageSnapshotLedger.invalidate(cause:"handback")`）。
  - **收尾触发**：用户 UI Sheet 确认；桥 `POST /agent/task-pages/finish`（`confirm` 缺省/false 为 dry-run 只返回计划；true 才执行且校验 planID/hash）；任务完成钩子（`AgentScheduler` 任务结束/会话归档）只标记需要提示/不自动关闭（避免无人确认时误关；默认仅 UI/桥显式触发；如需自动，作为开放问题延后）。Backlog 的 `finish({keep})` 语义落地为 `finish(keep:confirm:)` 服务/Core 接口，不新增 Agent 工具名。
  - **持久化**：`Conversation.taskPageLedger: TaskPageLedger?` 新 Optional 字段（`CodingKeys` 增加 `taskPageLedger`，手写 `decodeIfPresent`/`encodeIfPresent`）；不新增同步域；旧会话缺键 nil；账本内容不含页面正文/查询串/表单值；重启后旧 tabID 找不到 live tab → 全部 orphaned，不执行任何关闭。
- **UI（最小侵入，沿用原生 toolbar/Sheet 规范）**：
  - Agent 原生 toolbar（聊天页已有 `AgentNativeToolbarContent` 的 indicators 区）：新增页面账本 chip `agent.taskPages.chip`（HStack 图标 `square.on.square`/`rectangle.stack` + 计数 + `.padding(.horizontal, 8).fixedSize()`，沿用 `bedf79ac` 元数据排版；无账本条目不显示；有 `userTakeover`/`needsReobserve` 时加小圆点/橙色），点击打开 `AgentTaskPagesSheet`。
  - 浏览器侧栏模式：在既有 Agent header 的动作菜单（`AgentHeaderView` 或 header 菜单，Day-0 定位）加入「Task Pages…」；同样打开 `AgentTaskPagesSheet`（`DesireSheetScaffold`，width 560 / height 460）。
  - Sheet：顶部说明「本会话涉及的页面；只有 Agent 打开且未被你接触的页面会在收尾时关闭」；列表每行：页面标题（截断）+ 来源安全 URL（无 query）+ 归属胶囊（`Agent`/`你`）+ 状态（`使用中`/`你已接管`/`待重新观察`/`已结束`/`已失效`）+ 复选框 `收尾时保留`（切换 `keepOnFinish`）+ 操作按钮 `接管`/`交还`（按状态显示）；底部按钮 `Finish Task Pages…` → 确认区/alert sheet 显示计划（`将关闭 N 个 Agent 打开的页面` + 逐行 close/keep 理由 + `保留全部` 快捷），确认后执行并显示结果；错误行显示原因。AX `agent.taskPages.sheet`、`.row.<index>`、`.takeOver`、`.handBack`、`.keep.<index>`、`.finish`、`.confirmFinish`、`.cancel`；全三语。
  - 不修改聊天消息区布局/输入区/侧栏滑动（遵循 2026-12-23 布局定稿）；新 Sheet 用 `DesireSheetScaffold`。
- **桥（新增 `AutomationServer+TaskPages.swift` 或并入 agent data 扩展，避免主文件重编）**：
  - `GET /agent/task-pages?conversationId=<uuid>` → `{ok, conversationId, entries:[{tabID,title,url,owner,state,openedByAgent,userTouched,keepOnFinish,needsReobserve,lastActor}], counts}`（只读）。
  - `POST /agent/task-pages/takeover` `{conversationId, tabID}` → 状态 + 是否锁成功。
  - `POST /agent/task-pages/handback` `{conversationId, tabID}` → 状态 + `needsReobserve=true` + refsInvalidated=true。
  - `POST /agent/task-pages/keep` `{conversationId, tabID, keep}`。
  - `POST /agent/task-pages/finish` `{conversationId, keep?:[uuid], confirm?:bool, planID?:uuid}` → 无 confirm/planID 返回 `{ok:true, dryRun:true, planID, items:[…]}`；confirm+有效 planID 才执行返回 `{ok:true, closed:[…], kept:[…], failed:[…]}`；过期 `finish-stale-plan`。
  - 全部 `ep(...)` + `docs/BRIDGE.md` + `check-routes.py`；既有端点/工具名零新增。

### 3.4 状态机、真值表与错误码

```
（条目级）
                agentOpenedTab
   [不存在] ─────────────────────▶ active(owner=agent, openedByAgent=true)
      │ noteAgentUsedExistingTab        │ userTouched（UI 激活/编辑）
      ▼                                 ▼
 active(owner=user, opened=false)   active + userTouched=true（收尾必 keep）
      │ noteTakeover / Peek present     │
      ▼                                 ▼
 userTakeover ──noteHandback/Peek resolve──▶ active + needsReobserve=true（refs 失效）
      │                                            │ noteObserved / noteNavigated
      │ tab closed                                 ▼
      ▼                                     active(needsReobserve=false)
 finished / orphaned（重启找不到 tab；永不据此关闭）
```

| 事件 | 条目原状态 | 新状态/效果 |
|---|---|---|
| Agent 开新标签 | 无 | `active, owner=agent, openedByAgent=true, userTouched=false` |
| Agent 操作已有标签 | 无 | `active, owner=user, openedByAgent=false`（永不自动关） |
| 用户显式接管 / Peek present | active/无 | `userTakeover` + SurfaceLock lock + cache invalidate(takeover) |
| 用户交还 / Peek resolve | userTakeover | `active, needsReobserve=true` + cache/refs invalidate(handback)，旧 ref `stale-ref` |
| Agent 成功重新观察/导航 | active, needsReobserve=true | `needsReobserve=false` |
| 用户 UI 激活/编辑页面 | active | `userTouched=true`（收尾 keep） |
| 收尾 dry-run/confirm | 任意 | 只 close `agent && openedByAgent && active && !keepOnFinish && !userTouched && !needsReobserve` |
| 收尾执行时标签已消失 | 任意 | 跳过 `alreadyClosed`，不报错/不计失败 |
| 重启/会话切换找不到 tabID | 任意 | `orphaned`，永不关闭 |

| finish 条件 | 动作 | 理由 |
|---|---|---|
| 无 live tab | `alreadyClosed` | 已不存在 |
| 在 `keep` 集合/`keepOnFinish` | `keep` | 显式保留 |
| `owner==user` 或 `!openedByAgent` | `keep` | 用户页永不关 |
| `userTouched` 或 `lastActor==user`（非 agent 程序化） | `keep` | 用户接触过 |
| `state==userTakeover` | `keep` | 用户接管中 |
| `needsReobserve==true` | `keep` | 交还后尚未重观察 |
| `openedByAgent && owner==agent && state==active && 以上皆否` | `close` | Agent 自有且未保留 |

错误码/工具错误：`Error: page-taken-over`（Agent 工具）、`Error: page-not-found`（局部操作 tab 不存在）；交还后的 ref 动作沿用 F-22 的 `Error: stale-ref`，不新增优先拦截。桥错误码：`invalid-input`、`invalid-state`（非 userTakeover 时调用 handback）、`conversation-not-found`、`tab-not-found`、`ledger-full`、`ledger-corrupt`（降级空账本）、`finish-confirm-required`（带 planID 但无 confirm）、`plan-not-found`、`finish-stale-plan`、`nothing-to-finish`、`close-failed`。

### 3.5 UI 线框（文字）

```
Agent 原生 toolbar（聊天页）
状态 · 上下文 · 成本 · [▣ 2 个任务页面 ⌄] [✨] [⏸] [◻] …

AgentTaskPagesSheet（DesireSheetScaffold 560×460）
┌──────────────────────────────────────────────────────────────┐
│ Task Pages                                                    │
│ 本会话涉及 4 个页面；只有 Agent 打开且你未接触的页会收尾关闭    │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ 订单详情  shop.example.com/orders/1   [Agent] [使用中]   │ │
│ │                                   [✓ 收尾保留] [接管]    │ │
│ │ 登录页    auth.example.com/login      [你]   [你已接管]   │ │
│ │                                   [✓ 收尾保留] [交还]    │ │
│ │ 对比页    docs.example.com/a          [Agent] [待重新观察]│ │
│ │                                   [✓ 收尾保留] [交还]    │ │
│ │ 旧页      old.example.com/x           [你]   [已失效]     │ │
│ └──────────────────────────────────────────────────────────┘ │
│                                  [Close] [Finish Task Pages…] │
└──────────────────────────────────────────────────────────────┘
确认弹层：
 将关闭 1 个 Agent 打开的页面：
   • 订单详情 (shop.example.com/orders/1)        — agent-opened
 将保留 3 个页面：
   • 登录页 — taken-over
   • 对比页 — handed-back-needs-reobserve
   • 旧页   — user-owned
                [Cancel] [Keep All] [Close 1 Page]
```

### 3.6 性能与安全预算

- 账本 ≤64 条；每次工具调用 O(entries) 查表（< 1 ms）；持久化仅随会话更新（DiskStore 既有防抖），不新增磁盘文件/同步域。
- 收尾计划 O(entries + liveTabs)；dry-run 零关闭零写 store；执行只调用按 id 查找后的 `closeTab`，单次操作 ≤64 项；失败项逐项报告不半错关（关闭本身不可逆，因此计划/确认/过期校验是安全闸，不自动关闭用户页）。
- 安全/隐私：`lastURL` 不含 query/fragment/userinfo，≤200 字符；不存页面正文/DOM/表单值/截图；不把账本发到网络；不同步；桥端点同现有本地自动化鉴权面（仅本地/封闭实例测试）。
- 兼容：旧 Conversation 缺 `taskPageLedger` 解码 nil；无账本的工具调用行为完全不变（只在首次 agent 开/用 tab 时懒创建）；SurfaceLock/Peek 既有错误文案与顺序保持，v0.9.50 `page-snapshot-scope` 的 `stale-ref` 断言仍成立。

### 3.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `TaskPageLedgerCore.swift`：类型/事件/上限/orphan/`finishPlan`/planID 哈希/校验；`tests/run.sh` + `testV0951Core` | harness：所有事件转移；真值表每行；用户页/userTouched/takeover/needsReobserve 永不 close；keep 覆盖；alreadyClosed/orphan；ledger-full/corrupt；plan stale；URL 脱敏；旧 JSON 缺字段解码 |
| Store/Service | `TaskPageLedgerService.swift`；`Conversation.taskPageLedger` Optional Codable（decodeIfPresent/encodeIfPresent）；`TabManager` 按 id 查找/安全关闭 helper；工具入口/闸接线；Peek 联动（present/resolve）；用户激活钩子 | Service/桥 E2E：新标签记 agent；已有标签记 user；takeover 锁 + 工具 `Error: page-taken-over`；handback 后旧 ref `stale-ref` + `needsReobserve` + 成功 snapshot 清除；Peek 全流程（present 锁 -> resolve 交还 -> 重新观察）；用户页/接管页收尾不关；重启 orphan 不关；账本落盘/重开读取 |
| UI | 原生 toolbar chip `agent.taskPages.chip`；浏览器侧栏 header 菜单入口；`AgentTaskPagesSheet`（`DesireSheetScaffold`）+ 确认计划 + 三语/AX；离屏快照 | E2E `agent-task-pages`（≥18）：AX 打开 sheet/查看行/keep 切换/接管/交还/finish dry-run/confirm 关闭计数/用户页保留；浏览器侧栏入口；快照视觉；本地化/格式/Sheet 检查；截图验证 chip 间距（沿用 `bedf79ac` 写法） |
| 桥/文档 | 5 个桥端点 + `ep`/BRIDGE/check-routes；不改工具名夹具；`docs/ARCHITECTURE-DECISIONS.md`/`MODULE-*` 如需补一条契约 | 桥 E2E：GET/takeover/handback/keep/finish dry+confirm/过期；check-routes；既有 `page-snapshot-scope`、`agent-tool-toggle`、Peek 相关回归、`approval-*` 回归通过 |

**依赖与批次**：Day-0 先做（见 §11.3）；Core（批 1）→ Service/Conversation 字段/工具闸/Peek（批 2，最风险，先跑回归）→ UI/桥/三语/E2E（批 3）。不依赖其它七项。

### 3.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 误关用户标签（最严重） | 默认 fail-safe：只关 `openedByAgent && owner=agent && active && !userTouched && !keepOnFinish && !needsReobserve`；不确定即 keep；收尾必须预览+确认；重启后 orphan 不关；E2E 覆盖每类页面永不关 |
| 工具闸破坏旧会话/Peek/DPP 流程 | 无账本不拦截；SurfaceLock 旧检查与文案保持第一优先；新状态仅 ledger 条目触发；`stale-ref` 继续由 F-22 输出；回归 `page-snapshot-scope`、DPP/Peek、`agent-tool-toggle` |
| 用户激活归因不准 | UI 激活入口统一挂钩（点击/快捷键/编辑/导航变化）；agent 程序化操作显式标记 actor=agent；归因不确定时把 `userTouched=true`（更安全，宁可少关）；Day-0 列出全部入口并测试 |
| 标签 index 漂移错关 | 全部按 `Tab.id` 查找后关闭；每次关闭重新按 id 定位；关闭失败记 `close-failed` 并停止该条，不按旧 index 操作 |
| Peek 行为/E2E 变化 | Peek present/resolve 只追加账本记录与 refs invalidate（resolve 本来已 unlock + cache invalidate）；不改变 Peek 文案/回放/备注；回归 Peek E2E |
| 账本持久化污染会话文件 | Optional 字段 + 手写 decodeIfPresent；不存正文/敏感 URL；不新同步域；损坏账本降级空并保留会话可读；不触碰旧字段 |
| 收尾自动触发误关 | 本版只由 UI/桥显式确认触发；任务完成钩子只做提示（默认不 auto-close）；若未来自动需另立审批/策略 |

---

## 4. ④ 自动化 W-23：定时任务/工作流夏令时（DST）风险预览与报告（M）

### 4.1 用户场景

用户在跨时区排了每天/每周/每月/一次的任务，临近夏令时切换（如美国 3 月第二个周日 02:00→03:00、11 月第一个周日 01:00→02:00，或欧洲/澳洲类似规则）时，不清楚 `02:30` 这类本地时间会变成几点、是否直接跳过一次或不存在的时刻被推到 `03:30`、秋季重复时段会落在前一个还是后一个 instant。当前任务卡只显示下次运行时间，没有任何风险提示。用户希望：在任务页看到哪些任务在未来会有 DST 风险、请求时间与实际会跑时间的差异、gap/ambiguous 分类与切换日期；打开报告 Sheet 可只看有风险的任务；不改任务配置就能判断是否要手动调时间。

### 4.2 现状依据（2026-12-24 `main` `440e9be1` 复核）

- **EXISTS** 任务日历纯逻辑：`TaskCalendar.swift:5-26` `resolvedTimeZone`（非法回退本机并标 `valid=false`）/`calendar(forTimeZone:)`；`:28-104` `upcoming(rule:after:count:calendar:)` 对 `.everyMinutes/.daily/.weekly/.monthly/.once` 直接 `Calendar.date(from:)`/`date(byAdding:)`/`dateComponents` 计算，无 gap/ambiguous 检测；`:99-104` `occurrence` 用 `calendar.date(from: DateComponents(year:month:day:hour:minute:))`；月度 day 钳 1–28。
- **EXISTS** 调度器预览/时区：`AgentScheduler.swift:1861-1871` `upcomingRuns(for:after:count:)` 调 `TaskCalendar.upcoming` + `calendar(forTimeZone: task.timeZone)`；`:2029` `scheduleRule(for:)`；任务时区字段已有（v0.9.21）；v0.9.50 `ScheduleTimeZoneCore`（`Features/Workflows/ScheduleTimeZoneCore.swift:4-70+`）提供批量改时区/偏移与 `nextRun` 预览，不改 DST 语义。
- **EXISTS** UI：`AgentTasksView.swift:293` 任务卡用 `upcomingRuns` 显示预览；`:1340-1350` 时区徽标（非法时区文案）；`WorkflowScheduleSheet.swift:1-30+` 排程 Sheet 已有时区选择；任务页已有原生 toolbar（v0.9.51 基线之一）。
- **MISSING** 任何 DST gap/overlap 检测、风险分类、报告模型/Sheet/桥；全仓无 `daylight`/DST 报告实现；`TaskCalendar` 不做请求时间与解析结果的偏差说明。

### 4.3 设计契约

- **纯逻辑 `ScheduleDSTCore`（Foundation-only，进 harness）**：
  - `Request { rule: RuleSpec (everyMinutes/daily/weekly/monthly/once), timeZoneID: String? }`（用独立 `RuleSpec` 或复用 `ScheduleTimeZoneCore.Recurrence`，Core 不依赖 @MainActor 类型；建议传入 `TaskCalendar` 等价的纯值规则）。
  - `Classification: String, Codable { normal, gapShifted, ambiguousFirst, ambiguousSecond, none, intervalUnaffected, timezoneFallback }`。
  - `Occurrence { requestedLocal: String ("yyyy-MM-dd HH:mm"), scheduledAt: Date (ISO8601/UTC), actualLocal: String, classification, deltaMinutes: Int, transition: Transition? }`。
  - `Transition { instant: Date, fromOffsetSeconds: Int, toOffsetSeconds: Int, kind: gap|overlap, localBefore: String, localAfter: String }`。
  - 算法（Foundation）：
    1. 解析时区：`resolvedTimeZone(raw)`；非法 → 使用本机并标 `timezoneFallback` 警告（报告仍生成）。
    2. 生成基准 occurrence 列表：对 daily/weekly/monthly/once 用现有 `TaskCalendar` 逻辑取 `after` 之后最多 `maxOccurrences=8` 个 `Date`（但为了知道“请求的本地时间”，独立按规则构造请求的 `DateComponents` wall time：`requestedYear/month/day/hour/minute`）；`everyMinutes` 直接返回 `intervalUnaffected`（列出下次 3 个运行但无 DST 风险）。
    3. 对每个 occurrence：
       - 用 `TimeZone.secondsFromGMT(for:)` 在目标日期 ±2 天以 15 分钟步进采样偏移变化；若偏移增加 ≥ 30 分钟（如 60 分钟）→ 得 gap（旧偏移本地时间 `localBefore` 到新偏移 `localAfter` 的不存在区间）；偏移减少 → overlap。
       - 判断请求本地 wall time 是否落在 gap/overlap 交叠区间（用 `Calendar` + 固定 offset 转换比较，不靠字符串）。
       - 计算实际 `Calendar.date(from:)`（与 `TaskCalendar` 相同 calendar/timezone）得到 `scheduledAt`；用该时区 offset 格式化 `actualLocal`；`deltaMinutes = (scheduledAt 的本地 wall 分钟) - (requested wall 分钟)` 或 UTC 差；分类：
         - 落在 gap 区间：`gapShifted`（记录实际被 Calendar 归一到几点，通常顺延 60 分）。
         - 落在 overlap 区间：比较 `scheduledAt` 与两个候选 instant（offset 切换前后各一个）→ 等于较早 = `ambiguousFirst`，等于较晚 = `ambiguousSecond`（不假设策略，按实际结果标）。
         - 否则 `normal`。
       - 在窗口（默认 365 天，可参数 `days` 1–400）内若最早捕捉到时区切换但请求时间不在切换窗口，`Transition` 仍列入报告 `timezoneTransitions`（提示任务所在时区会切 DST，但下一次 02:30 不在 gap/overlap 则 normal）。
    4. 输出 `Report { generatedAt, windowDays, timeZone, validTimeZone, fallbackUsed, occurrences, transitions, warnings, riskLevel: none|low|medium|high }`；riskLevel 规则：有 gapShifted/ambiguous → `high`（下一次 8 次内有）；时区内有 DST 切换但 occurrences 无影响 → `low`；无 DST 切换 → `none`；其实可用 `status: no-risk|transition-only|occurrence-affected|invalid-timezone` 更清晰（采用 `riskLevel: none|low|high`+warnings）。
  - `serviceReport`：`ScheduleDSTService.report(for task: ScheduledTask, now:, days:)` 用 `TaskCalendar`/`AgentScheduler.scheduleRule` 取规则、`task.timeZone`、`task.enabled`（禁用任务仍生成报告并带 `enabled: false` 字段，风险分类照常）；`reportAll(now:, days:, onlyRisks:)` 上限 200 任务，按 riskLevel（high→low→none）+ 下次风险时间排序；只读，无任务写、无 Job/通知。
- **UI**：
  - `AgentTasksView` 原生 toolbar 追加 `DST Report…`（`agent.tasks.dstReport`，文案本地化；沿用 toolbar 元数据 HStack 样式避免挤压）。
  - 任务卡预览区：若下一次 3 个 upcoming 中任一 classification != normal/intervalUnaffected/timezoneFallback?（gapShifted/ambiguousFirst/ambiguousSecond）→ 显示橙色小徽标 `DST` + hover 提示/点击打开 `ScheduleDSTReportSheet` 定位该任务；非法时区既有回退文案保留。
  - `WorkflowScheduleSheet` 下次运行预览行：若未来 3 次有 DST 风险 → 下方橙色提示行（请求时间 vs 实际时间 + 切换日期），不阻塞保存。
  - `ScheduleDSTReportSheet`（`DesireSheetScaffold`，width 640 / height 560）：标题 + 说明（只读报告，不会自动修改任务）；筛选 Toggle `Only risks`；列表按任务分组：任务名、时区、风险等级胶囊（高风险橙 / 低 / 无）、每个风险 occurrence 行 `请求 2027-03-14 02:30 → 实际 03:30（gap-shifted，+60 分钟）` + 切换说明；非风险任务折叠为一行；空态「未来 N 天没有 DST 风险」；底部 Close。AX `agent.tasks.dstReport`、`.sheet`、`.onlyRisks`、`.row.<id>`、`.close`；全三语。
- **桥**：`GET /agent/tasks/dst-report?taskID=<uuid>&days=365&onlyRisks=1`（只读；`taskID` 缺省全部任务，`days` 1–400 默认 365，返回 `{ok, generatedAt, windowDays, tasks:[{id,name,enabled,timeZone,validTimeZone,riskLevel,occurrences,transitions,warnings}]}`）；不改既有 `/agent/tasks*` 写端点/工具名；`scheduleWorkflow` 等工具 schema 不变；ep + BRIDGE + check-routes。
- **持久化**：无新字段/文件；报告不落盘（仅响应/内存 Sheet 状态）；不改 `TaskCalendar.upcoming` 输出（Core 独立实现分类所需的请求 wall time，可复用其内部 helper，但既有测试结果不变）。

### 4.4 状态机、真值表与错误码

```
Sheet: closed → loading(reportAll detached/main? ≤200 tasks 纯计算 <100ms 可在主线程或后台) → loaded(report) → filtering(onlyRisks) → closed
任务卡徽标: no-risk 不显示 / transition-only 灰或次要 / high 橙色（tooltip 请求→实际）
任务编辑: 既有保存流程不变，仅新增只读提示行
```

| 规则 | 请求本地时间 | 时区切换 | 实际 Calendar 结果 | classification |
|---|---|---|---|---|
| daily/weekly/monthly | 02:30 | 春季 gap（02:00→03:00） | 通常 03:30（+60m） | `gapShifted` |
| daily/weekly/monthly | 01:30 | 秋季 overlap（01:00–02:00 重复） | 较早 instant | `ambiguousFirst` |
| 同上 | 01:30 | 同上 | 较晚 instant | `ambiguousSecond` |
| 同上 | 09:00 | 同日有切换但不在 gap/overlap | 09:00 | `normal`（transitions 仍列出，riskLevel=low） |
| `once` | 落在 gap/overlap 或过去 | 按实际 at 是否已存在判断；过去 → `none` | - | `class none`（无运算） |
| `everyMinutes` | 任意 | - | - | `intervalUnaffected`（列出提示但不判风险） |
| 非法 `timeZone` | 任意 | 回退本机 | 本机计算 | 按本机结果 + `timezoneFallback` warning |
| 无 DST 时区（如 Asia/Shanghai） | 任意 | 无切换 | 按请求 | `normal`，riskLevel none |
| 月度 day 钳 1–28 | 任意 | 不跨日（既有钳制） | 既有 `TaskCalendar` | 正常分类 |

错误/降级：`invalid-days`（桥参数 1–400 外）、`task-not-found`（指定 taskID 不存在）、`invalid-timezone`（报告 warning 而非失败）、`dst-report-empty`（无任务空态，桥 `tasks: []`）。无 Agent 工具错误（不改工具）。

### 4.5 UI 线框（文字）

```
Agent 任务页 toolbar
[23 任务] [DST Report…] [Trigger Log] [Share ▾] [+ New Task]

任务卡（有风险）
┌──────────────────────────────────────────────────────────────┐
│ 每日抓取  ⏰ 每天 02:30 (America/New_York)  [DST ⚠]  [时区]  │
│ 下次运行：2027-03-14 03:30 (请求 02:30，DST 缺口 +60 分钟)     │
└──────────────────────────────────────────────────────────────┘

ScheduleDSTReportSheet（640×560）
┌──────────────────────────────────────────────────────────────┐
│ DST Report  ·  未来 365 天 · 只读，不会修改任何任务             │
│ [ ] Only risks                                     [Close]    │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ 每日抓取   America/New_York      [高风险]                  │ │
│ │   2027-03-14  请求 02:30 → 实际 03:30  gap-shifted (+60m) │ │
│ │   2027-11-07  请求 01:30 → 实际 01:30  ambiguous-first    │ │
│ │ 每周报表   Europe/Berlin         [低]                     │ │
│ │   2027-03-28 时区切换（请求 09:00 不受影响）               │ │
│ │ 上海日报   Asia/Shanghai         [无]                     │ │
│ └──────────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────────┘
```

### 4.6 性能与安全预算

- 纯计算：每任务 8 次 occurrence × 少量 offset 采样；≤200 任务总耗时目标 < 50 ms（M 系列）；无网络/磁盘/Job/通知；不修改任务/状态/历史；报告仅内存/响应。
- 参数上限：`days` 1–400；`maxOccurrences=8`；`maxTasks=200`（超出只报前 200 并 `truncated: true`）；输出 JSON ≤ 数百 KB。
- 安全：不读取页面/敏感输入；任务名/时区原样转义输出；不改 AppPrefs/同步域/密钥；无 UserDefaults.standard。

### 4.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `ScheduleDSTCore.swift` + `ScheduleDSTService.swift`（或 Service 在同文件外层）；`tests/run.sh` + `testV0951Core` | harness 固定时区（America/New_York、Europe/Berlin、Australia/Lord_Howe、Asia/Shanghai）：gapShifted/ambiguousFirst/ambiguousSecond/normal/none/intervalUnaffected/timezoneFallback；transition-only；日期/tz 参数上限；与 `TaskCalendar.upcoming` 一致性（实际 instant = 既有输出） |
| 桥/UI | `GET /agent/tasks/dst-report` + ep/BRIDGE/check-routes；任务卡徽标、WorkflowScheduleSheet 行内提示、`ScheduleDSTReportSheet` + 三语/AX；`upcomingRuns` 不改 | E2E `schedule-dst-report`（≥12）：播种纽约 02:30/09:00、柏林、上海、everyMinutes 任务；桥报告分类/风险等级/transitions；UI 打开 Sheet/筛选/徽标/工作流提示；任务配置与 nextRun 前后不变；窄窗/离屏快照；旧 `workflow-schedule-recurrence`、`schedule-timezone-batch` 回归通过 |
| 文档/可发现性 | `docs/BRIDGE.md` 记录只读端点与分类口径；`WorkflowScheduleSheet` 提示文案三语 | check-routes/localization/format/Sheet 检查通过；不新增工具名夹具变化 |

**依赖与批次**：Core（批 1）→ Service/桥（批 2）→ UI/E2E（批 3）；不依赖 W-22 新改动（复用既有字段/视图）；与其它项零共享文件。

### 4.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 与 `Calendar` 实际行为不一致导致报告误导 | Core 报告每个 occurrence 的 `scheduledAt` 直接来自与 `TaskCalendar` 相同的 `Calendar` 解析；分类只对照实际结果标 ambiguousFirst/Second；harness 断言 scheduledAt == `TaskCalendar.upcoming` 输出；不硬编码假设 |
| 不同时区/半小时 DST（Lord_Howe）检测漏 | 偏移采样 15 分钟步进 + 30 分钟阈值检测；测试覆盖 30 分钟 DST 时区；未知/非法时区回退提示 |
| 用户误以为报告会自动改任务 | Sheet 副标题明确「只读报告，不会修改任何任务」；无任何写端点/工具；任务卡仅徽标/提示 |
| Foundation 版本差异导致 transition 边界漂移 | 以 `scheduledAt` 与请求 wall time 比较为主判定，transition 仅附带说明；测试断言分类与 nextRun 而非具体内部 API 输出 |
| 性能拖慢任务页 | 报告按需打开才计算；任务卡徽标只算该任务未来 3 次；≤200 任务/8 次上限；后台/按需缓存（Sheet 内一次性刷新，不持续轮询） |

---

## 5. ⑤ VideoPro V-23：全局 Look 库导入/导出包（M）

### 5.1 用户场景

用户在旧 Mac 上积累了全局调色 Look 库（v0.9.50 V-22），换机/团队协作时想把全局 Look（含受管 `.cube` LUT 资产）打包带走；目前只有工程内 Look 有跨工程迁移包（Export/Import Pack 只在 Project 范围显示），Global 范围没有导出/导入，用户只能手动重建。希望：在全局 Look 库范围可导出目录包；另一台机器导入前看到新/重复/冲突/无效/容量，冲突可重命名/替换/跳过，应用后一步撤销，LUT 资产哈希校验且不覆盖源包/不写坏库。

### 5.2 现状依据（2026-12-24 `main` `440e9be1` 复核）

- **EXISTS** 全局 Look 纯逻辑/存储：`VideoLookLibraryCore.swift:4-16` `schema = "desire-video-look-library/1"`、`maxLooks=100`、`maxNameChars=40`；`:55-146` cleanName/validName/uniqueName/sanitized/save/rename/remove/copyToProject；`VideoLookLibraryStore.swift:7-34` 单例 + 目录 `VideoLookLibrary/library.json` + `.bak` + 受管 LUT 目录 `VideoProLUTs`；`:36-120` load/decode/persist（`.bak` + 临时写 + 读回）/`validateAndManageLUT`；`:145-230` save/rename/remove/apply/copyToProject/resetForTesting。
- **EXISTS** 工程 Look 迁移包：`VideoColorLookPackCore.swift:5-55` schema `desire-video-color-look/1`、maxLooks 50、maxLutBytes 4MB、maxTotalLutBytes 24MB、LutRef/PackLook/Manifest/ConflictPolicy/PlanItem；`VideoColorLookPackService.swift:46-122` export(toParent:) 打包 `looks.json`/LUT/manifest+hash；`:124-188` preview（schema/hash/LUT 校验/冲突策略）；`:189-240` apply（rename/replace/undo 模式）；桥 `/video/color-look-library/*` 已存在（`AutomationServer+V0950.swift:14-61,491-530`）。
- **EXISTS** UI：`ColorLookSheet.swift:23-45` Project/Global segmented Picker + `if scope == "project"` 才显示 Export Pack…/Import Pack…；Global 范围只有保存/重命名/删除/应用到选择/复制到工程（`:187-205` 等）。
- **MISSING** 全局库导出/导入 pack、schema、服务、冲突预览/容量门禁/undo；Global scope 无任何 export/import 入口；无对应桥端点。

### 5.3 设计契约

- **纯逻辑 `VideoLookLibraryPackCore`（Foundation-only，进 harness）**：
  - schema `desire-video-look-library-pack/1`（与工程包 `desire-video-color-look/1` 区分）；目录包布局：`manifest.json`、`looks.json`、`luts/<sha256>.cube`。
  - 上限：`maxLooks=100`、`maxNameChars=40`、`maxLutBytes=4_000_000`、`maxTotalLutBytes=16_000_000`、`maxManifestBytes=65_536`、`maxLooksJSONBytes=1_000_000`；`maxLuts=100`。
  - `Manifest`（Codable）：`schema`、`createdAt`、`appVersion`、`lookCount`、`looksSHA256`、`luts:[LutRef{sha256,fileName,bytes}]`、`packHash`；`packHash = sha256Hex("looks:<looksSHA256>;luts:" + sorted(sha256:bytes, …))`（与工程包同思路、独立域，Core 定义 canonical 串防止混淆）。
  - `PackLook`（`name`, `grade: TimelineCore.ColorGrade`, `lutSHA256?`, `lutFileName?`, `lutBytes?`）：导出前 grade 经 `VideoColorLookPackCore.filteredGrade`/sanitize（去掉本地绝对 LUT 路径；只保留引用 sha256 元数据）；name `VideoLookLibraryCore.validName`；不导出任何工程/素材/时间线信息；不导出原 `id`（导入新 id；重复检测按 name）。
  - `Preview`：`planID`、`packHash`、`libraryFingerprint`（当前全局库 `id|name|gradeHash` 排序哈希）、`entries:[PreviewItem{index, name, status: new|identical|conflict|invalid, reason?, existingLookName?, finalName?}]`、`counts`、`capacityRemaining`、`canApply`。
    - `identical`：同名且规范化 grade（含 LUT sha）完全相同 → 默认跳过。
    - `conflict`：同名但 grade 不同 → 默认 `skip`；`rename` → `VideoLookLibraryCore.uniqueName` 自动生成不冲突名；`replace` 需逐行显式选择。
    - `invalid`：名称非法、grade 中性/无效、引用的 LUT 缺失/哈希不符/超 4MB/非合法 `.cube`、`.cube` 非标准（复用现有 LUT 校验器，如 `validateAndManageLUT` 对应纯函数或 `ColorGrading` 校验）、包内同名重复（首个之后的条目记 `duplicate-in-pack`）；行级错误不中断其它行，但整包 manifest/schema/hash/路径安全错误整包失败。
    - 容量：`currentCount + newCount + renameCount(净新增数)` > 100 → 预览仍返回但 `canApply=false` + `capacity-exceeded`（或 apply 时拒绝）；replace 不增加数量。
    - 路径安全：拒绝 `luts` 中 `fileName` 含 `/`、`..`、绝对路径、非 `sha256.cube` 命名、symlink 文件、manifest 与实际目录不符（`path-traversal`/`symlink-rejected`/`invalid-manifest`）。
  - `applyPlan` 纯函数：输入当前库 + Preview + decisions（`{index: skip|rename|replace}`；new 自动 add；identical skip），输出 `newLooks`（保留原 id/顺序，新条目新 UUID，replace 保留既有 id 并替换 grade/name 字段，rename 生成唯一名）、`lutAssetsToInstall`（去重 sha256）、`lookIDsAdded/replaced`；不修改源库。
- **Service `VideoLookLibraryPackService`（@MainActor）**：
  - `export(toParent parent: URL, overwrite: Bool = false) -> Result<ExportReceipt, Failure>`：目录名 `DesireLookLibrary-<yyyyMMdd-HHmmss>`（或 `parent/DesireLookLibraryPack` 若用户指定；UI 用 NSOpenPanel 选父目录/保存名）；已存在且非 overwrite → `file-exists`；临时目录写 `manifest.json`/`looks.json`/`luts` → 逐文件读回 + hash 校验 → 原子 rename 到目标；失败清理临时目录；源库零修改；空库 → `empty-library`；返回 `{path, lookCount, lutCount, packHash, bytes}`。导出所有全局 Look（上限 100）；文件权限遵循 store 现有 0700/0600 习惯。
  - `preview(packURL:) -> Result<Preview, Failure>`：读 manifest（大小上限）、schema/版本、读 looks.json（大小上限）、重算 hash、校验 LUT 目录（存在/大小/sha/`.cube` 校验/非 symlink/命名规范）、构建 Preview；**零写、零网络**；不依赖当前库之外的磁盘；结果缓存于 service（planID + TTL 600s + packHash + libraryFingerprint）。
  - `apply(planID:, confirm:, confirmReplace:, resolutions:, expectedPackHash:) -> Result<ApplyReceipt, Failure>`：要求 `confirm=true`；任一行 action 为 `replace` 时必须 `confirmReplace=true`（否则 `replace-confirm-required` 零写）；plan 存在且未过期；重读 pack hash + 重算 library fingerprint（不符 `stale-plan` 零写）；先在临时目录提取每个需安装 LUT（若受管目录已有同 SHA 合法文件则复用不重写），校验后原子移动到 `VideoProLUTs/<sha256>.cube`（受管目录路径按现有 store 的 `managedLUTDirectory` 规则）；再构造 `nextLooks` 调 `VideoLookLibraryStore.replaceAllForPackApply(nextLooks)`（内部 `.bak` + 临时写 + 读回，复用 persist）；持久化失败则删除本次新复制的 LUT 并恢复原库（store 快照回滚）；成功记录内存 `lastReceipt`（`beforeLooks`、`addedLookIDs`、`replacedSnapshots`、`addedLutFiles`、`libraryFingerprintBefore`）；不修改任何工程 `.dtl`；不网络。
  - `undo() -> Result<UndoReceipt, Failure>`：无 receipt → `undo-unavailable`；若当前库自 apply 后又被修改（fingerprint 不符）→ `undo-stale` 拒绝（避免覆盖用户后续编辑；提示手动恢复 `.bak`）；恢复 `beforeLooks`（保留 restore 前 store 的 `.bak` 安全策略），删除本次 `addedLutFiles` 中不再被恢复后 Look 引用的文件；返回恢复计数；清空 receipt。
  - `VideoLookLibraryStore` 新增内部使用：`replaceAllForPackApply(_:)`（persist + 读回）、`snapshotForPack()`/`restoreForPackUndo`（或统一 `applyPackSnapshot`）；不改既有 save/rename/remove/apply/copy 行为；`validateAndManageLUT` 的纯校验部分可提取到 Core/共用 helper（不重复实现 `.cube` 校验）。
- **UI（`ColorLookSheet`）**：
  - `scope == "global"` 时 actions 区显示 `Export Library Pack…`（AX `video.colorlook.global.pack.export`，库空禁用）与 `Import Library Pack…`（AX `.import`）；`scope == "project"` 保持现有 Export/Import Pack 文案/标识不变（避免旧测试失效）。
  - `VideoLookLibraryPackSheet`（`DesireSheetScaffold`，width 640 / height 580）：Choose Pack…（NSOpenPanel 选目录包）→ preview 摘要（New / Identical / Conflict / Invalid / Capacity）；列表行：Look 名称、状态胶囊、冲突行 resolution Picker（Skip/Rename/Replace），Replace 显示警示（覆盖全局库同名 Look）；无效行显示原因；Apply 按钮禁用条件（canApply=false / 未确认），点击弹二次确认（有 replace 时列出将被替换的 Look 名）；成功后显示 receipt + `Undo Import`；错误行。AX `video.lookpack.sheet`、`.choose`、`.row.<index>`、`.resolution.<index>`、`.apply`、`.confirmApply`、`.undo`、`.close`。
- **桥（`AutomationServer+V0951.swift` 新扩展，避免 V0950 文件与主文件大改）**：
  - `POST /video/look-library/pack/export` `{parent:string, overwrite?:bool}` → `{ok, path, lookCount, lutCount, packHash, bytes}`。
  - `POST /video/look-library/pack/preview` `{packURL:string}` → `{ok, planID, packHash, counts, capacityRemaining, canApply, entries:[…]}`。
  - `POST /video/look-library/pack/apply` `{planID:uuid, confirm:true, confirmReplace?:bool, resolutions?:[{index:int, action:"skip"|"rename"|"replace"}]}` → `{ok, added, replaced, renamed, skipped, identical, invalid, undoAvailable}`。
  - `POST /video/look-library/pack/undo` `{}` → `{ok, restored, removedLutFiles}`。
  - 全部 `ep(...)`/BRIDGE/check-routes；既有 `/video/color-look-library/*` 端点零变更。
- **持久化/安全**：仅 `VideoLookLibrary/library.json` 及其 `.bak`、`VideoProLUTs/` 受管目录、导出目录包；全局 Look 库不参与同步；schema 版本化；损坏库沿用 store 现有 corrupt 备份 + 空回退；pack 不含绝对路径/用户目录/工程数据。

### 5.4 状态机、真值表与错误码

```
scope=global: idle → choosing → previewing → previewReady(planID, canApply) → applying → applied(receipt, undoAvailable) → undone
冲突 resolution 变化 → 重新计算 capacity/canApply（本地纯函数，无需重读 pack）
库内容变化/plan 过期 → apply 拒绝 stale-plan → 需重新 preview
```

| 库中同名 Look | grade/LUT 相同 | 预览状态 | 默认动作 | 可选动作 |
|---|---|---|---|---|
| 无 | - | `new` | 新增（新 UUID） | 取消勾选跳过（本版默认全选 new） |
| 有 | 是 | `identical` | 跳过 | - |
| 有 | 否（含 LUT 不同） | `conflict` | `skip` | `rename`（uniqueName）/ `replace`（显式+confirmReplace） |
| 名称/grade/LUT 非法 | - | `invalid` + reason | 跳过 | - |
| 当前 100 + 新增 > 100 | - | 预览列出 | `apply` 拒绝 `capacity-exceeded` | 降低勾选/重命名不增加净数? rename 仍新增；replace 不增加；用户可取消部分行 |

| 操作 | 前置 | 结果 |
|---|---|---|
| export 空库 | - | `empty-library` 零写 |
| export 目标已存在 | `overwrite=false` | `file-exists` 零写 |
| preview 损坏 manifest/哈希不符/LUT 缺失/路径穿越/symlink | - | 整包失败对应 code，零写 |
| apply 缺 confirm / replace 无 confirmReplace | - | `confirm-required` / `replace-confirm-required` 零写 |
| apply plan 过期或库已变 | - | `stale-plan` 零写 |
| apply 持久化失败 | - | 回滚库快照 + 清理本次新复制 LUT，`write-failed` |
| undo 在 apply 后库又被修改 | fingerprint 不符 | `undo-stale` 零删除（不动用户后续编辑） |
| undo 无 receipt / 重启后 | - | `undo-unavailable` |

错误码：`invalid-schema`、`unsupported-version`、`invalid-manifest`、`pack-too-large`、`looks-too-large`、`too-many-looks`、`pack-hash-mismatch`、`looks-hash-mismatch`、`duplicate-in-pack`、`invalid-name`、`neutral-grade`、`lut-missing`、`lut-invalid`、`lut-too-large`、`total-lut-too-large`、`path-traversal`、`symlink-rejected`、`empty-library`、`file-exists`、`read-failed`、`write-failed`、`capacity-exceeded`、`confirm-required`、`replace-confirm-required`、`plan-not-found`、`stale-plan`、`nothing-to-import`、`undo-unavailable`、`undo-stale`、`path-invalid`。

### 5.5 UI 线框（文字）

```
ColorLookSheet（scope = Global）
┌──────────────────────────────────────────────────────────────┐
│ Color Looks                                                   │
│ Stored on this Mac and reusable across projects.              │
│                    [Export Library Pack…] [Import Library Pack…]│
│ [ Project | Global ]                                          │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ Warm Film    [应用到选择] [复制到工程] [重命名] [删除]      │ │
│ │ ...                                                      │ │
│ └──────────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────────┘

VideoLookLibraryPackSheet（640×580）
┌──────────────────────────────────────────────────────────────┐
│ Import Global Look Library                                    │
│ Pack: DesireLookLibrary-20261224-1200       [Choose Pack…]    │
│ New 3  Identical 1  Conflict 1  Invalid 0  Capacity 96/100    │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ Teal Night   [New]                                        │ │
│ │ Warm Film    [Identical]  skip                            │ │
│ │ Film 01      [Conflict ⚠]  [Skip ▾] [Rename] [Replace]    │ │
│ │ Bad Look     [Invalid: lut-invalid]                       │ │
│ └──────────────────────────────────────────────────────────┘ │
│ ⚠ Replace overwrites the existing global Look's grade/LUT     │
│ [Cancel] [Apply Import…]        → 确认后 [Undo Import]        │
└──────────────────────────────────────────────────────────────┘
```

### 5.6 性能与安全预算

- 上限：100 Look / 单 LUT 4 MB / 总 LUT 16 MB / manifest 64 KB / looks.json 1 MB；读取/哈希/复制目标 < 1 s（SSD 本机）；不联网；不读工程文件/时间线素材。
- 路径安全：pack 目录逐项验证相对路径/无 `..`/非 symlink；LUT 文件名必须 `<sha256>.cube` 并由 manifest 记录；只写入受管 LUT 目录；导出不写绝对路径；临时写 + 读回 + `.bak`；失败回滚并清理本次新增 LUT。
- 库兼容：不改 `VideoLookLibraryCore.schema`（仍 `desire-video-look-library/1`）；只增 pack schema 与 service；store 新方法不改既有行为；不新增同步域/UserDefaults；权限 0700/0600 沿用。

### 5.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `VideoLookLibraryPackCore.swift`：schema/Manifest/PackLook/limits/canonical hash/Preview 分类/applyPlan/路径校验/容量；`tests/run.sh` + `testV0951Core` | harness：roundtrip；排除绝对路径/工程数据/id；hash 篡改/manifest 篡改；LUT 缺失/坏/超限/非 `.cube`；同名 identical/conflict/skip·rename·replace 计划；容量 100 边界；路径穿越/symlink 非法名；apply 计划新 UUID/replace 保留 id/rename 唯一名 |
| Service/Store | `VideoLookLibraryPackService.swift`（export/preview/apply/undo + receipt + TTL + fingerprint）；`VideoLookLibraryStore` 新增 pack 快照/替换方法；共用 LUT 校验 helper | 桥 E2E：导出目录布局/哈希/无绝对路径；preview 分类；apply new/rename/replace；LUT 文件进入 `VideoProLUTs` 且字节一致；stale/confirm/replace-confirm；undo 恢复快照并删除新增未引用 LUT；undo-stale；失败回滚（以无效 LUT/临时故障模拟）；重启后库内容保留、undo 不可用 |
| UI | `ColorLookSheet` global actions 两按钮（旧 project 文案/标识不变）；`VideoLookLibraryPackSheet`（`DesireSheetScaffold`）+ 三语/AX/快照 | E2E `video-look-library-pack`（≥16）：bridge 全流程 + AX 打开 Sheet/预览行/冲突选择/应用/撤销；快照验证按钮显隐；既有 `video-colorlook-library`/`video-color-look`/`video-lut-health`/`video-project-pack` 回归通过；本地化/格式/Sheet 检查 |
| 文档/可发现性 | `docs/BRIDGE.md` 新 4 端点 + pack 格式；不改工程 pack 端点文档语义 | check-routes 通过；无新增工具名；`tests/targeted.json` 登记 `video-look-library-pack` |

**依赖与批次**：Core（批 1）→ Service/Store/桥（批 2）→ UI/E2E（批 3）；复用现有 LUT 校验 helper 时先做 Day-0 确认其可提取且不改变既有行为。

### 5.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| replace 意外覆盖用户全局 Look | 默认 skip；replace 逐行显式 + 二次确认（`confirmReplace`）；receipt 可一步 undo；`undo-stale` 不做覆盖式恢复；预览列差异 |
| LUT 资产半写/孤儿文件 | 先复制到临时文件校验 SHA → 再原子移入受管目录 → 再持久化库；任一步失败回滚库快照并删除本次新增 LUT；undo 只删本次新增且未被引用文件 |
| 恶意/损坏 pack 路径穿越/符号链接/超大 | manifest 大小/LUT 大小数量上限；拒绝绝对路径/`..`/symlink/文件名不规范；整包 schema/hash 校验；失败零写 |
| 与工程 Look pack 混淆 | 独立 schema `desire-video-look-library-pack/1` + 独立 Core/Service/桥前缀 `/video/look-library/pack/*`；不改工程包代码/端点；回归 `video-project-pack` |
| 库损坏 | 沿用 store `.bak`/临时写/读回/corrupt 副本回退；导出前读内存库不重写库；失败不破坏原库 |

---

## 6. ⑥ ImagePro I-22：批量水印逐图参数覆盖（M）

### 6.1 用户场景

用户对一批照片批量加水印时，大多数照片用统一参数（文字/图片、位置、透明度、缩放、平铺），但个别照片需要不同的水印文字、大小、透明度或位置（例如某张已有 logo 需更淡、某张要不同文案）。现在 manifest 只有全局 `operation`，无法对单张设置不同参数，只能拆成多个批次或手工另处理。希望：在批次内对单张覆盖参数、查看哪些项使用「自定义」、清除覆盖恢复跟随批次默认；重新处理/失败补跑按每项有效参数执行；旧 manifest 仍可读，运行中不改参数避免竞态。

### 6.2 现状依据（2026-12-24 `main` `440e9be1` 复核）

- **EXISTS** manifest 纯逻辑：`ImageBatchWatermarkManifestCore.swift:4-11` schema `image-batch-watermark/1`、`maxAttempts=10`、`maxItems=2000`；`:13-66` `Item`（id/sourceRelativePath/outputRelativePath/state/attempts/errorCode/lastAttemptAt，手写 decode/encode）；`:67-106` `Manifest`（schema/batchID/jobID/folder/outputDir/createdAt/**operation: ImageWatermarkParams**/items/summary，手写 `decodeIfPresent`）；`:108-146` `makeManifest`/encode/decode（`schema` 常量）。
- **EXISTS** Store 流程：`ImageBatchWatermarkStore.swift:175-220` `start(folder:params:conversationID:)` 校验 `ImageWatermarkValidation.code`、生成 manifest（`operation: params`）、`saveManifest`（`.bak` + 临时写 + 读回）；`:221-286` `launch` 逐项 `processOne(source:outDir:params: current.operation)` 并更新状态/写 manifest；`:287-320` `processOne` 调 `ImageWatermarkRenderer.render(original, params:)`；`:320+` `retryFailed` 用 `manifest.operation` 重跑失败项；`maxAttempts`/失败码。
- **EXISTS** UI/工具/桥：`ImageBatchWatermarkSheet.swift:6-154` 单套 `params` 表单 + 预设 + 开始按钮（`:224` 调 `store.start`），无逐项列表/覆盖入口；`BrowserToolProvider+Jobs.swift:752-775` Agent 工具 `batchWatermarkImages` 调 `store.start`（风险/审批分类已有）；桥 `/image/batch-watermark/start`、`/manifest`、`/retry`（`AutomationServer+V0948.swift:26-30,692-694`）；DIAG hold/preset 已有。
- **MISSING** 逐图 override 字段/类型、有效参数解析、覆盖编辑 API/UI/桥、重跑按项生效、v2 兼容/测试。

### 6.3 设计契约

- **Core `ImageBatchWatermarkManifestCore` 扩展（Foundation-only，进 harness）**：
  - schema 升为 `image-batch-watermark/2`（`static let schema = "image-batch-watermark/2"`, `legacySchema = "image-batch-watermark/1"`）；`validate` 接受 `/1` 与 `/2`（其余字段校验沿用；未知 schema 返回 nil，沿用既有 `decode` 失败语义）；`Manifest.init(from:)` 读取 `/1` 或 `/2` 后把 `schema` 规范为 v2（`encode` 恒写 v2）；`ImageBatchWatermarkManifestCore.encoder/decoder` 两端统一（现有 `JSONEncoder` pretty+sortedKeys / `JSONDecoder`）。
  - `Item` 新增 `var override: ImageWatermarkParams? = nil`（CodingKeys 增加 `override`；`decodeIfPresent`；`encodeIfPresent`）；其它字段不变；旧 `/1` 文件解码得到 `override=nil`，`state/attempts/...` 保留。
  - `Manifest` 解码：`schema` 读取 `/1` 或 `/2`，内部可规范为 `schema` 常量 v2（但保留 `sourceSchema`? 简单：`schema` 字段接受两者，初始化/编码为 v2；测试验证旧文件能读）；`operation` 仍为基础参数。
  - 新增纯函数：
    - `effectiveParams(for item: Item, manifest: Manifest) -> ImageWatermarkParams`：`item.override ?? manifest.operation`（对 override 先 `clamped`；若 override 存在但 `ImageWatermarkValidation.code(override) != nil` → 不返回基础参数，返回原值并让 process 层以 `invalid-override` 失败；提供 `validationCode(for:)` helper）。
    - `setOverride(itemID: UUID, params: ImageWatermarkParams?, in manifest: inout Manifest) -> Result<Void, OverrideError>`：校验 item 存在、job 状态（由 Store 判断）、params 合法（`ImageWatermarkValidation.code == nil`）→ `clamped` 后写入；`nil` 清除；若 `ImageWatermarkValidation` 失败返回 `.invalidOverride(code)`；不得跨项修改。
    - `setBaseOperation(_ params:, in manifest: inout Manifest)`：校验合法后替换 `manifest.operation`；不动 `override`；`summary` 不变。
    - `clearAllOverrides(in manifest: inout Manifest) -> Int`。
    - 复用既有 failed 项筛选（`failedItemIndices`/现有 `retryFailed` 语义：只重跑 failed 项；不改变 done）；不新增重复筛选函数。
  - 运行/补跑：`Store.launch` 每个 item 取 `effectiveParams`（若 `validationCode != nil` → 直接置 failed `invalid-override`，不调用 renderer、不写输出）；`processOne` 参数化接收 `params`；`retryFailed` 对每个失败项用 `effectiveParams(for:)`（在构造新 job 或恢复原 manifest 时把该 item 的 override 一同带入）；`retryFailed` 的取消/输出保留逻辑不变。
- **Store `ImageBatchWatermarkStore` 扩展（@MainActor）**：
  - 维护 active manifests 访问（沿用既有 manifest 读取路径；如无内存缓存则按 `JobStore` artifactURL/outputDir 解析 `manifest.json`，Day-0 核对桥 `/manifest` 的实现并复用）。提供：
    - `setOverride(jobID: UUID, itemID: UUID, params: ImageWatermarkParams?) -> Result<OverrideReceipt, Failure>`：找到 manifest 文件（outputDir 来自 JobStore artifactURL 或既有路径解析）；若作业状态 `running/paused`（`JobStore.shared.job(id:)?.state == .running` 或 `cancelledJobs` 无效）→ `job-active` 零写；读 manifest（损坏/缺失 → `manifest-not-found`）；`setOverride` 纯函数校验；只在内存副本改后 `saveManifest`（`.bak` + 读回）；成功返回 `{itemID, effectiveSource: "custom"|"batch", jobID}`；不自动重新渲染已完成项。
    - `clearOverride(jobID:itemID:)` / `clearAllOverrides(jobID:)` 同上；`job-active` 拒绝。
    - `updateBaseOperation(jobID:params:)`：仅非运行态；所有无 override 项的有效参数随之变化（不自动重跑 done）；返回变更项数。
    - **重跑路径**：`retryFailed(jobID:)` 保持现有签名并新增/复用 `retryFailed(jobID:overrideUpdates:)` 或先允许在非运行态 setOverride 再 retry；重跑生成新 job 时 manifest 复制原 items 的 override（按规范；done 输出保留）；新 job 的 `operation` = 原基础参数。
    - 状态判定：`JobStore` 的 `state == .running` → `job-active`；`finished/failed/cancelled` 允许编辑（仅影响后续 retry 或未处理项）；若 retry 进行中新 job 进入 running 同样 `job-active`。
  - 失败/回滚：`saveManifest` 已 `.bak` + 临时写 + 读回；set 失败不改变原文件（纯函数先校验）；若写入失败返回 `write-failed`；原 manifest 保留。
- **UI**：
  - `ImageBatchWatermarkSheet` 保留现有单套参数表单 + 预设/开始；新增按钮 `Per-image Overrides…`（AX `image.batchWatermark.overrides.open`，无活跃/最近批次或批次项为空可禁用/提示先开始批次；选择哪个 job：默认最近一次 `image-batch-watermark` 作业，若有多个提供 Picker job 列表（标题/时间/状态））。
  - `ImageBatchWatermarkOverridesSheet`（`DesireSheetScaffold`，width 640 / height 560）：顶部 job 选择/状态（若运行中显示只读提示「作业运行中，完成后可编辑覆盖」）；列表行：源文件名（`sourceRelativePath` 最后一段）、状态胶囊（pending/done/failed/cancelled）、有效参数摘要（`自定义` 徽标或 `批次默认` + 文本/图片/透明度/缩放/平铺简摘）、按钮 `Edit…`（done 项只读查看；pending/failed/cancelled 可编辑；运行中所有禁用）与 `Reset`（有 override 时可用）；底部 `Clear All Overrides` + Close；Edit 弹内联编辑区（复用/提取 `ImageWatermarkParams` 表单控件：Kind/文本/图片路径/Opacity/Scale/Tile + 保存/取消；图片路径沿用现有选择器或文本输入），保存调 `setOverride`，Reset 调清除；错误文案展示。AX `image.batchWatermark.overrides.sheet`、`.jobPicker`、`.row.<index>`、`.edit.<index>`、`.reset.<index>`、`.clearAll`、`.saveEdit`、`.close`。
  - 保持现有 Sheet 的预设 pack 按钮/undo 行为不变（I-20/I-21 回归）。
- **桥**（扩展 `AutomationServer+V0948.swift` 或新 `+V0951` 扩展；尽量放新扩展以免主文件重编，路由静态清单同步）：
  - `POST /image/batch-watermark/override` `{jobID:uuid, itemID:uuid, params:object|null}`（`params:null` 清除）→ `{ok, itemID, override:bool, effectiveSource, manifestSummary}`；运行中 `job-active`。
  - `POST /image/batch-watermark/override/clear` `{jobID:uuid, itemID?:uuid}`（itemID 缺省清全部）→ `{ok, cleared}`。
  - `POST /image/batch-watermark/base-operation` `{jobID:uuid, params:object}` → `{ok, affectedCount}`。
  - 既有 `/start`、`/manifest`、`/retry` 保持行为；`/manifest` 响应扩展返回每项 `override`/`effectiveSource`（新增字段，旧字段不变）。
  - 全部 `ep(...)`/BRIDGE/check-routes；不新增工具名；不改 `batchWatermarkImages` 现有参数语义（可在未来加可选覆盖，本版不做）。
- **持久化**：manifest schema v2，`Item.override` Optional + `decodeIfPresent`/`encodeIfPresent`；`.bak`/临时写/读回沿用；不新增同步域/UserDefaults；旧 v1 manifest 读后写回自动升 v2（保留所有字段）。

### 6.4 状态机、真值表与错误码

```
batch job: pending/job running (JobStore .running) → finished/failed/cancelled
override edit permitted only when job not running:
  idle/terminal → setOverride/clear → saveManifest(.bak) → idle/terminal (next retry uses it)
  running → reject job-active (零写)
item processing:
  effective = item.override ?? manifest.operation
  if override != nil && validationCode(override) != nil → item.state=failed, errorCode="invalid-override"（不调用 renderer、不写输出）
  else render(effective) → done/failed
retryFailed:
  failed items only → new job manifest carries original per-item override + base operation → effective per item
```

| 项状态 / 作业状态 | Edit override | Reset | 生效时机 |
|---|---|---|---|
| pending, 非运行 | 允许 | 允许（有覆盖时） | 本次运行到该项时 |
| failed/cancelled, 非运行 | 允许 | 允许 | 下次 retry 时 |
| done, 非运行 | 禁止（可查看） | 禁止 | 不会自动重跑；如需重做用 retry 不包含 done |
| 任意, 运行中 | 禁止 `job-active` | 禁止 `job-active` | - |
| 修改基础参数, 非运行 | 允许（仅影响无 override 项） | - | 下次运行/retry 的无覆盖项 |
| 旧 v1 manifest（无 override） | 首次 set 写 v2 | - | 所有项按基础参数 |

错误码：`manifest-not-found`、`item-not-found`、`job-active`、`invalid-override`（带 `ImageWatermarkValidation` code，如 empty-text/invalid-image/…）、`invalid-params`、`save-failed`/`write-failed`、`nothing-to-retry`、`item-not-retryable`（沿用既有）、`read-failed`。Agent 工具（若有）走现有 `Error: ` 前缀；本版不新增工具。

### 6.5 UI 线框（文字）

```
ImageBatchWatermarkSheet（现有，底部/顶部按钮）
┌──────────────────────────────────────────────────────────────┐
│ Batch Watermark                                               │
│ ... 现有预设/参数表单 ...                                       │
│ [Per-image Overrides…]                         [Close]        │
└──────────────────────────────────────────────────────────────┘

ImageBatchWatermarkOverridesSheet（640×560）
┌──────────────────────────────────────────────────────────────┐
│ Per-image Overrides · Job: Batch watermark photos (Failed)    │
│ [job: photos (今天 12:00) ▾]     [Clear All Overrides] [Close]│
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ a.jpg   done     批次默认  © 2026 · op80% · tile         │ │
│ │    [Edit…(只读)]                                          │ │
│ │ b.jpg   failed   [自定义]   CONFIDENTIAL · op50% · 0.08  │ │
│ │    [Edit…] [Reset]                                        │ │
│ │ c.jpg   pending  批次默认  © 2026 · op80% · tile         │ │
│ │    [Edit…]                                                │ │
│ └──────────────────────────────────────────────────────────┘ │
│ 运行中提示：「作业运行中，完成后可编辑覆盖」                     │
└──────────────────────────────────────────────────────────────┘
编辑区（inline / small sheet）：Kind [Text|Image] 文本/图片路径 Opacity Scale Tile [Save] [Cancel]
```

### 6.6 性能与安全预算

- manifest 上限 2000 项；override 编辑 O(1) 查找 + 一次 JSON 编解码（≤数百 KB）；读回/写回 < 20 ms；运行中拒绝避免与后台 loop 竞态；批处理逐项仍顺序执行（既有行为，不改变并发/取消/内存）。
- 不新增图像渲染逻辑；override 经既有 `ImageWatermarkParams.clamped` + `ImageWatermarkValidation` 校验（复用 text/imagePath/图像文件校验）；输出仍写 `Watermarked/`，不覆盖源图/不覆盖已有完成输出（沿用既有 avoid-overwrite 逻辑）；manifest 损坏回退 `.bak` 沿既有；无网络/同步。
- 隐私：manifest 已有 sourceRelativePath/outputDir 绝对路径（沿用 I-19），不新增敏感字段；桥仅本地自动化面；不读取图片内容返回给模型。

### 6.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | manifest v2：`Item.override` + schema 兼容 + `effectiveParams`/`setOverride`/`setBaseOperation`/`clearAll`/`retryable`；`tests/run.sh` + `testV0951Core` | harness：旧 v1 JSON 解码 `override=nil`；v2 roundtrip；set/clear/clearAll/base operation 影响；clamp/非法 override 校验（不静默回退）；done/状态过滤纯函数；maxItems/编码兼容 |
| Store | `ImageBatchWatermarkStore`：manifest 查找/job 状态/`setOverride`/`clearOverride`/`clearAllOverrides`/`updateBaseOperation`；`launch`/`processOne`/`retryFailed` 按项有效参数 + `invalid-override` 失败路径；`.bak`/读回 | 桥/SDK E2E：运行中拒绝零写；停止后覆盖 pending/failed；done 拒绝/不重跑；retry 使用每项 override 与保留 done；invalid override 项 failed 且不产生输出；源图字节不变；重启/manifest 文件保留 |
| UI | `ImageBatchWatermarkOverridesSheet` + `ImageBatchWatermarkSheet` 入口 + job Picker + 编辑表单（复用样式/`DesireSheetScaffold`）+ 三语/AX/快照 | E2E `image-watermark-overrides`（≥14）：桥设置覆盖→处理（用两图不同文本/透明度/位置，验证输出 PNG 像素差异或 manifest 记录）→清覆盖→retry 使用基础；UI Sheet 打开/编辑/保存/Reset/运行中禁用提示；v1 manifest 兼容；错误文案；本地化/Sheet/格式检查 |
| 桥/文档 | 3 个桥端点 + `/manifest` 增字段 + ep/BRIDGE/check-routes；`docs/BRIDGE.md` 记 schema v2 兼容 | 桥 E2E 覆盖；check-routes；回归 `image-watermark-preset-pack`、`v0948-deep` 水印相关、`image-export-watermark` |

**依赖与批次**：Core（批 1）→ Store/桥（批 2）→ UI/E2E（批 3）；复用 `ImageWatermarkParams` 表单时先看能否抽共享子视图（不改变批量 Sheet 现有 AX/行为）。

### 6.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 运行中改覆盖导致竞态/半状态 | 所有覆盖写操作先查 job 状态，`running` 返回 `job-active` 零写；UI 运行中禁用编辑；E2E hold 作业测拒绝路径 |
| 非法 override 静默回退基础参数导致误输出 | 校验失败返回 `invalid-override`，处理时该项直接 failed 不 renderer/不写输出；set 阶段先校验拒绝；测试断言零写 |
| done 项被误认为会重做 | UI done 项只读；文档/文案说明覆盖只影响后续运行/补跑；retry 仅 failed（沿用既有语义） |
| manifest v2 旧版本不兼容 | 解码接受 v1（`override` 缺键 nil）；写回 v2；旧版应用读 v2 会忽略未知键（JSON Codable 默认），不破坏基础字段；发布前用 v1 夹具回归 |
| 覆盖后输出覆盖已有文件/源图 | 沿用现有 outputRelativePath/唯一命名/源图只读；不改变输出目录规则；测试校验源图哈希不变 |

---

## 7. ⑦ 办公能力 O-24：XLSX 工作表保护识别、只读降级与写回保留（M–L）

### 7.1 用户场景

用户打开一个被保护的工作表（来自 Excel/WPS/Google Sheets 导出的 `.xlsx`，含 `<sheetProtection sheet="1" …/>`），现在 Desire 的表格查看器照常允许输入/编辑并通过按格补丁写回文件，结构操作（合并、列宽、冻结、重命名/隐藏等）也不拦，可能绕过保护或在不该改的表上误写。用户希望：打开就明确看到「此工作表受保护，只读」的锁标识，不能编辑单元格/结构；Agent `editDocument`/条件格式/结构桥端点也 fail-closed 返回 `sheet-protected` 且**零写**（不建 `.bak`）；未被保护的工作表/工作簿照常可用；写回其他表时保留原保护 XML 字节，不破坏文件；不要求输入密码或绕过保护。

### 7.2 现状依据（2026-12-24 `main` `440e9be1` 复核）

- **EXISTS** XLSX 读取：`SpreadsheetReader.Sheet` 字段（`SpreadsheetReader.swift:12-36`：name/rows/truncatedRows/formulas/displayRows/date1904/rowNumbers/structure/conditional/calcSettings/textDialect）**无保护字段**；`readXLSX`（`:92-144`）解包读取 workbook/sheet/styles 并 `parseSheet`；`readStructure`（`:152-162`）解析结构；`parseSheetRows`/`parseSheet`（`:334-352`）。
- **EXISTS** 结构解析/写回：`SpreadsheetStructureCore.Structure`（`SpreadsheetStructureCore.swift:48-58`：merges/colWidths/rowHeights/freeze/hyperlinks）无 protection；`parse`（`:89-134`）；`apply` 仅重建 `<cols>/<mergeCells>/<hyperlinks>/<pane>` 等；`XLSXSheetStructureCore`（`Features/Office/XLSXSheetStructureCore.swift`）解析 workbook/rels、隐藏可见性（v0.9.49 O-22）、增删改名/复制/移动；`XLSXSheetStructureService.inspect/perform`（`XLSXSheetStructureService.swift:52-78,78-211`）。
- **EXISTS** 查看器编辑/保存：`SpreadsheetViewerView.swift:1446-1453` 仅按 `!cell.readOnly && !cell.coveredByMerge` 决定是否进入编辑；`saveWithResult`（`:329-455`）仅检查共享/数组公式只读（`:370-376`）；`SpreadsheetXLSXWriter.update`（`SpreadsheetXLSXWriter.swift:499-575`）按格补丁 `patchSheetXML`（`:215-239`）保留未触碰 XML；`updateStructure`（`:595-640`）只改 cols/merge/hyperlinks/pane；`lockedFormulaCells`（`:169-189`）只针对共享/数组公式。
- **EXISTS** Agent/桥写入口：`editDocument` 的 xlsx 单元格分支（`BrowserToolProvider+DOMTools.swift:5250-5362`）用 `SpreadsheetXLSXWriter.update`；条件格式写回（`BrowserToolProvider+DOMTools.swift:4903-4935`、`SpreadsheetXLSXWriter.patchConditional`、桥 `AutomationServer+Office.swift:97-133`）；结构桥 `GET /spreadsheet/sheets`、`POST /documents/spreadsheet/sheet-op`（`AutomationServer+V0948.swift:18-21,237-255,688-689`）；`readSpreadsheet` 只读。
- **MISSING** 全仓 `grep -rn "sheetProtection\|workbookProtection\|protectedRange" apps/macos/Desire tests/` 无命中：无保护解析/模型/UI 只读/写前门禁/保留测试。

### 7.3 设计契约

- **纯逻辑 `XLSXSheetProtectionCore`（Foundation-only，进 harness）**：
  - `SheetProtection: Equatable, Sendable, Codable`：`isEnabled: Bool`（worksheet `<sheetProtection>` 存在且 `sheet` 属性为 `1`/`true`）、`objects: Bool?`、`scenarios: Bool?`、`hasPassword: Bool`（存在 `password`/`hashValue` 等属性任一，仅记录存在不读取/不解析）、`rawAttributeNames: [String]`（有序摘要，可选）。
  - `WorkbookProtection: Equatable, Sendable, Codable`：`lockStructure: Bool`（`<workbookProtection lockStructure="1|true">`）、`lockWindows: Bool?`、`lockRevision: Bool?`、`hasPassword: Bool`。
  - `parseSheetProtection(sheetXML: String) -> SheetProtection?`：只匹配 worksheet 根下的 `<sheetProtection ...>`（含自闭合/成对标签；不匹配 `<sheetPr>` 或字符串内文本）；XML 属性解析支持单/双引号、属性顺序任意、XML 实体（`&amp;` 等）基本解码；`sheet` 值按 XML boolean（`1`/`true`，大小写不敏感；缺省 false）；未知属性忽略但计入 raw 摘要；不解析/不验证密码哈希；解析失败/格式异常 → 返回 nil（视为无保护但不崩溃，且不阻止读取；写回保留原 XML）。
  - `parseWorkbookProtection(workbookXML: String) -> WorkbookProtection?`：匹配 `<workbookProtection ...>`（位于 `<workbook>` 下）；`lockStructure`/`lockWindows`/`lockRevision` XML boolean；`hasPassword` 同上。
  - `isSheetProtected(_:)` = `parseSheetProtection(...)?.isEnabled == true`；`isWorkbookStructureLocked(workbookProtection:)`。
  - `Summary`/JSON payload helper（桥/`inspect` 输出：`{sheetProtection: {present, enabled, hasPassword, …}?, workbookProtection: {lockStructure, hasPassword}?}`）。
- **Reader/Structure 模型接线**：
  - `SpreadsheetReader.Sheet` 新增 `var protection: XLSXSheetProtectionCore.SheetProtection? = nil`（默认 nil，不破坏既有构造/调用）与便捷 `var isProtected: Bool { protection?.isEnabled == true }`；`readXLSX` 在解析 sheetXML 时填入（`parseSheetProtection`）。CSV/TSV 始终 nil。
  - `XLSXSheetStructureCore.WorkbookInfo` 新增 `structureProtection: XLSXSheetProtectionCore.WorkbookProtection? = nil`（或 `structureProtected: Bool`）；`parseWorkbook` 读取 workbook.xml 时填入；`SheetRef` 增加 `protected: Bool = false`（若 Codable/Equatable，提供默认值/兼容构造；不写坏旧 JSON——仅内存/桥输出）。`inspect` 返回新增 `protected` 字段与 `workbookStructureProtected`；`SheetRef` 原字段名不变。
  - 新增 helper：`XLSXSheetProtectionCore.sheetPartsAndProtection(path:)` 或复用 `XLSXSheetStructureService` 的解包/part 解析，在写前获取目标 sheet 保护状态与 workbook lockStructure（避免每次写都解析全 workbook 两次：一次读一次 gate）。
- **写前门禁（全部 fail-closed、零写、无 `.bak`）**：
  - Viewer `SpreadsheetViewerView`：
    - 进入表格时（每个 sheet 切换/重载）从 `SpreadsheetReader.readXLSX` 的 `sheet.protection` 取当前表保护；`@State isSheetProtected`；保护时：
      - 顶部显示只读条（锁图标 + `Sheet is protected — read-only`，AX `spreadsheet.protectedBanner`）；单元格双击/回车不进入编辑（`isEditing` 条件加 `!isSheetProtected`）；`commitEdit` 防御性拒绝并清 editing 状态；结构编辑按钮（合并/列宽/行高/冻结/超链接，`showStructure` 等）禁用并 `.help("Protected sheet")`；条件格式/图表等写操作按钮同样禁用或点击时拒绝（按 Day-0 列出 Viewer 所有写入口：结构/条件格式/导出另存为 xlsx 值复制不修改源文件可保留为只读副本? `另存为 xlsx（值 only）` 写新文件不写源——允许并文档说明；`导出 HTML`/复制只读允许）。
      - 保存路径硬闸：`saveWithResult` 在 `SpreadsheetLimitsCore.savePolicy` 后、**任何 `OfficeBackupHistoryService.beginBackup` 之前**，检查 dirtySheets 中任一 `sheetBuffers[index]?.isProtected == true` → flash 本地化消息 + 返回 `["ok": false, "saved": false, "code": "sheet-protected", "scope": "sheet"]`（零写、无 `.bak`）；即使外部通过状态污染导致保护表有 dirty 也不写。
      - 保存结构编辑 `applyStructureEdit`：若当前表受保护 → 拒绝并提示，不调用 writer；若 workbook `lockStructure` 且操作为结构写作? Viewer 里结构编辑（合并/列宽等）属表内容结构，保护表已拒；不涉及跨表。
    - `SpreadsheetStructureSheet`（表结构编辑 sheet）：对保护表禁用所有操作/显示锁提示；谨慎：sheet 隐藏/重命名等在 `XLSXSheetStructureService` 门禁中也拒（见下）。
  - `SpreadsheetXLSXWriter`：
    - `update(file:sheets:)`：每个待 patch 的 sheet 先检查原始 sheet XML 的 `parseSheetProtection(sheetXML)?.isEnabled`；若目标 sheet 保护且存在任何 cell change（`changedRefs` 非空）→ 返回 false（或新增 throwing/诊断版让调用方区分 `sheet-protected`）；为避免 Breaking 现有 Bool API，新增 `updateChecked(...) -> Result<Void, WriteError>`（内部复用）或预检 helper `protectedChangedSheet(...)`；调用方（Viewer、editDocument）在写前用 `SpreadsheetReader.readXLSX` 的 `sheet.isProtected` 直接判定并返回 `sheet-protected`（不建 backup）——writer 内再加防御性检查（Bool 返回 false 时调用方映射 `sheet-protected`）。定义：`SpreadsheetXLSXWriter.update` 对受保护表任何改动直接拒绝返回 false，调用方先预检给出 `sheet-protected` 错误码，零写。
    - `updateStructure(file:sheetIndex:edits:output:)`：读取目标 sheet XML 的保护；`isEnabled` 且 edits 非空 → throw `StructureError.sheetProtected`（新增 case）；若结构编辑只影响未保护表则正常；输出只改目标表文件，其余表（含保护表）逐字节保留。
    - `patchConditional(file:sheetIndex:...)`：目标表保护 → 拒绝（throw/返回 false，调用方映射 `sheet-protected`）；`xlsxConditionalWrite` 桥先读保护并返回 `sheet-protected` 零写。
    - **保留**：`patchSheetXML`/`applyCellChanges`/`apply` 不改/不删 `<sheetProtection>` 与 workbook `<workbookProtection>`；`updateStructure` 的重建只替换既有块，保护元素保持原样；测试断言写回后（针对未保护表/未保护的另存场景）原保护 XML 字符串仍在且字节不变（对未触碰表整 part 字节不变）。
  - `XLSXSheetStructureService.perform`：
    - `op` 为 `rename/duplicate/delete/move/hide/unhide` 等：解析目标 sheet 保护与 workbook `structureProtection`：
      - 若 `workbookProtection.lockStructure == true` → 拒绝 `sheet-protected`（scope `workbook-structure`）零写（覆盖 add/rename/delete/move/hide/unhide/duplicate 全部结构操作）。
      - 若目标 sheet `isEnabled` 且操作修改该表（`rename/delete/hide/unhide`）→ 拒绝 `sheet-protected`（scope `sheet`）零写；`duplicate` 的源表受保护时保守拒绝 `sheet-protected`（scope `sheet`）；`move` 涉及任一保护表时拒绝 `sheet-protected`（scope `sheet`）；`add` 新表在未锁结构时允许。
    - `inspect` 输出每表 `protected` + workbook `structureProtected`；`Outcome` 返回中包含更新后的 protection 状态；所有失败在备份/临时写之前返回（零写、无 `.bak`、无输出文件）。
    - 失败 `Failure.sheetProtected` → 桥 `code: "sheet-protected"`, `scope: "sheet"|"workbook-structure"`, message 本地化；文档/WRITE 说明。
  - `BrowserToolProvider+DOMTools.swift` `editDocument`：
    - xlsx 单元格分支在读取 `sheet` 后（`readXLSX`）若 `sheet.isProtected` → 在 `OfficeBackupHistoryService.beginBackup` 之前返回 `Self.fail("sheet-protected: worksheet \(sheetIndex) (\(sheet.name)) is protected — read-only in Desire")`（模型可见 `Error: ` 前缀）；条件格式分支（`op: "conditional"`）同样检查；零写、无 backup、不记录 `AgentActionStore.recordFileMutation`。
    - `readSpreadsheet`/`readDocument` 只读不拦；返回的允许编辑提示可标注保护（可选：在 readDocument 的 xlsx 可编辑提示处加「(protected — read-only)」，不改变既有字段/格式核心）。
  - `AutomationServer` 桥：`POST /documents/xlsx/conditional`、`POST /documents/spreadsheet/sheet-op` 对 `sheet-protected` 返回 `{ok:false, code:"sheet-protected", scope, error:"Error: sheet-protected"}`；`GET /spreadsheet/sheets` 与 `/documents/preflight`（若相关）新增保护字段（只读）；ep/BRIDGE 更新。
- **不实现**：密码校验/解锁/移除 protection；不编辑 `workbookProtection` 密码字段；不支持加密 `.xlsx`（现有失败路径保留）；不提供「取消保护」按钮；不把只读降级写成安全边界（文档说明仅产品行为，保护仍由原文件哈希/Excel 控制）。

### 7.4 状态机、真值表与错误码

```
Workbook/Sheet 加载:
  readXLSX / readStructure / inspect → parseSheetProtection + parseWorkbookProtection
    → sheet.isProtected ? 只读模式（banner + 禁用编辑/结构） : 正常可编辑
Viewer 保存:
  dirtySheets 非空 && 任一 dirty sheet protected → sheet-protected（零写，无 .bak）
  否则沿用既有 savePolicy/formula lock/backup/update 流程（保留 protection XML）
结构操作（Viewer/Sheet/桥/direct service）:
  gate(protection, op) → 允许 → 既有 apply/backup/verify
                       → 拒绝 → sheet-protected（scope=sheet|workbook-structure），零写无 .bak
Agent editDocument / conditional:
  xlsx 且目标 sheet protected → Error: sheet-protected（不审批? 审批前/后执行均在写前拒绝；不写备份/不记 mutation）
```

| 文件状态 | Viewer 编辑 | Viewer 保存 | 结构操作 | Agent editDocument | 写回后 XML |
|---|---|---|---|---|---|
| 无 `sheetProtection`/`sheet="0"` | 允许 | 正常 | 允许（除 workbook lockStructure） | 允许 | 原样/不变 |
| `<sheetProtection sheet="1">` | 只读 + banner；不可编辑 | dirty 时 `sheet-protected` 零写 | 目标该表操作 `sheet-protected` 零写 | `Error: sheet-protected` 零写 | 若操作其他表/只读导出副本：保护 XML 原样保留 |
| `<sheetProtection sheet="true">`（布尔变体） | 同启用 | 同上 | 同上 | 同上 | 同上 |
| `<sheetProtection>` 无 `sheet` 或 `sheet="0"` | 允许 | 正常 | 允许 | 允许 | 原样保留（不删除） |
| `<workbookProtection lockStructure="1">` | 表可编辑（若表无保护） | 正常 | 结构类 op（add/rename/delete/move/hide/unhide/duplicate）`sheet-protected`（scope workbook-structure）零写 | 单元格编辑允许（表无保护） | 原 workbookProtection 保留 |
| 工作表隐藏/保护组合（O-22） | 沿用可见性过滤 + 保护只读 | 同左 | 拒绝/允许按上表；隐藏保护表在 lockStructure 下拒 | 只读/拒 | 原样 |
| 加密/无法解析的 workbook | 沿用现有读取失败 | 不保存 | 失败 | 失败 | - |

| 操作 | 前置 | 错误码/结果 |
|---|---|---|
| 保存受保护 dirty sheet | 任何 dirty 保护表 | `sheet-protected` (scope=sheet)，零写，无 backup |
| 结构 op 目标保护表 | `sheet sheet=1` | `sheet-protected` (scope=sheet)，零写 |
| 结构 op 任意 | `workbookProtection lockStructure=1` | `sheet-protected` (scope=workbook-structure)，零写 |
| 未保护表单元格编辑/保存 | 无保护 | 成功；保留同工作簿其他表 protection XML 字节（unzip 验证） |
| 只读副本/另存为值 xlsx | 保护表 | 允许（写新文件，不修改源；新文件是否带保护由值导出器决定，文档说明） |
| Agent `editDocument` 单元格/条件格式 | 目标表保护 | `Error: sheet-protected`（`code` 同），无 `.bak`，不记 mutation |
| 桥 conditional / sheet-op | 保护 | `{ok:false, code:"sheet-protected", scope, error:"Error: sheet-protected"}`，零写 |

错误码：`sheet-protected`（scope: `sheet` | `workbook-structure`）、`invalid-workbook`（沿用/解析异常）、既有 `formula-read-only` 等不变。`XLSXSheetStructureService.Failure.sheetProtected(scope: String)`。

### 7.5 UI 线框（文字）

```
SpreadsheetViewerView（打开受保护工作表）
┌──────────────────────────────────────────────────────────────┐
│ Sheet1 ▾   🔒 此工作表受保护，只读               [结构…(禁用)] │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ A        B          C                                    │ │
│ │ 1  项目   金额       备注                                 │ │
│ │ 2  A     100        只读，双击不进入编辑                   │ │
│ └──────────────────────────────────────────────────────────┘ │
│ [保存(禁用/点击提示只读)]                                    │
└──────────────────────────────────────────────────────────────┘

SpreadsheetStructureSheet（保护表）：所有操作置灰 + 顶部锁提示「受保护的工作表不能修改结构」
```

### 7.6 性能与安全预算

- 保护解析只对目标 sheet XML（字符串扫描/正则锚定根元素）< 2 ms；`inspect` 读取每表 protection 一次；不改大 sheet 读取性能/内存上限。
- 零写保证：所有拒绝发生在任何备份/临时写/输出创建之前；E2E 断言文件 mtime/bytes 不变、无新增 `.bak`、无输出文件。
- 不解析/不输出密码哈希（只记录 `hasPassword` bool）；不尝试破解/验证；不修改 protection 节点；不在错误信息泄漏密码字段；不新增网络调用；XML 解析不用外部实体；拒绝把未识别的保护节点删除。
- 写回保留：对未保护表写回时其他 zip 部件逐字节保留（既有行为）；`SpreadsheetXLSXWriter.update` 只 patch 目标 sheet 的 cell 节点；结构写回只重建既有结构块；新增 unzip 断言保护节点存在且内容一致。

### 7.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `XLSXSheetProtectionCore.swift`：parseSheetProtection/parseWorkbookProtection/boolean/属性/摘要/JSON payload；`tests/run.sh` + `testV0951Core` | harness：自闭合/成对/单双引号/属性乱序/`sheet=1`/`sheet=true`/`sheet=0`/缺省/无元素；`workbookProtection lockStructure`；`hasPassword`；不误匹配其它标签/文本；异常输入不崩溃；与真实 Excel/WPS 样本 |
| Reader/Structure | `SpreadsheetReader.Sheet.isProtected`；`WorkbookInfo.structureProtection`；`SheetRef.protected`；`inspect` 输出；全仓写入口门禁（Viewer、Writer.update/updateStructure/patchConditional、XLSXSheetStructureService、editDocument、conditional 桥、sheet-op 桥）；写回保留 | 桥 E2E：构造含保护/未保护/锁定结构的最小 `.xlsx` 夹具；读取 protection/只读 banner；所有写入口 `sheet-protected` 且文件 bytes/备份不变；未保护表编辑保存后 unzip 校验保护表/sheetProtection 字节不变；结构锁拒绝；只读副本允许；旧 `spreadsheet-writeback` 等回归 |
| UI/桥/文档 | Viewer 只读条/禁用编辑与结构按钮/提示；StructureSheet 禁用；三语/AX/离屏快照；桥错误码/`GET /spreadsheet/sheets` 增字段 + ep/BRIDGE/check-routes；`docs/OFFICE-SUPPORT.md` 更新保护口径（只读降级、不解除、保留） | E2E `xlsx-sheet-protection`（≥16）：打开夹具→banner/只读/结构按钮禁用/快照；Agent `editDocument` 拒绝并零写；桥 conditional/sheet-op 拒绝；workbook lockStructure 拒绝；未保护表可编辑并保留保护；保护表只读副本/读取正常；旧 `xlsx-structure`/`xlsx-sheet-visibility`/`xlsx-conditional`/`spreadsheet-writeback` 回归；本地化/格式/Sheet 检查 |

**依赖与批次**：Core + 夹具构造（批 1）→ Reader/Writer/Service/工具门禁/桥（批 2，重点回归写回）→ Viewer/StructureSheet UI/三语/E2E（批 3）；与 I-22 无共享文件。

### 7.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 误拦截正常文件（误判保护） | 严格按 `<sheetProtection>` 根级节点 + `sheet` XML boolean（缺省 false）；`sheet="0"`/无 sheet 不降级；真实 Excel/WPS/LibreOffice/Google Sheets 样本回归；解析失败按无保护但保留 XML（保守不阻断读取） |
| 写坏/删除保护节点 | Writer 只 patch cell/结构块，不重写 protection；测试 unzip 对比保护表 protect XML 字节/未触碰 part 字节；结构写回只改目标表；回退只需关闭门禁（保留解析/模型） |
| 仍有写入口漏门禁 | Day-0 列出全部写路径清单：Viewer save/结构、Writer.update/updateStructure/patchConditional、XLSXSheetStructureService 全 op、editDocument 单元格/条件格式、桥 conditional/sheet-op、Agent 其它 office 写工具（preflight 核对）逐一加测试；写前统一 helper `guardSheetWritable`；E2E 每个入口断言零写 |
| 过宽拦截（lockStructure 下所有结构 op、protected 表 duplicate） | 文档明确保守口径，避免绕过；如用户反馈过严可在后续版本细化到 OOXML 字段级权限；不静默放开 |
| 密码/安全误解 | 所有 UI/文档写「只读降级，不验证/不解除保护」；不读取密码哈希内容；不提供解锁按钮 |
| 性能 | 保护解析按需单表字符串 O(len)，<2 ms；不在每格渲染调用解析（结果缓存于 Sheet/Viewer state）；E2E 大表回归 |

---

## 8. ⑧ 运营能力 P-23：运营日历 ICS 导入对照与只读外部事件层（M）

### 8.1 用户场景

用户把运营日历导出 `.ics` 发给同事/导入其它日历后，想把外部日历（如团队排期、平台活动日）的 `.ics` 拿回来对照：本地草稿/已发帖/战役/Runbook 与外部事件哪些重合、哪些标题或日期不一致；希望先看只读对照报告（新增/匹配/冲突/无效/不支持的循环事件），不自动改本地计划；如果愿意，可以把外部事件作为**只读外部层**叠加在运营日历上看（带来源徽标），随时可清除，不会把外部事件变成草稿/已发帖或参与冲突自动改期。

### 8.2 现状依据（2026-12-24 `main` `440e9be1` 复核）

- **EXISTS** 运营日历模型：`PromotionCalendar.swift:27-54` `Entry`（id/date/kind/title/platform/postID/campaignID/stepID/overdue/done）；`:65-112` `entries(posts:campaigns:now:calendar:)` 生成草稿（plannedFor）/已发（publishedAt）/战役（startsAt）/Runbook 步骤；`:130+` monthGrid（42 格）；条目日期为 Date、视图按天分组。
- **EXISTS** ICS 仅导出：`PromotionCalendarICSCore.swift:4-120+` `Options`（drafts/published/campaigns/runbook/runbookDone）、`Counts`、`Preview`、`included/filtered/preview/escapeText`、maxEvents 5000/maxBytes 2MB/maxTitleChars 500；`PromotionCalendarICSService.swift:25-95` entries/preview/build/export(path:options:overwrite:)（`.bak`、临时写、读回校验、receipt）；`PromotionCalendarICSExportSheet.swift:6-130` 导出 Sheet；`PromotionCalendarSection.swift:82-96` 只有「Export ICS」按钮（AX `promotion.calendar.ics.open`）；桥 `GET /promotion/calendar/ics/preview`、`POST /promotion/calendar/ics/export`（`AutomationServer+V0948.swift:22-24,690-691`）**仅导出/预览导出**。
- **EXISTS** 内部冲突报告/改期：`PromotionCalendarConflictService.swift:5-24+` `report/preview/apply` 与 `PromotionCalendarConflictsCore.swift:6-111+`（内部草稿/战役冲突、密度、过期等），与本版外部对照独立，不改动其语义。
- **MISSING** ICS 解析/导入/对照/外部事件层：全仓无 import/parse ICS 实现；无外部事件存储文件/模型/日历徽标/清除；无导入桥端点/Sheet。

### 8.3 设计契约

- **纯逻辑 `PromotionCalendarICSImportCore`（Foundation-only，进 harness）**：
  - 上限：`maxBytes = 2_000_000`、`maxEvents = 5000`、`maxLineUnfoldBytes = 1_000_000`、字段长度 summary ≤500 / description ≤2000 / location ≤500 / uid ≤200；超限 → `ics-too-large`/`too-many-events`（整包失败）；单条事件非法 → 行计入 `invalid` 并暂存警告，不中断整包（除非整文件无 `BEGIN:VCALENDAR`/`END:VCALENDAR` 或完全无 `VEVENT` 且解析错误 → `invalid-ics`）。
  - 解析（RFC 5545 子集）：
    - 行拆分 CRLF/LF/CR；折行 `CRLF + (SP|HTAB)`（以及 LF 变体）展开；禁止无界展开（上限保护）。
    - 组件：只处理 `VCALENDAR`/`VEVENT`；忽略 `VTIMEZONE`/`VALARM`/`VTODO`/`VJOURNAL`/`VFREEBUSY`；嵌套组件忽略（不深层展开）。
    - `VEVENT` 属性：`UID`（缺失时生成稳定 `synthetic-<index>` 并标 warning `missing-uid`）、`DTSTART`、`DTEND`、`DURATION`（若 DTEND 缺省则 DTEND = DTSTART + DURATION；两者都缺时按 RFC：`VALUE=DATE` 视为持续 1 天，`DATE-TIME` 视为与 DTSTART 相同结束）、`SUMMARY`、`DESCRIPTION`、`LOCATION`、`STATUS`（忽略/保留可选）。
    - 日期值：`VALUE=DATE` → 全天（按本地日历日解析 `yyyyMMdd`，`isAllDay=true`，start=本地 startOfDay，end=次日或显式 DTEND 的本地 startOfDay）；`DATE-TIME`：带 `Z` → UTC；带 `TZID` → `TimeZone(identifier:)`（去掉参数引号）；`TZID` 未知 → 行 `invalid` `unsupported-tz` 并跳过（fail-closed，不静默回退避免错时）；无 Z 无 TZID → `floating`，按当前本机时区解释并标 `floating=true`；`TZID` 与 `Z` 同时出现按 RFC 非法 → 行 invalid；日期无法解析 → 行 invalid `event-invalid-date`。
    - `RRULE/RDATE/EXDATE`：不展开；事件标 `recurrenceUnsupported=true` 并计入 `skippedRecurrence`，仅出现在报告警告清单中，不参与匹配、不进入外部层（避免把循环事件伪装成单次事件）；`RECURRENCE-ID` 覆盖实例同样 skip。
    - 反转义：`\\` `\,` `\;` `\n` `\N`；参数解析支持 `;KEY=VALUE` 引号与逗号（至少 `TZID`、`VALUE=DATE`）；忽略 `X-` 属性；重复属性取第一个/规范。
  - 输出 `ParsedEvent { uid, summary, location, notes, start: Date, end: Date, isAllDay: Bool, floating: Bool, timeZoneID: String?, recurrenceUnsupported: Bool, warnings: [String] }`；`ParseResult { events, invalid: [InvalidRow{index, uid?, summary?, code, message}], skippedRecurrence, warnings, sourceSHA256 }`。
  - 对照 `Compare`：
    - 输入 parsed events（排除 recurrenceUnsupported/invalid）+ 本地 `PromotionCalendar.Entry`（由现有 `PromotionCalendar.entries` 提供，按天/时区；匹配只读本地条目 id/date/kind/title/platform；条目日期取 `calendar.startOfDay` 所在本地日）。
    - 归一化标题：折叠大小写/变音/全半角/连续空白；空标题视为无标题。
    - 匹配/冲突（按每个外部事件）：
      - 存在本地条目 `sameDay && normalizedTitleEqual` → `matched`（记录匹配到的本地条目 id；多个取首个按 kind/title 稳定排序，`matchedLocalIDs`）。
      - 否则存在本地条目 `sameDay && normalizedTitleDifferent` → `conflict` kind `same-day-different-title`（同一天不同标题；列出最相近/全部本地条目摘要，最多 3 个）。
      - 否则存在本地条目 `!sameDay && normalizedTitleEqual` → `conflict` kind `same-title-different-day`（同标题不同日期；列出日期差/本地条目）。
      - 否则若外部事件为定时事件（非全天）且与某本地条目时间重叠（同日且区间有交叠）→ `conflict` kind `time-overlap`（即使标题不同；优先于 new）；否则 `new`。
      - 同一天多个本地条目：按上述优先级取最强（matched > time-overlap > same-day-different-title > same-title-different-day?）定义匹配优先级：1) sameDay+sameTitle → matched；2) sameTitle 不同日 → conflict `same-title-different-day`；3) sameDay+time overlap（定时）→ conflict `time-overlap`；4) sameDay different title → conflict `same-day-different-title`；5) new。每个外部事件最多归属一个结果，冲突行附带 `relatedLocalEntries`（最多 3 个 id/title/date/kind）。
    - 汇总 `Report { sourceName, sourceSHA256, generatedAt, parsedCount, matched:[...], conflicts:[...], new:[...], invalid:[...], skippedRecurrence, warnings, counts }`；只读零写；不改变本地条目。
  - 外部层模型 `ExternalCalendarLayer`（Codable）：`schema = "desire-promotion-external-calendar/1"`、`sourceName`、`sourceSHA256`、`importedAt`、`events: [ExternalEvent]`（存 uid/summary/location/notes/start/end/isAllDay/timeZoneID/floating?；不含 recurrenceUnsupported/invalid 事件）、`warnings`；`ExternalEvent` 手写 Codable 可选字段 `decodeIfPresent`；上限 5000。
- **Service `PromotionCalendarICSImportService`（@MainActor）**：
  - `preview(path: String, now: Date = Date()) -> Result<Report, Failure>`：路径校验 `.ics`、非空、存在、非目录、非 symlink（`path-invalid`）、大小上限、读 Data（`read-failed`/`ics-too-large`）、UTF-8（失败可尝试 UTF-16 BOM? 默认只接受 UTF-8/UTF-8 BOM；其他 `invalid-ics` 文档说明）、Core parse → 本地 entries（`PromotionCalendar.entries(posts:campaigns:now:)`，数据源同日历 UI：PromotionStore）→ compare；零写、零网络；返回 Report（含 sourceSHA256/path 仅本地）。
  - `applyExternalLayer(path: String, confirm: Bool, now:) -> Result<LayerReceipt, Failure>`：要求 `confirm=true`；重新 preview/解析（或确认 sourceSHA256 与 preview 一致? 设计：无 planID，重新读取并解析，若与最后一次 preview 的 SHA 不同仍允许但报告用新解析；简单：apply 自己完整解析 → 仅将可展示事件（匹配/冲突/new 全部合法非循环事件）写入外部层；忽略 skippedRecurrence/invalid；写 `StorageRoot/Promotion/calendar-external.json`：若旧文件存在复制 `.bak`（仅保留一份）→ 临时文件写 + 读回校验（schema/事件数/日期可解码）→ 原子替换；失败回滚/清理 temp 原文件不变；记录 receipt；不触碰本地日历文件/条目；写入前确保目录 0700。
  - `externalLayer() -> ExternalCalendarLayer?`：读文件（损坏回退 `.bak`，`.bak` 也坏则保留 corrupt 副本 `calendar-external.json.corrupt-<ts>` 并返回 nil，不崩溃）；`clearExternalLayer(confirm: Bool)`：要求 `confirm=true`；无层 → `empty-layer`；清除 = 把活动文件移动到 `.bak` 备份后不再显示（保留一份备份可恢复，但不参与日历/对照），返回 cleared 计数；若活动文件已不存在则 `empty-layer`。
  - 外部层不影响 `PromotionCalendar.entries` 现有调用/内部冲突报告；日历 UI 单独读取层合并显示（只读）。不改 `/promotion/calendar/conflicts`/reschedule 逻辑。
- **UI**：
  - `PromotionCalendarSection` 顶部动作行（`Export ICS` 旁）新增 `Import ICS…`（AX `promotion.calendar.ics.import`）；打开 `PromotionCalendarICSImportSheet`。
  - `PromotionCalendarICSImportSheet`（`DesireSheetScaffold`，width 660 / height 580）：
    - Choose `.ics…`（NSOpenPanel allowedContentTypes ics / `UTType(filenameExtension:"ics")`）→ 自动 preview 或点 Preview；文件摘要（文件名、事件数、匹配/冲突/新增/无效/循环跳过）；错误/警告行；冲突列表行（外部事件标题 + 日期 + kind + 相关本地条目≤3）；可折叠 New 列表/计数；底部 `Apply as Read-only Layer…`（要求 preview 且 parsed>0；点击二次确认，说明「只读展示，不会修改本地草稿/已发帖」）与 `Clear External Layer`（存在层时，二次确认）；已有层时顶部显示当前层摘要（source/importedAt/count/清晰清除）；输出 receipt 后关闭或保留显示。
    - 日历视图：外部事件与本地条目同天显示，但样式区分（次要色/虚线边/图标 `link` 或 `externaldrive` + source 小字/徽标 `外部`），只读：不提供右键改期、不参与今天队列/提醒/冲突统计；支持显示开关（工具栏/菜单 Toggle，读 `AppPrefs.defaults` key `promotion.calendar.showExternalLayer` 默认 true；注意预热封闭偏好域即可，不用 UserDefaults.standard）；`PromotionCalendar.monthGrid` 不改（UI 层将外部事件按天附加到显示，不改 Core 模型结构；如需 `CalendarDay` 视图模型可新增只读）。
    - 外部层条目不能发送给 Agent/编辑；AX `promotion.icsImport.sheet`、`.choose`、`.preview`、`.apply`、`.confirmApply`、`.clear`、`.confirmClear`、`.row.<index>`、`promotion.calendar.external.badge`、`promotion.calendar.external.toggle`。
  - 导出 Sheet/按钮/标识保持不变。
- **桥（新 `AutomationServer+V0951.swift` 或 +V0948 扩展）**：
  - `POST /promotion/calendar/ics/import/preview` `{path:string}` → `{ok, sourceName, sourceSHA256, counts:{parsed,matched,conflicts,new,invalid,skippedRecurrence}, matched:[…], conflicts:[…], new:[…], invalid:[…], warnings}`（只读、不返回整文件内容）。
  - `POST /promotion/calendar/ics/import/apply` `{path:string, confirm:true}` → `{ok, imported, scope:"external-layer", layer:{sourceName,sourceSHA256,importedAt,eventCount}}`。
  - `GET /promotion/calendar/external` → `{ok, layer: {schema, sourceName, sourceSHA256, importedAt, events:[…]} | null}`（只读）。
  - `POST /promotion/calendar/external/clear` `{confirm:true}` → `{ok, cleared}`（空层 `empty-layer`）。
  - 全部 `ep(...)`/BRIDGE/check-routes；既有 export 端点不变；不改本地条目写端点；不新增工具名。
- **持久化/安全**：外部层独立文件 schema v1（不使用同步域、不进 conversation、不影响本地日历数据）；`.bak`/读回/corrupt 回退；字段 Codable `decodeIfPresent`；外部层事件文本原样保存但不渲染 HTML/Markdown；不访问网络/CalDAV；不自动通知/提醒外部事件；不自动改期本地条目。

### 8.4 状态机、真值表与错误码

```
Sheet: idle → choosing → parsing/previewing → previewed(report) → applying(confirm) → applied(layer)
  preview 失败 → idle + 错误（零写）
  apply 失败 → previewed + 错误（原层不变）
  clear: confirmed → cleared（无层→empty-layer）
日历显示: externalLayer == nil 或 showExternalLayer=false → 仅本地条目
          otherwise → 本地条目 + 外部只读条目（按天合并显示，不进入 Core entries/提醒/冲突）
```

| 外部事件 vs 本地条目 | 判定 | 报告分类 |
|---|---|---|
| 同日 + 归一化标题相同 | 匹配 | `matched`（附 matchedLocalIDs） |
| 同标题 + 不同日 | 日期漂移冲突 | `conflict: same-title-different-day` |
| 同日 + 定时区间重叠（标题不同） | 时间重叠冲突 | `conflict: time-overlap` |
| 同日 + 标题不同（无时间重叠/全天） | 同日不同标题 | `conflict: same-day-different-title` |
| 无上述 | 新外部事件 | `new` |
| RRULE/RDATE/EXDATE/RECURRENCE-ID | 不展开 | `skippedRecurrence`（不进层） |
| 非法日期/未知 TZID/缺 UID（生成 synthetic+warning） | 行级校验 | `invalid`（缺 UID 可用则 warning+可用） |
| 无 VCALENDAR/完全不可解析 | 整包失败 | `invalid-ics` |

| 操作 | 前置 | 结果 |
|---|---|---|
| preview 超大/超事件 | - | `ics-too-large`/`too-many-events` 零写 |
| preview 路径非 `.ics`/不存在/symlink | - | `path-invalid`/`read-failed` 零写 |
| apply 缺 confirm | - | `confirm-required` 零写 |
| apply 无可导入事件（全 invalid/recurrence） | - | `no-events` 零写，原层不变 |
| apply 写失败 | - | `write-failed`，原层不变（temp 清理） |
| clear 无层 | - | `empty-layer` |
| 外部层文件损坏 | - | 回退 `.bak`；再坏保留 corrupt、按无层显示并提示，不崩溃 |

错误码：`path-invalid`、`read-failed`、`ics-too-large`、`too-many-events`、`invalid-ics`、`no-events`、`event-invalid-date`（行级）、`unsupported-tz`（行级）、`recurrence-unsupported`（计数/警告）、`confirm-required`、`write-failed`、`empty-layer`、`clear-confirm-required`（若 clear 缺 confirm）。

### 8.5 UI 线框（文字）

```
运营日历顶部动作行
冲突(2)  [Reminder…] [Export ICS] [Import ICS…]

PromotionCalendarICSImportSheet（660×580）
┌──────────────────────────────────────────────────────────────┐
│ Import Promotion Calendar (.ics)                              │
│ [Choose .ics…]  team-calendar.ics  (SHA-256: abc123…)         │
│ 共 42 事件：匹配 18 · 冲突 5 · 新增 16 · 无效 1 · 循环跳过 2      │
│ ┌──────────────────────────────────────────────────────────┐ │
│ │ ⚠ “春季上新” 2027-03-01  同日不同标题                        │ │
│ │    本地：草稿「春季上新预告」 2027-03-01                      │ │
│ │ ⚠ “平台活动” 2027-03-05  同标题不同日期                      │ │
│ │    本地：已发「平台活动」 2027-03-04                          │ │
│ │ ⚠ “直播” 2027-03-08 14:00–15:00  时间重叠                    │ │
│ └──────────────────────────────────────────────────────────┘ │
│ 当前外部层：team-calendar.ics · 36 事件 · 2026-12-24 12:00      │
│ [Clear External Layer]                                       │
│                               [Close] [Apply as Read-only Layer…]│
└──────────────────────────────────────────────────────────────┘

日历视图（叠加外部只读层）
 3月1日   ▸ [外部] 春季上新 (team-calendar.ics)   ← 次要样式只读
          ▸ [草稿] 春季上新预告                   ← 本地可编辑
```

### 8.6 性能与安全预算

- 上限 2 MB / 5000 事件；解析+对照 O(events × localEntries)（本地条目通常数百；用按天索引 map 降到 O(events + entries)）；目标 < 30 ms（M 系列）；无网络；预览只读内存；外部层 JSON ≤ 约 2 MB（事件字段截断上限）。
- 安全：不展开 RRULE（防 billion laughs/循环爆炸）；字段长度上限；不解析外部实体/HTML；`.ics` 仅本地文件路径、拒 symlink/非 `.ics`；外部事件文本显示为普通 Text（非 Markdown/HTML）；独立文件写入走 `.bak`+temp+读回+原子替换；corrupt 回退保留副本；不触碰本地日历/草稿/已发帖/战役；外部层不参与提醒/今天队列/冲突自动改期/发送 Agent；不新增同步域/UserDefaults.standard（显示开关走 `AppPrefs.defaults`）。

### 8.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `PromotionCalendarICSImportCore.swift`：解析/折叠/反转义/TZID/Z/VALUE=DATE/DURATION/RRULE skip/上限/Compare/报告 JSON；`ExternalCalendarLayer` Codable；`tests/run.sh` + `testV0951Core` | harness：行折叠/反转义/全天/UTC/TZID/floating/异常 TZID/非法日期/重复 UID/缺 UID/RRULE skip/无 VEVENT/超限；匹配优先级矩阵四类 conflict+new+matched；标题折叠；报告 counts；层 roundtrip/旧缺键/损坏 |
| Service/Bridge | `PromotionCalendarICSImportService.swift`（preview/applyExternalLayer/externalLayer/clear + `.bak`/temp/readback/corrupt 回退）；4 个桥端点 + ep/BRIDGE/check-routes；不改导出端点 | 桥 E2E：真实夹具 `.ics`（含折叠、时区、RRULE、异常行）preview counts/冲突详情；apply 写层/读回/事件数；clear/empty；无 confirm 拒绝；超大/非法零写；损坏层回退；本地条目/日历数据文件 bytes 不变 |
| UI | `PromotionCalendarSection` 入口 + `PromotionCalendarICSImportSheet`；日历外部只读徽标/样式 + 显示开关（AppPrefs）；不参与本地交互；三语/AX/快照 | E2E `promotion-calendar-ics-import`（≥16）：打开 Sheet/选择夹具/预览计数/冲突行/应用确认/日历显示外部只读徽标/点击无编辑菜单/显示开关/清除/错误文案；既有 `promotion-calendar-ics` 导出、`promotion-calendar-conflicts`、`promotion-calendar-reminders` 回归通过；本地化/格式/Sheet 检查 |
| 文档/可发现性 | `docs/BRIDGE.md` 4 端点/limit/口径；`docs/OFFICE`? 不相关；三语；`tests/targeted.json` 登记 `promotion-calendar-ics-import` | check-routes 通过；无新增工具名；What's New 留发版 |

**依赖与批次**：Core（批 1）→ Service/桥/层（批 2）→ UI/日历叠加/E2E（批 3）；复用 `PromotionCalendar.entries` 纯函数读取本地条目（不改其签名）；与 W-23 无共享代码。

### 8.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 外部事件被误当成本地条目被改期/删除/发帖 | 外部层独立文件 + 只读视图模型；日历行不提供本地操作菜单（不出现 reschedule/send）；Core `PromotionCalendar.entries` 不读取外部层；E2E 断言外部条目无编辑入口/本地条目不变 |
| `.ics` 格式差异（折叠/TZID/参数引号/CRLF）导致解析错 | RFC 5545 子集 + 行折叠/反转义/参数引号/多种换行；未知 TZID/非法日期 fail 行而非静默错时；floating 标 warning；真实 fixture 覆盖 |
| RRULE 等循环事件静默丢失或误展开 | 不展开，明确计入 `skippedRecurrence` 并在 Sheet 显示计数/说明；文档声明本版不支持循环导入；后续版本再评估 |
| 外部层文件损坏/覆盖 | schema/上限/读回校验；`.bak` 回退 + corrupt 副本保留；清除/应用需 confirm；原子替换；失败原层不变 |
| 冲突报告误导（匹配过松/过紧） | 匹配优先级与标题归一化在 plan 固化并 harness 全矩阵；冲突行显示相关本地条目标题/日期/类型供用户判断；不自动处置 |
| 外部层数据量/文本注入 | 字段长度上限/事件上限/JSON 大小；纯文本渲染不做 HTML/Markdown；不自动打开链接/通知 |

---

## 9. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

### ⑪ DPP：本版无 DPP 功能变更（保留回归）

- 本版不新增/修改 DPP 协议字段、DPP 适配器/Trust/UpdatePrefs/Studio/端点；不新增 DPP 同步域；不改变 DPP planHash/一次性票据/审批语义。
- 共享触点：F-21 修改 `SurfaceLock`/`PeekCenter` 联动与 `BrowserToolProvider+Execution` 前置门禁，可能经过 DPP `pageAction`/Peek 路径（Peek 为通用能力）；实现时保持既有 SurfaceLock 检查顺序与错误文案，并跑 DPP 相关定向回归（Studio 执行/审批/页面观察相关 area：`dpp-*`、`page-snapshot-scope`、`approval-*`）。若发现 DPP 路径受影响必须修复并记录，不扩大范围。

### ⑫ Website：本版无改版

- 不发版不改站点；发版日仅执行站点清单：版本号、下载链接、SHASUMS、What's New 截图/文案、sitemap/llms/FAQ 同步（由 release 既有脚本/清单完成）。不新增页面/重构 SEO；若 v0.9.51 发版，按 `website/README.md` 与 `VERSION-PLANNING.md` §4.2 对齐。

### ⑬ desire-tools：本版无 Rust 改动

- 不新增 Rust 提取器/工具/下载器/代理能力，不改 `crates/` 与 sidecar；`scripts/check-rust.sh` 仍按发版流程既有规则执行（无改动不新增专项）；不在本版规划 sidecar-e2e 新面；涉及现有 sidecar 的回归保持通过。

---

## 10. 跨条目契约、批次与依赖

### 10.1 跨条目共享契约

- **工具/桥边界**：不新增 Agent 工具名（工具名夹具 `tests/check-capture-actions.py`/相关静态清单不变）；只新增桥端点（B-24 4 个、A-22 `/conversations/search/hits`、F-21 5 个、W-23 1 个、V-23 4 个、I-22 3 个、O-24 沿用既有端点增字段/错误码、P-23 4 个）；全部进 `ep(...)`、`docs/BRIDGE.md`、`tests/check-routes.py` 与 `tests/check-targeted.py`（登记新 area）。
- **持久化兼容**：所有新增持久化字段 Optional + 手写 `decodeIfPresent`：F-21 `Conversation.taskPageLedger`（CodingKeys 增键、encodeIfPresent）；I-22 `Item.override`（schema v2 兼容 v1）；B-24/V-23/P-23 新 pack/外部层 schema 版本化，旧文件不存在/未知字段安全；W-23/O-24/A-22 无新持久化文件（A-22 无索引）。JSON 写前 `.bak`/临时写/读回/原子替换（B-24 pack、V-23 pack/LUT/库、I-22 manifest、P-23 外部层）；绝不覆盖源文件。
- **错误前缀与错误码**：模型可见 Agent 工具失败统一 `Error: ` 前缀（O-24 `Error: sheet-protected`、F-21 `Error: page-taken-over`）；桥错误统一 `{ok:false, code, error:"Error: <code>", message?}`；各条错误码在本稿登记并与测试断言一致；新增错误码进入 `docs/BRIDGE.md`。
- **UI/本地化/规范**：新 Sheet 全部 `DesireSheetScaffold`（`check-sheet-scaffold.py` 基线不退化）；三语 Localizable（英文键 + zh-Hans + zh-Hant，避免省略号/大小写撞键，格式占位顺序与英文一致）；新 UI 用 `.tint`/`appAccent` 不用 `Color.accentColor`；偏好只经 `AppPrefs.defaults`；AX 标识按各条命名并在 E2E 使用；不修改聊天正文布局/侧栏滑动/原生 toolbar 排版既有模式（F-21 chip、W-23 toolbar 项沿用 `HStack(icon+Text)+padding(.horizontal,8).fixedSize()` 固定写法）。
- **可发现性**：新入口在对应特征内（WebAppsPanel 菜单、Agent toolbar/header 菜单、Tasks toolbar、ColorLookSheet global actions、Watermark sheet、SpreadsheetViewer banner/structure sheet、PromotionCalendarSection 动作行）；桥/Sheet 文档同步；`WhatsNewCatalog` 只在发版前按 ≥3 条三语补充，不提前写 release。

### 10.2 批次与顺序

| 批次 | 内容 | 独立提交/验证 |
|---|---|---|
| 批 1（纯逻辑/夹具，不碰运行路径） | B-24 `WebAppPackCore`；A-22 `AgentConversationSearchCore`；F-21 `TaskPageLedgerCore`；W-23 `ScheduleDSTCore`；V-23 `VideoLookLibraryPackCore`；I-22 manifest v2 override Core；O-24 `XLSXSheetProtectionCore`；P-23 `PromotionCalendarICSImportCore` + 夹具（.xlsx/.ics/.desirewebapps/Look pack 生成 helper） | 每项独立提交；`tests/run.sh` SOURCES 增量 + `tests/main.swift` `testV0951Core` 分节；只跑相应纯逻辑断言；不称完成（无 UI/接线） |
| 批 2（接线/Store/Service/桥，按风险先 F-21/O-24/A-22） | F-21 Service/Conversation 字段/工具闸/Peek/桥；O-24 Reader/Writer/Service/工具/桥门禁；A-22 Service/桥；B-24 Service/桥；W-23 Service/桥；V-23 Service/Store/桥；I-22 Store/桥；P-23 Service/层/桥 | 每项独立提交 + 对应定向 E2E 接线断言；F-21 后跑 `page-snapshot-scope`/`agent-tool-toggle`/Peek/DPP 回归；O-24 后跑 `xlsx-structure`/`xlsx-sheet-visibility`/`spreadsheet-writeback`/`xlsx-conditional`；A-22 后跑 `archive-search`/`agent-chat-outline`；其余按项回归；不并发构建 |
| 批 3（UI/E2E/文档/收口） | B-24 WebAppsPanel/ImportSheet；A-22 Sidebar 结果 UI/键盘；F-21 toolbar chip/header 入口/TaskPagesSheet；W-23 任务卡徽标/WorkflowSheet 提示/DSTReportSheet；V-23 ColorLookSheet/LookPackSheet；I-22 OverridesSheet；O-24 Viewer banner/结构 Sheet 禁用；P-23 ImportSheet/日历外部层；各 docs/三语/AX/离屏快照；全量 harness（全 SOURCES） | 各项目标 E2E 数字记入 §14；全量 harness 期望 ≥10637+新增全过；Debug 构建 0 error（尽量 0 warning）；静态检查 routes/conventions/sheet-scaffold/localization/format/targeted/whatsnew-not-required 通过 |
| 发版（用户明确说「发」后） | 合 main/release 分支闸门等按 `VERSION-PLANNING`/AGENTS；本规划不调度 | 不在此阶段执行 |

- 批 1/2 不要并发构建；长 harness/Release 构建后台等待通知，构建期间不改仓库/不并发测试（遵守机器 memory）。每项一个提交；本规划提交只含计划+索引文档。
- 可裁剪时优先保留 F-21/O-24 的完整用户闭环；其余按 §0.2 顺序与主题地图/实施记录显式记录短缺。

---

## 11. 统一验证矩阵、五维证据与 Day-0 Go/No-Go

### 11.1 五维证据（每项必须随交）

| 维度 | 要求 |
|---|---|
| 1 声明/配置 | 新契约/端点/参数/限制/错误码写进代码注释 + `docs/BRIDGE.md`/OFFICE 等；不宣称未实现能力（如 O-24 不宣称加密安全；P-23 不宣称循环展开） |
| 2 执行接线 | Store/UI/桥/Service 真正调用新 Core/Service；静态检查 routes、`tests/run.sh` SOURCES、`tests/targeted.json` 登记；无死代码；不改既有工具名夹具 |
| 3 可见结果 | 模型工具结果/桥 JSON/UI 结果与文案符合设计；三语/AX/离屏快照按项验证（B-24 Sheet、A-22 命中跳转、F-21 TaskPages Sheet/chip、W-23 报告 Sheet/徽标、V-23 LookPack Sheet、I-22 Overrides Sheet、O-24 只读 banner、P-23 ICS 对照 Sheet/外部徽标） |
| 4 持久/重开 | 会落盘项（B-24 pack、F-21 Conversation.taskPageLedger、V-23 pack/库/LUT、I-22 manifest v2、P-23 外部层）重启/重开/独立读取验证；旧文件缺键/旧 schema 解码 nil/兼容（F-21 旧会话、I-22 v1 manifest、V-23 旧库/损坏回退、P-23 旧无层、O-24 旧工作簿无保护） |
| 5 异常恢复 | 失败/超限/损坏/stale/取消/回滚/零写逐项断言（B-24 checksum/stale/confirm/undo；A-22 归档缺失/删会话/取消旧任务；F-21 过期 plan/关闭失败/重启 orphan/接管拒写；W-23 非法时区/参数边界；V-23 LUT 坏/hash/stale/undo-stale/回滚；I-22 job-active/invalid-override/save失败；O-24 各写入口零写/无 .bak/解析异常；P-23 超大/非法/损坏层回退/写失败原层不变） |

### 11.2 每项验收矩阵摘要

| 条目 | Harness Core | 定向 E2E（新增 area） | 主要回归 |
|---|---|---|---|
| B-24 | 字段白名单/URL/checksum/Plan 分类/apply 计划/undo 快照/上限 | `webapp-pack`（≥12） | `webapp-organize`、`webapp-manifest`、`webapp-launcher`、`webapp-window` |
| A-22 | 折叠匹配/标题+正文+归档/snippet/排序/上限/降级 | `agent-sidebar-search`（≥14） | `archive-search`、`workspace-search`、`agent-chat-outline`、`agent-tool-toggle` |
| F-21 | 账本事件/真值表/finishPlan/fail-safe/plan 过期/URL 脱敏/Codable | `agent-task-pages`（≥18） | `page-snapshot-scope`、`agent-tool-toggle`、`approval-change-preview`、`dpp-*`（共享锁）、Peek 相关 |
| W-23 | DST 分类/转移/时区边界/与 TaskCalendar 一致/上限 | `schedule-dst-report`（≥12） | `workflow-schedule-recurrence`、`schedule-timezone-batch`、`task-config-history` |
| V-23 | pack schema/hash/路径安全/Preview/容量/applyPlan | `video-look-library-pack`（≥16） | `video-colorlook-library`、`video-color-look`、`video-color-look-batch`、`video-lut-health`、`video-project-pack` |
| I-22 | manifest v2/v1 兼容/override 校验/effective/状态过滤 | `image-watermark-overrides`（≥14） | `image-watermark-preset-pack`、`image-export-watermark`、水印/批处理相关 |
| O-24 | 保护解析变体/布尔/摘要/JSON payload | `xlsx-sheet-protection`（≥16） | `xlsx-structure`、`xlsx-sheet-visibility`、`xlsx-conditional`、`xlsx-formula-status`、`spreadsheet-writeback`、`spreadsheet-format` |
| P-23 | ICS 解析/匹配矩阵/层 Codable/上限 | `promotion-calendar-ics-import`（≥16） | `promotion-calendar-ics`（既有导出 area）、`promotion-calendar-conflicts`、`promotion-calendar-reminders` |

> 注：以上回归 area 名称来自 `tests/targeted.json`；实施时如 area 名变化以当时的 `--list` 为准并在 §14 记录。新 E2E 文件统一放 `tests/`（可集中 `tests/v0951-e2e.py` 或分文件；`tests/targeted.json` 每项登记一个 area，按既有 `run-targeted.sh` 约定）。

### 11.3 静态/全量门与 Day-0 Go/No-Go

- 每项开始前做 **Day-0 快照**（不改代码，先核实本稿 `file:line` 与符号/真实行为；行号漂移以符号/功能为准并更新规划证据）：
  - **F-21（最高优先）**：确认 `SurfaceLock`/`PeekCenter`、`PageObservationCache`/`PageSnapshotLedger.invalidate`、`BrowserToolProvider+Execution` 目标 tab 解析（index/tabID/selectedTab）、Agent 开新标签/使用已有标签的全部工具路径及名称（`BrowserToolProvider+Definitions.swift`/`+Execution`/`+DOMTools`）、标签栏用户激活/切换/编辑入口、`Conversation` CodingKeys 与 `AgentSessionStore` 保存路径、`TabManager` 按 id 关闭 helper。写一个最小 fake/Peek 基线 E2E 确认旧 `stale-ref` 与 SurfaceLock 文案。**No-Go**：若无法在统一执行入口解析目标 tab 或工具写路径遗漏 >0 且无统一补法 → 缩为「账本+显式接管/交还+收尾（仅 UI 已知 tabID）+桥」，不宣称覆盖全部工具拦截，并记录。
  - **O-24**：确认 `SpreadsheetReader.readXLSX`、`SpreadsheetXLSXWriter.update/updateStructure/patchConditional`、`XLSXSheetStructureService.perform/inspect`、`editDocument` 两大分支、桥 conditional/sheet-op、`SpreadsheetStructureOps` 与所有写入口；手工构造包含 `sheetProtection`（`sheet=1`）、`sheet=0`、`workbookProtection lockStructure=1` 的最小 `.xlsx`，验证当前拒绝不存在且 unzip 可读。**No-Go**：若存在绕过 `SpreadsheetXLSXWriter` 的直接 zip 写入路径无法统一门禁 → 先收口写入口，否则不宣称「所有写入口 fail-closed」。
  - **A-22**：确认 `AgentPanel` 跳转处理器、`ConversationStore.archivedMessages` 缓存/线程约束、`AgentMessage.content` 与 `role` 字段、侧栏 `selectConversation` 加载时机；构造含归档会话夹具验证现有 `.agentJumpToMessage` 可滚动。**No-Go**：若归档消息缺稳定 `messageID` 或跳转对归档不可达 → 归档命中只跳会话+打开查找框（不宣称消息级定位）并记录。
  - **B-24**：确认 `WebAppStore` 保存路径/`WebApp.make`/`WebAppEditCore` 规范化/启动器与图标字段、`WebAppsPanel` header 菜单结构；构造 pack 夹具。**No-Go**：若 `WebAppStore` 保存路径不能在单次 `save()` 内替换全集（需多次触发副作用）→ 加内部批量替换方法并回归既有测试。
  - **W-23/V-23/I-22/P-23**：分别确认 `TaskCalendar`/`AgentTasksView` toolbar、`VideoLookLibraryStore`/`validateAndManageLUT`/`ColorLookSheet` actions、`ImageBatchWatermarkManifestCore`/Store 的 manifest 路径与 job 状态/`/manifest` 实现、`PromotionCalendar.entries`/`PromotionCalendarSection` 与桥。I-22 确认 `retryFailed` 实际实现与 `/manifest` 返回；P-23 确认本地日历数据来源（Store/entries）；V-23 确认 `.cube` 校验 helper 可否纯提取。**No-Go**：若某依赖不可复用/会破坏既有行为，缩范围或延后该项并记录，不硬改。
- 实现完成每项后按 `VERSION-PLANNING` 第 4 节把定向数字记入本稿 §14；全量 harness 只在最终收口跑一次全 SOURCES（构建耗时长，后台等通知）；Debug 构建验收（`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`、`CODE_SIGNING_ALLOWED=NO` 作为 xcodebuild build-setting 参数，遵守机器 memory 不并发）；不重跑已绿检查（除非改动触达）。
- 发版只由用户明确说「发」触发；届时按 AGENTS + VERSION-PLANNING：合 main、`scripts/release-gates.sh 0.9.51`（Release 增量+冒烟）、`release.sh 0.9.51`。本版改动触及 Agent 工具闸/Peek（F-21）、Office 写回（O-24），发版按 §4.2 评估是否跑一次 190 全量与 agent-eval（由发版执行时核定并在发版记录写明）；单人评估/eval/性能按当次改动面选择，不额外要求前台授权。

---

## 12. 风险登记、候补池与完成定义（DoD）

### 12.1 全局风险登记

| 风险 | 影响项 | 缓解/回退 |
|---|---|---|
| 任务页收尾误关用户标签 | F-21 | fail-safe 判定（用户页/userTouched/takeover/交还待重观察/orphan 永不 close）；收尾必须先 dry-run/确认；按 Tab.id 关闭；过期 plan 拒绝；重启不关闭；E2E 每类页永不关 |
| 工具闸/Peek 改动导致旧流程回归 | F-21 | 无账本不拦；SurfaceLock 旧检查与文案最先；`stale-ref` 沿用 F-22；回归 `page-snapshot-scope`/`agent-tool-toggle`/DPP/Peek；出问题可关闭 ledger gate（保留账本/UI） |
| O-24 漏掉写入口或误伤正常文件 | O-24 | Day-0 写入口清单 + 统一 helper + E2E 每入口零写断言；保护判定严格按根级 `sheet` boolean 缺省 false；真实样本回归；写回 unzip 字节比对；可回退为仅 Viewer 只读（保留解析） |
| 外部/导入包损坏、路径穿越、覆盖数据 | B-24/V-23/P-23/F-21 | schema/版本/上限/哈希/路径安全（拒 symlink/`..`/绝对路径）；预览零写；confirm + stale 校验；临时写+读回+`.bak`；失败回滚清理；undo；pack/层不含站点数据/凭据 |
| 搜索卡主线程或命中错位 | A-22 | 快照 + 后台计算 + 250ms 防抖 + 取消 + 上限；复用既有 jump 通知布局等待；归档缺失降级；出错回退标题过滤 |
| DST 报告与实际不符 | W-23 | 分类对照实际 `Calendar` 解析结果；测试固定时区+半小时 DST；只读不改任务；不一致只影响报告标注，不影响调度 |
| 逐图覆盖竞态/误输出 | I-22 | 运行中拒绝编辑；override 先校验；非法项 failed 不输出；done 只读；retry 仅 failed；`.bak` 读回；源图不覆盖 |
| 本地化/格式/键冲突/Sheet 规范 | 全部新 UI | 批量前 `rg` 检查新键（省略号/大小写撞键）；en/zh-Hans/zh-Hant；`check-localized-formats`；`DesireSheetScaffold` 基线不退化；只用 `.tint`/`AppPrefs.defaults` |
| 构建机时/并发/长时测试 | 流程 | 批 1 纯逻辑分段；批 2/3 定向；不并发 xcodebuild/harness；长构建后台等通知；不在构建期间改仓库；优先放新桥文件避免主文件整文件重编（机器 memory：改 `AutomationServer.swift`/Agent 主文件触发 10 分钟重编） |
| 先行专项未发版内容混入/回归 | 基线 | §0.5 记录 18 个未发布提交；本版各项不改 APIDebug/视频播放器/URLBar/侧栏滑动/聊天正文；发版 scope 包含先行专项，发版前统一验证不再重跑已绿项 |

### 12.2 候补池（未进入本版，后续逐步完善）

- Web Apps 图标/启动器资产迁移、按选择导出、迁移报告（B-24 后续）；书签/历史/密码导入导出统一格式（历史候选）。
- A-22 后续：搜索过滤（角色/日期/工具/归档范围）、相关度排序、搜索历史、全窗口/命令面板复用；历史页统一走 Core；语义搜索（评估）
- F-21 后续：多窗口任务工作区模板、跨重启会话恢复后的页面重认领、收尾策略预设、任务页自动收尾审批流（需明确授权）
- W-23 后续：用户可选 fold 策略/自动规避、跨时区工作日历、节假日、`everyMinutes` 对齐说明
- V-23 后续：全局 Look 缩略图、按片段类型筛选应用、Look 标签与搜索、与工程包统一预览
- I-22 后续：逐图水印位置可视化拖拽、任务链模板、预设继承、Agent 工具可选覆盖参数
- O-24 后续：单元格级锁定/解锁编辑、workbook 保护细分（lockWindows/lockRevision）、密码输入解锁（需明确加密/安全边界，不承诺破解）
- P-23 后续：RRULE/RDATE/EXDATE 展开、多外部日历源、双向写回（需显式授权与冲突确认）、CalDAV（不默认网络）
- 既有候补：书签导入导出统一格式/报告历史；DPP 更新渠道/批量更新（需评估同步域）；审批策略模板/MCP 写操作预览；任务条件触发/错峰模板；I 任务链模板；P/运营平台 L2–L4（需真实授权与测试账号）
- 所有候补只保留在规划/backlog，不是本版承诺；进入后续版本前重新 grep/读码取证。

### 12.3 规划/实施 DoD

- 规划阶段（本提交）：只改 `docs/ROADMAP-0.9.51-PLAN.md`、`docs/ROADMAP.md`、`docs/README.md`、`docs/ROADMAP-BACKLOG.md`；无代码/测试/本地化/构建改动；`git status` 只含这几份文档；不推送/不合 main/不发版。
- 实施阶段每项 DoD：Core harness 全过并登记 `tests/run.sh` SOURCES；定向 E2E 新增并登记 `tests/targeted.json`；静态门（`check-routes`、`check-conventions`、`check-sheet-scaffold`、localization/format、`check-targeted`、`check-capture-actions` 工具名不变）通过；五维证据与偏差写入本稿 §14；独立提交（一功能一提交，别混）；Debug 构建成功；不新增未声明依赖/同步域/工具名；失败/回退路径有测试证明零写。
- 版本收口 DoD：八项全部验证或按裁剪规则显式记录短缺；全量 harness 数字、定向 E2E 数字、Debug 构建、回归记录进 §14；先行专项回归通过；然后等待用户「发」走发布流程。

---

## 13. 规划检查记录（2026-12-24）

- 基线：工作区 `main` = `440e9be1`，clean；v0.9.50 已发版（tag `v0.9.50` → `80a81418` / 构建 691 / 闸门回执 `1248facb`）；`origin/main` = `6c8c1080`（发版回填）；`main` 领先 `origin/main` 18 个未发布提交（§0.5 先行专项）。未改任何产品代码/测试/CI/本地化；只读 grep/读码核对并给 `file:line`。
- 候选 ID 核对（避免与历史重复）：`B-24`、`A-22`、`W-23`、`V-23`、`I-22`、`O-24`、`P-23` 全仓 `docs/*.md` 未使用；`F-21` 为 `docs/ROADMAP-BACKLOG.md` §2.14 保留候补，本版首次纳入。八主题各 1 项；⑪⑫⑬ 无功能变更。
- 既有机制复核（避免重复立项）：
  - Web Apps：`WebApp.swift:8-50`、`WebAppStore.swift:12-260,313`、`WebAppsPanel.swift:40-105`、`AutomationServer.swift:1016-1032`、`AutomationServer+WebAppsOrganize.swift:10-79` → 无 pack/export/import/preview/undo；B-24 只加配置迁移。
  - Agent 搜索：`AgentWindowSidebar.swift:25-28,256-305,360-366`、`ConversationStore.swift:94-180`、`AgentPanel.swift:1754-1795,2389-2391`、`AgentHistoryListView.swift:202-220,590-608`、`AutomationServer.swift:406,5295-5302` → 侧栏仅标题；搜索内核/跳转已有，A-22 只补详细命中与侧栏接线。
  - 任务页归属：`PeekCenter.swift:21-62,64-208,210-215`、`BrowserToolProvider+Execution.swift:258-281`、`PageObservationCache.swift:71-85`、`PageSnapshotLedger.swift:8-35`、`AgentScheduler.swift:184-198`、`TabManager.swift:8-9,424,884,963-980`、`Conversation.swift:80,147-200` → 无任务账本/交还/收尾；F-21 复用 SurfaceLock/Peek/快照代际，不建第二套锁。
  - DST：`TaskCalendar.swift:5-104`、`ScheduleTimeZoneCore.swift:4-70+`、`AgentScheduler.swift:1861-1871,2029`、`AgentTasksView.swift:293,1340-1350`、`WorkflowScheduleSheet.swift:1-30+` → 无 DST 检测/报告；W-23 只读报告。
  - Video 全局 Look：`VideoLookLibraryCore.swift:4-146`、`VideoLookLibraryStore.swift:7-230`、`ColorLookSheet.swift:23-45,187-205`、`VideoColorLookPackCore.swift:5-55`、`VideoColorLookPackService.swift:46-240`、`AutomationServer+V0950.swift:14-61,491-530` → 全局库无 import/export；V-23 新增全局 pack，工程 pack 不动。
  - 批量水印：`ImageBatchWatermarkManifestCore.swift:4-146`、`ImageBatchWatermarkStore.swift:175-360`、`ImageBatchWatermarkSheet.swift:6-154,224`、`BrowserToolProvider+Jobs.swift:752-775`、`AutomationServer+V0948.swift:26-30,692-694` → 无 per-item override；I-22 只加 Optional 字段与编辑/重跑接线。
  - XLSX 保护：`SpreadsheetReader.swift:12-36,92-162`、`SpreadsheetStructureCore.swift:48-58,89-134`、`SpreadsheetViewerView.swift:329-455,1446-1453`、`SpreadsheetXLSXWriter.swift:169-239,499-640`、`BrowserToolProvider+DOMTools.swift:5250-5362`、`AutomationServer+Office.swift:97-133`、`AutomationServer+V0948.swift:18-21,237-255,688-689`、`XLSXSheetStructureService.swift:52-211`、全仓 `sheetProtection` 0 命中 → 无保护处理；O-24 全链路 fail-closed + 保留 XML。
  - 运营 ICS：`PromotionCalendar.swift:27-112`、`PromotionCalendarICSCore.swift`、`PromotionCalendarICSService.swift:25-95`、`PromotionCalendarICSExportSheet.swift:6-130`、`PromotionCalendarSection.swift:82-96`、`PromotionCalendarConflictService.swift:5-24`、`AutomationServer+V0948.swift:22-24,690-691` → 仅导出无导入/外部层；P-23 只加导入对照与只读外部层。
- 与上一版/历史未冲突：v0.9.50 已发版并在 main；未复用其已交付功能作为本版成果；未改历史规划稿；未写入 `[Unreleased]` CHANGELOG（规划阶段按规则不写）；未改 `tests/targeted.json`/`Localizable.xcstrings`（实施时再写）；未改 `main` 上 18 个先行专项提交。
- 下一步：等待用户确认或说「开始」后按批 1→2→3 实施（可新建 `feat/v0.9.51` 或按用户指定分支）；本规划 commit 不推送。

---

## 14. 实施记录（2026-12-24，实现完成，未发版）

- **分支**：`feat/v0.9.51`（从 `main` `be86a6da` 规划提交切出；未推送/未合 main/未发版）。实现提交：`0b922db2`（八项纯逻辑 Core + `testV0951Core`）→ `3cacd80a`（F-21）→ `a7d23bc8`（O-24）→ `9b99024e`（A-22）→ `35a360e8`（W-23）→ `92c6fdc3`（B-24）→ `051faf53`（V-23）→ `4675049e`（I-22）→ `3298d909`（P-23）→ 收口提交（桥/测试/本地化/文档）。
- **八项落地**：① B-24 `WebAppPackCore/Service` + `.desirewebapps` 导出/预览/冲突 skip·replace/应用/一步 undo + `WebAppPackImportSheet`/WebAppsPanel 菜单；② A-22 `AgentConversationSearchCore/Service`（标题+活消息+归档、snippet UTF-16 命中范围、每会话 3 条/计数 99/总数 999）+ 侧栏 250ms 防抖结果列表/点击 `.agentJumpToMessage` 跳转 + `GET /conversations/search/hits`；③ F-21 `TaskPageLedgerCore/Service` + `Conversation.taskPageLedger` Optional 字段 + 工具执行前后 hook（新标签记账/关闭/导航/观察）+ SurfaceLock `user takeover` 工具闸 `Error: page-taken-over` + Peek present/resolve 联动 + 桥 5 端点 + `AgentTaskPagesChip`/`AgentTaskPagesSheet`（接管/交还/保留/收尾 dry-run→确认）；④ W-23 `ScheduleDSTCore/Service` + `GET /agent/tasks/dst-report` + `ScheduleDSTReportSheet` + 任务页 toolbar/header 入口；⑤ V-23 `VideoLookLibraryPackCore/Service` + 目录包导出/预览/冲突 skip·rename·replace/回滚/undo + `VideoLookLibraryPackSheet` + `ColorLookSheet` Global 范围按钮；⑥ I-22 `Item.override`/schema `image-batch-watermark/2` 兼容 v1 + Store 覆盖/基础参数 API + 运行/补跑按项有效参数 + `ImageBatchWatermarkOverridesSheet` + 桥 3 端点 + `/manifest` 新增 `effectiveSource/effectiveParams`；⑦ O-24 `XLSXSheetProtectionCore` + Reader/Structure/Writer/Viewer/`editDocument`/sheet-op/conditional 门禁 + `GET /spreadsheet/sheets` 新增 `protected/structureProtected` + Viewer 只读锁条/禁用按钮；⑧ P-23 `PromotionCalendarICSImportCore/Service` + ICS 预览对照/只读外部层文件/清除 + `PromotionCalendarICSImportSheet` + 日历只读外部事件行/显示开关 + 桥 4 端点。
- **偏差/边界（已实现口径）**：
  - F-21：`finish` 执行时跳过窗口最后一张标签（`last-tab-in-window`，避免仓促关窗），其余只关 agent-owned 且未被用户接触/接管/保留/待重观察的页；接管期间 SurfaceLock 既有检查提前返回 `Error: page-taken-over`（Peek 文案保持原样）；交还后 `PageObservationCache`/`PageSnapshotLedger` 失效（旧 ref 走既有 `stale-ref`），下一次成功 `getPageSnapshot`/`readTab`/导航清 `needsReobserve`；账本只在真实桥/工具/Peek 路径懒创建，旧会话缺键 nil；未做任务结束自动收尾（仅 UI/桥显式确认）。
  - A-22：侧栏搜索框支持 Return 打开首条命中、Esc 清空；未做 ↑/↓ 结果高亮导航（计划线框里的键盘上下移动未实现）；标题命中仅切换会话，消息命中复用既有 `.agentJumpToMessage` 跳转并打开查找框；归档命中来自现有 10s 缓存；搜索在后台 detached 任务执行但文档快照（含归档读盘）仍在主线程构建。
  - W-23：`ScheduleDSTCore` 复用 `TaskCalendar.upcoming` 的实际结果；发现并如实报告现有 `TaskCalendar` 在 gap 日之后会把 03:30 顺延带入后续日期（分类为 `gap-shifted`、delta=60，不改调度器行为）；`once` 未来事件分类 `none`；`everyMinutes` 为 `interval-unaffected` 且 risk none；禁用任务仍出现在报告。
  - B-24：导出总会写入 `manualOrder`（按 `orderedApps()` 顺序），因此导入包通常触发重排（`orderWillChange` 可能为 true）；`replace` 保留既有 id/登录数据/启动器/图标路径；undo 仅恢复配置数组，不删除 WebKit 数据仓/启动器文件；E2E 覆盖字段白名单/新应用/应用/撤销，冲突分类由 harness 覆盖。
  - V-23：E2E 覆盖无 LUT 的全局 Look 导出/冲突/rename/undo（含 LUT 资产 pack/哈希/校验由 harness `testV0951Core` 覆盖）；`undo` 在 apply 后库又被修改时返回 `undo-stale`；`replace` 需 `confirmReplace=true`；工程 Look 包端点未改。
  - I-22：只有非运行态且非 done 项可覆盖（`job-active`/`item-done`）；`updateBaseOperation` 无论是否影响 0 项都会保存新基础参数；非法 override 项在运行/补跑时失败 `invalid-override` 且不输出；补跑生成新 job 时继承每项 override。
  - O-24：`sheetProtection` 启用按 `sheet="1|true"`（缺省/0 不降级但保留 XML）；`workbookProtection lockStructure=1` 保守拦截 sheet-op 的全部结构操作（add/duplicate/rename/delete/move/hide/unhide）；保护表 duplicate/move 保守拒绝；不解析/不校验/不解除密码；Agent `editDocument` 与 bridge conditional 在写前读保护并返回 `sheet-protected` 零写；Viewer 保护表只读条 `spreadsheet.protectedBanner`，结构/条件格式按钮禁用。
  - P-23：RRULE/RDATE/EXDATE/RECURRENCE-ID 不展开并计入 `skippedRecurrence`（不进入外部层）；TZID 未知或日期非法记 `invalid` 行；外部层独立文件 `<dataDir>/storage/Promotion/calendar-external.json`，清除把活动文件移到 `.bak` 且 `externalLayer()` 在活动文件不存在时不再回退 `.bak`（避免清除后仍显示）；外部层只读叠加在 `dayDetail`（`External` 徽标/来源名/显示开关 `promotion.calendar.showExternalLayer`），不改 `PromotionCalendar.entries`/提醒/内部冲突/改期。
- **验证数字**：harness **10757/0**（新增 `testV0951Core` 八节，`tests/run.sh` 7 个新 Core + manifest 修改；全量 `tests/run.sh` 退出 0）；定向 E2E `tests/v0951-e2e.py` **87/87**（8 区：`webapp-pack` 12/12、`agent-sidebar-search` 6/6、`agent-task-pages` 15/15、`schedule-dst-report` 9/9、`video-look-library-pack` 16/16、`image-watermark-overrides` 10/10、`xlsx-sheet-protection` 8/8、`promotion-calendar-ics-import` 11/11；`bash tests/run-targeted.sh --no-activate` 封闭实例全自动）；Debug arm64 增量构建成功（0 error，构建日志 0 warning）；静态检查：本地化 **11348** 键三语齐全（新增 77 键）、格式 **1422/0**、Sheet 巡检 **193/193**、约定巡检 **2126 文件零违规**、工具名 fixture 351 一致、定向表 **424** 面、`check-routes.py` 1229 documented/1291 dispatch（既有 62 条非阻塞未文档 dispatch 未变）；未做双架构 Release、未发版、未改 CHANGELOG/What's New/Website。

---

## 15. 发版记录（2026-12-24）

- 用户说「发」后，用户反馈 **Web App 窗口进入全屏时浏览器也误收起导航栏/工具栏**（`ContentView.isSiteFullscreenWindow` 用 `window !== hosting` 把所有非宿主窗口全屏当站点整屏）→ 修复 `e88e9e08`（只认 `WebCoreFullScreenWindow`，Web App/Agent/设置等窗口全屏不影响浏览器），Debug 构建通过，`docs/ARCHITECTURE-DECISIONS.md` 与 CHANGELOG Fixed 同步；随后继续发版。
- `feat/v0.9.51` 快进合入 `main`；`scripts/release-gates.sh 0.9.51` 回执提交 **`ba202eb5`**（`releaseBuild=passed` 增量 Release 构建通过、警告 6 条非阻塞；`smoke=passed` 48/48；`190/agentEval/perf/harness` 按闸门口径 skipped，harness 由 release.sh 复跑）。
- `scripts/release.sh 0.9.51` 创建并推送 `release/v0.9.51`，冻结提交 **`2222a668f701aa0d94f777197f126a872d480a5b`**（版本 0.9.51 / 构建 692）；脚本内 harness **10757/0**、本地化 **11356** 键、What's New **57** 条最新 0.9.51、Rust fmt/clippy/test 全过。
- 稳定自签 `Desire Local Signing`（`~/.config/desire-signing/env.sh`，未启用已吊销 Apple 证书）双架构 Release 成功（各 6 条非阻塞警告）：arm64 **85,870,746 B** `a7dfc29bd8f0144dcefea33b16aad2ecd02c46f4d218062f622953495308c9c8`；x86_64 **90,334,656 B** `7b92e1894753d5afed7bafe5d22c67dda406aa63bbc0d509f4af1486c994e432`；`SHASUMS256.txt` 195 B `d37dead973b80ec50dae1bb06bd5853c3ff05158ca7e9d50633ca60f391263da`；`rollout.json` 35 B `d2b3da2b2898f1bb65ffe787d5e961941cd60fe665c08fc78a073529be2dc0da`。无 Rosetta 跳过 x86_64 sidecar/CLI 执行握手，架构与签名已校验；上传回验三方 digest 一致、解包版本/架构通过。
- tag `v0.9.51` → `2222a668f701aa0d94f777197f126a872d480a5b`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.51 ；`release/v0.9.51` 已合回 `main` 并推送。发布过程未触碰 `/Applications/Desire.app`；发布前已跑新定向 E2E 87/87 与回归 8 面全过，Release 闸门冒烟 48/48。
