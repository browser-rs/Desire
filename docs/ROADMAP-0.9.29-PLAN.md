# v0.9.29 规划稿（2026-12-16）—— 管得细 · 串得活 · 交得出

> **状态**：规划中（待用户确认/「按默认开始」）；**分支**：`feat/v0.9.29`（从 main `508ad84f` 切出；开发期只提交不推送）。
> **基线**：当前 main `508ad84f`（已含 v0.9.28 之后的地址栏、悬浮球、原生窗口 tabbing 修复提交；工作区干净）；上一发版 tag `v0.9.28` → `3f332630` / 构建 **669**（2026-12-16 本地双架构稳定签名发布）。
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
3. **③-1 工作流 Webhook**：只监听回环 `127.0.0.1`，沿用任务 webhook 的随机 32 hex token 模型（token 存 `Workflow.webhook`，旧文件缺键安全）；路径 **`/workflow-hook/<token>`**，POST，body ≤16 KB；请求体是扁平 JSON 对象，键 = 工作流非敏感输入名，值仅接受 string/number/bool（number/bool 规范转字符串；null/数组/对象拒绝）；空 body 用声明默认值；未知键、缺 required、超长值 → 400；敏感步骤/敏感输入/跨标签步骤（openTab/switchTab/closeTab）禁止启用与运行（启用 400/运行 422），但 required 非敏感输入**允许**由 payload 提供（不要求有默认值）；离屏回放复用 `WorkflowScheduledRunner`/`WorkflowPlayer`，记录 trigger=`webhook`；响应 `202 {"ok":true,"accepted":true,"workflowID":"…"}` 后异步运行；token/body/输入值不写日志/历史/运行记录；**本版不做 HMAC/时间戳**（统一模型留待下一版复用 `WebhookSignatureCore`，已在开放问题确认）。
4. **④-1 通知动作**：只做「按类别显示/隐藏已有动作按钮」四类（DOWNLOAD_COMPLETE / JOB_COMPLETE / SCHEDULED_TASK_FAILED / EXPLAINER_BATCH_COMPLETE）；默认全开；隐藏只影响新通知横幅/弹窗上显示的动作，**不改变 `NotificationRouter` 对已知 actionID 的路由和旧通知点击**；允许某类别隐藏到 0 个动作（点击通知体仍按原默认路径激活/打开）；持久化键 `notificationActions.hidden`（可选字典，缺失/损坏回退全开）；配置变化立即 `setNotificationCategories` 重建四类（不重复/不丢类别）。
5. **⑤-1 音频混音**：`Track.solo: Bool?`、`Track.gainDB: Double?`（Optional + 旧文件缺键 nil=0）；增益范围 -60…+12 dB（默认 0，非法钳制）；**solo 激活时仅 solo 轨可闻（solo 覆盖该轨 mute；非 solo 轨无论 mute 都静音）**；无 solo 时沿用 mute 语义；本版明确把视频轨**内嵌伴音**也纳入 mute/solo/轨道增益（行为扩展，旧工程中视频轨 muted 字段此前无 UI 写入）；轨道增益乘在片段音量/包络/闪避/音频 FX 之后（线性相乘，作用于预览与导出共用的 `buildComposition`）；不可闻轨不插入音频片段/混音参数以保证真正静音；一次操作一步 undo。
6. **⑥-1 OpenRaster**：实现 ORA 0.0.3 的常用子集：`mimetype`、`stack.xml`、`data/*.png`、`mergedimage.png`；导出时图层按画布渲染（复用 `renderedLayerForPSD`，保留独立图层 PNG）、x/y=0、保留 name/visibility/opacity/blend/组层级；调整层跳过并计数；文本/形状/蒙版/矢量蒙版按渲染结果烘焙为像素层；混合模式映射到 `svg:*`（覆盖 common 16 种，无法映射回落 `svg:normal` 并计入警告）；导入支持读取 stack.xml 的 layer/group、x/y 偏移（映射 layer.offset）、opacity、visibility、blend（未知回落 normal），路径必须为 `data/...` 相对安全路径，拒绝 `..`/绝对路径/非 PNG；最大图层 100/嵌套 8；保留像素往返，不承诺矢量/调整层/文字对象可编辑；写目标已存在时先留 `.ora.bak`，失败不留半成品。
7. **⑦-1 DOCX 文本框/域指令**：只允许**纯文本安全文本框段落**（无 field/sdt/revision/hyperlink/drawing/tab/br/footnote 等）直接替换文字（保留首个 run 格式，`.docx.bak` + zip 校验）；外层含文本框的锚点段落保持只读（reason 标注 `text box`/`text box anchor`），不误改 drawing 结构；域代码段落继续只读，但新增 `fieldInstruction`（拼接 `w:instrText`，XML 解码，≤200 字）在桥/UI 展示；不做域重算、不做文本框插入/删除、`trackChanges:true` 时文本框编辑跳过（不伪造 tracked run）。
8. **⑫-1 Rust MOBI/AZW3**：纯 Rust 只读解析 PalmDOC/MOBI（`.mobi/.azw/.azw3`）：PalmDB 记录表、PalmDOC 解压（compression 1/2；HUFF/CDIC 与 DRM 加密明确报错）、MOBI header/EXTH 标题作者、编码（UTF-8/Windows-1252 经 `encoding_rs`）、HTML 标记复用 `html::to_markdown`；KF8 优先取正文段并标注 `format`，解析不了的 KF8 变体报清晰错误而不是静默空文；只接 `readDocument`（及附件取文）不改编电子书书架；章节级导入留候补。

**开放问题（均已给出建议默认，用户不否决即按默认）**：
- Q1 ①-1 自定义过滤列表是否允许本地文件导入？建议允许（复制到 app data，重导入需选文件；URL 订阅仍自动更新）。
- Q2 ②-1 是否允许在能力页给 dangerous 工具添加站点 allow？建议**允许但沿用现有 policy 语义 + 风险提示**（显式用户授权；不去突破 `forceConfirm`/审批前置）；若用户希望禁止可改为仅允许 deny/ask。
- Q3 ③-1 本版工作流 webhook 是否要带 HMAC/时间戳？建议**本版只做 token + 回环**（复用 `WebhookTriggerCore` 风格），下一版统一接入 `WebhookSignatureCore` 轮换；如果要求与任务 webhook 同等级签名，需增加 ~1 天并把本项升为 M–L。
- Q4 ④-1 是否允许某类别隐藏全部动作？建议允许（点击通知体仍工作），UI 显示“无快捷按钮”。
- Q5 ⑤-1 是否本版也做轨道声像/总线？建议不做，仅 solo/mute/增益，避免把混音台扩成新子系统。
- Q6 ⑦-1 域指令是否只读展示即可？建议是（重算页码/目录需排版引擎，明确不承诺）。
- Q7 ⑫-1 是否要求电子书书架直接原生导入 MOBI/AZW3？建议不要求（只做 `readDocument` 原生提取，书架继续 Calibre/转换后 EPUB），避免引入章节/DRM 兼容雷区。

---

## ① 浏览器基础

### ①-1 内容拦截：自定义过滤列表（URL 订阅 + 本地 ABP 导入）【P1】

1. **用户场景**：用户想加一份地区/行业专用 ABP 列表（如公司内网规则、AdGuard 其他语言列表），或把本地 `.txt` 规则导进 Desire；现在只能开关内置 4 张列表，无法添加自己的列表、刷新或删除。
2. **现状依据**：
   - `FilterListStore.swift:17-35` `ListState`（id/name/subtitle/sourceURL/mirrorURLs/isEnabled/lastUpdated/ruleCount/isUpdating/errorText）；`:39-61` 唯一列表来源是 `private let definitions` 硬编码 4 张（EasyList China / EasyList / Annoyances / uBlock Quick-Fixes）；`:145-157` `apply` 只把 `lists` 中 enabled 的编译结果挂到控制器的 `WKUserContentController`；`:157-175` `setEnabled`/`refresh` 仅按已有 `lists` 查；`:204-270` `updateList` 只认 `sourceURL + mirrorURLs`；`PrivacySettingsSection.swift:639-690` 只列出 `store.lists` 开关与“立即更新全部”。
   - 可复用：`ABPRuleConverter.swift:22-120`（ABP→content blocker JSON，60k 上限、隐藏/网络规则/异常后置）；`FilterListStore.swift:275-430`（`removeStoredList`/`attempt`/`sanitize`/`compile`/`install`/`addEverywhere`/`removeEverywhere`，按 id 选择性增删，不触碰 ContentBlockerStore 规则）；`rawFileURL(_:)` 已有 `filters/<id>.txt` 缓存。
   - 桥：`AutomationServer.swift:960-963` 只有 `GET /filters`、`POST /filters/probe`、`POST /filters/refresh`；`AutomationServer+Jobs.swift:1189-1270` 的 `filterLists()` 行不含 custom/kind 信息，也无新增/删除/切换端点；`GET /filters` 的 `source` 字段假设 `sourceURL` 必有。
   - 状态：转换/编译/选择性注册 **EXISTS**；自定义列表管理（持久化/拉取/导入/UI/桥）**MISSING**。
3. **设计契约**：
   - **纯逻辑 `FilterListCore.swift`（Foundation-only，进 harness）**：
     - `SourceKind: String { url, local }`；`CustomDefinition: Codable, Equatable, Sendable { id: String, name: String, kind: SourceKind, url: String?, fileName: String? }`（id 形如 `custom-<32 hex / uuid>`，校验只允许 `[a-z0-9-]`）。
     - `validateName(_:) -> Result<String, Failure>`：trim 后 1…60 字，去控制字符；空/超长拒绝。
     - `validateURL(_:) -> Result<URL, Failure>`：仅 `http`/`https`、host 非空、无 user/password、长度 ≤2048、无空白字符；允许 `127.0.0.1/localhost`（E2E/内网自建规则源）；拒绝 `file:`/`javascript:`/空。
     - `validateLocalImport(text: Data, fileName:) -> Result<String, Failure>`：≤5 MB、非空 UTF-8（含 BOM 容忍；失败尝试 UTF-16 LE/BE 有 BOM）、头部非 `<!doctype html`/`<html`（防止误选网页）；空规则/全注释允许但编译后会报 no rules 错误（明确失败文案）。
     - `defaultName(for url or fileName)`：取 host 或去扩展名，截断 60；`customID()` 生成；`sanitizedCacheFileName(id)` 校验。
     - `kind` 映射与 bridge 行 dictionary 构造 helper（便于 harness/桥同源）。
   - **Store `FilterListStore`**：
     - 持久化 `customDefinitions: [CustomDefinition]` 到 DiskStore key `filterLists.custom`（旧键缺失/解码失败 → 空，不破坏内置列表）；启动时 `load()` 先读 metas 再合并 `definitions + customDefinitions` 构造 `lists`；`metas[id]` 继续做所有列表的 enabled/lastUpdated/ruleCount（自定义新列表默认 enabled=true）。
     - `ListState` 增加 `kind: FilterListCore.SourceKind?` / `isCustom: Bool`（内置为 nil/false，兼容旧构造）；`sourceURL` 保持可为 `URL(fileURLWithPath: rawFileURL)` 给本地列表（避免改一堆可选）；`updateList` 分支：`kind == .local` 时直接读 `rawFileURL(id)` 文本（不联网、不做镜像），`kind == .url` 或内置走原 `fetchAndCompile` 流程；`refresh(id:force:)` 对本地列表允许强制重编译（无缓存时任何调用都编译）；`updateIfNeeded()` 只对 enabled 且非 local 的 stale 列表自动刷新。
     - 新 API：
       - `@discardableResult func addCustomList(name: String?, url: URL) async -> FilterListCore.AddResult`：校验 name/url；生成 id；追加 definition+ListState（isUpdating=true, enabled=true）→ `saveCustom()`；调用 `fetchAndCompile`/`install`（失败设置 errorText，保留行可重试）；返回 `(id, ruleCount?, error?)`。
       - `@discardableResult func importCustomList(name: String?, text: Data, fileName: String) async -> FilterListCore.AddResult`：校验文本；id；写 `rawFileURL(id)`（原子写）；追加 type=.local；`compile(id:abp:)` + `install`；失败也保留定义与 raw 文件（可重试）并在 errorText 说明。
       - `func removeCustomList(id:) -> Bool`：只对 custom 定义有效（built-in 拒绝）；`removeEverywhere(id:)` + `await removeStoredList(ruleListIdentifier(id))` + 删除 raw 文件 + 移除 customDefinitions/metas/lists + 保存；不调用全局清理。
       - `func toggleEnabled(id:enabled:)` 供桥使用（内部调已有 `setEnabled`）；`func listSnapshotRow(_:)` 输出统一 JSON 行。
     - 保持 `rawFileURL` 创建 `filters` 目录；所有写入 `.partial`/原子写；不改内置 `definitions` 与默认开关。
   - **UI `PrivacySettingsSection.FilterListsSection`**：
     - 标题下 HStack 增加 `Add Filter List` 菜单：`From URL…` 打开 `AddCustomFilterURLSheet`（Name 可选、URL 必填、错误内联、Add 调 store.addCustomList via Task + sheet loading）；`Import File…` 用 `NSOpenPanel`（`txt`/`abp`，多选可选；每个读取后 `importCustomList`，名称默认文件名）；AX id `filters.add`、sheet 内 `filters.add.name` / `filters.add.url` / `filters.add.confirm`。
     - `ForEach(store.lists)` 行：自定义行显示来源徽标（URL / Local）和删除按钮（`trash`，`filters.custom.delete.<id>`，确认可省略？为避免误删保留直接删但要可恢复？列表可重新加；打算用无确认删除按钮+提示；或 confirmationDialog；plan 写确认 dialog 更稳）；内置行不变；更新全部仍对 enabled 所有列表（本地走重编译，文案保持并显示进度/错误）。
   - **桥**：
     - `GET /filters` 每行加 `custom: Bool`、`kind: "builtin"|"url"|"local"`、`source`（本地为缓存文件路径或原始文件名字段；URL 为 URL）；保留原字段 `id/name/enabled/updating/source/lastUpdated/ruleCount/error` 向后兼容。
     - `POST /filters/custom`：params `{name?:string, url?:string, path?:string, abp?:string}`，三选一（url/path/abp），校验互斥与必要参数；`path` 读取本地文件（≤5MB，展开 `~`）；成功返回 `{ok:true, id, name, kind, ruleCount?, error?}`（编译失败也返回 `ok:true` + `error` 表示定义已落库可重试？为清晰：定义创建并尝试编译，返回 `ok:true` 创建成功，带 `compiled: Bool`/`error?`；校验失败返回 `{ok:false,error:"..."}`）。
     - `POST /filters/custom/remove` `{id:string}` → `{ok:true,removed:true}` 或 `{ok:false,error:"..."}`（built-in 拒绝）。
     - `POST /filters/toggle` `{id:string, enabled:bool}` → `{ok:true,id,enabled}`（补桥开关缺口）。
     - `POST /filters/probe`、`/filters/refresh` 保留；`ep()` 更新 `/filters` 描述并新增三个端点；`docs/BRIDGE.md` 同步。
   - **快照**：`filterlists` 离屏快照（`FilterListsSection` fixture：内置 + 一条 URL 自定义 + 一条 Local 自定义，含 Add 菜单/删除按钮）。
4. **实现拆解**：`FilterListCore.swift`（纯逻辑，加 `tests/run.sh` SOURCES）→ `FilterListStore` 自定义定义/加载/添加/导入/移除/刷新分支 → `FilterListsSection` + `AddCustomFilterURLSheet` + 本地化 → `AutomationServer+Jobs` 桥与 `ep()` 文档 → `AutomationServer` 快照 fixture → 文档/记忆。
5. **验收矩阵**：
   - harness（`tests/main.swift`）：`FilterListCore` 名称/URL（http/https、userinfo 拒绝、空白/超长、localhost 允许）/本地导入（大小/HTML 拒绝/UTF-16 BOM）/ID 生成与安全字符/defaultName/JSON 行编码约 14 项；确认 `FilterListCore` 不依赖 WebKit。
   - 定向 E2E `filter-lists-custom`（≥14）：
     - 本地 HTTP fixture server：`GET /rules.txt` 返回 ABP（`##.ad-box` 隐藏 + `||127.0.0.1/blocked.png$image` 拦截）；`GET /page` 含 `<div class="ad-box">AD</div><img id="pic" src="/blocked.png">`；
     - 初始 `/filters` 包含 4 张内置列表；添加非法 URL / 空名 / HTML 文件均被拒且列表数量不变；
     - `POST /filters/custom {name,url}` → 返回 id、compiled true、ruleCount>0；`GET /filters` 行 `custom=true, kind="url"` 且 enabled；
     - 打开 fixture 页：`.ad-box` computed display 为 none、把图片 src 换成 `/blocked.png` 后加载失败/不呈现（通过 `fetch` 或 img onerror 标记断言）；关闭该列表（`/filters/toggle`）刷新后 `.ad-box` 可见；重新开启生效；
     - 从本地路径导入 `.txt`（第二份规则 `##.local-ad`）→ `kind="local"`；fixture 页面 `.local-ad` 被隐藏；刷新本地列表不联网（fixture 提供不可达 URL 也不影响）；
     - 删除 URL 自定义列表：`GET /filters` 行消失、fixture 页规则不再生效；内置 4 张仍在；删除 built-in 被拒；
     - `filterlists` 离屏快照可拍（含自定义行）。
   - 回归：现有内容拦截/过滤（`tests/run-targeted.sh` 中 `content-blocker`/`filter` 相关项，实施时按 `--list` 点名）、`release-smoke`、`site-settings-center`（站点设置总览不受影响）。
   - 性能/构建：Debug build 通过；编译旧缓存不丢；`check-routes.py` / 本地化 / 工具夹具通过。
6. **风险与回退**：自定义列表编译失败不能影响内置列表与旧编译缓存（失败仅设置 `errorText` 保留旧 `compiled`/controller 注册）；不要用 `WKContentRuleListStore.removeAllContentRuleLists`（会清别的规则列表）；本地导入上限/HTML 检测避免把大文件或网页灌进转换器；`removeCustomList` 删编译缓存与文件失败时仍从列表移除并在错误提示（或保留行重试）；异步编译不能在主线程做 ABP 转换（复用现有 `Task.detached` + `compile`）；旧 `filterLists.meta` 缺自定义键安全。回退 = 删除自定义定义与 UI/桥分支，内置列表路径不变。
7. **依赖与顺序**：复用 `FilterListStore.updateList/compile/install/removeEverywhere` 与 `ABPRuleConverter`；无跨条依赖；批 A（在旗舰后）可独立提交。

---

## ② Agent 基础

### ②-1 工具权限「站点 × 工具」三态治理【P1】

1. **用户场景**：想对某个站点精细控制 Agent 工具——例如“在网银站点禁止 executeJS / clipboard / 自动填表，其他站点照常”“在内部系统站点总是允许 readDOM、不再每次确认”。现在能力页每个工具只有全局三态下拉，站点规则只能在每次审批卡上点“Always on *site*”或靠桥命令，且沉淀后只能在规则清单里删，不能按工具查看/新建/修改站点覆盖。
2. **现状依据**：
   - 模型/解析：`ApprovalPolicy.swift:7-79` 注释明确「工具 × 站点」host 规则优先，`effectiveRule(in:toolName:host:)` 先找 `host == site` 的规则（`last(where:)`），再回落全局（`host == nil`）；`ApprovalPolicy` 字段 id/toolName/host/decision/createdAt/suspendedDecision，可选解码安全（`:26-42`）。
   - Store：`ApprovalPolicyStore.swift:36-44` `decision/rule` 只读查询；`:46-65` `addRule(toolName:decision:host:)` 已支持 host upsert；`:67-80` `removeRules(toolName:host:)` 已支持按工具+站点吊销；`:102-107` `setToolMode` 更新全局规则；`:118-134` 审批历史。
   - 纯逻辑：`ToolGateCore.swift:14-40` disabled names / toggled / enabled；`:74-126` `Mode`（allow/ask/deny）、`mode(of:rules:)` 与 `settingMode(_:toolName:mode:)` **只处理全局规则**；无 site mode helpers。
   - 闸门语义：`AgentSessionStore.swift:5926-5943` deny 前置（站点 host 优先，deny 优先一切）；`:6104-6117` allow 规则（host 优先，`!forceConfirm` 才生效）；站点 `requireConfirmation`/autoOperate `:5929-5932,6024-6030`、revoked/recovered/batch 等既有路径不改。
   - UI：`AgentCapabilitiesView.swift:299-351` 每个工具只有全局三态 `toolModePicker`；`:406-460` `approvalRulesSection` 仅平铺展示所有 `approvalStore.rules` 并删除；注释 `:302` 写「站点级规则在站点弹层里单独管」但站点弹层/新建入口不存在。
   - 桥：`AutomationServer.swift:7596-7612` 暴露 `GET /approvals/policy`、`POST /approvals/policy/add|mode|remove`；`AutomationServer+AgentData.swift:2593-2624` `setApprovalMode` 只全局、`addApprovalPolicy` 支持 host decision allow/deny、`removeApprovalPolicy` 支持 host；`GET /approvals/policy` 行字段 `tool/decision/mode/host`（host 规则 mode=decision）。端点缺少 `ep()` 文档（实施时补齐）。
   - 状态：host 规则存储/解析/闸门 **EXISTS**；站点三态纯逻辑、能力页新建/编辑 UI、桥 `ask` 语义便捷端点与文档 **MISSING**。
3. **设计契约**：
   - **纯逻辑 `ToolGateCore.swift` 扩展（Foundation-only，进 harness）**：
     - `static func siteMode(of toolName: String, host: String?, rules: [ApprovalPolicy]) -> Mode`：host 归一化后为空返回 `.ask`；查找 `(toolName, host)` 最后一条规则，allow→`.allow`，deny→`.deny`，无→`.ask`（不读全局）。
     - `static func siteOverrides(of toolName: String?, rules: [ApprovalPolicy]) -> [(host: String, mode: Mode)]`：提取 host != nil 规则，按 tool 过滤（nil = 全部工具），同 `(tool,host)` 取最后一条，按 host 排序返回；用于 UI 列表/桥校验。
     - `static func settingSiteMode(_ rules: [ApprovalPolicy], toolName: String, host: String, mode: Mode) -> [ApprovalPolicy]`：trim tool，归一 host，任一为空返回原数组；`.ask` → 删除所有 `toolName == tool && host == normalizedHost` 的规则；`.allow/.deny` → 更新该 `(tool,host)` 最后一条（decision 设为对应值、`suspendedDecision = nil`），不存在则 append 新 `ApprovalPolicy(toolName:host:decision:)`；**全局（host == nil）规则绝不改动**；保留其他工具/站点规则顺序（update 不重排，append 放末尾以匹配 `last(where:)` 语义）。
     - `static func normalizedSiteHost(_:) -> String?` 复用 `ApprovalPolicy.normalizeHost` 并拒绝空串/含空白归一后为空。
   - **Store**：`ApprovalPolicyStore.setSiteMode(_ toolName: String, host: String, mode: ToolGateCore.Mode) -> ApprovalPolicy?`（或 `@discardableResult -> Bool`）：调用纯逻辑，变更则 `rules = next; saveRules()`；返回结果供桥/UI 提示；不改 `decision/for`、`addRule`/`removeRules` 既有 API；`addRule` 保持兼容。`ApprovalPolicyStore` 可加 `siteOverrides(for:)` 读模型供 UI。
   - **UI `AgentCapabilitiesView` + 新 `ToolSitePolicySheet.swift`**：
     - 每个工具行在全局三态 Picker 旁增加小按钮（site 规则数 badge，如 `siteRules.count > 0` 高亮）→ 打开 `ToolSitePolicySheet(toolName: risk:)`；AX id `agent.tool.sites.<name>`。
     - Sheet 标题 `Site Rules · <tool>` + 风险说明；Host 输入框（默认填当前活动标签 host，若可读；placeholder `example.com`；支持 localhost/IP）；三态 Picker（`Ask (follow global)` / `Always Allow` / `Deny`）；`Add / Update` 按钮（调 store.setSiteMode；`.ask` 清覆盖）；下方列出该工具现有站点覆盖（host + 模式 + 删除按钮，删除即设为 ask/移除 host 规则）；空态说明“无站点覆盖时按全局设置”；不提供修改全局规则（保留现有 Picker）；AX ids `agent.sitePolicy.sheet`、`agent.sitePolicy.host`、`agent.sitePolicy.mode`、`agent.sitePolicy.apply`、`agent.sitePolicy.delete.<host>`；本地化三语。
     - 现有 `approvalRulesSection` 保留（全部规则审计/清理）；删除 host 规则后 sheet 与清单同步刷新；不改变工具列表/搜索/开关。
   - **桥**：
     - 新增 `POST /approvals/policy/site-mode` params `{tool:string, host:string, mode:allow|ask|deny}`：校验 tool 非空、host 归一化非空、mode 合法；调 `ApprovalPolicyStore.shared.setSiteMode`；返回 `{ok:true, tool, host, mode}`；非法返回 `{ok:false,error:"..."}`（`Error: ` 前缀仅用于 Agent 工具；桥错误维持现有 `error` 字段）。
     - 保留 `GET /approvals/policy` 现有 `rules` 形状（host 规则 `mode=decision`；ask 由缺省表达）；`POST /approvals/policy/add` 保持 allow/deny 兼容；`POST /approvals/policy/remove` 保持按 host 删除；新增 `ep()` 文档（`GET/POST /approvals/policy*` 四条 + site-mode），`docs/BRIDGE.md` 同步。
   - **快照**：`agentsitepolicy` 离屏快照（sheet fixture 含一条 allow 一条 deny 站点覆盖 + 当前 host 输入）。
4. **实现拆解**：`ToolGateCore.swift` site helpers → `ApprovalPolicyStore.setSiteMode` → `ToolSitePolicySheet` + `AgentCapabilitiesView` 入口 → `AutomationServer+AgentData` / routes / `ep()` 文档 → snapshot fixture → 本地化/文档。harness 测试纯逻辑；E2E 走桥与快照。
5. **验收矩阵**：
   - harness：`ToolGateCore` 约 12 项——默认 `.ask`；host allow/deny 读回；`.ask` 仅删该 host 规则回落全局；host 规则优先于全局（与 `effectiveRule` 一致）；allow→deny 更新；重复设置幂等；大小写/尾点 host 归一；全局规则不变；多工具/多 host 隔离；`siteOverrides` 排序与末条生效；空 tool/host 不变；Codable 旧规则兼容（已有）。
   - 定向 E2E `agent-site-policy`（≥12）：
     - `GET /approvals/policy` 初始无自定义规则；设全局 `executeJS`=deny 后用 `POST /approvals/policy/site-mode {tool:"executeJS",host:"Example.COM.",mode:"allow"}` → 返回 host 归一 `example.com`；`GET` 同时保留全局 deny 行 + host allow 行；再设该 host `deny` upsert 只一行；设 `ask` 删除 host 行（全局行仍在）；`remove` 只删 host/全局按 host 语义；
     - 对第二工具设站点 deny，互相不影响；非法 mode / 空 tool / 空 host 报错且规则不变；
     - 校验 `GET /approvals/policy` 行 trip 字段；持久化在 store（桥再读一致）；
     - `agentsitepolicy` 离屏快照可拍（含站点覆盖行）。
   - 回归：`agent-tool-toggle`（v0.9.22 全局三态）、`approval-recovery` / `approvals-e2e`（按实施时 `--list` 点名现有审批相关项）、`site-settings-center`（无关但同设置域可按需）、`agent-eval --only` 不跑全量；`check-routes.py`、本地化、工具夹具。
   - 构建：Debug build 通过。
6. **风险与回退**：绝不能意外改全局三态/默认放行；`setSiteMode(.ask)` 只删 host 不删全局；host 归一化口径必须用现有函数避免 UI/桥/闸门分叉；`AgentCapabilitiesView` 新增 sheet 不得使用 `Color.accentColor` 等约定违规样式；本地化参数顺序与英文一致；危险工具站点 allow 语义沿用既有 `ApprovalPolicy`（不绕过 `forceConfirm`/审批前置等）；回退 = 移除 sheet/桥端点/helpers，既有 host 规则仍可被审批卡/桥 add/remove 使用。
7. **依赖与顺序**：复用 `ApprovalPolicy`/`ApprovalPolicyStore`/`ToolGateCore`；不修改 `AgentSessionStore` 主循环（避免引入 190 全量回归必要性）；批 B。

---

## ③ 浏览器 + Agent 融合

### ③-1 工作流 2.4：Webhook 触发（旗舰）【P0】

1. **用户场景**：用户有一条录好的站内工作流（例如“登录后打开报表页 → 填参数 → 导出/检查”），希望由自己的本地脚本、Shortcuts、CI、Obsidian 或 Home Assistant 通过一个本机 webhook 触发，不必手点 Run、也不用让 Agent 每次调用模型；触发时可以从请求 JSON 传入工作流输入参数，在离屏 webview 里无人值守跑完并写入运行历史/失败截图，敏感步骤和跨标签步骤依然禁止自动执行。
2. **现状依据**：
   - 模型：`Workflow.swift:8-26` 只有 id/name/host/startURL/createdAt/updatedAt/steps/offerOnVisit/profileID/containerID/inputs；`:29-35` `Input` 定义（name/description/defaultValue/required/sensitive）；`:145` `WorkflowRunRecord.trigger` 注释 `manual | scheduled | offscreen | tool`；无 webhook 字段。
   - 输入/预检：`WorkflowInputsCore.swift:17-189`（maxInputs 16、maxValueLength 4000、resolveInputs 拒绝未知/缺 required/超长、preflightFailure 给定时/离屏要求敏感输入=0 且 required 必须有默认值）；`WorkflowScheduledRunner.swift:12-45` 离屏 runner：敏感步骤拒绝、`inputs: [:]`、跨标签步骤拒绝；`WorkflowPlayer.swift:53-174` `run(_:values:inputs:in:trigger:host:)` 支持 inputs 解析与 `recordRun`。
   - 定时：`WorkflowPanel.swift:195-220,260-275` 只有 schedule 菜单/`scheduleWorkflow`；`AgentScheduler.swift:522-546` `scheduleWorkflow/workflowSchedule/removeWorkflowSchedule`；`WorkflowStore.swift:390-396` 删除清理 schedule/runs；无 webhook。
   - 监听器：`WebhookTriggerServer.swift:39-46` `reload()` 只检查 `AgentScheduler.shared.tasks` 中启用 webhook 任务；`:185-205` `handle` 只从任务表建 `tokens`，调用 `WebhookTriggerCore.match` 后处理 `.task`；`WebhookTriggerCore.swift:14-48` `pathPrefix="/hook/"`、`match` 返回 `.task(UUID)`、`bodyLimit=16×1024`、token 16...128 hex；`:71` `hookPath`。服务器已支持 8797/8796/8795 端口回退与回环绑定。
   - 桥：`AutomationServer.swift:515-526` 列 workflow start/stop/list/run/delete/edit/runs/clear/offer/schedules/schedule/unschedule/run-offscreen/suggestion/dismiss，无 webhook；`AutomationServer+AgentData.swift:1274-1290` `workflowRunOffscreen`、`:1301-1338` `workflowSummary`、`:1406-1460` `workflowRun`。
   - 状态：工作流运行器/输入/输入插值/预检/监听器基础 **EXISTS**；工作流 Webhook 配置、payload→inputs、监听分流、桥/UI **MISSING**。
3. **设计契约**：
   - **模型 `Workflow`（Optional 兼容旧文件）**：
     - `var webhook: Webhook? = nil`；`struct Webhook: Codable, Equatable, Sendable { var token: String; var enabled: Bool }`。
     - 旧 JSON 缺 `webhook` → nil；token 用 `WebhookTriggerCore.newToken()` 生成（32 hex），规范化校验复用 `WebhookTriggerCore.normalizedToken`；token 不在模型外落盘/日志。
     - 同步/备份/恢复自然携带 `webhook` 字段（Optional）；导入旧备份缺键安全。
   - **纯逻辑 `WorkflowWebhookCore.swift`（Foundation-only，进 harness）**：
     - 常量 `pathPrefix = "/workflow-hook/"`；`hookPath(token:) -> String`；`normalizedToken` 委托 `WebhookTriggerCore.normalizedToken`；`newToken` 委托 `WebhookTriggerCore.newToken`。
     - `preflightFailure(for workflow: Workflow) -> String?`：拒绝任一 `step.sensitive`（"webhook runs cannot fill sensitive steps — run it manually"）；拒绝任一 `input.sensitive`（"webhook runs cannot fill sensitive inputs — run it manually"）；拒绝跨标签步骤 `openTab/switchTab/closeTab`（"webhook runs cannot open or switch tabs — run it manually"）；**不要求** required 非敏感输入有默认值（payload 可提供，运行时缺 required 报 400）。
     - `enum PayloadFailure: Error, Equatable`：`notJSONObject`、`unsupportedValue(String)`、`tooManyBytes`、`valueTooLong(String)`、`unknownInput(String)`、`missingRequired(String)`（后两项可复用 `WorkflowInputsCore.Failure` 的 message）。
     - `decodePayload(_ rawBody: Data, workflow: Workflow) -> Result<[String: String], PayloadFailure>`：空 body → `[:]`；解析 JSON 顶层必须对象；每个 value：String 原样、Bool → `"true"/"false"`、Number → 判断 NSNumber bool/int/double（避免 Bool 被当数字）转字符串（整数值无 `.0`，double 用稳定格式，长度 ≤4000）；`null`/数组/嵌套对象/其他 → `.unsupportedValue(key)`；只接受 `workflow.inputs` 中声明的名字（未知键 → `.unknownInput(key)`）；随后调用 `WorkflowInputsCore.resolveInputs(inputs: workflow.inputs, provided: values)`，映射失败到 PayloadFailure（missing required / too long / unknown）并返回结果；**不**把值写入任何日志/记录。
     - `enum RouteMatch: Equatable { case workflow(UUID), notFound, methodNotAllowed, payloadTooLarge }`；`match(method:path:contentLength:tokens:)`：仅 POST；路径前缀 `/workflow-hook/` + normalized token + tokens map；contentLength > 16KB → payloadTooLarge；与任务 `/hook/` 分流互不干扰。
   - **运行器**：
     - `WorkflowScheduledRunner.run(_ workflow: Workflow, trigger: String = "scheduled", inputs: [String: String] = [:])`：
       - 预检拆分：`preflightFailure(for:trigger:)`：`scheduled`/`offscreen` 走原 `WorkflowInputsCore.preflightFailure`；`webhook` 走 `WorkflowWebhookCore.preflightFailure`；所有无人值守路径仍拒绝敏感步骤/跨标签；不通过时调用 `recordPreflightFailure`（保留已有行为）。
       - 调用 `WorkflowPlayer.run(workflow, values: [:], inputs: inputs, in: webView, trigger: trigger)`；`WorkflowPlayer` 现有输入解析和插值负责最终校验/替换；运行消息只能含输入名/长度摘要，不能含值（实施时检查 `WorkflowPlayer` 各 step message；必要时对 webhook 输入值做安全摘要）。
       - `WorkflowRunRecord.trigger` 增加 `webhook`；UI 历史直接显示；敏感值不落盘（`Workflow` 本身不保存 payload）。
     - 可选：允许 `WorkflowPlayer.run` 接受外部 `runID` 以便立即返回? 本版不必需；响应不返回 runID（接受后历史可查）；若实现成本低可回带。
   - **监听器 `WebhookTriggerServer`**：
     - `reload()` wanted：任务 webhook 启用 **或** `WorkflowStore.shared.workflows` 中存在 enabled 且 `WorkflowWebhookCore.preflightFailure == nil` 的 webhook；任一为真即监听，否则停。
     - `workflowURL(for token:) -> String?`（`baseURL + "/workflow-hook/" + token`）；保留任务 `url(for:)`。
     - `handle(...)`：先构造 `taskTokens` 与 `workflowTokens` 两张表；若 path 以 `/workflow-hook/` 开头走 `WorkflowWebhookCore.match`；否则走 `WebhookTriggerCore.match`（任务路径不变）：
       - `notFound` → 404 通用 `{"ok":false,"error":"not found"}`；`methodNotAllowed` → 405；`payloadTooLarge` → 413；
       - 找到 workflow：从 `WorkflowStore.shared.workflows` 取当前版本，若缺失/disabled/preflight 失败 → 422 `{"ok":false,"error":reason}`（不触发）；
       - `decodePayload` 失败 → 400 `{"ok":false,"error":message}`（message 不含敏感值；只含输入名/原因）；
       - 成功 → `Task { @MainActor in _ = await WorkflowScheduledRunner.run(workflow, trigger: "webhook", inputs: values) }`；立即回 202 `{"ok":true,"accepted":true,"workflowID":workflow.id.uuidString}`；`respond` 支持 202/422 reason 文本；body/headers token 不写日志；保留 body 大小上限。
     - 端口/回退复用现有；多请求并发由 Task/MainActor 串行调度，不阻塞 HTTP 读线程；运行历史记录由 `WorkflowStore.recordRun` 原子追加。
   - **Store `WorkflowStore`**：
     - `setWebhook(workflowID:enabled:) -> (ok: Bool, reason: String?)`：enable 时若 `WorkflowWebhookCore.preflightFailure != nil` 拒绝并返回 reason；否则若无 token 生成并写入 `webhook = Webhook(token:, enabled: true)`，disable 保留 token 但 enabled=false（再次启用不换 token；用户可 rotate）；touch + save + `WebhookTriggerServer.shared.reload()`。
     - `rotateWebhookToken(workflowID:)`：生成新 token（保留 enabled 状态；若曾 disabled 仍 disabled，仅换 token）；touch+save+reload；旧 token 立即失效。
     - 现有 `replaceSteps/replaceDraft/replaceInputs/insertStep/deleteStep/updateStep` 在 `touch/save` 前检查：若 `webhook?.enabled == true` 且新状态 `WorkflowWebhookCore.preflightFailure != nil`，自动把 `webhook?.enabled = false`（保留 token）并返回/记录提示（UI/bridge 下一次 summary 可见 `webhookEnabled=false`）；`delete`/`replaceAll`/`merge` 调用 `WebhookTriggerServer.shared.reload()`。
     - `remove`/`clear` 运行历史不变；`workflowSummary` 增加 `webhookEnabled: Bool`、`webhookEligible: Bool`、`webhookBlockedReason: String?`（不输出 token/URL，URL 仅由 `/workflow/webhook` 显式查询；避免列表泄漏）。
   - **UI `WorkflowPanel` + 新 `WorkflowWebhookSheet.swift`**：
     - 每行时间菜单/更多菜单（或独立链接按钮）加 `Webhook…`，AX id `workflow.webhook.<id>`。
     - Sheet 内容：标题 `Workflow Webhook · <name>`；若 `preflightFailure` 非 nil 显示只读原因（禁止开启，不生成 URL）；否则 `Enable Webhook` Toggle（`workflow.webhook.enable`）、URL 只读文本 + `Copy URL` 按钮（`workflow.webhook.copy`；从 `WebhookTriggerServer.shared.workflowURL` 取；无端口时提示稍后重试/立即 reload）、`Rotate Token` 按钮（`workflow.webhook.rotate`，提示旧 URL 立即失效）、说明文字（本机回环；POST JSON 键=输入名；敏感/跨标签不可用；值不落盘/日志）；关闭按钮。Sheet 支持离屏 fixture 快照 `workflowwebhook`（fixture workflow + 已生成 token/URL，不触发网络）。
   - **桥**：
     - `GET /workflow/webhook?id|name` → `{ok:true,id,enabled,eligible,reason?,url?}`（url 仅在 enabled 且监听时返回；未 enabled 不返回 token）。
     - `POST /workflow/webhook` params `{id?/name?, enabled?:bool, rotate?:bool}`：enable/disable/rotate 或查询；校验 workflow 存在；enable 被 preflight 拒绝时 `{ok:false,error:reason}`；disable 回 `{ok:true,id,enabled:false}`；rotate 回 `{ok:true,id,enabled,url?}`；`ep()` 文档更新 `/workflow/list` 描述 + 新增 2 条；`docs/BRIDGE.md` 同步。
     - `AutomationServer+AgentData.workflowSummary` 新字段；`workflowList` 不返回 token；`workflowRunOffscreen` 保持只允许 defaults（不改）；`workflowRun` 手动/桥仍可传非敏感 inputs/敏感 values。
   - **快照**：`workflowwebhook`（sheet 含 Enable toggle、URL、Copy、Rotate）。
4. **实现拆解**：`WorkflowWebhookCore.swift`（纯逻辑 + `tests/main.swift`）→ `Workflow` 模型/Codable/Store 方法/编辑后自动降级 → `WorkflowScheduledRunner` 输入与预检、`WorkflowPlayer` 安全消息核查 → `WebhookTriggerServer` 双路由/reload/respond → `WorkflowWebhookSheet` + `WorkflowPanel` 入口/快照 → `AutomationServer+AgentData` 桥与 `ep()` → 文档/本地化。批 A 先做旗舰（可拆 2 个 commit：核心+server，UI/桥/测试如有必要，但按惯例一个条目一个 commit 可包含全量带测试；若体量大按“实现”+“回归/文档”分提交）。
5. **验收矩阵**：
   - harness（`tests/main.swift`）：`WorkflowWebhookCore` ≥16 项——token/path 匹配、方法/大小写/query 剥离、404/413；payload 空 body、string/number/bool 转换、null/数组/对象拒绝、未知键、required 缺失、默认值填充、超长值、未知输入；preflight 拒敏感步骤/敏感输入/跨标签、允许 required 非敏感无默认、允许普通输入默认为空；`Workflow` 编解码往返与旧 JSON 缺 `webhook` 键解码为 nil。
   - 定向 E2E `workflow-webhook`（≥18）：
     - 本地 fixture page（含 `#out` 输入框/显示），通过 `/workflow/template` + `/workflow/edit replace` 建工作流：`navigate fixture` → `input #out = {{order}}` → `assert value-equals {{order}}`；配输入 `order`（required=true，非敏感）；
     - 通过桥 `POST /workflow/webhook {name, enabled:true}` → 返回 url（`http://127.0.0.1:<port>/workflow-hook/<token>`）；`GET /workflow/webhook` 回显 en/eligible；
     - Python 直接对 url POST `{"order":"ORD-29"}` → HTTP 202 `{ok:true,accepted:true}`；轮询 `/workflow/runs?name=` 直到出现 `trigger=="webhook"` 且 `ok==true`（结果 steps 3 条），且运行记录/消息/历史中不含 `ORD-29`（安全）；页面 fixture 可验证输出值（如果离屏不与用户标签共享，可通过成功断言/运行记录即可；运行记录包含 assert 成功）；
     - 空 body 触发 required 输入工作流 → 400 且 error 点名输入名、不产生新成功 run；传未知键 → 400；传对象值/数组 → 400；超 16KB body → 413；错误 token → 404；GET 方法 → 405；
     - 敏感输入（sensitive=true）工作流 enable 被拒（400/error 文案）；含 openTab 跨标签步骤 enable 被拒；已有 enabled webhook 的工作流被编辑成含敏感步骤后，再次 GET summary 为 disabled（自动降级）；重新编辑回合法可再启用；
     - `rotate` 后旧 token POST → 404，新 token → 202/运行成功；`disable` 后 POST → 404；删除 workflow 后 URL → 404（或 reload 停监听后连接失败，测试按实现断言）；
     - `workflowwebhook` 离屏快照可拍。
   - 回归：`workflow-params` 21/21、`workflow-vars` 18/18、`workflow-assert`、`workflow-flow`、`workflow-edit`、`webhook-trigger` 14/14、`webhook-replay` 25/25、`webhook-signature` 20/20、`task-conditions` 15/15（确保任务 webhook 不受分流影响）；`release-smoke` 不回归；`check-routes.py`、本地化、工具夹具、`docs/BRIDGE.md`。
   - 构建：Debug build 通过（webhook 服务器 `NWListener` 用后台串行队列；主 actor 仅处理业务）。
6. **风险与回退**：监听端口与任务 webhook 共用，reload 条件必须同时看任务与工作流且任意一方仍有启用就保持监听；port 尚未 ready 时 URL 可能暂时 nil（UI/bridge 给出提示/重试，不缓存空 URL）；工作流修改后 token 可能 dangling（自动 disable/reload）；payload 不可信数据只做输入值，原样进工作流插值/点击值但受 `WorkflowInputsCore` 长度与类型限制，绝不拼进日志/提示词；敏感值/ token 不得在日志/运行记录/桥 summary 泄漏；offline webview 生命周期由 async Task 持有；现有 `/workflow/run-offscreen` 语义不变。回退 = 删除监听分流/模型字段/UI/桥/测试，任务 webhook 原路径不变。
7. **依赖与顺序**：依赖既有 `WorkflowInputsCore`/`WorkflowPlayer`/`WorkflowScheduledRunner`/`WebhookTriggerServer`/`WebhookTriggerCore`；不依赖其他本版条目；批 A 第一项（P0），先于其他项提交与验证。

---

## ④ 浏览器替人干活

### ④-1 通知动作自定义（按类别显示/隐藏动作按钮）【P1】

1. **用户场景**：用户觉得定时任务失败通知上的 `Retry` 容易误点（或不需要 `Ignore`），想只保留 `Open`；或后台作业完成只想留 `Open Result` 不要 `Show Jobs`；有些类别想彻底不显示快捷按钮，点通知体仍照常打开对应面板。
2. **现状依据**：
   - 类别/动作固定：`ProactiveNotificationStore.swift:170-208` `registerCategoriesIfNeeded()` 一次性定义 4 个 `UNNotificationCategory`：`DOWNLOAD_COMPLETE`（`OPEN_DOWNLOAD` / `SHOW_IN_FINDER`）、`JOB_COMPLETE`（`OPEN_JOB_RESULT` / `SHOW_JOBS`）、`SCHEDULED_TASK_FAILED`（`RETRY_TASK` / `IGNORE_TASK`）、`EXPLAINER_BATCH_COMPLETE`（`OPEN_FOLDER` / `SHOW_IN_FINDER`）；`_categoriesRegistered` 布尔一次性 `:167-173`；动作标题/options 固定。
   - 路由固定：`NotificationRouter.swift:53-133` `handleAction` 对已知 category/actionID 做打开/重试/忽略等路由（动作标识与上表一致）；`NotificationRouter.swift:4-9` 说明统一路由。
   - 设置 UI：`GeneralSettingsSection.swift:395-475` 仅有网站通知开关、免打扰时段、routine 上限、通知历史入口；无动作配置。
   - 桥：`AutomationServer.swift:983-990` 通知 policy/test/simulate/action 文档/路由；`/notifications/simulate` 在 `AutomationServer.swift:5870-5880` 硬编码返回 `actions: ["RETRY_TASK","IGNORE_TASK"]`；无动作配置端点。
   - 状态：通知分类/投递/路由/历史 **EXISTS**；动作配置（模型/持久化/动态重建 category/UI/桥）**MISSING**。
3. **设计契约**：
   - **纯逻辑 `NotificationActionCore.swift`（Foundation-only，进 harness）**：
     - `enum Category: String, CaseIterable { case downloadComplete = "DOWNLOAD_COMPLETE", jobComplete = "JOB_COMPLETE", taskFailed = "SCHEDULED_TASK_FAILED", explainerBatchComplete = "EXPLAINER_BATCH_COMPLETE" }`。
     - `enum Action: String, CaseIterable` 全部 8 个动作标识（`OPEN_DOWNLOAD`, `SHOW_IN_FINDER`, `OPEN_JOB_RESULT`, `SHOW_JOBS`, `RETRY_TASK`, `IGNORE_TASK`, `OPEN_FOLDER`；`SHOW_IN_FINDER` 跨两类复用，仍按单枚举或按 category 映射；定义 `actions(for:)` 顺序表）。`struct ActionDescriptor { id: String, titleKey: String, foreground: Bool }`（title 本地化 key 或英文 key 由 UI 层本地化；与现有英文标题一致）。
     - `struct Config: Codable, Equatable, Sendable { var hidden: [String: [String]]? = nil }`（Optional 保证旧存档/缺键安全）；`normalized()` 只保留合法 category/action、去重排序；`isEnabled(category:action:config:)`（默认 true）；`enabledActions(category:config:) -> [Action]` 保持原顺序；`setting(config:category:action:enabled:) -> Config?`（非法返回 nil 不改）；`reset()`；`describe(config:)`（bridge/UI 用：类别→动作条目 `{id,enabled}`）。
     - `decode(_ data: Data?) -> Config` 损坏/缺键回落默认（空 hidden）；`encode(_:)` 稳定 JSON。
   - **Store**：
     - 新 `NotificationActionStore.swift`（`@MainActor final class ... ObservableObject`，单例）：`@Published private(set) var config: NotificationActionCore.Config`；`init` 从 `AppPrefs.defaults.data(forKey: "notificationActions.hidden")` 解码（缺/坏 = 空）；`set(category:action:enabled:) -> Bool`、`reset()`、`isEnabled`、`enabledActionIDs`；保存到 `AppPrefs.defaults`（JSON Data，命名 key）；变更后调用 `ProactiveNotificationStore.shared.refreshCategories()`（主线程）。
     - `ProactiveNotificationStore`：重构类别注册——`nonisolated static func categoryDescriptors(for config: NotificationActionCore.Config) -> [(category: String, actions: [(id: String, title: String, foreground: Bool)])]`（title 可在 MainActor 侧先翻译或使用现有英文标题保持一致）；`registerCategoriesIfNeeded(force: Bool = false)` 用 `NotificationActionStore.shared.config` 构建 `UNNotificationCategory` 集合并 `setNotificationCategories([...])`；`_categoriesRegistered` 在 force 时允许重设（必要时移除 `_categoriesRegistered` 单次锁改为受锁保护的 generation/lastConfig，避免非 MainActor 读 Store；提供 `registerCategories(descriptors:)` 非隔离静态方法给 store 调用）；`deliverNow`/`postJob`/`postTask`/`postFolder` 保持调用；`taskNotificationPayload` 不变。
     - 路由不变：`NotificationRouter.handleAction` 仍按已知 actionID 执行（即使现在隐藏），未知 no-op；旧通知上点隐藏动作也按既有行为处理。
   - **设置 UI**：`GeneralSettingsSection` Notifications 区加一条按钮行 `Action Buttons…`（AX `settings.notificationActions`）打开 `NotificationActionSettingsSheet.swift`（sheet 内按 4 类别列出动作开关，每个 action Toggle；显示“隐藏所有动作仍可点击通知体打开默认界面”；底部 Reset Defaults；AX ids `notifaction.<CATEGORY>.<ACTION>`、`notifaction.reset`；不直接改 store 以外状态）；本地化三语；sheet 可快照 `notificationsactions`（fixture 中一项关闭）。
   - **桥**：
     - `GET /notifications/actions` → `{ok:true, categories:[{category:"DOWNLOAD_COMPLETE", actions:[{id:"OPEN_DOWNLOAD",enabled:true},...]}, ...]}`（顺序固定）。
     - `POST /notifications/actions` params `{category:string, action:string, enabled:bool}` 或 `{reset:true}`：校验 category/action 合法；成功 `{ok:true, ...}`；非法 `{ok:false,error:"unknown category/action"}`；`ep()` 文档新增，`docs/BRIDGE.md` 同步。
     - `POST /notifications/simulate` 的 `actions` 改为 `NotificationActionCore.enabledActions`（按 store 当前 config；保留 `category/userInfo`），文档描述更新；`POST /notifications/action` 路由不变。
   - **快照**：`notificationsactions` 离屏 fixture。
4. **实现拆解**：`NotificationActionCore.swift` + `tests/main.swift` → `NotificationActionStore` → `ProactiveNotificationStore` 动态类别注册（含锁/并发安全）→ `NotificationActionSettingsSheet` + `GeneralSettingsSection` 入口/本地化 → `AutomationServer` 桥/simulate/snapshot 文档 → 文档。批 B 独立提交。
5. **验收矩阵**：
   - harness：`NotificationActionCore` ≥12 项——默认全开；4 类别 8 动作顺序；隐藏单项读取；非法 category/action 返回 nil；重复隐藏幂等；全部隐藏 enabledActions 为空；Codable 旧空/损坏/未知键解码；重置；`describe` 输出。
   - 定向 E2E `notification-actions`（≥12）：`GET /notifications/actions` 默认 4 类 8 动作全 true；`POST /notifications/actions {category:"SCHEDULED_TASK_FAILED", action:"RETRY_TASK", enabled:false}` → GET retry false / ignore true；`POST /notifications/simulate {taskName:"eval"}` → `actions == ["IGNORE_TASK"]`；隐藏 `IGNORE_TASK` 后 simulate actions 为 `[]`；重置后恢复两动作；非法 category/action 返回 error 且配置不变；`POST /notifications/action` 对隐藏动作仍返回 `{ok:true}`（路由合法性不变）；`notificationsactions` 快照可拍；现有 `/notifications/policy` 读写不受影响。
   - 回归：`notifications-e2e`、`notification-history`、`webapp-notifications`、`release-smoke`；本地化/静态闸门。
   - 构建：Debug build 通过。
6. **风险与回退**：`UNUserNotificationCenter.setNotificationCategories` 是全局替换——必须每次包含固定 4 类（含动作空数组的类别），不能漏类别；`registerCategoriesIfNeeded` 原有 `nonisolated static` 锁与 MainActor store 访问要避免数据竞争（由 MainActor store 生成 descriptors 后传给非隔离注册函数）；隐藏动作只影响展示，不能让路由认为 action 不存在；配置键损坏要回落默认不崩溃；中文/三语 action 标题与现有通知标题一致。回退 = 删除 store/UI/桥/动态注册，恢复固定 4 类/固定 simulate 动作。
7. **依赖与顺序**：复用 `NotificationRouter`/`ProactiveNotificationStore`/`NotificationHistoryStore`；不依赖其他条；批 B。

---

## ⑤ VideoPro

### ⑤-1 多轨音频混音：轨道独奏/静音 + 轨道增益【P1】

1. **用户场景**：多轨视频里通常有解说的音频轨、背景音乐轨、音效轨和视频片段自带伴音。用户想一键 solo 听某条轨、快速静音某条轨，或把音乐轨整体降 12 dB（而不是逐个片段改 volume/包络），并且预览和导出的声音必须与时间线一致。
2. **现状依据**：
   - 轨道模型：`TimelineCore.swift:123-136` `Track { id, kind, name, clips, muted }`，只有 `muted` 和 `toggleTrackMute`；注释 `音频轨静音（合成时音量归零；视频轨忽略）`。
   - 片段音频：`TimelineCore.swift:37-45` Clip 有 `volume`、`volumeEnvelope`，`audioRamps`（`:493-528`）生成 fade/envelope ramps；`VideoEditorStore.swift:2046-2068` 音频轨按 `projectTrack.muted ? nil : AVMutableAudioMixInputParameters` 决定是否加混音参数（仍有片段插入），逐片段 `audioGain`（`:2170-2180`）加响度/峰值归一；视频轨伴音在 `:2090-2140` 片段循环中**始终**创建 mixTrack/mix 参数，未看 `muted`；`audioMix` 在 `:2141-2148` 汇总；`loudness` 通过同一 `buildComposition`（`:1898-1906`）。
   - UI：`MultiTrackEditorView.swift:1712-1732` 轨道 header 只有 `if track.kind == .audio` 的静音按钮（`speaker.slash` / `speaker.wave.1`），视频轨没有音频控制；无 solo/增益 UI。
   - 命令/桥：`VideoProCommands.swift:2541-2580` `track` op 仅 `add|mute|move|remove`；state 输出行 `:620` 只有 `"muted": track.muted`（及 name/id/kind 等）；`BrowserToolProvider+Definitions.swift:2773` 工具描述 `track {op: add|mute|move|remove,...}`；无 solo/gain 字段/动作。
   - 状态：片段级音量/包络/淡变/闪避/音频 FX/响度归一/轨道静音 **EXISTS**；轨道 solo、轨道级增益、视频轨伴音纳入混音控制 **MISSING**。
3. **设计契约**：
   - **模型/纯逻辑 `TimelineCore`（Foundation-only，进 harness）**：
     - `Track` 新增 `var solo: Bool? = nil`、`var gainDB: Double? = nil`（Optional；旧 JSON 缺键解码 nil；计算默认 `solo == true`、`gainDB == 0`）；常量 `minTrackGainDB = -60.0`、`maxTrackGainDB = 12.0`、`static func clampTrackGainDB(_:)`。
     - `static func toggleTrackSolo(_ project: Project, trackID: UUID) -> Project?`（切换该轨 solo，保留 nil/Boolean 合理写回：true/false 或 nil? 写 `true/false` 均可；旧 nil 视为 false；不自动清其他轨 solo）；`static func setTrackGainDB(_ project: Project, trackID: UUID, gainDB: Double?) -> Project?`（nil/0 清除为 nil 或写 0；钳到 -60…12；非有限值拒绝/归 nil）；`static func trackGainLinear(_ track: Track) -> Double`（`pow(10, clamp(gainDB)/20)`）。
     - 新纯逻辑 `AudioMixCore`（或 `TimelineCore` 内静态函数）：`static func anySolo(in project: Project) -> Bool`（audio 与 video 轨中 `solo == true` 任一，忽略无音频片段? 也以 track kind 判断：`.audio`/`.video` + clips 非空更好；为了确定/可测，按 track.kind != .text && !clips.isEmpty 且 solo）；`static func isAudible(track: Track, anySolo: Bool) -> Bool`：`track.kind == .audio || .video` 时 `anySolo ? track.solo == true : !track.muted`；text 永远不参与；注意 **solo 轨即使 muted 仍可闻**（solo 覆盖其 mute）；`static func effectiveGainDB(track: Track) -> Double`。
   - **混音构建 `VideoEditorStore.buildComposition`**（预览与导出共用）：
     - 计算 `let anySolo = AudioMixCore.anySolo(in: project)`；对每个音频轨道：`let audible = AudioMixCore.isAudible(track: projectTrack, anySolo: anySolo)`；若 `!audible`，**不创建/插入音频轨**（或创建但无片段也不加入 mix；选不插入以避免 AVFoundation 对未列入 audioMix 轨的默认音量行为），从而保证静音；若 audible，`trackGain = pow(10, clamp(gainDB)/20)`，每个片段 `gain = audioGain * masterGain * trackGain`，ramps 正常；音量 0 时明确静音。
     - 视频轨 `.video`：伴音插入前同样判断 `audible`；不可闻则跳过 `audioSource`/mixTrack 插入（视频画面不受影响）；可闻则 `gain = audioGain * masterGain * trackGain` 并在 `mixParameters` 追加；这使视频轨 `muted` 生效且可 solo。
     - `audioMix` 汇总规则不变；`AudioLoudness.measureMix` 使用同一 composition/mix 结果（整体响度目标与新控制叠加顺序明确：轨道增益 → 片段增益/包络/闪避/音频 FX → master loudness gain，线性相乘即可，保持与测试可预测）。
   - **Store/命令**：`VideoEditorStore.toggleTrackSolo(_:)`、`setTrackGain(_:gainDB:)` 均 `commit(next)` 一步 undo；`VideoProCommands.trackOp` 扩展：`op: "solo" {id}`（toggle）、`op: "gain" {id, gainDB?:number|null}`（`gainDB` 缺省/null = 清除回 0；数值 clamp，非法数字拒绝）；`state` 轨道行增加 `solo: Bool`、`gainDB: Double`、`audible: Bool`；`VideoProCommands` 中 trackOp 错误文案更新；`BrowserToolProvider+Definitions.swift:2773` track 描述改为 `track {op: add|solo|mute|gain|move|remove, kind?, name?, id?, gainDB?, up?}`（**同步更新所有出现处**：定义长串 + `VideoProCommands` 文档若引用 + 测试夹具 `video-pro-actions` 静态闸门）。
   - **UI `MultiTrackEditorView`**：
     - 轨道 header（`lane(for:)`）对 `.audio`/`.video` 轨：`S` solo 按钮（或 `s.circle.fill`，激活高亮）、`M` 静音按钮（现有 speaker icon 统一到 audio+video）、增益标签按钮（`0 dB` / `-12 dB`，点击弹出 popover 含 Slider -60…+12、TextField 数值、Reset/0 dB 按钮）；text 轨不显示；AX ids `video.track.solo.<id>`、`video.track.mute.<id>`、`video.track.gain.<id>`、`video.track.gainSlider.<id>`；本地化 `Solo Track`/`Mute Track`/`Track Gain`；窄轨道宽度保持可点（图标 8-9pt，弹层独立）；现有轨道着色（muted 橙色）扩展 solo 高亮。
     - 轨道 header 点击不误触添加/选择逻辑；保留 move up/down/remove 按钮。
   - **快照**：可加 `videoTrackMixer` 离屏 fixture 或沿用 `video-pro` 快照；不强制。
4. **实现拆解**：`TimelineCore` 字段/纯函数 → `VideoEditorStore` buildComposition gain/mute/solo + 新 commit 方法 → `VideoProCommands.trackOp/state` + 定义描述 → `MultiTrackEditorView` header 按钮/popover + 本地化 → 测试/文档。批 C 独立提交。
5. **验收矩阵**：
   - harness（`tests/main.swift`）：`TimelineCore`/`AudioMixCore` 约 14 项——默认 mute/solo/gain；`toggleTrackSolo`/`setTrackGainDB` 边界（-60/-61/12/13/NaN/inf）；线性增益 0dB=1、-6dB≈0.501、+6dB≈1.995；`anySolo` 只有 audio/video 且非空片段；`isAudible`：无 solo 看 muted；有 solo 仅 solo 可闻且 solo 覆盖自身 mute；视频轨 muted 生效；text 轨不影响；旧 JSON 缺 `solo/gainDB` 键解码 nil（往返编码）。
   - 定向 E2E `video-audio-mixer`（≥14）：
     - ffmpeg 生成两条音轨（如 440Hz 与 880Hz 各 2s，放到同一视频/两条音频 track 或两段音频片段），打开 VideoPro/new/addclip/addmedia 建两轨；导出对照；
     - 用 `POST /video/edit {action:"track",op:"solo",id:trackA}` → state 显示 `solo:true,audible:true`、trackB `audible:false`；导出后 ffmpeg bandpass/volumedetect 断言仅 440Hz 可闻（或 880Hz 频段电平显著下降）；
     - `solo` 切 trackB（trackA solo false，trackB solo true）→ 仅 880Hz；关闭 solo 后恢复双轨均响；`mute` trackA → 440 频段消失；`solo` 一个 muted 轨仍可闻（验证语义）；`gain -12` → 对应轨平均电平下降约 12 dB（容差 ±2 dB），`gain +6` / `gainDB:null` 复位回到 0 dB 对照；视频轨内嵌伴音 mute/solo 生效（用带音频的视频片段，mute 视频轨后总音频中该频率消失）；
     - state/undo：一次 track gain/solo 为一步 undo，undo 后恢复；非法 gain/未知 track id 返回 error；`video-pro-actions` 静态闸门通过（新 op 已登记）。
   - 回归：`video-audio-fx` 12/12、`video-pro-e2e.py`（audio/export/canvas 相关段）、`video-alpha-export` 12/12、`video-frame-export`、`video-subtitles` 等按改动面点名；`release-smoke`；本地化/静态闸门。
   - 构建：Debug build 通过。
6. **风险与回退**：AVMutableAudioMix 对未加入 mixParameters 的轨道默认行为不确定 → 不可闻轨直接不插入音频素材，确保真静音；视频轨伴音此前始终插入，改动需回归带伴音导出/预览/响度测量；ramps 不得重叠（沿用既有按 track 片段 clamp 逻辑，轨道增益只乘 gain，不新建 ramp）；极端增益产生削波由既有 limiter/用户控制处理，不自动加限幅；旧工程 Codable 兼容（Optional 字段）；UI 9pt 控件可点区域足够；回退 = 移除字段/控件/命令，buildComposition 恢复旧分支。
7. **依赖与顺序**：无跨条依赖；批 C。

---

## ⑥ ImagePro

### ⑥-1 OpenRaster（`.ora`）图层导入/导出【P2】

1. **用户场景**：用户需要把 ImagePro 的多图层作品交给 GIMP/Krita/其他支持 OpenRaster 的工具继续编辑，或打开外部 `.ora` 分层文件继续在 ImagePro 修图；目前只能导出 PSD（其他工具兼容性参差）和 `.desimage`（Desire 私有），`.ora` 既不能导出也不能打开。
2. **现状依据**：
   - 现有分层互通：`ImageEditorProject.swift:4-27` `.desimage` 清单/目录包；`ImageEditorDocument.swift:941-956` `renderedLayerForPSD(_:)` 按画布渲染单层（opacity=1/visible=true/blend=normal 的副本，蒙版随 `composite` 应用）；`PSDWriter.swift:5-120` 分层 PSD 导出（组/跳过调整层/蒙版拍平/16 位/裁剪）；`ImageEditorSession.swift:166-196` PSD 导入，`:1070-1110` PSD 导出分支；`ImageEditorBlend.swift:3-30` 完整混合模式（normal/darken/multiply/.../add/专业模式）。
   - UI/命令：`ImageEditorView.swift:439-444` 导出菜单只有 PNG/JPEG/WebP/HEIF/TIFF/PSD；`ImageEditorSession.swift:535-690` 工程 `.desimage` 保存/打开；`ImageEditorCommands.swift:121-136` `project op save|open`，`:1444` 只有 `format.lowercased() == "psd"` 分支；无 `.ora` 扩展名路由/导出。
   - 缺口确认：全仓 `rg -i "openraster|\\.ora\\b"` 仅命中旧规划「PSD/OpenRaster 写入互通」待办（`docs/ROADMAP-0.8.85-PLAN.md:368`、`docs/ROADMAP.md:5354`），无实现；`ImageEditorView` 菜单/命令/桥均无 ora。
   - 状态：PSD 分层读写、画布渲染/裁剪/工程恢复 **EXISTS**；OpenRaster 格式 **MISSING**。
3. **设计契约**：
   - **纯逻辑 `OpenRasterCore.swift`（Foundation-only，进 harness）**：
     - 常量：`mimetype = "image/openraster"`；`stackPath = "stack.xml"`；`mergedPath = "mergedimage.png"`；`dataPrefix = "data/"`；`maxLayers = 100`，`maxDepth = 8`，`maxSide = 32768`（复用 LargeImagePolicy? 或单独常量），`maxPixels = 250_000_000`。
     - 模型：`struct Node`（layer 或 group）：`kind: layer|group`、`name`、`src?`（layer 相对路径）、`x?`, `y?`、`opacity`（0…1）、`visible`（bool；XML 属性 `visibility="hidden"` 表示隐藏，否则 visible）、`compositeOp`（字符串）、`children: [Node]`；`struct Stack { name?: String, nodes: [Node], warnings: [String] }`。
     - 混合模式映射：`blendFromORA(_:) -> (ImageEditorBlend, warning: Bool)`、`blendToORA(_:) -> (String, warning: Bool)`；mapping 表覆盖 ImageEditorBlend 可表达模式到 `svg:normal/multiply/screen/overlay/darken/lighten/color-burn/color-dodge/hard-light/soft-light/difference/exclusion/hue/saturation/color/luminosity/plus-lighter`，`linearBurn/subtract/divide/vividLight/...` 无标准 ORA/SVG 对应的回落 `svg:normal` + warning（导出计数/导入 warning）；未知 ORA composite-op 回落 `.normal` + warning。
     - XML 构建 `stackXML(_:)`: 输出 `<image version="0.0.3" w="W" h="H" name="...">` + 递归 `<stack>` / `<layer name="" src="data/..." x="" y="" opacity="" visibility="" composite-op="">`，属性转义（`& < > " '`）、name 截断 120；XML 解析 `parseStackXML(_:canvasWidth:canvasHeight:)` 用 Foundation `XMLParser`（或纯字符串扫描）；错误：无根/未知元素/缺 name/src/非法属性 → `Failure`。
     - 路径安全：`sanitizedDataPath(_:)` 只允许 `data/` 前缀、单级/多级相对路径、无 `..`、无反斜杠、非绝对、扩展 `.png`（大小写不敏感），否则拒绝；输出文件名 `data/layer-<index>-<sanitized>.png` 唯一；zip 条目名禁止 `..`/绝对。
     - `layerFileName(index:name:)`/`groupName` 消毒；`buildManifest(stack:canvasWidth:canvasHeight:bitmapIDs:) -> ImageEditorProjectManifest`? 为了纯逻辑可测，提供 `OpenRasterCore.planImport(stack:canvasWidth:canvasHeight:) -> ImportPlan`（按 stack 递归分配 UUID、生成 `ImageEditorProjectManifest.LayerRecord`/`GroupRecord`，offset 由 x/y 转 Double，blend/opacity/visibility/name 映射，未知组名等）；导出 `buildStack(layers:groups:)` 纯逻辑部分可测。
   - **IO `OpenRasterIO.swift`（AppKit/CoreGraphics/FileManager/ProcessTimeout）**：
     - 导出 `export(document: ImageEditorDocument, to url: URL) throws -> Result {layers, groups, skipped, warnings, flattenedGroups?}`：
       - 复用 `document.renderedLayerForPSD(layer)` + `document.croppedForExport`（与非破坏 crop 同口径）得到每层画布图（调整层跳过并计数）；若 layer 是调整层/无像素跳过；PNG 编码（`ImageTransforms.save` 或 CGImageDestination，保留 alpha/色彩；sRGB/8-bit 或沿用 `ImagePixelFormat`? ORA 以 PNG 8-bit/16-bit；本版写 8-bit sRGB PNG，遇 16 位文档降级并有 note/warning，诚实标注）；层顺序/组：沿用 PSDWriter 的遍历思路（contiguous group 写嵌套 `<stack>`；非连续组扁平化并 warning，组内层名前缀？计划保留组名/嵌套；简化：按 document.layers 顺序输出顶层 layer 和连续组）；所有图层（含隐藏）写入；`mergedimage.png` 由 `document.composite()`/`croppedForExport` 生成；写临时目录 `stack.xml`/`data/*.png`/`mergedimage.png`/`mimetype`，用 `/usr/bin/zip` 打包（mimetype 先存为未压缩条目可用 `zip -0` 先加入，再 `zip -r` 其余；`unzip -t` 校验），写到临时文件后原子替换；目标已存在先备份 `<name>.ora.bak`；失败清理临时文件不留半成品；绝不覆盖源（源与 target 不同路径校验）。
       - 导出结果 `Result` 给 UI/桥回执（layers/skipped/warnings/note）；`ImageEditorSession.export(format:"ora", ...)` 分支调用并 flash；`ImageEditorCommands` `export` 接受 `format:"ora"`（`format` 校验无固定集合时照旧，需让 `save`/export 路径支持；bridge 输出字段与 PSD 类似 `layers/skipped/warnings`）；UI `ImageEditorView` 导出菜单加 `Export as OpenRaster…`（`.ora`，AX `image-export-ora` 可选）；`ExportSavePanel` 预设路径 E2E 可用；不改变现有 PNG/PSD 等分支。
     - 导入 `load(url: URL) throws -> Loaded {manifest/layers... or result}` / `importIntoSession`：
       - 用 `/usr/bin/unzip -Z1/-p` 读取 `mimetype`（校验 `image/openraster`，缺则拒绝）、`stack.xml`（≤2MB 读取上限）、每个 `data/*.png`（仅安全路径；读取限制单层/总大小避免 zip bomb：单 PNG ≤100MB、总 ≤1GB，或者按 LargeImagePolicy 像素限制）；解析 stack.xml + planImport；用 `CGImageSourceCreateWithData` 解码 PNG（拒绝非法图）；构造 `ImageEditorProjectManifest`/bitmaps/masks(空)/groups，调用 `document.restoreProject`（复用 `ImageEditorDocument.swift:707-750`）；回退合并图仅当 stack 无有效层？不静默：若 stack 层全缺失/损坏按失败报错（或只读 mergedimage 并 warning？计划：解析失败报错；若某层图损坏记录 warning 并跳过，至少 1 层成功才打开，否则报错）；`ImageEditorSession.init(fileURL:name:...)` 在 PSD 分支后增加 `ext == "ora"` 分支（或统一 helper `loadLayeredImageIfSupported`），`loadFile` 同样：`ImageEditorSession` 载 `.ora` 时调用 `OpenRasterIO.importDocument`；大图护栏：先检查 stack/canvas 尺寸（需要 fast read stack.xml/PNG header）`LargeImagePolicy.rejectPixels` 拒绝 >250MP / confirm >100MP 可复用或先按 100MP 保护；本版对 >100MP ORA 给出明确拒绝/提示，不引入新大图确认流程（或复用 `LargeImagePolicy` 判断 + reject），计划写“沿用 LargeImagePolicy 上限（>250MP 拒；>100MP 先不弹窗，直接提示过大跳过？更安全：对 `.ora` 导入如 >100MP 拒绝并说明，避免绕过护栏）”。简单写：`.ora` 导入先读 stack 尺寸，`LargeImagePolicy.decide(.normal only)`，confirm/reject 直接返回明确错误“ORA too large; flatten/export PNG instead”或接入现有 Guard；为契约清晰：**本版 `.ora` 导入拒绝 >100MP（超过确认线）并说明，避免无 guard UI 入口**。Maybe okay.
       - 文件管理：导入只读不改源；`projectURL=nil`，`fileURL=ora`；导出/保存默认不写回 `.ora` 原文件（除非用户 Export as OpenRaster 选目标；若需覆盖，`.bak` 已留）；草稿键沿用 path。
     - 桥/命令：
       - `POST /image/edit {action:"export", format:"ora", path:...}` 返回 `{ok:true,path,layers,skipped,warnings}`（参照 PSD 分支）；`POST /open-file` 打开 `.ora` 走已有图片编辑器路由（`BrowsingActions`/Document routing 已识别图片扩展；确认 `SelectedTabContent.swift:283`/`BrowsingActions` 图片路由包含 `.ora`，如未包含则加入 `ora` 到图片打开扩展集合；`ImageEditorSession.init/loadFile` 识别处理）；`action:"load"` 也可加载 `.ora`；E2E 可用 `/open-file` + `/image/state`/`/image/edit {action:"state"}`。
       - `ImageEditorCommands` `state`/session info 可带 `format: "ora"`? 不必；桥回执 `layers` 等足够。
     - 文档：`docs/BRIDGE.md` 若 export 参数说明；`docs/OFFICE` 无需；规划/历史。
4. **实现拆解**：`OpenRasterCore.swift` 纯逻辑/XML/映射/路径与 planImport（加入 `tests/run.sh` SOURCES）→ `OpenRasterIO.swift` 导出/导入 zip/PNG/document restore → `ImageEditorSession.export/init/loadFile` 接入 + `ImageEditorView` 菜单/`ImageEditorCommands` 接受 ora + 图片路由扩展识别 `.ora` → 测试 fixture/快照/本地化 → 文档。批 C 独立提交。
5. **验收矩阵**：
   - harness：`OpenRasterCore` ≥16 项——blend 双向映射常见 16 模式 + 不支持模式回落/警告；stackXML 生成转义/嵌套组/可见性/opacity/坐标；parseStackXML 往返/空/非法根/缺 src/未知属性；路径校验（`data/a.png` 通过、`../x`/绝对/非 png/反斜杠/`data/../` 拒绝）；name 截断/消毒；planImport group/layer/offset/opacity/visible/blend/调整层跳过/warning；layer 限制/深度；`ImageEditorProjectManifest` 旧解码兼容。
   - 定向 E2E `image-ora`（≥14）：
     - 通过 `/image/edit` 新建/打开图片文档，创建至少 3 层（不同颜色/透明块），设置层名/可见性/opacity（如 0.5）/混合（multiply）/offset（用现有 layer/transform 命令），新建组加层（若实现组）；导出 `.ora` 到工作区路径；Python `zipfile` 检查：`mimetype` 内容为 `image/openraster`（且未压缩可检查 compress_type），`stack.xml` 含 3 个 layer + 1 group + name/opacity/visibility/composite-op，`data/*.png` 数量与 stack 引用一致，`mergedimage.png` 存在；`unzip -t` 通过；`mimetype`/stack 可解析；
     - 打开新编辑器/清空后 `/open-file` 或 `/image/edit {action:"load", path:ora}` → state/document 层数/名称/可见性/opacity/混合/offset 与导出前一致；读取每层/合成像素与原始合成对比（容差/哈希，PNG 无损应一致）；修改某层再导出 `.ora` 覆盖已有目标时生成 `.ora.bak`（等于旧文件），非法 zip（缺 mimetype/坏 stack.xml/`../` 路径/非 PNG）导入返回错误且不崩、不写源；
     - UI/命令：`export format:"ora"` 回执含 layers/warnings；`image-export-ora`/快照如实现可拍；`export` 不改源图。
   - 回归：`imagepro-e2e.py` 的 `layers`/`project`/`psd` 段；`image-vector-mask`、`image-batch-exif` 等按改动面；`release-smoke`；本地化/静态闸门。
   - 构建：Debug build 通过。
6. **风险与回退**：zip 路径穿越/zip bomb（严格白名单 + 大小/层数/像素限制）；PNG 解码失败层跳过 vs 全失败报错；导出调整层/文本形状栅格化有明确 warning/提示不假称可编辑；`.ora.bak` 备份和临时文件清理；大图不绕过护栏（>100MP 拒绝）；导入不覆盖用户文件，导出覆写目标前备份；旧 PSD/desimage 路径零回归。回退 = 移除 `.ora` 菜单/命令/导入分支与核心文件，PSD/desimage 不变。
7. **依赖与顺序**：复用 `renderedLayerForPSD`/`croppedForExport`/`restoreProject`/`PSDWriter` 遍历/zip 子进程模式；不依赖其他条；批 C。

---

## ⑦ 办公能力

### ⑦-1 DOCX 文本框编辑与域代码只读检视【P1】

1. **用户场景**：很多 Word 模板/表单把标签、说明或版式文字放在文本框（`w:txbxContent`）里，现在这些段落全部只读，无法在 Desire 里改字；另外含域代码（页码、目录、日期、邮件合并等）的段落只显示结果或标注“field”，用户看不到域指令是什么，无法判断为什么只读。用户需要安全编辑纯文本文本框、查看域指令（只读即可），不破坏 drawing/域结构。
2. **现状依据**：
   - 边界/解析：`DocxParagraphCore.swift:7-11` 明确拒绝边界「内容控件（w:sdt）、域代码（w:fldChar/w:instrText）、修订（w:ins/w:del）、文本框嵌套（w:txbxContent）」；`:55-80` `enclosedRanges(tag:in:)` 仅用于 w:tbl/w:txbxContent 位置判断；`:84-124` `paragraphs(in:)` 使用 `<w:p\b[^>]*>.*?</w:p>` 懒正则 + `<w:t>` 拼接，逐段标记 `reason`（`:102` field、`:104` text box、`:105-111` tabs/line breaks/footnote/hyperlink/drawing、`:115-119` kind tableCell/textBox）；`:131-162` `replacing(xml:index:text:)` 先 `paragraphs(...).editable == true` 再替换该段 `<w:t>`，保留首个 run 格式；`:194-224` 插入/删除只允许 `canInsertDelete`（顶层正文）。
   - 读写/UI/桥：`DocxTextPatcher.swift:50-160` 按 part（body/header/footer）应用 partEdits/cellEdits，写 `.bak`、重打包 `unzip -t`；`DocxParagraphEditorView.swift:29-31` changed 只看 editable，`:135-165` 只读段显示 reason + 纯文本；`AutomationServer+Office.swift:340-369` `GET /documents/docx/parts` 输出 `index/text/editable/reason/kind/canInsertDelete`；`AutomationServer.swift:630-631` ep 文档；`AutomationServer+Office.swift:421-470` `POST /documents/docx/edit` 参数；`DocxTrackChangesCore.swift:27+` trackedReplacement 依赖 `DocxParagraphCore` 段落（文本框当前不可 tracked）。
   - 问题：当前正则对嵌套 `w:p`（文本框嵌在外层段落的 drawing run 内）不能可靠区分外层段落与文本段；已有段落索引含文本框段但一律拒绝；字段指令未抽取/展示。
   - 状态：只读识别/拒绝边界 **EXISTS**；嵌套安全段落扫描、文本框编辑、fieldInstruction 展示 **MISSING/PARTIAL**。
3. **设计契约**：
   - **纯逻辑 `DocxParagraphCore.swift` 重写/增强（Foundation-only，继续进 harness）**：
     - 用**轻量 XML 标签扫描器**（不引第三方；按 `<...>` 标签深度遍历 UTF-16/字符索引，识别 `w:p` 起止、`w:txbxContent` 深度、`w:tbl` 深度、`w:sdt`、`w:fldChar`/`w:instrText`、`w:ins`/`w:del`、`w:bookmark*`、`w:comment*`、`w:drawing`/`w:pict`、`w:hyperlink`、`w:tab`/`w:br`、`w:footnoteReference`/`w:endnoteReference` 等）替代脆弱的 `<w:p>.*?</w:p>` 懒正则：
       - 收集每个**段落自身范围**（`<w:p ...>` 开标签到对应 `</w:p>`；嵌套段落各自独立；外层 anchor 段落的直接文本不包含嵌套段落内的 `w:t`）；
       - `Paragraph` 增加：`fieldInstruction: String?`（拼接该段内 `<w:instrText>` 文本，XML 解码，trim，≤200 字符；若更长截断加 `…` 或保留 cap 标记）、`isTextBox: Bool` / `textBoxDepth: Int`（kind `.textBox`），`reason` 继续给只读原因。
       - 可编辑判定：若段内有 field/sdt/revision/tab/br/footnote/endnote/hyperlink/drawing/pict → 只读并给既有 reason；**若是 `.textBox` 且无上述不安全结构（纯文本/仅普通 run）→ `editable = true`**；外层包含嵌套文本框的 anchor 段落（自身有 `<w:drawing>`/`<w:pict>` 或含嵌套 `w:p`）→ `editable = false`, reason `"text box anchor"`（避免替换外层 run 删掉 drawing）；`canInsertDelete` 永远 false for textBox/anchor/非顶层 body。
       - 字段段：保持 `editable=false, reason="field"`，同时填 `fieldInstruction`（如 `PAGE`, `TOC \\o "1-3"`, `DATE` 等；仅显示，不求值/不更新）。
       - `replacing(xml:index:text:)` 改用扫描得到的段落 `range` 精准替换该段落自身范围（不误伤嵌套/后续段落），只改该段**直接所属的 `<w:t>`**（排除嵌套段落内 `<w:t>`）；保留首个 run 格式、其余 run 文本清空、空段补 run 的既有语义；仍拒绝非 editable；转义 XML。
       - `paragraphs(in:)` 的 `index` 为文档顺序 1-based（含嵌套段），保持与现有 API/桥/行号兼容；外层 anchor 与其内 textbox 段落都占 index（不要重复计数/漏计）；表格内段落/文本框内段落/页眉页脚照旧按所在 part 扫。
     - **`DocxTrackChangesCore`**：`trackedReplacement` 保持只对 `editable && !isTextBox` 生效（或统一定义 `trackedEditable`）；文本框在 `trackChanges:true` 路径跳过（返回 nil/不应用），避免伪造 tracked run；`DocxTextPatcher.update` 统计 applied 保持；UI/桥报告 skipped 或桥返回 `applied` 不含跳过，`trackChanges` 说明注明文本框不支持修订跟踪。
   - **IO/桥/工具**：
     - `DocxTextPatcher.parts` 无需改接口，输出新的 Paragraph 字段；`GET /documents/docx/parts` 每个 paragraph 加 `fieldInstruction: String?`（缺失 null）以及现有 `isTextBox` 可从 `kind=="textBox"` 得；`POST /documents/docx/edit` 对 textBox 段直接可用（同一 part/paragraph/value）；`readDocument paragraphs:true` 的 `DocxTextPatcher.listing`（`DocxTextPatcher.swift:...`）把只读原因/域指令/文本框标记列出来（实施时更新 listing 与工具说明）；`Agent` `editDocument` 沿 `DocxTextPatcher.update` 自动支持文本框 paragraphs edits（无需新工具名）；`ep()` `/documents/docx/parts`、`/documents/docx/edit` 描述更新；`docs/BRIDGE.md` 同步。
   - **UI `DocxParagraphEditorView`**：
     - 文本框可编辑段：显示 badge `Text box`（小标签）+ 可编辑 TextField（与普通段同款，但不显示 Insert Above/Below/Delete Paragraph，因 `canInsertDelete=false`）；域代码只读段：显示 `field` 原因 + 若 `fieldInstruction` 非空显示等宽小字 `Field: <instruction>`（AX id/label `docx.field.instruction.<index>`），Text 可选中复制；`Load`/Save 现有逻辑支持文本框 partEdits（changed 已按 `paragraph.editable` 收集）；错误/空态保持。
     - 本地化三语（`Text box`、`Field:`、`Text box anchor` 等 reason 显示可保留英文原因/或本地化映射；保持与既有 reason 展示一致性，UI 文案用 String(localized:)）。
   - **快照**：可加 `docxtextbox` 离屏快照（fixture 包含可编辑文本框段、域指令只读段、普通段），便于视觉/数据核验。
4. **实现拆解**：`DocxParagraphCore` 标签扫描/字段指令/替换范围（先补 harness fixtures 确保旧语义）→ `DocxTrackChangesCore`/`DocxTextPatcher` 边界 → `DocxParagraphEditorView`/本地化 → `AutomationServer+Office` `/parts`/edit 字段、`BrowserToolProvider+DOMTools` listing/定义 → 桥文档/快照/测试。批 D（或 C 后段）独立提交。
5. **验收矩阵**：
   - harness：`DocxParagraphCore` ≥20 项——
     - 普通正文/表格/页眉段落索引/可编辑/canInsertDelete 与旧用例保持（回归现有 harness）；
     - 含 `w:txbxContent` 的 drawing 外层 anchor 与其内 `<w:p>`：外层不可编辑 reason `text box anchor`（或既有 `text box` 标记不误删 drawing），内层纯文本 textBox `editable=true`、`kind=.textBox`、`canInsertDelete=false`；嵌套文本框/文本框内表格边界；
     - 文本框内含 field/修订/sdt/hyperlink/drawing → 只读且 reason 正确；
     - 域代码段：`fieldInstruction` 抽 `PAGE`/带引号 `TOC \o "1-3"`、多个 `w:instrText` 拼接、实体解码、截断 200；replacing 域段仍 nil；
     - replacing textBox 段只改该段直接 `<w:t>`，保留首个 run 的 rPr、清空其余 run、不碰外层 drawing/兄弟段/后续索引；XML 转义；空/越界/只读拒绝；
     - `DocxTrackChangesCore` 对 textBox 跳过；`DocxParagraphCore` 对简单表格/嵌套表格旧行为不回退。
   - 定向 E2E `docx-textbox`（≥14）：
     - Python 生成 `.docx` fixture（zip 写 `[Content_Types].xml`/`word/document.xml` 含外层 p + `w:drawing`/`wps:txbx`/`w:txbxContent` 内两个纯文本 p + 一个域代码 p `PAGE` + 一个修订/域文本框 p）；`GET /documents/docx/parts?path=` 返回：正文段、外层 anchor 只读、textBox 段 `editable:true`/`kind:"textBox"`/`canInsertDelete:false`、域段 `editable:false`/`fieldInstruction:"PAGE"`；
     - `POST /documents/docx/edit {part:"body",paragraph:<textBox index>,value:"New Label & <ok>"}` → `applied:1`、`.docx.bak` 等于修改前、`unzip -t` 通过、回读 parts 文字更新且仍可在该文本框段继续编辑；解包校验 drawing/`w:txbxContent`/另一个 textBox 段/域代码未损坏；XML 转义正确；
     - 尝试编辑域段/anchor/修订文本框段 → 不应用（applied 0/错误）且文件字节不变；
     - `trackChanges:true` 编辑文本框 → 跳过（applied 0 或 `skipped` 明确，文件不变/无伪造 tracked）；普通正文段 tracked 仍工作（回归）；
     - `readDocument`/`editDocument` 工具路径（通过 resolve/工具或桥对应）可读/改文本框或 listing 带字段；`docxtextbox` 离屏快照可拍（如实现）。
   - 回归：`docx-parts`、`docx-edit`、`docx-paragraph-ops`、`docx-revisions-write`、`docx-comment`、`docx-images`、`docx-table`、`run-targeted` 现有 DOCX 套件；`sidecar`（Rust docx 只读解析不影响）；`release-smoke`；本地化/静态闸门。
   - 构建：Debug build 通过。
6. **风险与回退**：重写段落扫描是最大风险——必须先用现有 fixtures 回归所有旧索引/编辑语义（普通/表格/页眉页脚/批注/修订/域/图片/超链接/嵌套表格）；标签扫描要处理自闭合 `<w:p/>`、XML 注释/CDATA、属性中的 `>`、大小写；外层含文本框的段落不能可编辑，否则会破坏 drawing；文本框中 `w:t` 直接子节点/嵌套 run 要精确替换；`fieldInstruction` 只读展示绝不参与计算；`trackChanges` 禁止文本框；错误返回不半写（沿用 `DocxTextPatcher` 原子重打包/`.bak`/zip 检查）；回退 = 保留原只读边界与显示，删除 textBox editable/fieldInstruction UI。 
7. **依赖与顺序**：复用 `DocxTextPatcher`/`DocxParagraphEditorView`/`AutomationServer+Office`；不依赖其他条；批 D。

---

## 可选轨道

### ⑩ DPP 持续完善（本版无核心 DPP 变更）

- 本版盘点：核对适配器契约/Studio/表单/桥/一致性工具现状（实施时跑 `tools/dpp_consistency.py --check-gallery` 并在验收记录写明结果）；**不做 DPP Studio 动作试跑**（有副作用，需独立审批/审计设计，继续留候补）；不新增 DPP 域/桥能力。
- 若实施期间 DPP 一致性检查发现 v0.9.28 之后回归，按小修复单独提交并记录。

### ⑪ Website 定期更新

- 发版日执行清单：版本号/下载链接/SHASUMS/What's New/FAQ JSON-LD/sitemap/dpp spec/gallery+skills/llms.txt；`release.sh` 自动同步版本号/llms/sitemap/What's New 相关文件；线上部署为手工步，规划/验收记录如实标注。

### ⑫ desire-tools（Rust 扩展）—— 原生 `.mobi/.azw/.azw3` 文本提取【P2】

1. **用户场景**：用户把 Kindle 书籍（MOBI/AZW/AZW3）或下载的电子书拖给 Agent/`readDocument` 取正文/摘要/引用，当前 `readDocument` 不认这些扩展名，电子书书架又要求本机安装 Calibre；用户希望无需 Calibre 就能提取文字（不处理 DRM）。
2. **现状依据**：
   - Rust extract：`crates/ext/extract/src/lib.rs:30` spec summary 列出现有格式；`:92-188` dispatch 分支无 `mobi/azw/azw3`，未知扩展报 unsupported；模块 `rtf/notebook/subtitles/contacts/html` 等；Cargo 依赖已有 `encoding_rs`、`quick-xml`、`zip`、`cfb` 等（`crates/ext/extract/Cargo.toml`）；`decode_xml_bytes`（`lib.rs:932+`）已处理编码；`html::to_markdown` 已有。
   - Swift 侧：`EbookImporter.swift:33,68` `.mobi/.azw3` 走 `findEbookConvert()/convertToEPUB`（需要 Calibre）；`BrowsingActions.swift:204` 把 mobi/azw3 路由进电子书；`DocumentText.swift:10-14` `supportedExtensions` 不含 mobi；`BrowserToolProvider+DOMTools.swift:3905-3918` readDocument 的 Rust 分支扩展名列表无 mobi/azw3；`:3961` supportedExtensions 报错列表；定义描述 `BrowserToolProvider+Definitions.swift:1777` 未列 MOBI/AZW3。
   - 状态：电子书书架 Calibre 路径 EXISTS；Rust/`readDocument` 原生提取 MISSING。
3. **设计契约**：
   - 新 Rust 模块 `crates/ext/extract/src/mobi.rs`（或 `lib.rs` 内 helper，文件更清晰）：`pub fn extract(path: &Path, max_chars: usize?) -> Result<MobiBook, ExtError>`：
     - PalmDB 解析：`PalmDOC`/`MOBI` 签名、record count/offsets（大端）、record 0（PalmDOC header: compression 1 none / 2 PalmDOC LZ77, textLength, textRecordCount, recordSize; MOBI header at offset 16: `"MOBI"`, headerLength, mobiType, textEncoding 1252/65001, firstNonBookIndex, fullNameOffset/Length, version, EXTH flags）、EXTH 元数据（author/creator 100, subject 105, title 503? fallback fullName, language 524）、KF8 标志识别（mobi version 8 / boundary/EXTH 121 等）。
     - 文本记录：records 1..text record count（排除 boundary/资源 records；KF8 若识别到则按 KF8 文本记录范围/回退可读文本段，不支持的 KF8 变体给明确错误），PalmDOC LZ77 解压（字节级规则：0x00 literal, 0x01..0x08 copy next n literal, 0x09..0x7F literal, 0x80..0xBF 2-byte backreference distance/length, 0xC0..0xFF space + char XOR 0x80；越界安全停止/报错），截断到 textLength；去除尾部 NUL/填充；编码解码（UTF-8 优先按 textEncoding=65001，否则 Windows-1252 `encoding_rs`；非法序列替换）；
     - HTML/MOBI 标记 → 文本：复用/适配现有 `html::to_markdown`（去除 `<mbp:pagebreak>`、`<guide>`、`<reference>`、脚本/样式；保留标题/段落/列表/强调；`filepos` 属性忽略）；返回 `MobiBook { text, title, author, format: "mobi"|"kf8", encrypted? }`；
     - 错误：非 PalmDB/无 MOBI header/encryption flag 非 0（DRM）/compression 17480 (HUFF/CDIC) → `ExtError::Failed` 明确文案（“encrypted/DRM-protected MOBI/AZW3 is not supported”、“HUFF/CDIC compression is not supported”）；空文本 → 错误或 `text` 空由调用方处理（readDocument 会报 no text）。
   - `lib.rs`：`mod mobi;`；`spec.summary` 加 MOBI/AZW3；dispatch 加 `"mobi" | "azw" | "azw3" => ("mobi"/"azw3", text, ..., extra with format/author/title?)`（按扩展设 `kind` 或统一 `"mobi"` + `format` 字段；建议 `kind: "mobi"` / `"azw3"`，extra `{title?, author?, format}`）；unsupported 列表加 `mobi/azw/azw3`；单元测试（见验收）。
   - Swift 侧：`BrowserToolProvider+DOMTools.swift` readDocument Rust 分支扩展名集合加 `"mobi","azw","azw3"`（沿 `epub` 同路径，调用 sidecar document；输出 `Document text (ext, name)`；可选附加 `Title:/Author:` 摘要，不把全文二次输出）；`DocumentText.supportedExtensions` 加 `"mobi","azw","azw3"`（供附件检测/工具说明）；`Definitions.swift:1777` readDocument 描述补 `.mobi/.azw/.azw3`（无 DRM/章节）；`BrowsingActions` 电子书路由不变（不冲突：open-file 仍进电子书书架，`readDocument` 是 Agent/附件路径）；`EbookImporter` 不改。
   - 文档：`docs/OFFICE-SUPPORT.md`/`docs/BRIDGE.md` 如果有格式表加一行；规划稿验收记录；无新网络/权限。
4. **实现拆解**：`mobi.rs` 解析/解压/取文 + `lib.rs` dispatch/spec/错误 + Rust 单测 → Swift `DOMTools`/`DocumentText`/`Definitions` → `sidecar-e2e.py` fixtures/断言 → 文档。批 D 独立提交。
5. **验收矩阵**：
   - Rust `cargo test -p desire-ext-extract`（crate 53→≥60）：新增 ≥6 项——合成最小 PalmDOC uncompressed `.mobi`（标题/作者/正文/EXTH 编码）、PalmDOC LZ77 压缩 fixture（literal/2-byte backref/space+char）、Windows-1252 编码、UTF-8 KF8-ish 头部/多文本记录拼接与 textLength 截断、加密标志拒绝/非法文件/空文件拒绝、路径不存在；`cargo fmt --check` / `clippy -D warnings`（`scripts/check-rust.sh`）。
   - 定向 E2E `sidecar`（≥66 + 4）：生成/内置最小 `.mobi` 与 `.azw3` fixture（可用 Python struct 生成未压缩/简单压缩记录，或测试脚本写 fixture bytes）；调用 sidecar `document` 或 `readDocument` 断言输出含标题/作者/段落文本、kind/extra format；坏文件返回 Error 不崩；现有 `sidecar-e2e` 全过（至少 +4 新 check）；`DocumentText.supportedExtensions` 断言（若现有测试覆盖）。
   - 回归：`sidecar` 既有全量、`docx/pdf/office` 不回归；Rust 改动提交后扫 `gh run list`（clippy 只在 CI 跑，本地按 AGENTS 规则推送后确认；开发期不推送时至少本地 `check-rust.sh`）。
   - 构建：Debug build 通过。
6. **风险与回退**：MOBI/KF8 格式变体多（HUFF/CDIC/DRM/加密/多记录/图像记录/边界记录）→ 本版明确只支持 PalmDOC/未加密/常见 KF8 回退；解析失败返回清晰错误而不是伪文本；LZ77 越界/炸弹式文本长度需上限/安全终止；编码错误替换；不修改 EbookImporter/书架行为；回退 = 删除 dispatch/mobi 模块与 Swift 扩展名登记，其他 Rust extract 格式不变。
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
- **每批结束**：对应 harness + 定向 E2E + Debug 构建通过；不每批跑 190/agent-eval；发现阻塞先定位修因，不跳过验收。
- **依赖注意**：③ 与任务 webhook 共用 `WebhookTriggerServer`/`WebhookTriggerCore`，改动必须回归 `webhook-trigger`/`webhook-replay`/`webhook-signature`；⑥ 复用 PSDWriter 的层渲染但不要修改 PSD 行为；⑦ 重写 `DocxParagraphCore` 必须回归全部 DOCX 套件；⑤ 修改 `buildComposition` 必须回归音频 FX/透明导出/响度相关。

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
| XLSX 公式引擎 / 50k 流式只读 | MISSING/PARTIAL | 只读缓存值；`SpreadsheetLimitsCore.swift:5-7` viewerMaxRows=20_000 | L |
| PDF 内容流级涂黑 | PARTIAL | 整页栅格化（`PDFSecurity.swift:82-113`） | L–XL |
| DOCX 域代码重算 / 文本框增删 | PARTIAL | 本版 ⑦-1 只做安全文本框替换与域指令展示；增删/字段刷新未做 | M–L |
| 白板自由画布 | MISSING | 有序块列表（`WhiteboardSpec.swift` 相关） | L |
| 扩展商店 / 真 Service Worker | PARTIAL | 本地导入 + 常驻 webview | XL / L |
| DPP Studio 动作试跑 | MISSING | Studio 只试跑 view 抽取；动作有副作用需审批设计 | M–L |
| 工作流参数类型/表达式、中断续跑 | MISSING | 本版只补 Webhook 触发 + JSON 输入；类型/表达式/断点未做 | M/L |
| 阅读列表导出/导入 | MISSING | `ReadingListStore` 无导入导出 API/UI；Backup 不替代用户侧 Markdown/JSON 交换 | S–M |
| Agent 应用内评估运行器 / 会话分支树 | MISSING/PARTIAL | 运行器仍在 `tests/agent-eval.py`；fork 流程已有但无树形 UI | M |
| Rust `.pages/.numbers`、PDF 提取 Rust 化 | MISSING | `crates/ext/extract/src/lib.rs:92-188` 无对应分支 | M–L / M |
| 上一版候补未做 | — | v0.9.28 候补池中 10-bit HDR、嵌套序列、去隔行、WebP、PatchMatch、>250MP、XLSX 50k、PDF 内容流涂黑、白板自由画布、扩展商店、通知动作自定义（本版④）、DPP Studio 动作试跑、工作流 webhook（本版③）均已复核 | — |

---

## 实施与验收记录（待实施后回填）

- 分支：`feat/v0.9.29`；基线 main `508ad84f`。
- 实施时按条目记录提交 hash、harness 数字、各定向 E2E、Rust 单测数、快照、Debug/Release 构建与静态闸门结果；发版后回填 tag/构建号/资产 SHA/闸门回执/发版方式（本地稳定签名轨道）。
