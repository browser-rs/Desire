# Desire 浏览器能力缺口报告（2026-12-10 · v0.9.13 基线）

> 目的：在 v0.9.13 实现基线上，复核 `docs/BROWSER-GAP-ANALYSIS-2026-12.md`
> （v0.9.6 基线）的 T1–T22 / G1–G16，并记录 v0.9.7–v0.9.13 新产生或暴露的缺口。
>
> **基线**：`main` 提交 `9e556dbb`（v0.9.13 冻结版本，构建 654）。
> **重要状态**：v0.9.13 的云端发版（run `48561281103`）在构建阶段被**取消**，
> tag/release 均未创建。
> 取消原因不是构建失败，而是本报告 §5 的 N1–N3：常驻续跑的关键安全接线尚未完成，
> 按「补完再发」的口径不应发布。
>
> **方法**：代码审计 + `grep` 零命中复核 + 现有测试结果；不把 CHANGELOG 当证据。
> 本报告区分：
> - **EXISTS**：类型/入口存在且被生产路径调用；
> - **PARTIAL**：有实现但有明确边界；
> - **SCAFFOLD**：类型/UI 存在，但关键生产路径没有接线（本版新增类别）；
> - **MISSING / PLATFORM-BLOCKED**。
>
> **现有闸门（v0.9.13，本机）**：harness 6035/0；定向 E2E 26/26；下载续传 6/6；
> 190 全量 191/191（216s）；release 冒烟 39/39；Debug clean build 零警告。
> 这些闸门**没有**覆盖常驻进程级副作用/租约/审批续跑（见 N15）。

---

## 0. 一句话结论

**传统浏览器主干的「信任与分发」仍是最大外部短板；AI 侧的能力面继续领先，但
v0.9.13 把「常驻/无人值守」的承诺提前写进了产品叙事，而检查点、副作用账本、
租约、审批续跑这些安全路径还停留在脚手架阶段。**

因此下一版不应再加新的大功能，而应先把「常驻执行」做成**可证明安全**：
每个工具调用前后有检查点、有幂等账本、有真正的跨进程租约、审批在重启后仍可继续；
否则一次崩溃/重启就可能重复发信、重复提交或重复下单。

---

## 1. 与 v0.9.6 报告的差异：已关闭/已改善

| 旧 ID | v0.9.6 结论 | v0.9.13 结论 | 主要依据 |
|---|---|---|---|
| T4 | 第三方 Cookie 选项与引擎行为不一致 | **已修**：设置文案诚实化、追踪保护默认开 | `CookiePolicyCore.swift:9-13`；`PrivacyModeStore.swift:101-113`；`ContentBlockerStore.swift:41-44` |
| T8 | 同步仅自托管 | **已修**：默认托管服务 + 登录/注册 | `SyncStore.swift:74`；`SyncSettingsSection.swift:72-107` |
| T11 | PWA 只解析部分 manifest | **PARTIAL**：manifest 解析/安装已做；display/theme 仍未作用于窗口 | `WebAppManifestCore.swift:3-88`；`WebAppWindowView.swift:34` |
| T13 | 无 DoH | **PARTIAL**：本地代理层 DoH；直连流量仍走系统 DNS | `LocalProxySettings.swift:95-98,171-192`；`crates/ext/proxy/src/lib.rs:60-68` |
| T14 | 无访客/指纹防护 | **PARTIAL**：访客窗口已做；指纹随机化仍无 | `WindowBrowsingContext.swift:42-47,66-72` |
| T16 | 无投屏/Now Playing | **PARTIAL**：Now Playing/媒体键已做；AirPlay 仍无 | `NowPlayingController.swift:28-37,113` |
| T5/T18 | 无站点通知 | **PARTIAL**：运行期页面通知桥已做；Web Push 平台不可用；Web App 壳未接通知 handler | `web-notifications.js:1-7`；`WebView.swift:591-597`；`WebAppWindowView.swift:135-158` |
| T3 | 扩展只有本地导入、无权限/签名 | **PARTIAL**：权限清单、安装前确认、包 SHA-256/Ed25519 目录校验已做；商店/nativeMessaging/完整 MV3 仍缺 | `PluginPackageCore.swift:66-83`；`MSExInstaller.swift:18-36,345-353`；`PluginCatalogStore.swift:72-115` |
| T21 | DPP 适配包只有 https | **PARTIAL**：可选 checksum/版本 diff/新 URL 默认禁用；仍非强制签名 | `DPPAdapterStore.swift:299-352` |
| G1 | 应用关闭不能执行 | **PARTIAL**：LaunchAgent 隐藏唤醒 + 常驻作业骨架；不是 daemon，睡眠/关机不保证 | `ScheduledWakeController.swift:7-9,60-108`；`ResidentJobCoordinator.swift:39-62` |
| G2 | 记忆/会话不按档案隔离 | **PARTIAL**：读/历史已按档案；写入仍有 Default 泄漏 | `MemoryProfileCore.swift:9-19`；`AgentPanel.swift:812-814` |
| G3 | 无出站邮件/消息 | **PARTIAL**：`sendEmail` 只走 Mail.app；普通网页 type+click 不算 outbound | `MailBridge.swift:109-115`；`OutboundCore.swift:72-135` |
| G4 | 无消费授权 | **PARTIAL**：只覆盖 DPP checkout + `place-order`；普通商户无金额/商户限额 | `PurchaseCore.swift:193-243` |
| G5/G11 | 无价目/任务级预演 | **PARTIAL**：输入预演/任务预报有了；仍需用户手填单价 | `CostPreflightCore.swift:5-19`；`TaskCostForecastCore.swift:1-9` |
| G6 | Agent 不能按档案开窗 | **已修**：`newTab/newWindow/switchProfile/listProfiles` | `Definitions.swift:1012,1020,1024,1135`；`ProfileTargetCore.swift:6-43` |
| G9 | 无来源污点 | **PARTIAL**：启发式注入检测 + 危险动作再确认；无跨回合数据流污点 | `InjectionGuardCore.swift:16-30,63-75` |
| G14 | 无按站点关闭记忆 | **PARTIAL**：开关有；缺少「本站一键遗忘」 | `AgentMemoryStore.swift:493-501,716-726` |
| G15 | 无第一方连接器 | **PARTIAL**：Mac 本地 Calendar/Notes/Mail 只读；Gmail/Slack/Notion/Teams 仍无 | `MacContextCore.swift:30-45,87-143` |
| 旧 #34 | 云端 release 无 clippy | **已修**：release.yml 已含 clippy | `.github/workflows/release.yml:38-41` |

**仍然成立**：T1 Passkeys、T2 Developer ID/公证、T12 拼写检查、T22 WebRTC 网络层 kill switch、T9 移动/跨平台定位、T15 DRM、G10 免提语音、G12 应用内 eval、G13 通讯录/地图/电话、G16 团队/SSO。

---

## 2. 传统浏览器缺口：v0.9.13 复核（T1–T22）

| # | 缺口 | v0.9.13 | 关键证据 / 仍缺什么 | 优先级 |
|---|---|---|---|---|
| T1 | Passkeys/WebAuthn | **MISSING（平台）** | Swift 零命中；`Desire.entitlements` 无 web-browser key；`docs/PASSKEYS.md:3`。缺 Apple entitlement | P0 外部 |
| T2 | Developer ID + 公证 | **MISSING（平台）** | `scripts/sign-app.sh:48-50` 仍自签；无 `notarytool/stapler`；`docs/SIGNING.md:17` 仍要 `xattr -cr` | P0 外部 |
| T3 | 扩展商店/nativeMessaging/MV3 | **PARTIAL** | 权限/校验和/签名/目录已做；无 Chrome Web Store、无 nativeMessaging host、MV3 只 inline service worker | P0 |
| T4 | Cookie 诚实性 | **FIXED** | 见 §1 | 关闭 |
| T5 | Web Push | **PARTIAL/平台** | 运行期页面通知桥；无 PushSubscription/PushManager，WKWebView 无公开 push API | P1 |
| T6 | Safe Browsing 开箱即用 | **PARTIAL** | 仍默认关；只有 PhishTank 且需用户 key，无恶意软件源 | P1 |
| T7 | 迁移完整性 | **PARTIAL** | 密码 CSV、书签/历史导入；支付卡/自动填充无导入，无统一向导 | P2 |
| T8 | 托管同步 | **FIXED** | 默认 `api.mankong.icu/v9` + 登录/注册 | 关闭 |
| T9 | 移动/跨平台 | **MISSING（定位）** | iOS 只有 Remote；无 Win/Linux | 定位取舍 |
| T10 | 语言覆盖 | **PARTIAL** | en/zh-Hans/zh-Hant；ja 仅 65 条且未进闸门 | P2 |
| T11 | 标准 PWA | **PARTIAL** | manifest 解析/安装；display-mode/theme 未应用 | P2 |
| T12 | 拼写检查 | **MISSING** | Swift 侧 `spellcheck/NSSpellChecker` 零命中 | P2 |
| T13 | DoH | **PARTIAL** | 仅代理流量；直连仍系统 DNS | P2 |
| T14 | Guest/指纹 | **PARTIAL** | 访客已做；无 canvas/指纹随机化 | P2 |
| T15 | DRM/Widevine | **平台/未验收** | 无 Widevine/PlayReady；HLS 下载跳过 FairPlay | 定位 |
| T16 | AirPlay/Now Playing | **PARTIAL** | Now Playing 已做；AirPlay 零命中 | P2 |
| T17 | DevTools Sources/Security | **PARTIAL/平台** | 只有 Console/Network/DOM/Perf/Recorder；外部 Safari Inspector；Sources/Security 依赖私有 API | P2 |
| T18 | Web App/站点通知 | **PARTIAL** | 站点权限/提示已做；Web App 壳未注册 `desireNotify` handler，通知会丢 | P2 |
| T19 | 下载信誉 | **PARTIAL** | 仅高危扩展名/MIME 二确认；无云端信誉/隔离扫描 | P2 |
| T20 | Safari 旧扩展导入文案 | **PARTIAL** | UI 仍写 `.safariextension`；安装器仍强制 `manifest.json`，`Info.plist` 不解析 | P2 |
| T21 | DPP 适配包供应链 | **PARTIAL** | 可选 sha256/版本 diff；无强制签名/固定版本 | P1 |
| T22 | WebRTC kill switch | **PARTIAL** | 只主框架 JS 置空；iframe/worker 可绕过，无网络层 | P2 |

### 2.1 传统侧结论

- **主干已不是问题**：标签/书签/历史/密码/下载/PDF/阅读/翻译/同步/更新/恢复都在，
  且部分更强。
- **真正的分发门槛**仍是：签名/公证（T2）、Passkeys（T1）、扩展生态（T3）、
  Web Push（T5）、迁移完整性（T7）。其中 T1/T2 是外部账号/entitlement，T5 是平台。
- **可立即做且高价值**：T3 的 nativeMessaging/商店边界、T6 默认安全、T7 支付卡/自动填充
  导入、T18 Web App 通知接线、T20 文案、T21 强制校验。

---

## 3. AI 浏览器缺口：v0.9.13 复核（G1–G16）

| # | 缺口 | v0.9.13 | 关键证据 / 仍缺什么 | 优先级 |
|---|---|---|---|---|
| G1 | 关闭/休眠后执行 | **PARTIAL** | LaunchAgent 隐藏唤醒；不是 daemon；单作业 600s；任意长任务/多任务仍受限 | P1 |
| G2 | 记忆/会话按档案 | **PARTIAL** | 读/历史已隔离；`addFact` 仍有 Default 写入路径；常驻运行不带 profile | P1 |
| G3 | 出站邮件/消息 | **PARTIAL** | 只 Mail.app；无 SMTP/Gmail API/iMessage；普通网页发送不算 outbound | P2 |
| G4 | 消费授权 | **PARTIAL** | 只 DPP checkout；普通商户无金额/商户/限额 | P1 |
| G5 | 内置价目/成本 | **PARTIAL** | 预演有了；无内置价目，默认只显示 token | P2 |
| G6 | 按档案开窗/标签 | **FIXED** | 工具面完整 | 关闭 |
| G7 | 跨源 iframe | **PARTIAL** | 只有 DPP 声明 iframe；无通用 frame 枚举/读取 | P2 |
| G8 | 通用页面撤销 | **PARTIAL** | 表单编辑/DPP 动作可撤；普通 click 删除/发布/提交不可逆 | P2 |
| G9 | 来源污点 | **PARTIAL** | 13 工具启发式扫描；taint 每回合重置；无跨回合/子代理数据流 | P1 |
| G10 | 免提语音 | **MISSING** | 无 wake word/hotword；push-to-talk | P3 |
| G11 | 任务级成本预演 | **PARTIAL** | 只对有计划历史的定时任务；临时多步任务无 | P2 |
| G12 | 应用内 eval | **MISSING** | 只有导出外部 Python | P3 |
| G13 | 通讯录/地图/电话 | **MISSING** | `CNContact/MapKit` 零命中 | P3 |
| G14 | 按站点记忆关闭/遗忘 | **PARTIAL** | 开关有；无一键遗忘；作用域匹配用 `contains`（见 N11） | P3 |
| G15 | 第一方连接器 | **PARTIAL** | 本地 Mac context；Gmail/Slack/Notion/Teams 零符号 | P1 |
| G16 | 团队/SSO | **MISSING** | 无 SSO/SAML/OIDC/组织策略 | P2 战略 |

### 3.1 AI 侧结论

- **能力面不是短板**：341 个工具、DPP、审批、核验、记忆/技能、crew、MCP、Office/媒体、
  iOS Remote 都在；缺的是「信任的产品化」和「运行边界」。
- **G3/G4 的覆盖仍是「声明式」**：只有 DPP 页面声明的出站/结账能享受完整预览/限额；
  普通页面仍退回通用危险审批，用户看不到金额/收件人/商户。
- **G9 仍是 P1**：提示注入检测是启发式、固定工具列表、每回合重置；没有真正的
  「页面数据 → 敏感动作」污点链。
- **G15 是下一代入口**：第一方 Gmail/Calendar/Slack/Notion 连接器是竞品 Connected Apps
  的差距，但需要 OAuth 应用与外部服务，成本高。

---

## 4. 新缺口（v0.9.7–v0.9.13 新增/暴露）

> 这些不在旧报告 T/G 编号里。N1–N3 是**取消 v0.9.13 发版的直接原因**。

### N1 · P0 · SCAFFOLD — 检查点/副作用账本没有接到工具执行

- `JobCheckpointCore.started/completed` 没有生产调用点；`SideEffectLedgerCore` 只在
  审批时写，没有围绕工具执行写 `started/completed`。
- `BackgroundAgentRunner` 只在启动、审批、cleanup 写 checkpoint；普通工具执行期间
  `pendingCall` 为 nil。
- 结果：退出/崩溃时 `interruptedAtQuit` 标 `.interrupted`（而不是 `unknown`），
  `ResidentJobCore` 自动续跑；模型可能重新执行已经生效的工具。
- 证据：`JobCheckpointCore.swift:93-120`；`BackgroundAgentRunner.swift:104-107,252-262,297-312`；
  `ResidentJobCore.swift:105-112`；`CHANGELOG.md:5` 的“in-flight → unknown”承诺不可达。
- 影响：重复发信、重复提交、重复下单——这是最严重的安全缺口。
- 修复：在 `AgentSessionStore.processLoop` 的每个 tool call 前后调用 checkpoint/ledger；
  写 `started` 前持久化，写完结果写 `completed`；恢复时 `started` 一律 unknown。

### N2 · P0/P1 — 待批准作业被 600 秒墙钟杀掉

- 后台运行固定 600s timeout；无人值守审批分支只 return，不取消 timeout。
- 600s 后 session 被拆，`resolveApproval` 需要内存里的 `Run`，重启后 Jobs 的 Approve
  返回 false；checkpoint 仍是 `.needsApproval`，但已经无法继续。
- 通知在锁屏时被 held，夜间唤醒常常等不到用户。
- 证据：`BackgroundAgentRunner.swift:129-135,193-199,221-228,263-272,302-305`；
  `ProactiveNotificationStore.swift:67-71`。

### N3 · P1 — 租约是“顾问式”的，不能阻止双实例

- `claimLease` 返回值被丢弃；`heartbeatLease` 无调用点；30s 超时短于 600s 运行。
- `ResidentJobStore` 是进程内副本 + 最后写者赢，无文件锁/重读；`bootID` 是墙钟启发式。
- 证据：`BackgroundAgentRunner.swift:108,173`；`ResidentJobStore.swift:139-166`；
  `ResidentLeaseCore.swift:29`。
- 影响：前台 + 隐藏实例可同时续跑同一作业，重复副作用；租约在运行中过期。

### N4 · P2 — 唤醒没有完成契约

- LaunchAgent 是单次 `StartCalendarInterval` + `open -gj`；`--wake-due` 只在进程启动时处理。
- 已有实例运行时 `open --args` 不会送达；隐藏实例跑完不自动退出。
- 证据：`WakeScheduleCore.swift:76-83`；`DesireApp.swift:504-508`；
  `ScheduledWakeController.swift:110-119`。
- 影响：唤醒不确定、常驻进程残留；睡眠/关机仍不保证。

### N5 · P1 — DPP journal 会静默丢事件/重复

- 活页面事件在 dispatch 前就写 `delivered=true`，`noDeliveryTarget` 的事件永久丢失。
- 隐藏 drain 不看运行结果，一律 mark delivered。
- 去重按 watch 分开，活页面与离屏副本会重复；1000 条上限淘汰最旧未交付；
  保留 7 天但 300s 后不再执行。
- 证据：`PageEventHub.swift:154-156,181-186`；`ResidentJobCoordinator.swift:83-86`；
  `DPPEventJournalCore.swift:49-57,77-85`；`DPPEventResidentCore.swift:15-16,29-30`。

### N6 · P1 — 事件载荷绕过注入围栏

- `PageEventPolicy.eventPrompt` 把事件 detail 原样拼进 prompt；
  `sendMessage(origin:.system)` 不经过 `InjectionGuardCore`（只扫 page context/工具结果）。
- auto 模式下页面可以用事件文本驱动非危险但有副作用的工具。
- 离屏收集还注入用户已登录的 profile store。
- 证据：`PageEventPolicy.swift:57-64`；`PageEventHub.swift:191`；
  `AgentSessionStore.swift:2480-2484,4738-4744`；`PageWatchStore.swift:310-347`。

### N7 · P1 — 事件自动回合没有 per-site/per-event 预算

- 每次 drain 最多 5 条，每条完整 agent 回合；runner 无 budget guard。
- 全局成本闸默认不 enforce；定时任务日预算不覆盖事件。
- `batchCount` 未传入，`allowsAutomatic/originIsUnattended` 未使用。
- 证据：`ResidentJobCoordinator.swift:65-86`；`BackgroundAgentRunner.swift:77-88`；
  `CostBudgetMonitor.swift:86-90,120-123`；`DPPEventResidentCore.swift:20-28,40-55`。

### N8 · P1 — 扩展权限清单只是展示，不是运行时闸门

- `cookies`/`tabs`/host permissions 被解析、展示，但后台 runtime 直接提供
  `chrome.cookies`/`chrome.tabs`，不检查 manifest；`cookies.getAll` 可读默认 store。
- 证据：`MSExInstaller.swift:165-176`；`PluginPermissionViews.swift:138-139`；
  `PluginBackgroundRuntime.swift:883-938,979-1065`；`webext-api.js:361-366,412,431`。

### N9 · P1 — 跨窗口 crew 绕过无人值守 origin

- tab 模式限制只读工具子集；window 模式把任务派到目标会话的完整工具集，并用默认
  `.user` origin 发消息；outbound/purchase 会按用户发起处理。
- 证据：`AgentCrewStore.swift:187-193,339-365,464`；`AgentSessionStore.swift:1459,3568,3598`。

### N10 · P2 — 下载“跨退出”宣称大于实现

- 直连 HTTP 的 resumeData 只在暂停时产生；崩溃会从零开始。
- Rust checkpoint 只有 url/path/total/connections/speedLimit，同大小资源变化会被接受；
  `/tmp` 临时路径；启动清理会删除活动行 `.json`，二次崩溃可能丢断点。
- 证据：`DownloadStore.swift:43-46,1043-1046,1230-1237,1459-1464,1617-1625`；
  `RustDownloadCheckpoint.swift:8-13`。

### N11 · P2 — 站点记忆作用域用子串匹配，写入仍全局

- 注入用 `loweredHost.contains(scope)`：`example.com` 会命中 `myexample.com`。
- “Remember This Site”只过滤 scoped facts；自动抽取仍写全局事实。
- 证据：`AgentMemoryStore.swift:719-729`；`MemoryProfileCore.swift:38-42`；
  `MemoryExtractor.swift:19-75`。

### N12 · P2 — 每回合发送 341 个工具定义

- 341 个 toolDefs 全量进请求；slimming 只截描述，不裁工具；只有 opt-in skill scope。
- 成本/延迟/选择质量受损；能力页存在，所以不是可发现性 UI 问题。
- 证据：`BrowserToolProvider+Definitions.swift:10,2741-2752`；
  `AgentSessionStore.swift:3053-3055`；`RequestMetering.swift:73-77`；`ToolScopeCore.swift:13-14`。

### N13 · P2 — 首次启动遥测默认开启

- `GrowthReporter.isEnabled` 默认 true，首次启动上报到托管同步服务；退出开关在
  Promotion 面板，不是 consent prompt。
- 证据：`GrowthReporter.swift:54-74`；`AppState.swift:133`；`SyncStore.swift:74`；
  `PromotionGrowthSection.swift:12,66`。

### N14 · P2 — 通知暴露任务/事件内容，无脱敏选项

- 作业通知用任务标题，DPP 通知带 host/event，网页通知带 title/body；NotificationPolicy
  没有 preview/redaction 键。
- 证据：`BackgroundAgentRunner.swift:268-271`；`ResidentJobCoordinator.swift:88-91`；
  `WebNotificationCenter.swift:128-134`；`NotificationPolicy.swift`。

### N15 · P1 — 发版证据仍不覆盖最高风险路径

- release.yml 只跑 `tests/run.sh`；190/agent-eval/perf 未进门禁；66 个 CASES 没有
  resident/wake/DPP-event/download 用例；无 XCTest target，只有 22k 行 swiftc harness。
- 证据：`.github/workflows/release.yml:60`；`docs/ROADMAP.md:5621`；
  `tests/agent-eval.py:5883`；`tests/main.swift`。
- 影响：N1–N3 这类“类型存在但没接线”的问题，纯函数 harness 永远测不出。

---

## 5. 当前优先级（重排）

### P0（先修，否则不要宣传/发布常驻）

1. **N1 检查点/副作用账本接线**：每个 tool call 前后写；`started` 未完成 → unknown；
   恢复不自动重放有副作用工具。
2. **N2 审批续跑**：无人值守不再 600s 杀；待批准检查点可在重启后从 Jobs 继续；
   锁屏通知不得静默丢。
3. **N3 真租约**：跨进程原子 claim + heartbeat + 单属主；30s 超时与运行时长解耦。
4. **G2/G1 常驻 origin/profile**：恢复时设置 unattended origin；`ResidentJobSpec.profileID`
   真正用于 headless TabManager/会话；`addFact` 带 profile。
5. **N6/N7 DPP 事件信任**：事件 payload 走 UNTRUSTED 围栏；auto 回合有 per-site/日预算。

### P1（下一版主线）

- N5 journal ack/retry/dedupe、N8 扩展运行时权限、N9 crew origin、N15 进程级测试。
- T3 extension store/nativeMessaging、T6 Safe Browsing 默认开、T21 强制适配包校验。
- G4 非 DPP 消费授权、G9 跨回合污点、G15 第一方连接器。
- N10 下载宣称与实现对齐；N13 遥测 opt-in；N14 通知脱敏。

### P2/定位

- T7 迁移向导、T11 PWA display/theme、T12 拼写、T18 Web App 通知、T20 文案、T22 subframe。
- N11 记忆 host 边界、N12 工具裁剪。
- T1/T2/T5/T9/T15/T16/T17 按外部/平台约束处理；不要把“拿不到 entitlement”写成产品 bug。

---

## 6. 版本路线建议

### v0.9.14「常驻做实」（建议下一版，P0 为主）

> 目标：把 v0.9.13 的常驻脚手架变成**可证明安全**的运行链；不再加新的大功能。

- ② Agent：N1 checkpoint/ledger 接线；N2 审批续跑；N3 租约；G2 origin/profile。
- ③ 融合：N5 journal ack/retry/dedupe；N6 事件围栏；N7 事件预算。
- ① 浏览器：N10 下载边界/文案；T18 Web App 通知接线；T20 文案。
- ④ 替人干活：Jobs 待批准/离开后摘要真正可操作；通知脱敏。
- ⑤/⑥/⑦：各一个小修（不抢主线）。
- 可靠性：N15 进程级测试（kill/restart/lease/approval）+ 190/agent-eval case。
- 可发现性：常驻边界文案（什么会继续、什么不会）。

### v0.9.15「信任与分发」

- T3 扩展商店/nativeMessaging/运行时权限；T21 强制签名。
- T6 Safe Browsing 默认开/无 key 源；T7 迁移向导（支付卡/自动填充）。
- T18 Web App 通知；T11 PWA display/theme；T12 拼写检查。
- T1/T2：如果账号/entitlement 到位就做；否则明确“不支持 passkey/未公证”的安装路径。
- G4 非 DPP 消费授权；G9 污点 v2。

### v0.9.16 / v0.10「连接器与团队」

- G15 Gmail/Calendar/Slack/Notion/Teams 第一方连接器。
- G16 SSO/团队策略；G13 通讯录/地图/电话（可选）。
- 多平台/移动端战略决策（T9）：Remote 深化 vs iOS 浏览器。
- G10 免提语音、G12 应用内 eval。

---

## 7. 验收信号（建议写进后续版本计划）

| 维度 | 指标 |
|---|---|
| 常驻安全 | kill -9/重启后重复副作用 = 0；`started` 未完成不自动重试；租约单属主 |
| 审批 | 待批准作业重启后可继续；锁屏通知不丢；600s 不再杀审批 |
| 事件 | 事件交付 ack/retry；重复处理 = 0；per-site 日预算生效 |
| 档案 | 常驻运行使用捕获 profile；跨档案记忆/会话泄漏 = 0 |
| 扩展 | 未声明 cookies/tabs 的扩展被运行时拒绝；篡改包被拒 |
| 下载 | 崩溃/重启后续传成功；WebKit 行明确不支持 |
| 传统 | 未 `xattr` 安装成功率（有证书时）；迁移后登录/填充可用 |
| 质量 | release gate 覆盖 resident/wake/event/download 进程级用例 |

---

## 8. 非目标与风险

- **不把 T1/T2/T5 写成“努力就能做”**：Passkeys 要 Apple entitlement，
  Developer ID/公证要 Apple 账号，Web Push 在 WKWebView 无公开 API。
- **不把“有类型/有 UI”当“已完成”**：N1–N3 是本次审计的核心教训；后续验收必须
  看生产调用点与进程级行为。
- **不为了常驻安全去开 App Sandbox**：Agent 的 shell/文件能力是产品核心，边界仍在
  审批与 origin，而不是沙盒。
- **不追 Chrome 全量扩展**：MV3 子集 + 权限模型 + 目录/签名是现实边界。
- **不在没有进程级测试前宣传“无人值守”**：否则一次重复发信/下单就会摧毁信任。

---

## 9. 需要拍板的问题

1. **v0.9.14 是否只做「常驻做实」**（推荐），把新功能全部顺延？
2. 是否接受引入 **XCTest target / 进程级 E2E** 作为常驻路径的必过门禁？
3. 扩展运行时权限：宁可破坏一部分现有扩展，也要按 manifest 拒绝未声明 API？
4. 遥测是否改为**首次启动显式 opt-in**（当前默认开）？
5. T1/T2 的账号/entitlement 是否继续推进；若短期拿不到，产品页是否明确写“不支持
   passkey / 未公证安装步骤”？
6. 第一方连接器（G15）与团队/SSO（G16）的优先级：下一版还是 0.10？

---

## 附录 A：关键证据索引（按主题）

| 主题 | 证据 |
|---|---|
| 常驻 checkpoint/ledger | `Features/Jobs/JobCheckpointCore.swift:93-120`；`Features/Jobs/SideEffectLedgerCore.swift:53-70`；`Features/Agent/BackgroundAgentRunner.swift:104-107,252-262,297-312` |
| 租约 | `Features/Jobs/ResidentLeaseCore.swift:29`；`Features/Jobs/ResidentJobStore.swift:139-166`；`BackgroundAgentRunner.swift:108,173` |
| 审批 | `BackgroundAgentRunner.swift:129-135,221-228,263-272,302-305`；`ProactiveNotificationStore.swift:67-71` |
| 唤醒 | `App/WakeScheduleCore.swift:76-83`；`App/ScheduledWakeController.swift:110-119`；`App/DesireApp.swift:504-508` |
| DPP 事件 | `Features/Agent/PageEventHub.swift:154-156,181-191`；`Features/PageWatch/DPPEventJournalCore.swift:49-85`；`Features/PageWatch/DPPEventResidentCore.swift:15-55` |
| 扩展权限 | `Features/UserScripts/MSExInstaller.swift:165-176`；`PluginBackgroundRuntime.swift:883-938,979-1065` |
| 下载 | `Features/Downloads/DownloadStore.swift:43-46,1043-1046,1230-1237,1459-1464`；`RustDownloadCheckpoint.swift:8-13` |
| 记忆 | `Features/Agent/Memory/AgentMemoryStore.swift:719-729`；`MemoryProfileCore.swift:38-42`；`MemoryExtractor.swift:19-75` |
| 工具面 | `Features/Agent/BrowserToolProvider+Definitions.swift:10,2741-2752`；`RequestMetering.swift:73-77` |
| 传统 | 见 §2 各行；旧报告附录 A 的路径已按 v0.9.13 复核 |

## 附录 B：旧报告结论校正

| 旧结论 | 校正 |
|---|---|
| G1 MISSING | PARTIAL：LaunchAgent/隐藏唤醒已做，但不是 daemon |
| G2 MISSING | PARTIAL：读隔离，写入仍泄漏 |
| G3/G4 MISSING | PARTIAL：Mail.app/DPP checkout 子集 |
| G6 MISSING | FIXED |
| T4 dishonest | FIXED |
| T8 self-hosted only | FIXED（默认托管） |
| T11/T13/T14/T16/T5/T18 missing | PARTIAL/已做主体，缺口见 §2 |
| 云端 release 无 clippy | FIXED |
| “190/agent-eval/perf 是发版门禁” | **不成立**：release.yml 只跑 harness，见 N15 |


---

## 10. 审计后的修复（2026-12-10）

> 本节不是原始审计结论，而是审计后当天的修复记录；原始 N 状态以 §4 为准。
> 修复提交：`480ddc1a`（jobs）、`b9393838`（DPP）、`4b58f1a4`（security）。

| 缺口 | 修复后 | 说明 |
|---|---|---|
| N1 | **FIXED（主链路）** | `AgentSessionStore.ToolExecutionEvent` 在每次工具执行前后通知 runner；runner 写 `JobCheckpointCore.started/completed` 与 `SideEffectLedger`，检查点/账本原子直写。恢复时 `started` 未完成 → `.unknown`，不自动重放。 |
| N2 | **FIXED（主链路）** | 待批准时 600s 墙钟不再杀 session；重启后 `resolveApproval` 可加载会话、应用 `recoveredApproval` 并从断点继续。 |
| N3 | **FIXED（主链路）** | 跨进程 `O_CREAT\|O_EXCL` 租约文件 + 5s 心跳 + 60s 过期；claim 失败直接拒绝执行；cleanup 释放租约。 |
| N5 | **PARTIAL** | 活页面事件改为 dispatch 后 ack；drain 失败保留 pending；仍未做 live/offscreen 跨 watch 去重与重试上限。 |
| N6 | **FIXED** | 事件字段加 UNTRUSTED 围栏、换行归一、长度截断，明确“不执行字段内指令”。 |
| N7 | **PARTIAL** | 单次 drain 最多 2 个 auto 回合、同 host 每天最多 5 个、全局成本闸非空则跳过；仍无真正的 per-site token 预算。 |
| N8 | **FIXED（高风险 API）** | `cookies`/`tabs`/`webRequest`/`history`/`bookmarks`/`downloads` 按 manifest 权限拒绝；`cookies` 还校验 host_permissions。旧包 `permissions == nil` 保持兼容。 |
| N9 | **FIXED** | 跨窗口 crew 派发改为 `.system` origin，不再冒充用户发起。 |
| N13 | **FIXED** | 首次启动遥测默认关闭，需显式开启。 |
| N4 | 未修 | launchd 唤醒自动退出/已有实例 `--args` 语义仍需下一版。 |
| N10 | 未修 | 直连 HTTP 崩溃恢复、Rust 资源变化校验仍按 §4 N10。 |
| N11/N12/N14/N15 | 未修 | 见 §4；N15 的进程级测试仍是下一版重点。 |

**最终发版**：v0.9.13 已以 `3fe947a1`（构建 654，tag `v0.9.13`，run
[48574061926](https://github.com/browser-rs/Desire/actions/runs/48574061926)）
发布；SHASUMS 四行与 GitHub asset digest 一致。

**修复后闸门**：harness 6035/0；v0.9.13 定向 E2E 26/26；下载续传 6/6；
190 全量 **187/191**（4 项提醒/日历因新构建身份的 TCC 授权弹窗等待用户点击，
非产品失败；同构建其余 187 项通过）；release 冒烟 39/39；clean build 零警告。
