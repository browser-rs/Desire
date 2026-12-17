# v0.9.33 规划稿（2026-12-17）—— 追得到因 · 补得上缺 · 续得下去

> **状态**：**已发版**（2026-12-17，tag `v0.9.33` → `35672d0f` / 构建 **674**；闸门回执 `d5b9880e`；本地双架构稳定签名发布）。七主题七项（B-01/A-02/F-03/W-03/V-04/I-05/W-06）全部落地并各自提交；实施结果、偏差与验收数字见 §14，发版记录见 §14.1。
> **主题（七大主题全覆盖）**：① 浏览器基础 **B-01**；② Agent 基础 **A-02**；③ 浏览器 + Agent 融合 **F-03**；④ 替人干活与后台自动化 **W-03（P0 旗舰）**（并含与⑦共用的 **W-06** 批处理闭环）；⑤ VideoPro **V-04**；⑥ ImagePro **I-05**；⑦ 办公能力 **W-06**。
> **参考文档的定位**：`docs/ANALYSIS-*.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/ROADMAP-BACKLOG.md` 只作为**取项与方向辅助参考**，不是事实结论、不是固定范围、也不是交付承诺；其中“MISSING/候选”均可能已过时或已实现。进入本稿的每一项都以当前源码、桥/工具面与可自动验证的产物为准；分析报告原文不改写，实施/收口后仅追加链接。**合理但本版未取的候选不丢弃**：全部保留在候补池并按真实样本/证据逐步排入后续迭代，见 §12。
> **基线**：v0.9.32 已发版（2026-12-17，tag `v0.9.32` → `7483fe63` / 构建 **673**；闸门回执 `da03b030`，Release 已发布）；本稿源码事实复核基线为 `main` / `7483fe63`。行号会随实现漂移，进入实施前按类型/API/字符串重新查仓。
> **范围守卫**：不建统一任务平台、不新增 Agent 工具名、不新增同步域、不重写 Agent 回合/压缩/审批、不改标签恢复/挂起阈值、不改 DPP 自动停用阈值、不自动把站点记忆升为 global、不新增跨档案记忆迁移、不把导出/批处理改成通用大框架、不重开 App Sandbox、不触碰 `/Applications/Desire.app`。容量裁剪顺序：**F-03 → B-01 → A-02 → I-05 → W-06 → V-04**；W-03 为 P0 旗舰不可半项。
> **不做**：HDR/HLG、RAW/CMYK/PatchMatch、超大图分块、自由白板坐标、50k 大表/公式引擎、持久 Webhook 投递/幂等（W-07）、队列接管（W-04）、研究引用核查（W-05）、压缩/归档重写（A-03）、同步失败分类（B-05）、Studio 动作试跑（F-05）、跨源 iframe 新能力、新 DPP schema、VideoPro 混音/嵌套/新编码器。
> **已核实剔除 / 不重复立项**：Studio 已有 `Validate` 与只读抽取测试（`DPPStudioSheet.swift:620/675`），F-04 仅剩目标命中预览残余；记忆 profile/scope 隔离与站点遗忘已有（v0.9.7/v0.9.16）；`TabRestorePolicy` 防崩溃恢复已有（v0.9.19）；B-02 下载恢复（v0.9.31 `e5c842e3`）、W-02 未知副作用恢复（`81997b20`）、A-01 审批解释（`555721e6`）；V-02 预览生命周期（v0.9.32 `ed0a7835`）、O-03/O-04（`559236af`/`97f9a099`）、I-02 导出降级摘要（`06441be6`）、B-03 隐私作用域（`9b5e6fee`）；ImageBatchEXIF 已有 manifest/.bak/源只读/外部回读测试（v0.9.28 `52b4c6b8`），I-05 不重造它。

## 0. 主题地图、取项与默认决策

| 主题 | 当前基线事实（已复核） | 本版落点 | 明确不做（保持后列） |
|---|---|---|---|
| ① 浏览器基础 | 标签懒建/挂起/恢复有安全策略；只有启动聚合 `RestoreAudit`，没有单标签“是否等待激活”的状态摘要与清单 | **B-01（P1）**：只读生命周期投影 + 摘要入口 + 激活 | 不改恢复/挂起策略；B-05 后列 |
| ② Agent 基础 | 记忆档案/站点隔离、站点遗忘、摘要、冲突复核已有；`source` 只有会话标题快照，无会话 ID，摘要列表未按当前档案过滤，无范围纠正 | **A-02（P1）**：来源标识/展示/打开会话 + 摘要过滤修正 + 显式 scope 纠正 | A-03/A-04/A-06 后列；不重写 MemoryStore |
| ③ 浏览器 + Agent 融合 | Studio 校验/只读抽取已有；DPP 健康把登录墙、页面异常、真实结构失配混计同一连续失败 | **F-03（P1）**：失败分类 + 原因/恢复指引 + 非适配失配不误停用 | F-04 残余、F-05 暂缓；不改阈值/不自动升级权限 |
| ④ 替人干活与后台自动化 | 定时任务/链/工作流/后台作业/账本/审批已有；触发记录与 job/chain/workflow/审批/产物缺共享关联，无法一口气追到 | **W-03（P0 旗舰）**：最小可选 `traceID` 传播 + 只读 Trace Core/Service/Sheet + 桥 | W-04/W-05/W-07 后列；不建统一队列；不猜关联 |
| ⑤ VideoPro | 预览生命周期/混音快照已有；导出失败只有裸字符串，无阶段/类别/重试/输出回读，队列项失败不可局部重试 | **V-04（P1）**：导出失败分类 + 尝试临时文件/取消清理 + 成功后回读 + 失败项局部重试（队列与直接导出） | HDR/嵌套/新编码器；不改合成器一致性基线；逐帧/动画导出只沿用 |
| ⑥ ImagePro | 批量修图有 Job/独立错误但无 manifest、无协作取消入口、失败项不可局部重跑、不校验写出的图 | **I-05（P1）**：批量修图 manifest、取消保留已完成、失败项补跑、逐项输出回读、源只读 | 不做 RAW/CMYK/分块；不重复 EXIF manifest；不与 Office 强行共用框架 |
| ⑦ 办公能力 | O-03/O-04 已完成；Office 文件夹批量转换失败只在内存/receipt，无逐项 manifest、无取消、失败整批重跑 | **W-06（P1，与④共用）**：Office 批量转换 manifest、取消、失败项补跑、原文件/已完成文件保持 | O-05 随文档维护；O-06/O-07 后列；不改 `DocumentConvert` 转换器 |

**可选轨道**：⑩ DPP 本版只做 F-03 健康展示/失败分类，不改协议 schema/SDK/Studio 动作；⑪ Website 只在发版日按既有清单同步版本号/下载/What's New/sitemap/llms；⑫ Rust 本版无新增提取器/工具（发版仍跑 `check-rust.sh`）。

**参考文档与取项对照（辅助参考，不是范围约束）**：
| 落入本版的项 | 参考文档中的线索 | 本次复核后的实际落点（可调整） |
|---|---|---|
| B-01 | Browser 分析“会话连续性/激活状态”候选 | `TabManager.apply` 懒建事实 + 只读生命周期 Core/Sheet；不改恢复策略 |
| A-02 | Agent 分析“记忆来源可追溯/隔离”候选 | 既有隔离不重造；补 provenance/摘要过滤/显式 scope 纠正 |
| F-03 | Fusion 分析“适配器健康原因”候选 + DPP 持续盘点 | 发现登录墙/异常混算，补 typed 失败分类与不误停用 |
| W-03 | Automation 分析“运行关联”候选 | 最小 Optional `traceID` + 既有 Store 只读 Trace；不建平台 |
| V-04 | VideoPro 分析“失败定位/回读”候选 | 统一导出尝试临时文件/回读/队列 failed 项 retry |
| I-05 | ImagePro 分析“批量失败可补跑/回读”候选 | 只扩批量修图（EXIF 已有 manifest 不重复）；独立小 Core |
| W-06 | Automation 分析“批处理只补失败项”候选（Office 归⑦） | Office 批量转换 manifest/取消/失败项 retry（与⑦共用） |

参考文档可提示方向，但最终以当前代码、桥面与自动证据为准；如果参考候选与代码事实不一致（例如已有校验/已有隔离），以代码为准并在本稿“已核实剔除”记录。

**默认决策（建议；用户可改）**：
- **D1 版本号/分支**：`0.9.33`，开发分支 `feat/v0.9.33`；本稿先落规划文档，等用户说「按默认开始」或逐项拍板后再写业务代码。
- **D2 W-03**：`RunRecord`/`JobRecord`/`JobChainRun`/`WorkflowRunRecord` 各加一个 Optional `traceID: UUID?`（手写 `decodeIfPresent`）；新建记录默认自身/传播的 traceID；Trace 只从现有 Store 快照派生，不建新持久“运行平台”；旧记录 `nil` 以自身为根 + 既有显式 `startedJobIDs`/`retryOf`/artifact 回退；不按标题/时间/会话猜关联。
- **D3 W-06**：只做 `OfficeBatchStore` 文件夹转换；manifest 写输出目录 `manifest.json`（初始+逐项原子更新，覆盖前 `.bak`）；失败项补跑只处理 `.failed`，写回同一输出目录、不覆盖已完成文件；协作式取消在文件边界生效并保留已完成项；源文件永远只读。
- **D4 A-02**：`MemoryFact` 加 Optional `origin` + `sourceConversationID`，保留旧 `source` 标题快照；展示当前档案/作用域/来源并可打开原会话；摘要列表按当前档案过滤；只做显式“仅本站/全局”范围纠正（二次确认），**绝不自动升 global、不做跨档案迁移**。
- **D5 F-03**：仅 `site-layout`（真实抽取未命中/结构变化）计入连续失败与 3/8 自动停用（阈值不变）；`login-required`/`page-error` 记录原因/计数但不计入自动停用；旧 Health 无可分类字段显示 `legacy-unknown`，不追溯改写；成功/手动启用/验证成功仍清自动停用。
- **D6 B-01**：生命周期摘要仅读现有属性，绝不访问会创建 WebView 的 getter；只提供状态与现有激活入口；不提供“全部加载”；崩溃只反映现有 `contentProcessCrashed`。
- **D7 V-04**：范围 = 时间线导出（`VideoEditorStore.export`/预设导出）与 `VideoExportQueue`（含队列分段导出）；错误分类由类型化原因与阶段生成，不解析错误文案；尝试先写目标目录下独立临时文件，成功且回读通过后原子落目标；目标已存在先报 `output-conflict`、不覆盖既有文件；队列失败项可创建新 job 局部重试，完成段不重跑。
- **D8 I-05**：只做 `ImageBatchEditStore`（批量修图/缩放/转码/抠图），不碰已完备的 ImageBatchEXIF manifest；manifest 在 `Edited/`，失败项补跑复用原参数（manifest 记录非敏感参数摘要），每项写后独立解码回读尺寸/格式（抠图校验 alpha），失败清理本次文件；取消在文件边界；与 W-06 保持相同恢复不变式但各自小 Core/Store，不强行抽通用批处理平台。
- **D9 UI/桥**：不新增 Agent 工具名；新增只读端点 `GET /trace`、`GET /tabs/lifecycle`、`GET /office/batch/manifest`、`GET /image/batch-edit/manifest`、`POST /office/batch/retry`、`POST /image/batch-edit/retry`、`POST /memory/facts/scope`；扩展现有 `/video/edit exportqueue`（`op=retry`/字段）、`/dpp/adapters`、`/memory` 等；`ep()`/`docs/BRIDGE.md`/`check-routes` 全同步。
- **D10 安全/兼容/测试**：新增持久字段全部 Optional + `decodeIfPresent`；源文件/既有输出保护；桥/快照/日志不输出提示词/上下文/回执正文/页面内容/图片像素/秘密；不重开 sandbox；测试全部自动封闭、后台、环境跳过单列；本次禁并发构建/测试，发版仍等用户明确说「发」。

## 1. ① B-01 恢复会话后看清哪些标签尚未激活（P1 · Browser）

**用户场景**：用户打开 Desire 恢复上次 15 个标签，看到标签栏全在，却不知道只有当前标签加载了，其他标签只是保存了会话状态/URL 等待首次点击；误以为“全部恢复”，或在后台等待时担心页面坏掉。

**现状依据（PARTIAL）**：`TabManager.apply(session:)` 只急切恢复选中标签，其余构造 `loadsPage: false`、挂 `suspendedInteractionState`/`suspendedURL` 并 `isSuspended = true`（`TabManager.swift:1209-1245`），`Tab.init` 走 `deferWebView`/`BrowserState(deferWebView:)`（`:285-312`、`WebView.swift:126-155`）；恢复时 `restoreSuspendedState` 按 `TabRestorePolicy`（`TabManager.swift:133-170`、`TabRestorePolicy.swift:18-78`）；不创建 WebView 的读取已有 `hasLiveWebView`/`existingWebView`，并计 `unexpectedLazyWebViewCreations`（`WebView.swift:138-173`）。目前只经 `/diag/startup` 暴露聚合 `RestoreAudit`（`TabManager.swift:393-415`、`AutomationServer.swift:8059-8065`）；`/state` 每 tab 仅 `suspended` 布尔；`TabOverviewView` 有搜索/分组/瓦片但没有生命周期状态摘要或清单。

**设计契约**：
- 新增 Foundation-only `Features/Tabs/TabLifecycleCore.swift`（进 harness）：
  - `Stage: String, Codable, CaseIterable { active, activeLoading, backgroundLoaded, backgroundLoading, waitingActivation, waitingNewTab, crashed }`
  - `Input { id, isSelected, isSuspended, hasLiveWebView, isLoading, isOnNewTabPage, hasSavedState, savedURL, urlString, crashed }`
  - `decide(_:)` 真值表（自上而下优先）：① `crashed` → `crashed`；② `isSuspended || !hasLiveWebView`：有 `hasSavedState || savedURL 非空 || (!isOnNewTabPage && urlString 非空白)` → `waitingActivation`，否则 `waitingNewTab`；③ `isSelected && isLoading` → `activeLoading`；`isSelected` → `active`；④ `isLoading` → `backgroundLoading`；否则 `backgroundLoaded`。
  - `Row`/`Counts`/`Report`：保持 tab 原顺序、稳定 `id`；`total == loaded + waiting + crashed`，`loaded == active + background`；`bridgeJSON` 只输出脱敏结构（`hasSavedState` 布尔，不含 `interactionState` 原始字节/页面正文/cookie/存储）。
- `TabManager.lifecycleReport()`（`@MainActor`）：仅读 `tab.id/displayTitle/urlString/isSuspended/isLoading/isOnNewTabPage/suspendedURL/suspendedInteractionState != nil/isPinned/isIncognito`、`browser.hasLiveWebView`、`browser.existingWebView?.url?.absoluteString`、`browser.contentProcessCrashed`。**禁止** `tab.browser.webView` getter、`pageProtocol`、`captureSuspendedState`、磁盘读或任何会 `ensureWebView` 的访问。
- 桥：新增 `GET /tabs/lifecycle`（活动窗口；无窗口 `ok:false,code:"no-window"`）：
  ```json
  {"ok":true,"selectedIndex":0,
   "summary":{"total":3,"loaded":1,"active":1,"background":0,"waiting":2,
              "waitingActivation":2,"waitingNewTab":0,"crashed":0},
   "tabs":[{"id":"…","index":0,"title":"…","url":"…","host":"…","stage":"active",
            "selected":true,"suspended":false,"hasLiveWebView":true,
            "hasSavedState":false,"loading":false,"pinned":false,"incognito":false}]}
  ```
  `GET /state` 保持形状与热路径不变；`ep()`/`docs/BRIDGE.md` 同步。
- UI：新增 `Features/Tabs/TabLifecycleSheet.swift`（纯渲染 `Report` + `onActivate(index)`/`onClose`）：header 摘要 `N loaded · M waiting to activate`（细分新标签/崩溃），按 tab 顺序列标题/host/状态胶囊；`.waitingActivation/.waitingNewTab/.crashed` 显示 `Open`，调用现有 `selectTab`/`switchToTab`（必要时按现有窗口切换路径）并关闭 Sheet，**不新建懒加载路径**；`.active/.backgroundLoaded/.activeLoading/.backgroundLoading` 显示已加载/加载中；`.crashed` 提示“页面进程已崩溃，点 Open 走现有重载”。
  - 入口：`TabOverviewView.filterBar` 增加状态胶囊按钮（AX `tabs.lifecycle.open`，文案 `X open · Y waiting`；点击在 overview 内以 `.sheet` 展示 Sheet）；`Window` 菜单加 “Tab Lifecycle…”（AX `menu.window.tabLifecycle`）通过现有通知机制让 `ContentView` 展示同一 Sheet；不新造单例、不改工具栏密度。
  - 线框：
    ```
    ┌ Tab Lifecycle · 2 loaded · 11 waiting to activate ───── [Done] ┐
    │ ● 周报.docx — 192.168.1.5        Active (selected)            │
    │ ○ 文档 · 阅读  — example.com    Loads when opened   [Open]   │
    │ ◌ 新标签页                       New tab when opened [Open]   │
    │ ✕ 崩溃页 — app.example           Content process crashed [Open]│
    └────────────────────────────────────────────────────────────────┘
    ```
  - AX `tabs.lifecycle.sheet`、`tabs.lifecycle.row.<id>`、`tabs.lifecycle.activate.<id>`、`tabs.lifecycle.close`；新文案三语入 `Localizable.xcstrings`；快照 fixture `tablifecycle`（固定 6 行，数据在 init 备好，可离屏拍）。
- 兼容/边界：无持久字段/无同步域变更；不改变 `apply(session:)` 懒建、挂起阈值、内存清理、会话文件格式；激活走既有 `restoreSuspendedState`（不回灌活视图 `interactionState`）；不显示/导出 `sessionState` 字节或页面内容；无 URL/状态时如实显示 `waitingNewTab`；不承诺每个等待标签一定能加载。

**实现拆解**：① Core + harness；② `TabManager.lifecycleReport()` 仅属性；③ `/tabs/lifecycle` + 文档；④ Sheet + Overview 胶囊 + Window 菜单入口 + 三语/AX + 快照；⑤ `tests/tab-lifecycle-e2e.py` + `tests/targeted.json` 的 `tab-lifecycle`；⑥ 回归 `tab-restore-safety`、`tab-restore-forward`、`split-pair-restore`、`session-recovery`、`tab-group-persistence`。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 7 阶段真值表（crashed 优先、suspended/无 live 分 savedState/URL/blank、selected/loading 分 active/background）；计数恒等；顺序/ID 稳定；重复 ID 防御；bridgeJSON 无 `interactionState` 字节 |
| E2E（`tab-lifecycle-e2e.py` ≥12） | 多标签打开后 `/tabs/lifecycle` 与 `/state` 顺序一致、selected active；`/tabs/suspend` 非选中标签后显示 `waitingActivation`/`hasSavedState`，读取报告前后 `lazyWebViews.unexpected`/`skeletonRebuilds` 不增；`/switch-tab` 激活后阶段变 active/loaded；干净退出同 dataDir 重启（`POST /app/quit` + `tools/launch-hermetic.sh <dataDir>`，只重启开发实例）：选中 active、其余恢复标签 `hasLiveWebView=false`/`waitingActivation`、空白新标签 `waitingNewTab`，读取报告零懒建，Open 后加载；`tablifecycle` 快照可见；不占前台/不请求系统授权 |
| 回归 | `tab-restore-safety`（30 轮零崩溃/零意外建）、`tab-restore-forward`、`split-pair-restore`、`session-recovery`、`tab-group-persistence`、`run.sh` |

**边界/不宣称**：不改变懒建与挂起产品决策；不保证网络/登录/源状态一定能恢复；崩溃状态只读现有布尔，不新造检测/自动重载；不新增“全部激活”。

## 2. ② A-02 记忆来源、档案与站点可追溯（P1 · Agent）

**用户场景**：用户在记忆面板看到一条偏好/站点习惯，想知道它是手动加的、Agent 从哪次会话学的、属于哪个浏览器档案、只对哪个站点生效；切换档案/站点后想明白为什么另一条不见了；想纠正范围而不是删了重建；同时摘要列表混入别的档案。

**现状依据（PARTIAL）**：`MemoryFact` 有 `scope/source/profileID/pending/usage` 等（`MemoryModels.swift:17-49`），`source` 仅为会话标题快照；`addFact` 接收 `source/profileID`（`AgentMemoryStore.swift:105-134`）；自动抽取传标题不传 conversationID（`AgentSessionStore.swift:5402-5413`、`MemoryExtractor.swift:15-85`）；`remember` 写 `"agent-tool"`、教训写 `"lesson"`、手动添加固定 `scope:"global"` 且无来源（`AgentMemoryView.swift:690-698`、`BrowserToolProvider+DOMTools.swift:2824`、`AgentSessionStore.swift:5116`）；`AgentMemoryView.factRowInner` 展示来源/`Only on` 但不显示档案、不可跳原会话、无范围纠正（`:595-655`）；`summariesSection` 直接遍历全部 `memory.archive.summaries`（`:705-706`），而 header 计数用 `MemoryProfileCore.visibleSummaries`（`:57-59`）——**代码确认的跨档案摘要混显缺口**。桥 `memorySnapshot`（`AutomationServer+AgentData.swift:971-985`）不输出 source/origin/会话 ID/档案名；`/memory/facts/update` 只能改正文。已有隔离/遗忘/冲突机制（`MemoryWriteCore.swift:24-99`、`MemoryScopeCore.swift`、`MemoryProfileCore.swift`）不重造。

**设计契约**：
- 新增 Foundation-only `Features/Agent/Memory/MemoryProvenanceCore.swift`（进 harness）：
  - `Origin: String { user, conversation, agentTool = "agent-tool", feedback, import, unknown }`；`deriveOrigin(explicit:source:)`：显式合法码优先；旧 `"lesson"`→feedback、`"agent-tool"`→agentTool、非空其他 source→conversation（无 ID 的旧标题）、nil/空→unknown（显示“来源未记录”，不冒认手动）；手动新写显式 user。
  - `Activation: String { active, otherProfile, otherSite, siteDisabled, pendingReview, unknown }`：用现有 `MemoryProfileCore`/`MemoryScopeCore` 匹配规则映射“为什么当前不注入”（当前/别的档案、当前/别的站点、站点记忆关闭、待复核），Core 不复制第二套匹配实现。
  - `ScopeMoveError { invalidScope, unchanged, factMissing }`；`normalizedMove(current:target:)` 用现有归一化函数，仅允许 global 或合法 host，空/含路径空白非法；未指定明确目标→unchanged；**不自动 global**。
- 模型增量（Optional + 手写 `decodeIfPresent`）：`MemoryFact.origin: String?`、`MemoryFact.sourceConversationID: UUID?`；保留 `source` 旧标题快照。所有旧数据缺键 nil 正常解码，不改注入/召回/遗忘/去重/同步域。
- 写入路径：`addFact(..., origin:, sourceConversationID:)` 默认 nil 兼容旧调用；抽取调用传 `origin:"conversation"`、`sourceConversationID: conversationId`、`source: title`；`remember` 传 agent-tool；点踩/教训传 feedback；导入传 import；面板/桥手动添加传 user；`updateFactContent` 保留 provenance；冲突 `resolveConflict`/`resolveReview` 透传新事实来源，merge 继承新文本来源、旧条保留各自字段。
- Store 方法：`setFactScope(id:to:) -> Result<String, ScopeMoveError>` 只改该 fact 的 scope/updatedAt，保持 profileID/来源；`updatedAt` 更新并落盘；不改删除墓碑语义；`AgentMemoryView.summariesSection` 改用 `MemoryProfileCore.visibleSummaries(..., profileID:)`。
- UI（`AgentMemoryView` + 新 `Features/Agent/MemoryScopeCorrectionSheet.swift`）：
  - header 显示 `Profile: Default/<name>`（AX `memory.profile.current`）；事实行显示：来源标签（`You added` / `From conversation “…”` / `Saved by Agent tool` / `Feedback lesson` / `Imported` / `Source not recorded`）、档案名、`Global`/`Only on <host>`；`activation != active` 时显示一句原因（如站点记忆已关闭/仅其它档案/当前站点不匹配）；若 `sourceConversationID` 存在且 `ConversationStore` 能查到属于当前档案的会话，显示 `Open Conversation`（AX `memory.source.open.<factID>`）经新 `onOpenConversation: (UUID)->Void` 回调走现有 `store.loadConversation(id)` 并返回主面板；找不到时显示“原会话不可用”，不显示可点假链接。
  - 每行保留编辑/删除，新增 `Change Scope…`（AX `memory.scope.change.<factID>`）打开 `MemoryScopeCorrectionSheet`：当前→目标（Global / Only on 当前标签 host；无 host 时 site 禁用），二次确认（提示“Global 会在该档案下所有站点注入；不会自动跨档案/自动升级”）；成功刷新，错误显示 `invalid-scope`/`scope-unchanged`/`fact-not-found`；不提供跨档案迁移。
  - 线框：
    ```
    记忆 · Profile: Work                                   [Open …]
    ┌──────────────────────────────────────────────────────────────┐
    │ 📌 偏好简洁回答 (preference)                                 │
    │ 来源：From conversation “周报整理”   [Open Conversation]     │
    │ 档案：Work · Global                                          │
    │ [Change Scope…] [Edit] [Delete]                              │
    ├──────────────────────────────────────────────────────────────┤
    │ 该站深色模式 (fact)                                          │
    │ 来源：Saved by Agent tool · 档案：Work · Only on github.com  │
    │ 当前站点不注入：站点记忆已关闭                               │
    └──────────────────────────────────────────────────────────────┘
    ```
  - 快照 fixture `memoryprovenance`（固定多种来源/档案/scope + 摘要过滤，数据 init 备好）与可选 `memoryscopecorrect`；新文案三语；AX ids。
- 桥/文档：`GET /memory` facts 增 `source/origin/sourceConversationID/profileName`；保留 `summaries` 数字兼容，另加 `summaryRefs:[{id,conversationID,profileID,profileName,title}]`（不输出摘要正文）；`POST /memory/facts/add` 接受可选 `source/origin/sourceConversationID`（origin 非法报 `invalid-origin`）；新增 `POST /memory/facts/scope {"id","scope"}` 返回 `{ok,id,scope}` 或 `code` 错误；`/memory/facts/update`、`/delete`、`/export` 保持；`ep()`/`docs/BRIDGE.md` 同步。

**实现拆解**：① Core + harness；② Optional 模型字段与 Store 透传/范围纠正/摘要过滤；③ 抽取/工具/反馈/导入/手动写入 provenance；④ UI 行/范围 Sheet/原会话回调/三语/AX/快照；⑤ 桥字段/新端点/文档；⑥ `tests/memory-provenance-e2e.py` + `targeted.json` 的 `memory-provenance`；⑦ 回归 `memory-profile`、`memory-scope` 及现有 memory 测试。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 旧 source→Origin 映射；scope move 合法/unchanged/非法 host/空拒绝，绝不自动升 global；Activation 与 Profile/Scope 规则一致；缺新键旧 MemoryFact JSON 解码；merge/编辑保留 provenance |
| E2E（`memory-provenance-e2e.py` ≥14） | 假模型分支返回抽取 JSON：对话抽取后 `/memory` 新事实 `origin=conversation`、`sourceConversationID` 指向当前会话、source 标题快照保留；手动/remember/反馈/导入来源码正确；Work 档案写站点 scope → 面板显示档案/站点/来源，切 Default 不可见；关闭站点记忆显示 activation 原因且 recall 排除；forget-site 预览/确认只删 site 事实、global 保留；显式 `/memory/facts/scope` 修改仅显式 target 生效、updatedAt 变，invalid/unchanged/fact-not-found 错误正确；两个档案摘要仅显示当前档案；旧事实无 origin 显示未记录；`memoryprovenance` 快照可见 |
| 回归 | `memory-profile`、`memory-scope`、相关 memory/harness、`run.sh` 静态门；不跑全量 agent-eval |

**边界/不宣称**：不建记忆审计账本/历史版本；不保存每次编辑前后文本；不自动判断事实真假（沿用近似冲突复核）；不做跨档案迁移；旧无来源事实不伪造来源；不改召回/遗忘/去重；桥不泄摘要正文。

## 3. ③ F-03 DPP 适配器健康原因与恢复指引（P1 · 融合/DPP）

**用户场景**：站点改版/登录墙后适配器被停用，设置页只显示 `autoDisabled` 与原始错误；用户不知道是站点 DOM 变了、需要登录、页面临时错误，还是自己可以重新启用。现状还会把登录墙/页面异常计入连续失败导致误停用。

**现状依据（PARTIAL）**：`DPPAdapterStore.Health` 只有 `lastSuccessAt/lastFailureAt/successCount/failureCount/lastError`（`DPPAdapterStore.swift:74-80`）；`reportFailure` 任何失败都增 `failureCounts`（`:93-106`），`softThreshold=3`、`hardThreshold=8`、`autoDisabled`；`reportSuccess` 清零（`:108-116`）；`health(of:)` 返回 `ok/suspect/autoDisabled`（`:135-141`）。唯一运行时上报在 `BrowserToolProvider+DOMTools.swift:1998-2004` 的 `reportAdapterOutcome(_ ok: Bool)`；`collectPage()` 的异常/空返回空数组（`:1955-1970`），单页路径在 `:2008` 用 `!items.isEmpty || view.empty != nil` 判定，登录墙探测却在 `:2033-2046` **之后**，所以登录墙、页面执行错误与真实结构失配全部混成失败。设置页 `adapterHealthSuffix`（`DPPSettingsSection.swift:265-287`）只追加 `health` 与截断 `lastError`；桥 `/dpp/adapters`（`AutomationServer.swift:2939-2961`）无 reason/guidance；已有 `DPPAdapterVerifier`、启停和成功清零机制。

**设计契约**：
- 新增 Foundation-only `Features/Agent/PageProtocol/DPPAdapterHealthCore.swift`（进 harness）：
  - `FailureKind: String { siteLayout="site-layout", loginRequired="login-required", pageError="page-error", legacyUnknown="legacy-unknown" }`；`Guidance: String { checkSiteChanges="check-site-changes", signInThenRetry="sign-in-then-retry", reloadPage="reload-or-check-connection", verifyThenReenable="verify-then-reenable", reenableToRetry="re-enable-to-retry" }`。
  - `classify(itemsCount:, explicitEmpty:, loginWall:, executionFailed:) -> Outcome`：有 items 或显式 empty marker 命中 → success；空且登录墙 → loginRequired；空且执行失败 → pageError；空且无其它信号 → siteLayout；无有效信号 → unknown。
  - `shouldCountTowardAutoDisable(_:)` 仅 `.siteLayout`；`status(consecutiveFailures:, autoDisabled:)` 维持 `ok/suspect/autoDisabled` 与 3/8 阈值；`nextFailure` 纯转移：`site-layout` 增 streak 且在 8 自动停用；`login-required`/`page-error` 只记录 last kind/counts/lastFailureAt，**不增 streak、不自动停用**；success 清 streak/lastKind/lastError/autoDisabled；manual clear 同；guidance 映射。
- Store 增量（Optional + `decodeIfPresent`）：`Health` 增 `lastFailureKind: String?`、`failureKinds: [String:Int]?`、`autoDisabledAt: Date?`；`failureCount` 继续序列化兼容（新语义=连续 site-layout 失配）；`reportFailure(adapterName:error:kind:)` 默认 `.siteLayout` 兼容旧调用；`reportSuccess`/`clearAutoDisabled` 更新；新增 `healthDetail(of:)` 返回 `Detail`（status/reason/guidance/count/threshold/autoDisabledAt）供 UI/桥，`health(of:)` 签名和返回值保持。**阈值不改**；旧记录无 kind 显示 `legacy-unknown`，不回溯改旧 `autoDisabled`/计数。
- 运行时接线（DOMTools）：`collectPage()` 返回 items + executionFailed 标志（不改变返回值/日志语义）；把单页/allPages 的 `reportAdapterOutcome` 放到空态标记与登录墙探测之后，按 Core 分类对 `warnings` 里的 `adapter: <name>` 逐条 `reportSuccess`/`reportFailure(kind:)`；paged/infinite 同 helper 汇总（任一项成功即 success；全空有执行失败→pageError；全空有登录信号→loginRequired；其余空→siteLayout）；**不改变 render 文案/emptyNote/登录提示/截断/输出顺序**，仅健康上报与原因。
- UI：新增 `Features/Agent/PageProtocol/DPPAdapterHealthBadge.swift`（纯渲染接收 `Detail`），在 `DPPSettingsSection.adapterRow` 副标题区展示原因与恢复指引（非 ok 时显示如 `Auto-disabled · site layout miss ×8` / `Suspect · login required`；`.help` 显示下一步）；保留既有 Toggle/Verify 按钮；AX `dpp.health.badge.<name>`/`dpp.health.reason.<name>`；快照 `dppadapterhealth`（固定输入离屏渲染）。不自动修复选择器/不自动升级适配包/不绕过审批。线框：
  ```
  DPP Protocol › Third-Party Adapters
  ┌─────────────────────────────────────────────────────────────────────┐
  │ my-site-adapter   example.com · [Auto-disabled · site layout ×8]     │
  │ 提示：Site structure changed. Verify on a matching tab, then        │
  │ re-enable to give it another chance.          [Toggle off] [Verify]  │
  ├─────────────────────────────────────────────────────────────────────┤
  │ news-adapter      news.example · Suspect · login required ×1        │
  │ 提示：Sign in on the site and retry.          [Toggle on]  [Verify]  │
  └─────────────────────────────────────────────────────────────────────┘
  ```
- 桥/文档：`GET /dpp/adapters` 每 adapter 增 `healthReason`、`lastFailureKind`、`failureKinds`、`consecutiveFailures`、`guidance`、`autoDisabledAt`；旧字段保持；DEBUG `POST /diag/dpp/adapter-fail` 接受可选 `kind`（合法码；旧 body 默认 site-layout）与 `reset`；`ep()`/`docs/BRIDGE.md` 同步。

**实现拆解**：① Core + harness（分类/计数/阈值/旧记录/指引）；② Health Optional 字段与 Store 转移/持久化/`healthDetail`；③ DOMTools 结果分类与上报顺序（保留输出）；④ Badge/设置页/三语/AX/快照；⑤ 桥字段/diag/文档；⑥ `tests/dpp-adapter-health-e2e.py` + `targeted.json` 的 `dpp-adapter-health`；⑦ 回归现有 DPP/Studio/抽取/工作流页面测试。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 分类真值表；仅 site-layout 计 streak/自动停用；3/8 阈值不变；login/page-error 不自动停用只记 reason；success/manual clear 清状态；旧 Health 缺键可解码；guidance 稳定 |
| E2E（`dpp-adapter-health-e2e.py` ≥13） | 安装测试适配器+假站点：匹配页抽取成功 ok；空结构页连续 3 次 suspect/`site-layout`/guidance，第 8 次 autoDisabled + autoDisabledAt；手动启用/验证成功清；登录墙页重复 8 次仅记录 `login-required`、不 autoDisabled；DEBUG `kind=page-error` 分类正确且不计停用；旧调用默认 site-layout；`/dpp/adapters` 字段齐全、不含页面正文；`dppadapterhealth` 快照可见 |
| 回归 | 现有 DPP 适配/Studio/抽取/下载规则/页面测试（按 `targeted.json` 名称）、`run.sh`；不改阈值/不新增权限 |

**边界/不宣称**：不自动修复或更新适配器；不把累计计数当页面任务正确率；`health(of:)` 及自动停用语义除“非结构原因不计入停用”外不改；旧停用记录不自动恢复；不存页面文本/选择器。

## 4. ④ W-03 从触发记录追到运行、审批与产物（P0 旗舰 · 自动化/跨 ②③⑦）

**用户场景**：一条定时任务/工作流/后台任务跑完、失败或等待审批后，用户从任务历史能看到“这次触发启动了哪个 job/链/工作流、哪一步等审批、最终产物在哪”；从 Job 详情也能反查上游触发。现在各 Store 各有 ID，中间缺共享关联，只能按标题/时间猜。

**现状依据（PARTIAL）**：`AgentScheduler.RunRecord`（`AgentScheduler.swift:726-757`）有 taskName/status/success/error/prompt/output/usage/origin，无 job/chain/workflow/conversation/trace 字段；三条出口分别调用 `JobChainRunner.start`（`:1204`）、`BackgroundAgentRunner.run`（`:1355-1376`）、`WorkflowScheduledRunner.run`（`:1559`）。`JobChainRun`（`JobChainRun.swift:6-48`）有 `startedJobIDs/stepArtifacts/conversationID` 但无触发来源/trace；`JobRecord`（`JobRecord.swift:8-137`）有 artifactURL/source/conversationID/retryOf/interrupted；`WorkflowRunRecord`（`Workflow.swift:243-253`）只有 trigger 字符串与结果/截图；`ResidentJobSpec`（`ResidentJobCore.swift:8-39`）只有 origin 枚举；通知深链已有 jobID（`ProactiveNotificationStore.swift:282-293`），`ArtifactIndex` 派生自 `JobRecord.artifactURL`，`UnknownRecoveryCore`/checkpoint 用 jobID。**缺口 = 共享关联键 + 只读关联器/展示，不是统一任务平台。**

**设计契约**：
- 新增 Foundation-only `Features/Jobs/RunTraceCore.swift`（进 harness）：
  - `Kind { scheduledRun, workflowRun, chain, job, approval, artifact }`；`Status { accepted, queued, running, paused, waitingApproval, waitingConfirmation, needsReview, succeeded, failed, cancelled, interrupted, missed, stopped, skipped, missing }`，状态不合并。
  - `Record`（归一化输入，带前缀 ID `run:/job:/chain:/workflow:/approval:/artifact:`、安全 title ≤120 字、traceID、时间、有限稳定 refs）；`Edge {from,to,relation}`（`started/step/awaiting-approval/needs-confirmation/produced/retry-of` 等）；`Trace {traceID,query,roots,nodes,edges,missing,truncated}` 与 `bridgeJSON`；`resolve(query:records:)` 按共享 traceID 分组，旧 nil 以查询对象自身为根，`startedJobIDs`/`retryOf`/artifact/checkpoint/unknown 显式边仍连接，缺引用生成 missing 节点，稳定排序，节点上限 64 并标 truncated。
  - 状态映射表：RunRecord delivered 且 success=nil → `accepted`（不是成功）；queued→queued；success true/status success→succeeded；false/failed→failed；missed→missed；skipped→skipped；Job queued/running/paused/needsApproval→waitingApproval/needsReview→needsReview/done→succeeded；failed+interrupted=true→`interrupted`（不混普通 failed）；cancelled→cancelled；chain running/finished/stopped→running/succeeded/stopped；workflow ok true/false→succeeded/failed；checkpoint `.needsApproval`→approval waitingApproval；`.unknown`/UnknownRecovery 未决→waitingConfirmation；引用记录缺失→missing（不猜）。
- **traceID 传播矩阵（每处可独立回退）**：
  | 入口 | 传播 | 落点 |
  |---|---|---|
  | 定时触发 | `RunRecord.traceID = runID`（重试沿用） | `RunRecord` |
  | 命令/链模板 | `BackgroundCommandStore.start(..., traceID: runID)`；`JobChainRunner.start(..., traceID: runID)` | `JobRecord`/`JobChainRun` |
  | 链步骤 | 子 job 继承 chain.traceID；`BackgroundCommandStore`/`OfficeBatchStore`/`ImageBatchEditStore`/`BackgroundAgentRunner` 接受 Optional traceID 并写 Job | 全链 job 同 traceID；显式 `startedJobIDs` 边 |
  | 后台 Agent | `AgentScheduler.startBackground` 传 runID → `BackgroundAgentRunner.run` → `JobStore.start`；Job 记录 `traceID` | 后台 Job / 审批 / 未知账本可经 jobID 挂上 |
  | 定时工作流 | `WorkflowScheduledRunner.run(..., traceID: runID)` → `WorkflowPlayer` → `WorkflowRunRecord.traceID` | Run ↔ Workflow run |
  | 手动/Webhook/工具工作流 | 无上游 runID 时以自身 runID 为根；webhook 保留 trigger="webhook" | 查询 workflowRunID 可查，不伪造上游 |
  | 手动/工具 Job、批量 | 未传 traceID 时默认自身 jobID；链子步骤继承链 traceID；`retryOf` 复制原 traceID | 任何 job 可作根，不同触发不误并 |
  | W-06/I-05 重试 | 新 Job `retryOf` 原 job 且复制 traceID | retry-of 边 + 同一 Trace |
- `RunTraceService.swift`（`@MainActor`）：只从 `AgentScheduler.runs`、`JobStore.allJobs`、`JobChainRunner` 快照、`WorkflowStore.runs`、checkpoint/UnknownRecovery 组装 `Record` 调 Core；不新读写文件、不加载 prompt/context/output/receipt/log。
- 桥：`GET /trace?runID=|jobID=|chainID=|workflowRunID=`（四选一；非法→`invalid-query`，无记录→`not-found`）返回 `ok,traceID,query,roots,nodes,edges,missing,truncated`；`/jobs`、`/jobs/chains`、`/agent/tasks/runs`、`/workflow/runs` 增补可选 `traceID`，旧字段不改名/类型；`ep()`/`docs/BRIDGE.md` 同步。
- UI：新增 `Features/Jobs/RunTraceSheet.swift`（只渲染 `Trace`）：树形缩进、Kind 图标/安全标题/状态胶囊（`.tint`/appAccent，禁用 `Color.accentColor`）、job 可开详情、artifact 可 Reveal、missing 明确标示；入口 `JobDetailView`（AX `jobs.trace`）、`AgentTaskRunsSheet` 每行（AX `task.run.trace.<runID>`）、`WorkflowRunSheet` 每行（AX `workflow.run.trace.<runID>`）；失败显示错误文案，不弹空白 sheet。快照 fixture `runtrace`（固定节点，数据 init 备好）；三语/AX。线框：
  ```
  ┌ Run Trace · 1a2b… ──────────────────────────────── [Done] ┐
  │ ● scheduledRun  nightly             accepted            │
  │   └─ ● job  Background: nightly     waiting approval    │
  │        ├─ ◆ approval  hand.raised   waiting approval    │
  │        └─ ▣ artifact  /tmp/report.md succeeded          │
  ├──────────────────────────────────────────────────────────┤
  │ [Open job] [Reveal artifact]                             │
  └──────────────────────────────────────────────────────────┘
  ```
- 兼容/边界：新字段全 Optional + `decodeIfPresent`；旧记录 nil 回退；不改 Job/Workflow 旧内容；`missing`/无来源明确；不显示 prompt/context/output/receipt/log/参数；`delivered` 不显示成功；不把实时会话里工具临时 job 无 traceID 的自动猜进来。

**实现拆解**：① Core+harness（状态表/旧回退/缺引用/截断/脱敏）；② Service 现有 Store 组装；③ traceID 字段与传播（JobStore/JobRecord、JobChainRun/Runner、BackgroundCommandStore、OfficeBatchStore、ImageBatchEditStore、BackgroundAgentRunner、AgentScheduler、Workflow 模型/Player/Runner/Webhook）；④ `/trace` 与列表 traceID + 文档；⑤ RunTraceSheet+三入口+三语/AX/快照；⑥ `tests/run-trace-e2e.py` + `targeted.json` 的 `run-trace`；⑦ 回归 `job-chain`、`task-run-history`、`task-triggers`、workflow/resident 相关项。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 状态真值表；nil traceID 旧回退与显式边；同 traceID 分组不串；missing/截断/稳定排序；bridgeJSON 无 prompt/context/output/receipt/参数 |
| E2E（`run-trace-e2e.py` ≥14） | 真实定时任务/命令链：runID→`/trace?runID=` 得链/步骤 job/产物；后台任务审批/未知 fixture 显示 waitingApproval/waitingConfirmation 独立；定时/手动工作流 run 可查；旧无 traceID job/chain 仍可查产物/retry；缺引用 missing；错误码；列表增补 traceID 兼容旧字段；`runtrace` 快照可见；无敏感字段 |
| 回归 | `job-chain`、`task-run-history`、`task-triggers`、workflow/resident 相关测试、`run.sh`；无同步盘路径 |

**边界/不宣称**：不保证实时会话内部无 traceID 的工具临时 job 自动归并；不从标题/时间猜；不新建事件库/运行平台；不承诺跨重启持续追踪消息/通知；不显示敏感正文。

## 5. ⑤ V-04 VideoPro 导出失败可定位、清理与局部重试（P1 · VideoPro）

**用户场景**：用户导出时间线/队列分段时失败，界面只有一条原始错误；不知道是素材不可读、空合成、编码器不可用、目标冲突还是写盘失败；失败/取消是否留下半截文件不确定；队列里只有某个分段失败却要整批重来，也没法只重试失败段。

**现状依据（PARTIAL）**：
- `VideoEditorStore.ExportState` 仅 `idle/running/done/failed(String)`（`VideoEditorStore.swift:145-150`），`export()`（`:3218-3285`）创建 Job 后调用 `VideoExportEngine.export`（预设）或 `Self.export`（AVAssetExportSession）；失败直接写 `error.localizedDescription` 到 `JobStore`/`exportState`；成功只看导出调用返回，**无输出回读**；`Self.export` 在导出前 `try? removeItem(destination)`（`:3450+`），可能直接删除既有目标；`resolveDestination` 生成不冲突文件名（`:3720-3733`）。`VideoExportEngine.export` 对取消会清理本次目标（`VideoExportEngine.swift:210-225`），但直接导出路径/队列失败清理与校验口径不统一。
- `VideoExportQueue`（`VideoExportQueue.swift:7-84`）按顺序串行导出，每项仅 `id/title/destination/state: String`；失败只把错误写 JobStore，不保留可重试的错误码/阶段/目标；无 retry API；`VideoProCommands.exportQueueOp`（`VideoProCommands.swift:2332-2347`）只支持 `list|cancel`；`export` action 的 `queue:true` 为每个分段入队（`:2298-2325`）；`/video/state` 只输出 `queue` 字符串数组（`VideoEditorStore.swift:3636`、`VideoProCommands.swift:724`）。
- UI：`MultiTrackEditorView.exportRow`（`MultiTrackEditorView.swift:1123-1230`）`.failed` 只显示一行红字，无重试/阶段/详细原因；导出队列无局部重试；`Phase 1` Job 台账 err 只有裸文案。
- 已有可复用：合成器 `VideoEditorStore.composed/buildComposition`、预设 `VideoExportPreset.clamped()`、文件导出引擎和取消清理基础、`JobStore` 的 `retryOf`/台账、`VideoProCommands` 桥命令。**不做**新编码器/HDR/嵌套/改动合成器一致性基线。

**设计契约**：
- 新增 Foundation-only `Features/VideoPro/VideoExportDiagnosisCore.swift`（进 harness）：
  - `Stage { prepare, compose, encode, write, verify }`。
  - `FailureCode`: `source-unreadable`, `composition-empty`, `encoder-unavailable`, `setup-failed`, `output-conflict`, `write-failed`, `stalled`, `verification-failed`, `cancelled`, `unknown`；`guidanceCode`: `fix-source`, `add-media`, `free-encoder`, `choose-new-path`, `check-disk-space`, `retry-export`, `inspect-output`, `retry-later`。
  - `Failure { code, stage, guidance, messageDetail? }`；`retryable`: 失败且非 `.cancelled` 为 true（重试安全，因为导出只写本次新文件；`guidance` 指示需先修复的条件）；取消单独状态不可重试。
  - 类型化原因映射（禁止从本地化字符串猜）：`MediaEditError.compositionEmpty`→`composition-empty`(compose)；`engineUnavailable`→`encoder-unavailable`(prepare)；`VideoExportEngine.Failure.setup`→`setup-failed`/`source-unreadable`（按准备上下文）；目标已存在/无法占位→`output-conflict`(prepare)；`CancellationError`→`cancelled`；`VideoExportVerification` 问题→`verification-failed`(verify)；其余→`write-failed`/`unknown`。
  - `Verification`: `Expectation { durationSeconds, hasVideo, hasAudio, renderSize? }`，`Observation { readable, fileSize, durationSeconds?, hasVideo, hasAudio, videoSize? }`，`IssueCode { output-unreadable, empty-output, duration-mismatch, missing-video-track, missing-audio-track, dimensions-mismatch }`；纯函数 `verify(expected:observed:, toleranceSeconds:)`（时长容差默认 max(0.35, 2 帧)，仅在 `hasVideo` 时要求视频轨、存在音频轨才要求音频；不通过即失败并删除本次临时输出）。
- Store/Queue 生命周期：
  - 统一 `VideoExportAttempt` 管线（直接导出与队列共用）：① 预检目标：目标已存在/是目录→`output-conflict`（不删除既有目标；导出只写新文件；默认路径由 `resolveDestination` 唯一生成，桥/命令传已存在路径直接拒绝）；② 创建尝试临时路径（同目录隐藏文件 `.<dest>.<jobID>.partial.<ext>` 或同卷临时路径）；③ 引擎写入临时路径（取消/异常只清理临时路径）；④ 成功后用 `AVURLAsset` 异步读取时长/轨道/自然尺寸并运行 `Verification`；不通过→`verification-failed`，删除临时路径，不产生目标；⑤ 校验通过→检查目标仍不存在→原子 `moveItem` 到目标；若目标突然出现→`output-conflict` + 删除临时；⑥ 仅此时 `JobStore.finish(.done, artifactURL: dest)`；失败/取消 `finish(.failed/.cancelled)` 且不碰既有目标，进程退出后无遗留临时（测试断言目录无 `.partial`）。
  - 直接导出 `VideoEditorStore.export()`：保留 `ExportState` 枚举旧值兼容，新增 `@Published private(set) var lastExportFailure: VideoExportDiagnosisCore.Failure?` 与 `lastExportPlan`（失败时的 project snapshot/preset/destination/range）；新增 `retryExport()` 用失败快照创建新 job 重新走统一管线（不自动重试；用户点击/命令才触发，避免无限重跑）。取消保持既有 `exportState = .idle` 行为，但记录 `cancelled` 诊断供 UI/桥。
  - `VideoExportQueue`：`Entry` 增 `state` 仍保持旧字符串兼容，另加结构字段 `errorCode/stage/guidance/retryable/attempts/retryOf/verified/progress`；私有 `payloads: [UUID: Payload]`（project snapshot、preset、destination、range）只在内存；`retry(jobID:) -> Result<UUID, VideoExportRetryError>` 仅对 failed 且 payload 存在的条目创建**新 job**（`retryOf` 原 job、继承 traceID），同 destination/range 接回队列末尾串行；已完成/运行中/取消/已重试/无 payload 返回稳定错误；**不重跑任何已完成段，不改其文件**；成功后 payload 移除；旧失败条目保留可审计，标 `retriedBy`。队列仍是内存态（崩溃重启后不可 retry，返回 `retry-unavailable`，不新增队列持久化）。
  - `VideoProCommands`：`exportqueue` 增 `op=retry`（参数 `job`）返回 `{ok,job,retryOf,destination}`；`list` 返回新字段；`export`/`exportsegments` 的 `queue:true` 继续走队列，各段独立失败信息；`export` 响应不破坏旧字段；`/video/state` 保留 `queue` 字符串数组，另加 `exportQueue` 结构化 eintries、`exportReport`（最近直接导出状态/错误码/stage/guidance/verified/目的地）；`/videopro/diag` 同步；`ep()`/`docs/BRIDGE.md` 更新。
  - DEBUG-only 导出门闩：`POST /diag/video-export/hold {"job":"<uuid>","release":false|true}`（在写入临时文件后、校验/落目标前等待；10s 自动释放；仅 DEBUG 自动化实例，不进 Agent 工具），用于确定性取消/清理 E2E；默认关闭。
- UI：`MultiTrackEditorView.exportRow` `.failed` 显示本地化失败类别/阶段摘要 + `Retry` 按钮（AX `video.export.retry`，仅 `lastExportFailure.retryable`），`.help` 显示指引；成功导出 `.done` 可保留既有 Reveal/Play；`VideoExportStatusView` 小视图复用于 export row 与快照 `videoexportfailure`（固定失败码/阶段/重试按钮，离屏可拍）。队列失败可通过 `/video/state`/`/video/edit` 检查与重试，必要时 Jobs 详情显示 job 错误（不生造新大队列面板）。三语入 `Localizable.xcstrings`；AX `video.export.failure`/`video.export.retry`/`video.export.retryHelp`。线框：
  ```
  ┌ Export Timeline [Export Timeline] ──────────────────────────────────┐
  │ ✕ Export failed · write failed (during encode)                      │
  │   Guidance: Check disk space, then retry this export.               │
  │   [Retry failed export]   Output: /Users/…/timeline.mp4             │
  └─────────────────────────────────────────────────────────────────────┘
  ```

**实现拆解**：① Core + harness（失败码/阶段/指引/验证问题码/容差与轨道规则）；② 统一尝试管线（临时文件→验证→原子落盘→取消/失败清理）接入 `VideoEditorStore` 与 `VideoExportQueue`；③ 类型化错误在引擎/Store 的传递（不解析文案）；④ `retryExport`/`VideoExportQueue.retry`/命令/state 桥字段/文档；⑤ UI 失败行/重试/三语/AX/快照 + DEBUG 门闩；⑥ `tests/video-export-diagnosis-e2e.py` + `targeted.json` 的 `video-export-diagnosis`；⑦ 回归 `video-pro`、`video-alpha-export`、`video-frame-export`、`video-animation-export`、`video-lut-export`、`video-mix-snapshots`、`video-preview-lifecycle`（按 `targeted.json` 实际名）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 每个错误因→code/stage/guidance/retryable；取消不可重试；目标冲突映射；Verification 每个 IssueCode（不可读/空/时长/缺视轨/缺音轨/尺寸）与容差边界；成功所有轨/时长符合判无问题 |
| E2E（`video-export-diagnosis-e2e.py` ≥14） | 正常时间线导出成功 → 输出可被 AVURLAsset 回读时长/轨/尺寸、无 `.partial` 残留、Job done/artifact 正确；空时间线导出 → `composition-empty`、无输出/无 partial、重试仍明确失败不崩溃；目标路径预先存在文件 → `output-conflict`、既有文件字节不变、无 partial；该冲突修复（删冲突文件）后 `exportqueue op=retry` 创建新 job 成功落目标，原 job 保留；队列两段中一段失败/取消 → 另一完成段文件不变/不重跑，重试仅失败段；缺失源修复后 retry 成功或用缺失源稳定报 `source-unreadable`；DEBUG hold 运行中取消 → `.cancelled` 诊断、临时文件清除、目标不存在、Job cancelled；`/video/state` 与 `exportqueue list` 结构化字段齐全且旧 `queue` 字段仍存在；`videoexportfailure` 快照可见；无敏感内容/无残留临时 |
| 回归 | `video-pro`、`video-alpha-export`、`video-frame-export`、`video-animation-export`、`video-lut-export`、`video-mix-snapshots`、`video-preview-lifecycle`、`run.sh`；已成功的导出内容/画质不变，不改合成器 |

**边界/不宣称**：只覆盖时间线导出/预设/队列（动画 GIF/APNG、帧序列保留既有状态，不在本项全面改）；不保证 AVFoundation 不出现外部错误；不自动重试；不覆盖既有输出文件；临时文件同目录同名隐藏会清理；队列仅内存，重启不保留；不保存项目快照到磁盘；不宣称视频编码/HDR 能力增加。

## 6. ⑥ I-05 ImagePro 批量修图失败项补跑与输出回读（P1 · ImagePro）

**用户场景**：用户对文件夹批量套预设/缩放/转码/抠图，坏图、大图护栏、无主体、写盘失败后只看到一段错误清单；整批重跑会重做已成功图片；没有取消入口；也不知道写出文件是否真的可打开、尺寸/格式正确。用户需要“只补失败项、已完成保留、取消不丢成果、逐项回读、源文件不动”。

**现状依据（PARTIAL）**：
- `ImageBatchEditCore` 提供支持格式、目录扫描、输出唯一命名（`ImageBatchEditCore.swift:18-124`）；`ImageBatchEditStore.start/run`（`ImageBatchEditStore.swift:18-171`）创建 Job、输出 `Edited/`、逐项 `ImageTransforms.load`→管线渲染→长边缩放→可选 `ImageAICore.subjectMask/cutout`→`ImageTransforms.save`；失败只 append 内存 `failures: [String]`，最后写进 receipt/error；**无 manifest、无 task 句柄/`JobControl.cancel` 分支、无 retry API/UI、无保存后回读校验**（循环里只有 `Task.isCancelled` 检查但没有可触发它的 Store 任务取消入口，且 `JobControl.cancel` 只处理 command/BatchTool/media/export，无 `image-batch-edit`；`ImageBatchEditStore` 的 Job 失败仅 `"All edits failed"`）。
- 现有 `ImageBatchEXIFService` 已有自己的 manifest/`.bak`/回读 E2E（`ImageBatchEXIFService.swift`、`ImageBatchEXIFCore.swift`、`tests/image-batch-exif-e2e.py`）——**不在 I-05 重造或改动 EXIF 任务**；I-05 只针对批量修图/转码/抠图这条 `ImageBatchEditStore` 链路。
- 入口：Agent 工具 `batchEditImages`、桥/工具结果只返回 job id（`BrowserToolProvider+Jobs.swift:421-469`）；作业链 `imageBatch` 步骤（`JobChainRunner.swift:196`）；产物页“再加工图片”（`ArtifactsPanel.swift:243`）；Job 台账通用。**结论：补逐项 manifest + 取消/局部补跑 + 输出回读，不改渲染/抠图算法与输入扫描护栏。**

**设计契约**：
- 新增 Foundation-only `Features/ImagePro/ImageBatchEditManifestCore.swift`（进 harness；与现有 `ImageBatchEditCore` 独立但同域，不合并 EXIF manifest）：
  - `ItemState { pending, done, failed, cancelled, skipped }`；`ErrorCode { source-missing, large-image-limit, load-failed, cutout-no-subject, cutout-failed, render-failed, write-failed, verify-failed, cancelled, unknown }`。
  - `Operation`（非敏感、可持久供重试）：`format`, `quality: Double`, `longEdge: Int?`, `presetName: String?`, `filterRaw: String?`, `cutout: Bool`；不存像素/base64/任意字体等；`Item { id, sourceRelativePath, outputRelativePath?, state, errorCode?, attempts, checksum? no—不存源内容 }`；`Manifest { version=1, batchID, folder, outputDirName, operation, createdAt, updatedAt, items }`。
  - 路径校验：相对路径、标准化无 `..`、拒绝绝对路径/指向 folder 外；`uniqueOutputURL` 保持现有命名规则（`stem.format`/`-2`）并写回 manifest；`plan(files:)` 稳定按文件夹排序；`retryIndices(manifest)` 只返回 `.failed`；`mark` 单调 attempts；`summary` 计数守恒；`validate` 校验版本/路径/重复 ID/状态。
  - 回读校验 `verify(expectation:readback:)`：输出文件必须能被 `ImageTransforms.load`/ImageIO 解码成功、像素宽高与预期缩放规则一致（`longEdge` 不放大、短边取整规则一致）、格式与目标一致（jpeg/png/heic）、`cutout` 时 PNG 支持 alpha；失败记 `verify-failed` 并删除本次写出的目标，不删除既有成功输出。
- Store 改造（`ImageBatchEditStore`）：
  - 维护 `tasks: [UUID: Task]` + cancelled 集合；`start` 保留既有签名（可加 Optional `traceID` 供 W-03）并创建初始 `Edited/manifest.json`（先 `createDirectory`；已有 manifest 则原子备份 `.bak` 覆盖/或新输出目录唯一）；每处理完一项（done/failed/cancelled）更新 manifest：**原地写前先复制 `manifest.json.bak`，再原子写**；manifest 写失败则 Job failed `manifest-write-failed`，不宣称可恢复；失败项若已创建目标文件先删除本次目标（不碰源和之前 done 文件）。
  - 取消：循环开始前检查 `Task.isCancelled`/cancelled；`cancel(jobID:)` 通过 `JobControl.cancel` 对 `source=="image-batch-edit"` 分派；当前项可完成，剩余标 `.cancelled` 并写 manifest；Job `.cancelled`，receipt 保留完成数，已完成输出保留。
  - `retryFailed(jobID:) -> Result<UUID, CommandLaunchError>`：仅接受终态 `source=="image-batch-edit"` 且输出目录 manifest 有效；`retryIndices` 为空→`no-failed-items`；新 jobID `retryOf` 原 job、复制 traceID；只处理 `.failed` 项，复用 manifest.operation（不信任调用方改参数，防止静默变换已失败项的语义；若调用方需要不同参数走新 start）；同输出目录按唯一命名写入新文件，done 项不重读/不覆盖；每项写后回读校验；结束后更新 manifest 并汇总；不自动重试。
  - 取消/重试错误码：`invalid-job`、`not-image-batch`、`job-active`、`manifest-missing`、`manifest-invalid`、`no-failed-items`、`source-missing` 等；Job 失败信息不含图片内容/base64。
  - 桥：`POST /image/batch-edit/retry {"jobID"}` 返回 `{ok,jobID,retryOf,retried,kept}`；`GET /image/batch-edit/manifest?jobID=` 返回计数+items（相对路径/状态/错误码/attempts/输出相对路径；不返回像素）；现有 `batchEditImages` 工具文案提到可在失败时按 jobID 补跑（不新增工具名）；`/jobs/cancel` 自然可取消；`ep()`/`docs/BRIDGE.md` 更新。
  - UI：`JobDetailView` 对 `source=="image-batch-edit"` 且读到 manifest 时显示 `Edited N/M · K failed` 与 `Retry Failed (K)`（AX `jobs.imageBatch.retry`，仅终态且有 failed）；点击调用 store 并回显新 job id/错误；快照 fixture `imagebatchdetail`（固定摘要，离屏可拍）或复用 job detail 离屏；三语入 `Localizable.xcstrings`。Agent 工具/作业链仍只需 jobID，回执保持。线框：
    ```
    ┌ Image Batch Edit · /tmp/photos → Edited/ ───────── [Close] ┐
    │ Edited 8/10 images · 2 failed                              │
    │ Manifest: Edited/manifest.json (backup on rewrite)         │
    │ [Retry Failed (2)]   [Show Output]                         │
    └────────────────────────────────────────────────────────────┘
    ```
- 兼容/回退：旧批处理/旧输出目录无 manifest 正常跑新任务；旧 Job 无 manifest 不显示 Retry；渲染/抠图算法、支持扩展名、大图护栏、max 200/500 上限不变；manifest 仅新增输出文件，不改源、不覆盖已完成；`ImageBatchEditStore.start` 仅加 Optional traceID 默认值，向后兼容；与 ImageBatchEXIF/ImageBatchJobStore 不混。**不做通用批处理平台**：I-05 与 W-06 各自持有 manifest Core/Store（共同只守恢复不变式：源只读、done 不可变、cancel 保留已完成、retry 仅 failed、坏 manifest 拒绝），若第 0 天发现可无风险共享小工具再评估，不在同版抽大框架。

**实现拆解**：① `ImageBatchEditManifestCore.swift` + harness（路径/计划/状态/回读/重试/坏 manifest）；② `ImageBatchEditStore` manifest/任务取消/回读/retry/源只读清理；③ `JobControl.cancel` 分支 + `JobDetailView` 摘要/重试 + 三语/AX/快照；④ 桥两个端点 + 文档；⑤ `tests/image-batch-retry-e2e.py` + `targeted.json` 的 `image-batch-retry`；⑥ 回归 `imagepro`（`batchEditImages` 相关）、`image-alpha-trim`/`image-ora`/`image-crop` 等与 `run.sh`。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 路径越界/绝对/重复 ID 拒绝；plan 稳定排序；只选 failed 重试；cancel 保 done；回读尺寸/格式/alpha 规则；坏 manifest 校验失败；错误码稳定 |
| E2E（`image-batch-retry-e2e.py` ≥14） | 临时目录放正常 PNG/JPEG、大图/损坏图、无主体图（抠图模式）：start 后 `Edited/manifest.json` items/状态/回读计数正确、源文件 SHA/px 不变、done 输出可解码尺寸/格式正确；修复/替换失败源后 `POST /image/batch-edit/retry` 只处理 failed，done 输出 SHA/mtime 不变、新失败项输出出现、新 Job `retryOf` 正确、manifest `.bak` 存在且 done attempts 不变、重试后仍失败则保持 failed 不崩；无 failed 再 retry 返回 `no-failed-items`；坏 manifest/越界/非该源 Job 拒绝；DEBUG hold 或大文件使批处理停在首项后 `/jobs/cancel` → Job cancelled、已完成文件保留、剩余无输出、manifest 状态一致、源不变；`/image/batch-edit/manifest` 与实际文件一致；快照可见 |
| 回归 | `imagepro` 的 batchEditImages 相关、`image-alpha-trim`/`image-crop`/`image-ora` 等 ImagePro 核心回归、`run.sh`；不重测 EXIF 全套（除非共享代码改动） |

**边界/不宣称**：不支持 HEIC 解码失败之外的编解码修复；取消在文件边界生效（不硬杀图像处理）；不保留已写入失败项的旧版本；不处理 EXIF/隐私（已有独立 manifest）；不保证抠图质量；不保存图片数据到 manifest；不跨文件夹移动后自动修路径（缺源报 `source-missing`）。

## 7. ⑦ W-06 Office 批量转换只补失败项与协作取消（P1 · Office／同时补④批处理闭环）

**用户场景**：用户把文件夹几十份文档批量转 PDF/MD 等，中途某文件坏、转换器外部中断或用户想取消；现在无逐项 manifest，失败只在 receipt 字符串里；重跑要整批再转、可能覆盖/重做已完成文件，取消也没有入口。

**现状依据（PARTIAL）**：`OfficeBatchStore`（`Features/Jobs/OfficeBatchStore.swift:7-114`）扫描 `sourceExtensions`、建 `Converted`/`Converted-N`、逐个 `DocumentConvert.convert` 写新文件；失败只 append 内存 `failures:[String]`，结束时只写 Job receipt；无 `manifest.json`、无 task handle、无取消检查、无逐项结果。`JobControl.cancel`（`:7-47`）只认 command/BatchTool/batch-/download-/export-，不认 office-batch；`JobDetailView` Retry 只对 `kind == .command` 显示；`DocumentConvert.convert` 成功写新文件（`BrowserToolProvider+Jobs.swift:385-406`），桥/作业链/产物页通过 `OfficeBatchStore.start`（`AutomationServer.swift:2396`/`AutomationServer+Jobs.swift:190-205`、`JobChainRunner.swift:183`、`ArtifactsPanel.swift:231`）。**结论：缺逐项可恢复 manifest、取消与失败项局部补跑，不改转换器本身。**

**设计契约**：
- 新增 Foundation-only `Features/Jobs/OfficeBatchManifestCore.swift`（进 harness）：
  - `ItemState { pending, done, failed, cancelled, skipped }`；`ErrorCode`：`source-missing`, `read-failed`, `unsupported-format`, `conversion-failed`, `write-failed`, `cancelled`, `unknown`；批级：`no-inputs`, `output-create-failed`, `manifest-write-failed`, `manifest-invalid`。
  - `Manifest { version=1, batchID, folder, format, recursive, createdAt, updatedAt, items }`；`Item { id, sourceRelativePath, outputRelativePath?, state, errorCode?, attempts, lastAttemptAt? }`；路径必须是相对、标准化无 `..`、拒绝绝对路径；输出名沿用 `uniqueFile` 并写回 manifest；不存文件正文/秘密；`plan(files:)` 稳定排序；`retryIndices` 只返回 `.failed`；`summary` 计数守恒；`validate` 校验版本/路径/重复 ID/状态。
- Store 持久化/流程：
  - 初始建输出目录（`Converted`/`Converted-N`）后立即原子写 `manifest.json`（若已存在先 `.bak`）；每完成一项更新 manifest（覆盖前 `.bak` + 原子替换）；manifest 写失败把当前 Job 标 failed + `manifest-write-failed`，不假称可恢复；转换失败若 `DocumentConvert` 留下本次半成品，删除**本次创建的目标文件**；成功输出保留。
  - 取消：`tasks: [UUID: Task]` + cancelled 集；循环每文件开始前检查 `Task.isCancelled`/cancelled；当前文件可完成，剩余 `.pending` 标 `.cancelled` 写 manifest；Job `.cancelled` + `JobEventCenter.recordTerminal` 照旧，receipt 保留完成数；`JobControl.cancel` 增加 `source=="office-batch"` 分支；已写文件保留。
  - 重试 `retryFailed(jobID:)`：要求终态 `source=="office-batch"`、`artifactURL` 输出目录内 manifest 有效、存在 failed 项；新 jobID（`retryOf` 原 job、复制 traceID、保留 conversationID）；同输出目录只处理 `.failed` 项，按 unique 规则写新输出；done 项不重读/不改 mtime/不覆盖；manifest attempts 递增、updatedAt 更新；无 failed → `no-failed-items`；错误码见§8。
  - 原文件只读：不写源、不改扩展名/权限；manifest 与原输出目录独立。
- 桥：`POST /office/batch/retry {"jobID"}` → `{ok,jobID,retryOf,retried,kept}`；`GET /office/batch/manifest?jobID=` → 只读摘要/items（相对路径/状态/错误/尝试数，不读正文）；既有 `POST /office/batch` 返回 jobID 不变；`ep()`/`docs/BRIDGE.md` 同步；DEBUG-only 门闩 `POST /diag/office-batch/hold {"jobID","release":false|true}` 在首项完成后等待用于确定性取消（10s 自动释放，仅 DEBUG 自动化实例、不进工具名）。
- UI：`JobDetailView` 对 `source=="office-batch"` 读到 manifest 时显示 `Converted 3/5 · 2 failed` + `Retry Failed (2)`（AX `jobs.officeBatch.retry`，终态且有 failed 启用）；点击调用 store 并回显新 job id/错误；运行中现有 Cancel 走 `JobControl.cancel`；manifest 读取用 `@State`+`.task(id:)`，不在 body 同步读盘；快照 fixture（可选 `officebatchdetail`）离屏渲染固定摘要；三语入 `Localizable.xcstrings`。线框：
  ```
  ┌ Convert /tmp/docs → pdf ─────────────────────── [Cancel] ┐
  │ Converted 3/5 · 2 failed · output: Converted/            │
  │ Manifest: Converted/manifest.json (backup on rewrite)    │
  │ [Retry Failed (2)]   [Open output]                       │
  └──────────────────────────────────────────────────────────┘
  ```
- 兼容/回退：旧无 manifest 的输出目录正常显示/运行，不显示 Retry，桥返回 `manifest-missing`；`OfficeBatchStore.start` 加 Optional `traceID` 默认值兼容所有调用；不改 `DocumentConvert`/`sourceExtensions`/`Converted` 命名规则（重试冲突走既有 `uniqueFile` 后缀）；不做跨平台/云端；不保留已覆盖输出（默认不覆盖）。

**实现拆解**：① Core+harness；② `OfficeBatchStore` manifest/逐项更新/取消/回读/retry/失败清理/源只读；③ `JobControl.cancel` + `JobDetailView` 摘要/retry/三语/AX/快照；④ 桥两端点 + DEBUG 门闩 + 文档；⑤ `tests/office-batch-retry-e2e.py` + `targeted.json` 的 `office-batch-retry`；⑥ 回归 `job-chain`、`tool-batch`、`office-source-conflict`、docx/office 相关与 `run.sh`。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 路径/计划/重试选择/状态守恒/坏 manifest/取消状态；done 不可变；summary 计数 |
| E2E（`office-batch-retry-e2e.py` ≥14） | 放可转换 HTML/CSV 与损坏文件跑 `/office/batch`：manifest items/失败/输出准确、源 SHA 不变、输出可读；修复损坏文件后 `POST /office/batch/retry` 只处理 failed，done 输出 SHA/mtime 不变、新输出出现、新 Job `retryOf`、manifest `.bak` 存在；重复无 failed 返回 `no-failed-items`；活动/非 office/坏 manifest/越界拒绝；DEBUG hold 启动两文件→`/jobs/cancel`：首项保留、其余无半成品、Job cancelled、manifest 状态一致、源不变；`GET /office/batch/manifest` 与实际一致；快照可见 |
| 回归 | `job-chain`（officeBatch 步骤仍工作）、`tool-batch`（不改）、`office-source-conflict`、docx 转换相关、`run.sh`；无同步域/新工具 |

**边界/不宣称**：不改转换率/转换器能力；协作取消不杀当前单文件渲染；只重试 `.failed`，取消/未处理不自动拉回；不保证源目录移动后 retry 可用（报 source-missing）；manifest 不保存文件内容；不处理隐私/元数据清理。

## 8. 跨条目契约、错误码、兼容与文件地图

### 8.1 新增持久字段/文件一览（全部 Optional + `decodeIfPresent`）

| 条目 | 新增持久内容 | 旧数据/缺失时行为 |
|---|---|---|
| B-01 | 无 | 纯派生只读报告 |
| A-02 | `MemoryFact.origin: String?`、`sourceConversationID: UUID?` | nil 旧 source 映射/显示未记录；不迁移旧文件；不改同步域 |
| F-03 | `DPPAdapterStore.Health.lastFailureKind: String?`、`failureKinds: [String:Int]?`、`autoDisabledAt: Date?` | nil 显示 legacy-unknown；旧 autoDisabled/计数保持；阈值 3/8 不变 |
| W-03 | `RunRecord/JobRecord/JobChainRun/WorkflowRunRecord.traceID: UUID?` | nil 以查询对象自身为根，沿 `startedJobIDs`/`retryOf`/artifact 回退；不猜并 |
| V-04 | 无强制新持久（队列仍内存）；`JobRecord` 复用 `retryOf`；`JobStore` 可选 `traceID` 属 W-03 | 旧无新字段可解码；无队列跨重启承诺 |
| I-05 | 输出目录 `manifest.json`（version 1）+ `.bak`；Job `retryOf/traceID` 复用 | 旧输出无 manifest 不可 retry；旧批处理照常 |
| W-06 | 输出目录 `manifest.json`（version 1）+ `.bak`；Job `retryOf/traceID` 复用 | 旧输出无 manifest 不可 retry；旧 `/office/batch` 照常 |

### 8.2 稳定错误码/状态码

- 通用/桥：`invalid-query`、`not-found`、`no-window`、`invalid-job`、`job-active`、`retry-unavailable`、`job-not-found`、`job-not-failed`、`manifest-missing`、`manifest-invalid`、`no-failed-items`、`not-office-batch`、`not-image-batch`、`fact-not-found`、`invalid-scope`、`scope-unchanged`、`invalid-origin`。
- W-03 状态：`accepted/queued/running/paused/waitingApproval/waitingConfirmation/needsReview/succeeded/failed/cancelled/interrupted/missed/stopped/skipped/missing`。
- B-01 stage：`active/activeLoading/backgroundLoaded/backgroundLoading/waitingActivation/waitingNewTab/crashed`。
- F-03：failure kind `site-layout/login-required/page-error/legacy-unknown`；guidance `check-site-changes/sign-in-then-retry/reload-or-check-connection/verify-then-reenable/re-enable-to-retry`。
- V-04：failure codes `source-unreadable/composition-empty/encoder-unavailable/setup-failed/output-conflict/write-failed/stalled/verification-failed/cancelled/unknown`；verification issues `output-unreadable/empty-output/duration-mismatch/missing-video-track/missing-audio-track/dimensions-mismatch`；stages `prepare/compose/encode/write/verify`。
- I-05/W-06 item codes：`source-missing/read-failed/unsupported-format/large-image-limit/load-failed/cutout-no-subject/cutout-failed/render-failed/conversion-failed/write-failed/verify-failed/cancelled/unknown`；批级 `no-inputs/output-create-failed/manifest-write-failed/manifest-invalid`。
- 统一风格：稳定 kebab-case/枚举 raw；桥保留既有 `error` 文本兼容并新增 `code`/结构化字段；工具失败仍统一 `Error: ` 前缀（既有面）；状态不压成单一 isRunning/isFailed。

### 8.3 安全/敏感数据/兼容红线

- 不把秘密、cookie、页面正文、提示词、上下文、回执全文、工具参数、记忆正文、图像像素/base64、视频帧写进新桥字段/日志/manifest/快照；manifest 只保存相对文件名/状态/错误码/尝试数/非敏感操作摘要；V-04 不输出视频内容/项目文本；F-03 不存页面/选择器文本；B-01 不输出 `interactionState` 字节；A-02 桥不输出摘要正文。
- 所有新 key 三语（en/zh-Hans/zh-Hant）按 `Localizable.xcstrings` 规范维护；新增 UI 使用 `.tint`/appAccent，禁 `Color.accentColor`；`ForEach(indices)` 禁止（用 enumerated）；所有 `UserDefaults` 经 `AppPrefs.defaults`；无 `UserDefaults.standard`；无新私有 KVC。
- 新 Core 全部 Foundation-only 并加入 `tests/run.sh` SOURCES；JSONSerialization 标量 `.fragmentsAllowed`；写文件先 `.bak`（V-04 尝试临时文件先校验再原子落盘；I-05/W-06 manifest 更新先 `.bak`；源文件只读）。
- 发版节奏：每项独立 commit、先 harness 后集中 Debug build + 定向 E2E/回归；不并发 xcodebuild/clean；发版仍只在用户说「发」后走 release-gates/release.sh（本地稳定签名双架构）。

### 8.4 文件地图（预计改动）

| 条目 | 新增文件 | 修改文件（主要） | 测试/文档 |
|---|---|---|---|
| B-01 | `Features/Tabs/TabLifecycleCore.swift`、`TabLifecycleSheet.swift` | `TabManager.swift`、`TabOverviewView.swift`、`ContentView.swift`/Window 菜单、`AutomationServer.swift`、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/tab-lifecycle-e2e.py`、`docs/BRIDGE.md`、`docs/AGENT-HISTORY.md` |
| A-02 | `Features/Agent/Memory/MemoryProvenanceCore.swift`、`Features/Agent/MemoryScopeCorrectionSheet.swift` | `MemoryModels.swift`、`AgentMemoryStore.swift`、`MemoryExtractor.swift`、`AgentSessionStore.swift`、`BrowserToolProvider+DOMTools.swift`、`AgentPanel.swift`、`AgentMemoryView.swift`、`AutomationServer+AgentData.swift`、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/memory-provenance-e2e.py`、`docs/BRIDGE.md`、`docs/AGENT-HISTORY.md` |
| F-03 | `Features/Agent/PageProtocol/DPPAdapterHealthCore.swift`、`DPPAdapterHealthBadge.swift` | `DPPAdapterStore.swift`、`BrowserToolProvider+DOMTools.swift`、`DPPSettingsSection.swift`、`AutomationServer.swift`、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/dpp-adapter-health-e2e.py`、`docs/BRIDGE.md`、`docs/AGENT-HISTORY.md` |
| W-03 | `Features/Jobs/RunTraceCore.swift`、`RunTraceService.swift`、`RunTraceSheet.swift` | `JobRecord.swift`、`JobStore.swift`、`JobChainRun.swift`、`JobChainRunner.swift`、`BackgroundCommandStore.swift`、`BackgroundAgentRunner.swift`、`AgentScheduler.swift`、`Workflow.swift/.swift` 相关、`WorkflowPlayer.swift`、`WorkflowScheduledRunner.swift`、`WebhookTriggerServer.swift`、`WorkflowPanel.swift`、`AgentTasksView.swift`、`JobDetailView.swift`、`AutomationServer.swift`/`+Jobs.swift`、`Localizable.xcstrings`（另 W-06/I-05 接 traceID） | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/run-trace-e2e.py`、`docs/BRIDGE.md`、`docs/AGENT-HISTORY.md` |
| V-04 | `Features/VideoPro/VideoExportDiagnosisCore.swift`、`VideoExportVerification.swift`、`VideoExportFailureView.swift` | `VideoEditorStore.swift`、`VideoExportQueue.swift`、`VideoProCommands.swift`、`VideoExportEngine.swift`（类型化原因/临时路径支持）、`MultiTrackEditorView.swift`、`AutomationServer.swift`（state/diag/门闩）、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/video-export-diagnosis-e2e.py`、`docs/BRIDGE.md`、`docs/AGENT-HISTORY.md` |
| I-05 | `Features/ImagePro/ImageBatchEditManifestCore.swift` | `ImageBatchEditStore.swift`、`JobControl.swift`、`JobDetailView.swift`、`ImageBatchEditCore.swift`（仅必要时辅助）、`AutomationServer.swift`/`+Jobs.swift`、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/image-batch-retry-e2e.py`、`docs/BRIDGE.md`、`docs/AGENT-HISTORY.md` |
| W-06 | `Features/Jobs/OfficeBatchManifestCore.swift` | `OfficeBatchStore.swift`、`JobControl.swift`、`JobDetailView.swift`、`AutomationServer.swift`/`+Jobs.swift`、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/office-batch-retry-e2e.py`、`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`、`docs/AGENT-HISTORY.md` |

### 8.5 风险登记与回退矩阵

| 风险 | 概率/影响 | 触发/检测 | 缓解 | 回退 |
|---|---|---|---|---|
| 新 Optional 字段破坏旧解码/同步 | 中/高 | 旧 Run/Job/Chain/Workflow/Memory/Health 解码/同步测试失败 | 全部 Optional + 手写 `decodeIfPresent`；harness 旧 JSON 夹具；第 0 天核对 Codable | 去掉字段/端点/Sheet，不影响既有状态与已有数据 |
| W-03 误关联合并不同任务 | 中/高 | Trace 组出现无关 job 或按会话猜入 | 只按显式共享 traceID + 显式边；不按标题/时间/会话猜；缺引用 missing | 收紧为显式 job/chain/workflow 边；旧数据只显示有证据节点 |
| W-03 实时会话工具临时 job 不在 Trace 内被误解 | 中/中 | 用户期望/文档写“所有运行全覆盖” | 文档/UI 明示边界；缺节点标 missing；不伪造 | 后续按需求扩传播，不加隐式推断 |
| V-04 临时文件/验证改动导致正常导出失败或残留 | 中/高 | 回归 video 导出失败/目录残留/时长/尺寸断言 | 统一尝试管线先临时后验证落盘；同卷原子 move；测试全路径残留扫描 | 保留失败分类/重试诊断，回归旧写入路径（但保留取消清理/不覆盖）；不交半项 |
| V-04 目标已存在行为变严格 | 中/中 | 既有调用覆盖已存在文件预期 | 第 0 天扫调用点/测试；默认 UI/命令新建路径；显式冲突提示；若需覆盖另设计确认，不在本项悄悄覆盖 | 恢复旧行为前必须保留既有目标不丢（先 `.bak` 或新文件）；默认建议拒绝覆盖 |
| V-04 回读 AVURLAsset 维度/时长与预期口径误差 | 中/中 | 正常导出被 verification 误杀 | 固定容差（≥0.35s 或 2 帧）、尺寸仅比较已知 renderSize/正值；先测多种预设/纯音频/透明画布；必要时只验证轨/时长/可读 | 降级仅校验可读/轨道存在，记录 dimensions warning；不把未验证当成功 |
| F-03 上报重排改变工具输出/登录提示 | 中/高 | 抽取回归/登录墙文案断言失败 | 只移动/补充健康上报；render/emptyNote 文本与顺序不变；harness/回归对比 | 先恢复旧计数口径只显示原因；阈值与自动停用恢复旧行为，保留原因展示 |
| F-03 旧健康记录被误重启用 | 中/中 | 旧 autoDisabled 消失/自动启用 | 新键 Optional，旧 disabled/autoDisabled 原样保留；只有显式启用/验证成功/成功抽取清 | 不迁移不自动启用；读失败也不启用 |
| A-02 旧事实/摘要出现跨档案或伪造来源 | 中/中 | 旧解码失败、摘要混显、来源误标 | 新键 Optional；旧 nil→unknown；摘要用 visibleSummaries；来源链接校验会话档案匹配 | 隐藏来源会话链接只留标签；移除 scope 纠正入口，保留只读显示 |
| A-02 范围纠正误升 global | 低/高 | 未显式 target/未确认即 global | 仅显式接口+二次确认；unchanged 不写盘；不自动升；测试覆盖 | 移除纠正端点/Sheet；scope 数据不变 |
| I-05/W-06 manifest 写坏/取消竞态/覆盖已完成 | 中/高 | manifest 半截、done SHA/mtime 变、取消后仍写、源被改、半成品残留 | 初始+逐项原子写 `.bak`；done 不可变；取消只在文件边界；清本次失败目标；路径校验；E2E SHA/mtime/目录残留断言 | 隐藏 Retry/移除端点；旧批处理照常，manifest 是额外 JSON 可忽略；先保证不破坏旧流程 |
| I-05/W-06 取消时单文件无法中断 | 中/低 | 取消延迟到当前文件完成 | 协作式边界明示，不承诺硬杀当前单文件；DEBUG hold 确定性测取消后不启动下一项 | 若转换卡死另设超时，不扩大本项承诺 |
| B-01 读状态意外创建懒建 WebView | 中/高 | `/tabs/lifecycle`/Sheet 后 `lazyWebViews.unexpected` 增长 | 仅非创建属性；禁止 `browser.webView`/`pageProtocol`；E2E 前后计数；Core 纯函数 | 移除 UI/桥只留 Core+harness 或回退 `/state` |
| B-01 E2E 重启不稳定 | 中/中 | 重启后桥不可达/会话未恢复/误碰安装版 | 仅 `POST /app/quit` + `launch-hermetic.sh <dataDir>` 重启开发实例；`guard_single_dev_instance`；失败看日志复测；测试独立 | 降级为 `/tabs/suspend` 路径 + 现有 `tab-restore-safety` 回归，不冒充重启覆盖 |
| 通用：本地化/路由/约定/构建回归 | 中/低 | `run.sh` 静态门失败/前台占用/构建竞争 | 三语同提交；`ep()`/BRIDGE 同步；后台全自动测试；harness 先行集中构建；发版构建期间不改仓库 | 修键/文档后补提交；跳过项单列；不在构建期间并发测试 |

## 9. 统一验证矩阵、性能预算与五维证据

| 条目 | Core harness 目标 | 定向 E2E（实际命名） | 回归/静态 | 性能预算 |
|---|---|---|---|---|
| B-01 | ≥10 检查：7 阶段真值表/计数/顺序/脱敏 | `tab-lifecycle` / `tests/tab-lifecycle-e2e.py` ≥12 | `tab-restore-safety`、`tab-restore-forward`、`split-pair-restore`、`session-recovery`、`tab-group-persistence`、`run.sh` | O(tabs≤100) 只读属性，目标 <1ms；零 WebView 创建；无磁盘 IO |
| A-02 | ≥12：旧来源映射/scope 移动/激活/旧 JSON | `memory-provenance` / `tests/memory-provenance-e2e.py` ≥14 | `memory-profile`、`memory-scope`、memory 相关、`run.sh` | 每条 O(1)；面板 O(facts≤200+摘要≤60)；无网络/无会话正文复制 |
| F-03 | ≥10：分类/阈值/非误停用/旧记录/指引 | `dpp-adapter-health` / `tests/dpp-adapter-health-e2e.py` ≥13 | 现有 DPP/Studio/抽取/登录提示/站点下载、`run.sh` | O(1) 分类；小偏好 JSON；不增页面探测（复用既有登录探测） |
| W-03 | ≥12：状态表/旧回退/边/缺引用/截断/脱敏 | `run-trace` / `tests/run-trace-e2e.py` ≥14 | `job-chain`、`task-run-history`、`task-triggers`、workflow/resident 相关、`run.sh` | 现有内存记录 O(n)，≤64 节点，目标 <5ms；无新增磁盘读取 |
| V-04 | ≥12：错误码/阶段/指引/retryable/验证问题码/容差 | `video-export-diagnosis` / `tests/video-export-diagnosis-e2e.py` ≥14 | `video-pro`、`video-alpha-export`、`video-frame-export`、`video-animation-export`、`video-lut-export`、`video-mix-snapshots`、`video-preview-lifecycle`、`run.sh` | 分类/验证 O(1)+AVAsset 读 meta；验证不重编码；导出本身不变慢；无残留临时 |
| I-05 | ≥12：路径/计划/状态/重试/回读/坏 manifest | `image-batch-retry` / `tests/image-batch-retry-e2e.py` ≥14 | `imagepro` batchEditImages 相关、`image-alpha-trim`、`image-crop`、`image-ora`、`run.sh` | manifest ≤1KB/百项级，每项写/回读开销本地小；源只读；不新增并发框架 |
| W-06 | ≥12：路径/计划/状态/重试/坏 manifest/取消 | `office-batch-retry` / `tests/office-batch-retry-e2e.py` ≥14 | `job-chain`、`tool-batch`、`office-source-conflict`、docx/office 转换、`run.sh` | 同 I-05；取消在文件边界；不增转换器线程 |

**五维能力证据（声明/配置 → 执行接线 → 用户可见结果 → 持久化/重开 → 异常恢复）**：
- B-01：真值表/Core → `TabManager` 非创建属性 + 既有激活路径 → 胶囊/菜单/Sheet/桥 → 重启同 dataDir 会话恢复（无新持久字段） → 等待/空白/崩溃/缺失状态如实显示、零意外懒建、回归无崩溃。
- A-02：Origin/ScopeMove Core → 抽取/工具/反馈/导入/手动/冲突透传 + setFactScope + 摘要过滤 → 面板来源/档案/站点/激活原因/打开会话/范围确认 + 桥字段 → 旧 fact 缺键兼容、重开保留 → 缺会话/非法 host/未确认/旧无来源不伪造、不自动升 global。
- F-03：分类/阈值 Core → DOMTools 真实信号分类 + Store 状态转移 → Badge/设置页原因与指引 + `/dpp/adapters` → Health 偏好 Optional 持久化兼容 → 登录墙/页面异常不误停用、手动启用/验证成功恢复、旧记录保留。
- W-03：状态/关联 Core → 各触发/步骤/重试传 traceID + 既有 Store/账本显式边 → Trace Service + Sheet 三入口 + `/trace` → 旧记录 nil 回退/持久字段兼容 → 缺引用 missing/中断/等待确认与审批独立、不猜不重放、不泄正文。
- V-04：失败/验证 Core → 统一尝试临时文件→回读→原子落盘；队列失败项新 job retry；状态桥 → export row 失败原因/重试 + `/video/state`/`exportqueue` → 任务/输出读回、无 partial 残留 → 空合成/冲突/缺失源/取消/验证失败清理且既有目标不动、完成段不重跑。
- I-05：Manifest/路径/回读 Core → ImageBatchEditStore 逐项 manifest/.bak/取消/重试/回读 → JobDetail 摘要/Retry + `/image/batch-edit/*` → 输出目录 manifest 重开可读、旧无 manifest 兼容 → 坏源/大图/无主体/写失败/取消/坏 manifest 安全处理、源与 done 不变。
- W-06：Manifest/路径 Core → OfficeBatchStore 逐项 manifest/.bak/取消/重试/源只读 → JobDetail 摘要/Retry + `/office/batch/*` → 输出目录 manifest 重开可读、旧调用兼容 → 损坏输入/写失败/取消/坏 manifest/越界拒绝、done 与源不变。

**验证规则**：每项只跑自身 harness + 定向 E2E + 相关回归，不每次跑全量 190/agent-eval；所有测试自动、后台、封闭实例、环境跳过单列（`env_guard`/退出码 3 不算通过也不算失败）；不请求用户点允许/守窗口、不触安装版、不污染用户偏好/钥匙串/窗口；假端点/临时目录按脚本记录清理；不并发 xcodebuild/clean/其他测试。

## 10. 批次、依赖与第 0 天 Go/No-Go

| 阶段 | 内容 | 依赖/并行 | 出口 |
|---|---|---|---|
| 0（先做） | 按本稿 §0 默认决策复核源码/夹具；七项各自最小取证与 Go/No-Go（见下） | 只读/临时脚本，不改产品 | 每项 Go/No-Go；No-Go 项按裁剪顺序移除或缩小，不交只有入口的半项 |
| A | **W-03（P0）**：Core/Service → traceID 传播/Store → 桥/UI/快照 → E2E/回归 | 独立，先做；W-06/I-05/V-04 可消费 retryOf/traceID | harness + `run-trace` + 回归 + Debug 构建 |
| B | **V-04**：Core/验证 → 统一尝试/队列 retry → 桥/UI/门闩 → E2E/回归 | 独立；触达导出引擎加回归 | harness + `video-export-diagnosis` + 回归 + Debug 构建 |
| C | **B-01**：Core/报告 → 桥 → Sheet/入口/快照 → E2E（含受控重启）/回归 | 独立；触达标签/恢复按规范回归 | harness + `tab-lifecycle` + 恢复回归 + Debug 构建 |
| D | **A-02**：Core/字段/Store → 写入路径 → UI/桥 → E2E/回归 | 独立 | harness + `memory-provenance` + 回归 + Debug 构建 |
| E | **F-03**：Core/Store → DOMTools 分类 → UI/桥/DEBUG → E2E/回归 | 独立；触达页面抽取回归 | harness + `dpp-adapter-health` + 回归 + Debug 构建 |
| F | **I-05**：Manifest Core → Store/manifest/取消/回读/retry → UI/桥 → E2E/回归 | 独立；与 W-06 仅共享不变式，不强行抽框架 | harness + `image-batch-retry` + 回归 + Debug 构建 |
| G | **W-06**：Manifest Core → OfficeBatchStore → JobControl/UI/桥/门闩 → E2E/回归 | 独立（可与 F 对调顺序） | harness + `office-batch-retry` + 回归 + Debug 构建 |
| 收口 | 七项全绿后按版本规范收口：`CHANGELOG.md [Unreleased]`、`AGENT-HISTORY`、规划稿实际记录、What's New/三语/文档/分析报告回链只在收口时更新；只有用户说「发」才走发版闸门 | — | harness 全绿 + Debug 构建零警告 + 清理；未发版 |

**第 0 天 Go/No-Go 具体项**：
1. **B-01**：干净封闭实例恢复 3 标签，确认非选中 `isSuspended=true/hasLiveWebView=false/savedState` 有值；读取所有候选属性前后 `lazyWebViews.unexpected` 不增；受控重启 E2E 可复用 dataDir；不满足则退回挂起路径 + 回归，不交无验证入口。
2. **A-02**：核对 `MemoryFact`/`ConversationSummary` 编解码/同步负载与 `MemoryExtractor` 调用链；确认摘要过滤缺口与会话回调可行；缺字段旧 JSON 可解；不满足则只做只读展示/桥，不动会话核心。
3. **F-03**：假站点验证当前成功/空页/登录墙/执行异常的信号路径与上报顺序；确认移动上报不改变 render/emptyNote/登录提示；确认旧 Health 偏好可读；若现有测试明确断言“登录墙计入停用”，更新口径并记录行为差异。
4. **W-03**：用现有定时任务/作业链/工作流路径导出一次记录核对缺失字段；确认四类 Store 增 Optional `traceID` 不破坏编码/同步/测试；确认 `JobChainRunner`/Store 默认参数向后兼容；若某 Store 自定义解码风险大，缩小到不落盘的只读关联并报告。
5. **V-04**：核对 `VideoEditorStore.export`、预设、`VideoExportEngine.export`、`VideoExportQueue`、`VideoProCommands` 的真实错误类型与目标路径规则；确认临时→回读→move 能在无 Rosetta/16GB 环境正常导出；确认目标冲突是否影响现有调用/测试（必要时默认保持唯一路径/允许显式覆盖策略由计划确认）；纯音频/透明画布/ProRes 预设回读口径先测；不通过则缩小为分类+清理+队列失败重试（不带回读强校验并如实记录）。
6. **I-05**：跑现有 `batchEditImages` 工具/链路径确认 Job/source/输出命名/失败项；核对取消可能、manifest 位置、回读 API（`ImageTransforms.load`）与 `JobControl` 分派；确认 `Edited` 目录已有旧用户数据时不覆盖/回退；不满足则不交局部重试。
7. **W-06**：用坏/好文件跑 `/office/batch` 确认失败是否留半成品与输出命名；确认 manifest/取消门闩可安全接入；不满足则调整清理/测试判据，不删减源只读/已完成保护。

## 11. DoR / DoD 与检查清单

**DoR（进入实施）**：用户确认范围/默认决策（或说「按默认开始」）；七项第 0 天 Go/No-Go 有记录；工作树干净、基线明确；已按当前 `main` 重新核对文件/API/测试名；不新增同步域/Agent 工具名；不并发构建。

**DoD（每项独立）**：
- Core 进 `tests/run.sh` SOURCES 且 harness 覆盖真值表/旧数据/边界；定向 E2E 落地 `tests/targeted.json` 且实际通过并记录数字；相关回归通过。
- 新/改 UI 三语进 `Localizable.xcstrings` 无死键/格式串问题；AX id/快照 fixture 可离屏拍（若新增）；`Color.accentColor`/`ForEach(indices)`/`UserDefaults.standard`/`MenuBarExtra`/直接 terminate 等红线零违规。
- 新桥端点/字段 `ep()` 描述、`docs/BRIDGE.md` 与 `tests/check-routes.py` 同步；错误码稳定；无敏感值/正文/像素入桥/快照/日志。
- 新持久字段 Optional + `decodeIfPresent`；manifest 写 `.bak`；导出/转换安全新文件；测试自动封闭后台、跳过单列；清理临时目录/假端点/隔离偏好域；不触碰安装版、不污染用户数据。
- 最终 Debug clean build 零 warning/error；实现中按版本规范更新 `docs/ROADMAP-0.9.33-PLAN.md` 实际记录，收口更新 `docs/AGENT-HISTORY.md`、`CHANGELOG.md [Unreleased]`、What's New 等（仅发版时才冻结版本号/website）。

**开发节奏**：Core/harness 先行；每项集中改 Store/少量 UI 后一次 Debug 构建 + 定向/回归；不与双架构 Release/`clean` 并发；发版构建期间不改仓库/切分支/跑测试（先放 `/tmp` 草稿）；清理隔离偏好域并核对用户偏好 `aiActiveProfileID` 不变。

## 12. 后续迭代路线与逐步完善清单（合理项不丢）

> **原则**：分析报告里的合理候选不会被“本版没选”丢弃，也不照单全收；全部保留在候补池按真实场景、代码证据、样本/门槛逐步纳入后续迭代。每版收口时回看本清单与 `docs/ROADMAP-BACKLOG.md`，更新状态/证据链接；有真实需求且通过第 0 天验证的项提升到下一版，仍缺样本的项维持候选或独立 spike。

### 12.1 后续分批建议（相对阶段，不预占版本号）

| 建议批次 | 主题/目标 | 合理候选（来自分析报告/候补池） | 进入条件与第一份可评审交付 |
|---|---|---|---|
| **D1 解释与恢复补完** | 让已有机制可解释、失败可行动、上下文不断档 | ② **A-03** 压缩/归档连续性；② **A-04** 预算/成本未知显示；① **B-05** 同步失败下一步；③ **F-04** Studio 目标命中/匹配预览（只读预览残余，复用已有校验） | 每项先给出现状读码与一个失败/困惑样本；A-03 先有长会话重要约束样本且证明恢复不超预算；B-05 先复用 `DomainStatus` 分类不清协议；F-04 只加零写匹配预览，不直接执行动作 |
| **D2 产物保持与对象可信** | 继续把“成功导出 ≠ 完整保留”说清楚并回读 | ⑥ **I-03** 对象重编辑保持性矩阵（文字/形状/矢量蒙版/工程重开）；⑥ **I-04** 大图提示/位深峰值估算可信；⑦ **O-05** 办公兼容矩阵五维维护；⑦ **O-06** Markdown/白板产物保持（长表/中文/图像/分页回读）；① **B-06** 安装扩展前能力范围兼容提示（基于既有能力声明，不承诺完整 Chrome 生态）；⑤ **V-01** 预览/导出同位置抽帧采音证据随相关改动补 | I-03 先用最小含文字/形状/矢量蒙版工程记录“合成/规格/重编辑/重开”四层结果，不把有意烘焙当 bug；O-06 先以长表/中文/图片转换语料回读，区分预览与最终文件；I-04 不改 250MP 护栏，只记录 8/16bit、单/多层峰值误差；B-06 先复核已支持 API/能力声明与未知能力明示；O-05 触达格式即更新文档与样本 |
| **D3 自动化/研究/队列补强** | 自动化闭环向研究可信、队列边界扩展 | ④ **W-04** 队列接管边界可靠（仅在触达队列/租约时）；④ **W-05** 研究结果可核查（论断—来源—时间、失败来源显式）；② **A-06** 技能可复用且不过时（版本/权限/失败用例评估） | W-04 前提是出现真实队列/跨进程接管改动，先做双封闭进程租约/接管故障点矩阵；W-05 先复核现有 quote 契约与来源模型，区分抓取时间/事件时间；A-06 先选 1 个技能的版本/权限/失败用例，不按提示词长度评优 |
| **D4 独立 spike / 门槛项（不占常规主线）** | 先证明再建设，不把大改造混进小版本 | ⑤ **V-05** HDR/HLG；⑤ **V-06** 嵌套序列/总线；⑥ **I-06** RAW/CMYK/PatchMatch/超大图分块；⑦ **O-07** 50k 流式/公式引擎/自由白板；④ **W-07** 持久 Webhook 投递/幂等；③ **F-05** Studio 动作试跑；③ **F-06** 有限表达式/断点续跑 | 各自先交独立 spike 报告与用户样本/数据模型/平台或性能限制/失败回退/通过出口；未通过保持暂缓；F-05 必须等 F-04 完成且接入既有审批/副作用语义；W-07 需 W-01/02/03 稳定与真实断电/重启需求 |
| **持续轨道（随改动随交）** | 质量/文档/跨模块约束不另立大版本 | **R7** 领域路由拆分试点（随下次工作流/Agent 路由变更记录 2–3 次真实成本再决定是否扩展）；**R8** 活跃文档事实对齐（触达即更新并标来源）；**F1–F9** 登记/接线/效果五维、错误码与不泄密、接受≠完成、秘密生命周期、对象保持、结构/交互分开、集中度、证据质量、历史/活跃事实隔离 | 每次改动自检，随版本收口检查；不新建“大而全”重构；参考文档中的合理建议在候补池保留链接与状态，不因报告时间久而自动删除 |

### 12.2 逐项保留与暂缓理由（对应参考文档，辅助参考）

- **不丢、下批优先检查**：A-03、A-04、B-05、B-06、F-04、I-03、I-04、O-05、O-06、A-06。这些是对现有机制的真实补完，保留在 `ROADMAP-BACKLOG.md` 的候补状态；进入版本前仍须重新读码确认缺口与样本。
- **触达前提才做**：W-04（队列/租约触达）、F-05（依赖 F-04 + 审批/副作用设计）、F-06/W-07（持久/表达式需求与协议稳定）。
- **独立 spike 门槛**：V-05、V-06、I-06、O-07 维持各自报告门槛，不用一个“专业能力”大项捆绑。
- **持续随改动**：V-01（相关视频改动带预览/导出对照证据）、O-05（触达 Office 格式即更新 `OFFICE-SUPPORT`）、R7/R8/F1–F9。
- **本版已纳入**：B-01、A-02、F-03、W-03、V-04、I-05、W-06（分别见 §1–§7）；已交付的 V-02/O-03/O-04/I-02/B-03/A-01/F-02/W-02/B-02/O-02/I-01/V-03/O-01/B-04/A-05/F-01/W-01 等不重复立项。

### 12.3 本版可选轨与边界

- **参考文档用法重申**：`ANALYSIS-*`/`ROADMAP-BACKLOG.md` 只作规划辅助，候选表中的“MISSING/待核查”不是事实。每次取项先读取当前源码/桥/测试并用 `file:line` 复核；报告原文不改写，收口仅追加实际结果链接。
- **可选轨**：⑩ DPP 本版只做 F-03（协议/Studio schema/验证契约不变）；⑪ Website 发版日清单；⑫ Rust 本版无新增提取器/工具（`scripts/check-rust.sh` 仍随发版跑）。
- **后续迭代节奏**：优先安排有明确用户样本和可自动验证产物的小批（D1→D2）；每项独立提交、harness 先行、只跑改动相关定向与回归；不因“报告里写了”而跳过证据门槛，也不因本版未选而从候补池删除。

## 13. 实施前开放决策与检查记录

**建议默认（见 D1–D10；可直接按默认开工）**：
1. V-04 目标是新文件导出、目标存在即 `output-conflict` 不覆盖；如用户需要覆盖旧文件，请明确覆盖语义（建议另附 `.bak` 并显式确认），否则保持默认。
2. F-03 是否接受 `login-required`/`page-error` 不计入自动停用（仅记录原因/计数，3/8 阈值不变）？（推荐接受；若要完全保留旧计数行为，则只展示原因不改计数，需拍板。）
3. I-05 与 W-06 各自小 Core 还是抽共享小工具？（推荐各自小 Core，只共享恢复不变式；第 0 天若确认测试/逻辑几乎相同再评估小工具，不建平台。）
4. A-02 只做 scope 纠正不做跨档案迁移、B-01 入口为 Overview 胶囊 + Window 菜单，是否接受？（推荐接受。）
5. W-03 trace 只关联可显式传播的编排路径，实时会话工具临时 job 不自动推断，是否接受？（推荐接受；先闭合可验证链路。）

## 14. 实施记录（2026-12-17）

**七主题七项全部落地、各自独立提交**（`feat/v0.9.33`，本地未推送；未发版）：

| 项 | 主题 | 提交 | 主要产物 | 验收 |
|---|---|---|---|---|
| B-01 | ① 浏览器基础 | `452a620b` | `TabLifecycleCore`、`TabLifecycleSheet`、`GET /tabs/lifecycle`、Overview 胶囊/Window 菜单 | harness；`tab-lifecycle` **19/19**；`tab-restore-safety` 12/12、`tab-restore-forward` 16/16 |
| A-02 | ② Agent 基础 | `bf317aba` | `MemoryProvenanceCore`、`MemoryFact.origin/sourceConversationID`、`MemoryProvenanceView`、`MemoryScopeCorrectionSheet`、`POST /memory/facts/scope`、摘要按 profile | harness；`memory-provenance` **14/14**；`memory-scope` 9/9、`memory-profile` 20/20 |
| F-03 | ③ 融合/DPP | `1107a064` | `DPPAdapterHealthCore`、`DPPAdapterHealthBadge`、Health Optional 字段、`/dpp/adapters` 原因字段、DEBUG diag kind | harness；`dpp-adapter-health` **13/13**；`dpp-recovery` 9/9 |
| W-03 | ④ 自动化（P0） | `ba7b762c` | `RunTraceCore/Service/Sheet`、四类记录 Optional `traceID` 传播、`GET /trace`、三入口、列表 traceID、`runtrace` 快照 | harness；`run-trace` **27/27**；`job-chain`、`task-run-history` 13/13、`task-triggers` 31/31（锁屏跳过 3 项）、`workflow-failure` 12/12、`resident-unknown-recovery` 13/13、agent-eval E82 53/53 |
| V-04 | ⑤ VideoPro | `20d82225` | `VideoExportDiagnosisCore/VideoExportVerification/VideoExportQueue` 重写、`VideoExportFailureView`、统一临时→回读→原子落盘、队列 retry、exportReport、DEBUG hold、`videoexportfailure` 快照 | harness；`video-export-diagnosis` **19/19**；`video-alpha-export`/`video-frame-export`/`video-mix-snapshots`/`video-preview-lifecycle` 回归通过 |
| I-05 | ⑥ ImagePro | `77241814` | `ImageBatchEditManifestCore`、`Edited/manifest.json`+`.bak`、逐项回读、取消、`retryFailed`、`POST /image/batch-edit/retry`、`GET /image/batch-edit/manifest`、JobDetail/快照、DEBUG hold(`next`) | harness；`image-batch-retry` **20/20**；`image-crop`、`image-alpha-trim`、`image-ora` 回归通过 |
| W-06 | ⑦ 办公 | `6e378570` | `OfficeBatchManifestCore`、`Converted*/manifest.json`+`.bak`、取消、`retryFailed`、`POST /office/batch/retry`、`GET /office/batch/manifest`、JobDetail/快照、DEBUG hold(`next`)、`OFFICE-SUPPORT` | harness **8119/0**；`office-batch-retry` **18/18**；`office-source-conflict` 17/17；`job-chain` 核心链/E82 通过（manifest 断言更新） |

**实现偏差/补充（均不破范围守卫）**：
- V-04 额外在 `/video/state` 保留旧 `queue` 字符串数组并新增结构化 `exportQueue`/`exportReport`；`VideoExportQueue.retry` 返回稳定 `invalid-job/job-not-found/retry-unavailable`；直接 UI 预设导出改为 Downloads 唯一目标（不再选临时目录）。
- I-05 `Operation` 额外保存 Optional `adjustJSON`（非敏感数值，用于重试复用内联/预设解析后的参数，不存像素/base64）；W-06/I-05 的 DEBUG hold 支持 `next:true` 预挂下一任务与 `clear:true` 清理，消除 E2E 启动后设置门闩的竞争；两者各自小 Core/Store，未抽通用批处理框架。
- W-03 `RunTraceService` 未改持久化存储；`traceID` 字段仅为 Optional；`/trace` 节点 64 上限；敏感 refs 白名单过滤。
- 现有 `job-chain-e2e` 对 officeBatch 输出目录的断言已放宽为允许 `manifest.json`/`manifest.json.bak`（新 manifest 为预期输出）。
- 验证观察（环境/存量，不属本版改动）：`video-pro-e2e` 全量 201/202，唯一失败为「代理删除后预览回退原片」（未改动代理/预览路径）；`imagepro --section tools --allow-inactive` 39/40，唯一失败为合成事件裁剪框拖拽（`--allow-inactive` 前台依赖）；`job-chain` 界面退出菜单步骤在锁屏/无前台时偶发失败（核心链与 E82 均通过）。最终发版前按用户「发」再走完整发版闸门；本版单测/定向/回归通过不等同发版。

**最终本地验收**：`tests/run.sh` **8119/0**（含三语本地化、What's New 最新 0.9.33、约定/路由/定向登记静态闸门、纯逻辑单测）；Debug 构建 0 警告（clean 复验见收口记录）；未执行发版闸门/Release 双架构构建；无新同步域/无新 Agent 工具名/源文件与用户偏好未触碰。

### 14.1 发版记录（2026-12-17）

- 用户明确说「发」。`feat/v0.9.33`（`636292ea`）已 ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.33` 回执提交 **`d5b9880e`**（`releaseBuild=passed` 增量 Release 构建零警告、`smoke=passed` 48/48；harness/190/agentEval/perf 默认 skipped）。
- `scripts/release.sh 0.9.33` 从 main 创建并推送 `release/v0.9.33`，冻结提交 **`35672d0f`**（版本 0.9.33 / 构建 **674**；CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8119/0**（本地化 8492 键三语齐全、What's New 39 条最新 0.9.33、静态闸门全过）、`check-rust.sh`（fmt/clippy -D warnings/test）全过、闸门回执校验通过。
- `release-local.sh` 用稳定证书 `Desire Local Signing`（cert root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）完成双架构 Release 构建（arm64/x86_64 均 **0 警告**）、签名、打包、上传与回验：
  - arm64 `Desire-v0.9.33-macos-arm64.zip` **71,666,044 B** SHA-256 `a1c325aa54fb89a3f6e973433e50ff4ef5743e3fdc0bdd5c5a8a5ce7182492ab`
  - x86_64 `Desire-v0.9.33-macos-x86_64.zip` **75,059,977 B** SHA-256 `723b2529d6e6da03cc9d2a6ef0306063f6e7607832b8f70eeb9197553080060d`
  - `SHASUMS256.txt` **195 B** SHA-256 `6ac16f9d8d2f6dcf733f30eca79dd303355e2904c0ef6b3248c1be1c5b132704`
  - `rollout.json` **35 B** SHA-256 `f6171b3b84515886c79d3aa04ab52f9d8901398077a28526db4597819bc10a57`
  - 远端资产 digest 与本地/三方一致；arm64 解包版本/架构通过；x86_64 解包版本/架构/sidecar x86_64 通过（本机无 Rosetta 跳过 x86_64 sidecar 执行握手，架构与签名已校验）；差量包未构建（可选）。
- tag `v0.9.33` 指向 `35672d0f`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.33 ；`release/v0.9.33` 已 ff 合回 `main` 并推送（回填前 main = `35672d0f`）；发版回填提交见 `AGENT-HISTORY.md` v0.9.33 发版记录。
- 发版后清理隔离偏好域（`defaults delete me.siwi.Desire.automation`），核对用户 `me.siwi.Desire aiActiveProfileID` 仍为 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`、无残留 dev/fake/xcodebuild 进程；未改 `/Applications/Desire.app`。
