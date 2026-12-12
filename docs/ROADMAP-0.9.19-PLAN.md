# v0.9.19 规划稿（2026-12-12）—— 切回来还是原页面 · 发得出文件 · 触发得了任务

> **状态**：已发版（**2026-12-12，tag `v0.9.19` → `4cec7b56`，构建 660，云端 run
> `48966366602` 四作业全绿、72 分钟**；资产 arm64 66,450,522B / x86_64 69,374,325B、
> 差量 8,218,102B / 9,308,177B，四项 SHA256 复验 OK、两个 zip `unzip -t` 无错、
> rollout 100%）。2026-12-12 用户按建议默认值批准：裁 ⑦-3 与 ⑫、ja 删除、
> 弹窗拦截不做、事件触发器只做文件夹 + `desire://`；线上站点部署由用户执行。
> **验收对账（2026-12-12，发版后）**：规划里的 agent-eval E77/E78、E22 扩展与定向区
> `model-pin` **未交付**（②-1 有桥级 `agent-attachments`，②-2/②-3 只有 harness）；
> 记为 v0.9.20 H0。**S 系列**（S7/S11）见 v0.9.20 规划稿。
> 基线：v0.9.18 tag `v0.9.18` → `1f451990`（构建 **659**，云端 run `48853104901`）；
> 发版后文档提交 `cccb07aa`。开发分支 `feat/v0.9.19`；**进度：①-1 已落地
> （`9e74631e`）；**批 C 全部落地**：F1 `cf44776d`、F2 `8c500f8b`、F3 `cd6b44dc`、
> F4 `365d597b`、F8 `5d04ace4`、F9 `57229ea9`、F10 `0362b523`、F11/F12 `c890dd3e`、
> F13/F14 `5f1bcbe1`、F15 `65300315`、F16 `6adb4e53`、F17 `027563e0`；批 D
> 全部落地：②-1 `ea43891e`、②-2 `ade3976c`、②-3 `888405f6`；①-2 `d1ffff71`、
> ③-1 `2d346edd`、④-1 `84785c32`、⑤-1 `9178c3e3`、⑥-1 `5b0ddbb2`、⑦-1 `1e17ae5b`、
> ⑦-2 `d69bf4ae`、⑩ `59581b51`、F5 `5e5f803d`、F6 `f75f368f`、F7 `46832dbc` 也已落地；
> 批 A–H 完成；①-3 `bc774107`、①-4 `5ca20465`、③-2 `835ecf58` 也已落地——
> 计划内条目全部完成（⑪ 线上部署由用户执行）。**
> **主题**：① 挂起标签恢复根因修复（上版遗留的“切标签提示渲染进程崩溃”）+ HTTP 认证 +
> 按站点广告豁免；② 文件附件进对话 + 会话级模型钉选 + 语义摘要不依赖备用档；③ 页面撤销
> v3（所有写页面的工具都可撤、有用户入口）；④ 事件触发器 v1（文件夹 / URL）；
> ⑤ VideoPro 音频处理链；⑥ ImagePro 图层滤镜栈；⑦ XLSX 结构读写 + 文档内嵌图片
> （DOCX/PPTX）；另含 Office 正确性修复批 F8–F17（改错行、改错页等）。
> 可选轨：⑫ Rust 字幕/ipynb/日历联系人提取器；⑩ DPP 两处正确性缺陷 + 工具链对账；
> ⑪ Website 线上落后 10 个版本，待用户部署。
> **本版旗舰（P0）只有一件**：把“切回挂起标签被 WebKit 终止内容进程”修到底（§0.8 取证）。
> **核实先于规划**：已按 file:line 剔除“看起来缺、实际已存在”的候选（§0.3）。
> **不做**：passkey/公证/Web Push/DRM/跨平台；Chrome Web Store；指纹随机化；DoH 加固；
> 默认弹窗拦截；通用跨源 iframe 工具（spike 已证可行，排下一版）；工作流步骤编辑器；
> 先计划后执行模式；消息引用/变体；应用内 eval；RSS→任务；跨设备接力；PSD 矢量蒙版
> 写回；PDF 签名/涂黑/水印/保护；DOCX run 级格式；Markdown 查找替换/字数/渲染
> 重写；白板画布；视频降噪/嵌套序列/防抖；内容识别填充。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（v0.9.18 后） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 标签/下载/PDF/阅读/同步/PWA/扩展/权限提示完整。**切回挂起标签时 WebKit 会把内容进程判为无效消息并终止**（一天 3–4 次，正式版 7 天 25 份报告，§0.8）；HTTP Basic/Digest 质询走默认处理（路由器/内网/NAS/预发打不开）；广告拦截只有全局开关 | ①-1 恢复根因修复；①-2 HTTP 认证提示；①-3 按站点暂停广告拦截 | 默认弹窗拦截、扩展 API 兼容（回调/过滤）、指纹防护、DoH 加固 |
| ② Agent 基础 | 会话/记忆/技能/审批/预算/计划清单/MCP 完整。**附件只收图片且不持久化**；`/model` 改的是全局档案；**语义压缩摘要只在配置了备用档案时才跑** | ②-1 文件附件；②-2 会话级模型钉选；②-3 语义摘要不依赖备用档 | 先计划后执行、消息引用/变体、应用内 eval、内置工具开关、会话工作目录 |
| ③ 融合 | DPP 事件/签名/污点/动作撤销完整；划词工具条、网页高亮、摘录完整。**页面撤销只有 `fillForm`/`type` 记账**——单字段的 fill/select/setChecked 与 `pageAction` 填充步骤改完撤不回，也没有用户入口；网页高亮存得下但删不掉、不进摘录库、Agent 不能加 | ③-1 页面撤销 v3；（P2）③-2 网页高亮补全 | 通用跨源 iframe 工具、工作流步骤编辑器、跨导航撤销历史 |
| ④ 替人干活 | 定时任务/链/模板/常驻/租约/检查点完整。**触发方式只有时间**（每 N 分钟/每天/每周） | ④-1 事件触发器 v1（文件夹监控 + `desire://` 触发） | RSS 新文章→任务、剪贴板触发、跨设备接力（需服务端） |
| ⑤ VideoPro | 剪辑/关键帧/调色/字幕/多机位/蒙版完整；**音频只有音量包络与响度**，无 EQ/压缩 | ⑤-1 音频处理链 v1（EQ + 压缩/限制器） | 降噪、嵌套序列、防抖、场景检测 |
| ⑥ ImagePro | 图层/选区/蒙版/调整层/智能对象/PSD 往返完整；**每个图层只能挂一个专业滤镜** | ⑥-1 图层滤镜栈（多滤镜、重排、开关） | 对齐图层/堆栈合成、帧动画导出、内容识别填充 |
| ⑦ 办公 | PDF 很全（批注/页操作/表单/OCR）。**表格引擎只读值与公式**（合并单元格、冻结窗格、列宽、超链接都不认——保存时这些元素原样留在文件里，但查看器不显示、编辑不感知）；**DOCX 内嵌图片不显示**（查看器走 `textutil`，图片位置只剩替代文字，2026-12-12 实测 0 个 `<img>`）也改不了；**PPTX 图片只显示“N image(s)”标签**（`PresentationViewerView.swift:142-148`）。另有 10 条正确性缺陷（⑧ 的 F8–F17）：表格行号按位置算、幻灯片两套编号、段落编辑挤走制表符/链接、可搜索副本取错文件、导出 PDF 是一张长页等 | ⑦-1 XLSX 结构读写；⑦-2 文档内嵌图片（DOCX 显示/替换 + PPTX 缩略图/替换入口）；（P2）⑦-3 PPTX 幻灯片结构；⑧-2 Office 正确性修复 | PPTX 图片进 PDF/HTML 导出、DOCX run 级格式、PDF 涂黑/水印/保护/对比、Markdown 查找替换/字数/渲染保真、白板画布、XLSX 条件格式 |

### 0.2 范围守卫

- **必做（P0）**：
  - ①-1 挂起标签恢复根因修复（用户实测问题；v0.9.18 只修了误报横幅，真正的进程终止还在）；
  - ⑧ 可靠性修复批 F1–F4（审计确认的真缺陷，每件都很小）；
  - ⑧-2 Office 正确性修复 F8–F14（审计复核确认的“改错数据”缺陷：改错行、改错页、
    挤走段落内容、取错文件——每件都是小改，优先级高于 ⑦ 的新功能）。
- **应做（P1）**：①-2 HTTP 认证；②-1 文件附件；②-2 模型钉选；②-3 语义摘要路由；
  ③-1 页面撤销 v3；④-1 事件触发器；⑤-1 音频处理链；⑥-1 滤镜栈；⑦-1 XLSX 结构；
  ⑦-2 文档内嵌图片；⑧ F5 本地化闸门补盲；F6 发版脚本断言；F15 PDF OCR 中文；
  F16 导出 PDF 分页；F17 小硬化。
- **可选（P2）**：①-3 按站点广告豁免；①-4 扩展 API 兼容；③-2 网页高亮补全；
  ⑦-3 PPTX 幻灯片结构；⑫ Rust 提取器。
- **可裁剪（按此顺序）**：
  1. ⑦-3 PPTX 幻灯片结构（整项顺延）；
  2. ⑫ Rust 提取器（整轨顺延并记录）；
  3. ①-4 扩展 API 兼容；
  4. ③-2 网页高亮补全；
  5. ⑥-1 滤镜栈（保留单滤镜）；
  6. ①-3 按站点广告豁免；
  7. ⑦-2 先只做 DOCX 的“显示图片”，PPTX 缩略图、替换/插入顺延；
  8. ⑤-1 先只做 EQ，压缩/限制器顺延；
  9. ④-1 先只做 `desire://` 触发，文件夹监控顺延；
  10. ②-3 顺延（保持“有备用档才跑语义摘要”）；
  11. ②-2 模型钉选顺延。
- **绝不**：
  - 拿“本地复现一次没崩”当修复证据——验收是循环 30 次挂起→恢复 + 实例日志零
    `invalid message`；
  - 宣称修了 WebKit 内部缺陷——修的是 **Desire 的恢复方式**；WebKit 侧只准备反馈材料；
  - 在恢复路径继续对现有 webview 回灌 `interactionState`（除非 spike 证明新 webview 上
    安全，且单独记录）；
  - 重开 App Sandbox；附件内容绕过注入围栏；事件触发器形成“任务写入被监控目录”的循环；
  - XLSX/DOCX 写回原地覆盖源文件（新文件或 `.bak` + `unzip -t`）；
  - 给 ja 做半截（要么删，要么整补——见开放问题 4）。

**批次进度（滚动）**：

| 批 | 内容 | 状态 |
|---|---|---|
| A | ①-1 挂起标签恢复根因修复 | ✅ `9e74631e`（spike + E2E 12/12） |
| B | ①-2 HTTP 认证 / ①-3 广告豁免 / ①-4 扩展兼容 | ①-2 ✅ `d1ffff71`；①-3 ✅ `bc774107`（E2E 8/8）；①-4 ✅ `5ca20465`（E2E 15/15） |
| C | F1–F17 正确性修复 | ✅（各行见 §⑧/§0.7；harness 6653/0） |
| D | ②-1 文件附件 / ②-2 模型钉选 / ②-3 摘要路由 | ✅ `ea43891e` / `ade3976c` / `888405f6` |
| E | ③-1 页面撤销 v3 / ④-1 事件触发器（③-2 P2） | ③-1 ✅ `2d346edd`（E2E 18/18）；④-1 ✅ `84785c32`（E2E 11/11）；③-2 ✅ `835ecf58`（E2E 16/16） |
| F | ⑤-1 音频链 / ⑥-1 滤镜栈 | ⑤-1 ✅ `9178c3e3`（E2E 16/16）；⑥-1 ✅ `5b0ddbb2`（E2E 25/25） |
| G | ⑦-1 XLSX 结构 / ⑦-2 文档图片（⑦-3 已裁） | ⑦-1 ✅ `1e17ae5b`（E2E 17/17）；⑦-2 ✅ `d69bf4ae`（E2E 13/13 + PPTX 20/20 回归） |
| H | F5 本地化 / F6 发版断言 / F7 文档 / ⑩ DPP / ja 清理 | ✅ ⑩ `59581b51`；F5 `5e5f803d`（6921 键、0 缺译）；F6 `f75f368f`；F7 `46832dbc`；ja 65 条已删 |

### 0.3 已剔除的“看起来缺、实际已存在”

| 候选 | 实际状态 | 证据 |
|---|---|---|
| 打印 / 整页 PDF | ⌘P 系统打印面板（含预览与存储为 PDF） | `AppCommands.swift:284-285`；`BrowsingActions.swift:295-306,427-445` |
| 标签搜索 / 概览 / 悬停预览 / 固定 / 撤销关闭 | 全有（搜索在 ⌘\，不是 ⌘⇧A） | `ShortcutMapping.swift:55,74`；`TabPreviewPanel.swift:20`；`TabManager.swift:42,912` |
| 画中画 / 标签静音 / 按站点缩放 | 全有 | `BrowsingActions.swift:528`；`TabManager.swift:187`；`SiteSettingsStore.swift:34` |
| 密码健康 / 生成器 / 加密导出 / 泄露查询 | 全有（改密捕获另算，见 F1） | `PasswordHealth.swift:78-118`；`PasswordStore.swift:265`；`PasswordArchive.swift:51,71` |
| 下载崩溃后续传 | Rust 引擎行默认可续（启动 HEAD 比校验器）；URLSession 行从零；WebKit 行失败 | `DownloadStore.swift:1321-1336,1487-1520,1725-1747` |
| 会话 fork / 回收站 / 语义搜索 / 导出 / 编辑重发 | 全有 | `AgentSessionStore.swift:1819,1839,2109`；`ConversationStore.swift:136,217-256`；`BrowserToolProvider+Definitions.swift:1371` |
| 语音输入 / 朗读回答 | 点按式麦克风 + 逐条朗读 | `VoiceInputManager.swift:69-159`；`AgentMessageBubble.swift:508-528` |
| 日/月成本上限与仪表盘 / 计划清单 | 全有 | `CostBudgetMonitor.swift:27-161`；`AgentStatsView.swift`；`BrowserToolProvider+Definitions.swift:148` |
| 技能导入导出 / 分享 / URL 安装 / 画廊 | 全有 | `SkillStore.swift:454,557,591`；`SkillGallery.swift:21` |
| 语义压缩摘要 | **有**，但只在配置了备用档案时跑（②-3 要补的是这一步） | `AgentSessionStore.swift:957-1048,964` |
| 定时任务导入导出 | 桥 + 面板都有 JSON | `AutomationServer.swift:473-474`；`AgentTasksView.swift:402,410` |
| 研究简报 / 作业账本 / 暂停恢复 | 全套 | `AutomationServer.swift:1061-1090` |
| **网页高亮（普通页面）** | **已有**：四色高亮、按 URL 持久化、回访恢复、Agent 可读（`getPageHighlights`）。规划初稿曾把它当成新功能，已改正——本版只补它的缺口（③-2） | `Reader/AnnotationStore.swift:56-68`；`WebView.swift:2716-2730`；`dom-tools.js:1376-1399`；`SelectedTabContent.swift:393-403` |
| 页面撤销（表单） | v0.9.9 / v0.9.18 已交付，但只覆盖 `fillForm` 与 `type` | `BrowserToolProvider+DOMTools.swift:2283-2335,3105-3108` |
| 跨源 iframe（DPP 声明帧） | 声明过协议的帧可按帧提取/执行动作 | `WebView.swift:128-133,2393-2417`；`BrowserToolProvider+DOMTools.swift:1343-1351,1393-1427` |
| 工作流录制 / 模板 / 定时 / 蒸馏 | 全有（缺的是步骤编辑器） | `WorkflowStore.swift:23-176`；`AgentScheduler.swift:395` |
| XLSX 公式 / 数字格式 / 图表读写 | 全有；读取上限由查看器放宽到 5000×100 | `SpreadsheetReader.swift:12-24`；`SpreadsheetViewerView.swift:152-155` |
| PDF 批注增删改 / 合并拆分 / 页操作 / 大纲 / 密码 / 表单 / 朗读 | 全有 | `PDFWorkbenchModel.swift:35,108,339-632,391-534` |
| PPTX 导出 | 可导出 Markdown / PDF / PPTX | `PresentationViewerView.swift:112-123` |
| 视频标记 / ripple / roll / slip / 缓动 / 标题动画 | 全有 | `TimelineCore.swift:215,546,613,959-1002` |
| 图片修复 / 仿制图章 / 魔棒 / 套索 / 液化 / 路径文字 / 透视 / 快照 | 全有 | `ImageEditorTool.swift:6-21`；`ImageEditorRaster.swift`（heal）；`LiquifyBrush.swift` |
| RAW 打开 | ImageIO 直接可读（DNG 保证），不另做开发管线 | `docs/ROADMAP-0.8.85-PLAN.md:73` |

**Office 审计（2026-12-12）发现的更大缺口——本版不做，进下一版候补池**（引用行已读码核对）：

- **PDF 收尾**：涂黑、水印、打开密码、压缩、对比全无——工作台只有解锁、flatten、
  可搜索副本（`PDFViewerView.swift:180,299,302,558`）；`kCGPDFContext…Password` 零命中。
  重建式写出的代价是丢大纲/链接/元数据。
- **Markdown 工作台**：无查找替换/字数；列表被摊平、不认嵌套（`MarkdownHTMLCore.swift:52-62`），
  普通行一行一段（`:106-107`）；转 Word 时只有含表格的文档走真渲染器，其余按行拼
  `<p>`，`**` 与链接原样留在 Word 里（`DocumentText.swift:73-94`）。
- **PPTX 导出只有文字大纲**：HTML/PDF 导出不含图片（`PresentationReaderCore.swift:81-98`）。
- **DOCX run 级格式**：不能单独加粗一个词；段落替换把整段并进第一个 run
  （`DocxParagraphCore.swift:65-84`；附带损伤本身见 F11）。
- **白板没有画布**：板是有序块列表、无坐标，画不了形状/连线/手绘
  （`WhiteboardSpec.swift:6-8,60-67`）。
- **PDF 表单 [待实测]**：表单行的 id 每次重建都是新 UUID、每敲一键就发布
  （`PDFWorkbenchModel.swift:155,273-276`，可能每键丢焦点）；flatten 用未旋转的
  mediaBox 尺寸去装已旋转的缩略图（`:508-514`）；单选组导出取同名最后一个控件
  （`:263-268`）。审计标 [runtime]，我没复现，先登记。

### 0.4 已拍板 / 开放问题

**已做（规划期，无需拍板）**：`docs/ROADMAP.md` 在 12-11 的提交 `f967b063` 里被误删了
5,556 行（文件从 5,659 行变成 104 行：51 个版本的规划正文、「版本主题框架」摘要、
2026-10-17 定稿的「规划方法论」）。其中正文 5,536 行已按行原样恢复并逐字节校验
（提交 `4dd5e0c1`，现 5,642 行）；文末的「近期版本索引」早已并入顶部版本表，
没有重复恢复。

**开放问题（默认值）**：

1. **恢复策略的取舍？** 如果 spike 证明 `interactionState` 在任何 webview 上都不安全，
   是否接受“挂起标签恢复 = 回到保留的回退项，失败则 URL 重载 + 滚动恢复”？
   **建议接受**：这些页面现在本来就会被终止再重载，损失（JS 态、表单输入、前进后退
   历史）一样有，还多一条吓人的横幅。
2. **要不要向 Apple 提交反馈？** **建议**spike 出最小复现后提交（附 §0.8 的调用链与独立
   复现工程）。提交动作需要你的开发者账号，我只准备材料。
3. **线上站点要不要现在部署？** `desire.mankong.icu` 还显示 **v0.9.8**，仓库里
   `website/` 已同步到 0.9.18（差 10 个版本；下载按钮指向 latest，二进制是新的，版本号
   与 `llms.txt` 是旧的）。**建议本轮就部署**，并让发版脚本在同步后断言一致性（F6）。
4. **ja 怎么处置？** 65 条陈旧翻译随包发布（`ja.lproj`）但语言选单里选不到。
   **建议删掉**；补全是 6,779 条（L）。**已拍板（2026-12-12）：删除**——F5 落地时从
   目录移除全部 65 条 ja 条目（工程 `knownRegions` 本就没有 ja）。
5. **默认弹窗拦截做不做？** 有 OAuth/SSO 弹窗被误拦的风险。**建议本版不做**，顺延。
6. **事件触发器的范围？** **建议本版只做文件夹监控 + `desire://task/<名称>`**；RSS 新文章
   → 任务（有成本失控面）顺延。

### 0.5 交付清单（规划）

| 项 | 定向检查 | 规划断言数 |
|---|---|---:|
| ①-1 挂起标签恢复根因修复 | `tab-restore-safety` | ~14 |
| ①-2 HTTP Basic/Digest 认证 | `http-auth` | ~9 |
| ①-3 按站点暂停广告拦截（P2） | `site-adblock` | ~6 |
| ①-4 扩展 API 兼容（P2） | `extension-commands` 扩展 | ~5 |
| ②-1 文件附件 | `agent-attachments` + agent-eval E77 | ~10 + 1 |
| ②-2 会话级模型钉选 | `model-pin` + agent-eval E78 | ~6 + 1 |
| ②-3 语义摘要不依赖备用档 | harness + E22 扩展 | ~8 |
| ③-1 页面撤销 v3 | `page-undo-v3` | ~10 |
| ③-2 网页高亮补全（P2） | `page-highlights` | ~8 |
| ④-1 事件触发器 v1 | `task-triggers` | ~10 |
| ⑤-1 音频处理链 v1 | `video-audio-fx` | ~7 |
| ⑥-1 图层滤镜栈 | `image-filter-stack` | ~6 |
| ⑦-1 XLSX 结构读写 | `xlsx-structure` | ~10 |
| ⑦-2 文档内嵌图片（DOCX + PPTX） | `docx-images`、`pptx-images` | ~12 |
| ⑦-3 PPTX 幻灯片结构（P2） | `pptx-slides` | ~8 |
| ⑧ F1–F4 可靠性修复 | `password-capture`、`download-validator`、`focus-loan` | ~16 |
| ⑧ F5 本地化闸门补盲 | `check-localization-coverage.py` | 规则 |
| ⑧-2 F8–F14 Office 正确性修复 | `xlsx-row-numbers`、`pptx-slide-order`、`docx-edit` 扩展、`pdf-searchable`、`pdf-annotations` | ~27 |
| ⑧ F15–F17 OCR 中文 / 导出分页 / 小硬化 | `pdf-searchable`、`pdf-export-pages` + harness | ~15 |
| ⑩ DPP 正确性与对账 | `dpp-consistency`、`v0911` 扩展 | ~8 |
| ⑫ Rust 字幕/ipynb/日历联系人（P2） | `sidecar` | +9 |

### 0.6 依赖顺序

```text
①-1 恢复修复 ──> spike 定策略 → TabRestorePolicy → Tab.restoreSuspendedState 改造
                → 渲染路径不触碰懒建 webview → 诊断字段 → E2E 循环
①-2 HTTP 认证 ──> WebView / WebAppWindowView 的 didReceive challenge + 提示 sheet
①-3 广告豁免 ──> SiteSettings 新字段 + WKUserContentController 规则表增删
②-1 附件 ──────> 复用 ImageAttachment / DocumentText / PDFTextExtractor / SpreadsheetReader
②-2 模型钉选 ──> Conversation 新 Optional 字段 + streamPreference 解析顺序
②-3 摘要路由 ──> SideChannelRouter 替换三处 fallbackPreferences() 守卫
③-1 撤销 v3 ───> 页面编辑账本挪到 agentToolWorld，__desireFill* 直接记账
                + AgentActionRecord 增 pageEdit → 动作面板既有 Undo 按钮
③-2 高亮补全 ──> 复用 AnnotationStore + ReaderHighlightAnchor（prefix/suffix 锚）
④-1 触发器 ────> ScheduledTask 新 Optional 字段 + AgentScheduler 既有触发链
⑤-1 音频 ──────> Clip 新 Optional 字段 + VideoExportEngine 合成阶段
⑥-1 滤镜栈 ────> LayerRecord.proFilters（兼容旧 proFilter）+ ImageEditorRaster 渲染循环
⑦-1 XLSX ──────> SpreadsheetReader.Sheet 结构字段 + SpreadsheetXLSXWriter.patchSheetXML
⑦-2 DOCX ──────> 复用 PPTX 替换的解包/rels/Content-Types/重打包经验
                + DocumentViewerView 的占位符替换（textutil 两头都不带图片）
⑦-3 PPTX ─────> F10 统一幻灯片编号（前置）→ PptxSlideOpsCore
F8  行号映射 ──> SpreadsheetReader.Sheet.rowNumbers → ⑦-1 的结构读写复用同一映射
```

纯逻辑核心 Foundation-only 先行；每项独立提交、独立构建。

---

## 0.7 报告缺陷收口矩阵（v0.9.18 基线）

> 口径同 v0.9.18 规划稿 §0.7。编号沿用 `BROWSER-GAP-ANALYSIS-2026-12-10.md`；
> **R 系列**是本版规划取证新增的缺口（R = 报告新项；实施批次里的修复编号用 F，不混用）。

### T1–T22（传统浏览器）

| ID | v0.9.18 后状态与证据 | v0.9.19 处置 |
|---|---|---|
| T1 Passkeys / T2 公证 | 仍需 Apple entitlement / Developer ID | 外部 |
| T3 扩展生态 | v0.9.18 事件唤醒队列；`tabs.query` 丢弃过滤参数（`webext-api.js:111`）、只支持 Promise（`:18-37`） | **P2 ①-4**；商店/完整 MV3 worker 顺延 |
| T4 Cookie / T7 迁移 / T8 同步 / T11 PWA / T12 拼写 / T16 AirPlay / T18 Web App 通知 / T20 / T21 / T22 | 已关闭（JS/本地范围） | — |
| T5 Web Push / T15 DRM / T17 | 平台 | 不做 |
| T6 Safe Browsing | 默认开 + 本地品牌/同形规则；无恶意软件源（无商用许可源） | 已关闭（本地范围） |
| T9 移动/跨平台 / G10 / G13 | 定位取舍 | 不做 |
| T10 语言覆盖 | **闸门有盲区**：只认字面量引用，662 个插值键从不检查，其中 149 个缺 zh；Safe Browsing 警告页与设置页（`SafeBrowsingWarningView.swift:30,51,54,58`）、划词工具条（`SelectionAIBar.swift:23-33`）是硬编码中文；ja 65 条随包发布但不可选 | **本版 F5**；ja 见开放问题 4 |
| T13 DoH | 代理层 DoH；直连走系统 DNS；失败回落系统解析 | 顺延 |
| T14 指纹 | 只有固定 UA 与 GPC | 顺延（风险高） |
| T19 下载信誉 | 本地检查 | 已关闭（本地范围） |
| **R3** HTTP Basic/Digest | 非证书质询一律 `.performDefaultHandling`（`WebView.swift:2164-2170`；`WebAppWindowView.swift:373-378`）；`NSURLAuthenticationMethodHTTPBasic` 全仓零命中 | **本版 ①-2** |
| **R4** 按站点广告豁免 | `ContentBlockerStore` 只有全局开关（`:20-31`）；`SiteSettings` 无对应字段（`SiteSettings.swift:5-31`） | **本版 ①-3（P2）** |
| **R5** 默认弹窗拦截 | 未设规则即放行（`WebView.swift:454`；`PermissionStore.swift:78-80`） | 顺延（开放问题 5） |

### G1–G16（AI 浏览器）

| ID | v0.9.18 后状态与证据 | v0.9.19 处置 |
|---|---|---|
| G1 / G2 / G4 / G5 / G6 / G9 / G11 / G14 | 已关闭 | — |
| G3 出站邮件/消息 | 仅 Mail.app 草稿 | 顺延 |
| G7 跨源 iframe | DPP 声明帧可按帧提取/动作；通用工具只跑主框架（`BrowserToolProvider.swift:89,134,156` 传 `in: nil`）；无 `listFrames`。**可行性已由 spike 证明**（`docs/DPP-CROSS-ORIGIN-SPIKE.md`），`dom-tools.js` 本就按帧注入 | 顺延（下一版候选，M–L） |
| G8 页面撤销 | 表单 + contentEditable 可撤，但只有 `fillForm`/`type` 记账（`BrowserToolProvider+DOMTools.swift:2283-2335,3105-3108`）；`fill`/`select`/`setChecked`（`:3004-3043`）与 `pageAction` 填充步骤不记账；无用户入口 | **本版 ③-1** |
| G12 应用内 eval | 只能把 👍 回合导出成外部评估夹具（`EvalExporter.swift:18-132`），应用内无运行器 | 顺延 |
| G15 / G16 | 外部/战略 | 不做 |
| **R6** 文件附件 | 只收图片（`AgentPanel.swift:773,1583`），且落盘时被剥掉（`AgentSessionStore.swift:2283`） | **本版 ②-1** |
| **R7** 会话级模型 | `Conversation` 无模型字段；`/model` 写全局 `activeProfileID`（`AgentSessionStore.swift:1300`） | **本版 ②-2** |
| **R8** 语义压缩 | 仅配置备用档案才跑（`AgentSessionStore.swift:964`） | **本版 ②-3** |
| **R9** 网页高亮二等公民 | 删除路径零调用（`AnnotationStore.swift:70-76`）；摘录类型里没有网页高亮（`Excerpt.swift:7-11`）；Agent 只能读不能加；恢复只认单个文本节点的首次出现（`dom-tools.js:1390-1396`） | **本版 ③-2（P2）** |

### N1–N15（常驻/DPP/扩展）

N1–N9、N11–N14 已关闭（v0.9.13–0.9.17）。N10 下载崩溃续传：Rust 行默认可续，URLSession
行从零，WebKit 行失败（平台限制），文案已如实。N15：CI 契约测试已进 `tests/run.sh`，
CI 仍无法激活应用。本版不改这些主链路，只回归。

### R 系列续（本版新增：运行时、可靠性、工具链与文档）

| ID | 缺口 | 证据 | 处置 |
|---|---|---|---|
| **R1** | 切回挂起标签时内容进程被 WebKit 终止，UI 报“渲染进程崩溃” | §0.8 | **本版 ①-1（P0）** |
| **R2** | 改密码后保存的仍是旧密码：检测只认表单里第一个密码框、只在 submit 时触发；密钥不在内存时直接静默返回。“密码过旧”警告按创建时间算，改密不清除 | `password-detect.js:69-86`；`WebView.swift:1951`；`PasswordHealth.swift:104` | **本版 F1** |
| **R10** | 暂停下载时重建的检查点丢了 ETag/Last-Modified/长度，之后无法识别资源变化 | `DownloadStore.swift:1468-1482,1750-1762` | **本版 F4** |
| **R11** | “关闭其他/左侧/右侧”把固定标签也关了 | `TabManager.swift:918-961` | **本版 F4** |
| **R12** | `SiteSettings` 的 `autoBilingual`/`muted` 是非 Optional 新键，旧存档整份解不开 | `SiteSettings.swift:22,24` | **本版 F4** |
| **R13** | `Timer`/通知回调里用 `MainActor.assumeIsolated`（已知崩溃形态，12-11 有崩溃报告）；只在 `--automation` 模式触发，影响测试稳定性 | `AutomationServer+Focus.swift:25-35`；崩溃报告 `Desire-2026-12-11-221055.ips` | **本版 F2** |
| **R14** | 6 处无超时 `waitUntilExit()`（违反 v0.9.1 的 30s 规矩） | `DocumentText.swift:28,51,108`；`SkillStore.swift:487,568`；`SpreadsheetReader.swift:116` | **本版 F3** |
| **R15** | 深度挂起每轮巡检都为超限标签重建 webview 骨架并发起空白加载 | `TabManager.swift:647-677,665-673`（每 60s 一次：`:516-524`） | **本版 ①-1 子项**（先加计数确认） |
| **R16** | 工具栏渲染路径触碰懒建 webview（启动/切换时每次都打 fault） | `Toolbar.swift:222,299,359-360,478-533`；`WebView.swift:98-111,136-146` | **本版 ①-1 子项** |
| **R17** | `docs/ROADMAP.md` 被 `f967b063` 误删 5,556 行 | 已恢复（`4dd5e0c1`） | 已做 |
| **R18** | 线上站点停在 v0.9.8 | `https://desire.mankong.icu/llms.txt` | **⑪ 待用户部署** + F6 断言 |
| **R19** | DPP：数组形式的 `undo` 让整个动作消失；适配包 `loginURL` 保存后丢失 | `PageProtocol/DesireProtocol.swift:571-583`；`PageProtocol/DPPAdapter.swift:93-112` | **本版 ⑩** |
| **R20** | XLSX 行号按位置算：读器不读 `<row r>`，写回用“位置 + 1”当物理行号、行不存在就新建一行——表里省略了空行时会改到错误的行 | `SpreadsheetReader.swift:354-356,440-443`；`SpreadsheetXLSXWriter.swift:224,346-352`；`SpreadsheetViewerView.swift:728,792` | **本版 F8** |
| **R21** | XLSX 读取到 5,000 行静默截断：`maxRows` 再大也被 `parseSheet` 的默认上限挡住，分页与 xlsx→csv 丢行没有提示 | `SpreadsheetReader.swift:66,275-276`；`DOMTools.swift:4878-4880`；`DocumentConvert.swift:293` | **本版 F9** |
| **R22** | PPTX 两套幻灯片编号：查看器按放映顺序，编辑器/桥/Rust 按文件名——在 PowerPoint 里调过顺序的 deck 会改错页 | `PresentationReader.swift:42-47`；`PptxTextPatcher.swift:45,208-215`；`PresentationImageReplacer.swift:66-68`；`crates/ext/extract/src/lib.rs:1119-1127` | **已落地 `0362b523`**。实施中又发现一层：查看器"按放映顺序"其实是**假的**——`PresentationReader.slideOrder` 取了整段标签而不是捕获组，rId 映射永远失败、静默退回文件名顺序；已修。`pptx-slide-order` E2E 10/10（读取顺序、图片替换落在部件 slide3、放映第 2 页报"没有图片"、源文件不变）；Rust 读取同步改放映顺序，fmt/clippy/test 全过 |
| **R23** | DOCX 段落编辑的附带损伤（制表符/换行/脚注/超链接被挤到段尾、链接文字清空）；段落编号编辑器 1 起、批注面板与桥 0 起 | `DocxParagraphCore.swift:37-40,65-84`；`DocxParagraphEditorView.swift:107`；`DocxRevisionPanel.swift:179,214-217` | **本版 F11/F12** |
| **R24** | PDF「可搜索副本」取的是最后打开的文件而不是当前视图的；两条 PDF OCR 路径不设识别语言（图片 OCR 设了） | `PDFViewerView.swift:146,797`；`SearchablePDFWriter.swift:121-132`；`PDFTextExtractor.swift:66-68`；`ImageOCR.swift:29` | **本版 F13/F15** |
| **R25** | PDF 批注列表里混着表单控件，“删除批注”即删字段 | `PDFWorkbenchModel.swift:523-531`；`PDFViewerView.swift:829,856-858` | **本版 F14** |
| **R26** | 「导出 PDF」是一张与全文等高的长页，查看器里的宽度还跟着窗口走 | `DocumentConvert.swift:256-263`；`DocumentViewerView.swift:241-246` | **本版 F16** |
| **R27** | 小硬化：表格打印不转义单元格；Markdown 预览放行 `javascript:` 链接；返回不拦未保存的 Markdown；PPTX 共用 media 的替换会改到每一页 | `SpreadsheetViewerView.swift:510-517`；`MarkdownHTMLCore.swift:169-172`；`MarkdownDocumentView.swift:159`；`PPTXImageReplaceCore.swift:39-44` | **本版 F17** |

---

## 0.8 取证记录：切标签“渲染进程崩溃”的根因

用户 2026-12-12 报“切 tab 时有时提示渲染进程崩溃，偶发但概率高”。v0.9.18 把“主动挂起后的
进程退出被记成崩溃”修掉了，但真正的终止还在，当时推测是内存压力（jetsam）——**推测作废**：
崩溃记录里根本没有内存压力字段，那个结论没有证据。本次从三处证据定位到确定性调用链。

**(1) 报告**：`~/Library/Logs/DiagnosticReports/ExcUserFault_Desire-*.ips` 共 25 份
（2026-12-05 → 12-11，0.8.90 → 0.9.17，约一天 3–4 份），全部是正式版
`/Applications/Desire.app`，栈顶一律是
`WebKit::WebPageProxy::didSameDocumentNavigationForFrameViaJS`。报告头 `is_simulated: 1`
= **UI 进程非致命**（所以应用不闪退、用户只看到横幅），死的是内容进程。

**(2) 统一日志**（`/usr/bin/log show --info --debug --predicate 'processID == <pid> AND
subsystem == "com.apple.WebKit"'`）里留存的事件逐行一致，以 12-11 23:42 为例：

```text
23:42:07.786  [pageProxyID=43, PID=1572] WebPageProxy::restoreFromSessionState
23:42:07.787  WebPageProxy::goToBackForwardItem
23:42:07.808  WebContent[1572] WebPage::goToBackForwardItem: navigationID=2275
23:42:07.813  WebPageProxy::didNavigateWithNavigationDataShared
23:42:07.828  [IPC] WebPageProxy.cpp 9200: Invalid message dispatched
23:42:07.866  [IPC] Received an invalid message WebPageProxy_DidSameDocumentNavigationForFrameViaJS from WebContent process with PID 1572
23:42:07.866  AuxiliaryProcessProxy::terminate: PID=1572
23:42:07.867  WebPageProxy::processDidTerminate: (pid 1572), reason=Crash
23:42:07.868  Desire: WebContent process crashed — auto-reloading https://github.com/browser-rs/Desire/actions
```

**(3) 调用点**：`restoreFromSessionState` 来自 `Tab.restoreSuspendedState()` 的
`browser.webView.interactionState = state`（`TabManager.swift:139`）——切回挂起标签时，
对**同一个仍活着的 webview** 回灌归档的会话状态；WebKit 在这次恢复导航进行期间收到内容
进程发来的 JS 同文档导航消息，判为无效消息并**主动终止该进程**，Desire 收到
`reason=Crash` 后记为崩溃并自动重载。

**旁证**：
- 12-11 当天可查到的同类终止共 6 次（16:56、16:58、21:31、22:21、22:48、23:42），
  全部是这条链；
- 近 26 小时全系统日志里，这条 invalid message **只有 Desire 命中**，Safari 与其它应用为 0
  ——不是系统级通病，是 Desire 的恢复方式触发的；
- 一次终止会带走同进程里的多个页面，这就是崩溃记录里“多个站点同秒成簇”的原因。

**结论**：修 Desire 的恢复方式，而不是等 WebKit。具体选哪种恢复方式由 ①-1 的 spike 决定。

---

## 一、浏览器基础能力

### ①-1 挂起标签恢复根因修复（P0 · 旗舰）

**用户场景**：开着十个标签，切走一会儿再切回来，页面突然出现橙色横幅“渲染进程崩溃——
页面已自动恢复；崩溃前的表单输入不保”，刚填的内容没了。SPA 页面（GitHub、YouTube、
NAS 面板）命中率高。

**现状依据（PARTIAL）**：
- EXISTS：挂起 = 快照 URL/标题/滚动/`interactionState` 后 `stopLoading()` +
  `loadHTMLString("")` 清页（`TabManager.swift:82-116,749-756`）；
- EXISTS：恢复 = 优先回灌 `interactionState`，失败才 URL 重载（`TabManager.swift:121-165`）；
  启动恢复的选中标签也回灌（`:1210-1239`，`:1224`），非选中标签走同一条恢复路径（`:1177-1179`）；
- PARTIAL：v0.9.18 的 `suspendedIntentionally` 只让“挂起期间的进程退出”不再记账
  （`WebView.swift:2091-2119`）；恢复瞬间的终止仍按崩溃处理；
- MISSING：恢复策略没有分层，诊断记录只有 URL/时间/是否重载
  （`BrowserDiagnostics.swift:11-16`），分不清真崩溃与恢复竞态。

**设计契约（按 spike 结论实现）**：
- 纯逻辑 `TabRestorePolicy`（Foundation-only）：
  `decide(hasLiveWebView:hasInteractionState:suspendedURL:backItemURL:)`
  → `.interactionState`（仅新视图）/ `.backItem`（活视图，`go(to:)` 回退项）/
  `.reload`（拿不到回退项）/ `.none`；`equivalent()` 判同一页面（忽略查询与片段）；
- `Tab.restoreSuspendedState()` 按策略执行；捕获地址用 `webView.url ?? urlString`
  （恢复前那一瞬正在加载的页面也能记下目标）；
- 骨架重建：spike 证明"重建后 URL 重载"可用，`deepSuspendIfNeeded` 既有的
  `hasLiveWebView` 守卫本来就保证每个挂起标签只重建一次；本版只加计数
  `skeletonRebuilds`（`/diag/startup.lazyWebViews`）。**R16 结案**："每轮巡检都重建"
  不成立——压力事件与重建次数一一对应（实测 6 次压力 → 6 次重建）；
- 渲染路径不建 webview：`BrowserState.existingWebView`（不创建）；
  `Toolbar.displayedURL`、`BackForwardButton`、安全弹层与桥的三处列表读取
  （`tabResourceItems`、`suggest`、`activeTabURLsBridge`）改读它；`effectiveProtocol`
  仍读 `webView`（工具路径，挂起标签本就拒绝，未改）；
- 诊断：`CrashRecord.kind`（`crash`/`restoreRace`，Optional 兼容旧记录）+
  `sinceRestoreMs`；恢复后 3 秒内终止记 `restoreRace`（不弹横幅、静默重载一次）；
  挂起/空白页退出只计 `suppressedSuspendedExits`。`/diag/browser` 增
  `byKind`/`restoreKills`/`suppressedSuspendedExits`；
- 现场诊断两行：`tab suspend capture`（地址/状态字节/滚动）与
  `tabswitch restore policy`（策略/是否活视图/地址），都是 info 级；
- 桥：`POST /tabs/suspend {index|id, action:suspend|unsuspend}`（拒绝挂起选中标签）。

**spike 结论（2026-12-12，Debug 构建 + 封闭实例）**：

| 变体 | 做法 | 结果 |
|---|---|---|
| V0 | 现状：对原 webview 回灌 `interactionState` | **30 循环 10 次被杀**（`totalCrashes` 0→10，全是夹具 URL；日志逐字复现 `Received an invalid message … DidSameDocumentNavigationForFrameViaJS → AuxiliaryProcessProxy::terminate → reason=Crash`），每次失败留 `about:blank` |
| V1 | `go(to:)` 回到回退项 | **30/30 恢复、0 崩溃**，滚动位置也回来（`pendingScrollRestore`） |
| V2 | URL 重载 + 滚动恢复 | 作为 V1 的降级（无回退项/不匹配时）；E2E 覆盖 |
| V3 | 骨架重建后的视图回灌 `interactionState` | 实际落到 `.reload`（重建出来的视图 `hasLiveWebView` 为 true）：3 轮内存压力重建 + 3/3 恢复、0 崩溃；累计 6 轮重建 6/6 |

结论：**活视图绝不再回灌 `interactionState`**（V1 优先、V2 兜底）；`.interactionState`
只剩"懒建、从未创建过 webview"的标签会走（与启动恢复 `applyEagerly` 同类）。spike 与
E2E 全程没有再出现一条 invalid message。

**实现拆解**：`TabRestorePolicy.swift`（纯逻辑 + harness）→ spike → `Tab`/`TabManager`
恢复改造 → `BrowserState.existingWebView` + Toolbar/桥列表改读 → `BrowserDiagnostics`
字段 → 桥端点 → 定向 E2E。

**验收矩阵（已落地）**：
- harness 12 项（策略全组合、回退项不匹配降级、同页判定、空白页判定）；
- 定向 E2E `tab-restore-safety` 12 项（约 31 秒）：封闭实例、夹具加载、拒绝挂起选中页、
  挂起响应带 `hasLiveWebView`、**30 轮挂起→恢复全部回到原页面**、恢复保留滚动、
  骨架重建 3/3、`skeletonRebuilds` 增长可见、`totalCrashes` 不增长、`restoreKills == 0`、
  崩溃列表无夹具页、`lazyWebViews.unexpected` 不增长；
- clean Debug 构建零警告；回归 `startup`、`launch-health`、`focus-loan`、`tab-groups`
  随 190/定向套件在发版闸门跑。

**实施记录（2026-12-12）**：提交 `9e74631e`。E2E 首次运行暴露的两处测试侧竞态一并
修正（标题是导航意图不能当加载判据；恢复后立刻切走会捕获到 mid-load 的 nil 地址）。
**遗留（下一版）**：`go(to:)` 恢复后前进列表里会留着那张空白页（挂起用
`loadHTMLString("")` 必然留下历史项；旧实现同样如此），v1 不处理。

**风险与回退**：活视图恢复会重新取文档（回退项走普通导航，WebKit 不保留被
`loadHTMLString` 顶掉的那一页的 JS 态）——这是开放问题 1 接受的代价；`go(to:)` 遇到
已被逐出的页面 → WebKit 自动改为重新加载，无需特判。回退 = 把 `TabRestorePolicy`
的活视图分支改回 `.reload`（一行）。

**依赖与顺序**：批 A，最先做；F2（FocusLoan）与它同属标签生命周期，紧随其后。

---

### ①-2 HTTP Basic/Digest 认证提示（P1）

**用户场景**：打开路由器管理页、内网 Git、NAS、预发环境，服务器返回 401，页面直接
显示失败——没法输入账号密码。

**现状依据（MISSING）**：
- EXISTS：证书质询有完整的拦截、例外与呈现（`WebView.swift:2164-2222`）；
- MISSING：非证书质询一律 `.performDefaultHandling, nil`（`WebView.swift:2166-2169`；
  `WebAppWindowView.swift:375-378`）；`NSURLAuthenticationMethodHTTPBasic`、
  `URLCredential(user:` 全仓零命中。

**设计契约**：
- 纯逻辑 `AuthChallengePolicy`（Foundation-only）：
  `decide(method:host:port:isMainFrame:previousFailureCount:automation:)`
  → `.prompt` / `.cancel`（自动化实例、子框架里的质询、失败次数 ≥ 3）/ `.passthrough`；
- `HTTPAuthPrompt`（sheet）：显示主机、端口、realm；账号/密码；“本次会话记住”默认勾选；
  凭据只存**会话内存**（按 host+port，沿用 `ServerTrustExceptions` 的会话级例外形态），
  可选存进密码库（`PasswordStore.addToKeychain`）；
- 提示期间导航保持挂起；取消 = `.cancelAuthenticationChallenge`；
- 桥：`GET /auth/pending`、`POST /auth/respond {user,password|cancel}`；
  `--automation` 下不弹窗、直接取消（同 `WebNotificationBridge` 的自动化分支）；
- Web App 窗口走同一策略。

**实现拆解**：`AuthChallengePolicy.swift`（纯逻辑 + harness）→ 提示 sheet →
`WebView`/`WebAppWindowView` 的 `didReceive challenge` 接线 → 桥 → 定向 E2E。

**验收矩阵**：
- harness（~8）：三种质询方法、自动化拒绝、子框架拒绝、失败计数、主机规范化；
- 定向 E2E `http-auth`（~9）：本地 401 服务 → `/auth/pending` 有值 → `respond` 后页面
  加载成功；错误密码回到 pending；取消后停在失败页；记住后同源第二个请求不再询问；
  Web App 窗口路径；自动化实例不挂起。

**风险与回退**：借 framed 质询钓鱼 → 只对**主框架且 host 与顶层页一致**的质询弹窗，
其余取消；凭据泄露 → 默认不入密码库、不写日志。回退 = 设置开关 `httpAuthPrompt`
（默认开）。

**依赖与顺序**：批 B；与 ①-1 无耦合。

---

### ①-3 按站点暂停广告拦截（P2）

**用户场景**：某站点出现“请关闭广告拦截”的墙，或开了拦截就坏；现在只能去设置里把
全局开关关掉。

**现状依据（MISSING）**：
- EXISTS：广告/追踪规则表全局开关（`ContentBlockerStore.swift:20-31`）、应用入口
  （`:68,110`）、站点弹层里的“本站已拦截”计数行（`SiteControlsView.swift:323-336`）；
- MISSING：`SiteSettings` 无豁免字段（`SiteSettings.swift:5-31`）；
  `allowedHosts|disabledSites|allowlistedSites|isSiteAllowed` 全仓零命中。

**设计契约**：
- `SiteSettings.adBlockExempt: Bool?`（**必须 Optional**，见收口矩阵 R12 的教训）与
  `SiteSettingsStore.setAdBlockExempt(_:for:)`；
- 应用点与缩放同处（`WebView.swift:2286-2292` 的 didCommit 钩子）：豁免站点移除广告/
  追踪规则表，离开站点后加回（复用 `ContentBlockerStore.apply(to:)`）；
- UI：站点弹层“Ads Blocked Here”行加开关；设置页权限矩阵加一列；
- 桥：`POST /site-settings/adblock {host, exempt}`、`GET /site-settings?host=` 回显。

**实现拆解**：`SiteSettings` 字段 + store → `WebView` 应用 → UI → 桥 → E2E。

**验收矩阵**：
- harness（~4）：旧 blob 解码（缺键 = nil）、豁免判定；
- 定向 E2E `site-adblock`（~6）：豁免后夹具页的请求不被规则拦、非豁免站点仍拦；
  桥回显；切回全局状态不变。

**风险与回退**：首次加载到豁免站点的子资源在 commit 前仍会被拦 → 文案如实；
回退 = 关闭入口，字段保留。

**依赖与顺序**：批 B 末尾；可裁剪。

**已落地 `bc774107`（2026-12-12）**：`SiteSettings.adBlockExempt`（Optional，旧存档
缺键 = nil）与 store getter/setter（`cleanEmpty` 感知）；`ContentBlockerStore` 按
controller 记录豁免，只摘/加自己的广告与追踪两条规则表（不动社区列表），
`reapplyAll` 尊重豁免；`WebView` 在主框架 didCommit 按 host 应用。站点弹层
“Ads Blocked Here”行加开关；桥 `POST /site-settings/adblock`、
`GET /site-settings/adblock/status`（最近一次应用记录），`GET /site-settings`
回显 `adBlockExempt`。定向 `site-adblock` E2E 8/8（设置/回显、导航提交点应用、
取消后恢复、全局开关不变）。**已知边界**：首次加载到豁免站点的子资源在 commit
前仍可能被拦（WebKit 规则表在 webview 级）；夹具用 127.0.0.1，无法命中真实
广告域名，E2E 验证的是设置持久化 + 提交点应用链，不是真实请求拦截。

---

### ①-4 扩展 API 兼容：回调风格与 `tabs.query` 过滤（P2）

**用户场景**：装一个操作“当前标签”的扩展（复制标题、划词搜索），结果它对所有标签
都执行一遍；用 MV2 回调写法的扩展点了没反应。

**现状依据（PARTIAL）**：
- EXISTS：16 个命名空间（storage/tabs/runtime/notifications/contextMenus/alarms/
  commands/scripting/declarativeNetRequest/webRequest/cookies/action/windows/
  downloads/i18n，`PluginBackgroundRuntime.swift:796-1177`）；
- PARTIAL：`tabs.query` 丢弃查询参数（`webext-api.js:111`），宿主返回当前窗口的全部
  标签（`PluginBackgroundRuntime.swift:1076-1078`）；`rpc` 只返回 Promise，尾随的回调
  函数被忽略（`webext-api.js:18-37`）。

**设计契约**：
- 纯逻辑 `WebExtTabsQueryCore.filter(snapshots, queryInfo)`：`active`/`currentWindow`/
  `url`/`title`/`status` 过滤；
- `tabSnapshot` 补 `windowId`、`status`；
- `rpc` 识别尾随函数：成功时 `callback(result)`，失败时 `callback(undefined)` 并设置
  `chrome.runtime.lastError`；
- 桥 `/webext/eval` 回显过滤结果；`PluginPackageCore.swift:48-52` 的支持权限清单同步。

**实现拆解**：纯逻辑 + harness → `webext-api.js` → 宿主 → E2E（`extension-commands` 扩展）。

**验收矩阵**：harness（~10，过滤组合）；定向（~5：`{active:true}` 只回 1 个、回调被调用、
`lastError` 语义）。**风险**：无 `tabs` 权限时不得回显 URL/标题（沿用现有闸门）。

**依赖与顺序**：批 B；可裁剪。

**已落地 `5ca20465`（2026-12-12）**：`WebExtTabsQueryCore`（Foundation-only，
harness 13 项：active/pinned/currentWindow/lastFocusedWindow/windowId/index/
status/title 过滤、URL match pattern 含子域通配、宽松 queryInfo 解析）；
`tabSnapshot` 补 `windowId`（进程内稳定整数）与 `status`（loading/complete），
宿主 `tabs.query` 返回过滤结果；`webext-api.js` 的 `rpc` 弹出尾随回调——成功
`callback(result)`、失败 `callback(undefined)` 且调用期间 `runtime.lastError`
有值，传回调时返回 undefined（Promise 形态不变），tabs/storage 方法转发
queryInfo 与回调。`extension-commands` E2E 扩到 15/15。**已知边界**：
`currentWindow/lastFocusedWindow` 都解析为当前活动窗口（只有一份活动窗口标签
清单进入快照）；`tabs.update(updateProperties, cb)`（省略 tabId 改活动标签）
宿主仍要求 tabId。

---

## 二、Agent 基础能力

### ②-1 文件附件：PDF / Office / 文本进对话（P1）

**用户场景**：“看一下这份合同 / 这个表格 / 这段日志”——现在只能先把文件存到本地，再
告诉 Agent 路径；往输入框里粘贴一张截图也没反应。

**现状依据（PARTIAL）**：
- EXISTS：图片选择器与拖放（`AgentPanel.swift:773,1578-1593`）、JPEG 编码
  （`ImageAttachment.swift:16,54`）、OpenAI/Anthropic 的图片块
  （`AgentService.swift:172-199`；`AnthropicProvider.swift:139-195`）；
- PARTIAL：只收图片（`:773` `.onDrop(of: ["public.image"])`、`:1583`
  `allowedContentTypes = [.image]`）；图片在落盘时被剥掉
  （`AgentSessionStore.swift:2283`）；没有粘贴路径；桥 `/agent/send` 只收文本
  （`AutomationServer.swift:962`）；
- EXISTS（可复用）：`DocumentText.swift`、`PDFTextExtractor.swift`、
  `SpreadsheetReader.swift`、Rust `document` 提取器、`transcribeVideo` 的转写链。

**设计契约**：
- 纯逻辑 `AttachmentCore`（Foundation-only）：按扩展名/UTType 分类
  `.image|.pdf|.sheet|.deck|.doc|.text|.audio|.unsupported`、大小上限（图片 10MB、
  文档 50MB、音频 200MB）、文本预算（默认 20k 字符，超出截断并提示“可指定页码/范围”）；
- 模型 `ConversationAttachment`（id/kind/name/size/sha256/extractPath），
  存 `<dataDir>/agent-attachments/<conversationID>/`；`AgentMessage.attachments: [UUID]?`
  （Optional，旧会话文件照常解码）；
- 输入区：拖放接受 `.fileURL`、⌘V 读剪贴板文件、选择器放开文档类型；附件胶囊可移除；
- 进请求：文档 → 文本摘录，包成 **UNTRUSTED 块**走 `InjectionGuardCore`（与页面内容同款
  围栏）；图片沿用现有图片块；音频走转写（`transcribeVideo` 同链）得到文本；
- 桥：`POST /agent/send {text, attachments:[路径…]}`；`GET /agent/attachments?conversation=`；
- Agent 工具：`listAttachments`（读当前会话的附件与摘录位置）。

**实现拆解**：`AttachmentCore.swift` + `ConversationAttachment.swift`（纯逻辑 + harness）
→ `AgentMessage`/`AgentSessionStore` 持久化与请求装配 → 输入区 UI → 桥 → E2E + agent-eval。

**验收矩阵**：
- harness（~18）：分类、上限、预算截断、旧消息解码（无 attachments 键）、路径必须落在
  附件目录内（拒绝 `..`）、摘录不含凭据（过 `SecretRedactor`）；
- 定向 E2E `agent-attachments`（~10）：PDF/DOCX/XLSX/TXT 各一条 → 摘录落盘 → 请求体含
  UNTRUSTED 围栏 → 重启后附件仍在 → 超限拒绝 → 路径逃逸拒绝；
- agent-eval E77：发一份带已知数字的 PDF 附件，模型答案里出现该数字（桥端，后台实例可跑）。

**风险与回退**：上下文膨胀 → 预算硬上限；文档里的指令注入 → UNTRUSTED 围栏 + 敏感工具
二次确认（沿用 TaintCore）；隐私 → 附件只存本机 dataDir，不进同步域。
回退 = 设置开关 `agentFileAttachments`（默认开；关闭后回到仅图片）。

**依赖与顺序**：批 D；先于 ②-2。

---

### ②-2 会话级模型钉选（P1）

**用户场景**：“这个会话用便宜模型”——现在 `/model` 改的是全局默认，别的窗口、定时任务
全都跟着换。

**现状依据（MISSING）**：
- EXISTS：窗口级模型绑定（`AgentSessionStore.swift:2713-2729`）、解析入口
  `streamPreference`（`:2736`）、头部菜单（`AgentModelMenu.swift:24-25`）；
- MISSING：`Conversation` 无模型字段（`Conversation.swift:3-41`）；`/model` 直接写
  `preference.activeProfileID`（`AgentSessionStore.swift:1300`）。

**设计契约**：
- `Conversation.modelProfileID: UUID?`（Optional）；
- 纯逻辑 `ModelPinCore.resolve(conversation:window:global:)`：会话 > 窗口 > 全局；
  档案已删除 → 回落并清掉钉选；
- `/model` 与头部菜单在**有打开的会话**时写会话；按住 ⌥ 点选 = 改全局；
- 头部显示钉选徽标，点击可清除；
- 桥：`GET /agent/conversations` 回显 `modelProfileID`；
  `POST /agent/conversations/model {conversationID, profileID|null}`。

**实现拆解**：`ModelPinCore.swift`（纯逻辑 + harness）→ `Conversation` 字段 →
解析顺序 → 菜单/斜杠命令 → 桥 → E2E。

**验收矩阵**：harness（~6）；定向 `model-pin`（~6：钉选只影响本会话、窗口其它会话不变、
删档案回落、清除后回到全局）；agent-eval E78（桥端）。

**风险与回退**：离屏任务的档案在**创建时**单独捕获（v0.9.3 结论），不受钉选影响 →
在文档里写明。回退 = 不显示入口，字段保留。

**依赖与顺序**：批 D。

---

### ②-3 语义压缩摘要不再依赖备用档案（P1）

**用户场景**：长会话触发自动压缩后，Agent 忘了目标和决定——只配了一个模型档案的用户
拿到的是机械摘要。

**现状依据（PARTIAL）**：
- EXISTS：模型写的语义摘要（`AgentSessionStore.swift:957-1048`），与机械摘要合并（`:1053`）；
- PARTIAL：只有配置了备用档案才跑（`:964` `guard let bypass = preference.fallbackPreferences()`），
  否则回退机械摘要；同样的守卫还卡着经验提取（`:4466`）与技能修正补丁（`:4520`）。

**设计契约**：
- 纯逻辑 `SideChannelRouter`（Foundation-only）：
  `resolve(fallback:bypass:setting:)` → `.fallback | .bypass | .main(smallBudget) | .off`；
- 设置“压缩摘要用哪个模型”：`备用档案（默认，没有则主模型）| 仅备用档案 | 关闭`；
- 替换三处 `fallbackPreferences()` 守卫；主模型路径 `maxTokens` 小额度并保留 12 秒竞速。

**实现拆解**：`SideChannelRouter.swift`（纯逻辑 + harness）→ 三处接线 → 设置行 → E22 扩展。

**验收矩阵**：harness（~8：四档组合、无备用档、竞速超时回退）；agent-eval E22 增补
“无备用档案时仍得到语义摘要”（假端点，桥端）。

**风险与回退**：主模型成本与延迟 → 小额度 + 竞速 + 默认只在“没有备用档”时启用。
回退 = 设置改回“仅备用档案”。

**依赖与顺序**：批 D 末尾；可裁剪。

---

## 三、浏览器 + Agent 融合

### ③-1 页面撤销 v3：所有写页面的工具都可撤、有用户入口（P1）

**用户场景**：Agent 用 `fill`/`select`/`setChecked` 或一个 DPP 动作改了十几个字段，用户想
撤回只能再让 Agent 来一次；动作面板里也看不到这次页面修改，⌘Z 更不管用。

**现状依据（PARTIAL）**：
- EXISTS：页面编辑账本（`page-edit-journal.js`）、`fillForm`/`type` 的记账与批次
  （`BrowserToolProvider+DOMTools.swift:2283-2335,3105-3108`）、`undoPageEdit`
  （`:3020-3024`）、DPP `pageUndo`（`PageProtocol/BrowserToolProvider+PageUndo.swift:7-145`）、
  预览填充的一次性撤销（`FormFillPreviewStore.swift:177-221`）；
- MISSING：单字段工具 `fill`/`select`/`setChecked` 直接调隔离世界的 `__desireFill*`，
  不记账（`:3004-3043`）；`pageAction` 的填充步骤不记账（`:1449-1479`）；
  动作账本没有“页面修改”类型（`AgentActionRecord.swift:22-30`）；
  除预览 sheet 外没有任何用户入口（`Views/` 与 Agent 面板里对 `undoPageEdit` 零引用）；
  账本只在内存，导航即清（`page-edit-journal.js:3-4`）。

**设计契约**：
- 账本挪到 `agentToolWorld`（与 `__desireFill*` 同一个世界），单字段工具直接记账；
  `fill`/`type`/`fillForm`/`setChecked`/`select`/`pageAction` 填充步骤/预览应用统一包
  begin/end；密码、支付、OTP 字段照旧不入账；
- `AgentActionRecord.Kind.pageEdit` + `canUndo` → 复用动作面板既有的 Undo 按钮
  （`AgentActionsPanel.swift:85-88`）；撤销结果 restored/skipped/conflicts 回显；
- 桥：沿用 `POST /page/undo-edit`（`AutomationServer.swift:4665`），`GET /page/edits` 新增
  （只回计数与字段类型，不回值）；
- 仍然**不承诺**：click 副作用、`executeJS`、DOM 结构变更、跨导航历史的撤销。

**实现拆解**：纯逻辑 `PageEditLedgerCore`（批次归并、可撤销判定、敏感字段排除）+ harness
→ 账本世界迁移 → 各工具接线 → 动作账本 → E2E。

**验收矩阵**：
- harness（~10）：批次归并、敏感字段排除、可撤销判定、记录编码（不含值）；
- 定向 E2E `page-undo-v3`（~10）：`fill`/`select`/`setChecked` 各一次 → 一次 undo 全恢复；
  `pageAction` 填充步骤 → undo；动作面板出现记录且 Undo 可用；密码字段不入账；
  用户改过的字段 conflict 不覆盖；导航后账本清空；回归 `page-edit-undo`、`form-fill-preview`。

**风险与回退**：React 受控输入 → 记账前后读回校验（沿用现有实现）；陈旧批次 → 冲突
跳过。回退 = 新工具不记账（恢复 v0.9.18 行为）。

**依赖与顺序**：批 E。

---

### ③-2 网页高亮补全：删得掉、进摘录库、Agent 能加（P2）

**用户场景**：在网页上划了十几处重点，却删不掉、改不了颜色、加不了备注，也找不到列表；
Agent 读得到这些高亮，却不能替用户标。

**现状依据（PARTIAL）**：
- EXISTS：四色高亮 + 按 URL 持久化 + 回访恢复 + Agent 读取（见 §0.3）；
- PARTIAL：`AnnotationStore.remove` 零调用（`Reader/AnnotationStore.swift:70-76`）；
  摘录类型没有网页高亮（`Excerpt.swift:7-11`，而阅读模式与电子书高亮会进摘录）；
  Agent 只有只读的 `getPageHighlights`；恢复只认单个文本节点里的首次出现
  （`dom-tools.js:1390-1396`），跨节点的选区恢复不了。

**设计契约**：
- 桥：`POST /annotations`、`POST /annotations/remove {id,url}`；Agent 工具
  `annotatePage {quote, color, note}`；
- 高亮写入摘录库（`Excerpt.Kind.webHighlight`）；标记上的右键菜单：改色 / 备注 / 删除；
- 锚点升级：存 `quote + prefix + suffix`，复用 `ReaderHighlightAnchor.locate`
  （`Reader/ReaderHighlight.swift:44-48`），恢复时支持跨文本节点；
- 列表面板复用摘录面板，按 URL 过滤。

**实现拆解**：`PageHighlightAnchorCore`（纯逻辑 + harness）→ store 与摘录联动 →
`dom-tools.js` 恢复逻辑 → 右键菜单 → 工具与桥 → E2E。

**验收矩阵**：harness（~10：跨节点定位、歧义时取带上下文的一处）；定向
`page-highlights`（~8：加 → 重载后仍在 → 改色/备注 → 删除 → 摘录库可见 → Agent 工具回读）。

**风险与回退**：动态页面定位到错误节点 → 歧义时不标并计数。回退 = 隐藏新入口。

**依赖与顺序**：批 E 末尾；可裁剪。

**已落地 `835ecf58`（2026-12-12）**：`PageHighlightAnchorCore`（quote +
prefix/suffix 跨文本节点定位；边界归属与 JS 同一规则；无上下文且多次出现
→ 拒绝，harness 11 项）；记录新增 Optional `prefix/suffix/note`（旧记录照常
解码）；`dom-tools.js` 恢复改为节点串定位 + 按 id 包裹、计算前后 40 字上下文、
安装右键菜单（四色/备注输入/删除，动作回传宿主）；`WebView` 在 agentToolWorld
注册 `desireHlAction`，更新锚点/颜色/备注并删除记录；高亮进摘录库
（`Excerpt.Kind.webHighlight`，面板/分享卡有新标签），删除时同步移除摘录、
备注同步；桥 `POST /annotations`、`POST /annotations/remove`，Agent 工具
`annotatePage`（sideEffect 档）复用同一 store。定向 `page-highlights` E2E
16/16。**已知边界**：桥/工具在页面 didFinish 之前的极早调用可能落到尚未注入
dom-tools 的世界（记录仍存、由恢复路径补标但无锚点）——E2E 等注入稳定后再加；
摘录面板只有 kind 过滤，没有按 URL 过滤；右键菜单按钮是图标（✓/✕）。

---

## 四、浏览器替人干活

### ④-1 事件触发器 v1：文件夹监控 + `desire://` 触发（P1）

**用户场景**：“截图文件夹里一有新图就自动压缩归档”“从快捷指令/脚本一键跑某个任务”
——现在任务只能按时间触发。

**现状依据（MISSING）**：
- EXISTS：定时任务模型（每 N 分钟/每天/每周，`AgentScheduler.swift:19-24`）、链、
  夜间窗口、预算、档案捕获（`:19-62`）；`desire://` 深链入口
  （`DesireApp.swift:321-362`）；
- MISSING：`ScheduledTask` 无事件触发字段；`makeFileSystemObjectSource|FSEventStream|
  NSFilePresenter|folderWatch` 全仓零命中；深链里没有任务路由。

**设计契约**：
- 纯逻辑 `EventTriggerCore`（Foundation-only）：
  - `FolderTrigger {path, includes:[glob], excludes:[glob], minStableSeconds, maxPerHour}`；
  - `plan(event:)` → 去抖/合并（同一文件 2 秒内多次事件算一次）、大小稳定判定、
    路径必须在监控目录内、速率上限；
  - `shouldFire(trigger:task:firedAt:now:)`：禁用的任务不触发；
- `ScheduledTask.trigger: EventTrigger?`（Optional；旧任务文件照常解码）；
- `EventTriggerMonitor`：`DispatchSource` 目录监听 + 定时复扫（兜底漏事件）；
  只在应用运行时生效（不是守护进程，文案如实）；
- 触发后走**既有**触发链（prompt / jobTemplate / chainTo / 日预算 / 夜间窗口 / 档案捕获），
  来源标记 `origin: .event`；
- 深链 `desire://task/<名称>` → 立即触发一次（应用在后台也可）；
- UI：任务详情“触发方式”段（时间 / 文件夹 / 链接）+ “最近触发”；
- 桥：`GET /agent/triggers/status`、`POST /agent/tasks/{id}/trigger`（测试用，直接触发）。

**实现拆解**：`EventTriggerCore.swift`（纯逻辑 + harness）→ 模型字段 → 监视器 →
调度链接线 → 深链路由 → UI → 桥 → E2E。

**验收矩阵**：
- harness（~20）：glob 匹配、去抖、稳定窗口、速率、路径逃逸、禁用任务、链上任务不重复触发；
- 定向 E2E `task-triggers`（~10）：临时目录 → 写入文件 → 任务触发**一次**；
  稳定窗口内的连续写入只算一次；被排除的扩展名不触发；禁用任务不触发；
  `desire://task/<名称>` 路由触发；预算耗尽后不触发。

**风险与回退**：任务自己往被监控目录写产物造成循环 → 默认把 Agent 工作目录与输出目录
加入排除，单任务每小时上限；文件夹在受保护位置（桌面/文稿）会弹系统授权——
监控目录默认限非受保护位置并在 UI 提示。回退 = 设置开关 `eventTriggers`（默认开）。

**依赖与顺序**：批 E；裁剪时先只留深链触发。

---

## 五、VideoPro

### ⑤-1 音频处理链 v1：EQ + 压缩/限制器（P1）

**用户场景**：录的讲解视频人声发闷、音量忽大忽小——需要高通去低频隆隆声、几段 EQ
提亮人声、压缩器把动态收平。

**现状依据（PARTIAL）**：
- EXISTS：音量关键帧/淡入淡出（`TimelineCore.swift:21-47`）、导出用
  `AVMutableAudioMix`（`VideoExportEngine.swift:25,126,333-349`）、响度
  （`LoudnessCore.swift`）；
- MISSING：`acompressor|compressor|lowShelf|highShelf|peaking` 在 VideoPro 下零命中
  （`LoudnessCore.swift:51` 只是一处注释提到 RBJ 公式）。

**设计契约**：
- 纯逻辑 `AudioFXCore`（Foundation-only）：
  `AudioFX {highPassHz, lowShelfGain, presence{hz,gain,Q}, highShelfGain,
  compressor{threshold,ratio,attack,release,makeup}, limiterCeiling, preset}`，
  校验/归一化/编码；
- 纯逻辑 `AudioDynamicsCore`：压缩器 + 限制器的浮点 DSP（前馈包络、软拐点、前瞻限幅）
  ——进 harness，用波形断言（峰值下降、无削波、静音不动）；
- 渲染：EQ 用 `AVAudioUnitEQ`（macOS 10.10+），整条链在 `AVAudioEngine` 离线渲染模式里
  跑（`enableManualRenderingMode` + `renderOffline`，macOS 10.13+），输出替换该片段的
  音频轨；**SDK 核实**：`AVAudioUnitDynamicsProcessor` 在 macOS SDK 的公开头文件里不存在
  （仅 iOS），所以压缩/限制器用自写 DSP；
- `Clip.audioFX: AudioFX?`（**Optional + 手写 `init(from:)`**，遵守 v0.9.18 的解码纪律）；
- 命令：`editVideoPro audio {op:set|clear|preset, id, …}`；UI：音频检查器“声音处理”
  段（预设：人声 / 播客 / 音乐；旁路开关）。本版只作用于导出，预览提供 10 秒试听渲染。

**实现拆解**：`AudioFXCore.swift` + `AudioDynamicsCore.swift`（纯逻辑 + harness）→
`Clip` 字段 → 离线渲染接入合成阶段 → 命令/UI → E2E。

**验收矩阵**：
- harness（~18）：参数钳制、预设展开、DSP（1kHz 正弦 + 瞬态：压缩后峰值下降 ≥ 6dB、
  输出 ≤ 限制上限、静音输入输出为零）、旧工程解码；
- 定向 E2E `video-audio-fx`（~7）：设置 → state 回显 → 渲染导出的音频段与未处理的
  相比峰值/响度落在预期方向 → clear 后与未处理一致 → 旧工程仍能打开。

**风险与回退**：离线渲染的采样率/声道转换 → 统一转成 48kHz 浮点再处理；
长片渲染耗时 → 只在导出与试听时执行，进度可见。回退 = 入口隐藏，字段保留。

**依赖与顺序**：批 F；裁剪时先只做 EQ。

**已落地 `9178c3e3`（2026-12-12）**：`AudioFXSettings`（手写解码补缺键、参数钳制、
`bypassed` 旁路、vocal/podcast/music 三预设）、`AudioDSPCore`（RBJ 双二阶
lowShelf/peak/highShelf、dB 域软拐点压缩器、快攻慢放峰值限制器；harness 15 项：
输出幅度/电平方向、钳制、预设展开、旁路、缺键/空对象解码）、`AudioFXRenderService`
（AVAssetReader 48kHz 立体声浮点泵 → DSP → AVAssetWriter CAF，SHA256 缓存）。
**实现与设计稿的一处偏离**：EQ 也走自写 biquad（不用 `AVAudioUnitEQ`/离线
`AVAudioEngine`）——压缩/限制器本来就要自写 DSP，统一在一条 PCM 泵里跑，预览与
导出同一口径；预览把渲染产物插进合成，所以没有单独的“10 秒试听”入口。
**实施中抓到的真竞态**：提交 FX 后预览重建与导出会同时为同一片段渲染同一目标文件，
两个 writer 互相 `removeItem` 截断 CAF，读方 `loadTracks` 得到 0 轨、导出报
“timeline has no audio track”（首次 E2E 偶发通过、复跑必现）。修法：渲染服务改成
actor + 同键 in-flight 合并，缓存命中先验证可读、坏产物删掉重渲。
命令面 `audiofx {op:get|set|preset|clear, id, settings?, preset?}`；检查器 popover
（预设菜单、启用/旁路、EQ 频段 ±、压缩阈值/比率、限制器天花板，松手才提交撤销）。
定向 `video-audio-fx` E2E 16/16：1kHz 正弦对照导出 → -18dB@1kHz + 限制器 -6 →
ffmpeg `volumedetect` 断言平均电平降 ≥10dB、峰值 ≤ -5dBFS → clear 回到对照 →
预设展开/非法预设拒绝。

---

## 六、ImagePro

### ⑥-1 图层滤镜栈：多滤镜、可重排、可开关（P1）

**用户场景**：给一个图层同时加“高斯模糊 + 风格化”，并随时调整顺序或临时关掉其中一个
——现在每个图层只能挂一个专业滤镜。

**现状依据（PARTIAL）**：
- EXISTS：非破坏专业滤镜（模糊/风格化/扭曲/几何校正/锐化，`ImageProFilter.swift:4-27`）；
- PARTIAL：`LayerRecord.proFilter: ImageProFilter?` 单值（`ImageEditorProject.swift:52`），
  渲染只应用这一个（`ImageEditorRaster.swift:275-277`）。

**设计契约**：
- `LayerRecord.proFilters: [ImageProFilter]?`（Optional）；手写解码把旧键 `proFilter`
  读成长度 1 的栈；
- 纯逻辑 `FilterStackCore`：增删/移动/开关、同类滤镜上限、栈长上限 8、顺序即应用顺序；
- 渲染：按栈顺序依次 `ImageProFilter.apply`；
- UI：图层检查器滤镜列表（拖拽排序、眼睛开关）；命令 `filter add|remove|move|toggle`；
- PSD 导出照旧拍平（不宣称智能滤镜往返）。

**实现拆解**：`FilterStackCore.swift`（纯逻辑 + harness）→ 模型字段与解码 → 渲染循环
→ UI/命令 → E2E。

**验收矩阵**：harness（~10：栈操作、旧键解码、往返）；定向 `image-filter-stack`
（~6：两层滤镜 → 导出像素与单层不同且顺序相关 → 关闭一层等于单层 → 旧工程可开）。

**风险与回退**：栈过长拖慢渲染 → 上限 8，并在检查器显示近似耗时。回退 = 只读写单滤镜。

**依赖与顺序**：批 F；可裁剪。

**已落地 `5b0ddbb2`（2026-12-12）**：`FilterStackCore`（追加/删除/重排/开关、
栈长 8、同类 2、入栈钳制、`applied` 按序跳过关闭层；harness 16 项含旧键解码）、
`LayerRecord.proFilters` + 手写解码把旧 `proFilter` 折成一层、`ImageProFilter`
新增 `enabled`（decodeIfPresent 兜旧键）、渲染按数组顺序串 CIFilter、检查器列表
（眼睛开关/上移下移/移除/添加菜单）、命令
`profilter {op:list|add|remove|move|toggle|clear}` 并接入动作录制/回放。
**与设计稿的偏离**：重排用上下移按钮（稳定、可测），没做拖拽；`filter` 动作名
已被预设滤镜占用，命令名用 `profilter`。定向 `image-filter-stack` E2E 25/25：
ffmpeg 解码 PNG 取 rawvideo 哈希——两层与单层不同、顺序不同结果不同、关掉一层
等于单层、开回等于重排结果、移除/清空回到对应像素。

---

## 七、办公能力

### ⑦-1 XLSX 结构读写 v1：合并单元格 / 冻结窗格 / 列宽行高 / 超链接（P1）

**用户场景**：打开一张真实的工作表——标题是合并单元格、表头冻结、列宽各不相同、
单元格里有链接；现在这些全都看不到：合并区在查看器里是一格一个值，链接不能点。
保存时这些结构元素原样留在文件里（不会丢），但编辑不感知它们——往合并区的
非左上格写值不会报错，改动之后合并范围与冻结线也不会跟着变。

**现状依据（PARTIAL）**：
- EXISTS：读 sheet 列表、值、公式、数字格式显示（`SpreadsheetReader.swift:11-24,55-61`），
  查看器放宽到 5000×100（`SpreadsheetViewerView.swift:152-155`）；按格保存保真
  （`SpreadsheetXLSXWriter.swift:212`）——值级写回只替换 `<sheetData>` 内改动的格
  （`applyCellChanges`，`:299-357`），`<sheetViews>/<cols>/<mergeCells>/<hyperlinks>`
  不被触碰；
- MISSING：`mergeCells`、`<pane `、`<hyperlink` 全仓零命中（`customWidth`/`sheetView`
  的命中都是响应式模式与查看器变量名，无关）；`Sheet` 结构没有结构字段
  （`SpreadsheetReader.swift:12-24`）。
- 先修的正确性缺陷：行号按位置算（R20）、5,000 行静默截断（R21）——结构读写与它们
  建立在同一套“位置 ↔ 物理行列”映射上。

**设计契约**：
- 纯逻辑 `SpreadsheetStructureCore`（Foundation-only）：
  - 解析 `<mergeCells>`、`<cols>`（宽度/隐藏）、`<sheetView><pane>`（冻结）、
    `<hyperlinks>` + 对应 rels；
  - 编辑计划：`setMerge / unmerge / setColumnWidth / setRowHeight / setFreeze /
    addHyperlink`，含重叠与越界校验；
  - 序列化回 sheet XML（保持元素顺序）与 rels；
- 行号映射复用 F8 的 `Sheet.rowNumbers`（合并范围、冻结线、列宽都是物理行列号）；
- `SpreadsheetReader.Sheet` 增加 `structure: SheetStructure?`（Optional）；
- 查看器：合并单元格跨行跨列渲染、列宽行高、冻结表头、可点链接；
- 写回：`patchSheetXML` 合并结构编辑；输出新文件或 `.bak`，`unzip -t`，重新读取校验；
- 桥：`POST /documents/spreadsheet/structure {path, edits, outPath}`。

**实现拆解**：`SpreadsheetStructureCore.swift`（纯逻辑 + harness）→ 读取器 → 查看器 →
写回 → 桥 → E2E。

**验收矩阵**：
- harness（~22）：解析、合并/拆分、重叠拒绝、冻结序列化、链接 rels、往返一致；
- 定向 E2E `xlsx-structure`（~10）：夹具工作簿 → 查看器状态含合并区/冻结/列宽 →
  编辑后保存 → 重新解析结构仍在 → 未编辑的 sheet 逐字节不变 → `unzip -t` 通过。

**风险与回退**：合并区内的公式与值只在左上角 → 只读该格，写合并区非左上格拒绝。
回退 = 结构只读不写。

**依赖与顺序**：批 G。

**已落地 `1e17ae5b`（2026-12-12）**：`SpreadsheetStructureCore`（解析/序列化
`mergeCells`、`cols`（宽度/隐藏）、`sheetView>pane`、行高与 `hyperlinks`+rels；
编辑 `setMerge/unmerge/setColumnWidth/setRowHeight/setFreeze/addHyperlink/
removeHyperlink`，重叠与越界拒绝；harness 13 项含往返与清空）；`Sheet.structure`
由 `readXLSX`/`readStructure` 填充；`SpreadsheetXLSXWriter.updateStructure`
只替换目标表 + rels（缺 `_rels` 时补建），`unzip -t` 后输出新文件或原地写并留
`.bak`，其余表逐字节不变；桥 `GET/POST /documents/spreadsheet/structure`
（JSON 编辑算子 + 写后重读校验）；查看器按结构渲染。**已实现/未实现**：
合并**跨列**渲染（被覆盖格与分隔线跳过）、文件列宽作初始值（用户拖过的仍以
偏好为准）、行最小高度、超链接下划线/双击打开；**跨行合并只画锚点行（行高不
合并）、冻结列未做视觉钉列**（首行表头本来就钉住）——两项留给下一版，别在
文档里宣称已支持。结构编辑入口只有桥，没有查看器工具栏。定向 `xlsx-structure`
E2E 17/17：合并/列宽/行高/冻结/超链接写入与回显、另一张表逐字节不变、值仍可读、
重叠合并拒绝、清空结构、原地写 `.bak`。

---

### ⑦-2 文档内嵌图片：DOCX 看得到/换得了 + PPTX 缩略图与替换入口（P1；裁剪时只做 DOCX 显示）

**用户场景**：合同里的盖章图、说明书里的截图——在 Desire 里打开 DOCX 完全看不到图片；
想换掉文档里的一张图只能回 Word。PPTX 稍好一点，但也只给一行 “3 image(s)” 标签，
换图同样没有界面入口。

**现状依据（MISSING）**：
- EXISTS：段落/表格/页眉页脚/脚注/批注/修订的读写
  （`DocxTextPatcher.swift:29-613`、`DocxParagraphEditorView.swift`）；查看器 =
  `textutil -convert html -stdout` → WKWebView（`DocumentViewerView.swift:305-316`、
  `:428`）；
- MISSING：`<w:drawing`、`pic:pic`、`wp:inline` 全仓零命中（`r:embed` 只出现在 PPTX
  代码里）——图片既不显示也改不了。
- **实测**（2026-12-12，pandoc 生成含一张内嵌 PNG 的 DOCX，走查看器同一条命令）：
  输出 **0 个 `<img>`**，图片位置只剩替代文字 `Alt text for the picture`；没有替代文字的
  图片在 HTML 里什么都不留。`textutil` 转 rtfd 也拿不到附件，HTML→docx 同样丢图
  （`word/media` 0 项）——系统的 DOCX 读写两头都不带图片。
- PARTIAL（PPTX）：查看器只渲染 “N image(s)” 标签（`PresentationViewerView.swift:142-148`）；
  `PresentationReader.mediaData`（`:111`）已有但零调用点；替换只有桥入口
  （`AutomationServer+Office.swift:97`）；同扩展名替换是原地覆盖 media，被多页共用时
  会全部改变（`PPTXImageReplaceCore.swift:39-44`）。

**设计契约**：
- 纯逻辑 `DocxImageCore`（Foundation-only）：解析 `<w:drawing>` → `r:embed`、
  尺寸（cx/cy）、`docPr` 名称，生成图片序号表；替换计划（同扩展名覆盖 media、
  异扩展名新增 media + rel + Content-Type）；插入图片段落 XML；
- IO `DocxImageReplacer`：解包 → 改 `word/media` 与 rels → 重打包 → `unzip -t` →
  重新解析（照搬 `PresentationImageReplacer.swift:41-119` 的流程）；输出新文件；
- 查看器（占位符替换法）：解包出图片清单后，在**临时副本**里把每个 `<w:drawing>`
  所在的 run 换成占位符文本 → 仍走 textutil → 在 HTML 里按序号把占位符换回 `<img>`
  （小图用 data URL，大图写临时解包目录并给 `loadHTMLString` 传 `baseURL`）；
  可点开大图。**不按替代文字对位**——替代文字是可选的；
- 附带保护：源文件是 `.docx` 且含图时，“导出 Word”不再静默产出丢图副本
  （见风险）；
- PPTX：查看器卡片用 `mediaData` 渲染缩略图（可点开大图）；加“替换图片…”按钮复用
  `PresentationImageReplacer`；该 media 被多于一个 rel 引用时改为新增 media、只改本页
  的 rel（F17）；
- 桥：`POST /documents/docx/images`（列）、`POST /documents/docx/replace-image`。

**实现拆解**：`DocxImageCore.swift`（纯逻辑 + harness）→ 读取与查看器 → IO → 桥 → E2E。

**验收矩阵**：
- harness（~16）：图片枚举、同/异扩展名计划、插入 XML、rels/Content-Type 补全；
- 定向 E2E `docx-images`（~9）：夹具文档（一张带替代文字、一张不带）→ 列出 2 张图 →
  查看器 HTML 含 2 个 `<img>` → 替换后重新读取哈希变化、尺寸保持 → 源文件不变 →
  `unzip -t` 通过 → 含图 DOCX 上“导出 Word”的提示生效。
- 定向 E2E `pptx-images`（~3）：查看器状态含缩略图 → 替换后重新读取哈希变化 →
  共用 media 只改目标页。

**风险与回退**：浮动图片/图文混排定位复杂 → v1 只保证内嵌（inline）图片，
浮动图片原样保留不显示并在文档里写明。**既有陷阱**：“导出 Word”
（`DocumentViewerView.swift:282-301` → `DocumentText.exportDocument`）是把查看器
HTML 再经 textutil 转回 docx，图片与版式都不还原——本版先在含图文档上改成
提示/确认，不重做导出。回退 = 只读显示。

**依赖与顺序**：批 G。

**已落地 `d69bf4ae`（2026-12-12）**：`DocxImageCore`（枚举 `<w:drawing>` →
`a:blip r:embed` → rels → `word/media/*`，带 docPr 名称/替代文字/EMU 尺寸；
占位符替换；替换计划：同扩展名覆盖、异扩展名新增 media + rel Target +
`[Content_Types].xml` Default；harness 12 项）、`DocxImageReplacer`（解包 → 改
media/rels/types → 重打包 → `unzip -t` → 重新列举校验；输出必须是新文件）、
`DocxImageRenderer` + 查看器（**临时副本**里把内嵌 `<w:drawing>` 换成占位符 →
textutil → HTML 里换回 `<img>`；图片落到临时 `assets/`，`baseURL` 指过去，点图
用系统预览打开）。**实现与设计稿的一处偏离**：所有图片都写临时文件（不只大图），
这样统一可点开；小图没有走 data URL。导出保护：源 docx 含图片时“导出 Word”
弹确认（HTML 导出会丢图）。桥 `POST /documents/docx/images | html |
replace-image`（`html` 是给 E2E 的查看管线出口）。PPTX：查看器每页最多 4 张
缩略图 + 总数（懒加载，40 张上限），点开大图预览，右键“替换图片…”复用
`PresentationImageReplacer`（共用 media 新增一份、只改本页 rel）。**已知边界**：
浮动图片（`wp:anchor`）能列出/替换但查看器不显示；替换只覆盖 `word/document.xml`
正文（页眉/页脚图片不在此列）；替换入口是缩略图右键菜单，没有常驻按钮。
定向 `docx-images` 13/13（两张图、HTML 含 2 个 `<img>`、异/同扩展名替换、
`document.xml` 与源文件字节不变、输出 `unzip -t`、越界拒绝）；`pptx-image-replace`
20/20 回归通过。

---

### ⑦-3 PPTX 幻灯片结构：新增 / 复制 / 重排 / 删除（P2）

**用户场景**：基于一份模板改一份新演示——复制一页、调顺序、删掉不要的页。

**现状依据（MISSING）**：只能追加单图页（`PPTXImageCore.swift:156-168` 往 `sldIdLst`
追加 + `PresentationImageInsert.swift`）与替换既有图（`PresentationImageReplacer.swift`）；Office 代码里
`reorder`、`deleteSlide`、`addSlide`、`removeSlide`、`moveSlide` 零命中，隐藏页
（`show="0"`）处处不认。**前置**：幻灯片编号现有两套（R22）——F10 先统一，否则
“重排第 3 页”本身就会认错页。

**设计契约**：纯逻辑 `PPTXSlideStructureCore`——`sldIdLst` 重排/删除、复制页
（slideN.xml + rels + media 引用 + Content-Type）、隐藏/显示；编号一律经 F10 的
`SlideRef`；IO 走同一套解包/重打包；输出新文件。
**验收**：harness（~12）+ E2E `pptx-slides`（~8）。**风险**：备注页/节引用要一并复制。

---

## 可选轨道

### ⑩ DPP（本版 1 项：两处正确性缺陷 + 工具链对账；无协议变更）

**现状（盘点）**：协议标识 `desire/1`（`PageProtocol/DesireProtocol.swift:18`）、适配包
`desire/adapter-1`、ops 契约 `ops/1`；事件日志/预算、签名与信任、逐动作放行、动作撤销、
Studio 均已交付，定向区 `dpp-*` 共 8 个。盘点查出的问题：

- **数组形式的 `undo` 让整个动作消失**：解码时只把 `run` 转成字符串
  （`DesireProtocol.swift:571-583`；`desire-protocol.js:49,61`），`undo` 是数组时
  `ProtocolAction` 解不开，动作被跳过；而网站 SDK 的校验器**接受**数组
  （`website/desire-sdk.js:141`）——站点作者按校验器写，装进 Desire 就少一个动作；
- **适配包的 `loginURL` 存不住**：字段在（`DPPAdapter.swift:36`），`CodingKeys` 与
  `encode` 里没有（`:93-112`），保存后丢失；它在运营页被读取（`PromotionView.swift:677`）；
- `revisedAt` 只声明不编解码（`DesireProtocol.swift:55`）；`pressKey` 的风险下限只认
  字典形式（`:316-318`）；
- **工具链漂移**：`tools/dpp-validate.py:24-25` 的已知步骤缺 `mcp`、档案缺 `ops`；
  `docs/dpp-schema.json` 里 `undo`/`compare`/`empty`/`ops` 全为 0 命中；
  SDK 源码 `packages/dpp-sdk/src/core.js` 没有撤销校验（0 命中），产物
  `website/desire-sdk.js` 有（5 处）——下次跑 `build.sh` 会把线上 SDK 的校验**倒退**；
- **文档与代码不符**（`docs/DPP-PROTOCOL.md`）：写着 `on` 被忽略（`:356-357`，实际已实现：
  `DPPEventCore.swift:31-36`）、步骤表缺 `mcp`、钉住语义、仅 https、`keyFingerprint`
  字段名、256KB 上限与 `runJS` 步骤并不存在、版本号 v1.1/v1.2 不一致；
  `docs/DPP-IMPLEMENTATION-STATUS.md` 把已交付项仍列为待办。

**本版处置**：
- 修两处正确性缺陷（两个解码器都接受字符串或数组的 `undo`，补 harness 用例；
  `loginURL`/`revisedAt` 进 `CodingKeys`）；
- `tools/dpp_consistency.py` 增三项检查：schema 覆盖 `DesireProtocol` 的全部字段、
  步骤/档案清单单一来源、两份 SDK 与源码一致；修 `dpp-validate.py` 与 schema；
- 文档对账：`DPP-PROTOCOL.md` 与 `DPP-IMPLEMENTATION-STATUS.md` 逐条改正
  （过期结论标注，不改写历史结论）。

**验收**：harness（数组/字符串 `undo` 均解码、`loginURL` 往返）；`bash tests/run-targeted.sh
dpp-consistency dpp-adapter v0911`；`tools/dpp-validate.py` 对内置适配包零误报。
**不改协议**：不新增字段语义、不升版本号。

**已落地 `59581b51`（2026-12-12）**：`undo` 在 Swift 解析器与 `desire-protocol.js`
两处都按 `run` 同规则字符串化（数组/对象形态不再丢整条动作，harness 覆盖两种来源）；
`pressKey` 风险下限识别字符串 `"Enter"`；`revisedAt` 编解码、适配包 `loginURL`
进 CodingKeys/encode/decode；新增 `DPPStepCatalog` 作为步骤/档案单一来源，
`tools/dpp-consistency.py` 增加三项闸门（schema 覆盖 `DesireProtocol` 全部存储字段、
schema 枚举 == Swift 清单且校验器从 schema 读、SDK 三份产物字节一致且含 undo/checkout
校验）；SDK 源码补上此前只在 website 构建产物里的 checkout/undo 校验并重跑
`build.sh`（dist / website / app 三份一致，下次构建不再倒退）；`dpp-validate.py`
支持适配包 `protocolBody`，内置 13 包零警告；schema 补 `undo/compare/empty/ops/
warnings/revisedAt/testAccounts`、步骤枚举含 `mcp`；DPP-PROTOCOL 的 `on` 已实现、
步骤表含 `mcp`、钉住语义改为“只接受更高版本”、删除不存在的 256KB/runJS 断言；
STATUS 文档把已交付项从待办里移出。定向 `dpp-consistency dpp-adapter v0911` 全绿。**补记**：v0911 回归暴露页面
归一化器（`desire-protocol.js`）对**已经是字符串**的 run/undo 又做了一次
`JSON.stringify`，Swift 侧解成带外层引号的字符串、动作丢失；已加 `typeof`
守卫（`59581b51` 后续提交 `659de938`）。v0911 用例同时改为自设完全访问并用
新标签打开夹具，不再依赖别的套件留下的档位/选中标签。

### ⑪ Website（发版日清单 + 线上补课）

- **线上落后 10 个版本**（v0.9.8 vs 0.9.18）：部署由用户手动执行（开放问题 3）。
- F6：`scripts/release.sh` 在同步版本号之后（`:117-141`）断言四处版本号、`llms.txt`
  与 sitemap 都等于目标版本——现在的 `sed` 在模式匹配不上时是静默的。
- `tools/check_faq_sync.py` 扩到英文页并接进 `tests/run.sh`；`website/README.md:121-134`
  的清单指向修正。

### ⑫ desire-tools（Rust，本版 1 个，P2）

- **三个纯格式提取器**：字幕（SRT / VTT / ASS → 带时间戳的文本）、Jupyter Notebook
  （`ipynb` → 单元格 Markdown + 代码 + 文本输出）、iCalendar / vCard（`ics` / `vcf` →
  事件与联系人字段）。`crates/ext/extract/src/lib.rs:81-101` 的分发表里这些扩展名
  全部零命中；不引入新依赖（`serde_json`、`chrono`、`encoding_rs` 已在 `Cargo.toml`）。
- 随交：单元测试、`sidecar-e2e` 夹具（+9 项）、Swift 侧 `document` 工具描述里的扩展名清单。
- 硬规矩：Rust 推送后扫 `gh run list`；clippy 只在 CI 跑。容量不足：整轨顺延并记录。

---

## 贯穿：可靠性与可发现性

### ⑧ 可靠性修复批（审计确认的真缺陷，不占配额）

| # | 修什么 | 证据 | 验收 |
|---|---|---|---|
| F1 | 密码改密捕获：按 `autocomplete` 标记选“新密码”框（否则取最后一个非空密码框）；兼容点击提交路径；变更检测不依赖钥匙串（元数据里存加本地 pepper 的摘要）；`PasswordEntry.changedAt`，改密后“过旧”警告清除 | `password-detect.js:69-86`；`WebView.swift:1951`；`PasswordHealth.swift:104` | E2E `password-capture`（~8） |
| F2 | `FocusLoan` 的通知观察者与采样定时器改用 `Task { @MainActor in }`（代码库已认定的安全形态）；其余约 15 处 `MainActor.assumeIsolated` 逐个判断：来自 Timer/通知回调的改掉，确在主线程的保留并注释 | `AutomationServer+Focus.swift:25-35`；安全形态见 `TabManager.swift:722-725`、`FeedFetcher.swift:36-42` | `focus-loan` 保持 17 项 |
| F3 | 7 处外部命令后的无超时 `waitUntilExit()` 换 `ProcessTimeout.run`（全仓共 38 处，本版只改文档/解包类，其余登记不顺手改） | `DocumentText.swift:28,51,108`；`SkillStore.swift:487,568`；`SpreadsheetReader.swift:116`；`PresentationReader.swift:131` | harness + `docx-edit` + `pptx-image` |
| F4 | ① 暂停下载时把 ETag/Last-Modified/长度带进检查点；② 关闭其他/左侧/右侧时保留固定标签；③ `SiteSettings.autoBilingual`/`muted` 改 Optional 解码 | `DownloadStore.swift:1468-1482`；`TabManager.swift:918-961`；`SiteSettings.swift:22,24` | `download-validator` + harness |
| F5 | 本地化闸门补盲：插值键按骨架匹配纳入检查；`Text/Button/Label` 里不在目录中的字面量报错；补齐缺 zh 的插值键；Safe Browsing 警告页/设置页与划词工具条的硬编码中文入目录 | `tests/check-localization-coverage.py`；`SafeBrowsingWarningView.swift`；`SelectionAIBar.swift` | **已落地 `5e5f803d`**：骨架匹配（含 `String(format:)` 的 `%d` 字面量）、Text/Button/Label 未入目录报错（符号/URL/单位过滤）、补 126 个插值键 + 48 个字面量、ja 65 条删除；闸门输出 6921 键 0 缺译 |
| F6 | 发版脚本版本同步断言（见 ⑪） | `scripts/release.sh` | **已落地 `f75f368f`**：pbxproj 2 处 + 产品页 zh/en + llms.txt + sitemap lastmod，不匹配即 die |
| F7 | 文档修正：VERSION-PLANNING 过期数字、README 规划稿链接、ROADMAP 标题与基线、OFFICE-SUPPORT 对账（PDF 能力、webp、Markdown、图片替换已过期） | 见审计 | **已落地 `46832dbc`**：6728/190/48；README 补 0.9.9–0.9.12；ROADMAP 0.1.x→0.9.x / 基线 v0.9.18；OFFICE-SUPPORT v0.9.19（PDF 解锁/表单创建/页操作/可搜索副本、DOCX/PPTX 图片、XLSX 结构及边界、webp 未接入、Markdown 转换/大纲） |

#### ⑧-2 Office 正确性修复（Office 审计后逐条读码复核，2026-12-12）

审计报告里准备立项的每一条都自己读过引用的行；标 **[待实测]** 的是读码成立、运行时表现还没复现。

| # | 缺陷 → 修什么 | 证据 | 验收 |
|---|---|---|---|
| F8 | **表格行号按位置算**：读器不读 `<row r>`，写回用“位置 + 1”当物理行号，行不存在就新建一行——省略了空行的表会把值写到错误的行，原行不变。修：`Sheet.rowNumbers`（物理行号；`r` 缺失时退回顺序号）贯通查看器/写回/图表取值；`applyCellChanges` 遇到没有 `r` 的 `<row>`/`<c>` 拒绝保存而不是悄悄丢掉 | `SpreadsheetReader.swift:354-356,440-443`；`SpreadsheetXLSXWriter.swift:224,326-331,346-352,374-375`；`SpreadsheetViewerView.swift:728,792` | **已落地**（harness 8 项：物理行号解析、写回落物理行、不新增行、缺 `r` 拒绝补丁/退回顺序号；查看器行标签/公式/定位与 agent 编辑同样走映射。端到端并入 ⑦-1 的 `xlsx-structure`） |
| F9 | **5,000 行静默截断**：`parseSheet` 默认上限 5,000，`readXLSX(maxRows:)` 再大也被挡住；分页注释写着“可逐页遍历全量”，xlsx→csv 丢行没有提示。修：上限随 `maxRows` 传入；`truncatedRows` 真正赋值并在工具结果/转换结果里说明 | `SpreadsheetReader.swift:16,66,275-276`；`DOMTools.swift:4859-4860,4878-4880`；`DocumentConvert.swift:293` | **已落地**（`rowCap` 随 `maxRows` 传入；`truncatedRows` 真正赋值，转换结果与工具输出都如实说明；harness 4 项） |
| F10 | **幻灯片两套编号**：查看器按放映顺序，编辑器/桥/Rust 按文件名——在 PowerPoint 里调过顺序的 deck，编辑器改的不是查看器显示的那一页。修：统一的 `SlideRef`（放映顺序 ⇄ 部件路径），文字编辑/图片替换/Rust 读取都按放映顺序解析 | `PresentationReader.swift:42-47`；`PptxTextPatcher.swift:45,122,208-215`；`PresentationImageReplacer.swift:66-68`；`crates/ext/extract/src/lib.rs:1119-1127` | `pptx-slide-order`（~6）：调过顺序的夹具 deck → 编辑第 2 页文字 → 查看器第 2 页变化 |
| F11 | **段落编辑的附带损伤**：含制表符/换行/脚注引用/超链接的段落被判为可编辑，替换后整段文字并进第一个 run，这些内容被挤到段尾、链接文字被清空。修：这四类段落标为只读并给出原因（run 级编辑排以后） | `DocxParagraphCore.swift:37-40,65-84` | **已落地**（制表符/换行/脚注/超链接/内嵌图片五类只读；harness 8 项；`docx-edit` 23/23 含"两段被跳过、原文不变"） |
| F12 | **段落编号两套起点**：段落编辑器显示 1 起的 `#N`，批注面板与桥用 0 起——照着 `#5` 填 5 会批到第 6 段。修：界面统一 1 起（桥保持 0 起以兼容，界面换算）。顺手两处：批注锚点插到 `w:pPr` 之后（现在插在段首、先于 `w:pPr`，不合 schema）；comments 关系判断改精确匹配（`relationships/comments` 也会匹配到 `commentsExtended`） | `DocxParagraphCore.swift:41`；`DocxParagraphEditorView.swift:107`；`DocxRevisionPanel.swift:179,214-217`；`DocxCommentCore.swift:74-82`；`DocxTextPatcher.swift:401` | **已落地**（界面 1 起、桥保持 0 起；锚点在 `</w:pPr>` 之后；comments 关系精确匹配；缺失 `word/_rels/` 时补目录。harness 5 + `docx-edit` 23/23 + `docx-comment` 20/20） |
| F13 | **可搜索副本取错文件**：用全局登记的最后打开的 PDF，不是当前视图的。修：模型自带 `fileURL`，导出用当前模型的 | `PDFViewerView.swift:146,797` | **已落地**（模型自带 `fileURL`；`/pdf/annotations` 暴露 `modelFile` 供诊断。UI 单入口，由 `pdf-form-create` 的 `modelFile` 断言与发版冒烟覆盖） |
| F14 | **批注列表里混着表单控件**，右键“删除批注”即删字段。修：`allAnnotations()` 排除 `Widget` | `PDFWorkbenchModel.swift:523-531`；`PDFViewerView.swift:829,856-858` | **已落地**（`pdf-form-create` 15/15：带两个表单控件的 PDF → 批注列表 count=0、表单区仍列出字段） |
| F15 | **PDF OCR 不设识别语言**：两条 PDF OCR 路径没设 `recognitionLanguages`（图片 OCR 设了中英）**[待实测：默认语言下的中文识别率]**。修：与 `ImageOCR` 同一份语言策略 | `SearchablePDFWriter.swift:121-132`；`PDFTextExtractor.swift:66-68`；`ImageOCR.swift:29` | **已落地**（`PDFOCRCore.recognitionLanguages` 统一三语；`pdf-ocr` 10/10，夹具加中文行后"中文识别标记"可提取） |
| F16 | **「导出 PDF」是一张长页**：`WKPDFConfiguration.rect` 直接取全文高度（单个 rect = 单页），查看器里的宽度还跟着窗口走 **[待实测：先复现页数]**。修：A4 分页导出，输出新文件 | `DocumentConvert.swift:256-263`；`DocumentViewerView.swift:241-246` | **已落地**（按 A4 逐页切片；打印通道在离屏 WKWebView 上会挂住，已弃。`pdf-export-pages` 5/5：220 节 Markdown → 多页、每页 A4、无超高长页） |
| F17 | **小硬化**：① 表格打印先把单元格转义（现在原样拼进 HTML）；② Markdown 预览丢弃 `javascript:`/`data:` 链接；③ Markdown 返回前拦未保存修改；④ PPTX 替换图片时该 media 被多页共用则新增 media、只改本页 rel；⑤ xlsx 插入图表时 `<drawing>` 排到 `tableParts`/`extLst` 之前 **[待实测：Excel 是否报修复]** | `SpreadsheetViewerView.swift:510-517`；`MarkdownHTMLCore.swift:169-172`；`MarkdownDocumentView.swift:41,159`；`PPTXImageReplaceCore.swift:39-44`；`SpreadsheetChartWriter.swift:145-148` | **已落地**（打印转义；`javascript:/data:/vbscript:` 链接替换为 `#`；返回未保存拦截；共用 media 新增而非覆盖；`<drawing>` 排在 `tableParts/extLst` 前。harness 5、`xlsx-chart-write` 13/13、`pptx-image*` 37/37） |

### ⑨ 可发现性

- 新工具/字段进 `toolDefs`、桥 `ep(...)`、`desire://capabilities`；新 UI 三语 + AX 标签；
- What's New ≥3 条（切回标签不再崩溃、文件附件、事件触发、页面撤销、音频处理、
  表格结构、HTTP 认证）；CHANGELOG 随条目提交；
- `tests/targeted.json` 登记新定向区，`check-targeted.py` 通过；
- agent-eval 新增 E77/E78，过 `check-eval-registry.py`。

### 性能预算

- 启动预算 ≤700ms 不变；①-1 去掉每轮骨架重建后，后台标签的 CPU 与进程启停应下降
  （用 `skeletonRebuilds` 与 `/diag/startup` 对比）；
- 附件摘录与高亮重锚都不在主线程；音频处理只在导出/试听时执行。

---

## 统一验证矩阵

| 层 | 入口 | 覆盖 |
|---|---|---|
| harness | `bash tests/run.sh` | 恢复策略、认证质询策略、附件核心、模型钉选解析、摘要路由、页面编辑账本、高亮锚点、触发器核心、音频 DSP、滤镜栈、表格结构、DOCX 图片、密码捕获、DPP 解码、本地化闸门、行号映射、幻灯片编号解析、段落可编辑判定、PDF 分页核心 |
| 定向 E2E | `bash tests/run-targeted.sh <area>` | tab-restore-safety、http-auth、agent-attachments、model-pin、page-undo-v3、page-highlights、task-triggers、video-audio-fx、image-filter-stack、xlsx-structure、xlsx-row-numbers、docx-images、pptx-images、pptx-slide-order、pptx-slides、password-capture、site-adblock、pdf-searchable、pdf-annotations、pdf-export-pages |
| agent-eval | `python3 tests/agent-eval.py` | 既有 190 + E77（附件）+ E78（模型钉选）；E22 扩展 |
| 190 | 本版改了标签恢复/下载/密码捕获等浏览器运行路径 → 跑一次 | 目标 191；环境失败单列 |
| Release 冒烟 | `python3 tests/release-smoke.py` | 新端点/字段 |
| Release clean | `xcodebuild -configuration Release clean build` | 零警告 |
| perf | `python3 tests/perf-probe.py` | 7/7 |
| 本地化 | `check-localization-coverage.py`（新规则） | 三语、无盲区 |
| What's New | `check-whatsnew.py --require 0.9.19` | ≥3 条 |
| 结构 | `check-routes.py` / `check-conventions.py` / `check-targeted.py` | 路由/约定/登记 |
| DPP（可选轨） | `tools/dpp_consistency.py`（三项新检查）+ `dpp-*` 定向区 | schema/SDK/文档一致 |
| Rust（可选） | `cargo fmt --check` + `clippy -D warnings` + crate 测试 | 全过；CI 绿 |
| 网站 | `tools/check_faq_sync.py`（含英文页）+ `release.sh` 断言 | 版本一致 |

**Debug 与 Release 的结论分开写**：E2E/桥探针/190 跑的是 Debug，只证明应用行为；
Release 的零警告与性能另跑一次。

---

## 批次与依赖

1. **批 A（P0）**：`TabRestorePolicy` + spike → 恢复与重建改造 → 非创建访问器 →
   诊断字段 → 桥 → `tab-restore-safety`。
2. **批 B（浏览器）**：HTTP 认证；（P2）广告豁免、扩展兼容。
3. **批 C（可靠性修复批 F1–F4 + Office 正确性 F8–F17）**：与 A 并行，每件独立提交；
   其中 F8（行号映射）先于批 G 的 ⑦-1，F10（幻灯片编号）先于 ⑦-3。
4. **批 D（Agent）**：附件 → 模型钉选 → 摘要路由；E77/E78。
5. **批 E（融合 / 替人干活）**：页面撤销 v3 → 事件触发器 →（P2）高亮补全。
6. **批 F（编辑器）**：音频处理链 → 滤镜栈。
7. **批 G（办公）**：XLSX 结构 → DOCX 图片 →（P2）PPTX 幻灯片。
8. **批 H（贯穿与轨道）**：本地化闸门与补译 → 发版脚本断言 → 文档修正 → DPP 修复与
   对账 →（P2）Rust 提取器 → 线上站点部署（用户）。
9. **发版**：main 合并 → `release.sh 0.9.19` → 云端双架构 → tag/资产核对 → 文档回填。

每批独立提交、独立构建；开发期只跑与改动面相关的定向检查 + harness。

---

## 发版闸门（按 v0.9.18 口径）

- `bash tests/run.sh` 全过（当前 6569 项，按新增回填）；
- `bash tests/run-targeted.sh full`（改了浏览器/Agent 运行路径 → 跑一次；环境失败单列）；
- `python3 tests/agent-eval.py`（190 + 新增）；
- `python3 tests/release-smoke.py`（当前 48/48）；
- Release clean 零警告（`CODE_SIGNING_ALLOWED=NO` + 自签合并 entitlements）；
- `python3 tests/perf-probe.py` 7/7；
- 本地化（新规则）/ What's New / 结构检查；
- 可选轨：DPP 一致性检查、Website 清单与线上版本核对、Rust fmt/clippy/test + CI；
- 发版后回填 `docs/ROADMAP.md` + 本稿状态段 + tag/资产/SHA。

---

## 附：版本验收记录（发版后回填，2026-12-12）

- 分支/提交：`feat/v0.9.19` → main 发版提交 **`4cec7b56`**
- 发版提交/构建号：`4cec7b56` / **660**
- 云端 run：`48966366602`——Rust 门禁 → arm64（51m）→ x86_64（69m）→ tag/publish，全绿，总 72m
- tag/资产/SHA-256：tag `v0.9.19` → `4cec7b56`；arm64 66,450,522B、x86_64 69,374,325B、差量 arm64 8,218,102B / x86_64 9,308,177B、`SHASUMS256.txt`、`rollout.json`（100%）；四项 SHA256 `shasum -c` 全 OK、两个 zip `unzip -t` 无错
- harness：**6754/0**（发版前）
- agent-eval/定向 E2E：agent-eval **188/190**——E18 两条断言只认英文回执（`article(s)`、夹具 `Unsubscribed`），实例跟随系统 zh-Hans；轨迹确认订阅→读到 2 篇→退订后 0 条行为正确，测试侧语言依赖修在 v0.9.20 H0。定向 E2E：tab-restore-safety 12/12、http-auth 9、video-audio-fx 16/16、image-filter-stack 25/25、xlsx-structure 17/17、docx-images 13/13、site-adblock 8/8、page-highlights 16/16、extension-commands 15/15、pptx-image-replace 20/20、agent-attachments 10/10、dpp-consistency/v0911 全绿
- 190/冒烟/perf：190 **191/191**（调度后补跑，后台实例，约 4 分钟）；发布包冒烟 **48/48**（对实际发布的 arm64 包，离线下载后封闭实例跑）；perf-probe **未跑**（需前台约一分钟，待用户在场时补或记 `not_run`）
- clean build：云端双架构 Release 零警告（xcode-27 / Xcode 27.1）
- spike 结论：V1 `go(to:)` 回退项胜出（30/30、0 崩溃）；活视图回灌 `interactionState` 30 轮 10 次被杀，永久禁用
- 未跑项与原因：perf-probe（需前台）；Release 冒烟与 190 是**调度后**补跑（v0.9.20 H7 改成调度前回执）
- 裁剪项与原因：⑦-3 PPTX 幻灯片结构（顺延 v0.9.20 ⑦-1）；⑫ Rust 提取器（顺延 v0.9.20 ⑫）；当前用户批准
- 验收欠账：agent-eval E77/E78/E22 扩展、定向区 `model-pin` 未交付（v0.9.20 H0）
