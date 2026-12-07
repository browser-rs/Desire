# v0.8.100 规划稿（2026-12-07）—— 连接的最后一公里：看得见 · 改得动 · 连得全

> 按 `docs/ROADMAP.md`「版本主题框架」：**每一版围绕四个主题展开，各 1–3 项**。
> 本稿 **12 项**：① 3 项、② 4 项、③ 2 项、④ 3 项，另加贯穿项。v0.8.100 是 0.9.0
> 前的最后一个 0.8.x——v0.8.97–99 把网络栈与 MCP 建了起来，这版把"最后一公里"收掉：
> 隧道里的 WebSocket 看得见、请求体看得见、请求能暂停/改写；MCP 服务器能返回图片、
> 通知变化、向用户提问、借用本地模型；代理能过需要认证的公司网关。
>
> 依据均为 2026-12-07 代码实测（基线 `9119a2b0`，v0.8.99；路径相对仓库根）。
> **核实先于规划**：本轮剔除两个已交付候选——整页 `.webarchive` 归档
> （`BrowserToolProvider+Definitions.swift:1892` 的 `savePageAsWebArchive` 与
> `ReadingListCache.swift` 都已存在）与页面资源快照（`getTabResources`，
> `Definitions.swift:1046`）。

> **状态（2026-12-07）**：已发版（`c1e6b439` / 构建 640 / tag `v0.8.100` / 2026-12-07；
> 云端 run [47722910289](https://github.com/browser-rs/Desire/actions/runs/47722910289)
> 四作业全绿）。定向检查：代理单测 19/19（含 WS 双向 echo、上游 HTTP Basic/SOCKS5
> 认证）、network E2E 37/37（体捕获/断点/上游认证）、mcp-oauth 20/20（含 HTTP SSE
> 热刷新）、mcp-reverse 9/9、tool-chain 74/74（MCP 富内容/守卫/通知/资源/链接/朗读）、
> 本地化 6025 键三语齐全、What's New 0.8.100 过闸。最终闸门：harness 5184/0、190 全量
> 190/191（MUSCLE12 锁屏欠复验）、agent-eval 176/183（E38/E39/E40 锁屏顺延，日志实证）、
> release 冒烟 1/1、perf-probe Release 7/7（冷启动 264ms）、Release clean 零警告。
> **首轮云端红在 Rust `cargo fmt --check`**（v0.8.100 的 Rust 改动本地未格式化），
> 修后重跑全绿。界面清单待用户目测。

## 一、浏览器基础能力

### 1. WebSocket 真透传（P0 · 旗舰 A）

**现状依据**：MITM 终止 TLS 后，带 `Upgrade` 的请求直接回 `502` 并提示去排除清单
（`crates/ext/proxy/src/mitm.rs:381-398`，单测 `:1057`）。排除清单是当前唯一出路——
一旦开启 HTTPS 检查，WebSocket 站点只能整站不检查。v0.8.98 的 keep-alive 已经把
"每请求短连接"的问题解决（`mitm.rs` 循环按 framing 处理），剩下的只是升级后的双向流。

**增量**

- `MitmConfig` 增 `websocket: bool`（默认开；关掉仍回 502，保留开关便于回退）。
- 转发 `101 Switching Protocols` 后，把客户端 TLS 流与上游 TLS 流做成**双向 relay**：
  rustls 非阻塞 API + 两个底层 socket 的 `poll`（不克隆 TLS 状态、不拆连接）；
  任一方向 EOF/错误即双向收尾，限速桶照常扣。
- 每个升级连接发一条 `request` 事件（`kind:"websocket"`、`status:101`、method/url、
  上行/下行字节、持续时长）；连接结束时再发 `websocketClosed`（帧计数不做协议解析，
  v1 只记字节与时长——解析帧会把 permessage-deflate 的坑带进来）。
- 检查器行显示 `WS` 徽章与上下行字节；`trafficLog` 同样可见。
- 失败回退：relay 建立失败按原 502 文案返回，不静默挂起。

**验收**

- 本地 wss echo fixture（自签证书，host 在检查清单）：`/execute` 注入的 WebSocket
  客户端收发 3 条消息成功；检查器出现一条 `101` + 字节数；`connections` 只加 1。
- 排除清单里的同一 host：仍走隧道（无 `url` 字段），行为不变。
- `websocket:false` 时回到 502；既有 MITM 15 项与 network 27 项不回归。

### 2. 请求/响应体捕获 + `Copy as cURL`（P1）

**现状依据**：检查器事件只有 host/kind/method/status/字节/ms（`ProxyEvent.swift:4-16`）；
MITM 把请求体与响应体直接转发，不保留任何片段（`mitm.rs` 的 `forward_request_body` /
`copy_response_body`）。"Ask the Agent" 只能拼 method/status/URL/字节/耗时
（`NetworkInspectorView.swift:149-154`），模型看不到 POST 了什么、返回了什么。

**增量**

- `ProxyEvent` 增 `requestBody: String?` / `responseBody: String?` / `bodyTruncated: Bool`
  （可选字段，旧事件解码安全）；单条上限 **32KB**，只在 HTTPS 检查开启时捕获。
- MITM 在转发的同时 tee 前 32KB：文本类（按 Content-Type 判断）保留 UTF-8，二进制
  记 `"(binary, N bytes)"`；chunked 按解码后字节计；超限标记 truncated。
- 检查器行可展开看请求/响应体（等宽 + 截断提示）；右键新增 **Copy as cURL**
  （method/URL/请求头/请求体；不带 Cookie 之外的秘密——Cookie 保留，便于复现）。
- **Ask the Agent** 的草稿带请求体/响应体摘要（各 2KB），模型可直接分析接口。
- `GET /proxy/local` 的事件带 body 字段；`trafficLog` 增 `includeBody` 参数（默认关）。

**验收**

- 本地 echo fixture：POST JSON → 事件请求体/响应体一致；1MB 响应只留 32KB 且
  truncated=true；二进制响应不出现乱码；检查器 AX 可见展开与 Copy as cURL。
- 内存：200 条事件 × 64KB 上限的驻留峰值可接受（事件上限已有 200，body 另限 32KB）。

### 3. 上游代理认证（P1）

**现状依据**：代理设置只有 kind/host/port（`ProxySettings.swift:16-21`，无用户名/密码）；
Rust 上游支持 HTTP CONNECT 与 SOCKS5（`crates/ext/proxy/src/lib.rs:157-159`），但
`connect_target` 不发 `Proxy-Authorization`、SOCKS5 只做无认证握手；全仓
`Proxy-Authorization` 零引用。公司网关要求认证时，本地代理链路直接 407。

**增量**

- `ProxySettings` 增 `username` 与 `passwordAccount`（密码本体进 Keychain，
  账号 `proxy-upstream-v1`；旧设置解码安全）；设置页两栏 + "保存到钥匙串"。
- Rust：HTTP 上游 CONNECT 带 `Proxy-Authorization: Basic …`；SOCKS5 支持
  RFC 1929 用户名/密码子协商；认证失败把 407 原因写进事件与日志。
- 应用侧：`URLSession` 的 proxy challenge 用保存的凭据应答；`ffmpegEnvironment`
  的代理 URL 带 `user:pass@`（仅进程环境，不落 argv/日志）。
- WKWebView 直连上游（本地代理关闭时）若 WebKit 把 407 交回导航层，用同一凭据应答；
  若 WebKit 不交回，则在设置页注明"需要认证时请开启本地代理"（本地代理是确定可用的路径）。

**验收**

- 假上游代理（要求 Basic + SOCKS5 用户密码）两套 fixture：经本地代理访问页面成功；
  错误密码得到明确 407 事件；凭据只在封闭钥匙串（E2E 断言数据目录外的明文不存在）。
- harness 覆盖 `ProxySettings` 新字段的旧解码与 `sessionProxyDictionary` 不变。

## 二、Agent 基础能力

### 4. MCP 富内容结果（P1）

**现状依据**：MCP 工具结果只取 content 数组里的 `text` 字段
（`MCPClient.swift:211-214`）——图片、音频、`resource_link`、`structuredContent`
全部被丢掉，服务器返回图片的工具在 Agent 眼里是空结果。视觉通道本身已经成熟：
工具结果以 `data:image/…` 裸串返回即进模型视觉（`AgentSessionStore.swift:182`、
`AgentService.swift:182-190`）。

**增量**

- `MCPConnection.callTool` 返回 `MCPToolResult { text, images: [Data], structuredJSON, resourceLinks }`。
- 执行层把 `images` 写进会话消息的 `imageDataURIs`（Tool role 也编码 text + image_url，
  与 user 消息同构）；`structuredContent` 追加为 JSON 文本；`resource_link` 追加
  "resource: <uri>" 行；音频 v1 只记"audio (N bytes)"（模型无音频输入）。
- 图片上限 4 张/次、单张 4MB；超限明确截断。错误路径仍走 `Error:` 约定。
- `imageDataURIs` 落盘会放大会话文件：MCP 图片写临时文件 + 消息只存路径？v1 直接
  存 data URI（与截图工具一致），并在结果预算里按图片豁免。

**验收**

- 假 MCP 服务器返回 text + PNG + structuredContent + resource_link：模型请求体里
  tool 消息是 text+image_url 数组（假端点回显断言）；会话落盘能重放；超限截断。
- harness 覆盖 content 解析（text/image/音频/资源链接/结构化）纯逻辑。

### 5. MCP 通知与热刷新（P1）

**现状依据**：stdio 客户端按 id 匹配响应，**无 id 的通知直接丢弃**
（`MCPStdioConnection.swift:9`）；HTTP 只做一次性 POST，从不建立 GET SSE 通道
（`MCPClient.swift` 的 `post`）。因此服务器改了工具列表只能手动重连。

**增量**

- stdio：把无 id 的 `notifications/*` 分发给 `MCPStore`；`tools/list_changed` /
  `prompts/list_changed` / `resources/list_changed` 触发对应列表重拉与 `rebuildTools()`。
- HTTP：按 MCP Streamable HTTP 规范建立长活 GET SSE 通道（`Accept: text/event-stream`，
  断线指数退避重连），解析 `event: message` / `data: {…}`；响应仍走 POST。
- 服务器 `notifications/message`（日志）进状态行尾部（最近 3 条），不刷屏。
- 重拉失败不清空旧表（保留上次成功结果，状态标 "refresh failed"）。

**验收**

- 假 MCP 服务器发 `tools/list_changed` → 工具表在 2 秒内多出一个工具、无需重连；
  HTTP 与 stdio 各一条；断线重连后仍能收到。
- 既有 MCP 61 项工具链用例不回归。

### 6. MCP 反向请求：Sampling + Elicitation（P0 · 旗舰 B）

**现状依据**：MCP 的服务器→客户端请求完全没有处理面：stdio 无 id 行丢弃
（`MCPStdioConnection.swift:9`），HTTP 无 SSE 通道；全仓 `sampling` / `elicitation` /
`roots` 零引用。MCP 2025-06-18 规范里，服务器可以借客户端的模型做摘要/改写
（sampling），也可以向用户提问（elicitation）——这是 MCP 生态从"工具"走向"协作"的分水岭。

**增量**

- 反向请求分发：`sampling/createMessage`、`elicitation/create`、`roots/list`；
  stdio 与 HTTP（依赖件 5 的 SSE 通道）都支持。
- **Sampling**：用当前活动模型档案执行（不带工具、system 用服务器给的 systemPrompt
  + 固定的"你是被 MCP 服务器调用的模型"边界说明）；`maxTokens` 与服务器请求取小值；
  每服务器开关 `allowSampling`（默认关）+ 每次请求的审批卡（可"始终允许"）；
  用量按消息记账（system 备注带 prompt/completion tokens），预算不足直接拒绝。
- **Elicitation**：把 `requestedSchema` 的平铺字段（string/number/integer/boolean/enum）
  渲染成表单（sheet）；accept/decline/cancel 三态回传；120 秒超时按 cancel；
  不支持的嵌套 schema 明确回 `cancel` 并说明。UI 走 Agent 面板的提问卡样式。
- **Roots**：`roots/list` 只返回 Agent 工作目录（用户可在设置里关闭该服务器读取）；
  v1 不暴露任意文件系统根。
- 安全：sampling 提示词与 elicitation 文案都可被服务器构造——审批卡显示服务器名、
  token 上限与提示词前 200 字符；默认全关。

**验收**

- 假 MCP 服务器发 sampling 请求：审批通过后模型回复回传、会话多一条带 token 的
  system 备注；开关关闭时服务器收到 `-32601`（method not supported）。
- elicitation 表单三态回传；超时 → cancel；拒绝的 schema 不崩。
- harness：sampling 消息构造、token 取小、schema 平铺解析；E2E 用假服务器全链路。

### 7. MCP 工具参数级规则（P2 · 安全）

**现状依据**：审批策略只有工具级（`ApprovalPolicy.swift` 的 Decision，含
`alwaysAllow`），"始终允许 readFile"会把任意路径都放行；没有参数模式/白名单。
MCP 工具的 `alwaysAllow` 风险更高（服务器可自定义参数语义）。

**增量**

- 每服务器可配 **Argument Guard**：`{tool, argument, mode, value}`
  （mode = prefix | suffix | contains | notContains | regex；空规则 = 不限制）。
- 执行前先过 guard：命中 `notContains`/regex 不匹配 → 直接 `Error: argument guard
  rejected <argument>`，不弹审批；全部 guard 通过才进入既有风险分级。
- 设置页工具展开行加"参数规则…"编辑器；桥 `GET/POST /mcp/guards`；`GET /mcp` 带规则。
- 纯逻辑 `MCPArgumentGuard`（Foundation-only）进 harness；默认无规则（行为不变）。

**验收**

- 假 MCP 服务器 `writeThing {path}`：规则 `prefix=/tmp/agent` 时，`/tmp/agent/a`
  放行、`/etc/passwd` 直接拒绝且无审批卡；regex 非法在保存时报错。
- 旧配置解码、重启保持、禁用工具时规则一并保留。

## 三、浏览器 + Agent 融合能力

### 8. 网络断点（P0 · 旗舰 C）

**现状依据**：检查器只能**事后**看与静态 mock/请求头改写（`LocalProxySettings`
的 mocks/requestHeaders）；看到一条异常请求后无法在它发出前暂停、改参数、放行。
Rust 代理已有事件通道与控制通道（`crates/ext/proxy/src/lib.rs:92-120` 的控制循环、
`record_request` 事件），但没有"挂起等待决策"的机制。

**增量**

- `MitmConfig` 增 `breakpoints: [{pattern, methods?}]`（URL 包含；空 = 不启用）。
  命中的请求在发往上游前**挂起**：发事件 `breakpoint`（id/method/url/headers/body 前 8KB/
  服务器 host），等待控制消息 `{"control":"resolveBreakpoint","id":…,"action":…}`。
- 动作：`allow`（原样放行）、`block`（回 403 + 说明）、`mock`（用给定 status/headers/body
  直接回应）、`modify`（替换请求头/请求体后放行）。30 秒无决策自动放行并记事件。
- Swift `LocalProxy` 维护 `pendingBreakpoints`；检查器显示"挂起中"分组与倒计时，
  行内放行/阻断/改写；Agent 工具 `networkBreakpoints {action:set|list|resolve, …}`
  同一账本（模型可自己"拦一条、看一眼、改一改"）。
- 断点只在 HTTPS 检查开启 + 主框架/子资源 HTTP 请求上生效；Upgrade 请求不挂起。

**验收**

- 本地 fixture：断点命中后请求在 1 秒内出现在挂起列表；allow 后页面拿到 200；
  block 得到 403；modify 改掉 `X-Test` 头后源站回显新值；30 秒超时自动放行。
- 同一 CONNECT 上的第二个请求不受前一个挂起阻塞（线程模型逐连接）；检查器与
  `trafficLog` 都能看到被挂起/已决策的记录。

### 9. 统一流量账本给 Agent（P2）

**现状依据**：`trafficLog` 只返回逐请求行（method/status/URL/字节/ms），没有请求体/
响应体摘要，也没有 WebSocket 条目（`BrowserToolProvider+PageTools.swift` 的
`trafficLog`）；检查器的"Ask the Agent"草稿同样缺体（`NetworkInspectorView.swift:149`）。
件 1/2 产出的数据还差最后一层"Agent 可读"的出口。

**增量**

- `trafficLog` 增参数 `includeBody`（默认 false）、`kind`（http|mitm|websocket）与
  `after`（时间游标）；返回每条请求的 method/status/host/URL/字节/ms + 可选体摘要
  （各 2KB）+ WS 上下行字节/时长。
- 检查器"Ask the Agent"复用同一格式化函数（单一真相），带体摘要。
- 账本仍只在内存（200 条），不新增持久化。

**验收**

- fixture 三条请求（GET/200、POST/201 带 JSON、WS 101）：`trafficLog` 行数、
  method/status、体摘要与 kind 过滤全部正确；`includeBody=false` 时不泄露体。
- 既有 `trafficLog` 用例不回归。

## 四、浏览器替人干活的能力

### 10. 页面资源打包（P1）

**现状依据**：批量下载只有图片（`downloadImages`，`Definitions.swift:882`）与视频
（`downloadAllPageVideos`）；`getTabResources` 只给 DOM/长任务/挂起状态
（`Definitions.swift:1046`），不能列出并保存页面的 CSS/JS/字体/媒体资源。

**增量**

- 新工具 `savePageAssets {kind?: images|styles|scripts|fonts|media|all, maxItems?: 50,
  folder?}`：经 `performance.getEntriesByType('resource')` + DOM 资源收集 → 去重、
  只留 http(s)、按大小/类型过滤 → 逐条走下载引擎到 `Downloads/<host>-assets/` →
  **立刻返回清单**（长任务不阻塞回合）；`manifest.json` 记录 URL/文件/字节/失败原因。
- 右键"Save Page Resources…"调同一规划逻辑（P2 入口）。
- 上限 50 条、单文件 500MB 保护；失败项标注不重试。

**验收**

- fixture 页（2 CSS/2 JS/1 字体/1 图片/1 重复）：`all` 得到 6 条去重清单与
  manifest；`images` 只下图片；`maxItems=3` 截断并说明；文件字节与源一致。
- 工具链 E2E + `downloadImages` 既有用例不回归。

### 11. 批量下载页面链接（P2）

**现状依据**：`readURLs` 能批量**读**链接（v0.8.99），下载侧只有批量图片/视频；
页面上的 PDF/ZIP/文档链接要用户逐个点。

**增量**

- 新工具 `downloadPageLinks {pattern?, sameHost?: true, maxItems?: 20}`：收集主文档
  `<a href>`，按 URL 通配/扩展名过滤 → 去重 → 走下载引擎（文件名取 URL 末段，
  冲突加序号）→ 立刻返回清单；非 http(s)、`javascript:`、已下载过的跳过。
- 与 `downloadImages` 共用规划/命名纯逻辑（`LinkDownloadPlan` 进 harness）。
- 失败项带原因；上限 20，超限截断并说明。

**验收**

- fixture 页 6 个链接（3 个 .pdf、1 个站外、1 个 javascript:、1 个重复）：
  `pattern=*.pdf` 只排 3 条、去重、`/downloads` 里文件正确；`maxItems=2` 截断。
- 工具链 E2E；默认无 pattern 时只下同主机 http(s) 链接。

### 12. 网页朗读导出 m4a（P2 · 小件）

**现状依据**：Reader 的 TTS 只在端上播放（`ReaderSpeechService.swift`，
`AVSpeechSynthesizer`），没有导出音频；想离线听长文只能守着重播。

**增量**

- Reader 工具栏与工具 `exportPageAudio {voice?, rate?}`：按段落喂
  `AVSpeechSynthesizer.write(_:toBufferCallback:)`，AVAssetWriter 写 m4a 到
  `Downloads/<title>.m4a`；进度/取消（取消删残件）；段落间加 200ms 静音。
- 文件命名冲突加序号；失败按 `Error: ` 约定；导出在后台任务，立即返回任务 id +
  完成时 system 备注（沿用长任务模式）。
- 声音用系统当前朗读语音；不引入新依赖、不联网。

**验收**

- fixture 文章（3 段）→ .m4a 落盘、`ffprobe` 能读出音轨与时长 ≳ 朗读估算；
  取消不留残件；重复导出加序号。E2E 以文件存在 + ffprobe 为准（不做听感判断）。

## 五、贯穿（可靠性与可发现性）

- 每项的单测/E2E 随实现一起交；CHANGELOG 走 `scripts/changelog.py`；
  What's New 0.8.100 条目（`tests/check-whatsnew.py --require` 发版强制）；三语文案；
  新工具自动进 `<tools>` 索引（从 `toolDefs` 生成）与工具名 fixture。
- 新桥端点进 `AutomationServer` 的自描述目录；涉及状态机的（断点/采样/通知）
  都带 `GET` 观测端点。
- 发版闸门：190 全量、agent-eval 全过、perf-probe、Release clean 双架构零警告。

## 六、交付顺序（风险前置）

1. **MCP 富内容 + 通知/SSE 通道**（4、5；为 6 铺路，改动集中）。
2. **MCP sampling + elicitation**（6，旗舰 B；协议 + UI，最长链路）。
3. **MCP 参数规则**（7，纯逻辑先锁）。
4. **请求/响应体捕获 + Copy as cURL**（2，断点前置）。
5. **网络断点**（8，旗舰 C；Rust 控制 + Swift UI/工具）。
6. **WebSocket 真透传**（1，旗舰 A；rustls 双向 relay，风险最高，独立提交）。
7. **上游代理认证**（3，Rust 握手 + Keychain + 设置）。
8. **账本出口**（9）、**资源打包**（10）、**批量链接**（11）、**朗读导出**（12）。

## 七、不做 / 候选

- HTTP 上游连接复用（TLS 会话池；收益主要在 keep-alive，单列）。
- SOCKS5 上游链路上的 MITM（协议叠加复杂，单列）。
- 按 URL 的节流规则（现有按主机 + 共享桶已够用）。
- MCP roots 的任意目录暴露（v1 只给工作目录）。
- WebSocket 帧内容解析（只记字节/时长；permessage-deflate 先不碰）。
- 用 Rust 重写 HLS/媒体批处理。

## 八、风险与回退

- **wss 双向 relay** 是最大风险面：rustls 非阻塞 + poll 的边界（半关闭、TLS alert、
  限速睡眠）容易出隐蔽 bug。独立提交 + 单测（echo / 半关闭 / 客户端先断）；
  出问题把 `websocket` 默认值改回 false（回到 502 + 排除清单），不影响其它项。
- **断点挂起**可能拖住页面：30 秒硬超时 + 逐连接线程 + 不阻塞其它 CONNECT；
  先只对主框架/文档请求生效，稳定后再放开子资源。
- **MCP 反向请求**是新的信任面：sampling/elicitation 默认全关、审批卡显示服务器名与
  提示词摘要；服务器发未知 method 一律 `-32601`。
- **体捕获内存**：事件 200 条 × 64KB + 断点体 8KB，均在可控范围；上限不可省。
- **代理认证**在 WKWebView 直连路径上受 WebKit 限制：本地代理链路是确定路径，
  直连路径若拿不到 proxy challenge 就在设置页明说。

## 九、需要你点头

1. **范围**：12 项全做，还是先做 1–10（朗读导出/批量链接顺延）？建议全做。
2. **MCP sampling/elicitation 默认关**（每服务器开关 + 每次审批），同意否？
3. **WebSocket v1 只记字节与时长**、不解析帧内容，同意否？
4. 版本号 **v0.8.100**（构建号 640）确认。
