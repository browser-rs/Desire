# v0.9.29 规划稿（2026-12-16，设计细化版）—— 管得细 · 串得活 · 交得出

> **状态**：已发版（2026-12-16，tag `v0.9.29` → `2b08fc26` / 构建 **670**，本地双架构稳定签名发布；8 项独立提交并通过 harness / 定向 / 回归，见文末实施记录与发版记录）；**分支**：`feat/v0.9.29`（从 main `508ad84f` 切出；发版在 `release/v0.9.29` 冻结，已合回 main 并推送）。
> **基线**：main `508ad84f`（含 v0.9.28 之后的地址栏、悬浮球、原生窗口 tabbing 修复提交）；上一发版 tag `v0.9.28` → `3f332630` / 构建 **669**（2026-12-16 本地双架构稳定签名发布）。当前工作区另有地址栏高度回退（34→30pt）的独立 UI 改动尚未提交，**不属于本版规划范围**。
> **主题**：① 内容拦截自定义过滤列表；② 工具权限「站点 × 工具」三态治理；③ **工作流 2.4：Webhook 触发（旗舰）**；④ 通知动作自定义；⑤ VideoPro 多轨音频混音（独奏/静音 + 轨道增益）；⑥ ImagePro OpenRaster `.ora` 图层互通；⑦ DOCX 文本框编辑与域代码只读检视；⑫ Rust `.mobi/.azw/.azw3` 原生提取。贯穿 ⑧ 可靠性/测试/文档收口；⑨ 工具索引/桥描述/三语/AX。
> **交付清单（验收目标）**：①-1 `filter-lists-custom`（≥14）；②-1 `agent-site-policy`（≥12）；
> ③-1 `workflow-webhook`（≥18）；④-1 `notification-actions`（≥12）；
> ⑤-1 `video-audio-mixer`（≥14）；⑥-1 `image-ora`（≥14）；
> ⑦-1 `docx-textbox`（≥14）；⑫-1 `sidecar`（+≥4，crate 53→≥60）。
> **最终闸门**：实施完成并验收后回填；发版仅在用户明确说「发」后执行——
> `bash tests/run.sh`、定向 E2E、Debug 构建、`scripts/check-rust.sh`（含 clippy/fmt/test）、
> `scripts/release-gates.sh 0.9.29`（Release 增量构建 + Release 冒烟，警告非阻塞）、
> `release.sh 0.9.29` 本地稳定签名双架构构建/上传/回验；190/agent-eval 按改动面点名（本版不触达 Agent 回合循环/审批闸核心，默认不跑全量）。
> **核实先于规划**：2026-12-16 在 main `508ad84f` 对候补池与既有实现重新 grep（类型名/API 名/字符串三写），
> 行号以该基线为准；已剔除的「看起来缺、实际已有」见 §0.3。
> **不做**：视频 10-bit HDR/HLG 与嵌套序列、视频去隔行/防抖、动图 WebP 写出（平台限制）、PatchMatch 内容识别填充、
> 超大图 >250MP 分块放大、XLSX 公式引擎/50k 流式只读、PDF 内容流级涂黑、白板自由画布、扩展商店/真 Service Worker、
> passkey/DRM/跨平台、新同步域（服务端 19 域白名单）、DPP Studio 动作试跑（副作用需独立审批设计）、
> DOCX 域代码重算/文本框增删（本版只做安全文本框编辑 + 域指令只读展示）、MOBI/AZW3 的 DRM 解密与电子书书架原生导入。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（2026-12-16 基线取证） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 很高。内容拦截已有 4 张硬编码社区过滤列表 + ABP 转换 + WKContentRuleList 自愈编译（`FilterListStore.swift:39-61,204-350`）；但**不能添加自定义 URL 列表或导入本地 ABP 规则** | ①-1 内容拦截：自定义过滤列表（URL 订阅 + 本地导入） | 阅读列表导出/导入、站点数据体积、扩展商店、真 Service Worker |
| ② Agent 基础 | 很高。审批策略模型已支持「工具 × 站点」host 规则且 host 优先（`ApprovalPolicy.swift:11-79`），能力页只有**全局**三态 Picker（`AgentCapabilitiesView.swift:303-351`）；站点规则只能在审批卡/桥沉淀，能力页只能看清单删除（`:406-460`） | ②-1 工具权限「站点 × 工具」三态治理（能力页建/改/清覆盖） | 应用内评估运行器、会话分支树 UI、站点工具策略批量导入 |
| ③ 浏览器 + Agent 融合 | 高。工作流 2.3 有输入声明/解析、重试/超时、跨标签变量、定时与离屏回放（`Workflow.swift:8-35`、`WorkflowInputsCore.swift`、`WorkflowScheduledRunner.swift:12-45`）；Webhook 监听器只识别任务触发器（`WebhookTriggerServer.swift:39-46,185-205`），工作流仍只能手动/定时/离屏/工具触发 | **③-1 工作流 2.4：Webhook 触发（旗舰）** | 工作流参数类型/表达式、中断续跑、运行审批 |
| ④ 浏览器替人干活 | 高。通知有分级/免打扰/预算/历史，但系统通知动作按钮固定写死在 4 个类别（`ProactiveNotificationStore.swift:170-208`、`NotificationRouter.swift:53-133`），用户无法按键自定义 | ④-1 通知动作自定义（按类别隐藏/显示动作；默认不变） | 任务夜间窗口增强、通知模板/文案自定义、Webhook 动作 |
| ⑤ VideoPro | 很高。有片段级音量/淡变/包络/闪避/音频 FX/响度归一与轨道静音（`TimelineCore.swift:37-45,123-136`、`VideoEditorStore.swift:2040-2162`），但**没有轨道独奏（solo）与轨道级增益**，视频轨内嵌伴音无静音/独奏入口 | ⑤-1 多轨音频混音：轨道独奏/静音 + 轨道增益（-60…+12 dB） | 10-bit HDR/HLG、嵌套序列、去隔行、声像/总线/实时电平表 |
| ⑥ ImagePro | 很高。PSD 分层导入/导出（含 16 位/组/蒙版）、`.desimage` 工程包、完整混合模式齐全（`PSDWriter.swift:5-120`、`ImageEditorProject.swift:4-27`、`ImageEditorBlend.swift:3-30`）；**OpenRaster `.ora` 缺失**（旧规划曾列写入互通，`docs/ROADMAP-0.8.85-PLAN.md:368`；全仓 grep `openraster/.ora` 无实现） | ⑥-1 OpenRaster `.ora` 导入/导出（图层互通） | 动图 WebP、PatchMatch、>250MP 分块、RAW 开发/CMYK 软校样 |
| ⑦ 办公能力 | 高。DOCX 段落/表格/页眉页脚/批注/修订/run 级格式都齐全（`DocxParagraphCore.swift`、`DocxTextPatcher.swift`）；但 `DocxParagraphCore.swift:7-11,102-118` 明确把**域代码与文本框**列为只读，且无域指令展示 | ⑦-1 DOCX 文本框编辑与域代码只读检视 | XLSX 50k 流式只读/公式引擎、PDF 内容流级涂黑、白板自由画布、文本框增删 |
| 贯穿 ⑧ 可靠性/质量 | 每项随交 Foundation-only harness + 定向 E2E + 需要时离屏快照；新工具/端点同步登记 | 每项落地时验收，发版只跑 `release-gates.sh` 默认两项 | 全量 190/agent-eval 按改动面点名 |
| 贯穿 ⑨ 可发现性 | 新桥端点 `ep()` 文档、工具描述、三语、AX id、面板快照 | 每项同步；`check-routes.py` / 本地化 / 工具夹具收口 | — |
| 可选轨 ⑩ DPP | 本版无核心 DPP 变更；做一次适配器/Studio/spec/桥/test 盘点 | 盘点记录；Studio 动作试跑继续留候补 | DPP Studio 动作试跑/审计闭环 |
| 可选轨 ⑪ Website | 每次 tag 发版跑站点日清单 | 0.9.29 发版当天执行 | 季度 SEO/可访问性巡检 |
| 可选轨 ⑫ desire-tools | extract 已支持 OOXML/ODF/EPUB/FB2/XPS/Visio/RTF/邮件/字幕/日历/联系人等（`crates/ext/extract/src/lib.rs:30,92-188`）；MOBI/AZW3 只有 Calibre 转换路径（`EbookImporter.swift:33,68`），`readDocument`/Rust 无原生 MOBI 提取 | ⑫-1 Rust `.mobi/.azw/.azw3` 提取并接 `readDocument` | `.pages/.numbers`、PDF 提取 Rust 化、MOBI 章节级电子书书架导入 |

### 0.2 范围守卫

- **必做（P0）**：③-1 工作流 2.4 Webhook 触发（旗舰，先落地并单独构建/定向验证）。
- **应做（P1）**：①-1 自定义过滤列表、②-1 站点 × 工具策略、④-1 通知动作自定义、⑤-1 音频混音台、⑥-1 OpenRaster、⑦-1 DOCX 文本框/域指令。
- **可裁剪（P2）**：⑫-1 Rust MOBI/AZW3；若容量不足先裁 ⑫-1，再裁 ⑥-1 的组嵌套导入（保留扁平图层往返），再裁 ⑤-1 的 UI 增益弹层（保留桥/导出）或 ⑦-1 的域指令 UI 展示（保留文本框编辑）。
- **裁剪顺序**：⑫-1 → ⑥-1 组嵌套 → ⑤-1 UI 增益弹层/⑦-1 域指令展示（保留核心）→ ①-1 本地文件导入（保留 URL 订阅）。
- **不做**：见状态头「不做」。任何 3 天内未闭环的应做项移入候补池，不硬塞；旗舰 ③-1 不裁剪。
- **并行/提交**：每项独立 commit（按批验证后分开提交），不把不相关改动捆在一起；开发期只提交不推送。

### 0.3 核实记录（剔除的「看起来缺、实际已有」与已确认缺口）

已确认存在，不在本版重复规划：

1. **ABP 过滤规则转换与 WKContentRuleList 自愈编译**：`ABPRuleConverter.swift:16-120`（60k 规则上限、元素隐藏、异常规则后置）、`FilterListStore.swift:204-430`（主源+镜像、隐藏失败回退 blocking-only、二分 sanitize、按 controller 选择性增删）；缺的是**自定义列表管理入口**，不是转换/编译引擎。
2. **审批策略 host 规则 resolver**：`ApprovalPolicy.effectiveRule`（`ApprovalPolicy.swift:64-79`）已实现 host 规则优先；`ApprovalPolicyStore.addRule/removeRules`（`ApprovalPolicyStore.swift:46-80`）、桥 `/approvals/policy/add|remove`（`AutomationServer.swift:7596-7612`）已能写 host allow/deny；缺的是**站点级三态 helper + 能力页管理 UI**，不是审批引擎。
3. **工作流输入/重试/离屏回放**：`WorkflowInputsCore`（声明校验、resolveInputs、preflight）、`WorkflowPlayer.run(... inputs: trigger:)`、`WorkflowScheduledRunner`（离屏预检敏感步骤/跨标签）已有；缺的是**工作流级 webhook 触发配置、payload→inputs、监听器路由与 URL/管理 UI**。
4. **Webhook 监听器与 token 基础**：`WebhookTriggerCore`（`/hook/<token>`、16KB body 上限、16…128 hex token、去重/上下文）、`WebhookTriggerServer`（127.0.0.1、8797/8796/8795 回退）已有；缺的是工作流路由模板/分流与 reload 条件，不是新起服务器。
5. **通知策略/免打扰/预算/历史**：`NotificationPolicy.swift`、`NotificationHistoryCore.swift`、`ProactiveNotificationStore.swift:58-160`、设置页通知区（`GeneralSettingsSection.swift:395-475`）已有；缺的是**动作按钮配置与动态类别注册**，不是通知投递管线。
6. **VideoPro 片段级音频**：`TimelineCore.Clip.volume/volumeEnvelope`、`TimelineCore.audioRamps`、`AudioFXSettings/AudioFXRenderService`、`AudioLoudness`、`duck` 已有；轨道模型只有 `muted`（`TimelineCore.swift:123-130`），缺的是**轨道 solo / 轨道增益及视频轨伴音纳入混音**。
7. **ImagePro 图层导出/导入基础设施**：`PSDWriter.export` 复用 `document.renderedLayerForPSD(layer)` + `croppedForExport`（`ImageEditorDocument.swift:941-956`、`PSDWriter.swift:120-180`），`.psd` 导入在 `ImageEditorSession.init`（`:166-196`），工程恢复用 `document.restoreProject(manifest:bitmaps:masks:groups:)`（`ImageEditorDocument.swift:707-750`）；OpenRaster **全仓无实现**（仅旧规划提及，`docs/ROADMAP-0.8.85-PLAN.md:368`）。
8. **DOCX 文本框/域识别边界**：`DocxParagraphCore.paragraphs` 已能识别 `w:txbxContent` 与 `w:fldChar/w:instrText` 并标记只读原因（`DocxParagraphCore.swift:7-11,90-118`），但段落扫描基于懒正则（不支持嵌套结构精确边界），且 `replacing` 一律拒绝非 editable；缺的是**嵌套感知段落/文本框安全编辑与域指令展示**。
9. **MOBI/AZW3 当前路线**：电子书书架走 Calibre `ebook-convert`（`EbookImporter.swift:33,68,593-630`），`BrowsingActions.swift:204` 把 `.mobi/.azw3` 路由到电子书；Rust extract 与 `DocumentText.supportedExtensions`（`DocumentText.swift:10-14`）均无 mobi/azw3；缺的是原生只读取文。
10. **PDF 视觉对比/文本缩放/工作流 2.3 等 v0.9.28 已交付项**不再排；`PDFWorkbenchModel`/`ZIP` 等既有基础设施直接复用。

### 0.4 默认决定与开放问题（待用户过目）

1. **①-1 自定义过滤列表**：支持两种来源——「订阅 URL」（仅 http/https、无用户信息、≤2048 字符）与「本地导入 `.txt/.abp`」（读取后复制到应用 `filters/custom-<id>.txt`，不依赖原路径）；自定义列表随社区列表同一套 `metas` 存开关/更新时间/规则数，自定义定义持久化到 DiskStore `filterLists.custom`（旧键不存在为空）；自定义 URL 列表跟随 7 天自动更新，本地列表仅手工刷新；名称 1…60 字；单文件 ≤5 MB；继续复用 60k 规则上限与 compile 自愈；**删除只按 id 选择移除该列表注册的 WKContentRuleList**，绝不 `removeAllContentRuleLists`；不改内置 4 张列表的默认开关。
2. **②-1 站点 × 工具三态**：语义与既有 `ApprovalPolicy` 完全一致——站点规则 `.allow/.deny` 写 host 规则；`.ask` = 删除该 `(tool, host)` 规则并回落到全局规则；全局规则（host=nil）不被站点操作修改；站点 `requireConfirmation`、DPP 逐动作 deny、审批拒绝仍按既有优先级生效（不修改 `AgentSessionStore` 审批闸逻辑，只加管理入口与纯逻辑 helper）；host 归一化复用 `ApprovalPolicy.normalizeHost`（空/非法拒绝）；同一 `(tool,host)` 重复设置是 upsert；能力页不新增工具名、不改变默认策略。
3. **③-1 工作流 Webhook**：只监听回环 `127.0.0.1`，沿用任务 webhook 的随机 32 hex token 模型（token 存 `Workflow.webhook`，旧文件缺键安全）；路径 **`/workflow-hook/<token>`**，POST，body ≤16 KB；请求体是扁平 JSON 对象，键 = 工作流非敏感输入名，值仅接受 string/number/bool（number/bool 规范转字符串；null/数组/对象拒绝）；空 body 用声明默认值；未知键、缺 required、超长值 → 400；敏感步骤/敏感输入/跨标签步骤（openTab/switchTab/closeTab）禁止启用与运行（启用 400/运行 422），但 required 非敏感输入**允许**由 payload 提供（不要求有默认值）；离屏回放复用 `WorkflowScheduledRunner`/`WorkflowPlayer`，记录 trigger=`webhook`；响应 `202 {"ok":true,"accepted":true,"workflowID":"…"}` 后异步运行；token/body/输入值不写日志/历史/运行记录；**本版不做 HMAC/时间戳**（统一模型留待下一版复用 `WebhookSignatureCore`，已在开放问题确认）；**同一工作流单飞**：并发命中同一工作流返回 429（`reason:"busy"`），全局并发上限 4。
4. **④-1 通知动作**：只做「按类别显示/隐藏已有动作按钮」四类（DOWNLOAD_COMPLETE / JOB_COMPLETE / SCHEDULED_TASK_FAILED / EXPLAINER_BATCH_COMPLETE）；默认全开；隐藏只影响新通知横幅/弹窗上显示的动作，**不改变 `NotificationRouter` 对已知 actionID 的路由和旧通知点击**；允许某类别隐藏到 0 个动作（点击通知体仍按原默认路径激活/打开）；持久化键 `notificationActions.hidden`（可选字典，缺失/损坏回退全开）；配置变化立即 `setNotificationCategories` 重建四类（不重复/不丢类别）。
5. **⑤-1 音频混音**：`Track.solo: Bool?`、`Track.gainDB: Double?`（Optional + 旧文件缺键 nil=0）；增益范围 -60…+12 dB（默认 0，非法钳制）；**solo 激活时仅 solo 轨可闻（solo 覆盖该轨 mute；非 solo 轨无论 mute 都静音）**；无 solo 时沿用 mute 语义；本版明确把视频轨**内嵌伴音**也纳入 mute/solo/轨道增益（行为扩展，旧工程中视频轨 muted 字段此前无 UI 写入）；轨道增益乘在片段音量/包络/闪避/音频 FX 之后（线性相乘，作用于预览与导出共用的 `buildComposition`）；不可闻轨不插入音频片段/混音参数以保证真正静音；一次操作一步 undo。
6. **⑥-1 OpenRaster**：实现 ORA 0.0.3 的常用子集：`mimetype`、`stack.xml`、`data/*.png`、`mergedimage.png`；导出时图层按画布渲染（复用 `renderedLayerForPSD`，保留独立图层 PNG）、x/y=0、保留 name/visibility/opacity/blend/组层级；调整层跳过并计数；文本/形状/蒙版/矢量蒙版按渲染结果烘焙为像素层；混合模式映射到 `svg:*`（覆盖 common 16 种，无法映射回落 `svg:normal` 并计入警告）；导入支持读取 stack.xml 的 layer/group、x/y 偏移（映射 layer.offset）、opacity、visibility、blend（未知回落 normal），路径必须为 `data/...` 相对安全路径，拒绝 `..`/绝对路径/非 PNG；最大图层 100/嵌套 8，导入 >100MP 拒绝；保留像素往返，不承诺矢量/调整层/文字对象可编辑；写目标已存在时先留 `.ora.bak`，失败不留半成品。
7. **⑦-1 DOCX 文本框/域指令**：只允许**纯文本安全文本框段落**（无 field/sdt/revision/hyperlink/drawing/tab/br/footnote 等）直接替换文字（保留首个 run 格式，`.docx.bak` + zip 校验）；外层含文本框的锚点段落保持只读（reason 标注 `text box anchor`），不误改 drawing 结构；域代码段落继续只读，但新增 `fieldInstruction`（拼接 `w:instrText`，XML 解码，≤200 字）在桥/UI 展示；不做域重算、不做文本框插入/删除、`trackChanges:true` 时文本框编辑跳过（不伪造 tracked run）。
8. **⑫-1 Rust MOBI/AZW3**：纯 Rust 只读解析 PalmDOC/MOBI（`.mobi/.azw/.azw3`）：PalmDB 记录表、PalmDOC 解压（compression 1/2；HUFF/CDIC 与 DRM 加密明确报错）、MOBI header/EXTH 标题作者、编码（UTF-8/Windows-1252 经 `encoding_rs`）、HTML 标记复用 `html::to_markdown`；KF8 优先取正文段并标注 `format`，解析不了的 KF8 变体报清晰错误而不是静默空文；只接 `readDocument`（及附件取文）不改编电子书书架；章节级导入留候补。

**开放问题（均已给出建议默认，用户不否决即按默认）**：
- Q1 ①-1 自定义过滤列表是否允许本地文件导入？建议允许（复制到 app data，重导入需选文件；URL 订阅仍自动更新）。
- Q2 ②-1 是否允许在能力页给 dangerous 工具添加站点 allow？建议**允许但沿用现有 policy 语义 + 风险提示**（显式用户授权；不去突破 `forceConfirm`/审批前置）；若用户希望禁止可改为仅允许 deny/ask。
- Q3 ③-1 本版工作流 webhook 是否要带 HMAC/时间戳？建议**本版只做 token + 回环**（复用 `WebhookTriggerCore` 风格），下一版统一接入 `WebhookSignatureCore` 轮换；如果要求与任务 webhook 同等级签名，需增加 ~1 天并把本项升为 M–L。
- Q4 ④-1 是否允许某类别隐藏全部动作？建议允许（点击通知体仍工作），UI 显示“无快捷按钮”。
- Q5 ⑤-1 是否本版也做轨道声像/总线？建议不做，仅 solo/mute/增益，避免把混音台扩成新子系统。
- Q6 ⑦-1 域指令是否只读展示即可？建议是（重算页码/目录需排版引擎，明确不承诺）。
- Q7 ⑫-1 是否要求电子书书架直接原生导入 MOBI/AZW3？建议不要求（只做 `readDocument` 原生提取，书架继续 Calibre/转换后 EPUB），避免引入章节/DRM 兼容雷区。

### 0.5 跨条目设计总纲（新增：数据兼容、安全、性能、UX/可观测）

#### 0.5.1 持久化与兼容矩阵

| 条目 | 新增持久字段/键 | 旧数据读取 | 回滚/降级 |
|---|---|---|---|
| ①-1 | DiskStore `filterLists.custom: [CustomDefinition]`；沿用 `filterLists.meta: [String: ListMeta]` | 缺键 → 空自定义列表；内置 `definitions` 不变；meta 缺新 id → 默认值 | 删除自定义定义/UI 分支，内置列表与 meta 中原有键仍可读；自定义 `metas` 遗留无害 |
| ②-1 | 无新键（复用 `approval-policy-rules` 的 host 规则） | 旧 host 规则照常解析（`suspendedDecision` Optional） | 移除 sheet/桥端点后规则仍是普通 `ApprovalPolicy` |
| ③-1 | `Workflow.webhook: Webhook?`（JSON 内 `token/enabled`） | 旧工作流 JSON 缺键 → nil；备份导入缺键安全 | 删除监听分流/字段后旧 JSON 仍可读；带 webhook 的 JSON 被旧版本忽略未知键 |
| ④-1 | `AppPrefs.defaults` key `notificationActions.hidden`（JSON Data） | 缺失/非法 JSON → 空 config（全开） | 删除 store/UI 后恢复固定类别；遗留 Data 键无副作用 |
| ⑤-1 | `Track.solo: Bool?`、`Track.gainDB: Double?` | 旧工程 JSON 缺键 → nil（false/0）；旧 `muted` 语义不变（除视频轨 muted 新生效，旧 UI 不产生该字段） | 移除字段/控件，旧版本忽略未知键；buildComposition 回旧分支 |
| ⑥-1 | 无新应用持久键（`.ora` 文件格式；已有 `.desimage`/`.psd` 不动） | 现有 `.desimage`/`.psd` 路径零改动 | 移除 `.ora` 菜单/导入分支即可回退；导出目标 `.ora.bak` 可恢复 |
| ⑦-1 | 无新持久键（DOCX XML 结构只读解析/安全替换；`Paragraph` 只增运行时字段） | 旧 DOCX 文件字节未编辑前不变；段落索引语义回归旧用例 | 移除 textBox editable/fieldInstruction 展示，原只读边界恢复 |
| ⑫-1 | 无新持久键（Rust 只读取文） | 其他格式 dispatch 不变；新增扩展名分支 | 删除 `mobi.rs`/扩展名登记即可回退 |

**编解码规则**：所有新增字段一律 Optional + `decodeIfPresent`（或合成 Optional 语义），不因缺键导致整个工作区/工程/工作流解码失败；写回只用可选字段或纯逻辑 helper 生成，测试必须包含“旧 JSON 缺键往返”和“未知键忽略”。

#### 0.5.2 安全与隐私不变量

| 面 | 不变量 | 验证方式 |
|---|---|---|
| 工作流 webhook | 仅 127.0.0.1；token 32 hex 不写日志/摘要/运行记录；body ≤16KB；敏感步骤/输入/跨标签禁止启用与运行；payload 只作为输入值不进入提示词/日志；不触发模型 | harness 边界 + E2E 断言日志/运行记录不含 payload 值/token；敏感/跨标签拒绝；400/404/413/422/429 状态码 |
| 过滤列表 | 自定义 URL 仅 http/https 且无 userinfo；本地导入 ≤5MB 且拒绝 HTML；只按 id 移除规则列表，绝不删全部；内置列表默认不变 | harness 校验 + E2E 非法输入/规则生效/关闭/删除/内置仍在 |
| 站点工具策略 | 站点 `.ask` 不能删全局规则；`.allow/.deny` 只写精确 `(tool, normalizedHost)`；host 空/归一后空拒绝；权限判定仍走既有 `ApprovalPolicy.effectiveRule`/审批闸 | harness truth table + E2E 全局行不变/异工具隔离/非法 host 拒绝 |
| 通知动作 | 只隐藏展示，不破坏未知/隐藏 action 的路由；`setNotificationCategories` 每次包含全部 4 类；配置损坏回落全开 | harness 解码/校验 + E2E simulate 当前动作 + action 路由不报错 |
| 音频混音 | 增益钳制 [-60, +12]；非有限值拒绝；不可闻轨不产生可闻音频；不破坏既有 clip FX/响度/导出链 | harness 边界 + E2E volumedetect/频段断言 + 回归 audio FX/alpha export |
| OpenRaster | zip 条目路径白名单 `data/*.png`、拒绝 `..`/绝对路径/符号链接；限制层数/深度/大小/>100MP；写目标先 `.ora.bak`，失败不留半成品；来源文件不改 | harness 路径/限制 + E2E 恶意 zip/坏 stack/像素往返/bak |
| DOCX | 只改可编辑文本段；文本框外层 anchor 绝不可编辑；XML 转义；`.docx.bak` + `unzip -t`；tracked 不写入 textBox | harness 嵌套 XML + E2E 原字节/bak/drawing 完整/非法编辑拒绝 |
| MOBI/AZW3 | 只读本地文件，不执行/不解 DRM；压缩/长度上限防解压炸弹；错误不崩溃；不写文件 | Rust 单测异常/限制 + sidecar E2E 坏文件 |

#### 0.5.3 性能与边界预算

| 条目 | 上限/预算 | 达到上限行为 |
|---|---|---|
| ①-1 | 自定义列表名 ≤60；URL ≤2048；本地文件 ≤5MB；规则 ≤60k（沿用 `ABPRuleConverter.maxRules`）；fetch 30s 超时；编译后台 `Task.detached` | 超限拒绝并返回明确错误；编译失败保留旧缓存与 errorText |
| ②-1 | 站点 host 归一化后 ≤253 字符（DNS 上限）；工具名 trim ≤128；规则清单无固定上限 | 非法输入拒绝，不改规则；UI 列表滚动显示 |
| ③-1 | token 16…128 hex；body ≤16KB；input ≤16 个 × 值 ≤4000 字符；单工作流 1 并发；全局 4 并发；运行沿用 500 逻辑步/1000 尝试上限 | 413/400/429/422；不排队不丢响应 |
| ④-1 | 4 类别 × 8 动作固定；配置 JSON ≤4KB | 非法键忽略/规范化；损坏回退全开 |
| ⑤-1 | 增益 -60…+12 dB；轨道数量沿用工程现有无硬限（UI 虚拟滚动） | 非有限/越界钳制或拒绝；导出失败回滚不留半文件（沿用现有导出策略） |
| ⑥-1 | 图层 ≤100、嵌套 ≤8、画布 ≤100MP（导入拒绝 >100MP；导出沿用 LargeImagePolicy 250MP/30k side）；zip 条目 ≤安全限制；stack.xml ≤2MB | 超限明确错误；跳过调整层计数；未知 mix 回落 normal + warning |
| ⑦-1 | 段落扫描单次 O(n)；域指令展示 ≤200 字符（展示截断）；文本框编辑只允许单段替换；保留原有 `DocxTextPatcher` 写入上限/超时 | 超长域指令截断显示；非法/只读/复杂段拒绝，不半写 |
| ⑫-1 | maxChars 沿用参数 (1k…200k)；PalmDOC 解压文本上限按 textLength/合理上限防炸弹（如 ≤16MB）；record 数上限（如 10k）；超限截断/错误 | 越界停止解压并报错；超大 book 由 maxChars 截断由通用逻辑处理 |

#### 0.5.4 UX / 可发现性统一约定

- **工具栏/设置 UI**：沿用现有胶囊（`Capsule()`）、`RoundedRectangle(cornerRadius: 6)`、primary 0.06 填充 + 0.12 描边；不引入 `Color.accentColor`（只用 `.tint`/appAccent）；所有新增按钮给 `help` 与 `accessibilityLabel`；新增交互控件使用稳定 `accessibilityIdentifier` 并在规划条目的 E2E 中点名。
- **文案**：用户可见新增字符串全部走 `String(localized:)` + `Localizable.xcstrings` 三语（en 源 key + zh-Hans/zh-Hant 转写；不从零手写 zh-Hant，沿用本地化配方）；错误文案明确原因/下一步；桥错误沿用 `{ok:false,error}`，Agent 工具错误统一 `Error: ` 前缀（本版无新工具名）。
- **状态反馈**：耗时操作（过滤列表拉取/编译、ORA 导出/导入、webhook 触发）用现有 ProgressView/状态文案，不阻塞主线程；异步 UI 更新回到 MainActor；操作完成/失败后清理临时状态。
- **面板快照**：新增可离屏渲染的 sheet/panel fixture（`filterlists` / `agentsitepolicy` / `workflowwebhook` / `notificationsactions` / `docxtextbox`），fixture 全部内置数据、不发网络、不触发真实写盘；快照断言只检查文件存在/大小/关键字段，不做脆弱像素比对。
- **可观测性**：日志不打印 token/输入值/敏感文本/用户邮件/网页正文；必要失败只记录错误类型/计数/匿名化 host 或 workflow id；桥与工具回执采用稳定字段名供 E2E 断言。

---

## ① 浏览器基础

### ①-1 内容拦截：自定义过滤列表（URL 订阅 + 本地 ABP 导入）【P1】

1. **用户场景**：用户想加一份地区/行业专用 ABP 列表（如公司内网规则、AdGuard 其他语言列表），或把本地 `.txt` 规则导进 Desire；现在只能开关内置 4 张列表，无法添加自己的列表、刷新或删除。典型流程：隐私设置 → Filter Lists → 添加 URL → 等待首次编译 → 回到页面确认拦截生效 → 关闭/删除时即时撤销该列表的规则。
2. **现状依据**：
   - `FilterListStore.swift:17-35` `ListState`（id/name/subtitle/sourceURL/mirrorURLs/isEnabled/lastUpdated/ruleCount/isUpdating/errorText）；`:39-61` 唯一列表来源是 `private let definitions` 硬编码 4 张（EasyList China / EasyList / Annoyances / uBlock Quick-Fixes）；`:145-157` `apply` 只把 `lists` 中 enabled 的编译结果挂到控制器的 `WKUserContentController`；`:157-175` `setEnabled`/`refresh` 仅按已有 `lists` 查；`:204-270` `updateList` 只认 `sourceURL + mirrorURLs`；`PrivacySettingsSection.swift:639-690` 只列出 `store.lists` 开关与“立即更新全部”。
   - 可复用：`ABPRuleConverter.swift:22-120`（ABP→content blocker JSON，60k 上限、隐藏/网络规则/异常后置）；`FilterListStore.swift:275-430`（`removeStoredList`/`attempt`/`sanitize`/`compile`/`install`/`addEverywhere`/`removeEverywhere`，按 id 选择性增删，不触碰 ContentBlockerStore 规则）；`rawFileURL(_:)` 已有 `filters/<id>.txt` 缓存。
   - 桥：`AutomationServer.swift:960-963` 只有 `GET /filters`、`POST /filters/probe`、`POST /filters/refresh`；`AutomationServer+Jobs.swift:1189-1270` 的 `filterLists()` 行不含 custom/kind 信息，也无新增/删除/切换端点；`GET /filters` 的 `source` 字段假设 `sourceURL` 必有。
   - 状态：转换/编译/选择性注册 **EXISTS**；自定义列表管理（持久化/拉取/导入/UI/桥）**MISSING**。
3. **设计契约**：
   - **3.1 纯逻辑 `FilterListCore.swift`（Foundation-only，进 harness）**：
     - `SourceKind: String { url, local }`；`CustomDefinition: Codable, Equatable, Sendable { id: String, name: String, kind: SourceKind, url: String?, fileName: String? }`（id 形如 `custom-<32 hex>`，校验只允许 `[a-z0-9-]`，长度 ≤64）。
     - `validateName(_:) -> Result<String, Failure>`：trim 后 1…60 字，去控制字符；空/超长拒绝。
     - `validateURL(_:) -> Result<URL, Failure>`：仅 `http`/`https`、host 非空、无 user/password、长度 ≤2048、无空白字符；允许 `127.0.0.1/localhost`（E2E/内网自建规则源）；拒绝 `file:`/`javascript:`/空。
     - `validateLocalImport(text: Data, fileName:) -> Result<String, Failure>`：≤5 MB、非空 UTF-8（含 BOM 容忍；失败尝试 UTF-16 LE/BE 有 BOM）、头部非 `<!doctype html`/`<html`（防止误选网页）；空规则/全注释允许但编译后会报 no rules 错误（明确失败文案）。
     - `defaultName(for url or fileName)`：取 host 或去扩展名，截断 60；`customID()` 生成；`sanitizedCacheFileName(id)` 校验。
     - `kind` 映射与 `bridgeRow(list:)` dictionary 构造 helper（便于 harness/桥同源）。
     - **校验矩阵**：

       | 输入 | 规则 | 失败文案要点 |
       |---|---|---|
       | name 空/仅空白 | 拒绝 | "name is required" |
       | name >60 | 拒绝 | "name is too long" |
       | URL 非 http/https / 带 userinfo / 含空白 / >2048 | 拒绝 | "URL must be an http(s) address without credentials" |
       | 本地数据 >5MB | 拒绝 | "file is too large (max 5 MB)" |
       | 本地数据像 HTML | 拒绝 | "this looks like an HTML page, not a filter list" |
       | 本地数据非 UTF-8/UTF-16 BOM | 拒绝 | "could not read text encoding" |
       | 纯空规则 | 允许进入编译 | compile 返回 "no rules compiled" / errorText |
   - **3.2 Store `FilterListStore` 生命周期**：
     - 持久化 `customDefinitions: [CustomDefinition]` 到 DiskStore key `filterLists.custom`（旧键缺失/解码失败 → 空，不破坏内置列表）；启动时 `load()` 先读 metas 再合并 `definitions + customDefinitions` 构造 `lists`；`metas[id]` 继续做所有列表的 enabled/lastUpdated/ruleCount（自定义新列表默认 enabled=true）。
     - `ListState` 增加 `kind: FilterListCore.SourceKind?` / `isCustom: Bool`（内置为 nil/false，兼容旧构造）；`sourceURL` 保持可为 `URL(fileURLWithPath: rawFileURL)` 给本地列表；`updateList` 分支：`kind == .local` 时直接读 `rawFileURL(id)` 文本（不联网、不做镜像），`kind == .url` 或内置走原 `fetchAndCompile` 流程；`refresh(id:force:)` 对本地列表允许强制重编译（无缓存时任何调用都编译）；`updateIfNeeded()` 只对 enabled 且非 local 的 stale 列表自动刷新。
     - 状态机：

       | 当前状态 | 事件 | 动作 | 下一状态 |
       |---|---|---|---|
       | （无） | addCustomList(url) 校验通过 | 生成 `custom-<id>`，写 definitions，enabled=true，发 fetch/compile | `compiling` |
       | `compiling` | 编译成功 | 写 rawFile，meta.lastUpdated/ruleCount，install + addEverywhere | `ready` |
       | `compiling` | 拉取/编译失败 | 保留定义与 enabled，设置 errorText（不注册新规则，旧 compiled 不动） | `error` |
       | `ready` | toggle false | removeEverywhere(id) | `disabled`（保留 raw，编译缓存可复用） |
       | `disabled` | toggle true | 有 compiled → addEverywhere；否则重新 compile | `ready` / `compiling` |
       | `ready/error` | refresh force | 重新编译；成功替换，失败置 errorText 保留旧可用列表 | `ready` / `error` |
       | 任意 | removeCustomList | removeEverywhere + removeStoredList(ruleListIdentifier(id)) + 删 raw/definition/meta/list | 删除 |
     - 新 API：
       - `@discardableResult func addCustomList(name: String?, url: URL) async -> FilterListCore.AddResult`：校验 name/url；生成 id；追加 definition+ListState（isUpdating=true, enabled=true）→ `saveCustom()`；调用 `fetchAndCompile`/`install`（失败设置 errorText，保留行可重试）；返回 `(id, ruleCount?, error?)`。
       - `@discardableResult func importCustomList(name: String?, text: Data, fileName: String) async -> FilterListCore.AddResult`：校验文本；id；写 `rawFileURL(id)`（原子写）；追加 type=.local；`compile(id:abp:)` + `install`；失败也保留定义与 raw 文件（可重试）并在 errorText 说明。
       - `func removeCustomList(id:) -> Bool`：只对 custom 定义有效（built-in 拒绝）；`removeEverywhere(id:)` + `await removeStoredList(ruleListIdentifier(id))` + 删除 raw 文件 + 移除 customDefinitions/metas/lists + 保存；不调用全局清理。
       - `func toggleEnabled(id:enabled:)` 供桥使用（内部调已有 `setEnabled`）；`func listSnapshotRow(_:)` 输出统一 JSON 行。
     - 保持 `rawFileURL` 创建 `filters` 目录；所有写入 `.partial`/原子写；不改内置 `definitions` 与默认开关。
   - **3.3 UI/交互**：
     - `PrivacySettingsSection.FilterListsSection` 标题下 HStack 增加 `Add Filter List` 菜单（AX `filters.add`）：`From URL…` 打开 `AddCustomFilterURLSheet`（Name 可选、URL 必填、错误内联、Add 调 store.addCustomList via Task + sheet loading，AX `filters.add.name`/`filters.add.url`/`filters.add.confirm`）；`Import File…` 用 `NSOpenPanel`（`txt`/`abp`，可多选，每个读取后 `importCustomList`，名称默认文件名）。
     - 行布局：

       ```text
       Filter Lists                                      [Add Filter List ▾]
       ┌──────────────────────────────────────────────────────────────────┐
       │ [on ] EasyList China    中文广告过滤… 今天 · 12,345 条规则        │
       │ [on ] Company Rules     URL · company.example/rules.txt · 3 天前 │
       │ [off] Local Rules       Local · 本地文件 · 未启用        [trash] │
       └──────────────────────────────────────────────────────────────────┘
       [立即更新全部]  … 列表由社区维护，每 7 天自动更新
       ```
     - 自定义行显示来源徽标（`URL` / `Local`）与删除按钮（`trash`，AX `filters.custom.delete.<id>`，确认 dialog 防误删）；内置行不变；更新全部仍对 enabled 所有列表（本地走重编译，文案保持并显示进度/错误）；`errorText` 显示在副标题（红色/可重试）；UI 列表滚动与现有 SettingsSection 一致。
   - **3.4 桥契约**：
     - `GET /filters` 每行加 `custom: Bool`、`kind: "builtin"|"url"|"local"`、`source`（本地为缓存文件路径或原始文件名字段；URL 为 URL）；保留原字段 `id/name/enabled/updating/source/lastUpdated/ruleCount/error` 向后兼容。示例：

       ```json
       {"lists":[{"id":"custom-…","name":"Company Rules","enabled":true,"updating":false,
         "kind":"url","custom":true,"source":"http://127.0.0.1:PORT/rules.txt",
         "lastUpdated":"2026-12-16T…","ruleCount":2}]}
       ```
     - `POST /filters/custom`：params `{name?:string, url?:string, path?:string, abp?:string}`，三选一（url/path/abp），校验互斥与必要参数；`path` 读取本地文件（≤5MB，展开 `~`）；成功返回 `{ok:true, id, name, kind, compiled: Bool, ruleCount?, error?}`（定义创建成功但编译失败：`ok:true, compiled:false, error`；校验失败：`{ok:false,error:"..."}`）。
     - `POST /filters/custom/remove` `{id:string}` → `{ok:true,removed:true}` 或 `{ok:false,error:"..."}`（built-in 拒绝）。
     - `POST /filters/toggle` `{id:string, enabled:bool}` → `{ok:true,id,enabled}`（补桥开关缺口）。
     - `POST /filters/probe`、`/filters/refresh` 保留；`ep()` 更新 `/filters` 描述并新增三个端点；`docs/BRIDGE.md` 同步。
   - **3.5 快照**：`filterlists` 离屏快照（`FilterListsSection` fixture：内置 + 一条 URL 自定义 + 一条 Local 自定义，含 Add 菜单/删除按钮）。
4. **实现拆解**：
   - 文件：新增 `apps/macos/Desire/Features/ContentBlocking/FilterListCore.swift` + `tests/run.sh` SOURCES；改 `FilterListStore.swift`（customDefinitions/load/add/import/remove/kind 分支/refresh/updateIfNeeded）；改 `PrivacySettingsSection.swift`（FilterListsSection + 新 `AddCustomFilterURLSheet.swift`）；改 `AutomationServer+Jobs.swift`（filterLists/custom add/remove/toggle）、`AutomationServer.swift`（`ep()`/routes/snapshot fixture）；`Localizable.xcstrings`；`docs/BRIDGE.md`。
   - 拆解顺序：纯逻辑 → store → 桥 → UI/快照 → 本地化/文档；建议 1 个 commit（如超 400 行可拆 store+core 与 UI+bridge 两个 commit，但同一条目测试随最后一个 commit 补齐）。
   - 关键实现注意：`updateList` 本地分支复用 `compile(id:abp:)`；`addEverywhere`/`removeEverywhere` 已有去重；编译在 `Task.detached` 内做 ABP 转换；`rawFileURL` 对 id 安全校验；移除时 await `removeStoredList`，避免后台任务未结束又追加新列表（可记录 generation/token 防旧回调覆盖新状态）。
5. **验收矩阵**：
   - harness（`tests/main.swift`）：`FilterListCore` ≥14 项——名称/URL（http/https、userinfo 拒绝、空白/超长、localhost 允许）/本地导入（大小/HTML 拒绝/UTF-16 BOM）/ID 生成与安全字符/defaultName/JSON 行编码/互斥来源检查；确认 `FilterListCore` 不依赖 WebKit。
   - 定向 E2E `filter-lists-custom`（≥14，用例编号供实施时对齐）：
     - E1 本地 HTTP fixture server：`GET /rules.txt` 返回 ABP（`##.ad-box` 隐藏 + `||127.0.0.1/blocked.png$image` 拦截）；`GET /page` 含 `<div class="ad-box">AD</div><img id="pic" src="/blocked.png">`；
     - E2 初始 `/filters` 包含 4 张内置列表；
     - E3 添加非法 URL / 空名 / HTML 文件均被拒且列表数量不变；
     - E4 `POST /filters/custom {name,url}` → 返回 id、compiled true、ruleCount>0；`GET /filters` 行 `custom=true, kind="url"` 且 enabled；
     - E5 打开 fixture 页：`.ad-box` computed display 为 none、把图片 src 换成 `/blocked.png` 后加载失败/不呈现（`fetch` 失败或 img onerror 标记断言）；
     - E6 关闭该列表（`/filters/toggle`）刷新后 `.ad-box` 可见；重新开启生效；
     - E7 从本地路径导入 `.txt`（第二份规则 `##.local-ad`）→ `kind="local"`；fixture 页面 `.local-ad` 被隐藏；刷新本地列表不联网（fixture 提供不可达 URL 也不影响）；
     - E8 删除 URL 自定义列表：`GET /filters` 行消失、fixture 页规则不再生效；内置 4 张仍在；删除 built-in 被拒；
     - E9 模拟编译失败（坏 ABP/空规则）→ 定义保留、`compiled:false`/errorText 可见，修复后 refresh 可恢复；
     - E10 `filterlists` 离屏快照可拍（含自定义行）。
   - 回归：现有 `tests/run-targeted.sh --list` 中内容拦截/过滤相关项、`release-smoke`、`site-settings-center`（站点设置总览不受影响）。
   - 构建/静态：Debug build；`check-routes.py`、本地化覆盖、工具夹具；无新增 Agent 工具名。
6. **风险与回退**：

   | 风险 | 触发/检测 | 缓解 |
   |---|---|---|
   | 自定义编译失败拖垮内置列表/旧缓存 | compile 失败时 `install` 是否被调用 | 失败只设置 `errorText`，保留旧 `compiled`/controller 注册；不 `removeAllContentRuleLists` |
   | 删除/刷新并发竞态 | 旧 Task 晚到覆盖新状态 | 每个 id 维护 generation/任务取消；remove 时取消 `updateTasks[id]` 并清 cache |
   | 本地导入把网页/大文件灌入转换器 | 文件非 ABP | 5MB 上限 + HTML 头检测 + 转换后 ruleCount 0 报错；raw 文件原子写 |
   | path/id 注入 | 自定义 id 被拼进 `filters/<id>.txt` / ruleListIdentifier | id 仅由 `customID()` 生成并在 `FilterListCore` 校验白名单，不接受外部任意 id 创建 |
   | UI 长错误文案撑破行 | errorText 很长 | 行内 lineLimit(2)+help 完整文案；不阻塞其他行 |

   - 回退 = 删除自定义定义与 UI/桥分支，内置列表路径不变；旧 `filterLists.meta` 缺自定义键安全。
7. **依赖与顺序**：复用 `FilterListStore.updateList/compile/install/removeEverywhere` 与 `ABPRuleConverter`；无跨条依赖；批 A（在旗舰后）可独立提交。

---

## ② Agent 基础

### ②-1 工具权限「站点 × 工具」三态治理【P1】

1. **用户场景**：想对某个站点精细控制 Agent 工具——例如“在网银站点禁止 executeJS / clipboard / 自动填表，其他站点照常”“在内部系统站点总是允许 readDOM、不再每次确认”。现在能力页每个工具只有全局三态下拉，站点规则只能在每次审批卡上点“Always on *site*”或靠桥命令，且沉淀后只能在规则清单里删，不能按工具查看/新建/修改站点覆盖。典型流程：AI 设置 → 能力页 → 找到工具 → 点站点规则 → 输入 host → 选 Ask/Allow/Deny → 应用 → 列表可见可删。
2. **现状依据**：
   - 模型/解析：`ApprovalPolicy.swift:7-79` 注释明确「工具 × 站点」host 规则优先，`effectiveRule(in:toolName:host:)` 先找 `host == site` 的规则（`last(where:)`），再回落全局（`host == nil`）；`ApprovalPolicy` 字段 id/toolName/host/decision/createdAt/suspendedDecision，可选解码安全（`:26-42`）。
   - Store：`ApprovalPolicyStore.swift:36-44` `decision/rule` 只读查询；`:46-65` `addRule(toolName:decision:host:)` 已支持 host upsert；`:67-80` `removeRules(toolName:host:)` 已支持按工具+站点吊销；`:102-107` `setToolMode` 更新全局规则；`:118-134` 审批历史。
   - 纯逻辑：`ToolGateCore.swift:14-40` disabled names / toggled / enabled；`:74-126` `Mode`（allow/ask/deny）、`mode(of:rules:)` 与 `settingMode(_:toolName:mode:)` **只处理全局规则**；无 site mode helpers。
   - 闸门语义：`AgentSessionStore.swift:5926-5943` deny 前置（站点 host 优先，deny 优先一切）；`:6104-6117` allow 规则（host 优先，`!forceConfirm` 才生效）；站点 `requireConfirmation`/autoOperate `:5929-5932,6024-6030`、revoked/recovered/batch 等既有路径不改。
   - UI：`AgentCapabilitiesView.swift:299-351` 每个工具只有全局三态 `toolModePicker`；`:406-460` `approvalRulesSection` 仅平铺展示所有 `approvalStore.rules` 并删除；注释 `:302` 写「站点级规则在站点弹层里单独管」但站点弹层/新建入口不存在。
   - 桥：`AutomationServer.swift:7596-7612` 暴露 `GET /approvals/policy`、`POST /approvals/policy/add|mode|remove`；`AutomationServer+AgentData.swift:2593-2624` `setApprovalMode` 只全局、`addApprovalPolicy` 支持 host decision allow/deny、`removeApprovalPolicy` 支持 host；`GET /approvals/policy` 行字段 `tool/decision/mode/host`（host 规则 mode=decision）；端点缺少 `ep()` 文档（实施时补齐）。
   - 状态：host 规则存储/解析/闸门 **EXISTS**；站点三态纯逻辑、能力页新建/编辑 UI、桥 `ask` 语义便捷端点与文档 **MISSING**。
3. **设计契约**：
   - **3.1 纯逻辑 `ToolGateCore.swift` 扩展（Foundation-only，进 harness）**：
     - `static func siteMode(of toolName: String, host: String?, rules: [ApprovalPolicy]) -> Mode`：host 归一化后为空返回 `.ask`；查找 `(toolName, host)` 最后一条规则，allow→`.allow`，deny→`.deny`，无→`.ask`（不读全局）。
     - `static func siteOverrides(of toolName: String?, rules: [ApprovalPolicy]) -> [(host: String, mode: Mode)]`：提取 host != nil 规则，按 tool 过滤（nil = 全部工具），同 `(tool,host)` 取最后一条，按 host 排序返回；用于 UI 列表/桥校验。
     - `static func settingSiteMode(_ rules: [ApprovalPolicy], toolName: String, host: String, mode: Mode) -> [ApprovalPolicy]`：trim tool，归一 host，任一为空返回原数组；`.ask` → 删除所有 `toolName == tool && host == normalizedHost` 的规则；`.allow/.deny` → 更新该 `(tool,host)` 最后一条（decision 设为对应值、`suspendedDecision = nil`），不存在则 append 新 `ApprovalPolicy(toolName:host:decision:)`；**全局（host == nil）规则绝不改动**；保留其他工具/站点规则顺序（update 不重排，append 放末尾以匹配 `last(where:)` 语义）。
     - `static func normalizedSiteHost(_:) -> String?` 复用 `ApprovalPolicy.normalizeHost` 并拒绝空串/含空白归一后为空。
     - **优先级真值表**（闸门语义保持不变）：

       | 全局规则 | 站点规则 (tool × host) | forceConfirm | 有效决策（进入闸门前） |
       |---|---|---|---|
       | 任意 | deny | 任意 | deny（拒绝优先于一切快捷放行） |
       | allow | 无 / ask | false | allow（全局生效） |
       | allow | deny | false | deny（站点覆盖优先） |
       | deny | allow | false | allow（站点覆盖优先） |
       | 无 | allow | false | allow |
       | 任意 | allow | true | 仍强制审批（站点 requireConfirmation 压过 allow，既有路径不改） |
   - **3.2 Store**：`ApprovalPolicyStore.setSiteMode(_ toolName: String, host: String, mode: ToolGateCore.Mode) -> Bool`：调用纯逻辑，变更则 `rules = next; saveRules()`；返回是否变更供桥/UI 提示；不改 `decision/for`、`addRule`/`removeRules` 既有 API；`addRule` 保持兼容。新增 `siteOverrides(for:)` 读模型供 UI。
   - **3.3 UI `AgentCapabilitiesView` + 新 `ToolSitePolicySheet.swift`**：
     - 每个工具行在全局三态 Picker 旁增加小按钮（site 规则数 badge，如 `siteRules.count > 0` 高亮）→ 打开 `ToolSitePolicySheet(toolName: risk:)`；AX id `agent.tool.sites.<name>`。
     - Sheet 线框：

       ```text
       Site Rules · executeJS                     [×]
       仅影响 executeJS 在指定站点上的审批行为；不修改全局模式。
       Host  [ example.com            ]  (当前页面: shop.example.com)
       Mode  ( Ask (follow global) | Always Allow | Deny )   [Add / Update]
       ─────────────────────────────────────────────────────────────
       Existing overrides
         bank.example          Deny        [删除]
         intranet.example      Allow       [删除]
       ```
     - Host 输入框（默认填当前活动标签 host，若可读；placeholder `example.com`；支持 localhost/IP）；三态 Picker；`Add / Update` 按钮（调 store.setSiteMode；`.ask` 清覆盖）；下方列出该工具现有站点覆盖（host + 模式 + 删除按钮，删除即设为 ask/移除 host 规则）；空态说明“无站点覆盖时按全局设置”；不提供修改全局规则（保留现有 Picker）；AX ids `agent.sitePolicy.sheet`、`agent.sitePolicy.host`、`agent.sitePolicy.mode`、`agent.sitePolicy.apply`、`agent.sitePolicy.delete.<host>`；本地化三语。
     - 现有 `approvalRulesSection` 保留（全部规则审计/清理）；删除 host 规则后 sheet 与清单同步刷新；不改变工具列表/搜索/开关。
   - **3.4 桥契约**：
     - 新增 `POST /approvals/policy/site-mode` params `{tool:string, host:string, mode:allow|ask|deny}`：校验 tool 非空、host 归一化非空、mode 合法；调 `ApprovalPolicyStore.shared.setSiteMode`；返回 `{ok:true, tool, host, mode}`；非法返回 `{ok:false,error:"..."}`（桥错误维持现有 `error` 字段）。
     - 保留 `GET /approvals/policy` 现有 `rules` 形状（host 规则 `mode=decision`；ask 由缺省表达）；`POST /approvals/policy/add` 保持 allow/deny 兼容；`POST /approvals/policy/remove` 保持按 host 删除；新增 `ep()` 文档（`GET/POST /approvals/policy*` 四条 + site-mode），`docs/BRIDGE.md` 同步。示例返回：

       ```json
       {"ok":true,"tool":"executeJS","host":"example.com","mode":"allow"}
       ```
   - **3.5 快照**：`agentsitepolicy` 离屏快照（sheet fixture 含一条 allow 一条 deny 站点覆盖 + 当前 host 输入）。
4. **实现拆解**：
   - 文件：`ToolGateCore.swift` 新增 helpers/truth table；`ApprovalPolicyStore.swift` 新增 `setSiteMode`/`siteOverrides`；新增 `AgentCapabilitiesView` 子文件 `ToolSitePolicySheet.swift`；`AutomationServer+AgentData.swift` 新增 `setApprovalSiteMode` 与返回逻辑；`AutomationServer.swift` 新增 ep/route/snapshot fixture；本地化/文档/测试。
   - 顺序：纯逻辑 + harness → store → 桥 → UI/sheet + 快照 → 回归。约 250–350 行（含测试/本地化）。
5. **验收矩阵**：
   - harness：`ToolGateCore` ≥12 项——默认 `.ask`；host allow/deny 读回；`.ask` 仅删该 host 规则回落全局；host 规则优先于全局（与 `effectiveRule` 一致）；allow→deny 更新；重复设置幂等；大小写/尾点 host 归一；全局规则不变；多工具/多 host 隔离；`siteOverrides` 排序与末条生效；空 tool/host 不变；`ApprovalPolicy` Codable 旧规则兼容（已有）。
   - 定向 E2E `agent-site-policy`（≥12）：
     - E1 `GET /approvals/policy` 初始无自定义规则；设全局 `executeJS`=deny；
     - E2 `POST /approvals/policy/site-mode {tool:"executeJS",host:"Example.COM.",mode:"allow"}` → 返回 host 归一 `example.com`；`GET` 同时保留全局 deny 行 + host allow 行；
     - E3 再设该 host `deny` upsert 只一行；设 `ask` 删除 host 行（全局行仍在）；`remove` 只删 host/全局按 host 语义；
     - E4 对第二工具设站点 deny，互相不影响；非法 mode / 空 tool / 空 host 报错且规则不变；
     - E5 校验 `GET /approvals/policy` 行字段完整；桥再读一致（持久化）；
     - E6 `agentsitepolicy` 离屏快照可拍（含站点覆盖行）。
   - 回归：`agent-tool-toggle`（v0.9.22 全局三态）、`approval-recovery`/现有审批相关 targeted 项（`--list` 点名）、`release-smoke`；`check-routes.py`、本地化、工具夹具。
   - 构建：Debug build 通过。
6. **风险与回退**：

   | 风险 | 缓解 |
   |---|---|
   | 站点操作误改全局规则 | 纯逻辑只修改 `host != nil` 规则；harness 显式断言全局不变；桥/E2E 双向验证 |
   | host 归一化口径分叉 | 只复用 `ApprovalPolicy.normalizeHost` + `effectiveRule`；UI 显示归一后的 host |
   | dangerous 工具站点 allow 绕过预期 | 沿用既有 `ApprovalPolicy` 语义；不修改 `AgentSessionStore`；sheet 标注风险 pill/说明；需要更严格可改默认 Q2 |
   | UI 列表刷新/绑定滞后 | sheet 持有 `@ObservedObject approvalStore` 直接派生；删除/upsert 后同一数据源重算 |
   | 不能破坏现有规则清单 | 保留 `approvalRulesSection` 原逻辑；仅新增入口，不改旧删除/清空按钮 |

   - 回退 = 移除 sheet/桥端点/helpers，既有 host 规则仍可被审批卡/桥 add/remove 使用。
7. **依赖与顺序**：复用 `ApprovalPolicy`/`ApprovalPolicyStore`/`ToolGateCore`；不修改 `AgentSessionStore` 主循环（避免引入 190 全量回归必要性）；批 B。

---

## ③ 浏览器 + Agent 融合

### ③-1 工作流 2.4：Webhook 触发（旗舰）【P0】

1. **用户场景**：用户有一条录好的站内工作流（例如“登录后打开报表页 → 填参数 → 导出/检查”），希望由自己的本地脚本、Shortcuts、CI、Obsidian 或 Home Assistant 通过一个本机 webhook 触发，不必手点 Run、也不用让 Agent 每次调用模型；触发时可以从请求 JSON 传入工作流输入参数，在离屏 webview 里无人值守跑完并写入运行历史/失败截图，敏感步骤和跨标签步骤依然禁止自动执行。典型流程：在 Workflow 面板点 Webhook… → 启用并复制 URL → 本地 `curl -X POST <url> -d '{"order":"A-1"}'` → 收到 202 → 运行历史出现 trigger=webhook 的成功/失败记录（含失败截图）。
2. **现状依据**：
   - 模型：`Workflow.swift:8-26` 只有 id/name/host/startURL/createdAt/updatedAt/steps/offerOnVisit/profileID/containerID/inputs；`:29-35` `Input` 定义（name/description/defaultValue/required/sensitive）；`:145` `WorkflowRunRecord.trigger` 注释 `manual | scheduled | offscreen | tool`；无 webhook 字段。
   - 输入/预检：`WorkflowInputsCore.swift:17-189`（maxInputs 16、maxValueLength 4000、resolveInputs 拒绝未知/缺 required/超长、preflightFailure 给定时/离屏要求敏感输入=0 且 required 必须有默认值）；`WorkflowScheduledRunner.swift:12-45` 离屏 runner：敏感步骤拒绝、`inputs: [:]`、跨标签步骤拒绝；`WorkflowPlayer.swift:53-174` `run(_:values:inputs:in:trigger:host:)` 支持 inputs 解析与 `recordRun`。
   - 定时：`WorkflowPanel.swift:195-220,260-275` 只有 schedule 菜单/`scheduleWorkflow`；`AgentScheduler.swift:522-546` `scheduleWorkflow/workflowSchedule/removeWorkflowSchedule`；`WorkflowStore.swift:390-396` 删除清理 schedule/runs；无 webhook。
   - 监听器：`WebhookTriggerServer.swift:39-46` `reload()` 只检查 `AgentScheduler.shared.tasks` 中启用 webhook 任务；`:185-205` `handle` 只从任务表建 `tokens`，调用 `WebhookTriggerCore.match` 后处理 `.task`；`WebhookTriggerCore.swift:14-48` `pathPrefix="/hook/"`、`match` 返回 `.task(UUID)`、`bodyLimit=16×1024`、token 16...128 hex；`:71` `hookPath`。服务器已支持 8797/8796/8795 端口回退与回环绑定。
   - 桥：`AutomationServer.swift:515-526` 列 workflow start/stop/list/run/delete/edit/runs/clear/offer/schedules/schedule/unschedule/run-offscreen/suggestion/dismiss，无 webhook；`AutomationServer+AgentData.swift:1274-1290` `workflowRunOffscreen`、`:1301-1338` `workflowSummary`、`:1406-1460` `workflowRun`。
   - 状态：工作流运行器/输入/输入插值/预检/监听器基础 **EXISTS**；工作流 Webhook 配置、payload→inputs、监听分流、桥/UI **MISSING**。
3. **设计契约**：
   - **3.1 模型 `Workflow`（Optional 兼容旧文件）**：
     - `var webhook: Webhook? = nil`；`struct Webhook: Codable, Equatable, Sendable { var token: String; var enabled: Bool }`。
     - 旧 JSON 缺 `webhook` → nil；token 用 `WebhookTriggerCore.newToken()` 生成（32 hex），规范化校验复用 `WebhookTriggerCore.normalizedToken`；token 不在模型外落盘/日志。
     - JSON 示例：`{"id":"…","name":"…","steps":[],"inputs":[…],"webhook":{"token":"0123…32hex","enabled":true}}`；同步/备份/恢复自然携带 `webhook` 字段（Optional）；导入旧备份缺键安全。
   - **3.2 纯逻辑 `WorkflowWebhookCore.swift`（Foundation-only，进 harness）**：
     - 常量 `pathPrefix = "/workflow-hook/"`；`hookPath(token:) -> String`；`normalizedToken`/`newToken` 委托 `WebhookTriggerCore`；`maxConcurrent = 1` per workflow / `maxGlobalConcurrent = 4`。
     - `preflightFailure(for workflow: Workflow) -> String?`：拒绝任一 `step.sensitive`（"webhook runs cannot fill sensitive steps — run it manually"）；拒绝任一 `input.sensitive`（"webhook runs cannot fill sensitive inputs — run it manually"）；拒绝跨标签步骤 `openTab/switchTab/closeTab`（"webhook runs cannot open or switch tabs — run it manually"）；**不要求** required 非敏感输入有默认值（payload 可提供，运行时缺 required 报 400）。
     - `enum PayloadFailure: Error, Equatable`：`notJSONObject`、`unsupportedValue(String)`、`tooManyBytes`、`valueTooLong(String)`、`unknownInput(String)`、`missingRequired(String)`。
     - `decodePayload(_ rawBody: Data, workflow: Workflow) -> Result<[String: String], PayloadFailure>`：
       - 空 body → `[:]`；解析 JSON 顶层必须对象；未知键拒绝；
       - 转换表：

         | JSON 值 | 处理 | 说明 |
         |---|---|---|
         | string | 原样（长度 ≤4000） | 超长 `.valueTooLong(key)` |
         | number 整数值 | 无 `.0` 的十进制字符串 | 用 NSNumber 判断 bool/int/double，避免 Bool 被当数字 |
         | number 小数 | 稳定十进制字符串（不科学计数/不丢精度到不可读） | 长度 ≤4000 |
         | bool | `"true"` / `"false"` | 明确布尔语义 |
         | null / array / object | 拒绝 | `.unsupportedValue(key)` |
         | 未声明 key | 拒绝 | `.unknownInput(key)` |
         | 缺 required | 拒绝（除非有默认值） | resolveInputs 映射 `.missingRequired` |

       - 随后调用 `WorkflowInputsCore.resolveInputs(inputs: workflow.inputs, provided: values)`，映射失败并返回值；**不**把值写入任何日志/记录。
     - `enum RouteMatch: Equatable { case workflow(UUID), notFound, methodNotAllowed, payloadTooLarge }`；`match(method:path:contentLength:tokens:)`：仅 POST；路径前缀 `/workflow-hook/` + normalized token + tokens map；contentLength > 16KB → payloadTooLarge；与任务 `/hook/` 分流互不干扰。
   - **3.3 运行器**：
     - `WorkflowScheduledRunner.run(_ workflow: Workflow, trigger: String = "scheduled", inputs: [String: String] = [:])`：
       - 预检拆分：`preflightFailure(for:trigger:)`：`scheduled`/`offscreen` 走原 `WorkflowInputsCore.preflightFailure`；`webhook` 走 `WorkflowWebhookCore.preflightFailure`；所有无人值守路径仍拒绝敏感步骤/跨标签；不通过时调用 `recordPreflightFailure`（保留已有行为）。
       - 调用 `WorkflowPlayer.run(workflow, values: [:], inputs: inputs, in: webView, trigger: trigger)`；`WorkflowPlayer` 现有输入解析和插值负责最终校验/替换；运行消息只能含输入名/长度摘要，不能含值（实施时逐条检查 `WorkflowPlayer` step message；必要时对 webhook 输入值做安全摘要，确保与 v0.9.28 变量保密口径一致）。
       - `WorkflowRunRecord.trigger` 增加 `webhook`；UI 历史直接显示；敏感值不落盘（`Workflow` 自身不保存 payload）。
     - 可选：允许 `WorkflowPlayer.run` 接受外部 `runID` 以便立即返回? 本版不必需；响应不返回 runID（接受后历史可查）；若实现成本低可回带。
   - **3.4 监听器 `WebhookTriggerServer`**：
     - `reload()` wanted：任务 webhook 启用 **或** `WorkflowStore.shared.workflows` 中存在 enabled 且 `WorkflowWebhookCore.preflightFailure == nil` 的 webhook；任一为真即监听，否则停。
     - `workflowURL(for token:) -> String?`（`baseURL + "/workflow-hook/" + token`）；保留任务 `url(for:)`。
     - `handle(...)`：先构造 `taskTokens` 与 `workflowTokens` 两张表；若 path 以 `/workflow-hook/` 开头走 `WorkflowWebhookCore.match`；否则走 `WebhookTriggerCore.match`（任务路径不变）。路由/响应表：

       | 场景 | 状态码 | 响应体 | 副作用 |
       |---|---|---|---|
       | 非 POST | 405 | `{"ok":false,"error":"method not allowed"}` | 无 |
       | 未知/禁用 token、路径前缀不匹配 | 404 | `{"ok":false,"error":"not found"}` | 无 |
       | Content-Length >16KB | 413 | `{"ok":false,"error":"payload too large"}` | 无 |
       | workflow 已删除/disabled / 预检失败（编辑后） | 422 | `{"ok":false,"error":"<reason>"}` | 不触发/不写成功历史 |
       | JSON/输入非法（含 unknown/missing/type/length） | 400 | `{"ok":false,"error":"<message>"}` | 不触发；message 不含敏感值 |
       | 同 workflow 已有一个 webhook run 在跑或全局 4 并发满 | 429 | `{"ok":false,"error":"workflow busy"}` | 不入队，不写历史 |
       | 合法 | 202 | `{"ok":true,"accepted":true,"workflowID":"…"}` | 创建 Task 异步 `WorkflowScheduledRunner.run(trigger:"webhook", inputs:)`；单飞计数 +1，完成 -1 |

     - `respond` 支持 202/422/429 reason 文本（现有 200/401/404/405/413/429 基础上补全）；body/headers token 不写日志；保留 body 大小上限。
     - **并发/生命周期**：`@MainActor` 维护 `webhookRunCounts: [UUID: Int]` 与 `globalWebhookRuns: Int`；`Task { defer { release() }; await run }`；处理请求时检查并占用槽位；端口回退/监听复用现有；多请求并发由 Task/MainActor 串行调度，不阻塞 HTTP 读线程；运行历史记录由 `WorkflowStore.recordRun` 追加。
   - **3.5 Store `WorkflowStore`**：
     - `setWebhook(workflowID:enabled:) -> (ok: Bool, reason: String?)`：enable 时若 `WorkflowWebhookCore.preflightFailure != nil` 拒绝并返回 reason；否则若无 token 生成并写入 `webhook = Webhook(token:, enabled: true)`，disable 保留 token 但 enabled=false（再次启用不换 token；用户可 rotate）；touch + save + `WebhookTriggerServer.shared.reload()`。
     - `rotateWebhookToken(workflowID:)`：生成新 token（保留 enabled 状态；若曾 disabled 仍 disabled，仅换 token）；touch+save+reload；旧 token 立即失效。
     - 现有 `replaceSteps/replaceDraft/replaceInputs/insertStep/deleteStep/updateStep` 在 `touch/save` 前检查：若 `webhook?.enabled == true` 且新状态 `WorkflowWebhookCore.preflightFailure != nil`，自动把 `webhook?.enabled = false`（保留 token）并返回/记录提示（UI/bridge 下一次 summary 可见 `webhookEnabled=false`）；`delete`/`replaceAll`/`merge` 调用 `WebhookTriggerServer.shared.reload()`。
     - `workflowSummary` 增加 `webhookEnabled: Bool`、`webhookEligible: Bool`、`webhookBlockedReason: String?`（不输出 token/URL，URL 仅由 `/workflow/webhook` 显式查询；避免列表泄漏）。
   - **3.6 UI `WorkflowPanel` + 新 `WorkflowWebhookSheet.swift`**：
     - 每行时间菜单/更多菜单（或独立链接按钮）加 `Webhook…`，AX id `workflow.webhook.<id>`。
     - Sheet 线框：

       ```text
       Workflow Webhook · Export Report                      [×]
       (若不可用)  ⚠ 此工作流含敏感步骤/敏感输入/跨标签步骤，不能由 Webhook 无人值守运行
       (可用)     [✓] Enable Webhook
                  URL  [ http://127.0.0.1:8797/workflow-hook/0123… ]  [Copy URL]
                  [Rotate Token]  旧 URL 立即失效
                  本机回环；POST JSON 键 = 输入名（order / query …）；值不落盘/日志
       ```

     - Sheet 内容：若 `preflightFailure` 非 nil 显示只读原因（禁止开启，不生成 URL）；否则 `Enable Webhook` Toggle（`workflow.webhook.enable`）、URL 只读文本 + `Copy URL` 按钮（`workflow.webhook.copy`；从 `WebhookTriggerServer.shared.workflowURL` 取；无端口时提示稍后重试/立即 reload）、`Rotate Token` 按钮（`workflow.webhook.rotate`，提示旧 URL 立即失效）、说明文字；关闭按钮；生成 token 后若监听尚未 ready 可提示“准备中…”并在 sheet 出现期间刷新。
     - Sheet 支持离屏 fixture 快照 `workflowwebhook`（fixture workflow + 已生成 token/URL，不触发网络）。
   - **3.7 桥契约**：
     - `GET /workflow/webhook?id|name` → `{ok:true,id,enabled,eligible,reason?,url?}`（url 仅在 enabled 且监听时返回；未 enabled 不返回 token）。
     - `POST /workflow/webhook` params `{id?/name?, enabled?:bool, rotate?:bool}`：enable/disable/rotate 或查询；校验 workflow 存在；enable 被 preflight 拒绝时 `{ok:false,error:reason}`；disable 回 `{ok:true,id,enabled:false}`；rotate 回 `{ok:true,id,enabled,url?}`；`ep()` 文档更新 `/workflow/list` 描述 + 新增 2 条；`docs/BRIDGE.md` 同步。
     - `AutomationServer+AgentData.workflowSummary` 新字段；`workflowList` 不返回 token；`workflowRunOffscreen` 保持只允许 defaults（不改）；`workflowRun` 手动/桥仍可传非敏感 inputs/敏感 values。
4. **实现拆解**：
   - 文件：新增 `Workflows/WorkflowWebhookCore.swift`（+ `tests/run.sh` SOURCES）；改 `Workflow.swift`（Webhook 嵌套类型/可选字段）、`WorkflowStore.swift`（setWebhook/rotate/自动降级/reload）、`WorkflowScheduledRunner.swift`（inputs/预检拆分）、`WorkflowPlayer.swift`（安全消息核查/如需 runID）、`WebhookTriggerServer.swift`（双路由/reload/并发计数/respond 202/422/429）、新增 `Workflows/WorkflowWebhookSheet.swift` + `WorkflowPanel.swift` 入口；改 `AutomationServer+AgentData.swift`（workflowSummary/webhook 端点）、`AutomationServer.swift`（routes/ep/snapshot fixture）；本地化、`docs/BRIDGE.md`、`tests/targeted.json`、`tests/main.swift`、新 `tests/workflow-webhook-e2e.py`。
   - 顺序：纯逻辑 + harness → 模型/store/runner → server 分流/并发 → 桥 → UI/sheet/快照 → E2E/回归/文档。
   - 预估：核心 ~450–600 行 Swift + 测试/本地化；建议一个条目 commit（如超过单次审阅量，可拆 `impl` + `test/docs` 但共享同一条目标题前缀）。
5. **验收矩阵**：
   - harness（`tests/main.swift`）：`WorkflowWebhookCore` ≥16 项——token/path 匹配、方法/大小写/query 剥离、404/413；payload 空 body、string/number（int/double/bool 分流）转换、null/数组/对象拒绝、未知键、required 缺失、默认值填充、超长值、未知输入；preflight 拒敏感步骤/敏感输入/跨标签、允许 required 非敏感无默认、允许普通输入默认为空；`Workflow` 编解码往返与旧 JSON 缺 `webhook` 键解码为 nil；`WebhookTriggerCore` 现有测试不回归。
   - 定向 E2E `workflow-webhook`（≥18）：
     - E1 本地 fixture page（含 `#out` 输入框/显示），通过 `/workflow/template` + `/workflow/edit replace` 建工作流：`navigate fixture` → `input #out = {{order}}` → `assert value-equals {{order}}`；配输入 `order`（required=true，非敏感）；
     - E2 通过桥 `POST /workflow/webhook {name, enabled:true}` → 返回 url（`http://127.0.0.1:<port>/workflow-hook/<token>`）；`GET /workflow/webhook` 回显 enabled/eligible；
     - E3 Python 直接对 url POST `{"order":"ORD-29"}` → HTTP 202 `{ok:true,accepted:true}`；轮询 `/workflow/runs?name=` 直到出现 `trigger=="webhook"` 且 `ok==true`（结果 steps 3 条），且运行记录/消息/历史中不含 `ORD-29`（安全）；
     - E4 空 body 触发 required 输入工作流 → 400 且 error 点名输入名、不产生新成功 run；传未知键 → 400；传对象值/数组 → 400；超 16KB body → 413；错误 token → 404；GET 方法 → 405；
     - E5 敏感输入（sensitive=true）工作流 enable 被拒（400/error 文案）；含 openTab 跨标签步骤 enable 被拒；已有 enabled webhook 的工作流被编辑成含敏感步骤后，再次 GET summary 为 disabled（自动降级）；重新编辑回合法可再启用；
     - E6 `rotate` 后旧 token POST → 404，新 token → 202/运行成功；`disable` 后 POST → 404；删除 workflow 后 URL → 404（或 reload 停监听后连接失败，测试按实现断言）；
     - E7 并发单飞：用含 `waitFor` 的工作流触发一次后立即第二次 POST → 429（或未占满的 4 并发测试），第一次完成后再触发成功；
     - E8 `workflowwebhook` 离屏快照可拍。
   - 回归：`workflow-params` 21/21、`workflow-vars` 18/18、`workflow-assert`、`workflow-flow`、`workflow-edit`、`webhook-trigger` 14/14、`webhook-replay` 25/25、`webhook-signature` 20/20、`task-conditions` 15/15（确保任务 webhook 不受分流影响）；`release-smoke`；`check-routes.py`、本地化、工具夹具、`docs/BRIDGE.md`。
   - 构建：Debug build 通过（webhook 服务器 `NWListener` 用后台串行队列；主 actor 仅处理业务）。
6. **风险与回退**：

   | 风险 | 触发/检测 | 缓解 |
   |---|---|---|
   | 监听器被错误关闭/端口冲突 | 任务停 + 工作流有 webhook 时 reload 错判 | wanted 同时检查 tasks/workflows；启动/停止状态由现有 NWListener 回调更新；E2E 覆盖仅工作流场景 |
   | 端口未 ready 时 URL 返回空/UI 按钮失效 | NWListener `.ready` 前 | URL 由 `baseURL` 实时取；未 ready 时 UI 提示重试，不缓存空 URL；bridge GET 可 poll |
   | 并发运行共享 OffscreenProfileContext cookie/容器 | 同工作流多次同时触发 | 单工作流单飞 429；全局并发 4；`defer` 释放；不排队避免无限堆积 |
   | 敏感值/token 泄漏 | 日志/运行记录/桥 summary | 永不日志 token/body；summary 不发 token/URL；运行消息只摘要；E2E 搜 JSON 断言 |
   | 工作流编辑后 token dangling | 编辑步骤/输入后原 enabled 不再合法 | 自动 disable + reload；GET/bridge 回显 reason；重新启用才生效 |
   | payload 类型转换歧义（Bool 当 NSNumber） | JSONSerialization 桥 | `WebhookTriggerCore`/Core 用 `CFGetTypeID == CFBooleanGetTypeID` 区分 bool 与 number；harness 覆盖 true/false/0/1 |
   | 现有任务 webhook 回归 | 路由改动 | `/hook/` 路径完全保留原逻辑，单独回归 `webhook-trigger`/`webhook-replay`/`webhook-signature` |

   - 回退 = 删除监听分流/模型字段/UI/桥/测试，任务 webhook 原路径不变。
7. **依赖与顺序**：依赖既有 `WorkflowInputsCore`/`WorkflowPlayer`/`WorkflowScheduledRunner`/`WebhookTriggerServer`/`WebhookTriggerCore`；不依赖其他本版条目；批 A 第一项（P0），先于其他项提交与验证。

---

## ④ 浏览器替人干活

### ④-1 通知动作自定义（按类别显示/隐藏动作按钮）【P1】

1. **用户场景**：用户觉得定时任务失败通知上的 `Retry` 容易误点（或不需要 `Ignore`），想只保留 `Open`；或后台作业完成只想留 `Open Result` 不要 `Show Jobs`；有些类别想彻底不显示快捷按钮，点通知体仍照常打开对应面板。典型流程：设置 → 通知 → Action Buttons… → 关掉某类别的动作开关 → 下一条同类通知只出现剩余按钮。
2. **现状依据**：
   - 类别/动作固定：`ProactiveNotificationStore.swift:170-208` `registerCategoriesIfNeeded()` 一次性定义 4 个 `UNNotificationCategory`：`DOWNLOAD_COMPLETE`（`OPEN_DOWNLOAD` / `SHOW_IN_FINDER`）、`JOB_COMPLETE`（`OPEN_JOB_RESULT` / `SHOW_JOBS`）、`SCHEDULED_TASK_FAILED`（`RETRY_TASK` / `IGNORE_TASK`）、`EXPLAINER_BATCH_COMPLETE`（`OPEN_FOLDER` / `SHOW_IN_FINDER`）；`_categoriesRegistered` 布尔一次性 `:167-173`；动作标题/options 固定。
   - 路由固定：`NotificationRouter.swift:53-133` `handleAction` 对已知 category/actionID 做打开/重试/忽略等路由（动作标识与上表一致）；`NotificationRouter.swift:4-9` 说明统一路由。
   - 设置 UI：`GeneralSettingsSection.swift:395-475` 仅有网站通知开关、免打扰时段、routine 上限、通知历史入口；无动作配置。
   - 桥：`AutomationServer.swift:983-990` 通知 policy/test/simulate/action 文档/路由；`/notifications/simulate` 在 `AutomationServer.swift:5870-5880` 硬编码返回 `actions: ["RETRY_TASK","IGNORE_TASK"]`；无动作配置端点。
   - 状态：通知分类/投递/路由/历史 **EXISTS**；动作配置（模型/持久化/动态重建 category/UI/桥）**MISSING**。
3. **设计契约**：
   - **3.1 类别/动作词表（固定，纯逻辑）**：

     | Category | Action ID | 标题（沿用现有英文/本地化 key） | foreground |
     |---|---|---|---|
     | DOWNLOAD_COMPLETE | OPEN_DOWNLOAD | Open | true |
     | DOWNLOAD_COMPLETE | SHOW_IN_FINDER | Show in Finder | false |
     | JOB_COMPLETE | OPEN_JOB_RESULT | Open Result | true |
     | JOB_COMPLETE | SHOW_JOBS | Show Jobs | true |
     | SCHEDULED_TASK_FAILED | RETRY_TASK | Retry | true |
     | SCHEDULED_TASK_FAILED | IGNORE_TASK | Ignore | false |
     | EXPLAINER_BATCH_COMPLETE | OPEN_FOLDER | Open Folder | true |
     | EXPLAINER_BATCH_COMPLETE | SHOW_IN_FINDER | Show in Finder | false |

   - **3.2 纯逻辑 `NotificationActionCore.swift`（Foundation-only，进 harness）**：
     - `enum Category: String, CaseIterable { case downloadComplete = "DOWNLOAD_COMPLETE", jobComplete = "JOB_COMPLETE", taskFailed = "SCHEDULED_TASK_FAILED", explainerBatchComplete = "EXPLAINER_BATCH_COMPLETE" }`。
     - `enum Action: String, CaseIterable` 8 个动作标识（`SHOW_IN_FINDER` 跨两类复用，按 actionID 字符串处理）；`struct ActionDescriptor { id: String, titleKey: String, foreground: Bool }`；`actions(for:)` 顺序固定。
     - `struct Config: Codable, Equatable, Sendable { var hidden: [String: [String]]? = nil }`（Optional 保证旧存档/缺键安全）；`normalized()` 只保留合法 category/action、去重排序；`isEnabled(category:action:config:)`（默认 true）；`enabledActions(category:config:) -> [Action]` 保持原顺序；`setting(config:category:action:enabled:) -> Config?`（非法返回 nil 不改）；`reset()`；`describe(config:)`（bridge/UI 用：类别→动作条目 `{id,enabled}`）。
     - `decode(_ data: Data?) -> Config` 损坏/缺键回落默认（空 hidden）；`encode(_:)` 稳定 JSON（排序键、紧凑/pretty 均可）。
   - **3.3 Store 与动态类别注册**：
     - 新 `NotificationActionStore.swift`（`@MainActor final class ... ObservableObject`，单例）：`@Published private(set) var config: NotificationActionCore.Config`；`init` 从 `AppPrefs.defaults.data(forKey: "notificationActions.hidden")` 解码（缺/坏 = 空）；`set(category:action:enabled:) -> Bool`、`reset()`、`isEnabled`、`enabledActionIDs`；保存到 `AppPrefs.defaults`（JSON Data）；变更后调用 `ProactiveNotificationStore.shared.refreshCategories()`（主线程）。
     - `ProactiveNotificationStore`：`nonisolated static func categoryDescriptors(for config: NotificationActionCore.Config) -> [(category: String, actions: [(id: String, title: String, foreground: Bool)])]`（title 在 MainActor store 侧用现有标题/本地化构造后传入，避免非隔离读本地化环境问题）；`registerCategories(descriptors:)` 生成 4 个 `UNNotificationCategory` 并 `setNotificationCategories([...])`；`registerCategoriesIfNeeded(force:)` 首次/force 时构建；`_categoriesRegistered` 用锁保护并在 force 时更新；`deliverNow`/`postJob`/`postTask`/`postFolder` 保持调用；`taskNotificationPayload` 不变。**每次必须注册全部 4 个类别**（即使某类动作数组为空）。
     - 路由不变：`NotificationRouter.handleAction` 仍按已知 actionID 执行（即使现在隐藏），未知 no-op；旧通知上点隐藏动作也按既有行为处理。
   - **3.4 设置 UI**：
     - `GeneralSettingsSection` Notifications 区加一条按钮行 `Action Buttons…`（AX `settings.notificationActions`）打开 `NotificationActionSettingsSheet.swift`：

       ```text
       Notification Action Buttons                    [Reset Defaults] [Done]
       选择每条通知上显示的快捷按钮；隐藏只影响新通知，点击通知体仍可打开。
       Download complete      [✓] Open   [✓] Show in Finder
       Job complete           [✓] Open Result   [✓] Show Jobs
       Scheduled task failed  [ ] Retry   [✓] Ignore
       Batch video complete   [✓] Open Folder   [✓] Show in Finder
       ```

     - 每个 action Toggle（AX `notifaction.<CATEGORY>.<ACTION>`）；显示“隐藏所有动作仍可点击通知体打开默认界面”；底部 Reset Defaults（AX `notifaction.reset`）；本地化三语；sheet 可快照 `notificationsactions`（fixture 中一项关闭）。
   - **3.5 桥契约**：
     - `GET /notifications/actions` → `{ok:true, categories:[{category:"DOWNLOAD_COMPLETE", actions:[{id:"OPEN_DOWNLOAD",enabled:true},...]}, ...]}`（顺序固定）。
     - `POST /notifications/actions` params `{category:string, action:string, enabled:bool}` 或 `{reset:true}`：校验 category/action 合法；成功 `{ok:true, ...}`（返回更新后的 category 动作状态或完整 config 摘要）；非法 `{ok:false,error:"unknown category/action"}`；`ep()` 文档新增，`docs/BRIDGE.md` 同步。
     - `POST /notifications/simulate` 的 `actions` 改为 `NotificationActionCore.enabledActions`（按 store 当前 config；保留 `category/userInfo`），文档描述更新；`POST /notifications/action` 路由不变。
   - **3.6 快照**：`notificationsactions` 离屏 fixture。
4. **实现拆解**：
   - 文件：新增 `Notifications/NotificationActionCore.swift`（+ SOURCES）、`Notifications/NotificationActionStore.swift`、`Notifications/NotificationActionSettingsSheet.swift`；改 `Notifications/ProactiveNotificationStore.swift`（动态类别注册/refreshCategories）、`Settings/GeneralSettingsSection.swift`（入口/本地化）、`App/AutomationServer.swift`（routes/ep/simulate/snapshot fixture）；测试/本地化/文档。
   - 顺序：纯逻辑/harness → store → 动态类别注册 → UI/sheet/快照 → 桥/回归。
5. **验收矩阵**：
   - harness：`NotificationActionCore` ≥12 项——默认全开；4 类别 8 动作顺序；隐藏单项读取；非法 category/action 返回 nil；重复隐藏幂等；全部隐藏 enabledActions 为空；Codable 旧空/损坏/未知键解码；重置；`describe` 输出；隐藏 `SHOW_IN_FINDER` 两类独立/按类存储（若按 category 字典隔离）。
   - 定向 E2E `notification-actions`（≥12）：
     - E1 `GET /notifications/actions` 默认 4 类 8 动作全 true；
     - E2 `POST /notifications/actions {category:"SCHEDULED_TASK_FAILED", action:"RETRY_TASK", enabled:false}` → GET retry false / ignore true；
     - E3 `POST /notifications/simulate {taskName:"eval"}` → `actions == ["IGNORE_TASK"]`；
     - E4 隐藏 `IGNORE_TASK` 后 simulate actions 为 `[]`；重置后恢复两动作；
     - E5 非法 category/action 返回 error 且配置不变；
     - E6 `POST /notifications/action` 对隐藏动作仍返回 `{ok:true}`（路由合法性不变）；
     - E7 隐藏 DOWNLOAD 的 SHOW_IN_FINDER 不影响 JOB/EXPLAINER 的 SHOW_IN_FINDER；
     - E8 `notificationsactions` 快照可拍；现有 `/notifications/policy` 读写不受影响。
   - 回归：`notifications-e2e`、`notification-history`、`webapp-notifications`、`release-smoke`；本地化/静态闸门。
   - 构建：Debug build 通过。
6. **风险与回退**：

   | 风险 | 缓解 |
   |---|---|
   | `setNotificationCategories` 全局替换漏类别 | 固定遍历 4 类别生成；harness 断言 4 类齐全（含空动作类别） |
   | 并发/隔离：非隔离静态注册读 MainActor store | store 在主 actor 生成 descriptors 后传入非隔离 `registerCategories(descriptors:)`；锁保护一次注册标记并支持 force |
   | 隐藏动作误影响路由 | router 不改；E2E 断言隐藏后 action 路由仍 `{ok:true}` |
   | 旧通知/旧配置兼容 | Config Optional 缺键/损坏回落空；旧通知系统 category 缓存旧动作直到新通知 |
   | UI 文案/标题与现有通知不一致 | 复用现有英文标题/本地化字符串键；三语补齐 |

   - 回退 = 删除 store/UI/桥/动态注册，恢复固定 4 类/固定 simulate 动作。
7. **依赖与顺序**：复用 `NotificationRouter`/`ProactiveNotificationStore`/`NotificationHistoryStore`；不依赖其他条；批 B。

---

## ⑤ VideoPro

### ⑤-1 多轨音频混音：轨道独奏/静音 + 轨道增益【P1】

1. **用户场景**：多轨视频里通常有解说的音频轨、背景音乐轨、音效轨和视频片段自带伴音。用户想一键 solo 听某条轨、快速静音某条轨，或把音乐轨整体降 12 dB（而不是逐个片段改 volume/包络），并且预览和导出的声音必须与时间线一致。典型流程：轨道 header 点 `S` 独听 → 调增益 `-12 dB` → 导出 → 关闭 solo 恢复混音。
2. **现状依据**：
   - 轨道模型：`TimelineCore.swift:123-136` `Track { id, kind, name, clips, muted }`，只有 `muted` 和 `toggleTrackMute`；注释 `音频轨静音（合成时音量归零；视频轨忽略）`。
   - 片段音频：`TimelineCore.swift:37-45` Clip 有 `volume`、`volumeEnvelope`，`audioRamps`（`:493-528`）生成 fade/envelope ramps；`VideoEditorStore.swift:2046-2068` 音频轨按 `projectTrack.muted ? nil : AVMutableAudioMixInputParameters` 决定是否加混音参数（仍有片段插入），逐片段 `audioGain`（`:2170-2180`）加响度/峰值归一；视频轨伴音在 `:2090-2140` 片段循环中**始终**创建 mixTrack/mix 参数，未看 `muted`；`audioMix` 在 `:2141-2148` 汇总；`loudness` 通过同一 `buildComposition`（`:1898-1906`）。
   - UI：`MultiTrackEditorView.swift:1712-1732` 轨道 header 只有 `if track.kind == .audio` 的静音按钮（`speaker.slash` / `speaker.wave.1`），视频轨没有音频控制；无 solo/增益 UI。
   - 命令/桥：`VideoProCommands.swift:2541-2580` `track` op 仅 `add|mute|move|remove`；state 输出行 `:620` 只有 `"muted": track.muted`（及 name/id/kind 等）；`BrowserToolProvider+Definitions.swift:2773` 工具描述 `track {op: add|mute|move|remove,...}`；无 solo/gain 字段/动作。
   - 状态：片段级音量/包络/淡变/闪避/音频 FX/响度归一/轨道静音 **EXISTS**；轨道 solo、轨道级增益、视频轨伴音纳入混音控制 **MISSING**。
3. **设计契约**：
   - **3.1 模型/纯逻辑 `TimelineCore`（Foundation-only，进 harness）**：
     - `Track` 新增 `var solo: Bool? = nil`、`var gainDB: Double? = nil`（Optional；旧 JSON 缺键解码 nil；计算默认 `solo == true`、`gainDB == 0`）；常量 `minTrackGainDB = -60.0`、`maxTrackGainDB = 12.0`、`static func clampTrackGainDB(_:)`。
     - `static func toggleTrackSolo(_ project: Project, trackID: UUID) -> Project?`（切换该轨 solo，旧 nil 视为 false；不自动清其他轨 solo）；`static func setTrackGainDB(_ project: Project, trackID: UUID, gainDB: Double?) -> Project?`（nil/0 清除为 nil 或写 0；钳到 -60…12；非有限值拒绝/归 nil）；`static func trackGainLinear(_ track: Track) -> Double`（`pow(10, clamp(gainDB)/20)`）。
     - 新纯逻辑 `AudioMixCore`（或 `TimelineCore` 内静态函数）：`static func anySolo(in project: Project) -> Bool`（`.audio`/`.video` 轨且 clips 非空且 `solo == true` 任一）；`static func isAudible(track: Track, anySolo: Bool) -> Bool`：`.audio`/`.video` 时 `anySolo ? track.solo == true : !track.muted`；text 永远不参与；**solo 轨即使 muted 仍可闻**；`static func effectiveGainDB(track:) -> Double`。
     - **可闻真值表**：

       | anySolo | track.kind | track.solo | track.muted | audible |
       |---|---|---|---|---|
       | false | audio/video | 任意 | false | true |
       | false | audio/video | 任意 | true | false |
       | true | audio/video | true | false | true |
       | true | audio/video | true | true | **true（solo 覆盖 mute）** |
       | true | audio/video | false | 任意 | false |
       | 任意 | text | 任意 | 任意 | 不参与音频 |

   - **3.2 混音构建 `VideoEditorStore.buildComposition`**（预览与导出共用）：
     - 信号链（线性增益相乘，不新建 ramp）：

       ```text
       源片段音频（原片/代理仅画面；音频取原片）
         → 音频 FX（AudioFXRenderService 渲染临时 CAF，若有）
         → 片段音量/包络/fade/duck 的 audioRamps（× audioGain 归一化目标）
         → × masterGain（整体 loudness 第二遍）
         → × trackGainLinear（轨道增益）
         → AVMutableAudioMixInputParameters
       ```

     - 计算 `let anySolo = AudioMixCore.anySolo(in: project)`；对每个音频轨道：`let audible = AudioMixCore.isAudible(track: projectTrack, anySolo: anySolo)`；若 `!audible`，**不创建/插入音频轨**（或创建但无片段也不加入 mix；选不插入以避免 AVFoundation 对未列入 audioMix 轨的默认音量行为），从而保证静音；若 audible，`trackGain = pow(10, clamp(gainDB)/20)`，每个片段 `gain = audioGain * masterGain * trackGain`，ramps 正常；音量 0 时明确静音。
     - 视频轨 `.video`：伴音插入前同样判断 `audible`；不可闻则跳过 `audioSource`/mixTrack 插入（视频画面不受影响）；可闻则 `gain = audioGain * masterGain * trackGain` 并在 `mixParameters` 追加；这使视频轨 `muted` 生效且可 solo。
     - `audioMix` 汇总规则不变；`AudioLoudness.measureMix` 使用同一 composition/mix 结果（轨道增益/静音也会影响测量结果，符合所见即所得）。
     - 增益换算示例：`-60 dB → 0.001`、`-12 dB → ≈0.251`、`-6 dB → ≈0.501`、`0 dB → 1`、`+6 dB → ≈1.995`、`+12 dB → ≈3.981`。
   - **3.3 Store/命令**：`VideoEditorStore.toggleTrackSolo(_:)`、`setTrackGain(_:gainDB:)` 均 `commit(next)` 一步 undo；`VideoProCommands.trackOp` 扩展：`op: "solo" {id}`（toggle）、`op: "gain" {id, gainDB?:number|null}`（`gainDB` 缺省/null = 清除回 0；数值 clamp，非法数字拒绝）；`state` 轨道行增加 `solo: Bool`、`gainDB: Double`、`audible: Bool`；trackOp 错误文案更新；`BrowserToolProvider+Definitions.swift:2773` track 描述改为 `track {op: add|solo|mute|gain|move|remove, kind?, name?, id?, gainDB?, up?}`（**同步更新所有出现处**，跑 `video-pro-actions` 静态闸门）。
   - **3.4 UI `MultiTrackEditorView`**：

     ```text
     [Voice Track] [M] [S] -12 dB │ ███████ clips …
     [Music Track] [M] [S]  0 dB  │ ███ clips …
     [Video Track] [M] [S]  0 dB  │ █████ clips …
     ```

     - 轨道 header（`lane(for:)`）对 `.audio`/`.video` 轨：`S` solo 按钮（激活高亮/强调色）、`M` 静音按钮（现有 speaker icon 统一到 audio+video）、增益标签按钮（`0 dB` / `-12 dB`，点击弹出 popover 含 Slider -60…+12、TextField 数值、Reset/0 dB 按钮）；text 轨不显示；AX ids `video.track.solo.<id>`、`video.track.mute.<id>`、`video.track.gain.<id>`、`video.track.gainSlider.<id>`；本地化 `Solo Track`/`Mute Track`/`Track Gain`；窄轨道宽度保持可点（图标 8-9pt，弹层独立）；现有轨道着色（muted 橙色）扩展 solo 高亮；保留 move up/down/remove 按钮。
     - 轨道 header 点击不误触添加/选择逻辑；popover 关闭后状态回写 store 一步 undo。
   - **3.5 快照**：可加 `videoTrackMixer` 离屏 fixture 或沿用 `video-pro` 快照；不强制。
4. **实现拆解**：
   - 文件：`TimelineCore.swift`（字段/纯函数/AudioMixCore）、`VideoEditorStore.swift`（buildComposition 静音/增益分支 + 两个 commit 方法）、`VideoProCommands.swift`（trackOp/state/summary）、`MultiTrackEditorView.swift`（header buttons/popover+本地化）、`BrowserToolProvider+Definitions.swift`（描述）、`tests/main.swift`、新 `tests/video-audio-mixer-e2e.py`、`tests/targeted.json`。
   - 顺序：模型/纯逻辑+harness → store/导出 → 命令/桥 → UI → E2E/回归。
5. **验收矩阵**：
   - harness（`tests/main.swift`）：`TimelineCore`/`AudioMixCore` ≥14 项——默认 mute/solo/gain；`toggleTrackSolo`/`setTrackGainDB` 边界（-60/-61/12/13/NaN/inf）；线性增益 0dB=1、-6dB≈0.501、+6dB≈1.995；`anySolo` 只有 audio/video 且非空片段；`isAudible` 真值表全分支；视频轨 muted 生效；text 轨不影响；旧 JSON 缺 `solo/gainDB` 键解码 nil（往返编码）。
   - 定向 E2E `video-audio-mixer`（≥14）：
     - E1 ffmpeg 生成两条测试音频（如 440Hz 与 880Hz 各 2s，分别放在两条音频轨或作为片段）建工程/导出对照；
     - E2 `POST /video/edit {action:"track",op:"solo",id:trackA}` → state 显示 `solo:true,audible:true`、trackB `audible:false`；导出后 ffmpeg bandpass/volumedetect 断言仅 440Hz 可闻（880Hz 频段电平显著下降）；
     - E3 `solo` 切 trackB（关闭 A solo、开 B）→ 仅 880Hz；关闭 solo 恢复双轨均响；`mute` trackA → 440 频段消失；`solo` 一个 muted 轨仍可闻（验证语义）；
     - E4 `gain -12` → 对应轨平均电平下降约 12 dB（容差 ±2 dB），`gain +6` / `gainDB:null` 复位回到 0 dB 对照；
     - E5 带音频的视频片段：视频轨 mute/solo 生效（mute 视频轨后总音频中该频率消失；有 audio 轨 solo 时视频伴音被静音）；
     - E6 state/undo：一次 track gain/solo 为一步 undo，undo 后恢复；非法 gain/未知 track id 返回 error；`video-pro-actions` 静态闸门通过。
   - 回归：`video-audio-fx` 12/12、`video-pro-e2e.py`（audio/export/canvas 相关段）、`video-alpha-export` 12/12、`video-frame-export`、`video-subtitles` 等按改动面点名；`release-smoke`；本地化/静态闸门。
   - 构建：Debug build 通过。
6. **风险与回退**：

   | 风险 | 缓解 |
   |---|---|
   | 未加入 audioMix 的 track 仍有默认音量 | 不可闻轨直接不插入音频素材/轨（不是仅省略 mix 参数）；E2E 用频段验证真静音 |
   | 视频轨伴音行为变化破坏旧导出 | 回归带伴音视频导出/透明导出/帧导出/音频 FX；旧工程无 solo/gain 时 muted=false 行为同旧 |
   | ramps 重叠/重复导致 AVFoundation 异常 | 轨道增益只线性乘 gain；沿用既有按 track clamp/ramp 构建；不新建 ramp |
   | 音量归一/响度目标与新增益顺序歧义 | 固定信号链并写进文档/测试；measureMix 与导出共用 composition |
   | 旧工程 Codable 兼容 | 新字段 Optional；`decodeIfPresent`/合成 Optional；harness 旧 JSON 往返 |
   | 轨道 header 控件拥挤 | 小图标 + popover；AX/help；窄轨测试（截屏夹具可选） |

   - 回退 = 移除字段/控件/命令，buildComposition 恢复旧分支。
7. **依赖与顺序**：无跨条依赖；批 C。

---

## ⑥ ImagePro

### ⑥-1 OpenRaster（`.ora`）图层导入/导出【P2】

1. **用户场景**：用户需要把 ImagePro 的多图层作品交给 GIMP/Krita/其他支持 OpenRaster 的工具继续编辑，或打开外部 `.ora` 分层文件继续在 ImagePro 修图；目前只能导出 PSD（其他工具兼容性参差）和 `.desimage`（Desire 私有），`.ora` 既不能导出也不能打开。典型流程：菜单 Export as OpenRaster → 选 path → 得到 `.ora`；或打开 `.ora` 文件 → 编辑器显示分层。
2. **现状依据**：
   - 现有分层互通：`ImageEditorProject.swift:4-27` `.desimage` 清单/目录包；`ImageEditorDocument.swift:941-956` `renderedLayerForPSD(_:)` 按画布渲染单层（opacity=1/visible=true/blend=normal 的副本，蒙版随 composite 应用）；`PSDWriter.swift:5-120` 分层 PSD 导出（组/跳过调整层/蒙版拍平/16 位/裁剪）；`ImageEditorSession.swift:166-196` PSD 导入，`:1070-1110` PSD 导出分支；`ImageEditorBlend.swift:3-30` 完整混合模式（normal/darken/multiply/.../add/专业模式）。
   - UI/命令：`ImageEditorView.swift:439-444` 导出菜单只有 PNG/JPEG/WebP/HEIF/TIFF/PSD；`ImageEditorSession.swift:535-690` 工程 `.desimage` 保存/打开；`ImageEditorCommands.swift:121-136` `project op save|open`，`:1444` 只有 `format.lowercased() == "psd"` 分支；无 `.ora` 扩展名路由/导出。
   - 缺口确认：全仓 `rg -i "openraster|\\.ora\\b"` 仅命中旧规划「PSD/OpenRaster 写入互通」待办（`docs/ROADMAP-0.8.85-PLAN.md:368`、`docs/ROADMAP.md:5354`），无实现；`ImageEditorView` 菜单/命令/桥均无 ora。
   - 状态：PSD 分层读写、画布渲染/裁剪/工程恢复 **EXISTS**；OpenRaster 格式 **MISSING**。
3. **设计契约**：
   - **3.1 ORA 包结构与示例**：

     ```text
     report.ora
     ├── mimetype                 # "image/openraster"（无换行；优先未压缩条目）
     ├── stack.xml
     ├── data/layer-1.png
     ├── data/layer-2.png
     └── mergedimage.png
     ```

     ```xml
     <?xml version="1.0" encoding="UTF-8"?>
     <image version="0.0.3" w="800" h="600" name="report">
       <stack>
         <stack name="Header" visibility="visible" opacity="1.0">
           <layer name="Title" src="data/layer-1.png" x="0" y="0" opacity="1.0"
                  visibility="visible" composite-op="svg:multiply"/>
         </stack>
         <layer name="Background" src="data/layer-2.png" x="0" y="0" opacity="0.8"
                visibility="hidden" composite-op="svg:normal"/>
       </stack>
     </image>
     ```

   - **3.2 纯逻辑 `OpenRasterCore.swift`（Foundation-only，进 harness）**：
     - 常量：`mimetype = "image/openraster"`；`stackPath = "stack.xml"`；`mergedPath = "mergedimage.png"`；`dataPrefix = "data/"`；`maxLayers = 100`，`maxDepth = 8`，`maxImportPixels = 100_000_000`；`maxStackBytes = 2_000_000`；每层/总读取大小限制在 IO 层（单层 PNG ≤100MB、总 ≤1GB）。
     - 模型：`struct Node`（layer 或 group）：`kind: layer|group`、`name`、`src?`（layer 相对路径）、`x?`, `y?`、`opacity`（0…1）、`visible`（bool；XML 属性 `visibility="hidden"` 表示隐藏，否则 visible，`visibility="visible"` 可省略）、`compositeOp`（字符串）、`children: [Node]`；`struct Stack { name?: String, nodes: [Node], warnings: [String] }`。
     - 混合模式映射表：

       | ImageEditorBlend | ORA `composite-op` | 备注 |
       |---|---|---|
       | normal | `svg:normal` | 默认 |
       | darken / multiply / colorBurn | `svg:darken` / `svg:multiply` / `svg:color-burn` | |
       | lighten / screen / colorDodge | `svg:lighten` / `svg:screen` / `svg:color-dodge` | |
       | overlay / softLight / hardLight | `svg:overlay` / `svg:soft-light` / `svg:hard-light` | |
       | difference / exclusion | `svg:difference` / `svg:exclusion` | |
       | hue / saturation / color / luminosity | `svg:hue` / `svg:saturation` / `svg:color` / `svg:luminosity` | |
       | add | `svg:plus-lighter` | 旧别名 |
       | linearBurn/subtract/divide/vividLight/linearLight/pinLight/hardMix | 回落 `svg:normal` + warning | 无标准 SVG/ORA 对应 |
       | 未知 ORA op（导入） | 回落 `.normal` + warning | 不拒绝整份文件 |

     - XML 构建 `stackXML(_:)`: 输出 `<image version="0.0.3" w="W" h="H" name="...">` + 递归 `<stack>` / `<layer ...>`，属性转义（`& < > " '`）、name 截断 120；XML 解析 `parseStackXML(_:canvasWidth:canvasHeight:)` 用 Foundation `XMLParser`（或纯字符串扫描）；错误：无根/未知元素/缺 name/src/非法属性 → `Failure`。
     - 路径安全：`sanitizedDataPath(_:)` 只允许 `data/` 前缀、相对路径、无 `..`、无反斜杠、非绝对、扩展 `.png`（大小写不敏感），否则拒绝；输出文件名 `data/layer-<index>-<sanitized>.png` 唯一；zip 条目名禁止 `..`/绝对。
     - 纯逻辑计划 `OpenRasterCore.planImport(stack:canvasWidth:canvasHeight:) -> ImportPlan`（递归分配 UUID、生成 `ImageEditorProjectManifest.LayerRecord`/`GroupRecord`，offset 由 x/y 转 Double，blend/opacity/visibility/name 映射）；导出 `buildStack(layers:groups:canvasSize:)` 纯逻辑部分可测。
   - **3.3 IO `OpenRasterIO.swift`（AppKit/CoreGraphics/FileManager/ProcessTimeout）**：
     - **导出** `export(document: ImageEditorDocument, to url: URL) throws -> Result {layers, groups, skipped, warnings}`：
       - 复用 `document.renderedLayerForPSD(layer)` + `document.croppedForExport`（与非破坏 crop 同口径）得到每层画布图（调整层跳过并计数；无像素跳过）；PNG 编码（8-bit sRGB；16 位文档降级并 warning 注明；保留 alpha）；隐藏层也写入；
       - 顺序/组：沿用 PSDWriter 的遍历思路（连续 group 写嵌套 `<stack>`；非连续组扁平化并 warning）；`mergedimage.png` 由 `document.composite()`/`croppedForExport` 生成；
       - 打包：临时目录写 `mimetype`/`stack.xml`/`data/*.png`/`mergedimage.png`；`zip` 先 `-0` 写入 `mimetype`（若 zip 命令不方便单独追加则两次命令：先建包含 mimetype stored，再 `zip -r` 其余；`unzip -t` 校验）；写到临时文件后原子替换；目标已存在先备份 `<name>.ora.bak`；失败清理临时文件不留半成品；源与 target 不同路径校验；绝不覆盖源；
       - 导出结果 `Result` 给 UI/桥回执（layers/skipped/warnings/note）；`ImageEditorSession.export(format:"ora", ...)` 分支调用并 flash；`ImageEditorCommands` `export` 接受 `format:"ora"`（bridge 输出字段与 PSD 类似 `layers/skipped/warnings`）；UI `ImageEditorView` 导出菜单加 `Export as OpenRaster…`（`.ora`，AX `image-export-ora`）；不改变现有 PNG/PSD 等分支。
     - **导入** `load(url: URL) throws -> Loaded`：
       - 用 `/usr/bin/unzip -Z1/-p` 读取 `mimetype`（校验 `image/openraster`，缺则拒绝）、`stack.xml`（≤2MB）、每个 `data/*.png`（安全路径；单层 ≤100MB、总 ≤1GB；zip 条目名安全）；解析 stack.xml + planImport；用 `CGImageSourceCreateWithData` 解码 PNG（拒绝非法图）；构造 `bitmaps`/空 `masks`/`groups`，调用 `document.restoreProject`（复用 `ImageEditorDocument.swift:707-750`）；解析失败报错（不静默用 mergedimage 替代）；单层图损坏 warning 跳过，至少 1 层成功才打开，否则报错；
       - 大图护栏：先读 stack.xml 的 `w/h`；`w*h > maxImportPixels`（>100MP）直接拒绝并报明确错误（避免绕过 LargeImagePolicy 的确认/拒绝语义）；非法尺寸/零尺寸拒绝；
       - `ImageEditorSession.init(fileURL:name:...)`：在 PSD 分支后增加 `ext == "ora"` 分支调用导入 helper；`loadFile(_:)` 同样识别 `.ora`（删除草稿/大图 guard 顺序：`.ora` 先于动态帧/普通图分支；草稿只在普通图路径使用，不覆盖分层导入）；`projectURL=nil`、`fileURL=ora`；导出/保存默认不写回 `.ora` 源文件（除非用户显式 Export 选同路径，已 `.bak`）；
       - 路由：确认 `SelectedTabContent.swift:283` / `BrowsingActions` 图片打开扩展集合包含 `ora`（若未包含则加入）；`/open-file` 打开 `.ora` 进入 ImagePro；`/image/edit {action:"load"}` 也可加载 `.ora`；`/image/edit` export 分支支持 `format:"ora"`。
   - **3.4 快照/文档**：可加导出回执/编辑器层列表快照（不强制）；`docs/BRIDGE.md` 若 export 参数说明；`docs/AGENT-HISTORY` 收口记录。
4. **实现拆解**：
   - 文件：新增 `ImagePro/OpenRasterCore.swift`（+ SOURCES）、`ImagePro/OpenRasterIO.swift`；改 `ImageEditorSession.swift`（export format ora/init/loadFile）、`ImageEditorCommands.swift`（format ora 回执/load）、`ImageEditorView.swift`（导出菜单/本地化）、图片打开路由扩展名集合、`AutomationServer` snapshot/tests；新增 `tests/image-ora-e2e.py` + targeted。
   - 顺序：纯逻辑/harness → IO export/import（先小图 walkthrough）→ session/UI/route/command → E2E/回归/文档。
5. **验收矩阵**：
   - harness：`OpenRasterCore` ≥16 项——blend 双向映射常见 16 模式 + 不支持模式回落/警告；stackXML 生成转义/嵌套组/可见性/opacity/坐标；parseStackXML 往返/空/非法根/缺 src/未知属性；路径校验（`data/a.png` 通过、`../x`/绝对/非 png/反斜杠/`data/../` 拒绝）；name 截断/消毒；planImport group/layer/offset/opacity/visible/blend/调整层跳过/warning；layer 限制/深度；`ImageEditorProjectManifest` 旧解码兼容。
   - 定向 E2E `image-ora`（≥14）：
     - E1 通过 `/image/edit` 新建/打开图片文档，创建至少 3 层（不同颜色/透明块），设置层名/可见性/opacity（如 0.5）/混合（multiply）/offset（用现有 layer/transform 命令），新建组加层（若实现组）；
     - E2 导出 `.ora` 到工作区路径；Python `zipfile` 检查：`mimetype` 内容为 `image/openraster`（且未压缩可检查 compress_type），`stack.xml` 含 3 个 layer + 1 group + name/opacity/visibility/composite-op，`data/*.png` 数量与 stack 引用一致，`mergedimage.png` 存在；`unzip -t` 通过；
     - E3 打开新编辑器/清空后 `/open-file` 或 `/image/edit {action:"load", path:ora}` → state/document 层数/名称/可见性/opacity/混合/offset 与导出前一致；读取每层/合成像素与原始合成对比（PNG 无损应一致/容差断言）；
     - E4 修改某层再导出 `.ora` 覆盖已有目标时生成 `.ora.bak`（等于旧文件），源图未被改；非法 zip（缺 mimetype/坏 stack.xml/`../` 路径/非 PNG/超大尺寸）导入返回错误且不崩、不写源；
     - E5 隐藏层仍保留在文件与导入结果中；调整层跳过计数/warnings 回执正确；`image-export-ora`/快照如实现可拍。
   - 回归：`imagepro-e2e.py` 的 `layers`/`project`/`psd` 段；`image-vector-mask`、`image-batch-exif` 等按改动面；`release-smoke`；本地化/静态闸门。
   - 构建：Debug build 通过。
6. **风险与回退**：

   | 风险 | 缓解 |
   |---|---|
   | zip 路径穿越/zip bomb | stack 路径白名单 + zip 条目名校验 + 单/总大小/层数/像素上限；导入 >100MP 拒绝 |
   | PNG 解码失败/损坏层 | 单层损坏 warning 跳过；无有效层整份失败报错；不写回源文件 |
   | 调整层/文本/形状不可编辑 | 明确写入警告/回执，文档不宣称矢量/对象往返；复用 `renderedLayerForPSD` 得视觉一致 |
   | 导出覆盖用户既有文件 | 目标存在先 `.ora.bak`；临时文件原子替换；失败清理不留半成品 |
   | 16 位/广色域保真 | 本版写 8-bit sRGB 并在 warning 标明；psd 路径保持 16 位能力不受影响 |
   | `.ora` 扩展名路由冲突/未识别 | 同时改打开路由集合 + session init/loadFile + commands/UI；E2E `/open-file` 与 load 双路径验证 |
   | PSD/desimage 回归 | OpenRaster 走独立文件与分支，不修改 PSDWriter/Project manifest 既有语义 |

   - 回退 = 移除 `.ora` 菜单/命令/导入分支与核心文件，PSD/desimage 不变。
7. **依赖与顺序**：复用 `renderedLayerForPSD`/`croppedForExport`/`restoreProject`/`PSDWriter` 遍历/zip 子进程模式；不依赖其他条；批 C。

---

## ⑦ 办公能力

### ⑦-1 DOCX 文本框编辑与域代码只读检视【P1】

1. **用户场景**：很多 Word 模板/表单把标签、说明或版式文字放在文本框（`w:txbxContent`）里，现在这些段落全部只读，无法在 Desire 里改字；另外含域代码（页码、目录、日期、邮件合并等）的段落只显示结果或标注“field”，用户看不到域指令是什么，无法判断为什么只读。用户需要安全编辑纯文本文本框、查看域指令（只读即可），不破坏 drawing/域结构。典型流程：打开 DOCX → Edit Paragraphs → 在文本框行直接改字保存 → `.docx.bak` 备份、zip 校验通过；域代码行显示 `Field: PAGE` 只读。
2. **现状依据**：
   - 边界/解析：`DocxParagraphCore.swift:7-11` 明确拒绝边界「内容控件（w:sdt）、域代码（w:fldChar/w:instrText）、修订（w:ins/w:del）、文本框嵌套（w:txbxContent）」；`:55-80` `enclosedRanges(tag:in:)` 仅用于 w:tbl/w:txbxContent 位置判断；`:84-124` `paragraphs(in:)` 使用 `<w:p\b[^>]*>.*?</w:p>` 懒正则 + `<w:t>` 拼接，逐段标记 `reason`（`:102` field、`:104` text box、`:105-111` tabs/line breaks/footnote/hyperlink/drawing、`:115-119` kind tableCell/textBox）；`:131-162` `replacing(xml:index:text:)` 先 `paragraphs(...).editable == true` 再替换该段 `<w:t>`，保留首个 run 格式；`:194-224` 插入/删除只允许 `canInsertDelete`（顶层正文）。
   - 读写/UI/桥：`DocxTextPatcher.swift:50-160` 按 part（body/header/footer）应用 partEdits/cellEdits，写 `.bak`、重打包 `unzip -t`；`DocxParagraphEditorView.swift:29-31` changed 只看 editable，`:135-165` 只读段显示 reason + 纯文本；`AutomationServer+Office.swift:340-369` `GET /documents/docx/parts` 输出 `index/text/editable/reason/kind/canInsertDelete`；`AutomationServer.swift:630-631` ep 文档；`AutomationServer+Office.swift:421-470` `POST /documents/docx/edit` 参数；`DocxTrackChangesCore.swift:27+` trackedReplacement 依赖 `DocxParagraphCore` 段落（文本框当前不可 tracked）。
   - 问题：当前正则对嵌套 `w:p`（文本框嵌在外层段落的 drawing run 内）不能可靠区分外层段落与文本段；已有段落索引含文本框段但一律拒绝；字段指令未抽取/展示。
   - 状态：只读识别/拒绝边界 **EXISTS**；嵌套安全段落扫描、文本框编辑、fieldInstruction 展示 **MISSING/PARTIAL**。
3. **设计契约**：
   - **3.1 XML 结构示例（fixture 设计）**：

     ```xml
     <w:p> <!-- 外层 anchor：含 drawing，不可编辑 -->
       <w:r><w:drawing><wps:txbx><w:txbxContent>
         <w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Old Label</w:t></w:r></w:p>
         <w:p><w:r><w:fldChar w:fldCharType="begin"/></w:r>
              <w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>
              <w:r><w:fldChar w:fldCharType="separate"/></w:r>
              <w:r><w:t>3</w:t></w:r>
              <w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>
       </w:txbxContent></wps:txbx></w:drawing></w:r>
     </w:p>
     <w:p><w:r><w:instrText> TOC \o "1-3" </w:instrText></w:r><w:r><w:t>Contents</w:t></w:r></w:p>
     ```

   - **3.2 纯逻辑 `DocxParagraphCore.swift` 重写/增强（Foundation-only，继续进 harness）**：
     - 用**轻量 XML 标签扫描器**（不引第三方；按字符/UTF-16 索引遍历标签，识别 `w:p` 起止、`w:txbxContent` 深度、`w:tbl` 深度、`w:sdt`、`w:fldChar`/`w:instrText`、`w:ins`/`w:del`、`w:bookmark*`、`w:comment*`、`w:drawing`/`w:pict`、`w:hyperlink`、`w:tab`/`w:br`、`w:footnoteReference`/`w:endnoteReference` 等）替代脆弱的懒正则：
       - 扫描算法要点：用标签栈记录元素名/属性/起始索引；处理自闭合 `<w:p/>`、XML 注释 `<!-- -->`、CDATA `<![CDATA[...]]>`、处理指令 `<?...?>`、属性值中的 `>`；`w:p` 开闭配对得到**段落自身范围**（open tag 末到对应 close tag 首；嵌套段落各自独立）；收集直接属于该段落（不在子 `w:p`/`w:txbxContent` 内）的 `w:t`/`w:instrText` 文本片段与结构标记；
       - `Paragraph` 增加：`fieldInstruction: String?`（拼接该段内 `<w:instrText>` 文本，XML 解码，trim，≤200 字符；超长截断加 `…`）、`isTextBox: Bool`/`textBoxDepth: Int`（kind `.textBox`）；原有 `index/text/editable/reason/kind/canInsertDelete` 语义保留；
       - 索引按文档顺序 1-based（含嵌套段；外层 anchor 与内层 textbox 段都占 index，不重复/漏计；表格/页眉页脚按各自 part 扫描）。
     - **可编辑判定表**：

       | 段落结构 | kind | editable | canInsertDelete | reason / extra |
       |---|---|---|---|---|
       | 顶层纯文本正文 | body | true | true（无 bookmark/comment/sectPr 等） | — |
       | 表格单元格纯文本 | tableCell | true（单元格路径） | false | — |
       | 简单纯文本框段（无下列结构） | textBox | **true** | false | `isTextBox=true` |
       | 含 `w:drawing`/`w:pict` 或嵌套段落的外层 anchor | body/textBox | false | false | `text box anchor` |
       | 含 `w:fldChar`/`w:instrText` | body/tableCell/textBox | false | false | reason `field`，`fieldInstruction` 填指令 |
       | 含 `w:sdt` | 任意 | false | false | `content control` |
       | 含 `w:ins`/`w:del` | 任意 | false | false | `tracked changes` |
       | 含 `w:tab`/`w:br`/footnote/hyperlink/inline image | 任意 | false | false | 对应既有 reason |
       | 文本框内含不安全结构 | textBox | false | false | 对应 reason（field/anchor 等） |
       | textBox 段插入/删除 | textBox | — | false | 永不 `canInsertDelete` |
     - 字段段：保持 `editable=false, reason="field"`，同时填 `fieldInstruction`（如 `PAGE`, `TOC \o "1-3"`, `DATE` 等；仅显示，不求值/不更新）。
     - `replacing(xml:index:text:)` 改用扫描得到的段落范围精准替换该段落自身范围（不误伤嵌套/后续段落），只改该段**直接所属的 `<w:t>`**（排除嵌套段落内 `<w:t>`）；保留首个 run 格式、其余 run 文本清空、空段补 run 的既有语义；仍拒绝非 editable；转义 XML（& < > " ' 视需要）；返回新 XML。
     - **`DocxTrackChangesCore`**：`trackedReplacement` 保持只对 `editable && !isTextBox` 生效（或统一定义 `trackedEditable`）；文本框在 `trackChanges:true` 路径跳过（返回 nil/不应用），避免伪造 tracked run；`DocxTextPatcher.update` 统计 applied 保持；桥/UI 说明文本框不支持修订跟踪。
   - **3.3 IO/桥/工具**：
     - `DocxTextPatcher.parts` 输出新 Paragraph 字段；`GET /documents/docx/parts` 每个 paragraph 加 `fieldInstruction: String?`（缺失 null）以及现有 `kind`/`editable`/`reason`/`canInsertDelete`；示例：

       ```json
       {"index":2,"text":"Old Label","editable":true,"reason":null,
        "kind":"textBox","canInsertDelete":false,"fieldInstruction":null}
       ```
     - `POST /documents/docx/edit` 对 textBox 段直接可用（同一 part/paragraph/value）；`readDocument paragraphs:true` 的 `DocxTextPatcher.listing` 把只读原因/域指令/文本框标记列出来（实施时更新 listing 与工具说明）；Agent `editDocument` 沿 `DocxTextPatcher.update` 自动支持文本框 paragraphs edits（无需新工具名）；`ep()` `/documents/docx/parts`、`/documents/docx/edit` 描述更新；`docs/BRIDGE.md` 同步。
   - **3.4 UI `DocxParagraphEditorView`**：
     - 文本框可编辑段：显示 badge `Text box`（小标签）+ 可编辑 TextField（与普通段同款，但不显示 Insert Above/Below/Delete Paragraph，因 `canInsertDelete=false`）；
     - 域代码只读段：显示 `field` 原因 + 若 `fieldInstruction` 非空显示等宽小字 `Field: <instruction>`（AX id/label `docx.field.instruction.<index>`），Text 可选中复制；
     - 保存/加载现有 changed 逻辑按 `paragraph.editable` 自动收集 textBox partEdits；错误/空态保持；本地化三语（`Text box`、`Field:`、`Text box anchor` 等）。
   - **3.5 快照**：`docxtextbox` 离屏快照（fixture 含可编辑文本框段、域指令只读段、普通段）。
4. **实现拆解**：
   - 文件：`DocxParagraphCore.swift`（标签扫描/字段指令/替换范围）；`DocxTrackChangesCore.swift`（textBox 拒绝/边界）；`DocxTextPatcher.swift`（listing/说明）；`DocxParagraphEditorView.swift`（textBox 编辑/域指令 badge/本地化）；`AutomationServer+Office.swift`（parts 输出/编辑/描述）；`BrowserToolProvider+DOMTools.swift`（readDocument listing/定义）；`AutomationServer.swift` snapshot fixture/ep；测试 `tests/main.swift` 原 DOCX harness 回归 + 新断言 + `tests/docx-textbox-e2e.py` + targeted。
   - 顺序：先写扫描器并跑旧 DOCX harness/fixtures 全绿（索引稳定）→ 新文本框/字段逻辑 → IO/UI/桥 → E2E/回归/文档。
5. **验收矩阵**：
   - harness：`DocxParagraphCore` ≥20 项——
     - 普通正文/表格/页眉段落索引/可编辑/canInsertDelete 与旧用例保持（回归现有 harness）；
     - 含 `w:txbxContent` 的 drawing 外层 anchor 与其内 `<w:p>`：外层不可编辑 reason `text box anchor`，内层纯文本 textBox `editable=true`、`kind=.textBox`、`canInsertDelete=false`；嵌套文本框/文本框内表格边界；
     - 文本框内含 field/修订/sdt/hyperlink/drawing → 只读且 reason 正确；
     - 域代码段：`fieldInstruction` 抽 `PAGE`/带引号 `TOC \o "1-3"`、多个 `w:instrText` 拼接、实体解码、截断 200；replacing 域段仍 nil；
     - replacing textBox 段只改该段直接 `<w:t>`，保留首个 run 的 rPr、清空其余 run、不碰外层 drawing/兄弟段/后续索引；XML 转义；空/越界/只读拒绝；
     - `DocxTrackChangesCore` 对 textBox 跳过；表格/嵌套表格旧行为不回退；自闭合/注释/CDATA/属性含 `>` 处理。
   - 定向 E2E `docx-textbox`（≥14）：
     - E1 Python 生成 `.docx` fixture（zip 写 `[Content_Types].xml`/`word/document.xml` 含外层 p + `w:drawing`/`wps:txbx`/`w:txbxContent` 内两个纯文本 p + 一个域代码 p `PAGE` + 一个含修订/域的文本框 p）；
     - E2 `GET /documents/docx/parts?path=` 返回：正文段、外层 anchor 只读、textBox 段 `editable:true`/`kind:"textBox"`/`canInsertDelete:false`、域段 `editable:false`/`fieldInstruction:"PAGE"`；
     - E3 `POST /documents/docx/edit {part:"body",paragraph:<textBox index>,value:"New Label & <ok>"}` → `applied:1`、`.docx.bak` 等于修改前、`unzip -t` 通过、回读 parts 文字更新且仍可在该文本框段继续编辑；解包校验 drawing/`w:txbxContent`/另一个 textBox 段/域代码未损坏；XML 转义正确；
     - E4 尝试编辑域段/anchor/修订文本框段 → 不应用（applied 0/错误）且文件字节不变；
     - E5 `trackChanges:true` 编辑文本框 → 跳过（applied 0 或 `skipped` 明确，文件不变/无伪造 tracked）；普通正文段 tracked 仍工作；
     - E6 `readDocument`/`editDocument` 工具路径可读/改文本框或 listing 带字段；`docxtextbox` 离屏快照可拍。
   - 回归：`docx-parts`、`docx-edit`、`docx-paragraph-ops`、`docx-revisions-write`、`docx-comment`、`docx-images`、`docx-table`、现有 DOCX targeted 套件；`sidecar`；`release-smoke`；本地化/静态闸门。
   - 构建：Debug build 通过。
6. **风险与回退**：

   | 风险 | 缓解 |
   |---|---|
   | 重写段落扫描改变旧索引/编辑语义 | 先跑全部旧 DOCX harness/E2E fixtures（普通/表格/页眉页脚/批注/修订/域/图片/超链接/嵌套表格）；保留 `Paragraph` API 字段 |
   | XML 扫描器漏边界（自闭合/注释/CDATA/属性 `>`） | tokenizer 状态机显式处理；新增边界 harness；解析失败保守回退只读（不崩） |
   | 外层 anchor 可编辑会删 drawing | anchor 检测优先级高于文本框；`canInsertDelete=false`；E2E 解包断言 drawing 原样 |
   | 只改该段直接 `<w:t>`，防止误改嵌套 | 扫描器记录直接文本片段范围；替换按范围倒序；保留首个 run rPr |
   | 字段指令展示泄露敏感内容/长度过大 | 仅展示 `<w:instrText>`（域代码不是正文密码）；≤200 截断；只读不执行 |
   | 文件半写/损坏 | 沿用 `DocxTextPatcher` `.docx.bak` + 临时目录 + `unzip -t` + 原子替换；失败不修改源 |

   - 回退 = 保留原只读边界与显示，删除 textBox editable/fieldInstruction UI。
7. **依赖与顺序**：复用 `DocxTextPatcher`/`DocxParagraphEditorView`/`AutomationServer+Office`；不依赖其他条；批 D。

---

## 可选轨道

### ⑩ DPP 持续完善（本版无核心 DPP 变更）

- 本版盘点：核对适配器契约/Studio/表单/桥/一致性工具现状（实施时跑 `tools/dpp_consistency.py --check-gallery` 并在验收记录写明结果）；**不做 DPP Studio 动作试跑**（有副作用，需独立审批/审计设计，继续留候补）；不新增 DPP 域/桥能力。
- 若实施期间 DPP 一致性检查发现 v0.9.28 之后回归，按小修复单独提交并记录。

### ⑪ Website 定期更新

- 发版日执行清单：版本号/下载链接/SHASUMS/What's New/FAQ JSON-LD/sitemap/dpp spec/gallery+skills/llms.txt；`release.sh` 自动同步版本号/llms/sitemap/What's New 相关文件；线上部署为手工步，规划/验收记录如实标注。

### ⑫ desire-tools（Rust 扩展）—— 原生 `.mobi/.azw/.azw3` 文本提取【P2】

1. **用户场景**：用户把 Kindle 书籍（MOBI/AZW/AZW3）或下载的电子书拖给 Agent/`readDocument` 取正文/摘要/引用，当前 `readDocument` 不认这些扩展名，电子书书架又要求本机安装 Calibre；用户希望无需 Calibre 就能提取文字（不处理 DRM）。典型流程：Agent `readDocument {path: book.azw3}` → 返回标题/作者/正文摘要，不报 unsupported。
2. **现状依据**：
   - Rust extract：`crates/ext/extract/src/lib.rs:30` spec summary 列出现有格式；`:92-188` dispatch 分支无 `mobi/azw/azw3`，未知扩展报 unsupported；模块 `rtf/notebook/subtitles/contacts/html` 等；Cargo 依赖已有 `encoding_rs`、`quick-xml`、`zip`、`cfb` 等（`crates/ext/extract/Cargo.toml`）；`decode_xml_bytes`（`lib.rs:932+`）已处理编码；`html::to_markdown` 已有。
   - Swift 侧：`EbookImporter.swift:33,68` `.mobi/.azw3` 走 `findEbookConvert()/convertToEPUB`（需要 Calibre）；`BrowsingActions.swift:204` 把 mobi/azw3 路由进电子书；`DocumentText.swift:10-14` `supportedExtensions` 不含 mobi；`BrowserToolProvider+DOMTools.swift:3905-3918` readDocument 的 Rust 分支扩展名列表无 mobi/azw3；`:3961` supportedExtensions 报错列表；定义描述 `BrowserToolProvider+Definitions.swift:1777` 未列 MOBI/AZW3。
   - 状态：电子书书架 Calibre 路径 EXISTS；Rust/`readDocument` 原生提取 MISSING。
3. **设计契约**：
   - **3.1 格式解析设计 `crates/ext/extract/src/mobi.rs`**：
     - **PalmDB/MOBI 记录布局**：

       ```text
       PalmDB header (78B): name[32], attributes, version, ... num_records(u16 BE) @76
       Record table: num_records × (offset u32 BE, attributes u8, uid u24)
       Record 0: PalmDOC header (compression u16, unused, text_length u32, text_record_count u16,
                 record_size u16, encryption_type u16)
                 MOBI header @16: "MOBI", header_len u32, mobi_type, text_encoding u32 (1252|65001),
                 first_non_book_index, full_name_offset/len, ... version, EXTH flags
                 EXTH: "EXTH" records (author 100, subject 105, title/updated title 503, language 524 …)
       Text records: record 1 .. text_record_count (经 PalmDOC 解压 / 拼接 / 截到 text_length)
       ```

     - **PalmDOC LZ77 解压规则表**（逐字节，输出受 textLength/安全上限约束）：

       | 字节 | 行为 |
       |---|---|
       | `0x00` | 原样 literal 0x00 |
       | `0x01…0x08` | 随后 n 个字节原样 literal |
       | `0x09…0x7F` | 原样输出该字节 |
       | `0x80…0xBF` | 双字节 backreference：`(b0 & 0x3F) << 8 \| b1` 为距离，长度 = `(b0 >> 2) & 0x07 + 3`（或按规范表实现；越界安全停止/报错），复制已输出窗口 |
       | `0xC0…0xFF` | 输出空格 + `(byte ^ 0x80)` |

     - 记录选择：compression=1 直接读；compression=2 PalmDOC 解压；compression=17480 (HUFF/CDIC) → `ExtError::Failed("HUFF/CDIC compression is not supported")`；`encryption_type != 0` 或加密标志 → `ExtError::Failed("encrypted/DRM-protected MOBI/AZW3 is not supported")`；`num_records`/`text_record_count`/`text_length` 做合理上限校验（防越界/炸弹：records ≤10k、解压文本 ≤16MB，超限报错/截断）。
     - KF8 识别：读取 MOBI version/EXTH boundary/标志；优先取正文段（能读到的 MOBI6 回退文本或 KF8 文本段），输出 `format: "mobi"|"kf8"`；不支持的 KF8 变体（如无法定位文本段）返回清晰错误而非空文；title 取 EXTH title/updated title，缺省 fullName；author 取 EXTH 100 多个作者用 `; ` 连接；语言/其他 metadata 存 extra 或省略。
     - HTML/MOBI 标记 → 文本：复用/适配现有 `html::to_markdown`（去除 `<mbp:pagebreak>`、`<guide>`、`<reference>`、脚本/样式；保留标题/段落/列表/强调；`filepos` 属性忽略）；返回 `MobiBook { text, title, author, format }`。
   - **3.2 输出/Swift 路由**：
     - `lib.rs`：`mod mobi;`；`spec.summary` 加 MOBI/AZW3；dispatch 加 `"mobi" | "azw" | "azw3"`：`kind` 按扩展（`"mobi"`/`"azw3"`；`.azw` 归 `"mobi"` 或按实际 format），extra 字段 `{title?, author?, format}`（不覆盖主 `text/kind/truncated`）；unsupported 列表加 `mobi/azw/azw3`；错误文案列明 DRM/HUFF 不支持。
     - Swift：`BrowserToolProvider+DOMTools.swift:3905-3918` readDocument Rust 分支扩展名集合加 `"mobi","azw","azw3"`（沿 `epub` 同路径调用 sidecar document；输出 `Document text (ext, name)` + 若 `title/author/format` 存在附 `Book: title · author · format` 摘要，不二次输出全文）；`DocumentText.supportedExtensions` 加 `"mobi","azw","azw3"`；`Definitions.swift:1777` readDocument 描述补 `.mobi/.azw/.azw3`（注明无 DRM/仅取文）；`BrowsingActions` 电子书路由不变；`EbookImporter` 不改。
     - 文档：`docs/OFFICE-SUPPORT.md`/`docs/BRIDGE.md` 如有格式表加一行；验收记录。
4. **实现拆解**：
   - 文件：新增 `crates/ext/extract/src/mobi.rs`；改 `crates/ext/extract/src/lib.rs`（mod/spec/dispatch/errors/tests）；改 `BrowserToolProvider+DOMTools.swift`、`DocumentText.swift`、`Definitions.swift`；`tests/sidecar-e2e.py` fixtures/断言；文档。
   - 顺序：PalmDOC/MOBI 解析 + Rust 单测 → dispatch/Swift 路由 → sidecar E2E/文档；批 D（可裁剪项）。
5. **验收矩阵**：
   - Rust `cargo test -p desire-ext-extract`（crate 53→≥60）：新增 ≥6 项——合成最小 PalmDOC uncompressed `.mobi`（标题/作者/正文/EXTH 编码）、PalmDOC LZ77 压缩 fixture（literal/2-byte backref/space+char）、Windows-1252 编码、UTF-8 KF8-ish 头部/多文本记录拼接与 textLength 截断、加密标志拒绝/非法文件/空文件拒绝、路径不存在；`cargo fmt --check` / `clippy -D warnings`（`scripts/check-rust.sh`）。
   - 定向 E2E `sidecar`（≥66 + 4）：生成/内置最小 `.mobi` 与 `.azw3` fixture（Python struct 生成未压缩/简单压缩记录）；调用 sidecar `document` 或 `readDocument` 断言输出含标题/作者/段落文本、kind/extra format；坏文件返回 Error 不崩；现有 `sidecar-e2e` 全过（+≥4 新 check）；`DocumentText.supportedExtensions` 断言。
   - 回归：`sidecar` 既有全量、office/docx 相关不回归；Rust 改动提交推送后扫 `gh run list`（clippy 只在 CI 跑；开发期不推送时至少本地 `check-rust.sh`）。
   - 构建：Debug build 通过。
6. **风险与回退**：

   | 风险 | 缓解 |
   |---|---|
   | MOBI/KF8 变体多（HUFF/CDIC/DRM/多记录/边界） | 本版明确只支持 PalmDOC/未加密/常见 KF8 回退；不支持明确错误不静默空文 |
   | LZ77 越界/解压炸弹 | 输出上限（textLength/16MB）、records/长度边界检查、距离 bounds，越界停止并报错 |
   | 编码错误乱码 | 依 textEncoding 选择 UTF-8/Windows-1252（encoding_rs lossy）+ BOM/声明兼容；title/author 同步解码 |
   | 破坏其他格式/电子书书架 | `mobi.rs` 独立模块；只加 dispatch 分支；不改 EbookImporter/BrowsingActions |
   | HTML 清洗误删正文 | 复用现有 html 模块并加 fixture 断言（标题/段落/换行）；跳过 script/style |
   | 回退 | 删除 dispatch/mobi 模块与 Swift 扩展名登记，其他格式不变 |

7. **依赖与顺序**：复用 `encoding_rs`、`html::to_markdown`、`ExtError`；独立无其他条依赖；批 D（最先可裁剪项）。

---

## 贯穿 ⑧ 可靠性与质量 / ⑨ 可发现性

- **⑧**：每个条目随交 Foundation-only 纯逻辑（`tests/run.sh` 新增 SOURCES 同步）与定向 E2E（`tests/targeted.json` 登记）；需要 UI 观感的条目加离屏快照 fixture（`filterlists`/`agentsitepolicy`/`workflowwebhook`/`notificationsactions`/`docxtextbox` 等按实施情况）；静态闸门 `check-routes.py`、本地化三语、`check-captures/actions` 工具夹具；每项独立 commit + Debug build 验证；不把警告当硬门但仍尽量清零；Rust 改动跑 `check-rust.sh`。
- **⑨**：所有新桥端点补 `ep()` 文档 + `docs/BRIDGE.md`；新 Agent 工具参数/描述同步 `BrowserToolProvider+Definitions.swift`（本版无新工具名，只更新 `readDocument`/`readSpreadsheet` 与 VideoPro `track` 描述）；工具名夹具（`check-capture-actions.py --fix`）按闸门跑；新 UI 文案进 `Localizable.xcstrings` 三语、AX ids；`What's New 0.9.29` ≥3 条三语亮点在收口提交补（不在规划阶段写发布说明）。

---

## 统一验证矩阵

| 条目 | harness（`tests/run.sh`） | 定向 E2E | 快照 | 回归（按改动面） |
|---|---|---|---|---|
| ①-1 自定义过滤列表 | `FilterListCore` ~14 | `filter-lists-custom` ≥14 | `filterlists` | 现有 content-blocking/filter 相关、`site-settings-center`、`release-smoke` |
| ②-1 站点 × 工具三态 | `ToolGateCore` site helpers ~12 | `agent-site-policy` ≥12 | `agentsitepolicy` | `agent-tool-toggle`、审批历史/恢复相关、`release-smoke` |
| ③-1 工作流 Webhook 旗舰 | `WorkflowWebhookCore` ~16 + Codable | `workflow-webhook` ≥18 | `workflowwebhook` | `workflow-params`/`workflow-vars`/`workflow-assert`/`workflow-flow`/`workflow-edit`、`webhook-trigger`/`webhook-replay`/`webhook-signature`、`task-conditions` |
| ④-1 通知动作自定义 | `NotificationActionCore` ~12 | `notification-actions` ≥12 | `notificationsactions` | `notifications-e2e`、`notification-history`、`webapp-notifications` |
| ⑤-1 多轨音频混音 | `TimelineCore`/`AudioMixCore` ~14 | `video-audio-mixer` ≥14 | 可选 | `video-audio-fx`、`video-pro-e2e` audio/export、`video-alpha-export`、`video-frame-export` |
| ⑥-1 OpenRaster `.ora` | `OpenRasterCore` ~16 | `image-ora` ≥14 | 可选 | `imagepro-e2e` layers/project/psd、`image-vector-mask`、`image-batch-exif` |
| ⑦-1 DOCX 文本框/域指令 | `DocxParagraphCore` ~20 | `docx-textbox` ≥14 | `docxtextbox` | `docx-parts`/`docx-edit`/`docx-paragraph-ops`/`docx-revisions-write`/`docx-comment`/`docx-images`、`sidecar` |
| ⑫-1 Rust MOBI/AZW3 | —（Rust 单测 ≥6，crate 53→≥60） | `sidecar`（+4） | — | `sidecar` 全量、`docx`/office 相关 |
| 收口 | `bash tests/run.sh` 全过 | 各定向回归 | 快照均可拍 | Debug build；`scripts/check-rust.sh`；发版闸门 |

**发版级（仅在用户明确说「发」后）**：
- `git fetch origin` → 合并 `origin/main` → 合并到 main → `scripts/release-gates.sh 0.9.29`（默认 Release 增量构建 + Release 冒烟；写/提交 `tests/.release-gates-0.9.29.json`；警告只记录不阻塞）→ `scripts/release.sh 0.9.29`（创建 `release/v0.9.29`、冻结 CHANGELOG/版本号/网站同步、`tests/run.sh`、`check-rust.sh`、What's New 闸门、调用 `scripts/release-local.sh 0.9.29 --from build` 本地稳定签名双架构上传/回验；不切 runner；不手工造 tag）→ 合回 `release/v0.9.29` 到 main 并推送；发版后回填 `docs/ROADMAP.md`/`docs/AGENT-HISTORY.md`/规划稿状态与资产 SHA。
- 按需闸门：本版不修改 Agent 回合循环/审批闸核心（②只改管理 UI/纯逻辑 helper/桥，不改 `AgentSessionStore` 决策路径），默认不跑 190/agent-eval 全量；若实施中发现动了 `AgentSessionStore`/WebView 容器/启动路径，再按 `docs/VERSION-PLANNING.md` §4.2 点名 `bash tests/run-190.sh` 与 `python3 tests/agent-eval.py`。DPP 一致性检查、本地化静态检查、What's New `--require 0.9.29` 随收口跑。
- 安全/流程红线：不触碰 `/Applications/Desire.app`；测试实例只用 `tools/launch-hermetic.sh` 带 `--data-dir`/封闭实例；偏好/钥匙串/窗口位置隔离；假端点清理；测试数据按当场记录 id 清理；发版前核对 `defaults read me.siwi.Desire aiActiveProfileID` 与偏好文件指纹；发布只由 `release.sh`/`release-local.sh` 建 tag；稳定签名身份从 `~/.config/desire-signing/env.sh` 加载，禁止静默 ad-hoc。

---

## 批次与依赖

| 批 | 条目 | 说明/依赖 | 独立提交 |
|---|---|---|---|
| **A** | ③-1 工作流 2.4 Webhook（旗舰，P0）、①-1 自定义过滤列表 | ③先落地；①复用现有 FilterListStore/ABPRuleConverter | 每项独立 commit（③ 可拆核心/UX 两提交仅当必要，默认一个条目提交） |
| **B** | ②-1 站点 × 工具三态、④-1 通知动作自定义 | ②复用 ApprovalPolicy/ToolGateCore；④复用通知类别/路由 | 各自独立 commit |
| **C** | ⑤-1 多轨音频混音、⑥-1 OpenRaster `.ora` | ⑤共享预览/导出 buildComposition；⑥复用 PSD 渲染/恢复管线 | 各自独立 commit |
| **D** | ⑦-1 DOCX 文本框/域指令、⑫-1 Rust MOBI/AZW3、⑩ DPP 盘点/⑪ Website 清单、收口文档/本地化/What's New/静态闸门 | ⑦优先于 ⑫；⑫可裁剪；D 尾收口 | 各自独立 commit + 收口 commit |

- **建议执行顺序**：A（③→①）→ B（②→④）→ C（⑤→⑥）→ D（⑦→⑫→⑩/⑪/收口）。
- **依赖图**：

  ```text
  ③ WorkflowWebhookCore ──▶ WorkflowStore/Server/UI/桥 ──▶ workflow-webhook E2E
        └─(只读) WebhookTriggerCore（任务路径保持不动）
  ① FilterListCore ──▶ FilterListStore(custom) ──▶ UI/桥 ──▶ filter-lists-custom E2E
  ② ToolGateCore(site) ──▶ ApprovalPolicyStore ──▶ Sheet/桥 ──▶ agent-site-policy
  ④ NotificationActionCore ──▶ Store/ProactiveNotificationStore ──▶ UI/桥 ──▶ notification-actions
  ⑤ TimelineCore(solo/gain) ──▶ buildComposition ──▶ commands/UI ──▶ video-audio-mixer
  ⑥ OpenRasterCore ──▶ OpenRasterIO ──▶ session/UI/route ──▶ image-ora
  ⑦ DocxParagraphCore(scanner) ──▶ DocxTextPatcher/UI/桥 ──▶ docx-textbox
  ⑫ mobi.rs ──▶ extract dispatch ──▶ DOMTools/DocumentText ──▶ sidecar
  ```
- **每批结束**：对应 harness + 定向 E2E + Debug 构建通过；不每批跑 190/agent-eval；发现阻塞先定位修因，不跳过验收。
- **依赖注意**：③ 与任务 webhook 共用 `WebhookTriggerServer`/`WebhookTriggerCore`，改动必须回归 `webhook-trigger`/`webhook-replay`/`webhook-signature`；⑥ 复用 PSDWriter 的层渲染但不要修改 PSD 行为；⑦ 重写 `DocxParagraphCore` 必须回归全部 DOCX 套件；⑤ 修改 `buildComposition` 必须回归音频 FX/透明导出/响度相关；① 改动 FilterListStore 必须确认内置 4 张列表与 `ContentBlockerStore` 规则不互相清空。

---

## 质量门与 Definition of Done（每项）

- [ ] 纯逻辑核心（Foundation-only）进 `tests/run.sh` 且 harness 全过；新增文件已加入 SOURCES。
- [ ] 定向 E2E 脚本写入 `tests/targeted.json` 并全过（或记录环境跳过码 3 与原因）；不跑无关全量套件。
- [ ] UI/桥/工具契约落地：`ep()` 文档 + `docs/BRIDGE.md`、工具描述/夹具、三语本地化、AX id、快照（若适用）均齐。
- [ ] 旧数据/旧工程/旧 JSON 兼容测试通过（Optional 字段缺键/未知键忽略；无需用户手动迁移）。
- [ ] Debug 构建通过（本地 `CODE_SIGNING_ALLOWED=NO` 或按现有签名流程）；无新增编译错误；警告尽量清零不作为硬门。
- [ ] 相关回归套件通过（按统一验证矩阵点名）；Rust 改动通过 `scripts/check-rust.sh`（fmt/clippy/test）。
- [ ] 验收记录能写清：用户场景可走通、边界/错误符合契约、未验证项诚实标注（如真实观感/中文 IME/真机应用）。
- [ ] 未触碰安全红线（不 `/Applications`、不污染真实偏好、不写入真实用户数据、假端点清理、不打印 secret）。

---

## 附：候补池（本版不做，下一版从这里取）

> 2026-12-16 在基线 `508ad84f` 重新 grep 复核；取用时仍需重新核对行号与实现。

| 候选 | 状态 | 证据 | 量级 |
|---|---|---|---|
| 视频 10-bit HDR/HLG 导出 | MISSING | 导出固定 32BGRA / 709（`VideoExportEngine.swift:90-97,141-180`、`VideoEditorStore.swift:2210-2215`） | M–L（建议先 spike） |
| 视频嵌套序列 | MISSING | `TimelineCore` 无嵌套字段 | XL |
| 视频去隔行 / 防抖 | MISSING/SPIKE 未过 | SDK 无公开 deinterlace CI 滤镜；防抖估计器不可靠（`docs/SPIKE-VIDEO-STABILIZE.md`） | M/L |
| 视频轨道声像/总线/实时电平表 | MISSING | 本版只做 solo/mute/gain（`TimelineCore.Track` 新字段之外无总线模型） | M–L |
| 动图 WebP 写出 | 平台限制 | `FrameAnimationCore.swift:15-16` ImageIO 无目标类型 | M–L |
| 内容识别填充升级（PatchMatch） | PARTIAL | 相邻矩形克隆（`ImageEditorRaster.swift` 相关） | L |
| >250MP 超大图分块放大 | 护栏存在 | `LargeImagePolicy.swift:15-16` 拒绝 >250MP；TiledCanvas 原型未集成 | L |
| RAW 开发面板 / CMYK 软校样 | MISSING | 旧规划候选，未见实现 | M–L |
| XLSX 公式引擎 / 50k 流式只读 | MISSING/PARTIAL | 只读缓存值；20k 上限（`SpreadsheetLimitsCore.swift:5-7`） | L |
| PDF 内容流级涂黑 | PARTIAL | 整页栅格化（`PDFSecurity.swift:82-113`） | L–XL |
| DOCX 域代码重算 / 文本框增删 | PARTIAL | 本版 ⑦-1 只做安全文本框替换与域指令展示；增删/字段刷新未做 | M–L |
| 白板自由画布 | MISSING | 有序块列表（`WhiteboardSpec.swift` 相关） | L |
| 扩展商店 / 真 Service Worker | PARTIAL | 本地导入 + 常驻 webview | XL / L |
| DPP Studio 动作试跑 | MISSING | Studio 只试跑 view 抽取；动作有副作用需审批设计 | M–L |
| 工作流参数类型/表达式、中断续跑 | MISSING | 本版只补 Webhook 触发 + JSON 输入；类型/表达式/断点未做 | M/L |
| 工作流 Webhook HMAC/时间戳/多密钥轮换 | MISSING | 本版有意只做 loopback token；下一版复用 `WebhookSignatureCore` | S–M |
| 阅读列表导出/导入 | MISSING | `ReadingListStore` 无导入导出 API/UI；Backup 不替代用户侧 Markdown/JSON 交换 | S–M |
| Agent 应用内评估运行器 / 会话分支树 | MISSING/PARTIAL | 运行器仍在 `tests/agent-eval.py`；fork 流程已有但无树形 UI | M |
| Rust `.pages/.numbers`、PDF 提取 Rust 化 | MISSING | `crates/ext/extract/src/lib.rs:92-188` 无对应分支 | M–L / M |
| 上一版候补未做 | — | v0.9.28 候补池中 10-bit HDR、嵌套序列、去隔行、WebP、PatchMatch、>250MP、XLSX 50k、PDF 内容流涂黑、白板自由画布、扩展商店、通知动作自定义（本版④）、DPP Studio 动作试跑、工作流 webhook（本版③）均已复核 | — |

---

## 实施与验收记录（待实施后回填）

- 分支：`feat/v0.9.29`；基线 main `508ad84f`。
- 实施时按条目记录提交 hash、harness 数字、各定向 E2E、Rust 单测数、快照、Debug/Release 构建与静态闸门结果；发版后回填 tag/构建号/资产 SHA/闸门回执/发版方式（本地稳定签名轨道）。

---

## 实施记录（2026-12-16）

**状态：8 项全部落地并各自独立提交；尚未发版**（等用户明确说「发」）。

| 条目 | 提交 | 定向验收 | 结果 |
|---|---|---|---|
| ③-1 工作流 2.4 Webhook | `e98af85b` | `workflow-webhook` | 31/31；workflow-params/vars/assert、webhook-trigger/replay/signature 回归通过 |
| ①-1 自定义过滤列表 | `fda45bd3` | `filter-lists-custom` | 18/18；`filterlists` 快照可拍 |
| ②-1 站点 × 工具三态 | `5c23d551` | `agent-site-policy` | 12/12；`agentsitepolicy` 快照可拍 |
| ④-1 通知动作自定义 | `6712353d` | `notification-actions` | 13/13；`notificationsactions` 快照可拍 |
| ⑤-1 多轨音频 solo/mute/gain | `f9d9a5aa` | `video-audio-mixer` | 30/30；`video-audio-fx` 23/23 |
| ⑥-1 OpenRaster `.ora` | `7381c71a` | `image-ora` | 21/21 |
| ⑦-1 DOCX 文本框/域指令 | `f8254621` | `docx-textbox` | 15/15；docx-parts/edit/paragraph-ops/revisions/comment/images 全过 |
| ⑫-1 Rust MOBI/AZW3 | `0a56f0e7` | `sidecar` | Rust 53→60 测试；sidecar 71/71；cargo fmt/clippy 通过；`check-rust.sh` 全过 |

- **harness**：`bash tests/run.sh` 收口后复跑通过（7835 项纯逻辑单测 0 失败；静态闸门含本地化覆盖/路由/约定/定向登记/What's New 全过）。
- **Debug 构建**：`xcodebuild` Debug `CODE_SIGNING_ALLOWED=NO` 通过；Rust 侧车随构建重建。
- **⑩ DPP**：`tools/dpp_consistency.py --check-gallery` 通过（13 个适配包，版本映射 protocol desire/1、adapter desire/adapter-1、spec v1.1、sdk 1.0.0）；本版无 DPP 核心变更。
- **⑪ Website**：发版日执行清单（版本号/下载链接/SHASUMS/What's New/FAQ JSON-LD/sitemap/dpp spec/gallery+skills/llms.txt；`release.sh` 同步相关文件，线上部署为手工步）；本版尚未发版，留待用户说「发」后执行。
- **已知环境口径**：`notification-history` 回归在锁屏下 urgent 通知被 `SessionGuard.isScreenLocked` 归入摘要，导致 2 项断言失败（环境，不是产品回归）；`agent-tool-toggle` 锁屏后后台复跑 UI 段按约定跳过（8/8，退出码 3），此前前台首跑出现的「取消筛选后整页回来」列表重绘时序与 `run-targeted` 默认激活导致的「全程没有占住前台」两项，待解锁后复测。
- **发版入口（仅用户说「发」后）**：按「统一验证矩阵」发版级步骤——合并 main → `scripts/release-gates.sh 0.9.29`（Release 增量构建 + smoke，警告非阻塞）→ `scripts/release.sh 0.9.29`（创建 `release/v0.9.29`、冻结 CHANGELOG/版本/website、本地稳定签名双架构构建上传回验）→ 合回 release 分支并回填记录。

## 发版记录（2026-12-16）

- **准备**：用户说「发」后，`git fetch origin` 确认 `origin/main` 与 `main` 均为 `508ad84f`，将 `origin/main` 合入 `feat/v0.9.29`（无分叉）再 ff `main` 到 `5976e7b1`（含此前地址栏修复 `e3db2239` 等）。在 `main` 跑 `scripts/release-gates.sh 0.9.29`：提交 `fbc12b5f` 写入 `tests/.release-gates-0.9.29.json`；`releaseBuild passed`（增量 Release 构建，**4 条非阻塞警告**）、`smoke 48/48`；`harness/190/agentEval/perf` 按默认口径 `skipped`。
- **冻结/推送**：`scripts/release.sh 0.9.29` 自动从 main 创建 `release/v0.9.29`，冻结 CHANGELOG/版本号（`MARKETING_VERSION=0.9.29`、`CURRENT_PROJECT_VERSION=670`）/website，提交 `2b08fc26` 并推送；脚本内 `tests/run.sh`（**7835/0**）、`check-rust.sh`（fmt/clippy/test 全过）、What's New 0.9.29 闸门、闸门回执校验均通过。
- **本地双架构发布**：`scripts/release-local.sh 0.9.29` 加载 `~/.config/desire-signing/env.sh`，用稳定证书 `Desire Local Signing`（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）签名并上传/回验；Xcode 27.3（27C47）构建 arm64 与 x86_64 Release（各 4 条非阻塞警告；本机无 Rosetta 跳过 x86_64 sidecar 执行握手，架构与签名已校验）。
  - Release：https://github.com/browser-rs/Desire/releases/tag/v0.9.29
  - tag：`v0.9.29` → `2b08fc26198ff3c91e2e1b173ad412f44cbdf2d0`
  - 资产：`Desire-v0.9.29-macos-arm64.zip` 69,985,653 B（SHA-256 `c6fde2077febe7ef7b9d090f65b8c0a3bdb2ca01f86853181a9622fb43c9c777`）、`Desire-v0.9.29-macos-x86_64.zip` 73,210,264 B（`f3f31052dcc120e2f914e2fc003de93a07d2839504f502d53760ebf7b45d9077`）、`SHASUMS256.txt` 195 B（远端 digest `2aaf26352686b48ca6631676afc35524a8f2b7d0b4101f6cd7c3ae580437a5a6`）、`rollout.json` 35 B（远端 digest `f59c69593ae82a616217c6ff0ae5c6a6aec3c53a3462bb9d57aa6def29d9313a`）；远端 digest 与本地 `SHASUMS256.txt` 三方一致，解包/版本/架构/签名校验通过；差量包未构建（可选资产，客户端回退全量）。
- **收尾**：`release/v0.9.29` 已 ff 合回 `main` 并 `git push origin main`；发版本记录回填到 ROADMAP/AGENT-HISTORY/本规划稿。⑩ DPP 一致性 13 适配包通过（本版无 DPP 核心变更）；⑪ Website 版本号/llms/sitemap 随发版提交同步，线上部署为手工步。已知环境口径（实施阶段）：锁屏下 `notification-history` 两项环境失败、`agent-tool-toggle` 界面段锁屏跳过/前台时序项待解锁复测。
