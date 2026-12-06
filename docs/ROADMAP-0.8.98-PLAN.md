# v0.8.98 规划稿（2026-12-06）—— 网络语义收真：真节流 · 不断连 · 续得住 · 看得见

> 主题：v0.8.97 把本地代理、HTTPS 检查与 Rust 下载引擎建了起来（已发版）。这版把
> "看起来能用"变成"语义正确"：节流按整条链路算，而不是每条连接各领一份额度；
> HTTPS 检查不再把每个请求都变成一次新连接，也不再静默掐断 WebSocket；暂停的下载
> 跨重启真的能续；代理账本与 URL 日志从桥里走出来，变成一个能看的检查器。
>
> 依据均为 2026-12-06 代码实测（`a1f686d0`；路径相对 `apps/macos/Desire/` 或仓库根）。

## 待用户审定

1. **范围**：1–4 全做，还是先做 1–3（检查器 P1 顺延）？
2. **wss 的处理**：A) 不检查主机清单 + Upgrade 时明确报错（小，建议）；
   B) 真正透传 Upgrade 后的双向流（大，单列）。本稿按 A 写。
3. **是否并入一个产品向的件**（你点名）；本稿默认纯网络/下载收尾。
4. 版本号 **v0.8.98**（构建号 638）确认。

---

## 0. 现状依据（2026-12-06，`a1f686d0`）

- **节流是"每连接 × 每方向"各一份**：`handle_connection` 每次 `Limiter::new(&throttle)`
  （`crates/ext/proxy/src/lib.rs:522`），`relay` 的两个方向各建一个限速器
  （`lib.rs:899-930`）。一个页面开 6 条连接就是 12 个桶——"Slow 3G" 的实际总速率
  被并发放大，配置值名不副实。
- **MITM 每连接只处理一次请求**：转发强制 `Connection: close`
  （`crates/ext/proxy/src/mitm.rs:7`、`:360-361`）；`wss` 会被断开（同注释）。
  `MitmConfig.hosts` 只有"检查哪些"的包含清单，没有排除清单
  （`mitm.rs:132-141`，空 = 全部）——开启检查后，证书固定或 WebSocket 站点只能整站失败。
- **Rust 下载行不能跨重启续传**：新建行走引擎时 `portableResume = false`
  （`Features/Downloads/DownloadStore.swift:1175`），引擎每次启动先删分片
  （`crates/ext/download/src/lib.rs:247-249`）——暂停后退出应用，恢复只能从头下。
- **账本/URL 日志没有界面**：`LocalProxy` 维护 `ledger` / `recentURLs` / `mocked`
  （`Features/Settings/LocalProxy.swift:129-131`），但只在桥 `/proxy/local` 与设置页
  计数里；`resetCounters()` 存在（`:114`）却没有桥端点，也没有可浏览的列表。

## 1. 共享令牌桶 + 按主机节流（P0）

**增量**

- `ProxyServer` 持一个共享桶（读写合计；`throttle` 更新时按新速率重建），所有连接、
  所有方向共用；`relay` 与 MITM 转发都从它取额度。
- `throttle.hosts`（空 = 全部）：只对匹配的主机限速，其余直通——调试单个站点不用把
  整机流量拖慢；主机匹配与 `Rules` 同口径（含子域）。
- 桥 `/proxy/local` 与设置 › 网络的自定义档接受 `throttleHosts`；响应式栏预设保持
  "全部主机"。

**验收**

- 两条并发 40KB 流 @50KB/s：总时长 ≥1.5s（现状各约 0.8s，合计被放大 2 倍）；
  单连接用例仍 ≥0.5s。
- `throttleHosts=["example.com"]` 时，另一主机的 40KB 请求 <0.5s。
- 既有 `network` 20/20 不回归；proxy 单测补"共享桶"与"按主机"两例。

## 2. MITM 长连接 + 不检查清单（P0/P1）

**增量**

- **keep-alive**：同一条 TLS 连接循环处理请求（按 Content-Length / chunked 读完
  请求体），不再强制 `Connection: close`；连接由客户端或上游的 close 决定。
- **`mitmExcludeHosts`**：设置页可编辑、桥可读写；匹配的 host 在 CONNECT 阶段直接
  隧道，不终止 TLS（证书固定、WebSocket 站点用）。
- **Upgrade**：检测到 `Upgrade` 请求时不再假装成功——回明确的 502 与日志，并在
  文档/UI 提示"把该主机加入不检查清单"（wss 真透传单列，不在本版）。

**验收**

- 同一 CONNECT 上连续两个 GET（不同路径）都拿到响应，账本只有一条 CONNECT；
  上游只建一次 TLS。
- 排除清单里的 host：账本无 `url` 字段（未被检查），页面正常。
- Upgrade 请求得到明确错误而不是挂起/静默断开。
- MITM TLS 端到端 10/10 不回归。

## 3. Rust 下载跨重启续传（P0）

**增量**

- 暂停时把 checkpoint 落盘（`download-resume/<id>.json`：url / 目标路径 / 总分片
  路径 / 已完成字节）；启动时恢复暂停行（与 URLSession 的 `portableResume` 同层）。
- 引擎加 `keepPartial`：保留现有 `<path>.partN`，从文件长度继续 Range；完成仍按序
  拼接 + SHA-256（校验和覆盖整个文件）。
- 取消/失败仍清分片；URLSession 路径与既有 `resumeData` 逻辑不动。

**验收**

- 慢速 1MB 下载 → 暂停 → 优雅退出 → 重启 → 恢复：字节从断点继续（不回到 0），
  完成后 SHA-256 与源一致。
- 取消仍清分片；服务器忽略 Range 时单段回退不变。
- 新增跨重启用例（需要重启实例，放 `tests/` 的专用脚本或 execution-e2e 块）。

## 4. 网络检查器（P1）

**增量**

- 一个可打开的检查器（sheet/独立窗口）：时间倒序的 URL、按主机字节、requests /
  blocked / mocked、mock 命中；按 host 过滤、清空、导出 JSON。
- 桥 `POST /proxy/local/reset`（接上现成的 `resetCounters()`）；数据仍只在内存，
  不新增持久化。
- 入口：响应式栏网络菜单 + 设置 › 网络。

**验收**

- 桥 reset 后计数归零；检查器里能看到刚才的 URL/主机；清空/导出可用；三语文案。
- 不引入新的后台轮询（数据由既有 `request` 事件驱动）。

## 5. 不做 / 不在本版

- wss 双向透传（除非选 B）；SOCKS5 上游链路上的 MITM；代理认证；按 URL 的节流规则。
- 下载限速单独做开关（统一由代理承担）；用 Rust 重写 HLS/媒体批处理。

## 6. 发版闸门

- 190 全量、agent-eval 全过、perf-probe、Release clean 双架构零警告、CHANGELOG
  按条目提交、ROADMAP 索引、新 UI 三语与 VoiceOver 标签、用户目测清单
  （共享节流的实际体感、检查器、跨重启续传）。

## 7. 需要你点头

- 范围 1–4 还是 1–3。
- wss 选 A（不检查清单 + 明确报错）还是 B（真透传）。
- 是否加产品向的件；版本号 v0.8.98 是否确认。
