# v0.8.97 规划稿（2026-12-06）—— 端上 Rust 扩展 · 让 Agent 会用网络

> 主题：`feat/rust-ext` 已合并进 main（`0436c275`，17 个提交）——一个随包的
> `desire-tools` 宿主，加上取页、文档、命令监督、本地代理与 HTTPS 检查五组扩展。
> 这版先把它发出去，再把两处"建好了但没人用得上"的断点接上：
> **网络层只有桥、Agent 没有工具**；**下载既不受本地代理节流、也没有分段与校验**。
> 最后收一个安全口子：MCP stdio 服务器目前继承应用的全部环境变量。
>
> 依据均为 2026-12-06 代码实测（`0436c275`；路径相对 `apps/macos/Desire/`）。

> **状态**：已发版（`244f6629` / 构建 637 / tag `v0.8.97` / 2026-12-06；云端 run
> [47626922132](https://github.com/browser-rs/Desire/actions/runs/47626922132) 四作业全绿）。
> 首次 run 47623096204 红在 CI runner 无 `/usr/bin/sandbox-exec`，测试修复后重跑成功。

## 待用户审定

1. **下载引擎范围**：A) 只补"URLSession 下载走本地代理 + SHA-256 校验"（小）；
   B) 再加 Rust 多段并发下载器（Range 分段、进度、取消/续传、校验和，服务器不支持
   Range 时单段回退）。**建议 B**——`ParallelTuning` 已经把"单连接 vs 并发"的
   实测口径做好了，直接复用。
2. **Agent 网络工具**是否进本版（**建议进**：3a/3b 的价值主要在这里，否则只有桥
   和设置页能用）。
3. **MCP 环境收敛的默认值**：建议**存量服务器保持"继承全部"、新建默认最小**，
   避免升级即破坏现有服务器。
4. 版本号 **v0.8.97**（构建号 637）。

---

## 0. 本版基线：端上 Rust 扩展（已落地，随本版发布）

- 17 个提交、约 10.7k 行：扩展宿主（协议/注册表/看门狗/流式事件/服务模式）、
  `fetch`（静态取页 + 正文抽取）、`document`（xlsx/xlsb/xls/ods/docx/pptx）、
  `run`（进程组监督器 + 可选 Seatbelt）、`proxy`（节流/主机规则/账本/上游串联，
  3a）、HTTPS 检查（本地 CA + TLS 终止 + mock/头改写/URL 日志，3b）。
- 验收：proxy 10/10（含 TLS 端到端）、network 15/15、sidecar 36/36、tools 42/42、
  harness 5128/0、Release clean 零警告；设置 › 网络的 CA 创建/删除与 mock 编辑器
  已经 AX 实测。
- 发布前仍需：190 全量、agent-eval 全过、perf-probe、CI 双架构 Rust 门禁；
  ROADMAP 索引补 v0.8.97 行。

## 1. 下载引擎（P0 · 本版主力）

**现状依据**

- 常规下载是"一 id 一个 `URLSessionDownloadTask`"（`Features/Downloads/DownloadStore.swift:45`），
  进度走 delegate（`:49-50`），暂停/跨重启续传靠 `resumeData`（`:33-47`）——
  单连接、无分段。
- Downloads 目录里没有 Range 分段与校验和的实现（全目录 grep `checksum` /
  `SHA256` / `bytes=0-` 无命中）；批量媒体有并发分片与 `ParallelTuning`
  （`Features/Downloads/ParallelTuning.swift`），但常规下载没接。
- **URLSession 下载只套用户代理**：`ProxyEnvironment.apply(to:)` 只读
  `ProxyEnvironment.current`（`Features/Settings/ProxyEnvironment.swift:31-35`），
  本地代理（3a）不参与——只开"网络条件"时，`WKDownload` 行经 WebKit 已节流，
  但 URLSession 行（媒体导出、跨重启续传）绕过节流/规则/账本。

**增量**

- **先补代理口径**：`ProxyEnvironment.apply(to:)` 与 `ProxyWebStores` 同口径——
  本地代理运行且启用时优先它，否则用户代理。这样 3a 的节流/规则/账本对
  URLSession 下载立即生效（一条改动，先落地、可独立验证）。
- **Rust `download` 服务**：Range 分段（默认 4，按 `ParallelTuning` 的证据调整）、
  `Content-Length`/`Content-Range` 校验、进度事件（`EventSink`）、取消/暂停经
  `Context.control`、完成后 SHA-256；服务器忽略 Range 或返回 200 时退回单段。
- **DownloadStore 集成**：新行优先走 sidecar 服务，保留现有 pause/resume 语义与
  失败回退；sidecar 不可用或参数不支持时回退 URLSession（老路径不删）。
- 校验和展示在下载行（详情/复制），不改变现有文件落盘与过滤规则。

**验收**

- 本地 fixture（支持 Range、可限速、可断点）：4 段并发完成、SHA-256 与源文件一致、
  取消后 resume 续传、服务器忽略 Range 时单段回退；经本地代理时 40KB @50KB/s
  ≥0.5s（复用 network 套件口径）。
- 既有下载路径回归：execution-e2e 的下载块、`/downloads` 桥字段不变；
  Release clean 零警告。

## 2. 网络能力对 Agent 开放（P0）

**现状依据**

- 3a/3b 的能力只在桥（`GET|POST /proxy/local`、`GET|POST /proxy/mitm/ca`）与
  设置页；`BrowserToolProvider+Definitions.swift` 的 `toolDefs` 里没有任何
  proxy / mock / 网络条件工具（grep `proxy` / `mockResponse` / `networkCondition`
  零命中）。Agent 自己造不出弱网与假响应。

**增量**（工具名暂定，落地时按现有命名习惯收敛）

- `networkConditions`（写）：`enabled` / `preset` / `bytesPerSecond` / `latencyMs` /
  `blockHosts` / `allowHosts` → `LocalProxy.update`，返回生效状态。
- `mockResponse`（写）：`urlContains` / `status` / `contentType` / `body`，
  `action: add|clear|list`；开启前要求 HTTPS 检查与已信任 CA，不满足时按
  `Error: ` 约定返回明确原因（不静默降级）。
- `trafficLog`（只读）：最近 URL（50 条）、按 host 账本、requests/blocked/mocked。
- 审批：写工具走现有 gate（非白名单即逐次问）；`trafficLog` 标 `.readonly`。
- 提示词：工具索引从 `toolDefs` 生成，不手写清单；新增工具自动进 `<tools>`。

**验收**

- `tests/agent-eval.py` 新增 E72–E75（假端点 + 桥 fixture）：工具契约、弱网状态
  回读、mock 命中与 `Error: ` 前置、trafficLog 字段；execution-e2e 增一个弱网块
  （可选，按块清单）。
- 纯逻辑（参数校验/合并规则）抽 Foundation-only 进 harness；三语文案补齐。

## 3. MCP stdio 环境变量收敛（P1 · 安全）

**现状依据**

- `MCPStdioConnection.init` 从 `ProcessInfo.processInfo.environment` 起手
  （`Features/MCP/MCPStdioConnection.swift:54`），再用 `server.env` 覆盖
  （`:55-56`）——每个 MCP 服务器都能读到应用的全部环境变量（可能含 API Key、
  令牌、代理口令）。

**增量**

- 环境构造收口成纯函数：最小集合（`PATH` / `HOME` / `TMPDIR` / `USER` / `SHELL` /
  `LANG` / `LC_*` / `TERM`）+ `server.env` 覆盖。
- `MCPServer` 增 `inheritEnvironment: Bool?`：`nil`/`true` = 现状（存量不破坏），
  新建默认 `false`；设置页每个服务器一个开关 + 说明。
- 文档：MCP 配置说明里写清默认值与如何显式传变量。

**验收**

- harness：环境构造器（最小集合、覆盖优先、不泄漏父进程变量）。
- E2E：假 MCP 服务器打印环境键集合——最小策略下植入的测试密钥不可见；
  打开继承后可见。现有 MCP 用例不变。

## 4. 口径与文档修正（P2）

- **AGENTS 的"响应式遗留 pixelRatio 模拟"已过时**：0.6.6 就实现了
  （`Features/ResponsiveDesign/ResponsiveModeApplier.swift:31-33` 调
  `PixelRatioOverride.apply`）——从"已知半成品"清单删掉，别再当缺口排期。
- `docs/RUST-TOOLS-DESIGN.md` §3 批 3 表：3b 标完成，下载引擎移入 v0.8.97。
- `docs/ROADMAP.md`：发版时补 v0.8.97 行与索引。

## 5. 不做 / 不在本版

- wss 双向流与 keep-alive 多请求的 MITM（3b v1 限制，单列再说）；SSE 已按到达
  节奏流式转发。
- passkey（等 Apple entitlement）、无头档、向量记忆。
- 用 Rust 重写既有 HLS/ffmpeg 与媒体批处理链路（只加通用下载引擎，不替换）。

## 6. 发版闸门

- 190 全量、agent-eval 全过（新增工具面必须进评估集）、perf-probe（启动/流式
  口径不变）、Release clean 双架构零警告、CHANGELOG 按条目提交、ROADMAP 索引、
  用户目测清单（设置 › 网络的信任流程、下载面板校验和、网络菜单）。

## 7. 需要你点头

- 下载引擎选 A 还是 B（§待用户审定 1）。
- Agent 网络工具进不进本版。
- MCP 默认值是否按"存量继承、新建最小"。
- 版本号 v0.8.97 是否确认。
