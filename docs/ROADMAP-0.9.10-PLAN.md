# v0.9.10 规划稿（2026-12-10）—— 深度收口 · 把欠账做干净

> **状态**：**规划中**（用户四项已拍板，待实施）。分支规划 `feat/v0.9.10`
> （v0.9.9 发版完成后从 main 切出）。
> **基线**：v0.9.9 发版提交 `5dfcf855`；云端 run
> [48444804308](https://github.com/browser-rs/Desire/actions/runs/48444804308)
> 发版中，tag `v0.9.9` 由云端双架构全绿后创建。发版记录回填后，本稿状态段
> 再补 tag/build/资产数字。
> **版本号**：0.9 段继续 → **0.9.10**（0.9.9 已发，patch 顺延）。
> **主题分布**：①1 ②1 ③1 ④1 ⑤1 ⑥1 ⑦1 = **7 项**；⑧可靠性 1 项（拆域）；
> ⑨可发现性贯穿；可选轨 ⑩ DPP（自动检查，与 ③ 同一项工作）、⑪ Website
> （发版日清单 + DoH/成本预演 FAQ）、⑫ desire-tools（DoH 解析器，与 ① 同一项工作）。
> **已拍板（2026-12-10，用户四项选择）**：
> - **主方向**：**深度收口**。不追求新的大能力，先把 0.9.9 后的欠账、专业编辑器
>   深度与更新/成本可见性补齐；风险低、每项可独立验收。
> - **浏览器主题**：**DoH 代理层**。本地 Rust 代理支持 DNS over HTTPS；设置页
>   明确“只覆盖经 Desire 代理的流量”，网页直连仍走系统 DNS。
> - **专业编辑器**：**三件全做**。ImagePro 图层多选/对齐分布、VideoPro ducking
>   参数/导出预设分享、DOCX 页眉页脚写回。
> - **Agent/可靠性**：**成本预演 + DPP 自动检查 + AutomationServer 拆域**。
>   DoH 同时占 ⑫，DPP 自动检查同时占 ⑩。
> **核实先于规划**：2026-12-10 逐项 grep/file:line 复核。DoH 零命中；成本
> 预演只有**事后**成本 chip；DPP `checkAll` 无调用点；ImagePro 只有单
> `activeLayerID`；Video ducking 只有开关、preset 导入导出只有 Store/桥无 UI；
> DOCX 页眉页脚只有 Rust 读取、Swift 写回只改 `word/document.xml`；
> AutomationServer 已 16,269 行。**已剔除**：云 release 缺 clippy 的旧报告
> （`.github/workflows/release.yml:37-41` 已有 clippy）；PWA/访客/表单撤销/
> 素材池/PPTX 表格/beta 渠道（v0.9.9 已交付）；MCP 通用 OAuth 已存在（预设目录
> 不在本版）；拼写检查、迁移向导、购买授权留后续。
> **本版一句话**：让 DoH 在代理层真正可用，让每次模型调用前先看见成本，让 DPP
> 适配包自己每天报更新，把三个专业编辑器最后几块日常面补上，并拆掉 16k 行
> 自动化桥的内部债。

## 0. 主题地图与范围守卫

| # | 主题 | 现状 | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础 | 高：PWA/访客/通知/代理/拦截齐全；DoH 零实现 | **①-1 DoH（代理层）** | 拼写检查、迁移向导补全、下载信誉 |
| ② | Agent 基础 | 高：成本 chip/预算/校准齐全；只有事后成本 | **②-1 会话输入成本预演** | MCP 连接器预设、诊断上传后端 |
| ③ | 融合 | DPP 适配包/Studio/校验/供应链齐全；自动检查无调用点 | **③-1 DPP 适配包每日自动检查** | DPP 页面动作撤销 spec、跨源 iframe |
| ④ | 替人干活 | 定时任务/预算/任务链/作业恢复齐全；无单次成本预报 | **④-1 定时任务成本预演/预算预警** | 多代理编排 UI、任务模板市场 |
| ⑤ | VideoPro | 素材池/字幕/调色/导出齐全；ducking 仅开关，preset 无 UI 分享 | **⑤-1 ducking 参数 UI + 导出预设分享** | 多机位/调音台、导出预设云分享 |
| ⑥ | ImagePro | 画笔/文字预设/图层齐全；单 activeLayer，无多选对齐 | **⑥-1 图层多选 + 对齐/分布** | 相对选区对齐、PSD 导出、CMYK |
| ⑦ | 办公能力 | PPTX 表格/DOCX 正文/xlsx 显示齐全；DOCX 页眉页脚只读 | **⑦-1 DOCX 页眉页脚写回** | xlsx 公式求值（不做）、PDF 签名 |
| ⑧ | 可靠性 | beta/回滚/差量/启动健康齐全；AutomationServer 16,269 行 | **⑧-1 按域拆分 + 路由回归** | 诊断上传后端、灰度比例、XCTest target |
| ⑨ | 可发现性 | 三语/搜索/能力页/What's New 流程 | 新设置/工具/桥端点全登记 | 日文 UI、站点 FAQ 扩展 |

**必做**：①-1、②-1、③-1、④-1、⑤-1、⑥-1、⑦-1、⑧-1；⑨ 随每项交付。

**容量不足的裁剪顺序**（从后往前）：⑧ 只拆 helper 方法不拆 switch → ⑤ 导出预设
分享只留桥（不做 UI）→ ③ 自动检查只做设置行/桥（不做系统通知）→ ⑥ 只做
多选不做分布。**不裁**：DoH 的诚实边界、成本预演不伪造成本、DOCX 写回
`.bak`/`unzip -t`、ImagePro 一步 undo。

**不做**：Passkeys/WebAuthn、Developer ID/公证、扩展商店/nativeMessaging、真
Web Push、系统级 DNS（NEDNSProxyProvider）、购买授权/代理式消费、诊断上传
后端、更新灰度比例、MCP 厂商 OAuth 预设、拼写检查叠层、迁移向导补全、
AutomationServer 全量 XCTest target、日语 UI、DRM/Widevine、Windows/iOS
独立浏览器、xlsx 公式求值、直接发邮件/短信。

## 一、浏览器：DoH（代理层）

### ①-1 DNS over HTTPS（P1 · 旗舰之一）

**用户场景**：用户在不受信网络里希望 DNS 查询不被本地网络看到；打开 DoH 后，
经 Desire 本地代理的网页请求由 DoH 解析，不再落到系统 DNS。

**现状依据（MISSING）**：
- 代理连接目标直接 `TcpStream::connect((host, port))`，即系统 DNS：
  `crates/ext/proxy/src/lib.rs:928`；`Config` 只有 upstream/throttle/rules/mitm
  （`:283-318`），无 dns 字段。
- 本地代理设置无 secure DNS 字段：`LocalProxySettings.swift:59-75`；payload
  只有 throttle/rules/mitm（`:132-150`）；`isActive` 只认 `enabled && preset != off`
  （`:132`）。
- 代理启动/传给 WebKit 的路径在 `LocalProxy.swift:52-112`，桥 `/proxy/local`
  在 `AutomationServer.swift:2876-2925`；没有 DoH 状态/配置。
- `docs/ROADMAP.md:208-210` 已写明诚实边界：应用内 DoH 只覆盖自身
  URLSession；网页级 DoH 需代理/NetworkExtension。0.9.8 backlog 点名代理层可做。
- **结论**：DoH MISSING；代理层是唯一不引入系统扩展的实现面。

**设计契约**：
- Rust `desire-tools proxy` 新增 `dns` 参数：
  ```json
  {"mode":"system|doh","provider":"cloudflare|quad9|google|custom",
   "url":"https://…/dns-query","bootstrap":["1.1.1.1"],"fallbackToSystem":true,
   "timeoutMs":5000}
  ```
  - provider 预设带 bootstrap IP + TLS name（Cloudflare 1.1.1.1/1.0.0.1，
    Quad9 9.9.9.9，Google 8.8.8.8），custom 必须 `https`（loopback 测试
    除外，仅 automation/loopback 允许 http）。
  - 用 `hickory-resolver`（DoH over rustls）做 A/AAAA 查询；尊重 TTL 缓存；
    单次 5s 超时；失败回退系统 DNS（`fallbackToSystem=true`）并记一次
    `dnsFallback` 事件；不在 UI 显示“已加密”如果已回退。
  - 解析发生在 host 规则之后（被 block 的 host 不查 DNS）；IPv4/IPv6 地址
    依次尝试，全部失败才报连接错误。
  - 不做 ECS、DoT、系统级 DNS；不改变 HTTP/CONNECT 语义。
- Swift `LocalProxySettings` 新增 Optional 解码友好的字段：
  `secureDNS: SecureDNS = .system`（`system/cloudflare/quad9/google/custom`）、
  `customDoHURL: String = ""`；`isActive` 改为
  `enabled && (preset != .off || secureDNS != .system)`；payload 增加 `dns`。
- 设置页（Network › Local Proxy）新增“Secure DNS”选择 + custom URL 输入；
  副标题明说“只影响经本地代理的流量；直连网页仍用系统 DNS”。DoH 开启但
  本地代理关闭时显示提示，不静默启动代理。
- 桥 `/proxy/local` 接受 `secureDNS`/`customDoHURL`；`GET /proxy/local`
  回显 `secureDNS/provider/dohActive/lastError/dnsFallbacks`。
- 日志：`proxy dns mode=… provider=… fallback=…`；不记录查询域名（隐私）。

**实现拆解**：
1. `LocalProxySettings` + payload + harness（纯逻辑）。
2. Rust `DnsConfig`/resolver（hickory），接入 `handle_connection` →
   `connect_target`；Rust 单测（配置/预设/回退/缓存）。
3. `LocalProxy` 启动参数 + 设置 UI + 桥。
4. 本地 mock DoH + 代理 E2E；真实 Cloudflare 只做手动/可选网络检查。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 旧 JSON 无 dns 键 → system；payload 只在非 system 带 dns；custom 非 https 拒绝；isActive 在 DoH+custom 时成立 |
| Rust | 预设 URL/bootstrap 正确；DoH 成功解析本地 mock 域名；超时/坏证书回退系统并计数；缓存命中减少查询；block host 不解析 |
| E2E | 假 origin + 假 DoH（本地 wire 响应）→ 代理导航成功；关 DoH 回系统；`/proxy/local` 状态正确；不影响现有 throttle/rules |
| 回归 | `tests/proxy-e2e.py` 全绿；网页直连不经代理时状态仍如实 |

**风险与回退**：新增 hickory/tokio 依赖（构建时间/体积）；bootstrap IP 被
网络封锁；custom URL 需系统解析；DoH 失败必须回退且 UI 如实。回退开关关闭
DoH 即恢复系统 DNS；代理整体可停。

**依赖与顺序**：独立；先做 Swift 配置/harness，再做 Rust resolver，最后 UI/E2E。
DoH 是 ⑫ Rust 轨道本版交付物。

## 二、Agent：会话输入成本预演

### ②-1 Pre-run cost estimate（P1 · 旗舰之一）

**用户场景**：用户输入长提示/带大量上下文时，先看到“这一条大约多少输入
token/多少钱”，避免无意中烧掉预算。

**现状依据（PARTIAL）**：
- 成本 chip 只在有历史用量后显示，且是**事后**汇总：
  `AgentPanel.swift:34-37`、`:252-275`；`conversationUsage` 来自消息。
- 定价口径 `ModelPrice.swift:15`（未知价格返回 nil，不显示 0）；token 校准
  `TokenCalibration.swift`（实测 chars/token EMA，样本 ≥3 才可信，默认 2.5）；
  请求字符账 `RequestMetering.swift:10` 与 `AgentSessionStore.lastRequestLayers`
  （`:540`）。
- 无 pre-run 估算/桥端点；输入栏没有成本提示。
- 结论：事后成本 EXISTS；输入前成本预演 MISSING。

**设计契约**：
- 新增 Foundation-only `CostPreflightCore`：
  ```swift
  struct Estimate { promptTokens: Int; inputUSD: Double?; chars: Int; ratio: Double; basis: String }
  static func estimate(draftChars: Int,
                       baselineChars: Int,       // lastRequestLayers.total 优先
                       toolSchemaChars: Int,
                       ratio: Double,
                       price: ModelPrice?) -> Estimate?
  ```
  - `baselineChars = max(lastRequestLayers.total, RequestMetering.historyChars(messages))`
    （lastRequest 已含 system/history/schema；没有则用 history+schema + 固定
    system 估算，`basis` 标记 `measured`/`rough`）。
  - `chars = baselineChars + draftChars`；`ratio` = 校准 ratio（样本 ≥3）
    否则 `TokenCalibration.defaultRatio`；`promptTokens = ceil(chars/ratio)`。
  - `inputUSD` 只在 `price.inputPerMTok > 0` 时返回；只估**输入**，不估输出。
  - 空 draft → nil（不显示）。
- UI：Agent 输入栏/成本 chip 上方显示 `≈ 12.4k in · $0.003`（价格未知时只
  显示 token）；tooltip 明说“估算输入，不含输出；按字符/校准比换算”；不阻塞
  发送，不发请求。草稿变化后更新，不写历史。
- 桥 `POST /agent/cost-estimate {text}`（只读，不发送消息）返回 Estimate 字段，
  供 E2E/自动化验证；`GET /agent/messages` 不需要改。
- 不做：输出 token 预测、缓存命中折扣、按工具调用次数预测；不把估算写成账。

**实现拆解**：Core + harness → session 提供 `costPreflight(draft:)` →
输入栏 view → 桥 → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 默认 ratio/校准 ratio；空草稿 nil；未知单价只回 token；chars 加法；上限/异常输入不崩 |
| E2E | 假档案+单价 → `POST /agent/cost-estimate` 数值与手算一致；改 draft 后变化；未知单价无 USD；不发请求 |
| 回归 | 既有成本 chip/预算/用量不变；输入栏布局不跳 |

**风险**：估算偏差（字符比/工具 schema/上下文压缩）；文案必须写“估算”，不
冒充账单。回退：隐藏 chip 不影响发送。

**依赖**：与 ④-1 共用 `CostPreflightCore`；先做 Core。

## 三、融合：DPP 适配包每日自动检查（可选轨 ⑩）

### ③-1 Adapter update monitor

**用户场景**：用户从社区 URL 装了适配包，之后站点改版；每天自动检查 sourceURL，
有更新只提示/标记，不自动安装。

**现状依据（PARTIAL）**：
- 单包/全量检查器 EXISTS：`DPPAdapterUpdates.swift:16`/`:52`；手动按钮在
  `DPPSettingsSection.swift:317-335`；`sourceURL` 由 `DPPAdapter` 记录。
- `checkAll()` 全仓无调用点（grep 只命中定义）；无定时、无偏好、无桥状态。
- 结论：手动检查 EXISTS；自动检查 MISSING。

**设计契约**：
- `DPPAdapterUpdateMonitor`（@MainActor ObservableObject，shared）：
  - 偏好 `dpp.autoUpdateCheck`（默认 **false**，显式开启）、
    `dpp.lastAutoUpdateCheck`（Date）；结果内存 `[String: Result]`。
  - 启动时若开启且距上次 ≥24h → 后台 `checkAll()`；常开期间每日一次；
    `start()`/`checkNow()` 可重入保护；不自动安装、不改适配包。
  - 有 `updateAvailable` 时用 `ProactiveNotificationStore.shared.deliver`
    （routine）通知一次；按 adapter name + sourceURL + 规范化 hash 去重；
    失败只记状态，不弹失败通知。
  - 仅检查有 `sourceURL` 的适配包；无源/离线不报假“最新”。
- UI：DPP 适配包区新增“每日自动检查更新”开关 + 最近检查时间/结果 +
  “Check Now”；适配包行沿用橙色箭头的更新标记。
- 桥：`GET /dpp/adapters/update-monitor`、`POST …/update-monitor`
  `{enabled?, checkNow?}`；`GET /dpp/adapters` 回显 `lastAutoCheck`、
  `updateAvailable`（不把结果塞进列表导致变重，按需）。
- 不做：自动安装、后台供应链签名变更（v0.9.7 已做安装校验）、无人值守写包。

**验收矩阵**：harness 24h due/去重/无源；E2E 假 sourceURL + 假包 → 开启 →
checkNow → 状态/通知标记；重复检查不重复通知；关闭不联网；现有手动
check/update/install 不回归。

**风险**：启动网络请求（默认关）；远程包无版本号按规范化 hash；通知预算/免打扰
走既有 store。回退：关闭开关/删除适配包。

## 四、替人干活：定时任务成本预演与预算预警

### ④-1 Next-run forecast

**用户场景**：创建一个每天/每小时跑的任务前，知道“每次大概多少钱、今天预算
还剩多少、下一次会不会被预算跳过”。

**现状依据（PARTIAL）**：
- 任务花费与预算 EXISTS：`AgentScheduler.spend/spendToday`（`:587-602`）、
  `AgentTasksView.swift:823-855` 展示今日/30 天与 `dailyTokenBudget`；
  预算超限跳过在 scheduler（`:882`）。
- 无“下一次预计成本/预计是否超预算”的预报；无桥字段。
- 结论：历史花费 EXISTS；pre-run forecast MISSING。

**设计契约**：
- `TaskCostForecastCore`（Foundation-only）：
  - 输入最近 N（默认 10）成功 `RunRecord` 的 prompt/completion tokens、当前
    模型单价、今日已用/预算；输出 `medianTokens`、`estimatedUSDPerRun`、
    `remainingUSD`、`willExceedDailyBudget`、样本数/币种未知标记。
  - 无样本 → `nil`（不猜）；模型无价 → 只显示 token，不显示金额。
  - 只读历史，不发模型请求。
- 任务行/详情：`≈ 12.4k tok/run · ~$0.004` + “今日预算剩 38%”；超预算时
  橙色提示“下一次可能被跳过（预算）”，不自动改任务。
- 桥 `/agent/tasks` 回显上述字段；新增 `POST /agent/tasks/forecast {name}`
  便于 E2E/Agent（只读）。
- 不做：自动改预算/自动停任务；不预测输出上限。

**验收矩阵**：harness 中位数/空样本/未知价/预算边界；E2E 造两条 run 记录+单价
→ forecast 数值、超预算布尔；平台任务列表不回归。

**风险**：历史模型变更/旁路成本；文案“预计”并标样本数。回退：不显示。

**依赖**：与 ②-1 共用 Core 的 ratio/价格口径。

## 五、VideoPro：ducking 参数 UI + 导出预设分享

### ⑤-1 Ducking controls + preset files

**用户场景**：做讲解/播客时，音乐被旁白压低多少、压多快、恢复多慢需要调；
用户想把自己的编码预设发给同事/导入别人的预设。

**现状依据（PARTIAL）**：
- 模型/桥 EXISTS：`TimelineCore.Clip.Ducking`（`TimelineCore.swift:59-90`，
  amountDB/attack/release 钳制与混音在 `:419-436`）；`VideoProCommands.swift:1147-1167`
  支持 `duck {amountDB,attack,release,off}`；`VideoEditorStore.setDucking`。
- UI 只有右键开关：`MultiTrackEditorView.swift:862`
  `setDucking(clip.ducking == nil ? .init() : nil, ...)`；无参数编辑。
- 预设 Store 有 `exportPresets`/`importPresets`（`VideoExportPresetStore.swift:38-49`），
  但导出菜单只列/选预设（`MultiTrackEditorView.swift:1026-1044`），无导入/导出。
- 结论：ducking 引擎/preset store EXISTS；两个 UI 面 MISSING。

**设计契约**：
- 音频片段上下文菜单增加 “Ducking…” popover：开关、Amount（−30…0 dB，
  默认 −12）、Attack（0…2s）、Release（0…2s），滑杆结束一次 undo；沿用
  `setDucking` 的钳制。显示当前值；无音频片段不显示。
- 导出预设菜单增加 “Import Presets…”“Export Presets…”，NSOpenPanel/
  NSSavePanel 限定 `.json`；导入沿用 `importPresets`（同名跳过），导出全部；
  成功/失败用现有 flash/alert；不改变选中预设。
- 桥不变（已有 `duck`/`exportpreset`）；工具说明只补 UI 面，不新增动作。

**验收矩阵**：harness 现有 ducking 钳制；E2E 桥设三个参数→state；UI 编译/
AX 检查菜单项；导入 JSON 后预设列表+1、同名不覆盖、坏 JSON 报错；导出文件
可被 store 导入。

**风险**：攻击/释放单位（秒）误读；popover 宽度；导入覆盖语义按“同名跳过”
（不静默覆盖）。回退：关闭 ducking / 不导入。

## 六、ImagePro：图层多选 + 对齐/分布

### ⑥-1 Multi-select and align/distribute

**用户场景**：海报/截图里有多层文字、形状、图片，需要一次选中多层左对齐/
居中/等距分布，而不是逐层改 offset。

**现状依据（MISSING/PARTIAL）**：
- 文档只有单个 `activeLayerID`：`ImageEditorDocument.swift:14-15`；图层
  面板没有 selection 集合（`ImageEditorLayersPanel.swift:9` 起只有单行操作）；
  移动只改 `activeLayer` 的 offset（`setLayerOffset` `:1316`）。
- 已有图层快照/一步历史、`setLayerOffset`、visible/lock/group；可复用。
- 结论：单层编辑 EXISTS；多选/对齐/分布 MISSING。

**设计契约**：
- `ImageEditorDocument` 新增 `@Published private(set) var selectedLayerIDs: Set<UUID>`
  （selection 不进 undo 快照；undo 后回落 active 单层）。选择规则：
  plain click = 单选 + active；⌘点击 = toggle；Shift 点击 = 同组/同列表范围；
  Delete/移动等沿用 active（多选时先只做对齐/分布，不做批量删除）。
- `ImageLayerAlignCore`（Foundation-only）：
  - `Frame` 由 bitmap 尺寸 × scale + offset 计算；旋转层用 AABB 近似，不
    改 rotation；锁定层跳过并在结果里报告。
  - 对齐：left/center/right/top/middle/bottom（相对**选中层 union bounds**；
    单选时相对画布）；分布：horizontal/vertical（按中心等距，保持首尾）。
  - `offsets(for:selection:canvas:mode:) -> [UUID: CGSize]`，纯函数，harness 覆盖。
- 文档 `alignSelected(mode:)`/`distributeSelected(axis:)`：≥2 层才执行，
  一次 `pushEntry(.full)`，跳过锁定层；选中层在面板高亮，工具栏 6+2 个按钮。
- 桥 `/image/edit layer` 扩展：`op=select ids:[…]`、`op=align mode=…`、
  `op=distribute axis=…`；`state.layers` 回显 `selected`；工具说明同步。
- 不做：批量删除/合并、相对选区、旋转对齐、组作为整体移动（首版）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 两/三层 frame 边界；左/中/右/上/中/下；水平/垂直等距；旋转 AABB；锁定跳过；<2 拒绝；画布小于层 |
| E2E | 建 3 层→bridge select ids→align left→state offset 一致→undo 恢复；locked 不动；分布后中心等距 |
| 回归 | 单层拖拽/缩放/图层增删/组/蒙版不变 |

**风险**：文本/形状层的 bitmap 透明边不等于视觉边界（首版按层 frame，文档
写清）；旋转近似；多选 UI 与 List 拖拽冲突（用 selection binding + onMove
验证）。回退：关闭多选，恢复单 active。

## 七、办公：DOCX 页眉页脚写回

### ⑦-1 Header/footer editing

**用户场景**：合同/报告改公司名、页码说明或页脚日期；现在只能改正文，
页眉页脚要回 Word。

**现状依据（PARTIAL）**：
- Rust 读取 EXISTS（v0.9.7 可选轨）：`crates/ext/extract/src/lib.rs:630-685`
  枚举 `word/headerN.xml`/`footerN.xml` 并输出 Headers/Footers。
- Swift 写回只改 `word/document.xml`：`DocxTextPatcher.swift:3,24,72`；编辑器
  只有正文段落 `DocxParagraphEditorView.swift`；`editDocument` 只接受
  `paragraph`（`BrowserToolProvider+DOMTools.swift:4550` 附近）。
- 结论：读取 EXISTS；写回/UI/编辑索引 MISSING。

**设计契约**：
- `DocxTextPatcher` 新增 part 概念：
  `enum Part { body, header(String), footer(String) }`；
  `parts(in:)` 用 `unzip -Z1` 找 `word/header*.xml`/`footer*.xml`（按数字后缀
  排序），对每个 part 复用 `DocxParagraphCore`；`update(file:partEdits:)`
  按 part 分组写回，其余部件逐字节保留；写前 `.bak`、写后 `unzip -t`。
- `DocxTextPatcher.PartParagraphs { slide→part name/title, paragraphs }`；
  `DocxParagraphCore` 的控制块/字段/修订跳过规则继续生效。
- UI `DocxParagraphEditorView` 增加“Headers”“Footers”分组（标题如
  `Header 1` / `Footer 1`），可编辑/只读原因与正文一致；保存一次提交 body+
  headers+footers。
- Agent `readDocument` 的 editable 段落清单增加 part 前缀；`editDocument`
  edits 支持 `{part:"header1"|"footer1"|"body", paragraph, value}`（缺省 body），
  工具 schema/描述同步；桥新增 `GET /documents/docx/parts`、
  `POST /documents/docx/edit`（与工具同路径），E2E 用桥。
- 不做：新增/删除页眉页脚、section 首末页/奇偶页链接关系重写、图片/域代码
  编辑；只改已有 part 的段落文字。

**验收矩阵**：
- harness：多 part 解析/排序、正文与 header 同段号不串、控制块跳过、替换只改
  目标 XML、坏 XML 不崩。
- E2E：fixture（正文 + header1 + footer1 + 第二 section 的 header2）→ 桥列表
  → 改三处 → XML 断言只变目标 `<a:t>`/`<w:t>`、rPr 保留、其他 part 不变、
  `.bak`/`unzip -t`；Agent tools 路径。
- 回归：pptx table/docx body 既有 E2E；Word 可打开（结构校验）。

**风险**：header/footer 与 section 的 rel 关系不直观（首版按 part 名编辑，
不改关系）；页眉里的表格/图片不碰。回退：不改原文件（失败即还原）。

## 八、可靠性：AutomationServer 按域拆分

### ⑧-1 Split the 16k-line bridge server

**用户场景**：内部维护者/后续版本能在不改一个 16k 行文件的前提下加桥端点；
发版回归更稳。用户不直接感知，但减少“改 A 坏 B”的风险。

**现状依据（MISSING debt）**：
- `apps/macos/Desire/App/AutomationServer.swift` **16,269 行**（2026-12-10
  `wc -l`）；路由 switch 从 `:1151` 起，大量 handler 内联；`tests/check-routes.py`
  已有 ep()/dispatch 对账；无 XCTest target。
- 旧报告说 release 缺 clippy 已过时：`release.yml:37-41` 已有 fmt/clippy/test。
- 结论：路由文档/清单 EXISTS；按域拆分 MISSING（内部债）。

**设计契约（机械拆分，不改行为）**：
- 保留 `AutomationServer.swift`：NWConnection/HTTP 解析/route switch/共享
  JSON/参数工具。
- 新增 extension 文件（同一 target，自动纳入）：
  `AutomationServer+Agent.swift`、`+Office.swift`、`+Media.swift`、
  `+Web.swift`、`+System.swift`；把同域 handler 方法/case 体搬过去，
  route switch 每个 case 一行调用。
- 只改访问级别（`private` → internal）和文件位置；不改端点名/参数/响应；
  每搬一个域单独构建+跑该域定向检查；不与其他功能项混提。
- 目标：主文件 < 12k 行（首版），不追求一次拆完；`tests/check-routes.py`
  继续作为路由唯一对账。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| 构建 | Debug clean 零警告；Release clean 零警告 |
| 路由 | `check-routes.py` 全绿；`GET /state`、`/update`、`/video/state`、`/image/state`、`/presentation/tables`、`/dpp/adapters` 代表端点响应不变 |
| 回归 | 相关定向套件（pptx-table、video、image、dpp、update-beta）全绿；190 发版前一次 |

**风险**：机械搬移产生私有访问/初始化顺序问题；大 diff 冲突；必须最后做、
按域提交、不夹带逻辑改动。回退：单文件 git revert 该域提交。

## 贯穿：可靠性、可发现性、性能、隐私

- **可靠性**：每项随交 harness/定向 E2E；DoH 失败回退；DOCX 写前 `.bak`/
  写后 `unzip -t`；Image align 一次 undo；DPP 自动检查不自动安装。
- **可发现性**：SettingsSearch 增 Secure DNS、DPP 自动检查、Layer Align、
  Cost Estimate；新工具/桥端点进 `toolDefs`/`ep()`/路由清单；What's New
  ≥3 条（DoH、成本预演、专业编辑/办公/拆域）；三语 + AX/help。
- **性能**：DoH 缓存 + 5s 超时，不阻塞主线程（Rust 线程）；成本预演纯字符
  计算、无网络；DPP 检查后台串行；Image align 仅选中层。
- **隐私**：DoH 只覆盖代理流量并在 UI 明说；不记录查询域名；DPP 检查只访问
  用户配置的 sourceURL；成本预演不发送请求。
- **兼容**：`LocalProxySettings`/DOCX part/选择集合都 Optional/默认；旧
  `.dtl`/`.pptx`/`.docx` 不改；Image selection 不落盘；DPP 结果不落包。
- **默认值**：DoH system；DPP 自动检查 off；成本预演始终显示但不阻塞；
  Video ducking 默认 −12dB/attack/release 既有值；Image 多选默认单选。

## 可选轨（⑩ / ⑪ / ⑫）

- **⑩ DPP**：本版做 ③-1 自动检查（每日、只提示不安装），即 DPP 盘点交付物。
- **⑪ Website**：发版日按清单同步版本/下载/SHASUMS/sitemap/llms；补两条 FAQ
  「DoH 覆盖哪些流量」「成本预演怎么算」，跑 `tools/check_faq_sync.py`。
- **⑫ desire-tools**：DoH 解析器（hickory/rustls）随 proxy 交付；推送后扫
  `gh run list`，release 本地闸门已含 fmt/clippy/test。

## 统一验证矩阵

| 项 | harness | 定向 E2E | 额外 |
|---|---|---|---|
| ① DoH | 设置/payload | proxy-e2e + doh 本地 mock | Rust 单测/clippy；DNS fallback |
| ② 成本预演 | CostPreflightCore | cost-estimate 桥 | 未知价/空草稿 |
| ③ DPP 自动 | due/去重 | 假 sourceURL | 通知/关闭不联网 |
| ④ 任务预演 | forecast 中位数/预算 | forecast 桥 | 空样本/超预算 |
| ⑤ Video | ducking 钳制 | 桥参数/预设文件 | AX/菜单项 |
| ⑥ Image | align 纯逻辑 | 多选/align/undo | locked/rotated |
| ⑦ DOCX | part 解析/替换 | 正文+header+footer | .bak/unzip/其他 part |
| ⑧ 拆域 | 路由清单 | 代表端点 | clean build/190 |

**发版级闸门**：harness 全绿；190 一次（改浏览器/Agent/办公路径）；agent-eval；
Release clean 零警告；perf 7/7；三语/What's New `--require 0.9.10`；Rust
fmt/clippy/test；DoH 定向；Website 清单；tag 由云端全绿创建。

## 批次与依赖

1. **批 A（旗舰）**：① DoH（Rust + 设置 + E2E）。独立，先做，因为依赖/构建最重。
2. **批 B（Agent 花费）**：②-1 CostPreflightCore + 输入栏/桥；④-1 任务 forecast；
   共用 Core。
3. **批 C（DPP）**：③-1 monitor + UI/桥 + 通知。
4. **批 D（专业）**：⑥ Image 多选/对齐（最大 UI，尽早）→ ⑤ Video ducking/preset
   → ⑦ DOCX parts。
5. **批 E（内部债）**：⑧ 拆域，按域提交，最后做。
6. **批 F（收口）**：可发现性/What's New/CHANGELOG/website/闸门/发版记录。

**依赖**：②→④ 共用 Core；① 独立；⑥ 依赖 document selection 架构，先 Core；
⑦ 依赖 DocxParagraphCore；⑧ 必须最后、发版内容冻结后再动。

## 开放问题（实施前确认）

1. DoH 默认 provider 用 Cloudflare（1.1.1.1）还是让用户先选？建议默认
   Cloudflare，custom 必须 https。
2. DPP 自动检查默认关还是开？建议默认关（启动不产生网络请求），用户显式开。
3. Image 对齐基准：建议**选中层 union bounds**（单选时画布），分布按中心等距；
   不做相对选区。
4. 成本预演显示输入 only 还是输入+假设输出？建议输入 only + tooltip，避免把
   输出估算伪装成账单。
5. DOCX 首版只编辑已有 header/footer part，不改 section 关系/新增页眉；确认。

## 已验证 backlog（不进本版，留候选）

- 拼写检查（WKWebView 无公开 API，JS/NSSpellChecker 叠层 spike）。
- 迁移向导补全（自动填充/支付卡导入；Chrome cookies 加密仍不导入）。
- 购买授权/代理式消费（金额确认、商户白名单、单次/每日上限）——更适合
  0.10 代理式浏览，先定拦截点与误报策略。
- 诊断上传后端（opt-in；需服务端与隐私页）。
- 更新灰度比例/staged rollout（beta 之后）。
- MCP 第一方连接器预设目录（generic OAuth 已有，预设 S/M）。
- DPP 页面动作撤销（adapter 无 inverse 契约，需 spec）。
- 跨源 iframe 通用读取（需 host frame API/DPP）。
- xlsx 本地公式求值（明确不做）。
- PSD 导出/CMYK、日语 UI、DRM/Widevine、Windows/iOS 独立浏览器、直接发送。
