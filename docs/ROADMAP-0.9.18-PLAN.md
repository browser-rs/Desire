# v0.9.18 规划稿（2026-12-11）—— 可逆的一步 · 写回的下一层

> **状态**：规划中（待用户过目）。基线：v0.9.17 发版提交 `fbbfa151`（构建 **658**，
> 云端 run `48792250424`；tag 由双架构全绿后创建）。开发分支从 `main@fbbfa151` 起。
> 版本号：0.9.18（0.9 段继续）。
> **主题**：① 扩展后台事件唤醒队列；② 长会话关键事实保全；③ 页面编辑可逆 v2；
> ④ 任务模板导入导出/分享；⑤ VideoPro 贝塞尔 rotoscoping 蒙版；⑥ ImagePro 矢量蒙版；
> ⑦ PPTX 既有图片替换/主题色 + PDF 表单创建。可选轨 ⑫ Rust HTML/MHTML 提取器；
> ⑩ DPP 本版无协议变更（契约盘点）；⑪ Website 发版日清单。
> **核实先于规划**：已按 file:line 剔除“看起来缺、实际已存在”的候选（§0.3）。
> **不做**：passkey/公证/Web Push/DRM/跨平台；Chrome Web Store；MV3 完整 service
> worker（只补事件唤醒队列）；通用跨源 iframe；指纹随机化；应用内 eval；第一方
> 连接器/SSO；云端下载信誉；WebRTC 网络层 kill switch；音频 EQ/嵌套序列；
> PSD 矢量蒙版写回；PDF 签名/加密表单创建；DOCX 复杂修订。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（v0.9.17 后） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 标签/下载/PDF/阅读/同步/PWA/扩展 options/WAR/内容脚本/commands 完整；扩展 background 有 10 分钟闲置休眠与按需重建，但**休眠期间事件会直接丢弃**，重建后监听尚未注册时的投递也丢 | ①-1 扩展后台事件唤醒队列（事件/命令/闹钟排队，监听注册后补投，TTL/上限/丢弃日志） | Chrome Web Store、MV3 完整 worker 语义、指纹随机化、同形域名规则 |
| ② Agent 基础 | 341 工具、动态披露、记忆/技能/审批/预算/轨迹/路由完整；长会话压缩保留机械 digest + 被裁归档，但**文件路径/URL/ID 等关键工件随旧工具结果被裁掉** | ②-1 长会话关键事实保全（从被裁工具结果提取路径/URL/ID，压缩后仍随请求发送） | 应用内 eval、连接器、更语义化的摘要 |
| ③ 融合 | DPP 事件/签名/污点/消费授权/破坏性围栏/动作账本完整；表单编辑可撤销仅覆盖 input/select/checkbox，**contentEditable 编辑从不记录**，导航即清空 | ③-1 页面编辑可逆 v2（contentEditable 文本快照、批次撤销、冲突检测；明确不承诺 executeJS/DOM 结构撤销） | 通用 iframe、出站动作扩展、跨导航历史 |
| ④ 替人干活 | 常驻 v2/并发/队列落盘/审批续跑/作业链/模板完整；模板只能本机保存，**没有导出/导入/分享** | ④-1 任务模板导入导出（版本化 JSON、校验、去重、UI/桥） | 跨设备接力（需服务端域白名单）、模板市场 |
| ⑤ VideoPro | 多机位/关键帧/调色/多轨/字幕/形状蒙版/主体跟踪完整；**没有手绘路径蒙版（rotoscoping）** | ⑤-1 贝塞尔路径蒙版 + 关键帧（路径插值、合成器栅格化、命令/UI 入口） | 音频 EQ/压缩、嵌套序列、AI 逐帧抠像 |
| ⑥ ImagePro | 图层/栅格蒙版/效果/调整层/智能对象/PSD 往返完整；**没有矢量蒙版**（路径可再编辑、非破坏） | ⑥-1 矢量蒙版路径（钢笔点/闭合/羽化/反转；PSD 导出拍平并提示，不写 vmsk） | 智能滤镜栈补全、PSD vmsk 写回、矢量蒙版 PSD 往返 |
| ⑦ 办公 | DOCX 修订写入、XLSX 图表写入、PDF OCR/填充/flatten、PPTX 图片插入完整；**PPTX 不能替换既有图片、不读主题色；PDF 不能创建表单字段** | ⑦-1 PPTX 既有图片替换 + 主题色读取；⑦-2 PDF 表单创建（文本/复选框，新文件） | PPTX 主题/版式编辑、PDF 签名、XLSX 图表样式更新 |

### 0.2 范围守卫

- **必做（P0）**：
  - ③-1 页面编辑可逆 v2（G8；已记录的缺口，contentEditable 完全没进账本）；
  - ①-1 扩展后台事件唤醒队列（事件在休眠/重建窗口被静默丢弃，属正确性）；
  - ⑦-2 PDF 表单创建（办公写回主缺口，先做文本/复选框）。
- **应做（P1）**：⑦-1 PPTX 图片替换/主题色；⑤-1 rotoscoping；②-1 压缩关键事实保全。
- **可选（P2）**：④-1 任务模板导入导出；⑥-1 矢量蒙版；⑫ Rust HTML/MHTML 提取器。
- **可裁剪（按此顺序）**：
  1. ⑥-1 矢量蒙版（保留栅格蒙版；路径蒙版顺延）；
  2. ⑫ HTML/MHTML 提取器（整轨顺延并记录）；
  3. ④-1 模板分享（保留桥导出，UI 顺延）；
  4. ⑤-1 rotoscoping 先只做命令/关键帧（UI 钢笔后置）；
  5. ②-1 只保留路径/URL（ID 提取顺延）；
  6. ⑦-2 PDF 表单先只做文本框（复选框顺延）；
  7. ⑦-1 先只做图片替换（主题色读取顺延）。
- **绝不**：
  - 宣称“MV3 完整 service worker”——只做事件唤醒队列，不伪造 terminate/keepalive 全语义；
  - 承诺 executeJS/任意 DOM 结构变更可撤销；页面撤销只覆盖已记录的输入/可编辑文本；
  - 向加密/带签名 PDF 写表单字段，或原地覆盖源文件；
  - 写 PSD 矢量蒙版（vmsk）并在文档里声称 Photoshop 兼容；
  - 为扩展事件队列引入无限缓存/跨启动持久事件；
  - 把模板分享做成未经校验的任意命令导入。

### 0.3 已剔除的“看起来缺、实际已存在”

| 候选 | 实际状态 | 证据 |
|---|---|---|
| 成本感知路由/手动钉模型 | 已有 `RoutingDecision`（云/FM/Ollama）、`RoutingProvider`、`routeReason`（via X）、会话 `modelProfileID` 钉模型 | `RoutingDecision.swift:1-80`；`AgentSessionStore.swift:788,3186-3189`；`AgentHeaderView.swift:206-213` |
| 任务模板体系 | 已有 CRUD/作业链/桥 `/jobs/templates`、Jobs 面板 | `JobTemplateStore.swift:18-50`；`AutomationServer+Jobs.swift:229-274` |
| 扩展后台闲置休眠/按需重建 | 已有 10 分钟 idle suspend + `ensureHost` 重建 | `PluginBackgroundRuntime.swift:88-115` |
| 扩展 alarms/contextMenus/nativeMessaging | v0.9.14/16 已交付 | `PluginBackgroundRuntime`（alarms/contextMenus/native） |
| DPP 适配器签名/版本钉、事件围栏、消费授权 | v0.9.15/16/17 已交付 | `DPPAdapterTrustStore`、`EventFenceCore`、`PurchaseCore` |
| XLSX 图表写入/DOCX 修订/PSD SoLd/下载检查 | v0.9.17 已交付 | 对应 commit 与 E2E |
| 页面表单撤销（input/select/checkbox） | v0.9.9 已交付 | `page-edit-journal.js:40-140` |
| 任务周报/运行审计 | 已有 `WeeklyReportPipeline`/`TaskRunAudit` | `WeeklyReportPipeline.swift`、`TaskRunAudit.swift` |
| 音频响度/ducking | 已交付；本版不做 EQ | `LoudnessCore`、`VideoEditorStore.ducking` |

### 0.4 已拍板 / 开放问题

**已拍板**：2026-12-11 用户要求“开始设计规划下一个版本”；本稿按推荐默认执行。

**开放问题（默认值）**：

1. **页面撤销范围？** 默认只覆盖已记录的表单输入 + contentEditable 纯文本/受限
   innerHTML 快照（≤8KB）；导航清空；不承诺 executeJS 的 DOM 结构撤销。
2. **扩展事件队列？** 默认 TTL 30 秒、每插件上限 50 条、超出丢弃并记日志；
   只覆盖 commands/contextMenus/alarms/storage.onChanged 等可排队事件，不跨启动持久化。
3. **PPTX 替换？** 默认输出新文件；只替换同扩展名媒体并保留 `<p:pic>` 的裁切/位置；
   主题色只读展示，不改主题。
4. **PDF 表单创建？** 默认文本 + 复选框；通过 PDFKit widget annotation 写新文件；
   加密/签名/锁定拒绝；不创建签名域。
5. **Rotoscoping？** 默认每帧最多 32 个路径点、线性插值、可羽化/反转；不做运动模糊。
6. **矢量蒙版？** 默认 ImagePro-only；PSD 导出拍平并 warning，不写 vmsk。
7. **压缩关键事实？** 默认只提取绝对/家目录路径、URL、UUID/编号；最多 12 行；
   不提取页面正文。
8. **模板分享？** 默认本地版本化 JSON（version 1），导入前校验工具/参数/步骤；
   远程签名分享顺延。
9. **Rust 提取器？** 默认 HTML + 基础 MHTML（multipart/related），不做 CSS 布局还原。
10. **DPP？** 默认无协议变更，只做契约盘点与文档。

### 0.5 交付清单（规划）

| 项 | 定向检查 | 规划断言数 |
|---|---|---:|
| ①-1 扩展后台事件唤醒队列 | `extension-event-queue` | ~20 |
| ②-1 长会话关键事实保全 | `compaction-retention` | ~16 |
| ③-1 页面编辑可逆 v2 | `page-edit-undo` | ~22 |
| ④-1 任务模板导入导出 | `job-template-share` | ~18 |
| ⑤-1 贝塞尔 rotoscoping | `video-roto` | ~22 |
| ⑥-1 矢量蒙版 | `image-vector-mask` | ~18 |
| ⑦-1 PPTX 图片替换/主题色 | `pptx-image-replace` | ~18 |
| ⑦-2 PDF 表单创建 | `pdf-form-create` | ~20 |
| ⑫ Rust HTML/MHTML 提取器 | `sidecar-e2e` | ~12 |

### 0.6 依赖顺序

```text
①-1 事件队列 ──> 复用 PluginBackgroundRuntime/backgroundEventListeners/webext events
③-1 页面撤销 ──> 扩展 page-edit-journal.js + BrowserToolProvider undoPageEdit
②-1 压缩保留 ──> 扩展 ContextCompaction（digest 旁路）+ AgentSessionStore 请求装配
④-1 模板分享 ──> 复用 JobTemplate/JobTemplateValidation + 桥/UI
⑤-1 roto ──────> 扩展 ClipMaskCore + GradedVideoCompositor 路径栅格化
⑥-1 矢量蒙版 ──> 扩展 ImageEditorLayer + 渲染管线（PSD 导出拍平）
⑦-1 PPTX ──────> 复用 PPTXImageCore/PresentationReader zip/XML 经验
⑦-2 PDF 表单 ──> 复用 PDFKit 注释/表单与 PDFFormBulkCore 验收
⑫ HTML/MHTML ──> 复用 crates/ext/extract 的 encoding/base64 依赖
```

纯逻辑核心 Foundation-only 先行；每项独立提交、独立构建。

---

## 0.7 报告剩余项处置（v0.9.17 后）

> 报告编号沿用 `BROWSER-GAP-ANALYSIS-2026-12-10.md`。v0.9.17 已关闭 T19（本地检查）、
> G4、G8（部分）、T3 commands、T22 媒体层、N8 剩余项；本表只列仍有余量的项。

| ID | v0.9.17 后现状 | v0.9.18 处置 |
|---|---|---|
| T1/T2/T5/T15/T17 | 平台/外部（passkey、公证、Web Push、DRM、私有 API） | 不做 |
| T3 扩展生态 | commands/options/WAR/内容脚本已做；无商店，MV3 仅常驻 webview + 闲置休眠 | **本版 ①-1** 事件唤醒队列；完整 MV3 worker 仍顺延 |
| T6 Safe Browsing | 默认开 + 本地品牌规则；无恶意软件源 | 顺延 |
| T9/T10/T13/T14 | 定位/日语/直连 DoH/指纹随机化 | 不做/顺延 |
| T19 下载信誉 | 本地签名/隔离/zip 检查已做；无云信誉 | 已关闭（本地范围）；云信誉顺延 |
| T22 WebRTC | JS 层 peer + 媒体捕获已拦；网络层不可得 | 已关闭（JS 范围） |
| G3 出站 | 仅 Mail.app；无 SMTP/iMessage | 顺延（渠道/合规） |
| G7 通用 iframe | 公开 API 不足 | 不做 |
| G8 通用页面撤销 | 表单可撤；contentEditable 未记录 | **本版 ③-1**（范围见 §0.4） |
| G12 应用内 eval | 只有导出外部 Python | 顺延 |
| G15/G16 | 连接器/SSO | 外部 |
| N10 下载崩溃续传 | 优雅退出续传；崩溃仍从头 | 顺延（自定义下载器风险） |
| N15 发版证据 | 本地 190/agent-eval/冒烟/perf；CI 只 harness | 本版维持本地闸门 |

**验收信号映射**：
- 扩展事件：休眠/重建窗口内事件不丢（强制 suspend → 派发 → 后台收到）；
- 页面撤销：contentEditable 改写后 undo 恢复原文，用户已改过则 conflict 不覆盖；
- PPTX/PDF：输出新文件、源不变、zip/PDFKit 校验通过；
- roto/矢量蒙版：命令回显 + 合成器/渲染像素或帧输出；
- 压缩保留：被裁工具结果中的路径/URL 仍出现在下一请求；
- 模板分享：导出→导入往返、非法包拒绝、重复去重。

---

## 一、浏览器基础能力

### ①-1 扩展后台事件唤醒队列（P0 · 正确性）

**用户场景**：扩展的 background 在闲置 10 分钟后被拆除，用户点扩展命令/右键菜单/
闹钟到期时，事件应该在后台重建并重新注册监听后送达；当前休眠期间的事件会被直接
丢弃（或重建瞬间投递早于监听注册），扩展表现为“命令没反应”。

**现状依据（PARTIAL）**：
- EXISTS：`PluginBackgroundRuntime.swift:88-115` 有 idle suspend 与 `ensureHost` 按需重建；
  `:219-224` `fire` 在 `hosts[pluginID]` 不存在时直接 `return`；
- EXISTS：`:192-199` `dispatchCommand` 先 `ensureHost` 再立即 `evaluateJavaScript`，
  重建后的 `addListener` 尚未执行，事件可能丢；
- EXISTS：`webext-api.js` 的 `events addListener` 会向宿主上报监听名，
  宿主 `backgroundEventListeners` 已维护；可用于“监听已注册”判据；
- MISSING：待投递事件队列、TTL/上限、监听注册后的 flush、丢弃日志/桥回显。

**设计契约**：
- 纯逻辑 `ExtensionEventQueueCore`（Foundation-only）：
  `enqueue(pluginID,event,payload,now)`、`take(pluginID,event,now)`、
  `dropExpired(now)`、`pending(pluginID,event)`；TTL 30s、每插件 50 条、按到达顺序；
  同 event+payload 指纹合并（可选）；
- `PluginBackgroundRuntime`：
  - `fire` / `dispatchCommand` / contextMenus / alarms 统一走 `deliver`：宿主在跑且
    已有监听 → 立即投递；否则入队并 `ensureHost`；
  - `addListener` 回调（宿主已记录）→ 对该 event flush；若 500ms 内无监听登记，
    仍尝试投递一次并记日志（兼容插件在异步回调里注册）；
  - 宿主拆除时保留队列（内存），应用退出清空；桥 debug 端点可看 pending；
- 桥：`GET /webext/pending-events`（只读计数/事件名，不含 payload），
  DEBUG `POST /webext/suspend-background {id}` 强制休眠（E2E）；
- 日志：入队/补投/过期丢弃计数，不写 payload。

**实现拆解**：`ExtensionEventQueueCore.swift`（纯逻辑 + harness）→
`PluginBackgroundRuntime` 统一投递/flush → `webext-api.js` addListener 握手 →
DEBUG 桥端点 → 定向 E2E。

**验收矩阵**：
- harness（~20）：FIFO、TTL、上限、按 event 取、过期丢弃、同插件隔离、空 payload；
- 定向 E2E `extension-event-queue`（~10）：安装带 background 监听命令的扩展 →
  强制 suspend → 派发命令 → 后台重建收到；连续 3 条按序；超过 TTL 丢弃且计数；
- 桥：pending 计数只读、不含 payload；强制 suspend 仅 DEBUG。

**风险与回退**：插件在重建时不重新注册监听（Chrome 也有此语义）→ 500ms 兜底投递
一次并记日志；队列内存增长 → TTL+cap；事件重复 → 指纹可选去重；回退 = 关闭队列，
恢复“丢事件”旧行为（不推荐）。

**依赖与顺序**：复用 `PluginBackgroundRuntime`；与 ①-2 无关；批 A 核心 / 批 B 运行时。

---

## 二、Agent 基础能力

### ②-1 长会话关键事实保全（P1 · 压缩保留）

**用户场景**：长会话触发自动压缩后，早前工具结果里的文件路径、下载 URL、订单号/
任务 ID 被裁掉，模型下一轮又重复找文件/重复下载。希望压缩时保留这些“可复用工件”。

**现状依据（PARTIAL）**：
- EXISTS：`ContextCompaction.swift:9-32` 按用户块裁剪、机械 digest（目标｜结论）、
  被裁原文归档；
- EXISTS：`AgentSessionStore` 将 digest 放进请求/轨迹；
- MISSING：没有从被裁工具结果中提取路径/URL/ID 的保留器；digest 只含用户目标/结论。

**设计契约**：
- 纯逻辑 `CompactionRetentionCore`（Foundation-only）：
  `extract(from dropped: [AgentMessage]) -> [String]`；
  正则/规则只取：绝对路径（`/…`、`~/…`）、http(s) URL、UUID、`order/task/job`
  前缀编号；去重、每类最多 4 条、总 12 行；不取页面正文/凭据；
- `ContextCompaction.compactWithDigest` 增加 `retention` 输出（独立于 digest）；
  `AgentSessionStore` 在请求的 session notes/系统补充里拼“Retained artifacts”；
- 轨迹/压缩卡显示保留条数（不显示原文）；
- 桥：`GET /agent/context` 可回显 retention 条数（已有上下文预算端点则加字段）。

**实现拆解**：`CompactionRetentionCore.swift`（纯逻辑 + harness）→
`ContextCompaction` 输出 → `AgentSessionStore` 请求装配 → 轨迹字段。

**验收矩阵**：
- harness（~16）：路径/URL/UUID/编号提取、去重、上限、正文/密码不提取、
  空/超长文本、稳定格式；
- agent-eval：既有 E22 压缩探针保持；新增只读检查（retention 条数）不要求浏览器；
- 目测：压缩卡/轨迹显示条数。

**风险与回退**：误提取（URL 里的凭据参数）→ 只取 scheme+host+path，去 query；
上下文增大 → 12 行硬上限；回退 = 关闭 retention。

**依赖与顺序**：与 ② 其它能力无冲突；批 A 核心 / 批 F 接线。

---

## 三、浏览器 + Agent 融合

### ③-1 页面编辑可逆 v2（P0 · G8）

**用户场景**：Agent 在富文本编辑器/评论框（contentEditable）里替用户改写文字，改错后
`undoPageEdit` 无法恢复；希望和 input/textarea 一样按批次撤销，并保护用户已改过的内容。

**现状依据（PARTIAL + MISSING）**：
- EXISTS：`UserScripts/page-edit-journal.js:40-140` 记录 input/select/checkbox，
  `__desirePageEditUndo` 恢复并在冲突时跳过；导航清空；
- MISSING：`page-edit-journal.js:63-64` 对 `el.isContentEditable` 直接 `return false`，
  contentEditable 从不进账本；`BrowserToolProvider+Definitions.swift:2238` 的
  `undoPageEdit` 描述也只提 fillForm/type/select；
- MISSING：富文本的文本快照/恢复、批次边界（type 工具一次编辑算一批）。

**设计契约**：
- `PageEditUndoCore`（Foundation-only，若逻辑可抽）+ JS：
  - contentEditable：记录 `innerHTML` 快照（≤8KB，超限只记 textContent + 标记
    “structure not restored”）；批次 begin/end 与现有表单共用；
  - 恢复：仅当当前 innerHTML 仍等于记录后的值（用户没改过）才还原；否则 conflict；
  - 敏感区域（密码/支付/OTP 字段、`contenteditable=false`）不记录；
  - 同一批次最多 20 个元素；导航/刷新清空（沿用）；
- `BrowserToolProvider+Definitions`/bridge 描述扩展为“表单 + 可编辑文本”，
  明确不承诺 executeJS/DOM 结构撤销；
- UI 不变（已有 undoPageEdit 工具/按钮），可在结果里回显 restored/skipped/conflicts。

**实现拆解**：`page-edit-journal.js` 快照/恢复 → `PageEditUndoCore`（快照大小/冲突
判定，纯逻辑）+ harness → `undoPageEdit` 文案/桥 → 定向 E2E。

**验收矩阵**：
- harness（~22）：快照上限、文本 vs innerHTML、冲突判定、敏感字段、批次顺序、
  空/超长；
- 定向 E2E `page-edit-undo`（~10）：fixture contentEditable + input，Agent/JS 改写 →
  undo 恢复；用户改过后 conflict 不覆盖；密码字段跳过；导航后账本清空；
- 桥：undo 结果含 restored/skipped/conflicts。

**风险与回退**：富文本结构复杂 → 超 8KB 只恢复 textContent 并标记；站点自定义
编辑器（iframe/canvas）无法覆盖 → 明确边界；回退 = 仅保留表单撤销。

**依赖与顺序**：复用现有 journal/undoPageEdit；批 C。

---

## 四、浏览器替人干活

### ④-1 任务模板导入导出（P2 · 可分享）

**用户场景**：用户把常用构建/转码/批处理作业链整理成模板，希望导出成文件分享给同事，
或在另一台机器导入；当前只能本机保存。

**现状依据（PARTIAL）**：
- EXISTS：`JobTemplate`（steps/chain）、`JobTemplateStore` CRUD、`JobTemplatesPanel`、
  桥 `/jobs/templates` 的 save/delete/run；
- MISSING：导出/导入文件、版本化信封、校验/去重、UI 入口；
- EXISTS：`JobTemplateValidation` 可复用校验。

**设计契约**：
- 纯逻辑 `JobTemplateShareCore`（Foundation-only）：
  `encode([JobTemplate]) -> Data`（信封 `{version:1,templates:[...]}`）、
  `decode(Data) -> Result`：校验 version、字段、工具/argv（不含 shell）、步骤数量
  上限 20、名称去重策略（keep/both/replace）；
- 桥：`POST /jobs/templates/export {path?}`（默认 Downloads，输出新文件）、
  `POST /jobs/templates/import {path, mode?}`；
- UI：JobTemplatesPanel “Export…/Import…”（NSSavePanel/NSOpenPanel），导入前预览
  数量/名称，确认后写入；
- 安全：不接受 shell 字符串，不支持远程 URL 自动下载；导入不自动运行。

**实现拆解**：`JobTemplateShareCore.swift`（纯逻辑 + harness）→ 桥 →
`JobTemplatesPanel` UI → 定向 E2E。

**验收矩阵**：
- harness（~18）：信封版本、往返、非法 JSON/工具/超长步骤拒绝、去重/替换、空数组；
- 定向 E2E `job-template-share`（~8）：建模板 → 导出 → 改名单 → 导入 → 列表；
  坏包拒绝；重复模式；
- 桥：响应不回显 argv 全文（只计数/名称）。

**风险与回退**：模板含敏感路径 → UI 提示；导入同名 → 模式选择；回退 = 仅桥导出。

**依赖与顺序**：复用 JobTemplate；批 F（低优先级）。

---

## 五、VideoPro

### ⑤-1 贝塞尔 rotoscoping 蒙版（P1 · 手绘路径）

**用户场景**：人物/物体不是矩形/椭圆，自动主体跟踪失败时，用户希望沿轮廓手绘贝塞尔
路径并打关键帧，让蒙版随画面移动；当前只有矩形/椭圆 + 自动主体框。

**现状依据（MISSING）**：
- EXISTS：`ClipMaskCore` 矩形/椭圆 + feather/invert + 主体跟踪关键帧；
  `GradedVideoCompositor.masked` 只按 rect 建蒙版；
- MISSING：路径点模型、路径关键帧、CGPath 栅格化、钢笔 UI/命令。

**设计契约**：
- `ClipMaskCore.Mask` 增加可选 `pathKeyframes`（每帧归一化点数组，≤32 点，
  闭合，直线/二次贝塞尔可选；Optional 兼容旧工程）；
- 纯逻辑 `RotoMaskCore`：点归一化/钳制、路径插值（同点数线性，点数不同则最近邻+
  重采样）、羽化/反转沿用；`sanitized` 保留；
- 合成器：路径 → CGPath → 灰度蒙版（CIImage），feather/invert 同现有；
- 命令：`editVideoPro mask roto {id, op:set|clear|keyframe, path:[[x,y]…], at?}`；
  UI：蒙版检查器“Pen”模式，画点/闭合/添加关键帧（可后置）；
- 不承诺运动模糊/逐帧像素级 rotoscoping；≤60s/≤240 帧同跟踪。

**实现拆解**：`RotoMaskCore.swift`（纯逻辑 + harness）→ ClipMaskCore 字段 →
合成器路径栅格化 → 命令/UI → 定向 E2E。

**验收矩阵**：
- harness（~22）：点钳制/闭合、路径插值、点数不同重采样、关键帧排序/上限、
  旧工程兼容；
- 定向 E2E `video-roto`（~8）：设置三角形路径 → state 回显 → frame 渲染成功
  （像素/文件）；清空；非法点拒绝；
- 目测：钢笔 UI（如本版实现）。

**风险与回退**：路径点过多 → 32 点上限；插值抖动 → 线性+可选平滑；回退 = 保留
形状蒙版，roto 字段忽略。

**依赖与顺序**：与 ⑤-1 主体跟踪共享 `ClipMaskCore`；批 E。

---

## 六、ImagePro

### ⑥-1 矢量蒙版（P2 · 路径可再编辑）

**用户场景**：用户想用可再编辑的路径（而不是像素画笔）限定图层显示区域，缩放后边缘
仍干净；当前只有栅格蒙版。

**现状依据（MISSING）**：
- EXISTS：`ImageEditorLayer.hasMask` + `document.masks` 栅格灰度蒙版、调整层/剪贴蒙版；
- MISSING：矢量路径蒙版字段、路径渲染、路径编辑 UI；`vmsk`/vectorMask 全仓零命中。

**设计契约**：
- `VectorMaskCore`（Foundation-only）：归一化点数组、闭合、羽化、反转；
  `CGPath` 构造与命中/边界校验；
- `ImageEditorLayer.vectorMask: VectorMaskCore.Mask?`（Optional 兼容旧文档）；
  合成时先按路径裁剪（抗锯齿），再走现有蒙版/效果顺序；
- UI：图层蒙版菜单 “Vector Mask” + 简单钢笔点编辑（可后置命令）；
- PSD 导出：拍平为栅格蒙版并 warning（不写 vmsk）；`.desimage` 持久化路径。

**实现拆解**：`VectorMaskCore.swift`（纯逻辑 + harness）→ 图层字段/渲染 →
UI/命令 → 定向 E2E。

**验收矩阵**：
- harness（~18）：点/闭合/羽化/反转、非法路径拒绝、往返编码；
- 定向 E2E `image-vector-mask`（~8）：设置路径蒙版 → state 回显 → 导出 PNG 像素
  裁剪正确（三角形内保留/外透明）；清空；PSD 导出 warning；
- 目测：路径编辑 UI。

**风险与回退**：路径自交 → 非零填充规则并提示；性能 → 路径点上限 64；
回退 = 隐藏入口，栅格蒙版不变。

**依赖与顺序**：与 ⑥ 其它无冲突；批 E；最先可裁剪。

---

## 七、办公能力

### ⑦-1 PPTX 既有图片替换 + 主题色（P1）

**用户场景**：用户要把既有 PPT 里的 logo/截图换成新图，位置/裁切/圆角保持不变；
查看器还应显示主题色，而不是只给黑白色板。

**现状依据（MISSING）**：
- EXISTS：`PPTXImageCore.swift:5` 只解析 slide rels/`<p:pic>`；`PresentationImageInsert`
  只追加单图页，输出新文件；
- MISSING：替换既有图片的媒体字节/关系、保留 `<p:pic>` 的 xfrm/crop、主题色读取。

**设计契约**：
- 纯逻辑 `PPTXImageReplaceCore`：解析 slide→pic（index/relId/mediaPath/xfrm/crop），
  生成新 media 名、rels 替换、`[Content_Types]` 扩展名条目；同扩展名直接覆盖 media
  内容（最简单、保留 rel）；
- IO `PresentationImageReplacer.replace(from:image:slideIndex:output:)`：
  解包 → 替换 media 字节（或新增 media+改 rel）→ 重打包 → `unzip -t`；
  输出新文件，不原地改；
- `PPTXThemeCore`：读 `ppt/theme/theme1.xml` 的 `clrScheme`（dk1/lt1/accent1-6），
  查看器色板使用；
- 桥：`POST /documents/presentation/replace-image`、`GET /documents/presentation/theme`。

**实现拆解**：`PPTXImageReplaceCore.swift` + `PPTXThemeCore.swift`（纯逻辑 + harness）→
`PresentationImageReplacer` → 查看器 UI/桥 → 定向 E2E。

**验收矩阵**：
- harness（~18）：pic 查找/rel 替换/扩展名/主题色解析/非法路径；
- 定向 E2E `pptx-image-replace`（~8）：fixture deck 替换 → 重新读取图片哈希/尺寸变化、
  slide XML 的 xfrm 不变、zip 完整、源不变；
- 目测：查看器色板。

**风险与回退**：多图同 rel → 只替换目标 pic；异常 deck → 明确报错；回退 = 只读主题色。

**依赖与顺序**：复用 ⑦ 图片/zip 经验；批 D。

### ⑦-2 PDF 表单创建（P0 · 文本/复选框）

**用户场景**：用户拿到一份无表单的 PDF（合同/申请表），希望加上可填写的文本/复选框
字段再发给对方；当前只能填已有表单或 flatten。

**现状依据（MISSING）**：
- EXISTS：`PDFFormBulkCore` 批量填值、表单 flatten、PDF 注释/墨迹；
- MISSING：创建 widget/field、AcroForm 写出；`PDFFormCreate` 零命中。

**设计契约**：
- 纯逻辑 `PDFFormCreateCore`：字段规格（name/type:text|checkbox/page/rect 归一化/
  defaultValue/required）校验、重名拒绝、rect 边界、页数；
- IO `PDFFormCreator.create(from:fields:output:)`：PDFKit 打开 → 每页加
  `PDFAnnotation` widget（`.text` / `.checkbox`）→ 写新文件 → 重新打开校验字段；
  加密/锁定/带签名拒绝；不覆盖源；
- 桥：`POST /pdf/form/create {path, fields:[…], outPath}`；UI：PDF 查看器
  “Add Form Fields…”（可后置）；
- 既有填充/flatten 继续可用；创建后可 `POST /pdf/form/bulk` 填值验证。

**实现拆解**：`PDFFormCreateCore.swift`（纯逻辑 + harness）→ `PDFFormCreator`
（PDFKit IO）→ 桥/UI → 定向 E2E。

**验收矩阵**：
- harness（~20）：字段校验/重名/rect/页数/类型；
- 定向 E2E `pdf-form-create`（~10）：创建文本框+复选框 → 重新打开字段数/类型/位置；
  批量填值 → flatten → 值烘焙；加密/签名拒绝；源不变；
- 目测：查看器入口。

**风险与回退**：PDFKit 写 widget 的外观/字体兼容性 → 用系统外观流；某些阅读器
不识别 → 以 PDFKit/Acrobat 手测记录；回退 = 只保留填充/flatten。

**依赖与顺序**：复用 PDFKit/PDFFormBulkCore；批 D；P0。

---

## 可选轨道

### ⑩ DPP（本版无协议变更）

- 结论：无协议变更；只做适配器契约盘点（spec 版本、字段、Studio 表单与桥端点一致性）。
- 验收：`bash tests/run-targeted.sh dpp-adapter-signing` 保持绿；文档无过期结论。
- 若容量富余：补一份 adapter 示例包 + 网站 dpp 页说明，不改协议。

### ⑪ Website（发版日清单）

- 版本号/下载链接/SHASUMS/What's New 截图/FAQ JSON-LD/sitemap/llms.txt 与 tag 对齐；
  `python3 tools/check_faq_sync.py`（若动 FAQ）。
- Q4 内容巡检已在 v0.9.17 做；本版只跑发版日清单；下次季度巡检 2027 Q1。
- 部署仍由用户手动执行。

### ⑫ desire-tools（Rust，本版 1 个）

- **HTML/MHTML 提取器**：`crates/ext/extract` 增加 `html.rs`（标题/段落/列表/链接/
  表格 → Markdown，跳过 script/style/nav 噪声）与基础 MHTML（multipart/related，
  quoted-printable/base64，复用 encoding_rs/base64）；分发 `html`/`mhtml`；
  单元测试 + sidecar-e2e fixture。
- 硬规矩：Rust 推送后扫 `gh run list`；clippy 只在 CI 跑。
- 容量不足：整轨顺延并记录。

---

## 贯穿：可靠性与可发现性

- **可靠性（⑧）**：
  - 所有写回（PPTX/PDF/PSD）输出新文件或 `.bak` + zip/PDFKit 校验；
  - 扩展事件队列有界（TTL/cap）+ 丢弃日志，不阻塞主线程；
  - 页面撤销冲突不覆盖用户新输入；敏感字段永不入账本；
  - 模板导入只接受校验过的本地 JSON，不自动运行；
  - 每项独立提交、独立构建；开发期只跑定向，发版前按改动面决定 190。
- **可发现性（⑨）**：
  - 新工具/字段进 `toolDefs`、桥 `ep(...)`、`desire://capabilities`；
  - 新 UI 三语 + AX 标签；
  - What's New ≥3 条，CHANGELOG 随条目提交；
  - `tests/targeted.json` 登记新定向区，`check-targeted.py` 通过。
- **性能**：
  - 启动预算 ≤700ms（v0.9.17 Release 实测 216ms）；
  - 扩展事件队列只在待投递时占内存；页面快照 ≤8KB；roto ≤32 点/帧；
  - PDF 表单创建只在显式操作时执行。

---

## 统一验证矩阵

| 层 | 入口 | 覆盖 |
|---|---|---|
| harness | `bash tests/run.sh` | 事件队列、压缩保留、页面快照/冲突、模板信封、roto 路径、矢量蒙版、PPTX 替换/主题、PDF 字段校验、HTML 提取（Rust 侧另有单测） |
| 定向 E2E | `bash tests/run-targeted.sh <area>` | extension-event-queue、compaction-retention、page-edit-undo、job-template-share、video-roto、image-vector-mask、pptx-image-replace、pdf-form-create |
| agent-eval | `python3 tests/agent-eval.py` | 既有 190；不新增模型用例（本版不改回合循环核心） |
| 190 | 本版改了扩展后台/页面编辑/Agent 压缩 → 跑一次 | 目标 191；环境失败单列 |
| Release 冒烟 | `python3 tests/release-smoke.py` | 新端点/字段 |
| Release clean | `xcodebuild -configuration Release clean build` | 零警告 |
| perf | `python3 tests/perf-probe.py` | 7/7 |
| 本地化 | `check-localization-coverage.py` | 三语、无死键 |
| What's New | `check-whatsnew.py --require 0.9.18` | ≥3 条 |
| 结构 | `check-routes.py` / `check-conventions.py` / `check-targeted.py` | 路由/约定/登记 |
| Rust（可选） | `cargo fmt --check` + `clippy -D warnings` + `cargo test` | 全过；CI 绿 |

---

## 批次与依赖

1. **批 A（纯逻辑）**：`ExtensionEventQueueCore`、`CompactionRetentionCore`、
   `PageEditUndoCore`、`JobTemplateShareCore`、`RotoMaskCore`、`VectorMaskCore`、
   `PPTXImageReplaceCore`、`PPTXThemeCore`、`PDFFormCreateCore` + harness。
2. **批 B（扩展事件）**：`PluginBackgroundRuntime` 统一投递/flush、webext addListener
   握手、DEBUG suspend/peding 桥、E2E。
3. **批 C（页面撤销）**：`page-edit-journal.js` contentEditable、工具文案/桥、E2E。
4. **批 D（办公）**：PPTX 替换/主题、PDF 表单创建、UI/桥、E2E。
5. **批 E（编辑器）**：roto 路径/合成器、矢量蒙版/渲染、命令/UI、E2E。
6. **批 F（Agent/模板）**：压缩保留接线、模板导入导出/UI、E2E。
7. **批 G（可选 Rust）**：HTML/MHTML 提取器 + sidecar-e2e。
8. **发版**：main 合并 → release.sh 0.9.18 → 云端双架构 → tag/资产核对 → 文档回填。

---

## 发版闸门（按 v0.9.17 口径）

- `bash tests/run.sh` 全过（当前 6430 项，按新增回填）；
- `bash tests/run-190.sh`（改了扩展后台/页面编辑/压缩 → 跑一次；环境失败单列）；
- `python3 tests/agent-eval.py`（既有 190；不新增用例）；
- `python3 tests/release-smoke.py`（当前 48/48）；
- Release clean 零警告（`CODE_SIGNING_ALLOWED=NO`）；
- `python3 tests/perf-probe.py` 7/7；
- 本地化/What's New/结构；
- 可选轨：DPP 盘点、Website 清单、Rust clippy/test + CI；
- 发版后回填 `docs/ROADMAP.md` + 本稿状态段 + tag/资产/SHA。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- agent-eval/定向 E2E：
- 190/冒烟/perf（如跑）：
- clean build：
- 未跑项与原因：
- 裁剪项与原因：
