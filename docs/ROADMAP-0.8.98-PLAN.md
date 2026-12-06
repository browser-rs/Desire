# v0.8.98 规划稿（修订 2，2026-12-07）—— 网络语义收真：真节流 · 不断连 · 续得住 · 看得见

> 主题：v0.8.97 把本地代理、HTTPS 检查与 Rust 下载引擎建了起来（已发版，`v0.8.97` /
> `244f6629`）。这版把"看起来能用"变成"语义正确"：节流按整条链路算，而不是每条连接
> 各领一份额度；HTTPS 检查不再把每个请求都变成一次新连接，也不再静默掐断 WebSocket；
> 暂停的下载跨重启真的能续；代理账本与 URL 日志从桥里走出来，变成一个能看的检查器。
>
> 依据均为 2026-12-06/07 代码实测（基线 `47bea7eb`；路径相对 `apps/macos/Desire/` 或仓库根）。

> **状态**：已发版（`eae07880` / 构建 638 / tag `v0.8.98` / 2026-12-06；云端 run
> [47688722322](https://github.com/browser-rs/Desire/actions/runs/47688722322) 四作业全绿）。
> 最终闸门：harness 5140/0、network 25/25、sidecar 37/37、tools 49/49、download-resume 8/8、
> agent-eval 186/186、190 全量 191/191、perf-probe 7/7（冷启动 242ms）、Release clean 零警告。

## 待用户审定

1. **范围**：1–4 全做，还是先做 1–3（检查器 P1 顺延）？建议全做——检查器是前三项
   唯一"能看见"的出口，工作量也最小。
2. **wss 的处理**：A) 不检查主机清单 + Upgrade 时明确报错（小，建议）；B) 真正透传
   Upgrade 后的双向流（需要把 rustls 连接拆成读写两侧做非阻塞 relay，风险与工作量都大，
   建议单列）。本稿按 A 写，B 列在"不做/候选"。
3. **是否并入一个产品向的件**（你点名）；本稿默认纯网络/下载收尾。
4. 版本号 **v0.8.98**（构建号 638）确认。

## 0. 现状依据（2026-12-07，`47bea7eb`）

- **节流是"每连接 × 每方向"各一份**：`handle_connection` 每次 `Limiter::new(&throttle)`
  （`crates/ext/proxy/src/lib.rs:522`），`relay` 的两个方向各建一个限速器
  （`lib.rs:899-930`）。一个页面开 6 条连接就是 12 个桶——"Slow 3G" 的实际总速率
  被并发放大。实测口径：单连接 40KB @50KB/s = 0.87s；两条并发各 40KB 仍是各自
  ~0.8s（合计 1.6s 内传完 80KB，等效 100KB/s）。
- **节流没有主机范围**：`Throttle` 只有 `bytes_per_second/latency_ms/jitter_ms`
  （`lib.rs:168-172`），全代理一刀切——想只调慢一个站点做不到。
- **MITM 每连接只处理一次请求**：转发强制 `Connection: close`
  （`crates/ext/proxy/src/mitm.rs:7`、`:360-361`）；`wss` 会被断开（同注释）。
  `MitmConfig.hosts` 只有"检查哪些"的包含清单，没有排除清单
  （`mitm.rs:132-141`，空 = 全部）——开启检查后，证书固定或 WebSocket 站点只能整站失败。
- **Rust 下载行不能跨重启续传**：新建行走引擎时 `portableResume = false`
  （`Features/Downloads/DownloadStore.swift:1175`），引擎每次启动先删分片
  （`crates/ext/download/src/lib.rs:247-249`），启动时的 `hydratePortableResume()`
  只认 `portableResume` 行（`DownloadStore.swift:955-975`）——暂停后退出应用，
  恢复只能从头下。
- **账本/URL 日志没有界面**：`LocalProxy` 维护 `ledger` / `recentURLs` / `mocked`
  （`Features/Settings/LocalProxy.swift:129-131`），但只在桥 `/proxy/local` 与设置页
  计数里；`resetCounters()` 存在（`:114`）却没有桥端点。代理事件本身带
  `host/kind/bytesIn/bytesOut/ms/blocked/url/mocked`（`lib.rs` 的 `record`），
  但 Swift 侧只留了 host 字节与 URL 两个派生值。

## 1. 共享令牌桶 + 按主机节流（P0）

**设计**

- `ProxyServer` 持有 `SharedLimiter`（`Arc<Mutex<Limiter>>`），所有连接、所有方向共用；
  `throttle` 更新（控制行 / 重启）时按新速率重建。等待计算在锁内完成、睡眠在锁外
  （拿锁 → 补币 → 够就扣、不够算出等待时长 → 放锁 → sleep → 重试），避免把其它连接
  堵在锁上。
- 语义按"整条链路的总吞吐"计：上下行字节都从同一个桶扣（真实弱网模型；也让
  "Slow 3G 下下载+上传同时进行"的总速率有上限）。
- `Throttle` 增 `hosts: Vec<String>`（空 = 全部）：`shared_for(host)` 命中才用共享桶，
  其余走无限制直通；匹配规则与 `Rules` 同口径（相等或子域后缀）。
- 桥 `/proxy/local` 与设置 › 网络的自定义档接受 `throttleHosts`；响应式栏预设保持
  "全部主机"。`LocalProxySettings` 新字段 Optional 解码（旧 JSON 不炸）。

**验收**

- 两条并发 40KB 流 @50KB/s：总时长 ≥1.5s（现状约 0.8s）；单连接用例仍 ≥0.5s。
- `throttleHosts=["example.com"]`：example.com 的 40KB ≥0.5s，另一主机 <0.5s。
- 既有 `network` 20/20 不回归；proxy 单测补"共享桶并发"与"按主机"两例。

## 2. MITM 长连接 + 不检查清单（P0/P1）

**设计**

- **keep-alive**：同一条 TLS 连接循环处理请求——读头、按 Content-Length / chunked
  读完请求体（`mitm.rs` 现有 body 转发逻辑抽成函数复用）、转发、按响应 framing
  （Content-Length / chunked / 读到 EOF）回传；不再强制 `Connection: close`。
  任一侧声明 close 或 EOF 才结束。HEAD/204/304 无响应体。
- 上游连接 v1 仍"每请求新建"（客户端侧的 CONNECT/TLS 握手已经省掉，这是主要收益）；
  上游连接复用列候选，不进本版。
- **`mitmExcludeHosts`**：`MitmConfig` 增 `excludeHosts`，`intercepts()` 先查排除
  （相等/子域）；CONNECT 阶段命中的 host 直接走隧道，不终止 TLS。设置页可编辑，
  桥 `POST /proxy/local` 接受 `mitmExcludeHosts`。
- **Upgrade**：检测到请求带 `Upgrade` 时不再假装成功——回 `502` + 纯文本说明
  （"WebSocket is not supported through HTTPS inspection; add the host to the
  exclusion list"），记日志与账本；检查器里能看见这条。
- 边界：TLS `close_notify` 收尾保持；客户端 pipelining 不处理（现实中没有）；
  请求体未到齐时阻塞等待（标准客户端会立刻发）。

**验收**

- 同一 CONNECT 上连续两个 GET（不同路径）都拿到响应，账本只有一条 CONNECT，
  上游只建一次 TLS。
- 排除清单里的 host：账本无 `url` 字段（未被检查），页面正常；证书固定的站点可正常用。
- Upgrade 请求得到 502 与明确文案，不挂起。
- MITM TLS 端到端 10/10 不回归；`network` 套件加"同连接两请求"与"排除主机"两例。

## 3. Rust 下载跨重启续传（P0）

**设计**

- **checkpoint**：暂停时写 `download-resume/<id>.json`
  （`{version:1, url, path, total, segments, updatedAt}`；path 就是现有的
  `temporaryDirectory/desire-download-<id>.tmp`，跨重启稳定）。完成/取消/删除时删。
- **引擎 `keepPartial: true`**：启动时不清 `<path>.partN`；探测后校验总大小与
  checkpoint 一致（不一致 = 资源变了 → 清分片从头下）；worker 从现有文件长度续传。
- **DownloadStore**：`hydratePortableResume()` 扩展为同时认 Rust checkpoint：
  恢复暂停行 + 记录 checkpoint 路径；`resume()` 对 Rust 行用 checkpoint 重新起
  `startRustDownload(keepPartial: true)`（同一个 path）；孤儿 checkpoint 清扫同
  `*.resume` 的口径。
- 取消/失败仍清分片与 checkpoint；URLSession 路径与 `resumeData` 逻辑不动。

**验收**

- 慢速 1MB 下载 → 暂停 → 优雅退出 → 重启 → 恢复：字节从断点继续（不回到 0），
  完成后 SHA-256 与源一致；checkpoint 在完成后被删。
- 资源在暂停期间变化（fixture 换内容/长度）：恢复时检测到总大小不一致，从头下并
  给出正确文件。
- 取消仍清分片；服务器忽略 Range 时单段回退不变。
- 新增跨重启用例（需要重启实例，放专用脚本 `tests/download-resume-e2e.py` 或
  execution-e2e 块）。

## 4. 网络检查器（P1）

**设计**

- `LocalProxy` 改为 `ObservableObject`：`@Published` 计数与"最近事件"（上限 200 条，
  字段 host/kind/bytesIn/bytesOut/ms/blocked/url/mocked）；原有 API 与桥字段不变，
  `GET /proxy/local` 增 `events`（最近 50 条，测试用）。
- 检查器（sheet）：时间倒序列表、按 host 过滤、只看阻断/只看 mock 开关、清空、
  "复制 JSON"（不弹保存面板，避免额外权限与测试依赖）。每行可"不检查此主机"
  （写 `mitmExcludeHosts`，与件 2 联动）。
- 入口：响应式栏网络菜单 + 设置 › 网络；桥 `POST /proxy/local/reset` 接上现成的
  `resetCounters()`。
- 数据仍只在内存，不新增持久化；隐私上只在用户打开检查器时可见。

**验收**

- 桥 reset 后计数归零；`GET /proxy/local` 的 `events` 含 host/kind/bytes/blocked。
- 检查器 AX 可见（列表、过滤、清空、复制）；"不检查此主机"写进设置并重启代理。
- 三语文案；不引入后台轮询（事件驱动）。

## 5. 交付顺序与独立验证

1. **共享桶 + 按主机**（纯 Rust + 桥字段）：proxy 单测 → network 套件 → 提交。
2. **下载跨重启续传**（Rust + DownloadStore）：Rust 单测 → 新 E2E → 提交。
3. **MITM 长连接 + 排除清单**（风险最高）：TLS 端到端 + 同连接两请求 + 排除主机
   → network → 提交。
4. **检查器**（UI）：桥 reset/events → AX 走查 → 提交。
每件独立提交、只提交不推送；全部完成后再跑发版闸门。

## 6. 不做 / 不在本版

- wss 双向透传（除非选 B）；上游连接复用；SOCKS5 上游链路上的 MITM；代理认证；
  按 URL 的节流规则；下载单独限速开关（统一由代理承担）；用 Rust 重写 HLS/媒体批处理。

## 7. 风险与回退

- **共享桶改变时序**：既有节流用例的阈值按"单连接"写，需保留一条单连接基线用例；
  若并发用例在 CI 上抖动，阈值留 20% 余量（1.5s → 1.2s 仍能区分现状 0.8s）。
- **keep-alive 的 framing 错误**是最可能的新 bug 面：请求体/响应体的四种 framing
  （定长、chunked、无体、读到 EOF）各写一条单测；出问题可临时回到"每请求 close"
  （保留配置开关不对外）。
- **checkpoint 兼容**：带 `version`，未知字段忽略；总大小不一致即从头下（宁可重下，
  不拼错文件）。
- **检查器观察成本**：事件上限 200、只在打开时渲染；`LocalProxy` 的发布节流沿用
  下载行的 150ms 口径（避免每条事件都触发全 app 重绘）。

## 8. 发版闸门

- 190 全量、agent-eval 全过、perf-probe、Release clean 双架构零警告、CHANGELOG
  按条目提交、ROADMAP 索引、新 UI 三语与 VoiceOver 标签、用户目测清单
  （共享节流的实际体感、检查器、跨重启续传、排除清单）。

## 9. 需要你点头

- 范围 1–4 还是 1–3。
- wss 选 A（不检查清单 + 明确报错）还是 B（真透传）。
- 是否加产品向的件；版本号 v0.8.98 是否确认。
