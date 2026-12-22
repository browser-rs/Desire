# v0.9.48 规划稿（2026-12-22）—— 找得回 · 理得清 · 带得走

> **状态**：**已发版（2026-12-22，tag `v0.9.48` → `42cc1276` / 构建 689；闸门回执 `31aa9d4a`；`release/v0.9.48` 已合回 main 并推送）**。基线 `main` / `409d8dac`；规划 `9656a592` → 首轮实施 `dbad8c78` → 文档 `7de23cdf` → 发版前深耕 `7fdddf96` → 文档 `47b9a0c2` → What's New `6ecc0535` → 闸门回执 `31aa9d4a` → 冻结 `42cc1276`。八主题八项全部落地：harness **10526/0**、本地化 **10887** 键（含 0.9.48 What's New 三语）、What's New **54** 条最新 0.9.48、`v0948-features` **27/27**、`v0948-deep` **87/87**、Sheet **178/178 Scaffold / 0 旧 Sheet**、`GET /` endpointCatalog 补齐、双架构 Release 各 **0 警告**；发版细节、签名事件、资产与验证见 §17（发版前记录见 §16/§16.1）。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md)（§2.9 未取候选 B-18/O-19 与 §2.11 v0.9.47 后续）、[ANALYSIS-THEMES-2026-12-16.md](ANALYSIS-THEMES-2026-12-16.md) 及七份主题分析、[OPERATIONS-SYSTEM-PLAN.md](OPERATIONS-SYSTEM-PLAN.md)、[VERSION-PLANNING.md](VERSION-PLANNING.md)。分析/候补只作取项辅助，不是事实结论或范围约束。2026-12-22 对 `main` `409d8dac` 重新逐项 grep/读码复核，纳入并引用候选 ID：**B-18（已有候补）、A-19（新增）、F-19（新增）、W-20（新增）、V-20（新增）、I-19（新增）、O-19（已有候补）、P-20（新增）**。
> **版本号规则**：0.9 段内按 patch 排 `0.9.48`；每项独立提交/独立构建；不推送、不合 main、不发版直到用户明确说「发」。
> **主题**：八主题各 1 项（① B-18 / ② A-19 / ③ F-19 / ④ W-20 / ⑤ V-20 / ⑥ I-19 / ⑦ O-19 P0 旗舰 / ⑧ P-20）。本版不另立贯穿编号；贯穿 ⑨ 可靠性/质量与 ⑩ 可发现性按所有条目随交（含 v0.9.47 后已落地但未发版的 Sheet 统一视觉体系收尾成果）。可选轨道：⑪ 由 F-19 承担本轮 DPP 盘点；⑫ Website 无改版；⑬ desire-tools 本版无 Rust 改动。
> **已落地先行项（main 已有，随本版发布）**：WebApp 图标选择与低分辨率旧缓存修复（`db23261a`）、隐藏面板/弹窗头部 UI 打磨（`b0e16b42`）、最小化后点 Dock 恢复窗口（`03293c2e`）、Agent 聊天的排队消息多条编辑/回合折叠展开/左侧消息条（`c484beca`）、console 拦截防反调试脚本重载（`88a29b7d`）、Sheet 统一体系旧基线全量清零与所有 173 个 `*Sheet` 接入 `DesireSheetScaffold`（`34998ca3`…`409d8dac`，详见 §9）。基线状态：Sheet 巡检 **173/173 Scaffold，0 旧 Sheet**；本地化 **10761** 键；最近一次全量 harness **10490/0**；定向登记 **396** 面；最终 Sheet 收尾批后 Debug 构建 **0 error / 0 warning**。
> **交付清单（目标；实测数字落地时回填 §15）**：
>
> | # | 主题 | 条目 | 量级 | 定向检查（新增） |
> |---|---|---|---|---|
> | 1 | ① 浏览器基础 | **B-18 书签死链健康：跨站重定向预览、批量安全更新与一步撤销** | M | harness `BookmarkRedirectPlanCore`；E2E `bookmark-redirects` |
> | 2 | ② Agent 基础 | **A-19 会话输入草稿与排队消息的完整跨重启恢复** | M | harness `AgentDraftPersistenceCore`；E2E `agent-draft-persistence` |
> | 3 | ③ 融合（兼 ⑪ DPP 盘点） | **F-19 DPP 适配器更新预检：远程包差异、风险审查与安全安装** | M | harness `DPPAdapterUpdatePreviewCore`；E2E `dpp-adapter-update-preview` |
> | 4 | ④ 自动化 | **W-20 定时工作流非敏感输入配置与运行前预检** | M | harness `WorkflowScheduleInputCore`；E2E `workflow-schedule-inputs` |
> | 5 | ⑤ VideoPro | **V-20 工程自定义调色 Look 跨工程迁移包（含受管 LUT）** | M–L | harness `VideoColorLookPackCore`；E2E `video-color-look-pack` |
> | 6 | ⑥ ImagePro | **I-19 ImagePro 批量水印作业：参数预设、manifest/补跑/取消与统一 UI/Agent 路径** | M | harness `ImageBatchWatermarkManifestCore`；E2E `image-batch-watermark` |
> | 7 | ⑦ 办公能力 | **O-19 XLSX 工作表新增/复制/重命名/删除/重排（P0 旗舰）** | L | harness `XLSXSheetStructureCore`；E2E `xlsx-sheet-management` |
> | 8 | ⑧ 运营能力 | **P-20 运营日历 ICS 导出（帖子计划 + Runbook 步骤）** | M | harness `PromotionCalendarICSCore`；E2E `promotion-calendar-ics` |
>
> **最终闸门（目标）**：`bash tests/run.sh` 全绿（新增断言约 90–130）；8 个新定向套件 + 相关回归面；本版改浏览器/Agent/办公保存路径时 `tests/run-190.sh` **一次**、`tests/agent-eval.py` 一次（W-20 修改既有 `scheduleWorkflow` 工具 schema，需英文封闭实例跑工具相关评估）；本地化三语覆盖/格式/冲突检查；What's New ≥3 条三语；`scripts/release-gates.sh 0.9.48` Release 增量构建 + 冒烟；双架构 Release clean（警告仅记录不阻塞，本地清零）；无 Rust 改动（`release.sh` 仍跑 `scripts/check-rust.sh`）。
> **不做**：不新增同步域（服务端 19 域白名单固定）；不新增 Agent 工具名（W-20 仅扩既有 `scheduleWorkflow` 的 `inputs` 参数；其余走桥/UI）；不重开 App Sandbox；不重构下载/同步/审批核心；O-19 不做公式引擎/样式编辑/新图表；不把 V-20 做成全局 Look 云库（只做工程级导入导出包）；A-19 不把草稿/未发送附件纳入会话导出、搜索、统计或同步；F-19 不自动安装、不改签名信任/固定版本语义；I-19 不覆盖源图；P-20 不写系统日历、不联网、不导出账号/指标/正文正文以外隐私；不做 Website 改版；不做 Rust 新能力。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| # | 主题 | 基线成熟度（2026-12-22） | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础能力 | 高（标签/会话/下载/隐私/WebApps/书签/悬浮球；书签健康只看死链、重定向仅展示） | **B-18** 重定向安全批量更新 + 计划哈希/冲突/一步撤销 | 书签导入导出统一/健康报告导出；既有 README 后续 |
| ② | Agent 基础能力 | 高（会话/fork/记忆/技能/档案/预算/轨迹；输入草稿仅内存、排队记录只存文本） | **A-19** 草稿与排队附件全字段跨重启恢复（兼容旧会话） | A 系候补（BACKLOG §2.9/§2.11）；Agent 月报/轨迹后续 |
| ③ | 浏览器 + Agent 融合 | 高（DPP 协议/优先级/Studio/审批/健康证据；适配器更新只有布尔/直接安装，无安装前差异审查） | **F-19** 更新前一次性下载、签名/固定版本校验、差异/风险 Sheet、planHash 确认安装 | 后续 DPP 更新渠道/适配器兼容性报告（BACKLOG §2.9/§2.11） |
| ④ | 浏览器替人干活 | 高（任务/工作流/队列/迁移包/触发日志；定时工作流不能配置非敏感输入，只能靠默认值或缺省失败） | **W-20** 定时工作流非敏感输入配置 + 输入签名失效阻断 + 运行前预检与统一执行路径 | W-19 后续替换模式/模板统一；更多自动化候补 |
| ⑤ | VideoPro | 高（多轨/调色/Look/预设包/范围导出；Look 只在单工程内，无法跨工程带 LUT） | **V-20** Look 迁移包（目录包 + 受管 LUT 内容寻址 + 冲突预览 + 一步 undo） | Look 缩略图/批量套用/跨工程库（BACKLOG 后续） |
| ⑥ | ImagePro | 高（画布/导出水印/批处理 manifest；批量水印只在 Agent 作业里，无 manifest/补跑/UI 预设） | **I-19** 本地水印参数预设 + 批量水印 manifest 作业（UI/Agent 同源、补跑/取消） | 水印模板导出包/批量导出预设更多组合 |
| ⑦ | 办公能力 | 高（XLSX 读写/结构/冻结/条件格式/CSV 方言；工作表只能切换，不能增删改排） | **O-19** XLSX 工作表结构管理（稳定 sheet 身份 + 关系解析 + 安全边界）；P0 旗舰 | O-19 后续：公式重写/图表跟随跨表移动；O-07 独立评估 |
| ⑧ | 运营能力 | 高（台账/日历/冲突/周报/实验/账号隔离；日历无 `.ics` 导出） | **P-20** 纯本地 `.ics` 导出（草稿/已发/Runbook，可预览/转义/确定性 UID） | 运营真实平台 L3/L4（需用户授权）；其余 P 候补 |
| ⑨ | 可靠性/质量 | 每版随交 | 所有项按五维证据验收；静态门 + 定向 E2E + 快照；旧数据兼容与失败恢复 | 持续 |
| ⑩ | 可发现性 | 每版随交 | 新/改入口三语、AX 标识、能力页/设置搜索/桥文档同步；Sheet 全部接 Scaffold 的成果随本版发布 | 后续增量同步 |

### 0.2 范围守卫与容量裁剪

- **必做（不可裁）**：O-19 是唯一 L 级结构项（P0 旗舰），必须先通过第 0 天 XLSX zip/rels/XML 最小夹具验证；B-18、A-19、F-19、W-20、I-19、P-20 为 M，V-20 为 M–L（若容量紧可缩为纯 JSON 包不含内嵌 LUT，但必须先保障八主题不缺席与最小闭环）。
- **可裁剪顺序（容量不足从后往前顺延，并在规划稿与发版记录写明）**：P-20 → V-20 → I-19 → W-20 → F-19 → A-19 → B-18；裁剪不得让八主题静默缺项；任何顺延都必须在主题地图写明原因。
- **本版不做**：见头部「不做」；额外排除：不把书签健康做成联网定时爬虫；不保存跨重启重定向撤销快照；不给 A-19 新增同步域或把草稿混入导出/搜索；不把 F-19 改成自动更新器；不让 W-20 支持敏感输入（敏感步骤仍只能人工手动运行）；不把 V-20 Look 变成全局库/云同步；I-19 不删除/修改 `Watermarked/` 里已有旧输出（重名沿用 `-2` 避让）；O-19 不新增/修改共享字符串/样式编辑器，不重写公式；P-20 不直接写 EventKit 日历、不导出账号/正文全文。

### 0.3 已拍板 / 默认决策（未获回复按此执行）

- 规划节奏遵循 `docs/VERSION-PLANNING.md`：八主题各 1 项，贯穿 ⑨⑩ 随交，每项独立提交、独立构建；只规划不施工，等用户明确说「开始」后进入实现。
- **B-18**：更新动作只把书签 URL 改成重定向最终 URL，保留标题/文件夹/标签/id；默认不勾选有冲突/重复目标的条目；撤销为本次会话内一步 undo（与书签去重撤销同模式，不入同步、不跨重启）；计划必须带 planHash + 确认。
- **A-19**：会话内输入草稿与排队消息全字段持久化为 Conversation 的 Optional 字段（手写 `decodeIfPresent`）；旧会话 `queuedMessages: [String]?` 继续可读；草稿最多保留 1 份/会话，附件沿用既有数量/大小上限；草稿不参与模型请求、Token 预算、会话导出/搜索。
- **F-19**：一次下载得到远程包后校验/预览/安装使用同一份 payload/hash；预览 plan 只存内存 10 分钟，不落盘、不自动安装、不改 DPP 合并/优先级/协议 schema；安装沿用 `installFromURL` 的签名、固定版本、覆盖前历史快照语义。
- **W-20**：只允许配置已声明且非敏感的输入；有敏感步骤的工作流仍然拒绝定时；workflow 输入声明变化后任务进入「needs-review」阻断自动运行而不是用旧值盲跑；新增字段 Optional。
- **V-20**：Look 包是目录包（`looks.json` + `manifest.json` + `luts/`），导出默认只导出当前工程 Look（≤50）；内嵌 `.cube` 受管复制并做内容哈希；导入默认 `rename`、可选 `skip`/`replace`（replace 需确认）；应用进当前工程为一步 undo；不改 Look 跨工程全局库。
- **I-19**：水印参数预设为本地普通配置（非密钥，仅本机 ImagePro），不自动同步；批量水印输出新目录 `Watermarked/`，源文件只读，manifest 记录参数与逐项结果；补跑只处理 failed，旧成功输出不被覆盖。
- **O-19**：仅 `.xlsx` 可做工作表结构管理；`sheet` 稳定身份 = workbook 关系 id，不依赖 `sheetN.xml` 数字；重排只改 workbook 顺序；删除/重命名/复制遇公式或命名区域引用、图表/绘图/表格等未支持内容时**失败关闭**并解释；所有修改仍优先走现有 `.bak`/Office 备份历史与原子写回。
- **P-20**：纯本地导出，不访问网络/系统日历；事件所有日期用全天（`VALUE=DATE`）避免时区歧义；UID 稳定可重复；不含账号 handle/正文全文/指标/附件；导出先预览再写新文件，已存在文件需显式确认覆盖，写临时文件回读后替换。

### 0.4 开放问题（不阻塞按默认开工）

1. B-18 撤销是否需要跨重启？默认只做会话级一步 undo（与去重一致）；若后续要持久撤销快照另立需求。
2. A-19 草稿是否要同步/多窗口实时共享？默认只落当前会话文件（多窗口后写覆盖，本版不做实时同步）。
3. F-19 是否支持「稍后安装 / 忽略此版本」？默认本版不做忽略列表，关闭预览不记状态；后续可加。
4. W-20 是否在调度面板直接编辑所有周期（每周/每月）？默认本版只提供现有 preset 周期（每小时/每日 09:00/18:00）加输入配置与预检，更多周期留后续。
5. V-20 导入时 LUT 解析失败是整包阻断还是跳过该 Look？默认整包预览列出无效项，应用时整批拒绝（用户先改包），保证无半成品。
6. I-19 批量水印是否支持每张不同水印？默认同一参数套整批（与现有工具一致）；逐图参数留后续。
7. O-19 重命名带公式引用的工作表默认不做公式重写而拒绝；若用户需要可另开「公式重写」需求（本版不做）。
8. P-20 `.ics` 是否包含战役开始日/已发帖？默认可勾选（草稿+过期、Runbook、战役、已发），全选默认仅草稿/过期 + 未完成 Runbook。

---

## 1. ① 浏览器基础 B-18：书签健康重定向预览、批量安全更新与一步撤销（M）

### 1.1 用户场景

- 用户跑完书签死链检查，报告里有多条「跨站重定向」（如旧域名迁移新域名），现在只能手工逐条打开→编辑→粘贴→保存。
- 用户希望勾选安全的重定向批量把书签 URL 更新为新地址，但担心：目标重复、跳转循环、误改不该改的书签、更新后无法回退。
- 同步用户需要注意：更新书签应当像普通编辑一样推送变更（不留墓碑），撤销也应恢复原 URL 并产生新的本地更新戳。

### 1.2 现状依据（2026-12-22 `main` `409d8dac` 复核）

- **EXISTS（检测）**：`BookmarkLinkChecker` 逐条 HEAD/GET 探测，记录 `RedirectNote(title:url:destination:)`（`Bookmarks/BookmarkLinkChecker.swift:16-84`），`classify` 仅当终态与原始 origin 不同才返回 `.redirected(finalURL)`（`:127-145`）。
- **PARTIAL（展示）**：`BookmarkHealthSheet` 的 `redirectedSection` 只读列出 `row.url + " → " + row.destination`，注释明确「update manually — nothing is changed here」（`Bookmarks/BookmarkHealthSheet.swift:175-204`）；外层文案也写「update manually」。
- **EXISTS（存储能力）**：`BookmarkStore.update(_:)` 可更新树节点、盖 `updatedAt`、重建 URL 索引并 `save()`（`Bookmarks/BookmarkStore.swift:180-188`）；`dedupeSnapshot`/`canUndoDedupe`/`undoDedupe()` 提供内存一步撤销先例（`:114-157`）；`BookmarkStore.find(id:)`/`replaceForSync` 等已存在。
- **MISSING（差距）**：`RedirectNote` 未保留 bookmark id；没有候选校验/冲突计划/planHash/确认更新/一步撤销；没有导出/桥接验收面；没有处理重复目标、URL 合法性、更新后并发/同步变化与撤销冲突。

### 1.3 设计契约

**纯逻辑 Core（Foundation-only）**：新增 `Features/Bookmarks/BookmarkRedirectPlanCore.swift`（加入 `tests/run.sh` SOURCES 与 `tests/main.swift`）

- 输入：`BookmarkLeafRef(id: UUID, title: String, url: String)`（从 `BookmarkStore.allBookmarks` 生成）、`RedirectCandidate(bookmarkID: UUID, oldURL: String, destination: String)`（由 checker 的 `RedirectNote` 带 id 生成；`RedirectNote` 增 Optional `bookmarkID: UUID? = nil` 兼容旧构造）、当前操作选择集合、now。
- 分类（稳定顺序按原检查顺序）：
  - `updatable`：旧 URL 等于当前书签 URL、old != destination、destination 通过 `isValidHTTPURL`、无重复目标；
  - `alreadyUpdated`：书签当前 URL 已等于 destination（幂等跳过）；
  - `invalidDestination`：非绝对 http/https、含 userinfo 之外的非法控制字符/空 host/超过 2048 字符；
  - `loop`：destination origin/path 回到 old 或与 old 相等；
  - `duplicateDestination`：同一计划内多条或多条现存书签已指向同一 destination（冲突）。
- `isValidDestination(_:) -> String?`：只接受 `http/https`、绝对 URL、host 非空、无控制字符、长度 ≤2048；保留 query 与 fragment（若服务器 3xx 最终 URL 带 fragment 亦保留），不改写文本大小写。
- 计划：`Plan { planID: UUID, createdAt, items: [PlanItem], selectableIDs, defaultSelectedIDs: Set<UUID>, counts, planHash: String }`；`planHash = sha256(canonical(id|oldURL|destination) sorted by id)`；单次计划最多 200 条（超出标记 `truncated`/拒绝 `too-many-redirects`）。
- 应用语义（Service/Store 侧）：`apply(plan, selection)` 先重新核对当前书签（按 id 取当前节点）：
  - 书签不存在 → `stale-plan`（或逐项冲突，整批拒绝并返回 `conflictIDs`）；
  - 当前 URL != oldURL → `stale-plan`（不部分应用）；
  - planHash 不匹配 → `plan-hash-mismatch`；
  - 选中的集合包含不可更新项 → `invalid-selection`；
  - 全部通过才逐条改 URL（保留 id/title/children/tags/updatedAt 盖新戳），只调用集中式 `BookmarkStore.applyRedirects(_:)` 一次重建索引与 save；不写 `pendingDeletions`。
- 撤销语义：`BookmarkStore.redirectUndoSnapshot: [UUID: (oldURL: String, newURL: String)]?`（内存，仅会话）；成功应用后保存；下一批成功应用覆盖旧快照；`undoLastRedirectUpdate()` 校验每条当前 URL 仍等于 newURL 且书签仍存在；任一不符 → 返回 `.failure(.undoConflict(ids))` 且**零写入**；通过则恢复 oldURL（保留其他字段与现有标签/文件夹）、重建索引、保存、清除快照；撤销后同样盖当前时间戳（同步 LWW）。
- 操作保护：同批计划一次确认；不自动删除书签；不修改标题/文件夹；不改 `pendingDeletions`；`isRunning` 时禁止应用；`redirected` 列表在应用后移除已更新行（或标记已更新），不得误把旧报告当新检查。

**Store / Checker 接线**

- `BookmarkLinkChecker.RedirectNote` 增加 `bookmarkID: UUID?`（旧调用方/快照兼容），`probeAll` 结果回填目标书签 id。
- `BookmarkStore` 增加 `applyRedirects(_ updates: [RedirectUpdate]) -> RedirectApplyOutcome`（原子内存更新 + 一次 save）和 `undoLastRedirectUpdate()`；`@Published private(set) var canUndoRedirectUpdate: Bool`。
- `BookmarkHealthSheet` 重定向区：每行可勾选（默认只选 `updatable`），每行显示旧 URL → 新 URL + 冲突/无效原因标签；提供「Update Selected Redirects (N)」按钮 → 确认对话框（带旧/新 URL 样例摘要与「只改本机书签 URL，同步会推送更新」提示）→ 应用；成功显示 `DesireSheetNotice(kind:.success)` +「Undo Update」按钮；撤销冲突提示不部分回退。

**桥（只读/自动化验收，新增 ep + docs/BRIDGE.md）**

- `POST /bookmarks/redirects/preview {ids?: [uuid], entries?: [{id, oldURL, destination}]} `：无 entries 时基于 `BookmarkLinkChecker.shared.redirected`（若未跑检查返回 `{ok:false,code:"no-report"}`）；返回 `planID/planHash/counts/items`，不返回用户其他书签正文。
- `POST /bookmarks/redirects/apply {planID?, planHash, bookmarkIDs: [uuid], confirm: true}`：只走同一个 Store 方法；错误 `confirm-required` / `plan-not-found` / `plan-hash-mismatch` / `stale-plan` / `invalid-selection`。
- `POST /bookmarks/redirects/undo {confirm: true}`：成功 `{ok:true, restored}`；冲突 `{ok:false, code:"undo-conflict", ids}`；无快照 `no-undo`。
- 不新增 Agent 工具名；工具面仍走既有 `checkBookmarks`（如存在）只读报告。

**UI / 本地化 / AX**

- 新增本地化键（三语）：`Update Selected Redirects (%lld)`、`Update N bookmark URLs?`、`Only the bookmark URL changes...`、`Undo Update`、`Redirect updated...`、`Conflict: destination already bookmarked`、`Invalid destination URL`、`Redirect loop`、`This bookmark changed since the check`、`Some bookmarks changed since the update; nothing was undone.` 等。
- AX 标识：`bookmark.health.redirect.row.<id>`、`.select.<id>`、`.update`、`.undo`、`.applyConfirm`、`.conflict`。

### 1.4 状态机、真值表与错误码

**检查/更新状态机**

| 状态 | 事件 | 行为 |
|---|---|---|
| idle | 打开 Sheet/开始检查 | 可配置 Limit 并 Start Check；无当前 plan。 |
| checking | checker 运行中 | 旧 plan 失效/禁用更新；不写书签。 |
| report(redirected=N) | 检查完成 | 构建 preview（本地）或按需请求；默认选中 upDb 且无冲突项。 |
| previewed(plan) | 选择/预览 | 显示可更新数；冲突项禁用；planHash 只用于本次确认。 |
| applying | 点击确认 | 重新校验当前 store 与 plan；成功 → applied + 内存 undo 快照；失败不写。 |
| applied | 成功 | redirected 列表标记已更新/移除，按钮变 Undo；下一次检查重建报告。 |
| undone | Undo 成功 | 还原 URL 并保存、清 undo；显示 banner。 |
| stale/conflict | 期间书签改变/删除 | 整批拒绝并提示「重新检查」；零部分写。 |

**真值表**

| 条目情形 | 分类 | 默认勾选 | apply 结果 |
|---|---|---|---|
| oldURL 相同、destination 合法且唯一 | updatable | 是 | 更新 URL |
| 当前 URL == destination | alreadyUpdated | 否 | 不计入计划/幂等跳过 |
| destination 与另一现存书签 URL 相同 | duplicateDestination | 否 | 拒绝该条；不自动合并删除 |
| 计划内两条不同 id 指向相同 destination | duplicateDestination | 否 | 两条均不可选/整批不接受 |
| destination 非 http(s)/空 host/含控制字符 | invalidDestination | 否 | 不允许应用 |
| 检查后书签 URL 已被用户同步/手动改动 | stale-plan | — | 整批 `stale-plan` 零写入 |
| 应用一小时后某条又被同步改 | undoConflict | — | 整批 undo 拒绝并列出 ids |
| 无可更新重定向 | empty | — | `Update Selected` disabled，`apply` 返回 `no-updates` |

**错误码**：`no-report`、`too-many-redirects`、`invalid-selection`、`plan-not-found`、`plan-hash-mismatch`、`stale-plan`、`confirm-required`、`undo-conflict`、`no-undo`、`invalid-input`。

### 1.5 UI 线框（文字）

```
┌ Bookmark Health ─────────────────────────────────────── [Close]┐
│ Probe bookmarks...（副标题）                                    │
│ ✓ Checked 100: 3 dead link(s), 4 cross-site redirect(s)...    │
│ ┌ Redirected (select to update) ─────────────────────────────┐ │
│ │ [x] Old Site → https://new.example/a   [updatable]          │ │
│ │ [ ] Docs      → https://other.example/  [conflict: exists]  │ │
│ └────────────────────────────────────────────────────────────-┘ │
│ footer: [Check Again]             [Update Selected (1)]         │
└─────────────────────────────────────────────────────────────────┘
```

- 确认对话框：标题 `Update bookmark URLs?`，正文列出将更新的条目数/冲突数，主按钮 `Update N Bookmarks`，取消。
- 应用后：banner `Updated 1 bookmark URL.` + `Undo Update` 按钮；undo 冲突显示 error notice 并保留报告。

### 1.6 性能与安全预算

- 计划构建 O(n log n)（n ≤ 200 计划项；书签全量索引 O(B) 从 store 一次性构建）；不发起任何新网络请求（checker 已有网络行为不变）；应用 200 条本地更新 < 50ms；Undo O(200) + 索引重建 < 50ms。
- 安全：destination 只接受 http/https；不在日志/回执输出 URL query 敏感值（bookmark URL 本身在回执/UI 可见但限 scope；桥不输出标题以外的其他书签）；不写墓碑、不删书签；confirm 必须 true；同步字段仍通过 `updatedAt` LWW，不写新同步域。

### 1.7 实现拆解与验收矩阵

1. **Core**：`BookmarkRedirectPlanCore`（URL 校验、分类、计划/哈希、apply/undo 纯函数、冲突枚举）。
2. **Store/Checker**：`RedirectNote.bookmarkID`；`BookmarkStore.applyRedirects/undoLastRedirectUpdate`；checker 结果回填 id。
3. **UI**：`BookmarkHealthSheet` 复选/确认/Undo/错误提示；本地化/AX。
4. **桥/测试**：`/bookmarks/redirects/*` + `ep` + BRIDGE；`tests/bookmark-redirects-e2e.py`（本地假 3xx 服务闭环 + 桥回读）；`tests/targeted.json` 登记 `bookmark-redirects`；快照 `bookmarkhealthredirects`（用固定 RedirectNote fixture 渲染 Sheet 内容，不联网）。

| 层 | 断言 |
|---|---|
| harness | 分类真值/重复目标/非法 URL/循环/planHash 稳定/选择校验/apply 保留标题文件夹标签/undo 恢复原 URL/undo 冲突零写/旧 RedirectNote 兼容 |
| E2E | 本地假服务器：302 跨站→检查→preview→确认 apply→bookmark URL 更新、标题/文件夹/tags 不变、pendingDeletions 无新增、重启后仍在；冲突/失效/过期计划拒绝且零写；undo 成功与冲突；桥不返回其他书签 |
| 回归 | `bookmark-dedupe`/书签 CRUD/同步 push 字段（如有）；`check-conventions`/本地化/路由 |

### 1.8 风险与回退

- 风险：误把跳转目标当安全造成陈旧/恶意目标；书签重复目标丢失；同步冲突；undo 与并发修改。回退：默认只选无冲突 safe 项；不自动删除；整批 stale/undo-conflict 拒绝零写；不持久化 undo 快照，最坏只影响本次会话；功能异常可仅保留旧手动展示（用 feature 开关/隐藏按钮）而保留 Core 不变。
- 兼容：不新增持久字段（`RedirectNote` 仅运行期）；`BookmarkStore` 文件结构不变；旧测试/快照走原列表路径。

### 1.9 依赖与顺序

- 独立；依赖 `BookmarkLinkChecker` 与 `BookmarkStore.update`/索引重建。放在批次 1 与 A-19 前后无阻塞；新 UI 依赖 Scaffold（已全量就绪）。

---

## 2. ② Agent 基础 A-19：会话输入草稿与排队消息的完整跨重启恢复（M）

### 2.1 用户场景

- 用户在输入框写了一大段提示/引用了某条消息/贴了图片或附件，切去别的会话或退出应用后，回来草稿还在，而不是白打。
- 用户在一轮回合进行中排队多条消息（含图片/附件/引用/来源）；应用意外退出或重启后，恢复的队列应保持原顺序、文本、引用、图片、附件与来源（不是只剩文本，也不把用户消息误变系统消息）。
- 用户不期望草稿/未发送内容被模型看到、进预算、进导出/搜索或污染统计。

### 2.2 现状依据（2026-12-22 `main` `409d8dac` 复核）

- **PARTIAL（输入草稿仅内存）**：`AgentPanel` `@State private var drafts: [UUID: String]`（`Features/Agent/AgentPanel.swift:31`），只在切换会话时存入/取出（`:812-819`）；应用退出或窗口关闭即丢；`pendingImages: [String]`、`pendingAttachments: [AttachmentCore.Attachment]`、`quotedMessage`（`:123-125` 等 state）也只在内存。`Conversation` 只有 `inputHistory`、`messages` 等字段，无草稿字段（`Features/Agent/Conversation.swift:19-44`）。
- **PARTIAL（排队消息只存文本）**：`AgentSessionStore.QueuedMessage` 有 `text/images/attachments/quote/origin`（`AgentSessionStore.swift:396-405`），但保存会话时 `queuedMessages.map(\.text)` 只写字符串（`:2814`）；`Conversation.queuedMessages: [String]?`（`Conversation.swift:42,91,118`）恢复时只重建 `QueuedMessage(text: $0, images: nil, origin: .system)`（`AgentSessionStore.swift:2657-2659`），丢 images/attachments/quote/origin，且把来源统一写成 `.system`。
- **EXISTS（可复用上限/附件模型）**：`AttachmentCore.Attachment` 已 Codable（`AttachmentCore.swift:13-20`），`maxCount = 6`、`maxTextChars = 12_000`（`:22-23`）；`QuotedMessage` 已 Codable（`AgentMessage.swift:24+`）；输入提交/排队的收尾清空逻辑在 `AgentPanel.swift:1894-1908`。

### 2.3 设计契约

**持久化模型（新字段全 Optional + 手写 `decodeIfPresent`；旧文件不变）**

- `Conversation` 新增：
  - `var inputDraft: AgentInputDraft? = nil`
  - `var queuedDraftRecords: [AgentQueuedDraft]? = nil`
  - `queuedMessages: [String]?` 保留写入（仅文本，兼容旧版读取），新版本优先读 `queuedDraftRecords`；无新字段时旧 `queuedMessages` 回退保持现有行为。
- `AgentInputDraft: Codable, Equatable, Sendable`：
  - `var text: String`（≤ 200_000 UTF-8 字符，超限截断/标 `truncated` 不静默丢？契约：保存时若超过上限则保留前 200k 并在 UI 提示 `draft-truncated`；发送不受影响）
  - `var quoted: QuotedMessage?`
  - `var images: [String]?`（沿用 `ImageAttachment` data URI 格式；最多 4 张、单张 ≤8MB、总 ≤20MB；超出则拒绝写入并保留文本框/提示）
  - `var attachments: [AttachmentCore.Attachment]?`（≤6，沿用既有单文件 12k 文本截断）
  - `var updatedAt: Date`
  - 隐私：纯本地字段，不进入 `AgentConversationExport`、`GET /agent/messages` 的模型上下文、`searchConversations`、统计与同步（无同步域）。
- `AgentQueuedDraft: Codable, Equatable, Sendable`：
  - `id: UUID`（新 `QueuedMessage` 初始化保留 id；旧队列恢复生成 id）、`text: String`、`images: [String]?`、`attachments: [AttachmentCore.Attachment]?`、`quote: QuotedMessage?`、`origin: String`（`TurnOrigin` rawValue，未知回退 `.user` 或保留 `.system`？未知值回退 `.user` 并标 warning；旧字符串回退保持 `.system` 兼容旧行为）、`createdAt: Date?`、`source: String?`（如 schedule/system 标签）。
  - 队列最多 20 条（新投递超出返回 `queue-full`/`queue-limit` 且不丢现有队列；当前无上限行为需在 0-day 验证是否已有隐性上限——若已有上限则沿用）。

**Store 行为**

- `AgentSessionStore` 增加：
  - `loadConversation(id:)` 恢复 `inputDraft` 到 `@Published var inputDraft: AgentInputDraft?`（或面板绑定 store；面板不再只维护内存 `drafts`），恢复 `queuedMessages` 从 `queuedDraftRecords` 全字段构造，旧 `queuedMessages` 文本回退。
  - `saveConversation` 写入 `inputDraft`（空文本且无引用/图片/附件时写 nil）与 `queuedDraftRecords`（空队列写 nil）；同步写 `queuedMessages` 文本数组兼容旧版。
  - `updateInputDraft(text:quoted:images:attachments:)`：面板 debounce 400–600ms 调 store 更新 `inputDraft`；切换会话前、发送/排队、清空、`scenePhase != .active`、`onDisappear`、应用退出前 flush（走既有 `saveCurrentConversation` 节流/退出 flush 路径）。
  - `inputDraft` 与 `queuedMessages` 变更保持既有 `ConversationStore` 持久化（`DiskStore` 500ms 防抖 + 退出 flush；不改写文件格式版本）。
  - 发送/排队成功后清空 inputDraft（仅清空当前会话草稿，清 empty fields），排队消息消费/删除/编辑/立即执行同步更新 draftRecords。
  - 多窗口同会话：最后写入者胜（记录 `updatedAt`）；不引入跨窗口监听。
- 校验/降级：解码错误/超限字段被 `AgentDraftPersistenceCore.sanitize` 丢弃并记诊断；单个坏队列条目不阻塞其余；旧 `queuedMessages` 无 id 生成新 UUID；升级后首次保存会补写新字段。

**UI 行为**

- 重新打开会话：输入框恢复文本、引用芯片、图片/附件条；若草稿存在但无法全部恢复（如坏附件）显示 `DesireSheetNotice`/输入栏提示 `Draft restored with some items skipped`；不自动发送。
- 切换会话：先 flush 当前草稿（含图片/附件）到旧会话，再开新会话加载新草稿；清空输入后若原草稿为空则写 nil。
- 排队条：保持现有 `AgentQueuedMessagesStrip` 编辑/删除/立即执行，附件/引用标识来自恢复后的完整记录；重启后展示完整徽标。
- 不新增桥端点工具名；若测试需要，可增加 DEBUG-only `/diag/agent-draft`（GET/seed/clear，不在 release 文档暴露）或通过 AX 输入框真实输入（推荐 AX 闭环，避免制造生产读写端点）。

### 2.4 状态机、真值表与错误码

**草稿生命周期**

| 状态 | 触发 | 行为 |
|---|---|---|
| empty | 打开新会话/发送/清空 | `inputDraft = nil`；不写空对象。 |
| editing | 用户输入/粘贴/加引用/加附件 | 本地立即更新 UI；debounce 500ms 序列化并写 ConversationStore（含图片/附件上限校验）。 |
| switching | 切会话前 | 立即 flush 当前；若写失败保留本地并在返回时提示，不阻塞切换。 |
| restored | 打开会话且 `inputDraft != nil` | 回填输入框/引用/图片/附件；`draft-restored` 状态仅本次 UI；不自动发送。 |
| sent | 发送/排队 | 清空 draft 并保存；如进入排队，队列记录的完整字段入 `queuedDraftRecords`。 |
| stale/corrupt | 解码坏字段/版本不识别 | 保留可读部分，丢弃坏项并记录 `draft-decode-warning`；不阻塞会话打开。 |

**排队恢复真值表**

| 会话旧/新字段 | 恢复结果 |
|---|---|
| `queuedDraftRecords` 存在且有效 | 全字段恢复（id/text/images/attachments/quote/origin）；`queuedMessages` 忽略 |
| 仅旧 `queuedMessages` 文本 | 恢复文本、images nil、attachments 空、origin `.system`（保持旧行为） |
| 两者都无 | 空队列 |
| `queuedDraftRecords` 某条损坏/超限 | 丢弃该条并给诊断；其余有效条目恢复；不崩不丢整个会话 |
| `inputDraft` 文本超限 | 截断到上限并标记 warning；不覆盖旧版可读内容 |
| 会话被删除/回收站 | 草稿随会话文件处理（不单独留孤儿） |

**错误/诊断码**：`draft-too-large`、`draft-images-limit`、`draft-attachments-limit`、`draft-decode-warning`、`queue-limit`、`save-failed`（仅诊断/UI 文案，不新增工具）。

### 2.5 UI 线框

```
输入框上方（恢复后）：
┌ Draft restored · [× Clear Draft] ──────────────────────────────┐
│ [引用的消息 chip ×] [图1 ×][图2 ×] [a.pdf ×]                    │
└────────────────────────────────────────────────────────────────┘
输入框：上次未发送的文本...
排队条：① 第一条 [编辑][删除][立即执行]  ② 第二条 [附件 chip]...
```

- 重启后自动恢复，不弹阻塞对话框；仅在草稿被截断/坏项丢弃时显示轻量 `DesireSheetNotice`（warning）。
- 输入框已有草稿时再点「立即执行/发送」按现有逻辑消费并清理 draft。

### 2.6 性能与安全预算

- 草稿保存防抖 500ms，单次序列化 ≤1ms（文本 ≤200k；图片/附件按既有限额；全文件 ≤ 会话文件上限）；不在每次按键写盘。
- 重启加载会话解析成本 O(会话文件)；`decodeIfPresent` 旧文件零迁移成本。
- 安全/隐私：草稿只写本机会话文件（不进入同步/导出/模型请求/日志正文）；日志只记长度/条数/诊断码；附件沿用已有限制（≤6、每条 ≤12k 文本）；图片 data URI 不打印；删除会话清空关联草稿。

### 2.7 实现拆解与验收矩阵

1. Core：`AgentDraftPersistenceCore.swift`（模型 sanitize、文本截断规则、旧 `queuedMessages` 迁移、队列记录编解码、限额校验、稳定 canonical 摘要给统计/测试）。
2. Store：`Conversation` 新字段 + 手写 `decode/encodeIfPresent`；`AgentSessionStore` load/save/updateInputDraft/queue 方法保留完整字段与 id；`AgentPanel` 移除内存 `drafts` 改走 store/debounce flush。
3. UI：恢复输入框/引用/附件/图片；坏项提示；`AgentQueuedMessagesStrip` 附件/引用显示已有，确认恢复后徽标完整；新增本地化键。
4. 测试：harness；新 E2E `agent-draft-persistence`（可在封闭实例用 AX 设置输入框/附加 fixture 图片？或 DEBUG seed；另用桥 seed 排队消息后重启校验 `/diag/agent-queue` 或会话文件回读）；`tests/targeted.json` 登记；快照 `agentdraftrestored`（可选 fixture）。

| 层 | 断言 |
|---|---|
| harness | 旧会话无 draft/queue 字段解码；新字段往返；坏字段容错；文本/图片/附件上限；旧 `queuedMessages` → 兼容恢复；origin 保留；队列顺序/id 保留；draft 不进 markdown 导出 |
| E2E | 输入草稿→切会话→切回仍在；退出重启后仍在；发送/清空后消失；排队带附件/引用/来源→重启后完整保留且 `origin` 正确；旧会话文件迁移；清空/删除会话清理；重启后不自动发送 |
| 回归 | `agent-chat-outline`、`agent-json`、`agent` 会话保存/导出/搜索、`conversation-trash`、记忆/验证模式；`/agent/messages` 不含草稿 |

### 2.8 风险与回退

- 风险：会话文件增大/图片 data URI 膨胀；保存节流造成崩溃丢最后几百 ms；旧文件被新版本写后回退旧版读不了新字段（Optional 键旧版忽略或保留？旧版 Codable 忽略未知键，OK，但 `queuedMessages` 仍写兼容文本，旧版可读）；多窗口互相覆盖。
- 回退：上限拒绝/截断并提示；不改变会话 schema 版本；新字段全部 Optional 可在不改核心的情况下停用写入（恢复旧行为）；写失败不损坏旧会话（DiskStore 现有原子/防抖）。

### 2.9 依赖与顺序

- 依赖 v0.9.47 开始的新聊天/队列 UI（`AgentQueuedMessagesStrip`/`AgentSessionStore`）；与 B-18 无冲突；放在批次 1，先做 Core+字段兼容，再 Store，再 Panel/切换/退出 flush，最后 E2E。

---

## 3. ③ 融合 F-19：DPP 适配器更新预检与安全安装（M；兼 ⑪ DPP 盘点）

### 3.1 用户场景

- 用户收到「DPP adapter update available」通知，现在只能看到一个状态和「Install Update」，不知道新版本改了什么、是否放宽了 host 权限/下载规则、签名是否可信、会不会覆盖自己本地微调后的适配器。
- 希望在点击安装前看到与已装版本的完整差异/风险/校验结果，确认后一次安装；安装前旧版自动快照进历史，可随时从 Version History 回滚。

### 3.2 现状依据（2026-12-22 `main` `409d8dac` 复核）

- **EXISTS（更新检测）**：`DPPAdapterUpdateChecker.check` 下载 remote 包（带签名信封解析）、比较 canonical hash 返回 `.upToDate/.updateAvailable/.failed`，Result 只有 name/status/message（`DPPAdapterUpdates.swift:8-48`）；`DPPAdapterUpdateMonitor` 每日只通知不安装（`:99-128`）。
- **PARTIAL（安装前无审查）**：`DPPSettingsSection.adapterUpdateReport` 在 `.updateAvailable` 时直接调用 `DPPAdapterStore.installFromURL(source, confirmUpdate: true)`（`DPPSettingsSection.swift:495-535`）；`installFromURL` 重新下载并校验签名/固定版本/校验和、`inspect` 后 `persist`（`DPPAdapterStore.swift:458-483, 404-427`；`persist` 在 `isUpdate` 时先 `DPPAdapterHistoryStore.snapshotBeforeReplace` 再原子写）。没有安装前 diff/风险/签名详情/计划失效控制。
- **EXISTS（可复用差异与校验）**：`DPPAdapterHistoryDiffCore.diff(base:... target:...)` 已支持适配器协议/hosts/pathPrefixes/actions/download/metadata 差异与风险 flags（`DPPAdapterHistoryDiffCore.swift:29,144+`）；`DPPAdapterStore.inspect` + `ImportPreview.needsConfirmation`（`:378-399`）；`DPPAdapterHistoryDiffService` 已能从历史/当前比较；`DPPStudioValidationCore` 可做协议契约校验。

### 3.3 设计契约

**纯逻辑 Core**：`DPPAdapterUpdatePreviewCore.swift`（Foundation-only，进 harness）

- `Plan`：`{ planID: UUID, adapterName, currentHash, remoteRawSHA256, remotePackageHash, remoteVersion?, sourceURL, signerFingerprint: String?, signatureState: "signed-trusted"|"signed-untrusted"|"unsigned-local-only"?, pinState: "none"|"same"|"upgrade"|"downgrade"|"backup-blocked", diff: DPPAdapterHistoryDiffCore.Report?, riskFlags: [RiskFlag], validation: DPPStudioValidationCore.Report?, expiresAt }`。
- `planHash` = canonical(plan fields 不含过期时间/随机 planID 的稳定字段)；默认计划 TTL 10 分钟仅内存。
- `validateRemote`：仅 https；单次 fetch（不自动重试/不跟随可疑重定向? 复用 URLSession 现有）；包 ≤2MB；`DPPAdapterSigningCore.parseEnvelope` + `verify(trustedFingerprints:)` 规则与远程安装完全一致；固定版本 `enforcePin` 规则复用；远端 name 必须与目标 adapter name 相等（防换名覆盖其他适配器）；解析失败/未签名/未知密钥/hash 变化返回稳定错误码。
- 差异复用 `DPPAdapterHistoryDiffCore.diff(base: installed, baseKey: "installed", baseLabel: "Installed", target: remote, targetID: "remote", targetLabel: "Remote")`；附加 `hosts` 增删、`pathPrefixes` 增删、动作新增/删除、下载规则变更、风险 flags；不对当前已装适配器做任何写操作。
- 安装 (`apply`)：确认必需 `confirm: true`；先按 `planID` 校验未过期且当前已装适配器仍是 preview 基（name/hash 相等），再确认 source/download 的 `expectedSHA256 == remoteRawSHA256`（若请求时传入不同则 `pack-changed`）；复用 `DPPAdapterStore.installFromURL` 的校验/persist 路径或抽出 `installVerifiedPayload` 使用同一已校验 payload，避免二次下载；失败时 `DPPAdapterStore` 保持原样，history 快照若已写但写失败则保持原适配器（`snapshotBeforeReplace` 在写前，失败不写目标，回滚逻辑沿用现有错误路径）。
- 白名单：预览响应/日志不含完整 protocol 正文、notes 原文、原始签名 payload；只返回 diff 字段摘要与风险码；桥/UI 不暴露未信任 URL（source 已由适配器记录）。

**Service 与 UI**

- `DPPAdapterUpdatePreviewService`（MainActor）：`.preview(name, sourceURL?) async -> Result<Plan, Failure>`（先查已装适配器与 source URL，下载一次，校验、diff、校验诊断，保存内存 plan）；`.install(planID, confirm, expectedSHA256?) async -> Result<InstallReceipt, Failure>`；`.discard(planID)`。
- `DPPAdapterUpdatePreviewSheet`（Scaffold）：标题 `Review Adapter Update`，副标题 `current → remote`；内容：来源 URL/包大小/版本/签名指纹/固定版本状态卡；风险 flags（breaking/放宽 allow/下载规则变化等）；Changes 分组 diff（Hosts/Path prefixes/Protocol/Download/Metadata，颜色 + / − / ~，长列表可滚动/截断标注）；Validation diagnostics；footer `Cancel` + `Install Update…`（有 risk 时按钮文案 `Install Update (breaking changes)`/需勾选确认？默认 risk 存在需要额外 checkbox 或确认 alert）。安装中进行态/成功/失败 notice；成功后 `View Version History` 按钮或关闭。
- 入口：现有更新报告 popover 的「Install Update」改为「Review Update…」打开 Sheet（保留旧「Install Update」？行为变更符合目标；不自动安装）；更新通知点击/设置页检查更新后同样进入 preview。安装后更新 monitor reports/reload，保留 history 快照可回滚（F-10）。
- 桥：`POST /dpp/adapters/update/preview {name}` → `{ok, planID, adapterName, sourceURL, signatureState, signerFingerprint?, pinState, counts, riskFlags, diff, validation, expiresAt}`；`POST /dpp/adapters/update/apply {planID, confirm:true, expectedSHA256?}` → `{ok, installed:{name, version, packageHash, enabled?}}`；`POST /dpp/adapters/update/discard`。既有 `/dpp/adapters/update-check` 与 monitor payload 保持兼容（不改变旧字段）。所有新端点登记 `AutomationServer.ep` 与 `docs/BRIDGE.md`。
- 不做自动下载定时安装；不修改 `Download`/`DPP` 协议 schema；不新增 Agent 工具名（需要时后续再评估）。

**本地化 / AX**：新增文案三语；`dpp.adapterUpdate.sheet`、`.diff.<section>`、`.risk.<code>`、`.signature`、`.pin`、`.install`、`.cancel`、`.success`、`.error`。

### 3.4 状态机、真值表与错误码

**状态机**

| 状态 | 事件 | 行为 |
|---|---|---|
| idle | 点击 Review Update | 清旧 plan；开始单次 fetch（`checking`）。 |
| checking | 网络/解析/校验中 | 无可执行安装；网络失败 → failed notice，不生成 plan。 |
| previewed(plan) | 校验成功 | 展示 diff/risk/签名；TTL 10min；可 Install（confirm）或 Cancel。 |
| installing | 点击 Install（confirm=true） | 校验 planID/TTL/当前已装 hash/expectedSHA；同 payload 安装；禁止并行重复请求（`busy`）。 |
| installed | 成功 | 旧快照已在历史；显示 receipt；刷新 monitor/reports；plan 清除。 |
| expired/changed | TTL 过/已装 hash 变化/remote hash 不匹配 | `plan-expired`/`pack-changed`/`stale-installed`；不写；重新预览。 |
| failed | 签名/固定版本/网络/写入失败 | 原适配器与启用状态不变；稳定错误码；可重试。 |

**真值表（签名/固定版本/安装）**

| 场景 | 预览 | 安装 |
|---|---|---|
| https + 有效签名 + 信任密钥 + 版本升级 | 通过，显示 signer fingerprint | 通过，`snapshotBeforeReplace(reason:.update)` 后写 |
| 未签名远程包 | `unsigned-remote` | 拒绝（不写） |
| 未知密钥签名 | `untrusted-key` | 拒绝 |
| 无效签名/畸形 envelope | `invalid-signature` | 拒绝 |
| 固定版本 pin 且 remote version <= pin | `pinned`/`version-pinned` | 拒绝 |
| 同名但远程 name 不是当前 adapter | `name-mismatch` | 拒绝 |
| 已装适配器在预览后变更 | — | `stale-installed` 拒绝零写 |
| 远程 URL 内容变化导致 rawSHA 不同 | — | `pack-changed` 拒绝零写 |
| 包 >2MB/超时/HTTP 非 2xx | preview failed（明确 code） | 不可安装 |
| 新适配器（当前不存在） | 本项只做已装适配器更新；若无已装 → `adapter-not-found`（新建走既有安装流程） | — |

**错误码**：`adapter-not-found`、`missing-source-url`、`invalid-url`、`http-error`、`timeout`、`package-too-large`、`unsigned-remote`、`untrusted-key`、`invalid-signature`、`invalid-package`、`name-mismatch`、`version-pinned`、`plan-not-found`、`plan-expired`、`stale-installed`、`pack-changed`、`confirm-required`、`backup-failed`、`write-failed`。

### 3.5 UI 线框（文字，Scaffold Sheet）

```
┌ Review Adapter Update ────────────────────────────── [Close] ┐
│ current adapter: x.com v3 → remote v4 · 12 KB · signed ✓     │
│ [Signature: trusted key 9243…] [Pin: upgrade] [Risk: 2]       │
│ ⚠ Host expanded: new.example added                           │
│ ┌ Changes ───────────────────────────────────────────────────┐│
│ │ Hosts        + new.example · − old.example                 ││
│ │ Path prefixes ~ /search                                    ││
│ │ Protocol     + action opsReply · ~ view home               ││
│ │ Download     ~ engine parallel                             ││
│ └────────────────────────────────────────────────────────────┘│
│ Validation: 0 errors · 1 warning                              │
│ footer: [Cancel]                         [Install Update…]    │
└───────────────────────────────────────────────────────────────┘
```

- Breaking/风险时点击安装弹确认（含差异摘要/回滚说明）；Install 完成后成功 banner + `Version History…`。
- 无更新（upToDate）不打开 Sheet，保持原报告提示。

### 3.6 性能与安全预算

- 单次网络请求 ≤2MB、超时 15s（复用 checker 配置）；不重试；diff 纯内存 O(size)（协议体 ≤2MB，diff 输出捕获/截断上限复用 `DPPAdapterHistoryDiffCore`）。
- 安全：签名、不信任密钥、pin 规则与远程安装一致，不放宽；preview 不持久化/不写日志原始 protocol/notes；仅持有 plan 内存 ≤10 分钟；安装前校验已装 hash 与 raw payload hash；绝不自动启用/禁用改变（沿用 `installFromURL`/`persist` 语义：更新是否保持既有启用状态按现有行为，plan面不得宣称「保持禁用」如果现有更新保持原状态——沿用现有并在 UI 显示实际状态）；`DPPAdapterHistoryStore` 覆盖前快照失败即拒绝安装。

### 3.7 实现拆解与验收矩阵

1. Core：`DPPAdapterUpdatePreviewCore.swift`（plan/canonical hash/verification result/diff 组合、错误映射；复用 `DPPAdapterHistoryDiffCore`、`DPPAdapterSigningCore`、`DPPAdapterSupplyCore`）。
2. Service/Store：抽 `DPPAdapterStore.prepareRemoteUpdate`（下载+verify+inspect 不写）或 `remotePreviewData` 与 `installVerified`；plan 缓存（MainActor）；`DPPAdapterUpdateMonitor` 报告字段兼容。
3. UI：`DPPAdapterUpdatePreviewSheet`（Scaffold、风险/差异卡片、确认、成功错误态）；`DPPSettingsSection` 更新 popover 入口改 Review Update，保留旧检查按钮；本地化/AX。
4. 桥/E2E：`AutomationServer` 新 3 端点 + ep/BRIDGE；`tests/dpp-adapter-update-preview-e2e.py` 使用本地 HTTPS? 现有测试如何模拟远程包需复用（可用 URLProtocol? 看现有 `dpp-adapter-update` 测试）；至少封闭实例桥 + 本地 fixture URL/可注入 checker transport 或已有测试模式；`tests/targeted.json` 登记 `dpp-adapter-update-preview`；快照 `dppadapterupdatepreview`（固定 fixture Report）。

| 层 | 断言 |
|---|---|
| harness | 计划/哈希稳定、风险/diff 汇总、错误码映射、签名/未签名/pin/name-mismatch 真值、过期判断 |
| E2E | 已装 adapter + 本地 fixture 远程包：preview 只读不改 store/文件；diff/risk 正确；未确认/改了 remote/过期/已装变化拒绝零写；确认后更新字段/历史快照含旧版/可回滚；崩溃/失败无半成品；桥字段无 protocol 原文/秘密；旧 update-check 回归 |
| 回归 | `dpp-adapter-history`、`dpp-adapter-history-diff`、`dpp-adapter-update`（既有）、`dpp-studio-draft`、`dpp-studio-preview`、`dpp-adapter-checkup` |

### 3.8 风险与回退

- 风险：二次下载不一致（计划 hash 与安装 payload 不同）→ TTL+expectedSHA 校验并同一 payload 安装；trust key/pin 绕过；diff 显示不全造成误判 → 明确截断标记/未支持字段提示；旧 popover 行为改变导致用户找不到安装入口 → 入口标签 `Review Update…` + 文案说明。
- 回退：保留旧 `installFromURL` 路径仅作为内部执行后端；若 preview 出问题，可临时隐藏复核入口恢复直接安装（功能开关不改 Store）；新端点纯增量，旧 `/dpp/adapters/update-check` 不变。

### 3.9 依赖与顺序

- 依赖 F-10 历史快照/F-11 diff/F-17 provenance（只读复用）；先 Core+Store prepare/install 分离，再 UI，再桥/E2E；不阻塞其余项。

---

## 4. ④ 自动化 W-20：定时工作流非敏感输入配置与运行前预检（M）

### 4.1 用户场景

- 用户录制了一个带输入声明（例如 `city`、`limit`、`includeDraft`）的工作流，希望每天自动在离屏 webview 里执行，但当前 `WorkflowPanel` 一旦有必填输入没有默认值就拒绝排程；而即使有默认值，也不能按任务不同配置不同输入值（如「早报」与「晚报」两个排程用同一 workflow 不同参数）。
- 用户还需要在定时运行前看到：缺少哪些必填输入、是否有敏感步骤（必须手动）、workflow 输入声明变更后排程是否过期需要复核，而不是到点静默失败或拿旧输入误跑。
- 敏感步骤（密码/OTP/卡号等）仍禁止自动运行；非敏感声明 input 才允许保存在调度任务上（本地任务配置，不进同步域），界面上标明「仅非敏感输入」。

### 4.2 现状依据（2026-12-22 `main` `409d8dac` 复核）

- **MISSING（调度任务无 workflow 输入字段）**：`AgentScheduler.ScheduledTask` 字段列表无 inputs/workflowInputs（`AgentScheduler.swift:19-81`）；`scheduleWorkflow(_:recurrence:trigger:)` 无 inputs 参数（`:573-580`）；`addBuiltin` 只创建任务并保存（`:524-580`）。
- **MISSING（执行器不传 inputs）**：定时执行路径 `WorkflowScheduledRunner.run(workflow, traceID: runID)` 不传 inputs（`AgentScheduler.swift:1643`），`WorkflowScheduledRunner.run` 的 `inputs` 默认 `[:]`（`WorkflowScheduledRunner.swift:19-21`），preflight 用 `WorkflowInputsCore.preflightFailure(inputs: workflow.inputs)` 检查声明本身（`WorkflowScheduledRunner.swift:58-65`），因此没有默认值的必填 input 永远无法定时执行。
- **EXISTS（输入声明与校验/敏感标记）**：`WorkflowInputsCore` 已有 typed validation/resolve/default/敏感禁止默认（`WorkflowInputsCore.swift:254,332,396`）；`Workflow.Input` 含 required/sensitive/defaultValue/type/min/max/choices（`Workflow.swift:37-85`）；`WorkflowRunSheet` 已能手动收集 inputs（`WorkflowPanel.swift:389-520`）。
- **PARTIAL（排程入口阻塞）**：`WorkflowPanel` 排程前直接拒绝含敏感步骤或 `WorkflowInputsCore.preflightFailure` 失败的工作流（`WorkflowPanel.swift:324-335`），菜单只有每小时/每日 09/18 固定项（`:250-280`）；`scheduleWorkflow` 工具同样拒绝敏感步骤且无 inputs 参数（`BrowserToolProvider+DOMTools.swift:2983-3026`）。

### 4.3 设计契约

**数据模型（Optional + `decodeIfPresent`）**

- `ScheduledTask` 新增：
  - `var workflowInputs: [String: String]? = nil`：仅保存**非敏感**输入值覆盖；可缺省=使用 workflow 默认值；不保存敏感 step 值。
  - `var workflowInputSignature: String? = nil`：输入声明签名（`WorkflowScheduleInputCore.signature(inputs:)` = canonical(每个 input 的 name/type/required/defaultValue? hash? 不纳入 sensitive default 不会存在；含 sensitive flag + step 敏感存在性摘要)）；用于检测 workflow 输入声明/敏感步骤变化 → 需要复核。
  - `ScheduledTask` 现有 `Codable` 路径兼容旧任务文件：新键缺失解码 nil（如当前 `ScheduledTask` 是合成 Codable，需要核对并改为显式 `init(from:)` 只补两个 Optional decodeIfPresent；不改动已有字段编码键）。
- `WorkflowScheduleInputCore`（Foundation-only，进 harness）：
  - `resolvedInputs(workflow, overrides) -> Result<[String: String], Failure>`：先验证 overrides 每个 key 是 workflow 已声明 input、且 `!input.sensitive`（敏感直接 `sensitive-input-forbidden`），再合并 defaults + overrides，调用 `WorkflowInputsCore.resolveInputs(inputs:provided:)` 校验 required/type/range/choices；返回可直接传给 `WorkflowScheduledRunner.run(workflow, inputs:)` 的字典。敏感 step 仍由现有 `WorkflowScheduledRunner` 拒绝（不改变）。
  - `signature(for workflow) -> String`：排序 input 名称 + type + required + sensitive + default 值哈希 + `hasSensitiveSteps: Bool`；不包含 input 当前 override 值。
  - `preflight(workflow, task) -> Preflight`：status `ready|needs-inputs|input-invalid|sensitive-steps|needs-review|workflow-missing`；错误码 `missing-required-input`、`sensitive-input-forbidden`、`unknown-input`、`invalid-input`（type/range/choices）、`stale-input-signature`、`sensitive-steps`、`workflow-not-found`、`too-many-inputs`。
- `AgentScheduler` 更新：
  - `scheduleWorkflow(_ workflow:, recurrence:, trigger:, inputs: [String:String]? = nil)`：先用 Core 校验；成功保存 `workflowInputs`（空 dict 存 nil）与 `workflowInputSignature = signature(for: workflow)`；替换现有同 workflow schedule（保持现有唯一计划语义）。失败返回 `Result`/`nil` + 原因（保留现有 API 兼容重载或改 throws，实现时择一，不改旧调用点行为）。
  - 定时执行 `builtin workflow:` 时：先解析 workflow；若 `task.workflowInputSignature != signature(for: workflow)` → 不启动 webview，`Job/Run` 记录失败原因 `needs-review: workflow inputs changed` 并通知一次/更新 `lastResult`；若 preflight 失败同样记录具体 reason，不进入 `WorkflowScheduledRunner`；若 ready 则以 `task.workflowInputs ?? [:]` 调 `WorkflowScheduledRunner.run(workflow, traceID: runID, inputs: resolved)`。
  - 手动/Webhook 触发路径保持现有（Webhook 通过请求参数提供 inputs；不受 schedule 配置影响）；Workflow 编辑/删除后，现有 `removeWorkflowSchedule` 逻辑不变；`WorkflowStepEditor` 保存后已有调度任务不会被自动重写签名，因此下次运行会进入 needs-review（安全阻断）。
- `WorkflowScheduledRunner`：增加 preflight 接受已解析 inputs 的入口（避免二次 resolve 丢失验证）；拒绝敏感步骤/跨 tab steps 的规则不变；无 webview 创建即返回失败记录。

**UI**

- `WorkflowPanel` 排程菜单新增 `Schedule…` 打开新 `WorkflowScheduleSheet`（Scaffold）：显示当前 workflow host/steps/inputs；周期选择（现有 preset：Every hour / Daily 09:00 / Daily 18:00；若已有 schedule 预选；不新做复杂 recurrence 编辑器，默认可后续扩展）；非敏感 input 表单（按声明类型 TextField/Toggle/stepper/URL/enum picker，required *，sensitive 声明显示禁止说明并禁用）；错误/预检 notice（needs-review / missing required / sensitive steps）；底部 `Save Schedule`、`Remove Schedule`（已有 schedule 时）与 Cancel。已有 schedule 打开时显示 `Needs review` 状态与重新保存按钮。
- `WorkflowPanel` 列表行保留现有 schedule 显示 `Scheduled: …`，若 task preflight 非 ready 显示 `Needs review` 徽标/help（只读不改 layout 大改）。
- `AgentTasksView` 任务卡若为 workflow 且状态非 ready，显示 `Needs review` 与原因（点开进入 `WorkflowScheduleSheet`，若可定位 workflow）。
- 桥/工具：
  - `POST /workflows/schedule`（已有 ep 名称以实际路由为准）扩展请求 `{inputs?: {name: string|number|boolean}, confirmReschedule?: true}`：校验后保存并返回 `resolvedInputCount/preflight/needsReview`；敏感/未知/类型错误返回 `{ok:false, code, error}`。
  - `GET /workflows/schedules` 增加每项 `inputs`（仅非敏感 key/value）、`inputSignaturePresent`、`preflight` 状态/原因；不返回敏感 step 值（从不保存）。
  - 既有 Agent 工具 `scheduleWorkflow` schema 增加可选 `inputs` object（string/number/boolean values 按声明类型校验）；工具描述更新「non-sensitive declared inputs can be set; sensitive steps still rejected」；同步 tool-names/capture fixtures 如需要。
  - 不新增工具名。

### 4.4 状态机、真值表与错误码

**调度任务状态**

| 状态 | 判定 | 到点行为 |
|---|---|---|
| ready | workflow 存在、无敏感步骤、input signature 相同、inputs 解析通过 | 离屏执行，使用 defaults+overrides |
| needs-inputs | 缺少 required 且无 default/override | 不创建 webview；记录失败原因与通知 |
| input-invalid | 类型/范围/choices 不合法 | 同上，`lastResult` 明确 |
| needs-review | workflow 输入声明/敏感步骤签名与任务保存不一致 | 不执行，提示重新打开 Schedule 复核保存 |
| sensitive-steps | workflow 含敏感步骤（无法自动填） | 拒绝排程；已有任务到点标记失败/提示手动 |
| workflow-missing | workflow 被删除 | 记录 failed workflow not found（现有行为） |

**输入真值表**

| 情形 | 保存排程 | 定时执行 |
|---|---|---|
| 无 inputs 声明且无敏感步骤 | 允许，workflowInputs=nil | 执行（空 inputs） |
| 声明 required=input A 但无 default，override A=foo | 允许保存 A | A=foo，通过 |
| override key 不存在声明 | `unknown-input` 拒绝保存 | — |
| override 指向 sensitive input | `sensitive-input-forbidden` 拒绝保存（不存） | — |
| workflow 含敏感 step | `sensitive-steps` 拒绝（现有规则保持） | 不执行 |
| override 类型不合法（number="abc"） | `invalid-input` 拒绝保存 | — |
| workflow 新增/删除/改类型 input 后 | — | `needs-review` 阻断，直到重新保存调度 |
| workflow 仅改标题/步骤普通值（输入声明不变） | — | 可继续运行（签名只覆盖输入声明与敏感步骤存在性） |
| Webhook/手动运行 | 不受调度 inputs 影响；手动可填写 | 现有逻辑 |

**错误码**：`sensitive-steps`、`sensitive-input-forbidden`、`unknown-input`、`missing-required-input`、`invalid-input`、`too-many-inputs`、`needs-review`、`stale-input-signature`、`workflow-not-found`、`confirm-required`（若替换已有排程需要确认，默认同 workflow 更新不强制确认；按实现保留现有替换语义）；`queue/limit` 不涉及。

### 4.5 UI 线框（文字）

```
┌ Schedule “Daily Weather” ───────────────────────────── [Close] ┐
│ Host: example.com · 5 step(s) · no sensitive steps            │
│ Repeat:  (•) Every hour  ( ) Daily 09:00  ( ) Daily 18:00     │
│ Inputs:                                                        │
│  city *      [ Shanghai            ]  (required)              │
│  limit       [ 12                  ]  (number 1–50)           │
│  includeAds  [ ] checkbox                                      │
│  apiKey 🔒   sensitive input — cannot be used in scheduled runs│
│ ⚠ Needs review: workflow inputs changed since saved schedule.  │
│ foot: [Remove Schedule]                 [Save Schedule]        │
└────────────────────────────────────────────────────────────────┘
```

### 4.6 性能与安全预算

- 保存/预检纯本地 O(inputs)（≤16 input、值 ≤4000 chars），<1ms；调度 tick 不额外网络/模型；仅在 due fire 时按现有流程创建离屏 webview。
- 安全：仅保存非敏感输入；敏感 step/敏感 input 永不进入任务文件/桥响应/日志；输入值与 `WorkflowInputsCore` 现有上限一致；Webhook secret/密钥逻辑不变；任务文件大小限制（≤16 inputs，防止膨胀）；`needs-review` 阻断防旧值误发（例如旧 `action` 值；但非敏感风险仍限声明字段）。

### 4.7 实现拆解与验收矩阵

1. Core：`WorkflowScheduleInputCore.swift`（signature、resolve+validate、preflight、错误码）。
2. Scheduler/Store：`ScheduledTask` Optional 字段 + decodeIfPresent；`scheduleWorkflow` 参数与保存；`AgentScheduler` 定时 workflow 分支 preflight+inputs 传递；持久化任务 JSON 重开兼容。
3. UI：`WorkflowScheduleSheet`（Scaffold，新文件或 WorkflowPanel 内类型；遵守 173/173 巡检要求新 *Sheet 用 Scaffold）、WorkflowPanel 菜单/行状态、AgentTasksView 状态；本地化三语、AX (`workflow.schedule.*`)。
4. 桥/工具：`/workflows/schedule` 扩展、`GET /workflows/schedules` 扩展、`scheduleWorkflow` 工具 schema/描述更新与 tool fixtures；`AutomationServer.ep`/BRIDGE；E2E `workflow-schedule-inputs`（本地 fixture 页面 + force-run/调度触发，验证 override 生效、敏感拒绝、needs-review 不创建 webview、重启保留、旧任务兼容）；快照 `workflowscheduleinputs`（fixture sheet）。

| 层 | 断言 |
|---|---|
| harness | signature 稳定/改变条件、resolve overrides/defaults、未知/敏感/类型/required 错误、preflight 六态、旧任务 JSON 解码、输入值不进签名误报 |
| E2E | 排程保存 inputs→任务 JSON 持久化→重启→手动/定时触发离屏执行使用 inputs（页面提取值回读）；无 inputs 默认值旧流程回归；敏感 input/step 拒绝；workflow 定义改 input 后触发不创建 webview并报 needs-review 且不静默丢失原因；桥不返回任何敏感值；工具输入校验 |
| 回归 | `workflow-*`（回放/录制/Webhook/配置历史/自动化包）、`scheduled-tasks`/任务触发日志、`run-190` 相关面（触及调度/离屏 webview） |

### 4.8 风险与回退

- 风险：输入值把敏感值写进任务文件（只允许非敏感声明，且 step 敏感仍全拒）；签名过严格导致普通 workflow 编辑后老任务全部 needs-review（签名仅覆盖 inputs 声明与敏感步骤存在性，不覆盖普通步骤，减少误报）；旧任务迁移；桥/工具 schema 兼容（inputs 可选，无 inputs 请求行为不变）。
- 回退：新字段 Optional 可停止读取/写；needs-review 阻断可降级为 warning 但默认安全阻断；保留旧 `scheduleWorkflow` 无 inputs 行为不变。

### 4.9 依赖与顺序

- 依赖 `WorkflowInputsCore`、`AgentScheduler` 任务存储/force-run、`WorkflowScheduledRunner`；与 A-19 都改 Agent/调度文件但不同区域，建议分开提交；W-20 在 A-19 之后批次 2，先 Core/Scheduler 后 UI/桥/工具。

---

## 5. ⑤ VideoPro V-20：工程自定义调色 Look 跨工程迁移包（M–L）

### 5.1 用户场景

- 用户在项目 A 调好了几个 Look（包含滑杆调色 + 引用的 `.cube` LUT），项目 B 想复用，但当前 Copy/Paste 只能在一个工程内保存/应用；`.dtlpack` 是整个工程连素材，不适合只分享 Look；LUT 放在本地路径，换机器/换工程就丢失。
- 希望把工程内 Look 导出成一个可分享目录包（带 LUT 内容），在另一个工程/另一台 Mac 导入预览冲突/无效/缺失，选择 rename/skip/replace 后一次性应用到当前工程并一步 undo，不改变当前片段。

### 5.2 现状依据（2026-12-22 `main` `409d8dac` 复核）

- **EXISTS（工程内 Look）**：`TimelineCore.ColorLook {id,name,grade:ColorGrade,createdAt,updatedAt}` 存在工程 `colorLooks`，`ColorLookCore` 限制 ≤50/名称 ≤40/去重/非中性 grade（`Features/VideoPro/ColorLookCore.swift:5-80`）；`ColorLookCore.save/apply/rename/remove`（`:83-145`）；`ColorLookSheet` 仅管理当前工程列表/应用/重命名/删除/保存当前片段（`ColorLookSheet.swift:4-137`）。
- **EXISTS（LUT 管理/项目内打包）**：`ColorGrade.lutPath` 仅存路径（`TimelineCore.swift:1955-1959`）；`ColorGrading.importLUT(from:)` 把外部 `.cube` 拷到 `VideoProLUTs/` 并加 hash 前缀（`ColorGrading.swift:218-236`）；`VideoProjectPackCore` 在整工程 `.dtlpack` 里收集 `look.grade.lutPath` 为 kind `"lut"`（`VideoProjectPackCore.swift:142-145,269-274`），但没有独立 Look 导出/导入/冲突预览。
- **MISSING**：Look 包 schema/序列化、LUT 内容寻址嵌入、导入验证/冲突预览/应用/undo、UI 与桥端点。

### 5.3 设计契约

**包格式（目录包，用户可选择父目录新建不覆盖）**

```
DesireColorLookPack-<UTC>/
  manifest.json      # schema: desire-video-color-look/1, packHash, createdAt, lookCount, luts: [{file, sha256, bytes}], files: {“looks.json”: sha256, ...}
  looks.json         # {schema, exportedAt, looks: [{name, grade:{exposure,...,sharpen,vignette,preset,lutIntensity,lut: {sha256,fileName,bytes}?}}]}
  luts/<sha256>.cube # 内容寻址 LUT（仅被引用的 .cube）
```
- `manifest.packHash` = sha256(canonical `{looks.json sha, luts list sorted}`)；文件均 UTF-8 JSON pretty/sorted keys 写出（manifest 小）；`looks.json` 不含本机绝对路径/UUID/时间戳以外本地标识（createdAt/updatedAt 剥离；id 不导出或仅新 UUID 导入生成）；不导出当前片段/工程其余字段/素材。
- 限制：最多导出 50 个 Look、每 Look name 规范化非空；LUT 每文件 ≤4MB、总包 ≤24MB；最多 LUT 数量 ≤50；`.cube` 必须通过 `TimelineCore.ColorLUT.parse` 校验（维度 2…64、行数/数值有限）；不含 LUT 的 Look 亦可导出（grade.lutPath 为空）。
- 导出前验证：Look 的 `grade` 经由 `ColorGrade.clamped()`；若有 `lutPath` 非空：
  - 文件不存在/不可读/非 `.cube`/解析失败 → 导出整项失败 `lut-missing|lut-invalid|look-invalid-grade`，不生成半包；
  - 只接受受管/可读普通文件，拒绝符号链接？`ColorGrading.importLUT` 会复制；导出读 LUT 内容前若 `isLink`/不可读拒绝 `lut-invalid`，防路径泄露；写入包内按内容 sha 命名，避免原文件名路径；原始 fileName 可保留非路径安全名。
- 导入预览：
  - 验证目录结构/manifest schema/packHash/Hash 长度与文件字节/大小上限/路径仅白名单（防 `../`、绝对路径、symlink）；解析 `looks.json`，逐 Look 校验 name/grade 钳制/非中性/lut hash 匹配且 `.cube` 可解析；无效项计入 `invalid`（section/name/reason），整包 apply 默认拒绝若有 invalid？按契约：preview 返回 `blocked` 若 manifest/hash/结构坏；逐 look 无效可显示 invalid 并阻止 apply（fail-closed，不导入半包）。
  - 与当前工程 `colorLooks` 名称冲突（case-insensitive）：按 policy `rename`（默认，生成唯一名 `Name (Imported)`/`Name (2)`）/`skip`/`replace`（需 confirm）生成 plan；当前工程 Look 已达 50 → 若应用后总数 >50 → `look-limit` 拒绝；替换保留现有 Look id/createdAt（沿用原 id）但更新 grade/name? replace 同名保持 name/id、grade 覆盖；新导入给新 UUID、createdAt/updatedAt now。
  - 计划 `planID/packHash/expiresAt(10min)/items/counts/warnings`；只读不写工程/磁盘（不导入 LUT 到 VideoProLUTs 直到 apply）。
- 应用：expected packHash 相等 + confirmReplace if policy replace；再次验证包未变/当前工程未出现新同名冲突（若冲突/容量变化 → `plan-changed` 整批拒绝零写）；新增/替换时把每个 LUT 写入受管目录（使用内容寻址同一文件；可复用 `ColorGrading.importLUT(from:)` 先写到临时文件或 internal helper `importLUTData(_:preferredName:)`，检查 hash 一致；同 hash 已有文件直接复用），然后在一个 `VideoEditorStore.commit` 中修改 `project.colorLooks`（保留原有未涉及 Look，替换保持 id，新增追加，排序按当前数组 + 新项），记录一步 undo（现有 `commit`/undo 栈）；失败回滚：project 不变，清理本次新写入的未引用 LUT 文件（若此前已存在 hash 文件不删）；替换不触碰 `timeline`/clips/其他字段。
- 校验（可选）：导出包后可 verify 只读；本版至少 `preview` 内验 manifest；桥可加 `POST /video/colorlooks/pack/verify`? 复用 preview 不落盘。为了独立 verify 可加，但不必需。
- 不新增 Agent 工具名；扩展既有 `videoEditor` command op? 可先桥/UI；若扩展 `colorlook` op 的 `exportpack|importpack|importapply` 需同步工具 schema 与文档，本版默认仅 UI + 桥，不暴露给 Agent（避免误导入 LUT 路径）。

**UI**

- `ColorLookSheet`（已用 Scaffold）footer/actions 增加 `Export Pack…`、`Import Pack…`（无 Look 时 export disabled）；导出用 `NSSavePanel`/`NSOpenPanel` 选择父目录/包目录（export 新建文件夹不覆盖，import 选包目录），预览通过新 `ColorLookPackSheet`（Scaffold）显示包名/计数/冲突/无效行 + policy picker + Apply（replace 需 checkbox 确认）+ 结果 notice。导入应用后 `ColorLookSheet` 刷新列表、errorText 清空。
- 快照 `videocolorlookpack` fixture 展示冲突/无效/政策 UI；AX 标识 `video.colorlook.pack.export/import/apply/policy/row…`。

### 5.4 状态机、真值表与错误码

| 状态 | 事件 | 行为 |
|---|---|---|
| exporting | 选择父目录 | 验证 looks/LUT；失败 `lut-missing` 等不写半包；成功新建目录/manifest/looks/luts（临时目录写后 rename 到目标，避免半包） |
| previewing | 选包目录 | 解析 manifest/hash/内容/冲突，产出 plan；零写工程/LUT 目录 |
| reviewing | policy 变更 | rename/skip/replace 重新计算 plan（packHash 不变），replace 显示确认 |
| applying | 点击 Apply | 校验 confirm/plan/packHash/容量/当前冲突；导入 LUT + commit project；成功显示计数，失败清理新文件 |
| done | 成功 | 刷新工程 look 列表，undo 一步可回退工程；LUT 受管文件保留（若撤销后未被引用可留下不删） |

**真值表**

| 情形 | 结果 |
|---|---|
| Look 无 LUT | 只导出 grade 字段，不创建 luts 文件 |
| Look 有 LUT 且文件正常 | 读 bytes、parse `.cube`、写 `luts/<sha>.cube`，looks.json 记 sha/file/size |
| Look 引用 LUT 缺失/非 cube | export 整项失败 `lut-missing`/`lut-invalid`（不产生目录） |
| 包内文件被篡改/缺 luts/manifest hash 不符 | preview 拒绝 `pack-changed`/`invalid-package` |
| 当前工程同名 Look，policy rename | 新名称唯一（` (Imported)` 或 ` (2)`），新 UUID |
| 当前工程同名 Look，policy skip | 跳过该项，不改当前 |
| 当前工程同名 Look，policy replace 未确认 | `confirm-required`，零写 |
| replace 确认 | 保留现有 Look id/createdAt，grade 覆盖 |
| 当前工程已有 50 Look，还新增 | `look-limit` 拒绝整批零写 |
| 包内含重复 name（大小写） | 预览 invalid 或按包内重复去重？默认拒绝 `invalid-package`/标 invalid 阻止 apply |
| 导入时 LUT 解析/写入失败 | 整批失败回滚 project、清理本次新 LUT（幂等 hash 文件不删已有） |
| 撤销 | 一步 undo 恢复 colorLooks；不删除已复制 LUT（无破坏） |

**错误码**：`invalid-input`、`output-exists`、`look-limit`、`look-invalid-grade`、`invalid-name`、`duplicate-name`、`lut-missing`、`lut-invalid`、`lut-too-large`、`pack-too-large`、`invalid-package`、`pack-changed`、`confirm-required`、`plan-not-found`、`plan-expired`、`write-failed`。

### 5.5 UI 线框（文字）

```
Color Looks Sheet（已 Scaffold）
 footer/actions: [Export Pack…] [Import Pack…] ... [Close]
┌ Import Color Look Pack ────────────────────────────── [Close]┐
│ Pack: DesireColorLookPack-20261222Z · 4 look(s) · 2 LUT     │
│ Conflict policy: (Rename) (Skip) (Replace)                  │
│ [✓] Film Warm      → rename to “Film Warm (Imported)”       │
│ [ ] Portrait Cool  → skip (exists)                          │
│ [!] Broken Look    → invalid: lut hash mismatch              │
│ footer: [Cancel]                       [Apply Import]       │
└──────────────────────────────────────────────────────────────┘
```

### 5.6 性能与安全预算

- 导出/导入同步即可（≤50 Look、LUT 总 ≤24MB、单文件 ≤4MB）；读取/哈希流式或整块内存上限 24MB；apply 工程 commit < 100ms 不含 LUT copy；避免主线程大量 IO（若包大用后台解析，但 UI 显示 busy）。
- 安全：包路径白名单（禁止 `..`/绝对/symlink）；manifest/hash 校验；不执行任何内容；绝不导出绝对 `lutPath`/本地路径，只导出安全 fileName + content bytes；导入只写入 `VideoProLUTs` 受管目录；不覆盖已有同名 LUT（内容寻址）；包被篡改整包拒绝；不新增同步域/网络。

### 5.7 实现拆解与验收矩阵

1. Core：`VideoColorLookPackCore.swift`（schema/codable DTO、canonical hashing、look/LUT 校验、包内路径名安全、冲突 rename/skip/replace plan、计数）。Foundation-only。
2. Service：`VideoColorLookPackService.swift`（打包临时目录→zip? 目录 rename；读取解析；应用 LUT + project commit/undo；失败清理）；`ColorGrading.importLUT` 可复用增加 data-based helper。
3. UI：`ColorLookSheet` 入口 + `ColorLookPackSheet`（Scaffold、fixture）；本地化三语/AX；快照 `videocolorlookpack`。
4. 桥/测试：`POST /video/colorlooks/pack/export|preview|apply`（可加 verify）；ep/BRIDGE；`tests/video-color-look-pack-e2e.py` 两工程 fixture + 合成 `.cube` + 导入应用后 clip grade 生效/undo；回归 `video-color-look`、`video-project-pack`、`video-lut-health`。

| 层 | 断言 |
|---|---|
| harness | schema/canonical hash、重复 name/无效 grade/LUT 缺失/坏 cube/大小上限、冲突三策略/rename 唯一名、apply 结果/undo、路径安全/超长 |
| E2E | 工程 A 保存 Look（含 LUT）→导出包结构/hash/无路径泄露→工程 B 预览/冲突→rename 应用→clip grade 转成 Look、undo 恢复、重开工程保留；replace 确认/保留 id、skip；篡改/缺文件/超限/未确认拒绝零写；LUT 重链/导出像素/回读可用；包不能写工程外 |
| 回归 | `video-color-look`、`video-lut-export`、`video-lut-health`、`video-project-pack`、`videopro` 导出/工程 schema 兼容 |

### 5.8 风险与回退

- 风险：LUT 解析/大文件耗时；导出目录半成品；同名替换误覆盖用户 Look（replace 需确认且保留 id/可 undo）；LUT 文件 hash 碰撞/路径逃逸；导入后 LUT 孤儿（undo 不清理）。
- 回退：所有操作基于内存 plan；失败清理未引用 LUT；不修改 `.dtl` schema（只看现有 `colorLooks`/`ColorGrade`）；若包功能异常不影响既有 Look 管理/应用。

### 5.9 依赖与顺序

- 依赖 V-19 ColorLook、`ColorGrading.importLUT`/`TimelineCore.ColorLUT.parse`、V-16 包模式；放批次 3（先 Core+Service 测试，再 UI/桥/E2E），不阻塞 O-19。

---

## 6. ⑥ ImagePro I-19：批量水印作业与参数预设（M）

### 6.1 用户场景

- 用户常给整批图片加同一水印（版权/样张/社媒图）：现在单图导出有水印但无法保存为预设复用；批量水印只能通过 Agent 工具触发（`batchWatermarkImages`），没有 ImagePro 图形入口，也没有 manifest/逐项失败补跑/取消/结果查看。
- 希望：在 ImagePro 里保存/选择水印预设，启动批量水印作业；源图只读、输出到 `Watermarked/` 并写 manifest；中途取消保留已完成；失败项可单批补跑；重开应用后 Job 详情仍能查看和补跑失败项；Agent 的 `batchWatermarkImages` 与 UI 共用同一实现（行为一致）。

### 6.2 现状依据（2026-12-22 `main` `409d8dac` 复核）

- **EXISTS（水印核心）**：`ImageWatermarkParams`（文字/图片、位置、透明度、缩放、旋转、平铺、颜色）与 `ImageWatermarkValidation`（`Features/ImagePro/ImageWatermarkCore.swift:5-100`）；`ImageWatermarkRenderer` CG 渲染；单图导出 Sheet 绑定 `watermarkEnabled/watermark` 仅内存状态（`ImageExportSheet.swift:14-23,69-78`），`ImageExportPreset` 不含水印（`ImageExportPresetStore.swift:6-15`）。
- **PARTIAL（批量水印工具内联、无 manifest/UI）**：`ImageBatchWatermarkCore` 只有输出目录/文件名/校验（`ImageBatchEditCore.swift:87-107`）；`BrowserToolProvider.batchWatermarkImages` 在 `Jobs.swift:752-835` 直接创建 Job、遍历文件渲染、失败仅收集字符串、无 `.manifest.json`、无独立 Store/UI 顶部入口、无补跑/取消文件间语义（`Task.isCancelled` 只在循环头）。
- **EXISTS（可复用批处理模式）**：`ImageBatchEditStore` manifest 启动/补跑/取消/`ManifestView`（`ImageBatchEditStore.swift:1-180`）；`ImageBatchEditManifestCore` 逐项状态/摘要/Bridge JSON；`ImageBatchEXIFSheet` 作为图片批处理 Sheet 先例；Job 中心 `JobDetailView` 可挂自定义摘要。

### 6.3 设计契约

**纯逻辑 Core**：`ImageBatchWatermarkManifestCore.swift`（Foundation-only，进 harness）

- 操作/参数：`Operation { watermark: ImageWatermarkParams (clamped), text?/image content? not inline? }`：manifest 只存 params（包含 imagePath 本地路径）；如用图片水印，路径必须存在且非符号链接/目录；不存图片字节。每项：`Item { id, sourceRelativePath, outputRelativePath?, state: pending|done|failed|cancelled, errorCode?, attempts, lastAttemptAt }`；`Manifest { schema:"image-batch-watermark/1", batchID, jobID, folder, outputDir:"Watermarked", createdAt, operation, items, summary }`。
- 枚举：沿用 `ImageBatchEditCore.inputFiles`（图片扩展白名单、递归、跳过 `Watermarked/` 输出目录/隐藏文件）；最大文件数/大小沿用现有批量上限（需 0-day 核对 `ImageBatchEditCore.maxFiles`/limits；如无上限加 ≤2000）；输出命名 `ImageBatchWatermarkCore.outputURL` 已有 `-2` 避让；跳过/坏图/写失败/渲染失败/读取失败与 unsupported（如 GIF? 按现有 `ImageTransforms.load` 支持规则）逐项记录 errorCode（`load-failed`、`render-failed`、`write-failed`、`unsupported-format` 等）；不删/不改源图。
- `retryIndices(manifest) -> [failed item indices]`；retry 只重试 failed，保留 done 输出与 manifest 其他项，新 Job `retryOf` + 复用 `traceID`（沿用既有 job 语义）；attempts+1、上限 10（与 I-15 一致）；无失败 → `no-failed-items`；manifest 缺失/坏 → `manifest-missing/manifest-invalid`；job active 拒绝。
- 取消：取消只在文件间检查（不中断当前图片解码/渲染），已完成项保留、pending 标 `cancelled`（或保留 pending 未处理；与 `ImageBatchEditManifestCore` 的取消语义保持一致，0-day 核对后统一）；取消后的 Job 终态 `cancelled`，不虚构 processed。
- manifest 原子写：每次状态变更更新 `Watermarked/manifest.json`（临时文件 + `.bak` 旧 manifest，回读校验；写失败使本次 Job 标记 failed/manifest-write-failed，但已写输出不删除；源/manifest 旧内容不变）；输出目录不存在时创建；已有 `Watermarked/` 内容保留并由 outputURL `-2` 避让；不清理旧输出。

**Store / Service**

- `ImageWatermarkPresetStore`（本地 JSON `<StorageRoot>/ImageWatermarkPresets.json`，`[ImageWatermarkPreset]`：id/name/params/createdAt/updatedAt；上限 30；名称非空≤40、同名覆盖? 与 ImageExportPresetStore 一致按 name 去重；损坏文件回退空 + loadWarning；无同步/无导出包）。纯逻辑校验放 `ImageWatermarkPresetCore` 或 manifest Core。
- `ImageBatchWatermarkStore`（MainActor ObservableObject，模式对齐 `ImageBatchEditStore`）：`start(folder, params, conversationID?, traceID?) -> Result<UUID, CommandLaunchError>`、`retryFailed(jobID:) -> Result<RetryOutcome, RetryFailure>`、`cancel(jobID:)`、`manifestView(jobID:)`；内部 Task 循环按文件、JobStore 进度/完成/取消、JobEventCenter 通知；Task 引用清理；`ImageBatchWatermarkCore` 参数校验（folder 有效、非空参数通过 `ImageWatermarkValidation`、输出目录不等于源目录？`Watermarked/` 子目录专门跳过）。
- 统一路径：`BrowserToolProvider.batchWatermarkImages` 改为调用 `ImageBatchWatermarkStore.start(...)` 返回同一 `"Batch watermark started as job. Progress in Jobs center."`；新增 UI 入口（ImagePro 工具栏/菜单或 Job中心）`ImageBatchWatermarkSheet`（Scaffold，新 Sheet 必须用 `DesireSheetScaffold`）选择源文件夹、是否递归（现有批量总是递归；UI 可提供开关/与现有一致默认递归）、水印参数表单（复用 `ImageExportSheet` 水印卡片的绑定/校验/预设选择/保存预设/删除预设）、输出提示 `Watermarked/`、Run 按钮；启动后 Job 中心展示 `ImageBatchEditSummaryView` 类似摘要/重试/取消（可把 `JobDetailView` 识别 source `"image-batch-watermark"` 挂 manifest 摘要与 `Retry Failed`）。浏览器工具仍接受参数；`ImageBatchWatermarkSheet` 与单图导出共享水印预设选择器组件（保持简单）。
- 可选桥：`GET /image/batch-watermark/manifest?job=<uuid>` / `POST /image/batch-watermark/retry` 复用 Store；与 E2E 使用。新增 ep + BRIDGE 若添加。

**UI / 本地化 / AX**

- Sheet 字段与错误三语；AX：`image.batchWatermark.folder/choose/recursive/preset/run/error`；Job 详情标识沿用；快捷从 ImagePro 菜单打开（若 ImagePro 工具栏角标新增需保持工具栏对称; plan指定菜单/入口在 Image 编辑器菜单中，不做 extra toolbar icon unless已验证布局）。可复用 `ImageBatchEXIFSheet` 入口样式。

### 6.4 状态机、真值表与错误码

**Job 状态**

| 状态 | 触发 | 行为 |
|---|---|---|
| preparing | start 校验 | 校验 folder/params/输出路径；失败直接任务未创建或 Job 失败（不写输出） |
| running | 循环文件 | 逐项 JobStore.update 进度；每项 done/failed 写 manifest 原子更新；取消检查文件间 |
| cancelled | cancel | 保留已完成/已写输出；manifest 标未完成（沿用既有模式），Job 终态 cancelled |
| done | 所有项成功或部分失败 | summary(processed/failed/skipped)，Job 终态 done if >=1 success else failed；manifest 写最终摘要 |
| retrying | retryFailed | 新 Job（retryOf/traceID）只跑 failed indices；已 done 输出 hash+mtime 不变；manifest attempts+1 |
| failed | 0 成功/写 manifest 失败 | Job 失败、错误明确；不删已写文件 |
| manifest-error | manifest 损坏/缺失 | 拒绝 retry/详情显示错误，不覆盖原文件 |

**真值表**

| 情形 | 结果 |
|---|---|
| 空文件夹/无图片 | start 立即失败或 Job failed（`no-image-files`；与现有 tool 文案兼容）— 需 0-day 决定：保留 Job failed 行为 |
| 格式 PSD/ORA 或其他不支持 | 逐项 `unsupported-format` failed（或跳过；按 `ImageTransforms.load` 实际能力决定并固定断言），不崩 |
| 水印图片路径不存在 | 启动前 `watermark-image-missing` 拒绝，不创建 Job/输出 |
| 水印文字为空且无图片 | `watermark-empty-text` 拒绝 |
| 输出同名（旧 `Watermarked/a.png` 存在） | 新文件 `a-2.png`，旧文件不变 |
| 重名源（不同目录同名） | 目录唯一化沿用现有 `-2`，manifest 相对路径对应实际输出 |
| 取消运行中 | 当前文件完成后停止，后续 pending 不写；已完成输出保留且 manifest 状态正确 |
| 补跑第 2 次 | 只处理 failed，attempts=2；done 文件 hash/mtime 不变；no failures → no-failed-items |
| 补跑中 cancel | 保留该轮已完成；再次补跑只跑仍 failed 项 |
| manifest 写失败 | Job failed `manifest-write-failed`；不删已写输出；旧 manifest 不变（`.bak`） |
| 源文件被外部修改（补跑时用相对路径重读） | 重试读当前源文件；记录结果；不改源 |

**错误码**：`invalid-input`、`watermark-empty-text`、`watermark-image-missing`、`watermark-invalid-params`、`watermark-render-failed`、`watermark-unsupported-format`、`no-image-files`、`output-unwritable`、`manifest-write-failed`、`manifest-missing`、`manifest-invalid`、`no-failed-items`、`job-active`、`invalid-job`、`attempt-limit`、`cancelled`；`write-failed`、`load-failed` 逐项错误码。

### 6.5 UI 线框（文字）

```
┌ Batch Watermark ─────────────────────────────────── [Close] ┐
│ Source folder [________________] [Choose Folder…]           │
│ [x] Include subfolders   Output → <source>/Watermarked/     │
│ ┌ Watermark ───────────────────────────────────────────────┐│
│ │ Kind: (Text) (Image)  Preset: [None ▾] [Save Preset…]   ││
│ │ Text [© 2026]  Position [3x3 grid]  Opacity [60%] ...    ││
│ │ Preview [small rendered sample]                          ││
│ └──────────────────────────────────────────────────────────┘│
│ footer: [Cancel]                          [Start Batch]     │
└─────────────────────────────────────────────────────────────┘
JobDetail (image-batch-watermark):
  Summary done/failed/cancelled · manifest path · [Cancel] [Retry Failed(2)]
```

### 6.6 性能与安全预算

- 逐项处理与现有工具一致；每张解码/渲染在后台任务（非主线程重活，沿用现有 ImageBatchEditStore Task 结构）；manifest 每项写盘可能频繁：批量 ≤2000 项时按项写或 250ms 合并？契约：每项完成后原子写 manifest（含 .bak）——2000 项写盘过多；改为每项写完或每 10 项/1s 落盘 + 终态必落盘，崩溃最多丢最近一批进度但已输出文件在；`.bak` 只保留上一版；manifest ≤5MB。
- 安全：只写新输出目录；源只读；符号链接目录/文件跳过/拒绝（沿用 `FileManager` 枚举跳过 isSymbolicLink，输出目录不 follow）；水印图片路径不删除/不回显隐私；预设仅本机；Agent/UI 共用 Store 杜绝分支行为；不新增同步域/网络。

### 6.7 实现拆解与验收矩阵

1. Core：`ImageBatchWatermarkManifestCore.swift`（manifest encode/decode/原子写入 helper可 Service、状态机、retry 选择、summary、错误码、命名/路径校验）；`ImageWatermarkPresetCore.swift`（preset store 纯逻辑/校验）。
2. Service/Store：`ImageBatchWatermarkStore.swift`（start/retry/cancel/manifestView/JobStore 接线/取消/清理）；`ImageWatermarkPresetStore.swift`；`BrowserToolProvider.batchWatermarkImages` 改走 Store（参数解析/校验返回同一文案，移除内联循环）；`JobDetailView` 识别 source 显示摘要/操作。
3. UI：`ImageBatchWatermarkSheet.swift`（Scaffold，参数绑 model/view + preset）；ImagePro 菜单入口；本地化三语/AX/快照 `imagebatchwatermark` fixture。
4. 测试：harness；E2E `image-batch-watermark`（fixture 多图+坏图+同名、UI/桥 start/retry/cancel/manifest 回读、Agent 工具同源、restart Job 详情、快照）；回归 `image-batch-exif`/`image-batch-retry`/`image-watermark`/`job-*`。

| 层 | 断言 |
|---|---|
| harness | manifest roundtrip/坏 manifest/旧无 manifest 拒绝、retryIndices/attempts≤10/no-failed-items、state 转换、输出命名避让、参数校验错误码、preset 校验/损坏回退 |
| E2E | 源图只读 hash/mtime 不变；正常批处理输出像素/尺寸/水印可见（像素对比/尺寸）；坏图/不支持项 failed 不产半文件；同名输出 `-2`；取消保留已完成；补跑只重试 failed 且旧 done hash/mtime 不变、attempts + manifest .bak；manifest 写失败故障注入旧 manifest 不变；UI/桥/Agent 工具启动得到同一 manifest 结构；重启后详情/补跑仍可用；预览快照 |
| 回归 | `image-batch-exif`、`image-batch-exif-retry`、`image-batch-retry`、`image-export-watermark`、Jobs/JobDetail、`imagepro` |

### 6.8 风险与回退

- 风险：把现有 Agent 批量水印行为改变（输出路径/文案/文件命名/跳过规则）→ 先用现有 E2E 重跑并固定兼容断言；大批量 manifest 写盘性能 → 合并落盘 + 终态；崩溃后 Job/输出/manifest 不一致 → 根目录 manifest 记录 done 输出且 retry 只处理 failed，重试不覆写 done；输出目录已存在旧文件 → `-2` 避让不清理；水印图片/路径敏感 → 本地 manifest 保留操作参数但日志/桥不输出图片 base64/文本参数？文本水印本身在 manifest 需要补跑；manifest 含 text 水印内容，桥/快照按需返回，明确本地文件可见性。
- 回退：保留 `ImageBatchWatermarkCore` 旧 helper 与旧输出目录规则；若 Store 问题可让工具回退旧内联逻辑（但 manifest/retry 功能则停用）且 UI 隐藏入口。

### 6.9 依赖与顺序

- 依赖 I-18 水印渲染/校验、I-15 manifest 模式、JobStore/JobDetail；先 Core+Store 并改 Agent 工具路径回归，再 UI 预设，再 E2E；放批次 3。

---

## 7. ⑦ 办公能力 O-19：XLSX 工作表新增/复制/重命名/删除/重排（L，P0 旗舰）

### 7.1 用户场景

- 用户打开多表 `.xlsx`，需要在 Desire 内直接新增工作表、复制现有表、重命名/删除/调整表顺序；不希望为了改表名或删 sheet 退回 Excel/Numbers。
- 用户期望：其余工作表/单元格/样式/公式/共享字符串/条件格式/合并/列宽/冻结窗格原样保留；保存时若失败不损坏原文件（现有 `.bak`/Office 历史）；重命名/删除/复制遇到公式引用、图表、绘图等会破坏的内容时明确拒绝并解释原因，而不是写坏文件。
- 保存/重开后工作表顺序、名称、内容与编辑状态正确；行内未保存编辑与结构操作不互相踩踏。

### 7.2 现状依据（2026-12-22 `main` `409d8dac` 复核）

- **PARTIAL（只读/切换）**：`SpreadsheetViewerView` 用 `sheets: [(index:Int,name:String)]`、`activeSheetIndex` 作为标识，`sheetTabs` 只做切换（`Features/Browsing/SpreadsheetViewerView.swift:51-52,107-108,895-922`）；`load()` 用 `SpreadsheetReader.readXLSX(from:sheetIndex:)` 按整数序号读取（`:196-271,239`）；sheet 缓存/公式/结构/条件格式/列宽/Panes 交互都用 `activeSheetIndex` 字典键（`:252-271,933,971,1410+`）；`SpreadsheetPaneLayout.attach(path:sheetIndex:)`/registry 也按整数（`SpreadsheetPaneLayout.swift:19-36,118`）。
- **EXISTS（读取但按数字假设）**：`SpreadsheetReader.sheetList(of:)` 读 `xl/workbook.xml` 的 names 并返回 `(index:1-based offset, name)`（`SpreadsheetReader.swift:70-74`）；`readXLSX` 直接访问 `xl/worksheets/sheet\(index).xml`（`:76-80`），未通过 workbook rels 解析。
- **EXISTS（写入路径假设 sheetN 序号）**：`SpreadsheetXLSXWriter.update(file:sheets:)`、`updateStructure(file:sheetIndex:)`、`patchConditional(file:sheetIndex:)` 均用 `sheet\(index).xml` 定位部件（`SpreadsheetXLSXWriter.swift:499,593,685`）；`parts` 新写工作簿按顺序生成 `sheet1..N.xml` + workbook/rels（`:89-133`）。
- **EXISTS（可复用的结构操作先例）**：PPTX `PresentationSlideStructure`/`PPTXSlideStructureCore` 已实现解包→改 `presentation.xml`/rels/Content_Types/部件→`unzip -t`→输出/回读/隐藏等约束（`Features/Office/PresentationSlideStructure.swift`、`PPTXSlideStructureCore.swift`）；Office 备份历史 `OfficeBackupHistoryService.beginBackup/commitBackup/rollbackBackup` 可用（`SpreadsheetXLSXWriter.updateStructure` 已使用）。
- **MISSING**：XLSX workbook/关系解析与稳定 sheet 引用、工作表结构操作核心/服务、UI 菜单/弹窗/确认、桥端点、全部相关调用点从数字序号改为稳定身份。

### 7.3 设计契约

**纯逻辑 Core**：`Features/Office/XLSXSheetStructureCore.swift`（Foundation-only，进 harness）

- `SheetRef { relationshipID: String, sheetID: Int, name: String, partPath: String, ordinal: Int }`（ordinal 1-based 展示顺序）。
- `WorkbookModel { sheets: [SheetRef], definedNames: [(name, refersTo)]? }`；`parseWorkbook(workbookXML, relsXML) -> Result<WorkbookModel, Error>`：
  - 解析 `<sheets><sheet name="..." sheetId="..." r:id="..."/>`；
  - rels 映射 `Id -> Target`（处理相对 `worksheets/sheet1.xml` → `xl/worksheets/sheet1.xml` 与 `/xl/...` 绝对形式；拒绝 `..`/外部 Target）；
  - 映射缺失/重复关系 id/重复名称/空名称 → `malformed-workbook`；
  - 未找到 name fallback 不再使用，错误明确；保持旧 `sheetList` 兼容（内部改调此模型）。
- 纯变换函数（输入 XML 文本，输出新 XML/错误，可 harness 直测）：
  - `rename(workbookXML, fromSheetID/relationshipID, newName)`：校验名称合法性（非空 trim、≤31 字符、不含 `: \ / ? * [ ]`、不能以单引号开头或结尾? Excel rules: name cannot be blank, >31, contain `: \ / ? * [ ]`; 不允许重复大小写不敏感；允许 Unicode）；检测引用：`referencesSheet(workbookXML, name, inAllSheetXMLs)`（公式 `Sheet!A1`/`'Sheet Name'!A1` 及 definedName `refersTo`）；若有引用 → `formula-reference`（误伤风险高，默认拒绝；同一表自身引用也拒绝？简单全拒绝并提示；测试固定）；否则替换 workbook `<sheet name>`（转义 XML）并返回新 workbook。
  - `reorder(workbookXML, fromOrdinal, toOrdinal)`：调整 `<sheets>` 条目的顺序，不改 sheetId/rId/partPath；0/1-based 统一 API 用 1-based ordinal? Plan specify 0-based internal / UI 1-based; tests fixed.
  - `adding(workbookXML, relsXML, name, afterOrdinal)`：生成唯一默认名 `SheetN`（找未占用，尊重 31 字符）；新 `sheetId = max+1`，新 `rId = rId(maxNumeric+1)` 确保 workbook rels 唯一；返回新的 workbook/rels/Content_Types 片段 + newPartPath（服务选择第一个未占用 `xl/worksheets/sheetN.xml`，不要求与 rId 数字对应！）、新 sheet XML 空白（`<?xml...?><worksheet xmlns...><sheetData/></worksheet>`）。
  - `duplicate(...)`: 校验源 sheet 安全可复制：源 sheet XML 无 `drawing`/`legacyDrawing`/`tableParts`/`controls`/`oleObjects`/`pivotTable`/`extLst`? 以及 rels 为空或不存在；如果有 rels 关系（超链接/绘图/批注/表格）→ `unsupported-content`（fail closed；详细检测标签/rels）。复制源 XML（若含 `<dimension>` 保留；不改 sharedStrings/styles 引用）到新 part path；新名称唯一 `<源名> (2)`/`(2)`≤31；新 sheetId/rId/Content_Types Override；不复制备注（PPTX duplicate 不继承备注同理；sheet 无备注）；`calcPr fullCalcOnLoad` 可置 1 触发重算。
  - `removing(workbookXML, relsXML, sheetID/rId)`：不允许删除唯一 sheet（若删后 0 张 → `last-sheet`）；如果任何其他 sheet 公式/definedNames 引用该表 → `formula-reference` 拒绝；若存在 workbook `definedNames` 引用 → 同样拒绝；从 `<sheets>` 移除、rels 删除该 rId 关系、Content_Types 移除该 Override，返回待删除 part + `.rels` 路径（服务处理删除）；若存在 `xl/calcChain.xml` 及 workbook 关系则服务删除 calcChain 与其 Content_Types/关系（避免索引错位；Excel 重算再生，安全）；不改 sharedStrings/styles（孤立项允许，Excel 容忍; 可选清理不做）。
- 稳定身份：`SpreadsheetSlide`? no; `SheetKey = partPath`（或 rId）。所有内部缓存键由 `Int` 改为 `String`（`partPath` 或 `rId`）：
  - `SpreadsheetReader.sheetListRefs(of:) -> [SheetRef]` 新 API；旧 `sheetList` 适配返回 `(ordinal, name)` 保持旧调用方（charts 等）兼容；`readXLSX(from:sheetIndex:)` 保留参数语义 **展示顺序 ordinal**（原旧文件顺序==文件序即旧行为）但内部：先解析 workbook rels 找 `SheetRef.partPath`，再读对应部件；无 workbook rels/旧特殊文件回退 `sheetN.xml` 并标注 `legacy-lookup`（0-day fixture 保障旧测试）；新增 `readXLSX(from:sheetRef:)` 供 Viewer 用稳定 partPath 避免重排后错位。
  - `SpreadsheetXLSXWriter.update/updateStructure/patchConditional` 接受 sheetRef/partPath 或额外参数：`sheetIndex` 旧调用按展示顺序解析到 partPath；`updateStructure` 等写回时不得假设 `sheetN.xml`；对 sheet 的 rels 用其 `<partDir>/_rels/<partName>.rels`（如 `xl/worksheets/_rels/sheet7.xml.rels`）而非固定 sheetIndex。
  - `SpreadsheetViewerView` 状态：`sheets: [SheetRef]`；`activeSheetKey: String`（partPath/rId）；`sheetBuffers/formulas/rowNumbers/structures/conditional...` 以 key 为字典；`sheetTabs` 用 ForEach sheets id relationshipID；切换 tab 改用 key；`SpreadsheetPaneLayout`/`SpreadsheetPaneRegistry` attach 接受 `sheetKey`（加新重载，旧 path+index 签名保留映射 ordinal→key 兼容诊断/桥 `sheet` 参数）；`SpreadsheetPaneSnapshotView` 等调用点同步；`loadColumnWidths` 偏好键 `"\(activeSheetKey)"`（保留旧 `"\(sheetIndex)"` 回退读取迁移）。
  - 现有桥/诊断 `GET /spreadsheet?sheet=N`、`/spreadsheet/panes?sheet=N`、`structure sheet=N`：N 保持「1-based 展示顺序」（重排后对应新顺序），内部解析为 partPath；新增可选 `sheetName` 或 `sheetKey` 供新 E2E 定位；`POST /spreadsheet/panes/action` 同理。`sheet` 序号兼容既有客户端。
- 结构操作 Service：`SpreadsheetWorkbookStructureService`（IO）：
  - `perform(_ op: SheetOp, file: URL, ...) async/throws -> Outcome`：先 `unzip` 到临时目录（校验包）；调用 Core 变换 workbook/rels/content-types；为新表写 XML/rels；删除旧 part（+ rels）；重打包（zip -q -r temp→`.xlsx`）→ `unzip -t` → 独立读回 `sheetListRefs`/`readXLSX` 验证结果（如删/增/改名/序符合）→ 原子替换；原地修改先 `OfficeBackupHistoryService.beginBackup(for:)`（与现有 `updateStructure` 一致），失败 rollback；输出 `output` 新文件（可选桥 outPath）不覆盖；操作后清除 `xl/calcChain.xml`（增/删/重排序结构时）或设 `fullCalcOnLoad=1`（复用 `workbookXMLWithRecalc`）确保公式重算；非 `.xlsx` / 加密 / 只读/损坏 → `unsupported-file`/`malformed-package`/`io-failed`。
  - 与行内编辑协调：`SpreadsheetViewerView` 在结构操作前若当前有未保存编辑，先调用现有保存路径落盘（若失败则中止结构操作，保持 dirty）；结构操作期间禁用编辑/切换 sheet；成功后重新 `load()` 元数据/`sheets`（保持 activeSheetKey：若当前表被删则选相邻前一张/第一张；rename/reorder保持当前 key），清空旧缓存/重新加载当前表与未涉及 dirty 状态；其他表缓存失效。删除确认 alert（不可恢复，仅通过备份历史恢复）；重命名/新增用小型 alert 输入框或自定义 sheet? Alert 带 TextField 与确认（AX 通过 panel? 系统 alert AX 可能难；为 E2E 提供桥操作 + UI AX 视图内嵌 rename 态？计划可用 `SpreadsheetSheetDialog`? 但要求全自动 E2E；测试主要通过桥 + 面板快照/AX；也可以 UI 用 SwiftUI alert 的 .alert with TextField? 现有 `PromotionSaveAsList` uses alert TextField. For plan specify confirmation dialogs/rename alert and AX identifiers where possible; E2E uses bridge ops + snapshot fixture; UI manual smoke).
  - Split/CSV 等不支持：仅 `.xlsx` 显示菜单，`.csv/.tsv` 只读无工作表管理（按钮 disabled/隐藏并说明）。

**UI**

- `SpreadsheetViewerView.sheetTabs`：保留现有 tab 切换；当前表 tab 右键/ellipsis 菜单（或底部 + / context menu）：`Add Sheet`、`Duplicate Sheet`、`Rename Sheet…`、`Delete Sheet…`、`Move Left`、`Move Right`；最后一张时 Delete disabled；只读/不支持 xlsx 时隐藏/禁用。
- 新表插入位置：after 当前 active sheet（新增后激活新表）；duplicate 后激活复制表；delete 后激活原位置相邻表（旧表 key 不存在）；rename 输入校验 inline/alert 报错。
- 确认：Delete 需确认（显示表名与不可恢复说明）；重命名/新增内联错误显示（duplicate-name/invalid-name/formula-reference/unsupported-content）。
- 字符/菜单三语；AX：`spreadsheet.sheet.add/duplicate/rename/delete/moveLeft/moveRight`、`spreadsheet.sheet.renameField/confirm`、`spreadsheet.sheet.error` 等。
- 快照 `xlsxsheets` fixture 用只读静态界面？不是 sheet，仅 tabs/menu 展示；离屏快照可能不需新 Sheet。

**桥/工具**

- 新增 ep（或扩展 `/documents/spreadsheet/structure`? 更清晰独立）：
  - `GET /spreadsheet/sheets?path=` → `{ok, sheets:[{key(partPath), name, sheetId, ordinal, partPath}]}`（只读）。
  - `POST /documents/spreadsheet/sheet-op {path, op:"add"|"duplicate"|"rename"|"delete"|"move", name?, sheet?:int|key?, after?:int, direction?:"left"|"right", confirm?:bool, outPath?}` → `{ok, op, sheets:[...], activeSheetKey?}`；失败 error codes；适配现有 `ep` 数量/文档。
- 现有 Agent 工具 `spreadsheet` 类命令读 `sheet` 仍有效（1-based 展示序，新解析）；暂不新增 Agent 工具动作名（避免工具夹具/评估面；后续可加）；如已有工具支持 structure maybe add sheetOps? No default.
- `docs/BRIDGE.md` 更新；`tests/targeted.json` 新 `xlsx-sheet-management`；`tests/xlsx-sheet-management-e2e.py`。

### 7.4 状态机、真值表与错误码

**结构操作状态**

| 状态 | 触发 | 行为 |
|---|---|---|
| idle | Sheet 打开 | 显示 sheets；编辑可用；无 busy。 |
| flushing | 发起结构操作且 dirty | 先保存当前表（含 .bak/历史）；失败 → 返回 idle + error，不做结构操作。 |
| mutating | 确认后执行 | 禁用编辑/结构按钮；后台解包/变换/重打包/校验；不并发多个 ops。 |
| reload | 成功 | 重新解析 workbook；按 key 保留/选相邻 active；失效旧缓存；显示成功 notice/状态。 |
| failed | 任意错误 | 原文件未变（或 backup rollback）；重新 load 当前状态；显示错误原因（不静默）。 |
| readOnly/unsupported | CSV/坏包/加密 | 不显示结构操作；原查看/错误行为不变。 |

**Sheet 操作真值表**

| 操作/输入 | 允许条件 | 结果/失败 |
|---|---|---|
| Add | xlsx；名称省略或唯一合法 | 新空白表 after active，activate；重名/非法 `invalid-name`/`duplicate-name` |
| Duplicate | 源表无绘图/表/控件/关系/外部内容 | 新表 `<name> (2)`；`unsupported-content` 如果有 rels/drawing/table 等；超过 Excel 表限制? 255? 可定义 ≤255 sheets? `too-many-sheets`（0-day 标定安全上限 255） |
| Rename | 新名合法唯一；无公式/definedName 引用旧名 | 更新 workbook；`formula-reference`/`duplicate-name`/`invalid-name` |
| Delete | 非最后一张；无公式/definedName 引用；confirm=true | 移除 sheet/rels/override/part；清 calcChain；`last-sheet`/`formula-reference`/`confirm-required` |
| Move left/right | 有相邻目标 | workbook 顺序变；partPath 不变；active key 随表移动保持 |
| 重排后读取/编辑/结构/条件格式 | 任意 | 解析展示顺序→partPath；禁止再用 index 当 part 文件名；旧文件顺序规则保持 |
| CSV/TSV/非 xlsx | — | 隐藏操作/`unsupported-file` |
| 多表含共享公式/数组公式 | 仅基础操作不改公式 | 原样保留 XML（除 workbook sheets 序/name）；读写仍走现有 locked formula 规则（只读保护） |
| 公式引用被删表/改名 | 检测到引用 | 整操作拒绝零写（不修复公式） |
| 打开/保存失败回滚 | 写回失败 | 旧文件/历史不变（OfficeBackup rollback），错误返回 |

**错误码**：`invalid-input`、`unsupported-file`、`malformed-package`、`malformed-workbook`、`invalid-name`、`duplicate-name`、`invalid-index`、`last-sheet`、`formula-reference`、`unsupported-content`、`too-many-sheets`、`confirm-required`、`output-exists`、`same-path`、`backup-failed`、`io-failed`、`verify-failed`。

### 7.5 UI 线框（文字）

```
┌ Spreadsheet Viewer ─────────────────────────────────────────┐
│ [toolbar: ...]                                              │
│ ... grid ...                                                │
│ ┌ sheet tabs ─────────────────────────────────────────────┐ │
│ │ [Sheet1] [Sales ▾] [Summary]                            │ │
│ │  Sheet1      Add Sheet                                 │ │
│ │  Sales ▾     Duplicate Sheet                           │ │
│ │  Summary     Rename Sheet…                             │ │
│ │              Move Left / Move Right                    │ │
│ │              Delete Sheet…                             │ │
│ └─────────────────────────────────────────────────────────┘ │
│ footer: 20 rows × 5 cols                                     │
└──────────────────────────────────────────────────────────────┘
Rename Sheet dialog: [ New name: Sales 2026 ] [Cancel] [Rename]
```

### 7.6 性能与安全预算

- 解包/变换/重打包只针对 workbook/rel/目标 sheet 部件；其余 zip 部件逐字节保留；典型 ≤20MB xlsx 操作 <1s–2s（含 zip/unzip 对外部进程 timeout 30s）；只在用户操作时执行，不进入打开热路径。
- 安全/完整性：全部输入来自本地用户打开文件；zip 解包前现有路径安全检查（沿用 `ArchiveKit`/`PresentationSlideStructure` 防 zip slip 模式；必须拒绝 symlink 部件路径/越界）；新文件临时目录写→`unzip -t`→独立读回验证→原子替换；原地写前 `OfficeBackupHistory` beginBackup，失败 rollback；不直接覆盖无备份源；禁止通过桥/工具写任意路径（沿用 AgentWorkspace 限制 for tools; automation bridge path only测试可访问临时目录，op 只接受现有 `outPath` 规则/无 shell 注入）；`sheet` 名称转义防 XML 注入；公式引用检测防误改。

### 7.7 实现拆解与验收矩阵

1. Core：`XLSXSheetStructureCore.swift`（workbook/rels mapping、rename/reorder/add/duplicate/delete XML/rels/types 纯变换、名称/引用校验、空白 sheet XML 生成）——先写 harness。
2. IO/Service：`XLSXSheetStructureService`（unzip/zip/Content_Types/rels 操作/calcChain 清理/独立回读/备份/rollback）；`SpreadsheetXLSXWriter.update/updateStructure/patchConditional` 按 workbook 关系解析部件；`SpreadsheetReader.sheetListRefs/readXLSX(ref:)` + 旧 API 兼容。
3. Viewer/Panes：`SpreadsheetViewerView` 改 `[SheetRef]` + `activeSheetKey` 全缓存键、pane attach、列宽偏好 key 兼容；结构菜单/对话/错误/busy、保存前 flush/dirty 协调；`SpreadsheetPaneLayout`/registry 稳定 key。
4. 桥/工具兼容：`/spreadsheet/sheets`、`/documents/spreadsheet/sheet-op`、旧 `sheet` 参数解析；`SpreadsheetStructureOps`/工具 sheet 解析（若有）改走 SheetRef；ep/BRIDGE。
5. 测试：harness（XML 变换/错误/旧模型回归）；E2E `xlsx-sheet-management`：用 Python stdlib 生成多表 xlsx fixture（含 styles/sharedStrings/公式/合并/冻结/条件格式/关系 sheet 超链接），通过封闭实例桥执行 add/duplicate/rename/delete/move 并回读 XML/`openpyxl`? 不依赖第三方；用 zipfile+xml.etree 独立断言；保存后重启/重开读取；OfficeBackup 历史恢复；UI 快照/菜单用 fixture；回归 `spreadsheet-*`、`office-backup-history`、`xlsx` 相关；`run-190` 涉及打开/保存路径一次。

| 层 | 断言 |
|---|---|
| harness | parse/rels 相对绝对 target；add/duplicate/reorder/rename/delete 每步 XML/rels/types 正确；非法名称/重名/最后表/公式引用/unsupported-content/超限；工作簿无公式时 rename 成功；旧 sheetList/readXLSX 兼容 fallback |
| E2E | 多表 fixture：add sheet 空白可读、duplicate 内容一致且不继承超链接/不支持时拒绝、rename 后 tab/读取/其他表不变、delete 后其余表完整+calcChain 清理+backup 可恢复、reorder 后读取/编辑按新顺序且 partPath 不变；保存重开（重启实例）持久；含公式引用/绘图/表对象的拒绝零写且源 hash+mtime 不变；取消/失败无半成品；旧 API `sheet=1` 展示序语义回归；pane 诊断/条件格式编辑不改错表 |
| 回归 | 全部 `spreadsheet`/`xlsx` E2E（frozen/hidden/merge/conditional/structures/export/CSV dialect）、Office backup history、charts/writer、`check-routes/targeted` |

### 7.8 风险与回退

- 风险（最高）：**索引模型迁移**触及 Viewer/Reader/Writer/Panes 多个调用点；遗漏会把编辑写到错误表或损坏包。缓解：0-day 先用简单 3 表 fixture 打通 sheetListRefs/read/edit/structure 全链；新 API 保留旧签名；逐步替换并跑既有 spreadsheet 回归；每次写后独立回读验证，失败回滚。
- 其他：Excel 复杂特性（公式引用、definedNames、drawings、tables、pivots、calcChain、sharedStrings 孤立）→ 严格检测拒绝或保留原 XML；名长度/非法字符/XML 转义；并发结构操作/未保存编辑顺序；重名大小写；备份失败拒绝；zip 安全。
- 回退：新结构操作菜单/桥端点可整体停用而不影响旧读写（旧默认读写仍是展示顺序→部件解析，修复了重排也能读；若迁移出问题，保留旧 `sheetN.xml` 直读在 `legacy-lookup` 开关下回退）；结构操作失败零写；源文件备份历史可恢复。

### 7.9 依赖与顺序

- 依赖现有 `SpreadsheetReader`/`SpreadsheetXLSXWriter`/Office Backup History/`PresentationSlideStructure` 模式；无其他新项依赖。**批次 0 先做 0-day Go/No-Go**：生成带共享字符串/公式/合并/绘图的三表 xlsx → `parseWorkbook/rels` + 新 `sheetRef` 读取 → 复制/删除/重排 XML 正确性 → 独立 XML 断言通过；不通过则把 O-19 降级为仅 Rename/Reorder 或顺延（记录原因）。实施顺序：Core → IO Service → Reader/Writer 关系解析 → Viewer/Panes 稳定 key → UI 菜单/对话 → 桥/工具 → E2E/回归/快照。

---

## 8. ⑧ 运营能力 P-20：运营日历 ICS 导出（M）

### 8.1 用户场景

- 运营人员把内容排期和 Runbook 步骤放在 Desire 运营日历里，但需要同步到自己的日历（macOS Calendar/手机）以安排提醒。
- 期望一键导出 `.ics`（可选取草稿排期、Runbook 步骤、战役开始、已发帖），预览计数，导出后可在系统日历导入；重复导出稳定 UID 不制造重复事件；导出不包含账号密码/指标/正文全文等敏感内容，不联网。

### 8.2 现状依据（2026-12-22 `main` `409d8dac` 复核）

- **EXISTS（日历模型）**：`PromotionCalendar.entries(posts:campaigns:now:calendar:)` 汇总已发帖（有 publishedAt）、草稿排期（plannedFor）、战役 startsAt 与 Runbook 步骤 due date，带 kind/title/platform/postID/campaignID/stepID/overdue/done（`Features/Promotion/PromotionCalendar.swift:27-110`）；`PromotionCalendarSection` 用同一数据渲染月历/当天列表（`PromotionCalendarSection.swift:20,221+`）。
- **MISSING**：grep 全仓无 `.ics`/`iCalendar`/`VCALENDAR` 生成器（当前仅 `AttachmentCore.kind(forExtension:)` 把 `.ics` 当作可读文本附件）；`PromotionCalendarSection` 只有月份切换/冲突体检/改期操作（`:44-140`），没有导出入口/选项/桥。

### 8.3 设计契约

**纯逻辑 Core**：`Features/Promotion/PromotionCalendarICSCore.swift`（Foundation-only，进 harness）

- `Options { includeDraftPosts: Bool = true, includeOverdueDrafts: Bool = true? (统一 includeDraftPosts 含过期), includePublishedPosts: Bool = false, includeCampaignStarts: Bool = false, includeOpenRunbookSteps: Bool = true, includeDoneRunbookSteps: Bool = false }`；简化：四个主开关 `drafts`（含已过期）、`published`、`campaigns`、`runbook`（含 done？`runbookOpenOnly` 默认 true; maybe options `runbook: Bool = true, runbookDone: Bool = false`）；默认 drafts+open runbook 选中。
- 输入 `entries: [PromotionCalendar.Entry]`（由调用方按 options 过滤，Core 也可提供 `filter(entries:options)`），`now: Date`, `calendar: Calendar`（默认 current）, `timeZone: TimeZone`（默认 current）。
- `Event` 映射：每条 Entry 生成 VEVENT：
  - 日期全天：`DTSTART;VALUE=DATE:yyyyMMdd`（本地日历日）+ `DTEND;VALUE=DATE:` 次日（避免时区偏移；全天事件更符合运营日程；不输出 TZID/UTC）；`calendar.startOfDay(for: entry.date)`；跨日算法用 calendar 加 1 day; 0-day 注意 DST。
  - `UID`: `post-<uuid>@desire.local` / `campaign-<uuid>@desire.local` / `step-<uuid>@desire.local`（若 postID/campaignID/stepID 缺失 fallback `entry-<sha1(id)>@desire.local`；稳定跨导出，不含隐私）；`DTSTAMP:yyyyMMddTHHmmssZ` (now UTC)；`LAST-MODIFIED`? optional no; `SEQUENCE:0`；`SUMMARY`: 本地化标签 + 标题？为了跨语言/稳定，明确 `SUMMARY` = `[Draft] title`? 使用当前语言 localized prefix? Test stability language-dependent; plan define localized display prefix via existing localized strings (draft/runbook/published/campaign) or raw title and kind in `CATEGORIES`/`X-DESIRE-KIND`; choose `SUMMARY = title`（空则 localized "Untitled"）; `DESCRIPTION` = `Kind: <localized or raw?> · Platform: <platform>`; category `CATEGORIES:promotion,<kind raw>`; custom `X-DESIRE-KIND:draft|published|campaign|runbook`, `X-DESIRE-PLATFORM:...`? platform is not secret; `X-DESIRE-STATUS:overdue|done|...`; `X-DESIRE-POST-ID`/`CAMPAIGN-ID`/`STEP-ID` maybe UUIDs (not secret; useful); no body/account handle/metrics; `TRANSP:TRANSPARENT` so calendar doesn't block time; `STATUS:CONFIRMED`? All-day planned; `VALARM` none.
  - ICS 转义：`\`→`\\`、`,`→`\,`、`;`→`\;`、newline→`\n`，control chars stripped; line folding by UTF-8 octet ≤75 per RFC 5545，续行以空格开头（不拆 UTF-8 码点中间）；CRLF 行尾；空/超长 title 截断限制 500 chars? (显示截断加 …); platform max 80.
- 文档结构：
```
BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//Desire//Promotion Calendar//EN
CALSCALE:GREGORIAN
METHOD:PUBLISH
X-WR-CALNAME:Desire Promotion Calendar
X-WR-CALDESC:Local export from Desire — no account credentials
BEGIN:VEVENT...
END:VCALENDAR
```
  - 排序：按 start date ascending, then kind order (campaign/draft/runbook/published) and title/id stable; deterministic UID & order.
  - 限制：最多 5000 条 entries（截断返回 `truncated`+counts）；输出 ≤2MB（超出 `too-large`）；无条目 → `empty-selection`。
- 文件导出 Service：`PromotionCalendarICSService`（MainActor or nonisolated file service）：
  - `preview(options) -> {countsByKind, overdue, done, dateRange, sampleTitles?}` 只读；
  - `export(path, options) -> Result<Receipt, Failure>`：路径只能 .ics 扩展；若目标存在且 overwrite false → `output-exists`；确认 overwrite true 时先写 temp 同目录 + 回读校验（长度/开头/UID 数）→ 原子替换（若旧文件存在先备份 `.bak`? 对导出文件通常覆盖确认；契约：overwrite 时旧文件写 `.bak` 再替换，失败不破坏旧；安全类输出新文件不覆盖源——这里目标非源，但默认建议新文件；explicit overwrite 才允许并留 `.bak`）；返回 `{path, bytes, events, warnings, truncated, sha256?}`。NSSavePanel UI 中若存在提示替换由 panel 处理 + confirm。
  - 导出文件不含敏感值（无账号 handle/cookie/密钥/metrics/body）；仅本地标题/platform/UUID/date（title 本身用户内容，用户主动导出）。
- UI：
  - `PromotionCalendarSection` 头部加 `Export ICS…` 按钮（accessibilityIdentifier `promotion.calendar.ics.open`）打开新 `PromotionCalendarICSExportSheet`（Scaffold，宽约 520）：
    - 选项 checkbox：Drafts & overdue、Published posts、Campaign starts、Runbook steps、Include completed Runbook steps（若 runbook 关则 disabled）；
    - 摘要：`N events · drafts x · runbook y · campaigns z · published w`，日期范围，截断/空警告；
    - footer `Cancel`、`Export .ics…`（空禁用）；导出后显示 path/bytes/events + `Reveal in Finder`；
    - 导出中 busy 禁用；错误 notice 稳定本地化文案。
  - 不使用系统日历授权/EventKit；不打开 Calendar。
- 桥：`GET /promotion/calendar/ics/preview?drafts=1&published=0&campaigns=0&runbook=1&runbookDone=0` → counts/dates/warnings（不返回完整 ICS 正文？可供测试用 `contentPreview` limited? For E2E export via POST temp path: `POST /promotion/calendar/ics/export {path, drafts?, published?, campaigns?, runbook?, runbookDone?, overwrite?}` → receipt；只允许 automation/测试用路径在 dataDir/tmp? 沿用其他导出端点规则；不新增 Agent 工具名（或给现有 promotion 工具? 本版 UI+桥）。
  - ep + BRIDGE。

### 8.4 状态机、真值表与错误码

| 状态 | 事件 | 行为 |
|---|---|---|
| idle | 打开 Sheet | 读取 entries（只读 `PromotionCalendar.entries`），默认 options；无写/无网络 |
| previewed | 切换选项 | 实时重算 counts/date range；空/过大警告；不写文件 |
| exporting | 点 Export | 校验 path/扩展/entries；写临时文件→回读→替换（覆盖带 .bak）；成功显示 receipt |
| cancelled/error | 取消/IO失败 | 不产生半文件；旧目标不变；显示可操作错误 |

**过滤/事件真值表**

| Entry kind | 默认 included | 选项 | 说明 |
|---|---|---|---|
| draft（plannedFor） | 是 | drafts | 含 overdue 标记，不改变时间；EVENT SUMMARY 标题 |
| runbook 未完成 | 是 | runbook | `runbookDone=false` 也包含未完成；done 不随默认 |
| runbook 已完成 | 否 | runbook + runbookDone | 可选导出，`X-DESIRE-DONE:true` |
| published（publishedAt） | 否 | published | 日期=publishedAt 本地日 |
| campaign start | 否 | campaigns | 日期=startsAt |
| runbook 选项关 | 全不导出 | — | runbookDone 置灰/忽略 |

**错误码**：`invalid-input`、`invalid-path`、`empty-selection`、`too-many-events`（>5000 截断策略可返回 `truncated` 而非失败；若仍 >2MB/超限 → `too-large`）、`output-exists`、`confirm-required`（若 overwrite 无确认）、`write-failed`、`backup-failed`、`verify-failed`；`truncated` 为 warning 非失败（不超过 5000 entries 上限时）。

### 8.5 UI 线框（文字）

```
┌ Export Promotion Calendar (.ics) ──────────────────── [Close] ┐
│ Include:                                                      │
│ [x] Draft posts & overdue    [ ] Published posts              │
│ [ ] Campaign start dates     [x] Runbook steps                │
│     [ ] Include completed Runbook steps                       │
│ ─────────────────────────────────────────────────────────────  │
│ 12 events · Drafts 4 · Runbook 6 · Campaigns 1 · Published 1  │
│ Range: 2026-12-18 → 2027-01-20                                │
│ Local only — no account credentials, post bodies or metrics.  │
│ footer: [Cancel]                         [Export .ics…]       │
└───────────────────────────────────────────────────────────────┘
```

### 8.6 性能与安全预算

- 纯本地生成 ≤5000 事件 <50ms（含格式化/折叠 <100ms）；文件 ≤2MB；不联网、不 EventKit、无权限弹窗；不新增同步域。
- 安全：仅导出运营日历已展示字段；明确排除账号 handle/cookie/token/metrics/正文全文/附件；路径只写用户选择位置/测试允许目录，写前校验扩展名；overwrite 确认 + `.bak` + 临时写回读；XML? ICS 转义防注入（换行/逗号），CRLF 规范；UID 确定性。

### 8.7 实现拆解与验收矩阵

1. Core：`PromotionCalendarICSCore.swift`（options/filter、ICS build/escape/fold/UID/date/all-day、counts/date range、limit/truncate、sha256 helper）。
2. Service：`PromotionCalendarICSService.swift`（entries gather、preview result、export temp/backup/atomic/re-read verify）。
3. UI：`PromotionCalendarICSExportSheet`（Scaffold、options、summary、export/reveal/error；fixture `promotioncalendarics`）；`PromotionCalendarSection` 入口按钮；本地化三语/AX。
4. 桥/E2E：`GET/POST /promotion/calendar/ics/*` + ep/BRIDGE；`tests/promotion-calendar-ics-e2e.py`（构造 campaign/draft/runbook/published fixture；预览计数选项真值；导出一致；独立 Python 解析 CRLF/行折叠/转义/UID/日期；重复导出一致；覆盖/坏路径/空/超限；重启持久 entries 不变）；`targeted.json` 登记 `promotion-calendar-ics`；回归 `promotion-calendar-conflicts`、`promotion-post-revisions`、`promotion-runbook-edit`、`promotion-report-*`。

| 层 | 断言 |
|---|---|
| harness | 转义（逗号/分号/反斜杠/换行/Unicode/长行 75 字节折叠不破 UTF-8）、日期含跨年/闰年/DST 全天、UID 稳定、排序稳定、过滤真值、truncate/大小上限、空集合、无禁用字段 |
| E2E | fixture 建帖/战役/runbook→preview counts 正确；export 文件字节/回读独立解析事件数/日期/SUMMARY/CATEGORIES/X-DESIRE 字段无敏感哨兵（账号/正文/指标不出现）；重复导出字节/UID 一致；options 开关生效；overwrite 确认/.bak/失败不损旧；重启后 entries 与导出一致；快照 PNG |
| 回归 | promotion calendar/conflicts/runbook/revisions/metrics 核心；Office/Attachment `.ics` 读取相关（若影响） |

### 8.8 风险与回退

- 风险：时区/夏令时全天日期偏移（用 calendar startOfDay + calendar date add，测试多时区/DST fixture）；ICS 注释放换行/特殊字符破坏（统一 escape/fold/CRLF 单测+独立解析）；导出包含不该有的字段（白名单构造 VEVENT，禁止整 Entry 反射）；覆盖用户文件（默认新文件、存在需确认、`.bak`）。回退：纯新增导出功能，不改现有日历/Store；问题可隐藏入口/停用桥端点，无数据迁移。

### 8.9 依赖与顺序

- 依赖 `PromotionCalendar`/`PromotionRunbook`/`PromotionStore`（只读）；不依赖其他条目；放批次 4；先 Core harness，再 Service/UI/桥/E2E。

---

## 9. 已落地先行项（main 已有，未发版，随本版发布）

以下为 v0.9.47 已发版后、本规划基线 `main` `409d8dac` 已包含但未发布的用户可见改动，不需要写入 v0.9.48 交付配额，但发版 CHANGELOG/What's New 需按事实合并，且发版闸门按其改动面决定是否跑 190/agent-eval/perf：

| 改动 | 提交 | 证据/状态 |
|---|---|---|
| Agent 聊天窗口：多条排队消息就地编辑/删除/立即执行；按轮折叠展开 + 回复预览；左侧消息条刻度/预览卡/跳转 | `c484beca` | 新 E2E `agent-chat-outline` 34/34；harness 10490/0；本地化 10760 |
| Boss 直聘/反调试站点 console 拦截安全化（不主动内省/强制转换页面对象；object ref 延迟 descriptor 查看） | `88a29b7d` | 新 E2E `console-trap-safety` 10/10；真实 Boss 首页稳定 |
| WebApp 图标选择优先显式栅格尺寸（非 `sizes:any` SVG）与旧低分辨率缓存修复 | `db23261a` | E2E `webapp-manifest` 11/11；真实 icon-512 字节一致 |
| 最小化后点 Dock 图标恢复窗口（applicationShouldHandleReopen deminiaturize + activate） | `03293c2e` | 行为修复；构建通过 |
| 隐藏 Sheet/面板头部/插件窗口 UI 打磨 | `b0e16b42` | 构建通过 |
| Sheet 体系全量迁移：v0.9.47 U-01 12 个后，剩余旧 Sheet 分批迁移至 173/173 Scaffold；同时新增 `DesireSheetScaffold.leading` 自定义头部图标；`check-sheet-scaffold.py` 忽略纯模型 `struct Sheet` 误报 | `34998ca3`…`409d8dac`（批次 3–25） | 巡检 **173/173 Scaffold / 0 旧 Sheet**；每批 Debug 0 error/0 warning；各批对应 E2E 全过（如 147/147、144/144 等） |

- 发版记录需注明：本版发版资产从 `feat/v0.9.48` 合 main 后基于包含这些先行提交的 main 构建；CHANGELOG [Unreleased] 已有这些条目（保持 `scripts/changelog.py` 规范）。
- 因先行项修改了 WebView 控制台注入（浏览器加载路径）、Window reopen 与 Sheet 共用组件，发版闸门需按规范把 `run-190` / `agent-eval` 与相关定向（`console-trap-safety`、`agent-chat-outline`、`sheet-design` 等）纳入回执/验证面。

---

## 10. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

| 轨道 | 本版取值 | 说明 |
|---|---|---|
| ⑪ DPP 持续完善 | **F-19 承担本轮 DPP 盘点** | 2026-12-22 盘点覆盖检测/更新 monitor/设置页安装/`DPPAdapterStore.installFromURL`/历史备份/F-10/F-11 diff/Studio/测试：结论为更新前缺少差异/风险/签名/固定版本审查（F-19），不是缺检测或历史；本版不修改 DPP 协议/schema/合并优先级/签名信任根/固定版本规则，不自动安装。 |
| ⑫ Website | **本版无改版** | 无站点内容/SEO/页面改版；发版日按 `VERSION-PLANNING.md` §4.2/发版清单同步版本号、下载链接、SHASUMS、What's New 要点；保持 tag 对齐。 |
| ⑬ desire-tools（Rust 扩展） | **本版无 Rust 改动** | B-18/A-19/F-19/W-20/V-20/I-19/O-19/P-20 均为 Swift/Foundation（Core 进 harness）；无新 extractor/命令；`release.sh` 仍跑既有 Rust 质量门（基线应全过），推送后无 Rust 改动 CI 额外关注（仍按 AGENTS 若触及 Rust 才扫 CI）。 |

---

## 11. 贯穿、跨条目契约与工程约定

### 11.1 可靠性与可发现性（⑨⑩）

- 每项随交：Foundation-only Core（进 `tests/run.sh` SOURCES + `tests/main.swift` 断言）、定向 E2E（登记 `tests/targeted.json` + 过 `check-targeted.py`）、适用时离屏快照（夹具数据 init 备好，不依赖前台/屏幕录制）、三语新键（过覆盖/格式/本地化符号冲突门）、AX 标识/help、桥端点 `ep(...)`/`docs/BRIDGE.md` 同步、`CHANGELOG.md [Unreleased]`（仅 `python3 scripts/changelog.py add`）。
- 无新 Agent 工具名：W-20 只扩展既有 `scheduleWorkflow` schema/描述（需更新 tool schema 静态夹具与相关 eval）；其余不走新工具名；无新同步域；新持久字段全部 Optional + 手写 `decodeIfPresent`（`Conversation`、`ScheduledTask`、任何新 manifest schema 自带版本/校验）。
- 错误约定：新桥/服务错误统一 `{ok:false,code,error:"Error: <code>"}` 或端点现有形状；错误码稳定、不回显敏感值/正文；UI 用本地化说明 + 可恢复动作。
- 可发现性：新入口（Bookmark Health 重定向操作、DPP Review Update、Workflow Schedule、ColorLook Pack、Batch Watermark、Spreadsheet sheet 菜单、Promotion Calendar ICS、Agent 草稿恢复）进入三语、AX、设置搜索/能力页（如适用）、桥文档；不遗漏 help。

### 11.2 共享文件、新目录与工程约定

- 新文件主要在现有 Feature 目录，自动进 Xcode 同步组（`apps/macos/Desire/` 下新增 `.swift` 无需改 pbxproj 文件列表）；Core 新文件逐个加入 `tests/run.sh` SOURCES（脚本 `main.swift` 编译所有 SOURCES，注意 300+ 文件耗时，计划只新增必要 8–10 个 Core，不拆碎）。
- 新 Sheet（F-19 `DPPAdapterUpdatePreviewSheet`、W-20 `WorkflowScheduleSheet`、V-20 `ColorLookPackSheet`、I-19 `ImageBatchWatermarkSheet`、P-20 `PromotionCalendarICSExportSheet`）全部必须使用 `DesireSheetScaffold`；`tests/check-sheet-scaffold.py` 保持 173+ 全绿 0 基线违规。I-19/其他新 Sheet 放进现有目录，按三层规范 Model/Store/View。
- 共享文件注意冲突：`AgentPanel.swift`/`AgentSessionStore.swift`（A-19 与 W-20 均可能触及但不同区域，分提交）、`AutomationServer.swift` 极大文件——新增端点优先进独立扩展文件（如 `AutomationServer+BookmarkRedirects.swift`、`+DPPUpdate.swift`、`+SpreadsheetSheets.swift`、`+PromotionICS.swift`、`+WorkflowSchedule.swift`），避免整文件重编/巨大 diff；`docs/BRIDGE.md`/`tests/targeted.json`/`Localizable.xcstrings` 逐项小 hunk 追加。
- Swift 约束：`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`；严格并发/`SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES`（每文件直接 import 使用框架）；`let` 不可变；`Result<_, String>` 禁止（专用 Error）；禁止 `Color.accentColor`/`ForEach(indices)`/`UserDefaults.standard`/私有 KVC 越界；写文件前 `.bak`（项目规则）、新输出不覆盖源；xlsx/office 写后回读/`unzip -t`；禁止并发构建/测试；验证用指定 `DEVELOPER_DIR` + `SWIFT_ENABLE_BATCH_MODE=NO`（Debug 增量；clean build 仅按需）。

### 11.3 跨条目依赖与耦合

- 八项彼此无强实现依赖（可并行开发但按批次顺序提交）；共享点：
  - A-19 与新聊天 UI 文件与 W-20 任务/Workflow 文件不同模块，需避免同时修改 `AgentScheduler`/`WorkflowPanel` 的 hunk（W-20 主要改 `WorkflowPanel/WorkflowSchedule*`、`AgentScheduler`，A-19 改 `Conversation/AgentSessionStore/AgentPanel`）。
  - F-19 复用 DPP 历史/diff/签署；不修改 W-20 或 Agent 工具目录。
  - V-20 复用 I-19 的本地预设思路但独立 Store/schema；不共享清单格式。
  - O-19 可能触及 `SpreadsheetReader/Writer/PaneLayout/ViewerView/AutomationServer` 共享较多调用点，安排旗舰先行、其余项多用独立文件减少冲突。
  - P-20 只读运营日历；不触及 PromotionStore 写路径。
- 发版内容冻结：实现开始前创建 `feat/v0.9.48`（或按用户指示直接 main 上小步提交？按 VERSION-PLANNING 开发期 feat/* 分支；规划文档先落 main/规划提交，实现分支 `feat/v0.9.48` 从当前 main 创建；发版时合 main 走 release 流程）。指标：每项完成即记录 commit、定向数字与快照；不跨项捆大提交（每项 Core/Store/UI/测试可 1–3 个提交但语义独立）。

---

## 12. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 12.1 五维能力证据（每项验收按此）

| 条目 | ① 声明/配置 | ② 执行接线 | ③ 用户可见结果 | ④ 持久化/重开 | ⑤ 异常恢复 |
|---|---|---|---|---|---|
| B-18 | Core 分类/计划/planHash；UI 勾选/确认 | Checker→Store apply/undo 真实 wiring；桥/测试 | Sheet 行/冲突/应用后 Undo banner | 书签 `updatedAt`/URL 落盘重启仍在（undo 仅会话） | stale-plan/conflict/undo-conflict 零写；检查中禁应用 |
| A-19 | Conversation Optional draft/queuedDraftRecords + Core 限值 | Panel↔Store debounce/flush；切换/退出/发送/队列 | 输入框恢复文本/引用/图片/附件；队列完整徽标 | 重启后草稿/队列/顺序/来源仍在；旧会话兼容 | 坏字段/超限/写失败降级不崩；不自动发送/不进导出 |
| F-19 | Plan/校验/哈希/TTL 声明 | 单次 fetch→verify→diff→UI→install 同 payload；桥 | Review Sheet 差异/风险/签名/成功状态 | plan 仅内存；安装落盘+历史快照可回滚/重启可查 | 未签名/pin/篡改/过期/stale/写失败零写 |
| W-20 | ScheduledTask workflowInputs/signature + Core | save schedule→scheduler fire→runner inputs；工具/桥 | Schedule Sheet 表单/预检/needs-review 徽标；运行结果 | 任务 JSON 重启保留 inputs/签名；旧任务兼容 | 敏感/未知/类型/缺必填拒绝；definition 改→needs-review 不启 webview |
| V-20 | Pack schema/Core 限额/冲突 plan | 导出目录包→预览验证→应用 LUT+project commit/undo | ColorLookSheet 导入预览/策略/应用/错误 | 包目录可重开预览；工程 Look 重开保留；undo 撤销 | 缺/坏 LUT/篡改/超限/容量/写失败整批拒绝+清理 |
| I-19 | Manifest schema/preset Core/Store | ImageBatchWatermarkStore 统一 Agent 工具 + UI sheet/JobDetail | Batch watermark Sheet + Job 进度/失败/补跑/取消 | manifest 原子落盘/重启详情与补跑；preset 重启保留 | 坏图/不支持项/manifest 写失败/取消/重试上限不动源/不覆旧输出 |
| O-19 | Workbook/rels SheetRef + XML 变换 Core | Reader/Writer/Viewer/Panes/Service/桥 | tabs 菜单 add/dup/rename/delete/move、错误提示 | 保存重开顺序/名/内容一致；备份历史可恢复 | 非法名/重名/公式引用/不支持内容/最后表/写失败零写回滚 |
| P-20 | Options/Core ICS 输出/限制 | Section 入口→Sheet 预览→Service 写文件；桥 | Sheet 选项/计数/导出回执/Reveal | 导出文件可被标准日历解析；重复导出一致 UID | 空/非法路径/output-exists/写失败/verify 失败不损旧文件 |

### 12.2 定向 E2E 与回归矩阵（目标；实测回填）

| 检查面 | 类型 | 核心断言 | 现有回归（建议） |
|---|---|---|---|
| `bookmark-redirects` | 新 E2E + Core | 本地假 3xx/冲突/确认/apply/undo/stale/桥 | 书签 CRUD/dedupe/health（现有） |
| `agent-draft-persistence` | 新 E2E + Core + AX | 草稿跨切换/重启、队列附件/引用/来源、发送清理、旧格式 | `agent-chat-outline`、会话导出/搜索/归档 |
| `dpp-adapter-update-preview` | 新 E2E + Core | 预览零写、diff/风险、签名/pin/篡改/过期/安装/历史 | `dpp-adapter-update`（现有）、`dpp-adapter-history*`、`dpp-adapter-checkup` |
| `workflow-schedule-inputs` | 新 E2E + Core | 非敏感 inputs 保存/生效/重启、敏感拒绝、needs-review 阻断、桥/工具 | `workflow-*`、任务触发日志、`scheduled-tasks` |
| `video-color-look-pack` | 新 E2E + Core | 导出包结构/无路径泄、冲突策略、LUT 应用、undo、重开、篡改拒绝 | `video-color-look`、`video-lut-health`、`video-project-pack`、`videopro` |
| `image-batch-watermark` | 新 E2E + Core | manifest/retry/cancel/坏图/同名、Agent 工具同源、重启详情、快照 | `image-batch-exif*`、`image-batch-retry`、`image-export-watermark`、Jobs |
| `xlsx-sheet-management` | 新 E2E + Core | add/dup/rename/delete/move XML/rels/独立回读、拒绝边界、备份回滚、跨重启、旧 `sheet=N` | 全部 spreadsheet/XLSX 相关（冻结/隐藏/合并/结构/条件/CSV/导出） |
| `promotion-calendar-ics` | 新 E2E + Core | preview 计数/options、ICS 解析/转义/折叠/UID/日期、导出/覆盖/失败、快照 | `promotion-calendar-conflicts`、`promotion-post-revisions`、`promotion-runbook-edit` |

### 12.3 第 0 天 Go/No-Go（编码前最小验证，失败整项顺延并记录）

| 条目 | 0-day 最小验证 | Go 判据 / 失败处理 |
|---|---|---|
| B-18 | 用 2 个不同 URL 书签 + 本地 302 fixture 跑通 checker→preview→apply→undo；确认 BookmarkStore 文件/同步字段 | 确认/撤销/冲突全过；若 checker 无法带 bookmarkID 或同步写副作用不可控 → 缩减为仅预览计划或顺延 |
| A-19 | 写一个带图片 data URI + 附件 + quote 的 mock draft/queue JSON 到临时 Conversation，编码/解码 roundtrip 并量文件大小；确认 DiskStore 写入/重启 | 字段无损、上限内、旧文件兼容；若会话文件膨胀超预期 → 限制图片为路径引用/缩到只文本+引用+附件（记录裁剪） |
| F-19 | 用本地 fixture adapter 包模拟已装+远程（签名/未签名/pin），调用 inspect/verify/diff 不写盘；确认下载只发生一次可复用 payload | Plan 与安装共享 hash、旧历史快照可回滚；若无法复用同一 payload → 允许下载两次但必须 hash 一致校验（不得盲装） |
| W-20 | 直接读写 ScheduledTask 旧 JSON + 新 Optional 字段；构造 2 个 input workflow 验证 `WorkflowInputsCore.resolveInputs` 与 `WorkflowScheduledRunner` 传参 | 旧任务兼容/新 inputs 落入执行/preflight needs-review 阻断；若 ScheduledTask 合成 Codable 不能安全增量 → 改手写 decoder 只加字段再过回归 |
| V-20 | 构造 2 个 Look + 1 个合成 `.cube` 的包目录，解析/哈希/写入临时 `VideoProLUTs`/apply Project | 包往返/LUT parse/apply+undo；若 `TimelineCore.ColorLUT.parse` 对测试 cube 限制过严 → 调整 fixture 或缩减包为只含内置调色（不含 LUT）并记录裁剪 |
| I-19 | 复用现有 `ImageBatchEditManifestCore` 思路写一个 watermark manifest 临时文件 + `ImageTransforms.load/save` 处理 2 张图 + 1 坏图；验证 `.bak` 原子写与 Job 取消 | 逐项状态/补跑/取消/源只读；若 ImageTransforms 不支持某格式 → 明确 `unsupported-format` 列表，不静默跳过 |
| O-19 | 生成 3 表 xlsx（含 sharedStrings/styles/公式/合并/绘图样例），写最小脚本/代码解析 workbook+rels 映射并完成 add/dup/reorder XML 断言；`unzip -t` + 独立 XML 回读 | 关系映射/XML 变换/包有效；若 rels/公式引用范围不可安全检测 → 缩小为 Rename/Reorder/Add（不做 duplicate/delete 或仅无内容表），记录顺延与原因 |
| P-20 | 生成包含中文/逗号/分号/长行/跨年/DST 日的 fixture，产 ICS 并用 Python stdlib 字符串/独立简单解析器验证折行/转义/DTSTART/UID | 输出符合 RFC 5545 关键项、重复稳定；若 UTC/全天时区有歧义 → 固定 VALUE=DATE + 本地日测试 |

**门禁**：0-day 每个验证脚本/最小用例记录在实现提交或规划执行记录；失败不进入实现，先改设计或顺延；不写只有按钮/入口的半项。

---

## 13. 批次、依赖与提交顺序

> 待用户说「开始」后创建 `feat/v0.9.48`（从 main 当前规划提交后的 HEAD），每批完成独立构建/测试/提交；不并发构建与测试；按改动面跑定向 E2E 与必要回归。

| 批次 | 内容 | 依赖/顺序 | 交付物与提交建议 |
|---|---|---|---|
| 0 | 0-day Go/No-Go（上表 8 项最小验证；尤其 O-19 XLSX 关系解析） | 无；先做 O-19 0-day 与 F-19/A-19 小夹具 | 各 0-day 结果记入 AGENT-HISTORY/规划 §15 实施记录；不提交半成品产品代码 |
| 1 | **O-19 核心/读写链路**：Core → IO Service → Reader/Writer/Viewer/Panes 稳定 key → 回归 spreadsheet 全量 | 旗舰先行，风险最高；与其余项解耦 | 独立提交：Core+harness；IO service；Viewer/Writer 迁移；UI 菜单/桥/E2E → 最终 `xlsx-sheet-management` 全绿、所有 spreadsheet 回归 |
| 2 | **A-19**：Core+Conversation 字段/迁移 → AgentSessionStore/Panel debounce/flush/队列完整记录 → E2E/AX | 依赖批次 1 无；可并行；与 W-20 分文件提交 | 每步独立提交；不破坏 `agent-chat-outline`/会话导出 |
| 3 | **B-18**：Core+Store apply/undo → checker/Sheet UI → 桥/E2E/快照 | 独立；在 A-19 后提交避免 `AgentPanel` 冲突无，可提前 | 独立提交；回归书签/同步字段 |
| 4 | **F-19**：Core+Store prepare/install 分离 → Preview Sheet/入口 → 桥/E2E/快照 | 依赖 DPP 现有 diff/history；可并行 | 独立提交；保留旧 update-check 端点；回归 dpp-* |
| 5 | **W-20**：Core/任务 Optional 字段/迁移 → Scheduler/runner preflight → Schedule Sheet/菜单 → 桥/工具 schema/E2E | 依赖 W-19/workflow inputs；在 A-19 后 | tool schema 更新 + fixture/tool-names；回归 workflow/task；`run-190` 一次（批 1 或发版前？按改动面在发版前执行一次并记回执/记录） |
| 6 | **V-20**：Core/Service → ColorLookSheet/Pack Sheet/桥 → E2E/快照 | 依赖 V-19/LUT；可并行 | 独立提交；回归 video-color-look/lut/project-pack |
| 7 | **I-19**：Core/Store/manifest+preset → Agent 工具改走 Store → Batch Watermark Sheet/JobDetail → E2E/快照 | 依赖 I-18/I-15/Jobs；可并行 | 先改 Agent 工具并回归其现有测试，再加 UI |
| 8 | **P-20**：Core/Service → Calendar ICS Sheet/入口 → 桥/E2E/快照 | 独立；最后收尾 | 独立提交；回归 promotion 日历/runbook |
| 9 | 文档与发布准备（不自动发版）：更新 `docs/BRIDGE.md`/`AGENTS` 必要规则、`CHANGELOG` Unreleased（各条目用 changelog.py）、What's New 0.9.48 ≥3 条三语、`ROADMAP-0.9.48-PLAN.md` 回填实施记录、BACKLOG 状态更新、AGENT-HISTORY 增补；统一验证（harness、各定向、本地化/静态门、Debug build）；等用户说「发」才跑 `release-gates.sh 0.9.48` 与 `release.sh 0.9.48` | 所有项完成 | 发版后补 §发版记录（tag/build/资产/闸门数字），不推送直到用户发 |

- 若容量紧张裁剪顺序按 §0.2（P-20→V-20→I-19→W-20→F-19→A-19→B-18）；O-19 若 0-day 失败可缩为安全子集（Rename/Reorder/Add 无 rels 限制）并明确记录，不能静默半交付。
- 跨条目共享文件（`AutomationServer`/`Localizable.xcstrings`/`tests/targeted.json`）按项小步追加，避免多任务并发写同区域冲突；全部完成后 `bash tests/run.sh`（全 harness）与静态门各一次。

---

## 14. 风险登记、候补池与 DoD

### 14.1 风险总表（跨条目）

| 风险 | 影响面 | 概率/影响 | 缓解/回退 |
|---|---|---|---|
| O-19 sheet 身份迁移遗漏某调用点（Viewer/Panes/Writer/条件格式/结构写回） | 办公文件损坏/写错表 | 中/高 | 0-day 链式验证；新 API + 旧签名兼容；逐调用点 grep；独立回读校验；失败回滚 `.bak`；必要时回退为安全子集 |
| XLSX 复杂特性（公式引用、definedNames、drawing、table、pivot、calcChain） | 文件损坏/公式错 | 中/高 | 默认失败关闭：检测公式引用/不支持关系拒绝；清 calcChain/fullCalcOnLoad；保留未改部件逐字节；合成 fixture + 独立 XML 断言 |
| A-19 草稿/附件会话文件膨胀/旧版读写兼容 | 数据丢失/体积 | 中/中 | 限额/截断提示；Optional 字段 + 旧 `queuedMessages` 兼容写入；损坏字段丢弃不崩；不自动发送 |
| F-19 更新 payload 二次获取不一致/信任绕过 | 安全/供应链 | 低/高 | 单次 fetch + expectedSHA + stale-installed；仅复用现有签名/信任/pin/persist 路径；预览不落盘；失败零写 |
| W-20 敏感输入写入任务文件 | 隐私 | 低/高 | Core 拒绝 sensitive input/step；schema 仅非敏感 key；桥/日志不泄漏；needs-review 阻断 |
| V-20 导出/导入路径逃逸/大 LUT 卡顿/替换误覆盖 | 数据/安全 | 低–中/中 | 目录白名单/拒 symlink/哈希校验/限额；replace confirm；一步 undo；失败回滚并清理新 LUT |
| I-19 批量任务行为变化/重名覆盖旧输出 | 用户文件 | 中/中 | 沿用 `Watermarked/` 与 `-2` 避让不覆盖；不改源；旧 Agent 工具测试回归；manifest 原子写失败不删已写输出 |
| B-18 误更新/误合并/恢复失败 | 书签数据 | 低/中 | 默认安全选择；冲突不选；confirm；undo 冲突零写；不删书签/不自动合并 |
| P-20 ICS 转义/时区/敏感泄漏 | 日历可用性/隐私 | 低/中 | Core 白名单/转义/折行/全天本地日；禁止字段 sentinel；独立解析测试；默认新文件 |
| 大文件/构建（AutomationServer 巨文件重编） | 开发效率 | 中/中 | 新桥逻辑放独立扩展文件；不并发构建/测试；构建与测试日志检查；单批小提交 |
| 已落地先行项（console/window/sheet）回归影响 | 浏览器/窗口 | 低/中 | 发版闸门前跑相关定向与必要全量 `run-190`/`agent-eval`；不改其逻辑除非新条目需要（本版不需要） |

### 14.2 候补池（本版未取，后续迭代逐步完善）

- B-18 后续：书签健康检查报告导出/定时检查、书签导入导出统一格式。
- A-19 后续：多窗口草稿实时同步、跨设备草稿（需同步白名单设计）、草稿/未发送附件集中管理。
- F-19 后续：适配器更新渠道/忽略版本、签名密钥信任管理 UI、批量适配器更新。
- W-20 后续：更多 recurrence 编辑（weekly/monthly/custom）、模板/技能迁移包统一、W-19 可选 replace。
- V-20 后续：Look 预览缩略图、批量套用/混音式批处理、全局 Look 库；V-19 后续跨工程库/导出包。
- I-19 后续：水印预设导出包/同步、批量水印逐图参数、批量任务链。
- O-19 后续：XLSX 公式引用安全重写、图表/绘图复制、工作表保护/隐藏；O-07 独立评估。
- P-20 后续：Calendar 双向导入/多日历选择、运营提醒通知；P-01/P-02/P-04 真实平台 L3/L4 仍需用户明确授权与测试账号，不因本版未取而丢弃。
- 其他旧候补：B-18 以外 B 系；A 系；F 系；W 系；V-05/V-06 独立 spike；I-06/I-16 后续；O-05 文档维护；P-05 持续维护；Website 改版；Rust extractor 新格式等均按 `ROADMAP-BACKLOG.md` 原门槛保留。

### 14.3 Definition of Done（每项通用）

- [ ] 0-day Go/No-Go 通过并记录；失败项按规则顺延/缩范围，未静默交付。
- [ ] Foundation-only Core 进 `tests/run.sh` SOURCES + `tests/main.swift` 断言通过；Core 无 SwiftUI/AppKit 依赖（IO 层除外）。
- [ ] 五维证据：声明/配置 → 执行接线 → 用户可见结果 → 持久化/重开 → 异常恢复逐层有断言/证据。
- [ ] 新定向 E2E 通过（`tests/targeted.json` 登记 + `check-targeted.py`）；相关回归通过；环境跳过单列（exit 3，不算通过）。
- [ ] 新/改 Sheet 全部使用 `DesireSheetScaffold`；`check-sheet-scaffold.py` 0 基线违规；新文案三语进 `Localizable.xcstrings` 且覆盖/格式/符号冲突检查通过；AX 标识/help 齐全。
- [ ] 新桥端点 `ep(...)`/`docs/BRIDGE.md`/`check-routes.py` 一致；不新增未登记工具名，既有工具 schema 变更同步夹具/文档。
- [ ] 新持久字段 Optional + 手写 `decodeIfPresent`；旧文件/旧任务/旧会话/旧工程可读；损坏/超限/越界/符号链接有明确失败关闭且不写源/不覆盖旧有效输出（unzip -t/回读验证适用时）。
- [ ] Debug clean build 0 error（警告尽量清零，按 2026-12-15 规则非硬门但本地清零）；不并发构建测试；未触碰 `/Applications/Desire.app`/未污染用户偏好/未触碰真实服务端口。
- [ ] CHANGELOG [Unreleased] 通过 `scripts/changelog.py add` 记录；AGENT-HISTORY 记录实施与偏差；规划稿 §15 实施记录回填提交/定向数字；必要时 AGENTS/ARCHITECTURE-DECISIONS 沉淀通用规则。
- [ ] 未说「发」不推送/不发版/不创建 tag；发版走 `docs/VERSION-PLANNING.md` §4/§5 与 release 分支隔离、本地稳定证书双架构、闸门回执。
- [ ] 全部完成后统一跑 `bash tests/run.sh`、静态门（route/targeted/conventions/localization/changelog/whatsnew）、相关 `run-190`/`agent-eval`（按本版改动面在发版前一次）并记录结果。

---

## 15. 规划检查记录（2026-12-22）

- 已按 `docs/VERSION-PLANNING.md` §3 核对：规划稿含状态头、基线、参考分析、版本号规则、主题分布、核实先于规划、不做；八主题各 1 项（① B-18、② A-19、③ F-19、④ W-20、⑤ V-20、⑥ I-19、⑦ O-19、⑧ P-20）；主题地图、范围守卫、已拍板/默认决策、开放问题、可选轨道、跨条目契约、UI 线框、状态机/真值表/错误码、性能与安全预算、五维能力证据、统一验证矩阵、第 0 天 Go/No-Go、批次依赖、风险表、候补池与 DoD 齐全。
- 2026-12-22 对基线 `main` `409d8dac` 复核：v0.9.47 已发版（tag `v0.9.47` → `caa8dc4d` / 构建 688）；当前 `main` 另有未发版先行项 `db23261a`/`b0e16b42`/`03293c2e`/`c484beca`/`88a29b7d`/Sheet 批次 3–25 至 `409d8dac`（173/173 Scaffold、0 旧 Sheet；本地化 10761；最近全量 harness 10490/0；定向登记 396 面）。新增候选 ID A-19/F-19/W-20/V-20/I-19/P-20 已确认未在旧稿/候补池占用；B-18/O-19 来自 BACKLOG §2.9，旧证据经代码复核仍成立（行号已更新）。
- 核实先于规划剔除/降级：确认 F-10/F-11/F-12/F-17（DPP 历史/差异/来源/健康）、W-18/W-19/WorkflowInputs（输入校验，缺定时配置）、I-18/ImageWatermarkRenderer（单图导出，缺批处理 manifest/预设）、I-15/ImageBatchEdit manifest（可复用模式）、V-19 Look（缺跨工程包）、O-20 PPTX 结构（已支持但 XLSX 未支持）、P-17/P-18/P-19（已实现）不重复作为本版新项，只复用其能力。
- 本稿只新增规划与索引文档（未改产品代码、未建分支、未构建、未跑测试、未推送、未发版）；后续进入实施前按 §12.3 做第 0 天验证并记录。

---

## 16. 实施记录

**2026-12-22 实施完成（未发版）**——用户说「开始」后从 `main`/`409d8dac` 建 `feat/v0.9.48`（带入规划提交 `9656a592`），八主题八项一次性实现，首轮实施提交 **`dbad8c78`**（44 个文件，+7278/-117）；随后用户说「要不再完善一下再发」，按 §16.1 补齐首轮列出的缺口（提交 `7fdddf96`）。未推送、未合 main、未调用发版流程。下表为首轮记录；最终数字与剩余边界以 §16.1 为准。

| 项 | 落地内容 | 验证与偏差 |
|---|---|---|
| **B-18** | `BookmarkRedirectPlanCore`（目标校验/环/过期/重复冲突分类、稳定 planID、planHash、stale/选择/确认校验、一步 undo 冲突检测）；`BookmarkLinkChecker.RedirectNote.bookmarkID`；`BookmarkStore` 生成/应用/撤销；`BookmarkHealthSheet` 复选框/分类/提示/确认/Undo；桥 `POST /bookmarks/redirects/preview|apply|undo`。 | harness `BookmarkRedirectPlanCore` 分类/过期/冲突/undo 断言；`v0948-features` 覆盖 bridge plan/apply 校验/undo；stale/冲突细节由 harness 覆盖。 |
| **A-19** | `Conversation` 手写 `decodeIfPresent` 新增 Optional `inputDraft`/`queuedDraftRecords`；`AgentSessionStore` 恢复/保存草稿与完整队列（含 images/attachments/quote/origin，旧 `queuedMessages` 回落 `.system`）；`AgentPanel` 450ms 防抖 + 切会话/提交前刷盘；DEBUG 桥 `/diag/agent-draft`。 | harness 往返/旧格式兼容/损坏宽容断言；`v0948-features` 只覆盖 debug set/state/clear 与队列字段，**未做真实跨进程重启 + UI 自动化恢复测试**。 |
| **F-19** | `DPPAdapterUpdatePreviewCore`（10 分钟 TTL、签名/固定版本状态、风险/差异评估、planHash、expectedSHA）；`DPPAdapterUpdatePreviewService` 内存计划；`DPPAdapterStore.prepareRemoteUpdate`/`installPreparedRemoteUpdate` 拆成单次下载再安装；`DPPAdapterUpdatePreviewSheet` + `DPPSettingsSection`「Review Update…」；桥 `preview|apply`。 | harness 签名/固定版本/过期/哈希/风险断言；`v0948-features` 仅验证未知适配器错误路径，**没有 fake 签名远程包的实际安装 E2E**；旧直接安装入口保留。 |
| **W-20** | `WorkflowScheduleInputCore`（只接受声明非敏感输入、拒绝敏感步骤/输入、签名、needs-review 预检）；`ScheduledTask` Optional `workflowInputs`/`workflowInputSignature`；`AgentScheduler` 定时执行前预检，未就绪记录失败原因，就绪传 inputs 给现有 runner；`WorkflowScheduleSheet`/`WorkflowPanel` 入口；桥 `/workflow/schedule` 与 `/workflow/schedules` 扩展；既有 `scheduleWorkflow` 工具增加 `inputs`。 | harness 解析/签名/拒绝/预检断言；`v0948-features` 仅查 schedules 可读/参数校验，**未做到期触发执行 E2E**；敏感值零持久化。 |
| **V-20** | `VideoColorLookPackCore/Service/Sheet`：目录包 schema `desire-video-color-look/1`（manifest/looks/受管 LUT 内容寻址、限额、冲突策略 rename/skip/replace、packHash、保留 grade 字段）；`ColorLookSheet` Export Pack…/Import Pack… 与预览确认；应用一次 `store.commit` 可撤销。 | harness 清单/哈希/冲突计划/LUT 限额断言；`v0948-features` 未覆盖真实导出→导入流程，**无独立 V-20 E2E**；导入应用路径只经编译与服务层单测未做现场往返。 |
| **I-19** | `ImageBatchWatermarkManifestCore`/`ImageBatchWatermarkStore`/`ImageBatchWatermarkSheet`：manifest schema、逐项状态/失败补跑/取消、本地参数预设（DiskStore）、输出重名避让与绝不覆盖源图；Agent `batchWatermarkImages` 与 `JobControl.cancel` 统一委托 Store；`ImageEditorView` 菜单入口。 | `v0948-features` 实测启动/2 图完成/输出文件/无失败补跑；**取消、坏图部分失败、失败补跑未做 live E2E**（core/store 路径有 harness 断言）；**`JobDetailView` 的 manifest 摘要/重试按钮未接线**（计划中的 UI 项省略，Agent/桥/Sheet 可用）。 |
| **O-19** | `XLSXSheetStructureCore/Service`：解析 workbook/rels 与稳定 SheetRef、增/复制/改名/删除/移动、关系重写、备份/原子写/unzip -t/回读/失败回滚、公式引用与未支持部件拒绝、清 calcChain；`SpreadsheetReader`/`SpreadsheetXLSXWriter` 改为按关系解析真实 partPath；`SpreadsheetViewerView` 工作表菜单（增/复制/改名/删除/左右移，保存脏编辑后执行、清缓存重载）；桥 `GET /spreadsheet/sheets` + `POST /documents/spreadsheet/sheet-op`。 | harness 结构/关系/边界/序列化断言；`v0948-features` 覆盖 sheets/op/删除 confirm/回滚验证；回归 `spreadsheet-writeback` 27/27、`spreadsheet-format` 9/9。**偏差**：Viewer/Panes 仍以当前 ordinal 重载全部缓存，未将全量缓存改为稳定 key 跨操作保留；不做公式跨表改写（检测后安全拒绝）。 |
| **P-20** | `PromotionCalendarICSCore/Service`：汇总帖子计划/Runbook 为条目、RFC 5545 转义/75 octet 折行/CRLF/VALUE=DATE/UTC/确定性 UID、数量/大小上限；`PromotionCalendarICSExportSheet` + `PromotionCalendarSection` 入口；原子写/`.bak`/回读/SHA256；桥 `GET /promotion/calendar/ics/preview` + `POST /promotion/calendar/ics/export`。 | harness 填充 fixture 的事件统计/转义/折行/重复稳定断言；`v0948-features` 在空实例上只验证空预览/导出结构，**未用有帖子的 live 日历做导出 E2E，也未验证系统日历导入**。 |

**验证汇总（首轮提交 `dbad8c78`，已被 §16.1 最终结果覆盖）**
- `bash tests/run.sh`：首轮 **10517/0**（`testV0948Core`）。
- 新定向：`v0948-features` 首轮 **26/26**；相关回归通过。
- 静态门：首轮本地化 10876 键 / 格式 1357 / conventions 2051 / Sheet 178/178 / 定向 397 面。
- 构建：首轮 Debug **0 error / 0 warning**；未执行 `run-190`、`agent-eval`、What's New、Release 闸门/双架构上传。

---

### 16.1 发版前深耕补齐（提交 `7fdddf96`，2026-12-22，未发版）

针对首轮列出的缺口逐项补强并实跑：

- **I-19**：`JobDetailView` 接入 `ImageBatchWatermarkSummaryView`（manifest 摘要/失败项/重试/Show Output）；任务启动/重试即写 `artifactURL`，运行中可读 manifest；修复预设启动未加载（`ImageBatchWatermarkStore.init` 即从 DiskStore 载入）；新增 DEBUG 挂起门闩与预设辅助桥；E2E 实测坏图部分失败→修复仅补失败项（done 输出 hash/mtime 不变）→无失败拒绝→3 图挂起后 `/jobs/cancel`（1 done / 2 cancelled / 源不变）→预设写盘跨重启可见→`imagebatchwatermarkdetail` 快照。
- **V-20**：新增桥 `POST /video/color-look-pack/export|preview|apply`；导出父目录与导入包拒绝符号链接；实测含受管 `.cube` 的工程导出→只读预览哈希→`rename` 导入为 `Pack Warm (2)` 并复用同字节受管 LUT→一步 undo→`replace` 未确认拒绝→确认替换→哈希过期拒绝→缺失包拒绝。
- **F-19**：抽共享 `prepareUpdatePayload`，统一签名/信任/固定版本/`pinState`；补齐 `ImportError` 映射错误码与过期计划清理；新增 DEBUG 本地签名包预检夹具；实测信任发布者→导入 v1→本地 v2 预检（signed-trusted/差异）→缺 confirm/错误 SHA 拒绝→安装 v2 并写历史→钉住 v1 拒绝 v0→篡改签名拒绝→撤销信任后 untrusted-key；harness 补全 untrusted/invalid/malformed/downgrade/nameMismatch/过期/name 校验分支。
- **W-20**：实测声明必填输入→带 `inputs` 排程→`evaluate` 模拟到期执行 3 步成功且历史不泄漏输入值→改声明后 `needs-review` 阻断并写失败记录且不产生 workflow run→恢复声明后再次执行成功→既有 `scheduleWorkflow` 工具带 `inputs` 更新排程；harness 补敏感输入/敏感步骤/needs-review/缺必填分支。
- **A-19**：实测导入 live 会话→富草稿（文本/图片/附件/引用）+ 两条完整队列（id/images/attachments/quote/origin）→草稿/队列不进会话 JSON 导出→退出并用同一封闭 dataDir 重启→打开保存的会话后草稿与两条队列字段逐项恢复；harness 补 Conversation 富字段往返与旧 `queuedMessages` 解码。
- **P-20**：实测创建真实草稿→预览计数→导出非空 ICS（CRLF、VCALENDAR、事件数、转义逗号/分号、`SUMMARY`、全行 ≤75 UTF-8 字节、`VALUE=DATE`、确定性 UID）→已有文件拒绝→覆盖写留同字节 `.bak`→非 `.ics` 路径拒绝。
- **O-19 / B-18**：实测公式引用重命名返回 `formula-reference` 源文件字节不变、最后工作表删除返回 `last-sheet` 不变；B-18 未确认 apply 零写、undo 冲突返回 `undo-conflict`+ids 且保留人工修改。
- **端点目录 / 检查**：`GET /` 的 `endpointCatalog` 通过 `v0948EndpointCatalog()` 收录全部 19 个扩展/DEBUG 路由（实测 catalog 命中）；`tests/check-routes.py` 同步扫描 `AutomationServer+V0948.swift`；`docs/BRIDGE.md` 修正错误码/字段并补齐新端点。
- **最终验证**：
  - `bash tests/run.sh`：**10526/0**（`HARNESS_STATUS:0`）。
  - `v0948-features` **27/27**、`v0948-deep` **87/87**（后者结束会重启同一封闭 dataDir）。
  - 回归：`workflow-params` 21/21、`dpp-adapter-signing` 9/9、`video-color-look` 23/23、`spreadsheet-writeback` 27/27、`spreadsheet-format` 9/9、`image-export-watermark` 11/11、`promotion-calendar-conflicts` 33/33、`image-batch-retry` 20/20。
  - 静态门：本地化 **10879** 键、格式 **1359** 键 0 问题、conventions **2052** 文件零违规、Sheet **178/178** Scaffold、定向 **398** 面、工具名 351 一致、routes/CHANGELOG verify 通过。
  - Debug 增量构建 **BUILD SUCCEEDED，0 error / 0 warning**（`/tmp/desire-build-v0948-deep2.log`）。
- **仍留待发版前/后续（如实记录）**：F-19 实测用 DEBUG 本地签名包替代 HTTPS 下载（下载/校验同函数路径，未做真实外网拉取）；A-19 重启后为空白面板，测试经 `/agent/open` 打开保存会话验证恢复（面板可见时的 `resumeLatestConversation` 由既有逻辑覆盖）；W-20/V-20/F-19 的 UI Sheet 未做 AX 驱动（桥/服务/工具路径已实测）；O-19 Viewer 仍按 ordinal 重载缓存、公式跨表引用只拒绝不重写；`run-190`、`agent-eval`、What's New 0.9.48、`release-gates.sh 0.9.48` 与双架构上传等用户说「发」后执行。

---

## 17. 发版记录（2026-12-22）

- 用户说「发」。`feat/v0.9.48` 快进合入 `main`（`31aa9d4a` 为闸门回执提交，`release/v0.9.48` 创建于其后的冻结提交 `42cc1276`）；`scripts/release-gates.sh 0.9.48` 回执 `31aa9d4a`：**releaseBuild=passed（增量 Release 构建零警告）**、**smoke=passed（48/48）**，harness/190/agentEval/perf skipped。
- `DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh bash scripts/release.sh 0.9.48` 完成冻结并推送 `release/v0.9.48`：冻结提交 **`42cc1276f2e2f91164e9a5c76104dfb2e33ae0ad`**（版本 **0.9.48** / 构建 **689**；CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **10526/0**（本地化 **10887** 键、格式 1359 键 0 问题、What's New **54** 条最新 0.9.48）、`scripts/check-rust.sh`（fmt/clippy -D warnings/test）全过、闸门回执/版本断言通过。
- **发版签名事件**：`apple-env.sh` 的新 Apple Development 证书 `9243E9F9…`（Team `F8JZTX6J52`）在发版时再次被 Apple 吊销（`SecStaticCode verification failed` / `CSSMERR_TP_CERT_REVOKED`），Gatekeeper 将 arm64 签名包移入废纸篓并导致 arm64 sidecar 握手失败（未建 tag/Release）。确认根因为同一 Apple Personal Team 在多台 Mac 的 Xcode 自动签名下互相替换/吊销 Apple Development 证书；**决定停止用 Personal Team Apple 证书做发版**，改为默认稳定自签 `~/.config/desire-signing/env.sh` 的 `Desire Local Signing`（`~/.config/desire-signing/apple-env.sh` 已改名封存为 `apple-env.sh.revoked-9243.bak`，0600）。`UpdateSigningPolicyCore` 的 `legacy-rollback` 允许 v0.9.47（Apple Team）升级到旧自签新包（首次读钥匙串可能多一次授权）。
- 使用稳定自签续跑 `scripts/release-local.sh 0.9.48 --from package` 完成双架构签名/打包并创建 tag/Release（复用已构建 x86_64，重建 arm64；arm64/x86_64 Release 构建各 0 警告；首次 package 在创建 Release 后、上传前被取消），随后 `scripts/release-local.sh 0.9.48 --from publish` 完成资产上传与远端回验。资产（远端三方 digest 一致）：
  - arm64 `Desire-v0.9.48-macos-arm64.zip` **83,386,580 B** SHA-256 `a441b6f781b174549de26eb3dfc400007f60cb6b5d687bbc01cfc09feeccc415`
  - x86_64 `Desire-v0.9.48-macos-x86_64.zip` **87,663,331 B** SHA-256 `034f5ec41aff36bfcacb88e4e4985f5f302e5be91db6136cd5844513cad3ef79`
  - `SHASUMS256.txt` **195 B** SHA-256 `74f27572d5a07ed9429aa98237aa2c25d32d536b6c10b5db8dd3cc9453300ce5`
  - `rollout.json` **35 B** SHA-256 `4af3afc373f945bdb994b679f8f0500cb01d5b5e384ba871f9899d4eb66ace89`（`{"version":"v0.9.48","percent":100}`）
- tag `v0.9.48` → `42cc1276f2e2f91164e9a5c76104dfb2e33ae0ad`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.48 ；`release/v0.9.48` 已快进合回 `main` 并推送；`main` 同步推送至 `42cc1276`。清理：`defaults delete me.siwi.Desire.automation`，无残留开发/假端点/构建进程与 8799 监听，未触碰 `/Applications/Desire.app`；`defaults read me.siwi.Desire aiActiveProfileID` 在当前域未找到（未主动删除用户域键）。
- 未执行（按需项）：`tests/run-190.sh`、`tests/agent-eval.py`、perf（闸门回执 skipped；本版功能项由 harness + `v0948-features` 27/27 + `v0948-deep` 87/87 + 8 个回归面覆盖）。
