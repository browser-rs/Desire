# v0.9.14 规划稿（2026-12-10）—— 把常驻做成可证明安全

> **状态**：**已发版**（2026-12-11；tag `v0.9.14` → `c451a50c`，构建 **655**，云端 run `48664564144` 四作业全绿；arm64 65,307,797 / x86_64 68,124,689 字节，增量 6,100,898 / 7,921,726 字节；SHASUMS 与 asset digest 一致）。用户未回答四项选择；
> 以下按 v0.9.13 缺口报告推荐默认。基线：v0.9.13 发版提交 `3fe947a1`
> （构建 654；tag `v0.9.13` 已发布，四资产 SHA-256 已核对）。
> **实施记录**：批 A `834b1caa`/`177b6107`/`3cadd496`（七个纯逻辑核心，harness 6076/0）；
> 批 B `50c9ce9e`（wake 退出、档案隔离、journal 重试/死信/预算、通知脱敏、Jobs UI）；
> 批 C `a9c93dae`（native messaging、catalog update、退出续传、Safe Browsing 默认开、
> Web App 通知、wake-request）；批 D `cfaf4b33`（时间码/漂移/转场手柄、图片外效果扩边、
> DOCX 批注写入、PDF 表单 flatten）。harness **6106/0**；定向 E2E：native 14/14、
> Safe Browsing 44/44、Web App 通知 8/8、wake 13/13、下载中途续传 7/7、
> DOCX 批注 15/15、PDF flatten 15/15、常驻进程级 13/13、下载资源变更 5/5；
> 190 全量 **186/191**（4 项提醒/日历 TCC 授权窗需人点 + MUSCLE12 借前台；
> 运行时显示器已休眠/会话锁定约 2.5 小时——环境限制，非产品失败）；冒烟 45/45。
> **版本号**：0.9 段继续 → **0.9.14**。
> **主题分布**：①3 ②2 ③2 ④2 ⑤1 ⑥1 ⑦2 = **13 项**（其中 ①-3、④-2
> 为小项/可裁剪）；⑧可靠性 2 项（进程级测试 + 发版证据）；⑨可发现性贯穿；
> 可选轨 ⑩ DPP（事件交付契约/适配包签名）、⑪ Website（发版日清单 +
> 常驻边界说明）、⑫ Rust（本版不新增）。
> **已拍板（建议默认，待用户确认）**：
> - **主方向**：**常驻安全收口**。v0.9.13 已把逐工具检查点/副作用账本/
>   跨进程租约/审批续跑接到主链路；本版补 N4 唤醒完成契约、N5 journal
>   ack/重试/去重、N7 真实事件预算、N15 进程级测试，并把“无人值守”的
>   UI/通知/隐私边界做完整。
> - **浏览器/融合**：**扩展商店/nativeMessaging**。在 v0.9.7 的权限清单/
>   包校验和/签名/内置目录上，补可安装/可更新的目录入口与 nativeMessaging
>   host；不追 Chrome Web Store 全兼容。
> - **专业编辑器**：**Video 多机位漂移/转场 + Office DOCX 批注/PDF 表单
>   flatten**；Image 智能对象链接/PSD 语义作为可裁剪项。
> - **可靠性**：**进程级常驻测试**（kill -9/重启/租约/审批），不把纯函数
>   harness 当常驻安全的证据。
> **本版一句话**：让“关掉也能干”从能跑变成**可证明不会重复干、不会偷偷
> 干、不会卡在看不见的审批里**；同时把扩展安装/迁移和两个编辑器边界补上。

---

## 报告映射：T1–T22 / G1–G16 / N1–N15 → 本版决策

> 依据：`docs/BROWSER-GAP-ANALYSIS-2026-12-10.md`（v0.9.13 基线）。
> “不做”不等于不重要，而是外部/平台/定位约束或本版容量不允许；不写假 UI。

| 报告项 | 报告结论 | 本版决策 | 说明 |
|---|---|---|---|
| T1 Passkeys | MISSING/平台 | 不做 | Apple entitlement；产品页写明 |
| T2 Developer ID/公证 | MISSING/平台 | 不做（外部） | 有账号再评估；保持自签安装说明 |
| T3 扩展商店/nativeMessaging | PARTIAL/P0 | **①-1** | 本地目录/更新 + nativeMessaging；不追 Web Store |
| T4 Cookie 诚实性 | FIXED | 回归 | v0.9.7 已修 |
| T5 Web Push | PARTIAL/平台 | 不做 | WKWebView 无公开 push API；运行期通知桥保留 |
| T6 Safe Browsing 默认开 | PARTIAL/P1 | **①-3** | 默认开 + 无 key 本地源；商业许可源不硬塞 |
| T7 迁移向导 | PARTIAL/P2 | 候补 | 支付卡/自动填充导入；本版容量不足 |
| T8 托管同步 | FIXED | 回归 | 默认托管服务已上 |
| T9 移动/跨平台 | MISSING/定位 | 不做 | macOS + iOS Remote |
| T10 语言覆盖 | PARTIAL | 候补 | ja 未进闸门 |
| T11 PWA display/theme | PARTIAL | 候补/①-3 小项 | 可放 ①-3 与通知一起 |
| T12 拼写检查 | MISSING/P2 | 候补 | 小但独立 |
| T13 DoH | PARTIAL | 回归 | 代理层已做；系统 DNS 平台限制 |
| T14 Guest/指纹 | PARTIAL | 回归/不做指纹 | 访客已做；指纹随机化风险高 |
| T15 DRM | 平台 | 不做 | Widevine 不可用；FairPlay 未验收 |
| T16 AirPlay/Now Playing | PARTIAL | 回归/不做 AirPlay | Now Playing 已做 |
| T17 DevTools Sources/Security | 平台 | 不做 | 私有 API；外部 Safari Inspector |
| T18 Web App 通知 | PARTIAL/P2 | **①-3** | 接上 `desireNotify` handler |
| T19 下载信誉 | PARTIAL/P2 | 候补 | 云端信誉/扫描成本高 |
| T20 Safari 扩展文案 | PARTIAL/P2 | **①-1** | 改真话：需 manifest.json |
| T21 DPP 适配包供应链 | PARTIAL/P1 | **⑩ 可选轨** | 强制签名/固定版本；与 ③ 同一轨 |
| T22 WebRTC kill switch | PARTIAL/P2 | 候补 | iframe/worker + 网络层平台限制 |
| G1 关闭/休眠执行 | PARTIAL | **②-1 + v0.9.13 修复** | 唤醒完成契约；仍不是 daemon |
| G2 档案隔离 | PARTIAL/P1 | **②-2** | 常驻 runner 的 profileID/写入泄漏 |
| G3 出站邮件/消息 | PARTIAL | 候补 | 只 Mail.app；非 DPP 网页发送识别风险高 |
| G4 消费授权 | PARTIAL/P1 | 候补 | 非 DPP 商户金额/限额识别风险高 |
| G5 内置价目/成本 | PARTIAL | 回归 | 预演已有；价目需人工维护 |
| G6 按档案开窗 | FIXED | 回归 | v0.9.9 |
| G7 跨源 iframe | PARTIAL/P2 | 候补 | 无通用 frame API |
| G8 通用页面撤销 | PARTIAL/P2 | 候补 | 只表单/DPP |
| G9 来源污点 | PARTIAL/P1 | **④-3 小项** | 事件已围栏；跨回合污点下一版 |
| G10 免提语音 | MISSING/P3 | 不做 | — |
| G11 任务级成本预演 | PARTIAL | 回归/①-3 | 定时任务已有；事件预算见 ③-2 |
| G12 应用内 eval | MISSING/P3 | 不做 | 外部 eval 保留 |
| G13 通讯录/地图/电话 | MISSING/P3 | 不做 | — |
| G14 站点记忆关闭/遗忘 | PARTIAL/P3 | **④-2 小项** | 一键遗忘 + host 边界 |
| G15 第一方连接器 | PARTIAL/P1 | 候补 | OAuth/外部服务成本 |
| G16 团队/SSO | MISSING/P2 | 不做 | 战略项 |
| N1 检查点/账本未接线 | P0 | **v0.9.13 已修** | 本版用进程级测试验证 |
| N2 审批 600s/重启 | P0/P1 | **v0.9.13 已修** | ④-1 做 UI/通知 |
| N3 租约 advisory | P1 | **v0.9.13 已修** | ⑧-1 做竞争测试 |
| N4 唤醒无完成契约 | P2 | **②-1** | 退出/已有实例 wake-request |
| N5 journal 丢/重复 | P1 | **③-1** | ack/attempts/deadLetter/去重 |
| N6 事件 payload 绕过围栏 | P1 | **v0.9.13 已修** | 回归断言 |
| N7 事件无预算 | P1 | **③-2** | per-site token/回合预算 |
| N8 扩展权限只展示 | P1 | **v0.9.13 已修** | 回归断言 |
| N9 crew origin 绕过 | P1 | **v0.9.13 已修** | 回归断言 |
| N10 下载宣称大于实现 | P2 | **①-2** | HTTP 断点/ETag；不承诺后台 |
| N11 记忆 host 子串/全局写 | P2 | **④-2** | 精确 host + 写入 profile |
| N12 341 工具全量发送 | P2 | 候补 | 工具裁剪/动态 schema 下一版 |
| N13 遥测默认开 | P2 | **v0.9.13 已修** | 回归断言 |
| N14 通知无脱敏 | P2 | **④-1** | 默认脱敏，详情进面板 |
| N15 发版证据不覆盖常驻 | P1 | **⑧-1/⑧-2** | 进程级 E2E + release gate |

---

## 0. 主题地图与范围守卫

| 主题 | 现状 | 本版条目 | 明确不做 |
|---|---|---|---|
| ① 浏览器基础 | 扩展权限/校验/目录已做；nativeMessaging/商店缺失；下载只有重启续传；Safe Browsing 默认关 | **①-1 扩展目录/nativeMessaging**；**①-2 下载边界收口**；**①-3 Safe Browsing 默认开 + Web App 通知**（小项） | 不追 Chrome Web Store 全兼容 |
| ② Agent 基础 | 逐工具检查点/账本/租约/审批续跑已接线；唤醒无完成契约；常驻不带 profile | **②-1 唤醒完成契约（N4）**；**②-2 常驻档案隔离（G2）** | 不做独立 daemon |
| ③ 融合 | DPP journal 有 ack；去重/重试/预算仍不完整 | **③-1 journal ack/重试/去重（N5）**；**③-2 per-site 事件预算（N7）** | 不做服务端事件队列 |
| ④ 替人干活 | JobsPanel 有常驻区；重启审批可续；通知无脱敏；站点记忆边界有漏 | **④-1 待批准/离开后 UI + 通知脱敏（N14）**；**④-2 站点记忆 host 边界/一键遗忘（N11/G14）**（小项） | 不做第二套任务系统 |

| ⑤ VideoPro | 多机位同步/关键帧曲线已有；漂移/时间码/转场手柄缺 | **⑤-1 多机位漂移/时间码 + 转场手柄** | 不做实时多画面/自动剪辑 |
| ⑥ ImagePro | 嵌入光栅智能对象已有；链接文件/PSD SoLd/效果扩边缺 | **⑥-1 链接智能对象/PSD 语义 + 外效果扩边**（可裁剪） | 不做 PSD 效果层写回 |
| ⑦ 办公 | DOCX 修订接受拒绝/批注只读；PDF 注释 flatten | **⑦-1 DOCX 批注写入/回复**；**⑦-2 PDF 表单 flatten** | 不做数字签名/证书 |
| ⑧ 可靠性 | N1–N3 已修；无进程级测试；release gate 不覆盖常驻 | **⑧-1 进程级 kill/restart/租约/审批测试**；**⑧-2 release gate 纳入 resident E2E** | 不要求 190 每次开发都跑 |
| ⑨ 可发现性 | 设置搜索/What's New 有登记 | 常驻边界、审批队列、扩展安装、隐私文案 | — |

**必做**：②-1、②-2、③-1、③-2、④-1、⑧-1、⑧-2、①-1、⑦-1、⑦-2。
**可裁剪（容量不足按序砍）**：⑥-1 → ⑤-1 → ①-2 → ①-3 → ④-2 → ①-1
（砍①-1 时设置页明确“仅本地导入”）。
**绝不砍**：②-1、②-2、③-1、④-1、⑧-1；这些是“无人值守可托付”的底线。
**不做**：签名/公证、Passkeys、Web Push、DRM、Windows/Linux、完整 iOS
浏览器、Chrome Web Store 全兼容、表单签名、团队/SSO。

## 核查先于规划：v0.9.13 之后已修 / 仍缺

| 项 | v0.9.13 状态 | 本版处理 |
|---|---|---|
| N1 逐工具检查点/副作用账本 | 已接线（`ToolExecutionEvent` + `JobCheckpointCore` + `SideEffectLedger`） | 不再重做；用进程级测试验证 |
| N2 审批续跑/600s | 已修（待批准不杀、重启可恢复） | UI/通知收口（④-1） |
| N3 跨进程租约 | 已修（O_EXCL + 5s 心跳 + 60s） | 进程级竞争测试（⑧-1） |
| N4 唤醒完成契约 | 仍缺：已有实例 `--args` 不送达、隐藏实例不自动退出 | ②-1 |
| N5 journal ack/重试/去重 | 部分：live/drain 有 ack，跨 watch 去重/重试上限缺 | ③-1 |
| N6 事件 payload 围栏 | 已修（UNTRUSTED + 截断） | 回归断言 |
| N7 事件预算 | 部分：2/次、5/host/day、全局闸 | ③-2 做真实 per-site token 预算 |
| N8 扩展运行时权限 | 已修（cookies/tabs 等按 manifest 拒绝） | 回归断言 |
| N9 crew origin | 已修（`.system`） | 回归断言 |
| N10 下载跨退出 | 重启续传；HTTP 崩溃从零、无后台会话 | ①-2 |
| N11 记忆 host 边界 | 仍缺：`contains` 子串匹配 | ④-2 |
| N12 341 工具全量发送 | 仍缺 | 候补，不挤本版 |
| N13 遥测默认开 | 已修（默认关） | 回归断言 |
| N14 通知脱敏 | 仍缺 | ④-1 |
| N15 进程级测试 | 仍缺 | ⑧-1/⑧-2 |

---

## 一、浏览器基础（①）

### ①-1 扩展目录与 nativeMessaging（P0）

**用户场景**：用户从 Chrome 迁移一个依赖本机程序的扩展（下载器/密码管理器/
开发工具），希望在 Desire 里能安装、看到权限、连接本机 host；不希望只能
手工放文件、也不知道扩展能不能用。

**现状依据**：
- v0.9.7 已做 manifest 权限解析、安装前权限/风险确认、包 SHA-256/Ed25519
  目录校验（`PluginPackageCore.swift:66-83`；`PluginPermissionViews.swift:118-150`；
  `MSExInstaller.swift:18-36,345-353`；`PluginCatalogStore.swift:72-115`）。
- v0.9.13 已把权限变成运行时闸门（`PluginBackgroundRuntime.swift` 的
  `pluginPermissionAllows`）。
- 仍缺：`sendNativeMessage/connectNative` 零实现；无 Chrome Web Store
  安装；MV3 只 inline `background.service_worker`（`MSExInstaller.swift:256-261`）。
- Safari 旧扩展导入文案仍误导（T20）。

**设计契约**：
- 新增 `NativeMessagingHostStore`：
  - 读取 `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/*.json`
    与 Desire 自己的 `NativeMessagingHosts`；只接受 `allowed_origins` 含本扩展
    id 的 host；
  - 子进程 `Process` + stdin/stdout 4 字节长度前缀协议（Chrome 原生格式），
    30s 超时，退出即清理；不把 host 路径写进日志。
- `webext-api.js` 增加 `runtime.sendNativeMessage/connectNative` → 宿主 RPC；
  未声明 `nativeMessaging` 权限的扩展拒绝。
- 扩展目录：本地/内置 catalog 增加“安装/更新”入口；URL 安装仍走校验和/
  签名/权限确认；不实现 Chrome Web Store 协议。
- Safari 扩展：要么解析 `Info.plist` 的旧格式，要么把 UI 文案改为
  “需要 manifest.json 的扩展包”；本版选**改文案**（成本低、不假装支持）。
- 桥：`GET /webext/native-hosts`、`POST /webext/native/install`（仅本地路径）；
  不提供任意 host 执行端点。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | host 发现/允许列表/长度前缀编解码/超时；未声明权限拒绝 |
| 定向 E2E | 安装带 nativeMessaging 权限的 fixture → 调用 echo host → 收到消息；无权限扩展被拒；host 退出后扩展收到断开 |
| 回归 | 现有 webext storage/tabs/cookies 权限测试；Safari 导入文案 |
| 安全 | host 只能由声明权限的扩展启动；不读任意用户文件；不把 host 参数写日志 |

**风险**：native host 是任意本机程序——必须权限闸门 + 用户可见；macOS
签名/沙盒可能拒绝 fork；回退：只支持本地 catalog 扩展。

### ①-2 下载边界收口（P1）

**用户场景**：用户退出/崩溃后，直连下载能从上次进度续，而不是从零开始；
UI 不再把“重启后续传”说成“关闭期间后台下载”。

**现状依据**：N10：HTTP `resumeData` 只在暂停时产生；Rust checkpoint 不校验
资源变化；活动行 `.json` 清理可能丢断点；WebKit 行没有进程外断点。

**设计契约**：
- 退出前对 URLSession 活动任务 `cancel(byProducingResumeData:)`（异步等待
  最多 2s）并落盘；崩溃无法保证时，启动用 `Range` + ETag/Last-Modified
  重新请求（服务器不支持则从头并提示）。
- Rust checkpoint 增加 `etag/lastModified/contentLength`；续传前 HEAD 校验，
  不匹配则重新开始。
- 启动清理只删除“已完成/已取消”的 checkpoint；活动行保留到下一次写入。
- UI：下载行状态明确“重启后继续 / 不支持跨退出”；不写“后台下载”。
- 可选：评估 background `URLSession`，但本版不做承诺（代理/凭证复杂）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | ETag/长度校验；resumeData 选择；清理规则 |
| 定向 E2E | 下载 500KB→quit→重启→续完；资源变化→从头并提示；WebKit 行标不支持 |
| 回归 | 暂停/恢复、排队、低电量、无痕 |

**风险**：退出时等待 resumeData 会拖慢 quit——上限 2s；服务器不支持 Range
→ 明确提示。

### ①-3 Safe Browsing 默认开 + Web App 通知（P1/P2 · 小项）

**现状依据**：Safe Browsing 仍默认关、只有 PhishTank 且需 key（T6）；Web App
窗口注入了 `web-notifications.js`，但没有注册 `desireNotify` handler，
通知被丢弃（T18；`WebAppWindowView.swift:135-158`、`WebView.swift:591-597`）。

**设计契约**：
- Safe Browsing：默认开；没有用户 key 时使用随包的本地域名/规则集（只做
  “明显钓鱼”提示，不冒充完整信誉库）；有 key 时才启用 PhishTank 精确匹配。
  商业许可不明的源不内置；关闭开关与“名单过期放行”语义保持。
- Web App 通知：`WebAppWindowView` 的 configuration 注册与主 WebView 相同的
  `desireNotify` handler + 站点权限检查；通知走 `WebNotificationCenter`。
- 验收：新装默认开、无 key 可拦截 fixture 钓鱼域名；Web App 页面通知能到
  系统通知；关闭时零动作。

**风险**：本地规则集误报——只拦高置信度模式，警告页可继续；不引入不可商用源。

---

## 二、Agent 基础（②）

### ②-1 唤醒完成契约（N4 · P1）

**用户场景**：定时任务到点唤醒隐藏实例跑完后，实例应自动退出，不留下一个
看不见的常驻进程；用户正在使用 Desire 时，`open --args` 不应被静默忽略。

**现状依据**：LaunchAgent 单次 `StartCalendarInterval` + `open -gj`；
`--wake-due` 只在进程启动处理（`DesireApp.swift:504-508`）；隐藏实例
跑完不退出（`ScheduledWakeController.swift:110-119`）。

**设计契约**：
- LaunchAgent plist 增加 `--exit-after-tasks`（仅 wake 启动）。
- `ScheduledWakeController.runDueNow` 完成后：
  - 无用户窗口、无新交互、无排队作业 → `AppDelegate.requestTerminate()`；
  - 用户在用时保留实例，退出标志不生效。
- 已有实例运行：写一个 `wake-request` 文件（或 DistributedNotification），
  由前台实例的调度器读取并执行 due；`open --args` 不作为唯一通道。
- `/state.resident` 增加 `lastWakeReason/exitAfterTasks/pendingWakeRequest`。
- 仍不承诺睡眠/关机准时；不引入独立 daemon。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| 定向 E2E | `--wake-due --exit-after-tasks` 隐藏启动 → 跑 due → 进程退出；有用户窗口 → 不退出；已有实例 → wake-request 被执行一次 |
| 回归 | 正常启动/窗口恢复/菜单栏；wake-schedule 既有用例 |
| 安全 | 只 `/Applications` 正式包注册；plist 不含用户输入 |

### ②-2 常驻运行的档案隔离（G2 · P1）

**现状依据**：`ResidentJobSpec.profileID` 存在，但 `BackgroundAgentRunner`
用 `TabManager(headless: true)` 和默认会话构造（`:110,:175`），常驻作业在
Default 档案里跑；`addFact` 仍有不带 profileID 的写入路径
（`AgentPanel.swift:812-814`、`BrowserToolProvider+DOMTools.swift:730-732`）。

**设计契约**：
- 常驻 runner 解析 `spec.profileID`：
  - `OffscreenProfileContext.dataStore`/container 与前台一致；TabManager
    headless 使用该 data store；
  - `AgentSessionStore` 的 conversation/memory/profileID 捕获实际档案；
  - `addFact`/记忆抽取显式传 profileID；Default 只在无档案时使用。
- 档案被删/缺失：回退 Default，并在 Jobs 行显示橙色徽标与原因。
- 验收：工作/个人档案各跑一个常驻作业，Cookie/登录态/会话/记忆不串；
  档案删除后回退可见；桥 `/state` 与 Jobs 行回显实际档案。

**风险**：headless profile store 可能与前台窗口共享同一 data store（产品语义），
测试要断言“同一档案”，不是“独立进程”。

---

## 三、融合（③）

### ③-1 DPP journal ack/重试/去重（N5 · P1）

**用户场景**：页面事件在应用关闭/切换/失败时不丢、不重复处理；用户能在
设置里看到“哪些事件待处理/失败”。

**现状依据**：v0.9.13 live 事件已改为 dispatch 后 ack；drain 失败保留 pending；
仍缺跨 live/offscreen 去重、重试上限、attempt 记录（`PageEventHub.swift`、
`DPPEventJournalCore.swift`）。

**设计契约**：
- `DPPEventJournalRecord` 增加 Optional `attempts`、`lastAttemptAt`、
  `source(live/offscreen)`（旧文件缺键安全）。
- 去重键 = host + event + detail 指纹 + 时间桶（跨 watch），避免同一页面
  被 live 与 offscreen 各记一次。
- drain：失败 attempts+1，≥3 标 `deadLetter` 并通知；成功/待批准 ack。
- 桥：`GET /dpp/events/journal?state=pending|dead`；`POST /dpp/events/retry`
  （E2E/运维）。
- 保留 7 天/1000 条不变；deadLetter 不自动重试。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 跨 watch 去重、attempts 上限、旧记录解码、deadLetter |
| 定向 E2E | 事件失败→重试→成功；重复 live/offscreen 只处理一次；deadLetter 通知 |
| 回归 | 事件防抖/限频/决策流；PageWatch 内容检查 |

### ③-2 per-site 事件预算（N7 · P1）

**现状依据**：v0.9.13 已有 2/次、5/host/day、全局成本闸；没有真实 token 预算。

**设计契约**：
- `DPPEventBudgetCore`（Foundation-only）：按 host 的日 token/回合上限，
  默认 `maxAutoTurnsPerDay=5`、`maxTokensPerDay=50_000`（可调/关闭）。
- event 回合结束后从 `AgentSessionStore` 的 usage 增量写预算账本；超限只通知，
  不跑 auto。
- 预算账本随 journal 持久化；跨重启保留。
- UI：DPP 设置段显示今日已用/上限；桥 `/dpp/events/budget`。

**验收矩阵**：harness 预算/跨日；E2E 超限不跑、通知一次；回归事件模式。

---

## 四、替人干活（④）

### ④-1 待批准/离开后 UI + 通知脱敏（N14 · P1）

**用户场景**：用户回来打开 Jobs，能直接看到“离开期间谁在跑、谁在等批准、
谁失败”，批准后继续；锁屏/通知不泄露邮件正文或页面内容。

**现状依据**：v0.9.13 有 JobsPanel 常驻区和重启审批；通知带任务/事件内容，
无脱敏选项（N14）。

**设计契约**：
- JobsPanel “Away”区：Running / Waiting for approval / Completed while away /
  Dead-letter；批准卡显示工具、目标、参数摘要，不显示完整正文。
- 通知：`NotificationPolicy` 增加 `redactPreviews`（默认开）；作业/DPP/网页
  通知只发“有任务需要你/已完成”，正文/收件人/事件 detail 进面板。
- 通知深链直接打开 Jobs 对应行；批准/拒绝后刷新状态。
- 桥：`GET /resident/away-summary`、`POST /resident/approvals/{id}` 已有；
  增加 `redacted` 字段。

**验收矩阵**：E2E 离开期间完成/待批/失败各一条；通知无正文；面板快照/AX；
回归通知策略/深链。

### ④-2 站点记忆 host 边界与一键遗忘（N11/G14 · P2 · 小项）

**现状依据**：注入用 `loweredHost.contains(scope)`，`example.com` 会命中
`myexample.com`（`AgentMemoryStore.swift:723-727`）；“Remember This Site”
只过滤 scoped facts，自动抽取仍写全局（`MemoryExtractor.swift:19-75`）。

**设计契约**：
- host 匹配改为“完全相等或 `.` 后缀”，不再 `contains`。
- 站点记忆写入默认带 `scope=host`；全局事实需显式 `scope=global`。
- 设置 ▸ 记忆新增“Forget this site”：删除该 host 的 scoped facts + 摘要，
  保留全局；二次确认，显示条数。
- 桥：`GET /memory/site?host=`、`POST /memory/site/forget`。

**验收**：lookalike host 不命中；forget 只删该 host；自动抽取写入 scope；
回归记忆检索/档案隔离。

---

## 五、VideoPro（⑤）

### ⑤-1 多机位漂移/时间码 + 转场手柄（P1）

**用户场景**：长素材多机位同步后，后半段逐渐漂移；用户想按时间码对齐，
并在时间线上直接拖转场时长。

**现状依据**：v0.9.12 自动同步只做常数偏移；v0.9.13 曲线视图/复制；转场
仍是重叠时长滑杆（`MulticamSyncCore`、`MultiTrackEditorView`）。

**设计契约**：
- `MulticamDriftCore`（Foundation-only）：在常数偏移后分段互相关，检测
  漂移 > 1 帧时给“分段偏移”建议；不自动时间拉伸（v1 只报告+可应用分段偏移）。
- 时间码：读取 `TMCD` 轨（若存在），优先用时间码对齐；无时间码回退音频。
- 转场：时间线重叠区加左右手柄，拖动等价 `setCrossDissolve` 钳制；悬停显示
  类型/时长；不新增 Transition 对象。
- 验收：长 fixture（>60s）漂移检测；时间码对齐；手柄拖动后时长/工程长度。

---

## 六、ImagePro（⑥，可裁剪）

### ⑥-1 链接智能对象/PSD 语义 + 外效果扩边（P2）

**现状依据**：v0.9.13 只做嵌入 PNG 源；PSD SoLd/SoLE 不解析；外阴影/发光
仍受图层位图边界裁剪。

**设计契约**：
- `LayerSource` 增加 linked bookmark/fileName/hash；源变化检测 + Relink；
  仍不写 PSD SoLd。
- 外效果扩边：在 `setLayerStyle`/`preparedBitmap` 统一处理 padding，扩边后
  保持视觉位置；缓存 key 含 padding。
- 可裁剪：若容量不足，只做扩边，不做 linked source。

---

## 七、办公（⑦）

### ⑦-1 DOCX 批注写入/回复（P2）

**现状依据**：v0.9.13 批注只读、修订接受/拒绝；`comments.xml` 可读但无写。

**设计契约**：
- 新增批注：在选中段落范围插入 `commentRangeStart/End` + `commentReference`，
  写 `comments.xml`（新 id、author/date、初始文本）；回复写 `commentsExtended`
  可选，首版不做。
- 删除批注：只删自己新增的（id 记录在操作结果），不删外部批注。
- 写前 `.bak`、写后 `unzip -t`；复杂/嵌套修订仍只读。
- 验收：新批注往返、Word/Pages 可打开、锚点不漂移。

### ⑦-2 PDF 表单 flatten（P2）

**现状依据**：v0.9.13 注释 flatten 已做；表单字段仍不 flatten。

**设计契约**：
- `POST /pdf/form/flatten`：把当前表单值绘制到新 PDF 页面（栅格化或 PDFAnnotation
  绘制），移除 widget；输出必须新文件；签名/证书不碰。
- UI：Forms 面板“Flatten Copy…”；明确“文本不再可搜索”。
- 验收：fixture 文本/勾选/单选/下拉值出现在页面上，重开无 widget；
  源文件不变；加密/签名 PDF 拒绝。

---

## 八、可靠性（⑧）

### ⑧-1 进程级常驻测试（N15 · P0）

**用户场景**：不是“单测说对”，而是真实进程 kill -9/重启后：
- 已完成的工具不重复执行；
- `started` 未完成不自动重试；
- 两个实例只有一个拿到租约；
- 待批准作业重启后能继续/拒绝。

**设计契约**：
- 新增 `tests/resident-process-e2e.py`（或 XCTest target，二选一）：
  - fixture 模型端点产生“读工具→写工具→读工具”回合；
  - SIGKILL 在写工具前后各一次，重启后断言副作用次数；
  - 双实例同时 claim 同一 job，断言只有一个执行；
  - 待批准时退出→重启→`resolveApproval` 继续。
- 若不做 XCTest，至少把上述用例登记进 `targeted.json` 并在发版记录跑一次。
- release gate：至少把 resident-process E2E 加入 `release.yml` 的本地/CI
  gate（可与 190 分开）。

**验收矩阵**：见上；失败即不发版。

### ⑧-2 发版证据纳入常驻路径（N15 · P1）

**设计契约**：
- `release.yml` 在现有 harness 之外增加：
  - `tests/v0913-download-e2e.py`（重启续传，已存在）；
  - `tests/resident-process-e2e.py`（⑧-1 新增）；
  - 至少一个 DPP event ack/deadLetter 用例。
- 这些用例失败即阻断 publish；不要求每次开发跑 190，但发版必须跑常驻路径。
- 发版记录写明：跑了哪些、哪些因环境（锁屏/TCC）未跑。

**验收**：故意让 resident-process E2E 失败时 publish job 不创建 tag；全绿
才发布。

---

## 九、可发现性与文档

- 设置搜索登记：Native Messaging、Extension Catalog、Resident Jobs、
  Event Budget、Download Resume、Notification Privacy。
- What's New 0.9.14 ≥3 条：常驻安全、扩展目录/nativeMessaging、编辑器。
- 文案：常驻边界（睡眠/关机不保证、审批需前台）、下载“重启后续传”、
  扩展“非 Chrome Web Store”。
- 文档：ARCHITECTURE（唤醒契约/租约/预算）、BRIDGE（新端点）、
  DPP-PROTOCOL（journal ack/deadLetter）、OFFICE-SUPPORT（批注/表单 flatten）。

---

## 可选轨道

- **⑩ DPP**：事件交付契约（ack/attempts/deadLetter）+ validator 规则；
  与 ③-1 同一项。
- **⑪ Website**：发版日清单 + 常驻/扩展边界说明；不新建营销页。
- **⑫ Rust**：本版不新增（nativeMessaging/下载都在 Swift 端；Rust 只保留
  现有 extractor/proxy）。

---

## 统一验证矩阵

| 闸门 | 内容 | 通过标准 |
|---|---|---|
| harness | ResidentLease/Checkpoint/Budget/EventJournal/NativeHost/DownloadBoundary/DocxComment/PDFFormFlatten 纯逻辑 | 全绿；旧用例不回归；预计 +120–200 条 |
| 进程级 E2E | kill/restart、租约竞争、审批续跑、副作用次数 | 全过；重复副作用 = 0 |
| 定向 E2E | 扩展 nativeMessaging、事件 ack/deadLetter、预算、下载边界、常驻档案隔离、Video 漂移、DOCX 批注、PDF 表单 flatten、Safe Browsing/Web App 通知 | 每项独立；不真实发信/下单 |
| 桥/路由 | `/webext/native-hosts`、`/dpp/events/retry|budget`、`/pdf/form/flatten` | `ep()` + 路由清单一致 |
| 工具 | `sendNativeMessage`/`connectNative`、`editVideoPro` 漂移、`editDocument` 批注 | toolDefs ↔ 提示词索引零差异 |
| UI | Jobs Away/approval、通知脱敏、扩展安装、预算显示 | 三语；AX；窄窗不竖排 |
| 旧数据 | 旧 journal/plugin/queue/PDF/DOCX | 可读；不重写未编辑内容 |
| 安全 | 未声明 nativeMessaging/权限拒绝；通知无正文；事件 source 不可信 | 逐条断言 |
| 构建 | Debug clean build 零警告；Release 发版时 | 零警告 |
| 发版 | 190/agent-eval/perf 按改动面；resident-process E2E 必跑 | 结果写发版记录 |

---

## 批次与依赖

1. **批 A（纯逻辑）**：EventBudgetCore、Journal attempts/dedupe、
   NativeHostProtocol、DownloadBoundaryCore、MulticamDriftCore、
   DocxCommentCore、PDFFormFlattenCore + harness。
2. **批 B（常驻/事件）**：wake completion/exit、resident profile isolation、
   journal ack/retry/deadLetter、event budget、notification redaction、
   Jobs Away UI。
3. **批 C（扩展/下载/浏览器小项）**：nativeMessaging host、catalog install/update、
   download handoff、T20 文案、Safe Browsing 默认开、Web App 通知。
4. **批 D（编辑器）**：Video drift/timecode/transition handles；
   Image linked smart object/padding；DOCX comments；PDF form flatten；
   memory host boundary/forget（小项）。
5. **批 E（测试/文档）**：进程级 E2E、targeted 登记、三语/What's New/
   CHANGELOG/ARCHITECTURE/BRIDGE/DPP/OFFICE。

---

## 开放问题（建议默认值）

1. **扩展范围**：建议只做本地/内置目录 + nativeMessaging；不实现 Chrome
   Web Store 协议。是否接受？
2. **nativeMessaging**：建议只允许 manifest 声明 `nativeMessaging` 且
   host `allowed_origins` 匹配的扩展；host 由本地安装。是否接受？
3. **唤醒退出**：建议 `--exit-after-tasks` 仅 wake 启动、无窗口/无交互时退出；
   用户在用不退出。是否接受？
4. **事件交付**：建议 at-least-once + 去重 + attempts≤3 + deadLetter；不承诺
   exactly-once。是否接受？
5. **事件预算**：建议 5 auto 回合/host/日、50k tokens/host/日，默认开。是否接受？
6. **下载**：建议只承诺“重启后续传”，不切 background URLSession；HTTP 崩溃
   用 Range/ETag 补。是否接受？
7. **Video 漂移**：建议只报告+应用分段偏移，不自动时间拉伸。是否接受？
8. **DOCX 批注**：建议新增/回复/删除自己新增的批注；外部批注只读。是否接受？
9. **PDF 表单 flatten**：建议只做栅格化副本，文本不再可搜索；不碰签名。是否接受？
10. **进程测试**：建议先做 Python E2E，不新开 XCTest target；是否接受？
11. **Safe Browsing**：建议默认开 + 随包本地高置信规则；PhishTank 仅在用户填 key
    时启用，不内置许可不明的源。是否接受？
12. **Web App 通知**：建议接上 `desireNotify` handler 并复用站点权限；不做
    Web Push/service worker push。是否接受？
13. **常驻档案**：建议常驻作业沿用创建时的 profile data store（同一档案共享登录态），
    不要求独立进程/独立 cookie jar。是否接受？
14. **站点遗忘**：建议只删该 host 的 scoped facts/摘要，全局事实保留；二次确认。
    是否接受？

---

## 已验证 backlog（不进本版）

- T1 Passkeys、T2 Developer ID/公证、T5 Web Push、T15 DRM、T9 移动/跨平台。
- Chrome Web Store 全兼容、MV3 全 API。
- G10 免提语音、G12 应用内 eval、G13 通讯录/地图/电话、G16 团队/SSO。
- N11 记忆 host 边界、N12 341 工具裁剪、N14 之外的更细通知策略。
- 多代理编排 UI、跨设备接力、任务模板市场。
- Rust 新提取器（本版不新增）。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- 进程级 E2E：
- 定向 E2E：
- 190/agent-eval/perf（如跑）：
- clean build：
- 未跑项与原因：
- 裁剪项与原因：
