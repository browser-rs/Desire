# 端上 Rust 扩展专章（crates/ext + crates/tools）

> 2026-12-13 从 `AGENTS.md` 整段搬来（AGENTS 瘦身），内容原样保留。设计稿见 `RUST-TOOLS-DESIGN.md`。

## 端上 Rust 扩展（crates/ext + crates/tools，2026-12-06 起）

设计与实施记录见 `docs/RUST-TOOLS-DESIGN.md`。要点：

- **一个二进制** `desire-tools` 随包进 `Contents/MacOS/`；源码在 `crates/ext/*`（每个扩展
  一个库 crate）+ `crates/tools`（薄宿主：协议、注册表、超时、看门狗，不含功能代码）。
  加能力 = 新建一个 crate 实现 `Extension`（`spec()` 自述 + `call()`）+ 在宿主
  `registry()` 加一行；协议只增不改（`PROTOCOL = 1`），Swift 侧靠 `info` 握手发现能力。
- **构建**：Xcode 的 `Build Rust sidecar` 脚本阶段调 `scripts/build-sidecar.sh`——按
  `$ARCHS` 编译、thin LTO + 单 codegen unit + `opt-level=s`、裁符号、lipo、拷贝、用
  `EXPANDED_CODE_SIGN_IDENTITY` 签一次。为此工程把 `ENABLE_USER_SCRIPT_SANDBOXING`
  改成了 **NO**（cargo 要写 `~/.cargo`、首次构建要联网）；**App Sandbox 仍是 NO，
  勿混为一谈**。本机需要 cargo（`~/.cargo/bin`）；本机 Release 只出 arm64（工程默认），
  x86_64 切片由 CI 的 `ARCHS=x86_64` 作业验证，与 app 本身同口径。
- **调用**：Swift 侧 `SidecarClient`（`Features/Agent/`）按 stdin 一行 JSON 请求、stdout
  一行一条消息（`type == "result"` 收尾）读结果；不可用/协议不符/超时一律回退到原
  Swift 路径——辅助程序坏了只影响"快与好"，不让功能不可用。桥端点
  `GET /sidecar/info`、`POST /sidecar/run`、`POST /sidecar/override`（测试用）。
- **当前扩展**：`ping`（握手）、`fetch`（静态取页 + 正文抽取，`readURL` 先走它，正文
  过短或页面已开时回退离屏 webview）、`document`（xlsx/xlsb/xls/ods、docx、pptx、
  csv/tsv 取文；docx 标题/表格/批注、pptx 备注按 rels 映射；v0.9.21 ⑫ 起还有字幕
  srt/vtt/ass/ssa 带时间戳、`.ipynb` 按单元格展开、`.ics` 事件与 `.vcf` 联系人字段）。
- **体积**（实测 aarch64）：默认 release 10.3MB → 裁符号 9.3MB → LTO + `opt-level=s`
  7.9MB（gzip 3.1MB）。二进制不变时差量成本为零；CI 构建日志会打印它的 sha256。
- **验证**：`cargo fmt --check`、`cargo clippy -p desire-ext -p desire-tools -p
  desire-ext-fetch -p desire-ext-extract --all-targets -- -D warnings`、`cargo test`
  同名四个包；`bash tests/run-targeted.sh --no-activate sidecar`（55 项，不占前台）。
- **Rust 代码不进 app target** 的老规矩不变（进包的只有构建产物）。

### 批 2/3 补充（2026-12-06）

- **`run` 监督器**：`runCommand` 与后台命令优先走它——独立进程组（超时/取消
  TERM→1s→KILL 整组，孙进程不漏）、头尾各 64KB 输出、rusage；可选 Seatbelt
  （AI → System Access → Command Sandbox：off / 只读 / 工作区可写，默认 off；
  沙箱不可用会明确失败，不静默降级）。宿主被 SIGTERM/SIGINT 时把信号转发给子进程组。
- **流式事件与服务模式**：`Extension::call_streaming` + `EventSink`，stdout 可带
  `{"type":"event","event":"output",…}` 行；`Spec.mode = service` 的扩展（`proxy`）
  走 `Context.control`（stdin 后续行转发，EOF = 关闭），不受一次性看门狗约束。
  后台命令靠它把**全量输出**写进作业日志（`DESIRE_JOB_ID`/`DESIRE_LOG_FILE` 经 `env` 传）。
- **本地代理（批 3a）**：`proxy` 服务只绑 127.0.0.1 随机端口，CONNECT 隧道与明文
  HTTP 都按字节节流（令牌桶 + 延迟/抖动）、按主机阻断/放行、按 host 记账；用户自己的
  HTTP/SOCKS5 代理作为上游。入口：响应式栏"网络条件"（Off / Slow 3G / Fast 3G /
  Wi-Fi / 自定义…）与桥 `GET|POST /proxy/local`。**回环/内网地址不走
  `proxyConfigurations`**（WebKit 行为），本地页面节流不了。
- **HTTPS 检查（批 3b，默认关）**：`mitm-ca` 一次性命令生成 CA（私钥只进钥匙串，
  账号 `mitm-ca-v1`）；`proxy` 的 `mitm` 参数做 TLS 终止 → 响应 mock / 请求头改写 /
  URL 级事件。信任安装/移除走 `SecTrustSettingsSetTrustSettings(.user)`，**会弹系统
  授权窗**，只在用户点按设置页按钮或桥 `POST /proxy/mitm/ca` 时发生。设置 › 网络有
  Local Proxy 分区；桥 `GET/POST /proxy/mitm/ca`、`/proxy/local` 增
  `httpsInspection`/`mitmHosts`/`mocks`/`requestHeaders` 与 `urls`/`mocked`。
  三条实测坑（详见 docs/RUST-TOOLS-DESIGN.md §10.7）：rustls 在本二进制里必须用
  **aws-lc-rs**（reqwest 已启用，再加 ring 会双 provider panic）；叶证书必须带
  **AKI**（OpenSSL 才认）；TLS 收尾必须 `send_close_notify()`。`network` 套件开头
  断言 `startup.secrets == "file"`，非封闭实例拒绝跑（会写钥匙串）。
- **两个实测坑**：① `FileHandle.read(upToCount:)` 会等凑满 count 或 EOF——读长驻
  服务的输出必须用 `read(2)`（否则日志攒到进程退出才到）；② `Process.terminationStatus`
  在进程还活着时读会抛 `NSInvalidArgumentException` 直接杀应用（崩溃报告实测），
  先判 `isRunning`。
- **下载引擎（v0.8.97）**：`desire-tools download` 是长驻服务——`ready`（服务已起）→
  `meta`（总大小/段数/是否支持 Range）→ `progress`（250ms）→ `done`（path/bytes/sha256）；
  `pause`/`resume`/`cancel` 走控制行。分段各写 `<path>.partN`，完成时拼接并边拼边算
  SHA-256；服务器忽略 Range 时单段回退。`DownloadStore` 新建行优先走它（resumeData
  续传仍走 URLSession），失败一次即本进程回退；本地代理运行中用单连接（节流按连接计）。
  **协议要点**：服务必须先发 ready 再探测——单次下载失败走最终结果，不能表现成
  "服务启动失败"（否则调用方会误禁用引擎）。
- **网络工具（v0.8.97）**：`networkConditions` / `mockResponse` / `trafficLog` 三个
  Agent 工具（前两个写操作走审批，trafficLog 只读）。`mockResponse add` 要求本地 CA
  已创建且被信任，否则按 `Error: ` 约定明确报错。E72 与 tools 套件覆盖。
- **本地代理请求体（v0.8.97 修）**：明文 HTTP 现在转发 Content-Length/chunked 请求体
  （此前只发头，任何 POST 经代理都会被截断）；`read_head` 逐字节读到空行，块读会吞掉
  请求体开头。改这块先跑 `cargo test -p desire-ext-proxy`（含 POST 回显用例）。
- **MCP stdio 环境（v0.8.97）**：默认最小集合（`MCPEnvironment.allowlist` + `LC_*`），
  新建服务器默认不继承应用环境，存量保持继承；每服务器"继承应用环境"开关 +
  `POST /mcp/inherit`。
- **网络语义收真（v0.8.98）**：
  - **共享令牌桶**：`ProxyServer` 的 `SharedLimiter` 被所有连接、两个方向共用（债务模型：
    锁内扣额度、锁外睡眠）；`Throttle.hosts` 空 = 全部，命中才限速/加延迟。改这块先跑
    proxy 单测（含"两条并发共享一个桶"与"按主机"两例）。
  - **MITM 长连接**：同一客户端 TLS 连接循环处理请求（请求/响应四种 framing），上游仍
    每请求短连接；`MitmConfig.exclude_hosts` 命中的 host 在 CONNECT 阶段直接隧道；
    Upgrade 在 v0.8.100 起改为真透传（旧 502 已删除，见下）。MITM 连接现在计入 connections。
  - **下载跨重启续传**：暂停写 `download-resume/<id>.json`（url/path/total/connections），
    引擎 `keepPartial` + `expectedTotal`；应用退出（stdin EOF）映射为 shutdown **保留分片**
    （只有 cancel 才删）。`hydratePortableResume` 同时恢复 Rust 检查点；完成/取消/删除清文件。
  - **网络检查器**：`LocalProxy` 是 ObservableObject，`events` 上限 200；桥 `GET /proxy/local`
    带 `events`、`POST /proxy/local/reset`。入口：响应式栏网络菜单 + 设置 › 网络。
  - **What's New 结构化**：`WhatsNewCatalog` 每版一条（新→旧），面板按"上次看过之后"展示；
    `tests/check-whatsnew.py`（release.sh 带 `--require`）与 harness 共同校验——漏更发版失败。
- **网络栈最后一公里（v0.8.100）**：
  - **wss 真透传**：请求带 `Upgrade` 时保留 `Connection: Upgrade` 发上游；响应 `101`
    原样转发后，用 rustls 非阻塞 API 双向 relay（两个 socket 都切非阻塞、5ms 空转），
    101 事件 `kind=websocket` 带上下行字节。Rust 单测 `websocket_upgrade_relays_bytes_both_ways`；
    旧「Upgrade 回 502」的行为与测试已删除。回退 = 撤销该提交（没有运行时开关）。
  - **请求/响应体捕获**：MITM 转发时 tee（请求体/响应体各 32KB、请求头 8KB），chunked
    按解码后的 payload 记；二进制记 `(binary, N+ bytes)`。事件字段 `requestHeaders`/
    `requestBody`/`responseBody`/`bodyTruncated`；检查器可展开、`Copy as cURL`、
    Ask 带正文；`trafficLog(includeBody:true)`。截图/工具结果预算对 MCP 信封与图片
    豁免（截断 base64 会毁图）。
  - **断点**：`MitmConfig.breakpoints=[{pattern,methods}]`；命中的请求在 mock/转发前
    挂起，发 `breakpoint` 事件（id/method/url/headers），等控制行
    `{"control":"resolveBreakpoint","id":…,"action":"allow|block|mock|modify"}`，
    30 秒超时放行。Swift `LocalProxy.pendingBreakpoints` + 检查器三键；桥
    `GET/POST /proxy/breakpoints*`；Agent 工具 `networkBreakpoints`。block/mock
    前要把请求体读掉（keep-alive framing），modify 只改头（v1 不换 body）。
  - **上游代理认证**：`ProxySettings.username` + 钥匙串密码（账号
    `proxy-upstream-v1`）；只有本地代理链路的上游会带凭据（HTTP CONNECT Basic /
    SOCKS5 RFC 1929）。WebKit 直连代理（本地代理关）没有凭据 API——设置页已注明。
  - **MCP 补全**：工具结果解析 `text/image/audio/resource_link/resource/structured`，
    文本+图片用 `MCPRESULT:{json}` 信封，消息层拆成 `content` + `imageDataURIs`
    （tool role 也编码 text + image_url）；参数守卫 `MCPArgumentGuard` 在审批前执行
    （缺参数也算不满足，regex 保存时校验）；stdio 的**带 id 反向请求**在
    `pending` 里找不到 continuation 时也必须派发；HTTP 走 GET SSE 长活通道
    （404/405 停用、其它错误指数退避）。**当前 URLSession 的 `bytes.lines` 不交付
    SSE 帧末尾的空行**——每条 `data:` 行解析成功就立即派发，别等空行。
    sampling 用每服务器 `allowSampling`（默认关）+ 活动模型；elicitation 平铺 schema
    走非模态 sheet（无窗口直接 cancel），桥 `GET/POST /mcp/elicitation*` 可代替鼠标；
    roots 默认空，开启后只给 Agent 工作目录。
  - **替人干活**：`savePageAssets`（kind 过滤/去重/50 上限/manifest）、
    `downloadPageLinks`（glob/子串、同主机、20 上限）、`exportPageAudio`
    （AVSpeechSynthesizer → CAF → `/usr/bin/afconvert` AAC/m4a，60 段上限）。
  - **测试夹具坑**：模块级脚本在赋值后再写 `global x` 是 SyntaxError（生成的
    MCP 假服务器踩过）；`MCPArgumentGuard` 的 `id` 必须可省略（桥/手写 JSON）。
- **MCP OAuth 2.1（v0.8.99）**：远程 MCP 401 → `WWW-Authenticate` 的 `resource_metadata`
  （缺省 `/.well-known/oauth-protected-resource`）→ AS 元数据（`oauth-authorization-server`
  / `openid-configuration`）→ 动态注册（RFC 7591）→ PKCE S256（回调
  `desire-mcp://oauth`，已在 Info.plist 注册）→ 换 token → Keychain
  `mcp-oauth-<uuid>`（access/refresh/expiry/tokenEndpoint 一条 JSON）→ 重试。过期或
  再次 401 用 refresh 换一次；没有 refresh 就标 `authorization required`（设置页出现
  Sign In）。手填 Bearer 仍可回退（OAuth 优先）。**刷新要跨重启可用，令牌记录里必须带
  `tokenEndpoint`**——别只放内存 pending（重启后 pending 为空）。桥：`GET /mcp/oauth`、
  `POST /mcp/oauth/start|complete|signout`（start/complete 绕过系统浏览器，供 E2E；交互式
  登录走 `ASWebAuthenticationSession`，必须由用户点按，测试不能代点）。E2E
  `python3 tests/mcp-oauth-e2e.py`（18 项：假 AS 校验 PKCE、401→refresh→新令牌、登出、
  令牌只进封闭钥匙串）；纯逻辑在 `MCPOAuthCore.swift`（harness 10 项）。
- **DPP 事件对象形态（v0.9.0 件 7）**：events 的字符串简写归一为 `{watch}`；
  对象形态 `{watch, on, debounce, compare}` **原样保留**（desire-protocol.js 与
  `DesireProtocol` 容错解码两侧同步，别再展平）。`on` = `appear`（默认，匹配数
  0→正跳变）| `text-change`（被匹配元素文本变化，detail 带 value/previous；
  未知值按 appear + warning）。`debounce` 每事件 0.5–60s（JS 侧按事件节流 +
  PageEventHub 按声明值防抖，未声明回默认 3s）；`compare` 数值跨线条件
  （gt/lt/eq 恰一条）**在宿主侧判**（`DPPEventCore.crossing`：首测只记基线、
  穿越才命中、解析不出数值降级为普通 text-change；纯逻辑进 harness）。
  observer 安装后立即 `scan(true)` 做一次**基线扫描**（只记状态不发事件）——
  否则首次真实变化会被当成基线吞掉（阈值跨线永远不触发，v0.9.0 实测）。
  `ProtocolEvent` 改变了 `events` 的值类型：`JSONSerialization` 不能直接吃
  Codable struct，桥 `/protocol/inspect` 手动摊平（同 views 教训）；DevTools
  面板/快照/AgentSessionStore 事件提示都改读 `.watch`。
  E2E：`python3 tests/dpp-e2e/event_e2e.py`（17 项，先起 daemon
  `nohup python3 tests/dpp-e2e/serve_daemon.py`）。**假档案必须带 key**——封闭
  实例的 FileKeychain 是空的，缺 key 的回合在发请求前就失败，看起来像"事件没
  触发"（wait_turn_done 会被失败警告消息骗过）；daemon 的 `/tmp/dpp_audit`
  日志目录已改为自建、写失败不致命（缺目录曾让所有假模型调用抛异常）。
- **断点体改写（v0.9.0 件 6）**：`BreakpointDecision::Modify{headers, requestBody,
  responseBody}`（控制行 action=modify，requestBody/responseBody 可选）。挂起前
  **预读** Fixed ≤ 64KB 的请求体（断点事件带 `requestBody` 预览 +
  `requestBodyTruncated`；chunked/超大不预读、不支持换体）；请求体替换后重算
  Content-Length、摘除 transfer-encoding；响应体替换在拿到上游响应头后生效——
  上游体直接丢弃（短连接弃 socket），客户端收到状态行沿用上游、逐跳/体相关头
  过滤重写的响应。**命中 mock 规则时以 mock 为准**（响应替换不生效，v1 语义）。
  **体拷贝循环必须按剩余字节数读**（`buffer[..remaining.min(len)]`）——按 16KB
  缓冲整读会多读并把 chunk 边界后的字节丢掉（v0.8.100 遗留 bug：chunked
  请求/响应会死锁或截断；v0.9.0 新单测抓到后四个循环全修）。检查器待决卡有
  体编辑框（Rewrite request/response 预填预览体）；工具 `networkBreakpoints`
  与桥 `/proxy/breakpoints/resolve` 同参数（decision=modify + 两个体字段）。
  E2E：`local-proxy-e2e.py`（40 项，含请求体改写三连）；响应改写与 chunked
  拒绝在 Rust 单测（22 项）。
- **MCP 两级同意（v0.9.0 件 4/5）**：sampling 总闸是 per-server `allowSampling`
  （默认关）；**打开时默认 `samplingRequireApproval=true`**——逐次审批卡
  （Allow Once / Allow Always / Deny；**30 秒无人应答 = 拒绝**，Always 写回
  per-server）。桥 `GET /mcp/sampling` 列挂起项、`POST /mcp/sampling/resolve
  {decision: allow|always|deny}` 代替鼠标；无窗口实例直接拒绝、不阻塞。设置行
  "Ask before each sampling request" 可关逐次询问。roots：`allowRoots` 打开后
  `roots/list` = Agent 工作目录 + `MCPServer.rootDirectories`（NSOpenPanel 显式
  添加、逐条移除；失效目录静默剔除）；桥 `POST /mcp/roots {allow, directories}`。
  E2E：`mcp-reverse-e2e.py`（18 项：拒绝/允许一次/总是允许/额外目录/失效剔除）。
- **更新链路抗限流（v0.9.0 件 12 · 2026-12-07 现场事故）**：安装版报
  "Release has no macOS zip asset for this architecture" 的常见真因是
  **api.github.com 对共享代理出口 IP 限流**（403 + 没有 assets 的 JSON；旧实现
  `releaseAssets()` 的守卫把它当成"没有资产"误报）。现在：安装路径失败 →
  `directAssets(forTag:)` 用已知 tag 构造 github.com **下载直链**（zip +
  SHASUMS256.txt，下载端点不受 API 限流）；检查路径 `/releases/latest` 不可用 →
  **releases.atom**（不走 API 限流）取首条 `<entry>` 的 `<id>` 尾段作 tag。
  命名约定 `Desire-<tag>-macos-<arch>.zip` 是回退的硬依赖（`UpdateFeedCore`，
  进 harness）。验证时的两个坑：`update.apiURL` 是**进程级静态量**（改默认值必须
  在实例启动前；`--fresh` 会清隔离域 → 先起、写、再同目录重启）；调试构建
  `canSelfUpdate=false` 要先写 `update.allowAnyPath=1`。判据：日志出现
  `assets fetch failed — using direct URLs` 且 `downloading Desire-<tag>-macos-<arch>.zip`。
  注意：**08.100 及更早的安装版仍是旧逻辑**——用户当前更新：临时关系统代理直连
  或从发行页手动下载 zip；修复随 0.9.0 生效。
- **DPP 声明面补齐（v0.9.0 件 8/9）**：`testAccounts`（name/purpose?/expiresAt?，
  **非凭据**）进 `docs/dpp-schema.json` + `DesireProtocol.testAccounts`（逐条
  容错、坏条目跳过）+ 协议快照的 "Test accounts declared by the site…" 行（Agent
  登录墙测试可见；凭据仍不自动填）；规范页 `website/dpp/spec.html` 已补该行
  （公共托管早已在 `website/dpp/`，不是缺口）。适配器体检：桥
  `/dpp/adapters/verify` 与设置页"验证"按钮**共用 `DPPAdapterVerifier`**（打开的
  匹配标签逐视图数元素；-1 = 选择器抛错）；命中即
  `DPPAdapterStore.markVerified` 写 `verifiedAt`（设置页"多少天未核对"据此算）。
  **死代码判定要同时 grep 文件名与类型名**：`DevToolsPerfPanel.swift` 里的类型叫
  `PerformancePanel`，`DevToolsPanel:60` 在用——按文件名 grep 得出"零引用"会删断
  编译（审计稿"四死文件"据此过期）。
- **审计 P2 复核（v0.9.0 件 10）**：本轮修复/收口：桥事件索引补齐 9 个 SSE 事件
  （R4-2）；`SyncQRLoginSheet` status=2 无令牌对、连续 5 次轮询失败都明确提示并
  结束（不再无声续轮）；`UpdateChecker.seenTag` 自 v0.8.54 起只做通知去重（早非
  "有没有更新"的判据）；DevTools 死文件结论过期（见上）。**仍留后续**：
  TabGroupPanel 颜色死控件、容器删除后 dataStore 残留（`removeContainer` 注释为
  有意设计——`purgeData` 是显式清理口）、BlockedElementRule 匹配过宽、Agent 图片
  80ms 流式 flush 重解码、R4 文档类（ARCHITECTURE.md 漂移 / MSExInstaller 解包
  超时 / ci.yml 选包确定性）。
- 验证入口：`bash tests/run-targeted.sh --no-activate sidecar`（37 项）、
  `… tools`（61 项）、`… network`（40 项）、`… download-resume`（8 项，脚本自行重启实例）、
  `… mcp-oauth`（18 项）、`… mcp-reverse`（18 项）、`tests/dpp-e2e/event_e2e.py`
  （17 项，需 daemon）。
