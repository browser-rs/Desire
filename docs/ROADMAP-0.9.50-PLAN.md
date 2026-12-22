# v0.9.50 规划稿（2026-12-22）—— 审得明 · 查得准 · 改得稳

> **状态**：**已发版（2026-12-22，tag `v0.9.50` → `80a81418` / 构建 691 / 闸门回执 `1248facb`）**。`feat/v0.9.50` 已快进合入 `main`，`release/v0.9.50` 已推送；实施提交见 §14，发版记录见 §15。验证：harness **10637/0**、新定向 E2E **67/67**（8 项，`tests/v0950-e2e.py`）、本地化 **11176** 键/格式 **1404/0**（含 What's New 后）、Debug 构建 0 error/0 warning、双架构 Release 各 0 警告（稳定自签 `Desire Local Signing`）、静态检查（routes/conventions/Sheet/targeted）通过。基线 v0.9.49 已发版（tag `v0.9.49` → `58f696a9` / 构建 690；闸门回执 `cf586bcf`）。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) §2.14（B-23 / A-21 / F-22，2026-12-22 调研候选）、§2.13 v0.9.49 后续、[ROADMAP-0.9.49-PLAN.md](ROADMAP-0.9.49-PLAN.md)、[ANALYSIS-THEMES-2026-12-16.md](ANALYSIS-THEMES-2026-12-16.md) 及七份主题分析报告、[VERSION-PLANNING.md](VERSION-PLANNING.md)。分析/候补只作取项辅助；本稿 2026-12-22 对基线 `main` `5d15d034` 逐项 grep/读码复核并给 `file:line`，确认无重复机制后立项。
> **版本号规则**：0.9 段内按 patch 排 `0.9.50`；planning 提交只在文档/索引，不预占实现。
> **主题**：八主题各 1 项（① B-23 `desire` CLI 版本匹配 Skill 指南与只读能力清单 / ② A-21 高风险写操作变更预演与一次性审批票据（**P0 旗舰**）/ ③ F-22 Snapshot 作用域、ref 生命周期与稳定定位 / ④ W-22 定时任务/工作流时区编辑与批量偏移 / ⑤ V-22 VideoPro 全局调色 Look 库 / ⑥ I-21 ImagePro 统一预设包 schema v2（并入水印预设与资产）/ ⑦ O-23 XLSX 工作表改名跨表公式安全重写 / ⑧ P-22 运营提醒多时段与星期选择）。贯穿 ⑨ 可靠性/质量与 ⑩ 可发现性随所有条目交付；⑪ DPP 本版盘点后无变更；⑫ Website 本版无改版（发版时只做版本/下载/SHASUMS/What's New 同步）；⑬ desire-tools 本版无 Rust 改动。
> **核实先于规划（已核实存在，不重复立项）**：B-21 CLI 基础（open/search/internal/version/status/tabs/navigate/install-cli，`DesireCLI/main.swift:58-79,274-454`、`CLIContractCore.swift`、`CLIControlService.swift`）；审批 gate/策略/恢复快照/历史审计/批量放行（`AgentSessionStore.swift:6270+`、`AgentApproval.swift:23-40`、`ApprovalPolicyStore.swift:138-150`、`ApprovalHistoryAuditCore`）；DPP planHash + 单次票据模式（`DPPStudioExecutionCore.swift:292-352`、`MemoryImportPlanCore.swift:152-167`）；页面快照/ref/缓存/接管（`dom-tools.js:325-443`、`PageObservationCache.swift:14-75`、`SurfaceLock`/`PeekCenter.swift:18-179`）；调度时区内核与桥单任务 `/agent/tasks/timezone`（`AgentScheduler.swift:74-76,1747,1870-1875`、`TaskCalendar.swift:9-26`、`AutomationServer.swift:1277`）；工程内 Look 与跨工程 Look 迁移包（`ColorLookCore.swift:5-45`、`VideoColorLookPackCore.swift:5-55`）；通用预设包 v1（`ImagePresetPackCore.swift:7-132,202-227`）与独立水印目录包 v1（`ImageWatermarkPresetPackCore.swift:5-45`、`ImageWatermarkPresetPackService.swift:330-440`）；XLSX 工作表增删改移/隐藏可见性与备份回读（`XLSXSheetStructureCore.swift`、`XLSXSheetStructureService.swift:176-332`）；运营单时段提醒（`PromotionReminderCore.swift:5-45,117-144`、`PromotionReminderStore.swift:51-105`）。以上仅作为复用基础，本版只补明确缺口。
> **不做**：不新增同步域（服务端 19 域白名单固定）；不新增 Agent 工具名（F-22 只扩展现有 `getPageSnapshot`/ref 语义；A-21 只改审批闸）；不重开 App Sandbox；不重写审批/公式/渲染内核；不引入第三方依赖；不做 Website 改版；不做 Rust/desire-tools 变更；不把预览/建议变成无确认写；不自动发布、删除或覆盖用户源文件。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| # | 主题 | 基线成熟度（2026-12-22 `5d15d034`） | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础能力 | 高：标签/导航/下载/书签/历史/WebApps/CLI；CLI 有命令与 opt-in 控制面，但无版本匹配 Skill 指南/能力清单 | **B-23** `desire skill` 打印随包指南（字节同源）+ `desire help --json` 只读能力 schema | 书签导入导出一致格式、CLI 诊断子命令 |
| ② | Agent 基础能力 | 高：会话/记忆/技能/模型档案/审批/历史审计/恢复快照；高风险写工具审批只显示参数摘要，无旧新变化预览与单次票据绑定 | **A-21**（**P0 旗舰**）`scheduleWorkflow`/`scheduleTask`/`saveSkill`/`remember` 的结构化变更预演 + planHash + 单次票据拒绝 stale/复用/零写 | A-01 后续解释增强、审批策略模板、MCP 写操作预览 |
| ③ | 浏览器 + Agent 融合 | 高：DPP/snapshot/frame/ref/观测缓存/接管锁；快照无 scope/子树根，ref 无代际失效原因与稳定定位 | **F-22** 作用域 `document/viewport/full_page/subtree`、代际绑定 ref、跨调用账本、唯一性可证才给 stable locator | F-21 任务页归属与显式交还/收尾（§2.14 保留） |
| ④ | 自动化 | 高：任务/工作流/周期/输入预检/触发日志；任务时区内核与桥已有，工作流/任务 UI 无时区编辑，无批量改区/错峰 | **W-22** 工作流与任务时区编辑（IANA/本机、下次运行预览）+ 选中任务批量改时区/分钟偏移（先预览后原子应用、一步撤销） | 条件触发组合、错峰排程模板、跨时区 DST 报告 |
| ⑤ | VideoPro | 高：多轨/调色/Look/批量套用/跨工程迁移包；Look 存在工程内 `colorLooks`，无跨工程全局库 | **V-22** 本机全局 Look 库（保存/重命名/删除、应用到当前选择一步 undo、复制到当前工程、LUT 健康门禁） | 全局库导入导出、Look 缩略图、按片段类型过滤 |
| ⑥ | ImagePro | 高：统一 v1 预设包（adjust/export/text/brush）+ 独立水印 v1 目录包；两套格式/入口并行 | **I-21** 统一目录包 `desire-image-presets/2`：并入水印预设与受管图片资产，读兼容 v1 两类包，统一预览/冲突/应用/撤销 | 逐图水印覆盖、任务链模板、预设继承 |
| ⑦ | 办公能力 | 高：XLSX 结构编辑/隐藏/备份回读；工作表改名遇任何公式引用直接 `formula-reference` 拒绝，不能安全改名 | **O-23** XLSX 改名跨表公式安全重写（普通/共享/数组公式、defined names、表公式、字符串字面量不碰、外部/图表等不支持结构 fail-closed） | 删除/复制跨表公式处理、图表/绘图复制、工作表保护 |
| ⑧ | 运营能力 | 高：台账/日历/冲突/ICS/回执/提醒；提醒只支持单时段每日一次、无星期选择 | **P-22** 运营提醒多时段（≤4）+ 星期选择 + 旧配置迁移 + 每时段去重 + 下次触发预览 | ICS 导入对照、多日历、平台 L2/L3/L4（需真实授权） |
| ⑨ | 可靠性/质量 | 每版随交 | 所有项目五维证据（声明/配置→执行接线→可见结果→持久/重开→异常恢复）+ Core harness + 定向 E2E + 回归；fail-closed；零写回滚 | 持续 |
| ⑩ | 可发现性 | 每版随交 | CLI 帮助/JSON 能力清单；新 UI 进 Sheet/菜单、AX 标识、三语 Localizable；新桥端点进 `ep(...)`/`docs/BRIDGE.md`/`tests/check-routes.py`；CLI 指南进 app 资源并随签名/打包校验 | 后续批次继续 |

### 0.2 范围守卫与容量裁剪

- **必做（不可裁）**：八主题各 1 项；A-21 作为 P0 旗舰先做 0-day 与审批回归；每项必须是真实用户闭环（不是只加按钮或只加只读接口）。
- **可裁剪顺序（容量不足由后往前顺延，须在主题地图/发版记录明确记录，不得静默缺主题）**：P-22 → B-23 → W-22 → V-22 → I-21 → F-22。A-21、O-23 不整项裁；若 0-day 发现风险超出：
  - A-21 缩为 `scheduleWorkflow` + `saveSkill` 两个入口的预演/票据闭环（其余两个不宣称），预览快照仍 Optional 兼容旧会话。
  - O-23 缩为只重写 worksheet `<f>` + workbook `<definedName>`，其他公式载体一律 `formula-unsupported` 拒绝；不得退回“遇到公式就拒绝改名”却不更新 UI/文档承诺。
- **本版明确不做**：
  - B-23 不新增控制命令、不读页面正文/不执行 JS/不写文件/不改 PATH、不开 TCP、不自动安装；`desire help --json` 不暴露 token/socket 状态或路径；仅复用显式 opt-in 控制面。
  - A-21 不改 `fullAccess` 的显式全权委托语义，不为已有白名单工具强制加预览；不新增工具名；不自动绕过 `ApprovalPolicy` 拒绝规则；MCP/DPP 动作沿用各自既有审批/票据。
  - F-22 不引入新浏览器引擎/截图识别/远程模型；不读取 input value/password/敏感属性；stable locator 只在唯一性可证时输出，绝不猜测或输出模糊匹配器；不改历史快照格式中已有字段语义（只追加）。
  - W-22 不改调度器时钟/补跑/ScheduleDue 语义；不重写 `TaskConfigHistory`；批量偏移只处理可确定的周期（见 4.3），不静默跨越月末/夏令时造成重复触发。
  - V-22 不做云同步/团队库/全局库导入导出（本版只本地库 + 工程内复制/直接应用）；不改 `.dtl`/工程格式；不把全局 Look 变成工程持久引用（复制而非引用）。
  - I-21 不迁移/删除旧 v1 文件；不改变旧 `/image/presets/*` 与 `/image/batch-watermark/presets/*` 端点行为；v2 不改文档/图层内容，不导出绝对路径/base64。
  - O-23 不重写图表/透视表/外部工作簿公式（检测到引用即拒绝）；不处理删除/复制后的公式重写；不改公式缓存语义以外的工作簿内容。
  - P-22 不新增同步域；不改运营发布/改期逻辑；不写入系统日历；不绕过通知免打扰/预算/脱敏；不自动打开外部应用。

### 0.3 已拍板 / 默认决策（用户未另行指示按此执行）

- 版本规划遵循 `docs/VERSION-PLANNING.md`：八主题各 1 项、贯穿随交、每项独立提交、不推送/不发版；本规划阶段只写文档与索引。
- **B-23**：指南是 app 包内资源（随 `Desire.app/Contents/Helpers/desire` 同打包/同签名），`desire skill` 直接输出资源字节并返回/记录 SHA-256；`desire skill --json` 结构含 `schemaVersion/appVersion/build/bundleID/guideSHA256/guide`；`desire help --json` 只列静态命令与只读能力（含 `requiresControl` / `launchesApp` 标记），不访问 socket/token、不读取页面；缺指南/旧 launcher 提示升级并以约定退出码失败。
- **A-21**：先接 4 个高价值写入口 `scheduleWorkflow` / `scheduleTask` / `saveSkill` / `remember`；仅在审批闸真正进入询问分支时生成预览，`fullAccess`、显式 allow 规则与既有 deny 规则语义不变；预览含结构化 `target`/`changes`/`warnings`/`planHash`，敏感内容脱敏/截断；批准时重算 planHash 不符即 stale 拒绝并记录历史；执行前校验一次性票据（绑定 toolCall id + planHash + TTL + 已消费），拒绝即零写；带预览的审批禁用 Always Allow / Allow Rest of Turn；跨重启恢复只提示 "预览已失效，需要重新发起"，绝不复用旧批准直接执行。
- **F-22**：保留 `eN` 可读前缀并加页面代际后缀（`e12@g42`；表单 ref 同理 `f3@g42`），所有 ref 动作必须携带当前代际；旧裸 ref（`e1`）返回 `Error: stale-ref` 并提示重新 `getPageSnapshot`；导航、副作用后、接管/归还、快照替换均使旧代际失效；`scope` 默认 `document` 保持现有输出兼容，新增 `viewport`/`full_page`/`subtree`（`subtree` 必须带 `rootRef` 且与目标 frame 同代）；stable locator 仅在同根内唯一匹配 `#id`/`data-testid`/`data-test-id`/`name`/`aria-label`+tag 时给出，否则省略。
- **W-22**：工作流排程 Sheet 增加时区选择（本机 / IANA），默认本机；任务卡可打开轻量时区编辑（复用调度器 `setTimeZone`）；批量编辑支持改时区和按分钟平移（±15/±30/±60 等 5 分钟倍数），应用前统一预览旧/新下次运行与跳过原因，只允许应用 `state=valid` 的选中项，一次 `save()`+内存撤销；不新增 Agent 工具名，给 `scheduleWorkflow` 既有工具 schema 追加可选 `timeZone` 参数。
- **V-22**：本机全局库最多 100 条 Look，名称大小写不敏感唯一，grade 必须非中性且经 clamp；保存带 LUT 的 Look 时 LUT 必须为受管或可导入的合法 `.cube`（≤4MB，校验通过），否则拒绝零写；应用全局 Look 到当前选择走既有批量语义（只视频轨、一次 undo、无变化不提交、失效目标零写）；复制到工程时生成新 ID 并遵守工程 50 条上限/唯一名冲突改名；全局库为本地持久化，不参与同步/云备份。
- **I-21**：v2 统一目录包 `desire-image-presets/2`（`manifest.json` + `presets.json` + `images/<sha256>.<ext>`）；sections = adjust/export/text/brush/watermark；上限沿用各段（100/100/100/50/30，总 380），图片资产 ≤10 张、单张 ≤2MB、总计 ≤8MB、manifest ≤64KB、presets JSON ≤2MB；导入同时识别 v1 JSON 与 v1 水印目录包；默认冲突策略 rename，replace 需显式确认；先写资产并校验后按预览计划应用五类 Store，任一步失败全部回滚并清理新增未引用资产；提供一步 undo；不覆盖源包/源图片。
- **O-23**：改名先做完整公式扫描/重写计划，再写任何文件；支持 worksheet `<f>`（普通/共享主公式/数组/数据表公式）、workbook `<definedName>`、table 计算/汇总公式、条件格式/数据验证公式；公式字符串字面量内不重写；外部工作簿引用不重写；不支持公式载体含旧表引用即 `formula-unsupported` 零写拒绝；重写后的引用统一用规范单引号形式（内部 `'` 双写）；移除 `calcChain.xml` 并置 `fullCalcOnLoad`；原地写沿用 Office 备份历史，失败回滚；删除工作表仍保留“被公式引用则拒绝”的现有行为。
- **P-22**：配置升级为 `slots` ≤4 + `weekdays`（1=周日…7=周六，至少 1 个）+ enabled；旧 `{enabled,hour,minute}` 配置自动迁移为单时段全星期；每个时段每日至多触发一次，按 `dayKey + slotID` 去重；错过多个历史时段时只评估“当前已到点的最新时段”，不补发一连串；空队列不通知且该时段记为已评估；星期不符跳过；通知走既有 `ProactiveNotificationStore` 免打扰/预算/脱敏/路由；force/DEBUG 可指定时段验证。

### 0.4 开放问题（不阻塞按默认开工）

1. B-23 指南资源名/路径：默认 `Contents/Resources/CLI/desire-skill.md`，由 `scripts/build-cli.sh` 或 bundle 拷贝阶段带入；若打包阶段更顺手可改为 `Contents/Resources/desire-skill.md`，但 CLI 与测试统一通过 `CLIAppInfo` 常量解析，不硬编码两处。
2. A-21 `remember` 内容预览是否始终显示前 120 字？默认显示脱敏摘要 + 内容 hash；检测到 `password/token/secret/api[_-]?key/Bearer/信用卡` 等形态时改为只显示长度/hash，避免审批卡成为泄漏面。
3. F-22 旧裸 ref（无 `@gN`）是否做兼容别名？默认不做：返回 `Error: stale-ref (legacy-ref)` 并提示重读，防止旧快照误点新节点；E2E 夹具同步改为从最新快照取 ref。
4. W-22 批量偏移对 `monthly`/`once`：默认 `monthly` 只允许不跨日（否则该行标记 `day-carry-unsupported` 跳过）；`once` 按绝对时间平移，落到过去标记 `once-in-past` 跳过；`everyMinutes` 不支持偏移（仅可改时区，因为间隔与绝对时间无关）。
5. V-22 全局库应用入口：默认在 `ColorLookSheet` 顶部增加“Project / Global”切换，Global 列表提供 Apply to Selection 与 Add to Project；不另开第二套视频窗口入口。
6. I-21 旧水印 v1 导出端点：默认保留旧格式行为（回归稳定），新 UI 只走 v2；旧 v1 包导入通过新服务读兼容并可选择写入统一 Store。
7. O-23 重写引用是否保留原大小写：默认规范为“新名字原样 + 必要时单引号包裹”；旧公式字符串内保持不变；仅大小写改名时也重写为新大小写，引用文本变化但语义等价。
8. P-22 时段上限：默认 4；若全部时段删除保存时若 enabled 则拒绝 `no-slots`；旧配置 `hour/minute` 仍镜像第一个时段以利降级识别（v2 解码优先 `slots`）。

---

## 1. ① 浏览器基础 B-23：`desire` CLI 版本匹配 Skill 指南与只读能力清单（S–M）

### 1.1 用户场景

用户在终端里已经装上 `desire`，想知道当前安装的 Desire 版本支持哪些命令、哪些命令会启动应用、哪些需要显式开启本地控制、如何把当前版本的能力交代给 Agent/Skill。现在只能 `desire help` 看一段静态 usage，既没有 JSON 能力清单，也没有随 app 版本一起打包、可被脚本/Skill 引用的指南；旧 launcher 缺失新命令时也没有升级提示。B-23 让 CLI 自带“和当前 app/版本同源”的指南与能力表，且完全不扩大控制面。

### 1.2 现状依据（2026-12-22 `main` `5d15d034` 复核）

- **EXISTS** 版本/路径解析：`apps/macos/DesireCLI/main.swift:6-24` `resolveAppInfo()` 从伴生 app 的 `Contents/Info.plist` 读 bundleID/version/build；`:279-289` `version` 输出 `cliVersion/appVersion/build/bundleID`。
- **EXISTS** 命令面：`main.swift:58-79` usage 只列 open/search/internal/status/tabs/navigate/install-cli/version/help；`:318-454` dispatch 也只处理这些；`features/CLIControl/CLIContractCore.swift:5-25` 只有 schemaVersion/toolVersion/preferenceKey/内置页白名单等常量，无命令/能力清单模型。
- **PARTIAL** help：`main.swift:274-277` `help`/`--help`/`-h` 直接打印 `usageText`，忽略 `--json`；`--json` 只作为全局标志解析（`:206-223`），没有结构化 help 输出。
- **EXISTS（只读边界）** opt-in 控制面：`Features/CLIControl/CLIControlService.swift:179-199` 只处理 `status`/`tabs`/`navigate` 且有 token 校验；`:33-78` 显式 enable/disable + token 文件 0600；`CLIControlSettingsSection.swift:4-57` 本地控制默认关闭警告。
- **EXISTS** 打包：`scripts/build-cli.sh:21-22` 只编 `main.swift` + `CLIContractCore.swift`；`apps/macos/Desire.xcodeproj/project.pbxproj:161` Build Phase 将 CLI 放进 `Contents/Helpers/desire`。**MISSING** 指南资源随包拷贝/校验约定；**MISSING** `skill` 子命令与 `help --json`。
- **未见** 现成的 guide/Skill 输出复用（全仓无 `desire skill`/`help --json` 实现；`docs` 内仅 CLI 端点说明，不能由 CLI 在无 app 运行/无文件读取时直接作为包内资源）。

### 1.3 设计契约

- 资源：
  - 新增 `apps/macos/DesireCLI/desire-skill.md`（或 `apps/macos/Desire/Resources/CLI/desire-skill.md`，最终路径通过 `scripts/build-cli.sh` + bundle 阶段统一；资源随 app 包内，不依赖仓库路径），内容为版本匹配的 CLI 使用指南（安装/命令/退出码/只读本地控制/示例/不支持项/安全边界）。
  - `CLIContractCore` 新增纯数据：
    - `schemaVersion = 2`（若改 CLI 契约；含 `help`/`skill` 的 versioned schema），`capabilities(): [Capability]`，`Capability { name, usage, summary, requiresControl, mutatesAppState, readsPageContent: false, schemaVersion }`。
    - `guideResourceName = "desire-skill.md"`（或 `CLI/desire-skill.md` + 解析器）；`guideResourceURL(appBundle:)` 纯函数。
    - `GuideInfo { schemaVersion, appVersion, build, bundleID, guideSHA256, guidePath? }`；`sha256Hex` 复用现有函数（实际在 `main.swift`? 移入 Core 以免双份）。
  - CLI 命令：
    - `desire help` → 人类可读 usage（沿用现有 usage 并补 `skill`、`help --json` 文案）。
    - `desire help --json` → `{ok:true, schemaVersion:2, appVersion?, build?, bundleID?, commands:[{name,usage,description,requiresControl,launchesApp}]}`；只读 app bundle 元信息（无 app 安装时可 error `app-not-found` 吗？help 通常应本地可用；设计：`help --json` 若找不到 app，仍输出 schema 与静态命令，`appVersion:null`；但 B-23 要求版本匹配，`skill` 必须找到 app；`help --json` 可选带 app 信息，找不到 app 不失败或按 `app-not-found`？默认建议：`help` 始终可用，`app` 字段 optional，缺失返回 `null`；`version/skill` 必须 app 存在）。为简洁，拟 `help --json` 先 resolve app；找不到时 fail `.appNotFound`（exit 1）？用户可能未安装 app 就执行不了 `desire`（CLI 本身在 app 内），所以 app 必然在；保持现有 `guard let app else fail` 在 help 之后，help 静态先执行。**拍板默认**：`help`/`help --json` 不依赖 app 读取，输出 `app: null` 若不 bundle；`version/skill` 严格要求 app。
    - `desire skill [--json]`：
      - 无 `--json`：输出资源文件的**原始字节**到 stdout（逐字节一致，包括末尾换行；`--json` 时输出 JSON）。
      - `--json`：`{ok:true, schemaVersion:2, guideSHA256:"…", appVersion:"…", build:"…", bundleID:"…", guidePath:"Contents/Resources/.../desire-skill.md", guide:"<原文>"}`；键固定，错误走现有 `fail` JSON。
      - 任何额外参数 → usage error exit 2；缺资源 → `.guideMissing` code `guide-missing` exit 1；字节 hash 与包内读取一致。
    - `desire --version` 保留；新增版本元信息中不改变现有字段名（可加 `schemaVersion` 可选字段，避免破坏旧测试）。
  - 退出码沿用 `CLIContractCore.exitCode`：0 ok / 1 failed / 2 usage / 3 app unreachable / 4 control disabled/unauthorized / 5 target conflict；`guide-missing` 归 1。
  - 安全边界：`help`/`skill` 零 socket、零 token 读取、零页面内容、零 JS、零文件写入；`install-cli` 仍只显式 `--dir`/`--force`，不改 PATH。
- 存储：无新偏好/同步域/钥匙串条目；指南资源只是 app bundle 文件。

### 1.4 状态机、真值表与错误码

| 输入 | app bundle 可解析 | 指南资源存在 | 结果 |
|---|---|---|---|
| `desire help` | 任意 | 不读 | stdout usage，exit 0（现有行为） |
| `desire help --json` | 可/不可 | 不读 | JSON schema + commands，exit 0；`app` 可 null |
| `desire skill` | 是 | 是 | stdout 原始 guide bytes，exit 0；不访问 socket/token |
| `desire skill --json` | 是 | 是 | JSON `guide/guideSHA256/appVersion/build/...`，exit 0 |
| `desire skill` | 是 | 否 | `guide-missing`，exit 1（人类模式 stderr） |
| `desire skill` | 否 | - | `app-not-found`，exit 1 |
| `desire skill --bogus` | 任意 | - | `usage`，exit 2 |
| `desire help --bogus` | 任意 | - | `usage`，exit 2 |

错误码：`usage`(2)、`app-not-found`(1)、`guide-missing`(1)、`io-error`(1)、`invalid-request`(1，控制面既有，不涉及新命令)。

### 1.5 UI 线框（文字）

```
Terminal:
  $ desire help
  desire — Desire browser command line
  USAGE
    desire open <url|path>
    ...
    desire skill [--json]      Print the bundled, version-matched CLI guide
    desire help [--json]       Help / read-only capability schema

  $ desire skill
  # Desire CLI Guide (bundled with Desire <version> build <build>)
  ... raw markdown bytes from Contents/Resources/.../desire-skill.md ...

  $ desire skill --json | jq '{appVersion,build,guideSHA256}'
  { "appVersion": "0.9.50", "build": "691", "guideSHA256": "…" }
```

设置页 `CLIControlSettingsSection` 不新增控制命令；仅在已有说明/空态补一句“`desire skill` 可打印随包指南，不需要开启 Local Control”并用 AX 标识 `cli.skill.hint`（三语）。

### 1.6 性能与安全预算

- `skill` 只读一个本地资源文件（≤256KB；建议 guide ~10–20KB），无网络/无 socket/无 token 读取；不因为 `help/skill` 初始化 `CLIControlService`。时间 O(guide bytes)，内存 ≤1MB。
- 指南不含 token/路径/密钥；`--json` 用 JSONSerialization/JSONEncoder 正确转义（不手拼字符串）；输出 bytes 不经过 `NSString` 规范化，避免换行/编码变化。
- 资源打包进签名包；不新增文件系统写权限；`install-cli` 的 0700/0600 逻辑不变；`help --json` 不返回 token/socket 路径或用户数据。

### 1.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| 指南资源 | `desire-skill.md` + bundle 拷贝（pbxproj/build-cli 同步） | 包内存在，签后资源可读，SHA-256 与源一致；`main.swift` 通过 bundle 解析而非 cwd |
| Core | `CLICapability`/`guideInfo`/schema/路径常量；`CLIContractCore` 纯逻辑进 `tests/run.sh` SOURCES | harness：commands 包含全部 9 命令+新 skill，flags 正确（`skill --json` 不需 control），help JSON 稳定排序，app bundle 缺失错误码 |
| CLI | `help --json`、`skill` 读取资源/参数校验/退出码；不触碰 socket/token | E2E：`skill` 输出 bytes == 包内文件；`skill --json` 字段与 `version` 一致；缺资源 copy 二进制运行 -> exit 1 code；参数错误 exit 2；`--data-dir` 不改变 help/skill 行为 |
| 文档/可发现性 | `docs/BRIDGE.md` 或 `docs` CLI 指南同步；`README`/help 入口；三语新增设置提示 | `check-routes.py` 无新桥端点压力；本地化检查通过；AX 标识存在 |
| 定向 E2E | 新 `tests/desire-cli-skill-e2e.py`，登记 `desire-cli-skill` | ≥10 checks：help 人类/JSON、skill 字节、JSON schema、版本/build 一致、退出码、旧 launcher 缺命令提示、无 control 也可运行；回归 `desire-cli` 全过 |

**依赖与批次**：无前置依赖；资源+Core 可最先落地（批 1），CLI 接线与 E2E 批 2；不依赖 app 运行。

### 1.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 指南与 CLI 版本漂移 | 指南随 app bundle 打包并用 `appVersion/build` 从 `Info.plist` 读取；`desire-cli-skill` 断言 JSON 中版本与 `version` 同源；发版前重新生成指南并在规划回填检查 |
| 旧 launcher 无 `skill` 命令 | 旧二进制仍按原 usage 失败 exit 2；指南/发布说明提示升级 app；不偷偷覆盖 `~/.local/bin/desire` 指向 |
| 输出字节不一致 | 直读 `Data` 写到 stdout，不经过转义/模板替换；E2E 以字节对比 |
| 资源漏签名/漏打包 | `scripts/build-cli.sh` + pbxproj 拷贝阶段同步；Release 打包后 smoke 校验 `Contents/Resources/...` 可读；失败仅回退新增命令，不影响既有 CLI |

---

## 2. ② Agent 基础 A-21：高风险写操作变更预演与一次性审批票据（L，P0 旗舰）

### 2.1 用户场景

Agent 准备覆盖一个已有 Skill、修改工作流排程、创建/更新定时任务或写入一条长期记忆时，现在审批卡只显示截断的参数 JSON（`argumentsSummary`），用户不知道“改前/改后是什么”，也无法阻止批准时参数已被外部状态改变或同一条批准被复用。A-21 在真正询问审批前生成结构化变更卡（对象、字段、旧值→新值、依据、敏感值脱敏），批准时绑定 `planHash` 并签发单次票据，执行前再核验；过期、状态变化、重复消费、跨重启恢复都拒绝且零写。

### 2.2 现状依据（2026-12-22 `main` `5d15d034` 复核）

- **PARTIAL** 审批快照：`Features/Agent/AgentApproval.swift:23-40` `PendingApprovalSnapshot` 只有 `toolName/argumentsJSON/risk/summary/siteHost/purchase/outbound/actionNotes/explanation/createdAt`，无结构化变更预览/planHash 字段；`AgentSessionStore.swift:6634-6648` 构造并保存该快照。
- **EXISTS** 审批闸/恢复/批量/历史：`AgentSessionStore.swift:6270-6435` `gate` 有 fullAccess、策略 allow/deny、恢复授权、批量授权顺序；`:6605-6666` `requestApproval`；`:6706-6793` `resolveApproval`（批量上限/站点授权/恢复）；`:6806-6823` `resolveRecoveredApproval`；`:6833-6860` `simulateApprovalForTesting`；`ApprovalHistoryEntry.swift:4-13` + `ApprovalPolicyStore.swift:138-150` 记录历史；`ApprovalHistoryAuditCore` 已有脱敏审计。
- **EXISTS** 写工具：`BrowserToolProvider+DOMTools.swift:2798-2835` `remember`、`:2859-2888` `saveSkill`、`:2903-2950` `scheduleTask`、`:2983-3044` `scheduleWorkflow`。四个都是 `sideEffect`（非只读表，见 `ToolRisk.swift:47-56`），默认走审批闸但只有参数摘要。
- **EXISTS** 可复用 ticket 模式：`Features/Agent/PageProtocol/DPPStudioExecutionCore.swift:292-352` `planHash`/`issueTicket`/`validateTicket`/`executionAllowed`（TTL/单次消费/stale 拒绝）；`MemoryImportPlanCore.swift:152-167` 已有 planID/hash/expiresAt。
- **MISSING** 通用结构化变更预览 builder、planHash 重算校验、单次票据消费钩子与审批卡预览 UI；**MISSING** 带预览审批的恢复策略（现有恢复授权 `AgentSessionStore.swift:6394-6416` 可直接放行下一匹配调用，不能沿用给预览动作）。
- UI 入口：`Features/Agent/AgentPanel.swift:1752-1786` `approvalBar` 调 `ToolApprovalBar`；`Features/Agent/Components/ToolApprovalBar.swift:14-41` props 与 `:111-140` 按钮区（Always Allow/Allow Rest of Turn/站点放行）。

### 2.3 设计契约

- 纯逻辑文件：新增 `apps/macos/Desire/Features/Agent/ActionPlanPreviewCore.swift`（Foundation-only；含 `enforcedTools`、`Preview`/`Change`/`Snapshot`/`Ticket`、hash/canonicalization、ticket 状态机、脱敏摘要工具；进 `tests/run.sh` SOURCES 与 harness）。
- 数据结构（Codable，所有新增持久化字段 Optional + 手写 `decodeIfPresent`）：
  ```swift
  nonisolated enum ActionPlanPreviewCore {
      static let schema = "desire-action-plan/1"
      static let maxChanges = 24
      static let maxText = 240
      static let ticketTTL: TimeInterval = 120
      static let enforcedTools: Set<String> = ["scheduleWorkflow","scheduleTask","saveSkill","remember"]
      struct Change: Codable, Equatable { var field: String; var before: String?; var after: String?; var kind: String /* add|change|remove|unchanged */; var sensitive: Bool }
      struct Preview: Codable, Equatable {
          var schema: String
          var toolName: String
          var action: String           // e.g. schedule-workflow / save-skill
          var target: String           // 脱敏/截断对象描述
          var summary: String          // 一句话（≤120）
          var changes: [Change]
          var warnings: [String]
          var basis: [String]          // 只写受控来源名，如 "current schedule"/"request arguments"
          var planHash: String         // 64 hex SHA-256
          var createdAt: Date
      }
      struct Snapshot: Codable, Equatable { var preview: Preview; var shownAt: Date } // 存进 PendingApprovalSnapshot.actionPlan
      struct Ticket: Equatable { var id: UUID; var toolCallID: String; var planHash: String; var issuedAt: Date; var expiresAt: Date; var consumed: Bool }
  }
  ```
  - `planHash` 从**未脱敏的规范化输入 + 当前状态指纹**计算，不把明文写进 preview；预览只保留脱敏 before/after。canonical 输入至少含：`schema|toolName|toolCallID?` 不含 toolCallID？如果含 call id，同参数同状态重试会 hash 相同？这没关系，票据另绑定 toolCallID。hash 内容：规范化参数（key 排序、数字规范化、敏感键同样参与但仅反映为存在的 hash 输入）、目标当前状态指纹（workflow 存在/ID/当前 recurrence/inputs/trigger、task 当前同名状态、skill 文件存在与内容 hash、memory 现存去重指纹）。`ActionPlanPreviewCore.planHash(toolName:canonicalArguments:currentFingerprint:)` 纯函数。
  - 新增 `PendingApprovalSnapshot.actionPlan: ActionPlanPreviewCore.Snapshot?`，手写 `init(from:)`/`encode(to:)` 对所有键 `decodeIfPresent`（旧文件缺键 = nil；保留现有字段）。`ApprovalHistoryEntry` 增加 `actionPlanHash: String?`，手写 `decodeIfPresent`（旧记录 nil）；`ApprovalHistoryAuditCore.Entry` 可选携带前 12 位 hash（无明文）。
- 服务层：新增 `apps/macos/Desire/Features/Agent/ActionPlanPreviewService.swift`（@MainActor）：
  - `build(toolCall:) -> Result<ActionPlanPreviewCore.Preview, Failure>`：只读解析四个工具参数并读对应 Store（WorkflowStore、AgentScheduler、SkillStore、AgentMemoryStore），返回 preview 或错误（`invalid-arguments`/`target-missing`/`neutral-noop`/`preview-limit`）。**必须与执行路径相同的参数校验规则**（如 scheduleTask dailyAt/everyMinutes、saveSkill name/description/instructions 非空、scheduleWorkflow 工作流名解析与敏感步骤拒绝、remember 内容清洗/去重）。
  - `fingerprint(toolName:args:) -> String`：按上述 canonical 规则读取当前状态；用于批准时重算及执行前二次核验。
  - Preview 内容：
    - `scheduleWorkflow`: target = 工作流名/ID + 是否更新现有 task；changes = workflow, recurrence, timeZone（如改）, inputs keys（值脱敏/截断），trigger（保留/更换），existing task ID；warning = 敏感步骤/输入签名变化/已有触发器。
    - `scheduleTask`: target = task name; changes = recurrence, prompt excerpt（脱敏/≤120）, timeZone（若传）; warning = 已有同名覆盖/未知时区回退。
    - `saveSkill`: target = skill name; changes = exists→new/updated, bytes, riskSummary（`SkillScanner.summary` 摘要，不输出全文）, contentSHA256; warning = 覆盖已有 skill/风险命令形态。
    - `remember`: target = category/scope; changes = content excerpt（脱敏/截断；敏感形态只给长度+hash）, duplicate check; warning = duplicate（`AgentMemoryStore` 校验不会写入）。
  - `snapshot(for:)` 转 `Snapshot`；`issueTicket(preview:toolCallID:now:)` 仅当 `validate` 当前 hash 一致时发；`consumeTicket(_:toolCallID:currentPlanHash:now:)` 检查 `ticket-missing`/`ticket-consumed`/`ticket-expired`/`tool-mismatch`/`plan-stale`，通过后标记 consumed（执行前立即消费；即使执行失败也不能复用同一票据）。
  - In-memory `approvedTickets: [String: Ticket]` 由 `AgentSessionStore` 或服务持有，键为 toolCall.id；不持久化票据（跨重启一律重来）。
- 审批路径接线：
  1. `gate` 进入**需要询问**的分支（`forceApproval`/策略 ask/taint hold；不改变 `fullAccess`、显式 allow、deny 优先语义）时，若 toolName ∈ enforcedTools，调用 `ActionPlanPreviewService.build`。builder 失败：记录历史 `denied (preview-invalid)`（不发审批），返回 `.denied` 并向模型回 `"Error: action-plan-invalid — <具体错误；未写入任何内容>"`（保证零写）。成功：保存 `Snapshot` 到 `PendingToolApproval`/`activeApprovalSnapshot`，通过现有 `requestApproval` 弹出卡。
  2. `requestApproval` 的 `PendingToolApproval` 新增 `actionPlan: Snapshot?` 与 `toolCallID`（已存在 via toolCall）。预览字段也进 snapshot 持久化；`summarizeArguments` 仍保留作为 fallback。
  3. `resolveApproval`：
     - 如果 `approval.actionPlan != nil`：
       - `.deny`：清快照、记录 `denied (plan <8hex>)`；resume `.denied`。
       - `.allowOnce`：立即重算 fingerprint；若 `planHash` 不一致或目标消失/规则从 ask 变成 deny → 清快照、记录 `denied (plan-stale <8hex>)`、resume `.denied`，向模型/会话写 `"Error: plan-stale — state changed after preview; no write performed"`；一致则 `issueTicket` 存入 `approvedTickets[toolCall.id]`，记录 `allowed (plan <8hex>)`，resume `.allowedOnce`。
       - `.alwaysAllow` / `batch:true` / site grant：带预览动作**不支持**；UI 不显示这些按钮；store 层强制按 `.allowOnce` 处理（但若此时 plan 已 stale 仍拒绝），不写白名单/站点/批量 pattern。
     - 无预览动作保持现有全部逻辑。
  4. 执行前闸：在 `BrowserToolProvider.execute` 之前（最佳统一入口为 `BrowserToolProvider.execute` 或 `AgentSessionStore` 调用点到 toolProvider）若 toolName ∈ enforcedTools 且本次走了审批路径（存在 `approvedTickets[toolCall.id]` 或 marked required）：要求 ticket 存在并调用 `consumeTicket`；若 ticket 缺失/过期/已消费/plan stale → 返回 `"Error: action-plan-ticket-invalid — <code>；no write performed"` 且不调用工具 handler。对 `fullAccess`/显式 allow 路径不要求 ticket（保持原语义）。
     - 为了让“审批时发/执行前核验”跨层可复用，`AgentSessionStore` 在 `executeToolCall` 前调用 `ActionPlanPreviewService.shared.beginExecution(toolCall:)`（`@MainActor`），成功返回 nil，失败返回 `Error` 文本；随后照常 dispatch。`simulateApprovalForTesting` 不产生真实 ticket（仅 UI 演示），其 approval 无 actionPlan（除非测试显式走 preview 调试入口）。
  5. 跨重启恢复：`resolveRecoveredApproval(allow:)` 若 `recoveredApproval.actionPlan != nil`：不设置 `recoveredApprovalGrant`；清快照；记录 `denied/expired (recovered preview)`（若 deny）；把 `"[the previous write preview expired after restart — re-request this tool to generate a fresh preview]"` 作为 note 交给被中断回合继续，让模型重新调用并重新弹预览。旧快照无 actionPlan 保持现有恢复语义。
  6. 批量/站点：`resolveApproval` 的 `batch` 和 `turnApprovalPatterns` 不允许写入 enforcedTools；若历史遗留 pattern 命中 enforced tool，先走预览分支，不能直接放行。
- 桥/调试：
  - `GET /agent/approvals` 响应增加 `actionPlan`（脱敏 preview）与 `ticketState`（none/issued/consumed/expired；不返回票据 id？可返回 id 但 debug only）；`POST /agent/approvals/resolve` 对 enforcedTools 的 `alwaysAllow/allowTurn` 返回 `{ok:false,code:"plan-requires-once"}`；`POST /approvals/simulate` 保持扩展：可传 `tool:"scheduleWorkflow"` 等真实参数，但 simulate 只用于 UI/预览测试，不自动消费真实写。
  - DEBUG `POST /diag/action-plan/preview {tool,arguments}` → 调 `ActionPlanPreviewService.build` 返回 preview JSON（不写任何 store、不发审批）；`POST /diag/action-plan/reset-tickets` 清测试内存票据；`GET /diag/action-plan/state` 返回挂起/恢复快照摘要（脱敏）。
  - 新端点全部进 `ep(...)`、`docs/BRIDGE.md`、`tests/check-routes.py`。
- UI：`ToolApprovalBar` 接收 `actionPlan: ActionPlanPreviewCore.Snapshot?`（从 `AgentPanel.approvalBar` 传入）；有预览时：
  - 顶部 `ActionPlanPreviewCard`（新组件，<50 行可放 `ToolApprovalBar.swift` 内 private struct；>50 放同目录文件 `Components/ActionPlanPreviewCard.swift`）：标题 + 工具/动作徽章 + `target`、`summary`；changes 列表按 `field` 显示 before→after（add 绿/change 橙/remove 红/unchanged 灰），敏感字段显示 masked/“sensitive value hidden”；warnings 黄色；底部 `planHash` 前 12 位等宽字体 + 帮助“再次批准前会重新校验当前状态”。
  - 按钮区：有 `actionPlan` 时只显示 **Allow Once（标题可本地化为 “Approve Change”）/ Deny / Show Page（适用时）**；隐藏 Always Allow、Always on Site、Allow Rest of Turn 和站点拒绝菜单；文本说明“仅本次且校验 planHash，最多 120 秒内有效；执行前状态变化会拒绝”。
  - 恢复卡 `recoveredApprovalBar(_:)` 对 `record.actionPlan != nil` 显示只读 preview/“Preview expired after restart — ask the agent to try again”；按钮只保留 Deny/继续（继续只恢复回合，不授权写）。
- 文案：三语 Localizable 键新增（约 18 个，包含 error 文案/卡片标签/按钮/帮助）；AX 标识 `approval.plan.card`/`approval.plan.allow`/`approval.plan.deny`/`approval.plan.hash`。

### 2.4 状态机、真值表与错误码

状态机（单次审批）：
```
idle --gate(needsAsk, enforcedTool) --build ok--> previewShown(hash H, snapshot saved)
previewShown --deny--> denied(history) --clean snapshot--> done
previewShown --allowOnce--> rehash H' != H --> denied(plan-stale) --clean--> done
previewShown --allowOnce--> rehash H' == H --> ticketIssued(TTL 120s) --resume allowedOnce--> executing
ticketIssued --consume ok--> executing(handler) --success/failure--> ticketConsumed --> done
ticketIssued --expire/stale/consumed--> blocked(error) --> done
previewShown --alwaysAllow/batch/siteGrant--> treated as allowOnce (or denied if stale); no whitelist/batch write
app restart with snapshot.actionPlan != nil --> recoveredPreviewExpired --user continue--> resume turn with note, no grant
```

| 场景 | 审批前状态 | 批准/恢复 | 结果 |
|---|---|---|---|
| 正常 allowOnce，状态未变 | H | 重算 H | 发票据、执行前 consume 成功、写入一次 |
| 批准前目标被 UI/另一个动作改动 | H | H' ≠ H | 历史 `denied (plan-stale)`；不执行；零写；模型收到 Error |
| 批准后执行前状态变化 | H | 执行前重算 H' ≠ H | ticket invalid `plan-stale`；不调用 handler；零写 |
| 同一调用重试 | consumed=true | 再校验 | `ticket-consumed`；零写；需重新审批 |
| 超过 TTL（发券后 120s 未执行） | ticket issued | 执行前校验 | `ticket-expired`；零写；重新发起预览 |
| 重启后旧快照 | snapshot.actionPlan != nil | 点击 recovered allow | 不设置恢复授权；提示重新发起；零写 |
| 旧客户端/旧快照无 actionPlan | nil | 现有恢复/审批 | 原行为不变 |
| fullAccess 或显式 allow 规则 | 不进询问分支 | 现状执行 | 不加预览/票据（保持用户显式委托）；deny 规则仍先拒绝 |
| 带预览动作请求 alwaysAllow/batch | previewShown | 强制单次 | 不写白名单/站点/批量；`plan-requires-once`（桥）或 UI 不提供按钮 |
| 参数无效（缺工作流/坏时间/空 skill/空 memory） | gate | build 失败 | `plan-invalid` 拒绝且零写，不弹无效审批 |

错误码（工具结果统一 `Error: ` 前缀）：`action-plan-invalid`、`plan-stale`、`ticket-missing`、`ticket-consumed`、`ticket-expired`、`tool-mismatch`、`plan-requires-once`、`preview-limit`（超出 changes 上限时截断 warning 而非失败；真正的输入无效才失败）。历史 decision/source：`denied (preview-invalid)`、`denied (plan-stale)`、`allowed (plan)`、`allowed (recovered preview? never)`、`denied (recovered preview)`；`ApprovalHistoryEntry.actionPlanHash` 存完整 hash 或 nil（UI 显示前 12 位）。审计导出新增可选 `actionPlanHash`（不导出 preview 文本）。

### 2.5 UI 线框（文字）

```
┌─ ToolApprovalBar ───────────────────────────────────────────────┐
│ ⚠ sideEffect   scheduleWorkflow                                 │
│   Change preview                                  plan 7f3a91c2  │
│   Target: “每日价格巡检” (existing schedule)                    │
│   ┌───────────────────────────────────────────────────────────┐ │
│   │ Repeat      daily 09:00 → weekly Mon 09:30               │ │
│   │ Inputs      store=… → “…” (masked if sensitive)          │ │
│   │ Trigger     keep existing feed trigger                   │ │
│   └───────────────────────────────────────────────────────────┘ │
│   ⚠ Workflow inputs changed since this schedule was saved.      │
│   [Approve Change]  [Deny]  [Show Page]                         │
│   Only this call; state is rechecked before execution (120 s).  │
└─────────────────────────────────────────────────────────────────┘
```

（无预览的现有工具仍显示原 `ToolApprovalBar`；带预览的工具隐藏 `Always Allow`/`Always on Site`/`Allow Rest of Turn`。）

### 2.6 性能与安全预算

- Preview 构建仅读本地 Store 内存集合与 Skill 文件元数据/内容 hash（单个 SKILL.md 通常 <100KB，最大限制 1MB；超出时只读 hash/大小，不整文件 dump）；不执行工具、不发网络、不读页面、不弹提示框。单次构建目标 <20ms；changes ≤24、每字段 ≤240 字符、summary ≤120、warnings ≤5。
- 脱敏：preview 不输出原始 `argumentsJSON`；仅输出受控字段/截断文本，`sensitive` 字段永远掩码。敏感模式（不区分大小写的 `password|passwd|token|secret|api[-_]?key|authorization|bearer|cookie|信用卡|卡号` 等）命中时 `remember` 内容只显示长度+hash；`saveSkill` 永不输出 instructions 全文；`scheduleWorkflow`/`scheduleTask` prompt 仅截断摘录。`PendingApprovalSnapshot.argumentsJSON` 仍按既有设计持久化（用户原始待批参数，旧版已有；不在本版扩大），preview snapshot 本身不含未脱敏值；日志不打印 preview 字段。
- 状态完整性：批准时重算、执行前再核验；票据内存状态仅主 actor 访问；`decodeIfPresent` 保证旧 `Conversation.pendingApproval` 可读；所有拒绝分支在 handler 调用前返回，保证零写；`ApprovalHistoryEntry` 新增字段手写 decode/encode。
- 测试预算：新定向 `approval-change-preview` ≥18 checks，约 20–40s；不新增依赖/网络；快照渲染通过 `/panel/snapshot?name=agent` 或夹具视图 `actionplanpreview` 验证。

### 2.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `ActionPlanPreviewCore`（hash/canonicalize/redact/ticket 状态机/Snapshot Codable；进 `tests/run.sh` + harness `testV0950Core`） | 旧快照缺 actionPlan 解码 nil；fake timestamp 下 allow/stale/expired/consumed/tool-mismatch 全部码；hash 对参数/状态变化敏感、对 JSON key 顺序稳定；脱敏模式命中/不命中；preview 截断上限 |
| Service | `ActionPlanPreviewService` 四个 builder + fingerprint + ticket store | harness 或 E2E：四个工具 preview 字段正确（workflow/existing schedule、task timezone、skill exists/risk hash、memory duplicate/scope）；参数错误 -> plan-invalid 零写；批准前改 store -> stale |
| Store/接线 | `AgentSessionStore` gate/requestApproval/resolveApproval/恢复/执行前 beginExecution；`PendingToolApproval`/`PendingApprovalSnapshot`/`ApprovalHistoryEntry` 可选字段 | E2E 真 loop（假模型）：`scheduleWorkflow`/`saveSkill`/`scheduleTask`/`remember` 各弹预览；批准写一次；stale 零写；重复消费/stale/重启恢复均零写；fullAccess 旧流程不变；deny 规则仍优先 |
| UI | `ActionPlanPreviewCard` + `ToolApprovalBar` 条件按钮/恢复卡/三语/AX | 离屏快照或夹具 `actionplanpreview` 检查变化行/按钮隐藏/敏感掩码；AX 按钮标识存在；UI 不裁剪（600×? 外出滚动） |
| 桥/文档 | `/agent/approvals` 扩展 + DEBUG preview/state/reset；BRIDGE/ep/check-routes；审批历史 UI/审计可选 hash | 桥响应含 preview/planHash；`alwaysAllow` 在 enforced tool 上 `plan-requires-once`；路由检查通过；历史 JSON 含 actionPlanHash |
| 定向 E2E + 回归 | 新 `tests/approval-change-preview-e2e.py` 登记 `approval-change-preview`；回归 `approval-explain`、`approval-history-audit`、`agent-tool-toggle`、`v0949-features` 相关、审批恢复/DPP 动作 | 新定向 ≥18、全过；旧审批/恢复/DPP 回归全绿；Debug 构建 0 error |

**依赖与批次**：先 Core+Service+preview 桥（批 1，可单独 harness/桥验证）；再接 gate/ticket/恢复与 UI（批 2，最易触碰回合路径，需回归审批+恢复）；最后四工具 builder 调真与 E2E（批 3）。依赖 `ApprovalPolicyStore`/`PendingToolApproval` 现有字段；不阻塞其他条目。

### 2.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 预览/票据误伤正常审批或让 Agent 卡死 | 只对 4 个 enforcedTools 且仅询问分支生效；builder 失败明确 `Error:` 让模型看到；票据/恢复失败不挂 continuation（resume denied）；保留 kill switch？默认无新用户偏好，必要时用常量集合缩减为 2 个工具（见裁剪） |
| 状态变化被漏检（hash 输入不全） | fingerprint 包含所有影响写入结果的状态与规范化参数；approval 时+执行前双检；hash 核心 harness 矩阵覆盖；builder 与 handler 共享校验 helper（抽到纯 core/service 避免漂移） |
| 敏感值通过 preview 泄漏 | preview 只放脱敏字段；不把 raw args 复制进 preview；对 `remember`/prompt 做模式脱敏+截断；saveSkill 不放全文；快照/日志校验 |
| 恢复语义回归（旧会话） | 新字段 Optional decodeIfPresent；`actionPlan == nil` 完全走旧 `resolveRecoveredApproval`；E2E 显式覆盖旧快照/新快照两条 |
| fullAccess 用户被意外打断 | 不改 fullAccess 分支；文档明确“预览仅存在于询问分支”；评估 `ensure_full_access()` 不受影响 |
| 批量/站点授权绕过票据 | enforcedTools 永不进入 `turnApprovalPatterns`；`resolveApproval` 防御性忽略 batch/siteGrant；E2E 测桥传 `allowTurn/alwaysAllow` 被拒 |

---

## 3. ③ 浏览器 + Agent 融合 F-22：Snapshot 作用域、ref 生命周期与稳定定位（M–L）

### 3.1 用户场景

Agent 在一个长页面里想只看当前视口、只看整页，或只读某个弹窗/表格/iframe 子树；现在 `getPageSnapshot` 永远用启发式主内容 + 全页可交互元素，iframe 子树也只能整帧读。页面一旦导航、用户接管、或 Agent 点了按钮，旧 `eN` ref 仍可能解析到新节点（ref 编号被重用），模型误点；同一控件也没有稳定的唯一性提示，模型只能反复猜 selector/文字。F-22 让快照有明确作用域，ref 带页面代际并在失效时给出明确原因，只有唯一可证时才给稳定 locator。

### 3.2 现状依据（2026-12-22 `main` `5d15d034` 复核）

- **EXISTS** 快照参数/实现：`Features/Agent/BrowserToolProvider+Definitions.swift:14-21` `getPageSnapshot` 支持 `maxChars/maxElements/refresh/frame`；`BrowserToolProvider+PageTools.swift:49-98` 执行，`frame` 分支 `:51-61` 直接 `__desireSnapshot`（不进主框架缓存）；默认缓存 `:14-30`。
- **EXISTS** JS：`UserScripts/dom-tools.js:325-443` `__desireSnapshot` 打分主内容、visible 控件、`eN` ref、viewport 信息；`:385-388` 每次快照先清旧 `data-desire-ref`；`:394-427` 仅按 `maxElements` 截断，不按 viewport/子树过滤；`getFormFields` `:932-964` 另发 `fN` refs；`__desireResolveEl` `:90-117` 只按字符串查 DOM，找不到返回 null（上层只报 Element not found，无 stale 原因）；深查询覆盖 open shadow DOM/同源 iframe（`:764-800`）。
- **EXISTS** 缓存/失效：`PageObservationCache.swift:14-75` key 只有 `maxChars/maxElements/ignoreSels`，无 scope/root/frame；`PageObservationCore.swift:16-28` 8s TTL + URL 比对；`BrowserToolProvider+Execution.swift:199-213` 副作用工具 `needsVerify` 后 `invalidate`；`PeekCenter.swift:110-179` 接管锁定/解锁、`SurfaceLock` 标签锁，但未触发 ledger/cache 失效。
- **MISSING** `scope`/`rootRef`/`scope` 结果元数据；**MISSING** 代际绑定 ref/ledger/明确 stale 原因；**MISSING** stable locator 唯一性校验；**MISSING** frame 子树以 ref 为根（现 `frame` 只按 frame 参数整帧跑）；**MISSING** 接管/解锁失效 hook。

### 3.3 设计契约

- 纯逻辑新增 `Features/Agent/PageSnapshotContractCore.swift`（Foundation-only，进 harness）：
  - `Scope { document, viewport, fullPage, subtree }`（JSON `document|viewport|full_page|subtree`），默认 `.document`。
  - `RefToken` 解析/格式化：`e<digits>@g<digits>` / `f<digits>@g<digits>`；`RefRecord { token, kind(e/f), generation, frameKey, scope, locator? }`；`PageRefLedger` 纯状态：`beginGeneration(webViewKey, url, cause) -> generationID`、`record(snapshotRefs)`、`validate(token, expectedFrame:?) -> Result<RefRecord, StaleReason>`、`invalidate(cause)`；`StaleReason { legacyRef, invalidFormat, wrongKind, generationReplaced, navigation, sideEffect, takeover, frameMismatch, unknown, snapshotTruncated }`。
  - `ScopePlan` 校验：`scope=subtree` 必须 `rootRef`；`frame` 与 `rootRef` 的 `frameKey` 必须一致（subtree 根属于目标 frame；主框架 ref 不能做 frame 子树根）；`maxChars` 限制 [500,40000] 默认 12000；`maxElements` 限制 [1,120] 默认 60；非法返回 `invalid-scope`/`invalid-limit`/`stale-ref`。
  - `SnapshotTruncation`: 文本截断/元素截断标志；`locator` 字段校验：仅 ASCII/Unicode 截断长度 ≤120、无控制字符、非空；locator 不在当前 generation 该根内唯一则不带出。
- 工具 schema（只扩 `getPageSnapshot`，不新增工具名）：
  - 新增 `scope?: "document"|"viewport"|"full_page"|"subtree"`（默认 document）；
  - 新增 `rootRef?: string`（仅 subtree 必填；也允许配合其他 scope? 限制：仅 subtree 有效，其他传了返回 invalid-scope）；
  - 现有 `frame?: string`、`refresh?: bool` 保留；
  - description 更新：ref 示例 `e12@g42`；说明 scope、`rootRef`、返回 `locator` 仅唯一时出现、stale 后需重新 `getPageSnapshot`。
- 执行流程：
  1. Swift 解析参数与 scope plan；若 `subtree`，先向 ledger 校验 `rootRef`（当前 generation、同 frame、kind e/f? 允许 f? 根一般 e；限制 e/f 均可但必须在当前 frame 的 ledger 中）并取 frame key；若失效返回 `Error: stale-ref (<reason>) — call getPageSnapshot again`。
  2. 需要新快照（refresh 或缓存不命中）时：ledger 为本次快照分配新 generation（`gN` 按 webView 单调递增，跨导航继续递增；导航时先 invalidate）；传 `generation`、`scope`、`rootRef` 给 JS `callAsyncJavaScript`；JS 只在目标 frame 的 document 内按 scope 取根/过滤，输出 `schema:"desire-page-snapshot/2"`：
     ```
     { schema, generation, title, url, scope:{kind, root?:token, frame?:..., modifiedByScope?},
       viewport:{width,height,scrollX,scrollY},
       text, truncation:{text:bool,elements:bool,reason?},
       elements:[{ref:"e1@g42", tag, text, view:0|1, checked?, locator?:string}],
       counts:{elementsConsidered, elementsReturned} }
     ```
     JS 用 `data-desire-ref`（值=完整 token）以便动作定位；每次新快照先清当前 frame 的旧 ref attributes（跨 frame 各自清，避免误清另一 frame 的 refs？由于 ledger generation 按 webView 全局，如果只看 frame 快照，主框架旧 refs 应失效吗？设计：**任何新快照都使该 webView 旧 generation 失效**，并清空新快照目标 frame 内的旧 ref 属性；为防旧 ref 在另一 frame 残留，JSSwift 失效时调用 JS 清所有 frame/深穿透 `data-desire-ref` 或 ledger 拒绝旧 token，因此即使属性残留也不能用。简单：Swift ledger 只认新 generation，旧 token 一律拒绝；JS 清当前文档/目标 frame 属性即可）。
  3. 快照返回后 Swift 解析 JSON（`JSONSerialization`），把 refs 记录到 ledger（generation=本次，frameKey，token，locator）；更新 `PageObservationCache`（key 增加 scope/rootRef/frame/generation? 缓存条目本身带 generation/ledger; 命中缓存时返回原 JSON 并附 `[observation reused: …]`；只有 ledger 当前 generation == 缓存 generation 才可命中。新生成快照会使旧 generation 失效，所以旧缓存不可再用，等价于 refresh 行为；若同一 generation 内重复请求才复用）。
  4. 返回结果中附 DPP 提示保持现有逻辑（PageTools 已处理）。
- JS 作用域语义：
  - 根解析：
    - `document`（默认）：现有主内容打分 root（`article/main/...` 或 body）+ 所有可见交互元素（backward-compatible）。
    - `full_page`：`document.body` 为文本根（忽略 ignoreSels），爬取整页可见控件（不因视口排除；与 `document` 区别是不做内容打分）；结果可大但按 maxChars/maxElements 截断并标 `truncation`。
    - `viewport`：只考虑与当前视口矩形相交（`rect.bottom>0 && rect.top<innerHeight && rect.right>0 && rect.left<innerWidth`）的文本节点父块与可见控件；文本用 TreeWalker 收集相交可见文本块（自身/父级 `checkVisibility` 或 getBoundingClientRect），去重/规范化；不包含视口外内容；返回 `viewport` 原样。
    - `subtree`：以 `rootRef` 对应元素为根（支持 open shadow、同源 iframe 内的 rootRef：JS 按 token 深查询该 frame document），文本为该元素子树可见文本（忽略 ignore），控件为该子树内可交互元素（考虑遮挡? 保持可见性规则）。不允许 rootRef 是 body/html? 允许（等价 full_page）但无妨；若 rootRef 不在当前 frame → `stale-ref(frame-mismatch)`。
  - 文本提取：`document` 保持现有算法；其他 scope 用可见文本遍历（块边界换行）后规范化；所有 scope 统一按 `maxChars` 截断并追加 `…[truncated]`，同时设置 `truncation.text = true`（兼容现有字符串尾注）。元素按 `maxElements` 截断设置 `truncation.elements=true` 和 `counts`。
  - controls 过滤保持原有 visible/尺寸/`isIgnored`；`viewport`/`subtree` 同样过滤；ref 仅给本次返回的 elements 编号 `e1@gN` 递增。`getFormFields` 同样接受/携带 generation（Swift 分配/使用当前 generation；若没有当前快照则创建新 generation？设计：调用 `getFormFields` 时由 Swift `ensureGeneration` 当前快照代际，若无则分配 new generation 并使旧 ref 失效；JS 返回 `f1@gN`；工具描述同步）。
  - stable locator：对每个返回元素，按优先级尝试：
    1. 有 `id` 且 `document.querySelectorAll('#'+CSS.escape(id))` 在该 frame document 内恰好 1 个（深穿透? locator 只在主文档/目标 frame 的 light DOM 内唯一；若元素在 shadow root，用宿主选择器不可能稳定；默认省略 shadow 内 locator，避免伪造）。
    2. `data-testid` / `data-test-id` 唯一（同 tag 或全局唯一? 用 `[data-testid="..."]` 在 document 内唯一）。
    3. `name` + 同 tag 唯一（如 `input[name="email"]`）；对无 name 的 button 不生成。
    4. `aria-label` + 同 tag 唯一（如 `button[aria-label="提交"]`）。
    值需 CSS 字符串转义（使用 JSON 字符串转义+选择器属性引号安全；禁止含 `]`/引号未转义）；若同一元素多个候选均唯一，取最高优先级；无唯一候选则 `locator` 省略。**不**用文本内容/`value`/placeholder 生成 locator。
  - 不读取 input value（`getFormFields` 现有会读 value，保持原有边界；F-22 快照不新增 value 读取）。
- Swift 失效 hook：
  - `PageObservationCache.invalidate(webView:)` 同时调用 `PageSnapshotLedger.shared.invalidate(webViewKey/cause:)`；`invalidateAll` 同理。
  - 调用点：
    - 副作用工具执行后（`BrowserToolProvider+Execution.swift:212-213`）→ `sideEffect`。
    - 导航：在 WebView/Tab 导航开始/didFinish 或 URL 变化时？现有 cache 只用 URL 比对；ledger 需要显式 invalidation：可在 `PageTools` 每次取快照前比较当前 URL 与 ledger url，不一致 → 自动 `navigation` 失效并分配新 generation；另外在 `BrowserToolProvider` 现有导航 delegate 路径/`Tab` 事件处调用 `PageSnapshotLedger.invalidate(webView, cause:.navigation)`，确保在新快照前旧 ref 已失效。
    - 用户接管：`PeekCenter.present()` 锁定 tab 时 `invalidate(tab.browser.webView, cause:.takeover)`；`PeekCenter.resolve` 解锁后也 `invalidate(..., cause:.takeover)`；`SurfaceLock.lock(tab:)`/`unlock(tab:)` 可统一发通知/调用 ledger（避免 UI 其它接管入口漏掉）。
  - 所有使用 ref 的工具：`click`/`fill`/`select`/`setChecked`/`scrollIntoView`/`drag`/`hover`/`getElementHTML`/`clickAt` 不涉及 ref 等；在 JS 解析前先由 Swift（或 JS 内虚拟层）校验 token 代际。最稳妥：在 `BrowserToolProvider` 公共 `resolveRef`/JS `__desireResolveEl` 入口把 token 验证放入 JS（`window.__desireRefGeneration` / Swift 传 expected generation）；但 JS 无法知道 Swift 失效状态。做法：所有带 `ref` 的工具在执行前调用 Swift `PageSnapshotLedger.validateRef(token, frame: targetFrame)`；无效直接返回 `Error: stale-ref (<reason>)`，不再调用 JS。找到 `ref` 架构：工具 handlers 在 DOMTools/PageTools 各处。计划新增共享 Swift helper `validateRefArgument(args, webView, frame)` 在 `BrowserToolProvider` 层调用；若某工具既有 ref 路径无法统一，至少在 `callAsyncJavaScript` JS 内部解析前经 Swift 检查（不是所有调用经过统一入口，需实现时逐一列出 ref 读取点并用 `rg` 全覆盖）。验收为保证 ref 相关工具无遗漏（harness/静态 grep 清单或集中 helper）。
- 桥/调试：
  - 无新增生产桥端点；DEBUG 新增 `POST /diag/page-snapshot`（或复用 `/diag/tool-chain`）允许 `{action:"snapshot"|"action"|"invalidate"|"state", scope?, rootRef?, frame?, maxChars?, maxElements?, refresh?, tool?, args?}`，返回 JSON + `ledgerState`；不改变生产端点。`/diag/tool-chain` 可用于 E2E，但 tool-chain 内部调用工具时是否走同一 ref 校验？需要确保 `runToolChain` 走统一 execute 路径（复用 gate/validation）；若只读调用可直通，ref 校验也应走 helper。
  - 更新 `docs/BRIDGE.md` DEBUG 端点说明；`check-routes.py` 扩展源（AutomationServer+V0950.swift）同步。
- UI：无新增窗口；工具结果中的 scope/truncation/locator/stale 文本即可被 Agent 使用；可考虑 `getPageSnapshot` 工具卡展示无需 UI。可发现性更新工具描述/系统提示词（`AgentPromptBuilder.swift:147-148` 提到旧 ref 语义需改？那里只说 fresh snapshot，可补 generation 提示；`ToolScopeCore`/capability 页自动来自 toolDefs）。

### 3.4 状态机、真值表与错误码

代际状态机：
```
(empty) --snapshot→ G1(valid) --snapshot→ G2(valid; G1 stale: generation-replaced)
G1 --sideEffect/navigation/takeover→ invalid(cause) (no current valid refs)
G2 --cached reuse(same gen)→ G2(valid, age note)
ref action(Gn) before invalidation -> allowed + canonicalized token
ref action(Gn) after invalidation -> Error: stale-ref (<cause>) zero action
ref action(bare eN) -> Error: stale-ref (legacy-ref) zero action
```

| 参数/页面状态 | 行为 | 结果 JSON/错误 |
|---|---|---|
| `scope` 省略 | document | 与旧版兼容 + 新 generation/schema/truncation/locator 字段（旧键保留） |
| `scope=document/full_page/viewport` 带 `rootRef` | invalid-scope | `Error: invalid-scope — rootRef is only valid with scope=subtree` |
| `scope=subtree` 缺 rootRef | invalid-scope | `Error: invalid-scope — subtree requires rootRef` |
| subtree rootRef 无效/旧代/别的 frame | stale-ref | `Error: stale-ref (legacy-ref|generation-replaced|snapshot-replaced|frame-mismatch|unknown)`，零 DOM 操作 |
| frame 参数解析失败 | 现有错误 | 保持现有 frame 错误文案 |
| `maxChars`/`maxElements` 越界 | clamp 到合法范围或 invalid-limit? 选 clamp? 规划：越界返回 `invalid-limit` 避免静默截断惊讶；实现时可对标现有工具宽松 clamp。默认拍板：`maxChars` clamp [500,40000]，`maxElements` clamp [1,120]（不报错，但结果 `truncation` 反映）；非数字/负数 → invalid-limit |
| 页面导航后使用旧 ref | stale-ref | `navigation` |
| 副作用动作后使用旧 ref | stale-ref | `sideEffect` |
| 接管/解锁后使用旧 ref | stale-ref | `takeover` |
| 连续两次 snapshot 后用第一次 ref | stale-ref | `generation-replaced` |
| 缓存命中 | 返回缓存 JSON + age note，generation 不变 | 不重新分配代际/不改变 ledger |
| 元素无唯一稳定候选 | locator 字段省略 | JSON 无 `locator`（不是空串） |
| 元素有 shadow root 内候选 | locator 省略（或仅唯一宿主? 默认省略） | 不伪造穿过 shadow 的选择器 |

错误码：`stale-ref`、`invalid-scope`、`invalid-limit`、`invalid-ref`、`frame-mismatch`、`truncated`（布尔标志，不是错误）、`page-unsupported`（既有 frame/DPP 语义保持）。工具失败统一 `Error: ` 前缀；`stale-ref` 文案指引重新调用 `getPageSnapshot`。

### 3.5 UI 线框（文字）

无新面板；展示为工具输出变化：

```
getPageSnapshot {scope:"subtree", rootRef:"e5@g7"} →
{
  "schema":"desire-page-snapshot/2",
  "generation":"g8",
  "scope":{"kind":"subtree","root":"e5@g7","frame":"0"},
  "truncation":{"text":false,"elements":false},
  "counts":{"elementsConsidered":42,"elementsReturned":12},
  "text":"…",
  "elements":[
    {"ref":"e1@g8","tag":"button","text":"保存","view":1,"locator":"#save-btn"},
    {"ref":"e2@g8","tag":"button","text":"取消","view":1}
  ]
}
```

### 3.6 性能与安全预算

- JS 快照：单次 O(可见 DOM 节点数 + 元素数×locator 候选查询)；locator 候选查询必须限制：只对已选出的 ≤maxElements 元素，且每个最多 4 次 `querySelectorAll`（总 ≤ maxElements×4 = 480 次；大页面可能重；可先测 `id`/`data-testid` 快路径），设 100ms 预算、超时降级为省略 locator（不失败）。TreeWalker viewport/subtree 文本 O(nodes) 线性；不重复扫描 shadow 根超过两次。
- 快照 JSON 输出上限：`maxChars` ≤40000 + elements 元数据 ≤120×~200 bytes + overhead < 128KB（桥/工具截断保护沿用）；缓存每 webView 原 4 keys→新增 scope/root/frame/generation 后 key 维度增加，仍限制每 webView 4 条条目；缓存存储 text 字符串 ≤原有上限。Ledger 内存：每 webView 仅当前 generation + 上一次 generation 记录（refs ≤120）；失效时清空；不持久化；无文件/网络/进程间通信。
- 安全：不读取 input `value`、密码字段值、cookie、localStorage、剪贴板；`text` 只来自可见文本（仍按现有可见/ignore 过滤）；locator 不使用 value/文本；stale 拒绝发生在任何 DOM 事件/JS 执行前（Swift 先验）；scope 解析限定目标 frame document 与 rootRef 所属 DOM，不跨 frame 任意访问；不新增依赖；不改 DPP。

### 3.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `PageSnapshotContractCore`（Scope/RefToken/ledger/stale reason/truncation/locator 校验；进 harness） | token 格式/解析；generation 递增/替换；sideEffect/navigation/takeover/legacy/frame-mismatch 码；scope 校验；locator 禁止控制字符/超长；旧版 JSON 字段兼容 |
| JS | `dom-tools.js` `__desireSnapshot` 新参数/三种新 scope/generation token/locator 唯一性/truncation；`__desireGetFormFields` generation；`__desireResolveEl` 支持 token | 直接 JS E2E（通过灯塔夹具页 8877 或 hermetic 测试页）：document/viewport/full_page/subtree 文本/元素边界；iframe 子树 root；shadow DOM；字符串/特殊字符；locator 唯一/歧义省略；无 value/secret 泄漏 |
| Swift/Store | ledger/缓存 key/失效接线（Execution、PeekCenter、SurfaceLock、导航 URL 比对）；ref 工具校验 helper 全覆盖；`PageTools` scope 透传/解析/错误 | E2E：snapshot A -> click ref 成功；snapshot B -> 旧 ref `generation-replaced`；navigation/sideEffect/takeover 后旧 ref `stale-ref`；frame rootRef 校验；结果回 `schema/generation/scope/truncation/counts` |
| 桥/文档 | DEBUG `/diag/page-snapshot` 或 tool-chain 兼容；`docs/BRIDGE.md`；工具描述/提示词更新；无新工具名 | route 检查通过；`/agent/tool-catalog` 工具数不变；旧测试中硬编码 ref 的夹具改从快照结果取（如 `tests/dpp-e2e/serve_daemon.py` 仅测试夹具描述） |
| 定向 E2E + 回归 | 新 `tests/page-snapshot-scope-e2e.py` 登记 `page-snapshot-scope`；回归 `v0948-features`/DPP snapshot/`click-ledger`/表单填写相关 | 新定向 ≥18、全过；旧 snapshot/DPP/点击/填表回归全绿；无新工具名检查通过 |

**依赖与批次**：Core+JS（批 1）→ Swift ledger/缓存/失效（批 2）→ ref 全工具校验与 E2E（批 3）。依赖现有 `dom-tools.js`/`PageObservationCache`/`PeekCenter`；不影响 A-21（工具名不变，但 prompt 中 ref 示例需同步）。F-21 留候补。

### 3.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| ref 格式改变破坏旧脚本/E2E/模型习惯 | 只影响 Agent 工具输出；更新 toolDefs 描述/提示词/文档与唯一硬编码夹具；裸旧 ref 返回清晰 `legacy-ref` 提示并可重新快照；版本回退只需恢复旧 JS/描述（无持久化格式变更） |
| 作用域文本算法复杂导致输出质量/截断错误 | document 保持原算法不动；viewport/subtree/full_page 用统一可见文本遍历，严格 clamp+truncation 标志；以合成页面覆盖边界（iframe/shadow/空页/超长文本/隐藏元素） |
| 失效事件漏 hook（某处导航/用户接管） | 每次 snapshot 前 URL 对照兜底；集中失效函数供 Execution/Peek/SurfaceLock/导航调用；E2E 覆盖导航、接管、解锁、副作用 4 类；ref helper 全覆盖审计 |
| locator 不唯一/选择器注入 | 每个候选用 CSS.escape/属性安全转义，验证在当前 frame 根内恰好 1 个才输出；影子 DOM 默认省略；超时省略不失败；合成测试覆盖引号/`]`/重复 id |
| 性能退化 | 仅对返回元素做 locator 候选查询，加 100ms 总预算降级；缓存 key 限制条数；view 文本 TreeWalker 单次遍历；E2E 性能用例大页 <阈值 |

---

## 4. ④ 自动化 W-22：定时任务/工作流时区编辑与批量偏移（M）

### 4.1 用户场景

用户在不同时区工作，定时任务/工作流需要按“北京 09:00”或“纽约 09:00”运行。现有内核已支持任务时区（`ScheduledTask.timeZone` 与 `TaskCalendar`），但设置页任务卡只显示只读时区徽标，工作流排程 Sheet 完全没有时区选择，下一次运行预览也永远写“local time”；用户要改时区只能自己从桥调用 `/agent/tasks/timezone`，也无法对多个任务统一改时区或错峰平移。

### 4.2 现状依据（2026-12-22 `main` `5d15d034` 复核）

- **EXISTS** 内核/桥：`AgentScheduler.swift:74-76` `ScheduledTask.timeZone: String?`；`:1747,1782,1850` 用 `TaskCalendar.calendar(forTimeZone:)` 计算到点/下次；`:1870-1875` `setTimeZone(_:for:)`；`TaskCalendar.swift:9-26` 解析非法回退本机并返回 valid；`AutomationServer.swift:1277` `POST /agent/tasks/timezone`；`AutomationServer+AgentData.swift:267-270` 列表返回 `timeZone/timeZoneValid`；`:433,557,583,600` 支持创建/更新时传时区。
- **PARTIAL** 工作流排程模型：`AgentScheduler.swift:577-608` `scheduleWorkflow` 更新既有任务时保留 `timeZone`（不覆盖），新任务默认 nil；`BrowserToolProvider+Definitions.swift:678-692` `scheduleWorkflow` schema 无 `timeZone` 参数（`scheduleTask` 已有，见 `:656-667` + `DOMTools.swift:2927-2933`）。
- **MISSING** UI：`WorkflowScheduleSheet.swift:4-17` 只有 mode/everyMinutes/hour/minute/weekday/monthDay/onceAt/overrides，无 timezone state；`:150-157` 下次运行直接 `WorkflowScheduleRecurrenceCore.nextRun(after:spec:)`（默认 `.current` calendar）并标 “(local time)”；`:209` Save Schedule 不传时区。`AgentTasksView.swift:1283-1291` 只读显示时区徽标，无编辑入口；`AgentSettingsSection.swift:2703-2719` 任务列表没有时区编辑。
- **MISSING** 批量改区/偏移预览/应用/撤销；`TaskConfigHistoryCore.swift:54,173,277,344` 已有配置历史时间线可作状态指纹参考（不直接改它）。

### 4.3 设计契约

- 纯逻辑新增 `Features/Workflows/ScheduleTimeZoneCore.swift`（Foundation-only；进 harness）：
  - `ResolvedZone { identifier: String, valid: Bool, isLocal: Bool }` 复用 `TaskCalendar.resolvedTimeZone`，但提供 `normalizeIdentifier(_:) -> String?`（仅接受 `TimeZone(identifier:)` 规范 id；空/nil = local）与常用时区列表（本机 + UTC + 常见 Asia/Shanghai/Asia/Tokyo/America/New_York/America/Los_Angeles/Europe/London/Europe/Berlin 等；UI 允许搜索全量 `TimeZone.knownTimeZoneIdentifiers`，但 core 校验不受列表限制）。
  - `Spec` 复用 `WorkflowScheduleRecurrenceCore.Spec`（同一套 5 模式校验/nextRun），`PlanRequest { taskIDs: [UUID], timeZone: String??（nil=不改，.some(nil)=改回本机）, shiftMinutes: Int? }`，但为简单 CB 接口用 `setTimeZone: Bool, timeZone: String?, shiftMinutes: Int?`。
  - `Change` per task: `taskID, name, oldTimeZone, newTimeZone, oldRecurrenceText, newRecurrenceText, oldNextRun: Date?, newNextRun: Date?, action: "update"|"skip", reason?: String`；`Plan { planID, planHash, items, counts, createdAt }`。
  - 偏移规则（与 0.3 默认一致）：
    - `shiftMinutes` 必须是 5 的倍数，范围 -720...720（否则 `invalid-shift`）；`timeZone` 若提供且非法 IANA 返回 `invalid-timezone`（不是静默回退本机）；`setTimeZone && shiftMinutes == nil` 只改时区；`shiftMinutes != nil && !setTimeZone` 保持原时区。
    - `everyMinutes`：只允许 `setTimeZone`（时区对间隔任务无意义？其实间隔任务不依赖时区，修改无显示影响；允许改但 next-run 不变；若只请求 shift -> `shift-unsupported` skip）；`daily`: 分钟数 ± shift，mod 1440（23:30+60→00:30）；`weekly`: minutes-of-week = (weekday-1)*1440 + h*60 + m ± shift，mod 10080（可能 weekday 变化）；`monthly`: minutes-of-day ± shift 必须仍落在 [0,1439]，否则 `day-carry-unsupported` skip（不跨月/跨日）；`once`: 绝对时间 `at + shift*60`，若结果 ≤ now → `once-in-past` skip；若 shift nil 仅改时区，once 是绝对时刻不变（时区不影响）。`daily/weekly/monthly` 计算 `nextRun` 用 `TaskCalendar.calendar(forTimeZone: newZone)`；`once` direct。
    - `timeZone` 变更后下次运行预览用新 calendar；迁移 DST 由 Calendar 自动（春缺/秋重由 Foundation 解析；核心只负责时间字段偏移，不重建 UTC 时间戳）。
    - 校验后的 recurrence 复用 `WorkflowScheduleRecurrenceCore.validate` / `Interval` 规则；舍入保持 minute/hour 字段。
  - `applyPlan` 也需要 core 纯计算输出 `[TaskEdit]`（taskID, recurrence?, timeZoneUpdate: (set: Bool, value: String?)?），Store 应用前验证所有选中项仍是 `update`；`planHash` 绑定 `items(valid selected IDs)+old task fingerprint（id/recur/isTime/fingerprint of recurrence/timeZone）+requested shifts`。
  - 撤销：`ScheduleBatchUndo { token UUID, edits: [TaskEditSnapshot], createdAt }` 内存保留最近一次；apply 返回 undoToken；`undo(token)` 恢复这些 task 的 recurrence/timeZone 并 save 一次；若期间任务被删除/改名/修改（指纹变化）→ `undo-stale` 拒绝（不覆盖新改动）；app 重启后不可撤销（按钮隐藏）。UI 确认应用后展示短暂 Undo 按钮/条。
- Store/API：
  - 扩展 `AgentScheduler`：
    - `func scheduleWorkflow(_ workflow:, recurrence:, trigger:..., inputs:..., timeZoneUpdate: ScheduleTimeZoneUpdate? = nil) -> ScheduledTask?`，`ScheduleTimeZoneUpdate { set: Bool, value: String? }` 或带 `applyTimezone: Bool`；更新已有任务时只有显式 set 才写 timeZone（保留旧值）；新增任务支持 set；现有调用保持默认不变。`BrowserToolProvider` 的 `scheduleWorkflow` 解析可选 `timeZone`（空串=本机？可不支持清空；传有效 string 则 set true；无效返回 `Error: invalid-timezone` 不排程）并传 `ScheduleTimeZoneUpdate(set: true, value:)`；schema 加可选 param。
    - `func applyScheduleEdits(_ edits: [TaskEdit], now:)` 单次 `save()`，返回 undone record；
    - `func undoLastScheduleBatch(token:) -> Result<Int, Failure>`。
  - Workflow UI: `WorkflowScheduleSheet` 读取 `existingTask?.timeZone` 初始化；新增 Picker "Time zone" 选项 `This Mac (…)` + 当前/常用/搜索全量? SwiftUI Picker 全量 IANA 可滚动 search? 用 `Menu` + TextField 搜索或简单 Picker 分组；建议组件 `TimeZonePickerRow`（可在 sheet 内 private，高度限制）显示 current resolved 及 valid；选“本机”传 nil；保存调 `scheduleWorkflow(..., timeZoneUpdate: .init(set:true,value:selected))`；预览行用 `WorkflowScheduleRecurrenceCore.nextRun(after:spec:calendar: TaskCalendar.calendar(forTimeZone:selected))` 并显示 zone id（如 `Asia/Shanghai`）而非 “local time”；非法已存值显示黄色“未知时区，按本机运行”并允许修正。
  - Task card edit: `AgentTasksView` 任务时区徽标加 `.onTapGesture`/Button（仅展示时区按钮）弹 `TaskTimeZoneSheet`（或 inline Menu）提供本机/常用/搜索 IANA，保存调用 `AgentScheduler.shared.setTimeZone`；sheet 使用 `DesireSheetScaffold`；显示修改后 next run 预览（用 `TaskCalendar.upcoming(rule:after:count:1,calendar:)` 现有 helper）。如果不想新增 sheet 文件，Menu 足够但全量 IANA 搜索体验差；规划一个轻量 `ScheduleTimeZonePicker` 组件放 `Features/Workflows/`，WorkflowSheet 与 Task sheet 共用。
  - Batch UI: 在 Agent 任务设置页标题/工具栏加 “Offsets / Time Zones…” 按钮打开 `ScheduleBatchSheet`（DesireSheetScaffold，width 680 height 620）：
    - 顶部操作：`Time zone` picker（保持/本机/搜索 IANA）+ `Shift local time` 步进器/选择（不改/±15/±30/±60/±120 分钟，允许自定义 5 的倍数）; 任务列表多选（全选/按名称筛选可选）；实时调 core 预览每行显示 old→new next run、跳过原因；footer Cancel / Apply N changes；应用后返回列表并显示 Undo banner（token 内存）。
    - 批量为纯 UI 直调 Store（不需要桥）；桥提供 E2E 预览/应用/撤销。
  - Bridge:
    - `POST /agent/schedules/timezone/preview` `{taskIDs:[uuid]?|names?([string])? , timeZone?:string|null, shiftMinutes?:int}` 返回 `{ok,planID,planHash,items,counts}`；`timeZone` 省略=不改，需区分清空本机：用 `setTimeZone:bool` + `timeZone:string?` 明确。定义 param `setTimeZone?:bool`, `timeZone?:string`, `shiftMinutes?:int`。`taskIDs` 为空返回 `no-targets`。
    - `POST /agent/schedules/timezone/apply` `{planID,planHash,selectedTaskIDs?}`（缺省全部 valid item；含跳过项报错 `invalid-selection`）→ 应用并返回 `{ok,updated,skipped,undoToken}`；
    - `POST /agent/schedules/timezone/undo` `{undoToken}` → `{ok,restored}`；
    - 既有 `/agent/tasks/timezone` 保持；`/agent/tasks` 列表已有 timeZone/timeZoneValid。
    - 新端点进 ep/BRIDGE/check-routes；DEBUG 可选 `/diag/schedules/timezone/state` 无必要，桥够用。
- 可发现性：`scheduleTask` 已有 timeZone 描述；`scheduleWorkflow` 新增参数描述；tool 描述更新；本地化新增约 25 键三语（时区、搜索时区、本机、偏移、下次运行、跳过原因、Undo、错误文案等）；AX 标识 `workflow.schedule.timezone`, `task.timezone.edit`, `schedule.batch.sheet`, `schedule.batch.apply`, `schedule.batch.undo`。

### 4.4 状态机、真值表与错误码

批量操作：
```
idle --open batch(select tasks + request)--> previewing --preview ok--> preview(planID/H)
preview --change request--> previewing
preview --apply(selected valid IDs)--> applying --all current fingerprints match--> applied(undo snapshot, token)
preview --apply(any stale/invalid)--> rejected (plan-stale/invalid-selection) zero write
applied --undo(token)--> restored (if fingerprints unchanged) | undo-stale (zero write)
preview/plan expire TTL 600s -> plan-not-found/plan-expired
```

| 输入 | 旧状态 | 结果 |
|---|---|---|
| `setTimeZone=false` + shift 60，daily 09:00 | daily(9,0) | 新 daily(10,0)，下次运行按原时区 calendar 10:00 |
| shift 60，daily 23:30 | daily(23,30) | 新 daily(0,30)（mod 1440），next run 次日 00:30 |
| shift 60，weekly Sat 23:30 | weekly weekday=7 | 新 weekly weekday=1 Sun 00:30（mod 10080） |
| shift 60，monthly 28 23:30 | monthly day28 23:30 | 跳过 `day-carry-unsupported`，零改该行 |
| shift 60，once 旧时间未来 | once 10:00 | 新 11:00；若已过 → 跳过 `once-in-past` |
| 只改时区 Asia/Shanghai，daily 09:00 | 本机 | recurrence 字段不变；timeZone="Asia/Shanghai"；next run 按上海 09:00 显示（UTC 时刻可能变） |
| timeZone="Mars/Base" | 任意 | `invalid-timezone` 整个请求失败，零写 |
| selectedTaskIDs 包含 skip 项 | preview skip | `invalid-selection` 零写（UI 禁用） |
| 应用前某任务被改 | fingerprint 变 | `plan-stale` 零写 |
| apply 后任务被改再 undo | fingerprint 变 | `undo-stale` 零写 |
| shift 未传/0? shift 0 等价不改（规范化）；setTimeZone false 且无 shift | 无变化 | `no-changes` |

错误码：`invalid-input`、`invalid-timezone`、`invalid-shift`、`no-targets`、`no-changes`、`invalid-selection`、`plan-not-found`、`plan-expired`、`plan-stale`、`undo-missing`、`undo-stale`、`save-failed`、`shift-unsupported`（行级 skip）、`day-carry-unsupported`（行级 skip）、`once-in-past`（行级 skip）；工具 `scheduleWorkflow` 时区非法 `Error: invalid-timezone`。

### 4.5 UI 线框（文字）

工作流排程 Sheet 新增一行：
```
 Time zone   [ This Mac (Asia/Shanghai) ▾ ]   搜索… [Asia/Shanghai      ]
 ℹ Daily/weekly times use this zone.  Next run: Mon, Dec 22 09:30 (Asia/Shanghai)
```
任务卡：
```
 [repeat] Every weekday? ...  [globe Asia/Shanghai ✎]   ← 点击打开时区 Picker Sheet / Menu
```
批量错峰 Sheet：
```
┌ Schedule Time Zones & Offsets ──────────────────────────────────────┐
│ Time zone [Keep current ▾]   Shift time [ +30 min ▾ ]                │
│ [ ] Select all   Filter [ search task… ]                             │
│ ┌──────────────────────────────────────────────────────────────────┐ │
│ │ [x] 每日价格巡检   Asia/Shanghai · daily 09:00 → 09:30           │ │
│ │     Next: Dec 23 09:30 (Asia/Shanghai) → 09:30                   │ │
│ │ [x] 周报           local · weekly Sun 23:45 → Sun 23:45          │ │
│ │ [ ] 月度对账       day-carry-unsupported — will be skipped      │ │
│ └──────────────────────────────────────────────────────────────────┘ │
│                                              [Cancel] [Apply 2]     │
└──────────────────────────────────────────────────────────────────────┘
```

### 4.6 性能与安全预算

- Core 预览 O(selected tasks)，每任务下一次运行计算 O(1) 或常数月/周迭代（现有 nextRun 循环 ≤2 月/7 天）；≤500 个任务预览 <20ms。不联网、不写文件、不改时钟；时区解析用系统 `TimeZone(identifier:)`，不用自定义偏移表。
- 预览/应用只改 `recurrence`/`timeZone`，不清 `lastFiredAt`/`lastResult`/`trigger`/`dependsOn`/`workflowInputs` 等；不触发立即执行；不改运行中 job；`save()` 一次；不打日志含 prompt/敏感值。
- 时区 identifier 仅内存/既有 task JSON（已有字段），非法输入拒绝不写入；不泄漏系统时区列表以外数据；最坏 500 任务应用 <50ms + 写盘。
- E2E：新定向 `schedule-timezone-batch` ≥16 checks，回归 `workflow-schedule-recurrence`、`workflow-edit`、任务配置历史/触发列表。

### 4.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `ScheduleTimeZoneCore`（时区校验/偏移规则/nextRun/planHash/undo state；进 harness） | daily wrap 23:30+60；weekly 跨日 weekday 变化；monthly 跨日 skip；once 过去 skip；只改时区不清 recurrence；非法 zone/shift；plan 过期/stale；undo-stale |
| Store/Scheduler | `scheduleWorkflow` timeZoneUpdate 无损更新；batch apply/undo 单次 save；`TaskCalendar` 复用 | harness/桥：已有 workflow 计划保留 id/trigger/inputs；修改时区后 next run 按新 calendar；批量 apply 保持无关字段；undo 恢复完整快照；期间外部改 -> stale |
| 工具/桥 | `scheduleWorkflow` schema + handler 可选 `timeZone`（无效拒绝零排程）；batch preview/apply/undo 端点 + ep/BRIDGE/check-routes | E2E：工具带 timeZone 创建/更新（测试可用桥直接调 scheduler）；端点错误码/TTL/planHash/undo；旧 `/agent/tasks/timezone` 仍工作 |
| UI | `WorkflowScheduleSheet` 时区行+按 zone nextRun；`AgentTasksView` 编辑入口；`ScheduleBatchSheet` + Undo banner；`TimeZonePicker` 搜索；三语 AX | 离屏快照/夹具或 AX 检查选择本机/IANA/UNC 值、跳过行禁用、apply/undo；旧 Workflow sheet 回归 `workflow-schedule-recurrence`；小窗不裁 |
| 定向 E2E + 回归 | `tests/schedule-timezone-batch-e2e.py` 登记 `schedule-timezone-batch`；旧回归 | 新 ≥16 全过；回归全绿；Debug 0 error |

**依赖与批次**：Core（批 1）→ Scheduler/工具/桥（批 2）→ UI 与 E2E（批 3）。依赖既有 `TaskCalendar`/`WorkflowScheduleRecurrenceCore`；与 P-22 无耦合，两者都涉及时区/本地时间但互不改对方 Store。

### 4.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 批量偏移误改任务/重复触发 | 强 preview+planHash+指纹；只改 recurrence/timeZone；不立即触发；一次 save；内存 undo 绑定 token；跨日/跨周规则显式列真值表并由 harness 覆盖；skip 行不可选；用户取消零写 |
| 时区非法/歧义（IANA 别名） | Core 用 `TimeZone(identifier:)` 规范化，保存 identifier；非法拒绝；不静默回退（UI 旧值显示 local fallback 提示）；`TaskCalendar` 既有回退保留用于读取旧脏数据 |
| 工作流更新丢字段/时区被覆盖 | 新参数 omit=保留；显式 set 才写；复用现有保留 taskID/lastResult/trigger 逻辑；harness 断言字段不变 |
| DST/月度偏移语义争议 | 月度跨日直接跳过，不做猜测；daily/weekly 纯数学 mod 明确并测试；once 绝对时间；文档写清限制 |
| UI 搜索 IANA 时区列表过大 | 常用分组 + 搜索过滤 + List 限高；空结果提示；AX 可键盘操作 |

---

## 5. ⑤ VideoPro V-22：全局调色 Look 库（M）

### 5.1 用户场景

用户在多条视频工程里反复调同一套电影感/暖调 Look。现在 Look 只能保存在当前工程 `project.colorLooks` 中，换工程需要导出迁移包再导入；工程达到 50 条上限时也无处复用。V-22 提供本机全局 Look 库：保存当前片段/工程 Look 到全局库，跨工程直接应用到当前选择（一步撤销）或复制到当前工程，编辑/删除集中管理。

### 5.2 现状依据（2026-12-22 `main` `5d15d034` 复核）

- **EXISTS** 工程内 Look：`Features/VideoPro/ColorLookCore.swift:5-45` `ColorLook` 存在 `project.colorLooks`；`:44-146` `maxLooks=50`、save/rename/remove/apply 纯逻辑；`VideoEditorStore.swift:949-1006` `saveColorLook/applyColorLookBatch/applyColorLook/rename/remove` 都只操作当前工程（`commit`）。
- **PARTIAL** Look 批处理：`VideoEditorStore.swift:965-975` `applyColorLookBatch` 用 `ColorLookBatchCore.apply(project:lookID:targetIDs:)`，需 project look；`ColorLookSheet.swift:15-35` 只列当前项目 `project.colorLooks`（subtitle “Saved in this project…”）；`:172-205` 迁移包导出/导入仅工程。
- **EXISTS** 迁移包/受管 LUT：`VideoColorLookPackCore.swift:5-55` schema `desire-video-color-look/1`（≤50 Look、LUT refs、hash/plan）；`VideoColorLookPackService.swift:46-122` 导出、`:189-240` 应用（`StorageRoot.directory/VideoProLUTs` 受管目录 `:202`、`ColorGrading.importLUT` `ColorGrading.swift:218`）。
- **MISSING** 全局 Look 持久化 Store/上限/管理 UI/跨工程直接应用与复制；`rg` 全仓无全局 Look 库服务/存储键。

### 5.3 设计契约

- 纯逻辑新增 `Features/VideoPro/VideoLookLibraryCore.swift`（Foundation-only；进 harness）：
  - `schema = "desire-video-look-library/1"`；`maxLooks = 100`；`maxNameChars = 40`；`Look { id UUID, name, grade: TimelineCore.ColorGrade, createdAt, updatedAt }`（grade 经 `.clamped()`，非中性校验；LUT 路径由 Service 解析，core 只校验字段/名称/冲突/上限；旧/缺 `lutPath` 由 sanitized 保留空）。
  - Failure codes: `invalid-name`, `duplicate-name`, `look-limit`, `neutral-grade`, `look-not-found`, `project-look-limit`, `project-duplicate-name`, `lut-missing`, `lut-invalid`, `lut-too-large`, `invalid-input`, `write-failed`。
  - Functions: `sanitized([Look]?) -> [Look]?`（去重名/ID、清理名称、clamp grade、非中性、最多 100）；`save(library:name:grade:now)`、`rename(library:id:newName:now)`、`remove(library:id)`；`copyToProject(entry:project:policy?)` 校验项目 50 上限 + 重名（默认唯一名 rename，与 LookCore 的名称策略一致）；`applyGrade(project:grade:targetIDs:)` 调用/抽出 `ColorLookBatchCore` 的纯逻辑（直接把 grade 应用到选中视频轨，一次 commit outcome，不要求项目内先存 Look）；`nextUniqueName`。
  - `planHash`? 不需要单独 plan（无跨多对象破坏）；但 Service 可对列表操作做现有校验。
- Store/Service：
  - 新增 `VideoLookLibraryStore`（@MainActor ObservableObject，`@Published private(set) var looks: [TimelineCore.ColorLook]` 或自有 `Look` 类型；为减少重复，可直接复用 `TimelineCore.ColorLook` + schema wrapper? Core 需要 Codable 容器 `{schema, looks, updatedAt?}`；Store 使用 `VideoLookLibraryCore.Look` 或 map 到 `ColorLook`? `ColorLook` already Codable and fields id/name/grade/createdAt/updatedAt; reuse it as entry type in core to simplify, `TimelineCore.ColorLook` in `ColorLookCore.swift` is Foundation-only? Wait `ColorLookCore.swift` imports Foundation only and defines `TimelineCore.ColorLook`? It is in extension TimelineCore; `ColorGrade` likely in `TimelineCore.swift` which may import Foundation; pure core can use `TimelineCore.ColorGrade`. Existing `VideoColorLookPackCore` does so. Use `TimelineCore.ColorLook` but note `ColorLook` is nested; service can use `VideoLookLibraryCore` functions. Store file `Features/VideoPro/VideoLookLibraryStore.swift`; file persisted via `DiskStore.save`? Use `DiskStore`? Existing stores often use `DiskStore`. To ensure backup/readback/corrupt recovery, define `VideoLookLibraryService` (or Store) with JSON file `StorageRoot.directory/VideoLookLibrary/library.json`; write temp + readback + `.bak` before overwrite; decode failure -> load `.bak` if valid else empty and retain corrupt copy. Plan says no secret/paths? Look grade may contain LUT path (absolute path to managed LUT); global library local only, so absolute managed path okay? It can break if storage moved; better store `lutPath` as managed relative path or rehydrate? Existing `ColorLook` stores absolute `grade.lutPath`; `VideoProLUTs` lives under StorageRoot, path stable. To improve portability, store LUT path as is (managed) or relative? Plan: Service validates `grade.lutPath`: if non-empty, require file exists, non-symlink, ≤4MB, valid cube; if path outside managed `VideoProLUTs` dir, import copy via `ColorGrading.importLUT(_:)` (which copies to managed dir) and store returned path; if inside managed, keep (even if under another project? managed dir is global under StorageRoot already). If missing/invalid reject save. When applying/copying, verify LUT still exists & valid; if missing → return `lut-missing` and refuse (zero change), with UI showing broken LUT badge/repair? Simple: on load, sanitized keeps entry but Service marks `lutStatus` via file check; apply/copy reject `lut-missing`; delete/rename still allowed; UI shows warning. If users want apply without LUT, not needed.
  - `VideoEditorStore` API: `applyGlobalColorLook(_ entryID: UUID, clipIDs: [UUID]? = nil) -> Result<ColorLookBatchCore.Outcome, Failure>` using `VideoLookLibraryStore.shared.look(id:)`; call pure `ColorLookBatchCore.apply(project:grade:targetIDs:)` (new overload); commit only if changed >0; same target rules as V-21 (video track only, skipped non-visual, missing target zero write? Existing batch validate all; reuse). `copyGlobalColorLookToProject(_ entryID:) -> Result<TimelineCore.ColorLook, Failure>`: validates project cap/name unique via `VideoLookLibraryCore.copyToProject`; commit project; returns new project look.
- UI：
  - `ColorLookSheet` add top segmented control `Scope: Project | Global`（保留现有 Project 行为/按钮/AX，默认 Project）；在 Global 模式：
    - 列表来自 `VideoLookLibraryStore.shared.looks`，每行显示 name + preset/LUT filename + LUT health badge; actions:
      - `Apply to N Clips`（effectiveSelection；disabled if no selection? 允许点击后 error）走 `store.applyGlobalColorLook`；显示 applied/unchanged/skipped 结果；无变化提示；失败错误。
      - `Add to Project` 复制（若重名按 core 默认 rename 自动命名? 或提示? 可显示结果名）。
      - Rename / Delete（confirmation? delete direct consistent with project; show Undo? no; maybe `.confirmationDialog` for delete optional; existing project delete no confirmation; keep consistent）。
    - Bottom save row：`Save current grade to Global Library`（name field；若 clipID 无 grade/中性 -> error；保存前校验 LUT 复制/健康）；rename mode works in Global too.
    - Export/Import Pack buttons in header remain Project-only; in Global mode hide/disable with help "Pack export/import applies to Project Looks" — or maybe pack can export project only; plan explicit.
    - Sheet subtitle changes by mode: Project “Saved in this project and carried with .dtl.” / Global “Stored on this Mac and reusable across projects.”; width/height enough (480×540/600 for extra segmented/badges); save/apply errors via existing `DesireSheetNotice`.
  - Empty state per mode; count cap display “N of 100”.
- Bridge: new extension `AutomationServer+V0950.swift` routes:
  - `GET /video/color-look-library` → `{ok,looks:[{id,name,grade,lutStatus,createdAt,updatedAt}],count,limit}`
  - `POST /video/color-look-library/save` `{name, clipID?, projectLookID?, session?, file?}`: source either current clip grade or project look; calls store save (LUT validation/copy); returns look.
  - `POST /video/color-look-library/rename {id,newName}`; `remove {id}`.
  - `POST /video/color-look-library/apply {id,clipIDs?,session?,file?}` → applyGlobalColorLook;
  - `POST /video/color-look-library/copy-to-project {id,session?,file?}` → copy -> project look;
  - `POST /diag/video-colorlook-library/reset` DEBUG-only clear library & undo? Tests need isolated dataDir anyway; add DEBUG reset for E2E maybe.
  - ep/BRIDGE/check-routes; source added to check-routes extension list.
- 本地化：新增约 22 键三语（Global Library、Stored on this Mac…、Save to Global Library、Add to Project、LUT missing、apply summary、cap label、errors…）；AX ids `video.colorlook.scope`, `video.colorlook.global.apply.<id>`, `video.colorlook.global.save`, `video.colorlook.global.copy`, etc.

### 5.4 状态机、真值表与错误码

| 动作 | 输入状态 | 结果 |
|---|---|---|
| Save global from clip grade | clip 存在、grade 非中性、名称唯一合法、含 LUT 合法/managed/可导入 | 添加 entry（或错误：invalid-name/duplicate-name/neutral-grade/look-limit/lut-missing/lut-invalid/lut-too-large） |
| Save global from project look | project look 存在，其余同上 | 复制为全局 entry（新 ID 或保留？默认生成新 ID 避免跨库 ID 冲突/同步；`VideoLookLibraryCore.save` 忽略传入 id 生成新） |
| Apply global | entry 存在、LUT 健康、clipIDs 有效且至少 1 个视频轨目标、project 可修改 | 一次 `commit`；outcome 与 V-21 同形（applied/unchanged/skipped/changed/undoAvailable） |
| Apply global 无变化 | 选中片段已同 grade | changed=0 不 commit，返回 unchanged count，提示“already use this Look” |
| Apply global LUT missing | entry.lutPath 文件缺失/损坏 | `lut-missing`; 零写；UI 行标红坏 LUT |
| Add to project | entry 存在、project <50、重名按 uniqueName 自动重命名 | commit project.colorLooks；返回新项目 look；不改变全局库 |
| Add to project 满 50 | project looks ≥50 | `project-look-limit`; 零写 |
| Rename global | id 存在、名称合法唯一 | 更新 updatedAt 持久化；重名 `duplicate-name` |
| Delete global | id 存在 | 从库删除并持久化；不影响任何工程里已复制的 look |
| 重启 | 文件存在/损坏 | 正常加载；缺失→空库；corrupt JSON→尝试 `.bak`，仍失败保留 `.corrupt-*` 并空库不崩 |
| Undo apply | 复用 VideoEditorStore undo | 一次撤销恢复 apply 前项目状态（含 `ColorLookBatchCore` 已支持） |

错误码见 5.3；桥/工具错误 `code` 字段 + `error` 文本；无新 Agent 工具名（视频编辑走桥/UI）。

### 5.5 UI 线框（文字）

```
┌ Color Looks ────────────────────────────────────────────────┐
│ [ Project ] [ Global ]                     [Export Pack…]…  │
│ Saved on this Mac and reusable across projects.             │
│ ┌─────────────────────────────────────────────────────────┐ │
│ │ Warm Film   ·  …/abc.cube (OK)                          │ │
│ │ [Apply to 2 Clips] [Add to Project] [Rename] [trash]    │ │
│ │ Night Blue  ·  LUT missing ⚠ (apply blocked)            │ │
│ └─────────────────────────────────────────────────────────┘ │
│ Save current clip grade as a Global Look: [name] [Save]     │
│                                            [Close]          │
└──────────────────────────────────────────────────────────────┘
```

（Global 模式下隐藏/禁用 Export/Import Pack，保留说明；Project 模式外观不变。）

### 5.6 性能与安全预算

- 全局库 ≤100 条；每次 load/save 序列化 JSON 大小估计 <2MB（grade 字段固定小 + 路径），≤100 条读写 <20ms；应用批量复用既有 `ColorLookBatchCore` O(选中 clips)；不涉及渲染重算（只改项目数据，后续 renderer 按现有行为）。
- 文件：只写 `StorageRoot/.../VideoLookLibrary/library.json`（目录 0700/文件 0600 与现有）；写前 `.bak` 临时写+读回；不联网、不读 Keychain、不改 `project.colorLooks` 除显式复制/应用 undo；LUT 复制只用 `ColorGrading.importLUT` 受管目录且校验 ≤4MB/合法 cube/非 symlink；拒绝外部任意路径写入。
- 安全：Look grade 数值 clamp 到现有范围；不保存滤镜外的脚本/函数；名称长度 ≤40、控制字符清理；bridge 对 id/name 类型校验；E2E 新建工程二验证跨工程不污染原工程。
- 测试预算：新 `tests/video-colorlook-library-e2e.py` ≥16 checks，回归 `video-color-look`/`video-color-look-batch`/`video-lut-health`/`video-project-pack` 相关全过（不新开渲染性能用例）。

### 5.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `VideoLookLibraryCore`（schema/limits/sanitize/save/rename/remove/copyToProject/applyGrade；进 harness） | 名称唯一/大小写/非法；非中性/LUT 空；cap 100；copy project cap 50 与自动改名；remove 不改工程；applyGrade 与 ColorLookBatchCore 同 outcome（含零变化不提交/失效目标零写） |
| Store/IO | `VideoLookLibraryStore` 单例 + JSON 持久化/`.bak`/损坏恢复；`VideoEditorStore` applyGlobal/copyGlobal API；LUT 健康检查 | 持久化/重启/损坏恢复 E2E；LUT 缺失/坏文件拒绝保存与应用零写；复制到工程后工程保存重开保留；应用后 undo 一步回退 |
| UI | `ColorLookSheet` Project/Global 切换/列表/应用/复制/重命名/删除/保存；LUT 健康 badge；三语/AX/离屏快照 | 快照 `videocolorlookglobal`（或扩展 `videocolorlook`）可见 Global 状态；AX 按钮/禁用；小窗不裁；Project 旧流程回归 |
| 桥/文档 | `/video/color-look-library` list/save/rename/remove/apply/copy-to-project + DEBUG reset；ep/BRIDGE/check-routes；`docs/BRIDGE.md` | E2E：save from clip/project look；apply 一步 undo；copy；rename/remove；limts/error codes；路由检查通过 |
| 定向 E2E + 回归 | 新 `tests/video-colorlook-library-e2e.py` 登记 `video-colorlook-library`；回归既有 | ≥16 全过；旧 V-19/V-20/V-21 回归全绿 |

**依赖与批次**：Core（批 1）→ Store/Service/VideoEditorStore + 桥（批 2）→ UI + E2E（批 3）。依赖现有 `ColorLookCore`/`ColorLookBatchCore`/`VideoColorLookPackService`/`ColorGrading.importLUT`；无跨条目依赖。

### 5.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 全局 Look 引用工程/LUT 路径失效 | 保存时要求 LUT 合法并导入受管目录；应用/复制前检查 lut 健康，缺失拒绝零写并 UI 标注；不删除全局 LUT；只读现有工程文件 |
| 工程 50 条上限/重名冲突 | 复制走 core 显式检查；自动唯一名遵循现有规则；满上限报错不改工程；应用直接用选段不占工程 Look 配额 |
| 全局库 JSON 损坏/并发写 | 单例主 actor；写临时+readback+`.bak`；读失败回退 `.bak` 并保留 corrupt 副本；不覆盖未知文件 |
| 与工程 Look/迁移包混淆 | 模式切换明确 Project/Global；Global 不参与工程 pack 导出；复制生成新 ID；UI/桥返回来源与计数；回归 V-19/20/21 |
| 性能/体积 | 100 条上限 + 仅本地数据；批量应用复用既有 O(n) 逻辑；测试上限 100 条加载/切换 <阈值 |

---

## 6. ⑥ ImagePro I-21：统一预设包 schema v2（并入水印预设与资产）（M–L）

### 6.1 用户场景

用户迁移 ImagePro 设置时，adjust/export/text/brush 走一个单文件预设包，水印预设又要单独导出/导入另一个目录包（带图片资产）；两份包、两个入口、两套冲突/撤销规则，换机需要操作两次。I-21 统一成 v2 目录包：一个包包含五类预设与受管图片资产，预览/冲突策略/撤销一致，同时兼容旧 v1 两类包。

### 6.2 现状依据（2026-12-22 `main` `5d15d034` 复核）

- **EXISTS** 通用 v1 包：`Features/ImagePro/ImagePresetPackCore.swift:7-33` schema `desire-image-presets/1`、`maxFileBytes=1MB`、sections adjust/export/text/brush、各段上限 100/100/100/50、总 300；`:100-132` `Sections`/`Pack`（仅单 JSON 文件）；`:202-227` encode/decode 校验；`:149+` 冲突规划/apply 逻辑在 `ImagePresetPackService.swift`。
- **EXISTS** 服务/入口：`ImagePresetPackService.swift:158-239` export/preview（单文件 path、`expectedSHA256`），`:342+` apply plan；`ImagePresetLibrarySheet.swift:1-19` UI 状态，`:281-368` export/preview/apply 调用；`AutomationServer.swift:613-615` `/image/presets/export|import/preview|import/apply`。
- **EXISTS** 独立水印 v1 目录包：`ImageWatermarkPresetPackCore.swift:5-45` schema `desire-image-watermark-presets/1`、presets ≤30、assets ≤10/2MB/8MB、`PackPreset`/`Manifest`/资产 hash；`:235+` validate/plan/applyPlan；`ImageWatermarkPresetPackService.swift:5-120` service ExportReceipt/Preview/ApplyReceipt/Failure、`:330-440` preview/apply/undo 状态与 assets 受管目录；`AutomationServer+V0949.swift:495-498` 4 个水印 pack 端点；`ImageWatermarkPresetPackSheet.swift:9-160` 独立导入预览 UI；`ImageBatchWatermarkSheet.swift` 导出/导入按钮。
- **MISSING** 五类预设统一容器、统一 preview/apply/undo；v1 与 v1 水印包互不识别；总上限/文件/资产限制分散。

### 6.3 设计契约

- 纯逻辑新增/升级 `Features/ImagePro/ImagePresetPackCore.swift`（升级 schema v2；保留 v1 decode 兼容；进 harness）：
  - `schemaV1 = "desire-image-presets/1"`（保留 legacy decode），`schemaV2 = "desire-image-presets/2"`；`schemaWatermarkV1 = "desire-image-watermark-presets/1"`（服务层读兼容）。
  - v2 容器：
    ```
    DesireImagePresetPack-<UTC>/
      manifest.json   // {schema:"desire-image-presets/2", exportedAt, appVersion, counts:{adjust,export,text,brush,watermark,total}, presetsSHA256, packHash, assets:[{sha256,bytes,ext}]}
      presets.json    // {adjust:[...],export:[...],text:[...],brush:[...],watermark:[{name,kind,text,imageAsset?,position,opacity,scale,rotation,tile,tileSpacing,colorHex,...}]}
      images/<sha256>.<ext>  // only referenced image watermark assets
    ```
  - Limits: `maxAdjust=100`, `maxExport=100`, `maxText=100`, `maxBrush=50`, `maxWatermark=30`, `maxTotal=380`; `maxAssets=10`, `maxAssetBytes=2_000_000`, `maxTotalAssetBytes=8_000_000`, `maxManifestBytes=65_536`, `maxPresetsJSONBytes=2_000_000`, `maxPackBytes=12_000_000`（guard sum/actual files）; `maxNameLength=80` preserve name length? watermark names existing maxNameChars=40; v2 normalize each section's rules (watermark name ≤40 matching v1 watermarks; others existing maxNameLength 80); image ext whitelist png/jpg/jpeg/tiff/tif/heic/webp.
  - `PackV2 { manifest: ManifestV2, sections: SectionsV2 }`；`SectionsV2` has adjust/export/text/brush/watermark; **复用** `ImageWatermarkPresetPackCore.PackPreset` 作为 watermark entry? Better define nested `WatermarkEntry` with same fields or reuse type to avoid dependency drift; core can reference `ImageWatermarkPresetPackCore.PackPreset` (same module Foundation-only). Reuse `ImageAdjustParams`/`ImageBrushSettings` etc.
  - `decodeV1(data)` → map old Pack to `SectionsV2` (watermark []); `decodeWatermarkV1` happens in service via existing core then mapped to `SectionsV2` or core adapter `adoptWatermarkV1(manifest:presets:assetsInfo) -> (SectionsV2, assetsInfo)`? Put pure mapping in core if possible (no Data needed). Define `normalize(pack input) -> SectionsV2 + asset refs`.
  - `encodeV2` deterministic JSON encoder sortedKeys+prettyPrinted, manifest `contentHash` (SHA-256 over presets canonical bytes + sorted asset hashes/bytes/ext) & `packHash` (hash schema+counts+contentHash) similar watermark core.
  - Planning: unify conflict planning across five sections. Existing `ImagePresetPackCore.plan(incoming:existing:policy:)` returns section-tagged `PlanItem`; keep structure, add watermark section and asset metadata. `ImageWatermarkPresetPackCore` already has `plan(...)` with asset hashes/rename/replace/skip + `requiresConfirmReplace`; design v2 `Plan` with `items` (section, sourceIndex, name, finalName, action add/rename/replace/skip, existingID?, assetSHA?, assetExt?), `counts per section + total`, `resultingCounts`, `requiresConfirmReplace`, `planID`, `planHash`, `expiresAt?`/service TTL, `existingFingerprint` (names+ids across 5 stores), `contentHash`.
  - Plan rules:
    - For all sections: invalid items rejected/skipped per existing v1 behavior? Existing v1 behavior: invalid items skipped with issues (check `plan`), v2 maintains per-section validation; if a watermark entry invalid/missing asset/hash mismatch → reject preview `invalid-preset`? For safety and consistency with v1 watermark (fail whole pack), **watermark section validation failure rejects entire pack preview** (`image-asset-missing`/`image-asset-mismatch`/`invalid-preset`/`duplicate-name`/`too-many-*`/`assets-too-large`); non-watermark v1 behavior invalid items are skipped/reported issues (existing `issues`) to keep regression. Document.
    - Name conflicts within each section only; cross-section same name allowed (separate stores). Policy rename/skip/replace applies per section; replace requires `confirmReplace`; watermark replacement on existing name replaces params, preserves existing ID and its old asset if new spec has no? keep semantics from v1 watermark apply.
    - Applying: existing records matched by name (case-insensitive) as v1; rename generates unique within section; add new; skip no-op; replace preserves existing ID.
    - Asset handling: collect all referenced assets from watermark entries (dedupe by sha256); required `images/<sha256>.<ext>`; validate ext allowed, bytes match, sha matches, image decodable (`CGImageSourceCreateImageAtIndex` via service not pure core? pure core validates bytes/limits/hash; service ImageIO decodes for real pack apply/preview; core checks structural), total asset limits; missing/unreferenced? unreferenced files in pack → `invalid-pack` or ignored with warning? For safety, extra unreferenced files ignored? Better `invalid-pack` if extra? Existing watermark pack loader likely checks expected exactly; keep strict: any file not referenced/expected → `invalid-pack` (prevents hidden payloads). Manifest assets set must equal referenced set exactly else `invalid-pack`. No absolute paths in presets (imageAsset is sha/ext only); parser rejects path fields? Decoding ignores extra fields? Codable ignores unknown; validation only allowed schema.
    - Apply assets: copy validated assets into existing `ImageWatermarkPresetPackService.assetsDirectory` (`StorageRoot/.../ImageWatermarkPresets/assets`) content-addressed; existing ones matching hash reuse; new ones temp write/readback/replace; cleanup new files on failure; update 5 stores; record one-step undo `{adjust,export,text,brush,watermark presets previous, newAssetURLs}`; order: validate all → write assets → apply five store replacements (capture previous) → if any failure rollback stores + cleanup new assets; set undo snapshot; return receipt; undo restores all 5 stores + removes new unreferenced assets (only files not referenced by previous store values and under `assetsDirectory`). Need store replace bulk methods for generic adjustment/export/text/brush stores? Existing stores likely expose `presets` published and save; `ImagePresetPackService.applyPlan` directly modifies stores in loops? Check later but plan says add `replacePresetsForPackApply` equivalent if needed (for all 5 stores) with single persist. We can mention Service implements all-or-nothing via captured previous arrays and store setter methods (add where missing).
  - Legacy shims:
    - Keep `ImagePresetPackService` v1 API behavior unchanged for old endpoints/tests (or route through v2 core but preserve export v1 JSON when called old API); safest leave old service/endpoints untouched for compatibility; new `ImagePresetPackV2Service` (or extend service with v2 functions) uses v2 core and accepts legacy decode for preview/apply. UI new unified sheet uses v2 service; old watermark/legacy endpoints remain as-is unless UI redirect. Plan:
      - New file `ImagePresetPackV2Service.swift` (or extend `ImagePresetPackService` with v2 methods; file naming one type? Service enum + core; v2 service could be in new file `ImagePresetPackV2Service.swift`). Bridge new endpoints `/image/presets/pack/v2/*`. Old v1 endpoints unchanged. UI `ImagePresetLibrarySheet` switches to v2 service; old `ImageWatermarkPresetPackSheet` can remain legacy UI or be replaced? To reduce duplicate UI, update `ImageBatchWatermarkSheet` export/import buttons to open unified `ImagePresetLibrarySheet`? Existing test `image-watermark-preset-pack` likely drives bridge and snapshot `imagewatermarkpresetpack` maybe direct sheet; if we remove sheet, regression fails. Keep existing legacy sheet/service/API intact; add unified v2 entry in `ImagePresetLibrarySheet` as primary, while watermark sheet stays for backward compatibility? User asked merge; having two UI paths still might seem not merged. Alternative: keep `ImageWatermarkPresetPackSheet` as a wrapper view that embeds/hosts unified preview UI but keeps identifiers/accessibility for legacy tests. Could update it to use v2 service while preserving IDs but old tests expect behavior (v1 export? They may call export endpoint; if endpoint unchanged, test passes). The UI sheet itself can be replaced/redirected to v2 preview while preserving `image.watermarkPack.*` ids; risk low. Plan says: primary UI `ImagePresetLibrarySheet` updated to v2 with watermark section; `ImageWatermarkPresetPackSheet` remains as legacy shell delegating to v2 preview/same component so old entry points behave identically with new schema; old `/image/batch-watermark/presets/*` endpoints retain v1 response contract (regression) by writing through old service. Hmm old export endpoint producing v1 means old watermark UI if delegating to v2 would differ from endpoint; not fatal but weird. Simpler and clear: **two-layer**:
        - Old endpoints/old specialized sheet stay unchanged for regression/backcompat.
        - New unified v2 sheet/endpoint is primary; `ImagePresetLibrarySheet` gains watermark section and export/import v2; `ImageBatchWatermarkSheet` export/import buttons are changed to open v2 unified sheet but keep old sheet file unused? If old E2E checks watermark sheet buttons open with `image.batchWatermark.packExport` and then bridge? Existing tests probably call bridge directly; UI snapshot may include buttons. We can preserve button IDs and route to unified sheet with watermark preselected; old watermark v1 service stays for legacy endpoints. Good enough. Implementation can decide; plan records compatibility requirement.
- Bridge v2 endpoints:
  - `POST /image/presets/pack/v2/export` `{parent:string}` → creates new `DesireImagePresetPack-<UTC>` under existing non-symlink parent; returns `{ok,path,schema,counts,assetCount,packHash,presetsSHA256}`; uses all sections (or optional `sections?` subset for parity? allow `sections?:["adjust","export","text","brush","watermark"]`; empty/no presets selected -> `no-presets`). Never overwrites; creates new dir.
  - `POST /image/presets/pack/v2/preview` `{path:string, policy?:rename|skip|replace}` accepts v2 dir OR v1 JSON file OR v1 watermark dir; returns `{ok,sourceSchema,normalizedSchema:"desire-image-presets/2",planID,planHash,expiresAt?,policy,counts,resultingCounts,items,issues,requiresConfirmReplace,assetCount,contentHash,sourcePath}`; stores plan TTL 600s; zero writes.
  - `POST /image/presets/pack/v2/apply` `{planID,planHash,confirmReplace?:bool,selectedItemIndexes?}`? Simpler same as watermark: apply full planned pack with policy and confirm; consistent. Return `{ok,counts,presetCount,applied,skipped,undoAvailable:true}`. Revalidate stores fingerprint + pack file content hash; if changed `plan-changed`/`plan-stale`; confirm required; on success undo snapshot.
  - `POST /image/presets/pack/v2/undo` `{}` → restores previous five stores and removes new assets; `undo-missing` if none; one-level.
  - `POST /image/presets/pack/v2/verify` `{path}` read-only verify manifest/schema/hash/counts/assets, returns `{ok,valid,sourceSchema,counts,issues}`? Useful for tests; maybe skip to reduce; but nice. Include.
  - DEBUG `POST /diag/image-preset-pack/v2/reset` maybe unnecessary isolated data; undo suffices. Add `GET /image/presets/pack/v2/state`? no.
  - Old endpoints remain; docs update mention v2 and legacy compatibility.
- UI:
  - `ImagePresetLibrarySheet` rewrite/extend to v2:Export button opens folder picker (`NSOpenPanel.canChooseDirectories=true`) to select parent, calls v2 export. Preview/import open panel allows directories (v2/v1 watermark) AND files (v1 JSON) by setting both `canChooseFiles=true`, `canChooseDirectories=true`, or separate menu choices. Show section counts (Adjust/Export/Text/Brush/Watermark), asset count, items grouped with badges; policy picker; confirm replace toggle; Apply/Undo buttons; show last summary. Keep existing export/preview/apply identifiers where tests rely? Existing E2E likely uses bridge not UI; snapshot fixture `ImagePresetPackFixtureView` updates. Plan requires UI snapshot `imagepresetpack` updated and old simple JSON pack still opens/imports through v2 UI.
  - `ImageBatchWatermarkSheet` export/import buttons route to v2 unified library sheet (or call v2 preview directly) so user sees one pack entry; keep identifier/ability to open preview from watermark context. `ImageWatermarkPresetPackSheet` can be retained/redirected; if tests use snapshot, update accordingly.
  - Warning: Sheet heights/scroll; use `DesireSheetScaffold`; localization ~20 new keys.

### 6.4 状态机、真值表与错误码

```
idle --preview(path,policy)--> validating --invalid--> failure(zero write)
validating --ok--> preview(planID,H,counts,items,requiresConfirmReplace)
preview --policy change--> re-preview
preview --apply(planHash,confirmReplace)--> revalidate file+stores --mismatch--> plan-changed (zero write)
revalidate ok --> write assets --> apply five stores (capture prev) --fail--> rollback stores+cleanup new assets --> write-failed
apply ok --> applied(undoSnapshot) --undo--> restored + cleanup new assets | undo-missing
```

| 输入/状态 | 结果 |
|---|---|
| v2 目录包（五段 + 合法资产） | decode + preview 正常；apply 五段同时更新；undo 五段恢复 |
| v1 JSON 包（旧 `/image/presets/export` 产物） | preview 归一化为 v2（watermark 空、无资产）；apply 仅更新四段；可 undo |
| v1 水印目录包 | preview 归一化为 v2（其余段空、watermark+assets）；apply 仅更新水印/资产 |
| 包内水印图片资产缺失 | `image-asset-missing` 预览失败（整包拒绝） |
| 资产 hash/大小/扩展不符，或图片不可解码 | `image-asset-mismatch` / `invalid-asset` / `file-too-large` 整包拒绝 |
| 资产总数/总量/预设总数越界 | `too-many-assets`/`assets-too-large`/`too-many-presets`/`too-many-items` |
| 水印预设重名/非法参数/文本空/图像 kind 缺资产 | `duplicate-name`/`invalid-preset` 整包拒绝 |
| 非水印段非法条目（沿 v1 规则） | 计入 issues/invalid 跳过，不整包拒绝（保持 v1 行为）；预览显示 invalid 计数 |
| 冲突策略 rename/skip/replace | 按段计算 finalName/action；replace 未确认 -> `confirm-required`；替换保留原 ID |
| 预览后文件变化/Store 变化 | `plan-stale` / `plan-changed` 零写 |
| apply 中途写资产或 store 失败 | 回滚所有 Store 到应用前，删除本次新增且应用前未引用的资产，报 `write-failed` |
| undo 无快照/重复 undo | `undo-missing`；不破坏当前 store |
| 旧 v1 端点/旧 UI | 行为不变（回归通过）；v2 UI 对 v1 包只读预览后应用 |

错误码：`invalid-input`, `invalid-pack`, `unsupported-schema`, `file-too-large`, `too-many-items`, `too-many-presets`, `too-many-assets`, `invalid-preset`, `duplicate-name`, `no-presets`, `image-asset-missing`, `image-asset-mismatch`, `invalid-asset`, `assets-too-large`, `preset-limit`, `confirm-required`, `plan-not-found`, `plan-expired`, `plan-stale`, `plan-changed`, `write-failed`, `undo-missing`（沿用旧 watermark 码并补齐 v1 已有码；旧端点保持各自旧码）。

### 6.5 UI 线框（文字）

```
┌ Preset Pack Library ──────────────────────────────────────────────┐
│ Export Pack…   Import Preview…                                    │
│ ┌───────────────────────────────────────────────────────────────┐ │
│ │ Source: DesireImagePresetPack-… (v2 / legacy v1)             │ │
│ │ Adjust 4 · Export 3 · Text 2 · Brush 5 · Watermark 2 (assets 2)│ │
│ │ Policy [Rename ▾]   Resulting: 380 max · new/renamed/replaced │ │
│ │ [x] I understand 1 existing preset will be replaced           │ │
│ ├───────────────────────────────────────────────────────────────┤ │
│ │ [watermark]  Logo         NEW      image 2a1f…  [preview]      │ │
│ │ [adjust]     Warm         RENAME → Warm (2)                    │ │
│ │ [text]       Caption      SKIP                                  │ │
│ └───────────────────────────────────────────────────────────────┘ │
│ Summary line / error notice                     [Undo] [Apply]    │
└───────────────────────────────────────────────────────────────────┘
```
（v1 JSON 文件/旧水印目录同样可拖入/选择；预览显示识别到的来源 schema。）

### 6.6 性能与安全预算

- 上限：pack 总文件 ≤12MB（manifest ≤64KB、presets ≤2MB、assets ≤8MB/10 张/2MB 单张）；decode/validate O(pack bytes + presets count ≤380)，哈希流式（SHA256 over Data; 12MB 内存可接受）；ImageIO 仅对资产前几张/全部验证尺寸/解码（10 张 ≤2MB 总量，可接受）；apply 写资产 ≤8MB。
- 路径安全：源路径必须非 symlink、存在、文件/目录类型匹配；v2 目录只读取 `manifest.json`/`presets.json`/`images/<sha>.<ext>`，拒绝 `..`、绝对路径、额外文件/符号链接；不覆盖源包；受管资产写入只在 `ImageWatermarkPresets/assets` 或新统一 assets 目录；临时文件随机名、readback、失败清理；不联网、不读 Keychain。
- 预设字段校验：所有数值/颜色/字符串限制沿用现有 adjust/export/text/brush/watermark 校验；水印文本/图像参数不导出绝对路径或 base64；资产内容寻址；v2 manifest 校验 counts/hashes/asset size 防篡改；每次应用前重读源包并比对 contentHash。
- 内存：≤12MB pack + 资产 8MB + stores 数据；JSON 解析后丢弃原始 Data（保留缓存由计划 TTL 600s 限制，可在 plan 中不长期保留大 Data；plan store 只存源路径+hash/counts/plan；apply 时重新读取并验证，与现有 watermark 服务一致）。`plans` 最多保留最近 N 个/过期清理（≤32）。

### 6.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `ImagePresetPackCore` v2（schema/limits/sections/watermark entry/legacy v1 decode/normalize/validate/plan/hash；进 harness） | v2 roundtrip；v1 JSON decode→v2 sections；水印/资产校验矩阵（缺失/篡改/超限/重名/非法）；plan 冲突 rename/skip/replace/finalName/current fingerprint/requiresConfirmReplace；asset refs 只 sha/ext；上限 |
| Service/IO | `ImagePresetPackV2Service`（export/preview/apply/undo/verify，plan TTL+hash+store rollback+assets mgmt）；5 个 Store replace helpers（如缺） | E2E：export all 5 → clean instance import；v1 JSON 导入；v1 水印包导入；冲突 replace 确认；undo 五 Store 与资产清理；损坏 pack 零写；preview 后改文件/store `plan-changed`/`plan-stale` |
| UI | `ImagePresetLibrarySheet` v2（统一计数/预览/确认/Undo）；水印入口复用；旧 fixture 更新；三语/AX/快照 | 快照 `imagepresetpack`（及水印 pack 快照若保留）显示五段计数与资产；v1/v2 文件选择逻辑；apply/undo 提示；旧 UI/回归不炸 |
| 桥/文档 | v2 5 端点 + ep/BRIDGE/check-routes；保留旧端点兼容；`docs/BRIDGE.md`、工具/能力页无新工具 | E2E 直接桥全流程/错误码；旧 `/image/presets/*`、`/image/batch-watermark/presets/*` 回归通过 |
| 定向 E2E + 回归 | 新 `tests/image-preset-pack-v2-e2e.py` 登记 `image-preset-pack-v2`；回归 `image-preset-pack`、`image-watermark-preset-pack`、`image-brush-preset`、`text-presets` | 新 ≥22 全过；旧包端点回归全绿；Debug 0 error |

**依赖与批次**：Core v2+legacy normalize（批 1）→ Service v2 与 5 Store 批量替换/回滚 + 桥（批 2）→ UI 统一入口与 E2E（批 3）。依赖 v0.9.49 水印资产受管目录与 v0.9.40 通用包；无新工具名/同步。

### 6.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 五段应用半成功破坏 Store | 预览/校验全量后再写；先资产后 Store，捕获每段旧值；失败全量回滚并清理新增资产；单测/故障注入（store 写失败模拟）验证零残留；保留旧 v1 API/实现不动 |
| 旧包格式兼容回归 | 旧端点与旧服务不删除；v2 解码显式识别三种 schema；测试对 v1 JSON、v1 watermark 包都做 preview/apply；区段上限保留旧 v1 总 300 规则 |
| 恶意包/路径/资产攻击 | 禁止 symlink/绝对路径/`..`/额外文件；资产 sha/size/扩展/解码校验；总量限制；读取前 stat 大小；失败临时清理；受管目录 0700/0600 |
| 400+ 项大包 UI 卡顿/裁切 | 预览列表懒加载/限高滚动；计数摘要；pack JSON ≤2MB；测试 380 项/10 资产包预览耗时阈值；Sheet 可滚动 |
| 现有水印 UI/测试冲突 | 保留旧 sheet 文件/标识并让旧 E2E 通过；新统一入口在 `ImagePresetLibrarySheet`；若旧水印按钮改路由，保 AX id 与可发现性，回归验证 |

---

## 7. ⑦ 办公能力 O-23：XLSX 工作表改名跨表公式安全重写（L，P1 重点）

### 7.1 用户场景

用户把 XLSX 里的 `Sheet1` 改名为 `销售数据`，工作簿里大量公式 `=SUM(Sheet1!B2:B10)`、`='Data 2025'!C3`、三维引用 `=SUM(Sheet1:Sheet3!D1)`、定义名称 `=Sheet1!$A$1` 都引用旧名。现在 Desire 直接报 `formula-reference` 拒绝改名（必须自己去 Excel 逐个改公式）；O-23 让改名前安全重写本工作簿内的公式引用并重算，避免损坏文件；碰不得的公式结构宁可拒绝也不写坏。

### 7.2 现状依据（2026-12-22 `main` `5d15d034` 复核）

- **EXISTS** 工作表结构解析/操作：`Features/Office/XLSXSheetStructureCore.swift:6-60` `SheetRef/WorkbookInfo/Failure`（含 `.formulaReference` code `formula-reference`）；`parseWorkbook` `:136-178`；改名 `:310-340` 用 `sheetReferences`（`:213-223` 简单正则拼接）在 `allFormulaText`（`:246-253` 收集全部 sheet XML + `<definedNames>`）命中旧名即 `.formulaReference`；删除 `:519-520` 同样拒绝被引用表；隐藏/显示/复制/移动等既有逻辑。
- **EXISTS** 服务/备份/校验：`XLSXSheetStructureService.swift:77-175` unzip 到临时目录、读写 workbook/rels/content types；`:219-229` rename 只改 workbook 不碰公式、调用 `applyRecalc`；`:273-308` zip + `unzip -t` + 独立回读验证；`:310-332` 原地写使用 `OfficeBackupHistoryService.beginBackup`/`rollbackBackup`/`commitBackup`，另存不覆盖。
- **EXISTS** 公式视图/桥：`SpreadsheetViewerView` 已有 names/formula 展示与工作表操作 UI；`AutomationServer+V0948.swift` 的 `/spreadsheet/sheets`、`/documents/spreadsheet/sheet-op` 已处理 hidden/visible 与 rename；`docs/OFFICE-SUPPORT.md` 记录支持矩阵。
- **MISSING** 工作表引用 tokenizer / 公式重写 / 共享公式/数组公式/表公式/条件格式/数据验证/definedName 覆盖；**MISSING** 不支持公式载体（charts/pivots/externalLinks 等）的检测拒绝；**MISSING** 跨表公式改名 E2E。

### 7.3 设计契约

- 纯逻辑新增 `Features/Office/XLSXFormulaRewriteCore.swift`（Foundation-only；进 harness）：
  ```
  nonisolated enum XLSXFormulaRewriteCore {
      struct Stats { formulaElements, definedNames, tableFormulas, conditionalFormulas, validationFormulas, rewrittenReferences }
      struct RewriteError: Error, Equatable { code: String; detail: String? } // unsupported-construct / formula-too-large ...
      static func rewriteRename(workbookXML: String, sheetParts: [String:String],
                                tableParts: [String:String], otherXMLParts: [String:String],
                                oldName: String, newName: String,
                                allSheetNames: [String]) -> Result<Plan, Failure>
      struct Plan { workbookXML: String; rewrittenParts: [String: String]; stats: Stats; changedParts: [String] }
  }
  ```
  - Failure codes: `formula-unsupported`, `formula-syntax`, `malformed-workbook`, `duplicate-name`, `invalid-name`, `formula-rewrite-limit`, `unsupported-formula-part`; map to core Failure `.formulaUnsupported` code `formula-unsupported` etc; keep `.formulaReference` for delete.
  - Formula carriers supported (rewrite text only, preserve element tags/attrs/whitespace):
    1. `xl/worksheets/*.xml`: `<f ...>…</f>` text (normal, shared master, array, dataTable; self-closing skip; shared follower without text skip; if `<f>` contains child tags/nested `<` → fail `formula-unsupported`).
    2. `xl/worksheets/*.xml`: `<formula>…</formula>` inside conditional formatting (and `<formula1>`, `<formula2>`, `<formula>` inside dataValidations? Excel dataValidation uses formula1/formula2 as child elements; rewrite all these tags only within worksheet XML; avoid rewriting unrelated `<formula>`? There is no other formula element in worksheet except CF/DV; parse all tags by name).
    3. `xl/workbook.xml`: `<definedName ...>…</definedName>` (text content; attributes untouched; skip empty; handles sheet-scoped `localSheetId`).
    4. `xl/tables/table*.xml`: `<calculatedColumnFormula>…</…>`, `<totalsRowFormula>…</…>` (also `<totalsRowFormula1>`? include tags known as formula text ending `Formula`? Safer exact list + `<formula>` maybe).
    5. Other XML parts under `xl/` that contain formula-bearing text not supported (charts, pivotCacheDefinitions, externalLinks, etc): scan raw XML for references to old sheet using same tokenizer if it sees `<f`/`<formula`/`<definedName`? Simpler: scan all other `.xml` parts for a reference token to oldName outside XML text? We need reject if likely formula. Plan: detect tags/elements known to embed formulas/text in unsupported parts (any `<c:f>` chart formula, `<f>`, `<formula>`, `<formula1>`, `<formula2>`, `<definedName>`, `<calculatedColumnFormula>`, `<totalsRowFormula>`, `<entry>`? pivot cache) and if their text contains oldName reference → `formula-unsupported`. Also if any unsupported XML part contains oldName followed by `!` in any text, reject `formula-unsupported` (conservative; can false positive on ordinary sheet text in comments? Comments are `xl/comments*.xml` `<t>` text with "Sheet1!" could trigger; that's too conservative. Limit scan to formula-tag elements in unsupported parts; chart references use `<c:f>`; pivot caches use `<p:cachedDefinition>`? Hard. Better: scan unsupported formula-bearing parts list and any occurrence of `<c:f>`/`<formula>`/`<f` within them containing old ref; if none, proceed. For chart string caches `<c:v>` won't match. External links don't reference local sheet names (external workbook refs) so ignore/never rewrite. Pivot caches may store source sheet name in `<p:cacheSource><p:worksheetSource sheet="Sheet1" .../>` attribute; renaming sheet needs update pivot source too? If pivot cache has `sheet="Sheet1"` attribute, rename would break pivot; detect in pivotCacheDefinition XML `sheet="oldName"` attr and reject `formula-unsupported` (or update attr? updating sheet attr is safe maybe, but pivot cache layout also uses name; keep reject for safety). Charts reference by formula tags; detect `oldName!` in any attribute/text within chart XML → reject. Good.
  - Tokenizer:
    - Scan formula text char-by-char with modes: normal, double-quoted string (`"` toggled, doubled `""` stays string), single-quoted sheet identifier (`'...'` with `''` escaped; ends at next unescaped `'` followed by optional `:` range? Actually quoted 3D ref syntax can be `'Sheet1:Sheet3'!A1` single quoted string includes colon and two names; or `'Sheet 1':'Sheet 3'!A1`? Excel writes `'Sheet 1:Sheet 3'!A1`; handle both forms? In OOXML formulas 3D ref usually `'Sheet1:Sheet3'!A1` single identifier with colon inside quotes; can also be `'Sheet 1'!A1`. Supporting both quoted combined and `'Sheet 1':'Sheet 3'!` would be robust: detect quoted identifier followed by `:` then another quoted/unquoted identifier then `!`. Plan support both forms).
    - In normal mode, identify token immediately preceding `!`: walk backward over identifier chars `[A-Za-z0-9_.\u0080-\uFFFF]` (not `[`/`]`/`!`/operators/parens/space/quotes); if token (case-insensitive) equals oldName and not part of external ref `[...]` and not part of 3D already handled → replace with quoted new name `'newName'`. In normal scanning, identify 3D ref: token (quoted or unquoted) `:` token (quoted or unquoted) `!`; if either endpoint matches oldName, replace that endpoint (both endpoints in canonical quoted form if needed; whole quoted `'A:B'!` per spec). Ensure no local defined name/function name with `!`? Excel `!` only sheet ref; okay.
    - Validate new name via existing `XLSXSheetStructureCore.validName` same rules (≤31, forbidden `: \ / ? * [ ]`, no leading/trailing apostrophe); duplicate name case-insensitive check in core before rewrite.
    - Quoting: always canonical single quote around rewritten sheet identifier and around both endpoints in rewritten 3D ref: `'New''s Name'!A1`, `'Sheet1:New Name'!A1` (keep original sheet name case? new name exact). Unquoted simple old ref becomes quoted; apostrophe in new name doubled. If an endpoint not matching oldName in 3D, preserve its original form? Whole 3D token must quote if any requires; canonical quote both endpoints when rewriting: `'Start:End'!`.
    - Skip external refs: if sheet identifier starts with `[` or contains `]` (external `[Book.xlsx]Sheet1` / `'C:\[Book]Sheet1'`), never rewrite. If identifier contains path/case? skip.
    - String literals skip completely including doubled quotes; so `"Sheet1!A1"` unchanged.
    - Case-only rename: token comparison case-insensitive; if oldName != newName (including case), rewrite all matching refs to quoted newName; if oldName == newName no-op? Existing rename allows same name? It checks duplicate excluding ordinal; old==valid would proceed; in core if old==new no formula change; maybe return success no-op.
    - XML text handling: extract raw inner text of formula elements; must preserve whitespace? decode `&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;` then tokenize on decoded formula; re-encode minimal XML escaping (`&`, `<`, `>`, `"`, `'` for attr not text; formula text only needs `&` `<` `>`; `&quot;` okay can normalize but causing file diff; preserve minimal escaping of `&`/`<`/`>`; quotes in formula strings `"` are legal text in XML without escaping, but original may use `&quot;`; re-encoding `"` unescaped is valid XML; okay). Need not decode numeric entities? Implement full basic entity unescape + numeric `&#...;`/`&#x...;` to preserve semantics; reject unknown entity `formula-syntax`.
    - Shared formulas: master has `<f t="shared" ref="A1:A10" si="0">SUM(...)</f>`; followers `<f t="shared" si="0"/>` no text; rewriting master text suffices; followers untouched; if follower has text reject or rewrite too.
    - Cached values `<v>` untouched; formulas recalc on load.
  - Service changes:
    - `XLSXSheetStructureService.perform .rename`: after unpack, collect all `xl/**/*.xml` files (bounded count/bytes; max 4096 parts? guard `formula-rewrite-limit`: total XML ≤128MB or formula refs >200k → fail `formula-rewrite-limit`); read sheet parts, table parts, and inspect unsupported parts; call `XLSXFormulaRewriteCore.rewriteRename`; on success write all changed parts (workbook, sheet XMLs, table XMLs) atomically inside temp dir; call `clearCalcChainIfNeeded()` + `applyRecalc()` for rename too (currently rename only applyRecalc; add clear); pack verify/readback; backup existing via `OfficeBackupHistoryService` for in-place; return Outcome with `formulaRewrite` stats (add optional `rewrittenReferences`, `rewrittenParts`). Existing `XLSXSheetStructureCore.rename` can delegate to formula core or be replaced in service; keep old API for tests? Update harness tests to new behavior; keep `Failure.formulaReference` used by delete and maybe old method removed/deprecated. Plan: modify `XLSXSheetStructureCore.rename` to call new core? `rollout`: Service uses `XLSXFormulaRewriteCore.rewriteRename` directly for rename, leaving `XLSXSheetStructureCore.rename` old reject function unused by service but retained? Better remove old rejection path for rename to avoid dead code; but tests `testV0948Core` may call `XLSXSheetStructureCore.rename` expecting `.formulaReference`? Need check harness tests before implementation; plan says update harness expectations where renamed behavior changes, keep `.formulaReference` for delete. We can state O-23 harness adds new core tests & updates old rename reject tests to expect rewrite for supported refs/unsupported reject for charts. Good.
    - If any formula rewrite fails, throw Failure code and service writes nothing (temp dir deleted); existing source untouched (in-place backup not started yet). Backup only after rewrite/repack verify success, right before replace.
    - Readback verify: after rebuilding, independent unzip read `xl/workbook.xml`/sheets/tables and assert no old references remain in rewritten formula elements, new refs parse? Could verify by rerunning scanner on unpacked temp and checking expected counts; service already unzips final into verifyDir; extend to check renamed sheet name and formula parts hash match. Good.
  - UI: existing rename action shows failure alert on `.formulaReference`; now success shows e.g. toast/status “Renamed sheet; updated N formula references” (if AppKit notice exists); failure `.formula-unsupported` message “This workbook uses chart/pivot/external formula features that can't be safely rewritten; no changes were made.” Use localized message. Existing Spreadsheet sheet manage dialog (`SpreadsheetSheetManagerSheet`? find file name maybe) may need text update? We can just mention update `XLSXSheetStructureService.Failure.message` for `.formulaUnsupported/code formula-unsupported` and any caller showing code/message automatically. No new large UI.
  - Bridge: existing `/documents/spreadsheet/sheet-op` rename response add optional `formulaRewrite:{rewrittenReferences, stats}` from Outcome; update docs/BRIDGE and check-routes unchanged (existing endpoint). Sheet structure inspect maybe no change.
  - Docs: `docs/OFFICE-SUPPORT.md` update matrix “XLSX 工作表重命名可重写受支持公式引用；图表/透视/外部公式等拒绝”；`docs/AGENT-HISTORY` etc later.
- 公式重写范围限制 (fail-closed):
  - Supported: worksheet `<f>`, worksheet `<formula>`, `<formula1>`, `<formula2>` (CF/DV), workbook `<definedName>`, tables `<calculatedColumnFormula>`, `<totalsRowFormula>`.
  - Unsupported references: charts (`xl/charts/*.xml` with `<c:f>` containing old sheet token), pivot caches (`xl/pivotCache/pivotCacheDefinition*.xml` with sheet attribute matching oldName or formulas), external links (`xl/externalLinks/*` skip external refs; if any oldName local ref? external links don't reference local; if detected -> reject), query tables/connections (`xl/queryTables`, `xl/connections` with `!`?), drawings/text boxes formulas? Excel text boxes rarely formulas; comments mention? Keep "other parts referencing old name in formula-bearing tags or pivotSource attributes" → reject.
  - If a formula's syntax can't be tokenized (unterminated quote, unknown entity, CDATA in formula, nested tags) → reject `formula-unsupported`/`formula-syntax` zero-write.
  - If oldName has weird characters needing quotes, existing sheet names can contain spaces/apostrophes; match quoted/unquoted tokens; newName validated by existing rule.

### 7.4 状态机、真值表与错误码

```
rename requested → validate new name/duplicate → scan formulas (worksheet/definedName/table/CF/DV)
  ├─ unsupported construct/ref in chart/pivot/external/syntax --> Failure(formula-unsupported/syntax) zero write, original untouched
  ├─ supported refs found → build rewritten parts; verify no old refs remain (scanner); write temp; repack; unzip -t; readback
  │     └─ verify fail --> zero write (no backup touched)
  │     └─ verify ok --> if in-place: beginBackup -> replace -> rollback on error / commit; else copy new
  └─ no refs --> simple rename as before
```

| 输入 | 结果 |
|---|---|
| `=SUM(Sheet1!A1:A3)` rename Sheet1→销售数据 | 变为 `=SUM('销售数据'!A1:A3)` |
| `='Data 2025'!B2` rename Data 2025→Q1 | `='Q1'!B2`（原带引号新带引号） |
| `='O''Brien'!C3` rename O'Brien→New | `='New'!C3`; new with apostrophe `'New''s'` |
| `=SUM(Sheet1:Sheet3!A1)` rename Sheet1→Sales | `=SUM('Sales:Sheet3'!A1)`（3D 规范引号整段） |
| 3D endpoint 之一是旧名，另一个带引号 | 两端都规范化加引号 `'Sheet 2:Sales'!A1` |
| `=SUM(Sheet10!A1)` rename Sheet1→X | 不改（token 完整不等） |
| `="Sheet1!A1"` 字符串 | 不改（字符串字面量） |
| `=[Book.xlsx]Sheet1!A1` / `='[Book]Sheet1'!A1` | 不改（外部工作簿） |
| `<definedName>_xlnm.Print_Area` 引用 Sheet1 | 重写 `<definedName>` 文本 |
| 共享公式 master `<f t="shared" si="0">Sheet1!A1</f>` + follower 空 | 只改 master；follower 结构不变 |
| `calcChain.xml` 存在 | 删除 calcChain + rels/types 清理并置 fullCalcOnLoad（既有 helper） |
| 公式引用坏语法（未闭合引号/嵌套标签/CDATA） | `formula-unsupported`/`formula-syntax` 零写，原文件字节不变 |
| 图表 `<c:f>Sheet1!$A$1</c:f>` 或透视表 sheet="Sheet1" 引用旧名 | `formula-unsupported` 零写 |
| 删除仍被公式引用的表 | 保持旧 `formula-reference` 拒绝（不自动删除/重写） |
| 原地写打包验证失败 | 备份回滚/原文件不变；另存失败无目标文件/无覆盖 |
| 新名称非法/重名 | `invalid-name`/`duplicate-name` 零写（先于公式扫描） |
| 大型 workbook/公式超过上限 | `formula-rewrite-limit` 零写（不 OOM） |

错误码：`formula-unsupported`、`formula-syntax`、`formula-rewrite-limit`、`invalid-name`、`duplicate-name`、`invalid-index`、`backup-failed`、`io-failed`、`verify-failed`、`formula-reference`（仅删除等既有拒绝路径）；工具/桥错误沿用 `Error: ` 文本。

### 7.5 UI 线框（文字）

无新窗口；工作表管理对话框改名成功提示更新：
```
Rename Sheet
  Name: [ 销售数据 ]  (31 chars max)
  ✓ Renamed sheet and updated 12 formula references.
  (若失败) ⚠ This workbook references “Sheet1” in charts/pivot caches or unsupported
           formula syntax. No changes were made.
```
（桥/视图仍显示 workbook sheets 列表新名；现有公式栏/只读视图打开后重算正常。）

### 7.6 性能与安全预算

- 纯扫描：线性 O(total XML bytes + formula chars)；不做 XPath/DOM 全树；只在需要改写的元素内 decode/encode；内存最多临时持有所有 sheet/table XML（上限 128MB；单 part ≤64MB；超出 `formula-rewrite-limit`），不把 `.xlsx` 解压成图片/二进制大对象到内存（只读文本 XML；非 XML part 不读入）；时间目标 10MB workbook <1s（不含 zip 启动开销）。
- 安全/完整性：只原地写经备份/回滚；绝不覆盖源文件当另存也拒绝；不把公式字符串当属性/HTML 执行；不外部联网；新增/修改的公式文本受 XML 转义与 sheet name 字符白名单约束；拒绝 CDATA/嵌套标签/未闭合引号；写入后 `unzip -t` + 独立回读 + 重扫描确认无旧引用；错误分支零写。`libxml`/正则使用需避免回溯（手写扫描器，非正则全局替换）。
- 测试：新 `tests/xlsx-sheet-formula-rename-e2e.py` 生成/读取真实 xlsx（Python zipfile 构造）；harness 核心覆盖语法/XML/共享公式矩阵；回归 `xlsx-structure`、`xlsx-sheet-visibility`、`xlsx-formula-status`、`spreadsheet-writeback`、`spreadsheet-format` 等。

### 7.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `XLSXFormulaRewriteCore`（手写 tokenizer/元素改写/XML entity/不支持检测/plan/hash stats；进 harness） | 普通/引号/撇号/大小写/3D/definedName/共享主公式/CF/DV/表公式；字符串/外部/Sheet10 不改；未闭合引号/嵌套/CDATA 报错；新名引号转义；stats 计数；无旧名时幂等；大小写改名；上限 |
| Core 集成 | 更新 `XLSXSheetStructureCore`/Service 接口（rename 走 rewrite；delete 保留拒绝；Failure 新码；stats） | harness 旧 rename 拒测更新为新行为，delete 仍 `formula-reference`；parseWorkbook 等旧测全过 |
| Service/IO | `XLSXSheetStructureService.rename` 读取所有相关 XML、写回 changed parts、clearCalcChain、applyRecalc、backup/rollback、verify 独立重读扫描 | E2E：生成含公式/definedName/共享公式/表的 xlsx → rename → unzip 解包公式全部重写且 zip 有效、备份存在、另存不覆盖；再打开 Reader 正常；不支持图表/透视包拒绝且源字节不变；失败注入回滚 |
| 桥/文档 | 现有 `/documents/spreadsheet/sheet-op` rename 响应附加 stats；`docs/OFFICE-SUPPORT.md`/`BRIDGE.md` 更新 | 桥 E2E 改名成功返回 `formulaRewrite`；读写隐藏/结构回归；`check-routes` 通过（无新增端点） |
| UI | 改名成功提示/失败文案；旧 Sheet 管理回归 | 夹具/离屏快照或 AX：成功显示更新数、失败显示不支持原因；旧隐藏/改名 UI 不裁 |
| 定向 E2E + 回归 | 新 `tests/xlsx-sheet-formula-rename-e2e.py` 登记 `xlsx-sheet-formula-rename`；回归既有 xlsx/spreadsheet 套件 | 新 ≥18 全过；所有受影响旧测试更新预期并全绿 |

**依赖与批次**：Core tokenizer/rewrite + harness（批 1，先验证矩阵，不碰 Service）→ Service IO/备份/verify + 桥（批 2）→ UI 文案 + E2E/回归（批 3）。依赖 O-19/O-22 的 unzip/pack/verify/backup 与结构解析；不新增依赖。

### 7.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 错误重写导致公式语义变化/损坏 | 手写 tokenizer 区分字符串/引号/3D/外部引用；不碰缓存值/属性；fail-closed 只要不确定就拒绝；全部矩阵先 harness 后服务；写后没旧引用再验证；备份回滚；不自动修删除 |
| 支持面外文件（图表/透视/外部链接/文本框）被漏检 | 列出不支持部件与标记扫描；发现旧名 token 或 pivot sheet attr 匹配拒绝；未知 XML 公式标签不静默忽略（统计 `<f`/`<formula`/`definedName`/`Formula` 标签，未识别含旧 token 拒绝）；E2E 夹具含图表/透视 |
| XML 实体/引号编码破坏 | formula 内部文本先实体解码再 tokenize，输出规范 XML escape；不把 `"` 的实体/字面量混为结构；使用 Foundation/手工安全扫描；测试 `&amp;/&lt;/&gt;/&quot;/&#39;` |
| 大工作簿内存/超时 | 上限 128MB XML/单 part 64MB/公式 refs 500k，超限拒绝；线性算法；只读必要部件；Service 继续用 ProcessTimeout 30s zip/unzip；测试上限内性能基线 |
| 旧测试依赖“公式引用必拒绝” | 更新受影响的 expected；保留 delete 的拒绝语义测试；明确规划稿/文档行为变更；`formulaReference` 保留给删除；回归 `xlsx-sheet-visibility`/`xlsx-structure` |
| 行号/备份失败导致原文件风险 | in-place 只在临时目录完整打包验证成功后调用现有 `OfficeBackupHistoryService`；write 失败 `rollbackBackup`；另存路径存在直接拒绝不覆盖 |

---

## 8. ⑧ 运营能力 P-22：运营提醒多时段与星期选择（M）

### 8.1 用户场景

个人/小团队运营日历现在只能设一个每日提醒时间（默认 09:00），工作日与周末不能区分，想早晚各看一次队列也做不到。P-22 让用户设置最多 4 个本地提醒时段 + 工作日/周末星期掩码，按每个时段去重；应用迟到/重启时不会一连串补发历史提醒；通知仍走既有免打扰/预算/脱敏/运营工作台路由。

### 8.2 现状依据（2026-12-22 `main` `5d15d034` 复核）

- **PARTIAL** 配置/状态模型：`Features/Promotion/PromotionReminderCore.swift:5-24` `Config {enabled, hour, minute}` 单时段；`:26-45` `State {lastEvaluatedDay, lastDeliveredDay, lastOutcome, lastFiredAt}` 每日一条；`:117-130` `decide` 每日一次 + `isDueTime`（`:87-90`）单时刻，`markedEvaluated/markedDelivered` `:132-144`；`:146-168` config/state JSON encode/decode 无 `decodeIfPresent` slots。
- **PARTIAL** Store/timer：`PromotionReminderStore.swift:13-14` 偏好键 `promotion.reminderConfig` / `promotion.reminderState`；`:31-44` start + 60s timer；`:52-71` `updateConfig(enabled:hour:minute:)`；`:74-105` `runIfDue(now:forceTime:)` 调 `PromotionReminderCore.decide`，成功走 `ProactiveNotificationStore.shared.deliverPromotionReminder(title:body:dayKey:)` 后 `markedDelivered`；`:113-124` body 摘要。
- **EXISTS** 通知闸/路由/UI：`Features/Notifications/ProactiveNotificationStore.swift:77-118` `deliverPromotionReminder` 用 identifier `desire.promotion.reminder.<dayKey>`；`App/NotificationRouter.swift:58` 按 `identifier.hasPrefix("desire.promotion.")` 或 category 路由；`AgentWindowRoot.swift:15,65,132` 运营目的地；`PromotionReminderSheet.swift:7-115` 单 time Picker + enabled + Save；`AgentPanel.swift`/`PromotionCalendarSection` 打开 sheet；`AutomationServer+V0949.swift` `/promotion/reminders` GET/POST 与 DEBUG evaluate。
- **MISSING** 多时段列表/星期掩码/迁移/每时段去重/跳过原因/下次触发预览/多时段 UI。

### 8.3 设计契约

- 纯逻辑升级 `Features/Promotion/PromotionReminderCore.swift`（仍 Foundation-only，进 harness）：
  ```swift
  enum PromotionReminderCore {
      static let maxSlots = 4
      struct Slot: Codable, Equatable, Identifiable, Sendable { var id: UUID; var hour: Int; var minute: Int }
      struct Config: Codable, Equatable, Sendable {
          var enabled: Bool
          var slots: [Slot]          // sorted by (hour, minute), unique times; ≤4; nonempty if enabled
          var weekdays: [Int]        // Calendar weekday 1=Sun...7=Sat, sorted unique nonempty
          var hour: Int?             // legacy mirror first slot hour (decode fallback; encode for down-level)
          var minute: Int?           // legacy mirror
      }
      struct State: Codable, Equatable, Sendable {
          var lastEvaluatedDay: String?
          var lastDeliveredDay: String?
          var lastOutcome: String?
          var lastFiredAt: Date?
          var handledSlotKeys: [String]? // "dayKey#slotUUID", pruned to today's dayKey
      }
      enum Decision { case skipped(String); case empty(Summary, Slot); case notify(Summary, Slot) }
  }
  ```
  - Migration decode: if Config has `slots` → use it (sanitize/prune); else old `hour/minute/enabled` → one slot id? Need stable slot ID for dedupe/persistence. Deterministic UUID? Generate UUID once and persist on next save. For decode, can derive deterministic UUID from "legacy-<hour>-<minute>"? Or simply generate UUID; state had only day-level `lastDeliveredDay`; if today already delivered in v1 (`lastDeliveredDay == today`) we should not re-notify: store migration can set handledSlotKeys = [today + "#" + slot.id]? Slot id generated at decode differs each decode if not stored! Better Config decode creates fixed deterministic UUID from name/UUID namespace? Swift has no UUIDv5; could use a fixed UUID derived from hour/minute hash in Core (e.g., `legacySlotID(hour,minute)` deterministic 16-byte from SHA256; CryptoKit not imported in Foundation-only? CryptoKit is available; or just encode slot id as String? Model slot id as `String` `"legacy-0900"` / UUID for new. Simpler: `Slot.id: String`; new slots use UUID().uuidString; legacy migration id `"legacy-\(hour)-\(minute)"`. That avoids Core CryptoKit and deterministic). Use String IDs; hand-written Codable.
  - Config normalization/failure:
    - `enabled` false may allow slots empty? If disabled, keep slots if valid or default one 09:00? To preserve UX, editing disabled config still shows slots; normalize ensures at least 1 slot? Default `[Slot("09:00")]`, weekdays all 1...7; disabled with slots retained. Save disabled requires slots? Let default slots nonempty always; `no-slots` error only if user removes all (UI disables removing last? allow remove to 0? easier require at least 1 always; button disable at 1, error `no-slots` defensive). Weekdays nonempty always required (default all 7; UI prevents deselect last / error `no-weekdays`).
    - Validate hour 0...23, minute 0...59, unique slot times (case: same hour/minute) → `duplicate-slot`/`invalid-time`/`too-many-slots`/`invalid-weekday`/`no-slots`/`no-weekdays`.
    - Sort slots by minutes of day ascending, weekdays ascending; max 4.
    - Legacy encode: `hour = slots.first?.hour`, `minute = slots.first?.minute` written for downgrade compatibility; decode prefers `slots` if key exists (use hand `decodeIfPresent`), else legacy. State `handledSlotKeys` optional decodeIfPresent.
  - Decision algorithm (`decide(config:state:entries:now:calendar:forceTime:forcedSlotID:now)`):
    - If disabled -> `.skipped("disabled")`.
    - Validate config -> if invalid skip `"invalid-config"`.
    - dayKey; prune state handled keys to current day (Core returns normalized state? Decision should not mutate; Store uses `normalizedHandledKeys(state, day)` before/after; or Core decide takes `handledKeys` and derives). Define helper `pruneHandled(_ state:, day:) -> State`.
    - weekday = calendar.component(.weekday, from: now); if !config.weekdays.contains(weekday) -> `.skipped("weekday-skipped")` (do not mark handled; each tick skip quickly; lastOutcome updated? Store sets lastOutcome skip maybe no persist needed).
    - Determine candidate slot(s):
      - `forceTime == true` and `forcedSlotID != nil` → that slot (must exist).
      - `forceTime == true` (no id) → earliest slot not in handledSlotKeys today (if none -> skipped `"all-slots-handled"`); debug force at least evaluates.
      - normal: slots with minutes ≤ current minutes sorted; pick the **latest elapsed** slot; if none -> `.skipped("before-time")`; if its key already handled -> `.skipped("slot-already-handled")`; earlier unhandled elapsed slots are considered missed and should be marked handled? To avoid delivering them later when an earlier slot becomes latest? Since time moves forward, latest only moves later; earlier slots will never become latest again; but if app clock? On next day prune. We can mark all elapsed slots ≤ picked as handled/skipped? State update belongs to Store; Core can return `marksHandled: [String]`? Simpler: Store when decision skipped `"slot-already-handled"` does nothing; if picked slot handled, no need mark earlier. If later slot time arrives, it's unhandled and would pick latest (later) fine. If app starts after 2 slots and latest unhandled, it evaluates latest; earlier unhandled never evaluated because latest exists thereafter; okay. If user deletes latest slot later same day, earlier unhandled might fire unexpectedly. Prune/mark: on each delivery/evaluation decision, Store marks all elapsed slots ≤ selected as handled? To keep semantics "latest only, no catch-up burst", Core can return `dueSlot` and `supersededSlotKeys`? Or Store computes `elapsedSlotKeys(config, now)` and on evaluation marks them all handled (reason for earlier `"missed"`), then only deliver for latest. We can include in Decision `.notify(summary, slot, markKeys: [String])` / Store handles. For plan simplicity: `decide` selects latest elapsed slot; if already handled -> skipped; Store on evaluating selected slot adds selected key to handled (and Core helper `elapsedSlotKeys` lets Store add all elapsed keys to handled when any evaluation occurs, preventing stale earlier firing if latest removed). Define in contract.
    - Summary computed from `entries` (existing `summary(entries:now:calendar:)`, due draft/runbook not done); if total == 0 -> `.empty(summary, slot)`; else `.notify(summary, slot)`.
    - forcedSlotID must exist else `.skipped("unknown-slot")`; forceTime bypasses weekday? Existing forceTime bypasses due time but not enabled; for debug force, should it bypass weekday? Likely yes? Define `forceTime` bypasses time-of-day only, still respects enabled and weekday? Existing forceTime only bypasses isDueTime, not enabled; weekday new. For deterministic E2E, add `forceSlot` bypasses weekday? Simpler DEBUG uses config weekdays all selected; no need bypass. Keep weekday respected, forceTime bypasses time-of-day; forcedSlotID chooses slot. Document.
  - Store:
    - `updateConfig(enabled:slots:weekdays:)` validate, persist, timer management; also keep old key? Config JSON includes legacy mirrored hour/minute; fine. Legacy call signature can remain overload.
    - `runIfDue(now:forceTime:forcedSlotID:)`: get decision; skipped -> lastOutcome = reason, return reason (no state save except maybe handled prunes); empty -> update `handledSlotKeys` with selected + elapsed keys? lastSummary, lastOutcome="empty", persist state; notify -> compute body; call `ProactiveNotificationStore.shared.deliverPromotionReminder(title:body:dayKey:slotKey:)` with new slot identifier `desire.promotion.reminder.<dayKey>.<slotID>`; mark handled key(s), lastDeliveredDay/dayKey, lastOutcome=delivery, persist state; also mark superseded earlier slots handled so later day no stale firing. `lastOutcome` returned "notified" as before (or delivery result).
    - Notification store `deliverPromotionReminder(title:body:dayKey:slotID:)` default slotID nil for compatibility (old identifier if nil); identifier sanitize slotID to alnum `[A-Za-z0-9_-]` (no path chars).
    - State handled keys pruning: on load/run, filter keys prefix `dayKey#`? State persisted may have today's keys from previous run; prune before decision to keep size; cap ≤8 entries (maxSlots=4 plus previous day? just current day). If crash between delivery and save? Save state immediately after delivery; if delivery fails/held, outcome saved from delivery and key marked handled so no repeated notification spam. Existing behavior sets lastOutcome to delivery and marks delivered; mirror.
    - `lastEvaluatedDay`/`lastDeliveredDay` retained for bridge summary/backcompat; set on evaluation.
  - Notification body: keep existing format (overdue counts + due counts + up to 3 titles) perhaps add slot time line? Could title remain “Operations calendar reminder”; body prefix `String(format: "Scheduled %@", timeText)`? Localization keys. Keep body same plus optional slot time as first line? User likely sees which slot; add `Reminder at HH:mm` localized line or title; plan add `Time: HH:mm` line. Body tests v0.9.49 may expect counts; extra line okay? Existing E2E might check body contains counts/titles, extra line shouldn't fail unless exact. Keep body unchanged to minimize regression; identifier/slot differentiates. UI shows last slot in summary.
    - Bridge `/promotion/reminders` GET returns `{enabled,slots:[{id,hour,minute}],weekdays,hour,minute,lastOutcome,lastSummary?}`; POST accepts `enabled`, `slots?:[{id?,hour,minute}]`, `weekdays?`, legacy `hour/minute`; if `slots` present use it (ids preserved if provided valid unique? For update UI edits, IDs preserved for unchanged slots to keep dedupe; new slots client generates or server), else legacy single. Return normalized config; error codes. DEBUG evaluate body `{force?:bool, slotID?:string, at?:number(epoch)?}`? Existing debug evaluate likely `{force,now?}`; extend `slotID?`; maybe `now` for tests. Plan add `slotID?:string` and `now?` if not existing; tests can inject via debug.
    - UI `PromotionReminderSheet`: replace single time row with weekday chips/checkboxes (Sun-Sat or Mon-Sun localized week start; maintain mapping Calendar weekday 1=Sun..7=Sat; Chinese week starts Monday? Display order could be Mon..Sun? Mapping consistent; use array display order `[2,3,4,5,6,7,1]` maybe Chinese; plan says display order localized but values Calendar 1...7; simplest show Sun..Sat? We can specify Mon–Sun with values mapped; AX `promotion.reminder.weekday.<n>`); time slots list rows with hour/minute pickers (reuse 0..23/0..59) + delete button disabled if slots.count==1; Add Time button disabled if 4; compute next occurrence preview using `PromotionReminderCore.nextOccurrence(config:after:calendar:)` (pure) displayed with weekday+time; Save calls store.updateConfig; errors inline `DesireSheetNotice`. Sheet height maybe 560; use ScrollView if needed. Subtitle update: "Reminds you at up to 4 times on the selected weekdays while Desire is running…".
    - Localization: new keys ~20 trilingual; update existing subtitle string key maybe changes translations; format order check; test `check-localized-formats.py`.
- Bridge docs/ep/check-routes update; `AgentPanel`/`PromotionCalendarSection` no change except maybe header badge? Optional show next slot in notification section? Not needed.
- E2E:
  - New `tests/promotion-reminder-slots-e2e.py` area `promotion-reminder-slots`; verify config migration from v1 prefs (seed defaults via bridge? DEBUG endpoint can set legacy config JSON? With isolated instance can `defaults write`? Better bridge `/promotion/reminders` POST legacy hour/minute creates/read; migration test can use `POST`? Existing prefs file? Tests use bridge. Could add DEBUG `/diag/promotion-reminder/config` to seed raw legacy JSON? Or E2E directly uses `/promotion/reminders` legacy body and checks state. For true v1 JSON decode, harness covers; E2E can seed debug endpoint with raw JSON if needed. Plan include DEBUG seed/reset maybe existing endpoint evaluate only; could add `/diag/promotion-reminder/seed {rawConfig?:string,rawState?:string,clear?:bool}` if needed E2E; or harness sufficient for migration plus E2E legacy POST works. We can promise E2E uses bridge + debug evaluate with controlled `now`/`force` and seed entries via promotion APIs/fixtures.
  - Assertions: default config; set 2 slots weekdays only; at before time skip; at due slot 1 notify once with slot identifier; repeated same slot no second; slot 2 later notifies; next day resets; weekday skipped; empty queue no notify but slot handled; app offline/open after both slots delivers only latest once; force evaluate specific slot; persisted across restart; invalid slot/weekday/too many rejected zero write; notification history source promotion + router click target? existing route.
  - Regression: `promotion-calendar-reminders` (old v0.9.49 test may expect single config shape; keep legacy fields + default behavior; new `slots`/weekdays extra fields shouldn't break; old test expects exact? may update expected if needed? Plan says keep old behavior default one slot 09:00 and fields hour/minute, so likely pass), `promotion-calendar-conflicts`, `promotion-calendar-ics`, notifications.

### 8.4 状态机、真值表与错误码

状态/时刻表：
```
load config (v2 slots weekdays | v1 hour/minute -> one slot legacy ID, weekdays all) -> normalize
tick(now):
 disabled -> skipped(disabled)
 weekday not in mask -> skipped(weekday-skipped)
 find latest slot with time <= now (or forced slot)
 none -> skipped(before-time)
 slot already handled today -> skipped(slot-already-handled)
 queue empty -> empty(handle current+elapsed slots, persist)
 queue nonempty -> notify(identifier dayKey.slotID, handle current+elapsed slots, persist)
next slot later same day -> new key unhandled -> can notify again
next day -> prune handled keys -> fresh
```

| 场景 | 结果 |
|---|---|
| 旧配置 `{enabled:true,hour:9,minute:0}` | 迁移为单 slot 09:00 全星期；行为等价（每日一次） |
| `enabled:true, slots:[09:00,18:00], weekdays:[2..6]` 周一 08:59 | `before-time`，不通知 |
| 周一 09:00 | 通知（identifier `desire.promotion.reminder.2026-12-22.<slot1>`），标记 handled |
| 周一 09:00 再 tick | `slot-already-handled` |
| 周一 12:00（09 已发，18 未到） | 选已过的 09 slot → handled -> 静默；18:00 再发 |
| 周一 18:00，队列空 | `empty`，标记 handled，不通知；同 slot 不再评估 |
| 周日（未选） | `weekday-skipped`；所有时段不发 |
| 应用 08:00 未开，15:00 打开（slots 09/12/18） | latest elapsed = 12:00；只发一次，09 被标记 superseded 不再补发；18 正常 |
| 强制评估 slot2 | 忽略 before-time，按 slot2 算；仍要求 enabled+weekday+未 handled? 设计 force 可重评？用于 E2E：force 应允许同 slot 重评并标记？旧 `forceTime` 仍在同一日 `lastEvaluatedDay==day` 时是否跳过？旧 decide 是 `lastEvaluatedDay==day` 先于 force? Check old `decide`: enabled -> day -> if lastEvaluatedDay==day skip already-evaluated -> if !forceTime && !isDueTime skip. So old force can't bypass already evaluated. New multi-slot should not use day-wide `lastEvaluatedDay` skip; use slot keys. force evaluate with slotID should skip if slot already handled? For deterministic tests, they may reset state or use different slots; keep "handled slot still skipped" to enforce no duplicate; if they need re-eval they can advance day/change slot. Define force bypasses time only, not handled/weekday; `reset` debug can clear state for tests. Good. |
| 配置 slots 5 个/空/重复时间/非法 weekday/非法时间 | `too-many-slots`/`no-slots`/`duplicate-slot`/`invalid-weekday`/`invalid-time`；不写偏好/不改运行时状态 |
| 队列从空变非空但今天 slot 已 empty | 同 slot 不重发（记录 empty handled）；等下一 slot/次日 |
| 通知被免打扰/预算 hold | `deliverPromotionReminder` 返回 held；state marked handled（outcome=held）避免每分钟重试；lastOutcome 保留 delivery 结果 |
| 重启同一天 | 偏好 state 有 handled keys，不重发已发 slot |
| 损坏 config JSON | 回退默认 disabled + 单 09:00 全星期（不崩） |

错误码：`invalid-time`, `too-many-slots`, `no-slots`, `duplicate-slot`, `invalid-weekday`, `no-weekdays`, `invalid-input`；通知结果沿用 `delivered`/`held`/`locked` 等既有字符串；skipped reason：`disabled`, `weekday-skipped`, `before-time`, `slot-already-handled`, `unknown-slot`, `invalid-config`。

### 8.5 UI 线框（文字）

```
┌ Calendar Reminders ─────────────────────────────────────────────┐
│ [x] Reminder enabled                    (toggle)                │
│ Remind on:  [Mon][Tue][Wed][Thu][Fri][Sat][Sun]                 │
│ Times (up to 4)                                                 │
│   [09] : [00]  [Remove]                                         │
│   [18] : [00]  [Remove]                                         │
│   [+ Add time]                                                  │
│ Next reminder: Wed, Dec 24 09:00 (local)                        │
│ Today: 3 due · 1 overdue                                        │
│ Includes today's and overdue drafts plus unfinished runbook ... │
│ Last reminder: delivered (2026-12-22, 09:00) · 3 item(s)        │
│                                            [Cancel]? [Save]      │
└─────────────────────────────────────────────────────────────────┘
```
（无 Cancel 还是保留现有 footer Save；增加 Add time/Remove；weekday 至少选 1 个；AX：`promotion.reminder.slot.hour.<index>`、`promotion.reminder.slot.minute.<index>`、`promotion.reminder.addSlot`、`promotion.reminder.weekday.2` 等。）

### 8.6 性能与安全预算

- 配置≤4 slots，每 60s tick 计算 `PromotionCalendar.entries`（既有内存集合）+ O(slots*weekdays) 纯计算；无网络/文件/IO 重活；state JSON <2KB；handled keys ≤8；通知仍走既有闸门（锁屏/免打扰/预算/脱敏/历史）。
- 不新增同步域/账号字段；通知内容仅计数+截断标题（最多 3 条/60 字）+ 可选时间；不含正文/账号/cookie；identifier slotID 字符白名单避免路径/注入；force/seed DEBUG-only 不暴露生产接口。
- 不自动改期/发布/发消息/写 EventKit；timer 仅在 enabled 时运行，disable 取消；无新权限请求。
- 测试：新 `tests/promotion-reminder-slots-e2e.py` ≥16 checks；回归旧 promotion reminders/ics/notifications。

### 8.7 实现拆解与验收矩阵

| 层 | 内容 | 断言 |
|---|---|---|
| Core | `PromotionReminderCore` v2 Config/Slot/State/迁移/normalization/decide/nextOccurrence 纯逻辑；进 harness | v1→v2 迁移（legacy id、hour/minute 镜像）；4 slot 上限/排序/重复/时间/weekday 校验；decide 每时段一次/工作日/weekday-skipped/空队列/迟到只最新/force slot；handled keys 当日清理；encode/decode 旧状态兼容 |
| Store/Notification | `PromotionReminderStore` updateConfig/runIfDue/state 持久化/日志；`ProactiveNotificationStore.deliverPromotionReminder` slotID identifier；路由验证；`DesireApp` 启动 timer 不变 | E2E：桥配置两时段、注入/推进 now、同 slot 去重、次日重置、重启保留、空队列/held 不重发、legacy 配置迁移、损坏回退；通知历史 source=promotion；identifier 正确 |
| 桥/文档 | `/promotion/reminders` GET/POST 扩展 slots/weekdays（兼容 hour/minute）；DEBUG evaluate 支持 slotID/now/reset?；ep/BRIDGE/check-routes；`docs/BRIDGE.md` | 桥响应/错误码/零写；旧 body 仍可设置单时段；新 body 两时段 roundtrip；DEBUG force 验证定时行为 |
| UI | `PromotionReminderSheet` weekdays chips + slots 列表/增删 + next occurrence + last outcome；三语/AX/离屏快照 | 快照 `promotionreminders` 更新：多时段/星期/Add time/next；小窗滚动不裁；AX 添加/删除/星期/保存；错误（无星期/重复时间/5 个不可添加）；旧 Calendar Sheet 回归 |
| 定向 E2E + 回归 | 新 `tests/promotion-reminder-slots-e2e.py` 登记 `promotion-reminder-slots`；回归 `promotion-calendar-reminders`/`promotion-calendar-conflicts`/`promotion-calendar-ics` | 新 ≥16 全过；旧单时段行为回归仍绿（或仅按新输出兼容校验）；Debug 0 error |

**依赖与批次**：Core 迁移/first（批 1，纯 harness 先把时段/星期/去重定死）→ Store/Notification + 桥（批 2）→ UI + E2E/回归（批 3）。依赖既有通知闸/运营日历；无跨条目依赖。

### 8.8 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 多时段重复通知/骚扰 | 每 `dayKey#slotUUID` 只触发一次；latest-elapsed 防补发风暴；handled 状态持久；空队列也记录；免打扰/预算照走；默认仍 09:00 单 slot（旧行为） |
| 旧配置/状态迁移丢设置或重复提醒 | Config/State 手写 `decodeIfPresent`；v1 配置迁移单 slot 全星期；今天已发（lastDeliveredDay==day）时把 legacy slot 标为 handled（Store 迁移）；harness + E2E 重启同天断言；损坏回退 disabled 不崩 |
| 星期口径/时区错位 | 统一 Calendar weekday 1=Sun…7=Sat，UI 展示做本地化顺序但 AX/value 固定 calendar 值；`Calendar.current` 本地时间，测试用固定 now/calendar；文档写清 |
| 通知 identifier 变化影响历史/路由 | `NotificationRouter` 已按 `desire.promotion.` 前缀匹配；新 identifier `dayKey.slotID` 仍匹配；旧 identifier 仍可读；session 测试验证点击路由；slotID 清洗避免非法字符 |
| 状态文件增长/损坏 | handled 仅保留当日≤8；State JSON 小；损坏 fallback 默认 State；写入走既有偏好/Disk 方式；DEBUG seed/reset 只用于测试并文档标注 |

---

## 9. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

### ⑪ DPP：本版无 DPP 功能变更（已完成盘点）

- 盘点范围：`docs/DPP-PROTOCOL.md`、`DPPStudio*`、`DPPAdapterStore/Trust/UpdatePrefs`、`DPPSelectorHealth*`、`DPPPublisherTrustSheet`、`ApprovalHistoryAuditCore`、`/dpp/*` 桥。v0.9.49 F-20 已交付忽略更新/信任/版本钉住/设置管理 Sheet；v0.9.50 不新增协议字段、不新增 DPP 适配器/端点/Studio UI，不改 DPP 的 planHash/一次性票据现有语义（A-21 只接 4 个通用工具，`pageAction` 仍走 DPP 自己的 `DPPStudioExecutionCore` 票据流程）。
- 回归保证：A-21 改动审批闸但仅对 `enforcedTools` 生效，DPP `pageAction` 不进集合；回归跑 DPP 动作预检/Studio 执行/审批相关定向（具体 area 从 `tests/targeted.json` 取 `dpp-*`）。若实现时发现 DPP 路径被 A-21 影响则必须修复并记录，不扩大范围。

### ⑫ Website：本版无改版

- 不发版不改站点；发版日仅执行站点清单：版本号、下载链接、SHASUMS、What's New 截图/文案、sitemap/llms/FAQ 同步（由 release 流程既有脚本/清单完成）。不新增页面/重构 SEO；若 v0.9.50 发版，按 `website/README.md` 与 `VERSION-PLANNING.md` §4.2 对齐。

### ⑬ desire-tools：本版无 Rust 改动

- 不新增 Rust 提取器/工具/下载器/代理能力，不改 `crates/` 与 sidecar；`scripts/check-rust.sh` 仍按发版流程既有规则执行（无改动不新增专项）；不在本版规划 sidecar-e2e 新面。E2E 中涉及现有 sidecar 的回归保持通过。

---

## 10. 跨条目契约、批次与依赖

### 10.1 跨条目共享契约

- **审批/工具边界**：A-21 不新增工具名；F-22 只扩展现有 `getPageSnapshot` 参数与 ref 语义；W-22 只给既有 `scheduleWorkflow` schema 增可选 `timeZone`；V-22/I-21/O-23/P-22 只扩展既有桥/UI，不新增 Agent 工具名。`tests/check-routes.py` 静态工具夹具仍通过（工具 catalog 数量报告为不变；A-21 新 DEBUG/桥端点、F-22 DEBUG 端点、W-22 新调度端点、V-22 新视频库端点、I-21 v2 端点、P-22 扩展既有端点都要 ep + BRIDGE + check-routes 同步）。
- **持久化兼容**：所有新增持久化字段 Optional + 手写 `decodeIfPresent`：A-21 `PendingApprovalSnapshot.actionPlan` / `ApprovalHistoryEntry.actionPlanHash` / `Conversation.pendingApproval` 旧文件；F-22 无持久化；W-22 `ScheduledTask.timeZone` 已有 Optional（不改结构）；V-22 新 JSON 容器版本化且损坏回退；I-21 pack schema 版本化；O-23 无新持久化；P-22 `PromotionReminderCore.Config/State` 手写 `decodeIfPresent` 兼容旧 JSON。所有 JSON 写前 `.bak`/原子替换/读回按现有约定（I-21/V-22/服务已有目录/文件用对应服务）。
- **错误前缀**：所有模型可见工具失败统一 `Error: ` 前缀；新增工具错误码/桥错误码在 docs/BRIDGE 与测试断言中登记；CLI 错误按退出码契约。禁止新增 `UserDefaults.standard`（`AppPrefs.defaults`）；新 UI 用 `.tint`/现有样式；新 Sheet 用 `DesireSheetScaffold`（`check-sheet-scaffold.py` 基线 183/183 不会因新 Sheet 退化）；新增 UI 文案全部三语并过 `check-localized-formats.py`（格式占位顺序与英文一致，省略号/大小写不撞键）。
- **可发现性**：新桥端点/新 CLI 命令/新 Sheet/按钮 AX/三语/`docs/BRIDGE.md`/`docs/OFFICE-SUPPORT.md`/规划稿；`WhatsNewCatalog` 仅发版前按 ≥3 条三语；不提前写 release。

### 10.2 批次与顺序

| 批次 | 内容 | 独立提交/验证 |
|---|---|---|
| 批 1（基础/纯逻辑/不碰核心回合） | B-23 资源+Core；A-21 Core/Service+preview 桥；F-22 Core+JS；W-22 Core；V-22 Core；I-21 Core v2+legacy normalize；O-23 Core tokenizer/rewrite；P-22 Core v2+迁移 | 每项独立提交；harness `testV0950Core` 分节/新增 `tests/run.sh` SOURCES 并先跑对应纯逻辑断言；不称完成（无 UI/接线） |
| 批 2（接线/Store/桥，按风险先 A-21/O-23/F-22） | A-21 gate/ticket/恢复/UI+E2E；O-23 Service/IO/backup/verify+桥+E2E；F-22 Swift ledger/缓存/失效/ref helper+E2E；W-22 Scheduler/工具/桥；V-22 Store/IO/VideoEditorStore/桥；I-21 v2 Service/5 Store 回滚/桥；P-22 Store/Notification/桥 | 每项独立提交+对应定向 E2E；A-21 批次后单独跑审批/恢复/DPP 回归；O-23 后跑 xlsx 回归；Debug 构建尽量零警告 |
| 批 3（UI/E2E/文档收口） | B-23 CLI 接线+E2E；W-22 UI/批量 Sheet；V-22 ColorLookSheet；I-21 ImagePresetLibrarySheet；P-22 ReminderSheet；各 docs/三语/可发现性；全量 harness（`tests/run.sh` 全 SOURCES）；定向回归集合 | 各项目标定向数字记入规划稿 §14；全量 harness 10583+ 新增全过；Debug build 0 error；所有静态检查（routes/conventions/sheet-scaffold/localization/targeted/whatsnew-not-required） |
| 发版（用户说「发」后） | 合 main/release 分支闸门等按 `VERSION-PLANNING`/AGENTS；本规划不调度 | 不在此阶段执行 |

- 批 1/2 不要并发构建；长 harness/Release 构建后台等待通知，构建期间不改仓库/不并发测试（遵守机器 memory）。每项一个提交；本规划提交只含计划+索引文档。

---

## 11. 统一验证矩阵、五维证据与 Day-0 Go/No-Go

### 11.1 五维证据（每项必须随交）

| 维度 | 要求 |
|---|---|
| 1 声明/配置 | 新契约/端点/参数/限制/错误码写进代码注释 + `docs/BRIDGE.md`/OFFICE 等；不宣称未实现能力 |
| 2 执行接线 | Store/UI/桥/工具/CLI 真正调用新 Core/Service；静态检查 routes、`tests/run.sh` SOURCES、`tests/targeted.json` 登记；无死代码 |
| 3 可见结果 | 模型工具结果/CLI stdout/桥 JSON/UI 结果与文案符合设计；三语/AX/离屏快照按项验证 |
| 4 持久/重开 | 会落盘项（A-21 快照/历史、V-22 全局库、I-21 stores/资产、P-22 config/state、W-22 tasks、O-23 xlsx备份）重启/重开/独立读取验证；旧文件缺键解码 nil |
| 5 异常恢复 | 失败/超限/损坏/stale/取消/回滚/零写逐项断言；备份存在时回滚；不留半写/半文件/孤儿资产/错误票据 |

### 11.2 每项验收矩阵摘要

| 条目 | Harness Core | 定向 E2E（新增 area） | 主要回归 |
|---|---|---|---|
| B-23 | CLI 能力 schema/指南路径/错误码 | `desire-cli-skill`（≥10） | `desire-cli`、现有 `v0948-deep` 相关 CLI |
| A-21 | Preview hash/ticket/redact/Codable | `approval-change-preview`（≥18） | `approval-explain`、`approval-history-audit`、`agent-tool-toggle`、DPP 执行/审批相关、`v0949-features` |
| F-22 | Scope/RefToken/ledger/stale/locator 校验 | `page-snapshot-scope`（≥18） | `v0948-features`/DPP snapshot、`click-ledger`、表单相关 |
| W-22 | 时区/偏移/nextRun/plan/undo | `schedule-timezone-batch`（≥16） | `workflow-schedule-recurrence`、`workflow-edit`、`workflow-config-history` |
| V-22 | 全局库 CRUD/复制/applyGrade/上限 | `video-colorlook-library`（≥16） | `video-color-look`、`video-color-look-batch`、`video-lut-health`、`video-project-pack` |
| I-21 | v2 roundtrip/legacy/plan/limits/assets | `image-preset-pack-v2`（≥22） | `image-preset-pack`、`image-watermark-preset-pack`、`image-brush-preset`、`text-presets` |
| O-23 | tokenizer/3D/quotes/definedNames/shared/reject | `xlsx-sheet-formula-rename`（≥18） | `xlsx-structure`、`xlsx-sheet-visibility`、`xlsx-formula-status`、`spreadsheet-writeback`、`spreadsheet-format` |
| P-22 | Config v2 迁移/decide/slot dedupe/prune | `promotion-reminder-slots`（≥16） | `promotion-calendar-reminders`、`promotion-calendar-conflicts`、`promotion-calendar-ics`、通知相关 |

### 11.3 静态/全量门与 Day-0 Go/No-Go

- 每项开始前做 **Day-0 快照**（不改代码）：
  - 复核本稿 `file:line` 仍存在；如文件行号漂移以符号/功能为准并更新规划证据。
  - A-21：确认 `gate`/`resolveApproval`/`resolveRecoveredApproval`/审批 UI 路径和 4 个工具 handler 当前签名；先用一个最小 fake-model 审批夹具验证现有 allow/deny/recovered 基线，再改。**No-Go**：若 `requestApproval`/`PendingApprovalSnapshot` 与现有恢复路径无法在不改旧会话解码的前提下接入，或 `fullAccess`/DPP 分支被误触 → 缩为 2 个工具或延后，不硬改。
  - O-23：确认 `OfficeBackupHistoryService`、`SpreadsheetViewerView` 改名调用、`XLSXSheetStructureCore.delete` 引用拒绝、`SpreadsheetXLSXWriter.applyRecalc` 可用；手工生成含 `Sheet1!A1`、`'Data 2025'!B2`、3D、definedName 的最小 `.xlsx`，确认现状报 `formula-reference` 且 unzip 可读；确认 LibreOffice/QuickLook/Desire Reader 能打开基线样本用于回归。**No-Go**：若 Safari/QuickLook 无法打开基线，不得宣称兼容；若备份/回读服务不可用，先修依赖。
  - F-22：确认所有 ref 消费工具列表（`rg "ref"` 在 DOMTools/PageTools/Execution）与 `callAsyncJavaScript` 参数传递；确认 `runToolChain` 调用链；最小页面验证现有 e1 可用。**No-Go**：若 ref 校验无法在统一入口拦截且遗漏 >0 个写工具且无法逐一覆盖，不换 ref 格式/不宣称 stale 保证，退回只加 scope+ledger 诊断。
  - W-22/V-22/I-21/P-22/B-23：确认对应 Store/JSON/端点/打包路径；I-21 确认旧 v1 测试基线可跑；V-22 确认 `DiskStore`/StorageRoot 权限；P-22 确认旧提醒 E2E 基线。
- 实现完成每项后按 `VERSION-PLANNING` 第 4 节把定向数字记进本稿 §14；全量 harness 只在最终收口跑一次全 SOURCES（构建耗时长，后台等通知）；Debug 构建验收；不重跑已绿检查（除非改动触达）。
- 发版只由用户明确说「发」触发；届时按 AGENTS + VERSION-PLANNING：合 main、`scripts/release-gates.sh 0.9.50`（Release 增量+冒烟）、`release.sh 0.9.50`。本版改动触及 Agent 审批/回合与页面观察（A-21/F-22），发版按 §4.2 评估是否跑一次 190 全量（改动面规则；由发版执行时核定并在发版记录写明）；单人评估/eval/性能按当次改动面选择，不额外要求前台授权。

---

## 12. 风险登记、候补池与完成定义（DoD）

### 12.1 全局风险登记

| 风险 | 影响项 | 缓解/回退 |
|---|---|---|
| 审批闸改动回归导致正常对话卡住/审批不弹 | A-21 | 仅 enforcedTools + 询问分支；旧快照/旧路径回归；ticket/恢复失败必须 resume denied 不挂 continuation；异常立即回退到无预览审批（保留四工具生成器作为可选） |
| ref 代际格式变更让既有 E2E/夹具失败 | F-22 | 只改 Agent 输出；更新唯一硬编码夹具与 toolDefs/提示词；旧裸 ref 返回清晰原因可重读；JS/Core 都可独立回归 |
| XLSX 重写破坏公式/文件 | O-23 | fail-closed + 扫描矩阵 + 备份/回滚 + 独立回读；先临时目录验证再备份替换；不支持结构拒绝；E2E 用独立解包核对 |
| 多 Store 预设包 apply 半写 | I-21 | 全量预览校验；捕获旧值；故障注入回滚；asset 临时写/清理；旧 API 不动 |
| 全局库/预设库文件损坏或覆盖 | V-22/I-21 | `.bak`+临时写+读回；损坏保留副本并降级空/回退；不覆盖源包/图片；大小/数量上限 |
| 批量时区/偏移导致意外调度变化 | W-22 | preview+planHash+fingerprint；行级 skip 不可选；不立即触发；内存 undo；跨日/跨月规则测试 |
| 多时段提醒重复/骚扰/迁移重发 | P-22 | 每 slot/day 去重持久；latest-elapsed；handled 当日清理；旧配置迁移兼容测试；通知闸 |
| 本地化/格式/键冲突 | 全部新 UI/CLI | 批量前先 `rg` 检查新键与现有撞省略号/大小写；en/zh-Hans/zh-Hant；`check-localized-formats` 通过；不改已有键语义 |
| 构建机时/并发/长时测试 | 流程 | 批 1 全 harness 可分段；批 2/3 定向；不并发 xcodebuild/harness；长构建后台等通知；不在构建期间改仓库 |

### 12.2 候补池（未进入本版，后续逐步完善）

- F-21（§2.14）：Agent 任务页归属与显式交还/收尾（本版未选，保留；与 F-22 有协同）。
- A-01 后续解释增强、MCP 写操作预览、审批策略模板（A-21 后续）。
- 书签导入导出统一格式/报告历史；DPP 更新渠道/批量更新（需单列并评估同步域）；W 条件触发/错峰模板；V 全局库导入导出/缩略图；I 逐图水印参数/任务链模板；O 删除/复制公式重写、图表/绘图复制、工作表保护；P ICS 导入对照/多日历/平台 L2–L4（需真实授权与测试账号）。
- 所有候补只保留在规划/backlog，不是本版承诺；进入后续版本前重新 grep/读码取证。

### 12.3 规划/实施 DoD

- 规划阶段（本提交）：只改 `docs/ROADMAP-0.9.50-PLAN.md`、`docs/ROADMAP.md`、`docs/README.md`、`docs/ROADMAP-BACKLOG.md`；无代码/测试/本地化/构建改动；`git status` 只含这三四份文档；不推送/不合 main/不发版。
- 实施阶段每项 DoD：Core harness 全过并登记 `tests/run.sh` SOURCES；定向 E2E 新增并登记 `tests/targeted.json`；静态门（`check-routes`、`check-conventions`、`check-sheet-scaffold`、localization/format）通过；五维证据与偏差写入本稿 §14；独立提交（一功能一提交，别混）；Debug 构建成功；不新增未声明依赖/同步域/工具名（除明确扩展既有参数）；失败/回退路径有测试证明零写。
- 版本收口 DoD：八项全部验证或按裁剪规则显式记录短缺；全量 harness 数字、定向 E2E 数字、Debug 构建、回归记录进 §14；然后等待用户「发」走发布流程。

---

## 13. 规划检查记录（2026-12-22）

- 基线：`git status` clean，`main` = `origin/main` = `5d15d034`（v0.9.49 已发版，tag `58f696a9` / 构建 690；闸门回执 `cf586bcf`；工作区干净）。未改任何产品代码/测试/CI；只读 grep/读码核对。
- 既有机制复核（避免重复立项）：
  - CLI：`DesireCLI/main.swift:58-79,274-289,318-454`、`CLIContractCore.swift:5-25,217-221`、`scripts/build-cli.sh:21-22`、`project.pbxproj:161`、`CLIControlService.swift:179-199`、`CLIControlSettingsSection.swift:4-57` → 确认无 `skill`/`help --json`；v0.9.50 只增这两个只读入口。
  - 审批：`AgentApproval.swift:23-40`、`AgentSessionStore.swift:6270-6860,6946+`、`ToolApprovalBar.swift:14-41,111-140`、`ApprovalHistoryEntry.swift:4-13`、`ApprovalPolicyStore.swift:138-150`、`DPPStudioExecutionCore.swift:292-352`、`MemoryImportPlanCore.swift:152-167`、工具四个 handler 行号 → 确认无结构化 preview/通用一次性票据；复用 DPP planHash 模式而非重造 DPP 流程。
  - Snapshot：`Definitions.swift:14-21`、`PageTools.swift:14-98`、`dom-tools.js:90-117,325-443,764-800,932-964`、`PageObservationCache.swift:14-75`、`PageObservationCore.swift:16-28`、`Execution.swift:199-213`、`PeekCenter.swift:18-179` → 确认无 scope/代际 ref/locator；旧 eN 缓存/失效 hook 局限已定位。
  - W-22：`AgentScheduler.swift:74-76,575-608,1730-1895`、`WorkflowScheduleSheet.swift:4-17,150-214`、`TaskCalendar.swift:9-26`、`AutomationServer+AgentData.swift:267-270,433,557,583,600`、`AutomationServer.swift:1277`、`AgentTasksView.swift:1283-1291` → 确认时区内核已有但 UI/批量缺。
  - V-22：`ColorLookCore.swift:5-45,83-146`、`VideoEditorStore.swift:946-1006`、`ColorLookSheet.swift:15-35,172-205`、`VideoColorLookPackCore.swift:5-55`、`VideoColorLookPackService.swift:46-122,189-240`、`ColorGrading.swift:218` → 确认只有工程内 Look/迁移包，无全局库。
  - I-21：`ImagePresetPackCore.swift:7-33,100-132,202-227`、`ImagePresetPackService.swift:158-239`、`ImageWatermarkPresetPackCore.swift:5-45,235-259`、`ImageWatermarkPresetPackService.swift:5-120,330-440`、`AutomationServer.swift:613-615`、`AutomationServer+V0949.swift:495-498` → 确认两套格式/服务并存，无统一 v2。
  - O-23：`XLSXSheetStructureCore.swift:6-60,213-253,310-340,519-520`、`XLSXSheetStructureService.swift:77-175,176-332`、`OfficeBackupHistoryService`、`SpreadsheetViewerView`/`AutomationServer+V0948.swift` → 确认 rename 目前遇公式引用直接拒绝、无重写；备份/verify 可复用。
  - P-22：`PromotionReminderCore.swift:5-45,117-168`、`PromotionReminderStore.swift:13-105`、`PromotionReminderSheet.swift:7-115`、`ProactiveNotificationStore.swift:77-118`、`NotificationRouter.swift:58`、`AutomationServer+V0949.swift` → 确认单时段、无星期/多 slot/迁移。
- 与上一版/历史未冲突：v0.9.49 已发版并在 main；未复用其已交付功能作为本版成果；未改历史规划稿；未写入 `[Unreleased]` CHANGELOG（规划阶段按规则不写）；未改 `tests/targeted.json`/`Localizable.xcstrings`（实施时再写）。
- 下一步：等待用户说「开始」后创建 `feat/v0.9.50`，按批 1→2→3 实施；本规划 commit 不推送。

---

## 14. 实施记录（2026-12-22，已发版）

- **分支**：`feat/v0.9.50`（从 `main` `a18c11c0` 规划提交切出；未推送/未合 main/未发版）；实现提交 `04100c6e`（B-23）→ `c7574f86`（P-22）→ `22555728`（W-22）→ `18f41bc2`（V-22）→ `04051115`（I-21）→ `9f58bf81`（O-23）→ `29202254`（A-21）→ `2402b9d1`（F-22）→ 集成/测试/文档 `a54d799b` → 打磨 `d8421fec`。
- **八项落地**：① B-23 CLI `skill`/`help --json` + 随包指南（`DesireCLI/desire-skill.md` 打包至 `Contents/Resources/CLI/`）；② A-21 `ActionPlanPreviewCore/Service` + 四工具变更预览/脱敏 + approval snapshot Optional `actionPlan`（手写 decodeIfPresent）+ `ApprovalHistoryEntry.actionPlanHash` + 120s 单次票据与执行前重算 + 主/子代理执行闸 + 恢复不授旧权 + 审批卡预览；③ F-22 `PageSnapshotContractCore` + `PageSnapshotLedger` + `dom-tools.js` scope/generation ref/locator/失效 + 缓存 key + 接管 hook；④ W-22 `ScheduleTimeZoneCore` + `AgentScheduler` 批量计划/应用/撤销 + WorkflowSheet 时区 + Task 时区编辑/批量 Sheet + `scheduleWorkflow.timeZone`；⑤ V-22 `VideoLookLibraryCore/Store` + `VideoEditorStore` 全局 grade/复制 + `ColorLookSheet` Project/Global + 桥；⑥ I-21 `ImagePresetPackV2Core/Service` + 统一 Sheet（五类+资产）+ 旧端点保留；⑦ O-23 `XLSXFormulaRewriteCore` + Service rename 接线/备份/回滚/stats + Viewer 提示 + 桥 stats；⑧ P-22 `PromotionReminderCore/Store/Sheet` 多时段/星期/迁移/每时段去重 + NotificationStore slot identifier + 桥扩展/DEBUG reset。
- **验证数字**：harness **10637/0**（新增 `testV0950Core` + `tests/run.sh` 6 个新 Core；含 O-23 3D/表/CF/DV、A-21 preview Codable/票据、F-22 limits 等加强断言）；`python3 tests/v0950-e2e.py` **67/67** 全过（8 区：cli-skill 6、promotion-reminder-slots 12、schedule-timezone-batch 12、video-colorlook-library 10、image-preset-pack-v2 12（含真实 PNG 图片水印资产导出/导入/undo）、xlsx-sheet-formula-rename 4、approval-change-preview 8、page-snapshot-scope 8）；回归 `desire-cli` 31/31、`promotion-calendar-reminders` 12/12；本地化 **11168** 键（新增 120 三语）、格式检查 1404 键 0 问题；`check-routes.py` 1226 documented/1288 dispatch inventory ok；`check-conventions.py` 2085 文件零违规；`check-sheet-scaffold.py` 185/185；`check-targeted.py` 414 面；Debug arm64 构建 **0 error / 0 warning**（final build5）。
- **打磨补丁（`d8421fec`）**：`/agent/tasks` 列表新增 `id`（W-22 任务 ID 预览/应用可测）；A-21 `scheduleWorkflow` 预览校验 inputs 约束、修正同名任务提示文案、恢复审批卡展示预览过期说明与“继续并重新预览”按钮；O-23 tokenizer 支持带引号的 3D range `'Sheet 1:Sheet 3'!` 并补 table/CF/DV/非法字符串 harness 断言；I-21 E2E 新增真实 PNG 图片水印预设导出（`images/<sha>.png` 资产校验）/导入保留图片预设/undo 清理断言。
- **已记录偏差/边界**：B-23 wire request schema 保持 1，help/skill JSON 能力 schema=2；A-21 仅 4 个 enforcedTools 进预览/票据（保留 fullAccess/已配置 allow 旧语义），恢复旧快照不授予执行权，桥 `allowTurn/alwaysAllow` 返回 `plan-requires-once`；F-22 失败副作用动作也触发失效（fail-closed），旧裸 ref/导航/接管/新快照后 `stale-ref`；W-22 月度跨日平移 `day-carry-unsupported` 跳过、once 过去跳过（bridge task list 已补 `id`，预览/应用均支持 names/taskIDs）；V-22 应用到纯文字/无视觉目标返回失败零写（需视频轨片段），LUT 健康门禁与全局库 `.bak` 恢复已实现；I-21 v2 manifest 允许总 380/水印 30，通用四类仍沿用 v1 planner 总 300/单类上限（已用真实 PNG 图片水印资产跑通导出/预览/应用/undo）；O-23 图表/透视/外部等仅支持检测拒绝，删除工作表仍拒绝公式引用；P-22 多时段/星期/去重/迁移通过 Core+桥 E2E，UI 未做人工视觉走查（仅构建）；What’s New、版本号、release 闸门/双架构构建留待「发」。
- **回退点**：所有变更集中在 `feat/v0.9.50` 未合 main；单功能可独立 revert 对应文件；旧持久化字段均 Optional + `decodeIfPresent`；旧 `/image/presets/*`、`/image/batch-watermark/presets/*` 端点未改。

---

## 15. 发版记录（2026-12-22）

- 用户说「发」。`feat/v0.9.50` 快进合入 `main`（规划 `a18c11c0` + 实施 `04100c6e`…`2402b9d1` + 集成 `a54d799b` + 打磨 `d8421fec` + 文档 `f6f500dc`/`75e3bfa6`）；`scripts/release-gates.sh 0.9.50` 回执提交 **`1248facb`**（receipt 记录被测提交 `75e3bfa6`；`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；`190/agentEval/perf/harness` 按闸门口径 skipped，harness 由 release.sh 复跑）。
- `scripts/release.sh 0.9.50` 从 main 创建并推送 `release/v0.9.50`，冻结提交 **`80a81418bb3ff16e81fd659617d09502d29499cf`**（版本 0.9.50 / 构建 **691**；CHANGELOG 冻结、pbxproj 版本号、website zh/en、llms.txt、sitemap、What's New 同步）；脚本内 harness **10637/0**、本地化 **11176** 键、What's New **56** 条最新 0.9.50、Rust fmt/clippy/test 全过。
- 本地双架构构建/签名/打包/上传/回验（稳定自签 `~/.config/desire-signing/env.sh` = **Desire Local Signing**，`DESIRE_SIGNING_ENV` 未设、未启用已吊销 Apple 证书）：arm64 Release 0 警告，x86_64 Release 0 警告；arm64 主程序/sidecar/CLI 架构校验通过；x86_64 无 Rosetta 环境跳过 sidecar/CLI 执行握手（架构与签名校验通过）；`ditto` 打包后 SHA-256 三方一致、解包版本/架构校验通过。
- 资产（GitHub Release v0.9.50）：`Desire-v0.9.50-macos-arm64.zip` **84,251,525 B** SHA-256 `be9141ce4791308bc344dbcaff8d396dab2b5accd575b00fe5ea2ea16f2118f1`；`Desire-v0.9.50-macos-x86_64.zip` **88,610,216 B** SHA-256 `8d37b790e0000a78dd83806463008aeb4694a81e537d629c2777ed49d5af68fb`；`SHASUMS256.txt` **195 B** SHA-256 `288e49c2af3fd1c2f0856070b637ec9299e887f7028dbf1fe28b8a9bb226fcac`；`rollout.json` **35 B** SHA-256 `f8a512c4576b04219ce0a35f56e7f6ab342df426f883564aef341be1469e5aeb`。tag `v0.9.50` → `80a81418bb3ff16e81fd659617d09502d29499cf`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.50 。
- 验证汇总：harness 10637/0；新定向 67/67（8 区）；回归 `desire-cli` 31/31、`promotion-calendar-reminders` 12/12；本地化 11176 键三语齐全、格式 1404 键 0 问题；What's New 56 条最新 0.9.50（4 条三语）；Debug 构建 0 error / 0 warning；静态门 conventions 2085 文件零违规 / sheet-scaffold 185/185 / targeted 414 / routes 1226 documented·1288 dispatch inventory ok / CHANGELOG verify 通过。
- 发版判定：本版改动触及 Agent 审批/回合与页面观察（A-21/F-22），按 §11.3 评估 190/eval 为按需闸门；本次按用户「发」要求执行默认闸门（Release 增量 + 冒烟）与 release.sh 全量 harness/Rust，`190/agentEval/perf` 记录 skipped 未额外占用前台；新 Sheet 未逐项 AX/快照 E2E 的边界沿用 §14。
- 清理与边界：清理封闭实例、`defaults delete me.siwi.Desire.automation`，确认无残留测试进程/8799 监听；未触碰 `/Applications/Desire.app`；未新增同步域/工具名/Rust 能力。`release/v0.9.50` 已推送并合回 `main`；发版文档回填见本稿与 `ROADMAP.md`/`README.md`/`ROADMAP-BACKLOG.md`/`AGENT-HISTORY.md`。后续迭代路线见 §12.2。
