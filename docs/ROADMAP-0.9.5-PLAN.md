# v0.9.5 规划稿（2026-12-09）—— 改得放心：表单先审 · 文件可撤 · 专业编辑补全

> **状态**：**已发版（2026-12-09）**——tag `v0.9.5` 指向 `2057309f`，构建 646，
> 云端 run [48182401174](https://github.com/browser-rs/Desire/actions/runs/48182401174)
> 四作业全绿。8 项必做 + 可选轨 ⑫ 全部落地；⑪ Website 的版本号由 `release.sh`
> 同步，亮点/FAQ 已更新。真实差量：v0.9.4→v0.9.5 arm64 6.73MB / x86_64 7.47MB
> （全量 62.6 / 65.2MB）。
>
> **实施记录（每项一个提交）**
> - ⑦-2 xlsx 保存保真/多表：`d23ad3c9`（按格补丁、未编辑行逐字节保留；
>   harness + spreadsheet-writeback 20/20）
> - ②-1 Office 动作账本：`3420cdd6`（docx/pptx 可撤销，docx-edit 16/16）
> - ①-1 书签库去重：`2d96da03`（预览/合并/墓碑/撤销；harness 5478/0 +
>   bookmark-dedupe 33/33）
> - ③-1 表单预览/应用/撤销：`079e36c0`（form-fill-preview 34/34）
> - ⑦-1 PPTX 文字编辑：`5ca01fb0`（pptx-edit 26/26）
> - ⑥-1 四角透视：`0af035a0`（perspective 8/8）
> - ⑤-1 绿幕抠像：`9684c1c1`（chroma-key 16/16）
> - ④-1 Job 暂停/恢复：`2c51866e`（job-pause 14/14；cargo test/clippy）
> - ⑫ EML/MSG 附件：`a6d76272`（cargo 14/14 + email-extract 7/7）
> - ⑪ Website：`e0ef6654`（亮点/llms 已补 v0.9.5 能力；版本号由 release.sh 同步）
>
> 说明：开发期按定向检查推进，未跑 190；本版改了浏览器/Agent 运行路径
> （表单填写、Job 暂停），发版前按贯穿约定跑一次 190。
> **190 首跑（2026-12-09，屏幕已锁定）**：186/191。失败 5 项均为环境：
> 4 个 EventKit 提醒/日历（`/system/integrations` 两项 `notDetermined`——ad-hoc
> 重签名后 TCC 要用户点一次）与 MUSCLE12（借前台需解锁）。解锁后复测这 5 项再发版。
> **最终二进制复跑（2026-12-09）**：补上 TCC 授权后 **191/191 全过**。
> 过程记录：首跑/复跑均为 186/191，5 项为环境（提醒/日历 `notDetermined` +
> MUSCLE12 锁屏借不到前台）；用户在场后先后点允许提醒、日历，M4/M12 补齐，
> 随后同一签名上完整 190 得到 191/191。另：本地 ad-hoc 重签必须带工程
> `Desire.entitlements`（`calendars` + `apple-events`），只加
> `disable-library-validation` 会让日历被 TCC 直接拒绝且不弹窗。
> 收尾修复 `85d222ce`：表单审查改为非模态 NSWindow（SwiftUI 模态 sheet 会让
> AppKit 在 terminate 前直接拒绝退出），预览开着时 ⌘Q/桥退出的挂起已消除。

> **主题分布**：①1 ②1 ③1 ④1 ⑤1 ⑥1 ⑦2 = **8 项**；另贯穿可靠性与可发现性。
> 可选轨道：⑩ DPP 盘点（本版建议无新增）、⑫ EML/MSG 附件清单（S）、⑪ Website
> 发版日页。
> **核实先于规划**：2026-12-09 三路只读审计 + 逐条 grep。**已剔除**：标签工作区
> （`WorkspaceStore` 已有保存/恢复/桥）、历史去重（`HistoryDedupePlan` 已有）、
> 会话分叉/编辑重发（`AgentSessionStore.fork/resendEdited` 已有）、crew 续跑
> （v0.9.4 已发）、ImagePro 曲线/仿制图章/修复/液化/调整图层/批量水印（均已存在）、
> DPP forms 字段类型提示（`desire-protocol.js:269` 已实现，文档状态页过期）。
> **不做**：生成式图像/视频模型、passkey（Apple 账号未续费）、PDF 签名/证书工作流、
> 多机位/调音台、全景/HDR 合成、Remote/iOS 新能力、插件商店、新增同步域
> （服务端白名单）、mission 模式、PSD 写出、CMYK/浮点、钢笔工具、智能对象。

## 0. 主题地图与范围守卫

| 主题 | 本版条目 | 优先级 | 规模 | 旗舰 | 可裁剪 |
|---|---|---|---|---|---|
| ① 浏览器基础 | 1. 书签库重复扫描/合并 | P1 | M | — | 1 |
| ② Agent 基础 | 1. 文件改动账本补全（Office/append 可撤销） | P1 | M | — | — |
| ③ 融合 | 1. 表单填写先预览、再应用、可撤销 | P1 | L | ★ | — |
| ④ 替人干活 | 1. 后台命令暂停/恢复（进程组 + 超时挂起） | P1 | L | — | — |
| ⑤ VideoPro | 1. 绿幕抠像（色键/溢色抑制） | P1 | M | — | 2 |
| ⑥ ImagePro | 1. 四角透视校正工具（含文档自动检测） | P1 | M | — | 2 |
| ⑦ 办公 | 1. PPTX 幻灯片文字就地编辑（旗舰）；2. xlsx 保存保真/多表编辑（P0） | P1 / P0 | L / M | ★ | — |
| ⑧ 可靠性 | 开发期只跑定向；发版前按改动面选 190（见贯穿） | P1 | S | — | — |

**必做**：③-1、④-1、⑦-1、⑦-2、②-1、⑤-1、⑥-1。
**可裁剪（容量不足按序砍）**：①-1 → ⑩/⑫ 可选轨 → ⑤-1 → ⑥-1（后两项若砍，
在发版记录里写明并留到 0.9.6；③/④/⑦ 不砍）。
**不做**：见上；另有 **PPTX 版式/主题编辑、图表/SmartArt 编辑、PDF 签名** 不在本版。

### 已拍板（2026-12-09 用户）

1. **⑦ 办公双线**：**PPTX 幻灯片文字就地编辑（旗舰）+ xlsx 保存保真/多表编辑
   （P0）**；xlsx 公式编辑（`=SUM(...)` 写成 `<f>`）留后续，PPTX 不顺延。
   xlsx 的大数据表保存截断无论如何先修。
2. **④ 自动化**：**后台命令暂停/恢复**（sidecar 控制协议 + 暂停不计超时）；
   页面监视 → Agent 动作留 0.9.6。
3. **⑩ DPP**：**本版无新增 DPP 能力**；只做盘点并把已实现的 forms 字段类型提示
   文档修正，Studio forms 构建器留 0.9.6。
4. **测试节奏**：按 2026-12-08 反馈写入规范——**开发期每项只跑定向，不跑全量；
   发版前仅当动了浏览器/Agent 运行路径时跑一次 190（不再强制双跑）；纯 UI/文档
   版本不跑 190，在发版记录写理由**。`VERSION-PLANNING.md` 同步修订。

## 一、浏览器基础能力

### 1. 书签库重复扫描与合并（P1 · M）

**用户场景**：多年导入/收藏后同一 URL 存了多份、标题不同、标签散落；现在只有
**导入时**去重，库内已有重复无法清理。

**现状依据**：历史库有完整去重计划（`Features/History/HistoryDedupePlan.swift:6-81`，
面板 `HistoryPanel.swift:224-225,603-705` 可整库/分组合并）；书签只有导入去重
（`Bookmarks/BookmarkImportDedupe.swift:10-40`、向导 `BookmarkImportDedupeSheet.swift`、
`BookmarkStore.swift:314-333`），没有库内扫描。书签批量编辑只有移动/标签/删除
（`BookmarkPanel.swift:88-100,249-274`），不能合并重复。

**设计契约**
- 纯逻辑 `BookmarkDedupeCore`：URL 归一化（host 小写、去尾斜杠、去 `#fragment`、
  可选去跟踪参数）→ 分组；组内保留树序/列表序第一条（`Bookmark` 没有 `createdAt`；
  如需"最早"用 `updatedAt` 最小，默认保留用户当前看到的第一条），合并标签并集、
  保留首个非空标题/分组；跨文件夹重复**默认只合并同文件夹**，
  提供"跨文件夹合并"开关；输出 `Plan`（groups/duplicateCount/mergedPreview）。
- UI：书签面板更多菜单「查找重复…」→ sheet 分组预览（保留项/将被删项/标签并集），
  「合并」前生成书签快照（复用 AgentAction 备份或书签自己的 backup），可撤销一次。
- 桥：`GET /bookmarks/duplicates`（只读预览）、`POST /bookmarks/dedupe {merge:true,
  crossFolder?:bool}`；不做静默自动清理。
- 不碰历史/阅读列表；不按标题合并不同 URL。

**实现拆解**：纯核心（Foundation-only，进 harness）→ BookmarkStore 应用计划 →
面板 sheet → 桥 → E2E。复用 `BookmarkImportDedupe` 的归一化口径，但独立文件，
不把导入规则改成库内规则。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 归一化分组、保留最早、标签并集、同 URL 不同标题、尾斜杠/锚点、跨文件夹开关 |
| E2E | 建 5 条书签（2 重复）→ 预览 2 组 → 合并不重复、可撤销；不同 URL 不合并 |
| 回归 | 导入去重向导、书签同步 LWW、书签批量编辑不变 |

**风险与回退**：合并删条目不可逆——必须先预览 + 快照；同步域下游按记录合并，
需要保留 id 最小者以免另一设备复活旧记录；失败不落盘。

**依赖**：无；可与 ②-1 共用快照思路。

## 二、Agent 基础能力

### 1. 文件改动账本补全（P1 · M）

**用户场景**：Agent 用 writeFile/editFile 改文本时可以在「动作」面板撤销；但用
`editDocument` 改 docx/xlsx、`appendFile` 追加、批量整理/打包时没有撤销入口，
用户只能手工恢复。

**现状依据**：`AgentActionStore` 已记录 writeFile/editFile（`Features/Agent/
AgentActionStore.swift:43-78`），带 before 快照、after SHA-256、已改拒绝覆盖
（`:92-124`），UI `AgentActionsPanel.swift:5-121`，桥 `AutomationServer.swift:
868-870,11342-11365`；write/edit 钩子在 `BrowserToolProvider+DOMTools.swift:1119,
3356`。`editDocument` 的 docx（`:4415-4506`）只写 `.bak`，不记 action；appendFile/
organizeFiles/zipFiles 未记（grep 无 `recordFileMutation` 调用）。

**设计契约**
- `AgentActionRecord.Kind` 增 `officeEdit`/`fileAppend`；`recordFileMutation` 支持
  大文件上限（沿用 8MB；超限记不可撤销并说明）。
- `editDocument`（docx/xlsx/pptx）成功写回后，用 before/after Data 记录完整文件
  快照；仍保留 `.bak`（双保险）。`appendFile` 记录追加前后内容。
- `organizeFiles`/`zipFiles` 属于多文件/新建产物：**只记审计，不宣称可撤销**；
  UI 明确"不可撤销"。
- UI：AgentActionsPanel 行显示 kind/路径/大小/是否可撤销；撤销仍走既有
  `/agent/actions/undo`；桥能力页文案更新。
- 不改变现有 writeFile/editFile 行为；已撤销记录不重复撤销。

**实现拆解**：AgentActionRecord kind 扩展（Harness）→ 记录调用点 → UI 图标/文案 →
E2E。Office 工具返回里带 action id（可选字段），不破坏旧回执。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | kind 编码兼容旧记录、8MB 上限、kind 映射 |
| E2E | tool-chain editDocument docx → /agent/actions 可见 → undo 恢复字节；xlsx 同；appendFile undo；文件被外部改动后拒绝 |
| 回归 | writeFile/editFile 既有撤销、动作上限 200、.bak 不冲突 |

**风险与回退**：大文件快照占盘（上限 8MB；超限明确不可撤销）；Office 的 `.bak`
与账本快照可能不同步——以账本 hash 校验为准，拒绝覆盖用户后续修改。

**依赖**：⑦-1 的 pptx 写回接入同一账本。

## 三、浏览器 + Agent 融合能力

### 1. 表单填写先预览、再应用、可撤销（P1 · L · 旗舰）

**用户场景**：Agent 帮用户填注册/申请/后台表单，现在 `fillForm` 一调用就改页面，
审批卡只显示参数摘要，填错要手工清；用户希望先看到"字段 → 当前值 → 将写入值"，
可逐项勾选/修改，再应用，应用后可整体撤销。

**现状依据**：`fillForm` 直接顺序填值（`BrowserToolProvider+DOMTools.swift:2211-2285`），
纯逻辑只有 `FormFillPlan.steps`（`Features/Agent/FormFillPlan.swift:1-50`），
审批卡只渲染参数摘要（`Views/Components/ToolApprovalBar.swift:28-31,77-112`）；
工具风险默认为 sideEffect（`ToolRisk.swift:52-62`）。没有 preview/undo、没有字段
diff，也没有桥端点。

**设计契约**
- 纯逻辑 `FormFillPreviewCore`：字段白名单（text/textarea/select/checkbox/radio），
  拒绝 password/email?（email 可填但标敏感提醒？首版拒绝 password/payment/OTP/
  hidden/file/submit）、标签/当前值/建议值、截断（≤40 字段/每值 ≤500 字）、
  fingerprint（元素存在 + 当前值 + 前后 32 字符）。
- JS `form-fill-edit.js`（页面世界）：`__desireFormCapture()` 读取候选字段与当前值；
  `__desireFormApply(entries)` 校验 fingerprint 后按原生 setter/事件写回；
  `__desireFormUndo()` 恢复应用前快照。只改值，不点击 submit/button。
- UI：`FormFillPreviewSheet`（Agent 面板/卡片）：分组列表、当前值→新值、逐项开关、
  可编辑新值、敏感项灰显说明；「应用」「取消」；应用后显示「撤销这次填写」。
- 工具：`previewFormFill`（只读，创建 draft 并打开 sheet；不写页面）；不新增
  模型可直接 apply 的工具——应用由用户在 sheet 里点。桥 `POST /forms/preview`、
  `/forms/apply`、`/forms/undo`（E2E/自动化）；apply 要求 draft id + fingerprint。
- 不绕过审批：preview 只读；apply 是用户显式点击，不再需要模型二次调用；若页面
  导航/元素变化/敏感字段出现，apply 拒绝并说明。

**实现拆解**：① FormFillPreviewCore + JS（fixture 三变体）→ ② Swift draft store/
sheet → ③ 工具/桥 → ④ E2E/评估。复用 `SelectionEdit` 的 fingerprint/undo 状态机
思路，但表单是多字段、逐项。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 敏感字段拒绝、白名单、截断、diff 状态机、fingerprint 失配 |
| E2E | fixture 表单：preview 不改 DOM → apply 写 4 类字段 → undo 逐字节恢复；关掉一项不写；改值生效；password/OTP 灰显不能勾；导航后 undo 拒绝 |
| 评估 | 假端点发 previewFormFill → 卡片字段正确；不自动 submit |
| 回归 | 既有 fillForm 仍可用（命令/评估），审批链不变 |

**风险与回退**：React 受控输入可能回滚——apply 后 150ms 复核，回滚则提示不支持；
多步表单（下一步才出现字段）首版只处理当前页；绝不自动提交。

**依赖**：②-1 的动作账本不覆盖页面内 DOM（页面撤销独立）；③ 与 ⑩ DPP forms
可选联动。

## 四、浏览器替人干活的能力

### 1. 后台命令暂停/恢复（P1 · L）

**用户场景**：长任务（构建、转码、批量下载脚本）跑到一半要临时让出 CPU/带宽，
现在只能取消重跑；作业面板已有 `paused` 状态模型却没有入口。

**现状依据**：`JobRecord.State.paused` 已在（`Features/Jobs/JobRecord.swift:77,95`），
JobPanel 也能显示（`JobsPanel.swift:43,80,423`），但 `JobControl` 只有 cancel/retry；
`BackgroundCommandStore` 无 pause/resume；sidecar `run` 只装 SIGTERM/SIGINT 转发
（`crates/ext/run/src/lib.rs:226,251`），无 SIGUSR1/2；app 能拿到 sidecar 进程
（`SidecarClient.runStreaming` 的 Process），但没有控制通道。

**设计契约**
- sidecar `run`：安装 SIGUSR1=pause / SIGUSR2=resume；对子进程组 `kill(-pgid,
  SIGSTOP/SIGCONT)`；看门狗改为 200ms tick，暂停期间**不计超时**（仍可取消）；
  不改变 stdout 事件协议。
- app：`Running` 存 sidecar PID；`JobControl.pause/resume` 发 SIGUSR1/2 并切
  `.paused/.running`；取消仍走 terminate；sidecar 不可用时退回 Process 路径，
  同样支持 SIGSTOP/SIGCONT（进程组）。
- UI：JobsPanel 行内暂停/恢复按钮（仅 `.command` 且 running/paused）；批量条
  不混入暂停；桥 `POST /jobs/pause|resume {id}`，`GET /jobs` 带 paused 状态。
- 暂停不跨重启（重启标 interrupted，遵守 v0.9.2 对账）；暂停期间输出停止、
  超时不推进；恢复后继续写同一日志。

**实现拆解**：sidecar 控制（cargo 单测/手动）→ SidecarClient/Running pid → Store
状态机 → UI/桥 → E2E。`ProcessTimeout`/超时逻辑只在 sidecar 内改。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 状态机（running→paused→running/cancelled）、暂停时长不计超时 |
| E2E | `/jobs/run` 跑打印 tick 的脚本 → pause 后 2s 无新行且 state=paused → resume 到完成；暂停超过 timeout 不失败；排队作业无暂停按钮 |
| 回归 | 取消/重试/作业日志/队列 drain 不变；sidecar 不可用回退路径 |

**风险与回退**：信号在 sidecar 与子进程组之间传递（已用独立进程组）；SIGSTOP
后子进程不再写日志，恢复才继续；若信号丢失，取消仍可兜底。不能暂停系统级
不可中断 IO（如实说明）。

**依赖**：⑧ 的 190 只在改了运行路径时跑一次（本项必须跑）。

## 五、VideoPro

### 1. 绿幕抠像（P1 · M）

**用户场景**：拍摄/下载的绿幕素材要去背景叠到别的轨道；现在只能裁剪/调色。

**现状依据**：Clip 只有 transform/opacity/crop/grade/LUT（`TimelineCore.swift:21-84`），
合成器只处理调色/裁切/混合/擦除（`GradedVideoCompositor.swift:43-52,148-183`），
滤镜链没有 key/chroma（`ColorGrading.swift:16-78`）；全仓无 chroma/spill 实现。

**设计契约**
- `Clip.chromaKey: ChromaKey?`（`enabled/colorHex/similarity/smoothness/spill`，
  Optional 解码兼容旧工程）；`TimelineCore.needsCustomCompositor` 纳入 chroma。
- 纯逻辑 `VideoChromaCore`：由 key color/similarity/smoothness 生成 32³ RGBA
  `CIColorCube` LUT；spill 抑制把绿色通道向 max(R,B) 收敛；输出 LUT + stats，
  进 harness（不依赖 CoreImage 上下文）。
- 合成器按 clip 顺序应用 `CIColorCube`（在调色/裁切前）；预览与导出共用
  `GradedVideoCompositor`；`replay`/命令带 chroma 字段；提交走 `store.commit`
  （整次一个 undo）。
- UI：ColorInspector 增「Chroma Key」段：开关、ColorPicker、相似度/柔边/溢色
  sliders、重置；预览取样用 ColorPicker（首版不做吸管）。
- 命令/桥：`setclip`/`editTimeline` 接受 `chroma`；桥 action 同名透传。

**实现拆解**：Clip/编解码（harness）→ LUT 纯逻辑（harness）→ 合成器 → UI →
E2E（ffmpeg 合成绿幕 fixture，导出帧采样）。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | LUT alpha（key 色透明、前景不透明）、similarity 边界、spill、旧 clip 解码 |
| E2E | 绿幕视频 + 红前景：开 key 导出帧背景 alpha/合成色正确；关 key 恢复；undo |
| 回归 | 调色/LUT/转场/字幕/导出不变；预览/导出同源 |

**风险与回退**：色域不同（P3/HLG）影响 key 判定；首版按工作色彩空间 LUT，文档
写明；半透明边缘/发丝需更高级 key，首版不承诺。

## 六、ImagePro

### 1. 四角透视校正工具（P1 · M）

**用户场景**：拍白板/文档/建筑照片有梯形畸变，想把四角拉到矩形；现在只有
"Keystone"滤镜的顶部内收滑块或命令 API，没有四角 UI。

**现状依据**：`ImageProFilter.keystone` 仅顶边梯形（`ImageProFilter.swift:21,103,
123-131`）；四角 `perspective` 命令已存在（`ImageEditorCommands.swift:176-212`，
`replaceActiveBitmap` 烘焙像素），但工具集没有透视工具（`ImageEditorTool.swift:5-21`），
画布只有 offset/scale/rotate/skew（`ImageCanvasView.swift:1236-1310`）；无
`VNDetectRectangles` 文档检测。

**设计契约**
- 新工具 `.perspective`：四个角手柄可拖（画布坐标，手柄命中半径 ≥10pt），
  默认接当前图层/composite 四边；拖动显示校正预览（非破坏 overlay），
  「应用」才调用既有 `perspective` 命令并写一层（或替换当前层，二选一按现有
  命令语义）；可撤销。
- 「自动检测」按钮：Vision `VNDetectRectanglesRequest`（`ImageAICore` 模式，
  仅在用户点击时跑），按置信度/面积排序取最大矩形，四角逆时针/顺时针归一化
  （纯逻辑 `PerspectiveCore.orderCorners`）。
- 手动画布：角点顺序必须固定 TL/TR/BL/BR（命令契约），越界/凹四边形拒绝；
  输出保持原图像素尺寸（CIPerspectiveCorrection 输出 crop 尺寸→再 resize 回
  原尺寸或按命令既有行为）。
- 命令/桥/回放：`perspective` 已存在，补 `autoDetect` 参数与 UI；动作回放沿用。

**实现拆解**：PerspectiveCore（harness）→ Vision 检测 → 工具/覆盖层 → 命令/
回放 → E2E（合成梯形图，校正后像素采样）。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 四角顺序归一化（任意输入顺序）、凹/共线拒绝、点映射 |
| E2E | 合成梯形（白底黑框）→ auto detect → apply → 保存后四角变直角/黑框矩形；手拖角点；undo |
| 回归 | keystone 滤镜、crop/canvas、大图护栏、动作回放 |

**风险与回退**：自动检测对低对比/多矩形误判——只在用户点按后建议，可手动拖；
透视会重采样模糊，预览提示；不承诺去反光/文档增强（已有 enhance document）。

## 七、办公能力

### 1. PPTX 幻灯片文字就地编辑（P1 · L · 旗舰）

**用户场景**：收到一份 .pptx，只想改标题/几条要点/备注，不想重做整份；现在
应用只能读或新建最小 PPTX。

**现状依据**：`PresentationReader` 只读（`Features/Office/PresentationReader.swift:
17-63`）；查看器只导出 Markdown/PPTX/PDF（`PresentationViewerView.swift:84-91,
213-227`）；`PresentationWriter` 每次新建最小 OOXML（`:336-374`）不含主题/版式
保留；`editDocument` 明确拒绝 pptx（`BrowserToolProvider+DOMTools.swift:4452-4453`）；
v0.9.4 规划把 PPTX 编辑列入候补（`docs/ROADMAP-0.9.4-PLAN.md:39,44`）。

**设计契约**
- 纯逻辑 `PptxTextCore`：按 `p:sp`/`p:txBody/a:p` 列出幻灯片文字段落（shape 标题/
  正文/备注分类，1-based 段落号）；`replacing` 只替换段内 `<a:t>` run（保留首个
  run 的 `a:rPr`，其余 run 清空），拒绝图表/表格/SmartArt/组合形状（只读并注明）；
  XML 转义。
- `PptxTextPatcher`：解包 → 改 `ppt/slides/slideN.xml` / `ppt/notesSlides/
  notesSlideN.xml` → 重打包 → `unzip -t` → 原子替换；写前 `<name>.pptx.bak`。
  解包/打包复用 `DocxTextPatcher` 的 ProcessTimeout 模式。
- UI：`PresentationViewerView` 增加「编辑文字」sheet（按 slide 列出标题/要点/
  备注，TextEditor/TextField），保存后重新加载；只支持 .pptx，.ppt 只读。
- Agent：`editDocument` 接受 `.pptx` + `{slide, paragraph, value, notes?}`；
  工具描述/桥文档同步；返回 skipped 原因（图表/表格/组形状/越界）。
- 不改版式/主题/图片/动画/备注页布局；只改文字，不承诺字体/项目符号重排。

**实现拆解**：PptxTextCore（harness）→ Patcher（zip/unzip -t）→ 查看器 sheet →
editDocument → E2E fixture（含主题/图片/表格）→ 账本 ②-1。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 段落枚举/转义/首 run 格式保留/只读类型拒绝/越界 |
| E2E | 生成含标题/要点/备注/图片的 pptx → 改 2 段 → unzip -t 通过、图片/版式 XML 未变、读回新文字；.bak 旧内容；表格/图表段落 skipped |
| 回归 | PresentationReader/Writer/白板 PPTX 导出/readPresentation 不变 |

**风险与回退**：占位符/组合形状/多文本节点复杂——首版只支持普通 `p:sp` 文本框，
其余拒绝；PowerPoint 可能重排自动字号（文字长度变化），文档说明；保存失败不
碰原文件。

### 2. xlsx 保存保真与多表编辑（P0 · M）

**用户场景**：表格超过视图上限（5000 行）时，编辑任意一格保存会悄悄丢掉后面的
行；Agent 只能编辑第一张表。这是数据丢失级问题。

**现状依据**：查看器按 `maxRows: 5000` 载入每表（`SpreadsheetViewerView.swift:116-120,
202-205`），保存把缓冲行交给 `SpreadsheetXLSXWriter.update`；`patchSheetXML` 从
`rows` 逐行重建整个 `<sheetData>`（`SpreadsheetXLSXWriter.swift:199-228`），
超出 5000 的原行不在 `rows` 中→被丢弃（行属性表也覆盖不到）。Agent `editDocument`
固定第一表（`BrowserToolProvider+DOMTools.swift:4457-4461,4490-4495`）。

**设计契约**
- 重写补丁为**按格更新**：解析原 sheet XML 的单元格坐标映射；只替换发生变化的
  `<c>`（保留未改格的 `<f>`/样式/共享字符串）；原 `<row>` 与未触及的行**原样
  保留**；新增行/列才插入；更新 `<dimension>`（若扩展）。
- `originalRows` 只用于判定"这格是否改过"，不再作为重建全表的数据源。
- 查看器：>5000 行仍可编辑已载入区域，但保存前提示"仅显示前 5000 行，其余行
  原样保留"；禁止把未载入区域当作空行；提供了 `maxRows` 提升/只读选择。
- Agent：`editDocument` xlsx 新增 `sheet`（index 或名称）参数，复用 writer 的
  多表 tuples；未指定仍第一表（兼容旧调用）。
- 不改公式引擎：编辑格仍写字面值（`<f>` 保留给未编辑格，`fullCalcOnLoad` 保留）；
  公式编辑明确留到后续版本。

**实现拆解**：纯 `XLSXPatchCore`（坐标/差异/XML 片段，harness）→ Writer 接入 →
查看器提示 → Agent sheet 参数 → E2E 6000 行 fixture。

**验收矩阵**
| 层 | 断言 |
|---|---|
| harness | 只改一格仅替换该 `<c>`；未改格 `<f>`/样式不动；新增行；dimension |
| E2E | 6000 行 xlsx（末行有公式/样式）→ 改首行 → 保存 → 第 6000 行与公式仍在；编辑第 2 张表 → 第 1 张不变；.bak |
| 回归 | v0.9.4 公式保留 E2E、CSV/TSV、逐表保存 |

**风险与回退**：XML 命名空间/共享字符串/合并单元格边界；任何解析失败回退
`update` 前先保留 `.bak` 并明确报错，不静默写半份；表格公式不重算（只依赖
Excel 打开时 `fullCalcOnLoad`）。

## 可选轨道

### ⑩ DPP：本版盘点，无新增能力（建议）

v0.9.4 已完成一致性 CI + 适配器画廊。本轮核实：forms profile 的
`data-dpp-field-type` 语义标注**已实现**（`UserScripts/desire-protocol.js:269`），
`docs/DPP-IMPLEMENTATION-STATUS.md:31` 的未完成标记需更正；Studio 仍是 JSON
编辑器 + 校验/试抽取（`DPPStudioSheet.swift:85-101,175-188`），结构化 forms
构建器可作 0.9.6 候选。本版不新增 DPP 代码，只在文档里记录盘点结论。
（若用户选择推进，则取 Studio forms 构建器，S/M，可裁剪。）

### ⑪ Website：发版日清单

0.9.5 发版日按 `website/README.md` 更新亮点/FAQ/sitemap/llms/下载与 SHASUMS；
`release.sh` 已自动同步中英页/llms/sitemap 版本号。无代码项。

### ⑫ desire-tools：EML/MSG 附件清单（S）

v0.9.4 邮件提取只返回正文。本版给 `document` 的 eml/msg 结果加
`attachments:[{name,size}]`（只列名与大小，不解码、不落盘）；EML 从
`Content-Disposition: attachment` 的 filename/name 与解码后长度取，MSG 从 CFB
附件流（如 `__substg1.0_3707/3704` 名称与 `370E` 长名）取。输出上限 50 条；
坏文件仍走 usage 错误不崩。cargo 单测 + sidecar E2E fixture。

## 贯穿（可靠性与可发现性）

- **测试节奏（按 2026-12-08 用户反馈修订）**：开发期每项只跑 `tests/run-targeted.sh
  <area>` + harness 相关项；**不再每次改动跑 190**。发版前：动了浏览器/Agent
  运行路径 → 一次 190（191/191，墙钟已从 12:12 降到约 3:31）；纯 UI/文档 →
  不跑 190，跑构建 + 定向 + 截图/AX 走查并在发版记录里写明。
- **可发现性**：新工具（previewFormFill、pause/resume 桥）进 `toolDefs`/桥目录；
  新 UI 三语 + AX label；能力页自动索引不手写。
- **文档**：`docs/OFFICE-SUPPORT.md` PPTX 行改为"文字可编辑"、xlsx 行写大数据表
  保真；`AGENTS.md` 追加 v0.9.5 增补（PPTX patcher 边界、xlsx 按格补丁、
  form preview 安全边界、job pause 超时口径）；CHANGELOG 每项一条。
- **性能**：PPTX/xlsx 补丁不整表重写；form preview 只读 DOM 一次；job pause
  不影响未暂停命令；图片/视频新工具复用现有渲染管线。

## 统一验证矩阵

| 条目 | harness | 定向 E2E | agent-eval | 回归/性能 |
|---|---|---|---|---|
| ①-1 书签去重 | 归一化/合并计划 | bookmarks-dedupe | — | 导入去重/同步 |
| ②-1 动作账本 | kind/上限 | agent-actions-e2e | — | write/edit 撤销 |
| ③-1 表单预览 | 白名单/fingerprint/状态机 | form-fill-preview | 新增用例 | fillForm 旧路径/审批 |
| ④-1 Job 暂停 | 状态机/超时挂起 | jobs-pause | — | 取消/队列/日志 |
| ⑤-1 绿幕 | LUT/alpha/spill | video-pro chroma 节 | — | 调色/导出 |
| ⑥-1 透视 | 四角顺序/凹拒绝 | imagepro perspective 节 | — | keystone/crop/回放 |
| ⑦-1 PPTX 编辑 | 段落/转义/格式 | pptx-edit | 工具链 | reader/writer/白板 |
| ⑦-2 xlsx 保真 | 按格补丁/dimension | spreadsheet-large | — | 公式保留/多表 |
| ⑫ 附件 | cargo 单测 | email-extract | — | EML/MSG 正文 |

## 批次与依赖

1. **批 A（安全/数据）**：⑦-2 xlsx 保真、②-1 动作账本、①-1 书签去重。
2. **批 B（旗舰/编辑）**：③-1 表单预览、⑦-1 PPTX 编辑、⑥-1 透视、⑤-1 绿幕。
3. **批 C（自动化收口）**：④-1 Job 暂停、⑫ 附件、⑪ Website。
4. **批 D（发版）**：按改动面跑定向/一次 190、agent-eval（若改运行路径）、
   Release clean、本地化/What's New、发版记录。

依赖：③-1 与 ②-1 共用"先预览/快照再应用"的审查口径；⑦-1 复用 ⑦-2 的
ProcessTimeout zip 模式；④-1 改 Rust 后推送必须扫 `gh run list`。

## 发版闸门（v0.9.5 建议）

- harness 全绿；每项定向 E2E 全绿；本地化三语齐全；What's New `--require 0.9.5`；
- Release clean 零警告；cargo fmt/clippy 零警告；Rust 推送后 CI 绿；
- 190：仅当本版改了浏览器/Agent 运行路径时跑一次 191/191（不再强制双跑），
  墙钟目标 ≤10 分钟并记录实测；纯 UI 版本不跑，记录理由；
- Website 0.9.5 发版页/版本号/下载/SHASUMS/sitemap 对齐；tag 由云端全绿创建。
