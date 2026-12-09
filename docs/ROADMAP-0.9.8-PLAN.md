# v0.9.8 规划稿（2026-12-09）—— 上下文与常驻：让 Agent 知道得更多、活得更久

> **状态**：**实施中**。批 A 完成：②-1 Mac 上下文（`9c2a4743`）、③-1 Context Packs
> （`66ae7c73`）；批 B 完成：④-1 常驻执行 v1（`19aaac50`）、④-2 长任务恢复
> （`3f4a67fd`）；批 C 完成：①-1 站点通知桥（`8bd73ec7`，18 项 harness、
> notifications E2E 17/17）；批 D 完成：⑤-1 字幕样式整轨（`c5f5d3f1`，
> subtitles_style 12/12）、⑥-1 文字样式预设（`90883000`，text E2E 10/10）、
> ⑦-1 xlsx 数字格式显示（`d38b8f1d`，spreadsheet-format E2E 9/9）；R1-R3
> 可靠性（`89537889`，launch-health 6/6 + diagnostics-mail 7/7 + 路由清单 699/763）；
> 可发现性：v0.9.8 What's New 5 条（`7cf6c058`）、SettingsSearch/AX/三语已补。
> **本地发版闸门预跑（2026-12-09）**：190 **191/191**（210s）、Release clean
> 零警告、perf-probe Release **7/7**（首窗 380ms）、harness 5772/0、Rust
> fmt/clippy/test 绿。发布动作等用户“发”（release.sh 会同步网站版本/CHANGELOG）。
> 基线：v0.9.7 已发版——tag `v0.9.7` → `a57d6be7`，构建 **648**，
> 云端 run [48270953951](https://github.com/browser-rs/Desire/actions/runs/48270953951)
> 四作业全绿；四个资产 SHA-256 核对通过（差量 arm64 7.05MB / x86_64 7.89MB）。
> 分支 `feat/v0.9.8`（从 `main` 切出，已并入 v0.9.7 发版记录）。
> **版本号**：0.9 段继续 → **0.9.8**（0.9.7 已发，patch 顺延）。
> **主题分布**：①1 ②1 ③1 ④2 ⑤1 ⑥1 ⑦1 = **8 项**；贯穿 ⑧可靠性（R1/R2/R3）、
> ⑨可发现性；可选轨 ⑩ DPP（盘点后本版无契约变更）、⑫ desire-tools（本版无 Rust
> 变更，DoH 候选留 0.9.9）、⑪ Website 发版日清单。
> **核实先于规划**：2026-12-09 四路只读审计（浏览器平台 / Agent 连接器 /
> 常驻与可靠性 / 三个专业编辑器）+ 逐条 grep/file:line 复核；子代理的 MISSING
> 结论均经二次 grep 确认。
> **已拍板（2026-12-09，用户原话要点）**：
> - 常驻深度：**登录项 + 后台驻留 + 错过任务补跑**；应用退出后不执行网页任务，
>   UI 明说边界；不做独立后台助手。
> - 工作上下文：**系统上下文 + Context Packs**；不引入 Gmail/Slack/Notion/Teams
>   的厂商 OAuth 与后台服务。
> - 站点通知：**运行期通知桥**（页面 Notification → 系统本地通知 + 按站点权限）；
>   WKWebView 没有公开 Web Push API，不做假 Push。
> **不做**：Developer ID/公证/Passkeys（无 Apple 账号/审批）；真正的 Web Push 与
> Service Worker 推送（无公开 API）；应用退出后的 launchd/XPC 后台执行（0.9.9+）；
> Gmail/Slack/Notion/Teams 原生连接器与 OAuth 客户端；直接发送邮件/短信
> （v0.9.7 的 composeEmail 永不发送策略不变）；DRM/Widevine；完整 iOS/Windows
> 浏览器；日文 UI 全量翻译（6,196 键，留独立版本）；xlsx 本地公式求值/
> 格式写入（本版只做显示）；AutomationServer 机械拆文件（本版只加静态路由
> 清单校验）。

## 0. 主题地图与范围守卫

| 主题 | 现状成熟度 | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 高：标签/导航/下载/历史/书签/隐私/媒体/WebApps 均在；站点通知缺失，Web Push 无公开 API | ①-1 站点通知桥（运行期） | PWA manifest 安装、Secure DNS（DoH）、日文 UI |
| ② Agent 基础 | 高：会话/记忆/技能/工具/审批/预算/档案隔离；系统上下文只按需调用，Mail 只写不读 | ②-1 Mac 系统上下文摘要（日历/提醒/笔记 + 可选 Mail 收件箱只读） | 成本预演、档案定向开窗、第一方 MCP 连接器预设 |
| ③ 融合 | 高：DPP/页面观察/工作流/划词/页面事件；跨标签上下文一次性（`@` 引用），不可复用 | ③-1 Context Packs（标签/文件 → 可复用包） | DPP 页面动作撤销、跨源 iframe 通用读取 |
| ④ 替人干活 | 中：定时任务/任务链/crew/后台作业/研究/运营齐；**全部依赖应用进程存活** | ④-1 常驻执行 v1（登录项+后台驻留+补跑）；④-2 长任务恢复（中断作业可 Resume） | 独立后台助手、移动端任务接力 |
| ⑤ VideoPro | 高：多轨/转场/调色/字幕/代理/导出队列 | ⑤-1 字幕样式一键应用到整轨 | 媒体池持久化/素材箱、ducking UI、预设分享 |
| ⑥ ImagePro | 高：图层/选区/画笔/形状/文字/调整/滤镜/批量 | ⑥-1 专业打磨（见六） | PSD 写出、智能对象 |
| ⑦ 办公能力 | 高：xlsx/docx/pptx/PDF/Markdown 读写；xlsx 有格式但查看器显示原始值 | ⑦-1 xlsx 数字格式显示（日期/百分比/货币） | PPTX 表格单元格编辑、DOCX 页眉页脚写回、xlsx 公式求值 |
| ⑧ 可靠性 | R2 回滚已在；缺启动健康检查、诊断邮件、桥路由清单 | R1 连续异常退出→恢复上一版；R2 诊断一键邮件；R3 路由清单校验 | 崩溃上传后端、更新灰度/渠道 |
| ⑨ 可发现性 | v0.9.7 能力页/实时工具数已落地 | 新设置项进 SettingsSearch、三语、AX；新桥端点进 `ep()` 清单 | 引导页分步任务 |

**范围守卫**

- **必做**：①-1、②-1、③-1、④-1、④-2、⑤-1、⑥-1、⑦-1、R1、R2、R3。
- **可裁剪（容量不足按序砍）**：④-2 → ⑤-1 → ⑦-1 → R2；砍掉的写进发版记录并留 0.9.9。
- **绝不砍**：①-1、②-1、③-1、④-1（本版四根支柱：通知、上下文、包、常驻）。
- **容量红线**：每个主题 1–2 项；新增 UI 必须三语 + AX；新增工具必须进
  `toolDefs`（提示词索引与能力页自动跟上），新增桥端点必须进 `ep()` 与路由清单。

## 一、浏览器基础

### 1. 站点通知桥（运行期，按站点权限）（P0 · M）

**用户场景**：IM/邮件/日历网页用 `new Notification()` 提示新消息；Desire 现在
站点控制里直接写「Notifications / Not Supported」，页面调用
`Notification.requestPermission()` 恒被拒——用户收不到任何网页提醒。用户不要求
关闭浏览器后的推送（WKWebView 没有公开 Web Push API），但**应用在运行时**至少
应该能收到页面通知，并能按站点允许/拒绝。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- `SiteControlsView.swift:149-175`：通知一行硬编码 “Not Supported”，帮助文案
  说 `requestPermission` 恒 denied；`PermissionType` 只有
  camera/microphone/geolocation/popups/clipboardRead（`PermissionRule.swift:15-26`）。
- 全仓 `PushManager|pushsubscription|showNotification|Notification.requestPermission`
  零命中（`UserScripts/*.js` 与 Swift 均无）；WebKit SDK 222 个头文件里
  `webpush|pushmanager|requestnotification|notificationpermission|shownotification`
  零命中——**没有公开的 Web Push / 通知权限 API**；只有原生
  `UNUserNotificationCenter`（`NotificationRouter.swift:5-16`）可用于本地通知。
- 扩展通知走 `WebExtensionStore.swift:94-107` 的本地通知路径，可复用。
- **结论**：页面 `Notification` 桥 MISSING；Service Worker
  `registration.showNotification()` 无法注入（脚本不在 SW 上下文），真 Push
  BLOCKED；本项只承诺页面通知 + 运行期。

**设计契约**：
- 新增 `PermissionType.notifications`（allow/deny；无规则 = 每次询问），站点控制
  改成三态菜单；隐私页权限矩阵同步加一列；帮助文案写明「只在 Desire 运行时送达，
  关闭浏览器后没有推送」。
- 新增 `UserScripts/web-notifications.js`，**documentStart、仅主框架**：
  - 定义 `window.Notification` 类：静态 `permission` 由宿主注入的初始状态给出；
    `requestPermission()` 通过 message handler 请求宿主，宿主弹权限 sheet（复用
    `WebPermissionPrompts` 的样式与「记住决定」），完成后回注
    `window.__desireNotifyResolve(state)`；同时支持 callback 与 Promise 两种用法。
  - `new Notification(title, options)` 把 title/body/tag/icon 与 tabID/URL 发给
    宿主；`close()` 发关闭消息；对象保留 `onclick/onshow/onclose/onerror` 属性，
    点击通知时宿主回注 `__desireNotifyClick(id)` 并聚焦对应标签页。
  - 不覆盖 `PushManager`；`navigator.serviceWorker` 保持原样（明确不承诺 SW 推送）。
- 新增 `WebNotificationCenter`（MainActor 单例，Store 层）：调用
  `UNUserNotificationCenter`（首次使用懒请求系统授权），按站点规则与每分钟 5 条
  限流；tag 相同的通知替换旧通知；点击经 `NotificationRouter` 定位 tab（tab 已关
  则按 URL 新开）。保存最近 50 条投递记录（内存）供 `/notifications/recent` 诊断。
- 桥：`GET/POST /notifications/site {host, decision}`、`GET /notifications/recent`、
  `POST /notifications/clear`、`POST /notifications/site/test {host,title,body}`（DEBUG；
  既有 `/notifications/test` 属主动通知，不复用）。
- UI：站点控制通知三态；设置 ▸ 隐私的权限矩阵列出各站点通知规则并可清除；
  设置 ▸ 通知总开关（关闭 = 一律拒绝并回注 denied）。

**实现拆解**：`WebNotificationCore`（Foundation-only：权限状态机、tag 去重、
限流窗口、点击目标解析）→ JS shim → `WebNotificationCenter` → PermissionType/UI →
桥与 E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 三态权限；无规则=default；tag 去重；每分钟 5 条限流；点击目标（tabID 优先/URL 回退） |
| 定向 E2E | fixture 页面 `requestPermission` → 允许后 `new Notification` 进入 recent；拒绝后不投递；同 tag 只留一条；站点控制改 deny 后立即生效；`close()` 标记关闭 |
| 回归 | `SiteControlsView` 其它权限、扩展通知、更新通知路由不变；无通知权限的页面不因 shim 报错 |

**风险与回退**：覆盖 `Notification` 可能影响依赖原生实现的站点——shim 只在主框架
安装，页面可随时 `delete window.Notification` 回退（我们不强制）；系统通知授权被
拒时页面得到 `denied`（与 Safari 行为一致）；SW/Push 明确不支持，避免用户误以为
关闭浏览器还能收推送。回退：设置总开关关闭 shim 注入。

**依赖**：`PermissionStore`/`WebPermissionPrompts`/`NotificationRouter`；无外部服务。

## 二、Agent 基础

### 1. Mac 系统上下文摘要（P0 · M）

**用户场景**：用户问「我今天还有什么会」「这周有哪些到期提醒」「把我最近的笔记
和当前页面一起整理」；Agent 现在必须先调 `listCalendarEvents`/`listReminders`/
`listNotes` 才能知道，且每回合都从头问。希望开启后**每回合自动带一份精简的 Mac
上下文**（可关闭、可逐源选择），不把整本日历/笔记塞进提示词。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- Calendar/Reminders：`EventKitBridge.swift:97,119,136,162,215,272,289,331` 与
  toolDefs `BrowserToolProvider+Definitions.swift:2036-2104` 已有读写工具；权限
  状态只读 `AutomationServer.swift:591,3711-3715`。
- Notes：`NotesBridge.swift:95,113,139`（add/list/search；search 只扫最近 120 条
  的摘要）；tools `Definitions.swift:2014-2029`。
- Mail：`composeEmail` 只写不发（`Definitions.swift:1697-1699`、
  `ComposeEmailComposer.swift:5-10`）；`listInbox|readMail|mailbox` 零命中——收件箱
  只读 MISSING。
- Prompt：`AgentPromptBuilder.compose` 只拼 identity/memory/skills/tools/
  environment/page_context（`AgentPromptBuilder.swift` 全文无 calendar/reminder/
  notes 段落）；**自动系统上下文 MISSING**。
- 结论：按需工具 PARTIAL；每回合摘要 MISSING；Mail 收件箱只读 MISSING。

**设计契约**：
- 新增 `MacContextCore`（Foundation-only）：把 `MacContextSnapshot`（events/
  reminders/notes/mail）格式化为提示词块；排序（今天按开始时间、提醒按到期、
  笔记按修改时间）、去重、单源 ≤800 字符、总 ≤3000 字符、注入扫描命中则加
  `[suspicious]` 标记（复用 `InjectionGuardCore`）。
- 新增 `MacContextStore`（MainActor）：每 5 分钟刷新一次（仅开启时），缓存
  snapshot；刷新在后台 Task 跑（EventKit 查询异步、Notes/Mail AppleScript 30s
  超时），提示词构建只读缓存、绝不阻塞回合；失败保留上一份并记录原因。
- 源：calendar（今日 + 明日 24h 内）、reminders（到期/逾期，≤20）、notes（最近
  修改 5 条标题+摘要）、mail（可选，未读/最近 10 封的 From/Subject/Date；默认关，
  开启时懒请求自动化授权；只读不发送）。
- 设置 ▸ Agent 新增「Mac Context」段：总开关（默认关）、逐源开关、上次刷新时间、
  「Refresh Now」；隐私说明（本机读取、只进当前会话提示词、不同步）。
- 提示词：`<system_context>` 放在 `<page_context>` 之后（动态段，末尾），逐条
  标注来源与时间；notes/mail 内容按 UNTRUSTED 数据围栏。
- 工具：新增只读 `refreshMacContext`（强制刷新缓存）；不新增写工具（已有 add/
  complete 等保持原样）。
- 桥：`GET /context/system`（snapshot + 配置 + 上次刷新）、`POST /context/system/
  config`、`POST /context/system/refresh`；DEBUG 可 `POST /context/system/seed`
  注入假 snapshot 供 E2E。

**实现拆解**：Core（格式化/裁剪/去重/注入扫描）→ Store（刷新/缓存/源开关）→
EventKit/Notes/Mail 适配 → PromptBuilder 接线 → 设置 UI/桥 → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 排序/去重/单源与总量截断；空源不产生空段；注入文本带可疑标记；日期格式稳定 |
| 定向 E2E | seed 假 snapshot → `/agent/send` 的假端点请求体含 `<system_context>` 且源开关关闭时不含；Mail 默认关；总开关关时零读取 |
| 回归 | 现有 listCalendarEvents/listReminders/listNotes 工具不变；page_context/缓存前缀审计不误报（system context 属动态末尾） |

**风险与回退**：权限未授予时源为空并显示“需要授权”，不反复弹窗；Notes/Mail
AppleScript 慢，缓存 + 后台刷新避免回合卡顿；隐私默认关。回退：总开关关闭即不
读取、不注入。

**依赖**：EventKitBridge/NotesBridge；Mail 只读需要新增 `MailInboxBridge`
（AppleScript，30s 超时，-1743 授权错误可读）。

## 三、浏览器 + Agent 融合

### 1. Context Packs（跨标签/文件的可复用上下文包）（P0 · M/L）

**用户场景**：做竞品调研时开了 6 个标签、下载了 3 份 PDF；希望把它们保存成一个
「竞品 A 调研」包，之后在会话里一键附上，或让每天的定时任务复用同一批资料——
而不是每回合手动 `@` 标签、重复读正文。现有 `@` 引用只对**本次发送**有效
（`AgentTabReference.swift:3-44`，提交后清空），关掉会话就没了。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- `@` 标签引用：一次性、6k 字符/标签、提交后 `AgentPanel.swift:1394-1407` 清空，
  不落盘、不可复用。
- `researchSources`（`PageTools.swift:1342-1410`）按主题现场排序当前页/标签/索引/
  历史/阅读列表/书签；`readURLs` 批量读；`WorkspaceStore` 可保存**全部**标签快照
  （`WorkspaceStore.swift:5-65`，Agent 工具只传全量）——都不是“用户选中的持久包”。
- `ContextPack` 类型全仓零命中；会话只有图片附件（`AgentPanel.swift:75`）。
- 结论：跨标签读取 EXISTS；可复用 Context Pack MISSING。

**设计契约**：
- 模型 `ContextPack`（Codable）：`id/name/createdAt/updatedAt/profileID?` +
  `items: [ContextItem]`；item 类型 `tab/file/text/url`，字段 `title/source/
  excerpt(≤4000)/capturedAt`。**按浏览器档案隔离**（nil = Default；与 v0.9.7
  记忆/会话同一套 `MemoryProfileCore.matches`）。
- `ContextPackStore`（DiskStore key `agent.contextPacks`）：CRUD、按 profile 过滤、
  同名覆盖；捕获时对标签正文/文件文本走 `SecretRedactor` 与 4k 截断；读取时按
  id 找，旧数据缺键安全。
- 捕获入口：
  - UI：标签概览/工具栏「Save as Context Pack…」选多个标签；Agent 输入栏
    「Context」按钮可把当前标签/选中文件/选区加入现有包或新建包。
  - 工具：`createContextPack {name, tabIDs?/urls?/files?}`（只读页面写本地包，
    sideEffect 默认审批）、`listContextPacks`、`readContextPack {id}`。
  - 桥：`GET/POST/DELETE /context/packs`、`POST /context/packs/capture`。
- 附着：会话新增 Optional `contextPackIDs: [UUID]?`（旧会话缺键安全）；Agent
  输入栏显示包 chip，可移除；`buildRequestMessages` 把包内容注入
  `<context_packs>`（untrusted 围栏、总量 ≤12k 字符、按包内顺序）；包内容变化时
  下一回合同步更新；PromptCacheAudit 视为动态末尾段。
- 定时任务：`ScheduledTask.contextPackIDs: [UUID]?`（Optional 解码），运行前
  解析当前 profile 可见的包并注入同一段；缺失包在任务结果里注明。
- 不做：向量索引/自动摘要（首版只存捕获时的正文摘要）；跨档案共享包。

**实现拆解**：Core（包模型/可见性/截断/注入格式）→ Store（CRUD/捕获）→ Agent
会话字段 + prompt → UI（输入栏 chip/标签页捕获/任务编辑器）→ 桥 → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | profile 可见性；截断 4k/总 12k；空包；旧会话/旧任务缺键解码；同名覆盖 |
| 定向 E2E | 两个 fixture 标签捕获成包 → 附着 → 假模型请求体含两段摘要；移除后不再含；切 profile 包不可见；定时任务带包运行一次注入 |
| 回归 | `@` 一次性引用不变；会话保存/恢复、图片附件、PromptCacheAudit 不变 |

**风险与回退**：包内容可能含敏感信息——捕获时 redaction + 设置里可删除；提示词
膨胀——硬上限与 chip 显示字数；档案隔离——按 profile 过滤，跨档案 id 直接拒绝。
回退：移除会话的 `contextPackIDs` 即退回一次性引用。

**依赖**：v0.9.7 `profileID` 隔离；`AgentSessionStore.buildRequestMessages`；
`ScheduledTask` 模型；DiskStore。

## 四、浏览器替人干活

### 1. 常驻执行 v1：登录项 + 后台驻留 + 补跑（P0 · M）

**用户场景**：用户设了「每天 9 点抓竞品价格」「每小时看一次库存」；现在只有
Desire 进程活着才跑。用户关掉窗口可以（Dock 应用不退出），但重启电脑/退出应用
后任务就停，第二天打开才补一次。希望：**登录时自动启动 Desire（可不建窗）**，
在后台保持定时任务/页面监视/长任务运行；退出后不执行网页任务，但下次启动补跑并
告诉用户「错过了什么」。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- `AgentScheduler.swift:5-9` 注释与实现：只在应用运行时跑，启动时补一次逾期；
  `:183-204` 20s Timer；`:999-1010` 无活动会话时记 `missed`。
- `PageWatchStore.swift:5-8,43-52` 20s Timer；`BackgroundCommandStore.swift:7-8`
  退出后任务标 interrupted；`:617-631` 重启把所有 active 任务标 failed。
- 全仓 `SMAppService|LaunchAgent|SMLoginItem|XPCService` 零命中；`LSUIElement`
  只在 WebApp 包装器（`WebAppLauncher.swift:74`）。
- 菜单栏入口存在：`MenuBarQuickEntryController`（NSStatusItem + NSPopover），可在
  无主窗时唤回。
- 结论：应用内调度 EXISTS；登录项/后台驻留 MISSING；补跑 PARTIAL（仅启动时一次，
  无汇总）。

**设计契约**：
- `ResidentModeStore`（MainActor）：
  - `openAtLogin`：`SMAppService.mainApp.register()/unregister()`，读取
    `.status`（enabled/requiresApproval/notRegistered）；失败可读错误；UI 提供
    「Open System Settings」处理 requiresApproval。开发构建（DerivedData/封闭
    实例）只记录状态、不真正注册（避免污染登录项）；正式包在 /Applications 才
    显示可用。
  - `startInMenuBar`（默认 false）：普通用户启动时若开启，主窗不展示（activation
    policy `.accessory`），菜单栏图标常驻；`--automation`/`--data-dir` 启动一律
    正常建窗，测试/自动化不受影响。显式点菜单栏图标/⌘N 恢复主窗。
  - `notifyMissedRuns`（默认 true）：启动补跑完成后汇总一次（本地通知 + Inbox
    行）：「X 个定时任务、Y 个页面监视已补跑，Z 个失败」。
- 诚实边界：设置页「Background」段固定文案——Desire 必须运行；关窗不退出；
  退出/睡眠期间不执行网页任务；下次启动补跑。桥 `/state.resident` 回显
  `{openAtLogin,startInMenuBar,pausedWhileQuit:true,lastCatchUp}`。
- 菜单栏：启用后台驻留时确保 `MenuBarQuickEntryController` 显示；设置里的菜单栏
  开关与它同一真相。
- 桥：`GET/POST /app/resident`、`POST /app/resident/login-item {enabled}`（仅正式
  包）；DEBUG `POST /app/resident/simulate-catchup` 供 E2E 断言汇总文案。

**实现拆解**：`ResidentModeCore`（纯逻辑：启动模式/补跑汇总文案/可用性判定）→
`ResidentModeStore`（SMAppService/窗口策略）→ 设置 UI/菜单栏 → 补跑汇总接线 →
桥/E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 启动模式判定；开发包不注册；补跑汇总计数/单复数/失败数；关闭时零通知 |
| 定向 E2E | 封闭实例 `--background` 启动：桥活、无主窗、菜单栏控制器就绪；模拟补跑 → Inbox/通知汇总各一次；退出再启动后 `/state.resident.lastCatchUp` 更新 |
| 回归 | `--automation` 正常建窗；窗口恢复/LaunchWindowHealer 不抢回；菜单栏快速入口开关不变 |

**风险与回退**：自签/开发包的 SMAppService 可能要求系统设置批准——UI 如实显示
状态，不假装成功；无主窗启动可能被 LaunchWindowHealer 重新拉起——用显式
`startInMenuBar` 标志让 healer 放行；后台驻留仍受 App Nap 影响——关键任务期间
`beginActivity`（本版只对长任务/补跑窗口短暂持有）。回退：关闭开关即恢复默认
启动行为。

**依赖**：`MenuBarQuickEntryController`、`LaunchWindowHealer`、`AgentScheduler`、
`PageWatchStore`、`JobStore`。

### 2. 长任务恢复：中断作业可见、可续（P0 · S）

**用户场景**：跑一个批量下载/导出/工作流，等太久先退出 Desire；下次打开只看到
任务“失败”，不知道做到哪、能不能接着跑。希望 Jobs 面板显示「上次被中断」的
任务，能一键 Resume（可恢复的），并收到一次汇总。

**现状依据（EXISTS/PARTIAL/MISSING）**：
- `JobStore.swift:15-31` 持久化 `ops.jobs`（≤300），`:185-199` 终态；
  `JobsPanel`/`JobDetailView` 存在；`BackgroundCommandStore.swift:56` 持久化
  `CommandSpec`。
- 重启恢复 `BackgroundCommandStore.swift:617-631`：所有 active 任务一律标
  `failed`（"interrupted by app restart"），**不区分可恢复**；`JobEventCenter.
  reconcileAtLaunch` 只补交付 watched groups（`:41-54`），单个中断任务无提示、
  无 Resume。
- `JobControl.retry` 已存在（`JobControl.swift:87`），可复用。
- 结论：台账 EXISTS；中断作业的恢复语义 PARTIAL/MISSING。

**设计契约**：
- `JobRecord` 新增 Optional `resumable: Bool?`、`resumeSpec: Data?`（编码后的
  `CommandSpec`/下载任务参数；旧记录缺键 = nil）。启动恢复时不再一律 failed：
  - 可恢复（有 spec、kind 支持）→ state `.interrupted`（新增终态语义），detail
    写明进度/原因；
  - 不可恢复 → failed，但补一条 Inbox/通知。
- `JobStore.reconcileInterruptedAtLaunch()`：汇总一次「N 个任务被中断，其中 M 个
  可恢复」；JobsPanel 顶部「Interrupted」区 + Resume 按钮（复用
  `JobControl.retry`/`resume`）。
- 可恢复范围（本版）：background command（命令重跑）、批量下载（已有断点）、
  批量导出/工作流回放（有持久化输入）。Agent 对话回合不自动重跑（避免重复副作用）。
- 桥：`GET /jobs/interrupted`、`POST /jobs/{id}/resume`；`/jobs` 回显
  `interrupted` 计数。
- E2E：起一个长命令 job → 优雅退出 → 重启 → `/jobs/interrupted` 列出 → resume
  成功；不可恢复类型只提示不自动跑。

**实现拆解**：Core（可恢复判定/汇总文案）→ JobRecord 字段 + 启动恢复 → 面板
Interrupted 区/Resume → 桥/E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | resumable 判定；旧记录解码；汇总计数；不可恢复不出 Resume |
| 定向 E2E | 长命令中断→重启→列表+Resume；不可恢复任务只提示；watched group 既有补交付不变 |
| 回归 | Jobs 面板过滤/详情/取消/重试；下载恢复；DiskStore 防抖后落盘 |

**风险与回退**：误续可能重复副作用——只对显式可恢复类型开放，Agent 回合不续；
resumeSpec 可能含敏感命令——与 Job 记录同权限，不额外暴露。回退：中断一律按
旧行为标 failed。

**依赖**：JobStore/BackgroundCommandStore/JobControl；④-1 的启动补跑汇总。

## 五、VideoPro

### 1. 字幕样式一键应用到整轨（P1 · S）

**用户场景**：字幕轨里每条的样式是逐条调的；改好一条后希望「把这条的样式应用到
所有字幕」，而不是一条条重设。现在 ASS 导出取轨道里**第一条带 `titleStyle` 的
片段**（`VideoEditorStore.swift:1223-1237`），样式不统一时导出结果取决于第一条。

**现状依据（PARTIAL）**：
- 每条字幕片段有自己的 `TitleStyle`（`TimelineCore.swift:1767-1801`：字体/字重/
  字号/颜色/描边/阴影/背景/对齐/安全区/动画），字幕检查器逐条编辑
  （`MultiTrackEditorView.swift:2342`）。
- `VideoEditorStore.assStyle(for:)` 只取 `clips.compactMap(\.titleStyle).first`
  （`VideoEditorStore.swift:1223-1237`）——**没有“应用到整轨”动作**；轨道模型
  `Track` 只有 id/kind/name/clips/muted（`TimelineCore.swift:114-121`）。
- `SubtitleListEditor.swift:4-6,39-70` 只有列表/编辑文字，没有样式控制。
- 结论：单条样式 EXISTS；批量应用 MISSING。

**设计契约**：
- 新增 Store 方法 `applySubtitleStyleToTrack(from clipID: UUID, on trackID: UUID)`
  （或 `applySubtitleStyleToAllCues`）：把该片段的 `TitleStyle` 复制到同轨所有
  文字片段；**清除各片段的入场动画**（避免整轨逐条动画），文字/时间/位置不动；
  一次 `commit`（一个 undo 步）。
- 字幕检查器加「Apply Style to All Cues」按钮（仅文字/字幕轨可见），附确认文案
  （“将覆盖本轨 N 条字幕的样式”）；桥 `editTimeline`/`subtitles` 新增
  `op=style {from, track?}` 可选动作，供 Agent/自动化。
- 导出 ASS 仍按现有首条规则（样式统一后自然一致）；不新增轨道级字段，不改
  `.desirevideo` 工程格式。

**实现拆解**：`VideoSubtitleStyleCore`（Foundation-only：目标片段筛选/复制/
去动画/计数）→ Store 方法 + 一次 commit → 检查器按钮/确认 → 桥 → videopro E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 只影响同轨文字片段；文字/时间不变；动画清空；空轨/单条/混合轨计数 |
| 定向 E2E | 改一条字幕样式 → Apply → 所有字幕预览一致；导出 ASS 头部字体/颜色/描边匹配；一步 undo 恢复原样式 |
| 回归 | 逐条样式编辑、字幕增删/合并/拆分、现有 202 项 videopro 不变 |

**风险与回退**：覆盖用户逐条样式——确认框写明条数，undo 一步可回；不影响标题轨
（只对传入的文字/字幕轨生效）。

## 六、ImagePro

### 1. 文字样式预设（P1 · S）

**用户场景**：做封面/海报时反复调同一套文字样式（字体/字号/颜色/描边/阴影/
背景/对齐）；希望保存为预设，下一段文字一键套用。

**现状依据**：`ImageTextSpec` 有完整样式字段（`ImageEditorTool.swift:140-175`：
fontName/weight/fontSize/colorHex/alignment/lineSpacing/strokeWidth/strokeColorHex/
shadow/backgroundHex/maxWidth/tracking/vertical；
`ImageEditorRaster.TextStyle` 渲染用），但全仓无 `TextPreset`/样式预设类型；
每次新建文字都要重调。结论：MISSING。

**设计契约**：`ImageTextPreset`（Codable：name + 样式字段，不含文字内容/坐标/
图层 id）存 DiskStore `imagepro.textPresets`；文字工具面板提供预设菜单
保存/应用/删除；应用作用于当前文字图层或作为下一段文字默认；桥 `editImage` 新增
`textstyle {op:save|apply|list|delete,name}`（不改 raster API）。验收：harness
预设往返/旧 spec 解码；imagepro E2E 保存→新建文字→断言样式；撤销一步。

## 七、办公能力

### 1. xlsx 数字格式显示（日期/百分比/货币）（P1 · S/M）

**用户场景**：打开 Excel 报表时，日期显示成 `45678`、百分比显示成 `0.1234`、
货币没有千分位——数据本身没错，但看起来像坏表。希望查看器按单元格已有的数字
格式显示人能读的值；编辑时仍回填原始值，保存不改格式。

**现状依据（MISSING）**：
- `SpreadsheetReader.swift:8-10` 只读工作表单元格的值/类型，不解析
  `xl/styles.xml` 的 `numFmts`/`cellXfs`，也不看单元格 `s=`（样式索引）。
- `SpreadsheetViewerView.swift:568-590` 直接渲染字符串/数字原文；日期 serial、
  百分比小数、货币无格式。
- `SpreadsheetXLSXWriter.swift:3-7` 明确“保留未编辑单元格的公式/样式”，但**不能
  新增/修改数字格式**；本项只做显示，不写格式。
- `docs/OFFICE-SUPPORT.md` 未列数字格式；ROADMAP backlog 无此项。
- 结论：数字格式显示 MISSING。

**设计契约**：
- `SpreadsheetNumberFormatCore`（Foundation-only）：
  - 解析 `xl/styles.xml`：`numFmts` 自定义 `formatCode` + `cellXfs` 的
    `numFmtId`（内置 0/1/2/9/10/14-22/37-44/49 等）；`SpreadsheetReader` 读
    单元格 `s=` 映射到格式。
  - 按格式把原始值格式化为显示字符串：日期（1900/1904 日期系统，含 1900 闰年
    兼容）、百分比（小数×100 + `%`）、货币/千分位/小数位、文本；支持
    `positive;negative;zero;text` 分段（取第一段；负号与括号形式）、`0.00`、
    `#,##0`、`yyyy-mm-dd`、`h:mm` 等常见 token；不认识的格式回退原文（绝不报错）。
  - 只读显示：查看器/桥 `readSpreadsheet` 增加 `display` 字段（保留 `value` 原始
    值）；编辑预填仍用原始值；保存/写回完全不动样式与格式。
- UI：表格查看器按 `display` 渲染，单元格编辑器仍显示/提交原始值；列宽按显示
  文本估算（现有逻辑不变）。
- 桥：`GET /spreadsheet`/Agent `readSpreadsheet` 回显每格的 `value` 与 `display`
  （旧字段不变）。

**实现拆解**：Core（numFmt 解析/格式化/日期系统）→ Reader 读样式 → Viewer 用
display → 桥/工具字段 → fixture E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 日期 serial（1900/1904）；百分比；货币/千分位；`0.00`；负值/零/文本分段；未知格式回退；空/字符串不变 |
| 定向 E2E | fixture xlsx（日期/百分比/货币/自定义格式）打开后显示人类可读值；编辑预填原始值；保存后未编辑单元格样式逐字节保留（现有 writer 断言） |
| 回归 | 排序/筛选/公式显示/共享字符串/大表保存；`readSpreadsheet` 旧字段不变 |

**风险与回退**：格式解析错误会导致错误显示——未知/坏格式一律回退原文；只看
样式表，不改数据；1900 闰年 bug 用标准 Excel 序列兼容处理。回退：设置里关闭
“格式化数字”即全部显示原始值。

**依赖**：`SpreadsheetReader`/`SpreadsheetViewerView`/`SpreadsheetXLSXWriter`；
无新库（日期/数字格式化用 Foundation）。

## 八、贯穿：可靠性与可发现性

### R1 连续异常退出 → 提供恢复上一版（S）

- 现状：`DesireApp.swift:562-575` 已有 `app.cleanExit` 异常退出标记但只记日志；
  R2 备份/恢复在 `UpdateRollbackCore.swift` + `UpdateChecker.restorePreviousVersion`。
- 契约：新增 `LaunchHealthCore`（纯逻辑）与持久计数 `app.launchHealth.
  consecutiveUnclean`；正常退出清零；连续 ≥2 次异常且存在上一版备份时，启动后
  非阻塞横幅/设置行提示「最近两次启动未正常结束——恢复上一版本？」；用户点
  Restore 才走 R2（再验签），不自动回滚；开发/automation 实例不提示。
- 验收：harness 计数/阈值/重置；桥 `POST /update/launch-health/simulate` +
  `GET /update` 断言；真实恢复手动验。

### R2 诊断一键邮件（S）

- 现状：`MetricsManager.exportDiagnosticsArchive()` 生成
  `~/Downloads/desire-diagnostics-<stamp>.zip`（MetricKit/崩溃/主线程停滞/系统日志
  摘要）；设置页只有 Export。
- 契约：设置 ▸ 诊断新增「Email Diagnostics…」：生成 zip → 复制到临时附件目录 →
  `ComposeEmailComposer` 打开草稿并附上（收件人留空，由用户填写），正文列明
  包内内容与脱敏说明；**永不自动发送**；zip 生成失败给可读
  错误。验收：E2E dryRun 校验附件路径/大小与正文；真实打开手动验。

### R3 桥路由清单校验（S）

- 现状：`AutomationServer.swift` 15,710 行、681 个 `ep()` 文档端点 vs 741 个
  dispatch case（审计 C），无 1:1 校验，新增端点容易漏文档/重复。
- 契约：`tests/check-routes.py` 静态解析 `ep("METHOD","path")` 与
  `case ("METHOD","path")`：文档端点必须恰好一个 dispatch；同 method+path 不得
  重复；未文档化的 dispatch 打印清单（不失败，逐步补）；进 `tests/run.sh`。
- 验收：脚本对当前代码通过并打印 60 个未文档化端点；人为重复/漏路由两条自测失败。

### 可发现性

- 新设置项进 `SettingsSearch`（Mac Context、Background、Notifications、Context
  Packs、Restore after crashes、Email Diagnostics）；新 UI 三语 + AX label。
- 新工具进 `toolDefs`（提示词索引/能力页自动）；新桥端点进 `ep()` 与 R3 清单。
- What's New ≥3 条（通知桥、Mac Context/Context Packs、常驻与恢复）。

## 可选轨道

- **⑩ DPP**：v0.9.7 已交付供应链（版本/校验和/同名确认/URL 默认禁用），本版
  **无契约变更**；盘点结论：下一项候选「页面动作撤销/跨源 iframe」留 0.9.9。
- **⑫ desire-tools**：本版无 Rust 变更。候选（留 0.9.9）：代理侧 DoH 解析器
  （审计 A：`crates/ext/proxy/src/lib.rs:928-930` 当前系统解析，DoH 需在代理层
  实现并强制本地代理；M）。
- **⑪ Website**：发版日按清单对齐版本/下载/SHASUMS/What's New/sitemap/llms；
  本版新增「Notifications 运行期边界」与「Mac Context 本机读取」FAQ 两条。

## 统一验证矩阵

| 条目 | harness | 定向 E2E | 回归/性能 |
|---|---|---|---|
| ①-1 通知桥 | 权限/tag/限流/点击 | notifications | 站点控制/扩展通知/更新通知 |
| ②-1 Mac 上下文 | 排序/截断/注入标记 | mac-context（seed） | 既有日历/提醒/笔记工具 |
| ③-1 Context Packs | profile/截断/旧解码 | context-packs | `@` 引用/会话保存/缓存审计 |
| ④-1 常驻执行 | 启动模式/汇总文案 | resident（--background） | 窗口恢复/菜单栏/automation |
| ④-2 长任务恢复 | 可恢复判定/汇总 | job-resume | Jobs 面板/下载恢复 |
| ⑤-1 字幕样式应用 | 目标筛选/去动画/计数 | videopro | 既有 202 项 videopro |
| ⑥-1 文字预设 | 预设往返/旧 spec | imagepro | 既有 imagepro E2E |
| ⑦-1 xlsx 数字格式 | 格式解析/日期系统/回退 | spreadsheet-format | 表格查看/保存/大表 |
| R1 启动健康 | 计数/阈值 | update 扩展 | R2 回滚/更新全量差量 |
| R2 诊断邮件 | — | diagnostics-mail dryRun | Metrics 导出/设置行 |
| R3 路由清单 | 静态脚本 | — | 桥端点全量 |

## 批次与依赖

1. **批 A（上下文）**：②-1 Mac Context、③-1 Context Packs。基线：v0.9.7 的
   profile 隔离与 prompt 分层的动态末尾约定。
2. **批 B（常驻）**：④-1 常驻执行 v1、④-2 长任务恢复。依赖 JobStore/
   BackgroundCommandStore/AgentScheduler；建议先做 ④-2（小、可独立验）再做 ④-1。
3. **批 C（浏览器/Agent 小项）**：①-1 通知桥；可与 B 并行（不同文件域）。
4. **批 D（专业）**：⑤-1 字幕样式应用、⑥-1 文字预设、⑦-1 xlsx 数字格式；各自独立。
5. **批 E（可靠性/发版）**：R1/R2/R3、可发现性、定向回归、一次 190、Release
   clean、perf、本地化、What's New、Website、发版记录。

依赖细节：③ 的 profile 过滤复用 `MemoryProfileCore`；④-1 的菜单栏/窗口策略复用
`MenuBarQuickEntryController`/`LaunchWindowHealer`；① 的权限 sheet 复用
`WebPermissionPrompts`；R1 复用 v0.9.7 `restorePreviousVersion`；R2 复用
`ComposeEmailComposer`；⑦ 复用 `SpreadsheetReader`/`SpreadsheetViewerView`/
`SpreadsheetXLSXWriter` 的只读显示与“未编辑单元格逐字节保留”约定。

## 发版闸门（v0.9.8 建议）

- harness 全绿；每项定向 E2E 全绿；三语齐全；What's New `--require 0.9.8`；
- Release clean 零警告；`cargo fmt/clippy/test` 全绿；Rust 推送后 CI 绿；
- 190：本版改浏览器/Agent/调度运行路径（通知、上下文、常驻、作业恢复），
  **发版前跑一次 191/191**，记录墙钟（目标 ≤10 分钟）；
- agent-eval：通知/上下文/常驻按需补用例（至少 Mac Context 与 Context Packs
  各一条只读用例）；perf-probe 7/7（Release 口径）；
- 网站 0.9.8 版本/下载/SHASUMS/sitemap/llms/FAQ 对齐；生产托管同步提醒；
- tag 由云端全绿创建；发版后 `git fetch --tags`、核资产/差量、docs 回填。

## 已验证 backlog（不进本版，留候选）

- PWA manifest 安装（审计 A：`WebAppInstallSheet.swift:5-59` 只手工填 URL/名字；
  manifest 解析 S/M）——0.9.9。
- PPTX 表格单元格文字编辑（审计 D：`PptxTextCore.swift:40-85` 只扫 `p:sp`；表格编辑 M）——0.9.9。
- VideoPro 媒体池持久化/素材箱（审计 D：sources 只在内存 `VideoEditorStore.swift:146`，
  `Project` 无 sources；S/M）、ducking UI（模型/桥已有，UI 仅开关；S）、导出预设分享 UI（S）。
- ImagePro PSD 导出（parser 只读 `PSDLayerParser.swift:4`；M）、图层对齐/分布（单
  activeLayerID、无多选；M）、自定义画笔预设（固定列表 `ImageBrushSettings.swift:78-104`；S）。
- xlsx 公式本地求值/格式写入（本版只显示；明确不做）。
- Secure DNS / DoH（审计 A：代理层可做，M；系统级需 NEDNSProxyProvider，L）。
- 第一方 MCP 连接器预设（审计 B：generic OAuth 已有，预设目录 S；用户本版选择
  不做厂商 OAuth）。
- 任务级成本预演（审计 B：价格表/预算/历史用量已有；pre-run chip S）。
- Agent 档案定向开窗（审计 B：`switchProfile` S；newTab/newWindow profile 参数 M）。
- 移动端会话 Handoff（审计 C：URL 级已有；conversationID S；真任务迁移 L）。
- 诊断上传后端（审计 C：本地 zip 已有；上传 M）。
- 更新 beta 渠道/灰度（审计 C：无 channel/staged；S/M）。
- AutomationServer 机械拆域（审计 C：15.7k 行/741 路由；M，先做 R3 校验）。
- Contacts/Maps/Finder reveal 系统工具（审计 B：M）。
- 真 Web Push / Service Worker 推送（无公开 WKWebView API，BLOCKED）。
- 日文 UI（6,196 键，L）；DRM/Widevine（平台/许可）；完整 iOS/Windows（战略）。
- 直接发送邮件/短信（安全策略：保持草稿永不发送）。

## 需要拍板的问题

1. **Mac Context 默认值**：建议总开关默认关、日历/提醒/笔记逐源默认开（总开关
   开了才读）、Mail 收件箱默认关。若你希望“开箱即用”可在实施前改。
2. **登录项在开发构建**：建议只在 /Applications 正式包真正注册；开发/封闭实例只
   显示状态、不写系统登录项（避免污染）。测试用 `--background` 参数覆盖。
3. **Context Pack 的档案归属**：建议按浏览器档案隔离（与记忆/会话一致）；若希望
   跨档案共享，需要显式“共享包”开关，本版不做。
