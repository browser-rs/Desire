# v0.9.28 规划稿（2026-12-16）—— 跑得稳 · 对得真 · 管得全

> **状态**：已发版（2026-12-16，tag `v0.9.28` → `3f332630`，构建 **669**；本地双架构构建上传，无云端 run；`release/v0.9.28` 已合回 main）。**基线**：v0.9.27 已发版
> （tag `v0.9.27` → `28243a52`，构建 668）。
> **分支**：`feat/v0.9.28`（从 main 切出；已合入 main 并切出 `release/v0.9.28`，开发期只提交不推送）。
> **实施记录（2026-12-16）**：批 A ③-1 `ff673853`；批 B ④-1 `ad9e168a`、①-1 `d8fbb65a`、②-1 `61e2fede`；批 C ⑤-1 `03d7c24d`、⑦-1 `3eb5c5de`、⑥-1 `52b4c6b8`；批 D ⑫-1 `675b72f4`；收口文档/What's New 提交见后续 commit。harness **7726/0**（本地化/格式/工具夹具/动作表/路由静态闸门全过）；定向：`workflow-params` 21/21 + E97 49/49、`webhook-replay` 25/25、`text-zoom` 15/15、`mcp-catalog` 19/19、`video-lut-export` 17/17、`pdf-visual-compare` 12/12、`image-batch-exif` 13/13、`sidecar` 66/66；Rust `check-rust.sh` fmt/clippy/test 全过（extract 46→53）；回归：workflow-vars/flow/assert/edit、`webhook-signature` 20/20、`webhook-trigger` 14/14、`task-conditions` 15/15、`mcp-edit`/`mcp-oauth`/`mcp-reverse`、`site-settings-center` 14/14、`pdf-compare` 15/15；DPP 一致性检查通过（本版无 DPP 核心变更）；Website 发版日清单待发版当天执行。
> **主题**：① 网页纯文本缩放；② MCP 提示与资源工作台；③ **工作流 2.3：输入参数 +
> 步骤重试/超时（旗舰）**；④ Webhook 2.0：时间戳防重放 + 多密钥轮换窗口；
> ⑤ VideoPro 调色 3D LUT 烘焙导出与跨片段复用；⑥ ImagePro 批量 EXIF/隐私清理；
> ⑦ PDF 视觉对比（页面渲染 + 差异覆盖）；⑫ Rust `.fb2` 与扁平 ODF `.fodt/.fods/.fodp` 提取。
> 贯穿 ⑧ 可靠性/测试/文档收口；⑨ 工具索引/桥描述/三语/AX。
> **交付清单（验收目标）**：①-1 `text-zoom`（≥10）；②-1 `mcp-catalog`（≥14）；
> ③-1 `workflow-params`（≥18）+ E97；④-1 `webhook-replay`（≥16）；
> ⑤-1 `video-lut-export`（≥12）；⑥-1 `image-batch-exif`（≥12）；
> ⑦-1 `pdf-visual-compare`（≥12）；⑫-1 sidecar（+2，crate 46→≥50）。
> **核实先于规划**：2026-12-16 对候补池与既有能力重新 grep（类型名/API/字符串三写），
> 行号以 main `e672154e` 为准；本版剔除的「看起来缺、实际已有」见 §0.3。
> **不做**：视频 10-bit HDR / 嵌套序列、视频去隔行与防抖（SDK 无公开滤镜 / 估计器仍不可靠）、
> 动图 WebP 写出（本机 ImageIO 无目标类型且 ffmpeg 无 WebP 编码器）、PatchMatch 内容识别填充、
> 超大图 >250MP 分块放大、XLSX 公式引擎与 50k 行流式、DOCX 文本框/域代码编辑、白板自由画布、
> 扩展商店 / 真 Service Worker、passkey / DRM / 跨平台、新同步域（服务端 19 域白名单）、
> DPP Studio 动作试跑（副作用需独立审批设计，留下一版）。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（2026-12-16 基线取证） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 很高。站点字体已有最小字号 + 字体族（`SiteFont.swift:10-21`），但**没有「仅文字缩放」比例**；整页 `pageZoom` 会连图片/布局一起缩放（`WebView.swift:2523-2525`） | ①-1 网页纯文本缩放（站点/全局比例，只放大文字） | 书签/历史标签补件、下载限速全局策略、扩展商店/真 Service Worker |
| ② Agent 基础 | 很高。MCP 已有 prompts/resources 拉取与 Agent 工具 `mcpGetPrompt`/`mcpReadResource`（`BrowserToolProvider+Definitions.swift:2458-2483`），但 `MCPCatalogSheet` 只是**只读列表**：prompt 只能插一句「让 Agent 去调工具」，资源只能复制 URI（`MCPCatalogSheet.swift:4-6,75-133`） | ②-1 MCP 提示与资源工作台（参数表单/渲染预览/资源读取/保存草稿/刷新） | 应用内评估运行器、Agent 会话分支树 UI |
| ③ 浏览器 + Agent 融合 | 高。工作流 2.2 有跨标签/页面变量/控制流/断言/失败截图；但输入值只能靠**敏感步骤逐个填**、没有工作流级参数（`Workflow.swift:8-23,248-265`），步骤失败即停、没有重试/超时配置（`WorkflowPlayer.swift:84-96`、`WorkflowFlowCore.swift:6-10`） | **③-1 工作流 2.3：输入参数 + 步骤重试/超时（旗舰）** | 工作流参数类型/表达式、Webhook 触发工作流、运行中断点续跑 |
| ④ 浏览器替人干活 | 高。v0.9.27 已有 Webhook HMAC 单密钥（`WebhookSignatureCore.swift:7-60`），但**没有时间戳/重放防护、没有多密钥轮换窗口**（轮换直接把旧密钥覆盖，`AutomationServer+Agent.swift:167-173`）；任务失败通知动作固定 | ④-1 Webhook 2.0：时间戳防重放 + 多密钥轮换窗口 | 通知动作自定义、任务夜间窗口增强、Webhook 触发工作流 |
| ⑤ VideoPro | 很高。调色支持滑杆预设 + `.cube` 导入（`ColorGrading.swift:16-145`、`VideoEditorStore.swift:898-912`），但**只能导入不能导出**；无法把「当前调色烘焙成可复用 LUT」，也不能把 LUT 批量套到多条片段 | ⑤-1 调色 3D LUT 烘焙导出（.cube）+ 跨片段批量复用 | 10-bit HDR/HLG、嵌套序列、去隔行、字幕说话人分离 |
| ⑥ ImagePro | 很高。单图 EXIF 编辑/GPS 清除已有（`ImageEXIF.swift:96-132`、`ImageEXIFPanel.swift`），批量编辑/批处理只覆盖格式/缩放/预设/水印（`ImageBatchEditCore.swift:5-15`、`ImageBatchJobStore.swift`），**没有批量元数据写入/隐私清理** | ⑥-1 批量 EXIF / 隐私清理（新目录输出、清单、不重编码像素） | 动图 WebP（平台限制）、PatchMatch、>250MP 分块、CMYK 软校样 |
| ⑦ 办公能力 | 高。PDF 对比已有**文本级** LCS diff、报告与 UI（`PDFCompareCore.swift:6-55`、`PDFCompareService.swift:24-75`、`PDFCompareSheet.swift`），但没有页面渲染级视觉对比，纯扫描/改图改版看不出 | ⑦-1 PDF 视觉对比（渲染页 + 像素差异 + 覆盖查看） | DOCX 文本框/域编辑、XLSX 50k 流式只读/公式引擎、PDF 内容流级涂黑 |
| 贯穿 ⑧ 可靠性/质量 | 每项随交 Foundation-only harness + 定向 E2E + 需要时离屏快照；新工具/端点同步登记 | 每项落地时验收，发版只跑 `release-gates.sh` 默认两项 | 全量 190/agent-eval 按改动面点名 |
| 贯穿 ⑨ 可发现性 | 新桥端点 `ep()` 文档、工具描述、三语、AX id、面板快照 | 每项同步；`check-routes.py` / 本地化 / 工具夹具收口 | — |
| 可选轨 ⑩ DPP | 本版无核心 DPP 变更；做一次适配器/Studio/spec 盘点 | 盘点记录；Studio 动作试跑留候补 | DPP Studio 动作试跑/审计闭环 |
| 可选轨 ⑪ Website | 每次 tag 发版跑站点日清单 | 0.9.28 发版当天执行 | 季度 SEO/可访问性巡检 |
| 可选轨 ⑫ desire-tools | extract 已覆盖 OOXML/ODF/EPUB/邮件/字幕/日历/Visio/XPS 等（`crates/ext/extract/src/lib.rs:92-169`）；`.fb2` 只有电子书 Swift 解析（`FB2Core.swift`），`readDocument` 读不了；扁平 ODF `.fodt/.fods/.fodp` 完全不支持 | ⑫-1 Rust `.fb2` + 扁平 ODF 提取，接 `readDocument` 路由 | `.pages/.numbers`、`.azw3`、PDF 提取 Rust 化 |

### 0.2 范围守卫

- **必做（P0）**：③-1 工作流 2.3（输入参数 + 重试/超时，旗舰）；③ 完成后接 ④-1 Webhook 2.0。
- **应做（P1）**：②-1 MCP 工作台、①-1 文本缩放、⑤-1 LUT 导出、⑦-1 PDF 视觉对比。
- **可裁剪（P2）**：⑥-1 批量 EXIF、⑫-1 Rust 新格式；若容量不足先裁 ⑥-1，再到 ⑤-1 的「跨片段复用」半边（保留导出）。
- **裁剪顺序**：⑥-1 → ⑤-1 批量复用半边 → ③-1 的 `timeoutSeconds`（保留输入参数与 retry）→ ⑫-1 的扁平 ODS（保留 FB2/FODT/FODP）。
- **不做**：见状态头「不做」。任何 3 天内未闭环的应做项移入候补池，不硬塞；旗舰 ③-1 先落地。

### 0.3 核实记录（剔除的「看起来缺、实际已有」与已确认缺口）

已确认存在，不在本版重复规划：

1. **站点字体最小字号/字体族**：`SiteFont.swift:10-43`、`SiteFontSheet.swift:23-37`、`site-font-inject.js` 已有；只缺「文本缩放比例」。
2. **MCP prompt/resource 的 Agent 工具**：`mcpPrompts/mcpGetPrompt/mcpResources/mcpReadResource` 已有（`BrowserToolProvider+Definitions.swift:2458-2483`、`MCPStore.swift:747-839`）；缺的是**用户可操作的 UI/桥**，不是底层调用。
3. **工作流变量/控制流/敏感步骤**：`WorkflowVarsCore`（`{{name}}` 抽取插值）、`WorkflowFlowCore`（if/else/repeat）、`WorkflowLogic.missingSensitiveValues` 已有；缺的是**工作流级输入参数**、**步骤级 retry/timeout**。
4. **Webhook HMAC**：`WebhookSignatureCore` + `WebhookTriggerServer.swift:196-208` 已有单密钥 body 验签；缺 timestamp/重放缓存/old-secret grace。
5. **VideoPro 导出队列/响度归一/LUT 导入**：`VideoExportQueue.swift`、`AudioLoudness.swift`、`LoudnessCore.swift`、`ColorGrading.importLUT`（`VideoEditorStore.swift:898-912`）已有；缺 `.cube` 写出与批量复用。
6. **ImagePro 单图 EXIF 编辑/清除 GPS**：`ImageEXIF.write`（`ImageEXIF.swift:96-132`）、`ImageEXIFPanel` 已有；缺批量入口。
7. **PDF 文本对比与页面缩略渲染基础**：`PDFCompareCore`/`PDFCompareService`/`PDFCompareSheet`、`PDFWorkbenchModel.thumbnail`（`PDFWorkbenchModel.swift:137-157`）已有；缺视觉差异。
8. **Agent 文件改动撤销/审计**：`AgentActionStore.recordFileMutation` + `AgentActionsPanel` 已有；不重排。
9. **窗口工作区**：`GET /workspaces`（`AutomationServer.swift:578`）已有；不重排。
10. **PDF 页面整理/批量操作/裁剪/旋转/删除**：`PDFWorkbenchModel.swift:625-703`、`PDFBatchCore.swift:5-28` 已有；不重排。
11. **下载限速/计划下载**：`DownloadPanel.swift:1107-1112`、`DownloadStore.swift:1560-1580`、`DownloadScheduler.swift` 已有；不重排。
12. **FB2 电子书解析**：`FB2Core.swift` 已有（Ebooks 导入用），但 Rust extract/`readDocument` 不支持 `.fb2`；见 ⑫-1。
13. **工作区文件 `writeFile`/`editFile` 回滚+哈希防覆盖**：`BrowserToolProvider+DOMTools.swift:1126-1141`、`3607-3639` + `AgentActionStore` 已有；不重排。

### 0.4 默认决定与开放问题（待用户过目）

1. **①-1 文本缩放**：档位 `75/90/100/110/125/150/175/200`（100 = 关闭，默认 100；范围 75…200）；全局默认 + 站点覆盖（站点 `nil` 跟随全局）；只缩放**有自有文本的元素**，不改图片/容器宽度；复用 `site-font-inject.js` 的「保存原内联值再还原」机制；注入范围与现有最小字号一致（顶层文档）。
2. **②-1 MCP 工作台**：直接调用已有 `getPrompt`/`readResource`；参数按 prompt 声明的 `arguments` 生成表单（required 缺失本地拦截）；预览截断 prompt 20,000 / resource 60,000 字符并标 truncated；资源二进制按现有返回说明展示；**不自动发送**（仅复制、插入 Agent 草稿、保存为新文件）；刷新为显式按钮 + 连接后自动一次；不新增权限/审批模型。
3. **③-1 工作流输入**：最多 16 个输入；名字复用 `WorkflowVarsCore.isValidName`（拒 `main`、重复声明、控制字符）；默认值最长 4,000 字；**敏感输入禁止存默认值**；`extract` 变量名不得与已声明输入同名（校验拒绝）；敏感输入只能由手动运行表单或桥 `inputs` 提供，**`runWorkflow` 工具拒绝提供敏感输入值**（工具只允许非敏感 inputs）；定时/离屏预检要求所有 required 输入有非空默认值且无任何敏感输入；历史/日志/运行记录不出现输入值（仅长度摘要）。
4. **③-1 重试/超时**：`retryCount` 0…3（可选；默认 0，最多尝试 4 次，失败间隔 300ms）；`timeoutSeconds` 1…60（可选）仅用于 `navigate`（默认 20s）、`openTab`（默认 10s）、`waitFor`（默认 10s）的等待；控制流标记步拒绝 retry/timeout；总执行上限仍 500 逻辑步，另加总尝试上限 1000；运行记录每步可带 `attempts`（旧记录缺键 nil）。
5. **④-1 Webhook 2.0**：`requireTimestamp: Bool? = nil`（默认 false 兼容旧任务）；开启后要求 `X-Desire-Timestamp` UNIX 秒（整数）且与服务器时间差 ≤ 300s，签名改为对 `timestamp + "." + rawBody` 计算 HMAC-SHA256；缺失/过期/格式错/验签失败统一 401 通用体并记 skip reason；重放缓存按 `(taskID, timestamp, signature)` 内存保留 10 分钟/上限 2048 条，重复请求拒绝并记 `replay-detected`（不触发、不占条件/节流）。多密钥：`previousSigningSecret` + `previousSecretExpiresAt`；`rotate` 接受 `graceHours?:int`（默认 24，钳 0…168；0 = 立即清旧），新请求先验当前、再验未过期 old；`retire` 清 old；列表只给 hint/到期时间。
6. **⑤-1 LUT 导出**：默认 dimension 17（可选 33）；把当前片段完整 `ColorGrade`（含已有 LUT，按 lutIntensity 混合）通过同一 `ColorGrading.apply` 烘焙到单位立方体；全中性拒绝导出（`Error: grade has no effect` 风格）；`.cube` 格式标准 `LUT_3D_SIZE` / `DOMAIN_MIN 0 0 0` / `DOMAIN_MAX 1 1 1` / `TITLE`（去换行、限长）；跨片段复用以新 `applylut` 路径 + 指定 ids 或全部视频片段，一次性 upsert 受管 LUT 并**一步 undo**。
7. **⑥-1 批量 EXIF**：支持 jpg/jpeg/png/heic/tiff/tif；跳过 GIF/WebP/PSD 并计入 skipped；操作字段 title/artist/copyright/description/keywords + `clearGPS` / `clearAll`（`clearAll` 优先、忽略字段）；默认输出到 `<folder>/MetadataCleaned`，**绝不覆盖源文件**；保留像素/尺寸/格式（`CGImageDestinationAddImageFromSource`），写 `manifest.json`（processed/total/failures/skipped/files）；上限 200 文件（桥/UI 同一限制）。
8. **⑦-1 PDF 视觉对比**：独立 `PDFVisualDiffCore`（纯逻辑，进 harness）与 `PDFVisualDiffService`（PDFKit 渲染，detached）；逐页同 index 渲染（长边 800px 概览，参数可调 400–1200）；像素判定阈值固定（每通道差 >24 或 alpha 差 >24），输出 changedFraction、差异包围盒（最多 8 块）、状态 `same/changed/added/removed/unavailable/skipped`；视觉渲染上限 100 页（超出页标 skipped 并继续文本），加密文档先解锁错误文案；UI 默认开启视觉开关，支持 A/B/并排/覆盖滑块；桥 `visual?:bool` 默认 false（兼容/性能），工具 `comparePDFs` 加 `visual?:bool`。
9. **⑫-1 Rust 格式**：`.fb2`（UTF-8/UTF-16/Windows-1251 由编码声明/探测；抽 title/author/section 标题/段落，忽略 `<binary>`，实体解码沿用 vsdx 的 GeneralRef 逻辑）；扁平 ODF `.fodt/.fods/.fodp`（单 XML `office:document`；`.fodt` 段落/标题、`.fodp` 页数+页文本、`.fods` 表格行单元格）；`kind` 分别 `fb2`/`fodt`/`fods`/`fodp`，`pageCount`/`slideCount` 语义与现有 ODP/FODP 对齐；`DocumentText.supportedExtensions` 与 `readDocument` Rust 分支同步。

**开放问题（均已给出建议默认，用户不否决即按默认）**：
- Q1 ①-1 是否需要在 iframe/子框架也应用文本缩放？建议先主文档（与最小字号一致），后续再议。
- Q2 ③-1 敏感输入是否允许 Agent 工具 `runWorkflow` 传？建议**不允许**（模型上下文/工具参数可见），只手动与桥。
- Q3 ④-1 `rotate` 默认 graceHours=24 是否可接受（旧密钥 24h 内仍可用）？建议接受；发送方主动立刻切换可传 0。
- Q4 ⑤-1 是否把「调色复制到其它片段」也做成批量动作？建议 v1 以 `.cube` 文件为媒介（导出后 `applylut` 到 ids/全部），不新增第二种复制语义。
- Q5 ⑦-1 视觉对比是否默认随 UI 自动启用？建议 UI 开关默认开、桥默认 false（性能/兼容）。
- Q6 ⑥-1 是否支持覆盖已存在输出目录中的同名文件？建议拒绝覆盖（重名追加 `-2`），manifest 记录重命名。

---

## ① 浏览器基础

### ①-1 网页纯文本缩放（Text-only Zoom）【P1】

1. **用户场景**：读新闻/论坛/文档站时只想把正文放大，不希望图片、侧栏和页面横向布局一起缩放；某些站点字号偏小，整页 zoom 后图片变糊、布局溢出。站点级可单独调，全局默认也可设。
2. **现状依据**：
   - 整页缩放：`WebView.swift:2523-2525` 用 `pageZoom`（图片/布局一起缩放）。
   - 站点字体：`SiteFont.swift:3-12` 只有 `minFontSize` 与 `fontFamily`；`SiteFontApplier.swift:12-16` 注入 `{min, family}`；`site-font-inject.js` 只把低于 min 的元素抬到 min，不按比例缩放；`SiteFontSheet.swift:23-37` 只有最小字号/字体族两个 Picker；`SiteSettings.swift:25-33` 无缩放比例字段。
   - WebKit 无公开 textZoom API；沿用现有 JS 注入路线，天然可测（computed font-size 可见）。
   - 状态：**MISSING**（文本缩放比例）；基础能力（最小字号/还原原值/站点存储）**EXISTS**。
3. **设计契约**：
   - 纯逻辑 `SiteFont`（扩展，不进新类型也可，但保持 Foundation-only）：新增 `var textScale: Int`（100 = 关）与 `static let textScaleRange = 75...200`、`textScaleChoices = [75, 90, 100, 110, 125, 150, 175, 200]`、`clampTextScale(_:)`（非法归 100 或钳到范围，规则写清：非 range 值钳到 75…200，100 = off）；`resolve` 加 site/default 参数；`isActive` 包含 `textScale != 100`；新增 `followsDefault`/diff 规则与现有 min/family 一致（站点只在非默认时存覆盖）。
   - 持久化：`SiteSettings` 新增 `var textScale: Int?`（Optional + `decodeIfPresent`，旧存档默认 nil=跟随全局；`CodingKeys` 加 textScale）；`SiteSettingsStore` 增 `defaultTextScale`（偏好键 `defaultTextScale`，默认 100）、站点 `textScale(for:)` / `setTextScale(_:for:)` / `setFollowDefaults` 清除覆盖；站点设置总览 summary token `text-scale:150%`；同步数据沿用 site-settings 现有编码（Optional 缺键安全，不加同步域）。
   - `SiteFontApplier.apply`: 注入 `{min, scale, family}`。
   - `site-font-inject.js`：保留现有「记录原内联值再还原」并用 `data-desire-font-base` 记录**元素原始计算字号 px**；算法：先整体还原上次标记元素（内联原值 + 删除 marker），若 `scale==100 && min==0 && !family` 直接结束（零 observer）；对每个有自有文本的元素 `base = 原始计算 fontSize`，`target = max(base * scale/100, min>0 ? min : 0)`；只有 target 与原始不同才 set `font-size: <target>px !important` 并记 marker；MutationObserver 250ms 去抖复扫子树；`html/body` 只承载 family，不缩放属性；不触碰 `img/svg/canvas/video/input/textarea/select` 的宽高（它们的字号可按文本缩放但宽高不改；`input` 无自有文本按现有 `hasOwnText` 跳过）。
   - UI：`SiteFontSheet` 加 `Text Scale` Picker（Follow Default · 75%…200%，当前生效值显示在 Follow Default 标签）；General 设置页默认值 Picker（`GeneralSettingsSection` 现有 SiteFont 区）；工具栏入口与工具条不变；AX id `sitefont.scale`；本地化三语。
   - 桥/工具：`POST /site-font`（现有 `setSiteFont` 处理）加 `textScale` 参数（`followDefaults` 清空）；`GET /site-settings?host=` 回显 `textScale`（生效/own/default 同现有字段口径）；`setSiteFont` 工具 schema/描述加 `textScale`；`/site-settings/overview` 带 token。不新增工具名（工具夹具不变，但描述更新后需跑夹具检查）。
   - 离屏快照：`sitefont`（SiteFontSheet，含三 Picker）。
4. **实现拆解**：pure `SiteFont` → `SiteSettings`/`SiteSettingsStore` → `SiteFontApplier` + `site-font-inject.js` → `SiteFontSheet`/`GeneralSettingsSection`/`SiteControlsView`/`SiteSettingsOverview` → 桥/工具/文档。harness 测试：clamp/resolve/isActive/site diff/旧设置解码缺键默认。
5. **验收矩阵**：
   - harness：SiteFont 新增约 12 断言（档位/边界/站点覆盖/旧数据解码/isActive）。
   - 定向 E2E `text-zoom`（≥10）：本地 fixture 页面含 h1/p/img（固定宽度）；初始 computed fontSize；通过桥设 `textScale=150` 后 h1/p fontSize=1.5×、img 宽度不变、body 布局宽度不整体缩放；SPA 动态插入节点 300ms 内被缩放；设 `minFontSize` + `textScale` 组合按 max 规则；设 100 恢复原始内联/计算字号；站点 A 设置不影响站点 B；桥/snapshot 回显字段；`sitefont` 离屏快照可拍。
   - 回归：`site-settings-center`、`reader-colors`（同站点设置域）、`execution-e2e` 中 zoom/tab 相关按改动面点名。
6. **风险与回退**：大 DOM 扫描性能（沿用现有 `querySelectorAll('*')`，仅 active 时挂 observer；每次重注入先 disconnect 旧 observer 防叠加）；页面脚本改字号会被 observer 重新缩放（与现有 minFontSize 同边界）；`!important` 覆盖页面内联（与现有行为一致，恢复用保存的原值）；失败回退：移除 `textScale` 注入字段/JS 分支，保留 min/family 旧行为。
7. **依赖与顺序**：无跨项依赖；批 B 可独立提交。

---

## ② Agent 基础

### ②-1 MCP 提示与资源工作台（Prompts & Resources Workbench）【P1】

1. **用户场景**：用户连了外部 MCP server，想直接看它提供的提示模板、填参数渲染后自己检查/发起对话，或直接读取它暴露的资源内容；现在只能看到名字/描述，prompt 要点「Insert into Agent」让 Agent 再去调 `mcpGetPrompt`，资源只能复制 URI，完全无法在界面里用。
2. **现状依据**：
   - `MCPCatalogSheet.swift:4-6` 明确只读、不新增网络调用；`:75-133` prompt 行只有 Insert into Agent 固定字符串与 Copy Name，resource 行只有 Copy URI；无参数表单、无渲染预览、无资源内容、无刷新。
   - `MCPStore.swift:747-839` 已有 `allPrompts()`/`allResources()`（只映射 server/name/description/uri），`getPrompt(server:name:arguments:) async -> String`、`readResource(server:uri:) async -> String`；原始 `serverPrompts`/`serverResources` 存 `[[String: Any]]`，含 arguments/mimeType 等信息未暴露。
   - Agent 工具定义 `BrowserToolProvider+Definitions.swift:2458-2483`（`mcpPrompts`/`mcpGetPrompt`/`mcpResources`/`mcpReadResource`）；桥 `AutomationServer.swift:1124` 只有 `/mcp` 配置与工具列表，无 catalog/prompt/resource 端点。
   - 状态：底层能力 **EXISTS**；用户工作台/桥 **MISSING**。
3. **设计契约**：
   - 新纯逻辑 `MCPCatalogCore`（Foundation-only，进 harness）：
     - 解析 `prompt` 原始字典 → `Prompt`（name、description、arguments: [Argument{name, description, required}]，未知类型忽略）；解析 resource 原始字典 → `Resource`（uri/name/description/mimeType，可空字符串归 nil）。
     - `validate(arguments:against:) -> Result<[String:String], Failure>`：required 缺失/空拒绝，未知参数忽略（或拒绝？默认忽略避免服务器新增可选参数导致表单过期；写明）；argument 值 trim 后最长 4,000 字符。
     - prompt 渲染结果规范：messages 转 `[role] content` 行；输出 `Preview{text, truncated}` 截断 20,000 字符并标记；resource 文本截断 60,000 字符并标记。
     - 资源名/保存文件名 sanitize（仅用于保存为用户文件，不含路径分隔；空名回退 `resource`）；服务名/URI 校验 helper。
     - `sort` 确定性排序（按 name/uri 排序，保证快照/桥输出稳定）。
   - `MCPStore` 增：
     - `catalog(serverName:) -> (prompts: [MCPCatalogCore.Prompt], resources: [MCPCatalogCore.Resource])`（从原始缓存映射，只含 enabled 服务器）。
     - `renderPrompt(server:name:arguments:) async -> Result<MCPCatalogCore.PromptPreview, MCPCatalogCore.Failure>`（内部复用现有 getPrompt 逻辑，但返回消息角色化文本与截断；HTTP/stdio 都支持；错误 `Error: ...` 语义不变；连接表修改留在 MainActor 串行）。
     - `readResourcePreview(server:uri:) async -> Result<MCPCatalogCore.ResourcePreview, MCPCatalogCore.Failure>`（校验 URI 属于该 server 的已拉列表，再调 readResource；不把二进制误解码，按现有文本/base64 说明返回；截断）。
     - `refreshCatalog(serverName:) async`（对已连接 server 重新 `prompts/list` + `resources/list`，成功替换缓存，失败保留旧缓存并返回错误；HTTP 与 stdio 都处理）。
     - `allPrompts()/allResources()` 保留兼容 Agent 工具（字段可补 arguments? 工具返回保持精简即可）。
   - 桥端点（`AutomationServer+Agent` 或 `+AgentData`，同步 `ep()` 文档与 `docs/BRIDGE.md`）：
     - `GET /mcp/catalog?server=<name>` → `{ok:true,server,prompts:[{name,description,arguments:[{name,description,required}]}],resources:[{uri,name,description,mimeType}]}`；未知 server `{ok:false,error:"unknown MCP server: <name>"}`。
     - `POST /mcp/prompt` `{server,name,arguments?:object}` → `{ok:true,text,truncated}` 或 `{ok:false,error:"Error: ..."}`；错误前缀统一。
     - `POST /mcp/resource` `{server,uri}` → `{ok:true,text,truncated}`。
     - `POST /mcp/catalog/refresh` `{server}` → 刷新后的 catalog（同 GET 形状）。
   - UI `MCPCatalogSheet` 重做（保留现有设置页入口）：
     - 顶部 Refresh 按钮 + loading/error 条；两段列表（Prompts / Resources，空态保留现有文案）。
     - Prompt 行可展开/点开成详情 sheet 或内联面板：按 arguments 生成 TextField（required 标记/说明），Render 按钮 → 渲染预览（滚动 Text、截断提示、复制、`Insert into Agent Draft` 用 `SendTo.agentDraft(renderedText)` 把**真正渲染结果**送进 Agent 草稿，不自动发送）；Copy Name 保留；AX ids `mcp.prompt.render`, `mcp.prompt.preview`, `mcp.prompt.insertDraft`。
     - Resource 行：Read 按钮 → 内联预览（loading/截断/错误）、Copy Text、Save to File…（NSSavePanel，默认 `StorageRoot.requiredDownloadsDirectory`，文件名 sanitize，重名拒绝覆盖/自动加序号）；Copy URI 保留；AX ids `mcp.resource.read`, `mcp.resource.preview`。
     - 参数输入表单状态不落盘；关闭 sheet 清空预览与敏感参数（不要把 argument 值写偏好）。
   - 工具目录：不新增工具名（已有四个），但更新 `mcpGetPrompt`/`mcpReadResource` 描述说明「UI 工作台也可直接渲染/读取」可选；工具夹具无需改名单。
   - 快照：`mcpcatalog`（打开带 fixture prompt/resource 的 sheet；用预览数据或已连接 fake server 都可，按既有快照模式写清）。
4. **实现拆解**：`MCPCatalogCore.swift`（Foundation-only + tests/main.swift SOURCES）→ `MCPStore` catalog/render/read/refresh（保留旧方法）→ 桥 + `ep()` + `BRIDGE.md` → `MCPCatalogSheet` 重做 + 本地化 + AX → E2E/快照。测试 fake MCP server（HTTP 或 stdio）需返回 prompts with arguments、resources text/binary；E2E 放 tests/mcp-catalog-e2e.py 并在 tests/targeted.json 登记。
5. **验收矩阵**：
   - harness：`MCPCatalogCore` +18 断言（解析/必填校验/未知参数忽略/排序/截断/prompt 消息拼接/resource 文件名清理/错误文案）。
   - 定向 E2E `mcp-catalog`（≥14）：连接 fake MCP server；`GET /mcp/catalog` 返回 prompt args 与 resource mime；缺 required 参数 `/mcp/prompt` 报错且不调用服务器；`/mcp/prompt` 返回渲染文本（角色前缀、参数替换）；`/mcp/resource` 返回文本、超长截断标记、未知 URI 报错；`/mcp/catalog/refresh` 后看到服务器新增 prompt（fixture 可动态切换）；`mcpcatalog` 离屏快照可拍；Agent 工具 `mcpGetPrompt`/`mcpReadResource` 回归仍通过（`agent-eval` 相关若覆盖）。
   - 回归：`mcp-edit`、`mcp-oauth`、`mcp-reverse`、工具夹具/路由静态闸门。
6. **风险与回退**：MCP server 可能只支持 tools 不支持 prompts/resources（列表为空保持空态，不报错）；getPrompt 返回非文本内容/空 messages（显示 `(empty prompt)` 或说明）；刷新与并发 reconnect 串行在 `@MainActor`；stdIO 进程崩溃/错误第二次调用要保留旧缓存；回退：移除新端点/表单，保留旧只读 Sheet（旧方法不变）。
7. **依赖与顺序**：不依赖其他项；批 B。可与 ①-1 并行提交。

---

## ③ 浏览器 + Agent 融合

### ③-1 工作流 2.3：输入参数 + 步骤重试/超时（旗舰）【P0】

1. **用户场景**：一条工作流（如「打开订单页，按订单号查详情，导出」或「打开站点搜索关键词」）需要每次传入不同输入（订单号、关键词、日期），而不是每次改录制值或靠前面页面抽取；页面慢/偶发抖动时，希望某个等待/打开步骤能设置超时与最多重试几次，失败历史能看出重试过几次。手动运行时可填参数（敏感参数用密码框且不落盘）；定时/离屏运行使用默认值；桥与 Agent 工具可传非敏感参数。
2. **现状依据**：
   - `Workflow.swift:8-23` 只有名字/host/startURL/steps/profileID/containerID，无工作流级 inputs；`Step`（`:25-59`）有 sensitive/assertion/repeatCount/variableName/extractMode 等，无 retry/timeout。
   - `WorkflowVarsCore.swift:1-260` 只有 `{{name}}` 语法/插值/抽取值清洗；`WorkflowPlayer.swift:57-70` 上下文 `variables` 初始为空，只由 extract 填充；`WorkflowLogic.stepsForReplay`（`Workflow.swift:248-265`）只填充敏感步骤的 `values[step.id]`。
   - `WorkflowFlowCore.swift:6-10` 只有 maxNesting/repeat/executionLimit/maxSteps；`WorkflowPlayer.swift:84-96` 步骤失败直接 fail，无重试；等待超时写死：navigate `waitForLoad` 20s（`:607`）、openTab 10s（`:231`）、waitFor 10s（`:298`）。
   - `WorkflowScheduledRunner.swift:12-35` 传 `values: [:]`，仅预检 sensitive/cross-tab；`WorkflowPanel.swift:320-438` 运行 sheet 只收集 sensitive 步骤值；桥 `/workflow/run`（`AutomationServer.swift:516`、`AutomationServer+AgentData.swift:1322-1362`）只收 `values` step-id map；工具 `runWorkflow`（`BrowserToolProvider+Definitions.swift:582-589`）只有 `values`。
   - 状态：**MISSING**（输入参数/retry/timeout）。
3. **设计契约**：
   - 模型（`Workflow.swift`，全部 Optional 旧数据缺键安全）：
     - 新 `struct Input: Codable, Equatable, Sendable { var name: String; var description: String? = nil; var defaultValue: String? = nil; var required: Bool = false; var sensitive: Bool = false }`；`Workflow.inputs: [Input]? = nil`。
     - `Workflow.Step` 增 `var retryCount: Int? = nil`（0…3）、`var timeoutSeconds: Int? = nil`（1…60）；`WorkflowRunStep` 增 `var attempts: Int? = nil`（旧历史缺键 nil）。
     - `Workflow` init 加默认 `inputs: [Input]? = nil` 参数（保持旧调用兼容）。
   - 纯逻辑（`WorkflowVarsCore` 内或新 `WorkflowInputsCore`，Foundation-only 进 harness）：
     - 输入校验：`validateInputs(_:) -> Result<[Input], Failure>`：count ≤16；名字 `isValidName` 去空白后原样（不许前后空白）；重复名拒绝；`sensitive && !(defaultValue ?? "").isEmpty` 拒绝（`.sensitiveDefaultForbidden`）；defaultValue 限 4000 字符（超出拒绝而不是静默截断）；description 限 500 字符；`required` 且敏感仍合法（运行时必填）；声明输入名与任何 extract 步骤的 `variableName`/tab handle 冲突 → 拒绝（校验函数接收 steps 或 `WorkflowEditCore` 联检）。
     - 运行时解析：`resolveInputs(inputs:provided:) -> Result<[String:String], Failure>`：未知 provided 名报 `.unknownInput(name)`；每个声明输入取 provided（非 nil，即使空串也视为提供？required 时空串拒绝 `.missingRequired(name)`；非 required 空串允许）否则 defaultValue ?? ""；输出截断/长度校验 4000；返回非敏感+敏感全部值（仅内存）。摘要 helper：`inputSummary(name:value:sensitive:)` 绝不回显值（非敏感可显示 `input order=…`？为安全统一 `input order (N chars)` 更稳；计划写「运行历史/日志只记名字与长度，不记值」）。
     - 重试/超时校验：`validateStepTiming(step) -> Failure?`：`retryCount` 若存在必须 0…3；`timeoutSeconds` 若存在必须 1…60 且 kind ∈ {navigate, openTab, waitFor}；控制流标记步（if/else/endIf/repeat/endRepeat）带任意 timing 拒绝；`WorkflowLogic.isValid` 与 `WorkflowEditCore` 所有编辑入口（insert/update/replace/flowValidation）复用同一校验，失败原因可本地化显示。
     - `WorkflowEditCore` slot 参数添加 retryCount/timeoutSeconds，`updated`/`inserted`/`replaced` 支持；`AutomationServer+AgentData.workflowEdit` 接收并透传；`/workflow/edit` 文档更新。
   - 回放执行：
     - `WorkflowPlayer.run(_ workflow: Workflow, values: [UUID:String], inputs: [String:String] = [:], ...)`：先 `resolveInputs` 得 inputVars（失败 immediate fail result + 历史记录，不跑页面）；`WorkflowPlaybackContext.variables = inputVars`；extract 覆盖已有变量逻辑不变（但声明冲突已在编辑时拒，运行时 extract 若同名仍覆盖? 计划禁止声明冲突，历史工作流可能已有 extract 后同名；运行时按现有覆盖即可）。
     - 输入不可出现在失败截图/历史/日志：StepResult message 不包含插值后的 URL/输入值（沿用 v0.9.27 的摘要口径；navigate 的 message 用 `"navigated"`/`"already there"`，openTab summary 不含 URL；断言模板 expected 仍用 safeAssertionDetail 掩码）。
     - 重试：`performWithRetry(step...)`：attempts 从 1；每 attempt 调 `perform`；失败且 attempts ≤ retryCount 时 `Task.sleep(300ms)` 后重试（不再对控制流标记）；最终 StepResult 的 attempts=实际次数、message 若 >1 次失败追加 `（attempts: N）`（本地化格式串参数顺序注意）。总尝试上限 `WorkflowFlowCore.maxTotalAttempts = 1000`；逻辑步上限/循环/嵌套不变；flow 失败时仍产生失败截图。
     - 超时：`perform` 等待调用使用 `stepTimeout(step, default:)`：navigate `waitForLoad(timeout: step.timeoutSeconds ?? 20)`（首段进入 startURL 的 waitForLoad 也可用第一步 timeout? 简化：首段 waitForLoad 用默认 20 或第一步 timeout if navigate；写清）；openTab `waitForLoad(timeout: step.timeoutSeconds ?? 10)`；waitFor `waitForElement(timeout: step.timeoutSeconds ?? 10)`；其他步骤忽略 timeout（校验已拒，旧数据若自带未知值按钳制/默认防御）。
     - 运行历史 `WorkflowRunStep` 序列化 `attempts`（Optional），`WorkflowHistorySheet` 展示 `×N` 重试标记（若 >1）；旧记录 nil 不显示；`WorkflowRunRecord`/桥 `/workflow/runs` JSON 带 attempts（可选字段）。
   - 各入口：
     - 手动 `WorkflowRunSheet`：显示工作流 inputs 区（非敏感 TextField、敏感 SecureField、默认值预填、description 文案、required 标记），校验缺参显示错误；运行传 `inputs` + 既有 sensitive step values（旧敏感步骤机制保留）；值不写偏好/Workflow；sheet 关闭清空。成功后结果视图显示每步 attempts/重试 badge。
     - 编辑器：`WorkflowStepEditorSheet` 加 Inputs 编辑区（新增/删除/改名/默认值/required/sensitive/description；保存前 core 校验；sensitive 默认值输入禁用）；步骤 timing 编辑区（重试次数 Stepper 0–3、超时 Picker 默认/1/2/3/5/10/15/20/30/60 仅适用于 navigate/openTab/waitFor；控制流步隐藏）并更新 `workflowedit` 快照。
     - 定时/离屏：`AgentScheduler.scheduleWorkflow` / `WorkflowPanel.schedule` 预检：若存在敏感输入（任何）或 required 输入且 `defaultValue` 为空 → 不允许排程并提示；`WorkflowScheduledRunner.run` 兜底同样预检（`recordPreflightFailure`，index 0/kind navigate 或首个输入相关 kind，消息明确 "scheduled runs cannot fill sensitive inputs" / "required input needs a default value: <name>"），通过后 `resolveInputs(inputs:provided:[:])` 得默认值传入 `WorkflowPlayer.run`；off-screen 同样拒绝跨标签/敏感步骤（既有）。
     - 桥 `POST /workflow/run`：新增 `inputs?:{name:string}` 参数（与 `values` 并存），透传 `WorkflowPlayer.run`；`/workflow/run-offscreen` 可用 `inputs`？简化：off-screen 仅默认值（与定时一致），若传 `inputs` 则报错不支持，避免无人值守喂敏感；文档写清。`/workflow/edit` 新增 `op:"inputs"`：`inputs:[{name, defaultValue?, description?, required?, sensitive?}]` 整表替换，通过 core 校验，失败返回 `{"error":...}` 不动文档；`op:"update"` 支持 `retryCount`/`timeoutSeconds`（传 `null` 清除可选字段）。`/workflow` 列表返回 inputs 定义（绝不返回输入值）；`listWorkflows` 工具描述/返回 inputs 名称/required/sensitive（不返回默认值？默认值非敏感可返回，敏感无默认；返回 name/description/required/sensitive/defaultPresent 即可）、`runWorkflow` 工具 schema 加 `inputs`（仅非敏感；若提供敏感 input 名返回 `Error: ...`），工具描述更新。
   - 文档/本地化：`BRIDGE.md` `/workflow/run`/`/workflow/edit` 新字段；`WorkflowPanel` 本地化；`WhatsNew` 亮点。
4. **实现拆解**：模型 Optional 字段 + WorkflowVarsCore 输入/时序校验与单元测试 → WorkflowEditCore/Store/editor → Player 执行（inputs 初始化、retry/timeout、attempts 记录）→ RunSheet/History/定时预检 → 桥/工具/文档 → E2E/E97/快照。改动文件：`Workflow.swift`、`WorkflowVarsCore.swift`、`WorkflowEditCore.swift`、`WorkflowStore.swift`、`WorkflowPlayer.swift`、`WorkflowScheduledRunner.swift`、`WorkflowPanel.swift`、`WorkflowStepEditorSheet.swift`、`WorkflowSkillExport.swift`、`AutomationServer.swift`、`AutomationServer+AgentData.swift`、`BrowserToolProvider+Definitions.swift`、`AgentScheduler.swift`（若排程预检在此）等。
5. **验收矩阵**：
   - harness：工作流纯逻辑 +约 20 断言（输入校验/同名拒绝/敏感默认拒绝/resolve 必填/未知名/长度；retry/timeout 边界/控制流拒绝/旧数据缺键解码；attempts 兼容）。
   - 定向 E2E `workflow-params`（≥18）：本地 fixture 两页/带输入表单页面；桥创建带 inputs 的工作流（`op:inputs`）→ 列表返回定义不含值；手动/桥 `/workflow/run` 传 `inputs` 插值到 URL/输入/断言期望、历史无值；缺 required 报错不运行；敏感输入经桥 `inputs` 可运行、历史/运行记录/失败截图不含值，且 `runWorkflow` 工具传敏感输入被拒 `Error:`；extract 与 input 同名被编辑校验拒；scheduled/offscreen 用默认值成功，缺默认/敏感预检写失败历史不运行；offscreen 传 inputs 被拒；`retryCount` 页面第一次元素未出现/第二次出现成功（fixture 延迟或失败注入），结果 `attempts=2`；`timeoutSeconds` 短超时失败/足够超时成功（如 waitFor 元素 1.5s 后出现，timeout=1 失败 timeout=3 成功）；历史 attempts 展示/旧历史解码；`workflowedit` 快照更新；回归 `workflow-flow`、`workflow-assert`、`workflow-edit`、`workflow-vars`、E96。
   - E97 `workflow-inputs`（agent-eval 脚本化模型）：让 Agent 用 `listWorkflows`/`runWorkflow` 对带非敏感 inputs 的工作流传参运行；验证工具描述/错误前缀/输入不落历史；登记 `CASES` + `check-eval-registry.py`。
   - 快照：`workflowedit`（inputs/timing 区）、`workflowrun`（输入表单与 attempts 结果，若已有命名沿用；否则新增）。
6. **风险与回退**：敏感值泄漏到历史/截图/错误消息（统一摘要、错误只回显变量名；E2E 断言 raw dump 不含 secret）；输入展开 URL 过长/含控制字符（resolve 校验控制字符拒绝/长度限 4000）；重试放大耗时/副作用（每步最多 4 次，总尝试 1000，重试只针对执行失败；点击等有副作用步骤重试可能重复点击——UI 标注风险并提供 0 默认，E2E 只测等待/导航幂等步骤）；旧工程缺键（Optional + decodeIfPresent）；回退：关闭新输入 UI/预检字段，旧步骤字段 nil 不影响回放。
7. **依赖与顺序**：批 A 先做；是旗舰，先落模型/core/Play/测试，再接 UI/定时/工具。后续 ④-1 Webhook 可独立并行，但同批先后提交。

---

## ④ 浏览器替人干活

### ④-1 Webhook 2.0：时间戳防重放 + 多密钥轮换窗口【P1】

1. **用户场景**：外部系统（CI/脚本/服务）通过本机 webhook 触发任务，需要防抓包重放与过期请求；轮换签名密钥时希望旧发送方在宽限期继续工作，而不是一刀切断掉；任务卡/桥能看到当前与上一把密钥的提示和到期时间。
2. **现状依据**：
   - `WebhookSignatureCore.swift:7-60` 只有单 secret、body-only HMAC-SHA256、`X-Desire-Signature-256`；无 timestamp、无 nonce/重放缓存。
   - `WebhookTriggerServer.swift:196-208` 验签后直接评估 conditions/fire；没有时间/重放检查。
   - `AgentScheduler.swift:105-125` `TaskTrigger` 只有 `token`/`signingSecret`；`AutomationServer+Agent.swift:134-186` 的 `/agent/tasks/webhook/signing` actions `enable|disable|rotate|set`；`rotate` 直接覆盖 `signingSecret`，旧 secret 立刻失效；`TaskTriggerCenter.swift:179-190` 只输出一个 hint；`AgentTasksView.swift` 表单/卡片只有单 secret 输入与 rotate 按钮。
   - 状态：单密钥 HMAC **EXISTS**；timestamp/replay/multi-key **MISSING**。
3. **设计契约**：
   - 纯逻辑 `WebhookSignatureCore`（扩展）：
     - 常量 `timestampHeaderName = "X-Desire-Timestamp"`、`timestampToleranceSeconds = 300`、`replayWindowSeconds = 600`、`maxReplayEntries = 2048`；`timestampPayload(timestamp:body:) -> Data` = `String(timestamp).utf8 + "." + body`（明确格式，文档写清）。
     - `parseTimestamp(_ raw: String?) -> Int?`：仅十进制整数、非负、长度合理；`isTimestampFresh(timestamp:now:) -> Bool`（`abs(now - timestamp) <= tolerance` 秒，时钟偏差双向 300）。
     - `signature(timestamp: Int, body: Data, secret: String) -> String`（对 timestampPayload 计算）；保留旧 `signature(body:secret:)` 兼容；`verify(header:timestampHeader:body:secret:)`：当提供 timestampHeader 时按新公式验签，旧无 header 时保留 body-only（供 requireTimestamp=false 的旧任务与旧测试）。提供 `verify(header:body:secret:requireTimestamp:timestampHeader:now:) -> VerifyResult` 枚举 `ok(usedTimestamp)/missingTimestamp/badTimestamp/staleTimestamp/invalidSignature`（内部常数时间比较）。
     - `ReplayGuard` 纯逻辑（Foundation-only；内存状态由 server 持有）：`struct Entry { taskID: UUID; timestamp: Int; signatureDigest: String; seenAt: Int }`；`checkAndRecord(entries:inout..., taskID,timestamp,header,now) -> Bool`（同 key 在 `replayWindowSeconds` 内重复 → false；超窗或超 2048 条按时间/插入顺序淘汰；调用方以锁/主 actor 保护）；测试时钟注入 now。
     - `newSecret`/`normalizedSecret`/`secretHint`/`status401` 复用；401 统一通用体不区分原因，skip reason 区分 `timestamp-missing`/`timestamp-stale`/`signature-invalid`/`replay-detected`。
   - 模型 `TaskTrigger`（`AgentScheduler.swift`）：
     - 新 Optional `requireTimestamp: Bool? = nil`（nil/false = 不要求；true 要求 timestamp）；`previousSigningSecret: String? = nil`、`previousSecretExpiresAt: Date? = nil`（旧文件缺键安全，均 Optional decodeIfPresent）。
     - 校验/执行核：当 `requireTimestamp == true`，请求必须带合法新时间戳并按 timestampPayload 验签（当前或 previous）；当 `requireTimestamp != true`，保持旧 body-only 验签（即使带 timestamp header 也按旧公式，文档说明：迁移任务需显式 enable requireTimestamp + 新发送方签名；提供桥/UI 开关）。未知 timestamp 格式 → 401。
     - 密钥校验：当前/previous 都归一化验签；previous 仅当 `previousSecretExpiresAt == nil || now <= expiresAt` 时接受，过期自动不可用（过期字段清理可选）。
   - 桥（`AutomationServer+Agent.swift` `/agent/tasks/webhook/signing` 扩展 + `ep()` 文档）：
     - task create/update trigger 输入支持 `requireTimestamp`（以及 signingSecret 现有字段）；任务触发 summary（`TaskTriggerCenter.swift`）返回 `requireTimestamp: Bool`、`signingSecretHint`、`previousSecretHint?`、`previousSecretExpiresAt?`（ISO 或 epoch？现有约定看 summary；用 epoch/ISO 明确），绝不返回完整密钥。
     - signing actions：
       - `enable` / `set`（secret or generate）：设置当前 secret；`requireTimestamp` 可由参数/单独 action 设置？define `enable` 参数 `requireTimestamp?:bool` 更新；`set` 保持；完整 secret 仅成功时返回一次。
       - `rotate`: 参数 `graceHours?:int` 默认 24、钳 0…168；把旧 `signingSecret` 移到 `previousSigningSecret`，`previousSecretExpiresAt = now + graceHours*3600`（graceHours==0 则清空 previous）；生成新 `signingSecret = newSecret()`；返回新 secret + hint + previousHint/expiresAt（若适用）。若无旧 secret 则等同启用新 secret。
       - `retire`: 清除 previousSecret/expiresAt。
       - `disable`: 清空 current + previous + expiresAt（或保留？disable 签名校验，清空密钥更安全；明确）。
       - 非法 action/密钥返回错误；`POST /agent/tasks/webhook/signing` 文档更新，参数加 `graceHours?:int`，`action` 枚举加 `retire`。
   - UI（`AgentTasksView.swift` 任务编辑表单/任务卡）：
     - 表单增加 `Require timestamp (anti-replay)` Toggle（仅 webhook）、显示当前 secret hint/上一把 hint 与到期；rotate 按钮调用带默认 graceHours=24（或选择 0/1/24h 菜单）；`Retire old key` 按钮；状态/错误文案本地化；AX ids `task.trigger.requireTimestamp`, `task.webhook.retireSecret` 等。
     - 不影响旧任务：旧 `signingSecret` 无 requireTimestamp 继续 body-only 验签；UI 打开旧 webhook 任务时 toggle 默认关。
   - 兼容迁移：`BRIDGE.md` 增加 timestamp 头、payload 规则、错误/跳过原因、rotate grace 说明；任务表单快照 `agenttasks`/`agenttaskeditor` 更新；旧 E2E `webhook-signature` 回归需按新语义调整（旧 body-only 仍通过；rotate 后旧密钥在 grace 内仍可用，测试显式 graceHours=0 验证立即失效）。
4. **实现拆解**：`WebhookSignatureCore` 扩展 + `ReplayGuard` → `AgentScheduler.TaskTrigger` 字段/解码 → `WebhookTriggerServer` 验签顺序（timestamp → signature → replay → conditions → fire；所有失败写 skip reason、不触发/不评估条件/不占节流）→ `/agent/tasks/webhook/signing`/create/update/summary → UI `AgentTasksView` → 文档/E2E。pure 测试 `ReplayGuard` 时钟推进/淘汰；E2E fixture 本地 HTTP 调用 webhook 端口（现有 `webhook-signature-e2e.py` 模式）。
5. **验收矩阵**：
   - harness：`WebhookSignatureCore` 新增 +16 断言（timestamp parse/边界 ±300/未来/过期；timestampPayload 签名与旧 body 签名不同；verify 各失败枚举；ReplayGuard 重复/窗口过期/容量淘汰/不同 task 隔离；secret 规范化）。
   - 定向 E2E `webhook-replay`（≥16）：创建 webhook 任务 enable + requireTimestamp；正确 timestamp+签名 200 fired；缺 timestamp 401 不触发/不占节流/记录 skip；过期/未来超 300s 401；错误签名 401；同一请求 2 秒内重放 401 且不触发（skip replay-detected）；不同 task 同签名不互相影响；graceHours=24 rotate 后旧 secret 仍可验签、新 secret 可用、hint/expires 正确；显式 graceHours=0 后旧 secret 401；retire 后旧 401；disable 后无要求且不验签；旧任务无 requireTimestamp body-only 行为回归仍过；`agenttasks`/`agenttaskeditor` 快照；不泄露密钥。
   - 回归：`webhook-trigger`、`task-conditions`、任务运行/审批相关现有测试、`check-routes`、`BRIDGE.md` ep 断言。
6. **风险与回退**：兼容旧发送方（默认 requireTimestamp=false，body-only）；时间漂移/时钟错误（±300s 文档说明、错误提示 skip reason；测试注入 now）；内存 replay 缓存重启丢失（窗口外重放仍靠 timestamp；文档说明）；grace 旧密钥泄露窗口（默认 24h 可传 0，UI 提供 Retire）；旧任务 JSON 缺键（Optional decodeIfPresent）；回退：关闭 requireTimestamp 校验分支/清 previous 字段，旧 HMAC 路径不受影响。
7. **依赖与顺序**：无 ③ 依赖；批 B。可与 ②-1/①-1 并行。

---

## ⑤ VideoPro

### ⑤-1 调色 3D LUT 烘焙导出（.cube）+ 跨片段批量复用【P1】

1. **用户场景**：剪辑时用滑杆 + 已有 LUT 调出了喜欢的色调，想复用为 `.cube` 给其他片段、其他工程或其它软件（如调色/合成）；或者想把一个 LUT 批量套给同工程多个视频片段，而不是逐个选。
2. **现状依据**：
   - `TimelineCore.swift:1735-1810` `ColorGrade`（滑杆 + preset + lutPath + lutIntensity）与 `ColorLUT`（解析 `.cube`、identity、顶点数组）；`ColorGrading.swift:16-145` 提供 `apply(grade,lut,to:)` 与 `loadLUT/importLUT`，只有解析/读取/复制入受管目录，**没有 `.cube` 写出**。
   - `VideoEditorStore.swift:898-912` 仅 `importColorLUT(from:on:)` / `removeColorLUT(on:)` 单片段；`VideoProCommands.swift:1186-1257` color 动作仅 `set|preset|clear|lut|lutoff`；`MultiTrackEditorView.swift:2992-3019` 调色检查器只有 Choose LUT/Remove LUT。
   - 状态：**MISSING**（LUT 烘焙导出与批量复用）。
3. **设计契约**：
   - 纯逻辑：`TimelineCore.ColorLUT` 增加 `static func cubeText(title:dimension:rgba:) -> String`（或新 Foundation-only `ColorLUTCubeCodec` 放该文件；`LUT_3D_SIZE n`、`DOMAIN_MIN 0 0 0`、`DOMAIN_MAX 1 1 1`、`TITLE "..."` 去引号/换行/限 60 字、每行 `%.6f %.6f %.6f`，顺序红最快与 parser 一致）；`ColorLUT.parse(cubeText)` 往返测试（identity / 随机顶点容差 1e-5）；dimension 默认 17 可选 33（范围 2…64 与 parser 一致）。
   - 烘焙 Service（`ColorGrading`，CoreImage）：`static func bakedLUT(grade: TimelineCore.ColorGrade, existingLUT: TimelineCore.ColorLUT?, dimension: Int = 17) -> Result<TimelineCore.ColorLUT, Error>`：生成单位立方体的输入像素（可一幅宽=dimension、高=dimension*dimension 或逐行，按 CI 安全尺寸），通过 `ColorGrading.apply(grade.withExistingLut, to:)`（含滑杆 + 已有 LUT 混合；注意 apply 的 inputImage 色彩空间与 sRGB 查表口径）渲染到 `CIContext`（sRGB 8-bit? LUT 精度 8-bit 输出可能量化；用 16-bit/float 上下文读取若可行，计划要求 16-bit float renderer 至少精度 10-bit；实现细节：`CIContext(options: [.workingColorSpace: CGColorSpace(name: .sRGB)!])` + `render` 到 RGBAf/RGBAh 或 8-bit 验证；测试 identity 烘焙误差 ≤2/255，已知调色烘焙回放与原合成色差在阈值内）；全中性 grade（`normalized == nil` 且无 LUT）拒绝；`ColorGrade` 颜色空间 clamp 0…1 输出。
     - 注意：烘焙的是**当前片段完整 grade 的滑杆 + 已有 LUT**；`lutIntensity` 生效；结果 LUT 不包含 `lutPath` 引用自身，导出后片段原设置不变（不自动改写片段）。
   - Store/命令：
     - `VideoEditorStore.exportLUT(clipID:UUID, to:URL, dimension:Int = 17, title:String?) throws`：读取片段 `colorGrade`（无/中性报错）、加载已有 LUT（同合成器路径 `loadLUT`，失败报错）、调 `ColorGrading.bakedLUT`、写 `.cube` 先 `.partial` 再原子替换（不覆盖已存在? 用 NSSavePanel 选新文件；绕过 UI 的桥允许覆盖? 写临时+替换，保留用户旧文件? 计划：若目标存在桥/命令直接原子覆盖前写 `.bak`? 按项目规则原地写前 `.bak`；LUT 导出通常新文件，若存在则先 `.bak`）；返回 path/dimension/bytes。
     - `VideoEditorStore.applyLUTToClips(ids:[UUID], path:String) throws -> Int`：导入/定位受管 LUT（复用 `ColorGrading.importLUT` + 校验 `loadLUT`），对匹配的视频/图片片段设置 `lutPath=managed.path, lutIntensity=1`（保留各片段已有滑杆/预设），统计更新数；一次性记录 undo（若 store 有 project/undo 机制则用一次 undo 快照；否则新增快照栈方法并测试一步 undo 恢复所有片段 LUT）；id 为空或含未知 id 报错不部分写；`allVideoClips` helper（桥 `ids` 省略时应用到全部视频轨片段? 明确：桥要求显式 `ids` 或 `allVideoClips:true`，二者互斥；UI 提供“Apply LUT to all clips”确认）。
     - 命令 `VideoProCommands.swift` color action：新增 `op:"exportlut"`（id + path + dimension? + title?；校验 path 扩展 `.cube`? 不强制）、`op:"applylut"`（path + ids? 或 allVideoClips?:true；返回 updated 数）；`VideoProCommands` 参数文档字符串更新；`docs/BRIDGE.md` `/video/edit` 描述与工具 `editTimeline`/`VideoProCommands` 文本同步（改 `BrowserToolProvider+Definitions.swift` 中 video 工具描述）。
     - UI `MultiTrackEditorView` ColorInspector：`Export LUT…` 按钮（NSSavePanel 默认名 `DesireGrade.cube`，允许 17/33 选项菜单或简单 17）；`Apply LUT to All Clips` 按钮（选 `.cube` 后确认，一步 undo，toast 数量）；错误文案本地化；AX ids `video.lut.export`, `video.lut.applyAll`。
   - 快照/审计：`video-lut` 快照不需要新面板，可复用/新增调色检查器 sheet 快照若现有机制支持；至少桥/UI 入口截图计划注明。
4. **实现拆解**：ColorLUT `.cube` codec（Foundation-only）+ tests → ColorGrading.bakedLUT（CIContext 采样，注意颜色空间与线程，失败回退）→ VideoEditorStore export/apply/undo → VideoProCommands + UI → 工具/桥文档 → E2E。E2E `video-lut-export`（≥12）：用 fixture 图片/色块 + `new`/`addclip(image)`/`color set`（曝光/对比/LUT intensity）→ `/video/edit color op exportlut path` 生成 `.cube`；解析文件头 `LUT_3D_SIZE 17` / 行数 4913 / domain 行；对已知颜色回放烘焙 LUT 与直接调色色差阈值；导入已有 LUT（小 fixture）后烘焙包含两者效果；全中性拒绝且不落文件；`applylut` 到两片段后 state 两者 lutPath 相同且 lutIntensity=1、旧片段滑杆保留；`allVideoClips` 作用所有视频片段；一步 undo 恢复 applylut 前；不存在的 id/坏 LUT 拒绝且不部分写；`exportlut` 不改片段原 grade；`Original` 差异；回归 `video-pro-e2e.py canvas/export`、`video-scopes`、`video-alpha-export`、既有 color/LUT 测试。
   - harness：codec roundtrip/边界/escape/title、LUT 校验、apply target 解析（ids vs all）纯逻辑若拆出。
5. **验收矩阵**：见上（harness +≥10；定向 E2E ≥12；回归 `video-pro-e2e`、`video-color`/existing tests、`video-alpha-export`；若新增工具参数不改工具名，夹具核对描述变更）。
6. **风险与回退**：CoreImage 烘焙颜色空间/伽马导致与预览偏差（先用 identity 烘焙误差 ≤2/255 + 已知 grade 回放阈值做 gate；失败则把烘焙路径标为仅 sRGB 并在 UI 说明/回退隐藏按钮）；33³ 采样时间（同步 detached 但需进度/上限，默认 17，33 可选并测试耗时）；undo 一步实现（确认 store 快照机制；若无法可靠分组则只保留单片段 import 路径和导出，裁剪批量 apply）；LUT 解析 memory 64³ 大文件限制沿用 `maxDimension=64`；`.cube` 写文件异常不覆盖原目标（`.partial` + 原子替换，必要时 `.bak`）。
7. **依赖与顺序**：批 C，独立于其他项；先 codec 再烘焙再 UI/命令。

---

## ⑥ ImagePro

### ⑥-1 批量 EXIF / 隐私清理（文件夹级）【P2】

1. **用户场景**：整理一批照片准备发布/交付时，想一次清除全部 GPS 位置（或全部元数据）并写入统一的版权/作者/关键词，而不用逐张打开 EXIF 面板；源文件必须保留不动，处理结果落到新目录并带清单。
2. **现状依据**：
   - `ImageEXIF.swift:96-132` 单文件 `write(to:title:artist:copyright:description:keywords:clearGPS:clearAll:)` 用 CGImageSource/Destination 复制属性不重编码；`ImageEXIFPanel` 单文件 sheet；Agent `imageInfo` 只读 EXIF（`BrowserToolProvider+Definitions.swift:409`），无写工具。
   - `ImageBatchEditJob`（`ImageBatchEditCore.swift:5-15`）字段仅 folder/presetName/format/quality/longEdge/recursive；`ImageBatchEditStore` 批量格式/缩放；`ImageBatchJobStore.swift` 批量动作回放/水印；均无元数据编辑；`ImageBatchEditCore.supportedInputExtensions` 含 jpg/jpeg/png/heic/tiff/tif/webp/gif/psd。
   - 状态：单图 **EXISTS**；批量 EXIF/隐私清理 **MISSING**。
3. **设计契约**：
   - 纯逻辑 `ImageBatchEXIFCore`（Foundation-only，进 harness）：
     - `Job` struct：id/folder/output/recursive/limit=200/format filters? fields title/artist/copyright/description/keywords/clearGPS/clearAll/createdAt/conversationID?（若 UI 直接调用不落盘也可保留 Codable 供任务记录）。
     - 校验：folder 存在且是目录；output 默认 `folder/MetadataCleaned`（若 output 指向源文件所在目录或文件夹本身 → 拒绝覆盖/原地，必须新目录；绝对/标准化比较）；limit 1…200；`clearAll` 与字段共存允许但 `clearAll` 优先（写入前文档/UI 提示）；keywords 解析复用 `BookmarkBatchEdit`? 或简单逗号/顿号分割 + trim + 去重 + 限 50 个/每个 ≤100 字符（纯函数）；字段值长度限 500；无任何操作（无字段且无 clearGPS/clearAll）拒绝。
     - 输入筛选：`inputFiles` 支持 jpg/jpeg/png/heic/tiff/tif；递归按现有 `ImageBatchEditCore.inputFiles` 风格但跳过输出目录（防递归自吃）；不支持的扩展（gif/webp/psd/其它）计入 skipped 列表而非失败。
     - 输出命名：`ImageBatchEXIFCore.outputURL` 同 basename 扩展名；避免覆盖已存在文件（追加 `-2` 等）；manifest 结构 `{version:1, folder, output, processed, total, skipped, failures, files:[{source,output,renamed?}], fieldsApplied, cleared}`。
   - Service `ImageBatchEXIFService`（App side, ImageIO/CGImageDestination）：
     - 复用 `ImageEXIF.write` 的能力但**写到新 URL**（新 `ImageEXIF.writeCopy(from:to:...)` 或 core 参数扩展，不修改源；使用 `CGImageDestinationAddImageFromSource` 保留编码数据/像素；JPEG/HEIC/TIFF/PNG 属性字典操作与现有一致；`clearAll` 移除 Exif/TIFF/IPTC/GPS/XMP；`clearGPS` 移除 GPS；字段写入 Artist/Copyright/UserComment/Caption/Keywords，沿用现有 key 选择）。
     - 逐文件 `Task.detached`/后台执行（不阻塞主线程），进度回调 processed/total；单文件失败记录 failure 不中止其他（与 batch edit 一致）；不修改源文件（只读 source）；输出目录提前创建；结束时写 manifest.json（原子写）。
     - 取消/上限：limit 200；UI 可 Task cancel（若取消记录 partial manifest? 简化：取消前不写 manifest 或写 processed 计数；按项目 batch 惯例写当前状态）。
   - UI：在 ImagePro 菜单/批量入口新增 `Batch EXIF / Privacy…` 打开 `ImageBatchEXIFSheet`（选择文件夹/输出目录默认同父 `MetadataCleaned`、recursive、limit、字段输入、clearGPS/clearAll 警告、Run/Cancel、进度与结果摘要/打开输出目录）；或复用到批量编辑窗口加一栏；本地化三语；AX ids `imagebexif.folder`,`imagebexif.clearGPS`,`imagebexif.clearAll`,`imagebexif.run`；离屏快照 `imagebatchexif`（sheet 初始/参数态）。
   - 桥：`POST /image/batch-exif`（params folder, output?, recursive?, limit?, title?, artist?, copyright?, description?, keywords?:string|[string], clearGPS?:bool, clearAll?:bool）同步执行（≤200）返回 `{ok:true, output, processed, skipped, failed, manifestPath, files:[...]}`；参数错误/验证失败 `{ok:false,error}`；工具不新增（或可在 image 工具描述提及? 计划不新增工具名，保持工具夹具简单；如资源允许可加 `batchExif` 工具但本版不做以免扩展评估面；桥供自动化与 UI 后端）。`docs/BRIDGE.md` + `ep()` 文档。
4. **实现拆解**：`ImageBatchEXIFCore.swift`（Foundation-only + tests/main.swift SOURCES）→ `ImageEXIF.writeCopy`/service → `ImageBatchEXIFStore` 或直接 service @MainActor wrapper + sheet → 桥 + 文档 → E2E/快照。测试 fixture：用 Swift 小工具或 Python 生成含 GPS/Artist/Keywords 的 JPEG 与 PNG（可用 `sips`/swift ImageIO；E2E 可复用 `tools/` 新建 `tools/exifprobe.swift` 或 Python subprocess swiftc；实现时定）。
5. **验收矩阵**：
   - harness：`ImageBatchEXIFCore` +约 16 断言（校验：无操作/输出同源/limit/字段长度/keywords 拆分去重/递归跳过输出目录/命名冲突/skip 分类/manifest 结构）。
   - 定向 E2E `image-batch-exif`（≥12）：生成含 GPS+Artist+keywords 的 JPEG + 无 GPS 的 PNG + 损坏文件 + GIF（skipped）；`clearGPS` 后源文件字节不变、输出 JPEG GPS 不存在、Artist/其它保留、像素尺寸/解码像素不变；`clearAll` 后输出无 Exif/TIFF/IPTC/GPS/XMP；写 title/artist/copyright/description/keywords 后读回匹配；混合 folder recursive 跳过输出目录；重名输出不覆盖已有文件；损坏文件 failures、GIF skipped、manifest 计数/路径正确；校验错误（输出指向源目录/无操作/超 200）不创建输出；`imagebatchexif` 快照可拍；桥返回字段与退出码；回归 `imagepro-e2e` 相关 psd/exif/existing tests。
   - 回归：`imagepro`（现有批量/EXIF 路径）、本地化/静态。
6. **风险与回退**：不同容器元数据写回能力差异（HEIC/TIFF/PNG 用 ImageIO 属性；若某格式写属性失败→记 failure 并保留源，不输出半成品）；像素不被重编码（`AddImageFromSource` 复制源图像；测试比对尺寸/像素 hash 或源数据段）；隐私：clearGPS 后确保 GPS 字典删除且不保留 XMP GPS? 现有 XMP 只在 clearAll 删除；`clearGPS` 也应清 XMP 中 GPS? XMP 下 GPS 可能混在 XMP；计划 `clearGPS` 移除 GPS 字典 + 如存在 XMP 中 GPS 元数据? 可保守：`clearGPS` 删除 GPS dict 并记录 XMP 可能残留? 为隐私应删除 XMP? 删 XMP 会丢其它编辑信息；定义 `clearGPS` 只删 GPS 字典（与现有 ImageEXIF.write 一致），UI 提示需彻底清用 clearAll；测试相应）。
   - 回退：移除桥/UI 入口与 service，保留单图 EXIF；源文件绝不写（全路径只读 source）。
7. **依赖与顺序**：批 C 或 D；独立，改 `ImageEXIF` 现有单图写方法需回归单图面板。

---

## ⑦ 办公能力

### ⑦-1 PDF 视觉对比（页面渲染 + 像素差异覆盖）【P1】

1. **用户场景**：合同/报告改版时只改图片、印章、排版或扫描件（文本相同或没有文字层），纯文本 diff 看不出；需要把两份 PDF 每页渲染出来，统计像素差异比例、定位变化区域，并在 A/B/并排/覆盖模式查看差异。
2. **现状依据**：
   - `PDFCompareCore.swift:6-55` 只做页文本规范化/行级 LCS/摘要/Markdown；`PDFCompareService.swift:24-75` 只 `PDFPage.string` 取文；`PDFCompareSheet.swift:1-120` 只有文本 diff 页列表与行级视图；`AutomationServer+Office.swift:875-925` `/documents/pdf/compare` 只有文本参数；工具 `comparePDFs` 只说明页文本对比。
   - PDF 渲染基础已有：`PDFWorkbenchModel.swift:137-157` 用 `PDFPage.thumbnail(of:for:.mediaBox)`；PDF 视图有 compare 入口（`PDFViewerView.swift:836,845-855`）。加密页用 `PDFDocument.isLocked` 处理。
   - 状态：文本级 **EXISTS**；视觉渲染 diff **MISSING**。
3. **设计契约**：
   - 新纯逻辑 `PDFVisualDiffCore`（Foundation-only，进 harness）：
     - `Options { maxPages = 100; longEdge = 800 (400…1200); channelThreshold = 24; maxBoxes = 8; changedFractionThreshold = 0.0005? }`（阈值定义清楚：像素通道最大绝对值差 >24 计 changed；页状态 changed 若 changedPixels >0? 为避免压缩噪点设最小 changedPixels = max(1, Int(totalPixels * 0.0005)) 或 threshold configurable；文档/测试统一；建议 `minChangedFraction = 0.0005`）。
     - 输入页位图抽象为 `[UInt8]` RGBA 尺寸宽高（service 渲染后传入）：`comparePage(a: bitmap?, b: bitmap?, pageIndex: Int, options) -> PageVisual`：A 无/B 有 → added（changedFraction=1 或 bbox full）；A 有/B 无 → removed；都有但尺寸不同 → changed（先按统一画布? 渲染时同 longEdge 保持比例并统一背景白扩展/或尺寸不同直接 sizeMismatch flag + 以左上/归一化坐标计算；设计：service 渲染到共同画布尺寸（取两页 mediaBox 最大宽高比例，white background，保持各自宽高比居中）以便比较，core 接收同尺寸 bitmap；不同尺寸但同画布仍可比较，额外 `layoutChanged`? 简化：service 用相同目标尺寸按页范围缩放，core 只处理同尺寸；若服务渲染失败返回 unavailable）；像素比较输出 `changedPixels`, `changedFraction`, `boxes:[{x,y,w,h}]`（归一化 0…1，按网格聚类/简单扫描；纯逻辑实现 bounding boxes 合并邻近，上限 maxBoxes，溢出合并到 `boxesOverflow`）。
     - `Bundle`/`Report` 整合文本 Report + 视觉结果：`PDFVisualDiffCore.summary(pages:)` counts same/changed/added/removed/unavailable/skipped；纯逻辑测试用合成 RGBA 数组（如 2×2/4×4 块全同/全不同/一处不同/多个分离框）验证 threshold/boxes/fraction。
   - Service `PDFVisualDiffService`（PDFKit/CoreGraphics，detached）：
     - `renderPage(pdfPath/pageIndex, longEdge, background: white) -> RGBA bitmap?`：打开 PDFDocument（非 locked；页面数受 maxPages）；对每页创建 `PDFPage.thumbnail(of: CGSize(width:longEdge,height: longEdge), for: .mediaBox)` 并 draw 到统一白底 RGBA8 画布（保持 aspect fit 居中；尺寸各页可能不同，分别渲染到各自 fit box 后统一到 max sheet 尺寸？简化：按每页各自 aspect fit 到 longEdge×longEdge 方框居中于白底，A/B 同页使用同一 canvas 尺寸 longEdge×longEdge；避免 mediaBox 尺寸差；文档写清；这对页尺寸变化也呈现白边差异）；上/下? RGBA8 premultiplied? 统一 non-premultiplied 白底不透明 alpha=255。
     - 仅比较前 `maxPages`（100）页；超出部分视觉标记 `skipped` 不渲染；视觉渲染失败（页面异常）标 `unavailable`，文本仍正常；A/B 页数差异沿用文本页对齐（同 index，A 缺=added，B 缺=removed）；锁文档提示解锁错误（复用文本 compare 的 Failure 文案/新增 locked）。
     - 生成覆盖图数据/PNG? UI 可在客户端用两页渲染图 + boxes 叠加绘制（SwiftUI Canvas/Image overlay），不需要服务生成图片；服务返回 preview RGBA 结构给 UI 用 `CGImage`? MainActor UI 请求渲染预览按页 on-demand（detached）避免一次渲染全部大图驻留；先跑概览 diff（longEdge 800），选中页再渲染 A/B 图像用于查看。桥不返回图片数据（只返回 diff 数值/boxes/状态）；UI 在本地调用 service 直接拿图像；E2E 可通过 `/panel/snapshot` 拍 sheet。
   - UI `PDFCompareSheet`：
     - 选项栏加 `Visual compare` Toggle（默认开；关闭时完全走旧文本路径、性能同旧）；Open/compare 并行或先后：先文本（兼容旧错误）再视觉（detached，显示视觉进度/逐页状态；视觉失败不影响已出文本结果，显示非阻塞备注）。
     - 左侧页列表为每页加视觉徽标（视觉 changed/added/removed/unavailable/skipped，hover 显示 changed%），顶部摘要加 changed pages/最大变化页；右侧页面切换 tab/section：Text diff（现有行级）与 Visual diff 视图；Visual 视图包含 A/B/并排/覆盖滑块（覆盖模式把当前页 A/B 图像叠加 + 差异 boxes 描边/热区，滑块透明度 0–1；差异 boxes 坐标归一化映射到图像；页面无差异时显示 “No visual differences”）；加载态/错误态/取消任务；不阻塞主线程；AX ids `pdf.compare.visualToggle`,`pdf.compare.aMode`,`pdf.compare.bMode`,`pdf.compare.overlayMode`,`pdf.compare.overlaySlider`；窗口尺寸适度调整（现有 820×560 可容纳）。
     - 导出 Markdown 报告（若现有按钮）在开启视觉时追加每页视觉摘要/boxes 百分比（保持旧文本报告格式兼容）；桥返回可用数据。
   - 桥/工具：
     - `POST /documents/pdf/compare` 加 `visual?:bool`（默认 false）；响应在有视觉时加 `visual: {summary, maxPages, pages:[{index,status,changedFraction,changedPixels,boxes,truncated?}]}`；`visual` 报错/不可用放 `visualError` 不使文本结果失败？若 PDF 不可读/locked 仍整体 error；若仅视觉渲染失败页标 unavailable。
     - `comparePDFs` 工具 schema 加 `visual?:boolean` 描述；工具说明更新；Agent 若请求 visual 返回附带视觉摘要（文本结果带 Markdown 摘要段，不返回二进制）；更新 `BrowserToolProvider+Definitions.swift`（工具夹具描述校验可能只校验名/参数？按 check-capture-actions/工具测试更新）。
     - 文档：`OFFICE-SUPPORT.md`/`BRIDGE.md` ep 描述更新。
4. **实现拆解**：`PDFVisualDiffCore.swift`（Foundation-only + tests/main.swift SOURCES）→ `PDFVisualDiffService.swift`（PDFKit/CoreGraphics，detached 渲染 + 差异，必要时拆 `PDFPageRasterizer` 共享预览）→ bridge endpoint + tool → `PDFCompareSheet` UI + option + visual view → 文档/E2E/快照。注意 Foundation-only 文件不能 import PDFKit/CoreGraphics。
5. **验收矩阵**：
   - harness：`PDFVisualDiffCore` +18 断言（相同/单像素变化阈值/通道阈值边界/框合并上限/多区域 boxes/尺寸/added/removed/unavailable/skipped/fraction 阈值/total counts）。
   - 定向 E2E `pdf-visual-compare`（≥12）：用 CoreGraphics/PDFKit 或现有 PDF fixtures 生成至少三对 PDF：文本相同但图片/色块变化（视觉 changed、boxes 落入变化区、changedFraction>0）；完全相同 PDF（视觉 same、文本 same）；扫描无文字页但视觉不同（文本 textless 仍能视觉 changed）；页数不同（added/removed + visual）；超过 maxPages 页标 skipped；encrypted 错误；桥 `visual:false` 不返回视觉字段、`visual:true` 返回结构且文本结果不变；工具 `comparePDFs` 参数/描述；`pdfcompare`/`pdf.compare.sheet` 离屏快照（如有现成 snapshot 名沿用/新增）；打开/关闭视觉开关；回归 `pdf-compare` 现有测试、`pdf-security`/`pdf-export-pages` 相关。
   - 性能：100 页 × 800px 概览渲染在后台完成不卡主线程（E2E 记录耗时/不必硬阈值；UI 加载态）；大 PDF 不 OOM（逐页渲染并释放）。
6. **风险与回退**：PDFKit `thumbnail` 线程/内存（detached 串行、逐页释放、上限 100 页；失败页标 unavailable）；抗锯齿/字体渲染差异导致相同 PDF 自身比较出现少量像素差（同文件/同内容渲染确定性；阈值 minChangedFraction + channelThreshold；测试用同文件 same 必须 0 差异）；彩色/透明背景统一白底（文档说明）；加密/损坏 PDF；回退：`visual` 开关关闭走原纯文本路径；UI toggle 默认开可关。
7. **依赖与顺序**：批 C；可复用现有 PDFCompare UI/桥，独立于 ⑤/⑥。

---

## 可选轨道

### ⑩ DPP 持续完善（本版无核心变更）

- 盘点结论：本版不做 DPP 协议/适配器/Studio 变更；`tools/dpp_consistency.py --check-gallery` 收口时跑一次核对文档与画廊一致；DPP Studio 动作试跑仍留候补池（有副作用需审批设计，v0.9.27 已点名）。
- 文档：`DPP-PROTOCOL.md`/`DPP-IMPLEMENTATION-STATUS.md` 若有过期行只做一致性修正，不改行为；发版记录写「本版无 DPP 变更」。

### ⑪ Website 定期更新

- 每个 tag 发版当天：版本号（zh/en）、下载链接名、`SHASUMS256.txt`、What's New 亮点与截图、FAQ JSON-LD、sitemap 首页 lastmod、dpp spec 版本、gallery+skills 索引、llms.txt；`release.sh` 已同步版本/llms/sitemap，其余人工清单在发版记录写明；季度 SEO/可访问性巡检不在本版自动触发。

### ⑫ desire-tools（Rust 扩展）—— `.fb2` 与扁平 ODF 提取【P2】

1. **用户场景**：Agent 需要读 FictionBook `.fb2` 电子书或 LibreOffice 单文件 `.fodt/.fods/.fodp` 文档；现在 `readDocument` 对 `.fb2` 报不支持（Ebooks 有 FB2 解析但只服务书架），扁平 ODF 也没有解析。
2. **现状依据**：
   - `crates/ext/extract/src/lib.rs:92-169` dispatch 支持 xlsx/docx/pptx/html/mhtml/csv/odt/odp/odg/xps/vsdx/rtf/epub/eml/emlx/msg/mbox/subtitles/ipynb/ics/vcf；无 `fb2`/`fodt`/`fods`/`fodp`。
   - `DocumentText.swift:10-12` supportedExtensions 含 docx/doc/.../odt/odp/odg/xps/vsdx/... 无上述；`BrowserToolProvider+DOMTools.swift:3866-3915` 对 EPUB/ODP/ODG/XPS/VSDX 走 `SidecarClient.run("document")`，其余走 textutil；`FB2Core.swift` 是 Ebooks 的 Swift XMLParser 实现（可参考但不在本工具路径）。
   - `tests/sidecar-e2e.py:478-540` vsdx/vsdm fixture 与 bridge 断言模式可直接复用；`tests/check-routes.py`、工具夹具等静态门。
   - 状态：**MISSING**（Rust/readDocument）。
3. **设计契约**：
   - `crates/ext/extract/src/lib.rs`：
     - `.fb2`：`fb2(file) -> Result<String>`（或带 counts）：检测 encoding（UTF-8 / UTF-16 LE/BE / windows-1251 XML 声明，用现有 encoding_rs 转 UTF-8 后 quick-xml 解析；若解析失败给 `ExtError::Failed("...")`）；输出 `## <book-title>`、作者（first-last/middle）、每个 `<section>` 递归 `<title>` 作为 `##`/`###` 标题与 `<p>`/`<subtitle>`/`<cite>` 文本段落；忽略 `<binary>`、`<image>` 引用、`<annotation>`? 可包含 description? 定义只取标题/作者/正文 section（不输出 base64 图片）；限制字符数与现有 truncate；`kind="fb2"`，可选 `extra: {"sectionCount": N}`；GeneralRef/Xml 实体用现有 vsdx helper 或统一 helper（`&amp; &lt; &gt; &quot; &apos;` + char refs）。
     - 扁平 ODF `.fodt`/`.fodp`/`.fods`：检测根/命名空间 `office:document`；解析单文件 XML（不解 zip）：
       - `.fodt`: `text:p`/`text:h`（outline level 标题）文本按 ODF 逻辑段落/换行拼接，输出 kind `fodt`；跳过 `office:binary-data`。
       - `.fodp`: `draw:page` 计页并输出 `## Slide N` + 页内文本（同 odp 语义），kind `fodp`，extra `slideCount`（返回给 Swift 用于 `Slides:` 显示）。
       - `.fods`: `table:table-row`/`table:table-cell` 输出 `## Sheet N` + markdown 表格/行（复用 table 格式化思路，支持最大行列参数 max_rows/max_cols），kind `fods`，`sheets` 可选。
       - XML 命名空间前缀可能不同（`office:`/`text:`/`table:`/`draw:`），按 local-name 匹配（现有 `local_name` helper）；实体解码同 fb2。
     - dispatch match 上述扩展；错误消息 unsupported list 更新；单元测试覆盖 fb2（含实体/多节/作者/UTF-8）、fodt（段落/标题）、fodp（两页/页文本）、fods（两行两列）/损坏文件报错、缺失文件/大文件截断；crate 46→≥50。
   - Swift 路由：`DocumentText.supportedExtensions` 加 fb2/fodt/fods/fodp；`BrowserToolProvider+DOMTools.swift` 第一个 sidecar ext 列表加这四个；返回格式 `Document text (ext, name): ...`，按现有 `odp`/`odg` extra 显示 `Slides:`/`Sheets:`（若返回）；错误文案 `No text extracted from FB2/FODT — packaged document extractor failed...`；工具 `readDocument` 描述（`BrowserToolProvider+Definitions.swift:1774` 附近）加格式列表；`docs/OFFICE-SUPPORT.md`/`docs/BRIDGE.md`（如桥 description）更新。
4. **实现拆解**：`crates/ext/extract/src/lib.rs`（+测试，必要时 helper 模块）→ `DocumentText.swift` + `BrowserToolProvider+DOMTools.swift` 路由 + 工具描述 → `sidecar-e2e.py` + `tests/targeted.json`（若新增 area `sidecar` 已有）→ 文档。
5. **验收矩阵**：
   - Rust：crate tests +≥4（fb2 实体/多节；fodt 标题段落；fodp 页数；fods 表格；坏文件/不支持 ext 错误），46→≥50；`cargo fmt/clippy/test` 由 `scripts/check-rust.sh`。
   - 定向 E2E `sidecar`（≥66，+2）：生成 fixture `.fb2`（含标题/作者/两节/实体/binary base64）与 `.fodt`（或 `.fodp/.fods` 合并检查）→ `/sidecar/run document` 断言 kind/text 章节/实体/不泄露 binary；`readDocument` 工具路由断言输出 `Document text (fb2, ...)`、`Slides:`/`Pages:` 按新 extra；坏文件错误 `Error:` 前缀（工具 `Self.fail` 约定）；`tests/sidecar-e2e.py` 旧 vsdx/vsdx 64 断言回归；工具描述夹具/route 静态闸门。
   - 文档：`OFFICE-SUPPORT.md` 格式表加 fb2/fodt/fods/fodp、`BRIDGE.md` 若描述 readDocument。
6. **风险与回退**：FB2 编码探测误判（XML 声明优先，失败回退 UTF-8/Latin-1 并保证不 panic；限制输入大小/字符数）；quick-xml `GeneralRef` 实体同 vsdx 已有坑（显式解码）；扁平 ODF 命名空间前缀差异（按 local-name）；大 XML 内存（流式 quick-xml 读取，限制输出字符数；zip 不需要）；回退：移除 dispatch match 分支与 supportedExtensions 项，返回 unsupported，不影响旧格式。
7. **依赖与顺序**：批 D（可选轨）；不依赖其他功能项，先 Rust 测试再 Swift 路由/E2E。

---

## 贯穿 ⑧ 可靠性与质量 / ⑨ 可发现性

- **纯逻辑进 harness**：每项新增 Foundation-only 文件/扩展同步 `tests/run.sh` SOURCES：`SiteFont` 扩展（测试可放 `tests/main.swift`）、`MCPCatalogCore`（+18）、`WorkflowVarsCore`/`WorkflowEditCore` 扩展（+20）、`WebhookSignatureCore` + `ReplayGuard`（+16）、`ColorLUTCubeCodec` / LUT 目标解析（+10）、`ImageBatchEXIFCore`（+16）、`PDFVisualDiffCore`（+18）；`Sidecar` Rust tests；旧数据全部 Optional + decodeIfPresent（Workflow.inputs、Step.retry/timeout、WorkflowRunStep.attempts、TaskTrigger.requireTimestamp/previous*、SiteSettings.textScale、ImageBatch job 若落盘）。
- **定向 E2E**：新 `tests/targeted.json` areas：`text-zoom`、`mcp-catalog`、`workflow-params`、`webhook-replay`、`video-lut-export`、`image-batch-exif`、`pdf-visual-compare`；`sidecar` 续加 fb2/flat ODF；新增/扩展测试脚本并在 `tests/targeted.json` 指向本地 fixture，全自动、不占前台、封闭实例；失败时带明确断言明细。
- **Evaluate**：新增 E97 `workflow-inputs` 登记 `tests/agent-eval.py` CASES + `tests/check-eval-registry.py`（脚本化模型，全部非敏感 inputs）；其余项如影响工具描述/参数（`setSiteFont`、`runWorkflow`、`comparePDFs`）更新工具夹具/静态检查（`tests/check-capture-actions.py` 视需要）。
- **本地化 / AX / 快照**：所有新 UI 文案走本地化（en + zh-Hans + zh-Hant），格式串参数顺序与英文一致；新 AX ids 在实现时写进快照/E2E；离屏快照：`sitefont`、`mcpcatalog`、`workflowedit` 更新、`agenttasks`/`agenttaskeditor` 更新、`imagebatchexif`、`pdfcompare`/`pdf.compare.sheet`（若已有）、调色检查器如需；所有快照必须能在离屏渲染拍出（init 中备好数据）。
- **文档**：`docs/BRIDGE.md`（`/site-font`/`/site-settings` 新字段、`/mcp/catalog|prompt|resource|refresh`、`/workflow/run`/`edit` inputs/timing、`/agent/tasks/webhook/signing` timestamp/rotate/retire、`/video/edit` exportlut/applylut、`/image/batch-exif`、`/documents/pdf/compare` visual）、`docs/OFFICE-SUPPORT.md`（fb2/flat ODF、PDF 视觉对比）、`docs/AGENT-HISTORY.md` v0.9.28、`docs/ROADMAP.md` 版本行/摘要、`docs/ROADMAP-0.9.28-PLAN.md` 状态回填、`WhatsNewCatalog` 0.9.28 亮点（≥3 条三语）、`CHANGELOG.md` `[Unreleased]` 用 `scripts/changelog.py add` 逐项记录。
- **发版闸门（2026-12-16 本地构建口径）**：开发期每项只跑自己的定向检查 + harness，不每项跑 190/全量；发版日按 `docs/VERSION-PLANNING.md §5`：先回执 `scripts/release-gates.sh 0.9.28`（Release 增量 + 冒烟），本地构建默认 `scripts/release.sh 0.9.28` 使用 `~/.config/desire-signing/env.sh` 的稳定身份签名上传（拒绝 ad-hoc；若某台机器缺身份，先配置再发），不依赖 GitHub hosted runner；工作流/Webhook 改动按 §4.2 决定 `--only 190/agentEval`（仅当改动命中运行路径时一次），本版不改 WebView 创建/启动路径则 perf 默认 `not_run` 记录原因；Rust 改动由 `check-rust.sh` 覆盖，推送后扫 CI clippy。

---

## 统一验证矩阵

| 项 | 纯逻辑 harness | 定向 E2E | 评估/其他 | 回归 |
|---|---|---|---|---|
| ③-1 工作流 2.3（旗舰） | 输入/时序校验 +≈20 | `workflow-params` ≥18 | E97 `workflow-inputs` + `workflowedit` 快照 | `workflow-flow` 17/17、`workflow-assert` 17/17、`workflow-edit` 15/15、`workflow-vars` 18/18、E96 |
| ①-1 纯文本缩放 | SiteFont 扩展 +12 | `text-zoom` ≥10 | `sitefont` 快照 | `site-settings-center`、Reader 回归 |
| ②-1 MCP 工作台 | `MCPCatalogCore` +18 | `mcp-catalog` ≥14 | `mcpcatalog` 快照 | `mcp-edit`、`mcp-oauth`、`mcp-reverse`、工具夹具 |
| ④-1 Webhook 2.0 | Signature/ReplayGuard +16 | `webhook-replay` ≥16 | 任务表单/卡片快照 | `webhook-trigger` 14/14、`task-conditions` 15/15、`webhook-signature` 回归更新 |
| ⑤-1 LUT 导出/复用 | cube codec/目标解析 +10 | `video-lut-export` ≥12 | 桥/状态断言 | `video-pro-e2e` canvas 39/39、export 20/20、`video-alpha-export`、颜色/预设相关 |
| ⑥-1 批量 EXIF | `ImageBatchEXIFCore` +16 | `image-batch-exif` ≥12 | `imagebatchexif` 快照 | `imagepro-e2e` EXIF/批量、PSD/其他图像回归 |
| ⑦-1 PDF 视觉对比 | `PDFVisualDiffCore` +18 | `pdf-visual-compare` ≥12 | `pdfcompare`/sheet 快照 | `pdf-compare` 现有、`pdf-security`、`pdf-export-pages` |
| ⑫-1 Rust 格式 | crate 46→≥50 | `sidecar` ≥66（+2） | `readDocument` 路由/`offices` 文档 | `check-rust.sh`、现有 sidecar 64/64 |
| 静态 | harness 全绿（本地化/格式/What's New/评估登记/动作表/工具夹具/约定/定向登记/路由） | — | 最终 Debug/Release 构建通过（警告记录） | `release-gates.sh 0.9.28` |

---

## 批次与依赖

- **批 A（P0，先做）**：③-1 工作流 2.3（模型/core/Player/编辑器/桥/工具/E97/`workflow-params`）；先落输入参数与 timeout/retry 纯逻辑，再 UI/定时/工具。
- **批 B（P1）**：④-1 Webhook 2.0（与 ③ 独立，先签名/ReplayGuard、server 顺序、桥、UI）→ ②-1 MCP 工作台（core/store/桥/UI）→ ①-1 纯文本缩放（SiteFont/JS/UI/桥）。
- **批 C（P1/P2）**：⑤-1 LUT 导出/批量复用 → ⑦-1 PDF 视觉对比 → ⑥-1 批量 EXIF（可裁剪顺序按 §0.2）。
- **批 D（可选轨/收口）**：⑫-1 Rust FB2/扁平 ODF + Swift 路由/E2E → ⑩ DPP 盘点/文档核对 → ⑪ Website 清单 → ⑨ 收口（What's New 0.9.28 ≥3 条三语、CHANGELOG、ROADMAP/规划稿/BRIDGE/OFFICE-SUPPORT/AGENT-HISTORY、本地化/格式/工具夹具/定向登记/路由静态闸门、最终 Debug 构建与 Release gates 检查；`feat/v0.9.28` 只提交不推送）。
- 每项独立 commit；发版按 `docs/VERSION-PLANNING.md §5`（2026-12-16 本地构建版）：先合 main/在 main 跑 `scripts/release-gates.sh 0.9.28` 提交回执 → `scripts/release.sh 0.9.28` 自动建 `release/v0.9.28`、冻结/推分支、本地构建上传并验证（有稳定签名身份；缺身份则禁止发版）；只在用户明确说「发」后调度；main 继续下一版。
- **开放问题处理**：若用户未另行指示，按 §0.4 建议默认执行；任何一条若用户否决，在开工前更新本规划稿并记录。

---

## 实施与验收记录（2026-12-16，已发版）

- **分支/提交**：`feat/v0.9.28`；③-1 `ff673853`、④-1 `ad9e168a`、①-1 `d8fbb65a`、②-1 `61e2fede`、⑤-1 `03d7c24d`、⑦-1 `3eb5c5de`、⑥-1 `52b4c6b8`、⑫-1 `675b72f4`（收口文档/What's New 见本版分支后续 commit）。
- **harness**：7622→**7726**（纯逻辑 7726/0，静态闸门全过；新增 SiteFont/MCPCatalogCore/Webhook timestamp+ReplayGuard/LUT cube/ImageBatchEXIFCore/PDFVisualDiffCore 断言）。
- **定向 E2E**：`workflow-params` 21/21、E97 `workflow-inputs` 49/49、`webhook-replay` 25/25、`text-zoom` 15/15、`mcp-catalog` 19/19、`video-lut-export` 17/17、`pdf-visual-compare` 12/12、`image-batch-exif` 13/13、`sidecar` 66/66。
- **回归**：`workflow-vars`/`workflow-flow`/`workflow-assert`/`workflow-edit`（已随 ③-1 验证）、`webhook-signature` 20/20、`webhook-trigger` 14/14、`task-conditions` 15/15、`mcp-edit`/`mcp-oauth` 20/20/`mcp-reverse` 18/18、`site-settings-center` 14/14、`pdf-compare` 15/15。
- **Rust**：`scripts/check-rust.sh`（fmt/clippy `-D warnings`/workspace tests）通过；extract crate 46→**53** 项（fb2 UTF-8/1251/UTF-16、fodt/fodp/fods、坏 XML/非 ODF 拒绝）。
- **构建**：Debug 构建通过（无警告）；Release 闸门回执 `1a8c3bf9`（releaseBuild 零警告 + smoke 48/48；首个回执尝试 smoke 失败因 `tools/launch-hermetic.sh` 按 `.app` 目录 mtime 误选 `Desire-release-x86-v0.9.27` 的 x86_64 包，无 Rosetta 下 LaunchServices -10669；已改为按可执行文件 mtime 选最新并重跑通过）。本地双架构 Release 首次尝试在 `/private/tmp` DerivedData 因 CoreMLModelCompile 沙盒路径报权限 513，改用 home DerivedData（`Desire-release-arm64-v0.9.28` / `Desire-release-x86-v0.9.28`）后 arm64/x86_64 均零警告通过。
- **DPP / Website / 裁剪**：⑩ 本版无 DPP 核心变更（`tools/dpp_consistency.py --check-gallery` 13 包通过）；⑪ Website 发版日清单待发版日；无裁剪项（8 项全落地）。

## 发版验收记录（2026-12-16，已发版）

- **分支/提交**：`feat/v0.9.28`（规划 `41766253`；③-1 `ff673853`、④-1 `ad9e168a`、①-1 `d8fbb65a`、②-1 `61e2fede`、⑤-1 `03d7c24d`、⑦-1 `3eb5c5de`、⑥-1 `52b4c6b8`、⑫-1 `675b72f4`、收口 `f86c7149`；发版工具修复 `0911084a`、闸门回执 `1a8c3bf9`）。
- **发版提交/构建号**：`release/v0.9.28` 提交 `3f332630`（构建 **669**；CHANGELOG 冻结、版本号、website 同步）。
- **发布方式/run**：默认本地轨道 `scripts/release-local.sh 0.9.28 --from build`（本机 Xcode 27.3 / 27C47；稳定签名身份 `Desire Local Signing`，certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`；无云端 run；`release/v0.9.28` 已 ff 合回 main 并推送）。
- **tag/资产/SHA-256**：tag `v0.9.28` → `3f332630487cd296f808e15d9c05727e76288103`；`Desire-v0.9.28-macos-arm64.zip` 69,638,162 B `83b39535687b696ac2fff66e30f9b6ca6ffabbb9dd1f1c2ce3b82e8cc663d0a8`；`Desire-v0.9.28-macos-x86_64.zip` 72,831,659 B `fe5d2b66a68e5adb894b6240fe86b264634246b46c2bf4f47ad6f2ffa55f14ca`；`SHASUMS256.txt` 195 B `bb77f90d66137c1c072ded197f4420e960b97806999a2fbc39e6f9d9937b90e2`；`rollout.json` 35 B `8ad5a47c082219cc3e75c2ba3becf216fe432da93fccf01a94d704dc851ae3eb`；远端 digest 三方一致（本地/上传/digest）；解包+codesign+版本/架构校验通过；差量包未构建（可选资产，客户端回退全量）。
- **harness**：**7726/0**（本地化 904 键格式 0 问题、三语覆盖 7893 键、What's New 0.9.28 6 条、静态闸门全过）。
- **agent-eval（E97）/定向 E2E**：E97 `workflow-inputs` 49/49；`workflow-params` 21/21、`webhook-replay` 25/25、`text-zoom` 15/15、`mcp-catalog` 19/19、`video-lut-export` 17/17、`pdf-visual-compare` 12/12、`image-batch-exif` 13/13、`sidecar` 66/66。
- **190 / 冒烟 / perf（回执逐项）**：回执 `1a8c3bf9`：releaseBuild=passed（增量 Release 零警告）、smoke=passed（**48/48**）、harness/190/agentEval/perf=skipped（默认闸门口径；190 未跑，perf 未点名）。
- **构建警告（记录，不阻塞）**：Debug 0 警告；Release 增量闸门 0 警告；本地双架构 Release 构建 arm64/x86_64 均 0 警告。
- **未跑项与原因**：190 全量未跑（默认闸门不含，改动未落在共享回合/审批/WebView 创建路径）；perf 未点名（按 §发版闸门不需）；线上 Website 部署为手工步（版本号/llms/sitemap 已随发版提交同步）。
- **裁剪项与原因**：无；8 项全部落地，另加两处发版工具修复（`launch-hermetic.sh` 最新可执行文件选择、本地构建 home DerivedData 注意事项记录）。
- **Website 清单与部署**：release.sh 已同步中文/英文产品页版本号、llms.txt、sitemap 首页 lastmod；What's New 0.9.28 六条已入应用；SEO/可访问性季度巡检不在本次自动触发；线上部署为手工步。

---

## 附：候补池（本版不做，下一版从这里取）

> 2026-12-16 在 v0.9.27 基线重新 grep 复核；取用时仍需重新核对行号与实现。

| 候选 | 状态 | 证据 | 量级 |
|---|---|---|---|
| 10-bit HDR / HLG 导出 | MISSING | 像素格式固定 32BGRA、色彩固定 709（`VideoExportEngine.swift`/`VideoEditorStore.swift:2064`） | M–L |
| 视频嵌套序列 | MISSING | `TimelineCore` 无嵌套字段 | XL |
| 视频去隔行 / 防抖 | MISSING/SPIKE 未过 | SDK 无公开 CI deinterlace；防抖估计器不可靠 | M/L |
| 动图 WebP 写出 | 平台限制 | `FrameAnimationCore.swift:12-16` 明确 ImageIO 无目标；本机 ffmpeg 无 webp 编码器 | M–L |
| 内容识别填充升级（PatchMatch） | PARTIAL | 相邻矩形克隆（`ImageEditorRaster.swift` 相关） | L |
| >250MP 超大图分块放大 | 护栏存在 | `LargeImagePolicy.swift:15-16` 拒绝 250MP；TiledCanvas 原型未集成 | L |
| XLSX 公式引擎 / 50k 流式只读 | MISSING/PARTIAL | 只读缓存值；`SpreadsheetLimitsCore.viewerMaxRows=20_000` | L |
| PDF 内容流级涂黑 | PARTIAL | 整页栅格化（`PDFSecurity.swift` 相关） | L–XL |
| DOCX 域代码 / 文本框编辑 | PARTIAL | 明确只读（`DocxParagraphCore.swift:2-11,102-118`） | M–L |
| 白板自由画布 | MISSING | 有序块列表（`WhiteboardSpec.swift` 相关） | L |
| 扩展商店 / 真 Service Worker | PARTIAL | 本地导入 + 常驻 webview | XL / L |
| 通知动作自定义 | MISSING | `NotificationRouter` 动作固定（`NotificationRouter.swift:53-133`、`ProactiveNotificationStore.swift:170-208`） | M |
| DPP Studio 动作试跑 | MISSING | Studio 只试跑 view 抽取；动作有副作用需审批设计 | M–L |
| 工作流 Webhook 触发/参数类型表达式/中断续跑 | MISSING | 工作流仅手动/定时/离屏/工具；`WorkflowScheduledRunner` 仅 schedule；本版只加输入与 retry/timeout | M/L |
| 本版已排 | ①-1/②-1/③-1/④-1/⑤-1/⑥-1/⑦-1/⑫-1 | 见上 | — |
