# v0.9.6 规划稿（2026-12-09）—— 把“改”做到底：公式、表单、监视与合成

> **状态**：已发版（2026-12-09）——tag `v0.9.6` → `b0119131`，构建 **647**，云端
> run [48225093495](https://github.com/browser-rs/Desire/actions/runs/48225093495)
> 四作业全绿（Rust 门 + arm64/x86_64 零警告构建 + 发布）；四个资产 SHA-256 全部核对通过。
> 分支 `feat/v0.9.6`（从 `main` `0675a573` 切出）。
> **实施进度**：⑦-1 `ab44fc51`、⑦-2 `4c2b2090`、⑫ `94b86382`、③-1 `415437cd`、
> ②-1 `b2e75ea9`、④-1 `981f9a1e`、⑩ `6ad44461`、⑤-1 `cfaa8404`、⑥-1 `6a1a975f`、
> ①-1 `f19080fe`；R1/R2 + What's New + 本地化 `ebcbf096`。
> **实施记录（2026-12-09）**：8 个主题项 + 可选轨 ⑩/⑫ 全部落地；harness
> **5647/0**；定向 E2E：sidecar 41/41、form-fill 58/58、cost-budget 25/25、
> pagewatch-action 16/16、dpp-forms 9/9、reader-target 7/7、preview-quit 6/6、
> videopro 202/202、imagepro 40/40、pdf-form 20/20。Rust 门
> fmt/clippy/test 全绿；Release clean 构建零警告；本地化覆盖/格式与
> What's New `--require 0.9.6` 闸通过。**发版日**：190 全量 **191/191**（234s）；
> 网站中英文案与版本号同步；真实差量 v0.9.5→v0.9.6 arm64 **6.72MB** /
> x86_64 **7.51MB**（全量 62.78 / 65.40MB）。
> **基线**：v0.9.5 已发版——tag `v0.9.5` → `2057309f`，构建 **646**，云端 run
> [48182401174](https://github.com/browser-rs/Desire/actions/runs/48182401174)
> 四作业全绿；190 最终 191/191。tag 由云端全绿后创建。
> **版本号**：0.9 段继续 → **0.9.6**（0.9.5 已发，patch 顺延）。
> **主题分布**：①1 ②1 ③1 ④1 ⑤1 ⑥1 ⑦2 = **8 项**；可选轨 ⑩ DPP Studio
> forms 构建器（M）、⑫ DOCX 脚注/超链接（S/M）、⑪ Website 发版日清单。
> **核实先于规划**：2026-12-09 四路只读审计 + 逐条 grep/file:line 复核。
> **已剔除**（看起来缺、实际已存在）：
> - 启动行为/崩溃提示：`Settings.swift:137-142`、`SessionRestore.swift:124-192`；
>   阻塞式崩溃 NSAlert 是 2026 年刻意移除的（`CHANGELOG.md:1448` 附近）。
> - 下载并发/限速/行内预览/拖到 Finder：`DownloadStore.swift:579-620`、
>   `DownloadPreviewSheet.swift`、`DownloadPanel.swift:1175-1183`。
> - 标签搜索/工作区：`TabOverviewView.swift:36-40`、`WorkspaceStore.swift`；
>   跨窗口标签搜索已在 Search Everywhere（`PanelsRouter.swift:52-64`）。
> - 记忆 UI/上下文诊断/审批历史/技能画廊：`AgentMemoryView.swift`、
>   `AgentContextChip.swift`、`AgentCapabilitiesView.swift:283-420`。
> - crew 账本与 Resume、批量媒体 retryFailed、PageWatch AI 分析：均已在。
> - 书签死链校验、阅读列表离线缓存、白板全格式导出：均已在。
> **不做**：生成式图像/视频模型、passkey（Apple 账号未续费）、PDF 签名/证书/
> 表单 flatten、PPTX 图表/主题/SmartArt 编辑、多机位/调音台、全景/HDR、CMYK/
> 浮点、钢笔/智能对象/PSD 写出、新增同步域（服务端白名单）、xlsx 本地公式
> 求值引擎。

## 0. 主题地图与范围守卫

| 主题 | 本版条目 | 优先级 | 规模 | 旗舰 | 可裁剪 |
|---|---|---|---|---|---|
| ① 浏览器基础 | 1. Reader 翻译遵守目标语言 | P1 | S | — | 1 |
| ② Agent 基础 | 1. 成本预算真正生效 + 可选硬停 | P1 | M | — | — |
| ③ 融合 | 1. 多步表单值携带（不自动提交） | P1 | M | — | — |
| ④ 替人干活 | 1. 页面监视 → Agent 动作 | P1 | M | ★ | — |
| ⑤ VideoPro | 1. 转场时长 + 音频交叉淡化 | P1 | M | — | 2 |
| ⑥ ImagePro | 1. 图层剪贴蒙版 | P1 | M | — | 2 |
| ⑦ 办公 | 1. xlsx 公式可见/可编辑；2. PDF 勾选/单选/下拉 | P0 / P1 | M / S-M | ★ | 2 |
| ⑧ 可靠性 | release.sh 本地 Rust 门禁 + 预览窗退出回归 | P1 | S | — | — |

**必做**：⑦-1、⑦-2、③-1、④-1、②-1、⑤-1、⑥-1。
**可裁剪（容量不足按序砍）**：①-1 → ⑩ DPP Studio → ⑫ DOCX →
⑦-2 → ⑥-1（后两项若砍，在发版记录里写明并留到 0.9.7；③/④/⑦-1 不砍）。
**不做**：见上；另有 **PDF 表单 flatten/签名、PPTX 表格编辑（本版只读不做）、
xlsx 公式求值** 不在本版。

### 已拍板（2026-12-09 用户）

1. **⑦ 办公双线**：**xlsx 公式可见/可编辑 + PDF 勾选/单选/下拉**（不做本地公式
   求值，不做 PDF 签名/flatten）。
2. **③/⑩**：**多步表单值携带 + DPP Studio forms 构建器**；同时修
   `pageExtract` 读不到输入框实时值的前置 bug。
3. **④**：**页面监视 → Agent 动作**（提示词/作业模板/工作流；带基线、去抖、
   冷却、每日上限；不绕过审批）。
4. **⑤/⑥**：**转场时长 + 自动音频交叉淡化**；**ImagePro 图层剪贴蒙版**。

### 实现默认（不另开问题，按此执行）

- xlsx 公式：写 `<f>` 不写假缓存值；`fullCalcOnLoad` 交给 Excel 重算；共享/
  数组公式拒绝编辑并说明原因。
- PDF 单选：同 `fieldName` 的 widget 视为一组，选中一个时其余置 off；签名/
  按钮只读。
- 页面监视动作：首检只建基线；同一内容变化只触发一次；每 watch 冷却 ≥5 分钟、
  每日上限 10 次；静音时段/成本预算优先拦截。
- 剪贴蒙版：首版只支持“一层”，基底必须是同组的可见像素层；调整层不可作基底。

## 一、浏览器基础能力

### 1. Reader 翻译遵守全局目标语言（P1 · S）

**用户场景**：用户在设置里把翻译目标设为英文/日文，网页翻译、划词翻译、Agent
文本翻译都遵守；打开 Reader 点“翻译”却仍按系统语言翻。阅读长文时这是最常用的
入口，却与设置页自相矛盾。

**现状依据**：`ReaderTranslationModel.targetSpec` 直接取
`Locale.preferredLanguages.first`（`Features/Reader/ReaderTranslationModel.swift:140-147`）；
`TranslationLanguageCore.target` 早已支持 `fixed:`（`TranslationLanguageCore.swift:17-36`）；
网页与 Agent 文本都传入固定目标（`SystemPageTranslationService.swift:175`、
`SystemTextTranslationService.swift:159`）；`TranslationTargetPreference.swift:3-5`
写明“Reader/电子书有各自的按书目标选择”，但 Reader 工具栏只有
Translate/Show/Hide/Clear（`ReaderView.swift:204-226`），没有目标选择器。电子书
已有 `@AppStorage("ebook.translation.target")` 与 picker（`EbookReaderView.swift:48,288-303`）。

**设计契约**
- Reader 工具栏加目标语言菜单：Follow system / 简体中文 / 繁體中文 / English /
  日本語；持久化 `reader.translation.target`（空 = 跟随系统）。
- `targetSpec(source:fixed:)` 传入选择；`TranslationLanguageCore.target` 负责
  “源语言 == 目标语言则翻英文”的既有规则。
- 缓存键已含目标语言（`ReaderTranslationCore`）；切换目标即重新翻译，不复用旧
  语言缓存；工具栏显示当前目标。
- 桥 `POST /reader/translate {target?}`（可选）供 E2E 定向驱动；不新增模型工具。

**实现拆解**：纯逻辑（目标解析/非法码回退）→ ReaderTranslationModel 参数化 →
工具栏菜单 → harness/定向 E2E。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | fixed 覆盖系统偏好；源==目标翻英文；非法码回退系统；cacheKey 随目标变化 |
| 定向 E2E | mock 翻译 + fixture 文章：设 ja 后工具栏显示日本語、译文/缓存键为 ja；改 zh-Hans 后重新翻译；不弹语言包下载 |
| 回归 | 网页/划词/电子书翻译目标不受影响；Reader 原文/隐藏/清除不变 |

**风险与回退**：系统语言包仍需用户点下载；单页缓存只存一种语言，切换目标会覆盖，
可接受但要在文案里说明。失败时回退系统语言并提示。

**依赖**：无。

## 二、Agent 基础能力

### 1. 成本预算真正生效 + 可选硬停（P1 · M）

**用户场景**：用户设了“每天 $5”的预算。正常聊天和无人值守的定时任务持续花钱，
却从来没有 80%/100% 提醒，也没有任何东西阻止继续花。预算形同虚设。

**现状依据**：`CostBudgetMonitor` 的注释写明“回合收尾时对账——≥80% 提醒一次、
≥100% 例行通知一次”（`Features/Agent/CostBudgetMonitor.swift:1-10,51-83`），但
全仓唯一调用点是 `AgentSessionStore.discardInterruptedTurn()`（`:1573-1583`）；
正常回合收尾（`:2620-2700`）不调用。设置页也只承诺“提醒”（
`AgentSettingsSection.swift:2623-2626`）。token 预算则在步骤边界硬停
（`AgentSessionStore.swift:3537-3552`、`AgentBudget.swift`）。

**设计契约**
- 纯逻辑 `CostBudgetCore`（Foundation-only）：输入当日/当月花费、限额、模型是否
  定价、当前时间；输出 `ok/warn80/reached`、原因与可展示数字；月末/日界按本地
  时区；未定价模型**不硬停**，只提示“部分模型未定价”。
- 正常回合结束统一调用对账；通知去重（每预算周期一次）。
- 可选 `costBudget.enforce` 开关：命中 100% 后，下一回合在步骤边界拒绝，卡片给出
  “调大预算 / 仅本次继续 / 关闭硬停”；无人值守任务同样生效。
- 发布 `costBudget` 快照（今日/本月已用、限额、是否硬停），面板状态行/统计页
  可读；桥 `GET /agent/cost-budget`、`POST /agent/cost-budget/override`。
- 与 token 预算分开命名/展示，不混为一个数。

**实现拆解**：CostBudgetCore（harness）→ 回合收尾接入/通知去重 → 硬停闸门与
override → UI/桥 → E2E。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 80/100% 阈值、日/月边界、未定价策略、override 仅一次、关闭后不拦 |
| 定向 E2E | 假端点+假单价把成本推过 80% → 恰好一条警告；开硬停后下一回合被拒且可见；override/调大预算恢复；重复回合不重复提醒 |
| 回归 | token 预算仍按步硬停；定时/crew 回合走同一闸门；统计页金额口径不变 |

**风险与回退**：`UsageStats.derive` 扫描全部会话（已有 60s 节流），回合尾调用需
复用缓存；未定价模型不能静默拦；通知去重键按“日/月+阈值”。硬停默认关，用户显式
打开才拦。

**依赖**：无；与 ④ 页面监视动作共用预算拦截。

## 三、浏览器 + Agent 融合能力

### 1. 多步表单值携带（P1 · M）

**用户场景**：注册/申请/结账表单分几页。用户在第一步审查并应用，点“下一步”后，
第二步的预览是空的，所有值要重新给一遍。

**现状依据**：草稿绑定单一 tab + 单页 URL（`FormFillPreviewStore.begin`
`:28-45`；`FormFillPreviewCore.Draft.pageURL` `:107-111`）；apply/undo 在 URL
变化后拒绝（`FormFillPreviewStore.swift:72-75,150-153`）；0.9.5 规划明确
“多步表单首版只处理当前页；绝不自动提交”（`docs/ROADMAP-0.9.5-PLAN.md:205`）。

**设计契约**
- 新增 tab 作用域 `FormFillMemory`：只记住**用户实际应用过**的值，按
  “归一化 name/label + kind”索引；`begin` 时把记忆与工具建议合并，工具建议优先；
  携带行在审查窗标记 “from previous step”。
- 敏感行（password/payment/OTP）**永不入记忆**；上限 100 条、30 分钟 TTL、标签页
  关闭即清；新标签页不继承。
- 不自动点 Next/提交；仍由用户或 Agent 导航后再次 preview。SPA 无 URL 变化时以
  “用户点击/新 preview”为步骤边界，不做页面观察猜测。
- 纯逻辑 `FormFillMemoryCore`：归一化、合并优先级、敏感排除、容量/TTL（注入时钟）。

**实现拆解**：MemoryCore（harness）→ Store 接入 begin/apply → 审查窗标记 →
两页 fixture E2E。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 键归一化、建议覆盖记忆、敏感不入库、容量/TTL、跨 kind 不串 |
| 定向 E2E | 两页 fixture：page1 应用 → 点 Next → page2 预览带值且标记；密码不携带；新标签页无记忆；undo 仍只撤当前页 |
| 回归 | v0.9.5 表单预览/指纹/敏感字段/导航拒绝不变 |

**风险与回退**：别把它做成跨站凭据存储；只存本次标签页会话、只存非敏感值。
若页面字段名不稳定，按 label 回退，仍匹配不到就不携带（宁可少带）。

**依赖**：复用 0.9.5 的 `FormFillPreviewStore/Core/form-fill-edit.js`。

## 四、浏览器替人干活的能力

### 1. 页面监视 → Agent 动作（P1 · M · 旗舰）

**用户场景**：“这个价格降了/这个号放出来时，帮我跑那个作业/工作流/提示词，并
告诉我。”现在 watch 只发通知或固定三句 AI 摘要；用户还得手动去跑。

**现状依据**：`PageWatch` 有 `aiAnalysis/lastAnalysis/conversationID`，没有动作
字段（`Features/PageWatch/PageWatch.swift:7-33`）；`add()` 不接受动作
（`PageWatchStore.swift:52-80`）；变化处理只通知/写会话备注，明确“只写摘要，
不自动起回合”（`:448-462`）；AI 分析固定提示词（`:378-416`）；0.9.5 规划明确
“页面监视 → Agent 动作留 0.9.6”（`docs/ROADMAP-0.9.5-PLAN.md:73`）。

**设计契约**
- `PageWatchAction`（Optional，旧文件缺键=nil）：`kind = prompt|jobTemplate|workflow`，
  `value`（提示词/模板名/工作流名），`mode = suggest|run`（默认 suggest）。
- 触发规则（纯逻辑 `PageWatchActionCore`）：首检只建基线；只在 changed/阈值跨线
  时；同一内容哈希只触发一次；每 watch 冷却 ≥5 分钟、每日上限 10 次；静音时段/
  成本预算优先拦截；动作自身导航不回流触发。
- 投递：
  - prompt：`AgentSessionStore.deliverScheduled` 到绑定会话/当前投递目标，标记
    自动化来源；副作用仍走审批；
  - jobTemplate：走 `JobTemplateStore` + 后台命令（无模型、off-screen）；
  - workflow：走既有 off-screen workflow runner。
- UI：监视行新增动作类型/值/模式；`addPageWatch` 工具与 `/watches/add` 同步参数；
  决策/动作结果写入 watch history 与 Jobs 台账（有 job 时）。

**实现拆解**：ActionCore（harness）→ PageWatch 编解码/迁移 → 触发与投递 →
设置 UI/工具/桥 → E2E。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 基线不触发、changed 触发一次、冷却/日限、静音/预算拦截、动作解码兼容 |
| 定向 E2E | fixture 页面变化 + jobTemplate → `/jobs` 新作业且无 live Agent 会话；prompt → 假端点恰好一回合、摘要含变化；无变化/禁用不触发；冷却内第二次不触发 |
| 回归 | 既有通知/AI 分析/history/数值阈值行为不变；不自动提交表单 |

**风险与回退**：自治回合有 token 成本，默认 `suggest`（先出建议/审批卡），用户
可切 `run`；每日上限与预算双闸；模板/工作流失败只记 history，不重试风暴。

**依赖**：② 成本预算闸门；④ 既有 JobTemplate/Workflow 运行器。

## 五、VideoPro

### 1. 转场时长 + 自动音频交叉淡化（P1 · M）

**用户场景**：两段素材用交叉溶解，永远 0.8 秒；快剪没法更短、慢歌没法更长。
如果两段都带声音，交叠区两条音轨全额叠加，人声/音乐明显“double”一下。

**现状依据**：`VideoEditorStore.toggleCrossDissolve` 写死
`overlap: existing > 0 ? 0 : 0.8`（`Features/VideoPro/VideoEditorStore.swift:517-527`）；
UI 只有创建/移除与类型，没有时长（`MultiTrackEditorView.swift:846-885`）；
底层命令/工程已支持任意 overlap（`VideoProCommands.swift:219-247`、
`TimelineCore.setCrossDissolve`）；音频 ramp 只看片段自身 envelope/fade/ducking
（`TimelineCore.swift:395-462`），没有邻居/转场输入；交叠只是视频片段重叠
（`TimelineCore.swift:1325-1356`）。

**设计契约**
- Store 新增 `setTransitionDuration(after:duration:)`：0.1s…min(2s, 两段各自一半)，
  保留 `incomingTransition` 类型，一次 commit/undo。
- 转场检查器（选中片段且有后继）：类型、时长滑杆、移除；显示“影响右侧片段起点”。
- `buildComposition` 按同轨相邻片段推导交叠区，为出/入片段添加音频 ramp：
  出 1→0、入 0→1；仅当该片段**没有**用户 envelope 且没有显式 fadeIn/fadeOut 时
  自动加；有用户自动化则不动并提示。ramp 合并，禁止重叠区间。
- 预览与导出共用 `buildComposition`，一次修复两端。

**实现拆解**：时长校验/ramp 生成（harness）→ Store/命令 → 检查器 UI →
ffmpeg 导出抽帧/音量 E2E。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 时长钳制/拒绝、出 1→0/入 0→1、ramp 不重叠、用户 fade 优先 |
| 定向 E2E | 两段带音频 fixture：导出交叠区 volumedetect 无 +3dB 抬升、无掉音；0.1s/1.5s 抽帧证明时长变化；undo 回 0.8s |
| 回归 | 现有转场像素测试、ducking/LUFS、无音频片段行为不变 |

**风险与回退**：重叠 `AVMutableAudioMix` ramp 会抛异常并曾把主 actor 钉死——
必须 clamp/merge（`AGENTS.md` 相关条目）；改时长会移动右片段，与后续片段冲突时
用既有校验拒绝并提示。

**依赖**：无。

## 六、ImagePro

### 1. 图层剪贴蒙版（P1 · M）

**用户场景**：把纹理/渐变/照片放到形状上方并裁进形状；之后移动/修改形状，内容
应该跟着变。现在只能手画图层蒙版或“选区转蒙版”，底层一改就脱节。

**现状依据**：`ImageEditorLayer` 有 visible/opacity/blend/offset/scale/rotation/
skew/lock/style/textSpec/adjust/filter/proFilter/mask/group/adjustment/shapeSpec/
fillOpacity，没有剪贴链接（`Features/ImagePro/ImageEditorTool.swift:212-255`）；
合成按整画布绘制每层，只应用每层蒙版（`ImageEditorRaster.composite`
`:112-223`）；layer 命令没有 clip（`ImageEditorCommands.swift:1744-1830`）；
图层面板无入口（`ImageEditorLayersPanel.swift:21-60`）。

**设计契约**
- `ImageEditorLayer.clipsToLayerBelow: Bool?`（Optional，旧工程缺键=false）。
- 首版只支持一层：基底 = 同组中下一个可见**像素**层（调整层/文字层不可作基底）；
  基底自身照常显示；被剪贴层用基底的 alpha 作为蒙版，再应用自己的蒙版/样式/
  变换。
- 合成缓存键包含基底 id/版本；显示降采样路径同样处理。
- UI：图层右键 “Create/Release Clipping Mask”，缩进+链接图标；命令
  `layer op=clip|unclip`；一次 undo。
- 基底删除/移动出组/合并/拼合时自动解除链接；`.desimage` 持久化。

**实现拆解**：字段/校验/缓存键（harness + 文档模型）→ composite → 命令 →
图层面板 → E2E。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 编解码兼容、基底必须在下/同组/非调整层、无环、删除基底清链接 |
| 定向 E2E | 椭圆基底 + 纹理层 → clip → 导出 PNG：椭圆外透明、内为纹理；unclip 恢复全幅；undo；删除/重排基底解除 |
| 回归 | 图层蒙版、调整图层、混合模式、显示/全分辨率合成一致 |

**风险与回退**：基底带变换/蒙版/样式时边界复杂；首版按“合成后的基底 alpha”
处理并写清边界。PSD 导入的剪贴信息不解析。缓存键漏基底会导致旧图残留——harness
之外加显示路径回归。

**依赖**：无。

## 七、办公能力

### 1. xlsx 公式可见/可编辑（P0 · M · 旗舰）

**用户场景**：用户打开工作簿只看到公式的缓存值；改了公式格或输入 `=SUM(...)`，
保存后变成文本/丢公式，Excel 再打开已经坏了。财务/报表用户无法在 Desire 里改公式。

**现状依据**：`SpreadsheetReader` 只解析 `<v>`/inline string，没有 `<f>`
（`Features/Agent/SpreadsheetReader.swift:301-360`；文件头 `:36-38` 说明只读缓存
结果）；`SpreadsheetXLSXWriter` 文件头写明“只写值不写公式”（`:3-6`），
`numericValue` 不认前导 `=`（`:53-65`），编辑单元格重建 `<v>`/inlineStr 并丢掉
原 `<f>`（`:331-347`）；查看器提示“编辑会替换公式”（`SpreadsheetViewerView.swift:384,541-560`）；
0.9.5 明确“公式编辑留后续”（`docs/ROADMAP-0.9.5-PLAN.md:70,388`）。

**设计契约**
- Reader：`Sheet` 增加 `formulas: [CellRef: String]`（或与 rows 并行的矩阵），从
  `<f>` 读取；共享公式 `t="shared"` / 数组公式 `t="array"` 记录类型但不解析。
- 查看器：“Show formulas” 切换；公式格显示 `fx` 徽标；公式模式下编辑公式文本，
  值模式仍按字面量编辑。保存时以 `=` 开头的输入写公式。
- Writer：`patchSheetXML` 对公式变更输出
  `<c r="B3" s="…"><f>SUM(B2:B10)</f></c>`；有已知缓存值时可带 `<v>`，否则不写
  假值，靠 `fullCalcOnLoad`；保留样式属性，清掉 `t`；共享/数组公式编辑**拒绝**
  并给出具体原因；公式文本 XML 转义。
- `editDocument`：`formula: true` 或前导 `=` 写公式；默认行为不变（字面量）。
- 不新增本地公式求值；不承诺打开前金额更新。

**实现拆解**：公式解析/检测/转义（harness）→ Reader 模型 → Writer patch →
查看器公式模式 → editDocument → E2E。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | `<f>` 读取、前导 `=` 识别、XML 转义、共享/数组拒绝、无缓存值不造数 |
| 定向 E2E | 现有 xlsx fixture 改 B3 为 `=SUM(B2:B2)`：包内 `<f>` 正确、未编辑公式逐字节不变、`fullCalcOnLoad`、`.bak`、重开读回公式；共享/数组拒绝；普通值仍按字面量 |
| 回归 | 大表按格补丁/多表编辑/公式保留、CSV/TSV 行为不变 |

**风险与回退**：共享/数组/数据表公式复杂——首版拒绝编辑只读展示；`calcChain.xml`
可能过期，交给 Excel 重建；公式字符串必须转义。任何解析失败不写半份，保留 `.bak`。

**依赖**：v0.9.5 的按格补丁与 `fullCalcOnLoad`。

### 2. PDF 表单控件：勾选/单选/下拉（P1 · S-M）

**用户场景**：填 PDF 申请表/合同，勾选框、单选组、下拉选项都点不了，只能填
文本域——表单实际上填不完。

**现状依据**：`FormFieldRef` 只有 `isText`，`formFields()` 只把 `.text` 标为可编辑
（`Features/Browsing/PDFWorkbenchModel.swift:153-177`）；`setFormValue` 只写
`widgetStringValue`（`:191-194`）；查看器对非文本字段只显示静态 `Text`
（`PDFViewerView.swift:525-548`）；Office 矩阵写明“勾选/单选/签名只读”
（`docs/OFFICE-SUPPORT.md:8`）。PDFKit 暴露 `widgetControlType`、
`buttonWidgetState`、`choices/values`。

**设计契约**
- `FormFieldRef.kind: text|checkbox|radio|choice|signature|button`；signature/
  push button 只读。
- checkbox：切换 `buttonWidgetState` off/on；radio：同 `fieldName` 同页/同文档
  视为一组，选中一个时其余置 off；choice：Picker 写选中值（`choices`/`values`）。
- 保存仍走现有 Save-as（`PDFWorkbenchModel.swift:491-500`）；“Edited”徽标保留；
  不做 flatten/签名。
- 纯逻辑 `PDFFormFieldCore.classify`（类型/只读/单选组）进 harness。

**实现拆解**：分类纯逻辑 → 模型读写 → 表单面板控件 → PDF fixture E2E。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 文本/勾选/单选/下拉/签名分类、签名只读、单选组归并 |
| 定向 E2E | 生成 AcroForm fixture：勾选、单选、下拉后 Save-as，重开读回值；签名只读；文本域不回归 |
| 回归 | PDF 批注/大纲/搜索/阅读进度不变；保存仍是另存 |

**风险与回退**：PDFKit 对 radio 组/choice 持久化因生成器而异——fixture 覆盖
两种生产者；写入失败不置脏并提示。无表单 PDF 不显示表单区。

**依赖**：无。

## 可选轨道

### ⑩ DPP：Studio forms 构建器（M）

v0.9.5 明确把“Studio 结构化 forms 构建器”留给 0.9.6
（`docs/ROADMAP-0.9.5-PLAN.md:410-413`）。现状 Studio 仍是整个协议体的
`TextEditor`（`DPPStudioSheet.swift:93`），只有 Format/Validate/Test。

**前置 bug（必须同项修）**：`pageExtract` 对字段取 `textContent` 或
`getAttribute(attr)`（`BrowserToolProvider+DOMTools.swift:1804-1805`），而 forms
示例用 `input[type=email]`（`docs/DPP-PROTOCOL.md:481-488`）——输入框只能取到空
文本/初始 value 属性，读不到实时 `.value/.checked/selected`。`FieldSpec` 只文档化
`@attr`，schema 也只有 selector/attr/type。**加 `prop: value|checked|selected`
（form 控件默认用实时值）**，同步 spec/schema/Studio 试抽取。

**构建器契约**
- “Capture this page’s form”：页面世界采集可见表单字段（复用
  `form-fill-edit.js`/`getFormFields`），表格列：include、name、label、生成 selector、
  type hint、sensitive/disabled。
- 生成 `profile:"forms"` + `views.formFields = {item:"form", fields:{...}}`；
  selector 优先 `#id`，否则 `:scope > …:nth-child(n)`；password/payment/OTP/
  hidden/file 默认排除并显示原因；`pickElement` 可逐字段改 selector。
- JSON 编辑器仍是真相源，每次编辑重新生成；保存默认 disabled，走既有
  `DPPOpsContract` 校验。

**验收**：harness `DPPFormsCaptureCore`（capture→protocol 往返、敏感排除、selector
去重）；E2E fixture 表单 → capture → 草稿 disabled → 回访 `/protocol/inspect` →
`pageExtract` 返回实时值 → 面板快照。风险：动态表单 selector 漂移、多表单、SPA
重渲染；不把敏感字段写进可分享适配器。

### ⑪ Website：发版日清单

0.9.6 发版日按 `website/README.md` 更新亮点/FAQ/sitemap/llms/下载与 SHASUMS；
`release.sh` 自动同步中英页/llms/sitemap 版本号。无代码项。生产站当前仍停在
0.9.3（2026-12-09 实测），发版前提醒用户同步托管源。

### ⑫ desire-tools：DOCX 脚注/尾注 + 超链接（S/M）

现状 `docx()` 只读 `word/document.xml` 与 `word/comments.xml`
（`crates/ext/extract/src/lib.rs:592-605`），`docx_body` 无
`w:footnote/w:endnote/w:hyperlink` 处理；grep 零命中。Swift 对 docx 只用 Rust
路径（`BrowserToolProvider+DOMTools.swift:3584-3588`），textutil 回退不会补。

**契约**：解析 `word/footnotes.xml`/`word/endnotes.xml`（跳过 separator/
continuation），按稳定编号追加“## Footnotes/## Endnotes”；用
`word/_rels/document.xml.rels` + `w:hyperlink r:id` 输出 `[text](url)`（仅外链，
`#anchor` 保留文字）；脚注/链接各上限（如 200/500），坏 part 不致命。无新工具名、
无 UI。

**验收**：cargo 单测（脚注/尾注/外链/内链/坏 XML）；扩展
`tests/sidecar-e2e.py` 的 docx fixture；`bash tests/run-targeted.sh --no-activate
sidecar`。风险：命名空间/重复引用/截断——只追加在正文末尾，超出 `maxChars` 时
如实截断。

## 贯穿（可靠性与可发现性）

- **R1 release.sh 本地 Rust 门禁（S）**：v0.9.5 首轮发版红在 rustfmt，云端才暴露。
  在 `scripts/release.sh` 的 `tests/run.sh` 之后、提交之前插入
  `cargo fmt --all --check`、`cargo clippy --workspace --all-targets -- -D warnings`、
  `cargo test --workspace`（排除需要 DB 的服务端 crate，或复用
  `scripts/check-rust.sh` 的可用范围）。失败即在本地退出，不推 main、不触发云端。
- **R2 预览窗退出回归（S）**：v0.9.5 的 SwiftUI `.sheet` 曾让 AppKit 在 terminate
  前拒绝退出。加一条自管实例的定向检查：开 `/forms/preview` → `/app/quit` →
  5 秒内进程退出；AX 可用时顺带断言 Close/Cancel 有标题，否则记“AX skipped”。
- **可发现性**：xlsx 公式/PDF 控件/多步表单/监视动作/转场时长/剪贴蒙版都进
  能力页或按钮 help；桥端点（`/jobs`、`/watches`、`/forms`、`/skills` 如需）同步
  描述；新 UI 文案进三语与 AX label。
- **性能**：xlsx 公式补丁不整表重写；表单记忆只在 apply 时写、cap 100；监视动作
  有冷却/日限；剪贴蒙版不复制基底位图；转场 ramp 不重复计算。
- **文档**：`OFFICE-SUPPORT.md` 补 xlsx 公式/PDF 控件；`AGENTS.md` 追加 v0.9.6
  增补（公式边界、PDF 组、表单记忆隐私、监视动作闸门、转场 ramp、剪贴蒙版缓存键）；
  `DPP-PROTOCOL.md`/schema 补 `prop` 与实时值语义；CHANGELOG 每项一条。

## 统一验证矩阵

| 条目 | harness | 定向 E2E | agent-eval | 回归/性能 |
|---|---|---|---|---|
| ①-1 Reader 目标 | 目标解析/回退 | reader-translate | — | 网页/划词/电子书 |
| ②-1 成本预算 | 阈值/边界/override | cost-budget | — | token 预算/统计 |
| ③-1 多步表单 | 记忆合并/隐私 | form-fill-multistep | 工具链 | 0.9.5 表单全套 |
| ④-1 监视动作 | 触发矩阵/冷却/上限 | pagewatch-action | 假端点一回合 | 既有 pagewatch |
| ⑤-1 转场音频 | 时长/ramp | video-pro transition 节 | — | 转场/duck/LUFS |
| ⑥-1 剪贴蒙版 | 校验/缓存键 | imagepro clipping 节 | — | 蒙版/调整/混合 |
| ⑦-1 xlsx 公式 | 解析/转义/拒绝 | spreadsheet-formula | 工具链 | 大表/多表/CSV |
| ⑦-2 PDF 控件 | 分类/组 | pdf-form-controls | — | 批注/搜索/保存 |
| ⑩ DPP Studio | capture→protocol | dpp-forms | 工具链 | 既有适配器 |
| ⑫ DOCX 脚注 | 解析/转义 | sidecar/email 扩展 | — | docx 正文/评论 |

## 批次与依赖

1. **批 A（数据保真）**：⑦-1 xlsx 公式、⑦-2 PDF 控件、⑫ DOCX 脚注/链接。
2. **批 B（审查与自动化）**：③-1 多步表单、⑩ DPP Studio（含 `prop` 前置）、
   ④-1 监视动作、②-1 成本预算。
3. **批 C（编辑与合成）**：⑤-1 转场音频、⑥-1 剪贴蒙版、①-1 Reader 目标。
4. **批 D（发版）**：R1/R2、定向回归、一次 190、Release clean、perf、本地化、
   What's New、Website、发版记录。

依赖：④ 监视动作使用 ② 的预算闸门；⑩ 的 `prop` 前置同时改善 DPP 试抽取；
③ 复用 0.9.5 表单管线；⑦-1 复用 0.9.5 按格补丁；⑫ 与 Office 文档矩阵同步。

## 发版闸门（v0.9.6 建议）

- harness 全绿；每项定向 E2E 全绿；本地化三语齐全；What's New `--require 0.9.6`；
- Release clean 零警告；cargo fmt/clippy/tests 零警告；Rust 推送后 CI 绿；
- 190：本版改了浏览器/Agent 运行路径（表单、监视、DPP、PDF），发版前跑一次
  191/191，墙钟记录（目标 ≤10 分钟）；
- agent-eval：新增工具/动作（如监视动作、DPP capture）按需补用例；
- Website 0.9.6 版本号/下载/SHASUMS/sitemap 对齐；生产站托管同步提醒；
- tag 由云端全绿创建；发版后 `git fetch --tags`、核资产/差量、docs 记录回填。
