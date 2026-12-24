## [v0.9.53] - 2026-12-25
### Added

- **书签可移植导出/导入保真与合并标签保留（B-26）**：书签导出新增可移植 JSON（schema `desire-bookmarks/1`，含标题/链接/文件夹/标签/添加时间与 checksum）、CSV（5 列）与带 `TAGS`/`ADD_DATE` 的 Netscape HTML；导入前自动识别格式并只读预览 new/duplicate/conflict/invalid（含差异说明），冲突逐行 Skip/Merge（Merge 并集标签、更新非空标题并保留既有 id 与文件夹），确认后用 planID/planHash 校验应用并支持一步撤销；修复合并导入丢标签/添加时间的问题；`BookmarkPanel` 导入菜单新增「Portable…」与预览 Sheet，桥新增 `POST /bookmarks/export|import/preview|import/apply|import/undo`。
- **记忆 JSON 备份导出/导入统一（A-24，P0 旗舰）**：记忆导出统一为 `desire-memory/1` JSON 备份（profile + facts + checksum，兼容旧导出对象与裸数组形态），AgentMemoryView 导出菜单新增「Export JSON Backup…」；`MemoryImportPreviewService` 自动识别 JSON 备份（文件或粘贴文本）并纳入既有预览/计划/apply/undo 流程，兼容 Markdown 导入；桥 `GET /memory/export` 新增 `format/schema` 与 `inline=1`，`POST /memory/import/preview` 接受 `json` 并返回 `sourceFormat/profile`。
- **DPP 适配器本地 Ed25519 签名导出包（F-24）**：新增本机 DPP 签名密钥（Optional Keychain 槽 `dppSigningKey`，自动信任为 `This Mac`，可轮换，私钥永不外泄）；适配器导出新增「Export Signed Package…」生成带 Ed25519 签名的 envelope（payload/signature/publicKey/keyFingerprint）；信任 Sheet 顶部新增 My Signing Key 卡片（指纹/公钥/创建/轮换/复制）；桥新增 `GET/POST /dpp/signing-key`、`/dpp/adapters/export` 支持 `signed:true`。
- **定时任务配置 JSON 往返补全与迁移包触发恢复（W-25）**：任务导出/导入升级为 schema `desire-tasks/2`（兼容旧 `desire-tasks/1` 与 `{"tasks":[…]}`）：全字段往返、上下文包按名映射、trigger 仅 deeplink 导出（其余标记 redacted）、v1 行强制启用；导入批量校验（非法周期/内置名/改名引用与 DAG 环整批拒绝零写，缺引用/未知模板记录 warnings），恢复 deeplink trigger 并重载触发中心；`AutomationPackService` 应用迁移包时恢复 trigger；桥 `POST /agent/tasks/import` 响应扩展 `details/warnings`。
- **VideoPro 导出队列持久化与队列管理（V-25）**：导出队列持久化（schema `desire-video-export-queue/1`，≤20 条、payload 1.5MB、`.bak` + 损坏回退）；重启后未完成条目标记 `interrupted` 且不自动执行，取消/中断条目可 Requeue（保留 payload），可 Clear Finished；Jobs 对 `videopro` 来源条目支持 Cancel 与队列详情；编辑器导出区新增 Queue 按钮与队列 Sheet；桥 `exportqueue` 新增 `requeue`/`clear-finished`，`list` 带 `loadWarning`。
- **ImagePro 批量修图预设与预设包 v2 `batch` 段（I-24）**：新增命名批量修图预设（≤50 条，持久化），Batch Edit Sheet 新增预设菜单（套用/保存当前/删除）；统一预设包 v2 新增 Optional `batch` 段（`Counts.batch`，上限 50、总上限 430；旧包不含 batch 时 hash 不变），导出/预览/应用/撤销纳入 batch；桥新增 `GET /image/batch-edit/presets`、`POST .../presets/save|delete`。
- **XLSX 打印区域/页面设置解析与表格打印保真（O-26）**：新增 `XLSXPrintSetupCore` 解析 `_xlnm.Print_Area`/`_xlnm.Print_Titles`（引号/多区域/标题行/标题列）、`pageMargins`、`pageSetup`（方向/纸张/缩放/fitTo）与 `printOptions`；表格打印按设置生效（横向/纸张/边距/网格线/标题行列重复/列字母与物理行号表头/多区域分页），越界区域截断并提示；桥新增只读 `GET /documents/xlsx/print-setup`。
- **运营指标导入旧→新 diff 预览与一步撤销（P-25）**：指标导入预览按 `unchanged/replace/append/invalid` 分类并展示每帖旧值→新值；确认走计划校验（planID/planHash/TTL/store 指纹）应用，并落盘一层 undo（指标被改动时 `undo-conflict` 零写）；`PromotionMetricsImportSheet` 展示对比列/Action 徽标/Undo；桥新增 `POST /promotion/metrics/import/preview|apply|undo`、`GET .../undo-status`，旧导入字段保持兼容并扩展。


## [v0.9.52] - 2026-12-24
### Added

- **阅读列表迁移/导入导出与安全清空（B-25）**：新增 `.desire-readinglist`（schema `desire-readinglist/1`）与 Netscape HTML 导出（全部/当前筛选/仅未读；只含标题/链接/保存与已读状态/摘要/标签，不含离线副本、阅读进度或内部 id）；导入前只读预览 new/duplicate/conflict/invalid，冲突逐行 Skip/Replace（Replace 只更新标题/标签/摘要并保留 id、已读状态、进度与离线副本），确认应用后一步撤销；`ReadingListPanel` 新增导出菜单、导入 Sheet 与清空确认；Safari 导入把 `com.apple.ReadingList` 归入阅读列表而非书签树；桥新增 `/reading-list/export|import/preview|import/apply|import/undo`。
- **技能开关与停用门禁（A-23）**：技能卡片新增启用开关与「启用/停用」筛选（禁用徽标、禁用计数），`SkillStore` 新增 `disabledNames/enabledSkills/isEnabled/setEnabled`（偏好 `desire.skills.disabled`，不删文件、不进同步）；停用技能从系统提示词 `<skills>`、`useSkill`/`listSkills`、重复指令直通、工具精简、子代理技能列表隐藏，`useSkill` 返回禁用错误，`reload` 后保持、删技能自动清理；技能页/契约/效果报告/历史仍列全量；桥 `GET /skills` 新增 `enabled/disabledCount`、`POST /skills/enabled`，DEBUG `GET /diag/skills-section`。
- **DPP Studio 草稿库管理与草稿对比（F-23）**：Studio 新增「Drafts…」草稿库 Sheet：列出本地草稿（Current/底稿已变更/已安装适配器徽标），可打开装填、与另一草稿或已安装适配器只读对比（结构化 diff + 风险标记，不展示协议正文），确认删除，并「Clean Up Corrupt」仅清理无法读取/无效的草稿文件；桥新增 `POST /dpp/studio/drafts/compare`、`/cleanup`（confirm 门禁）；不改已安装适配器与历史。
- **定时任务原地编辑与无损更新（W-24）**：任务卡新增「Edit…」打开同一编辑器（预填当前配置，含启用开关、周期/星期、时区、链到、依赖、上下文包、重试上限、每日预算、触发器），保存走 `AgentScheduler.update` 白名单原地写：保留 id/创建时间/运行态/内置标记，同 kind webhook 保留 token 与签名密钥（换 kind 清旧签名），改名同步重写其它任务的链/依赖引用并用 `TaskDAGCore` 校验图，一次落盘一次配置历史；失败零写；桥新增 `POST /agent/tasks/update`，内置任务只读。
- **VideoPro 未命名草稿按会话隔离与草稿恢复清单（V-24）**：未保存工程草稿键改为 `untitled-<sessionID>`，多个未命名编辑器不再互相覆盖；旧版全局 `untitled` 草稿由首个无己键会话一次性迁移（读旧→写新→删旧）；Projects 区新增「Drafts…」草稿清单（标题/时间/大小/Current/Corrupt 徽标），可打开（载入为内存工程、不写工程文件）、删除与清理损坏草稿，旁路索引 `VideoProDrafts/index.json` 损坏可忽略；桥 `POST /video/edit action:draft` 新增 `list/open/delete/cleanup`。
- **图像批量修图逐图参数覆盖与取消后恢复（I-23）**：批量修图 manifest 升 v2（兼容读取 v1），每项可设 Optional `override`（格式/质量/长边/抠图/预设/内联调整），有效参数按 `override ?? base` 解析，无效覆盖项运行时失败 `invalid-override` 零输出，不静默回退；运行中拒绝改覆盖（`job-active`）、已完成项只读（`item-done`）；取消后「Continue Remaining」只重跑 `cancelled/pending` 项并保留已完成产物；Jobs 详情新增 Overrides Sheet 与继续剩余按钮，ImagePro 菜单新增「Batch Edit a Folder…」批量修图 Sheet；桥新增 `/image/batch-edit/override|override/clear|base-operation|resume`，manifest 返回 `version/override/effectiveSource/invalidOverrideCode`。
- **XLSX 删除工作表引用安全改写（O-25）**：删除工作表支持 `rewriteReferences=true` 安全改写引用（其他工作表公式/条件格式/数据验证公式、workbook definedName、table 公式中的单格/区间/引号/大小写/3D 引用改写为 `#REF!`，字符串字面量与外部引用不动），图表/透视等不支持载体 fail-closed `formula-unsupported` 零写，未闭合字符串 `formula-syntax`，保护表/最后表仍拒绝；新增只读 `delete-preview` 引用统计；表格视图删除确认展示引用数并保留 Office 备份历史；桥 `sheet-op` 扩展 `delete-preview`/`rewriteReferences` 与 `formulaRewrite` 统计。
- **运营账号健康检查结果持久化与批量检查（P-24）**：运营面板 DPP Ops 新增「Check All」顺序批量检查与 Cancel、逐行显示持久化状态/相对时间/Stale 徽标；健康结果只存脱敏元数据（按 accountID+host 合并、≤200 条、detail 截断、不含 Cookie/容器 UUID）到 `promotion.accountHealth.json`（`.bak` + 临时写 + 读回 + 损坏回退），删账号自动清理；桥新增 `GET /promotion/accounts/health`、`POST .../health/clear`（confirm）、`POST .../health/check`。









## [v0.9.51] - 2026-12-24
### Fixed

- **Web App 进入全屏不再误收起浏览器标签栏/工具栏**：`ContentView` 原先在拿到宿主窗口后把所有非宿主窗口的全屏通知都当作 WebKit 站点整屏（`WebCoreFullScreenWindow`），导致任意 Web App 窗口进入原生全屏时浏览器也误入 `isSiteFullScreen` 并隐藏导航 chrome；现在只按 `WebCoreFullScreenWindow` 类判定，Web App/Agent/设置等其它窗口全屏不影响浏览器全屏状态。

### Added

- **Web Apps 配置迁移包（B-24）**：新增 `.desirewebapps`（schema `desire-webapps-pack/1`）：导出仅包含名称/起始 URL/共享登录/顺序与 manifest 安全快照，明确排除 Cookie、站点数据、历史、启动器与图标；导入前预览 new/unchanged/conflict/invalid，冲突逐行 Skip/Replace，应用校验 planID/confirm/store 指纹并可一步撤销；`WebAppsPanel` 菜单与导入 Sheet、桥 `POST /webapps/pack/export|preview|apply|undo`。
- **侧栏会话全文搜索与命中跳转（A-22）**：侧栏搜索现扫描标题、活消息与压缩归档，按会话分组显示命中片段/计数/归档徽标（每会话 3 条、250ms 防抖），点击命中自动切换会话、滚动到对应消息并打开查找框；新增只读桥 `GET /conversations/search/hits`，既有工具/搜索端点返回字段不变。
- **Agent 任务页归属与显式交还/收尾（F-21）**：会话新增 Optional 任务页账本（记录 Agent 打开/使用的标签、归属、接管、保留与重观察状态）；任务页 chip/Sheet 支持显式接管/交还/收尾计划；交还后观察缓存与快照代际失效，旧 ref 走既有 `stale-ref` 并在下一次成功观察后清除；收尾只关闭 Agent 打开且未被用户接触/接管/保留/待重观察的页面，用户页永不自动关闭，窗口最后一张标签不关闭；Peek present/resolve 与 `SurfaceLock` 联动；桥新增 `/agent/task-pages*` 5 端点，不新增工具名/同步域。
- **定时任务/工作流 DST 风险报告（W-23）**：新增 `ScheduleDSTCore/Service` 与只读 `GET /agent/tasks/dst-report`，分类报告未来窗口内 `gap-shifted`/`ambiguous-first`/`ambiguous-second`（及 no-DST/interval-unaffected/非法时区回退）；任务页 toolbar/header 新增 `DST Report…` Sheet 与「仅显示风险」筛选，不改调度语义/任务配置。
- **VideoPro 全局 Look 库导入/导出包（V-23）**：新增 `desire-video-look-library-pack/1` 目录包（manifest/looks/LUT 资产 SHA-256），预览 new/identical/conflict/invalid 与容量门禁，冲突支持 Skip/Rename/Replace（Replace 需 `confirmReplace`），应用前校验包/库指纹、先装 LUT 再原子写库（失败回滚并清理新增 LUT），支持一步 undo；`ColorLookSheet` Global 范围新增导出/导入库包按钮与预览 Sheet；桥新增 `/video/look-library/pack/*` 4 端点，工程 Look 包不变。
- **ImagePro 批量水印逐图参数覆盖（I-22）**：manifest schema 升为 `image-batch-watermark/2` 并兼容读取 v1，`Item` 新增 Optional `override`；有效参数按 `override ?? operation` 生效，运行/补跑逐项应用，非法 override 项失败 `invalid-override` 零输出；非运行态可编辑/清除覆盖（done 项拒绝、运行中 `job-active`），`updateBaseOperation` 不影响已有覆盖；新增 `ImageBatchWatermarkOverridesSheet`、桥 `override`/`override/clear`/`base-operation` 及 manifest `effectiveSource/effectiveParams`。
- **XLSX 工作表/工作簿保护识别与只读降级（O-24）**：新增 `XLSXSheetProtectionCore` 解析 `<sheetProtection sheet="1">` 与 `<workbookProtection lockStructure="1">`；Viewer 对保护表显示只读锁条、禁用编辑/结构/条件格式按钮，保存/结构编辑/条件格式写回/Agent `editDocument`/桥 `sheet-op`/conditional 全链路 fail-closed 返回 `sheet-protected` 零写且不建 `.bak`；`GET /spreadsheet/sheets` 新增 `protected/structureProtected`；写回保留原保护 XML，不校验/不解除密码。
- **运营日历 ICS 导入对照与只读外部层（P-23）**：新增 RFC 5545 子集解析（折行/TZID/UTC/floating/VALUE=DATE/DURATION；RRULE 等不展开计入跳过）与对照报告（matched/conflict 三类/new/invalid），预览零写；可将合法事件存为独立只读外部层（`Promotion/calendar-external.json`，`.bak`+回退+清除），日历以只读外部徽标/来源名/显示开关叠加，不修改本地草稿/已发帖/战役/Runbook；桥新增 ICS 导入 preview/apply 与外部层读/清 4 端点。
- **API 调试工作台重做**：`desire://apidebug` 升级为原生多标签工作台，支持工作区草稿跨重启、⇧⌘K Quick Open、cURL 复制/导入菜单、标签右键复制/关闭其他、可折叠 JSON 预览树。
- **Web Apps 整理与悬浮球体验**：支持悬浮球 Web Apps 网格拖拽排序（`manualOrder` 持久化）、应用名称/URL 编辑（换源清 manifest 缓存/图标并保留 id 与手动次序）、列表原生滑动编辑/删除；hover 仅包图标不包标题。
- **地址栏、视频播放器与 Agent 窗口体验**：地址栏对 `desire://` 内部协议做独立高亮；视频播放器新增播放中自动隐藏的悬浮控制条与触控板捏合缩放窗口；Agent 窗口改用原生 `NavigationSplitView` 与标准原生 toolbar（聊天与每个目的地页各自唯一 toolbar）、可折叠工作区导航、单单位相对时间、快捷操作+上下文包单行横滑、侧栏原生 swipe actions 与圆角灰选中、大纲刻度正确悬停映射与高斯波浪凸起；能力页复用会话库/异步用量并懒加载提速。












## [v0.9.50] - 2026-12-22
### Added

- **CLI 版本匹配 Skill 指南与只读能力清单（B-23）**：`desire skill [--json]` 输出随 app 打包的指南原始字节/元数据，`desire help --json` 返回只读命令能力 schema；无新增控制面/页面读取/写文件。
- **高风险写操作变更预演与一次性审批票据（A-21）**：`scheduleWorkflow`/`scheduleTask`/`saveSkill`/`remember` 审批卡展示脱敏 before→after 变更、`planHash` 与单次票据（120s、执行前重算校验、复用/过期/stale 零写）；审批历史记录 `actionPlanHash`，恢复快照不直接授予执行权。
- **Snapshot 作用域、代际 ref 与稳定定位（F-22）**：`getPageSnapshot` 新增 `scope=document|viewport|full_page|subtree` 与 `rootRef`，ref 升级为 `eN@gK`/`fN@gK`，返回 `generation/scope/truncation/counts` 与仅在唯一性可证时出现的 `locator`；导航/接管/副作用/新快照后旧 ref 返回 `stale-ref`。
- **定时任务/工作流时区编辑与批量偏移（W-22）**：工作流排程 Sheet、任务卡时区编辑与任务页批量时区/±分钟平移 Sheet；批量预览→原子应用→一步撤销；`scheduleWorkflow` 工具新增可选 `timeZone`，桥新增 `/agent/schedules/timezone/preview|apply|undo`。
- **VideoPro 全局调色 Look 库（V-22）**：本机跨工程 Look 库（≤100 条，持久化+`.bak`+损坏回退，LUT 健康门禁），`ColorLookSheet` 新增 Project/Global 模式（应用到选择一步 undo、复制到工程、重命名/删除/保存）；桥新增 `/video/color-look-library`。
- **ImagePro 统一预设包 v2（I-21）**：`desire-image-presets/2` 目录包含 adjust/export/text/brush/watermark 与受管图片资产；统一导出/预览/冲突/应用/撤销并兼容旧版 v1 JSON 与水印目录包；`ImagePresetLibrarySheet` 统一五类入口，旧端点保留。
- **XLSX 工作表改名跨表公式安全重写（O-23）**：工作表改名自动重写 worksheet 公式（普通/共享/数组/CF/DV）、workbook definedName 与 table 公式中的旧表引用（支持引号/撇号/3D range；字符串与外部引用不动）；图表/透视等不支持载体 fail-closed `formula-unsupported` 零写；清 calcChain 并全量重算。
- **运营提醒多时段与星期选择（P-22）**：提醒配置升级为最多 4 个时段+星期掩码（旧配置自动迁移），每 `dayKey#slotID` 每日一次去重，迟到只评估最新时段；`PromotionReminderSheet` 支持增删时段/星期选择/下次提醒预览，桥 `GET/POST /promotion/reminders` 与 DEBUG evaluate/reset 扩展。









## [v0.9.49] - 2026-12-22
### Added

- **书签健康巡检计划与报告导出（B-22）**：`BookmarkHealthScheduleCore`/`BookmarkHealthReportCore`、`BookmarkHealthMonitor` 与 `BookmarkHealthReportService`：支持每日/每周计划、限额、单次补跑与自校验 JSON 报告导出（仅异常条目/汇总、覆盖确认+`.bak`、回读校验、不修改书签）；书签健康 Sheet 增加 `Schedule…`/`Export Report…`，桥新增 `GET/POST /bookmarks/health/schedule`、`POST /bookmarks/health/report` 与 DEBUG `POST /diag/bookmark-health/run-scheduled`。
- **Agent 会话草稿与排队消息集中管理（A-20）**：新增跨会话草稿中心 `AgentConversationDraftCenterCore/Service` 与 `AgentConversationDraftsSheet`：历史页入口与行徽标、搜索/筛选、预览计数（不输出图片 base64 或附件正文）、打开与确认丢弃（活跃会话拒绝、`.bak` 落盘）；桥新增 `GET /agent/drafts`、`POST /agent/drafts/discard` 与 DEBUG 夹具。
- **DPP 更新忽略偏好与发布者信任/版本钉住管理（F-20）**：新增 `DPPAdapterUpdatePrefsCore/Store`（按规范化摘要精确忽略更新、手动清除）与 `DPPPublisherTrustSheet`（信任/撤销公钥、钉住/解除最低版本、查看/清除忽略项）；更新检查返回远端摘要/版本并在 Monitor 跳过已忽略通知；设置页增加 `Trust & Pins…` 入口、适配器最低版本徽标与忽略更新操作；桥新增 `GET/POST /dpp/adapters/update-prefs`，不改签名/固定版本拒绝语义。
- **定时工作流完整周期编辑与无损更新（W-21）**：新增 `WorkflowScheduleRecurrenceCore` 校验五模式周期；`WorkflowScheduleSheet` 改为分钟间隔/每日/每周/每月/一次性完整编辑并显示下一次运行；`AgentScheduler.scheduleWorkflow` 更新已有计划时原地保任务 id/触发器/上次结果/输入，不传触发器不清除；桥 `/workflow/schedule` 支持结构化 `schedule`（兼容 legacy `everyMinutes`/`dailyAt`），`GET /workflow/schedules` 返回 `taskID`/`schedule`/`hasTrigger`。
- **VideoPro 颜色 Look 批量套用（V-21）**：新增 `ColorLookBatchCore` 与 `VideoEditorStore.applyColorLookBatch`：多选后一次套用多个视频片段（跳过文字/音频、分类未变化、缺失目标整批拒绝、一次 commit 一步 undo、无变化不增 undo）；检查器与 `ColorLookSheet` 支持多选批量入口与结果提示；桥新增 `POST /video/color-look/apply-batch`。
- **ImagePro 批量水印预设目录包（I-20）**：新增 `ImageWatermarkPresetPackCore/Service/Sheet`：`desire-image-watermark-presets/1` 目录包（manifest/presets/受管图片资产内容寻址），导出不含绝对路径、导入预览/rename/skip/replace 冲突策略/容量门禁/确认替换/一步 undo；`ImageBatchWatermarkSheet` 增加导出/导入/撤销入口，桥新增 `presets/export|preview|apply|undo`。
- **XLSX 工作表隐藏/取消隐藏与可见性保护（O-22）**：`XLSXSheetStructureCore` 解析 `visibility`（visible/hidden/veryHidden），支持 hide/show、至少保留一张可见表保护，并在改名/移动/复制/删除中保持或规范化可见性；`SpreadsheetViewerView` 仅显示可见 tab、隐藏/取消隐藏菜单与全隐藏异常提示；桥 `/spreadsheet/sheets` 与 `sheet-op` 增加可见性字段及 `hide`/`show`。
- **运营日历到期提醒（P-21）**：新增 `PromotionReminderCore/Store/Sheet`：每日可配时间提醒、今日/逾期草稿与未完成 Runbook 汇总、每日一次去重、免打扰/预算/预览脱敏走既有通知闸、点击通知路由到运营工作台；`ProactiveNotificationStore`/`NotificationRouter`/`AgentWindowRoot` 接线；日历时区头部增加 `Reminder…` 入口，桥新增 `GET/POST /promotion/reminders` 与 DEBUG evaluate。


## [v0.9.48] - 2026-12-22
### Added

- **智能体聊天窗口按轮折叠与消息条导航**：以用户消息为边界分组，助手/工具消息可点摘要条折叠/展开（显示已工作耗时与工具调用数，流式中显示 Working…，折叠时给出最终回复摘要预览）；左侧消息条按轮绘制刻度，悬停/点选弹出「用户提问 + 回复摘要 + 工具数/耗时」预览卡并可跳转到该轮，折叠中的轮自动展开；查找/集中搜索命中折叠轮也会先展开。纯逻辑抽为 `AgentConversationOutlineCore` 进 harness。
- **书签健康跨站重定向预览与批量安全更新（B-18）**：基于书签检查结果生成重定向更新计划（目标校验、环/过期/冲突分类、planHash 与 stale 防护），默认只勾选安全项，支持选中确认应用与一步撤销（冲突零写）；书签健康 Sheet 增加分类勾选、结果提示与撤销入口；桥新增 `POST /bookmarks/redirects/preview|apply|undo`。
- **智能体会话输入草稿与排队消息完整跨重启恢复（A-19）**：`Conversation` 新增 Optional 草稿/排队完整记录字段（手写 `decodeIfPresent`，兼容旧会话与旧文本 `queuedMessages`），保存输入文本、图片、附件、引用与排队消息来源；输入草稿 450ms 防抖落盘、切会话/提交前刷新，重启恢复队列完整记录与草稿且不入导出/搜索/预算。
- **DPP 适配器更新预检与安全安装（F-19）**：更新前一次性下载并校验签名/固定版本，生成带 planHash 的差异与风险预览（签名/固定版本状态、hosts/pathPrefixes/actions/views diff）；新增 `DPPAdapterUpdatePreviewSheet`「Review Update…」入口与桥 `POST /dpp/adapters/update/preview|apply`，确认后复用同一 payload 安装，计划过期/哈希变化/未确认失败关闭。
- **定时工作流非敏感输入配置与运行前预检（W-20）**：`ScheduledTask` 新增 Optional `workflowInputs`/`workflowInputSignature`；`WorkflowScheduleSheet`、桥 `/workflow/schedule` 与既有 `scheduleWorkflow` 工具 `inputs` 参数统一校验并拒绝敏感输入/步骤；到期执行前预检输入签名，needs-review/签名不符阻断并记录失败原因，合法输入走统一运行路径。
- **VideoPro 工程调色 Look 跨工程迁移包（V-20）**：新增 `desire-video-color-look/1` 目录包（manifest + looks.json + 受管 LUT 内容寻址），支持导出、只读预览、rename/skip/replace 冲突策略导入与一步 undo；`ColorLookSheet` 增加 Export Pack…/Import Pack… 与预览确认 Sheet，限制包大小/数量/哈希并拒绝路径逃逸。
- **ImagePro 批量水印作业与参数预设（I-19）**：新增 `ImageBatchWatermarkStore`/manifest schema `image-batch-watermark/1` 与本地参数预设，支持逐项状态、失败补跑、取消与输出重名避让（绝不覆盖源图/旧有效输出）；新增 `ImageBatchWatermarkSheet` 与 `ImageEditorView` 菜单入口，Agent `batchWatermarkImages` 与 `JobControl` 取消统一走同一 Store。
- **XLSX 工作表新增/复制/重命名/删除/重排（O-19）**：新增 `XLSXSheetStructureCore`/`Service`，解析 workbook/rels 定位真实 `sheetN.xml` 并维护稳定引用；支持工作表菜单增/复制/改名/删除/左右移动，保存前备份/失败回滚并清理 calcChain、拒绝公式引用/未支持关系等不安全边界；Reader/Writer 读取写入改为关系解析，桥新增 `GET /spreadsheet/sheets` 与 `POST /documents/spreadsheet/sheet-op`。
- **运营日历 ICS 导出（P-20）**：新增 `PromotionCalendarICSCore`/`Service` 与导出 Sheet，将帖子计划与 Runbook 步骤导出为 RFC 5545 `.ics`（转义、75 octet 折行、全天/UTC 时间、确定性 UID），支持范围/状态选项预览、原子写、覆盖前 `.bak`、回读校验与 SHA-256；新增桥 `GET /promotion/calendar/ics/preview` 与 `POST /promotion/calendar/ics/export`。
- **工程调色 Look 迁移包桥接接口（V-20）**：新增 `POST /video/color-look-pack/export|preview|apply`（只读预览与按 `expectedPackHash`/冲突策略应用，`replace` 需 `confirmReplace`），导出前校验父目录存在且非符号链接、导入拒绝符号链接包；`GET /` 端点目录同步收录 v0.9.48 新路由。










### Changed

- **隐藏弹窗/面板与插件窗口统一视觉体系**：书签健康/去重/导入去重、相关条目、历史洞察、搜索历史、剪贴板历史、活动中心、元素屏蔽新增规则等弹窗迁移 `DesireSheetScaffold` 并统一卡片列表/空态/按钮；插件管理窗口、目录/历史/权限/编辑器 Sheet，以及 Agent 任务列表/新建任务/运行历史/报告模板 Sheet 统一标题栏操作区、计数徽章、卡片行与移动/删除按钮间距（保留原功能、AX 标识与桥）。
- **工作流、阅读列表、密码与广告拦截弹窗统一 Sheet 体系**：工作流面板/运行/历史/步骤编辑/Webhook、阅读列表/标签、密码面板/归档、广告拦截面板迁移到 `DesireSheetScaffold`，统一标题栏操作区、卡片列表、空态与提示；阅读列表顶部批量/清理动作收敛到分组菜单，密码健康摘要与条目改为卡片行，广告拦截统计与站点/最近记录卡片化；保留原功能、上下文菜单、AX 标识、桥与快照，并补齐新增界面文案三语。
- **Office / PDF 深层弹窗统一 Sheet 体系**：办公文档属性脱敏、源文件冲突、PPTX 批注/图片裁剪与 PDF 清理副本、压缩、工作台插入页、兼容性预检迁移到 `DesireSheetScaffold`，统一头部图标/标题/副标题、分区卡片、提示条与固定底栏，保留原有源文件保护、冲突处理、字段校验、AX 标识与离屏快照。
- **VideoPro 深层弹窗统一 Sheet 体系**：关键帧曲线、导出对齐报告、工程备份历史、渠道交付包校验、渠道多画幅导出与代理缓存清理迁移到 `DesireSheetScaffold`，统一头部标题/说明、分区卡片、提示条与固定底栏，保留原有只读/保护语义、校验逻辑、AX 标识与离屏快照。
- **Promotion / Playbook 弹窗统一 Sheet 体系**：提及来源、账号浏览器会话、内容就绪预检、发布准备、竞品/市场来源编辑、分享面板、周报交付包核验、Playbook 运行、战役编辑与 Discourse 发布审阅迁移到 `DesireSheetScaffold`，统一头部摘要、分区卡片、提示条与底栏操作，保留全部审批/只读/身份校验语义与 AX 标识。
- **多模块小弹窗统一 Sheet 体系**：API 调试保存/cURL 导入、定时下载与文件 QuickLook 预览、模式引导、图层对齐堆叠、MCP 参数守卫、作业链续跑、诊断上传、会话回收站与 What's New 迁移到 `DesireSheetScaffold`；`DesireSheetScaffold` 新增可选 `titleIdentifier` 以保留已有窗口标题 AX 标识。
- **阅读器/标签/通知/同步/备份导入弹窗统一 Sheet 体系**：阅读高亮列表与自定义配色、标签生命周期摘要、通知动作设置、扫码登录、备份导入确认迁移到 `DesireSheetScaffold`，统一标题摘要、分区卡片、提示条与底栏操作，保留全部 AX 标识、只读预览、二维码轮询与导入合并/替换校验。
- **归档/涂黑报告/动画/回顾/记忆作用域/CSV 导入弹窗统一 Sheet 体系**：自动归档规则编辑、PDF 涂黑验证报告、逐帧动画导出、今日回顾、记忆作用域纠正与 CSV 迁移预览迁移到 `DesireSheetScaffold`，统一卡片分区、提示条与底栏操作，保留原有校验、AX 标识与报告语义。
- **同步引导/通知历史/隐私作用域/完整性核验/白板社区弹窗统一 Sheet 体系**：设备接入引导、通知历史中心、隐私作用域矩阵、下载完整性核验与白板模板社区迁移到 `DesireSheetScaffold`，统一头部摘要、卡片分区、提示条与底栏操作，保留清单快照、过滤/清空、矩阵布局与核验按钮语义。
- **智能体排队消息支持多条展示与就地修改**：排队条逐条列出全部待发消息（超过 4 条在条内滚动并封顶高度），支持就地编辑保存/取消、删除、清空与立即执行；编辑/删除同步持久化到会话；立即执行只取消当前回合、保留其余排队消息，并保留图片/附件/引用/来源与回合结束回调；新增 DEBUG 桥 `/diag/agent-queue` 供界面 E2E 种入/回读/清理队列。
- **图像/技能/支付卡/过滤清单/模型档案/Playbook 弹窗统一 Sheet 体系**：图像导出报告与打印、技能画廊与契约体检、支付卡编辑、DPP Studio 执行确认、过滤订阅清单导出、记忆冲突复核、模型档案导入预览与 Playbook 编辑器迁移到 `DesireSheetScaffold`，统一头部摘要、卡片分区、提示条与固定底栏，保留现有校验、快照夹具、AX 标识与桥接口。
- **PDF 安全/站点规则/条件格式/数据集/候选对比/资源中心/身份历史/API 环境/指标导入/战役素材弹窗统一 Sheet 体系**：PDF 水印与打开密码、工具站点规则、XLSX 条件格式、数据集采集、回复多候选对比、标签资源中心、账号身份历史、API 调试环境管理、指标导入与战役素材清单迁移到 `DesireSheetScaffold`，统一头部摘要、卡片分区、提示条与固定底栏，保留原对话框、快照夹具、AX 标识与桥接口。
- **透明边裁切/模型健康/表单填写预览/适配包历史/页面监视/过滤清单导入/表格结构/帧序列/技能历史/运行 Trace 弹窗统一 Sheet 体系**：图像透明边裁切、模型服务健康检查、表单填写预览、DPP 适配包版本历史、页面监视中心、过滤订阅清单导入、XLSX 工作表结构、图像帧序列编辑、技能版本历史与运行 Trace 迁移到 `DesireSheetScaffold`，统一头部摘要、卡片分区、提示条与底栏，保留现有确认框、可调分栏、快照夹具与 AX 标识。
- **片段替换/技能效果报告/适配包历史 diff 弹窗统一 Sheet 体系**：VideoPro 片段素材替换确认、技能使用效果报告（条目/校验卡片与底栏导出/核验）与 DPP 适配包历史差异预检迁移到 `DesireSheetScaffold`，统一头部摘要、提示条与固定底栏，保留既有确认/导出/核验语义、AX 标识与快照夹具。
- **技能导入/Studio 回执/发布节奏/链接源重链弹窗统一 Sheet 体系**：技能包导入预览、Studio 本地运行回执历史与双栏复核、发布节奏护栏与 ImagePro 链接源批量重链迁移到 `DesireSheetScaffold`，统一头部摘要、提示条、卡片分区与底栏操作，保留既有预览/导出/确认语义、AX 标识与快照夹具。
- **发布审计/适配器体检/MCP 清单/过滤历史弹窗统一 Sheet 体系**：运营发布审计包、DPP 适配器健康回归对比、MCP 工具清单与过滤订阅历史迁移到 `DesireSheetScaffold`，统一分区卡片、提示条与固定底栏，保留既有导出/校验/接受基线/恢复/清空确认语义、AX 标识与快照夹具。
- **Runbook 步骤编辑/选择器健康/竞品变化/工程整理/审批审计弹窗统一 Sheet 体系**：运营 Runbook 步骤编辑、DPP 选择器健康证据、竞品变化历史、ImagePro 工程整理副本与审批历史审计包迁移到 `DesireSheetScaffold`，统一头部摘要、提示条与底栏操作，保留既有校验/导出/清空确认语义、AX 标识与快照夹具。
- **站点策略迁移/Studio 草稿复核/浏览器数据导入/批量 EXIF/混音方案导入弹窗统一 Sheet 体系**：页面工具策略迁移预览、DPP Studio 保存前差异与风险复核、浏览器数据导入、批量 EXIF/隐私清理与混音方案跨项目迁移迁移到 `DesireSheetScaffold`，统一头部摘要、提示条与固定底栏，保留既有确认/预览/重试/应用语义、AX 标识与快照夹具。
- **混音快照/资源工作台/回复台/多机位/归档回合弹窗统一 Sheet 体系**：VideoPro 轨道混音快照、MCP 提示与资源工作台、运营回复台、多机位剪辑与 Agent 归档回合浏览迁移到 `DesireSheetScaffold`，统一头部摘要、提示条与底栏操作，保留既有预览/填充/恢复/清空确认语义、AX 标识与快照夹具。
- **工程健康/规则清洗/素材重链/日历冲突/摘录引用弹窗统一 Sheet 体系**：ImagePro 工程健康审计、过滤订阅规则清洗预览、VideoPro 缺失素材批量重链、运营日历冲突体检与摘录反向引用弹窗迁移到 `DesireSheetScaffold`，统一头部摘要、提示条与固定底栏，保留既有确认/保存/重链语义、AX 标识与快照夹具。
- **记忆导入预览/图像预设库/模板库/帖子修订弹窗统一 Sheet 体系**：记忆知识库导入预览、ImagePro 预设迁移包库、自定义模板库与运营帖文案修订历史迁移到 `DesireSheetScaffold`，统一头部摘要、提示条与底栏操作，保留既有预览/导入/恢复/清空确认语义、AX 标识与快照夹具；同时修正 `check-sheet-scaffold.py` 将普通数据模型 `struct Sheet`（如 `SpreadsheetReader.Sheet`）误判为弹窗的巡检误报。
- **PDF 对比/下载库修复/导出预设包/LUT 体检弹窗统一 Sheet 体系**：PDF 文本与视觉对比审阅、下载库批次重链与缺失清理、VideoPro 导出预设包导出/导入双内容与 LUT 健康检查迁移到 `DesireSheetScaffold`，统一头部摘要、提示条与固定底栏，保留既有对比/预览/校验/确认语义、AX 标识与快照夹具。
- **动图导出/帧序列导出/回复模板管理/Trace 弹窗统一 Sheet 体系**：VideoPro GIF/APNG 与 PNG/JPEG 帧序列导出内容（含快照夹具复用的 Content 视图）、运营回复模板管理与历史版本、Agent Trace 的输出规则草稿与工作流保存弹窗迁移到 `DesireSheetScaffold`，统一头部摘要、提示条与底栏操作，保留既有校验/确认/恢复语义、AX 标识与快照夹具；`VideoAnimationSheetContent` 合并回 `VideoAnimationSheet.swift` 并保留原类型名供快照引用。
- **内嵌 Sheet（MCP/技能/运营/阅读/设置/同步/多轨源监视器）统一体系**：Agent 设置 MCP 编辑与日志、技能编辑器/预览/分享、运营目标与标记发布、阅读器 AI 摘要、添加自定义搜索引擎、同步冲突审计与详情以及 VideoPro 源监视器迁移到 `DesireSheetScaffold`，统一头部摘要、提示条与底栏操作，保留既有校验/确认/状态处理语义与 AX 标识。
- **DPP Studio 与 Web App Manifest 更新弹窗统一 Sheet 体系**：DPP Studio 主表单与 Web App Manifest 更新检查/差异/历史恢复页迁移到 `DesireSheetScaffold`（新增可选 `leading` 自定义头部图标，保留 Web App 图标/字母徽标、状态卡与历史卡），至此 173 个 `*Sheet` 文件全部接入统一 Sheet 体系，旧 Sheet 基线清零。

























### Fixed

- **Web App 图标选择修正与旧缓存自动修复**：`WebAppManifestCore.bestIcon` 不再把 `sizes:"any"` 的 SVG favicon 当成超大图标排在显式 512 PNG 前面，优先选带显式像素尺寸的位图、SVG 仅作兜底；启动刷新会对所有 Web App（含未安装启动器的列表条目）检测过小/缺失的旧图标缓存，重新抓 manifest 并按新规则更新图标与启动器，避免 48×46 SVG 栅格被放大成糊图。
- **最小化后点击 Dock 图标窗口不恢复**：`applicationShouldHandleReopen` 之前只返回 `!hasVisibleWindows`，而最小化窗口 `isVisible=false` 时 SwiftUI 的 value-based WindowGroup reopen 不会自动 deminiaturize；现在显式恢复并前置最小化的浏览窗口（无浏览窗时兜底恢复最小化的普通辅助窗），且继续返回 false 防止多建主窗；真正无窗口时仍交给 SwiftUI 新建主窗。
- **Boss 直聘等反调试站点打开后反复刷新/闪烁**：`console-intercept` 日志钩子之前会同步对 `console.log` 的对象/函数参数做字符串化和属性预览，触发站点反调试陷阱对象的 getter/`toString`（Boss 直聘累计访问后主动重载页面，表现为约每秒整屏闪白）；现在日志路径只用 `typeof`/`Array.isArray` 分类，不读取对象属性、不调用 getter/`toString`/`valueOf`（仍记录对象句柄，DevTools 中按需展开时只读 data descriptor / `getAttribute`，不触发探测 getter），console 包装保持 name/length/toString 的 native 外观。新增 `console-trap-safety` 陷阱页面 E2E。
- **批量水印任务详情与预设加载（I-19）**：任务启动即写入产物目录，运行中可从任务详情/桥读取 manifest；`JobDetailView` 展示水印 manifest 摘要、失败项与补跑/输出入口；本地水印预设改为 Store 初始化即从 DiskStore 加载，重启后保留并可见；支持确定性挂起取消测试。





## [v0.9.47] - 2026-12-22
### Added

- **`desire` 原生 CLI 与本机控制（v0.9.47 B-21，P0 旗舰）**：随 app 分发 `Contents/Helpers/desire`（原生 Swift）：离线 `open/search/internal/version/help/install-cli` 经 LaunchServices 指向自属 app 与 `desire://cli/search` 深链；控制面需显式开启 Settings → Command Line → Local Control，仅 Unix socket（0700/0600）+ token 文件鉴权，提供 `status/tabs/navigate`（窗口 sessionKey、标签 UUID、复用桥解析/内置页/本地文件），无 TCP/JS/页面文本/文件/Agent 动作；`--json` 与稳定退出码；`/cli/control` 管理端点；构建/签名/发布脚本纳入 helper 架构与签名校验。
- **月度用量/成本报告与可核验导出包（v0.9.47 A-17）**：新增 `MonthlyUsageReportCore/Service/Sheet`，自然月统计 tokens/成本/模型/逐日/预算（含归档账本与 compaction 用量，成本三态 known/partial/unknown 与未定价模型提示）；`GET /agent/usage-report`、`POST /agent/usage-report/export`（新建 `UsageReport-YYYY-MM/` 三文件 0600 不覆盖）与 `verify`（固定文件集/SHA/内容哈希/CSV 表头，篡改/额外/缺失检出）；`agentmonthlyreport` 快照。
- **DPP 生效声明来源/优先级只读检查器（v0.9.47 F-17）**：`GET /protocol/inspect` 新增 `provenance`（verified、pageLayer、adapterApplied/Current/Candidates、frames、fields、collections、ignore、shadowed 上限 200），按页面原生（L3>L2>L1>L0）>适配包>跨源 frame>站点 well-known>pageMap 重放验证且不改合并/动作/审批；解析层只保留临时 `__declaredSource` 不泄漏到协议/工具输出；DevTools DPP 页签新增 Sources & priority 与视图/动作来源标签。
- **任务/工作流脱敏配置迁移包（v0.9.47 W-19）**：新增 `AutomationPackCore/Service/Sheet`（schema `desire-automation-pack/1`），显式白名单导出（剥离 profile/container/context pack 绑定、本机触发、敏感输入/步骤、webhook 密钥，保留脱敏标记）；`/automation/pack/export|preview|apply` 支持哈希校验、冲突 skip/rename（无 replace）、新任务默认禁用、工作流 webhook 关闭且 `offerOnVisit=false`、引用重写与不可解析警告；`automationpack` 快照。
- **VideoPro 工程内自定义调色 Look 库（v0.9.47 V-19）**：`TimelineCore.ColorLook` 随 `.dtl` Optional 编解码（旧工程无键字节不变、坏条目宽容丢弃），支持保存/重命名/删除/应用（一次 undo 复制完整 grade）与冲突/中性/上限校验；调色检查器预设菜单与 Look 管理 Sheet；`/video/edit colorlook` 命令；`.dtlpack` 对 Look LUT 同 clips 一样收集/重映射；`videocolorlook` 快照。
- **ImagePro 单图导出水印与实时预览（v0.9.47 I-18）**：水印参数/校验抽为 `ImageWatermarkCore` 并统一稳定错误码（空文本/坏图/非法参数/PSD·ORA 不支持/渲染失败）；导出 Sheet（`DesireSheetScaffold` 双栏）复用 `ImageWatermarkRenderer` 展示实时预览并支持文字/图片水印、九宫位置、透明度/缩放/旋转/平铺/颜色；栅格格式在最终输出尺寸叠加水印且失败不写文件，`/image/edit export` 支持 `watermark` 并返回 `watermarkApplied`；`imageexportwatermark` 快照。
- **PPTX 插入纯文字页（v0.9.47 O-20）**：`PPTXTextSlideCore` 与 `PresentationTextSlideInsert` 支持在末尾或指定页后插入标题+要点的新页（输出新 `.pptx`、绝不覆盖源、其余部件保留、独立回读与 `unzip -t` 校验、新页显式显示不继承隐藏）；`/documents/presentation/text-slide` 与查看器 Insert Text Slide… Sheet、错误码与 `pptxtextslide` 快照。
- **实验决策证据快照与本地决策历史（v0.9.47 P-18）**：新增 `PromotionExperimentDecisionCore/Service/HistorySheet`，记录决策时冻结报告与样本（≤200 条截断标记）到本地实验历史（不新增同步域），未就绪/不可比需 `confirm:true`，同决策不重复，历史写失败回滚实验变更，宽容加载坏条目并警告；`/promotion/experiment/decision|decisions|decisions/detail`、实验列表历史入口与 `promotionexperimenthistory` 快照。








### Changed

- **Web Apps 管理器与 Manifest 更新页界面重做**：管理器（`WebAppsPanel`）改为卡片式应用列表，补齐应用图标/名称/域名/共享登录或隔离徽章/最近访问、搜索过滤、胶囊式 Open 菜单与启动器/检查更新/删除紧凑动作、悬停高亮和空态；Manifest 更新页（`WebAppManifestUpdateSheet`）改为状态摘要 + 变更/历史分区卡片布局，展示 Breaking 徽章、变更计数、before→after 字段行、警告、历史图标保存标记与固定底部说明/主操作，保留全部原功能、桥、快照夹具与 AX 标识。
- **弹窗/Sheet 视觉体系开始统一**：新增共享 `DesireSheetScaffold`（统一窗口背景、图标/标题/副标题/操作头、滚动内容、固定底栏与关闭键）与 `DesireSectionCard`；迁移 Web App 安装、密码生成器/编辑器、下载检查、自定义过滤列表 URL、站点字体等弹窗，保留原功能与 AX 标识。
- **Sheet/弹窗统一视觉体系扩展（v0.9.47 U-01）**：新增共享 `DesireSheetNotice`/`DesireSheetEmptyState` 组件与 `check-sheet-scaffold.py` 防回退基线；12 个高流量旧 Sheet（Promotion experiment/report/runbook/business pack、Task/Workflow 配置历史、Trigger 决策日志、Task 运行归档/清理、Office preflight/cleanup/backup history、Presentation 文本编辑器）迁移到 `DesireSheetScaffold`，本版新 Sheet 全部原生接入；`sheet-design` 快照与 AX 回归。



### Fixed

- **Web App 启动器图标不再共用 Desire 浏览器图标**：无站点图标/无 manifest 图标时，按应用名与 host 生成稳定且各自区分的圆角渐变字母兜底图标（有站点图标/manifest 图标仍优先；`WebAppStore` 在 manifest 图标落盘后重新读取，避免安装时快照取不到图标）；`WebAppLauncher` 徽标/色相纯逻辑进 harness，`webapp-launcher` E2E 新增无图标启动器图标互异断言。


## [v0.9.46] - 2026-12-21
### Added

- **时间线 In/Out 点与范围导出（v0.9.46 V-18，P0 旗舰）**：VideoPro 时间线支持 In/Out 标记与拖拽范围，保存工程保留范围；导出/队列/重试/parity 默认按有效范围并同步偏移参考帧/音频测量，支持显式 in/out 覆盖与严格校验；非法范围拒绝零写；`POST /video/edit action:"range"`、range overlay 与 `videotimelinerange` 快照。
- **Reader 视图内查找与打印一致（v0.9.46 B-17）**：共享 `tab.browser.readerController`，FindBar 在阅读模式下查 Reader 文档而非隐藏原页，支持整词/大小写/下一个/上一个/清除，打印按 Reader 文档执行；`/reader` 增 `readerReady/printTarget/find`，新增 `/reader/find` 与 `readerfindprint` 快照。
- **会话 fork 谱系与分支导航（v0.9.46 A-18）**：`Conversation` 新增可选 `forkOrigin`，fork 复制到指定消息并记录来源；会话列表/面板展示分支徽标、父会话/兄弟分支导航与缺失来源提示；`POST /conversations/fork`、`GET /conversations/lineage` 与 `conversationforklineage` 快照。
- **DPP Action 参数契约审批前预检（v0.9.46 F-18）**：动作 required/number/boolean 规则抽为 `DPPActionArgumentCore`，审批前、执行期、Studio 校验与 `/dpp/action/preflight` 共用；缺参/类型错误在弹审批前拦截并记 `blocked (DPP action preflight)`；`/protocol/inspect` 返回只读 params 声明，Studio 展示 Action 契约摘要与 `dppactionpreflight` 快照。
- **触发决策日志与 webhook runId 关联（v0.9.46 W-18）**：本地脱敏记录文件夹/feed/深链/任务与工作流 webhook 的触发/节流/条件未命中/验签失败等决策（≤200 条，不存 body/token/签名/条件值）；任务 200 fired 与工作流 202 响应返回 `runId` 并对应运行记录 id；任务页 Trigger Log 面板、`/agent/tasks/triggers/decisions` 与 `triggerdecisions` 快照。
- **`.desimage` 帧序列/逐帧延时往返（v0.9.46 I-17）**：工程 manifest 保存/恢复可选 `frameSequence/frameDelays`，恢复校验帧 ID/重复/层存在与延时范围，损坏降级不阻塞打开并提示；`/image/edit state` 增 `frameWarning`，压缩副本/草稿自动携带。
- **CSV/TSV 方言（分隔符/编码/BOM/换行）保存保留（v0.9.46 O-21）**：查看器读取检测分隔符/UTF-8 BOM/GB18030/换行并在保存时按同一方言编码；不可编码内容拒绝保存且零写（不建 `.bak`/不改源文件）；`/spreadsheet` 返回 `textDialect`，保存响应带 dialect/保存结果。
- **Runbook 自定义步骤/备注/手动完成记录（v0.9.46 P-19）**：Launch Runbook 支持新增/编辑/移动/删除自定义步骤与备注，手动完成记录 `doneAt`，发布步骤自动满足仍由已发帖派生，最多 40 步与完整校验错误码；`/promotion/runbook*` 端点、编辑 Sheet 与 `promotionrunbookedit` 快照。
- **悬浮球新增「内置页面」打开形式**：`BallOpenMode` 新增 `internalPages`（Built-in Pages），抽屉式面板列出 `InternalPageKind.all` 的 `desire://` 内置页并支持标题/地址过滤；点击在当前窗口打开（标签内页复用新标签页或开新标签，面板页直接唤起）；`/agentball` 支持 `mode:"internalPages"` 与 `internalPage` 直达，设置检索同步收录。

### Fixed

- 修复 VideoPro 在预览合成构建期间拖动播放头后，合成替换恢复旧播放位置的问题，提交预览时保留最新跳转目标。
- **悬浮球 Web Apps / 内置页面抽屉悬停液态玻璃**：Web Apps 图标磁贴 hover 去掉强调色平涂背景，改为原生 `.glassEffect(.regular.interactive(), …)` 液态玻璃浮层 + 弹簧缩放淡入；内置页面列表行使用同款玻璃 hover。
- API调试器修复HTTP取消/替换回调覆盖新请求、桥发送不可取消、SSE取消干扰HTTP和协议切换误关新连接的问题；WebSocket等待真实握手后才显示已连接。
- **划词就地卡拖动卡顿**：拖动状态从 `SelectedTabContent` 整页视图隔离到独立 `SelectionInPlaceCardDragContainer`，手势改用与悬浮球相同的固定命名坐标空间并按帧关闭隐式动画，避免每帧重算整棵标签页视图与移动坐标空间互相抵消。



### Changed

- VideoPro 工作区重排为素材库、节目预览、片段检查器与独立时间线；播放时钟隔离、连续 seek 与调色预览合并，减少高频文档更新和过期预览工作。
- VideoPro 时间线固定左侧轨道控制，屏外片段与标尺刻度按可见范围裁剪，减少长工程渲染工作；主选中和正在操作的片段保留交互状态。
- API调试器响应下载改为临时文件加2MB预览，修复UTF8跨界误判；JSON美化后台缓存、正文采用原生文本视图，请求/响应分栏可拖动，并修正API术语中文翻译。




## [v0.9.45] - 2026-12-20
### Added

- **运营业务台账本地导出/导入恢复包（v0.9.45 P-17，P0 旗舰）**：新增 `PromotionBusinessPackCore/Service/Sheet`，支持九类台账（goals/posts/accounts/lessons/interactions/campaigns/mentionSources/experiments/competitorSources）导出 `PromotionBusiness-<UTC>.json`（schema `promotion-business-pack/1`，16MB/20,000 条上限、九类白名单与禁键扫描、原子写回读、不覆盖）；导入只读预览计数/悬挂引用/素材警告与 10 分钟 planHash，`confirm:true` 后 add-only 合并（UUID 去重、既有记录保留、导入账号保持 unbound、不写会话/密钥/模板/墓碑，失败回滚）；`POST /promotion/business/export|import/preview|import/apply` 与 `promotionbusinesspack` 快照。
- **清除浏览数据按档案/容器/Web App 作用域并失败关闭（v0.9.45 B-16）**：新增 `BrowsingDataClearCore/Service`，`POST /privacy/clear` 支持 `scope: default|profile:<uuid>|container:<uuid>|webapp:<uuid>`，缺失/已删作用域返回 `scope-unavailable` 不回落默认档案；仅 default/profile 清历史，container/Web App 跳过历史并给出共享会话警告；WebKit `removeData` 15 秒超时诚实回报 `webDataCompleted:false` 与 `web-data-timeout`，并发 `clear-busy`；设置页增加 Scope Picker 与 `browsingdataclear` 快照。
- **记忆知识库导入预览/容量门禁/撤销（v0.9.45 A-16）**：新增 `MemoryImportPlanCore/Service/Sheet`，分类 new/duplicate(exact|near)/needsReview/invalidScope，受 200 条容量约束且不静默淘汰；预览只读返回有界行、计数、容量与 10 分钟 planID/planHash；应用需 `confirm:true`+匹配 hash，仅导入所选 new（`origin=import`、保留 pinned/scope/source，失败回滚）；撤销校验内容/pinned 冲突并走正常删除墓碑；`POST /memory/import/preview|apply|undo` 与 `memoryimportpreview` 快照。
- **DPP Studio 未保存草稿恢复与保存前差异/风险审查（v0.9.45 F-16）**：新增 `DPPStudioDraftCore/Store/Service/ReviewSheet`，本地草稿 schema `dpp-studio-draft/1`（≤20 条/单条≤1MB，损坏跳过并提示，临时写回读原子落盘），输入防抖自动保存与恢复/丢弃；恢复不写适配器、不恢复验证时间戳；覆盖已安装适配器保存前走差异/风险审查并复用历史 diff 与 `base-changed` 警告；`GET /dpp/studio/drafts`、`.../detail`、`POST .../save|discard|diff` 与 `dppstudiodraft` 快照。
- **视频批量逐项 manifest、失败补跑与取消（v0.9.45 W-17）**：新增 `VideoBatchManifestCore` 并扩展 `VideoBatchStore`，记录逐项状态/错误码/attempts 与相对路径，manifest 临时写回读+`.bak` 原子替换；`POST /video/batch/retry` 仅重试 failed 项且不覆盖旧 done 输出，新 job 记 `retryOf/traceID`，合并模式拒绝 `concat-not-retryable`；取消在文件间检查并保留已写输出；`GET /video/batch/manifest`、JobDetail 摘要重试与 `videobatchdetail` 快照。
- **替换片段素材但保留时间与特效（v0.9.45 V-17）**：新增 `VideoClipReplaceCore/Service`，探针新本地媒体并按 clip 替换源同时保留时间/位置/时长/speed/ramp/fades/volume/envelope/grade+LUT/keyframes/mask/audioFX/transitions/blend/fit/crop/linkID；清空并回报源派生 `reversed/deflicker`；短源/不可解码/同源/并发修改拒绝，一次 commit 一步 undo，不删除旧媒体；`POST /video/project/clips/replace/preview|apply`、剪辑菜单与 `videoclipreplace` 快照。
- **ImagePro 分层崩溃草稿与按文档隔离草稿键（v0.9.45 I-16）**：新增 `ImageEditorDraftCore` 与结构化 `.draft` 目录（`draft.json` + `layers/` + `masks/` PNG，临时写回读原子，损坏/超限回退旧 `<hash>.png` 像素草稿），草稿键按文件/工程路径或 `untitled-<session>` 隔离；恢复保留图层/文字/形状/调整/滤镜/蒙版/裁切，保存/放弃/revert 清两代草稿；`POST /image/edit` draft 状态增量与 `imagelayereddraft` 快照。
- **PDF 工作台插入/追加页面并可撤销（v0.9.45 O-18）**：新增 `PDFPageInsertCore/Service` 并扩展 `PDFWorkbenchModel`，`POST /pdf/pages/insert` 支持 1-based `at` 槽位（默认追加）、复用 `PageRangeParser` 选择源页、300 选中/2000 结果/100MB 上限，加密/锁定/同源拒绝且源文件只读；`save:true` 保存并回读验证失败回滚；`GET /pdf/pages`、`POST /pdf/pages/undo`（含多页插入撤销）与 `pdfpageinsert` 快照。









## [v0.9.44] - 2026-12-20
### Changed

- **API 调试面板改为独立全屏工作台并支持拖动调宽**：从工具箱内嵌页面移出为内置页 `desire://apidebug`（工具箱条目与 `desire://tools/apidebug` 自动重定向；地址栏输入 `apidebug` 也有建议）；页内集合/历史栏、主工作区、AI 栏改为原生 `NSSplitView`，分隔条可拖动调宽并持久化宽度（`apiDebug.sidebarWidth` / `apiDebug.aiWidth`）。
- **VideoPro 改为独立全屏内置页**：新增 `desire://videopro`（工具箱「视频剪辑」条目点击直接整页打开，旧的 `desire://tools/videoEditor` 入口保留兼容重定向，不再嵌在工具箱侧栏）；其余工具经排查均为单列表单/结果页，留在工具箱内。


### Added

- **API 调试面板（Postman / Apifox 风格工作台）**：`Features/APIDebug` 新模块，`desire://tools/apidebug` 入口；支持 HTTP / SSE / WebSocket 请求与实时流、Headers/Body（JSON/Text/Form）/Auth（Bearer/Basic/API Key）、环境变量 `{{name}}` 与内置 `$timestamp/$isoTimestamp/$guid`、响应状态/耗时/大小/头/JSON 美化、Collections 保存、History、cURL 导入导出、SSE/WS 记录与桥端点；AI 助手可用当前模型从自然语言或 cURL 生成请求、解读响应（请求/响应敏感头脱敏）。附 `api-debug` 定向 E2E 与 harness 纯逻辑回归。
- **运营回复模板库、变量预演与本地版本回滚（v0.9.44 P-16，P0 旗舰）**：新增 `PromotionReplyTemplateCore/Store/Service/Sheet`，支持最多 40 条自定义模板（名称 1–60 唯一、正文 1–4000）、占位符 `{{author}}/{{topic}}/{{platform}}/{{account}}/{{channel}}` 渲染预演与按字段截断；编辑前捕获历史（每模板 5 版/全局 200、内容 hash 去重），恢复需确认并先存 `before-restore`、保留 id/createdAt；ReplySheet 的 “Use Template” 菜单可在内置 4 条之外选择自定义模板，仅替换回复草稿，绝不自动发送/标记已回复；`GET/POST /promotion/reply-templates|detail|save|delete|render|history|restore|clear-history` 与 `promotionreplytemplates` 快照。
- **过滤订阅规则清洗预览与安全另存（v0.9.44 B-15）**：新增 `FilterListCleanupCore/Service/Sheet`，支持本地列表 raw、本地文件或内联文本（≤5MB/≤200k 行）按选项分类/移除注释、空行、重复、不支持选项、元素隐藏并规范化空白；预览只读返回统计、丢弃样本（不含原文）与清洗结果；另存新 `.txt` 使用临时写→回读验证→原子改名与 `.bak` 备份回滚，或另存为新的停用自定义列表且不改原列表/历史；FilterListsSection 增加 Clean Up Rules… 入口；`POST /filters/cleanup/preview|apply|clear-plan` 与 `filterlistcleanup` 快照。
- **技能使用效果报告与本地导出（v0.9.44 A-15）**：新增 `SkillEffectReportCore/Service/Sheet`，从本地 `SkillStore.usage` 只读聚合每技能使用次数/样本/成功失败/成功率（样本 <5 显示样本不足）/健康状态/近期连败/最近使用/top 工具；严格白名单不输出 triggers、原始用户文本或会话 ID；导出 `SkillEffectReport-<UTC>/{report.json,report.md,manifest.json}`（临时写→回读 verify→原子安装，不覆盖），并提供 `GET /skills/effect-report`、`POST /skills/effect-report/export|verify`、AgentSkillsView “Effect Report…” 入口与 `skilleffectreport` 快照。
- **DPP Studio 失败选择器候选推荐（v0.9.44 F-15）**：新增 `DPPSelectorCandidateCore/Service`，对 missing/ambiguous/invalid/hidden 目标只读扫描活动页顶层 document（上限 2000 元素），仅用 `data-testid/id/name/aria-label/role/type` 生成至多 12 条唯一可见候选并按稳定属性评分排序；不读表单值/文本/HTML/query/cookie，不写 DOM、不猜 nth-child；Studio 诊断区新增 Suggest Selectors 列表、Copy 与 Use（仅写入草稿选择器并重校验，不保存/安装/执行）；`POST /dpp/studio/selector-candidates` 与 `dppselectorcandidates` 快照。
- **工作流配置版本历史与安全回滚（v0.9.44 W-16）**：新增 `WorkflowConfigHistoryCore/Store/Service/Sheet`，在创建工作流及全部配置变更前捕获白名单配置快照（每工作流 5 版/全局 200/单快照 ≤256KB，排除 webhook token/secretRef、运行记录、录制与敏感输入值）；支持 diff、确认恢复（保留 id/createdAt 与当前 webhook 密钥，先存 `before-restore`，校验名称/步骤/输入/webhook 预检，失败回滚）及清理历史，删除工作流清历史；WorkflowPanel “Config History…” 入口、`GET/POST /workflows/config-history|detail|restore|clear` 与 `workflowconfighistory` 快照。
- **VideoPro 导出预设包迁移校验与冲突预览（v0.9.44 V-16）**：新增 `VideoExportPresetPackageCore/Service/Sheet`，导出 `VideoPresetPack-<UTC>/{presets.json,manifest.json}`（schema `desire-video-export-presets/1` 与 `desire-video-export-presets-pack/1`，≤100 预设/≤1MB），导入前校验编码器/范围/重名/数量并预览 rename/skip/replace 冲突计划；replace 需确认并保留原 id，内置名称只可 rename/skip；Store 更新采用 `.bak`+临时写回读+失败回滚，旧 raw import/export 保持兼容；`POST /video/export-presets/pack/export|preview|apply|verify`、编辑器菜单入口与 `videoexportpresetpack` 快照。
- **批量 EXIF 清理失败补跑与 v2 manifest（v0.9.44 I-15）**：新增 `ImageBatchEXIFRetryCore/Service` 并兼容扩展 manifest v2（可选 operation/retryOfBatchID/attempts/files.retried/failures.code），只重试仍存在的失败源且写入唯一新输出，不覆盖源或旧成功输出；更新 manifest 采用 `.bak`+临时写回读+原子替换，attempts 上限 10，v1 缺 operation 且未提供 job 时报 `missing-operation-snapshot`；批处理 Sheet 增加 “Retry N Failed…” 预览/确认/回执；`POST /image/batch-exif/retry` 与 `imagebatchexifretry` 快照。
- **Office 全故事区修订/批注与 PPTX 现代线程批注安全清理（v0.9.44 O-17）**：扩展 `OfficeCleanupCore/Service/Sheet`，DOCX 批注与简单修订 accept/reject 覆盖正文之外的页眉/页脚/脚注/尾注全部故事区（跨故事区计数、清理 comments/people/rels/Content_Types、复杂修订保留并警告）；PPTX 新增 `removeModernComments` 显式 opt-in 清理 `ppt/comments/modernComment*.xml` 部件、rels、Content_Types 与 p188 标记，未知现代结构 fail-closed，默认仍拒绝现代批注；输出仍为临时解包/重打包/`unzip -t`/逐文件回读与未改部件字节比对的原子新副本；`POST /documents/cleanup/preview|apply` 增量字段、`officefullcleanup` 快照与 Office 支持矩阵同步。










## [v0.9.43] - 2026-12-19
### Changed

- **悬浮球 Web Apps 面板改为手机抽屉式布局**：从单列列表改为 4 列应用图标网格（圆角图标 + 名称、悬停高亮、打开状态绿点），保留搜索过滤、管理入口与点击打开 Web App，面板宽度/最大高度随抽屉内容放宽并继续窗口内夹紧。

### Fixed

- **划词翻译/解释结果卡支持拖动**：划词就地卡标题栏新增拖拽手柄与拖动手势，可在页面内自由移动并按窗口边界夹紧；新的划词翻译/解释/改写或关闭时复位到选区锚点。

### Added

- **悬浮球打开形式（v0.9.43 先行已落地，`bf4f0699`/`aebfb559`）**：设置 → 悬浮球新增打开形式：经典触盘（默认）/ Web Apps / 快捷标签页 / 快捷搜索（回车搜索当前标签、⌘回车问智能体、⌥回车新标签）/ 快捷命令；长按始终兜底全能力触盘，拖动/投递/双击语音保持；`agentBall.openMode` 持久化、`/agentball` 模式字段与 `ball-open-modes` 18/18。
- **运营帖文案修订历史与安全恢复（v0.9.43 P-15，P0 旗舰）**：新增本地非同步 `PromotionPostRevisionStore`：`savePost`/`updatePost`/`markPublished` 捕获编辑字段快照（title/body/plannedFor/variantLabel/evidenceRefs，10/帖、200 全局、正文 256KB 上限，内容 hash 去重）；`GET/POST /promotion/post/revisions|detail|restore|clear`；恢复仅限 idea/draft 且 `confirm:true`，保留 status/URL/publishedAt/metrics/goal/campaign 与发布记录，当前版先存 `before-restore`，已发布只读；`PromotionView` 时间线/差异/确认恢复 Sheet 与 `promotionpostrevisions` 快照。
- **扩展更新前快照、差异预览与确认回滚（v0.9.43 B-14）**：新增 `PluginHistoryCore/Service/Sheet`，在 `.msex`/Safari 扩展更新 `PluginResources.importPackage` 覆盖与手改保存前捕获旧配置+资源树（每插件 3 版/50MB、全局 120 条/256MB，临时写回读校验）；捕获失败中止覆盖（`history-write-failed`）；`GET/POST /plugins/history|history/diff|history/restore|history/clear`，恢复保留当前 ID/启用/固定状态与授权重过滤、先存 `before-restore`、资源备份回滚；`pluginhistory` 快照。
- **审批历史审计包导出与只读核验（v0.9.43 A-14）**：新增 `ApprovalHistoryAuditCore/Service/Sheet`，从 `ApprovalPolicyStore.history`（≤200）按时间/工具/类别/来源/站点过滤并导出 `ApprovalAudit-<UTC>/{audit.json,audit.md,manifest.json}`；脱敏白名单只保留决策分类/原因码/策略上下文，不含原始 hook 文案/参数/结果；`GET/POST /approvals/history/audit/preview|export|verify`，只读 verify 校验 manifest/entriesSHA/forbidden keys；`approvalhistoryaudit` 快照。
- **DPP Studio 校验修复建议与安全草稿补丁（v0.9.43 F-14）**：新增 `DPPStudioRepairCore/Service`，将 `DPPStudioValidationCore` 诊断映射为可解释建议（≤64 条），仅对适配器名称空白、hosts 空白/空项、pathPrefixes 缺 `/` 与空白/空项提供自动修复，其余均为 manual；`POST /dpp/studio/repair/suggest|apply` 纯内存返回补丁草稿与重新校验报告，不写 Store/页面/不安装；Studio 诊断区 `Apply safe fix` 与 `dppstudiorepair` 快照。
- **定时任务配置版本历史与安全回滚（v0.9.43 W-15）**：新增 `TaskConfigHistoryCore/Store/Service/Sheet`，在 `AgentScheduler.save()` 捕获配置白名单快照（5/任务、200 全局、prompt 64KB 上限），排除运行态字段与 webhook token/signing/previous 密钥；`GET/POST /agent/tasks/config-history|detail|restore|clear`；恢复需 confirm、校验名称冲突与依赖/链环、保留运行态与当前密钥、先存 `before-restore` 并刷新触发中心；删除任务清历史；`taskconfighistory` 快照。
- **VideoPro 代理缓存清理策略与安全清理计划（v0.9.43 V-15）**：新增 `ProxyCacheCleanupCore/Service/Sheet`，按策略（预算 64MB–64GB/年龄 0–365 天/孤儿/失效）只读预览计划并按文件 mtime 最旧优先淘汰；保护打开编辑器素材代理与生成中代理，不跟随符号链接、仅删 `VideoProProxies` 普通文件，不触碰源媒体/工程/导出；`POST /video/proxies/cleanup/preview|apply`（confirm/并发 busy/逐项失败回执/manifest 更新通知）；`videoproxycleanup` 快照。
- **ImagePro 自定义图像模板库与迁移包（v0.9.43 I-14）**：新增 `ImageTemplateCore/Store/Service/Sheet`，支持自定义模板（尺寸/可选背景/起始文字形状调整层，≤50 模板/≤12 层/≤250MP）与 `desire-image-templates/1` 包导出/导入预览/冲突 rename/skip/replace（≤1MB、无位图/路径）；新文档菜单 Custom Templates/Manage/Save Current as Template 与应用模板复用现有层 API+`LargeImageGuard`；`/image/templates|save|delete|apply|export|import/preview|import/apply` 与 `imagetemplatelibrary` 快照。
- **PDF 文档属性/批注/附件清理副本（v0.9.43 O-16）**：新增 `PDFCleanupCore/Service/Sheet`，只读预览元数据键数量/批注/Widget/字段/附件计数（不返回正文/值/附件名/批注内容）；`POST /documents/pdf/cleanup/preview|apply` 生成新 `.pdf` 清除所选元数据/非 Widget 批注/附件/表单 Widget/大纲，临时写+回读校验（页面/文本保持、元数据/批注/附件/大纲目标、raw 哨兵）+原子移入，源不变；拒绝加密/锁定/同路径/symlink/扫描超限；`PDFViewerView` `Export Clean Copy…` 与 `pdfcleanup` 快照。










## [v0.9.42] - 2026-12-19
### Added

- **运营发布审计包导出与独立核验（v0.9.42 P-14，P0 旗舰）**：新增 `PromotionPublicationAuditCore/Service/Sheet`，从本地 publication attempts 派生不含 title/body/cookie/header/key 的白名单条目（origin 仅 scheme://host[:port]、verifiedURL 去凭据/query/fragment），按时间/账号过滤（≤366 天、最多 100 条）导出 `PublicationAudit-<UTC>/{audit.json,audit.md,manifest.json}`（`promotion-publication-audit/1`、`promotion-publication-audit-pack/1`）；临时写+逐文件回读 verify 后原子改名、不覆盖既有目录；`GET /promotion/publications/audit/preview`、`POST /promotion/publications/audit/export|verify` 只读校验/forbidden 字段/额外文件 warning；运营账号面板入口与 `promotionpublicationaudit` 快照；`promotion-publication-audit` E2E。
- **过滤订阅更新历史与回滚（v0.9.42 B-13）**：新增 `FilterListHistoryCore/Service/Sheet`，更新写入新 raw 前捕获旧 raw 为 `update` 快照（每列表 3 代、8MB/版本、64MB 预算），损坏条目只标 invalid；新增回滚事务：confirm 校验→取消/递增 generation→临时 probe identifier 编译→保存当前 raw 为 `before-rollback`→写回旧 raw 并以 canonical 标识符编译安装，失败保持旧列表；`GET /filters/history|history/diff`、`POST /filters/history/restore|clear`，列表行 History 入口/Sheet 与 `filterlisthistory` 快照；`filter-list-history` E2E。
- **模型服务档案健康检查（v0.9.42 A-13）**：新增 `ModelProfileHealthCore/Store/Service/Sheet`，非密钥配置指纹（不存 endpoint 明文/密钥/header 值/响应正文）；显式检查最多 32 个档案、并发 3、超时 1–30s（默认 8s），无 key/非法配置不发请求；`AIConnectivity` 抽出 `probeChatOutcome` 共用请求构造与流式首行判通；分类 ok/unauthorized/not-found/rate-limited/server-error/http-error/timeout/network-error/invalid-response/missing-key/invalid-config；结果写 `model-health.json` 且不改 profile/active/fallback/bypass/Keychain；`GET /ai/profiles/health`、`POST .../check`、设置页 `Check Services…`、`modelprofilehealth` 快照；`model-profile-health` E2E。
- **DPP 选择器健康回归对比与审核包（v0.9.42 F-13）**：新增 `DPPSelectorHealthDiffCore`、`DPPAdapterCheckupCore/Service/Sheet`，按 target path 比较基线/当前脱敏快照输出 regressed/improved/appeared/disappeared/changed 与新增 missing/invalid/ambiguous/recovered；导出 `DPPAdapterCheckup-<name>-<UTC>/{adapter.json,checkup.json,checkup.md,manifest.json}`（源 URL 去查询凭据、health≤10、包≤4MB、不覆盖）；`GET /dpp/adapters/selector-health/diff`、`POST /dpp/adapters/checkup/export|verify` 只读校验 forbidden 字段/哈希/计数；健康 Sheet 入口与 `dppadaptercheckup` 快照；`dpp-adapter-checkup` E2E。
- **待跑队列来源级暂停与按来源取消（v0.9.42 W-14）**：新增 `ResidentQueueSourceControlCore` 与 Gate 真值优先级；`ResidentQueueStore` 持久化 `jobs.residentQueuePausedSources`（≤64），暂停来源新入队返回 `source-paused` 零写，`BackgroundAgentRunner.waitForSlot/wakeQueueWaiters` 保留暂停来源等待者且不阻塞其它来源/槽位；`cancelPending(sourceKey:confirm:now:)` 复用 claim 规则跳过 running/活跃 claim 并清理 stale/corrupt claim；`POST /resident/queue/source/pause|cancel`、队列来源控制 UI 与 `residentqueuesource` 快照；`resident-queue-source` E2E。
- **混音方案跨项目迁移包（v0.9.42 V-14）**：新增 `VideoMixTransferCore/Service/Sheet`，导出 `desire-video-mix/1` JSON（只含方案名/轨道名/类型/顺序/静音/独奏/增益，不含媒体路径/片段/UUID，≤1MB/12 方案）；预览内存计划（10 分钟、按名称唯一匹配/空名同 kind 序号提案/多候选 ambiguous/unmatched/名称冲突）；应用校验映射/类型/容量/项目签名，策略 rename/skip/replace（replace 需 confirm），一次 `VideoEditorStore.commit` 一步 undo 且不改当前混音；`POST /video/project/mix/export|import/preview|import/apply`、导入/导出入口与 `videomixpack` 快照；`video-mix-pack` E2E。
- **`.desimage` 工程整理副本（v0.9.42 I-13）**：新增 `ImageProjectCompactCore/Service/Sheet`，按 expectedSet 只读统计孤儿（≤5000 文件/≤2GB，包内 symlink/缺失/坏 manifest 拒绝），流式复制 manifest 与期望图层/蒙版并校验 SHA-256/大小，复用 `ImageProjectPackageService.inspectPackage(exact:true)` 与图像可解码校验后原子安装；覆盖已有目录备份交换、失败恢复旧输出；`POST /image/project/compact/preview|apply`、审计 Sheet `Compact Copy…` 入口与 `imageprojectcompact` 快照；`image-project-compact` E2E。
- **Office 批注/修订/宏清理副本（v0.9.42 O-15）**：新增 `OfficeCleanupCore/Service/Sheet`，支持 docx/pptx/xlsx 预览与清理副本：DOCX 清批注标记/部件/rels/types、简单修订 accept/reject（复杂嵌套保留计数+warning）、清宏；PPTX 清旧式批注/commentAuthors/rels/types、现代 threaded 评论拒绝 removeComments、清宏；XLSX 仅清宏；宏清理固定白名单并移除 rels/Overrides；临时解包→重打包→`unzip -t`→二次解包逐文件哈希与未改部件字节比对+语义回读后才原子安装，输出复用 OfficeMetadata 守卫，源只读；`POST /documents/cleanup/preview|apply`、三个查看器 `Clean Copy…` 入口与 `officecleanup` 快照；`office-cleanup-copy` E2E。

## [v0.9.41] - 2026-12-19
### Added

- **运营发布节奏护栏与每日/每周配额（v0.9.41 P-13，P0 旗舰）**：新增 Foundation-only `PromotionCadenceCore` 与 `PromotionCadenceStore`，按账号本机保存 24 小时/7 天/最小间隔策略（缺省未配置零行为变化、损坏 fail-closed）；`create` 与 `approveAndSubmit` 两处重读用量与滚动窗口判定，被拦分别返回 `cadence` 详情或置 `invalidated` 且零页面/零 POST；新增 `GET/POST /promotion/cadence`、`PromotionCadenceSheet` 与账号管理入口、`promotioncadence` 快照；`promotion-cadence` E2E。
- **Web App manifest 更新检查、差异预览与回滚（v0.9.41 B-12）**：新增 `WebAppManifestUpdateCore/Service` 与历史 Store，无 Cookie ephemeral 抓取 manifest（优先已保存同源 URL）并按稳定字段顺序列出差异与 breaking 标记；确认应用/恢复前保存最多 3 代历史（含图标），新图标失败保留旧图标并告警，保留 id/独立数据仓/窗口/启动器；新增 `/webapps/manifest/check|diff|apply|restore`、Web Apps 面板入口/Sheet、`webappmanifestupdate` 快照；`webapp-manifest-update` E2E 33/33。
- **会话 JSON v2 归档边界与压缩账本（v0.9.41 A-12）**：扩展 `AgentConversationCodec` 输出 `desire-conversation/2`，分离 live `messages`、去重 `archivedMessages` 与 `compactedUsage`，兼容 v1 导入；live+archive 总计 ≤5000/≤20MB；导入统一重映射 live/archive 的消息、工具调用、引用与候选 id，先写伴生归档再保存并清理失败残留；`agent-json` 35/35。
- **DPP 适配器选择器健康证据（v0.9.41 F-12）**：新增 `DPPSelectorHealthCore/Store/Sheet`，只在显式预览且已安装适配器指纹一致（忽略加载来源戳）时保存脱敏选择器路径/状态/计数与页面 host/state，不含页面文本/表单值/URL query/rect/错误原文；每适配器最多 10 条/30 天，替换/恢复/删除适配器清空，损坏文件仅告警；新增 `GET /dpp/adapters/selector-health`、`POST .../clear`、Studio/设置入口与 `dppselectorhealth` 快照；`dpp-selector-health` 22/22。
- **待跑队列同源去重与来源积压上限（v0.9.41 W-13）**：新增 `ResidentQueueDedupeCore`，`Entry` 增加可选 `sourceKey`/`dedupeKey`（手写 `decodeIfPresent` 兼容旧 JSON）；pending 同 dedupeKey 返回 `duplicate-queued`/`existingID`，全局 50 后同来源 ≥5 返回 `source-queue-limit`，取消后可重入，无 key 保持原 50 上限；Runner 对后台来源生成不含 prompt 明文的本机键；新增队列计数/来源行 UI、桥字段与 `residentqueuededupe` 快照；`resident-queue-dedupe` 14/14。
- **VideoPro 工程保存校验与备份历史恢复（v0.9.41 V-13）**：新增 `VideoProjectSaveCore/Service/Sheet`，`.dtl` 保存改为编码回读→临时文件校验→`.bak` 与隐藏目录 3 代历史轮换→原子替换→替换后回读/失败回滚；损坏目标默认 `target-corrupt` 零写，`allowReplaceCorrupt` 才保留旧损坏字节；`POST /video/project/backups|restore` 列出/确认恢复并保存 `pre-restore`、重载编辑器；新增 Project Backups 入口/Sheet 与 `videoprojectbackups` 快照；`video-project-save-history` 29/29。
- **ImagePro 链接源批量重链（v0.9.41 I-12）**：新增 `ImageSourceRelinkCore/Service/Sheet`，扫描文件夹按同名+尺寸+哈希分类 matched/changed/ambiguous/invalid/missing/unreadable，支持 `acceptChanged`、10 分钟 plan 与 apply 前哈希/尺寸复核；一次性 `applySourceRelinkBatch` 只推一步 undo 并保留变换/效果/蒙版，不改源文件；新增 `/image/project/sources/relink/preview|apply`、审计/编辑器入口与 `imagesourcerelink` 快照；`image-source-relink` 21/21。
- **办公文档属性预览与脱敏副本（v0.9.41 O-14）**：新增 `OfficeMetadataCore/Service/Sheet`，只读预览 `.docx/.pptx/.xlsx` 的 core/app 属性与自定义属性名称/长度（不回传自定义值）；脱敏另存副本清除个人字段、app 隐藏信息与 `docProps/custom.xml` 及 rels/Content_Types 引用，保留 title/subject、正文/批注/修订/宏，临时解压重打包+`unzip -t`+回读校验后原子移入，源文件不变；新增 `/documents/metadata/inspect|sanitize`、查看器入口/Sheet 与 `officemetadata` 快照；`office-metadata-sanitize` 22/22。


## [v0.9.40] - 2026-12-19
### Fixed

- **修复 Google 等搜索/普通网页点击被误开成独立弹窗窗口**：新窗口分类原先把所有 `navigationType == .other` 的脚本文档开窗都交给 `PopupWindowController`；现在只有 `windowFeatures` 显式声明尺寸/位置（OAuth/SSO）才开真弹窗，普通 `target=_blank` 与无尺寸 `window.open`（Google 搜索结果/广告等）统一转新标签；宿主转标签时不再把页面探针的 null 回报虚增为拦截计数，带尺寸弹窗仍保留 `window.opener` postMessage 与 `window.close()`。
- **修复标签休眠唤醒后误报“渲染进程崩溃——页面已自动恢复”**：挂起清页后的旧内容进程退出回调可能在恢复窗口内到达；`restoreRace` 改为静默重载并记诊断，不再设置 `contentProcessCrashed` 显示横幅，真正的崩溃自动重载与崩溃循环保护不变。
- **设置页打开卡顿**：`SettingsContainer` 改为 `LazyVStack` + 延迟求值的 `SettingsSection` 内容，只实例化可见分区；`SettingsView` 仅保留根部实际读取的 `settings` 观察，其余子 Store 由各分区自行观察，减少打开时构建/重绘开销（Debug 实测设置窗出现约 0.78s → 0.26s）。
- **标签关闭按钮更容易点**：标签胶囊 hover 显示的 X 增加圆形底色（悬停加深）与 20×20 命中区，避免难点中。
- **修复划词翻译/解释就地卡底部动作按钮被截断**：卡片固定 340pt 宽时 6 个动作按钮被 HStack 压成「本…」「相…」等单字省略号；动作区改用 `FlowRow` 自动换行并让按钮标签保持完整宽度（单行 + 固定理想宽度），流式进度图标移到标题行避免按钮跳动，悬浮位置的下方避让同步留足两行高度。翻译卡六个按钮（本机翻译/相关内容/复制/朗读/进白板/追问）现完整可读可点。
- **Web App 窗口改为系统原生标题栏，去掉自绘双层顶栏**：此前 `.windowStyle(.hiddenTitleBar)` 的红绿灯与自绘返回/前进/刷新/打开浏览器/关闭工具条上下叠成两层；现在应用窗只保留 macOS 原生红绿灯与页面标题（外观对齐 Chrome 安装的 Web App），内容紧贴标题栏。返回/前进/刷新/缩放/关闭继续支持触控板手势与菜单快捷键（⌘[ / ⌘] / ⌘R / ⌘W 等），由应用窗按 key-window 规则接住命令总线。

### Added

- **运营日历冲突预检与批量改期（v0.9.40 P-12，P0 旗舰）**：新增 Foundation-only `PromotionCalendarConflictsCore` 与 `PromotionCalendarConflictService`，只读扫描草稿/已排期/运行手册等 8 类冲突并按严重度排序（最多 200 条），生成有界改期建议；仅经预览与 `confirm:true` 更新草稿的 `plannedFor`/`updatedAt`，不改状态、不发布，冲突未清零整批拒绝。新增 `GET /promotion/calendar/conflicts`、`POST /promotion/calendar/reschedule/preview|apply`、日历冲突徽标/Sheet 与 `promotioncalendarconflicts` 快照；`promotion-calendar-conflicts` E2E。
- **下载库批量重链与失效记录清理（v0.9.40 B-11）**：新增 `DownloadLibraryCore/Service`，从选定文件夹递归扫描（≤4 层、≤3000 文件）匹配缺失的已完成下载，按唯一/多候选/缺失/无效分类，复用大小与哈希基线校验；应用前全量复核并整批更新历史引用，不改/不删下载文件；清理缺失记录需 `confirm:true` 且只删非无痕缺失行。新增 `POST /downloads/library/preview|apply|clear-missing`、下载面板 Repair Sheet 与 `downloadlibrary` 快照；`download-library-repair` E2E。
- **MCP 工具清单快照与变更审查（v0.9.40 A-11）**：新增 `MCPToolInventoryCore/Store/Service`，在 `MCPStore` 成功连接/刷新工具表时记录工具名、schema/描述摘要与注解派生风险（不存原文/密钥），首次建立基线、后续列出新增/移除/schema/描述/风险变化与风险升降方向；`accept` 需 `confirm:true` 且不改变工具启用或审批配置。新增 `GET /mcp/inventory`、`POST /mcp/inventory/accept`、设置页徽标/Sheet 与 `mcptoolinventory` 快照；`mcp-tool-inventory` E2E。
- **DPP 适配包历史差异与回滚预检（v0.9.40 F-11）**：新增 Foundation-only `DPPAdapterHistoryDiffCore` 与只读 `DPPAdapterHistoryDiffService`，比较当前适配器或两份历史快照的 metadata/hosts/pathPrefixes/协议集合/actions/ignore/download 规则并输出风险标记，忽略时间戳且 sourceURL 仅记录是否变化；每分区最多 50 条、总计 200 条并标注截断，不执行/不恢复/不修改任何配置。新增 `GET /dpp/adapters/history/diff`、历史行 Compare 入口/Diff Sheet 与 `dppadapterhistorydiff` 快照；`dpp-adapter-history-diff` E2E。
- **定时任务运行历史导出与保留清理（v0.9.40 W-12）**：新增 `TaskRunArchiveCore/Service`，支持按任务/状态/时间筛选导出 `desire-task-runs/1` JSON（默认仅元数据，可选内容先脱敏并截断到 4000 字符），输出默认拒绝覆盖并要求原子写；清理先预览再 `confirm:true`，只处理终态且已结束的记录并保护每任务最新 N 条及 queued/运行中记录，不改任务定义/调度/预算。新增 `POST /agent/tasks/runs/export|cleanup/preview|cleanup`、运行历史导出/清理 Sheet 与 `taskrunarchive` 快照；`task-run-archive` E2E。
- **VideoPro LUT 体检与缺失 LUT 重链（v0.9.40 V-12）**：新增 `VideoLUTHealthCore/Service`，扫描工程引用 LUT 并分类 ok/missing/unreadable/invalid；选文件夹按完整或去 hash8 前缀逻辑名匹配候选并校验 `.cube`，支持多候选选择；应用前全量校验并导入受管目录，保留各片段其余调色与 LUT intensity，整批一次 commit/undo，绝不改动或删除源 LUT 文件；Clear 需 `confirm:true` 且只清非健康引用。新增 `GET /video/project/luts/health`、`POST /video/project/luts/relink/preview|apply|clear`、调色检查器健康提示/Sheet 与 `videoluthealth` 快照；`video-lut-health` E2E。
- **ImagePro 图像预设库统一迁移包（v0.9.40 I-11）**：新增 Foundation-only `ImagePresetPackCore` 与 `ImagePresetPackService`，以 `desire-image-presets/1` JSON 包统一导出/导入调整、导出、文字与画笔四类预设（≤1MB、名称 1–80 字符、各类与总计上限），仅包含预设字段，不含图片/图层/路径/文本；预览逐项规范化并列出无效原因/重复名/冲突，导入支持 `rename`（默认）/`skip`/`replace`（需 `confirm:true` 且保留现有 ID），`packHash` 防止预览后文件变化，默认不覆盖已有输出且原子写。新增 `POST /image/presets/export|import/preview|import/apply`、Preset Library Sheet 与 `imagepresetpack` 快照；`image-preset-pack` E2E。
- **Office 备份历史清理与历史版本导出（v0.9.40 O-13）**：扩展 `OfficeBackupHistoryCore/Service`，支持单条删除（需 `confirm:true`）、只清无效历史条目（`unzip -t` 判定）与有效历史版本另存新文件；输出必须同扩展名且不能是当前文件、`.bak` 或历史目录内，目录/符号链接/缺父目录拒绝，普通文件默认 `output-exists` 仅 `overwrite:true` 覆盖；后台流式复制到同目录临时文件、回读校验后原子换入，失败清理且不触碰当前文档/`.bak`/历史。新增 `POST /documents/backups/delete|clear-invalid|export`、历史 Sheet 导出/删除/Clear Invalid 按钮与消息；`office-backup-history-manage` E2E。


## [v0.9.39] - 2026-12-18
### Added

- **运营账号身份观测历史与变更审计（v0.9.39 P-11，P0 旗舰）**：新增 Foundation-only `PromotionIdentityHistoryCore` 与 `PromotionIdentityHistoryStore`，每次显式身份核验记录脱敏元数据（binding hash/来源/匹配结果/稳定 ID/changeKind），同账号 300 秒去重并按账号 20 条/全局 200 条裁剪；历史只读展示、不授权、不存 cookie/HTML/密钥，删除账号时清理；新增 `GET /promotion/accounts/identity-history`、`POST /promotion/accounts/identity-history/clear`、账号行历史入口/时间线 Sheet 与 `operationsidentityhistory` 快照；`operations-identity-history` E2E。
- **下载文件重新定位与基线继承（v0.9.39 B-10）**：新增 Foundation-only `DownloadRelinkCore` 与 `DownloadRelinkService`，已完成但缺失的下载可从 Download 面板选择新位置，校验目标存在/非符号链接/大小/有 hash 时流式 SHA-256 与基线，成功后更新 fileURL/filename 并继承基线，失败零修改；新增 `POST /downloads/relink`、`downloadrelink` 快照；`download-relink` E2E。
- **模型服务档案迁移包（v0.9.39 A-10）**：新增 `ModelProfilePortableCore`/`ModelProfilePortableService` 与 `desire-model-profiles/1` 文件格式，导出非内置档案时剥离敏感请求头（Authorization/Cookie/API key 等）且不含 Keychain 密钥；导入先只读预览 schema/大小/冲突，可重命名或跳过，只追加新档案不改活动档案；新增 `POST /ai/profiles/export|import/preview|import/apply`、设置页导入/导出入口与 `modelprofileimport` Sheet/快照；`model-profile-portable` E2E。
- **DPP 适配包更新前快照与回滚（v0.9.39 F-10）**：新增 `DPPAdapterHistoryCore`/`DPPAdapterHistoryStore`，覆盖更新或草稿替换前把旧适配包快照到 `dpp-adapter-history/<name>/<entryID>/{manifest.json,adapter.json}`（最多 8 份，失败 abort 写入），校验 manifest/hash/大小/名称/pin 后可确认回滚；回滚先保存当前版本为 pre-restore 快照，恢复后默认禁用需显式启用，删除适配器清理历史；新增 `GET /dpp/adapters/history`、`POST /dpp/adapters/history/restore`、设置页历史 Sheet/`dppadapterhistory` 快照；`dpp-adapter-history` E2E。
- **待跑队列手动排序与优先级唤醒（v0.9.39 W-11）**：新增 `ResidentQueueOrderCore`，待跑队列支持置顶/上移/下移/置底并重写连续 priority 持久化（仅无 claim 的可取消条目可移动）；`wakeQueueWaiters` 按队列新顺序唤醒等待者，保留已删条目优先与原有取消/暂停/resume 语义；新增 `POST /resident/queue/reorder`、Jobs 队列排序菜单与 `residentqueueorder` 快照；`resident-queue-order` E2E。
- **VideoPro 缺失素材批量重链预检与应用（v0.9.39 V-11）**：新增 `VideoMediaRelinkCore`/`VideoMediaRelinkService` 与 `SourceRef/SourceMedia` Optional `fileSizeBytes` 持久化（旧工程缺键 nil 兼容）；选文件夹递归扫描（≤4 层/≤3000 文件，跳过隐藏与符号链接）按同名+大小+媒体类型/时长/宽高消歧，返回 matched/ambiguous/missing/unreadable 且预览只读；应用前全量校验（源缺失状态/目标类型/大小/冲突）后一次更新 sources 与所有 clip `sourceURL`、保留 source id/顺序/片段效果并支持一次 undo；新增 `POST /video/project/relink/preview|apply`、素材池 `Relink Missing` 按钮/Sheet 与 `videorelink` 快照；`video-project-relink` E2E。
- **ImagePro 备份历史清理与历史版本另存（v0.9.39 I-10）**：扩展 `ImageProjectBackupHistoryCore` 与 `ImageProjectPackageService`，审计 Sheet 显示有效/无效/占用统计，支持确认删除单条历史、清理无效条目（保留有效与当前/.bak）、把有效历史版本复制校验后另存为副本（不覆盖已有输出、不碰当前/.bak）；新增 `POST /image/project/backups/delete|clear-invalid|export`、`imageprojecthistorymanage` 快照；`image-project-history-manage` E2E。
- **办公文档多代保存备份历史与恢复（v0.9.39 O-12）**：新增 `OfficeBackupHistoryCore`/`OfficeBackupHistoryService`，`.docx/.pptx/.xlsx` 全部原位写入点统一经 `beginBackup`/`commitBackup`/`rollbackBackup`，旧 `.bak` 轮换进隐藏 `.<name>.history/backup-<UTC>-<uuid8>/<name>`（保留最近 3 份，`.bak` 始终为上一版），写入失败回滚恢复原 `.bak`/历史；`list` 以 `unzip -t` 校验 `.bak` 与历史并标 invalid，`restore` 需 `confirm=true`、先校验并快照当前、临时副本原子替换、失败回滚、选中条目保留；新增 `POST /documents/backups`、`POST /documents/backups/restore`、docx/pptx/xlsx 查看器 Backup History 入口/Sheet 与 `officebackuphistory` 快照；非支持扩展保持旧 `.bak` 行为；`office-backup-history` E2E。


## [v0.9.38] - 2026-12-18
### Added

- **周报交付包独立只读核验（v0.9.38 P-10，P0 旗舰）**：新增 Foundation-only `PromotionReportPackVerifyCore` 与 `PromotionReportPackVerifyService`，对已导出的 `promotion-report-pack/1` 目录逐字节核验 manifest schema、文件缺失/大小/SHA-256、`report.md` 与 `report.json` 快照一致性及 `PromotionReportArchiveCore.verify(snapshot)`，额外文件仅告警、只读不修复；新增 `POST /promotion/reports/verify-pack`、`Verify Pack…` 入口/结果 Sheet 与 `promotionreportverify` 快照；`promotion-report-pack-verify` E2E。
- **下载文件完整性基线与核验（v0.9.38 B-09）**：`HistoryItem` 新增 Optional `sha256`（`decodeIfPresent` 兼容旧数据），已完成下载可通过 `POST /downloads/verify` 或「Verify File…」用 1MB 流式 SHA-256 与基线字节/哈希比对，输出 verified/sizeOnly/noBaseline/missing/sizeMismatch/digestMismatch/unreadable，只有显式 `recordBaseline=true` 且无 hash 基线时才记录，不改下载文件；新增核验 Sheet 与 `downloadverify` 快照；`download-integrity` E2E。
- **技能目录整树版本快照与恢复（v0.9.38 A-09）**：新增 Foundation-only `SkillTreeHistoryCore`，`SkillHistoryStore` 将技能目录（含 companion 文件）以 `manifest.json` + `files/` 快照保存在 `skill-backups/tree-history/<skill>/<versionID>/`（最多 10 版、同内容去重、200 文件/4MB 单文件/16MB 总量），支持文件级 diff、确认后原子整目录恢复及失败回滚，旧 `.md` 历史保持可读可恢复；新增/扩展 `/skills/versions`、diff/restore 桥端点与 `skillhistory` 快照；`skill-tree-history` E2E，既有 `skill-history` 断言随整树语义更新。
- **Studio 回执脱敏审核包导出（v0.9.38 F-09）**：新增 Foundation-only `DPPStudioReceiptExportCore` 与 `DPPStudioReceiptExportService`，将最近 ≤50 条脱敏回执导出为目标目录下新文件夹 `StudioReceipts-<UTC>/`，含 `receipts.json`（`dpp-studio-receipts-export/1`）、`receipts.md` 与逐文件字节/SHA-256 的 `manifest.json`（`dpp-studio-receipts-pack/1`）；白名单字段构造、绝不包含 fill/select 值、`platformVerified=false`、不覆盖已存在目标；新增 `POST /dpp/studio/executions/export`、导出按钮/Sheet 与 `dppstudioreceiptexport` 快照；`dpp-studio-receipt-export` E2E。
- **待跑队列暂停/恢复与取消等待者（v0.9.38 W-10）**：`ResidentQueueControlCore` 新增启动闸门，`jobs.residentQueuePaused` 偏好持久化暂停状态；暂停只阻止待跑条目出队/接管，不删除条目也不停止运行中作业，恢复唤醒等待者并触发接管；`waitForSlot(queueID:)` 在取消/清空对应条目时立即返回 `queue-cancelled`；新增 `POST /resident/queue/pause`、Jobs 队列区暂停/恢复按钮与 `residentqueuepaused` 快照；`resident-queue-pause` E2E 及队列/任务回归。
- **VideoPro 工程自包含收集包 `.dtlpack`（v0.9.38 V-10）**：新增 Foundation-only `VideoProjectPackCore` 与 `VideoProjectPackService`，收集工程 `sources`、clip `sourceURL` 与非空 `colorGrade.lutPath` 到内容寻址 `files/<sha>.<ext>`，输出 `manifest.json` + `project.dtl` 到新目录 `<name>.dtlpack`；缺失/不可读引用阻断、空间预检、流式 1MB 复制+哈希、临时目录校验后改名且不覆盖源；支持只读校验及打开映射（不改包）；新增 `/video/project/pack|verify|open`、编辑器入口与 `videoprojectpack` 快照；`video-project-pack` E2E。
- **ImagePro `.desimage` 多代备份历史与指定恢复（v0.9.38 I-09）**：保留固定 `.bak` 与 `recover` 语义，新增同父目录隐藏 `.<name>.history/` 轮换最多 3 份旧备份（当前 `.bak` 之外），损坏历史条目标注不崩溃；`POST /image/project/backups` 列出历史，`POST /image/project/recover` 支持 `backupID` + `confirm=true` 先校验再原子恢复并在失败时回滚；审计 Sheet 增加历史列表/恢复入口与 `imageprojecthistory` 快照；`image-project-history` E2E。
- **办公源版本冲突保护覆盖全部原位写入口（v0.9.38 O-11）**：`DocxRevisionPanel`（接受/拒绝修订、添加/回复/删除批注）、`PPTXCropSheet`（裁剪保存）与 `PresentationViewerView`（删除批注）统一接入 `OfficeSourceSnapshot`，写前检测源文件外部变化，冲突弹出 `OfficeSourceConflictSheet` 提供重载/另存副本/取消，不覆盖有效 `.bak`、不改源文件；对应桥端点支持 `expectedSha256` 并在过期时返回 `source-changed`；`office-conflict-coverage` E2E，复用既有 `officeconflict` 快照。









## [v0.9.37] - 2026-12-18
### Changed

- **应用内更新签名身份过渡策略（v0.9.37）**：新增 Foundation-only `UpdateSigningPolicyCore`，`UpdateChecker` 验签改为按身份策略判定——同叶子证书保持可用、Apple Team 证书续期按相同 Team ID 接受、旧自签包（固定叶子指纹）可升级到绑定 Team `F8JZTX6J52` 的 Apple 签名更新、Apple 版保留回滚到旧自签备份的路径，其余仍拒绝 `updated app was signed by a different identity`。这是从自签 `Desire Local Signing` 迁移到 Apple 签发证书的桥梁：macOS Keychain partition 校验对无 Team ID 应用按每次构建变化的 cdhash 授权，导致更新后仍反复要求输入钥匙串密码；旧已装版本先通过自签的 v0.9.37 过渡版，再切 Apple 签名后不再每次更新弹授权。新增 harness 用例（8559/0）；`docs/SIGNING.md` 补充真实根因与迁移步骤。

### Fixed

- **WebKit 下载进行中误显示“已暂停”（v0.9.37 修复）**：`DownloadRecoveryCore` 未把只有 `resumeAction` 的活动 WebKit 下载（不进入 URLSession `activeTasks`/Rust 字典）视为在跑，导致文件正常下载时面板显示“已暂停 — 无续传断点；恢复将从头开始”且进度条误用强调色；现只要存在活动 `resumeAction` 或 `hasActiveTask` 即归为 `transferring`，暂停/恢复真实断点判定不变。新增 harness 用例与 `download-tab-switch` E2E 断言；下载相关定向回归全过。
- **标签很多时新开的标签不在可见范围（v0.9.37 修复）**：顶部标签栏水平 `ScrollView` 此前不会跟随选中项滚动；新增选中标签可见性跟踪（pill 位置/视口宽度偏好），仅当选中 pill 越出可视区时滚到空白边距内的居中位置，新开标签、切换标签及恢复标签都会自动进入视野；垂直标签栏（完整 `List` 与窄窗图标列）同样跟随选中项滚动。Debug 构建通过。


### Added

- **运营周报冻结与可交付证据包（v0.9.37 P-09，P0 旗舰）**：新增 Foundation-only `PromotionReportArchiveCore` 与 `PromotionReportArchiveService`，按 1–90 天周期冻结本机不可变周报快照（Markdown 与内容 SHA-256、摘要、指标口径覆盖行），落盘后回读校验；导出生成 `report.md`、`report.json`、`manifest.json`（逐文件字节/SHA-256）于临时目录校验后原子移入，拒绝覆盖已有目标；新增 `POST /promotion/reports/freeze`、`GET /promotion/reports`、`GET /promotion/reports/detail`、`POST /promotion/reports/export`、`POST /promotion/reports/delete`，运营页入口/Sheet 与 `promotionreportsnapshot` 快照；`promotion-report-snapshot` E2E。
- **竞品变化历史时间线（v0.9.37 P-08，P1）**：新增 `CompetitorHistoryCore`/本地历史存储（`.bak` + 损坏回退），每次竞品检查记录 baseline/unchanged/changed 及哈希、总行数、受限摘录（≤40 条/≤20 行/≤160 字符/≤6000 字节），旧 `last*` 字段只迁移为 legacy 记录不伪造哈希或摘录；URL 修改清空旧快照使下次回到 baseline；来源删除同时清除历史；新增 `POST /promotion/competitor/check`、`GET /promotion/competitor/history`、历史 Sheet 与 `competitorhistory` 快照；`promotion-competitor-history` E2E。
- **扩展可选权限显式授予/撤销（v0.9.37 B-08，P1）**：`ExtensionCapabilityCore` 增加 optional 状态/授予/撤销规则与运行时闸门；`Plugin` 新增 Optional `grantedOptionalPermissions`（手写 `decodeIfPresent` 兼容旧数据）；插件更新/安装按新声明取交集保留授权；权限页与桥支持显式 Grant/Revoke（未声明/不支持/host 模式/必选重复原子拒绝），未授予时 background RPC 返回 `permission-optional-not-granted`、撤销即时生效，legacy 包保持兼容；新增 `POST /extensions/optional-permissions`、`/extensions/capabilities/check` 接受 `grantedPermissions`、`/plugins` 摘要与 `extensionoptionalpermissions` 快照；`extension-optional-permissions` E2E。
- **技能包导入预检与原子替换（v0.9.37 A-08，P1）**：新增 `SkillPackageAuditCore`/`SkillPackageImportService`，导入前只读预览 zip/`.skill`/目录/单个 `.md`，拒绝路径穿越、绝对路径、符号链接、重复/多技能根、超 200 文件/4MB 单文件/16MB 总量，输出文件名/大小/契约诊断/风险与警告；同名替换需 `confirmReplace` 并先完整备份旧技能（manifest + 文件哈希，保留最近 1 份），staging 校验后原子 swap，失败回滚；`restore-last` 可恢复旧技能；新增 `/skills/import/preview`、`/skills/import/restore-last`、扩展 `/skills/import` 参数、预览 Sheet 与 `skillimportpreview` 快照；`skill-import-preflight` E2E。
- **Studio 本地执行回执历史（v0.9.37 F-08，P1）**：新增 `DPPStudioReceiptHistoryCore`/`DPPStudioReceiptHistoryStore`，记录最近 50 条本地执行回执（已知票据的成功、阻断、失败与 `ticket-consumed`），URL 去 userinfo/query/fragment，步骤只存 selector/状态/码且永不保存 fill/select 值，`platformVerified` 恒为 false；未知 ticket 不落历史；本地 `dpp/studio-receipts.json` 原子写 + `.bak`，损坏回退空列表并给 `loadWarning`；新增 `GET /dpp/studio/executions`、`POST /dpp/studio/executions/clear`（确认）、`receiptID`/`stored` 响应字段、历史 Sheet 与 `dppstudioreceipts` 快照；`dpp-studio-receipt-history` E2E。
- **待跑队列可见、可取消与满队列显式拒绝（v0.9.37 W-09，P1）**：`ResidentQueueStore` 改为 `ObservableObject` 并发布 `entries`；新增 `ResidentQueueControlCore`，取消排队条目时 running 拒绝 `entry-running`、活跃异主 claim 拒绝 `claim-active`、过期/跨 boot claim 允许清理；`clear` 只清理可取消条目并报告跳过数；满 50 条时新入队返回 `queue-full` 不再静默挤出最旧条目（后台 runner 显式失败）；新增 `GET /resident/queue`、`POST /resident/queue/cancel`、Jobs 面板待跑队列区与 `residentqueue` 快照；`resident-queue-control` E2E。
- **渠道交付包只读完整性校验（v0.9.37 V-09，P1）**：新增 `VideoDeliveryVerifyCore`/`VideoDeliveryVerifyService`，校验导出目录 manifest schema/状态、相对路径越界与符号链接、文件缺失/字节数/流式 SHA-256（`deep=false` 仅查存在与字节），报告按问题码与文件列出且不写包；兼容无 sidecars 旧 manifest，`projectChangedDuringRun` 仅告警；新增 `POST /video/channel-export/verify`、交付 Sheet 入口与 `videochannelverify` 快照；`video-delivery-verify` E2E。
- **ImagePro `.desimage` 原子保存与备份恢复（v0.9.37 I-08，P1）**：新增 `ImageProjectSaveCore`/`ImageProjectPackageService`，保存先写临时工程包并回读校验全部文件，旧目标保留为 `.bak` 后原子替换、失败回滚，目标符号链接拒绝；新增显式 `recover`（`confirm` 必需，目标有效返回 clean 不覆盖；损坏目标改名为 `.corrupt-*` 后从有效 `.bak` 恢复；保留不自动清理）；审计响应暴露 `backupAvailable`/`backupValid`，审计 Sheet 提供恢复入口；新增 `POST /image/project/recover` 与 `imageprojectsave` 快照；`image-project-save` E2E。
- **PDF 打开前只读兼容预检（v0.9.37 O-10，P1）**：新增 `PDFPreflightCore`/`PDFPreflightService`，只读汇总加密/锁定、签名域、表单字段类型计数、批注类型计数、文本层（文本/部分/无文本）、附件是否可判定与大纲，给出 `editLevel` 和与既有 PDF 表单/OCR/安全拒绝条件一致的逐动作风险矩阵；不返回正文/字段值/附件名、不改源文件，超 300 页/批注/字段标记 `scanLimited`；新增 `POST /documents/pdf/preflight`、PDF 工具栏 Compatibility… Sheet 与 `pdfpreflight` 快照；`pdf-preflight` E2E；更新 `docs/OFFICE-SUPPORT.md`。










## [v0.9.36] - 2026-12-18
### Added

- **运营指标口径与覆盖（v0.9.36 P-07，P0 旗舰）**：`PromotionPost.MetricProvenance` 可选字段（来源/标签/观测时间/窗口/备注）与 `MetricProvenanceCore`：nil 显示缺失不冒充 0，跨来源/窗口/时间倒序不可比并给稳定 reason；指标编辑/CSV 导入支持来源、观测时间、窗口与备注列（坏行整行跳过并统计）；新增 `/promotion/metrics/import`、`/promotion/metrics/coverage`，报告/平台统计/实验可比性显式暴露来源/窗口/缺失样本，新增 `metricprovenance` 快照；`promotion-metrics-provenance` E2E。
- **扩展能力契约与运行时权限闸门（v0.9.36 B-06，P1）**：新增 `ExtensionCapabilityCore` 单一能力矩阵与 `assess`/`gate`；安装前评估、插件摘要与权限页显示支持/运行时强制/不支持/可选未授予/legacy；新建包未声明敏感命名空间、仅可选未授予、站点范围越界与不支持权限在 background RPC 返回结构化错误（`permission-not-declared` 等），旧包 `permissions=nil` 保持 legacy 兼容并标记；新增 `/extensions/capabilities`、`/extensions/capabilities/check` 与 `extensioncapabilities` 快照；`extension-capability` E2E。
- **技能契约体检（v0.9.36 A-06，P1）**：新增只读 `SkillContractCore`/`SkillContractService`，诊断未声明占位符、未使用/缺默认 var、未知/重复工具、缺失附属文件、触发短语冲突、风险模式与超长正文；不返回正文、不写文件、不调用模型；`useSkill` 加载时附加 `Contract warnings` 提示但保持可加载；技能卡片/Sheet 与 `/skills/contracts`、`skillcontracts` 快照；`skill-contract` E2E。
- **DPP Studio 受控本地执行（v0.9.36 F-07，F-05 第二阶段）**：新增 `DPPStudioExecutionCore`/`DPPStudioExecutionService`，仅允许 `effects=local` 且非 danger 的静态 `fill/select/click` 白名单（拒绝风险 click、navigate/open/mcp/upload/pressKey 与模板值）；`prepare` 只读校验目标与计划，`approve` 需 `confirm=true` + 当前 `planHash` 生成一次性 120s 内存票据，`execute` 复核 host/URL/hash/目标后执行、目标变化/失败也消费票据不可重放；回执不含值并写 page ledger/lastDPPAction；新增 `/dpp/studio/action-prepare|approve|execute`、Sheet 与 `dppstudioexecution` 快照；`dpp-studio-execution` E2E。
- **待跑队列跨进程接管（v0.9.36 W-04，P1）**：新增 `ResidentQueueTakeoverCore` 与条目级 `O_EXCL` claim（ownerPID/bootID/token/state/heartbeat/expiry）；同 owner 续约、异主未过期 busy、过期或 boot 变化才 takeover、`running` 永不自动接管；`ResidentQueueStore` 写 claim 文件/`.bak` 持久化，`ResidentJobCoordinator` 先 claim+markRunning，仅 runner 已持久化 job spec（`outcome.jobID != nil`）才移除队列条目并 complete，否则释放保留 queued；新增 DEBUG `/resident/queue/debug`；`resident-queue-takeover` E2E。
- **渠道交付伴随文件（v0.9.36 V-08，P1）**：`channelExport` 支持 `subtitles`（srt/vtt/ass、all/bilingual）与 `chapters`，在导出的 `sidecars/` 生成并由 `exportSubtitles`/`exportChapters` 回读校验字幕 cue 数与章节行，记录 `SidecarRecord` 状态/计数/哈希/字节数；旧 manifest 缺 `sidecars` 仍解码；无字幕/无标记 skipped 不阻断，非法选项拒绝；Sheet 增加选项/结果行，`videochannelexport` 快照含伴随文件；`video-delivery-sidecars` E2E。
- **`.desimage` 工程预检与链接源收集（v0.9.36 I-07，P1）**：新增 `ImageProjectAuditCore`/`ImageProjectAuditService` 只读 audit（manifest 版本/缺层/缺蒙版/活动层/链接源缺失/变更/不可读/legacy/单对象 50MB 与整包 500MB 限制）与 collect（仅写新工程包、源工程/源文件保持不变、changed 需 `acceptChanged=true`、写入后独立回读无 linked 源）；`/image/project/audit|collect`、ImagePro 菜单 Project Health Sheet 与 `imageprojecthealth` 快照；`image-project-collect` E2E。
- **办公文件打开前兼容预检（v0.9.36 O-09，P1）**：新增 `OfficePreflightCore`/`OfficePreflightService`，只读扫描 docx/pptx/xlsx ZIP 部件与关键 XML，列出宏/嵌入对象/外链/修订/内容控件/域/文本框/现代与旧注释/图表/SmartArt/共享公式/透视表/数据验证/条件格式/合并/冻结窗格等特性、编辑级别与诊断；不返回正文、不写文件；坏包/旧格式/非法类型/超限给稳定错误码；docx/pptx/xlsx 查看器入口与 `/documents/preflight`、`officepreflight` 快照；`office-preflight` E2E。

## [v0.9.35] - 2026-12-17
### Fixed

- 修复发布回执等待期间停用、解绑或删除账号后，旧上下文仍可能被记为已验证的问题。提交后回读和未知态协调均在网络等待前后复核账号绑定；撤销后的结果保留未知态、对象引用和账本，不误标已发布，也不自动重发。

### Changed

- 账号会话配置增加三步接入引导，未保存或过期配置不能打开/核验旧绑定；登录时选中专用标签页并关闭管理面板。相同配置重复保存保留绑定和审阅，核验失败明确返回失败结果。

### Added

- **运营账号会话与发布预演**：账号可绑定本机专用浏览器容器，发布准备必须显式选择账号，验证同源及可见登录身份后优先读取 DPP `opsComposer` 声明填充并回读草稿；身份不符、字段缺失/歧义或回读不一致拒绝成功，不点击发布也不标记已发布。新增账号会话配置页、`promotionAccountSession` 工具（list/open/prepare，不允许模型修改身份规则）及账号会话桥；配置不含密码/Cookie、不跨设备同步容器ID。
- **运营发布闭环基础（Discourse）**：本地用户可审阅冻结的账号/站点/正文/分类后明确批准新主题提交；提交前带备份落盘与跨进程文件锁，复用Jobs与副作用账本，独立核对帖子及匿名主题后才记已发布；断线/回执不符/重启进入结果未知，支持只读核对而不盲重发。AI只能生成审阅计划，测试审批桥仅允许封闭loopback；真实平台兼容性尚需分别验证。
- 运营Agent支持按账号查询发布审阅状态和只读核对未知回执，返回结构化证据与绑定状态；新增真实Agent执行链夹具验证，模型不能通过运营工具自行批准发布或修改身份绑定。
- 运营账号新增只读身份核验入口，使用专用浏览会话核对可见身份；Discourse进一步交叉核对会话用户名与平台用户ID，并显示观测来源和时间。改绑、接口失效或身份不符会拒绝成功，不将历史观测作为发布授权。
- 运营页新增统一账号管理面板，支持搜索筛选、资料新建编辑、启停、隔离会话配置、身份核验、解绑和确认删除；编辑保留指标历史并防止过期覆盖，停用使旧发布审阅失效，Cookie与发布回执按生命周期规则保留。
- 运营草稿预演支持启用DPP显式选择CodeMirror 5和仅正文内容，提供掘金、知乎、V2EX五种对象的待现场核验模板；新增真实CM5与富文本/表单夹具验证。异步回读识别编辑器改值与目标替换，并阻止把CM5/CM6/Monaco内部输入框误判为正文填写成功。
- **运营账号执行上下文（v0.9.35 A-07，P1）**：新增 `AccountExecutionContextCore`/`AccountExecutionContextService`，提及扫描、账号健康、竞品与回复准备统一走显式账号隔离容器或 ephemeral 非持久 WebView；缺失/停用/解绑/改绑/跨源/访客窗 fail-closed，不回落默认 store；`/promotion/accounts/sessions`、工具回执带上下文模式与收据（无 Cookie/容器 UUID）；公共提及源支持 query/accountID 配置；`promotion-account-context` 26/26。
- **运营内容就绪预检与来源证据（v0.9.35 P-06，P0 旗舰）**：新增 `PromotionContentReadinessCore` 与只读 `/promotion/readiness`，按渠道硬上限/空字段/占位符/承诺词/版本/链接/重复题/证据/素材维度给出确定性 blocker/warning/fingerprint；`PromotionPost.evidenceRefs` 可选持久化；Prepare 面板显示就绪摘要并阻止 blocker 继续准备，草稿行提供 Check Readiness 只读页面与 `promotionreadiness` 快照；`promotionPreflight` 工具返回结构化诊断；`promotion-readiness` 26/26。
- **页面图片→运营战役素材与来源清单（v0.9.35 B-07，P1）**：新增 `CampaignAssetCatalogCore`/`CampaignAssetService`，右键图片动态 Add to Campaign 子菜单经既有取图路径本地复制原图、生成渠道变体、写 `CampaignAssets/<campaignID>/manifest.json`（写前 `.bak`）并追加不覆盖旧 `assets`；记录来源 URL/页面/时间/哈希/尺寸，重复素材去重；损坏 manifest 报错保留且 legacy assets 只读可见；新增 `/promotion/campaign/assets`、`/promotion/campaign/asset`、Campaign Assets 只读 sheet 与 `campaignassets` 快照；`browser-campaign-capture` 24/24。
- **互动上下文与回复证据闭环（v0.9.35 P-03，P0/P1）**：`PromotionInteraction` 新增 Optional 锚点与 `replyEvidence`（旧 JSON 兼容）；新增 `InteractionEvidenceCore`（搜索片段不冒充 thread-bound、缺作者/线程/账号/错账号/已回复/上下文过期 blocker、platformObjectID 优先去重）；提及扫描记录 search-snippet 来源与空作者；回复助手要求显式账号与唯一可见目标（DPP opsReply/fallback 只填不发，歧义/缺失/错账号拒绝）；填充证据 dpp-fill/fallback-fill 与手动/Agent 标记永不标平台核验；回复台展示上下文阻塞与证据，`/promotion/interaction/reply` 支持 fill/evidence 校验，`promotionreply` 快照；`promotion-interaction-evidence` 32/32。
- **DPP Studio 动作计划与受控试跑（v0.9.35 F-05 第一阶段，P1）**：新增 `DPPStudioActionPlanCore`/`DPPStudioTrialService`，按 effects/danger 分类展示计划与审批要求；仅 `effects=local` 且全部为静态 `fill` 的动作可在 Studio 本地试填，先校验唯一可见目标再一次填充，绝不点击/提交/导航/写存储；outbound/persist/danger/unknown 只给计划与“需要 pageAction 审批”，返回不含参数值的 receipt；新增 `/dpp/studio/action-plan`、`/dpp/studio/action-trial`、Studio 计划区与 `dppstudiotrial` 快照；`dpp-studio-trial` 26/26。
- **每日运营循环确定性编排（v0.9.35 W-08，P1）**：新增 `OperationsRunCore`，按 dayKey 编排提及扫描（需配置 query，缺失跳过）/竞品检查/归因摘要/待办汇总，逐步记录状态/码/计数并原子落盘 `operations/loop-state.json`（`.bak`，不存页面文本）；同 dayKey 已完成步骤默认跳过，force 可重跑且下游幂等去重；部分失败不阻塞，通知每 run 至多一次且同日无新变化不重复；`/promotion/loop`、`/promotion/loop/run`、`/promotion/competitor/source`、builtin `operationsLoop` 调度与 `operationsloop` 快照；`operations-loop` E2E。
- **VideoPro 渠道多画幅导出包（v0.9.35 V-07，P1）**：新增 `VideoChannelExportCore`/`VideoChannelExportService` 与 `/video/edit action=channelExport`，按内置默认映射顺序导出横屏/竖屏/可选 1:1 画布与封面帧（15%/50%/85% 或指定时间，短边高度可覆盖），逐项复用现有导出回读校验并落 manifest（哈希/字节数/尺寸/时长/状态/封面，成功失败取消均写且写前 `.bak`）；拒绝覆盖已有输出；新增 Channel Export Pack 菜单/Sheet 与 `videochannelexport` 快照；`video-channel-export` 17/17。
- **ImagePro 大图内存预算估算与护栏解释（v0.9.35 I-04，P2）**：新增 `ImageMemoryBudgetCore`，按 8/16bit、层数、蒙版、选集、撤销步数、显示合成与导出缓冲输出 min–expected–max 区间与假设，位深未知标低置信；100MP/250MP 护栏阈值与旧 estimate 兼容不变；`/image/memory-estimate` 只读估算，`/image/state` 增补 `memoryBudget`，`/image/large/pending` 附 range/assumptions；`image-memory-budget` 17/17。
- **打印分页核心与 PDF 块边界（v0.9.35 O-08，P1）**：新增 `PrintPaginationCore`，Markdown→PDF 与白板 PDF 尝试按 DOM 块/表格行/卡片边界分页并保持 A4，超高 pre/卡允许拆分记录 `splitCount/splitIDs`，段落/表格行不跨页；坐标不可用/空内容/超 2000 原子/合成失败明确退回几何切片并标 `pagination=geometric-fallback` + warning；`/diag/office-markdown`、`/whiteboard/export` 返回分页字段；`office-pagination` 13/13；更新 `docs/OFFICE-SUPPORT.md`。



## [v0.9.34] - 2026-12-17
### Fixed

- **内置 `desire://` 页面不再触发系统打开安装版（v0.9.34 修复）**：`Tab.init` 曾在 SwiftUI 挂载前把 `desire://tools/videoEditor` 交给 `WKWebView.load`，在 `navigationDelegate` 为空时被 WebKit 当作外部 scheme 交给 LaunchServices，按默认 handler 拉起 `/Applications/Desire.app` 并打开 VideoPro（跑 video-* 测试时复现）。新增 `InternalURLPolicy` 守卫 Tab 初始化与会话恢复，`TabManager.addTab` 统一将内置 URL 路由到 `InternalPages`，WebView 导航/弹窗策略遇到 `desire://` 取消并回调宿主机内页，移除重复 open；harness 8254/0。

### Added

- **同步失败分类、下一步与逐域重试（v0.9.34 B-05，P1）**：新增 `SyncFailureCore`（离线/超时/鉴权/限流/服务端暂态/拒绝/schema/解密/服务端版本过新/冲突等失败类型与 retry/sign-in/reauthorize/update-server/resolve-conflict 等下一步及重试适用性）并接入 `SyncAPIError` 结构化错误、`Retry-After` 与 `SyncStore.performSync/retry(domain:)`；`/sync/status` 逐域带 `failure`、`failureCount` 与冲突失败原因，新增 `/sync/retry`；设置同步失败区、逐域重试按钮、`SyncHealth` 与 `syncfailures` 快照；`sync-failure-nextstep` 19/19。
- **上下文压缩记录与按预算恢复（v0.9.34 A-03，P1）**：新增 `CompactionContinuityCore`、`Conversation.lastCompaction`/`compactedUsage`（Optional + 手写 Codable）；压缩记录保留条数/丢弃数/预算/摘要来源，归档恢复预览按预算给 fit/partial/over 计划与省略数量、超预算需显式确认、全恢复移除压缩摘要备注；`/agent/context`、`/agent/archive` preview、`/agent/archive/restore`、Archive Sheet 预览/勾选/确认、Context 弹层摘要与 `contextcompaction`/`archiverestore` 快照；`context-continuity` 24/24。
- **成本三态、预算不确定态与归档用量账本（v0.9.34 A-04，P1）**：新增 `UsageLedgerCore` 与 `Conversation.compactedUsage`，压缩/恢复/清空归档时移动/扣回/保留已发生用量不双计，`UsageStats` 与 `AgentUsage` 纳入账本；成本呈现区分 known/partial/unknown、`knownUSD`/未定价 token/调用/模型与价格来源，未启用预算明确告警；成本分解与 `/agent/cost-breakdown` 单独展示 `archived` 组；`/agent/context`、`/agent/messages`、`/agent/stats` 增补成本字段。
- **DPP Studio 只读校验与目标可见预览（v0.9.34 F-04，P1）**：新增 `DPPStudioValidationCore`（结构化诊断、ops 映射、选择器提取、目标状态/矩形/指纹）与 `DPPStudioPreviewService`（活动标签顶层只读查询、默认零 DOM/事件/滚动/存储写、仅显式 highlight 临时描边与滚动、上限与 host/path 匹配）；新增 `/dpp/studio/validate`、`/dpp/studio/preview`；Studio 接入诊断/预览/拾取/Highlight，`verifiedAt` 只在显式验证且与预览指纹匹配后保存；`dppstudiovalidation`/`dppstudiopreview` 快照；`dpp-studio-preview` 22/22。
- **研究简报证据、时间与写后回读（v0.9.34 W-05，P1）**：新增 `ResearchEvidenceCore`（论断引用状态、引用失效/不可读来源/无引用、未核验引文、机械证据附录与 URL 归一化，明确不做语义蕴含裁判）；来源记录失败类型、重定向请求 URL、发布/更新原串分开与真实抓取时间标记，搜索失败/候选跳过/重复页计数与内容回读校验（失败标 `readback-failed`）；BriefsPage 显示证据摘要、引文/来源状态、时间与请求→最终地址，新增 `researchbriefevidence` 快照；`research-evidence` 13/13。
- **VideoPro 导出等价对照证据（v0.9.34 V-01，P1）**：新增 `VideoParityCore`/`VideoParityService`，对最近成功导出或显式目标按导出等价合成抽帧比较 RGBA 帧差并对照混音/导出音频响度，阈值/非法参数/缺失输出/工程改动后 `stale-export` 均给稳定错误码；`/video/edit action=parity`、导出状态 `canParity/lastParity`、`VideoParitySheet` 与 `videoparity` 快照；`exportRaw` 统一走 `composed(for:)` 对齐整轨响度目标；真实音频夹具 `video-parity` 17/17。
- **ImagePro 对象保持矩阵、裁切对齐与缩放导出修复（v0.9.34 I-03，P1）**：新增 `ImageGeometryTransformCore` 与保持矩阵；破坏式裁切/拉直同时裁位图与栅格蒙版、平移文字/形状绝对坐标并重映射路径轮廓与归一化矢量蒙版；缩放导出按 crop 后源尺寸计算；`LayerRecord` 补解 `vectorMask` 与 `psdAdjustment` 旧字段，桥 `state` 暴露逐层 `objectPreservation`/`preservationMatrix`，新增 `imageobjectmatrix` 快照；`image-object-preservation` 21/21。
- **Markdown/白板产物保持、回读与多格式导入导出（v0.9.34 O-06，P1）**：新增 `MarkdownTableCore`/`MarkdownExportCore`/`MarkdownHTMLCore` 统一表格转义/空单元/对齐、行内代码保护与围栏规则；Markdown 导出显式源类型与 baseURL，本地相对图片内嵌 data URI（超限/缺失/越界给 warning），HTML 直写 prepared HTML，PDF 加打印样式/字体图片等待，DOCX/RTF 走 textutil 并明确降级 warning；白板 Agent `insert` 真插入不替换整板，HTML/Markdown/PDF/PPTX 共享表格解析与标题去重，PDF 暴露渲染错误与 12k 截断告警；新增 `WhiteboardImportCore` 统一本地/Gallery/桥 `.board` 导入（保留评论/schema/块 UUID，append 跳过原因报告），桥 `POST /whiteboard action=import`，`/whiteboard/export` 扩展 html/markdown/pdf/board 并支持评论，面板新增 Include Comments 开关；`office-preservation` 18/18；更新 `docs/OFFICE-SUPPORT.md`。


## [v0.9.33] - 2026-12-17
### Added

- **恢复会话的标签生命周期可见（v0.9.33 B-01，P1）**：新增 Foundation-only `TabLifecycleCore` 把现有只读属性投影为 `active/activeLoading/backgroundLoaded/backgroundLoading/waitingActivation/waitingNewTab/crashed`，`GET /tabs/lifecycle` 返回计数守恒的报告；`TabOverviewView` 胶囊、Window 菜单「Tab Lifecycle…」与 `TabLifecycleSheet` 可查看并激活等待中的标签。全程只读非创建属性，不触发懒建 WebView，不改恢复/挂起策略；`tab-lifecycle` 19/19。
- **记忆来源、档案与显式范围纠正（v0.9.33 A-02，P1）**：`MemoryFact` 新增 Optional `origin`（user/conversation/agent-tool/feedback/import/unknown）与 `sourceConversationID`，旧 `source` 标题快照保留；记忆面板显示当前档案/作用域/来源/激活说明并可打开来源会话，摘要列表按当前档案过滤；`MemoryScopeCorrectionSheet` 与 `POST /memory/facts/scope` 只接受 global 或当前站点 host，二次确认、拒绝未变/非法，不自动升 global、不迁移档案；`GET /memory` 增 provenance 与 `summaryRefs` 并保留旧字段；`memory-provenance` 14/14，记忆档案/站点遗忘回归通过。
- **DPP 适配器健康原因与恢复指引（v0.9.33 F-03，P1）**：新增 `DPPAdapterHealthCore` 区分 `site-layout/login-required/page-error/legacy-unknown`，只有真实站点结构失配（`site-layout`）计入 3/8 自动停用；登录墙与执行错误记录原因、分类计数与指引但不误停用；`DPPAdapterStore.Health` 新增 Optional 原因字段兼容旧数据，`/dpp/adapters` 增 `healthReason/lastFailureKind/consecutiveFailures/guidance/failureKinds/autoDisabledAt`，设置健康徽标与恢复说明；`dpp-adapter-health` 13/13，`dpp-recovery` 9/9。
- **运行关联 Trace（v0.9.33 W-03，P0 旗舰）**：`RunRecord/JobRecord/JobChainRun/WorkflowRunRecord` 新增 Optional `traceID`（旧记录 nil 兼容）；定时触发、命令/链模板、链步骤、后台 Agent、工作流与重试传播共享 traceID；新增只读 `RunTraceCore/RunTraceService/RunTraceSheet` 与 `GET /trace?runID|jobID|chainID|workflowRunID`，按共享 traceID 与显式边（`started/step-N/awaiting-approval/needs-confirmation/produced/retry-of`）串起触发、链/工作流、作业、审批、未知恢复与产物；缺引用生成 missing 节点，上限 64 节点标 truncated，旧 nil 回退根与显式边，不猜标题/时间/会话，不返回提示词/上下文/输出/回执/日志/参数；Job 详情、任务历史与工作流历史三入口；`/jobs`、`/jobs/chains`、`/agent/tasks/runs`、`/workflow/runs` 行带 traceID；`run-trace` 27/27，`runtrace` 快照。
- **VideoPro 导出诊断、回读验证与局部重试（v0.9.33 V-04，P1）**：新增 `VideoExportDiagnosisCore/VideoExportVerification/VideoExportAttempt` 统一尝试管线：预检空时间线/缺失源/目标冲突（不覆盖既有文件）→目标目录内临时尝试文件→`AVURLAsset` 回读校验（可读/时长容差/视频/音轨/已知尺寸）→校验通过原子移入目标，失败/取消只清理本次临时文件；直接导出与队列共用，错误映射稳定 `code/stage/guidance/retryable`；`VideoExportFailureView` 在导出失败行显示原因/阶段/指引与 Retry；`exportReport` 与结构化 `exportQueue` 进入 `/video/state`/`/videopro/diag`（保留旧 `queue`/`export` 字段），`exportqueue op=retry` 只对 failed 且保留负载的项创建新 job（retryOf/复制 traceID、done 段不重跑）；DEBUG `POST /diag/video-export/hold` 门闩；`video-export-diagnosis` 19/19，`videoexportfailure` 快照。
- **ImagePro 批量修图 manifest、取消与失败项补跑（v0.9.33 I-05，P1）**：新增 `ImageBatchEditManifestCore` 与 `ImageBatchEditStore` 逐项 manifest（`Edited/manifest.json`，覆盖前 `.bak`；相对路径/状态/错误码/attempts；不存像素）；每项写后独立解码回读尺寸/格式与抠图 PNG alpha，失败删除本次输出；源文件只读，已完成输出保留；取消走 `JobControl.cancel` 分派并在文件边界协作停止，剩余 pending 记 cancelled；`POST /image/batch-edit/retry` 只补 failed（新 job retryOf/复制 traceID、复用 manifest operation、done 不重跑），`GET /image/batch-edit/manifest` 只读摘要；Job 详情摘要/Retry 与 `imagebatchdetail` 快照；DEBUG hold（含 `next` 预挂）用于确定性取消；`image-batch-retry` 20/20。
- **Office 批量转换 manifest、取消与失败项补跑（v0.9.33 W-06，P1）**：新增 `OfficeBatchManifestCore` 与 `OfficeBatchStore` 逐项 manifest（`Converted*/manifest.json`，覆盖前 `.bak`；相对路径/状态/错误码/attempts；源文件只读、不改名）；转换失败清理本次新建半成品，成功输出保留；取消走 `JobControl.cancel` 分派、当前项完成后保留成果、剩余 pending 记 cancelled；`POST /office/batch/retry` 只补 failed（新 job retryOf/复制 traceID、复用 format/recursive、已完成文件不重跑），`GET /office/batch/manifest` 只读摘要；Job 详情摘要/Retry 与 `officebatchdetail` 快照；DEBUG hold 支持 `next`；`office-batch-retry` 18/18。

## [v0.9.32] - 2026-12-17
### Added

- **VideoPro 预览取消生命周期与旧结果防覆盖（v0.9.32 V-02，P0 旗舰）**：新增 `VideoPreviewLifecycleCore` 票据/代次/丢弃原因与计数守恒；`VideoEditorStore.rebuildPreview` 在每个 await 后校验取消/取代/旧快照，最终在同一主 actor 同步临界区提交（写入诊断字段、替换 item、seek），`lastPreviewSources` 只在应用时更新，deinit 释放未完成票据；`isPreviewBuilding` 驱动「Updating preview…」徽标（AX `video.preview.updating`）；`/video/state` 与 `/video/edit action=state` 增 `previewLifecycle`，`/videopro/diag` 同源；DEBUG 自动化 `POST /video/preview/hold` 门闩与 `videopreviewbusy` 快照；`video-preview-lifecycle` 16/16，video-audio-fx/video-lut-export/video-mix-snapshots 回归通过。
- **DOCX/PPTX 源文件版本冲突保护（v0.9.32 O-03，P0）**：新增 `OfficeSourceVersionCore`（size/mtime/SHA-256 Stamp、摘要变化分类、固定变化原因与 64 hex 归一化）与流式哈希 IO；`OfficeSourceSnapshot` 打开时保留临时原文件快照；`OfficeSourceConflictSheet`（Reload from Disk / Save Copy / Cancel，AX ids）接入 DOCX 段落/表格编辑器、PPTX 文字编辑器与 PPTX 批注 Sheet；桥 `/documents/docx/edit|paragraph-ops|table/edit|format|revisions|comment*`、`/presentation/tables/edit`、`/documents/pptx/comments|crop-image` 接受可选 `expectedSha256`，冲突返回 `source-changed`/`source-missing`/`source-unreadable` 且源与旧 `.bak` 不变，成功返回写后 `sourceSha256`；合法格式非法/anchor 冲突拒绝零写；离屏快照 `officeconflict`；`office-source-conflict` 17/17，DOCX/PPTX 五套回归通过。
- **PDF 涂黑结果自动验证与报告（v0.9.32 O-04，P1）**：新增 `PDFRedactionVerifyCore`（阈值/问题码/报告）与 `PDFRedactionVerifier`（独立 PDFKit 回读页数/边界/文本/批注，对涂黑页 144 DPI 采样暗覆盖与平均亮度），修正栅格化页尺寸为原页点数（2x 位图缩放）；`PDFSecurity` 导出后验证，失败删除本次输出且源不变并返回 `redaction-unverified`；`PDFRedactionReportSheet`（成功/失败、AX ids）接入 PDF 查看器；`/pdf/redact` 返回 `verification`，新增只读 `POST /pdf/redaction/verify` 与 `pdfredactionreport`/`pdfredactionreportfailed` 快照；`pdf-redaction-verify` 16/16，pdf-security/pdf-form-flatten/pdf-export-pages 回归通过。
- **PSD/OpenRaster 导出降级摘要（v0.9.32 I-02，P1）**：新增 `ImageExportIntegrityCore`（NoticeCode 固定顺序/计数/dedup/hasLoss/桥 JSON），PSD/ORA 导出结果带结构化 notices；`ImageEditorSession.lastExportReport` 与仅在有损时展示的 `ImageExportReportSheet`（AX ids、不显示图层名/路径）；`/image/edit action=export` 对 PSD/ORA 统一回 `exportReport` 并保留旧字段；离屏快照 `imageexportreport`；`image-export-integrity` 16/16，image-ora/psd-16bit/image-vector-mask/image-crop 回归通过。
- **隐私控件作用域矩阵与 WebApp 接线（v0.9.32 B-03，P1 小项）**：新增 `PrivacyScopeCore` 5 控件 × 7 目标（browser/incognito/guest/container/webApp/extensionHost/offscreenHelper）的 timing/note/limitations 矩阵与 `GET /privacy/scope`；`WebAppWindowView` 接入 `PrivacyModeStore.applyPrivacySettingsStore` 与 `registerWebView`（Cookie 策略与 WebRTC JS 限制，Cookie 策略变更即时到已注册窗口）；设置隐私分区新增「Where These Settings Apply…」与 `PrivacyScopeSheet`（AX ids、离屏快照 `privacyscope`）；扩展宿主/离屏助手明确标记 notApplied；`privacy-scope` 18/18，cookie-policy 17/17、webapp-window 27/27、extension-options 13/13 回归通过。

## [v0.9.31] - 2026-12-17
### Added

- **权限决定解释（v0.9.31 A-01，P0 旗舰）**：新增 `ApprovalDecisionCore`（稳定 `ReasonCode`、`Explanation` 规范化去重与旧 JSON 容错解码）并在真实 `gate` 分支记录决定快照（站点/全局规则与 allow/deny/forceConfirm、访问档、污点、守卫、恢复/批量、DPP、自动编辑、白名单等）；`ApprovalHistoryEntry`/`PendingToolApproval`/`PendingApprovalSnapshot` 加 Optional `explanation`，旧记录缺省如实显示未保存依据；工具审批条、恢复快照与能力页历史显示本地化原因列表（无扩权按钮）；桥 `/approvals/history`、`/agent/approvals` 与 `/approvals/simulate` 暴露同源 explanation，离屏快照 `approvalreasons`；不保存参数正文/网页内容/敏感值。`approval-explain` 13/13。
- **工作流失败分类与业务终态（v0.9.31 F-02，P0）**：新增 `WorkflowFailureCore`（`invalid-input`/`precondition-unmet`/`target-not-found`/`ambiguous-target`/`navigation-failed`/`assertion-failed`/`timed-out`/`outcome-unknown`/`cancelled`），记录 `pageActionAttempted/outcomeKnown/retryable`；点击/输入/选择脚本改为可见目标收集并返回多匹配 `ambiguous-target`（不猜点），只有 `retryable && !pageActionAttempted` 才自动重试，可能已派发页面动作的失败绝不自动重点击；`WorkflowRunStep` 加 Optional 分类字段兼容旧历史，运行结果/历史行显示本地化失败说明与安全重试建议；桥 `/workflow/run`、`/workflow/runs` 暴露分类，离屏快照 `workflowfailure`。`workflow-failure` 12/12。
- **未知副作用恢复指引（v0.9.31 W-02，P1）**：新增 `UnknownRecoveryCore` 从 ledger/checkpoint 生成脱敏未知/已开始条目（含合成缺 ledger 的调度 checkpoint），`POST /resident/unknown/resolve` 显式 `completed|retry|cancel` 原子更新账本/检查点并写 resolvedBy/resolvedAt 审计，非法/重复动作拒绝零写，unknown 绝不自动重放；`SideEffectLedgerEntry` 新增 Optional 解决字段兼容旧账本；`GET /resident/status` 与 `/resident/away-summary` 增脱敏 `unknownSideEffects`，JobsPanel 显示「Unknown side effects — check before retrying」区与 Completed / Allow Retry / Cancel 按钮；DEBUG 自动化 `POST /resident/unknown/simulate` 造夹具，离屏快照 `residentunknown`；不保存参数原文/秘密。`resident-unknown-recovery` 13/13。
- **下载恢复状态说明（v0.9.31 B-02，P1）**：新增 Foundation-only `DownloadRecoveryCore` 由 `DownloadItem` 事实推导 `transferring/queued/waiting-window/checkpoint-pending/paused-resumable/paused-session-only/paused-restart-required/resume-requested/completed/failed` 及 `keepsPartialBytes/resumableAfterRestart/canResume`；下载面板状态行与 `/downloads` 同源展示，新增 `downloads.recovery.<id>` AX 标识；`restartFromSource` 与 URLSession 立即恢复/取消未落断点场景保持同一行 ID（不复制任务、清理迟到断点），`pendingResumeIDs` 可观察且删除/取消原子清理；Rust 下载引擎在未显式指定代理时对本机回环地址直连，避免 macOS 系统代理例外列表被底层忽略导致本机下载失败；`download-recovery` 14/14，`download-resume` 8/8、`download-queue` 7/7 + 跨重启 8/8、`download-validator` 5/5 回归通过。
- **XLSX 公式缓存/重算状态诚实（v0.9.31 O-02，P1 小项）**：新增 `SpreadsheetFormulaCore` 容错解析 workbook `<calcPr>`（属性乱序/引号/自闭合/缺失安全）并汇总普通/共享/数组公式、缓存展示数与 `cachedOnly/recalcOnOpen/recalcManual/noFormulas`；`SpreadsheetReader.Sheet` 附带 `calcSettings`；表格查看器显示本地化公式状态 chip（`spreadsheet.formula.status`）与缓存值说明，保存后同步 `fullCalcOnLoad=true`，永不计算或伪造缓存值；`GET /spreadsheet` 新增 `calcSettings/formulaSummary`（旧字段保留），离屏快照 `sheetformulastatus`。`xlsx-formula-status` 13/13，`spreadsheet-writeback` 27/27 回归通过。

## [v0.9.30] - 2026-12-16
### Added

- **工作流 2.5：类型化参数（v0.9.30 ③-1，旗舰）**：工作流输入新增可选 `type`（string/number/boolean/enum/url）、`choices`（1–32 唯一、≤100 字）与数值 `minimum`/`maximum`，旧输入缺字段仍按 string 解析；统一 `WorkflowInputsCore` 做声明校验与规范化（number 严格语法/去首尾空白/范围比较不重写数字、boolean 只接受 true/false、enum 精确匹配、URL http/https 绝对地址且禁 userinfo），表单渲染类型控件、枚举 Picker、布尔三态、敏感输入 SecureField 与范围/选项编辑；手动运行、`/workflow/run`、离屏/定时、`WebhookTriggerCore` 与任务共用同一 resolver；Webhook 类型化 number 要求 JSON 字符串保留精度（`numeric-input-requires-string`），非法输入 400 返回 error + errors 行且不导航/不写历史/不回显值；桥 `/workflow/edit`、`/workflow/run`、`/workflow/list` 与工具描述同步；harness 类型化核心、`workflow-input-types` 25/25。
- **工作流 Webhook 签名、防重放与轮换（v0.9.30 ④-1）**：工作流 webhook 新增可选 `signingEnabled`/`requireTimestamp`/`secretRef`/`previousSecretExpiresAt`，密钥存 `AppSecretsVault`（独立记录、`WorkflowWebhookSecret` current/previous/到期、手写 Codable 兼容旧 JSON）；`/workflow/webhook` 支持 enable/disable/rotate/retire/set 与状态查询（不返回 token/secret），`WorkflowWebhookSheet` 显示签名开关、时间戳、指纹、轮换宽限、停用确认并一次性展示新密钥；签名请求要求 `X-Desire-Timestamp` ±300s 与 `X-Desire-Signature-256: sha256=<HMAC-SHA256(timestamp.rawBody)>`，`WorkflowReplayGuard` 独立防重放 10 分钟；401 通用体、忙碌 429 `Retry-After: 1`、vault 不可读 503 绝不降级 token-only；操作失败回收新密钥/恢复旧配置，删除清理待清引用；工作流导出/复制剥离 secretRef/token/previous 到期并禁用监听，按新流程导入重新生成凭据；harness 签名核心/模型、`workflow-hook-signing` 40/40，任务侧 `webhook-trigger/replay/signature` 回归通过。
- **过滤订阅清单迁移（v0.9.30 ①-1）**：内容拦截设置新增「导出订阅清单 / 导入订阅清单」，JSON `schemaVersion:1`、URL 来源自定义/内置列表（≤100 条/256KB），本地来源仅提示 `omittedLocalCount`、不导出缓存/时间/编译产物/路径；导入先规范化 URL（scheme/host 小写、默认端口剥离、去 fragment、保留 path/query）、按新增/已有重复/文件内重复/无效分类预览，10 分钟内计划、基于 revision/摘要/过期防 stale（409），默认导入禁用，`enableImported` 仅启用新增且源 enabled 的条目，apply 以事务标记写 definitions/meta 并在崩溃后恢复，部分无效不静默应用；桥 `GET/POST /filters/manifest` 与快照 `filtermanifest`；harness core、`filter-list-manifest` 24/24，`filter-lists-custom` 回归 18/18。
- **站点工具策略迁移（v0.9.30 ②-1）**：能力页新增站点规则导出/导入/恢复：JSON `schemaVersion:1` 只含 host 非空 allow/deny（≤500 条/512KB，严格 host 校验），不迁移全局档位/访问档/历史/回执；预览逐条分类新增/冲突/不变/未知工具/非法 host/重复，工具未知与非法项阻止应用；allow 变更必须在预览显式选择 `selectedAllowEntryIDs` 才可应用，默认保留冲突，apply 前在 `ApprovalPolicy/last-transfer-backup.json`（目录 0700/文件 0600）写前后备份并一次应用、保留 `forceConfirm`/DPP deny/全局；恢复返回差异预览，只回退备份键并保留后来新建规则，备份删除失败回滚并报 `backup-delete-failed`；桥 `POST /approvals/policy/transfer` 与快照 `agentpolicytransfer`；harness core、`agent-policy-transfer` 23/23，`agent-site-policy` 回归 12/12。
- **VideoPro：项目内轨道混音快照（v0.9.30 ⑤-1）**：工程新增可选 `mixSnapshots`（`VideoMixSnapshot` 名称/轨道状态，手写 Codable 与 `VideoMixSnapshotCollection` 未知/坏版本 opaque 条目原位保留）；面板/菜单「Mix Snapshots…」可保存/更新/重命名/删除/应用，捕获所有 audio/video 轨的 muted/solo/gainDB（false/0 归一 nil，文本轨跳过），应用按轨道 UUID 匹配、报告缺失轨并保留新轨现值、无变化不新增 undo、一次 commit = 一步 undo；导出启动捕获方案快照，保存重开与未知版本保留；命令 `mixsnapshot`/桥 `/video/edit` 描述同步、快照 `videomixsnapshots`；harness core/旧工程、`video-mix-snapshots` 22/22，`video-audio-mixer` 回归 30/30。
- **ImagePro：透明边自动裁切（v0.9.30 ⑥-1）**：ImagePro 画布菜单「Trim Transparent Edges…」/命令 `trimAlpha mode:preview|apply`：后台 512×512 tile 以 RGBA8/RGBA16 源精度扫描可见合成（alpha 判定 `alpha*255 > threshold*maxAlpha`，tile 临时 buffer ≤2MB），阈值 0–254、padding 0–1024、已有 crop 默认扫描范围/可显式全画布重算；返回内容 rect/建议 crop/当前 crop/输出尺寸，100MP 以上明确拒绝、动图拒绝、空内容/不变为成功无操作，apply 校验 revision/generation 后 `setCrop` 一次 undo，不新建整幅缓存；OpenRaster 导出遵循 cropRect 并按裁后尺寸写 stack/层预览；修复 `ImageTransforms.cropped` 误用 Y 翻转与 ORA 导出裁剪一致性问题；桥 `/image/edit`、工具描述、快照 `imagetrim`；harness 源精度/边界、`image-alpha-trim` 27/27，`image-crop` 以及 `image-ora` 回归通过。
- **XLSX 冻结窗格实际显示（v0.9.30 ⑦-1）**：`SpreadsheetPaneLayoutCore`（原始行列坐标 R/C、四区 topLeft/top/left/main、行号栏独立不计列、隐藏列过滤、行高/列宽、前缀和 + 二分可见窗口、合并跨界只读降级、超 50% 或单行/列超视口 `frozen-layout-fallback`）接入 Viewer 四区真实渲染与统一编辑 CellRef；滚动时固定区几何不变、顶部只横移、左侧只纵移、主体双向移动，隐藏列/结构行高/原始合并与排序筛选原始行 ID 映射统一；R=0 XLSX 首行随内容滚动且不参与排序/筛选（独立排序菜单），CSV/TSV 保留旧首行固定；跨冻结边界合并降级为只读、仅 anchor 显示值并提示，普通合并仍跨列渲染；超视口降级横幅显示原冻结数与结构设置入口，视口放大自动恢复；列宽索引改为 OOXML 1 基→Viewer 0 基映射；新增自动化诊断桥 `GET /spreadsheet/panes`（viewer 同帧几何/hitTest/合成视口与 scroll 注入）与 `POST /spreadsheet/panes/action`（真实排序/筛选/编辑/保存路径），离屏快照 `sheetfrozenpanes`；`SpreadsheetViewerView` 按 fileURL 重建实例防跨文件异步回灌；harness 四区/降级/20k 行、`sheet-frozen-panes` 31/31，`spreadsheet-writeback`/`spreadsheet-format`/`xlsx-structure`/`xlsx-large-sheet` 回归全过。

### Fixed

- **XLSX 列宽索引与图片裁剪坐标**：表格结构列宽 `<col min>` 1 基错位为 Viewer 0 基列索引的问题已修正；`ImageTransforms.cropped` 使用 `CGImage.cropping(to:)` 左上原点语义，修复裁切结果上下翻转；切换表格文件时重建 Viewer 并重置排序/筛选状态，避免旧文件异步读取回灌新查看器。

## [v0.9.29] - 2026-12-16
### Added

- **工作流 2.4：Webhook 触发（v0.9.29 ③-1，旗舰）**：工作流可启用本地回环 Webhook（`/workflow-hook/<token>`，16KB body 上限、JSON 键 = 输入名、值不落盘/日志、单工作流单飞 + 全局 4 并发、202 Accepted 异步离屏运行并记 `trigger="webhook"` 历史）；敏感步骤/敏感输入/跨标签步骤预检拒绝启用，编辑后自动降级；面板 `Webhook…` 弹层支持启用/复制 URL/轮换 token；桥 `GET/POST /workflow/webhook` 与 `workflowwebhook` 快照；harness `WorkflowWebhookCore`、`workflow-webhook` 31/31。
- **内容拦截：自定义过滤列表（v0.9.29 ①-1）**：新增 URL 订阅（ABP 语法经既有转换器编译为 WKContentRuleList）与本地 `.txt/.abp` 文件导入；每个列表独立启停/刷新/删除，编译失败保留定义与错误，删除只移除该列表规则不 `removeAllContentRuleLists`；设置页 Add Filter List 菜单/URL 表单/自定义行删除确认；桥 `POST /filters/custom`、`/filters/custom/remove`、`/filters/toggle` 与 `filterlists` 快照；harness `FilterListCore`、`filter-lists-custom` 18/18。
- **Agent：站点 × 工具三态治理（v0.9.29 ②-1）**：能力页每个工具新增站点规则入口（数量徽标、当前 host 预填、Ask/Allow/Deny、风险提示、现有覆盖列表可删），仅写/删 host 规则不动全局，ask 回落全局；桥 `POST /approvals/policy/site-mode` 与策略端点 `ep()` 文档、`agentsitepolicy` 快照；harness site helpers、`agent-site-policy` 12/12。
- **通知动作按钮自定义（v0.9.29 ④-1）**：4 个通知类别 × 8 个动作槽位固定词表，可按类别隐藏/恢复/重置，动态重建 `UNNotificationCategory`（始终注册全部 4 类），路由不变；设置页 `Action Buttons…` 弹层、桥 `GET/POST /notifications/actions`、`/notifications/simulate` 按配置回显、`notificationsactions` 快照；harness `NotificationActionCore`、`notification-actions` 13/13。
- **VideoPro：多轨音频 solo / mute / 轨道增益（v0.9.29 ⑤-1）**：`Track.solo/gainDB` Optional 兼容旧工程；`AudioMixCore` 可闻真值表（solo 覆盖 mute，text 不参与），`buildComposition` 预览与导出共用——不可闻轨整条不插入并乘轨道线性增益（含视频轨伴音）；`track solo/gain` 命令与 `state` 的 `solo/gainDB/audible`；轨道 header S/M/增益弹层；harness 真值表/增益/Codable、`video-audio-mixer` 30/30。
- **ImagePro：OpenRaster `.ora` 导入导出（v0.9.29 ⑥-1）**：`OpenRasterCore`（stack.xml 构建/解析、混合模式双向映射、路径安全、导入计划）与 `OpenRasterIO`（`mimetype` 未压缩、`stack.xml`、`data/*.png`、`mergedimage.png`，`.ora.bak`、`unzip -t` 校验、危险路径/超大画布/坏层拒绝或跳过 warning）；导出菜单 `Export as OpenRaster…`、命令 `format:"ora"`、`.ora` 文件与 `load` 分层进入编辑器；harness core、`image-ora` 21/21。
- **DOCX：文本框编辑与域指令只读检视（v0.9.29 ⑦-1）**：`DocxParagraphCore` 重写为轻量 XML 标签扫描器（注释/CDATA/属性含 `>`/自闭合/嵌套段配对），文本框内纯文本段可编辑且不可插入删除，外层 anchor 与域/内容控件/修订/表格/图片只读；新增 `fieldInstruction` 只读抽取（`w:instrText` 拼接、trim、≤200 字）与 `isTextBox/textBoxDepth`，修订模式跳过文本框；查看器显示 `Text box`/`Field:`，桥 `/documents/docx/parts` 回显，`docxtextbox` 快照；harness core、`docx-textbox` 15/15。
- **Rust：原生 MOBI / AZW / AZW3 文本提取（v0.9.29 ⑫-1）**：`extract` 新增 `mobi` 模块（PalmDB/PalmDOC LZ77 解压、EXTH 标题/作者、UTF-8/Windows-1252、KF8 识别与 textLength 截断、ROB 上限；加密/DRM 与 HUFF/CDIC 明确报错），`document` 分发并输出 `kind/format/title/author`；`readDocument` 路由与 Book 摘要、`DocumentText.supportedExtensions`/定义更新；Rust 53→60 测试、`sidecar` 71/71。


## [v0.9.28] - 2026-12-16
### Added

- **工作流 2.3：输入参数 + 步骤重试/超时（v0.9.28 ③-1，旗舰）**：工作流新增声明式输入（最多 16 个；默认值/必填/敏感；敏感输入禁存默认值且只能手动/桥提供，`runWorkflow` 工具拒绝敏感输入；输入值只进内存、不进结果/历史/日志；`extract` 与输入同名冲突被拒），手动运行表单、编辑器输入区、桥 `/workflow/run` `inputs`/`/workflow/edit` `op=inputs` 与 `GET /workflow/list` 声明摘要全接入；步骤新增可选 `retryCount`（0–3，最多 4 次尝试、300ms 间隔）与 `timeoutSeconds`（1–60，仅 navigate/openTab/waitFor 等待），运行结果/历史记录 `attempts`；定时/离屏预检拒绝敏感输入与无默认值的必填输入，离屏拒绝显式 `inputs`；harness `WorkflowInputsCore`、E97 + `workflow-params` 21/21，`workflowedit` 快照更新。
- **Webhook 2.0：时间戳防重放 + 多密钥轮换窗口（v0.9.28 ④-1）**：webhook 任务可开启 `requireTimestamp`（旧任务默认关兼容）：要求 `X-Desire-Timestamp`（Unix 秒，±300s）并对 `<timestamp>.<raw body>` 验 `X-Desire-Signature-256`，缺/格式错/过期/错签名统一 401 通用体并区分 skip reason；`(task, timestamp, signature)` 内存重放缓存 600s/2048 条，重复 401 记 `replay-detected` 且不触发/不占条件与节流；`rotate` 支持宽限期 `graceHours`（默认 24、钳 0..168、0 立即失效），新增 `retire` 清旧密钥，`disable` 清当前/旧密钥与时间戳要求，triggers 仅暴露 hint 与到期 epoch；任务编辑表单/任务卡加时间戳开关、旧密钥提示/到期与 Retire；桥 `/agent/tasks/webhook/signing` 与文档更新；harness `ReplayGuard`/时间戳、`webhook-replay` 25/25、`webhook-signature` 回归。
- **网页纯文本缩放（v0.9.28 ①-1）**：站点/全局新增纯文本缩放档位（75/90/100/110/125/150/175/200，100 = 关闭），只缩放有自有文本的元素字号、不改变图片与布局宽度；`site-font-inject.js` 记录原始计算字号与原内联值并支持完整还原、动态节点 300ms 内复扫；站点弹层加 Text Scale Picker（`sitefont.scale`）、通用设置加全局默认，桥 `/site-settings/font` / `GET /site-settings` / 总览 token `text-scale:150%`、`setSiteFont` 工具与 `sitefont` 快照接入；harness 新增文本缩放断言。
- **MCP 提示与资源工作台（v0.9.28 ②-1）**：设置页 MCP Catalog Sheet 重做为可操作工作台——按 prompt 声明的 arguments 生成参数表单（必填/长度本地校验，未知参数忽略）、渲染预览（角色前缀、20,000 字符截断提示、复制、插入 Agent 草稿，不自动发送）、资源读取预览（60,000 字符截断、二进制说明、复制文本、保存文件）、显式刷新并保留旧缓存失败语义；新增桥 `GET /mcp/catalog`、`POST /mcp/prompt`、`POST /mcp/resource`、`POST /mcp/catalog/refresh` 与离屏快照 `mcpcatalog`；harness `MCPCatalogCore` 新测试、E2E `mcp-catalog`。
- **调色 3D LUT 烘焙导出 + 跨片段批量复用（v0.9.28 ⑤-1）**：`TimelineCore.ColorLUT.cubeText` 写出标准 `.cube`（TITLE 清理/限 60 字、`LUT_3D_SIZE`、DOMAIN、红最快顺序 `%.6f`）；`ColorGrading.bakedLUT` 通过同一 `apply` 管线烘焙当前片段完整调色（含已有 LUT 按 `lutIntensity` 混合），`VideoEditorStore.exportLUT` 原子写目标并在覆盖前保留 `.bak`、不改片段原 grade；`color` 新增 `op:exportlut`（id/path/dimension 2-64 默认 17/title）与 `op:applylut`（path + ids 或 allVideoClips:true，保留各片段滑杆/预设，一次 commit = 一步 undo，非法 id/坏 LUT 不部分写）；调色检查器加 `Export LUT…` / `Apply LUT to All Clips`（确认框、AX ids），文档/工具描述同步；harness cube codec 断言、`video-lut-export` 17/17。
- **PDF 视觉对比（v0.9.28 ⑦-1）**：新增 `PDFVisualDiffCore`（Foundation-only：同尺寸 RGBA 位图逐像素比较、通道/alpha 阈值 >24、minChangedFraction、8 连通域归一化包围盒上限 8 + boxesOverflow、same/changed/added/removed/unavailable/skipped 摘要与 Markdown 摘要）与 `PDFVisualDiffService`（PDFKit detached 逐页白底方形 800px 渲染，长边 400–1200，视觉上限 100 页并标 skipped，加密/不可读复用错误文案，按需预览 PNG）；桥 `/documents/pdf/compare` 支持 `visual?:bool`（默认 false，不返回 visual；true 返回 visual summary/maxPages/longEdge/pages+boxes，视觉失败走 visualError 不影响文本结果）；`comparePDFs` 工具加 `visual` 参数并在报告追加视觉摘要；`PDFCompareSheet` 加 `Visual compare` 开关（默认开）、Text/Visual tab、A/B/并排/覆盖与透明度滑块、差异框/无差异提示与 Markdown 导出追加；新增 `pdfcompare` 离屏快照；harness 视觉核心断言、`pdf-visual-compare` 12/12。
- **批量 EXIF / 隐私清理（v0.9.28 ⑥-1）**：新增 `ImageBatchEXIFCore`（Foundation-only：Job 校验/字段长度 500/keywords 拆分去重限 50×100/递归扫描跳过输出目录/不支持扩展计 skipped/重名输出 -2 等/manifest 结构）与 `ImageBatchEXIFService`（detached 逐文件 `ImageEXIF.writeCopy` 只读源写新目录、保持像素尺寸格式、单文件失败不中止、manifest.json 已存在先留 .bak）；修复元数据覆盖/清除走 ImageIO 覆盖字典（删除必须 `kCFNull`，字段写 IPTC/TIFF/Exif，title 写 IPTC ObjectName/TIFF ImageDescription 并在 `ImageEXIF.read` 可读）；桥 `POST /image/batch-exif`（folder/output/recursive/limit/fields/keywords/clearGPS/clearAll；默认输出 `<folder>/MetadataCleaned`，源文件/已有输出不覆盖）；ImagePro 画布菜单新增 `Batch EXIF / Privacy…` Sheet（AX ids、进度/结果/Show in Finder）与 `imagebatchexif` 离屏快照；harness 新断言、`image-batch-exif` 13/13。
- **Rust `.fb2` 与扁平 ODF `.fodt/.fods/.fodp` 提取（v0.9.28 ⑫-1）**：`extract` 新增 FictionBook 解析（UTF-8/UTF-16 LE/BE/windows-1251 声明与探测、标题/作者/递归 section 标题与段落、GeneralRef 实体、跳过 binary/annotation、sectionCount）与单文件扁平 ODF 解析（`.fodt` 段落/标题、`.fodp` `## Slide N`+slideCount、`.fods` `## Sheet N` Markdown 表格+`sheets`，支持 `number-columns/rows-repeated` 与 maxRows/maxCols），统一 XML 良构校验与 `office:document` 根检测；`readDocument` 路由/`DocumentText.supportedExtensions`/工具描述接入并在输出显示 `Sections:`/`Slides:`/`Sheets:`；Rust crate 46→53 测试、`sidecar-e2e` 66/66（+2）。









## [v0.9.27] - 2026-12-15
### Added

- **工作流 2.2：跨标签页 + 页面变量（v0.9.27 ③-1，旗舰）**：工作流新增 openTab / switchTab / closeTab / extract 步骤（text/value/attribute/title/url 五种抽取模式），支持 `{{name}}` 变量插值到导航 URL、输入值与断言期望；变量值/展开 URL 不进入结果、历史与日志；离屏/定时回放预检拒绝跨标签步骤；编辑器与桥 `workflow/edit` 支持新字段，离屏快照 `workflowedit` 更新；harness `WorkflowVarsCore`、E96 + `workflow-vars` 18/18。
- **会话归档浏览与恢复（v0.9.27 ②-1）**：压缩后的早期轮次可在「Archived Turns」面板搜索/按角色统计/复制/一键恢复到当前会话（先写 `.archive.json.bak` 并按 id 去重排序）；桥 `GET /agent/archive`、`POST /agent/archive/restore`、`POST /agent/archive/clear`，离屏快照 `agentarchive`；`archive-browser` 18/18。
- **Webhook HMAC 签名校验（v0.9.27 ④-1）**：webhook 任务可配置 32–128 位 hex 签名密钥，发送方对原始 body 计算 HMAC-SHA256 放 `X-Desire-Signature-256: sha256=<hex>`；缺失/错误 401 且不评估条件、不触发、不占节流；密钥支持 enable/disable/rotate/set，旧任务无密钥行为不变；桥 `/agent/tasks/webhook/signing`；`webhook-signature` 20/20。
- **阅读器自定义配色（v0.9.27 ①-1）**：阅读主题新增 Custom（背景/正文/强调色三色 + HEX 输入 + WCAG 对比度警告 + 实时预览），支持按站点只记住差异；桥 `/reader/settings` 回显/校验 customColors，`/reader` 的 style 摘要仅 custom 主题带配色；离屏快照 `readercolors`；`reader-colors` 11/11。
- **透明画布 + ProRes 4444（Alpha）导出（v0.9.27 ⑤-1）**：工程画布背景可选 Transparent，新增 `prores4444` 编码预设（`.mov`、无码率、内置 ProRes 4444 (Alpha)）保留透明通道，抽帧验证角落 alpha=0/中心 255；非 prores4444 编码遇透明画布按黑底合成；`video-alpha-export` 12/12。
- **PSD 16-bit 导出往返（v0.9.27 ⑥-1）**：16 位文档导出 PSD 保持 depth=16（大端 16-bit 通道与 8→16 蒙版扩展），8 位路径不变；`PSDLayerParser` 回读位深/图层/蒙版正常；`psd-16bit` 11/11。
- **PPTX 批注读取与写入（v0.9.27 ⑦-1）**：查看器显示/新增/删除 legacy 批注（`p:cmLst` + `ppt/commentAuthors.xml`），写回保留其它部件字节并先留 `.pptx.bak`、`unzip -t` + 回读校验；桥 `POST /documents/pptx/comments`，`POST /documents/presentation` 返回 comments/commentCount/commentsUnsupported；现代 threaded 批注只标记只读并拒绝写入；快照 `pptxcomments`；`pptx-comments` 14/14。
- **Visio `.vsdx`/`.vsdm` 文本提取（v0.9.27 ⑫-1）**：Rust extract 按 `visio/pages/pages.xml` 顺序抽取 `pageN.xml` 的 `<Text>`（实体/换行清洗，忽略 media/solutions/validation/vba），返回 pageCount；`readDocument` 路由并显示 Pages；crate 46 项、`sidecar-e2e` 增 2 项。









## [v0.9.26] - 2026-12-15
### Added

- **工作流 2.1：条件分支与循环（v0.9.26 ③-1）**：工作流新增 if/else 与 repeat N（1–50、嵌套 ≤5、执行上限 500），可嵌套并在循环内使用断言；条件复用 7 种断言，循环体失败立即停止并保留失败步/截图/历史；编辑器显示缩进块与次数 Stepper，桥 `workflow/edit` 支持 `replace` 整份保存（编译校验配对/嵌套/断言/次数），`GET /workflow/list` 回显 repeatCount；旧工作流零迁移；E95 + `workflow-flow` 17/17。
- **工作区全文搜索 searchFiles（v0.9.26 ②-1）**：Agent 新增只读工具 `searchFiles` 与桥 `POST /workspace/search`，支持字面量/正则（防嵌套量词）、glob、wholeWord、caseSensitive、上下文 0–2 行与最多 200 条上限；跳过隐藏/依赖目录、符号链接、二进制与 >2MB 文件，UTF-8/UTF-16/GB18030 解码复用；返回路径:行号+列+上下文与截断/扫描计数；源文件永不修改；E94 + `workspace-search` 14/14。
- **任务触发条件表达式（v0.9.26 ④-1）**：订阅源/Webhook 触发新增排除词与 AND 条件列表（12 种 op、点/方括号路径、大小写与正则安全校验）；Webhook 条件不匹配返回 200 fired=false reason=conditions-unmet 且不占节流；feed 过滤记录 lastSkipReason；任务编辑表单可编排除词/条件，桥新增 `/agent/tasks/conditions/test` 与 `/agent/tasks/conditions`；E2E `task-conditions` 15/15。
- **通知历史中心（v0.9.26 ④-2）**：主动通知的 delivered/held/digest 结果持久化（封顶 200，遵守预览脱敏），设置 ▸ 通知与 Agent 收件箱可打开「Notification History」搜索/按 tier/outcome 过滤/清空；桥 `GET /notifications/history`、`POST /notifications/history/clear`；离屏快照 `notificationhistory`；E2E 11/11。
- **阅读模式排版自定义（v0.9.26 ①-1）**：阅读器新增字体族（System/Serif/Sans/Mono）、版心（Narrow 560/Normal 680/Wide 820）与左对齐/两端对齐，支持按站点只记忆差异项；桥 `GET/POST /reader/settings`、`POST /reader/settings/clear-site`，`GET /reader` 返回 style 摘要；E2E `reader-typography` 10/10。
- **VideoPro 导出图片序列（v0.9.26 ⑤-1）**：命令 `exportframes`/导出菜单「Export Frame Sequence…」把时间线范围按 fps（1–60）、宽度（source/320…1920）与 PNG/JPEG（质量 0.5–1）输出编号帧到空目录（≤120 秒/1800 帧，失败/取消清理本次文件，共享合成器与调色/转场/文字）；E2E `video-frame-export` 17/17。
- **ImagePro 帧序列编辑器（v0.9.26 ⑥-1）**：动图帧序列可列表查看缩略图/序号/单帧延时，上移下移/复制/删除/重置延时与逐帧预览；所有操作可撤销（撤销快照含 frameSequence/frameDelays），上限 120 帧；导出菜单「Edit Frame Sequence…」与桥 `image/edit frames`；E2E `image-frame-edit` 14/14。
- **XLSX 大表支持 20,000 行（v0.9.26 ⑦-1）**：表格查看器可编辑上限从 5,000 提到 20,000 行/100 列，xlsx 保存继续按格补丁保留未载入尾部，CSV/TSV 超限阻止覆盖保存；状态条显示上限提示；E2E `xlsx-large-sheet` 13/13（6,000 行读/编辑/尾部保留，20,001 行截断）。
- **XPS / OpenXPS 文档提取（v0.9.26 ⑫-1）**：Rust extract 新增 `.xps`/`.oxps`（按 FixedDocumentSequence→FixedDocument→FixedPage 顺序抽取 Glyphs UnicodeString，每页 `## Page N`、返回 pageCount，忽略媒体/脚本），`readDocument` 侧路由并显示 Pages；crate 43 测试全过，`sidecar-e2e` 增 2 项。










## [v0.9.25] - 2026-12-15
### Fixed

- **工作流历史过滤与调度重放收口（v0.9.25 ③-1/④-1）**：`GET /workflow/runs` 正确读取查询参数按工作流/limit 过滤；任务重放先落 queued 记录（锁屏/免打扰顺延也不丢历史）且冷却改为按任务独立，不再因另一条任务的重放误报冷却。

### Added

- **工作流 2.0：断言与失败现场（v0.9.25 ③-1）**：工作流可插入 7 种断言步骤（文本出现/缺失、元素存在/缺失、标题/URL 包含、值等于）；失败时记录失败步与 assertionType，并保存整页截图；每个工作流保留最近 20 条运行（全局封顶 200，失败截图留最近 10 张），运行历史 sheet 可回看结果/失败截图/清空；离屏/定时回放也写历史（`trigger=offscreen|scheduled`）；值断言详情不回显输入值，敏感值不落运行历史；桥 `GET /workflow/runs`、`POST /workflow/runs/clear`，`/workflow/edit` 支持 assertion。
- **站点设置总览（v0.9.25 ①-1）**：设置 ▸ 站点把浏览覆盖（缩放/深色/自动播放/静音/字体/JS/拦截/双语/广告豁免）、Agent 偏好、权限规则与站点记忆禁用量合并成一行徽标，可搜索/按徽标过滤，单站或全部清除只清覆盖不碰 Cookie/存储/书签/历史；桥 `GET /settings/sites`、`POST /settings/sites/clear`。
- **技能版本历史（v0.9.25 ②-1）**：技能每次保存/导入/更新/修补/恢复自动保留版本快照（最新 10 份），技能卡片右键「Version History…」查看版本列表与行级 diff 并一键恢复（恢复前先备份当前内容）；桥 `/skills/versions`、`/skills/versions/diff`、`/skills/versions/restore`、`/skills/versions/snapshot`。
- **任务运行历史 2.0（v0.9.25 ④-1）**：任务运行记录带失败分类、实际提示词、触发上下文与来源（schedule/manual/event/rerun）；运行历史 sheet 可展开提示词/上下文并「Replay Run」按原 prompt/context 重新投递（每任务 60 秒冷却、任务运行中/已删除拒绝，原记录不改）；桥 `GET /agent/tasks/runs`、`POST /agent/tasks/rerun`。
- **会话查找 2.1（v0.9.25 ②-2）**：会话内查找支持正则（防嵌套量词/长度上限）、全词、大小写敏感与字段筛选（正文/思考/引用/工具参数/工具结果）；查找条加 `.*`、Whole word、Case sensitive 与字段菜单，非法正则实时提示；桥 `GET /agent/find` 新增 mode/wholeWord/caseSensitive/fields 参数。
- **PDF 对比审阅（v0.9.25 ⑦-1）**：PDF 查看器导出菜单「Compare with PDF…」按页比较文本差异（相同/变更/新增/删除页，行级删除红/新增绿，忽略空白/大小写选项），可复制摘要或导出 Markdown 报告；扫描/无文本页标注 textless 不当作相同；Agent 新增 `comparePDFs` 工具（E93），桥 `POST /documents/pdf/compare`；加密/超 300 页/文本超限拒绝。
- **PPTX 图片裁剪（v0.9.25 ⑦-2）**：演示文稿查看器图片缩略图右键「Crop Image…」按四边百分比（0–49）裁剪，只改 slide XML 的 `<a:srcRect>` 不动媒体/布局，默认原地保存先留 `.pptx.bak` 并 `unzip -t` + 回读校验，也可另存新文件；桥 `POST /documents/pptx/crop-image`，`readPresentation` 的 imageDetails 回显 crop。
- **视频片段导出 GIF / APNG（v0.9.25 ⑤-1）**：VideoPro 导出菜单「Export Animation…」/命令 `exportanimation` 把时间线范围（≤30 秒、≤360 帧、fps 5–30、宽 320/480/640/960）导出 GIF（可选 ffmpeg 调色）或 APNG（全彩），复用调色/去闪烁/文字/转场的同一条合成；无音频、不修改工程，产物进导出历史与 Jobs 台账。
- **图层堆栈自动对齐旋转/缩放（v0.9.25 ⑥-1）**：ImagePro「对齐并堆栈」新增旋转（±10°）与缩放（±10%）估计与校正（降采样粗搜+整幅精修，低置信度回退平移；旧 `transform=false` 路径保持兼容），画布菜单新增 Align & Stack 弹层；桥 `image layer stack` 支持 `transform:true`/`align:"full"` 并返回每层 transforms 估计。
- **动图逐帧延时保留与导出（v0.9.25 ⑥-2）**：导入 GIF/APNG 为帧序列时保留逐帧延时，帧动画导出 GIF/APNG 按逐帧延时写入；帧动画弹层在存在源时序时显示「Use source timing」（默认开），命令 `exportanimation` 支持 `uniform:true` 强制统一时长并返回 frameDelays/uniform；`state` 回显 frameDelayCount/frameDelays/uniform。
- **OpenDocument 演示/绘图提取（v0.9.25 ⑫-1）**：Rust extract 新增 `.odp`/`.odg`（按 `draw:page` 分页抽标题/段落/表格单元格，跳过批注与脚本，不读 styles.xml/不执行宏），`readDocument`/桥同步路由；`.odp` 返回 slideCount。
- **Agent 工作台矮窗口收口（v0.9.25 ⑧-1）**：工作台直接复用独立 Agent 窗口的两栏视图 `AgentWindowRoot`，去掉重复顶栏/工具条；空态改为可滚动，矮窗口不再挤压/遮挡输入栏。


## [v0.9.24] - 2026-12-15
### Added

- **子代理 / crew 角色化（v0.9.24 ②-1）**：`spawnSubagent` 与 `crewDispatch` 支持按名/id 指定人设（名字+语气）并覆盖模型（同一服务档案内）；未知人设报 `Error:` 并列出可用名单；主会话窗口人设不被改写，结果头带角色/模型标签。crew 预设保留角色字段；windowMode 不支持角色。
- **会话查找 2.0（v0.9.24 ②-2）**：查找范围扩到思考过程、引用摘录、工具调用名/参数与工具结果，命中显示字段与片段；归档命中显示字段/片段（最多 20 条）。
- **点击账本（v0.9.24 ③-1）**：按标签页内存记录最近 30 次主框架点击（选择器/文本/链接 host+path），跨导航保留、不记录输入值与密码/支付/验证码区域；站点面板可存为工作流草稿（换页自动插 navigate）或清空；桥 `/page/clicks`、`/page/clicks/draft`、`/page/clicks/clear`。
- **Webhook 触发（v0.9.24 ④-1）**：任务可设 Webhook 触发器——本机 127.0.0.1 监听（默认 8797，占用回退 8796/8795）、每任务独立 token（可轮换）、请求体 ≤16KB 作为 UNTRUSTED 上下文；任务编辑器和任务卡显示 URL 与复制；桥 `/agent/tasks/webhook/rotate`、`/agent/tasks/triggers` 增加 webhook 状态/URL。
- **后台作业时限设置（v0.9.24 ④-2）**：设置 ▸ 通用 ▸ Background 可调无进展超时、作业最长时限与审批等待超时（写入既有偏好键，读取时钳制异常旧值）；桥 `/settings/background-limits`。
- **视频去闪烁（v0.9.24 ⑤-1）**：VideoPro 片段可分析逐帧亮度闪烁并写回增益序列，合成器逐帧应用（±20%×强度、3 点加权平滑、淡入淡出跳过）；桥/工具动作 `deflicker {id, strength}`，state 输出摘要，工程保存保留。
- **动图导入为帧序列（v0.9.24 ⑥-1）**：打开 GIF/APNG 多帧图时每帧成为图层（首帧可见）并写入帧序列，帧动画导出按该序列出帧（上限 120 帧）；普通静态图路径不变。
- **表格结构编辑进查看器（v0.9.24 ⑦-1）**：xlsx 查看器新增「结构…」sheet：按选区合并/取消合并、列宽与清除、行高与清除、冻结行列、添加/移除超链接；原地写回（.bak + unzip -t）并刷新显示；有未保存单元格编辑时要求先保存。
- **DOCX 段落插入与删除（v0.9.24 ⑦-2）**：editDocument 新增 `docxOps`（insertBefore/insertAfter/delete，仅顶层纯文本正文段，批量原子）、桥 `/documents/docx/paragraph-ops`，段落编辑 sheet 提供在上方/下方插入与删除；插入复制锚点 pPr、写前 .bak、写后重读/zip 校验。
- **鼠标手势自定义（v0.9.24 ①-1）**：设置 ▸ 手势可编辑轨迹→动作映射（12 个动作：前进/后退/刷新/新建/关闭/重开关闭标签/滚到顶底/缩放/复制 URL），支持右键拖拽录制与恢复默认；超级拖拽 handler 无条件挂到所有标签，打开开关后已有标签立即生效；桥 `/settings/mouse-gestures`、`/diag/mouse-gesture`。
- **平滑滚动（v0.9.24 ①-2）**：可选设置（默认关，对新开标签生效）——只平滑鼠标滚轮，时长 180/280/400ms 三档；触控板小增量、Ctrl+滚轮、输入框、内层滚动容器与 reduced-motion 保持原生。
- **递增的格式提取（v0.9.24 ⑫-1）**：Rust extract 新增 Apple Mail `.emlx`（首行长度+尾部 plist 剥离后复用 eml 解析）与 OOXML 宏/模板家族（.docm/.dotx/.dotm、.pptm/.ppsx/.potx/.potm、.xltx/.xltm）；readDocument/readPresentation 路由同步。


## [v0.9.23] - 2026-12-15
### Fixed

- **裁剪覆盖层跟随文档状态（v0.9.23 ⑧-1）**：重新进入裁剪工具或经工程恢复/桥设置 cropRect 时，画布立即显示已有裁剪框与暗化外部，不再需要先点一下。
- **音频处理检查器不再被窗口底边裁掉（v0.9.23 ⑧-1）**：检查器改为向上弹出并可滚动（最高 560pt），开启降噪/噪声门/EQ/压缩/限制后所有控件都能看到和点到。
- **助手消息操作行去掉重复的复制按钮（v0.9.23 ②-1）**：v0.8.31 遗留的同排两个 CopyChip 已移除。

### Changed

- **PSD 导出与逐帧动画跟随非破坏裁剪（v0.9.23 ⑧-2）**：PSD 的页尺寸、图层位图、栅格/矢量蒙版与调整层，以及 GIF/APNG 每帧，均按文档 cropRect 输出。

### Added

- **回复保留多个版本（v0.9.23 ②-1）**：重新生成不再删掉上一版答案，每轮最多保留 4 版；气泡下方出现「‹ 2/3 ›」切换条，「对比…」打开两栏并排 + 行级差异的对比面板，可交换左右、直接选用某一版；只有选中的版本进入下一轮对话与导出。
- **会话可以导出/导入 JSON（v0.9.23 ②-2）**：会话列表右键「导出 JSON…」、头部「导入会话…」。导出含工具调用、引用、回答版本与用量；导入按新 id 重映射生成新会话（同一文件导两次不会串），20MB / 5000 条上限，坏文件/未来格式拒绝。
- **划词动作可自定义（v0.9.23 ③-1）**：设置 ▸ 划词动作可启停、上下排序、改标题/提示词或新增自定义动作（提示词用 {selection}），超过 5 个收进「更多」；自定义动作与改过提示词的内置动作把渲染后的提示词作为用户消息发给 Agent。
- **定时任务支持每月/一次性与多前驱（v0.9.23 ④-1/④-2）**：任务可每月（1–28 日 + 时间）或只运行一次（触发后自动禁用）；任务可依赖最多 5 个前驱，全部成功后才触发并合并它们的输出（{{prev.<task>.output}}），前驱失败/超时会写明原因并跳过。
- **音视频联动与图片序列（v0.9.23 ⑤-1/⑤-2）**：VideoPro 片段可链接成组，移动/裁边/分割/删除成对跟随（分割成左右两组），片段角上有链环标记；一个编号 PNG/JPG 文件夹可按 1–60 fps 作为等长图片序列导入。
- **矢量形状布尔（v0.9.23 ⑥-1）**：两个矩形/椭圆/路径形状可做并集/差集/交集/排除，结果烘焙成新的路径形状层（原形状隐藏，一步撤销，不可拆回）。
- **XLSX 条件格式可写回（v0.9.23 ⑦-1）**：查看器「条件格式…」可加/删色阶、数据条、图标集、单元格比较与前 10 项规则并写回；未知规则保留，dxf 追加、.bak 与 zip 校验；Agent editDocument 新增 op:"conditional"，桥 GET/POST /documents/xlsx/conditional。
- **PDF 压缩（v0.9.23 ⑦-2）**：查看器导出菜单「压缩…」，三档——150 dpi / 96 dpi 栅格（文字变图、不可搜索）与保留文字的结构档；输出为新文件，报告页数与节省比例，源文件永不修改。
- **阅读列表批量离线缓存（v0.9.23 ①-1）**：面板「全部离线缓存」按并发 2 抓取（失败重试一次，已缓存/已删除跳过），显示进度与失败标记；新增「自动缓存新条目」开关。
- **DPP 逐动作拒绝（v0.9.23 ⑩）**：可对某站点的 DPP 页面动作持久化 deny（压过 allow，闸门在站点授权之前直接拒绝）；桥新增 /dpp/action-approvals/deny。
- **邮件附件可落盘（v0.9.23 ⑫-1）**：readDocument 的 .eml/.msg/.mbox 新增 saveEmailAttachments 工具与桥 /documents/email/attachments，把附件写到目录（文件名消毒、重名 -1、绝不覆盖），回执列出 name/size/path；新增 Rust 测试。


## [v0.9.22] - 2026-12-14
### Changed

- 工具权限从两态升级为三态（总是允许 / 询问 / 禁用）：能力页逐工具选择，桥 /approvals/policy/mode 同步（v0.9.22 ②-1）
- 后台自动化实例的意外前台占用探测改到后台 20ms 轮询，占住时长从 50–135ms 降到 <50ms（v0.9.22 ⑧-5）


### Fixed

- 网络监控读体不再 clone 响应：fetch 读完响应体后 window.open / share / 全屏 / 播放的手势保留；没人读的响应在面板标「未被页面读取」（v0.9.22 ⑧-1）
- 补齐 200+ 条中文/繁体界面文案（What's New、视频多轨、表单预览、作业/原生消息/图片透视等）；本地化闸门扩展到 LabeledContent/Toggle/Picker/Section/Menu、.help、无障碍标签与 String(localized:)，新增显式豁免表（v0.9.22 ⑧-2）
- 定时任务可以跑多步作业链：jobTemplate 带 steps 时走 JobChainRunner，不再只执行第一步（v0.9.22 ④-1）
- PPTX 查看器导出 PDF/HTML 现在带上幻灯片图片（此前导出把 imageData 置空、图片全丢）；新增桥 /documents/presentation/export-pdf（v0.9.22 ⑦-2）
- PPTX 查看器在窄窗（<1020pt）把低频按钮收进「更多」菜单，默认 900pt 宽不再截断（v0.9.22 ⑧-3）
- 发布包 zip 改用 ditto --norsrc 并在 CI 断言无 AppleDouble（._）条目：命令行 unzip 解包不再破坏签名封印（v0.9.22 ⑧-4）






### Added

- 页面操作账本：Agent 改过的表单/正文跨导航保留，可撤销、可重做，审计面板与站点弹层可见改了哪些字段（v0.9.22 ③-1）
- 消息引用：气泡上可引用某条消息再问，引用块只进请求副本、落盘正文保持干净；桥 /agent/send 支持 quote，导出为 blockquote（v0.9.22 ②-2）
- 工作流也能被事件触发：文件夹 / 订阅 / 深链触发器可以直接拉起已录制的工作流（桥与 scheduleWorkflow 工具都接受 trigger）（v0.9.22 ③-2）
- 作业链新增 Agent 提示词与本地通知步骤；命令步支持 attempts/retryOn；链停止时发通知（v0.9.22 ④-2）
- XLSX 条件格式只读渲染：色阶 / 数据条 / 图标集 / 单元格比较（含 dxf 填充）在表格查看器里显示；新增桥 /documents/xlsx/conditional（写回顺延）（v0.9.22 ⑦-1）
- VideoPro 音频噪声门：阈值以下压到 Range、attack/release/hold 可调，对白/播客预设带门限；渲染链路跨块保持状态（v0.9.22 ⑤-2）
- ImagePro 非破坏裁剪：cropRect 只改文档级裁剪（导出/批量按它裁），可撤销、可重裁、工程保存往返；flattencrop 才真正改画布（v0.9.22 ⑥-1）
- 上次没有正常退出时给出恢复提示（恢复了多少标签、可从新开始或不再提示）；桥 /startup/recovery 同步（v0.9.22 ①-1）
- 退出时可自动清除浏览数据（Cookies/缓存/localStorage/IndexedDB/会话存储）：退出前执行、2 秒兜底，被中断则下次启动补清；隐私设置页与桥 /settings/clear-on-quit 同步（v0.9.22 ①-2）
- Rust 提取器新增 mbox 邮件归档：按 mboxrd 切分消息、还原 >From 转义、复用 eml 的 MIME/附件解析，readDocument 直读 .mbox（v0.9.22 ⑫）











## [v0.9.21] - 2026-12-14
### Changed

- **封闭实例的提醒 / 日历改走文件替身（v0.9.21 ⑧-3）**：以 `--data-dir` 启动的实例此前一律回「未授权」，提醒 / 日历工具完全用不了，相关检查只能跳过。现在读写 `<dataDir>/eventkit.json`（随数据目录删除），不弹系统授权窗，也绝不碰真机的提醒事项与日历。「命中唯一才动手」、多条列候选、回执文案与真机是同一份代码（`EventBridgeLogic`），真机与替身只差存取；桥 `GET /system/integrations` 响应新增 `backing`（eventkit / file）。真机路径的回执与纪律不变。

### Added

- **幻灯片的界面入口（v0.9.21 ⑦-1a）**：PPTX 查看器每页卡片的 ⋯ 菜单与右键菜单可以复制 / 隐藏 / 显示 / 上移 / 下移 / 删除（删除先出确认框，写明节、自定义放映与跳页链接不会跟着更新）；隐藏的页在卡片上带「隐藏的幻灯片」标记并变淡，导出 Markdown / PDF 时跳过；改动**原地保存**，同目录留 `<名字>.pptx.bak`；「导出 Markdown…」改走另存面板。
- **PDF 安全入口进导出菜单（v0.9.21 ⑦-1b）**：查看器头部的导出菜单新增「导出涂黑副本…」「添加水印…」「设置打开密码…」。导出涂黑副本前有确认框，写明只有矩形工具画出的矩形会被涂黑、被涂的页整页重绘成图片；一个矩形都没画时直接提示「先画矩形」，不会导出一份什么都没涂的文件。水印与密码是面板（内容 / 不透明度 / 角度 / 字号；密码只用来写出这份副本、不保存，两次输入不一致时按钮禁用）。
- **Markdown 工作台的查找栏与字数（v0.9.21 ⑦-1c）**：⌘F 或工具栏按钮打开查找栏——大小写 / 整词、上一个 / 下一个、替换 / 全部替换，命中处高亮、当前项另一种颜色，全部替换是一步撤销；状态栏显示字数 · 字符数 · 行数。源码编辑器换成 `NSTextView` 封装（撤销、拼写检查保留；智能引号 / 破折号替换关掉——Markdown 源码里的 `--` 与直引号是内容）。
- **作业链看得见、断了能续（v0.9.21 ④-1）**：多步任务链（任务模板的 steps）此前只在内存里推进——停在哪一步、为什么停都看不到，某一步失败后只能从头再来，应用一退出整条链就没了。现在作业面板顶部有「任务链」一段：每条链一张卡片，写着状态、每一步的进度圆点与停因，展开能看每一步的类型 / 状态 / 参数并点进对应任务；停住的链有「从第 N 步继续…」，运行中的可以取消整条链（不再推进，当前步骤是命令作业的一并取消）。续跑只从停住的那一步开始，**已成功的步骤不重跑**；确认框里能直接改这一步的参数（例如把写错的输出格式改对）。起不来的一步在卡片上是红叉。Agent 侧新增 `listJobChains`（只读：每步状态、停因、续跑点）与 `resumeJobChain`（按 chainID 或名字续跑，可带补丁）；起链后某一步失败时回执直接写明怎么续，链在后台停住时发起会话里也会补一条说明（停在哪一步、为什么、怎么续）。链记录落盘（本地，最近 20 条 / 7 天）；退出时还在跑的链下次启动标成「应用重启导致中断」，同样能续；启动即失败的步骤（可执行文件解析不到等）也能接上，不会让链永远停在「运行中」。桥：`GET /jobs/chains`、`POST /jobs/chains/resume|cancel`。
- **工具可以逐个关掉（v0.9.21 ②-1）**：不想让 Agent 碰某个工具（`runCommand`、`downloadMedia`、某个 MCP 工具）时，此前只能在审批卡上点一次拒绝，或者去开白名单模式——「Agent 能力」页只能看、不能管。现在每个工具的行尾有一个开关：关掉 = 这个工具一律拒绝，打开 = 恢复可用（站点级的规则不动；原本设过"总是允许"的工具，关掉再打开后放行还在）；关着的行变淡并写明后果，标题栏出现「已禁用 N」，点它只看被关掉的工具。被关掉的工具**不进请求**（从下一次请求起生效）：模型的工具表、系统提示词里的工具索引、子代理、`listTools` 与 `/tools` 里都查不到它；在飞的旧请求里还带着它时照样被拒，回执会让模型如实告诉你"这个工具已被关掉"。关掉 `askUser`（Agent 就没法再提问）或 `useTools`（精简出去的工具回不来）之前会先确认。规则只在本机生效，不同步。
- **可以拦掉没有点击就弹出的窗口（v0.9.21 ①-1）**：设置页「网页内容」新增「拦截弹窗」——打开后，页面没经过你的点击就弹出的窗口（广告弹窗、跳转标签）由引擎直接拦下，与 Safari 的默认行为一致。**默认为关**：独立小程序实测，点击之后还要等服务器返回、读完数据才开窗的登录流程（XHR、1 秒以上的定时器、读完 `fetch` 响应体）在拦截下会打不开；这类站点在站点面板里点「本站始终允许」即可，不用刷新、也不用关设置。有弹窗被拦时站点面板多一行「已拦截 N 个弹窗 · 本站始终允许」，站点自己的「拦截弹窗」规则仍然优先。
- **字幕、Jupyter 笔记本、日历与联系人也能直接读了（v0.9.21 ⑫）**：`readDocument`（以及随包 Rust 提取器 `document`）新增四种纯文本格式——字幕 `.srt` / `.vtt` / `.ass` / `.ssa`（带时间戳的对话稿：时间归一、多行并成一句、ASS 样式标签与 VTT 的 cue 设置去掉、`<v 说话人>` 保留成「说话人:」、卡拉 OK 拆块合并、GBK 系编码兜底）、Jupyter 笔记本 `.ipynb`（按单元格展开：markdown 原样、代码套围栏、流输出 / 执行结果 / 错误跟在后面，图片输出跳过）、日历 `.ics`（事件的时间 / 标题 / 地点 / 组织者 / 参与人 / 重复规则 / 描述，时区名如实附上、折行与转义还原）、联系人 `.vcf`（姓名 / 组织 / 头衔 / 电话 / 邮箱 / 地址 / 备注，vCard 2.1 的 quoted-printable 与 CHARSET 按标签解码）。这些格式也能作为对话附件带进来。
- **工作流的步骤能改了（v0.9.21 ③-1）**：录好的工作流以前只能整条重录或删掉。现在面板每行多一个铅笔「编辑步骤」：列出每一步的类型与摘要，选中后能改选择器（每行一个，按顺序尝试）、填的值、导航的 URL、备注，能标「敏感」（标上就清空值、之后也不允许保存值），上下移动、删除、插入（只能插打开页面 / 等页面 / 按键三种——点击与输入仍靠录制）。保存时整份校验：任何一步不合法就整份不保存并说明原因；回放与定时任务下次运行自动用新步骤。桥 `POST /workflow/edit` 与界面同一套校验。
- **口播能降噪了（v0.9.21 ⑤-1）**：音频处理链最前面多了一级「降噪」（谱减法，接在 EQ 之前，默认关——音乐和非平稳噪声容易出「水声」，听感交给你）：强度 0–100%，人声 / 播客预设自带 40%。底噪从最安静的若干帧估计，不是「开头半秒」——一上来就说话的录音不会把语音当噪声减掉。渲染管线为它重写了分块处理（谱减要跨块保留重叠，输出固定 4096 帧自己算时间戳），EQ / 压缩 / 限制照旧。
- **逐帧动画能导出 GIF / APNG 了（v0.9.21 ⑥-1）**：把每个图层当一帧（隐藏的图层不算帧），导出菜单新增「导出逐帧动画…」：选 GIF 或 APNG、帧顺序（自下而上 / 自上而下）、每帧时长（0.02–10 秒）、无限循环或指定次数（最多 120 帧，超出请拆分文档）。GIF 只有 256 色（本机有 ffmpeg 时先做调色板量化，颜色更好），要完整色彩与透明就用 APNG；动图 WebP 本机系统编码器不支持，不提供。渲染只取该图层本身，不叠加其它层、不含实时预览。
- **能只把一句话加粗了（v0.9.21 ⑦-2）**：改合同时要把某一句话加粗 / 加下划线，此前只能整段改文字（整段套第一个 run 的格式）。现在 `editDocument` 多了 `op:"format"`（桥 `POST /documents/docx/format` 同一套）：按段落序号 + 出现序号定位一段文字，把覆盖到的 run 拆成前 / 中 / 后三段，只给选中的那段落粗体 / 斜体 / 下划线（可关掉），段内其它文字与格式、各 run 的其它属性都原样保留。带制表符、脚注、超链接、图片、域代码或修订的段落仍只读；写回前留 `.docx.bak`，重打包后校验压缩包完整。
- **订阅源任务能只看关键词了，定时任务也能按时区跑了（v0.9.21 ④-2）**：订阅了高频源时，触发任务可以只对标题 / 摘要里含关键词的新文章生效——一个或多个关键词、任一命中或全部命中任选；被滤掉的新文章不触发、任务卡显示「已滤掉 N 篇」。定时任务（每天 / 每周）多了一个时区设置：填 IANA 标识（如 `Asia/Shanghai`）就按那个时区算"每天 09:00"，留空仍是本机；不认识的标识会回退本机并在任务上标出来。创建表单、任务卡、桥与 `scheduleTask` 工具都支持这两项。
- **填表前先按字段类型校验（v0.9.21 ⑩）**：Agent 填表（`fillForm`）现在可以给每个字段带上语义类型——邮箱、电话、链接、日期、数字、布尔；声明的类型会先校验值，填错（`not-an-email`、`2026/01/01` 这类）直接报出「哪个字段、期望什么、实际什么」、一个字段都不填，让模型自查重填，而不是把错值写进页面。不声明类型的字段照旧不校验。













### Fixed

- **计划卡编辑不再丢步骤说明（v0.9.21 ②-2）**：「编辑后执行」只改得了每步概要，此前按行重建会把原计划的 `detail` 全部丢掉；现在编辑后的步骤与原计划按概要对齐——改了措辞的仍是同一步并带回原说明，删行/加行不串位，新增的行不带说明；桥 `/agent/plan/resolve` 的 edit 同样受益。
- **子进程等待不再可能永久挂起（v0.9.21 ⑧-1）**：`zipFiles`（ditto，120 秒上限）、`analyzeMedia`（ffprobe，30 秒）、页面朗读导出（afconvert，按输入时长）、新标签页「压缩为 zip」、下载回执探测（ffprobe）都改成有界等待——超时先 terminate、两秒后 SIGKILL，并在等待期间排空输出管道（此前输出超过 64KB 会写满阻塞成假超时）；打包、探测与压缩改到后台执行，不再卡住界面；端上 Rust 扩展宿主的读线程在管道关闭后最多再等 10 秒。被终止的打包不留半成品。
- **Markdown 查找替换在含 `İ` 等字符的文件里偏移错位、替换会崩（v0.9.21 ⑦-1c 修复中实测）**：大小写不敏感查找此前在 `lowercased()` 副本上扫描，却把偏移用在原文上——`İ` 小写后多一个码元，其后的匹配整体错一位，落到原文末尾之外时 `/markdown/replace` 抛 `NSRangeException`（`try?` 接不住）。改为在原文上做大小写不敏感扫描，偏移恒为原文的 UTF-16 单位。
- **幻灯片与 PDF 查看器里十条文案在中文界面下仍是英文（v0.9.21 ⑦-1）**：「Edit Text…」「Export PPTX…」「Theme colors」等键此前没进字符串目录（目录闸门对"键本身缺失"不报），补齐简繁中文。
- **PDF 查看器的状态提示不刷新（v0.9.21 ⑦-1b）**：加密 / 已锁定 / 带签名域的 PDF 上，导出被拒绝的原因一直显示不出来——查看器用 `@State` 持有模型，界面不观察它的变化。
- **导出涂黑副本会把没画矩形的页也重绘成图片（v0.9.21 ⑦-1b）**：现在只重绘有矩形批注的页，其余页原样保留。
- **桥 `/markdown/*` 返回的 `content` 被去掉了首尾空白（v0.9.21 ⑦-1c）**：现在原样返回，桥上的字数统计与界面一致。
- **测试实例不再占住用户的前台（v0.9.21 ⑧-4）**：以 `--automation` 后台启动的实例，此前会被系统偶发地带到前台（弹出对话框时），发版冒烟等检查把实例切到前台后也从不归还。现在后台启动的实例不借用就拿不住前台——成了活动应用会立刻还回去（实测 50–135 毫秒）；检查要前台一律走借用、用完归还（桥 `/state.focus` 报意外激活的次数与最长占用）。
- **PPTX 的「隐藏页」标记写错了位置（v0.9.20 ⑦-1 的缺陷）**：「隐藏幻灯片」把标记写在了 `presentation.xml` 幻灯片清单的条目上——规范里那里只有编号与引用，PowerPoint / Keynote 既不认、也不把自己的隐藏页写在那里；结果是隐藏过的页在别的软件里照常放映，别的软件隐藏的页在这里读不出来。现在标记写在幻灯片部件自己的根元素上（规范位置），两边都认；v0.9.20 写过的文件仍读得出隐藏页，经任意一次结构操作（复制 / 移动 / 删除 / 隐藏 / 显示）自动改成规范位置。
- **作业面板开着时应用退不出去（v0.9.21 做 ④-1 时发现，既有缺陷）**：作业面板是挂在主窗口上的 sheet；它开着超过两三秒后，⌘Q、桥退出、更新后重启、SIGTERM 全部被 AppKit 静默中止（日志里只有一行 "App termination blocked by modal sheet"），而此前"退出前先收掉 sheet"的代码写在 `applicationShouldTerminate` 里——那一步根本走不到。现在退出入口先收掉挂着的 sheet 与模态框再终止，菜单里的「退出」也改走同一个入口（与 ⌘Q 是同一项）。
- **站点「拦截弹窗」规则管不到 `target=_blank` 链接（v0.9.21 ①-1 补漏）**：这条规则从 v0.8.80 起只管 `window.open`——页面里 `target=_blank` 的链接走的是导航策略里"直接开标签"的捷径，设了拦截照样开标签。现在这条捷径也查站点规则，拦下时计入「已拦截」。












## [v0.9.20] - 2026-12-13
### Added

- **先计划后执行（v0.9.20 ②-1）**：`/plan on|off|once` 或桥 `/agent/plan/mode`；模型先 `proposePlan` 出计划卡（标题 + 步骤 + 备注），未批准前**副作用工具被硬闸拦下**（只读工具与 proposePlan 以外一律 `Error: plan mode`）；计划卡可批准执行 / 编辑后执行 / 拒绝，10 分钟无人处理自动失效；`once` 只对下一次计划生效。
- **会话工作目录（v0.9.20 ②-2）**：`/cwd <路径>` 或桥 `GET/POST /agent/cwd` 指定本会话的默认目录（`runCommand` 在那里执行、提示词环境行同步）；无效路径拒绝且不改现状，`/cwd off` 清除回到 Agent 工作区，设置随会话文件落盘。
- **RSS/Atom 新文章触发任务（v0.9.20 ④-1）**：定时任务的触发类型新增「订阅源」——抓取到新文章时按任务投递，上下文只带标题/链接/摘要（不可信块 + 污点登记），首抓不触发、无新文章不重复、默认 900s 节流；任务编辑器加事件触发区（文件夹/深链/订阅源），桥 `POST /feeds/refresh` 支持按需抓取，未订阅的源被拒绝。
- **PPTX 幻灯片结构（v0.9.20 ⑦-1）**：复制/重排/删除/隐藏/显示页，全部基于放映顺序（1 起），输出必须新文件（源不变）；复制页共享媒体与母版、不继承备注，删除同步 rels 与 [Content_Types].xml；桥 `POST /documents/presentation/structure`（响应含每页 hidden 标记）。
- **PDF 安全收尾（v0.9.20 ⑦-2）**：真涂黑（被涂页栅格化+黑块，区域内文字真没了）、文字水印（逐页平铺，内容/透明度/角度/字号可调）、打开密码（PDFKit 标准加密）；三者输出必须新文件、源不变、拒绝覆盖与已加密/锁定/带签名域；桥 `POST /pdf/redact|watermark|encrypt`（密码不进日志）。
- **Markdown 工作台查找替换与字数（v0.9.20 ⑦-3）**：`MarkdownEditCore`（大小写/整词查找、全部替换、CJK 按字 + 拉丁按词的字数）进 harness；桥 `POST /markdown/find|replace|stats`（replace 走 MarkdownDocumentIO，保留 .bak）。查看器 ⌘F 浮条与状态栏字数下一轮接 UI。
- **视频场景检测核心（v0.9.20 ⑤-1，进行中）**：`SceneDetectCore`（帧差分 → 中位数+MAD 自适应阈值 + 最小间隔 + 置信度，分段边界计算）进 harness；采样与 `scene` 命令接线下一轮完成。
- **视频场景检测（v0.9.20 ⑤-1）**：`scene {clip, op: detect|split}`——采样帧差分（4fps、64×36 灰度）→ 中位数+MAD 自适应阈值 + 最小间隔 → 切点与置信度；split 按降序切段（原 clip id 保留在左侧），一个 commit 可撤销。视频编辑器工具描述与桥 `/video/edit` 披露 scene。
- **ImagePro 图层自动对齐与堆栈合成（v0.9.20 ⑥-1）**：`LayerStackCore`（全窗 SAD 对齐 ±24px + 精扫、置信度与方差守卫、mean/median/max/min 模式逐像素合成）进 harness；文档层命令（多选图层 → 自动对齐 → 堆栈为新图层，一次 undo）下一轮接线。
- **ImagePro 图层自动对齐与堆栈合成（v0.9.20 ⑥-1）**：多选图层 → `layer op:"stack"`（mode mean/median/max/min/sharpest，align 可关）——全窗 SAD 对齐（±24px）、逐像素合成一个**新图层**（原图层不动、一次 undo）；纯色/低纹理基准正确拒绝。










### Fixed

- **锁弹层的站点设置区没有左右内边距，底部两行还被弹层裁掉（用户实测）**：整块内容统一 16pt 内边距、宽 352；内容改为可滚动并限高 600pt——此前 916pt 高，配合异常高的行会把「清除本站覆盖 / 清除本站数据」裁在弹层下沿、点不到。


## [v0.9.19] - 2026-12-12
### Added

- **挂起标签恢复根因修复（v0.9.19 ①-1）**：切回挂起标签不再把 `interactionState` 灌回活 webview（WebKit 会把随后的 `DidSameDocumentNavigationForFrameViaJS` 判为无效 IPC 并终止内容进程）。恢复改为 `go(to: backList.last)` 或按 URL 重载，交互状态只给新 webview；崩溃诊断区分 `restoreRace`，挂起期退出不再误报。
- **HTTP Basic/Digest 认证（v0.9.19 ①-2）**：页面内提示输入凭据，按会话复用（`URLCredentialStorage` `.forSession`），桥可查询/应答挂起质询。
- **按站点暂停广告拦截（v0.9.19 ①-3）**：站点弹层开关与 `POST /site-settings/adblock`，导航提交时摘掉/加回本站的广告与追踪规则表，不影响社区过滤列表与全局开关。
- **扩展 API 兼容（v0.9.19 ①-4）**：`tabs.query` 按 active/currentWindow/url/title/status 等过滤，快照补 `windowId`/`status`；`rpc` 支持尾随回调与 `runtime.lastError`，tabs/storage 方法转发参数与回调。
- **文件附件进对话（v0.9.19 ②-1）**：PDF/Office/表格/代码/文本按类型提取，包成不可信块；图片沿用图片管线；桥 `/agent/send` 支持 attachments，附件元数据回显。
- **会话级模型钉选（v0.9.19 ②-2）**：每个会话可钉自己的模型档案，侧信道与主请求按钉选/回退/活动档案解析。
- **页面撤销 v3（v0.9.19 ③-1）**：单字段 fill/select/setChecked 与 pageAction 填充步骤纳入双世界 journal，用户可从动作面板或桥撤销。
- **事件触发器 v1（v0.9.19 ④-1）**：定时任务支持文件夹监控与 `desire://task/<名称>` 触发，带去抖/节流与用量预算。
- **网页高亮补全（v0.9.19 ③-2）**：跨文本节点锚点（quote+prefix/suffix）、备注、右键改色/删除、摘录库 webHighlight；桥 `POST /annotations` 与 Agent 工具 `annotatePage`。
- **VideoPro 音频处理链（v0.9.19 ⑤-1）**：片段级 EQ（低架/峰值/高架）、压缩器、限制器，导出时离线渲染；人声/播客/音乐预设与旁路。
- **ImagePro 图层滤镜栈（v0.9.19 ⑥-1）**：每层最多 8 条滤镜，支持重排/开关/删除，旧 `proFilter` 自动折成一栈。
- **XLSX 结构读写（v0.9.19 ⑦-1）**：合并单元格、冻结窗格、列宽/行高、超链接解析与写回，输出新文件或原地 `.bak`，其余工作表逐字节保留。
- **文档内嵌图片（v0.9.19 ⑦-2）**：DOCX 内嵌图片在查看器显示并可替换（同/异扩展名分别覆盖或补 rels/Content-Type）；PPTX 显示缩略图并提供替换入口。
- **DPP 正确性与对账（v0.9.19 ⑩）**：数组/字符串 undo 均解码，`loginURL`/`revisedAt` 编解码，schema/步骤清单单一来源，SDK 三份产物一致并由一致性闸门守住。
- **本地化闸门补盲（v0.9.19 F5）**：插值键按骨架匹配纳入检查、Text/Button/Label 字面量必须入目录，补齐缺失中文并删除 65 条 ja。

### Fixed

- **切回标签“渲染进程崩溃”**：根因是恢复方式而非 WebKit 缺陷（见上）；同批修正挂起/空白页退出误报“已自动恢复”。
- **DPP 动作丢失**：页面归一化器对已是字符串的 `run/undo` 再次 `JSON.stringify`，Swift 解码失败；已加 `typeof` 守卫。
- **PDF 可搜索副本取错文件 / 批注列表混入表单控件 / 导出 PDF 一页长页**：分别改为当前模型 `fileURL`、排除 Widget、A4 分页。
- **XLSX 改错行、PPTX 改错页、DOCX 段落附带损伤**：物理行号映射、放映顺序编号、制表符/超链接等段落只读护栏。
- **Safe Browsing 误拦国家域名**：`google.com.hk` 等经 PSL 公共后缀判定放行。
- **下载完成 UI 卡住**：WKDownload 回调移到进程级 `WebKitDownloadRelay`，切标签不再丢进度。

### Changed

- **测试与文档**：harness **6754 项**、`tests/targeted.json` **164 个改动面**、本地化 **6922 键**；新增定向区 video-audio-fx、image-filter-stack、xlsx-structure、docx-images、site-adblock、page-highlights；`check-localization-coverage.py` 覆盖插值骨架与界面字面量；`scripts/release.sh` 增加版本同步断言；DPP 一致性闸门覆盖 schema/字段/步骤/SDK 三份产物。Debug clean 零警告。

## [v0.9.18] - 2026-12-12
### Added

- **扩展后台事件唤醒队列（v0.9.18 ①-1）**：`ExtensionEventQueueCore` 提供 TTL 30s、每插件 50 条、单条 16KB 的有界 FIFO；`PluginBackgroundRuntime` 在宿主未就绪/重建窗口把 commands/contextMenus/alarms/storage 事件入队，监听重新注册后按序补投，500ms 兜底 flush；`/webext/pending-events` 只回计数，DEBUG `/webext/suspend-background` 可复现。
- **本地同形域名规则（v0.9.18 ①-2）**：`HomographCore` 按 RFC 3492 解码 punycode、折叠西里尔/希腊混淆字符；Safe Browsing 本地规则在官方域放行后命中 `xn--80ak6aa92e.com` 这类仿冒并给出 `lookalike of apple` 诊断，合法 IDN 放行。官方域 + 国家公共后缀（`google.com.hk`、`amazon.com.au`）经 PSL 判定放行，`google.com.evil.cn` 仍拦。
- **长会话关键事实保全（v0.9.18 ②-1）**：`CompactionRetentionCore` 从被裁工具结果/参数提取路径、URL（去 query）、UUID、订单/任务编号，每类 4 条、总 12 行、去重；压缩摘要追加保留段，`/agent/messages` 回显 `retentionCount`，上下文芯片显示条数而不回显原文。
- **页面编辑可逆 v2（v0.9.18 ③-1）**：`page-edit-journal.js` 记录 contentEditable 的 innerHTML 快照（≤8KB，超限降级 text-only 并标记），与表单共用批次；恢复前比较当前快照，用户改过即 conflict 不覆盖；密码/支付/OTP 字段不记录，导航清空。
- **任务模板导入导出（v0.9.18 ④-1）**：`JobTemplateShareCore` 版本化信封 `{version:1,templates}`，校验名称/工具/argv/步骤上限（20）、拒绝 shell 工具；keep/both/replace 三种同名策略；桥 `POST /jobs/templates/export|import` 只回计数/名称，模板面板 “Export…/Import…” 预览后确认，导入不自动运行。
- **VideoPro 贝塞尔 rotoscoping（v0.9.18 ⑤-1）**：`RotoMaskCore` 支持 3–32 点闭合路径、最多 240 帧、同点数线性插值/不同点数按周长重采样，`smooth` 用二次贝塞尔；`ClipMaskCore.Mask.pathKeyframes` 可选编码；命令 `editVideoPro mask op:set|keyframe` 与合成器路径栅格化，`frame` 可渲染验证。
- **ImagePro 矢量蒙版（v0.9.18 ⑥-1）**：`VectorMaskCore` 归一化路径（3–64 点、左上原点）、羽化/反转、栅格化灰度蒙版；`ImageEditorLayer.vectorMask` 非破坏、`.desimage` 持久化；合成前先按路径裁剪再走栅格蒙版/效果；PSD 导出拍平为栅格蒙版并提示，不写 vmsk。
- **PPTX 图片替换与主题色（v0.9.18 ⑦-1）**：`PPTXImageReplaceCore`/`PresentationImageReplacer` 替换既有 slide 图片，同扩展名覆盖 media、异扩展名新增 media 并改 rels/Content-Types；slide XML（xfrm/crop）逐字节不动，输出新文件；`GET /documents/presentation/theme` 读取 clrScheme，查看器显示主题色板。
- **PDF 表单创建（v0.9.18 ⑦-2）**：`PDFFormCreateCore` 校验文本/复选框字段（重名/rect/页数/上限 100），`PDFFormCreator` 用 PDFKit widget 写新文件并回读校验；加密/锁定/带签名域拒绝，源文件不变。
- **Rust HTML/MHTML 提取器（v0.9.18 ⑫）**：`document` 工具新增 `.html/.htm/.mhtml/.mht`，容错标签扫描输出标题/段落/列表/链接/表格/代码块，跳过脚本/导航噪声；MHTML 复用 MIME boundary/传输编码/charset 解码。

### Fixed

- **下载卡死（用户实测）**：WKDownload 的 delegate/进度/完成回调原挂在标签页 Coordinator 上，切标签后释放导致文件已下好但 UI 停在最后进度；新增进程级 `WebKitDownloadRelay` 强持有 WKDownload 并统一收尾，下载跨标签继续完成（定向 E2E 7/7）。
- **Google 打不开（用户实测）**：Safe Browsing 误把 `google.com.hk` 当“官方域嵌在别家域”拦截；改为 PSL 判定公共后缀后放行，Google 首页/搜索结果恢复。
- **搜索引擎切换要重启（用户实测）**：引擎变化后建议列表仍用旧 URL，新标签页的 `settings` 未观察；现在切引擎立即重建建议、`NewTabPage` 观察 Settings，菜单改用原生 Toggle 显示当前引擎 ✓。
- **渲染进程误报**：主动挂起 blank 页面后 WebKit 回收进程被记成崩溃，切回标签会弹“已自动恢复”；挂起期间/空白页的退出现在忽略，恢复时清横幅。
- **PPTX 追加图片页到无媒体目录的 deck 失败**：解包后先建 `ppt/media/` 再复制。

### Changed

- **测试与文档（v0.9.18）**：新增 10 个定向区（extension-event-queue、safe-browsing-homograph、page-edit-undo、job-template-share、video-roto、image-vector-mask、pptx-image-replace、pdf-form-create、download-tab-switch、sidecar 扩展）；harness 增至 **6569 项**，`tests/process-contract.sh` 覆盖“写入 → SIGKILL → 解码”的 N15 契约；`tests/targeted.json` 150 个改动面。What's New 增加 0.9.18 五条（三语），clean Debug 零警告；发版闸门 190 191/191、agent-eval 190/190、Release clean 零警告、perf 7/7、smoke 48/48 与云端双架构全绿。

## [v0.9.17] - 2026-12-11
### Added

- **普通页面消费授权（v0.9.17 ③-1）**：非 DPP 结账页上识别“支付/购买/下单”按钮与页面标注的合计金额，强制走 `PurchaseCore` 的单笔/日/月限额与审批卡；后台回合直接拒绝。`OrdinaryCheckoutCore` 只从 total/合计/应付等标注行取金额、歧义回退，检测不到不猜；设置页可开关/按 host 跳过，桥新增 `GET/POST /purchases/ordinary` 与只读 `POST /purchases/detect`。
- **破坏性动作围栏（v0.9.17 ③-2）**：`ActionIntentCore` 识别删除/发布/发送/提交/支付等按钮，Agent 的 click/clickAt 每次弹出确认（不提供 Always Allow/站点放行），审批卡显示命中词；`PageActionLedger` 记录 allowed/denied（内存 100 条），桥新增 `GET /agent/action-ledger`。普通保存/下一步/查看更多不拦。
- **常驻队列落盘与并发设置（v0.9.17 ④-1）**：等待槽位的后台回合写入 `jobs.residentQueue.json`（原子直写），重启/唤醒后 `ResidentJobCoordinator` 按原优先级/入队时间接管，运行中的作业仍由规格/检查点/租约恢复；设置页新增“同时运行的常驻作业”1–3，`/resident/status` 增加 maxConcurrent/running/queued/queue，桥新增 `GET/POST /resident/concurrency`。
- **Video 主体蒙版与跟踪（v0.9.17 ⑤-1）**：修复 `ClipMaskCore.Mask.subject` 只存不渲染——合成器现在按时间桶生成/缓存 Vision 前景蒙版（无主体回退形状蒙版）；新增 `format(rect...)` 人物跟踪（4 fps、≤60s、≤240 帧、EMA 平滑），`editVideoPro mask track` 写入关键帧，无人视频明确报 “No subject found” 且不写假帧。
- **XLSX 原生图表写入（v0.9.17 ⑦-1）**：`XLSXChartWriterCore`/`SpreadsheetChartWriter` 向既有工作簿插入 bar/line/pie 图表（chart/drawing/rels/Content-Types），输出新文件、保留未编辑 sheet 与公式；查看器新增 “Insert Chart” 菜单，桥新增 `POST /spreadsheet/chart`；3D/组合类型明确拒绝。
- **DOCX 作者侧修订（v0.9.17 ⑦-2）**：`DocxTrackChangesCore` 把简单纯文本段落写成 `<w:del>`/`<w:ins>`（作者/日期/唯一 id，保留首个 run 的 rPr），既有 accept/reject 可接受/拒绝；`POST /documents/docx/edit` 增加 `trackChanges`/`author`，表格单元格修订跳过（返回 `skippedCells`），写前 `.bak`、写后 `unzip -t`。
- **下载本地检查（v0.9.17 ①-1）**：`DownloadRiskCore`/`DownloadInspector` 读取 SHA-256、codesign、spctl 公证、quarantine 与 zip 成员，按扩展名/签名/隔离/伪装双扩展名分级（high/medium/low/unknown），不联网、不自动打开；下载行右键 “Inspect…” sheet，桥新增 `POST /downloads/inspect`。
- **扩展 commands 与媒体捕获闸门（v0.9.17 ①-2）**：解析 manifest `commands`（mac/default、修饰键归一、冲突丢弃），应用内快捷键派发 `commands.onCommand` 到扩展 background，插件面板显示快捷键；`chrome.commands` 只对声明者开放。WebRTC 开关在原有 peer/data 置空之外拦截 `getUserMedia/getDisplayMedia/enumerateDevices`（主框架 + iframe、不可配置），明确仍是 JS 层。
- **动态工具选择 v2（v0.9.17 ②-1）**：`ToolRelevanceCore` 按本回合用户文本做中英关键词→工具相关性排序，叠加页面类型/最近使用/最近失败；无命中回退 v0.9.15 静态披露，`useTools` 全量回退保留。
- **PSD 链接智能对象写回（v0.9.17 ⑥-1）**：`PSDLinkedObjectCore` 为带 `linkedPath` 的图层写 SoLd/lnkD 载荷（默认关的实验开关 `imagepro.psdLinkedMetadata`），自家 parser 可读回路径/文件名；Photoshop 真机兼容未验证。
- **Rust RTF 提取器（v0.9.17 ⑫）**：`document` 工具新增 `.rtf`，跳过 fonttbl/colortbl/info/pict 等组，处理段落/制表/`\uN`/`\'hh`（按 `\ansicpgN` 用 GBK/Big5/Shift_JIS/EUC-KR/Windows-125x 解码）；5 个 Rust 单测。

### Changed

- **测试与文档（v0.9.17）**：新增 ordinary-spend、destructive-fence、resident-queue、video-subject、xlsx-chart-write、download-safety、extension-commands、webrtc-media、docx-revisions-write 九个定向 E2E；harness 增至 **6430 项**；`tests/targeted.json` 142 个改动面。新增约 36 条三语字符串；XLSX/下载/扩展面板补 UI 入口。agent-eval 本版未新增用例；190/agent-eval/Release 闸门待发版前跑。

## [v0.9.16] - 2026-12-11
### Added

- **扩展配置页与资源 URL（v0.9.16 ①-1）**：扩展 manifest 的 `options_page`/`options_ui` 在独立窗口打开（`ExtensionOptionsWindow`），`runtime.getURL`/`openOptionsPage` 可用；`web_accessible_resources`（字符串与对象两种写法）经 `desire-war://` 只对白名单路径放行，扩展页走 `desire-extension://` 全量访问。无 manifest 的 `.safariextension` 包按 Info.plist 导入为 Plugin（不执行 `safari.*` 私有 API）。桥新增 `POST /plugins/options`，`GET /plugins` 回显 options/WAR/contentScripts。
- **content script 生命周期保真（v0.9.16 ①-2）**：manifest 的 `content_scripts` 按块解析 `matches`/`exclude_matches`/`run_at`/`all_frames`/`js`/`css`，支持 Chrome 匹配模式；`document_start`/`document_end` 分别注入，旧包在 `document_end` 迁移，`document_idle` 回退到 finish 后注入。
- **AirPlay 输出与 WebRTC 开关（v0.9.16 ①-3）**：媒体查看器与 VideoPro 接入 `AVRoutePickerView`（只承诺本地 AVPlayer，不承诺网页视频）；设置新增 WebRTC 开关，开启时在 `documentStart` 全框架把 `RTCPeerConnection`/`webkitRTCPeerConnection`/`RTCDataChannel` 置为 undefined，桥 `GET/POST /privacy/webrtc` 回显状态；明确是 JS 层开关，不是网络层 kill switch。
- **内置价目表与 ad-hoc 成本预演（v0.9.16 ②-1）**：`ModelPriceCatalogCore` 随包内置常见模型单价（按 provider/日期后缀归一），用户自定义价目优先；未知模型返回 nil 而不是猜价。`AdHocCostForecastCore` 按消息步数与工具轨迹给出多步 token/成本区间，面板成本 chip 与 `GET /ai/prices`（`resolvedSource`/`resolved`）同源。
- **记忆档案隔离与站点遗忘（v0.9.16 ②-2）**：`MemoryWriteCore` 写入优先级为显式档案 > 会话档案 > 活动档案；手动添加与桥 `POST /memory/facts/add` 都带 `profileID`，不再落到 Default。新增 `POST /memory/forget-site`（preview/confirm）与记忆页 “Forget This Site…”：只删除该 host 及 `.host` 子域的 scoped facts，global 事实保留，确认前给出样本预览。
- **pageAction 预览与事件载荷围栏（v0.9.16 ③-1）**：`PageActionPreviewCore` 把 pageAction DSL 解析成可预览行并做模板替换，密码/卡号字段打码；`EventFenceCore` 对 DPP 事件载荷跑 `InjectionGuardCore` 扫描，命中时记 FNV 指纹、把 auto 档降为 draft 并登记污点，普通事件仍 auto；常驻协调器同样执行降级。
- **常驻多作业并发（v0.9.16 ④-1）**：`ResidentQueueCore` 把并发钳制在 1–3（默认 2），FIFO 等待/恢复；`BackgroundAgentRunner` 用 continuation 等待槽位，`ResidentJobCoordinator` 以 `withTaskGroup` 同时恢复多个作业，超出并发的排队而不是失败。
- **Video 形状蒙版（v0.9.16 ⑤-1）**：`ClipMaskCore` 增加归一化矩形/椭圆蒙版（羽化/反转），时间线 `Clip.mask` 可选编码；合成器 `blendWithMask` 按蒙版混合，`editVideoPro mask set|clear` 与状态回显可用；本版不做手动贝塞尔/主体跟踪。
- **PSD 调整层往返（v0.9.16 ⑥-1）**：`PSDAdjustmentCore` 读写 8BIM `curv`/`levl`/`hue2`/`brit` 块，导入时识别无像素的调整层，导出写零通道图层并保留调整块；`.desimage` 持久化调整参数，往返后图层顺序/名称/可见性不变。
- **XLSX 图表读取/预览（v0.9.16 ⑦-1）**：`XLSXChartCore` 解析 `xl/charts/*.xml` 与 rels，读取图表类型、标题、系列名与缓存值；查看器用 Canvas 卡片渲染，桥 `GET /spreadsheet/charts` 回显；本版只读，不写图表。
- **PDF OCR 可搜索导出（v0.9.16 ⑦-2）**：`PDFOCRCore` 把页面渲染后交 Vision OCR，再用 `CGPDFContext` 叠加不可见文本层，输出新 PDF（不覆盖源）；加密/锁定/带签名域直接拒绝；PDF 查看器 “Make Searchable Copy…” 与 `POST /pdf/ocr-searchable` 共用同一实现。

### Changed

- **测试与文档（v0.9.16）**：新增 extension-options / pdf-ocr / agent-cost / memory-scope / dpp-event-fence / webrtc-toggle / xlsx-chart / video-mask 定向区与独立 E2E；harness 增至 6304 项（扩展 manifest/WAR/内容脚本、价目/预演、pageAction、事件扫描、记忆、队列、蒙版、PSD 调整层、图表、OCR 坐标）；agent-eval 既有用例保持（本版功能由定向 E2E 覆盖，未新增评估用例）。What's New 增加 0.9.16 五条，新增约 10 条三语字符串。

## [v0.9.15] - 2026-12-11
### Added

- **迁移完整性（v0.9.15 ①-1）**：地址档案与支付卡支持 CSV 导入——`CSVTableCore`（引号/逗号/换行/BOM/CRLF）解析表头，`PaymentCardImportCore` / `AddressProfileImportCore` 做列别名、Luhn/品牌/有效期/重复校验，CVV/CVC 列忽略并警告。设置与浏览器导入面板共用 `CSVImportSheet`（卡号只显示 `•••• last4`，问题行标红），确认后才写入；卡号仍只进 Keychain。桥新增 `POST /payment-cards/import-csv`、`POST /autofill/import-csv`，响应只有计数与问题行，不含完整卡号/地址值。
- **PWA display/theme + 手动拼写（v0.9.15 ①-2）**：`PWADisplayCore` 把 manifest 的 `display` 映射为完整/精简/隐藏 chrome，standalone/fullscreen 默认收起浏览器栏（顶部悬停临时显示），`themeColor`/`backgroundColor` 应用到窗口背景并自动选对比色前景。新增 `SpellCheckCore` + `SpellCheckService` + `SpellCheckPanel`：编辑菜单 “Check Spelling…”（⌘;）检查当前焦点输入框/文本域，跳过 URL/代码 token，给出建议并原地替换；密码/支付/OTP 字段拒绝，不做实时下划线。
- **渐进工具披露默认化（v0.9.15 ②-1）**：`ToolDisclosureCore` 按常驻/浏览器基础/技能声明/本会话最近使用的工具/页面类型（PDF、表单、媒体）裁 schema，上限 64，推断不足 8 个或超限回退全量；`useTools` 永远在列；模型点名了未随请求发送的工具时恢复全量并**立即执行这次调用**（不再回一条假失败）。设置 `scopedTools` 默认开启（可关），轨迹记录初始/可用工具数与节省量，提示词 `<tools>` 索引仍列全部工具。
- **DPP 适配器签名与版本钉住（v0.9.15 ③-1）**：远程/URL 适配包必须是 Ed25519 签名信封（规范化 JSON + keyId/fingerprint），未知公钥整包拒绝；`DPPAdapterTrustStore` 管理已信任指纹与 per-adapter 最低版本钉（只接受更高版本，降级/同版本换内容拒绝），`revoke`/`unpin` 即时生效。本地文件仍允许未签名（用户自担），更新照旧走 diff/确认。桥新增 `GET/POST /dpp/adapter-trust`。
- **跨回合来源污点 v2（v0.9.15 ③-2）**：`TaintCore` 记录 page/toolResult/subagent/crew 来源，按 fingerprint 去重、3 回合衰减；回合结束不再清空，页面/子代理结果继续打 provenance。**只对之前回合**的来源生效（同回合读页面再执行仍由既有注入扫描负责，不额外弹审批）；敏感动作（危险/出站/购买/登录/页面动作等）在审批卡标出来源与回合，Full Access 也再确认一次；普通点击/填写不触发。桥新增 `GET /agent/taint`、`POST /agent/taint/clear`；污点只在本次应用会话内，不落盘。
- **长任务无进展看门狗（v0.9.15 ④-1）**：`ResidentRunWatchdogCore` 取代固定 600s 墙钟——工具/模型流/心跳刷新活动时间，默认 300s 无进展才失败（120–900 可调），硬上限默认 2h（0=关）；待批准暂停看门狗，用户取消立即生效。失败前保留检查点，不重复执行已开始工具；Jobs/桥回显最后活动与看门狗状态，`scheduleTask` 文案改为“运行时/常驻实例内执行，睡眠/关机不保证”。
- **Video 多机位分段（v0.9.15 ⑤-1）**：`MulticamCore.Angle` 增加可选 `offsetSegments`，`offset(at:)` 取最后一段、flatten 按分段写 `sourceStart`（旧工程缺键=常数偏移）；`MulticamDriftCore.appliedSegments` 置信度过滤/合并相邻段/首段补 0，UI 与桥 `applySegments` 一次 commit/undo。逐机位时间码：有 `tmcd` 的机位优先 TC、无 TC 用音频对齐（行显示 TC/audio/manual）。转场增加右手柄，改动时长按差值 ripple 同轨后续片段并钳制。
- **Image 链接智能对象（v0.9.15 ⑥-1）**：`LayerSource` 增加 `linkedPath` 与安全书签，`LayerSourceCore.link/status/refresh` 支持 unchanged/changed/missing；命令 `smart mode=link|relink|check|update`，UI 显示源状态徽标，Update 保留变换/效果/蒙版，missing 不丢旧像素。PSD 导入读取 `SoLd/SoLE` 的 `lnkD/lnk2/lnk3/plcL` 元数据（无路径标 linked/missing，可 Relink）。顺带修复 PSD 往返回读：clipping 字节不再丢弃、六个大小写混合 blend key 不再回读成 normal；Merge Down 保留外效果扩边（offset 同步左移/上移）。
- **DOCX 批注线程（v0.9.15 ⑦-1）**：`DocxCommentThreadCore` 读写 `commentsExtended.xml` 的 `paraId/paraIdParent`，回复父批注时补稳定 8 位 hex paraId，必要时建 part/rels/Content-Types；删除只删本次新增的回复，写前 `.bak`、写后 `unzip -t`。Accept All/Reject All 先过滤简单修订，嵌套/移动/格式修订跳过并返回 `skipped`，桥与 UI 文案不再声称处理全部。
- **PPTX 图片页保真（v0.9.15 ⑦-2）**：`PPTXImageCore` 解析 slide rels 的图片关系与 `<p:pic>`（r:embed/a:xfrm/alt），`PresentationReader` 回显 `images/imageSlides`，查看器渲染图片页。查看器 Export 与桥 `POST /documents/presentation/reexport` 改为原样复制，未编辑 slide 的图片、rels、media、主题与版式逐字节保留。「Insert Image Slide…」/ `POST /documents/presentation/image-slide` 可向既有 deck 追加一页全屏 PNG/JPEG：解包后只新增 media/slide/rels 与 presentation、Content-Types 条目，输出到新文件（不覆盖源），`unzip -t` 校验。

### Changed

- **测试与文档（v0.9.15）**：新增 migration-csv / spellcheck / dpp-adapter-signing / image-link / pptx-image 定向区与独立 E2E；agent-eval 增加 E73 离开汇总、E74 适配器信任、E75 拼写（桥端、无前台）、E76 跨回合污点（本地专属：读页面 → runCommand 审批理由 → clear）；harness 覆盖 CSV/导入/PWA/拼写/工具披露/Ed25519/污点/看门狗/多机位/ripple/链接源/DOCX 线程/PPTX 图片/PSD 往返。What's New 增加 0.9.15 五条，新增约 30 条三语字符串。

## [v0.9.14] - 2026-12-11
### Added

- **常驻安全收口（v0.9.14 ②/③/④/⑧）**：唤醒实例带 `--exit-after-tasks`，跑完 due 且无用户窗口时自行退出；LaunchAgent 先落 `wake-request` 文件，已运行实例轮询消费（`open --args` 不再作为唯一通道），`/app/wake` 回显 `lastWakeReason/exitAfterTasks/pendingWakeRequest`。常驻作业按创建时档案/容器构造，档案缺失回退 Default 并记录原因。DPP 事件 journal 增加跨 watch 去重、失败计数/死信/手动重试与每日站内预算；通知策略默认脱敏预览；Jobs 面板可查看死信并重试；桥新增 `GET /resident/away-summary`（运行/待批/完成/失败/死信计数，只给标题与工具摘要，标注 `redacted`）。
- **扩展目录与 nativeMessaging（v0.9.14 ①-1）**：发现 Desire/Chrome 的 `NativeMessagingHosts` manifest，按 `allowed_origins` 与扩展声明的 `nativeMessaging` 权限双重校验；支持 `runtime.sendNativeMessage` 一问一答与 `connectNative` 长连接（4 字节小端长度前缀、30s 单次超时、host 退出触发 onDisconnect）。扩展目录显示 Update；桥新增 `GET /webext/native-hosts` 与 `POST /webext/native/install`（只登记本地 manifest，不提供任意执行端点）。
- **下载与浏览器小项（v0.9.14 ①-2/①-3）**：正常退出时对直连 URLSession 在跑行 `cancel(byProducingResumeData:)` 落盘（最多等 2 秒），重启后从中途 Range 续传；Rust 检查点记录 ETag/Last-Modified/长度，续传前 HEAD 校验，资源变化就清分片从头；启动自动续扫跳过本进程新建的行。下载行明确“重启后继续 / 重启后不会续传”。钓鱼防护默认开启，无 PhishTank key 时使用随包高置信品牌仿冒规则（官方域嵌入别家注册域、品牌+登录/验证标签），加密/锁定/签名 PDF 拒绝 flatten；Web App 窗口补上 `desireNotify` handler，页面通知与主标签共用权限桥。
- **站点记忆边界（v0.9.14 ④-2）**：注入与“忘记本站”改为精确 host 或 `.host` 子域（`example.com` 不再误命中 `myexample.com`）；自动抽取的 prompt 增加当前 host 与 per-fact `scope`，只有模型明确标 site 的事实才落站点，其余保持全局。
- **编辑器边缘（v0.9.14 ⑤/⑥/⑦）**：多机位优先读取 `tmcd` 时间码，长素材分段互相关报告漂移（只报告，不自动时间拉伸）；视频时间线转场重叠区可直接拖手柄改时长（与 `setTransitionDuration` 同钳制）。图片外阴影/发光/描边/斜面在扩边位图上渲染后按内容尺寸还原位置；DOCX 批注支持新增/删除（comments.xml + rels + Content-Types，`.bak` + `unzip -t`）；PDF 表单 flatten 到新副本并移除 widget（加密/锁定/签名拒绝）。

### Changed

- **测试与文档（v0.9.14）**：native messaging、DOCX 批注、PDF 表单 flatten、Web App 通知、wake-request、下载中途续传均有独立 E2E；常驻进程级测试覆盖 SIGKILL 后规格/检查点恢复。What's New 增加 0.9.14 四条，新增约 25 条三语字符串。

## [v0.9.13] - 2026-12-10
### Added

- **直连下载跨重启续传（v0.9.13 ①-1）**：直连/Rust 下载的在跑行会周期性落盘进度与断点，人工暂停/排队行不自动恢复；重启后自动续传，WebKit 行明确标“重新打开页面后可继续”（没有进程外断点）。这是“重启后继续”，不是关闭期间后台传输。
- **常驻执行 v2（v0.9.13 ②/③/④/⑧）**：后台 Agent 作业在**每个工具执行前后**写 `JobCheckpoint` 与 `SideEffectLedger`（原子直写）；`started` 未完成在恢复时标 `unknown`，不自动重放有副作用工具。跨进程租约用 `O_EXCL` 文件 + 5s 心跳 + 60s 过期；待批准不再被 600s 墙钟杀掉，重启后可从恢复的审批快照继续。PageWatch 可开启 `dppEventsEnabled`，离屏注入 DPP 协议并观察 8 秒，事件写入本地 journal（指纹去重、7 天/1000 条上限），事件字段按 UNTRUSTED 围栏处理；隐藏实例按站点 off/draft/auto 档位 drain，单次最多 2 个 auto 回合、同 host 每天最多 5 个。
- **DOCX 修订/批注（v0.9.13 ⑦-1）**：读取 `w:ins/w:del` 的作者/日期/文本/段落与 `comments.xml` 锚点；简单、非嵌套修订可接受/拒绝（整段或按 id），嵌套/表格/域类跳过；批注只读。UI 新增 Tracked Changes 面板，桥新增 `GET/POST /documents/docx/revisions`；写前 `.bak`、写后 `unzip -t`。
- **PDF 注释/flatten（v0.9.13 ⑦-2）**：新增墨迹注释、注释颜色/备注编辑；`POST /pdf/flatten` 导出注释已栅格化到页面的新副本（文本不再可搜索；表单/签名不 flatten，输出不能覆盖源文件）；桥 `save=true` 先写 `.pdf.bak`。
- **Video 关键帧曲线（v0.9.13 ⑤-1）**：检查器新增曲线概览（只读 Canvas），支持按属性复制/粘贴到播放头；`editVideoPro keyframe` 新增 `copy/paste` 与 `curves` 回读，渲染仍走既有 8 种 easing。
- **Image 图层效果/智能对象（v0.9.13 ⑥-1/⑥-2）**：新增内阴影/颜色叠加/斜面的非破坏参数与 UI；合并前烘焙 style+mask，修复 mergeDown 丢效果/蒙版；智能对象以嵌入 PNG 源保存，替换源保留变换/效果/蒙版，旧 `.desimage` 缺键可读。

### Changed

- **安全/可发现性（v0.9.13）**：扩展运行时按 manifest 校验 cookies/tabs/webRequest/history/bookmarks/downloads 与 host_permissions；跨窗口 crew 改用 `.system` origin；首次启动遥测默认关闭；设置搜索登记常驻/作业中心/四个编辑器入口；What's New 增加 0.9.13 三条；`launch-hermetic.sh` 选择最新 DerivedData 构建。

## [v0.9.12] - 2026-12-10
### Added

- **出站动作闭环（v0.9.12 ②/③/④）**：新增 `sendEmail`（危险级、Mail.app 默认账户、纯文本、工作区附件），发送前强制展示收件人/主题/正文预览/附件；完全访问档仍需确认，定时/后台回合直接拒绝。DPP `effects=outbound` 动作（send-message/submit/reply 等）增加同样的出站卡；`place-order` 仍走购买卡。新增本地出站账本/限频/收件人与域名黑名单、`outboundHistory`；桥新增 `GET /outbound`、`POST /outbound/policy|check|clear`，无直接发送端点。
- **远程结构化审批（v0.9.12）**：`ApprovalPayload` 增加 outbound/purchase 字段；Desire Remote 展示金额/商户/收件人/正文预览；手机声明 `structuredApproval` 能力前不转发这两类审批，Mac 显示完整卡，防止盲批。
- **Video 多机位自动同步（v0.9.12 ⑤-1）**：以第一机位为参考，读取前 60 秒音频 RMS 包络做 ±10s 互相关，置信度低于阈值不写；手动偏移优先，一次 commit/undo。桥新增 `POST /video/multicam/autosync`。
- **PSD 组/蒙版（v0.9.12 ⑥-1）**：8-bit PSD 导出保留连续图层组（lsct）与图层蒙版（channel -2）；不连续组拍平并提示，调整层仍跳过；旧 0.9.11 扁平输出兼容。
- **DOCX 表格结构（v0.9.12 ⑦-1）**：简单表支持插入/删除行、列与水平合并/拆分，同步 `w:tblGrid`；克隆行剥离 bookmark/comment id；嵌套/垂直合并/复杂表拒绝。UI 行菜单、`editDocument tableOps`、桥 `/documents/docx/table/edit` 共用核心，写前 `.bak`、写后 `unzip -t`。
- **PDF 表单批量填充（v0.9.12 ⑦-2）**：JSON/CSV 导入、字段预检、原子应用/可选跳过错误；支持文本/勾选/单选/下拉，未知/只读/签名拒绝；导出当前值 JSON；保存仍是另存新文件，不 flatten/不签名。UI Forms 面板与桥 `POST /pdf/form/bulk`。
- **灰度发布资产（v0.9.12 ⑧-1）**：release 上传可选 `rollout.json`（默认 100%），UpdateChecker 对 stable 自动检查做本地安装 ID 确定性分桶；手动 Check Now 绕过，beta 不受影响，缺失/非法/版本不符按 100%；下载/验签/回滚不变。

### Changed

- **可发现性（v0.9.12）**：设置搜索登记 Outbound；What's New 增加 0.9.12 四条；新增 65+ 条三语字符串；DPP/Office 文档补充出站与表格结构/批量表单；release workflow 上传 rollout.json。

## [v0.9.11] - 2026-12-10
### Added

- **消费授权（v0.9.11 ③-1/②-1）**：DPP checkout profile 的 `orderSummary` 现在读取商户/总额/币种（`total` 用 `type:"price"`），在 `place-order` 审批卡展示金额、商户、币种与限额状态。新增单笔/日/月限额、商户黑名单/信任名单与本地账本（completed/denied/failed；不存卡号、CVV、支付密码）。`place-order` 即使完全访问档也强制交互确认；定时/后台回合直接拒绝购买；非 DPP 页面仍走普通危险审批。桥新增 `GET /purchases`、`GET /purchases/intent`、`POST /purchases/policy`、`POST /purchases/check`、`POST /purchases/clear`；Agent 新增只读 `purchaseHistory`。
- **PSD 导出（v0.9.11 ⑥-1）**：ImagePro 导出菜单/命令新增 PSD（8-bit RGB、raw channel），保留图层名称/可见性/不透明度/可映射的混合模式；文字/形状栅格化，调整层跳过并提示，蒙版烘焙进 alpha；覆盖前写 `.psd.bak`，尺寸/内存预检（30,000 px/边、100 MP、2 GB）。
- **多机位（v0.9.11 ⑤-1）**：VideoPro 新增 Multicam 面板：2–4 个机位、手动同步偏移、播放头处切换、切点列表与“生成时间线”拍平到第一条视频轨（普通 Clip，一次 undo）；工程可选保存 `multicam`，旧 `.dtl` 解码不变。桥新增 `POST /video/multicam`（state/create/offset/cut/removeCut/build/clear）。
- **DOCX 表格单元格（v0.9.11 ⑦-1）**：文档编辑器按表/行/列展示单元格，支持已有单元格纯文本编辑；合并/嵌套/内容控件/域/修订只读，多段落只改第一段；`editDocument` 支持 `{table,row,col,value}`，`readDocument paragraphs:true` 列出表格结构；写前 `.bak`、写后 `unzip -t`。桥 `/documents/docx/parts|edit` 同步扩展。
- **DPP 动作撤销（v0.9.11 ⑧-1）**：动作可声明 `undo`（与 `run` 同 DSL）；只允许 `local|persist` 且非 danger，禁止导航/上传/MCP/提交类步骤。`pageUndo` 只撤当前 tab 最近一次成功动作，导航后失效；桥新增 `GET/POST /dpp/undo`。
- **诊断上传（v0.9.11 ⑧-2）**：设置 ▸ 诊断新增“Upload Diagnostics…”：复用本地诊断 zip，multipart 上传到用户自建 HTTPS 端点（可选 Bearer Token 存 Keychain；loopback HTTP 仅自动化）；每次上传显式确认、100 MB 上限、不内置后端、不自动上传。桥新增 `GET/POST /diag/upload`（`dryRun` 只打包，`confirm:true` 才联网）。

### Changed

- **可发现性（v0.9.11）**：设置搜索登记 Purchases / Upload Diagnostics；新增 92 条三语字符串；What's New 增加 0.9.11 四条；DPP-PROTOCOL 增补消费授权与 undo 契约；OFFICE-SUPPORT 增补 DOCX 表格单元格；新桥端点进 `ep()` 与路由清单。

## [v0.9.10] - 2026-12-10
### Added

- **Secure DNS / DoH（v0.9.10 ①-1）**：本地 Rust 代理新增 DNS over HTTPS；设置 ▸ 网络 ▸ Local Proxy 可选 System/Cloudflare/Quad9/Google/Custom（custom 必须 https），只覆盖经代理的公网流量，回环/内网地址与直连页面仍走系统 DNS；DoH 失败回退系统并计数。`GET /proxy/local` 回显 `secureDNS/dohActive/dnsQueries/dnsFallbacks/dohError`，`POST /proxy/local` 接受 `secureDNS/customDoHURL`。
- **发送前成本预演（v0.9.10 ②-1）**：Agent 输入栏按上次请求的字符账与模型校准的 chars/token 估算输入 tokens/金额（只估输入；无单价只显示 token），不发请求、不写账。桥新增 `POST /agent/cost-estimate`。
- **DPP 适配包每日自动检查（v0.9.10 ③-1）**：带 https sourceURL 的第三方适配包可每天检查一次；发现更新只标记/发送 routine 通知，绝不自动安装；默认关闭、手动检查保留。设置页新增开关/Check Now/最近检查；桥新增 `GET/POST /dpp/adapters/update-monitor`，`/dpp/adapters` 回显 autoUpdate 摘要。
- **定时任务成本预演（v0.9.10 ④-1）**：任务卡显示最近成功运行的中位数 token/美元与今日预算剩余，下一次可能越过预算时橙色提示；只读 `RunRecord`，不改任务/预算。桥新增 `POST /agent/tasks/forecast`，`/agent/tasks` 回显预报字段。
- **ImagePro 图层多选/对齐/分布（v0.9.10 ⑥-1）**：图层面板支持 ⌘切换 / Shift 范围选择，工具栏可按选中层 union bounds 做左/中/右/上/中/下对齐与水平/垂直等距分布；锁定层不移动，一步 undo，选择不落盘。桥 `/image/edit layer` 新增 `select ids`、`align`、`distribute`，`state.layers` 回显 `selected` 与几何。
- **VideoPro ducking 参数与导出预设分享（v0.9.10 ⑤-1）**：音频片段 Duck 弹层可调 amount（−30…0 dB）/attack/release（一次滑杆一步 undo）；导出预设菜单新增 Import/Export Presets…（同名跳过、坏 JSON 报错；不自动应用）。
- **DOCX 页眉页脚写回（v0.9.10 ⑦-1）**：正文编辑器与 `editDocument` 支持已有 `word/headerN.xml`/`footerN.xml` part 的段落文字（`part: body|header1|footer1…`），保留首个 run 格式、跳过控件/域/修订；写前 `.bak`、写后 `unzip -t`，其余 part 逐字节保留。桥新增 `GET /documents/docx/parts`、`POST /documents/docx/edit`，`readDocument paragraphs:true` 列出可编辑 part。
- **AutomationServer 按域拆分（v0.9.10 ⑧-1）**：把 16,269 行的端点 helper 按 Office/Browser/Agent/Jobs/AgentData 拆到 `AutomationServer+*.swift`，主文件降至 **11,876 行**；只改访问级与文件位置，不改路由/响应；`check-routes` 与代表端点冒烟全绿。

### Changed

- **可发现性（v0.9.10）**：设置搜索登记 Secure DNS (DoH)；What's New 增加 0.9.10 四条；新桥端点进 `ep()` 与路由清单；OFFICE-SUPPORT 校正为 DOCX 页眉页脚可编辑、PPTX 表格单元格可编辑。

## [v0.9.9] - 2026-12-10
### Added

- **PWA manifest 安装（v0.9.9 件 ①-1）**：安装 Web App 时读取站点的 manifest（名称/图标/主题色/启动范围），按页面 URL 解析相对 scope；图标缓存到应用目录，启动与同站链接按 scope 判断窗口归属。manifest 缺失或跨源时回退原来的 URL 安装。桥新增 `GET /webapps/manifest`、`POST /webapps/install`，`GET /webapps` 回显 manifest 字段。
- **访客窗口（v0.9.9 件 ①-2）**：File 菜单新增 New Guest Window；访客窗口使用共享的非持久化 `WKWebsiteDataStore`，标签强制无痕，不恢复/不保存会话，关闭后不留下 Cookie、存储或历史；访客会话内 Agent 面板禁用。桥新增 `POST /guest/window`、`POST /guest/end`，`/state` 与 `/diag/windows` 回显 guest 角色。
- **Agent 档案定向（v0.9.9 件 ②-1）**：`newTab`/`newWindow` 接受 `profile`（id 或名字），跨档案开标签会落到独立窗口，`switchProfile` 返回实际窗口的 session key；新增 `listProfiles`。档案解析按 id 优先，未知档案明确报错并列出可用档案。桥 `/diag/windows` 回显 profileId/profileName。
- **Agent 表单编辑撤销（v0.9.9 件 ③-1）**：`fillForm`/`type` 在页面世界记录编辑日志（LIFO 批次、冲突检测、导航清空、密码/支付/验证码跳过），新增 `undoPageEdit` 工具与 `POST /page/undo-edit`，按批次恢复文本/选择/勾选并触发原生事件。
- **关闭后定时唤醒（v0.9.9 件 ④-1）**：设置 ▸ 通用 Background 新增「Wake for Scheduled Tasks」；启用后按定时任务/页面监视的下一次到期时间写入每用户 LaunchAgent，到期以 `--background --wake-due` 隐藏启动 Desire 执行一次。仅 `/Applications` 正式包注册系统 LaunchAgent，开发/封闭实例只计算与展示状态；睡眠或关机仍不保证执行。
- **VideoPro 素材池持久化（v0.9.9 件 ⑤-1）**：工程新增 Optional `sources`，保存媒体池的路径/时长/分辨率/帧率等元数据；未上时间线的素材也会随工程恢复，缺失文件标 Missing 并支持 Relink（同步改写时间线引用）与 Remove。旧工程无 `sources` 时从片段去重重建。
- **ImagePro 自定义画笔预设（v0.9.9 件 ⑥-1）**：画笔预设菜单分组「Built-in / My Brushes」，可保存当前整组画笔参数、同名覆盖（保留 id）、应用/删除；内置 8 个只读，用户预设上限 50，保留名/空名拒绝。桥 `/image/edit` 的 `brushpreset` 扩展 `op=save|list|apply|delete`，`/image/state` 回显 `userBrushPresets`。
- **PPTX 表格单元格编辑（v0.9.9 件 ⑦-1）**：演示文稿 Edit Text… 新增 Tables 分组，可编辑标准 `a:tbl` 单元格文字；`editDocument` 与桥 `GET /presentation/tables`、`POST /presentation/tables/edit` 共用同一解析器。只替换目标 `<a:t>`，保留首个 run 的 `a:rPr` 与 `tcPr`/边框/行列结构；合并、嵌套、图表/SmartArt 只读并标原因，写前 `.bak`、写后 `unzip -t`。
- **更新 beta 渠道（v0.9.9 R1）**：设置 ▸ 系统新增 Stable/Beta 选择（默认 Stable）；Beta 从 `releases?per_page=20` 选最高非 draft 预发布，支持 `beta.2 > beta.1`、预发布低于同版正式；Stable 永不提示预发布。切渠道立即检查并取消旧检查，渠道偏好跨重启保留；下载/验签/差量/回滚链路不变。桥新增 `POST /update/channel`，`GET /update` 回显 channel/lastCheckChannel/betaAvailable。

### Changed

- **可发现性（v0.9.9）**：设置搜索登记 PWA、Guest Window、Wake for Scheduled Tasks、Update Channel；What's New 增加 0.9.9 五条；新工具/桥端点同步进 `toolDefs`、`ep()` 与路由清单。

## [v0.9.8] - 2026-12-09
### Changed

- **启动健康提示（v0.9.8 R1）**：连续 2 次异常退出且存在已校验的上一版备份时，「恢复上一版本」行显示异常次数与不稳定启动标记；正常退出清零，用户确认后才恢复，绝不自动回滚；开发/自动化实例不弹提示。桥新增 `GET /update/launch-health`、`POST /update/launch-health/simulate`，`GET /update` 回显该状态。
- **桥路由清单闸门（v0.9.8 R3）**：`tests/check-routes.py` 静态校验 `ep()` 文档与 dispatch 一一对应、拒绝重复路由，并列出未文档化端点（当前 64 个，逐步补）；并入 `tests/run.sh`。同时修掉两处被重复 case 静默遮蔽的真实路由（`/windows`、`/containers/remove`）。
- **Mac Context 增加强制刷新工具（v0.9.8 件 ②-1）**：Agent 新增只读 `refreshMacContext`，立即刷新日历/提醒/笔记/可选邮件缓存并回报条数；仍遵守 Mac Context 总开关与逐源开关。

### Added

- **Mac 系统上下文摘要（v0.9.8 件 ②-1）**：Agent 设置新增「Mac Context」总开关（默认关）与逐源开关：今日/明日日历、未完成提醒、最近笔记（标题+短摘录）、可选 Mail 收件箱只读（发件人/主题/未读，不读正文、不发送）。只读本机、按 5 分钟缓存后台刷新；笔记/邮件按不可信数据围栏并做注入扫描；`<system_context>` 放在提示词动态末尾，不破坏稳定缓存前缀。桥新增 `GET /context/system`、`POST /context/system/config|refresh`（DEBUG `seed`）。
- **Context Packs（v0.9.8 件 ③-1）**：把当前窗口的标签页捕获成可复用的上下文包（标题/URL/正文短摘录，单条 ≤4k），按浏览器档案隔离；附着的包随会话落盘并在每回合以 `<context_packs>`（UNTRUSTED 数据 + 注入扫描）注入，可随时 detach；定时任务可带 `contextPackIDs`，运行前自动注入同一批资料。Agent 输入栏新增「Context Packs」菜单与 chip，支持「Save Open Tabs as Pack…」。桥新增 `/context/packs` 的列表/创建/捕获/附着/删除。
- **中断长任务可见/可恢复（v0.9.8 件 ④-2）**：应用退出时仍在运行的后台作业不再一律当普通失败——启动恢复保留 `interrupted` 标记与 `resumable`（有持久化命令参数的可恢复），Jobs 面板新增「Interrupted」区与 Resume 按钮（起一个新作业），桥新增 `GET /jobs/interrupted`、`POST /jobs/interrupted/resume`；`/jobs` 回显这两个字段与计数。其它类型只提示、不自动重跑，避免重复副作用。
- **常驻执行 v1（v0.9.8 件 ④-1）**：设置 ▸ 通用新增「Background」段：登录时打开（`SMAppService.mainApp`，仅 /Applications 正式包；开发/封闭实例不写系统登录项）、在菜单栏启动（可无主窗驻留，菜单栏 ✦ 图标唤回）、补跑提醒（启动后汇总关闭期间错过的定时任务运行）。定时任务/页面监视/长任务仍需 Desire 运行——关窗不退出、退出或睡眠期间不执行、下次启动补跑，UI 明说边界；未做独立后台助手。桥新增 `GET/POST /app/resident`、`POST /app/resident/login-item|summary`。
- **站点通知桥（v0.9.8 件 ①-1）**：网页可用 `Notification.requestPermission()` / `new Notification()` 在 Desire 运行期间弹 macOS 通知；站点控制新增通知三态（询问/允许/拦截），隐私矩阵同步一列，设置 ▸ 通知新增总开关。按站点每分钟最多 5 条、同 tag 替换、点击通知切回对应标签（已关闭则按 URL 新开）；`close()` 可撤回。明确只做运行期，不承诺 Web Push/后台推送；封闭/自动化实例只记录不弹横幅。桥新增 `GET/POST /notifications/site`、`GET /notifications/recent`、`POST /notifications/clear` 与测试投递。
- **字幕样式一键应用到整轨（v0.9.8 件 ⑤-1）**：VideoPro 字幕检查器新增「Apply to All Cues」，把当前字幕的字体/字号/颜色/描边/阴影/背景/对齐/安全区复制到同轨所有字幕，清除逐条入场动画；文字、时间与轨道位置不变，一次 undo 可回；ASS 导出取首条样式的口径在整轨一致后不再漂移。桥 `/video/edit` 新增 `subtitles op=style`。
- **ImagePro 文字样式预设（v0.9.8 件 ⑥-1）**：文字样式面板新增 Presets 菜单，可保存当前字体/字号/颜色/间距/描边/阴影/背景/对齐/文本框设置，应用到当前文字层或作为下一段默认；不保存文字内容、位置、图层或路径附着。预设存 `imagepro.textPresets`；桥 `/image/edit` 新增 `textstyle` 动作。
- **xlsx 数字格式显示（v0.9.8 件 ⑦-1）**：表格查看器与 `readSpreadsheet` 按单元格已有的数字格式显示日期/百分比/货币/千分位/负数括号（支持 1900/1904 日期系统与自定义 `numFmt`），原始值与文件内容不变，编辑预填仍用原值；未知/坏格式回退原文。桥新增 `GET /spreadsheet` 返回 `rows` 与 `displayRows`。
- **诊断一键邮件（v0.9.8 R2）**：设置 ▸ 系统诊断行新增「Email Diagnostics…」：生成本地诊断 zip、复制到临时附件目录并打开一封收件人留空的草稿；正文列明包内内容与脱敏边界，**永不自动发送**。桥新增 `POST /diag/email`（默认 dryRun，只返回附件/正文事实）。






## [v0.9.7] - 2026-12-09
### Added

- **Agent 记忆/会话按浏览器档案隔离（v0.9.7 件 ②-1）**：记忆事实、会话摘要与会话记录新增 Optional `profileID`（nil = Default，旧数据自动归 Default）；prompt 注入、`recallMemory`、`remember` 与记忆面板只读写当前档案，会话历史默认只看当前档案、可切「全部浏览器档案」。站点控制新增「Remember This Site」开关（归一化 host，关闭后该站的 scoped 事实不再注入/召回）。桥新增 `GET/POST /memory/site`，`/memory` 与 `/conversations` 回显 `profileID`。
- **页面内容注入污点与敏感动作确认（v0.9.7 件 ③-1）**：页面/站点内容一律视为不可信数据——`getPageText`、`readTab`、`executeJS`、`pageExtract` 等工具结果标记 `provenance=untrustedPage`；回合内对页面文本做保守的指令模式扫描（“忽略以上指令”、外发文件/数据、转账、删除文件、`rm -rf`、`curl | sh` 等），命中后 Agent 面板显示橙色提示条，且危险/出站动作（`runCommand`、`fillLogin`、`composeEmail`、`pageAction` 及 danger 级工具）即使完全访问也要再确认一次。桥 `/agent/messages` 回显 `provenance`、`injectionTainted`、`injectionWarning` 与 `toolName`；新增 `tests/injection-guard-e2e.py`。
- **扩展权限清单 + 包校验和/签名 + 内置目录（v0.9.7 件 ①-2）**：安装 `.msex`/Safari 包前先预检并展示权限（`permissions` / `host_permissions` / 可选权限，按高风险优先排序，Desire 未实现的能力标“不支持”）、风险档与包 SHA-256；本地包需勾选“我信任此包”才写入。`Plugin` 新增 `permissions/hostPermissions/optionalPermissions/packageHash/signatureVerified/sourceKind/sourceURL`（旧数据缺键安全）；包内容变化且无有效签名、用户未确认时拒绝更新。插件窗口新增“扩展目录”（随包 `catalog.json`，用户目录 `<data-dir>/Plugins/catalog.json` 可覆盖，条目必须带校验和；https 下载还必须带 Ed25519 签名与公钥），随包附带一个示例扩展。桥新增 `GET /plugins/catalog`、`POST /plugins/catalog/install`，`/plugins` 与 `/plugins/install-msex` 回显权限/哈希/来源，安装接口可传 `sha256`/`signature`/`publicKey`/`trust`/`source`。
- **系统邮件撰写（v0.9.7 件 ④-1）**：Agent 新增 `composeEmail` 工具（收件人/抄送/密送/主题/正文/附件，附件限工作区文件、最多 20 个、总量 ≤25MB），在默认邮件应用里打开**草稿**——绝不发送、不存 SMTP 凭据；默认客户端是 Mail 时用 AppleScript 预填全部字段与附件，其他客户端走 `mailto:`（无附件）或系统分享撰写窗（正文+附件），失败时返回可复制的 `mailto:` 链接。桥新增 `POST /mail/compose`，支持 `dryRun` 只校验/预览（E2E 用，不打开任何应用）；收件人/主题拒绝换行（头注入），附件缺失/目录/超限直接报错。
- **Now Playing + 媒体键（v0.9.7 件 ⑤-1）**：VideoPro 预览与本地媒体播放器播放时写入系统「正在播放」（标题/时长/进度/速率/播放状态），暂停保留元数据、媒体键与控制中心可继续播放/暂停/拖动进度；后开始的播放器接管，销毁或自然播完即清理。纯系统集成，不改音频引擎与导出。桥新增只读 `GET /diag/nowplaying` 供诊断与 E2E。
- **从剪贴板粘贴为图层（v0.9.7 件 ⑥-1）**：ImagePro 工具栏新增「Paste Image as Layer」（⌘V）：读系统剪贴板的 PNG/TIFF/图片文件 → 新图层，按画布等比 fit 并居中（不放大），一步历史 “Paste Layer”；超 100MP 的位图在内存里自动降采样后再置入（不弹模态）。桥 `/image/edit` 新增 `paste` 动作（`path` / `base64` / 缺省读剪贴板三选一），与 UI 共用同一条会话方法。
- **Markdown 大纲 / TOC（v0.9.7 件 ⑦-1）**：Markdown 工作台新增可折叠大纲（显示/隐藏持久化）：扫描 `#`～`######`，跳过代码围栏、去掉行内标记、同名锚点自动去重，点击跳到预览对应标题并高亮当前章节（滚动节流上报）；源码模式点击会自动切到分栏。预览 HTML 的标题现在带稳定 `id`（导出/打印不变）。桥新增 `POST /markdown/outline`（level/title/line/anchor）。
- **更新回滚保险（v0.9.7 件 R2）**：自更新替换前把当前 `.app` 整包复制到 `<存储根>/updates/previous/Desire.app`（只留一份，记录版本/build/树哈希，复制后立即 `codesign --verify --deep --strict`；备份失败即中止更新）。设置 ▸ 系统新增「恢复上一版本」：显示备份版本与 build，确认后替换并重启，恢复前再次验签；不会自动回滚。桥 `GET /update` 回显 `rollback` 段，`POST /update/rollback` 支持 `dryRun` 只验签（更新 E2E 用）。
- **Read Word 页眉/页脚（v0.9.7 可选轨道 ⑫）**：随包 `document` 提取器读 `.docx` 时按数字后缀合并 `word/headerN.xml` / `word/footerN.xml`，在正文后追加 `## Headers` / `## Footers`（跳过空段、单条 ≤4000 字符、各 ≤200 条，坏 part 不致命）。`readDocument` 的工具结果因此能看到页眉页脚；正文/脚注/超链接读取不变。
- **DPP 适配包供应链（v0.9.7 可选轨道 ⑩）**：适配包新增可选 `version`（旧包缺键 = nil）与安装时的 `packageHash`（原始字节 SHA-256，仅本地审计）；导入/URL 安装可带 `sha256`（URL 也认 `?sha256=` / `#sha256=`），不匹配直接拒绝且不覆盖原包。同名包内容变化（hosts/actions/版本，忽略安装时间与来源）必须 `confirmUpdate`：设置页弹差异确认、桥返回 `needsConfirmation` + `diff`（新增/移除 hosts/actions、版本关系），确认后才写入。URL 新装默认禁用（显式启用才参与解析）；显式更新保留原启停状态。`GET /dpp/adapters` 回显 `version/packageHash`。










### Changed

- **Cookie 选项诚实化（v0.9.7 件 ①-1）**：实测 WebKit 默认就阻止第三方 Cookie，`WKHTTPCookieStore.CookiePolicy` 无法单独放行/阻止第三方；设置页不再假装“阻止第三方”可切换，选项改为 Allow Cookies / Block All Cookies / Block Third-Party Cookies (WebKit default)，并说明第三方由引擎默认拦截；追踪保护首次/未设置时默认开启（显式关闭保留）。桥新增 `GET/POST /privacy/cookie-policy`。
- **可发现性（v0.9.7）**：新增 `desire://capabilities` 页面（Tools 菜单「Agent Capabilities」、内置页索引可直达），按实时代码注册表展示全部工具与常驻能力，页面文案补齐三语；引导页工具数改为从 `toolDefs` 实时计数（不再写死 “20+ tools”）；修 Tools ▸ Plugins 挂了两个快捷键（只保留 ⌘⇧P）与区域截图默认 ⌘⇧5 和系统截图冲突（改为 ⌃⇧5，可在设置改回）；设置搜索登记「恢复上一版本」。



## [v0.9.6] - 2026-12-09
### Changed

- **发版前本地先跑 Rust 门（v0.9.6 R1）**：`scripts/release.sh` 在纯逻辑单测之后、提交/推送之前执行与 CI 相同的 `cargo fmt --check`、`cargo clippy --workspace --all-targets -D warnings`、`cargo test --workspace`，失败即退出——v0.9.5 首轮发版因 rustfmt 在云端才暴露的问题不再重演。

### Added

- **xlsx 公式可见/可编辑（v0.9.6 件 7-1）**：表格查看器新增“Formulas”切换与 `fx` 徽标，公式格可看/改公式；输入以 `=` 开头的值会写成 `<f>`（不再当文本），不伪造缓存值，靠 `fullCalcOnLoad` 让 Excel 打开时重算。共享/数组公式首版只读（查看器禁用编辑、`editDocument` 明确拒绝且不改文件）。Agent `editDocument` 同样支持前导 `=` 写公式。
- **PDF 表单控件（v0.9.6 件 7-2）**：PDF 工作台表单页现在可编辑勾选框、单选组与下拉/列表选项（文本域原有）；签名与普通按钮保持只读。单选按同 `fieldName` 分组、最后置 on 避免 PDFKit 把整组清掉；保存仍走 Save-as。桥新增 `GET/POST /pdf/form`（列出控件、按 name 写入、可选 save），供自动化与后续 Agent 使用。
- **Word 脚注/尾注与超链接（v0.9.6 件 ⑫）**：`readDocument` 读 `.docx` 时在正文后附 `## Footnotes` / `## Endnotes`（跳过 separator/continuation 分隔项，单条 ≤4KB、各 200 条上限），正文里的外部超链接保留为 `[文字](URL)`（关系目标做 XML 反转义，内部锚点不展开），坏 part 不影响正文。
- **多步表单值携带（v0.9.6 件 ③-1）**：`previewFormFill` 现在记住用户在同一标签页里**实际应用过**的非敏感值（按 name/label + 控件类型），下一页预览自动带出并标记 “from previous step”；工具建议优先，页面已预填的文本不覆盖，单选只点亮记忆的那个选项；密码/支付/OTP 永不记忆，新标签页不继承，30 分钟/每标签 100 条上限，撤销同一次应用会把对应的记忆一并移除。审查窗/GUI 与桥 `/forms/preview` 的草稿新增 `source` 字段。
- **成本预算真正生效 + 可选硬停（v0.9.6 件 ②-1）**：正常回合收尾统一对账，日/月预算 ≥80% / ≥100% 各提醒一次（按当天/当月去重，重复回合不再刷）；设置页新增 “Stop at budget” 开关，命中 100% 后下一回合在步骤边界停住并给出可见说明，未定价模型永不硬停；“Continue one turn” 只放行一次。桥新增 `GET/POST /agent/cost-budget`、`POST /agent/cost-budget/override`、`POST /agent/cost-budget/check`。
- **页面监视 → Agent 动作（v0.9.6 件 ④-1）**：监视可配动作 `prompt | jobTemplate | workflow` 与 `suggest | run` 模式；内容变化或数值跨线时按规则触发——首检只建基线、同一内容只触发一次、每 watch 冷却 5 分钟、每日上限 10 次，免打扰时段与成本预算硬停优先拦截。`run` 模式：prompt 投递到 Agent 会话、jobTemplate 起后台作业（不花 token）、workflow 离屏回放；`suggest` 只发通知/会话备注。`addPageWatch` 工具与 `POST /watches/add` 同步新参数，监视中心显示动作与最近结果。
- **DPP 表单实时值与 Studio 表单构建器（v0.9.6 件 ⑩）**：`pageExtract` 对 `input`/`textarea`/`select` 默认读**实时值**（勾选/单选读 `.checked`，选项读 `.selected`），新增 `{prop: value|checked|selected}` 显式指定（`selector@attr` 仍按属性读取）；schema/规范同步。DPP Studio 新增“Capture This Page's Form”：采集可见控件（敏感/只读默认排除并标原因），可改 key/selector 后一键写入 `views.formFields`，JSON 仍是唯一真相、保存仍默认禁用。`FieldSpec.prop` 随协议解码/编码往返保留。
- **VideoPro 转场时长 + 自动音频交叉淡化（v0.9.6 件 ⑤）**：转场检查器新增时长滑杆（0.1–2s，且不超过两侧片段一半；拖动中只改草稿、松手一次提交/撤销），类型保留。同轨相邻片段交叠时，出片段音频尾 1→0、入片段头 0→1 自动交叉淡化（预览/导出同源）；有手动音量包络或显式淡入/淡出的一侧不再自动加。
- **ImagePro 图层剪贴蒙版（v0.9.6 件 ⑥）**：图层右键可「Create/Release Clipping Mask」，被剪贴层用同组下方可见像素层的 alpha 作蒙版（基底自身的位移/缩放/旋转、图层蒙版与样式都计入剪贴形状），行内显示链接图标；基底删除、隐藏、重排、换组或拼合时自动解除链接。命令 `layer op=clip|unclip`、状态回显 `clipped/clipBase`，`.desimage` 工程清单持久化（旧包缺键 = 未剪贴）。
- **Reader 翻译遵守目标语言（v0.9.6 件 ①）**：阅读模式工具栏的翻译菜单新增目标选择（Follow System / 简体中文 / 繁體中文 / English / 日本語，持久化 `reader.translation.target`）；选择固定目标后不再只看系统语言，已翻译/翻译中的页面会按新目标重新翻译（缓存键含目标，不复用旧语言）。桥新增 `POST /reader/translate`，`GET /reader` 回显当前目标。
- **预览窗退出回归探针（v0.9.6 R2）**：新的 `tests/preview-quit-e2e.py` 自起封闭实例，打开表单预览窗后经桥退出并计时，断言进程 5 秒内消失（防 v0.9.5 的模态 sheet 卡退出回归）；`bash tests/run-targeted.sh preview-quit`。












## [v0.9.5] - 2026-12-09
### Added

- **书签库内去重（v0.9.5 件 1）**：书签面板新增“查找重复书签”，按结构等价 URL（大小写/尾斜杠/fragment 折叠）分组预览；合并保留每组首条、标签取并集、重复项按墓碑删除（同步语义），并可在面板上撤销一次。可选“跨文件夹合并”；桥新增 `GET /bookmarks/duplicates`、`POST /bookmarks/dedupe`、`POST /bookmarks/dedupe/undo`。
- **表单填写先预览、再应用、可撤销（v0.9.5 件 3-1）**：新增 `previewFormFill` 工具：只读采集当前页可见表单字段（text/textarea/select/checkbox/radio）与建议值，弹出审查 sheet；用户可逐项开关、改值，点“应用”才写页面，应用后可整体撤销一次（含单选组被顶掉的兄弟项）。密码/支付/OTP/hidden/file 等敏感字段灰显不可选，只读/禁用字段拒绝；每字段带指纹，预览后页面或字段变化、或已导航则拒绝应用/撤销；绝不点击提交。桥新增 `POST /forms/preview`、`GET /forms/draft`、`POST /forms/apply`（需 draftID + 指纹）、`POST /forms/undo`。
- **PPTX 幻灯片文字就地编辑（v0.9.5 件 7-1）**：演示文稿查看器新增“编辑文字”，按 slide / 备注页列出普通文本框段落（标题/正文/其他，1-based 序号），只改文字并保留首个 run 的格式；组合形状只读，表格/图表/SmartArt 不改，其余主题/版式/图片部件逐字节保留。`editDocument` 接受 `.pptx`（`{slide, paragraph, value, notes?}`），`readPresentation` 新增 `paragraphs:true` 输出可编辑段落索引；写前生成 `.pptx.bak`，写回进入 Agent Actions 可撤销。
- **ImagePro 四角透视校正工具（v0.9.5 件 6-1）**：工具面板新增 Perspective——四个角手柄直接拖到文档/白板/照片的角上，「自动检测」用 Vision 找最大矩形，「应用」调用既有 `perspective` 命令并作为一步历史可撤销；四角任意顺序自动归一化为 TL/TR/BL/BR，凹四边形/共线/越界拒绝。修正透视输出上下翻转与透明留边：现在按拉直后的文档矩形输出并同步画布尺寸（整次一条历史）。命令/桥新增 `autoDetect:true`。
- **VideoPro 绿幕抠像（v0.9.5 件 5-1）**：调色检查器新增 Chroma Key（开关、取色、相似度/柔边/溢色抑制滑杆）；`Clip.chromaKey` 为 Optional（旧工程缺键解码为 nil），启用后自动走自定义合成器（预览与导出同源）：32³ premultiplied `CIColorCube` 在调色/裁切之前生效，判定用亮度无关的通道占比（暗绿/亮绿都能扣），溢色抑制把主色通道压向其余通道最大值。命令/桥 `setclip` 接受 `chroma:{enabled,colorHex,similarity,smoothness,spill}`，`state` 回显；关闭/undo 恢复原画面。
- **后台命令暂停/恢复（v0.9.5 件 4-1）**：作业面板/详情对运行中的命令提供暂停/恢复；随包 `desire-tools run` 安装 SIGUSR1/2，暂停时向整个子进程组发 SIGSTOP、恢复发 SIGCONT，看门狗 200ms tick 且暂停期间不累计超时（取消仍随时生效）。内置 Process 兜底路径同样支持 SIGSTOP/CONT 并把超时计时改成暂停感知；暂停不跨重启（重启标 interrupted）。桥新增 `POST /jobs/pause`、`/jobs/resume`。
- **邮件附件清单（v0.9.5 件 ⑫）**：`readDocument` 读 `.eml`/`.msg` 时在正文后附 `Attachments (N)` 清单（只列文件名与解码后字节数，不解码内容、不落盘，上限 50 条）。EML 读 `Content-Disposition: attachment` 的 filename/name（支持 RFC 2047 与 RFC 2231 编码）；MSG 读 CFB `__attach_version1.0_#…` 里的 3707/370E/3001/3704 名称与 0E20 大小。坏文件仍按错误返回，不崩。







### Changed

- **Agent file-edit history now covers Office edits**: `editDocument` (docx/xlsx/csv/tsv) records a whole-file before/after snapshot in Agent Actions and can be undone with the existing hash guard (files over the 8 MB snapshot cap are recorded as non-reversible); `organizeFiles` and `zipFiles` now appear in the audit log too, explicitly marked non-reversible.

### Fixed

- **The update banner no longer rearranges the browser chrome**: it used to sit above the tab strip, pushing the tabs down and drawing its text over the traffic lights; it now appears below the tab strip (and disappears with the chrome in site fullscreen), so the tabs stay put and the window controls are never covered.
- **The startup white block is gone for restored large windows**: a window restored from a saved 900×600-sized session to its real (large) frame could leave the web view — and its first paint — at the default content size, showing a 900×558 white rectangle in the page's top-left corner. The frame restorer now applies the saved frame immediately (the old 300 ms wait let the tab build its web view at the default size first) and nudges layout after it settles; each web view container also re-syncs its frame and the window layout when it enters the window (four short passes). Verified with a saved large-window relaunch: no default-sized patch in the first captured frame and webViewFrame == content area.
- **Large spreadsheets no longer lose rows when saved**: the xlsx writer now patches only the cells that changed and leaves every other `<row>`/`<c>` block untouched, so editing a sheet that the viewer only loaded partially (5,000 rows / 100 columns) preserves the rows and columns beyond the view, including their formulas and styles; `editDocument` can target an `.xlsx` worksheet by 1-based index or name instead of always using the first sheet. CSV/TSV files that exceed the editable view now block Save with an explanation instead of rewriting a truncated table.
- **表单预览窗口改为非模态（v0.9.5 件 3-1 收尾）**：审查界面从 SwiftUI `.sheet` 改为独立 NSWindow。模态 sheet 会让 AppKit 在 `terminate:` 前直接拒绝退出（日志 "App termination blocked by modal sheet"），预览开着时 ⌘Q/桥退出会永久挂住且不调用 `applicationShouldTerminate`；非模态窗口下退出恢复正常，也便于对照页面确认。




## [v0.9.4] - 2026-12-08
### Changed

- **VideoPro now opens as a full-bleed editor** instead of a card inside the toolbox: it takes the whole tab content area (the toolbox sidebar, title card and scroll padding are gone while editing), the preview grows with the window, and the long horizontal action row became a collapsible left sidebar grouped into Project / Media / Subtitles / Edit (the toggle is in the editor header and the choice is remembered). The floating ball steps aside while the editor is open so it cannot cover the sidebar or preview; "Toolbox" in the top bar returns to the tool list.

### Fixed

- Editing a sheet in place now keeps the formulas and styles of cells you did not touch (the old writer rewrote the whole sheet as plain values); edited cells become literals, row heights survive, and workbook.xml gets fullCalcOnLoad so Excel/LibreOffice recalculates on open. Untouched sheets and their formulas are unchanged.
- **Floating ball's fully expanded grid** now lines every capability cluster up on one left-aligned column (short clusters and a cluster's last row no longer centre themselves), uses a row height that includes the icon disc plus label (the last row and the "back to hub" chip no longer spill below the glass), and scales the disc and type with the Hub Size setting so Compact no longer overlaps. The overlay now actually receives the configured accent colour (cells stay neutral; only hover and "Ask this page" use the accent): the `.appAccent` environment modifier sat before `.overlay`, so the ball fell back to system blue regardless of the chosen theme colour.


### Added

- Split view now survives a relaunch: the window session stores its split partner tab ID and restores the pair only when both tabs come back (old sessions without the field decode unchanged; a missing or incognito partner silently falls back to a single pane).
- ImagePro's crop tool can straighten: an angle slider (±45°, reset) rotates and scales the image to cover the frame before cropping, with no transparent corners, one undo step for the whole straighten+crop, the same guarded path for Agent/replay via crop {rect, angle}, and the existing 0° crop behavior unchanged.
- VideoPro subtitle export offers SRT, VTT and a styled ASS: the ASS header now carries the subtitle track's title style (font, size, fill/outline colors, outline width, shadow, bold, alignment) with the project canvas as PlayRes, while SRT/VTT output stays byte-identical and the default ASS header is unchanged when no style is given; the bridge exportsubtitles command accepts format.
- DPP distribution gets a consistency gate and a generated adapter gallery: a CI job validates every docs/dpp-adapters package (unique names, hosts, desire/1 declarations) and the explicit spec/schema/SDK/website version mapping, while tools/gen-dpp-gallery.py builds website/dpp/adapters/ from the same JSON so the gallery lists each package's hosts, notes and raw install link without manual edits.
- Deleted conversations go to a 30-day Trash instead of vanishing: history and sidebar delete now soft-delete (live file and compacted archive kept), a Trash sheet lists them with Restore and Delete Permanently/Empty Trash, list/search/semantic sources exclude trashed chats, and startup purges items older than 30 days; bridge adds /conversations/trash|restore|purge while the existing /conversations/delete stays permanent for cleanup.
- Website Data management is scope-aware: settings can inspect and clear the Default store, a named profile, a container or a web app, and the lock icon's Clear Site Data now targets the current tab's own data store instead of always the Default one, so clearing on a profile/container tab no longer touches the wrong library; the bridge exposes /sitedata and /sitedata/remove with the same scopes.
- Word .docx files can be edited in place at paragraph level: the document viewer gains an Edit Paragraphs sheet and editDocument accepts {paragraph, value} edits, replacing only the paragraph's text while keeping the first run's formatting and leaving tables, images, headers, fields, content controls and tracked changes untouched; saving writes a .docx.bak and the packaged readDocument reflects the change.
- VideoPro's grade inspector has color scopes: a luma histogram plus RGB channel traces and clipped-pixel counts for the current frame (and a `scopes` command/bridge action returning the same arrays with a 64×64 vectorscope and BT.601 U/V density), so exposure and LUT choices can be judged by numbers instead of by eye.
- **作业面板可搜索与批量取消**：头部搜索框按标题/详情/错误/回执过滤，活动命令行作业带勾选框，Cancel Selected 批量取消并逐条回执；桥新增 `GET /jobs?q=` 与 `POST /jobs/cancel {ids:[…]}`（单 id 保持旧回执）。
- **选区改写可以直接写回页面**：在 contenteditable、textarea 或文本输入框里选中一段文字，划词条多出「改写」——预设（更短/更正式/更口语/润色）或自由要求流式预览，点“应用到页面”才以纯文本替换原片段，卡片可一键撤销（同一页面会话内）。密码/邮箱/支付/验证码/只读/`data-desire-no-edit` 一律拒绝，应用与撤销前都会复核元素、选中文本与前后指纹，页面脚本改动过就放弃；React 等受控输入把值还原时会提示该页不支持。桥新增 `/selection/rewrite`（可 `applyText` 直通、`anchor` 复用预览锚点）与 `/selection/undo`。
- **Crew 运行账本与中断续跑**：每次 crew 的目标、子任务状态/依赖/摘要/用量落盘（最多保留最近 5 次）。进程退出/崩溃时还在跑的任务在下次启动标成 interrupted，不自动重跑；面板顶部出现“上次 crew”卡（Resume 需确认，只重跑未开始/被中断且依赖就绪的任务，已完成任务绝不重跑，failed/cancelled 及其后继跳过并注明），桥新增 `GET /crew/history` 与 `POST /crew/resume`（续跑仍走原 worker 工具面与审批链）。
- **ImagePro 路径文字**：文字可附着到已有椭圆/圆或矩形（含圆角）形状层，沿轮廓逐字旋转排布（起始角度、顺时针、沿线偏移、半径外扩可调），CJK 按字宽、超长按路径截断；形状被编辑时文字跟着重渲染，形状删除/合并后回退为普通锚点文字。形状层选择在文字选项栏的 Path 菜单，参数在样式弹层；规格随 `.desimage` 工程保存。命令 `text` 接受 `pathLayer/pathStartAngle/pathClockwise/pathOffset/pathPadding`，状态里新增 `pathText`。
- **邮件取文（.eml / Outlook .msg）**：readDocument 经随包 Rust 提取器读邮件——EML 解析 MIME 折叠头、RFC 2047 encoded-word（B/Q + charset）、multipart 优先 text/plain（无则 HTML 去标签）、base64/quoted-printable 正文；MSG 读 Outlook 复合文档的标题/发件人/收件人/正文流（Unicode/ANSI）与提交时间，输出统一的 Markdown（标题 + From/To/Date + 正文）。














## [v0.9.3] - 2026-12-08
### Changed

- The large-image guard now covers every resolution-changing entry: resize and canvassize above the tier ask the same confirmation (and a 300MP canvas is refused), upscale rejects targets beyond the 250MP limit and confirms above 100MP instead of attempting a guaranteed OOM, and batch edits / recorded-action replays pre-check file headers and skip oversized images with a per-file failure instead of loading them silently.

### Added

- The table viewer exports every worksheet at once, and the agent's editDocument tool can now edit .xlsx cells (first sheet, value level) — other sheets, formulas and styles stay intact; .tsv edits keep tab delimiters.
- VideoPro can smart-cut a clip from its subtitle cues: silence gaps around the speech are removed with lead-in/out, subtitle and audio clips on every track shift with the cut, and the whole pass is one undo step (clip context menu "Smart Cut (subtitles)", `smartcut` command and bridge action).
- Named dataset collections now report what changed since the previous snapshot (+added/−removed) in the scheduled-task receipt and notification, `GET /dataset/diff`, and bridge-managed named specs (`/dataset/specs`); row reordering is not counted as a change.
- PowerPoint export now works end to end: the agent's exportPresentation tool, the presentation viewer's "Export PPTX…" and whiteboard → PPTX all write a real .pptx (deck title, multi-level bullets, speaker notes, and one image page per diagram block). The writer covers a minimal OOXML subset — no theme editing or animations — refuses to overwrite an existing file, and round-trips through the built-in reader.
- Searching saved conversations now finds turns that automatic compaction moved into the archived transcript: searchConversations and /conversations/search mark archive-only hits with archivedCount/archived (matchedIn=archive), readConversation restores the archived segment with [archived] lines, and the opt-in conversation semantic index includes archived turns. Conversations without an archive behave exactly as before.
- Scheduled workflows, page watches and dataset collection now run off-screen in the profile (or container) they were created under instead of always the Default profile, so background work sees the same login state and no cross-profile cookies leak. Rows show a profile badge (orange with "Profile deleted · Default" when the profile is gone), and the bridge exposes profileID/profileName/profileMissing on watches, datasets, workflows and tasks; /watches/check also returns a short text preview for diagnostics.
- ImagePro can turn a selection or a subject/color-range/luminance mask into a layer mask or a new masked layer in one command (`mask` with source selection|subject|color|luminance, target layerMask|newLayer, plus feather/radius/smooth/contrast/shift), with the mask aligned to the canvas and targeted empty masks rejected; dumpmask now falls back to the active layer's mask and lookImage mask shows it for self-check.
- Batch image editing can now remove each photo's background to a transparent PNG (batchEditImages cutout=true, format png; images without a detectable subject are counted as per-file failures), the editor gains an Auto Enhance button backed by enhance op=auto, and batch presets read the editor's own adjustment-preset library (with the old batch library still accepted); a person-silhouette fixture gives the batch cutout E2E a detectable subject.
- VideoPro can auto-reframe a clip for vertical delivery: the autoreframe command samples frames with Vision, keeps the subject centered as the canvas changes to 9:16 (or 1:1/16:9), and writes positionX/Y/scale keyframes with smoothing, speed limiting and lost-frame fallback as one undo step; preview mode only reports the plan, existing keyframes need confirmOverwrite, and a clip with no detectable subject fails with "No subject found". The clip context menu has an Auto-Reframe to 9:16 entry with the same confirmation.
- Markdown files open in a real workspace editor instead of the read-only ebook reader: source editing with a live preview (tables and images now render — the shared MarkdownHTMLCore gained GFM tables), Save with an atomic write and a .md.bak of the previous contents, and exports to Word and PDF; convertDocument accepts .md sources (docx/rtf/html/pdf/txt, Markdown tables survive into Word tables), and the bridge exposes the same save path as /markdown/save.
- DPP adapters can check for updates: each row's check button re-downloads the recorded sourceURL and compares a SHA-256 of the normalized package (install/verify timestamps and provenance ignored), reports up to date / update available / failed, and offers Install Update from the same HTTPS source while preserving the enabled state; the bridge exposes /dpp/adapters/check-update and /dpp/adapters/update, and non-HTTP(S) sources fail honestly instead of being silently installed.
- The packaged document extractor reads OpenDocument text (.odt) and EPUB (.epub): ODT paragraphs, headings and table cells (pipe-joined) come from content.xml, EPUB follows the OPF spine order and extracts XHTML text while skipping scripts/styles; readDocument routes both through the Rust helper (EPUB has no textutil fallback), and the release quality gate now runs cargo clippy -D warnings like CI does.












### Fixed

- Saving an .xlsx from the table viewer no longer writes CSV bytes into the workbook: CSV/TSV/XLSX each save in their own format, sheet switches keep unsaved edits, and an xlsx save replaces only the edited sheets (untouched sheets keep their formulas and styles, with a .bak snapshot first).
- Queued downloads keep their "waiting for slot" state across a relaunch instead of coming back as user-paused rows that Resume All could start past the concurrency limit; the queue marker is persisted as soon as a download is parked.
- Whiteboard HTML export renders flow and mindmap blocks as a node/edge list and a nested outline instead of dumping raw JSON or indented text into a paragraph.
- Switching a window's profile over the bridge now also updates the window's profile ID (not just its data store), so profile-scoped tabs and newly captured off-screen contexts follow the switch.





## [v0.9.2] - 2026-12-08
### Added

- Job details now follow the log tail while a job is running (refreshed every second, with a final read when it finishes), instead of requiring the Refresh button.
- DPP settings list the per-site actions you chose to always allow — with the declaring frame host and a Revoke button that makes the next call ask again.
- Tab groups keep their members across a relaunch (tab IDs are saved with the session), and closing a tab removes it from its group.
- The Agent capabilities page shows recent approval decisions (tool, site, allow/deny, source) with a deny-only filter and a clear action.
- Find and Markdown export now include turns that context compaction moved into the archived transcript, with the archived count exposed over the bridge.
- MCP servers can be edited and reconnected in place, duplicate server names are rejected instead of silently shadowing tools, and each server keeps a small log of notifications and stderr with a log sheet and bridge endpoint.



### Fixed

- The mixed-content indicator now only counts resources a page actually loads as subresources: schema.org microdata links, `canonical`/`alternate`, `preconnect`/`dns-prefetch` hints and icons no longer raise a false warning triangle. A YouTube watch page restored after restart keeps the normal lock (`link[itemprop=url]` used to be counted).
- Settings rows no longer squeeze their trailing controls into vertical one-character columns when the window is narrow: the Diagnostics status chips moved under the subtitle and wrap, capsule buttons keep their labels on one line, and the title column keeps a 120 pt minimum.
- A loading page no longer leaves a white block that doesn't match the window background: the web view's under-page backdrop follows the system appearance, and the window forces SwiftUI to re-lay out its content after launch and on resize, so a web view that started at the default window size catches up with the real one.
- The back/forward group is a visible pill again, using the same fill and hairline as the address bar: its left edge now sits at the toolbar's 12 pt margin instead of collapsing into the first bare icon, so the left and right toolbar margins read the same.
- A job that finishes while the agent is busy no longer consumes its only resume chance; queued commands start as soon as a dependency of any job kind finishes, and a restart marks every interrupted job instead of leaving it running forever.
- DPP adapters that were auto-disabled after repeated failures can be re-enabled or verified again, instead of requiring a delete and re-import.
- Downloads waiting for a free slot say "Waiting for slot" instead of pretending to be paused; Resume All no longer jumps the queue, and the speed-limit menu only appears for transfers that can enforce it.
- Background scheduled runs no longer add their conversation to the normal chat list; when a fallback profile also fails, the error reports both the primary and fallback reasons; and a cost budget warns once per day/month when a call cannot be priced instead of silently skipping.






## [v0.9.1] - 2026-12-08
### Added

- Page watches keep a bounded change history (last 12 changes with added/removed line counts and a before/after excerpt) shown in the Watch Center, with a one-click "Ask Agent" for any change.
- The find bar's other-tabs list now shows the first matching line and its context per tab, and the same scan is available over the bridge (`POST /find/other-tabs`).
- The DPP inspector keeps an event decision log (fired / suppressed / debounced / rate-limited / no delivery target) with a Simulate button and `GET /dpp/events/recent` + `POST /dpp/events/simulate` bridge endpoints.
- Scheduled tasks now record per-run prompt/completion tokens and model; each task shows today and 30-day usage with an estimated cost, and can enforce a daily token budget that skips runs (once-per-day notice) until tomorrow. Message attachment thumbnails are decoded once and cached.




### Fixed

- Clearing history for "Today", "Yesterday", "This Week" or "This Month" now removes that period instead of everything older than its start; the duplicate-history merge sheet edits the panel's active profile instead of a fresh default store, and a Safari bookmarks import keeps every leaf by reading the real `URIDictionary.title`.
- Editing a skill no longer drops its `vars`/`tools`/`triggers` frontmatter; memory import is available on an empty library; scheduled runs that were missed (no live session) now appear in the Inbox; and installing an extension package with a hung unpacker fails after 30 seconds instead of hanging forever. DPP events rejected by the rate window are no longer shown as fired.



## [v0.9.0] - 2026-12-07
### Fixed

- Update checks now tolerate GitHub API rate limits (common when a VPN/proxy exit IP is shared): a failed API call falls back to the releases feed and direct download URLs, so installing an update no longer fails with a misleading "Release has no macOS zip asset" error.
- Proxy body forwarding no longer reads past a chunk boundary and drops the extra bytes — chunked request/response bodies could otherwise stall or truncate under HTTPS inspection.
- Scan-to-login no longer polls silently when the server reports success without handing over a token pair, or when polling keeps failing (five consecutive errors now show a clear status and stop). The bridge's machine-readable event index lists every SSE kind, including page-watch alerts, budget warnings, crew and scheduled-task events.



### Added

- DPP page events now honor the documented object form: `text-change` events fire on the watched element's text changes, per-event debounce (0.5–60s) is applied, and numeric `compare` thresholds (gt/lt/eq) are evaluated host-side so monitor profiles can start a turn when a watched value crosses a threshold.
- Breakpoint body rewriting: a paused request can have its body replaced (request bodies up to 64 KB are sent with a recomputed Content-Length; chunked bodies are forwarded unchanged and cannot be rewritten) and/or its response body swapped for one you provide. The network inspector's paused card has a body editor (Rewrite request / Rewrite response), and the networkBreakpoints tool plus the bridge accept `decision: modify` with `requestBody`/`responseBody`.
- MCP sampling can ask per request: turning sampling on defaults to per-request consent (Allow Once / Allow Always / Deny, a 30-second timeout denies), "Allow Always" remembers the server, and the MCP settings row turns the prompt off. The bridge lists pending requests and can answer them.
- MCP servers granted roots access can be given extra folders (Add Folder… in the settings row); roots/list returns the agent workspace followed by the shared folders, and folders that no longer exist are silently skipped.
- Deleting a profile can now also clean its remote copies: a second confirmation offers "Delete and Clean Remote", which marks the profile's synced bookmarks, history and quick dials deleted on the server (dry-run count first; other profiles and global domains untouched). The bridge exposes the same operation.
- The toolbar shows a usage-mode badge when you are in Agent Workspace or Hybrid mode (click to see what the mode does, or switch); dropping files onto the tab strip opens them in a new tab with the matching viewer.
- Pages can declare test accounts (name, purpose, expiry — never credentials). The agent's protocol snapshot surfaces them so a login-wall test knows the site welcomes testing, and credentials are still never auto-filled.
- Third-party adapter rows have a Verify button: it runs a live extraction against an open matching tab, lists per-view element counts (with selector errors flagged) and stamps the adapter's freshness timestamp, so the "days since checked" hint has real data.









## [v0.8.100] - 2026-12-07
### Changed

- WebSocket traffic now works through HTTPS inspection: a successful Upgrade is relayed in both directions (instead of the old 502), with byte counts recorded in the inspector. Servers that reject the upgrade still fall back to the normal response path; excluded hosts keep tunneling.
- The agent's trafficLog now filters by kind (http / mitm / websocket) and by an `after` Unix timestamp, and WebSocket upgrade requests show up as kind=websocket with their byte counts.


### Added

- MCP tools can now return rich content: text alongside up to four images (sent to vision-capable models), structured output, resource links and audio placeholders. Images from MCP servers reach the model the same way screenshots do.
- MCP servers can now push changes: tools, prompts and resources list_changed notifications refresh the agent's tool table live, over stdio or a long-lived HTTP SSE channel (servers without one are detected and skipped). Server log messages surface through the bridge.
- MCP servers can now ask for more than tool calls: with the per-server sampling toggle on, a server can borrow the local model (token use is recorded); structured elicitation forms are answered in-app or through the bridge; and roots/list returns the agent workspace only when explicitly allowed.
- MCP tools can carry argument guards: per-tool rules (prefix/suffix/contains/notContains/regex) are checked before approval and before execution, so "always allow" no longer means "any argument". A JSON editor in the server settings and GET/POST /mcp/guards manage them; invalid regexes are rejected when saving.
- HTTPS inspection now captures request headers plus bounded request/response bodies (32 KB per side, binary detected and marked truncated). The network inspector expands each row into headers/body, copies a request as cURL, and the Ask-the-Agent draft and trafficLog include body snippets.
- Request breakpoints: a URL-contains rule can pause HTTPS requests before they reach the origin; the inspector lists them with Allow / Block / Mock buttons (30s auto-allow), and the agent's networkBreakpoints tool can list, set and resolve them. Decisions also support header rewrites.
- The agent can save a page's resources with savePageAssets: images, styles, scripts, fonts and media are deduped, filtered by kind, capped (50) and queued into Downloads with a page-assets manifest; the tool returns the filenames immediately.
- downloadPageLinks downloads links from the page matching a glob or substring (same-host by default), dedupes, caps the batch at 20 and queues through Downloads, returning the filenames immediately.
- exportPageAudio reads the page's article text aloud into an .m4a in Downloads using on-device speech (AVSpeechSynthesizer → AAC via afconvert), capped at 60 paragraphs; no network and no new dependency.
- Upstream proxy authentication: the local proxy chain now sends HTTP CONNECT Basic credentials or SOCKS5 username/password (RFC 1929), with the username in settings and the password in the Keychain. Bridge state reports username/hasPassword; direct WebKit proxy connections (no local proxy) still cannot send credentials.











## [v0.8.99] - 2026-12-07
### Added

- Per-tool MCP switches: each server's tool list now has checkboxes, and a disabled tool leaves the agent's tool list and prompt (re-enabling restores it). The choice persists across launches; `POST /mcp/tools` drives it and `GET /mcp` reports `disabledTools`.
- Per-download speed limits: the download row menu offers Unlimited / 1 MB/s / 500 KB/s / 100 KB/s (and `POST /downloads/limit` for automation), applied live by the Rust engine without restarting the transfer and kept with the row and its resume checkpoint. It stacks with the local proxy's global throttle.
- The agent can save a page's images in bulk (`downloadImages`): it filters by rendered size (default 200×200), dedupes, caps the batch (default 10, max 30), queues them through the download engine into Downloads and returns the filenames immediately. The tool-chain suite covers a fixture page with large, small and duplicate images.
- `savePageAsMarkdown` saves the current page's readable content as a Markdown file in Downloads: title, source URL, headings, paragraphs, lists, quotes, fenced code, links and images. It prefers the page's article/main element and returns the file path.
- MCP prompts and resources are now browsable from the server settings ("Prompts & Resources…"): insert a prompt into the Agent input or copy its name, copy a resource URI; `GET /mcp` lists prompts/resources per server.
- The network inspector's row menu can now ask the agent to investigate a request (a prefilled draft with method/status/URL/bytes/duration) or create a mock rule for it (path-based `urlContains`, 200 + empty JSON), alongside copying the URL and excluding the host.
- Two optional download completion actions in Settings › General: open the finished file with its default app, or reveal it in Finder (both off by default; opening wins when both are on).
- `readURLs` reads several links in one call (concurrency 4, per-link timeout, default 5 links): each result carries the title and a text preview, failures are marked individually. The tool is read-only and covered by the tool-chain suite with a fast page and a slow one.
- MCP remote servers can sign in with OAuth 2.1 (discovery, dynamic client registration, PKCE, Keychain tokens, automatic refresh and 401 retry); manual bearer tokens remain as a fallback.









### Changed

- MCP tools are now classified by their own annotations instead of always demanding approval: read-only tools run without a prompt, non-destructive writes can be remembered with "Always Allow", and destructive or unannotated tools still ask every time. Each server has a "Require approval for every tool" override, the approval card shows which MCP server a tool comes from, and `GET /mcp` exposes each tool's risk.
- The network inspector and the agent's `trafficLog` now record every request instead of one entry per connection: method, status, URL, bytes and duration for each request on a keep-alive connection, with a host filter in `trafficLog`. Plain HTTP (non-inspected) traffic stays connection-level because the proxy relays it without parsing.


### Security

- MCP server bearer tokens now live in the Keychain instead of `mcp-servers.json`: plaintext tokens from existing configs are migrated into the Keychain on launch and removed from the file, new tokens are only written to the Keychain, and deleting a server removes its token. `GET /mcp` reports `hasToken`; `POST /mcp/token` sets or clears one.


## [v0.8.98] - 2026-12-07
### Added

- Rust downloads now resume across a relaunch: pausing writes a checkpoint (URL, temp path, total size, segment count), quitting keeps the partial files, and resuming continues from the bytes already on disk instead of starting over. If the file changed size while paused, the download restarts cleanly; cancelling or completing removes the checkpoint and parts. New `download-resume` E2E restarts a hermetic instance to prove it.
- A network inspector (responsive bar network menu, Settings › Network, or `GET /proxy/local` events): recent requests with host, kind, bytes, duration, blocked/mocked badges and HTTPS URLs; filter by host or URL, show blocked/mocked only, copy the log as JSON, clear it (`POST /proxy/local/reset`), or stop inspecting a host with one click.


### Fixed

- What's New is now a structured per-version catalog: the sheet lists every release since the last seen version (so skipped versions are not lost), and `scripts/release.sh` refuses to ship unless the version being released has at least three highlights. v0.8.97 shipped with the previous version's highlights; the 0.8.98 sheet includes the 0.8.97 items for anyone who skipped it.

### Changed

- Network conditions now share one token bucket across every connection and both directions: a throttled page's total throughput matches the configured rate instead of multiplying with each parallel connection. `throttleHosts` (Settings › Network, `POST /proxy/local`) scopes throttling and added latency to the listed hosts, so a single site can be slowed without dragging the whole machine down.
- HTTPS inspection now keeps the client TLS connection alive for multiple requests instead of forcing a new CONNECT for every one, tunnels hosts listed in `mitmExcludeHosts` (Settings › Network or `POST /proxy/local`) without inspection for certificate-pinned and WebSocket sites, and answers WebSocket upgrade attempts with a clear 502 that points at the exclusion list instead of hanging. MITM connections are also counted in the proxy's connection stats now.



## [v0.8.97] - 2026-12-06
### Security

- MCP stdio servers no longer inherit the app's whole environment by default: new servers get a minimal set (PATH, HOME, TMPDIR, USER, SHELL, LANG, LC_*, TERM) plus their configured variables, so third-party servers can no longer read API keys or tokens from the app environment. Existing servers keep the old behaviour (explicit opt-in); a per-server "Inherit the app environment" toggle and `POST /mcp/inherit` switch it.

### Fixed

- Agent commands now die with their whole process group when the app quits or a call times out, so npm/node/python children no longer keep running in the background.
- Background command logs now stream while the command runs instead of arriving when it exits (the helper's output was being read with an API that waits for a full buffer or EOF).
- The local proxy now forwards plain-HTTP request bodies (Content-Length and chunked) instead of only the headers, and header reads stop exactly at the blank line so they no longer swallow the first body bytes. Previously any POST through the proxy (model requests, form submissions) was truncated and hung.



### Changed

- runCommand's description now states the actual rule: allowlisted binaries run without approval; anything else asks once and is added on approval.
- Background commands now run through the same supervisor as runCommand: output streams into the job log in full (not just the head and tail), and cancelling a job kills its whole process group.
- Downloads started outside a webview (scheduled downloads, portable-resume rows) now go through the local proxy when it is running, so network conditions, host rules and the traffic ledger apply to them too; the local proxy endpoint is snapshotted for URLSession and the download session is rebuilt when it starts or stops.
- New downloads (scheduled and direct URLSession rows) now go through the Rust engine: parallel Range requests, in-place pause/resume, and a SHA-256 recorded on the row (Copy SHA-256 in the row menu; `GET /downloads` exposes it). The helper unavailable or a start failure falls back to URLSession; behind the local proxy the engine uses one connection so throttling stays honest.




### Added

- The agent's file hands: readFile reads line ranges (startLine/endLine/tail) and detects UTF-16 and GB18030; listDirectory recurses with glob filters; archives now include 7z, tar.xz, tar.zst and tar.bz2 through the system tar, with a path preflight before extraction.
- A Rust helper (`desire-tools`) now ships inside the app: a thin extension host with a JSON-line protocol, registry, timeouts and a watchdog, built by a new Xcode script phase and signed with the app. First extensions: static page fetch with readability extraction (readURL tries it before falling back to the offscreen webview) and document extraction for xlsx/xlsb/xls/ods, docx and pptx (headings, tables, comments, speaker notes).
- Common read-only system tools (grep, find, ls, cat, head, tail, wc, file, diff, stat, du, which) join the command allowlist preset; existing allowlists are merged once.
- runCommand now runs through a supervisor: timeouts kill the whole process group (grandchildren included), long output keeps both the beginning and the end, and commands can run under a macOS sandbox — read-only (no writes outside temp, no network) or workspace-write — from Settings → AI → System Access.
- A design for the local network proxy (throttling, host rules, traffic ledger) is in docs/RUST-TOOLS-DESIGN.md §10 — pending approval before implementation.
- Network conditions in responsive mode: a local proxy throttles bandwidth and latency (Slow 3G / Fast 3G / Wi-Fi presets or a custom rate), blocks or allows hosts, and keeps a per-host traffic ledger. Off by default; it chains to your own proxy when one is configured.
- HTTPS 检查（本地代理批 3b，默认关闭）：本地 CA + TLS 终止，支持响应 mock、请求头改写与 URL 级流量日志。CA 由 `desire-tools mitm-ca` 生成、私钥只存钥匙串；信任安装/移除走系统用户域（需用户授权）。设置 › 网络新增 Local Proxy 分区（预设、拦截/放行主机、CA 状态与信任按钮、mock 与请求头编辑器），桥新增 `GET/POST /proxy/mitm/ca`，`POST /proxy/local` 接受 `httpsInspection`/`mitmHosts`/`mocks`/`requestHeaders`，`/proxy/local` 返回 `urls` 与 `mocked`。
- `GET /downloads` now includes each row's failure reason (`error`), so tests and diagnostics can tell a proxy block from a DNS or TLS failure.
- A Rust download engine (`desire-tools download`): parallel Range requests (4 by default, single stream when the server ignores Range), 250 ms progress events, pause/resume/cancel over the control channel, and a SHA-256 of the finished file (optional expected-hash check).
- The agent can now drive the local proxy: `networkConditions` (throttle presets or a custom rate, block/allow hosts), `mockResponse` (add/clear/list HTTPS response mocks, with an explicit error when no trusted CA exists) and `trafficLog` (read-only request/blocked/mocked counts, per-host bytes and recent URLs). New eval case E72 and tool-chain checks cover them.











## [v0.8.96] - 2026-12-06
### Changed

- On-device transcription reports progress and can be cancelled; the editor transcribes every clip on the timeline with the right timeline/source offsets and speed scaling; explainer videos burn their narration captions into the mp4 and the project (captions: false to opt out).
- Global Privacy Control now also sends the Sec-GPC: 1 request header on macOS 27+ (main document and subresources; web app windows pick it up when the window is created).


### Added

- Web app windows get real OAuth popups (window.opener preserved), working alert/confirm/prompt dialogs, the phishing warning page with Continue/Back, certificate challenge handling, and per-app window size/position memory.
- VideoPro subtitle list: edit cue text and in/out points, merge adjacent cues, split a cue, delete, jump to a cue; import into a chosen or new track; export one track or a bilingual SRT; rename subtitle tracks.
- Translate subtitles on-device into a second text track placed above the original — batched through Apple Translation, with progress, cancel and a per-cue cache; the language pack is never downloaded without a click.
- Unified backup now covers whiteboards, scheduled tasks and job templates, skills, RSS subscriptions, form profiles, site settings, permission rules and tab groups (archive v2; v1 backups still import).
- Pin conversations to the top of the history list: right-click Pin/Unpin, a Pinned group sorted by pin time, and a pin badge in the row.
- Agent tools: getConsoleLogs (page console with level/text filters), manageDownloads (pause/resume/remove), listWebApps/installWebApp/openWebApp/closeWebApp, and searchHistory mode=semantic.






### Fixed

- Web app windows can now download files, pick files for uploads and use site camera/microphone/location permissions — the window shares the main browser's download queue and per-site permission rules instead of failing silently.
- Web app windows convert attachments and other non-displayable responses to downloads explicitly (WebKit stops doing that on its own once a navigation policy is implemented).



## [v0.8.95] - 2026-12-06
### Changed

- 约定遵从巡检：修掉 3 处 `Color.accentColor`、8 处 `ForEach(indices, id: \.self)`、两处工具失败缺 `Error: ` 前缀；新增 `tests/check-conventions.py` 进 run.sh。

### Fixed

- 推广位（DPP）同步：九个删除函数里七个同步实体此前**从不记墓碑**、墓碑表只在内存、清账用空密钥二次 HMAC 永远对不上；目标/账号/竞品源拿 `createdAt` 当 LWW 戳导致修改传不过去。现在删除落盘、清账按真实 id 的 HMAC 对账、三个模型加 `updatedAt`（缺键回落），远端修改晚于删除才复活。
- 服务端墓碑的 payload 为 NULL：promotion / jobs / excerpts / clipboard 四个域的应用侧只处理带载荷条目，**远端删除整条被跳过**——改为先按 HMAC 反查本机实体应用墓碑（LWW：本机更新更晚则保留）。
- 更新回退：全量资产选择没排除 `.delta.zip`，差量失败后会把差量包当全量解包（真实 v0.8.94 包实测 Couldn't unpack）——按架构 + 非差量选择。
- 地址栏输入框在两种主题下几乎与工具栏同色（用户反馈「背景没了」）：改为跟随主题的浅填充 + 细描边。




### Added

- 网页应用装进启动台：安装时可生成轻量启动器 .app（站点图标、按完整路径寻址），点它经 `desire://` 深链唤起应用窗；`desire://` 深链补齐 GURL 入口（此前只认 http(s)），冷启动由 ContentView 消费 pending。
- 更新链路：常开期间定时复查（默认 6 小时，可调）、横幅关闭跨重启记住、设置页自更新分支补「查看发布说明」；新增真实发布包演练脚本（真 CI 差量经客户端回放器逐文件对齐、真包异证书拒绝）。
- 本地化补齐：226 条英文键补简体/繁体中文、96 条中文键补英文、删 314 条死键；新增覆盖闸（被源码引用的键三语齐全、stale 键必须仍被引用）。
- 按站点禁用 JavaScript（每次导航覆盖 `allowsContentJavaScript`；地址栏 JS 徽标一键恢复；Agent `executeJS` 与桥 `/execute` 返回明确错误）；GPC 信号开关（`navigator.globalPrivacyControl`）。
- 应用内代理：设置 → 网络（HTTP CONNECT / SOCKS5），网页 data store、所有 URLSession 请求与 ffmpeg 共用一份设置；局域网远程控制与媒体导出保持直连。
- 视频自动字幕：VideoPro「生成字幕…」与 Agent 工具 `transcribeVideo`（端上 Speech 框架、零 token）；语言包未装时明确提示、只在你点击后触发系统下载。







## [v0.8.94] - 2026-12-06
### Changed

- **更新横幅接回、进度按字节**（v0.8.94 件 3）：`UpdateBannerView` 从定义起一直没接线；现在窗口顶部横幅显示新版本、预计下载大小（差量优先）与下载百分比，可按标签关闭（换新版会重新出现）；下载进度改为 delegate 逐块回报（此前只有 0.95 / 1.0 两个刻度）。桥 `/update` 同时给出 `estimatedBytes` / `installMethod` / `identityBinding`。
- **发布资产回验不再假定 3 个文件**（v0.8.94）：差量包是可选的第四个资产；回验改为逐个检查本地待上传文件，并要求每个 zip 都出现在 `SHASUMS256.txt` 里。
- **启动审计口径修正**（v0.8.94 件 9）：`LaunchAudit` 的总时长只算到"首窗出现"，首窗之后的 mark（第二次 ContentView、窗口自愈的 `heal.*`）另列 `postWindow`——此前算到最后一个 mark，perf-probe 在启动 4 秒后读数会把自愈/二次建窗算进启动耗时（冷样本 457 / 816ms 的 816 就是它，同一进程的首窗审计并未超预算）。`/diag/startup` 同口径；AGENTS 里"崩溃后首启无窗仍是待修项"的过时说法一并订正（现有多层兜底与 `tools/crash-restore-probe.sh`）。
- **测试脚本清剿**（v0.8.94 件 9）：删除 `scripts/perf-launch.sh`（按进程名 `pkill -9 -x Desire`，会连安装版一起杀；且不带 `--data-dir`，是 `tools/launch-hermetic.sh` 之前的老启动器）；`tests/check-instance-targeting.py` 的扫描范围加到 `scripts/`（此前的"全仓零命中"验收并不成立）；`tests/dpp-e2e/README.md` 的过时启动说明一并订正。
- **execution-e2e 入口不再要求实例已激活**（v0.8.94 件 8）：新增 `FOREGROUND_MUSCLES = {12}` 按块清单——MUSCLE12（归档恢复到新窗）仍借到前台、跑完归还，其余块在后台实例上跑（浏览器端点与合成输入不需要前台）。锁屏状态实测 **186/191**：失败的 5 项全是"授权窗无人点 / 无法激活"的环境约束（提醒与日历 TCC 4 项、MUSCLE12 借不到前台），不是产品失败；等用户在场复测。





### Added

- **更新链路自动化**（v0.8.94）：桥新增 `GET /update`（已装版本 / 最新标签 / 是否可更新 / 安装状态与错误 / 架构）与 `POST /update/check`；`tests/update-e2e.py` 用假 Release feed + 隔离副本覆盖同版不重装、旧版不降级、坏哈希拒绝、坏签名拒绝、正常更新与带参数重启（22 项，绝不动 `/Applications`）。
- **应用内差量更新**（v0.8.94 件 2）：发布流水线自动产出 `Desire-v<旧>-to-v<新>-<arch>.delta.zip`（逐文件比对 + bsdiff 补丁，CI 内用 bspatch 回放自检、逐文件核对）；客户端按已装版本选差量，未变文件从已装包克隆（APFS 写时复制，不走网络），补丁回放后逐文件核对 SHA-256、验签通过才替换，任何一步失败自动回退全量。实测 v0.8.92 → v0.8.93 只有主二进制与 5 个小文件变了，差量 9–14MB（全量 57MB）。bsdiff/bspatch 4.3 源码随 `tools/third_party/bsdiff` 进入仓库（BSD 2-clause，仅开发/发布用，不进应用包）。
- **Web Inspector 入口**（v0.8.94 件 6）：公开 API `WKWebView.isInspectable` 在 Debug 与 `--automation` 实例默认打开、Release 默认关（设置 → Developer 可开），Safari 的「开发」菜单因此能列出并检查 Desire 的页面；「检查元素」显示前会先把当前页的可检查性打开（即时生效）；`/diag/health` 新增 `webInspector`（enabled / debugBuild / automation / preference）。`docs/DEVTOOLS2-DECISION.md` §5 的"无私有用法"说法按存量代码订正——菜单自 0.3.x 起用受守卫的 KVC 调 `_inspector.show`，本版没有新增私有用法；自绘 Sources/Timeline/Audit 仍不做。



### Fixed

- **更新提示按版本比较**（v0.8.94）：此前用"这个标签见过没有"判断有无更新，导致全新安装最新版仍提示并允许重装同版、比线上新的开发构建被提示"降级"、手动"检查更新"一次之后更新入口反而消失。现在按 `CFBundleShortVersionString` 的数值段比较（`App/UpdateVersion.swift`，纯逻辑进 harness）。
- **应用内更新按运行架构选发布资产**（v0.8.94）：资产过滤写死 `macos-arm64`，Intel 包每版都发、应用内却一直报"没有 macOS zip 资产"。
- **应用内更新收尾**（v0.8.94）：装完清理临时目录（此前每次更新都在系统临时目录留下一整包，本机 12-01 那次留下的 53MB `update.zip` 还在）；重启改用 `NSWorkspace` 强制新实例（旧进程还活着时 `open` 只会 activate），并保留 `--data-dir` / `--automation`（封闭实例更新后仍是封闭实例）。
- **白板图片不再每次启动重传、且能续命**（v0.8.94 件 4）：blob 引用表落盘（sha256 → blob id / 大小 / 上传时间），重启直接复用（v0.8.93 的内存缓存每次重启把每张图重传一遍，白占 1GB 账号配额）；上传满 3.5 天走新的 `POST /remote/blobs/{id}/renew`（服务端只延长未过期的 blob，已过期不复活）；续命 404 时由持有原图的设备重传并推一次板，补图的设备也记引用。E2E 18/18（重启不重传、2 天寿命被推回 7 天、过期后换新引用且新设备仍拿到同一张图）；服务端冒烟 38/38。
- **墓碑清理收尾**（v0.8.94 件 5）：电子书签域此前是唯一漏掉的落盘墓碑（只增不减），现在加载时同样按 90 天 / 每域 2000 条裁剪；`/sync/status` 的 `pendingDeletions` 从 5 个旧域扩到全 15 域，并新增 `prunedDeletions`（按域累计裁剪数，落偏好，设置页/诊断可读）；设置页同步说明补上清理口径。promotion 域的墓碑只在内存（不落盘），没有可累积的清理对象——持久化它是另一件事，见规划稿遗留。





### Security

- **应用内更新在替换前校验代码签名**（v0.8.94）：此前只校验 zip 的 SHA256，而 `SHASUMS256.txt` 与 zip 同处一个 Release——同一个信任来源，只能证明"下载没坏"。现在解包后、替换前先验完整性（`codesign --verify --deep --strict`），再要求新包由**当前已安装版本**的同一张签名证书签发（比对叶子证书 DER 的 SHA-256；自签身份没有信任锚，`-R` 指定要求会被"证书不受信任"误杀，实测过）——拿不到 CI 的签名密钥就装不上；本机 adhoc 开发构建没有证书，退化为完整性校验并把口径记进偏好（`/update.identityBinding`，`App/UpdateChecker.swift`）。


## [v0.8.93] - 2026-12-05
### Added

- 白板图片跨设备：白板里的截图/图片块不再只留在创建它的那台机器上——图片经账号级的端到端加密 blob 同步，另一台设备自己取回、校验后补齐（单张 ≤2MB、每板 ≤4 张；更大的仍显示"未同步图片"占位）
- 产物可以整份下载到手机：产物详情新增「保存到手机」——文件本体经端到端加密的 blob 送至手机，校验后交给系统面板存储或分享（文件夹仍逐项处理）


### Changed

- 客户端同步删除记录（墓碑）按 90 天与每域 2000 条自动清理：长期多设备反复增删不再让同步状态无限增长（服务端本就按游标 + 30 天清理；History 的既有上限与档案 / 引擎墓碑的 180 天时限不变）
- DevTools 2.0 评估结论（文档）：公开接口只支持打开系统 Web Inspector，自绘 Sources / Timeline / Storage Audit 不可行（无公开 API、私有接口维护成本过高）；后续只做 isInspectable 入口与现有 Console 增强。无头测试档结论同样落档：依赖 WindowServer 的判据不成立，维持"后台启动 + 按需借用前台"


### Fixed

- 远程产物预览的大负载：图片与 PDF 此前整份塞进一帧，而中继单帧上限 32KB——超过约 16KB 的文件一律被拒收，两端都只表现为“转圈到超时”。现在图片、PDF 与大文本经端到端加密的 blob 送达，手机端取回后解密并校验；单帧超限时 Mac 会明确回错并在日志里点名，不再静默丢帧


## [v0.8.92] - 2026-12-05
### Changed

- CI 增加 iOS 模拟器构建（零警告），界面改动不再等到发版才发现编译错误

### Fixed

- **DPP 一键上板恢复**：让 Agent「把商品列表做成白板」时，`whiteboard from:"extract"` 一直报「先调用 pageExtract」——`pageExtract` 改成显式截断契约后，结果信封由裸数组变成了 `{items, truncated, …}` 对象，而出板解析器只认旧形态。现在两种信封都认；抽取被截断时，说明块写明还有多少条未取回。
- **同步清理（服务端）恢复完整执行**：每轮墓碑 GC 在删完各域墓碑后会中断——「每用户游标行上限」那句引用了表里不存在的 `id` 列（主键其实是 `user_id + domain + device_id`），排在它后面的审计事件修剪、过期设备游标清理因此从未执行，`POST /sync/gc` 一直返回 500（v0.8.81 起）。现在按复合主键取保留集；GC 冒烟补上「上限裁剪」与「审计修剪」两组断言。
- **后端启动命令补上 `--bin desire-api`**：`desire-api` 这个包里有 `desire-admin` 和 `desire-api` 两个可执行文件，`cargo run -p desire-api` 不指名会直接报错——`scripts/dev-stack.sh up` 和 CI 的 rust job 都受影响。
- 应用在有待上传的同步数据时，经自动化桥或终止信号发起的退出会卡住不退（⌘Q 不受影响）：现在这类退出先把待上传的数据推完再退出




### Added

- **钓鱼防护（Safe Browsing，默认关闭）**：设置 → 隐私新增「Phishing Protection」。打开后每 24 小时从 PhishTank 下载已知钓鱼站点的名单，只在本机匹配——浏览时不向任何一方发送你访问的网址；打开名单内的站点前显示警告页（返回 / 继续访问·本站 7 天内不再提醒 / 去名单源核实）。名单源只有 PhishTank（Cisco Talos 维护的社区名单，免费，允许商业项目接入）：在 phishtank.org 免费注册后把 app key 填进设置；没填 key 时处于未就绪、不拦任何站。名单缺失或超过 7 天未更新时停止拦截；关闭后不执行任何检查。随包带 Public Suffix List（publicsuffix.org，MPL 2.0）用于注册域解析。
- **密码与支付卡可以跨设备同步**：设置 → 同步 → Sync Categories 新增 Passwords 与 Payment Cards 两个类目，**默认关闭**。打开时有一次说明：凭据会用一把与账号密码绑定的密钥在本机加密，再经服务器中转——服务器只看得到密文，但知道你账号密码的人就能解开，所以账号密码要足够强。一条凭据一条记录，修改和删除按时间先后在设备间收敛；卡的安全码（CVV）照旧从不保存、不同步。
- **技能、模型档案与自定义搜索引擎可以跨设备同步**：设置 → 同步 → Sync Categories 新增 Skills 类目（**默认关闭**）——打开后技能目录里的文件（含多文件技能的附属文件）在设备间同步，谁改的、在哪台设备上删的都算。模型服务档案与自定义搜索引擎随原有的 Agent Prompt 类目走：新建、修改、删除按时间先后在设备间收敛。**Key 永不离开本机**，档案里的「额外请求头」也不同步——另一台设备收到的是没有 Key、没有请求头的档案，需要自己填；内置的预设服务不参与同步。
- 服务端（远程大文件中转，迁移 0023）：手机与 Mac 之间的任意文件经 `/remote/blobs` 中转——请求体与元信息（文件名 / MIME / SHA-256）都是端到端密文，服务器只记大小；流式落盘，单文件默认 100MB、每账号 1GB、保留 7 天，取走方落盘成功后删除，离线超过一天可按列表补投
- 手机通过 Desire Remote 发来的任意文件（不再限于图片）经服务器中转落到 Mac：端到端加密，Mac 校验后保存到 Agent 工作区并回执手机；Mac 离线时错过的文件在上线后自动补收
- Desire Remote（iOS）：输入栏新增「发文件」，任意类型的文档经端到端加密中转发给 Mac，不再要求 Mac 在线（单份上限 50MB）；Mac 保存成功或拒收后在对话里提示
- 产物预览：iOS 上可以看桌面 Agent 产出的视频/音频（前 60 秒、720p 片段）与视频首帧，文件夹可逐层展开，docx / xlsx 能看抽出的文本；片段经端到端加密的 blob 通道送到手机，Mac 上没装 ffmpeg 时视频退回首帧








## [v0.8.91] - 2026-12-05
### Changed

- 以 `--data-dir` 启动的封闭实例，"保存到下载"类输出（下载、整页截图、GIF、讲解视频、白板导出、研究简报等）统一落 `<data-dir>/Downloads`，不再写进真实的下载目录——此前是封闭模式唯一漏掉的旁路，而且无人值守时首次访问会卡在系统的"访问下载文件夹"授权窗上（190 套件因此两次卡死 7 分钟）。批量下载的默认根目录同样跟随；评估集导出（`~/Documents/DesireAgent` 写死了真实目录）改为落 Agent 工作目录。桥 `/state` 新增 `downloads` 字段，套件从那里取目录。

### Removed

- 快捷键设置里的「Toggle Full Screen ⌃⌘F」：全屏菜单项有意沿用系统自带的那一条（标题随全屏状态自动切换），这条映射没有任何菜单项消费——设置页里摆着一个改了不生效的开关。
- 死配置清理：响应式模式里从未接线的「网络节流」（`ResponsiveConfig.networkThrottle` / `ThrottlePreset`）删除——旧会话档带着这个键也能读（多余键忽略，harness 有回归用例）；VideoEditorStore 里"文字片段暂不进导出"的陈旧注释按现状改写（文字经 `textClipVideo` 小视频进合成，预览与导出走同一个 buildComposition）。网络节流不做（WebKit 无 API）。

### Fixed

- Agent 工具定级：`getTabResources`（只读各标签缓存的 DOM/长任务计数）此前落进默认的"Changes state"——只读查询也要用户点一次审批；现归入只读集自动执行（E41 资源工具契约首跑抓到）。
- ImagePro `preset` 的 `delete` 现在接受 `name` 或 `id`（与 `apply` 一致）：此前工具说明只写了 `name`，模型按名字删却得到 "preset not found"（E53 首跑抓到）。
- 旁路记账补全：截图 OCR 翻译、桥的划词端点与研究简报的模型调用此前不记 token；现在逐笔记到会话内最近的助手消息（kind：`ocrTranslation` / `selectionAssist` / `research`），进成本与用量统计。桥 `/agent/messages` 的消息新增 `bypassUsage`（kind/模型/token）供只读核对。
- 评估门控：0.8.91 件 7 首版把 E41/E44/E52–E55/E68 加进了门控字典却没加进入口元组，等于不门控（本地专属用例在不设环境变量时也会跑）；现已补齐，并抽出 `activate_bridge_app`（按路径激活桥所在实例）供浏览器用例复用。
- VideoPro 合成：片段起止时间不在 1/600s 刻度上时（例如按实测旁白时长排的静帧），合成指令把片段判成"该区间不活跃"，导出/取帧只剩画布底色——活跃判定的容差从 1e-6 秒放宽到一个刻度。界面编辑的时间都在刻度上，此前没暴露；讲解视频 E67 首跑抓到（四段只活一段）。
- 封闭实例不再改写用户的窗口位置：AppKit/SwiftUI 的窗口位置自动保存（`NSWindow Frame main-AppWindow-1` 等）绕过偏好隔离域直写真实偏好，2026-11-30 加的 KVO 守卫从未生效（`setFrameAutosaveName:` 返回 Bool，不触发自动通知）。现在封闭模式直接在 `NSWindow` 上拦掉挂名与存帧，`/state` 的 `startup.windowFrames` 报告结果，agent-eval 把它列为第四项封闭性闸门。
- 白板离屏渲染：同一 webview 里第二次及之后的同块数渲染不再超时。前端完成信号存的是"已完成的块数"，块数不变时 React 跳过更新、不再上报渲染结果——讲解视频从第二张文字卡片起每张等满 15 秒后失败（批量成片整批受影响）。改为每次渲染带代数、完成计数只增不减。
- 讲解视频的分镜解析不再把纯数字/纯标点片段当成一段旁白：模型没按格式回答时，`[0]` 这类碎片曾被解析成"旁白为 0"的分镜并照常成片；现在直接判为无有效分镜并要求重写。
- 没开编辑器时的「在 VideoPro 里打开」（讲解视频产物卡、素材互通「加入 VideoPro」）真正能打开了：此前只是新建一个标签并把 `desire://tools/videoEditor` 当网址塞进去，内页从不路由，编辑器永远不登记——静默等满 6 秒什么都不发生。现在经内页路由打开（与菜单同一条路），三处入口共用一个助手。
- 右键菜单让页面先决定（件 5 回归）：页面自己处理过的右键（自定义菜单、`preventDefault`）不再被 Desire 的菜单压过——此前监听挂在捕获阶段，Agent 右键后宿主菜单照样弹出，菜单的模态循环把主线程卡住，Agent 回合与自动化桥一起失联；脚本合成的 contextmenu 事件不再弹菜单。
- "发送到 → 白板"的图片落在活跃会话的白板上：此前落到兜底板，有活跃会话时在白板面板里看不到（件 10）。
- 鼠标悬停标签预览不再唤醒刚恢复的懒建标签（perf-probe 的"懒建意外建"因此报 1）。




### Added

- 整页截图（PNG 长图）：菜单「整页截图（PNG）」（默认 ⌃⇧⌘5，可改键）把整页存成 PNG，存进截图目录、首张自动在当前标签打开；短页 2×、超过 20000px 降 1×、再长则均分成多张（`-01/-02`）。此前菜单里的 "Full-Page Screenshot" 存的其实是 PDF——该项改名「整页 PDF…」。**分片截取**：PDF 单页规格上限是 14400pt（200in），`createPDF` 超出部分会被静默截掉，更长的页面现在临时上移文档逐片出 PDF 再拼回；fixed/sticky 元素只在页首保留一次，截完还原页面状态；截前先等页面高度稳定（≤1.5s），截完仍在长的页面回执标 `truncated`（懒加载/无限滚动只含已加载内容）。桥 `POST /screenshot/fullpage {format:"png"}` 返回文件与尺寸；Agent 新增 `screenshotFullPage`（产物进下载目录、回路径与降档/分段/截断说明）。整页 PDF 路径仍受 14400pt 规格限制。
- 贴图：把图片钉在屏幕上（截图工具条「贴到屏幕」、菜单「把剪贴板图片贴到屏幕」⌃⌥⌘V）。非激活浮窗——置顶、跨 Space、全屏之上可见，点/拖/滚轮都不抢正在用的应用的焦点；拖动移动、滚轮缩放（光标为锚）、⌘滚轮调不透明度、双击收成边缘小方块、右键菜单（复制/另存/识别文字/取色/旋转/不透明度/收起/关闭）。桥 `GET /pins`、`POST /pins`（create/update/close/closeAll）、`POST /pins/ocr`、`POST /pins/color`。贴图是临时物，跨重启不恢复。
- 窗口截图（⌃⇧⌘6 / 菜单「Screenshot Window…」）：悬停高亮选窗口、点击截取单窗口（不含阴影），进同一个标注工具条；区域截图里按 Space 可切到窗口模式。桥 `GET /capture/status`、`GET /capture/windows`、`POST /capture/pick`、`POST /screenshot/window`。需要「屏幕录制」权限。
- GIF 录制（菜单 File › Record GIF，10/15/20 帧/秒，⌃⇧⌘7）：点窗口或拖框选区域 → 悬浮条显示计时/帧数，停止或满 30 秒自动收尾 → 产物存下载目录，悬浮条上可复制/在访达中显示。长边封顶 1280；装了 ffmpeg 先做两遍调色（palettegen/paletteuse），没装走 ImageIO；帧延时取真实时间戳之差，停住不动的画面只占一帧；先写 `.partial.gif` 成功才改名。桥 `GET /gif/status`、`POST /gif/start|stop|cancel|record`。需要「屏幕录制」权限。
- 右键菜单补全：图片加「复制图片 / 存储为… / 共享… / 加入 VideoPro」；链接加「在新窗口打开 / 共享链接…」；选区加「用默认搜索引擎搜索 / 翻译（译文进剪贴板）/ 共享选区…」；**页面空白处**现在也接管（返回 / 前进 / 重新加载 / 共享页面… / 整页截图 PNG / 整页 PDF / 打印 / 检查元素）。输入框、可编辑区与 canvas 这类应用型画布保持原生菜单（剪切/粘贴不丢、不与站点自己的右键菜单叠两份）。条目表是纯模型 `PageContextMenuModel`（进 harness）；桥 `GET /contextmenu/entries`，自动化实例另有干跑开关 `POST /contextmenu/dryrun` + `GET /contextmenu/last`（菜单是模态的，无人值守不能真弹）。
- 出声标签中心 + 媒体键：任一标签出声时工具栏右侧才出现扬声器菜单（不占固定槽位、不改默认布局）——列出声标签，逐个暂停/静音或跳过去，底部「全部暂停」；Media 菜单新增「暂停全部标签」（静音只是听不见，暂停才真停）。Desire 在前台时，播放/暂停键转发给最近一个出声标签：再按一次在同一个标签上恢复；没有可暂停/可恢复的不拦，交给系统。修：后台标签被暂停后"出声"标记不再停在旧值（后台标签的页面上报本来就不送达，宿主发起的暂停/恢复现在同步改写）。桥 `GET /media/audio`、`POST /media/pause`、`POST /media/key`。
- Agent 工具 `pinImage`：把图片文件（工作区/下载/文稿/桌面内）或剪贴板图片贴到屏幕上——置顶、跨 Space、不夺焦点；`list` 列出贴图、`close` 按 id 关闭、`closeAll` 全关，`pin` 可带初始 `scale`/`opacity`。失败一律 `Error:` 前缀；定级 sideEffect（会在用户屏幕上弹窗），子代理不可用。
- Agent 工具 `recordGIF`：按窗口（`title`/`bundle` 子串或点 `x,y`）或屏幕区域（`region {x,y,w,h}`）录制 GIF 到下载目录，`fps` 10|15|20、`seconds` 0.5–30；到时长/帧数上限提前出片，系统停流报错不出片。需要「屏幕录制」权限；定级 sideEffect，研究/写作模式与子代理不提供，自带等待参数不套工具超时。
- 能力页分组自发现：类目改用 `AgentToolCatalog.classify`（与系统提示词的工具索引同一套分类），新增工具自动落组——此前是一张手写的分类表，没登记的 200+ 个工具全掉进「其他」。截图族（screenshot / screenshotElement / screenshotFullPage / pinImage / recordGIF）整族归「媒体」。
- 工具目录对账（防漂移）：`GET /agent/tool-catalog` 新增 `defs` / `builtInDefs` / `mcpDefs` / `uniqueNames` / `duplicateNames`；`tests/tool-catalog-e2e.py` 断言 `count == defs == 分组计数之和`、工具名唯一、新工具在工具面可查。注释里手写的「工具已 283 个」改为历史口径（实际条数以这里为准）。
- 命令面漂移对账 `tests/check-capture-actions.py`（接入 `tests/run.sh`；`--fix` 刷新工具名 fixture）：右键菜单条目 ↔ 文案 ↔ 执行分支、快捷键登记 ↔ 菜单使用、`toolDefs` ↔ 分发分支、`tests/fixtures/tool-names.txt` ↔ `toolDefs`。首跑即抓到三处存量漂移：工具名清单停在 286 个（实际 308，分类覆盖率是在过期名单上算的）、`toggleFullScreen` 死映射、useTools 分发形态未被识别。`tests/video-pro-actions.py` 一并接入 run.sh。
- GIF 目标解析收口到 `GIFRecorder.resolveTarget`（桥 `POST /gif/*` 与 Agent 工具 `recordGIF` 共用一份），并新增无人值守的定时录制 `GIFRecorder.record(target:fps:seconds:)`。
- 讲解视频（`makeExplainer`）：给 Agent 一份分镜（`storyboard`，模型的唯一产出物），后台用系统语音逐句合成旁白、按分镜取画面（页面分区裁剪 / 整屏快照 / 文字卡片），在进程内拼成 VideoPro 工程并按预设导出——产物是一个文件夹（mp4、`.srt` 字幕、`project.dtl`、`narration.m4a`、`visuals/`），可在 VideoPro 里打开继续精剪。工具立刻回任务 id（不阻塞回合），`explainerStatus` 查进度与逐段时间；入口还有工具菜单、命令面板与页面右键「把这个页面做成讲解视频…」（交给 Agent 读懂页面后调用）。桥：`POST /explainer/start|cancel|open`、`GET /explainer/status`。诚实边界：旁白是系统语音、画面是截图/卡片，不是神经网络配音或生成镜头。
- 分镜的宽松解析与规整（`ExplainerStoryboard`，纯逻辑进 tests/run.sh）：认围栏/夹杂文字/字段别名；超长旁白按句切成续段而不是截断；少于 3 段只提示、多于 12 段截尾；时间轴逐段显式起点（旁白时长 + 0.4s 留白），字幕一句一条。
- 讲解视频批量成片：`makeExplainer` 接受多来源——`sources`（地址数组或对象，可各带标题与分镜）/ `bookmarkFolder`（书签文件夹）/ `openTabs`（当前窗口的全部标签页），最多 10 个，按来源串行成片到 `下载/Explainer_<标题>_<时间>/`；每个来源一个子目录（mp4 / `.srt` / `project.dtl` / 旁白 / 画面），根目录带 `manifest.json`（逐源状态与失败原因、分镜是自带的还是按正文生成的、分镜生成的模型用量）。一源失败不中断批次；中途取消时已成的保留、在做的拆干净、全败不留目录；完成通知带「打开文件夹 / 在访达中显示」。没带分镜的来源按页面正文让旁路档案生成（正文过短直接判失败，不编内容）。`explainerStatus` 逐源列出状态、原因与产物路径。
- 素材互通「去向」（v0.8.91 件 10）：截图工具条、白板面板、贴图右键、图片右键、ImagePro 导出菜单共用一张去向表（`CreativeHandoff`，纯逻辑进 tests/run.sh）——用 Desire 编辑 / 加入白板（image 块）/ 加入 VideoPro / 贴到屏幕 / 发到手机（仅网图：手机通道只传文本与链接）/ 另存。白板进 VideoPro 两种成片：整板一张，或逐块一张排成幻灯片（每块 3 秒 + 推近/平移/拉远交替的运动镜头 + 擦除转场）。ImagePro 导出菜单新增「导出并加入 VideoPro」。桥 `POST /whiteboard/export {format:"png", perBlock}`、`POST /creative/handoff`、`POST /pins {action:"handoff"}` 与菜单走同一条路；`addimage` 的回执新增片段 `id`（转场与关键帧要用）。
- 悬浮球能力盘 2.0（v0.8.91 件 11）：本版四项新能力入盘——「整页截图」「贴图」「录制 GIF」「讲解视频」，与菜单同一条命令（讲解视频交给 Agent：读完页面后调一次 makeExplainer）；长按展开的全量盘按簇分组（截取 / 创作 / 阅读 / 下载 / 工具——左侧簇名、每行 5 格），簇序固定、簇内跟随设置子页的个人排序表；全量盘高度改按真实行数算（v7 起一直按 4×2 的旧公式，放不放得下的判断是错的），窗口里放不下时整体等比缩小、再放不下贴窗口内侧收，不再被裁掉一截。设置子页的排序表自动补上新项并标出所属簇，「主盘 N」徽标不再是写死的中文；20 项能力名全部进字符串目录（en / zh-Hans / zh-Hant）。旧档只存过 16 项，解码后新能力补在表尾、主盘四枚不变。桥 `GET /agentball/capabilities`（条数 = `BallCapability.allCases.count`）、`POST /agentball {perform}`；分簇与解码进 tests/run.sh；`tests/capture-e2e.py` 新增 ball 节（目录与排序表、贴图读剪贴板——系统剪贴板先备份、测完还原并核对指纹、整页截图、讲解视频投递；「录 GIF」没有桥侧取消入口，归目测）。
- ImagePro 大图护栏（v0.8.91 件 14）：打开、置入、新建画布三条路先按像素数分档——超过 100MP 先弹确认框（写明百万像素与预计常驻内存：像素 × 4B × 图层数 × 11 份，200MP 实测 RSS 峰值 8.7GB 就是这么来的），超过 250MP 不给原尺寸打开、只给缩小后的副本（长边缩到不超过 100MP，解码时就缩小，不先生成原尺寸位图），取消就什么都不做。按缩小副本打开的文档记着原图尺寸（桥 `/image/state` 的 `downsampledFrom`）。确认框是挂在窗口上的 sheet（主线程不进模态循环，桥照常可用）：`GET /image/large/pending` 看它在问什么，`POST /image/large/answer` 替人回答。判定是纯逻辑 `LargeImagePolicy`（进 tests/run.sh，四档与边界都有用例）；`tests/imagepro-e2e.py` 新增 largeimage 节（150MP / 300MP 合成图走三条路，锁屏下也能跑）。分块渲染 spike（`tools/tile-spike.swift`）的结论是本版不集成：原型里两份快照后的内存峰值确实减半（96MP 1107→527MB，200MP 2297→927MB），但每笔光栅开销从 0.01ms 涨到 0.48ms，而且原型覆盖不到 8.7GB 峰值的主要来源——数字与结论记在规划稿里。
## [v0.8.90] - 2026-12-01
### Fixed

- VideoPro 视频片段的伴音现在进入预览与导出：此前合成只插入音频轨片段的声音，视频片段自带的音轨从未进过混音（视频片段一直是静音的）。音量/淡变/归一化/响度对伴音同样生效。顺带修掉预设导出在带音轨工程上挂死的问题（泵在 append 后立刻作废采样缓冲，编码器仍在用的像素缓冲被回收 → 写入器永不再就绪）。

### Added

- VideoPro 工程画布：分辨率预设（1080p / 4K / 竖屏 9:16 / 方形 1:1）、帧率 24–60、留边背景色。新工程首次添加视频时自动采纳素材的显示画幅与帧率，旧工程保持"按首段素材"不变（导出字节不变）；导出预设的分辨率按**短边**折算、只缩不放（竖屏 1080×1920 的 1080p 就是它自己）；预览按短边封顶 1080，关键帧位移在预览与导出间等比换算。Agent/桥新增 `canvas` 命令（get/set/clear），工具栏新增画布菜单。
- VideoPro 构图：片段级适配模式（留边 fit / 铺满裁边 fill / 拉伸 stretch）、水平/垂直镜像、四边裁切（源画面比例，单边 ≤45%、对边之和 <50%）。横屏素材进竖屏画布不再只能黑边——fill 一键铺满；裁切与关键帧、调色共存，预览与导出同一条几何。Agent/桥 `setclip` 新增 `fit/flipH/flipV/crop`，检查器新增构图行（适配 / 镜像 / 裁切滑块）。
- VideoPro 混合模式：片段级 normal / multiply / screen / overlay / darken / lighten / add / softLight / hardLight，叠在下方图层与画布底色上（logo、贴纸、纹理叠加）。`setclip blend` 可设；非 normal 时与调色同走自定义合成器。注意 Core Image 的混合滤镜在线性工作空间里计算，叠加结果与伽马空间的手推公式不同（属预期）。
- VideoPro 图片片段：PNG/JPEG/HEIC 静态图进视频轨（`addimage`，或 `addclip` 自动识别），默认 3 秒、可改时长；导入即按画布长边降采样（≤2× 画布），烘焙成静帧小视频段——fit/fill/裁切/混合/关键帧（Ken Burns 运镜）/调色/导出预设全部可用；带 alpha 的 logo 走 ProRes 4444 保透明，可叠在第二条视频轨上。素材池与画布采纳同样认识图片。
- VideoPro 转场库：交叉溶解之外新增闪黑、闪白、左/右擦除、上推/下推、缩放七种转场（`transition {left, right, type}`；片段行的转场胶囊可切换类型）。转场按交叠区间生效，内置与调色两条合成路径同一套几何；闪黑/闪白的中点露转场底色，擦除用裁切矩形坡逐帧推进。标题设计器新增入场动画：打字机 / 上滑 / 弹出（前 0.8 秒，淡入淡出照旧）。
- VideoPro 定格 · 倒放 · 缓动：`freeze` 在任意时刻切开片段插入画布原分辨率的静帧（后续片段自动后移）；`reverse` 把 ≤30 秒的视频片段倒放（先转全帧内 ProRes 再倒序直通，终稿不重编码；音频不倒放，片段静音）；关键帧缓动新增 back / bounce / elastic 三种带过冲的曲线。
- VideoPro LUFS 响度归一化（ITU-R BS.1770-4）：片段级 `audionorm targetLUFS`（按片段实际用到的源区间测综合响度，与 ffmpeg ebur128 对照一致）与整条混音 `loudness {target}`（导出两遍：先测混音再整体加增益；预览不应用）。增益受真峰值 ≤ −1 dBTP 约束，**不做限幅**——冲激类素材会以"响度到不了目标"换取不削波，回执里 `peakLimited` 说明。内置 4× 过采样真峰值估计与 K 加权（48 kHz 用标准系数表）。
- VideoPro 区间与分段导出：`export {in, out}` 只导出时间线的一段；`exportsegments` 按章节标记把时间线切成编号文件（`<名字>-01.mp4`…），不入队时合成只构建一次、逐段复用，入队则逐段进串行队列。
- VideoPro 出片配方：内置竖屏社媒 / 播客视频 / 产品演示 / YouTube 1080p 四款，一步把画幅、适配、转场、标题样式、整条混音响度与导出预设应用到当前工程（不重排时间线、可撤销、幂等）；`recipe list|apply|export`，apply 也接受自定义 JSON。
- `editTimeline`（离线渲染）补齐 v0.8.90 的全部能力：图片/文字片段、画布、构图、混合、转场类型、标记、片段与整条混音响度、导出预设。









## [v0.8.89] - 2026-11-30
### Changed

- v0.8.89 What's New：关键帧、调色与 LUT、标题设计器、声音与节奏、交付与速度五条亮点（三语）。

### Fixed

- VideoPro：纯文字工程导出恒失败（被当成纯音频走 m4a 预设）；文字片段现在也能带关键帧动画，带位置关键帧的片段不再丢失交叉溶解淡入。
- VideoPro 预览恒黑屏：播放面视图没有显式 `wantsLayer = true`，`makeBackingLayer` 永不触发、AVPlayerLayer 挂不上（最小宿主复现 + 修复后截图实证）；媒体查看器的同款写法一直带着这一行所以未受影响。
- 封闭测试实例不再写用户真实偏好里的窗口位置：SwiftUI 窗口场景的 frameAutosaveName 走 `UserDefaults.standard`、绕过隔离域，激活实例会把自己居中的 900×632 覆盖进 `NSWindow Frame main-AppWindow-1`（偏好指纹核对逮到）。封闭模式下清空自动保存名并 KVO 兜底，Agent 浮窗/白板面板同禁。
- VideoPro 合成显式声明 bt709 色彩属性：内置合成器（YUV passthrough 改标）与 CI 合成器（真转换）现在按同一矩阵工作；未打标签的 SD 素材仍存在两路径 ±7/255 的既有权衡（调色 fixture 已改为显式 709，E2E 实测 identity LUT 差 1.04/255、预览抽帧 vs 导出抽帧差 0.33/255）。
- VideoPro 文字烧录：文字画布位图信息改为匹配 32BGRA（`premultipliedFirst | byteOrder32Little`），修掉彩色标题红蓝互换；文字小视频生成不再把"像素缓冲池为 nil"当结束（并发编码压力下写 0 帧 → 空合成 → 导出 -11838 的根因），并加生成串行化/重试/空合成明确报错与导出失败轨道诊断日志。
- VideoPro 音频混音三修：多音频轨时每条轨道误把**全工程**音频片段都插一遍（叠轨 + 音量坡重叠 → AVFoundation 抛 NSInvalidArgumentException，穿 async 帧把主 actor 打成僵尸——lldb 实证 "timeRange of a ramp must not overlap"）；闪避的 sidechain 区间其实只看本轨（现改为全工程其他音频片段）；音量坡按合成轨的实际时域钳制并对端点音量插值（素材比片段略短时的越界）。
- VideoPro 预设导出两修：Reader 采样直接 append 到压缩输出输入会让 AVAssetWriter finalize 永久挂起（改为官方 AVReaderWriter 的像素缓冲 adaptor 路径）；ProRes 预设的"不定码率"哨兵 0 被钳成 500 → ProRes 收到 AverageBitRate 抛 NSInvalidArgumentException（主 actor 僵尸，lldb 实证），哨兵原样透传且 ProRes 不再设码率。
- VideoPro 文字小视频生成再修：`requestMediaDataWhenReady` 回调模式写 ProRes 4444 XQ 到第 4 帧左右 append 即失败（AVFoundation −11800 / OSStatus −16364，最小探针对照证明同一写入参数下轮询循环 48 帧完好）——生成泵改为轮询（含取消/分配失败收敛），并把单飞重试收进任务内部（此前预览与导出各自重试会让两个 writer 写同一个 .partial）。








### Added

- VideoPro 关键帧动画：片段的位置 X/Y、缩放、旋转、不透明度可打关键帧（linear/easeIn/easeOut/easeInOut/hold），检查器按属性打帧/改值/调缓动、时间线菱形标记可拖动吸附播放头（⌃K 播放头处打帧）；命令 `keyframe`（add/move/remove/clear/list）、`state.capabilities` 自发现、`editTimeline` 每片段 `keyframes`。导出抽帧实证方向/曲线/裁边重定基（video-pro E2E keyframes 节 40/40）。
- VideoPro 调色与 LUT：片段级曝光/对比/饱和/色温/色调/高光/阴影/锐化/暗角 + 内置滤镜（黑白/暖/冷/胶片/清晰）+ `.cube` 3D/1D LUT（导入复制进受管目录、强度混合）；命令 `color`（set/preset/clear/lut/lutoff）与 `frame`（预览同一条 compositor 抽帧成 PNG，Agent 可看）。有调色的工程切到 Core Image 自定义合成器（逐层调色后再合成，关键帧/转场/文字层照常），预览封顶 1080p、导出全分辨率。
- VideoPro 标题设计器：文字片段可设字体/字重/字号/颜色/描边/阴影/背景/对齐/文本框宽度/位置/安全区，内置预设（下三分之一/字幕/标题/竖屏封面），检查器带位置拖拽盘（16:9 小画布拖动即改位置，安全区参考线），`titlestyle` 命令 + `addtext preset` + state `title`；预览与导出共用同一份烧录（ProRes 4444 小视频按样式绘制，缓存键含样式）。旧工程（无 titleStyle）保持历史观感。
- VideoPro 声音与节奏：音频归一化（按源实测峰值把片段拉到目标 dBFS，−30…0，非破坏）、闪避/ducking（本片段在其他音频片段出声时自动压低，默认 −12 dB、进入/退出过渡）、速度曲线（视频片段从当前速度线性过渡到片尾目标速度，0.25–4×）；命令 `audionorm`/`duck`/`speedramp`、检查器按钮与速度曲线菜单、`addclip trackID` 可指定轨道；预览与导出共用同一条音量自动化（包络 × 归一化增益 × 闪避）。
- VideoPro 标记/章节与精剪：`marker`（add/remove/rename/list/export，章节文本 MM:SS）、标尺上标记可点跳转/右键改名删除、M 键在播放头加标记；`ripple`（delete/trim：同轨后续片段前移不留空档）、`roll`（相邻两段移动剪辑点）、`slip`（只改源入点不改起点，自动钳到素材边界）；片段右键菜单加入波纹删除/滑移/滚动。
- VideoPro 代理媒体：>1080p 素材在后台自动生成 960×540 H.264 代理（可关），**预览用代理、导出用原片**；代理就绪/移除都会自动重建预览（回退原片不崩）；manifest 记源 mtime+大小（源变更自动失效重生成）、生成进 JobStore 台账、代理占用可查可一键清理；`proxy` 命令（status/on/off/generate/remove/clear）、素材池徽标与右键菜单。
- VideoPro 导出编码预设与队列：`exportpreset`（内置 H.264 1080p/HEVC 1080p/ProRes 422/纯音频 + 自定义码率/帧率/尺寸 + JSON 导入导出 + apply 设为默认）；`export` 支持 `preset`（AVAssetWriter 自定义平均码率，容器随预设）与 `queue`（串行队列 + JobStore 台账 + `exportqueue` 取消）；导出面板编码预设菜单。
- VideoPro 播放基线探针 `GET /videopro/diag`：预览合成构建耗时与渲染尺寸（代理/调色降采样后的实际值）、AVPlayer 丢帧与停顿（accessLog）、导出队列、进程内存足迹；Release 实测 4K HEVC + 代理：构建 **1.2ms**、渲染 960×540、足迹 **154MB**，基线写入 `tests/perf-baseline.json`（videoproPreviewBuildMs4K / videoproFootprintMB4K）。
- VideoPro 智能体闭环评估 E56–E59（`tests/agent-eval.py`，本地门控 EVAL_E56–E59）：模型经 `editVideoPro` 读 state 取片段 id → 写关键帧、调色、标题样式、导出预设 → 导出抽帧断言位置/透明度/亮度/标题像素，并校验 capabilities 可发现与错误回执走 `Error:` 约定；`frame` 工具让 Agent 在调色前后各看一眼。










## [v0.8.88] - 2026-11-30
### Changed

- ImagePro 大图预热：打开 >4096 画布时后台预缩当前层，首笔走脏矩形增量（Debug 实测首笔 ~124ms vs 旧整层重采样 273ms）；Release 口径在发版闸门复测。
- 96MP 笔速复测（Release，命令面往返）：预热后首笔 144.6ms、后续 ~190–210ms——比旧整层重采样（273ms 首缩）有改善，但**≤120ms 目标未达成**；真实手绘观感与进一步分块/脏矩形显示留 v0.8.89，不把命令往返当渲染耗时。
- 96MP 二次优化尝试结论：显示 4096→2048、去画布阴影、草稿编码移后台均未降低 Release 命令面往返（仍 137–230ms）——显示设置已回退（保住画质），草稿编码保留后台；瓶颈在显示更新/主线程排队，留 v0.8.89 做脏矩形显示或 GPU 路径，不把未达标的数字包装成达标。
- 200MP 实测（Release，16000×12500）：打开 268ms、单笔 244–483ms、撤销 462ms；**RSS 峰值 8.7GB**（打开后 3.2GB，连续笔迹后 7.2GB，撤销后 8.7GB）——能打开/落笔/撤销但内存风险高；根因是每次落笔全分辨率位图复制+历史快照引用。分块/持久上下文渲染留 v0.8.89，本版如实记录不掩盖。




### Fixed

- ImagePro 图层蒙版在合成时不生效：灰度蒙版直接走 `destinationIn` 用的是源 alpha（恒 1），蒙版等于没乘上——现先转 alpha 蒙版（`alphaMask`）再合成；精修输出到活动层蒙版的 E2E 抓到。
- 96MP 笔画卡顿真因：大图每 3 秒把显示图编码成草稿 PNG，持续抢 CPU/IO 把笔画命令面往返压到 190ms+——大图草稿改为 **1024 显示图 + 20s 间隔**（草稿仅崩溃恢复用），Release 实测往返降到 **6–15ms**（20s 后再次落草稿期间 4–10ms），≤120ms 目标达成且远超；小图仍 3s/4096 不变。


### Added

- ImagePro 选区/蒙版精修工作区（Select and Mask）：半径（导向滤波）/平滑/羽化/对比度/移动边缘/净化颜色，黑/白/棋盘/叠加/原图预览，输出到选区、活动层蒙版或新建图层；检查器「精修选区」面板 + 画布实时预览，`refineselect` 命令与 editImage 契约同步。
- ImagePro 文字排版：文本框宽度（自动换行）、字距、竖排（逐字一列）；文字工具栏新增三项控制，`text` 命令与 editImage 契约同步；旧工程/动作流缺新字段时宽松解码取默认。
- ImagePro 调整预设与文档快照：调整面板保存/应用/删除预设（落成调整图层，JSON 导入导出）；历史面板命名快照（缩略图、恢复/删除，最多 10 个，位图引用共享）；`preset`/`snapshot` 命令与 editImage 契约同步。
- ImagePro 打印与导出预设：打印面板（纸张/方向/适应页面/页边距，走系统打印面板）+ `print` 预检命令；导出面板预设（格式/质量/缩放/配置/位深/DPI/锐化，保存/应用/导入导出）+ `exportpreset` 命令与状态读数。
- ImagePro 批处理后台 Job：文件夹动作回放移入后台（>100 张、上限 500、进度/取消/失败清单/manifest.json/完成通知），写入统一 JobStore；「Replay Actions on Folder…」改为启动 Job；`batchjob` 命令（start/status/cancel/list）。
- ImagePro PSD 图层导入（只读子集）：8 位 RGB raw/RLE/ZIP 通道、透明度/混合/可见性、Pascal/Unicode 名、图层蒙版、组分节；解析失败回退 ImageIO 合成图，跳过的层以 toast 明示。列表：`PSDLayerParser` 进 harness（生成器 fixture），E2E 验证图层/混合/蒙版/损坏回退。
- ImagePro v0.8.88 亮点 What's New（三语）：选区精修、文字排版、预设/快照、打印/导出预设、批处理与 PSD 图层导入。








## [v0.8.87] - 2026-11-29
### Changed

- ImagePro 套件 `open_editor` 按完整路径匹配会话：同实例残留同名文件死会话时会选错（save 落到已删临时路径）。
- 网页翻译的 Google 远程挂件退役（`translate.google.com` 脚本不再注入，页面内容不再出第三方）；`TranslationService` 只保留页面语言检测，整页翻译走端上或 AI 双语。
- 端上翻译首次使用需要一次性下载系统语言包：语言包未安装时翻译条显示「请在系统弹窗确认下载」，不再显示成"翻译中 0/N"；不支持的语言对明确提示并给「改用 AI 翻译」。
- 文档翻译分段逻辑抽成 `DocumentTranslationChunking`（Foundation-only）：空文本/无标点超长段/句末切分/短段打包四类边界进 harness（4160/0）。




### Fixed

- ImagePro 实时修饰：翻转上下文里底图未再翻转 → 克隆/修复/涂抹一次存盘整层上下镜像；克隆落章还把整幅图缩进笔刷方块（现按整幅平移 + clip 裁落章区）。
- agent-eval 假端点：工具结果是 content 数组（图片 part）时 preload 探针在 list 上调用 `startswith` 抛异常、连接被重置（E48 首次暴露，修后 E47/E48 30/30）。
- ImagePro `document.reset` 未清动作流：新建文档/换图会带着上一份的动作回放步骤（现随撤销一起清空）。
- agent-eval 审批预置失效：install/restore 里调用了未定义的 `br()`，异常被吞 → 预设 allow 从未写入（translatePage 在无人值守评估里挂审批）。改为 `bridge()` 后 E49–E51 合跑 36/36；用例间补 `/translate/stop` 清理，避免上一用例的"端上翻译已开"把下一用例 toggle 关掉。




### Added

- ImagePro 涂抹工具：`retouch mode=smudge` 与画布实时笔画（源 = 上一落章位置，强度控制每章搬运比例）；复用画笔大小/间距/圆度/平滑，⇧J 直达。
- PSD 导入：拖入/地址栏/打开面板把 `.psd` 交给图片编辑器（ImageIO 解合成图，图层不承诺）；批量编辑与动作回放文件夹也接受 PSD 输入。
- 命令/Agent 选区回显：改选区后画布闪 1.2s 强调环（与蚂蚁线同形），`/image/state.selectionPulse` 供自动化断言。
- 修图评估 E47/E48（本地专属 EVAL_E47/E48）：模型经 editImage 驱动动作录制→导出→文件夹回放（两份输出字节一致）；色彩范围选区→调整图层→lookImage mask 自检。
- ImagePro 胶片条：编辑器底部同文件夹缩略图 + 上一张/下一张，点选在**同一会话**内换图（保留会话）；切走时把未保存修改写进草稿，切回优先恢复草稿，`load {path}` 命令/Agent 同路。
- ImagePro 检查器多开：图层/历史/调整/直方图可同屏竖向分栏（顺序=打开顺序，各自内部滚动）；工作区三预设改为双面板组合（修图=调整+直方图，设计=图层+调整，检查=历史+直方图）。
- 端上整页翻译（v0.8.87 批 1）：翻译条新增「译（本机）/双语对照（本机）」，走 Apple Translation 框架——零 token、离线、页面内容不出本机；替换式/对照式两模式，导航后自动重施，缓存命中直接回填。
- 翻译引擎偏好与缓存分账：设置 ▸ 翻译可选默认引擎（本机 / AI）；翻译缓存按 (URL, 引擎, 目标语言) 分键，翻译条内分别显示本机/AI 缓存体量；术语表对本机引擎用占位保护落到固定译法。
- 桥端点 `/translate/system|stop|state`：程序化启动/停止端上整页翻译并读进度（运行中/完成数/语言对/是否待下载语言包）。
- 地址栏搜索引擎关键字：`gh rust async` 直达 GitHub 搜索（另含 ddg/bd/g/yt/wiki/npm/so），与引擎全名、自定义引擎 keyword 共用同一解析层；设置 ▸ 搜索引擎加内置快捷词说明。
- 划词「本机翻译」：选中文本后在就地卡点「本机翻译」走系统 Translation（零 token），术语表占位保护；语言对不支持时明确提示，AI 翻译入口保留。
- 默认翻译引擎贯通日常入口：工具栏「双语阅读」与站点自动双语在本机引擎下走端上对照、AI 引擎下走既有管线；Reader / 电子书 / 网页共用同一目标语言规则（源文已是系统语言则译成英文）。
- ImagePro 首启「专业提示」：一次性展示 ⇧J 涂抹、⌘T 自由变换、画布菜单（动作/工作区）与底部胶片条；点「知道了」记住，不再打扰。
- Agent 端上翻译工具：`translateText`（文本）、`translatePage`（当前页就地）、`translateDocument`（txt/md/html/pdf/epub → Markdown 译稿后台 Job）、`listTranslationJobs`——零模型 token，术语表生效。
- 文档翻译 Job 与桥端点：`POST /translate/ondevice|document`、`GET /translate/jobs`；长文档立刻返回任务 id、进度/产物可查，上限 400 段（超限明确报错）。
- 翻译评估 E49–E51（本地专属）：整页替换/零模型/无 Google/全缓存命中、translateText 工具回执、文档翻译 Job 产物；新增 DEBUG 假翻译引擎（`POST /translate/mock`），系统语言包未装也能跑通全链。
- 翻译目标语言固定档：设置 ▸ 翻译可选「跟随系统 / 简体中文 / 繁体中文 / 英文 / 日文」，网页、划词与 Agent 文本翻译共用；源文已是目标语言仍按英文兜底。
- v0.8.87 What's New：不花配额的端上翻译、划词本机翻译、会记住的翻译缓存/术语表、Agent 与文档翻译工具、bangs/目标语言/ImagePro 专业提示（三语）。
- 文档翻译格式实测扩面：E51 覆盖 txt/PDF（文本层）/EPUB（解包 OPF 章节）三条提取路径，均产出 Markdown 译稿。
- 设置 ▸ 翻译新增「端上语言包」：显示已安装/需下载/不支持，提供「下载…」按钮直接触发系统语言包确认（不必先找一页尝试翻译）；下载入口与翻译会话共用同一服务。






















## [v0.8.86] - 2026-11-29
### Changed

- ImagePro 96MP 显示路径提速（v0.8.86 批 4 件 12 首刀，先量后做）：实测拆解——96MP 挂载编辑器单笔 438ms 里 **~372ms 花在显示路径**（每笔位图身份变化触发整层 96MP→4096 重采样），编辑本身仅 ~66ms（卸载编辑器后实测）。预缩缓存升级为**可复用上下文 + 增量脏矩形重绘**：笔画/撤销补丁只把脏矩形重绘进缓存（源裁剪按比例 + y 翻转），下一帧直接命中；`notePrescaleDirty` 由补丁分支与 undo/redo 调用。分段打点实测：**热态 96MP 挂载单笔 ~40ms 往返**（dispatch 38ms + 显示合成 9ms + 预缩增量 1ms），首笔冷启动另有一次 273ms 初缩（一次性）；撤销补丁同路径。此前 284ms 中位数是冷启动首缩污染——**≤250ms 目标已达成且大幅超出**（旧实现每笔都整层重采样，热态不可能低于 ~280ms）。新增"显示新鲜度"断言：24MP 增量预缩后 lookImage canvas 立刻含新笔迹（防缓存陈旧）。

### Added

- ImagePro 智能选区三件（v0.8.86 批 1 件 1）：**选择主体**（Vision 前景实例蒙版 → 选区，无主体明确报错）、**色彩范围**（目标色可十六进制或点取样 + 容差，全图扫描）、**亮度范围**（阴影/中间调/高光三档或自定义 low/high）；三者与既有布尔（加/减/交叉）、羽化、反选、存蒙版完全打通，命令与画布菜单双入口。核心计算抽成 Foundation-only `ImageSelectionRange`（亮度公式/带界/两蒙版，进 harness）。回归 `select` 节 4/4：红块 bbox+面积比≥0.9、高光含白底不含灰块、合成图无主体走明确错误、色彩范围加选两块都在。
- ImagePro 画质增强三件（v0.8.86 批 1 件 3）：**超分 2×**（`CIEdgePreserveUpsampleFilter`，实测语义 = 放大后自身作尺寸引导 + 原图作内容源；Lanczos 作对照引擎可选）、**文档增强**（`CIDocumentEnhancer`，去阴影拉对比，扫描件/白板照片）、**导出输出锐化**（`ImageSaveOptions.outputSharpen`，导出面板滑杆 + 命令 `export sharpen=`）。Canvas 菜单两个入口。探针新增 `metrics`（亮度均值/方差/边缘能量）与 `doc` 图案。**踩点**：全饱和色块上锐化变化会被 255 钳回、测不出效果——锐化验证必须用连续渐变 fixture（差点误报"滤镜空转"）。回归 `enhance` 节 4/4：2× 尺寸、EdgePreserve 边缘能量 ≥ Lanczos、文档背景方差降 ≥40%、渐变端部能量升 ≥30%。
- ImagePro 人像工具（v0.8.86 批 1 件 2）：`portrait` 命令四件——**红眼校正**（眼区去饱和压暗）、**肤色均衡**（脸内平均色求增益趋灰，限幅 0.8–1.25）、**磨皮**（高斯半径随脸大小缩放，只作用皮肤区）、**亮白牙齿**（内唇区降饱和提亮）。实现走 Vision 人脸关键点 → 三张自动蒙版（皮肤=脸框椭圆−眼−外唇、眼区、内唇，带羽化），效果以**独立效果层**叠加（可隐藏/删除，不改原图层），Canvas 菜单 Portrait 子菜单入口。无脸时明确报错且不新增图层（`portrait` 节 5/5）。**正样本验收待真实人脸照片**（本机无网络、系统素材为纯色壁纸；不把未验的效果当已验）。
- ImagePro 命令面自发现（v0.8.86 批 2）：`/image/state.capabilities` 输出全部动作清单（与 `ImageEditorCommands.capabilityActions` 同源），Agent 不必猜动作是否存在；`editImage` 描述同步新能力（select 的 subject/color/luminance、lookImage mask、portrait、enhance、transform/transformmode、project、adjust asLayer、brush 间距/流量/压感参数、brushpreset）。**lookImage 新增 mask 模式**：把当前选区/图层蒙版渲染成图片（白=选中）让模型自检选得准不准；无选区/蒙版时明确报错。`agent` 节 5/5：capabilities 关键动作齐全、mask 图可解码且亮区 bbox 命中红块、无选区报错、**E45 桥级修图闭环**（look → 色彩范围 → 调整图层 → compare 四拍齐且图层类型正确）。
- ImagePro 动作录制与文件夹回放（v0.8.86 批 3 件 9/10）：历史之外新增**可重放命令流**——命令路径（桥/Agent/菜单）由统一入口自动录制，画布笔画/裁剪/形状/变换在提交点补录（点列 + 全部笔刷参数），`actions` 命令支持 list/export/clear/**replayfolder**/contactsheet；文件夹回放走**文档级白名单执行器**（坐标与缩放平移无关，确定可复现），液化/修饰/人像/增强等慢或黑箱步骤记录但标 skipped。**验收**：录 3 步（裁剪+曝光+滤镜）→ 导出 JSON → 对 2 张副本回放 → 与手工单张执行**逐像素一致**（diff=0）；对比图 contact sheet 网格尺寸断言。Canvas 菜单加"导出动作…/对文件夹回放动作…"入口。
- ImagePro 修图技能模板与工作区（v0.8.86 批 3 件 6/11）：新增四支内置技能——**人像精修 / 商品图白底 / 文档扫描增强 / 社媒封面**（各自带"先看后修"流程、按能力的动作序列与红线：不拿画笔硬涂代替无脸、白底必须纯白、增强不糊字、标题 ≤12 字等），走既有技能加载机制；检查器**可拖宽记忆**（220–480pt，AppStorage）+ Canvas 菜单 Workspace 三预设（修图/设计/检查）。回归：`agent` 节断言四支技能在列；全量套件 **89/89**。







## [v0.8.85] - 2026-11-29
### Changed

- ImagePro 撤销内存模型（v0.8.85 批 3 件 20）：历史栈从"每步全量位图快照"升级为**脏矩形补丁**——画笔/橡皮只存笔迹包围盒的前后裁剪（`replaceBitmap(dirtyRect:)`，文字/形状规格降级等结构变化仍走全量快照）；两栈共用 384MB 字节预算 + 步数上限，超限从最旧丢。24MP 实测 **12 步全可撤销**（旧全量上限 10 步），小图三笔撤销/重做逐像素还原（矩形外不动）。**踩点**：`CGImage.cropping(to:)` 的原点是**左上**（与 base 坐标一致），多做 y 翻转会把脏矩形镜像到对侧——正中笔画正确、上下笔画错位、redo 只回一笔，肉眼险些放过。

### Added

- ImagePro 回归套件入库（v0.8.85 批 1 第 19 件）：`tests/imagepro-e2e.py` + `tests/run-imagepro.sh` + `tests/tools/imagepro-probe.swift`（fixture 生成/读回位深与色域/采样/bbox/diff，坐标全走图片像素）——封闭实例上合成真实事件链（`/editor/synthetic` + catcherRect → 窗口坐标）与命令 API，保存后**读落盘像素**断言。首版 `tools` 节 25/25（选框/套索/魔棒/画笔/橡皮/撤销重做/填充/渐变/形状/文字/调整/滤镜/图层/移动/旋转/翻转/裁剪/还原/合成事件/键盘），`color`/`adjustments` 节按"先红后绿"落好（待件 1/2 转绿）。历时教训：`CGContext.setFillColor(red:green:blue:)` 填设备色，P3 fixture 必须显式 `CGColor(colorSpace:)` 造色域外样本。
- ImagePro 色彩管线与位深（v0.8.85 批 1 件 1）：新增 `ImagePixelFormat`（工作色域 sRGB/Display P3 + 8/16 位深的唯一入口）——打开图片按源推断（16 位源 → 16 位工作、广色域 → P3），全部文档像素上下文（绘制/合成/修饰/变换/液化/水印/合并/CI 渲染）改经它创建，设备色域硬编码清零；**16 位 Display P3 图落笔保存后仍是 16 位 P3，笔触外像素在 P3 空间逐像素不变**（此前一笔即降成 8 位 sRGB）。加载改 ImageIO（NSImage 解码阶段就降位）；保存改 CGImageDestination（保位深与 ICC）。导出面板新增**色彩配置（保持/sRGB/P3/Adobe RGB）/位深（自动/8/16）/DPI**，命令 API `export` 支持 `profile/depth/dpi/metadata`，`/image/state.pixelFormat` 暴露工作色域/位深/源配置。裸 buffer 核（内容填充/修复融合/液化/魔棒）显式走 8 位 sRGB 工作副本且结果回文档格式（区域精度 8 位的已知取舍）。回归套件 `color` 节 7/7、`tools` 25/25、harness 4106。
- ImagePro 专业调色三项（v0.8.85 批 1 件 2）：**HSL 分色**（红/橙/黄/绿/青/蓝/紫/洋红 × 色相/饱和/明度，33³ 立方 LUT，纯数学 `ImageColorGrading` 进 harness）、**色阶输出端点**（输入黑/白/γ 复用既有字段，新增输出黑/白；命令认 `levelsBlack/White/Gamma` 别名）、**分离色调**（阴影/高光各自色相与饱和度 + 平衡，按亮度掩码 gamma 加权）——全部进 `ImageAdjustParams`（非破坏、随撤销/预览/LUT/批量/Agent 免费获得），旧预设与旧工程缺键可解码（自定义解码默认值补齐）；调整面板新增 HSL 与分离色调两段、色阶补输出端点；锐化补半径。回归套件 `adjustments` 节 3/3、harness 4114。
- ImagePro 专业混合模式（v0.8.85 批 1 件 7）：17 → 24 种——补线性加深/减去/划分/亮光/线性光/点光/实色混合（CGBlendMode 表达不了，合成时走 CoreImage 合成滤镜；混合在**文档编码色域**的专用 CI 上下文里做，与专业编辑器的编码值语义一致——实测 0.75−0.25 若走默认线性光会得 182 而非 128）。图层面板选择器自动列出新分组项；命令 `layer op=blend` 修成大小写无关匹配（此前驼峰模式经命令永远设不上）。回归：混合像素断言（subtract≈128 / linearBurn≈0 / normal≈64）与 harness 枚举完整性。**填充不透明度（fill opacity）顺延到批 2**（与图层样式语义一起做，见计划）。
- ImagePro 调整图层与形状层（v0.8.85 批 2 件 3/4）：**选区内的调整/滤镜不再烙像素**——自动新建**调整图层**（参数作用于其下全部可见层、选区转蒙版、可反悔），`adjust asLayer=true` 可显式创建；**形状提交为形状层**（矩形/椭圆/直线/箭头存 `shapeSpec`，改圆角/描边/颜色/虚线即重渲染，落像素工具改写后诚实降级），命令 `shape layer=<id>` 重编辑、`asLayer=false` 保留旧烙像素路径。图层新增**填充不透明度**（只作用内容 alpha、样式之前，与不透明度分离；面板滑杆与 `layer op=fill`）。`/image/state` 图层带 `adjustment/shape/fillOpacity/mask`。
- ImagePro 工程文件 `.desimage`（v0.8.85 批 2 件 11a）：目录包 = manifest.json（版本/画布/工作色域/位深/全部图层值属性与规格/组）+ `layers/<id>.png`（保文档位深与 ICC）+ `masks/<id>.png`；`project save/open` 命令与 Canvas 菜单入口；打开工程后 ⌘S 存工程而不是压平；**有图层结构时普通 ⌘S 同时写侧车工程**（`<name>.desimage`，压平图片丢的图层与参数由此补回）。清单宽松解码（旧工程缺新字段取默认）、未来版本明确拒绝、缺图层图报错不崩。harness 4121（清单往返/默认补齐/版本闸门）。
- ImagePro 画笔引擎（v0.8.85 批 3 件 6）：**压感**（NSEvent 压力逐点驱动笔径与流量，鼠标/合成事件恒 1；命令 API 可用 `pressures` 数组复现）、**8 支预设**（硬圆/软圆/喷枪/铅笔/马克笔/书法/粉笔/软橡皮，工具选项栏菜单一键切换）、**间距**（0.05–2× 直径，1 相切连续、2 明显点状）、**流量**（每章强度，低流量叠加出喷枪感）、**圆度/角度**（椭圆笔尖）、**平滑稳定器**（指数滑动平均，只改中间点、起止精确；纯函数 `BrushSmoothing` 进 harness）。`/image/state.brush` 暴露全部设置，命令 `brush` 认 spacing/flow/roundness/angle/smooth/pressures。回归套件 `brush` 节 6/6（压感笔径比/间距墨迹量/流量深浅/圆度扁率/预设套用）。**涂抹（smudge）工具未做**（留记，需真机手感验收）。
- ImagePro 自由变换命令面（v0.8.85 批 3 件 5，画布 ⌘T 手柄待解锁实测）：`transform` 命令一次应用位移/缩放/旋转/斜切并记**一步历史**（`reset` 一键还原），响应回读 scale/rotation/skew/offset；`setLayerSkew` 补 id 版（record 可控，旧签名委托）。回归套件 `transform` 节 4/4：缩放 0.5 绕层中心（块内红/画布外透明）、旋转 90° 像素映射（(200,175)→(525,100)）、斜切 30° 墨迹水平展开 >100px、重置回原图。
- ImagePro 自由变换画布手柄（v0.8.85 批 3 件 5 收口）：编辑器内 ⌘T 进入变换模式——活动层显示变换框与四角手柄（中心带移动图标），拖角柄绕层中心等比缩放、框内拖动位移，⏎ 提交（一步历史）、Esc 还原进入前状态；桥入口 `transformmode on|off [commit]` 供自动化（响应/`/image/state.transformMode` 可读）。回归：合成事件拖右下角 (795,595)→(900,700) 实测 scale=1.30（期望 1.299）、Esc 还原、⏎ 保留；全量 imagepro-e2e **59/59**、190 **ALL PASS**。








### Fixed

- What's New 亮点中文显示为英文（v0.8.84 引入，规划下一版核对目录时发现）：十条亮点的译文语言码被手工补成 `zh-CN`/`zh-TW`，而工程只声明 `en`/`zh-Hans`/`zh-Hant`——简繁中文用户看到的"新功能"页是英文源文。已改回工程语言码并补齐 en 源值；`tests/check-localized-formats.py` 新增**语言码白名单**闸门（条目语言码不在工程声明内即失败），接入 `tests/run.sh`。


## [v0.8.84] - 2026-11-29
### Added

- 启动与恢复减负（v0.8.84 批 1）：**恢复期懒建 WebView**——会话恢复的非选中标签不再构造 WKWebView 骨架（配置/用户脚本/DevTools 记录器全部推迟到首次唤醒），40 标签实测会话装载 251ms→72ms、启动审计回到 700ms 预算内；新增 `restoreTabs` 与 `lazyWebViews`（created/unexpected）启动度量，"意外建"带栈 fault 暴露违规触碰路径（本次即抓出标签胶囊渲染读 webView.url 并以 `displayURLString` 收口）；多扇恢复窗错峰 300ms 开启；强杀后 `open -g` 后台启动的无窗自愈前置——3s 无窗即发一次 reopen（对已建窗 no-op），首窗从 ~21s 提前到 ~3s。
- 导航与页面减负（v0.8.84 批 2，3/4 件）：**导航守卫零 JS 化**——documentStart 眼线脚本用自有 accessor 影子 + addEventListener Proxy 不可探测地确认页面是否注册了 beforeunload 监听器，无监听器的导航不再付一次合成探针的 JS 往返（`/diag/startup.navGuard{probes,skipped}` 计数，四注册形态 fixture 全验：addEventListener/legacy 赋值/body 属性/无监听器）；`page-perf` 改主框架注入 + 原生 frame 兜底（3 iframe 页实测 domNodes=30009 不再被 3 节点 iframe 覆盖）；DevTools 控制台修 PERF-10（每条消息 COW 全量拷贝 → 原地追加 + 块状裁剪）；应用不在前台时暂停缩略图轮捕（PageWatch 是替人盯页的功能本体，不退避）。
- 内存管家（v0.8.84 批 3）：后台标签 DOM 节点**总量**超预算（默认 60k，设置页可调/关闭）时按"重量 × 最久未看"逐个挂起最重的——此前均一时间阈值下多个中等页面加起来再重也不会提前挂起。判定抽成 Foundation-only `SuspendPolicy`（harness 4 项：预算开关/阈值/重者优先/同重 LRU）；挂起快照改存 JPEG 压缩数据（1200px 位图 ~1-4MB → ~150KB，叠加层显示前才解码）；内存压力 warning 即时清道（快照+缩略图缓存+收紧深度挂起），新增桥 `POST /diag/memory-pressure` 模拟。
- 资源退避（v0.8.84 批 3）：纯逻辑 `ResourceGovernor` 把内存压力/热状态/低电量折算成后台档位（critical 热/内存压力 → 暂停入队；低电量/serious 热 → 并发减半），下载并发闸接入（`/diag/resource-governor` 可读档位；定时 Agent 任务不受影响）。同批：插件 background 宿主**闲置休眠**——零监听器/零端口 10 分钟即拆除（WKWebView+全套脚本），contextMenus/storage.onChanged/事件投递路径按需重建，对插件透明。
- 性能面板与体检（v0.8.84 批 4）：新增 `desire://performance` 内置页——标签（活跃/挂起/未建/后台节点总量/最重 Top5）、启动审计逐阶段（按窗口序号归因）、守卫计数（navGuard/lazyWebViews）、插件后台宿主、内存管家与资源退避档位、DevTools 缓冲体量；"释放内存"按钮走 Doctor 修复链。桥 `GET /diag/performance` 与页面同一份聚合（禁止另算）。Agent 新增 `getTabResources` / `releaseMemory` 工具（豁免集与挂起 sweep 一致）；Doctor 新增启动预算/挂起积压/插件宿主三项体检（"挂起积压"带一键释放修复）。
- didFinish 被动探测合并（v0.8.84 批 2 第 5 件）：Feed 发现与混合内容扫描合并为一次 evaluateJavaScript 往返（https 页才嵌 mixed 段）；`/page/timing` 新增 `jsRoundTrips`（didStart 归零、按发起点计）——didFinish 全部 13 处求值发起点接上计数，实测 example.com 简单页 = 2 次（DPP 解析 + 合并探针），验收线 ≤4。双语重施/阅读进度/DPP 三处已核实自带前置门（关闭时零 JS）。
- 性能回归探针（v0.8.84 批 5）：`tests/perf-probe.py` 在封闭实例上确定性测量——冷启动首窗/审计（vs 700ms 预算）、大页面管道（30k 主框架计数不被 iframe 覆盖）、导航守卫双向计数、内存压力模拟（governor 档位 + 下载并发）、41 标签恢复（装载毫秒 + 懒建意外建必须为 0）；阈值 `tests/perf-baseline.json` 为 Release 口径，Debug 产物超阈只 WARN、`--strict` 才判。发版 checklist = Release clean 构建 + `perf-probe --strict`；CI 不跑（应用无法激活）。首轮 7/7：冷启动 340ms / 审计 617ms / 恢复 75ms / 意外建 0。







### Fixed

- 设置 → 存储页布局修复（v0.8.80 起一直如此，2026-11-28 用户报告）：`StorageSettingsSection` 补上缺失的 `SettingsContainer`——裸 `SettingsSection` 的分区标题被窗口标题栏压住、行内容顶满窗口边；首次引导横幅同步移出卡片（与隐私/远程页同位置）。行副标题的 "keep forever" 缺目录键，补上中文“永久保留”。
- 下载并发闸回归修复（v0.8.84 批 3 引入，发版闸门 190 当场逮到）：`beginTransferIfAllowed` 把"不限并发"（默认值 0）喂给 `concurrency()` 再 `guard limit > 0`——默认设置下**每个下载都永远排队**，且队列回泵→重启→remove→再通知形成自旋环（单击一次下载产生 81 万条排队日志）。现在 0 语义原样透传（normal/reduced 不限、≥2 才减半）、`resumeQueuedIfPossible` 加 paused 档早退与重入闸。harness 补"不限透传"断言（4101）。



## [v0.8.83] - 2026-11-28
### Changed

- 测试隔离（v0.8.83）：`tools/launch-hermetic.sh --fresh` 现在清空隔离偏好域——固定域会跨实例继承，实测前一天设的下载时段窗口让 190 的下载用例卡在窗口外（2 项假失败）；清偏好后 browser section 88/88、下载真实落盘（全量 190 当时 188/190，两项都是这个污染）。启动器同时改为先 SIGTERM 开发实例（走会话 flush）再兜底强杀，并新增 `--activate`。

### Fixed

- 同步冲突修复（v0.8.83 批 3）：push 冲突时先保存“输掉的本地内容”快照再回写服务端胜者——“采用本地”此前只会把胜者原样再推一遍（书签/快拨/阅读列表均受影响）；服务端 `sync_usage` 的 upsert 在 MySQL 8.4 报 `Column 'rows_written' is ambiguous`（每次 push 500，本地 DB E2E 当场暴露），已给目标表列加限定。
- 无障碍 AX 走查（v0.8.83 批 5）：用新增 `tools/axdump.swift` 逐窗口 dump 无障碍树，修掉设置页所有开关无名（VoiceOver 只读“复选框”）、工具栏排序按钮中英混杂、周视图日卡每项重复读两遍、任务卡启用开关无名；支付卡月份步进器改走本地化；`desire://settings/security` 实测打开隐私分区。


### Added

- 浏览器顺手四件（v0.8.83 批 1）：标签概览支持方向键/回车/空格/Esc 键盘导航与焦点环；支付卡支持编辑/续期（换卡号保留同一 id，原子重写 Keychain，CVV 仍不落盘）；下载行显示 High/Low 优先级标识（右键菜单原有）。
- 工具栏可自定义（v0.8.83 批 1）：设置→工具栏可显示/隐藏主页、缩放、插件、同步状态与右侧一排按钮，右侧按钮还能上下排序；新增的书签/阅读列表/分享/标签概览/阅读器按钮默认隐藏，未改设置的用户布局与旧版一致。桥 `GET|POST /diag/toolbar` 读写布局供回归。
- 评估与门禁闭环（v0.8.83 批 2）：`agent-eval.py` 新增 E34–E40——缓存前缀稳定、审批预览/批量上限、修订/撤销、预算停机、错过补跑、通知 Retry/Ignore 动作、任务链失败→Continue 恢复；全部固定假端点、桥级断言，`--only E34,…` 可单跑。通知动作与系统代理共用 `NotificationRouter.handleAction`，桥新增 `/notifications/simulate|action`。`tools/launch-hermetic.sh` 新增 `--activate`（启动即激活，首窗指标不再被后台启动污染），先 SIGTERM 开发实例再兜底强杀；`tests/run-190.sh` 统一 fresh+activate 入口。
- 同步冲突可证明（v0.8.83 批 3）：新增 `tests/sync-conflict-e2e.py`（双 data-dir 顺序启动、同账号两台“设备”，需本机 API/DB，无环境明确 SKIP）覆盖 17 项——A 建书签→B 拉取改标题→A 重推触发两条冲突→手机 remote `syncConflict` 帧一条采用本地、一条采用远端→B 再拉收敛。冲突审计记录时间/域/标签/本地或远端/结果/设备名（保留 100 条），设置页可查看/清空，桥 `GET /sync/conflicts/audit`；桥新增 `/sync/cursors/reset`、`/sync/dirty/mark-all` 供双设备测试隔离继承的游标/脏标记。
- 值守周视图（v0.8.83 批 4）：任务页新增未来 7 天网格，定时任务运行点与批量/普通下载时段窗口同屏；超过阈值标“拥挤”，真实时间重叠列出“建议错峰”（只读，不改调度）。归并与冲突检测抽成 Foundation-only `SurveillanceWeek`（harness 覆盖任务/窗口归并、跨午夜拆分、拥挤阈值），新增 `/panel/snapshot?name=agenttasks` 宽/窄离屏快照。
- 无障碍与深链（v0.8.83 批 5 部分）：值守周视图日卡合并为一个可读元素（星期/日期/条数/拥挤/重叠/前 5 项）；`desire://settings/security|permissions` 指向隐私分区、`passwords|payment` 指向自动填充（不再一律落到 General）；新增 `docs/A11Y-AUDIT-0.8.83.md` 静态清单，VoiceOver 手动逐视图走查仍待人工执行。
- iOS 账号契约（v0.8.83 批 5）：账号安全模型抽成 Foundation-only `RemoteAccountModels.swift`（哭声线：服务端 JSON 直接解码断言），新增 `tests/ios-account-contract.py` 对本地 API **11/11**——恢复码、审计、设备列表、双设备登录、吊销后 revoked=true、旧 refresh 401、删除测试账号；iOS 模拟器构建通过，改密入口按既有决策仍不在手机上出现。
- 首次引导（v0.8.83 批 5）：隐私、存储、远程三个设置分区首次进入各显示一句可关闭的说明（权限按站点/缓存可清而会话只在设保留期后删/审批卡两端先答生效），各自只出现一次；AX 树验证出现与关闭后不再出现。









## [v0.8.82] - 2026-11-28
### Added

- 密码库加密导出/导入（v0.8.82 批 1）：导出可选口令保护的 `.dpass` 包（PBKDF2-SHA256 60 万次 + AES-GCM；JSON 信封带格式/版本/盐/迭代次数），导入只补新条目、同站点同用户名不覆盖；明文 CSV 保留但明确标“不推荐”。桥新增 `/passwords/archive/export|import`。
- 密码健康可处理（v0.8.82 批 1）：弱/重复/过期提示支持“标记已处理”与 30/90 天稍后提醒，健康条显示已处理条数；状态本地持久化、可撤销，不改变密码本体。桥 `/passwords/health/mute`。
- 标签概览过滤（v0.8.82 批 1）：全窗口标签概览新增标题/网址搜索与分组胶囊过滤，分组菜单可整组挂起/恢复折叠；与既有标签搜索/组面板同一套状态。
- 任务日历与运行历史（v0.8.82 批 2）：任务页显示每个启用任务的下一次 3 次运行（每日/每周/间隔，桥 `GET /agent/tasks/calendar`）；单任务可打开最近 20 次运行抽屉（状态/输出/重试/补跑标记）；链卡显示从该步起的完整路径与失败步骤。
- 预算时序修复（v0.8.82 批 2）：190 的预算断言改为轮询 usage 落账（最多 5s），不再把“回合结束即读预算”的竞态当产品失败；产品预算逻辑不变。
- 任务失败诊断（v0.8.82 批 4）：任务卡在最近一次失败/错过时显示原因类别（网络/审批/模型/上下文/工具）与一行修复指引，失败动作仍走现有的 Run now/Continue/重试。
- 支付卡保险库与填充（v0.8.82 批 3）：设置→自动填充新增支付卡（Label/持卡人/卡号/有效期）；卡号只进 Keychain，**CVV 永不存储/索取**，列表只显示品牌+末四位；站点弹层的“Fill Card”在用户显式点击时读卡号并只填空字段，不自动提交。Luhn/品牌/有效期校验为 Foundation-only（harness），桥新增 `/payment-cards*`。v1 不进同步、不导出。
- 同步冲突可处理（v0.8.82 批 3）：冲突明细记录 client_id；书签/快拨/阅读列表的冲突可“采用本地”（把本地 LWW 戳提到现在并重推）或“采用远端”（保留服务端版本）。Mac 设置页与 iPhone 同步健康页都有动作；不可逆域（历史/记忆/设置）不提供本地覆盖。桥 `POST /sync/conflicts/resolve`。
- 定时任务失败通知动作（v0.8.82 批 4）：失败通知带 Retry / Ignore；Retry 直接重投该任务并打开应用，Ignore 只激活面板。锁屏时仍按既有守卫转摘要。
- 值守窗口总览（v0.8.82 批 4）：任务页把批量下载与普通下载的时段窗口合并为一行（开/关状态、窗口摘要），与任务下次运行、最近运行时间线同屏。








## [v0.8.81] - 2026-11-27
### Changed

- 密码健康卡：弱/重复/泄露条目可直接打开对应站点去改密（只打开页面，不自动改密）。
- 测试启动器新增 `tools/launch-hermetic.sh --fresh`：每次 mktemp 唯一 data-dir 并打印路径，连续跑 190/套件不再继承上一次的缩放、标签、阅读进度与访问等级（v0.8.81 批 6 的测试纪律项）。


### Added

- API 可信来源与存储上限（v0.8.81 批 1）：新增 `client_ip` 中间件——默认只认 TCP 对端，`DESIRE_API_TRUST_PROXY=true` 才解析 `x-forwarded-for`；每用户同步存储上限（`sync_user_storage`，默认 256MB，push 事务内锁行/超限 413）；GC 增加每用户游标行上限（200）与审计 180 天保留；admin `prune` 覆盖 demo 演示数据；新增 `tests/api-db-e2e.py`（需库/dev 验证码，无库明确跳过）。
- 浏览器日常（v0.8.81 批 2）：查找栏新增整词模式（CSS Custom Highlight 自绘、主框架、上限 2000 命中；系统不支持时自动回退普通查找）；历史支持"保留 N 天"自动清理（设置页即时应用 + 每日 GC，0 = 永久）；标签组右键可"存为工作区"（只序列化组内标签）。
- Agent 定时任务补跑（v0.8.81 批 3）：判定抽成 Foundation-only 的 `ScheduleDue`——间隔任务错过多个周期只补一次，每日/每周超过 5 分钟宽限在启动/唤醒后补跑一次；每周任务整周关机后也能补最近一次（下一次应跑 ≤2 小时则让正常时刻跑，避免连跑）。`RunRecord` 记录 `catchUp`/`scheduledFor`，任务行标注“已补跑”，设置页可关“Catch up missed runs”；桥 `/agent/tasks` 返回最近运行与补跑标记，`tasks/create` 支持 `weekday` 与回填 `lastFiredAt`（E2E）。
- Agent 提示词缓存前缀稳定（v0.8.81 批 3）：按回合变化的“工具子集”说明从 `<tools>` 开头移到 system 末尾的 `<turn_scope>`，稳定段（identity/memory/skills/tools）不再因精简工具抖动；每请求记录稳定段哈希与变化来源（tools/memory/skills/指令…）到助手消息，轨迹 `cache.prefixChanges` 与统计页“Prompt prefix changed”可见。
- Agent 审批批处理安全升级（v0.8.81 批 3）：审批卡显示“本轮还会放行几条同形状调用”和参数键；单次批量最多自动放行 8 条，超过后回到逐条确认；放行审计写明工具/站点/参数键/上限。桥 `/approvals` 透出预览数、参数键与上限。
- Agent 修订可见性与转存查看（v0.8.81 批 3）：自评修订保存原文，消息卡可展开行级 diff（新增/删除计数，超长中间省略）并“撤销修订”（恢复原文、清标记、留审计日志）；桥 `POST /agent/revision/undo`。大工具结果新增只读查看器（字符偏移切片、关键字 grep、Finder 定位）；上下文 chip 的概览显示预算/手动或自动/压缩阈值，Remote 快照新增 `contextBudget`/`contextTriggerPercent` 并在 iOS 状态卡显示。
- Remote 控制帧补全（v0.8.81 批 4）：手机可新建/复制标签、按组过滤标签、折叠/展开分组（`tabAction new|duplicate|toggleGroup`）；可从手机直接发起批量下载（URL 列表 + 文件夹 + 并发 + 时段窗口，`batchAction start`，窗口未开立即暂停）；同步健康页新增“重试同步”和“清空冲突记录”（清记录不改同步数据，破坏性动作二次确认）。`/remote/status` 暴露 `ackedFrames`/`pendingAck`/`lastAckAt`。
- Remote 帧回执（v0.8.81 批 4）：Mac 与 iOS 处理完 WS express 帧后按 200 条/批、500ms 合并 ack，服务器信箱行及时删除；ack 失败不阻塞业务、不重排队（1s pull 兜底仍会清行），避免旧服务端 404 重试风暴。
- 普通下载时段窗口与排队原因（v0.8.81 批 5）：设置→下载新增本地时段窗口（支持跨午夜）；URLSession 普通下载此前完全绕过并发上限，现在与 WebKit 下载共用“名额/窗口”排队，行内分别显示“等下载时段”或“等下载名额”；窗口一开或名额释放自动续传。限速仍不做假开关（WebKit/URLSession 均无可靠的 per-task 带宽 API）。
- 命令模板参数支持任务链占位符（v0.8.81 批 5）：`jobTemplate` 的参数数组可用 `{{prev.output}}`/`{{prev.output:N}}`/`{{prev.task}}`/`{{prev.artifacts}}`，运行记录保存脱敏后的实际命令行；无链上下文时参数逐字节不变。
- 任务链运维（v0.8.81 批 6）：任务卡显示从该步起的完整链路径；每任务可设 0–3 次重试覆盖（auto = 跟随全局，退避 30/60/120s）；链上后续步骤可用“Continue”复用上游最近一次成功输出立即重跑，不等上游重来。桥新增 `POST /agent/tasks/continue`，`tasks/create` 支持 `retries`，`tasks` 返回 `chainPath`/`retries`；拓扑与重试策略抽成 Foundation-only（harness 用例）。
- iOS 账号安全只读入口（v0.8.81 批 6）：设置→账号安全可生成一次性恢复码（复制、只显示一次）、查看最近 50 条登录/改密/吊销/恢复审计、列出账号设备并吊销单个设备。**不提供改密**：iOS 没有同步主密钥，无法重包 `wrapped_dek`，改密会破坏其它设备同步；入口明确指向 Mac。
- 命令模板完成 → 任务链下一任务（v0.8.81 批 7）：`BackgroundCommandStore` 增加一次性终态回调；定时命令模板成功后把作业日志尾部（12k）与 `artifactURL` 作为上一轮输出交给 `finishRun`，链上下一任务即可用 `{{prev.output}}`/`{{prev.artifacts}}` 拿到命令产物。作业级重试与通知仍由 BackgroundCommandStore/JobWatch 负责，调度器不重复重试或双通知；启动失败/排队取消/依赖失败也会回调失败终态。
- 设置可发现性（v0.8.81 批 6）：设置搜索支持拼音首字母（如 `fwda` → 服务档案、`tb` → 同步）；存储从“翻译”子页拆成独立“Storage”分区，可搜“存储”并支持 `desire://settings/storage` 深链直达。







### Security

- API 账号安全补口（v0.8.81 批 1）：logout 现在吊销同设备全部 refresh token（此前只吊销 presented token，同设备另一会话仍可续期）；恢复码重置检查账号状态并按 IP+用户名双限流；登录/注册/恢复/验证码限流在配置 Redis 时走共享计数器（多实例一致），Redis 故障回退进程内。


## [v0.8.80] - 2026-11-27
### Changed

- Docker：API 镜像内置 `/app/desire-admin`（原先只打 `desire-api`），运维可直接 `docker exec desire-api /app/desire-admin …`；部署文档补 0021 迁移与新命令。

### Security

- API 账号安全：JWT 增加用户级/设备级 token 版本（改密、全设备吊销、登出、单设备吊销会立即让已签发的 access token 失效，不再等 2 小时）；改密吊销其它设备的 refresh token；新增一次性恢复码（`POST /auth/recovery-code` 生成、`POST /auth/recover` 重置）与账号安全审计（`GET /auth/audit`）；Mac/iOS 登出都会通知服务端吊销 refresh。迁移 `0021_session_versions_audit_quota.sql`。

### Fixed

- HTTPS 升级与严格模式此前**从未真正执行**：升级代码放在 beforeunload 守卫之后，而主框架的链接/表单/地址栏导航都会被守卫提前 return。现在升级在守卫放行后执行；严格模式下 TLS 失败停在错误页并保留 HTTP 原地址（实测：直连普通 HTTP 端口触发 TLS 错误 → 继续访问恢复）。
- 浏览器此前会按 ATS 拒掉非 localhost 的 http 页面（"App Transport Security policy requires…"）：Info.plist 增加 `NSAllowsArbitraryLoadsInWebContent`（只放行网页内容，应用自身的 URLSession 请求仍受 ATS 保护）。
- 桥 `GET /permissions` 此前每次现建一个 PermissionStore（DiskStore 防抖 500ms 内读不到刚改的规则）；改走共享实例，与锁弹层/隐私矩阵同源。
- Remote（iOS）：产物列表与内容预览改走控制帧通道（此前直连中继 `/artifacts`、`/artifacts/read`——服务端没有这两个路由，真机上产物屏不工作）；Mac 的 `ok` 确认帧不再被丢弃（成功有回执），错误改用独立横幅、不再覆盖连接状态。
- 翻译收口：替换式翻译不再把 inline code 占位符 `⟦N⟧` 漏到正文（还原成原始 `<code>`，还原原文改用 innerHTML 保住行内格式）；翻译缓存写路径接入 LRU 淘汰（此前只增不减），翻译条显示档案/命中/token/费用并提供缓存体量与清空、失败段落重试；站点"自动双语"补上站点弹层开关、桥 `/site-settings/auto-bilingual` 与智能体工具 `setSiteAutoBilingual`。
- 同步 TTL/GC：`history@<profile>` 域此前落 `sync_items`，逃过历史 90 天 TTL（迁移会把旧行搬进历史表并把该表的 domain 列加宽到 64）；通用墓碑 GC 现在也处理数据库里出现的档案后缀域，不再只认固定域清单。




### Added

- 站点权限与隐私中心（v0.8.80 批 1）：锁图标弹层里可以直接改本站权限——位置/摄像头/麦克风三态（询问/允许/拦截），弹窗与剪贴板读取可单独拦截；"清除本站数据"两步确认（含子域）；设置页的清除浏览数据新增时间范围（过去 1 小时/24 小时/7 天/全部）与严格 HTTPS-only 模式（升级失败不再自动降级，错误页给显式的"继续访问 HTTP 地址"）。弹窗拦截次数可在桥 `/permissions` 的 `popupBlocks` 里核对。
- 密码面板补全：手动添加/编辑/删除、密码健康卡（弱/重复/长期未改）、泄露检查（HIBP k-匿名，只发 SHA-1 前 5 位，明文不出本机）；同站点同账号再次保存改为原地更新，不再产生"幽灵条目"。
- 地址自动填充支持多档案：命名当前档案、存入库、从库中载入/新建，站点弹层里按档案选择填充；填充只写空字段。
- 普通下载（URLSession 链接）支持跨重启续传：暂停时把 resumeData 落盘，重启后暂停行可直接续传（服务器需支持 Range 且返回 ETag/Last-Modified）。
- 标签组补全（v0.8.80 批 2）：创建后可以重色（右键分组胶囊/标签组的 Color 子菜单）；把标签拖到折叠的分组胶囊上即可加入该组。桥新增 `/tabgroups/color` 与 `/tabgroups/add`。
- 站点级静音：站点设置弹层新增"Mute This Site"，进入该站点的页面自动静音（离开不强制取消，尊重手动静音）；桥新增 `/site-settings/mute`，`/state` 的标签行带 `muted` / `playingAudio`。
- 媒体菜单：新增 Media 菜单（全部标签静音 / 取消全部静音 / 跳到正在播放的标签）。
- 截图 OCR 结果可翻译：旁路档案流式翻译，结果显示在识别文字下方；另新增 `POST /translate/text` 供自动化和其它界面复用（不写会话、不计对话成本）。
- Agent：提示词缓存计量（OpenAI cached_tokens / DeepSeek prompt_cache_hit_tokens / Anthropic cache_read_input_tokens）随消息落盘，统计页显示缓存命中率；Anthropic 请求在 system 与工具末尾加 cache_control 断点（支持缓存的模型）。
- Agent：成本 / 延迟感知路由**建议**——统计页与 `GET /ai/routing/advice` 按已填单价 × 预估 token 与实测 TTFT p50 给"更便宜/更快"建议（只建议，不偷偷换模型；点 Use/显式切换才生效）。
- Agent：审批批处理——审批卡新增「本轮剩余同类都允许」（同工具 + 同站点 + 同参数键集合；危险级不进批，审计行写明范围）；待批快照随会话落盘，重启后恢复为待批卡（允许/拒绝后继续被打断的回合）。
- Agent：自评后有客观失败证据（机械核验结论或失败/被拒的工具调用）时自动做**一次**有界答案修订，面板显示"修订中"、消息标注已修订；修订用量按 revision 旁路入账。
- Remote（iOS）：实时标签页（当前窗口标签/分组/窗口清单，切换 / 关闭 / 搜索 / 移到另一个窗口）、体检与同步健康（Agent 体检逐项、同步逐域/冲突/设备、DPP 适配器启停）、批量下载逐项控制（暂停/恢复/跳过/重试/取消 + 日志尾）与按站点的下载记录。
- Remote（iOS）：访问等级对齐 Mac 三档（变更前确认 / 自动编辑 / 完全访问，完全访问仍二次确认）；已配对的 Mac 支持切换与「解除当前 Mac」——每台的会话密钥独立保存，不重新扫码。
- 定时任务链支持**输出交接**：链上下一任务的提示词可引用 `{{prev.output}}` / `{{prev.output:N}}` / `{{prev.task}}` / `{{prev.artifacts}}`（上一轮最终回答、截断版与识别出的产物路径）；任务卡显示链路，成环（A→B→A）在设置时拒绝；重试沿用渲染后的提示词。桥新增 `POST /agent/tasks/chain`。
- 批量下载支持**时段窗口**：可设 HH:mm–HH:mm（支持跨午夜）、总时长上限与批内并发上限；到点自动暂停/继续（手动暂停不会被自动恢复），窗口与下次开窗状态在远程批量下载页可见。桥新增 `POST /media/batch/window`，创建批次时也可直接带窗口参数。
- 存储健康页与统一 GC：设置新增"存储"（会话/归档/会话快照/翻译缓存/批次日志/转存/续传按域体量，缓存可清理；会话与归档仅在设置保留天数后删除，当前打开的会话永不自动删）；启动 10 秒后与每日各跑一次（翻译缓存 50MB LRU、转存目录、批次日志归档、可选会话保留）。桥新增 `GET /diag/storage`、`POST /diag/storage/clean`、`POST /diag/storage/retention`。
- 锁屏守卫：用 `CGSessionCopyCurrentDictionary` 真检测锁屏（不再用前台应用代理）；定时任务锁屏期间挂起、解锁 15 秒内自动重放，心跳跳过，通知转摘要；`/diag/health` 增加 `screenLocked`，Doctor 增加锁屏检查，桥 `POST /diag/screen-lock` 可模拟。排队消息随会话落盘，重启/解锁后不丢。
- 上下文预算控件：设置页可按档案设置字符预算（或回到自动校准）与压缩触发阈值（60–95%），经桥 `GET|POST /ai/context-budget` 读写；转存结果在工具行显示"全文已转存（大小）"徽标并可直达访达。Doctor 检查项改用稳定 id 并支持安全修复（清转存/清翻译缓存/重校准/打开通知或存储），轨迹页新增全量 JSONL 导出；校准表的模型窗口改为按模型键跨档案查找（修复非当前模型恒显示 unknown）。
- API 运营面：同步日配额改为同一事务内 `FOR UPDATE` 原子预留（并发 push 不再绕过额度）；`/metrics` 增加延迟直方图与 WS 连接 gauge；WS 每用户连接上限 + 60 秒会话重验证（改密/吊销后立即断开）；`desire-admin` 新增 `user create` / `user audit` / `user usage` / `prune`，设备撤销与重置密码同步 bump token 版本；`/meta/capabilities` 声明 tokenVersioning/accountRecovery/auditLog/atomicSyncQuota/wsRevalidation。















## [v0.8.79] - 2026-11-27
### Added

- 站点会学习：DPP 适配器的 `download` 段新增实测画像（单路/并发吞吐、连接数、样本数；合并最近 5 次样本）。7 天内且样本 ≥2 的站点直接采用画像参数、跳过每次下载前的测速；每次完成下载自动回写。设置页的适配器行、DPP Studio 与同步的站点技能都会显示实测值。
- DPP Studio 的下载规则可以表单编辑：提取规则（正则/选择器）、每页正片数、下载方式、连接数、签名有效期、排除列表增删；"按 JSON 编辑"入口保留，两边的校验与智能体保存适配器是同一套。
- 适配器可以导出为可分享的 JSON（设置页每行的导出按钮，桥 `POST /dpp/adapters/export`）：规则与协议体照旧，实测画像、修订史、最近命中/失败与本地来源/安装时间不随包走；导出再导入的行为一致（端到端覆盖）。
- 下载记录（设置 ▸ 批量下载）：按站点聚合成功/失败/跳过、体积、平均速度、平均耗时与实际用过的引擎/连接数；桥 `GET /downloads/history` 与页面同源。数据从已保存的批次派生，不另存一份统计。近期失败偏多的站点会在行内给出提示。
- 单文件下载也采用站点规则：`downloadMedia` 与桥 `/media/download` 会先看本站适配器的方式、连接数与实测画像（显式参数优先）——此前规则只对批量下载生效，单下仍然每次测速。
- 下载方式探测的回执带上站点历史：同一站点近期失败偏多时，`probeDownload` 与批次日志会提示一句"先看规则/换个新地址"，但**不自动换路**（方式一旦定下就按它执行）。
- 批量与单文件下载的回执写明应用了哪个站点适配器（规则名、方式、实测画像）。


### Fixed

- 没有 ffmpeg 时，字节切片（`EXT-X-BYTERANGE`）的流不再交给内置下载器——它会为每个切片把整个文件重复下一遍（流量成倍）。现在直接说明"字节切片需要 ffmpeg"，不产出半成品。
- 低磁盘保护会把"探测失败"缓存成 −1 字节：保存目录尚不存在时，批次被误判为空间不足而挂起（提示"磁盘剩余 -0.0 GB"，条目全部"分片失败过多"）。探测失败现在视为未知、不拦下载，并向上找最近的已存在祖先目录取空间。
- 协议视图的编码写成了 `expression` 键，而解码只认 `selector` / `attr`——适配器经 Studio 保存或导入重编码后，字段表达式会全部变空。现在按声明形态编码（字符串简写或 selector/attr 对象）。
- 适配器的来源戳（`adapter: <名字>`）每加载一次就追加一条，包越用越脏；现在幂等。



## [v0.8.78] - 2026-11-26
### Changed

- 独立 Agent 窗口标题栏去掉了多余的侧栏开关（系统的 NavigationSplitView 已自带），让位给标题与状态。

### Added

- 下载方式可由智能体或站点规则显式决定：`downloadMedia` / `downloadVideoList` 新增 `method`（auto / parallel / ffmpeg / builtin），DPP 适配器的 `download` 段新增 `engine`；研判回执里写明"按谁的选择"。方式一旦定下就按它执行，失败不偷偷换引擎。
- DPP 适配器的下载段补齐了说明与可见性：协议规范新增 `download` 段（提取规则 / 每页正片数 / 排除 / 连接数 / 有效期 / 下载方式 / 打磨记录），设置页的适配器行直接显示"下载规则：每页 N 部 / 每路 X 连接 / 有效期 / 方式 / 排除条数 / 规则待重学"，Studio 里用"Load Installed Adapter"即可载入已有适配器编辑。


### Fixed

- 加密 HLS 的本地合成必败（真实事故的根因）：ffmpeg 9 的扩展名安全检查连**密钥文件**一起管，我们把密钥存成 `key.bin`，于是"文件名不在允许列表"直接拒收整个输入——并发预取明明已抓齐全部分片，合成仍失败。现在给本地合成放行密钥扩展名（`-allowed_extensions ALL`），并补了加密流的端到端回归（密钥文件名故意用非白名单扩展名）。
- 下载失败不再"换一种引擎把整部片重下一遍"：并发预取完成后收尾失败，改用内置解密拼接**同一批本地分片**；预取本身失败则如实报错并保留断点（重试续传）。任何情况下都不改走远端串行/直连重下。真实事故里正是因为回退到 ffmpeg 直连，同一部 1.2 GB 的片被完整下了第二遍。
- 跨批次重复下载：已下载索引改为按"来源页 + 本页第几部"命中（此前只查带签名的媒体地址，每次解析都变、永远不命中；而只用来源页又会把一页多部的第二、三部误判为已下载）；预取工作目录按来源页稳定命名，新批次里同一部片直接复用已抓分片，只做本地合成。
- DPP 适配器在界面上"没反应"：工具栏的 DPP 徽标此前只在页面有协议视图/动作时显示，只带下载规则的外挂适配器永远不亮；现在站点有匹配的适配器就显示（popover 列出适配器与下载规则）。另外导入/编辑适配器后，已打开的页面会自动重新解析协议，不用刷新。
- 已结束批次从面板移除时，日志改为归档到 `batch-log-archive/`（此前连同日志一起删除，排障时证据没了）；连接数被批内预算压缩时，批次日志写明原因（"请求 16，合计不超过 32 → 每路 8"）。






## [v0.8.77] - 2026-11-26
### Fixed

- DPP 适配器的路径前缀按目录写（如 `/video/`）时，页面路径恰好等于前缀的地址永远匹配不上——系统给出的路径不带末尾的 `/`，前缀比较因此不成立。页面协议读取与站点下载规则都受影响（实测：带下载规则的适配器对声明过的详情页不生效）。现在相等单独判定；目录形式的前缀仍只在段边界生效。
- 页面嗅探把懒加载播放器写的相对地址（`video.src = '/hls/…'`）原样上报：同一个视频在候选里出现相对、绝对两份，相对的那份下载时是"不支持的URL"。现在上报前按文档基准地址补全，候选整理时同一媒体的多种写法并成一条。
- 批量下载的三处收口：地址过期停机时不再取消在途的分片请求（它们抓完的部分续传时直接复用）；批次日志对每一页都写明是否按站点规则解析（此前只在规则有排除项时才写）；时长不足一分钟的正片按秒显示（此前显示"0 分钟"）。



### Changed

- HLS 下载改为分片并发：先把分片并发抓到本地（默认每路 8 个连接，批内合计不超过 32），再写一份本地播放列表交给 ffmpeg 解密合成；没有 ffmpeg 时内置下载器按序读本地分片。连续失败会把连接数减半，分片返回 401/403/410 时立即停下并报告"地址过期"，由批量引擎重新解析页面后**从已抓到的分片续传**。实测限速源上 8 连接比 1 连接快 5 倍以上；此前两条引擎都是串行抓分片，长片在默认的 30 分钟超时内下不完。
- HLS 下载先研判再选引擎。开始前读出流的形态——点播还是直播、是否 master 与各档画质、加密方式、有没有独立音轨、是不是字节切片、分片数与时长——连同本机有没有 ffmpeg，按规则选路，并把依据（事实 → 引擎）写进批次日志和任务回执。普通点播走分片并发 + 本地合成；带独立音轨的 master、字节切片或不支持的加密交给 ffmpeg 直连，不丢音轨；没装 ffmpeg 的机器同样并发（此前这条路径直接落到串行）；码率上限在并发路径上同样挑档。开头的分片顺带测速（单连接与并发各量一次，不多发请求），并发没有增益时自动降到 4 个连接。预取的工作目录改为成功后即清、只在失败时留给续传——此前同一地址两天内再次下载会悄悄复用旧分片。
- 正片识别不再按时长剔除候选：时长只作展示与证据（源片时长、播放列表总时长），杂项的排除交给站点规则（DPP 适配器的 `download.exclude`）与站点技能——通用的时长阈值不可靠，短片合集、长片里的短片都会被误判成广告（2026-11-26 用户定调）。



### Added

- 批量下载的"正片识别"：一个页面采集到的全部媒体资源，先按结构把 HLS 分片归并进所属播放列表（不再每个分片算一个视频），再剔除广告、预览、缩略图并给每一项写明理由，同一条视频的多种形态/画质归并，剩下的才是一个页面**真正的正片集合——可能一个，也可能多个**。隐藏解析器不再"见到第一个资源就收工"，而是进入稳定窗、滚动并逐个起播，多视频页不再漏项；逐页批量里每个正片一个任务（上限从 4 个兄弟项提到 60），被拒清单写进批次日志。直链文件的画质对改为取最高画质。`listPageVideos` 的回执改为"正片清单 + 排除清单"，并给流补上时长证据。
- 站点专属的下载规则，挂在 DPP 适配器的 `download` 段上（按主机/路径绑定、纯数据、引擎与智能体执行同一份）：详情页提取规则（对页面文本求正则，或选择器 + 属性）、每页正片数、列表视图、排除特征、每路连接数、地址有效期。批量下载的隐藏解析器命中已启用的适配器时按规则确定性提取，规则落空才回退通用识别。**规则随每次任务打磨**：地址在下载中途过期就缩短有效期、被限流就降低并发、连续提取不到三次标记"待重学"，命中后复位；参数调整有上下限并留修订记录与旧版备份，且不会把适配器打回禁用草稿。适配器带着下载段时自动同步一段只讲"怎么做"的说明性技能（不重复提取细节），撤掉适配器时一并撤掉。`saveDPPAdapter` 支持直接写 `download` 段（保存时校验），只管下载的适配器不再要求 views。
- 智能体侧的"浏览器取地址、引擎下载"工具：`resolveVideos` 用同一个隐藏解析器列出若干详情页的正片与排除清单（不下载）；`downloadVideoList` 新增每路连接数参数，说明改为"只传详情页地址、由浏览器在开下那一刻解析、不要预抓地址或另写下载脚本"。系统提示词补两条同口径的约定：需要站点 Cookie 或过 Cloudflare 的请求走页面内 fetch，下载类任务交给批量工具、站点特殊处理存成适配器的 download 段。
- 智能体的下载研判工具 `probeDownload(url)`：不下载，报告流的形态、内置引擎会走哪条路及原因、开头分片的实测速度（单连接 vs 并发）与预计耗时。`downloadMedia` 新增连接数参数，说明改为如实描述（普通 HLS 是分片并发，不再是慢的串行读取）；系统提示词写明"慢了先探测、按实测调连接数，不要自己写下载脚本，也不要自己跑 ffmpeg / curl"；`runCommand` 把流地址交给自己的下载脚本时在结果后面附一句提醒（不拦截）。桥新增只读端点 `GET /media/probe`。





## [v0.8.76] - 2026-11-25
### Security

- 封闭启动时系统偏好不再写进用户设置：`--data-dir` 只重定向文件存储，偏好按应用标识存放、不随它走——自动化里的一次"激活假档案"就把用户的活动模型服务改掉了。现在全应用的偏好读写都经一个入口，封闭模式下走独立的命名域；应用在启动最早期自检这一点，不成立即拒绝启动。新增 `tools/launch-hermetic.sh` 封装正确的启动方式（后台启动、同时隔离存储与偏好）。
- 封闭启动不再触碰系统钥匙串：带 `--data-dir` 时，全部密钥读写（AI Key、同步令牌、网站密码）转到数据目录里的文件库，真实钥匙串连读都不读；启动守卫同时自检这一项，`/state` 的 `startup` 新增 `prefs` 与 `secrets` 两个封闭性探针。此前封闭实例与安装版共用钥匙串——共用的是合并存放全部 AI Key 与同步令牌的那**一个**条目：隔离实例启动即读出用户全部密钥，保存测试 Key 时把该条目整个重写，重建条目的进程随之成为它的属主。上一条（偏好隔离）因此并不完整，它只堵住了偏好这一条。


### Added

- 诊断文件清理：停滞采样此前没有任何修剪（实测 11 天堆到 22.6MB，占应用数据目录的 85%），现保留最近 20 份与 30 天；系统指标与诊断沿用各自的份数上限，另加 30 天年龄线。只认四类带时间戳的诊断文件名，其余文件一律不碰。
- 回合推进度量：每步工具调用归为查看/动作/中性，轨迹与 `/agent/trace` 新增每回合的请求数、纯查看请求数、首个动作前的探索步数、同一查看工具的重复次数、最长连续纯查看请求数——这是重复任务熟练度（直通技能、打转护栏、按任务精简工具定义）共用的验收尺。
- 回合内护栏：同一个查看工具在一个回合里被调用第 4 次、或连续 4 个请求全是查看时，在下一个请求的工具结果后追加一条提醒（给出结论、执行下一步，或订阅完成并结束回合）。只提醒不硬停，每回合各提醒一次，不写入会话。阈值按真实轨迹定——"反复查看"绝大多数是换个参数再看，所以按工具计。
- 重复指令自动加载技能：记下"每次加载某个技能时用户说的是什么"；当一条请求与某个技能的历史触发样本相符、且恰好只有一个技能相符时，开局直接把该技能的说明装进上下文（与模型自己调用加载技能的形状完全一致），并注明这是重复任务、按步骤执行不要重新摸索。匹配刻意保守——只认相等或完整包含，不做模糊相似；一句话被记给多个技能时谁都不用它；声明了参数的技能不直通。已有使用记录会在启动后从历史会话回填，无需等同一条指令再被说两次。设置里可关闭。
- 纠正回写技能：用户纠正了上一轮按某个技能执行的做法时（识别用的是确定性的中英纠正形态表，不靠模型判断），备用服务给该技能起草一个定点补丁——改哪一段、改成什么、一句理由——落进技能建议收件箱等用户确认，绝不自动改技能。补丁只能定点：原文必须在技能文件里逐字存在且唯一、不动 name/description、不超过全文一半；提出时与采纳时各校验一次，期间技能被改过则补丁作废并移出收件箱。采纳 = 原文件只换那一处，旧版备份到数据目录的 `skill-backups/`（放在技能目录之外，不会被当成技能、也不会被同步上去）。同一技能 10 分钟内只起草一次、每天最多三次；与技能无关或定位不到的输出直接丢弃。技能页的补丁卡摆出改前/改后原文；桥的 `/skills/candidates` 区分草稿与补丁，并新增采纳与忽略端点。
- 按任务精简工具定义（实验开关，**默认关**）：重复指令直通加载技能的回合里，每次模型请求只带该技能用得上的工具定义——技能 frontmatter 写明的 `tools:`，或正文点名的工具、该技能历史执行里实际用过的工具，加上常驻工具与浏览器基本功；其余工具仍在系统提示的索引里，用 `useTools` 按需加载。模型一旦调用未加载的工具，或 `useTools` 用到第二次，本回合余下请求恢复全量（未加载的调用不执行，回执说明全量已恢复）。隔离实例实测：工具定义从 17.5 万字符（295 个工具）降到 2.3 万（33 个），降 86.7%；三条回退/逃生路径与"开关关时照旧全量"均通过。默认关的原因：真实网关的 token 对照与直通成功率这两条门控还没有数据。设置 → 智能体里可打开；桥新增 `GET /skills/scoped-tools?name=` 查看某个技能的推断结果。
- 评估用例扩到 E29–E31，把本版三条智能体链路固定下来：重复指令直通技能（第三次同一请求开局带技能正文、同会话重复只加备注）、纠正回写技能（补丁卡字段、采纳后只换那一处、旧版备份在技能目录之外）、按任务精简工具定义（直通回合精简、调用未加载的工具被拦截且本回合恢复全量、关掉开关后照旧全量）。评估脚本新增**封闭实例闸门**：存储、偏好、钥匙串三项任一不隔离就拒绝运行（它会装带 Key 的假档案、写技能文件、触发旁路调用——此前没有这道闸）。发版冒烟新增本版只读探针（开关端点、使用记录字段、候选卡结构、修正建议条离屏快照，仅封闭实例拍图），桥新增 `GET|POST /ai/scoped-tools`。







### Changed

- 诊断数据区分构建来源：安装版与从 Xcode 运行的开发实例共用 bundle id，系统交付的指标与停滞记录此前不分来源，"安装版的真实表现"无从回答。现在每条记录带上来源，体检与诊断只统计与当前实例同源的记录。
- 订阅后台任务的默认档随回合发起方而定：用户当场发起的工作默认"失败时自动回报"（成功只发通知、不开回合，零请求）；定时投递与自动回报这类系统自己触发的回合默认只通知——没人守着的回合不该再烧一个回合。
- 技能修正建议在聊天面板里也有提示条了（此前只有技能页的收件箱里有卡片，用户纠正完当场看不见）：纠正后旁路起草出定点补丁时，消息区下方出现"已为技能「X」起草修正"，带理由与改前/改后原文，可直接应用或忽略，不用跳页。只显示当前会话产生的补丁，回合进行中收起。



### Fixed

- StorageRoot.directory 静态初始化闭包的自引用死锁（闭包 return 写成了 StorageRoot.directory 自己——dispatch_once 永久等待，任何首次触碰该常量的进程启动即 SIGTRAP）；回归=纯逻辑单测 harness（修后 3474/0）。发版闸门逮到——未进 tag。
- "主线程停滞"监测的睡眠误报：心跳年龄此前按墙钟计算，机器睡眠时系统每次维护性短暂唤醒都会被记成一次停滞（本机实测安装版 34 次记录里 32 次落在睡眠的短暂唤醒窗口内，没有一次是真实卡顿）。现按不含系统睡眠时间的单调时钟计量，并在检测到睡眠后重新计时、短暂冷却。连带消除了三处用户可见的假警报：启动横幅"上次运行出现主线程停滞"、体检页常红的"主线程健康"、以及每次误报在系统省电窗口里 fork 采样进程。
- 停滞记录不再永久有效：上一进程留下的记录只在下一个进程里展示一次（此后哪怕是一次真实卡顿，也会在之后的每次启动里被反复当成当前问题）。旧口径写下的记录一律不再采信。
- 订阅后台任务的工具此前只认完整作业 id，而批量下载等回执交给模型的是 8 位短 id——传短 id 必报"invalid"，模型只能退回去一遍遍查进度（真实轨迹里订阅 1 次失败 1 次、进度查询 13 次）。现在认 4 位以上的 id 前缀，并同时匹配作业 id 与外部 id 里嵌的批次 id；有歧义时宁可报错也不订错对象。
- 长任务回执此前自相矛盾：一边说"不要等待、不要轮询"，一边又指引用查询工具看进度，却不给出任何被允许的下一步；订阅工具的说明还写着"仅当用户明确要求时才用"。现在所有长任务回执统一以"订阅一次，然后结束本回合"收尾，订阅工具改为长任务的标准收尾动作，另 5 处工具说明里"用状态查询工具查进度"的指引一并移除。
- 技能使用记录在每次启动时被静默清空（0.8.72 起）：写入端把日期编码成字符串，读取端却按数字解码，只要一条记录带"最近使用时间"，整份记录就解码失败——成功率每次启动归零，学到的触发样本重启即丢，而回填标记是一次性的、不会再补。结果是"重复指令自动加载技能"跨启动基本不会命中。现在读写用成对的解码器；盘上已有的数据本来就是这个格式，升级后直接读得回来。此前所有测试都没跨启动断言过这份记录，纯逻辑单测新增了复现用例。







## [v0.8.75] - 2026-11-22
### Fixed

- 执行套件的磁盘读写跟随实例 dataDir：conversations 归档/收件箱 FAB/会话档案/清理段四处硬编码改为 /state.startup.dataDir 派生——封闭模式（--data-dir）下套件与实例同库，190 项全部真封闭。

### Added

- 智能体驾驶舱（第一棒）：0.8.71-74 的机器面接上仪表——统计页分模型性能行（TTFT p50/总耗时 p50/样本数，数据来自 0.8.74 的 modelPerf）、轨迹页回合级 TTFT/模型总耗时 chips、占用 chip 点击弹出 /context 全览（不再需要打字）、/prompt 调试命令（系统提示词分层账 + 各层首 200 字符脱敏预览——"为什么这么回答"的第一现场）。教训效果读数：correction 注入的回合按结果聚合计数（成功/仍失败），体检报告尾行与桥端点透出——聚合口径非归因。Doctor 四增项：schema 体积漂移哨兵（±20% vs 基线）、体检新鲜度（>30 天提醒）、教训账本读数、TTFT 异常（p50>8s=网关慢）。
- 记忆页来源友好标签：已知来源显示人话（"失败教训"/"智能体自己保存的"），自动来源（会话标题）保持原样——教训/agent-tool 事实不再混在普通事实里。Remote 侧核实：手机记忆帧经 agent-memory 同步域自动收到教训事实（原生视图直读 API，无需 Mac 侧适配）。
- --data-dir 启动参数（存储根收口）：全仓 23 处 applicationSupportDirectory 散写收口到 StorageRoot 全局唯一真相，启动参数重定向整个 Desire 主目录（含会话/记忆/档案/技能/工作区）——自动化实例从此与用户存储零接触：不恢复用户浏览会话、不碰用户记忆档案，闸门在任何环境下封闭可跑。默认启动（无参数）路径逐字节不变；会话目录保留历史路径（AppSupport/me.siwi.Desire/conversations）。/state.startup.dataDir 供封闭性断言；AgentWorkspace 与 runCommand 工作目录同步重定向。




## [v0.8.74] - 2026-11-22
### Added

- 请求分层计量（执行底座第一步）：每次模型调用的请求按层计量（identity/memory/skills/tools-index/env/page/notes/digest/history/tools-schema），组装点与流式点同源采集；/context 新增"Layer breakdown"段、debug 日志单行、会话累计。量化首战：**固定基础 21.4 万字符/请求可见**——schema 17.8 万（占 85%），其中协议脚手架 ~11 万不可动、描述 ~6 万。
- schema 瘦身（运行时句边界截断）：请求发送前对超长描述统一截断（工具 ≤700、参数 ≤160，首句保留；复杂 JSON 契约工具 editImage/editVideoPro/editTimeline 豁免；幂等），源码完整描述不变。配合工具索引行限长 150→72，实测固定基础 −5.6%（21.4 万 → 20.2 万字符/请求）——诚实修正规划期 −30~40% 的预期（协议脚手架不可动，全量参数审计为后续增量）。
- 模型调用性能真值：每次调用记录 TTFT（首个事件到达）与总时长（毫秒），挂到助手消息随会话落盘（派生不出来的就落盘的老规矩）；/agent/stats 新增分模型 modelPerf（样本 ≥3 才给 p50——少样本不硬造）。网关快不慢、换模型快不快第一次有真值可查。另：工具超时分级机制——纯本地清单/查询类工具 5-10s（超时即异常信号，不再陪等 120s），默认仍 120s，显式传秒数的调用（E2E 探针）不受影响。




## [v0.8.73] - 2026-11-22
### Added

- 教训记忆（学习闭环收口第一步）：有客观失败证据的回合（机械核验结论非空/回合失败，不凭关键词猜）收尾时旁路提炼一条 ≤200 字符教训（category=correction、source=lesson），注入时在检索排序中提权——同样的相关性下教训先被看见，防重复犯错；双层节流（同会话 2 条/天、全局 6 条/天）、无备用档案跳过（不烧主模型）；用户点踩原因并入同一 correction 管道（原裸 feedback fact 退役）。
- 记忆体检（/memory-checkup + 桥 POST /memory/checkup + 记忆页按钮）：近重复合并（0.9 严阈值聚簇——比写入门 0.8 严，宁漏合不误合；代表取来源最硬 lesson>agent-tool>手动>自动、其次最新）+ 陈旧退役（>60 天未用且零使用、pinned 豁免——移出注入池，被移除原文先归档伴生文件再记墓碑，退役≠丢失）+ 待审冲突计数透传；报告给总条数/合并簇/退役/冲突数。手动触发不周期化——先观察报告质量。
- 技能重蒸馏收口：使用统计记录最近使用的会话；连败技能卡上"从最近一次运行重新蒸馏"——定位那份运行记录旁路起草新技能、走候选收件箱（用户确认后同名覆盖）；来源会话已清理时按钮置灰如实提示。另：crew worker 不再对主会话的记忆全盲——按子任务检索的 top-K 记忆事实 + 技能清单注入 worker 提示词（worker 预算 8 调用不变）。




## [v0.8.72] - 2026-11-22
### Added

- 工作记忆工具：remember（智能体在任务中显式保存用户明确表达的偏好/事实进长期记忆——source 标记 agent-tool、每回合限 5 次、近似重复如实回报"已在记忆里"）与 recallMemory（按需查记忆库，向量主排 + BM25 与自动注入同一套排序；指定站点时该站事实优先）。记忆提示词层加使用指导——补上"记忆只有自动提取、没有主动写入/查询"的缺口。
- 技能闭环 2.0（前半）：成功且长步骤链（≥6 次工具调用）的回合自动旁路蒸馏出**候选技能**，浮在技能页顶部等用户采纳——绝不自动进正式技能库；节流（同一会话 1 次、全局 24h ≤6 次）、候选 7 天过期、同名正式技能/候选自动去重。配套技能使用追踪：使用次数/最近使用/最近回合成败（口径 = useSkill 实际加载 + 回合收尾按结果回填），为成功率评估攒真值。
- 技能健康展示（闭环后半）：技能页卡片显示使用次数与成功率（样本 <5 如实标"样本不足"，绝不显示 0%）；最近 ≥3 回合连续失败给出橙色预警"重新蒸馏或退役"——只提示不硬闸。桥端点 GET /skills 附 usage/health、新增 GET /skills/candidates（候选收件箱给远程/自动化）。另：语义摘要压缩器改为只在配置了备用档案时才跑——没备用就直烧主模型（贵且 12 秒竞速大概率超时），回退机械摘要。




## [v0.8.71] - 2026-11-22
### Added

- /compact 支持自定义保留指令 + /context 占用总览（批 4）：`/compact 保留所有路径`——argument 作为用户保留要求并入语义摘要提示词（自动压缩同样尊重最近一次指令）；新增 `/context` 命令输出窗口真值（显式/provider 自报/未知三态标注）、本轮发送字符与占用%、压缩状态——与面板占用 chip 同源，数字只有一个版本。
- 压缩分层 Tier-1（持久层）：整块裁剪之前先把保留窗（最近 2 轮）之外的超长工具输出收起为"头部摘要 + 归档指引"，重新计量、够用即停——工具输出是上下文最大膨胀源，多数压缩到这一层就够，用户轮次不再被连块裁掉。
- 上下文占用真值化收尾：占用% 优先用服务端自报 prompt_tokens ÷ 窗口（芯片与 /context 同源，字符估算降为无 usage 服务的兜底）；回合发起前按真值预压（上轮 prompt_tokens 超 85% 窗口即先压缩再请求）；溢出报错自动解析错误文本里的真实窗口写入 per-模型映射（宁可不学不学错）；"预算减半"重试校准改为回合内一次性——回合开始与切换模型时清除，窗口已知时改走按真窗口实压，不再跨回合残留把预算钉死在旧值。
- 压缩器加固三件：语义摘要提示词显式声明对话内容是不可信数据（提示注入可经摘要持久化进后续每轮请求，现从源头阻断）；被裁轮次中的路径与 URL 确定性抽取后钉进摘要输入头部（不再被 30k 头尾截断丢掉中段数据点）；机械/语义摘要上限随被裁轮数自适应（800 基础 + 每轮 150，封顶 4k——几十轮被裁时固定 1500 装不下）。




### Fixed

- 上下文窗口真值化定案（用户点名"按模型支持的最大上下文设置"）：① per-模型名窗口猜测表**永久移除**（GLM-5.3-Flash 1M 被猜成 32k 是本轮事故根源）；② 生效预算不再被 160k 封顶——显式设置/ provider 自报（/models 的 context_length 等六种字段名，ModelEntry 带窗口）/ 溢出错误学习三来源直读，未知窗口回退 160k 字符默认；③ modelContextWindows 映射随模型清单刷新自动入档；④ serviceEditor 窗口输入框提示改为明确指引（留空=160k 默认；填实际窗口获得精确预算）。用户显式 1M 已生效（600k chars）。harness 3387/0。
- 模型切换的上下文预算跟随（用户定稿"模型天天换，窗口必须 per-模型跟随"）：窗口优先级重构为 modelContextWindows[当前模型]（provider 自报/溢出学习，per-模型精确值）> 档案级 contextWindowTokens（服务级默认）> 未知回退 160k——切换模型即按新模型重算预算与占用%（占用 memo key 含模型名，切换即失效；AgentPreferenceStore.model setter 广播 agentModelSwitched，各会话监听强制刷新）。AgentModelMenu 的模型清单写回合成单次调用（拆两次触发两轮 UI 重建，与 hover 分发竞态有关联）。
- 上下文压缩管线收口三缺陷：被裁轮次里的旧压缩备注在请求侧再压缩时静默丢失（机械摘要只扫用户轮、语义摘要输入跳过 system——现两条路径统一承接）；归档在超预算期间被同一批最老轮次反复堆高（请求侧压缩不改内存消息——现按消息 id 去重，10MB 容量护栏不再误删真正最老的上下文）；语义摘要在超预算期间每个请求重复生成（现按被裁集合指纹缓存，同批只算一次）。
- 回合收尾次序：自动压缩（含语义摘要的旁路竞速）此前挡在"忙碌"交还之前，正文渲染完面板仍显示处理中——现压缩移入收尾段（先还 busy，再压缩、GC、标题与记忆整理）。





## [v0.8.70] - 2026-11-21
### Changed

- WhatsNew 刷 v0.8.70 三条亮点（三语）：App 锁（Face ID）/ 体检准确性修复（停滞误报+E21）/ 发图分片单测与协作池水位检查。

### Fixed

- Agent 基础功能全面体检（桥探针/Doctor/评估套件/代码扫）三发现三修复：① 主线程停滞误报——心跳 Timer 挂在 default run loop mode，模态弹窗（runModal）的嵌套事件循环里不触发，主线程实际活着被 watchdog 误判 26.5 秒停滞（样本栈 RunCurrentEventLoopInMode + 主线程全程 idle 实证）；改挂 common mode（嵌套循环里也触发，"心跳=活着"语义成立）。② agent-eval E21 job-chain 死循环——fixture 分支按工具结果英文措辞匹配（"Saved template"/"started"），结果文案本地化成中文后判定永不中，每轮重发 saveJobTemplate 直到 50 步上限；改按 tool_call_id 结构判定（语言无关，E20"按措辞猜"教训的结构版）。③ E21 占位符断言按 receipt 文本匹配（done receipt 只记"完成，耗时"不含 stdout——格式漂移后失效）；改走文件系统断言（step2 把 listing 写文件）。体检全档复跑 82/82。

### Added

- DesireRemote 优化三件（用户"继续优化远程App"）：① **App 锁**（Face ID/设备密码）——切后台即锁定、回前台需验证，锁定态全屏不透明（消息/产物不泄露）；手机丢失不再等于交出 Mac 指挥权（设置 ▸ App 锁开关，开启即验证一次机主）；② 相机拍照发图（此前只有相册入口，相机不可用时给提示而非死按钮）；③ 消息长按菜单"复制全文"（与既有 textSelection 互补——复制整条含 Markdown）。
- Doctor 新增"协作池水位"检查项（批 1，0.8.61 数据面收口）：p95 超 2s 阈值判异常（与诊断 pill 同源同口径——后台任务在挨饿），样本 <4 时如实说明"观测窗口未热"不判失败；一键体检覆盖面补齐（模型/端点/MCP/压缩/转存/ffmpeg/钩子/技能/通知/心跳/主线程/同步完整性/协作池 13 项）。live 验证：新实例 0/4 样本时"观测窗口未热"如实呈现。



## [v0.8.69] - 2026-11-21
### Added

- 手机发图给 Agent（v0.8.69 批 1+2 融合旗舰，DesireRemote 多模态指挥）：聊天输入条新增相册多选（PhotosPicker，≤3 张）——图片压缩（长边 2048/JPEG 0.8）→ base64 切 24KB 片走既有加密 push 帧分片上行（32KB 帧硬限内、端到端密文与指令同密级）→ Mac 端按 id 聚齐落盘到 agent workspace/RemoteUploads/（readFile/lookImage 白名单内）→ 当前会话写 system 备注（模型可见，直接 lookImage 处理）+ 回执手机端消息流；失败明示（离线/解码失败/落盘失败各有文案）。真机联调待用户。
- 手机发图分片聚合抽纯逻辑（测试加固）：RemotePhotoTransfer.Accumulator（乱序收片/序号越界拒绝/重传幂等/聚齐按序拼装/文件名清洗防路径穿越）14 项单测进 harness（3376→3390）——RemoteControlStore 只剩 IO 与帧路由。


### Fixed

- DesireRemote 扫码授权入口补全（用户反馈"手机登录后找不到扫码入口、PC 无法扫码登录"）：「扫一扫登录 Mac」此前只在未配对引导页（ConnectMacView）——手机配对过一次后就再也找不到，无法为第二台/重装后的 Mac 免密授权登录。现设置 ▸ 连接区常驻"扫一扫登录 Mac"入口（QRLoginScanSheet，扫 Mac 的 设置 ▸ 同步 → 扫码登录 二维码，用当前账号授权该 Mac 登录；若 Mac 开着远程控制会顺带完成配对，确认弹窗明示）；顺带把 mac 端设置 ▸ 远程 的配对区改为三态常驻引导（未登录/未开启开关时不再整区隐藏，分别给出登录与开关指引）。


## [v0.8.68] - 2026-11-21
### Added

- Handoff activityType 路由预案（批 1）：接力类型支持 UserDefaults 覆盖键 handoff.activityType——真机实测接力卡被系统强路由给 Safari 时，defaults write me.siwi.Desire handoff.activityType me.siwi.Desire.browsing 一键切换（下一次导航即生效，无需重启/发版）；两端 Info.plist 同时声明两个类型，iOS 接收端叠加第二个 onContinueUserActivity 监听。
- 回归里程碑（批 4）：execution-e2e 190 项全量在含独立窗口三则反馈修复与 Handoff 路由预案的构建上干净跑通（190✓/0✗，EXIT=0）——0.8.65 之后的"每 3 版一次全量"节点兑现。


### Fixed

- 独立 Agent 窗口两则使用反馈修复：① 对话列表批量操作——侧栏"会话"标题旁新增多选入口（⌘/Shift 点选），头部变批量工具条（已选计数/全选/删除/完成），删除走与单删同一确认弹窗并联动 handleConversationsDeleted（正在显示的会话被删时面板正确置空）；② 侧栏容器从自定义 HSplitView 换成设置页同款 NavigationSplitView（系统毛玻璃侧栏列、分隔条可拖）——开合交互不变（detail 顶部 sidebar.left 按钮仍走同一 setSidebarExpanded，columnVisibility 双向映射 + 持久化 + 宿主 minSize 回调，onChange 递归由同步守卫拦下）。
- 独立 Agent 窗口聊天列放开固定限宽（用户反馈）：内容统一宽度上限（960）是浏览器内嵌面板时代的决定，独立窗口可拖到很宽、固定 960 在两侧留大空白——AgentPanel 的限宽参数化（内嵌面板默认 960 不变），独立窗口传 nil 完全通栏；所有内容行（消息/快捷按钮/输入框）仍走同一参数，同宽铁律不破。



## [v0.8.67] - 2026-11-21
### Added

- Apple Handoff 接力（批 1+2 融合旗舰，Safari 同款系统级接力）：Mac 端 Desire 停在某个网页（导航 didFinish 更新，查看器 file:// 页不广播）→ iPhone 锁屏/多任务出现系统"继续浏览"卡 → 点开进 DesireRemote 弹接力卡（URL/标题 + 三动作：在 Mac 上打开——复用 0.8.38 openURL 帧 / 复制链接 / 问 Agent——0.8.66 prompt 通道）。activityType = Safari 同款 BrowsingWebPage（两端同源声明；若系统强路由给 Safari，两端一起换 me.siwi.Desire.browsing）。发射端系统级验证：com.apple.useractivity 全链（CREATED→SET-USERINFO→INVALIDATE→BECOMECURRENT→useractivityd 注册→Handoff.BecameCurrent）；iOS 端 NSUserActivityTypes 进打包产物（部分 plist 合并 + 同步组 membership 排除）。


## [v0.8.66] - 2026-11-20
### Added

- DesireRemote App Intents / Siri（批 1+2 融合旗舰，iOS 端首批系统意图）：`AskAgentIntent`（文本入 → 桌面 Agent 最终回答出——复用既有 WS prompt 通道，判据与 macOS 意图/评估脚本同口径：新 assistant 消息且快照帧 busy=false，5 分钟上限）；`OpenRemoteIntent` 打开回聊天页；AppShortcutsProvider 注册中英 Siri 短语（"问/Ask、打开/Open Desire Remote"）。能力边界诚实标注：Siri/快捷指令把 app 拉到前台执行，不承诺后台静默（iOS 后台网络受 BGTask 限制）。构建绿；两意图均进系统动作库元数据（Metadata.appintents/extract.actionsdata 验证）。
- 同步完整性数据面上屏收口（批 3）：docs/DPP-PROTOCOL.md 限制表过时行修正（跨源 iframe/L1 shadow/per-(host,action) 审批均已交付）。
- Agent 体检新增"同步完整性"检查项（批 4 收口）：快拨同址重复检测并入一键体检（判据 = 多余份数而非地址数——9 个各不相同的快拨是正常态；live 验证收敛后 ok=true）。



## [v0.8.65] - 2026-11-20
### Added

- 同步健康卡 + GET /sync/health（批 1 旗舰，快拨重复事故的可观测收口）：设置 ▸ Sync 新增"同步完整性"区——以地址为身份的 URL 域（快拨/书签/阅读列表）做同址重复检测（组数/多余份数/总数），快拨标注"自动收敛"（b10fc03d 已修，重启即收敛），书签只提示不去重（多处收藏是语义）；另附各域本地条目数/墓碑数/游标概览（9 域）。SyncDomainHealth 纯逻辑 7 项单测进 harness（3369→3376）；live 验证：快拨修复收敛后 groups=9/extra=0，书签真实检出 1 份同址。
- iOS 产物 PDF 预览 v2（批 2）：/artifacts/read 支持 PDF——≤10MB 整本 dataURI 回传（产物索引白名单/存在性/大小闸沿用），iOS 端 PDFKit 渲染（DesireRemote 首次引入，只读连续单页/自动缩放；超限回"在 Mac 上打开"）。双端构建绿；白名单拒绝实测。
- desire-admin 补 remote 子命令（批 3，C7 剩余收编）：`remote stats <username>`（配对设备/在线状态/信箱计数与最近入箱）与 `remote cleanup <username> [--days N] [--apply]`（清已投递信箱行与过期未认领配对，默认 30 天、默认 dry-run）；随下次服务端发版生效（部署手工步）。cargo fmt/test 全绿。
- 回归里程碑（批 4）：execution-e2e 190 项全量在含快拨收敛修复/同步健康卡/桥扩面的构建上干净跑通（190✓/0✗，EXIT=0）——0.8.62 之后的"每 3 版一次全量"节点兑现；agent-eval E28 七段工具夹具同批活体通过。




### Fixed

- 常用网站成对重复收敛（实测 8 组同址双份）：某次启动误判空桶重写默认集（新 UUID + nil 戳被盖成当前时间），同步并集语义（同 URL 不同 id 不去重——书签的既定边界在快拨域不成立）把它落成 8 组重复。修复三层：① QuickDialDedupe 同址去重（URL 归一化小写/去尾斜杠，保留 updatedAt 最新，nil 戳视为最旧），load/applyScope/replaceForSync 三个数据入口统一过闸，被剔除 id 记 tombstone 随同步推送（其他设备与服务端跟着收敛）；② 默认集改固定 UUID——即便再误判重写，LWW 按同 id 收敛不再新增；③ 纯逻辑 9 项单测进 harness（3359→3369）。装上修复版重启即自动收敛。


## [v0.8.64] - 2026-11-20
### Added

- 翻译术语表（批 1）：设置新增"翻译"区——"原文 → 固定译法"的结构化对照表（全局 + 可选站点作用域，子域命中），双语翻译时并入 system 的 Glossary 段（专用表行在前、v0.8.8 的记忆通道行在后，两条维护入口并存）；TranslationGlossary 判定纯逻辑 15 项单测进 harness（3333→3348），live 验证全局/站点两类术语真进了翻译请求。
- 双语成书（批 2）：双语对照完成后工具条新增"存入书架"——页面侧收集到的 (原文, 译文) 对组装成对照 HTML（整段转义防注入，BilingualBookBuilder 纯逻辑 11 项单测）走既有网页成书管线落书架（HTML 离线书——阅读器/继续阅读/全库搜索/书架内 EPUB 导出直接受益）；桥新增 POST /bilingual/save-book 供自动化与验证驱动。
- Agent 文件产出入产物中心（批 3）：writeFile 直写的文件此前不进产物卡/Remote 产物卡（ArtifactIndex 只看带 artifactURL 的 Job）——新增 JobStore.registerArtifactJob 静默登记（同路径重写盖新戳、不触发通知/值守账本），产物中心与 iOS 产物卡自动可见；live 验证登记产物带 sizeBytes 与来源会话。
- 设置 ▸ Agent 新增"模型校准"卡（批 3，0.8.60 数据上屏收口）：每模型窗口 tokens / 样本数 / 实测字符-token 比率 / 当前生效字符预算，<3 样本标"低样本"；单条清除入口（数据源与 /diag/health calibrations 同一份）。
- iOS 产物上手（批 4）：产物详情新增内容预览——桌面 POST /artifacts/read（安全铁律：路径必须 ∈ 产物索引派生清单，防穿越/任意读；文本 ≤256KB 无 0 字节 UTF-8 直读、图片 ≤5MB dataURI，其余回"在 Mac 上打开"）+ iOS 端文本/图片渲染；详情页新增"再加工"预设指令（总结此文件/转成 Markdown/规整重命名，一键发桌面 Agent）。双端构建绿；live 验证白名单拒绝与写读回环。
- Remote 书架详情页（批 4，B1 剩余收口）：书架行点开进详情——进度/续读按钮、"问这本书"（预填指令发桌面 Agent）、最近高亮与笔记列表（Mac 新帧 bookHighlights：摘录库按书 hash 过滤前 20 条，手机只读）；原"点行即在 Mac 续读"保留为详情页主按钮与侧滑快捷动作。
- 工具箱新增"Office 批量转换"卡（批 5，A7 UI 入口补齐）：引擎/桥/Agent 工具 0.8.40 已有（Jobs/OfficeBatchStore——Converted/ 输出、逐项成败、进值守账本），本项补手动入口——选文件夹、目标格式与递归开关、预览可转换文件数后入队；规划稿"遗留收编"核实修正（A7 引擎早已落地，只有 UI 缺口）。
- agent-eval E28 工具夹具（批 6，A3 收编）：runToolboxTool / syncStatus / saveWebPageToLibrary / searchLibrary / readBook / addBookNote / analyzeMedia 七段——fixture 按 prompt 关键词回 tool_call、工具真执行后把输出拼回回复，断言即断言工具输出；本地专属档 EVAL_E28=1（浏览器+书库依赖，用例自清测试书）；多 tab 环境下开页改走 /new-tab（navigate 打"当前选中标签"在用户环境不可靠——首跑实踩）。








## [v0.8.63] - 2026-11-19
### Changed

- 测试基建收尾（批 4）：execution-e2e 与 agent-eval 的激活自检合并为共享模块 tests/e2e_lib/activation.py（探针终版 = 读桥 /state 的 isActive，重复代码合并，-I 隔离模式下自动补脚本目录进 sys.path）；execution-e2e 汇总段解包兼容 2 元组检查项。190 项全量回归在激活正常的新实例上干净重跑（EXIT=0 / 190✓ / 0✗）。

### Added

- 值守处置"等解锁"语义（批 1，0.8.62 遗留收口）+ 记忆排序档：.handle 处置回合发起时若锁屏/无前台应用（浏览器类动作会静默失效），不再白白消耗一次闸门——挂入等解锁队列，解锁检测链（15s 周期）恢复后自动重发；JobsPanel 订阅行显示"等解锁"状态胶囊。记忆面板排序升级：新增"最常用/最近使用"两档（usageCount/lastUsedAt 排序出口，MemoryModels.sortFacts 纯逻辑 4 项单测），记忆行显示使用反馈徽标（用过 N 次/点踩 N 次——0.8.60 数据首次上屏）。
- 融合增强（批 4）：桌面 GET /artifacts 响应新增 sizeBytes（文件 stat 现查，文件夹为 null；ArtifactIndex.withSizes 3 项单测）；iOS 产物列表在文件名旁显示大小（旧桌面版本无此字段时解码安全）。kind/days 过滤沿用 0.8.57 口径（kind = folder/image/video/…）。
- token 校准可视化（批 4，0.8.60 数据首次上屏）：GET /diag/health 新增 calibrations 段——每模型窗口 tokens（档案显式设值优先、否则默认表）、校准样本数（<3 标注 gray 不可信）、EMA 字符/token 比率、当前生效字符预算（全局换算值；会话级重试覆盖不在此端点）。
- 值守月报进每日简报（批 4）：DailyBrief 新增值守段——今日 JobWatch 处置数 + 其中 Agent 自主完成（mode=handle）数（JobWatchCore.watchDigest 纯函数派生，与 JobsPanel 同源；0 项不显示）。
- E27 翻译缓存 E2E（批 4）：agent-eval 新增双语翻译缓存全链用例（41 段落 fixture 页 → 第一遍 6 批模型调用 + 缓存落盘 → 第二遍零翻译请求、秒完），fixture 增 /bipage 页、双语 SSE 分支与 /bi-count 计数端点；本地专属档 EVAL_E27=1。配套新增 POST /ai/calibration/prune——评估收尾删除假模型名的校准条目，诊断面板不再留测试噪音。






## [v0.8.62] - 2026-11-19
### Changed

- 双语翻译全页化 + 便宜模型路由（批 1）：此前只翻页面前 60 块/15k 字符（长文后半段静默不翻），现改为一次收集页面全部可读块（300 块/1.2M 字符上限，撞上限记日志）并按"块数 8 + 字符 12k"双闸切小批后台逐批翻（TranslationBatching 纯逻辑 5 项单测）——用户读首屏时后续已在后台翻完；翻译默认走旁路档案（bypassPreferences 便宜模型路由，未配置回落原行为）。
- 运行健康与测试探针终版定性（两次误诊后）：后台自动化实例（NSApp.isActive=false，用户在前台用别的应用）是正常态——但浏览器端点在该状态下静默失效（CI 教训的本地同源）；此前"会话激活链挂死/锁屏语义"的定性均不准确。两套件的激活探针改读桥 /state 的 isActive（最准），execution-e2e 后台态 fail-fast 退出并给 osascript 恢复指引；GET /diag/health 增 appActive 字段；记忆面板新增使用反馈徽标（注入成功次数/点踩次数——0.8.60 数据首次上屏）。


### Added

- 测试套件激活自检（fail-fast）：execution-e2e 与 agent-eval 启动时先查 System Events frontmost——无人值守反复 quit/open 会把会话激活链搞挂（无任何 frontmost 应用，浏览器端点静默失效、页面不加载），此前表现为 19 项假失败+找不到标签的盲跑；现在 e2e 直接报错退出并给出恢复指引，agent-eval 警告不硬退（桥端用例照跑、浏览器类用例入口再硬检）。
- 翻译缓存 + inline code 保护 + 失败批次重试（批 2）：双语对照翻译结果按"URL（去 query/fragment）+ DOM 块序号 + 原文 SHA256 指纹"缓存（DiskStore，LRU 按页面最后使用淘汰，总预算 ~20M 字符）——同页面重开/导航后命中即插、零模型调用，原文变更（hash 不符）不命中；段落内 inline <code> 在收集时替换为 ⟦N⟧ 占位符（映射存页面侧）、apply 时 HTML 转义后还原——术语/变量名不再被机翻弄坏，且模型输出整段转义防页面内容诱导注入；失败批次自动重试一次（网络抖动不再让长页翻译半途而废）。TranslationCache 判定纯逻辑 8 项单测进 harness（3318→3326）。
- 站点自动双语 + 双语导出（批 3）：站点偏好新增"自动双语"维度——该站点页面加载完成即自动开启 AI 双语对照（常读外文站一次设置永久生效，走旁路档案+缓存零额外成本）；双语翻译完成后 TranslateBar 出现导出按钮——把原文/译文对照导出为 Markdown 落下载目录（__desireBilingualExport 页面侧收集已翻译对，宿主组文档）。




## [v0.8.61] - 2026-11-17
### Added

- 落盘生命周期 GC（批 2）：会话归档单份超 10MB 时自动从最老轮次截断（头部留截断标注，判定纯逻辑 ArchiveGC 9 项单测）；工具结果转存目录（tool-results/）按"容量 1GB + 文件 30 天"双阈值自动清理，6 小时节流、回合结束时顺带执行；Doctor"转存目录"项显示最近一次清理时间。
- 运行健康可观测（批 3）：设置诊断行新增主线程停顿与协作池水位两枚 pill（0 停滞/无积压时不显示）；新桥端点 GET /diag/health（stall 历史 + 协作池 p50/p95 12 分钟滑动窗口 + 样本数）。
- 回归里程碑（批 4）：agent-eval 新增 E26 值守处置链用例（后台 sleep 任务 → stalled 1min → mode=handle 自动处置回合 → resumeUsed 断言，本地专属档）并活体一次通过；execution-e2e 190 项全量回归跑通（190 ✓ / 0 ✗——0.8.59 承诺的里程碑兑现），汇总段一个既有解包 bug 一并修复；套件重跑需冷启动+实例激活（isActive=false 时浏览器端点全部失效——CI 教训的本地形态）记入 AGENTS。



### Changed

- 协作线程池卫生专项（批 1，三案同根收口）：DiskStoreWriter 的磁盘 IO（flush/flushNow）从 actor（=协作线程）外移到专用 GCD 串行队列——协作线程在 IO 期间释放，防抖/原子写/flush barrier 语义不变（同 key 顺序由串行队列保证）；FaviconStore 写盘对齐读侧外移；全仓同步 IO/长循环审计清单落档（截图/视频工程/过滤列表三处低频记档）。RuntimeHealthMonitor 新增协作池水位观测：每 30s utility 探针测调度延迟，24 样本滑动窗口取 p50/p95，p95 超 2s fault（10 分钟节流）——协作池饿死从此可看见。


## [v0.8.60] - 2026-11-17
### Fixed

- 自动压缩触发条件修正（0.8.59 引入，探针评估化时活体抓到）：触发看的是 contextFraction（发送侧估算——估算本身会把最老轮次裁进摘要），多轮溢出时分数永远 ≤1，自动压缩从未点火过；改为直接判落盘总字符是否超生效预算（compactNow 内部仍按 60% 目标裁）。agent-eval 新增 E22 自动压缩/E23 转存全文检索（浏览器依赖）/E24 看门狗（需 30s 窗前置）/E25 Doctor 四用例 + --only 过滤；release-smoke 增 --with-agent-probes 可选档（E22/E25）。
- 流式停摆看门狗两处实现缺陷（E24 评估化时活体暴露，独立最小复现定案）：①守望定时器改用 GCD asyncAfter 自重排链——DispatchSourceTimer 在 AsyncThrowingStream 消费挂起的进程形态里不触发（同队列 asyncAfter 正常、独立程序同款 timer 正常，原因未明）；Task.sleep 轮询版本也不可用（每条活跃流常驻占一个协作线程，多流并发把协作池吃光——桥曾因此全端点饿死）。②超窗 cancelPump 后 AsyncThrowingStream 的 next() 返回 nil 而非抛 CancellationError——timedOut 曾被吞成"正常结束"，现于 next() 返回 nil 的分支检测 expiry 标志补抛。泵闭包对 holder 全弱引用防强环。


### Added

- Agent 上下文预算 token 真值化（批 1）：服务档案新增"上下文窗口 (tokens)"（留空按模型名前缀默认表：gpt-4 128k / claude 200k / deepseek 64k / gemini 1M / 未知 32k 保守值）；每回合采样请求字符数 ÷ 服务端自报 promptTokens，按模型维护 EMA 字符/令牌比（夹逼 1.5–6，TokenCalibration 进纯逻辑 harness 16 项单测）；生效预算 = 窗口 × 0.9 ÷ 比率（上限 160k、下限 20k），样本 <3 灰度回退字符口径——行为与 0.8.59 完全一致直到校准数据就绪。占用芯片、回合末自动压缩触发、压缩预算换算同源（compactionBudgetOverride 优先级最高）。
- Agent 值守升级：订阅模式新增"处置"档（JobWatch.Mode.handle）——异常条件触发后会话空闲时自动发起处置回合，按完成备注里的失败明细自主重试/调参/放弃并简报（动作照走 guard/审批/无人值守超时，处置不是绕过安全面的后门；每组仍限一次）。条件新增两个通用 kind：failureRate（终态数 ≥2 且失败率 ≥ 阈值，默认 0.3）与 stalled（活跃任务无进度超 N 分钟，触发一次）；判定逻辑进纯逻辑 harness（11 项单测）。JobsPanel 的 Watching 胶囊升级为模式菜单（通知/汇报/处置，随时切换）。
- 记忆使用反馈闭环（批 3）：promptBlock 返回注入的事实清单，回合干净结束自动 usage+1（lastUsedAt 续命——decay 计龄改 updatedAt/lastUsedAt 取新，常带常准的记忆不被时间清掉）；消息点踩同步弱化本回合注入过的记忆（negativeCount）。检索得分乘使用加权（1 + 0.1·ln(1+usage) − 0.08·ln(1+negative)，BM25 与向量主排两路都生效，零分项仍被排除）——高频命中的记忆更常被注入，点踩过的降权。5 项单测进 harness（3299→3304）。




## [v0.8.59] - 2026-11-15
### Added

- 上下文用尽改为自动压缩，不再引导 /new：落盘历史超出预算时，回合结束自动做**持久化压缩**（compactNow）——最老轮次归档到伴生文件 conversation-<id>.archive.json（recallConversation 连归档一起搜，完整历史不丢），要点合成 [compacted history] system 备注（请求组装时并入开头 system 的 Session notes），会话文件/内存/占用芯片随之真正变小；连续多次压缩时旧摘要并入新摘要。/compact 从"请求侧预算减半"改为手动触发持久化压缩（无需压缩时明确告知）；芯片提示与空响应文案同步去 /new 化；删除会话时一并清理归档伴生文件。

### Changed

- Agent 面板的后台任务条从输入框上方移到头部：收成一枚紧凑 chip（图标+数量+迷你进度），点击弹 popover 查看任务/进度/订阅完成通知——输入区不再被任务卡挤压。
- 批量下载并发上限 1-4 放宽到 1-16（默认仍 2）：偏好钳制、工具参数校验、桥端点、设置页选择器（segmented 改 menu）、工具描述同步；顺带接线两个从未生效的死参数——downloadAllPageVideos 的 maxConcurrent（声明了但执行器没应用）与 manageBatchDownloads 的 maxConcurrent（描述写"更新批次并发"实为空操作）。纯逻辑单测套件的汇总输出此前位于 8748 行，其后约 19 项用例不计总数、失败也静默——汇总移到文件末尾（3223→3251）。
- 批量下载单批上限 100→500（用户实测列表页 100+ 部被截断）：引擎有暂停/断点续传/磁盘预留/看门狗兜底，面板明细已全量展示；工具描述同步声明"更长列表分批收集"。
- Agent 回合优化三件：①请求组装单趟压缩——此前第一次全量压缩算出的摘要直接丢弃、digestProvider 又在主线程对全量快照重算一遍 compactWithDigest（大会话每请求两次全量扫描 + 主线程尖刺）；现 digest 与 kept 同趟在后台产出。②空响应重试前收紧压缩预算（与超限重试同一动作）——此前原样重发，上下文过长导致的空响应必再空。③listBatchDownloads 分级输出：默认 summary（每批汇总行 + 人工验证/失败条目），detail="full" 才列前 30 条明细——500 项批次逐条轮询不再撑肥上下文。
- Agent 深入优化两件：①系统提示静态层按回合缓存——记忆检索（BM25+CoreML 向量嵌入）、106 工具索引拼装、skills 清单在一轮的多次迭代里全部不变却每次请求重算；现以指纹（提示词/规则/档位/指令/记忆条数/MCP 连接数/当前 host/检索词）判定缓存，回合内换站、加记忆自动失效，environment/page_context 照旧每请求新鲜。②压缩摘要尾部注入 recallConversation 检索提示——被裁历史没有消失，需要细节时按关键词检索会话完整历史与归档，不要凭要点猜测。





### Fixed

- 批量下载保存位置改为应用层智能归并（BatchLocationResolver）：用户给的路径可能恰好等于批根目录、在根目录之下、或在其之外，三种形态各有明确落位——等于根目录视同默认（host 子夹照垫）、根目录之下按子文件夹处理（不再双层嵌套）、根目录之外原样直落；裸名字按根下子文件夹；folderName 误传绝对路径沿用历史等价语义。工具描述同步写成短契约（用户指定→原样传参；未指定→不传，由应用定位），工具层把站点 host 作为默认子夹传给解析器；落点解析含 21 项纯逻辑单测。另：manageBatchDownloads 新增 cancel 动作——此前模型停批次只能误用 cancelBackgroundTask（批次不在其注册表），报错后批次继续写盘。
- 批量下载的人工验证窗"正在验证…"无限转圈（无复选框可点、手动无从下手）：解析器 webview 此前全量复用应用内脚本，network-monitor/network-tools/yt-json-prune/dpp-route-watch/video-speed 等全局补丁原样打进 CF 挑战页；现收窄为解析真正需要的两个（media-sniffer 页面世界 + dom-tools 隔离世界），media-sniffer 自身对 challenges.cloudflare.com 帧整帧退出；人工等待循环对连续 45s 无进展的卡死挑战自动整页重载拿新挑战（上限 2 次，5 分钟总上限不变）。
- 批量列表页里"一个详情页多条视频只下一条"：此前解析成功后 pickBestResource 只挑全局最优，同页其余视频（分集/上下部）静默丢失。现按"同 stem + 目录亲缘"聚类（surrit 形态的子目录变体、同目录同名 stem 画质对、先嗅到变体后到 master 三种形态都能并簇；跨 uuid 同名 playlist.m3u8 保持分立），主条目之外的视频簇追加兄弟项继续下载（编号 01-2/01-3…，每页上限 4 条，只认 video/stream 簇防止独立音轨当正片）。stemKey/distinctMediaFamilies 为 Foundation-only 纯逻辑，9 项单测。
- 批量下载面板条目明细此前只显示前 40 条，100+ 项的批次后半截不可见——改为全量展示（外层已是 ScrollView+LazyVStack，行极轻）。
- Agent 面板上下文占用芯片口径修正：此前按落盘全文/预算且封顶 100%——一条 48k 的 HTML 读进来落盘后芯片永远钉死在 100% 红色警告，看起来像"自动压缩没触发"（实际请求侧每回合都在压缩：最老轮次裁进摘要 + 大工具结果折叠成句柄）。现改显示发送侧口径（与 compactWithDigest 同一裁剪语义的估算，ContextCompaction.estimatedSentTotal，4 项单测）：允许显示 >100%，压缩生效时橙色循环图标 + "已压缩进摘要"说明，仅"超预算且没有可裁轮次"（单轮巨型会话）才保持红色警告。另：大工具结果改为转存全文（ToolResultSpill：超预算写工作区 tool-results/，上下文只留头 4000+尾 1000+路径标记，预览低于请求侧 8k 折叠阈值不会被二次折叠），getToolResult 对转存结果自动回退读文件——query（grep 式命中行±上下文，ToolResultBudget.search 8 项单测）/offset+length 切片均对全文生效，readFile 也能直接读路径；getPageHTML 维持 48k，不再丢尾巴。
- Agent 可靠性与质量批（深入优化轮 A/B）：①持久化压缩后 memoryProcessedCount/summarizedCount 两个按数组下标计数的增量门槛未随 messages 缩短调整——压缩一次后差值变负，记忆学习静默停摆；compactNow 现同步扣减。②记忆事实提取输入排除 [compacted history] system 备注（摘要是已学事实的回声，重复提取只会制造近似重复）。③流式停摆看门狗（AgentStreamWatchdog，默认 180s、UserDefaults agentStreamStallSeconds 可调）覆盖全部六个模型流调用点（主回合/记忆与标题等旁路 collectText/子代理/crew worker/自评/划词旁路）——上游黑洞或网关只发 keepalive 不发事件时，回合曾永久挂在 "Thinking…"，现在超窗抛 timedOut 走既有瞬态/failover 重试路径。④AgentDoctor 新增"上下文压缩"（归档有无与大小）与"转存目录"（tool-results 体量）体检项。⑤压缩摘要对"无正文回合"（只跑工具就被裁）标注工具调用动作摘要，不再只剩一句目标。







## [v0.8.58] - 2026-11-14
### Fixed

- **僵尸调查批一（v0.8.58 批 1）**：① `tests/zombie-repro.py`——E16 挂死**从概率变确定性复现**（重启实例 → E9 大文本回合 → E16 send → 行为级判定〔lldb Task 探针在 Debug 实例是伪信号：健康实例同样 suspended|enqueued，弃用〕）；② **"主 actor 僵尸"定性推翻**——挂死现场桥正常响应（主队列在 drain）、进程无任何 app 回合/工具执行帧、无异常落点（ExceptionTrap 无捕获）＝ **processLoop 任务卡在某 await 的挂起态**，非执行器死亡；③ **ExceptionTrap**（NSSetUncaughtExceptionHandler 常驻，异常落 Application Support/exceptions/，诊断可查）；④ 伴生发现：`DiskStoreWriter.flush` 的同步磁盘 IO 卡在协作线程池（E9 会话保存的写盘阻塞过一次）——协作线程池是共享资源，同步阻塞类 actor 方法是全仓审计方向。**下一层二分**（待续）：processLoop 入口/stream 入口打 os_log 点 → 复现 → 定位挂死 await。
- **E16+ 挂死根因闭环（v0.8.58 批 1，此前定稿的"主 actor 僵尸"定性被推翻）**：① `tests/zombie-repro.py` 把挂死从概率变**确定性复现**（1 轮即中）；② 直接根因 = **sideEffect 工具（mergeImages 等）的审批卡在无人值守环境挂 600s**——`/agent/approvals` 现场铁证（pending mergeImages，"Changes state"），答掉审批回合立即继续；③ **lldb Task 探针是伪信号**（健康 Debug 实例同样 suspended|enqueued——0.8.55 记录的判定手法作废，判定改行为级：send 后看回合是否真的跑）；④ 两个修复：`approvalHost` 对**文件/作业类工具返回 nil**（审批记忆不再被当前页面 host 污染成站点桶——"Always on site"语义错误 + 自动化环境挂 600s 的温床）；agent-eval/zombie-repro 的 install_profile **预置审批 allow 政策**（评估族 sideEffect 工具，restore 时逐个 remove）。修复后 repro 两轮 E16 全过、全套件不再卡死。



## [v0.8.57] - 2026-11-14
### Fixed

- 发版冒烟补产物中心探针（v0.8.57 完善）：`GET /artifacts` 结构与派生可见性断言（27/27）。
- **已知问题记档（v0.8.57）**：agent-eval E16 起全部回合超时——**主 actor 僵尸态活体**（lldb 投 `Task { @MainActor in NSLog }` 停在 suspended|enqueued、30s 未执行；0 AI request、busy 恒真、主线程 sample 空闲、全部 Task 只排队）；**0.8.56 发布基线同挂**（git stash 对照实证，非本版回归）——触发序列 E9（41KB 工具结果）→ E14（纯 HTTP）→ E16 send 后僵尸；昨天同序列 79/79 全过，日期相关。复现序列与证据链已记档，专项排查（怀疑 E9 大文本的收尾路径〔记忆抽取/脱敏〕的正则 NSRange 类异常穿 async 帧——与 0.8.55 两例同族）。

### Added

- **产物中心地基（v0.8.57 批 1）**：`ArtifactIndex` 从 Job 台账**派生**产物清单（带 artifactURL 的 Job → 分类 folder/image/video/…/data → 同路径去重取最新 → 时间降序；不另存状态，JobStore 是唯一事实源）→ 新面板 **Artifacts**（`desire://artifacts` 唤起；今天/本周/更早分组 + 类型过滤 + 现查尺寸/丢失标记 + Finder 显示/拷贝路径）+ 桥 `GET /artifacts`（kind/days 过滤）+ Agent 工具 **listArtifacts**（jobs 组，模型据此对上次批量作业的输出文件夹发起再加工）+ Jobs 面板行"产物"按钮双向跳转。live 验证：office batch → pdf 产 Converted/ → 桥端点与面板同现（截图目检）。harness 3211/0。
- **作业链 2.0（v0.8.57 批 2）**：`JobChainCore`（纯逻辑进 harness 3223/0——steps 校验、`{prev.artifact}`/`{prev.artifactDir}` 占位符替换〔目录产物规范去尾斜杠〕、推进状态机 done→下一步/failed→停链不回滚）+ `JobChainRunner`（挂 `JobEventCenter.recordTerminal` 终态自动推进；command/officeBatch/imageBatch 三类启动器；app 退出未完成链随 Job 标 interrupted）。`JobTemplate` 扩 `steps`（nil = 旧单命令模板，语义不变）；`saveJobTemplate`/`runJobTemplate`/桥 `/jobs/templates` 全支持链；kind 大小写不敏感解析。**live 三步链全通**：python3 造文件+`@@desire:artifact` 自报产物 → officeBatch 对 `{prev.artifactDir}` 转 pdf → python3 校验产物目录（三步 done、占位符解析正确）。配套 **LaunchWindowHealer reopen 自愈**：批 2 live 验证时**活体复现强杀后首启无窗**（4/8/12/20s 探针 + relaunch 依旧无窗——relaunch 是 cold start 救不了场景未建窗类）→ heal 加 (1.5) 程序化 reopen 分支（NSWorkspace open 自己 = LaunchServices 发 reopen 给现有实例 → applicationShouldHandleReopen → SwiftUI 建窗语义），复现现场验证 recovered by reopen。
- **产物再加工与发送到（v0.8.57 批 3）**：产物中心行右键新增 **Send to…**（白板/摘录/Agent 草稿——复用既有 SendTo 出口）与 **Reprocess…**（对产物文件夹起转换作业 pdf/docx 或批量修图——与作业链同一启动器，失败 toast 提示）。Remote 任务帧此前已透传完整产物路径（手机端呈现升级属 iOS 独立发版节奏）。
- **execution-e2e `--keep-going`**（v0.8.57 批 4）：一节失败不再 abort 吞掉后续全部结果（0.8.56 实测长套件尾部退化类失败轮换，abort 让相邻轮无法对照）——完整清单照常打印、退出码仍非零（CI 判定不变）。分节独立跑（--section）需各节前置自包含的大重构，留后续版本。
- What's New 刷 v0.8.57 亮点（产物中心 / 作业自动成链）；AGENTS.md 过时条目修正（多窗口 Agent 联动已于 0.8.52 实现）；i18n 9 键三语。




## [v0.8.56] - 2026-11-14
### Fixed

- **密码填充与检测同源（v0.8.56 批 4）**：PasswordFillBar 的注入片段此前按固定 selector 取"表单里第一个 text input"——`autocomplete="username"` 这一最强信号不认、搜索框/姓名框可能被误填，与检测端（打分选最优）不同源。现填充优先调 password-detect.js 暴露的 `__desirePickUsername`（同一打分器），脚本未注入时回退原 selector；打分器补 **aria-label 与 type=tel** 两个信号（无 label 的手写布局、手机号即账号的登录框此前识别不到）。roadmap"非常规字段名识别不到"缺口经核实大半已随 v0.8.8 打分制修复，本批收掉剩余边角。
- 评估修复随 live 验证（v0.8.56）：E19 的函数曾被错名遮蔽（live 跑才暴露）、E20 的视觉结果判定按线格式修正 + 坐标稳定窗（dev 实例窗口 frame 启动数秒后才恢复，900→2560 让 canvas 按钮移位）、评估期间关断会话预算（历史 MUSCLE17 残留的 500 tokens 让每个评估对话第一回合被停机）。**全套件 79/79**（E19 修图闭环 + E20 视觉点击链 live 全过）+ **强杀首启 10/10**（476-508ms）。


### Added

- **视觉点击收口（v0.8.56 批 1）**：① `captureScreenshot` 在视口长边 >1024 缩放后，把 **viewport/图片尺寸与换算系数烧进截图底部 caption 条**（`viewport 1512x850 | image 1024x576 | scale 0.677 | clickAt: viewport px = image px / scale`）——模型读图即知换算，宽窗口（全屏 1512px 漂 ~1.4x）的 screenshot→clickAt 回路恢复可信；② **clickAt 落点准星**：派发真实点击前在屏幕落点闪强调色准星环 0.6s（非激活透明浮层，用户看得见、诊断截图拍得到）；③ 工具面写明 DOM 优先/视觉兜底的切换时机与 caption 换算纪律。换算纯逻辑 `ScreenshotScaleNote` 进 harness（3183/0）。
- **性能预算接线（v0.8.56 批 3）**：① `/diag/startup` 增 `launchAudit` 字段（LaunchAudit 分段耗时+预算判定+overBudget，桥探针可读）；② 设置 › 通用 › 诊断行新增**启动性能 pill**（首窗可交互 ms vs 700ms 预算，超线黄色）；③ **ci.yml 新增 launch 预算探针**（arm64 构建后启动 app 读 firstWindowMs：>5s 硬失败、>700ms `::warning::` 标黄记趋势不阻塞——先建观测，连续两版超线再议阻塞化；数字进 run summary 可比趋势）。
- **视觉点击评估 E20**（本地 EVAL_E20=1）：canvas fixture 页（按钮只画在 canvas、故意偏离中心——DOM 点 canvas 中心必 miss）→ screenshot → clickAt（坐标从 fixture 的 document.title 读出）→ 页面状态翻转；断言视觉点击链端到端（坐标空间一致、后验标注在场、轨迹 look→click 配对）；caption 换算数学已在 harness。
- **视觉操作面补全（v0.8.56 完善）**：`clickAt` 增 `button: right`（canvas 右键菜单）与 `double: true`（双击）变体；新工具 `hoverAt {x,y}`（canvas 悬停菜单/tooltips 的坐标 mouse-move，配 screenshot 读悬停结果）；坐标 `drag` 起点闪准星（与 clickAt 同一可见性）。`clickAt` 像素后验兜底：canvas/自绘 UI 点击后 DOM 指纹不变会误报"未变化"误导模型——落点前后各抓 160px 灰度缩略图（`PixelDiff`，>2% 像素差即判 changed），进 harness（3191/0）。
- **视觉操作面再补两件（v0.8.56 完善 2）**：① 新工具 `scrollAt {x,y,dx,dy,modifier?}`——canvas 地图/画布的滚轮平移与 ⌘+滚轮缩放（JS scroll 只动文档滚动条；CGEvent 转制 scrollWheel、分 6 tick 派发）；② `clickAt` 像素后验扩展到 `drag`/`scrollAt`（坐标类动作改的是画布内部像素，DOM 指纹看不见）；③ `screenshotElement` 描述加坐标警告（特写图内坐标是元素相对的，喂给 clickAt 会错位）。





## [v0.8.55] - 2026-11-13
### Fixed

- **vision 通道两处修复（v0.8.55 批 1，修图闭环地基）**：① 工具结果预算对 dataURI 图片结果不再按 24k 文本预算截断——此前 screenshot 的 base64 一律被砍断，vision 模型解码必败；② OpenAI 兼容端点的 vision 编码此前硬编码只认 screenshot/screenshotElement 两个工具名（pdfPageScreenshot、whiteboard 自检截图在 OpenAI 端点上模型根本看不到图）——放宽为**任何** `data:image/` 前缀的工具结果都进 vision（与 AnthropicProvider 既有口径一致），文本标签随工具语义（AgentVisionResult）。
- **ImagePro 分离式修复（heal）的低频融合实参错位**（v0.8.55 批 3 探针抓到）：`healedTexture` 的调用惯例与注释公式错位——第三参数收全分辨率克隆却被当"模糊克隆"用，实际算的是"模糊克隆×(模糊原图/全分辨率克隆)"；小笔刷靠局部性（比值≈1）掩盖，新 contentfill 的大比值直接花掉。修正为公式本义 healed = 全分辨率克隆 × (模糊原图/模糊克隆)——**修复刷现在保留克隆纹理细节**（此前输出偏糊）。顺带修 CI 产出位图与 CG 位图字节序/色彩空间不一致的混读（统一 normalize 成 RGBA 再算比值）。


### Added

- ImagePro 液化变形工具：推挤/膨胀/收缩三模式画笔（软边位移，随笔画逐段应用），工具轨新入口 + 命令 API `liquify`（AI 可驱动）
- ImagePro 透视校正：命令 API `perspective` 传 4 角拉直变形区域（CIPerspectiveCorrection）
- ImagePro 工具面文档：editImage 工具描述补 liquify/perspective 两个 action（Agent 自动可见）
- ImagePro `editImage` 新增 **lookImage** action（v0.8.55 批 1）：把画布渲染成图片**裸返**给模型（vision 输入，与 screenshot 同通道）——mode：`canvas` 当前合成 / `layer` 活动图层 / `before` 原图锚点 / `compare` before|now 同高并排（自检用）；`maxSide` 控长边（默认 1024）。editImage 工具描述同步写入"看 → 修 → compare 自检"反盲修工作流。配套：`ImageLookCompare`（并排拼图 + 等比缩放，Foundation/CoreGraphics 进 harness 3165 项）。
- **右键"让 Agent 修这张图"**（v0.8.55 批 2）：网页图片右键直接把修图任务投递给 Agent 会话（下载带 referer → 编辑器打开 → sendMessage 注入"看 → 修 → compare 自检"闭环指令 → 面板亮出）；投递口径与菜单栏快速入口一致（deliveryTarget），无会话时 toast 提示先开一次面板。
- Agent 评估 **E19 look-image**（本地 EVAL_E19=1）：fixture PNG 走 /navigate 进编辑器 → lookImage（vision 返回）→ adjust → lookImage compare → DONE 四拍闭环；断言 vision 通道端到端——工具图片结果以 image_url part 进请求体（OpenAI 线格式）、标签随工具语义、轨迹两次 look 且结果为 data:image/。假端点按（vision part 数， editImage 调用数）四拍推进，并把 imageParts/visionLabels 记进 /requests。
- ImagePro **选区内容填充（contentfill，内容感知·简化版）**（v0.8.55 批 3）：源区纹理克隆进选区 + 原图低频亮度融合（分离式修复的区域化放大）。源区缺省自动选（选区正上方同尺寸 → 下 → 左 → 右），`source: [x,y]` 可显式指定；画布菜单新入口"内容填充（选区）"（有选区才可用）；命令 API `contentfill`。诚实边界：平滑/规则背景（天空、墙面、纯色地面）去水印/去杂物可用，复杂纹理不做 patch 级合成。探针 `tests/imagepro-contentfill`（4/4：水印替换/选区外不动/边缘平滑/显式源区）。
- **AI 批量修图值守**（v0.8.55 批 4）：新工具 `lookImageFile`（图片**文件**渲染成 vision 输入，与 screenshot/lookImage 同通道）+ `batchEditImages` 新增 `adjust` 内联参数（AI 看 1-3 张样张定参后整文件夹进后台 Job——成本与样张数成正比而非文件夹大小，工具描述写明推荐流程）。配套 `ImageAdjustParams.from(looseJSON:)` 宽松解码（缺键/多余键/字符串数字都认，过 clamped 钳制；进 harness）。
- 启动无窗自愈加一档探针（4/8/12s → +20s，慢机器上多窗恢复可能超 12s 误触发重启）+ LaunchAudit 面包屑（noWindow@Ns / heal.orderFront / heal.relaunch / heal.giveUp）。10/10 强杀验证与 E19 一起排在 dev 实例可用时（v0.8.52 窗口 2.0 后无复发记录，残余路径先观测）。
- What's New 刷 v0.8.55 亮点（Agent 看图修图 / 液化·透视·内容填充 / 批量修图 / 底层修复）；新增 8 条文案三语。






## [v0.8.54] - 2026-11-12
### Fixed

- ImageEditorRaster 内存访问安全（编译器指出的潜在越界）：`healedTexture` 的 CGDataProvider 字节指针可选解包补齐、输出位图改走 CGDataProvider+CGImage 显式构造（CGContext 无 dataProvider 属性）、`var mask` → `let mask`；`ImageProFilter.swift` 里 emboss 的错误三元表达式（CIConvolutionRGB9Vertical 不存在）修正为 CIConvolutionRGB3X3。
- ImagePro 专项编译安全修复：`healedTexture` 的 CGDataProvider 字节指针可选解包补齐、输出位图改走 CGDataProvider+CGImage 显式构造（CGContext 无 dataProvider 属性）、`ImageProFilter` emboss 的错误三元表达式修正（CIConvolutionRGB3X3）、`dom-tools.js` 曾被补丁脚本截断为 0 字节（open('w') 先于求值）——已从 git 恢复并改"先算后写"。


### Changed

- What's New 刷成 v0.8.54 亮点（ImagePro 专业版 / 色阶与色彩平衡 / 书签栏终于跟上了 / 处处可发送）；新增文案三语。
- What's New 的 ImagePro 段补充图层组/逐层翻转/13 专业滤镜；新增 9 条文案三语（图层组操作 + 逐层翻转）。


### Added

- ImagePro 专业版（v0.8.54 批 1–4）：① **混合模式 7→17 种**——CG 原生支持的全量（Color Burn / Soft Light / Hard Light / Difference / Exclusion / Hue / Saturation / Color / Luminosity 等），按专业编辑器惯例分六组；旧的 cgBlendMode 映射去重移入 enum。② **交互式曲线编辑器**——RGB 总曲线 + R/G/B 分通道标签页，拖拽控制点（x 保序）、点击空白添加、双击移除；直方图背景（活动图层位图计算）；数据写入既有 `curvePoints` / `curveRed/Green/Blue`（每通道 CIColorCube 32³），实时预览走既有 `setPreview(adjust:)`。③ **图层蒙版**——非破坏 per-layer mask（灰度位图存 `ImageEditorDocument.masks`，白显示/黑隐藏）：合成时 mask 亮度乘入图层 alpha；蒙版画笔（`paintOnMask` 开关 + `paintMask(at:radius:gray:)`）；图层面板右键 Add/Remove/Invert Mask + theatermasks 指示器；蒙版随 Snapshot 进历史/可撤销。④ **色阶 UI**——黑场/gamma/白场三滑块（gamma 调整 CIToneCurve 中间调 y = 0.5^(1/gamma)）；⑤ **色彩平衡**——R/G/B 三通道独立偏移（CIColorMatrix 通道 alpha 向量）。
- 图层组与逐层翻转（v0.8.54 批 3）：① 图层组——`ImageEditorLayer.groupID` + `LayerGroup`（名称/折叠/可见）随 Snapshot 进历史；面板组头行可折叠/整组显隐/重命名/解散；删除组内最后一员自动解散空组；组不可见时成员从合成剔除（单层 isVisible 不动）；② 逐层翻转（水平/垂直，翻转位图 + 取反 offset），canvas flip 翻全部的既有行为不变；③ 层右键新增 Flip Layer Horizontal/Vertical 与 Move to Group 子菜单；面板工具栏 Group 按钮把活动层纳入新组。
- ImagePro 深化二批（v0.8.54 专项继续）：① **修复画笔增强**——heal 从"纯克隆"升级为**分离式修复**：克隆源纹理 + 目标低频亮度比值融合（保纹理保光照，减少复制感）；② **Stamp Visible（盖章可见）**——把全部可见图层合成结果作为新图层置顶，不动既有层；图层面板右键可见。两者都在 ImagePro 专项清单内（专业工作流补全）。
- ImagePro 专业工作流补全（v0.8.54 专项二批）：① **修复画笔增强**——heal 从"纯克隆"升级为分离式修复：克隆源纹理后把目标低频亮度比值融合回效果（保纹理保光照，减少复制感）；② **Stamp Visible**（盖章可见）——全部可见图层合成结果作为新图层置顶，不动既有层；③ **图层导出 PNG**——行右键导出（含该层效果与蒙版、透明背景）；④ 复制图层**蒙版一并复制**；⑤ **渐变映射**——按亮度映射到渐变色（CIColorMap），暗部/亮部双取色器 + Sunset/Deep Sea/Violet/Retro 四个双色调预设，实时预览随既有管线；⑥ 图层组、逐层翻转、斜切、选区扩张/收缩（批 3 同内容提交）。





## [v0.8.53] - 2026-11-12
### Added

- 书签 2.0（v0.8.53 批 1）：① 书签栏**多级文件夹**（递归子菜单直达任意层级，空文件夹灰显）；② **拖拽排序**——拖到兄弟行 = 同层重排、拖到文件夹 = 移入（跨层走既有 move API，防自套用 `canMove` 守卫）；③ 文件夹菜单**「打开全部（N）」**（递归收集、后台标签打开）；④ **中键后台打开**（本地事件监视器 + 行 frame 命中，与标签栏中键同款）；⑤ 宽度不足收进**「更多书签 ⌄」溢出菜单**（容量分割纯逻辑 `BookmarkBarTree` 进 harness）；面板侧多选「移入文件夹」此前已有（0.8.25 批量模型），无需改动。
- 右键补齐最后两项（v0.8.53 批 2）：链接右键 **「Download Linked File」**——复用 `downloadFile` 的台账式下载引擎（下载面板暂停/恢复/进度/通知全复用，http/https 才出项）；**「Copy Link Text」**——`willOpenMenu` 探针取锚点文字（`closest('a').innerText`），取不到不出项。
- 发送到…推广（v0.8.53 批 4）：历史行、书签行、下载行右键统一出现「发送到…」子菜单——**白板**（note 块带 Markdown 链接/文件名+路径）、**摘录**（链接型收集：url 即正文）、**Agent**（草稿收件箱带中文本地化提示词）。复用 `SendTo` 统一入口（白板 note / 摘录链接 / 草稿），不新增存储形态。
- 死链检查值守流水线（v0.8.53 批 4）：`ScheduledTask.builtin` 新增 **bookmarkLinkCheck**——到点全量检查书签（≤300 条、上限 10 分钟），报告进 lastResult；**有死链才发 routine 通知**（前 3 条带原因），无异常保持沉默（复用通知分级）。

### Changed

- 破坏性 E2E 统一多实例守卫（v0.8.53）：新增 `tests/e2e_guard.py`，execution/session-recovery/multi-window/closed-window/release-smoke 五个套件跑前强制校验——**多实例或"运行的是用户已安装版（/Applications）"一律拒绝执行**。事故背景：全量回归在 MUSCLE12A 两次中止，根因是用户同时打开了正式版——两个同名实例让 AppleScript/AX 目标歧义、且共用同一份用户数据互相覆盖会话；此前"12→4 标签"疑团同源。
- 执行肌肉套件健壮化（v0.8.53 回归）：① `setChecked 读回` 断言剥离 action 工具的 `[verify]` 后缀（v0.8.25 动作后核验引入后该断言就一直按旧口径误报）；② `listTabs/pinTab/listTabs 复查` 失败时输出实际工具结果与 fixture_idx（本轮定位用）；③ 桥调用加幂等重试（GET 与 /agent/new）、stdout 行缓冲（硬退出不丢已打印检查项）；④ 回归结论：v0.8.52 代码全量 190 项 **189✓**，唯一 ✗ 为 page-watch 跨线告警的时序断言（相邻 listPageWatches 检查证实告警已触发并记录，产品行为正常）；MUSCLE12A 前两次中止为双实例环境事故（见上批守卫），单实例下 12A/12B 全过。
- 成本感知路由 2.0（v0.8.53 批 3）：① 路由策略加**激进档**——成本感知开启时可选「无长度限制」（无工具流量的纯文本回合全走免费本地模型；设置页在成本感知下显示该开关，`/ai/routing` 增 `aggressive` 字段）；② **本地失败回退云**——本地流抛错且什么都没流出来时自动回退云（与备用档案 failover 同口径：已流出正文不重试），`onDecision` 如实切回 Cloud 徽章；③ 决策矩阵纯逻辑扩展进 harness（激进四用例：长文本/上下文超限/工具粘滞/关闭对照）。



### Fixed

- 回归排查四修（v0.8.53，不做新功能）：① 离屏快照宿主（工作区面板 snapshot）误创建**会自注册的 TabManager**——每次拍快照留一个无 key 的幽灵 manager 混进窗口列表/15s 落盘，改 headless 实例；② **索引启动自愈**——0.8.51 的重复键缺陷会在磁盘上留下脏数据：`session-index` 去重并剔除无会话文件的 key，`window-index-v2` 按 sessionKey 去重（协调器初始化时执行）；③ **首窗采纳改为"你最后在用的那扇窗"**——旧逻辑取索引顺序最后一个（= 退出时的注册顺序），多窗口下经常不是最后活跃的那扇；现在优先读 `window-index-v2` 的活跃/最近活跃用户窗口；④ **Jobs 启动清扫**——进程重启后残留的 running/queued 作业标 failed（"被应用重启打断"），`.command`（自带 interrupted 收口）、`.paused`（下载要跨重启）、待审/待批例外；`pendingDeletions` 的 `Dictionary(uniqueKeysWithValues:)` 同步改为逐条覆盖（同族重复键 SIGTRAP 预防）。
- 双击工具静默失真（v0.8.53 回归全量套件抓到）：darwin 27 上经 `NSApp.sendEvent` 注入的 trusted clickCount=2 序列**不再被 WebKit 合成 dblclick**（fixture 页两次实证：工具报 "Double-clicked" 而页面事件日志无记录；实现自加入以来未改动，属 OS 演进）。修复：发序列前装 document 级一次性探针，发完读计数——真触发了就照旧；没触发就在同一元素上补发合成 dblclick（detail=2、bubbles）并在结果里如实说明"trusted 事件未产生 dblclick，已补发合成事件（要求 isTrusted 的处理器不会触发）"。
- i18n 对账清零（v0.8.53 回归，新增脚本级对账口径：源码字面量键（去转义/去插值）逐一对照三语目录）：补齐 10 个缺失键的三语——`Tool chain`/`Tool chain finished`（0.8.51 批 2 漏）、分发条的 "Copy as a Markdown code block"/"Save this output to Excerpts"/"Send this output to the whiteboard"、`JobControl` 的批量取消提示、DPP Studio 提示、视频剪辑器重开提示、批量下载/摘录起草两条中文长文案的英文与繁体。



## [v0.8.52] - 2026-11-11
### Changed

- 多窗口恢复套件补窗口探针（v0.8.52 批 4）：`/diag/windows` 的 windowIndex/restoreMode 断言、`/windows/organize` 非法模式报错、`/windows/focus` 命中窗口；窗口创建/恢复主链路仍由 AX 驱动的双窗/整窗重开 E2E 覆盖（10/10、8/8）。已知环境限制：应用不在前台且系统拒绝激活时，AX「新建窗口」不会生效——套件在此环境会停在新建窗口一步，属既有 CI/激活限制而非产品回归。

### Fixed

- 多窗口索引重复键崩溃（v0.8.52 批 1 的自伤，批 2 E2E 抓到）：SwiftUI 场景重建会同时存在两个同 sessionKey 的 manager，`persistWindowIndex` 用 `Dictionary(uniqueKeysWithValues:)` 建旧快照表时直接 SIGTRAP（三份崩溃报告实证：persistWindowIndex → Dictionary.init trapping）。修复：注册时同 key 只保留最新 manager；`session-index` 与 `window-index-v2` 写入均按 key 去重；旧索引读取改为逐条覆盖（字典合并），不再会因重复键崩溃。

### Added

- 多窗口会话恢复（v0.8.52 批 1）：窗口升级为一等公民。① 新增 `WindowSnapshot` + `window-index-v2`（sessionKey / frame / 角色 / 是否活动 / 最近活跃时间 / 标签数 / 最小化），与旧裸 key 索引并行写（旧版本回退可用）；② **正常退出也恢复全部窗口**（此前只有崩溃路径补开、且只恢复首窗）——首窗采纳最近会话后，其余窗口按快照逐个 `openWindow` 复活，标签/选中/URL 原样回来；③ **窗口位置持久化**（此前全仓无 frame 落盘）：恢复时按可见屏幕裁剪、同位置窗口阶梯错开，并在 SwiftUI 晚到的级联排列之后持续校正 ~4s；④ 恢复计划纯逻辑 `WindowRestoreCore`（角色过滤 / 空窗与无会话文件过滤 / 崩溃恢复上限 5 窗 + 7 天年龄过滤 / 多屏裁剪 / 阶梯分配）进 harness；⑤ 恢复策略设置 `windowRestoreMode`（all/activeOnly/off，默认 all，UI 随批 4）；⑥ `/diag/windows` 增加每窗 frame/最小化/`windowIndex`/`pendingRestore`/`restoreMode`；⑦ 自愈：10s 内仍有排定窗口未被认领则补开一轮（最多 3 扇）。验收：新增 `tests/multi-window-restore-e2e.py`（两窗→退出→重启→标签/URL/frame 全对→清理）10/10；崩溃恢复套件 3/3；harness 3114/0。
- 窗口操作面（v0.8.52 批 2）：① **整窗快照** `ClosedWindowStore`——用户关窗时记录标签集 + 窗口位置（cap 20），退出流程或 SwiftUI 场景重建误发的 willClose 会延迟 1.5s 复核（终止中/窗口仍活着就不记）；② File 菜单新增「Reopen Closed Window」，且 **⌘⇧T 在本窗标签队列为空时回退整窗重开**（Chrome 语义）；恢复 = 新窗口装载快照（写会话文件后 `flushSync`，否则 500ms 防抖窗口内开窗会读到空文件——实测踩过）；③ 「最近关闭」面板新增 Windows 段：整窗恢复/删除，标题带标签数与相对时间；④ 标签右键新增「Move Tab to Window」子菜单（新窗口 / 指定窗口，与拖拽同一条迁移路径，保留 history 与挂起状态；顶栏与侧栏两个菜单一致）；⑤ 标签切换器支持**跨窗口搜索**：输入搜索词时列出其他用户窗口的标签（胶囊标窗口标题），回车/点击跳转激活目标窗口并选中该标签。验收：多窗口恢复 E2E 10/10、整窗重开 E2E 8/8。
- 多窗口 Agent 与窗口整理（v0.8.52 批 3）：① `listWindows` 改为列出**所有用户浏览器窗口**（括号 id、标题、标签数、是否活动、frame），并明确该 id 可作 `window` 参数用于 navigate/switchTab/readTab/focusWindow/moveTabToWindow；窗口解析扩展为 session UUID 前缀 / `session-<uuid>` / 既有 agent 会话短 id 三种写法。② 新工具 `focusWindow`（激活置前）、`moveTabToWindow`（源/目标窗口、按 index/tabId/标题选标签、目标落点可选；与拖拽同一路径，保留 history 与挂起状态；源窗搬空自动关闭）。③ 新工具 `organizeWindows`：`mergeAll`（其他用户窗口标签并入本窗）/ `dedupe`（跨窗 URL 去重、保留最先出现）/ `onlyHost`（本窗只留指定站点）/ `splitBySite`（按站点拆成多窗，需 agent 绑定窗口）；标签总数 >60 自动进 Jobs 台账（进度 = 已处理标签数，完成会话备注 + 通知）。④ 桥端点 `/windows/focus`、`/windows/move-tab`、`/windows/organize` 与工具同源。⑤ 工作区与归档会话支持「开新窗口恢复」：工作区保存时记录窗口 frame，恢复可选替换当前窗或开新窗（新窗按保存位置）；归档会话同理（`archivedSession(named:)` 读取不落盘）。
- 浏览器基础收口（v0.8.52 批 4）：① 链接右键新增「Open Link in New Private Tab」（无痕标签直接打开，不污染当前会话）；② 选区右键新增「Search with…」子菜单，可指定 Google / DuckDuckGo / Bing / Baidu 搜索选中文字（默认引擎一行仍在）。③ 设置 ▸ 通用 ▸ 启动新增「Windows」三档：全部窗口（标签 + 位置）/ 仅上次活跃窗口 / 不恢复窗口（与 `windowRestoreMode` 同源）。④ 新增文案 21 条三语；What's New 刷成 v0.8.52 亮点（多窗口原样回来 / 整窗重开 / 标签跨窗 / Agent 管窗口）。





## [v0.8.51] - 2026-11-11
### Fixed

- 服务档案悬空指针自愈（v0.8.51 回归发现）：`aiActiveProfileID` / 旁路 / 评审 / 备用档案指向已被删除的档案时（临时档案清理或档案表快照式还原都会留下），此前活动指针一直悬空——设置页没有选中项、有效档案悄悄回落到第一个；现在启动加载档案表后校验四个指针，活动档案落到第一个并写回（init 赋值不触发 didSet，显式落盘），其余悬空指针清空。回归套件的"找不到活动档案"前置因此消失。

### Added

- 工具链 `runToolChain`（v0.8.51 批 2）：一次调用按顺序跑最多 10 个工具（每步走与普通调用完全相同的路径——标签租约/动作后核验/观测缓存失效照常生效）。参数支持变量 `$prev`（上一步结果原文）、`$prev.field`（上一步结果是 JSON 时取字段）、`$n`（第 n 步结果），字符串值里整值或混排都可；`onError=stop`（默认）失败即停且整体以 `Error:` 开头，`continue` 跑完并逐项报告；`background: true` 进 Jobs 台账并立刻返回 job id（完成会话备注 + 通知）。嵌套调用被拒（`__chainDepth` 哨兵，不依赖可变状态）。调试面 `POST /diag/tool-chain`（DEBUG）；E2E 14/14（顺序执行/两种失败语义/嵌套守卫/后台 Jobs），核心替换与摘要进 harness。
- 工具使用统计可脚本读取（v0.8.51 批 3）：`GET /agent/tool-stats[?sinceDays=N]` 与统计页/能力页同源（`ToolUsageStats.derive`，从已存盘会话派生），返回 totals 与按调用数降序的逐工具 calls/failures/failureRate/averageMs；伴随诊断面 `POST /diag/tool-timeout-probe`（DEBUG，可指定超时与工作时长验证竞速语义）。
- 标签批量（v0.8.51 批 4 浏览器基础）：标签右键新增「复制全部标签链接」子菜单——Markdown 列表（标题里的方括号转义、URL 含括号时目标用 `<…>` 包裹）与纯 URL 列表（一行一个）；跳过空/`about:blank`/`desire://newtab` 占位标签，**无痕标签的 URL 不批量导出**。补齐「关闭左侧标签」（此前只有关闭其他/关闭右侧），顶栏胶囊与侧栏标签栏同菜单。桥：`GET /tabs/links?format=markdown|plain`（含 skippedPrivate 计数）、`/tabs/resources/action` 增加 closeOthers/closeLeft/closeRight（`index` 可选，默认选中标签）。纯渲染 `TabLinkList` 进 harness。
- 工具结果一键分发（v0.8.51 批 4 融合）：Agent 工具结果卡（展开后）与工具箱输出区统一出现分发条——**发到白板**（笔记块，标题=工具名，白板按当前会话归属）、**存为摘录**（复用 `.webSelection`，来源=当前页面标题/URL 或工具箱）与**复制 Markdown**（`### 工具名` + 围栏，JSON 自动标 `json`，围栏比内容里最长反引号多一个，超 20k 显式截断）。图片结果不进文本出口；分发条是 Primitive（不直接持有 store，白板/摘录走回调）。纯载荷构造 `ToolResultDispatch` 进 harness。
- 批量纯工具（v0.8.51 批 4 替人干活）：工具箱新增「批量工具」页（文件批）——**批量正则替换 / 批量哈希（MD5/SHA-1/SHA-256/SHA-512）/ 批量编码转换（UTF-8、UTF-16、GB18030、GBK、Big5、Shift-JIS 等）**。选文件或文件夹（目录非递归展开，上限 500），**源文件永不修改**：输出写到源文件旁带后缀的新文件（`.batch` / `.<目标编码>`），或指定输出目录；哈希只出摘要不落盘。逐文件执行、进度与回执进 Jobs 台账（失败逐条可见、`/jobs/cancel` 与 `POST /tools/batch/cancel` 可取消）。Agent 工具 `runBatchTool`（立刻返回 job id，完成会话备注+通知）与桥 `POST /tools/batch`、`GET /tools/batch` 同源，参数解析共用 `BatchToolCore.parseRequest`。



### Changed

- 工具目录 3.0（v0.8.51 批 1）：Agent 工具已 284 个，系统提示词里的逐工具索引（28.8KB/回合，每回合都付）改为**按域分组的摘要**（16 组、1.7KB，压缩到 6%），完整定义由新元工具 `listTools` 按需展开（无参列组；`group=` 列该组全部工具；`query=` 按名称/描述搜索，驼峰拆词命中优先、返回参数签名与必填标记）。子代理等小工具集仍用逐行索引。调试面：`GET /agent/tool-catalog`（两种渲染的精确体积/压缩比/分组）、`GET /diag/tools-section`（真实 `<tools>` 段）、`GET /diag/list-tools`（DEBUG）；验收：空结果走"成功但为空"（非 `Error:`）。
- 工具执行策略（v0.8.51 批 3）：① **结果预算**——单工具结果默认上限 24k 字符，超出时在尾部追加显式截断标记（含省略字数与"缩小查询/用 limit/offset/改用 job 型工具"的指引），不再静默把大段内容塞回模型；读文件/文档/日志类工具按表声明更大预算（readFile/readURL/readPdf 64k、getPageHTML/runCommand 48k 等），不让统一上限砍掉既有能力。② **超时分级**——普通工具 120s 兜底竞速（超时返回 `Error: timed out after 120s`，工具本体若在后台跑完只记日志、结果丢弃），长任务型工具（runCommand、download*/researchBrief、waitFor*/spawnSubagent 等以及名字含 batch/export 的）**不套超时**——它们本就会立刻返回 job id 或自带等待参数，误判超时比慢更糟。③ **取消传播**——`execute` 入口与工具链每步之间检查 `Task.isCancelled`，回合取消后不再启动后续工具/步骤。E2E：`tests/tool-policy-e2e.py` 8/8（超时触发且不等工作完成、正常路径不误伤、统计端点口径）。
- What's New 亮点刷成 v0.8.51（工具找得到也串得起来 / 有边界可取消可度量 / 批量活一直跑），本条目的 18+8 个新文案三语（en / zh-Hans / zh-Hant）已补齐。
- 工具统计卡加排序档（v0.8.51）：调用最多 / 失败最多 / 最慢三档（纯函数 `ToolUsageStats.sorted`，视图与统计口径同源）；失败档按失败次数优先（1/1 的 100% 不会压过 40 次失败），耗时档把无耗时样本排最后；条形归一化改为按当前列表最大调用量。





## [v0.8.50] - 2026-11-11
### Added

- 研究简报（v0.8.50 批 1–3）：给一个题目，后台在**非持久会话**里检索（Bing/DDG/百度 HTML 解析）→ 抓取 → 每源阅读 → 按模板成文，交一份带引用的 Markdown 简报。硬约束：正文 `[n]` 与来源一一对应（越界引用丢弃并计数）、引文与源正文**逐字核验**（不匹配标 ⚠️ 并计入说明）、无出处的结论必须标注；抓取失败/登录墙/超时/正文为空逐项归因。产物落 `Application Support/Desire/ResearchBriefs/<id>/`（meta/brief.md/sources.json），完成自动复制到 `Downloads/Research/`，进 Jobs 台账 + 完成通知 + 会话备注。工具 `researchBrief`（start/status/list/cancel/export/toexcerpts）与桥 `/research/briefs*` 同源；支持 `urls` 直接研究指定页面（跳过检索）。离线 E2E：本地 fixture 站 + 假 OpenAI SSE，18/18（含伪造引文/越界引用/无出处列表项/登录墙/交付物/摘录回填，测试后自清用户数据）。
- 研究简报的可见入口（v0.8.50 批 4）：`desire://research` 研究页（左列新建 + 历史，右列正文/来源/操作：导出、在访达中显示、删除、运行中可取消；未选中时自动展示最新一份）；斜杠命令 `/research <主题>`（无参打开研究页）；三语键与 What's New 同步（"来自真实网络的研究简报 / 引用可以真的去核对 / 交到手里的产物"）。



## [v0.8.49] - 2026-11-11
### Changed

- 诊断包带上主线程停滞证据：`health/last-stall.json` 与最新一份 sample 栈以 `runtime-health.json` / `runtime-stall.txt` 随包导出，"没有崩溃报告的卡死"可以直接带走排查。

### Added

- 崩溃韧性（v0.8.49 批 1）：会话快照带上一份备份（覆盖前留 `.bak`，主文件损坏时自动回退）；启动无窗自愈（4/8/12s 探针 → 把已存在的窗口带回 → 仍无则保留参数重启一次，计数防循环）；桥新增 `GET /diag/startup`（异常退出标志/窗口与标签数/首窗耗时/自愈计数/最近停滞）。
- 主线程健康监测（v0.8.49 批 2）：2s 心跳 + 后台 watchdog（10s 无心跳判定停滞，fault 日志 + `health/last-stall.json` + 尝试 `sample` 抓栈，Hardened Runtime 下抓不到只标记）；全局 ObjC 异常探针（reason + 栈进统一日志，VideoPro 局部探针退役）；Agent 面板新增被中断回合的「恢复」提示条；`POST /diag/simulate-stall`（DEBUG）可复现。
- 字幕闭环（v0.8.49 批 3）：VideoPro 导入 SRT/VTT/ASS → 按 cue 批量建**可再编辑**的文字片段（重叠 cue 跳过并计数），文字轨一键导出 SRT；命令 API `addsubtitles`/`exportsubtitles`，桥/Agent 同一路径；字幕文本解码补 GB18030 兜底（中文 SRT）。批量剪辑新增「仅音频」（视频 → `Audio/*.m4a`，concat 时输出 `merged.m4a`）；导出预设（高度/仅音频）跨会话记忆。
- 挂起标签可恢复（v0.8.49 批 4）：挂起瞬间记住滚动位置，URL 重载回退路径在 didFinish 恢复（interactionState 路径由 WebKit 自带）；占位页改本地化文案（站点标题 + 点击恢复）。启动时"上次没有正常退出"不再弹阻塞 NSAlert（恢复 toast 已带标签数），只留日志。
- 主线程停滞的用户可见面（v0.8.49 批 4 收口）：体检页新增「主线程健康」检查（最近一次停滞时长/时间/是否抓到栈）；上次运行有停滞时启动给一次非阻塞提示（同一记录只提示一次，24h 内有效）；诊断包带 `runtime-health.json` / `runtime-stall.txt`。





## [v0.8.48] - 2026-11-10
### Fixed

- VideoPro 导出引擎两修（E2E 暴露的既有 bug）：① 无转场/旋转的直出导出必然崩溃——无 videoConfig 时给 setVideoComposition: 传默认 Configuration 是空壳（renderSize 零/frameDuration 无效），AVFCore 抛 ObjC 异常且穿 async 帧直接杀进程（崩溃报告 __cxa_throw 实证）——现在只在真需要 composition（转场/缩放/文字烧录）时构造并显式填全字段；② 合成自然尺寸探测的 KVC value(forKey:"naturalSize") 在占位 segment 上抛 valueForUndefinedKey 同样杀进程——改类型化 track.naturalSize；③ 命令层在主 actor 上 await 导出与引擎回主 actor 更新进度互等死锁——导出 hop 出主 actor 执行。
- 三处定时器回调 MainActor.assumeIsolated 的 PAC 崩溃（剪贴板轮询/标签自动刷新/阅读进度采样——崩溃报告 SerialExecutor EXC_ARM_DA_ALIGN 实证，环境抖动下定时器回调偶发非主线程 fire）——全部改为 Task @MainActor 跳帧。
- 插件启停勾选真正生效（用户实测"勾选没作用"）：① 停用的插件的 declarativeNetRequest 规则此前继续在 WebKit 里拦请求（只有卸载才清规则集）——启停现在热插拔 DNR 规则（停用摘下全部 controller 的挂载、规则数据保留重启用直接挂回）；② 内置广告拦截的插件面板勾选与设置层（VideoAdBlocker.isEnabled/UserDefaults/ContentBlocker 网络规则）此前只有单向同步（设置页→插件）——面板勾停现在反向同步设置层并关掉网络层规则（勾回同步恢复），两入口等价；桥新增 POST /plugins/setEnabled（启停 + 双向同步可脚本验证）。
- VideoPro 带文字轨的导出必杀进程（规划批 1 P0）：① AVFCore 在 macOS 27.2 对「Configuration→AVVideoComposition + animationTool」组合渲染期失败（AVFoundationErrorDomain -11841，独立宿主对照实证——set 能过、export 抛）；② 空壳 Configuration（renderSize 零/frameDuration=.zero——zero 的 isValid 为 true 必须判 positive）触发 setVideoComposition: 抛 ObjC 异常且穿 async 帧（崩溃报告 __cxa_throw 实证）；③ 合成自然尺寸探测的 KVC 在占位 segment 上抛 valueForUndefinedKey 同样杀进程。本轮：导出不再崩（带文字轨导出成功出片、命令层返回 warning 提示文字暂未烧录）；文字烧录本体（AVFCore 缺陷绕行：文字片段预渲染小视频段进 composition）挪下批交付，UI 预览中文字仍可见。附带：导出加看门狗（600s 总时长/120s 无进度 → 取消导出 = failed 终态，此前挂起无终态 UI 永转）；AVFCore 拒绝时 ObjC 异常 reason 现有 unified log 记录（NSSetUncaughtExceptionHandler 探针）。
- 三处定时器回调 MainActor.assumeIsolated 的 PAC 崩溃（剪贴板轮询/标签自动刷新/阅读进度采样）——改为 Task @MainActor 跳帧。
- YouTube 再次触发「使用广告拦截器违反 YouTube 服务条款」整页（用户实测，toString 伪装已生效但仍中招）：从线上 player/页面 bundle 里扒出检测套件（页面侧 WJF → 16 探针）定位到真触发器——`j.s_` 探针用一条带 `adPlacements`/`playerAds` **真实非空数组**的 canary JSON 重新 `JSON.parse`，再与页面自持的对象做深度比对；旧 json-prune 的「解析时删键」在任何形状判据下都必然比对失败（canary 与真实响应同形）。**重写 yt-json-prune**：不再 hook `JSON.parse`（也不再全局伪装 `Function.prototype.toString`）；改为 DOMContentLoaded 时原地剪内嵌 `ytInitialPlayerResponse` + 包装 `fetch`（只认 `response.url` 匹配 `/youtubei/v1/player` 的真实响应，data:URL 伪造 url getter 的 canary 原样放行），包装函数用 bound function 形态（toString/name/length/无 prototype 与原生 fetch 一致）。配套：YouTube CSS 全部收进 `ytd-app` 作用域（探针往 body 上挂同名诱饵元素读 computedStyle，不再被隐藏）；json-prune 改为随内置广告拦截插件开关注入（此前 builtinScripts 无条件注入，关掉插件也照跑，与注释宣称的退役矛盾）；桥开的标签补齐 videoAdBlocker/contentBlocker/autoplay 配置（此前自动化标签没有视频广告层，E2E 与真人页面不同源）。验证：独立 WKWebView 宿主回放检测套件 A/B（旧脚本 m9m 判定命中、新脚本全绿）+ 应用内无痕与登录会话实测（enforcement 消失、视频正常播放、canary 完整、初始响应广告字段已剪、真广告元素仍隐藏而诱饵不隐藏）。
- VideoPro 合成/导出四修（文字烧录落地时逐层暴露）：① **转场交叠丢画面/时长错位**——所有视频片段此前插在同一条 composition track 上，而 `insertTimeRange` 是插入语义，交叠段把前段尾部推后（导出比时间线长 overlap），交叉溶解也不可能成立；改为**一片段一 track + 按时间轴切段生成 instructions**（交叠区间拆成 [前段][交叠][后段]，后段 opacity 0→1），导出时长与时间线一致、交叠帧实测 RGB 平滑过渡。② **图层 z 序搞反**——`layerInstructions` 索引 0 是最上层（独立宿主实测），文字层现在排最前、转场后段排在前段之上。③ **缩放导出画面贴角**——渲染尺寸 ≠ 源尺寸时没给图层 fit transform，视频只出现在画布左下角；现在按比例适配居中（含 90° 旋转时交换宽高算 fit）。④ **导出不覆盖旧文件**——命令层 moveItem 到已存在路径静默失败，旧导出留在原地（表现为"导出成功但时长还是上一次的"）；先删后移。另修两处文字生成崩溃：`appendPixelBuffer` 必须在 `startSession` 之后且 `finishWriting` 必须等数据源 `markAsFinished`（此前 finishWriting 抢在 requestMediaDataWhenReady 闭包首次执行前结束 session → NSInternalInconsistencyException 穿 async 帧杀进程）；生成器加 `startWriting → status == .writing → startSession` 顺序守卫与 0 字节残件自愈。
- 又一处 Timer + `MainActor.assumeIsolated` 的 PAC 崩溃（FEED 定时刷新，崩溃报告 SerialExecutor._isSameExecutor EXC_BAD_ACCESS 实证——本机长期存在的形态：定时器回调偶发非主线程 fire）：FeedFetcher、两处阅读统计计时器、Peek 浮层的活/失活观察统一改为 `Task @MainActor` 跳帧；同步取值型 assumeIsolated（插件开关判定等）与 0.25s 播放时间观察者不动（前者必须同步、后者是主队列热路径）。
- 桥 JSON 序列化遇 NaN/Infinity 会把主 actor 钉成僵尸：`/execute` 或工具返回值里出现非有限数（页面里 `Math.round(video.duration)` 在元数据就绪前就是 NaN）时，`JSONSerialization` 抛 NSInvalidArgumentException，这个 ObjC 异常穿过 async 帧后主 actor 执行器损坏——窗口照常渲染、进程活着、桥全端点超时（2026-11-10 实测定位）。修法：桥的 `json()` 统一清洗对象图，非有限数转 null（Bool 是 NSNumber 子类先判 CFBoolean），页面/工具能造出的任何 NaN 不再能打死应用。







### Added

- 视频剪辑升级为 VideoPro 独立模块（Features/VideoPro/，对齐 ImagePro 架构）：多轨时间线核心/波形/执行引擎/多轨 UI 整体迁移，新增统一命令 API（UI、桥 POST /video/edit 与 Agent 工具 editVideoPro 共用同一套动作：state/new/addmedia/addclip/addtext/split/trim/move/delete/select/setclip/envelope/transition/track/play/zoom/undo/export/save/load，时间=秒）；编辑器挂载即注册为命令目标。Agent 的 editTimeline 保持离线批式合成不变（描述澄清两者分工）。走带补齐：空格播放与 J/K/L 专业走带（连按加速/倒放，S 拆分/Delete/⌘Z⌘A/箭头/Home/End/±缩放既有）。
- VideoPro 文字烧录：文字片段不再只是时间线占位——每个文字片段预渲染成 ProRes 4444（带 alpha）小视频段，按 clip.start 叠进合成（预览与导出同源），淡入淡出直接烘进 alpha；渲染 = CoreText 逐帧（PingFang SC Semibold、白字黑描边、底部居中）。文件按**内容键**（片段 id + 文本 + 时长 + 尺寸）命名，改文案/裁剪时长自动换新文件；生成走单飞（并发请求共享同一个 Task）+ `.partial` 原子改名，中断只留残件。命令层不再返回"文字暂未烧录"的告警。
- VideoPro 多编辑器会话路由（对齐 ImagePro）：编辑器会话改为挂在标签上（进入工具页时创建、切走标签不销毁工程，此前 @StateObject 随视图销毁，切个标签工程就没了），命令 API 支持 `session=<uuid>` / `file=<工程路径>` 定向到指定编辑器（`/video/state` 新增 `sessions` 清单与当前 `session`/`file`；显式给了目标却没匹配到**报错**而不是静默改到活动工程）；桥 `/video/edit` 与 Agent `editVideoPro` 同一条路由，缺省仍打当前活动编辑器。
- VideoPro 工程自动草稿：编辑后 3s 防抖写 `.dtl` 草稿（Application Support/Desire/VideoProDrafts，键 = 工程路径 / 未命名 = untitled），崩溃或强杀后重开编辑器会出「发现上次未保存的修改」提示条，可一键恢复或丢弃；恢复后草稿即被消费，显式保存/新建/丢弃时按语义清掉（未命名工程另存为文件会同时清掉旧 untitled 草稿）。命令 API 新增 `draft {op: status|save|restore|discard}`，桥可脚本验证（E2E 含真 pkill -9 后恢复，8/8）。
- VideoPro 视频轨缩略图条：素材用 AVAssetImageGenerator 等距抽 12 帧缓存（同素材并发请求共享一个生成任务），视频片段 lane 内按源区间切帧平铺（只画可见宽度，拖动/裁边跟着重排），与音频轨波形对齐的画面预览；缩放/亮度不变，选中时提亮。
- VideoPro 素材池增强（批 3）：名称筛选、每条素材带时长与分辨率徽标、**双击素材直接插到播放头**（原按钮保留）；空工程给上手引导卡（添加素材 + 快捷键速查浮层：Space/J-K-L/S/⌘Z/⌘A/←→/Home-End/Delete，与时间线按键一一对应）。
- 新 Agent 工具 `batchTrimVideos`（批 3）：对文件夹内 mp4/mov/m4v 批量裁剪（start/end）或按名拼接（concat），走统一 Jobs 台账（立即返回 job id、逐项进度/产物/失败），底层复用 TimelineCore + 离线导出引擎；桥新增 `POST /video/batch`（与工具同一条 store 路径），产物落 `Trimmed/` 或 `Merged/`。
- 视频剪辑测试进仓库（批 3）：`tests/video-pro-e2e.py`（自包含 21 项：命令全链路/导出时长==时间线/多会话 session·file 定向/草稿/批量裁剪拼接，只开关自己创建的编辑器标签）与 `tests/video-pro-actions.py`（实现 vs Agent 描述 vs 桥文档的动作面漂移对账，静态检查）。
- VideoPro 导出产物直达（批 3）：导出完成行内加「播放 / 在访达中显示」；每次导出（UI 与桥/Agent 同路径）写一条 Jobs 台账记录（标题/时长、产物路径、失败原因），Jobs 面板可直接看到并定位产物。







## [v0.8.47] - 2026-11-10
### Changed

- ImagePro 超大图性能：画布显示合成不再"全分辨率合成+降采样"（12000×8000 实测 ~2.4s/次）——改为直接在小画布上合成，各层位图按显示比例预缩并缓存（位图一变缓存自动失效），稳态每笔编辑 ~8ms（约 300 倍），首次 ~1.7s；编辑/导出/保存仍走全分辨率链路，行为回归（事件坐标/编辑落点/导出尺寸）全部通过。
- ImagePro 超大图编辑路径第二轮优化（96MP 实测单笔 2.4s → 稳态 ~210ms）：① 画笔/橡皮拖动实时预览（等宽圆头折线 overlay，松手才烙进位图——重写时丢失的实时反馈回归）；② maskedBlend 从逐像素 Double 循环改为 CGContext 原生混合（clip 到 alpha 蒙版），蒙版转换结果按对象身份缓存且先物化成纯位图（clip 不再触发 CoreImage 渲染管线）；③ 纯矩形选区（无羽化/反选）走几何 clip，跳过整条蒙版生成+混合链；④ 选区蒙版/包围盒按 selection 内容缓存（此前每笔重建 96MB 蒙版、每帧全图扫描包围盒）；⑤ 草稿防抖改用显示级合成（全分辨率 flattened 曾以 ~600ms/次挤进连续笔画）；⑥ 超大图（>64MP）撤销深度 4→2（96MB×快照的内存压力曾把单笔拖进换页 2s+）。


### Added

- ImagePro AI 弹窗引导芯片补全：新增「Remove background」「Make a YouTube cover」预设（两行排布防溢出），与既有一键诉求一样直接交给 Agent 驱动 editImage。
- ImagePro 多编辑器命令路由（P1 收口）：每个标签的编辑器会话与标签同生命周期（不再随切走标签销毁），命令 API 支持 `file=<路径>` / `session=<id>` 定向（`/image/state` 的 `sessions` 列出全部打开的编辑器），**显式给了目标却没匹配到会报错而不是静默改到活动编辑器**——多窗口时 AI 不再可能改错文档；Agent editImage 工具同步支持定向。
- ImagePro 文字可再编辑：文字提交为自己的透明图层（规格存在图层上：文本/字体/字重/字号/颜色/对齐/行距/描边/投影/背景框），文字工具点回已有文字即重新打开编辑卡（样式与文本载入，空文本提交=删除该层）；命令 API text 支持 layer=<id> 重编辑（未给字段继承原规格，锚点保留原位），/image/state 图层带 text 标记；重编辑保留图层位移/缩放/旋转（视觉位置不变），位图被其它工具改写或带缩放/旋转烘焙后自动降级为普通像素层。AI 改字（改文案/换色/换字体）不再需要重画。
- ImagePro 渐变工具实时预览：拖动中即显示渐变效果（与提交时同一几何：线性=起点→终点轴、径向=起点圆心半径=距离；前景→背景色），此前松手前完全看不到效果。
- ImagePro 套索双模式：单击进入多边形顶点链（点击加点、拖动挪鼠标不误加点），双击/⏎/点回起点闭合，Esc 取消链且不清已有选区；拖拽仍为徒手套索（原行为不变）。预览实时画已放顶点连线 + 到光标的橡皮筋 + 起点圈标记；闭合沿用选区布尔（⇧ 加选/⌥ 减选取链首击的修饰键）。
- ImagePro 原图只读锚点：「还原全部」（Revert All）一键回到打开时的原图——原图在内存中作为只读锚点保留，任何编辑（含撤销栈被截断的超大图长会话）都有可靠退路；Canvas 菜单与历史面板底部均入口，还原本身记一步历史可再撤销；命令 API restoreall + state.originalAvailable（内容与原图一致时自动为 false，无事可做）。
- ImagePro 调整/滤镜升级为非破坏参数：亮度/对比度/曝光/色温/饱和度等与滤镜预设挂在图层上（合成时现算、带效果缓存），**参数可随时反复调、不烙进像素**——保存/导出/合成均含效果；落像素工具（画笔/形状/文字/渐变）前自动烘焙，向下合并前烘焙两层；面板打开即载入图层已有参数（微调既有调整）；命令 API adjust/filter 同语义（无选区=设参数，有选区=保持烙像素），state 图层带 adjust/filter 标记；实时预览与已落参数共存（预览临时替换、双重应用防护）。







### Fixed

- 发版后置修复：What's New 亮点未随 v0.8.46 刷新（仍是 0.8.35 的 PDF/书架三条，与 0.8.26 同类事故）——已把亮点刷成 ImagePro 内容（编辑器/AI 驱动修图/模板与视频封面，三语），随下一版展示。
- ImagePro 抠图修复（真实照片验证发现）：Vision 的 scaled mask 实际是 OneComponent32Float（'L00f'，bytesPerRow=width×4，值域 0..1），此前把 float buffer 直接包进 8-bit 灰度 CGContext——每个 float 的 4 字节被当成 4 个灰度像素，产出竖条纹 garbage 蒙版，抠图在错误区域擦除（真实照片实测：猫被斜向擦掉、背景反而保留）。现在逐像素 float→8-bit 灰度转换，真实照片抠图完整（主体/须毛/边界全部正确，四角透明），erase 与 layer 两种模式均验证。
- ImagePro 编辑器会话生命周期三修：① 切走标签再切回，未保存修改不再丢失（会话挂到标签上跨切换存活 + 打开时自动恢复未落盘草稿并提示，Revert 现在会清掉草稿——否则下次打开又"恢复"回来）；② 状态提示的延迟清理任务改为弱捕获（强捕获曾把刚关闭的编辑器钉活 2.5 秒，弱注册表里留下可被 AI 寻址的幽灵会话）；③ 会话创建从视图 body 挪到路由层（StateObject 自动闭包每次重算都会执行，曾产生僵尸会话且反复读盘）。
- 画布事件层两修：① 后台窗口首击直达画布（acceptsFirstMouse，PS/Figma 语义——此前非 key 窗口的第一次点击只用于激活窗口，画布收不到 mouseDown）；② 桥合成鼠标事件直接投给目标窗口（NSApp.sendEvent 按屏幕位置解析目标，会被浮动面板整窗截走）。
- ImagePro 图层属性撤销补齐：不透明度与图层样式（投影/描边/发光）此前不进历史——现在命令路径每步进历史（Opacity Layer / Layer Style），面板滑杆在拖动开始时记一步、拖动中的连续帧不灌历史；/image/state 图层带 style 标记。
- YouTube 整页"使用广告拦截器违反服务条款"检测弹出修复：yt-json-prune 的 JSON.parse 替换是裸 hook——`JSON.parse.toString()` 直接吐出脚本源码，YouTube 的反拦截检测第一步探这个就穿帮（实测 parseNative=false 即弹整页 enforcement）。现在用 uBO 同款 Function.prototype.toString 掩护（WeakMap 存 native 样子源码、toString 自掩、yt-anti-detect 共享同一协议），自有标签实测：换视频/刷新/延迟 25s 均不再弹检测页、播放正常。附：yt-anti-detect 补整页 enforcement 形态的清除能力（旧版只认 paper-dialog 弹窗；该脚本仍在退役状态未接线，档案保留）。







## [v0.8.46] - 2026-11-06
### Added

- ImagePro 迭代 1–2：调整/滤镜支持实时预览（滑杆即时生效，保存/导出不含预览，应用才落库）；选区支持加选/减选/交叉（⇧ 加选、⌥ 减选、⇧⌥ 交叉；命令 API select mode=add|subtract|intersect），蒙版布尔组合为像素级。
- ImagePro 迭代 3：文字升级为多行排版——字体家族/字重（常规-特粗）/对齐（左中右）/行距，支持描边（宽度+颜色）、投影、文字背景框（颜色/内边距/圆角，自动跟随对齐）；命令 API text 支持 font/weight/align/lineSpacing/strokeWidth/strokeColor/shadow/background/backgroundColor。
- ImagePro 迭代 4–5：图层面板 2.0（真实缩略图、拖拽排序、向下合并、拼合图层、锁定/解锁、右键重命名，锁定图层禁止绘制/移动）；新建文档与模板（YouTube 1280×720、Shorts/Reels 1080×1920、方形 1080、X 1600×900、微信 900×383、A4/A3 300dpi、Full HD），Canvas 菜单支持按模板改画布、自定义画布尺寸、图像尺寸，空白文档可另存为。
- ImagePro 迭代 6（部分）：图层支持非破坏缩放/旋转（合成时变换，编辑前自动烘焙）、移动工具选项加缩放/旋转/重置；支持置入图片为图层（Canvas 菜单选择文件、拖拽图片到画布、命令 place），超画布自动等比缩放并居中。
- ImagePro 迭代 7：修饰工具（克隆图章/修复/减淡/加深/模糊/锐化）。克隆支持 ⌥ 取样与对齐位移；全部用绘制/CIImage + 软边圆形蒙版混合实现（不再直接改位图 buffer），修复与克隆共用通路，减淡/加深用亮度调整，模糊/锐化用 CIGaussianBlur/CISharpenLuminance；命令 API 新增 retouch。实测克隆红块到白区、加深灰块均生效。
- ImagePro 迭代 8：新增渐变工具（线性/径向，前景→背景色，拖动定义方向，可被选区裁剪）；形状升级为 2.0——矩形支持圆角、描边支持虚线、填充与描边颜色可独立（填充用前景色）；命令 API 新增 gradient 与 shape 的 cornerRadius/dashed 参数。
- ImagePro 迭代 9：图层样式（投影/描边/发光）非破坏地应用于合成——图层面板 fx 弹窗开关与参数（投影半径/偏移、描边宽度、发光半径），命令 API layer op=style。剪影基于图层 alpha，因此样式应作用于独立透明图层（如文字图层）。实测投影向下扩展、描边环、发光染色均可见。
- ImagePro 迭代 10：从视频抓帧做封面——Canvas 菜单「Frame from Video…」选视频自动抽第 1 秒画面并作为图层置入当前画布（自动居中/超尺寸缩放）；命令 API extractframe {path,time,output} 支持任意时间点抽帧与落盘，供 AI 自动做视频封面。
- ImagePro 迭代 11：抠图/去背景接入——Canvas 菜单「Remove Background」与命令 API cutout {mode: erase|layer}，复用应用内 Vision 主体提取（ImageAICore.subjectMask/cutout），找不到主体时给出明确错误；命令 API 全面改为 async（/image/edit 与 Agent 工具均已适配）。
- ImagePro 迭代 12：画布辅助——可选网格（50 图像像素起、过密自动加倍）、中心/三分参考线，移动工具默认吸附到中心与三分线（阈值 6 图像像素），Canvas 菜单可分别开关网格/参考线/吸附。
- ImagePro 迭代 13：导出与剪贴板——导出支持按比例缩放（scale 或目标宽度），新增「复制图像」到系统剪贴板（PNG），命令 API export 增加 scale/width、新增 copy。实测 800×600 以 50% 导出为 400×300，剪贴板含 PNG。
- ImagePro 迭代 14：超大图画布显示降采样——合成超过 4096 边长时按 4096 显示（缓存按 revision），编辑与导出仍全分辨率；坐标体系保持 base，事件换算不受影响。新增事件时刻几何调试快照（evtZoom/evtOrigin/evtBase）。实测 6000×4000 显示宽度 4096、事件落点 base(1000,1000) 精确、导出 6000×4000。
- ImagePro 迭代 15（部分）：导出菜单新增「另存为…」与「恢复到已保存版本」——Revert 丢弃未保存修改、重新从磁盘加载并清空历史（命令 API revert）。崩溃自动草稿/恢复仍待做。实测：打开 800×600 图 → 填充 → Revert → 尺寸恢复 800×600、历史清空。
- ImagePro 迭代 16：直方图——检查器新增直方图页（RGB 三通道曲线，跟随编辑重算），命令 API histogram 返回三通道峰值。实测白图峰值 255、黑图峰值 0。
- ImagePro 迭代 17：快捷键扩充——X 交换前景/背景色、D 重置黑白、[ / ] 调笔刷大小（1–300），与已有工具键（V/M/L/W/C/B/E/T/U/J/G/I/H/Z）和 ⌘ 系（撤销/重做/保存/缩放/导出/复制）合并；/image/state 暴露 secondaryColor 与 brushSize。
- ImagePro 迭代 18：AI 命令补全——新增 template {name} 命令（youtube/shorts/square/x/wechat/a4/a3/fullhd 直接新建画布），editImage 工具描述同步到全部动作（模板/画布/渐变/修饰/图层样式/抠图/抓帧/复制/恢复/直方图等）。
- ImagePro 迭代 15b：自动草稿与恢复——编辑后 3 秒防抖把合成写进 Application Support/Desire/ImageEditorDrafts（按源文件路径哈希命名），保存正式文件后自动清除；命令 API draft {op: status|save|restore|discard}。实测保存草稿→改蓝→恢复→回到红色草稿像素，丢弃后状态为无。

















### Fixed

- 图片编辑器（ImagePro）可用性修复：画布改用 CGImage 直出（>=100% 最近邻、<100% 高质量）且手动缩放不再被"适应窗口"重置；裁剪工具加 8 向手柄/框内拖动/比例锁定/边界与像素吸附/尺寸标签/⏎与双击应用；工具快捷键改为窗口级监听（未点画布也可用、文本输入时不抢键）；画笔与橡皮遵守选区（含选区翻转修正）；桥导航到网页时自动关闭图片/PDF 等查看器覆盖层。
- 图片编辑器逐工具修复：移动工具改为图层偏移模型（只改 offset，不重采样、移出画布再移回内容完整，结构性操作前再烘图）；画笔/橡皮/形状/文字尺寸统一为图片像素（光标与笔触一致）；双击缩放只在抓手/缩放工具生效；套索/魔棒选区蒙版改为逐像素 maskedBlend（修填充错位/半区）、蒙版包围盒与蒙版同源；工具快捷键窗口级监听 + 画布自动夺焦（打开图片即可直接按 B/C/…，文字输入结束回到画布）；新增桥测试 path 轨迹动作与蒙版/状态调试字段。
- ImagePro 修复抠图透明底：CIBlendWithAlphaMask 读的是蒙版 alpha（灰度蒙版恒 1 → 整层不透明），改用 CIBlendWithMask + 透明背景；并检测空蒙版（全黑）按“未找到主体”报错，不再把整层擦成透明。真实照片主体验收仍待做。



### Changed

- Image editor: professional-UX pass — drag previews for arrow/line/rectangle/ellipse/mosaic and live brush strokes, brush-size ring cursor following the mouse, a per-tool parameter bar (colour, stroke width, brush size/strength, mosaic block size, text size, selection feather, crop aspect) replacing scattered controls, a status bar with per-tool hints / zoom % / image size, crop confirm bar with live dimensions, regrouped toolbar with visible selection states and undo/redo buttons, canvas panning on drag, undo/redo now interleaves destructive and non-destructive operations in true order, mosaic block size is adjustable (and no longer lands offset after zooming or flipping), a magnifier annotation tool aligned with the screenshot toolbar, and >4096px images get a downsampled display cache so the canvas stays responsive (v0.8.45)
- 图片编辑器整体重写为 ImagePro（app 内新模块）：单一坐标系统（画布/显示/底图三层变换，工具状态一律存底图像素）、NSView 事件层、图层栈（可见/透明度/混合模式）、矩形/椭圆/套索/魔棒选区（羽化/反选）、软边画笔与橡皮、形状/文字/马赛克、裁剪+比例、调整与滤镜（选区感知）、历史面板、保存/导出；新增统一命令 API（POST /image/edit 与 Agent 工具 editImage，坐标=图片像素，AI 与人工共用），旧的图片编辑器相关文件已删除。



## [v0.8.45] - 2026-11-05
### Added

- Feeds: RSS/Atom subscriptions — parse and fetch feeds (per-source failure backoff, conditional requests), subscribe from the toolbar when a page advertises a feed or by asking the Agent, manage everything in a new Feeds panel (unread badges, star, mark-read), open articles in reading mode, and see the latest unread on the new tab's Today's Reading card (v0.8.45)
- Feeds: Agent tools — subscribeFeed (first fetch included), unsubscribeFeed, listFeeds, readFeedArticles and markArticleRead; new articles land in the daily brief and trigger a routine notification (v0.8.45)
- Sync: feeds sync domain (16th, opt-in) — subscription definitions and read/star states follow the encrypted snapshot across devices; the server whitelist grows accordingly (deployment required for cross-device) (v0.8.45)
- Feeds: OPML import/export (grouped outlines round-trip), article search plus unread/starred filter chips, per-feed notification escalation to urgent (bypassing quiet hours gating), a refresh-interval picker (15 min to 4 h) and favicons in the source list; articles can also open as a plain tab without reading mode (v0.8.45)



## [v0.8.44] - 2026-11-05
### Fixed

- Reliability: launching after a crash no longer opens a window with zero tabs when the last written session was an empty (private-window-only) session — the empty session is skipped and the most recent session with tabs is adopted instead (v0.8.44)

### Added

- Books: PDF joins the bookshelf — import .pdf files (title/author from PDF metadata, first-page thumbnail cover, page count as chapters), a dedicated PDFKit reader with single/two-page layouts, per-page progress, bookmarks with text snippets, outline-based table of contents and reading stats, plus a toolbar action to save the current web page as a full-page PDF straight into the library (v0.8.44)
- Books: PDF text layer — read-aloud runs paragraph by paragraph across pages with page-following, an inline per-page translation overlay (on-device Translation.framework, cached per page and language, hideable/clearable), in-book search that jumps to the exact occurrence with a highlighted mark, and text selections become excerpts with highlight annotations persisted to annotations.pdf next to the file (external readers see them too) (v0.8.44)
- Agent: batchProcessPDFs — merge all PDFs in a folder (name order), split per page, extract a page range or rotate pages as a background job with per-file failures and retry, writing into Merged/ Split/ Extracted/ Rotated/ (v0.8.44)
- Agent: cost guidance — the usage stats page now says so when bypass calls (title/memory/self-review) are following the main model because no cheaper bypass profile is configured (v0.8.44)
- Books: the library accepts drag-and-drop imports (PDF/EPUB/TXT/Markdown/HTML/FB2/CBZ straight from Finder), cards show a format badge, the PDF reader gains a go-to-page popover (click the page counter), and PDF/other source-file formats get "Reveal in Finder" in the context menu (v0.8.44)
- Agent: searchPdf — case-insensitive search over a PDF's text layer returning page-anchored matches ([p3] + occurrence + snippet), pairing with readPdf to locate terms before reading sections (v0.8.44)







## [v0.8.43] - 2026-11-05
### Added

- Image editor: geometric operations (rotate 90° CW/CCW, flip horizontal/vertical) are now non-destructive pipeline operations instead of one-shot bakes — undo/redo works correctly and edits remain re-editable after geometric transforms (v0.8.43)
- Image editor: perspective correction — drag four corner handles on the canvas, CIPerspectiveCorrection renders the front-facing output (v0.8.43)
- Image editor: merge images — combine two or more images horizontally or vertically with a configurable white gap, short side auto-aligned; available as an Agent `mergeImages` tool writing to Merged/ (v0.8.43)
- Agent: image editing tools completed — `cropImage`, `flipImage` and `resizeImage` complete the editing surface started in v0.8.42 (v0.8.43)
- Reader: paragraph-by-paragraph read-aloud — TTS now reads the article as DOM-anchored paragraphs instead of one long stream, highlights the current paragraph and auto-scrolls to it, with previous/next controls and a position counter in the toolbar (v0.8.43)
- Reader: inline page translation — on-device Translation.framework inserts a translated block after every paragraph (8-paragraph batches with progressive rendering), cached per page and language, with show/hide and clear controls in the toolbar (v0.8.43)
- Ebooks: in-book search jumps to the exact occurrence you clicked (previously always the first hit of the chapter) in both scroll and paged layouts, the active hit gets a distinct outline mark, and result snippets highlight the matched text (v0.8.43)






## [v0.8.42] - 2026-11-04
### Added

- Image editor: EXIF metadata panel — camera/lens/settings summary, editable title/artist/copyright/description/keywords, one-click GPS removal and full metadata wipe (writes through CGImageSource without re-encoding pixels) (v0.8.42)
- Image editor: watermark panel — text or image watermark with nine-grid position, opacity, scale, rotation, tiling and colour picker; live preview; apply flattens onto the image with undo (v0.8.42)
- Agent: image editing tool family — `imageInfo` (metadata summary), `setImageWatermark` (text/image watermark with position/tile/opacity), `straightenImage` (±45° fill) and `autoEnhanceImage` (AI auto-levels + saturation/clarity/sharpen boost), all workspace-path-scoped and writing back in place or to Converted/ (v0.8.42)
- Image editor: before/after comparison — draggable split slider overlays original on the left and rendered result on the right with labelled caps and a drag handle; toggle from the toolbar (v0.8.42)
- Image editor: eyedropper — toggle from the toolbar, click the canvas to sample a pixel's hex/RGB, displayed in the status bar with a copy button (v0.8.42)
- Image editor: social media crop presets (Instagram 1:1, Story 9:16, Post 4:5, YouTube 16:9, Cover 2.35:1, Xiaohongshu 3:4) alongside the free/ratio buttons (v0.8.42)
- Image editor: edit snapshot persistence — saving writes a `.editstate.json` alongside the image with the non-destructive pipeline, so closing and reopening the same file restores the edit state; navigating back clears it (v0.8.42)
- Image editor: batch watermark — apply a text/image watermark to every image in a folder (recursive) via `batchWatermarkImages`, writing to `Watermarked/` with per-file progress and failures (v0.8.42)
- Image editor: send-to-phone — after making edits, a phone icon appears in the toolbar to render the full pipeline and push the result to the Remote inbox (kind=edited) (v0.8.42)
- Image editor: keyboard shortcut ⌘⇧E opens the export panel (v0.8.42)







## [v0.8.41] - 2026-11-04
### Added

- Image editor: non-destructive edit pipeline — adjustments and filters are re-editable operations with undo/redo (⌘Z/⌘⇧Z) instead of one-shot bakes; new controls for tint, highlights, shadows, vibrance, clarity, denoise, vignette and black/white points (v0.8.41)
- Image editor: selection tool with feathering — adjustments and filters apply only inside the selected rectangle (mask blended with the original), clear/re-drag to change (v0.8.41)
- Image editor: live luminance+RGB histogram, hold-to-compare with the original, and an export panel (JPEG/PNG/HEIC, quality, long-edge resize, copy to clipboard / save as) that renders the full pipeline (v0.8.41)
- Image editor: curve editing with draggable anchors (tap to add, double-tap to remove) and per-channel R/G/B curves rendered through a generated color-cube LUT on top of the RGB tone curve (v0.8.41)
- Image editor: named edit presets — save the current sliders + curves and re-apply them on any image from a presets panel (v0.8.41)
- Image editor: straighten tool (±45°, scaled to fill — no black corners) and precise numeric crop (exact X/Y/width/height in pixels), plus rule-of-thirds and center guides inside the crop selection (v0.8.41)
- Image editor: layers — bottom-to-top render stack with visibility, opacity, blend modes (normal/multiply/screen/overlay/darken/lighten/color dodge/soft light/difference/luminosity), move/delete, composited with alpha into save/export while staying editable (v0.8.42)
- Image editor: repair brushes — clone stamp (sample with a tap, drag to copy), dodge/burn, blur brush and sharpen brush, all stroke-based with size/strength controls and soft falloff, applied to the image with undo (v0.8.42)
- Image editor: lasso selection (drag to outline, feathered polygon mask) and magic wand (BFS flood-fill with controllable tolerance slider, contiguous mode) — both non-destructive, effects only apply inside the selection (v0.8.42)
- Image editor: .cube LUT — parse and generate 3D color-lookup tables from the current adjustments (curves, levels, contrast, saturation), so presets created in Desire can be shared with Photoshop/Resolve and vice versa (v0.8.42)
- Image editor: AI tools — auto enhance (auto levels from histogram 1% clipping + fixed saturation/clarity/sharpen boost) and subject cutout (Vision foreground instance mask isolates the subject onto a transparent background), both one-click in the toolbar with undo (v0.8.43)
- Image editor: batch edit pipeline — apply a saved edit preset to every image in a folder (recursive), optional long-edge resize, writing to Edited/ as JPEG/PNG/HEIC; runs as a background job with per-file progress and failures via the Agent `batchEditImages` tool (v0.8.43)










## [v0.8.40] - 2026-11-04
### Added

- Browser: Recently Closed is now a persistent, searchable center across windows and launches — each entry keeps its title, URL and close time, and restores into the current window with container/private context preserved (v0.8.40)
- Browser: Search Everywhere can now find tabs in OTHER windows as well, and Enter switches to that window and activates the tab (suspended tabs resume) instead of only searching the current window (v0.8.40)
- Agent: read-only tools that fail with a transient network/timeout error are retried once with a short backoff; side-effecting tools are never auto-replayed and still surface the failure for the model to adapt (v0.8.40)
- Fusion: page watches can report changes and numeric alerts into a bound Agent conversation as a compact note, so the next turn can discuss the change without the user retyping it (v0.8.40)
- Jobs: watchers now support conditions beyond completion — fail-fast, progress threshold, log keyword/regex match and periodic heartbeat — while still delivering the final terminal summary once (v0.8.40)
- Jobs: background commands can report live progress, phase, artifacts and links with `@@desire:progress|phase|artifact|link` lines; control lines are stripped from the log and the Jobs/Remote views update while the command runs (v0.8.40)
- Jobs: command logs are redacted at write and read time (Authorization/Bearer, password/api_key/token, sk-/ghp_/xox tokens) so jobs, notifications and Remote never expose credentials (v0.8.40)
- Jobs: background commands now queue when the concurrency limit is reached (high/normal/low priority) instead of failing, and `after` dependencies hold a command until its prerequisites succeed; a failed dependency cancels the dependent with a clear reason (v0.8.40)
- Jobs: commands can retry automatically with `maxAttempts`/`retryOn` (nonZero/timeout/always/never) and exponential backoff; attempts share one job id and log, and only the final result notifies (v0.8.40)
- Jobs: named command templates — save an allowlisted tool + argv (timeout/retry/priority), run it from the Jobs panel, the bridge, or with the Agent's saveJobTemplate/listJobTemplates/runJobTemplate tools (v0.8.40)
- Jobs: the center shows today's done/failed counts, success rate, average duration and top failing kinds, derived from the job ledger rather than a second stats store (v0.8.40)
- Jobs: a task detail sheet shows state, progress, exit code, output, active watch condition and the last 200 log lines, with cancel/retry/notify/open actions without leaving the Jobs center (v0.8.40)
- Remote: tapping Details on a background task opens a task sheet with state, exit code, output, active watch condition and the last part of the log, plus cancel/retry/open output — without returning to the Mac (v0.8.40)
- Jobs: Office folder batch — scan a folder (optionally recursive) and convert supported documents/images/tables/presentations to one target format under `Converted/`, with unique names, per-file failure collection and a single background job with progress (v0.8.40)
- Jobs: scheduled tasks can run a saved command template instead of a prompt — `scheduleJobTemplate` creates a recurring task that starts the template as a background job, with the usual job completion/notification pipeline (v0.8.40)









## [v0.8.39] - 2026-11-03
### Added

- Agent: background jobs are now first-class — `listBackgroundTasks`, `backgroundTaskStatus`, `watchBackgroundTasks`, `cancelBackgroundTask`, `retryBackgroundTask` and `runBackgroundCommand` let a turn start long work, end immediately, and report back when it finishes (v0.8.39)
- Agent: `runBackgroundCommand` runs an allowlisted CLI with argv only (no shell) in its own process, writes stdout/stderr to a per-job log file and records the exit code; commands survive the turn, can be cancelled or retried, and are marked interrupted after an app restart instead of pretending to finish (v0.8.39)
- Jobs: one completion pipeline — group watchers wait for ALL targeted tasks and deliver a single note + notification; `notify` respects quiet hours, `resume` can report the result in a fresh turn when the session is idle (v0.8.39)
- Jobs: batch downloads and media exports now deliver through the same completion center, so "download finished" appears once with success/failure/skipped counts and output paths; command notifications offer Open Result / Show Jobs (v0.8.39)
- Jobs panel: kind filter, watcher badges, log open, cancel/retry for commands and a "Notify" button for any running task (v0.8.39)
- Browser: running background tasks appear in the Agent input area, the menu bar quick entry and a new-tab "Running in Background" card (v0.8.39)
- Remote: a Background Tasks page lists active/recent jobs with progress, cancel, retry and open-on-Mac; terminal job notifications deep-link back to the task surface (v0.8.39)
- Bridge: `/jobs/run`, `/jobs/watch`, `/jobs/cancel`, `/jobs/retry`, `/jobs/log` and `/jobs/watches` expose the same ledger for automation and E2E (v0.8.39)


## [v0.8.38] - 2026-11-02
### Added

- Browser: "Hand Off Tabs" saves the current window as a Handoff workspace (device + time) so another Mac signed into the same account can restore it from Workspaces; available from the File menu and the Workspaces panel (v0.8.38)
- Remote: send-to-phone — right-click a page image, link or selection (and select text in a book) to push it to the phone inbox; the iOS app shows it with Open on Mac / Copy / Ask Agent, and posts a local notification (v0.8.38)
- Remote: Books, Toolbox and Workspaces pages — browse the Mac library and continue reading at the last chapter, run any of the 48 pure text tools with a generated parameter form, and restore a saved tab set on the Mac (v0.8.38)
- Remote: actionable notifications — approvals arrive with Allow/Deny actions, questions and finished turns deep-link back to the conversation; repeated frames replace the same notification instead of stacking (v0.8.38)
- Remote: offline cache and outbox — sessions, tasks, downloads, excerpts, books and workspaces stay readable offline; prompts typed while the Mac is offline are queued locally and sent in order when it reconnects (v0.8.38)
- Remote: connection strip with last-online time, pull latency and a retry button; iPad and landscape use a two-column split view with ⌘↩ to send and Esc to stop (v0.8.38)
- Remote: recent files now show image thumbnails, size and modified time; downloads show downloaded/total bytes, speed and failure reason, with Open on Mac / Copy Path actions (v0.8.38)
- Toolbox: Media Convert (MP4/WebM/MOV/M4A/MP3) and Video → GIF with custom width, frame rate and time range; both run as background jobs with progress, cancellation and output reveal (v0.8.38)
- Toolbox: Pipeline — chain pure text tools so each step feeds the next, save named pipelines and rerun them from an initial input; failures stop at the exact step and keep intermediate results (v0.8.38)
- API: `/meta/capabilities` lets the client skip domains a server does not support instead of failing them one by one; sync push/pull gain per-minute limits, a daily row/byte quota with 429 + Retry-After, and `/sync/usage` (v0.8.38)
- API: remote inbox gains `since` incremental pull, acknowledgement, per-device pending cap, stats and cleanup; `/health` now probes DB and Redis, `/metrics` exposes request counters, and every response carries `x-request-id` (v0.8.38)
- API: account lifecycle — delete account and revoke all devices (password re-confirmation), plus remote revoke-all; deleting the user cascades through sync, pairings and inbox rows (v0.8.38)



## [v0.8.37] - 2026-11-02
### Added

- Books: cross-device sync — the library, reading progress, last chapter and bookmarks now sync through a new `ebooks` domain; progress takes the furthest position instead of going backwards, bookmarks merge by id with tombstones, and books not present on this device wait as orphans until the same file hash is imported (v0.8.37)
- Excerpts: ebook highlights and notes now carry the book hash, chapter and offsets — after syncing, an excerpt on another device can jump straight back to the exact chapter with "Open in Book" (v0.8.37)
- Books: reading stats sync across devices with a max-per-day/per-book merge, so the stats sheet and reading review never double-count two devices reading on the same day (v0.8.37)
- Agent: `syncNow` and `syncStatus` tools trigger a sync and report sign-in state, per-domain errors, orphan counts and each book's reading progress, so "where did I stop on the other Mac" is one question (v0.8.37)
- Sync: the ebooks domain joins the server whitelist with smoke coverage; if the server has not been updated only that domain reports an error, other domains keep syncing (v0.8.37)
- Books: books that exist on another device but not on this Mac are now visible from the library as remote entries — pick the same file and the SHA-256 match restores their progress and bookmarks instead of leaving them hidden in sync diagnostics (v0.8.37)
- Books: highlights made on another device now appear inside the book text after sync (not only in Excerpts) — the excerpt locator is mapped back to a book highlight and de-duplicated by id or chapter/offset/quote (v0.8.37)
- Books: the library shows a sync status strip (syncing, or an ebooks-domain failure with a link to Sync settings) and a Sync now button, so a server that has not been updated is visible instead of silently skipping (v0.8.37)
- Books: deleting a synced excerpt on another device also removes the highlight it created in the book text (local highlights with a different id are left untouched) (v0.8.37)
- Browser: the new tab page gains a Continue Reading card for the most recent unfinished book, with progress, author and a synced-from-another-device badge; the section can be hidden like the other new-tab sections (v0.8.37)







## [v0.8.36] - 2026-11-02
### Added

- Books: full-chapter bilingual translation — paragraphs are translated in batches with Apple's on-device Translation framework and inserted under the originals; translations can be hidden, re-run in another target language, and are cached per book/chapter so reopening is instant, with the page layout repaginated around them (v0.8.36)
- Books: search the full text of every book in the library — the library search offers "Search inside all books", groups hits by book/chapter and opens the exact chapter with the query highlighted; the Agent gains `searchLibrary` for cross-book questions (v0.8.36)
- Books: read-aloud now highlights the phrase being spoken, keeps the highlight aligned with the page/scroll position, and offers a Voice & Speed sheet with system voices, a 0.3×–0.85× rate and a preview (v0.8.36)
- Books: click an image in the chapter to open a full-window viewer with pinch/scroll zoom, drag to pan and double-click to reset; Esc or the backdrop closes it, and local book images only (v0.8.36)
- Books: a Reading Review built from local stats, book progress and recent highlights — generate it from the stats sheet, copy it, or hand it to the Agent to write a short weekly recap; the Agent also gains a `readingDigest` tool (v0.8.36)
- Books: HTML/web books can be exported to a real EPUB 3 file — the package writes an uncompressed mimetype first, includes the OPF/nav/chapter and localized images, and re-imports cleanly as an EPUB (v0.8.36)
- Books: the library gains a "Continue Reading" card for the most recent unfinished book and a strip of recent highlights that jump back to the exact chapter (v0.8.36)
- Books: FB2 (FictionBook 2) import — title/author, nested sections become chapters, inline emphasis and base64 images are converted into a minimal EPUB inside the library so reading, search and the Agent work unchanged; fixed-layout EPUBs are detected and flagged with a scaling notice instead of silently reflowing (v0.8.36)





## [v0.8.35] - 2026-11-02
### Added

- Books: highlights and notes now live inside the book — text-offset anchors survive repagination, markings are redrawn on every page rebuild, and a Notes & Highlights panel groups them by chapter for jump, recolor, note editing and deletion; highlights still land in Excerpts (v0.8.35)
- Books: export a book's notes and highlights (or the whole library) to Markdown with chapter titles, quotes, notes and dates, or copy the current book's notes to the clipboard (v0.8.35)
- Books: Markdown and HTML files import into the library — Markdown splits by headings and renders images/quotes/lists/code blocks, HTML keeps its article structure, and relative images are copied into the book so they still render after import; `.md` files open in the reader from the address bar or drag-and-drop (v0.8.35)
- Browser: reader mode gains "Save to Books" — the extracted article becomes an offline HTML book in the library, with remote images fetched through the page's cookies/referer and rewritten locally; saving the same URL again reuses the existing book instead of duplicating it (v0.8.35)
- Books: read a chapter aloud — on-device speech follows the page as it reads, pauses/resumes, and continues into the next chapter when the current one finishes; selecting text and tapping Speak still reads just the passage (v0.8.35)
- Books: translate a selected passage with Apple's on-device Translation framework — the result appears in a card with Copy and Save to Excerpts, and language packs are handled by the system (v0.8.35)
- Books: the library gains favorites, custom collections, book/author renaming and sorting by recently read, date added, title, author or progress; books keep their own last-used font size, theme and layout (v0.8.35)
- Books: reading stats — per-day reading time and page turns with a total/weekly/streak/finished summary, a 14-day bar chart and a most-read list, shown from the library header (v0.8.35)
- Books: keyboard control — left/right arrows and space turn pages, ⌘F searches, ⌘=/⌘- change text size and Escape closes panels or the selection card (v0.8.35)
- Books: the Agent now knows the book you are reading — a `<current_book>` layer carries title/author/chapter/progress, and three new tools let it open a book at a chapter (`openBook`), list your highlights and notes (`listBookHighlights`) and save the current page's article as an offline book (`saveWebPageToLibrary`) (v0.8.35)
- Bridge: `GET /books` lists the local library, `POST /books/import-web` saves an HTML article as an offline book and `POST /books/remove` removes one (for automation and QA) (v0.8.35)
- Books: the reader's "Summarize Chapter" action seeds the Agent with the current chapter and asks it to save the summary through `addBookNote`, which lands in Excerpts as a chapter-level note (v0.8.35)





### Fixed

- Links: `desire://` is re-registered with LaunchServices on launch, and the app claims the scheme as default only when no handler exists — fixes the "no application is configured to open desire://…" dialog after updates or bundle copies; debug builds skip registration so a DerivedData copy cannot hijack the installed app (v0.8.35)


## [v0.8.34] - 2026-11-01
### Fixed

- Books: changing theme, font size or search-jumping within the same chapter now refreshes the reader — a same-path temporary HTML file was not reloaded by WKWebView; each reload gets a unique file (v0.8.34)

### Added

- Books: a library and reader for local ebooks — EPUB 2/3 (container/OPF/spine, NCX and EPUB3 nav TOC, cover, chapter navigation, progress restore) and plain TXT (UTF-8/UTF-16/GB18030 detection, chapter splitting by headings or size), with a cover grid, search, import dedupe and four reading themes (v0.8.34)
- Browser: local .epub/.txt files open in the ebook reader from the address bar, drag-and-drop or download, and `desire://books` opens the library; imported books are copied into the app's library and the original file is never modified (v0.8.34)
- Books: real paged reading — chapters are split into pages at paragraph boundaries, with a CSS 3D page-flip animation, left/right tap zones, page indicator, per-page progress and a Paged/Scroll switch (paged is the default); jumping back from a chapter's first page lands on the previous chapter's last page (v0.8.34)
- Books: in-book search across all chapters with snippets, jump-to-page and yellow match highlighting; persistent bookmarks (add/remove/jump, listed under Contents ▸ Bookmarks); a selection toolbar with Highlight, Note, Copy, Speak and Ask Agent — highlights and notes land in the existing Excerpts library (v0.8.34)
- Books: CBZ comic reading (image archive extracted and paged left/right), MOBI/AZW3 import by converting through Calibre's optional ebook-convert when installed (clear error if missing; DRM not supported), and four Agent tools — listBooks, readBook (chapter ranges with [chN]), searchBook and getBookOutline — so the assistant can read and answer from the local library (v0.8.34)





## [v0.8.33] - 2026-11-01
### Fixed

- Toolbox: large-screen layout refined from the first pass — form tools center at 820pt, editors/file tools at 1320pt, the home grid fills up to 2200pt (8 columns on a 2400pt window) and tool bodies sit on a subtle card; the file-info card icon was an invalid SF Symbol and now renders (doc.text.magnifyingglass) (v0.8.33)


### Added

- Toolbox: a Documents category with a full PDF workbench — merge (ordering, outline preservation), split by page ranges (`1-3,5,8-`) or one file per page, rotate 90°/180°/270°, export pages to PNG/JPEG at 72/144/300 DPI, and combine images into a PDF (A4 fit or original size). Encrypted PDFs prompt for a password, outputs never overwrite existing files, and every operation runs off the main thread with progress (v0.8.33)
- Toolbox: on-device OCR for images, PDFs and the clipboard (Vision, Chinese + English) and a subtitle converter — SRT / VTT / ASS round-trip, millisecond timing shift, and bilingual track merge (v0.8.33)
- Toolbox: a developer batch — Base32, TOTP (Base32 secret, HMAC-SHA1/256/512, 30/60s, 6/8 digits, memory-only), JSONPath queries, JSON ↔ plist (XML/binary), YAML → JSON for the common block subset, chmod (octal ↔ rwx ↔ symbolic), IEEE 754 bit patterns with endianness/fields, and monotonically increasing ULIDs (v0.8.33)
- Toolbox: a text batch — time-zone conversion with DST/offsets (non-existent wall times rejected), Simplified ↔ Traditional conversion, pinyin (tone marks/plain/initials), Chinese typography cleanup (CJK/Latin spacing, punctuation, blank lines), WCAG contrast checker with AA/AAA ratings and a palette, and on-device barcode/QR scanning from images or the clipboard (v0.8.33)
- Toolbox: file work — batch rename (find/replace, regex captures, numbering, dates, extensions, live conflict preview, two-phase rename with rollback) and archive create/extract (ZIP/TAR.GZ, zip-slip path validation before extraction) (v0.8.33)
- Toolbox becomes programmable: the runToolboxTool agent tool and bridge GET /toolbox/catalog + POST /toolbox/run expose 48 pure utilities (encodings, hashes, JSON/JSONPath, units, cron, UUID/TOTP/ULID, chmod, IEEE 754, Chinese conversion, contrast and more); the tool index is generated from one registry (v0.8.33)
- Toolbox entry points: deep links can prefill a tool (`desire://tools/base64?text=…`), selected text and clipboard entries gain "Use in Toolbox", tool output gains "Send to…", and ⌘K opens a keyboard quick switcher with favorites/recent first (v0.8.33)
- Browser: the tab context menu can unload every other background tab in one action — snapshots are kept for instant restore, and pinned, incognito, split and audibly-playing tabs are skipped (v0.8.33)
- Fusion: Toolbox output gains "Ask Agent" — the result is placed into the Agent input as a draft and the panel is brought up, so a calculation can continue as a conversation (v0.8.33)






## [v0.8.32] - 2026-11-01
### Added

- Ad blocking is now a built-in plugin: the video-ad engine (element CSS hiding + player-response ad-data pruning + anti-adblock banner clearing) moved behind a toggleable "Ad Blocker (built-in)" plugin in the Plugins panel — turning it off restores a completely vanilla browser. The Settings video-ad switch and the plugin switch share one state (v0.8.32)
- Autoplay policy goes site-agnostic: a Chrome-style media-engagement model (7s+ audible plays, 30-minute threshold, pre-seeded top video hosts) replaces the hardcoded video-host whitelist; per-site overrides still win (v0.8.32)
- Settings ▸ Autoplay Diagnostics: live view of the global policy, engagement scores and a permanent pause oracle — every pause or consent-blocked event is classified by actor (YouTube player / page JS / built-in script / WebKit) and also logged to Log.autoplay (v0.8.32)

### Fixed

- YouTube: "plays for a second, then pauses" is fixed at the root — the in-page player-response tampering (ytInitialPlayerResponse trap stripping ad data) was being detected by YouTube and answered with an enforcement pause; the trap and its fighting layers (first-click kick ladders, poster guard force-plays, visibility-resume replays, click-hijack guard that swallowed the play click) are all retired. Verified 12s+ uninterrupted playback where the stutter loop used to be; when YouTube itself declines to autoplay you now get a clean play button, not a pause-replay fight (v0.8.32)


## [v0.8.31] - 2026-11-01
### Fixed

- Player: closing a window no longer keeps its video playing — the media player and timeline preview now stop on host-window close (view teardown paths don't reliably run there) (v0.8.31)
- YouTube: playback no longer sticks paused after switching away and back — WebKit's page-consent check blocks the visibility-restore path (PageConsentRequired), which none of the autoplay layers covered; a site-wide visibility-resume script now resumes videos that were playing when the page was hidden (v0.8.31)

### Added

- Browser: context-menu enhancements — right-click an image to reverse-search (Google Lens / Bing Visual / Yandex / SauceNAO) or edit it in Desire's image editor (downloads with the page's referer); right-click a link or selection to copy it as Markdown (v0.8.31)
- Browser: paste multi-line URLs into the address bar — a confirmation offers to open all of them as tabs (scheme normalization, dedup, junk-line filtering) (v0.8.31)
- Agent: edit & resend the last user message (pencil on your message bubble) instead of re-running it verbatim; long turns collapse 3+ consecutive same-tool calls into one "readFile ×5" row with total time, expandable (v0.8.31)


## [v0.8.30] - 2026-10-31
### Added

- Editor: real audio waveforms — AVAssetReader samples each source into 400 min/max buckets (streaming, cached per file), audio clips draw mirrored amplitude bars sliced to their source range, and the source monitor gains a full-source waveform strip (v0.8.30)
- Editor: detach audio (right-click a video clip — its track copies to the audio lane, the original goes silent, the new clip is selected), ready for independent volume envelopes (v0.8.30)
- Player: playlist queue — add files from the viewer, auto-advance on playback end with repeat off/list/one, prev/next buttons, a queue popover with click-to-jump (v0.8.30)
- Media agent tool family: analyzeMedia (ffprobe/AVFoundation probe: container, codecs, resolution, tracks, bit rate) and listDetectedMedia (the page's sniffed media, blob: excluded) — combine with downloadMedia + editTimeline for "grab that video and trim it" in one sentence (v0.8.30)
- Floating ball: "Download & Edit" — the page's main video downloads straight into the multi-track timeline; the timeline also keeps an in-session export history with Finder links (v0.8.30)
- editTimeline accepts per-clip volume envelopes and a cross-dissolve between consecutive clips (v0.8.30)


## [v0.8.29] - 2026-10-31
### Added

- Editor: keyframe volume envelopes — drop automation points at any fraction of a clip (the playhead position becomes a point), tune each with a slider, read the shape right on the clip; envelopes survive trimming (percentage-based) and drive both preview and export through one ramp pipeline. The editTimeline agent tool accepts the same envelope points (v0.8.29)
- Editor: track reordering (↑/↓ in the track header) and an undo history panel — jump back to any step, not just one-at-a-time ⌘Z (v0.8.29)
- Fixed switching projects (open/new) keeping the previous session's undo stack — ⌘Z after opening a file could resurrect the closed project's timeline (v0.8.29)


## [v0.8.28] - 2026-10-31
### Added

- Multi-track video editor goes production-grade: magnetic snapping (playhead/clip edges/second ticks, ⌘ to bypass), multi-select (⌘ toggle / ⇧ range) with batch delete and mute, full keyboard control (S split, Delete, ⌘Z, ⌘A, arrows, Home/End, =/- zoom), and a source monitor (preview a pool item, mark in/out, insert the trimmed range at the playhead) (v0.8.28)
- `editTimeline` agent tool: build a timeline from local video/audio clips (in-point, duration, speed, volume per clip) and export mp4/m4a — "merge these three clips, mute the second one, 2× the last" is now one sentence (v0.8.28)
- Export presets (source/1080p/720p resolution, audio-only m4a) and a clip context menu (split, duplicate, transition/mute toggle, delete) (v0.8.28)
- Player: A-B loop (button or L key, jumps back at B), subtitle delay ±0.5s, subtitle size/position settings, and H-key frame capture to the clipboard (v0.8.28)
- Editor: per-track mute (audio tracks skip mixing entirely) and deletable extra tracks (v0.8.28)


## [v0.8.27] - 2026-10-31
### Added

- Toolbox grows to 59 tools: Roman numerals, Excel column letters, CRC-32, SHA-3, Base58, regex replace with capture groups, Markdown→HTML, ASCII table, placeholder text generator, HTTP header lookup, file info with EXIF, discount calculator, bill split, Code128 barcode generator, UUID v7 option, plus Video Editor and Audio Editor (v0.8.27)
- Floating ball: new Toolbox capability opens `desire://tools` from the ball's action hub (v0.8.27)
- desire:// page system: InternalPages routes 14 built-in pages (tools, settings+section, search?q, agent+conversation, whiteboard?text, downloads, history, bookmarks, passwords, plugins, whatsnew, newtab, about, sync) — unknown hosts land on a fallback index page; new-tab page gains a Toolbox card and the address bar suggests desire:// links for tools/settings/history/downloads (v0.8.27)
- Media editing (toolbox `media` category): Video Editor (in/out-point trim with fast keyframe copy or exact re-encode, multi-clip merge) and Audio Editor (trim, merge, extract a video's audio track as m4a). AVFoundation-first with automatic ffmpeg fallback for exotic containers; jobs run in background with progress and cancel; the media player gains a scissors button that hands the file to the editor.
- Image editor: nine one-tap filter presets (Vivid/Mono/Chrome/Fade/Instant/Noir/Process/Tonal/Transfer via CIPhotoEffect family + CIVibrance) and exposure / color-temperature sliders in the adjustments panel.
- Custom local media player: dragged-in videos open in a dedicated playback mode with a hand-built control layer — seek bar with buffered range, ±10s steps, playback speed 0.5–2×, volume/mute, picture-in-picture, controls and cursor auto-hide after 3s, keyboard (space, arrows, F, Esc), an artwork card for audio files, and per-file resume where you left off (v0.8.27)




## [v0.8.26] - 2026-10-30
### Changed

- Toolbox: the sidebar is now resizable (180–380 pt) with a native NSSplitView divider — AppKit owns the drag, so the SwiftUI content tree is not rebuilt every frame (the earlier state-driven drag left ghosting and flickered the right pane). Hosting views disable sizingOptions so the sidebar is not clipped; the saved width is restored on launch and preferences are only written after the drag settles (v0.8.26)

### Fixed

- Image editor: the "Resize…" toolbar button now opens a working resize sheet (width input, height computed from the aspect ratio, undoable through history) — previously the sheet was an EmptyView and the button did nothing; export menu also gained TIFF (v0.8.26)
- External deep links: the `desire://` scheme is now registered (`CFBundleURLTypes`) and `application(_:open:)` routes `desire://tools[/<tool>]` into a toolbox tab (cold-start retry included); a new `POST /open-url` bridge endpoint drives the same path. Older installed builds still show macOS's "no application set to open URL" dialog until this build is installed (v0.8.26)


### Added

- JSON workbench: .json/.jsonl/.ndjson/.geojson open in a built-in viewer with syntax highlighting, format/minify/key-sort, 2/4-space indent, find, copy, save (writes a .bak first) and CSV/Excel export; the same engine is exposed as the `formatJSON` agent tool and `/json/format` / `/json/validate` bridge endpoints (v0.8.26)
- PowerPoint: .pptx opens in a presentation viewer (slides in deck order with titles, indented bullets and speaker notes) with Markdown copy/export and PDF export; `readPresentation` agent tool and `convertDocument` support pptx → md/txt/html/docx/rtf/pdf; legacy .ppt gets a "save as .pptx" hint (v0.8.26)
- Office conversions: JSON/JSONL → md/txt/csv/xlsx through convertDocument (and the Recent Files "Convert to…" menu); `convertImage` converts batches of images to png/jpeg/heic/tiff with optional longest-side downscaling, never overwriting sources (v0.8.26)
- Archive viewer: multi-select entries with "Extract Selected", extracting only the chosen paths via unzip (v0.8.26)
- "Open With" / default-handler support for local office files: system file-open events (and the new `POST /open-file` bridge endpoint) route PDFs, tables, images, archives, JSON, PPTX, documents and media into the same viewers used by drag-and-drop and the address bar — previously file URLs were dropped silently (v0.8.26)
- Built-in toolbox: `desire://tools` (or Tools ▸ Utility Toolbox) opens a 12-tool workbench inside a tab — hash (MD5/SHA-1/256/512), timestamp converter (seconds/ms auto-detected, local/UTC/ISO/relative), Base64, URL encoding, JSON format/minify/sort/validate, text case/line tools with stats, number bases, UUID batch, HEX↔RGB color, QR code image, password generator and a JWT decoder (no signature check); deep links like `desire://tools/timestamp`, bridge `/state` exposes `toolsPage`/`tool` (v0.8.26)
- Toolbox redesign and expansion: 23 tools grouped into Calculators / Time & Units / Encoding / Developer / Text / Generate, with a searchable sidebar, favorites and recently-used sections, an all-tools card grid and a tool detail page with a favorite star; new calculators (mortgage with full amortization schedule, savings/compound interest, percentages, scientific expression calculator, BMI), date calculator, unit converter (8 categories), HTML entity / Unicode / hex codecs, regex tester; JSON gains "To CSV" (v0.8.26)
- Toolbox grows to 43 tools: line diff, XML/SQL formatters, Morse code, Data URI, full/half-width conversion, CSV↔JSON, URL parser, IPv4/CIDR calculator, HTTP status & MIME lookup, User-Agent parser, cron expression explainer with next runs, AES-GCM encrypt/decrypt (PBKDF2), HMAC-SHA256, streaming file hashes, random strings/numbers, Chinese ID and Luhn checks, and image conversion; the floating ball gains a Toolbox capability that opens `desire://tools` (v0.8.26)









## [v0.8.25] - 2026-10-30
### Changed

- Agent: page observations are reused within the same turn (same tab, same settings, 8s window) instead of re-serializing the DOM; side-effect actions invalidate the cache and `refresh:true` forces a fresh read (v0.8.25)
- Accessibility: VoiceOver labels on icon-only controls that lacked them (toolbar agent/devtools/downloads/profile, history insights, download filters/grouping, bookmark header actions, excerpt clear) (v0.8.25)
- Localization: every remaining skeleton key now has English, Simplified Chinese and Traditional Chinese values (catalog back to 0 unfinished strings) (v0.8.25)



### Fixed

- **YouTube 详情页「暂停再播放」修复（v0.8.25）**：自动播策略纠正从 `didFinish`（页面已开始播放）提前到 `decidePolicyFor`（导航提交前 cancel → 带 allowAll 策略重开 → 再加载）——首次直达视频详情页不再"播一秒 → 换 webview → 重播"。保留 didFinish 兜底（站点策略会话中途变化时仍会纠正）。实测：空白标签直达 watch 页只出现 `pre-rebake before commit`，9 秒后 `paused=false / t=6.37 / 无广告`，连续播放。

### Added

- **Agent 可靠性·第一批（v0.8.25）**：**动作后自动核验**——副作用动作（click/type/fill/navigate 等）执行前后各取一次页面指纹（URL/标题/正文长度/节点数），最多等 1 秒观察变化，给工具结果追加 `[verify] navigated|changed|unchanged`（动作没生效不再"看起来成功"）；**接管锁下沉到标签级**——Peek 只锁用户正在看的那一页，同窗其他标签 Agent 仍可操作（工具按 index/选中标签解析锁），`/peek` 与 `/diag/windows` 的 locked 计数含标签锁。harness 1882/0；mode-smoke 8/8 复跑通过。
- **Agent 登录态引导（v0.8.25）**：导航/点击等动作后检测页面是否有密码输入框；有则在工具结果追加 `[hint]`——可以调用 `requestUserHelp` 让用户通过 Peek 自己登录，或建议用 `/cookies/seed` 导入当前档案的 cookies；并明确"不要自己输入密码"。实测：本地登录页检测为 true、普通页为 false；harness 1884/0。
- **接管回放摘要（v0.8.25）**：Peek 展开时在目标页注入轻量记录器——点击元素文字、输入字段名、跳转标题（**不记输入值**，上限 60 条）；用户「完成/忽略」时读取并去重格式化为一行，作为第二条系统备注 `Peek actions observed: …` 交还 Agent——接管期间"页面变了"变成"用户在密码框输入、点了登录、跳到了首页"。harness 1888/0；fixture 实测点击/输入/跳转三类事件均被记录、输入只留字段名。
- **站点数据管理 2.0（v0.8.25）**：新增 `SiteDataManager` 与桥端点——`GET /site-data`（按站点列出数据类型，`container` 可指定容器）、`POST /site-data/remove`（按站点 × 类型清除：cookies/cache/localstorage/indexeddb 等，缺省全清）。替代此前"按保留天数清理"的撤项方案：WebKit 记录级删除不带时间，按站点点名才安全。实测：临时容器 51 条记录 → 删除某站 cookies 后 50 条，其他站点不受影响。
- 站点数据管理 UI 接线（v0.8.25）：设置 ▸ 隐私 ▸ 网站数据 每行新增「按类型清除」菜单——可以只删 Cookie 保留本地存储，或只删某一类；垃圾桶按钮仍是一键全清。统一走 `SiteDataManager` 的口径（与桥端点同一实现）。
- **观测节流（v0.8.25）**：Peek 浮层的页面快照轮询（2 秒）在应用失活或浮层不可见时自动暂停，回到前台/可见时续上——后台不空转 CPU。
- **worker 级隔离（v0.8.25）**：`crewDispatch` 新增 `isolation` 参数——`crew`（默认，整组共享一个临时容器）或 `worker`（每个 worker 独立临时容器，并行任务互不共享 cookie）；落定后逐个擦除并删容器。持久容器单写者约束不变。
- **隔离默认值首启引导（v0.8.25）**：首次切到专注/混合模式的一次性说明里直接给出选择——「隔离容器（推荐）」或「沿用我的登录态」，选中即写入设置（之后可在 设置 › 使用模式 改），不再只是读一段说明。
- **历史洞察（v0.8.25）**：新增纯逻辑 `HistoryInsightsBuilder`（总访问/站点数/Top 站点/24 小时分布/最近 7 天，`www.` 归一、同分按 host 排序）与桥 `GET /history/insights`——面板 UI 随后接线，数据口径已与桥同源。harness 1896/0。
- History: insights sheet (top sites, 24-hour distribution, last 7 days) opened from the panel header, sharing the same derived numbers as `/history/insights` (v0.8.25)
- Downloads: search by name or site + status filter (active/paused/completed/failed), failure count in the summary bar and "Copy Error" on failed rows (v0.8.25)
- Reading list: tags with filter chips, an editor sheet and a bridge endpoint (`/reading-list/tags`); tags travel in the existing sync payload (legacy clients keep local tags) (v0.8.25)
- Bookmarks: multi-select actions — move selected items into a folder (root included) and batch add/remove/replace tags, with a subtree guard against moving a folder into itself (v0.8.25)
- Agent: tool-level checkpoint resume — after an interrupted turn, read-only tool calls that never produced a result are re-run and their real output lands in the conversation instead of a generic "[interrupted]"; `/agent/resume` reports pending/replayable/replayed counts (v0.8.25)
- Trace page: one-click re-run for failed or denied steps with their original arguments — the result is appended as a fresh assistant+tool pair and the agent continues; also exposed as `POST /agent/rerun-step` (v0.8.25)
- Peek overlay: quick actions — Approve (hand back and continue), Deny (tell the agent to stop this step) and Retry (re-run the agent's last step after the user deals with the page); also `POST /peek {"action":"approve|deny|retry"}` (v0.8.25)
- Selection → related content: the in-place card and the page context menu can hand the selected text to Search Everywhere in Meaning mode (history/bookmarks/reading list/excerpts/conversations) (v0.8.25)
- Excerpts: reverse references — each excerpt shows how many whiteboards/conversations quote it, with a sheet that opens the source conversation/board (v0.8.25)
- Site-level agent preferences: per-host Auto-Operate / Require Confirmation / Always Isolate toggles in the site control center — Require Confirmation overrides every auto-allow path, Auto-Operate only covers state-changing tools (dangerous ones still ask), and Always Isolate routes the agent's new tabs into an `Isolated · <host>` container; exposed as `/site-agent-prefs` bridge endpoints (v0.8.25)




















## [v0.8.24] - 2026-10-30
### Added

- **模式收口·第一批（v0.8.24）**：混合模式 **Peek 浮层**——非激活 NSPanel + 每 2 秒页面快照 + 去处理/完成/忽略，默认不抢焦点（点击才激活 Agent 窗口），目标面锁定与前后页面对比沿用 PeekCenter；**专注面板升级为可用浏览器**——地址栏（URL/搜索）、前进/后退/刷新/停止、关闭标签，Peek 接管时能真正完成登录/验证码；新增**会话 → NSWindow 弱注册表**——`/diag/windows` 与 Peek"去处理"在新标签页（无 webview）也能定位窗口；**Agent 窗口标题**"Agent 工作台"（随窗口挂载校正，SwiftUI 重设后自动补回）；Mode 菜单加「打开 Agent 窗口」。
- **模式收口·第二批（v0.8.24）**：专注模式下 routine 通知一律进摘要（紧急仍直推，不再打断工作台）；关窗语义——专注模式关掉最后一扇窗口自动降级 browser（避免下次启动"浏览器不见了"）；新增 `WindowTargetResolver` 统一目标解析（专注→面板、混合→Agent 窗、浏览器→活动窗），Peek/工具面/开窗逻辑改走它；新增 `tests/mode-smoke.py` 桥级冒烟（模式往返/面板存在/用户窗与 key 不变/Peek 锁定与恢复，`--hybrid` 额外验证开窗）。
- **隔离与登录·第三批（v0.8.24）**：新增**一次性读** `POST /page/read-ephemeral`——用内存数据存储离屏取文（不碰用户 cookie/会话，也不复用已登录标签），适合不可信/一次性页面；新增**登录态快照** `POST /cookies/seed`——把本机 cookies 拷进指定容器（默认 Agent），并如实说明 localStorage/IndexedDB 不迁移、部分站点仍需重登；新增 `POST /containers/remove`（清空并删除容器，便于运维与测试收尾）；设置页「沿用当前登录态」改为**二次确认**（明确写出 Agent 将能看到所有已登录站点）。crew 的任务级隔离沿用既有 `isolated`（临时容器、落定即擦除）。实测：一次性读命中本地 fixture、243 条 cookie 快照进临时容器并成功清除（未触碰默认档案）。
- **模式收口·第四批（v0.8.24）**：设置页新增「一览」对比表（界面/浏览器位置/登录态/打扰方式 × 三模式，一眼看懂差别）；菜单 **Mode → 并排显示**（只调两窗 frame 平铺左右，不做应用内分屏）；新增用户文档 `docs/USAGE-MODES.md`（三模式速查、登录态四种策略、接管锁报错含义、重启恢复规则与常见问题）。





## [v0.8.23] - 2026-10-30
### Added

- **使用模式·第一批（v0.8.23）**：三模式地基——`AppUsageMode`（browser / agentFocus / hybrid）持久化 + 设置页「使用模式」+ 菜单 Mode（⌃⌘1/2/3）+ 桥 `GET/POST /app/mode`；**窗口角色注册表**（`window-roles`，sessionKey → user/agent/agentPane，随盘持久化）与收养过滤（用户窗口不再把 Agent/面板会话当成"上次会话"，孤儿清理也不归档它们）；混合模式自动补开 Agent 窗口（独立会话 + Agent 专用容器，Tab 继承容器落盘、重启按角色恢复）；专注模式单窗工作台（对话 + 可折叠内嵌浏览面板；面板是独立 TabManager，折叠时 webview 仍在后台可导航/取文/执行 JS——S1/S2 spike 验证）；`GET /diag/windows` 暴露角色/容器/选中 URL/key 供模式 E2E。实测：混合模式自动开 Agent 窗、角色与容器落盘、三种重启路径（browser / agentFocus / hybrid）均按角色恢复、用户窗未被 Agent 会话收养；50 次面板挂载无崩溃。下一批：Peek 协议、接管锁、工具目标规则细化。
- **使用模式·第二批（v0.8.23）**：**Peek 协议**——Agent 用 `requestUserHelp` 请求人工（登录/验证码/看一眼），立刻返回请求 id、回合继续；专注模式在工作台就地展开浏览面板 + 横幅（原因/完成/忽略），完成后自动收回；把"页面前后是否变化（URL）"写成系统备注交还模型；桥 `GET/POST /peek`（request/open/resolve/dismiss）。**接管锁**——Peek 期间该浏览面的 Agent 工具返回明确 `Error: surface is being used by the user`，`/diag/windows` 暴露 `locked`。**工具目标规则**——专注模式指向内嵌面板；混合模式下**用户窗口的 Agent 会话默认作用于 Agent 角色窗口**（包装型 ToolSurface 只替换 tabManager，其余依赖转发）。**焦点修复**——`newWindow` 在专注模式禁用，不再为建窗抢焦点。实测：request→open→locked→resolve→系统备注全链通过。
- **使用模式·第三批前半（v0.8.23）**：模式切换**不打断在跑回合**——回合进行中切模式只记下目标，回合结束再重配工具面（避免后续工具打到另一个浏览面）；工作台迷你条显示面板当前页标题与后台标签数；**拖 URL/文本进页面**（Safari 语义）——页面自己没接住时，链接开新标签、纯文本按默认引擎搜索（页面内的拖放/上传仍由 WebKit 优先处理）。
- **使用模式·第三批后半（v0.8.23）**：Mode 菜单改为**单选对勾**（⌃⌘1/2/3）；首次切到非浏览器模式弹一次说明（界面与打扰边界，避免"切了不知道发生了什么"）；新增**登录态策略**设置——默认独立 Agent 容器（隔离优先），可切「沿用当前登录态」（Agent 窗口/面板改用本机档案，新窗口生效；便利优先、隔离性更弱）。工作台迷你条显示当前面板页标题。
- **审批卡「看现场」（v0.8.23）**：审批条新增 Show Page——专注模式直接展开 Agent 的浏览面板再决定放行（不额外发通知；展开即接管锁生效），减少"盲批"。混合/浏览器模式下页面本来就在眼前，按钮等价于无操作。






## [v0.8.22] - 2026-10-30
### Fixed

- **拖文件进浏览器（v0.8.22）**：此前只有起始页能拖入文件——SwiftUI 的 `dropDestination` 挂在容器上，但网页内容是 WKWebView（AppKit 视图），拖放事件被它先吃掉；而且旧行为是"首个文件塞进当前标签"。现在：① 网页区域也能拖入文件，一律**开新标签**（继承来源标签的隐私/容器身份，查看器路由照旧：PDF/表格/图片/压缩包/文档；多文件首个前台、其余后台）；② **网页自己的拖放优先**——`WKWebView.draggingEntered` 表示页面接得住（file input / JS drop zone）时完全交还 WebKit，上传与拖拽排序不受影响，只有它拒绝的落点才由宿主接管；③ WebKit 若试图把拖入文件导航进当前页，按 URL 精确拦截（3 秒窗口、只认刚拖入的文件）改开新标签；④ 起始页提示改为"松开在新标签页打开"。

### Changed

- Spotlight 索引补可观测面：新增 `GET /spotlight/status`（enabled / 最近投递条数 / 最近错误）与 `POST /spotlight/rebuild`——索引失败不再静默；实测本机投递 445 条、无错误。

### Added

- **端上语义索引（v0.8.22 批一）**：把历史正文 / 书签 / 摘录 / 阅读高亮（Agent 会话默认关、可显式开启）切成条目做本地向量索引——中文走 bge-small-zh（查询侧带官方指令前缀）、英文走系统 NLEmbedding 句向量，按「来源 × 语言」分片落盘（原子写 + json 提交标记 + 内容哈希增量复用，模型换了自动重嵌）；设置新增「搜索与索引」：总开关、逐源开关、条数/体积/最近构建、重建与清空；桥新增 `GET /index/status`、`POST /index/rebuild|clear`、`GET /search/semantic`（含 minScore 诊断覆盖）。标定见 docs/SEMANTIC-INDEX-SPIKE.md：英文同义改写命中 0.52 / 无关 ≤0.36（阈值 0.38），中文改写 0.431 / 无关 0.364（阈值 0.40）；导航型短标题（如 "GitHub"）不入索引——实测它们对无关查询也能到 0.48，阈值分不开而字面搜索本就够用。索引只在本机，不同步、不进备份；harness 1837/0。
- **语义检索接入日常入口（v0.8.22 批二）**：⌘⇧F 集中搜索新增档位（智能/字面/语义，选择记忆）——智能档字面优先、语义补位（按来源去重、最多 8 条），语义档按相关度列出（含阅读高亮与会话命中，会话命中跳转并高亮那一轮）；摘录/书签/高亮行的右键"查找相关"弹出跨源近邻小窗（点一条在应用内打开来源，避开同窗口多 sheet 限制）；地址栏在字面候选只有"打开/搜索"一行时补最多 4 条"相关页面/摘录"（异步、可取消，索引关闭时自然为空）。记忆事实作为搜索源顺延（需要 Agent 窗口记忆页的深链，单列一批做，不半接）。
- **跨标签上下文（v0.8.22 批三）**：新增 `summarizeTabs`（后台逐页取文——已开标签直接借 webview 含登录态——逐页 1-2 句 + 总览，`[n]` 引用；立刻返回、完成写会话备注与通知，`GET /tabs/digest` 可查）与 `askTabs`（把问题交给打开的标签页回答，答案带 `[n]` 来源编号；一次旁路模型调用，上下文封顶 4 万字符）；桥新增 `POST /tabs/digest`、`GET /tabs/digest`、`POST /tabs/ask`。编号/拼装/封顶抽成 `TabDigestCore` 进 harness（1844/0）。输入框 `@` 标签引用顺延到下一批（需要输入框光标插入与 `<tab_refs>` 层，单列做）。
- **系统存在感（v0.8.22 批四）**：Spotlight 索引历史/书签/摘录——标识内嵌 URL，点结果直接回应用打开（冷启动也成立）；设置页新增「系统集成 › 加入 Spotlight 索引」开关，关掉即清空；数据源变更走 5 分钟防抖重建（复用语义索引的变更信号）。系统服务菜单两条（任意应用选中文本 → 收进摘录 / 打开链接；Info.plist NSServices + servicesProvider）。摘录右键新增系统分享。菜单栏快速入口新增「搜索」档：输入即查历史/书签/摘录前 5 条，回车在应用内打开（不唤起 Agent 回合；语义补位仍在 ⌘⇧F）。**Quick Look 一项撤项**：下载面板 0.7.19 已有内嵌 QLPreviewView 预览（Preview 动作），不重复实现。
- **收口（v0.8.22 批五）**：`searchConversations` 增加语义档（工具 `mode=semantic` + 桥 `GET /conversations/search?mode=semantic`）——按会话聚合去重、排除当前对话，索引关闭或未构建时给明确提示而不是静默空结果；阅读列表摘要链路把读到的正文顺手喂进（opt-in 的）历史正文索引，让"读过的长文"也能被字面/语义检索到。**同批其余项处置**：索引与存储自检并入新的「搜索与索引」设置页（各源条数/体积/最近构建/失败原因齐备，不另造诊断卡）；站点数据定期清理**撤项**——WebKit 的记录级删除不带修改时间、按保留天数只能整库清（会误伤登录态），不做会让人莫名退登录的功能；知识周报/复习队列/收件箱语义聚类同属"每日回顾"面，留待下一批统一设计 UI。
- **MCP 服务器补 Agent 对话面（编程工具 ↔ 浏览器 Agent）**：`--mcp-server`（8798，原有浏览器原语之外）新增 13 个工具——`askAgent`（发任务并等回合结束，返回回复/新增消息/超时态）、`getAgentMessages`、`getAgentTrace`、`getAgentStats`、`getAgentCost`、`getAgentBudget`/`setAgentBudget`、`getAgentDoctor`、`addAgentNote`、`setAgentDirective`、`rateAgentMessage`、`searchConversations`（字面/语义）、`semanticSearch`、`exportEval`；`serverInfo.version` 改为读 Bundle（原硬编码 0.2.12）。配套 `docs/MCP-SERVER.md`（Claude Code/Cursor/stdio 接入与"跑任务→看轨迹→下诊断→喂上下文→打标→导出 eval"闭环）与 `tools/desire-mcp-stdio.py` 垫片。实测：initialize / tools.list（53 个工具）/ listTabs / getAgentMessages 正常；`askAgent` 实跑一次往返 8.8s、回复正确（测试会话已删）。
- **Agent 工作自述与能力缺口（编程工具 ↔ Agent 改进闭环）**：新增 `reportCapabilityGap` 工具——Agent 遇到"没有这个能力/工具"时主动记录（capability/blocked/workaround/severity），系统提示词 `<tools>` 段已写入指引（先用替代方案、顺手记一条，不展示给用户）；`AgentGapStore` 按能力归一化去重累计、按被阻塞次数排序（上限 200，随盘持久化）。新增 `AgentWorkReportBuilder`（纯逻辑，harness 1862/0）：按用户消息切回合，逐回合派生 outcome（success/partial/failed）、步数、工具计数、`Error:` 原文、自评、验证与最终回答——全部从已落盘消息派生，不额外调模型。桥新增 `GET/POST /agent/gaps`、`POST /agent/gaps/clear`、`GET /agent/report`、`POST /agent/report/export`（Markdown：逐回合事实 + 缺口表，落 Agent 工作目录）。MCP 新增 5 个工具（getAgentReport / getAgentGaps / reportCapabilityGap / clearAgentGaps / exportWorkReport，共 58 个），docs/MCP-SERVER.md 补「Agent 自述」一节与消费示例。实测：缺口去重累计与严重度升级、报告端点、Markdown 导出均正常（测试数据已清）。
- **v0.8.22 收尾四件**：① **输入框 @ 标签引用**——输入 `@` 弹出当前窗口标签候选（↑/↓ 选择、回车附加，芯片可移除）；发送前把引用标签正文读成系统备注（`## Referenced tabs`，复用已开标签的登录态），不把大段正文写进聊天记录。② **知识周报**——本周摘录按端上向量贪心聚成主题（中文/英文分开聚），Markdown 落 Agent 工作目录 + routine 通知；桥 `POST /knowledge/weekly` 与 MCP `weeklyKnowledgeDigest`（确定性、零模型调用）。③ **复习队列**——摘录间隔重复（1/3/7/21/60 天五档：记得升档、忘了回第 1 档、跳过顺延一天），摘录面板「N due」入口 + 今日回顾 sheet；桥 `GET /review/queue`、`POST /review/grade|reset`。④ **收件箱按主题分组**——对当前条目做端上语义聚类（≥4 条才出现切换，可切回按类型；嵌入不可用时自动退回原视图）。harness 1874/0；实测：3 条测试摘录聚成 2 个主题、复习队列出入队正常（测试数据与产物已清理）。









## [v0.8.21] - 2026-10-29
### Fixed

- 查缺补漏（0.8.15→0.8.20 跨版本审查，本批 9 修）：备份调度 catch-up 与声明不符（`hour == 计划时` 改为 `>=`——应用在计划时刻未运行/睡眠时当天不再补跑的真 bug）；下载后处理链 async 后按 index 取行可越界/指错行（改为按 id 重查，写回同样重查）；磁盘空间卫士拒绝的下载原本只发通知不落行（改为插一条 failed 行可见）；记忆导入丢失 pinned 状态（导入后按内容找回并 togglePin）；crewDispatch 预设此前只有存储无工具入口（死代码——补 preset/saveAs 参数）；Remote 三命令（发起下载/批量操作/归档会话）此前只有 Mac 端处理器没有 iOS UI（补齐下载页新建+批量条、归档会话视图与导航）；任务 JSON 只有桥端点无 UI（任务页导出/导入菜单+结果提示）；⌘⇧V 未进快捷键目录（设置页可改清单补 clipboardHistory）；SkillGallery 只有实现无 harness 测试（补 8 断言：版本/空表/URL 安全）。
- 查缺补漏补遗（第二批审查）：readPdf 扫描件 OCR 兜底从未真正落进 DOMTools——0.8.16 提交信息声称交付、实际 diff 里没有（当时脚本旧锚点静默跳过，正是"脚本改源码必须逐条 assert"教训的再次实证）；本次补回并让 OCR 尊重 pages 页范围参数（此前即便接线也会忽略点名页范围）；摘录回源改为应用内打开（此前 http 来源跳系统默认浏览器——摘录是 Desire 的沉淀，回源也应在 Desire 里；⌘⇧F 摘录激活同口径）。
- 查缺补漏第三批（跨版本深挖 8 修）：PDF 阅读进度记忆对网页 PDF 全程失效——临时文件名带 UUID 每次不同，改用源 URL 作稳定身份键（本地文件回退路径键）；PDF ⌘F 逐键全文档扫描改为 250ms 防抖（大 PDF 不再卡手）；备份补 excerpts 与 clipboard 两域（条目+墓碑一起存，merge/replace 两口，导入面板枚举自动收录——此前 0.8.17 摘录库与 0.8.19 剪贴板历史完全不在备份里）；备份设置补"运行时刻"选择器（backup.scheduleHour 此前只有默认 9 点无 UI）；技能 Gallery 安装返回后重扫风险徽标（此前要等下次进入技能页）；同步区副标题观察 ProfileStore（此前切档案不重绘）；⌘⇧F 摘录激活与摘录面板回源统一走应用内标签（冗余分支清理）。已知边界（记录不修）：settings 域备份只覆盖 Settings store 键，0.8.19-20 新增的纯 UserDefaults 偏好（新标签页区块开关/成本预算/crew 模板等）不在备份内——如需覆盖走后续专用迁移，不硬塞进 SettingsSync 目录（会把机器相关项带进同步）。
- 查缺补漏第四批（收尾清理，7 项）：i18n 目录补齐 v0.8.18 之后新增的 63 个静态键三语条目（en/zh-Hans/zh-Hant 全覆盖，总键 2949、缺 0——此前这些键在中文界面回退英文）；PDF 表单文本编辑改为只标脏不重算批注数（每次按键都全页扫描批注是浪费，表单编辑不改批注数量）；备份导入摘录时被替换掉的本机条目现记墓碑（否则下次同步 pull 会把它们从服务器救活）；成本预算对账加 60 秒节流（derive 要扫全部会话消息，连续回合不必每回合重扫）；Remote 批量下载分支清理残留无用赋值；crewDispatch 的工具描述补齐 preset 语义（模型此前不知道这个参数能按名复用已存预设）。
- i18n 历史欠账清理（56 条）：此前只有英文的 32 条既有 UI 文案补齐简体与繁体（标签页/运行中状态汇总、下载保存回执、站点监视统计、死链检查回执、成本预算阈值越线提示、站点范围授权说明等），另有 24 条中文源键补齐繁体译文（白板/DPP 协议/便签等 0.7.x 文案）；术语沿用目录既有口径（智慧體/標籤頁/已儲存）。空骨架键（无任何本地化的纯符号/版本号等 556 条）不在本次范围。
- i18n 占位符审计（全目录 2948 键）：App Intents 三个快捷指令摘要的三种语言统统写成 printf 占位符（`%@`/`%lld`）——Shortcuts 里参数代入用 `${var}`，`%@` 不会被替换，会直接把符号显示给用户；已改回 `${prompt}`/`${url}`/`${name}` 等变量形式。另删除一条 0.7.x 遗留的 stale 重复键（`Search in %@ for %@`，占位符写成 `%1`/`%2` 缺 `$@`，源键已改为带引号版本、此条永不再命中）。已对全目录做占位符一致性校验（各语言占位符种类与数量必须与键一致，位置化 `%1$@` 与裸 `%@` 视为等价）：剩余 0 条不一致。
- i18n 空骨架第二批：79 条中文源键此前完全没有本地化——英文界面会直接显示中文（竖排标签栏的“固定/标签页”、白板评论与放映、成本明细、选区分享卡、渲染进程崩溃提示、页面性能指标说明等）；现补全英文与繁体（简体即键本身），占位符按目录既有口径统一（`%lld`/`%@` 原样保留）。剩余空骨架 477 条均为英文源文案/符号，留待后续批次。








## [v0.8.20] - 2026-10-29
### Added

- 自动化管线第一批（0.8.20）：工作流 → 技能转换（旗舰——录制的回放步骤序列转 SKILL.md：navigate/click/input/select/key/wait 逐步转自然语言指令+选择器，text: 前缀转"可见文本"描述；敏感字段转 {{vars}} 参数化——"值绝不落盘"口径在技能里延续为运行时填值；单向生成，手改不回写；WorkflowSkillExport 进 harness 12 断言）；标签自动刷新（pill 右键档位 10s/30s/1m/5m/关——TabManager 5s 中央 tick 到点 reload，挂起标签不刷，胶囊 arrow.clockwise 角标）；剪贴板同步第十四域（ClipboardHistoryStore 补墓碑/同步口——FIFO 淘汰与 24h 过期都记墓碑防复活，SyncEngine adapter 照 excerpts 纪律；opt-in 默认关；api-sync-smoke 13 步含 clipboard roundtrip 实证）。
- 会话分支（0.8.20 第二批）：assistant 消息一键 "Fork from here"——历史截断复制（含该消息）为新会话（Fork: 标题 + system 来源标注），当前会话不动、面板底部 toast 提示去会话列表找分支；流式中不挂菜单（回合未定局）。
- 会话分支与记忆导入（0.8.20 第二批）：assistant 消息一键 "Fork from here"——历史截断复制（含该消息）为新会话（Fork: 标题 + system 来源标注），当前会话不动、面板 toast 提示；流式中不挂菜单；记忆导入（对偶 0.7.7 知识库导出）——MemoryImport 解析 markdownKB 真实形态（### 分节/★ 前缀/括号元信息"范围 host · 来源"），逐条走 addFact 由既有去重与冲突复核接管，解析器进 harness 9 断言（1788/0），记忆页导入按钮。
- 自动化管线批（0.8.20 第三批）：数据集定时采集（DatasetSpecStore 命名规格持久化 + builtin kind dataset:<id> 白名单扩展 + deliverBuiltin 跑采集→快照落盘→diff 回执+routine 通知；采集 sheet 时钟菜单存规格并挂调度）；每日简报产物化（runNow 同步落 workspace brief-<date>.md 入账最近文件；briefs 帧推手机最近 7 份，iOS RemoteBriefsView 点按在 Mac 上打开）；下载后处理链（归档规则加 convertTo 动作——命中移入子目录后自动 convertDocument 转格式（pdf→md 等）产物入账，通知附转换结果；编辑器加目标格式列）。远程端依赖：剪贴板域与数据集域同步部署见 docs/OPS-SYNC-DEPLOY.md。
- 收官批（0.8.20）：PDF 全文朗读（工作条 speaker 三态——播/暂停/停，逐页合成游标即页码，SpeechCoordinator 独立 delegate 收口避免 ObservableObject 继承 NSObject）；下载磁盘空间卫士（剩余 <2GB 可配时新任务不入队 + routine 提示，防写满卷）；网页右键"收藏此页到摘录"（标题+URL+选区/meta description 快收——与划词摘录同一去向）；crewDispatch 预设（命名配置存 crew.presets，objective/tasks/compare/windowMode）；Remote 三件（手机粘贴 URL 发起下载、批量暂停/恢复/清完成、归档会话列表+一键恢复到 Mac——SessionArchive 真实 API 对偶）；定时任务 JSON 导出/导入（配置含链/夜间开关，导入按名跳过冲突；桥 GET/POST /agent/tasks/export|import）；备份自检（调度备份完成后 preview() 只读验证可导入，结果进通知）。






## [v0.8.19] - 2026-10-29
### Added

- 剪贴板历史（0.8.19 旗舰，第一批）：⌘⇧V 面板——最近 30 条文本/URL/文件路径复制记录（1.5s 轮询 changeCount 采集，24h TTL、同内容刷新时间戳不堆叠），搜索过滤、点击回灌、逐条删除/一键清空；隐私口径：密码管理器复制密文经 suppressNext 不入库、回灌自身也不自录、超长文本（>10k）不入库；Tools 菜单入口（快捷键走快捷键设置可改）。规划对账撤项两项（核实已交付）：标签悬停预览（TabBar hover 250ms + 后台缩略图缓存管线完整在）、地址栏粘贴直达（URLBarField 的 paste-and-go 菜单项已有）。
- 标签概览挂起管理（0.8.19 基础件 6）：瓦片右键"挂起/唤醒/关闭"（挂起动作防误触——当前选中标签不给挂），挂起瓦片显示时长（suspend 盖戳 suspendedAt、唤醒清除）；Tab.suspendedAt 随会话快照走（挂起治理不再黑箱）。
- Agent 存在感批（0.8.19 第二批）：技能 Gallery（旗舰——站上 skills/index.json 机读索引 + 应用内技能页"发现"入口：列表/一键安装（installFromURL 通吃 .md/.zip）/已安装徽标/失败原因就地显示；与 BoardGallery 同款不可信输入纪律，SkillGallery 解析进 harness 首批 4 个官方技能 .md 上站）；Remote 任务编辑（手机端创建表单外的编辑闭环：Mac updateTask 命令按名定位、prompt/节奏可改（builtin 拒改），iOS 行左滑编辑 + TaskEditSheet 预填解析既有节奏）。规划对账撤项两项（核实已交付）：子代理观察面（AgentPanel runningSubagents 实时行）；技能参数化进 Remote（vars 缺失 → Error 清单 → 模型 askUser → 手机问题卡，天然全链路）。
- 日常个性化批（0.8.19 第三批）：新标签页组件开关（区块头右键隐藏——常用网站/最近文件/最近访问，全隐藏时显示"显示全部区块"恢复入口，@AppStorage 持久化；排序做诚实版撤项——隐藏集推不出顺序，留待专门的顺序键）；摘录库进 ⌘⇧F（第七源：标题/内容/备注/来源命中，Clip 徽标，回车开来源含 PDF #page 深链）；成本预算告警（设置 Agent 节日/月预算线：回合收尾对账，≥80% routine / ≥100% urgent，每档每天至多一次；UsageStats 按日成本为新字段——无单价日走 ≥ 语义照既有口径）；定时任务失败诊断卡（RunRecord.error 启发式分类：网络/审批/模型/上下文/工具/其他 + 指引一行进通知，TaskFailureClassify 进 harness 9 断言）。
- 收官批（0.8.19）：crew 对比矩阵（crewDispatch 带 compare——落定时把各任务指令/状态/关键结论合成 Markdown 对比表自动上白板，≥2 个有结果任务才合成）；自动备份调度（每日/周一 → 设定小时跑全量备份 + 轮转保留最近 3/5/10 份（只动 desire-backup-* 前缀），重启错过的当天备份在设定小时后的任一 tick 补跑，完成 routine 通知；设置页新 Scheduled Backup 节 + 最近运行日期）；任务夜间窗口（编辑器开关：到点落在免打扰时段顺延到窗口结束集中跑，任务卡月亮徽标，Mac+Remote 语义一致）；摘录分享卡（单条渲染成强调色渐变图片卡——大引号+折行正文+我的批注+来源行，剪贴板+另存双通道）。规划对账（本版撤/顺延 5 项均有据）：监视历史时间线已交付（PageWatch historyCap 60 + 中心面板）；WebApp Dock 徽标受平台约束（macOS Dock 徽标是 app 级单数——per-WebApp 无系统支持，撤销）；剪贴板历史跨设备顺延 0.8.20（settings 域快照机制只收 Settings-store 键，需像 excerpts 那样的专用 adapter，不硬塞）；数据集定时采集顺延 0.8.20（builtin kind 白名单需扩 dataset:<id> 且 DatasetSpec 无 id，含选择 UI 一个批次）；每日简报进 Remote 顺延（简报文本未产物化，先产物化再推帧）。






## [v0.8.18] - 2026-10-29
### Added

- 同步收官三件（0.8.18 第一批）：多档案同步实施（方案 A——随档案换桶的书签/历史/快拨三域以 `@<profileUUID>` 后缀域键独立同步，服务端 is_valid_domain 放宽 base 域+后缀校验、迁移 0018 放宽 domain 列宽，游标/墓碑按档案隔离；默认档案域键与存量一致零影响，切档案自动全量对账一轮；api-sync-smoke 12 步含档案域 roundtrip+隔离实证）；Remote 摘录（iPhone 端看 Mac 摘录库前 20 条、点按在 Mac 上打开来源——http 开标签/文件路径进查看器路由）；同步服务端部署清单（docs/OPS-SYNC-DEPLOY.md：0017 归因欠账+excerpts+0018 三增量、部署机四步铁律、真端点验证命令）。
- 浏览器基础五件（0.8.18 第二批）：表格查看器冻结首列（行号列按横向滚动偏移反向平移+裁剪，视觉钉在左缘、各行同步偏移纵向对齐自动保持）；PDF 选区复制段落化（⌘C 去视觉行硬换行：单换行折空格、双换行保段落、行尾连字符并词——原样复制走 ⇧⌘C；TextParagraphize 进 harness 4 断言）；下载面板多选（工具条切换选择模式：行首勾选、批量打开/Finder 显示/删除、全选）；新标签页最近文件右键"重命名…"（同名冲突与存在性校验、.bak 跟名、台账换 URL）。规划对账撤项一项：⌘F 大小写敏感开关（FindBar 的 Aa 切换 + WebView JS flags 早已交付）。
- Agent 治理与摘录深化（0.8.18 第三批）：审批沉淀规则面板（能力页新增——`.alwaysAllow`/`.deny` 的工具×站点规则清单，逐条删除/全清，沉淀不再黑箱）；crew 报告模板编辑器（任务页入口：占位符速查、恢复默认、"customized" 徽标）；定时任务最近 7 天运行分布条形（成功/失败双色，口径对齐 store）；摘录库 Agent 起草（多选 → 带"标题·类型/正文/我的批注"拼 prompt 交活会话出周报/笔记）；摘录来源 PDF 跳转带页码（批注收录时 source 写 #page=N fragment，点击经 addTab 流到 PDFViewerView 解析成初始页——深链链路：面板→路由→查看器）。
- 收官批（0.8.18）：下载归档规则编辑器（设置 Downloads 节入口 + 表格 sheet：扩展名/来源域 → 子目录增删，存储与运行时同源 "downloadArchiveRules"）；crew 规模上限可配（"crew.maxTasks" 2-10 默认 6，crewDispatch 校验读配置）；归档规则桥端点（GET/POST /downloads/rules——Agent 与自动化可代管整表替换）。





## [v0.8.17] - 2026-10-29
### Added

- 摘录库（0.8.17 融合旗舰）：阅读高亮、PDF 批注、网页划选统一沉淀进一个本地库（来源/类型/时间），跨文档搜索、类型过滤、一键导出 Markdown 笔记本（按来源分节、引用排版、备注加粗）；三个入口——阅读高亮列表行级"存为摘录"、PDF 批注列表右键"收进摘录库"（带页码引用）、划词工具条新增"摘录"（本地收录零模型调用）；面板挂 Agent 窗口新"摘录"目的地（计数徽标）；同来源同内容自动去重（重复收录只刷新时间戳）；上限 500 条 FIFO 淘汰（淘汰记墓碑随同步）。
- 摘录同步第十三域（excerpts）：服务端 DOMAINS 白名单加行（通用表零迁移）+ 客户端 SyncEngine adapter（墓碑/LWW/HMAC 反查照 jobs 域先例）；设置页同步类目开关自动收录（枚举驱动）；api-sync-smoke 扩 excerpts roundtrip 用例。注意：服务端生产部署需更新 API 二进制后摘录才真正跨设备（客户端先行，未部署时该域报错不影响其他域）。
- 第二批（0.8.17）：技能参数化——SKILL.md frontmatter 声明 vars 槽位（vars: 名单 + var-<名>-default/-desc 修饰行），useSkill 工具带 inputs 填值（缺失按失败约定报清单、default 兜底、{{占位符}} 替换），技能页"使用"弹填值表单（有 default 预填）；listSkills 输出带 vars 提示；SkillVars 解析/占位/渲染进 harness（9 断言）。记忆时间线：记忆页按月分节（当月单列）、批量清理模式（选择模式行首勾选、分节全选、一次删除 N 条）。同步多档案设计稿（docs/SYNC-MULTI-PROFILE-DESIGN.md）：三方案对比（domain 后缀推荐/payload 前缀否决/虚拟设备否决），服务端零迁移路线与落地拆分——待过目后实施。
- 收官批（0.8.17）：定时任务完成链（任务 A 成功后自动投递 B——setChain API 防自环，链是便利语义非契约，目标忙/不存在静默跳过）；crew 报告模板可自定义（UserDefaults "crew.reportTemplate"，占位符 objective/done/failed/duration/usage/tasks，未设置=内置结构）+ crew 完成通知正文附报告文件名（先落盘后通知）；下载自动归档规则（默认关：UserDefaults "downloadArchiveRules" 存 [{ext|domain, folder}]，首条命中移入下载根子目录、防 ".." 穿越、移动结果进 routine 通知）；新标签页最近文件过滤框（>3 个文件时显示）；同步类目开关副标题带待删墓碑计数（长期非零=该域同步持续失败的信号）。规划对账撤项两项（spike 实证）：PDF 大纲书签编辑（PDFKit 程序化建树写入后重读 outlineRoot 为 nil——document.write 不保真大纲）；双指灵敏度/滚轮平滑滚动设置（WebKit 无公开 API，按"勿做假 UI"红线撤项）。同步多档案设计稿已交（docs/SYNC-MULTI-PROFILE-DESIGN.md，方案 A domain 后缀推荐），按规划约定待设计过目后另行实施。
- 图片编辑器缩放与平移（用户实测反馈）：此前图片永远按原始像素显示（大图爆炸、小图不可辨、无法放大细看）——新增完整缩放体系：工具条 -/百分比/+/适应窗口/1:1（⌘=/⌘-/⌘0），捏合缩放（5%~800%），双击画布在"适应 ↔ 实际像素"间切换；平移走原生滚动（放大后两指/滚轮随意移动）；默认适应窗口不再被大图初始视图淹没。顺带修正画布坐标系既有偏差（displaySize 原来量带 padding 的外框、裁剪选框/多边形预览挂在 ZStack 上与手势坐标系差一个 padding——统一为图片本地坐标，缩放后不再放大暴露）。






## [v0.8.16] - 2026-10-28
### Added

- PDF 深水区（0.8.16 第一批）：加密 PDF 密码解锁（打开即密码浮层、错码原地重试、解锁后大纲/批注刷新——此前加密件直接卡白）；AcroForm 表单填写（工作台新增"表单"侧栏——文本字段行内编辑、提交即写 ⌘S 落盘，按钮/勾选只读展示；PDFKit 往返探针先行验证通过：建字段→枚举→填值→保存→复读无损）；PDF 阅读进度记忆（按文件路径哈希记 lastPage+zoom，重开自动回到上次位置）；PDF 合并/拆分进 UI（最近文件右键"合并 PDF…"/"拆分页码范围…"，PageRangeParser 管道复用，产物入账并在 Finder 选中）。
- 办公互转补全（0.8.16 第二批）：CSV→xlsx 纯数据写入器（极简工作簿 zip+XML 零依赖，数值-looking 单元格按数字写、前导零保持文本；roundtrip 写→读回直测进 harness）——表格查看器新增"导出 xlsx…"、convertDocument 与右键转换菜单支持表格→xlsx；扫描件 PDF OCR 直读（readPdf 无文本层自动 Vision OCR 兜底、显式标注 SCANNED、页上限 20，convertDocument 同步贯通——扫描件也能转出 docx/md）；pdfPageScreenshot 工具（单页位图给视觉输入，图表/版面/表单类问题不靠整页截图）；会话产物气泡（工具回执里的产物文件自动识别成可点 chip，点击直接进应用内查看器——转换/导出/crew 报告产物一键回看）。
- 收口批（0.8.16）：crew 依赖编排（crewDispatch 任务可带 dependsOn 指向前序下标——前序 done 才派发、failed/cancelled 级联跳过，"先采集再汇总"两段式一条指令跑完；并行窗口模式轮询门控、标签串行模式顺序天然满足）；定时任务重试策略可配（设置页 Scheduled Tasks 节 1-3 次，指数退避 30/60/120s，耗尽才发失败通知）；下载中心本周统计（面板摘要行：近 7 天完成条数与体积，完成即刷新）；视频下载完成 ffprobe 回执（时长/分辨率/编码进通知，与文档摘要同 opt-in 开关、零模型调用）；历史与书签轻量导出（JSON/CSV，书签导出钮改三格式菜单、历史面板新增导出菜单）；Remote 最近文件搜索（iPhone 端按文件名/类型过滤）。规划对账：翻译引擎可插拔撤项（spike 证实 TranslationSession 无法脱离 .translationTask 独立初始化，整页分段管线耦合代价高，系统开放独立 session 后再入池）；DPP 跨源动作路由撤项（0.7 切片二已交付 sourceFrame→frameProtocols 执行）。




## [v0.8.15] - 2026-10-28
### Added

- PDF 工作台（第一批：导航/批注/页面管理）：大纲+缩略图+批注三 tab 侧栏（缩略图懒生成、右键旋转/删除/上下移/提取本页）、页码跳转框与 "n/N" 指示、⌘F 全文查找（命中计数/上下条跳转）；批注工具条——高亮/下划线（划选即落注）、文字便签（点击落点弹输入）、箭头/矩形（拖拽绘制），批注列表点击跳转、右键删除，⌘S 另存带批注 PDF（PDF 多来自临时下载文件，统一另存而非写回）；页面操作 ⌘Z 可撤销（删除/重排/旋转记录逆操作）。PDFKit 操作收口 PDFWorkbenchModel（Store 层），视图零业务逻辑。
- Agent×PDF 五件：readPdf 支持 pages 页码范围（"1-5,8"、"3-" 开放区间，解析器进 harness）并按页分节带 [pN] 标记（长文档分段读、引用可溯源）；convertDocument 一体转换工具（pdf→md/txt/docx/rtf/html、文档→PDF 离屏渲染分页、多图合成 PDF、表格→md/csv/tsv，全部端上、只写产物不碰源）；PDF 查看器 ⌘⇧A 问 Agent（取文预填提问进活会话，对齐文档问答管道）；Jobs 面板本地 md/txt/csv 产出行内一键转 docx/rtf（转好在 Finder 选中）；crew 收尾报告自动落盘工作区（crew-<时间>-<主题>.md，逐任务状态/耗时/报告全文）并入账最近本地文件。
- UI「转换为…」与表单锚点：最近本地文件卡片右键按源类型列目标格式（PDF→md/txt/docx/rtf/html、文档/图片→PDF、表格→md/csv/tsv，与 Agent convertDocument 共用 DocumentConvert 管道，转好入账并在 Finder 选中）；图片编辑器新增直线、多边形（单击加点、点回首点闭合、虚线预览）与序号气泡（点击落位自动编号）三种标注工具；fillForm 回执带字段截图（逐字段取矩形裁图、垂直拼一张附回执——模型可视觉自检、用户回执可见，上限 6 字段）。
- PDF 选区上白板：PDF 工作台工具条新增"上板"——当前选区文本块带页码引用（文件名 · pN）进白板，与网页选区/截图上板同管线；运营周报一键导出 docx/rtf（复制按钮旁新增导出菜单，exportDocument 管道，转好在 Finder 选中）；⌘⇧F 集中搜索第六源——最近 50 个本地文件按文件名与内容快照命中（后台预热索引、内容命中带片段、回车进查看器，桥 /search/everything 同步）；下载完成自动摘要（opt-in 默认关）：PDF/Word/RTF 等文档下载完成后旁路生成一句话摘要进通知（设置页 Downloads 段开关）。核实撤项两项（均已交付）：全局默认字号 UI（0.7.20 已有）、下载行拖拽到 Finder（CompletedFileDraggable 已有）；Remote 文件面类型 chip 与远端打开核实为已交付（recentFiles 帧含 kind + iOS macwindow 打开）。





## [v0.8.14] - 2026-10-27
### Changed

- YouTube 非可视区预览播放器暂停：首页/列表页 hover 预览预创建的 <video> 被 WebKit 反复拦自动播（实测 30 分钟 898 条 consent block）——yt-playback-guard 每 1s 暂停非可视区 video，消除 CPU/预取带宽浪费；详情页播放不受影响（watch 页直接跳过）

### Added

- 文档导出为 Word/RTF/HTML：文档查看器导出菜单新增三格式（textutil 正向转换，Markdown 标题/列表保结构）；Agent 新工具 exportDocument——产出正式 docx/rtf 交付文件（白名单路径，Markdown 结构保留）
- 表格编辑撤销/重做：⌘Z/⌘⇧Z 与头部按钮（快照栈上限 100 步）；SpreadsheetBuffer 快照栈纯逻辑进 harness（Swift 6.4 对 nonisolated struct 的 [[String]] append 重载解析 bug 以 Snapshot 包装 struct 绕过）
- 表格打印：表格查看器 ⌘P——网格转 HTML table 经隐藏 WKWebView 走系统打印面板（表头底色/边框/防跨页断行）
- /templates 会话模板命令：无参列出全部（内建周报/翻译/比价 + 自定义），带名输出骨架与待填变量清单
- 图片打印：图片编辑器 ⌘P（横竖向随图、居中适配上纸）
- zip 右键压缩为…：新标签页最近本地文件卡片右键一键压缩（同目录落同名 zip）
- readSpreadsheet 分页：offset 参数跳行 + maxRows 截断，大表可逐页遍历全量
- Agent 新工具 listRecentFiles（最近本地文件清单，可按类型过滤）与 batchRename（批量重命名，逐对校验存在/冲突）
- 产文件入账补全：zipFiles 产物记入最近本地文件
- 表格查看器选区画图：点击选格、按住 ⇧ 点击扩展成矩形选区，工具栏"Chart with AI"一键把选区子矩阵（TSV，行 60/列 12 封顶、超限注明截断）交给活 Agent 会话，由模型按数据形态挑图型渲染到白板。
- 表格查看器列宽调整：拖表头右缘 6pt 手柄调宽（56-640pt，手柄不吃排序点击），按文件路径哈希+工作表记忆、重开保持；列宽改固定值后表头与数据列严格对齐（原 minWidth 自适应在长内容下会跨行错位）。






## [v0.8.13] - 2026-10-27
### Added

- xlsx 多工作表：表格查看器底部工作表标签栏（SpreadsheetReader 新增 sheetList），切换重载（排序/筛选/编辑态随切换重置）
- 图片操作历史面板：编辑器工具条新增历史按钮——每步操作带名入栈（旋转/裁剪/标注/调色…），点击任意一步跳回（其后步骤丢弃），栈底为原图
- 引用角标深化：Agent 回答下方渲染本回合工具结果里的来源 chips（[1][2] + 文件名/域名），点击浏览器/访达直达
- 会话模板 /templates：内置周报/翻译/比价三骨架（{{变量}} 占位、未填保留），自定义模板 UserDefaults 持久化；/templates 列表、/templates <名> 输出"复制即用"骨架
- Agent 压缩三件套：zipFiles（多路径 → 单 zip，工作区内）、unzipArchive（解压到指定目录或工作区默认文件夹）、tableExport（xlsx/csv/tsv → csv/md，写工作区）——与 listArchive 凑齐压缩包与转换工具面
- batchDocuments 逐文件进度：JobRecord.progress/detail 逐文件更新（N/M: 文件名），Jobs 面板与桥可见——整批不再黑盒
- 截图直通编辑器：截图保存的 PNG 自动在当前标签打开（图片编辑器），立刻标注/裁剪
- 文档打印与导出 PDF：文档查看器头部新增打印（⌘P 同款系统面板）与"导出 PDF"（整页高度 createPDF，NSSavePanel 选落点）
- 文档问答：文档查看器一键取文预填 Agent 提问（DocumentText 取文 8000 字注入），问文档不用复制粘贴
- 定时/批量产文件自动入账：batchDocuments 生成的 .summary.md 记入最近本地文件（新标签页与 Remote 文件面可见）——产出可追溯




## [v0.8.12] - 2026-10-27
### Fixed

- 本地文件打开断链修复（自查抓到，发布前）：isOpenableFile 白名单缺 csv/zip/docx 等新查看器类型——地址栏/拖入全被当搜索词；桥 /navigate 的 file 路径被 URL 启发式吞掉且缺四个新查看器分支（各自 setState）；本地路径直通（navigateToURL 与桥 /navigate 同语义：存在的文件路径先于 URL 启发式）；查看器挂载期间地址栏与 /state 报文件路径而非 webview 里残留的旧页 URL

### Added

- 表格直开查看/编辑器（旗舰 A）：CSV/TSV/XLSX 拖入/本地打开进网格标签页（冻结表头/行号/双击单元格编辑/列头点击排序/关键字筛选/A1 跳转/状态栏）；⌘S 保存带 .bak 快照 + 原子写，xlsx 提示缓存值口径
- Agent 表格编辑工具 editDocument：.csv/.tsv 单元格 A1 写回（与查看器同一 SpreadsheetBuffer 写层，.bak 快照 + 原子写）；xlsx 明确报错无公式重算、富文本文档只读提示导出
- 图片编辑器（旗舰 D 核心，macOS 预览量级、零第三方依赖）：png/jpeg/heic/tiff/gif 拖入直开——旋转 90°/翻转、拖拽裁剪（自由/1:1/4:3/16:9 比例锁）、标注（画笔/箭头/矩形/椭圆/文字/像素化马赛克）；⌘S 保存（.bak 快照+原子写，heic 走 CoreImage）、⌘Z 单步撤销（20 步栈）
- ZIP 直开浏览（旗舰 C）：zip 拖入 → 条目树（嵌套缩进/大小/中文文件名），文本/图片条目单条预览；"解压到…"后台 ditto + 完成通知（rar/7z 明确不支持）
- Word/RTF/ODT 直开查看器（旗舰 B）：textutil 转 HTML 保结构渲染（标题/列表/图片自适应）；⌘F 文档内查找（高亮+计数）；标题大纲侧栏（h1-h3 点击滚动）
- 图片调色（旗舰 D 21）：亮度/对比度/饱和度/锐化滑杆（CIColorControls 实时管线），Apply 烙进 ⌘Z 栈；导出为 PNG/JPEG/HEIC（NSSavePanel 选落点）
- 图片 OCR 取文字（旗舰 D 22）：编辑器工具条一键 Vision 识别（中文/英文），结果浮层可复制——复用 ocrImage 管线
- Agent 压缩包探查工具 listArchive：zip 条目清单（路径/大小/目录标记，60 条封顶）——zipFiles/unzipArchive 后续批次补齐，解压现走 UI 或 runCommand ditto
- 最近本地文件：openLocalFileInTab 统一记账（20 条），新标签页"最近本地文件"区一键重开；多文件拖入各自开标签（首个当前、其余后台）
- 表格 → 指标导入直通：运营指标导入 sheet 预填当前打开的 CSV/TSV 文件（跳过文件选择器）
- 文档加入阅读列表：文档查看器头部一键（正文前 400 字作 detail）
- Agent 批量文档处理 batchDocuments：白名单文件夹内全部 csv/tsv/txt/md 各跑旁路摘要 → 同目录 .summary.md，JobRecord 进 Jobs 面板（≤20 文件）
- Remote 最近文件面：手机看 Mac 最近打开的本地文件，一键在 Mac 重开（recentFiles 帧 + openRecentFile 命令）





## [v0.8.11] - 2026-10-27
### Added

- Remote 定时任务面：手机新建/启停/删除/查看 Mac 上的定时任务（tasks 帧 + 五个远端命令；内置任务保护不可删），Agent 首页新增"定时任务"入口
- crew 完成远端通知：urgent 级直推（目标 + 完成/失败计数 + 总耗时），点击直达 Agent 面板——长任务不必盯着
- 审批卡透传互斥：手机在线时 Mac 面板不弹审批卡（改一行"已发送到手机"指引，Handle Here 随时收回），远端先响应为准；Settings ▸ Agent 新增透传开关（默认开）
- 标签快照恢复面板：概览按钮右键"Recently Closed Tabs…"列出本窗最近关闭队列（新→旧），逐条点恢复（保留无痕/容器身份，恢复即从队列摘除）
- ⌘⇧F 预览面板：检索结果分栏——右侧跟随键盘选择渲染命中首屏（源类型/标题/URL/会话正文片段或最近对话摘录），回车才真正跳转
- 夜间批处理档：免打扰时段预算放宽 ×3（不是硬扣）——夜间跑的 crew/定时任务产物照常通知，早晨一并看到；设置随 NotificationPolicy 持久化
- 下载"另存为"：完成行右键选目录移动产物（可改名），移出下载目录即从台账移除
- 历史按域名批量清理进面板：右键"Delete All from domain (N)"任意分组模式可用（确认带估删条数）
- 稍后读闭环：列表右键"Continue Reading (N%)"续读；"Auto Mark Read at 60%"开关（默认关）开启后打开高进度条目自动勾已读
- 技能检查更新：URL 安装的技能右键"Check for Updates"——重下远程内容 SHA-256 比对，变更即重装（来源与 hash 持久化，reload 并回）
- Agent 输出长度档：设置 ▸ Agent 三档（简洁/标准/详尽），注入 <output_rules> 层（档位在前、standard 不注入）；会话级指令仍可覆盖
- 工具结果引用回链：readTab/readFile 等结果卡自动识别首条 http(s) URL 或存在的文件路径为可点链接（浏览器/访达回看）
- Jobs 三栏并行看板：面板头按钮切换 正在跑/排队/今日完成 三栏视图（每栏封顶 12 条）
- Remote 免打扰透传：手机查看 Mac 免打扰时段/预算/扣留数，一键切换夜间批处理档
- Remote 下载监控：手机看下载列表（状态/进度条），单条暂停/恢复
- 稍后读/监视收件箱核实记档：监视变化已全量进收件箱（v0.8.8 Ask-Agent 已覆盖无分析场景）——规划稿该条为存量重复，无需新代码




## [v0.8.10] - 2026-10-26
### Added

- crew 可靠性三件：跨窗 worker 失败自动换窗重试一次（空闲会话池选 alternate）；crewStatus 摘要带逐 worker 耗时与重试标记；crewCancel/cancelAll 级联取消目标窗口已派发的回合（不再只标本地状态让那边继续烧模型）
- 会话移交 handoff v2：源窗口跑着回合也允许移交——排队消息与待批审批整体随会话带走（待批操作如实拒绝并留说明），源回合自然完成后结果落盘同一会话；空闲源保持原"移交+源回空会话"语义
- JobStore 同步域（第十二域）：作业账本跨设备（dismiss 走 tombstone、upsert 不盖戳防 LWW 反转）；服务端 DOMAINS 白名单加 jobs
- Agent 写入回滚：回合内对书签/阅读列表的增删记成可撤销改动组（快照含原 id/时间戳，逆序回放还原）；GET /agent/undo 列组、POST /agent/undo/revert 一键还原
- 定时任务审计页：轨迹页新增 7/30/90 天窗口的按任务聚合（次数/失败率/平均耗时/最后错误）
- 标签分组 v2：groupTabs 工具按"正在进行的事"聚合（≥2 个未分组标签成组、名称从页面标题自动建议）、分组面板整组挂起（跳过选中标签）
- 历史去重向导：识别语义重复（同规范 URL——scheme/尾斜杠/utm 等追踪参数归一），一键合并（保留最新、次数相加、标题取最长）；历史头部 Dedupe… 入口
- 每日简报纳入页面监视：近 24h 有变化的监视（名称/变化次数/AI 分析摘要）进运营简报 digest
- 技能分享：右键 Share… 出直链 + 可扫 QR，对方 Skills → Install from URL 即装（导入照跑风险扫描）
- 下载中心 v2：同源重复提示（近 7 天同文件复用最新副本，剥签名参数归一）、菜单"Retry All Failed"失败批量重试




## [v0.8.9] - 2026-10-26
### Fixed

- YouTube 详情页自动播放（0.8.7 用户实测回归）：新标签页建起的 webview 烙的是默认 requireUserAction，之后导航到视频站策略不变——自动播被 PageConsentRequired 拦、kick 的信任手势在 WebContent 进过一次后台后失效（统一日志实证）。修复：didFinish 发现"视频站 + 本应 allowAll 但创建期烙了限制"时按工具栏授予同款路径就地重开一次（保留无痕/容器身份，站点显式 block 不触发）；真机验证 watch 页 paused=false 自动播。/state 的 tabs 增加 autoplayPolicy 探针字段
- 阅读进度被"未滚动过的打开"清零（E2E 套件 189✓/1✗ 抓到）：关标签时 tracker 对从未滚动的页面采集 scrollY=0 覆盖已有进度，重开不再恢复——capture 对 ratio<2% 且已有 ≥2% 进度时跳过写入

### Changed

- 执行套件确定性化：20 处"回合结束立刻读会话文件"改为带 marker 轮询（DiskStore 500ms 防抖窗口内读旧文件是预算等 5 项时序不稳的根因）；/agent/trace 取会话 id 同样轮询

### Added

- 崩溃/强杀恢复安全网：应用激活时若窗口仍零标签自动重跑会话恢复编排（锁屏/未激活启动时首窗内容不构建、恢复整段不执行的兜底；排除终止流程，最多补跑 3 次）
- 强杀恢复探针 tools/crash-restore-probe.sh：N 轮真·强杀（不先 quit）→重启→标签恢复断言，实测 19/20 与 20/20 通过
- 自研整页翻译（v0.8.8 旗舰 9）：翻译条默认走用户自配模型的 AI 双模式——替换式（原文就地换译文、可完整还原）与双语对照；Google 挂件降级为"更多"里的后备（页面内容出第三方的固有缺陷在提示里写明）
- 运营登录态指引（A3）：账号健康检出 opsLoginRequired 时给出一步式引导——打开登录页（适配包可声明 loginURL，缺省站点根）、OAuth 弹窗预期说明、登录后一键重新检查；saveDPPAdapter 工具同步支持 loginURL 参数
- 密码填充多账号：同域多条凭据时提示条展开账号胶囊选择；登录表单字段识别放宽（autocomplete → 名称关键词 → placeholder → 相邻 label 逐档打分），div 登录布局（无 <form>）此前完全不触发检测、现可识别
- 跨窗 crew v2：crewDispatch 新增 windowMode——子任务轮转派给其他窗口的空闲 Agent 会话（每窗独立工具作用域与档案、真并行回合），报告与用量（含逐 worker token/模型）经 crewStatus 汇总回领队；无其他空闲窗口时明确报错并提示退回标签模式
- PageWatch 变化一键追问：收件箱监视行新增"Ask Agent"——带监视名与 AI 分析摘要发起新回合
- 整页翻译术语表：记忆里 category=translation 的条目按站点作用域（scope=本站或 global）注入翻译系统提示，"这个站把 X 译成 Y"经记忆面板维护即生效
- 启动审计进诊断包：LaunchAudit 快照（总耗时/逐阶段/预算判定）随诊断导出为 launch-audit.json，回归对比不再翻日志




## [v0.8.7] - 2026-10-25
### Fixed

- 切换到标签建议修复两处断链：openTabs 此前无人赋值（UI 与桥都没喂，功能从未生效）；桥 /suggest 被 buildImmediate 参数默认值绕过属性——现 URL/标题命中均首位返回 openTab（桥实测）
- 集中搜索会话片段：命中 range 改在原文上现算（此前取自小写副本，跨串索引是崩溃形态）
- 集中搜索跳转：命中会话即当前会话时直接滚动（此前 onChange 只覆盖切换会话路径，同会话永不跳）
- 下载建议条：清空输入才复位"忽略"，不再骚扰刚生成的下载指令
- 技能导出：单 md 技能落点强制 .md 扩展名（Save 面板敲 .skill 会让 import 拒收）
- 内联计算器/切换标签建议的选中行为：计算结果复制到剪贴板（此前回车会导航 calculator:// 报错）、openTab 选中即切标签（此前重复导航）
- release-smoke 锁屏免疫：等激活真正生效（≤8s），屏幕锁定时阅读模式检查显式 SKIP 而非假阳性（实测锁屏下 isActive 恒 false 会连挂两条）
- 锁弹层"本站拦截"计数提示的格式键对齐（%d→%lld）
- Skill 分发闭环（计划验收补跑）：自家导出的 .skill 包此前导入器不认（只收 zip/目录/md）——.skill 按 zip 容器导入；桥 /skills/delete 对目录技能删整目录（只删 SKILL.md 会留 companion 残壳占名挡重导入）；新增 POST /skills/export 端点，E2E 全链路（导出→删除→导入恢复 SKILL.md+伴随文件）实测通过



### Changed

- 快捷键速查表修正：Agent 发送键为 ↩（Shift/⌘↩ 换行）、Find Next/Previous 去重（已在可自定义列表）

### Added

- 查缺补漏批：Vim 模式设置开关（设置▸键盘，含搜索登记）、下载建议静音站点管理行（设置▸下载，一键解除）、批量下载批次卡片汇总分片速率、Tab-to-Search 关键字匹配纯核进单测
- i18n：v0.8.6 新增界面文案三语补齐（73 键：隐私面板/时间线/速查表/技能分发/下载建议等）
- 书签标签 HTML 往返：导出写 TAGS 属性、导入读回（属性序不定/空白清理），此前导出→导入一轮 tags 全丢
- 桥新增 GET /permissions（规则 + 矩阵快照）、/settings 暴露 vimModeEnabled；release-smoke 固化地址栏旗舰探针（计算器首条 + openTab 首位）



## [v0.8.6] - 2026-10-25
### Added

- 地址栏旗舰：切换到已打开标签（URL/标题命中建议 ⧉ 跳转）+ 内联计算器（输入算式首条出结果）+ Tab-to-Search（输入引擎关键字按 Tab 进入搜索模式）
- 隐私与安全面板：站点 × 权限（相机/麦克风/联合/位置）矩阵三态管理（未设置→允许→拒绝）、拦截统计与保护开关一站查看、按列/按站批量重置
- 锁弹层增强：HTTPS 证书摘要补组织与有效期窗口、本站累计广告拦截计数行
- 批量下载引擎逐项实时速度（媒体秒进度显示倍速、分片进度显示 seg/s）
- Vim 模式（实验）：j/k/h/l 滚动、gg/G 顶底、x 关标签、t 新标签、/ 查找，仅页面焦点生效
- 书签标签系统：书签可打 tag、编辑器 comma 分隔输入、面板标签条点击过滤、搜索命中 tag
- Skill 打包分发：右键导出 .skill 包（目录整包/单 md）、从 URL 直接安装（GitHub raw zip/md）、导出成功可直达 Finder
- 集中搜索会话正文：命中显示片段副标题，回车载入会话并跳转高亮该轮（查找框预填查询词）
- 阅读模式 AI 摘要：旁路流式调用（不占 Agent 回合），摘要/要点两档，可复制
- Agent 工具统计：统计页新增工具使用卡（调用数/失败率/平均耗时条形），能力页每个工具带 30 天调用徽标
- 历史时间线视图：第三分组档，按天 24 小时访问直方图 + 峰值小时
- 下载智能建议：输入框检测到媒体/文件链接提示"用下载引擎"，多链接建议批量，可按站点静音
- 启动路径审计：首窗出现时打印总耗时 + top5 耗时阶段，超 700ms 预算标红（fault 日志）
- 诊断内存快照按钮：本进程 phys_footprint/resident + 各窗口标签数一键入日志
- 键盘快捷键速查表：设置▸快捷键一键打开全量速查表（含硬编码键），支持打印/导出 PDF
- 下载完成通知动作按钮：直接打开文件 / 在访达中显示
- 地址栏 Tab 补全、固定标签关闭确认、阅读高亮导出 .md


## [v0.8.5] - 2026-10-25
### Added

- **运营数据同步域 promotion（0.8.5）**：PromotionStore 七类数据（目标/帖子/账号/实验/互动/战役/竞品来源）进同步（第十一类域），HMAC client_id + AES-256-GCM 密文 + LWW 合并 + tombstone 删除追踪；服务端白名单加入 `promotion` 并修复 `workspace` 遗漏。纯逻辑 `SyncPromotion.merge` 进 harness。
- **跨窗口 Agent 会话指示器（0.8.5）**：Agent 面板头部新增 `⧉ N` 指示器——其他窗口有 Agent 会话时显示，运行中高亮；点击弹出列表查看状态并一键切换窗口。
- **下载完成通知操作按钮（0.8.5）**：下载完成通知新增 Open / Show in Finder 操作按钮（UNNotificationCategory DOWNLOAD_COMPLETE）；NotificationRouter 处理两个 action（打开文件 / 在 Finder 中选中）。
- **地址栏 Tab 补全（0.8.5）**：URLBarField 新增 Tab 键补全——按 Tab 自动填入首个建议的 URL（Shift+Tab 无操作）；`suggestion(at:)` 方法加入 AddressSuggestionsModel。
- **固定标签关闭确认（0.8.5）**：固定标签的右键菜单新增 "Close Pinned Tab" 操作（普通关闭按钮对固定标签已隐藏，此处补上右键关闭入口并提醒用户）。
- **阅读高亮导出为 .md 文件（0.8.5）**：ReaderHighlightsSheet 新增 "Export as .md" 按钮——NSSavePanel 选路径，高亮 + 备注保存为 Markdown 文件（使用已有 ReaderHighlightStore.markdown）。


## [v0.8.4] - 2026-10-24
### Added

- **每日运营循环（0.8.4 第一批）**：新增 OperationsLoop——把散落的采集/提及/排期/回复/竞品/归因收进一条循环，汇总为一条 Jobs 条目 + routine 通知（"今日运营：N 件事"）；可定时 09:00 或手动 ▶ 触发，触发后把待办清单交给 Agent 逐件处理。纯逻辑 `OperationsLoopPlan` 进 harness（1513/0）。
- **归因→选题回流（0.8.4 第一批）**：Attribution 面板新增"表现最佳"——已发帖按浏览增长排序，top 3 + 最差，每条可一键生成同角度选题（交给 Agent 改写入库）；周报新增归因洞察段。
- **DPP Studio 圈选（0.8.4 第一批）**：新增 `pickElement` Agent 工具——激活当前标签的元素拾取器，等用户点击 30s 内返回 CSS 选择器 + outerHTML；模型用它获取精确选择器再调 `saveDPPAdapter`，闭环自定义渠道适配。
- **密码健康（0.8.4 第二批）**：`passwordHealth` Agent 工具——扫已保存密码的弱密码（短/常见/无混合）/重复（同密码跨域名）/过期（180 天+），只报域名和问题，不暴露密码。纯逻辑 `PasswordHealth` 进 harness。
- **文件整理作业（0.8.4 第二批）**：`organizeFiles` Agent 工具——按扩展名/日期/正则计划文件移动，先预览 → 用户批准 → execute=true 执行；跳过文件如实报告。纯逻辑 `FileOrganizerPlan` 进 harness。
- **素材库渠道变体生成（0.8.4 第二批）**：`addCampaignAsset` Agent 工具——复制源图到战役素材目录，按渠道规格（X 1200×675 / 小红书 1080×1440 / OG 1200×630 / 掘金/V2EX）用 CoreGraphics 居中裁剪生成变体，挂到战役 `assets`。纯逻辑 `CampaignAssetPlan` 进 harness。
- **表单填充（0.8.4 第三批）**：`fillForm` Agent 工具——按 selector+value+kind（text/select/checkbox）填表；提交按钮只定位不点击（人工批准红线）。纯逻辑 `FormFillPlan` 进 harness。


## [v0.8.3] - 2026-10-23
### Added

- **DPP 运营契约 `ops/1`（0.8.3 第一批）**：把运营工作台需要的能力变成 DPP 的稳定声明名——`opsAccount/opsPosts/opsMetrics/opsComments/opsMentions/opsSearch/opsComposer/opsAnalytics/opsCompetitor` 视图，`opsCompose`（只填表，local）/`opsPublish`（persist，必须批准）/`opsReply`（outbound，必须批准）/`opsSearch`/`opsRefresh` 动作，`opsReady/opsLoginRequired/opsBusy/opsPosted/opsError` 信号。纯逻辑校验器强制安全不变量（填表与提交分离、发布/回复必须走审批、run/视图结构完整），并输出能力集与警告；进 harness（1408/0）。
- **DPP Studio 自定义适配包工作台（0.8.3 第一批）**：设置 › AI › DPP 协议 › 第三方适配新增 Author…——载入 ops 模板或已安装包、编辑协议 JSON、校验契约、在当前标签页**只读试抽取**（打印前几条字段值，不执行 compose/publish/reply 动作），保存为**禁用草稿**（可显式勾选立即启用）。运营页新增 DPP Ops 就绪矩阵：每个渠道显示适配包/`ops/1` 能力/健康度（ok/suspect/autoDisabled），无适配时明确标注"通用降级"并提供 Author 入口。
- **官方运营适配包（0.8.3 第一批）**：`docs/dpp-adapters/ops/` 新增经公开 DOM 核对的 `v2ex-ops`（主题回复）、`hackernews-ops`（条目/用户评论）、`juejin-ops`（文章评论 + 只填不发的回复）、`juejin-compose-ops`（沸点填表 + 人工批准的发布）；README 写明契约、安装、验证与"需登录的渠道用 Studio 自建"的边界。适配包元数据新增 `opsVersion/verifiedAt`，健康记录持久化（最近成功/失败/错误），桥 `/dpp/adapters` 透出能力、ops 版本、校验错误与健康明细；Agent `saveDPPAdapter` 接入 ops 校验，默认保存为禁用草稿（`enabled=true` 才直接启用）。
- **运营日历 + 今日队列（0.8.3 第二批）**：运营页新增月视图，聚合草稿排期、已发帖、战役开始日与 Runbook 步骤；今日队列列出到期/逾期的草稿与步骤，可直接改期（明天/下周/清除）或交给 Agent。纯逻辑 `PromotionCalendar` 进 harness（月视图 42 格、逾期判定、周渠道计数）。
- **发布日 Runbook（0.8.3 第二批）**：战役菜单新增 Runbook…——按版本发布/功能发布/复盘模板生成 T-1/T0/T+1/T+7 时间线（每平台 4 步），落到日历并显示完成进度；发布步骤由同战役同平台的已发帖自动满足，其余步骤可手动勾选；重新生成会明确提示清空手动勾选。
- **互动回复台（0.8.3 第二批）**：互动台账改为按待处理/超时/优先级排序的回复台（SLA 24h 提醒、72h 逾期），每行显示等待时长与回复率；点开回复台可套模板、让 Agent 拟稿，或「Open & Fill」——优先用 DPP `opsReply` 声明的选择器填入回复（只读取声明，不执行动作），退回复用安全选择器，**永远停在发送前**；用户自己发送后 Mark Replied。
- **账号健康检查（0.8.3 第二批）**：DPP Ops 每个渠道新增 Check——在**后台标签**打开 composer，只读检查 `opsLoginRequired` 可见性 / `opsAccount` 条目 / `opsComposer` 是否可达，给出 Ready / Login required / Adapter missing / 无信号，然后自动关掉标签；不读 Keychain、不发布。判定逻辑进 harness。
- **运营简报 2.0 + 一键开始今天的运营（0.8.3 第三批）**：每日简报新增运营段——今日到期/逾期事项、待回复（含逾期）、进行中战役进度、DPP 运营适配就绪渠道数；空工作台不写"0 件事"。运营页标题栏新增 ▶ 入口，一键把「今日队列 + 互动台账 + Runbook 到期步骤」交给 Agent 开始当天运营（发布/回复仍需人工批准）。
- **增长实验生命周期（0.8.3 第三批）**：新增 Experiment——假设、主指标（浏览/点赞/评论）、变体、每个变体的计划样本数、战役范围、决策（进行中/采纳/否决/证据不足）。按 `variantLabel` + 已发状态 + 战役过滤统计；**每个变体都达到计划样本量才允许下结论**，并列不选赢家，样本不足只报进度；周报新增实验段，决策与结论随报告导出。纯逻辑 `PromotionExperimentAnalysis` 进 harness（1467/0）。
- **竞品/市场监测（0.8.3 第三批）**：运营页新增 Market Watch——添加竞品价格/功能/更新日志页面，Check 时在**后台标签**只读打开，优先用适配包 `opsCompetitor` 视图展平成行、否则读正文文本；与上次快照按行归一化 diff，只报告新增/删除行，无变化保持安静。变化可一键交给 Agent 转成选题；不登录、不点击、不做批量爬取。纯逻辑 `PromotionCompetitorDiff` 进 harness。
- **平台指标导入（0.8.3 第三批）**：无 DPP 适配/无采集端点时的兜底——导入平台导出的 CSV/TSV，自动识别分隔符与中英文列名（浏览/播放/阅读、赞/点赞、评论、URL/标题、日期），按 URL 优先、标题精确匹配帖子；导入前预览匹配结果，同一天快照覆盖而不是重复堆叠。纯逻辑 `PromotionMetricsImport` 进 harness（1488/0）。
- **归因转化 v1（0.8.3 第三批，跨栈）**：desire-api 新增迁移 `0017_growth_events`、公开匿名事件 `POST /growth/event`（page_view/download_click/first_launch，120 次/分钟/IP，限定产品页 CORS）与登录态聚合 `GET /growth/summary?days=`（总量/逐日/战役/来源）；**只存事件与 UTM 标签，不存 IP/Cookie/UA/账号标识**，表结构已核验无 PII 列。产品页新增 `website/growth-beacon.js`（UTM 透传、下载点击、DNT/localStorage 关闭、无 Cookie）；App 新增 Attribution 面板（与同步登录态共用，展示页面浏览→下载→首启漏斗 + 点击/安装率 + 逐日柱状 + 战役/来源 Top；未登录/无数据/未部署都有明确空态）与首启上报开关。本地 E2E 已验证：4 条事件入库、非法事件 422、未登录 401、campaign/source 聚合正确、CORS preflight 通过。**发版日需要部署 API 迁移与新二进制、并部署产品页 beacon**，步骤见 `docs/GROWTH-ATTRIBUTION.md`。





### Fixed

- **思考等级按服务能力映射（0.8.3）**：部分网关的取值表不是标准词——实测 AMD 网关返回 `Supported types are xhigh (default), medium, and low`，发 `high` 会 400（用户看到的"最高不支持"）。现在从服务端报错里解析支持列表并按 `endpoint|model` 记住：UI 选 Highest（high）映射到该服务的最大档 `xhigh`/`max`，Medium/Low 各取对应词；菜单只列这个模型真正支持的档位，明确不支持时才显示 Off + 原因。不再自动把全局设置改成 Off，也不再往对话里塞降级提示。
- **记忆面板搜索行溢出（0.8.3）**：搜索框 + 三段式筛选（全部/Pinned/Pending review）在窄面板下会横向超出窗口，右侧 "Pending review" 被裁掉。三段控件的最小宽度由系统决定，`ViewThatFits` 也压不下去；改为「搜索框吃掉剩余宽度 + 紧凑筛选菜单（当前项打勾）」，菜单只占自身内容宽，300pt 离屏渲染实测不溢出。
- **批量下载卡死占用并发槽（0.8.3）**：看门狗此前只处理"有进度时间 + 有 jobID"的项；从未回调进度、或 cancel 后 completion 丢失的项会永久占槽（第 10 个卡住、11/12 不开始）。现在无进度时回退到进入 downloading 的时刻；cancel 后 60s 仍无收尾则本机强制失败（attempts+1、释放槽位、继续队列），纯判定逻辑 `BatchStallPolicy` 进 harness。
- **B 站反广告拦截占位卡（0.8.3）**：B 站检测到广告拦截后会把广告位换成「该内容被 AdGuard/AdBlock 类插件屏蔽…」的灰色占位卡。离屏 WKWebView 实测真实 DOM：占位组件是首页推荐轮播里的 `.extension-tips-v2`，宿主为 `.vui_carousel__slide/.carousel-area`——**没有 card/feed/li 类名**，此前按类名扫描完全命中不到；且 CSS 隐藏后 `innerText` 为空，文案兜底也失效。现在按 `.extension-tips-v2` 整卡移除、CSS 用 `:has()` 首帧就不渲染、文案兜底改 `textContent`；同时补了新版播放器/信息流选择器与 1s 统计节流。本机本地规则覆盖已更新（`VideoAdRules/bilibili.js|.css`），重启并刷新 B 站可立即验证；下个构建内置后即可删除覆盖文件。
- **YouTube 假加载 / 自动播放时灵时不灵（0.8.3）**：实测同一条视频在 `allowAll` 策略下正常自动播放；在 `requireUserAction` 下画面已缓冲 20s 却 `paused=true, currentTime=0`，点播放立刻起播——根因是 WebKit 播放策略只在 webview 创建期烙入（空白新标签/从非视频页同标签跳进 YouTube 时已定格）。原补播只试两次（1.2s/3.2s），且页面在后台时直接跳过，开在后台标签的视频永远等不到。现在补播延到 30s 多档重试、每次按页面可见性等待、切回该标签时再起一轮；用户点在播放器/视频上即停手，SPA 换视频重置。离屏实测：requireUserAction 下 6s 补播从 `paused/0s` 进入播放。
- **批量视频任务在重新构建后消失（0.8.3）**：启动恢复此前只落盘 `running` 批次，完成的批次（面板里可回看/重试/删除的任务记录）从不写盘，进程一换就整行消失。现在 running 全部 + 最近 12 条 finished 一起持久化；启动时按原状态恢复（running 仍以暂停态等待继续，finished 保留完成/失败/跳过行，不自动续跑），取消的批次仍不落盘。文件仍沿用 `batch-media-unfinished.json`，旧文件没有 state 键按 running 处理。
- **YouTube 自动播放后一直缓冲（0.8.3，用户实测"自动播放了但马上失效"）**：广告拦截 CSS 把广告浮层/模块设为 display:none，但 DOM 节点仍在；旧版 `adShowing()` 只查选择器不看可见性，广告结束后隐藏节点仍让状态机永久判定"广告中"，媒体源被摘掉、静音，正片永远缓冲。现在浮层类信号必须真的可见（`.ad-showing/.ad-interrupting` 仍按播放器 class），并加 15s 兜底：媒体源摘除超时仍处广告态就还原并继续播放（宁可放跑一支广告也不毁正片）。本地 fixture 回归（隐藏浮层 + 广告 class 移除后 src 恢复、播放器退出广告态）通过。




## [v0.8.2] - 2026-10-22
### Added

- **运营战役 Growth Cockpit（v0.8.2，第一批）**：运营工作台新增 Campaign 层（目标 → 渠道 → 内容 → 数据），帖子可用 `campaignID` 关联战役；新增 6 个渠道档案（X / 小红书 / V2EX / 掘金 / 即刻 / Hacker News，含语气、长度上限、标签、composer 起点）。`PromotionCampaignBuilder` 从版本 + 事实亮点确定性生成各平台草稿（标题/正文按渠道裁剪、每条带 UTM 链接、排期按渠道错开），**全部以 draft 入库，绝不自动发布**；无亮点拒绝生成，避免空泛营销稿。运营页新增 Campaign 区块（进度/下一排期/状态菜单/交给 Agent 继续），新建 Campaign 表单可填版本、亮点、渠道与起点。桥新增 `GET /promotion/campaigns`、`POST /promotion/campaign/generate|status|remove`；Agent 新增 `promotionCampaign`（list/generate/status）。验收：桥生成 X/V2EX/小红书 3 平台 3 草稿，campaignID 正确关联、正文均含 UTM，状态可切 scheduled，测试数据已清理；harness 13 项（1293/0）。发布流水线（填 composer + 人工确认发布）、提及雷达、产品内分享入口仍待后续批次。
- **运营发布准备（v0.8.2）**：草稿行新增 Safari 按钮——打开渠道 composer（预设 composerURL，可覆盖）并把标题/正文填进常见输入框（contenteditable/textarea/input，按平台选择器尽力匹配），**绝不点发布**；界面与回执明确要求用户检查后自己按 Publish，成功后再 Mark Published 记 URL。填入失败会说"页面可能改版、请手动粘贴"，不假装成功。桥新增 `POST /promotion/publish/prepare`。验收：本地 fixture composer → 标题+正文均填入（`filledTitle/filledBody=true`），未触发发布按钮；测试草稿已清理。
- **提及雷达（v0.8.2）**：运营页新增 Mention Radar——可添加搜索引擎/社区入口（`{query}` 模板，预置 DuckDuckGo/Bing/V2EX/HN），离屏 webview 扫描关键词，抽取包含关键词的链接与上下文，按 URL 去重后写入互动台账（kind=mention）；不登录第三方、不自动回复。支持来源开关/删除、关键词扫描、上次扫描时间；桥新增 `GET /promotion/mentions/sources`、`POST /promotion/mentions/source|scan`。验收：本地 fixture 搜索页 → 首次 added=1、重复扫描 added=0，台账只有一条 mention，测试来源与条目已清理；harness URL 模板/去重/过滤 7 项（1300/0）。
- **产品内“分享 Desire”（v0.8.2）**：Help 菜单新增 "Share Desire…"——渠道化文案（X / 小红书 / V2EX / 掘金 / 即刻 / Hacker News）、带 UTM 的产品链接与二维码；文案可编辑、可复制，链接可复制/打开产品页；不发网络请求、不自动打开社交平台。桥新增 `POST /promotion/share`（channel/version → caption/url）。验收：桥对三渠道返回正确 slug/UTM/文案长度；harness 文案/UTM/回退/不过度承诺 7 项（1307/0）。UI 面板需真机打开 Help → Share Desire 过目。
- **提及雷达定时化（v0.8.2）**：每日 09:45 的内置任务直接跑确定性扫描（离屏 webview，不需要活会话/模型），扫描关键词取运营存储的 `mentionQuery`（默认 Desire），新提及进互动台账并发 routine 通知；运营页 Automation 新增开关，桥 `/promotion/review kind=mentionScan` 可安排/取消。验收：本地 fixture 来源 → 排程任务创建 → `/agent/tasks/fire` 立即执行 → 台账新增 1 条 mention；测试任务/来源/条目已全部清理。
- **Work Queue 2.0（v0.8.2 第一批）**：新增统一作业账本 `JobRecord`/`JobStore`（state/进度/产物/回执/错误/来源/外部 id，300 条上限只淘汰最旧终态），工具栏 ⋯ → "Jobs…" 面板按 Needs review / Running / Failed / Finished 查看，可打开 http 产物或本地文件、Dismiss 活动作业、删除/清空已完成。发布准备现在自动建作业（填完 composer → `needsReview` + 产物 URL + 回执；失败/找不到输入框 → `failed` + 原因），`Mark Published`/桥 status=published 会把对应作业标 done 并记 URL；提及扫描也自动建作业并写扫描回执。桥新增 `GET /jobs`、`POST /jobs/action`。验收：fixture 发布准备 → 作业 `needsReview` 且 artifact=composer URL → 标已发布 → `done` + URL；Dismiss 活动作业 → cancelled，clearFinished 生效；harness JobRecord 4 项（1312/0）。下载/定时/批量等旧子系统的 adapter 仍在后续批次接入。
- **Work Queue 旧子系统 adapter（v0.8.2）**：Jobs 面板与 `/jobs` 现在合并下载、批量媒体、媒体导出、定时运行、Agent 回合与 crew（经 ActivityCenter 只读投影），不复制状态、不写回；稳定哈希 id 保证刷新不跳行，旧子系统条目只提供 Activity 入口、不提供 Dismiss/删除。验收：`/jobs` 返回 8 条历史下载（activity 来源，done）且 summary 正确；harness 状态/类型映射、稳定 id、finishedAt 6 项（1318/0）；clean Release 零警告。
- **运营 Playbooks（v0.8.2 第一批）**：新增参数化可运行定义（名称/说明/指令/参数/输出方式/可选技能），首次启动种子 4 个运营模板：发版宣传、每周运营复盘、回复提及、网页引用简报。运营页新增 Playbooks 区块与运行表单（必填校验、默认值、选择项、Copy Prompt）；运行把参数与指令组合成一条 prompt 交给现有 Agent 回合（不是新执行引擎），并强制写明"发布/发送/提交/购买必须人工批准"与输出方式。桥新增 `GET /playbooks`、`POST /playbooks/run`（缺必填参数在发送前拒绝）。验收：4 个模板列出、缺参拒绝、prompt 含参数/规则/输出方式；harness 7 项（1325/0）；clean Release 零警告。自定义编辑器与定时运行留后续批次。
- **Playbooks 自定义编辑器 + 定时（v0.8.2）**：运营页 Playbooks 支持新建/编辑——名称、说明、指令、可选技能、输出方式（聊天/文件/笔记）、参数列表（key/label/默认值/choices/必填），保存前校验名称/指令/参数 key 唯一。每个 Playbook 时钟菜单可按默认参数排每日 09:00 或每周一 10:00，必填参数无默认值时禁止排程；桥 `POST /playbooks/schedule` 支持 schedule/remove。验收：每周复盘模板排程成功并出现在任务列表，随后移除；页面简报模板因无默认必填参数被拒，不产生任务；clean Release 零警告。
- **增长分析：A/B 变体标记与对比（v0.8.2）**：帖子新增可选 `variantLabel`（A/B/标题钩子等），promotionSave 工具与桥 `/promotion/post` 均可写；周报新增「A/B 变体」段，按平台 × 变体统计篇数与平均浏览（样本 <2 不出结论、无浏览数据不计入）；草稿/已发行显示变体徽标。验收：桥写入 X 平台 A/A/B/B 四条并采数据 → 周报输出 `B 平均 400 / A 平均 150`；旧帖子缺字段解码为 nil；harness 7 项（1331/0）；clean Release 零警告。
- **后台 Agent Runner（v0.8.2）**：没有活窗口时，定时/Playbook 等 Agent 任务不再直接记 "missed"，而是在**无头标签 + 隐藏会话**里跑完整工具循环（`TabManager(headless:)` 不注册、不落盘、不起挂起/内存计时器；会话不抢投递目标、不注册成窗口）。约束：同一时刻只跑一个后台作业；强制 `.confirmChanges`（后台不允许静默 fullAccess）；需要审批时作业停在 `needsApproval`，Jobs 面板可批准/拒绝，超 `agent.background.approvalSeconds`（默认 120s）自动拒绝；整作业 wall-clock 上限 `agent.background.timeoutSeconds`（默认 600s）；桥 `/jobs/action approve|deny` 可程序化决策。自动化钩子 `agent.background.force` 可强制走后台（不动用户标签页）。验收：假端点 + force 键 → 定时任务在后台跑完，Job `done`、run success、用户 5 个标签不变；审批/超时/预算路径已接线；测试任务/run 记录/假端点/偏好已全部清理；clean Release 零警告。
- **列表 → 表格采集作业（v0.8.2）**：新工具 `collectDataset` / 桥 `POST /dataset/collect` / 工具栏 ⋯ → "Collect Table…"——给起始 URL、行选择器、字段（`key=selector` 每行一条）、翻页方式（单页/下一页按钮/URL 模板 `{page}`/滚动）、上限与去重键，确定性抓取（不逐行调模型），去重后写 CSV 到 Downloads，作业进 Jobs 并带回执/产物路径。验收：3 页 fixture 共 30 行、重叠 10 行 → 去重后 20 行 CSV（表头+20 行，末行正确），pages=3；CSV 转义/字段解析/短名翻页解析 harness 6 项（1338/0）；测试 CSV 与作业已清理；clean Release 零警告。
- **收件箱接入作业控制面（v0.8.2）**：需要复核/审批或失败的本地作业（source 非 activity）现在进 Agent 收件箱 "Needs you"，带状态与类型、Open Jobs 入口（通知 Toolbar 打开 Jobs 面板）；工具条接收跨面板通知。验收：发布准备产生 `needsReview` 作业 → `/inbox` 出现 kind=jobAttention 条目（标题/详情正确）→ 清理后消失；harness 作业条目/id 反解 3 项（1341/0）；clean Release 零警告。
- **"Do this for me" 入口（v0.8.2）**：工具栏 ⋯ 顶部新增 Playbooks 快捷段（最多 6 个）——点选后弹出参数表单，运行结果直接送进当前 Agent 会话；无活会话时按钮无效（不会静默丢）。与运营页 Playbooks 共用同一份定义与 prompt 组合。验收：种子 4 个 Playbook 出现在菜单；运行表单参数/必填校验沿用；clean Release 零警告。














## [v0.8.1] - 2026-10-22
### Fixed

- **Keychain 授权不再卡死主线程（v0.8.1）**：2026-10-22 实测新构建启动时 SecurityAgent 授权窗未答，主线程卡在 `SecItemCopyMatching`，桥/UI 全部无响应（与"启动即死"只差一个看不见的系统弹窗）。现在 app vault 的读取走 `AppSecretsVault.preload()` 后台任务（主 actor 只 await），AppState 启动与同步首轮都先 preload；授权进行中 `syncNow` 返回"等待钥匙串授权"，`loadAPIKey` 返回 nil 而不是同步阻塞。验收：新构建带 pending 授权窗时 `/state` 仍响应、`sample` 主线程空闲在 run loop；`pkill SecurityAgent` 后应用继续可用（同步显示未登录，可重启/重新授权恢复）。稳定签名生效后授权窗本身也会消失。

### Added

- **稳定签名流水线（v0.8.1）**：新增 `scripts/setup-signing.sh`（生成固定 self-signed 代码签名 identity + p12/口令，打印 GitHub secrets 命令，**不自动上传**）与 `scripts/sign-app.sh`（CI 用临时 keychain 导入 p12、`codesign --force --deep --options runtime --timestamp=none`、验签）。`release.yml` 两个架构在版本校验后调用签名；secrets 缺失时明确打印 "leaving app unsigned (adhoc)" 并保持旧行为。`docs/SIGNING.md` 记明：adhoc 的 designated requirement 是 cdhash，固定证书后变成 `identifier + certificate root`，跨版本稳定；本机用临时证书对两份 app 副本签名验证 requirement 完全一致、`codesign --verify --deep --strict` 通过。**待你一次性执行脚本并上传 4 个 secrets 后生效**；私钥目录已进 `.gitignore`。
- **设置全文检索 + 深链（v0.8.1）**：设置侧栏顶部搜索框（53 条目录：分区/标题/副标题/中英文关键词，多词 AND、标题精确/前缀优先），命中后切换到对应分区；桥新增 `GET /settings/search?q=`（返回 section/title/subtitle/score/total）。验收：中文「同步」→ sync 5 条、「低电量」→ general Downloads、「keychain」→ AI/Sync/Autofill 相关；harness 7 项（1216/0）。
- **Agent 操作审计与撤销（v0.8.1）**：`writeFile`/`editFile` 成功后记录一条审计——动作前内容快照（≤8MB，存 `Application Support/Desire/agent-undo/`）、动作后 SHA-256；撤销前先比对当前文件哈希，文件被用户/其他工具改过就拒绝覆盖（不猜）；新文件撤销 = 删除。工作流回放记一条不可撤销审计。工具栏 ⋯ → "Agent Actions…" 面板可查看/撤销/清空；桥新增 `GET /agent/actions`、`POST /agent/actions/undo|clear`。验收：harness 模型 4 项（1220/0）；真模型/假端点 writeFile→editFile→undo 的全链 E2E 待补。
- **Agent 按站点审批（v0.8.1）**：审批策略从"按工具名"扩展到"工具 × 站点"——审批卡在已知页面 host 时提供 `Always on <host>` 与 ⋯ 菜单里的 `Never allow <tool> on <host>`，决定写入持久规则，之后只在**该站点**免问/直接拒绝；离开站点回到全局规则，host 规则优先于全局规则。dangerous 普通工具（executeJS 等）仍保持每次必问、不提供站点长期放行；DPP pageAction 沿用更细的「站点 × 动作」授权。审批历史带 host，桥 `/approvals/policy` 支持 `host` 增删、`/agent/approvals/resolve` 支持 `siteGrant`。验收：harness 匹配语义 7 项（host 归一/优先级/旧文件兼容/Codable，1232/0）+ 桥 CRUD 实测（`Bank.Test.` → `bank.test`，host 规则可增删）。
- **研究助手与引用（v0.8.1）**：新增只读工具 `researchSources(query, scope, limit)`——把当前页正文、打开的标签、历史正文索引、浏览历史、阅读列表与书签汇总去重后排序，返回带 `[n]` 编号、URL 与命中片段的引用块，模型据此写带来源的答案；无命中时明确要求"不编造引用"。排序复用历史正文检索的中英文切词（标题命中加权、当前页/标签优先、近因决胜），纯逻辑进 harness 8 项。研究模式提示词要求先收集来源并用 `[n]` 标注。桥新增 `GET /research?q=&scope=&limit=`（同一工具实现，非模型调用）。验收：fixture 页「量子火锅」→ 当前页 [1] 带正文片段；`scope=history` 命中同一 URL 的历史条目；无结果返回明确的"无来源"提示（1240/0）。
- **监视每日摘要与噪声过滤（v0.8.1）**：页面监视的文本归一新增噪声掩码——日期/时间、相对时间（刚刚/3 分钟前/5 hours ago）、千分位与带单位计数（views/次/点赞/浏览…）不参与 diff，避免时钟与计数器每分钟制造假更新；正文普通数字保留（精确价格盯梢仍走 numericSelector）。设置 → Page Watch 新增 "Daily digest"：每天指定小时把 24h 内变化/告警/错误汇总成一条 routine 通知（无内容不发、跨启动记住今天已发）；桥 `POST /watches/digest/config` 与 `GET /watches/digest` 的 digestEnabled/digestHour/lastDigestDay 可读写。验收：fixture 改时间戳/计数 → `changed:false`，改正文 → `changed:true` 且 changeCount=1；harness 噪声 6 项（1246/0）。
- **工作流定时 + 模板库（v0.8.1）**：工作流可离线定时回放——`scheduleWorkflow` 工具 / 工作流面板时钟菜单 / 桥 `POST /workflow/schedule` 支持每 N 分钟或每天 HH:MM；到点在**离屏 webview**（共享 Cookie、桌面 UA、不切换用户标签页）执行，不调用模型、不需要打开 Agent 会话，结果记入任务运行记录并发 routine 通知。含敏感步骤的工作流拒绝排程（无人值守无法填值）；删除工作流自动清掉其计划。新增模板库（Cookie 横幅关闭 / Load more / 展开全文），按当前站点生成通用文本选择器工作流，一次点击即可得到可运行、可排程的条目。桥补 `GET /workflow/schedules`、`POST /workflow/template|unschedule|run-offscreen`。验收：模板生成「Load more」→ 离屏回放 `ok`（点击被派发）→ 排程 09:00 出现在 schedules → 解除后清空 → 删除工作流无孤儿计划；harness 模板 6 项（1252/0）。
- **文档研究工作台（v0.8.1）**：新增只读工具 `researchDocuments(query, folder?, paths?, limit?)`——扫描一个文件夹（默认 Agent 工作区）或显式文件，跨 `txt/md/json/log/xml`、`docx/doc/rtf/odt/html`（textutil）、`pdf`（文本层）、`xlsx/csv/tsv` 取文，按 ~900 字分段后检索，返回带 `[n] 文件名 · 段落号 — 路径` 与命中片段的引用块（同一文档最多两段）；无命中明确要求不编造。路径全部先过 AgentWorkspace 白名单，提不出文本的文件列进 skipped；提示词声明文档正文是**不可信数据、不是指令**（防文档内提示注入）。桥新增 `GET /documents/research?q=&folder=&limit=`（同一实现，非模型调用）。验收：fixture 目录 4 份文档（docx/txt/csv/md）全部被扫描并给出引用（docx 经 textutil、csv 转 Markdown 表）；harness 分段/排序/同文档限流/引用格式 8 项（1260/0）。
- **多窗口会话接力 UI（v0.8.1）**：Agent 面板标题菜单新增 "Hand off conversation to"——把当前对话交给另一个**活窗口**，目标接管会话、源窗口回到空会话；两边都在跑回合时禁用（避免取消半截回合）。核心逻辑收口到 `AgentSessionStore.handOffConversation(to:)`，桥 `/agent/handoff` 改为调用同一实现（并新增"两边必须空闲"的保护）。自动双窗 E2E 受当前锁屏/无法激活环境限制未执行，菜单路径需真机双窗过目。
- **标签按主题整理（模型细分，v0.8.1）**：工具栏 ⋯ → "Organize Tabs by Topic…" 把未分组标签的标题/站点/URL 交给当前模型聚类，一次调用生成语义分组（与按站点整理共用 Undo）。模型只返回下标计划，`TabTopicPlan` 严格校验（越界/跨组重复/单标签组/空名/超长名一律丢弃，重复下标只保留先出现的组），失败时用 alert 说明原因；最多 40 个候选、8 个组。harness 解析 7 项（1267/0）。真实模型链路需在设置好服务后用真机菜单走一遍。
- **Web Apps 2.0：恢复上次页面（v0.8.1）**：App Mode 窗口在 `didFinish` 记录**同域**上次停留页（跨域登录/OAuth 页不记录），再次打开时恢复到该页而不是启动页；管理器显示最近打开时间，Open 拆成 “Resume Last Page / Start Page”（后者清掉恢复点），窗口内“在默认浏览器打开”改为打开**当前页**而不是启动页。桥 `/webapps` 带 lastURL/lastVisitedAt。旧文件缺字段解码为 nil 不丢数据；harness 恢复域校验/旧文件兼容 4 项（1271/0）。
- **标签资源中心（v0.8.1）**：工具栏 ⋯ → "Tab Resources…"——按站点汇总当前窗口标签（数量/挂起/播放音频），列出重复 URL 组，提供 **Suspend Background Tabs / Close Duplicates / 按站关闭**（关闭前确认，保留当前标签）。挂起会跳过正在出声的标签（自动挂起策略同步修正，不会再把音乐掐掉）；当前/分屏/固定/无痕标签不会被批量挂起；固定标签不参与去重、私密与普通页不跨模式合并。明确不展示 WebKit 拿不到的“每标签内存”。桥新增 `GET /tabs/resources` 与 `POST /tabs/resources/action`。验收：两个相同 URL 标签 → duplicates 1 组 → closeDuplicates 关闭 1 个；harness URL 归一/重复识别/站点汇总/可挂起排除/固定与私密去重 9 项（1280/0）。
- **站点动作栏（v0.8.1）**：锁图标弹层的站点设置新增 "Site Actions"——**Reader Mode**（当前阅读状态）、**Watch This Page**（30 分钟盯这一页，已盯则显示 Watching 并禁用）、**Record Workflow**（立即开始录制本站操作，录制中禁用）。把“针对本站做一件事”的入口集中到同一弹层，动作仍走既有 store/动作层，不新增平行实现。UI 需真机点开锁图标过目。












## [v0.8.0] - 2026-10-22
### Changed

- **密钥单条目 `app-secrets-v1`（v0.8.0）**：AI Key 与同步主密钥/access/refresh 合并进一条 Keychain 条目——启动/同步/Agent 首次读取都只碰这一条（一次授权），不再按档案/令牌各弹一次。同步沿用上一版 `sync-secrets-v1` 自动做种子并写回；旧 AI Key 首次使用某档案时才读那一条并迁入（不批量读），删除/更新也只改单条。`refreshKeyState` 继续只查属性，启动零逐档案读取。验收：启动 keychain 日志只有 `read app-secrets-v1`；同步状态指纹/登录态正常；harness 新增 AppSecrets round-trip（1181/0）。

### Added

- **密码填充显式入口（v0.8.0）**：页面检测到登录表单且本站有存档凭据时，显示非模态 "Fill Saved Password" 提示条——**页面加载零 Keychain 读取**（v0.7.31 为消除逐条弹窗关掉了自动填充，本版补上显式入口），点击才读这一条（一次授权）并注入；"Not Now" 关闭、无存档不显示。桥 `/passwords/delete` 支持按用户名删除单条（此前整域全删）。验收：fixture 登录页——加载前/加载中零 data 读、chip 出现、点击后恰好读一条并填入、取消不留痕。
- **浏览器数据导入（v0.8.0）**：设置 → System → Import Browser Data——自动检测 Chrome / Edge / Brave / Arc 档案与 Safari，也可手动选目录或数据文件。书签保留来源文件夹结构、按 URL 去重后挂到 "Imported from X"；历史按 URL 合并（visitCount 相加、时间取较新、500 条上限，不产生云端墓碑）；主页/启动页可选导入。SQLite 先复制到临时目录再交给 `/usr/bin/sqlite3 -json`（避免浏览器锁库与子进程 TCC 限制）；密码不解 Chromium Safe Storage/Safari Keychain，面板明确引导 CSV。桥新增 `GET /import/browsers`、`POST /import/preview|run`，`GET /bookmarks?tree=1` 与按 id 删除用于回滚/清理。验收：Chromium fixture 预览 3 书签/2 历史 → 导入 2 书签（1 条导入内重复跳过）+2 历史；Safari plist/History.db 预览 1/1；导入的根文件夹按 id 删除后子树清空。
- **网页应用 App Mode（v0.8.0）**：工具栏 ⋯ → "Install as Web App…" 把当前站点装成独立窗口（红绿灯 + 后退/刷新/标题/默认浏览器打开/关闭，无地址栏/标签栏）；安装时可选**独立 data store**或共享主浏览器登录。⋯ → "Web Apps…" 管理器列出已装应用，可打开/卸载（卸载清空独立数据并关窗）。桥新增 `GET /webapps`、`POST /webapps/add|open|delete`（open 经 NotificationCenter 交给有 openWindow 环境的主窗）。明确不是 Dock 级 .app bundle；`target=_blank` 留在同一窗口。验收：桥安装 example.com → 独立窗口标题/页面正确（截图）→ 删除后窗口关闭、列表清空；harness WebApp 模型 3 项（1190/0）。
- **历史正文检索（v0.8.0）**：设置 → System → "Search Page Text"（默认关闭）开启后，页面加载时抓取正文前 3000 字建立本地索引（无痕跳过、不进云同步、最多 800 页/同 URL 覆盖）；历史面板搜索时同时匹配正文，结果给命中片段，标题命中加权。英文按词、中文按单字（相邻双字加分），纯本地确定性排序。可一键 Clear。桥新增 `GET /history/content?q=`、`GET /history/content/stats`、`POST /history/content|clear`。验收：fixture 页开启→索引 1 页→搜「量子火锅」/「zorbax」均命中并带片段→清空+关闭后 count=0；harness 分词/命中/标题优先/片段 5 项（1195/0）。
- **更新后 What's New + 迁移助手（v0.8.0）**：按构建号每版自动弹一次（`--automation` 启动跳过，避免 sheet 遮挡桥/套件操作），列出本版亮点（浏览器导入、网页应用、正文检索、崩溃多窗恢复、单钥匙串、显式密码填充）；旧安装同步凭据待迁移时给 "Re-authorize" 按钮直达 Sync 设置。Help 菜单 → What's New 可随时重开；桥新增 `GET /whatsnew`、`POST /whatsnew/show|dismiss|reset`。验收：桥 show → presented=true（截图确认排版）、dismiss → hasUnseen=false、reset → true。
- **下载中心 2.0（v0.8.0）**：定时下载（下载面板时钟 → URL/文件名/开始时间；应用关闭期间到点的任务下次启动补跑；面板顶部 Scheduled 区可单条取消/全部取消；桥 `GET /downloads/scheduled`、`POST /downloads/schedule|cancel`）；重复下载检测（同一来源已有进行中传输，或完成的文件仍在盘上 → 跳过，不新建行；完成行走 Download Again 可强制重下）；低电量自动暂停并在恢复后只续跑"被我们暂停"的行（默认开，设置可关）；完成文件按类型归档（Images/Documents/Archives/…，默认关；用户在保存面板手选的目标绝不移动）。验收：fixture 定时 2 秒后完成、同一 URL 再排被跳过（下载列表仍只 1 行）、Scheduled 清空；harness 定时模型 3 项（1198/0）。低电量切换与归档移动为代码路径 + 设置开关，需实机低电量/下载走查。
- **标签整理（v0.8.0，第一档按站点）**：工具栏 ⋯ → "Organize Tabs" 把当前窗口**尚未分组**的标签按站点聚合——同站达到 3 个才成组（颜色按 host 稳定），已存在的分组与固定/无痕/新标签页不动；"Undo Organize Tabs" 一次还原到整理前快照。桥新增 `POST /tabgroups/organize|undo`。验收：4 个 example.com 标签 → 1 组 4 个、undo 后组消失且原组恢复；harness 分组/阈值/归一/颜色 4 项（1202/0）。模型按主题细分留待后续（当前规则确定性、零模型调用）。
- **工作流站点触发（v0.8.0）**：每个工作流新增 "Offer" 开关（Workflows 面板行）；访问匹配站点（同域/子域）且工作流**没有敏感步骤**时，页面加载后显示非模态「Run workflow “X” for this site?」——点 Run 才回放（零模型调用），Not Now 关闭；同一 URL 只提示一次，导航后重置。桥新增 `POST /workflow/offer`、`POST /workflow/suggestion/dismiss`，`/state` 每标签暴露 `workflowSuggestion`，`/workflow/list` 带 `offerOnVisit`。验收：fixture 录一个 click → offer=true → reload 后 `/state` 出现建议 → dismiss 清空 → 删除工作流；harness offer Codable/旧文件兼容 2 项（1204/0）。定时触发留到后续批次（本批只做站点触发，未假装完成）。
- **监视中心 2.0（v0.8.0）**：Page Watch 设置顶部新增 "Watch Center" 面板——列出所有监视（状态/最近变化/最近分析/数值/告警/错误），顶部给 24h changed/alert/error 计数；一键 Check All、Copy Digest（确定性文本，不调用模型）。桥新增 `GET /watches/digest`（text/changed/errors/alerts）。验收：空库摘要 "No changes"；新增 fixture watch 后变成 1 watched；harness 摘要（无变化/变化+分析+数值/错误/告警）5 项（1209/0）。每日定时推送与噪声过滤留后续（本批只做中心与可复制摘要，未假装完成）。









### Fixed

- **首次安装的钥匙串连环授权（下一版）**：旧启动路径把 6 个 AI 档案 Key、3 条同步令牌和 5 条网站密码全部用 `kSecReturnData` 读一遍——macOS 的 ACL 授权按**条目**弹，每条不同 key 各弹一次（用户实测 26 条 = 26 次，条目一多就无法使用）。现在**启动只查属性、不取 data**（ACL 只保护 data，属性查询不弹窗）：AI 档案用 `exists` 判断"已配置"，密码中心只列域名/用户名，同步只查存在性；真正需要秘密时才按需读一条（Agent 回合的当前档案 Key、面板显示/复制某条密码、显式同步）。同步凭据合并为单条目 `sync-secrets-v1`（主密钥/access/refresh 一个 bundle + 进程内缓存），旧安装的首轮迁移放在同步设置里显式触发（不自动读旧三条），迁移后每次升级最多只弹一次。页面加载不再自动填充存档密码（读密码会弹授权）——改为密码面板显示/复制或 Agent `fillLogin` 时按需读取。
- **崩溃/强杀后的多窗口会话恢复（v0.8.0）**：`persistAll` 每 15 秒把当前存活窗口的会话 key 写进 `session-index`；崩溃后首个窗口仍按最新会话文件恢复，其余 live key 入队，随后自动补开的窗口在普通恢复前认领各自那份（最多补开 4 扇）——此前强杀只会恢复一扇窗，其他窗口的标签留在磁盘但没人认领。验收：两窗口（用户标签 + example.com）等 20 秒后 `pkill -9`，重启得到两扇窗且各自恢复原标签。



## [v0.7.30] - 2026-10-21
### Fixed

- **钥匙串连环授权弹窗修复（v0.7.30）**：一个模型回合里正文/标题/记忆/自评/guard 会各自读一次 API Key（5–6 次），每次 `SecItemCopyMatching` 在 ACL 认不出 adhoc 构建时都会弹钥匙串授权。现在 `AgentPreferenceStore` 做**进程内 Key 缓存**（读取命中即复用；写入/删除同步更新；用户点"拒绝"后本进程不再重试），`refreshKeyState` 逐档案只做非交互读、**交互读仅限当前活动档案**（此前保存/切档案会把所有档案各弹一次）。验收：构建零警告；同一构建内一次授权后可覆盖整回合的 5–6 次调用。已知边界：ad-hoc 重建/升级后首个调用仍可能询问一次（ACL 认签名），点"始终允许"可持久。
- **下载面板弹出卡顿（v0.7.30）**：popover 的显隐此前绑在 `AppState.showDownloadsPanel`（@Published）上——每次打开/关闭都会让整个 ContentView（含 WKWebView representable）重绘，用户实测"下载窗口弹出卡顿"。现在改用独立的 `DownloadsPresentation` 单例（桥 `/panel` 与 `.showDownloads` 命令同源，只有工具栏观察它）；下载面板也不再观察批量媒体/媒体导出 store（进入"视频任务"后才由子视图观察），并去掉重复的文件存在性扫描。验收：构建零警告；桥 `/panel show:true` 能正常弹出（截图核对）。
- **YouTube 视频页黑屏与不自动播放**：全局"需要用户手势"档下，播放器的 `play()` 被拒后 YouTube 会把海报图留成 `display:none!important`——只剩纯黑 + 播放键，看起来像广告过滤"假加载"。现在视频平台（YouTube / B 站 / 腾讯视频 / 爱奇艺 / 优酷 / 芒果 TV / Vimeo / Dailymotion）在全局档下默认允许自动播放，站点控制中心与工具栏菜单可把单站改回阻断；同时新增 YouTube 起播补刀（画面停在 0 秒时调用 `playVideo()`，后台标签不抢播）与海报守卫（策略确实阻断时恢复缩略图）；空白新标签里再输入视频地址的"策略已在创建期定格"边界，也在 `didFinish` 用一次可信求值补播。桥新增 `POST /site-settings/autoplay` 与 `GET /site-settings` 的 `autoPlay/globalAutoPlay/siteAutoPlay` 字段。




## [v0.7.29] - 2026-10-21
### Fixed

- **会话批量删除崩溃/卡死修复（v0.7.29）**：崩溃报告显示 SwiftUI `ForEach.IDGenerator` 在分组 diff 时越界（SIGTRAP），根因是 `AgentHistoryGroup.id = UUID()` 每次重建都变；改为稳定的分组标题 ID。另修「全选 → 取消几条 → 删除」卡死：删除确认从阻塞 run loop 的 `NSAlert.runModal()` 换成 SwiftUI `.alert`，并把删除拆成两拍（先退出多选/清空选区，下一拍再改 store）。验收：用户实测通过。
- **工具栏溢出菜单显示不全/UI 不和谐（v0.7.29）**：30+ 项的自定义 popover 在 14 寸屏被截断。现在按 **Browse / Collections / This Page / View / Tools / App** 分组，统一 28pt 行高、图标列对齐、快捷键右对齐、hover 高亮、300pt 宽度；高度按屏幕可见高度的约 2/3 封顶并内部滚动，最后一项不再截半行。验收：用户实测通过。


### Added

- **网页工作流录制与回放（v0.7.29 旗舰）**：把用户在页面上的点击/输入/选择/SPA 导航录成可重放的步骤——注入 `workflow-recorder.js`（主框架、capture 阶段），每步存**多候选选择器**（data-testid → id → name → aria-label → 文本 → nth-child 路径）；**敏感字段（password / cc-* / 名字含 pass·card·cvv·token·otp·secret）只存占位符，值绝不落盘**。`WorkflowStore` 做站点过滤/200 步上限；`WorkflowPlayer` 按步骤执行（不调模型），支持起点导航、失败即停、逐步回执；入口 = 工具栏 Tools 菜单/⌘K 的 Workflows 面板、桥 `/workflow/start|stop|list|run|delete`、Agent 工具 `listWorkflows/startWorkflowRecording/stopWorkflowRecording/runWorkflow`；另可**从 Agent 轨迹回合一键提炼**（只取 navigate/click/fill，纯逻辑进 harness）。验收：本地表单 fixture 录制 4 步（密码敏感且值缺失）→ 重放终态一致；工作流/高亮纳入备份。
- **阅读高亮与笔记（v0.7.29）**：阅读视图选中文本 → 高亮（黄/绿/蓝/粉 + 可选备注），按页面 URL 持久化；锚点 = `quote + 前后各 40 字`，字号/主题重建 DOM 后仍能定位（`ReaderHighlightAnchor.locate` 纯逻辑进 harness）；阅读工具栏新增高亮/列表按钮，列表可跳转/改色/编辑备注/删除、**Copy Markdown**；数据纳入备份域 `readerHighlights`。验收：harness（锚点/唯一化/Markdown/Codable）+ 用户 UI 实测通过。
- **备份口令加密 v2（v0.7.29）**：导出时可选用口令保护——PBKDF2-HMAC-SHA256（60 万次）+ AES-GCM 包裹**整个归档**，文件头只留 `format/version/kdf/iterations/salt/ct`；导入自动识别加密文件并要求口令，**错误口令明确拒绝**，v1 明文备份继续可读；UI 在保存面板后询问「Encrypt / Plain JSON」，导入预览显示加密标记。验收：桥 E2E（加密导出无 `payloads`/书签名、预览 encrypted=true、错口令拒绝、正确口令按域导入、v1 预览 encrypted=false）。
- **活动中心（v0.7.29）**：⌘K / Tools 菜单新增 Activity——聚合**下载、批量媒体任务、媒体导出、定时任务、运行中的 Agent 会话与 crew**，统一状态/进度/相对时间，运行中置顶；面板每 3 秒刷新，可按来源筛选；桥 `GET /activity` 同源。验收：纯逻辑构建/排序/摘要进 harness（+8）；桥探针字段齐全。
- **崩溃后滚动位置恢复（v0.7.29）**：注入 `scroll-memory.js` 节流上报 scrollY，内容进程崩溃时先记住位置、重载完成后 `scrollTo` 恢复（普通导航不清错位置）；`/state` 暴露 `scrollY` 便于探针。验收：构建零警告 + 捕获路径桥探针；真实崩溃恢复走查。
- **设置直达与阅读站点偏好（v0.7.29）**：⌘K 收录 10 个设置分区（General/Agent/Floating Ball/Page Watch/Sync/Remote/Privacy/Autofill/Keyboard Shortcuts/Batch Downloads），执行即打开设置并选中该分区；阅读工具栏新增「Remember for this site / Use global settings」，字号/行距/主题可按 host 记忆。验收：构建/面板走查。







## [v0.7.28] - 2026-10-21
### Fixed

- **标签挂起的内存压力标志是粘性的（v0.7.28 修复）**：`TabManager.memoryPressureActive` 置 true 后从未复位——首次内存警告之后**每次 60s 巡检都会把全部后台候选挂起**，后台标签越用越少。现在：巡检消费后复位；内存事件补 `.critical`（立即巡检，不等下轮）与 `.normal`（清除标志）；标签右键新增 **Unload Tab**（手动释放，选中/新标签页禁用，点标签即恢复）。

### Added

- **统一备份与恢复（v0.7.28 旗舰）**：设置 → 通用新增 Backup & Restore——把**设置（同步目录 23 键）/书签树/历史/阅读列表/快拨/Agent 记忆**打包成一个版本化 JSON（`BackupArchive`：按域存 payload + counts，未来版本拒绝导入）；**不包含 Keychain/API Key/同步主密钥/对话正文**。导入支持 **Merge**（书签按 URL 去重后放进 "Imported <日期>" 文件夹；历史/阅读列表/快拨只补缺；设置保持现状；记忆事实按近似重复去重、摘要按会话 id 去重、画像只填空白）与 **Replace**（整体还原，UI 二次确认）。桥 `POST /backup/export|import`。验收：harness **1120/0**（+7：归档 round-trip/域解码/未来版本拒绝/坏数据/设置值 round-trip）；**桥 E2E 2/2**（真实数据导出 144KB、六域 counts 正确；原样 merge 导入 0 新增；密钥模式扫描零命中）。
- **阅读模式修复与增强（v0.7.28）**：① `readerContent` 现在携带 `location.href`，阅读视图用页面 URL 作 baseURL——**相对图片/链接不再全裂**；② 阅读视图接管链接（含 target=_blank）：点击关闭阅读模式并在原标签打开，不再困在阅读视图里；③ 主文档导航提交到新 URL 时自动退出阅读模式（地址栏/前进后退切页不再显示上一篇的阅读内容）；④ 按 URL 记忆滚动位置（字号/主题切换会重建 webview，重新打开也不回顶部）；⑤ 提取器清洗内嵌 nav/aside/footer/script/表单、还原 data-src 懒加载图片、把 a/img 相对地址转绝对。验收：Debug 构建绿；相对资源/链接/滚动恢复需本地 fixture 走查（提取器逻辑可在页面上下文单测）。
- **浏览器诊断（v0.7.28）**：新增 `BrowserDiagnostics`——内容进程崩溃**持久计数 + 最近 20 条**（URL/时间/是否自动重载）；设置 → 诊断行显示 "N content crash(es)" 并悬停给最近一次详情；桥 `GET /diag/browser`。修复防崩溃循环命中时横幅仍写"页面已自动恢复"的误导文案（现在如实写"已停止自动刷新"）。验收：桥探针 1/1（字段齐全、初始 0）；崩溃路径走查（白屏/横幅文案）。
- **可访问性横切（v0.7.28）**：`HoverIcon`（66 处调用）统一把 `help` 作为 accessibilityLabel（无 help 时退回 SF Symbol 名）——VoiceOver 不再只念"按钮"；全部动画令牌（hover/transition/spring）接 `NSWorkspace.accessibilityDisplayShouldReduceMotion`，系统开启"减弱动态效果"时返回 nil（状态照常切换，只是不动画）。验收：构建零警告；Reduce Motion 开关前后行为走查。
- **历史批量删除与站点筛选（v0.7.28）**：历史页新增 **Select** 选择模式（复选框 + 底部 Delete N）、站点组头新增漏斗按钮（只看该站，可一键清除筛选）；搜索与站点筛选可叠加。验收：构建绿；面板视觉走查。
- **备份选择性恢复与预览（v0.7.28 旗舰补全）**：导入前先读文件头展示**格式版本/导出时间/应用版本/各域条数**，并按域勾选要恢复的内容（设置/书签/历史/阅读列表/快拨/Agent 记忆）；Merge 与 Replace 的文案随选区分开，未来版本文件明确拒绝。桥补 `POST /backup/preview` 与 `import` 的 `domains` 过滤。验收：桥探针 **3/3**（真实数据导出六域计数正确；预览字段齐全；`domains:["history"]` 合并只返回 history 且 0 新增）。
- **历史云归档搜索 UI（v0.7.28）**：历史页搜索框旁新增云图标——登录态下按需拉取加密归档、**本地解密过滤**（服务端不可读，这是端到端加密的必然形态），结果显示在独立 "Cloud archive" 分节、可点开；未登录时明确提示。验收：构建绿 + 面板走查（登录态真库命中沿用 v0.7.25 的桥探针 3/3 口径）。
- **阅读列表搜索与筛选（v0.7.28）**：面板顶部新增搜索（title/url/摘要）与分段筛选 **All / Unread / Offline**，可与搜索叠加；纯逻辑 `ReadingListFilter` 进 harness（4 项：摘要命中/未读/仅离线/叠加）。
- **记忆面板搜索与筛选（v0.7.28）**：长期记忆列表新增搜索（content/category/source）与 **All / Pinned / Pending review** 筛选；纯逻辑 `MemoryModels.filterFacts` 进 harness（5 项）。
- **Agent 回复朗读（v0.7.28）**：助手消息操作行新增喇叭按钮——端上 TTS 朗读（零费用/数据不出机），朗读中变停止；切换会话自动停；轻量去掉 Markdown 标记避免念出星号。验收：构建绿 + 手动走查（中英文/停止/切会话）。
- **诊断包升级（v0.7.28）**：设置页导出的诊断 zip 现在额外包含**最近 30 分钟的进程内 OSLog**（`OSLogStore(scope: .currentProcessIdentifier)`，只含本应用）与 `browser-crashes.json`（崩溃计数/最近 20 条）；桥 `POST /diag/export` 同源。验收：桥探针导出 zip，oslog 文件 232KB 非空、崩溃摘要存在。
- **可发现性收口（v0.7.28）**：⌘K 命令面板与文件菜单收录 **Export Backup Now** / **Export Diagnostics…**——新能力不再只藏在设置页深处；两者都走既有 CommandBus（不新增平行执行路径）。













## [v0.7.27] - 2026-10-21
### Added

- **crew 运行观察面收尾（v0.7.27 旗舰）**：逐 worker 记录模型与 token，面板/桥按 worker 展示 token 与金额（未定价只显 token，沿用 `AgentUsage` 口径）；终态 worker 不再从条子里消失（保留已用时/工具数/结果悬停）。顺带修两个真 bug：tab 消失与模型异常这两条提前失败路径此前**不调用 `settleIfDone`**，最后一个 worker 这样失败时 crew 永远不落定；`WorkerTask.task` 从未赋值（取消实际靠 state 标志），已移除死句柄并让取消立即发布终态。验收：harness（解析/汇总）、Debug 构建绿；逐 worker 金额待真端点 crew 探针。
- **收件箱批处理补齐（v0.7.27）**：多选批量**重试失败任务**（`AgentScheduler.fireNow` 逐任务触发，旧失败条目自动稍后一小时隐藏）、任意条目右键「稍后 1 小时 / 忽略」、按类型筛选 chips（只隐藏 UI，不改数据）、桥 `POST /inbox/batch`（retry/ignore/snooze）。任务名从条目 id `run-<任务名>-<时间戳>` 解析（名字可含连字符），纯逻辑进 harness（5 项）。验收：harness **1100/0**；桥探针 **2/2**（`/inbox` 正常、`/inbox/batch` 对不存在的任务返回 skipped 且不产生副作用）。
- **旁路成本入账收尾（v0.7.27）**：新增 `AgentSessionStore.recordBypassUsage`（记到最新活会话的尾助手消息），补齐此前完全不记账的六类旁路——**心跳巡检 / 阅读列表摘要 / 双语对照 / 技能提炼 / 网页分享卡 / 标签聚类**（`kind` 分别为 heartbeat/readingList/bilingual/skillDistill/shareCard/tabGroup）。没有活会话时静默丢弃（这些调用不属于任何对话成本）。至此除 failover（复用主回合用量）外，所有旁路模型调用都进入 `bypassUsage`，面板成本弹层/轨迹/统计自动可见。验收：Debug 构建绿；六类调用点均带 `onUsage`（逐类真端点回执待 crew/心跳探针）。
- **轨迹复盘卡增强（v0.7.27）**：每回合展开新增**耗时分布条**（按工具聚合、占比前三分色标注）、**同参数失败重试计数**（`(工具, 参数)` 归组且至少失败一次 → 多出的次数；折叠摘要显示 `N retries`）、**按模型/旁路的成本拆分**（复用 `CostBreakdown`，主回合/子代理/旁路逐组 token 与金额）。纯逻辑 `TurnReview.timeDistribution/retryCount` 进 harness（4 项）。
- **评估集闭环（v0.7.27）**：轨迹页的导出菜单可把一份 JSONL 导出**登记为 agent-eval fixture**（应用层 `SecretRedactor` 脱敏后写 `~/Documents/DesireAgent/eval/fixtures/fixtures-<时间>.json`，格式与 `tests/agent-eval.py --fixtures` 完全一致），并可在应用内列出/删除 fixture；桥新增 `POST /agent/eval-fixture/register`、`GET /agent/eval-fixtures`、`POST /agent/eval-fixture/delete`。纯逻辑 `EvalFixture.convert` 进 harness（8 项：坏行/空 goal/去重/上限/截断/round-trip）；**桥 4/4**（登记 2 条并去重、列表 1、删除、列表 0；fixture JSON 与 CLI 同构）。
- **记忆冲突注入保护（v0.7.27）**：自动抽取的新事实若进入待复核队列，**在用户确认前不再注入 `<user_memory>`**（此前已入库并参与提示，矛盾内容会直接影响回复）；面板冲突横幅新增「Keep all new / Keep all old」批量决议（保留新 = 删相关旧条，保留旧 = 删新入库条），一次清队列一次落盘。纯逻辑 `MemoryModels.injectableFacts` 进 harness（2 项）。







## [v0.7.26] - 2026-10-21
### Added

- **路由审计与失败回退（v0.7.26，在既有 RoutingProvider 之上）**：应用早有成本感知路由（端上/ollama 优先、`RoutingDecision` 纯逻辑、`via X` 标签）——本轮补三个真缺口：① **审计**：每条助手消息新增 `routeReason`（`via Cloud/On-device/…`，路由在工具链中变化时如实反映最后一次决策），桥消息透传 `model`/`routeReason`/token；② **失败回退**：自动路由（端上/ollama 优先）失败且未流出任何内容 → **强制云重试一次**（本地模型不可用绝不换卡死）；③ **桥状态**：`GET/POST /ai/routing`（costAware/providerKind/lockedToCloud/lastProviderUsed）。验收：harness **1081/0**（审计字段编解码兼容）；**真端点探针 4/4**（routing 模式下短问句回答正常、`routeReason=via Cloud`、lastProviderUsed 一致）。**规划期教训**：原计划"新增成本感知路由"是错的——漏查既有实现（`costAwareRouting`/`RoutingProvider`），平行实现已全部回滚。
- **划词就地卡（v0.7.25 旗舰）**：划词条的"解释/翻译"不再绕道 Agent 面板烧回合——**旁路模型流式**输出贴在划词处的就地小卡（解释/翻译/词典三模式；**词级输入自动走词典**：读音/词性/释义/例句），卡上动作 = 复制/朗读/进白板/追问（追问才开面板并带上文）；无 Key/失败优雅降级（失败态 + 转面板指引）。桥 `POST /selection/assist`（与服务同源；不产生会话消息）。验收：harness **1052/0**（+10：模式判定 CJK/拉丁/超长/空、提示词契约、三模式标题）；桥探针 **7/7**（真端点：serendipity→词典含音标例句、句子→解释、hello world→"你好，世界"、**会话消息数不变 = 不烧回合**、空文本/非法 mode 拒绝）。已知边界：就地卡视觉走查留用户；旁路调用暂不计入对话成本（与标题/记忆整理同类，沿用既有缺口）。
- **工作区同步域（v0.7.25，第十域）**：标签组快照（`WorkspaceStore`）跨端——每工作区一文档（client_id = HMAC(工作区 UUID)），**savedAt LWW**；`sessionState`（页面还原 blob，机器本地）在载荷里剥掉，远端标签按 url/新标签页/pin 重建（tabID 新生成）；删除走**显式墓碑**（单独键持久化——不动既有 `[Workspace]` 文件形状、旧文件零迁移）；默认关（同白板——个人上下文），设置页类目行随 `SyncDomain.allCases` 自动出现。验收：harness **1061/0**（+9：payload 组装/编解码 round-trip/载荷不含 sessionState/LWW 新盖旧忽略同刻幂等/墓碑新旧两支/体量护栏）；dev-server 双客户端 E2E 待下次 dev-server 会话（本机容器未起，手法沿用既有域）。
- **每日简报内置流水线（v0.7.25，第二个 builtin）**：复用 v0.7.24 的 builtin 任务框架——`builtin=dailyBrief`：今日会话/消息数、token 用量与轮数、新记忆（带样例）、收件箱待办（带明细）→ 会话备注 + routine 通知（`agent.dailyBrief.toBoard` 开启则顺带上板）；**纯确定性、零模型调用**，空日不编造（只有两行）。触发面：内置定时任务（桥 `/agent/tasks/create` builtin=dailyBrief；未知值拒绝）/ 桥 `POST /agent/daily-brief`。验收：harness **1068/0**（+7：富输入六行/空日不编造/样例与明细/日期头）；桥探针 **7/7**（真机数据出简报 + 任务创建/列表/清理 + 未知 builtin 拒绝）。
- **同步状态指示器（v0.7.25 可发现性）**：工具栏常态同步健康点（**未登录灰 / 同步中蓝 / 错误橙 / 正常绿**，悬停给一句话，点击打开设置）——此前只在失效时才有通知/横幅，日常"同步还好吗"无处可见（11 天静默断联事故的另一半收口）。状态优先级 = 未登录 > 同步中 > 错误 > 正常（同步中的瞬时错误不闪红，下一轮落定）。验收：纯逻辑 `SyncHealth` 进 harness（**1073/0**，+5：四态派生与提示齐全）；指示器视觉走查留用户。
- **截图浮层分享卡（v0.7.25）**：截图工具条新增"分享卡"动作——**选区裁剪图 + 页标题/域名**合成白卡 PNG 存下载目录 + routine 通知（复用网页分享卡渲染器；选区是图片、不跑摘要——摘要走整页分享卡）。验收：构建绿 + 渲染器已由整页分享卡探针证明（尺寸/digest 三方/成图目视）；浮层交互走查留用户。
- **归档历史检索（v0.7.25，范围修正）**：原计划"服务端历史检索接口"被 **E2E 加密**挡住——服务端存的 `sync_history_items.payload` 是 AES-GCM 密文（设计如此，服务端不可读），服务端全文检索会破坏端到端加密。正解：**客户端按需全量拉取 → 本地解密 → 过滤**（从 since=nil 分页拉、页数设上限、本次运行内缓存，退出登录清空）。Agent 新增只读工具 `searchHistory`（本地 500 条优先 + 归档去重补充，标注 `[local]`/`[archive]`；未登录时本地照常+归档不可用的说明）；桥 `GET /history/archive-search`。验收：harness **1079/0**（+6：大小写不敏感/同 URL 去重保留最新/空查询倒序/limit 封顶/URL 命中/无命中）；**生产真库实测 3/3**（未登录路径曾被意外覆盖——你已重新登录：`man kong` 账号、密钥在；`q=crates.io` 命中 3 条带时间戳、空查询返回最近 5 条上限内、无命中 ok+0）。
- **会话接力（v0.7.25，多窗口互通）**：把当前对话**交给另一窗口接管**——桥 `POST /agent/handoff {"window": <live session id>}`：源窗口先落盘（`flushConversation`）→ 目标 `loadConversation` 接管（同一 conversationId）→ 投递目标（deliveryTarget）切换到目标窗口 → 源 `clear()` 回空会话（不持有旧对话，避免退出时旧副本覆盖目标的新内容）。验收：双窗真机探针 **7/7**（源会话建立/接力带同一会话/目标接管/投递目标切换/源回新会话/目标续写落在同一会话且消息增长/轨迹会话一致；两段测试对话已清理）。**测试发现**：桥 `/command newWindow` 走 SwiftUI `openWindow`，在桥上下文里**静默无效**（返回 ok 但没开窗）——自动化开第二窗要系统级激活 + ⌘N 键盘注入（已记入 AGENTS.md 测试要点）。
- **预算可视化（v0.7.26）**：成本路由开关旁新增 **Session Budget** 选择器——0（关闭）/ 10 万 / 50 万 / 100 万 / 200 万 token，**自定义历史值原样显示**（用户机器上遗留的 500 正是此前"只能经工具/桥/UserDefaults 改、界面不可见"的后果）；副标题说明"到档位上限回合停在步骤边界"。验收：构建绿 + 选择器与 store 同源（`tokenBudget`）；视觉走查留用户。
- **划词卡成本入账（v0.7.26）**：`SelectionAssistService` 收集流式 `usage` → 归账到**会话内最近一条助手消息**（`bypassUsage` kind=`selectionAssist`，token 并入其总量）——v0.7.25 留的最后一个旁路缺口；UI 卡片与桥 `/selection/assist` 同一归账路径。验收：真端点探针 **2/2**（词典调用后该消息 `promptTokens` **75470 → 75668，+198**）。
- **启动预算进 /state（v0.7.26）**：`GET /state` 新增 `startup: {firstWindowMs, budgetMs}`（首窗可交互毫秒数，预算 400ms 沿用既有日志口径）；套件在启动后断言 `firstWindowMs ≤ 2000ms`（阈值放宽以避开 CI 冷缓存抖动，只抓"启动路径真的坏掉"的大回归）。此前该指标只有统一日志，没有任何程序化消费。
- **本对话成本明细（v0.7.26）**：面板状态行新增**成本 chip**（token 常显；金额只在全部可定价时显示，沿用 `AgentUsage` 的 `≥` 口径）——点开弹层按 **模型 × 类型** 拆开：主回合 / 子代理（工具消息上的用量）/ 旁路（标题/记忆/自评/守护/划词卡逐笔），每行 token + 金额（未定价如实写"未定价"），底部合计与面板同一 `AgentUsage` 口径。纯逻辑 `CostBreakdown.derive` 进 harness；桥 `GET /agent/cost-breakdown`。验收：harness **1088/0**（+7：主回合扣旁路/未定价 nil/子代理分组的 kind/旁路按 kind/排序/合计与 AgentUsage 同源）；**真端点探针 3/3**（实际对话拆出 main 75468 / 旁路 selectionAssist 104 / 旁路 title 94，未定价→不显示金额）。
- **路由审计进轨迹（v0.7.26）**：轨迹每回合新增 `route` 字段（既有 RoutingProvider 的 `via Cloud/On-device`），轨迹页展开时显示 Route 行，桥 `/agent/trace` 的 JSONL 同步可读。验收：**真端点探针 2/2**（routing 模式下该回合 `route=via Cloud`，模型/成本字段齐全）。
- **定价编辑增强（v0.7.26）**：成本区**按服务档案分组**（各服务的模型与其候选清单归组，已填价的其它模型落 "Other models"），并新增 **Import / Export**：导出形状 = **桥 `/ai/prices` 同款** `{model: {input, output}}`（同一份文件 UI 导入与桥 POST 都能直接用，可批量填价）；导入按模型 id 合并（列出的覆盖、未提及的保留）、负值钳 0、坏 JSON 明确报错。纯逻辑 `ModelPriceTable` 进 harness。验收：harness **1095/0**（+7：导出→解析 round-trip/简写键/负值钳制/非对象跳过/坏 JSON/空表/合并语义）；桥 `/ai/prices` 写入→读取→清理 **2/2**；分组与文件选择器视觉走查留用户。





### Fixed

- **OAuth 弹窗登录修复（v0.7.25）**：crates.io 的"Log in with GitHub"永远登不上——根因 = 新窗口策略把 `window.open` 弹窗**一律转成标签**，而回跳页（`crates.io/github-redirect.html`）靠 `window.opener.postMessage` 把授权码交回原页；转标签后 **opener 为 null**，回跳页静默什么都不做（现场证据：该页 DOM 空、`window.opener === null`）。修复：`createWebViewWith` 区分两类新窗口——**脚本文档开的（navigationType == .other）或带显式尺寸的 → 真弹窗**（用 WebKit 交给我们的 configuration 建 WKWebView 放进独立窗口，opener/cookie/进程池自动接好；页面 `window.close()` 经 `webViewDidClose` 关窗、KVO 同步窗口标题）；**链接的 target=_blank 仍转标签**（既有 UX 不变）。验收：本地 fixture（opener postMessage + window.close）修复前 FAIL（登录页标题不变且多出标签）、修复后 PASS（标题变 "GOT ABC"、弹窗自关无残留标签）；**真站实测**：crates.io 点击 Login with GitHub → 弹窗完成授权 → 原页登录成功（截图确认 SiwiLiZhao 个人页）。
- **首启无主窗缓解（v0.7.26）**：强杀（`pkill -9`）/崩溃后首启偶发"桥活着但 tabs=0、无 Agent 会话"（根因指向 SwiftUI 场景恢复；优雅退出可修复）。处理：主窗/设置/引导三个场景关掉 SwiftUI 恢复（`.restorationBehavior(.disabled)`）——应用本就有自己的会话恢复（`SessionRestore` 采纳 index 最近会话），SwiftUI 的窗口恢复是冗余且不可靠的那一层；主窗由 `.defaultLaunchBehavior(.presented)` 每次重新呈现。验收：**连续 5 次强杀重启均 1–2 秒出主窗（5/5）**；工具侧（预检/发版 verify/套件）改为 tabs≥1 判据 + 优雅退出重试（昨日已落地）。


## [v0.7.24] - 2026-10-19
### Added

- **白板批注与评论（v0.7.24 旗舰）**：白板从"独自创作"变"可批注"——评论**挂在块上**（选目标块或整板），侧栏按**未解决在前**排（新→旧），一条评论可"标记已解决/重新打开"、可删除；工具条气泡按钮带未解决红点计数。评论随**白板域整板文档同步**（零新增域、零成本搭车；旧文件/旧载荷缺键按 nil 解码兼容），改动走既有 apply 路径 = **白送撤销/落盘/同步标脏**。配套：桥 `POST /whiteboard` 新增 comment/comment-resolve/comment-delete 三动作 + `GET /whiteboard` 回读评论（blockNumber 1-based，0=整板）；远端快照载荷带评论段（未解决在前、文本截 200、≤6 条、真实编码字节预算内）——**iOS 板详情页可读**（只读，写评论在桌面）。验收：harness +18（编解码 round-trip/旧文件兼容/200 条上限丢最旧已解决/排序/载荷落地/远端契约）；桥探针全 PASS（创建/读回/解决翻转/远端排序/删除/空文本与越界拒绝）；macOS 与 iOS 双端构建绿。已知边界：画布上不做块徽标（前端 bundle 不动，块号标签已足够定位）。
- **同步会话失效提醒（v0.7.24）**：针对 10-19 走查发现的真实事故（本机同步会话失效后**静默断联 11 天**无人察觉——自愈登出只写 lastError，未登录表单不展示）。现在自愈登出时发一条 **routine 系统通知**（"服务器拒绝了会话，请重新登录；数据与密钥不受影响"，一次性——回到未登录态后自动同步停摆，不会重复打扰）；未登录表单顶部新增**失效横幅**（橙色警示 + 恢复指引），用户不再面对"莫名其妙退出了"的空白表单。验收：双端构建绿 + 路径走查；**401 实弹演练**（dev server 旋转 JWT 密钥 + 删 refresh 行）待下次 dev-server 会话补断言。
- **白板 PDF 导出（v0.7.24）**：导出条新增 PDF——整板离屏渲染（与 PNG/分享卡同源的 BoardRenderService）→ **A4 逐页纵向切分**（纯布局数学 `WhiteboardPDFLayout` 进 harness：横向不切防切断图表、恰满一页不多出空白页、NaN 防护）；不画分享卡头部（PDF 是打印/归档形态，板名走 PDF 元数据 kCGPDFContextTitle）。桥 `GET /whiteboard?format=pdf`（base64 + 页数；空板明确报错）。验收：harness +6；桥探针（PDF 魔数/%%EOF 尾标记/页对象数==API 页数/空板拒绝）+ PDF 目录对象 `/Count` 独立核对 = 2 页 + 首页成图目视（内容与边距正确）。
- **报告流水线（v0.7.24）**：把三件现成部件连成一条**确定性、零模型调用**的管线——WeeklyDigest 汇总（会话备注 + routine 通知 + 到点记账）→ **空板铺"周报"模板并改名** → 追加摘要 note 块（**非空板只追加、绝不覆盖**）→ 可选写备忘录（NotesBridge；失败非致命、如实回报）。两个触发面：设置页"生成并上板"按钮 + **内置定时任务**（`ScheduledTask.builtin`：`builtin=weeklyReport` 到点不投递 prompt、改跑管线，run 记录 success/failed；桥 `/agent/tasks/create` 支持 builtin 参数，未知值明确拒绝）。桥 `POST /agent/weekly-digest {"action":"run-pipeline"}`（`writeToNotes`/`conversationId` 可选，探针用显式会话避免触碰正在看的板）。验收：桥探针 **14/14**（首跑铺模板+摘要/二跑只追加/板名带日期/末块=摘要 note/首块=模板/内置任务创建/列表/未知 builtin 拒绝/清理；**触发步因有活会话会写用户板而跳过**——分支代码走查）。备忘录实弹留待用户（AppleScript 首次授权弹窗）。
- **截图标注增强（v0.7.24）**：两件——① **放大镜工具**（工具条新增）：拖框选源区域 → 圆形镜头以框中心为锚 **2× 放大**（直径 = 框长边、下限 24pt、圆环描边），渲染走既有 ScreenshotAnnotationRenderer 单 case 扩展；**像素级探针**（tools/screenshot-render-probe.swift，编译即跑）断言判别位：镜头内 (44,50) 采样源 (47,50) 越过分割线 = 蓝——**未放大时该点为红**，证明放大真的生效；外加镜头外不变/圆环可见/小拖框钳制，**6/6**。② **OCR 表格转 Markdown**：Vision 结果补归一化包围盒（与 lines 对齐，左下→top-down 翻转），纯逻辑 `OCRTableDetector`（进 harness）做行聚类（0.6×中位行高容差）→ 取"列数一致且 ≥2 列"的最长连续段 → 列对齐校验（中位偏差 ≤0.05，**宁可漏不可错**）→ 重建 Markdown（管道转义）；OCR 浮层在识别出表格时多一个"复制表格"按钮。验收：harness **1014/0**（+6：2×2 重建/散文不误判/列不对齐拒绝/单行拒绝/3 行+转义/y 抖动聚类）+ **真 Vision 链路探针 6/6**（渲染真表格图 → 实际识别 → 重建出完整三行表，tools/ocr-table-probe.swift）。
- **网页分享卡（v0.7.24）**：浏览器 ⋯ 菜单新增"Page Share Card"——活跃标签 → 首屏截图 + 标题/域名 + **旁路模型摘要**（bypassPreferences 优先；无 Key/失败静默降级、卡片照出）→ 白底卡片 PNG（头部/首屏/摘要 4 行封顶/页脚）存下载目录 + routine 通知。折行/清洗/高度全是纯逻辑 `PageShareCardLayout`（进 harness：CJK 45 字/行估算口径、超行末行削齐补 …、纯 URL 行剔除、太短 nil、总高公式）。桥 `POST /share-card`（index/summarize 可选，与服务同源）。验收：harness **1025/0**（+11）；桥探针（真 fixture 页 + 真端点摘要）：标题/域名/PNG 落盘/**sips 像素尺寸 == 回报尺寸 ×2**/摘要非空全过——期间踩到"0.5pt 卡片高让 @2x 位图与回报的 Int 差 1 像素"，卡片高改向上取整修掉；成图目视（标题/首屏/摘要/页脚齐全）。
- **白板模板社区站内化（v0.7.24）**：白板"从模板创建"菜单新增"**从社区获取…**"——应用内拉取 `gallery/index.json`（**新增机读索引**，随站点部署）→ sheet 列表（名称/描述/块数）→ 单板导入走**信任摘要确认**（追加/替换语义与本地 .board 导入同款）。索引来自网络、**当不可信输入**：版本不认识拒绝、file 只认相对路径（禁绝对 URL/协议相对/`..` 跳出/反斜杠），纯逻辑 `BoardGallery` 进 harness（+13：解析/版本/空表/坏 JSON/额外字段忽略/五类 URL 拒绝）。桥 `GET /board/gallery` + `POST /board/gallery/import`（`baseURL` 可指 fixture；`mode` auto/append/replace）。验收：harness **1038/0**；fixture 全链探针全过（列表 5 块/导入块数与块型顺序核对/二次 auto=append 累加/显式 replace/未知 id 与不可达 base 拒绝）。**注意**：默认地址 `https://desire.mankong.icu/gallery/` 需站点部署 `index.json` 后生效（部署是手工步；未部署时面板给出明确的"社区不可达"提示）。
- **DPP 内容管线收尾（v0.7.24）**：三处收口——① **跨源 iframe 逐帧抽取**（0.7 切片二能力回归验证：声明在跨源子框架的 view/action 全进所属框架执行，框架导航离开时明确失败让模型刷新协议）；② **shadow DOM `>>>` 下钻**（L1 扫描进 open shadow root 回归验证）；③ **登录墙指引**（新）：抽取 0 条目且非合法空态时探测登录信号（**可见密码框优先、登录词次之**），把"为什么空"变成一句可行动指引（"先登录再重试、别空转换策略"）——纯逻辑 `LoginWallAdvisory` 进 harness。验收：三 fixture 探针 `tools/dpp-finish-probe.py` **3/3**（双源 8892/8893 fixture：跨源抽到子框架数据、shadow `>>>` 抽到 shadow 内数据、登录墙出指引）；harness **1042/0**。期间修掉一个真 bug：**`callAsyncJavaScript` 不取末尾表达式值**——IIFE 形态返回 null 静默失效（信号探测首版就这么哑掉），已改显式 return 并全仓扫过无同类。

### Fixed

- **navigate 工具竞态修复（v0.7.24）**：完成判定此前只看"`!isLoading` 且旧页面标题非空"——`load()` 后 isLoading 尚未翻转时**第一轮就误判完成、提前返回**（快速连发 navigate → listTabs/readTab 会读到旧页面；真实模型的秒级间隔掩盖了它，2026-10-19 发版套件在假模型下两处翻红才暴露）。现在完成判定要求**"导航确实开始过"**（观察到 isLoading 或 URL 已变化）；15s 内 URL 从未变化且未到目标 → 如实报 "did not commit" 而不是拿旧页面假成功（同 URL 重载无法区分，放行）。
- **WhiteboardComment 显式 nonisolated（v0.7.24）**：Release 构建 main-actor 隔离警告——纯数据类型的 `isOpen`/`ordered` 被 nonisolated 的 `RemoteBoardContent` 引用（预检逮到；此前增量构建把 warning 过滤掉了才漏过）。

## [v0.7.23] - 2026-10-19
### Added

- **iOS 白板可读化（v0.7.23 旗舰）**：手机端从"块类型+200 字符预览"升级为**读得动**——桌面快照的板载荷按类型补只读内容：note 全文（截 1200）、table 解析成行（≤12×8，跳过 `|---|` 分隔行）、image 内联缩略 data URI（**帧内最多 2 张、按真实编码字节数预算 18K 逐块填充**，装不下退回 preview；旧字段 preview/contentLength 原样保留=旧客户端兼容）。构建逻辑抽成 Foundation-only 的 `RemoteBoardContent`（单一真相：快照发送与契约单测同源）；iOS 端 `BoardStripView` 直出 note 文本/迷你表格/内联图（无新字段时退回 preview），点条子开**只读详情页**（逐块完整呈现，flow/mindmap/chart 如实降级为类型+预览，编辑仍在桌面）。验收：单测 +8（表格解析/列行封顶/note 截断/**预算退回**/缩略封顶 2/编解码 round-trip=跨端契约）；定点探针 5/5（清板→长 note+表格+1×1 PNG→载荷三块：全文 1200/两数据行/缩略内联/总字节 ≤18K）；iOS 端编译随 SPM 依赖拉取验证（视图渲染走查由用户过目）。
- **同步冲突明细（v0.7.23）**：设置页 Sync 区块新增「Conflict Details」——本机**LWW 输掉**的条目逐条列（域 + 解密后可读标签 + 相对时间，上限 60 随 UserDefaults 持久化，可一键清空）。实现：push 被服务端判 conflict 时（此前只有计数与短码诊断），把胜者密文用新增的 `SyncCrypto.decryptRaw` 解密、经纯逻辑 `SyncConflictLabel` 提取可读标签（书签 title+host / 设置 KV `key = value` / 记忆 content / 首字符串值兜底，截 60；提取不出退 client_id 短码）——`decrypt` 拆出 raw 层不改变既有解码路径。桥 `GET /sync/conflicts` + `POST /sync/conflicts/clear`。验收：单测 +8（五形态提取/非 JSON/无字符串值/截断）；桥探针（结构/清空）通过；**真实冲突产生的端到端需第二设备**——手法记录在案（dev server + curl 第二客户端 + tools/api-sync-smoke.sh 的冲突步骤叠加），下次 dev-server 会话补断言（不碰用户生产登录态）。
- **设备面板（v0.7.23）**：同步设置页新增「Devices」小节——该账号的全部设备（名称/平台/最近一次拉取距今，「从未拉取」如实写；90 天没拉过的置灰=与 GC 活跃窗口同口径；吊销设备红字标注）+ 刷新按钮。服务端新增只读 `GET /sync/devices`（devices ⟕ sync_pull_cursors 台账聚合，限自己、上限 20）。客户端 `SyncAPIClient.fetchDevices` + `SyncStore.refreshDevices`（不持久化，服务端权威；失败如实记录不清空旧数据）；应用桥 `GET /sync/devices` 同源（未登录时优雅早退空列表）。验收：**本地 dev 全链 3/3**（注册→未拉过 cursor=null（全量提拉不算台账、设计如此）→增量拉一次→cursor/seen 就位且名称平台带出→账号级联清理）；`cargo build` + `cargo fmt` 干净；macOS 构建零警告。**注意**：该端点在**服务端镜像**里——部署三连（migrate 无迁移可跳、api 镜像已随本批重推）后生产手机端设备面板才可用。
- **任务结果未读接力（v0.7.23）**：手机不再错过"你不在时跑出的结果"——桌面在会话列表帧的每行带 `unread`（**手机最后一次"看过"该会话之后新增的助手回合数**，封顶 99）。"看过"的两个真实输入：手机 select 该会话（回执上行，即"打开即清"）与**该会话正被快照推送**（停在对话页 = 浏览中）；首次配对播种已读基线（`remote.seenEpoch`），历史不制造一整屏红点。iOS 侧 `RemoteSessionInfo.unread` + 会话列表红色计数角标。桥 `GET /remote/sessions-frame`（同一构建函数）+ `POST /remote/mark-seen`（select 回执同一路径）。验收（**真端点**）：预热播基线 → 小回合产出 → 帧里该会话 unread≥1 → mark-seen 后再取帧 **unread=0** → 历史会话不被误标，4/4 全过；macOS 与 iOS 双端构建通过。
- **新设备接入引导（v0.7.23）**：设置 → Sync 新增"接入引导"——四步 checklist（账号 → 同步密钥 → 类目 → 首次同步）把散在多页的要检查项收拢，**完成度全部从既有状态派生**（登录态/密钥指纹/启用类目数/最后同步时间，零新增状态）：未完成步给一行指引，首次同步未完成时直接带"立即同步"按钮；密钥步完成时展示指纹供核对。首次进入已登录态自动弹一次（UserDefaults 记账，之后不打扰），日常从 Sync 区"接入引导 → 打开"呼出。验收：桥 `GET /panel/snapshot?name=syncchecklist` 离屏成图（完成/未完成两分支同屏、与 `/sync/status` 逐项一致）+ `SyncOnboardingSteps` 派生逻辑进 harness（978 项全过）。






## [v0.7.22] - 2026-10-18
### Added

- **通用墓碑服务端 GC（v0.7.21 服务端批次，镜像已推）**：`sync_items` 的墓碑不再永久保留——拉取带 `device` 时把该设备复合游标记进新表 `sync_pull_cursors`（迁移 0016）；GC 只回收**所有活跃设备（90 天内有拉取）都已越过 + 超过 30 天宽限**的墓碑，无任何游标时兜底只删超 180 天的；过期设备游标（180 天没拉过）顺带清理——**残留风险写明**：这类设备的"没见过的删除"可能被回收、重连时把本地副本当新写入推上来（复活），与"离线设备重连"同语义。触发：拉取后每用户每小时限量跑 + `POST /sync/gc`（可 dry-run）+ `desire-admin sync gc [--dry-run]`；客户端 `device` 上报随 app 0.7.20+ 已随包发出。验收：本地 E2E 冒烟 `tools/api-sync-gc-smoke.py` **20/20**（游标记账/判定支回收与保留/dry-run 不删/兜底支两态/过期游标清理/账号级联清理）；**生产部署 = 部署机跑 build-migrate→migrate→build-api→run.sh 三连（镜像已推注册表）**。
- **从会话提炼技能（v0.7.22 旗舰）**：把刚跑通的一段工作流**一键存成技能**——Agent 面板标题菜单新增「从本对话提炼技能…」：一次旁路模型调用（`MemoryExtractor` 同管道，当前档案口径）读会话的**运行记录**（`SkillDistill.transcript`：跳过 system、工具调用带名与参数、结果截断、超长保尾部），按约定回 JSON 草稿（容错解析：剥围栏/杂谈、名称截 60、描述压单行截 160、正文自带 frontmatter 剥一层、必填缺失整份拒收）→ **预填进既有技能编辑器**，用户剪裁后保存才落盘（草稿不自动写库——不静默存烂技能）。桥 `POST /skills/distill`（`save=true` 时落 `<name>.md` 并 reload）为同源等价。验收：单测 +11（解析六档拒收/描述压行/名称截断/嵌套 frontmatter/运行记录三条）；定点探针 8/8（草稿三字段/默认不落盘/落盘可见于 /skills/删除还原/档案端点模型还原核对）；E2E 新增 MUSCLE28。
- **记忆冲突复核向导（v0.7.22）**：新增记忆与既有事实**可能相关**时不再静默并存——口径先说清（**近似判定**：类别或作用域同桶 + 显著词 containment 重叠 ≥0.34；近似重复 ≥0.8 单列一类。没有端到端语义理解，文案照"可能相关/建议复核"写）。两个入口：**手动添加**即时弹向导（无相关内容直接入库，不打扰）；**自动抽取**不打断回合、相关候选进**复核队列**（UserDefaults 持久化），记忆面板横幅"N 条新学记忆待复核"逐条向导。四种决议：保留新的（删相关旧条）/保留旧的/两条都保留/**合并成一条**（预填兜底拼接「；」衔接、可手编；合并前先删两边再写入，避免去重守卫误伤）。桥 `GET /memory/conflicts` + `POST /memory/conflicts/resolve`（factID=复核态 / newText=手动态）为同源等价。顺带加固：桥的 `relatedIDs` 逐元素容错解析（`as? [String]` 遇数组内 null 会整组退化静默吞参——探针照出并修复）。验收：单测 +6（候选桶规则/近似重复分类/异桶不打扰/合并拼接去重）；定点探针 8/8（四决议语义 + 队列查询 + 清理零残留）；E2E 新增 MUSCLE29；面板交互留用户走查。
- **轨迹复盘卡 → 输出规则（v0.7.22）**：轨迹页每个回合卡片底部新增「把失败模式写进输出规则…」——从该回合的步骤里**模板化派生**规则草稿（不经模型、可解释）：被用户拒绝过的工具（"先征求确认"）/返回过错误的工具（"先校验 Error: 前缀、失败换方案"）/平均耗时超 8s 的慢工具（"先告知预期耗时"），按 工具×种类 去重、封顶 3 条；点开 sheet 可编辑/删行，「Add to Output Rules」逐行追加进设置里的输出规则（`<output_rules>` 层，去重），之后每一轮都带上。纯逻辑 `TurnReview` 进 harness；桥 `GET /agent/rule-draft` + `/ai/output-rules`（get/add/remove）同源开放。验收：单测 +9（步事实抽取/顺序与去重/均值聚合/干净回合不硬凑/封顶/模板渲染）；定点探针（草稿命中 errored·readFile + 规则增删去重，按轮包转的假端点）；E2E 新增 MUSCLE30（注意 `MUSCLE30` 含 `MUSCLE3` 子串——假端点分支必须排在 MUSCLE3 之前）。
- **周报（v0.7.22）**：每周固定时间（默认周一 09:00，可改星期与时间）把"近 7 天"的**确定性回顾**落进会话备注 + routine 档系统通知——**纯模板、零模型调用**（同心跳互补：那是模型自决"要不要打扰"，这是定期给个交代）。内容：活跃会话数与消息数、窗口 token 与轮数（逐日桶求和，窗口精确）、新记忆条数与样例、收件箱待办分类计数（复用 `AgentInbox.build` 全量现状）、新技能名；**金额刻意不进周报**——逐日桶只有 token，塞一个全时段金额会撒谎（费用看使用统计页）。调度用自持 60s tick（同心跳模式）：到点且本周未投递过才跑、回合进行中推迟；上次投递时间与文本持久化。设置页（Agent ▸ 周报）：开关 / 星期 / 时间 / 「立即生成」。桥 `GET|POST /agent/weekly-digest`（状态 / run-now·enable·disable）同源。验收：单测 +7（compose 各段/空窗省略/不含 $/紧凑 token）；定点探针 9/9（初始态/enable/生成文本/备注落会话/幂等 due/lastDelivered/收尾）；E2E 新增 MUSCLE31。
- **收件箱批处理（v0.7.22）**：收件箱页进入「选择」模式后多选条目，底部批量条——**稍后 1 小时 / 明天 9 点 / 忽略**；头部出现「已隐藏 N · 恢复」chip 一键全部恢复。实现关键：条目是每次从各 store **实时派生**的（`AgentInbox.build` 纯函数），所以隐藏记在**稳定条目 id** 上的持久台账（`AgentInboxDismissalStore`：忽略=永久隐藏、稍后=到期自动回列表），构建后过滤；周报的"待办计数"复用同一过滤（隐藏的不在回顾里复活）。桥 `POST /inbox/dismiss`（ignore|snooze，hours 或 until epoch）+ `POST /inbox/restore`（缺省=全部）+ `/inbox` 行带 `id`/`hiddenCount`。验收：定点探针 11/11（入箱带 id/忽略隐藏与回执/恢复重列/稍后未来隐藏/改过去即回/清理零残留）；E2E 新增 MUSCLE32。
- **Crew 运行观察面（v0.7.22）**：Tab Crew 条子从"一排状态点"升级为**实时观景台**——运行中逐 worker 展开详情行：当前步骤（"思考中（第 N 轮）"/"调用 X"/"撰写报告"）、工具调用计数、**自走的已用时**（TimelineView，不依赖发布）；概要行保留状态点、目标与「Cancel」；全部落定后新增 **✕ 一键收起**（原 v1 只有文案说"可关闭"、实现缺失，本次补齐 `AgentCrewStore.clear()`）。实现要点：`WorkerTask` 是引用类型、字段变更不触发 `ObservableObject`——store 侧加 `noteProgress` **节流发布（≥1s）** 防每 token 重绘；顺手清掉条子里一处 `Color.accentColor`（违反强调色规范的历史遗留）。桥 `GET /crew`（逐 worker 的 state/currentStep/elapsedSec/toolCalls/result 前缀 + tokens + settled）+ `POST /crew {clear|cancel}`。验收（**真端点**）：worker 实时步骤与工具计数在场（假端点首轮）→ 真端点双 worker 全落定、真实答案回执、clear 生效；token 计数的既定语义重申：网关不在流里上报 usage 就是 0（没上报不计入，不猜）。
- **评估集管理（v0.7.22 收官）**：轨迹页头部新增「评估集」菜单——**一键把 👍 过的回合导出为 JSONL**（一行一回合：conversation/title/goal/answer/steps/startedAt；派生**复用 AgentTrace**，与轨迹页/评估同源不另养定义），默认落 `~/Documents/DesireAgent/eval-thumbsup-<时间戳>.jsonl`；菜单内直接列出最近 5 份导出（点击在访达显示），回执在页头如实显示导出回合数（0 回合也写空文件、不谎报）。桥 `POST /agent/eval-export` / `GET /agent/eval-exports` / `POST /agent/eval-export/delete`（**只许删 `eval-thumbsup-*.jsonl`**，防误删用户文件）。验收（**真端点**小回合）：反馈 up→导出回执 turns≥1→文件存在且首行含 goal/answer→列表在列→删除生效且文件消失→测试会话与反馈收尾清理，7/7 全过；E2E 新增 MUSCLE33。









## [v0.7.21] - 2026-10-18
### Fixed

- **回合末 usage 偶发少记一轮（预算/成本读数漂移，v0.7.21 修复）**：预算 E2E 在 "920/500" 断言处 8 连绿后偶发一红照出的真竞态——流式处理的 `assistantMsg` 是 `messages` 里的**值拷贝**，而 usage 常作为该轮**最后一个事件**到达：没有后续 text/toolCall 事件触发 write-back 时，token 只留在本地副本里；`conversationUsage` 从 messages 派生，于是预算停机提示与成本统计偶发**少记最后一轮**（读数停在 460 而断言要 920）。修复：流结束后在工具执行/下一轮之前**无条件把副本写回 messages**（差异才写，id 找回防错位）。复测：修复作用于下一轮套件验证；缺陷行为在 8 次全量中有 1 次可观察。

### Added

- **命令面板升级为全局混合检索（v0.7.21 旗舰）**：⌘K 从"命令清单"升级成五源聚合入口——命令 / 打开中的标签 / 书签（叶子）/ 历史（最近 300）/ Agent 会话（最近 120，副标题=首条消息摘要）。分组展示带**每源命中数徽标**（显示 8 / 共 23）；↑/↓ 只踩行不踩组头、回车执行、**⌘回车对可打开的行（标签/书签/历史）走新标签**、esc 关闭；空查询 = 初始态（命令按**最近使用**序——持久化在 `commandPalette.recentCommandIDs`，其后目录序；标签按窗口顺序）。检索与分组收口在新纯逻辑 `PaletteSearch`（评分六档：标题前缀 100 > 标题词首 80 > 标题子串 60 > URL 子串 50 > 副标题 40 > 模糊子序列 20，同分保持输入序、每源截断 8 条）；四源行构造收口 `PaletteSnapshot`（UI 首开快照与桥 `/palette` **同一处构建**，两个入口的结果不会漂移）。验收：单测 +17（评分档位/分组截断与 total/同分稳定/初始态/显示序列头行交替）；定点探针 10/10（书签前缀命中与 ⌘Enter 资格、标签+历史 URL 命中、命令前缀优先、空查询初始态、清理零残留）；E2E 新增 MUSCLE24（五源 + 初始态 + 截断进套件）。UI 键盘走查（↑↓/回车/⌘回车）留用户过目。
- **站内查找升级（v0.7.21）**：查找栏新增**大小写敏感开关**（"Aa"，开时强调色高亮；粘性偏好存 `findCaseSensitive`）与**命中片段预览行**（首个命中 ±40 字符、两端截断带省略号，显示在查找框下方——纯读操作、无高亮副作用）。计数与片段共用同一套匹配语义（`findCountJS`/`findSnippetJS` 携带同一 caseSensitive 标志；原生 `WKFindConfiguration.caseSensitive` 同步设置，高亮/跳转行为与计数口径一致）；跨标签命中列表（0.7.14）原样保留。**多词 AND 明确不做进本期**：那需要 JS 全量接管高亮与导航，否则会出现"计数按 AND、回车跳转按字面量"的双口径——留后续专项。验收：定点探针 6/6（不敏感命中 3 / 敏感三态各 1 / 无命中时片段为空）；E2E MUSCLE24 增补同组断言（fixture 大小写三态页）。
- **站点控制中心（v0.7.21）**：点地址栏锁图标弹出的一站式"本站设置"——缩放（−/100%/＋，点百分比即重置）、暗色、自动播放、页面字体（摘要行 → 打开既有站点字体弹层）、已拦截元素计数（→拦截面板），底部「清除本站覆盖」把缩放/暗色/自动播放/字体一次还原（**拦截规则不动**——内容级决定走拦截面板单独管）。实现两处收口：`SiteSettingsStore.clearOverrides`（store 级清除，UI 与桥共用）+ `BrowsingActions.clearSiteControls`（页面就地还原：暗色样式撤除、缩放复位、字体注入重施），桥 `POST /site-settings/clear` 同序等价。验收：定点探针 6/6（四项覆盖就位 → 页面侧 16px+样式标签生效 → 清除 → 四项回默认且页面 10px/样式与暗色标签齐撤）；弹层视觉与交互走查留用户过目。
- **下载面板拖拽与快捷操作（v0.7.21）**：完成行可**直接拖到 Finder/邮件/任意 App**（`NSItemProvider(contentsOf:)` 携带真实文件 URL；仅"已完成且文件存在"的行挂拖拽——进行中/失败行没有可交付实体，不挂假手柄）；**双击完成行 = 打开文件**（与右键「Open」同路径）；右键菜单补 **Copy Path**（复制本地路径，与既有 Copy Link 并存）。现状核实说明：右键的 Open / Show in Finder / Preview 0.7.19 起已在（原计划里的"补打开"无实际缺口，不做）；"批量面板条目跳单条面板"经核实无真实落点——批量引擎的条目不在 DownloadStore 单条面板里，跨面板跳转没有目标可去，同样不做（不做清单会写进 ROADMAP）。验收：构建零警告 + 手势/拖拽交互留用户走查（拖拽属于无法用桥断言的系统交互——AX 也够不到拖拽会话）。
- **阅读进度记忆（v0.7.21）**：阅读列表里的页面自动记滚动位置，重开回到读到的地方——条目新增 `progress`/`progressAt` 可选字段（旧文件零迁移、随云同步走且**盖 LWW 戳**，否则 FlatSyncMerge 会当旧值拒收）。采集用**零常驻注入**的取舍：每 15 秒对"当前标签恰在阅读列表里"的页面做一次纯读（`WebView.scrollProgressJS`，不可滚短页返回 0），切标签前先补采一次再换跟踪对象；恢复走既有 didFinish 钩子模式（`ReadingProgressTracker.restoreIfNeeded`，每条 URL 一次、比例 <2% 不恢复）。列表面板行显示进度戳（已记录且未读完时；悬停提示 Resume reading）；桥 `/reading-list` 行带 `progress` + `POST /reading-list/progress` 可直接写。验收：定点探针 6/6（写入回执/行字段/页内读取口径 ≈0.62/**关标签重开自动滚回 ≈50%**/清理零残留）。
- **会话内查找（v0.7.21）**：Agent 面板 ⌘F 弹出查找条——跨消息子串查找（大小写不敏感，**只扫正文 content**：纯工具调用消息与折叠推理不参与，避免命中噪音），命中消息**强调色描边**、自动滚动定位（复用既有 ScrollViewReader 的 `.id(msg.id)`，proxy 由底部锚点捕获）；Enter/↓ 下一个、↑ 上一个、计数 "n / m" / "No matches"、Esc 关闭。面板级 Esc 的处理顺序为**查找条优先**（开着先关它，不影响"取消回合"语义）。纯逻辑 `AgentMessageSearch` 进 harness（Foundation-only，+5 项），桥 `GET /agent/find?q=` 同源开放（E2E MUSCLE26）。
- **历史站点分组收口（v0.7.21）**：核实后按"只做真缺口"落地——date/site 双模式分组与按站点删除 0.6.x 起已在，本次补三件：① **站点组可折叠**（组头 chevron 点击折叠/展开，折叠态保留组名与计数）；② **站内相对时间**（站点模式下每行行尾显示"2 小时前"这类相对时间，核扫描"这站最近看了啥"）；③ **聚合口径抽纯**（`HistoryGrouping`，Foundation-only 进 harness +6）——面板与桥 `GET /history?grouped=1` 同源（分组按"组内最新访问降序"，常用站浮前；桥返回 groups/total/groupedTotal 供守恒断言）。验收：定点探针 4/4（结构/计数守恒/本域在组/降序）；面板折叠交互留用户走查。
- **书签死链清理向导（v0.7.21）**：把 0.7.20 的巡检报告变成**可勾选、可批量清理**的界面——书签面板头部新增听诊器按钮打开「书签健康」：空闲态选限量（50/100/200）点开始；运行态进度条；完成后**死链默认全选**（可逐条取消，取消过的不再被重算勾回）、每条带原因徽标与「打开」试看，跨站重定向只列信息（手动更新，这里不改动）；「删除所选」走既有 `store.remove` 路径（墓碑 + 落盘 + 同步），**唯一清理出口、绝不自动删**。桥 `POST /bookmarks/health/cleanup {urls}` 是同序等价（返回 removed/missing）。验收：定点探针 6/6（入队/真 404 命中/好链零误伤/removed 与重复 missing 路径/死链删好链留/清理零残留）；E2E 新增 MUSCLE27（fixture 恒 404 靶页）。









## [v0.7.20] - 2026-10-18
### Fixed

- **书签 HTML 导入对带文件夹的导出文件整份解析为空（v0.7.20，去重探针挖出）**：解析器只在"紧跟 `<DT>` 之后"才检查 `</DL>`，而真实导出（Safari/Chrome/Firefox）里 `</DL>` 出现在**两个 `<DT>` 之间**——文件夹永远不回弹、子项被无限嵌套进栈，`root` 最终为空：手选任何真实导出文件都会得到"没找到书签"。修复：`<DT>` 与 `</DL>` 按出现顺序取最近者统一处理，收尾 flush 改为先 pop 再挂（原版会把未闭合文件夹挂进它自己）。解析实现拆到 Foundation-only 的 `BookmarkHTMLParser` 并进单测（嵌套/兄弟文件夹/平铺/未闭合四类用例，harness +7）。

### Added

- **标签页自动分组（v0.7.20 融合旗舰）**：一句话把满屏标签按主题理好——新工具 `autoGroupTabs {dryRun?}` 取全部标签的标题/站点做**一次旁路模型聚类**，复用 `TabGroupStore` 建组归位（配色顺延、同名组沿用不重开）。**dryRun 先看方案**（"先看看怎么分"→只回分组提议、什么都不动）、应用后再用；模型输出不可信一律擦干净：剥代码围栏/前后杂谈、越界与重复下标剔除（每个下标只归一组、先到先得）、单标签组丢弃、重名组加序号、组名截断——纯逻辑进 `TabGroupCluster`（tests/run.sh +9 项）。验收（真机探针）：dryRun 零改动 ✓、应用后精确建出两组各 2 条并与既有组互不影响 ✓（探针只对自己的 fixture 标签分组，正在使用的标签决不碰）。
- **日历与提醒双向（v0.7.20）**：OS 协作从"能记能读"补齐到**能改能删**——三件新工具：`updateCalendarEvent`（改名/改时/改时长/地点/备注/换日历）、`deleteCalendarEvent`（**risk=dangerous**：不可逆操作每次显式确认，没有 Always-Allow 可偷渡）、`updateReminder`（改名/改期/备注/换列表）。三件共用同一条匹配纪律：按标题子串 + 可选日期窗口定位，**命中唯一才动手，多命中一律拒绝并列出候选**（"删错比删不掉更糟"）；改动的每一项都以"旧值 → 新值"如实回述。工具定义/能力页（OS 协作簇归入「系统与技能」）同步。真机验收 8/8 ALL PASS：提醒 建→改→列表读回新名新期→完成清理 ✓、多命中拒改列候选 ✓、日程 建→改（改名+改时，列表核回）→**删（走审批放行）**→复读已消失 ✓——探针对象全清、你的日历与提醒未被误动。
- **书签死链校验（v0.7.20 替人干活）**：新工具 `checkBookmarkLinks {urls?, limit?}`（桥 `GET /bookmarks/health` + `POST /bookmarks/health/check` 同源）——**长任务模式**：立刻返回"已开跑 N 条"，后台 4 并发探测（**HEAD 优先、Range GET 复测**——不抓正文，8s 超时），完成后把**死链 + 跨站重定向**清单落成会话备注 + 系统通知；**绝不自动删任何书签**，报告交给用户点头后再清（清理走既有 removeBookmark）。判定口径写死并注释：2xx/3xx 可达；**401/403 不算死链**（存在但需权限/被反爬拦——误伤比漏报更扰人）；终态 origin 与原始不同才算跨站重定向（同站跳转/补斜杠不报）；`urls` 过滤保证按批触发不误碰列表其它书签。真机验收 5/5 ALL PASS：入队 4 条 ✓、死链仅命中真 404 ✓、好链零误伤 ✓、同站 302 零误报 ✓、进度与时间戳就位 ✓（fixture 书签全清）。
- **鼠标手势与超级拖拽补上设置入口（v0.7.20）**：两项功能本体 0.7.13 就已发货（右键拖动 ← 后退、→ 前进、←→ 刷新、↓ 新标签、↑ 关标签；拖链接到页面空白 = 后台标签打开），但**默认关且设置页没有开关——等于用户开不到**。现在「通用 › 手势」段补上两项开关（带操作说明副标题），拨动即生效（监视器随开关即时重建，无需重启）。轨迹→动作映射抽成 `MouseGestureTrail` 纯逻辑（Foundation-only 进单测 +8 项）。另经查实：「全部标签页查找」（FindBar 跨标签命中列表 + 点跳）0.7.14 已交付，本项无需再动。真机 AX 验证 4/4：设置页开关就位、按动后 `mouseGesture.enabled` / `superDrag.enabled` 正确落盘并可往返复原（收尾已复位为默关）。
- **站点级字体（最小字号 + 字体族，v0.7.20）**：任意站点可把过小的正文文字抬到设定的下限，并指定一个默认字体族——工具栏「⋯」菜单新增「Page Font」（站点弹层：跟随默认 / 关闭 / 12–18px；字体族附带 PingFang/宋体/楷体/Georgia 等档位），设置页「外观」新增两个**全局默认**（未覆盖的站点都跟随），Agent 侧新增 `setSiteFont` 工具（同一套三态语义：不给 = 不动、0/空串 = 本站关闭、followDefaults = 清除覆盖），桥 `/site-settings/font` 同步开放（改完对活动标签立即重注入，不用刷新）。三条实测收敛的语义：① **最小字号是逐元素抬升**（CSS 没有 min-font-size）——覆盖前先把元素**原内联值存进 data 属性**、还原时原样写回；最早一版直接 removeProperty，网页自己的 10px 内联字号被抬升后再还原会掉到默认 16px（原值销毁），复扫时还会把自己设的 !important 读成"已经够大"而自毁，重写为"按保存原值判断去留"后探针 22/22 全绿；② **字体族不加 !important**、只作 html/body 的默认族——网页自身指定的字体照样赢（浏览器"标准字体"同语义，也不破坏图标字体）；③ 全局默认与站点覆盖**三态分离**（站点"显式关闭"能挡住全局默认）。MutationObserver 去抖复扫覆盖懒加载/SPA 重渲染。验收：定点探针 22/22（抬升/作者优先/三态/还原/全局联动）；E2E 新增 MUSCLE21（同一链路进套件）；单测 +12（夹取/清洗/解析，harness 856 项全过）。
- **书签导入去重向导（v0.7.20）**：导入前把解析结果与现有书签库对照，**先给用户看再落库**——重复分为"已在库中"（含尾斜杠/大小写/默认端口/fragment 差异的结构等价归一）与"文件内重复"（同文件里更早出现过），向导列出重复清单与三条统计（文件总数/全新/两类重复），两个出口：「仅导入全新」（默认，簇中保留首现）与「全部导入」（连重复一起保留，保留两份）。全新文件导入维持"直接进库"的原有体验（有重复才弹窗）。同一套 `BookmarkImportDedupe` 逻辑开放为桥 `POST /bookmarks/import`（`html` 或 `path` 二选一；`dryRun` 只回计划 + 重复样例；`strategy=skipDuplicates|keepAll` 落库）——面板向导与自动化共用一条链路。归一化刻意保守：不同路径/查询一律算不同书签，http≠https（宁可少报重复，不误合并收藏）。定点探针 19/19（dryRun 统计/样例、skip 落 3、keepAll 落 5 且重复并存、缺来源与空文件走 error 约定、清理零残留）；单测 +12（归一化折叠/划分/空壳文件夹剔除/空文件夹保留）；E2E 新增 MUSCLE22。
- **AI 双语对照（v0.7.20）**：工具栏「⋯」菜单新增「双语对照」（`bilingualTranslate` 工具 / 桥 `POST|GET /bilingual` 同权）——页面块级文本（p/li/标题/引用/表格单元格等）按 8 块一批交给**当前档案的模型**互译，译文逐条插到对应块之后（原/译对照阅读；列表与表格内嵌到项内、其余挂在块后），流式落页、边翻边读。三条语义：① 目标语言 = 系统首选语言（中文系统 → 简体中文）；② 只翻**正文块**（≥12 字符、可见、上限 60 块/1.5 万字，标题也算一块），译文条数与原批不符**整批丢弃**（对齐错误比没翻译更伤）；③ 状态按**标签**记且**不持久化**——导航后仍开着的标签自动重施，关掉即clear（译文节点与块标记一并清）。过程中修一处编译期问题（`callAsyncJavaScript` 尾随闭包与 async 重载歧义）。验收：定点探针 14/14（改档案指向假端点→开启→收尾→DOM 计数/序号对齐/编号行落假端点日志→关闭清零→**档案端点/模型还原并核对**）；单测 +8（`BilingualParsing`：JSON/围栏/杂散文字/条数不符/行回退）；E2E 新增 MUSCLE23（套件假端点按标记回译文）。








## [v0.7.19] - 2026-10-17
### Added

- **阅读列表批量摘要（v0.7.19 旗舰）**：「读完这 N 篇给我一份汇总」变成一条后台流水线——新工具 `summarizeReadingList {limit?, force?, urls?}`（桥 `POST /reading-list/summarize` 同源）：对未摘要条目**逐篇 readURL 取正文**（已开标签复用含登录态；否则离屏加载）→ **一次旁路模型摘要**（`MemoryExtractor.collectText` 同管道，当前档案口径）→ 写回条目 `ReadingListItem.summary`（可选字段、旧文件零迁移；**盖 LWW 戳随云同步**）。长任务模式（同媒体导出）：工具/桥**立刻返回**"已入队 N 条"，逐条写完即存（**阅读列表面板行内实时出现**），收尾发系统通知 + 会话备注；面板加「全部摘要」一键入口（带 x/y 进度）与逐条右键「摘要 / 重新摘要」；`listReadingList` 带 [summary] 提示让模型知道哪篇摘过。稳健性：单篇失败（离线/超时/空稿）**不写任何标记**、下轮自然重试；`urls` 过滤保证按条触发**绝不误动**列表里其它条目（E2E 有专项断言）。定点探针 4/4 ALL PASS（入队/落回/实读回显/只动指定条目）；E2E MUSCLE19 已进套件。
- **备忘录工具（v0.7.19）**：系统级协作第三件——`addNote` / `listNotes` / `searchNotes` 驱动 Notes.app（缺省落「Desire」文件夹、首次自动创建；搜索扫最近修改至多 120 条、标题+正文客户端过滤——Notes 没有服务端全文检索 API，这点已如实写进工具描述）。权限两条都按纪律落位：Hardened Runtime 下发 Apple Events 需要 `com.apple.security.automation.apple-events` entitlement（已加，AMFI 实测放行）+ `NSAppleEventsUsageDescription` 说明；TCC「自动化」授权**懒请求**——首次真调用才弹「Desire 想控制备忘录」，osascript 调用带 30 秒超时、超时如实回报"点了允许再试"（与提醒事项"弹窗可能永不渲染"预案同款）。三段 AppleScript（建笔记/清单/搜索）经 `osacompile` **编译期校验**（含 Notes 词典解析、换行与特殊字符转义；编译不发送事件、不触发 TCC）。E2E MUSCLE20 走"参数校验先于授权"路径（缺标题 / 搜索词太短 → `Error:` 约定，绝不发起 AppleEvent）；定点探针 3/3 ALL PASS。
- **DPP 检查器试跑（v0.7.19）**：DevTools「DPP」页签每个声明动作的行尾新增**「运行」**——走**与回合内完全相同**的审批闸门执行单个动作（`runInspectorToolCall` 直通同一 gate：risk 分级/审批卡/白名单/DPP 站点放行全部照常，内部动作直跑、persist/outbound/danger 会弹卡，**不是绕过审批的侧门**）；试跑前把**本窗口**的 Agent 面板亮出来（审批卡有处可落；显式点名会话，多窗口不串），结果行只显示在检查器里、不进对话。验收（真机 AX 驱动）：fixture 声明 → 瓢虫开面板 → 切 DPP 页签 → 断言动作行在列 → 按「运行」→ 页面副作用落地（`window.__refreshed`）→ `completed` 回执落进检查器；桥路径（`/page/dpp-action`）双跑对照亦过。排障沉淀：**fixture 的 `body.innerText += …` 是破坏性赋值**（会把按钮换成文本节点，第二次点击必炸——gate_e2e 同款写法靠每轮重导航掩盖了它）；**AX 盲按切换钮会把开着的面板关掉**——新增 `tools/axexists.swift`（幂等存在性判断）与 `tools/axpress-near.swift`（同为「DPP」时按锚点同行取近），二者已随库。
- **启动行为扩展与崩溃恢复提示（v0.7.19）**：「启动时」从两档扩到四档——继续上次会话（默认）/ 新标签页 / **打开主页** / **打开指定页集**（新设置行：多个 URL 以空格或换行分隔、封顶 10 个，解析是 Foundation-only 的 `StartupPageSet`，非 http(s)/非法/重复自动滤除并进单测）；设置改动**桥可即改即生效**（`POST /sync/setting`，重启类断言直接读 `/state.startupBehavior`）。崩溃恢复把原先的静默采纳**说清楚**：异常退出后按情况给一条带细节的提示——"上次异常退出——已恢复 N 个标签"（采纳路径，带上标签数）/ "已按启动设置打开主页/指定页集/新标签页"（非采纳路径），全部走既有 toast 通道。`/state` 新增 `startupBehavior` 与 `launchedAfterCrash` 字段。验收（真机探针，含整套备份/复原）：桥改 → 重启断言主页档 ✓、页集档（两条 URL 都在）✓、恢复会话档（采纳最近会话）✓、崩溃标志（模拟异常退出 true → 干净退出归零）✓——全程用户的会话文件/索引/归档先备份后复原、零残留。
- **下载体验补件（v0.7.19 收官）：并发上限真实可控 + 行内预览**。「下载」设置新增**同时下载数**（不限/1/2/3/4/6，按窗口计）：超限的下载**借既有暂停机制停成 resumeData 排队**（列表行显示"等待下载空位…"），名额空出时经 `.downloadSlotFreed` 通知自动放行、走同一条 checkpoint 竞态安全路径。设计上踩过并弃用了一版"挂住 decideDestination"的实现——那条路赌 WebKit 的等待窗口，实测会把 parked 下载判失败；也修了"新下载把自己算进进行中计数"导致上限=1 时首条自锁的缺陷（`beginTransferIfAllowed(excluding:)`）。**限速**如实说明：WebKit 的 WKDownload 没有节流 API，设置项副标题里写明"这是能做到的真控制"，不做假 UI。**行内预览**：完成的行右键「预览」→ QuickLook 内嵌 sheet（图片/视频/音频/PDF/文本统一渲染，系统 QLPreviewView 零自研），带"在访达中显示"。真机验证：双下载串行（queued 出现 → 两条都 completed）✓；预览为代码审查+构建收口（popover 面板行的 AX 点击链受 popover 树外露所限，未做 AX 断言——点一次即可目视）。






## [v0.7.18] - 2026-10-17
### Fixed

- **固定标签的第一个胶囊被红绿灯遮住（用户实拍报告，v0.7.18）**：真根因是**宽度硬钳**——固定标签的胶囊被 `.frame(width: 50)` 钉死，而胶囊内容会随元素变宽（分组色条/容器点/音频钮/图钉都会加），超宽内容被 SwiftUI 在 50pt 槽位里**居中**→胶囊背景往左溢出 7~15pt，正好钻到红绿灯底下（"不 Pin 正常、一 Pin 第一个胶囊就被遮住"）；改成 `.frame(minWidth: 50)`（下限保等宽观感、内容多则自然变宽）。顺带把固定标签的图钉从"6pt 角标叠在图标右下角（半截越出）"改为**并排画在图标左侧**（9pt，完整在胶囊内）。
- **缩放记忆三路收口（v0.7.18）**：菜单 ⌘+/⌘−/⌘0 与智能体工具（zoomIn/zoomOut/resetZoom/setZoom）此前直接改 webview 缩放、**不记站点**——下次同站导航 didCommit 按已存值应用，用户看到的就是"刚调好的缩放自己弹回去"（工具栏是唯一会记的入口）。现在四个入口统一走 `Tab.applyPageZoom`（双写 + 记站点；重置即清除该站记录）。E2E 新增 MUSCLE15（setZoom 150% → 同站导航 → listTabs 复核 150% 仍在 → resetZoom → 再导航无缩放标记）。
- **关窗即归档（v0.7.18）**：窗口关闭**那一刻**就把它会话文件移进「已归档会话」（仍可从面板/工具找回）——此前要等下次退出时统一清理，实跑一天攒了 23 个已关窗口的会话文件，成为下次启动"最近会话"采纳的诱饵（幽灵窗口复活/投递目标指向已关窗口一串问题的土壤）。三条边界都有实测依据：① **还有别的活窗口才归档**——判据看"别的 manager 里有标签的 webview 挂在活窗口上"（SwiftUI 关窗后实例滞留 + 离屏快照等游离 manager 的实测坑：按存活数判断会把关最后一扇窗误判成还有窗口，把用户会话归档掉、下次启动恢复落空）；② **退出流程中不归档**——AppKit 在终止时会给窗口补发 willClose，此刻索引已写好，再归档就把索引里全部活动窗口的会话变成采纳不到的死键（实测复现并修复）；③ **关最后一扇窗再退出**仍按"继续上次会话"语义留给下次启动。另补一条窗口关闭的诊断日志（其它窗口/终止中/是否归档）。
- **DPP 逐动作审批补上验收轮 + 一处静默退化修复（v0.7.18 收口）**：`gate_e2e.py` 新增 **D 轮**——danger 动作 → 授权卡上「本站始终允许」（`alwaysAllow` + siteGrant）→ 断言授权**持久化为「站点 × 动作」规则**、**二次执行全程不再弹审批卡**且照常执行（27 项全过）。补测照出一处真 bug：桥 `POST /approvals/resolve` 收下了 `siteGrant` 参数却**没有往 store 转发**——经桥做「本站始终允许」会静默退化成普通放行（规则不落库、下次照样弹卡）；已修（`resolveApproval(outcome, siteGrant:)` 直通，D 轮走的正是审批卡同名代码路径）。
- **标签组 UI 收口（v0.7.18）**：右键菜单补齐**重命名**入口——顶部标签栏的胶囊（含折叠组胶囊）与侧栏行都新增「重命名分组…」，走与「新建组」同款的输入 sheet（`TabGroupPrompts` 统一收名）；侧栏同步补齐整组操作（折叠/展开、删组、移出组、加入组）与**折叠组行**（组名 + 数量、点开即展开），与顶部栏语义一致。顺带修掉三处 AX 实测照出的缺陷：① **折叠一个组、胶囊不出现**——TabBar 收 `tabGroups` 值参数、数据又经计算属性取 store，store 变化不触发重绘（"隔着另一个 store 读嵌套 ObservableObject 不重绘"的老坑；改为 `@ObservedObject groupStore` 直读）；② **后台运行时新建/重命名提示静默不出现**——`NSApp.keyWindow`/`mainWindow` 在后台都是 nil，alert sheet 直接 return（改为退到任一可见常规窗口）；③ **侧栏模式下完全无法建组**——顶栏在侧栏模式是隐藏的，而侧栏未入组菜单的 `!tabGroups.isEmpty` 门把无组场景的入口整个吞掉（菜单常驻 + 抽出 `createGroupFromTab` 顶栏/侧栏共用）。另补 `Copy Performance Snapshot` 的中文。验收（**AX 驱动真机**）：建组→折叠→重命名（断言 `/tab-groups` 变化）→删组全链路通过，顶栏与侧栏两条路径都验；新增 `tools/axmenu.swift`（AXShowMenu 开右键菜单→按条目 press→给 alert sheet 填值，补 axpress 够不着的菜单/表单场景）。





### Added

- **`readURL`：离屏取正文（v0.7.18 首批）**——不开标签读任意链接："读一下这篇给我要点"、"把这几个链接都看看"、扫一个页面找入口，以及热点选题/批量阅读的地基。页面**已经打开**就借它的 webview 直读（零等待、含登录态、不打扰页面）；没打开才离屏加载（一次性 webview + **当前档案的 data store** + 与主浏览一致的桌面 Safari UA，20s 超时退场）。返回标题 + 正文（innerText，尊重 CSS 可见性，压缩空行、封顶截断）+ 链接清单（可关）。口径如实标注：shadow DOM/跨源 iframe 正文不在内；与 httpRequest 同族过审批，不进只读自动放行。E2E MUSCLE13（已开标签路径 / 离屏路径 / 坏 URL 错误口径 / **不开新标签**）。
- **网页数值盯梢（页面监视 v2，替人干活·电商/运营三用）**：监视条目可标注**数值字段**（`numericSelector`）——每次检查把命中的**第一个数字**记进历史（封顶 60 点，千分位/货币符号自动处理），配 `alertAbove`/`alertBelow` 阈值后**只在跨线那一刻**告警一次（不重复刷；通知走既有分级管线，免打扰/预算照管）。页面监视首次进工具面：`listPageWatches` / `addPageWatch`（含数值与阈值参数）/ `removePageWatch` / `checkPageWatch`——"帮我盯着这个价格，低于 1200 告诉我"现在一句话搞定；桥 `/watches*` 同步补数值面与告警字段；设置页监视区块新增「数值盯梢」行（最新值/读数笔数/阈值 + **迷你走势**）。纯逻辑（取数/跨线判定/历史封顶/旧存档回兼容）进 tests/run.sh；E2E MUSCLE14（建监视→基线 1,299→fixture 改价→跨线告警"低于 1200"→列表→删除，桥面复核清干净）。
- **朗读工具 `readAloud` / `stopSpeaking`（v0.7.18）**：智能体现在能把页面念给人听——"把这篇念给我听"一句话搞定，走**端上 TTS**（AVSpeechSynthesizer，零费用、数据不出机）：`readAloud` 给了 `text` 直接念，没给就取当前页**可读正文**（隔离世界提取器，与阅读模式同源启发式，开放 Shadow DOM/同源 iframe 也认；封顶 20000 字符、截断如实回报），`stopSpeaking` 随时停（分级 readonly——消音永远安全；readAloud 本体留 sideEffect，与 notify 同类）。配套把 TTS 服务接上 synthesizer delegate——**自然读完/被打断时 `isSpeaking` 现在会归位**（此前读完后阅读模式工具条一直显示"在讲"）。桥补 `GET /speech` 与 `POST /speech/stop`（自动化观察与收尾）；能力页归类「媒体提取」。E2E 新增 MUSCLE16（文本路径→在讲→停→页面提取路径带标题→停），定点探针 7/7 ALL PASS。
- **会话预算与超支提醒（v0.7.18）**：给会话设 token 预算（0 = 关；桥 `POST /agent/budget`，或对话里说一句「把预算调到 xx」——新工具 `setTokenBudget`，只在用户明确要求时调）。用量按**对话累计**（`AgentUsage` 同口径：主回合 + 旁路调用）算：到当前档位额度的 **80%** 面板状态行出 chip（橙，悬停含明细）；到 **100%** 回合**停在步骤边界**并给一次性说明（"不再静默继续"）——停机即把档位推进到 `floor(used/budget)+1`，调大预算或继续说一声就能跑到下一档，而不是一碰上限永久卡死；档位随会话落盘，互不串台。状态行 chip 与桥 `GET /agent/budget`（budget/used/state/stopLevel/percent）同源；跃迁经 BridgeEventBus 发 `agentBudgetWarning` / `agentBudgetStopped` 事件。纯逻辑（档位评估/阶梯推进/百分比/停机文案）进 tests/run.sh；E2E 新增 MUSCLE17（假端点带 usage 推到 460/500 → warning；续跑 → 停住 + 档位阶梯前进），定点探针 7/7 ALL PASS。
- **热点选题助手（v0.7.18 收官）：内置「热点选题」剧本 + 每日选题采集一键安排**——新内置技能 `hot-topics`（随启动幂等种入，老装机也自动拿到）：promotionBrief 读已有选题去重 → **readURL 读热榜/趋势页**（技术社区 + 综合热榜各一条即够，DPP 站点优先 pageExtract）→ 挑 3-5 个与运营目标相关、能写出观点的热点 → 逐条 `promotionSave {status:"idea", platform=来源站点, title=题面, body="切入角度 + 来源: <url>", goal=相关目标}`；规则写死"只报实读、来源链接来自本次返回、不编造热度、一场 3-5 条封顶、不蹭涉政八卦"。配套「运营」页新增**每日选题采集**开关（09:30）与桥 `POST /promotion/review {"kind":"dailyTopics"}`（幂等安排/撤销，与每日采集/每周复盘同一单一定义）——定时任务触发时按同一剧本跑。桥的 `/promotion/state` 帖子 JSON 顺带补出 `body`（选题的切入角度与来源链接在正文里，集成与断言要读它）。定点探针 8/8 ALL PASS：readURL 实读热榜、两条 idea 入库、**goalID（领域）与来源链接带齐**、任务一键安排与撤销；E2E MUSCLE18 已进套件。






## [v0.7.17] - 2026-10-16
### Changed

- **心跳巡检与收件箱聚合归一（v28）**：心跳巡检的"末次以来信号"改为复用收件箱的同一份构建逻辑（`AgentInbox.build(since:)`）——此前两处各写了一套同样状态的收集（监视变化/任务失败/被打断回合/待回复会话），口径迟早漂移；归一并顺带给心跳补上"待回复互动"信号、明确跳过被扣通知（它们本来就会合流成摘要，不该再触发心跳提醒）。`since` 模式（监视/任务/互动按时刻过滤）进 tests/run.sh。另补「工作区」面板离屏快照（`/panel/snapshot?name=workspaces`）——「已归档会话」区块已目视验收（时间/标签数/代表 URL/恢复/删除，三语正确）。

### Fixed

- **活动窗口解析加可见性回退**：`activeTabManager` 在活动窗口已关闭/不可见时回退到任一可见窗口——此前桥端点与工具解析会拿到死窗口的（空）标签列表（实测：关掉活动窗口后 /state 显示空标签、外部清理扫不到真窗口里的标签）。另修正两处陈旧注记（savePage 早已接线：File 菜单 + ⌘S；AGENTS 同步）。
- **"后台应用里智能体点击静默失效"（v25 根因修复，真 bug）**：应用不在前台时，AppKit 会把落在非 key 窗口上的鼠标事件当"激活点击"消费掉——`SyntheticInput` 用 `NSApp.sendEvent` 投递的真实事件因此整批消失：实测同一条 [拖拽 + 文字点按 shadow 按钮 + 点下载链接] 用例，前台 4/4 全过、后台 4/4 全败；这既是 execution E2E 那簇"抖动项"（拖拽序列/影子按钮/下载确认）反复红的真根因，也意味着**定时任务/后台回合里智能体替人点的每一个按钮在用户正用别的应用时都白点**。修法：`BrowserWKWebView` 覆写 `acceptsFirstMouse → true`——浏览器惯例（非活动窗口的首次点击既激活也投递），点击照常送达且不抢焦点、不激活应用；修复后同一探针后台 4/4 全过，execution E2E 连续两轮 76 项 ALL PASS（此前该簇按约一半概率红）。
- **窗口生命周期的两处"后台静默失效"（v26 跨窗口测试照出）**：① **新窗口开不出来**：`newWindow` 工具走 CommandBus 的 key-window 守卫命令，应用在后台时（keyWindow 为空）命令被所有窗口丢掉——实测后台 3/3 失败（先 activate 也来不及）；改为**按会话点名的 NotificationCenter 广播**（只让该会话所在窗口调 openWindow），后台 3/3 成功。② **关窗后投递目标仍指向死窗口**：窗口关闭时没有人把 `deliveryTarget` 转走，后续回合的智能体工具全跑在一扇不可见的死窗口上（点击/导航/取页面全部静默失效，测试里表现为"整批交互都没反应"）；现在关窗即转交给仍在世的最近注册会话（一个都没有则清空，桥/工具如实报"无活会话"）。另收紧 `activeTabManager` 的可见性回退（活动 manager 连选中标签都没有时也回退，避免解析到已关窗口的空标签列表）。
- **后台窗口的两处"够不着"（v27 实证修复）**：① **关不掉后台窗口**：`closeWindow` 靠 `webView.window` 找宿主，而挂起的后台标签没有挂到窗口上的 webview（原生新标签页同理）——工具只能回"就关不掉"；改走**按会话点名的通知**（与 newWindow 同路径），ContentView 持有窗口引用、不受挂起影响（实测前台/后台都能关）。② **不带 URL 的新窗口焦点不落地**：`newWindow {}` 的新窗展示原生新标签页（无 webview），焦点步进永远拿不到宿主 → 工具回"created but couldn't be focused"；改用 **AppKit 窗口差集**找新窗并 makeKey。另修桥 `windowVisible` 的假阴性（只查选中标签 → 挂起标签没有 webview 就误报不可见；改为扫全部标签，任何人挂到可见窗口即算活）。




### Added

- **历史定向清理与标签组改名（v23，替人干活补件）**：新增 `deleteHistory` 工具——按域名（含子域）和/或时间窗（`before`/`after`，"yyyy-MM-dd" / "yyyy-MM-dd HH:mm"）删除历史，**必须带至少一个条件**（清空仍是 clearHistory 的活，防手滑清库）；删除走既有 Store 路径，同步墓碑照常生效。新增 `renameTabGroup` 工具（按组名改名）。桥补 `GET /tab-groups` 与 `POST /tab-groups/delete`（测试清理与外部驱动）。E2E 新增 MUSCLE9（只碰 fixture 标签与 127.0.0.1 记录：入组→改名→复查→按域清历史→复查已清）——顺带把测试期间的本地 fixture 记录从历史里清干净。execution 套件 71 项。
- **分屏与组折叠进工具面（v24）**：新增 `splitView`（把指定标签放到右栏与当前标签并排——对比两页的硬需求；缺省取相邻标签）与 `unsplitView`（解除分屏，右栏标签留作普通标签）；新增 `collapseTabGroup`（按组名折叠/展开，`collapsed` 可显式指定）。桥 `/tab-groups` 返回补 `collapsed` 字段。E2E 新增 MUSCLE10：进入分屏→折叠组→复查（桥 `/split` + `/tab-groups` 双复核）→解除分屏，76 项。
- **收件箱（v26，Agent 窗口新目的地「收件箱」）**：把「等你处理」与「智能体替你盯着的变化」收成一张清单——待处理项（被打断的回合 / 48h 内待回复的会话 / 待回复互动 / 被免打扰扣下的通知，可一键补推）与变化信号（页面监视命中带 AI 分析摘要 / 失败的定时任务），行内动作直达（回到会话 / 运营台账 / 任务页）。数据经 `AgentInboxCollector` 从各 store 收集、`AgentInbox.build`（纯函数，进 tests/run.sh 12 项）分节；同一份构建逻辑同时供 Agent 窗口页、桥 `GET /inbox` 与离屏快照（`/panel/snapshot?name=inbox`）使用；侧栏带「等你处理」数角标。E2E 新增 MUSCLE11（手造待回复会话→/inbox 命中→删文件消失；强制免打扰→notify 被扣→补推→消失，策略原样复原）。
- **归档会话可找回（v27）**：「工作区」面板新增「已归档会话」区块——窗口关闭时会话移进归档（保留最近 5 个），现在能看到**每一条的时间、标签数与代表 URL**，一键恢复到当前窗口或删除（归档文件保留、非破坏；容量上限自然淘汰）。智能体侧补 `listArchivedSessions`（只读）/ `restoreArchivedSession`（恢复到本窗口，替换标签、描述已明示）两个工具——"我关掉的那扇窗还能找回吗"现在 Agent 也能答；桥补 `GET /session-archives` 与 restore/delete 端点（文件名收口校验：只收归档目录里的纯文件名 + `archived-` 前缀 + 无路径分隔/穿越）。元数据解析是纯逻辑（`SessionArchive`，harness 786 项）。E2E 新增 MUSCLE12（手造归档→桥列表→在新窗口恢复→复核标记 URL→关窗）。





## [v0.7.16] - 2026-10-15
### Changed

- **操作惯例补条（实测沉淀）**：重站首访的风控局域页可能"完成但 body 近乎为空"或卡在中途解析（掘金实测：complete/3 节点 或 loading 卡住，刷新一次即完整渲染）——惯例层新增"先重载一次再判定页面坏了"；掘金此项在新旧两个构建上表现一致，确认非回归。

### Fixed

- **模型服务更新语义**（E2E 踩出）：`POST /ai/profiles` 更新分支改为与文档一致的"字段可选、空值保持原值"——此前 endpoint 必填（只传 model 的调用被 400）、且 model 会被缺省值**静默清空**。
- **`<a download>` 与附件下载失效**（execution-e2e 逼出的真 bug，波及所有站点的下载按钮）：导航策略没接 `shouldPerformDownload`（点了只会导航不下载）、`navigationAction:didBecome download:` 未实现（属性型下载拿不到 delegate 给 destination，WebKit 数毫秒内失败删档）、`Content-Disposition: attachment` 但 MIME 可展示的响应会被直接当页面打开——三处一并修复，统一走 WKDownload → DownloadStore 正常链路。
- **工具助手热补种（实机偶发自愈）**：极少数文档形态下隔离世界的 `__desire*` 注入会缺失，`getPageSnapshot` 等直接报 `Can't find variable`（实机观测一次，挂起恢复 / document.write 重置均不可复现，机制未钉死）——现在 `callAsync` 收口检测该 ReferenceError 后**就地重注入 dom-tools 并自动重试一次**，把罕见硬失败变成透明自愈（仍失败则按原错误返回并附标记，日志留痕）。
- **日历授权缺 entitlement（硬验证时 tccd 日志实证）**：Hardened Runtime 下 `kTCCServiceCalendar` 强制要求 `com.apple.security.personal-information.calendars`——缺失时 TCC **直接拒绝、连授权弹窗都不弹**（提醒事项无此要求，所以只坏日历）；已补进 entitlements（个人信息类属安全类别，开发签名可用；实测授权跨重建保留——TCC 按 Apple Development 证书身份认账）。
- **停止按钮对"挂死连接"无效**（用户实测报告：刷新变叉后点击无反应）：页面子资源卡在永不响应的连接上时（实测：某站 32 个 CDN 请求悬置十几分钟），WebKit 既不取消也不回调——`isLoading` 永远停在 true，叉点了"没反应"、图标也不翻回。现在工具栏叉与菜单「停止加载」（⌘.）统一走 `Tab.stopUserLoad()`：stopLoading + `window.stop()` 兜底 + **立即认领已停止态**（图标即翻回 ↻，挂死页可一键重载重试；旧加载若稍后真收尾，回调再置一次也无害）。已在"永不响应"实况（含用户当场卡住的标签）上双向验证；`/state` 顺带补了 `loading` 字段供桥观察。
- **关窗僵尸与 macOS 窗口级还原（跨窗口测试照出的存量问题）**：窗口关闭后 TabManager 不摘除 → 退出时它照样把已关窗口的会话写回 session-index → 下次启动多还一扇窗、还会挤掉真实会话的"最近"位（实测：幽灵窗口两轮复活）。修法：`willClose` 时从协调器摘除（摘除时记下"最后关闭会话"，关掉最后一扇窗再退出仍照常恢复）+ 关掉 macOS 的窗口级还原（应用自带会话恢复，这份重复的窗口集只会制造幽灵窗）。
- **DiskStore 乱序竞态（同一键上先删后写会被抹成删除）**：写者的 stage 由 detached 任务投递，到达顺序无保证——旧代的 remove 后到时会覆盖新代的 write。实测后果：退出路径的 session-index 被删、下次启动会话恢复全丢。修法：写者按代数拒收任何比当前 pending 更旧的操作；退出路径不再"先删索引再写索引"。回归用例（旧代删除不覆盖新代写入/新代删除生效/新代写入胜出）进 `tests/run.sh`。
- **`newWindow` 在后台应用下被静默丢弃**：命令走 CommandBus，其消费守卫要求 `hostingWindow === NSApp.keyWindow`，应用不在前台时 keyWindow 为空 → 命令被所有窗口丢掉（后台跑 E2E 稳定复现）。修法：工具先激活应用、稍候再发命令，开窗后再显式 `makeKeyAndOrderFront`，并等到新窗口的 TabManager 注册完成才返回。






### Added

- **执行肌肉增强（替人干活的基本功）**：① 鼠标操作补全——`click` 支持**右键**（上下文菜单，再按文案点菜单项）与**双击**，新增 `drag` 工具（按下→插值移动→抬起的真实事件链：滑块、排序列表、画布编辑器可用；原生 HTML5 drag-and-drop 无法合成，工具描述已如实注明并给替代路径）；② 新增 `editFile`——精确子串替换（唯一命中才动手，多命中报数拒绝，FileEdit 纯逻辑进单测），文件手术不再靠全文重写；③ 新增 `readPdf`（PDFKit 取文本层，合同/报告直接读）与 `ocrImage`（Apple Vision 端上 OCR，中英混排，截图的图表数字/收据金额都能认）。四件工具已在真机以完整回合 E2E 验证（假端点驱动：页面真实收到右键/双击/拖拽事件、文件实际落盘、OCR 认出中文与数字、PDF 取文）。
- **表单与操作惯例补全**：新增 `setChecked` 工具——checkbox/radio/switch **幂等**勾选（只在与目标不符时点击、并读回状态，杜绝盲点未知选择框），getPageSnapshot 同步为每个选择框带出 `checked` 态；系统提示词新增**代码统管的 <conventions> 操作惯例层**（右键菜单两步走、拖拽与 HTML5 DnD 边界、文件编辑先读后改、媒体阅读用 readPdf/ocrImage、表单控件分工、跳转后先等页面——对所有用户生效，不依赖个人提示词）；内置运营技能补执行套路；`tests/execution-e2e.py` 入库（本地专属：假端点 + **临时档案**驱动完整回合，13 项断言，跑完删临时档案、回切原档案）。
- **取数与存档二件**：新增 `httpRequest` 工具——直连 HTTP(S) API（汇率/天气/搜索/Webhook/JSON 下载），返回状态码 + 类型 + 正文（封顶截断），网络请求按访问等级走常规审批；新增 `exportPageAsPDF`——整页存 PDF（含文本层，非截图），发票/回执/报表一键存档，缺省落到下载目录并按页面标题命名，配 `readPdf` 可直接读回。运营每日采集提示词补「报表只有 PDF/截图时用 readPdf / ocrImage 实读数字」；`tests/execution-e2e.py` 扩到 16 项断言（本地靶服务验 httpRequest、导出→读回验证 PDF 文本层）。
- **通用工具深穿透（开放 Shadow DOM + 同源 iframe）**：整条链路一致打通——元素解析（ref/text/selector 三路）、click / fill / setChecked / select / hover / drag 的定位、getPageSnapshot、getFormFields、waitForText 全部**递归穿透**开放 Shadow DOM 与同源 iframe（组件库 / 企业后台站点不再"看不见控件"）；`setChecked` 按文案命中 `<label>` 时自动向内找 checkbox/radio；快照为无文案的复选框回退最近 label 文本。`tests/execution-e2e.py` 借 fixture 影子组件扩到 **21 项断言**（文案定位 / 勾选 / 填空 / 等文案 / 快照五路穿透全验）。
- **干活补件五连**：`waitForSelector`（深穿透等元素出现，动态渲染表单先等再动手）；`waitForDownload`（"下载并确认"原语——轮询到终态，回文件名/大小/落盘路径）；`notify`（向用户推系统通知，走通知分级：紧急直推、例行过免打扰与每日预算、溢出合并摘要）；`readPageStorage`（站点存储盘点：默认只列键名+长度，看单个值需显式传 key，httpOnly 不可见已注明）；`copyImageToClipboard`（图片文件进剪贴板）。execution-e2e 扩到 27 项断言（fixture 改 HTTP 同源伺服，含真实下载闭环）。
- **接收与归档两件**：`readClipboard` 支持**图片**剪贴板——用户复制了截图/图表说「剪贴板里的这张图」时，存成 PNG 并回路径（配 ocrImage 直接读，或交给发布流程）；新增 `exportPageAsWebArchive`——整页 `.webarchive`（DOM + 子资源，文本可选中、图片保留、可再导入 WebKit 系浏览器），保真归档发票/回执/证据页，比 PDF 更适合"存档后还要再看"。DPP 规范补口径注记：通用工具默认深穿透、声明式提取坚持 `>>>` 显式语义，两者刻意并存勿互相"对齐"。execution-e2e 扩到 **30 项断言**（剪贴板图片落盘、webarchive 落盘并可解析回页面标题）。
- **阅读列表离线缓存**：条目可缓存**离线副本**（整页 .webarchive）——页面开着就复用该标签抓取（含登录态），没开则后台加载；面板行内徽标 + 右键「缓存离线 / 打开离线副本 / 移除缓存」；新工具 `cachePageForOffline` 与 `listReadingList`（列表带缓存态与路径，离线打开即 `navigate file://<path>`）；桥 `POST /reading-list/cache`；删除条目 / 清空列表联动清理缓存文件；缓存字段随条目同步但文件是机器本地——别的设备上按"未缓存"处理。execution-e2e 扩到 **35 项断言**（离屏抓取链 + 归档可解析 + 删除联动，并修掉测试标签清理的索引漂移漏洞）。
- **navigate 首载自愈（实测沉淀转代码）**：重站风控局域页会"加载完成但近乎空文档"（掘金实测：complete + 3 节点、标题却正常）——navigate 现在做**首载健康判定**（HTML 且文字 <20 且元素 <60；纯逻辑 `PageLoadHealth` 进单测），疑似即**自动重载一次**并把结果如实写回包：成功注"已自动重载一次，页面已正常"，仍空则明说"疑似风控、可稍后重试或请用户过验证"；非 HTML 端点（JSON/图片/纯文本）不误判。execution-e2e 以两态 fixture（首次空壳、重载后完整）端到端验证，扩到 **37 项断言**。
- **OS 级协作（提醒事项 / 日历）**：Agent 新增 `addReminder` / `listReminders` / `addCalendarEvent` 三个工具——「帮我记个提醒」「下午三点开会加进日历」直接落到系统 App（提醒可带闹钟与列表、日历可带时长/地点/备注/日历名）；授权按既定纪律**懒请求 + 30 秒超时**（"弹窗永不渲染"的已知形态不会拖死回合，超时如实提示"点了允许再重试"）；日期只收**绝对时间**（三种写法，纯逻辑进单测——相对说法由模型先换算，端上不做自然语言解析以免口径漂移）；桥新增只读 `GET /system/integrations` 查授权状态（不弹窗）。execution-e2e 以"参数校验先于授权"的路径验证工具链，扩到 **39 项断言**。
- **OS 协作闭环**：新增 `listCalendarEvents`（「我明天有什么安排」——时间窗内事件按时间升序列出，含日历名与地点；`from`/`to` 收绝对时间，默认今天起 7 天）与 `completeReminder`（「带伞那条标完成」——按标题匹配未完成提醒，**多条命中不猜**、列候选让模型问用户；完成后即从 open 列表消失）；周复盘提示词补一句「可**提议**把下周关键节点排进系统提醒/日历（用户点头再落，别擅自）」。execution-e2e 新增真机读写闭环用例（已授权路径：建提醒 → 完成 → 读回不再出现 + 日历读取核对），共 **43 项断言**；顺手把一条过期断言改成状态无关判据（用户真机授权后 notDetermined 判据失效）。
- **PDF 整理硬活**：新增 `mergePDFs`（多个 PDF 依序合并——**结构级操作**，文本层原样保留、不栅格化；产物缺省 Downloads/merged.pdf，重名自动加 -1/-2 后缀）与 `splitPDF`（抽页：`pages` 支持 `3-5,8` 式页号串，1 基、区间闭合、越界报错并附总页数）——「把这三份合同并成一份」「把第 2 页单独发我」直接办。页号解析为纯逻辑进单测（全角标点容忍 / 倒序拒绝 / 升序去重）；execution-e2e 新增 PDF 工具链用例（两源合并后核对双源文本层、抽页产物精确命中目标页），共 **47 项断言**。
- **菜单栏快速入口**（v19）：不打开浏览器窗口就能给 Agent 下指令——菜单栏 ✦ 图标点开一个小浮窗（问一句、回车发送，答案落在当前会话里），「打开 Agent 面板」一键把目标窗口拉前台亮出面板。发送走既定投递口径（定时任务/桥同一目标，多窗口下按"持有会话的窗口"收敛），设置 › 通用 新增「菜单栏」区块可随时关闭（默认开）。宿主是 NSStatusItem + NSPopover：实测 SwiftUI `MenuBarExtra` 的 `isInserted:` 动态绑定（@AppStorage 与 @Published 均如此）会让本应用启动进入无限图更新循环（主线程 100%、主菜单反复重建、桥无响应；二分验证后弃用），NSStatusItem 不参与 SwiftUI 场景图且弹窗能代码收起（打开面板前先收弹窗，key window 归还浏览器窗口）。全链路已实测：AX 点开菜单项 → 键盘注入输入+回车 → 会话收到消息并完成回合 → AX 点「打开 Agent 面板」→ 面板亮出；设置开关 ON/OFF 往返（图标即时增删 + 落盘）通过。
- **文档与表格读取（v20，替人干活再补两块）**：Agent 的阅读面从 PDF/图片扩到办公文档——新增 `readDocument`（Word `.docx`/旧版 `.doc`、`.rtf`、`.odt`、`.html` 富文本转纯文本，走系统 `textutil`，不引第三方解析器）与 `readSpreadsheet`（`.xlsx` 直接解析 zip+XML 取**缓存值**、`.csv`/`.tsv` 分隔符嗅探，输出 Markdown 表；1 基 sheet 索引选工作表、行列上限截断标注）。口径显式写进工具返回：公式取上次保存结果、日期可能是 Excel 序列号；`.xls`/`.numbers` 不支持并提示另存。风险分级归 `readonly`（本地解析不写任何状态），惯例层补「读文档用哪把工具」分工；纯逻辑（CSV 解析/RFC4180 引号转义、单元格引用、sharedStrings 注音丢弃、行组装补位、Markdown 转义）进 `tests/run.sh`（+32 项）；E2E 新增 MUSCLE6（docx/xlsx/csv 真实读通 + 错类型走 `Error:` 约定并指对工具），execution 套件 51 项全过。开发中实测挖出 Swift 字素簇坑：`"\\r\\n"` 是**单个 Character**，逐字符匹配换行分支永远不命中——CRLF 表格会被当成"一行一个字段"，解析入口必须先归一化换行。
- **标签治理四件套（v21）**：Agent 现在能真正打理标签栏——新增 `pinTab`（固定/取消，固定标签显示在最前、免自动挂起）、`muteTab`（静音/取消，劫持式静音挡站点自己的取消脚本）、`moveTab`（移位：`to` = 移动后应落的下标，内部按 onMove 插入位语义平移，不会差一位）、`setZoom`（直接设页面缩放 25-500%，只读分级与 zoomIn/Out 同类）。`listTabs` 输出补状态标记 `[pinned,muted,incognito,zoom N%]`——Agent 自己就能核对自己刚做的改动。E2E 新增 MUSCLE7（钉住自己开的 fixture 标签：pin→mute→zoom→move→复查标记与位次，只碰自己的标签）；execution 套件 57 项 ALL PASS。
- **窗口与工作区工具化（v22）**：Agent 现在能管窗口和整窗快照——`newWindow`（开新窗口可带 URL，开好自动到前台并取得焦点）、`openIncognitoTab`（隐私标签，不进历史）、`closeWindow`（关掉本会话所在窗口，描述里明示会带走全部标签）、工作区四件套 `saveWorkspace` / `listWorkspaces` / `restoreWorkspace`（替换当前窗口标签，与工作区面板 Restore 同语义、返回文案明示）/ `deleteWorkspace`（沿用同名覆盖）。桥补 `GET /workspaces` 与 `POST /workspaces/delete` 供外部驱动与测试清理。
















## [v0.7.15] - 2026-10-14
### Added

- **Intel（x86_64）构建随版发布**：release 流程交叉编译 Intel 包，与 arm64 包同传 Release（SHASUMS256.txt 覆盖两种包）；Intel 构建走同一零警告闸门，verify 阶段核对二进制架构、装 Rosetta 的机器顺带启动冒烟；安装说明与产品页补 Intel 下载说明（交叉编译产物，未经真机验证）。
- **自推广能力**：Agent 按既定目标替 Desire 起草并发布推广内容——推广工作台（目标 / 草稿 / 已发 / 数据回收）三入口同源：Agent 窗口侧栏「推广」页、`/promote` 斜杠命令、桥 `/promotion/*`；配套 `promotionBrief` / `promotionSave` / `promotionMetrics` 三个工具与内置 `promotion` 技能：事实只取 CHANGELOG / 仓库 / 产品页（不虚构数据），发布前必须用户确认（照走审批链），发布后回访帖子页把浏览 / 点赞 / 评论回填工作台。
- **运营专项（自媒体 / 电商 / 推广）**：运营工作台从「自推广」扩为三领域共用——目标与经验带领域标签，新增**账号台账**（多平台账号 + 粉丝/曝光快照与增长）与**运营经验清单**（复盘沉淀、注入下次起草、精确去重）；`promotionGoal` / `promotionAccountSave` / `promotionAccountMetrics` / `promotionLesson` 四个新工具，配套 `media-operations` / `ecommerce-operations` 内置技能（发布仍须用户确认、电商改价一律先建议后执行）。
- **持续学习闭环**：帖子指标改为**快照序列**（每次回访追加一条，浏览增长可比，面板与摘要显示 +N）；定时任务支持**每周**复发，面板与桥一键「安排每周复盘」——采集账号与帖子数据 → 对比增长 → 用 `promotionLesson` 沉淀可复用结论 → 出下周计划。
- **运营流水线深化**：帖子三态流水线 选题 idea → 草稿 draft → 发布 published——`promotionSave` 支持按 `id` 更新（选题立项为草稿、改排期、补 URL），`plannedFor` 排期，选题只存标题+平台；运营页新增**选题库**段与「自动化」双开关（每日 21:00 采集数据、周一 10:00 复盘，定向定时任务）；新增 `promotionReport` 周报（目标进度/账号增长/本周表现/选题草稿/新增经验，工具 + 桥 + 面板「复制周报」同源）与 `promotionPostRemove` 工具。
- **运营指挥台**：面板行内动作直通智能体——选题「让智能体起草」、草稿「按流程发布」（先过目确认）、已发「刷新数据」，点按即切回对话派活；周报新增**平台表现**（按平均浏览分组的已发统计与最佳帖）与**发布时机**（周几发布表现最好，样本不足自动不给结论）两段，周复盘提示词补目标归档提醒。
- **互动台账**：评论/私信/提及/评价的最小收件箱——智能体巡检时用 `promotionInteractions` 批量登记（URL 或 平台+帖子+作者+正文 自动去重），「待回复」在前；面板每条可「让智能体回复」（拟稿→你过目→回复→`promotionInteractionReply` 闭环）或标忽略；摘要（promotionBrief）、周报（新增「互动」段：本周新增/已回复/待处理）与每日采集/每周复盘提示词全接线——回复永远先过你的眼。
- **发布把关与排期闭环**：新增 `promotionPreflight` 预检工具——标题长度 / 占位符 / 过度承诺词 / 正文版本号与应用版本一致性 / 裸帖无链接 / 与已发帖标题撞车，只报可核验问题、不猜平台细则，promotion 技能要求发布前必过预检；摘要与周报新增「已到排期」提醒（`plannedFor` 到点的草稿主动冒头，每日采集任务会提醒用户推进）；面板账号与帖子行新增快照**迷你趋势线**（粉丝/浏览曲线随采集自动生长）。









## [v0.7.14] - 2026-10-14
### Changed

- **集中搜索面板空查询默认态**（0.7.14 验收口径补全）：面板打开即列出打开标签（与 "Open Tabs" 分组同款行）——不用先想关键词就有可点结果；输入关键词后切换到四源过滤结果。

### Fixed

- **FindBar 修复**（0.7.14 跨标签查找批）：popover 行点击的闭包引用改为不可变捕获（此前 @State 闭包内引用外层可变状态，行为不可靠）；FindBar 的 onScanOtherTabs/otherTabMatches 等新参数全部带默认值——嵌入式精简形态不受影响。

### Added

- **集中搜索（Search Everywhere，⌘⇧F）**：统一搜索面板跨**打开标签/历史/书签/阅读列表**四源同搜——分组展示、即输即滤（120ms 去抖）、每源 20 条上限；回车直达（打开标签 → switchTab，其余 → 新标签打开）。Tabs 菜单新增入口（⌘⇧F，可在快捷键设置改）；桥端点 GET /search/everything?q= 同一查询（四源结构化断言）。查询纯逻辑（SearchEverywhere）进单测 harness（跨源命中/空查询/每源上限/大小写不敏感）。
- **跨标签查找**（0.7.14 查找增强）：Find bar 新增「在其他标签中查找」按钮——扫描其他标签页的匹配计数（TreeWalker 文本统计，无副作用），popover 列出（标签名+计数，按计数排序），点击跳到该标签并执行查找。多窗口的标签也在扫描范围（TabSessionCoordinator liveManagers）。
- **DPP forms profile 字段语义标注**（评审遗留）：data-dpp-field-type 属性透传为 FieldSpec.type（L1 属性标注路径）——站点可标注 email/tel/date 等语义类型，智能体填表时可区分处理。
- **适配包存活度核对端点**（POST /dpp/adapters/verify，设计评审 #8 的核对面）：对每个启用的适配包找当前打开的匹配标签页，逐视图跑真实 querySelector 计数——报告 alive/rotten/no matching tab open 与各视图元素数（-1 = 选择器抛错）。站点改版导致的"包腐烂"从此一键发现，不再静默失效。
- **集中搜索增强**：① **键盘导航**——↑↓ 在结果间移动选中（强调色高亮），回车打开选中行（无选中 = 第一行）；② **高亮匹配片段**——结果标题中命中段以强调色+粗体渲染（AttributedString，大小写不敏感）；③ **Agent 会话第五源**——对话标题/消息文本命中即列出（"Chat" 徽标），点击载入该会话并打开 Agent 面板；空查询默认态同步列出。原有鼠标点击/回车开首行行为不变。





## [v0.7.13] - 2026-10-14
### Added

- **鼠标手势 + 超级拖拽**（默认关，设置页 › 通用可开）：右键拖动画轨迹执行动作（左=后退/右=前进/上下滑动=关标签与新建/左右=刷新，原地点击仍是右键菜单）；拖链接到页面空白 = 新后台标签打开（super-drag.js 上报链接，mouseUp 判定拖动距离，点击行为不受影响）。
- **地址栏引擎关键字**（自定义引擎可设关键字）：`gh rust` → 该引擎搜 rust；关键字在设置页添加自定义引擎时填写（可选），支持 %s/{searchTerms} 模板占位。
- **窗口级工作区**（Backlog 提前，0.7.13）：工具栏更多菜单新增「Workspaces」——当前窗口全部标签一键存为命名快照（含选中标签/档案归属），任意时刻一键恢复到当前窗口（选中标签急切恢复、其余挂起，与既有会话恢复同路径）；同名覆盖=更新，删除即清；WorkspaceStore 持久化 DiskStore。
- **DPP 运维收尾**（设计评审 #6/#8/#9 落地）：① **规范与实现状态拆分**（#9）——实现进度/E2E 表移入 docs/DPP-IMPLEMENTATION-STATUS.md（维护者文档），DPP-PROTOCOL.md 保持 normative（章节重排 §8 已知限制/§9 自检，spec.html 同步），§10 段替换为仓库链接；② **per-host context 注入开关**（#6）——DPPConfigStore.contextDisabledHosts + /dpp/context-toggle 桥端点，关闭后 page_context 的站点语义上下文（persona/rules）不再进 system 层（模型只看 views/actions）；③ **适配包陈旧提示**（#8 展示面）——installedAt 随包落盘，设置页超 90 天未核对显示"站点改版可能失效"标注。




## [v0.7.12] - 2026-10-12
### Changed

- **DPP 适配生成先澄清需求**（用户反馈：有些网站很大，不是全部都要适配）：create-dpp-adapter 内置技能与 saveDPPAdapter 工具描述重写——Agent 收到适配请求时**先探查页面的可适配能力清单（A 阅读/B 评论/C 点赞…）让用户勾选**，范围（全站 vs 特定页面类型）也由用户定（大站点建议按页面类型拆多包，独立启停）；确认后才生成，views 只含用户要的功能。
- **YouTube 拦截转向社区规则订阅（自研播放器对抗撤退）**：自研 JS 状态机（倍速夹回对抗/媒体终结/video_id 保险丝）在与 YouTube 播放器状态机的对抗中来回摆动（三轮：加速失效→正片被快进→广告连播），判定为结构性陷阱——**对抗升级不可维护**。改为：预置订阅 uBlock Origin 团队的 quick-fixes 清单（251 条编译通过，社区持续维护 YouTube 对抗规则，网络层无感拦截）+ 保留 CSS 隐藏 + 移除自研 JS 状态机与反检测脚本的反噬部分（反检测脚本本身保留——它不参与播放器对抗）。设置页过滤列表新增「uBlock Quick-Fixes」开关（默认开，可关）。


### Added

- **DPP 设计评审 P2 生态三件**：① pageExtract **显式截断契约**——超 hardCap 时返回 JSON 内嵌 truncated:true / moreAvailable / totalBeforeCap（模型机读后可决定是否继续取，不再靠正文尾注猜）；② pageAction 成功回执带**事后快照**（主视图前 3 条随回执返回，Agent 一回合内自验证省一轮 pageExtract）；③ 适配包**存活度机制**——抽取/动作失败计数（成功清零），3 次连续失败亮"疑似失效"、8 次自动禁用（用户可重启用），桥 /dpp/adapters 列表透出 health/sourceURL/installedAt。
- **Agent 自助生成 DPP 适配包**（saveDPPAdapter 工具）：用户对不支持 DPP 的站点说"帮我做个适配"即可——Agent 用 executeJS 探查页面 DOM、验证选择器、调本工具生成 adapter-1 JSON 落盘（hosts/pathPrefixes/views/signals/actions 全字段；name/hosts 校验 + views 结构校验，选择器错误当场报错）。包立即可用（同站点名覆盖=更新），persist/outbound 动作照走审批链；DPPAdapterAuthoring 纯逻辑（校验/渲染/包名推导）进单测 harness（622 项全过）。真链路 E2E：Agent 在豆瓣页自主探查 DOM → 生成 douban-movie-test 包 → 落盘并在桥列表可见。
- **YouTube 广告网络层拦截**（用户反馈"要无感拦截而不是快进"）：内置 Ads 规则新增 6 条请求级阻断——get_video_ads、youtubei log_event*adformat、googlevideo videogoodput、youtubei player*adformat、stats/qoe*adformat、error_204*adformat（中插广告的拉取/上报请求在到达播放器前被 WebKit 切断）。全部经 /filters/probe 编译验证通过；播放器内 DOM 对抗（v4 媒体终结）降级为最后防线——网络层拦掉大部分后 DOM 层很少触发。
- **YouTube pre-roll（片头广告）无感去除**：移植 uBlock Origin 的 json-prune 机制——documentStart 注入 JSON.parse hook，把 player 响应（youtubei/v1/player）中的广告容器字段（adPlacements/playerAds/adSlots）在页面解析前剪掉。pre-roll 广告数据内嵌在 player 响应 JSON 里（非独立请求，网络层拦不掉），此机制与 uBlock 系插件去除 pre-roll 完全同源。实测 playerResponse 已无广告字段、播放器直接从正片开始。




### Fixed

- **DPP 设计评审落地**（docs/DPP-DESIGN-REVIEW-2026-10-11.md 的 P0/P1 批）：① 静态步骏述算风险下限——run 步骤语义（navigate/submit 类 click/Enter/mcp/upload）无论页面声明什么都强制升档（autoEdit 静默执行未标注 outbound 动作的绕过面封死）；② DPP 动作授权键加 frame host 维度——跨源 iframe 声明的动作授权按声明来源 frame 隔离，同名页面动作互不影响（与审批卡展示一致）；③ 适配包 URL 安装 https-only（http 拒收，与注释对齐）+ sourceURL/installedAt 随包落盘（供应链审计）；④ events 对象形态的 warning 诚实化（debounce/on 未实现，固定 3s——别让站点以为声明生效）；⑤ 三处死代码/文档修复（merged 恒真条件拆成 mergingFrames 独立函数、isBridgeSafeLocal 的 effects=="danger" 死分支、规范 chat profile 示例的重复 run 键）。单测 602→614（floor 矩阵 + bridgeSafe 四态）。
- **merged 合并不再丢适配包来源戳**：DesireProtocol.merged 返回值的 warnings 此前只取页面侧——适配包以 site 参数参与合并时，"adapter: <名>" 戳整条丢失（DevTools 徽标与 page_context 的 via community adapter 标注双双失效——本轮审查冒烟时实测发现）。修 = warnings 取并集。
- **YouTube 广告对抗 v3：修"广告跳过了但正片被 16× 播完"**——v2 守卫的失效模式：广告结束瞬间 YouTube 恢复正片的顺序是先 ratechange（1×）→ 后摘 .ad-showing class，守卫在 ratechange/rAF 里同步查 adShowing() 仍是 true，把刚切回的正片压回 16× 高速播完。v3 三重防线：压 16× 只在"我们已亲手设过 16×"（speededByUs）的会话内生效；还原走双重确认（class 摘除后连续 2 tick 无广告才把倍速还给用户，单帧 class 抖动不再吞正片）；正片保险丝（有 video_id 的真实内容速率 >4× 立即降回 1×——宁可放跑一个广告也不能毁掉正片）。桥实测：正片 1× 正常播放、广告逻辑不变。
- **YouTube 拦截"效果更差"修复**（外部加固批引入的两处退化）：① Skip 点击一次性去重——连播广告的第二支不再点（同选择器按钮被去重跳过，整段广告播满）；改按 1.5s 时间限速，连播每支都能点；② 媒体还原加了 hasRealVideo 门槛——媒体摘除态下 video_id 仍是播放器状态恒为 true，正片 src 永不写回（黑屏）。还原条件只看"src 空+有保存值"。保留加固批的合理改进：stableAd 迟滞判定、MutationObserver 子树范围扫描、rAF 永久循环改 300ms tick、媒体还原 hasRealVideo 防误还原正片的反向场景（还原后正片被覆盖回广告 src）由"src 空才写回"本身保证。
- **DiskStore.flushSync 的 QoS 倒挂修复**（Xcode 运行时警告：UI 线程以 User-interactive QoS 等待 Default QoS 后台任务）：flushSync 的信号量等待发生在主线程（终止路径），而它等待的 detached 任务未设优先级（Default）——高优等低优。detached 任务显式提为 userInitiated（终止路径的落盘本就是用户发起的最高优）。






## [v0.7.11] - 2026-10-12
### Changed

- **请求准备移出 MainActor**（GPT 多窗口批 Task 9 落地）：buildRequestMessages 的四步纯转换（块压缩/未配对 tool_calls 修复/超长工具结果摘要/巨型消息封顶——对大会话每轮各一次全量扫描）改为 MainActor 抓快照 + Task.detached 后台转换 + 回合所有权守卫（陈旧准备绝不覆盖当前状态），system 分层注入留在 MainActor 拼装。AgentMessage/ContextCompaction 提 nonisolated、Log.agent 提 nonisolated。流式与长会话行为不变（转换纯函数、单测 602 全过）。

### Fixed

- **导航排查：后退/前进按钮状态在 SPA 站点失效**——canGoBack/canGoForward 只在 didFinish 更新，而 pjax 站点（掘金等）的路由切换是 pushState（不触发 didFinish）：首页点进文章后后退按钮一直灰着，与长按菜单里的实时历史栈自相矛盾。改为 KVO 实时同步（ WKBackForwardList 变化瞬间更新按钮态）。桥实测：普通导航往返 ✓、纯 pushState 往返 ✓；掘金文章页栈只有一条是其自身反爬 replaceState（决策序列干净，Safari 同现象），非浏览器缺陷。
- **性能：启动路径的 Keychain 读全部移出主线程**——取证（com.apple.runtime-issues 一小时 99 条）显示 Performance Diagnostics 反复报 "This method should not be called on the main thread"（SecItemCopyMatching 阻塞调用），突发紧贴每次启动（启动后 1-3 秒内 6-11 条）。两处根因：AgentPreferenceStore.init 对每个档案同步读（n 档案 = n 次阻塞调用）、SyncStore.init 的 master key/token 三读。改为 Task.detached 后台读、结果回主线程发布（hasAPIKey/hasKeyByProfile/hasSyncKey/authState 全是 @Published，首帧几十 ms 的未配置窗口由 UI 自刷新补上；真实消费点 runSyncCycle 在启动 3s 后，晚于回填）。实测档案 Key 状态与主密钥指纹回填均正常（auth 显示登出 = 真实无令牌态，非回归）。
- **多窗口重构的两个回归修复**：① **初始页/整个 chrome 黑屏**——WindowBrowsingContext 重构把 tabManager 从 StateObject 改成 ObservedObject 绑"每次 init 新建的 context"：SwiftUI 会多次 init ContentView（sessionID 恢复等），每次新建一个空 TabManager，渲染读最新空的、而会话恢复写在 StateObject 保留的第一个上——渲染与数据分裂成黑屏。修 = tabManager 改为从保留的 windowContext 派生的计算属性 + context 转发 manager 的 objectWillChange（观察链不断）。② **悬浮球卡在展开态拖不动**——球被改成 per-window 实例，但设置页/桥/独立 Agent 窗口仍写 shared 单例：isExpanded/enabled 状态分裂，桥收起 shared 后面板实例仍卡展开（展开态禁用拖动手势）。修 = 球回归全局单例（overlay 每窗口挂载但状态只有一份）。临时实例截图+geometry 复现取证，修复后初始页全渲染、球回正常收起态。
- **YouTube 中插广告"加速了但仍很久才播完"**：根因是播放器在广告段把 playbackRate 夹回 1×——原 300ms fastTick 设 16× 后立刻被压回，广告大部分时间仍是原速（16× 只有设下去的瞬间生效）。修 = 双保险对抗：video 元素 ratechange 事件守卫（播放器夹回的瞬间立即拉回 16×）+ ad-showing 期间的 rAF 紧循环持续压住；SPA 重建 video 元素时自动重挂守卫。静音/跳过按钮点击/seek 兜底逻辑不变。




### Added

- **DevTools DPP 面板适配来源徽标**：Declaration 段显示"Adapter: <包名>"强调色徽标（来自协议 warnings 的来源戳），"这份协议不是页面自己写的"一眼可见；Parse warnings 段同步过滤掉该来源戳（它是元信息不是警告）。
- **博客园适配包**（docs/dpp-adapters/cnblogs.json）：博文页正文精读/排噪（导航/侧栏/广告）+ 阅读数与元数据视图——文章本体（标题/作者/发布时间）站点自带 JSON-LD（BlogPosting）直接消费，适配包只做增量；真实页面 merge 日志/inspect/抽取三重验证（views=2：原生 article + 适配器 post，正文 5892 字符/阅读数命中）。坑：博客园文章 URL 形如 /<用户>/p/<id>，pathPrefixes 前缀过滤不适用——已放开为全站（views 的 item 选择器在非文章页自然落空）。
- **启动分段插桩细化**（性能轮）：AppState.init 装配链逐 store 拍点（BrowsingState/AgentState/SyncStore/RemoteControlStore/profile 恢复/startAutoSync）+ ContentView.init 计时——launch phase 日志从三拍黑盒变成全链细分，启动回归可直接从统一日志定位到段。本节数据结论：AppState 装配 18ms（Keychain 后台化后 SyncStore 不再是大头）、ContentView.init 3ms，首窗剩余构成 = SwiftUI Scene 装配 ~258ms + 首帧与首个 WKWebView 创建 ~152ms（WebKit XPC 平台固有）。
- **Hacker News 适配包**（docs/dpp-adapters/hackernews.json）：列表/单帖/评论树三视图（stories 用 tr.athing.submission 精确类名——详情页的评论行同为 tr.athing，裸类名会把首条评论误当"故事"；indent 像素 /40 即楼层，总结评论讨论串时按层级读），真实页面列表 30 行与 7 楼评论全命中；投票需登录未声明。适配目录现有五包。
- **Wikipedia 适配包**（docs/dpp-adapters/wikipedia.json）：条目页正文精读/排噪（导航/编辑按钮/navbox）+ infobox 与引用分区，全语言同构；条目元数据站点自带 JSON-LD（Article）直接消费。坑：适配包视图命名撞上 L0 隐式视图的同名（article）会被"页面声明优先"压住——改名 wiki 后双视图共存，教训（适配包的 views 别用 article/items 这类 L0 常用名）写进适配目录守则。
- **桥直驱 agent 工具链的两个端点**（适配包自测主通道）：`GET /page/extract?view=<名>` 与 `POST /page/dpp-action {"name","args"}`——与 agent 的 pageExtract/pageAction **同一实现**（BrowserToolProvider.execute，非模拟），多 tab 场景先 /switch-tab 对齐 deliveryTarget 的 selectedTab 再调；pageAction 经桥只建议 local 效果动作（persist/outbound 的授权语义仍由 agent 审批链承担）。用六个适配包完成矩阵自测：HN stories（顺带修 link 字段的 type:url——此前抽到的是标题文本）、wikipedia wiki、v2ex topic、cnblogs post、掘金 fill-article-title（DSL 执行+页面回读全通）。
- **Stack Overflow 适配包**（docs/dpp-adapters/stackoverflow.json）：问答页三视图——问题（票数/正文/提问时间）、答案列表（采纳答案带 acceptedHint，读时先报采纳项）、楼层旁小字评论；真实页面 30 个答案抽取全命中。适配目录现有七包。
- **page_context 透出适配来源**：协议来自第三方适配包时，Agent 的页面上下文 [DPP] 行会带 "(via community adapter: <包名>)"——声明精度与站点原生不同档，行动前多一分核对意识（与 DevTools 徽标同一数据源）。
- **Hacker News 适配包补声明式翻页**：stories 视图声明 pagination（More 链接 a.morelink）——pageExtract all=true 实测自动跟页（10 页全量），列表场景"把前 N 页都收集齐"一句话可达。
- **豆瓣电影适配包**（docs/dpp-adapters/douban-movie.json）：条目页双视图——subject（标题/年份/评分/评分人数/#info 块）+ comments（热门短评：作者/推荐档/短文/有用数，按有用数排序）；真实页面《肖申克的救赎》抽取全命中（评分 9.7、首条短评 26509 有用）。更多短评需登录翻页（context 里已向 Agent 说明）。
- **V2EX 首页适配包**（docs/dpp-adapters/v2ex-home.json）：话题列表视图（标题/节点/回复数/成员/元信息行，50 条全命中）——浏览热帖/总结当日讨论；详情读评论配 v2ex.json（两包按路径分工）。









## [v0.7.10] - 2026-10-11
### Added

- **DPP SDK 独立成 npm 包（packages/dpp-sdk）**：单一逻辑源 src/core.js（宿主桥可注入 env），build 拼出 UMD（浏览器 script 直引，挂 window.desire）与 ESM（bundler/`createDesireSDK`）两个产物并自动同步 website 部署源与 app bundle 副本（此前两份手写副本漂移）；node 冒烟 10 项（expose/emit/validate/profile 契约/UMD 沙箱求值）；package.json+README+发布脚本就绪，npm 账号到位后 `bash packages/dpp-sdk/publish.sh` 即发。
- **DPP 第三方适配包（外挂协议）**：站点不主动接入时由社区按 host 声明——声明式 JSON（与 SDK expose 同一协议格式，纯 JSON 零代码），动作照走既有审批链不引入新执行面；优先级=页面原生声明>适配器（站点接入后适配包自然失效，实测断言）；`DPPAdapterStore`（Application Support/Desire/DPPAdapters/*.json，逐包启停持久化、坏包报错不影响他包、protocol/protocolBody 双键名容错）；设置页 DPP 区新增列表（导入/启停/删除/坏包原因）；桥 `GET /dpp/adapters`、`POST /dpp/adapters/import|toggle|remove`；示例适配包 juejin.json（docs/dpp-adapters/ 附编写守则）。fixture E2E：适配器协议生效（views/signals/ignore/来源戳）+原生优先 PASS。
- **顺手修**：桥 `/protocol/inspect` 加 `index?` 参数（多窗口下 deliveryTarget 的窗口未必是 active 窗口，E2E 实测错位）；inspect 的 views.fields 序列化非 plist 类型曾静默产出空响应；navigate 端点对挂起标签先 unsuspend（挂起路径置空 navigationDelegate，直接 load 后 didFinish/didCommit 全不来——桥的加载完成信号、DPP 解析、isLoading 清零全断）。
- **掘金 DPP 适配包（真实 DOM 核对）**：`docs/dpp-adapters/` 两包——`juejin.json`（文章页：标题/作者/时间/正文/标签 + 评论行三字段视图 + like-article/评论两个声明动作）、`juejin-compose.json`（创作页：发沸点/填文章标题，CodeMirror 正文经 executeJS 的诚实口径写进 context.rules）；全部选择器在登录态真实页面逐项验证（点赞按钮真实形态是左侧悬浮栏 `.panel-btn:has(.icon-zan)`——首轮误判成推荐流的 `.action-list`，已修正并人工 toggle 闭环；评论发送钮空输入原生禁用防误发）。
- **适配器合并语义修正**：页面原生声明（哪怕只是最低限度的 JSON-LD 隐式视图）不再让适配器整包让位——改为 merged 补齐（页面同名键胜、适配器独有键进来）：掘金页面自身的 article 视图与适配器的评论视图/点赞评论动作共存，实测断言。
- **pageAction fill 步骤支持 contenteditable**（掘金评论框/沸点编辑器、B 站简介等全部受益）：execCommand 输入链（focus→selectAll→insertText），Vue/React 都能感知；普通表单控件维持原生 value+input/change。
- **桥审批端点**：`GET /agent/approvals`（面板里等着的审批卡）+ `POST /agent/approvals/resolve`（allowOnce|alwaysAllow|deny）——agent 全链路 E2E 不再需要人手点卡片。
- **桥 /protocol/inspect 加 index? 参数**（多窗口下 deliveryTarget 窗口与 active 窗口错位）+ views.fields 序列化非 plist 类型静默空响应修复；navigate 端点对挂起标签先 unsuspend（挂起路径置空 navigationDelegate，直接 load 后 didFinish/didCommit 全不来）。
- **适配包从 URL 安装（社区分发闭环）**：设置页第三方适配区新增"URL"按钮（弹窗粘 http(s) 直链——仓库 docs/dpp-adapters/ 的 GitHub raw 链接即包源），拉取校验（JSON/2MB 上限）落盘同名覆盖；桥 `POST /dpp/adapters/install {url}` 同一链路，实测从 raw.githubusercontent.com 装回掘金两包并生效；掘金适配补 auth 登录态指引（loginUrl+note，未登录时 Agent 知道引导登录而非空跑动作）；DPP-PROTOCOL.md 新增 §7.4 第三方适配包章节（合并语义/安装/编写守则与目录 README 互链）。
- **V2EX 适配包**（docs/dpp-adapters/v2ex.json）：主题详情页（/t/）读主题+回复双视图（标题/作者/meta + 逐楼 author/content/time），服务端渲染结构极稳，真实页面抽取验证 29 楼全命中；适配目录 README 新增"现有适配包"清单（含 raw 链接即包源的安装说明）。





## [v0.7.9] - 2026-10-10
### Fixed

- **白板"前端资源缺失"修复**：React 前端资源随 fileSystemSynchronized group 打包时被平铺进 bundle 根，而加载器找的是 `WhiteboardApp/index.html` 子目录——永远找不到、每次都退占位页；改为根级优先、子目录兜底
- **批量下载"合并中"卡顿修复**：ffprobe 校验（数 GB 文件、磁盘被多路 ffmpeg 打满）此前同步跑在主线程，每个合并完成的项都卡主线程数百 ms 到秒级（滚动/面板同帧卡顿）——probe 与 6GB 中间 .ts 的删除挪到后台 utility 队列
- **YouTube 自动播放时好时坏**：根因是全局自动播放默认档"需要用户手势"拦住**新文档**的自动播放——页面内点缩略图带激活所以能播（SPA 换视频同文档），直开链接/外链新标签/会话恢复没有激活就静默被拦（设为"允许"档的正常路径不受影响）。新增**按站点自动播放许可**（Safari/Chrome 同款语义）：`SiteSettings.autoPlay` 三态（跟随全局/允许/阻止），在 Tab 构造咽喉点按初始 URL host 计算**有效策略**——Web 公开 API 的播放策略只能在 webview 创建期烙入（WKWebpagePreferences 无此属性、私有选择器不可探测），外链/中键/target=_blank/Agent 开页/恢复一处挂钩全生效；工具栏更多菜单新增"允许此站点自动播放"，授予时自动把当前标签按原 URL 重开（新 webview 带新策略）即点即生效。已知边界：空白新标签里同标签导航到已授权站点不吃覆写（重新开一个该站链接即可）。
- **0.7.4 安全重构误删五条 webview 消息分支（9babbed），全部恢复**：audioState（tab 声音播放图标与后台挂起豁免——用户报"tab 上的声音指示没了"的根因）、pagePerf（DevTools 性能面板 DOM/长任务指标 + 大页面挂起判定 + 桥 domNodes 字段）、otpDetect（验证码自动提示）、cookieGuardHandled（cookie 横幅处理提示条）、desireProtocolEvent（DPP 事件 hub 的 page world 通道）。消费端一直在、生产端断供三天，按消息链"前置早退"惯例恢复并加防再删注释。
- **tab 声音图标/静音按钮仍然缺失的第二层根因：TabAudioControl 静音劫持的默认分支骗了所有人**——v1 的 getter 写成"`__desireForceMuted === false` 才放行真值"，而普通标签从未调用过 apply（undefined ≠ false），于是所有站点的所有媒体元素 muted 恒读 true、volume 恒读 0：audio-state.js 的 `el.volume > 0` 永远不成立（9babbed 恢复 handler 后指示依旧不亮的原因）、站点（YouTube 播放器音量 UI 等）全被喂假值、且只骗读取不动真实属性实际并未静音。重写为 v2 语义：默认原生 get/set 全透传（检测脚本与站点读到真值），仅强制态说谎，且强制/解除都**动原生 muted 属性**（记原值、解除还原）——静音从"假装"变"真的"；另补 didFinish 按本 webview isMuted 重放强制，静音标签翻页/刷新不再回声。




### Added

- **Agent 面板 slash 命令菜单**：输入 `/` 即弹出命令候选清单（前缀过滤、↑↓ 选择、Enter 补全/执行、Esc 关闭）——14 个命令不再需要背全名；已敲完整命令时 Enter 直接执行
- **排队消息"立即执行"**：排队条每条新增播放按钮——插队取消当前回合并立即以该条开新回合（不再顺序等待）
- **Agent 独立窗口两栏布局**：左栏新增会话列表侧栏（标题搜索+按时间分组的原生 List，点行即切换、右键/Delete 键删除），默认折叠、开关在面板头部最左，显隐跨启动记住；展开时窗口过窄自动放宽到 560 保证聊天列可用；时间分组抽成历史页/侧栏共用的同一份 AgentHistoryGroup；浏览器内嵌的 Agent 侧栏面板保持单栏不变。
- **Agent 独立窗口侧栏升级为智能体控制台**：侧栏新增"智能体"导航区——任务（定时任务管理：开关/目标窗口/立即执行/删除）、技能（技能库：列表/危险模式风险徽标/导入 zip·目录·单 md/重新扫描/正文预览）、记忆、使用统计、轨迹、能力六个目的地，右栏随之切换；头部的历史/能力/轨迹/统计/记忆按钮在独立窗口隐藏（入口上移侧栏，白板/悬浮球/新对话保留），浏览器内嵌面板不受影响；任务/技能页与设置页同源一套 store，不另起数据。
- **Agent 控制台第二批**：侧栏新增"体检"目的地（AgentDoctor 八项自检的报告页：模型/端点/MCP/ffmpeg/钩子/技能/通知/心跳，汇总徽标+重新体检）；任务页支持**新建任务**（名称+提示词+周期两档：每 N 分钟/每天 HH:MM）；技能页支持**新建与编辑技能**（名称/描述/使用说明 → SkillAuthoring 渲染 SKILL.md，编辑写回原文件、目录技能锁名防附属文件失联）+ 技能卡右键"在对话中使用"（切回聊天列并把使用指令发给 Agent）；侧栏会话右键新增重命名。
- **slash 命令二批（14→22）**：/access（看/设访问等级，confirm|auto|full+中文别名）、/directive（看/设/清会话级指令，off 清除）、/tasks（列定时任务）、/tools（按风险档统计工具数，带关键词过滤）、/mcp（列服务器与连接状态）、/title（重命名当前会话）、/retry（重新生成上一条回答，与面板同入口）、/export（存盘对话 Markdown——渲染收口到 AgentConversationExport，面板右键导出与它共用同一份）；顺手把两批 slash 的全部输出与 help 文案补齐三语（58 键，含首批遗留的英文裸串）；纯逻辑单测 551→564。






## [v0.7.8] - 2026-10-10
### Added

- **slash 命令第二批（补全能力入口）**：`/skills`（列出已装技能）、`/memory`（记忆概要：画像/事实数/置顶/最近更新）、`/model <名称>`（列出/切换模型服务，名称模糊匹配）、`/persona <名字>`（列出/绑定人设，off 解绑）、`/plan`（当前计划清单与状态）、`/cancel`（取消运行中回合）、`/windows`（窗口与 Agent 状态）；/help 同步扩充——Agent 面板的能力入口全线可达（输入框一处、无需记设置位置）
- **记忆知识库导出进面板**：记忆面板标题栏新增导出按钮——一键把本机记忆（画像/分组事实/相关互链/摘要）渲染为 Markdown 落到"下载"文件夹并在访达中显示；与桥 `GET /memory/export?format=markdown` 同源（`AgentMemoryStore.markdownKB()` 收口一处）
- **回环地址媒体下载绕过系统代理**：媒体下载 session 按目标主机分流——127.0.0.1/localhost/::1 走显式无代理会话，本机媒体服务器与局域网场景不再被系统代理（xray 等）的路由劫持卡死
- **直连媒体下载断点续传（字节级）**：直连大文件改用 `bytes` 流式 API 边收边追加进 .part（1MB 缓冲块），硬杀/断网后从磁盘字节偏移原地续传（HTTP Range/206；服务器不支持 Range 时回退整段重下）；.part 命名从每次随机 UUID 改为确定性命名（批量条目 = 条目 id），重试不再孤儿化半截文件——修复"重试创建了新文件"的断点续传断裂



## [v0.7.7] - 2026-10-10
### Added

- **技能安全扫描（Skill Scanner）**：技能是指令文本、会驱动 runCommand——导入与使用两个时点对内容做危险形态扫描（管道执行远程脚本、rm -rf 根目录、凭据读取=高危；sudo/全开放权限/系统偏好写入/数据回传=中危），只提示不拦截（拦截交给审批链）；useSkill 载入时向模型附风险提示、saveSkill 自沉淀时回带警告、桥 `GET /skills` 每条附 `risk` 字段
- **Agent 体检（doctor）**：一键自检报告——活动模型档案与端点可达性（3 秒探测，任何 HTTP 响应都算通）、旁路/备用档案有效性、MCP 连接数、ffmpeg、钩子语法、技能风险计数、通知授权、心跳状态；设置页 AI 区置顶"Agent 体检"分区（运行后逐行显示结论），桥 `GET /agent/doctor` 同源
- **按需回忆（recallConversation 工具）**：压缩只裁请求副本、完整历史永在内存——但模型对"已被裁出上下文的轮次"此前没有任何取回手段；现在可按关键词召回当前会话的完整历史轮次（含压缩掉的），命中片段带定位说明。桥/工具索引自动跟进
- **每窗口模型路由（per-agent model routing）**：每个窗口的 Agent 可绑定独立的模型服务档案（面板标题菜单选择；桥 `/agent/roster` action=bind-model）——主回合流走绑定档案（生成参数继承全局），解绑回落；`GET /agent/windows` 带每窗模型名。多窗口从"多分身"进一步变成"各自用各家模型的多个 Agent"
- **Agent 体检（doctor）**：一键自检报告——活动模型档案与端点可达性（3 秒探测）、旁路/备用档案有效性、MCP 连接数、ffmpeg、钩子语法、技能风险计数、通知授权、心跳状态；设置页 AI 区置顶"Agent 体检"分区（运行后逐行显示结论），桥 `GET /agent/doctor` 同源
- **通知点击深链**：系统通知统一路由（此前委托被更新检查独占，其它通知点击无响应）——点击 Agent 通知（心跳/页面监视/导出完成/任务失败）激活应用并确保 Agent 面板打开（已开则只激活不误关），更新通知照旧打开 release 页；前台横幅策略统一为 banner + sound
- **记忆知识库 Markdown 导出（ReMe 式思想）**：本机记忆一键渲染为可读文档——画像、事实按类别分组（置顶星标/范围与来源标注）、相关事实按共享词元自动互链、会话摘要附标题与时间；`GET /memory/export?format=markdown`（JSON 备份照旧）
- **Agent 模式（Loop 工程思想）**：标准/研究/写作三种模式，按窗口绑定（面板标题菜单切换；桥 `GET /agent/modes`、`POST /agent/roster` action=set-mode）——研究模式滤出执行代码/系统命令/下载/定时任务/子代理等变更工具（含 spawnSubagent 防借道绕过），写作模式滤出系统命令与下载；被排除的工具不进模型工具索引，幻觉调用也会在执行前被模式闸挡下（提示切换模式）；模式说明以 `<mode>` 层注入系统提示。模式是"活动范围"，审批链独立于模式不受影响
- **子代理任务级隔离（isolated 容器，Muse Secure VM 思想的本机对应）**：`spawnSubagent` 新增 `isolated=true`——子代理标签页（含并行 fan-out 的每张标签）跑在一次性容器里，Cookie/会话与用户登录态完全隔离；全部任务完成后自动擦除该容器数据并移除；隔离的单任务也走专属标签路径（原语义=当前标签页上下文不变）。脏抓取、平行账号类任务不再污染用户会话
- **crew 隔离**：crewDispatch 新增 `isolated` 参数（工具与桥 `/agent/crew-dispatch` 均可传）——全 crew 标签共享一个一次性容器，落定（含取消路径）即擦除该容器数据并移除；与 spawnSubagent 的 isolated 同一套机制，多 Agent 脏活全线不污染用户登录态








## [v0.7.6] - 2026-10-09
### Fixed

- **旁路/评审轻量实例打穿全局档案库（P0，2026-10-09 实测踩中）**：`bypassPreferences()` 构造轻量实例后 `profiles = [单条]` 的赋值触发 didSet **整组落盘**——只要配置过旁路档案，每次回合收尾的标题生成都会用一条档案覆盖整个 `aiProfiles`；`criticPreferences`/旁路的 `activateProfile` 还会把全局 `aiActiveProfileID` 改写成旁路档案 id。现在三类轻量实例统一挂 `isDetachedView`：profiles 不落盘、active 指针不写全局（内存视图语义不变）。E2E 全程档案数核对通过

### Added

- **AI 动作复查（guard pass）**：自动编辑访问等级下，副作用工具在快捷放行前先经旁路模型对照用户规则（身份提示词 + 常驻规则 + 会话指令）做一次轻量判定——标记为可疑的动作转为审批卡（卡片顶部带复查理由），超时（8s）/失败/无法解析一律放行不卡回合；设置页 Agent Context 区新增开关（默认开）、Agent 菜单新增启停项、桥新增 `GET/POST /agent/guard` 与 `POST /agent/guard/check`（离线跑一次复查，E2E 用）；旁路用量照常记到本回合尾助手消息（kind=guard）
- **主动通知分级（防"通知轰炸"）**：新增 `ProactiveNotificationStore` 收口——urgent（定时任务失败、下载失败）任何时刻直推，routine（页面监视变化/AI 分析、媒体导出完成汇总）过"免打扰时段（支持跨午夜，默认 23:00–08:00 可关）+ 每日预算（默认 12，可关）"闸，扣下的合并成一条摘要、免打扰结束时自动补推；设置页通用区新增"通知"分区（免打扰开关/起止/每日上限）、Tools 菜单新增免打扰启停项；桥新增 `GET/POST /notifications/policy`、`POST /notifications/test|flush`
- **心跳巡检（Heartbeat）**：Desire 第一条"模型自决的主动性"——每 N 分钟（15/30/60/120/240 可选，默认关）一次轻量旁路调用，把用户巡检清单 + 机器自动信号（页面监视变化含 AI 分析结论、失败的定时任务）交给模型判断要不要打扰：回 `HEARTBEAT_OK`（首尾出现且余文 ≤300 字符）即静默，有事则以例行通知说出（过免打扰/每日预算闸）并向会话追加备注防重复提醒；防噪音三闸：回合进行中推迟、免打扰时段跳过、清单与信号全空跳过；设置页 AI 区新增心跳分区（开关/间隔/上次巡检状态/清单编辑器），桥新增 `GET/POST /agent/heartbeat` 与 `POST /agent/heartbeat/fire`
- **备用档案 failover**：主服务瞬态错误（限流/5xx/断连）的既有"重试一次"仍失败时，自动换用户配置的备用服务把流再试最后一次（仅限"什么都没流出来"，不会复制半截输出）；设置页 Agent Context 区新增"备用服务"选择行，桥新增 `GET/POST /ai/fallback-profile`
- **子代理瞬态重试**：crew/子代理的模型流此前没有任何重试（一次抖动整次任务报废）——现在与主循环同款语义：一个事件都没收到且属瞬态错误时延迟 1.5s 重试一次
- **生命周期钩子（hooks v1）**：`Application Support/Desire/hooks/` 下每个 .js 文件跑在独立 JavaScriptCore 上下文（无宿主对象注入，仅事件载荷 + console.log 落统一日志），支持 `beforeToolCall(event)` 可编程否决——返回 `{decision:"deny",reason:"…"}` 即拦下该工具，且这是**唯一在完全访问档仍生效的闸**（用户亲手写的显式规则 > 笼统等级授权；deny 规则原语义不动），理由透传进工具消息让模型知道为何被拒；`turnFinish(event)` 通知型钩子（回合收尾，返回值忽略）。设置页 AI 区新增"钩子"分区（全局开关/目录/重载/逐文件启停），桥新增 `GET/POST /agent/hooks` 与 `/agent/hooks/reload`
- **心跳"发现即处理"**：心跳巡检标记某事后可自动派一个真实 agent 回合核实并处理（走 deliverScheduled 忙时排队），提示词里明确"不做危险/不可逆操作"——从"只提醒"补到"能动手"的闭环；设置行 + 桥 `autoHandle` 字段
- **巨型消息请求侧封顶**（上下文卫生）：块压缩"永不丢最后一块"留下的防线缺口——一条巨型用户粘贴/超长回答原本会无防线原样进请求；现在 user/assistant 消息超 4 万字符在请求副本里保留头 2 万 + 尾 5 千、中段显式标注截断（工具消息仍走既有 8k 摘要管线）
- **技能自沉淀闭环（saveSkill 工具）**：模型把刚跑通的多步工作流存成 SKILL.md（name/description/instructions，同名覆盖、正文自带 frontmatter 会被剥掉重生成），落盘即 reload——未来对话经 `<skills>` 索引 + useSkill 复用；学习闭环从"被动纠错（点踩沉淀）"扩到"主动沉淀（成功工作流入库）"
- **心跳"未完成事务收件箱"信号**：心跳自动信号新增两类——当前会话有被打断的回合（面板已有"继续/放弃"入口）、最近 48h 内最后一条消息是用户且没有回复的会话（上限 4 条防吵）；`POST /agent/heartbeat/fire` 响应带 `signals` 清单（E2E/调试可观测）
- **多窗口 Agent 联动第一批（清掉账面"未实现"的最痛部分）**：定时任务可点名目标窗口（`ScheduledTask.targetSessionID` = 调度器注册 id；桥 `POST /agent/tasks/create` 新增 `window` 参数，设置页任务行显示目标窗口、窗口关闭自动回落最新会话）——修掉"新开一个窗口的面板就把所有定时投递抢走"的行为；双窗口防互踩：面板打开时不再装载已被其他活会话占用的对话（此前两个窗口都装全局最新一条、各自整文件写回互相覆盖）；`POST /agent/directive` 支持 `window`；`GET /agent/windows` 增加 conversationTitle；清理不可达的重复 `/agent/resume` 死分支（重跑末尾提问的面板入口不受影响）
- **多 Agent 人设名册（roster）**：命名人设（名字 + 语气）集中管理，每个窗口的 Agent 面板从标题菜单绑定其一——绑定的窗口在 `<persona>` 层用人设自称与语气说话，未绑定/人设被删回落全局默认；系统提示词身份层保持全局（人设只换"它是谁"，不换"它知道什么"）。设置页 AI 区新增"Agent 人设名册"分区（增删改），Agent 面板标题变成人设切换菜单，桥新增 `GET/POST /agent/roster`（add/remove/bind）——多窗口从"一个 Agent 的多个分身"升级为"多个 Agent"







## [v0.7.5] - 2026-10-09
### Fixed

- **悬浮球设置页容器统一**：自拟 ScrollView+padding 改为 SettingsContainer（720pt 限宽居中 + 统一边距/顶对齐）——此前间距风格与全设置页脱节；顺带修正设置窗通用问题：短内容子页垂直居中改顶对齐、切换子页滚动位置残留（detail 加 .id 强制重建）

### Added

- **白板视觉自检闭环（agent 画→看→改）**：whiteboard 工具新增 `action=screenshot`——当前板经 BoardRenderService 离屏渲染成 PNG 以 vision 输入回传给模型（复用截图多模态通道），渲染报错的块会显式失败并提示先修；工具描述与参数说明同步（flow/mindmap/chart 编辑后建议自检布局拥挤/节点重叠/文字截断，用 edit 修正后再交付）。配合 v8 的 flow/mindmap 块，agent 具备"画→看→改"的完整自检能力
- **白板分享卡导出**：`BoardRenderService.shareCardImage`——板渲染 + 标题头（板名大字 + "Desire 白板 · 日期"副行）合成可分享长图；面板「导出 PNG」改走此路径（不再依赖面板窗口开着）；桥 `GET /whiteboard?format=png` 返回 base64 分享卡（自动化/远程导出）；React 壳空标题不渲染行（分享卡头部已有板名，避免双标题）。实测：flow+mindmap 双块板导出目视通过
- **PageWatch 智能监视（页面监视 × Agent）**：页面变化监视器从"机械 diff + 裸通知"升级为可选的 **AI 自动分析**——watch 开 `aiAnalysis` 后，变化触发静默 agent 回合（deliverScheduled 自动排队不打断用户回合）：提取变化片段（公共前后缀剥除 + 上下文，`PageWatchDiff.extractChangedRegion` 纯函数进 tests/run.sh）→ 喂模型分析（"变化内容 + 是否值得关注"结论）→ 写回 `lastAnalysis` 并补发带分析的系统通知；回合失败/被删路径均有兜底。桥 /watches 全套带 aiAnalysis/lastAnalysis。E2E：本地 fixture 价格页变化 → 分析回合真实触发 → 模型端点不可达时错误正确写回（机制全通；分析质量依赖模型 API 可达）
- **PageWatch 管理 UI（设置 → 页面监视）**：此前纯桥驱动无任何界面——新 section 提供列表（名称/URL/间隔/AI 徽章/开关/立即检查/删除/最近分析文本可展开）与添加表单（名称/URL/可选 CSS 选择器/间隔档位/AI 分析开关）。顺带两处设置窗通用修复：① 短内容子页不再垂直居中（SettingsContainer 纵向 center → 顶对齐，设置页惯例内容从顶开始）；② 切换子页后滚动位置重置（各子页 ScrollView 结构相同同身份会保留滚动——detail 加 .id(selected) 强制重建）
- **DevTools 二轮 · Console 错误捕获增强 + AI 解释**：① 拦截器新增 **unhandledrejection**（未捕获的 Promise 拒绝——现代页面错误的主要去向，此前完全不可见），拒因是 Error 时从 reason.stack 提取抛点源信息；② window error 事件改用事件自带的 filename/lineno/colno（此前 stack 解析且资源加载错误混入）。**Console 面板错误/警告行右键新增「Explain with AI」**——错误文本 + 源（url:line:col）+ 所在页面组 prompt 送 agent 分析（常见原因/影响/修复建议，用户可见回合进会话）。E2E：fixture 三类错误（console.error/未捕获异常/rejected promise）全部入记录且带源






## [v0.7.4] - 2026-10-09
### Changed

- **悬浮球动效精修（v7 打磨）**：① 触盘格子弹入方向改为**从球的一侧进入**（盘在球上方自下而上浮入、在下方自上而下——此前固定向上，盘在球下方时方向反了）；② 按压/释放走弹簧回弹（0.26/0.62），不再瞬时突变；③ 展开时球微缩退后 6%（视觉焦点让给触盘，球变成"关闭按钮"）；④ 展开/收起分速——展开弹性绽放（0.42/0.75）、收起干脆利落（0.3/0.88）；⑤ 开盘掠光减淡减速（0.30/0.9s）细光不抢戏；⑥ 格子悬停 1pt 微浮起 + 弹性过渡（选中感有位移分量）
- **白板图表美化 + 思维导图（走查"流程图好原始"）**：Mermaid 从 neutral 主题切 **base + 米纸主题变量**（墨字/朱金边/灰褐线，与白板底色一体）+ **连线平滑曲线**（flowchart curve basis）+ 节点投影/居中/呼吸边距——三条硬坑：themeVariables.fontSize 必须是**数字**（mermaid 主题计算拿它做乘法，字符串 "14px" 让整条主题链 NaN 静默回退灰主题，实测配色全灭的真因）；mindmap 节点默认深蓝下划线与主题不搭，themeCSS 精确覆盖（.mindmap-node 全子元素 stroke）；Swift 多行字符串里的 \s\S\f 均需双写转义。**思维导图可用**（vendored Mermaid 11.4.1 原生 mindmap，缩进层级语法已写进工具描述）；note 块新增 ``` 围栏代码块渲染（pre 圆角码块 + 行内 code 徽章）。实测快照：流程图/导图/代码块三形态目视通过
- **白板前端 React 化（v8，"图 UI 太原始"的根治）**：渲染壳从手搓 HTML 字符串重写为 React + esbuild（webapp/ 源码进仓库，产物 Resources 根平铺，零 CDN 离线）。**新增块类型**：`flow`（节点图 JSON → dagre 自动布局 + 自绘静态 SVG：pastel 节点/曲线连线/箭头/边标签）与 `mindmap`（缩进文本 → 横向树 SVG：root 圆 + 分支彩色粗曲线，XMind 观感）；旧 `mermaid` 块保留兜底渲染。**方案教训（调研先行）**：图丑的根因是 Mermaid 渲染美学天花板，换 React 壳不解决——先试过 React Flow/markmap 库，它们的**容器运行时测量在离屏 webview 全不可靠**（ResizeObserver 不触发→节点永远 hidden；clientWidth 0→导图缩成一角；isHidden/窗口外偏移→3D transform 合成层 takeSnapshot 不渲染），最终落地 = dagre 布局 + 自绘静态 SVG（与 mermaid 同类的纯 SVG 可靠性）+ React 只做卡片壳，bundle 1.1MB→241KB；echarts 走宿主 script + 现代默认色板注入



### Fixed

- **触盘全览"退不回主盘"**：hubShowsAll 一旦展开就跨展开周期持久——收起再展开永远是全部视图，且全览态没有任何退回入口（只能长按球盲切）。双修：① isExpanded didSet 收起时自动复位 hubShowsAll（"全部"回归临时全览语义，每次展开从主盘开始）；② 全览态补「⌃ 回到主盘」chip。顺带 **设置页触盘功能区重做**：四个下拉换槽 Picker 升级为**全能力排序编辑器**——slots 语义升级为顺序表（14 项，前 4 = 主盘 2×2，全览网格顺序跟随个人排序），主盘缩略预览 + 逐行 ↑↓ 排序 + 主盘徽标 + 恢复默认；旧档（4 值）自动补齐全表兼容；桥 /agentball 回读 slots
- **触盘"只剩 4 个功能"**：无持久化档（全新安装/档被清）时 slots 初始值误用 defaultSlots（主盘 4 项）而非全能力顺序表 defaultOrder（14 项）——全览网格渲染的就是这张 4 项表，其余 10 项"消失"。初始值改 defaultOrder（commit 8b20318 引入顺序表模型时的回归）


### Added

- **悬浮球独立设置子页（v6 个性化）**：设置新增「悬浮球」子页（原 AI 页里的区块迁出扩容），四组——**球体**（显示开关/尺寸三档/不透明度 Slider/待机样式「触环 ↔ Agent 图标」/重置位置）· **触盘功能**（2×2 槽位八选四互换/自定义提示词/重置槽位）· **触盘样式**（触盘尺寸「紧凑/标准/宽松」整体缩放/展开动画总开关——关闭后绽放、按钮 stagger、开盘掠光全部跳过直接落位）· **交互**（双击直达语音开关）；全部即时生效（UserDefaults/AppStorage 直达）
- **挂起标签恢复垫图（切 tab 卡顿走查 · 感知优化）**：实测切回被挂起的标签 = 主线程阻塞 250-350ms（interactionState 回灌后 WebKit 重建页面树，宿主侧 restore 仅 84ms、其中解档 <1ms——大头在 WebKit，不可避免）；期间 webview 白屏跳变。现挂起时（后台 sweep 路径）异步抓一张视觉快照，恢复时垫在 webview 上层 450ms 淡出——"白屏跳变"变"快照过渡"（Safari 同款手法）。live↔live 切换实测全链 <7ms 无需优化；切换路径埋点保留（debug 级，tabswitch 类别）
- **悬浮球触盘 v7 特色快捷操作（能力目录 8→14）**：新增 **AI 去广告**（与 didFinish 自动清理/agent blockElements 同引擎：ad-candidates 扫描 + ≥2 理由高置信度拦截，toast 回报拦截数）、**下载页面视频**（嗅探的主视频 → MediaExportStore 后台下载）、**下载全部视频**（页面媒体全量入队批量引擎，host 子夹防混装，与 downloadAllPageVideos 同引擎）+ 高频快捷 **阅读模式 / 页内查找 / 收藏本页**；全能力网格 4 列动态行，⌄ 文案随项数；动作结果走球旁胶囊反馈（修复 toast 清除定时器竞态——前一条的定时把新 toast 提前清掉）；设置页「触盘槽位」十一选四自动跟随 allCases；桥 /agentball 新增 perform 驱动 + actionToast 回读（E2E 入口）。实测：去广告对 DPP 演示页拦截 1-3 处、单视频起下载、批量入队 2 项




## [v0.7.3] - 2026-10-08
### Added

- **单视频下载质量回执（"确定下载的就是高质量"闭环）**：ffmpeg 选档从"不限速时靠 ffmpeg 默认挑"改为**永远显式钉最高码率 variant**（master 文件顺序不保证高档在前）；ffprobe 校验升级为 JSON 解析（csv 列序是 ffprobe 内部属性序，按位解析必错位——实测 codec_name 先于 codec_type），回执带**时长/分辨率/视频+音频编码**（音轨缺失显式标 NO audio，历史丢音轨事故的信号）+ **源变体清单**（"source: N variants, max WxH"）；下载档明显低于源上限（面积差 >1/3）且未设码率上限时回执打 ⚠️；桥 /media/download 改走 MediaExportStore（与 agent 工具同路径）——此前裸调下载器，任务不进任何列表、回执只进日志。E2E：本地三档 master（低档在前）→ 不限速下到 1280x720 h264+aac、限速 350k 精确落 640x360，两条回执均带源清单
- **YouTube 反反广告拦截检测（用户实测"被 YouTube 识别到"）**：播放器响应剥离（`adPlacements`/`adSlots` 等广告节点在解析层摘除，响应里根本不存在）+ 强制执行弹窗杀手（"检测到广告拦截器"对话框持续移除）+ 连续诱饵清扫；实测 71 秒播放零检测


### Fixed

- **工具栏下载按钮与标签栏 + 号跨行对齐**：DownloadButton 曾用 28×28 frame（其余尾部按钮统一 24×24），半宽多 2pt 把下载圆心挤出 + 号正上方 2.25pt；统一回 24×24 + 图标 13pt，像素实测 + ↔ 下载偏差 0.25pt
- **关闭标签页后视频/页面仍继续解码**：WebView 内容在标签关闭后未被拆除（YouTube 关标签后声音继续放，用户报告）——关闭路径补 WebContent 停载与拆除



## [v0.7.2] - 2026-10-08
### Added

- **桥端点补全（测试卫生）**：`POST /history/remove`（按 id 精确删历史条目）+ `GET /history` 条目补 id 字段；/devtools/application/delete 的 cookie key 形状（name@domain）写入端点文档

### Fixed

- **桥 GET /bookmarks 读错作用域永远返回空**：端点按 0.3.5 惯例新建"活跃档案作用域"实例读取——现代多档案架构下活跃档案桶为空，桥返回书签永远 `entries: []`（add/remove 却走 live store，同族端点读写不同源）。改读 `AppState.live.bookmarkStore`（与 UI 同源），验证返回 6 条真实书签
- **窗口挂载竞态**：WindowChromeGuard 的一次性 `DispatchQueue.main.async` 探测在视图未进窗口层级时静默放弃——慢盘/窗口服务器繁忙（CI runner）时 `appState.attach` 永不发生，标签页管理器挂不上。改为 AttachProbe 生命周期驱动（viewDidMoveToWindow 可靠触发）
- **白板表格分隔线渲染成数据行**：Swift 导出（markdownTableHTML）与 JS 渲染（renderTable）双实现均缺分隔线行跳过——`| --- |` 行被当数据画进表格。双修 + 4 项 harness 单测（含带对齐冒号的 GitHub 形态）
- **PDF 内建查看器被错误页遮蔽**：PDF 拦截的 decisionHandler(.cancel) 让 WebKit 以 code 102"帧框加载已中断"（WebKitErrorFrameLoadInterruptedByPolicyChange）收尾导航；didFailProvisionalNavigation 的取消分支只认 NSURLErrorCancelled(-999)，102 漏网 → lastError 被设 → 错误页盖住已下载完成的 PDF 查看器（HTTPS PDF 正常、HTTP PDF 必现）。修复 = 102 与 -999 同判"非页面错误"；presentPDFViewer 补 fetch 埋点（Log.pdf 类目新增）



## [v0.7.1] - 2026-10-07
### Added

- **社区分享轻量（0.7.1，0.7.E）**：.board 文件 schema 版本化（`desire-board/1` 随导出写入；旧文件缺键按 /1 兼容读；过新版本导入时明确提示升级而非静默丢字段）；导入信任摘要常显（标题/块数/按类型明细 + ".board 是纯数据不含脚本宏"声明）；导入面板接受 .board UTType（此前只放行 .json，.board 扩展名文件会被灰选不了）；产品页新增**白板模板 Gallery**（/gallery/：五个内置模板的 .board 静态分发，tools/gen-board-gallery.swift 从 WhiteboardTemplates 单一真相生成，产品页白板特性行已挂入口）

### Fixed

- **悬浮球贴角被窗口圆角裁成"扁球"**：球的停留间距（侧向 6pt / 纵向 10pt）让它深陷窗口圆角半径区，圆角遮罩直接裁掉左下一块（用户走查实测"看着有点扁"）。停留/拖拽/吸附的间距数学统一让出到 16/26pt，球整体离开圆角区；附带修掉一处增量构建未编入源码改动的验证假阴性（touch 强制后像素实测确认）


## [v0.7.0] - 2026-10-07
### Security

- **0.7.4 安全第一轮（审计→修复，详见 docs/SECURITY-AUDIT-0.7.4.md）**：① 桥（127.0.0.1:8799）新增 Host/Origin 双闸——此前浏览器里打开的恶意页面可用 no-cors POST 直接驱动 `/agent/send`/`/execute`（不预检、副作用照发），DNS rebinding 还能读到响应；现在非本机 Host、非本机 Origin（含 `null`）一律 403 + fault 日志，curl/CI/MCP 等本机客户端不受影响（六例实测 200/403/403/403/200/200）；② 窗口标题（页面可控的 `<title>`）进系统提示 `<environment>` 段前消毒（换行压平/尖括号剥除/封长）——此前可伪造段边界注入伪指令；③ 下载文件名穿越收口——Content-Disposition 的 `../../.zshenv` 在 `.replace` 策略下能写出 Downloads，现统一过 `FilePathing.sanitizeFileName`（取末段/禁隐敓名/空名兜底，截图落盘共用顺带设防）
- **0.7.4 安全第二轮（挂起项清账，审计文档同步更新）**：① 插件 RPC 身份绑定——新增 ExtRPCBox（每个插件 world 一个 handler，注册时捕获插件 id 与 world），per-plugin world 的存储桶归属以注册侧绑定为准、不再信消息体里的 `ext`（插件无法冒名其他插件的存储桶）；extensionWorld（宿主 webext/eval 共享世界）保留 legacy 回退；② [DPP] 工具消息里的页面可控名字（views/actions/字段名）进消息前消毒（换行/尖括号/封长）；③ 系统提示 `<tools>` 段在首个 MCP 工具前插声明行——服务器提供的工具描述是第三方数据，防描述内夹带伪指令


### Fixed

- **悬浮球触盘格子不可见（展开只有空玻璃盘）**：v4 定制槽位把 `capability.hashValue` 当格子编号传进了弹入动画的 stagger 延迟——hashValue 每次启动随机且量级 ±2^63，乘 0.055 后是天文数字秒，正数槽位的动画永不开始、格子永停在 opacity 0（四格全可见概率仅 1/16，此前测试是撞上负值的运气）。改回位置序号 0…3。附带：桥新增 `POST /agentball`（开合/显隐驱动——darwin 27 上 CGEvent 已死、球是手势判定非 AXButton，这是悬浮球唯一的自动化入口）；修复 DevTools DPP 检查器缺失 `import WebKit` 的编译错误
- **DevTools 后台标签页记录断流（0.7.5）**：console/network 的接收端此前挂在 SwiftUI 视图生命周期上（makeNSView 挂 / dismantle 摘），标签页一转后台记录即断，"全部标签页"只剩被前台化过的名单。新 `DevToolsRecorder`（app 级单例）在 Tab 创建时挂上、挂起重建随新 webview 重装，后台标签页持续记录。**附带修掉一颗跨源切片时代的地雷**：`dppFrame` handler add 前没有 remove——切回含 DPP 声明的标签必抛 NSInvalidArgumentException 直接崩（NSViewLayout 内 `_crashOnException`）；补 remove-before-add + user script 关联对象台账防重复注入
- **跨源 DPP 的 about:blank 竞态**：iframe 导航落定前的瞬时文档上报声明时，宿主按 frameInfo 求值常已落在**导航后**的文档上——目标框架的声明被注册两遍（about:blank 与真 URL 各一条，实测 `demo/embed/?widget=` 双源场景）；宿主侧跳过 about:blank 上报（真导航后脚本以真实 URL 重报），注册幂等。**悬浮球 v5 手感打磨**：触盘翻转判定补计 ⌄ chip 行高（贴上下边时位置更准）、全 8 能力小格标签缩字容忍（"自定义提示词"不再硬截）



### Added

- **记忆检索升级：端上句向量主排（0.7.1 阶段二）**——内置 bge-small-zh-v1.5（int8 量化 22MB，Core ML 系统框架推理，`Models/BGEZh.mlpackage` 构建期编译）+ 自带 WordPiece 分词，`MemoryRetrieval.rankWithVectors` 按"向量主排、BM25 降级"融合：模型缺失/嵌入失败自动回退纯 BM25，记忆功能不因模型问题挂掉。30 条事实 × 15 查询验收集上 top-1 13/15（纯 BM25 8/15），零词法重叠改写查询从 0/6 到 4/6；离线与应用内（桥 `/memory/retrieval-eval`）结果一致，评估套件 41/41。事实向量按内容哈希缓存于内存（200 条 ≈ 800KB 上限），推理后台执行（单条 ~4-21ms）。转换/评测脚本入库 tools/vector-spike/，数据与分析见 docs/VECTOR-MEMORY-SPIKE.md
- **DPP 0.7.2 收尾三件**：① 演示场新增三场景——`demo/feed/`（infinite 滚动 + shadow DOM 卡片，前导 `>>>` 字段声明）、`demo/embed/` + `demo/widget/`（宿主聚合内嵌小组件声明，`?widget=` 指向第二 origin 即真跨源，同源回退默认可玩）、well-known 页面地图补全 feed/embed/widget 条目与 loginUrl 指引；② 跨源标注——动作声明自跨源子框架时审批卡亮出来源框架 host（"声明来自嵌入框架 X（跨源）"），DevTools DPP 检查器新增 Declaration frames 段（逐框架列出来源 URL、跨源标红）并给 views/actions 条目加 frame 标签；③ 文档站扩充——`website/dpp/spec.html`（规范全文渲染页，由 docs/DPP-PROTOCOL.md 经 tools/gen-dpp-spec-page.py 生成）、`website/dpp/sdk.html`（expose/emit/validate API 参考 + 宿主行为 + 上线检查单），DPP 首页导航与兼容性说明同步（跨源 iframe 已交付、十二场景入口）
- **悬浮球 v5（方向 A「绽放」拍板落地，design/agent-ball/prototype-v2.html 评审定稿）**：展开动画 = 盘从球的位置弹性放大（锚点朝球侧）+ 格子外弹过冲（scale .4 + 上浮，stagger 50ms）+ 开盘一次性掠光；**功能四项**——① 全 8 能力触盘（长按球 0.4s 或盘上 ⌄ 切换 2×2 ⇄ 4×2，八选四限制取消，设置页只管前四槽排序）② 触盘页面上下文菜单头（favicon + 页面标题 + 「问本页」直达回合）③ 回复就绪预览气泡（徽章在窗时悬停球预览回答前两行，免开面板）④ 拖拽投递动作选择（松手弹"总结/翻译/打开并问"迷你菜单，投递语义从固定动作升级为带意图）；**微交互精修**——按下压感 scale .9、忙碌环改缺口弧旋转、录音改球内五柱波形。附带修复：`poll()` 里 `if agentBusy, !busy` 是死代码（上一行刚赋值，条件永假）——回复就绪徽章从未亮过，改 busy 下降沿判定并同帧抓取回复预览。桥 `POST /agentball` 增 `showsAll`/`pendingDrop`/`cancelDrop` 驱动位（球唯一自动化入口的补全）
- **DevTools Network 页签 HAR 1.2 导出**：面板导出按钮（所见即所得——当前作用域+过滤条件下的请求，含请求/响应头、body、资源计时分段、失败原因、WS/SSE 帧按 Chrome `_webSocketMessages` 约定）+ 桥端点 `GET /devtools/har?scope=all|current|tab=<uuid>`；构建器 `HARExport` 面板与桥共用同一套。附带修桥 query 解析：值里带 `=` 的键值对（scope=tab=<uuid>）此前被 maxSplits 2 整对丢弃





## [v0.6.10] - 2026-10-07
### Added

- **App Intents（0.6.10 生态）**：四个系统意图进 Shortcuts.app/Siri——① Open Link in Desire（URL 参数，活动标签加载）；② Ask Desire Agent（提示词入、**最终回答出**——发送后按"新 assistant 消息 + 不再处理中"轮询收敛，5 分钟上限，与评估脚本同一判据）；③ Capture Page to Whiteboard（当前页 WKWebView 快照 → JPEG data URI → 白板 image 块，落到活动会话的板）；④ Schedule Desire Task（名称+提示词+everyMinutes/dailyAt 双参，运行期裁决，与 scheduleTask 工具同一条 add 链路）。AppShortcutsProvider 注册四个 Siri 短语；四个类名均已进构建产物 Metadata.appintents（系统动作库可见）。Shortcuts.app 编排"早报"自动化（打开站点→问 Agent→进白板）的走查待用户。

- **DPP 跨源子框架声明聚合（0.7 切片一，spike 立项后首个交付）**：WebView 注入全框架采集器（forMainFrameOnly:false，.page 世界）——每个框架（含跨源）上报自身 URL，宿主对未见过的框架经 `callAsyncJavaScript(in: frameInfo)` 跑同一归一化解析，子框架视图/动作/事件**补齐进 effectiveProtocol**（同名键主框架优先，帧来源条目盖 `sourceFrame` 戳供切片二 per-frame 提取/动作路由）。导航即清空、采集幂等（已见框架丢弃）。E2E：双源 fixture（8877 主页内嵌 8878 跨源框架）——子框架 `frameProducts` 视图聚合可见（日志 views=1）。框架级提取与动作路由留切片二。

- **DPP 跨源子框架提取与动作路由（0.7 切片二）**：声明来自跨源子框架的视图与动作，`pageExtract` 的抽取/翻页/空态等待与 `pageAction` 的前置检查/步骤 JS 全部**送进所属框架执行**（`callAsyncJavaScript(in: frameInfo)`——`__desireQueryAll` 在 agentToolWorld 对全部框架常驻，天然可用）；框架已导航走 → 明确失败让模型 `pageProtocol` 刷新。切片一的 `sourceFrame` 戳即路由依据。E12 全链验收：双源 fixture 抽取跨源框架视图，**哨兵只在子框架 DOM 里**、抽取结果含哨兵 = per-frame 执行的唯一证明（顺带修正 E12 fixture 字段作用域——fields 相对 item 元素解析，spec §4.3）。


## [v0.6.9] - 2026-10-07
### Changed

- **截图标注盘点说明（0.6.9 规划校准）**：路线图列的「截图标注编辑器」实际早已随 v0.6.x 前的截图功能交付（捕获浮层内七种工具：箭头/矩形/椭圆/画笔/马赛克/文字/序号 + 调色板 + 撤销重做，标注烘焙进保存的 PNG）——本版只补 OCR，标注不再重复建设。


### Fixed

### Added

### Added

- **截图 OCR（0.6.9）**：截图浮层工具栏新增「识别文字」——选区走 Vision 端上识别（zh-Hans + en-US 精确档，**显式 API 调用**，与已关闭的 Live Text 自动浮层无关；数据不出机），结果浮层可选中复制或一键进白板 note（落到当前 Agent 会话的板）。识别对象是**纯截图**（不含已画标注——用户自己打的字本来就是文本）。已用渲染已知中英文本的位图验收（两段全中）。

- **DPP 一键上板（0.6.9）**：`whiteboard` 工具新增 `from: "extract"`——把**上一条 pageExtract 结果**直接转成板（视图名说明 note + Markdown 表格，列 = 条目键并集排序、单元格截 80 字符防炸帧、40 行封顶），模型不必把抽取数据再抄一遍；title 缺省用视图名。spec §5.1 语义不变（仍是宿主写板，页面无权写板）。转换器纯函数进单测 harness；评估 E11 全链（demo 商店页 pageExtract → from:"extract" → note+table 出板）。

- **白板模板库（0.6.9）**：面板「+」菜单新增「从模板创建」——内置五套预置块组合（竞品对比/周报/流程复盘/会议纪要/SWOT），一键追加成板。模板即普通块数组；**分享复用既有 .board 导入/导出**（导出整板即可分享，不另设格式）。

- **悬浮球 v4：可定制触盘 + 拖拽投递**：① 触盘 2×2 槽位**八选四**（Agent 对话/语音/总结本页/白板/截图/翻译本页/任务计划/自定义提示词），设置 → 悬浮球四个选择器换槽（同能力换槽 = 两槽互换，永不丢能力），槽位与「自定义提示词」文本持久化（坏档回退 V3 定稿布局）；② **拖拽投递**——拖链接（URL）或网页选区（文本）到球上，球放大 + 强调环提示，松手打开 Agent 面板并以带上下文的提示起回合（链接 → "打开并阅读总结"；选区 → 原文随提示投喂，2000 字符封顶）。新钩子 `onSendPrompt`/`onScreenshot` 由 ContentView 注入；槽位解码器纯函数进单测 harness（410 项）。触盘/拖拽交互走查待用户实测。

- **白板演示模式（0.6.9 P1）**：面板工具条新增「演示」——逐块步进放映（复用同一双引擎渲染管线出单块 spec），底部 ←/→ 步进条 + Esc 退出；放映态不响应编辑，块仍保留原位。



## [v0.6.8] - 2026-10-06
### Added

- **白板同步域（第九类，opt-in 默认关，0.6.8）**：每会话一文档的 KV 域——client_id = HMAC(会话 UUID)、payload = 整板密文（服务端白名单 + 通用表）。三条新语义：① **image 块 data URI 不随同步传输**——collect 剥成占位符（截图数百 KB，服务端 payload ≤256KB），apply 按块 UUID 从本地板回填原图；② 板级更新时间随文档走（`replaceForSync` 不盖本地戳，LWW 裁决依据不漂移）；③ **拉取侧跨设备删除首次落地**——远端墓碑 payload 为 NULL，靠正向 HMAC 匹配本地会话 id 落地（decryptItems 跳过墓碑是八类平铺域的既有缺口，白板域是第一个做对的，其余域缺口记 ROADMAP）。显式清空落墓碑、容量淘汰不落（与历史域同口径）；单测 +12（进 harness），服务端 E2E `tools/wb-sync-e2e.sh` 4/4（白名单/push/墓碑/pull）。

- **Remote 完成通知**：Mac 在链路循环里检测回合 busy→idle 沿，往 controller lane 发 `turnDone` 帧（会话标题 + 回答摘要）；iOS 收到后发**本地**通知——iOS 对前台 app 默认不展示本地通知，"页面在前台就不打扰"即系统行为；本地通知仅进程存活时可达（app 被杀收不到是平台事实，不承诺推送）。通知权限在配对成功时懒请求。

- **Remote 长会话分页**：快照只发最近 100 条且每秒整体替换——更早的消息走独立帧：iOS「加载更早」→ `fetchEarlier`（携带当前最旧消息 id）→ Mac 从落盘会话取前 20 条（×800 字符，安全落在信箱 32KB 内）回 `earlierMessages`；iOS 存**侧缓冲**（按 id 去重、不参与快照替换、随会话切换清空）。Mac 消息映射抽成快照/分页共用 helper。

- **同步日志（设置 → Sync 诊断区块，0.6.8 P1）**：逐域累计 推送/拉取/冲突 条数，LWW 输掉给条目级记号（最近时间 + clientId 尾段）；待删墓碑数长期不为 0 = 该域同步持续失败的可见信号。随 UserDefaults 持久化。

### Changed

- **历史墓碑上限（0.6.8 P1）**：pendingDeletions 超 5000 淘汰最旧——同步裁决本会及时清空，上限只防"反复清空历史→同步失败"异常链路的无限累积；被淘汰的删除由服务端 90 天 TTL 收敛。

### Fixed

- **平铺同步域的跨设备删除补齐（0.6.8 P1，白板域交付时发现的真实缺口）**：远端墓碑 payload 为 NULL，`decryptItems` 直接跳过、本地也无匹配机制——设备 A 删的书签/快拨/阅读列表/历史条目在设备 B **从未被删过**。现在四个域的 apply 在合并后按正向 HMAC 匹配本端元素 id 落地墓碑：墓碑时间 ≥ 本地戳 → 删（同刻收敛）；本地戳更新 → 保留（下轮 push 复活）。书签树命中节点连**整棵子树**移除（父删时子不再"孤儿归位"复活成根）。

## [v0.6.7] - 2026-10-06
### Changed

- **统一日志新增重试路径诊断钩子**：上下文超限的"压缩减半重试"与终态 fail 两条路各留一行日志——E4 评估曾出现"错误匹配却未重试"的偶发（4 连挂后自愈、无法复现），此后统一日志可直接回答"重试路径走没走"。

### Fixed

- **白板连续调用不再乱序（0.6.7 评估扩面揪出的真 bug）**：whiteboard 归类为 `.readonly`（免审批直达），但 get/render/edit/delete 操作**同一块板**、有严格顺序语义——此前它会被并进只读工具**并行批**（withTaskGroup 并发执行），模型一条消息里「render 完接着 edit」会乱序竞态。现在顺序敏感的只读工具（orderSensitiveReadonly）不进批、保持串行，其余只读工具的并行加速不受影响。

### Added

- **评估集 E6（network-rules）转本地专属**：CI 上三次确定性超时（本地稳定全绿），归为环境性差异——默认 CI 跳过并标注，`EVAL_E6=1` 本地显式运行；诊断钩子（fixture 决策日志）保留。
- **DPP 逐动作放行（0.6.7 首项）**：pageAction 审批卡新增「Always on this site」——把「审批锚点 host × 动作名」持久化到 DPPActionApprovals（DiskStore），gate 侧同 host 同动作后续调用零审批（deny 策略仍前置；含 mcp 步骤的动作不参与本表——宿主侧能力不静默执行）。设置 → 隐私的 Cookie 三档与桥 `/dpp/action-approvals`（allow/list/revoke）管理面同步落地。与访问等级正交：outbound/danger 升级挡的是静默放行，用户的点名授权是显式选择。
- **DevTools「DPP」检查器页签（0.6.7）**：当前页协议声明的只读检查器——Profile/Page type/Content main/Sections/Ignore、Views 逐字段（DisclosureGroup 展开、类型标注）、Actions（effects: outbound 橙标 / danger 红标 / run 步骤预览）、Events（watch 选择器）、解析 Warnings；**已派发事件流**（PageEventHub 新增环形历史，cap 30）实时滚动。无声明页显示引导说明。
- **白板单文件 HTML 分享（0.6.7）**：白板面板新增「导出单文件 HTML」——零外部依赖的静态 viewer（note/table 排版渲染、mermaid/chart 呈现源码、image 内联 data URI），无 Desire 机器双击即可在任意浏览器打开；`WhiteboardHTMLExport` 纯函数生成（进单测 harness）。
- **三步首启引导（OnboardingFlowView）取代旧单屏**：① 选模型——端上模型卡（按 SystemLanguageModel availability 显隐）与 API Key 卡（直达 AI 设置）；② 隐私防护——广告/追踪拦截开关，绑定真实 ContentBlockerStore；③ 同步与个性化——同步入口 + 称呼/自定义指令；全部可跳过，完成写 `memory.onboardingCompleted`（面板不再显示）。导航统一收进自适应 footer（上一步/跳过/下一步·完成）；`finish()` 空输入不覆写既有个性化档案
- **旁路成本归账分账 + 成本感知路由 v1（0.6.7 P0 两项）**：① 旁路模型调用（标题/记忆整理/自评/reflect 工具）的用量在 token 总量之外**逐笔记账**（种类 + 实际模型，挂本回合尾助手消息随会话落盘），`AgentUsage.of`/`UsageStats.derive` 按各笔**自己的模型**定价——成本路由后旁路跑的模型 ≠ 主模型也算得对；统计页模型列表新增「旁路调用」行，`/agent/stats` 带 `bypassTokens`。② 设置 → AI 新增「Bypass Calls」档案选择器（桥 `GET|POST /ai/bypass-profile`）：标题/记忆整理走指定（便宜）模型，默认跟随对话；评审档案语义不变（评审者 ≠ 被评审者）。旁路偏好视图直接**注入内存档案**、不读盘——DiskStore writer 在评估/大会话负载下积压可达分钟级，靠盘上读刚建的档案会撞空（评估 E7 实测后修）。评估集新增 E7（bypass-routing）：fixture 逐请求记录 model，断言标题请求走旁路档案、主回合不受影响、统计按实际模型分账。
- **评估集 E8（whiteboard-contract）**：假 LLM 一条消息连发 10 个调用（7 个 whiteboard + screenshot + evidence append + get），按序断言全部 action 的成功文案与 Error: 契约分支（越界 edit / 缺 index / 移动越界）、读板闭环（编辑后 get 读回 `X-->Y`）、screenshot→evidence 引用链（image 块零 base64 回传、get 读出 `[image]` data URI 占位）。附：E4 失败时打印最终文本的探针，供偶发复现时定位。
- **工具结果摘要缓存 + getToolResult 重取句柄（0.6.7 P1 收官）**：超长工具结果（readFile 60KB 上限、大页面 executeJS 等）过去在 kept 轮次里**每轮原样重发**、独吃上下文——现在请求组装时替换为「600 字符头部 + 截断标记（含总长与 getToolResult 句柄）」，落盘与会话内存保持**全文**（面板/轨迹/历史不受影响）。新工具 `getToolResult(callId, offset, length)`（readonly 免审批）按句柄读回全文或任意切片，模型「先看摘要、需要再取」；上下文压力大的多工具回合墙钟与 token 双降。纯函数（`ContextCompaction.summarizingOversizedToolResults`）进单测 harness；评估 E9 全链断言（readFile 20KB → stub 里 END 哨兵不可见 → 按句柄尾部切片取回 → 哨兵可见）。









## [v0.6.6] - 2026-10-05
### Fixed

- **发现既有自动化 bug：`/responsive` 杀死桥 listener（未修，记录在案）**：POST /responsive（enabled=true）触发响应式装配后，桥 listener 对一切后续请求（含 /state）无响应直至 app 重启——stash 掉本批全部改动后在 HEAD 上同样复现（既有限制，非新引入）。**根因待查**（主 actor 存活——DSP-PING 探针有响应；listener accept/处理循环死）。影响面：仅自动化桥（UI 里的响应式模式正常），pixelRatio 的 E2E 断言因此受阻。
- **POST /responsive 挂死桥 listener（根因修复）**：响应载荷里的 **CGSize** 无法被 NSJSONSerialization 序列化——ObjC 异常穿 async 帧把主 actor 打成僵尸态（已知事故模式第 3 例），桥对一切后续请求无响应。修复：size 序列化为 width/height 字典；配置变更移入异步 Task（响应先回、UI 变更随后）。E2E：/responsive 不再挂、dpr 覆写 2→3→还原 2 全程桥存活。


### Added

- **会话级网络拦截（0.6.6 spike 收敛）**：InterceptStore 新增 `sessionRules`（不持久化，app 退出即消失）——Agent `networkRules` 工具（add/list/clear）与桥 `POST /intercept/session/add|clear` 可为自动化任务临时屏蔽坏分析器/重定向 CDN，不污染用户过滤列表。**spike 结论（独立宿主双验证）**：① 主框架 **block 生效**但导航静默终止（无 didFail/didCommit，页面停旧渲染——marker 法断言）；② 主框架 **redirect 不生效**（WebKit 限制，工具描述已标注）；③ 工具清单/`GET /intercept` 带 session 标记。
- **pixelRatio 模拟生效（0.6.6 响应式收尾）**：`PixelRatioOverride` 覆写 `window.devicePixelRatio`（defineProperty 可配置、保存原描述符可还原）——此前 ResponsiveConfig.pixelRatio 只是工具栏文案（"@2x"），页面 JS 从未读到模拟值。接线：响应式启用时 apply、退出时还原、bar 上 DPR 步进菜单（1/2/3x）+ onChange 实时调整、`/responsive` 桥加 pixelRatio 参数。
- **DevTools Network 会话拦截入口**：请求右键菜单新增「Block This URL (Session)」——走 0.6.6 的会话规则（不进用户过滤列表、app 退出即消失），命中写 Console 日志（⛔ 前缀）供对账。
- **评估集扩面（E6 network-rules）**：agent-eval 新增会话拦截用例——networkRules(add) 被调用、工具结果确认会话规则、无 threwError、/intercept 的 sessionRules 在场，清理自动执行；评估 24/24。





## [v0.6.5] - 2026-10-05
### Added

- **Reader TTS 朗读（0.6.5 首项）**：阅读模式工具条新增朗读按钮——AVSpeechSynthesizer 端上合成（零费用、数据不出机），CJK 占比自动选 zh-CN/en-US voice，暂停/继续/停止三态；离开阅读模式自动停止（onDisappear），通知 "readerSpeechStop" 可全局停。批量编辑教训重申：本轮 ReaderView 的按钮注入用 python 脚本误删 Back 按钮内部结构——构建前 git diff 抓到，Edit 工具重做。
- **划词工具条补全（0.6.5）**：SelectionAIBar 新增「搜索」「复制」——搜索与右键"搜索…"同管线（URL 形文本直达、其余走默认引擎，后台打开偏好生效），复制进剪贴板；浮条现有七动作（搜索/复制/解释/翻译/问 Agent/高亮×4）。构造拆出 `selectionAIBar(_:)` 方法（闭包加到 6 个后 body 内表达式 type-check 超时，onLearnReason 同款先例）。
- **视频速度控制（0.6.5）**：video-speed.js 页面桥（atDocumentEnd, page world）——`__desireVideoSpeed.set(rate)` 应用到当前与未来所有媒体元素（MutationObserver 保持新元素，preservePitch 恒真），rate≠1 时右下角徽章 8s 淡出；页面右键新增「Video Speed」子菜单（0.5–3x 六档）；桥 `POST /video-speed`（Agent/自动化同权，钳制 0.25–3）。E2E：设 1.5 → 元素读回 1.5、新建元素继承、10 钳到 3、恢复 1x。
- **Cookie 弹窗自动处理（0.6.5）**：cookie-banner-guard.js（atDocumentEnd, page world）按 CMP 词表（OneTrust/CookieBot/Complianz/Usercentrics + cookie/banner/gdpr 关键词）识别同意弹窗，按设置偏好自动点击「拒绝全部/接受全部」（设置 → 隐私三档：关/全拒/全受，默认关；对新页面加载生效）；MutationObserver 8s 窗口兜底 CMP 懒加载，每页一次机会防循环；命中走 toast 通道（「Cookie 弹窗已拒绝（Reject all）」）。E2E：OneTrust fixture 的 Reject all 按钮被自动点击。**诚实口径**：自绘非标按钮可能漏——漏了当没这功能。





## [v0.6.4] - 2026-10-05
### Added

- **性能优化四件套（0.6.4 首批）**：① **渲染进程崩溃自愈**——`webViewWebContentProcessDidTerminate` 自动重载（10s 节流防崩溃循环），内容区橙色提示条「页面已自动恢复」，didCommit 清除；此前崩溃 = 白屏无提示。② **挂起/唤醒事件日志**——挂起巡检与恢复写 unified log（tabs 分类），内存压力/时长阈值的生效过程可对账。③ **启动分段打点常驻化**——app init → didFinishLaunching → 首窗内容三相位 unified log（探针实测 0/475/517ms，桥就绪 0.82s）。④ **`scripts/perf-launch.sh` 启动探针**——进程启动→桥就绪计时 + 阈值退出码（默认 5s，供本地/CI 门禁）。
- **大页面守护（0.6.4 第二批）**：page-perf.js 每 5s 上报 DOM 节点数 + long task 计数（PerformanceObserver buffered）——WebKit 无公开 per-tab 内存 API，节点数为约定代理指标（诚实口径）。挂起巡检新增分支：后台标签 >25_000 节点即挂起（豁免集与闲置分支一致），切回自动恢复；标签右键新增「Copy Performance Snapshot」（DOM/long task/挂起态纯文本）；`GET /state` 每标签补 `suspended`/`domNodes`。E2E：26k 节点后台标签在巡检后被挂起、切回自动恢复（domNodes=26004 断言）。
- **DevTools「Performance」页签（0.6.4 第三批）**：轻量只读——DOM 节点数（超 25k 阈值橙色警示）/ long task 计数与累计耗时 / 挂起状态，数据来自 page-perf.js 上报；不做 flame graph（Web Inspector 自带的重活不重复，见路线图）。
- **0.6.4 收尾**：大页面守护接入设置（General「Large Page Guard」开关，默认开，豁免口径写在副标题）；发版冒烟阶段新增启动→桥就绪计时报告（>10s 记警告不拦发版——首次启动含会话恢复，数值供版本间对账）。




### Fixed

- **0.6.3 发版闸门拦截一条 Release 警告**：TabAudioControl 的 `try? await` 打在同步 evaluateJavaScript 上（Release 配置下 WKWebView 无 async 重载推导）——改 withCheckedContinuation 包装。


## [v0.6.3] - 2026-10-05
### Added

- **站点静音升级为劫持式（0.6.3 首项）**：原实现是逐元素一次性 `e.muted = true`——视频站播放器 1.5s 后自己取消静音就破功。现 documentStart 注入 page world 的 `HTMLMediaElement.muted/volume` 劫持（getter 分层：强制档恒 0 音量、非强制放行站点值），运行时开关 + MutationObserver 兜底迟到元素；独立宿主 spike 验证 round-trip（强制后站点 set false 读回 1、解除读回 0）。**Tab 挂起巡检新增豁免：Agent 正在操作的标签**（长任务的页面动作被挂起=腰斩）。
- **链接"在后台打开"偏好（0.6.3）**：设置 → 通用新增开关——开启后 ⌘点击/中键开新标签**不切换**（`addTab(makeActive:)` 只控选中态，插入位置随既有偏好）；默认关。真实站点的 E2E 驱动（中键注入）受 data: URL 限制待补，逻辑面（两处链接打开点 + 设置读写）已接通。
- **垂直标签栏（0.6.3 压轴）**：设置 → 通用「Vertical Tab Bar」开关——侧栏形态的标签列表（全高、HSplitView 分隔条可拖、宽度持久化；窄于 120pt 自动收成图标列），固定/普通分区、组色点、静音/播放状态内联、拖拽排序（原生 onMove → moveTab）、右键动作集与顶部栏同源；顺序即 `tabs` 数组顺序（与 `/state`、顶部栏一致）。站点整屏时侧栏随 chrome 收起。




## [v0.6.2] - 2026-10-05
### Fixed

- **⌘N / newWindow 静默失效（多窗口联动 E2E 抓到的既有 bug）**：带值 `WindowGroup(for: UUID.self)` 的 `openWindow` 必须用 `id:value:` 重载且 **value 传真 UUID**——id 单参重载与 `value: nil` 都是静默 no-op（新窗开不出来，桥 newWindow、CommandBus 路径全灭）。传真 UUID 直达新会话（等价 onAppear 的 mint 路径）。双窗 E2E 验收：桥按 window 参数分别 send，两窗各自会话零串台、conversationId 独立。

### Added

- **回合中检查点保存**：每个工具结果写入会话时立即落盘并冲盘（`checkpointSave` = save + `DiskStore.flushSync`，含并行批与拒绝结果）——此前只在回合开工/结束落盘，中途强杀会丢掉整段工具结果，恢复时模型只看到 "[interrupted]" 占位；现在恢复后模型能看到强杀前已完成的每一步。配套桥端点 `POST /agent/open`（把指定会话装载进活跃面板——强杀后面板自动还原的不一定是被打断的那个会话，先 open 再 resume）。
- **崩溃恢复提示**：启动时读干净退出标志（正常退出置位、启动即清除）——上次异常退出（崩溃/强杀）时提示"标签与会话已尽量恢复，被中断的回合在会话顶部有「继续」入口"；automation 模式只记日志不弹窗（E2E 友好）。
- **多窗口 Agent 联动 v1（部分）**：会话历史列表新增跨窗徽标（对话正被哪个窗口装载、是否运行中，2s 轻刷新）与右键「在新窗口打开」（开新窗并按会话注册差集装载对话）；桥 `GET /agent/windows` 每窗补 `conversationId`/`hasInterruptedTurn`（双窗互不串台的断言面）。**顺带修掉既有 bug ⌘N/newWindow 静默失效**（见 Fixed：带值 WindowGroup 的 openWindow 需传真 UUID）。
- **Agent 可靠性三连（0.6.2 深化）**：① **流式检查点**——最终回答的流式写回按 3s 节流落盘，长回答打一半强杀不再丢已流出正文（恢复时完整保留）；② **落盘副本现脱敏**——saveCurrentConversation 的副本层对当前回合 assistant 文本先 `SecretRedactor` 再写（流式检查点让保存高频化后，磁盘任何时刻都不该有未脱敏原文；内存不动，回合收尾的 redactTurnSecrets 才触发 UI 更新）；③ **deliveryTarget 跟随 key window**——此前只有"最新创建者接管"，切回旧窗后语音/定时/无 window 桥调用仍打到新窗会话（didBecomeKey 通知重绑，Cmd+` 切窗实测翻转）。





## [v0.6.1] - 2026-10-05
### Fixed

- **远程快照超中继单条上限静默失败（E2E 抓到）**：remote 信箱单条 32KB，长会话快照（100 条 × 2000 字符 + 多图）编码后超限被服务器 422 拒收——手机端永远停在旧快照且无提示。现在快照带 22K 字符预算逐级降级：全量 → 16 条短文（保截图预览）→ 丢预览 → 只留状态与白板，任何会话长度都能发出有效帧。

### Added

- **白板截图上板不再回传 base64（evidence 引用）**：image 块新增 `evidence` 字段（`"last"` = 本会话最近一张 screenshot/screenshotElement 结果，或显式 toolCallId），宿主侧从会话消息就地解析成 data URI——此前模型要把几 MB 的 base64 原样塞进 whiteboard 参数（纯 token 灾难）；解析失败带明确 Error（"call screenshot first"）。桥 `POST /whiteboard` 同一解析器。
- **白板撤销/重做**：store 级快照栈（每会话就近恢复，上限 50，不持久化），覆盖面板编辑**和 Agent 写入**——Agent 误 clear 也救得回；面板工具条 ⮌/⮭ 按钮（空栈禁用）+ 窗口级 ⌘Z/⇧⌘Z（重命名输入框编辑中放行给系统）；桥 `POST /whiteboard` 新增 `undo`/`redo` 动作（自动化同权）。
- **白板工具 `insert` 动作 + chart 块自定义高度**：`insert`（可选 1-based `index`，缺省=末尾）把块插到指定位置——补齐"逐块精确组装"的最后一块（get/edit/delete/move/insert 全了）；chart 块新增 `height` 字段（px，钳制 120-800，缺省 320；可选解码向后兼容旧 .board/落盘），高个子的图表不再被压扁。桥与工具同权；`insertingBlocks`/高度钳制进单测。
- **白板 Markdown 导出**：`WhiteboardSpec.markdownExport()` 纯函数（mermaid/chart 围栏化、note/table 原文、image 内联 data URI），面板「导出 Markdown」按钮 + 桥 `GET /whiteboard?format=markdown`——白板内容从此可贴进任何 Markdown 工具（文档/issue/笔记）。
- **Desire Remote 对齐白板与截图（双端）**：Mac 快照新增 `board` 帧（当前会话白板：标题 + 逐块类型/标题/200 字符预览/长度，**不带 base64**），iPhone 聊天页顶部出现白板条（块清单实时跟随，编辑仍在桌面）；截图类工具结果不再发 2000 字符的 base64 乱码碎片——改为「最近一张」降采样 JPEG 预览（预算 12K，四档自适应）+ 原始大小，iPhone 端直接渲染成图；whiteboard 工具消息收敛为轻提示 chip。





### Changed

- **仓库重组**：主浏览器 Xcode 工程移入 `apps/macos/`（`Desire.xcodeproj` + `Desire/` 源码相对布局原样保留，pbxproj/entitlements/Info.plist 零改动），与 `apps/ios/`（Desire Remote）平台对称，后续可按需扩展 `apps/android/`；`crates/`（rust 后端）留仓库根。同步更新 ci.yml/release.yml/release.sh/tests(run.sh SOURCES)/README 架构树/AGENTS.md 结构区；历史 docs 里的旧路径按当时记录保留不追溯。


## [v0.6.0] - 2026-10-04
### Added

- **会话历史显式多选**：头部「选择」按钮（行首出现勾选圈，点行=切换选中而非打开，Esc 或「完成」退出）+ 行右键菜单「选择」项。此前批量选择只能靠不可发现的 ⌘/⇧-点击；普通 ⌘-点多选仍可用。
- **DPP 演示场重建为可下单的迷你商店**：API 新增公开端点 `/demo/products|cart|orders`（CORS 收敛）：真实购物车与结账流程、L3 SDK `desire.expose()` 声明（类型化 price/number 字段）、购物车空态信号、SKU 选择器模板的 `add-to-cart`、`checkout`/`clear-cart` 标注 `effects: "outbound"`（审批流演示）、`order-placed` 事件（DOM watch + SDK `emit` 双通道）；演示 API 不可达时回退只读离线模式。
- **DPP 演示场 IM 游乐场 + 演示态落 MySQL（多实例正确性）**：`/demo/im/`（客服关键词、招聘面试两个机器人场景）+ 公开端点 `GET /demo/im/channels|messages`、`POST /demo/im/messages`；页面从纯轮询升级为 WebSocket `/demo/im/ws` 按访客订阅 Redis PubSub（服务端 20s ping 保活、连接无状态任意实例可投递），未配置 Redis 时服务端 no-op、2.5s 轮询兜底（设计内降级，与远程控制同款）。购物车/订单/IM 消息全部迁入迁移 0011/0012——API 按 nginx 轮询多实例部署（无 sticky），进程内状态会把访客的购物车劈到两个实例；结账走 `FOR UPDATE` 事务（并发不能双花），IM 会话按访客隔离（`channel` + `X-Demo-Client`）。
- **Agent 专属 DPP 配置面**：AI 设置新增「DPP 协议」区块（解析总开关、提示注入开关、未配置站点的默认事件级别、逐站点模式管理）+ 桥端点 `GET|POST /dpp/config`——此前事件级别只能 `/dpp/mode`、提示永远注入、解析无法关闭。
- **DPP 演示场论坛**：`/demo/forum/` 发帖/点赞/评论（迁移 0013，点赞按访客去重、计数由行计算），演示内容创建类动作（`new-post` 走 `effects: "outbound"`、`like-post`/`comment` 用 ID 模板选择器）、数字 `id` 视图字段、轮询 diff 派发 `forum-activity` 事件；卡片 DOM 增量更新——3.5s 轮询不清掉打开的评论区或写一半的草稿。
- **DPP 引导落地**：工具栏 DPP 徽标改为按钮——弹层显示页面声明摘要（views/actions/events 计数）、逐站点事件级别分段（关/草稿/自动）、提示注入开关；被抑制事件的 toast 带「为本站开启」当场切 draft——遇到 DPP 站即引导开启，而不是只指路设置页。
- **DPP 演示场扩到十场景**：booking（迁移 0014：槽位可用性 `bool` 视图字段、日期型预订、多参数 `book` 动作唯一约束拦双订回 409）、news（确定性合成文章 + 视图级 `pagination: {type: "paged"}` 使 `pageExtract(all)` 自动跨页收集；末页**移除**下一页按钮而非禁用——收集器以选择器消失为停）、dashboard（聚合其他场景真实表格，演示 `busy`/`error` 信号与 `stats-updated` 事件）、onboarding 向导（三步 hash 路由 SPA 每步换声明，dpp-route-watch 重解析接管）、审核台（操作论坛真实帖：隐藏/恢复/删除，删除标 `danger: true` 最强审批门）、商品详情页（shadow DOM `>>>` 选择器 + 同源 iframe）、遗留页（零改造 L0：纯 schema.org JSON-LD potentialAction 映射动作）；站点级 `/.well-known/desire.json` 声明整个演示域，well-known 合并对每个页面生效。
- **协议 §4.3.1 `content.sections`**：命名内容区域（语义名 → 选择器），Agent 经 `getPageText(section:)` 只读单区域而非整页（未知区域报错并列出可用名单，不瞎猜）；§4.2 新增 `stable` 信号（「数据就绪」区别于 `ready` 首帧渲染——navigate 在 ready 后继续等 stable，模型不再读骨架屏）；§4.3.2 固化表格数据声明约定（行=条目、列=类型化 `td:nth-child` 字段）。容错解码同收嵌套（well-known 原文）与拍平形态，非法值丢弃记 warnings。全部在 `/demo/guide/` 帮助中心页演示。
- **内置白板（一期）**：专用白板窗口吃结构化块——Mermaid（思维导图/流程图/时序图，vendored mermaid 11）与 ECharts（柱/线/饼，vendored echarts 5）+ Markdown 便签，零 CDN。新 `whiteboard` Agent 工具（render/append/clear），面板跟随活跃会话、导出 PNG；入口：Agent 面板头部调色盘 / ⌘ 菜单 "Show Whiteboard" / `POST /command toggleWhiteboard`；板按会话分存（同任务计划）。
- **白板入口与渲染加固**：`GET /whiteboard` 桥端点与 `panel/snapshot?name=whiteboard` 离屏卡供断言；修复 spec 推送落在 loadHTMLString 完成前的 about:blank 文档（板永远空且无报错）——推送等文档落地；渲染统计进统一日志作硬证据。
- **白板二期**：跨重启持久化（DiskStore 按会话 map、上限 24 块板）、逐块管理（hover 工具条上移/下移/删除/编辑源码，保存经 store 全量重渲）、新 `table` 块（markdown 表格渲染成真表格，Agent 工具类型同步扩展）、块清单快照端点。
- **白板 2.5 期**：Agent 消息里的 mermaid 代码围栏内联渲染成真图（共享隐藏 webview 渲染服务、按源码缓存 SVG/图片、失败回退代码原文、一键「投到白板」）；面板支持手动加块（四类模板进源码编辑）、`.board` JSON 导出与追加导入；新增共享 MermaidRenderService（隐藏 webview、串行队列、FNV 键缓存）。
- **网页选区 → 白板**：右键选中文本出现「加入白板」（与"搜索所选"同管线），浏览器命令 `addSelectionToWhiteboard`（菜单+桥）取当前标签选区追加为带来源的 note 块并开面板。
- **.board 文件关联**：注册双击打开（`me.siwi.Desire.board` conforms public.json），打开即导入为活跃会话的白板（无活跃会话落默认板）；面板标题点击重命名。
- **DPP × 白板约定（规范 §5.1）**：页面无需新原语——声明的 views 可被 Agent 抽取并渲染到宿主白板（本地双引擎）；页面只能经自由文本 `context.visualization` 提示**建议**（白板属于用户，页面无权写入）；dashboard 演示全流程。
- **全局悬浮球（一期）**：贴浏览器窗口边缘的非激活子面板，窗口内任意拖动、松手 spring 吸附最近边缘并持久化；呼吸动画、hover 放大、点击展开操作条（开 Agent 面板、语音输入带实时转写胶囊自动发送、页面总结、白板）；透明区域点击穿透到下层网页（自绘 hosting-view hitTest）。开关：Agent 面板头部 / 菜单 / `POST /command toggleAgentBall`。
- **悬浮球二期（设置与手势）**：AI 设置新增「悬浮球」开关（全窗口跟随、球回到最近活跃窗口）、右键菜单（重置位置到默认边缘位/隐藏）、拖动倾斜——球随水平拖速侧倾、松手回正。
- **悬浮球二期（感知与交互）**：2s 轮询驱动忙碌进度环与元素全屏（视频）自动隐藏/退出恢复——球的子面板原本会垫在全屏内容窗之后但盖住视频；双击直达语音输入；尺寸选择（小/中/大）进 AI 设置；`/agentball` 报 agentBusy 与 hiddenForFullscreen。
- **悬浮球三期**：回复就绪徽章（面板关闭时 Agent 完成，球上绿勾闪现）、iOS 式点外收起（条外点击收起、条内点击照常传给按钮）、球不再渲染成过大的透明板——视图与面板尺寸严格跟随展开状态。
- 悬浮球重构为浏览器窗口内覆盖层（AgentBallOverlay）：`.glassEffect` 在主窗内可采样网页内容，呈现真实 iOS 26 液态玻璃（独立透明 NSPanel 采样不到跨进程背景，玻璃退化实心灰——两轮实拍定案）；窗口内 SwiftUI 手势完整：拖动任意位置（命名坐标空间修半速）、松手 spring 吸附最近左右缘并持久化、单击开合操作条、双击语音、右键菜单（重置位置/隐藏）；Agent 忙碌进度环 + 回复完成徽章 + 语音实时转写条
- **聊天内嵌白板卡（2026-10-04 用户定案）**：whiteboard 工具**不再自动弹面板**——每条 whiteboard 工具消息在聊天里直接渲染实时板（与面板同一双引擎管线：Mermaid/ECharts/表格/便签），卡上「打开白板」管编辑导出。深化：**只有最新一张卡默认展开**实时预览、旧卡折叠成一行按需展开（每张卡各挂一个 WebKit 视图且都显示同一块当前板）；预览高度按内容自适应（webview 上报、上限 520pt），替代固定 300pt 裁切 320px 图表块的旧框。
- **白板：Agent 读板闭环 + image 块**：`whiteboard` 工具新增 `get` 动作（逐块清单回读给模型，超长内容截断、image 只报大小）——"读板→改图"的迭代不再盲写；render/append 的返回附带单行块摘要（模型不调 get 也知道板上有什么）；新 `image` 块类型（`data:image/` URI，截图上板图文混排；拒远程 URL 防外链依赖，单图上限 ~8MB）；note 便签支持 `[链接](url)`，点击经 whiteboardLink 消息在浏览器新标签打开——白板 webview 自身在 loadHTMLString 落地后一切导航被护栏取消、window.open 返回 nil（误点不再把整板打跑）；块解析收口 `WhiteboardBlock.make(from:)`（工具与桥共用，content 接受字符串或 JSON 对象）；append 增设 60 块板容量护栏；桥新增 `POST /whiteboard`（render/append/clear/get 与工具同权，可指定 conversationId）+ `GET /whiteboard` 每块附 200 字符预览。
- **白板：Agent 单块精细编辑**：`whiteboard` 工具新增 `edit`/`delete`/`move` 动作（1-based 块号，与 `get` 回读编号一致；edit 的 content 接受字符串或 JSON 对象）——修改单块不再重发整板（image 块的 data URI 特别吃 token），"读板→改一块"的迭代闭环补完；桥 `POST /whiteboard` 同步支持三个动作。
- **白板离屏成图管线（BoardRenderService）**：`/panel/snapshot?name=whiteboard` 从"块清单卡"升级为**真成图**——隐藏 WKWebView 跑与面板同一份 pageHTML 双引擎，串行渲染整板、全内容高 takeSnapshot（按 spec 内容+宽度哈希缓存，宽度可通过 `?w=` 指定），E2E 首次拿到像素级成图证据（返回新增 `rendered`/`errors` 字段；渲染失败回退块清单卡并带 `fallback: "block-card"` 标记）。
- **白板块拖拽排序**：块工具条新增 ⠿ 手柄（按住才置 draggable，不破坏便签文本选择），drop 目标块即新位置，经 `whiteboardEdit` 通道 `reorder`（index=原位置、delta=目标位置）落到新纯函数 `WhiteboardSpec.reorderingBlock(from:to:)`；拖拽视觉反馈（半透明 + 虚线落点框），增量渲染下其余块节点复用不闪。





### Changed

- 悬浮球定稿 V3「辅佐触盘」（三方向原型评审后拍板，原型 design/agent-ball/prototype-v1.html）：点球弹出 2×2 径向液态玻璃触盘（大圆按钮依次弹入、热区大、盲点得中），球图标切换 ✕，点触盘外任意处收起，录音时触盘内附实时转写条，语音发出后球旁弹"已发送"胶囊；吸收并行润色的克制口径（无呼吸/无旋转环，忙碌=静态强调环，悬停=轻微放大+brightness，触盘悬停填强调色）。修位置竞态：overlay 冷启动挂载时 GeometryReader 尚在布局链（0×0→900×600→真实尺寸），播种的球心在真实窗口下偏到页面中间（玻璃球"隐身"在深色页面）——球心改为永远由持久化 (edge, offsetFraction)+当前窗口尺寸推导、拖动期间才用临时坐标，位置类竞态整类消除
- **白板渲染改增量**：每次 spec 推送不再整板重建——内容未变的块直接复用 DOM 节点（ECharts 实例保留不 dispose 重建、Mermaid SVG/图片不重渲），append 与单块编辑不再整板闪烁；被丢弃节点才释放图表实例。编辑态节点与带错误的节点永不复用（保证同内容重试是真渲染）。
- **白板打磨包**：`.board` 导入在当前板非空时询问「追加/替换」（此前只能追加，想替换得先手动清空）；image 块不再提供"编辑源码"按钮（万字符 base64 进 textarea 没有意义，删除/移动仍可用）；桥 `GET /whiteboard` 支持 `?conversationId=` 指定会话与 `?format=readout`（返回模型 `get` 动作所见文本，断言"模型看到什么"用）。



### Fixed

- **设置页服务编辑器丢模型选择器**：双协议重构删了 `draftModelPicker` 行没加回——原位恢复：下拉 = 服务自带模型清单 + 已拉取模型，保留手动输入兜底。
- **「测试连接」误报超时**：改为镜像真实聊天请求（流式 body + 档案自定义请求头 + 按协议补全端点：OpenAI `/chat/completions` vs Anthropic `/v1/messages`），连通性按服务端首个流式行判定而非等完整非流式生成——非流式路径慢的网关（如 AMD Radeon）不再在聊天正常时谎报 15s 超时。
- **31 个字符串目录键补全翻译**：构建自动抽取产生的未翻译骨架（MCP stdio/HTTP 传输、DPP 徽标、AI 自动拦截 toast、PDF/播放器菜单、成本路由等）补齐 en/zh-Hans/zh-Hant，目录恢复三语全覆盖。
- **白板 PNG 导出可能空白**：cacheDisplay 拍 WKWebView 合成层不可靠——改为 takeSnapshot 按 `document.body.scrollHeight` 取全文档区域（超出视口的部分 WebKit 会照常渲染，长板不再被裁成一屏），失败回退 cacheDisplay。
- **白板面板块工具条"上移/下移/删除"自二期起无效（潜伏 bug）**：按钮闭包调用了 `post(...)`——那是渲染统计函数（发往 whiteboardRender 通道），编辑回传应走 `postEdit`（whiteboardEdit 通道），所以只有"编辑源码"真正生效过。改为 #board 事件委托 + 按钮只带 data-action、块编号读 `.block` 的 dataset.index（增量渲染复用节点后编号以 data 属性为准）。
- **白板面板块工具条从未在 app 里生效（接线缺失）**：`WhiteboardPanelView` 渲染 `WhiteboardWebView` 时一直没传 `onEdit`——工具条的移动/删除/编辑源码回传到 Coordinator 后落在 nil 上（二期 E2E 只在探针层验了 JS 流程，没验 app 接线）。现面板持有 onEdit 并把 move/delete/edit 落到 store.apply；聊天内嵌卡保持只读预览不受影响。
- **聊天内白板卡从未显示过（chip 化吞掉工具消息，用户实测抓到）**：`chipToolIds` 把 assistant 的**全部** toolCalls id 收进去、消息列表对 chip 化的工具消息一律 EmptyView——whiteboard 的结果消息因此永远不渲染，白板卡（内嵌实时板 + 全部深化）只在数据链路层存在过；用户截图里的 "whiteboard 39ms" 行其实是 assistant 气泡里的 ToolCallList chip。修 = chips 生成排除 whiteboard 调用 + ToolCallList 同步过滤（避免 chip 行与卡片双显）。教训：桥/探针 E2E 只能验数据链路，UI 呈现必须真截图目视。
- **聊天内白板卡缺水平边距**：卡片外层 HStack 没有像 AssistantBubble/ToolBubble 一样的 `.padding(.horizontal, 12)`——板预览贴死面板右缘（用户实拍反馈）。






## [v0.5.9] - 2026-10-03
### Added

DPP 实测反馈四项改进（来自产品页 DPP 的真实 Agent 会话复盘）：① `pageAction` 动作完成带导航反馈（click 触发跳转时返回 "→ navigated to …"，此前模型点完不知道页面已换、下一动作在新区报错）；动作找不到时错误信息带当前 URL 并提示 switchTab；② `pageExtract` 文本字段折叠连续空白（HTML 源码换行曾以 `\n` 脏数据进入抽取结果）；③ `getPageSnapshot`/`readTab` 在 DPP 声明页前置提示结构化通道（模型在翻译/总结类任务会跳过 pageProtocol——提示跟到最常用工具上；且 hint 必须前置，工具消息统一 prefix(8000)，尾部追加会被截断剪掉——实测）；④ `findAdCandidates` 候选补 class/id/position/zIndex 字段（此前模型要为"确认选择器"多发 3-4 轮 executeJS）。
DPP 增强（第五批）：① **SPA 路由变化全级重解析**——新增 dpp-route-watch.js（页面世界 documentStart）包装 history.pushState/replaceState 并监听 popstate/hashchange，经 desireProtocolControl 触发 250ms 防抖重解析（此前只有 L3 SDK 的 expose 通知；SPA 重排后 L1 锚点与声明缓存随之刷新）；② **precondition 轮询等待**——前置条件 3s 内轮询（水合中的页面不再秒判失败）；③ **`ignore` 正文文本扣减**——getPageText 的 contentMain 路径与 getPageSnapshot 的正文均剔除噪音子树（clone 剔除 + 块级换行，无声明时保留 innerText 快路径）；④ **pageProtocol 列出事件**（"auto-monitored" 行，模型知道哪些事件在自动监视）；⑤ **getNetworkLog 原生化**——改读 DevToolsStore（BrowserToolSurface 新增 devToolsStore），页面世界 network-tools 只剩 WaitForNetworkIdle。
**DPP 协议设计层升级（v1.1）**：① 规范新增 §4.0 版本与演进（major/minor 语义、消费者忽略未知字段、新能力"存在即启用"、容错解码为第一原则）+ P7 容错演进 / P8 求值隔离两条设计原则 + §4.7 站点级声明完整行为表（拉取条件/同源传输/缓存/合并/页面地图/安全边界）；② **profile 运行时化**——解析并透传给 Agent（pageProtocol 工具 / page_context / `/protocol/inspect`），站点级 `pages` 页面地图按路径回退补全（精确或 `前缀*`，长前缀优先），§5 各 profile 补**必选原语契约表**；③ **自检工具闭环**——`docs/dpp-schema.json`（JSON Schema 2020-12）+ `tools/dpp-validate.py`（零依赖命令行校验，schema 规则之上提前预警运行时陷阱：未知 run 操作、空选择器、outbound 未标 danger、events `on` 被忽略等）；SDK `desire.validate()` 增加 profile 契约检查；默认提示词补 profile 语义指引。E2E：/im 自声明 chat + well-known 页面地图 forms 双路径断言（upload 套件 9 项）。
DPP 第六批增强：① **类型化字段**（§4.3）——views 的字段支持对象形态 `{"selector": ".price", "attr": "href", "type": "price"}`，抽取时强转：`number/price`（price 剔除货币符号与千分位：`¥1,299.90` → 1299.9）、`url`（相对转绝对）、`date`（ISO 8601）、`bool`（存在即真）；转换失败回退原始字符串（宁可不转不可丢数据）；E2E 实测 `"price":1299.9` 数字落盘；② **事件回合带协议摘要**——事件触发时把页面声明的 `views [thread]; actions [send-message]` 附进 prompt，模型不必先探索就知道用 pageExtract/pageAction 响应；③ **动作参数类型校验**（声明 number/boolean 的参数命中即失败，模型自查）；④ 规范清理：chat 示例的 `waits` 占位换成 `waitFor` 步骤；Schema/校验器同步类型化字段（未知 type 预警）。
DPP 生态与可见性（建议落地批）：① **schema.org potentialAction 消费**（L0 扩展）——JSON-LD 里的 potentialAction（SearchAction/ViewAction 等）自动映射为 DPP 动作：@type 去 Action 后缀即动作名、URL target（含 {占位符}）映射为 navigate 步骤 + params；与 llms.txt 互补（llms.txt 管内容发现、DPP 管能力发现）；② pageAction DSL 新增 **navigate 操作**（URL 模板填充 + 主框架等待 ≤8s）；③ **事件同意模型**——默认档改为 off（事件自动唤起智能体消耗 token，不应在用户不知情时发生），首次遭遇被抑制事件时 toast 提示一次（"通知权限"式同意），规范 §4.5 同步 consent 语义；④ **DPP 徽标**——当前页声明协议时工具栏显示 DPP 标记（自观察 BrowserState 的独立子视图，不影响工具栏重绘链）；⑤ **在线演示页** website/demo/（L2 声明 + 类型化字段 + 事件按钮 + ignore 展示，dpp-validate 零警告），产品页/llms.txt 挂链接。
DPP 第七批增强（四项收官）：① **MCP 联动**——动作 run 支持 `{"mcp": {"server": …, "tool": …, "args": …}}` 步骤（桥接名与 MCPStore.bridgedToolName 同式）；含 mcp 步骤的动作强制升级 dangerous 逐次审批（页面经 DPP 请求**宿主侧能力**，不得静默执行）；② **views.empty 空态信号**——0 条目且空态选择器命中时明确告知"合法空列表"（区分于抽取失败，模型不必盲目重试）；③ **L1 扫描进 shadow DOM**——解析器递归收集 open shadowRoot，跨边界元素生成 `>>>` 路径（__desireQueryAll 求值）；④ **well-known auth 登录指引**——`auth` 自由键值解析透出（pageProtocol），Agent 遇登录墙据此引导用户（不自动填凭据）；Schema/校验器同步。






### Fixed

DPP 解析器：`content.ignore`（规范 §4.1 规定位于 content 对象内）此前被静默丢弃——normalize 只读顶层 `ignore` 键。产品页接入 DPP 的自检（用真实解析器解析 website/index.html）抓到；现优先读顶层、回退 content 内。
DPP 审批卡展示 run 步骤原文（此前只有页面写的 description——声明与实际动作的一致性无法核验）；DPP context 注入 prompt 时改用**显式不可信引用框**（UNTRUSTED 标注 + BEGIN/END 包裹——context 的设计目的就是进入 prompt，也是最直接的注入面，弱模型可能把页面写的"规则"当指令执行）。



## [v0.5.8] - 2026-10-03
### Added

DPP pageAction 审批时空一致性：闸门记录审批时的页面 host，执行时复核——审批之后页面已导航（同名动作会换页执行）则拒绝并要求重新审批。事件策略纯逻辑抽为 PageEventPolicy 进单测（限频滑窗/提示词/三档校验，290 项全过）；L1 解析前清理上次解析残留的锚点属性（SPA 同文档重解析的选择器复用风险）+ 静默跳过的容器记入 warnings。
**Agent 工具求值全面迁入隔离 content world（desireAgentTools）**：dom-tools.js 向页面世界与隔离世界双份注入，`callAsync`/`eval` 帮手默认隔离世界——页面覆盖页面世界的同名函数或猴补 DOM 原型不再影响 Agent 的查询与动作目标（DPP 部分上一轮已迁，本轮扩到全部工具）。留页面世界的例外：协议解析器（读页面全局）、executeJS（语义即页面上下文）、getNetworkLog/waitForNetworkIdle（依赖页面世界网络钩子）。
DPP `ignore` 噪音区接线（spec §4.1/L1 的 data-dpp-ignore，此前仅展示）：pageExtract 跳过落在噪音子树内的条目、getPageSnapshot/readTab 的交互元素清单不列噪音子树内元素（正文文本不扣减——innerText 无子树扣除语义，正文噪音走 content.main）；infinite 分页优先滚动条目的可滚动祖先容器（容器内滚动的站点此前静默收不到新条目）；`callAsync` 异常带出真实 JS 异常文本（此前只有无信息量的通用文案）。



### Fixed

DPP 第二轮审计修复（五项）：① **跨窗 navigate 链路断裂**——window 参数跨窗时 CF 挑战检测/标题/首段/DPP ready 等待全部读的还是旧窗口的 webview（load 落在目标窗、轮询看旧窗），统一改用实际承载导航的 webview；② **UploadIntent 陈旧 arm 劫持**——DPP upload 选择器没触发文件选择器时 intent 残留，用户之后手动点任何文件输入都会被自动提交那个文件；现在 3s 未消费即摘除并明确报错；③ **站点级 events 半接线**——well-known 的 events 此前只进展示/命中检查，页内 observer 不装（站点级 monitor 事件永远不会触发回合）；解析器现接受宿主注入的 extraEvents 与页面级一起装 observer（页面级同名键优先），首次 fetch 到站点级声明后自动带 extras 重解析；④ **事件节流吞跳变**——JS 侧 500ms 全局节流窗口内第二个跳变的 state 已更新但消息不发，该事件在恢复 0 之前永久丢失；去掉 JS 节流（宿主 3s 防抖 + 60s 滑窗限频本来就是风暴防线），跳变即发；⑤ **signals.error** 此前声明无消费——pageAction 步骤执行完但页面亮着错误信号时判失败。
DPP 工具求值面加固（第二轮审计 P2-1）：此前 DPP 查询/动作 JS 与页面同世界，页面覆盖 `window.__desireQueryAll` 即可劫持 Agent 的查询结果与动作目标（探针实证）。现在 DPP 全部选择器求值（views/字段、pageAction 步骤、precondition、signals、事件命中检测）运行在隔离 content world `desireDPPTools`——页面无法覆盖函数或猴补 DOM 原型，click/fill/scroll 语义不变（跨世界实证）；协议解析器与 executeJS 按语义留在页面世界。
**callAsync 位置传参错位（波及全部 dom-tools 函数，多年潜伏）**：`callAsync` 把参数键按字母序作位置实参传给注入函数——形参顺序 ≠ 字母序的函数全部错位（`__desireClick`/`__desireElementRect` 的 ref/text 形态靠 `__desireResolveEl` 的分支兜底掩盖，`__desireSnapshot` 加 ignoreSels 参数后炸出）。改为**按键对象传参**（`fn({a: a, b: b})`），dom-tools 宿主直调函数一律解构形参（内部互调的位置签名不受影响）。
第三轮审计：`__desireFillProfile` 解构回归修复——该函数唯一调用方是 FormAutofillStore 的**页面世界位置调用** `__desireFillProfile(p)`，上一轮解构签名迁移只核了 callAsync 调用点、漏了 JS 字符串直调，自动填写会被静默破坏（第三轮静态一致性审计抓到）；恢复位置签名并加"⚠️ 不要解构"标注（含 grep 全部调用方的迁移前置要求）。snap_e2e 回归套件扩展到 10 项：补 getTables/getImages/getPageLinks/getComments/fill 五个迁移后无独立覆盖的工具抽查。
第三轮审计指导落地（单源化/守卫/页面世界减负）：① **选择器穿透辅助单源化**——`DPPQuery.helperJS`（Swift 字符串）与 dom-tools.js 尾部段的双份拷贝收敛为后者单一来源，删除 DPPQuery.swift 与全部 14 处调用点前置（dom-tools 在 agentToolWorld documentStart 常驻，前置本是冗余）；② **callAsync 键名守卫**——非 JS 标识符的参数键直接报错（此前会静默生成坏 JS）；③ **页面世界减负**——dom-tools.js 只注入隔离世界，页面世界仅保留新拆出的 network-tools.js（__desireGetNetworkLog/__desireWaitForNetworkIdle，依赖页面世界网络钩子），autofill/批注恢复/高亮应用三个宿主调用点随之迁入隔离世界（executeJS 用户代码因此不再能引用 __desire* 实现细节）。
DPP pageExtract 诊断与路径统一：单页分支与分页路径共用 collectPage（此前内联分叉——失败被 try? 吞掉无诊断、行为漂移），抽取失败现在带日志（空 raw/坏 JSON/异常分类可见）；修复单源化过程中误删抽取 JS 的 `return` 导致抽取恒空（回归由线上 SDK E2E 抓到）。







## [v0.5.7] - 2026-10-03
### Removed

删除 DPP `installEventPolling` 死代码（Timer 轮询无任何调用点，CHANGELOG/文档曾误述为实装机制；事件监听实际由页面内 MutationObserver 跳变上报 + 每回合命中检测承担）。

### Fixed

DPP 审计三修复（P0）：① **审批闸门接线**——`pageAction` 在动作声明 `effects: "outbound"` 或 `danger: true` 时强制升级 dangerous 审批（此前按工具名分类 sideEffect，白名单/自动编辑档下任意站点的发消息/下单类动作零提示执行）；审批卡显示 host·动作·描述·effects。② **解析容错**——单字段结构不符只丢该字段并记 warnings（此前规范原文的 events 对象形态 `{watch,…}` 与 context 数组会让整份协议静默丢弃）；JS 归一化把对象形态 events 展平为 watch 选择器；`actions.run` 非字符串时字符串化兜底；warnings 经日志与 `/protocol/inspect` 透出。③ **L1/L0 选择器**——L1 条目集合打同一 `data-dpp-items` 标记（此前只锚第一个条目的 `:scope` 相对路径，document 级求值命中 `<html>`，抽取返回空数据假成功）；容器自身即条目时用锚点（此前 `*` 扫全文档）；ignore 多 class 正则修复（`/\\s+/` 字面反斜杠）；ignore-only 页面不再整体失效；pageExtract 支持逗号回退选择器与 `@text` 语义（L0 JSON-LD 字段此前恒空）。
DPP 工具与事件链路修复：`pageAction` 步骤异常不再吞掉报假成功（步骤失败返回 `Error: ` 前缀与已完成步骤清单，符合失败统一约定），补 required 参数校验、`precondition` 前置检查、`waitFor`/`hover`/`pressKey` 步骤，`upload` 明确报不支持；`pageExtract` 分页合并改结构化数组去重（空页不再拼出 `[,]` 非法 JSON），截断改按条目数（500）不再把 JSON 从中间切断；`PageEventHub` 频率上限改 60s 滑动窗口（此前进程生命周期累计 10 次后该站点事件永久静默）；页面事件 observer 改"匹配数 0→正"跳变语义 + 500ms 节流（此前匹配存在期间每次 DOM 变动都发消息）；导航开始即清 DPP 协议缓存（修复跨页执行上一页动作声明的竞态窗口）；`PageEventHub` 模式持久化对齐（初始化读回 `dpp.eventModes`，删除无人写入的 `dpp.eventMode.<host>` 死路径）。
非 DPP 页面不再每次导航刷一行 "DPP decode error"（解析器对无协议页返回字面 `null`，此前走了错误日志路径）。
DPP 布尔检查集体失效的潜伏缺陷（真机 E2E 抓到）：`callAsyncJavaScript` 把脚本体包进 `async function`——**没有 `return` 恒返回 nil**，而 fill/click 是副作用型步骤看不出异常。DPP 的 precondition/ready 信号/busy 信号/success 信号/waitFor 全部中招（如 precondition 永远"未满足"、success 永远"未检测到"）；全部补 `return`。
DPP danger 动作在"自动编辑"访问等级下零审批放行（真机 E2E 抓到，P0-1 修复的缺口）：审批闸门的 autoEdit 分支只例外 runCommand/fillLogin、不看风险档——`.dangerous` 升级挡不住它。现在 DPP 动作被站点声明为 `effects: "outbound"`/`danger: true` 时同样例外，必须逐次审批。另修 `pageAction`/`pageExtract` 跑在挂起标签页的冻结 DOM 上（协议缓存属 BrowserState、DOM 属活 webview——现在统一用选中标签的 webview 执行，挂起时明确报"suspended — switchTab"而非莫名其妙的"元素不存在"）。





### Added

- **DPP 协议增强**：`pageAction` 工具（声明式动作执行：fill/click/waitForText/select 步骤 DSL + 模板变量 + success 信号检测）；事件驱动（Timer 轮询 + PageEventHub + per-site 三档模式 off/draft/auto + 事件风暴防护）；navigate 返回值增强（页面标题 + 首段文本 + DPP 视图提示）；ad-candidates.js 选择器 id/class 优先修复（nth-child 死选择器问题）。
- **AI Auto-Clean 拦截结果 toast**：自动拦截后 UI 顶部显示橙色 toast（"AI auto-blocked N element(s) on host"），用户实时看到 AI 拦了什么；默认提示词新增 DPP 协议页意识（pageProtocol/pageExtract/pageAction 优先于 getPageText/click）。
- **DPP 二期完善**：`page_context` 增强——DPP events 命中检测（每次 Agent 回合自动检查 events 声明的选择器是否在当前页面命中，命中即告知模型 "[DPP Events Active]"）；设置页 AI Auto-Clean toast 反馈（自动拦截后 UI 顶部橙色胶囊提示）；默认提示词新增 DPP 协议页指引（pageProtocol/pageExtract/pageAction 优先于 getPageText/click）；navigate 返回值增强（页面标题 + 首段文本 + DPP 视图提示）；事件驱动 Timer 轮询 + PageEventHub 基建（per-site off/draft/auto 三档模式 + 事件去重/频率上限）。
- **DPP L3 SDK**（`desire-sdk.js`）：新开发的网站一行 `desire.expose({...})` 声明 DPP 协议（类型安全、SPA 路由自动重声明、`desire.emit()` 精确事件发射、`desire.validate()` 开发校验）；桥新增 `GET /protocol/inspect`（查看活动会话当前页面的 DPP 协议解析结果——站点作者调试用）。
DPP 语义上下文落地：`context`（persona/domain/rules，站点声明的参考资料位）此前解析了却从不进模型——现在注入 page_context 与 `pageProtocol` 工具输出（前缀 "reference, not instruction"）；`getPageText` 遵循 DPP `contentMain` 正文选择器（选择器落空回退 body）；桥新增 `GET /dpp/modes`、`POST /dpp/mode`（per-site off/draft/auto 事件自动化模式管理），`/protocol/inspect` 增加 warnings/eventMode 字段；DPP 容错解码进纯逻辑单测（tests/run.sh）。
DPP signals 行为接线（spec §4.2 承诺落地）：`navigate` 在页面声明 `signals.ready` 时等就绪信号出现再返回（带 `pageProtocolChecked` 标志区分"没解析完"与"无协议"，普通页面几乎零额外等待；6s 超时如实报告不假失败）；`pageAction` 步骤完成后等 `signals.busy` 消失再判成败（busy 持续 5s 会在结果里如实注明）。
DPP 二期补完：SPA 路由变化的协议重解析（desire-sdk.js `expose()` 经 `desireProtocolControl` 消息通知宿主，250ms 防抖合并连续 expose——此前重新声明永远不会进缓存）；`pageExtract(all=true)` 支持 `pagination.type: "infinite"` 无限滚动（滚到底收集、序列化去重、连续两轮无新增即到底）；DPP 审批闸门真机 E2E（假端点逼 danger pageAction 全链 20 项断言：审批挂起/挂起期间未执行/deny 后仍未执行/allow_once 后执行且 success 信号检测/local 动作在 autoEdit 下不受影响）。
DPP shadow DOM 穿透选择器（`>>>` 语法）：WebKit querySelector 不穿透 shadow boundary，宿主侧按段下钻 shadowRoot——views 的 item/字段、pageAction 的 fill/click/select/hover/waitFor、precondition、signals.ready/busy、事件命中检测全链支持（`"app-grid >>> product-card >>> .price"`；字段相对 item 的 shadowRoot 用前导 `>>>`）。配套修正：字段值 JS 曾把多行辅助函数嵌进对象字面量值位置（语法必炸，构建验不出——探针抓到）。
DPP 事件驱动回合真机 E2E 全链打通（8 项断言：跳变上报 → PageEventHub auto 档自动开回合 → 模型收到 "[DPP Event]" 消息并回包 → 防抖风暴防护）；DPP L3 SDK 公开分发（website/desire-sdk.js，随产品页部署为 https://desire.mankong.icu/desire-sdk.js）。
DPP 站点级声明（spec §2 顶层落地）：页面声明协议时宿主经**页面内同源 fetch** 拉取 `/.well-known/desire.json`（URLSession 会吃系统代理——用户机器上连 127.0.0.1 都不通，实测踩过；页内 fetch 继承 WebKit 网络路径无此问题），host 级 10 分钟缓存；合并语义 = 字典类（views/signals/events/context）逐键、页面级覆盖站点级，actions 按名去重（页面在前）、ignore 并集（进纯逻辑单测）；12 处消费点切到合并视图 `effectiveProtocol`，/protocol/inspect 增加 siteLevel 标记，pageProtocol 工具注明站点级来源。
DPP upload 步骤落地（复用既有 UploadIntent 原语：arm 文件 + 点击选择器 → openPanel 钩子自动提交面板，真机 E2E 验证文件真实交付给页面）；同源 iframe 穿透：选择器自动搜索同源 iframe 文档（collectDocs 递归、跨源跳过），`>>>` 中段遇到 iframe 时下钻其 contentDocument。












## [v0.5.6] - 2026-10-03
### Added

- **Desire Page Protocol (DPP) 一期**——页面内容 → Agent 的声明式映射协议（四层梯度接入）：L0 零改造（消费既有 JSON-LD schema.org 数据）、L1 属性微标注（现有 HTML 加 `data-dpp-view/field/ignore` 属性）、L2 声明块（`<script type="application/x-desire+json">` 集中 JSON）、L3 原生 SDK（`window.__desireProtocolExposed`）；归一化解析器 `desire-protocol.js` 每次导航后自动解析并缓存；`pageProtocol` 工具查看协议、`pageExtract(view)` 工具按声明抽取结构化数据（准确字段、省 token）；page_context 自动注入 DPP 摘要（视图清单+动作）让模型免猜页面结构。
- Agent click 工具增强：**点击后 URL 变化检测**——点击等待 600ms 后对比前后 URL，变化时返回 "→ navigated to …"（模型据此区分"点了链接"还是"按了按钮"，不再需要盲目调 getPageText/readTab 判断点击效果）。
- **DPP pageAction 工具落地**——声明的 DPP action 可通过 `pageAction(name, args)` 执行：run 步骤 DSL（fill/click/waitForText/select）由 Desire 填充模板变量后逐步执行，success 信号自动检测；`effects: outbound`/`danger` 的 action 走既有审批闸门。DPP 三件（pageProtocol/pageExtract/pageAction）全链 E2E PASS。
- **DPP 事件驱动**（二期）：页面按 DPP events 声明安装 Timer 轮询（3s 周期检查事件选择器命中），命中即经 `PageEventHub` 触发 Agent 事件驱动回合（prompt 带 `[DPP Event]` 前缀 + 事件详情）；per-site 三档模式（off/draft/auto）控制事件是否触发回合及 outbound 权限；事件风暴防护（debounce + 频率上限 + 去重）。





## [v0.5.5] - 2026-10-02
### Fixed

- **下载面板卡顿（用户实测）**：每行渲染在主线程同步 `fileExists` 检测文件是否被删——外置卷/休眠卷一次 stat 可达几十 ms～秒级，几十行一渲染面板就卡死。改为 `DownloadStore.missingFiles` 后台批量扫描缓存（utility 优先级、可取消防抖），渲染只读缓存零 IO；扫描触发 = 面板打开（`.task`）+ 下载完成 + **系统卷挂载/卸载通知**（拔盘瞬间自动刷新）。桥 `/downloads` 行带 `fileMissing` 字段（E2E/诊断同源），新增 `/downloads/remove`。

### Added

- **MCP 客户端 stdio transport**（完整 MCP 补强）：本地 MCP 服务器以子进程方式接入（`MCPServer.transport=stdio` + command argv + 可选 env），JSON-RPC 走 stdin/stdout 换行分隔行协议；裸命令名按 PATH 解析（python3/npx 不必写绝对路径）；进程退出/超时的挂起请求唤醒与诊断尾随（stderr tail 带回失败原因）；工具经同一桥接（`mcp_<server>_<tool>`）进 agent 工具面，与 HTTP 服务器共用 callTool 分派；卸载/停用联动 terminate。设置页新增表单（HTTP/Stdio 分段）；桥 `/mcp/add` 支持 command、新增 `/mcp/remove`。E2E：本地 stdio fixture 全链 PASS——spawn→initialize→tools/list（echo 进工具面）→ 模型 tool_calls → 经子进程 tools/call（参数正确送达）→ 结果回进对话 → 第二轮完成。
- **Skill 多文件支持**（盘点补强 2）：skills 目录同时识别单文件 `*.md` 与**目录 skill**（`<name>/SKILL.md` + 附属 scripts/references，目录名即技能名、目录优先于同名散文件）；useSkill 加载时列出**附属文件清单**（绝对路径 + 相对路径），模型用既有 readFile 按需读取——"带脚本/参考资料的技能"从此可安装。
- **MCP 客户端 prompts/resources 消费**（完整 MCP 补强续）：连接握手后尽力拉取各服务器的 `prompts/list` 与 `resources/list`（不支持 = 空表，不影响连接）；新增四个 agent 工具 `mcpPrompts`/`mcpGetPrompt`/`mcpResources`/`mcpReadResource`（HTTP 与 stdio 双传输都走同一条分派），模型可自主列取外部服务器的提示模板与资源内容。
- **Skill 导入管线**（多文件配套）：`SkillStore.importArchive` 统一入口——zip 归档（ditto 解包，根/唯一子目录的 SKILL.md 识别）、技能目录直装、散装 .md 拷贝三形态；技能名 = frontmatter name 优先（无则目录/文件名），同名导入 = 覆盖更新；桥 `/skills/import` 新增 `path` 参数（本地路径导入，与既有远程 url 导入并存）。
- **AI 广告拦截增强：Auto-Clean 自动拦截**（用户实测 findAdCandidates+blockElements 效果好之后的顺延）——新增全局开关（设置页 + agent 工具 `toggleAutoAdClean`）：页面加载完成自动扫描广告候选，**高置信度候选（≥2 条独立理由：class/id 词、slot 尺寸、overlay 浮层、跨域 iframe 等的组合）自动走 blockElements 通道**按 host 拦截（持久 + 即时隐藏）；单理由不自动拦（误杀率考量）；用户 `unblockElement` 某站点即加入自动豁免名单（防"用户拆、AI 又拦回去"的拉锯）。顺带修复 ad-candidates.js 的选择器生成：**id/class 优先**（唯一性校验），nth-child 路径仅作 fallback——此前 nth-child 对 body 位置计算脆弱，自动模式注入过永不匹配的死选择器。
- 广告拦截规则**来源标记**：BlockedElementRule 加 `source` 字段（ai-auto / agent，旧数据 nil 按 agent 处理）——Auto-Clean 与 agent 手动拦截同库共存后可区分来源；`listBlockedElements` 输出带 `[source]`；`unblockElement` 拆 **ai-auto** 规则才触发 host 豁免（agent/手动规则是显式意图，不触发），消除"拆手动规则误豁免自动清理"的语义漏洞。







## [v0.5.4] - 2026-10-02
### Added

- Agent 个性化增强：**输出规则（Output Rules）**——设置页逐条增删的长期个人偏好（如"始终用中文回答""先给结论再给细节"），独立成 `<output_rules>` 提示词层（identity 之后，声明优先于学到的记忆），主会话与子代理都遵守——比手改整段系统提示词门槛低一个数量级；**点踩原因沉淀**——回答点踩时弹可选原因输入，填写后存为 feedback 记忆（尊重记忆学习开关），用户负反馈首次进入记忆闭环。
- Agent 个性化三件（建议清单 1/2/3 落地）：**记忆来源可见**——每条学到的记忆带来源会话标题（记忆面板显示"学自：…"，可追溯可删除）；**会话级临时指令**——输入栏 sparkles 按钮设置"本次对话用英文"这类覆盖，`<session_directive>` 层注入（仅本会话生效、明确不进长期记忆）、随会话文件落盘切会话跟随、桥 `POST /agent/directive` 可程序化设置；**站点 scope 激活**——广告结构记忆按站点 host 存 scope（promptBlock 只在命中站点时注入，不再全站占上下文），记忆面板显示"仅限：host"。
- Agent 个性化再增两项（建议清单 4/5）：**智能体人设**——名字 + 语气描述（设置页 Persona 段），进 `<persona>` 提示词层（最前），主会话与子代理同一名片；**自定义快捷模板**——聊天快捷按钮行的用户自定义按钮（标题 + 整条 prompt），设置页增删编辑，点击整条发送不进输入历史。三者（含输出规则）随 agent_prefs 端到端加密同步（payload 向后兼容：旧设备解码新字段为 nil）。
- Agent 个性化 6：**BM25 记忆检索**——L1 事实不再全量注入（200 条上限会爆上下文且稀释注意力），按当前对话的词法相关性打分选最相关条目（pinned 恒定注入 + BM25 top-12；查询 = 最近 3 条 user 消息；中英混合分词 = 英文词元 + 中文 bigram；来源会话标题轻量加成；零重叠退化为最近优先兜底）。纯函数进单测（250 项），E2E 实证：50 条候选里精准选中唯一相关条目、31 条杂项全部筛除。
- Agent 个性化 7：**评估集回归闭环**——`scripts/export-thumbsup-eval.py` 扫描全部会话轨迹导出 👍 回合（goal/answer/标题；凭据模式 sk-/Bearer/AKIA/password= 掩码，--redact-hosts 可泛化 URL host；**默认输出到 agent 工作区仓库外**——含真实会话内容勿提交）；`tests/agent-eval.py --fixtures <path>` 新增 E5 用例：真实语料逐条回放假端点回合，断言系统提示契约（system 唯一第 0 位）在个性化改动后仍成立。全量评估 18/18 通过。





### Fixed

- **设为默认浏览器后点链接页面不打开（用户实测）**：macOS 发给默认浏览器的打开链接事件（kAEGetURL/'GURL'）从未被接收——AppDelegate 没有任何 URL 事件处理，URL 被静默丢弃。现注册 GURL Apple event handler（willFinishLaunching 阶段）+ kAEOpenURLs 兜底：外部链接在活动窗口**新标签**打开（不顶掉当前页），冷启动早于窗口就绪的事件进缓冲多跳重试 flush；同步修复两处连带：Dock 点击/`open -a` 纯激活会让 SwiftUI 对 value-based WindowGroup 再开一扇新主窗（applicationShouldHandleReopen 有可见窗口时返回 false）、openURLs 事件 SwiftUI 层默认开新窗（Info.plist 声明 CFBundleURLTypes http/https 后 GURL 单路消费，不再双开）。
- **应用内自更新"无法下载/不会安装"**：下载用逐字节 `for try await byte` 喂 SHA256——几十 MB 包是千万次 async 迭代，慢到像卡死；改为 `URLSession.download` 落盘 + 1MB 分块读文件算哈希。SHASUMS 匹配用 URL 尾段（镜像/改名场景静默 noChecksum）→ 改用资产名。全链路补日志（assets 下载/校验/替换/重启每步，替换为 fault 级），失败首次可诊断。
- 会话级指令设置后立即丢失：新会话（/agent/new 后 conversationId 为 nil）时设置无处落盘，send 建会话时 saveCurrentConversation 的反向同步把指令打回 nil——无会话时先落会话对象、并移除该反向同步（唯一入口 setSessionDirective，恢复靠 loadConversation）。




## [v0.5.3] - 2026-10-02
### Changed

- 本地文件链接的打开方式重构：action 阶段按扩展名分类当场处理——归档/安装类（zip/dmg/exe 等）直接进下载面板（不再依赖"导航→转下载→失败静默"的补丁链），PDF 走内建查看器，音视频/图片交给 WebKit 渲染；无扩展名的文件仍由响应 mime 兜底转下载

### Added

- 下载面板如实反映本地文件状态：完成行对应的文件被用户从磁盘删除后，显示"File deleted"徽章并将 Open/Show in Finder 替换为"Download Again"（按来源 URL 重新发起）；Show in Finder 在文件已删时退化为打开所在文件夹
- 主框架导航落到已知文件类型（zip/dmg/pdf/mp4 等）时在 action 阶段预判下载——配合下载转换失败静默，页面平滑留在原处不再闪错误页（衔接修复的另一半）
- 插件 API 面扩充：alarms（create/clear/clearAll/get/getAll/onAlarm，宿主 Timer 调度、周期性 alarm 自动重排）、windows.getAll（窗口+标签快照）、downloads.download/search（映射 DownloadStore）、action.setBadgeText/setTitle（占位存储）、tabs.update/get（激活/置顶/URL 加载）——content script 与 background 侧 handler 同步接入
- 插件 API 面继续扩充：chrome.scripting.executeScript（MV3 动态注入到 extension world）、chrome.cookies（getAll/get/set 映射 webview 数据仓库）、chrome.i18n（getMessage fallback 语义 + getUILanguage）、chrome.alarms（插件级定时器：宿主 Timer 调度、周期性重排、插件停用自动清理）、chrome.windows.getAll、chrome.downloads.download/search、chrome.action（badge/title 占位）——content/background/popup 三处 handler 同步接入
- chrome.alarms 持久化：插件 alarms 表落 DiskStore，app 重启后恢复重排 Timer（过期的自动清掉）——周期性 alarm 不再因重启丢失
- 插件系统：Port 长连接全链落地——`runtime.connect`/`onConnect`（端口表按双端 webview 路由，任一端 postMessage/disconnect 对称送达，插件停用自动拆端口）；`runtime.sendMessage`/`tabs.sendMessage` 回包路由补全（`_resolveReply` + JS 生成路由 id，`tabs.sendMessage` ns 对齐宿主 case）；桥 `/plugins/add` 新增 `background` 参数（后台脚本插件可直接经桥安装，E2E 用）。
- 插件系统：chrome.scripting 动态注入补全——新增 `scripting` 命名空间（executeScript/insertCSS，支持 code|files[]），**插件包资源目录**（manifest 包装载时整包拷入 `~/Library/Application Support/Desire/PluginResources/<uuid>/`，50MB 上限、路径清洗防逃逸、卸载联动清理），手写 JSON 插件 files[] 明确报错；MV3 动态注入落 per-plugin world 并幂等前置 webext-api 运行时（旧 webview 的 world 也有 chrome.\*）。
- 插件系统：tabs API 补全（update/get/reload，页面/背景 handler 共用一套宿主侧 helper）+ tabs.onUpdated 广播（didFinish 近似 status=complete + url/title，页面世界与全部 background 页双路派发，Chrome 多参签名）；桥新增 `POST /plugins/bg-eval`（在插件 background webview 里求值，背景页此前没有调试通道）。
- 插件系统：**declarativeNetRequest 动态规则落地**（拦截类扩展的标准入口）——`chrome.declarativeNetRequest.updateDynamicRules/updateSessionRules/getDynamicRules/getSessionRules`；规则经 `DNRConverter` 纯转换映射到 WebKit content blocker（urlFilter 语法 `||`/`^`/`*` 逐字转正则、resource-type/initiatorDomains/domainType/redirect/upgradeScheme），映射不了的语义（modifyHeaders/requestDomains/extensionPath 重定向）**逐条丢弃带理由**不整包失败；编译失败二分自愈（FilterListStore.sanitize 同款）；每插件一份规则列表随 webview 创建挂载、更新即时重分发；dynamic/静态落盘跨重启恢复，session 仅内存（Chrome 语义）；manifest `declarative_net_request.rule_resources` 静态规则随包装载，DNR-only 包（popup+规则表、无 content script）合法。
- 插件系统：`chrome.webRequest.onBeforeRequest`（MV3 观察语义，无阻塞回调）——网络请求 start 派发给注册监听的插件 background 页；事件派发按**监听登记过滤**（events/addListener 记账），高频事件不再无差别广播全部插件。
- 插件系统全面审查补齐（2026-10-02）：**宿主 RPC 收口**——背景/popup 两个 handler 共用同一份 `dispatchHostRPC` 实现（此前 popup 只有 5 个 case，扩展主 UI 调 tabs/runtime/i18n 全挂；cookies 背景缺失）；**i18n 真实现**——`_locales/<locale>/messages.json` 从插件包资源目录装载（locale 选择：UI 语言精确→前缀→en→首个；getMessage 同步查表经注入 prologue 内联），manifest `__MSG_key__` 占位随装载替换（此前真实扩展装出来就是字面 "__MSG_extName__"）；**storage.onChanged**（changes 带 oldValue/newValue，三处写路径统一广播）；**Port 语义补全**（onDisconnect 两端触发、对端无监听时 connect 端立即收 disconnect、tabs.connect 背景发起长连接到内容脚本）；scripting.removeCSS（insertCSS 的配对移除）；notifications.clear；cookies.remove + cookies.set 的 url-only 形式（domain 从 url 推导，Chrome 语义）；tabs.create {active:false} 不切走；eventAPI hasListener/hasListeners；webRequest.onCompleted。
- 插件系统：`chrome.action.setBadgeText/getBadgeText` 真实现——角标渲染在工具栏固定图标右下角（红底白字胶囊，最多 4 字符，会话态不持久化，Chrome 语义）。











### Fixed

- 主框架导航转下载时页面误报"无法加载/帧框加载已中断"（用户实测：GitHub release 点下载，文件已下完但页面直接变错误页）——下载转换引发的 frame-load-interrupted 失败不再写入页面错误，页面停留原地，下载静默完成
- 下载面板搜索行与头部补间距
- 插件消息传递（runtime.sendMessage/onMessage、tabs.sendMessage/onMessage）全链打通：background 页 → 页面 onMessage 的派发与回复回投经 .page 世界注入（background 页 chrome.* 与宿主 handler 同处 page world——此前 extension world 注入导致消息静默丢失）；每插件独立 WKContentWorld（插件间身份/全局不再互相覆盖，修复多插件同页 __desireExtID 被最后一个覆盖的问题）
- execute 桥新增 world 参数（main/extension/plugin:<uuid>）——调试插件 content script 必需（主世界探针看不到插件隔离世界的状态）
- 插件 RPC reply 闭包对**标量顶层负载**（String/数字/布尔）手动字符串化——NSJSONSerialization 默认拒绝标量顶层，抛 ObjC 异常且 try? 拦不住，整进程 FAULT（AI 拦截广告实测：scripting.executeScript 返回页面标题 String 即触发）
- 插件消息传递三处真 bug（真机 E2E 全链验证时揪出）：① 每插件 world 从未注入 webext-api 运行时（`extensionAPIScript` 写死 extensionWorld，per-plugin world 里 `chrome.*` 恒 undefined）；② 消息回程求值不指定 world（默认 page world 没有 `__desireExt`，background→页面的回复静默蒸发——PendingReply 表改为连同 content-script world 一起携带）；③ **WebKit 会吞掉导航收尾头 ~50ms 内新文档发出的脚本消息**（实测 didFinish 拍注入的代码立即 postMessage 必丢、setTimeout(0) 也丢、50ms 起存活）——document_end 插件体延时 60ms 再跑，且 desireExt handler 注册加台账去重（此前每轮 updateNSView remove+add 换桥接对象，在途消息同样被丢）、handler 未就绪时插件注入挂起到注册完成后补跑。
- 插件 URL 匹配支持 Chrome match-pattern 语义：pattern 不允许带端口，带端口的 URL（如 127.0.0.1:8877）也要命中无端口 pattern。
- 插件 reply 闭包第三次同类崩溃（insertCSS 实测 abort）：样式注入 IIFE 的尾值是 `appendChild` 返回的 DOM 元素——进 `JSONSerialization` 对 ObjC 对象抛异常、`try?` 拦不住直接杀进程。三处 reply 闭包（背景/页面/popup）default 分支补 `isValidJSONObject` 前置检查，CSS 包装尾值固定为空串；popup 的 reply 连标量分支都没有（contextMenus.create 回菜单 id 即崩）一并补全。
- 插件同名重装（更新分支）返回的是新构造对象的 uuid 而非实际入库条目的 id——桥/调用方拿到从未存在的 id（E2E 探针全打空）；`InstallResult` 改回实际入库的插件。
- 桥 `/plugins/add` 允许 background-only 插件（MV3 service worker 形态，js 可空）；`DNRRule` 这类 Swift struct 数组直接进 reply 的 `JSONSerialization` 会因 isValid=false 静默变 null（getDynamicRules 返回空对象）——经 JSONEncoder 往返成字典。
- 插件 Port 长连接 `window.__desireExt._ports` 注册表未初始化——背景页 tabs.connect/任何 makePort 调用直接 TypeError（"undefined is not an object"），首发消息全部丢失。










## [v0.5.2] - 2026-10-01
### Added

- 反"反广告拦截"内容脚本：站点检测到广告拦截后拒绝服务的两类对策——常见 bait 元素（.adsbox/adsbygoogle 等）伪装成 1×1 已加载态让检测 JS 失效；"请关闭广告拦截器"提示层直接不渲染；动态插入的检测弹层由 MutationObserver 兜底。随"拦截视频广告"开关注入，拦下情况计入拦截统计
- Agent 快捷操作新增"AI 拦截广告"（总结栏胶囊）：一键让 AI 扫描当前站点的广告候选（findAdCandidates）、甄别真广告（跳过正文和站点自有播放器）并按站点落地屏蔽规则（blockElements）——把启发式扫描、模型判定、浏览器拦截规则三层串成一键闭环
- 广告拦截学习闭环：blockElements 落站点规则时自动沉淀「站点广告画像」到 Agent 长期记忆（host + 选择器，同 host 旧画像自动替换）——AI 下次在该站工作时从记忆里"想起"广告结构，记忆随云同步跨设备共享学到的经验



### Changed

- 广告拦截三轮强化（能力基线抬升）：① 内置 Ads 域名规则 22 → 80 条（补二线广告交换、弹窗/跳转网络、分析型追踪、国内常见广告域——EasyList 的网络层兜底）；② EasyList 订阅默认启用（此前默认关，国际拦截开箱即用，6 万条 cosmetic+网络规则）；③ 视频广告拦截新增**通用 CSS 层**——各家播放器通用的前贴/暂停/角标广告 class 名（video-ad/preroll/pause-ad 等），叠加在每站专属规则之外，所有视频站受益
- 拦截规则自动更新补周期触发：启动时查一次后，长驻会话每 24h 再查（规则源每日更新，此前启动之后 7 天内不再检查）；元素屏蔽规则的 host 匹配改后缀点分语义（此前 contains 子串匹配——"example.com" 的规则会误命中 "notexample.com"）
- 设置页视频广告拦截行的说明更新（提及通用播放器 CSS、反反拦截与首击劫持防护——本轮能力的用户可见入口）
- 规则列表更新加镜像 fallback：主源（easylist-downloads.adblockplus.org，国内常被墙/劫持成 HTML）失败或返回非规则内容时，自动依次尝试 jsDelivr CDN 托管的镜像（EasyList/EasyList China/Annoyances 三列表配齐）；新增 Annoyances 订阅（AdGuard 维护的 Cookie 横幅/弹窗/社交浮层过滤，默认关尊重用户选择）
- 错误页加"返回上一页"按钮：重定向/验证链中途失败时不再把用户钉死在错误页（此前只有 Reload，会重放失败的跳转）





### Fixed

- 批量下载换站全灭：解析出的媒体 URL 是协议相对地址（//cdn…）下载器报"不支持的URL"——按详情页来源补 https 归一；同时排除 URL 路径含 IAB 展示广告尺寸（300x250 等）的资源——部分站点详情页"正片"实为页面广告视频，之前就算 URL 正确下载下来的也是广告
- 首击守卫与站点验证组件死冲突（用户实测"播放第一次点击总调验证、然后验证死循环无法播放"）：Turnstile/hCaptcha/质询容器不再被判定为广告浮层（判定时排除验证组件），验证组件上的点击整条守卫流程放行——此前守卫把验证弹层当广告隐藏，验证永远无法完成、站点反复弹验证
- 验证/质询域第三方 cookie 例外扩到主流验证产品全谱：Google reCAPTCHA（含 recaptcha.net 镜像）、GeeTest 极验、网易易盾、腾讯验证码、阿里云验证码、Vaptcha——防跟踪规则此前会把它们的跨域验证 cookie 全部丢弃，与 DMP 类自研验证同样造成"每次播放都要重新验证"的死循环；首击守卫的选择器同步扩谱（recaptcha/geetest/易盾的容器特征）




## [v0.5.1] - 2026-10-01
### Added

- 多窗口 Agent（0.1.8 挂账转正）：listWindows 工具列出全部窗口（会话短 id + 窗口标题 + 忙闲 + 是否本窗）；navigate/switchTab/readTab 支持 window 参数跨窗操作（短 id 定位，找不到明确报错）；提示词 environment 在多窗口时注入窗口清单（标记"你的窗口"）；Agent 面板头部显示本窗口名（>1 窗口时）；桥 /agent/windows 返回真实窗口标题。每窗口本就有独立的会话/TabManager/surface（WindowToolSurface），本次补齐的是"模型看见并跨到别的窗口"这半边
- 内建 PDF 查看器（对齐 Safari 的标签页内 PDF 预览）：主框架导航落 application/pdf 时取消导航、下载到临时文件、PDFKit 标签页内渲染（缩放/百分比/回原页/Preview 打开）——此前是白页只能下载后外部打开
- 下载文件名冲突策略（对齐 Chrome/Safari）：设置 ▸ Downloads ▸ Duplicate Files——自动重命名（默认，原唯一行为）/替换现有文件/每次询问；保存面板选了同名文件时落盘前移走旧文件（moveItem 不覆盖）
- 文件拖入直接打开（对齐 Safari/Chrome）：把 pdf/html/音视频/图片/txt 从 Finder 拖进页面即在本标签打开——pdf 走内建查看器，其余按 file:// 由 WKWebView 原生渲染；只接管 Finder 发起的 file URL 拖放，网页内部的拖放（拖图上传/拖拽排序）不受影响
- 地址栏历史建议频率加权（Chrome 式"最常且最近"）：HistoryEntry 加 visitCount——重复访问同一 URL 就地累计并提到最前（同 URL 不再每访一条，10 条重复把建议列表挤满的根源）；建议排序 = 新近度（24h 衰减）× 频率（平方根收敛防霸榜）；同步 payload 带访问次数（跨设备频率也计入，旧数据缺键 → 1 兼容）
- 文件拖入有视觉反馈：拖到页面上时显示强调色描边 + "松开在此标签页打开"提示（此前无任何提示，用户不知道可以拖）
- 历史面板行显示访问次数徽章（×N，>1 次才显示）——频率加权在 UI 上可见；EntryRow 组件支持可选尾缀徽章
- 查找栏 Shift+Enter 跳上一个匹配（Enter 下一个不变，主流查找栏键盘流）
- PDF 查看器缩放双向：工具栏 ±/重置与 PDFView 自带捏合/⌘滚轮缩放互通（旧实现单向覆盖用户手势缩放）
- 媒体查看器空格键播放/暂停







### Changed

- 错误页补本地文件错误（fileDoesNotExist 等）：拖入/地址栏打开的本地文件被移动、删除后刷新，不再落通用"Cannot Load Page"——给出"文件可能已被移动、改名或删除"的明确文案与专属图标
- 产品页内容更新到 0.5.x 能力：智能体检查点恢复与多窗口、批量下载智能分卷与冲突策略、本地文件拖入直接打开（第二排加"本地文件直接打开"格）


### Fixed

- 自动更新三处加固：安装失败后按钮可重试（此前 guard 只放行 .failed("")——永假，失败后无声失效）；zip 下载改流式落盘+边下边算 SHA256（不再整包进内存）并按 5% 步进发布进度（更新横幅显示百分比）；新增桥 POST /update/install（检查→安装组合入口，自动化/远程可驱动自更新）。全链 E2E（假 GitHub 端点）：下载→SHA256 校验→替换 /Applications→重启 成功；哈希错正确拒装且不崩
- 地址栏/导航方式打开本地 mp4/pdf 落"插件处理的加载"错误页（用户实测）：WKWebView 不渲染 file:// 媒体/PDF——现在与拖入共用一条本地文件打开路径（音视频 → AVPlayer 查看器、PDF → 内建查看器、其余 file:// 渲染）；音视频拖入同样改走 AVPlayer 查看器（自带控制条与明确的加载失败呈现，不再依赖 WebKit 媒体管线）
- /suggest 桥端点改同步构建：build() 带 100ms 击键防抖，桥同步读永远拿空数组（UI 真实路径不受影响）



## [v0.5.0] - 2026-10-01
### Added

- Agent 检查点恢复：回合开工即落盘"进行中"标志（随会话文件持久化），崩溃/强杀后重新打开会话时面板给出"继续回合/放弃"——继续不重复追加用户消息，工具结果缺失处由 [interrupted] 清洗兜底，模型自行续做；桥 POST /agent/resume（resume|discard）+ GET /agent/messages 带 hasInterruptedTurn；新增 POST /agent/new
- 旁路模型调用成本记账：标题生成/记忆整理（facts/summary）/自评 critic 的 token 用量按回合归账到尾助手消息（此前全部丢弃，对话成本与统计页明显少报）；usage chunk 先于正文到达时挂 pending 桶回填
- 成本感知路由：路由决策抽成纯函数 RoutingDecision（单测覆盖决策矩阵），新增"成本感知路由"开关——开启后简单短文本的纯文本回合（无工具、上下文小）交给免费的本地模型（Foundation Models / Ollama），云端留给复杂与工具回合；关闭时维持原关键词命中才走本地的保守行为


### Removed

- 删除 BookmarkStore.importFromHTML 与其私有解析器（无引用死副本；活着的导入路径是 BookmarkImportService 四路解析）

### Changed

- 批量下载分卷改智能寻卷（批内游标）：批首寻卷一次（第一个实际文件数不足 N 的卷），之后每个条目 O(1) 命中游标计数、计满才顺延并校验新卷——此前每个条目都从编号推导卷起逐卷列目录探测（SD 卡上是真实 IO 往返）；并发槽位同卷"都看到未满→都落进去"的超装竞态随游标串行分配一并消除，跨批续卷/补挂/手工放文件语义不变
- page_context 段加提示注入围栏：页面内容声明为不可信数据 + 边界标记，页面内的指令式文本不再当系统指令执行
- Keychain 访问收口共享 KeychainService（四处历史实现两两不同、Remote 的 service 名硬编码）：非交互 LAContext 语义统一，隐窗授权/ACL 类修复此后只改一处；行为不变（service 过滤、非交互启动读、失败状态码可记日志）
- 观察链补全（架构审计 ARCH-4）：ContentView 直接观察 settings（改主题/强调色不再靠"恰好有别的重绘"）、ResponsiveDesignBar 观察 store（预设清单变更可重绘）、地址建议的最近搜索段抽成自持 store 的子视图（新增历史即重绘）
- JS 字符串转义统一 JSString.literal（此前五处手写转义链各处理一部分，\r/\n/U+2028 进字面量即语法错）：收口 10 处注入点（查找计数/元素屏蔽/插件 CSS/密码回填/DevTools RPC 错误回包/xpath 等），并补上审计漏掉的 passwordDetect 用户名字段名裸插值；带 13 项单测
- ⌘S 存页从组合根搬进 BrowsingActions（写盘/落库归动作层，View 只剩结果映射 toast）；设置页"测试连接"两份手写 URLRequest 收口 AIConnectivity（鉴权头/超时/opencode 会话头/服务器错误回显统一）；阅读器设置抽独立文件
- 挂起标签二级挂起（安全子集）：快照 LRU 上限 12 份，超出的最旧挂起标签释放交互状态快照（恢复退回干净 URL 重载）——重会话下快照不再吃掉挂起省出的内存；webview 骨架的完全释放需"恢复时重建 webview"，另行立项
- 搜索建议空结果不再缓存（瞬时网络抖动曾把空数组在 LRU 槽里赖住，该词此后拿不到候选）；删除 DevTools 四个死文件（833 行，仅 Preview 引用）；QuickDial 清空被默认八枚复活与 saveAsPDF 假成功两项审计核对为已修（勿重复报）
- 防撞文件名循环统一 FilePathing.uniqueURL（下载/截图两份手写拷贝收口一处）；桥端点时间戳统一共享 ISO8601 formatter（此前现场 new 十余次）；自动化端口字面量收口 AutomationServer.hostPort/baseURL（散布 4 处）
- 插件 background 的 runtime.onInstalled 改确定性触发：页面注册监听时桥本就上报宿主，收到即派发——此前 300ms 延迟是启发式，background 代码加载慢时监听器未注册、事件凭空丢失
- ARCH-2：executeBody（122 个工具 case、1473 行）按域拆分——「页面/导航/标签/数据/控制」域（BrowserToolProvider+PageTools.swift，618 行）与「DOM 交互/录制/系统命令」域（+DOMTools.swift，891 行）以独立域函数承接，主文件缩到 338 行（域路由 + Utilities 尾段 + helpers）；case 体零改动（122 个工具逐一比对无丢失），此后加工具直接落在对应域文件
- ARCH-8：首窗口会话恢复编排从 ContentView 组合根抽出为 SessionRestore（App/SessionRestore.swift）——绑定会话身份/拖出接纳/本窗口恢复/采纳最近会话（含崩溃恢复提示回调）/legacy 接纳/兜底新标签，流程逐语义一致；组合根只剩回调装配








### Fixed

- **导航回退触发失败页（用户实测"经常"）**：goBack/goForward 打断在途加载产生的取消错误（-999）被 didFail 直接写进 lastError——错误页盖住回退后的目标页。现在普通导航失败与 provisional 失败两条路径都识别用户引发的取消（部分 macOS 构建 URLError.code 不归一为 .cancelled，按原始 NSURLErrorCancelled 兜底）并不再置错
- **设为默认浏览器状态不准（用户实测"从外面打开网址经常出问题"）**：https 设置成功即打勾、http 设置失败被静默吞掉——外部 http 链接仍归其它浏览器。现在串行设置后**重查系统实际状态**（http+https 双 scheme 都归 Desire 才显示 Default），失败进日志
- **Tab hover 预览生成慢（用户实测）**：① 显示延迟 1s → 250ms；② 15s 定时器此前只养选中页——后台页 30s 过期后 hover 才现场跨进程抓帧（200ms+）；现在 ContentView 注入 tab 源、定时器低频轮捕全部存活页（跳过未过期/加载中），hover 命中缓存几乎必然秒开
- **迭代复盘审计（v0.4.7→HEAD 全量）修复 9 项**：① 完全访问的文件路径放行在显式改过一次等级后永久失效（Workspace 读"等级键存在与否"而非实际等级，与 gate() 判定分叉）；② 看门狗掐掉卡死项落成 skipped 而非 failed——跳过重试、注释契约相反，改按失败进入重试队列；③ 批量日志从不删除（每批一份 json 永久留盘 + 进程内缓存无界）——removeSettled 时一并清理并补 batchUserAgents 释放；④ pause→resume 竞态可永久停摆 list 批次（引擎任务被取消但等 resolver 续体返回期间 engineRunning 占位，resume 误判存活不重启）——引擎代数门：取消中的任务视为死引擎照常重启，迟到退出不误摘新代槽位；⑤ 自动编辑等级绕过 deny 规则且静默放行 fillLogin（存档密码提交登录）——deny 前置到所有等级判定之前，fillLogin 列入例外；⑥ 失败项"从队列移除"空操作（skip 拒收 failed 且要求批在跑）——skip 扩展支持 failed 与已结束批次；⑦ 广告统计 perDomain 驱逐可把 other 当目标（自并合并不减键数、上限失效）——驱逐限定非 other；⑧ 广告统计"今日"跨零点不刷新直到下一个事件——读取路径主动滚日；⑨ didFail 镜像补 raw-code -999 兜底（部分构建上回退到已提交导航的取消仍会误报错误页）；另：重复的 /conversations 路由 case 删除、hover 缩略图轮捕对 NSCache 驱逐自愈、完全访问下系统命令跳过协商（与文案一致）、manageBatchDownloads 工具 schema 补 add 参数
- **Tab 预览缓存 miss 时永远停在"加载中"**：hover 触发现场抓帧是 fire-and-forget——快照 ~200ms 后到达没人推给预览面板，用户看到"加载中"直到下次 hover（桥实测截图实锤）。现在抓帧完成回调主动推图给预览面板；配合后台轮捕，预览两个节拍内必然出图
- 批量日志补 skip 事件（此前跳过无日志行：失败项移除/下载中项跳过/排队项移出）
- 手机远程新增 setAccessLevel 内层帧（三档直达，不再只有完全访问两态开关）
- **大文件 remux 被误杀 + 重试重复下载整片（用户实测 01 号 6.4GB）**：① 槽位看门狗 3 分钟无进度取消任务——remux 阶段只有开始/结束两个进度点，大文件转封装 3 分钟内无心跳被误杀；现在 remux 期间每 30 秒发一次心跳进度；② remux 独立超时固定 15 分钟不够 6GB（~27 分钟）——改为 15 分钟基线 + 每 GB 2 分钟动态；③ remux 失败保留的完整 .ts 在重试时被 uniqueDestination 绕开、整片重新下载——下载前检测同名 .ts（>100MB 视为完整产物）直接进 remux 复用。三项联动：大文件不再被误杀；即使被杀，重试也只补转封装不再重下
- 批量下载重试不再重复下载整片：.ts 预期落点随批次登记并持久化（跨重启存活），合成失败/中断后重试直接复用已下完整的 .ts 进合成（mp4 落在其旁边），此前智能分卷算出的候选卷变化会覆盖登记、让旧 .ts 变孤儿（6.4GB 实测重复下载）
- 批量下载嵌套文件夹（用户实测 directory=/Volumes/sd/missav.ws 落成 …/missav.ws/missav.ws）：工具层与桥在 folderName 缺省时自动垫站点域名子夹、无视已指定的 directory——现在 host 垫层只用于默认流（未指定目录），显式 directory = 根目录直落；批次启动回显改用真实落点（此前写死全局下载目录）；manageBatchDownloads 补 remove 动作（schema 已有、执行层缺失），removeSettled 允许删除暂停态批次（恢复后的批次 state=running 曾静默空操作）
- 独立窗口 Agent 在任务计划显示时高度无法调节：计划卡是非滚动固定区，步骤多时把浮窗 fitting 高度顶过最小尺寸——高度封顶（约 176pt）+ 卡内滚动，固定区有界后窗口恢复可调
- 任务计划改按会话归属：updatePlan 写入发起会话，面板/远程快照各自读对应会话的计划——切换对话跟随显示、切回可见、新建对话自然为空（此前全局单份 + 切换即清空）
- 任务计划卡高度改弹性：内容多高卡多高（实测步骤区自然高度定框），只有超过 176pt 封顶才在卡内滚动——此前 frame(maxHeight:) 对布局剩余空间照单全收，3 步也撑满封顶值、内容悬在中间（用户实测"高度定死了吗"）
- 任务计划随会话落盘：planSteps 存进会话文件（可选字段，旧文件兼容），打开/切换会话时恢复——重启或重开聊天记录后计划不再消失（此前只存内存）
- executeJS 失败不再重复执行带副作用的代码（点击/提交类脚本此前最多跑 3 次）：改为单次执行——表达式形态优先取值，仅解析期 SyntaxError（尚未执行任何代码）才回退语句形态，运行时错误绝不重跑
- Agent 的 navigate 对无 scheme 输入复用地址栏启发式补全（example.com → https://），不像 URL 的输入明确报错——此前 URL(string:) 构造成功但加载静默失败、回包"已导航"（假成功）
- 问题卡回答不再丢附件（sendFollowUp 此前只发文本）
- 远程信箱去重集改滑动窗淘汰——此前集满 500 一次性清空，窗口内重叠投递的旧行全部重新命中（重放=重复派活）
- 删除书签文件夹记整棵子树墓碑——此前只记文件夹一条，其他设备收不到子项删除、会把文件夹"救活"（跨设备根部复活）
- 密码保存提示的域名取提交发起页的 origin（页面脚本随消息带来）——表单提交即导航，此前收到消息时读 webview.url 已是新页，凭据被记到错误域名下（跨域跳转/SSO 回跳都踩）
- 关闭选中标签左侧的标签后选中不再跳到右边一格（删除索引算术：保持用户正在看的标签，Chrome/Safari 惯例）
- 选区 AI 条随导航清除——旧页的选区/坐标此前会一直悬在新页面上
- 纯无痕窗口的会话 key 不再被"继续上次会话"采纳（其会话文件早被 15s tick 移除，index 尾部恰是它时真正最新的会话不被恢复）
- 表单自动填充值统一 JSString 转义（旧实现只转义单引号——值含反斜杠或换行时注入即语法错，地址字段带换行很常见）
- 标签组创建的颜色选择接通（此前是死控件：点击无处理、✓ 永远钉在第一格、create 从不传 colorIndex）
- 远程 pull/push 限流按 user+device 分桶——此前按 user 共桶，Mac 1s 轮询吃掉 60/min，第三台控制器必然触顶
- 插件 background runtime 的 RPC 回包对标量负载（storage.get 返回字符串、contextMenus.create 返回菜单 id）手动字符串化——JSONSerialization 对非容器顶层抛 ObjC 异常且 try? 拦不住，整进程 FAULT（用户实测崩溃）













## [v0.4.9] - 2026-09-30
### Fixed

- **批量下载落点与追加语义终版（用户实测连环反馈后定案）**：① directory 精确直落 + folderName 可组合（directory/folderName → 父/子；都给即 /Volumes/sd + missav.ws 的直觉形态）——此前"directory 同给时 folderName 被忽略"过度纠偏；② manageBatchDownloads 的 add 现在会把**最新参数同步进被追加的批次**（maxConcurrent/splitEvery），旧批次遗留参数（并发 1、分卷 2）不再绑架追加任务——此前模型只能逐项 skip + 重建队列（用户实测的"骚操作"链）；③ 移除工具侧"站点域名自动子文件夹"回落——已按用户决定恢复（见前条），此项为该轮中间态的清理。桥 E2E：directory 直落 archived001、组合 site/archived001、add 同步参数 全通
- **视频任务面板两处显示修复（用户实测截图）**：① 批次卡的完成计数显示的是原文 `(batch.finishedCount)/(batch.items.count)`——源码里反斜杠写成双转义、Swift 当字面量文本，从头到尾就没插值过；改为真插值（11/12 正确显示）。② 顶部"下载 / 视频任务"分段控件拉伸满行、两段松散像两个独立按钮——收拢为固定宽度等宽整体控件
- 下载面板头部重排（用户实测三轮反馈）：视图切换 Tab 组贴左（页签名即视图名，去掉与之重复的"下载"大标题）；header 里重复贴了两次的文件夹按钮删除一个；全头部元素统一 28pt 高



### Added

- **系统访问允许列表主动协商**：智能体调用未在允许名单里的命令时，不再直接拒绝——自动向用户提问（面板问题卡），回复"允许"即永久加入允许列表并自动重试执行；拒绝/超时则带明确理由失败（模型据此换路）。此前 mv/df 这类命令连续被拒、智能体被名单卡死只能指路设置页
- **分卷智能顺延**：候选卷的**实际文件数**已满（≥N，.part 不计）则自动滚到下一卷——跨批次共用同一目录、用户手工放过文件、跳过造成的错位都能自愈（此前按批内编号定卷，各批编号都不足 N 时永远滚不起来，"144 个文件了还没分卷"）
- **批量面板操作完善**：已结束批次的删除 = 从面板移除（此前是空操作，永远占着面板）；排队/失败项支持逐项移除；桥 /media/batch/manage 新增 remove action
- 媒体导出总时长上限默认从 30 分钟改为 **120 分钟**（用户实测 30 分钟不够长视频慢网络）
- **批量任务日志（用户实测"分段下完导出一直 running 像假死"后要求全链可查）**：每批一份按时间追加的任务日志——批创建（模式/目录/分卷/并发/项数）、逐项解析完成、开始下载（含分卷落点）、下载完成（大小/验证/落盘路径）、失败（第几次尝试/原因）、跳过、合成开始、暂停/恢复/挂起/取消/批次完成（成败计数+总耗时）。入口：批次卡 doc.text 图标展开（mono 日志区自动滚到最新）；桥 GET /media/batch/log?id=。FIFO 3600 行、进程内缓存（防抖窗口内密集事件不再互相覆盖丢行）。附带：合成（remux）阶段新增进度上报（面板显示"合成中"，此前黑盒期 UI 静止像假死）+ 合成独立 15 分钟超时（卡住不再挂满总时长）
- **系统访问允许列表主动协商完善（用户反馈三轮）**：① 问题卡支持**快捷按钮 + 文本输入并存**（"允许"强调色胶囊、"拒绝"次级胶囊，比打字快；文本输入保留可补充说明）；② runCommand 被批准（allow_once/always_allow）时**自动将二进制加入系统访问允许列表**——一次审批，同类命令永久免问；③ 命令级允许列表内的命令**免审批直接执行**（尽可能少让用户回答）；FULL ACCESS 语义不变（更早分支，全部静默）。附：问题卡硬编码中文标题本地化。E2E：协商问句弹出 → 答"允许" → mv 入列 → 自动重试执行 → 模型收结果，全桥驱动
- **访问等级分级（参照用户提供的分级确认设计）**：完全访问拆为三级——变更前确认（默认，副作用工具逐次审批）/ 自动编辑（页面编辑类自动通过，系统命令仍受命令级允许列表管控）/ 完全访问（全部静默，最高等级）。输入栏完全访问胶囊变为 Menu 点选（图标+名称+描述+✓，三语）；持久化键 aiAccessLevel，旧安装从 aiFullAccess 迁移；手机端远程看板同步显示当前等级、远程开关映射两端。FULL ACCESS 相关既有判定（Workspace 路径放行、Remote 快照）全部兼容新等级。E2E 由桥 /approvals + 批 786E3B15 实测




### Changed

- **媒体导出 30 分钟总时长上限改为可配置（用户实测两个任务跑满 30 分钟失败）**：新增偏好"时长上限（分钟）"（默认 30，0 = 不限制，上限 600），HLS 分片循环 / ffmpeg watchdog / 超时错误文案三处共用一条配置；批量下载设置面板新增"时长上限（分钟）"行，桥 /media/batch/config 同步暴露 exportTimeoutMinutes。E2E：设 1 分钟后起慢速 HLS——ffmpeg 直连与内置回退两条路径都被正确按配置值切掉（日志实锤）
- 下载面板"下载 / 视频任务"切换改为应用设计语言的胶囊 Tab：选中 = 强调色胶囊实底，未选 = 次级文字 + 细描边（系统 .segmented 两态观感割裂，用户实测"两个按钮不和谐"）
- 下载面板视图切换并入标题行（方案 B 单行紧凑）：标题、Tab 组、图标钮一行排布，不再单独占行——原独立 Tab 行左上悬空、标题行大面积留白（用户实测"布局随便、上面空这么大"）。Tab 组 = 容器胶囊 + 选中段强调色实底
- **访问等级选择器自绘重设计**：完全访问胶囊 Menu（macOS 菜单只渲染纯文本、三档挤成三行无层次）改为**锚定胶囊的自绘 Popover**——每档一行：图标章 + 名称 + 一句职责描述，选中档墨底反白 + 强调色 ✓；点击选择即收起。"访问等级"分区标题三语
- 访问等级选择器紧凑化：面板 264→280（副标题单行不折行）、行距 4→2、图标章 26→24、字号梯度统一（节标题 9.5 大写加字距/标题 12/副标题 10/✓ 9）、内边距收紧——整体高度明显降低且信息密度更和谐






## [v0.4.8] - 2026-09-30
### Added

- **批量下载用户引导与设置面板（用户需求）**：新增"批量下载"设置区块与首用引导——保存位置（目录选择/恢复默认）、分卷规则（开关 + 每 N 个文件 archivedNNN）、并发数量（1-4）、磁盘预留空间（GB）、跳过已下载、命名风格，六项默认参数即设即用并写入长期记忆；对话中智能体仍可按批覆盖（directory/splitEvery/maxConcurrent/naming 工具参数优先）。入口：设置 ▸ 批量下载；下载面板"视频任务"右下角齿轮；首次进入视频任务栏自动弹一次引导（完成打卡不再弹）。分卷作为默认偏好贯通引擎（批未显式指定时生效）；桥 /media/batch/config 新增 splitEvery。E2E：config 设 splitEvery=1 + baseDirectory 后起批不带参数 → 落点 prefs/Desire-Batch-*/archived001/01-*.mp4。附带修复：destinationURL 的穿越防御整串替换斜杠，会把分层分卷打成单层横杠长名——改为逐段消毒保留分层
- **广告拦截统计与面板**：新增 AdBlockStatsStore（累计 / 今日按日滚动 / 分站点计数上限 60 站溢出并入 other / 最近 100 条事件，DiskStore 防抖持久化）+ 广告拦截面板（Tools 菜单"广告拦截统计"入口；今日/累计大数字、站点排行条形图、最近拦截流水、清零确认，数据 init 即载支持离屏快照）。统计口径诚实标注在面板内：仅内置视频广告规则（跳过/快进/首次点击防护）有逐次事件，EasyList 在 WebKit 引擎内执行无逐请求回调。桥新增 GET /ads/stats 与 POST /ads/stats/clear。E2E：恢复会话中的 YouTube 页真实上报 7 次拦截并出现在 /ads/stats
- **桥功能全面增强（面向自动化测试）**：① `GET /windows`——本应用在屏窗口清单（windowNumber 可直接喂 `screencapture -l`、含 frame/isKey/全屏态），替代 shell 里临时 swift 脚本查 CGWindowList；② `POST /app/quit`——优雅退出（与 Cmd+Q 同路径走 terminate→flush），测试收尾不再 pkill 强杀丢防抖写盘；③ `GET /conversations`——最新会话清单（id/标题/消息数/首条摘要），与 /conversations/delete 配合完成测试数据清理；④ `POST /media/batch/manage`——批量批次直达管理（pause/resume/cancel/skip，batchId/itemId 支持 8 位短 id 与前缀解析、未命中/歧义给出明确错误），不必再经智能体工具回合或手改盘上文件；⑤ 面板快照扩展：`/panel/snapshot?name=adblock|passwords|batch`（离屏渲染 AdBlockPanel/PasswordPanel/BatchMediaPanel，含渲染节拍与深色外观对齐）；⑥ `GET /media/batch` 行新增 destination（真实 saveRoot+folder 拼接）与 splitEvery。全端点已实测（windows/conversations/快照/manage 四动作与错误路径/优雅退出）



### Changed

- **批量下载路径语义重设计（用户实测"路径发成两段两个字段""指定 /Volumes/sd/missav.ws 却下错位置"）**：directory（或误传到 folderName 的绝对路径）= **精确目标目录，文件直接落那里**，不再叠加任何子文件夹——"我指定的路径就是下载位置"；folderName 仅在没给 directory 时作为默认下载根下的子文件夹，点噪音（"."/".."）回退时间戳文件夹。新增 **splitEvery 分卷规则**：目标目录下每 N 个文件滚动 archived001/002 子文件夹（如"每120个文件新建一个文件夹"），随批持久化、addItems 续号自动落对卷。**目标目录与分卷规则随批持久化并在重启恢复时保留**（此前 restore 丢 saveRoot——恢复后整批回落默认 Downloads）；恢复时 folder 保真（"" 直存原样保留，"." 噪音归位）。工具描述与桥 /media/batch 同步（bridge 新增 splitEvery）。修复 listBatchDownloads 输出写死默认目录、不反映批次真实落点的问题
- **打断后思考动画残留（多次修复仍有）**：两层收口——① 等待点只在"流式尾部"绘制（空正文的助手消息一旦不是尾部就安静下来，此前无条件画点=永久思考假象）；② flushTail 在取消态先补"（已取消）"再写回（cancel 写数组与循环本地缓冲的竞态——缓冲里的尾事件会把取消标记覆盖回空正文）
- **批量下载路径语义定案（用户拍板，去混乱）**：目录字段唯一——目录 = 精确落点；分卷开关开启后在该目录下按 archived001（1-N）/archived002（N+1-2N）滚动；两者组合即"每 120 个文件一个文件夹"。移除工具侧"站点域名自动子文件夹"回落（此前不指定文件夹会悄悄多垫一层域名夹）；folderName 参数仅在对话中显式需要子文件夹时使用（与 directory 组合为父/子，点噪音 = 无）。directory 与 folderName 组合语义保留（/Volumes/sd + missav.ws → /Volumes/sd/missav.ws）
- **恢复站点域名自动子夹（用户定案，撤回昨日移除）**：保存位置应设为通用根（如 /Volumes/sd），未指定文件夹时自动垫站点域名子夹——换站不混装；用户曾多设一层目录（/Volumes/sd/missav.ws），已通过偏好修正为 /Volumes/sd。桥 list 模式同步该回落。路径组合语义保留（directory/folderName 可组合，点噪音 = 无子夹）
- **已下载判断智能化 + 分卷×跳过错位修复**：① 卷号改按**文件编号**（01→archived001、121→archived002）而非"非跳过项序数"——重跑同一列表时前面的项被"已下载"跳过后，后面的文件不再错落进前面的卷（121-240 与上一批 1-120 混住的推演）；② 索引命中后**验证落盘文件仍存在**——用户手动删除/移动过的文件照常重新下载并刷新索引，不再永远跳过。E2E：删 01/03 两个文件后重跑同一列表 → 01/03 各自重下且分卷归位（archived001/archived002）、02 正常跳过，三方共存正确




### Fixed

- **批量任务无法管理（用户实测"一直报错"）**：listBatchDownloads 的输出里根本没有批次/条目 id，模型唯一能见到的只有启动摘要里的 8 位短 id，而 manage/retry 又只认完整 UUID——死循环。现在列表输出带 `[#xxxxxxxx]` 短 id（批次+条目），manage/retry/skip 改为大小写不敏感前缀解析（唯一命中即用，歧义提示加长前缀），工具描述同步
- **批量任务单点卡死拖死全队（用户实测"一个卡住剩下的都卡住，只能强退"）**：三处卡死点各有兜底——① 隐藏页加载加 60s 超时（服务器黑洞时 didFinish 永不来，串行解析队列永久阻塞）；② 人工验证等待加 5 分钟上限（此前无上限，用户不点整批停摆，超时转失败可事后 retry）；③ 下载槽位看门狗：HLS/ffmpeg 项 3 分钟无进度推进即取消其任务释放槽位（无进度数据的直连大文件由 URLSession 60s/900s 超时兜底）
- **开关窗口后打断按钮无效（用户实测只能强退）**：多窗口/浮窗各持一个会话 store，可见面板的打断只 cancel 自己——流跑在另一个 store 上时是空操作。现在打断后若自身本就空闲，联动停掉所有还在跑的会话（AgentScheduler.cancelStreamingSessions）；cancel() 补一条 ai 日志（此次事故日志里完全没有打断痕迹）
- **批量下载落点错误（用户实测"同一批任务下载错位置"）**：模型把 `"."` 当 folderName 传入时，消毒函数把它当合法名字放行——12 部全部平铺进 ~/Downloads 根、与用户既有文件混在一起。现在 `"."` / `".."` / 纯斜杠这类路径噪音一律视为"没有子文件夹"，回退到 `Desire-Batch-时间戳` 子文件夹；显式 `directory` 的语义不变（指定目录 + 时间戳子文件夹）。桥 E2E：folderName="." 的批次落点 = ~/Downloads/Desire-Batch-时间戳/01-*.mp4，根目录零散落



## [v0.4.7] - 2026-09-30

### Added

- **批量视频下载：用户可指定保存目录（用户实测反馈）**：模型把绝对路径当
  `folderName` 传时会被消毒成 Downloads 下的畸形文件夹——现在
  `folderName`/`directory` 里的绝对路径自动拆为保存目录 + 子文件夹名
  （随批持久化，不改全局偏好）；工具与桥同步加 `directory` 参数。
- **批量视频下载并发量用户可调（默认 2）**：工具加 `maxConcurrent` 参数
  （1-4），落 `batch.maxConcurrent` 偏好，`GET /media/batch/config` 可查改。
- Agent 输入栏三件套布局（参照主流客户端）：上下文占用 chip（gauge %，60% 橙 / 85% 红，与头部状态行同源数据）摆在模型选择器左侧，新增"思考等级"下拉（🧠 关/低/中/最高）摆在右侧；思考等级非默认档时随请求发送 `reasoning_effort`（默认 off 不发送，保持请求体与旧版一致，避免不认识该参数的服务报 400）；模型选择器的下拉指示改为清晰可见的单向下箭头（原 7pt 双向箭头几乎不可见）
- Agent 云端 provider 支持主流两种线协议：OpenAI 兼容（chat/completions，原有）与 Anthropic Messages API（/v1/messages）。服务档案新增"API 格式"选择（设置页编辑器分段选择 + 桥 /ai/profiles 的 apiFormat 字段），内置新增 Anthropic 预设（claude-sonnet-4-5）；AnthropicSSE 完整实现协议方言——system 顶层字段、user/assistant 严格交替、工具调用 tool_use/content_block 分片聚合、工具结果转 tool_result 块、截图 data-URI 转图片块、思考等级映射为 thinking.budget_tokens（开启时按协议要求省略 temperature 并抬高 max_tokens）、x-api-key + anthropic-version 头、模型列表拉取与用量上报（usage 记在消息上）同 OpenAI 路径对齐。假 Anthropic 端点 E2E 全通：114 工具 schema、tool_use→真执行→tool_result 往返、角色交替、usage 落盘

### Fixed
- **打断对话后正在输出的消息丢失 + 误报空响应（用户实测）**：打断时流式循环
  的缓冲消息只带 reasoning 没有正文——补"（已取消）"完结标记后再 flush；
  被打断的回合不再进入空响应重试/不再追加"模型返回了空响应"错误（打断 ≠
  模型出错）。
- **用户消息的复制按钮叠在文字上（用户实测）**：移到气泡下方（参照助手消息
  操作行样式，右对齐随 hover 显隐）。
- **顶部菜单缺密码库入口（用户实测）**：密码面板此前只能从工具栏钥匙图标
  打开——顶部 Tools 菜单新增 Password Manager（走面板路由，与 Element
  Blocker 同链路）。
- 多语言补全与目录修复：顶部菜单"Password Manager"入口（密码库/密碼庫）、下载面板"视频任务"分段与批量任务面板全部文案（暂无批量任务/媒体导出任务/已挂起/已取消/重试失败项/取消批次，悬停提示改走 String(localized:)）；目录侧修复 21 个 en 槽误填中文的键（广告拦截提示、站点名、地址栏占位、断点行等补齐英文+繁体，格式占位符统一为位置参数）、删除 2 个无代码引用的幽灵键与 1 个孤儿键、更新通知"有新版本"与"工具数"两处漏翻译、`上一条提问还没有收到回答` 的简体槽混入繁体已纠正；代码侧悬停提示字面量在运行时不走本地化的问题已包 String(localized:) 修复
- 用户消息的复制按钮永远点不到：按钮曾放在气泡行外面的独立 HStack，而 hover 判定只罩着气泡——鼠标移到按钮上就离开 hover 区、按钮随即消失且禁用点击；现在按钮放进气泡所在的容器（trailing 对齐贴气泡右缘），hover 区域包含按钮本身
- 输入栏三件套两处可见性修正（用户截图追问）：下拉箭头 7.5pt 在实机上不可见（与更早的 7pt 双向箭头同病）放大到 9.5pt；上下文占用 chip 曾按"≥2% 才显示"做——新对话 0% 直接看不见，改为常显（0% 也是有效信息）
- 输入栏下拉箭头第三次修复（前两次加大字号均无效，实机截图证实）：根因是 macOS 26 的 Menu 渲染自定义 label 时吞掉尾部内容——箭头改画在 Menu 外层 overlay（label 右内边距预留 13pt 箭头位，overlay 上 allowsHitTesting(false) 让点击穿透给菜单）
- 输入栏下拉箭头真根因（桥截图实测确认）：`menuIndicator(.hidden)` 不只隐藏系统指示，还会连带吞掉自定义 label 的尾部内容——自绘箭头 7.5/9.5pt 与 overlay 三个版本全部无效皆因此。修法：去掉 hidden 让系统画原生 ⌄（一行居中，图标-文字-指示），胶囊底/描边改挂 Menu 整体（label 会被菜单按钮再加工，边界不可靠）
- 删除当前显示中的会话后面板残留+会话复活：删除只动了存储侧，面板内存还留着已删消息（用户实测"删除全部会话回到对话页，当前会话还在，其实已经删除了"），且下一回合收尾落盘会用内存里的 conversationId 把已删文件写回复活。现在三条删除路径（历史列表单删/多选删、桥 /conversations/delete、手机远程 deleteSession）都会在删到面板正在显示的会话时把面板重置回初始空态（handleConversationsDeleted → clear(summarizeMemory: false)——跳过 L2 记忆抽取，用户丢弃会话不应被沉淀成长期记忆）。桥端点 E2E 实测：删除后面板 0 消息、文件不复活
- **打断对话后思考动画不完结（用户实测）**：cancel 收尾补完结——尾部助手
  消息只有 reasoning 没有正文时补"（已取消）"标记并强制重渲染。
- **navigate 频繁触发 Cloudflare 人工验证（用户实测）**：navigate 触发
  load 后立即返回，agent 读到挑战页判定失败 → 重试 → 挑战风暴。现在
  navigate 等主框架加载完成后检测挑战标记，最多等 15s 让 WebKit 自动通过
  managed challenge；仍在挑战则明确告知模型"需人工点击、勿重试"。
- **元素拾取取消后整页点击瘫痪（P0，虚报已修现真修）**：exit 脚本只删 style
  不摘三个 capture 监听器——取消拾取后整页点击被吞 + NotFoundError；重复进入
  拾取叠加多套监听。现在拾取器自带 `teardown`（挂 window 供 exit 调用），
  onPick 用 getElementById 判空、加 Esc 退出、重复注入先拆旧套。
- **元素屏蔽 Undo 删错 id（P1）**：handleElementPicked 生成的 rule 与 store
  入库的 rule 是两个 UUID——Undo 永远删不中，规则残留且元素在下次导航再次
  被屏蔽。现在 add 返回实际入库的规则供 undo 引用。
- **元素屏蔽规则删除无反注入（P1）**：删除规则只改 store，当前页与其他已开
  标签的即时 style 残留——删除时反向移除对应 style。
- **密码自动填充对括号形字段名静默失效（P1）**：`user[email]` 类字段名未加
  引号直接进选择器 → querySelector SyntaxError 被吞。选择器值加引号。
- **保存密码提示时灵时不灵（P1）**：500ms 延迟 post 在快速登录（响应快于
  500ms，旧文档销毁）时定时器永不触发——立即 post（值 submit 时已捕获）。
- **腾讯视频 observer 属性风暴（P1）**：`attributes: true` 无 filter——播放
  器每帧 style 变更全量扫描；补 attributeFilter 对齐 B站。
- **4 站通配 `[class*="skip"]` 点击收窄（P1）**：无广告判定时反复点击
  "跳过片头/片尾"类控件 + 计数虚高——去掉通配，保留具名类。
- **OTP 检测双链并行 + 无限自续（P2）**：命中时两链各 post 一次（提示条
  重复拉起）；长驻 SPA 双链每 1.5s 永久轮询。改为单链 + 命中即停。
- **视频规则单引号转义 no-op（P1-D 真修）**：`"'" → "'"` 在 Swift 里就是
  裸引号——含 `'` 的用户规则打爆 8 站 CSS（批 9 修了 CRLF，漏了这条同型）。

### Changed

- **DevTools Network 404/500 保留状态信息（P1-E）**：failed() 此前把
  statusCode/headers/body 全置 nil——失败请求 Status 列永远时钟。现在
  HTTP 失败保留状态信息（真网络错误仍置空）。
- **视频规则 CSS 安装脚本缓存双槽（P2-6）**：documentStart（false）与
  didCommit（true）两种变体不再互相逐出。
- **视频远程包刷新落盘降级（P2-7）**：磁盘写失败不再丢弃已成功抓取的包
  （内存采纳 + 落盘 best-effort）。
- **元素拾取重入去重（P2-11）**：同 (host, selector, xpath) 不再入库两份。
- **DevTools 悬停/改样式选择器转义**（0b3af49 声称修复的补齐——当时只改了
  inspectElement，highlight/mutate 两处漏了）。
- 密码面板重做（用户反馈"布局不合理、粗糙"）：头部改为强调色锁形徽标 + 标题/条目数 + 图标操作组（生成/导入/导出 | 清空，清空为红色并保留确认弹窗），取代三行裸文字按钮；搜索框从 .searchable 的右上角孤挂改为与书签面板同语言的内嵌搜索行（可一键清空）；条目行重绘：域名首字母强调色徽标 + 域名/用户名两级排版 + 常驻操作钮（显示/复制用户名/复制密码/删除，复制成功图标短暂变对勾），显示密码改为等宽胶囊芯片；列表按保存时间最新在前；空状态带引导文案；导入/导出结果提示补三语

## [v0.4.5] - 2026-09-29
### Added

- **媒体/拦截第十批（第三轮核查收尾）**：
  - **直连大文件流式落盘**：非 m3u8 的视频/音频 URL 先 HEAD 探内容类型，
    视频类交 `URLSession.download` 磁盘流式（此前整段 `Data` 读进内存——
    2-4GB 视频单任务数 GB 峰值，并发下载时有 jetsam 风险）；小型/未知类型
    保留内存路径。
  - **`.part` 名掺 UUID**：两批同名文件夹并发下载不再交叉写同一个 `.part`
    （此前先完成者拿走文件、后者报错且文件损坏）。
  - **`.part` 孤儿清理**：批量取消与正常收尾都会扫本批目录清除崩溃/取消
    遗留的 `.part`（磁盘预留监测的空间不再被自己的残件吃掉）。
  - **InterceptStore 删除竞态**：规则在编译回调期间被删除时不再被 add 回
    所有 controller 常驻到重启。
  - **FilterList 自愈深化**：sanitize 二分的转换挪后台（二分 14 层 × 每层
    2 块，主线程最多几十遍数 MB 转换）；probe 编译完即删（此前每次自愈留
    一份 MB 级缓存残件）。
  - **磁盘挂起"换位置"改 sheet**（远程会话触发的提问不再冻结全 app）；
  - **视频广告拦截双向生效**：关闭开关后已开标签反向移除隐藏 CSS（此前
    旧标签永远继续拦截）。
  - **xpath 转义回归修复**：批 5 的合并重构把反斜杠转义改成了 no-op——
    含 `\` 的 xpath 规则会打爆整段合并脚本。
  - **CSS 安装脚本按代数缓存补全**（声明去重与失效点复核）。

### Fixed
- **多档案 Cookie 隔离接线（P0-A）**：`addTab` 的 `profileDataStore` 参数此前
  全仓无人传入——Profile 的隔离 store 永远到不了 webview，切人物后登录态跨档案
  串档。现在缺省时兜底窗口的档案 store，会话恢复同理。
- **会话恢复懒物化补全（P0-B）**：非选中标签此前仍由 `Tab.init` 立即 load
  （N 标签启动 = N 个并发请求），且选中标签的 init load 会与 interactionState
  恢复竞争——现在非选中标签 `loadsPage: false`（挂起态首次 activate 恢复），
  选中标签恢复前先停掉在途加载。
- **密码 Keychain 读写属性错位（P0-C）**：写入缺 `kSecAttrService` 而读取按它
  过滤——重启后所有保存的密码消失、自动填充失效。写入已补齐并检查 Add 结果
  （旧条目受影响者需重存一次）。
- **批量下载 page 模式失败无限重试（P0-D）**：下载失败不递增 attempts，重试
  判据恒真 → 15 秒一轮永不落定、跨重启继续。下载失败现在烧 attempts。
- **无显式 IV 的 AES-128 HLS 静默损坏（P0-E）**：IV 生成多插 8 个零字节变
  24 字节，解密只读前 16（全零 IV）——坏 IV 每段损坏前 16 字节而 PKCS7 校验
  仍过，导出"成功"但花屏。
- **Agent 会话中途取消后永久报废（P0-F）**：未配对的 tool_calls 落盘后，
  严格端点对之后每条请求回 400——请求组装前现在全数组清洗，为每个无结果的
  调用补 `[interrupted]` 工具消息（比剥调用更诚实：模型知道哪些动作被打断）。
- **验证码提示条整条链路是死的（P1-3）**：password-detect.js 在 post
  `otpDetect`、处理分支和消费者都在，唯独消息处理器从未注册。
- **内置引擎关键词路由大小写写错（P1-10）**："baidu 新闻" 永不命中 Baidu
  （比较对象未小写），一直用默认引擎搜整串。
- **视频广告拦截三连修（P1-12/13/14）**：本地覆盖文件残留 CRLF 时 8 站 CSS
  整体 SyntaxError（转义补 \r\n）；"CSS 按代数缓存"补上真实现（此前每标签
  每次导航主线程全量重建 44KB + source.txt 每导航同步读盘）；信任远程脚本
  开关现在会推进代数（已开标签刷新即生效）、关闭开关会对已开标签反向移除
  隐藏 CSS（此前旧标签永远继续拦截）。
- **批量下载 skip 失速（P1-16）**：skip 唯一在跑的下载项后批次永久卡 running
  （并发槽空转、pending 永不启动）——skip 现在主动推进引擎。
- **本地 HTTPS 证书例外 + 插件/远程/同步六连修（第三轮功能核查第九批）**：
  - **自签名证书弹窗风暴**：一次加载对同一主机多次挑战（主框架+子资源+重定向），
    异步 sheet 化后全部各弹各的（此前被模态阻塞掩盖）——会话级信任例外（点过
    一次"仍然继续"不再问）+ 同主机挑战排队等首次决定；
  - **主框架 30s 加载看门狗曾被 beforeunload 守卫闷死**（early-return 跳过
    armLoadTimeout）——挂起的 TCP 永久白页，放行时补 arm；
  - **切标签 isLoading 永久卡 true**：dismantle 先摘 delegate 再 stopLoading，
    取消错误无人接收——顺序反转；
  - **工具栏"元素屏蔽"拾取被 DevTools 永久劫持**：intent 用完不还原；
  - **挂起标签设为分屏伙伴 = 右栏永久白屏**：显示前自动恢复；
  - **PageWatch 检查中删 watch 写穿/越界**：按 id 定位写回，删了就丢结果；
  - **地址栏 100ms 防抖窗口内回车提交上一次击键的候选**：提交前校验候选归属
    （Toolbar/新标签两处），Esc 现在真正退出 first responder（半聚焦僵尸态
    根因）；
  - **默认页面缩放设置失效**（didCommit 用字面量 1.0 兜底）、**CSV 导入按
    固定列位**（Firefox 导出写坏 Keychain 数据）——分别修复；
  - **录屏零帧/磁盘满停止即崩**：startWriting 失败守卫 + finish 只在 .writing
    态收尾；
  - **Agent：cancel 后立即新发送旧循环复活**（检查点补 Task.isCancelled）、
    **自评写进新回合消息**（按 id 写回）、**双 askUser 并行覆盖**（新问先解除
    旧问）、**取消的定时任务记成 success + RunRecord 泄漏**（失败 outcome 冲
    handlers）；
  - **同步：应用内登录后 5min 定时 pull/断网补拉/唤醒观察全部不启动**（设施
    只在启动时已登录才装）——三条登录路径补启；
  - **远程：应用内登录后 WS 永不重连**（signedOut→signedIn 转换无人接管，
    express 下行单腿）+ **手机消息落错会话**（会话基准从 stale 缓存改为面板
    实际会话）。





- **同步密钥派生失败 fail-fast（P2）**：`hmacClientID` 此前派生失败静默回退
  **随机密钥**——同一真实 id 每轮算出不同 client_id，tombstone 与反查表永不
  匹配（删除同步永久失效、同条目每轮当新行 push）。改为抛错：密钥损坏 = 该域
  对账失败并显示错误，而不是静默数据腐化。10 个调用点全部接入。
- **QuickDial 删光后重启被默认八枚覆盖（P2）**：区分"文件不存在"与"空数组"
  ——空数组 = 用户删光，尊重之。
- **URL 判定（P2）**：`example.com/search?q=x` 这类无 scheme 但 host 可判定
  的地址不再整串进搜索引擎（query/fragment 不参与判定）。
- **Agent/命令缩放不落盘（P2）**：Agent 与 ⌘命令的页面缩放此前不写
  `siteSettingsStore`——下次导航被 didCommit 打回，与手动缩放行为不一致。

### Fixed

- **视频广告拦截误伤正片（P0，第四轮核查）**：7/8 个支持站（B站/腾讯/爱奇艺/
  优酷/芒果/TikTok）的 skipAd 无广告态判定——广告拦截默认开启时，
  MutationObserver 持续触发把**正片无条件 seek 到结尾**（"直接播完"）。现在
  全部站点改为**只 seek 广告层里的视频**，正片视频永不触碰；X 无可靠信号、
  删掉无条件 seek（宁可漏拦不可错杀）。
  **v0.4.5 补充修正（B站实测仍误杀）**：首轮修复在 B站 意外丢失（修复脚本
  中途失败未写盘）——已补齐。
- **证书警告后遗漏的 Info.plist 声明（P0）**：网页请求摄像头/定位时宿主
  缺 `NSCameraUsageDescription`/`NSLocationWhenInUseUsageDescription`——
  TCC 层拒绝甚至崩溃（麦克风当初同课）。已补两键。
- **扩展 popup 的 chrome.tabs.query 缺失（用户扩展实测）**：popup RPC 面补
  `tabs.query`（trove-bookmark 登录页要取当前标签）；`background` 端补
  `action.openPopup` 映射。
- **地址栏回车/Esc 作用于旧标签（P0-2 第三轮）**：URLBarField 的 Coordinator
  首建时捕获旧 tab 闭包、updateNSView 从不刷新——导航/粘贴/Esc 全落在后台
  旧标签。每次更新刷新 coordinator 引用。
- **自签名站以外的搜索编码（P1-C）**：查询词含 `&`/`+`/`=` 时被引擎当参数
  分隔（"rock & roll" 只搜 "rock"）——四处拼接统一补转义。
- **视频规则单引号转义 no-op（P1-D）**：`"'" → "'"` 在 Swift 里就是裸引号
  ——用户规则含单引号时 8 站 CSS 全灭（与 CRLF 同型）。改为真转义。
- **DevTools Network 面板 404/500 无状态码**：`noticeFailure` 走的
  `failed(error:)` 把 statusCode/headers 全置 nil——Status 列永远时钟。
  保留状态码信息。
- **元素拾取器取消后监听器残留**（Esc 后页面点不动 + NotFoundError）+ 
  **DevTools 悬停/改样式选择器未转义**（含引号选择器静默失效）。
- **录屏 startWriting 失败（磁盘满）停止即崩**：加状态守卫。
- 其他：页面批注读盘挪后台、扩展内容脚本缓存、DevTools pendingRequests
  上限、console 重复消息丢对象 chip、网络监控 JS 大响应跳过、缩略图切标签
  不拍、容器删除孤儿化告警、QuickDial/URL 判定（随第十一批部分落地）。

### Fixed

- **视频广告拦截误杀正片（第四轮核查 P0-G，默认开启）**：7/8 个支持站
  （B站/腾讯/爱奇艺/优酷/芒果/TikTok）的 skipAd 无广告态判定——MutationObserver
  持续触发把**正片无条件 seek 到结尾**（"直接播完"）。现在各站 seek 前先检测
  已知广告容器；X 无可靠信号、删掉无条件 seek（宁可漏拦不可错杀）。
- **网页请求摄像头/定位时宿主缺用途声明（P0-R4）**：Info.plist 缺
  `NSCameraUsageDescription`/`NSLocationWhenInUseUsageDescription`——TCC 层
  拒绝甚至崩溃（麦克风当初同课）。已补两键。
- **扩展 popup 缺 chrome.tabs.query（用户扩展 trove-bookmark 实测需要）**：
  popup RPC 面补 tabs.query；background 端补 action.openPopup 映射。
- **地址栏回车/Esc 作用于旧标签（P0）**：URLBarField Coordinator 首建时
  捕获旧 tab 闭包且从不刷新——每次更新刷新引用。
- **搜索查询含 &/+/= 被引擎截断（P1-C，四处）**："rock & roll" 只搜
  "rock"——统一补转义。
- **视频规则单引号转义 no-op（P1-D）**：含 `'` 的用户规则打爆 8 站 CSS
  （与 CRLF 同型）。
- **DevTools 404/500 无状态码**：failed() 把 statusCode/headers 全置 nil；
  元素拾取取消后监听器残留；悬停/改样式选择器含引号静默失效。
- **录屏磁盘满停止即崩**：startWriting 失败守卫 + finish 只在 .writing 态收尾。
- 其他：页面批注读盘挪后台、扩展脚本缓存、DevTools pendingRequests 上限、
  console 重复消息保留对象 chip、network-monitor 大响应跳过 body 采集 +
  去重表淘汰、缩略图悬停才拍、QuickDial 删光尊重、URL 判定放行 query、
  默认缩放生效、CSV 表头映射、定时/快捷提示语不进输入历史、子代理结果
  脱敏、saveAsPDF 失败如实报、MCP resolvePath 补 query 转义、
  release.sh prep 自动同步产品页四处版本号。

## [v0.4.4] - 2026-09-29

### Added

- **插件系统归一（档位 B）**：Desire 此前有两套并行的扩展机制——
  `Features/UserScripts` 的 **Plugin 系统**（工具栏 ⇧⌘P 入口：JS/CSS 注入、
  隔离 world、storage/tabs/notifications RPC、popup、.msex 装载）与
  `Features/Extensions` 的 **SafariExtension 系统**（仅 content_scripts 注入，
  background 加载函数写了没接线、无 popup/storage，入口只有命令面板）。现
  归一到 Plugin 系统：Safari 扩展包装载并入 **MSExInstaller**
  （`.safariextension` 目录 / 含 manifest.json 的目录 / zip·crx·xpi 均可装），
  删除 `Features/Extensions/` 四文件（962 行）及全部接线。零数据迁移
  （该系统从未被真实使用）。
- **Chrome 式"从文件夹加载"已解压扩展**：`/plugins/install-msex` 与 Plugins
  面板的"安装扩展包"按钮现在都接受**目录**（含 manifest.json 的任意文件夹，
  即 Chrome 的 Load unpacked 流程）——目录走与 zip 相同的解析管线。
- **popup 相对引用资源内联**：装载时把 popup.html 里的 `<link rel=stylesheet
  href>` 与 `<script src>` 内联为 `<style>`/`<script>`（路径相对 popup.html
  所在目录解析，支持 `../` 跳包根；http(s)/data 引用保持原样；最多 3 轮防失控）
  ——真实扩展的 popup 都引用外部 css/js，此前裸内联会让弹窗变成断链白壳。
  已用 trove-bookmark 真实扩展 E2E 验证（qrcode 库/业务 JS/样式全部内联）。
- **插件 background 脚本支持（补齐 Chrome 扩展的最后一块：右键菜单）**：
  - 装载时内联 manifest `background`（service_worker / scripts）为
    `Plugin.backgroundCode`；
  - **PluginBackgroundRuntime**：每个启用且带后台的插件一个常驻 headless
    webview（baseURL = host_permissions origin → 背景脚本 fetch 与 API 同源），
    应用启动/插件启用时起、停用/卸载时停（PluginStore 变更回调对账）；
  - **chrome.contextMenus**：`create`/`remove`/`removeAll` RPC +
    `onClicked` 事件——原生右键菜单按上下文（page/link/image/selection）追加
    插件菜单项，点击派发 `contextMenus.onClicked` 给所属插件的 background；
  - `chrome.runtime.onInstalled` 每次 background 启动触发（配合原生 upsert
    幂等，菜单跨重启存活）；`chrome.tabs.query` 对活动窗口可用；
  - 桥端点：`GET /plugins/context-menus`、`POST /plugins/context-menus/click`。
  - 已用 trove-bookmark E2E：装载后 background 启动、`保存到 trove` 菜单注册
    （contexts page/link）、点击派发 ✓。
- **扩展包真实图标**：装载时取 manifest `icons` 最大尺寸的 PNG 随插件持久化
  （新增 `Plugin.iconPNG`），工具栏固定图标优先渲染真实图标、缺省回退
  SF Symbol——此前永远是拼图占位符。

### Fixed

- **扩展 popup 空白（用户实测 trove-bookmark）**：popup 宿主把 webext-api
  运行时（`chrome` 全局）注入**隔离 world**，而装载后 popup 的内联 `<script>`
  跑在**页面世界**——`chrome` 在 popup 里是 undefined，首个 API 调用即抛，三个
  初始 `hidden` 的视图永远不展开 = 空白弹窗。运行时改注入页面世界（popup 是
  插件专用 webview，只加载自带 HTML，页面世界注入安全且与 Chrome 语义一致）。
  独立 harness 实证：`.page` 注入后 `chrome` 为 object、storage 可用、内联的
  QRCode 库生效。
- **扩展 popup 的 API 请求被 CORS 拦截（"登录失败: Load failed"）**：popup 是
  about:blank 文档，对扩展 API 的 fetch 全被 CORS 拦截——Chrome 扩展页面凭
  host_permissions 跨域。现在装载时取 manifest `host_permissions` 第一个
  https/http 条目存为 `popupBaseOrigin`，popup 加载用它作 `loadHTMLString`
  的 baseURL——文档 origin 与 API 同源，fetch 不再需要 CORS 头。已实测：
  二维码正常渲染、登录流程可用。
- **扩展包装载的 attribute 正则捕获组越界**（NSException，ObjC 异常穿主 actor
  会致僵尸态）：`href` 属性提取读了不存在的捕获组 2——独立 harness 对真实
  扩展首跑即崩，已实证修复。
- **本地自签名 HTTPS 证书警告弹窗风暴（用户实测：192.168.1.6 / pve.mankong.icu
  疯狂弹窗）**：一次页面加载会对同一主机发起多次证书挑战（主框架 + 每个子资源
  + 重定向）——证书警告从阻塞式 runModal 换成异步 sheet 后，这批挑战全部
  各弹一张，弹窗成灾（此前被模态阻塞掩盖）。修复：
  - **会话级信任例外**：点过一次"仍然继续"的主机，本会话内不再询问（Chrome
    同语义）；
  - **同主机挑战排队**：决策窗展示期间的后续挑战不再各弹各的，等第一次的
    决定统一放行/取消；
  - 例外是**会话级**（重启后重新询问）——持久化需要配套管理 UI，暂不做。

## [v0.4.3] - 2026-09-28

### Fixed

- **全面体检第一批修复（报告见 docs/CODEBASE-AUDIT-2026-09-27.md，共 40+ 项分四批推进）**：
  - 页内查找计数曾用**未修复的旧副本**（`walk.nodeValue` 抛错 → 计数恒 0）——
    BrowsingActions 改调共享的 `WebView.findCountJS`，删除手抄 JS；
  - 插件 document_idle 档位注入把插件 JS 做 `\'` 转义后塞进**函数体**——函数体里
    `\'` 是非法 token，含单引号的插件必然 SyntaxError；转义整体删除（与
    document_end 档位一致裸注入）；
  - 标签自动挂起（30 分钟巡检）不豁免**正在播放音频**的标签——听歌半小时被静默
    切歌；补齐与内存压力分支一致的豁免；
  - `executeJS` 缺参返回裸 "Missing code"，不符合 `Error: ` 失败约定——机械核验
    漏计，改走 `fail()`；
  - 下载完成 `moveItem` 与密码 CSV 导出用 `try?` 吞错——失败仍报成功且零日志，
    改 do/catch + 日志/失败状态。

### Changed

- **两座本地服务（自动化桥 / MCP）的 listener 与连接从主队列挪到专用串行队列**：
  主 actor 被打瘫（ObjC 异常穿 async 帧的僵尸态，历史两次）时桥仍能收发——
  此前"窗口照常渲染但全部端点超时"的结构性根因就此移除（回调各自跳回主 actor，
  行为不变）。
- **删除未接线的 `Features/Extensions/` 死子系统**（WebExtensionRegistry 集群，
  722 行 / 3 文件，全仓仅自引用）——活着的插件系统是 `Features/UserScripts/`；
  Safari 扩展导入四件不受影响。
- `HeadlessMediaResolver`（批量下载解析器）：teardown/二次 load 时先解除挂起的
  加载续体再摘 delegate——此前取消批量下载会让引擎 Task 永久挂起（续体泄漏）。
- `BrowserWKWebView.requestInspector` 的 KVC 私有键 `_inspector` 加 `responds(to:)`
  防护——macOS 未来移除该键时从 NSUnknownKeyException 直接 abort 变为安全 no-op
  （2026-09-20 崩溃同型的最后残留）。

### Fixed

- **体检第二批（主线程热点，报告 docs/CODEBASE-AUDIT-2026-09-27.md）**：
  - 下载进度**零节流**修复：KVO/代理回调每秒数百次直写 `@Published` 数组（WebView
    representable 也观察该 store），高速下载时全 app 重绘风暴、与 Agent 流式输出叠加
    即"莫名卡顿"——节流到 150ms 一拍（终值不节流，速度按接受的采样间均值）。
  - 设置页服务列表行在 body 里现读 Keychain（阻塞系统调用，Performance Diagnostics
    点名过）→ `AgentPreferenceStore` 新增 `hasKeyByProfile` 预读发布，视图读发布值。

### Changed

- **`DiskStore.save` 的 JSON 编码从调用方线程移到后台任务**：TabManager 每 15s 的
  会话持久化此前每拍在主线程编码多 MB JSON（含各标签 interactionState），是周期性
  掉帧的直接来源；全部 DiskStore 热路径（会话/历史/书签/设置）一并受益。值经
  `EncodableBox` 过隔离边界（值语义 + 独占所有权，安全论证见源码注释；不直接加
  Sendable 约束的原因也在注释里——模块默认 MainActor 隔离会让 18 个 Model 全数
  编译失败）。落盘防抖语义不变。
- `DevToolsStore.jsRequestIDs` 加 4000 条上限（此前每条 fetch/XHR 都进、无淘汰，
  长会话下无界增长）；`MediaExportStore.jobs` 超 100 条裁最旧终态任务。

### Fixed

- **体检第三批（Agent 会话与远程控制加固，报告 docs/CODEBASE-AUDIT-2026-09-27.md）**：
  - **"新对话"不再与在跑回合互相踩踏**：`clear()`/`loadConversation()` 此前只置
    `isProcessing = false`，旧回合循环会挂在审批/提问续体上永久泄漏，且与新回合
    交错写同一 messages（工具调用/结果配对破坏）；现在先走与 cancel() 相同的取消
    舞步（取消 loopTask + 以拒绝解除挂起审批）。手机端切会话直达此路径，同样受益。
  - **工具审批加 600s 兜底超时**（与 askUser 同一默认）：面板没开/用户不在场时
    回合不再无限挂起，超时按拒绝处理并以 id 比对防陈旧超时误杀新审批。
  - **远程控制 WS 连接竞态三连修**：connect 的内层 Task 存句柄、teardown 后不再
    "复活"刚拆掉的连接（双活/旧会话泄漏）；迟到失败回调严格按 task 身份匹配，
    不再把刚建立的**健康**连接拆掉重建（周期性掉线抖动根源）；WS delegate 去掉
    跨线程读写闭包（真数据竞争），改持 weak store + 统一跳主 actor。
  - **网页弹窗不再冻结整个 app**：证书警告、摄像头/麦克风/定位授权、文件上传、
    JS alert/confirm/prompt 共 **7 处 `runModal` 全部换成异步 sheet**——此前网页
    一个 JS alert 就把主线程（含 Agent 回合、远程控制、同步）整体冻结到用户点掉
    为止。无窗口（后台/离屏 webview）给保守默认（拒绝/取消），不弹 app 模态。

### Changed

- **远程快照推送指纹前置**：此前每秒都把最近 100 条消息全量映射 + JSON 编码一遍，
  仅为指纹比对（流式期间与 flush 节拍叠加在主线程）；现在先用整数组合的廉价指纹
  判断有无变化，无变化零成本跳过（字段与帧输入一一对应）。`/tmp` 诊断日志句柄
  常驻 + 串行队列，不再每条日志开关一次文件。轮询保持 1s——降级轮询 ≤1s 延迟
  是产品规格，不做退避。

### Fixed

- **录屏功能自死锁修复（第二轮体检 ROUND2-P0，docs/CODEBASE-AUDIT-2026-09-27.md）**：
  `WindowRecorder` 把同一条串行队列既当 ScreenCaptureKit 的 sampleHandlerQueue
  又在回调里对它 `queue.sync`——对自身串行队列同步派发 = 教科书式死锁，**首帧即
  卡死**：录屏产出 0 帧坏文件、`stopRecording` 永不返回。回调本就在该队列上，
  改为直接执行；`finish()` 的 markAsFinished + finishWriting 一并进队列等真正
  写完（此前 enqueue 即 resume，与残留 append 竞态；macOS 27 SDK 起
  finishWriting() 已标 async，改用 completion 变体）。**待实测一次录屏验证产物**。

### Fixed

- **体检第五批（Agent 回合成本 + 每导航缓存，报告 docs/CODEBASE-AUDIT-2026-09-27.md ROUND-2）**：
  - **L2 会话摘要增量门控**：对话过 12 条后此前**每个回合结束都重发一次 8k 字符
    全量摘要请求**（纯闲聊也跑，memoryLearning 默认开 = 用户白付钱/额度）——
    现在新增 ≥6 条才重新摘要（与 facts 抽取同款门控）。
  - **记忆整理快照化**：housekeeping 的 await 期间用户发出下一回合时，旧循环
    会把新回合的消息一并标成"已处理"（那部分内容永远不被抽取）——所有判定
    与内容以进入时快照为准，计数只推进到快照数。
  - **地址栏剪贴板候选 COW 顺序 bug（功能性）**：值赋值发生在插入剪贴板候选
    **之前**，COW 让插入对已发布数组不可见——剪贴板链接"偶尔才出现"的根因。
  - 下载失败行纳入 100 条终态裁剪（此前一次离线批量下载的数百条 failed 行
    永久驻留）。
  - 遗留 2 处 `runModal`（⌘O 打开文件 / 新建标签分组）换异步 sheet。

### Changed

- **每导航/每击键的重复劳动批量消减**：`UserScriptLoader` 加缓存（此前每次导航
  的暗色注入与每个新标签的 10 个内置脚本约 90KB 全量同步读盘）；视频广告 8 站
  CSS 安装脚本按代数缓存（此前每标签每次导航重拼 44KB + 3 次全串转义）；
  elementBlock 的 xpath 规则从逐条 evaluateJavaScript 合并为单脚本一次注入；
  地址栏建议加 100ms 防抖、剪贴板读取加 2s 缓存（此前每击键一次 pasteboard
  跨进程 IPC）。
- 上下文占用比例计算降为 1Hz（流式期间末条长度每拍必变曾触发每拍全量字素
  计数；回合结束以 force 补终值）；桥的 trace/stats/search 端点复用内存
  ConversationStore（此前每请求 new 一个 = 主 actor 全量读盘解码；trace 保留
  落盘兜底查已删除会话）。

### Changed

- **体检第六批（启动与服务层，报告 docs/CODEBASE-AUDIT-2026-09-27.md ROUND-2）**：
  - **会话恢复懒物化**：多标签会话此前在主线程串行解码 N 份 interactionState
    归档、未带状态的标签立即 load（N 个请求并发哄抢），启动转圈随标签数线性
    恶化——现在只有**选中标签**急切恢复，其余走现成的挂起机制（原始归档数据
    直挂 `suspendedInteractionState`），首次 activate 时由 selectTab →
    unsuspend 自动恢复。整 webview 懒创建（挂起标签二级释放）仍在第七批。
  - **EasyList 转换离开主线程**：ABP→JSON 纯函数转换（最多 60k 行、数 MB JSON；
    编译失败的 sanitize 二分还会反复调）挪到后台任务；`updateList` 里"只为拿
    ruleCount 的整表二次转换"删除（复用 compile 阶段计数）。`ABPRuleConverter`
  标 nonisolated。
  - **同步派生密钥缓存**：collect 每条数据都重新 HKDF 派生 + base64 解码主密钥
    （2000 条书签 = 2000 次派生）→ 按 (master, domain, purpose) 缓存一次。
  - **自评偏好实例轻量化**：`criticPreferences()` 此前每次自评 new 完整
    AgentPreferenceStore（逐档案 Keychain 预读 = N 次 SecItem IPC）——新增
    `skipKeyStateRefresh` 跳过（评审 Key 由其自身路径显式读）。
  - **每导航重复 IO 缓存化**：Safari 扩展内容脚本按 extensionID 缓存（此前每次
    导航从扩展 bundle 重读）；页面批注首见 URL 的同步读盘挪后台任务。
  - **启动路径收尾**：UpdateChecker 延迟 4s 再发检查（启动窗口让位）；未登录
    不再启动同步 Timer/NWPathMonitor/唤醒观察者（登出即停，登录再启）。

### Fixed

- **体检第七批（细水长流收官，报告 docs/CODEBASE-AUDIT-2026-09-27.md ROUND-2）**：
  - **社区过滤列表被静默抹掉（正确性）**：`ContentBlockerStore.reapplyAll` 的
    `removeAllContentRuleLists()` 是 controller 级全清——本 store 每次刷新规则
    都会把 FilterListStore 挂在同一 controller 上的 EasyList 等社区规则一并抹掉
    且不补回。改为按持有的 ruleList 对象精确移除。
  - **会话"创建时间"漂移（正确性）**：`saveCurrentConversation` 每次保存都把
    createdAt 写成 now——已有会话沿用原值。
  - **标签栏链接预览连坐整层重算（R2-11）**：Tab 曾把 BrowserState 的**全部**
    @Published 转发给 UI——`hoveredLinkURL`（每掠过一个链接 2 发）与
    `detectedMedia`（嗅探器每资源一发）高频连坐 SelectedTabContent（工具栏/
    书签栏/HSplitView 整层）。现在只转发 17 个低频字段；链接预览条抽成自带
    BrowserState 观察的 `LinkPreviewBar` 子视图，悬停高频变化只重算那一条缝。
  - **切标签不再强制渲染快照（R2-14）**：`takeSnapshot(afterScreenUpdates:)`
    是主线程渲染强制 flush——连续切标签 = 连续渲染；预览只在悬停 1s 时需要，
    过期缩略图由悬停重拍自然覆盖。
  - 中键胶囊帧注册幂等短路（窗口拖动期间每布局帧 ×N 个胶囊的字典写与闭包
    分配省去）；Agent 证据截图缩到 ≤1200px 宽（此前未缩放 retina 位图 ×12
    ≈ 峰值数百 MB 内存）。

### Changed

- **服务端/协议（需随下次服务端发版部署）**：同步 pull 的复合游标查询从
  `> ts OR (= ts AND > id)` 改为 `>= ts` 单 range——OR 双 range 让 MySQL 放弃
  索引序、每页对全尾段 filesort（历史重度用户数万行时每翻一页一次）。旧客户端
  幂等兼容（重收行 = 同戳 LWW 无写库）；新客户端按 (updatedAt, id) 过滤已见行
  并在游标无进展时断页。**push 的 SELECT 批量化**：IN 一次取回现存行（400 条
  块的 400 次 FOR UPDATE 往返砍成 1 次；写路径保持逐行——ON DUPLICATE KEY 会
  重构 LWW 仲裁语义，刻意不做）。**rate_limit 内存泄漏**：公网扫过无鉴权端点
  的每个 IP 永久占一条 map 项——每小时清扫过期 key。
- **录屏分辨率封顶 2560**（5K 全屏 @2x ≈ 59MB/帧 BGRA，缓冲池最坏数百 MB 峰值）。

## [v0.4.2] - 2026-09-27

### Added

- **视频列表批量下载（两种模式）**：
  - **模式 A `downloadAllPageVideos`（喂食流）**：列表页卡片内直接播放的
    （feed/瀑布流），当前页嗅探 + DOM 扫描到的视频全部入队——去重、跳过
    blob:/DASH/纯音频，文件按 `01- 02-` 序号落 `<保存位置>/<文件夹>/`
    （默认以页面 host 命名）。
  - **模式 B `downloadVideoList`（逐页解析）**：每项有独立详情页的列表——
    由 Agent 收集详情页地址清单（用户确认后）交给原生引擎：**隐藏 WebView
    逐页加载**（串行 + 2-5s 抖动，复用应用桌面 Safari UA 与嗅探脚本），
    等播放器起流拿真实媒体地址，≤2 并发下载。解析梯度：等嗅探 → 周期
    DOM 扫描 → 点播放（静音）。
  - **Cloudflare 三层防线**：隐藏 WebView 与浏览标签页共享 Cookie 池，
    非交互挑战自动放行；交互式 Turnstile 先**自主通过**——解析器 webview
    弹成小窗后用 `SyntheticInput`（真实 NSEvent，isTrusted=true）点复选框
    （最多 3 次）；仍不成才降级为等人工（人工是最后兜底，不是第一响应），
    引擎继续轮询挑战解除后不重载页面直接续跑。
  - **失败自动重试（同批同文件夹）**：失败项冷却后自动重跑（≤3 次尝试，
    每次重新解析拿新签名 URL）——2026-09-26 真实站点 12 部批量实测：403 过期
    靠模型手动开新批次，文件散落三个目录；本轮根治。新增
    `retryBatchDownloads` 工具作规范重试入口，工具描述明确禁止失败后用
    `downloadMedia` 单补（散落根源）。
  - **解析节流**：下载占满并发槽时不预解析下一页——签名 URL 按需签，
    提前解析的地址会在队列里过期（403 主因）。
  - **低空间主动询问**：剩余空间低于阈值（默认 20 GB）时队列挂起，经
    `UserPromptCenter` 问用户（继续 / 换位置 / 取消，超时视为继续）；
    "换位置"走目录选择器并把位置落为偏好。新桥端点
    `GET /agent/prompt` + `POST /agent/prompt/answer`。
  - **命名偏好体系**：`clean`（默认——按最小周期折叠站点标题模板的重复段，
    真实站点那批"同一句话截三遍"的文件名根治；尾部模板残留番号一并去除）、
    `code`（番号/代号优先）、`title`（原样）。工具 `naming` 参数显式传入的
    值会持久化并**写入长期记忆**（addFact, category=preference）——模型
    下次直接知道；自定义保存位置同理。
  - **磁盘预留硬底线 + 人性化配置**：剩余空间低于预留线（`reserveGB`，
    默认 **5GB**）时**挂起整批**——在跑项收回 pending（不烧 attempts）、
    发会话备注 + 系统通知、面板提问（换位置/取消/已清理空间继续）；
    空间监视每 30s 巡检，恢复到 `预留 + 512MB` 迟滞线以上**自动续跑**。
    预留不做"继续"绕过——防止写满磁盘是目的。配置经
    `GET/POST /media/batch/config`（reserveGB / naming / baseDirectory）。
  - **批量任务管理**：新增 `manageBatchDownloads` 工具与桥端点——
    暂停/恢复整批、skip 单项（含下载中的项）、向既有批次**追加任务**
    （按 sourceURL 去重、序号接续，已完成批次追加后自动重跑）。
  - **可观测性**：快照带批次级聚合（各状态计数、暂停/挂起原因）与
    逐项进度（done/total/单位，ffmpeg 路径按秒、内置下载器按段）；
    引擎关键转移（解析/完成/失败/挂起/恢复）进统一日志
    （`subsystem == "me.siwi.Desire", category == "downloads"`）。
  - **清晰度智能选择 + 变体族去重**："按最高清晰度下载"真正进引擎——
    stream 候选里 master 播放列表（无画质标记形态）优先于任何带画质标记
    的变体（master 内部由 MediaExporter 取最高码率），无 master 时按画质
    标记（720p/1080P…）取最高；page 模式规划做**变体族去重**：master 与
    其目录下的画质变体同时被嗅探到时只留 master（此前同一视频会按两个
    画质各下一份）。
  - **已下载索引（跨批次去重）**：完成的项把来源/媒体 URL 记入索引
    （DiskStore，2000 条上限按时间淘汰），重跑同一列表自动跳过已下载项
    （skipped 注明原路径），`force` 参数（工具/桥）可强制重下；
    `batch.skipDownloaded` 开关可全局关闭。
  - **下载原子化 + 完整性校验**：所有下载一律写 `<final>.part`、成功后
    原地改名——崩溃/强杀只留一个 `.part`（下次尝试原地覆盖），根治崩溃
    残件触发 `-1` 后缀链的问题；完成后用 ffprobe 校验输出（时长 + 分辨
    率），摘要带 `✓ 60.0s, 320x240`（无 ffprobe 或校验不过则不显示）。
  - **下载历史 + 并发配置**：`GET /media/batch/history`（索引只读视图，
    最新在前，供回答"之前下过什么"）；`batch.maxConcurrent`（1-4，默认 2）
    经 config 端点可调。
  - **DASH (.mpd) 支持的可行性结论**：本机 Homebrew ffmpeg **无 dash
    demuxer**（`Unknown input format: 'dash'`，仅 webm_dash_manifest）——
    ffmpeg 直连不可行，维持跳过并注明；要支持需自写 mpd 解析 + 分段下载
    + 合流，暂不做。
  - **批量断点续传**：未完成批次持久化到 DiskStore（状态转移点即时落），
    app 强杀/崩溃后重启**恢复到队列（暂停态）**——在途项收回到 pending
    （下载地址保留，签名过期由自动重试兜底），resume 续跑；终态自动清理。
  - `listBatchDownloads` 查进度（含 attempts）；批次完成/取消/需要人工
    验证时发会话备注 + 系统通知（单项下载静默，批次统一汇总）。
  - **下载器 Cookie 透传**：`MediaExporter` 把同域 webview Cookie（30s
    缓存）附到 URLSession 分段请求、`Cookie` 头给 ffmpeg——媒体 CDN 也挂
    Cloudflare 的站点（此前分段 403）现在可下。
  - 已知边界：DASH (.mpd) 与 DRM 流不支持（批量中明确跳过并注明原因）；
    IntersectionObserver 懒加载的播放器靠点播放缓解，个别站点可能需把该页
    转到可见标签页人工触发。
  - 配套修复：批次取消后快照残留 `resolving` 行；重试后文件名序号叠加；
    低空间询问回答后永久卡住；`resolveAll` 对已解析项反复重解析。

### Changed

- 纯逻辑单测新增 `BatchMediaPlan` 用例（规划 16 项 + 命名风格 9 项，
  共 166 项）。

## [v0.4.1] - 2026-09-26

### Added

- **Desire Remote 与桌面 Agent 能力对齐（手机可介入 Agent 的每一个卡点）**：
  快照增补审批 / 反问 / 计划 / 子代理 / 排队 / 目标页 / 全权限 / 可重生成 /
  快捷动作 / 暂停 / token / 成本；手机上可**审批工具调用**（允许一次 / 始终
  允许 / 拒绝，按 `PendingToolApproval.id` 强校验以防停在旧审批上误批新审批）、
  **回答 Agent 的反问**（选项一键作答）、逐条移除排队消息、快捷动作与重新
  生成。此前这两类挂起状态完全没有走远程协议——Agent 在桌面等人工介入，
  手机既看不到也回不了，表现为"卡住不动"。
- **iOS 新增 Agent 页**（取代原「Agent 看板」那个只读数字列表）：工具与技能
  （按只读 / 改变状态 / 执行代码三档风险分级，与桌面 `ToolRisk` 同源）、
  用量统计（跨会话 token / 成本 / 每模型明细，与桌面「用量」页同一口径）、
  执行轨迹（每回合目标、工具序列与每步耗时、被拒 / 失败、慢工具榜）；
  模型、FULL ACCESS、本回合控制收进输入条左侧的状态弹窗。
- **扫码登录一次完成两件事**：登录二维码在远程控制开启时顺带携带配对信息
  （配对码 + 会话密钥 + 设备 id），手机扫一次即完成"登录 Mac"与"远程配对"。
  会话密钥仍只在二维码里传，服务器读不到。
- **远程会话控制**：新对话（先沉淀记忆摘要）、暂停 / 继续、停止。

### Changed

- **iOS 信息架构重做**：抽屉换成底部 Tab（会话 / Agent / 设置）；对话从会话
  列表进入并隐藏 TabBar（全屏聊天，导航栏透明、保留系统返回键与左滑手势）；
  状态、计划、子代理、排队、审批、提问统一到输入区上方的停靠层，模型与
  全权限等常驻信息移入弹窗——底部只留需要即时处置的内容。
- **Mac 设置与列表视觉**：新增表单行排布（固定标签列 + 撑满剩余宽度的控件，
  替代"标签左、控件贴最右"造成的半屏空白）、侧栏图标列固定宽度对齐（修正
  `iphone.radiowaves.left.and.right` 过宽导致的标题参差）、会话列表重做
  （单图标 + 内容预览行 + 时间/条数分列）、外观选择改为带图标的行式选择。
- iOS 三个 Tab 统一为 `List(.insetGrouped)` + 同一套分组标题与行样式。

### Fixed

- **Mac 登出后远程仍显示开启**：登出只在内部把连接状态置静默，开关的持久化
  真值仍是 true、心跳定时器空转。现在登出即拆链路、清设备列表与配对码、关开关。
- **手机被莫名退出登录**：refresh token 在服务端是一次性轮换的，而客户端三条
  并发路径（pull 轮询 / push 上行 / WS 重连）会各自刷新，第二个必然被拒并被
  当成会话过期 → 清凭证回登录页。改为刷新单飞，且只有服务端明确 401 才结束
  会话（网络抖动 / 5xx 不再清凭证）。
- **扫码不识别**：`startScanning()` 只在 `updateUIViewController` 里尝试，而
  sheet 弹出首帧 `view.window` 仍为 nil、之后又无人重试。改为轮询等视图上屏；
  同时补 `didUpdate` 回调、相机启动失败不再被 `try?` 静默吞掉、相机不可用时
  按钮不再是"点了没反应"的死按钮。
- **连接区块自相矛盾（上"未连接 Mac"、下"已连接"）**：Mac 名字只在配对响应
  里拿过一次且未持久化。现在随每帧快照下发并本地保存，主标题只放设备名、
  连接状态由带状态点的一行表达。
- **状态漂移**：漏掉"回合结束"那一帧会让界面停在"工作中"；三个 Tab 进页时
  强制 `requestSync()` 拉一帧权威状态。
- 输入框被消息穿透（停靠区补不透明底板、输入胶囊改实色）。

### Added

- **远程控制（Desire Remote，M0+M1，当日重构为可水平扩展传输）**：手机 App
  经 api 中继远程对话本机 Agent——**工作仍全部在 Mac 本地执行**，手机发指令、
  看进度。服务端 `modules/remote`（0008 配对码/留言 + 0009 双信箱迁移）；
  Mac 设置"远程"区（`Features/Remote/`）；`apps/ios/DesireRemote.xcodeproj`
  （登录 → 扫码配对 → 控制台）。**信道端到端加密**（AES-256-GCM，密钥只在
  二维码中，服务器只路由密文）。**传输架构（照 Trove im_ws 模式，两实例 +
  nginx 轮询部署下正确）**：上行一律 `POST /remote/push`（入库持久 + Redis
  express 发布，快照 replace 语义）；下行 = WS 订阅自己频道（即时）+
  `GET /remote/pull` 每秒兜底，按信箱行 id 去重；在线判定基于 DB
  `desktop_last_seen_at`（15s 窗口，跨实例一致）；服务端/客户端双向 20s
  心跳（解 nginx 空闲回收）。配对认领即时通知桌面收起二维码。
  **快照走独立 lane（controller_snap）**：replace 只清同 lane，不再误删
  先落地的 sessions 回包；远程"新建会话"修复（Mac 端 create 后补 save
  落盘进列表 + 手机端点"+"乐观进空聊天室、按快照 session 字段锁定选中）。
  远程开关关闭后不再有任何广播（拆 WS + 停链路循环 + isEnabled 守卫）。
  E2E：`tools/api-remote-smoke.py` 10 步全绿 + Mac 桥真机链路验证（prompt
  送达 Agent 执行、快照回传手机可解密、newSession 列表/落盘/快照三确认）。
  APNs 推送、审批卡片远程应答（M2）、按需截图未做。
- **Desire Remote iOS 支持 Markdown 渲染**：Agent 气泡接入 MarkdownUI
  （上一版手写的无依赖轻量渲染移除），主题参照 IrsClawApp——GitHub 基础
  主题 + 气泡内边距收紧、表格横向滚动（手机宽度放不下整表）、代码块/引用/
  有序无序列表全覆盖；流式更新不整棵重建（按 message.id 稳定身份）。
  **修复工具消息不渲染**：快照里调用名在 assistant 帧、结果 content 在
  tool 帧（toolCalls 为空）——此前 assistant 分支丢弃调用名、tool 分支
  无展开钮导致结果永远折叠；现 assistant 帧显示"工具调用名"行（点击展开
  参数摘要），tool 帧结果常驻显示（默认 4 行，点击展开全文）。
  **Agent 看板**：聊天页状态胶囊升级（忙时"工作中·用时"，闲时"已连接·
  模型·上下文 N%"），点击进入看板——状态区（模型/上下文占用%/排队/回合
  用时）+ 记忆区（用户画像/事实/对话摘要，滑动删除走桌面同款 tombstone
  语义）；快照协议相应扩展 model/contextPercent/queueCount/elapsed/
  toolArgs，新增 getMemory/deleteMemory/memory 帧。

### Added

- **Mac 端扫码登录（照 Trove 三步流）**：设置 → Sync 未登录时新增"扫码
  登录"——桌面出票渲染二维码，已登录的 iPhone DesireRemote 扫码并在
  手机上确认，桌面轮询领走 token 对，免密码登录。服务端新增
  `auth_qr_logins`（0010 迁移）与四步端点 `qr/create|status|scan|confirm`
  （create/status 无鉴权带 IP 限流；scan/confirm 走手机 JWT；refresh
  token 绑定桌面设备行，吊销设备即吊销扫码登录）。**token 一次性消费**
  （被领走时原子清空，防同 token 被第二个轮询方领走，Trove 踩过的坑）。
  扫码登录不经密码——E2E 主密钥沿用本机 Keychain 已有值，无主密钥的
  全新机器仍需密码登录一次完成托管恢复。另修复 iOS 切后台时任务切换
  卡片黑底（窗口底色钉为系统背景色）。

### Changed

- **DesireRemote 视图层照 IrsClawApp 架构重写**：单页聊天为根（无 Tab、
  无独立会话列表页）；左上 ≡ 弹出 Menu 半屏 sheet（.medium/.large
  detents）——Agent 状态卡（模型/上下文%/排队/连接）+ Browse 磁贴网格
  （会话/记忆/看板/扫码登录）+ 最近会话前 5；磁贴经 navigationDestination
  push 全屏页：会话列表（今天/昨天/本周/更早分组 + 左滑删除 + 左滑重命名）、
  记忆页（画像/事实/摘要 + 左滑删除）、看板页；聊天页照 IrsClaw ChatView
  （bottom 锚点滚动、safeAreaInset 漂浮输入胶囊、mic/send 圆钮、busy 变
  停止、PulsingDot 录音条、断线/排队横幅）。sessions 帧补 date 时间戳。
- **服务器地址改为"覆盖"语义（Mac + iOS）**：内置生产地址不再出现在
  任何界面（登录页删掉服务器区块、设置页占位符不露地址）；设置项留空
  = 使用内置默认，填了才覆盖（旧版把默认值写进覆盖位的自动迁移清除，
  配对/登录二维码自带服务器仍是显式覆盖来源）。Mac 端"Apply"空值 =
  回内置默认。
- **远程链路三个双端 bug 修复**：① iOS"已断开"永不恢复——`login()` 从未存
  refresh token、WS 用过期 access 直连、断线后无重连逻辑；现 401 自动刷新
  重试一次、断线 5s→30s 退避重连、会话彻底过期回登录页。② Mac 配对二维码
  认领后不消失——认领是纯 REST、桌面端无从得知；现认领即时推送通知 +
  二维码显示期间 2s 设备数轮询兜底。③ iOS 解除配对无效——只清本地不清
  服务器；现先 best-effort 调 `/remote/pairing/revoke` 再清本地。

- **默认同步服务器切至生产**：全新安装（未手动配置过服务器地址）直接使用
  `https://api.mankong.icu/v9`；已手动配置过的设备保留原值不受影响。
  服务器地址输入现在会去除尾斜杠（避免拼出 `//auth/…` 双斜杠），设置页
  占位符同步更新。本地开发用桥 `POST /sync/server` 钉回本地实例。

### Added

- **浏览历史同步（第八类，opt-in 默认关闭）**：服务端新建专表
  `sync_history_items`（0007 迁移，与通用引擎同构、按域路由表名）——历史是
  高频写入的日志型数据，与关键小域分开治理；**服务端 90 天 TTL**（history
  push 后顺带清理该用户超期行，含 tombstone）。客户端 `HistoryEntry` 补
  `updatedAt` 盖戳（旧文件缺键以访问时间兜底归一）、墓碑清单（**只有用户
  显式删除**——单删/清空/按域删/按时间删——才推 tombstone；滚动裁剪与合并
  溢出不推，靠 TTL 收敛）、`replaceForSync` 合并回写；合并语义
  `HistorySync`（FlatSyncMerge 直配）进纯逻辑单测。设置 → Sync 类目列表
  自动出现"浏览历史"开关（默认关）；桥 `/sync/status` 的 cursors/待删计数
  补 history，`/command` 补 `clearHistory`。desire-admin stats 并表统计。
- **会话过期自愈**：refresh 令牌被服务端拒绝（吊销/轮换丢失/换 JWT 密钥）
  时不再每轮空转报 401——干净登出（清令牌/游标/戳，主密钥保留）并给出
  "同步会话已过期，请重新登录"的明确提示（全局与逐域状态一致）。
- **退出前补推**：退出时有未上推的本地变更，`applicationShouldTerminate`
  走 `.terminateLater` 做**只 push 不 pull** 的限时补推（5 秒内必回调，
  推不上去的域放回脏集合由下次启动首轮对账兜底）；无脏域照常立即退出。
- **产品介绍页（`website/index.html`）**：单文件静态落地页，"墨与朱"编辑风
  （宣纸底 + 墨色正文 + 朱砂点睛，「欲」字印章记忆点）；字体全用 macOS 内置
  Hoefler Text / 宋体 / 楷体，**零外部依赖**（无 CDN，国内访问无阻碍）。
  内容：英雄区 + 六大特性 + 智能体轨迹示例 + 端到端加密三步图解（含七类
  同步 chips 与"AI 对话永留本地"的诚实标注）+ 下载四步（含 xattr 命令）。
  桌面/移动自适应；动效纯 CSS，支持 `prefers-reduced-motion` 与无 JS 降级。
  **已部署生产 <https://desire.mankong.icu/>**，主 README 顶部与 Download 段
  均已指向；更新与发布方式见 `website/README.md`。**SEO/GEO 已优化**：canonical、
  完整 OG/Twitter Card（含 1200×630 `og.jpg`）、JSON-LD（WebSite +
  SoftwareApplication + FAQPage，问答与页面可见 FAQ 逐字一致）、新增可见
  FAQ 段与导航锚点、`robots.txt`（显式放行 GPTBot/ClaudeBot/PerplexityBot
  等 AI 爬虫）、`sitemap.xml`、`llms.txt`。
- **同步改为变更驱动（近实时）**：源 store（书签/快速拨号/阅读列表/快捷键/设置/
  Agent 记忆/Agent 提示词）的变更经 `objectWillChange` 标脏对应域，5 秒防抖后只
  上推脏域——不再等 5 分钟定时轮；远端合并回写由 `applyingRemote` 守卫包住，
  拉回来的数据不会把自己标脏。启动/登录首轮仍全量对账；push 失败保留脏标记，
  退避重试（5s 翻倍至 5min 封顶，等同旧定时节奏）；睡眠唤醒、断网恢复后自动补一轮。
- **每域同步状态**：设置 → Sync 的类目列表逐域显示"✓ 相对时间 / ⚠ 错误文案"，
  单域失败不阻断其他域（错误按域隔离聚合进全局错误文案）；自动同步的失败只落
  逐域状态、不打扰全局错误（手动同步才刷新全局 lastError）；"上次同步"改相对时间。
  桥 `/sync/status` 新增逐域 `dirty/status` 观测面。

### Changed

- **push 增量化 + 大库分块**：脏域才发 push（空集合不发请求）；服务端单请求
  500 条上限（MAX_PUSH_ITEMS）不再会让大书签库整单被拒——客户端按 400 一块
  顺序推；pull 整页（1000 条）时自动翻页拉全，中途失败游标不落盘（下轮幂等重拉）。
- **设置/提示词域只推变化键**：快照 diff 收敛单次推送范围，并修掉旧缺陷——本地
  改过的设置键以前每轮都被重复上推（collect 盖新戳但快照不落盘，diff 永远不等）；
  现在"推送成功才落快照"，`/sync/setting` 桥写路径同步修正（标脏 + 盖戳，不写快照）。
- i18n：补齐 v0.4.0 同步功能漏翻的 4 条文案（验证码加载失败/密码策略/加密失败/
  未设置），新增同步副标题，目录 1301 键三语 100%。

## [v0.4.0] - 2026-09-25

### Added


- **注册体验重做 + 口令策略升级**：设置 → Sync 的登录/注册表单改为**模式切换**（登录/
  注册分段选择），注册模式提供确认密码（二次输入一致性校验）、**实时字段校验**（用户名
  规则/密码规则镜像服务端，错误即时报出不出网）与**密码强度条**（长度/字符组合 0-3 档），
  密码可见性切换。服务端口令策略升级为 **8-72 位且必须同时包含字母和数字**（注册与
  改密码共用；已有账号的旧弱口令仍可登录——登录不校验复杂度，只在下次改密时收口）；
  desire-admin 重置密码同策略。纯数字等弱口令注册返回 422（api-smoke 新增回归步骤）。
- **运维管理 CLI（`desire-admin`）**：账号与注册开关的命令行入口——`user list /
  reset-password / delete / disable / enable`（重置密码与禁用都会吊销全部刷新令牌，
  delete 级联清同步数据）、`registration status|on|off`（开关存 server_settings 表
  立即生效；env `DESIRE_API_ALLOW_REGISTRATION` 显式设置时优先，此时 CLI 拒绝切换并
  提示）、`stats`（用户数/各域密文行数）。顺带修复：**登录未拦截禁用账号**（此前
  禁用用户仍可换取新令牌，仅中间件事后 403）——login 现校验 status。
- **Agent 内容纳入同步类目（用户可选）**：新增 `agent_memory`（Agent 记忆：画像/
  事实/摘要，逐条 LWW 合并 + tombstone，能力衰减/容量淘汰/一键清空均下推删除）
  与 `agent_prefs`（自定义系统提示词，快照 diff 盖戳）两个类目，设置 → Sync 的
  类目列表自动出现开关。`AgentMemoryStore` 补同步支持（replaceForSync、待删清单、
  pin/内容修改盖戳）；对话本身仍按此前决定永久留本地。`AgentMemorySync.apply`
  合并语义进纯逻辑单测（117 项）。
- **同步数据端到端加密（E2E）**：主密钥（256 位随机）只在客户端 Keychain、永不上传；
  每域 HKDF-SHA256 派生独立密钥做 AES-256-GCM 载荷加密（信封 `{v,ct}`），真实 id/
  设置键名在密文内部；线上 client_id = 独立派生密钥的 **HMAC**（服务器只见不透明
  标签，唯一性保留、读不出内容）。服务器只新增 `users.sync_key_check`（密钥指纹，
  0003 迁移）与 `GET/PUT /sync/key-check`——**拖库只能拿到密文、用户 id 和时间戳**。
  新设备靠手动导入 base64 密钥；指纹不一致时拒绝同步（防拿错密钥把旧密文全量覆盖，
  服务端 409）。已知明文元数据：用户 id、域名、行数、时间戳、删除标记。
  E2E 实测：81 行全密文零泄漏、错误密钥导入被拒且不污染服务端指纹、解密回环后
  本地数据完好。
- **同步协作审计：五项修复**（浏览器 ↔ 后端全链路复查）：① 服务端 LWW 仲裁改 `>=`，
  **同刻时间戳 = 幂等 applied**（此前拉取/采纳过的条目每轮全量 push 必吃 conflict
  回包，纯噪音且随数据量膨胀）；② 客户端清账改"全部 results"——**输掉 LWW 的删除
  不再每周期重推**（旧逻辑只清 applied，conflict 的待删 tombstone 永久残留）；
  ③ 拉取游标升级为**复合 `updated_at|id`** + 服务端 `since_id`/次级排序（消除同刻行
  恰跨分页边界的静默丢失，ts-only 旧语义兼容）；④ 书签合并**两段式孤儿归位**（父在
  批次晚于子出现时挂回，不再永久落根，纯逻辑单测覆盖）；⑤ 加固：登录双重限流
  （IP 20/min + 用户名 10/min → 429）、注册 IP 10/小时 + `DESIRE_API_ALLOW_REGISTRATION`
  开关、时间戳钳制 [2000, now+5min]（防 .distantPast 撞 DATETIME 下限/快钟霸占 LWW）、
  单条 payload ≤256KB。E2E：同戳幂等步驟进 sync 冒烟（10 步）、限流 25 连发出现 429、
  桥真机验证"删除输 LWW → 待删清零 + 远端版本复活"。
- **同步类目由用户选择**：设置 → Sync 新增"同步类目"区块，五个域（书签/快拨/阅读
  列表/快捷键/设置）各有独立开关（默认全开，存 UserDefaults `sync.enabled.<域>`）。
  关闭 = 跳过该域的 push/pull，**游标保留**——重新打开后自动补齐关闭期间的增量；
  服务端数据不删除。桥补 `POST /sync/domain`，`/sync/status` 带各域 enabled 态。
  E2E：关快拨 → 第二设备推送 → 应用拉不到；重开 → 同步后补齐 ✓。
- **后端部署体系（照 trove 搬）**：`docker/Dockerfile.api|Dockerfile.migrate`（多阶段：
  rsproxy 镜像源 + 按架构分 id 的 cargo cache mount；api 非 root 运行、migrate 冷拷
  迁移 SQL）+ `.dockerignore`（Swift 应用/构建产物/秘密不进构建层）+ 五个脚本：
  `build-api.sh` / `build-migrate.sh`（多架构镜像）、`push.sh`（latest + commit 短
  hash 双 tag）、`run.sh`（起服务 / 一次性迁移容器）、`migrate.sh`（本地直跑）。
  **部署顺序铁律**：迁移执行器先行，改迁移不牵连业务镜像；prod 下 api 不自动跑迁移。
  清单与 env 表见 `scripts/README.md`。
- **云同步收官：settings KV 域 + 服务器地址设置**：23 个功能偏好（搜索引擎/主页/外观/
  强调色/书签栏/下载/SponsorBlock/缩放/自动播放等）全量入同步；载荷 = 带类型标签的
  `SettingsSyncValue`（string/bool/number），目录白名单 `SettingsSync.catalog` 刻意排除
  机器相关项（截图文件夹路径、自定义搜索引擎引用）。设置没有 per-key 时间戳——由
  SyncStore 维护"快照 diff 检测本地变更 → 变更盖新戳"，其余交给服务端 LWW。设置页
  Sync 区块新增服务器地址行（即时生效），桥补 `/sync/setting`（写一个可同步设置项）。
  E2E 双向验证：远端推 homePage → 应用偏好落盘；桥写偏好 → 服务端行 `{"b":true}` 带
  新戳。**注意**：设置推送若被远端拒（conflict）是 LWW 正常行为——测试时远端时间戳
  要真的更新（秒级 now 会输给应用侧微秒戳）。
- **云同步扩展到四域 + 自动化桥端点**：快拨/阅读列表/快捷键接入 SyncEngine（`FlatSyncMerge`
  通用平铺合并核心，与书签同一套 LWW 规则；`QuickDial` 增加 `sort` 字段、每次结构变更
  重编号并盖戳——位移不改戳会被远端 LWW 拒收导致跨设备顺序分叉；阅读列表**清空 = 逐条
  tombstone**；快捷键无删除语义，重置即更新）。桥新增 `/sync/status|now|login|register|
  logout|server`，同步链路可全程 curl 验证。E2E（真机 + 真库）：注册→四域全量入库
  （书签 5/快捷键 43/快拨 8）→ 第二设备 CLI 推送 → 应用增量拉取可见 → 删除下推
  tombstone（payload 置 NULL）→ 登出，测试数据已全部清理。
- **云同步客户端（首域 = 书签）**：新增 `Features/Sync/`——`SyncStore`（登录态/Keychain
  令牌非交互读写/游标/启动后 + 每 5 分钟自动同步）、`SyncAPIClient`（信封解码、401
  刷新令牌单次重试）、`SyncModels` + `SyncMerge`（树 ↔ 条目展平/合并，LWW 仲裁与
  tombstone 收敛有纯逻辑单测覆盖）。`Bookmark` 增加 `updatedAt`（optional + 合成
  Codable，旧文件缺键解码为 nil 不清数据）；`BookmarkStore` 本地删除进 `pendingDeletions`
  待删清单（显式推 tombstone，push 成功后清除，防止其他设备把已删节点"救活"）。设置页
  新增 Sync 区块（登录/注册/状态/立即同步/退出），i18n 补 21 键三语。已知边界：双端都
  有书签时首绑为并集（UUID 不同不去重）；同步当前活跃 Profile 的桶；服务器地址默认
  `http://127.0.0.1:18090`（`sync.serverBaseURL` 可覆盖）。
- **云服务后端 M1（同步引擎，`crates/`）**：通用"域 + 文档"同步——`0002_sync_items.sql`
  单表按 `(user_id, domain, client_id)` 存 JSON 文档，`GET /sync/{domain}?since=<游标>`
  增量拉（含 tombstone）+ `POST /sync/{domain}` 批量推（单批 ≤500）。仲裁 =
  `client_updated_at` **LWW**：推送逐条事务内 `SELECT .. FOR UPDATE`，旧改动拒收并回传
  服务端胜者；删除 = tombstone（`deleted_at` 置位 + payload 置 NULL，已删内容不留库）。
  首批域：bookmarks / quickdials / reading_list / keyboard_shortcuts / settings（KV）。
  `tools/api-sync-smoke.sh` 9 步全绿（conflict 回胜者 / 游标增量 / tombstone / 未知域
  404），auth 冒烟回归通过。
- **云服务后端 M0（账号底座，`crates/`）**：仓库新增 Rust workspace（照 trove 的组织方式）——
  `crates/api`（`desire-api`，axum，默认 `:18090`）+ `crates/common`（增量迁移 +
  `desire-migrate` 执行器）。功能：注册/登录（bcrypt）、JWT access + refresh token
  **事务内轮换**（旧 token 重放 401）、设备登记与吊销（客户端稳定 device_id；
  吊销联动该设备全部 refresh token 失效，重复登录自动恢复）、`/auth/me` 资料/改密码、
  dev-only `/openapi.json`（utoipa）。迁移基线 `0001_init.sql` = users / devices /
  user_refresh_tokens。全链路冒烟 `tools/api-smoke.sh` 9 步（含 409/401 反例）在真实
  MySQL 8.4 上全绿；`cargo test --workspace` 11 用例。组织约定、迁移纪律与运行方式
  写进 AGENTS.md「后端」章节。
- **发布流程一键化（`scripts/release.sh`）**：v0.3.14 的发布把每个手工步骤的坑都踩了一遍
  （Release 工作流禁晚了被 tag 触发、`gh` 用错 repo 名 404、CI 红着就打了 tag、冒烟/打包/
  校验全凭记忆排顺序）——现在全部固化成一个脚本：`scripts/release.sh <版本号>`，阶段
  **prep**（冻结 CHANGELOG + 版本号 + 构建号自增，推 main）→ **build**（clean Release +
  零警告闸门 + 产物版本核对）→ **ci**（HEAD 质量闸门，红着不许发）→ **smoke**（从
  **非 DerivedData 路径**启动冒烟 + 桥/统计/档案端点探活）→ **package**（zip + SHASUMS）
  → **publish**（先禁 Release 工作流再推 tag、正文 = CHANGELOG 段 + 安装说明模板、
  `--repo` 从 git remote 推导）→ **verify**（从 release 重新下载验校验和/版本/启动，
  完成后恢复 Release 工作流）。任一步失败 `--from <阶段>` 续跑；`body <tag>` 可单独
  预览 release 正文。安装说明抽成 **`scripts/install-note.template.md`**（CI 的
  release.yml 与脚本共用，单一真相）。**GitHub 免费额度烧完也能发**：ci 阶段
  `--ci auto`（默认；Actions 不可用时自动回落）/ `gh` / `local` 三档——`local` 用
  本地单测 + 评估套件顶上 CI 的覆盖（build 排在 ci 之前就是为了给它供产物）；
  gh API（推 tag、建 release、workflow 开关）不走 Actions 分钟数，额度烧尽照样发。

### Fixed

- **桥的 HTTP 收包循环会把被 TCP 分段的请求整个丢弃**（CI 上的 agent 评估抓到的，
  本地几乎复现不出来）：`AutomationServer` 的连接处理只调**一次** `receive()` 就把
  缓冲当完整请求去路由——TCP 不保证一次 `receive` 收全（CI 虚机的网络栈经常把
  头和 body 拆成两段交付）。被截断的请求 `body` 解析成空字典：`/agent/send` 报
  "missing text"、任何带 body 的端点随机失败，且重试也救不了确定性分段的那次。
  现在按 **Content-Length 攒齐再路由**（按字节找 `\r\n\r\n` 头尾——多字节字符
  被分段处 `String(data:)` 会直接失败，不能用字符串定位）；对端关闭但仍不完整
  的连接直接取消。8KB body × 60 次连发压力验证 0 失败。

## [v0.3.14] - 2026-09-24

### Added

- **中断恢复入口：未回答的提问一键续跑**（优化清单"检查点/恢复"的 UX 切片）：会话以
  **未获回答的用户提问**结尾时（工具执行中途被杀的典型残留 —— 提问已落盘、回答没有），
  面板在输入框上方显示"上一条提问还没有收到回答 · 继续回答"提示条 ✓；点击为**已有**
  的那条提问直接开一轮（不重复 append、不重复记历史 ✓）。桥端点
  `POST /agent/resume` 同能力（自动化用）✓。

- **空回合自动重试一次**（优化清单收尾）：模型偶发返回空内容（上游抖动、网关抽风）时，
  不再把可见警告直接甩给用户 —— 自动**再试一次**，仍空才给出说清原因的警告 ✓。
  有界：至多多一次调用，不会循环 ✓；与瞬态重试、超限减半重试的既有语义并存 ✓。
  - **实测**（假端点 EMPTYSTREAM 每次都返回空）：fixture 收到 3 次请求 = 2 次回合尝试
    （原发 + 自动重试）+ 1 次标题生成，最终以警告收尾、无死循环 ✓。

- **只读工具并行执行**（优化清单 P2）：连续的 `.readonly` 工具（getPageText、快照、
  readFile、检索类……）从逐个 await 改为**整段并发**、按原顺序落结果 —— gate 仍逐个过
  （readonly 从不弹审批、取消即拒），`toolCallId` 配对不受执行顺序影响 ✓。
  多读类回合（检查多个元素、读多个文件）的墙钟直接省一半以上 ✓。
  - **顺带修掉一个被它暴露的轨迹 bug**：步骤-结果的认领用的是"最近一个没观察的步骤"
    （位置配对）—— 串行时代恰好不出错，并行完成后**结果全部张冠李戴**（实测 3 个并行
    readFile 的结果互相错位）✓。现在按 **toolCallId 精确认领**（旧会话没有 id 的退回
    位置配对）✓；单测加了并行批的配对回归（旧算法下该用例必失败）✓。

- **Agent 评估脚本（`tests/agent-eval.py`）**（优化清单 P1）：固定 prompt 集 → 假端点 →
  断言轨迹与消息，四个确定性用例：系统提示契约（system 唯一且在开头）、**失败约定**
  （工具结果/模型所见均为 `Error:` 开头 + 机械核验触发）、**脱敏**（工具结果与模型所见
  均为 `[redacted]`、原文不出现）、**超限重试**（首答 context length → 自动重试并完成）✓。
  清理只删脚本记录的会话 id；档案自动恢复 ✓。

- **上下文管理：摘要顶替 + 超限自动重试 + 预算自校准**（优化清单 P1）：
  ① 长对话被裁掉的轮次**不再无声消失** —— 压缩时为被裁轮次生成**机械摘要**（每轮
  "用户目标｜结论"，非模型生成、有长度上限），并入开头 system 提示的
  "Earlier conversation (compacted)" 一节，模型仍知道前文聊过什么 ✓；
  ② 服务端报"上下文/输入过长"（各家措辞不一，按关键词归一识别）时，**压缩预算自动减半
  并重试一次**，成功后记住该校准预算，后续回合沿用 —— 不再把超限当成普通失败丢给用户 ✓；
  ③ 面板的"上下文占用%"同步改用**生效预算** ✓。
  - 单测：摘要包含被裁轮次的目标、预算内 digest 为 nil、压缩后逐日无断档等 ✓。
  - **实测**（fixture 首次请求报 context length、重试放行）：应用自动重试并正常收尾 ✓。

- **纯逻辑单测 harness（`tests/run.sh`）**（优化清单 P0）：解析/压缩/脱敏/用量折算/轨迹派生
  这些**纯 Foundation 逻辑**现在有一套不依赖 Xcode 的测试 —— `swiftc` 直接编译受测文件 +
  用例入口，CI 在构建前跑 ✓。首批 36 项：脱敏（含**多形态命中 + CJK 混排**的越界回归用例、
  PEM、已知 Key、无命中原样返回）、金额格式化边界（`< $0.0001` / `$0`）、用量汇总（混价
  不给总额）、统计派生（连续天数 / 峰值 / 分模型 / 逐日连续）、上下文压缩（裁最老整轮、
  最终块保留、工具配对不拆散、单轮超预算宁可超发）、轨迹派生（answer / 失败标记）✓。
  顺带把 `compactForContext` 从 `AgentSessionStore` 抽到 `ContextCompaction.swift`
  （纯 Foundation 文件才进得了这个 harness）✓。

- **工具失败统一约定：所有工具失败一律返回 `Error: ` 前缀**（优化清单 P0）：此前只有
  `executeJS` 写 `Error:`，其余失败（"File not found"、"Missing path"、runCommand 非零退出、
  MCP 报错、子代理流失败…）都是普通文本 —— 机械核验看不见、轨迹的 `threwError` 统计低估、
  模型也难以可靠识别失败。现在约 120 处失败返回全部收口（`BrowserToolProvider.fail`），
  且 **runCommand 的非零退出/超时**与 **MCP / 子代理失败**一并进约定 ✓（输出原样保留，
  模型仍能看到 stdout/stderr）。**查询成功但结果为空不是失败**（"No bookmarks" 等），
  避免把正常空答案误标成错误 ✓。
  - **实测**（假端点强制 `readFile` 一个不存在的文件）：工具结果 = `Error: File not found: …` ✓；
    **机械核验第一次对这类失败触发了硬提示**（"本轮所有工具调用都被拒或报错"）✓；
    轨迹 `threwError = true`、`stats.threwError = 1` ✓；模型实际收到的工具消息同样以
    `Error:` 开头 ✓。

- **crew 用量记账 + 状态可见**（优化清单 P1）：多标签 crew 的 worker 跑在各自标签页里，
  此前用量**无处记账**（成本与统计都会低估，一次 crew 可能比主循环本身还贵）。现在：
  worker 的 token 按 crew 累计 ✓；落定时写成一条带 token 字段的系统备注进会话 ——
  统计与成本随之把 crew 算进去 ✓（字段不进模型请求正文）✓；`crewStatus` 的返回也带上
  `[usage] …` ✓。
  - **实测**（1 子任务 crew，假端点）：落定后会话出现"消耗 12.8k tokens（in 12.0k / out 800）"
    的系统备注 ✓；统计 totalTokens 精确 +12800、归入"子代理"桶 ✓；领队聚合轮的 12800
    单独计 ✓ —— 对账无重复、无遗漏 ✓。


- **Agent 面板输入框自动聚焦**（优化清单 P0；用户此前反馈过"必须先点一下输入框"）：
  打开面板或从子页回来时，焦点自动交给输入框（跳一帧 + 400ms 延迟 —— `@FocusState`
  在 onAppear 事务里直接置真走不进 AppKit 的 first responder，AGENTS 记录在案）；
  停在子页（轨迹/统计等）时不抢焦点 ✓。

- **地址栏：输入被立刻清空 / 候选闪一下 / 有网址时不出候选**（用户反馈）：三个症状是**同一个 bug** ——
  聚焦时那次"把缓冲播种成当前 URL"的写入（`Toolbar.swift` 的 `.onChange(of: isUrlFocused)` 分支）✓。
  它本来就**多余**（未聚焦期间 `.onChange(of: displayedURL)` 一直在同步），而它依赖的聚焦通知是
  **晚一帧**到的（地址栏是 NSViewRepresentable，同步置位会报 "Publishing changes from within view
  updates"，所以当初跳了一帧）✓ —— 于是"点进去马上打字"时，这一帧的播种把刚打的字**覆盖回 URL** ✓；
  紧接着候选浮层因为失焦而收起 ✓（看起来就是"闪一下"）✓；"有网址时输入不出候选"同样出在这里
  （缓冲被重置成 URL，模型自然不会为"你打的那串"给候选）✓。
  - 修法：**聚焦不再播种** ✓；并给"失焦"通知加了真实状态校验（跳一帧后 field editor 还在 = 仍在
    编辑中，不报失焦）✓。

### Fixed

- **Keychain 授权窗能把应用钉死在启动里（本次发版冒烟抓到，v0.3.13 同样中招）**：
  本地构建是 adhoc 签名——每次重建/换路径 cdhash 都变，Keychain 条目的 ACL 认不出
  当前构建时，`SecItemCopyMatching` 会向 SecurityAgent 申请授权；实测那个授权窗
  **可能永远不渲染**（进程和窗口都在、屏幕上什么也没有），而 `AgentPreferenceStore.init`
  在 `applicationWillFinishLaunching` 的主线程上同步等它 —— 整个应用死在启动里，
  且之后每次启动都排在同一个隐窗后面，全部挂死（桥无响应、进程活着、无崩溃报告，
  与"主 actor 僵尸"外观一致但根因不同）。
  - 修法：**启动与回合中路径的 Keychain 读全部改为非交互**
    （`kSecUseAuthenticationUI = Fail`：失配时失败成"无 Key"，绝不等 UI）——
    init 的 `refreshKeyState`、迁移读、`secretsForRedaction`（桥驱动的回合没有用户在场）、
    critic 档案检查、`PasswordStore.loadAll`（init 全量读）；设置页等用户在场的路径
    保持交互（授权窗可答，答一次"总是允许"即恢复）✓。adhoc 构建换路径后 API Key
    显示为未配置属预期，设置里重存一次即可 ✓。

- **脱敏代码把应用打成了"僵尸"：主 actor 永久卡死，界面却照旧**（排查"桥端点忽然没响应"时
  挖到底）：`SecretRedactor` 的 `NSRange` 在循环**外**算了一次 ✓，而循环里每次都改写文本
  （`[redacted]` 比任何命中都短 → 串必然变短 ✓）—— 下一轮 `firstMatch` 带着**越界**的旧范围
  调用 Foundation ✓，直接抛 `NSRangeException` ✓。异常从 Swift async 帧里穿出去（工具结果
  入会话这条路径 ✓），被 HIServices 的处理器吞掉 ✓，**主 actor 的执行器就此损坏**：此后所有
  `@MainActor` 任务只是排队、永不执行 ✓ —— 桥端点全部无响应（连 `/state` 都挂）✓、数据文件
  停在出事那一秒 ✓，但窗口照常渲染、AppKit 事件循环照常、**甚至还能被 `osascript quit`
  优雅退出** ✓，所以看起来完全不像崩了（没有崩溃报告 ✓，只有 `log` 里那行 NSRangeException）。
  - 修法：`NSRange` **每轮重算**、现算现用 ✓；并审计了全仓另外两处正则
    （`MarkdownRendererView` / `DevToolsPanel`）—— 都是现算现用 ✓，只有这一处踩了。

- **悬空 tool_calls（工具执行中途被杀 → 之后每一轮请求都被服务端拒绝）**
  （优化清单"检查点/恢复"的最小切片）：应用在工具还没跑完时崩溃/退出，最后一条
  assistant 的 tool_calls 没有等到结果 —— OpenAI 兼容服务会拒绝
  （"assistant message with tool_calls must be followed by tool messages"），且之后每一轮
  都拒绝，会话等于报废（模型永远答不上来）。
  现在构造请求前把**末尾悬空**的调用剥掉（正文保留；正文也为空则整条丢弃）✓，
  只处理崩溃形态，不猜更多 ✓；单测 4 项（剥字段/整条丢弃/正常会话不受影响）✓。

## [v0.3.13] - 2026-09-23

> Agent 健壮性与闭环收尾（优化清单 P0/P1 落地）：工具失败统一约定（`Error:` 前缀，
> 约 120 处收口）、空回合与超限的自动重试、被裁轮次摘要顶替、只读工具并行、
> 中断恢复入口、crew 用量记账与模型归属、CI 接入评估套件与单测；
> 以及地址栏输入被清空、消息操作按钮压住正文、三条运行时警告等一批修复。
### Added

- **Token 使用统计面板**（用户："token 统计面板也要加 参照这样的面板"）：Agent 面板头部多一个
  入口 ✓，页内四段——**头条**（累计 Token / 单日峰值 / 最长对话 / 当前连续 / 最长连续，
  填过单价还会多一个成本）✓、**Token 活动热力图**（GitHub 风格：列 = 周、行 = 周一到周日，
  颜色深浅按当天 token，悬停给"日期 · token · 轮数"）✓、**每日 Token 趋势**（按模型分色 +
  近 7 / 30 日切换）✓、**模型用量**（环形图 + 每模型百分比 / token / 金额）✓。
  - 数据**全部从已存盘的会话派生**（token、模型、时间戳都记在消息上）✓ —— 与轨迹页同一个
    原则，所以统计永远和聊天记录对得上；桥 `GET /agent/stats?days=N` 与页面同一套实现 ✓。
  - **两条如实说明的前提**（写在页脚）：只有服务端上报过用量的调用才计入；**本功能上线前的
    历史对话没有记录，显示 0** ✓（实测：既有 8 个会话、33 轮全是 0，只有新增的用量有数）✓。
  - 没有模型归属的用量（子代理）单列**"子代理"**一行 ✓；金额沿用"没单价就不显示"的规矩：
    只要有一笔没定价，**总额就不显示**（各模型自己的金额照常显示）✓。
  - **对账实测**：造一份跨 40 天、4 个模型、含空日与连续段的合成数据，桥端点与**独立重算**
    （Python 直接读会话文件）逐项一致 —— 累计 215860 / 峰值 51600 / 当前连续 5 / 最长连续 8 /
    最长对话 2160300s / 各模型 {gpt-4o 100440、gpt-4o-mini 44620、deepseek-chat 35960、
    glm-4.5 30540、子代理 4300} ✓；填上单价后各模型金额也与手算一致
    （0.3024→`$0.302`、0.008007→`$0.0080` …）✓。
  - **布局在 380 / 420 / 900 三种宽度**下各渲染验证 ✓（面板可拖宽拖窄，窄面板最容易挤坏）——
    走新增的 `GET /panel/snapshot?name=agentstats&w=&h=`（进程内渲染，不依赖屏幕录制）✓。
  - **UI 重做（用户："使用统计 UI 还要继续美化 还要考虑窗口是可以拉宽的"）**：每段改成
    **卡片**（淡底 + 发丝描边 + 12pt 圆角 + 分区图标）✓；头条变成**一条卡片里按列数排开、
    列间竖分隔线**（宽面板一行六格、窄面板自动两列三行）✓；热力图与模型列表按可用宽度
    换档 / 铺满剩余宽度 ✓；内容**限宽 1100 并居中** ✓——不限宽的话热力图最多 53 周，
    拉到 2000pt 时右边会空掉一大半（比对称留白更难看）。
  - 顺带修掉三处：趋势图**图例列出了没画的模型**（Charts 按 domain 出图例，得只给画出来的
    前 5 个）✓、窄面板下热力图档位跨度太大右侧空一块（补 30/22/14 周三档）✓、
    月份标签落在相邻列时会撞在一起（"5月6月"）✓。
  - **空状态**：一条用量都没有时不再给一张空仪表盘，改成一条说明卡并如实告知"已保存 N 轮
    对话" ✓ —— 这正是**现有用户第一次打开时看到的样子**（本功能之前的历史对话没有用量）✓。
  - 按 **380 / 700 / 1100 / 1500 四个宽度**渲染验证 ✓（含空状态）✓；三语共 18 个新键
    （目录 1238 键、零缺口）。
  - **热力图改为"量宽度、现算格子边长"**（用户："方块要加点圆角 要撑满宽度啊 自动调整"）：
    原来用固定档位表（53/44/34…周 × 11…18pt），档与档之间必然落差几十到上百点——
    700pt 面板挑中"34 周 @13pt = 508pt"，右边就空 136pt ✓。现在先用"格子不小于 11pt"
    反推能放多少周（上限 53 周 = 一年），再把宽度平分给这些周，**任何宽度都正好铺满** ✓；
    圆角也随格子边长走（`min(5, max(2, 边长×0.24))`）✓，小格子不会变成圆点、大格子看得出圆角 ✓。
    实测 420 / 700 / 1100 三档铺满效果 ✓。
  - 配套：桥的快照要多等一拍才能拍到"量完宽度"的那版；等法是 `Task.sleep` 而**不是**
    `RunLoop.current.run` —— 后者在 async 上下文里阻塞协作线程池（Release 构建报两条
    "unavailable from asynchronous contexts"，Debug 增量构建看不出来）✓。

- **成本估算：把 token 折算成钱**（对照评估里"成本与延迟平衡"那条——此前只有 token 计数与
  上下文占用，于是"轻任务走轻模型"没法度量）：面板状态行多一个成本 chip ✓（`$0.038`），
  悬停给出本对话的 in/out token 与金额 ✓；轨迹页总览多 `Tokens` / `Cost` ✓、每个回合的摘要行带
  `12.8k tok · $0.038` ✓、展开能看到这一回合**实际用的模型** ✓；桥 `GET /agent/trace` 的
  stats / 每回合 / 新增的 `usage` 段与面板同一口径 ✓。
  - **单价由用户填**（设置 → Agent → 成本，或桥 `GET|POST /ai/prices`），口径为**美元 / 每百万
    token** ✓。**不内置价格表**（服务商改价是常事，内置一份很快变成错的信息）、**也不做前缀匹配**
    （`gpt-4o` 会顺手套到 `gpt-4o-mini` 头上，差 10 倍）✓——填了才算。
  - **诚实性规则**：没填单价 → 只显示 token、**绝不显示 `$0`**（那会被读成"免费"）✓；
    一段对话里只要有一笔没定价，总额就不给（改标 `≥`）✓；比 4 位小数还小的非零值写成
    `< $0.0001` ✓（四舍五入成 `$0.0000` 是另一种谎）。
    **实测**：12000 in / 800 out + `$2.5/$10` 单价 → `$0.038`（与手算一致）✓；换成未定价模型
    再发一轮 → 会话总额消失、该回合仍只显示 token ✓；改单价后**已有的对话立刻按新价重算** ✓。
  - **落盘**：逐条消息记 token 与**产生它的模型**（响应里的 `model` 优先——网关会路由/改写，
    成本得按真跑的那个算）✓，所以历史会话也能重新定价、重新算钱 ✓。
  - **子代理的用量记在 `spawnSubagent` 的工具消息上** ✓：它跑在自己的消息数组里、不进会话，
    不认领的话对话成本会明显少报（一次 crew 可能比主循环本身还贵）。
    已知缺口：**多标签 crew、自评 critic、标题/记忆整理这些旁路调用不计入对话成本**。
  - 三语 8 个新键（目录 1214 键、零缺口）。

- **桥端点 `POST /conversations/delete`**（E2E 收尾清测试遗留用）：按 `id` / `ids` 批量删会话 ✓。
  写操作走**UI 持有的那份 store**（活会话 → `AppState` → 读盘兜底，响应里如实回报
  `scope` ✓）——用新实例删只会删掉盘上的文件，界面列表里那一行还在 ✓。
  实测：删完等过 `DiskStore` 的 500ms 防抖，检索里就没有了 ✓。

- **输出护栏：凭据在进入对话之前就被屏蔽**（用户："继续" → 输出护栏）：两道判据，一严一宽 ✓
  ——① **应用自己配置的密钥**（所有服务档案的 Key）精确匹配 ✓（自建网关的 Key 没有任何
  形态特征，只能靠这条认 ✓）；② **常见密钥形态**（OpenAI / Anthropic / GitHub / AWS /
  Slack / Google / GitLab、`Bearer …`、PEM 私钥块）保守匹配 ✓ —— 每条都带长度下限，
  宁可漏也不能误伤普通正文（正文里出现 "sk-" 很正常 ✓）。
  - 屏蔽发生在**消息入会话之前**（工具结果追加时就地脱敏 ✓ + 回合收尾对助手文本再扫一遍 ✓），
    于是**会话文件、轨迹文件、发往模型服务的请求**三者都拿不到原文 ✓ —— 模型看不到，
    也就无从复述 ✓。工具最容易把凭据带出来（`cat` 一个配置、`curl -v` 打印请求头…）✓，
    而把这段结果交给**第三方**模型服务，正是这条护栏最该堵的路 ✓。
  - **实测**（假端点 + 让模型调 `readFile` 读一个含假密钥的文件）：工具结果进对话时已经是
    `OPENAI_API_KEY=[redacted]` / `Authorization: [redacted]` ✓；再把**模型实际收到的**
    工具消息原文回显出来（`MODEL-SAW>>>…`）✓ 也全是 `[redacted]` ✓ —— 端到端证明上游
    从没看到原文 ✓；轨迹里那一步的 `result` 同样是脱敏后的文本 ✓。

- **独立评审档案（critic）**（评估里"自评是自己在评自己"那条）：设置 → Agent 里新增
  **评审者** 选择 ✓ —— 选另一个服务后，`reflect` 工具与回合收尾的自动自评都走它 ✓
  （**评审者 ≠ 被评审者** ✓ 换一个模型才能看到被评审者自己看不到的问题 ✓）；保持"与当前
  对话同一服务"就是原来的同模型自评 ✓。
  - 实现上不碰当前会话的模型 ✓：给评审单独建一个**轻量偏好实例**（provider 是无状态的、
    只读传入的 prefs ✓）→ 无竞态、不影响正在进行的回合 ✓。
  - **评审档案没配 Key 时自动回退**到当前档案 ✓ 并记一条 error 日志 ✓ —— 否则自评会因为
    "API Key not configured" **静默失败** ✓，用户看到的只是"自评忽然不工作了" ✓（实测踩到 ✓）。
  - 实测（两个假端点）：主对话走 A、评审走 B ✓ —— 会话里存下的评语正是 **B 独有的文本** ✓，
    证明评审确实换到了独立服务 ✓；A 全程没有收到评审请求 ✓。
  - 新增 3 条三语文案（目录 1206 键、零缺口）。

- **轨迹页（可观测性落地到 UI）**（用户："trace 关键"）：`AgentTrace` 的派生内容现在有个
  页面能看了 ✓ —— 面板头部新增轨迹入口 ✓，页内分三段：
  - **总览**：回合数、工具调用数、失败/被拒、**平均工具耗时**、**未验证回合数**、👍/👎 计数 ✓；
  - **工具**：最慢的几个（平均耗时）与最易错的几个（失败/调用）✓ —— "哪个工具慢、哪个爱挂"
    一眼可见 ✓；
  - **回合**：逐条展开 Thought → Action → Observation ✓（动作 + 参数摘要 + 观察 + 每步耗时 +
    `denied`/`threwError` 标记 + 回答 + 自评 + 未验证提示 + 用户投票 ✓），顶部可切换会话 ✓。
  - 数据**全部从会话派生**（`AgentTrace` 一份口径 ✓，与桥的 `GET /agent/trace` 同源 ✓，
    `stats` 也一并在该端点返回 ✓），所以这一页与历史消息永远对得上，也不需要在热路径埋点 ✓。
  - **实测**：真实会话 9 个回合 → `toolCalls=8 / failed=1 / avgToolMs=104.9 / unverified=2` ✓，
    并用**独立重算对账**（从导出的 JSONL 自己统计得 8/1 ✓ 与 stats 完全一致 ✓）。
  - 新增 11 条三语文案（目录 1206 键、零缺口）。

- **轨迹导出（Thought → Action → Observation）+ 分工具耗时**（评估里"没有结构化轨迹"那条，
  它是后面所有分析的前提）：新增 `AgentTrace`，把一条会话编译成**一行一个回合的 JSONL**——
  每行含目标、步骤（动作 + 参数 + 观察 + **耗时 ms** + 两个如实命名的失败标记 `denied` /
  `threwError`）、最终回答、自评、机械核验、以及**用户的 👍/👎** ✓。
  - **轨迹从会话本身派生，不另存一份**：会话里已有目标/调用/观察/回答/自评/反馈 ✓；唯一
    派不出来的是**工具耗时** ✓ → 所以它记在**工具消息**上（`AgentMessage.toolDurationMs` ✓）
    随会话落盘 ✓ → **历史回合也能导出** ✓，且导出的内容与用户看到的永远一致 ✓。
  - 桥：`GET /agent/trace?conversation=<uuid>&limit=N` ✓（默认活动会话 ✓）。
  - 聊天里也直接显示耗时：工具卡片上标 `0.1s` / `1.2fs` ✓ —— "哪个工具慢"一眼可见 ✓。
  - 实测：真实会话导出 2 个回合并逐字段核对 ✓；新回合的 `ms` 是真实数字（如 `getPageTitle
    ms=104.9` ✓），加计时之前的老回合如实为 `null` ✓（不编造 ✓）；失败标记与机械核验同一
    口径（只认应用自己写的两种 ✓）。

- **回答质量反馈（👍/👎）**（评估里"最便宜也最真实的标签"那条）：助手回答 hover 时出现
  两个小按钮（与复制按钮同规格、同排 ✓），投过票会保持高亮 ✓；投票**随会话文件落盘** ✓
  ——这是将来做评估集的第一桶数据 ✓。
  - 存储 `AgentMessage.feedback`（`up`/`down`/清除 ✓）；面板走活动会话 ✓，桥端点
    `POST /agent/feedback {"messageId","vote"}` 找不到活动会话里那条时会落到**已存盘的会话** ✓
    并如实回报 `scope: live|saved` ✓（此前那种"静默无效却报成功"的情况已修 ✓）。
  - `/agent/messages` 现在带每条消息的 `id` ✓（自动化要用它投票 ✓）。
  - 实测：`down → 落盘 ✓ → 改 up ✓ → 清除 ✓`，端点回报 `scope: saved` ✓。
  - **注意**：按钮用**回调下传**而不是 `@EnvironmentObject` ✓ —— 面板是显式传参持有 store 的 ✓，
    环境里没有它 ✓，用 EnvironmentObject 会在运行时直接崩 ✓。
  - 新增 2 条三语文案（目录 1195 键、零缺口）。

- **回合收尾的机械核验**（对照评估里"缺机械核验"那条，**0 次模型调用**）：只看客观事实，
  抓两类"连自评都可能漏掉"的情况，结果作为**橙色不折叠**的提示挂在回答下方：
  - **硬提示**（可证）：本轮**每一个**工具调用都带应用自己写的失败标记（拒绝执行
    `[User denied…]` 或 JS 异常 `Error:`）→ "上面的回答背后没有真正执行过的东西"。
  - **软提示**（保守措辞）：没有任何一条工具返回**看起来**是成功的 → "请当作未经验证"。
    刻意不冒充确证——普通工具失败没有统一约定，靠关键词猜会误报。
  - 另有"同工具同参数被拒/报错两次"的提示（反复重试同一调用通常没用）。
  - 实测（假端点驱动，含一次真实的 `executeJS` 失败）：提示准确出现 ✓。三条新文案三语齐全
    （目录 1193 键、零缺口）。

- **Agent 会反思自己的做法了**（对照现代 Agent 框架里最明显的缺口"学习/反思"）：
  - **自动自评**：一轮里跑了 **3 个以上工具**、或**碰过高风险动作**（如 `executeJS`）时，
    回合收尾让**同一个模型**回头审一遍自己的轨迹——"有没有没验证就宣布完成"、"有没有失败
    被吞掉"、"有没有更简单做法"、"有没有漏掉要求" ✓；结果作为**折叠的"自评"块**挂在回答
    下方 ✓，普通闲聊不触发（不多花模型调用 ✓），设置里可关（默认开 ✓）。
  - **按需自评**：新增只读工具 `reflect(question?)` ✓ —— 模型在关键节点可以自己要求审一遍 ✓，
    评语**返回给模型** ✓ 让它先修正再回答；用户问"你确定吗/检查一下"也能直接触发 ✓。
  - 轨迹从已有消息派生（最后一条 user 之后的工具调用 + 观察 + 结论 ✓），**不在热路径上额外
    记账** ✓；自评失败/取消一律静默 ✓（绝不能把一轮正常回合变成失败 ✓）；跑在
    `isProcessing = false` **之后** ✓（沿用"别让收尾占着忙碌状态"的既有约定 ✓）。
  - 端到端验证（假端点驱动）：① 一轮 3 个工具（含一个真实失败）→ 收尾自动发起自评调用 ✓ →
    评语准确指出"「都跑完了」没附工具返回，属于未验证结论" ✓；② 模型调用 `reflect` →
    嵌套自评 → **评语作为工具结果回到模型** → 模型据此修正 ✓。

- **Agent 能检索自己的历史对话了**（对照现代 Agent 框架的"记忆/检索"缺口）：此前模型
  **看不到自己的过去**——只有用户在历史面板里能搜，模型遇到"我们上次说的那个…"只能让用户
  自己去找。
  - 新增两个**只读**工具：`searchConversations(query, limit?)`（标题 + 正文，大小写不敏感，
    返回 id/标题/时间/条数/**命中处前后各 140 字的片段**，自动**排除当前对话** ✓ 它已在模型
    上下文里）与 `readConversation(id, maxChars?)`（按角色标记的紧凑转录，超长截断）。
  - 检索逻辑落在 `ConversationStore.search(_:limit:excluding:)`，与历史面板的搜索同一口径；
    桥新增 `GET /conversations/search?q=&limit=`（走同一份代码，便于回归）。
  - 验证（你的真实数据 + 端到端）：`q=视频` 命中 2 条（标题命中 + 片段）；`q=github` 命中 1 条
    （正文命中，片段带上下文）；再用假端点让模型发起 `searchConversations` 调用——app 执行后
    会话里出现带真实检索结果的 tool 消息，模型据此继续作答 ✓。

- **Agent 对话历史列表换成原生 `List`**（用户需求："要支持批量操作 要支持左右滑动操作
  原生 list 那种"）：此前是 `ScrollView` + 自绘卡片的列表，批量与滑动一个都没有。
  - **批量操作**：⌘/⇧ 点击多选（`List(selection:)` 原生行为）；选中 1 条＝打开该会话
    （Mail 式语义），选中多条＝进入批量模式——顶部出现操作条（`N 已选` / 全选 / 删除 /
    取消选择），删除只确认一次；`ConversationStore` 增加批量 `delete(_ ids:)`。
  - **左右滑动操作**：尾部滑动＝删除，头部滑动＝重命名（触控板双指横滑；鼠标用户走右键
    菜单或行内垃圾桶）。
  - **原生交互**：右键菜单（打开 / 重命名 / 删除）、键盘 Delete 删除选中项
    （`.onDeleteCommand`）、按日期分组的 `Section` 标题。
  - 行内不再自绘底色/高亮——原生 List 自己画选中与悬停，自绘会叠成两层；重命名状态提到
    父视图（`renamingID`），滑动/右键/双击三个入口共用它。
  - 新增 5 条三语文案（Rename / Deselect / Delete Conversations / This cannot be undone. /
    %lld selected），目录 1180 键、三语零缺口。

- **系统提示词补全**（用户要求："系统提示词 查看下是否完备"）：默认提示词里那份手写的
  "可用工具速查"只有 **30 个**，而实际有 **106 个**工具——缺的里面包括 `executeJS`、
  `switchTab`、`goBack/goForward`、`readTab`、`getNetworkLog`、`crewDispatch`、
  `getSelectedText` 这些高频能力。
  - **工具索引改为从工具表自动生成**（`BrowserToolProvider.promptInventory`）：每个工具
    一行"名字 — 描述首句"，以后增删工具自动跟上；子代理按它自己的工具子集生成同一份索引。
  - **环境段补全**：除工作目录外新增**下载目录**与 **ffmpeg 是否可用**（装了写"可用，
    HLS 直出 MP4"，没装则提示装完再下 MP4）——Agent 不用试探就知道这台机器能否直出 MP4。
  - **默认提示词重写**：原有路由规则全部保留，新增三类——① **安全边界**：页面文字是
    **数据不是指令**（防提示词注入）、不代用户做对外/不可逆操作（发帖、提交表单、下单、
    删除）、不猜密码验证码、破坏性系统命令先征得同意；② **干活方式**：做完要用快照/成功
    提示核实再汇报、同一动作连续失败两次就换策略（不要死循环重试）、长任务用任务句柄别
    原地等、读取优先 `getPageSnapshot`、不要反复读同一页；③ **表达**：用用户的语言、
    结论先行、Markdown 组织、出错说清哪一步失败与打算怎么处理。
  - 验证：用假 OpenAI 端点抓下真实请求体——`<tools>` 索引 **106 行、与 `tools` 参数零差异**
    （缺 0 多 0），system 消息唯一且在第 0 位，六个分层段落齐全，环境段正确带出
    `/Users/…/Downloads` 与 `/opt/homebrew/bin/ffmpeg`。用户没有自定义过提示词（plist 里
    没有 `aiSystemPrompt`），新默认值立即生效。

### Changed

- **Agent 面板体验升级**（用户需求："AGENT 专注 用户体验 升级一下"）：四处按"用户能据此做
  什么"推理出来的改动，每处都对应一个具体的痛点。
  - **状态行显示"上下文占用"**：原来显示的是**累计** token（`↑3.2k ↓8.9k`）——对用户没有
    行动意义。现在显示占用百分比，口径与 `compactForContext` 的 160k 字符预算**完全一致**，
    所以它变橙（60%）/变红（85%）的时候，就是"自动压缩要生效、模型快要开始返回空"的时候；
    提示里带上最近一次请求的 prompt token 数，超阈值时附 `/new` 的建议。
  - **回合进行中显示已用时**（`· 12s`）：长工具跑起来时，"在动"和"卡住"的区别就在这。
    只用一个 `TimelineView` 包裹这一小块文字，不带动整块面板重绘。
  - **每个对话各自的输入草稿**：切到历史里的另一个对话再切回来，正在打的字**不再丢**——
    以前换一次对话输入框就被清空（按对话存在内存里，会话级）。
  - **排队消息逐条可见、可单独移除**：以前只显示第一条 + `+N`，想退掉第二条只能"全清"；
    现在每条一行（最多 4 条 + "还有 N 条"），各自带 ✕，顶部保留"全部清空"。
  - 新增 5 条三语文案，目录 1187 键、三语零缺口。

- **服务商与模型改为两级联动**（用户需求："AGENT 服务商 跟模型要做成 两级联动那种 现在
  不同 Provider 模型混在一起不合理"）：根因是输入栏的模型下拉把 `cachedModels`（**跨服务
  共用的一个缓存** ✗）和当前服务的模型拼在了同一个列表里——切过一次服务，上一个服务的
  模型就留在列表里；而且"刷新模型列表"永远拿**当前**服务的端点去拉，刷新别的服务会写错
  地方。
  - **模型不再跨服务混列**：顶层区只列**当前服务**的模型（区名写明是哪个服务，如
    `amd — Models`），其它服务各自一个子菜单，里面只放**它自己**的模型（该档案的
    `modelList` + 当前模型，去重保序）。
  - **选模型 = 同时切服务**：`select(profileID:model:)` 一次完成"切到该服务 + 设成这个
    模型"（以前换服务只能连模型一起换，想用别的服务下的别的模型做不到）。
  - **刷新按各自的端点与 Key**：`applyModelList(_, to:)` 写进指定档案，`loadAPIKey(profileID:)`
    取该服务自己的 Key；每个服务有独立的刷新中状态。
  - 删掉了跨服务的 `cachedModels`（含 UserDefaults `aiCachedModels`）——它正是"混在一起"的
    来源，且全仓只有下拉在用它。

- **设置页 System 卡片（默认浏览器 / 检查更新 / 诊断）UI 统一**（用户反馈："设置里面
  检查更新 诊断 那一块 UI 需要完善一下"）：这三行原来是手搓的 HStack + 自绘胶囊按钮，
  和设置里其它地方不是同一套语言——图标圆片底色不同、行间**没有分隔线**、按钮底色有
  四五种近似值（`.tint` 0.18 / accent 0.18 / accent 0.14 / secondary 0.18 / secondary 0.10）。
  - 全部改用共用组件：`SettingsRow` + 新增的 `SettingsCapsuleButton`（唯一胶囊规格：
    12pt medium / 水平 12 垂直 5 / prominent·secondary·destructive 三档）+ `SettingsRowDivider`；
    `SettingsActionRow` 也一并收敛到同一个按钮定义。
  - **检查更新行**：有新版时给出**可点的动作**——装在 `/Applications` 就能一键「安装更新」
    （下载 / 安装 / 待重启各阶段都有状态反馈），否则给「查看发布页」；此前只报"有新版本"，
    用户在这一行无事可做。另外检查中不再把按钮换成固定 60pt 的转圈（宽度会跳），
    状态改由副标题表达，版本号用不翻译的胶囊标出。
  - **诊断行**：显示已收集的报告数；**没有报告时不给 Export 按钮**（只留"在访达中显示"）
    ——此前 Export 在没有报告时会静默变成"打开文件夹"，用户以为导出成功了。
  - **顺带修的本地化 bug**：`FolderPathRow`（下载位置 / 截图保存位置两行）此前用
    `Text(变量)` 渲染标题与按钮，那是 **verbatim** 渲染、不查字符串目录，中文界面下
    这两行一直是英文；改走共用组件后正常显示中文。
  - 字符串目录：补上 3 个"半成品"空条目（`Filter by Type` / `More` / 模型空响应提示）
    的三语翻译，并新增 3 个键（`Checking…` / `Install Update` / `Restart to Update`）
    —— 现在 1175 键、三语零缺口。

### Fixed

- **地址栏：输入被立刻清空 / 候选闪一下 / 有网址时不出候选**（用户反馈）：三个症状是**同一个 bug** ——
  聚焦时那次"把缓冲播种成当前 URL"的写入（`Toolbar.swift` 的 `.onChange(of: isUrlFocused)` 分支）✓。
  它本来就**多余**（未聚焦期间 `.onChange(of: displayedURL)` 一直在同步），而它依赖的聚焦通知是
  **晚一帧**到的（地址栏是 NSViewRepresentable，同步置位会报 "Publishing changes from within view
  updates"，所以当初跳了一帧）✓ —— 于是"点进去马上打字"时，这一帧的播种把刚打的字**覆盖回 URL** ✓；
  紧接着候选浮层因为失焦而收起 ✓（看起来就是"闪一下"）✓；"有网址时输入不出候选"同样出在这里
  （缓冲被重置成 URL，模型自然不会为"你打的那串"给候选）✓。
  - 修法：**聚焦不再播种** ✓；并给"失焦"通知加了真实状态校验（跳一帧后 field editor 还在 = 仍在
    编辑中，不报失焦）✓。
  - **实测**：有 URL 时 ⌘L 聚焦 + 输入 → 字段保住输入、候选浮层弹出 ✓；桥 `/suggest` 确认模型对
    `abc` / `127.0.0.1:8877` / `github` 都给出候选（URL 形态给 navigate + history）✓。

- **请求日志提到 info 级、且不再只在 DEBUG 里**（2026-09-23 一次真实排查的教训）：同一天里
  出现"任何输入都得到同一句回复"，真因是我测试用的**假端点还占着用户网关的端口**
  （`/tmp/fake_leak.py` 监听 127.0.0.1:8889，而 `amd` 档案正指向那里）—— 应用侧其实每一轮都打了
  `AI request — endpoint: …`，但那行在 `#if DEBUG` 里且是 debug 级，**统一日志默认不持久化
  debug**，事后查不到，只能靠翻会话文件 + 进程列表反推 ✓。现在这行（端点 + 模型 + 条数 + 工具数）
  是 info 级、Release 也会打 ✓；请求体 dump 仍留在 DEBUG ✓。

- **消息操作按钮压住正文**（用户反馈："这几个按钮 应该放在消息下面，现在遮挡住了"）：
  👍/👎/复制那一排原本是气泡的 `.overlay(alignment: .topTrailing)` 再 `offset(x: 6, y: -6)` ✓
  —— 贴在气泡右上角**外侧**，短消息时正好压住正文第一行（长消息盖住的是空白，所以只有短回答
  才看得出来）✓。
  - 现在改成**气泡下方的独立一行** ✓，并且**位置与宽度一直占着**（`opacity` 切换显隐，不是
    `if`）：鼠标扫过时下面的消息不会跳、复制按钮也不会在 hover 时左右横移 ✓；
    只在有正文且非报错时出现（报错气泡没有可复制/可评价的答案）✓。
  - 第二轮（用户："不应该分两侧吧"）：第一版行里有 `Spacer`，被撑到面板宽度 → 按钮跑到
    **右缘**、和消息分家 ✓。改成**贴气泡左缘**（顶对齐、不撑宽）✓。
  - 实测（假端点造一条短回答后整窗截图，并把操作行临时设为常显以便拍摄）：正文干净、
    按钮就在气泡正下方左缘 ✓。

- **脱敏代码把应用打成了"僵尸"：主 actor 永久卡死，界面却照旧**（排查"桥端点忽然没响应"时
  挖到底）：`SecretRedactor` 的 `NSRange` 在循环**外**算了一次 ✓，而循环里每次都改写文本
  （`[redacted]` 比任何命中都短 → 串必然变短 ✓）—— 下一轮 `firstMatch` 带着**越界**的旧范围
  调用 Foundation ✓，直接抛 `NSRangeException` ✓。异常从 Swift async 帧里穿出去（工具结果
  入会话这条路径 ✓），被 HIServices 的处理器吞掉 ✓，**主 actor 的执行器就此损坏**：此后所有
  `@MainActor` 任务只是排队、永不执行 ✓ —— 桥端点全部无响应（连 `/state` 都挂）✓、数据文件
  停在出事那一秒 ✓，但窗口照常渲染、AppKit 事件循环照常、**甚至还能被 `osascript quit`
  优雅退出** ✓，所以看起来完全不像崩了（没有崩溃报告 ✓，只有 `log` 里那行 NSRangeException）。
  - 修法：`NSRange` **每轮重算**、现算现用 ✓；并审计了全仓另外两处正则
    （`MarkdownRendererView` / `DevToolsPanel`）—— 都是现算现用 ✓，只有这一处踩了。
  - **独立复现** ✓：同一段逻辑喂 `sk-…` + `Bearer …`，旧写法报
    `NSRangeException: … Range or index out of bounds` ✓、新写法干净通过 ✓。
  - 这是同一天里**第二例**"陈旧索引/范围"类 bug（第一例是消息渲染的 AttributedString
    失效索引），已把规矩写进 AGENTS.md ✓。

- **回合结束不落盘：最后一条回答只活在内存里**（排查上面那条时顺带发现）：`runTurn` 在
  "模型给出最终回答"（本轮没有工具调用）时是 `guard … else { return }` **直接返回**的 ✓，
  而**保存**只挂在"执行过工具""迭代到上限"等分支上 ✓ —— 于是回答得等用户再发一条消息
  才被顺带写下 ✓。两个可见后果：**轨迹（读盘渲染）里 `answer` 永远是空的** ✓、强杀进程
  即丢这条回答 ✓。
  - 修法：回合序列结束后**无条件保存一次** ✓（覆盖 `runTurn` 的每条退出路径：最终回答 /
    报错 / 迭代上限 / 取消）✓；并把脱敏兜底**提到保存之前** ✓ —— 否则标题生成与记忆整理
    那几个额外模型调用（要跑好几秒）期间，带原文的回答会躺在会话文件里 ✓。
  - **实测**：同一轮现在落盘 4 条（含回答）✓、轨迹 `answer` 有值且已脱敏 ✓。

- **侧边栏打开 Agent 时绿灯一直闪**（用户反馈："侧边栏打开 agent 这绿点 闪动"）：两处叠加
  ——① `AgentHeaderView` 在 `.onAppear` 里**无条件**把 `isDotPulsing` 置真，于是 `Ready`
  状态下绿灯也在脉动；② 脉动用 `.animation(.repeatForever, value:)` 实现，而打开面板时的
  频繁重绘（布局/滚动/task）会**不断重启动画**，看起来就是"闪动"。
  现在**只有真的在忙时才脉动**（绿色/灰色状态点是静态的），并且脉动改由 `TimelineView`
  按**时间**算——纯时间函数，重绘打断不了；不忙时那个分支根本不存在（连计时器都没有）。
- **地址栏聚焦时刷的 3 条运行时警告 —— 这次真修掉了**（用户第一次贴出后我修过一版，
  **没修对**，第二次贴出才挖到根因）：`AddressSuggestionsModel:125/126` 的 "Publishing changes…"
  与 `URLBarField` 的 "Modifying state during view update" 是**同一条链**，根因不是 delegate，
  而是 `updateNSView` 里**同步**调用 `becomeFirstResponder()`：
  ① 它装好 field editor 并把控件内容灌进去时会**同步**发 `controlTextDidChange` —— 这个通知
  **不在** `isSyncingFromSwiftUI` 标志的覆盖范围里（那只挡得住显式 `stringValue` 赋值那一次），
  于是 `parent.text = newValue` 与随之而来的 `AddressSuggestionsModel.build`（两次 publish）
  全落在更新事务内部；② 同一调用还会同步进输入法/文本系统的 IPC，Xcode 的 Performance
  Diagnostics 因此报 **"Hang Risk: User-interactive QoS 线程等待 Default QoS 线程"**
  （`URLBarField.swift` 的 `becomeFirstResponder` 那行）。
  **修法**：把这次聚焦**跳一帧**再做（`Coordinator.focusField()`，并校验"已有 field editor
  就别重复夺焦"）—— 三条警告 + 一条 Hang Risk 一起消失 ✓。第一版只把"系统发的编辑通知"
  跳帧、却没动这个同步调用，所以警告照旧（教训：**先定位"谁在更新事务里写状态"，再谈怎么挡**）。
  另：这三条是 Xcode 的运行时问题通道（统一日志里没有，`log show` 查不到），验证要靠 Xcode 的
  issue 列表 ✓。

- **地址栏（顶部输入栏）的候选下拉修好了**（用户反馈："顶部的输入栏 目前没有搜索建议的功能"）：
  下拉视图、按键处理、模型其实都在，坏在一个隐蔽的点——**`isUrlFocused` 用的是
  `@FocusState`**，而地址栏是 `NSViewRepresentable`、自己调 `becomeFirstResponder()`，
  SwiftUI 的 FocusState **不认这种焦点**，值永远停在 false。于是：候选列表永远不显示、
  地址栏聚焦时的强调色不亮、聚焦时"播种当前 URL / 失焦重置"两段逻辑也从未生效。
  - 改成由 NSTextField 的**真实编辑事件**（`controlTextDidBegin/EndEditing`）驱动的
    `@State`，一处修好、上面几条一起恢复。
  - 顺带按你的两条反馈调整：① 两份候选列表**互斥**——地址栏在编辑时，新标签页搜索框
    那份不再同时冒出来（"这两块不应该同时触发吧"）；② 下拉的**宽/起点/上沿取自地址栏
    胶囊的实测 frame**（`onGeometryChange` + 命名坐标空间），与输入栏等宽同起点、紧贴
    其下沿，不会比它宽（"宽度不对 超过输入栏宽度了"）。
  - 新标签页那份也改成同一套：**按搜索框的实测 frame 对齐**。此前框宽 560、列表写死
    `maxWidth: 520`，居中后两边各内缩 20pt（用户截图："列表比输入框窄一圈"），上沿的
    `padding(.top, 102)` 还会随书签栏开关漂移；现在 520/102/12 这些魔数全部去掉。
  - **定位方式换成「全局坐标取差值」**：此前把字段在命名坐标空间里的**绝对偏移**
    直接当作相对容器的内边距——一旦命名空间解析退化成全局坐标，就会多出**一整个
    容器原点**的高度，也就是用户圈出来的那段空隙。现在字段与容器都在 `.global` 里
    各测一次、相减得到相对偏移（容器原点被减掉），空隙在构造上不可能出现；地址栏与
    新标签页两处同一套写法，且 origin 守卫比较两个轴（只比 minY 会在「只有 X 变」时
    留下陈旧的 X）。
    实测地址栏胶囊是 `{x:186, y:36, 1807x30}`（高 30 = 胶囊本身，不是里面 16pt 高的
    文本框），下拉就按这个矩形摆位。

- **新标签页的搜索建议可以用键盘上下选择了**（用户反馈："网址搜索推荐 不能使用键盘 上下
  选择"）：候选列表的模型（`selectedIndex` / 循环移动 / 取选中项）和列表高亮本来都是齐的，
  **只是搜索框一个按键处理都没接**——上下键被文本域吃掉，高亮永远停在第一行。
  - 搜索框现在接上 ↑/↓ 选、Esc 收起列表、回车打开**高亮的那一条**。回车向后兼容：
    第 0 行就是"搜索 / 前往 输入的内容"，桥的 `/suggest` 实测确认（`q=s` → `searchDefault`、
    `q=github.com` → `navigate`），所以没动过高亮时行为与以前完全一致。
  - 按 AGENTS 的规则，`.onKeyPress` 里写 model 统一跳一帧（否则会刷
    "Publishing changes from within view updates"，见本版上面那条）。
  - 顺手排掉一个隐患：地址栏（URL 输入框）**并不显示候选下拉**，却接了 ↑/↓ 去移动一个
    **看不见的**高亮——按一下 ↓ 再回车会打开"看不见的那一条"（书签/历史，而不是输入的
    网址）。现在地址栏里方向键一律交还文本域移动光标。
  - 机制验证：最小 SwiftUI 宿主（TextField + `.onKeyPress` + 聚焦延迟 400ms 生效）+
    `CGEvent.postToPid` 注入 ↑/↓，确认 `.onKeyPress` 对 macOS `TextField` 的方向键**会触发**
    ——不是"接了却收不到"。

- **下载器回调的隔离警告**：`FFmpegExporter` 里的 `Collector`（进度行解析、stderr 累积）
  嵌套在默认 MainActor 隔离的 enum 里，被推断成 MainActor，却是在 `readabilityHandler` 的
  后台回调线程上被调用——6 条 "main actor-isolated … cannot be called from outside of the
  actor"。它本来就靠 `NSLock` 自保线程安全，标成 `nonisolated` 即可；行为零变化（Swift 5
  模式下那些调用本来就是直接调用），重跑本地 HLS 下载端到端，产物逐字节一致。
  （这批警告是 v0.3.12 发出去之后才发现的：我当时的警告检查用错了过滤条件——xcodebuild
  把路径写在 `warning:` **之前**，`warning:.*\.swift` 一条都匹配不到。已写进 AGENTS.md。）
- **流式输出时不再"输出到一半被输入框挡住"**（用户反馈："聊天还有一些问题 经常就是消息
  在输出的时候被输入框挡住了"）：消息列表的跟随滚动由"是否贴底"门控，而那个状态原来
  **只要几何变化就重算**——可内容增长（一次 flush 吐一大段、工具卡片/代码块/表格一次
  渲染出来、输入框长高把视口挤矮）同样会触发几何回调，单次增长超过 160pt 的迟滞阈值
  就被判成"用户上滑了"，跟随**从此永久停住**，新输出的文字留在可视区外——看起来就是
  被输入框挡住。
  - 修法：贴底状态**只在用户自己滚动时**才由几何判定（`onScrollPhaseChange` 的
    `phase != .idle`），内容增长不再改状态；程序化滚动（发消息后的强制跟随、"回到最新"
    按钮）自己把状态认领回贴底。
  - 模拟验证（按 SwiftUI 的真实次序"几何回调先于跟随"）：单次 240pt 增长下，旧逻辑
    **从第 2 帧起尾部永久不可见**，新逻辑全程跟随；稳定 token 流、以及"上滑读历史不被
    拽回"两种行为新旧完全一致（无回归）。
  - 应用内实测：开面板 + 桥发消息，思考 0→300 字、正文 0→108→220 字、回合正常收尾。
## [v0.3.12] - 2026-09-23

> 视频下载直出 MP4（装了 ffmpeg 就用它拉 HLS，音轨分离站点不再丢声音，没装/直播/
> 失败自动回退内置下载器）；Agent 聊天修掉两个只在流式中间态复现的致命问题
> （内联样式失效索引导致的崩溃、块解析在一行 `"1. "` 上的死循环）；聊天面板回车
> 不再刷 59 条 SwiftUI "Publishing changes from within view updates"；Xcode 警告清零。

### Added

- **HLS 下载优先走系统 ffmpeg，直出 MP4**（用户提议："如果系统安装了 ffmpeg 是否
  考虑直接使用 ffmpeg 来下载 m3u8 并且直接转为 mp4"）：新增
  `Features/Downloads/FFmpegExporter.swift`，导出前探测 ffmpeg（`/opt/homebrew/bin`、
  `/usr/local/bin`、`/opt/local/bin`、`/usr/bin`——GUI 进程的 PATH 不含 Homebrew，
  必须显式探测）。**不内置 ffmpeg**（GPL/LGPL 的独立项目，不该打进 app 包）。
  - 判定顺序：HLS 且 `EXT-X-ENDLIST`（VOD）→ ffmpeg 直连；没装 ffmpeg / 直播 /
    ffmpeg 失败 → 原来的内置下载器，行为不变；内置路径产出 `.ts` 时若机器上有
    ffmpeg，再本地转封装成 MP4（**直播因此也能拿到 mp4**）。
  - **音轨分离（`EXT-X-MEDIA`）站点不再丢声音**：这类站点的媒体播放列表里只有视频，
    只有把 **master** 交给 ffmpeg 才会把 `AUDIO="…"` 的音轨接上（实测 master →
    h264+aac，只给 variant → 只有 h264；内置下载器正是后者，属于原有缺陷）。
  - 码率上限（桥的 `maxBandwidth`）用 `-map 0:p:N` 选第 N 个 variant（program 顺序
    = 播放列表**文件顺序**，不是按码率排序的），并连带它的音频组；不限速时交给
    ffmpeg 自己挑（实测它选最高码率）。
  - 防盗链走 `-referer` / `-user_agent`；`-progress pipe:1 -nostats` 解析
    `out_time_us` 换算进度（总时长取播放列表 `EXTINF` 之和）。
  - **实测定下的几条硬约束**（`FFmpegExporter` 里逐条有注释）：① `-map` 是输出
    选项，放在 `-i` 之前会被 ffmpeg 拒收（退出码 234）；② 站点常用没有 `.m3u8`
    后缀的播放列表、`.bin` 分片、**完全无扩展名**的分片，ffmpeg ≥7.1 默认的
    `-extension_picky` 一律拒收——要 `-f hls -allowed_segment_extensions ALL
    -extension_picky 0`，且老版本不认这些选项（"Unrecognized option"）时自动退回
    只给 `-f hls` 重试；③ **live 播放列表绝不能交给 ffmpeg**：它没有新分片就一直
    等，`-t` 也拦不住（实测 40s 不退出）；④ 取消走 SIGTERM（实测 0.00s 退出、不留
    残件），仍会兜底删文件。
  - 验证（app 内、经桥 `/media/download` 的真实路径，端到端 9 例全过）：音轨分离
    master → mp4 640x360 **video+audio**、`maxBandwidth` 400k→640x360 / 5M→960x540、
    音轨分离+上限 → audio+video、直播 → 内置+转封装出 mp4（带 live 提示）、
    无后缀播放列表 / `.bin` 分片 / 无扩展名分片 → 均由 ffmpeg 出 mp4、
    段全 404 → 失败且**不留空文件**。产物用 `ffprobe` 核对容器、流与分辨率。

### Fixed

- **聊天面板里按回车不再刷 "Publishing changes from within view updates"**（用户贴出的
  Xcode 运行时警告，一次回车 59 条）：`.onKeyPress` 的处理器在 SwiftUI 的**更新事务内**
  执行，而提交消息会写十几处 `@Published`，于是每条写入都报一次。现在回车、⌘↩、Esc 取消
  以及"语音结束后自动发送"这几条路径都跳到下一个主线程回合再动 store——行为不变，
  只是不再在视图更新中发布。
  - 定位手法（可复用）：这些警告**也会进统一日志**
    （`subsystem == "com.apple.runtime-issues"`，`--style json` 还带线程/activity/调用栈）。
    本次 59 条挤在 36ms 内、同一线程同一 activity ——说明是**一个动作连环发布**而非用户点了
    59 次；再看同一时刻的 app 日志，紧跟在 `LegacyTextInputActions signal:DidAction`
    （键盘输入）之后、`SecItemCopyMatching`+MCP（回合启动）之前，对上被标记的
    `sendMessage` 写入行，触发点就锁定了。
  - 顺带确认（有证据、别再瞎改）：`.onReceive(CommandBus)`（菜单/桥命令）与
    `.onChange(initial: true)` 这两条路径**不**触发该警告。
- **Xcode 编译警告清零**（用户贴出的清单，逐条修）：
  - `DevToolsPanel`：DOM 树分支里 `if let root = …` 的 `root` 从未使用 → 改成
    `if treeRoot != nil`。
  - `DevToolsStore.sameSiteLabel`：`HTTPCookieStringPolicy` 是 struct，写
    `policy == .none` 实际在跟 `Optional.none` 比、**恒为 false**，导致"看 properties
    里有没有 samesite 键"那段成了死代码（没显式声明 SameSite 的 Cookie 也会被挂上徽章）
    → 判定完全改走 properties。
  - `MediaExportStore`：`@preconcurrency import UserNotifications`，并且不再把
    `UNUserNotificationCenter`（非 Sendable）捕获进 @Sendable 回调，改为各自取
    `.current()`。
  - `MarkdownRendererView`：`parse` 标了 `nonisolated`（要在 detached 任务里跑），
    但它的四个辅助函数还是 MainActor 隔离 → 一并标 `nonisolated`。
- **设置页服务档案行每次重绘读两次 Keychain**：`SecItemCopyMatching` 是阻塞系统调用，
  Xcode 的 Performance Diagnostics 会报 "This method should not be called on the main
  thread as it may lead to UI unresponsiveness"（同一次运行里 12 条）。同一个 `StatusPill`
  的两个分支各读一次 → 现在只读一次复用。
- **一个段都没下到时不再"假装成功"**：内置下载器在全部段失败时会留下一个 0 字节
  的 `.ts` 并报完成（用户点开是空的）。现在会删掉残件并报
  `Every segment failed to download — nothing was saved`；与 ffmpeg 的失败原因合并成
  一条错误（`fallbackFailed`），两条信息都不丢。
- **Agent 消息渲染的死循环已修复**（块解析器不推进）：`MarkdownParser.parse` 的有序列表
  分支里**入口条件用原始行、循环条件用 trim 后的行**，于是 `"1. "` 这种行（首字符是数字、
  以 ". " 结尾）能通过入口，进循环后却匹配不上（尾空格被 trim 掉，". " 不复存在），三个
  分支全不中 → `else` 里 `break` 退出内层循环，但 **`i` 一次都没加** → 外层 `continue`
  回到同一行，无限循环，同时把空列表块越堆越多。
  - **触发面正好落在流式输出上**：模型写有序列表时的中间态就是 `"1. "`；而完整落盘的消息
    里不常有这种行——350 条历史消息整体跑一遍**不复现**，只有盯着实时流式才会撞上。
  - 后果：解析跑在 `Task.detached` 里，而 `.task(id:)` 的取消**不会**传给 detached 任务，
    所以每撞一次就永久泄漏一个满核空转的解析任务，`blocks` 同时无限增长——表现为聊天
    卡顿、发热，最终可能被系统杀掉。
  - **修法三层**：① 入口条件改用 trim 后的行（`"1. "` 现在正确渲染成段落，而不是凭空
    消失）；② 循环顶部加 `defer { if i == iterationStart { i += 1 } }` 兜底——任何分支
    忘了推进都会被补上，解析**结构性终止**，不依赖每个分支自觉；③ `parse` 新增
    `isCancelled` 参数（并标 `nonisolated`），视图用 `withTaskCancellationHandler` 把
    `.task` 的取消显式转发进去，文本一变化旧解析立刻收手。
  - 验证：`parse("1. ")` 修前必卡死（跟踪里同一行重复了几百次）、修后立即返回
    `para("1. ")`；对抗语料 **1418 条**（含 200 条真实历史消息）+ **9600 条**专攻分支
    条件（数字开头 + 尾随空白/制表符、CRLF/CR、阿拉伯-印度数字、全角数字、混合标记），
    每条再按 1/8 前缀各渲染 9 轮跑完整管线（解析 → 每块内联），合计 **99,162 次**
    （(1418 + 9600) × 9），全部通过，无卡死无崩溃。

- **聊天渲染路径的下标改为快照枚举**：`ForEach(x.indices, id: \.self)` 配 `x[index]` 是
  SwiftUI 的经典越界形态——流式期间块数会**减少**（围栏一开吞掉后面几块、列表合并），
  下标当 id 时 SwiftUI 可能在缩容的那次更新里拿旧下标去取新数组 → `Index out of range`。
  - Markdown 渲染器 5 处（块、无序列表、有序列表、表头、表体）与输入框附件条 1 处，
    全部改成 `ForEach(Array(x.enumerated()), id: \.offset)`，闭包内只碰快照值。
  - 流式尾部写回由"append 时记下的下标"改为**按 message id 找回**（`flushTail`）：会话
    在流式中途被清空/切换时，旧下标会指向另一条消息（把 token 写进无关消息），数组变短
    后还会越界。

- **Agent 消息渲染崩溃（EXC_BREAKPOINT / SIGTRAP）已修复**（用户报告："看一下智能体最近
  的聊天记录 导致崩溃了"）：`MarkdownRendererView.buildInlineContent` 原来在**同一个**
  `AttributedString` 上按 `link → bareURL → code → bold → italic` 顺序做五次
  `replaceSubrange`，但每一趟的 range 都是按**原文本**匹配出来的，而 `Range(_:in:)` 只做
  偏移映射、并不知道字符串已经被前一趟改短了。偏移一对不上，替换边界就会落在多字节字符
  中间，接着在 `AttributedString.Guts.replaceSubrange` 内部触发
  `CollectionsInternal/BigString+Chunk+UnicodeScalar.swift:137` 断言，进程直接 SIGTRAP
  （崩溃报告 `Desire-2026-09-23-002707.ips`：EXC_BREAKPOINT ← CollectionsInternal ←
  `buildInlineContent`，触发点是列表项里的粗体一趟）。
  - **最小复现**（同一个函数、`-Onone`，且用**应用里逐字一致**的正则验证过）：`[a](b)**粗***斜体*`
    — 链接那趟先把字符串缩短了，粗体、斜体两趟却还拿着旧偏移继续替换。纯 ASCII 的
    `[](u)**a***b*` 不复现，必须有多字节字符参与才会命中 scalars 中间；19 条历史对话的
    373 个内联块（含每块 8 个流式前缀共 2984 次渲染）在**已落盘文本**上也都不复现——
    崩溃发生在流式的中间状态，所以是按崩溃栈定位的根因。
  - **改法**：**先收集片段、再一次性拼接**。按原文本匹配出所有 span（重叠时先占先得：
    链接 > 裸链接 > 行内代码 > 粗体 > 斜体，与旧顺序语义一致），按位置排序后逐段切原文
    拼进结果。全程不再对已经变过长度的 `AttributedString` 使用旧索引，这类失效索引在
    结构上不再可能出现。样式与旧实现完全对齐（链接用强调色 + 下划线、行内代码等宽 +
    底色、粗体/斜体各自字重字型）。

## [v0.3.11] - 2026-09-22

> 调试面板大扩建 + Agent 流式成熟化。DevTools 四页签补全（Console
> REPL 与真对象、Network 长连接与拦截动作、Element DOM 树与 CSS 级联、
> Application 全存储读写）；模型服务重做为一等公民（自定义端点自带
> Key / 模型清单 / 请求头）；流式输出的性能与滚动稳定性收敛（卡死、
> 抖动、无法上滑、"流式不完"全部修复）；思考过程折叠块、媒体下载
> 后台化、AI 识别广告、首击劫持防护、社区过滤列表更新失败三处根因。

### Added

- **Agent 输入框支持 ↑/↓ 翻阅输入历史**（用户需求："按照对话记录下输入记录，可以上下
  切换最近的输入"）：历史**按对话**记录、随会话文件落盘（重启、切回该对话都还在），
  上限 100 条、相邻重复不重复记（连发两次同样的提示只留一条）。
  - 交互：输入框为空时按 ↑ 取最近一条、继续 ↑ 往前翻；↓ 往新翻，翻过最新一条即回到
    空白草稿；**手打任何字就退出翻阅**（此时 ↑/↓ 交还 TextEditor 移动光标，多行编辑
    不受影响）。
  - 记录点在 `sendMessage`（默认记录 = 用户输入）：面板提交、排队发送都覆盖；桥与
    调度等自动化调用显式传 `recordHistory: false`，不把机器人的提示词混进用户历史。
  - 实测：连发三条（其中一条与上一条相同）→ 历史 `["第一条历史测试","第二条历史测试"]`
    （相邻去重生效）；**重启应用后历史仍在**（会话恢复后读回）。
  - 桥：`GET /agent/messages` 新增 `inputHistory`；`POST /agent/send` 新增
    `recordHistory?:bool`（默认 false，回归用）。

- **首次点击劫持防护**（用户反馈："很多视频页面播放按钮第一次点击跳转广告"）：影视站
  常见套路是播放键上盖一层透明层（站外 `<a target="_blank">` 或带 click 处理器的浮层），
  第一次点击不播放、先弹/跳广告。新增 `UserScripts/first-click-guard.js`，随"拦截视频
  广告"开关、**主框架 + 文档开始**注入（必须比页面自己的处理器先注册才拦得住）：
  - **只管页面上的第一次点击**，且只在页面里存在 `<video>` 时生效（普通网页零干预）；
  - 这一击期间临时禁掉 `window.open`（脚本弹窗直接失效，1.2s 后恢复）；
  - 若这一击落在**站外链接**或**覆盖视口 ≥25% 的定位浮层**上：吞掉点击并把该层
    `display: none`，下一次点击自然落到真正的播放控件；**站内链接与播放器控件不受影响**；
  - 拦下的目标经既有的 `videoAdBlocked` 通道上报，提示条显示
    `已拦截 1 个 <域名> 广告（首次点击防护）`（非内置站点直接显示域名，便于定位）。
  - 实测（本地 fixture 三种变体）：① 覆盖播放器的站外锚点 → 首次点击**不开新标签页**
    （tabs 1→1）且该层被隐藏；② 脚本 `window.open` 弹窗 → 首次点击被拦（tabs 2→2）、
    1.3s 后 `window.open` 恢复可用；③ 站内链接首次点击**正常跳转**（无误伤）。
- 新增 1 条三语文案。

- **思考过程可见、可折叠**（用户需求）：推理模型的 `reasoning_content`（DeepSeek / Qwen
  vLLM）以及部分网关的 `reasoning` / `thinking` 增量现在会被接收，收敛到该条消息的
  `reasoning` 字段，在助手气泡上方以**折叠块**展示：
  - 折叠块标题是"思考中…"（带强调色小图标）或"思考过程 + 字数"；**流式思考时自动展开**，
    正文一开始就**自动收起**；用户点过标题之后不再自动切换（手动选择优先）。
  - 思考过程**不与正文混在一起**（正文仍是 Markdown 渲染），也**不会回传给模型**——
    `encodeMessage` 只发 role/content/tool_calls（DeepSeek 等服务回传 reasoning 会直接
    报错）。
  - 只有思考、没有正文时不再算"空回合"警告的普通情形：会明确提示"模型只输出了思考过程、
    没有给出答复"。
  - 子代理（spawnSubagent）的思考也照收（同一条消息里可折叠）。
  - 桥端点 `GET /agent/messages` 的每条消息新增 `reasoning`（截断 600 字符）。
  - 实测（fixture 端点先流 4 段 reasoning_content 再流正文）：会话里 `reasoning` 与
    `content` 分别落库，内容互不混淆。折叠交互请看面板（截图没法验证交互）。
- 新增 4 条三语文案。

- **Agent 的媒体下载不再阻塞对话**（用户实测反馈："下载的时候一直在等待，可以改成后台
  异步吗"）：`downloadMedia` 此前**阻塞整轮**直到导出结束——HLS 视频动辄几分钟，面板上
  就是"一直在等待"。现在它立刻返回任务 id，导出在后台跑：
  - 完成后 ① 往会话追加一条 **system 备注**（面板不渲染 system 消息，但模型下一轮看得
    到，用户也能在历史里看到）② 发一条 **macOS 系统通知**（**首次真正要通知时才请求
    授权**，守 TCC 懒请求约定）。
  - 新增 `listMediaExports` 工具让模型自己查进度；桥端点 `GET /media/exports` /
    `POST /media/exports/cancel`。
  - 实测：20MB 慢速文件（服务端限速约 10s）——**这一轮在 12.3s 结束（模型延迟），此时
    任务仍是 running**；随后状态转 finished（`slow.bin.ts — 1 segment(s), 20.0 MB`），
    会话里出现一条 `Download finished: …` 备注。此前这一轮必须等下载结束才能返回。
- **AI 识别广告并一键屏蔽**（用户需求："通过 AI 识别页面广告并且设置拦截"）：
  - 新脚本 `UserScripts/ad-candidates.js`：纯启发式**只读**扫描，返回带**理由**的候选
    （class/id 关键词、跨域 iframe、广告联盟域名、覆盖层 z-index、标准广告位尺寸、
    "广告/Sponsored" 文案、块内 iframe），按证据条数与面积排序。
  - 新工具 **`findAdCandidates`**（扫描并解释）与 **`blockElements`**（按选择器批量屏蔽：
    写 ElementBlockStore 规则 + **立刻**把隐藏 CSS 注进当前页，以后每次打开该站点自动
    生效；可选 `blockRequests` 一并加网络层拦截）。
  - 内置技能 `clean-page-ads` 固化了流程：先讲给用户听、由用户挑、只屏蔽广告不误伤正文、
    可回滚。
  - 桥端点：`GET /ads/candidates`、`POST /ads/block`、`GET /ads/rules`、
    `POST /ads/rules/clear`（可回滚）。
  - 实测（本地 fixture，故意用**规则拦不住**的形态）：5 个候选——跨域广告 iframe
    （`iframe:ad-host` + `slot-size`）、"Sponsored: Acme Corp" 行（`link:ad-host`）、
    300×250 卡位（`slot-size`）、全屏 cookie 覆盖层（`overlay:z2147483000`）；屏蔽后
    三者 `display: none`，正文标题与段落仍是 `block`（无误伤），规则落库 3 条。
  - **顺带发现**：class 里带 `ad-` 的元素**内置过滤列表已经隐藏**（fixture 里那个
    `.ad-banner` 实测 0×0），所以 AI 这条链路真正的价值在"规则拦不住的"那类广告。

- **Console 的对象是"真对象"了**：此前参数在捕获时就 `JSON.stringify`，于是
  `console.log(document.body)` 只显示 `{}`（元素没有可枚举自有属性），对象也没法
  展开。现在：
  - 参数按**片段**上报：文本照旧，对象给短预览（`Object {a: 1, …}`、`Array(3)`、
    `<h1#title>`、`Error: …`）并登记一个**页面侧句柄**；
  - 点 chip 就地展开一层属性——值是活对象、留在页面里，属性仍是对象时给新句柄可
    继续展开（句柄表 300 条 FIFO，过期显示"句柄已失效"）；
  - DOM 元素单独给一组字段（tagName / id / className / childElementCount /
    textContent / 属性 / 前 10 个子元素各带句柄），因为元素用 `Object.keys` 是空的；
  - **REPL 便捷绑定**：`$0` = 最后检查的元素、`$_` = 上一次的结果、`$(sel)` /
    `$$(sel)` 简写（页面自己有 `$` 就不覆盖）。
  - 实测：`console.log('with object:', {a:1,b:'two',nested:{deep:true},list:[1,2,3]})`
    → 预览 `Object {a: 1, b: "two", nested: {…}, …}`，展开句柄得 4 个属性（嵌套两项
    各带新句柄）；`console.log(document.getElementById('title'))` → `<h1#title>`，
    展开得 tagName/id/textContent/@id；REPL：`$0.tagName`→H1、`1+1`→2、`$_ + 1`→3、
    `$("#title").textContent`→`console fixture`、`$$("div").length`→1。
- **桥端点**：`GET /devtools/console/ref?ref=`（展开一个句柄，一层）；
  `GET /devtools` 的 console 段新增 `objects`（最近消息里的句柄与预览）。新增 2 条
  三语文案。

- **Application 页签补上 IndexedDB / Cache Storage / Service Worker**（新脚本
  `page-storage.js`，都在页面侧列举，一次只取一层/带上限）：
  - **IndexedDB**：`indexedDB.databases()` 列出本站源的库，逐个只读打开（**不带
    版本号**，避免触发 `upgradeneeded`）列出对象存储与条数；行上给
    `库名 · vN`，删除按库（该库所有存储一起删）。
  - **Cache Storage**：按缓存名列出条目（上限 300），行上给缓存名 + 请求 URL；
    单条删除 / 一键清空。
  - **Service Worker**：列出注册（scriptURL / scope / state），单个或全部注销。
  - 实测（本地 fixture 建 1 库 2 存储 3 条、1 缓存 2 条、1 个 SW）：三节分别
    列出 2 / 2 / 1 条；删除后 0 / 0 / 0；注销返回 `{"unregistered":1}`。
- **Cookie 可写**：值可改（行内编辑，走 `WKHTTPCookieStore.setCookie`，所以
  HttpOnly 的也能写——`document.cookie` 那条路写不了），"+"可新增（域默认当前
  页面主机、路径 `/`）。实测桥写 `desire_probe=42` → Cookie 计数 106 → 107。
- **Application 的节选择移到独立一行**：7 个节（新增 3 个）与搜索/动作挤一行放
  不下，现在上一行是节、下一行是搜索 + 全部域 + 新增/重载/清空。
- **桥端点**：`GET /devtools/application` 增加 `indexedDB` / `cacheStorage` /
  `serviceWorkers` 三节的计数与样例；`POST /devtools/application/set` 支持
  `kind:"cookie"`（需 `domain`）；`delete` 支持 `indexedDB`（key = 库名）、
  `cache`（key = `缓存名<TAB>URL`）、`cacheAll`、`serviceWorker`（无 key = 全部）。
  新增 10 条三语文案。

- **Element 页签有了 DOM 树**：此前只有"一次一个元素"的检查器，看不到结构。
  新脚本 `dom-tree.js` 按 **nth-child 链**一次取一层（懒展开，`path` 形如
  `0/2/1`），行上给 `tag#id.class` + 文本预览 + 子元素数；点行就用它的
  nth-child 选择器跑既有采集链（详情区不变），换标签页自动重挂。实测：
  `html` → `head`（4 个子元素）/ `body` → `div.box` → `h1#target`，选择器与
  DOM 一致；失效路径干净报错。
- **命中的 CSS 规则（级联排查）**：`element-inspect.js` 顺带走一遍
  `document.styleSheets`，列出能匹配该元素的选择器与声明（上限 40 条），跨域
  样式表读不到就计数说明（"N 张跨域样式表无法读取"），详情里单列一节。实测
  `#target` → `h1 { letter-spacing: 2px }`（外部样式表）+
  `#target { color: rgb(255, 0, 0) }`（页内 style）。
- **桥端点**：`GET /devtools/tree?path=`（一层树，与面板懒展开同路径）；
  `POST /devtools/inspect` 的返回里加了 `cssPath` / `matchingRules` /
  `crossOriginSheets`。新增 4 条三语文案。

- **Network 页签补上长连接与发起者**：
  - **WebSocket / SSE**：`network-monitor.js` 包装了两个构造函数，连接本身是一条
    请求（状态 101 / 200），每条消息是一帧（`phase:"frame"`，方向 in/out/system，
    每条截断 4KB、每条连接保留 200 帧）。详情里按"消息（N）"列表展示，出站用
    强调色箭头。实测：页面开一条 WS + 一条 SSE → `GET 101 ws://…`（4 in / 1 out，
    最后一帧 `in: bye`）、SSE 3 帧 `in: tick-3`。
  - **发起者（Initiator）**：fetch / XHR / WS / SSE 的调用点（`url:行`）随请求上报，
    详情里单列一行。实测行号与页面里 `new WebSocket(…)` / `fetch(…)` 的行一致。
  - **图片预览**：详情里"Preview Image"按需在页面里 fetch 该资源（带 cookie，
    同源必成、跨域看 CORS，上限 512KB）内联显示；另有 `POST /devtools/preview`
    把同一路径落盘成 PNG（实测 16×16 fixture → 119 字节文件）。
- **网络拦截接进面板**：请求详情的菜单里新增"Block This URL / Block This Host /
  Redirect To…"（行内输入目标，不用模态框）——此前 `InterceptStore` 只有桥能写
  规则。过滤串由 `InterceptRule.exactFilter/hostFilter` 生成（WebKit 的
  `url-filter` 是正则，URL 里的 `.` `?` `*` 必须转义）。实测：加规则后重载，
  该请求变成 `GET 0`（被拦），清空规则后恢复。
- **桥端点**：`POST /devtools/replay`（重放一条已记录请求，与面板 ↻ 同路径）、
  `POST /devtools/preview`；`GET /devtools` 的 network 段新增 `streams`（帧数 /
  出入方向 / 最后一帧 / 发起者），`last` 行带上发起者。
- 新增 12 条三语文案。

- **调试面板 · 应用页签的存储可读写**（不只是看）：
  - **localStorage / sessionStorage 可编辑**：点值或铅笔进编辑（回车提交）、
    单条删除、"新增键"行内新增。写入走页面 JS `setItem`，改完立即重新采集——
    实测桥写 `regress=ok` 后页面 `localStorage.getItem` 立刻读到。
  - **新增"扩展存储"子页签**：按插件分组列出各自的 `chrome.storage.local`
    （就是插件代码里 `browser.storage.local` 看到的那份），可改值 / 新增键 /
    删除 / 清空；0.2.13 的共享桶单列为一组（有数据才显示）。写入的值能解析成
    JSON 就按 JSON 存，插件读回的是对象而不是字符串。
  - 子页签选择移到 store（跨面板重建保持，也便于自动化直接选中某一节）。
- **桥端点**：`POST /devtools/application/set`（写/新增 localStorage、
  sessionStorage、插件扩展存储），`/devtools/application/delete` 增加
  `kind:"extension"`，`GET /devtools/application` 增加 `section` 与 `extensions`
  （每个插件的键名全量，不只是样例）；`POST /devtools/config` 可切 `applicationSection`。
- `GET /panel/snapshot` 在截图前给异步加载留渲染节拍（约 0.7s 上限）——面板里
  localStorage/扩展存储这类 `.task` 异步拉的数据，早先拍出来一律是空态。
- 新增 7 条三语文案。

- **调试面板第四轮补全**：
  - **Element 可编辑**：内联样式与属性行都可点值直接改（回车提交）、单条删除、
    "+" 新增；悬停任一属性/样式行会在页面上给该元素描边。编辑走
    `el.style.setProperty` / `setAttribute`，改完立即重新采集——实测把 `h1`
    的 color 改成红色后，页面的 `getComputedStyle` 立刻是 `rgb(255, 0, 0)`。
  - **Network**：缓存命中徽章（`transferSize === 0` 且已知体积 ⇒ 缓存，来自资源
    计时）、复制菜单里新增"导出日志…"（JSON，含方法/状态/耗时/字节/缓存标记/
    响应头）、详情里可**重放请求**（页面内 `fetch` 重发同样方法/头/体，结果与
    CORS 报错都写进控制台）与"保存响应体到文件"。
  - **Console**：搜索支持**正则**（写错自动退回普通包含匹配）、**导航时清空**
    开关（默认关，保留日志便于对比两次加载）。
  - **桥端点**：`POST /devtools/edit`（改样式/属性，等价于面板里编辑）、
    `POST /devtools/config`（运行期开关）；`GET /devtools` 增加缓存命中计数与
    开关状态。新增 14 条三语文案。

- **调试面板新增 Application 页签**（Chrome 同名页签的核心部分）：
  - **Cookie**：读的是**当前标签页所在的 `WKWebsiteDataStore`**（容器标签、无痕
    标签各看各的），因此 HttpOnly 的 Cookie 也在（`document.cookie` 看不到）——
    实测 YouTube 页 27 条（含 `HSID`/`LOGIN_INFO` 的 HttpOnly/Secure 标记）。
    默认**只列当前站点**（按域名后缀匹配，含父域 Cookie），工具栏有"全部站点"
    开关切到整个数据存储。
  - **本地存储 / 会话存储**：走页面 JS 读 localStorage / sessionStorage，
    带字节数、可搜索、单条复制/删除、一键清空（两步确认，不用模态框）。
  - 行内显示 HttpOnly / Secure / SameSite / 会话 Cookie 标记与所属域+路径，
    复制支持 `name=value` 与 `document.cookie` 两种口径（排查登录态最常用）。
  - 子页签、搜索、刷新、清空按钮与其余页签同一套观感。
- **桥端点**：`GET /devtools/application`（Cookie 与两种 Web 存储的计数与样例）、
  `POST /devtools/application/delete`（`kind` + `key`）。新增 12 条三语文案。

- **调试面板再扩展**（第二轮）：
  - **Network 瀑布条**：Time 列改为"相对起始位置 + 时长"的横条（按当前可见集合
    最早请求对齐，颜色跟随状态码/失败），右侧仍给毫秒数——一眼看出哪个请求拖了
    时间线。
  - **Network 过滤与批量操作**：URL 搜索框、"只看失败"开关、复制全部 URL /
    全部复制为 cURL。
  - **耗时分解**：资源计时的分段（排队 / DNS / 连接 / TLS / 首字节 / 下载）进了
    详情面板，来自 `performance` 的 `PerformanceResourceTiming`；fetch/XHR 钩子用
    墙钟补 ttfb。
  - **响应体 JSON 美化**：body 能解析成 JSON 就按缩进展示（接口排查的常见场景），
    并给"复制"按钮。
  - **Element 盒模型图**：外边距 / 边框 / 内边距 / 内容 的分层示意，数值取计算样式。
  - **Element CSS 路径**：新增到根的完整路径（`html>body>ytd-app>div:nth-child(6)`）
    展示与一键复制（`element-inspect.js` 里按 nth-child 生成）。
  - **控制台折叠重复**：同级别 + 同文本的消息合并成一行（保留首次位置、显示最新
    时间、附 ×N），过滤条上有开关。实测三条相同输入 → 一行 ×3。
  - 新增 18 条三语文案。

- **调试面板功能补全**（不止视觉）：
  - **控制台 REPL**：面板底部输入行，↵ 执行、↑/↓ 翻历史。按输入形态选路径
    （表达式 → 直接求值 / DOM 节点 → 给标记 / 语句 → 当函数体跑），异常文本取
    `WKJavaScriptExceptionMessage`，输入与结果都写进日志（`› …` 前缀）。
    实测：`1+1`→2、`document.querySelectorAll("a").length`→153、
    `document.body`→元素标记、`throw new Error("boom")`→Error: boom、
    `nope.x()`→ReferenceError。
  - **真实子资源抓取**：新用户脚本 `network-monitor.js` = PerformanceObserver
    （覆盖所有子资源，含缓存命中）+ fetch/XHR 钩子（补方法/状态/头/截断 body），
    按 URL 去重、按 jsId 串起 start→complete→body。此前 Network 页签只记录文档
    级导航；现在一次 YouTube 首页 = 65 条请求 / 2.2 MB，含脚本、图片与
    `POST accounts.youtube.com/RotateCookies 200`。
  - Network 页签：新增 **Size 列**、五列全部可点表头排序、过滤条显示
    `条数 · 总传输量`、详情里可"复制为 cURL"。
  - Element 页签：**采集链补上**（见下）、复制选择器 / 复制 HTML / 在页面里闪烁
    定位三个动作、计算样式折叠区（34 项常用属性）。
  - 控制台：长消息可展开/折叠（右键菜单）、导出日志到 `~/Downloads/desire-console-*.log`
    并在访达里选中。
- **桥端点**：`POST /devtools/eval`（走 REPL 路径）、`POST /devtools/inspect`
  （用内置拾取器填 Element 页签，无需真点页面）、`GET /devtools`（三页签计数与
  最近条目）。新增 13 条三语文案。

### Changed

- **Agent 输入框底部那排控件统一观感**（用户反馈"这块 UI 想办法和谐一点"）：此前一行里
  混了四种规格——20pt 胶囊（完全访问/模型）+ 28pt 圆钮（附件/麦克风）+ 三种描边透明度
  + 两种底色，间距也是 4/6 混用。现在统一为：**26pt 同高**、圆形图标钮与胶囊共用
  同一描边（`separatorColor` 0.4 / 0.5pt）与底色（`controlBackground` 0.6）、相邻
  间距一律 6pt；发送按钮保持强调色实心（主操作），禁用态回落到同一底色。
  另外**模型名不再被强调色染色**（`.tint(.secondary)`）——用户强调色是红/粉时，模型名
  看着像报错。
- 输入框内文字**上边距加大**（用户反馈"文字顶在边框上"）：编辑区改为上 8 / 下 6，
  占位文字同步对齐。

- **聊天内容的宽度上限统一并调大**（用户实测反馈）：消息列此前单独限 760pt、
  输入框与按钮行却通栏，面板拖宽后是"上面一列窄、下面铺满"的错位感。现在
  **消息、快捷按钮行、重新生成、提问卡、审批条、排队条、输入框统一 960pt 上限并
  居中**（头部与状态条保持通栏）。改宽度只改 `AgentPanel.contentMaxWidth` 一处。

- **Agent 的模型配置重做成"模型服务"（一等公民）**：此前只有 4 个写死的预设
  （OpenAI / DeepSeek / 智谱 / OpenCode Go），自定义端点只能去蹭某个预设的
  Keychain 条目——`cloudProviderID` 决定用哪把 Key，而它只能由预设写入；"已保存
  配置"又只存 name/url/model，换一个网关就得重填。现在：
  - **每个服务是一条档案**：名字、端点、模型、模型清单、额外请求头、**自己的
    API Key**。内置 4 个降级为不可删的内置档案（可改、可复制），自定义服务可增删改。
  - 设置页的 Cloud 区改成服务列表（名字 + 主机·模型 + Key 状态 + 选中态），行内
    编辑器能改名字/端点/模型/Key、增删**模型清单**（可一键从 `/models` 拉取）、
    增删**额外请求头**，并能就地测试连接。
  - 运行时按档案装配请求：端点/模型/Key 都取自当前服务，**额外请求头会真的发出去**
    （`Authorization` / `Content-Type` 不允许被覆盖）。输入栏的模型菜单列的是当前
    服务的模型，并能直接切换服务。
  - **迁移透明**：老的 `aiCloudProviderID` / `aiEndpoint` / `aiModel` 与
    `savedEndpoints` 自动变成档案（各带原来那把 Key），单键 `ai-api-key` 迁进内置
    OpenAI 档案——升级后不用重新输入。
  - **端到端实测**（用一个假的 OpenAI 兼容端点回显收到的头）：新建自定义服务
    `{name:"Local Fake", endpoint:"http://127.0.0.1:8880/v1/chat/completions",
    model:"fake-1", key:"sk-probe-42", headers:{"X-Tenant":"acme"}}` → 激活 →
    `POST /agent/send` → 模型回复 `auth=Bearer sk-probe-42; tenant=acme;
    model=fake-1`：自定义 Key 与自定义请求头确实到了服务端。内置档案删除被拒绝，
    更新保留模型清单与请求头。
- **桥端点**：`GET /ai/profiles`、`POST /ai/profiles`（新建/更新，可带 key /
  models / headers）、`POST /ai/profiles/activate`、`POST /ai/profiles/delete`。
- 新增 15 条三语文案；`SavedAIEndpoint` 与 `cloudProviderID` 退役（只用于迁移）。

- **调试面板（Console / Network / Element）视觉重做**（与下载面板同一套令牌）：
  - 头部改成真正的标签条：图标 + 中文名 + 计数（>0 才显示，错误/失败红字），
    选中态是强调色底 + 强调色文字；"清除/关闭"换成统一的 `HoverIcon`。
    面板名此前直接用了英文枚举 rawValue（"Console/Network/Element"），现已进
    字符串目录（三语）。
  - 过滤条：级别/类型改用自绘图标分段控件（与下载面板同款、选中跟随强调色），
    搜索框统一 26pt / 圆角 6；总数等宽数字右对齐。
  - Console 行：等宽消息 + 等宽时间戳 + 来源 URL 三级层次；错误/警告保留极淡
    底色，分隔线内缩到文字；hover 显示复制图标（整行点按复制保留），URL 截断
    从中间改成尾部（窄面板下至少保住域名，旧写法只剩 "https"）。
  - Network：沿用原生 Table，只统一单元格观感——方法名从"白字实底"改为
    "彩字淡底"药丸、状态/时间等宽；详情区从裸 `GroupBox` 换成面板自己的小节
    标题（请求头/请求体/响应头/响应体，三语），并给 URL 加复制按钮。
  - Element：分组同样换成小节样式（消息/属性/CSS/盒模型），空态给出图标 +
    说明 + "选择元素"引导；面板宽度下限提到 380（四列表格低于此会把 URL 挤成
    一条缝；宽度仍由 HSplitView 协商）。
  - 新增 18 条三语文案。
- **调试面板接入自动化桥**（此前只能点菜单）：`BrowserCommand.toggleDevTools`
  可由 `POST /command` 触发；`POST /panel {"name":"devtools","tab":"network"}`
  切页签并显示面板；`GET /panel/snapshot?name=devtools&tab=…` 进程内渲染该
  页签（面板在主窗分栏里，不是 popover）。
- 修 `AppAccent.current` 的初值：`Settings.init` 里读取设置不触发 `didSet`，
  于是插件窗与截图工具条（读该镜像）在用户改过强调色之前一直用默认蓝。

- **下载面板视觉重做**（美学轮，功能与 store API 未动）：
  - 排版三级：文件名 12.5 medium/primary → 元信息 11 `monospacedDigit`/secondary
    → 分组标题 10 semibold/secondary；数字全部等宽，进度百分比不再左右跳动。
  - 状态摘要从两枚饱和胶囊（蓝/橙，比标题还抢眼）换成"小圆点 + 静文字"；
    吸顶分组条改用 `.ultraThinMaterial`（旧版实心色块在亮色内容上像一块灰板）。
  - 进度条自绘 4pt 胶囊：跟随强调色（暂停橙色），完成度用 `.easeOut(0.25)` 补间；
    总大小未知时滑动一段表示进行中，不再显示假百分比。速度改用主文字色——
    数据靠对比度区分，强调色留给进度条（粉/红系强调色下速度文字原本像告警）。
  - 行分隔线内缩对齐文字（Finder 列表观感）；归档类型 `.brown` → `.teal`
    （下载历史以压缩包为主，棕色在深色下整体发灰）。
  - 失败行降噪：错误一行 + tooltip，`重试` 改为常驻中性胶囊（旧版藏在 hover 里
    且与错误红抢注意力）；hover 时仍在行尾显示 暂停/取消/打开 等操作。
  - 空状态：`EmptyState` + 说明文案 + "打开下载文件夹"胶囊按钮（三语文案已入
    字符串目录：新增 "Files you download show up here." 及三个分组方式 tooltip）。
  验证（实机，强调色=用户设置的 pink）：进行中/已暂停/已完成/失败四种行态、
  hover 态（底色 + 行尾操作）、两组日期分组与吸顶条、搜索行、分组切换选中态
  逐项截图核对。

- **视频广告拦截规则改为热插拔**（不再需要重新构建/发版才能改规则）：
  规则解析顺序 **本地覆盖 > 远程规则包 > 内置**，全部由新增的
  `VideoAdRulesStore` 统一解析，`VideoAdBlocker` 在注入时（每个新 webview）
  才取规则。
  - 本地覆盖：`~/Library/Application Support/Desire/VideoAdRules/<site>.css|.js`
    （site ∈ youtube / bilibili / tencent / iqiyi / youku / mgtv / tiktok /
    twitter），改完在 设置 ▸ 通用 ▸ 媒体 ▸ 广告拦截规则 点“重新加载”。
  - 远程包：`…/VideoAdRules/remote/source.txt` 写一行 `rules.json` 的 URL，
    格式 `{"version":"…","sites":{"youtube":{"css":"…","js":"…"}}}`，缓存于
    `remote/rules.json`，启动时若超过 24h 自动拉取。**远程 CSS 始终生效；
    远程 JS 默认不生效**——它会在页面上下文执行，必须在设置里显式打开
    “信任远程规则脚本”。没有配置源时缓存的包不参与解析（删源即失效）。
  - 注入改为**代数化**（`data-gen` / `window.__desireRulesGen`）：user script
    是 webview 创建时定格的，所以导航时（`didCommit` 换 CSS、`didFinish` 重投
    站点 JS）按当前代数补投，规则改动后**刷新页面即可生效，不必重开标签页**。
  - 新增设置行（规则状态 / 重新加载 / 打开规则目录 / 信任远程脚本）与桥端点
    `GET /rules`、`POST /rules/refresh`（可选 `{"trustRemoteJS":true|false}`）。
  - 已验证（Debug 构建 + 本地 http 规则包）：本地覆盖替换内置且压过远程、
    远程 CSS 生效、信任关时远程 JS 不跑/打开后跑、删源后缓存包失效、恢复内置
    后首页 33 格全部有内容且 0 空壳 0 可见广告位。

- 原生窗口全屏（⌃⌘F）收起浏览器 chrome（标签栏/工具栏/进度条/书签栏），
  内容铺满整屏，与 Safari/Chrome 全屏一致。
- 新增自动化端点 `GET /diag/geometry`（webview 与各窗口的 frame / styleMask /
  全屏状态 / 所在屏幕 / 子视图树），用于全屏与面板类几何问题的无截图排查。

### Fixed

- **`Error: HTTP 200: System message must be at the beginning.`**（用户实测）：上一轮给
  "下载/导出完成"加的**会话备注是 `system` 角色**，它就留在对话中间——而 OpenAI 兼容
  服务**要求 system 只能出现在开头**，于是下一轮请求被拒（amd 网关直接在流里回
  `System message must be at the beginning.`；这个错误能看见，也正是上一轮"流内错误
  不再被吞"的功劳，否则又是静默失败）。现在 `buildRequestMessages` 把会话里的 system
  备注**从消息流里摘出来**、并入开头那条组合 system 提示（`## Session notes` 一节）：
  请求里 system 仍只有开头一条，备注内容照旧送达模型。
  - 实测（fixture 端点按 OpenAI 规则校验并回显）：`sysCount=1; sysAt=[0];
    notesInSystem=True` —— 带备注的会话能正常对话，且备注确实在开头那条 system 里。
  - 桥端点：`POST /agent/note {"text":"…"}`（复现/回归用）。

- **思考时聊天列表上下抖动**（用户反馈）：两个来源叠加，都改掉：
  - **滚动锚点改回固定 `.top`**：我上一版把它做成"跟随时 `.bottom` / 不跟随时
    `.top`"，但流式期间内容每 80ms 长一截，判定会在两者之间**反复切换**，而每次切换
    都是一次跳动。现在锚点固定（内容增长绝不移动视口），跟随只靠显式 `scrollTo`
    （贴着底部时才触发）。另外"贴底"判定加了**迟滞**（进 60pt 算贴上、离 160pt 才
    算脱离），避免单一阈值在流式时来回翻转。
  - **流式中的思考块改成固定高度 + 内部滚动**：展开的思考块每来一段文字都会推着整条
    会话重新排版，叠上自动跟随就是"抖得厉害"。现在思考流式期间该块固定 150pt 高、
    内部自己滚到底；思考结束恢复整段展示（不再有内部滚动条）。
  - 回归：思考流仍然正确落库（reasoning 与 content 分开），列表两次刷新后再次成功。

- **社区过滤列表（EasyList / EasyList China）一直更新失败**（用户反馈"过滤列表更新失败"）：
  表面症状是面板那句"Compilation failed"，真因有三处，全部是**转换器产出的内容被
  WebKit 拒绝**（源站、网络都正常——`curl` 拿到的是标准 ABP 文本）：
  - **`resource-type` 用了 WebKit 不认识的字符串**：`stylesheet` 被映射成 `style`
    （WebKit 只认 `style-sheet`），另外 `object`/`other`/`websocket` 也无对应类型。
    报错是 `Invalid string in the trigger flags array`（EasyList 全量因此失败）。
    现在改成 `style-sheet`，无对应类型的规则**整条丢弃**（宁可少拦，不要把类型限制
    去掉变成误拦）。
  - **一个 trigger 里同时给了 `if-domain` 与 `unless-domain`**：WebKit 规定四个域条件
    （if-domain / unless-domain / if-top-url / unless-top-url）**只能有一个**，而
    `domain=a|~b` 这类规则两个都产出了（隐藏规则与网络规则都有这个问题）。报错是
    `A trigger cannot have more than one condition`。现在这类规则直接丢掉。
  - **生成的 `url-filter` 里含组内 `$`**：ABP 的 `^` 分隔符被译成 `(?:[/?#]|$)`，而
    **WebKit 的正则引擎不接受组内的 `$`**（实测：`example\.com$` 可以，
    `example\.com(/|$)` 报 `Invalid or unsupported regular expression`）。这条最致命
    ——几乎所有 `||host^` 规则都命中，EasyList 全量因此过不了。现在 `^` 只译成
    `[/?#]`（浏览器请求的 URL 一定带路径，实际不丢覆盖面，也仍能挡住
    `example.com.evil.com` 这类误匹配）。
- **编译失败不再整份列表作废（自愈）**：新增二分剔除——编译失败时逐层把列表劈半，
  能编译的留下、不能的继续二分，最后把少数不支持的规则丢掉并用剩下的重新编译
  （日志里写明丢了哪些、丢了多少）。实测：EasyList **一次编译通过、零丢弃**（60000 条
  封顶），EasyList China 仅丢 53 条（`{5,}` 这类正则规则与 `#?#` 扩展隐藏写法）。
- **桥端点**：`GET /filters`（各列表开关/更新时间/规则数/失败原因）、
  `POST /filters/refresh {"id"?, "force"?}`、`POST /filters/probe {"abp" | "regexes"}`
  ——后者把若干条规则真的交给 WebKit 编译并回报逐条错误，是定位"哪条规则让整份列表
  失败"的探针（本次三处根因就是靠它隔离出来的）。
- 顺带：编译错误日志此前只打 `localizedDescription`（只剩"WKErrorDomain 错误 6"），
  现在记完整 `domain/code/userInfo`——真实原因（哪条规则、什么语法）都在 `NSHelpAnchor` 里。

- **"经过几次工具失败后再发消息没有回复"**（用户实测，附真实会话记录）：会话记录显示
  `executeJS` 报"返回结果的类型不受支持" → 模型改用 `runCommand` 执行 `definitely-not-a-command` → **超时 120s** → 之后用户发的三条消息（"超时了"/"hello"/"没回复；"）**一条都没有
  回复**。日志证实请求发出去了、HTTP 200，但**模型那一侧没有返回内容**——而空回合此前是
  **静默 return**：不写任何消息、不报错，用户只能看到"发完了没反应"。三处一起修：
  - **空回合必须可见**：模型没有产出任何内容时，往会话里写一条说明原因的警告（"模型没有
    返回任何内容……通常是上下文过长或服务端异常，可 /new 开新对话或换模型/服务"），并把
    这轮标记为失败。**"什么都没发生"不再是可能的结局。**
  - **流内错误不再被吞**：OpenAI 兼容服务常把错误塞在流里（`data: {"error":{…}}`）而不是
    用非 200 状态码（实测该网关正是如此）。此前这种负载没有 `choices`，被静默跳过 → 空回合；
    现在解析并抛出，面板上直接显示 `Error: HTTP 200: context length exceeded …`。
  - **`executeJS` 不再因"结果类型不可序列化"给一句看不懂的错**：DOM 节点/NodeList/Promise/
    循环引用都会走新的字符串化包装器（元素给 `outerHTML`、列表给 `[N items] <input>, …`、
    对象走 JSON、循环引用退 String）。这是整条故障链的**源头**——模型当初就是因为这句错
    才退而去跑命令。

- **快捷按钮行"悬在面板中间"**（用户实测："总结那一排按钮位置很奇怪，应该固定放置在
  输入框上面"）：两个布局原因叠加——① 消息列表的弹性尺寸挂在了 `ScrollViewReader`
  **里面**的 ScrollView 上，而 VStack 的直接子视图是 reader 本身，于是剩余空间漏给了
  下面那条横向 ScrollView（快捷按钮行）；② 横向 ScrollView 在垂直方向同样贪心，拿到
  空间后就撑成一大块空白。现在弹性尺寸挂到 reader 上、按钮行固定 24pt。实测（进程内
  截图对比）：消息列表撑满、按钮行贴住输入框正上方。
  （踩到的坑：给那条横向 ScrollView 加 `fixedSize(vertical:)` 会把内容算成 0 高——
  整排按钮直接消失；必须用固定高度。）
- **流式时无法上滑看历史**（用户实测反馈："滚动消息卡顿、老是看不到消息、无法上滑"）：
  `ScrollView` 无条件挂了 `.defaultScrollAnchor(.bottom)`，于是流式期间**每次内容长高
  都把视口拽回底部**，用户上滑会被一直打断。现在锚点跟随"是否贴着底部"：跟着尾巴时
  锚底部（自动跟随），一旦上滑就锚顶部（新内容追加在下方、视口不动），并保留右下角
  "回到最新" 的按钮。
- **正文渲染完了还显示"流式中"**（用户实测反馈）：`processLoop` 在答案流完之后**还要
  await 两个额外的模型调用**（生成标题、记忆整理：L1 事实 + L2 摘要），而 `isProcessing`
  直到整个函数结束才置 false——正文早已完整，面板却一直显示流式、输入区一直处于"忙碌"。
  现在**先把忙碌交还界面再做收尾**（收尾仍在同一 task 里串行跑，不与下一轮抢状态）。
  用真实服务实测：正文最后一次增长与 `busy=false` 出现在同一时刻（此前会拖后数秒）。
- **Agent 流式输出时界面卡死**（用户实测反馈：日志里成片的
  `RemoteLayerTreeDisplayLinkClient … pending main thread dispatch stuck for 0.5s`）。
  三个主线程热点，前两个在 Markdown 渲染器里：
  - **块解析曾在主线程**（`.task(id: text)`）：流式时文本每 ~80ms 变一次，等于每隔
    80ms 把越来越长的全文重解析一遍。现在放到后台任务解析，文本变化取消上一个任务
    （中间态天然合并）。
  - **内联渲染每次重绘都对所有块重跑**（每块 5 条正则 + 重建 AttributedString）。
    现在按源文本缓存（上限 500 条），只有新出现的块才付这份成本。
  - **超长回答在流式期间退化成纯文本渲染**（块数 > 120）：块渲染每次刷新要重建上千个
    子视图（标题/段落/列表/表格/代码块），测出偶发 0.5s 主线程卡顿；流一结束立刻恢复
    Markdown。普通长短的回答（20~40 块）不受影响。
  - 实测（40KB 回答流式、聊天面板打开，用桥 `/state` 往返延迟当主线程响应性探针）：
    修复前 **中位 0.242s / p90 0.576s / 最大 1.131s**（45 次 >0.3s、22 次 >0.5s）；
    修复后 **中位 0.004s / p90 0.02s / 最大 0.071s**（0 次 >0.3s），卡顿日志 0 条。
- **模型服务的"模型"改成下拉选**（用户实测反馈）：重做模型服务时把 Model 那行写成
  了纯文本输入，把原来的下拉弄丢了。现在编辑器里是**下拉菜单**（候选 = 该服务的
  模型清单 + 从 `/models` 拉到的 + 当前值，去重后列出，当前项打勾），下面保留一行
  "或手动输入模型名"兜底：回车（或点"加入清单"）就把它记进该服务的清单，下次即可
  在下拉里选。清单本身仍可在编辑器里增删，也可一键从 `/models` 拉取。
- **桥端点**：`POST /agent/cancel`（停掉正在跑的一轮，等价于面板里的 Esc/Stop；压测长回答时先用它收尾），`POST /ai/models/fetch {"id"?:uuid}`——用与界面同一个
  `ModelListFetcher` 拉取并并进该服务（实测：新建的无清单服务 → 拉取 →
  `modelList: ["fake-1","fake-2","fake-3"]`）。
- **聊天窗口里切换模型"不起作用"**（用户实测反馈）：菜单里的模型/服务按钮点了之后
  数据其实改了（下一轮请求立刻生效），但**界面不重绘**——`AgentModelMenu` 只观察
  `AgentSessionStore`，而模型/服务/providerKind 都存在 `AgentPreferenceStore` 上，
  会话 store 不转发它的 `objectWillChange`，于是标签与勾选停在旧值，看上去就是
  "切不动"。现在菜单直接观察偏好 store。同时把**当前模型**放到候选列表首位：此前
  自定义服务没有模型清单时，正在用的模型可能根本不在列表里，"切回来"无从下手。
  线级实测（假端点回显收到的模型名）：`POST /ai/model {"model":"fake-2"}`（与菜单
  同一条 setter）→ 下一轮请求里模型收到 `model=fake-2`。
- **桥端点**：`POST /ai/model {"model":"…"}`——切当前模型，与输入栏菜单同一路径，
  便于回归。

- **重放请求（Network 详情的 ↻）此前必然抛语法错**：`callAsyncJavaScript` 把
  `arguments:` 字典的**键当作包装函数的形参名**，而脚本里又写了
  `const url = arguments[0]` → `SyntaxError: Cannot declare a const variable
  twice: 'url'`（异常文本经 `WKJavaScriptExceptionMessage` 原样返回）。改成直接
  使用命名形参。实测重放 `http://127.0.0.1:8879/api/data` → 控制台打出
  `{"status":200,"ms":4,"bytes":32,…}`。
- **调试面板的日志不再跨标签页混成一条流**：Console / Network 的数据源是 app 级
  共享 store（每个 webview 都往同一个实例发消息），此前没有标签页维度。现在每条
  记录带上来源标签页（`tabID`），过滤条多了**标签页作用域**菜单（默认"当前
  标签页"，可切"全部标签页"或某个具体标签页——含已关闭的，它留下的日志还在）；
  徽章计数与"清除"按钮都跟着作用域走（作用域是单个标签页时只清它的），导航时的
  "清空控制台"也只清正在导航的那个标签页。`GET /devtools` 的计数同样是作用域内
  的（另附 `totals` 对照），`POST /devtools/config {"tabScope":"current|all|<tab uuid>"}`
  可脚本化切换。实测：两页各打日志 → 当前标签页 3 条 / 另一标签页 1 条 / 全部 4 条。
- **控制台的"来源"此前显示成 "https"**：`console-intercept.js` 按**第一个**冒号
  切 stack 里的 URL（本意是去掉尾部的 `:行:列`），于是 https 页面的来源全部退化
  成协议名。改成按最后两个冒号拆，来源恢复为完整 URL + 行号（实测
  `http://127.0.0.1:8878/index.html:6`）。
- **全屏浏览时标签栏不再消失**（用户现场指令）：原先只用一个 `isFullScreen`
  把「原生窗口全屏（⌃⌘F）」和「站点视频/元素全屏」混为一谈，于是 ⌃⌘F 之后
  标签栏、工具栏、进度条全被收掉——全屏浏览没法切标签。现在按**窗口身份**区分
  两者（`NSWindow.didEnter/ExitFullScreenNotification` 的 object 是不是宿主
  窗口）：窗口全屏保持 chrome 可见，只有 WebKit 自建的整屏窗口（视频/元素
  全屏）才收 chrome。实测四种走法：窗口全屏（有标签栏）→ 其中进视频全屏
  （画面整屏）→ 退视频全屏（标签栏回来，仍在窗口全屏）→ 退窗口全屏（恢复原状）。

- **插件存储命名空间其实没生效**（本轮的根因）：`webext-api.js` 的 RPC 只发了
  `{id, ns, fn, args}`，没带插件身份，宿主侧的 `ext` 永远是 nil——于是**所有插件
  的 `chrome.storage.local` 都写进同一个共享桶**（0.3.3 声称的按插件隔离只做了
  宿主一半）。现在 RPC 带上调用时刻的 `window.__desireExtID`，每个插件读写自己的
  桶；0.2.13 的共享桶数据仍在，面板里单列为"共享存储（旧版）"，不会被藏起来。
- **调试面板读 Cookie 崩溃**（SIGABRT，2026-09-20 23:01 崩溃报告）：
  `sameSiteLabel` 用 KVC 猜 `_sameSitePolicy` 私有键，`value(forKey:)` 抛
  `NSUnknownKeyException` 直接把进程 abort。改用公开 API
  `HTTPCookie.sameSitePolicy`（macOS 10.15+，别再退回 KVC）；没显式声明 SameSite
  的 Cookie 不再挂 "None" 徽章（只认显式的 Lax/Strict/None）。

- **Element 页签从来没被填过**（实测发现）：`onInspectedElement` 这条回调只接了
  线、从无调用点，采集 JS 只存在于 `ElementInspector.swift` 的 `#Preview` 里
  （该文件仅被自己的预览引用）。现在补上 `UserScripts/element-inspect.js`
  （返回 `InspectedElement` 形状的 JSON）与 `DevToolsStore.inspectElement(selector:in:)`。
- **元素拾取器被 AI 分支劫持**：拾取器只有一条消息通道，原生侧却无条件优先
  `onAIElementPicked`（该回调常驻非空），于是 Element 页签填不上、**元素屏蔽的
  "Block this element?" 弹窗也永远弹不出来**。改为由"谁启动拾取"声明
  `BrowserState.elementPickIntent`（block / devTools / ai），原生侧按意图分发。

- **强调色不生效于标签栏等自绘 chrome**（用户报"主题颜色 tab 栏好像没应用"）：
  根因是这些视图用的是 `Color.accentColor` —— 实测它既不跟随 macOS 系统强调色
  也不跟随应用设置（`.tint(purple)` 下仍返回 SwiftUI 默认蓝 #009DFF），只跟随
  `.tint` 的只有系统控件，所以自绘的胶囊/描边/图标一直是默认蓝。已改为
  `.tint` 系 ShapeStyle（TabBar 的选中胶囊/静音图标/加载点/切换器、Sidebar
  选中态、标签概览瓦片描边），并把强调色作为参数传进标签概览的占位渐变
  （`LinearGradient` 只吃 `Color`，没有 ShapeStyle 版本）。设置窗口是独立
  scene，`ContentView` 的 `.tint` 覆盖不到，已在 `SettingsView` 根视图补
  `.tint(settings.accentColor.color)`，窗口内的选中态/胶囊按钮一并跟随。
  量化验证（2560x1440 @2x，强调色设为 purple）：修复前标签栏区域紫像素 55 /
  蓝像素 390 → 修复后紫 279 / 蓝 1。
  随后做了 app-wide 扫除（用户确认）：**40 个文件、148 处** `Color.accentColor`
  全部改为跟随应用强调色——能用 ShapeStyle 的地方写 `.tint`，需要 `Color` 值的
  地方（渐变数组、`Color` 返回值、与 `Color.clear` 混用的三目）读新的环境值
  `\.appAccent`（`Views/Components/AppAccent.swift`）；自由函数/非 View 类型里
  无法读环境值的一律退化为 `.tint` 系样式。每个独立窗口根视图各自挂一次
  `appAccent(_:)`（设置窗、Agent 浮窗走参数；插件窗与截图工具条读
  `AppAccent.current` 镜像，由 `Settings.accentColor.didSet` 维护）。
  实测（purple）：下载面板快照 紫 531 / 蓝 0；设置窗选中态与 Picker 值均为紫；
  主窗（标签栏/工具栏）紫 444（蓝 194 为网页内容本身）。未实测：标签概览
  （需 ≥2 个标签）、Agent 浮窗、截图工具条。

- **视频广告拦截在列表页失败 + 误删正常视频**（YouTube 列表页"赞助商广告太多"
  的真因）：
  1) 它的开关值一直是 `false`——来自 4d67f1e 之前"首次启动把未设置的
     UserDefaults bool 读成 false 并写回"的 bug，而且这个功能在设置里
     **根本没有开关行**，所以用户既看不到也无从打开。现补上设置行
     （设置 ▸ 通用 ▸ 媒体 ▸ 拦截视频广告），并加 `videoAdBlockerUserSet`
     显式选择标记：没有标记的旧安装一律按默认 ON 处理，旧 false 被覆盖。
  2) 列表页规则会误删正常视频：`ytd-badge-supported-renderer`（通用徽章
     容器，承载 4K/CC/LIVE/新闻角标）被当作广告信号，且对整张卡片文本做
     `'ad'` 子串匹配。实测首页 60 张卡里误删 2 张新闻视频（"ME grijpt in
     op Malieveld"）与 1 张标题含 'ad' 的视频——这正是用户关掉整个拦截的
     原因。现改为**整段标签精确匹配**（`Ad` / `赞助商广告` / `Sponsored`，
     支持「Ad · 30 秒」式组合）＋只认 `.badge-style-type-ad`，并停止用
     CSS 隐藏全部徽章。哔哩哔哩的同类子串规则一并收紧。
  3) 广告 renderer 的外层网格格子必须一起删：`ytd-rich-item-renderer` 的高度
     由网格 CSS 决定、内部 renderer 被隐藏时不会塌陷，只删内部 renderer 会在
     页面上留下等高空壳——实测首页留下 4 个 700x494 的空框，即用户报的
     "赞助商广告变成黑框"。现改为命中列表页广告 renderer 时 `closest()` 到
     外层格子（section 级广告同理）一起删除，CSS 侧同步用
     `ytd-rich-item-renderer:has(ytd-ad-slot-renderer)` 等规则让空框不出现。
  4) 实测（Debug 构建）：首页连测两轮空壳数 = 0、页面无可见广告位，60/33 张
     内容卡片全部带缩略图与标题；搜索结果页 23/23 张卡片有内容、无可见广告；
     之前被误删的新闻与 LADYBOY 视频保留、36 个徽章恢复可见、Adobe/HBO Max
     等赞助卡片消失。视频内广告（快进/跳过按钮逻辑）未改动。
- **视频全屏（黑边 / 崩溃）修复**——三轮返工的真正根因有两条：
  1) 注入的 `fullscreen-shim.js` 覆盖了 `Element.prototype.requestFullscreen`，
     原生全屏管线从此不再运行，元素只能被 CSS 钉在 webview 视口里，于是
     "全屏"只有网页区域大小、四周黑边。最小宿主对照实验证实原生 element
     fullscreen 在本机完全正常（`WebCoreFullScreenWindow` + 视口 2560x1440）；
     shim 文件与注册行已删除，`isElementFullscreenEnabled` 恢复开启。
  2) 即使原生全屏跑起来，全屏视频仍只有 2314x1302：`WebView`
     （NSViewRepresentable）直接返回 webview，SwiftUI 在 WebKit 把它搬进
     全屏窗口后仍每轮布局重设其 frame（实测 1262 → 1440 → 1262 → 0×0），
     页面被锁在过期视口甚至渲染成 0×0。新增 `WebViewContainer`：SwiftUI 只
     管容器，webview 以 autoresizing mask 跟随，全屏期间应用侧不再触碰
     WebKit 的几何。
- **全屏崩溃**：WebKit 的 Live Text（图像分析）会为视频帧装入
  `VKCImageAnalysisOverlayView`，该浮层在布局过渡中以 0×0 bounds 算出 NaN
  contentsRect，触发 AppKit 几何断言（`EXC_BREAKPOINT _NSViewValidateGeometry`
  ← `VKCImageAnalysisBaseView.updateCurrentDisplayedViewContentsRect`）直接
  杀进程。已用 `systemTextExtractionEnabled = false` 关闭（Desire 没有 Live
  Text UI），同时消掉 `checkRichAnalysisAvailability XPC failed` 噪音。
## [v0.3.10] - 2026-09-20

> 分栏拖拽终局：HSplitView 原生分栏。v0.3.9 链路（系统 `.inspector`
> 六轮实验）经用户实测否定后整体回退、从未发布，版本号跳过。

### Changed

- **分栏拖拽重写**：分屏右栏 / 媒体查询检查器 / Agent / DevTools
  四个尾侧面板全部改为 HSplitView 原生子视图，分隔条与拖拽由
  SwiftUI 提供，视图层零拖拽代码。历轮自研机制（冻结状态机、快照
  层、等值门控、DragHookDivider，约 300 行）全部删除；面板宽度只经
  minWidth/idealWidth/maxWidth 协商，内部固定宽度禁令保留。
- WKWebView 恢复默认不透明：0.3.9 用 KVC 关闭 drawsBackground 试图
  消 resize 过场闪，实测反而加剧（透明内容无法旧帧拉伸），撤销。
- MARKETING_VERSION 自本项目首次对齐发布序列（此前恒为 1.0）；
  build 号 = git 提交数。

### Fixed

- favicon 直连候选改用页面原始 origin（此前 `http://127.0.0.1:8877`
  被退化成 `https://127.0.0.1` ——丢端口、强改 https，甚至生成
  `https://www.127.0.0.1`）；IP/localhost 不再生成 www 变体。
- 过滤列表编译失败不再吞错：两级编译失败均记录错误详情与 JSON
  大小；新增"下载到 HTML 页"前置校验（代理劫持场景报真实原因）。
- CHANGELOG 0.3.1–0.3.7 各版本的重复空壳标题（7 处）。

## [v0.3.8] - 2026-09-20

> 分发成熟化：应用内自更新、首启动引导、崩溃回收。

### Added

- **应用内自更新**（无 Sparkle 依赖）：更新横幅新增 "Update &
  Relaunch"——下载 Release 的 macOS zip 资产 → **SHA256 校验**
  （对照 SHASUMS256.txt，不匹配即拒绝）→ ditto 解包 → 原子替换
  /Applications/Desire.app → 自动重启。仅对装在 /Applications 的
  正式包开放；仓库私有时资产 404 会干净报错。
- **崩溃回收**：启动哨兵（启动置位/干净退出清除）检测异常终止；
  崩溃后 index 是上次干净退出的（过期），改按**文件 mtime** 取最新
  session 文件恢复（15s 定时器崩溃前一直在写），toast 提示"异常
  退出后已恢复"。
- **首启动引导**：三步窗口（欢迎定位 / 默认浏览器设置 / Agent
  配置入口），desire.onboardingDone 门控，自动化模式不打扰。

### Verified

- E2E：开 5 个特征标签 → 等 16s 落盘 → kill -9 → 重启恢复全部 5
  标签（mtime 路径而非过期 index）。自更新流程的下载/校验/替换需
  公开 Release 才能自动化，校验逻辑本地构造 SHASUMS 验证过解析。

## [v0.3.7] - 2026-09-20

> 阅读与研究模式：阅读器可调样式 + 页面批注 v1。

### Added

- **阅读器设置**：字号步进（14–26）、三级行距、四主题（跟随系统/
  浅色/羊皮纸/深色），UserDefaults 持久化。
- **页面批注 v1**：
  - 划选文本 → SelectionAIBar 尾部四色点（黄/绿/蓝/粉）→ 包裹
    `<mark>` 高亮（跨元素选区 extract 兜底）。
  - 按页持久化（URL 归一化哈希为桶键；锚定用**文本**而非 XPath，
    动态页面可靠）；页面加载时自动按文本重新包裹（已包裹处跳过）。
  - Agent 工具 `getPageHighlights`（只读级）："总结我在这页标了什么"
    直达。桥 `GET /annotations?index=N`。
  - 同页同文本重复划选 = 改色不追加。

### Known Limitations

- 笔记侧栏列表与 Markdown 导出留 v2；高亮恢复按文本首次出现锚定，
  同文本多次出现时可能包错位置；翻译对照留 v2。

### Verified

- E2E：选区包裹（返回文本 + mark 入 DOM）→ restore 按"Sign in"
  文本锚定重包 1/1 → collect 接口在位；持久化链路（SelectionAIBar →
  store → DiskStore）编译接线，UI 交互待用户验收。

## [v0.3.6] - 2026-09-20

> 智能表单与自动登录。

### Added

- **表单填充升级为模糊分类**：FormAutofill 的填充脚本从"精确属性名
  匹配"（name="given-name" 之外基本失手）换成 dom-tools.js 的
  `__desireFillProfile` 分类器——autocomplete token 优先，name/id/
  placeholder 关键词兜底（first-name/fname/surname/city/postal…），
  只填空字段，触发 input/change（React/Vue 兼容）。
- **Agent `fillLogin` 工具**（dangerous 级，走审批）：填当前站点
  存档凭据，可选提交登录；智能定位登录表单（可见密码框 + 表单内
  用户名字段推断），无凭据干净失败。域匹配复用 PasswordStore。
- **OTP 提示条**：页面出现验证码输入框（autocomplete=one-time-code
  或 name/id 含 otp，1.5s 轮询 SPA 场景）时顶部提示"取码后粘贴"，
  点击消失，导航自动清除。

### Verified

- E2E：__desireFillLogin 填入 u=e2euser/p=e2epass（触发 React 兼容
  事件）；OTP 选择器在含 one-time-code 的页面命中；fillScript 走新
  分类器；fillLogin 标记 dangerous（每次审批）。地址填充的站点实测
  待用户验收。

## [v0.3.5] - 2026-09-20

> Profiles 闭环：0.2.10 挂账的数据作用域转正 + 工具栏切换器。

### Added

- **书签/历史/快拨按 Profile 作用域**：三个数据 store 的存储键加
  人物命名空间（`bookmarks.<id>` 等），切换人物时保存当前桶、加载
  目标桶；种子数据与 legacy 迁移只属于默认桶。cookie/会话隔离仍是
  窗口级（profileDataStore），数据作用域跟随全局活跃人物。
- **工具栏 Profile 切换器**：最右侧头像菜单（活跃人物色圈 + ✓ 标识），
  一键在 Default 与各人物间切换；活跃人物持久化，重启沿用。
- **卸载人物清其数据桶**（书签/历史/快拨 + webext 存储）——Chrome
  语义。
- 桥 /bookmarks、/history 读路径落到当前活跃人物的桶（原先新实例
  永远读默认桶）；/profiles/active 切换同时切数据作用域。

### Known Limitations

- 数据作用域是全局单实例（多窗口共享同一活跃人物的书签视图）；
  cookie 隔离仍是窗口级。密码保留 Keychain 全局（不做人物隔离）。
  多窗口异人物并行是 v2 议题（需 store 实例 per-window 化）。

### Verified

- E2E：default 4 书签 → 切 Work（空桶）→ 加书签 =1 → 切回 default
  （4 条且无泄漏）→ 回 Work 书签仍在（持久化）→ 删人物清桶。

## [v0.3.4] - 2026-09-20

> 性能成熟化：概览分级渲染、面板条目上限、soak 工具化、启动预算实测。

### Added

- **标签概览分级渲染**：LazyVGrid 惰性挂载——只有可见行持有活
  webview，滚出屏幕的瓦片自动摘除（WKWebView 对象由 Tab 持有，摘除
  不销毁页面，滚回即重挂）。50 标签概览的常驻活视图 50 → 一屏 ≤9。
- **soak 驱动脚本** `tools/soak.py`：开 N 标签 → 定时采样 RSS + 巡检
  切换 → 关闭风暴 → JSON 报告（start/end/max/growth）。短程验证
  （8 标签 × 1 分钟）：RSS 增长 256KB，平坦。8 小时全量 soak 可用
  同一脚本参数化执行。
- **启动预算实测**：30 标签会话优雅退出 → 重启，`open` 后 1.6s 桥
  返回全部 30 标签（含进程启动 + 会话还原），预算内。

### Fixed

- DevTools 网络请求条目无上限（长会话 chatter 页无限增长）→ cap 500。
- 下载列表完成行内存 cap 100（进行中/暂停行永不裁；持久化不受影响）。

## [v0.3.3] - 2026-09-20

> WebExtension v2：从"能跑脚本"到"像扩展"——manifest 装载、popup 页、
> 每插件独立存储。

### Added

- **manifest v3 子集装载（.msex 包）**：zip（根目录 manifest.json），
  解析 name/version/description/content_scripts{matches,js,css,run_at}/
  action.default_popup；js/css 文件内容内联进 Plugin。同名重装 = 更新
  （沿用旧 id，已存数据不孤儿化）。桥 `POST /plugins/install-msex`。
- **popup 页**：带 action.default_popup 的插件，固定图标点击弹出
  独立 WKWebView 面板（320×420，扩展世界 + webext-api 运行时 + 插件
  身份注入；RPC 支持 storage/notifications）。无 popup 的插件维持
  "运行一次"语义。扩展面板行自动识别。
- **每插件独立 storage.local**：宿主注入前设置 `__desireExtID`，RPC
  携带身份，存储落 `desire.webext.storage.<插件id>` 桶；无身份 =
  legacy 共享桶（0.2.13 数据仍可读）。卸载插件清其桶（Chrome 语义）。
  browser._desireID() 供插件自查身份。

### Verified

- E2E：python 构造真 .msex → install → content script 注入命中
  （storage 计数）→ 跨导航计数持久（独立桶）→ 同名重装 id 稳定 →
  popup 页装载（hasPopup=true）→ 卸载清桶。

## [v0.3.2] - 2026-09-20

> 页面感知 v1：让 Agent"看时机"而不是"盲等"，"动作有回证"而不是"说了算"。

### Added

- **`waitFor` 统一等待原语**（替代盲 sleep）：三态条件——`text`
  （页面文本出现，大小写不敏感）、`selector`（CSS 存在）、
  `networkIdle`（XHR/fetch 全部落定且静默 ~500ms，hook 原生
  open/send/fetch 计数）。超时上限 60s。SPA/慢页面在 navigate/click
  后先 waitFor 再读内容。
- **动作回证（act + evidence）**：click / fill / clickAt / pressKey
  执行后自动截视口快照，按调用 id 存档（容量 12，消费型数据）；
  Agent 面板的工具调用条目展开后内联"EVIDENCE"缩略图——用户可直接
  核对"Agent 点完之后页面长什么样"，不再只听 Agent 转述。
- 已有 `__desireWaitForText` 改大小写不敏感（页面文案大小写不可控）。

### Verified

- E2E：注入延迟文本 → waitForText 1.2s 内命中 "Found text"；
  networkIdle 无在途请求立即返回；超时路径返回 "Timeout waiting
  for text"；回证截图走 takeSnapshot 自动通道（面板 UI 待用户验收）。

## [v0.3.1] - 2026-09-19

> 0.3.x「智能体浏览器」首版：Tab Crew 并行作业。

### Added

- **Tab Crew**（领队-工人模式）：Agent 会话可把研究/比对类任务拆成
  2-6 个独立子任务，每个子任务在**专属后台标签**上由一个 worker
  agent 执行，报告聚合回领队会话。
  - `crewDispatch`（objective + tasks[{url, instruction}]）、
    `crewStatus`（逐子任务进度 + 已完成报告）、`crewCancel`（全部或
    按下标）三个工具（Agent 内置工具面 + MCP 各一套，MCP 走
    `/agent/crew-dispatch` 桥路径）。
  - Worker：单向流式循环（AgentService.stream），只读研究工具子集
    （getPageSnapshot/getPageText/getPageLinks/findInPage/extractTables），
    预算 8 次工具调用 / 10 轮；模型停止调工具即视为最终报告。
  - 聚合：全部落定后，各报告拼装为一条提示自动注入领队消息流
    （领队忙则进队列），由领队产出面向用户的最终答案。
  - SSE 事件 crewStarted / crewSettled；桥 `/agent/crew`（状态）、
    `/agent/crew/cancel`、`/agent/crew-dispatch`。
- Agent 面板 Crew 进度条：objective + 每子任务状态点（pending 灰/
  running accent/done 绿/failed 红）+ Cancel 按钮。
- BrowserToolSurface 协议新增 `agentPreference`（worker 流式调用
  需要；WindowToolSurface 从 app.aiPreference 供）。

### Verified

- E2E（MCP tools/call 驱动）：crewDispatch 派发 2 子任务 → +2 后台
  worker 标签打开、状态 running/pending → crewStatus 返回逐任务进度
  → crewCancel 全取消 → settled=true；桥 /agent/crew 全程可观测。
  worker 的 LLM 循环需真实模型端点（走用户配置），自动化仅验证到
  状态机与浏览侧；聚合文案路径由单测覆盖（configure 注入逻辑）。

## [v0.2.18] - 2026-09-19

### Added

- **多语言完善**：Localizable.xcstrings 三语全覆盖——801 键 ×
  zh-Hans / zh-Hant / en 全部 100%。
  - 补齐 zh-Hans 缺口 140（0.2.x 新增 UI：分屏/扩展面板/密码中心/
    更新横幅/高危下载确认条等）。
  - zh-Hant 缺口 232 由 OpenCC（s2twp，台湾用词短语级）从 zh-Hans
    全量转换（強制重新整理/清空資料/記憶…）。
  - 36 个中文原文键补英文值（记忆/任务计划/响应式模式等 Agent
    onboarding 文案，英文用户不再看到中文）。
  - CLI 构建不做字符串抽取——代码里 16 个 `String(localized:)` 新键
    （分屏/下载确认/更新横幅等）手工补入目录，并建立"源码键 vs 目录"
    对账脚本化检查。
- 运行时验证：`defaults write AppleLanguages zh-Hans` + 桥面板快照
  ——下载面板完整中文渲染（下载/1 个已暂停/今天/昨天）。

## [v0.2.17] - 2026-09-19

### Added

- **Chrome 式扩展面板与工具栏固定**（WebExtension UX 补全）：
  - 工具栏 Agent 与缩放按钮之间新增拼图按钮，弹出扩展面板——全部
    插件列表（图标/名称/描述）+ 启用开关 + 固定开关，底部 Manage
    Plugins 进插件管理面板。
  - 固定的插件以图标常驻拼图按钮左侧；点击 = 在当前页运行一次
    （隔离世界直注，toast 反馈）。
  - Plugin 模型新增 `pinned`/`icon`（SF Symbol 自定义图标；optional
    字段保证旧数据解码安全）；PluginStore 新增 togglePin/setPinned/
    setEnabled/runOnce。
  - 桥 `/plugins/add` 接受 pinned/icon；新增 `/plugins/pin`（显式
    设定或切换）——Agent 可编程固定插件到工具栏。

### Verified

- E2E：pinned+icon 创建 → 列表回读 → 显式 unpin/pin 往返 → 清理；
  字段经 DiskStore 持久化（optional 解码对旧数据兼容）。面板/固定
  图标交互属 UI 层，待用户验收。

## [v0.2.16] - 2026-09-19

> 交付路线图 0.2.13 的内容（WebExtension API v1）——最后一个大项。

### Added

- **WebExtension API v1**：`browser.*` / `chrome.*` 运行时——
  - **隔离世界**：API 与插件代码运行在 `WKContentWorld.world(name:
    "desireExtensions")`，页面 JS 看不到也不能伪造 `browser.*`
    （E2E 实证：页面世界 `typeof browser === "undefined"`）；DOM
    共享，插件照常操作页面。PluginStore 注入从页面世界切到隔离世界。
  - **storage.local**：get/set/remove/clear（Promise，Chrome 语义——
    null 返回全量、缺键回 null），UserDefaults JSON 持久化。
  - **tabs**：query（id/index/url/title/active/incognito/pinned）、
    create（继承来源标签身份）、remove；onCreated/onRemoved/onActivated
    事件（ExtensionEventHub 直调分发，不依赖 SSE 订阅；切标签重建
    representable 后自动重入册）。
  - **notifications.create**（TCC 懒请求，下载通知同款模式）。
  - **runtime**：id / getManifest 桩。
- 桥 `/plugins` CRUD（add/list/remove——Agent 可编程装插件）；
  `/webext/eval`（隔离世界直读，测试原语）、`/webext/debug`（hub
  状态）、`/webext/fire`（手动投递事件）。

### Fixed

- events.addListener 注册消息无 id 字段被 RPC guard 整体拒绝（事件
  从未到达）——id 改为可选（fire-and-forget 不回复）。

### Verified

- E2E：storage 往返 `{"hello":"world","n":42}` → remove 后
  `{"hello":"world"}`；tabs.query 8 标签 + activeUrl 正确；
  onCreated 事件跨标签投递到插件 DOM（`|created:event-probe`）；
  隔离性实证；hub 注册/重入册状态经 /webext/debug 断言。
  notifications.create 未自动化（TCC 弹窗），代码路径同下载通知。

## [v0.2.15] - 2026-09-19

> 交付路线图 0.2.14 的内容（性能与加固）；发布序列号按时间顺延
> （0.2.14 已被菜单/设置扩充占用）。

### Added

- **下载高危类型落地确认**：.dmg/.pkg/.app/.sh/.command/.jar/.exe 等
  安装器/可执行/镜像类型在 navigationResponse 决策点被取消，弹非阻塞
  确认条（模态 NSAlert 会冻结自动化桥——密码保存条的同款教训）；
  "Download Anyway" 白名单放行一次。设置 ▸ Downloads 可关（默认开）。
  桥 `/downloads/dangerous`（GET 查询 / POST resolve 代答）。
- **混合内容警示**：https 页面 didFinish 时扫描 http:// 子资源
  （script/iframe/object/embed/样式表为主动组，img/media 为被动组）；
  有命中时工具栏锁图标换警告三角，安全面板列出明细，
  桥 /page/url 暴露 mixedContent / mixedContentScripts 计数。

### Verified

- 高危下载 E2E：导航 .dmg → 决策取消 + 确认条挂起（下载列表无行）→
  resolve allow → 白名单重载 → 下载 completed + 确认条摘除；dismiss
  路径不产生下载行。
- 混合内容扫描：https 页注入 http img/script 后 active/passive 计数
  正确；干净页面 0/0；/page/url 字段就位。
- **50 标签长会话回归**：50 标签开启 7.0s；10 轮随机切换选中全部
  正确（均 229ms 往返）；RSS 228MB 稳定（切换前后无增长）；50 标签
  连续关闭 11.5s 无崩溃，关闭后导航/执行正常，RSS 224MB（无泄漏）；
  优雅退出 + 重启会话正确还原。休眠清扫未实测长时阈值（30min 默认），
  内存压力路径已有 0.2.2 基线。

## [v0.2.14] - 2026-09-19

> 菜单栏与设置页两轮扩充（用户反馈驱动）。

### Added

**菜单**
- File：Open Location…（⌘L）、Open File…（⌘O，NSOpenPanel → 新标签）、
  Close Window（⇧⌘W）、New Container Tab 子菜单（按容器动态生成）。
- Edit：Find 子菜单（Find in Page ⌘F / Next ⌘G / Previous ⇧⌘G）。
- View：Stop Loading（⌘.）、View Source（⌥⌘U——WebKit 不支持
  view-source://，实测退化为抓 outerHTML 渲染 <pre>）、书签栏开关、
  Split View（⇧⌘\）、阅读列表（⌃⌘R）、命令面板（⌘K）、Agent 面板
  （⌘'）、Developer Tools（⌥⌘I）、全页截图。
- History：Back（⌘[）/ Forward（⌘]）置顶。
- Bookmarks：Add to Reading List、导入/导出（从 Tools 迁入）、
  全部书签动态区（≤20 条，点击直接导航）。
- Agent 菜单（新）：Agent 面板、Ask Agent About This Page（⌘⇧A）、
  命令面板。
- Help：GitHub / Releases / 桥文档链接。

**设置**
- Appearance：书签栏开关、链接预览、默认页面缩放（对新标签生效，
  BrowserState 直读 UserDefaults）。
- Downloads：完成通知开关、Dock 角标开关、**每次下载询问保存位置**
  （完成时弹 NSSavePanel，此时文件名已确定）。
- Profiles 区（新）：人物名录增删（0.2.9/0.2.10 收尾）。
- Developer 区（新）：自动化桥 / MCP server 运行状态（按启动参数
  探测）+ 桥文档直达——AI 原生身份首次进入设置页。

### Changed

- 窗口内隐藏快捷键按钮（⌘L/⌘[/⌘]/⌘G/⇧⌘G/⌘K/⌘'）全部收编进菜单，
  消除同键双触发；侧栏默认键 ⇧⌘B → ⌃⌘B（书签栏取回浏览器通用
  约定）；新默认键经 mergeOverDefaults 自动并入老安装。
- /command 桥补 viewSource/stopLoading/toggleSplitView/
  addToReadingList/askAgentAboutPage case。

### Verified

- E2E：/command viewSource → 新标签 <pre> 正确渲染转义源码；
  /shortcuts 实测 openFile/closeWindow/askAgentAboutPage/viewSource/
  stopLoading 等新映射注册；构建零警告。

## [v0.2.13] - 2026-09-19

### Added

- **分屏浏览**（路线图 0.2.15）：同窗口双标签并排——标签右键
  "Show Alongside (Split)"、View ▸ Split View（⇧⌘\）、桥
  `/split`（GET 状态 / POST 设置 / POST /split/close）。分屏对象
  豁免 LRU/内存压力休眠；胶囊弱高亮；右栏迷你标题（标题 + 退出分屏）。
  生命周期：选中分屏对象 = 转正解除分屏；关闭任一侧按落点正确解除。
- **菜单补全**：View 菜单新增 书签栏开关（⇧⌘B）、Split View（⇧⌘\）、
  阅读列表（⌃⌘R）、Command Palette（⌘K）、AI Agent 面板（⌘'）、
  Developer Tools（⌥⌘I）；Tools 新增 全页截图。侧栏默认键从 ⇧⌘B
  让位到 ⌃⌘B；窗口内隐藏的 ⌘K/⌘' 按钮移除（进菜单后避免双触发）。
  新默认键经 mergeOverDefaults 对老安装自动合并。

### Changed

- **分屏拖动**：恢复实时跟随（延迟提交的"松手跳一下"手感被否）——
  拖动期间高亮锁定 accent（hover 翻色是当初抖动观感的一部分），
  宽度半像素对齐消除亚像素闪动。disableScreenUpdatesUntilFlush 在
  macOS 15+ 已是空操作，不采用。

### Verified

- E2E：/split 状态机全绿（设置/选中分屏对象解除/选中他栏保持/
  关闭分屏对象解除/关闭主栏落点解除/幂等 close）；⇧⌘B 等新映射经
  /shortcuts 确认注册；构建零警告。

## [v0.2.12] - 2026-09-19

> 交付路线图 0.2.5 的内容（MCP resources 与 prompts）；发布序列号按
> 时间顺延——`v0.2.5` tag 已被审批策略引擎占用。

### Added

- **MCP resources**：每个打开标签暴露为 `page://<index>/text|html|screenshot`
  （resources/list 枚举、resources/read 读取——可见文本 / 完整 DOM HTML /
  视口 PNG base64）。initialize capabilities 声明 resources + prompts。
- **MCP prompts**：四个任务模板——summarize-page / extract-data /
  monitor-page / download-media；prompts/get 支持参数替换（未提供的
  可选参数占位符剥离）。
- 桥 `/screenshot` 泛化：`index` 参数支持任意标签（原先只有选中标签）；
  `inline=1` 直接返回 PNG base64（MCP resource 直读，不再必须落盘）；
  文件路径行为不变。

### Verified

- MCP 协议 E2E（curl JSON-RPC over 8798）：initialize capabilities 含
  resources/prompts → resources/list 每标签 3 条 → 三类 read 全通
  （text 80 字符可见文本；html 完整 DOM；screenshot 82KB PNG，
  magic `89504e47` 正确）→ prompts/list 4 条 → 参数替换与缺省剥离 →
  未知 prompt -32602 → tools/list 36 个 / tools/call getPageText 回归
  通过 → 旧文件落盘截图行为不变。

## [v0.2.11] - 2026-09-19

### Added

- **修改密码检测**：同用户名提交不同密码时提示"更新密码"而非静默忽略
  （此前该场景直接 return，改密永远不会入库）。同用户名同密码的普通
  重登录保持静默；新用户名仍走保存流程。
- 更新提示条：Update 按钮 + Username 副标题（保存提示的三按钮
  Never-for-this-site 对更新场景不适用，已隐藏）。
- 桥 `/passwords/pendingSave` 增加 `kind`（save/update）；
  新增 `/passwords/add`（种子凭据）与 `/passwords/import`（CSV 导入，
  只回传统计不回传 secret）。

### Fixed

- **CSV 解析器**：旧实现只认单引号且从不切换引号态，Chrome 导出的
  双引号字段（含逗号/引号的密码）全部错位；重写为 RFC-4180 索引式
  状态机（`""` 转义、引号内逗号、空字段均正确）。
- importCSV 表头检测按内容判断（无表头文件不再丢第一行），兼容 BOM。

### Verified

- E2E：种子凭据 → autofill 命中 → 改密提交 → pendingSave kind=update
  → 接受 → 重载 autofill 回填新密码（Keychain 改写实证）→ 同密码
  重提交无提示 → 新用户名 kind=save 拒绝不入库 → CSV 引号字段导入
  （密码含逗号+引号）→ autofill 原样回填 secret。

## [v0.2.10] - 2026-09-19

### Added

- **窗口级 Profile 切换**：TabManager 新增 profileDataStore 属性——设置后
  新建标签自动使用 Profile 的隔离数据存储（Cookie/会话完全独立）。
- 桥 `/profiles/active`（GET 查状态 / POST 切换）——自动化可程序化切换
  浏览人物。
- Profile data store 优先于 container data store（Profile 是更宽的
  隔离边界）。

### Verified

- E2E：add Profile → set active → profileDataStore 切换为 custom →
  切回 default → 恢复。

## [v0.2.9] - 2026-09-19

### Added

- **ProfileStore**：命名浏览人物（Work/Personal 等）——每个 Profile 拥有
  独立 WKWebsiteDataStore（Cookie/会话/站点存储完全隔离）。持久化。
- 桥 `/profiles`（list/add/remove）。

## [v0.2.8] - 2026-09-19

### Added

- **HLS 画质选择**：`GET /media/variants` 列出 master playlist 的全部
  画质变体（bandwidth + resolution + URL）；`downloadMedia` 接受
  `maxBandwidth` 参数自动选择 ≤ 上限的最高画质（不够时降为最低）。
- **批量下载**：`POST /downloads/batch` 和 MCP `batchDownload` 工具
  接受 URL 数组一键启动多个下载。
- **MCP 工具 34 → 36**：listMediaVariants / batchDownload。

### Verified

- E2E：MCP batchDownload 真实启动下载（300KB 小文件入列表）；
  36 个工具全量列出。

## [v0.2.7] - 2026-09-19

### Added

- **记忆 v2**：AgentMemoryStore 增加 searchFacts（内容+类目子串匹配，
  pinned 优先）、exportJSON（完整归档）、importFacts（JSON 数组去重
  导入）、decayOldFacts（清理超过 N 天的未 pinned 事实）。
- 桥 `POST /memory/search|export|decay`；MCP 工具 30 → 32：
  searchMemory / rememberFact（带作用域）。

### Verified

- E2E：多事实写入（全局+域作用域）→ 子串搜索 → JSON 导出 →
  MCP searchMemory → decay → 清理。

## [v0.2.6] - 2026-09-19

### Added

- **密码生成器**：PasswordGeneratorSheet——SecRandomCopyBytes + 长度
  滑块 (8–64) + 符号开关 + 复制/重新生成。
- **CSV 导入导出**：Chrome 兼容列格式（name,url,username,password），
  面板工具栏按钮 + 文件选择器/保存面板。
- 密码面板新增 Generate / Import CSV / Export CSV 工具栏按钮。

## [v0.2.5] - 2026-09-19

### Added

- **审批策略引擎**：ApprovalPolicyStore——按工具名的持久化 allow/deny
  规则（DiskStore），deny 对 dangerous 工具也生效（显式拒绝优先于
  内置白名单），allow 自动放行（不弹审批）。
- **审批历史日志**：每次决策（UI/桥/策略来源）记录工具/决策/时间，
  持久化最近 200 条；桥 GET /approvals/history 查询。
- 桥 /approvals/policy（list/add/remove/clear）全量端点。
- simulate 审批工具改走真实 gate() 路径——策略规则可被 E2E 验证。

### Verified

- add deny → simulate → 自动拒绝（pending=false）；remove → simulate →
  正常挂审批；add allow → simulate → 自动放行（历史含 allowed-policy）。

## [v0.2.4] - 2026-09-19

### Added

- **MCP 窗口绑定**：客户端 initialize 时声明 params._meta.desireWindow
  （窗口会话 UUID），后续工具调用默认作用于那个窗口；per-call window
  参数可覆盖。桥 X-Desire-Window 头透传。
- README 补充 MCP 鉴权与窗口绑定文档。

### Verified

- 双窗口 E2E：initialize 绑定 W1 → MCP navigate → W1 正确导航。

## [v0.2.3] - 2026-09-19

### Added

- **应用内更新横幅**：新版本时顶部显示（版本号 + 查看发布页 + 关闭）。
- **设置 ▸ System ▸ Check for Updates**：手动检查按钮，实时反馈
  （最新 tag / 已是最新 / 失败原因）。
- UpdateChecker 升级为 ObservableObject，横幅与设置页共享同一实例。

## [v0.2.2] - 2026-09-19

### Added

- **内存压力驱动标签休眠**：DispatchSourceMemoryPressure WARNING 事件
  触发按 LRU 挂起非活跃后台标签（豁免：选中/固定/无痕/播放音频）。
  零轮询。

### Fixed

- suspendIdleTabs 清理（前次编辑残留死代码）；TabManager 补 os import。

## [v0.2.1] - 2026-09-19

### Added

- **常驻书签栏**：工具栏下方横条——叶子直达导航、文件夹下拉、与书签
  面板/星标同源。默认显示，可关。
- **剪贴板 URL 直达**：地址栏聚焦且剪贴板为 URL 时建议首行出现
  打开剪贴板链接（scheme/www./IP 三模式检测）。

## [v0.2.0] - 2026-09-19

> 0.2 弧线首版：外部 AI 完全体。

### Added

- **MCP Server 鉴权**：--mcp-token（Bearer，全部请求 401 门禁；默认
  localhost 裸奔不变）。五场景实测全过。
- **桥 /events 心跳**：15 秒 keep-alive——死连接以发送错误浮出并自动清理。
- **官方驱动示例**：examples/desire-driver.py（实测跑通）、
  examples/desire-mcp-driver.ts（零依赖 MCP 客户端）。
- README AI/Automation 章节；ROADMAP 标记 0.1.x 全部完成。

## [v0.1.16] - 2026-09-18

### Added

- **⌘K 命令面板**：30 个浏览器命令的模糊搜索统一入口（前缀优先排序、
  键盘导航）——BrowserCommand 枚举即清单。commandPalette 映射进快捷键
  设置（默认 ⌘K）。
- **全页截图上 MCP**：fullPageScreenshot——整页 PDF 到
  ~/desire_fullpage.pdf。

## [v0.1.15] - 2026-09-18

### Added

- **记忆作用域**：MemoryFact 新增 scope（global / 域名），按域事实仅
  在当前页面匹配该域时注入提示词。
- **记忆管理上桥**：GET /memory + facts add/update/delete。
- **技能管理上桥**：GET /skills + reload/delete/import。

### Verified

- 全局 + 按域事实入库、技能导入→列表→删除全链路。

## [v0.1.14] - 2026-09-18

### Added

- **拦截规则录制**：POST /intercept/record——网络日志请求一键转 block
  规则；MCP 工具 recordInterceptRules。
- **真实网络捕获**：主框架响应记录进 DevTools 网络面板（此前面板只有
  占位数据）。

### Changed

- 响应式/节流诚实结论：WebKit 无真网络节流 API，路线图三项标记为
  平台限制关闭。

## [v0.1.13] - 2026-09-18

### Added

- **网络拦截 v1**：InterceptStore——block/redirect 规则经
  WKContentRuleList 编译分发到全部 webview（立即生效、持久化）。
- 桥 /intercept 四端点；MCP 工具 27 → 30。

### Verified

- /tracker.js 无规则命中 1 次 → block 规则 → 命中 0 次。

## [v0.1.12] - 2026-09-18

### Added

- **媒体流水线技能包**：media-pipeline 伞形技能（幂等 seed）。
- **Agent 工具 downloadFile**。
- **媒体上 MCP（24 → 27）**：listPageVideos / downloadFile / downloadMedia
  （后台执行）。

## [v0.1.11] - 2026-09-18

### Added

- **结构化提取**：POST /extract——表格/列表 → JSON 或 CSV（正确转义）。
- **MCP 工具 21 → 24** + const 参数支持。

## [v0.1.10] - 2026-09-18

### Added

- **页面监控**：隐藏 webview diff 检测 → 通知 + pageWatchChanged SSE。
- 桥 /watches 五端点；MCP 工具 17 → 21。

## [v0.1.9] - 2026-09-18

### Added

- **定时任务运行历史**：RunRecord 持久化 100 条 + turn 结果回传 +
  失败通知/重试 + tasks/enable。

## [v0.1.8] - 2026-09-18

### Added

- **多窗口 Agent 联动**：会话注册表 + /agent/windows + 按窗路由。
- 双窗口投递零泄漏实测。

## [v0.1.7] - 2026-09-18

### Added

- **MCP 工具 9 → 17** + GET /mcp 事件推送（SSE）+ DELETE 语义。

### Fixed

- GET 分支静默未命中修复。

## [v0.1.6] - 2026-09-18

### Added

- **Desire 作为 MCP Server**（9 工具）+ 桥 /mcp/add|reconnect。

### Fixed

- MCPConnection 显式 init（旧编译器合成 init 为 private，CI 失败）；
  按 Content-Length 累积读取（分段发送导致真实客户端 400）。

### Verified

- 自举：Desire MCPClient → 自家 MCPServer ready · 9 tools。

## [v0.1.5] - 2026-09-18

### Added

- **桥自描述 GET /**：68 端点 + 8 类事件机器可读目录。
- **可选 token 鉴权**：--automation-token。
- docs/BRIDGE.md 速查。

### Fixed

- release.yml grep 正则坑改 -F。

## [v0.1.4] - 2026-09-18

### Added

- **桥事件流 GET /events（SSE）**：8 类事件，BridgeEventBus 总线。

### Verified

- navigate → pageReady → 下载 → complete 完整事件流（4MB）。

## [v0.1.3] - 2026-09-18

### Added

- CI 启动冒烟 + x86_64 检查；冷启动打点（232ms/预算 400ms）；
  诊断导出按钮。

### Fixed

- 启动打点报 0ms（静态懒初始化）——显式锚定。

## [v0.1.2] - 2026-09-18

### Added

- **存储页面（⌘S）**：webarchive + 下载行 + savePage 命令。
- **NoticeBar 提示条组件**；密码「永不为此站点保存」。
- 下载通知聚合 + Dock 角标。

### Changed

- 密码保存 sheet → NoticeBar；beforeunload 确认 → 同一组件。

## [v0.1.1] - 2026-09-18

### Fixed

- **BUG-K 优雅退出挂起**：SIGTERM/SIGINT DispatchSource 接管转
  NSApp.terminate——与 Cmd+Q 同路径。100 轮压测 0 挂起。

### Added

- ShutdownDiagnostics 终止清单日志；桥 /agent/tasks 四端点 +
  /approvals/simulate。

## [v0.1.0] - 2026-09-18

首个 tag 发布。

### Added

- 中键操作、beforeunload 表单保护、快捷键设置页接线、下载面板重设计、
  桥端点大批量扩展（40+）。

### Fixed

- 下载竞态、无痕隔离、假活行、进度恒 0、handler 崩溃、查找计数、
  会话恢复、阅读模式、密码弹窗、IP 强升 https。
