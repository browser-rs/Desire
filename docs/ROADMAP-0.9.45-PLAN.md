# v0.9.45 规划稿（2026-12-20）—— 清得准 · 留得住 · 带得走

> **状态**：**已发版（2026-12-20，tag `v0.9.45` → `503b3702` / 构建 **686**；闸门回执 `66b0702d`；`release/v0.9.45` 已合回 main）**。八项均按 §0.3 默认与 §13 批次落地；**harness 10164/0、本地化 10495 键、What's New 51 条最新 0.9.45、八项定向 E2E 344/344、相关回归 35 面通过、Debug clean build 0 警告**；见 §16 实施记录与 §17 发版记录。
> **基线**：`main` / `cd615490`（v0.9.44 已发版：2026-12-20，tag `v0.9.44` → `29969aca` / 构建 **685**；闸门回执 `f35214a7`，harness **9762/0**，本地化 **10338** 键，What's New **50** 条最新 **0.9.44**，定向登记 **367** 面，八项新 E2E 302/302、相关回归 35 面，Debug clean build 0 警告，双架构 Release 各 0 警告；见 [ROADMAP-0.9.44-PLAN.md](ROADMAP-0.9.44-PLAN.md) §16/§17）。当前 `main` 无未发版先行提交。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) 候选池与 [IMPROVEMENT-ANALYSIS-2026-12-16.md](IMPROVEMENT-ANALYSIS-2026-12-16.md)、[ANALYSIS-THEMES-2026-12-16.md](ANALYSIS-THEMES-2026-12-16.md)、各主题分析报告、[OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md](OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md)/[OPERATIONS-SYSTEM-PLAN.md](OPERATIONS-SYSTEM-PLAN.md)。分析/候补文档只作取项辅助参考，不是事实结论或范围约束；2026-12-20 对 `main` `cd615490` 重新逐主题 grep/读码审计，选出并新登记候选 ID：B-16、A-16、F-16、W-17、V-17、I-16、O-18、P-17；未取的合理候选留在 §14.3 与候补池后续迭代逐步完善。
> **版本号规则**：0.9 段内按 patch 0.9.45 排；每个已验证条目独立 commit；不推送/不合 main/不发版直到用户明确说「发」。
> **主题**：八主题各 ≥1 新项：① **B-16** 清除浏览数据按范围（默认/档案/容器/Web App）与失败关闭 + ② **A-16** 记忆知识库导入预览、冲突/容量门禁与撤销 + ③ **F-16** DPP Studio 未保存草稿恢复与保存前差异/风险审查 + ④ **W-17** 视频批量逐项 manifest、失败补跑与取消 + ⑤ **V-17** 替换片段素材但保留时间与特效 + ⑥ **I-16** 分层崩溃草稿与按文档隔离草稿键 + ⑦ **O-18** PDF 工作台插入/追加页面并可撤销 + ⑧ **P-17** 运营业务台账本地导出/导入恢复包（P0 旗舰）。可选轨道 0 项（§10 明确盘点结论）。
> **核实先于规划**：已排除“看起来缺、实际已存在”的机制：`SiteDataScope` 已有默认/档案/容器/WebApp 解析与 Site Data 分范围删除（B-16 只修 Clear Browsing Data 的错配/失败回退，不重做 Site Data 列表）；`MemoryImport.parse`/`MemoryConflict` 向导/JSON 导出/`AgentMemoryStore` 导入已有（A-16 只补预览/容量门禁/原子导入/撤销，不改 Markdown 格式）；DPP Studio 字段/`saveDraft`/`DPPAdapterHistoryDiffCore`/`DPPAdapterHistoryStore` 已有（F-16 只补草稿持久化/恢复/保存前审查，不重做历史 diff 或 adapter 存储）；`VideoBatchStore` 已有批量 trim/concat/audio 与 job 记录（W-17 只补逐项 manifest/失败补跑/取消，不重做转码）；`VideoEditorStore` 的 `insertSource/insertTrimmed/relink` 与 `timeline` clip 字段已有（V-17 只补替换素材保留编辑，不重做时间线/导出）；`ImageEditorProjectManifest`/`restoreProject`/`ImageEditorDraft` 像素草稿已有（I-16 只升级草稿为结构化并隔离草稿键，不重做工程保存）；`PDFWorkbenchModel` 的 rotate/delete/move/extract/undo 与静态 merge 已有（O-18 只补工作台内插入页面并接入 undo，不重做批处理合并）；`PromotionStore` 九类业务台账与通用备份/Site 会话隔离已有（P-17 只补业务台账本地迁移包，不碰设备本地会话/密钥/身份历史，也不新增同步域）。
> **不做**：不新增/修改同步域与后端白名单（服务端 19 域不变）；不新增 Agent 工具名（`toolDefs` 保持 **351**，不改 `agent-eval.py` CASES/工具名夹具）；不新增 Rust 提取器/sidecar 命令；不触真实平台登录/发布/回复/自动审批/真实模型调用（所有 E2E 仅 loopback 夹具/本地样本）；不原地清理/覆盖/删除用户源文件、源工程、源文档、工作簿或订阅源；不重开 App Sandbox；不把账号导入变成自动登录/执行或自动绑定会话；不自动应用 DPP 草稿/不自动覆盖已安装适配器；不自动发版；不触碰 `/Applications/Desire.app`、不要求前台/授权窗/守屏。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-17** 运营业务台账本地导出/导入恢复包 | P0 旗舰，承接 `PromotionStore` 九类台账与 [OPERATIONS-ACCOUNT-SYSTEM.md](OPERATIONS-ACCOUNT-SYSTEM.md) 迁移语义 | M | `PromotionBusinessPackCore/Service/Sheet/FixtureView`：`promotion-business-pack/1` JSON 包含目标/帖子/账号/经验/互动/战役/提及源/实验/竞品源九类；排除设备本地会话/身份历史/发布回执/修订/模板/节奏/墓碑/竞品历史；导出临时写回读原子文件；导入只读预览 + planHash/10min + add-only 确认合并（不删改既有、不绑定会话/不自动登录/不执行）；桥/快照 |
| ① 浏览器基础 | **B-16** 清除浏览数据作用域化与失败关闭 | 承接 B-03/SiteDataScope/HistoryStore 分档案作用域 | S–M | `BrowsingDataClearCore/Service` + `PrivacySettingsSection` Sheet 接线：按 default/profile/container/webApp 解析目标 WebKit store；历史仅 default/profile 对齐清，容器/WebApp 明确跳过不误清；scope 消失/不存在 fail-closed（绝不回落 default）；共享会话 WebApp 警告；WebKit 清理完成状态诚实；`/privacy/clear` 可选 scope；测试/快照 |
| ② Agent 基础 | **A-16** 记忆知识库导入预览、冲突/容量门禁与撤销 | 承接 `MemoryImport.parse`/`MemoryConflict`/`AgentMemoryStore` 200 条上限 | M | `MemoryImportPlanCore` + Store 原子导入/撤销 + `MemoryImportPreviewSheet`：只读预览 new/nearDuplicate/needsReview/invalidScope、≤1MB/≤500 事实、占用容量 X/200 超限拒绝绝不静默淘汰旧事实；只导入 clean new（可选子集），先存 planHash/10min；一次保存、origin=import、pinned 保留、tombstone 一致；最近导入一层撤销；桥/快照 |
| ③ 融合 | **F-16** DPP Studio 未保存草稿恢复与保存前差异/风险审查 | 承接 `DPPStudioSheet` @State 编辑字段、`DPPAdapterHistoryDiffCore` 与 `DPPAdapterHistoryStore` | M | `DPPStudioDraftCore/Store/Service/Sheet/FixtureView`：每 Studio 上下文本地草稿（≤20/≤1MB/原子读写/损坏不阻塞）；防抖自动保存、重开恢复/丢弃、保存成功清草稿；复用历史 diff 生成对已安装适配器的保存前差异/风险清单，`base-changed` 标明底稿变化；绝不自动恢复覆盖/保存/启用/安装；桥/快照 |
| ④ 自动化 | **W-17** 视频批量逐项 manifest、失败补跑与取消 | 承接 `VideoBatchStore`、Office/Image 批处理 manifest 模式 | M | `VideoBatchManifestCore` + `VideoBatchStore` manifest/retry/cancel + `VideoBatchSummaryView`：trim/audio 逐项记录 source/output 相对路径、状态、错误码、attempts；失败项只补跑失败项，旧成功产物/源不变且唯一命名；concat 原子不补跑；终态取消保留已完成；断点/重启可读，桥/快照 |
| ⑤ VideoPro | **V-17** 替换片段素材但保留时间与特效 | 承接 `TimelineCore.Clip`、`VideoEditorStore`、多轨编辑器上下文菜单 | S–M | `VideoClipReplaceCore/Service`：选择本地可读媒体替换 clip 源；保留 clip ID/位置/时长/speed/淡入淡出/音量/包络/调色与 LUT/keyframes/遮罩/音频 FX/转场/混合/裁切/链接；仅更新 source、重算源长度是否足够、图像仍图规则、清反向/去闪烁等源派生字段并回执；一次 commit/一步 undo；源/旧素材只读；桥/快照 |
| ⑥ ImagePro | **I-16** 分层崩溃草稿与按文档隔离草稿键 | 承接现有 `ImageEditorDraft` 像素草稿、`ImageEditorProjectManifest`/`restoreProject` | M | `ImageEditorDraftCore` + 扩展 `ImageEditorDraft`/`ImageEditorSession`：草稿存储 manifest+图层/蒙版位图（原子目录+旧像素 PNG 回退）；恢复保留图层/文字/形状/调整/蒙版/裁切/滤镜而非拍平；草稿键按文件/工程/未命名会话 id 隔离；保存/放弃清两代草稿；源/工程不动；桥状态增量/快照 |
| ⑦ 办公能力 | **O-18** PDF 工作台插入/追加页面并可撤销 | 承接 O-16 清理、PDF 工作台 page ops/undo、静态 merge/extract | M | `PDFPageInsertCore` + `PDFWorkbenchModel` 页插入/撤销 + `PDFViewerView` 菜单/Sheet + Bridge：从本地 `.pdf` 选页（复用 `PageRangeParser`）插入到当前工作台目标页前后/末尾；替换/扩展未接线的 `.inserted` undo 记录；加密/锁定/同源/越界/超上限 fail-closed；保存前只改内存工作台、源 PDF 不动；桥 `pages/insert/undo`/快照 |

### 0.2 范围守卫与容量裁剪

- **必做**：八主题各一项（共 8 项，P-17 为 P0 旗舰）；每项 Foundation-only Core（或明确复用 Foundation-only 模块）进 harness、独立定向 E2E、相关回归、三语/AX、桥端点/快照、文档与 CHANGELOG；共享文件按项拆 hunk 独立提交。
- **容量不足裁剪顺序（固定、不半交）**：`O-18 → I-16 → V-17 → W-17 → F-16 → A-16 → B-16 → P-17`。P-17 除非第 0 天核验失败，否则不裁；被裁条目整项顺延到 §14.3 候补池并记录，不留下半截桥/半截 UI/半截导入/半截清理/半截撤销。
- **明确不做**：不改 `crates/`、PWA manifest、App Sandbox、同步域/19 域白名单、Agent 工具定义/工具名夹具/agent-eval；不做真实平台登录/发布/回复/模型自动生成；不删除/修改源文件、源工程、源文档、源订阅、源工作流、源 PDF、源工作簿、回复互动台账；不自动应用 F-16 草稿或自动启用适配器；不自动发送/发布/批复；不新增第二套队列/渲染/PDF 引擎/包格式。

### 0.3 已拍板/默认决策（未获回复按此执行）

- **D1（提交与范围，默认）**：八主题八项；每项一个独立 commit；共享文件（`AutomationServer.swift`、`AutomationServer+V0945Fixtures.swift`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、docs）按项拆 hunk；不推送/不发版直到「发」。
- **D2（P-17）**：本地 pack 文件 schema `promotion-business-pack/1`、`version:1`、`exportedAt/appVersion/counts/payload`；`payload` 仅九类业务台账集合（`goals/posts/accounts/lessons/interactions/campaigns/mentionSources/experiments/competitorSources`），按既有模型白名单字段序列化，不携带：`pendingDeletions`/墓碑、`competitorHistory`、`promotion.accountSessions.local` 设备会话绑定、`promotion.identityHistory` 身份观测历史、`promotion.cadence*`、`promotion.postRevisions`、`promotion.replyTemplates*`、`promotion.publication*`/attempts/receipts、本地分析报告/导出包、任何 Keychain/Cookie/secretRef/containerID/token。导出 `POST /promotion/business/export {directory}` 在 directory 写新 `PromotionBusiness-<UTC>.json`（临时写→回读字节/SHA-256→原子改名，不覆盖已有 `output-exists`，≤16MB、≤20,000 记录，单集合上限 goals 2,000/posts 5,000/accounts 1,000/lessons 2,000/interactions 5,000/campaigns 2,000/mentionSources 2,000/experiments 2,000/competitorSources 2,000）；导出前 pack 白名单禁键扫描（`secretRef/containerID/identitySelector/expectedIdentity/cookie/cookies/token/password/authorization/previousSecret/secretHint` 等，含嵌套）失败 `forbidden-field`；导出不返回记录原文，只返回路径/字节/SHA/计数。`POST /promotion/business/import/preview {path}` 只读校验 schema/caps/禁键/JSON/路径安全（非符号链接普通文件，≤16MB），返回 planID/expiresAt(10min)/planHash/newCounts/existingCounts/conflictCounts/warnings；`POST /promotion/business/import/apply {planID, planHash, confirm:true}` 重核文件 SHA 与当前台账指纹（变化 `stale-plan`/`pack-changed`），全量校验后 add-only 合并：既有 UUID 跳过不改不删，新增记录保留原 ID/字段/时间；不写墓碑、不触设备本机会话/密钥/历史，不自动登录或执行；持久化失败回滚内存九类数组并返回 `apply-failed`/`write-failed`；导入账号自然为 unbound（无 session 记录，现有 prepare/身份闸门拒绝）。`PromotionView` 入口与 `PromotionBusinessPackSheet`；快照 `promotionbusinesspack`；错误码 `invalid-input/not-found/invalid-json/unsupported-schema/pack-too-large/too-many-records/forbidden-field/corrupt-pack/output-exists/write-failed/verification-failed/invalid-plan/stale-plan/pack-changed/confirm-required/apply-failed`。
- **D3（B-16）**：`BrowsingDataClearCore` 定义范围字符串 `default` / `profile:<uuid>` / `container:<uuid>` / `webapp:<uuid>` 与解析/格式化/校验；`/privacy/clear` 省略 `scope` 默认当前 active scope（当前档案存在则 `profile:<active>`，否则 `default`；保持单默认档案环境旧行为，修复多档案下 WebKit 与历史错配）；`scope:"default"` 明确 default store + default history。Scope 不存在/已删除必须在任何删除前返回 `scope-unavailable`，绝不回落 `.default()`；容器/WebApp 无独立历史：`history:true` 返回 `historyCleared:false, historySkipped:"not-applicable"`（或 warning），绝不触碰默认/活动档案历史；WebApp `shareSession` 解析 default store 时加 `shared-session` warning 并在确认 UI 明示影响 default；WebKit 清理 `removeData(ofTypes:modifiedSince:)` 设 15s 超时，超时返回 `webDataCompleted:false` + `web-data-timeout` warning 不伪造完成；历史仅 default/profile 按现有 `HistoryStore` 分档案（active store 或新建 scoped store）执行清除并保持同步墓碑语义；scope 不在容器/WebApp 时不得调用 `SiteDataScope.dataStore` 的回退默认实现；并发保护 `clear-busy`；UI Scope picker + 确认不含糊 + AX；桥/快照 `browsingdataclear`；错误码 `invalid-scope/scope-unavailable/nothing-selected/clear-busy`（超时/共享会话为警告）。
- **D4（A-16）**：`MemoryImportPlanCore` 复用 `MemoryImport.parse` 结果：同一 active profile 现有事实按 `MemoryModels.normalizeFact`/`areNearDuplicates` 标 `duplicate`，按既有 `MemoryConflict.candidates` 标 `needsReview`（附相关 ID 数量，不自动合并/删除），按 `MemoryProvenanceCore` scope 校验收紧（无效标 `invalidScope` 不自动升级 global），其余 `new`；仅 `new` 可导入；最多 1MB Markdown/≤500 解析事实，preview 行≤200（`truncated` 标记）；容量上限沿用 200 条/档案，可用槽位 = max(0,200-existingFacts)，默认全选 new 超槽位返回 `cap-exceeded`（允许 UI 取消选择/显式 `selectedIndices` 少于等于槽位；绝不淘汰旧事实，不调用现有 `addFact` 逐条循环）；preview 内存 plan（≤8 个、10min、planHash = SHA-256(规范化新事实+现有同档案 ID/内容 hash+profileID+cap)）零写；apply 需 `planID/planHash/confirm:true`，按计划重新验证 archive 未变（else `stale-plan`），Store 新方法一次性插入所选 new、origin `import`、保留 pinned、保留 source/category/scope，单次保存；记录一层本地 undo（profileID、importID、imported facts ID/内容 hash/pinned 状态，键 `memory.importUndo` 本地不新增同步域）；undo 需 `confirm:true`，仅当最后导入属于当前 profile 且导入记录全部仍存在且内容 hash 与 pinned 状态未变才通过现有删除路径（写删除墓碑）一次性移除全部，否则 `undo-conflict` 零删改；`AgentMemoryView` 导入改为 preview Sheet（关闭时无写）；桥 `POST /memory/import/preview|apply|undo`；快照 `memoryimportpreview`；错误码 `invalid-input/not-found/too-large/empty-facts/invalid-plan/stale-plan/plan-expired/confirm-required/cap-exceeded/not-importable/undo-unavailable/undo-conflict/write-failed`。
- **D5（F-16）**：`DPPStudioDraftCore` schema `dpp-studio-draft/1`：草稿键由 `baseName|initialHost` 规范化哈希（空上下文用 `new`），`Draft` 包含 name/hostsRaw/pathPrefixesRaw/notes/protocolText/downloadEnabled/downloadText/baseName/baseFingerprint/updatedAt/contentHash；≤20 草稿、单个≤1MB、notes≤8KB、protocolText/downloadText≤400KB、字段校验复用 Studio 现有规则；Store 落本地 `StorageRoot/dpp-studio-drafts/<keyHash>.json`（临时写→回读校验→原子改名；损坏/超大草稿跳过并给 `loadWarning`，绝不阻塞 Studio 打开；超 20 按 updatedAt 裁旧）；Service 提供 load/list/save/discard/diff；diff 对已安装 base 复用 `DPPAdapterHistoryDiffCore.diff` 产出字段/风险，缺失/不可解析协议返回 `protocol-unreadable` 仅作为 UI 校验提示；`baseChanged` 表示当前安装适配器指纹 != 草稿 baseFingerprint（`base-changed` warning）；保存覆盖已安装适配器前必须打开 `DPPStudioDraftReviewSheet` 显示差异/风险并显式确认才调用既有 `adapters.saveDraft`（既有自动 history snapshot/保持禁用语义不变）；草稿自动保存绝不调用 saveDraft/适配器启用/安装/页面预览/健康写入；成功保存适配器后丢弃对应草稿；重开同上下文有差异草稿时显示恢复/丢弃 banner（不自动应用）；`previewAdapter`/fixture 模式禁用自动保存；桥 `GET /dpp/studio/drafts|detail`、`POST /dpp/studio/drafts/save|discard|diff`；快照 `dppstudiodraft`；错误码 `invalid-input/invalid-key/draft-not-found/draft-invalid/draft-too-large/too-many-drafts/protocol-unreadable/base-changed/store-failed`。
- **D6（W-17）**：`VideoBatchManifestCore` schema `version:1`，文件 `<outputDir>/manifest.json`（`.bak` 前一代；先临时写→回读校验→原子替换；≤5,000 条/≤1MB）；manifest `{version, mode:trim|audio|concat, options:{start?,end?,recursive,height?}, outputDirectoryName, items:[{id,sourceRelativePath,outputRelativePath?,state:pending|done|failed|cancelled|skipped,errorCode?,attempts,lastAttemptAt?}], concatOutputRelativePath?, createdAt, updatedAt}`；路径只允许相对源目录/输出目录的安全路径（无绝对/`..`/反斜杠/空项），done 必须有唯一 outputRelativePath，错误码固定 `source-missing|read-failed|render-failed|write-failed|cancelled|unknown`；源目录 = outputDir 父目录，manifest 不含绝对路径/媒体内容；`VideoBatchStore.start` 在循环前写 manifest、每项后原子更新；trim/audio 逐项重试仅 failed 项，输出唯一命名不覆盖已有 done（保留原 `-2/-3` 避让并记录实际 outputRelativePath）；失败重试新建 job 记录 `retryOf`/沿用原 `traceID`（`JobRecord`/`JobStore` 新增 Optional 字段或侧表，decodeIfPresent），不重跑 done，旧输出 SHA/mtime 不变，attempts 递增，全部成功/仍有失败均更新 manifest；concat 为原子操作，manifest 仅记录逐源失败/合并输出，retry 返回 `concat-not-retryable`；`cancel(jobID:)` 置取消标记并取消 Task、文件间检查，未开始项标 `cancelled`、已写成功输出保留、正在进行的单文件导出可完成；`JobControl.cancel` 加 `videoBatch` 分支；UI `JobDetailView` 用 `VideoBatchSummaryView` 展示 counts/manifest 路径/`Retry Failed (N)`/`Show Output`；桥 `POST /video/batch/retry {jobID}`、`GET /video/batch/manifest?jobID=`，DEBUG-only `/diag/video-batch/hold` 控制项间暂停；快照 `videobatchdetail`；错误码 `invalid-input/invalid-job/not-video-batch/job-active/manifest-missing/manifest-invalid/source-folder-mismatch/path-escape/concat-not-retryable/no-failed-items/manifest-write-failed/bad-manifest`。
- **D7（V-17）**：`VideoClipReplaceCore` 接收现有 `TimelineCore.Clip`、track kind 与本地新素材探针 `{url,duration,hasVideo,hasAudio,isStill}`；拒绝文字/无源 clip、缺失/不可读/零长/非媒体、源类型不匹配（audio track 需 hasAudio；video track 接受 video/still）、同源 URL（`same-source`）、新源长度不足（按 `sourceStart + duration * effectiveAverageSpeed` 校验，still 不受时长限制，`source-too-short`）；成功返回新 clip：保留 ID、start、duration、speed、speedRampTo、volume/fades/envelope、colorGrade/LUT、keyframes、mask、audioFX、chroma、blend、fit/crop、transitions、linkID、label（除非 `updateLabel:true` 用新文件名）；更新 sourceURL、仍图派生（`isStill` 如存在）、清空 `reversed` 与 `deflicker`（源派生），新源为图像时 `sourceStart=0`；Service 只探针本地规则文件（AVURLAsset/ImageIO，非 symlink，无网络），preview 只读，apply 重新解析 session/file/clip 再 commit 一次（一步 undo）；若新素材未在媒体池则加入，不删除旧素材/不改任何源文件；UI clip 上下文菜单 `Replace Media…`（有 sourceURL 的 clip）→ 选择文件 + `VideoClipReplaceSheet` 确认旧/新源、时长校验、保留字段/清除字段、可选更新标签；AX `video.clip.replace`；桥 `POST /video/project/clips/replace/preview|apply`（目标 session/file + clip + path + updateLabel?/confirm?；apply 需 confirm? 或 preview planID? 为简单起见 preview 无副作用、apply 需 `confirm:true` 并重验文件）；快照 `videoclipreplace`；错误码 `invalid-input/no-session/clip-not-found/unsupported-clip/source-missing/source-unreadable/not-media/kind-mismatch/source-too-short/same-source/confirm-required/commit-failed`。
- **D8（I-16）**：新增 `ImageEditorDraftCore` 定义草稿结构 `version:1/sourceKey/savedAt/manifest/bitmapFiles/maskFiles`；目录 `StorageRoot/ImageEditorDrafts/<hash>.draft/` 内 `draft.json` + `layers/<uuid>.png` + `masks/<uuid>.png`（temp 目录→逐文件写/回读校验→原子改名；仅普通文件、无路径逃逸、无符号链接；≤120 图层并沿用 `LayerSourceCore.maxProjectBytes` 总字节/单文件限制；manifest 校验复用工程规则并校验 bitmap/mask 与 `hasBitmap/hasMask` 一致、crop/文字/形状/调整/滤镜/蒙版字段完整）；旧 `<hash>.png` 像素草稿保持可读回退（结构化损坏/超限时回退像素并提示 `draft-fallback-pixel`，绝不阻止编辑）；`draftSourceKey` = `fileURL?.path ?? projectURL?.path ?? "untitled-\(sessionID.uuidString)"`（同文件/工程稳定；两个未命名会话互不覆盖）；`scheduleDraftSave` 在主 actor 捕获完整快照（manifest+图层/蒙版 CGImage）再 detached 写，先结构化失败则写像素兜底；`restoreDraft` 优先结构化 → `restoreProject`（保留图层/蒙版/文字/形状/调整/滤镜/crop，标记 dirty），无/坏则旧像素 `reset` 并提示；`loadFile`/`init(fileURL)` 同文档 key；`saveInPlace`/`saveProject`/`revertToSaved`/`discard` 清除结构化+旧像素两代草稿；源文件与工程文件不变；桥 `/image/edit action:"draft"` 的 `save/restore/status/discard` 扩展返回 `structured/layers/kind`（兼容旧键），文档同步；快照 `imagelayereddraft`；错误/提示码 `draft-invalid/draft-too-large/draft-fallback-pixel/draft-write-failed`。
- **D9（O-18）**：`PDFPageInsertCore` 用 `PageRangeParser.parse(spec, pageCount: sourcePageCount)`（空/缺省 = 全部源页，非法 `invalid-range`），校验 goal：target 页数 1..2,000、source 页数 ≥1、选中页数 ≤300、结果 ≤2,000、`at` 1-based 插入槽位 1..(targetCount+1)（缺省 targetCount+1 末尾；`at=index+1` 表示插到当前第 index 页之前，`index+2` 表示其后），源/目标同路径 `same-source`；Service 在工作台解析当前 open PDF/model（无打开 `no-open-pdf`），通过 PDFKit 加载源（加密/锁定拒绝 `encrypted-or-locked`）、选页并以源文档存活保证插入页有效；`PDFWorkbenchModel.insertPages(from:spec:at:)` 按顺序插入，更新 `pageUndoStack` 为多页插入记录（替换死 `case inserted(page:index:)` 或新增 `.insertedPages(count:index:)`），`undoPageOperation` 删除该段页、夹紧 `pageIndex`、失效缩略图、`markChanged()`；保存前仅改内存，`save(to:)` 沿用现有路径（源 PDF 不被自动修改）；`PDFViewerView.pageMenu` 加 `Insert Pages from PDF…` + `PDFPageInsertSheet`（范围/位置/预览将插入页数/确认，AX `pdf.page.insert`）；Bridge 在现有 PDF 路由附近新增 `GET /pdf/pages`（pageCount/pageIndex/canUndo/hasUnsavedChanges）、`POST /pdf/pages/insert {source,spec?,at?,save?}`（`save:true` 走现有保存路径）、`POST /pdf/pages/undo`（要求有页可撤销）；快照 `pdfpageinsert`；错误码 `invalid-input/no-open-pdf/not-found/unsupported-type/encrypted-or-locked/same-source/invalid-range/invalid-index/too-many-pages/result-too-large/write-failed/no-undo/verification-failed`。
- **D10（验证与发版）**：每项实现时跑自身 harness/定向 E2E/相关回归；不每项跑 190/agent-eval（不触达会话循环/审批/WebView 容器/启动路径）；用户说「发」后按 `VERSION-PLANNING.md` §5 走 release 分支/闸门/本地双架构签名。所有新桥端点 `ep(...)` 文档 + `docs/BRIDGE.md` + `tests/targeted.json` + 三语/AX/固定快照 fixture；不新增工具名/不新增 Rust/不新增同步域。

### 0.4 开放问题（不阻塞按默认开工）

1. P-17 pack 是否加密（默认不加密明文 JSON，UI/导出回执明确提示含本地互动/草稿/指标文本；加密留后续 password pack，不阻断本版）；是否允许导入覆盖已有（默认 add-only，无 replace 模式）；是否包含 campaign 本地素材路径（默认按模型字段保留路径字符串但素材文件不打包，预览提示重挂）。
2. B-16 Clear Browsing Data 对 `clearHistory` 在容器/WebApp scope（默认跳过并返回 `historySkipped:not-applicable`，不擅自清默认历史）；`/privacy/clear` 省略 scope 默认当前 active profile 是否符合旧调用方（default 单档案环境等价；多档案修正错配意图，已在文档说明）；WebApp `shareSession` 默认允许清 default store 但带警告，若用户希望直接拒绝可在 UI 确认前取消。
3. A-16 记忆导入是否自动处理冲突（默认绝不自动合并/删除，`needsReview` 跳过并在预览说明用现有冲突向导处理）；是否允许手动勾选 subset（默认允许 `selectedIndices`，但只接受 clean new；默认全选 new 超容量拒绝）。
4. F-16 Studio 草稿是否同时恢复 `verifiedAtStamp/downloadMeasured`（默认只恢复可编辑字段、不恢复验证时间戳以免伪造验证；仍要求重新验证）；新适配器/模板上下文草稿键是否按 baseName+initialHost（默认是；多个新草稿不同 host 可分）；是否自动恢复草稿（默认需用户点 Resume，绝不自动覆盖表单）。
5. W-17 manifest 是否保存原始绝对 folder（默认不保存，源目录固定解析为输出目录父目录，移动输出目录后 retry 明确 `source-folder-mismatch`）；失败项重试是否复用原输出目录（默认复用并保留 done；新 job 记录 retryOf/traceID）；concat 失败是否允许重跑整份（默认 retry 接口拒绝 `concat-not-retryable`，用户仍可重新发起 `/video/batch`）。
6. V-17 替换素材是否允许视频→图片/图片→视频（默认允许，时长/静帧规则明示）；是否保留 `sourceStart`（默认视频/音频保留，新源为静帧归零）；是否自动更新 clip label（默认不，UI 勾选）。
7. I-16 结构化草稿是否包含 undo 栈/选择态（默认不包含；只保留图层/蒙版/工程可恢复结构；旧像素草稿仍兼容）；大图结构化保存时机（默认沿用现有 3s/20s 防抖与后台写，超限回退像素，不阻塞主线程）。
8. O-18 插入页面是否支持跨文档表单/批注复制（默认 PDFKit 原 page 插入保留其内容，保存后独立回读验证；不承诺跨文档链接/书签重映射）；是否允许覆盖保存（沿用现有 PDF 保存语义，插入本身不自动保存；桥 `save:true` 仅对明确调用者）。

---

## 1. ⑧ 运营 P-17：运营业务台账本地导出/导入恢复包（P0 旗舰，M）

### 1.1 用户场景

用户在旧 Mac 上积累了运营目标、帖子草稿/已发布记录、账号台账、战役与 Runbook、经验、互动台账、指标历史、竞品/提及来源；换机、重装或做离线备份时，希望把“业务台账”整包带走并在新机恢复查看/继续编辑。今日通用备份不包含运营数据，运营页也没有台账导出/导入；用户只能手工重建。导入的业务账号应是 **unbound** 台账记录，不能因为恢复数据而自动登录、绑定容器或发布任何内容。

### 1.2 现状依据（2026-12-20 `main` `cd615490` 复核）

- **已设计未实现（EXISTS 文档 / MISSING 实现）**：`docs/OPERATIONS-ACCOUNT-SYSTEM.md:89` 明确目标“导出业务资料剥 secretRef 和本地 containerID；导入保留台账但标 unbound，不自动登录/执行”；`:43` 定义 `unbound 本机未配置会话`；文档中无对应实现。
- **台账真相 = `PromotionStore`（EXISTS）**：`Features/Promotion/PromotionStore.swift:36-45` 定义九类业务台账键 `promotion.goals/posts/accounts/lessons/interactions/campaigns/mentionSources/experiments/competitorSources`（另有 `promotion.deletions` 墓碑）；`:47-72` 逐键加载；`:769-777` 实验决策只改台账。模型分散在 `PromotionGoal.swift`、`PromotionPost.swift`、`PromotionAccount.swift`（由 `PromotionAccountSessionSheet.swift` 等引用）、`PromotionCampaign.swift`、`PromotionExperiment.swift`、`PromotionInteraction.swift`、`PromotionLesson.swift` 等。
- **设备本地/非业务数据必须排除（EXISTS）**：账号会话 `PromotionAccountSessionStore.swift:9`（`promotion.accountSessions.local`）、身份观测历史 `PromotionIdentityHistoryStore.swift:11`、节奏 `PromotionCadenceStore.swift:38`、帖子修订 `PromotionPostRevisionStore.swift:12-15`、回复模板 `PromotionReplyTemplateStore.swift:14-15`、发布尝试 `PromotionPublicationStore.swift:15`、竞品变化历史 `competitorHistory`（`PromotionStore.swift` 同处加载，独立文件，不进 promotion 同步）。钥匙串密钥/容器绑定/会话 Cookie 不在 `PromotionAccount` 可序列化业务字段内。
- **通用备份不含运营域（EXISTS）**：`Features/Settings/BackupArchive.swift:20-39` `Domain` 白名单仅 settings/bookmarks/history/…/workflows/feeds/formProfiles 等，无 promotion；`BackupService.swift:57-171` 组装无 promotion 键；`App/AutomationServer.swift:550` `/backup/export` 明确列出不含运营数据。
- **桥/UI 缺迁移入口（MISSING）**：`AutomationServer.swift` 的 promotion 端点块只有 `/promotion/publications/audit/*`、`/promotion/reports/*` 等报告/审计导出，grep `promotion/business` 0 命中；`PromotionView` 无导入/导出业务台账入口；`PromotionBusinessPack*` 无实现。

### 1.3 设计契约

- **Core（Foundation-only）** `Features/Promotion/PromotionBusinessPackCore.swift`：
  - 顶层 `BusinessPack { schema: "promotion-business-pack/1", version: 1, exportedAt: String(ISO8601 小数秒), appVersion: String, counts: [Collection: Int], payload: Payload, sha256? }`；文件本身 SHA-256 由落盘/导入计算，不放入 payload 自校验回路；`payload` 严格九键 `goals, posts, accounts, lessons, interactions, campaigns, mentionSources, experiments, competitorSources`，各为原模型 Codable 字段的白名单镜像（导出时用模型编码 → 白名单 DTO？实现可给九类 Codable 集合做 `Codable` 专用 DTO/直接编码模型但显式字段清单检查；字段不得包含墓碑/本地会话/身份历史/修订/模板/发布尝试/密码/令牌/`secretRef`/`containerID`/`identitySelector`/`expectedIdentity`）。
  - 白名单外键与任何深度禁键（`pendingDeletions`, `secretRef`, `containerID`, `identitySelector`, `expectedIdentity`, `cookie/cookies`, `token`, `password`, `authorization`, `previousSecret`, `secretHint`, `session` 绑定对象等）→ `forbidden-field`；最大嵌套深度 16、单字符串 500k 字节、总文件 16MB、总记录 20,000、集合上限 goals 2,000、posts 5,000、accounts 1,000、lessons 2,000、interactions 5,000、campaigns 2,000、mentionSources 2,000、experiments 2,000、competitorSources 2,000（超限 `pack-too-large`/`too-many-records`）。重复 UUID（同集合内）`corrupt-pack`。
  - `Hash/Canonical`：`canonicalJSON` 排序键；`planHash = sha256(canonical({packSHA256, existingFingerprint, counts, version}))`；`existingFingerprint = sha256(sorted("\(collection):\(id)") for existing records)`，确保预览后台账变更即 stale。跨集合引用（post.accountID/goalID/campaignID 等）若指向包内/现有均不存在 → 预览 `danglingReferences` 计数 warning，不阻断 add-only 导入（原记录保留）。
  - 纯函数：`validate(packData, existingCounts)`、`preview(packData, existingLedger)`、`mergeAddOnly(payload, into existing)`、`encode(payload)`。
- **Store**：`PromotionStore` 新增只读快照与受控导入方法（或 `PromotionStore+BusinessPack.swift`）：`businessPackSnapshot()` 生成九类数组副本/编码数据；`applyBusinessImport(_ payload:, profile? no profile isolation at ledger) -> Result<ImportOutcome, ImportError>` 在一次主 actor 临界区按 UUID add-only 合并九类数组（现有 ID 保留原对象原顺序；新增按包顺序追加），`save` 仅写发生变化的键，绝不触碰 `pendingDeletions`、`competitorHistory`、设备本地 Store；失败时恢复九类数组旧值并尝试保存旧值。不得创建 `PromotionAccountSession` 条目；导入记录不追加删除墓碑。
- **Service** `Features/Promotion/PromotionBusinessPackService.swift` (`@MainActor`)：
  - `export(directory:) -> Result<Receipt, Failure>`：解析/展开目录，拒绝非目录/符号链接父目录/不存在；目标新文件 `PromotionBusiness-<UTC>.json`（UTC `yyyyMMdd-HHmmss`，若存在则不覆盖返回 `output-exists`，不自动改名避免重复导出歧义；调用方可换目录/时刻重试）；临时文件同目录 `.tmp-<uuid>` 写入、读回字节相等、SHA-256 与长度校验后原子改名；Receipt `{path, bytes, sha256, counts, total}`（不含原文）。导出前扫描禁键，不写日志正文。
  - `previewImport(path:) -> Result<Preview, Failure>`：路径拒绝空/相对? 允许绝对本地路径；解析 `~`，拒绝非普通/符号链接/缺失/目录/超大；读取≤16MB、JSON 解析、schema/version/caps/禁键/记录解码；与当前台账计算 existing/conflict/new counts（无记录内容回显）；生成 `planID: UUID`, `createdAt`, `expiresAt=+600s`, `planHash`, counts, warnings（`dangling-references`, `local-assets-not-included`, `accounts-import-unbound`）；内存计划表最多 8 个（FIFO 淘汰/过期清理），不写磁盘/不改台账。预览返回 `Preview` 不含原记录正文/密钥。
  - `applyImport(planID:, planHash:, confirm:) -> Result<Receipt, Failure>`：要求 `confirm == true`；计划存在且未过期；重新读 path 并验证 SHA-256 与原预览一致（变化 `pack-changed`），当前台账 `existingFingerprint` 与 plan 一致（变化 `stale-plan`）；再次白名单校验/解码；`mergeAddOnly`；一次性调用 Store；返回 added（每集合与总）、skippedExisting、warnings、total；不触发任何网络/登录/发布；错误路径零写或 Store 回滚。
  - 计划清理：`clearPlans` 仅测试/内存清空；不持久化 plan。
- **桥** `App/AutomationServer+PromotionBusinessPack.swift` + `AutomationServer.swift` ep/route：
  - `POST /promotion/business/export {directory}` → `{ok:true, path, bytes, sha256, counts, total}` 或 `{ok:false, code, error:"Error: <code>"}`。
  - `POST /promotion/business/import/preview {path}` → `{ok:true, planID, planHash, createdAt, expiresAt, bytes, sha256, exportedAt, appVersion, counts, newCounts, existingCounts, conflictCounts, warnings}`（不含记录正文）。
  - `POST /promotion/business/import/apply {planID, planHash, confirm:true}` → `{ok:true, added, skippedExisting, totalAdded, totalSkipped, warnings}`。
- **UI** `Features/Promotion/PromotionBusinessPackSheet.swift` + 编辑 `PromotionView.swift` 头部/工具栏入口（“Export Operations Data…” / “Import Operations Data…”），`PromotionBusinessPackFixtureView.swift` 固定导入预览数据；导出显示保存位置/字节/SHA/九类计数与“包含本地运营台账文本、未加密、请妥善保管”警示；导入选择文件后展示每集合新/已存在计数、禁键/悬空引用/素材路径未打包提示、“仅新增不覆盖/不删除；账号导入为 unbound，不自动登录/绑定会话；设备本地会话/身份历史/发布回执/修订/模板不包含”说明，Confirm 按钮启用条件 `confirm` + 计划有效 + `totalNew>0`（0 new 显示无可导入仍可取消）；导入成功显示新增/跳过计数。AX：`ops.businessPack.export`, `ops.businessPack.import`, `ops.businessPack.import.preview`, `ops.businessPack.import.apply`, `ops.businessPack.sheet`。三语键新增；快照 `promotionbusinesspack`。
- **错误码固定**：`invalid-input`, `not-found`, `invalid-json`, `unsupported-schema`, `pack-too-large`, `too-many-records`, `forbidden-field`, `corrupt-pack`, `output-exists`, `write-failed`, `verification-failed`, `invalid-plan`, `stale-plan`, `pack-changed`, `confirm-required`, `apply-failed`。
- **兼容/边界**：不改现有 `Promotion*` Codable 字段与同步键；导入新增记录保留 UUID/时间戳；既有记录、删除墓碑、账号会话、身份历史、节奏、修订、模板、发布尝试、竞品历史、报告与导出包全部不动；无新同步域/无新 Agent 工具名；把私有台账导出为普通 JSON，明确告警不自动加密，用户可放到安全位置/删除。

### 1.4 状态机、真值表与错误码

| 触发 | 前置状态 | 输出 | 副作用 |
|---|---|---|---|
| export 调目录有效且目标不存在 | idle | 写 temp→readback→rename→receipt | 仅新文件 |
| 目标已存在 | 任意 | `output-exists` | 零写 |
| 写/读回/SHA 不一致 | 写入中 | `write-failed`/`verification-failed`，删 temp | 无目标留痕 |
| preview 文件合法、台账当前 | idle | planID/hash/counts/warnings | 仅内存 plan |
| preview 损坏/超限/禁键 | 任意 | 对应 code，清临时读缓冲 | 零写 |
| apply 无 confirm | 已预览 | `confirm-required` | 零写，plan 保留 |
| apply plan 过期/未知 | 已预览 | `plan-expired`/`invalid-plan` | 零写 |
| apply 台账或文件变化 | 已预览 | `stale-plan`/`pack-changed` | 零写 |
| apply 校验通过 | 已预览、台账未变 | add-only 合并、单次保存、receipt | 只新增缺失 UUID；不改设备本地/墓碑 |
| apply 保存/校验失败 | 已预览 | `apply-failed`/`write-failed`，Store 回滚旧九类数组 | 零业务变化（尽力回滚） |
| 导入重复 UUID 在台账已有/包内重复 | preview | 台账已存在 → skippedExisting；包内重复 → `corrupt-pack` | 零写 |

### 1.5 UI 线框（文字）

```
PromotionView header:  [ … ]  → Export Operations Data…
                              → Import Operations Data…

┌─ Import Operations Data ───────────────────────────────┐
│ File: /tmp/PromotionBusiness-20261220-101500.json      │
│ Exported: 2026-12-20 …   App: 0.9.44   12.4 KB         │
│ 新增: 目标 2 · 帖子 5 · 账号 1 · …  已存在(跳过): 3     │
│ ⚠ 悬空引用 1 · 本地素材文件未打包，路径可能需重挂         │
│ 仅新增，不覆盖/不删除；账号导入为 unbound，不自动登录。  │
│ 不包含设备本地会话/Cookie/身份历史/发布回执/修订/模板。  │
│ [Cancel]                                  [Confirm Import]│
└─────────────────────────────────────────────────────────┘
```

### 1.6 性能与安全预算

- 导出 20k 记录/16MB 规模：主 actor 仅取模型快照/数组副本，人工冻结不写盘；编码、SHA、写盘、回读在后台 detached 任务，主线程单次暂停预算 ≤100ms；导出失败清理 temp；JSON 采用 `JSONEncoder` + 排序键，不经 `JSONSerialization` 标量路径。
- 安全：禁键扫描覆盖所有嵌套键名（大小写不敏感/分隔符归一），绝不序列化 `secretRef/containerID/identitySelector/expectedIdentity` 等；服务不访问 Keychain、不读取或创建 `PromotionAccountSession`；不发送网络请求；明文 pack 警示；日志仅路径/字节/计数/hash，绝不含记录正文/账号 handle 以外的敏感值？handle 是业务字段，不写日志。
- 兼容：旧本地数据不变；JSON 可选字段/缺字段解码容错由现有模型 Codable 承担，Core 对未知顶层/集合键拒绝 `unsupported-schema`/`invalid-json`；`exportedAt` 使用当前 ISO8601 小数秒（避免仅秒并列）。

### 1.7 实现拆解与验收矩阵

- 文件：`Features/Promotion/PromotionBusinessPackCore.swift`（Foundation-only，新进 `tests/run.sh`）；`PromotionBusinessPackService.swift`；`PromotionBusinessPackSheet.swift`；`PromotionBusinessPackFixtureView.swift`；`PromotionStore.swift`（或扩展）；`PromotionView.swift` 入口；`App/AutomationServer+PromotionBusinessPack.swift`；共享 `AutomationServer.swift` ep/case/snapshot token、`AutomationServer+V0945Fixtures.swift`、`Localizable.xcstrings`、`tests/v0945_promotion_business_pack_harness.swift`、`tests/promotion-business-pack-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`。
- **Harness ≥25**：schema/九集合完整 roundtrip（含旧可选字段）；禁键顶层+深层+变体；墓碑/本地键不出现；上限（16MB/20k/每集合/字符串/深度）拒绝；重复 UUID；canonical/hash稳定；preview existing/new/conflict 计数、禁键、dangling warning；planHash 对台账变化敏感；merge add-only 保留既有对象/顺序/不改墓碑；新账号无 session/unbound 语义（Core 层结构不含 session 字段）；导出字节编码去重确定性。
- **定向 E2E（`promotion-business-pack` ≥20）**：封闭实例 seed goal/post/account(+session? 不绑定)/campaign/lesson/interaction/mentionSource/competitorSource/experiment via 现有桥；种子设备本地 session/identity/cadence/revision/template/publication 并确认导出 JSON 无这些键；导出文件校验 SHA/计数/源台账不变；在实例注入/添加冲突 ID + 新记录（或修改目标状态），preview 显示 counts/warnings、零 Store 变更；apply 无 confirm 拒绝；篡改 pack/过期/planHash 变 → `pack-changed`/`stale-plan` 零写；confirm apply 新增/跳过准确、既有未动、设备本地未动、账号 unbound（`/promotion/accounts/sessions` 无新增、prepare 拒绝）；重启台账持久化；`/tmp` snapshot `promotionbusinesspack`；回归 `promotion-accounts`、`promotion-sessions`、`promotion-metrics-provenance`、`promotion-publication`、`promotion-post-revisions`（按 targeted 登记名执行）。
- **Day-0 Go/No-Go**：先确认 `PromotionStore` 九类对象可无损编码/解码、设备本地独立键定位、generic backup 不覆盖；构造含 1 goal/1 post/账号/互动的 3 记录 pack 跑 Core roundtrip+merge 与真实 export→preview→apply。若无法隔离会话/密钥或合并失败不能回滚 → 不半交，整项顺延并记录。

### 1.8 风险与回退

- **隐私**：pack 含草稿/互动/账号等本地文本且明文；明示警示，后续可加密；日志/回执无正文。**误覆盖**：默认 add-only、无 replace；变更检测 planHash/packSHA；失败回滚。**账号误认**：未新增 session 绑定；现有 prepare/身份 gate 仍拒；UI 明确 unbound。**持久化部分失败**：一次 Store 方法中先保存变化键并在失败时恢复旧数组/旧值；测试注入失败路径（可测试钩子或 Core 模拟）；若 Store 写入为防抖异步无法立即报错，则 Service 在调用后校验内存与磁盘回读（或强制 `DiskStore.flushSync`? 以现有模式为准）并在失败回滚，文档写清“本地持久化完成口径”。**回退**：无需新 schema/同步域；后续删除 pack 不影响现有台账；无网络副作用。

---

## 2. ① 浏览器 B-16：清除浏览数据作用域化（profile/container/Web App）与失败关闭（S–M）

### 2.1 用户场景

用户有 Work/Personal 档案、隔离容器或 Web App，在 Work 档案下打开 Settings → Privacy → Clear Browsing Data，勾选 Cookie/缓存/存储与历史并清除。今日 WebKit 数据总是从 `WKWebsiteDataStore.default()` 清除，但历史却按当前活动档案清；结果清错存储，默认档案与 Work 档案的敏感数据都未按用户选择处理。用户需要明确的 Scope 选择器与确认，不存在/已删除的 scope 必须失败关闭，不能悄悄回退到 Default。

### 2.2 现状依据（2026-12-20 `main` `cd615490` 复核）

- **Clear Browsing Data 错配（EXISTS/PARTIAL）**：`Features/Settings/PrivacySettingsSection.swift:386-409` `clearBrowsingData()` 集合 WebKit types 后固定 `WKWebsiteDataStore.default().removeData(...)`（:401）；历史走注入的 `historyStore`（:402-407，活动档案的 `historyStore`，`AppState.swift:142,187`）；UI 只有时间范围/类型开关/通用确认（`PrivacySettingsSection.swift:258-360`），无 scope picker。
- **Scope 与历史能力已存在（EXISTS）**：`Features/Privacy/SiteDataManager.swift:18-87` `SiteDataScope {defaultStore, profile(UUID), container(UUID), webApp(UUID)}`、parse/format、`dataStore`、`allScopes()`；但 `dataStore` 对已删除 profile/container/webApp 回退 `.default()`（:47-61），`ProfileStore.dataStore(for:)` 对未知 ID 回退 default（`ProfileStore.swift:94-100`），`ContainerStore.dataStore(for:)` 未知返回 nil（`ContainerStore.swift:31-36`），`WebAppStore.dataStore(for:)` 共享会话返回 default（`WebAppStore.swift:143-150`）。`SiteDataSection` 已用 scope picker 做单 host site data 显示/删除（`PrivacySettingsSection.swift:449-469,557-571`）。`HistoryStore.swift:14-21,315-322` 每 profile 键 `history` / `history.<uuid>`，`:198-251` remove/clear；桥 `/privacy/clear` `AutomationServer.swift:6278-6311`（文档 `:1293`）同样无 scope；`/privacy/clear-site`（:6272-6276）仍 default-only。
- **不计入重复**：B-03 PrivacyScope 矩阵是“哪些控件影响哪些 WebView/开关时机”，不是清除动作的目标 store；Site Data 的 scope picker 是 per-host 列表，B-16 只修 Clear Browsing Data 的目标作用域、历史对齐和 fail-closed。

### 2.3 设计契约

- **Core（Foundation-only）** `Features/Privacy/BrowsingDataClearCore.swift`：
  - `Scope: Equatable, Hashable, Codable, Sendable { case defaultStore, profile(UUID), container(UUID), webApp(UUID) }`；`parse(_ raw: String) -> Scope?` 接受 `default`、`profile:<uuid>`、`container:<uuid>`、`webapp:<uuid>`（UUID 大小写归一）；`rawValue` 反向；`title`/`isHistoryCapable`（仅 default/profile）；`allScopes(activeProfileID:profiles:containers:webApps)` 可留在 UI/Service 以读取 Store。
  - `Request { scope: Scope, cookies: Bool, cache: Bool, storage: Bool, history: Bool, range: Range }`；`Range { lastHour, today, allTime }`（`since(now:calendar:)` 与现有 `PermissionMatrix.ClearRange` 一致，Service/UI 映射；`allTime` nil）；`Plan { webKitTypes:[String], historyTarget: HistoryTarget(.defaultStore|.profile(UUID)|.none), warnings:[String], clearsAnything: Bool }`；`historySkipped("not-applicable")` for container/webApp；`shared-session` warning flag for webApp if passed `sharedSession`。`empty` 全部 false / WebKit types empty & history false → `nothing-selected`。
  - `classify(scope, flags, range, webAppShareSession:)` pure truth table；scope 有效性与 Store 存在性由 Service 在执行前解析（Core 提供 `requiresHistorySkip`/`scopeString`）。
- **Service** `Features/Privacy/BrowsingDataClearService.swift` (`@MainActor`)：
  - `resolveTarget(scope) -> Result<Target, Failure>` **先于任何 mutation**：
    - `.defaultStore` → `WKWebsiteDataStore.default()`，history scope `default`；
    - `.profile(id)` → `ProfileStore.shared.profiles.contains(id)` else `scope-unavailable`；`ProfileStore.shared.dataStore(for: id)` (existing profile); history target profile id；
    - `.container(id)` → `ContainerStore.shared.containers.contains(id)` else `scope-unavailable`；`ContainerStore.shared.dataStore(for: id)` 必须非 nil else `scope-unavailable`；history `.none` + `historySkipped: not-applicable`；
    - `.webApp(id)` → `WebAppStore.shared.apps.first(id)` else `scope-unavailable`；`app.shareSession` → warning `shared-session` 且 `WebAppStore.shared.dataStore(for: app)` (will be default); history `.none` + skip；never use `SiteDataScope.dataStore` fallback for absent entities.
  - `clear(request, activeProfileID:) async -> Result<Receipt, Failure>`：`isClearing` guard `clear-busy`；resolveTarget；`webKitTypes` if nonempty call `removeData(ofTypes:modifiedSince:)` bridged to async with 15s timeout; timeout/callback no response → `webDataCompleted=false` + warning `web-data-timeout` (never fake true; continue/report); history if requested and target `.defaultStore`/`.profile(id)`: compute `since` from range; use `AppState.live?.historyStore` when target matches active history scope (default profile? if active profileID == target profile id or default store and active profileID nil/default?) otherwise instantiate `HistoryStore` scoped (`applyScope(profileID:)` matching existing pattern) and call `removeAll(after:)` / `clearAll()`; refresh active store if touched; container/webapp never touch any history store and return `historyCleared:false, historySkipped:"not-applicable"`; return Receipt `{scope, scopeTitle, webDataCompleted, webKitTypesCleared:[String], historyCleared:Bool, historySkipped:String?, warnings:[String]}`.
  - Default `scope` for existing bridge `/privacy/clear` when omitted: active scope = active profile ID if non-nil and exists else `.defaultStore`; explicit `scope:"default"` = default store/default history (not active profile history). UI default picker = active profile if exists else Default; all scopes list includes Default + profiles + containers + webApps; stale selected scope revalidated on Clear -> `scope-unavailable` with zero mutation.
  - `isClearing` published for UI; reset in defer.
- **Bridge** 扩展 `AutomationServer.swift` `/privacy/clear` body 增加可选 `scope`; keep existing response keys and add additive `scope`, `scopeTitle`, `webDataCompleted`, `historyCleared`, `historySkipped`, `warnings`; errors `{ok:false, code, error:"Error: <code>"}` with `invalid-scope`, `scope-unavailable`, `nothing-selected`, `clear-busy`; parse `scope` via Core and map to Service; `/privacy/clear-site` unchanged (out of scope) or optional future.
- **UI** `PrivacySettingsSection` Clear Browsing Data panel：新增 `Scope` Picker row（`SiteDataScope.allScopes()` / Core scope titles；默认当前活动档案/Default；显示 profile/container/webapp 名称，已删除名不显示因列表来自现存集合）；对 container/webApp scope 禁用 History Toggle 并展示帮助/警告 `History is not kept separately for this scope.` 与 `shared-session` 警告；Clear 按钮在无选择/scope unavailable/clearing 时禁用；确认 Alert 文案写明 `Clear <scopeTitle>`、将清除的 WebKit 类型与是否清历史（容器/WebApp 明示 history 不清）；结果 toast/alert 注明 `Web data clear timed out; some data may still be removing` 当 `webDataCompleted=false`；执行后刷新 Site Data 列表（若存在）。AX ids `privacy.clear.scope`, `privacy.clear.history`, `privacy.clear.confirm`；三语新增。
- **限制/错误码**：WebKit timeout 15s 仅 warning；范围逻辑 `lastHour`/`today`/`allTime`；无新持久化；stale/deleted scope 0 写；sharedSession WebApp 允许清 default 但 warning + 确认；容器/WebApp 历史显式 skip；清历史沿用现有 500 条上限/同步墓碑语义；不触 cookies 以外的文件/bookmarks/downloads。
- **快照** `browsingdataclear`（固定 Scope picker + 确认状态 fixture view）。

### 2.4 状态机、真值表与错误码

| Scope | WebKit target | History action | Warning |
|---|---|---|---|
| default | `.default()` | default profile history key (`history`) | — |
| profile:id (exists) | `ProfileStore.dataStore(for:id)` | `history.<uuid>` scoped store | — |
| profile:id (deleted) | 未解析 | 未执行 | `scope-unavailable` 零写 |
| container:id (exists) | `ContainerStore.dataStore(for:id)!` | `none` + `historySkipped:not-applicable` | — |
| container:id (deleted) | 未解析 | 未执行 | `scope-unavailable` 零写 |
| webapp:id (exists, normal) | `WebAppStore.dataStore(for:app)` | none + skip | — |
| webapp:id (shareSession) | `.default()` | none + skip | `shared-session` |
| webapp:id (deleted) | 未解析 | 未执行 | `scope-unavailable` 零写 |

- 任何 `resolveTarget` 失败在 `removeData`/历史操作前返回，零 mutation；无选择 → `nothing-selected`；并发调用 → `clear-busy`；WebKit callback 超时 → 成功 Receipt 但 `webDataCompleted=false` + warning；取消/关闭不存在的 UI 不改变已提交 receipt。
- 错误码：`invalid-scope`（格式/UUID 非法）、`scope-unavailable`（当前 Store 已不存在/解析失败）、`nothing-selected`（无 WebKit 类型且未清历史）、`clear-busy`。共享会话仅 warning。

### 2.5 UI 线框（文字）

```
┌─ Clear Browsing Data ────────────────────────────────┐
│ Scope:     [ Work profile ▾ ]                         │
│ Time range:[ All time ▾ ]                             │
│ ☑ Cookies  ☑ Cache  ☑ Local storage  ☑ History        │
│ ⚠ This Web App shares the Default session; clearing  │
│   it also removes Default session data.              │
│ [Cancel]                         [Clear Work profile] │
└──────────────────────────────────────────────────────┘
```

### 2.6 性能与安全预算

- 历史清理沿用 `HistoryStore` 同步路径（≤500 条）；WebKit `removeData` 异步 + 15s 超时，不阻塞主 actor；并发 guard；无新增磁盘/网络。确认 Alert 必须含 scopeTitle 与历史是否清除；不清除范围外 Store；`isClearing` 防重复。

### 2.7 实现拆解与验收矩阵

- 文件：`Features/Privacy/BrowsingDataClearCore.swift`、`BrowsingDataClearService.swift`、`Features/Settings/PrivacySettingsSection.swift`（Clear Browsing Data 区域局部修改）、`BrowsingDataClearFixtureView.swift`、`AutomationServer.swift`（`/privacy/clear` 参数/响应/ep 文档）、`AutomationServer+V0945Fixtures.swift`、本地化、`tests/v0945_browsing_data_clear_harness.swift`、`tests/browsing-data-clear-scope-e2e.py`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`。
- **Harness ≥20**：Scope parse/format/invalid UUID、history capable 真值表、range since 边界与 `PermissionMatrix.ClearRange` 对齐、空选择、WebKit types 组合、sharedSession warning、Request 校验、原始字符串往返。
- **定向 E2E（`browsing-data-clear-scope` ≥18）**：封闭实例创建 Work profile（若现有 profile API/桥可用）并分别打开带 cookie/localStorage/history 的本地 fixture；验证 default 与 Work 独立；`POST /privacy/clear {scope:"profile:<id>", cookies:true, storage:true, history:true, range:"allTime"}` 清 Work，Default 保留；`scope:"default"` 只清 default 并保留 Work；容器 scope history requested 返回 skip/warning 且 Default/Work history 不动；已删除/未知 scope 返回 `scope-unavailable`/`invalid-scope` 零写；`DELETE`? 并发 `clear-busy` 用可控延迟/hook 或 harness Service；snapshot `browsingdataclear`；回归 `sitedata-scope`、`permissions`、`clear-on-quit`、`privacy-scope`。
- **Day-0 Go/No-Go**：读取 `SiteDataScope`/`HistoryStore.applyScope`/桥现有 `/privacy/clear` 与 `/sitedata`；在封闭实例验证 default 与 profile 两 store 确实隔离。若无法在 E2E 控制 WebKit clear 回调/创建第二 profile 则用 Service fixture/桥 hook 验证并记录；若历史 scoped store 无法安全刷新或无 profile fixture → 整项顺延，不交假 scope。

### 2.8 风险与回退

- 风险：误清 Default（fail-closed + 不 fallback）；历史 store 防抖/活动缓存不一致（执行前解析、完成刷新 active store，失败不宣称完成）；WebKit 回调不返回（15s timeout 诚实报告）；sharedSession 影响 Default（警告+确认）；旧 `/privacy/clear` 调用方行为变化（单 default 环境等价，多档案为预期修正并写入文档）；回退：Core/Service 独立，可关闭 Scope UI 回旧行为但不会丢数据。无 schema/持久化变化。

---

## 3. ② Agent A-16：记忆知识库导入预览、冲突/容量门禁与撤销（M）

### 3.1 用户场景

用户从另一台 Mac 导出记忆 Markdown（或恢复备份），编辑合并后导入当前档案。今日点击导入直接逐条 `addFact`：近似重复被静默跳过、相关冲突不提示、超过 200 条时静默淘汰最旧未固定事实，且没有结果页/撤销；用户不知道导入了多少、哪些被拒、是否丢了旧记忆。需要只读预览 + 显式确认 + 只导入干净新增 + 超容量拒绝不淘汰 + 最近一次导入可安全撤销。

### 3.2 现状依据（2026-12-20 `main` `cd615490` 复核）

- **解析/导出已有**：`Features/Agent/Memory/MemoryImport.swift:3-16` `MemoryImport.parse` Foundation-only 解析 MarkdownKB；`:18-75` 产 `ParsedFact`（content/category/scope/source/pinned），content ≤2000；`AgentMemoryStore.swift` 导出 Markdown/JSON（`markdownKB`/`exportJSON`）；`AgentMemoryView.swift:150-165` export。
- **导入直接且静默（PARTIAL）**：`AgentMemoryView.swift:132-159` `importKnowledgeBase()` 读文件 → parse → 循环 `memory.addFact`，无预览/确认/结果/撤销；只 log；`AgentMemoryStore.swift:116-137` `addFact` 近似重复静默返回，超 200 条无条件删最旧未 pin（或最后）并记删除墓碑；`importFacts(fromJSON:)`（:652-668）同款静默循环；`MemoryConflict` 向导与手工添加前的冲突检查存在（`MemoryConflictCandidates`/`AgentMemoryConflictSheet`），但导入未调用。
- **未实现（MISSING）**：grep `/memory/import`/`MemoryImportPlanCore` 0 命中；桥仅有 `/memory/export`、`/memory/facts/add|scope|delete` 等（`AutomationServer.swift:868-876,8714-8724,8870-8890`）；无 `memory-import` targeted 面。既有 `MemoryProvenanceCore`（origin/scope）、`MemoryProfileCore`（profile 隔离）已存在。

### 3.3 设计契约

- **Core（Foundation-only）** `Features/Agent/MemoryImportPlanCore.swift`：
  - `ParsedCandidate { content (trimmed ≤2000), category, scopeRaw, source?, pinned }`（可复用 `MemoryImport.ParsedFact`）。
  - `Classification { new, duplicate(kind: exact|near, existingID: UUID), needsReview(relatedIDs: [UUID] bounded 5), invalidScope(raw) }`；分类使用 `MemoryModels.normalizeFact` + `areNearDuplicates`（同 profile 范围，`MemoryProfileCore.matches`）；`needsReview` 复用 `MemoryConflict` 候选算法（快照/纯函数；不改 conflict 算法）；scope 用 `MemoryProvenanceCore` 规则校验（有效 host/global；无效不升级 global）→ `invalidScope`；`pinned` 不绕过重复检测。
  - `Plan { planID: UUID, createdAt, expiresAt(+600s), profileID: UUID?, planHash, rows:[Row], counts{new, duplicate, needsReview, invalidScope, pinnedNew}, capacity{limit:200, current, available, selectedNewDefault, overflow}, warnings }`；`Row { index, contentPreview ≤160 字符, category, scopeRaw/normalized?, source?, pinned, classification, relatedCount }`；row 上限 200（超 `truncated`）。
  - `planHash = sha256(canonical({profileID, existingFingerprint, rows(content+category+scope+source+pinned+classification), limit=200}))`，`existingFingerprint = sha256(sorted existing same-profile fact ID + contentHash/mtime? use content+pinned))`；`validateSelection(plan, selectedIndices?)`：缺省选所有 `.new`；只允许 `.new` 索引；选中数 ≤ available；over → `cap-exceeded`；非 new 索引 → `not-importable`；全无选择 → `empty-selection`。
  - `ImportedUndoRecord { importID UUID, profileID UUID?, createdAt, items:[{id: UUID, contentHash, pinned}] }`；codec/validate；undo eligibility：当前 profile 匹配且所有 IDs 仍存在、contentHash 相同、pinned 状态未变（若用户改/删/置顶 → `undo-conflict` 零删除）；最多记录最近 1 次导入（本地键 `memory.importUndo`；不写 sync）。
- **Store** `features/Agent/Memory/AgentMemoryStore.swift` 新方法（不改 `addFact` 旧语义）：
  - `pendingImportContext(profileID:) -> ImportContext { existing: [(id, content, category, scope, pinned, profileID)] same profile }`（主 actor 只读）；
  - `applyImport(planFacts: [(content,category,scope,source,pinned)], profileID:, importID:) -> Result<[InsertedFact], StoreFailure>`：在 store 内重新校验重复/容量（再确认 `count + new ≤ 200`；绝不 `recordDeletion`/evict）、将新事实构造成 `MemoryFact(origin:"import", source, sourceConversationID:nil, profileID)`、保留 pinned、批量插入前端/UNION 顺序、单次 `save()`；所有新事实写入后才更新 undo 记录（`memory.importUndo` per profile? key stores `[String: UndoRecord]` or last record w/ profileID; bounded small; local `AppPrefs.defaults`/DiskStore）；失败返回 `write-failed` 不部分写（先构造，失败回滚内存数组）。
  - `undoImport(importID?, profileID:) -> Result<Int, Failure>`：读取 undo 记录匹配 profile/importID；逐项验证存在/contentHash/pinned 未改；任一失败 `undo-conflict` 零删；全部通过则在一次事务移除这些 ID、走现有删除记录 `recordDeletion(id)`（tombstone 一致）并 `save()`；删 undo 记录；返回 removed count。仅最新一层，无历史栈。
  - 不改变 `importFacts(fromJSON:)` 既有调用的 API 兼容（可标弃用/内部不走 UI），新增 UI 走 Service。
- **Service** `Features/Agent/MemoryImportPreviewService.swift`（或 `MemoryImportService.swift`，`@MainActor`）：
  - `preview(markdown: String?, path: String?, profileID:) -> Result<Plan, Failure>`：二选一输入（both/neither `invalid-input`）；path 解析 `~`，必须本地普通非符号链接文件，≤1MB；解析 ≤500 facts；空 → `empty-facts`；生成 plan 存内存表（≤8，10min FIFO/过期）；**零写 Store/undo/文件**。
  - `apply(planID:, planHash:, selectedIndices: [Int]? , confirm: Bool, profileID:) -> Result<ApplyReceipt, Failure>`：confirm 必须 true；计划存在/未过期；profile 当前一致；重算当前现有 fingerprint/planHash 对比（变化 `stale-plan`）；validateSelection；调用 Store.applyImport；写入 undo record；返回 `{importID, addedCount, skippedCounts{duplicate,needsReview,invalidScope,unselected}, selectedNew, capacityRemaining, undoAvailable:true}`；错误路径零/回滚。
  - `undo(importID: UUID?, confirm: Bool, profileID:) -> Result<UndoReceipt, Failure>`：confirm 必需；选择最后/指定记录；调用 Store.undoImport；无记录 `undo-unavailable`；冲突 `undo-conflict`；成功 `{removed, importID}`。
- **桥** `App/AutomationServer+MemoryImport.swift` + shared routes/ep:
  - `POST /memory/import/preview {markdown?:string, path?:string}` → `{ok:true, planID, planHash, expiresAt, profileID?, counts, capacity, rows:[...bounded], warnings, truncated}`；rows 含 contentPreview（≤160）、classification/reason、relatedCount；不返回完整正文 except preview? For user preview yes truncated; safe local.
  - `POST /memory/import/apply {planID, planHash, confirm:true, selectedIndices?:[int]}` → receipt。
  - `POST /memory/import/undo {confirm:true, importID?:uuid}` → receipt。
  - 错误统一 `{ok:false, code, error:"Error: <code>"}`；不新增 Agent tools。
- **UI**：`AgentMemoryView` Import button opens `MemoryImportPreviewSheet`（选择文件或接收已选文本；显示各分类 counts、capacity X/200、new 行复选/全选（默认 all new，若选超容量禁 Confirm 并提示）、needsReview 行显示“需复核，未导入，请用冲突复核向导”、invalidScope 原因、pinned 标记；Confirm 按钮 `Import N`；成功后显示 receipt 与 `Undo Import` 按钮（仅当可撤销）；错误显示可读码/说明）；保留导出按钮/现有冲突向导；AX `memory.import.open`, `memory.import.preview`, `memory.import.apply`, `memory.import.undo`, `memory.import.row.<idx>`；三语键；`MemoryImportPreviewFixtureView.swift` 快照 `memoryimportpreview`。
- **限制/错误码**：Markdown ≤1MB、facts ≤500、rows ≤200 (`truncated`)、content ≤2000、profile 200 cap；错误 `invalid-input/not-found/too-large/empty-facts/invalid-plan/stale-plan/plan-expired/confirm-required/cap-exceeded/not-importable/empty-selection/undo-unavailable/undo-conflict/write-failed`。
- **兼容**：Markdown/JSON 导出格式、`MemoryImport.parse`、`MemoryFact` Codable、冲突算法/scope 规则不变；旧事实/其它 profile 绝不修改/移除；旧导入入口不再用静默逐条 addFact（保留 `importFacts(fromJSON:)` 供旧调用兼容但 UI 改走新 Service；文档注明）；undo tombstone 走现有删除路径，不会跨设备复活/破坏同步。

### 3.4 状态机、真值表与错误码

| 输入事实 | 条件 | 分类 | 默认 apply |
|---|---|---|---|
| same-profile exact/near duplicate | `areNearDuplicates` | duplicate | skip |
| related to existing fact | `MemoryConflict` candidates | needsReview | skip（不自动合并/删） |
| scope 无效（非 global/合法 host） | Provenance validate fails | invalidScope | skip（不升 global） |
| clean new + pinned | 可选/不超槽位 | new | insert 保留 pinned |
| clean new > available | `available=200-current` | new + overflow | 默认全选 `cap-exceeded`；手动子集 ≤available 可 apply |
| selected index not new | — | — | `not-importable` |
| plan 过期/台账变/pack 变 | — | — | `plan-expired`/`stale-plan` 零写 |
| undo 时导入 fact 被改/删/pin | — | — | `undo-conflict` 零删 |

### 3.5 UI 线框（文字）

```
┌─ Import Memory Knowledge Base ─────────────────────────┐
│ File: memory-backup.md   18 KB   parsed 24             │
│ New 8 (7 pinned) · Duplicate 6 · Needs review 2 ·      │
│ Invalid scope 1 · Capacity 196/200  (available 4)      │
│ [✓] clean new rows … previews/scope/pinned             │
│ ⚠ Needs review rows are not imported. Review in the    │
│   Conflict Wizard after import.                        │
│ Selected 4 / available 4        [Cancel] [Import 4]    │
└────────────────────────────────────────────────────────┘
After apply: Imported 4 facts. [Undo Import]
```

### 3.6 性能与安全预算

- 解析/分类 ≤500 facts，单遍归一化/冲突候选（现有 conflict 算法限制相关项），主 actor 工作 <100ms 目标；导出/列表行 ≤200；输入 1MB 上限；预览/apply 不联网/不调用模型。不自动修改旧事实/其他 profile；undo 一次事务写一次；本地 undo 记录极小（≤500 ID/hash 上限同导入，但通常 ≤200）。
- 安全/隐私：预览/回执只回显 bounded preview（用户自己的记忆本地）；日志无正文；scope/来源字段不冒充系统权限；不导出到日志/同步。

### 3.7 实现拆解与验收矩阵

- 文件：`Features/Agent/Memory/MemoryImportPlanCore.swift`（Foundation-only，进 `tests/run.sh`）、`MemoryImportPreviewService.swift`、`MemoryImportPreviewSheet.swift`、`MemoryImportPreviewFixtureView.swift`、`AgentMemoryView.swift`（导入按钮/Sheet）、`AgentMemoryStore.swift`（新批量方法/undo）、`App/AutomationServer+MemoryImport.swift`、shared files、本地化、`tests/v0945_memory_import_plan_harness.swift`、`tests/memory-import-preview-e2e.py`、main/run.sh/targeted。
- **Harness ≥24**：Classification truth table（exact/near/needsReview/invalidScope/new/pinned duplicate）、profile isolation、capacity boundary 199/200/over、selection validation、planHash stale、plan expiry、decode/encode undo record、undo eligibility conflict (changed/deleted/pinned)、no eviction behavior at Store level if Store methods testable in harness? Core only; service/store E2E.
- **定向 E2E（`memory-import-preview` ≥18）**：封闭实例 seed existing facts (normal + near duplicate + related conflict + pinned) via `/memory/facts/add`; `GET /memory/export?format=markdown` produce base; append new/duplicate/conflict/invalid-scope/pinned rows; preview via path/markdown with counts/rows, assert `/memory` unchanged and zero files/tombstones; apply without confirm → `confirm-required`; apply with confirm+hash inserts only clean new preserving pinned, origin import; existing facts unchanged; capacity: seed to 198, preview 4 new → cap-exceeded on default, selected subsets? apply 2; no old fact evicted; stale plan after adding fact → `stale-plan` zero; undo confirm removes only imported IDs and records deletion tombstones (if observable), re-add manual edit blocks undo-conflict; restart persistence / undo unavailable after restart? undo key persisted maybe test; snapshot `memoryimportpreview`; regressions `memory-scope`, `memory-profile`, `memory-provenance`, `image-memory-budget`.
- **Day-0 Go/No-Go**：核对 `MemoryModels`/`MemoryConflict`/`MemoryProvenanceCore`/Store archive API and 200 cap；构造 5 existing+10 parsed (dup/conflict/invalid/new/pinned) pure fixture → classification plan; verify `addFact` evict behavior and new Store batch method can save/reload in isolated instance. 无法保证容量/回滚/tombstone → 整项顺延，不交半截导入。

### 3.8 风险与回退

- 风险：近似冲突算法非语义因果（UI 标“需复核/可能相关”）；Markdown 解析宽松（预览显示 parse 计数/错误，不静默）；容量拒绝可能打断用户期望（预览显示 avail/overflow，支持少选，不自动淘汰）；undo 仅最近一次且遇用户修改拒绝（`undo-conflict`）避免误删；同步 tombstone：删除必须走现有记录路径，测试验证；profile 隔离：active profile 不匹配绝不导入/撤销。回退：保留旧 `importFacts` API 与旧导出格式；无 schema 破坏；UI 可退回文件直接预览失败不写。

---

## 4. ③ 融合 F-16：DPP Studio 未保存草稿恢复与保存前差异/风险审查（M）

### 4.1 用户场景

作者在 DPP Studio 编辑新建或已安装适配器（名称/主机/路径前缀/备注/协议 JSON/下载规则 JSON/启用下载）很久，关闭 Sheet 或应用崩溃后未保存内容全部丢失（Studio 全是 `@State`）。另外在覆盖已安装适配器前看不到“草稿 vs 当前安装版本”的字段/动作/主机/路径风险差异，保存后才发现新增了主机/动作。需要在本地保留可恢复草稿（不自动安装/启用），保存覆盖前显示差异与风险确认。

### 4.2 现状依据（2026-12-20 `main` `cd615490` 复核）

- **Studio 编辑字段仅 `@State`（EXISTS/PARTIAL）**：`Features/Agent/PageProtocol/DPPStudioSheet.swift:30-79` `@State` 持有 name/hosts/pathPrefixes/notes/protocol JSON/bodyText/downloadDraft/downloadJSON/verifiedAt/trial 等；`:702-710` `prefill` 读取已安装适配器或模板；`:712-743` `fill(from:)` 重填字段；`:1135-1164` `saveDraft()` 直接构造 `DPPAdapter` 并 `adapters.saveDraft(adapter)`，无草稿持久化、无未保存追踪；`:165-175` `onDisappear` 仅清理 picker（无 flush/保存）；`previewAdapter` 初始化分支（:88-106）用于只读/夹具。
- **已有可复用保存前保护/diff（EXISTS）**：`DPPAdapterStore.swift:518-536` `saveDraft` 覆盖前调用 history snapshot 并保持 disabled/禁用规则；`DPPAdapterHistoryStore.swift:51+` `snapshotBeforeReplace`；`DPPAdapterHistoryDiffCore.swift:144-247` `diff` 已提供字段/主机/路径/动作/权限/风险 flags；`DPPAdapterHistoryDiffService.swift:32-74` 只接受已安装名称+历史 ID，不支持未保存草稿。
- **未实现（MISSING）**：grep `DPPStudioDraft/StudioDraft/draftStore/autosave/unsaved` 无实现；桥 `/dpp/studio/*`（`AutomationServer.swift:1472-1492`）无 draft 端点；`DPPStudioDraftFixtureView` 不存在。

### 4.3 设计契约

- **Core（Foundation-only）** `Features/Agent/PageProtocol/DPPStudioDraftCore.swift`：
  - `Draft` schema/version `dpp-studio-draft/1`: `key`（归一化：`baseName|initialHost` → SHA? Core keeps `baseName`/`initialHost` and `draftKey = sha256Hex(lowercased(trimmed(baseName)+"|"+lowercased(trimmed(initialHost))))` or if both empty hash("new")), `baseName: String`, `initialHost: String`, `baseFingerprint: String?` (已安装适配器指纹；无已安装为 nil), `name`, `hostsRaw`, `pathPrefixesRaw`, `notes`, `protocolText`, `downloadEnabled`, `downloadText`, `updatedAt: Date` (fractional ISO), `contentHash`.
  - Limits/validation：draft file ≤1MB，notes≤8KB，protocolText/downloadText各≤400KB，name≤80/trim, hostsRaw/pathPrefixesRaw≤8KB, draft store最大20条；字段级验证复用 Studio 解析规则（hosts 列表/路径前缀/协议 JSON 可解析不要求保存时完全合法—草稿可保存一半编辑中 JSON? For recovery yes allow invalid protocol text but diff returns protocol-unreadable; `contentHash` over all fields canonicalized, line endings normalized to `\n`; `canonicalFingerprint` for installed adapter via stable serialization of name/hosts/pathPrefixes/notes/protocol JSON/download JSON (not verifiedAt? For base-changed maybe include notes/protocol/download; exclude trial/execution ephemeral; `verifiedFingerprint` semantics untouched).
  - Pure `codec` with decodeIfPresent optional future fields; `contentHash` SHA-256; `isSameAsInstalled(installedAdapter)` compare contentHash/baseFingerprint? Service uses `baseChanged = draft.baseFingerprint != currentInstalledFingerprint`; `changedFields` textual summary if needed.
- **Store** `Features/Agent/PageProtocol/DPPStudioDraftStore.swift`：
  - 目录 `StorageRoot/dpp-studio-drafts/`；文件名 `<draftKey>.json`（key 已 SHA256 无路径注入）；`loadAll()` 遍历 `.json`，验证 version/key/hash/limits，损坏/超大 skip 并 `loadWarning="partial-draft-store"`（不删除坏文件/不阻塞）；按 `updatedAt` desc 裁至 20 条删最旧；`save(draft)` 临时 `.tmp-uuid` → 写 → 读回相等/解析/hash → atomic replace；同 key 覆写在完整读回后替换；`remove(key)`；`detail(key)`；`list()` metadata（key/baseName/name/hosts?/updatedAt/size/baseChanged?）；所有 IO 异步/后台？ Store `@MainActor` small files <1MB write atomic；保存由 Service 防抖后在主 actor 或 detached; plan define encoding/write off-main; no sync.
- **Service** `Features/Agent/PageProtocol/DPPStudioDraftService.swift` (`@MainActor`):
  - `loadDraft(for baseAdapter:, initialHost:) -> Draft?`；`listDrafts()`；`saveDraft(key:..., fields...)` returns metadata; `discard(key)`；`diff(key:, installedAdapter: DPPAdapter?) -> DraftDiff`：
    - 构建 draft adapter draft parse protocol JSON -> `DPPAdapter(name:, hosts:, pathPrefixes:, protocolBody:, notes:, download: parsed download rules?)`; if protocol text invalid/unreadable -> `{ok:false, code:"protocol-unreadable", issues:[...]}` (or diff field-level with `protocolValid:false`; plan specify return `protocolUnreadable` warning + no risk calculation so UI prompts fix before save).
    - if installed adapter exists: call `DPPAdapterHistoryDiffCore.diff(base: installed, baseKey: "installed", baseLabel: "Installed", target: draftAdapter, targetKey: "draft", targetLabel: "Draft")` (existing diff signature may vary; call existing Core pure function; output fields/actions/risk flags). `baseChanged = currentInstalledFingerprint != draft.baseFingerprint`; if no installed adapter: `{newAdapter:true, riskFlags: DPPStudioValidationCore...}` summary without pretending history diff.
  - Draft lifecycle: autosave triggered in UI after any field change debounce 700ms (no network/store save); save action uses Store; on successful `adapters.saveDraft` call `discard(key)`. Existing `previewAdapter`/fixture mode no autosave/load prompt.
- **UI** `DPPStudioSheet.swift` + `DPPStudioDraftReviewSheet.swift` + `DPPStudioDraftFixtureView.swift`：
  - On appear/edit (after prefill/fill): if draft exists for key and differs from installed (contentHash/diff), show banner `Unsaved draft from <date>` [Resume Draft] [Discard]；Resume fills all fields from draft (marked restored, baseFingerprint retained) but does not save/validate/install; Discard removes draft; no auto-apply.
  - Autosave `.onChange` of field values scheduling Task cancellation, snapshot fields → Service.saveDraft; flush onDisappear/scene phase resign? save synchronously-ish if dirty and not preview; after successful saveDraft clear dirty (no repeated); errors show subtle footer `Draft not saved: ...` (do not block editor).
  - Footer/“Save Draft” review: if existing installed adapter and draft changed/risk flags nonempty, tapping existing Save Draft opens `DPPStudioDraftReviewSheet` (diff list, expanded hosts, removed path prefixes, new/changed actions, risk badges, baseChanged warning; note existing history snapshot+remains disabled) with [Cancel] [Save Disabled Replacement]; confirm calls existing `saveDraft()` path; for new adapter or no diff, existing save behavior (optionally same sheet simplified). Existing `enableAfterSave` toggle must still respect review; if enabled after save existing behavior; review copy states.
  - `DPPStudioDraftFixtureView` fixed draft list/review state; snapshot `dppstudiodraft`.
- **桥** `App/AutomationServer+DPPStudioDrafts.swift` + routes/ep:
  - `GET /dpp/studio/drafts` metadata only `{ok, count, drafts:[{key,baseName,name,updatedAt,updatedAtISO,bytes,baseChanged?}]}`;
  - `GET /dpp/studio/drafts/detail?key=` returns draft fields (local) for test/resume;
  - `POST /dpp/studio/drafts/save {key? or baseName/initialHost? ...fields}` validates/upserts (local draft only, never adapters);
  - `POST /dpp/studio/drafts/discard {key, confirm?}` (discard draft needs no adapter confirmation? UI explicit button; confirm optional default true? use confirm true required for bridge to be safe);
  - `POST /dpp/studio/drafts/diff {key, installedName?}` returns `{ok, baseChanged, newAdapter, protocolUnreadable?, diff/riskFlags}` no writes;
  - errors `invalid-input`, `invalid-key`, `draft-not-found`, `draft-invalid`, `draft-too-large`, `too-many-drafts`, `protocol-unreadable`, `base-changed`, `store-failed`.
  - **No endpoint installs/saves/enables adapter**; existing `/dpp/studio/*` untouched.
- **限制/错误码**：20 drafts/1MB/400KB texts/8KB notes；损坏草稿跳过并 warning；过期无自动删除（用户可 Discard）；`previewAdapter` 模式禁用；不新增 Agent tools。

### 4.4 状态机、真值表与错误码

| 状态/触发 | 行为 | 不入的副作用 |
|---|---|---|
| Studio 打开且无草稿 | 正常 prefill/fill | 不写 draft |
| 字段修改 | dirty=true → 700ms 后 saveDraft(key, snapshot) | 不调 adapters.saveDraft/不启用/不预览 |
| 打开同上下文有草稿且不同于基稿 | banner，等用户 Resume/Discard | 不自动覆盖表单 |
| Resume | fill fields from draft；保留 baseFingerprint；dirty=true | 不保存/不校验持久化 adapters |
| Discard | remove draft file | 不改适配器 |
| 显式 Save Draft（有已安装 base 且 diff/risk） | 打开 Review Sheet；确认才调用既有 `adapters.saveDraft` | 取消零写；旧历史快照语义保持 |
| 成功保存适配器 | discard(key) | 适配器保存行为不变 |
| Store 写失败/损坏草稿 | footer/loadWarning；继续编辑内存字段 | 不阻塞 Studio、不删坏文件 |
| 无已安装 base（新适配器） | diff 返回 `newAdapter`/校验风险摘要 | 不假装与已安装 diff |

### 4.5 UI 线框（文字）

```
DPP Studio
┌───────────────────────────────────────────────────────┐
│ ⚠ Unsaved draft from 14:32  [Resume Draft] [Discard]  │
│ Name [ … ]  Hosts [ … ]  Path prefixes [ … ]          │
│ Protocol JSON [ … ]  Download rules [ … ]             │
│ Draft saved 14:33 · Changes vs installed: +1 host,    │
│ 1 new action, 1 changed action · risk: new actions    │
│ [Save Draft]                                          │
└───────────────────────────────────────────────────────┘
Save Draft (installed adapter) → Review:
┌─ Review Replacement ──────────────────────────────────┐
│ Installed vX → Draft: fields/hosts/actions/risk flags │
│ Saving snapshots current to history and stays disabled│
│ [Cancel]                      [Save Disabled Replacement]│
└───────────────────────────────────────────────────────┘
```

### 4.6 性能与安全预算

- 草稿 ≤1MB；防抖 700ms 且写盘 detached/原子；最坏崩溃只丢最后 700ms 编辑；草稿读取/列表 ≤20×1MB 但仅必要一个；列表 metadata 解析快速；不联网/不调 validation on every keystroke except lightweight diff on demand. 草稿含 notes/protocol 原始文本（本地、非同步、明文）；不写日志全文；桥 detail 本地 only；不把 draft 当自动保存到适配器目录；`previewAdapter` 不落盘。

### 4.7 实现拆解与验收矩阵

- 文件：`Features/Agent/PageProtocol/DPPStudioDraftCore.swift`（Foundation-only）、`DPPStudioDraftStore.swift`、`DPPStudioDraftService.swift`、`DPPStudioDraftReviewSheet.swift`、`DPPStudioDraftFixtureView.swift`；修改 `DPPStudioSheet.swift`（状态/onChange/banner/footer/review 接线）、`AutomationServer+DPPStudioDrafts.swift`、shared 文件/本地化/tests。
- **Harness ≥20**：Draft roundtrip/optional decode/version/hash stability、key normalization/empty key、limits/caps、hosts/name/net JSON preview、baseFingerprint/baseChanged、diff reuse field/risk for installed，new-adapter path、protocol-unreadable、prune 20 / corrupt metadata skip、内容 hash 变化检测。
- **定向 E2E（`dpp-studio-draft` ≥18）**：封闭实例；seed installed adapter via fixture/seed bridge or use preview fixture；save draft via bridge endpoint with modified name/hosts/protocol/download; list metadata/detail; assert adapter file untouched/disabled unchanged/zero `/dpp/preview` side effects; diff returns field/hosts/actions risk/baseChanged; discard removes; corrupt draft file ignored；snapshot `dppstudiodraft`；UI fixture route; regressions `dpp-studio-preview`, `dpp-studio-repair`, `dpp-adapter-history`, `dpp-adapter-history-diff`, `dpp-studio-validation`? targeted name `dpp-studio-preview` etc (use known names; `dpp-studio-validate` not area; we saw `dpp-studio-preview`, `dpp-studio-repair`, `dpp-adapter-history`, `dpp-adapter-history-diff`, `dpp-studio-trial`).
- **Day-0 Go/No-Go**：核对 Studio 字段集合、`saveDraft`/history snapshot 与 diff Core 接口；纯 fixture 写入 1 草稿→重启（fixture/service reload）→读取并 diff；确认不调用 adapters.saveDraft/不启用适配器。若无法稳定捕获全部编辑字段或 diff 依赖非 Foundation-only 无法抽 Core → 整项顺延，不半交。

### 4.8 风险与回退

- 风险：草稿与已安装 base 不同步（baseChanged 标记，Review 仍展示当前安装；不自动覆盖）；多窗口同 key 后写覆盖（updatedAt 提示；无冲突合并，UI 可 Discard；文档声明 last-write-wins）；损坏/超大草稿阻塞（skip+warning）；恢复草稿不恢复验证时间戳（防伪造，UI 标注需重新验证）；草稿含敏感 notes/protocol（本地明文仅 workspace，readback 元数据不外泄；桥 local-only）；关键边界是保存前审查不能触发 `saveDraft`/enable/install。回退：草稿存储独立目录，删目录即回旧 Studio 行为；不改 adapter schema/历史机制。

---

## 5. ④ 自动化 W-17：视频批量逐项 manifest、失败补跑与可取消（M）

### 5.1 用户场景

用户对一个文件夹的 40 个短片做批量裁剪/提取音频，38 个成功、2 个损坏或不可读。今日 job 只有扁平输出/失败文本：重试只能整文件夹重跑（重编码 38 个已完成并生成 `-2` 重复产物），失败项没有逐项错误码/尝试次数，长批量也不能取消。用户需要逐项 manifest，只补跑失败项并保住已完成输出，终态取消保留已写出结果，失败/取消可查。

### 5.2 现状依据（2026-12-20 `main` `cd615490` 复核）

- **批量启动与输出命名（EXISTS/PARTIAL）**：`Features/VideoPro/VideoBatchStore.swift:36-57` `start(options:conversationID:)` 建 `JobStore` job（`source:"videoBatch"`，:51）并后台 `run`；无 trace/retry 参数；`:74-91` 逐文件循环仅收集 `outputs`/`failures`（字符串），无 manifest、无逐项状态/错误码；`:157-194` `exportTrimmed` 输出冲突用 `-2/-3` 后缀（重跑会生成重复）；`:196-214` `finish` 只写扁平 receipt，`artifactURL` 为首个输出文件。
- **取消/详情仅 Office/Image（MISSING）**：`Features/Jobs/JobControl.swift:19-34` cancel 分支覆盖 image-batch-edit/office-batch/batchTool 等，无 `videoBatch`；`Features/Jobs/JobDetailView.swift:90-116` manifest 摘要/重试 UI 仅 image/office，无 video batch；桥 `/video/batch` 只 start（`AutomationServer.swift:1373`, `:2921-2922`, `:9068-9097`）。
- **可复用模式（EXISTS）**：`Features/Jobs/OfficeBatchManifestCore.swift:43` Manifest 结构、`:90-91` 路径/常量、`:135` `retryIndices`、`:198` `validate`；`OfficeBatchStore.swift:146-178` manifest 读写、`:191-212` retry、`:352-392` cancel；`OfficeBatchSummaryView.swift:6-53` 摘要/重试 UI；`ImageBatchEditManifestCore/Store/Service` 同款。仅借用模式，不重做转码/渲染。
- **片段/并发**：`VideoBatchStore` 无 tasks/cancel 集；Option 输出目录 `Audio/Merged/Trimmed`（`VideoBatchStore.swift:28-30`），`Options` 含 folder/start/end/concat/recursive/height/audioOnly。

### 5.3 设计契约

- **Core（Foundation-only）** `Features/VideoPro/VideoBatchManifestCore.swift`：
  - `Manifest` schema/version `1`: `{version, mode:"trim"|"audio"|"concat", outputDirectoryName, options:{start?:Double, end?:Double, recursive:Bool, height?:Int?}, items:[Item], concatOutputRelativePath?:String, createdAt:Date, updatedAt:Date}`；不保存绝对源/输出目录路径（重试时解析为 manifest 所在输出目录的父目录为源目录；`outputDirectoryName` 校验 `Audio|Merged|Trimmed` 且与容器目录名一致）。
  - `Item { index: Int, sourceRelativePath: String, outputRelativePath: String?, state: "pending"|"done"|"failed"|"cancelled"|"skipped", errorCode: String?, attempts: Int, lastAttemptAt: Date? }`；`sourceRelativePath` 仅安全相对路径（非空、非 `/` 开头、不含 `\`/`..`/空段，Folder recursive 子路径允许）；`outputRelativePath` 同为输出目录内安全相对路径，仅 `done` 必须非空并与其它 done 唯一；失败必须有 errorCode（`source-missing|read-failed|render-failed|write-failed|cancelled|unknown`）；attempts 0..99；Items ≤5,000，manifest ≤1MB；`mode == concat` 时 `concatOutputRelativePath` 可存在仅 done 时校验安全路径，`retryIndices` 对 concat 返回 `concat-not-retryable`（或由 Service 拒绝）。
  - 纯函数：`makeManifest(files:relative, options, mode, now)`、`validate(_:) -> Failure?`、`summary`（counts/by state/attemptsSum/retryableCount）、`mark(index,state,output?,errorCode?,now)`（递增 attempts 仅进入 done/failed 时；保留其他项）、`retryIndices`（failed only）、`cancelPending`（pending→cancelled，保留 done/failed/skipped）、`plannedRelativeStart` no。
- **Store/Service** `VideoBatchStore.swift`：
  - 持有 `tasks: [UUID: Task<Void,Never>]`、`cancelledJobs: Set<UUID>`；`start(options:conversationID:traceID:)` 在输出循环前创建 manifest（写 `manifest.json`；`writeManifest` 临时文件→读回解析校验→若存在旧 manifest 先备份 `manifest.json.bak`→原子替换；旧 manifest 备份失败不覆盖现有 manifest，返回/记 `manifest-write-failed` 并停止，不损坏源/旧输出）；输出目录固定 `folder/<Audio|Merged|Trimmed>`；trim/audio 逐项初始 `pending`，每项完成/失败后更新 item 并写 manifest（失败 `source-missing/read-failed/render-failed/write-failed/unknown`）；done 后设 `artifactURL = outputDir.path`（新 job；旧 job 兼容读）；`finish` 保持原 job state 判定（全成功 `.done`/有失败 `.failed`），receipt 人读文本仍保留，manifest 最新。
  - `retryFailed(jobID:) -> Result<RetryOutcome, RetryFailure>`：仅终态（非 `.running`/`.waiting`；active → `job-active`）、source == `videoBatch`（否则 `not-video-batch`）、`artifactURL` 目录有有效 manifest（缺失 `manifest-missing`/无效 `manifest-invalid`），拒绝 `concat`（`concat-not-retryable`），`retryIndices` 非空（否则 `no-failed-items`）；解析源目录 = 输出目录父目录并验证存在/非 symlink（否则 `source-folder-mismatch`）；新建 job（`retryOf` 原 job ID、`traceID = 原.traceID ?? 原.id`），只处理 failed 索引：源仍缺失/不可读保持 failed（attempts 递增，errorCode 更新），成功生成唯一输出名（保留所有 done outputs 与其它文件避让，不使用覆盖），更新该 item done/attempts/outputRelativePath；`manifest-update` 单次读写，全部完成后新 job `.done`（仍有 failed 则 `.failed`）；旧 done 项从未重编码/不动；返回 `{jobID, retryOf, retried, kept, failed, cancelled?}`；方法串行防并发（actor/MainActor store，`retryBusy`）。
  - `cancel(jobID:) -> Bool`：仅 running job；置 `cancelledJobs`、task.cancel；文件循环每项前后检查，未开始 pending 标 `.cancelled`，已完成输出保留；正在 `VideoEditorStore.export` 的单项允许完成并按真实输出标 done/failed，不再开始下一项；`finish` state `.cancelled`（保留 receipt/manifest）；`JobControl.cancel` 增加 `videoBatch` 分支（running 校验）；manifest 写失败时记录日志不把已取消状态伪造成成功。
  - `manifestView(jobID:) -> Result<ManifestView, RetryFailure>`：校验 manifest，返回不含绝对路径/媒体内容的 bridge JSON；`review` status 仅 safe metadata。
- **UI** `Features/Jobs/VideoBatchSummaryView.swift`（放在 JobDetailView 的 source==`videoBatch` 分支；复用 Office 摘要交互风格）：显示 done/failed/cancelled/pending counts、manifest path、当前 job 输出目录（Show Output 按钮）、`Retry Failed (N)`（仅终态 failed>0 且 mode != concat；点击确认「只重试失败项，已完成输出不再重编码」→调用 store.retryFailed）、错误提示；Run 中显示进度；取消走 JobControl.buttons；AX `jobs.videoBatch.summary`, `jobs.videoBatch.retry`, `jobs.videoBatch.output`。`VideoBatchSummaryFixtureView.swift` 快照 `videobatchdetail`。
- **桥** shared ep/routes：
  - `POST /video/batch/retry {jobID}` → `{ok:true, jobID, retryOf, retried, kept, failed?}` / `{ok:false, code, error:"Error: <code>"}`；
  - `GET /video/batch/manifest?jobID=uuid` → manifest 相对路径摘要 JSON（items state/code/attempts/sourceRelativePath/outputRelativePath，无绝对路径/无文件字节）；
  - `POST /diag/video-batch/hold {op:release|delay|clear, delayMs?}` 或等价 DEBUG-only hold，用于 E2E 在文件间暂停以验证 cancel（不加入Agent工具）；
  - 现有 `/video/batch` start request/response 保持兼容（可选 `traceID` 输入）；`/jobs/cancel` 对 `videoBatch` 生效；不改 `videopro`、Agent `videoBatch` 工具参数。
- **限制/错误码**：`invalid-input`, `invalid-job`, `not-video-batch`, `job-active`, `manifest-missing`, `manifest-invalid`, `source-folder-mismatch`, `path-escape`, `concat-not-retryable`, `no-failed-items`, `retry-busy`, `manifest-write-failed`, `write-failed`。
- **兼容**：旧 job 无 manifest → `manifest-missing`（不猜测/不重跑）；旧 `/video/batch` 输出命名/回执保留；新 job `artifactURL` 为输出目录；不新建同步域；不修改源视频文件；不改 `VideoEditorStore.export`/转码引擎行为。

### 5.4 状态机、真值表与错误码

| 事件 | 前置 | 结果 |
|---|---|---|
| start | folder 有视频 | 建输出目录+manifest(pending) → 逐项 done/failed，写 manifest |
| 单文件坏/读失败 | pending | failed + errorCode（source-missing/read-failed/render-failed/write-failed），继续其它项 |
| 全部通过 | 所有项 done | job .done，manifest 全 done |
| 有失败 | 终态 | job .failed；`retryFailed` 新 job `retryOf`，只重跑 failed |
| retry 后部分仍失败 | 终态 | 新 job .failed，attempts+1，原有 done/成功输出 SHA+mtime 不变 |
| retry 对 concat | 终态 | `concat-not-retryable` 零写 |
| cancel | job running | pending→cancelled；已写出输出保留；当前导出可完成；终态 `.cancelled` |
| cancel 非 running | 终态 | false / `job-active` 由 JobControl 拒绝 |
| manifest 写失败 | 更新中 | `manifest-write-failed`，保留上一版 manifest（.bak），不得把项状态伪造成 done |
| 源目录/路径异常 | manifest 读/retry | `source-folder-mismatch`/`path-escape`/`manifest-invalid` 零写 |

### 5.5 UI 线框（文字）

```
Job detail — Video batch trim (running/done/failed)
──────────────────────────────────────────────────────
[Trimmed/]  12 done · 1 failed · 0 cancelled
Manifest: Trimmed/manifest.json
[Show Output]  [Retry Failed (1)]   (terminal + mode trim/audio)
Failed: clip-07.mp4 — render-failed (attempts 1)
```

### 5.6 性能与安全预算

- 逐项 manifest 更新仅小 JSON（≤1MB，典型 <100KB）；trim/audio 最多 5,000 项但实际 40 典型；每项写一次 manifest + `.bak` 可承受；写盘放后台/原子，不阻塞主线程；转码本身沿用现有 `VideoEditorStore.export`；取消在文件间响应（in-flight 导出可能完成，明确不宣称立即杀转码）。
- 路径安全：源/输出路径必须相对、范围在源目录/输出目录内（`standardizedFileURL`+前缀校验、拒绝 symlink 解析逃逸）；manifest 不保存绝对路径/视频内容；桥/日志仅返回相对路径/状态/码，不返回文件字节；源文件只读；唯一输出避让已有文件（含 `.bak`/隐藏? 用现有唯一命名逻辑+loop 检查存在，不覆盖）。

### 5.7 实现拆解与验收矩阵

- 文件：`Features/VideoPro/VideoBatchManifestCore.swift`（Foundation-only）、`VideoBatchStore.swift`（大改内部 manifest/retry/cancel/tasks）、`Features/Jobs/VideoBatchSummaryView.swift`、`Features/Jobs/JobDetailView.swift`（source 分支）、`Features/Jobs/JobControl.swift`（cancel branch）、`Features/Jobs/JobRecord.swift`/`JobStore.swift`（optional retryOf/traceID 如缺）、`App/AutomationServer.swift`（ep/routes/handler videoBatch/retry/manifest），`AutomationServer+V0945Fixtures.swift`、本地化、harness/E2E/targeted。
- **Harness ≥20**：manifest roundtrip/validate（relative path safe/duplicates/done requires output/errorCode whitelist/attempts/caps/concat output）；make/summary/retryIndices/mark/cancelPending；attempts 只在终态+1；cancel preserves done/failed；concat retry refuse；options validation（输出目录名/start/end/height）；旧 JSON 缺字段/未知版本拒绝；path escape；确定性 summary。
- **定向 E2E（`video-batch-retry` ≥18）**：封闭实例；用 ffmpeg 或现有 fixture 构造 2 个有效短片 + 1 个损坏 `.mp4`? 通过 `/video/batch {folder,start,end,audioOnly?}` 运行并轮询 `/jobs`/manifest；断言 manifest 3 items：2 done+1 failed 相对路径/attempts/输出存在/损坏失败码；记录 done outputs SHA/mtime/源 SHA；替换损坏文件为有效短片；调用 `/video/batch/retry` → 新 job `retryOf` 原、`traceID` 同、`retried=1,kept=2`；done outputs SHA/mtime 不变、新失败源输出出现、manifest attempts=2、全部 done 后再次 retry → `no-failed-items`；active job retry → `job-active`；concat 模式建 job 后 retry → `concat-not-retryable`；用 DEBUG hold 启动多片批量并在中间 `/jobs/cancel`，断言已完成输出保留、pending 标 cancelled、job state cancelled、manifest 与 jobs 一致；重开/重启后 GET manifest 可读；损坏 manifest/路径守卫/缺失 job 错误码；无绝对路径/媒体内容；快照 `videobatchdetail`；回归 `jobs-panel`、`job-chain`、`image-batch-retry`（批处理模式不变）、`videopro`。
- **Day-0 Go/No-Go**：读 `VideoBatchStore` 的 `Options`/`run`/`exportTrimmed`、`OfficeBatchManifestCore/Store` 与 `JobControl`；合成 2 good+1 bad 视频夹具写 Core manifest/retryIndices/cancelPending + 实际调用 start/retry 验证输出冲突避让/旧输出 hash；若无法稳定捕获文件间取消（DEBUG hold）或源目录定位不可靠 → 调整设计/整项顺延，不交半截。

### 5.8 风险与回退

- 输出覆盖/重复（done outputs 集合检查+唯一命名避免，retry 只写新文件）；concat 是原子输入不能局部补跑（显式拒绝 retry，不假装）；cancel 不保证中断正在运行的导出（明示并在文件间生效，记录真实 done）；manifest 写入失败不得把输出状态丢失（`.bak` 保留前一版，错误回执；失败项源/旧输出不动）；旧 job 无 manifest 不推测；hidden test hook 仅 DEBUG 且不进入产品路径。回退：旧扁平 job 字段保留、旧输出名兼容；manifest 文件不存在时旧 UI 仍能打开已有输出；无数据库/同步改动。

---

## 6. ⑤ VideoPro V-17：替换片段素材但保留时间与特效（S–M）

### 6.1 用户场景

粗剪用了占位素材/低码率版本，用户想选中片段用最终文件替换，同时保留该片段在时间线的位置、时长、速度/变速、淡入淡出/音量/包络、调色/LUT、关键帧、遮罩、音频 FX、转场、混合模式、裁切、链接组等所有编辑；旧源文件不能被改/删，操作一步 undo。今日只能删片段重新插入并重建所有效果，或对批量 relink 整页失效。

### 6.2 现状依据（2026-12-20 `main` `cd615490` 复核）

- **Clip 字段与编辑能力（EXISTS）**：`Features/VideoPro/TimelineCore.swift:21-90` `Clip` 含 `sourceStart/sourceURL/speed/speedRampTo/keyframes/mask/grade/audioFX/transitions/volume/fades/envelope/chroma/blend/fit/crop/linkID/label/deflicker/reversed` 等；`VideoEditorStore.swift:1975-2010` 只有 `insertSource`/`insertTrimmed` 新建片段；`:1606-1629` 仅批量 relink 改 `sourceURL`；`:564-583` 反向代理生成改源；`:869-883`/`:1028-1052`/`:1092-1152` 调色/LUT。
- **菜单无 Replace（MISSING）**：`MultiTrackEditorView.swift:2243-2287` 右键菜单只有 Split/Duplicate/Link/Unlink/Detach Audio/Smart Cut/Auto-Reframe/Cross Dissolve/Ripple Delete/Slip/Roll/Delete，无 Replace Media；`VideoProCommands.swift:61-67,544-562` 只有 addclip/addimage/relink/removesource；grep `replaceMedia|Replace Media|replaceClipMedia` 在 VideoPro 0 命中。
- **相关既有**：`VideoProCommands.swift` `/video/edit` 动作表与 `VideoEditorStore` 的 `commit`/undo 已完成；`VideoClipReplaceCore` 新 Core 不依赖 AVFoundation 即可做字段/长度规则，Service 用 AVAsset 探针。项目 `.dtl` 保存/包/历史已有；不修改 schema。

### 6.3 设计契约

- **Core（Foundation-only）** `Features/VideoPro/VideoClipReplaceCore.swift`：
  - `Probe { path: String, duration: Double, hasVideo: Bool, hasAudio: Bool, isStill: Bool }`（Service 产生，Core 只验证）；`ReplaceRequest { updateLabel: Bool = false }`；`Plan { clipID, oldSource: URL, newSource: URL, requiredSourceSpan: Double, preservedFields: [String], clearedFields: [String], labelUpdated: Bool, sourceKind: "video"|"audio"|"image" }`。
  - `requiredSourceSpan(clip)`: 复用现有 speed/ramp 语义（`sourceStart + duration * effectiveAverageSpeed`，其中 `effectiveAverageSpeed` 与 `VideoEditorStore` speed ramp 计算同源/提取公共 helper；无长序列整段解码），`isStill` 源不校验时长、新源为 still 时 `sourceStart=0`；`sourceStart >=0`, `duration >0`，`requiredSpan <= probe.duration + 0.001` else `.sourceTooShort`；`sameSource` URL 标准化（`standardizedFileURL` 大小写? path equality resolvingSymlinksInPath? 用 URL standardized path 比较）。
  - `replace(clip:clip, trackKind:TrackKind, probe:Probe, updateLabel: Bool=false) -> Result<Plan, Failure>` 及 `apply(clip, plan) -> Clip`：
    - 拒绝无 `sourceURL`/文字片段或未知 kind → `unsupported-clip`；Text track 不支持；video track：probe hasVideo || isStill；audio track：probe hasAudio（video file with audio allowed? Audio track clip can take video with audio; if `hasAudio` yes）；否则 `kind-mismatch`；probe duration>0（still exception）缺失/零长 → `source-unreadable`；缺失文件由 Service → `source-missing`；
    - 输出新 clip：保留 `id,start,duration,speed,speedRampTo,volume,fadeIn,fadeOut,envelope,audioFX,grade (all fields incl lutPath/lutIntensity),keyframes,mask,chroma,blend,fit,crop,transitions,linkID,label (unless updateLabel)`；更新 `sourceURL`；video→still: `isStill?=true` (if field exists), `sourceStart=0`; video/audio→video: `sourceStart` preserved; 源派生字段清空 `reversed=nil`, `deflicker=nil` 并列入 `clearedFields`；其它属性逐项保持不变，`preservedFields` 列出；`updateLabel=true` 用新文件去扩展名做 label（空则保留原 label）。
  - Pure validation/auth/error enum: `invalidInput`, `unsupportedClip`, `kindMismatch`, `sourceTooShort`, `sameSource`, `sourceUnreadable`? Core can have `Failure` cases including `source-missing` from Service? define both.
- **Service** `Features/VideoPro/VideoClipReplaceService.swift` (`@MainActor`)：
  - `probe(url:forKind:) async -> Result<Probe, Failure>`：`~` 展开；拒绝不可读/目录/符号链接/非 media；AVURLAsset 读 duration/tracks（无网络请求），ImageIO 可解码图像为 `isStill=true, hasVideo=false`；按 kind 验证 audio/video（先使用 AVAsset 存在性；Core 做 kind 规则）；沙盒关闭直接本地读；不写文件。
  - `preview(session:, clipID:, path:, updateLabel:) async -> Result<Plan, Failure>`：解析 session/active editor；查 clip（不存在 `clip-not-found`）；probe；Core.replace 预览；无副作用。
  - `apply(session:, clipID:, path:, updateLabel:, confirm:) async -> Result<ReplaceReceipt, Failure>`：`confirm:true` required? UI confirmation sheet; bridge apply requires `confirm:true`; re-resolve clip/session immediately before commit（防异步 race/删除）；re-probe + Core.replace 重验（错误后不写）；若源不在 media pool 追加（只加不删；源媒体只读）；调用 `VideoEditorStore.replaceSource(of:clipID, track:trackKind, newURL:, label:)` 或 `commit` 原子一次 undo（新方法内部构造新 Clip 并走 `commit` 保持 undo）；不删除旧素材/文件；返回 receipt `{ok, clipID, oldSource, newSource, preserved:[...], cleared:[...], sourceAdded, labelUpdated}`（桥响应路径本地；不返回媒体内容）；`project` 保存/复用现有 undo/draft/pack。
  - 依赖 `TimelineCore.Clip` 的 `effectiveAverageSpeed` 与 `isStill` 字段实际定义；实现时以源码为准确认字段名/默认值（若 `isStill` 无存储而是计算则只 `sourceStart=0`/动画行为按现有逻辑）。
- **UI** `MultiTrackEditorView.swift` clip 右键菜单在有 `sourceURL` 的 clip 上添加 `Replace Media…`（text 无 source 不显示），点击 NSOpenPanel 选择本地媒体（allowedContentTypes movie/audio/image? 按 track kind）；选择后打开 `VideoClipReplaceSheet`（新文件 `Features/VideoPro/VideoClipReplaceSheet.swift`）确认：旧/新文件名、源时长/所需跨度、目标 track kind、保留项摘要、将清空 `reversed`/`deflicker` 提示、可选 `Use new file name as clip label`，`Replace` 调用 Service；错误 alert; AX ids `video.clip.replace`, `video.clip.replace.sheet`, `video.clip.replace.apply`, `video.clip.replace.label`; 保持旧菜单/Slip/Roll/SmartCut 等不变；fixture `VideoClipReplaceFixtureView.swift` snapshot `videoclipreplace`.
- **桥** shared ep/route + `AutomationServer+VideoClipReplace.swift`:
  - `POST /video/project/clips/replace/preview {session?:uuid, file?:string, clip:uuid, path:string, updateLabel?:bool}` → `{ok:true, clipID, oldSource, newSource, requiredSourceSpan, preserved:[...], cleared:[...], sourceKind, labelUpdated}` 或 `{ok:false,code,error:"Error: <code>"}`；`POST /video/project/clips/replace/apply {session?, file?, clip, path, updateLabel?, confirm:true}` → `{ok:true, clipID, oldSource, newSource, sourceAdded, preserved, cleared, labelUpdated}`；不推进 `video/edit` action 列表（避免工具面漂移）。
  - Error codes: `invalid-input`, `no-session`, `clip-not-found`, `unsupported-clip`, `source-missing`, `source-unreadable`, `not-media`, `kind-mismatch`, `source-too-short`, `same-source`, `confirm-required`, `commit-failed`。
- **兼容/限制**：不改 `.dtl`/`Project`/`Clip` Codable schema（只改值）；保留旧源/项目 pack/保存/undo；源文件只读；一次 `commit` 一步 undo；批量/多选不做 v1（只单 clip API/菜单）；不影响 linked groups 的时间线时长（保留 timing，group 关系不变）；不追加媒体池重复项；不加同步域/Agent tool。

### 6.4 状态机、真值表与错误码

| Clip/新源 | 规则 | 结果 |
|---|---|---|
| video clip + video（足够长） | requiredSpan ≤ probe.duration | 替换源、保留所有编辑、`sourceStart` 保留、clears reversed/deflicker |
| video clip + still | still 不校验时长 | `isStill` 真、`sourceStart=0`，保留时长/效果 |
| audio clip + audio/video含音轨 | probe.hasAudio | 替换成功；缺 audio → `kind-mismatch` |
| video clip + audio-only | hasVideo false | `kind-mismatch` |
| text clip / no source | unsupported | `unsupported-clip` |
| new duration too short | requiredSpan > dur+tol | `source-too-short` 零改 |
| same path | normalized equal | `same-source` 零改 |
| missing/unreadable/non-media | Service probe | `source-missing`/`source-unreadable`/`not-media` 零改 |
| apply without confirm | — | `confirm-required` 零改 |
| race clip deleted/changed while probing | re-resolve at apply | `clip-not-found`/重新验证错误 零改 |

### 6.5 UI 线框（文字）

```
Clip context menu: … | Replace Media… | Ripple Delete …
┌─ Replace Media ────────────────────────────────────┐
│ Track: Video · Clip: interview-01.mp4              │
│ New source: final/interview-01-color.mp4 (42.0s)   │
│ Required span: 18.4s ✓                             │
│ Preserved: position/timing, speed, fades, grade+LUT,│
│ keyframes, mask, audio FX, transitions, blend, crop │
│ Will clear: reversed, deflicker (source-derived)   │
│ [ ] Use new file name as clip label                │
│ [Cancel]                         [Replace]          │
└────────────────────────────────────────────────────┘
```

### 6.6 性能与安全预算

- 探针仅读取本地媒体元数据/必要时 ImageIO 类型，不导出、不整段解码；preview/apply <500ms 典型；路径只允许本地可读普通文件（拒绝 symlink? 读源媒体允许普通文件；不修改源）；不联网；大文件只读 asset header/duration；一次 commit 只复制 Clip 结构，不复制/转码像素；取消/并发：apply 立即重解析且在 actor；若另一个 edit 改了同一 clip，重验当前 clip 再提交一次。

### 6.7 实现拆解与验收矩阵

- 文件：`Features/VideoPro/VideoClipReplaceCore.swift`（Foundation-only）、`VideoClipReplaceService.swift`、`VideoEditorStore.swift` 新 `replaceSource`/`commit` 路径（不改 export）、`MultiTrackEditorView.swift` 菜单、`VideoClipReplaceSheet.swift`、`VideoClipReplaceFixtureView.swift`、`AutomationServer+VideoClipReplace.swift`、shared 文件/本地化/harness/E2E/targeted。
- **Harness ≥18**：requiredSourceSpan（speed/ramp、sourceStart）、video→video preserve all fields, video→still sourceStart/isStill、audio kind rule、text/无源 reject、too-short/same-source、clears reversed+deflicker only、updateLabel true/false、preserved/cleared list exact、clip Codable roundtrip unchanged（schema no new fields）。
- **定向 E2E（`video-clip-replace` ≥18）**：封闭实例 + `/video/edit` 新建项目/添加两个 ffmpeg 红/蓝 2s 视频；对 clip 设 speed/fade/grade+LUT/keyframe/mask/volume/link?、记录 state/undo count；preview `replace` 到蓝源断言 preserved/cleared、clip 未变/undo 无新增；apply 无 confirm 拒绝；apply 蓝源后 clip ID/start/duration/effects/keyframes/grade/LUT/mask 不变、sourceURL 变蓝、第一帧导出/取帧为蓝；undo 恢复红源一步；短源（0.5s 用于 2s 片段）→ `source-too-short` 零改；audio clip 用纯音频源成功/视频源 with audio 允许、视频轨道用纯音频 `kind-mismatch`；image 替换 video→still；源文件 hash/mtime 不变；保存项目重开/项目 pack 保留替换；快照 `videoclipreplace`；回归 `video-linked-clips`, `video-audio-fx`, `video-lut-export`, `video-project-pack`, `video-preview-lifecycle`。
- **Day-0 Go/No-Go**：查 `TimelineCore.Clip` 全部字段与 `VideoEditorStore` commit/undo/export/relink；用两段 ffmpeg 合成源构造 clip（带 speed/grade/keyframe/mask）复制/规则测试；实际 preview/apply/undo 验证第一帧颜色和字段。若 source-derived 字段无法穷举或无法保证一次 undo/源只读 → 缩范围或整项顺延，不半交。

### 6.8 风险与回退

- 源派生字段 `reversed`/`deflicker` 不清会输出错误（明确 clear 回执）；`sourceStart` 对新源可能越界（长度校验覆盖；still 置 0）；speed ramp 源长度计算必须复用实际 effectiveSpeed，否则长 clip 可截断（抽取共享 helper 并 harness）；异步 probe 期间 clip 被删/改（apply 重解析）；linked group 的时长关系保持不变但不重算其它片段（文档说明）；图片/视频属性字段兼容（确认 Clip Codable 不新增字段，只赋值）；失败零写（probe/core/commit 前）；undo 旧源不变。回退：不动原 `insertSource`/`relink` 路径；新菜单可隐藏即回旧流程；不改工程 schema。

---

## 7. ⑥ ImagePro I-16：分层崩溃草稿与按文档隔离草稿键（M）

### 7.1 用户场景

用户在 ImagePro 给图片加了多层、文字/形状/调整层、蒙版、滤镜、裁切，编辑几十秒后切标签/应用崩溃/强杀。今日自动草稿只保存 flatten 后的显示 PNG；恢复后变成一个背景层，文字/形状不可编辑、蒙版/滤镜/裁切全丢；多个未命名/工程文档还共用 `"untitled"` 键互相覆盖。用户需要结构化崩溃草稿，重开时恢复完整图层/蒙版/编辑字段（仍可选像素回退），不同文档互不覆盖。

### 7.2 现状依据（2026-12-20 `main` `cd615490` 复核）

- **草稿只像素（EXISTS/PARTIAL）**：`Features/ImagePro/ImageEditorDraft.swift:4-5` 注释“草稿只保存像素（图层结构不入草稿）”；`:15-38` `url(for:)` 以源路径 FNV 哈希 `<hash>.png`，仅 PN G save/load/remove/exists；`ImageEditorSession.swift:148` `draftSourceKey { fileURL?.path ?? "untitled" }`（所有未命名/工程共用）；`:989-1009` `scheduleDraftSave` 取 `displayComposite(maxSide:)` 后 `ImageEditorDraft.save(image, for:key)`；`:1012-1021` `restoreDraft` 调 `document.reset(image:name:)`；`:243-304` 加载/切换/初始路径恢复草稿同样像素。
- **工程已有完整序列化结构（EXISTS）**：`ImageEditorProject.swift:14-31` `ImageEditorProjectManifest` 含 canvas/crop/profile/layers/groups；`ImageEditorSession.swift:693-743` `currentProjectManifest()` 生成 manifest + layer/mask 位图；`ImageEditorDocument.swift:707+` `restoreProject(manifest:...)` 恢复；`:2445-2464` `reset(image:)` 清成单 `base` 层并清 undo/redo；`:763-765` 是 restore 里 `frameSequence` 清空（不相关）；草稿目录只 `ImageEditorDrafts`（`StorageRoot.directory`）。
- **未实现（MISSING）**：grep `ImageEditorDraftCore`/`layered.*draft`/structured draft envelope 0；桥 `/image/edit action:"draft"`（`ImageEditorCommands.swift:1267-1286`）只保存 `document.flattened` 并只返回 path/exists；`ImageEditorDraft` 无版本/manifest/位图文件/回退提示。既有工程包/保存审计/compact 走 manifest，不重做。

### 7.3 设计契约

- **Core（Foundation-only）** `Features/ImagePro/ImageEditorDraftCore.swift`：
  - `Envelope { version: 1, sourceKey: String, savedAt: Date, manifest: ImageEditorProjectManifest, bitmaps: [LayerAsset], masks: [LayerAsset], contentHash: String? }`；`LayerAsset { layerID: UUID, fileName: String ("layers/<uuid>.png" / "masks/<uuid>.png"), bytes: Int, sha256: String }`；JSON 不含 CGImage，位图单独文件；manifest 已有图层/组/文字/形状/调整/滤镜/裁剪字段原样保留；Core 负责 canonical hash（`sha256` over canonical envelope excluding contentHash + file hashes）与 validate：
    - `version == 1`；`sourceKey` 非空、长度≤4096；manifest layers ≤ 现有文档上限（`LayerSourceCore.maxLayers`? 120? use existing `LayerStackCore.maxLayers`/`LayerSourceCore`；实现前 grep 确认，不新造上限）；每个 layer 的 `hasBitmap/hasMask` 与 bitmaps/masks 一一对应（无重复 layerID、无多余文件）；paths 固定由 Core 生成且安全（无 `..`/绝对/反斜杠）；单文件/总文件/总字节沿用工程限制（`LayerSourceCore.maxProjectBytes` 或现有工程保存限额；文档以源码为准）；manifest 校验复用 `ImageEditorProjectCore`/现有工程 validator（若存在），不另造。Hash/roundtrip; legacy 兼容 helper `draftHash(for sourceKey)`（提取原 FNV-1a 逻辑，继续用于旧 `.png` 路径与新目录名 `ImageEditorDrafts/<hash>.draft/<...>`）。
  - 旧像素草稿回退：Core 提供标记/版本选择策略 `preferStructuredIfValid`，Service 不通过 Core 时回退 legacy PNG（只在结构化缺失/损坏/超限；不删坏草稿）。
- **Draft IO** 扩展 `Features/ImagePro/ImageEditorDraft.swift`（或新 `ImageEditorDraftStore.swift` Foundation+ImageIO/CoreGraphics，非 UI）：
  - Structured save: directory `ImageEditorDrafts/<hash>.draft`；写入就绪 temp 目录 `.<hash>.draft.tmp-<uuid>` → `draft.json` + `layers/<id>.png` + `masks/<id>.png`（PNG 编码可复用 `ImageTransforms`/ImageIO；写后逐文件回读字节/sha、校验 manifest）→ 若已有旧目录先 rename 到 `.old-<uuid>`/备份 or 原子替换（替换失败恢复旧目录；成功后删旧/backup）；只保留最新有效结构化草稿（不做历史版本）。Legacy save `<hash>.png` 保持；structured save 后可删除/保留 legacy? 清理旧像素以防恢复旧? `successful structured save` 后移除同 hash `.png`（可选；避免 fallback 旧图），或保留作为 fallback但会导致旧图误恢复如果结构化坏；更安全：结构化 save 成功删除 legacy 像素；若结构化 save 失败则仍写 legacy 像素作为最低保障（无法双写时）；restore 优先 structured，若损坏/超限且 legacy 存在 → legacy + notice；discard remove both；exists/status returns `{structured, legacy, layers, bytes}`；`maxDraftBytes` guard。
  - `ImageEditorDraft.Core` helper converts `CGImage` <-> file (write PNG via ImageIO or `ImageTransforms.save`; read verify format); capture snapshot must include all layers bitmaps/masks in memory.
- **Session/Store** `ImageEditorSession.swift`：
  - `draftSourceKey`: `fileURL?.path ?? projectURL?.path ?? "untitled-\(id.uuidString)"`（`id` 现有会话 UUID；project open sets fileURL nil but has project URL? Use whatever project path property exists; fallback session id ensures two untitled don't collide; legacy "untitled" draft from old app may be looked up as fallback only if no per-session draft? For migration, on first open maybe if untitled and `ImageEditorDraft.legacy` exists at hash("untitled"), show recovery? Risk cross-doc but old behavior; default only if structured/per-session missing and legacy exists, label legacy pixel; acceptable; document one-time fallback). For file/project use path string; normalize? use standardized file path.
  - `scheduleDraftSave`: capture on MainActor before detached: `manifest = currentProjectManifest()`, layer bitmaps/masks copied arrays/CGImage (immutable refs), `sourceKey`; Task.detached attempts structured save; if structured write fails/too large, encode flattened display image and legacy save (still only on background? capture flattened on main before? Need capture display composite on main at schedule moment or before detached; use `displayComposite(maxSide: draftSide)` already captured before detached? Existing code captures inside Task MainActor then detached save; keep: build manifest+images+flattened in MainActor after delay then detached). Debounce remains 3s/20s; structured save might take longer; measure and cap; if too big, prefer pixel fallback and notice next restore (`draft-fallback-pixel`).
  - `restoreDraft()`: if structured valid: `document.restoreProject(manifest:layers:masks:...)` — need API supports masks & bitmaps: existing `restoreProject(manifest:...)` likely takes images dicts; inspect signature `ImageEditorDocument.swift:707`; use existing restore API by passing loaded bitmaps/masks; ensure `originalImage`/revert behavior handled (源文件 anchor: for crash draft, mark dirty; "Revert to Saved" should reload from file if file exists; if no file, original? Document `reset` currently sets original; for structured restore `restoreProject` clears original? Plan mention recover marks dirty and leaves Revert to Saved expecting re-open/backing file or disabled if no original; don't lose file semantics). Restore sets doc dirty so next save persists; canvas fit/content; flash "Recovered N layers from draft". If structured invalid/absent -> legacy PNG fallback if exists -> reset(image:) + flash fallback message; never delete invalid structured (or maybe keep? block future? detect and overwrite next save).
  - `loadFile`/switch/session init: check draft for target key (only when appropriate) same as existing; after successful save (`saveInPlace`/`saveProject`) and `revertToSaved`/discard -> remove structured+legacy drafts for key; after new save path changes? If save-as sets new fileURL, old draft key cleared too? Track source key pre-save and remove old+new.
  - Bridge `/image/edit action:"draft"` save calls structured path (returns fallback info); restore uses new restore; status returns `structured`, `legacy`, `layers`, `kind`, `bytes` additive; discard both paths; existing response keys path/exists preserved. No new endpoint names or route changes (ep description update).
- **UI**：existing recovery flash `Recovered from draft` updated localized `Recovered N layers from draft` / fallback `Recovered flattened draft (layers unavailable)`; no new sheet; existing `ImageEditorView` state updates automatically. Fixture `ImageDraftFixtureView.swift` snapshot `imagelayereddraft`; AX not much new; document preservation visible via layers panel/text edit enabled after recovery.
- **Limits/错误/兼容**：structured draft ≤ existing project byte cap/层上限；draft directory local non-sync; corrupt/over-limit fallback to legacy; no source/project mutation; existing `.desimage`, save history, source relink, compact, export unaffected; old pixel draft remains readable; new app writes structured + optional fallback, old app can ignore `.draft` dir (it only reads `.png`; if we delete legacy after structured save, old app loses draft fallback but normal forward-only; document forward compatibility); bridge status additive keys; no new Agent tool names.
- **测试**：`tests/v0945_image_layered_draft_harness.swift` ≥20（Core envelope/hash/validate/assets/hash legacy key/fallback selection/caps/path/legacy decode? maybe Service roundtrip in E2E）；E2E `image-layered-draft` ≥18; snapshot.

### 7.4 状态机、真值表与错误码

| 触发 | 草稿状态 | 恢复结果 |
|---|---|---|
| 编辑 dirty 防抖到点 | structured save 成功 | 写 `.draft`（manifest+layers+masks）；可选移除旧 `.png`；后续恢复多图层 |
| structured 保存失败/超限 | 回退 `ImageEditorDraft.save(cgimage)` | 保留旧像素 `.png`；恢复时降级单层 + `draft-fallback-pixel` notice |
| 恢复且 `.draft` 有效 | structured exists | load manifest+bitmaps+masks → `restoreProject` → layers/text/shape/adjust/mask/crop 完整；dirty=true |
| 恢复且 `.draft` 损坏/缺 | legacy `.png` 存在 | `reset(image:)` 单层 + fallback notice；不崩溃/不删坏草稿 |
| 恢复两者均无 | none | 正常从源文件打开 |
| 正式保存/放弃/revert | draft exists | 删除 structured + legacy + tmp；清除对应 key |
| 两个未命名会话 id 不同 | 各自 key `untitled-<id>` | 互不覆盖；旧全局 `untitled` 仅作迁移 fallback 且不覆盖新 keys |
| file→save-as/new path | old/new key | 清理旧 key 草稿，保持新 key 行为（避免旧草稿错配） |
| 源/工程文件 | 任意 | 从不修改；草稿独立目录/临时目录 |

- 版本/错误码：`draft-invalid`（manifest/version/hash/file mismatch）→ fallback；`draft-too-large` → fallback；`draft-fallback-pixel` notice；`draft-save-failed`? status；Core save returns Bool/Result with `invalid/tooLarge/ioFailed` for tests/logging；桥状态字段 additive 不引入新错误 route。

### 7.5 UI 线框（文字）

```
ImagePro View: [Edit Frame Sequence] [Export ▾] ...
After reopen with structured draft:
┌──────────────────────────────────────────────────────┐
│ Recovered 4 layers from crash draft (text/shape/mask)│  ← flash/toast
│ Layers: Background · Photo · Headline (text) · Mask   │
│ [Edit Text] enabled on text layer; Undo history cleared│
└──────────────────────────────────────────────────────┘
Legacy fallback:
│ Recovered flattened draft (layers unavailable)        │
```

### 7.6 性能与安全预算

- 草稿写盘在后台 detached；主线程只捕获快照（现有 `displayComposite` 4096 内耗时约 ≤100ms 对普通图、96MP 降 1024/20s）；结构化草稿可能比单 PNG 大：总字节上限沿用工程上限（实现时取现有 `LayerSourceCore.maxProjectBytes`），超限回退像素不卡界面/不丢可恢复；单次 PNG 编码每层用后台并行/顺序；草稿目录不写源目录；脏检测/防抖保持不变（3s/20s）；不保存 undo/selection，避免膨胀；磁盘峰值旧+temp 清理；恢复在主 actor 需解码 layer PNGs；对超大图层数限制由现有层上限+字节上限控制，异常时回退。

### 7.7 实现拆解与验收矩阵

- 文件：`Features/ImagePro/ImageEditorDraftCore.swift`（Foundation-only + CryptoKit? CryptoKit import allowed? harness imports CryptoKit; Core可 import CryptoKit；Foundation-only 允许系统框架 CryptoKit? Existing Core files import CryptoKit; use `CryptoKit`/`Foundation`）、`ImageEditorDraft.swift` 扩展（IO structured/legacy）、`ImageEditorSession.swift`（key/schedule/restore/clear）、`ImageEditorDocument.swift`（restore 入口/clearing if needed，不改变原 restore API）、`ImageEditorCommands.swift` draft action status；`ImageDraftFixtureView.swift`；shared/tests。
- **Harness ≥20**：envelope roundtrip + version reject；legacy FNV key stability；manifest validation with bitmaps/masks counts/unknown IDs/hasBitmap mismatch/path safety/size caps；content hash deterministic; fallback selection valid structured vs corrupt/missing vs legacy; no path escape; structured draft Codec optional fields default.
- **定向 E2E（`image-layered-draft` ≥18）**：封闭实例；`/image/edit` 打开固定 PNG，添加第二图层、文字/形状/调整/滤镜/蒙版/裁切（按已有 `/image/edit` 命令）；保存/触发 draft save（bridge `action:"draft" save` 或等待防抖）；断言 status `structured=true/layers=N`；切换另一张图再切回/或新开同一文件会话，断言恢复层数/type/文字内容/蒙版/裁切/crop/composite 与保存前一致且非单层；源 PNG SHA/mtime 不变；`save`/`revert` 清草稿；坏 structured（写坏 draft.json/缺 layer png/超限）→ 回退 legacy 像素 draft 仅 1 层且提示；两个新 untitled 会话（如 API 新建文档）保存草稿互不覆盖；桥响应旧键兼容；snapshot `imagelayereddraft`；回归 `imagepro`、`image-stack`、`image-object-preservation`、`image-memory-budget`、`image-project-save`。
- **Day-0 Go/No-Go**：核对 `ImageEditorProjectManifest`/`currentProjectManifest()`/`restoreProject` 的真实签名和 masks/bitmaps 读取、`ImageEditorDraft` 调用点、`ImageEditorSession.id/projectURL`；构造 2 层+mask 小图写 structured→新会话 restore 验证 layer/text/mask/crop 与像素一致；测大图编码耗时与上限；若无法干净恢复 masks/text 或后台捕获会 race → 改范围/整项顺延，不半交。

### 7.8 风险与回退

- 图层/蒙版序列化不完整导致伪恢复（manifest 校验+完整 roundtrip+文本/形状规格断言）；并发 detached 捕获可变文档状态（主 actor 深/快照后传递）；大图内存/耗时（限制+fallback pixel+利用现有防抖档位）；corrupt structured 不能阻塞启动（fallback/skip + 保留原文件）；`restoreProject` 可能丢 `originalImage`/revert 基准（恢复后 dirty，提示/文档明确不能依赖旧 revert，或保存 original separately；默认接受并保证 Revert 从源重读）；旧像素草稿迁移/未命名碰撞（新 per-session key + legacy fallback only where no new key）；`.draft` 目录旧版本不识别（旧 app 仍可读 `.png`；保存成功是否删旧 `.png` 需考虑 forward compatibility：默认保留旧像素? If keep old `.png` and structured later corrupt, fallback might restore old image; but that's a valid degraded fallback. Test can accept; decide in contract: structured save keeps legacy PNG until successful save? Better to keep legacy fallback intentionally; but stale fallback could be old snapshot; notice says flattened older. Hmm D8 earlier said structured save success may remove old pixel. Need final decide: keep legacy pixel updated? No double work; after structured save successful, remove legacy to avoid stale false fallback; forward-only; document. Good.)
- 回退：不删除坏 draft；可关闭 structured（写像素）回旧；无源/工程 schema 改动；桥旧字段保留。

---

## 8. ⑦ 办公 O-18：PDF 工作台插入/追加另一份 PDF 页面并可撤销（M）

### 8.1 用户场景

用户在 PDF 工作台打开合同正文，想把附录 PDF 的若干页插到第 2 页之后或末尾，马上预览/另存，并能撤销。今日工作台只能旋转/提取单页/移动/删除；静态合并只在最近文件右键或批处理里另写新文件，不能在工作台里编辑当前文档/撤销。PDF 工作台已有未接线的 `.inserted` undo 预备但无插入入口。

### 8.2 现状依据（2026-12-20 `main` `cd615490` 复核）

- **页面菜单只有 rotate/extract/move/delete（EXISTS）**：`Features/Browsing/PDFViewerView.swift:815-829` `pageMenu` 只有 Rotate 90°/Extract page/Move up/down/Delete；`docs/OFFICE-SUPPORT.md:60` 记录 PDF 编辑仅 rotate/delete/move；`:535-545` 已有 `undoPageOperation`/`canUndoPage` UI。
- **模型已有死 `.inserted` 预备（PARTIAL）**：`Features/Browsing/PDFWorkbenchModel.swift:624-630` `PageOp.inserted(page:index:)` 从未 append；`:630-670` 只有 `rotatePage`/`deletePage`/`movePage` 和 undo，`:672+` undo 处理各 op；`:362-377` `merge(files:to:)` 静态写新文件、`:380-391` `extractPages` 静态；`NewTabPage.swift:419-443` `mergePDF` 只最近文件右键入口；`PDFBatchCore.swift:5-17` 仅文件夹批处理。`PageRangeParser.swift:6-45` 已有页范围解析 Foundation-only。
- **桥缺插入（MISSING）**：`AutomationServer.swift:751-764` PDF 端点无页面插入；`AutomationServer+PDF.swift:8-70` 无查询/插入/undo handler；grep `pdf/pages|insertPages|PDFPageInsert` 0 命中。

### 8.3 设计契约

- **Core（Foundation-only）** `Features/Browsing/PDFPageInsertCore.swift`：
  - `Request { targetPageCount, sourcePageCount, spec: String?, at: Int? }`；`Plan { sourceIndices:[Int], targetPageCount, sourcePageCount, insertionIndex:Int (0-based valid 0...targetPageCount), resultPageCount, warnings? }`；`validate` 目标页数 1...2,000、源≥1、spec 用 `PageRangeParser.parse(spec, pageCount: sourcePageCount)`（nil/empty = all 0..<sourceCount；`spec` non-empty invalid -> nil -> `.invalidRange`；spec 越界由 parser 裁掉并返回 nil if none? `PageRangeParser.parse` ignores invalid/out-of-range; if nil -> invalid-range; if parsed has out-of-range? parser drops out-of-range; plan can return warning `range-clipped`? Simpler parser semantics existing; use resulting indices; empty after filter = invalid-range); selected ≤300 (`too-many-pages`), result ≤2000 (`result-too-large`); `at` optional default targetCount+1 (1-based slot) validation 1...(targetCount+1) → insertionIndex = `at` (meaning insert before page at 1-based index; at targetCount+1 append after last); invalid `invalid-index`. Helpers `plan(...)`, `insertionIndices`/`removeRange` for undo.
  - Pure (no PDFKit) so harness covers ranges/limits/index; service obtains actual page counts via PDFKit before Core.
- **Service/Model** `Features/Browsing/PDFPageInsertService.swift` + `PDFWorkbenchModel.swift` + `PDFViewerView.swift`:
  - Active workbench access: follow existing `AutomationServer+PDF.swift` active workbench/PDF session pattern; `PDFPageInsertService` @MainActor finds current open PDF workbench/window; no open -> `no-open-pdf`.
  - `plan(sourcePath:, spec:, at:)` read-only validate local `.pdf` file regular/readable/≤100MB; `PDFDocument(url:)` reject encrypted (`isEncrypted`/locked `isLocked`) -> `encrypted-or-locked`; source page count; Core.plan; returns Plan including resolved source page indices/insert position; no memory mutation? Can close doc.
  - `apply(sourcePath:, spec:, at:)` re-validate; same absolute/standardized path as target -> `same-source`; ensure source != target (case-insensitive symlink resolution); load source doc & keep strong ref; `PDFWorkbenchModel.insertPages(from: sourceDocument, indices: [Int], at insertionIndex)`:
    - for each index in sourceIndices order (preserve spec order/dedup parser), get `source.page(at:)`, make copy? PDFKit `insert(page, at:)` takes page; keeping source doc alive in undo? For undo removing inserted pages we don't need source; for save correctness test readback. If PDFKit rejects page copy? Use `PDFPage` directly; store source document in `SourceRetainer` or copy page `page.copy() as? PDFPage` if needed; design keep source doc strong until insert+save? `PDFDocument.insert(_:at:)` retains page; source doc can be released after? Plan says keep source doc alive in operation/undo stack until model dealloc/undo to be safe.
    - `document.insert(page, at: targetIndex + offset)`; after all update `pageUndoStack.append(.insertedPages(count: n, index: insertionIndex))` (replace dead `.inserted`); `pageIndex = min(pageIndex + (insertionIndex <= pageIndex ? n : 0), pageCount-1)` or preserve current page if possible; `invalidateThumbnails(after: insertionIndex)`; `markChanged()`; source document never modified.
    - `undoPageOperation`: handle `.insertedPages` remove n pages starting at index (guard pageCount > n and index+n<=pageCount; if corrupted state, return false/no-op no crash); update pageIndex clamp; invalidate thumbnails; markChanged; existing rotate/delete/move undo unchanged.
    - `save(to:)` existing path persists memory doc to destination; bridge `save:true` persists to current open file (if file-backed? workbench may be temp/unsaved; target file URL? if no current file/save URL -> `write-failed`/`no-target-file`? design: save:true only if workbench has backing/fileURL; else error `no-target-file`; UI existing save panel handles). Source PDF file never auto-written by insert/undo.
  - `extractPage`/static merge/批处理/NewTabPage merge unchanged.
- **UI** `PDFViewerView.swift`:
  - add pageMenu action `Insert Pages from PDF…` (after Extract, separator); clicking NSOpenPanel `.pdf`, then show `PDFPageInsertSheet` (new `Features/Browsing/PDFPageInsertSheet.swift`) with source filename/page count, range text field (`e.g. 1-3,5` default all), position picker (`After page <clicked>` default for context? Actually pageMenu called on index; default insertion after clicked page = `at: index+2` 1-based? if `at` 1-based slot before page; clicked page 0-based idx → after page means slot idx+2 (since slot 1 before page1; after page1 = before page2 slot2); also options `Before page N`/`At end`; simpler UI presets: "After clicked page", "At end", custom? Use position Picker with "After page \(index+1)" / "At end"; range field; preview row `Will insert M pages → new total N`; Insert button disabled invalid/empty; error message; call Service apply; closes; flash `Inserted M pages`; Undo button existing.
  - AX ids `pdf.page.insert`, `pdf.page.insert.sheet`, `pdf.page.insert.range`, `pdf.page.insert.position`, `pdf.page.insert.apply`; localization.
  - `PDFPageInsertFixtureView.swift` snapshot `pdfpageinsert`.
- **桥** shared ep/routes + `AutomationServer+PDF.swift`:
  - `GET /pdf/pages` → `{ok:true, pageCount, pageIndex, canUndo, hasUnsavedChanges}` read-only; no open `no-open-pdf`.
  - `POST /pdf/pages/insert {source:string, spec?:string, at?:int, save?:bool}` → `{ok:true, inserted, sourcePages, pageCount, pageIndex, insertionIndex, saved:Bool}`（`at` 1-based slot; `save:true` calls existing workbench save to current backing file, else error `no-target-file`; E2E can open copy and `save:true`）; errors `{ok:false, code, error:"Error: <code>"}`.
  - `POST /pdf/pages/undo` → `{ok:true, undone:true, pageCount, pageIndex}` or `no-undo`; existing `/pdf/form` etc unchanged; ep/BRIDGE update; no Agent tool names.
  - Error codes fixed: `invalid-input`, `no-open-pdf`, `not-found`, `unsupported-type`, `encrypted-or-locked`, `same-source`, `invalid-range`, `invalid-index`, `too-many-pages`, `result-too-large`, `too-large` (source >100MB? maybe), `no-target-file`, `write-failed`, `verification-failed` (save readback maybe existing), `no-undo`.
- **兼容**：现有 rotate/delete/move/extract/undo 行为保持不变；静态 merge/extract/批处理/最近文件入口保持；新增只改工作台内存文档并走现有 save；不更改 PDF 数据结构/加密策略；源 PDF 不改；encrypted/locked fail closed; no new sync/persistence.

### 8.4 状态机、真值表与错误码

| 操作 | 前置 | 结果 |
|---|---|---|
| plan/apply source=本地未加密PDF | 工作台 open | 按 spec 选页（空=all）→按 at slot 插入；记忆 undo `.insertedPages`；dirty |
| source 加密/锁定 | — | `encrypted-or-locked` 零改 |
| source == target | — | `same-source` 零改 |
| spec 非空且无有效页/格式错 | — | `invalid-range` 零改 |
| 选页 >300 或结果 >2000 | — | `too-many-pages`/`result-too-large` 零改 |
| at 越界（<1 或 >targetCount+1） | — | `invalid-index` 零改 |
| 没有打开 PDF | — | `no-open-pdf` |
| apply save:true 且无 backing file | 插入成功? | 先校验存在目标文件再插入/保存；`no-target-file` 零改（或插入后保存失败 `write-failed` 保留内存 dirty；实现先验证 target 路径后插入，失败不写内存? 明确：apply 先完整预检 source/spec/at/target，再修改内存，保存失败返回 `write-failed` 但内存修改保留 dirty 并可另存? 统一：先预检 target 可写，若失败零改; 保存失败返回 `write-failed`，回滚/保留? Contract choose: apply 的 `save:true` 先做全部校验；插入后保存失败则 undo 撤销插入并返回 `write-failed` 零变化。安全可测。 |
| undo `.insertedPages` | stack top | 删除 n 页@index，夹紧 pageIndex，invalid thumbnails，dirty；成功 |
| undo 无记录 | — | `no-undo` |

### 8.5 UI 线框（文字）

```
PDF thumbnail context menu:
 Rotate 90° · Extract page as PDF… · Move up · Move down
 Insert Pages from PDF…  ·  Delete page
┌─ Insert Pages from PDF ──────────────────────────────┐
│ Source: appendix.pdf (6 pages)                       │
│ Pages: [1-3,5      ]  (empty = all)  → 4 selected    │
│ Position: [After page 2 ▾]   → new total 7 pages     │
│ [Cancel]                          [Insert Pages]     │
└──────────────────────────────────────────────────────┘
PDF toolbar Undo remains enabled; toast: Inserted 4 pages.
```

### 8.6 性能与安全预算

- 源 PDF ≤100MB；选页 ≤300/结果 ≤2,000；PDFKit 仅按需加载插入页；插入/undo 更新缩略图失效从插入点，不重建全部；保存沿用现有 PDFKit 保存路径；大文件在后台? PDFKit 对象 MainActor 操作；Service probe/PDF load 可后台但 PDFPage/document 不能跨 actor 传递（PDFKit 类型不 Sendable）——实际在 @MainActor 同步/受控，单次操作典型 <100ms；阈值文档记；避免整份栅格化。内存：保留来源文档与 undo 计数；大量页有上限；任务取消/离开面板不清空内存未保存文档（现有 Workbench 生命周期）；源文件只读；路径校验防越界/同源/symlink。

### 8.7 实现拆解与验收矩阵

- 文件：`Features/Browsing/PDFPageInsertCore.swift`（Foundation-only 进 `tests/run.sh` 近 `PageRangeParser.swift`）、`PDFPageInsertService.swift`、`PDFWorkbenchModel.swift`（PageOp/insertPages/undo case）、`PDFViewerView.swift`（pageMenu/Sheet 入口）、`PDFPageInsertSheet.swift`、`PDFPageInsertFixtureView.swift`、`App/AutomationServer+PDF.swift`（handlers）、shared `AutomationServer.swift`（ep/routes/snapshot token）、`AutomationServer+V0945Fixtures.swift`、localization, harness/E2E/targeted。
- **Harness ≥20**：Core spec 空/单页/多段/开放范围/duplicate/out-of-range/invalid；at boundary（1,target+1,0,target+2,default）；limits 300/2000；target/source counts；result page count；undo range validation；no PDFKit.
- **定向 E2E（`pdf-insert-pages` ≥18）**：用本地 PDF fixture 生成（可用 `tests` 现有 swift PDF helper/PDFKit 或 Python? plan specify Swift helper）3页 target（含文本/页面尺寸不同）+2页 source；复制 target 到 temp，用 `/open-file` 打开并等待 PDF 工作台就绪；`GET /pdf/pages` 初始 3 页 canUndo false；`POST /pdf/pages/insert {source,spec:"1-2",at:2,save:true}` → pageCount 5/inserted2/insertionIndex 1? (at=2 means insert before page 2 i.e. after page1? Need use explicit consistent; test chooses at:3 means after page2; verify text order via pdf-text helper `page1, target2, src1, src2, target3`); source/target source hash unchanged pre-save? target copy saved changes; original source PDF hash/mtime unchanged; `POST /pdf/pages/undo` → pageCount back 3/order, canUndo false; redo insert with default at (append) and spec null (all) → 5 pages source text at end; invalid spec/out of bounds/same-source/encrypted/locked (synthetic) reject zero change; missing/no-open error; save/reopen persistence; snapshot `pdfpageinsert`; regressions `pdf-form-controls`, `pdf-cleanup`, `pdf-export-pages`, `pdf-preflight`, `pdf-security`.
- **Day-0 Go/No-Go**：核对 PDFKit page insert/undo/remove in active workbench and `save(to:)`; 用 2+3 页 fixture 在内存 Model 直接插入/undo/save 重读文本验证顺序、加密/锁定拒绝、same-source; 若 PDFKit 跨文档 page 插入在保存/释放后损坏或 undo 删除影响缩略图/pageIndex 不可控 → 限制为 append +同源? No half; 整项顺延并记录。**PDFKit 跨文档页面必须实测独立回读（非仅模型 pageCount）：保存后用 `PDFDocument(url:)`/文本顺序确认源/目标内容正确。**

### 8.8 风险与回退

- PDFKit 跨文档页生命周期（保留源 `PDFDocument` 直到插入页被使用/保存；独立保存回读校验文本顺序）；表单/批注/书签跨文档复制可能不完整（源 page 保留其 annotations? 不承诺书签重映射；保存后测试仅文本/页数/尺寸；文档明确本版不重建导航/目录）；缩略图/搜索/outline 索引失效（invalidateThumbnails(after:)、pageIndex clamp）；加密/锁定/坏 PDF/同源/symlink；内存大文件限制；`save:true` 失败必须不留下内存半插入（预检目标 + 插入后保存失败回滚 undo 并零变化）；undo 与现有 PageOp 顺序混合（rotation/delete/move then insert then undo correctly; test）; 回退：静态 merge/extract/批处理完全保留；新增 `.insertedPages` undo case不影响旧 PageOp；不改 PDF 文件格式；失败零写；可关闭 Sheet 回旧。

---

## 9. 先行已落地项

无。当前 `main` / `cd615490` 即 v0.9.44 发版文档回填后的干净基线，没有尚未发版的先行提交；`v0.9.44` 八项（P-16/B-15/A-15/F-15/W-16/V-16/I-15/O-17）与先行 API 调试面板/VideoPro 独立全屏页均已随 `v0.9.44` 发版并记录在 [ROADMAP-0.9.44-PLAN.md](ROADMAP-0.9.44-PLAN.md) §16/§17，本版不重复实现。

## 10. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

- **⑪ DPP**：本版无协议/适配器/ops 契约/执行语义变更；F-16 仅为 Studio 编辑期本地草稿恢复与保存前审查，必须复用现有 `DPPAdapterHistoryDiffCore` 与既有 `saveDraft` 保护，不新增/更改 DPP 协议字段、能力、审批或执行路径。
- **⑫ Website**：本版无站点改版内容；发版日按既有发布清单由 `release.sh` 对齐版本/下载/SHASUMS/What's New/sitemap/llms/IndexNow，不改 FAQ/页面文案。
- **⑬ desire-tools**：本版无 Rust 改动（不新增提取器/sidecar/命令；`toolDefs` 保持 **351**、不改 `tests/agent-eval.py` CASES/工具名清单）；`scripts/check-rust.sh` 仍由 `release.sh` 执行。

---

## 11. 贯穿、跨条目契约与工程约定

### 11.1 可靠性与可发现性

- **可靠性**：八项各配 Foundation-only Core（编译进 `tests/run.sh`）+ 独立定向 E2E + 相关回归；所有写盘/包/导出/草稿/导入均为“临时位置 → 回读/校验（字节+解析/SHA-256）→ 原子移入/替换 → 失败清理/回滚”；损坏本地文件回退/跳过 + loadWarning，不阻断主流程；新增持久化字段一律 Optional + 手写 `decodeIfPresent`（旧 JSON/工程兼容），导出可选字段 nil 省略；错误统一 `{ok:false, code, error:"Error: <code>"}`（桥）与可读 `message` 可按既有模式；不修改源文件/工程/文档/媒体/PDF/台账。
- **可发现性**：每个新桥端点同步 `AutomationServer.swift` `ep(...)` 文档 + `docs/BRIDGE.md`；所有新入口/Sheet 登记 `tests/targeted.json`；三语键（en/zh-Hans/zh-Hant）与 AX identifier；固定离屏 fixture 注册 `AutomationServer.panelSnapshot` 名称列表（`/panel/snapshot` ep token 同步）：`promotionbusinesspack`、`browsingdataclear`、`memoryimportpreview`、`dppstudiodraft`、`videobatchdetail`、`videoclipreplace`、`imagelayereddraft`、`pdfpageinsert`；不新增 Agent 工具名（`toolDefs` 保持 351）、不新增同步域、不新增 Rust 命令、不改能力页工具清单。
- **隐私/权限**：P-17 明文 pack 警示/禁键扫描；B-16 scope 缺失 fail-closed、不误清 default；A-16 不自动合并/不越 profile/不静默淘汰；F-16 草稿本地不进 adapter store、不自动覆盖；W-17 manifest 仅相对路径/无媒体内容；V-17 替换仅本地可读媒体/源只读；I-16 草稿独立目录/源不动；O-18 源 PDF 只读/加密锁定拒绝。所有 E2E 用封闭实例 + loopback/本地临时夹具，不在日志/响应/快照输出 sentinel 密钥/原文。

### 11.2 共享文件与拆分

| 共享文件 | 涉及项 | 拆分约定 |
|---|---|---|
| `apps/macos/Desire/App/AutomationServer.swift` | P-17/B-16/A-16/F-16/W-17/V-17/I-16/O-18 | 每项独立 ep 行 + route case + handler 调用/snapshot token；不改既有端点默认语义（B-16 `/privacy/clear` 兼容 append；W-17 现有 `/video/batch` 默认不变；O-18 新 `/pdf/pages/*`） |
| `apps/macos/Desire/App/AutomationServer+V0945Fixtures.swift` | 八项 | 独立 fixture 分发；`panelSnapshot` 在 v0944 检查后/或统一新帮助；不接真实 Store/网络（fixture 固定数据 init 备好） |
| `apps/macos/Desire/Localizable.xcstrings` | 八项 | 按项三语新增；避免大小写/省略号/重复符号生成碰撞；每项结束跑 coverage/formats |
| `tests/main.swift` / `tests/run.sh` | 八项 | 每项 harness 函数独立 append + Core SOURCES；不改既有断言 |
| `tests/targeted.json` | 八项 | 每项新 area + 脚本路径；通过 `check-targeted.py` |
| `docs/BRIDGE.md` / `docs/OFFICE-SUPPORT.md` / `CHANGELOG.md` / `WhatsNewCatalog.swift` | 八项 | 每项端点/矩阵/Unreleased 条目（`scripts/changelog.py add`）+ 0.9.45 What's New ≥3 条三语；不改已发布段 |
| `Features/Settings/PrivacySettingsSection.swift` | B-16 | 只改 Clear Browsing Data 区域（Scope Picker/历史 disable/确认/警告/Receipt），不重构 Site Data 区既有 UI |
| `Features/VideoPro/VideoEditorStore.swift` / `MultiTrackEditorView.swift` | V-17 | 加 `replaceSource`/菜单/Sheet 接线，不改导出/转码/时间线语义 |
| `Features/Agent/Memory/AgentMemoryStore.swift` / `AgentMemoryView.swift` | A-16 | 加批量导入/撤销事务与 Sheet 接线，不改 `addFact` 既有行为和 Markdown 解析格式 |
| `Features/ImagePro/ImageEditorSession.swift` / `ImageEditorDocument.swift` | I-16 | 草稿 snapshot/restore/clear/status 接线，不改 `.desimage` schema/保存审计/compact |
| `Features/Browsing/PDFWorkbenchModel.swift` / `PDFViewerView.swift` | O-18 | 接入页面插入+undo 记录/菜单/Sheet，不改静态 merge/extract/批处理/PDF 加密策略 |
| `Features/Jobs/JobControl.swift` / `JobDetailView.swift` | W-17 | 加 `videoBatch` cancel 分支/摘要视图，不改 Office/Image 批处理分支 |

### 11.3 统一约定

- Swift：`@MainActor` 默认隔离、strict concurrency；Core Foundation-only（允许系统 `CryptoKit` 如既有 report Core）进 harness；新文件自动纳入 file-system-synchronized group；无新第三方依赖；桥 JSON 编码标量须 `.fragmentsAllowed`；不引入 Rust/不触碰 `/Applications/Desire.app`。
- 模型：新增字段 Optional + `decodeIfPresent`/`encodeIfPresent`；校验上限/路径安全/禁键扫描复用现有模型规则；不改变现有同步域键集合；导入/历史不写新墓碑；跨版本旧文件可读。
- UI：遵守 Feature 三层/Views Components 归属；不写 `Color.accentColor`、不直接 `UserDefaults.standard`（走 `AppPrefs.defaults`）；新敏感操作有确认/取消；固定离屏快照数据在 init 备好；三语/ AX；离线快照与桥驱动验证，不要求前台/授权窗。
- 测试：每项自身 hash/E2E/回归完成后才提交；不发版/不推送直到用户「发」；测试脚本遵守 `e2e_guard.py` 实例寻址、封闭 data-dir、`finally` 清理自己创建的文件/记录 ID/端点；环境不具备返回 3 不算通过。

---

## 12. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 12.1 五维能力证据（每项验收按此）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-17 | schema/九类白名单/禁键/16MB/20k 校验 | `PromotionStore.snapshot` + Service export/preview/apply + `PromotionView` 入口/桥 | Pack 导出回执、导入预览计数/警示/新增/跳过 | pack 文件可带离；台账记录重启保留；既有台账/设备本地不动 | 禁键/坏包/超限/篡改/stale/确认缺失拒绝零写；保存失败回滚 |
| B-16 | Scope 字符串/选择校验/历史范围能力 | `BrowsingDataClearCore/Service` → clear 前解析目标 + WebKit removeData + scoped HistoryStore + UI/桥 | Scope picker/确认文案/历史禁用/结果/超时警告 | 无新持久化；既有 profile/history 存储保持一致 | 删除/不存在 scope `scope-unavailable` 不回落 default；并发 `clear-busy`；容器/WebApp 不误清历史 |
| A-16 | Parse/分类/容量 200/planHash 校验 | MemoryImportPlanCore + Store 批量 apply/undo + Sheet/桥 | 预览新/重复/复核/无效范围/容量/选择；导入回执；撤销 | undo 记录本地可重启；事实/墓碑走正常 store 持久化 | 坏文件/超限/过期/stale/cap/undo-conflict 零改或明确拒绝；不静默淘汰 |
| F-16 | Draft schema/字段/1MB/20 条/key 校验 | DraftCore/Store/Service + Studio onChange/banner/review + 桥 | 草稿恢复/丢弃/保存前差异/风险/草稿保存状态 | 草稿落本地目录可重启；成功保存后清除 | 损坏草稿 skip+warning 不阻塞；protocol 不可读拒绝 diff/保存；不自动覆盖/安装 |
| W-17 | Manifest schema/路径/caps/状态码 | VideoBatchManifestCore + Store start/manifest/retry/cancel + JobDetail/桥 | 摘要计数/失败码/重试失败项/取消结果 | manifest+`.bak` 重启可读；旧成功产物保留 | concat 拒 retry；坏 manifest/路径逃逸/manifest 写失败拒绝；取消间项、已输出保留 |
| V-17 | Clip/Probe 规则/保留与清理清单 | ClipReplaceCore + Service AVAsset/ImageIO 探针 + Store commit + 菜单/桥 | 替换确认（旧/新源/跨度/保留/清除/标签选项）与一步 undo | Clip 存工程/项目 pack，重开保留替换源与编辑 | 源缺失/不可读/类型/过短/同源/并发 clip 改动都零改；重复 apply 校验 |
| I-16 | Draft envelope/manifest/bitmap+mask/字节上限 | DraftCore + structured IO + Session snapshot/restore/clear + 桥 status | 恢复 N 层/蒙版/裁切/文字；损坏回退像素提示 | 结构化 draft 目录可重启恢复；保存/放弃清除 | 损坏/超限结构化回退像素不阻塞；源/工程文件只读；未命名会话隔离 |
| O-18 | Plan 页范围/索引/300/2000 校验 | PDFPageInsertCore + Service/PDFWorkbenchModel insert+undo + Sheet/桥 | 插入前预检（选页数/新总页数）→插入/撤销/保存回读 | 工作台内存改动经现有保存落盘；重开页序/文本保留 | 加密/锁定/同源/坏范围/越界/无目标/保存失败零改或回滚；undo 缺记录 no-undo |

### 12.2 定向 E2E 与回归矩阵（目标数；落地实测回填）

| 条目 | 新定向 E2E（area / 目标） | 直接回归（现有 targeted area） | Harness 目标 |
|---|---|---|---|
| P-17 | `promotion-business-pack` ≥20 | `promotion-accounts`、`promotion-sessions`、`promotion-metrics-provenance`、`promotion-publication`、`promotion-post-revisions` | ≥25 |
| B-16 | `browsing-data-clear-scope` ≥18 | `sitedata-scope`、`clear-on-quit`、`privacy-scope` | ≥20 |
| A-16 | `memory-import-preview` ≥18 | `memory-scope`、`memory-profile`、`memory-provenance`、`image-memory-budget` | ≥24 |
| F-16 | `dpp-studio-draft` ≥18 | `dpp-studio-preview`、`dpp-studio-repair`、`dpp-studio-trial`、`dpp-adapter-history`、`dpp-adapter-history-diff` | ≥20 |
| W-17 | `video-batch-retry` ≥18 | `jobs-panel`、`job-chain`、`office-batch-retry`、`videopro` | ≥20 |
| V-17 | `video-clip-replace` ≥18 | `video-linked-clips`、`video-audio-fx`、`video-lut-export`、`video-project-pack`、`video-preview-lifecycle` | ≥18 |
| I-16 | `image-layered-draft` ≥18 | `imagepro`、`image-stack`、`image-project-save`、`image-object-preservation`、`image-memory-budget` | ≥20 |
| O-18 | `pdf-insert-pages` ≥18 | `pdf-form-controls`、`pdf-cleanup`、`pdf-export-pages`、`pdf-preflight`、`pdf-security` | ≥20 |

- 所有新 E2E 封闭/自动/后台；loopback 仅本地 PDF/HTTP/媒体夹具；脚本 `try/finally` 清理临时目录/自己创建记录/端点；不触 `/Applications/Desire.app`、不要求前台/授权窗。新定向检查登记 `tests/targeted.json`；既有 git 钩子/静态门 (`check-routes.py`/`check-targeted.py`/`check-conventions.py`/本地化/What's New) 全过。
- 发版默认闸门 `scripts/release-gates.sh 0.9.45`（Release 增量构建 + smoke 48/48）；本版不改会话循环/审批/WebView 容器/启动路径（B-16 只触 PrivacySettingsSection/Clear 服务，W/V/I/O 不触回合核心），190/agent-eval/perf 默认 skipped；若实施触达共享核心则按 `VERSION-PLANNING §4.2` 点名补跑并记录。

### 12.3 第 0 天 Go/No-Go（编码前最小验证，失败整项顺延并记录）

| 条目 | 第 0 天检查 | Go 条件 | No-Go 处置 |
|---|---|---|---|
| P-17 | 读 PromotionStore 九键+设备本地键/Backup 域；内存 fixture 九类小包 export→preview→apply | 九类可无损 Codable、设备本地/墓碑不出现、add-only/拒绝路径真值成立 | 无法隔离会话/密钥/回滚 → 整项顺延，不半交 |
| B-16 | 建 default+profile 两 store，核对 SiteDataScope/HistoryStore scoped API；跑 clear 真值表 | 两 store 可独立验证；scope 缺失在 mutation 前拒绝；历史只清对应档案/default | 无法控制 WebKit clear 或历史作用域 → 缩小到确认节点+文档？不半交，顺延 |
| A-16 | 构造 5 existing + 10 parsed（dup/conflict/invalid/new/pinned）跑 Core+Store | 分类/容量/哈希/撤销真值成立；导入零淘汰、墓碑正常 | 无法保证 200 cap 不淘汰/undo 不误删 → 整项顺延 |
| F-16 | Studio 字段快照→草稿 JSON roundtrip→重启读取；核对 `saveDraft`/diff Core 接口 | 全部编辑字段可恢复；diff 复用历史 Core；不触发 saveDraft/启用 | 字段不能完整捕获/无法避免自动安装 → 整项顺延 |
| W-17 | 2 good+1 bad 视频夹具/Office manifest 模式；Core manifest/retry/cancel + Store 输出避让 | manifest 逐项、只重试失败、旧输出 hash/mtime 不变、cancel 文件间有效 | 源目录定位/输出避让/取消不可靠 → 缩小只 manifest+retry 至无取消？仍不半交，顺延 |
| V-17 | 两段 ffmpeg 2s 源 + 构造含 speed/effect/keyframe/mask 的 Clip；Core replace/apply/undo | 全部字段保留/清源派生/短源拒/一步 undo/源只读成立 | 源派生字段无法穷举或导出与导出语义不成立 → 整项顺延 |
| I-16 | 2 层+mask 小图 structured draft 写→新会话 restore；大图层上限/耗时 | layer/mask/text/crop/滤镜完整恢复；坏结构化回退像素；源不动 | 无法可靠恢复蒙版/位图或 detached 捕获 race 不可控 → 整项顺延 |
| O-18 | PDFKit 3 页 target+2 页 source 在 Model 插入/undo/save 后独立 `PDFDocument` 回读文本顺序 | 页插入/undo/保存回读/加密锁定拒绝真值成立；源不变 | 跨文档页保存后损坏/undo 索引不可控 → 整项顺延或限制为 append（须重新定契约记录，不半交） |

---

## 13. 批次、依赖与提交顺序（用户说「按默认开始」后）

1. **批 A（⑧ 运营 + ① 浏览器）**：`P-17` 业务台账包（旗舰）+ `B-16` Clear Browsing Data scope；独立提交/定向/回归/快照。P-17 依赖 PromotionStore 九类模型与备份边界；B-16 依赖 SiteDataScope/HistoryStore/PrivacySettingsSection。
2. **批 B（② Agent + ③ 融合）**：`A-16` 记忆导入预览/撤销 + `F-16` Studio 草稿恢复/审查；独立提交。A-16 依赖 MemoryImport/MemoryConflict/AgentMemoryStore；F-16 依赖 DPPStudioSheet/DPPAdapterHistoryDiffCore/Store。
3. **批 C（④ 自动化 + ⑤ VideoPro）**：`W-17` 视频批量 manifest/补跑/取消 + `V-17` 替换片段素材保留特效；独立提交。W-17 依赖 VideoBatchStore/JobControl/Office 模式；V-17 依赖 TimelineCore/VideoEditorStore/MultiTrackEditorView。
4. **批 D（⑥ ImagePro + ⑦ 办公）**：`I-16` 分层崩溃草稿 + `O-18` PDF 工作台插入页撤销；独立提交。I-16 依赖 ImageEditorDraft/ImageEditorSession/ProjectManifest；O-18 依赖 PDFWorkbenchModel/PDFViewerView/PageRangeParser。
5. **收口**：八项各自回归 + 静态门 + 三语/AX/8 快照 + `docs/BRIDGE.md`/`docs/OFFICE-SUPPORT.md`/相关模块文档 + `CHANGELOG.md [Unreleased]`（逐项 `scripts/changelog.py add`）+ `WhatsNewCatalog` 0.9.45 ≥3 条三语 + 本稿 §16 实施记录；每项独立 commit（不混 unrelated）；不推送/不发版直到用户明确说「发」；`release/v0.9.45` 由发版脚本创建，tag 钉在验证过 SHA。

- **依赖关系**：P-17 不改账号会话/同步协议/发布链；B-16 不改 Site Data 列表/PrivacyScope 矩阵；A-16 不改 Markdown 语法/冲突算法/usage；F-16 不改 adapter schema/历史/安装启用；W-17 不改转码/导出引擎/旧 job 字段；V-17 不改工程 schema/导出/渲染；I-16 不改 `.desimage` 保存/工程包/审计；O-18 不改静态合并/PDF 策略/批处理。八项不新增同步域、不新增 Agent 工具名、不新增 Rust 命令、不新建队列/包格式。
- **容量不足裁剪顺序**：`O-18 → I-16 → V-17 → W-17 → F-16 → A-16 → B-16 → P-17`；P-17 除 Day0 失败否则保底。

---

## 14. 开放问题、风险登记与候补池

### 14.1 开放问题（不阻塞默认开工）

见 §0.4 的 8 组默认决策；其中若用户审定希望改变：P-17 加密/替换合并策略、B-16 shared-session 直接拒绝或允许、A-16 是否支持多步撤销、F-16 是否恢复验证时间戳、W-17 是否让 retry 新建独立输出目录、V-17 是否自动更新 label、I-16 是否保留 old pixel 回退、O-18 是否把插入限制为 append—均可在实施前调整，不改变其余条目范围。

### 14.2 风险总表

| 风险 | 影响 | 触发/检测 | 缓解/回退 |
|---|---|---|---|
| 本地明文 pack 泄露运营/互动/草稿 | 隐私 | P-17 导出文件被分享/日志回显 | 明示未加密提示；禁键扫描；回执/日志仅路径/计数/hash；不自动同步/上传 |
| 导入卡/包/保存失败产生半截台账 | 数据完整性 | E2E 注入超限/篡改/Store 失败 | 预览/planHash/confirm；全量校验后单次 Store apply；失败回滚九类数组/保存旧值 |
| Clear 错清 Default/误清其他档案历史 | 数据丢失 | B-16 Scope 缺失/删除/共享会话 | 执行前解析现存 scope；缺失 `scope-unavailable` 不 fallback；container/webapp 历史跳过+warning；确认文案 scopeTitle |
| WebKit removeData 超时假完成 | 用户误判 | timeout 回执/日志 | 15s 超时 `webDataCompleted:false`+warning，不伪造完成；UI 明示 |
| Memory 导入静默淘汰/误删撤销已改事实 | 记忆数据 | 容量 200 边界、undo conflict | cap-exceeded 拒绝、不调用旧 addFact 淘汰；undo 校验 content/pinned 全同才删；tombstone 走现有路径 |
| DPP 草稿自动覆盖/启用适配器 | 配置/安全 | 草稿恢复或保存前审查走错分支 | 草稿独立目录仅编辑态，不调用 saveDraft/enable；`base-changed` 警告；覆盖需 Review confirm；preview 模式禁用 |
| Video batch 重复输出/源目录错位 | 文件/磁盘 | retry 后旧输出 hash、source-folder mismatch | 相对路径+父目录固定；done outputs 集合避让；manifest 校验；concat 拒 retry；cancel 不夸称中断当前渲染 |
| Replace 保留源派生字段/reversed/deflicker 旧值 | 输出错误 | 逐字段 harness+像素 E2E | 明列 preserved/cleared；清源派生字段；独立一帧导出验证；源只读 |
| Layered draft 编解码丢蒙版/层/并发读 | 恢复错误/卡顿 | structured roundtrip + 大图耗时 | manifest+bitmap/mask 校验/字节上限/后台写；失败像素回退；源未保存不改 |
| PDFKit 插入页/undo 损坏/索引丢失 | 文件损坏/崩溃 | 3+2 页保存后独立 PDFDocument 回读/多 op undo | 源文档保活至操作结束；insertPages 前置校验；独立回读失败整项回退/顺延；不改静态合并 |
| 共享 AutomationServer/本地化冲突 | 构建/闸门红 | 逐项 hunk、check-routes、symbols | 按项提交与本地化扫描；`GenerateStringSymbols` 碰撞单键；构建前 `run.sh` 全静态门 |

### 14.3 候补池（2026-12-20 审计发现但本版未取，后续迭代逐步完善）

以下为 2026-12-20 对 `cd615490` 审计得到的真实候选（未交付/未发版，不是本版承诺）；保留到后续版本按真实需求/证据再取项并重新 grep 复核（不因本版未选而丢弃）：

| 主题 | 后续候选（建议 ID） | 现状证据要点 | 后续方向 |
|---|---|---|---|
| ① 浏览器 | **B-17** Reader 视图内查找与打印 | `FindBar`/打印始终作用于隐藏原页 `ContentView.swift:1317-1385`/`BrowsingActions.swift:351-361`；`ReaderController` 无 find API | Reader webview 路由/JS 复用，弱注册表 |
| ① 浏览器 | **B-18** 书签健康重定向预览/批量更新/撤销 | `BookmarkLinkChecker` 已检出 redirected，但 `BookmarkHealthSheet.swift:146-169` 只显示 manual | 复用 BookmarkStore.update/dedupe undo，planHash/confirm |
| ② Agent | **A-17** 月度用量/成本报告与包导出 | `UsageStats`/`CostBudgetCore` 已按月/模型派生，`AgentStatsView` 无月报导出 | 白名单月报 Core+export/verify，不输出正文 |
| ② Agent | **A-18** 会话 fork 谱系与分支导航 | `forkConversation` 只复制消息/标题前缀，`Conversation` 无 forkOrigin | Optional forkOrigin+tree Core；不改继承语义 |
| ③ 融合 | **F-17** DPP 生效声明来源/优先级检查器 | `DPPAdapterStore:59-65` 按名称选适配器，`DesireProtocol.merged` 覆盖无来源记录 | 只读解析审计/DevTools，不改合并规则 |
| ③ 融合 | **F-18** DPP Action 参数契约 preflight | approval gate 先于 `pageAction` 参数校验（`AgentSessionStore:4526`/`BrowserToolProvider+DOMTools:1459-1485`） | 审批前校验 required/type/模板，零值回显 |
| ④ 自动化 | **W-18** 触发决策日志与 webhook 202 运行关联 | `TaskTriggerCenter`/`WebhookTriggerServer` 只覆写 lastSkipReason/单条 auth failure；202 仅 workflowID | 脱敏 journal+runId 关联，不改 200 响应体 |
| ⑤ VideoPro | **V-18** 时间线 In/Out 范围导出 | 导出引擎已支持 range（`VideoExportEngine`/`VideoProCommands:2124-2129`），Project 无范围/UI | Optional range+retry/parity 接线，持久化范围 |
| ⑤ VideoPro | **V-19** 工程内自定义调色预设 | `ColorPreset` 固定枚举，`ColorGrade` 无用户 look 集合 | Project Optional looks（仅滑杆、保 LUT） |
| ⑥ ImagePro | **I-17** 帧序列/逐帧延时 `.desimage` 往返 | `ImageEditorDocument:75-79` 仅内存，重开 `.py:763-765` 清空 | Manifest Optional frame fields+restore |
| ⑥ ImagePro | **I-18** 单图导出水印与预览 | `ImageWatermarkRenderer` 仅 Agent 工具使用，导出 Sheet 无入口 | 导出参数+预览+格式守卫，非破坏性 |
| ⑦ 办公 | **O-19** XLSX 工作表管理 | `SpreadsheetViewerView.sheetTabs:839-870` 只切换/展示；`SpreadsheetXLSXWriter` 假设 sheetN 序号 | 关系解析+sheet add/dup/rename/delete/reorder，先评估 |
| ⑦ 办公 | **O-20** PPTX 插入文字页 | `PresentationViewerView` 仅 Insert Image Slide；`PPTXSlideStructureCore.inserting` 隐藏继承需注意 | 文字页 XML/rels/types 与独立回读 |
| ⑦ 办公 | **O-21** CSV/TSV 保存保留分隔符/编码/BOM/换行 | 读取 sniff 分隔符/GB18030，保存固定逗号/UTF-8 LF（`SpreadsheetViewerView:327-356`） | 记住方言跨保存，S 级数据保持 |
| ⑧ 运营 | **P-18** 实验结论证据快照与决策历史 | `PromotionExperiment.Report` 即时重算；`setExperimentDecision` 只覆盖决策 | 快照/哈希/理由/历史，保留决策不可变 |
| ⑧ 运营 | **P-19** Runbook 自定义步骤/备注/完成记录 | `PromotionRunbookStep` 已有 note/doneAt 但无编辑/桥/UI | 自定义步骤 Core/Store/Sheet，复用日历冲突规则 |
| 全局暂缓 | F-06/W-07/V-05/V-06/I-06/O-05/O-07/P-01/P-02/P-04/P-05 | 原候补池门槛/独立 spike/真实 L4 授权 | 原条件不变；不纳入本版 |

### 14.4 实施顺序/DoD

- 每项落地顺序：Core（Foundation-only，先写 harness 断言）→ Store/Service（持久化/事务/恢复）→ 桥/ep（失败码/路径安全/禁键）→ UI/Sheet/Fixture/AX/三语 → 定向 E2E + 相关回归 + snapshot PNG → docs/CHANGELOG/What's New；逐项 commit，独立可回退。
- DoD：Core 进 `tests/run.sh` 且 harness 全过；新 targeted E2E 全过（环境不可用 exit 3 不算通过，注明）；相关回归全过；`bash tests/run.sh` 静态门（routes/targeted/conventions/localization/What's New）全过；Debug clean build 0 error/0 warning；所有新桥端点/ep/BRIDGE/快照 token/AX/三语齐全；不改同步域/Rust/toolDefs；无源文件/密钥泄漏；用户未说「发」不推送/不发版。

---

## 15. 规划检查记录（2026-12-20）

- 已按 `docs/VERSION-PLANNING.md` §3 核对：规划稿含状态头/基线/参考分析/版本号规则/主题分布/核实先于规划/不做；八主题各 ≥1 新项（① B-16、② A-16、③ F-16、④ W-17、⑤ V-17、⑥ I-16、⑦ O-18、⑧ P-17 P0 旗舰）；主题地图/范围守卫/已拍板默认 D1–D10/开放问题/可选轨道 0/跨条目契约/UI 线框/状态机与真值表/错误码/性能安全预算/五维能力证据/统一验证矩阵/第 0 天 Go-No/批次依赖/风险表/候补池/DoD 齐全。
- 2026-12-20 重新读码复核基线：`main` `cd615490`（v0.9.44 已发版，tag `v0.9.44` → `29969aca` / 构建 685；闸门回执 `f35214a7`；v0.9.44 八项、harness 9762/0、本地化 10338 键、What's New 50 条最新 0.9.44、Debug clean build 0 警告、双架构 Release 各 0 警告；`main` 无未发版先行提交）。新候选 ID B-16/A-16/F-16/W-17/V-17/I-16/O-18/P-17 已核对未在旧稿/候补池占用；旧候补/暂缓门槛保留在 §14.3 与 [ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md)。
- 本稿只新增规划与索引文档（未改产品代码、未构建、未跑测试、未推送、未发版）；后续进入实施前按本稿 §12.3 第 0 天 Go/No-Go 再做最小验证。

---

## 16. 实施记录（2026-12-20）

> 分支 `feat/v0.9.45`（基线 `main` `cd615490`；规划提交 `2482eea9`）。八项各自独立提交 + 共享接线/修复/测试提交；发版前实施与验证记录见 §16，2026-12-20 用户「发」后按 [VERSION-PLANNING.md](VERSION-PLANNING.md) §5 完成发版，见 §17。

### 16.1 独立提交与验证结果

| 条目 | 提交 | 核心落地 | 定向 E2E | 回归 |
|---|---|---|---|---|
| P-17（⑧ P0 旗舰） | `a8a32f07` | `PromotionBusinessPackCore/Service/Sheet/FixtureView` + `PromotionStore.businessPackSnapshot/applyBusinessImport` + `PromotionView` 入口 + `AutomationServer+PromotionBusinessPack`（`/promotion/business/export|import/preview|import/apply`）；schema `promotion-business-pack/1`，九类台账/16MB/20k/禁键/原子写不覆盖；只读预览+10min planHash，add-only 合并、unbound 账号、零设备本地/密钥/墓碑；快照 `promotionbusinesspack` | `promotion-business-pack` **64/64** | `promotion-accounts`、`promotion-sessions`、`promotion-metrics-provenance`、`promotion-publication` 40/40、`promotion-post-revisions` 37/37 全过 |
| B-16（①） | `ae1ee013` | `BrowsingDataClearCore/Service/FixtureView` + `PrivacySettingsSection` Scope Picker + `AutomationServer+BrowsingDataClear`；`scope` default/profile/container/webapp，缺失/已删 `scope-unavailable` 不回落，历史仅 default/profile，15s removeData 超时诚实回报，`clear-busy`；快照 `browsingdataclear` | `browsing-data-clear-scope` **58/58** | `sitedata-scope` 9/9、`privacy-scope` 18/18、`clear-on-quit` 12/12 全过 |
| A-16（②） | `36d8c584` + 修复 `b59a9c33` | `MemoryImportPlanCore/Service/Sheet/FixtureView` + `AgentMemoryStore.applyImport/undoImport` 原子批量/撤销 + `AgentMemoryView` 预览入口 + `AutomationServer+MemoryImport`（`/memory/import/preview|apply|undo`）；分类/200 容量门禁/planHash 10min/confirm/子集/tombstone undo；修复 `/memory/facts/add` 误用模型档案 ID、Markdown 导出缩进“相关”子项误判事实、JSONEncoder 非确定性导致提交校验失败 | `memory-import-preview` **55/55** | `memory-scope` 9/9、`memory-profile` 20/20、`memory-provenance` 14/14、`image-memory-budget` 17/17 全过 |
| F-16（③） | `da10dbdd` | `DPPStudioDraftCore/Store/Service/ReviewSheet/FixtureView` + `DPPStudioSheet` 防抖自动保存/恢复/丢弃/覆盖前差异审查（复用 `DPPAdapterHistoryDiffCore`）+ `AutomationServer+DPPStudioDrafts`（`GET /dpp/studio/drafts|detail`、`POST .../save|discard|diff`）；本地草稿 ≤20/1MB/损坏跳过/临时写回读原子，不自动保存/安装/启用适配器；快照 `dppstudiodraft` | `dpp-studio-draft` **26/26** | `dpp-studio-preview`、`dpp-studio-repair`、`dpp-studio-trial` 26/26、`dpp-adapter-history` 20/20、`dpp-adapter-history-diff` 25/25 全过 |
| W-17（④） | `f8da90e0` | `VideoBatchManifestCore` + `VideoBatchStore` 逐项 manifest/retry/cancel + `VideoBatchSummaryView/FixtureView` + `JobControl`/`JobDetailView` + `AutomationServer+VideoBatchManifest`（`POST /video/batch/retry`、`GET /video/batch/manifest`、DEBUG hold）；相对路径/≤5000/1MB/`.bak` 原子；只重试 failed 保留 done 输出；concat 拒绝、文件间取消；快照 `videobatchdetail` | `video-batch-retry` **25/25** | `jobs-panel`、`job-chain` 58/58 + E82 12/12、`office-batch-retry` 18/18、`videopro` 202/202 全过 |
| V-17（⑤） | `d1e3b26b` | `VideoClipReplaceCore/Service/Sheet/FixtureView` + `VideoEditorStore.replaceSource`（一次 commit/一步 undo）+ `MultiTrackEditorView` 菜单 + `AutomationServer+VideoClipReplace`（`/video/project/clips/replace/preview|apply`）；保留时间/特效/蒙版/关键帧/音频 FX/调色 LUT/转场/链接，清 `reversed/deflicker`；快照 `videoclipreplace` | `video-clip-replace` **49/49** | `video-linked-clips` 17/17、`video-audio-fx` 23/23、`video-lut-export` 17/17、`video-project-pack` 20/20、`video-preview-lifecycle` 16/16 全过 |
| I-16（⑥） | `85419d43` + 修复 `385f6874` | `ImageEditorDraftCore` + `ImageEditorDraft` 结构化 `.draft` 目录/旧像素回退 + `ImageEditorSession` 按文档草稿键/自动恢复/清两代 + `ImageEditorDocument.restoreProjectForDraft` + `ImageEditorView` 自动保存触发 + `ImageEditorCommands` draft 状态增量 + `ImageDraftFixtureView`；修复 `CITemperatureAndTint` 标量传参崩溃（改 CIVector）；快照 `imagelayereddraft` | `image-layered-draft` **31/31** | `image-memory-budget` 17/17、`imagepro` 40/40（裁剪断言改非破坏 cropRect）、`image-stack` 8/8、`image-project-save` 16/16、`image-object-preservation` 21/21 全过 |
| O-18（⑦） | `b72f2d75` + 修复 `4f777ff0` | `PDFPageInsertCore/Service/Sheet/FixtureView` + `PDFWorkbenchModel.insertPages/.insertedPages undo/rollback` + `PDFViewerView` 页菜单/Sheet + `AutomationServer+PDFPageInsert`（`GET /pdf/pages`、`POST /pdf/pages/insert|undo`）；范围/槽位/上限/加密锁定/同源拒绝、保存回读验证回滚；关闭 PDF 标签清 registry；快照 `pdfpageinsert` | `pdf-insert-pages` **36/36** | `pdf-form-controls`、`pdf-cleanup` 44/44、`pdf-export-pages` 5/5、`pdf-preflight` 16/16、`pdf-security` 15/15 全过 |
| 共享接线/修复 | `8b3dfa9c`、`089091d4`、`49d97b68`、`ae5491ff` 等 | `AutomationServer` 8 项 ep/route/panel snapshot token、`AutomationServer+V0945Fixtures`、`Localizable.xcstrings` 三语（修省略号符号碰撞保留单键）、`tests/run.sh` 8 个 Core+harness、`tests/main.swift`、`tests/targeted.json`、`BRIDGE.md`/`OFFICE-SUPPORT.md`/`MODULE-IMAGEPRO.md`/`MODULE-VIDEOPRO.md`；退出前清 SwiftUI sheet 状态修复作业面板退出；ImagePro/VideoPro 回归测试期望更新（W-17 manifest、非破坏裁剪、代理时序） | 8 项新定向合计 **344/344** | 35 个相关回归面全过 |

- **Harness**：`tests/run.sh` **10164/0**（基线 9762；新增八项 Core 断言与 MemoryImport 缩进相关项断言）；`check-routes.py` 通过；`check-targeted.py` **375** 个改动面（+8）；`check-conventions.py`、`check-localization-coverage.py`、`check-whatsnew.py --require 0.9.45` 全过。
- **本地化 / What's New / CHANGELOG**：本地化 **10495** 键（+157；三语齐全、无死键、无省略号碰撞）；What's New **51** 个版本记录最新 **0.9.45**（4 条三语亮点）；`CHANGELOG.md` `[Unreleased]` 由 `scripts/changelog.py add` 追加 8 条（未冻结）。
- **构建**：Debug clean build **0 error / 0 warning**（Xcode 27.3；`SWIFT_ENABLE_BATCH_MODE=NO` 作为 build setting 规避本机大文件批编译内存病理）；未改 Rust/未新增 Agent 工具名（351）/未改同步域。
- **发版前状态**：上述实施/验证均在 `feat/v0.9.45` 完成；2026-12-20 用户「发」后执行 `scripts/release-gates.sh 0.9.45` + `scripts/release.sh 0.9.45`（回执 `66b0702d`、冻结提交 `503b3702`），详见 §17。

### 16.2 实施中发现并修复的问题（与规划偏差记录）

- **A-16 既有路由档案错配**：`/memory/facts/add` 原把 `aiPreference.activeProfile?.id`（模型档案）当记忆档案 ID；改为 `ProfileStore.shared.activeProfileID`（浏览器档案），默认事实归 Default；`memory-provenance` 仍通过。
- **A-16 Markdown 导出相关互链**：`MemoryKB.render` 的 `  - 相关：…` 缩进子项原被 `MemoryImport.parse` 当事实；解析器跳过缩进子项，harness 加断言。
- **A-16 原子提交编码校验**：`JSONEncoder` 键序不稳定导致 `applyImport` 重编码比对误报 `write-failed`；两次编码统一 `.sortedKeys` 确定性配置。
- **I-16 色温调整崩溃**：`ImagePipelineRenderer.renderAdjustments` 给 `CITemperatureAndTint` 的 `inputNeutral/inputTargetNeutral` 传标量导致 `NSInvalidArgumentException`（AppKit `_crashOnException`）；改为 `CIVector(x: Kelvin, y: tint)` 并保持正温度偏暖/正 tint 偏绿语义。
- **O-18 关闭标签登记残留**：`PDFWorkbenchRegistry` weak model 被 SwiftUI 视图短留，关闭 PDF 标签后 `/pdf/pages` 仍报旧模型；`TabManager.tearDown` 调用 `PDFWorkbenchRegistry.shared.unregister(fileURL:)` 清登记。
- **作业面板退出修复**：macOS 27 SwiftUI `.sheet` 在 `endSheet/close` 后因 `isPresented` 仍为 true 重新挂回，AppKit 以 “blocked by modal sheet” 中止退出；新增 `.desireDismissPanelsForTermination` 通知，`Toolbar` 退出前把本地 sheet/popover 状态置 false，`job-chain` 58/58 恢复。
- **回归测试期望更新（非放宽产品断言）**：W-17 manifest 使 `video-pro-e2e.py` 批量输出目录多出 `manifest.json/.bak`（测试过滤 manifest）；ImagePro 合成裁剪自 v0.9.22 为非破坏 `cropRect`（测试改校验导出 550×400 + 画布 800×600）；`video-pro-e2e.py` 代理删除等待条件修为等待原片回退；B-16 默认作用域标题按系统三语匹配；F-16 适配器导入后显式禁用；V-17 测试 LUT 改为标准 red-fastest 顺序、忽略 `selected` 瞬态字段、A-16 夹具去近重复。
- **偏差点**：F-16 草稿列表上限 20、A-16 200 容量门禁、W-17 取消按文件间检查、V-17 保留/清空清单、I-16 120 层/50MB 单资产/500MB 总预算、O-18 300 选页/2000 结果/100MB 均按计划默认落地；无剪裁、无新增同步域/工具名/Rust 命令。

---

## 17. 发版记录（2026-12-20）

- 用户明确说「发」。`feat/v0.9.45`（`7216f6db`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.45` 在 main 提交回执 **`66b0702d`**（针对 `7216f6db`：`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped），回执提交后 release 分支继承。
- `DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh bash scripts/release.sh 0.9.45` 创建并推送 `release/v0.9.45`，冻结提交 **`503b3702`**（全 SHA `503b37021ce766d46cfd67c31b163eb8b94d592f`；版本 0.9.45 / 构建 **686**；CHANGELOG 冻结 + website zh/en/llms.txt/sitemap + pbxproj 同步；脚本内 `tests/run.sh` **10164/0**、本地化 **10495** 键（格式 1307 键 0 问题）、What's New **51** 条最新 0.9.45、`check-rust.sh` fmt/clippy/test 全过、闸门回执/版本断言通过）。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB07C4F1DC2A0403508874B6EBE6A98F04`，Team `F8JZTX6J52`，`Apple Development: WenQiang Zhao (FXD98A98Q5)`）完成双架构 Release 构建（arm64/x86_64 各 **0 警告**）与签名/打包/上传/回验：arm64 `Desire-v0.9.45-macos-arm64.zip` **81,697,149 B** SHA-256 `5c88b981d84b651677c4fc106526f5a54c2d68f91f84ddd48662e382f384d38d`；x86_64 `Desire-v0.9.45-macos-x86_64.zip` **85,958,571 B** SHA-256 `5c9f05c73501e910f3e6239ca798561327642a5f03b93010ec1f97ea2d1714ad`；`SHASUMS256.txt` **195 B** SHA-256 `4df1ec560e67588e427a3b740fba4ad226e761a5b1ee9f45ec95921bdf948225`；`rollout.json` **35 B** SHA-256 `7b53cdd5222b561b62665a61884d0f41a1b86532e929f80f53b40e1b014972b6`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）。
- tag `v0.9.45` → `503b37021ce766d46cfd67c31b163eb8b94d592f`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.45 ；`release/v0.9.45` 已 ff 合回 main 并推送（`503b3702`）；文档回填本文件 §16/§17、`docs/ROADMAP.md`/`docs/README.md`/`docs/ROADMAP-BACKLOG.md`/`docs/AGENT-HISTORY.md`（tag 仍指 `503b3702`）。
