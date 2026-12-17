# v0.9.35 规划稿（2026-12-17）—— 运营有据 · 行动有界 · 交付有证

> **状态**：**已发版**（2026-12-17，tag `v0.9.35` → `807ce9ea` / 构建 **676**；`feat/v0.9.35` 实现九项独立提交，`release/v0.9.35` 冻结并已合回 main；详见 §15）。基线：`main` / `5e0a94a8`（v0.9.34 已发版 + 运营专项合入 + 第八主题「运营能力」规划规范）。
> **主题**：八个产品主题全部覆盖，**侧重 ⑧ 运营能力（2 项）**：① 浏览器 **B-07**；② Agent **A-07**；③ 融合 **F-05**；④ 自动化 **W-08**；⑤ VideoPro **V-07**；⑥ ImagePro **I-04**；⑦ 办公 **O-08**；⑧ 运营 **P-06 + P-03**。
> **参考文档的定位**：`docs/ANALYSIS-*.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/OPERATIONS-*.md`、`docs/ROADMAP-BACKLOG.md` 只作**取项与方向辅助参考**，不是事实结论、不是固定范围、不是交付承诺；所有现状依据均以本稿在当前源码的复核为准；分析报告原文不改写，后续只在末尾追加结论链接。**合理未取候选不丢弃**，保留在 §13 与 `ROADMAP-BACKLOG.md`。
> **范围守卫**：不自动公开发布/回复/私信；不刷量/不虚假互动/不绕平台规则；不新增同步域（promotion 既有域内可选字段先核服务端白名单）；不另建平台脚本/任务引擎；不重写 Agent 回合/审批/压缩；不重写 VideoPro/ImagePro/Office 引擎；不改变 250MP 大图护栏；不重开 App Sandbox、不触碰 `/Applications/Desire.app`；不要求真实平台账号/凭据作为自动验收前提（真实 L3/L4 永远 `not_run` 除非用户另行明确授权并人工执行）。
> **可选轨道**：⑪ DPP（ops/1 能力报告与 Studio 校验联动）；⑫ Website（发版同步 + 运营能力说明页）；⑬ desire-tools（本版无新增 Rust 提取器/工具，保留质量门）。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 本版落点（候选 ID） | 为什么是现在 | 量级 | 裁剪顺序 |
|---|---|---|---|---|
| ① 浏览器基础能力 | **B-07 页面图片→运营战役素材（来源留痕）** | 运营页有 `PromotionCampaign.assets`，但页面右键只有白板/VideoPro/贴屏/手机，没有运营入口；`addCampaignAsset` 仅 Agent 工具且覆盖整组 assets | M | 保留入口+manifest；variants 可后补 |
| ② Agent 基础能力 | **A-07 运营账号执行上下文（AccountExecutionContext）** | 账号专用容器/会话已有，但后台提及扫描、账号健康、竞品、回复仍走活动标签/默认数据仓储；运营 Agent 需要统一 fail-closed 上下文 | M–L | 先覆盖提及/健康/竞品/回复，四平台真实预演不在本版 |
| ③ 浏览器 + Agent 融合 | **F-05 DPP Studio 动作计划与受控试跑（第一阶段）** | F-04 只读校验/预览已完成，Studio 明示动作“preview only, never executed”；现有审批/副作用账本/DPP 步骤执行器可复用 | M–L | 先计划+本地 fill-only 试跑；outbound/persist 仍只给计划与审批要求 |
| ④ 自动化 | **W-08 每日运营循环确定性编排与幂等回执** | `OperationsLoop.runNow` 只从已有台账汇总待办；`schedule` 注册的是一句 prompt 而非确定性 builtin；扫描器/竞品检查可离屏复用 | M–L | 先 mentionScan+competitorCheck+归因+待办汇总；平台数据采集仍由现有任务/Agent 负责 |
| ⑤ VideoPro | **V-07 渠道多画幅导出包与封面帧** | Canvas 已有 16:9/9:16/1:1 预设、导出有回读/失败诊断；运营素材只有图片规格 `ChannelAssetSpec`，视频/封面交付无清单 | M–L | 先 16:9+9:16+封面+manifest；square 可选 |
| ⑥ ImagePro | **I-04 大图内存预算估算与护栏解释** | `LargeImagePolicy` 估算是单一 `pixels×4×layers×11`，未计 16bit 工作格式/蒙版/选区/导出缓冲；护栏 UI 给一个确定 GB 数字 | M | 先预算分解+护栏文案+桥 state；历史/导出实测样本记录可后补 |
| ⑦ 办公能力 | **O-08 打印分页核心与 PDF 块边界（Markdown + 白板）** | v0.9.34 已明确保留边界：Markdown/白板 PDF 仍固定 A4 几何切片，`PrintPaginationCore` 未实现 | M–L | 先 Core+Markdown 块边界+fallback；白板卡片边界与超高卡拆分可裁剪但需保留告警 |
| ⑧ 运营能力（**重点**） | **P-06 运营内容就绪预检与素材来源**；**P-03 互动上下文与回复证据闭环** | 审核 P1 两处最薄弱：发前只有 Agent 工具的通用文案警告、无渠道/素材/来源核验；互动条目无 thread/parent/账号绑定，回复只填表无证据记录 | P-06 M；P-03 M–L | 两项都保留；P-03 指标来源/实验口径留 P-07 下一版 |

**容量与裁剪原则**：八主题全部至少保留 1 项；若容量吃紧按右列顺序削减**子功能**而非删主题。运营 P-06 的素材来源校验、P-03 的上下文/回复证据不可砍；F-05 不增加真实 outbound 执行；O-08 的 fallback 与告警不可砍。

### 0.2 不做与非目标

- 不做真实平台（掘金/知乎/V2EX/Discourse）自动登录、自动发布/回复、平台 API 连接器或 L3/L4 真实动作；本版只把本地可验证的运营闭环做扎实，真实平台证据仍是 `OPERATIONS-VALIDATION-MATRIX.json` 的 `not_run`。
- 不新增同步域/不修改服务端白名单；新增字段都必须 Optional + `decodeIfPresent` 并验证旧工程/旧文件/同步序列化不失败。
- 不新增 Agent 工具名（只扩展既有工具参数/回执；如必须新增须同步 tool-names 夹具、能力页、targeted 登记与评估用例）。
- 不重写 DPP 动作执行器/审批引擎；F-05 只复用现有 `pageAction`/`DPPActionApprovals`/副作用语义，不绕过审批。
- 不引入 HDR/HLG、嵌套序列、RAW/CMYK、50k 大表或自由画布；不在本版做真实平台账号验证/性能百分比宣称。
- 不改变 250MP 图片护栏、不自动下载远程图片到运营素材（只走既有会话内图片抓取或本地文件路径）。

### 0.3 默认决策（用户说「按默认开始」即按此实施）

| # | 默认决策 | 理由/边界 |
|---|---|---|
| D1 | P-06 的 blocker 阻止 `PromotionPrepareSheet` 的「Prepare Draft」；不提供“忽略并继续”绕过；warning 可继续并在 UI 明示 | 发前发现空字段/超长/坏素材/占位符；不阻断编辑草稿本身 |
| D2 | 运营素材 manifest 存 `CampaignAssets/<campaignID>/manifest.json`（覆盖前 `.bak`），不改 `PromotionCampaign.assets: [String]` 兼容语义；新记录追加而非覆盖 | 避免同步协议与旧工程破坏；旧 assets 仍可读 |
| D3 | 公共提及扫描用非持久 ephemeral WebKit store；账号健康/竞品（带账号）/回复必须显式 accountID 上下文；缺失立即 fail-closed，不回落默认 store/活动标签 | 对齐运营审计“禁止 Default 回落”；不会把未登录浏览 Cookie 带入后台任务 |
| D4 | F-05 Studio 试跑只允许 `effects=local` 且步骤全部为 `fill`（不 click/navigate/submit）的声明动作；`outbound`/`persist`/`danger`/未知 effects 一律只给计划与“需审批”提示 | 防止以试跑名义发公开动作；真实 action 继续走 Agent `pageAction` 审批 |
| D5 | W-08 每日循环为确定性 builtin，不调用模型：按启用且配置了 query 的 MentionSource 扫描、按启用竞品源检查、读取归因摘要、汇总现有待办；不发布/不回复/不自动生成内容 | 复用已有扫描器与 Job/通知；模型行动仍由用户/Agent 后续发起 |
| D6 | V-07 内置渠道映射：X/掘金/V2EX → 16:9 1080p；小红书 → 9:16 1080p；square 1:1 为可选；封面帧默认取 15%/50%/85% 三个时间点（可改）；默认使用当前导出预设（未选时 H.264 1080p） | 复用现有 `Canvas`/导出预设/回读，不承诺平台官方规格；所有文件落用户指定目录并写 manifest |
| D7 | I-04 只改估算/解释，不改 100MP/250MP 阈值、不自动降采样策略；输出区间与假设（8/16bit、层数、蒙版、历史步数），不改写用户文件 | 保留既有护栏行为，消除单一 GB 的过度确定性 |
| D8 | O-08 坐标先用小样本 0-day 验证（`WKPDFConfiguration.rect` 与 DOM 坐标）；不一致时自动退回现有 A4 几何切片并在结果标 `pagination: geometric-fallback` + warning，不静默假称块保持 | 避免坐标误判造成缺页；白板若坐标不稳同样 fallback |
| D9 | 运营 P-03 指标导入/归因的 source/window/denominator 证据留 P-07 候补，不塞进本版 P-03；本版 P-03 先让互动上下文和回复证据可信 | 控制 P-03 范围，避免同时改互动+指标体系 |
| D10 | 可选轨 ⑪ DPP 只做 ops 契约报告与 Studio 校验联动，不改 `ops/1` schema 版本；⑫ Website 随发版更新版本/llms/sitemap 并补运营能力说明；⑬ desire-tools 本版明确无新增 | 运营和 Fusion 已使用 DPP ops；无平台 API 需求不扩 Rust |

---

## 1. ⑧ 运营 P-06：运营内容就绪预检与素材来源（P0 旗舰，M）

**用户场景**：运营要给一次发布/功能聚焦战役准备多平台草稿。用户想在手动发布或交给 Agent 准备前，看到按平台的明确检查结果：标题/正文是否超限、链接/占位符/承诺词/版本是否准确、近期是否撞题、附件素材是否齐全且尺寸匹配、内容是否有可追溯来源；而不是只有 Agent 在聊天里念一串通用 warning。

**现状依据（已复核源码）**：
- `PromotionPreflight.swift:7-68` 只有通用文案启发式（空标题/40 字偏长/正文 60 字/占位符/承诺词/版本/链接/近期撞题），`Input` 无渠道规格/素材/来源字段；全仓唯一调用是 `BrowserToolProvider+DOMTools.swift:6019`（Agent `promotionPreflight` 工具），**Prepare UI 与桥都不调用**（`PromotionPrepareSheet.swift:1-50` 只做账号选择/准备）。
- `PromotionChannel.swift:5-66` 已有渠道预设的 `maxTitleLength/maxBodyLength/hashtags/composerURL/voice`；`CampaignAssetPlan.swift:5-63` 与 `ChannelAssetSpec` 只计算素材路径/规格，不检查文件是否存在、可读或尺寸匹配。
- `PromotionCampaign.swift:43-50` 的 `assets: [String]` 是纯路径数组；`BrowserToolProvider+DOMTools.swift:2371-2412` `addCampaignAsset` 只在 Agent 工具里生成变体，且第 2408 行用 `updateCampaign(campaignID, assets: generated)` **覆盖整组 assets**，无来源记录。
- `PromotionPost.swift:33-50` 有 platform/title/body/status/url/metrics 等，无 `evidenceRefs`；`PromotionPost.swift:97-113` 自定义解码已兼容旧字段。

**设计契约**：
- 新增 Foundation-only `PromotionContentReadinessCore.swift`（进 `tests/run.sh` SOURCES）：
  - `Severity { blocker, warning, info }`
  - `Code` 稳定枚举/字符串：`title-empty`、`title-too-long`、`body-empty`、`body-too-short`、`placeholder-present`、`overclaim-present`、`version-mismatch`、`link-missing`、`link-invalid`、`duplicate-title`、`hashtag-missing`、`channel-unknown`、`evidence-missing`、`evidence-invalid`、`asset-missing`、`asset-unreadable`、`asset-dimension-mismatch`、`asset-unsafe-path`。
  - `Input`: postID?, title, body, platform, url?, appVersion?, recentTitles, channelSnapshot（来自 `PromotionChannel` 的固定字段快照，不让 Core 依赖 Store）, `AssetProbe` 数组（relativeName/path?/exists/readable/width/height/expectedWidth/expectedHeight），`evidenceRefs`。
  - `Diagnostic { severity, code, path, message, channelSlug? }`；`Report { diagnostics 确定性排序, blockers, warnings, ready: Bool, fingerprint, coverage }`。`fingerprint` 只用于 UI 去重/对比，不宣称平台验证。
  - 严重度真值：空标题/空正文/坏证据 URL = blocker；长度超渠道硬上限 = blocker；低于/高于无渠道的通用长度只 warning；占位符/过度承诺/版本不一致/重复标题/无链接/无来源 = warning；资产路径写出 campaign 根目录/不可读/尺寸不匹配 = blocker（存在资产声明时）。
  - 向后兼容：把原 `PromotionPreflight.check` 文案规则抽为共享实现；`PromotionPreflight.check` 保持旧 `[String]` 签名和旧窗口输出，新增 `diagnostics(_:)` 供新 Core/工具使用，避免两套判定漂移。
- 数据/桥/工具：
  - `PromotionPost` 新增 Optional `evidenceRefs: [String]?`（写入/更新路径接受 URL/来源说明，旧数据 nil）；`PromotionPost` 自定义 `decodeIfPresent` 保留旧文件安全；同步序列化回归验证。
  - 新增只读 `POST /promotion/readiness`（`postID` 或内联 `platform/title/body/url`；可选 `channelSlug`、`checkAssets`、`campaignID`）→ 报告 JSON（零写入、零网络、不打开网页）。
  - 扩展既有 Agent 工具 `promotionPreflight` 参数：`channel?`、`checkAssets?`；输出保持可读文本并追加结构化 blocker/warning 行（不新增工具名；同步 tool schema 夹具/定义 tests）。
  - `PromotionPrepareSheet` 在账号选择上方显示 readiness 摘要（blockers/warnings 可展开）；有 blocker 时禁用「Verify Account and Prepare Draft」/「Review Discourse Publication」并显示原因；`PromotionView` 草稿行提供「Check Readiness」入口打开只读 sheet；三语键（本版统一补 xcstrings）、AX id `ops.readiness.*`；离屏快照 `promotionreadiness`（固定 fixtures 在 init 备好）。
- 素材来源：素材 manifest 由 **B-07** 定义并落盘；P-06 读取 manifest（存在时）补充 source/capturedAt 展示，文件探测由 Store 用 ImageIO 完成（Core 只接收 probe 值）。

**实现拆解**：① `PromotionContentReadinessCore` + 旧 preflight 兼容重构 + harness；② `PromotionPost.evidenceRefs`/Store 读写与 `readinessReport(post:override...)`；③ 桥 `/promotion/readiness` + `ep`、`promotionPreflight` 工具参数/回执；④ Prepare/Readiness UI、AX、三语、快照；⑤ 新定向 `promotion-readiness-e2e.py` 注册 `operations-readiness`；回归 `promotion-preflight` harness、`promotion-*` 目标套件。

**验收矩阵**：
- harness：渠道长度矩阵（X/小红书/V2EX/掘金/无预设）、blocker/warning 真值、确定性排序、legacy `check` 文案不变、素材 size/missing/unreadable/越界、evidence URL 校验、report fingerprint 稳定。
- E2E（新 `tests/promotion-readiness-e2e.py`，≥15 项）：桥/工具/Prepare 同源：创建渠道草稿→内联/按 id 检查；超长标题/空正文/占位符/版本/重复题/坏素材/缺来源逐项 code/severity；blocker 阻止 Prepare（桥/UI fixture 断言 disabled 或 API 拒绝？UI 用状态字段 + AX/snapshot）；修好后 ready；旧无证据草稿只 warning；写后无文件/台账副作用；快照 `promotionreadiness` 可渲染。
- 回归：`promotion-sessions`、`promotion-publication`、既有 `promotionPreflight` harness。

**风险与回退**：避免把 warning 变 blocker 影响既有流程（默认 D1 只让空/硬超限/坏素材阻断；无渠道预设时不做新阻断）；新增 `evidenceRefs` 可选，旧工程安全；素材探测不要读取远程 URL/大文件（只 ImageIO 头部/已知本地路径上限）。回退：保留旧 `PromotionPreflight.check` 与新桥只读，无 schema 迁移。

**依赖**：B-07 的 manifest 为可选输入；无硬依赖。P-03/A-07 与 P-06 共用 `PromotionStore` 读接口。

---

## 2. ⑧ 运营 P-03：互动上下文与回复证据闭环（P0/P1，M–L）

**用户场景**：运营在回复台处理提及/评论/私信时，需要确认：这条互动来自哪个平台/账号/线程/父级/作者，链接是否真的指向该内容，是否是搜索结果里的模糊片段，之前是否已处理；填写回复前要看到上下文是否足够以及为什么被阻止，提交/标记后要能区分“用户手动标已回复（未平台核验）”和“已由 DPP 填写但未发送”。避免回错线程、重复回复、拿搜索片段冒充完整对话。

**现状依据**：
- `PromotionInteraction.swift:6-79` 只有 id/kind/platform/accountHandle?/postTitle?/postURL?/author/text/url?/status/reply/repliedAt?；无 thread/parent/objectID/证据级别/回复证据；`dedupeKey` 只用 URL 或平台+postURL+作者+文本。
- `MentionRadarScanner.swift:18-59` 查询搜索页后直接把 `postURL = source.searchURL`、`author = source.name`、`url = 搜索结果链接` 写入台账，无作者/线程/上下文/观测时间；且 WebView 用 `.default()`（与 A-07 重叠）。
- `PromotionReplyDesk.swift:62-153` 只算年龄/优先级与通用 `draftPrompt`，无上下文完整度/阻塞原因；`row(_:)` 仅 pending 优先+时间。
- `PromotionReplyHelper.swift:18-70` 在活动标签打开互动 URL，先尝试 DPP `opsReply` 填充，再 fallback 选择器；只返回瞬时 `Result(ok,message,filled,selector,source)`，不校验唯一目标、不记录填充证据、不使用账号绑定会话。
- `PromotionStore.swift:362-394` 批量去重登记、`replyInteraction` 只改 reply/status/repliedAt，无证据/操作者/来源字段；`BrowserToolProvider+DOMTools.swift` `promotionInteractionReply`（约 6054-6075）可直接标 `replied`。

**设计契约**：
- `PromotionInteraction` Optional 扩展（全部 Optional + 兼容旧 JSON，含 `decodeIfPresent` 验证）：`accountID: UUID?`、`threadURL: String?`、`parentURL: String?`、`platformObjectID: String?`、`parentObjectID: String?`、`authorHandle: String?`、`sourceLabel: String?`、`observedAt: Date?`、`evidenceKind: String?`（`search-snippet|thread-bound|manual-import|legacy`）、`replyEvidence: ReplyEvidence?`。
- 新增 Foundation-only `InteractionEvidenceCore.swift`（harness）：
  - `ContextAssessment`: 输入互动字段+选定账号/会话摘要；输出 `level`（`insufficient`/`search-snippet`/`thread-bound`）、`blockers`（`missing-target-url`、`invalid-target-url`、`missing-author`、`missing-thread`、`account-unbound`、`account-mismatch`、`context-stale`、`already-replied` 等）、`warnings`（`author-from-search-source`、`missing-parent`、`unverified-context`）、`canPrepare`、`canMarkReplied`；不得把搜索片段标为 thread-bound。
  - `ReplyEvidence`: `kind`（`dpp-fill`/`fallback-fill`/`manual-mark`/`agent-mark`/`ignored`）、`at`、`accountID?`、`selector?`、`uniqueTarget: Bool?`、`source`；**永不**把 mark 写成 `platform-verified`；`status=replied` 始终只表示用户/Agent 标记，UI 显示“用户标记（未平台核验）”。`PromotionReplyHelper` 的填充结果由 UI/Helper 写入 `dpp-fill`/`fallback-fill` 证据（不自动改 replied）；模型工具 `promotionInteractionReply` 只能写 `agent-mark`/文本/状态，不能伪造 `dpp-fill`。
  - `dedupeKey` 加入 `platformObjectID`（若存在）优先于文本；同一条 thread 重复扫描不重复登记。
- 扫描器：`MentionSource` 增加 Optional `query: String?` 与 `accountID: UUID?`（旧记录 nil）；`MentionRadarScanner.scan` 无账号时用 ephemeral store（A-07 的 `AccountExecutionContext`），有 accountID 时用该账号容器；命中带 `sourceLabel/observedAt/evidenceKind=search-snippet`，作者不可得写 `author=""` 并在 UI 显示“作者未知（搜索片段）”，绝不拿来源名冒充作者；若提取到可见作者/链接补 `authorHandle`。
- 回复助手：`PromotionReplyHelper.prepare(interaction:accountID:text:)` 必须显式账号上下文（A-07），在账号容器打开目标页、await 后复核绑定/身份；DPP `opsReply` 选择器要求**唯一可见可编辑目标**，fallback 仅当页面仅有一个可见回复框且记录 `fallback-fill` 证据，否则失败码 `target-ambiguous`/`target-missing`/`account-context-*`；绝不点击提交按钮。所有失败统一返回 `ok=false` + 稳定 code + 本地化 message。
- 回复台/UI：`PromotionReplyDesk.rows` 增加 `context`/`blockers`/`evidence`；待处理分组内对“上下文不足/账号未绑定/重复”显示阻塞标签与处理按钮（绑定账号/打开线程/补全上下文）；回复 Sheet 展示来源片段/线程链接/作者/账号/回复证据；AX id `ops.reply.*`；快照 `promotionreply` fixture。
- 桥/工具：`GET /promotion/state` 的 interactions 增补新字段与 `contextAssessment`（只读计算，不写）；`POST /promotion/interaction` 接受可选新锚点；`POST /promotion/interaction/reply` 接受 `evidenceKind`?（仅允许 manual/agent，不信任模型传 dpp）；`promotionInteractionReply` 工具输出显示“marked replied by user/model, no platform receipt”；`ep()`/BRIDGE 更新。
- 指标/实验 provenance 不在本项（P-07 后续）。

**实现拆解**：① Core + 模型 Optional 字段/harness 旧 JSON 兼容；② 扫描器上下文/证据级别/查询配置与去重（依赖 A-07 的 ephemeral/账号容器 helper）；③ ReplyHelper 唯一目标/账号上下文/证据写入；④ ReplyDesk/UI/快照/AX/三语；⑤ E2E `promotion-interaction-evidence-e2e.py`（本地 fixture 评论页/DPP opsReply/账号容器；断言零提交、错账号拒绝、唯一/歧义、来源级别、标记不冒充平台核验）；回归 `promotion-sessions`/`promotion-identity`/`promotion-agent` 相关。

**风险与回退**：新 Optional 字段不改旧默认；扫描器不再把 source.name 冒作作者需同步旧 harness 断言；回退可保留新字段但 UI/助手退回只读；“唯一目标”可能对部分编辑框样式过严失败，失败码可见，不静默填错。绝不自动发送公开回复。

---

## 3. ① 浏览器 B-07：页面图片→运营战役素材 + 来源清单（P1，M）

**用户场景**：用户在网页上看到一张适合做发布配图的图，右键即可加入已有运营战役的素材库；系统保存图片、生成渠道尺寸变体并把来源页面/图片 URL/抓取时间/哈希记录下来，之后在运营战役里能看到素材来源，避免“路径字符串不知从哪来”。

**现状依据**：
- `PageContextMenuModel.swift:16-107` 图片菜单条目为 edit/agentFix/reverseSearch/openNewTab/copyAddress/copy/saveAs/share/addToVideoPro/addToWhiteboard/pin/sendToPhone；链接/选区/页面也无运营入口；`PageContextMenu.swift:120-210` `perform` 无 promotion 分支；`AutomationServer.swift:427-429`/`1648-1670` 提供 `/contextmenu/entries`/dryrun 观测；`tests/check-capture-actions.py` 校验条目表↔title↔perform。
- `PromotionCampaign.swift:47` `assets: [String]` 无来源元数据；`CampaignAssetPlan.swift:35-63` 只有路径计算；`BrowserToolProvider+DOMTools.swift:2371-2412` 仅 Agent `addCampaignAsset`，第 2408 行覆盖整个 assets 数组；无浏览器入口、无持久来源 manifest。

**设计契约**：
- 新增 Foundation-only `CampaignAssetCatalogCore.swift`（harness）：
  - `CampaignAssetRecord`: `id`、`path`（相对 campaign 资产目录，拒绝 `..`/绝对/符号链接逃逸）、`originalPath?`、`sourceURL?`、`pageURL?`、`pageTitle?`、`capturedAt`、`sourceKind`（`context-menu`/`agent-tool`/`manual`/`legacy`）、`sha256`、`byteCount`、`width?`、`height?`、`variants: [String: String]`（channelSlug→相对 path）、`licenseNote?`。
  - `Manifest`: `schema`（`campaign-assets/1`）、`records`；merge 按 `(sha256, sourceURL)` 去重、保留顺序；渲染/读取校验相对路径、限制 record 上限（200）与 manifest 写入前 `.bak`。
  - 兼容：旧 campaign 只有 `assets` 路径 → 读取时呈现 legacy entries（不伪造来源），新写入追加不删除旧路径。
- Store/服务：`CampaignAssetService`（@MainActor）统一「本地文件/已下载临时文件 + 来源 → 校验图片（ImageIO，≤20MB? 沿用 image 读取限制）→ 复制到 `CampaignAssets/<campaignID>/` → 生成 `ChannelAssetSpec` 变体（复用现有缩放逻辑并修正尺寸校验）→ 写 manifest + 更新 `PromotionCampaign.assets` 追加去重 → 返回记录」；`addCampaignAsset` Agent 工具改调此服务（**不再覆盖**整组 assets，输出含 source/sha/尺寸）。
- 浏览器入口：`PageContextMenuModel` 图片条目新增 `image.addToCampaign`（动态子菜单；`Info` 可选传入可用于的 campaign 标题/ID列表，默认空时不显示；更新 `tests/check-capture-actions.py` 夹具与 `PageContextMenu.swift` perform 分支）；动作通过现有 `downloadForEdit` 取图到临时文件后调 `CampaignAssetService.addFromFile`，toast 成功/失败，不弹保存面板、不访问外部网络（仅当前页图片请求由现有逻辑处理）；URL/标题/来源时间作为元数据，不把远程 URL 直接当素材路径。
- UI：运营页战役行/`PromotionCampaignEditorSheet` 增加只读「Campaign Assets」sheet 显示来源、时间、哈希前 12 位、尺寸与变体；AX ids `ops.campaign.assets.*`；离屏快照 `campaignassets`。
- 桥：`GET /promotion/campaign/assets?campaignID=` 返回 manifest 摘要（路径仅相对名/来源/时间/尺寸/哈希前缀）；`POST /promotion/campaign/asset` 供本地文件路径测试/自动化走同一服务（显式来源参数；拒绝目录/不存在/符号链接逃逸），不提供远程抓取。更新 `ep()`/BRIDGE/OFFICE 无需。

**实现拆解**：① Core + harness；② Store 服务/manifest 落盘与 Agent 工具改成追加去重；③ 右键菜单模型/perform/夹具校验；④ UI sheet/桥/快照/三语；⑤ E2E `browser-campaign-capture-e2e.py`（本地 HTTP 页面 PNG；菜单 entries 含条目/子菜单；会话内下载→服务→assets 追加保留旧路径→manifest 来源/hash/尺寸/变体→重启/重开持久；坏路径/越界拒绝；零自动发布）。

**风险与回退**：动态子菜单影响静态菜单夹具，必须同步 `check-capture-actions.py --fix` 并手核；图片下载失败不创建半条记录；manifest 损坏不静默覆盖（保留旧文件+报错，旧 assets 仍可读）；回退可移除菜单入口，服务/manifest 向后兼容。

---

## 4. ② Agent A-07：运营账号执行上下文（AccountExecutionContext，P1，M–L）

**用户场景**：运营有多个渠道账号（同一站点多账号），后台提及扫描、账号健康检查、竞品检查、回复准备、发布预演都必须“在正确账号的隔离会话里做”；账号停用/解绑/改绑/切页或容器不存在时立即停止，不允许静默退回活动标签或默认 WebKit 数据仓储。

**现状依据**：
- `PromotionAccountSessionStore.swift:17-83` 已有账号绑定/解绑/invalidateEvidence/open（open 用 `activeTabManager` + 显式 container/profile store，但只有打开动作）；`PromotionPublicationStore.swift:133-230` 发布路径已做绑定/撤销检查。
- **未贯穿路径**：`MentionRadarScanner.swift:43` 使用 `config.websiteDataStore = .default()`（通用搜索就复用用户默认 Cookie）；`PromotionAccountHealthChecker.swift:20-36` 在活动窗口新建普通标签、不传 container/dataStore；`PromotionCompetitorChecker.swift:21-32` 同样用活动窗口普通标签；`PromotionReplyHelper.swift:25-38` 也在活动窗口普通标签；`PromotionSessionSetupStore.swift`/`PromotionIdentityStore.swift` 仅部分路径带账号容器（需实现前逐一核对）。运营审计 `OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md` §5 P0/P1 明确要求后台采集/提及/工作流不得用 Default 回落。

**设计契约**：
- 新增 Foundation-only `AccountExecutionContextCore.swift`（harness）：
  - `Context { accountID, platform, origin, containerID, bindingHashPrefix, accountRevision, observedAt }`；`Failure` 稳定码：`account-context-required`、`account-missing-or-inactive`、`account-session-unbound`、`account-container-unavailable`、`account-origin-mismatch`、`account-context-changed`、`account-context-expired`、`account-guest-window`。
  - `resolve(account:session:containerExists:targetURL:) -> Result`；`validate(context, account, session, containerExists, currentURL:) -> Failure?`（校验启用/平台/同源/绑定哈希/revision/容器存在）；`receiptJSON` 只出 accountID/平台/origin/bindingHash 前缀/时间，无 Cookie/密码。
  - 纯 `PublicScanContext` 规则：`contextMode = .ephemeralPublic` 时禁止写入账号绑定/不携带持久 Cookie；`contextMode = .account(id)` 必须 resolve 成功。
- Store/服务：新增 `AccountExecutionContextService`（@MainActor）提供：
  - `openScopedTab(accountID:url:reason:makeActive:false)`：显式 containerID + `ContainerStore.dataStore` + `profileDataStore` 优先级一致（沿用 `PromotionAccountSessionStore.open` 的逻辑，但抽为共用并支持带 reason/close-on-defer）、返回 scoped tab + context；后台只读检查 `defer close` 关闭自己开的标签（不碰用户标签）；同源约束；不选择标签页。
  - `ephemeralWebView()`：`WKWebsiteDataStore.nonPersistent()`，用于无需登录的公共搜索/竞品读取；用完释放；不得使用 `.default()`。
- 迁移既有运营路径：
  - `MentionRadarScanner.scan(query:sources:accountID?)`：账号源用账号容器；无账号源用 ephemeral store；结果 receipt 带 contextMode；用完关闭标签/释放 webview；不触及默认 store。
  - `PromotionAccountHealthChecker.check(channel:accountID:adapter:)`：必须解析账号上下文；在该账号容器打开 composer 进行只读登录/账号检查，await 后复核绑定/账号状态，返回 assessment 带 `context` 收据；不回落活动标签。
  - `PromotionCompetitorChecker.check(source:accountID?)`：显式账号时使用账号上下文，否则 ephemeral store。
  - `PromotionReplyHelper.prepare`（P-03 依赖）强制 accountID。
  - `PromotionIdentityStore`/setup 的 open/verify 统一走 scoped helper；既有 `PromotionPublicationStore` 保留已有检查但复用 Core 的 failure 映射。
- UI/桥/工具：`/promotion/accounts/sessions` 与工具 `promotionAccountSession` 的 open/verify/prepare 回执增加 `contextMode`/`contextReceipt`（不泄露 cookie/容器 UUID？UI 可显示绑定状态；模型回执只显示 accountID/platform/origin/bindingHash 前缀）；错误文案三语；快照 `operationscontext` 可选。
- 错误语义：缺失 accountID 对账号动作 = `account-context-required`（不自动选默认账号）；账号停用/解绑/改绑/切页/容器缺 = fail closed；账号 A 绑定的容器不能用于账号 B；公共扫描不写任何账号指标。

**实现拆解**：① Core + harness 真值表/旧 session JSON；② ScopedTab/Ephemeral helper 与 `PromotionAccountSessionStore` 共用；③ 迁移提及/健康/竞品/reply 四路径并加回执；④ UI/桥/工具/三语；⑤ E2E `promotion-account-context-e2e.py`（双账号同站不同 Cookie/容器、缺失/停用/解绑 fail closed、公共扫描不触碰 default cookie、后台不选标签/不占前台、零发布）；回归 `promotion-sessions`/`promotion-identity`/`promotion-accounts`/`promotion-setup`/`promotion-publication`。

**风险与回退**：账号容器打开仍用活动窗口 manager（可以，但必须显式 dataStore 且不抢选中）；ephemeral WKWebView 需确保用完释放避免进程残留；健康检查签名变化涉及所有调用方（UI/桥/工具）同步更新；旧绑定缺少新字段用 Optional 默认；回退保留旧 open 路径但账号动作不得退回 default。

---

## 5. ③ 融合 F-05：DPP Studio 动作计划与受控试跑·第一阶段（P1，M–L）

**用户场景**：适配包作者在 Studio 写好动作后，想知道每个声明动作会做什么、需要什么审批、哪些目标不满足前置条件；对安全的本地填表动作能在用户明确点击下试填并看到回执，对 `opsPublish/opsReply` 等出站/持久动作只显示计划和“必须走审批”， Studio 绝不成为绕过审批的公开动作入口。

**现状依据**：
- `DPPStudioSheet.swift:12-20` 明示“测试只做只读抽取，不执行任何动作（compose/publish/reply 都不试跑）”；`DPPStudioValidationCore.swift:184-229` 已把 `action.run` 解析为只读 `ActionPlan`，`DPPStudioPreviewSection.swift:199-209` 只显示“Declared actions (preview only, never executed here)”；`DPPStudioSheet.swift:678-752` 只有 validate/preview。
- 现有执行/审批能力：`BrowserToolProvider+DOMTools.swift:1418-1535` `pageAction`（真实执行声明步骤，带审批后的 host 一致性检查、参数/前置条件校验）；`AgentSessionStore.swift:6235-6256,6490-6510` DPP allow/deny 与审批时 host/action 绑定；`DPPActionApprovalCore.swift:6-80` allow/deny 规则；`DPPActionUndoCore`/`BrowserToolProvider+PageUndo.swift:7-144` 本地动作撤销；`DPPOpsContract.swift:193-203` 要求 `opsPublish/opsReply` 必须 outbound/persist/danger。
- 缺口：Studio 没有 ActionPlan 风险/审批/阻塞原因视图，也没有安全本地试跑/回执；`PageActionPreviewCore` 只给静态步骤行，不判断 effects/目标/可执行边界。

**设计契约**：
- 新增 Foundation-only `DPPStudioActionPlanCore.swift`（harness）：
  - `EffectsClass { local, outbound, persist, danger, unknown }`（`danger=true` 优先 danger；`effects` 缺失/未知→unknown；`outbound/persist` 永久 `requiresApproval`）。
  - `StepAllowlist`: 仅 `fill`（静态目标/值字符串）可进入本地试跑；`click/navigate/wait/scroll/select` 等不做自动执行（即使 effects=local 也只显示计划）；`run` 非法/重复动作/空值→`blocked-invalid-plan`。
  - `Plan { actionName, effectsClass, steps, requiresApproval, canTrialInStudio, blockers:[code], warnings:[code], planHash }`；blocker codes：`action-not-found`、`action-run-invalid`、`effect-unknown`、`effect-requires-approval`、`step-not-allowed-in-studio`、`target-ambiguous`、`target-missing`、`target-hidden`、`host-mismatch`、`page-unsupported`、`page-loading`。`planHash` 绑定动作定义+host+目标页 URL（不含页面文本）。
  - `Receipt { planHash, actionName, host, pageURL, startedAt, finishedAt, filledSelectors（只记选择器不含值）, blockedCode?, ok }`；绝不把参数值/页面正文回传/落盘。
- Studio/服务：
  - `DPPStudioSheet` 的 diagnostics/actionPlans 增加来自新 Core 的每个动作 plan 行（effects/审批/可试跑/blockers）；点击动作行展开只读计划（步骤/目标/需审批）；只有 `canTrialInStudio=true` 且当前页 ready/preview 匹配/唯一可见目标时才出现「Trial Fill Locally」按钮；点击前无隐藏写操作，执行只调用 `DPPStudioTrialRunner`（reuse fill 执行逻辑或与 `pageAction` 共用受限步骤执行器），只做 `fill`，不点提交、不点击按钮、不导航、不写存储；await 前后复核 page host/URL 与 planHash；成功后写 `Receipt` 到 Studio 状态并显示（不写公共副作用账本/不冒充审批）；失败/取消保持页面原值（若部分 fill 风险：先全部解析唯一可见目标→再一次顺序 fill，失败不继续；不要自动撤销页面已填值，UI 提示手动检查）。
  - 出站/持久/危险动作：显示“Needs pageAction approval” + 计划摘要/复制按钮，不提供 Studio 执行按钮；真实执行仍由用户让 Agent 调 `pageAction` 走既有审批/副作用账本；不新增审批绕过路径。
  - 桥：`POST /dpp/studio/action-plan`（只读，输入 protocol/host/pathPrefixes/action 名/target info/可选 args 只做静态校验）返回 plan JSON；`POST /dpp/studio/action-trial` 仅允许本地 fill-only（hermetic/E2E 或用户 UI 显式触发；响应只回 receipt/错误，不含值/DOM 文本）；`ep()`/BRIDGE 更新。
  - 快照 `dppstudiotrial` fixture（固定 plan/receipt/blocked 行）。
- 验收：
  - harness：effects 分类优先级、startswith/allowlist、blocker 真值、planHash 稳定、plan JSON 无敏感字段、receipt 无值。
  - E2E `dpp-studio-trial-e2e.py`（fixture 页）：验证 local fill-only 计划可试跑且只填指定字段、点击/提交事件计数 0、不导航/不写 localStorage；`opsPublish/opsReply` 计划 `requiresApproval=true` 且 `canTrialInStudio=false`、无执行按钮/试跑 API 拒绝 `effect-requires-approval`；目标歧义/缺失/隐藏/不支持页/非法 run 被阻止；`/dpp/studio/action-plan` 零写；receipt 归一化；快照。
- 风险/回退：页面填值本身有本地 DOM 副作用（设计为仅显式用户点击+本地非提交，必要时可回退只保留计划不显示试跑按钮）；path/target 解析须复用 F-04 目标状态和唯一性；不触碰真实 outbound。后续 F-05 完整审批执行仍需单独迭代（§13）。

**实现拆解**：① Core+harness；② Studio plan 区块/试跑 runner/回执；③ 桥 2 路由与 ep；④ snapshot/三语/工具/评估（不新增工具名）；⑤ E2E 与回归 `dpp-studio-preview`、`dpp-forms`、`dpp-adapter`、`workflow-edit` 相关审批断言。

---

## 6. ④ 自动化 W-08：每日运营循环确定性编排与幂等回执（P1，M–L）

**用户场景**：运营用户安排“每日运营循环”后，希望到点真正执行可自动化的只读采集（新提及、竞品页面变化、归因变化），得到一条可核对的分步结果/待办；执行失败或某步跳过能知道原因，重复运行不重复登记/通知，不需要模型参与或消耗 token，更不会自动发帖/回复。

**现状依据**：
- `OperationsLoop.swift:26-78` `runNow()` 只读 `PromotionStore` 已有数据+signed-in 归因，调用 `OperationsLoopPlan.collect` 生成待办汇总，写一条 Job 与 routine 通知；没有触发 `MentionRadarScanner` 或 `PromotionCompetitorChecker`。
- `OperationsLoop.swift:80-89` `schedule(hour:minute:)` 注册的是**prompt 任务**（`scheduler.add(name:prompt:recurrence:)`），不是 builtin；轮次由模型执行，非确定性。
- 已有确定性原语：`MentionRadarScanner.scan`（`MentionRadarScanner.swift:18-59`，搜索页扫描）、`PromotionCompetitorChecker.check`（`PromotionCompetitorChecker.swift:17-67`，竞品 diff 写快照）、`OperationsLoopPlan.collect`（`OperationsLoopPlan.swift:87-172` 待办收集）、`JobStore`/`ProactiveNotificationStore`/`AgentScheduler.addBuiltin`（`PromotionAutomation.swift` 已用 `promotionMentionScan` builtin 先例）。
- 缺口：无运行计划/步骤状态/幂等键/部分失败结果；循环“安排后”只是 prompt，无法证明实际采集。

**设计契约**：
- 新增 Foundation-only `OperationsRunCore.swift`（harness）：
  - `StepKind { mentionScan, competitorCheck, attributionDelta, todoCollect }`（后两项为本地只读；不包含 publish/reply/生成内容）。
  - `StepPlan { id, kind, targetName, sourceID?, query?, idempotencyKey }`；`StepOutcome { status: done|changed|noChange|skipped|failed|blocked, code?, summary, detail?, counts? }`（detail/summary 不回传页面正文/秘密）；`RunRecord { id, dayKey, trigger: scheduled|manual|force, startedAt, finishedAt, status: completed|partial|failed, steps, warnings, notificationDelivered: Bool }`；`RunStatus` 真值表（全部 done/changed/noChange = completed；有 failed 且有其他成功 = partial；全失败 = failed；无步骤=completed? -> 明确 `no-work`）。
  - `dueSteps(sources:, competitors:, lastState:, dayKey:, force:)`: 同一天已 done/changed/noChange 的 mention/competitor 步骤默认跳过（`skipped: already-completed-today`）；manual `force=true` 可重跑但仍通过既有幂等去重（logInteractions/Diff）；query 缺失的 MentionSource 记 `skipped(query-missing)` 不失败；启用但无 URL/无账号上下文的账号动作按 A-07 code 记 blocked/failed；不静默回落默认 store。
  - 幂等/通知规则：相同 dayKey + step id 成功结果不重复登记（互动去重、竞品 diff 无变化不追加变更）；每 Run 至多 1 条 routine 通知；无变化且无待办不发通知；失败/部分失败通知含步骤名，不刷屏。
- Store/执行器：
  - `OperationsLoop` 改造成执行器：`runNow(trigger:force:)` 构造 plan→逐步执行：mentionScan（调用增强后的 Scanner，源可带 query/account 上下文；无账号公共源用 ephemeral）、competitorCheck（调用 Checker，逐源，多源失败不阻塞其他源）、attributionDelta（沿用 signed-in 只读 fetch，失败记 skipped/failed 不阻塞）、todoCollect（调用 OperationsLoopPlan.collect 用最新数据）；每步后更新 RunRecord 并落盘（本地 JSON `operations/loop-state.json`，写前 `.bak`、原子替换；仅存 ID/状态/码/计数/时间，不存正文/秘密）；创建一条 Job 写 receipt 分步结果；结束时按上述规则发通知/写入 `lastReport`。
  - 调度：`schedule(hour:minute:)` 改用 `AgentScheduler.addBuiltin(name:kind:"operationsLoop", recurrence:)`；`AgentScheduler.deliverBuiltin` 新增 `case "operationsLoop"` 调 `OperationsLoop.shared.runBuffered()`（不调模型）；保留旧 prompt 任务兼容清理（如果已存在旧的同名 prompt 任务则替换）。
  - 错误/回退：步骤异常只影响该步；磁盘写失败保留内存 run 并标记 `state-persist-failed`，不改已有数据；取消/退出运行中时标 `interrupted`（run 状态 partial? 明确定义 `RunRecord.interrupted=true`，不把未执行步骤当 done）。不新增后台常驻进程。
- 配置/UI/桥：
  - `MentionSource` 增加 Optional `query`（旧源无 query 显示“未配置关键词，扫描将跳过”）；竞品源沿用已有 `isEnabled`/`url`；Operations 页循环卡片显示上次 run 的分步状态/失败码/下一步时间，按钮 Run now + 展开详情；AX ids `ops.loop.*`；快照 `operationsloop`。
  - 桥 `GET /promotion/loop`（最近 run/state/next）、`POST /promotion/loop/run`（trigger manual/force 选项，返回 run 摘要；不含正文）；`GET /promotion/state` digest 可附 `loop` 摘要；`POST /promotion/review` 的 `kind` 支持 `operationsLoop`? 现有 `PromotionAutomation.Kind` 可加 `dailyLoop` 或复用 `OperationsLoop.schedule` + 桥 `promotion/review` 新增 kind `dailyLoop`；`ep()`/BRIDGE 更新；`promotionBrief` 工具可读 last loop 摘要（不改工具名）。

**实现拆解**：① `OperationsRunCore` + harness 状态/幂等真值；② 执行器编排与本地状态/Job/通知；③ 调度 builtin + MentionSource query/账号上下文接线；④ UI/桥/快照/三语；⑤ E2E `operations-loop-e2e.py`（本地 fixture search/competitor 页；手动/定时 builtin；重复运行跳过、force 重跑幂等、部分失败、通知去重、零发布/零默认 Cookie、不占前台）；回归 `promotion-*` 与 `task-triggers`/`resident-*` 相关。

**风险与回退**：Clock/时区 dayKey 用 Calendar 本地日；不要读取页面正文落盘；同一天手动 force 重复扫描可能产生重复搜索请求但台账/通知幂等；网络失败/超时记码可重试，不影响已有数据；回退可保留旧 prompt 调度配置并禁用新 builtin（配置键）。

---

## 7. ⑤ VideoPro V-07：渠道多画幅导出包与封面帧（P1，M–L）

**用户场景**：运营要把一条成片发布到多个平台（X/掘金/V2EX 横屏、小红书竖屏等），需要一次导出多个画幅版本和封面帧，并得到一份可核对的交付清单（尺寸/时长/文件哈希/项目版本），避免手工改 Canvas 多次导出后分不清文件。

**现状依据**：
- `TimelineCore.swift:910-936` 已有 `Canvas.hd1080`/`.vertical`/`.square` 与预设解析；`TimelineCore.swift:822-887` 有交付 Recipe 套用 Canvas/fit/标题/响度/导出预设的概念；`VideoEditorStore.swift:3245-3265,3432,3644` 有单次导出/预设/队列/失败尝试（v0.9.33 V-04）；`VideoExportEngine.swift:31-...` 统一导出引擎；`VideoEditorStore.swift:3432` 导出报告已有 `lastParity`/诊断；但无“多渠道/多画幅批量导出 + 封面 + manifest”的编排/桥/UI。
- `CampaignAssetPlan.swift:5-33` `ChannelAssetSpec` 只有图片尺寸（X 1200×675、小红书 1080×1440、OG 等）；`PromotionCampaign.assets` 无视频交付清单；`VideoEditorStore.export` 只接受一个 Canvas 项目/一个 preset，无法一次产出多画幅包。

**设计契约**：
- 新增 Foundation-only `VideoChannelExportCore.swift`（harness）：
  - `ChannelProfile { slug, displayName, canvasPreset (hd1080/vertical/square), fit (fill/fit), recommendedFor }`；内置映射按 D6；所有字段用户可在 sheet 取消勾选，不宣称平台官方规格；`targetCanvas(base:channel)` 从项目当前 canvas 复制尺寸/fps/background 并替换为 profile 尺寸（保留 background；`vertical` 9:16 1080×1920，square 1080×1080，横屏 1920×1080）。
  - `CoverRequest { time: Double, label }` 默认 15%/50%/85% of duration 去重排序；若项目时长 0 或采样越界 → error/clamp 规则（留 0.05s 安全内）。
  - `Plan { projectFingerprint, channels:[Variant], covers:[Cover], outputDirectory, presetName?, createdAt }`；`Variant { channelSlug, canvas, outputRelativePath, coverRelativePaths[] }`；文件名 slug sanitize、目录 `ChannelExports/<projectName>-<timestamp>/<channel>/`、manifest path；拒绝同名覆盖已有文件（明确错误 `output-exists`）或要求显式 overwrite=false（默认不覆盖）。
  - `Manifest`（`video-channel-export/1`）：version/project fingerprint/source path/canvas/fps/duration/preset/startedAt/finishedAt/records[{channelSlug,width,height,duration,file,sha256,byteCount,coverFiles[{label,time,path,sha256}],status,errorCode?}]；状态 `done`/`failed`/`cancelled`；estimated outputs；不含私有提示/内容文本。
  - 纯规则：重复 channel 去重、缺 canvas/非法 channel/空项目/不支持的 preset 报稳定错误码：`invalid-channel`、`duplicate-channel`、`empty-timeline`、`invalid-cover-time`、`output-exists`、`export-failed`。
- 服务/UI：`VideoChannelExportService`（@MainActor）：
  - 捕获项目快照后按渠道顺序/队列执行：对每个 variant 在内存中替换 canvas 后调用现有导出引擎（复用 `VideoExportAttempt` 临时文件→回读校验→原子落盘；**不覆盖**已有目标，目标存在返回 `output-exists`）；封面用现有帧渲染能力（`VideoEditorStore.frameImage(project:at:)`/`VideoParityService` 同等合成）导出 PNG；每项完成即更新 manifest；失败项记录错误并继续其他渠道（部分成功）；取消在当前项边界生效，manifest 标 cancelled；项目在运行中变化不影响已取快照但 manifest 标 `projectChangedDuringRun`；全程不联网/不上传。
  - UI `VideoChannelExportSheet`（从 VideoPro 导出菜单/工具条打开）：渠道复选（X/掘金/V2EX 横屏、小红书竖屏、可选 1:1）、封面帧时间列表/开关、输出目录选择、开始/取消/进度；完成后显示每项状态/路径/错误；AX id `video.channelExport.*`；快照 `videochannelexport` fixture。
  - 桥：`POST /video/edit` 新增 action `channelExport`（params: `destination`/`directory`, `channels?:[string]`, `covers?:bool`, `times?:[double]`, `preset?:string`, `overwrite?:bool`），返回 manifest/records 摘要；`/video/state` 或 `exportReport` 可带 `lastChannelExport` 摘要（不包含文件内容）；`ep()` 与 `ToolDefinitions` 的 `videoEdit` 描述同步（不新增工具名）；错误码复用 `VideoExportDiagnosisCore` 阶段映射 + 上述码。为自动化测试允许 `height?` 覆盖导出高度（或使用调用者传 preset），仅作测试/用户可选低分辨率，不改变默认 1080p。

**实现拆解**：① Core+harness 路径/画布/封面/清单真值；② Service 逐项复用 `VideoExportAttempt`/帧渲染/manifest 原子写；③ UI Sheet/桥/状态/ep/三语/snapshot；④ E2E `video-channel-export-e2e.py`（2s 测试源+低分辨率 preset 或 height=360 加速；导出横屏+竖屏+封面；ffprobe 断言分辨率/时长/编码可读；manifest 哈希/状态/顺序；目标已存在拒绝、取消/失败项记录、无网络/无覆盖源、快照；回归 `video-parity`/`video-alpha-export`/`video-frame-export`/`video-export-diagnosis`）。

**风险与回退**：多画幅替换 canvas 后字幕/标题/响应式布局可能切边—manifest/UI 明确“使用项目适配规则（fit/fill）”，不自动改 clip；大项目多文件导出耗时—顺序执行+取消/进度，不做并发编码；文件名冲突/覆盖保护；回退只保留单画幅导出与 plan 信息，已生成 manifest 文件仍可读。

---

## 8. ⑥ ImagePro I-04：大图内存预算估算与护栏解释（P2，M）

**用户场景**：用户打开超大图片/新建超大画布时看到“约 X GB”的数字，但当前估算只按 8bit×层数×固定 11 份算；16bit 工作格式、蒙版、选区、撤销快照、导出缓冲并未分开，导致警告可能过于武断或低估。用户需要看到内存由什么构成、不确定性来自哪里、为何护栏阈值不变，而不是单一假精确数字。

**现状依据**：
- `LargeImagePolicy.swift:31-49` `estimate(pixels:layers:)` = `pixels × bytesPerPixel(4) × layers × residentCopies(11)`；`decide` 只按像素 100M/250M（`:55-62`）；`LargeImageGuard.swift:195-213` 用它显示单一 `about X GB`。
- `ImageEditorDocument.swift:100-120` 历史深度按像素动态（2/10/40 步），`ImageEditorDocument.swift:28-33`/`ImageEditorRaster.swift:114`/`ImageEditorSession.swift:432` 有显示降采样/预缩/选择蒙版缓存；`ImageEditorSession.swift` 的 16bit 像素格式存在（v0.8.85），但估算没有位深输入。
- `PSDWriterCore.swift:68` 另有独立 100MP 写入限制；`ImageEditorCommands.swift:572-584` 大画布护栏已有。

**设计契约**：
- 新增/扩展 Foundation-only `ImageMemoryBudgetCore.swift`（或扩展 `LargeImagePolicy` 保持旧 API）：
  - `Input { width, height, layers, bitsPerComponent (8/16), masks, hasSelection, historySteps? , exportBuffer? }`；`Budget { pixelCount, megapixels, bytesPerPixel, layerBytes, maskBytes, selectionScratchBytes, historyEstimateBytes, compositeScratchBytes, exportScratchBytes, minBytes, expectedBytes, maxBytes, assumptions:[String], confidence: low|medium }`；公式透明：层位图 = pixels×bytes×layers；16bit=8B/px（或 channel? 按文档像素格式定义并在实现前核对 `ImagePixelFormat`）；蒙版灰度按每层 1B/px（16bit 蒙版按配置）；缓存/选区/导出给上界与下界；动态 history 按 `maxHistory` 上限估算（2/10/40）而不是固定 11 倍；旧 `estimate(pixels:layers:)` 保持签名（默认 8bit/1 层/旧系数兼容测试锁定），新 `budget(...)` 输出区间；护栏阈值 100M/250M 不变。
  - 严重度/建议：`normal`/`confirm`/`reject` 沿用旧 `Decision`，只改变显示的 range 与 factors；若估算区间跨越确认线/拒绝线，文案说明“区间跨越阈值，基于...假设”，不自动改变原判。
- Store/UI：`LargeImagePolicy.decide` 增加可选 `bitsPerComponent`、`layers`/`masks`/`is16Bit` 探测；`LargeImageGuard` 读取图片头部属性（ImageIO `CGImageSourceCopyPropertiesAtIndex` 读 `BitsPerComponent`/格式，读不到用 8bit + 标注“位深未知”）；确认/拒绝弹窗显示 `min–max GB` 或“约 X GB（范围 Y–Z）”，列出依据（层数、位深、蒙版、撤销步数、显示缓存；不承诺实际 RSS）；`LargeImagePolicy`/`LargeImageGuard` 现有测试文案同步本地化三语；`/image/state` 增加 `memoryBudget`（当前文档实际格式/层数/区间/assumptions，零像素内容），桥 `POST /image/memory-estimate` 可选只读预检（尺寸/层数/bitDepth，不分配）。
  - 不做：不改 250MP 拒绝、不改变降采样策略、不实际测量/挂钩系统内存压力、不承诺真机 RSS 精确值；真机峰值实测记录继续作为后续性能资料（`docs/AGENT-TESTING`/规划）。

**实现拆解**：① Core/旧 API 兼容 + harness（8/16bit、层/蒙版/撤销/边界/整数溢出）；② Guard 头部位深探测与弹窗 range；③ `/image/state`/estimate 桥 + 三语/AX（`image.memoryBudget.*`）；④ E2E `image-memory-budget-e2e.py`（小型 16bit/8bit PNG 或新建画布→state budget 字段/assumptions；大尺寸只读估计不分配；阈值边界 100MP/250MP 决策不变、弹窗不可在无人值守挂起）；回归 `image-crop`/`image-vector-mask`/`image-export-integrity`/`image-ora`。

**风险与回退**：公式调整可能改变提示文案但不改阈值与行为；16bit 读取失败回落 8bit 并标明；避免在 UI 主线程做大图解码（仅读头属性，已有模式）；回退 `estimate(pixels:layers:)` 旧行为，仍保留 range 字段可选。

---

## 9. ⑦ 办公 O-08：打印分页核心与 PDF 块边界（P1，M–L）

**用户场景**：用户导出长 Markdown 或白板为 PDF 时，希望段落/表格行/卡片不恰好被 A4 页边界切开，页数合理；如果布局坐标/页面状态不支持，要明确告知退回了几何分页，而不是悄悄切坏内容或假称保持。

**现状依据**：
- `DocumentConvert.swift:253-306` `paginatedPDF` 以固定 `pageHeight=841.89` 逐片 `WKPDFConfiguration.rect` 切片；`DocumentConvert.swift:307-...` `renderHTMLToPDF` 等待后走该函数；无原子块测量/避切/分页核心；v0.9.34 O-06 已加打印 CSS `pre-wrap`/表格宽度等，但仍是固定切片。
- `WhiteboardPDFExport.swift:23-78` 整板渲染成图后调用 `WhiteboardPDFLayout.slices` 固定切片；`WhiteboardPDFLayout.swift:7-29` 纯数学按 `contentHeight` 切；`BoardRenderService` 目前返回 image/errors（无 cardRects）；v0.9.34 已加 `complete/truncated/warnings`，但卡片跨页仍可能被切。
- 全仓无 `PrintPaginationCore.swift`（v0.9.34 规划 §14.1 明确记缺），`DocumentExportResult`/PDF 导出没有分页模式/fallback 字段。

**设计契约**：
- 新增 Foundation-only `PrintPaginationCore.swift`（harness SOURCES）：
  - `struct Atomic { top: Double, bottom: Double, allowSplit: Bool, id: String? }`（`bottom>top`，按 top 排序；非法/越界/重复输入清理或返回 error；上限 2000 个原子）。
  - `struct PageSlice { top, height }`；`struct Plan { slices:[PageSlice], totalPages, splitAtomicIDs:[String], avoidedSplits:Int, mode: exact|geometricFallback, fallbackReason? }`。
  - 贪心算法：页起点 `s`，`limit=s+pageHeight`；若存在原子在 `limit` 前完整结束，取最晚完整边界（下一原子起点或内容末）；若下一原子跨越 `limit`：若其高度 > pageHeight 且 `allowSplit` → `limit` 切并记 `splitAtomicIDs`；否则把页底提前到该原子 `top`（若 `top==s` 且高度≤pageHeight 必可放，允许 `limit` 切保证前进）；超过内容末尾最后页高度=剩余；空内容 0 页；零/负参数 `invalid-params`；分页覆盖连续无重叠、页内无空白页（avoided 留白上限/每页最大留白可配置但默认允许避切空白）、总页数单调合理；乱序输入排序。
- Markdown 接线：
  - `DocumentConvert.renderHTMLToPDF(_:baseURL:to:)` 在现有字体/图片等待后，在已加载 WebView 执行只读 JS 收集顶层块级元素（并展开 table 的 `tr`、`pre` 为原子；给每块稳定 id；忽略 display:none/空块；坐标从文档顶部 0 计算）→ `PrintPaginationCore.plan` → 按 slices 用 `WKPDFConfiguration.rect` 逐页生成 PDF；若 JS 失败/原子数为 0/坐标校验失败/超过上限/页面高度异常 → 退回现有几何切片并在结果标 `pagination = "geometric-fallback"` + warning，绝不静默。
  - 结果暴露：`DocumentExportResult`/转换消息/桥 `/diag/office-markdown` 返回 `pagination` 字段（`block-boundary`/`geometric-fallback`/`geometric`）及页数/avoidedSplits/splitCount；`MarkdownDocumentView` 导出状态如 fallback 显示明确提示；PDF 渲染仍栅格/WebView，不宣称文本重排可搜索。
- 白板接线（可裁剪子项，但若做需同标准）：
  - `BoardRenderService.render` 结果增加 `cardRects`（JS 查询 `.wb-card` 的 top/height 相对画布顶部，乘以 PDF 内容宽/渲染宽比例；过滤非法/重叠按顺序）；`WhiteboardPDFExport.pdfResult` 用 `PrintPaginationCore` 以卡片为原子；超高卡只允许整卡移至新页还是允许切？按 D8：`allowSplit` 仅当卡高 > 页高，切并记 `splitCardCount`；缺失 rect/坐标不可信 → 退回 `WhiteboardPDFLayout.slices` 并在 `warnings` 加 `pagination-geometric-fallback`、`complete=false`；保留 12k 高度截断与 error 传播、标题元数据。
- 测试/回读：不依赖前台；现有 bridge `/diag/office-markdown` / `/whiteboard/export` 用于 E2E；用 `tests/tools/pdf-text-main.swift` 或 PDFKit 读取页文本/页数，验证块不跨页、长表/超高卡拆分标记、fallback 字段；快照/文档 `OFFICE-SUPPORT`/`BRIDGE` 更新。

**实现拆解**：① `PrintPaginationCore` + harness 边界真值；② Markdown JS block 收集+切片+fallback+结果字段；③ 白板 cardRects+切片+fallback（可裁剪但保留告警）；④ E2E `office-pagination-e2e.py`（夹具长文≈多块+表+超长 pre；PDF 页数/文本块完整性/fallback；白板多卡+超高卡；`pagination`/`warnings`/`complete` 字段）；回归 `markdown`、`pdf-export-pages`、`office-preservation`、`pptx-export`。

**风险/回退**：WebKit DOM 与 PDF 坐标单位（CSS px vs PDF pt/RTF）可能有漂移，0-day 必须用小样本验证（标题/块 marker 页边界）；坐标不稳定时默认 fallback 保证不丢内容；长文档 JS 收集上限 2000 块，超限 fallback；分页结果须测试页数不增加过多空白页；回退只需恢复旧几何切片（保留 Core 单测）。

---

## 10. 跨条目契约、状态机与错误码

### 10.1 共享 Core 与文件地图（Foundation-only，全部进 `tests/run.sh` SOURCES）

| Core/文件 | 归属 | 复用方 | 关键类型/职责 |
|---|---|---|---|
| `PromotionContentReadinessCore.swift` | P-06 | UI/桥/Agent 工具/harness | 诊断/严重度/素材 probe/evidenceRefs |
| `InteractionEvidenceCore.swift` | P-03 | PromotionStore/ReplyDesk/ReplyHelper/桥 | 上下文评估/回复证据/去重键 |
| `CampaignAssetCatalogCore.swift` | B-07 | P-06/CampaignAssetService/菜单/harness | 素材 manifest/sanitize/dedupe |
| `AccountExecutionContextCore.swift` | A-07 | A-07 服务/P-03/W-08/发布回执/harness | account context resolve/validate/failure |
| `DPPStudioActionPlanCore.swift` | F-05 | DPPStudioSheet/桥/trial runner/harness | effects/plan/blockers/receipt |
| `OperationsRunCore.swift` | W-08 | OperationsLoop/OperationsLoopPlan/Job/harness | step plan/state/idempotency/dayKey |
| `VideoChannelExportCore.swift` | V-07 | VideoChannelExportService/桥/UI/harness | channel canvas/cover/plan/manifest |
| `ImageMemoryBudgetCore.swift`（或 `LargeImagePolicy` 扩展） | I-04 | LargeImageGuard/ImageEditorDocument/桥/harness | memory range/assumptions |
| `PrintPaginationCore.swift` | O-08 | DocumentConvert/WhiteboardPDFExport/harness | atomic plan/slices/fallback |

### 10.2 持久化与兼容

- 新增持久化字段**全部 Optional + `decodeIfPresent`**：`PromotionInteraction` 新锚点/replyEvidence、`PromotionPost.evidenceRefs`、`MentionSource.query/accountID?`、如需 `PromotionCompetitorSource.accountID?`（实现前核对同步结构）；`PromotionCampaign.assets` 语义不改。
- 素材 manifest/运行 state/manifest 都是本地 JSON 文件，版本字段显式，写前 `.bak`、原子替换；不写秘密/Cookies/页面正文；账号绑定仍设备本地，不新增同步域。
- 旧文件夹具：legacy `PromotionInteraction`（无新键）、legacy post/campaign（仅 assets 路径）、旧 `MentionSource`、旧白板/Markdown 转换无分页字段均需 harness/E2E 解码检查。
- `SyncStore`：若运营新增字段需确认 promotion 域同步序列化 round-trip 与删除/冲突路径不变；不新增域。

### 10.3 桥/工具/文案登记

- 新增/扩展桥：`POST /promotion/readiness`、`POST /promotion/campaign/asset`、`GET /promotion/campaign/assets`、`GET/POST /promotion/loop*`、`POST /dpp/studio/action-plan`、`POST /dpp/studio/action-trial`、`/video/edit action=channelExport`、`/image/memory-estimate`（+现有 `/image/state`、`/promotion/state`、`/promotion/interaction*`、`/diag/office-markdown`、`/whiteboard/export` 字段扩展）；全部 `ep()` 文案与 `docs/BRIDGE.md` 更新。
- **不加 Agent 新工具名**（避免 tool-names 夹具/能力页膨胀）；只扩展现有工具参数或回执：`promotionPreflight`、`promotionInteractionReply`、`promotionBrief`、`pageAction`（保持审批）、`promotionAccountSession`（context receipt）。若实现中发现必须新增工具，须同步 `tests/check-capture-actions.py --fix`、工具名夹具、能力页、targeted 登记和评估用例。
- 新 UI 文案全走 `String(localized:)` 并补 `Localizable.xcstrings` en/zh-Hans/zh-Hant；AX ids 统一 `ops.*`/`video.*`/`dppstudio.*`/`image.*`；快照 fixtures：`promotionreadiness`、`campaignassets`、`promotionreply`、`dppstudiotrial`、`operationsloop`、`videochannelexport`（可选 `operationscontext`）。
- 状态机与真值表：
  - **P-06 readiness**：`ready = blockers.isEmpty`；输入变化→重算，不持久化；blocker 阻止 Prepare；旧 `PromotionPreflight` warning 文案保持不变。
  - **P-03 reply evidence**：`pending --fill--> pending + replyEvidence(dpp/fallback)`（不自动 replied）；`pending --mark(replied/ignored)--> replied/ignored + manual/agent-mark`；账号绑失效/上下文变化后 fill 返回 `account-context-changed`；`replied` 无平台核验标识。
  - **F-05 plan**：`validated action -> plan(danger/outbound/persist => requiresApproval, canTrial=false; local fill-only => canTrial=true; invalid/ambiguous => blocked)`；trial 仅 `canTrial && page ready && targets unique`；结果 `ok|blocked|failed`，不写公共副作用账本。
  - **W-08 run**：`pending -> running -> completed|partial|failed|cancelled`；dayKey 幂等 `done/changed/noChange` 重用；通知只在 `changes/action>0` 或 `failed > 0` 发一次；`force` 只影响本 run 是否跳过 completed 步骤。
  - **V-07 export**：`planned -> exporting -> done|failed|cancelled` per channel；manifest 恒落盘（成功/失败/取消都写最终状态）；已存在目标默认 `output-exists` 不覆盖。
  - **Error codes 汇总**：P-06 `invalid-input`/`post-not-found`/`asset-unreadable`/`asset-analysis-failed`；P-03 `account-context-required`/`account-unbound`/`target-ambiguous`/`target-missing`/`context-insufficient`/`invalid-interaction`；A-07 `account-session-unbound`/`account-container-unavailable`/`account-context-changed`/`account-origin-mismatch`；F-05 `effect-requires-approval`/`step-not-allowed-in-studio`/`target-ambiguous`/`page-unsupported`；W-08 `query-missing`/`step-failed`/`state-persist-failed`/`already-completed-today`；V-07 `invalid-channel`/`duplicate-channel`/`empty-timeline`/`invalid-cover-time`/`output-exists`/`export-failed`；I-04 `invalid-dimensions`/`bits-unknown`；O-08 `invalid-params`/`pagination-fallback`（warning）/`coordinate-unverified`。
  - 所有 Agent 工具/桥失败统一 `Error: ` 前缀（现有工具约定）；JSON 桥返回 `ok:false`/`error`/`code`，不改旧成功字段。

### 10.4 UI 线框（简要）

```
P-06 Prepare Sheet:
┌ Prepare to publish ─────────────────────────────┐
│ [post title + platform]                          │
│ Readiness: 2 blockers · 1 warning  [Recheck]     │
│  ✖ title-too-long  X · title 52/40               │
│  ✖ asset-dimension-mismatch  xiaohongshu 1200×675│
│  ⚠ link-missing                                  │
│ Operations Account [Select ▾]                    │
│ [Prepare Draft] (disabled until blockers clear)  │
└──────────────────────────────────────────────────┘

W-08 Operations Loop card:
Last run 09:45 · completed / partial · 3 steps
✓ mentionScan (2 new)  ✓ competitorCheck (1 changed)  – attribution (not signed in)
[Run now] [Details]

F-05 Studio action row:
opsCompose · local fill-only · [Plan] [Trial Fill Locally]
opsPublish · outbound/persist · approval required (no Studio execute)
```

---

## 11. 统一验证矩阵、性能预算与第 0 天 Go/No-Go

### 11.1 验证矩阵

| 层 | 覆盖 | 通过线 |
|---|---|---|
| Harness | 9 个 Core + 旧 `PromotionPreflight`/session/interaction 兼容、桥 ep 路由文档、tool 夹具、三语本地化、约定/实例寻址静态门 | `tests/run.sh` 全过；新 Core 真值/边界必测 |
| 定向 E2E（每项新增/扩展相关脚本，全部 `--no-activate` 后台封闭实例） | `promotion-readiness`、`promotion-interaction-evidence`、`browser-campaign-capture`、`promotion-account-context`、`dpp-studio-trial`、`operations-loop`、`video-channel-export`、`image-memory-budget`、`office-pagination` | 每个脚本 ≥新条目数（总体目标 ≥15+15+12+15+18+14+18+12+16）；零前台/零安装版/零真实公开动作 |
| 回归 | `promotion-sessions`/`promotion-publication`/`promotion-agent`/`promotion-identity`/`promotion-accounts`/`promotion-setup`、`dpp-studio-preview`/`dpp-forms`/`dpp-adapter`、`task-triggers`/`resident-unknown-recovery`、`video-alpha-export`/`video-frame-export`/`video-export-diagnosis`/`video-parity`、`image-crop`/`image-vector-mask`/`image-export-integrity`/`image-ora`、`markdown`/`pdf-export-pages`/`office-preservation`/`pptx-export`、`capture-e2e contextmenu`、相关静态检查 | 改动面相关回归通过，记录跳过/环境原因；不跑无关全量 |
| 发版 | 按 VERSION-PLANNING §5：`tests/run.sh`、`check-whatsnew`、`CHANGELOG`、`release-gates.sh 0.9.35`、`release.sh 0.9.35`（本地稳定双架构） | 由用户明确说「发」后执行；不提前冻结/发版 |

### 11.1.1 五维能力证据映射（规划即验收口径）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-06 内容就绪 | 渠道/素材/证据输入契约 | Prepare/桥/`promotionPreflight` 同 Core | 诊断列表/阻断原因/素材来源 | `evidenceRefs`/manifest 可选重开一致 | 坏素材/坏 URL/无渠道降级 warning，不崩不发 |
| P-03 互动证据 | 新可选锚点/回复证据模型 | Scanner/ReplyDesk/ReplyHelper/工具统一 | 上下文/阻塞标签/“未平台核验” | 旧 interactions JSON 可读，新字段往返 | 账号失效/歧义目标/重复 → 稳定码不误填 |
| B-07 页面素材 | 菜单项+manifest schema | context menu→服务→campaign assets | 右键入口、资产 sheet、toast | manifest `.bak`/重开/旧 assets 兼容 | 下载/解码/越界失败零半条记录 |
| A-07 账号上下文 | Core resolve 真值表 | 扫描/健康/竞品/回复/发布共用 helper | 上下文模式/回执、账号错配拒绝 | 旧绑定 Optional 兼容 | 缺失/停用/改绑/容器缺 fail-closed |
| F-05 Studio 试跑 | effects/allowlist 规则 | Studio plan/trial runner/桥 | 动作计划/审批提示/试跑回执 | 不落敏感值；receipt 内存/可选诊断 | 非 local/歧义/坏页阻止；不绕审批 |
| W-08 运营循环 | 步骤计划/幂等键/dayKey | OperationsLoop→scanner/checker→Job | 分步结果/失败码/通知一次 | 本地 run state 原子写 `.bak` | 单步失败不阻塞、重启不重复副作用 |
| V-07 渠道导出 | 渠道/画布/封面/路径规则 | Service 逐项导出+manifest | Sheet 进度/状态/路径 | manifest 成功失败均可读 | 冲突不覆盖/取消边界/项目改动标记 |
| I-04 内存预算 | 位深/层/蒙版/撤销假设 | LargeImageGuard/budget/桥 | 区间与依据文案 | 仅读文件头；state 可查 | 位深不可知标注；不改阈值不自动降采样 |
| O-08 打印分页 | 原子/切片算法与上限 | Markdown/白板 PDF 接线 | 页数/避切/fallback 告警 | 导出结果字段可回读 | 坐标/JS/超限 fallback 不丢内容 |

### 11.2 性能/资源预算

- A-07/W-08 后台扫描每个源超时沿用现有 18–20s，单次每日循环最多 6 源+竞品源；所有临时标签关闭、WKWebView/ephemeral 释放；失败不阻塞其余步骤；不占前台、不发模型调用。
- P-03/F-05 就绪计划为纯内存/O(步骤)；Trial fill 只对唯一可见目标；不在主线程做长网络等待。
- B-07 单图片限制沿用 ImageIO/本地读取上限（默认 ≤20MB/不下载远程 URL 到内存外）；manifest 200 records 上限。
- V-07 顺序导出，逐项复用导出临时文件与回读，不在主线程编码；manifest 原子写。
- I-04 只算数，不解码位图为像素；Guard 只读头属性。
- O-08 原子块收集上限 2000；超限立即 fallback，不拖死 WKWebView；分页 PDF 通过现有异步加载/等待。

### 11.3 第 0 天 Go/No-Go（实现前先做，失败则裁剪/顺延该项）

1. **F-05**：核对 DPP actions 的 `effects`/`danger` 在 `AgentSessionStore` 与 `pageAction` 的实际判定；确认本地 fill 试跑不会绕过任何审批/host 校验；若无法安全区分 local fill-only，先仅交只读 plan（记录 F-05 真实执行顺延）。
2. **O-08**：`WKPDFConfiguration.rect` 与 DOM `getBoundingClientRect` 坐标/缩放/页边距实测；不匹配则按 D8 fallback，不硬调切片。
3. **A-07**：验证 `WKWebsiteDataStore(forIdentifier:)`/nonPersistent 在后台封闭实例可用且 profile dataStore 优先级不被窗口档案覆盖；若容器打开不可用则 fail-closed 并仅保留只读提示。
4. **W-08**：验证 `AgentScheduler.addBuiltin` 可在无模型/无前台运行并关闭临时标签；若 builtin 路径与常驻锁冲突，先保留手动循环，不强行改调度。
5. **P-03**：验证 DPP `opsReply` DOM 目标与唯一可见判断在夹具页可执行；若目标模式不稳，试跑仅支持 DPP 声明目标不降 generic fallback。
6. **B-07/P-06**：验证右键菜单条目表静态检查与 `addCampaignAsset` 现有路径兼容；若右键注入受页面 CSP/iframe 影响，保留桥/命令入口并标边界。

---

## 12. 批次、依赖与提交顺序（用户说「按默认开始」后）

| 批次 | 条目 | 依赖 | 提交/验证 |
|---|---|---|---|
| 批 0 | 第 0 天 Go/No-Go 小样本核对；建 `feat/v0.9.35` | 基线 `5e0a94a8` | 0-day 记录（可放规划/临时日志，不改产品） |
| 批 A（运营地基） | A-07 账号执行上下文 + P-06 内容就绪（Core/Store/桥） | 先落 A-07 服务 → P-06 依赖 A-07 素材/账号上下文只读 | 每项独立 commit；harness + 定向 E2E；改共享桥/字段先跑旧 `promotion-*` 回归 |
| 批 B（浏览器/运营素材） | B-07 页面素材入库+manifest（复用 P-06 Core/Store） | 批 A / B-07 Core | 独立 commit；contextmenu/静态夹具/E2E/snapshot |
| 批 C（互动/自动化） | P-03 互动上下文与回复证据 + W-08 运营循环编排 | A-07 上下文、B-07?（不需要） | 两项各自 commit；先 P-03 或 W-08 Core 独立；E2E 后台无模型 |
| 批 D（融合/交付） | F-05 Studio 计划与受控试跑 + O-08 分页核心/PDF 块边界 | F-05 复用 F-04/审批；O-08 依赖 0-day 坐标验证 | 各自 commit；E2E + 回归 dpp/markdown/pdf |
| 批 E（专业创作/办公） | V-07 渠道导出 + I-04 内存预算 | 独立 | 各自 commit；E2E + 回归 video/image |
| 批 F（收口） | 可选轨 ⑩⑪⑫⑬、三语、What's New、CHANGELOG、BRIDGE/OFFICE/ROADMAP/BACKLOG、全量相关回归、最终构建 | 所有条目 | 按文档规范提交；等用户「发」走 §4.2/§5 闸门 |

每项一个 commit、独立构建与定向验证；不把多个跨模块修复捆成一个提交。改动 `AutomationServer.swift`/`Localizable.xcstrings`/`tests/main.swift` 时各条目仍保持自己的提交范围（必要时同文件按 hunk 拆分/顺序提交，不混 unrelated）。

---

## 13. 开放问题、Risks 与后续迭代路线（合理项不丢）

### 13.1 待用户拍板/默认开放问题

- **P-06 blocker 门禁**：默认 D1 直接禁用 Prepare；若用户希望允许“用户覆盖”可改为二次确认（当前按不放行设计）。是否同意？
- **B-07 素材来源 manifest 仅本地**：跨设备同步运营素材文件不在本版（不新增同步域）；如用户需要跨设备素材库，留后续 P-01/P-02 平台/同步扩展。
- **F-05 试跑范围**：默认只本地 `fill`（D4）；是否扩大本地 click/scroll 需单独评审（不建议本版）。
- **V-07 渠道映射**：D6 映射不是平台官方硬规格，是否同意按内置+可取消项实施；本版不改 `ChannelAssetSpec` 图片尺寸。
- **O-08 白板卡片分页**：若 0-day 坐标不稳定，O-08 可先只完成 Markdown 块边界+Core 并保留白板几何 fallback 告警；是否接受？
- 真实平台 L3/L4/L5 验证：本版不做；如需真实验证需用户提供测试账号并另行授权，不能混入自动化测试。

### 13.2 主要风险

- 账号上下文/回复功能触及 `PromotionStore` 同步数据与后台 WebView：必须跑旧 JSON 解码、promotion 同步/隔离回归；任何失败不得回落到 default store。
- F-05/O-08 的平台/WebKit 坐标与 DOM 行为存在版本差异：0-day 验证 + fallback/阻断优先于假成功；不在无人值守下执行试填/弹窗。
- 运营新字段/桥/工具参数可能触发静态夹具（tool-names/routes/targeted/localization）：每个提交跑 `tests/run.sh` 相关静态门并更新文档。
- 不要把本地 L2/夹具通过写成真实平台 L3/L4；UI/摘要/文档使用“本地验证/未平台核验”措辞。
- 测试必须后台封闭实例、无系统授权、不触碰安装版；禁止 `open` 正式版/`pkill -x Desire` 等红线沿用。

### 13.3 后续与候补池（不因本版未取而丢弃）

- 运营后续：**P-07 指标来源/观测窗口/实验口径与报告**（`PromotionPost.metrics`/`MetricsImport` 当前只有 views/likes/comments/collectedAt，无 source/window/缺数据非0；`PromotionExperimentAnalysis` 需声明样本短板）；**P-01 四平台真实只读预演/L3 登记**；**P-02 真实授权发布/回执 L4/L5**；**P-04 多账号调度/团队/审计**；**P-05 运营证据矩阵持续维护**。
- 八主题候补：A-06 技能契约评估（已有版本/历史/usage/candidates，剩余评估规则待核实）；B-06（扩展安装权限/风险/不支持项已在 `PluginPackageCore`/`PluginInstallSheet` 存在，后续仅补扩展边界审计，不重复造入口）；F-06 表达式/断点续跑；W-04 队列接管边界（已有租约/文件锁需再核后决定）；W-07 持久 hook/幂等；V-05 HDR/HLG、V-06 嵌套序列（独立 spike 门槛）；I-06 RAW/CMYK/大图分块（独立 spike）；O-05 办公兼容矩阵持续维护；O-07 50k 流式/公式引擎/自由白板（独立评估）。
- 文档/规范：`docs/ROADMAP-BACKLOG.md` 已新增/更新本版候选 ID 与状态；分析报告原文不改写，后续只追加结论链接。

---

## 14. 规划检查记录（2026-12-17）

- 基线 `main` / `5e0a94a8`（v0.9.34 已发版 + 运营专项合并 + 第八主题规范）；已读 `docs/VERSION-PLANNING.md`、`docs/ROADMAP.md`、`docs/ROADMAP-BACKLOG.md`、`docs/OPERATIONS-*.md`、`docs/ANALYSIS-*-2026-12-16.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/OFFICE-SUPPORT.md` 及近期源码。
- 逐项 grep/读码复核：`PromotionPreflight` 仅 Agent 工具调用、`PromotionPreflight.swift:7-68`；`PromotionInteraction.swift:6-79`、`MentionRadarScanner.swift:18-59`、`PromotionReplyDesk.swift:62-153`、`PromotionReplyHelper.swift:18-70`；`PageContextMenuModel.swift:16-107`、`CampaignAssetPlan.swift:5-63`、`PromotionCampaign.swift:43-50`、`BrowserToolProvider+DOMTools.swift:2371-2412`；`PromotionAccountSessionStore.swift:17-83`、`MentionRadarScanner.swift:43`、`PromotionAccountHealthChecker.swift:20-36`、`PromotionCompetitorChecker.swift:21-32`；`DPPStudioSheet.swift:12-20,678-752`、`DPPStudioPreviewSection.swift:199-209`、`BrowserToolProvider+DOMTools.swift:1418-1535`、`AgentSessionStore.swift:6235-6256,6490-6510`；`OperationsLoop.swift:26-89`、`OperationsLoopPlan.swift:87-172`、`PromotionAutomation.swift`；`TimelineCore.swift:910-936`、`VideoEditorStore.swift:3245-3265,3432,3644`、`CampaignAssetPlan.swift:5-33`；`LargeImagePolicy.swift:31-62`、`LargeImageGuard.swift:195-213`、`ImageEditorDocument.swift:100-120`；`DocumentConvert.swift:253-306`、`WhiteboardPDFExport.swift:23-78`、`WhiteboardPDFLayout.swift:7-29`。
- 本稿只新增规划文档并按流程更新 `ROADMAP.md`/`ROADMAP-BACKLOG.md`（标记候选 `已纳入 v0.9.35 规划（未实施）`）；**未改产品代码、未建分支、未构建/跑测试、未发版**。下一步等用户确认范围或说「按默认开始」。

---

## 15. 实施与验证记录（2026-12-17）

### 15.1 交付提交（`feat/v0.9.35`，每项独立 commit）

| 条目 | 提交 | 实施内容与关键边界 |
|---|---|---|
| A-07 账号执行上下文 | `af8a0b2b` | `AccountExecutionContextCore`/`AccountExecutionContextService` + 隔离/临时会话；提及、健康、竞品、回复、发布预演统一显式账号上下文；缺账号/停用/解绑/改绑/跨源/访客窗 fail-closed，不回落默认 store；公共扫描 ephemeral 不写持久 Cookie；账号回执无 Cookie/容器 UUID；`promotion-account-context` 26/26 |
| P-06 内容就绪预检 | `cfa1b3f4` | `PromotionContentReadinessCore`/`PromotionReadinessService`；渠道限制/占位符/承诺词/版本/链接/重复/证据/素材维度确定性 blocker/warning/fingerprint；`evidenceRefs` Optional 兼容；Prepare 面板阻断 + Check Readiness、`/promotion/readiness`、`promotionPreflight` 工具、`promotionreadiness` 快照；`promotion-readiness` 26/26 |
| B-07 页面素材与清单 | `ad5b353e` | `CampaignAssetCatalogCore`/`CampaignAssetService`；右键图片 Add to Campaign 动态子菜单→本地复制/渠道变体/manifest（`.bak`、200 条上限、去重、相对路径、哈希）；旧 `assets` 只读兼容，损坏 manifest 保留报错；`/promotion/campaign/assets`、`/promotion/campaign/asset`、`campaignassets` 快照；`browser-campaign-capture` 24/24 |
| P-03 互动上下文与证据 | `6ffa00bf` | `InteractionEvidenceCore`；互动 Optional 锚点/回复证据/上下文评估（旧 JSON `decodeIfPresent` 兼容）；搜索片段不冒充 thread-bound、缺作者/线程/账号/错账号/已回复/过期阻断；显式账号回复准备、DPP `opsReply`/fallback 唯一可见目标才填充；填充/手动/Agent 证据永不标平台核验；回复台/回复行阻塞与证据展示、`/promotion/interaction/reply` fill/evidence 校验、`promotionreply` 快照；`promotion-interaction-evidence` 32/32 |
| F-05 Studio 计划与试跑 | `1ee51023` | `DPPStudioActionPlanCore`/`DPPStudioTrialService`；effects/danger 分类、审批提示、仅 `effects=local` 且全静态 `fill` 才本地试填；先校验唯一可见目标，无点击/提交/导航/存储写，receipt 不含值；页面 unsupported/loading/host-mismatch 优先阻断；`/dpp/studio/action-plan`、`/dpp/studio/action-trial`、Studio 计划区、`dppstudiotrial` 快照；`dpp-studio-trial` 26/26 |
| W-08 每日运营循环 | `e873d651` | `OperationsRunCore`；dayKey 步骤计划/幂等/部分失败/通知去重，mentionScan/competitorCheck/attributionDelta/todoCollect；状态原子落盘 `operations/loop-state.json`+`.bak`（只存 ID/计数/码，不存页面正文）；force 重跑；内置 `operationsLoop` 调度；`/promotion/loop`、`/promotion/loop/run`、`/promotion/competitor/source`、循环卡与 `operationsloop` 快照；`operations-loop` 15/15 |
| V-07 渠道多画幅导出 | `74fdb423` | `VideoChannelExportCore`/`VideoChannelExportService`；内置渠道画布/封面计划（x/juejin/v2ex 横屏、xiaohongshu 竖屏、square，本地默认非官方规格）、15/50/85% 或自定义封面、顺序复用既有导出校验、`ChannelExports/<project>-<timestamp>/` + manifest（`.bak`、哈希/尺寸/时长/状态，成功失败取消均写）；不覆盖已有输出；`/video/edit action=channelExport`、Channel Export Pack Sheet、`videochannelexport` 快照；`video-channel-export` 17/17 |
| I-04 大图内存预算 | `8f0dd197` | `ImageMemoryBudgetCore`；8/16-bit、层、蒙版、选区、撤销、显示合成与导出缓冲输出 min/expected/max 与假设，位深未知标低置信；`LargeImagePolicy.budget` 只读估算，旧 estimate/decide 与 100MP/250MP 阈值不变；`/image/memory-estimate`、`/image/state` `memoryBudget`、`/image/large/pending` range/assumptions、Guard 弹窗展示；`image-memory-budget` 17/17 |
| O-08 打印分页 | `bd55eb51` | `PrintPaginationCore`；原子段落/表格行/卡片/长 pre 避切分页，超高单元允许拆分并记录 `splitCount/splitIDs`；Markdown→PDF 按 DOM 块 + `WKPDFConfiguration.rect` 切片合成 A4，白板 PDF 用卡片 rects 检查边界；坐标不可用/空内容/超 2000 原子/合成失败显式回退几何切片并标 `pagination=geometric-fallback`+warning；`/diag/office-markdown`、白板导出分页字段、Markdown 告警；`office-pagination` 13/13 |

补充偏差/边界：白板 PDF 为整页栅格化输出，E2E 验证 A4 页面/文件有效而非文本抽取；Markdown 真实块边界与白板卡片 rect 由页内 DOM 测量驱动，失败时显式 fallback，不宣称无告警的完美分页；真实平台 L3/L4 仍 `not_run`，所有证据仅为本地夹具/L2。

### 15.2 验证与文档

- 构建：Debug 构建 `** BUILD SUCCEEDED **`（0 error，0 warning）；未做 Release 双架构构建（等用户说「发」走发版闸门）。
- Harness：`bash tests/run.sh` → **8421/0**；静态门（路由 `check-routes.py`、捕获动作、video-pro-actions、conventions、localization 8903 键、targeted 291 areas 等）全部通过。
- 新增定向 E2E（全部后台封闭实例、无前台/无授权弹窗）：`promotion-account-context` 26/26、`promotion-readiness` 26/26、`browser-campaign-capture` 24/24、`promotion-interaction-evidence` 32/32、`dpp-studio-trial` 26/26、`operations-loop` 15/15、`video-channel-export` 17/17、`image-memory-budget` 17/17、`office-pagination` 13/13。
- 回归（改动面相关）：`markdown` 18/18、`pdf-export-pages` 5/5、`office-preservation` 18/18、`dpp-studio-preview` 22/22、`image-crop` 14/14、`image-export-integrity` 16/16、`video-parity` 17/17，以及 `promotion-*`（sessions/identity/accounts/setup/publication 等）全部通过。
- 文档：`docs/BRIDGE.md` 增补 v0.9.35 路由；`docs/OFFICE-SUPPORT.md` 记录分页/fallback 边界；`CHANGELOG.md` `[Unreleased]` 写入九项交付说明；`Localizable.xcstrings` 三语补齐 64 个新增键。
- 状态（发版前）：**已实施**；随后发版见 §15.3。

### 15.3 发版记录（2026-12-17）

- 用户明确说「发」。`feat/v0.9.35`（`c39b0359`）先 ff 合入并推送 `main`；在 `main` 运行 `scripts/release-gates.sh 0.9.35` 得首轮回执 `abe269cf`（测试提交 `c39b0359`）。
- 首次 `scripts/release.sh 0.9.35` 在 What's New 闸门失败（缺 `0.9.35` 亮点记录；尚未提交/推送发版分支或构建资产）：已回滚未提交的冻结改动，在 `release/v0.9.35` 补 7 条三语亮点与 14 个本地化键（`82c3adf7`，本地化 **8917** 键、What's New **41** 条最新 0.9.35），重跑闸门得最终回执提交 **`5deaa5c4`**（测试提交 `82c3adf7`；`releaseBuild=passed` 增量 Release 构建零警告 + `smoke=passed` **48/48**；harness/190/agentEval/perf 默认 skipped）。
- 重跑 `scripts/release.sh 0.9.35` 成功：`release/v0.9.35` 冻结提交 **`807ce9ea`**（版本 0.9.35 / 构建 **676**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8421/0**、`check-rust.sh`（fmt/clippy/test）全过、回执/What's New/本地化/版本断言通过；`release-local.sh` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）完成 arm64/x86_64 Release 构建（各 0 警告）、签名、打包、上传与回验。
- 资产（`gh release view v0.9.35` 与本地/SHASUMS 三方一致）：arm64 `Desire-v0.9.35-macos-arm64.zip` **73,195,230 B** SHA-256 `16b292d076734f789f0f0b163e3e25cf2f9d9fb1fc9fe842705c5e7e1093be50`；x86_64 `Desire-v0.9.35-macos-x86_64.zip` **76,765,247 B** SHA-256 `ceafc480f2e5706f7312c5f1c5079065a88cf2810a73166acaab900ebe43966c`；`SHASUMS256.txt` **195 B** SHA-256 `7b66d44f367b90e3c5da3bd79047a5390710a3fd5b2ecaa5e96d2c42c7590033`；`rollout.json` **35 B** SHA-256 `e22b13bd63032be0672c75b72d3683197c9ab0059524aff46c444f7bbde3dd0b`。解包版本/架构/签名校验通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）。
- tag `v0.9.35` → `807ce9ea12d210e886c57d46c8947f76fea1d424`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.35 ；`release/v0.9.35` 已 ff 合回 `main` 并推送（`main` = `807ce9ea`）。**经验**：发版前先跑 `tests/check-whatsnew.py --require <version>`；What's New/本地化属于源码改动，补后必须重跑 `release-gates.sh` 使回执绑定新提交；`release.sh` 失败在冻结前不会破坏 CHANGELOG（重跑前先回滚未提交冻结改动再修，避免重复/混淆）。
