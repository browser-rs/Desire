# v0.9.44 规划稿（2026-12-20）—— 补得全 · 验得实 · 回得稳

> **状态**：**已发版（2026-12-20，tag `v0.9.44` → `29969aca` / 构建 685；闸门回执 `f35214a7`、`release/v0.9.44` 已合回 main）**。八项均按 §0.3 默认与 §13 批次独立提交，另含先行 API 调试面板 + VideoPro 独立全屏页；harness **9762/0**、本地化 **10338** 键、What's New **50** 条最新 **0.9.44**、八项定向 E2E **302/302**、相关回归 35 面通过、Debug clean build 零警告；见 §16 实施记录。
> **基线**：`main` / `f4af09f0`。v0.9.43 已发版（2026-12-19，tag `v0.9.43` → `1764c0c5` / 构建 **684**；闸门回执 `d4ff96af`，harness **9333/0**，本地化 **10071** 键，What's New **49** 条最新 0.9.43，Apple Development Team `F8JZTX6J52` 双架构 Release 各 0 警告）。v0.9.43 之后 `main` 已先行落地 9 个未发版提交：API 调试面板 `b06524db`/`866a7044`/`2d8c8584`/`58d49f6a`/`d51126b4`/`679b6237` 与 VideoPro 独立全屏页 `8e59fd8d`/`aebbd301`/`f4af09f0`；当前基线 harness **9362/0**、本地化 **10156** 键、What's New **49** 个版本记录最新 0.9.43、定向登记 **359** 面、Debug 构建 0 警告（`api-debug` 23/23、`video-pro-page` 4/4、`video-preview-lifecycle` 16/16）。两项先行已落地内容纳入本版发版范围（§9）。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) 候选池（B-14 另一半、A-14 技能效果报告、F-14 另一半、W-15 后续、V-15 后续、I-14 后续、O-16 后续、P-15 后续）与 [IMPROVEMENT-ANALYSIS-2026-12-16.md](IMPROVEMENT-ANALYSIS-2026-12-16.md)、[ANALYSIS-THEMES-2026-12-16.md](ANALYSIS-THEMES-2026-12-16.md)、各主题分析报告、[OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md](OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md)/[OPERATIONS-SYSTEM-PLAN.md](OPERATIONS-SYSTEM-PLAN.md)。分析报告只作取项辅助参考，不是事实结论或范围约束；本轮逐项重新 grep/读码复核，新增候选 ID：B-15、A-15、F-15、W-16、V-16、I-15、O-17、P-16。
> **版本号规则**：0.9 段内按 patch 0.9.44 排；每个已验证条目独立 commit；不推送/不合 main/不发版直到用户明确说「发」。
> **主题**：八主题各 ≥1 新项：① **B-15** 过滤订阅规则清洗预览与安全另存 + ② **A-15** 技能使用效果报告与本地导出 + ③ **F-15** DPP Studio 失败选择器候选推荐与只读 DOM 证据 + ④ **W-16** 工作流配置版本历史与安全回滚 + ⑤ **V-16** 导出预设包迁移校验与冲突预览 + ⑥ **I-15** 批量 EXIF 清理失败补跑与 v2 manifest + ⑦ **O-17** Office 全故事区修订/批注与 PPTX 现代线程批注安全清理 + ⑧ **P-16** 运营回复模板库、变量预演与本地版本回滚（P0 旗舰）；另含 §9 先行已落地 API 调试面板 + VideoPro 独立全屏页。可选轨道 0 项（§10 明确盘点结论）。
> **核实先于规划**：已排除已存在的机制：`FilterListHistoryCore/Service/Sheet`（B-13，更新回滚）、`FilterListManifestCore`（manifest 迁移）、`SKILL` 的 `SkillUsageRecord` 简单成功率展示与 `SkillUsageCodec`（A-15 只补报告/导出，不重做 usage 记录）、`DPPStudioPreviewService` 只读选择器预览与 `DPPStudioRepairCore` 草稿修复（F-15 只补 DOM 候选推荐）、`WorkflowStore.runs`/`WorkflowAssertCore` 运行历史（W-16 只补配置版本）、`VideoExportPresetStore` 已有原始 JSON 导入导出（V-16 只补带 schema/manifest/冲突预览/校验的迁移包）、`ImageBatchEditManifestCore` 已有批量修图重试（I-15 只补 EXIF 批处理的失败补跑/v2 manifest）、`OfficeCleanupCore/Service` 已有 DOCX document.xml 批注/简单修订与宏清理（O-17 只补全故事区与现代线程批注）、`PromotionReplyDesk.template(for:)` 四个静态模板与 `PromotionReplyHelper` 填表不发送（P-16 只补自定义模板库/版本/预演，不触碰发送审批链）。已存在的 capability/health/audit/history/清理机制不重复实现，不把"字段存在"误当"用户可用"。
> **不做**：不新增/修改同步域与后端白名单（服务端 19 域白名单不变，运营台账仍复用既有 promotion 域）；不新增 Agent 工具名（`toolDefs` 保持 **351**，不改 `agent-eval.py` CASES）；不新增 Rust 提取器/sidecar 命令（⑬ 无变更）；不触真实平台登录/发布/回复/自动审批/真实模型调用（所有 E2E 仅 loopback 夹具/本地样本）；不原地清理/覆盖/删除用户源文件、源工程、源文档、源模板、源订阅源；不重开 App Sandbox；不改变既有 O-15/O-16 默认拒绝边界（O-17 的 PPTX 现代批注清理必须显式 opt-in）；不自动应用 F-15 候选、不自动替换 P-16 草稿、不自动审批；不触碰 `/Applications/Desire.app`、不要求前台/授权窗/守屏。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-16** 运营回复模板库、变量预演与本地版本回滚 | P0 旗舰，承接 P-03/P-15、`PromotionReplyDesk`/`PromotionReplySheet` | M–L | `PromotionReplyTemplateCore/Store/Service/Sheet` + 自定义回复模板（kind/名称/正文/占位符）+ 渲染预演（`{{author}}/{{topic}}/{{platform}}/{{account}}/{{channel}}`）+ 本地 5 版/200 全局历史、diff、确认恢复 + 接入回复台（只填不发） + 桥/快照 |
| ① 浏览器基础 | **B-15** 过滤订阅规则清洗预览与安全另存 | 承接 B-13/B-04、`FilterListCore`/`FilterListStore`/`FilterListHistory` | M–L | `FilterListCleanupCore/Service/Sheet` + ABP 行分类/统计（空白/注释/重复/不支持选项/修饰符/异常/元素隐藏）+ 清洗选项与样本上限 + 只读预览 + 新 `.txt` 原子另存（不覆盖源）+ 可选保存为新自定义本地列表（编译失败不丢定义）+ 桥/快照 |
| ② Agent 基础 | **A-15** 技能使用效果报告与本地导出 | 承接 `SkillUsageRecord`/`SkillStore`/`SkillHealth` | M | `SkillEffectReportCore/Service/Sheet` + 本地只读效果报告（observed samples/成功率/健康档/连续失败/最近使用/工具名 top）+ 样本不足诚实标注 + 不输出原始 triggers/会话正文 + `skill-effect-report/1` 导出包/manifest + 只读 verify + 桥/快照 |
| ③ 融合 | **F-15** DPP Studio 失败选择器候选推荐与只读 DOM 证据 | 承接 F-04/F-13/F-14、`DPPStudioPreviewService`/`DPPStudioValidationCore` | M | `DPPSelectorCandidateCore/Service` + 只读扫描页面稳定属性（`data-testid/id/name/aria-label/role/type`）+ 唯一性/可见性验证 + 确定性评分/上限 12 条 + Studio 候选列表/复制入口 + 绝不自动改协议/不读表单值 + 桥/快照 |
| ④ 自动化 | **W-16** 工作流配置版本历史与安全回滚 | 承接 W-12/W-15、`WorkflowStore`/`WorkflowEditCore`/`WorkflowWebhookCore` | M–L | `WorkflowConfigHistoryCore/Store/Service/Sheet` + 每工作流 5 版/200 全局配置快照（steps/inputs/host/startURL/offerOnVisit/profile/container/webhook 非密钥开关）+ 排除 webhook token/secretRef/previousSecret、运行记录与敏感输入值 + 捕获前移/哈希去重 + diff/确认恢复（保留当前密钥/运行态）+ 桥/快照 |
| ⑤ VideoPro | **V-16** 导出预设包迁移校验与冲突预览 | 承接 v0.8.89 导出预设、A-10/I-11 包模式 | M | `VideoExportPresetPackageCore/Service/Sheet` + `desire-video-export-presets/1` 目录包（presets.json + manifest.json + sha256）+ 字段白名单/上限 + 导出只新建不覆盖 + 导入只读预览冲突 `rename/skip/replace`（replace 确认、保留既有 id）+ 原子写 Store/失败保留旧库 + 只读 verify + 桥/快照 |
| ⑥ ImagePro | **I-15** 批量 EXIF 清理失败补跑与 v2 manifest | 承接 I-05 批量/EXIF、`ImageBatchEXIFCore/Service/Sheet` | M | `ImageBatchEXIFRetryCore/Service` + manifest v1/v2 兼容解码 + 记录 operation 快照/尝试历史（≤10 次）/失败码 + 只重试 `failures` 中仍存在的源，保留既有成功产物 + 新输出不覆盖源/旧输出 + `.bak` 与原子 manifest + UI Retry Failed/桥/快照 |
| ⑦ 办公能力 | **O-17** Office 全故事区修订/批注与 PPTX 现代线程批注安全清理 | 承接 O-15/O-16、`OfficeCleanupCore/Service` | M–L | 扩展 `OfficeCleanupCore/Service`：DOCX 清理覆盖 document/header/footer/footnote/endnote 全部故事区并在所有故事区执行简单修订 accept/reject；PPTX 新增显式 `removeModernComments` 清理 threaded 评论部件/rels/Content_Types/标记；保留复杂修订与未知结构 fail-closed、回读校验/原子新文件/源不变；桥/UI/快照 |
| ③ 先行已落地 | **API 调试面板 + VideoPro 独立全屏页** | 已提交 `b06524db…679b6237`、`8e59fd8d…f4af09f0` | 已完成 | Postman/Apifox 式 HTTP/SSE/WS/环境变量/Collections/History/cURL/AI + `desire://apidebug` 可拖动三栏；VideoPro `desire://videopro` 独立全屏页；随 v0.9.44 收口发版（§9） |

### 0.2 范围守卫与容量裁剪

- **必做**：八主题各一项（共 8 项，P-16 为 P0 旗舰）+ §9 两项先行已落地项随版；每项 Foundation-only Core 进 harness、独立定向 E2E、相关回归、三语/AX、桥端点/快照、文档与 CHANGELOG；共享文件按项拆 hunk 独立提交。
- **容量不足裁剪顺序（固定、不半交）**：`O-17 → I-15 → V-16 → W-16 → F-15 → A-15 → B-15 → P-16`。P-16 除非第 0 天核验失败，否则不裁；被裁条目整项顺延到候补池并在 §15 记录，不留下半截桥/半截 UI/半截导入/半截清理。
- **明确不做**：不改 `crates/`、PWA manifest、App Sandbox、同步域/19 域白名单、Agent 工具定义/工具名夹具/agent-eval；不做真实平台登录/发布/回复/模型自动生成；不删除/修改源文件、源工程、源文档、源订阅、源工作流、回复互动台账；不自动执行 DPP 动作或自动发送运营回复；不把模板/候选/报告/清理产物变成执行通道；不新增第二套队列/渲染/包格式。

### 0.3 已拍板/默认决策（未获回复按此执行）

- **D1（提交与范围）**：八主题八项 + 先行两项；每项一个独立 commit；共享文件（`AutomationServer.swift`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、docs）按项拆 hunk；不推送/不发版直到「发」。
- **D2（P-16）**：自定义回复模板保存在本地 `promotion.replyTemplates`（非同步、不进 tombstone）；名称 1–60 且大小写不敏感唯一，正文 1–4000 字符，最多 40 个自定义模板、最多 12 个占位符；占位符仅 `author/topic/platform/account/channel`（未知占位符保留原文并报告 `unknown-placeholder`，渲染值分别截断 80/120/20/60/40）；版本历史每模板 5 版、全局 200、正文 4KB 快照（修改/恢复前捕获，重复 hash 去重，删除模板清历史）；恢复需 `confirm:true`，先存 `before-restore`，保留模板 id/createdAt，失败回滚；仅填入 `PromotionReplySheet` 的草稿文本，绝不自动发送、不修改互动状态/审批/账号上下文。
- **D3（B-15）**：清洗 Core 将 ABP 行分类为 valid/comment/blank/duplicate/exception/unsupported-option/cosmetic/other；保留有效网络规则及支持选项，默认移除空白/注释/重复/不支持选项/元素隐藏（选项可逐项关闭）；输入 ≤5MB 且 ≤200,000 行，输出 ≤5MB/200,000 行，超限整份拒绝不静默截断；预览只读、零网络；apply 写新 `.txt` 文件（临时写→回读字节一致→原子移入；已有目标无 overwrite 拒绝，overwrite 先备份/失败回滚），源列表/历史/编译产物不变；保存为新自定义本地列表是显式二次操作（不替换原列表）。
- **D4（A-15）**：报告只从 `SkillStore.shared.usage` 的 `SkillUsageRecord` 派生；字段白名单为 name/count/observedSamples/successes/failures/successRate?/health/recentFailureStreak/lastUsedAt?/topTools≤8；绝不输出 triggers、原始用户文本、lastUsedConversationId、会话正文；样本 <5 标 `insufficient-samples` 且 successRate 为 nil；报告导出目录 `SkillEffectReport-<UTC>/{report.json,report.md,manifest.json}`（schema `skill-effect-report/1`、pack `...-pack/1`，≤1MB，不覆盖），只读 verify 校验文件/哈希/计数/禁止字段；不写回 usage/技能/配置。
- **D5（F-15）**：只读扫描当前 active tab 顶层 document（复用 DPP Studio 的页面就绪/禁用条件），只输出白名单稳定属性生成候选；禁止读取/输出 input/textarea/select 的 value、页面正文、URL 查询、Cookie、隐藏字段、密码字段、class 链/随机 hash；候选必须唯一命中可见元素（invalid/0/>1 均不推荐）；评分固定优先级 `data-testid > 稳定 id > name > aria-label > role+type`，最多 12 条；无稳定属性返回空+`no-stable-candidates`，绝不退化为 `nth-child` 猜测；只提供 UI 复制/填入草稿按钮需用户手动点，不自动修改 protocol/Store/安装/执行。
- **D6（W-16）**：配置快照白名单：`name/host/startURL/steps/offerOnVisit/profileID/containerID/inputs/webhook{enabled,signingEnabled,requireTimestamp}`；排除 `webhook.token/secretRef/previousSecretExpiresAt`、`createdAt/updatedAt`、运行 history/screenshot、录制中状态；每工作流 5 版/全局 200、单快照 ≤256KB（steps ≤200/inputs 约束复用 `WorkflowEditCore`，超限跳过捕获不阻塞保存）；变更前捕获（所有变更入口穷举测试覆盖），hash 去重；删除工作流清历史；恢复需 `confirm:true`，校验 `WorkflowEditCore.flow/timing/inputs` 与名称冲突 `name-conflict`，保留当前 id/createdAt 与 webhook token/secretRef（仍为 webhook 时；缺密钥 warning `webhook-secret-missing`，若预检失败则禁用 webhook + warning），先存 `before-restore`；持久化失败恢复内存/历史并返回 `restore-failed`；不改 run history。
- **D7（V-16）**：包目录 `VideoPresetPack-<UTC>/`（`presets.json` + `manifest.json`；schema `desire-video-export-presets/1`、manifest `...-pack/1`）；字段仅 `name/codec/height/frameRate/videoBitrateKbps/audioBitrateKbps`（导入时生成新 UUID；replace 保留 existing id/createdAt 由 Store 决定）；最多 100 条/名称 1–60 大小写不敏感唯一/包 ≤1MB；校验 enum/范围与 `VideoExportPreset.clamped()` 一致，非法整包拒绝；预览只读冲突策略 `rename|skip|replace`（rename 追加序号，replace 需 `confirmReplace:true`）；apply 全量校验→临时目录/Store 原子写→失败保留旧库；导出只新建不覆盖既有目录；verify 只读校验 manifest/字节/SHA/count/额外文件 warning；旧 `/video/edit exportpreset import` 保持兼容。
- **D8（I-15）**：`ImageBatchEXIFCore.Manifest` 扩展为 v2（`version=2`，旧 v1 解码兼容；新增可选 `operation: Job?`、`retryOfBatchID: UUID?`、`attempts: [Attempt]?`（≤10）、`failures[].code?`、`files[].retried?`）；`ImageBatchEXIFRetryCore/Service` 只读 manifest 并仅重试 `failures` 中源仍存在的项目（最多 200；源缺失记 `source-missing` 不删条），输出新唯一文件名（不覆盖既有成功产物/源），保留成功列表；v1 缺 operation 快照时明确 `missing-operation-snapshot`（UI 需重新填参数后才可重试或保留为只读审计）；每次重试追加 attempt 摘要、失败再次保留；写入先 `.bak` 再原子写（失败恢复旧 manifest）；源文件只读、不修改。
- **D9（O-17）**：扩展 `OfficeCleanupCore.Options` 增加 `removeModernComments: Bool = false`（默认 false 保持 O-15 默认拒绝语义；`removeComments:true && modernCommentCount>0 && !removeModernComments` 仍 `unsupported-modern-comments`）；DOCX 批注/修订清理扩展到 `word/document.xml`、`word/header*.xml`、`word/footer*.xml`、`word/footnotes.xml`、`word/endnotes.xml` 全故事区，覆盖 commentRange/Reference、comments/extended/ids/people 部件与相关 story rels/Content_Types；PPTX `removeModernComments:true` 时清理 `ppt/comments/modernComment*.xml` 部件、对应 rels、Content_Types 中相关 Override 与 p188 现代评论标记（按第 0 天样本验证，未知结构 fail-closed `unsupported-modern-comments`）；复杂/嵌套修订仍保留并计数 warning；PPTX 修订仍不支持；保留签名 warning `signature-invalidated`；输出仍为临时写→`unzip -t`/XML 回读/计数与未改部件字节校验→原子新文件，源只读；签名/源不变；既有 O-15 默认行为与端点向后兼容。
- **D10（验证与发版）**：每项实现时跑自身 harness/定向 E2E/相关回归；不每项跑 190/agent-eval（不触达会话循环/审批/WebView 容器/启动路径）；发版由用户说「发」后按 `VERSION-PLANNING.md` §5 走 release 分支/闸门/本地双架构签名。所有新桥端点 `ep(...)` 文档 + `docs/BRIDGE.md` + `tests/targeted.json` + 三语/AX/固定快照 fixture；不新增工具名。

### 0.4 开放问题（不阻塞按默认开工）

1. P-16 是否需要按渠道/平台限制模板可用范围（默认 `kind` 可选、`channel/platform` 作为标签不强制限制）；模板长度 4000 字符是否足够长回复；已删除互动是否保留模板（是，模板独立本地库）。
2. B-15 对未知 ABP 语法/修饰符默认丢弃是否激进（默认丢弃并计入 `unsupported` 样本；可在预览关闭 `dropUnsupported` 保留原文）；是否允许清洗后直接替换原自定义列表（默认不允许，只另存/新建，避免改变现网拦截行为）。
3. A-15 样本阈值是否沿用 `SkillHealth` 的 5 条（默认沿用并单列 `sampleThreshold`）；是否包含 lastUsedConversationId（默认只给 `lastUsedAt`，不输出会话 ID）。
4. F-15 候选是否允许同时跨 iframe 子框架（默认只顶层 document，与 F-04 Studio 预览一致；子框架留后续）；是否允许用户把候选一键写入草稿（默认需用户点击“Use”才写草稿且只写指定字段，不自动保存/安装）。
5. W-16 是否把工作流名称/站点作为配置快照（默认包含且恢复时名称冲突拒绝；webhook 开关恢复保留当前密钥）；是否对 200 步以上历史版本裁剪（超限跳过捕获，不截断）。
6. V-16 旧 raw JSON 导出是否在新版 UI 继续保留（默认保留“Legacy JSON”导出入口；新流程走包目录；导入仍接受旧 JSON 并进入冲突预览）；导入 id 是否保留（默认新 UUID，replace 保留 existing id）。
7. I-15 v2 manifest 是否把用户填写的 EXIF 字段保存在本地输出目录（默认保存以支持重试，不返回桥/日志/报告；bridge 只返回路径/计数/状态）；v1 缺 operation 时是否允许用户手动补参数重试（默认允许显式带 job 参数，不自动猜）。
8. O-17 PPTX 现代线程评论的标记清理以第 0 天样本为准（若某些 p188 关系/标记无法安全识别则整类 fail-closed，不产生不完整文件）；DOCX 全故事区修订是否含 comments.xml 内部修订（默认不处理 comments.xml 内修订，只处理故事区正文并计 skipped/warning）。

---

## 1. ⑧ 运营 P-16：运营回复模板库、变量预演与本地版本回滚（P0 旗舰，M–L）

### 1.1 用户场景

运营在回复台处理评论/提及/私信时，需要按平台、渠道、场景复用多套回复话术，并随账号/作者/主题微调，同时保留可恢复的历史版本，避免复制粘贴或误改；但回复仍必须由用户人工检查并在平台上自己发送。P-16 提供本地自定义回复模板库、变量预演、版本 diff 与恢复，减少运营重复输入且保留人工发送边界。

### 1.2 现状依据（2026-12-20 `main` `f4af09f0` 复核）

- **EXISTS**：`PromotionReplyDesk.template(for:)` 仅有 4 个按 `PromotionInteraction.Kind` 硬编码的本地化默认模板（`Features/Promotion/PromotionReplyDesk.swift:153-164`）。
- **EXISTS**：`PromotionReplySheet.swift:122-133` 的“Use Template”直接把默认模板覆盖进草稿 `TextEditor`，无模板选择、无自定义库、无变量预演、无版本历史。
- **EXISTS**：`PromotionReplyHelper.prepare` 打开账号隔离页、只 fill 不点发送、await 后复核账号/同源（`PromotionReplyHelper.swift:24-130`）；`PromotionInteraction` 有 `reply`/`replyEvidence` 等可选字段（`PromotionInteraction.swift:36-52`）。
- **MISSING**：无 `ReplyTemplate`/模板 Store/模板版本历史/渲染预演/模板桥端点；`PromotionReplyDesk` 是纯逻辑无持久化，`PromotionStore` 只存互动与帖子运营数据。**结论：新增模板库+版本模块，不改回复发送/审批/账号上下文链。**

### 1.3 设计契约

**类型与文件（`Features/Promotion/`）**

- `PromotionReplyTemplateCore.swift`（Foundation-only，进 harness）：
  - `Template { id: UUID, name: String, kind: PromotionInteraction.Kind? (nil=通用), channel: String? (≤40, 标签), body: String, createdAt: Date, updatedAt: Date }`（Codable，所有新字段 Optional + decodeIfPresent；id/name/body/createdAt/updatedAt 必填解码缺省空/epoch 容错）。
  - `Placeholder { raw, name, known, value? }`；`kinds` 白名单 `author/topic/platform/account/channel`；`KnownContext{author,topic,platform,account,channel}`。
  - `validateTemplate(name:body:kind:channel:) -> Result<TemplateInput, Failure>`：名称 trim 后 1–60、正文 trim 后 1–4000 字符、最多 12 个占位符、channel 1–40 或 nil；拒绝控制字符/空名；不改正文内容。
  - `render(body:context) -> RenderResult { text, placeholders:[Placeholder], unknown:[String], truncated:[String], missing:[String] }`：将 `{{name}}`（允许大小写精确匹配）替换为对应截断值（author 80/topic 120/platform 20/account 60/channel 40，超长以 `…` 截断并标记）；未知占位符保留原文，加入 unknown/missing；不做 HTML/脚本解释。
  - `historyVersion(template:reason:now:)`、`pruneHistory(entries:maxPerTemplate:5,maxTotal:200)`、`diff(current:previous:)`（字段 changed: name/body/kind/channel/bodyCharDelta/placeholderAdded/Removed，正文预览 ≤160 字符不写入历史/日志）；`contentHash` 用 SHA-256（CryptoKit）对 canonical JSON 编码 name/kind/channel/body；重复 hash 跳过。
  - `Failure`: `invalid-input/name-conflict/template-not-found/template-limit/body-too-large/placeholder-too-many/history-empty/history-not-found/confirm-required/restore-failed/write-failed`，`message` 不包含模板正文/渲染结果。
- `PromotionReplyTemplateStore.swift`（`@MainActor final class ...: ObservableObject`）：
  - 持久化 `promotion.replyTemplates`（自定义模板数组，≤40）与 `promotion.replyTemplateHistory`（版本条目数组，≤200）；JSON Data 写 `AppPrefs.defaults`；损坏数据回退空/保留 `loadWarning = "corrupt-templates"`，不静默覆盖旧字节（先读取失败不写回，直到用户显式保存/恢复）；所有变更原子更新 `@Published` + 写入，失败回滚内存。模板名称大小写不敏感唯一（`name-conflict`）。
  - 方法：`saveTemplate(id:?, name:body:kind:channel:)`、`deleteTemplate(id:)`（删模板清其历史）、`history(for:)`、`restoreVersion(templateID:versionID:confirm:)`、`clearHistory(templateID:)`、`render(templateID:context: or body:context:)`；变更前先捕获旧版（reason `.edit`/`.restore`，`before-restore` 先存），成功后更新；恢复仅允许 `confirm:true`，保留 id/createdAt，失败完整回滚；没有新增同步域/后端字段。
- `PromotionReplyTemplateService.swift`（`@MainActor enum`）：从 `PromotionStore`/`PromotionInteraction` 提取安全上下文（author、topic 截断、platform、account handle、channel 可选；不读取账号 Cookie/密钥）、输出 bridge JSON（模板/版本/渲染均不含原始互动正文以外的额外内容；只返回 caller 传入的 context 字段值截断）；供 UI/桥共用。
- 桥（`AutomationServer+PromotionReplyTemplates.swift`，`AutomationServer.swift` 路由/ep）：`GET /promotion/reply-templates`（列表，不含正文全文? 列表返回 id/name/kind/channel/bodyBytes/updatedAt/versionCount；`GET /promotion/reply-templates/detail?id=` 返回 body+versions 摘要；`POST /promotion/reply-templates/save {id?,name,body,kind?,channel?}`；`POST /promotion/reply-templates/delete {id,confirm?}`; `POST /promotion/reply-templates/render {id?,body?,context:{...}}` 只读预演；`GET /promotion/reply-templates/history?id=`；`POST /promotion/reply-templates/restore {id,versionID,confirm:true}`；`POST /promotion/reply-templates/clear-history {id,confirm:true}`。不返回任何平台 Cookie/密钥/原始评测文本；错误统一 `{ok:false, code, error:"Error: <code>"}`。
- UI（`PromotionReplyTemplateSheet.swift`）：
  - `PromotionReplySheet` 的“Use Template”改为 `Menu`：顶部内置默认模板（只读，现有 4 个）、分隔线、自定义模板列表、底部“Manage Templates…”；选择自定义模板先打开预演区（显示渲染后的草稿与未替换占位符警告），点“Use in Reply”才把渲染文本替换到回复 `TextEditor`；已有草稿非空时按钮为“Replace Draft”，取消不改变草稿。
  - `PromotionReplyTemplateSheet`：左侧模板列表（搜索/按 kind 标签）、右侧编辑器（名称/类型/渠道/正文 TextEditor/占位符提示/渲染预览输入作者/主题等）与“History”子面板（版本时间/原因/diff/确认恢复）；AX IDs `ops.replyTemplates.*`；`PromotionReplyFixtureView` 离屏 fixture（新增快照名 `promotionreplytemplates`）。
  - 模板仅进入回复草稿；`Mark Replied`/`Prepare Reply` 仍由用户点击；不调用 `PromotionReplyHelper` 之外任何发送逻辑；不改现有回复证据/埋点。

### 1.4 状态机、真值表与错误码

| 操作 | 前置 | 结果 | 副作用 |
|---|---|---|---|
| save 新建 | 名称合法唯一/数量<40/正文≤4000 | `.success(template)` | 写 templates；初始无历史（或无旧版） |
| save 更新 | id 存在/名称唯一/校验过 | 更新 + 捕获旧版（若 hash 变）+ 返回新模板 | 历史 ≤5/模板/200 全局；hash 相同不新增版本 |
| save 超限/重名 | 任意失败 | `template-limit/body-too-large/name-conflict/invalid-input` | 零写（内存/盘不变） |
| delete | id 存在 + confirm?（默认 UI 确认） | 删除模板 | 删除该模板版本历史；其他模板历史保持 |
| render | 模板或正文 + context | 渲染 text/unknown/missing/truncated | 只读，不改模板/互动/回复草稿 |
| restore | 版本存在 + confirm=true | 当前先捕获 `before-restore`，再恢复版本字段 | 保留 id/createdAt；失败回滚；版本不足/损坏失败不改当前 |
| corrupt | 启动加载坏 JSON | 空/保留旧字节 + `loadWarning` | 主互动/回复台不崩；需用户显式保存覆盖 |

- **真值表**（名称/正文/占位符）：空白名→`invalid-input`；60 字符名通过/61 拒；正文 4000 通过/4001 `body-too-large`；占位符 `{{author}}` 已知替换；`{{unknown}}` 保留且列 unknown；13 个占位符 `placeholder-too-many`；模板数量 40 可存/41 `template-limit`；历史第 6 版 prune 最旧；全局 201 prune 最旧；`confirm:false` restore `confirm-required`。
- **错误码字典**：`invalid-input`、`name-conflict`、`template-not-found`、`template-limit`、`body-too-large`、`placeholder-too-many`、`history-empty`、`history-not-found`、`confirm-required`、`restore-failed`、`write-failed`。

### 1.5 UI 线框（文字）

```
PromotionReplySheet:
[Context: thread-bound · source ...] [Author ...]
[Use Template ▾]  [Ask Agent to Draft]
  ├ Built-in: Mention / DM / Comment / Review
  ├ Custom: “Apology – delay” (comment) … [Manage Templates…]
  └ preview 区（选中后）：[rendered reply text] [warnings unknown/missing] [Use in Reply / Replace Draft] [Cancel]
[Reply TextEditor]
[Prepare Reply] [Mark Replied] [Ignore]

PromotionReplyTemplateSheet (sheet 720×560):
Left: Templates(40) + search + [+ New]
Right: Name | Kind (Any/Mention/DM/Comment/Review) | Channel
       Body TextEditor (4000) + placeholder chips
       Preview: Author/Topic/Platform/Account/Channel fields → rendered text + unknown/truncated badges
       Footer: [Save] [Delete] [History]
History popover/sheet: 5 versions (reason/time/hash) → diff → [Restore… confirm]
```

### 1.6 性能与安全预算

- 模板 ≤40、单正文 ≤4000 字符、历史 ≤200、渲染只做单次占位符扫描 O(200)；保存/恢复主线程 JSON ≤~1MB；不联网、不调用模型、不写同步域。
- 安全：模板正文与渲染内容不写日志/不返回未请求全文；不读取或返回账号 Cookie、密钥、审批票据；未知占位符不静默清空；渲染只产生纯文本插入草稿，不触发自动发送/Mark Replied；恢复前校验当前版本完整，失败零改；`AppPrefs.defaults` 隔离域，旧坏数据不覆盖。

### 1.7 实现拆解与验收矩阵

- 拆解：Core（模板校验/占位符/渲染/历史/diff）→ Store（加载/持久化/捕获/恢复/损坏回退）→ Service（互动上下文/桥 JSON）→ UI Sheet/ReplySheet 接入 → bridge 端点/ep → fixture/本地化/AX → 单测与 E2E。
- **验收**：harness ≥25 断言（校验真值/占位符截断/未知/历史 prune/去重/diff/恢复/坏 JSON）；定向 E2E `promotion-reply-templates` ≥18（列表/保存/重名/编辑捕获/历史/diff/恢复 confirm/删除清历史/渲染预演/损坏回退/回复草稿不变与不发送）；相关回归 `promotion-interaction-evidence`、`promotion-platform-editors`、`promotion-agent`（若脚本可见）等按 targeted 实跑；快照 `promotionreplytemplates` PNG；桥端点路由检查；三语/AX 检查；不动 `toolDefs`/`agent-eval`。

### 1.8 风险与回退

- 误把模板渲染当作发送：只在 `ReplySheet` 内存替换草稿，所有提交仍走既有 Prepare/Mark Replied；E2E 断言无平台动作/无互动状态改变。
- 模板/历史损坏：启动回退空 + warning，不写回损坏数据；恢复失败回滚内存/盘。
- 同名/旧 JSON：decodeIfPresent 兼容旧结构，缺 id/日期稳定生成；名称冲突拒绝不自动改名；删除模板清历史避免复活。
- 性能：限制字符/数量，JSON 写只在保存/恢复时；不轮询。
- 依赖：复用 `PromotionInteraction`/`PromotionStore`/`PromotionReplySheet`；不改变回复证据/审批/账号隔离。

### 1.9 第 0 天 Go/No-Go

- 核对 `PromotionReplySheet` 的模板按钮/草稿/Prepare/Mark Replied 路径，确认仅替换 `text` 不会改变审批/发送；核对 `PromotionInteraction.Kind` 枚举与实例序列化；确认 `AppPrefs.defaults` 本地键写入及 corruption 处理可用。Go 条件：Core 真值 + 本地预演夹具 + ReplySheet 不改发链；不满足则先补最小绑定再开工，不能只做静态列表冒充模板库。

---

## 2. ① 浏览器 B-15：过滤订阅规则清洗预览与安全另存（M–L）

### 2.1 用户场景

用户导入第三方/自写 ABP 订阅后，列表里常有重复规则、空白、注释、失效修饰符、元素隐藏/未知选项；直接删改源文件危险且难看出哪些规则会被丢弃。B-15 提供只读清洗预览、逐类统计与安全另存新 `.txt`（或另存为新自定义本地列表），不改原订阅、历史与现网规则。

### 2.2 现状依据（2026-12-20 `main` `f4af09f0` 复核）

- **EXISTS**：`FilterListCore.swift:9-22` 仅做名称/URL/本地文件大小/编码/HTML 校验；`FilterListStore.swift:266-348` 添加/导入自定义 URL/本地列表并编译；`FilterListStore.swift:596-655` 获取/编译；`FilterListStore.swift:722-782` 编译失败时的二分 sanitize；`FilterListHistoryCore/Service/Sheet` 保存更新/回滚原始 raw（B-13）；`FilterListManifestCore` 做清单迁移。
- **EXISTS**：`PrivacySettingsSection.swift:660-935` 的 `FilterListsSection` 有启停/更新/历史/Import/Export UI；无清洗入口。
- **MISSING**：无 ABP 行分类、清洗报告、选项规范化、只读 preview、新 `.txt` 输出、清洗结果另存本地自定义列表的 Core/Service/UI/桥；未发现 `FilterListCleanup` 类型或 `cleanup` 路由（grep 全仓）。**结论：新增 Read-only analyzer + export，复用现有 compile/import，不改变上游列表。**

### 2.3 设计契约

- `FilterListCleanupCore.swift`（Foundation-only）：
  - `Options { removeComments=true, removeBlank=true, removeDuplicates=true, dropUnsupported=true, dropCosmetic=true, normalizeWhitespace=true }`；`LineKind: valid|comment|blank|exception|cosmetic|unsupportedOption|unknown`。
  - 行解析：LF/CRLF/CR 归一；trim；`!`/`[Adblock Plus ...]`/`#` 注释（按 ABP 约定）；空行；异常 `@@`；元素隐藏 `##`/`#@#`/`#?#` 等（默认 dropCosmetic）；网络规则解析 `||domain^$options`/`/regex/`/通配符；选项白名单从 `ABPRuleConverter` 支持集合在第 0 天实测后固定（不支持/未知→`unsupportedOption`）；重复键=trim 后完整行大小写敏感（保留首次出现，记录 duplicateOf 行号）；`clean(raw) -> Result<Report, Failure>`；`Report { stats{inputLines,kept,comments,blank,duplicates,unsupported,customCosmetic,unknown}, cleanedText, samples[{line,reason}]≤100, warnings }`；输出超 200k 行/5MB 整份 `output-too-large`，输入超限 `input-too-large`，空输入 `empty-input`，无有效规则 `no-rules-kept`（warning 或 failure? 保留 `no-rules-kept` 失败避免写空列表）。
  - `Failure: invalid-input/input-too-large/output-too-large/empty-input/no-rules-kept/unsupported-encoding/write-failed/output-exists/verification-failed/compile-failed`；错误 message 不包含规则外用户数据。
- `FilterListCleanupService.swift`（`@MainActor`）：
  - `preview(source: listID? or file path/raw data) -> Report`：仅读源（自定义列表存储 raw、或用户选择的本地文件，不网络抓取远端 URL 内容以免隐式请求；内置列表若已有缓存 raw 可读但默认只读预览不写）；内存 plan 10 分钟，绑定源标识/内容 hash/options（预览后源变更→`stale-preview`）。
  - `apply(planID/options/...)`：生成新输出路径（默认 `~/Downloads/<原名>-cleaned.txt` 或用户选择），输出临时文件→字节回读一致/行数校验→原子 rename；目标存在没有 `overwrite:true` → `output-exists`；overwrite 先 `.bak`/备份失败恢复；不覆盖源；可选 `saveAsCustomList{name}`：调用现有 `FilterListStore.importCustomList` 创**新**自定义本地列表（名称唯一自动加序号或用户指定；编译失败保留定义并返回 compile 警告；不启用/不替换原列表；不改原历史）。编译验证仅对新输出可选择做一次；不修改原列表 `raw`/history/compile cache。
  - 桥端点：`POST /filters/cleanup/preview` `{id?:string, text?:string, path?:string, options?}`（三选一；path 只允许本地普通文件/大小/编码检查；禁止远程 URL/credentials）；`POST /filters/cleanup/apply` `{planID, outputPath?, overwrite?, saveAsCustomList?:{name?}}`；`POST /filters/cleanup/clear-plan` optional；响应不含全部 raw 仅 stats/cleanedText（cleanedText maybe returned? For preview UI needs display cleaned text; bridge returns cleanedText up to 5MB maybe okay; exclude source secrets? filter rules are public-ish; allow）；状态 `stale-preview`/`plan-not-found`。
- UI `FilterListCleanupSheet.swift` + `FilterListCleanupFixtureView.swift`：
  - 入口：`FilterListsSection` 每个自定义/可读列表行 action menu 加 “Clean Up Rules…”（AX `filters.cleanup.<id>`）；Sheet 顶部源名/行数/大小，选项 checkbox（保留注释/保留元素隐藏等），预览统计卡片（kept/duplicate/comment/blank/unsupported/cosmetic/unknown），`Dropped samples` 列表（行号/原因/预览≤100，truncate提示），清洗后前 N 行只读预览（N=120，可展开），按钮 `[Save As New File…]`、`[Save as Local List…]`（确认新名称）、`[Cancel]`；粘贴/本地文件来源入口也复用 sheet（可后续）。快照 `filterlistcleanup`。
  - 三语/AX ids `filters.cleanup.*`; sheet 可取消不写。
- 复用既有 `FilterListStore.importCustomList` / `FilterListHistory` 不改既有契约；不做远程抓取/不修改内置列表。

### 2.4 状态机、真值表与错误码

| 阶段 | 输入 | 产出 | 失败/边界 |
|---|---|---|---|
| preview | raw ≤5MB/≤200k lines | report/plan(10分钟) | input-too-large/empty-input/unsupported-encoding；不联网 |
| apply file | plan/options + output | 新 cleaned `.txt` | output-exists（无 overwrite）；overwrite `.bak` 恢复；临时写校验失败清理 |
| apply local list | plan + name | 新自定义本地列表（新建/编译） | compile-failed 保留定义；不覆盖原列表/不改历史 |
| stale | 源/列表 raw hash 变或过期 | stale-preview | 不写任何输出 |

- 真值：注释行→comment dropped；空白→blank；`||a.com^$third-party,script`→valid kept；未知 `$foo`→unsupportedOption（drop 默认/选项关闭则保留原行）；`example.com##.ad`→cosmetic；`@@||a.com^`→exception kept（保序）；重复行第二次 dropped duplicate；清理后 0 条→`no-rules-kept`；输出多一行/一字节不符→`verification-failed`。
- 错误码：`invalid-input/input-too-large/output-too-large/empty-input/unsupported-encoding/no-rules-kept/plan-not-found/stale-preview/output-exists/write-failed/verification-failed/compile-failed/confirm-required`（saveAsLocalList 需显式 confirm? UI explicit 按钮即 confirm；桥要求 `confirm:true` 对写盘/新建）。

### 2.5 UI 线框

```
FilterListCleanupSheet (620×620)
Header: [icon] Clean Up · EasyList China custom    1,204 lines · 112 KB
Options: [x] Remove comments [x] Remove blank [x] Remove duplicates
         [x] Drop unsupported options [x] Drop element-hiding rules [x] Normalize whitespace
Stats: Kept 812 | Duplicate 96 | Comments 180 | Blank 70 | Unsupported 31 | Cosmetic 15 | Unknown 0
Dropped samples (first 100): line 42 duplicate · line 88 unsupported-option `$foo` ...
Cleaned preview: `||ads.example.com^` … [View all]
[Save As New File…] [Save as Local List…] [Cancel]
```

### 2.6 性能与安全预算

- 5MB/200k 行，单遍 O(n) 行扫描，内存 ≤2× 输入；预览 10 分钟 plan 只存必要 hash/counts/cleanedText（≤5MB）；不自动下载远端；写盘走临时文件+回读+原子；输出不覆盖源；源 raw/mtime hash 前后校验；所有路径/符号链接/目录越界守卫；不读取/返回其他用户文件；不记录规则正文到日志（仅计数/原因）。

### 2.7 实现拆解与验收矩阵

- Core/Service/Sheet/FixtureView + bridge/ep + `PrivacySettingsSection` entry + 本地化/AX；`tests/targeted.json` 登记 `filter-list-cleanup`；`tests/run.sh` SOURCES 加 Core。
- **验收**：harness ≥22（分类/选项白名单/重复/顺序/超限/stale/plan）；E2E `filter-list-cleanup` ≥18（写入本地 raw/预览零写/统计真值/另存新文件字节/已有输出拒绝+覆盖恢复/保存新自定义列表不改原列表编译失败保留/源不变/坏输入/桥端点）；回归 `filter-list-history`、`filter-lists-custom`、`filter-list-manifest`；快照 `filterlistcleanup` PNG。第 0 天用 `ABPRuleConverter` 验证选项支持集并编译清理结果。

### 2.8 风险与回退

- 规则被过度裁剪：默认只预览，apply 仅新文件/新列表；`high-drop-ratio` warning；用户可关闭 drop 选项；未知规则默认丢弃但不删除源。
- 正则灾难/性能：ABP 行按固定简单扫描、限制输入大小/时间预算（单行 ≤8KB）；正则模式不编译执行（只分类保留），无需回溯。
- 写失败/目标冲突：临时+rename/backup 回滚；源只读；新自定义列表编译失败保留定义；不改变内置列表/过滤历史。
- 依赖：`FilterListCore`/`FilterListStore.importCustomList`/`FilterListHistory`；不改 `FilterListStore` 上游抓取与 B-13 回滚。

### 2.9 第 0 天 Go/No-Go

- 核对 `ABPRuleConverter` 支持的选项/语法与 `FilterListStore` 本地 raw 存储路径；用真实 ABP 片段（注释/元素隐藏/异常/未知选项）构造预期报告；验证 `importCustomList` 不替换原列表、compile 失败仍留定义。Go：Core 真值通过 + `FilterListCleanupSheet` 入口可接入 `FilterListsSection`；若无法稳定获得本地 raw（全部缓存编译后无原文）则先补“保存导入原文”最小接线，不能做假预览。

---

## 3. ② Agent A-15：技能使用效果报告与本地导出（M）

### 3.1 用户场景

用户与 Agent 使用多个技能，但技能卡片只显示简化成功率/失败连败；需要一份按技能汇总的诚实效果报告（样本数、最近行为、健康档、常用工具），能本地导出给用户/团队复核，方便识别样本不足、连续失败或冗余技能；不能泄漏原始提问/触发样本/会话正文。

### 3.2 现状依据（2026-12-20 `main` `f4af09f0` 复核）

- **EXISTS**：`SkillUsage.swift:8-36` `SkillUsageRecord` 已有 count/lastUsedAt/lastUsedConversationId/triggers/toolNames/outcomes(≤20)/successRate；`SkillStore.swift:79-116` 加载/保存与 `recordUsage`/`recordOutcome`；`AgentSkillsView.swift:532-570` 卡片底行按 `SkillHealth.assess` 显示"Used N times/success rate/insufficient samples/failing streak"。
- **EXISTS**：`SkillCandidateCore.swift:78-80` 的 `SkillHealth` 语义（<5 样本不足、连败提示）；`SkillHistoryCore/Sheet`（版本历史）、`SkillContractCore`、`SkillImportPreview` 均已有。
- **MISSING**：无跨技能汇总报告 Core/Service/UI/导出包/桥端点；`SkillUsageRecord.triggers` 是原始用户文本、`lastUsedConversationId` 是会话 ID，当前无白名单报告；grep `SkillEffectReport` 为空。**结论：新增只读报告/导出，复用 usage/SkillHealth，不重做记录链。**

### 3.3 设计契约

- `SkillEffectReportCore.swift`（Foundation-only，import Foundation + CryptoKit）：
  - `Entry { name, count, observedSamples, successes, failures, successRate: Double?, health: String(unused|insufficient-samples|healthy|failing-streak), recentFailureStreak: Int, lastUsedAt: Date?, topTools: [{name,count}] (≤8), sampleWindow: observedSamples }`；输入 `[String: SkillUsageRecord]` + `now`；**明确不读取/不输出** `triggers`、原始用户文本、`lastUsedConversationId`、正文/工具参数/结果；`successRate` 仅 `outcomes.count >= 5` 时返回，否则 nil（不显示 0%）。
  - 汇总 `Report { schema:"skill-effect-report/1", generatedAt, sampleThreshold:5, windowSize:20, entries:[Entry], summary{totalSkills,withSamples,insufficientSamples,failing,healthy,unused} }`；排序固定：failing-streak → healthy(rate升序?) → insufficient-samples → unused，其次 count desc/name asc；未知旧记录缺字段容错（outcomes 空/count 0/触发未记录不影响）。
  - `markdown(report)` 生成可读表格（≤256KB，字段脱敏；不含原文本）；`manifest(reportJSON,markdown)` 输出 `SkillEffectReport-<UTC>/{report.json,report.md,manifest.json}`（manifest 记录 bytes/sha256/file 列表/entryCount/schema/packSchema `skill-effect-report-pack/1`；无原文本）。
  - `verify(files)` 只读校验三文件存在/大小/hash/schema/计数/forbidden fields（如 triggers/lastUsedConversationId/content/message）；额外文件 `extra-files` warning。
  - `Failure: invalid-input/export-empty? (empty still valid report? export allowed with zero entries? define export-empty invalid? maybe allow empty? Better `no-usage` if no skills? For report generated from store could have skills with 0 usage; report includes unused; if no skills at all `no-skills`; allow export with zero skills? choose `no-skills` failure for cleaner) /output-exists/write-failed/verify-failed/invalid-manifest/unsupported-schema/missing-file/bytes-mismatch/sha-mismatch/count-mismatch/forbidden-field/invalid-json`。
- `SkillEffectReportService.swift`（`@MainActor`）：读取 `SkillStore.shared` 技能名集合 + `usage`（只读快照；不调用 `backfill*` 产生写入）；`preview()` 返回报告 JSON/Markdown；`export(directory, overwrite:false)` 在目标目录下新建 `SkillEffectReport-<UTC>/`（临时写→逐文件回读→校验→原子 rename；不覆盖已有目录；输出守卫拒绝 symlink/越界/已有普通文件/缺父目录；失败清理）；`verify(path)` 只读；不写 usage/技能/配置，不联网/不调用模型。
- 桥：`GET /skills/effect-report`（只读预览 JSON）；`POST /skills/effect-report/export {directory,overwrite?:bool}`；`POST /skills/effect-report/verify {path}`；ep 文档 + `docs/BRIDGE.md`；返回摘要不含原 triggers/会话 ID。
- UI：`SkillEffectReportSheet.swift` 从 `AgentSkillsView` 顶部 "Effect Report…"（AX `skills.effectReport.open`）打开：表格/卡片列表（health 色标/name/count/samples/rate/recent failures/last used/top tools），顶部 sampleThreshold/`local only` 说明，底部 Export Report…（目录选择）/Verify…；空样本显示"insufficient samples"，不显示 0%；错误 banner；`skill-effect-report` 快照 fixture；三语/AX ids。
- 复用 `SkillHealth` 阈值（Day 0 确认是否可调用，否则在 Core 复制常量并加单测对齐）；不新增 Agent 工具名/技能文件改动。

### 3.4 状态机、真值表与错误码

| 触发 | 条件 | 结果 | 副作用 |
|---|---|---|---|
| preview | 至少 1 个技能/usage | report JSON/MD | 只读 |
| outcome 空/少于5 | count>0, samples<5 | health=insufficient-samples, rate=nil | 不伪造0% |
| 连续失败（末 N≥3 且近期失败） | 按 SkillHealth 口径 | health=failing-streak, recentFailureStreak | — |
| export | directory 合法/新目录 | 三文件包 + manifest | 原子写；不覆盖；失败清理 |
| verify | 三文件齐/字节/hash/schema/count | ok + 无 issue | 只读，不改包 |
| 坏包/缺文件/替换/非法内部字段 | — | 对应失败码 | 不写、不修复 |

- 真值表：0 outcomes→rate nil；4 outcomes 全成功→insufficient + rate nil；5 outcomes 3 成功→healthy 0.6；末尾 3 败→failing-streak；topTools 9 项截 8 按 count desc/name asc；`triggers`/`lastUsedConversationId`/自由文本不出现在 JSON/MD/manifest/bridge/snapshot。
- 错误码：`no-skills/invalid-input/output-exists/write-failed/verify-failed/invalid-manifest/unsupported-schema/missing-file/bytes-mismatch/sha-mismatch/count-mismatch/forbidden-field/invalid-json`。

### 3.5 UI 线框

```
Skill Effect Report (760×560)
Header: Skill Effect Report · local usage only · sample threshold 5 · generated ...
Summary chips: Healthy 3 · Failing 1 · Insufficient 2 · Unused 4
Table/list:
  [red] reply-writer   used 12 · 5/20? sample 20 · 75% · streak 3 · tools: readPage, writeText
  [gray] summarize   used 3 · insufficient samples · tools: ...
  [green] ...        used 10 · 80% · ...
Footer: [Export Report…] [Verify Pack…] [Close]   error banner
```
（表格列随宽度收缩，不显示任何原始 triggers 文本。）

### 3.6 性能与安全预算

- usage 记录 ≤技能数（实际数百）×20 outcomes，Core O(n log n)；报告 JSON/MD ≤1MB；导出临时写/读回 ≤1MB；无网络/无模型；不写回 `SkillStore`。
- 隐私白名单：Entry 不包含 triggers/原始用户文本/conversation ID；`lastUsedAt` 仅时间；topTools 只工具名字符串+次数（工具名非用户内容；若工具名未知按原字符串截断 64）；forbidden fields 在 verify 中拒绝；日志只记计数/错误码不记技能正文。

### 3.7 实现拆解与验收矩阵

- Core/Service/Sheet/Fixture + AgentSkillsView entry + bridge/ep + docs/本地化/AX；targeted `skill-effect-report`；harness SOURCES 加 Core。
- **验收**：harness ≥15（阈值真值/排序/topTools 截断/空/连败/禁止字段/verify 篡改/缺文件/count mismatch）；E2E `skill-effect-report` ≥15（用隔离实例创建/使用技能或已有技能 fixture→预览/summary/导出三文件/verify/篡改/缺文件/额外文件 warning/坏数据/无模型无网络）；回归 `skill-history`、`skill-contract`、`skill-import-preflight`、`skill-tree-history`（按 targeted 实跑）；快照 `skilleffectreport` PNG。
- 第 0 天核对 `SkillHealth` 阈值/可复用性与 usage 字段，确认桥只有本地读写不触发网络；若样本种子无法通过现有桥产生，使用本地 usage 夹具/读取接口，不新增工具名。

### 3.8 风险与回退

- 误报成功率：样本 <5 不显示 rate，排序把 failing/insufficient 区分；报告带 generatedAt/windowSize/threshold；不修改 usage 数据。
- 泄漏原文本：Core 手动白名单构造输出（不直接 encode `SkillUsageRecord`），verify forbidden fields；E2E sentinel trigger/config/conversation ID 断言不出现。
- 导出覆盖/半写：只新建目录 + 临时写/回读/rename；失败清理；verify 不改包。
- 依赖：`SkillStore`/`SkillUsageRecord`/`SkillHealth`；无同步/工具改动。

### 3.9 第 0 天 Go/No-Go

- 确认 `SkillHealth.assess` 可直接复用或明确阈值；读取 `SkillUsageRecord` 的 `outcomes` 上限/空值；构造 5/4 样本与连败样例，输出报告 JSON 不含 triggers/lastUsedConversationId。Go：夹具与隐私断言通过；不能稳定读取 usage 则先补只读快照入口，不伪造报告。

---

## 4. ③ 融合 F-15：DPP Studio 失败选择器候选推荐与只读 DOM 证据（M）

### 4.1 用户场景

在 DPP Studio 验证/预览时，某个必需选择器缺失、命中多个或失效，用户不知道当前页面上哪个稳定属性可作为新选择器；靠手动查看 DOM/猜 `nth-child` 容易破版或误读用户输入。F-15 在当前页面只读提取稳定属性，给出少量、唯一、可见、可解释的候选选择器供用户复制回草稿，绝不自动修改协议/执行动作/读表单值。

### 4.2 现状依据（2026-12-20 `main` `f4af09f0` 复核）

- **EXISTS**：`DPPStudioPreviewService.swift:92-160` 只读预览：给定 selector 列表，在页面查询 count/visibleCount/rect/error；脚本 `previewScript`（:167-230）不写 DOM/不派发事件/不滚动（highlight 仅临时描边）；`DPPStudioValidationCore.swift:479-530` `TargetResult` 状态 `missing/ambiguous/invalid/hidden/visible`；`DPPStudioSheet.swift:386` 有 selector 输入、:423/:467 有只读 `captureScript`（页面元素选择辅助）；`DPPStudioRepairCore`（F-14）只修 name/hosts/pathPrefixes，不生成选择器候选。
- **MISSING**：无稳定属性候选提取/评分 Core，无 `selector-candidates` 服务/桥/UI 建议区；grep `SelectorCandidate` 为空。**结论：新增只读候选提取，不改 validation/repair/trial/execution/receipt 链。**

### 4.3 设计契约

- `DPPSelectorCandidateCore.swift`（Foundation-only）：
  - 输入 `ElementDescriptor { tag:String, attrs:[String:String] (白名单值), visible:Bool, valueEmpty:Bool (bool only), tagOrder:Int }`；允许属性白名单 `data-testid`, `id`, `name`, `aria-label`, `role`, `type`；禁止属性 `value`, `placeholder?`（可选? exclude placeholder maybe could contain user prompt? exclude `placeholder` to avoid user data? Placeholder can be static or user text; keep excluded for privacy? Actually aria-label could contain sensitive? It's label not value; exclude text/href/class/title/alt/src). Use only `data-testid/id/name/aria-label/role/type`.
  - `generate(descriptors:) -> [Suggestion]`：生成候选：优先 `data-testid`（值匹配安全正则 `[A-Za-z0-9_.:-]{1,80}`）、`#id`（安全 id 且非纯数字/长度≤64/非随机长 hex? define stable pattern `[A-Za-z][A-Za-z0-9_-]{0,63}` reject contains >16 hex-ish? keep simple pattern + threshold；score lower if UUID/long digits? state stability check: reject id with ≥16 chars all hex/digits or contains `:`? define day-0; stable id is safe), `[name="..."]`, `[aria-label="..."]` (≤80, no newline/control; escape quotes/backslashes), `role+type` only when tag input/button? use `tag[type="..."]` maybe `button[type="submit"]` (tag+type only if unique; score 40). Only candidates whose selector matches exactly one visible element among descriptors (`unique == 1`), dedupe selectors; max 12 sorted by score desc then selector asc; `reasons` e.g. `stable-attribute:data-testid`, `unique-visible`, `visible`; never return unsupported/unsafe/synthetic nth-child；`no-stable-candidates` when none.
  - `escapeCSSString(value)` quotes/backslash; reject `]`? quoted CSS supports; keep escape.
  - `Failure: invalid-input/no-page/no-candidates? (no-candidates is normal empty result, with reason)`; bridge returns `{ok:true, candidates:[...], scanned, truncated, reason?}`.
- `DPPSelectorCandidateService.swift`（`@MainActor`）：与 `DPPStudioPreviewService` 相同前置（active tab + live webView + ready；no-tab/unsupported/loading 返回 preview error 码）；注入只读 JS 扫描 `document.querySelectorAll('[data-testid],[id],[name],[aria-label],[role],button,input,select,textarea,a')` 上限 2000 元素（截断 `truncated:true`），只收集白名单属性值、可见性、tag，不返回文本/input value/表单值/href/query/cookie；不写 DOM/不发事件/不滚动；Core 生成候选；端点 `POST /dpp/studio/selector-candidates` `{role?:string (目标角色提示，不强制), hint?:missing|ambiguous|invalid}` 只读返回候选。UI `DPPStudioPreviewSection`/`DPPStudioSheet` 在 target 状态 missing/ambiguous/invalid/hidden 时提供 `Suggest Selectors` 按钮（AX `dpp.studio.selectorCandidates.<path>`），展示候选列表（selector + reasons + score + 复制/Use 按钮）；`Use` 只把候选 selector 写入对应草稿 target 的 `selector` 输入框（用户显式点击，不写 Store/不保存/不安装/不执行），其余时间不自动改；一次最多 12 条。
- 快照 fixture `DPPSelectorCandidateFixtureView`（固定 fake descriptors/candidates，不访问页面）；snapshot `dppselectorcandidates`；桥端点/ep/BRIDGE.md；不新增工具名、不改 DPP 协议/适配包 schema。
- 权限/隐私红线：只读顶层 document（默认不跨 iframe，与 F-04 preview 一致）；不读取 input/textarea/select 的 `value`/`defaultValue`、不读取页面文本/标题（除 `aria-label` 稳定属性？aria-label may be user-visible label but not input value; allow with length cap; could contain sensitive? DOM attribute static label; okay white-list; exclude `title`/`alt`/placeholder to minimize）；不返回 URL 查询/fragment；不定位页面敏感值；失败/无候选不猜 nth-child。

### 4.4 状态机、真值表与错误码

| 状态 | 条件 | 输出 |
|---|---|---|
| no-tab/unsupported/loading | 无 live tab / about: 或非 http / 加载中 | `no-tab`/`unsupported-page`/`loading`（同 preview 语义） |
| ready + candidates | 至少 1 个唯一可见稳定属性 | `{ok:true,candidates:[...],truncated}` |
| ready + no candidate | 仅随机/无稳定属性/不可见/多匹配 | `{ok:true,candidates:[],reason:"no-stable-candidates"}` |
| scan limit | >2000 elements | 保留前 2000 + `truncated:true` + warning |
| write attempt | — | 不存在写 DOM/表单/协议接口；UI Use 仅改草稿文本框 |

- 真值：`data-testid` 唯一→score 100；id 稳定唯一→90；name→75；aria-label→65；role+type→50；同 selector 多元素→不推荐；隐藏元素→不推荐；含引号/反斜杠→正确转义或拒；>80/控制字符→拒；输入值是 sentinel→不出现在输出；无 stable→空 reason；上限 12。
- 错误码：`no-tab/unsupported-page/loading/invalid-input/preview-failed/no-stable-candidates`（后两者在 ok/reason 或 failure 中稳定；bridge `{ok:false, code:"preview-failed", error:"Error: preview-failed"}`）。

### 4.5 UI 线框

```
DPP Studio · Targets:
  [reply] target missing (selector: .reply-box)   [Suggest Selectors]
    Suggestions (12 max):
      [data-testid="reply-editor"]  score 100 · unique-visible · data-testid   [Copy] [Use]
      #reply-input                  score 90  · stable-id · unique-visible     [Copy] [Use]
      textarea[name="comment"]      score 75  · name · unique-visible          ...
    No stable attributes found — refusing to guess nth-child.
```
（Use 只写入对应字段草稿；不自动保存/安装/trial。）

### 4.6 性能与安全预算

- 扫描最多 2000 元素、每元素最多 6 个属性、Core O(n × attrs + candidates log n)；JS 运行只读 <100ms 目标（大页面截断）；结果 JSON ≤64KB（12 候选×短 selector+reasons）；不缓存页面数据/不落盘同一候选（除非用户点击 Use 写入草稿）。
- 安全：不读值/文本/HTML/href/query/cookie/keychain；不写 DOM/不发事件/不滚动；无候选不乱猜；候选不自动应用/不保存/不安装/不执行；只读失败不改变 Studio 草稿/健康/回执。

### 4.7 实现拆解与验收矩阵

- Core（descriptor→selector/score）、Service（只读 JS 扫描 + 前置）、UI 建议区/Sheet 接入、bridge/ep、fixture/本地化/AX；targeted `dpp-selector-candidates`；harness SOURCES 加 Core。
- **验收**：harness ≥18（唯一性/可见性/各属性优先级/转义/非法值/上限/空/截断）；定向 E2E `dpp-selector-candidates` ≥16（本地 loopback fixture 页面 + 桥/Studio 页面：候选正确/无输入值 sentinel/隐藏/多匹配/无稳定/无 tab/只读 DOM 未变/草稿未自动改/快照）；回归 `dpp-studio-preview`、`dpp-studio-repair`、`dpp-studio-trial`、`dpp-studio-execution`、`dpp-selector-health`；快照 `dppselectorcandidates` PNG。
- 第 0 天验证：在 fixture 页面用 `previewScript` 同款只读路径检查 `data-testid`/id/name/aria-label/role/type 可读、input value sentinel 不进入 JS 返回、可见性判定；确认 UI 可只改草稿字段不触发保存/执行。

### 4.8 风险与回退

- 候选不唯一/页面动态：只推荐唯一可见；不保证未来不失效（不冒充已验证）；无候选不猜；用户必须手动确认 Use 才写草稿。
- 隐私：白名单属性+长度+控制字符过滤+不返回值/文本；E2E sentinel 断言。
- 性能：扫描上限截断；大页面不阻塞主线程（异步 JS + 同 preview 超时）。
- 依赖：`DPPStudioPreviewService` 只读通道/`DPPStudioSheet` 状态/`DPPStudioValidationCore.TargetResult`；不改 F-04/F-07/F-08/F-09/F-12/F-13/F-14。

### 4.9 第 0 天 Go/No-Go

- 构造本地 DOM fixture（稳定属性/随机 id/多匹配/隐藏/含引号/value sentinel），确认只读 JS 能取到稳定属性且不返回 value/文本；Core 候选真值通过；Studio 页面目标字段可绑定且不触发保存/执行。Go：页面只读扫描+Core 真值+不泄露 sentinel；若无法只读扫描（依赖 WK 权限/async 超时不可控）则降级只做 Core + 手工属性输入？不半交，记录顺延。

---

## 5. ④ 自动化 W-16：工作流配置版本历史与安全回滚（M–L）

### 5.1 用户场景

用户录制/编辑工作流步骤、输入参数、站点提示开关或 webhook 开关后，若误改/误删或改坏步骤，无法回到上一个可用版本；运行历史（W-12/`WorkflowHistorySheet`）只解释"跑过什么"，不能恢复配置。W-16 提供本地非同步的工作流配置版本历史、diff 与确认恢复，同时保护 webhook 密钥与运行记录。

### 5.2 现状依据（2026-12-20 `main` `f4af09f0` 复核）

- **EXISTS**：`WorkflowStore.swift:7-25` 持有 `workflows`/`runs`，`load()`/`save()`（:774-793）用 `AppPrefs` 键 `desire.workflows` 持久化；变更入口包括 `stopRecording`(:97)、`addTemplate`(:133)、`addDraft`(:154)、`rename`(:185)、`setOfferOnVisit`(:195)、`updateStep`(:206)、`moveStep`(:250)、`deleteStep`(:265)、`insertStep`(:281)、`replaceSteps`(:303)、`replaceDraft`(:344)、`replaceInputs`(:382)、`setWebhook`(:400)、`rotateWebhookToken`(:424)、`delete`(:439)、`replaceAll`(:454)、`merge`(:464)；`Workflow.swift:8-28` 字段含 name/host/startURL/steps/offerOnVisit/profileID/containerID/inputs/webhook；`Workflow.swift:143-200` Step 字段（sensitive/value 已脱敏）；`WorkflowStore.swift:780-793` `persistWorkflows` 自动把不满足 `WorkflowWebhookCore.preflightFailure` 的已启用 webhook 降级关闭；`WorkflowPanel.swift:555-598` 只有运行历史 `WorkflowHistorySheet`（runs）。
- **MISSING**：无配置快照 Store/Core、无版本 diff/恢复、无配置历史桥/UI；grep `WorkflowConfigHistory` 为空。**结论：新增配置历史模块；运行历史/runs/录制/回放不变。**

### 5.3 设计契约

- `WorkflowConfigHistoryCore.swift`（Foundation-only，进 harness）：
  - `Config { name, host, startURL, steps:[Workflow.Step], offerOnVisit:Bool?, profileID:UUID?, containerID:UUID?, inputs:[Workflow.Input]?, webhookEnabled:Bool, signingEnabled:Bool?, requireTimestamp:Bool? }`（Codable/Sendable/Equatable；所有可选字段 decodeIfPresent；`Webhook` 只映射非密钥开关字段，严禁 `token/secretRef/previousSecretExpiresAt`）；`Snapshot { id:UUID, workflowID:UUID, capturedAt:Date, reason: create|change|before-restore|restore, config, configHash, stepCount, summary:{name,host,stepCount}`；`Config.from(workflow:)` 白名单构造 + `contentHash` SHA-256 canonical JSON；`diff(current:snapshot:)` 产出 changedFields 固定顺序 `[name,host,startURL,steps,inputs,offerOnVisit,profileID,containerID,webhook]` + step counts/first changed step indices + input edits/added/removed + webhook flag diff（不含任何密钥/值内容）；`validate(config, workflowID:, existingNames:, existingWorkflowID:)` 校验 name/host/startURL 非空、steps 1...200 用 `WorkflowEditCore` 校验（flow/timing/inputs），webhook 若开启用 `WorkflowWebhookCore.preflightFailure`（有敏感步骤/跨标签等则拒绝或禁用，Day 0 定），名称与其他工作流冲突 `name-conflict`。
  - 历史规则：每工作流 5 版、全局 200、单快照序列化 ≤256KB（超出跳过捕获返回 `.skipped(reason:)`，不阻塞工作流保存）；`record(snapshot, into: caps)` 按 workflowID 保留最新5、全局最新200，hash 相同跳过、`before-restore`/`restore` 保留；`apply(snapshot, to: currentWorkflow, now:) -> Workflow` 返回配置字段恢复后的副本，保留 `id/createdAt`，保留当前 webhook 非配置密钥（`token/secretRef/previousSecretExpiresAt`；只有恢复后仍需 webhook 且当前有才能保留；缺失时 `webhookDisabled=true` + warning `webhook-secret-missing`），其余运行态/`updatedAt` 设为 now；`Failure` 码：`invalid-input/config-not-found/name-conflict/invalid-steps/invalid-graph? (flow/timing)/invalid-inputs/webhook-preflight-failed/snapshot-too-large/confirm-required/history-empty/write-failed/restore-failed`。
- `WorkflowConfigHistoryStore.swift`（`@MainActor ObservableObject`）：
  - 本地 `AppPrefs`/`DiskStore`：`agent.workflowConfigHistory` JSON（schema version 1；损坏回退空 + `loadWarning="corrupt-history"`，不阻断 WorkflowStore）；`@Published private(set) var entries:[Snapshot]`；`capture(workflow:reason:now:)`、`entries(for:)`、`clear(for:)`、`captureBeforeMutation(workflows:)` batch 抑制、`replaceAll`/merge/delete 清理已不存在的 workflowID；整数/大小上限；所有写入失败返回 false 不改变 WorkflowStore 内存。
  - 与 `WorkflowStore` 集成：在所有上面列出的 mutator 入口**变更前**调用 `captureBeforeChange(workflowID:)`（纯只读快照当前 `Workflow`）；批量导入 `replaceAll/merge` 逐条或一次捕获并去重；`delete` 删除该工作流历史；`rotateWebhookToken` 因快照不含 token 不产生新版本；捕获失败只记录/跳过（保存不被历史阻断）；恢复由 Service 调用 `WorkflowStore` 专用 `restoreConfigFromHistory(workflowID:config)`，先捕获 `before-restore`，原子更新 `workflows` 再 `persistWorkflows()`，失败恢复内存/旧历史并回滚（`restore-failed`）；`persistWorkflows` 仍负责 `WebhookTriggerServer.reload()`；不改 `runs`/正在录制状态。
- `WorkflowConfigHistoryService.swift`（`@MainActor`）+ Bridge `AutomationServer+WorkflowConfigHistory.swift`：
  - `GET /workflows/config-history?id=<uuid>&limit?` 返回摘要（id/capturedAt/reason/name/host/stepCount/hash/current）；`GET /workflows/config-history/detail?id=&entryID=` 返回 diff 摘要/step 数/输入变更/不含密钥；`POST /workflows/config-history/restore {id,entryID,confirm:true}` 校验→before-restore→应用→persist/reload→返回 receipt/tracking；`POST /workflows/config-history/clear {id,confirm:true}`；错误 `{ok:false,code,error:"Error: <code>"}`，不返回 token/secret/步骤 value（sensitive step 值本不落盘且不在 Config 中，非敏感 input 值恢复但桥 detail 不返回其值？可只返回变更计数/预览）。
  - UI：`WorkflowConfigHistorySheet.swift` + `WorkflowConfigHistoryFixtureView.swift`；WorkflowPanel 每行菜单/历史按钮旁新增 `Config History…`（AX `workflow.configHistory.<id>`），Sheet 列版本（时间/原因/stepCount/summary）、选中显示 diff、Restore 需确认；与现有 `WorkflowHistorySheet` 并列不替换；快照 `workflowconfighistory`。
- 安全：不含 `Webhook.token/secretRef/previousSecretExpiresAt`、输入敏感值、录制中 `pendingSteps`；恢复保留当前密钥；不新增同步域/工具；不自动回放/运行工作流；不改 `WorkflowWebhookCore`/`WorkflowPlayer`。

### 5.4 状态机、真值表与错误码

| 操作 | 前置 | 结果/副作用 |
|---|---|---|
| 捕获 | Workflow 变更前；serialized ≤256KB | append `.change/.create`，去重 hash，prune(5/200)；失败跳过不影响保存 |
| 恢复 | entry 与该 workflow 匹配 + confirm=true | before-restore 先存；校验名称/步骤/input/webhook；保留 id/createdAt/当前密钥；persist 失败回滚（`restore-failed`） |
| 删除工作流 | `WorkflowStore.delete` | 删除该 workflowID 的历史；不复活已删任务/工作流 |
| 密钥轮换 | `rotateWebhookToken` | 不捕获/不产生版本（hash 不变）；当前密钥继续在新恢复版本使用 |
| 损坏历史 | 启动解码失败 | 空 + `loadWarning`；不阻断 `desire.workflows` 加载/运行 |

- 真值表：步骤 200→通过；201→`snapshot-too-large`/invalid steps；webhook token/secret sentinel→快照/桥/diff/日志均无；`before-restore` 不因 hash 去重丢弃；名称与其他工作流重名→`name-conflict` 零改；恢复已在执行的 webhook 且缺密钥→`webhook-secret-missing` warning + 禁用 webhook；`confirm:false`→`confirm-required`；`replaceAll` 批量不产生 200 次重复历史（逐条 hash 去重/一次捕获）。
- 错误码：`invalid-input/workflow-not-found/snapshot-not-found/invalid-snapshot/confirm-required/name-conflict/invalid-steps/invalid-inputs/invalid-webhook/webhook-secret-missing(snapshot-warning)/webhook-preflight-failed/snapshot-too-large/history-write-failed/restore-failed`。

### 5.5 UI 线框

```
WorkflowPanel row: [▶ Run] [Edit…] [History▾] [Config History…] [Delete]
WorkflowConfigHistorySheet (700×560):
Left: 5 versions list (capturedAt · reason · name · stepCount · current badge)
Right: diff summary (Name, Host, Steps 12→10, Inputs +1/-1, Webhook flags)
       changed step indices (only positions/types, sensitive values omitted)
       [Restore… (confirm)] [Clear History…]
Footer: warning corrupt-history / no versions
```

### 5.6 性能与安全预算

- 单工作流 snapshots ≤5、全局 ≤200、每快照 ≤256KB；捕获/序列化在主线程前限制；diff O(steps+inputs) ≤200+；不自动抓取/运行；JSON 只经 `AppPrefs.defaults`/`DiskStore` 本机，无网络/无同步。
- 操作失败零部分写：校验先于修改；恢复失败回滚内存/持久化/历史；捕获前快照不改变当前 workflow；敏感 sentinel 不进入快照/桥/diff/日志；不删除 run history/截图/草稿。

### 5.7 实现拆解与验收矩阵

- Core（schema/白名单/hash/diff/validate/apply/prune）→ Store（持久化/损坏/上限）→ `WorkflowStore` 捕获接线（穷举 mutator）→ Service+Bridge → Sheet/Fixture/WorkflowPanel 入口 → docs/本地化/AX；`tests/targeted.json` 登记 `workflow-config-history`；harness SOURCES 加 Core。
- **验收**：harness ≥25（Config 不含密钥/敏感值、hash、diff changedFields 顺序、prune、capture 去重、before-restore、validate 名称/步骤/input/webhook、apply 保留 id/createdAt/当前密钥）；E2E `workflow-config-history` ≥18（保存→编辑→历史记录；仅运行记录/密钥轮换不产版本；diff；confirm/名称冲突/非法步骤拒绝；恢复保留当前 webhook secret 与运行态；删除清历史；损坏回退；桥不含 sentinel）；回归 `workflow-edit`、`workflow-flow`、`workflow-vars`、`workflow-webhook`、`workflow-hook-signing`；快照 `workflowconfighistory`。
- 第 0 天 Go/No-Go：枚举全部 `WorkflowStore` 写入路径并证明每处有捕获/删除清理（静态扫描+harness）；敏感 sentinel 不在快照/桥；`persistWorkflows` 失败回滚；Go 否则禁止半交（至少不能漏变更路径）。

### 5.8 风险与回退

- 历史记录泄露或复活已删除工作流：删除清历史、id 绑定、name-conflict；密钥字段永不入 Config；损坏历史不影响工作流运行。
- 恢复改造到 `WorkflowStore` 中央保存路径：只加捕获 in-flight 抑制，不重写执行器/回放/WebhookServer；新增 `restoreConfigFromHistory` 复用 `persistWorkflows`/触发器 reload；回归 `workflow-*` 全覆盖。
- 性能：只复制内存快照，步骤 ≤200，大小上限；跳过而非截断；不把历史同步到云端。

### 5.9 依赖与顺序

依赖 W-12 运行历史与 W-15 的配置历史模式、`WorkflowEditCore`/`WorkflowWebhookCore`/`WorkflowStore`；建议批次 D 与 O-17 并行；不改 `runs`/`WorkflowPlayer`/`WorkflowWebhookCore`。

---

## 6. ⑤ VideoPro V-16：导出预设包迁移校验与冲突预览（M）

### 6.1 用户场景

用户跨项目/换机分享 VideoPro 导出预设，当前只有裸 JSON 导出/导入：没有 schema/manifest、无法校验损坏/篡改、同名静默跳过、可能覆盖任意路径文件、没有冲突预览/原子回滚。V-16 提供带校验的可迁移包、只读预览冲突策略与安全应用，保持旧 JSON 入口兼容。

### 6.2 现状依据（2026-12-20 `main` `f4af09f0` 复核）

- **EXISTS**：`VideoExportPreset.swift:5-65` 纯数据 `VideoExportPreset{id,name,codec,height,frameRate,videoBitrateKbps,audioBitrateKbps}` + `clamped()` 范围规范 + 5 个内置；`VideoExportPresetStore.swift:6-64` 持久化 `VideoExportPresets.json`、`upsert/remove/preset(named:)`、`exportPresets(to:)` 直接写 `[VideoExportPreset]` 裸 JSON、`importPresets(from:)` 解码后同名静默跳过；`MultiTrackEditorView.swift:1134-1168` 导出菜单 Import/Export 直接调 Store；`VideoProCommands.swift:2034-2110` `exportpreset import/export` 暴露同样裸文件。
- **MISSING**：无 `desire-video-export-presets/1` 包、manifest/sha、字段白名单校验/上限、冲突预览（rename/skip/replace）、原子 Store 更新/回滚、只读 verify；grep `ExportPresetPackage` 为空。**结论：新增包模块并保留旧 raw 入口。**

### 6.3 设计契约

- `VideoExportPresetPackageCore.swift`（Foundation-only）：
  - `PackPreset { name, codec:String, height:Int, frameRate:Int, videoBitrateKbps:Int, audioBitrateKbps:Int }`（不写 UUID? 保留 `id: UUID?` 可选? 导入默认生成新 UUID；导出不携带用户 id 或携带但导入不信任? 定义不含 id 避免碰撞，导出仅名称+参数；replace 保留现有 id）；`Pack { schema:"desire-video-export-presets/1", exportedAt:Date, presets:[PackPreset] }`；`Manifest { schema:"desire-video-export-presets-pack/1", createdAt, presetsFile:"presets.json", bytes, sha256, count }`。
  - `validatePresets`：数量 1–100；name trim 1–60、大小写不敏感唯一；codec ∈ h264/hevc/prores422/prores4444/audio；height 0 或 144...8192；frameRate 0...120；videoBitrate 0 或 500...200000（prores4444/audio 规则与 `clamped()` 一致：prores4444 强制 0? 导入校验应拒绝不符合规范的值还是 clamp? **默认拒绝明显非法**：prores4444 允许 0（非0拒绝? 现有 clamped 会强制0; 为与库一致，定义 normalize 先校验非负/上限后按 clamped 规范化? 计划写：允许值放入后经 `clamped()` 归一；若原始值超出 `clamped` 可表示范围则 `invalid-preset`，不在预览静默改变参数；`normalize` 后的值在预览中展示与原值差异）；audioBitrate 32...512；总字节 ≤1MB；名称重复 `duplicate-name`；非法 `invalid-preset/invalid-codec/invalid-range`。
  - `conflictPlan(existing:[VideoExportPreset], incoming:[PackPreset], policy: rename|skip|replace)`：返回每项 action `add|rename(nameSuffix)|skip|replace` + finalName/targetID?；rename 生成唯一 `name 2`…≤60 字符（超长截断去重）；replace 需 `confirmReplace:true`；`applyPlan` 输出 Store 更新数组（保留 existing id；new 新 UUID；顺序：保留现有顺序，追加新增/替换原位），校验后原子保存；`hashPack`/`verify`（manifest 字节/sha/count/文件存在/额外文件 warning/JSON schema）。
  - `Failure: invalid-input/invalid-pack/invalid-preset/invalid-codec/invalid-range/duplicate-name/pack-too-large/too-many-presets/unsupported-schema/output-exists/write-failed/confirm-required/pack-changed/verification-failed/missing-file/bytes-mismatch/sha-mismatch/count-mismatch/invalid-manifest/extra-file?`。
- `VideoExportPresetPackageService.swift`（`@MainActor`）：
  - export(directory): 创建新目录 `VideoPresetPack-<UTC>/`（临时写 presets.json + manifest.json → 校验回读 → 原子移入/rename；目标存在 `output-exists` 不覆盖；目录/父/符号链接/越界守卫；不修改 Store/当前选中预设）；verify(path) 只读校验 manifest/schema/字节/SHA/count/额外文件 warning；preview(path, policy) 只读返回 incoming/conflicts/actions/summary（不写）；apply(path, policy, confirmReplace, expectedPackHash) 先校验 pack 未变（`pack-changed`）→ 生成计划→全量校验→临时保存 Store JSON（`.bak` → 原子替换；失败恢复旧 `presets` 内存/盘）→ `@Published` 更新；不改内置预设（冲突 names 匹配内置→按 replace? 默认允许? 内置不可删除；replace 同名内置？内置名不可覆盖内置对象，冲突策略 replace 需替换用户库中同名项? Maybe built-in names reserved: incoming equal builtin name with different params → conflict `builtin-name-reserved` unless rename/skip? Define: 内置预设名不可 replace（拒绝/rename），只允许新增非内置名；若 incoming 与内置同名一律冲突 `builtin-name-reserved` 仅 skip/rename 可处理；add design）。 old raw import/export endpoints preserved，UI 旧入口保留。
  - Bridge endpoints `POST /video/export-presets/pack/export {directory}`；`POST /video/export-presets/pack/preview {path, policy?}`；`POST /video/export-presets/pack/apply {path, policy?, confirmReplace?, expectedPackHash?}`；`POST /video/export-presets/pack/verify {path}`；返回不含任何文件路径敏感? path allowed local; 不返回其他用户文件内容。
- UI `VideoExportPresetPackSheet.swift` + FixtureView `VideoExportPresetPackFixtureView`：
  - Export menu in MultiTrackEditorView existing `importExportPresets`/`exportExportPresets` stay；新增 “Export Preset Pack…” / “Import Preset Pack…” 打开 Sheet（菜单或 Export presets menu 下方）；Import Sheet 显示文件选择/路径、incoming 列表、冲突表（existing name vs new name/params）与策略 Picker rename/skip/replace、Replace 确认、summary、Apply/Verify；Export Sheet 选择目录→receipt/路径；AX ids `video.presets.pack.*`；snapshot `videoexportpresetpack`。
- 兼容：旧 `exportPresets(to:)`/`importPresets(from:)` 保持原行为；V-16 新代码只新增文件/路由；不改变 `VideoExportPreset.clamped()` 编码引擎；不触媒体/工程/导出队列。

### 6.4 状态机、真值表与错误码

| 操作 | 前置 | 结果/副作用 |
|---|---|---|
| export | 新目录合法/1–100 presets/≤1MB | 新 `VideoPresetPack-<UTC>` 两文件；原子写；不覆盖；不改变 Store |
| preview | pack 校验通过，独立于当前 Store | `{incoming, conflicts, actions, summary}` 零写；policy 决定计划 |
| apply | 全量校验 + pack hash 未变 + replace confirm | Store 原子更新（保留 existing id；新 UUID；内置不可 replace）；失败零改 |
| verify | 只读包 | manifest/bytes/sha/count/extra 校验；不修复/不写 |
| 冲突 | 同名（含内置） | rename 新唯一名；skip 不导入；replace 仅用户预设且需 confirm；内置同名只能 rename/skip |

- 真值表：空 presets→`invalid-pack`；101→`too-many-presets`；>1MB→`pack-too-large`；name 重复大小写不敏感→`duplicate-name`；codec 未知→`invalid-codec`；height -1/9000→`invalid-range`；policy replace 无 confirm→`confirm-required`；pack 在 preview 后被改→`pack-changed`；Store 写失败回滚旧库；旧 JSON 仍可导入。
- 错误码：`invalid-input/invalid-pack/invalid-preset/invalid-codec/invalid-range/duplicate-name/pack-too-large/too-many-presets/unsupported-schema/builtin-name-reserved/output-exists/write-failed/confirm-required/pack-changed/verification-failed/missing-file/bytes-mismatch/sha-mismatch/count-mismatch/invalid-manifest`。

### 6.5 UI 线框

```
Export Presets menu:
  [H.264 1080p ✓] ... [Save As…] [Delete] [Import Legacy JSON…] [Export Legacy JSON…]
  ── [Export Preset Pack…] [Import Preset Pack…]
Import Preset Pack Sheet (640×520):
  Pack: VideoPresetPack-... · 6 presets · verified ✓ (or verify issues)
  Incoming / Conflicts:
   name          codec/height           state        action
   H.264 1080p   h264/1080              builtin      rename → H.264 1080p 2
   Podcast 720   hevc/720               new          add
   My Phone 4K   h264/2160              conflict     replace (confirm □)
  [policy: Rename | Skip | Replace] [Cancel] [Apply]
  [Verify Pack]  errors banner
```

### 6.6 性能与安全预算

- presets ≤100、包 ≤1MB，JSON encode/decode 主线程短时；写临时文件/回读/rename；不联网/不自动上传；路径/符号链接/覆盖守卫；失败清理/恢复旧 Store；不改变 `.mov/.mp4/.m4a` 媒体或工程；错误信息不泄露大数组。

### 6.7 实现拆解与验收矩阵

- Core（schema/validate/normalize/conflict/plan/manifest/verify）→ Service（FS 原子/Store 事务/Bridge）→ Sheet/菜单入口 + Fixture → docs/本地化/AX；targeted `video-export-preset-pack`；SOURCES 加 Core。
- **验收**：harness ≥20（schema/范围/重名/冲突三策略/内置保护/rename 长度/verify 篡改/缺文件/额外文件）；E2E `video-export-preset-pack` ≥18（导出包/预览零写/rename/skip/replace confirm/内置冲突/Store 原子或坏包零改/pack-changed/verify/旧 raw import 兼容/快照）；回归 `video-export-diagnosis`、`video-pro-e2e` 中预设基础（按 targeted `video-pro` 不在 targeted? 若不可用用现有 `video-preview-lifecycle`/`video-project-pack` 与 VideoPro E2E 定向脚本按需）；快照 `videoexportpresetpack`。
- 第 0 天 Go/No-Go：核对 `VideoExportPreset.clamped()` 合法范围/内置名称与 Store 持久化文件；用固定 6 preset 夹具导出→篡改→verify/apply；证明 Store JSON 替换失败回滚。Go 否则去掉包目录改单文件包（不半交）。

### 6.8 风险与回退

- 误覆盖 Store/内置：apply 先全量校验+临时文件+备份恢复；内置名只允许 rename/skip；replace confirm；旧 raw 入口保留。
- 包损坏/篡改：manifest sha/bytes/count/schema；extra warning；不自动修复；pack-changed 拒绝。
- 兼容：旧 `exportPresets`/`importPresets` 不变；新字段仅本地包；不改编码参数/clamped 行为。
- 依赖：`VideoExportPresetStore`/`VideoExportPreset`/`MultiTrackEditorView` export menu；无媒体导出链修改。

### 6.9 第 0 天 Go/No-Go 与依赖

见 6.7；依赖 V-13/V-15 工程/代理模式不强依赖。批次 C。

---

## 7. ⑥ ImagePro I-15：批量 EXIF 清理失败补跑与 v2 manifest（M）

### 7.1 用户场景

批量 EXIF/隐私清理时个别文件失败（坏图/写失败/源缺失），用户修复或恢复源文件后想只补跑失败项，而不想重新处理已成功的 199 张（重复输出/新文件/耗时）；当前只能整批重跑并生成同名新输出。I-15 增加失败项安全重试与 v2 manifest 尝试历史，保留旧成功产物与可回溯记录。

### 7.2 现状依据（2026-12-20 `main` `f4af09f0` 复核）

- **EXISTS**：`ImageBatchEXIFCore.swift:20-58` Job（folder/output/recursive/limit/EXIF fields/clear）; `:119-136` `FailureRow{source,error}`、`Manifest{version:1,folder,output,processed,total,skipped,failures,files,fieldsApplied,cleared}`；`:248-357` validate/scan/outputURL/makeManifest；`ImageBatchEXIFService.swift:20-88` 每次 `run` 重新 scan 所有 supported 文件并写全量输出+manifest（`.bak`）；`ImageBatchEXIFSheet.swift:129,162-190` 只有 Run/Close/Show in Finder，无 Retry。
- **EXISTS**：`ImageBatchEditManifestCore`（I-05 的批量修图）有 `attempts/lastAttemptAt` 与 `image-batch-retry` 回归，但 EXIF manifest 独立且为 v1 无 attempts/code/operation 快照；不可直接复用其模型（不合并业务 Core）。**MISSING**：EXIF 失败补跑/v2 manifest/重试桥/UI。

### 7.3 设计契约

- `ImageBatchEXIFRetryCore.swift`（Foundation-only，进 harness；可扩展现有 `ImageBatchEXIFCore` 类型但保持 v1 解码）：
  - `Manifest` v2 兼容扩展：`version` 允许 1/2；新增 Optional `operation: ImageBatchEXIFCore.Job?`、`retryOfBatchID: UUID?`、`attempts: [Attempt]?`、`files[].retried: Bool?`、`failures[].code: String?`（所有新字段 decodeIfPresent；v1 读出 `attempts=nil/operation=nil`）；`Attempt { number:Int, startedAt, finishedAt, retriedSources:Int, succeeded:Int, failed:Int, failureCodes:[String:Int]? }` ≤10；`Manifest` 保持旧字段 processed/total/skipped/failures/files/fieldsApplied/cleared 语义，`total` 为该批次初始可处理总数，`processed` 为累计成功文件数，`failures` 为当前仍失败项。
  - `RetryPlan { manifestPath, output, job, failedSources:[String], existingOutputs:[String], attemptNumber, warnings }`；`plan(manifest:)` 校验 version 1/2、folder/output 路径关系（output 必须是新/现有目录且不得等于源文件夹、不得 symlink/越界）、failures 非空、attempt <10、failed source 相对/绝对合法且位于 folder 内、若 v1 无 operation 且调用未传 `jobOverride` → `missing-operation-snapshot`；失败源缺失仍列入计划标记 `source-missing`；已存在输出列表用于避免覆盖；`applyManifest` 纯函数生成 v2 manifest（保留成功 files、追加新增成功、失败更新/保留、attempt 摘要追加、`attempts` prune 10，operation 保存规范化 job，retryOfBatchID 保留/设置）；`Failure: invalid-input/invalid-manifest/unsupported-version/no-failures/missing-operation-snapshot/attempt-limit/source-outside-folder/output-invalid/path-escape/write-failed/manifest-write-failed/source-missing?`.
  - `ImageBatchEXIFRetryService.swift`（`@MainActor`）：读取 manifest（URL 指向 manifest.json；限制 ≤2MB、symlink/reject、output folder 路径核对）；若 v1 + 用户提供 job 参数（UI 从现 sheet 或显式输入）可重试；仅对 `failures` 中源运行 `ImageEXIF.writeCopy`（不重新扫全目录），目标用 `uniqueOutputURL`（不覆盖旧成功文件/源，冲突自动后缀）；单文件失败/缺失不中止，记录 code `source-missing|write-failed`；成功后从 failures 移除并加入 files(retried:true)；写 manifest v2：先把旧 manifest 复制 `.bak`（已有 `.bak` 先留/替换? 按现有 Service 做法覆盖 `.bak` 前保留旧? Existing uses fixed `.bak`; 保留固定 `.bak` 旧最后成功，写临时→回读 verify version/counts→原子替换；失败恢复旧 manifest/旧成功文件不被删）；不改源文件；最多 10 attempts；返回 receipt {attempt, retried, succeeded, failed, remainingFailures, manifestPath, warnings}。
  - UI：`ImageBatchEXIFSheet` 结果区（或 `ImageBatchEXIFRetrySheet`）在 failures>0 且 manifest 存在时显示 “Retry N Failed…” 按钮（AX `image.batch.exif.retry`），点击确认框/预演（retry count/attempt/remaining）→ 调 Service 异步 → 显示结果/错误与更新 manifest；`ImageBatchEXIFRetryFixtureView` 快照 `imagebatchexifretry`；v1 manifest 加载时提示可带当前参数重试或需重新选；Bridge `POST /image/batch/exif/retry {manifestPath?:string, job?}`（默认 output 目录下 manifest.json；job optional only for v1/override?）返回 receipt；ep/BRIDGE.md。
- 兼容/privacy：v1 manifest 仍可读/旧 E2E不变；v2 operation 里的 EXIF 字段只存本地输出目录 manifest，桥摘要不回显 title/description 等原值（只回 counts/codes/paths 可选）；源文件只读、不删旧失败输出（失败目标清理只清理本次临时/本次目标）；不改 ImageBatchEdit manifest 或 ImageEXIF 单文件行为。

### 7.4 状态机、真值表与错误码

| 状态 | 条件 | 行为 |
|---|---|---|
| v1 manifest | 无 operation | 不猜参数；无 override → `missing-operation-snapshot`；提供显式 job → 可重试并升级 v2 |
| v2 manifest | operation 嵌入 | 直接计划仅 failures；无 failures→`no-failures` |
| attempt | 0..9 | 允许；成功后 attempts+1；>=10→`attempt-limit` |
| source missing | 失败源不存在 | 记 `source-missing`，留在 failures，继续其余，succeeded 不增加 |
| write fail | ImageEXIF 失败 | 清理本次目标；留 failure `write-failed`；继续其余；manifest `.bak`/原子更新 |
| crash between | 临时 manifest 残留 | 启动/读取忽略临时文件；旧 manifest 可恢复；不覆盖旧输出 |

- 真值表：2 failures,1 exists/1 missing→attempt=1,succeeded1,failed1 codes source-missing；已有 3 successes→files 保持 3+新增1，不重写 3 个旧输出；output==source→`output-invalid`；manifest 损坏→`invalid-manifest`；version 3→`unsupported-version`；attempt 10→`attempt-limit`；source 路径越界→`path-escape`。
- 错误码：`invalid-input/invalid-manifest/unsupported-version/no-failures/missing-operation-snapshot/attempt-limit/source-outside-folder/path-escape/output-invalid/write-failed/manifest-write-failed/verification-failed`；单文件失败 code `source-missing|write-failed`。

### 7.5 UI 线框

```
ImageBatchEXIFSheet result:
  Processed 18 / 20 · Failures 2 · Skipped 0 · manifest.json
  [Show in Finder] [Retry 2 Failed…] [Close]
Retry sheet/popover:
  Attempt 2/10 · Output MetadataCleaned
  Failed sources: a.jpg (write-failed) b.jpg (source-missing)
  [Retry Failed] [Cancel]  warnings / result receipt
```

### 7.6 性能与安全预算

- 只处理 failures ≤200（原 job limit），不重扫全目录；manifest ≤2MB/attempts≤10；写文件临时/原子、`.bak`；路径不跟随 symlink、不覆盖源/既有成功输出/其他目录；EXIF operation 仅本地输出 manifest、不返回桥/日志正文（只 counts/codes）；单文件失败继续；不联网/不新增工具/不改 EXIF 单文件清理逻辑。

### 7.7 实现拆解与验收矩阵

- Core（v2 manifest codec/plan/apply/validate）→ Service（读取/重试/写回）→ UI Retry sheet/Sheet 入口 → bridge/ep/fixture/本地化/AX；targeted `image-batch-exif-retry`；SOURCES 加 Core。
- **验收**：harness ≥20（v1/v2 decode、prune attempts、plan 过滤、missing op、path guard、apply 保留成功+失败合并、no-failures、attempt-limit、codes）；E2E `image-batch-exif-retry` ≥18（用真实坏图+可修复源：首次失败→修复/替换源→Retry 只成功失败项→旧成功输出 hash/mtime 不变→manifest v2 attempts/remaining/failures code→v1 fallback/no-failures/attempt-limit/越界/write-fail/bridge）；回归 `image-batch-exif`、`image-batch-retry`（批修 manifest 不受影响）、`image-export-integrity`；快照 `imagebatchexifretry`。
- 第 0 天 Go/No-Go：检查 `ImageBatchEXIFService`/`ImageEXIF.writeCopy` 原子/失败返回值能否识别坏图；构造 v1 manifest 与失败源，验证只重试失败、旧成功产物不变。Go 否则改为仅 v2 new batch 支持重试并明确 v1 不兼容（不假称重试 v1）。

### 7.8 风险与回退

- 重试导致重复/覆盖旧成功输出：uniqueOutputURL + 过滤 failures + E2E hash/mtime 断言；源 read-only。
- operation 含用户元数据：local-only、bridge 不回显原值、日志只码/计数；旧 manifest 损坏不影响源文件。
- 失败回滚：manifest 写先临时/`.bak`；单个失败不中断；不清理旧成功文件；不删源/其他批次。

### 7.9 依赖与顺序

依赖 `ImageBatchEXIFCore/Service/Sheet`、`ImageBatchEditManifestCore` 的尝试历史模式（只参考不合并）；批次 C 与 V-16/I-15 并行，不改 ImagePro 编辑器/批修链。

---

## 8. ⑦ 办公 O-17：Office 全故事区修订/批注与 PPTX 现代线程批注安全清理（M–L）

### 8.1 用户场景

用户拿到带批注/修订/宏的 DOCX/PPTX：现有 O-15 只清 DOCX `word/document.xml` 的批注/简单修订，页眉页脚/脚注尾注的批注/修订会残留；PPTX 现代线程评论一遇到就直接拒绝，无法清理。O-17 补全 DOCX 全故事区清理，并为 PPTX 现代线程批注提供显式 opt-in 安全清理副本，同时保持复杂修订/未知结构 fail-closed、源文件只读。

### 8.2 现状依据（2026-12-20 `main` `f4af09f0` 复核）

- **EXISTS**：`OfficeCleanupCore.swift:6-18` Options（removeComments/revisionsMode/removeMacros）；`:168-186 validateOptions`：PPTX `removeComments && modernCommentCount>0` 返回 `.modernCommentsUnsupported`；`:203-246` DOCX comment 计数只看传入 `documentXML`；`:249-305` preview 对 docx 仅 documentXML 统计 revisions/comments、PPTX 统计 legacy/modern；`:353-370` 清理关系/Content_Types 辅助；`OfficeCleanupService.swift:180-240` docx 只 `readPart("word/document.xml", required:true)` + comments 部件，pptx 读 `ppt/presentation.xml`/legacy comment 文件；`:392-505` 应用注释/修订/宏；`:482-499` modern 拒绝；`:609-620` 回读验证 documentXML revisions。
- **MISSING**：DOCX header/footer/footnote/endnote story parts 未读未清；PPTX modern threaded 批注清理无实现（仅检测/拒绝）；`OfficeCleanupCore.isPPTXModernCommentPath`（:118-121）已检测部件名。**结论：扩展现有 O-15 模块，保持旧默认行为，不改格式读取/写出引擎。**

### 8.3 设计契约

- 扩展 `OfficeCleanupCore`：
  - `Options` 增加 `removeModernComments: Bool = false`（Codable optional? 仅 API struct，新增字段默认 false，桥参数 decode `removeModernComments`；旧调用不变）。
  - `Preview` 增加可选/默认字段 `storyParts: [String]`（docx 发现的 header/footer/footnote/endnote 部件名）、`modernCommentParts: [String]`、`capabilities.removeModernComments: Bool`；保留旧字段；`warnings` 增加 `modern-comments-present`（已有）、`complex-revisions-present`、`story-parts-cleaned`? 不破坏旧快照/断言（新增字段可选桥输出；旧字段值不变）。
  - DOCX 全故事区：识别 story 路径：`word/document.xml`、`word/header[0-9]*.xml`、`word/footer[0-9]*.xml`、`word/footnotes.xml`、`word/endnotes.xml`（以及实际存在的对应 stories）；对每个 story XML 做 `removeAllDocxCommentMarkup`、`DocxRevisionCore.accept/reject`（简单修订，复杂保留 + 总 warnings `complex-revisions-kept`）；当 `removeComments` 时删除 `word/comments.xml`/`commentsExtended.xml`/`commentsIds.xml`/`people.xml` 及所有 story rels 对这些 part 的关系与 `[Content_Types].xml` 中对应 Overrides；保留 stories 的自身关系（header/footer 引用）与非评论关系字节语义；预览统计总 comments/revisions 覆盖全 stories（`commentRangeStart` 计数跨 stories；实际 comments.xml entry count 一次）；应用后验证所有 stories 无 commentRange/Reference、comments 目标部件不存在、所有非目标 XML/部件字节保持（除已清理 markup/rels/Types）、所有 XML well-formed。
  - PPTX 现代线程批注：识别 `ppt/comments/modernComment*.xml`（`isPPTXModernCommentPath` 现有匹配 `moderncomment` 后缀）；PPTX `removeComments:true` + `removeModernComments:true` 时：删除 modern comment XML 部件、其 `.rels`（`ppt/comments/_rels/*.rels` 中仅指向 modern parts 的项）、`[Content_Types].xml` Overrides；清理 slide/layout/notes 中 `p188:cm` 元素/属性及现代评论引用（按 Day-0 fixture 解析 XML DOM/文本，避免破坏其他 XML；未知 modern 标记/关系 → fail-closed `.modernCommentsUnsupported` 或 `verificationFailed`）；legacy `ppt/comments/comment*.xml`/`ppt/commentAuthors.xml` 仍按 O-15 清除；验证目标 modern parts 0、rels/Content_Types 无悬空、所有非目标部件字节保持、XML well-formed。PPTX `removeModernComments:true` 但 `removeComments:false` 是否允许？OPTIONS 设计：要求 `removeComments` 为 true 才清理现代评论？或独立 option can remove modern only; define allow `removeModernComments` only valid when kind=pptx and requires `removeComments` OR standalone? Simpler: `removeModernComments` only meaningful with `removeComments`? UI checkbox "Also remove modern threaded comments" under removeComments. Contract: `removeModernComments=true` without `removeComments` → `invalidInput` (or implicitly enables? Choose `invalid-input` explicit error? Better treat as broad include; `removeComments` is master switch for comments; `removeModernComments` opt-in extra; if false old rejection; if true clean both legacy+modern. If `removeComments=false`, ignore `removeModernComments`? safer `invalid-input`? Use `removeModernComments` as extra flag only; if true and kind != pptx maybe ignored? Define validation: `removeModernComments && kind != pptx` → `invalid-input`; `removeModernComments` only with removeComments true? Allow `removeComments:true` + `removeModernComments:true`; if removeModernComments true and removeComments false -> `invalid-input`.) Good.
  - `RemovedCounts` add `modernComments: Int?`/`storyPartsCleaned: Int?` optional? Existing bridge compatibility; add optional fields in Swift struct default 0; `bridgeJSON` includes maybe new keys optional; existing tests may compare exact? be careful; plan can state additive keys only, old keys unchanged. Preview counts `modernCommentCount` existing field already; `commentCount` maybe includes legacy; `modernCommentCount` counts markers/parts as existing. New `storyParts` list.
  - PPTX `revisionsMode` still invalid; DOCX revisions all stories; complex revisions skipped count across stories; if no simple revisions but complex present, accept/reject no-op + skipped warning; don't fail? existing behavior.
  - `Failure` adds `modernCommentStructureUnsupported`? Reuse `.modernCommentsUnsupported` for opt-in unknown structure? Keep `unsupported-modern-comments` code; add `invalid-modern-structure`? Use existing `.modernCommentsUnsupported` with message "Modern threaded comments cannot be cleaned safely." when unknown; no new code maybe; add `.invalidOutput` etc. Plan define `unsupported-modern-comments` retained for unknown structure or default reject.
- `OfficeCleanupService.swift` extend:
  - docx source read story parts list (`word/header*.xml`, `word/footer*.xml`, `word/footnotes.xml`, `word/endnotes.xml`) with limits (files ≤5000/100MB existing; story parts ≤64; individual part ≤16MB? total existing); read errors fail; preview combine.
  - apply: transform all story XMLs in memory, update comments parts deletion and rels/types across stories (need handle all `.rels` files that reference removed comment parts; remove only those relationship entries; remove Content_Types overrides; avoid touching header/footer relationships); rebuild archive preserving other entries bytes; validate `unzip -t` + re-open archive + per-part semantic/byte verification; existing backup/atomic install/output guard; source unchanged.
  - pptx: modern parts transform/deletion; parse slide XML (XMLParser? Keep simple string removal with strict marker checks? Day-0 chooses); validate counts; unknown structure fail closed; max modern parts 200/part size limit.
  - bridge: existing `/documents/cleanup/preview|apply` add optional `removeModernComments?:bool` and response additive `storyParts`, `modernCommentParts`? ep docs update; UI `OfficeCleanupSheet` add checkbox only when kind pptx & modern count>0, display capability; docx explanation story parts; snapshot fixture `officefullcleanup` (or update officecleanup fixture? add new `officefullcleanup`).
  - `OFFICE-SUPPORT.md` update capability matrix (DOCX stories/modern comments; PPTX modern comments opt-in, revisions still unsupported).
- Compatibility: old default options & `/documents/cleanup/*` calls unchanged; old snapshot fixture `officecleanup` untouched; new fixture `officefullcleanup`; new tests `office-full-cleanup`; regression `office-cleanup-copy` must stay green.

### 8.4 状态机、真值表与错误码

| 输入/选项 | 结果 |
|---|---|
| DOCX removeComments/revisions across story parts | 清理/接受/拒绝全部 stories；comments parts removed；复杂 revisions skipped warning |
| DOCX header/footer only comments | 同样清理；document.xml 无 comment 时不漏计 |
| PPTX legacy comments only | 行为同 O-15 |
| PPTX modern comments + removeComments true + removeModernComments false | `unsupported-modern-comments`（保持旧默认） |
| PPTX modern comments + both true | 清理 modern parts/rels/Types/markers；验证无残留；未知结构 `unsupported-modern-comments`/verify failed |
| PPTX modern comments + removeModernComments true + removeComments false | `invalid-input` |
| PPTX revisionsMode 非 nil | `invalid-input`（不变） |
| output exists/no overwrite | `output-exists`；overwrite `.bak` 失败恢复 |
| source modified/error | 源只读不改；临时/失败清理；`verify-failed` 不安装 |

- 真值表补充：header/footer comment count 计入 preview；slides modern marker count vs parts；未改部件 bytes hash 保持一致；复杂修订 count skipped 不丢原文；签名存在 warning 保留；加密/legacy 格式沿用 O-15 拒绝。
- 错误码沿用 O-15：`invalid-input/not-found/unsupported-type/encrypted-or-legacy-format/invalid-package/unsupported-modern-comments/invalid-output/output-exists/write-failed/verification-failed`。

### 8.5 UI 线框

```
OfficeCleanupSheet:
  Kind/Counts: DOCX · comments 12 (stories: document, header1, footer2, footnotes) · revisions 8 simple / 2 complex
  Actions: [x] Remove comments [x] Accept/Reject revisions ▾ [x] Remove macros
  PPTX: comments legacy 4 · modern threaded 3 (parts 2)
        [x] Remove comments  [x] Also remove modern threaded comments (opt-in)
        ⚠ modern comments require opt-in; unknown structure stays blocked
  [Preview summary] [Apply Copy…]
```

### 8.6 性能与安全预算

- 保持 5000 files/100MB 总量门槛；额外限制 story parts ≤64、每个 story XML ≤20MB（总超限拒绝）、modern comment parts ≤200；XML 变换单遍字符串/XMLParser，全部在 detached/后台任务（沿用现有 service 模式），不阻塞主线程；输出临时目录 + 解包/重打包 + `unzip -t` + 逐文件 hash/语义比对 + 原子安装；失败清理/恢复旧输出；绝不写源/删除源；不删除非评论/宏目标部件，不静默删除未知修订/评论；数据隐私：不返回正文/批注内容/作者? Preview counts/metadata only; existing O-15 contract preserved.

### 8.7 实现拆解与验收矩阵

- 扩展 Core（story 发现/计数/transform/rels/Types/modern 检测/验证/选项真值）→ Service（docx stories 读取/pptx modern 清理/回读验证）→ Sheet/桥/ep/fixture/本地化/AX；targeted `office-full-cleanup`；harness SOURCES 已在（OfficeCleanupCore）或新增 `OfficeCleanupFullCore`? Plan says expand existing `OfficeCleanupCore.swift` and add helpers in same Core file? Existing Core 500+ lines; can add `OfficeCleanupStoryCore.swift` Foundation-only for story/modern logic, add to SOURCES; mention new `OfficeCleanupStoryCore.swift` if needed. Simpler plan: extend `OfficeCleanupCore` + new `OfficeCleanupStoryCore.swift` (Foundation-only) for stories/modern; tests in harness.
- **验收**：harness ≥30（header/footer/footnote/endnote comment/revision 计数与清理、rels/Content_Types 规则、modern path 识别/选项真值/未知结构失败、复杂修订跳过、未目标部件保持不变/验证函数）；E2E `office-full-cleanup` ≥22（生成 docx 多故事样本/pptx legacy+modern 样本→preview/apply/回读 XML/计数/源码不变/无残留/选项拒绝/覆盖恢复/坏包/桥/快照）；回归 `office-cleanup-copy`、`office-metadata-sanitize`、`office-preservation`、`office-backup-history`；快照 `officefullcleanup`。第 0 天构造最小 DOCX stories/PPTX modern fixture 验证可安全删除/回读；失败则 PPTX 现代批注整类 fail-closed 并记录范围（但 DOCX 不半交；若 GO 通过）。

### 8.8 风险与回退

- OOXML story/rels 关系复杂：严格白名单变换 + 未改部件字节比对 + 失败不安装/源不变；未知现代评论结构 fail-closed 拒绝；不宣称支持宏签名修复；保留 warning。
- 旧行为兼容：默认仍拒绝 PPTX modern 评论；existing fixture/E2E 不改；新增 option additive；UI opt-in checkbox 明确警告。
- 性能：story parts/modern parts 上限+后台执行；不动渲染引擎；文件超限拒绝不静默截断。

### 8.9 依赖与顺序

依赖 O-15/O-16 现有 `OfficeCleanupCore/Service/Sheet`、`DocxRevisionCore`；批次 D 与 W-16 并行；不改 Office 查看器/保存链；文档 `OFFICE-SUPPORT.md` 更新（DOCX stories、PPTX modern opt-in）。

---

## 9. ③ 先行已落地项：API 调试面板 + VideoPro 独立全屏页（已提交，随 v0.9.44 发版）

### 9.1 已交付内容

- **API 调试面板（Postman/Apifox 风格）**：`Features/APIDebug` 三栏可拖动工作台，支持 HTTP/SSE/WebSocket、环境变量 `{{name}}` 与 `$timestamp/$isoTimestamp/$guid`、Headers/Body(JSON/Text/Form)/Auth(Bearer/Basic/API Key)、JSON 美化/响应头/耗时/大小、Collections/History、cURL 导入导出、AI 生成请求/解读响应（敏感头脱敏）、只读/请求桥端点 `/api-debug/*`；独立全屏内置页 `desire://apidebug`，`desire://tools/apidebug` 自动重定向；原生 `NSSplitView` 可拖动分隔条并持久化宽度。提交：`b06524db`/`866a7044`/`2d8c8584`/`58d49f6a`/`d51126b4`/`679b6237`；定向 `api-debug` 23/23；harness +29=9362/0；本地化 10156 键。
- **VideoPro 独立全屏页**：`desire://videopro` 作为独立全屏内置页（不再嵌工具箱），工具箱「视频剪辑」入口与 `desire://tools/videoEditor` 兼容重定向（保留历史 URL），地址栏 `videopro` 建议；提交 `8e59fd8d`/`aebbd301`/`f4af09f0`；`video-pro-page` 4/4、`video-preview-lifecycle` 16/16。
- **布局/用户反馈修正（已合入 v0.9.43）**：划词结果卡可拖动（`9428379b`）、悬浮球 Web Apps 抽屉网格（`20a0720d`）、`Localizable` 入口/布局已随发版。

### 9.2 收口待办（本版不重做）

- 随 v0.9.44 的 CHANGELOG `[Unreleased]` 已含 API 调试/VideoPro Changed/Added 条目（实施时检查去重/是否合并到版本段）；`WhatsNewCatalog 0.9.44` ≥3 条三语亮点需覆盖 API 调试/VideoPro 及本版 8 项；`docs/BRIDGE.md` 已有 API 调试条目（VideoPro 新路由补记）；发版日 `release.sh` 自动更新版本/站点。
- 不重跑已绿 `api-debug` / `video-pro-page`（除非后续改动触及）；不改其已通过的行为/桥契约。

---

## 10. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

- **⑪ DPP 持续完善（盘点：无协议/适配器/包格式/ops 契约变更；F-15 为 Studio 客户端只读增强）**：F-15 归入③主题，只新增只读选择器候选端点/UI，不改变 `DPP-PROTOCOL.md`、适配器包 schema/authoring、Studio trial/execution/receipt/health/history/audit 链；不新增 DPP 适配器或真实平台能力；DPP 现有契约/Studio 盘点结论记录于此，无独立 DPP 轨道项目。
- **⑫ Website（本版无额外内容改造）**：不安排站点改版；发版日按既有清单对齐版本/下载链接/SHASUMS/What's New/sitemap/llms/IndexNow，`release.sh` 自动维护；不写 FAQ/page copy。
- **⑬ desire-tools（本版无 Rust 变更）**：不新增/修改 `crates/` 提取器、sidecar 命令、沙箱/协议能力；`scripts/check-rust.sh`（fmt/clippy/test）仍随 `release.sh`；不触 Rust 工具目录/评估夹具。

---

## 11. 贯穿、跨条目契约与工程约定

### 11.1 可靠性与可发现性（贯穿 ⑨⑩）

- **可靠性**：八项各自 Foundation-only Core（优先独立 `*Core.swift`）进 `tests/run.sh` + 独立定向 E2E + 相关回归；写盘/包/历史/恢复均为“临时位置 → 回读/校验 → 原子移入/失败清理/可回滚”；损坏本地文件回退空/默认 + loadWarning 不阻断主流程；新持久字段 Optional + `decodeIfPresent`；旧格式/旧 JSON 兼容；错误统一 `{ok:false,code,error:"Error: <code>"}`。
- **可发现性**：新增桥端点同步 `AutomationServer.swift` ep 文档 + `docs/BRIDGE.md`；所有新 Sheet/入口登记 `tests/targeted.json`；三语键（en/zh-Hans/zh-Hant）与 AX identifier 齐全；固定离屏 fixture 注册 `AutomationServer.panelSnapshot` 名称列表（`promotionreplytemplates`、`filterlistcleanup`、`skilleffectreport`、`dppselectorcandidates`、`workflowconfighistory`、`videoexportpresetpack`、`imagebatchexifretry`、`officefullcleanup`）；不新增 Agent 工具名（`toolDefs` 保持 351），不改能力页工具清单（如需面板入口说明只改对应设置/模块页说明）。
- **不新增测试面**：不改 `tests/agent-eval.py` CASES、不新增工具名夹具；桥端点由定向 E2E/静态路由检查覆盖；新增 Snapshot 名称加入 `/panel/snapshot` ep 文档 token；三语加载检查与新快照 PNG 验收。

### 11.2 共享文件与拆分

| 共享文件 | 涉及项 | 拆分约定 |
|---|---|---|
| `apps/macos/Desire/App/AutomationServer.swift` | P-16/B-15/A-15/F-15/W-16/V-16/I-15/O-17 | 每项独立 ep 行 + route case + snapshot 名称/fixture 分支，按项 hunk 提交；不改既有端点默认语义 |
| `apps/macos/Desire/App/AutomationServer+V0944Fixtures.swift` | 八项 | 新文件或扩展 snapshot 分发；每项 fixture 独立；不接真实 Store/网络 |
| `apps/macos/Desire/Localizable.xcstrings` | 八项 | 按项新增三语键；避免大小写/省略号符号碰撞；每项结束跑 coverage/formats |
| `tests/main.swift` / `tests/run.sh` | 八项 | 每项测试函数独立 append；SOURCES 添加各 Core；不改既有断言 |
| `tests/targeted.json` | 八项 | 每项新增 area + 脚本；路径/引用通过 `check-targeted.py` |
| `docs/BRIDGE.md`/`docs/OFFICE-SUPPORT.md`/`docs/TOOLBOX.md`/`CHANGELOG.md` | 八项 | 每项端点/矩阵/Unreleased 条目随对应提交；不手改已发布版本段 |
| `apps/macos/Desire/Features/Settings/PrivacySettingsSection.swift` | B-15 | 只加列表行菜单/Sheet 入口，不重构既有清单 UI |
| `apps/macos/Desire/Features/Agent/Workflow*` / `WorkflowStore.swift` | W-16 | 只加捕获/恢复接线与 Sheet 入口，不改回放/WebhookServer 逻辑 |
| `MultiTrackEditorView.swift` / `VideoExportPresetStore.swift` | V-16 | 只加 pack 菜单/Sheet 与 Store 原子 apply，不改编码参数/导出引擎 |

### 11.3 统一约定

- Swift 层：`@MainActor` 默认隔离、strict concurrency；Core Foundation-only；新文件自动纳入 file-system-synchronized group；无新第三方依赖；桥 JSON 编码带 `.fragmentsAllowed` 的 `JSONSerialization` 路径不编码标量；纯逻辑测试在 harness；不新增 Rust/不触 `/Applications/Desire.app`。
- UI：新视图遵守 Views/Components 与 Feature 归属；不写 `Color.accentColor`；不直接 `UserDefaults.standard`；新增敏感操作有确认；离线快照/AX 验证；不引新库。
- 发版文档：每项完成补自身实现记录/测试数字到本稿回填；发版日由 `release.sh` 维护版本/站点；实施与测试记录见 §16。

---

## 12. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 12.1 五维能力证据（每项验收按此，不只看 UI/字段）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-16 | Template/占位符/字数/上限校验 | `PromotionReplyTemplateStore` + Service + `PromotionReplySheet` 草稿替换 | 模板库/预演/版本 diff/恢复 Sheet；只填不发 | `promotion.replyTemplates`/`promotion.replyTemplateHistory` 重启保留 | 坏 JSON 空+warning；超限/重名/缺 confirm 零改；恢复失败回滚；回复草稿取消不变 |
| B-15 | ABP 分类/选项白名单/5MB/200k 校验 | `FilterListCleanupCore/Service` → 预览/另存新文件/导入新自定义列表 | FilterListsSection Clean Up… 统计/样本/新文件 | 输出 `.txt` 可重开；新自定义列表保留 raw/编译 | 源/历史不变；超限/空/stale/output-exists 拒绝；overwrite 备份恢复；编译失败保定义 |
| A-15 | ReportEntry 白名单/样本阈值/大小校验 | `SkillStore.usage` 只读 → Core/Service → 预览/导出/verify | AgentSkillsView Effect Report… 表/汇总/导出 | 报告包三文件可离开 App 重开 verify | 坏包/篡改/缺文件/forbidden/空 skills 明确失败；不写 usage/技能 |
| F-15 | descriptor 白名单/稳定属性/唯一可见/12 条 | 只读 JS 扫描 → Core 候选 → Studio 建议区/桥 | 目标状态区 Suggest Selectors 列表/复制/Use 写草稿 | 临时只读不落盘（除用户草稿） | 无 tab/loading/无候选/截断/JS 错；不写 DOM/不读 value；不改协议/不执行 |
| W-16 | Config 白名单/hash/5/200/256KB/validate | `WorkflowStore` 变更前捕获 → Store/Service → Sheet/桥 | WorkflowPanel Config History… diff/restore | `agent.workflowConfigHistory` 重启保留 | 坏历史空+warning；名称/步骤/input/webhook 校验失败零改；persist 失败回滚；敏感字段不出现 |
| V-16 | Pack schema/白名单/范围/数量/1MB/manifest | `VideoExportPresetStore` + Package Service → Sheet/桥 | 导出包/预览冲突/rename/skip/replace/verify | 包目录可重开 verify；Store 持久化 | 坏包/篡改/pack-changed/内置名/无 confirm 零改；Store 写失败回滚旧库 |
| I-15 | Manifest v1/v2 兼容/RetryPlan/尝试上限 | `ImageBatchEXIFService` 失败 → Retry Service → UI/桥 | 结果区 Retry N Failed…/回执/更新 manifest | v2 manifest 重启可读；`.bak`/原子 | 缺 operation/source missing/write fail/超限/路径越界拒绝；旧成功输出不动 |
| O-17 | Options/故事 part 白名单/modern opt-in/上限 | `OfficeCleanupCore/Service` 全 stories/PPTX modern → Sheet/桥 | Preview 计数/opt-in 选项/新副本 | 输出 `.docx/.pptx` 重开回读；源不变 | 坏包/加密/未知结构/复杂修订/overwrite 失败；临时清理/旧输出恢复 |

### 12.2 定向 E2E 与回归矩阵（目标数；落地实测回填）

| 条目 | 新定向 E2E（area / 目标） | 直接回归（现有 targeted area） | Harness 目标 |
|---|---|---|---|
| P-16 | `promotion-reply-templates` ≥18 | `promotion-interaction-evidence`、`promotion-platform-editors`、`promotion-agent`、`promotion-publication`（回复仅填不发不触审批） | ≥25 |
| B-15 | `filter-list-cleanup` ≥18 | `filter-list-history`、`filter-lists-custom`、`filter-list-manifest`、`filter-probe`（若登记） | ≥22 |
| A-15 | `skill-effect-report` ≥15 | `skill-history`、`skill-contract`、`skill-import-preflight`、`skill-tree-history` | ≥15 |
| F-15 | `dpp-selector-candidates` ≥16 | `dpp-studio-preview`、`dpp-studio-repair`、`dpp-studio-trial`、`dpp-studio-execution`、`dpp-selector-health` | ≥18 |
| W-16 | `workflow-config-history` ≥18 | `workflow-edit`、`workflow-flow`、`workflow-vars`、`workflow-webhook`、`workflow-hook-signing`、`workflow-failure` | ≥25 |
| V-16 | `video-export-preset-pack` ≥18 | `video-export-diagnosis`、`video-preview-lifecycle`、`video-project-pack`、`video-project-save-history` | ≥20 |
| I-15 | `image-batch-exif-retry` ≥18 | `image-batch-exif`、`image-batch-retry`、`image-export-integrity`、`image-object-preservation` | ≥20 |
| O-17 | `office-full-cleanup` ≥22 | `office-cleanup-copy`、`office-metadata-sanitize`、`office-preservation`、`office-source-conflict`、`office-backup-history` | ≥30 |

- 所有新 E2E 封闭/自动/按改动面；loopback 仅必要本地夹具（DPP fixture/HTTP 测试页）；脚本 `try/finally` 清理临时文件/端点；不触 `/Applications/Desire.app`、不要求前台/授权窗；环境不具备退出码 3 不计通过。每项落地跑自身 E2E + 相关回归并回填 §16 实施记录（预留）。
- 发版默认闸门：`scripts/release-gates.sh 0.9.44`（Release 增量构建 + smoke 48/48）；本版不改会话循环/审批/WebView 容器/启动路径（除 W-16 store 接线不触回合核心），190/agent-eval/perf 默认按规范 skipped；若实施触达共享核心则按 `VERSION-PLANNING §4.2` 点名补跑并记录。

### 12.3 第 0 天 Go/No-Go（编码前最小验证，失败整项顺延并记录）

| 条目 | 第 0 天检查 | Go 条件 | No-Go 处置 |
|---|---|---|---|
| P-16 | 读 `PromotionReplySheet`/`PromotionInteraction`/`PromotionReplyHelper`；内存 fixture 模板/版本 | Sheet 只改草稿文本不触 Prepare/Mark/发送；模板库/版本预演真值 | 若 ReplySheet 不能安全隔离草稿 → 先做独立模板库/预演 Sheet（不进回复台）或顺延，不半交 |
| B-15 | 读 `ABPRuleConverter` 支持集、`FilterListStore.importCustomList`；构造 ABP 片段跑 Core | 分类/白名单/编译清理输出成立；另存新自定义列表不替换原表 | 若无法保留原 raw 供预览 → 先补保存原文最小接线或顺延 |
| A-15 | `SkillHealth` 阈值/usage 解码；构造 4/5 outcomes 与 sentinel triggers | 报告不含 triggers/conversation/原文；样本阈值真实 | 若 usage 无法读/种子不可控 → 只做只读报告 + 桥预览、不导出？不半交，顺延 |
| F-15 | 本地页面 fixture 走只读 JS 扫描 + Core 候选 | 只读扫描成功、value sentinel 不返回、唯一可见排序 | 若 WK JS 只读路径不可稳定/超时不可控 → 不半交，降级 Core+手工属性输入或顺延 |
| W-16 | grep 全部 `WorkflowStore` mutator；静态检查捕获点；sentinel secret | 每处变更前捕获/删除清历史；webhook secret 不入快照；persist 回滚可测 | 漏路径/无法隔离密钥/持久化失败无法回滚 → 不半交（至少不做不完整配置回滚），顺延 |
| V-16 | `VideoExportPreset.clamped` 范围/内置名；构造 6 预设包 verify/apply | 导出/verify/三策略/Store 原子回滚成立；旧 raw 兼容 | 包目录不可写/Store 无原子落盘 → 改单文件包（仍 Go）或顺延，不静默 ad-hoc |
| I-15 | `ImageEXIF.writeCopy` 坏图/写失败可判；v1 manifest 构造 | 失败可识别且只重试失败项；旧成功输出 hash/mtime 不变；v2 原子写 | 无法识别失败/无法保住旧输出 → 限制仅 v2 新批重试并明确记录，否则顺延 |
| O-17 | 构造 docx header/footer/footnote/endnote+comments、pptx modern 评论最小包 | DOCX 全 stories 清理/回读通过；PPTX opt-in 清理/未知结构 fail-closed 通过 | PPTX modern 不能可靠清理/验证 → 该子范围 fail-closed 不做并记录，不能交假清理；DOCX 范围仍可交付？若整项 Definition 要求双范围则按裁剪规则整项顺延 |

---

## 13. 批次、依赖与提交顺序（用户说「按默认开始」后）

1. **批 A（运营/浏览器）**：P-16 回复模板库版本（P0 旗舰）+ B-15 过滤订阅规则清洗；独立提交/定向/回归；P-16 依赖 `PromotionReplySheet`/`PromotionReplyDesk`/`PromotionInteraction`；B-15 依赖 `FilterListCore/Store/ABPRuleConverter`。
2. **批 B（Agent/融合）**：A-15 技能效果报告 + F-15 DPP Studio 选择器候选；A-15 依赖 `SkillUsage`/`SkillStore`；F-15 依赖 `DPPStudioPreviewService`/`ValidationCore`/`Sheet`；独立提交与快照。
3. **批 C（Video/Image）**：V-16 导出预设包 + I-15 EXIF 失败补跑；V-16 依赖 `VideoExportPresetStore/Model`；I-15 依赖 `ImageBatchEXIFCore/Service/Sheet`；独立提交。
4. **批 D（自动化/办公）**：W-16 工作流配置历史 + O-17 Office 全故事区/现代批注；W-16 依赖 `WorkflowStore`/`WorkflowEditCore`/`WorkflowWebhookCore`；O-17 依赖 `OfficeCleanupCore/Service`；独立提交。
5. **收口**：八项各自回归 + 静态门 + 三语/AX/快照 + `docs/BRIDGE.md`/`docs/OFFICE-SUPPORT.md`/相关模块文档 + `CHANGELOG.md [Unreleased]`（逐项经 `scripts/changelog.py add`）+ `WhatsNewCatalog` 0.9.44 ≥3 条三语（覆盖 API/VideoPro 先行项与本版重点）+ 本稿 §16 实施记录；每项独立 commit（不混 unrelated 改动）；不推送/不发版直到用户明确「发」；`release/v0.9.44` 由发版脚本创建，tag 钉在验证过 SHA。

- 依赖关系：P-16 不改回复发送链/账号隔离；B-15 不改上游抓取/历史回滚；A-15 不改 usage 记录/SkillStore 写入；F-15 不改 DPP 协议/执行/审批/回执；W-16 不改工作流运行器/WebhookServer/录制；V-16 不改编码/导出引擎/旧 raw JSON；I-15 不改单图 EXIF/批修 manifest；O-17 不改 Office 读取/写出引擎/其他清理选项默认。八项不新增同步域、不新增 Agent 工具名、不新增 Rust 命令、不新建调度队列/包格式。

---

## 14. 开放问题、风险登记与候补池

### 14.1 开放问题（不阻塞默认开工）

- P-16 模板是否按 `kind`/渠道强制作用域（默认标签提示不强制）；内置 4 条默认模板是否允许用户复制为自定义（默认允许复制到自定义，不改内置）；历史裁剪是否保留 pinned?（默认无 pinned）。
- B-15 是否把元素隐藏规则默认保留（默认 drop；可选项关闭）；未知 ABP 语法是否仅警告保留（默认 drop unsupported，预览计数）；是否提供粘贴 raw 来源（默认支持本地文件 + 自定义列表 raw，不抓远程 URL）。
- A-15 报告是否包含 lastUsedConversation 可用状态（默认不输出 ID，只 `lastUsedAt`）；导出目录是否允许覆盖旧包（默认不允许 `output-exists`）；报告空技能库是否允许导出（默认 `no-skills` 拒绝，UI 明示）。
- F-15 是否也扫 iframe/Shadow DOM（默认不，只顶层 document，与 F-04 预览一致）；候选 `id` 允许字母/数字安全格式但可能动态—`score`标注非保证；无属性时是否允许手动 "Inspect DOM"（不做，不猜 nth-child）。
- W-16 恢复是否恢复 `updatedAt` 为当前时间（默认 now）；webhook 预检失败是否拒绝或禁用（默认禁用并 warning `webhook-preflight-failed`；若风险选择拒绝也可在实现前确认）；历史记录是否包含 rename（默认包含 name 变更）；删除工作流是否保留历史供审计（默认清历史，避免复活/脏数据）。
- V-16 包目录命名/扩展名（默认 `VideoPresetPack-<UTC>` 目录，与已有包模式一致）；是否保留旧 raw JSON 菜单（默认保留）；replace 是否保留 target id（默认保留）；内置同名只允许 rename/skip。
- I-15 v2 manifest 是否保存 `operation` 原值（默认本地保存仅用于重试；桥摘要不回显值）；v1 manifest 重试是否要求用户重新输入 job（默认可显式提供 jobOverride，否则 `missing-operation-snapshot`）；是否保留历史失败尝试的源列表（`attempts` 仅计数/码，不保存文件内容）。
- O-17 PPTX 现代评论标记按真实 OOXML 样本（Day-0 决定 XML 清理策略/验证）；DOCX comments.xml 内部修订是否处理（默认不处理，只 stories，warning）；是否支持 `.dotx/.potx` 模板（沿用 O-15 不支持，`unsupported-type`）。

### 14.2 风险总表

| 风险 | 影响 | 缓解/回退 |
|---|---|---|
| 本地历史/模板/包损坏写坏旧数据 | 用户丢失模板/工作流/预设 | 旧 JSON decodeIfPresent + 损坏回退空+warning；写临时/`.bak`/回滚；不覆盖坏旧 bytes |
| 模板/候选/报告仍触发自动动作 | 违反人工审批/只读红线 | P-16 只改草稿 `text`；F-15 只读扫描/Use 写草稿；A-15 只读 usage；E2E 断言无发送/无 Store 修改/无审批 |
| 误删/误改源文件或现网配置 | 数据/配置破坏 | B-15 仅新文件/新列表；W-16 仅配置历史回滚不改运行记录；V-16 包/Store 原子；I-15 只新增输出；O-17 新副本；源 hash/mtime 断言 |
| 密钥/原文泄漏 | 隐私/安全 | P-16 不读账号密钥/日志；A-15 白名单排除 triggers/会话；W-16 Config 排除 token/secretRef；F-15 不读 value/文本/HTML；sentinel 断言 |
| Office/OOXML 结构不确定或改坏 | 坏文档 | Day-0 fixture/回读/未改部件字节比对；未知结构 fail-closed；PPTX 现代可整改整项范围顺延或整项顺延记录 |
| 性能/大文件阻塞主线程 | 卡顿 | 大小/数量上限、后台 detached、超限拒绝不截断、流式/单遍扫描；不新增轮询/网络 |
| 共享文件冲突/门禁红 | 构建/发版阻塞 | 按项拆 hunk/独立提交；每项完成跑 harness/coverage/formats/conventions/routes/targeted；不新增工具名/同步域/Rust |

### 14.3 候补池/未取合理候选（不丢弃）

- 未取的分析/候补继续保留在 [ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md)，按后续真实需求/证据逐步完善：P-01/P-02 真实平台 L3/L4 验证（需用户明确授权与测试账号，不纳入本版自动范围）；P-04 多账号团队审计门槛；F-06 有限表达式/断点续跑；W-07 持久 Webhook 幂等；V-05 HDR/HLG、V-06 嵌套序列；I-06 RAW/CMYK/大图分块；O-07 50k 流式/自由白板；B-14 另一半样式/策略扩展；A-14 技能效果报告之外的成本月报；F-14 试跑证据包；W-15 Workflow 运行失败断点续跑；V-15 混音批量比较；I-14 备份历史 manifest diff；O-16 Office 清理后续扩展；P-15 回复模板/运营内容导出包等（本版已取 P-16 回复模板）。不把分析报告当现状事实，后续取项前重新 grep。

---

## 15. 规划检查记录（2026-12-20）

- 已按 `docs/VERSION-PLANNING.md` §3 核对：八主题全部覆盖（每主题 ≥1 新项：⑧ P-16、① B-15、② A-15、③ F-15、④ W-16、⑤ V-16、⑥ I-15、⑦ O-17；另 §9 先行已落地 API 调试面板 + VideoPro 独立全屏页）；主题地图/范围守卫/裁剪顺序/默认决策/开放问题/可选轨道/统一验证矩阵/五维证据/第 0 天 Go/No-Go/风险/候补池齐全；每项含用户场景、现状 file:line 证据（EXISTS/PARTIAL/MISSING）、设计契约、状态机/真值表/错误码、UI 线框、性能/安全预算、实现拆解与验收矩阵、风险回退、依赖。
- 源码复核基准：`main` `f4af09f0`（v0.9.43 已发版 tag `v0.9.43` → `1764c0c5` / 构建 684；闸门回执 `d4ff96af`，harness 9333/0、本地化 10071 键、What's New 49 条最新 0.9.43；之后先行 9 个提交：API 调试面板 + VideoPro 独立全屏页，当前 harness 9362/0、本地化 10156 键、定向 359 面、Debug 0 警告）。进入实施前按类型/API/字符串再次 grep 复核；本稿只新增规划与索引文档，未改产品代码、未构建、未跑测试、未推送、未发版。
- 分支：当前 `main`（与 `origin/main` `f4af09f0` 同步）；实施时按规范创建 `feat/v0.9.44`，每项独立 commit，未获用户「发」不推送/不发版。

---

## 16. 实施记录（2026-12-20）

> 分支 `feat/v0.9.44`（基线 `main` `f4af09f0`；规划提交 `fdfe7eb4`）。八项各自独立提交（修复提交 `4b124973` + 文档提交）；实施记录见 §16，发版记录见 §17（2026-12-20 用户「发」后完成）。§9 先行项 API 调试面板（`b06524db`/`866a7044`/`2d8c8584`/`58d49f6a`/`d51126b4`/`679b6237`）与 VideoPro 独立全屏页（`8e59fd8d`/`aebbd301`/`f4af09f0`）在基线 `main` 已落地并纳入本版；既有验证 `api-debug` 23/23、`video-pro-page` 4/4、`video-preview-lifecycle` 16/16。

### 16.1 独立提交与验证结果

| 条目 | 提交 | 核心落地 | 定向 E2E | 回归 |
|---|---|---|---|---|
| P-16（⑧ P0 旗舰） | `00873747` | `PromotionReplyTemplateCore/Store/Service/Sheet/FixtureView` + `PromotionReplySheet` 菜单/预演（只填草稿）+ `AutomationServer+PromotionReplyTemplates` + 8 条桥端点（`/promotion/reply-templates|detail|save|delete|render|history|restore|clear-history`）；本地键 `promotion.replyTemplates`/`promotion.replyTemplateHistory`（40 模板/5 版/200 全局，坏 JSON 空+warning，不覆盖坏字节）；快照 `promotionreplytemplates` | `promotion-reply-templates` **41/41** | `promotion-interaction-evidence`、`promotion-platform-editors`、`promotion-agent` E98、`promotion-publication` 40/40 全过 |
| B-15（①） | `bd9d4109` | `FilterListCleanupCore/Service/Sheet/FixtureView` + `PrivacySettingsSection` 列表行 `Clean Up Rules` 入口 + `AutomationServer+FilterListCleanup`（`/filters/cleanup/preview|apply|clear-plan`）；5MB/200k 行、ABP 分类/选项白名单、只读预览、新 `.txt` 原子写/`.bak` 回滚、另存停用自定义列表不改原表/历史；快照 `filterlistcleanup` | `filter-list-cleanup` **34/34** | `filter-list-history` 20/20（见 §16.3）、`filter-lists-custom`、`filter-list-manifest` 全过 |
| A-15（②） | `3bea00d9` | `SkillEffectReportCore/Service/Sheet/FixtureView` + `AgentSkillsView` `Effect Report…` + `AutomationServer+SkillEffectReport`（`GET /skills/effect-report`、`POST .../export|verify`）；白名单报告/样本阈值 5/排序/永不输出 triggers/原文/会话 ID；导出 `SkillEffectReport-<UTC>/{report.json,report.md,manifest.json}` 只读 verify；快照 `skilleffectreport` | `skill-effect-report` **43/43** | `skill-history`、`skill-contract`、`skill-import-preflight`、`skill-tree-history`（单独 18/18）全过 |
| F-15（③） | `8fcdc9b2` | `DPPSelectorCandidateCore/Service/FixtureView` + Studio 诊断区 `Suggest Selectors`（Copy/Use 仅写草稿，不保存/安装/执行）+ `AutomationServer+DPPSelectorCandidates`（`POST /dpp/studio/selector-candidates`）；仅白名单属性、唯一可见、评分排序、≤12、只读扫描 2000 元素；快照 `dppselectorcandidates` | `dpp-selector-candidates` **30/30** | `dpp-studio-preview`、`dpp-studio-repair`、`dpp-studio-trial`、`dpp-studio-execution`、`dpp-selector-health` 全过 |
| W-16（④） | `b667eff8` | `WorkflowConfigHistoryCore/Store/Service/Sheet/FixtureView` + `WorkflowStore` 全部配置 mutator 前捕获/删除清历史/受控恢复 + `WorkflowPanel` `Config History…` + `AutomationServer+WorkflowConfigHistory`（`GET /workflows/config-history|detail`、`POST .../restore|clear`）；每工作流 5 版/全局 200/≤256KB，排除 webhook 密钥/运行态，恢复保留 id/createdAt/当前密钥、先存 before-restore、失败回滚；快照 `workflowconfighistory` | `workflow-config-history` **60/60** | `workflow-edit`、`workflow-flow`、`workflow-vars`、`workflow-webhook`、`workflow-hook-signing`、`workflow-failure` 全过 |
| V-16（⑤） | `816df1b3` | `VideoExportPresetPackageCore/Service/Sheet/FixtureView` + `VideoExportPresetStore.replacePresetsAtomically` + 编辑器 Pack 菜单入口 + `AutomationServer+VideoExportPresetPack`（`POST /video/export-presets/pack/export|preview|apply|verify`）；`desire-video-export-presets/1` 目录包/manifest，≤100/≤1MB，冲突策略 rename/skip/replace（内置名保护、confirmReplace、pack-changed），Store `.bak`+回读+回滚，旧 raw 兼容；快照 `videoexportpresetpack` | `video-export-preset-pack` **32/32** | `video-export-diagnosis`、`video-preview-lifecycle`、`video-project-pack`、`video-project-save-history` 全过 |
| I-15（⑥） | `d73209a3` | `ImageBatchEXIFRetryCore/Service/FixtureView` + `ImageBatchEXIFCore` manifest v2（optional operation/retryOfBatchID/attempts/files.retried/failures.code，v1 兼容）+ `ImageBatchEXIFSheet` `Retry N Failed…` + `AutomationServer+ImageBatchEXIFRetry`（`POST /image/batch/exif/retry`）；只重试失败源/唯一新输出/attempts≤10/manifest `.bak`+原子回读；快照 `imagebatchexifretry` | `image-batch-exif-retry` **21/21** | `image-batch-exif`、`image-batch-retry`、`image-export-integrity`、`image-object-preservation` 全过 |
| O-17（⑦） | `0f9feb25` | `OfficeCleanupCore/StoryCore/Service/Sheet/FixtureView` + `officeCleanupApply` 新增 `removeModernComments`；DOCX 全故事区（document/header/footer/footnote/endnote）批注与简单修订清理/聚合计数/回读；PPTX opt-in 删除 modernComment 部件+rels+Content_Types+p188 标记，未知结构 fail-closed，默认仍拒绝现代批注；`officefullcleanup` 快照，`OFFICE-SUPPORT` 同步 | `office-full-cleanup` **41/41** | `office-cleanup-copy`、`office-metadata-sanitize`、`office-preservation`、`office-source-conflict`、`office-backup-history` 全过 |

- **新定向 E2E 合计 302/302**（P-16 41 + B-15 34 + A-15 43 + F-15 30 + W-16 60 + V-16 32 + I-15 21 + O-17 41）。
- **harness**：`tests/run.sh` **9762/0**（较基线 9362 +400：八项 Core 新用例与本地化/What's New/路由/约定/定向登记静态门全过）；`check-routes` 1125 documented / 1187 dispatch；`targeted.json` 367 个改动面（+8）。
- **三语/What's New/CHANGELOG**：本地化 **10338** 键（+182；全量三语齐全，无死键，格式串 0 问题；修复省略号同符号碰撞保留单键）、What's New **50** 个版本记录最新 **0.9.44**（4 条三语亮点，覆盖 API/VideoPro 与八项）、CHANGELOG `[Unreleased]` 追加 8 条经 `scripts/changelog.py` + API/VideoPro 先行条目保留、未冻结；`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`、`README`/`ROADMAP`/`BACKLOG`/`AGENT-HISTORY` 已回填。
- **构建**：Debug **clean build 0 error / 0 warning**（`xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Debug clean build`）；首次全量编译 `AutomationServer.swift` 单文件耗时长属宿主性能，已用 `SWIFT_ENABLE_BATCH_MODE=NO` 并行编译完成；未改 Rust/未新增工具名/未改同步域。
- **回归**：相关定向回归 35 个面全过（33 面同实例批跑通过；`filter-list-history` 暴露 B-13 同秒历史排序 bug 修复后 20/20；`skill-tree-history` 暴露树历史 `treeVersions` 未按时间排序导致去重不确定、restore 前快照偶发重复/缺失，修复后连续复跑 18/18）。

### 16.2 发版前状态

- 八项新产物与 API 调试面板/VideoPro 独立页均在分支 `feat/v0.9.44`；用户说「发」后再按 `docs/VERSION-PLANNING.md` §5 调度：先 `scripts/release-gates.sh 0.9.44`（默认 Release 增量构建 + 冒烟）出闸门回执并提交，再 `scripts/release.sh 0.9.44`（创建/冻结 `release/v0.9.44`、双架构 Apple Development 签名构建上传、tag、回填）。
- 不新增 Agent 工具/同步域/后端/Rust 改动；不触 `/Applications/Desire.app`；各 E2E 仅用封闭 loopback/本地临时目录并清理。

### 16.3 实施中发现并修复的问题（与规划偏差记录）

- **I-15 桥路径对齐**：按 §7 契约使用 `POST /image/batch/exif/retry`；`docs/BRIDGE.md`/ep 与实际一致。
- **I-15 macOS 路径归一（真实 bug）**：测试/用户目录常见 `/var/folders/...` 与系统写入 manifest 的 `/private/var/folders/...` 混用；`source-outside-folder` 误拒并导致 v2 failures 重复。`ImageBatchEXIFRetryCore` 增加 `normalizedMacOSPath`（`/var`/`/tmp`/`/etc` ↔ `/private/*`，缺失叶子仍可判）用于合法性/去重匹配，写回保留原路径风格；`canonicalSource`、`validate`、`applyManifest` 共用。E2E 21/21、harness 9762/0。
- **B-13 过滤历史同秒排序（回归暴露）**：`FilterListHistoryCore.metaJSON` 原 `.iso8601` 截断亚秒，同一秒多次捕获时 `prune` 退化为随机 uuid 并列；改为写入小数秒 ISO8601（读取兼容旧无小数格式），`prune` 按完整 `capturedAt` 降序。`filter-list-history` 单独复跑 20/20。
- **A-09 技能树历史排序（回归暴露）**：`SkillHistoryStore.treeVersions(for:)` 原依赖目录枚举顺序，`snapshotTree` 用 `.first` 做同内容去重会随机命中/漏掉最新版本，导致恢复前快照偶发未新建；现将树版本按 `savedAt/id` 倒序并在 `restoreTree` 强制新建恢复前快照（常规写入仍同内容去重）。`skill-tree-history` 连续复跑 18/18。
- **本地化生成符号碰撞**：成对省略号键（`Clean Up Rules…`、`Export Preset Pack…`、`Import Preset Pack…`、`Verify Pack`）在 `GenerateStringSymbols` 失败；保留单键并替换引用（`Clean Up Rules`、`Export Preset Pack`、`Import Preset Pack`、`Verify Pack…`），删除多余键，本地化覆盖 10338 键通过。
- **编译接线修复**：W-16 `WorkflowStore` 三处 `capture(workflow:...)` 去掉多余 label；I-15 Service 内嵌 DTO 标 `nonisolated` 消除 ActorIsolatedCall 警告；测试脚本修正（P-16 重启捕获 `app_bundle` 与 f-string 占位符、A-15 失败健康键名 `failing-streak`、B-15 bad-case 期望码表、O-17 `all([...])`），产品断言未放宽。
- **先行项备注**：API 调试面板与 VideoPro 独立页的发版文案（What's New 0.9.44 首条）与 CHANGELOG 已覆盖；无额外同步/工具改动。

---

## 17. 发版记录（2026-12-20）

- 用户明确说「发」。`feat/v0.9.44`（`6613a36b`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.44` 在 main 提交回执 **`f35214a7`**（针对 `6613a36b`：`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped），回执提交后推送 main。
- `scripts/release.sh 0.9.44`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）创建并推送 `release/v0.9.44`，冻结提交 **`29969aca`**（全 SHA `29969aca7e0966664302e1714165a9356dde52e1`；版本 0.9.44 / 构建 **685**；CHANGELOG 冻结 + website zh/en/llms.txt/sitemap + pbxproj 同步；脚本内 `tests/run.sh` **9762/0**、本地化 **10338** 键（格式 1281 键 0 问题）、What's New **50** 条最新 0.9.44、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB07C4F1DC2A0403508874B6EBE6A98F04`，Team `F8JZTX6J52`）完成双架构 Release 构建（arm64/x86_64 各 **0 警告**）与签名/打包/上传/回验：arm64 `Desire-v0.9.44-macos-arm64.zip` **80,732,818 B** SHA-256 `7efe2ef9a506e3110add2238cbe73db0b5c80524db21f0c184b731dd5f9d05ea`；x86_64 `Desire-v0.9.44-macos-x86_64.zip` **84,924,054 B** SHA-256 `4943e94125e5fcf5da31d05f0c5bed626c4bbe04cda15388e970d8ec1b55978b`；`SHASUMS256.txt` **195 B** SHA-256 `26b4a2fc66a92167e994277cb5bbd5dd09f99f095d1d3cc9b878ebe2866ba923`；`rollout.json` **35 B** SHA-256 `84e90b46154c4d4141be3d46684e87313af20e04b9820f76a103bb9550ee0014`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。
- tag `v0.9.44` → `29969aca7e0966664302e1714165a9356dde52e1`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.44 ；`release/v0.9.44` 已 ff 合回 main 并推送；文档回填本文件 §16/§17、`docs/ROADMAP.md`/`docs/README.md`/`docs/ROADMAP-BACKLOG.md`/`docs/AGENT-HISTORY.md`（tag 仍指 `29969aca`）。
- 清理：已退出测试实例并清理隔离测试数据；`defaults delete me.siwi.Desire.automation`；确认用户 `me.siwi.Desire aiActiveProfileID` 与偏好文件时间未变；无残留 fake 端点/构建进程；未触碰 `/Applications/Desire.app`。
