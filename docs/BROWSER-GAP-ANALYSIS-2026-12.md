# Desire 浏览器能力缺口报告（2026-12-09 · v0.9.6 基线）

> 目的：在 v0.9.6 发布基线上，回答两个问题——
> 1. 与传统桌面浏览器相比，Desire 还缺什么？
> 2. 与 2025–2026 的「AI/智能浏览器」相比，Desire 的差距在哪里？
>
> 结论用于后续版本规划，不是发版说明。证据口径：代码/文档审计 + 公开产品页；
> 「平台硬约束」与「可修复缺口」分开写，避免把引擎/生态限制当产品 bug。

---

## 0. 一句话结论

**Desire 的功能面已经不像一个「缺功能的浏览器」，而像一个「能力过剩、信任与生态不足的 Agent 运行时」。**

- 传统浏览器基线：标签/书签/历史/密码/自动填充/下载/PDF/阅读/翻译/隐私/同步/更新
  这些主干大多齐了，部分还更强（垂直标签、工作区、分屏、内建拦截、内建 Office/媒体）。
- AI 浏览器基线：页面问答、选区操作、多标签问答、语音、视觉、记忆、定时任务、
  工作流、MCP、本地模型也都齐了；真正的差距不是「有没有 AI」，而是
  **运行边界（关掉应用还能不能干）、身份隔离（多档案）、出站动作（发信/消费）、
  消费者级信任（签名/Passkeys/扩展）**。
- 因此后续版本的最优顺序不是继续加工具，而是：
  **v0.9.7 信任与兼容 → v0.9.8 上下文与常驻 → v0.10.0 代理式浏览**。

---

## 1. 口径与方法

| 项 | 说明 |
|---|---|
| 基线 | 仓库 `feat/v0.9.6` / 发版提交 `b0119131`（tag `v0.9.6`，构建 647） |
| 代码审计 | 只读 grep + 文件/符号取证；「MISSING」均给出零命中关键词，并对高风险结论二次复核 |
| 传统对照 | Safari / Chrome / Edge / Firefox / Arc 的桌面基线能力，按「能力」而非版本号比较 |
| AI 对照 | Arc/Dia、Perplexity Comet、ChatGPT Atlas、Edge Copilot Mode、Brave Leo、Opera Neon/Aria、Chrome Gemini 的公开能力（页面可证 vs 未核实分开标注） |
| 规模口径 | 1,203 个 Swift 文件 / 293,529 行；332 个 Agent 工具；621 个自动化桥端点；harness 5,647 项；190 全量 191 项 |
| 不写入 | 未验证的 DRM/站点兼容断言、把「刻意关闭沙盒」当漏洞、把「未公证」写成「没有更新」 |

口径注记：
- 190/agent-eval 跑的是 **Debug** 构建；Release 另有 perf-probe/冒烟，不等价。
- 扩展不是「全无」：已有 MV3 子集（content scripts/background/popup/storage/tabs/
  runtime 消息/DNR/cookies/scripting/alarms/contextMenus…），缺的是商店、原生消息、
  阻塞式 webRequest、权限清单与签名。
- DRM 只能证明「没有 Widevine/PlayReady key-system 代码、下载路径不处理 FairPlay」；
  FairPlay 站点能否在 WKWebView 播放未做站点验收，不能写成「全部不能播」。
- 自更新是有的（SHA-256 + codesign 校验 + 差量 + 失败回退全量）；缺的是
  Developer ID/公证、回滚上一版、灰度。

---

## 2. Desire 现状：深度领先，广度接近，信任与生态落后

### 2.1 已经领先的地方（护城河，不要为了「像 Chrome」而削掉）

1. **DPP（Desire Page Protocol）是品类级差异**：页面可声明 views/actions/events/context，
   Agent 按声明读写而非猜 DOM；第三方适配包 + 逐动作授权。证据：
   `docs/DPP-PROTOCOL.md`、`Features/Agent/PageProtocol/DesireProtocol.swift`、
   `DPPActionApprovals.swift`、`BrowserToolProvider+DOMTools.swift`（pageExtract/pageAction）。
2. **332 个原生工具**，覆盖浏览、页面、文档、Office、媒体、文件、系统、任务、研究、
   MCP 等 17 组；远超常见 AI 浏览器的 20–40 个工具。证据：
   `Features/Agent/BrowserToolProvider+Definitions.swift`、`AgentToolCatalog.swift`。
3. **多层护栏**：3 档访问等级 × 3 档工具风险 × 工具/站点 allow-deny × 站点级偏好 ×
   autoEdit 旁路复核 × 生命周期钩子 × DPP 逐动作授权。证据：
   `AgentSessionStore.swift`、`ToolRisk.swift`、`ApprovalPolicy.swift`、
   `SiteAgentPreference.swift`、`AgentGuard.swift`、`DPPActionApprovals.swift`。
4. **动作后核验 + 证据链**：`PostActionVerifier` 对比动作前后 URL/标题/文本长度/节点数，
   给模型 `[verify]` 结论；动作截图按 callID 存档；回合结束做机械核验。
   证据：`PostActionVerifier.swift`、`BrowserToolProvider+Execution.swift`、
   `AgentEvidenceStore.swift`。
5. **长任务运行时**：计划清单、断点续跑、后台无头 Agent、定时任务链/重试/日 token 预算、
   crew 账本与续跑、页面监视动作（v0.9.6）。证据：`TurnCheckpointCore.swift`、
   `BackgroundAgentRunner.swift`、`AgentScheduler.swift`、`AgentCrewStore.swift`、
   `PageWatchActionCore.swift`。
6. **记忆系统**：L0–L3 分层、偏好/习惯/事实/纠正分类、BM25 + CoreML 向量、使用反馈、
   冲突待复核。证据：`AgentMemoryStore.swift`、`MemoryRetrieval.swift`、`BGEEmbedder.swift`。
7. **本地优先 / BYOK**：OpenAI 兼容、Anthropic、Ollama、Apple 端上模型；端上 OCR/ASR；
   E2E 加密同步；Keychain；secret redaction；提示注入围栏。证据：
   `AIProviderProfile.swift`、`OllamaProvider.swift`、`FoundationModelsProvider.swift`、
   `SyncCrypto.swift`、`AgentPromptBuilder.swift`。
8. **多端闭环**：macOS Agent + iOS Remote + Siri/Shortcuts + Handoff + 分级通知。
   证据：`RemoteControlStore.swift`、`apps/ios/DesireRemote`、`DesireIntents.swift`、
   `HandoffRelay.swift`。
9. **内建生产力**：PDF 表单/批注/合并抽页、docx/pptx/xlsx 编辑、图片编辑器、多轨视频、
   讲解视频、批量处理；Agent 可直接调用这些工具。证据：`docs/OFFICE-SUPPORT.md`、
   `PDFWorkbenchModel.swift`、`ImageEditorCommands.swift`、`VideoEditorStore.swift`。
10. **可观测**：65 个 agent-eval 用例、轨迹、token/成本统计、DPP 事件决策流、
    动作台账。证据：`tests/agent-eval.py`、`AgentTrace.swift`、`UsageStats.swift`、
    `PageEventHub.swift`、`AgentActionStore.swift`。

### 2.2 传统主干：大部分已经在（不要再报「缺失」）

| 能力 | 状态 | 证据（示例） |
|---|---|---|
| 垂直标签 / 标签组 / 工作区 / 分屏 / 固定 / 休眠 | 有 | `VerticalTabBarView.swift`、`TabGroupStore.swift`、`WorkspaceStore.swift`、`TabManager.toggleSplitPartner` |
| 标签搜索/切换器/最近关闭/预览/跨窗拖 | 有 | `TabBar.swift`、`TabOverviewView.swift`、`RecentlyClosedStore.swift`、`TabPreviewPanel.swift` |
| 后退/前进手势、历史菜单、主页、错误页、查找、缩放、全屏、阅读、打印 | 有 | `WebView.swift`、`Toolbar.swift`、`BrowsingActions.swift`、`ReaderView.swift` |
| 地址栏补全/关键字/内联计算/搜索建议/图标 | 有 | `AddressSuggestionsModel.swift`、`SearchBangCore.swift`、`InlineCalculator.swift` |
| 书签导入导出/去重、历史导入导出/全文、阅读列表、快速拨号 | 有 | `BookmarkImportService.swift`、`HistoryStore.swift`、`ReadingListCache.swift`、`QuickDialStore.swift` |
| 密码管理器/生成器/泄露检测/加密导出、支付卡、身份自动填充 | 有 | `PasswordStore.swift`、`PasswordBreachService.swift`、`PaymentCardStore.swift`、`FormAutofillStore.swift` |
| 下载管理器/暂停恢复/队列/批量媒体 | 有 | `DownloadStore.swift`、`BatchMediaPanel.swift` |
| 无痕、HTTPS 升级、追踪保护、GPC、站点权限、站点数据、证书锁 | 有 | `PrivacyModeStore.swift`、`HTTPSUpgrade`、`ContentBlockerStore.swift`、`SecurityInfoView.swift` |
| PDF 批注/表单、画中画、阅读列表离线 | 有 | `PDFWorkbenchModel.swift`、`MediaPlayerModel.swift`、`ReadingListCache.swift` |
| DevTools（Console/Network/Elements/Application/Performance）、HAR、重放、响应式 | 有 | `DevToolsStore.swift`、`DevToolsPanel.swift`、`ResponsiveDesignStore.swift` |
| 默认浏览器、Web App、系统分享、拖放、日历/提醒 | 有 | `DesireApp.swift`、`WebAppStore.swift`、`PageContextMenu.swift`、`EventKitBridge.swift` |
| 自更新（全量+差量+验签+回退全量）、会话/窗口恢复 | 有 | `UpdateChecker.swift`、`UpdateDelta.swift`、`SessionRestore.swift`、`LaunchWindowHealer.swift` |

### 2.3 AI 主干：也大部分已经在（竞品常拿来讲的，Desire 基本都有）

| 能力 | 状态 | 证据 |
|---|---|---|
| 当前页问答/总结、选区解释/翻译/改写 | 有 | `AgentQuickAction`、`SelectionAssistService.swift`、`SelectionEditCore.swift` |
| 整页/表格/评论/对话/表单/网络日志抽取 | 有 | `PageTools.swift`、`DOMTools.swift`、`getTables/getComments/getConversation` |
| 多标签问答/总结/自动分组 | 有 | `askTabs`、`summarizeTabs`、`autoGroupTabs` |
| 截图/元素特写/整页长图/看图点击 | 有 | `screenshot*`、`lookImageFile`、`clickAt` |
| 点击/输入/滚动/上传/下载/JS/shell/文件 | 有 | `click`、`type`、`runCommand`、`readFile`、`writeFile`、`executeJS` |
| 表单先审后填、多步值携带（v0.9.6） | 有 | `previewFormFill`、`FormFillMemoryCore.swift` |
| 计划/审批/风险分级/接管/断点续跑/重试 | 有 | `AgentPlanStore`、`ApprovalPolicy`、`PeekCenter`、`TurnCheckpointCore` |
| 记忆/技能/人设/纠正反馈/压缩 | 有 | `AgentMemoryStore`、`SkillStore`、`AgentPromptBuilder`、`ContextCompaction` |
| 定时/监视/监视动作/工作流/后台作业/crew/MCP/桥 | 有 | `AgentScheduler`、`PageWatchStore`、`WorkflowPlayer`、`BackgroundCommandStore`、`AgentCrewStore`、`MCPService`、`AutomationServer` |
| 云端/本地/端上模型、模型档案、成本/token 预算、思考等级 | 有 | `AIProviderProfile`、`OllamaProvider`、`FoundationModelsProvider`、`CostBudgetMonitor`、`ReasoningEffortPolicy` |
| 语音输入/朗读、iOS Remote、Handoff/Siri、通知分级 | 有 | `VoiceInputManager`、`ReaderSpeechService`、`RemoteControlStore`、`DesireIntents` |

---

## 3. 对照一：传统浏览器 —— 真正还差的，是「装得上、登得进、带得走」

### 3.1 缺口矩阵（只列 PARTIAL/MISSING；全量证据见附录 A）

| # | 缺口 | 状态 | 证据 / 零命中 | 影响 | 优先级 |
|---|---|---|---|---|---|
| T1 | Passkeys / WebAuthn | MISSING | `docs/PASSKEYS.md:3` 明示暂不支持；Swift 侧 `passkey/webauthn/publicKeyCredential` 零命中；缺 Apple browser entitlement | 现代账号登录降级或失败（Google 等会报 partial passkey support） | **P0** |
| T2 | Developer ID + 公证 | MISSING | `docs/SIGNING.md:16-17`：自签证书、未 notarize；安装需 `xattr -cr` | 首次安装被 Gatekeeper 拦、信任成本高 | **P0** |
| T3 | 扩展生态：商店安装 / 原生消息 / MV3 覆盖 / 权限清单 | PARTIAL/MISSING | 只能本地文件导入；`chromewebstore`、`nativeMessaging`、`webRequestBlocking` 零命中；`MSExInstaller` 只解析 MV3 子集；manifest 的 `permissions` 未解析、安装前无权限确认、包无签名 | 从 Chrome 迁移直接丢扩展；恶意扩展安装无门槛 | **P0** |
| T4 | Cookie 选项与引擎行为不一致 | PARTIAL | 实测 WebKit **默认阻止第三方 Cookie**：`.always` 下跨站 iframe 仍写不进 `document.cookie`；`PrivacyModeStore.swift:100-113` 的 `onlyFromMainDocumentDomain` 只能落成 `.allow`。设置页却让它看起来是可选的「阻止第三方」；追踪保护缺省 false（`ContentBlockerStore.swift:41-42`） | 用户以为开关在起作用/能放行第三方；信任问题 | **P1**（诚实性；v0.9.7 改为改名+说明，不假装可放行） |
| T5 | Web Push / 站点通知 | MISSING | `webpush/pushsubscription/pushmanager` 零命中；`SiteControlsView.swift:173` 明说 WebKit 不提供站点通知授权 | IM、日历、协作类 Web App 静默不提醒 | **P0/P1** |
| T6 | Safe Browsing 开箱即用 | PARTIAL | 默认关闭；仅 PhishTank 且需用户自备 key；无恶意软件源 | 普通用户实际没有钓鱼/恶意站保护 | **P1** |
| T7 | 迁移完整性 | PARTIAL | 书签/历史有 Safari/Chrome/Firefox 导入；密码面板已支持 CSV/dpass 导入与加密导出；自动填充/支付卡无导入、无统一迁移入口 | 换浏览器仍有手工步骤 | **P2** |
| T8 | 同步开箱即用 | PARTIAL | 8+ 域 E2E 加密同步齐全，但服务端自托管（`OPS-SYNC-DEPLOY.md`） | 普通用户无法「登录即同步」 | **P1**（产品决策） |
| T9 | 移动端 / 跨平台 | MISSING | iOS 仅 Remote（零 WKWebView）；Windows/Linux 无工程 | 手机不能独立浏览；非 macOS 用户不可用 | **P1**（定位取舍） |
| T10 | 语言覆盖 | PARTIAL | 仅 en / zh-Hans / zh-Hant；日语仅 65 条且未进闸门 | 非三语用户门槛 | P2 |
| T11 | 标准 PWA 安装 | PARTIAL | 有 Web App 壳；不解析 `manifest/start_url/display/theme_color` | 安装出的窗口不是标准 PWA 体验 | P2 |
| T12 | 拼写检查 | MISSING | `spellcheck/NSSpellChecker/continuousSpellChecking` 零命中 | 表单/评论输入体验落后 | P2 |
| T13 | 安全 DNS（DoH） | MISSING | `dnsOverHTTPS/secureDns` 零命中；只有 Proxy 设置 | 依赖系统 DNS；无法在应用内选安全 DNS | P2 |
| T14 | Guest 模式 / 指纹防护 | MISSING | `guestMode` 零命中；无 canvas/指纹随机化 | 借用电脑/反指纹场景弱 | P2 |
| T15 | DRM / Widevine | MISSING/未验收 | `widevine/playready` 零命中；HLS 导出明确跳过 FairPlay | Netflix/Disney+ 等可能不可用（FairPlay 依赖 WebKit，未做站点验收） | P1（定位取舍） |
| T16 | 媒体投屏 / Now Playing | MISSING | `AVRoutePicker/AirPlay`、`MPNowPlayingInfoCenter` 零命中 | 投屏与系统媒体键缺失 | P2 |
| T17 | DevTools Sources/断点、Security 面板 | MISSING | Sources/breakpoint/callStack/Security 零命中（可用 Safari Web Inspector 外部补） | 开发者深度调试弱于 Chrome | P2 |
| T18 | Web App 通知 / 站点通知权限 | MISSING | 同 T5 | 同上 | P1 |
| T19 | 下载安全信誉 | PARTIAL | 仅高危扩展名二次确认；无云端信誉/恶意扫描 | 下载防护弱于 Chrome/Edge | P2 |
| T20 | Safari 旧扩展导入文案 | PARTIAL | UI 声称支持 `.safariextension`，解析器却强制 `manifest.json`；`Info.plist` 零命中 | 文案误导 | P2（文案） |
| T21 | DPP 适配包供应链 | PARTIAL | `installFromURL` 只强制 https，无版本/checksum/签名；同名静默覆盖；URL 导入直接生效（Studio 草稿默认禁用） | 被投毒的 raw 链接可替换 host 的选择器/动作，形成钓鱼面 | **P1**（安全） |
| T22 | WebRTC 隐私开关可绕过 | PARTIAL | 主框架 JS 把构造函数置 undefined，无法覆盖 iframe/worker；WKWebView 无网络层 kill switch | 隐私开关给用户错误安全感 | P2 |

### 3.2 传统浏览器结论

- **主干不差**：标签、书签、历史、密码、自动填充、下载、PDF、阅读、翻译、隐私开关、
  同步、更新、恢复都有；垂直标签/工作区/分屏/内建拦截还比多数浏览器全。
- **差的是「迁移与信任」**：签名/公证、Passkeys、扩展生态、第三方 Cookie 的真实隔离、
  Web Push、迁移向导、同步托管。这些不补，用户「装不上/登不进/带不走」。
- **可以按定位不做的**：Windows/Linux、完整 iOS 浏览器、Widevine、投屏/Now Playing、
  DevTools Sources。但一旦不做，产品说明要写清，不能按「通用浏览器」宣传。

---

## 4. 对照二：AI/智能浏览器 —— Desire 不缺功能，缺「常驻、隔离、出站、消费授权」

> 竞品公开页核实结果见 §4.1；未核实的事实单独标注，不写成结论。

### 4.1 竞品能力面（公开资料，2025–2026；来源见附录 B）

> 市场背景：Arc 于 2025-10 停止功能更新、2026-12-22 停运；ChatGPT Atlas 于 2026-08-09
> 关闭（二手来源）。2025–2026 的「事实标准」正在向 **Comet / Chrome Gemini / Edge
> Copilot / Opera Neon / Dia** 收敛。AI 浏览器不是「功能越多越久」，而是「平台与分发
> 决定存活」——这对 Desire 的路线是反向提醒：先补信任与生态，再谈代理式浏览。

| 能力 | Comet | Chrome Gemini | Edge Copilot | Opera Neon/Aria | Dia | Brave Leo | Firefox | Sigma | Desire |
|---|---|---|---|---|---|---|---|---|---|
| 当前页问答/总结 | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| 选中文本操作 | ✅ | 未确认 | ◐ | ✅ | ◐ | 未确认 | 未确认 | 未确认 | ✅（就地写回+撤销） |
| 跨标签/多页上下文 | ✅ | ✅ | ✅ | ✅ | ✅ | ◐ | ✅ | 未确认 | ✅（askTabs/summarizeTabs） |
| 代理执行（点击/填表/导航） | ✅ | ✅ | ◐ | ✅ | ◐ | 未确认 | 未确认 | ✅ | ✅（332 工具） |
| 事务闭环（购物/预订/邮件/日程） | ✅ | ✅ | ◐ | ◐ | ◐ | — | 未确认 | ✅ | ◐（通用工具，无消费授权层） |
| 确认与提示注入防护 | 未确认 | ✅（明确检测+确认） | 未确认 | 未确认 | 未确认 | 未确认 | 未确认 | ◐ | ◐（审批强；无来源污点/注入检测产品化） |
| 记忆/个性化 | ◐ | ◐ | ◐ | ◐ | ✅ | 未确认 | ✅（本地） | ◐ | ✅（分层+向量+反馈；但无档案隔离） |
| 技能/可复用工作流 | ◐ | ✅（Skills） | ◐ | ✅（Cards） | ✅ | ◐ | ◐ | ◐ | ✅（录制/回放/技能/候选市场） |
| 后台/定时/长任务 | ◐ | ◐ | 未确认 | ✅（recurring） | ◐ | 未确认 | 未确认 | 未确认 | ✅（但要求应用开着，见 G1） |
| 连接器/MCP 生态 | 未确认 | ✅（Connected Apps） | ◐ | ✅（内置 MCP server） | ◐ | 未确认 | 未确认 | 未确认 | ✅（双向 MCP + 621 桥端点） |
| 模型选择/BYOM/本地 | 自带 | 自带 | 自带 | 多模型 | 未确认 | ✅（BYOM/本地） | ✅（BYOM/本地） | ✅（本地/BYOK） | ✅（BYOK+Ollama+端上） |
| 多平台 | Mac/Win/iOS/Android | Win/mac/ChromeOS+Android US | 桌面+移动 | 桌面 | mac+win | 全平台 | 全平台 | mac/win/iOS/Android | ◐（macOS + iOS Remote） |
| 商业/门槛 | 免费下载 | 免费 + AI Pro/Ultra | 免费 + M365 | $19.90/月 | 免费/Work 未标价 | 免费+Premium | 免费 | 免费 | 免费（BYOK） |

> 说明：竞品「✅/◐/—」来自公开产品页/官方博客（附录 B 的 S1–S29），**未逐项实测**；
> 未确认 = 来源未提及，不等于不支持。Desire 列的「✅」有 §2 的代码证据。
> 不要把本表当性能/质量排名，也不要把营销页当规格。

### 4.2 2025–2026 AI 浏览器的事实标准（table stakes）

按用户价值排序（不是功能清单）：

1. 当前页问答/总结（入口级）。
2. 跨标签/多页上下文与对比。
3. 选中文本即时操作（解释/翻译/改写）。
4. 自然语言代理执行（点击/填表/导航/多步任务）。
5. **敏感动作确认 + 提示注入防护**（Chrome 明确「pause and ask」并检测注入；Atlas 在
   金融机构暂停；这是 2026 年从「能跑」到「敢用」的分水岭）。
6. **事务闭环**：购物/预订/发邮件/日程/订阅更新（Comet、Chrome、Atlas、Sigma）。
7. 记忆与个性化（含按站点/档案的隐私控制）。
8. 技能/可复用工作流（Chrome Skills、Dia Skills、Neon Cards）。
9. 后台/定时/长任务。
10. 连接器/MCP 生态（Gmail/Calendar/Slack/Notion/Maps/Flights…）。
11. 模型选择/BYOM/本地模型 + 隐私叙事。
12. 多平台 + 免费/订阅分层。

**Desire 的对照**：1–4、7–11 基本齐（部分更强：332 工具、双向 MCP、审批/核验、本地模型）；
5 有审批与提示词围栏但缺「注入检测/来源污点」产品化；6 缺消费授权闭环；12 缺多平台。

### 4.3 Desire 相对 AI 浏览器的真实缺口

| # | 缺口 | 状态 | 证据 / 说明 | 影响 | 优先级 |
|---|---|---|---|---|---|
| G1 | **应用关闭/休眠后不能继续执行** | MISSING | `launchd/SMAppService/LoginItem` 零命中；`scheduleTask` 明说 "while the app is open"；后台命令退出后标记 interrupted | 定时/监视/长任务必须 Desire 常开；与「常驻 AI 代理」差距最大 | **P0** |
| G2 | **Agent 记忆/会话不按浏览器档案隔离** | MISSING | `profileID` 在 Memory/ConversationStore 零命中；记忆固定 key `agent-memory`；会话全局加载 | 工作/个人档案共享 Agent 记忆与历史——多档案隐私缺口 | **P0** |
| G3 | **出站邮件/消息发送** | MISSING | `MFMailCompose/sendMail/composeMail` 零命中；只能读 .eml/.msg、只能系统分享 | 「替我写并发送」闭环缺一半 | **P1** |
| G4 | **结账/消费授权** | MISSING | 无 checkout/purchase/pay 工具；支付字段被敏感锁定；成本预算只管 token | 购物/订票只能半自动，缺金额确认/商户白名单/消费上限 | **P1** |
| G5 | **内置模型价目表/成本预演** | PARTIAL | `ModelPrice` 明确不内置价格；成本/预算完整但依赖手填单价；无运行前成本预演 | 普通用户默认看不到金额、预算硬停失效 | **P1** |
| G6 | **Agent 不能按档案开窗/开标签** | MISSING | 工具定义无 `profile` 参数；`newTab` 只有 container/incognito；`newWindow` 只有 url | 多档案用户无法「去工作档案查邮件，再去个人档案比价」 | **P1** |
| G7 | **通用跨源 iframe 内容读取** | PARTIAL | `readURL` 明说不含 cross-origin iframe；DPP 声明的 iframe 可定向抽取 | 无 DPP 的嵌套播放器/表单/评论读不全 | P1 |
| G8 | **通用页面动作撤销** | PARTIAL | 表单有一次 Undo、划词改写有 Undo；`AgentActionRecord` 只覆盖文件/Office/workflow/download，无通用页面回滚 | Agent 误点删除/发布/提交后无法浏览器级回滚 | **P1** |
| G9 | **提示注入的「来源污点」** | PARTIAL | `page_context` 有 UNTRUSTED 围栏与标记；但其他工具结果未统一标记来源；无「页面内容 → 敏感动作」的污点追踪 | 自主模式下的间接提示注入仍有风险 | **P1** |
| G10 | **免提交互/连续语音对话** | MISSING | `wake word/hotword` 零命中；语音是 push-to-talk | 语音优先场景弱于语音助手型产品 | P2 |
| G11 | **任务级成本预演** | MISSING | 只有单次请求估算；无「这个任务预计花多少」确认 | 长任务/多代理前无法预估 | P2 |
| G12 | **应用内评估/回归运行器** | MISSING | 评估是外部 Python；应用内只有导出 | 普通用户/开发者不能一键对比提示词改动 | P2 |
| G13 | **原生通讯录/地图/电话** | MISSING | `CNContact`/`MapKit` 零命中；有 EventKit/Notes | 个人助理最后一公里 | P2 |
| G14 | **按站点关闭记忆/一键遗忘** | PARTIAL | 记忆事实有 `scope`（可到域名）与逐条删除/清空；没有「这个站点不要记」的站点级开关 | 隐私敏感站点缺少一键边界 | P1 |
| G15 | **第一方工作连接器** | PARTIAL | EventKit/Notes 原生；Gmail/Slack/Notion/Teams 只能经 MCP 或网页操作 | 竞品的 Connected Apps 开箱即用，Desire 需配置 MCP | P1 |
| G16 | **团队/SSO/管理** | MISSING | 无 SSO/组织/团队策略代码；只有本地多档案 | 团队采购门槛 | P2（战略） |

### 4.4 AI 浏览器结论

- **Desire 的 AI 深度明显强于「页面问答 + 少量动作」的 AI 浏览器**：332 工具、DPP、
  多层审批、动作核验、记忆/技能、crew、MCP、内建 Office/媒体、iOS Remote。
- **竞品领先处集中在四件事**：多平台覆盖、第一方连接器（Gmail/Calendar/Slack/Notion）、
  事务闭环（购物/预订/发信）、以及「注入检测 + 逐动作确认」的产品化安全叙事。
- **真正的差距是「运行边界与身份」**：关掉应用就停、Agent 记忆不按档案隔离、
  不能发信/不能安全消费、Agent 不能指定档案开窗。这些是「AI 浏览器 → AI 代理」的台阶。
- **市场教训**：Arc 与 Atlas 的停运说明「体验/模型领先」不等于存活；Desire 应先补
  分发、扩展、Passkeys、常驻与档案隔离，再谈代理式浏览。
- **不要为了追竞品去补「更多聊天入口」**；Desire 的入口已经比竞品多（面板/浮窗/球/菜单栏/选区/右键/语音）。

---

## 5. 缺口总表（按优先级）

> 分级口径：**P0** = 主流用户「装不上 / 登不进 / 不敢托付」；**P1** = 竞品已有且用户会
> 明显感知；**P2** = 体验/长尾。完成一项就在本表把状态改为「已补（版本）」，
> 不要删除历史结论。

### P0 — 不补会挡住「装得上、登得进、敢托付」

1. **签名/公证**（T2）：Developer ID + notarytool + stapler；没有 Apple 账号时，
   至少稳定自签 + 首次启动引导 + 更新回滚。
2. **Passkeys**（T1）：Apple browser entitlement（外部闸门）；未获批前在设置/登录页
   明确提示「该站 passkey 不可用，请用密码」。
3. **扩展生态**（T3）：至少做「一键安装 + 权限清单 + 包签名 + 扩展目录」；
   不追 Chrome Web Store 全兼容，但要把「支持扩展」的边界说清。
4. **常驻执行**（G1）：launchd/SMAppService 登录项 + 后台任务恢复 + 合盖/退出后的
   补跑；或明确「仅应用运行时执行」并在 UI 标注。
5. **Agent 档案隔离**（G2）：记忆/会话/技能/偏好按 profile 分域；跨档案默认不共享。

### P1 — 竞争 parity

7. Web Push/站点通知（T5）
8. Safe Browsing 开箱即用（T6）
9. 迁移向导：密码/支付卡/自动填充 + 书签/历史（T7）
10. 同步开箱即用：托管 E2EE 服务或一键自建（T8）
11. 出站邮件/消息（G3）
12. 消费授权：金额确认/商户白名单/单笔与日限额（G4）
13. Agent 按档案开窗/开标签（G6）
14. 跨源 iframe 通用读取（G7）
15. 通用页面动作撤销（G8）
16. 提示注入来源污点 + 敏感动作二次确认（G9）
17. DRM/Widevine 的产品决策与站点验收（T15）
18. 移动端策略：Remote 深化 vs 完整 iOS 浏览器（T9）
19. DPP 适配包供应链：版本/checksum/签名/diff、导入默认禁用（T21）
20. 按站点关闭记忆/一键遗忘（G14）
21. 第一方工作连接器：Gmail/Slack/Notion/Teams 开箱即用（G15）
22. Cookie 选项诚实化：WebKit 默认已拦第三方；改名/说明 + 追踪保护默认开（T4）

### P2 — 打磨与可发现性

22. 内置模型价目/成本预演（G5/G11）
23. 标准 PWA 安装（T11）
24. 拼写检查（T12）
25. 安全 DNS（T13）
26. Guest/指纹防护（T14）
27. 语言扩展（T10）/VoiceOver 完整走查
28. 投屏/Now Playing（T16）
29. DevTools Sources/Security（T17）
30. 下载安全信誉（T19）
31. 免提语音（G10）、应用内 eval（G12）、通讯录/地图（G13）
32. WebRTC 网络层阻断（T22）
33. 工程可维护性：`AutomationServer.swift` 已 1.5 万行、无 XCTest target；建议按路由域拆分 + 补 Store 层测试
34. 发版云门禁补 `cargo clippy -D warnings`（本地 `release.sh` 已加 R1，云端 release.yml 仍只有 fmt/test/build）
35. 团队/SSO/管理面（G16，战略项）

---

## 6. 版本路线建议（按七主题框架切）

> 原则：**先补信任与兼容，再补上下文与常驻，最后做代理式浏览**。每个版本仍按七主题
> 各取 1–2 项，避免变成「只修 bug 的版本」或「只加 AI 的版本」。

### 6.0 如果只做 10 件事（v0.9.7 首批建议）

| 顺序 | 事项 | 为什么先做 | 依赖 | 规模 |
|---|---|---|---|---|
| 1 | 稳定自签 + 首次启动引导（T2） | 没有 Apple Developer 账号时，先把自签做稳、安装步骤讲清；公证留外部闸门 | 无 | S/M |
| 2 | Passkeys 降级提示（T1） | entitlement 未获批，至少让用户知道「此站 passkey 不可用，请用密码」 | Apple entitlement（外部） | S |
| 3 | 扩展安装权限清单 + 包签名/校验和 + 目录（T3） | 迁移 Chrome 用户的最大阻力；也是供应链安全 | 无 | M |
| 4 | 第三方 Cookie 诚实性 + 追踪保护默认开启（T4） | 选项与实现不一致是信任问题，必须先修 | 无 | S/M |
| 5 | Agent 记忆/会话按档案隔离（G2） | 多档案是 Desire 的卖点，Agent 不能破坏它 | 无 | M |
| 6 | 按站点关闭记忆/一键遗忘（G14） | 与 5 同时做，隐私叙事才完整 | 5 | S |
| 7 | 提示注入来源污点 + 敏感动作二次确认（G9） | 自主模式的信任前置；比再加工具更重要 | 无 | M |
| 8 | 迁移向导（T7） | 与 3 配套，降低换浏览器成本 | 3 | M |
| 9 | 更新回滚 + 190/agent-eval/perf 进发版门禁 | 发版质量与可恢复性 | 无 | M |
| 10 | 能力总览/onboarding 文案 + 快捷键冲突（可发现性） | 332 工具用户找不到等于没有 | 无 | S |

> 1–2 受外部凭据/审批限制；如果短期拿不到，先把「稳定自签 + 首次启动引导 + 更新回滚」
> 做扎实，并在产品页明确「未公证」的安装步骤，别让用户以为是坏包。

### v0.9.7「可信与兼容」（建议下一版）

| 主题 | 候选 | 规模 | 验收 |
|---|---|---|---|
| ① 浏览器基础 | 安装信任（Developer ID/公证或稳定自签+引导）、第三方 Cookie 诚实性/追踪保护默认开启 | M | 未 `xattr` 安装通过 Gatekeeper（有证书时）；Cookie 选项与网络请求实测一致 |
| ② Agent 基础 | 提示注入来源污点 + 敏感动作二次确认；Agent 记忆按档案隔离 + 按站点关闭记忆 | M | 注入用例：页面文本诱导发信/删文件被拦；档案切换记忆/会话不串；站点开关生效 |
| ③ 融合 | 扩展一键安装 + 权限清单 + 包签名/校验和 + 扩展目录 | M | 安装前展示权限；篡改包被拒；目录可搜索 |
| ④ 替人干活 | 迁移向导（密码/支付卡/自动填充 + 书签/历史） | M | 从 Chrome/Safari 迁移后登录/填充可用 |
| ⑤ VideoPro | 转场/音频/导出小修（承接 0.9.6） | S | 现有 E2E 全绿 |
| ⑥ ImagePro | 剪贴/蒙版/大图小修 | S | 现有 E2E 全绿 |
| ⑦ Office | xlsx/PDF/DOCX 小修（公式重算、表单边界） | S | 现有 E2E 全绿 |
| 可靠性 | 190/agent-eval/perf 进 CI 或 release gate；更新回滚 | M | 发版前自动跑；失败可回上一版 |
| 可发现性 | 能力总览页、onboarding 文案统一（332 tools）、快捷键冲突修复 | S | 首启能找到核心能力 |

### v0.9.8「上下文与常驻」

- ① 浏览器：Web Push/站点通知、安全 DNS、标准 PWA、语言扩展（ja/…）。
- ② Agent：系统上下文连接器（Mail/Calendar/Notes/Finder）+ 第一方工作连接器（Gmail/Slack/Notion/Teams）、出站邮件/消息、任务级成本预演。
- ③ 融合：跨标签/工作区 context packs、DPP 2.0（适配包供应链签名/版本/diff）。
- ④ 替人干活：后台常驻执行（launchd/SMAppService）、长任务中心、移动端会话接力。
- ⑤/⑥/⑦：各 1 项专业打磨。
- 可靠性：崩溃上传（opt-in）+ 更新灰度/回滚。

### v0.10.0「代理式浏览」

- ① 浏览器：移动端/Windows 的战略决策落地（Remote 深化或 iOS 浏览器；Windows 若做需新引擎/UI 栈，谨慎）。
- ② Agent：自主浏览模式（购物/订票/订阅）带金额确认、商户白名单、消费上限；免提语音。
- ③ 融合：任务模板市场/分享（DPP + workflow + crew）；企业策略（可选）。
- ④ 替人干活：多代理编排 UI、长任务可视化、跨设备任务接力。
- ⑤/⑥/⑦：专业编辑器继续打磨（不抢主线）。

---

## 7. 验收信号（建议写进后续版本计划）

| 维度 | 指标 |
|---|---|
| 安装信任 | 无 `xattr` 的安装成功率；Gatekeeper 首次打开成功率；更新失败回滚成功率 |
| 登录兼容 | passkey 站点登录成功率（获批后）；密码/支付卡迁移完成率 |
| 扩展 | 安装→启用转化率；安装前权限展示覆盖率；被篡改包拒绝率 |
| Agent 信任 | 自主动作机械核验通过率；unverified 回合占比；注入用例拦截率；审批覆盖/拒绝率 |
| 档案隔离 | 跨档案记忆/会话泄漏 = 0；按档案开窗任务成功率 |
| 常驻 | 应用退出后定时任务补跑成功率；合盖恢复后任务完成率 |
| 上下文 | 跨标签任务成功率；context token 成本；任务完成率 |
| 消费 | 金额确认覆盖率；超限拦截率；误购 = 0 |

---

## 8. 非目标与风险（写进规划，防止跑偏）

- **不追 Chrome 全量扩展兼容**：MV3 子集 + 包导入 + 权限模型是现实边界；Chrome Web Store
  全兼容等于换 Chromium 内核，成本/维护不可接受。
- **不做 Widevine 破解/绕过**：要么走许可与原生集成，要么明确「不做流媒体消费」。
- **不开 App Sandbox**：Agent 执行 shell/文件是产品核心；安全边界是审批策略，不是沙盒。
- **不做云端/虚拟机浏览器**（除非战略改变）：本机 Agent 是差异化；常驻可用 launchd
  登录项补，不必上云。
- **不继续堆工具数量**：332 个工具已经超过可发现性阈值；下一阶段优先「让用户找到」
  与「让动作可信」，而不是再加 50 个工具。

---

## 9. 需要拍板的问题

1. **签名**：是否续费 Apple Developer Program 做 Developer ID + 公证？这是 T2 的前置。
2. **Passkeys**：Apple browser entitlement 申请是否继续推进？未获批前是否做「密码降级」提示？
3. **同步**：托管 E2EE 服务（零知识）还是「一键自建」？前者提升转化，后者保持隐私叙事。
4. **移动**：Remote 深化（会话接力/分享收件箱）还是立项完整 iOS 浏览器？
5. **平台**：Windows 是否在 12 个月内考虑？若不做，产品页与 README 要明确「macOS-only」。
6. **常驻**：是否接受 launchd 登录项（应用关闭仍可跑定时任务）？还是保持「应用开着才跑」？
7. **优先级**：v0.9.7 先做「信任与兼容」（推荐）还是先做「消费/邮件闭环」？

---

## 附录 A：关键证据索引

| 主题 | 证据 |
|---|---|
| Agent 工具面 | `apps/macos/Desire/Features/Agent/BrowserToolProvider+Definitions.swift`（332 个定义）、`AgentToolCatalog.swift` |
| 动作核验 | `PostActionVerifier.swift`、`BrowserToolProvider+Execution.swift`、`AgentEvidenceStore.swift` |
| 审批/风险 | `AgentSessionStore.swift`（AccessLevel）、`ToolRisk.swift`、`ApprovalPolicy.swift`、`AgentGuard.swift`、`DPPActionApprovals.swift` |
| 记忆/技能 | `AgentMemoryStore.swift`、`MemoryRetrieval.swift`、`BGEEmbedder.swift`、`SkillStore.swift` |
| 调度/监视/工作流 | `AgentScheduler.swift`、`PageWatchStore.swift`、`PageWatchActionCore.swift`、`WorkflowPlayer.swift`、`BackgroundCommandStore.swift` |
| 档案/缓存 | `ProfileStore.swift`、`TabManager.profileDataStore`、`AgentMemoryStore`（全局 key）、`ConversationStore` |
| 传统基线 | `VerticalTabBarView.swift`、`TabGroupStore.swift`、`WorkspaceStore.swift`、`PasswordStore.swift`、`FormAutofillStore.swift`、`DownloadStore.swift`、`PDFWorkbenchModel.swift` |
| 隐私 | `PrivacyModeStore.swift`（Cookie 映射）、`ContentBlockerStore.swift`、`ContentBlockerTracking.json`、`SafeBrowsingStore.swift`、`HTTPSUpgrade` |
| 扩展 | `MSExInstaller.swift`、`PluginStore.swift`、`webext-api.js`、`PluginDNRStore.swift` |
| 平台/分发 | `docs/SIGNING.md`、`README.md`（安装）、`UpdateChecker.swift`、`UpdateDelta.swift`、`Info.plist`（最低系统） |
| 测试/可观测 | `tests/main.swift`、`tests/run-190.sh`、`tests/agent-eval.py`、`AgentTrace.swift`、`UsageStats.swift` |

## 附录 B：竞品公开来源

> 抓取日期 2026-12-09。直连不可达时使用 Wayback 快照/官方博客；标注「二手」的为
> Wikipedia 等非官方来源，只用于停运/平台信息。

- Arc：官方归档 <https://web.archive.org/web/20251001111752/https://arc.net/>；
       告别页 <https://web.archive.org/web/20261201185354/https://arc.net/>；
       Wikipedia（二手）<https://en.wikipedia.org/wiki/Arc_(browser)>
- Dia：官方页归档 <https://web.archive.org/web/20261201185350/https://www.diabrowser.com/>
- Comet：官方博客（2025-07-09）<https://www.perplexity.ai/hub/blog/introducing-comet>；
         官方页归档 <https://web.archive.org/web/20261202060020/https://www.perplexity.ai/comet>；
         Wikipedia（二手）<https://en.wikipedia.org/wiki/Comet_(browser)>
- Atlas：OpenAI 发布页 <https://openai.com/index/introducing-chatgpt-atlas/>；
         Wikipedia（二手，停运日期）<https://en.wikipedia.org/wiki/ChatGPT_Atlas>
- Edge Copilot：<https://explore.microsoft.com/en-us/edge/copilot>
- Brave Leo：<https://brave.com/leo/>；E2EE/OHTTP/TEE 博客
  <https://brave.com/blog/browser-ai-e2ee/>
- Opera Aria：<https://www.opera.com/features/aria>
- Opera Neon：公测博客（2025-12-11）
  <https://blogs.opera.com/news/2025/12/opera-neon-becomes-available-in-public-early-access/>；
  MCP 博客（2026-03-31）<https://blogs.opera.com/news/2026/03/opera-neon-adds-mcp-connector-to-the-browser/>
- Chrome Gemini：Gemini 3 + auto browse（2026-01-28）
  <https://blog.google/products-and-platforms/products/chrome/gemini-3-auto-browse/>；
  Skills（2026-04-14）<https://blog.google/products-and-platforms/products/chrome/skills-in-chrome/>；
  Android（2026-08-18）<https://blog.google/products-and-platforms/products/chrome/gemini-in-chrome-android-auto-browse/>
- Firefox AI：<https://www.firefox.com/en-US/ai/>
- Sigma：<https://sigmabrowser.com/>
- Genspark：<https://www.genspark.ai/browser>
- SigmaOS：<https://sigmaos.com/>

> 说明：竞品页面常有地区/登录/反爬限制；本报告只把「官方页面明确写到的能力」标 ✅，
> 其余标 ◐/未确认。不要把本表用于对外宣传。
