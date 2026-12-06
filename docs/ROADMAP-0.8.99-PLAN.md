# v0.8.99 规划稿（2026-12-07）—— 四主题：浏览器基础 · Agent 基础 · 融合 · 替人干活

> 按 `docs/ROADMAP.md`「版本主题框架」（2026-10-16 用户定稿）：**每一版围绕四个主题展开，
> 各 1–3 项**。本稿 **12 项**：① 2 项、② 5 项（用户要求 MCP 优化全做）、③ 2 项、④ 3 项，另加贯穿项。
>
> 依据均为 2026-12-07 代码实测（基线 `eae07880`；路径相对 `apps/macos/Desire/` 或仓库根）。
> **核实先于规划**：本轮剔除两个过时候选——"地址栏没有候选下拉"（`SelectedTabContent.swift:747`
> 已有下拉）与"媒体键没接"（`Browsing/MediaKeyRouter.swift` 已接 playPause/next/previous）。

> **状态（2026-12-07）**：已发版（`9119a2b0` / 构建 639 / tag `v0.8.99`；云端 run
> [47701239241](https://github.com/browser-rs/Desire/actions/runs/47701239241) 四作业全绿）。
> 最终闸门：harness 5156/0、190 全量 191/191、agent-eval 186/186、perf-probe 7/7
> （冷启动 400ms）、Release clean 零警告；真实差量 5.9 / 6.6MB。

## 已审定（2026-12-07）

> 用户："全做 另外 MCP 的优化也全做"——12 项全做；MCP 覆盖默认关（注解优先）；
> 限速档位按建议（不限 / 1 MB/s / 500 KB/s / 100 KB/s）；版本 **v0.8.99**（构建号 639）。
> 新增两项 MCP 优化：**令牌入钥匙串**（安全，P0）与**远程 OAuth 2.1**（P1）。

---

## 一、浏览器基础能力

### 1. 每下载限速（P1）

**现状依据**：Rust 下载引擎没有速率参数（`crates/ext/download/src/lib.rs` 的 `DownloadSpec`
只有 url/path/connections/headers/proxy/expectedSha256/keepPartial/expectedTotal）；全局
节流只有本地代理（整机）；批量媒体有 `maxBandwidth`，常规下载没有；`DownloadItem` /
`HistoryItem` 都没有限速字段。

**增量**：引擎 `bytesPerSecond`（0 = 不限，所有分片共用一个令牌桶）+ 控制行
`{"control":"limit","bytesPerSecond":N}` 运行中改速；`DownloadItem.speedLimit`（内存）+
`HistoryItem.speedLimit`（Optional，旧行解码安全）；checkpoint 带上限速；行菜单
"Speed Limit" 子菜单；桥 `POST /downloads/limit`，`GET /downloads` 带 `speedLimit`。

**验收**：1MB fixture @100KB/s ≥8s（不限 <1s）；运行中改速立即生效；暂停→重启→恢复后
仍生效；Rust 单测（共享桶跨分片、控制行改速）；network 套件加一段。

### 2. 下载完成动作（P2 · 小件）

**现状依据**：下载完成后只落盘 + 通知；"打开文件"是用户手动点（`DownloadStore.openFile`
由 UI 调用）。没有"完成后自动打开"或"完成后在 Finder 中显示"的设置。

**增量**：设置 › Downloads 两个开关（默认关）：完成后自动打开、完成后在 Finder 显示；
行菜单也能对单条设置"完成后打开"。`placeFile` 完成路径读取设置。

**验收**：E2E 下载 fixture → 打开开关后 `NSWorkspace.open` 被调用（可用桥注入的假
opener？退化为断言完成回调标志 + 手动目测）；设置持久化。

## 二、Agent 基础能力

### 3. MCP 工具注解 → 风险分级（P0）

**现状依据**：`ToolRisk.classify` 对 `mcp_` 一律 `.dangerous`（`Features/Agent/ToolRisk.swift:51`），
dangerous 档每次调用都弹审批、不提供"始终允许"（`ToolRisk.swift:36-40`；
`AgentSessionStore.swift:135`）；`tools/list` 的 `annotations` 根本没解析——`MCPTool` 只有
name/description/inputSchemaJSON（`Features/MCP/MCPClient.swift:4-8`）。

**增量**：两种传输都解析 `annotations`；纯函数 `MCPToolRisk.classify`：
`readOnlyHint == true` → readonly；`destructiveHint == false` → sideEffect（可"始终允许"，
按工具名持久化）；其余 → dangerous（无注解维持现状）。每服务器覆盖 `requireApproval`
（默认关）；设置页工具列表带风险徽章；审批卡显示 MCP 服务器名与注解摘要。

**验收**：harness 分类三分支 + 覆盖优先级；新 `tests/mcp-permissions-e2e.py`（假 MCP
stdio 服务器三个工具）：只读无审批、非破坏写"始终允许"后不弹、破坏性每次弹、覆盖打开后
只读也弹；评估新增 E73。

### 4. MCP 工具级开关（P1）

**现状依据**：`MCPStore.rebuildTools` 把所有服务器的所有工具无条件拼进 `toolDefs`，提示词
`<tools>` 索引与工具预算随服务器膨胀（Doctor 的 schema 漂移哨兵在盯）。

**增量**：`MCPServer.disabledTools: [String]?`（Optional 解码安全）；设置页每服务器工具
复选；`rebuildTools` 过滤；桥 `POST /mcp/tools {name,tool,enabled}`，`GET /mcp` 每工具带
`enabled`；禁用后模型再调用返回 `Error: tool is disabled on this server`。

**验收**：禁用后 `/mcp`、`toolDefs`、`<tools>` 索引都不再出现；重启用恢复；跨重启保持；
harness 过滤逻辑 + 旧配置解码。

### 5. MCP prompts / resources 面板（P2）

**现状依据**：`MCPStore` 握手后拉取 `serverPrompts`/`serverResources`，但只有
`mcpPrompts`/`mcpResources`/`mcpReadResource` 三个工具能用（`BrowserToolProvider+Definitions.swift:2193+`）；
设置页 MCP 行只列工具，prompts/resources 只在桥的计数里（`AutomationServer.swift:3984`）。

**增量**：设置页每个服务器加"Prompts & Resources"展开/Sheet：列出名称与描述，
"Insert into Agent"（把模板填入当前 Agent 输入框）与"Copy"；资源可预览文本。
不新增网络调用（用已拉取的数据）。

**验收**：假 MCP 服务器带一个 prompt 与一个 resource → 面板可见、插入动作写入输入框、
复制可用；三语文案。

### 6. MCP 令牌入钥匙串（P0 · 安全）

**现状依据**：`MCPServer.authToken` 是 Codable 字段，随 `servers` 一起
`DiskStore.save(…, key: "mcp-servers")` 落进 UserDefaults 明文（`MCPStore.swift:136-149`）；
设置页虽用 SecureField，但值仍进偏好文件。`KeychainService` 已支持按账号存取，MCP 没有用。

**增量**：令牌改存 Keychain（账号 `mcp-token-<uuid>`）；`MCPServer` 不再持久化 token
（保存前清空字段）；启动时把旧偏好里的 token 迁移进 Keychain 并清掉明文；设置页状态读
`hasToken`；删除服务器时删 Keychain 条目。

**验收**：迁移后偏好文件里搜不到 token（`defaults read` / plist 断言）、Keychain 有对应
条目；重连/调用正常；删除服务器清条目；harness 覆盖迁移决策（纯逻辑）。

### 7. MCP 远程 OAuth 2.1（P1 · 旗舰）

**现状依据**：HTTP MCP 只支持手填 Bearer（`MCPClient.swift:97`），没有 401 处理、没有
授权发现；全仓没有 `AuthenticationServices`/`ASWebAuthenticationSession`。MCP 2025-03-26
规范要求远程服务器用 OAuth 2.1（受保护资源元数据 RFC 9728、AS 元数据 RFC 8414、动态
客户端注册 RFC 7591、PKCE、resource 参数 RFC 8707）。

**增量**：
- 401 + `WWW-Authenticate` → 发现 `/.well-known/oauth-protected-resource` → AS 元数据 →
  动态注册（无 client_id 时）→ `ASWebAuthenticationSession`（PKCE S256）→ 换 token →
  存 Keychain（access/refresh/expiry）→ 重试原请求；过期/再次 401 自动 refresh。
- 设置页服务器行显示授权状态（Signed in / Sign In / Re-authorize / Sign Out）；桥
  `GET /mcp/oauth`、`POST /mcp/oauth/complete`（测试注入授权码）。
- 回退：没有 OAuth 元数据的服务器仍可用手填 Bearer。

**验收**：假 AS + 假 MCP 服务器：发现/注册/PKCE/换 token/refresh/401 重试全链路自动跑
（测试钩子注入 code，绕过系统浏览器）；token 只在 Keychain；交互式登录由用户目测一次。

## 三、浏览器 + Agent 融合能力

### 6. 检查器按请求记账 + `trafficLog` 明细（P1）

**现状依据**：MITM `handle` 返回单个 `MitmResult`，`url` 是第一条请求的 URL
（`crates/ext/proxy/src/mitm.rs` 的 `first_url`）；lib.rs 在连接结束时 `record` 一次
（`lib.rs:587-595`）。v0.8.98 长连接下，同一 CONNECT 的第二、三个请求在检查器与
`trafficLog` 里都看不见。

**增量**：`handle` 每处理完一个请求发一条 `request` 事件
`{host, kind:"mitm", method, url, status, bytesIn, bytesOut, ms, mocked}`；账本按 host
累加；连接结束不重复记；`ProxyEvent` 增 `method`/`status`；检查器显示方法与状态码；
`trafficLog` 工具返回同样的请求级明细并支持 host 过滤（用户与 Agent 同一份账本）。

**验收**：Rust 同一 CONNECT 两请求 → 两条事件（GET/200 等）、URL 各自正确、账本为和、
`connections == 1`；network E2E 事件带 method/status；`trafficLog` 输出含 `GET 200`；
既有 25 项不回归。

### 7. 检查器行内动作（P2）

**现状依据**：检查器只有复制/清空/排除主机（v0.8.98）；看到一条异常请求后，要让 Agent
分析或造 mock 得手动复制 URL 再开对话/编辑器。

**增量**：事件行右键加"Ask the Agent"（把 method/status/URL/耗时拼成一句提示发给当前
会话）、"Mock This URL"（打开 mock 编辑器并预填 `urlContains`，或直接加一条 200/空体
规则）、"Don't Inspect Host"（已有）。

**验收**：AX/工具链验证两个动作各自产生一条用户消息/一条 mock；三语文案。

## 四、浏览器替人干活的能力

### 8. 批量保存页面图片（P1）

**现状依据**：`getImages` 能列图片（尺寸/alt，`Definitions.swift:871`）；右键有单张
"Save Image"/"Save Image As…"（`BrowserWKWebView.swift:217`、`PageContextMenuModel.swift:131`）；
视频有批量 `downloadAllPageVideos`，**图片没有批量**。

**增量**：新工具 `downloadImages`：复用 `getImages` 的脚本 → 过滤（`minWidth`/`minHeight`
默认 200×200、只要 http(s)、去重、`maxItems` 默认 10 上限 30）→ 逐张走下载引擎（落
Downloads，文件名带来源 host，冲突加序号）→ **立刻返回清单**（长任务不阻塞回合）；
失败项标注。右键"Save All Images…"调同一规划逻辑（P2 入口）。

**验收**：fixture 页三张图（大/小/重复）→ 只排大图与去重条目；文件落盘尺寸正确；
超上限截断并说明；E2E 走本地 HTTP fixture + 工具链 + `/downloads` 断言。

### 9. 页面另存为 Markdown（P1）

**现状依据**：阅读器有正文抽取；双语翻译有 `exportMarkdown(webView:tabID:)`
（`TranslateBar.swift:89`），但没有"把当前页存成 .md"的工具/菜单。

**增量**：工具 `savePageAsMarkdown` + File 菜单项：标题 + URL + 正文（阅读器抽取，失败
回退 `getPageText`）+ 链接清单 → `Downloads/<title>.md`；保留段落/列表/代码块的基本
Markdown 结构（复用阅读器的块模型）；图片以原 URL 引用（不下载）。
**验收**：fixture 文章页 → .md 落盘、标题/段落/列表/链接齐全；无正文页回退正文文本；
文件名冲突加序号。

### 10. 批量读链接 `readURLs`（P2）

**现状依据**：`readURL` 单链接（`Definitions.swift:1549`，描述里让人"batch reading"但
只能自己循环）；批量读多篇要模型逐条调用，回合长、易超时。

**增量**：工具 `readURLs {urls:[string], maxChars?}`：并发 4、单条 15s 超时、总上限 10 条；
每条返回 title/正文摘要（截断）/失败原因；汇总为清单。失败按 `Error: ` 约定标注在条目里。
**验收**：fixture 三个链接（一个好、一个 404、一个超时）→ 结果三条、失败标注正确；
并发耗时 < 串行；工具链 E2E。

## 五、贯穿（可靠性与可发现性）

- 每项能力的单测/E2E 随实现一起交；CHANGELOG 走 `scripts/changelog.py`；
  What's New 0.8.99 条目（`tests/check-whatsnew.py` 发版闸门强制）；三语文案；
  新工具自动进 `<tools>` 索引（从 `toolDefs` 生成）。
- 发版闸门：190 全量、agent-eval 全过（含 E73）、perf-probe、Release clean 双架构零警告。

## 六、交付顺序

1. MCP 令牌入钥匙串（安全，先做，迁移有断言）。
2. MCP 注解 → 风险（纯逻辑先锁）→ 审批/E2E。
3. MCP 工具级开关。
4. 检查器按请求记账 + `trafficLog`。
5. 每下载限速。
6. 批量保存页面图片。
7. 页面另存为 Markdown。
8. MCP OAuth（旗舰，最后做，链路最长）。
9. MCP prompts/resources 面板、检查器行内动作、下载完成动作、`readURLs`（P2 小件）。

## 七、不做 / 候选

- wss 真透传；MCP 工具参数级规则；书签文件夹的批量整理（现有新建/移动/删除已够用）。
