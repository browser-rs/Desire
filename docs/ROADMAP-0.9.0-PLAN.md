# v0.9.0 规划稿（2026-12-07）—— 委托闭环：信得过 · 盯得住 · 还得清

> 按 `docs/ROADMAP.md`「版本主题框架」：**每一版围绕四个主题展开，各 1–3 项**，
> 另加贯穿项。本稿 **12 项**：① 3 项、② 2 项、③ 3 项、④ 2 项，贯穿 2 项 + 惯例 1 项。
> 版本号规则（ROADMAP.md:2601）：0.8 段吃满（…0.8.99、0.8.100）才进位 0.9.0——
> 这是第一个 0.9.x。0.8.97–100 把网络栈与 MCP 建了起来；这版把"页面 ↔ Agent"的
> **委托链**做成闭环：DPP 三期收口（MCP 联动、阈值事件、适配器保鲜、规范托管）、
> MCP 反向能力的信任面补齐（sampling 逐次审批、roots 目录）、断点从改头到改体；
> passkey 提交 Apple 授权申请；审计 P2 与发版日墙钟两笔旧账清掉。
>
> 依据均为 2026-12-07 代码实测（基线 `b0021bf0`，v0.8.100 已实现待发版；路径相对仓库根）。
> **核实先于规划**：本轮剔除四个已交付候选——语义历史检索（已实装，
> `HistoryContentIndex.swift:109` + `HistoryContentStore.swift:58`）、向量记忆
> （`MemoryRetrieval.rankWithVectors` + `BGEEmbedder.swift`，BGE int8 22MB 已随包）、
> pageExtract 截断契约（`BrowserToolProvider+DOMTools.swift:1844` 已带
> `items/truncated`，`WhiteboardExtract.swift:26` 认 `moreAvailable`）、审批卡"看现场"
> （`ToolApprovalBar.swift:28`，v0.8.23 已建——`USAGE-MODES-DESIGN.md:244` 未落地清单该项过期）。
> DevTools 自绘面板与纯文字缩放维持**不做**（`DEVTOOLS2-DECISION.md:48-52`、
> `TEXT-ZOOM-SPIKE.md:9-19`）。

## 一、浏览器基础能力

### 1. Passkey：提交授权申请，entitlement 到手即按配方重建（P1 · 外部闸门）

**现状依据**：`PASSKEYS.md:3`——"当前状态：暂不支持（代码已移除，等待 Apple 授权后
按本文档重建）"。阻断点是 Apple 按团队的 entitlement
`com.apple.developer.web-browser.public-key-credential`：没有它，macOS 直接压掉
WebAuthn 授权面板（1004 `notInteractive`，`PASSKEYS.md:24-43`）。重建材料齐备：
参考实现在 `PASSKEYS.md:84-165`，设置页文案 `:155-166`，授权后验证清单 `:174-181`；
申请表单文本在 `PASSKEYS-APPLE-REQUEST.md:21-40`。

**增量**

- 用户向 Apple 提交授权申请（developer.apple.com 表单，文本已备好，需要用户自己的
  开发者账号操作——**这一步只能用户做**，本项其余部分不等它）。
- 授权到手当版落地：按配方重建 `PasskeySupport` + entitlement 开关 + 设置页区 +
  AI 提示注记，跑 `PASSKEYS.md:174-181` 验证清单（注册/登录/notInteractive 消失）。
- 授权未到手期间：本项收缩为"申请已提交 + 文档随实况刷新"，**不占排期**、不阻塞
  其它项；授权到了插队落地（代码量小，配方现成）。

**验收**：授权后真实测试站 passkey 注册 + 登录成功，验证清单逐项过；harness 与
190 不回归。未授权：提交凭证 + ROADMAP 记"外部闸门等待中"。

**风险与回退**：Apple 审批周期不可控（数周量级）——版本不等它；entitlement 打开
构建失败即回退该开关（其余项无关）。

### 2. 断点 v2：请求/响应体改写（P1）

**现状依据**：`BreakpointDecision` 只有 `ModifyHeaders`
（`crates/ext/proxy/src/mitm.rs:347-356`，消费点 `:545-546`）——0.8.100 的 v1 限定，
体改写明确顺延。体捕获基建已在（32KB tee，`mitm.rs` BodyCapture）；block/mock
路径已实现"先消费请求体再决定"（keep-alive 帧不被破坏）。

**增量**

- `BreakpointDecision` 增 `ModifyBody { phase: request|response, body: String }`
  （只接受文本体；二进制体拒绝改写并按原样放行，面板提示）。
- 请求侧：断点挂起点消费完请求体后替换重发，**重算 Content-Length**；
  响应侧：在首字节转发前改写（维持既有 keep-alive framing 口径）。
- 检查器断点卡加"改写体"编辑框（预填捕获体，32KB 上限沿用体捕获口径）；
  `networkBreakpoints` 工具 resolve 增 `body` 参数；桥
  `POST /proxy/breakpoints/resolve` 同步。

**验收**：Rust 单测扩 3 项（改请求体后 Content-Length 正确且连接可续用 / 改响应体
生效 / 二进制体拒绝）；network E2E 断点块扩 3 项；既有 proxy 19/19、network 37/37
不回归。

**风险与回退**：改写破坏 keep-alive 帧是主要坑——Content-Length 必须重算，单测锁死；
出问题把体编辑框藏掉即回 v1（header-only），协议面不动。

### 3. 多档案 v2：删除档案时清远端（P2）

**现状依据**：`SYNC-MULTI-PROFILE-DESIGN.md:43-46` 明列 v2——v1 落地后"档案删除
不清理远端数据，给设置页一条手动清理入口进 v2"；代码侧无该入口
（`Features/Sync/` 无清理面；`domain@<profileID>` 后缀方案与
`SyncModels.swift:77-87` 的 `profileScopedDomains` 已就位）。

**增量**

- 设置页（同步/档案区）加"删除档案并清理远端数据"动作：按 `profileScopedDomains`
  逐域删除 `domain@<profileID>` 键并写墓碑；**先干跑预览**（列出将删的键数）再确认。
- 桥端点 `POST /sync/profiles/<id>/purge-remote`（E2E 用）；
  确认对话走既有删除授权 UI 口径（主密码/二次确认）。

**验收**：harness 纯逻辑（清理键集计算，Foundation-only）；双端夹具 E2E
（建档→同步→删档清远端→远端无残留→**其它档案数据不动**）；三语文案。

**风险与回退**：误删别的档案——只按 `<profileID>` 后缀精确匹配 + 干跑预览 +
影响面显示；墓碑走既有同步冲突路径，无新协议。

## 二、Agent 基础能力

### 4. MCP sampling 逐次审批（P1）

**现状依据**：sampling 只有每服务器开关
（`MCPStore.swift:491-496`，`setAllowSampling` 还把 `samplingRequireApproval` 置回
false）；开关打开后 `sampling/createMessage` **直打活动模型**
（`MCPStore.swift:297-320`：MemoryExtractor 生成、截断、回传），无逐次审批——
服务器可静默烧用户配额，事后只补一条 token 备注。字段
`samplingRequireApproval` 存在但没有任何生效路径。

**增量**

- `samplingRequireApproval = true` 时走 `MCPConsentCenter` 弹审批卡：服务器名 /
  提示词摘要 / maxTokens / 将使用的模型 + **允许 / 拒绝 / 本服务器总是允许**
  （写回 per-server，后续不再弹）。
- 桥 `GET /mcp/sampling`（列挂起项）+ `POST /mcp/sampling/resolve`（与
  elicitation 同构）；**30 秒无人应答默认拒绝**（借模型与断点相反——默认拒）。
- agent-eval 增用例：拒绝 → 服务器收到错误码；总是允许 → 后续不再弹。

**验收**：mcp-reverse E2E 扩 4 项；超时拒绝路径抽 Foundation-only 进 harness；
三语文案。

**风险与回退**：审批卡把回合挂住——复用 elicitation 的 sheet 基建与超时兜底，
不新建交互面；审批挂起不占 agent 输入框（isProcessing 语义不变）。

### 5. MCP roots 目录暴露（P2）

**现状依据**：`roots/list` 只回 Agent workspace 一个 URI、整开关默认关
（`MCPStore.swift:352-358`）；0.8.100 明确"v1 只给工作目录"。

**增量**

- `MCPServer` 增 `rootDirectories: [String]`（默认空）：设置页 `NSOpenPanel`
  添加（可多选、持久化、可逐条移除）；`roots/list` 返回工作目录 + 清单
  （各自带 name）；开关语义不变（关 = 空数组）。
- 桥 `GET/POST /mcp/roots` 扩展 per-server 清单读写（E2E 用）。

**验收**：mcp-reverse E2E 扩 2 项（清单返回与按名展示 / 关开关仍空）；
启动时校验目录存在才列出（失效目录静默剔除）。

**风险与回退**：目录暴露面扩大——默认空 + 显式添加 + 面板展示每服务器已授权目录；
一键移除即收回。

## 三、浏览器 + Agent 融合能力

### 6. DPP MCP 联动：`run:{"mcp":"server.tool"}`（P0 · 旗舰 A）

**现状依据**：`DPP-IMPLEMENTATION-STATUS.md:36` 三期列明 MCP 联动未做；代码侧
**只有风险地板**——steps 含 `mcp` 的动作永不自动放行
（`Agent/PageProtocol/DesireProtocol.swift:279`、`:313`），没有执行器。

**增量**

- 动作步增 `mcp` 目标解析：`server.tool` 名 + args 透传（args 走服务器侧
  argumentGuards 与注解风险分级，全部复用）。
- 执行走既有 `MCPClient.callTool`；**审批卡标注来源**："来自页面协议 `<host>`"，
  无"总是允许"捷径（与既有 mcp 风险地板一致）；桥可 resolve 供 E2E。
- 结果回填动作上下文（后续步以 pageContext 同款方式引用）；工具不可用 / 服务器关
  → 动作失败并回提示站点，不静默。
- 协议文档：`DPP-PROTOCOL.md` 增该步语义（v1.2，随件 9 一并发布）。

**验收**：DPP E2E 扩 4–5 项（夹具页声明 `run:mcp` → 审批 → 调假 MCP 服务器 →
结果断言 / 拒绝路径 / 服务器关回提示）；风险分级既有单测不回归。

**风险与回退**：把页面当 MCP 触发器是新的信任面——执行前必过审批卡、永不静默；
出问题禁用 `mcp` 步解析（回到"未知动作"口径），不影响其它步。

### 7. DPP 盯梢阈值事件（P1 · 旗舰 B）

**现状依据**：`DPP-IMPLEMENTATION-STATUS.md:32` 列明 monitor 画像阈值事件未做——
`UserScripts/desire-protocol.js` 只有价格抽取上下文（`:294-298`），无阈值逻辑；
PageWatch 已有用户自建数值盯梢与跨线告警（190 套件 MUSCLE14 验证过），但其源是
"URL + CSS selector"手配，**接不上 DPP 适配器声明字段**。

**增量**

- **接缝先核**：PageWatch 的存储、ValuePoint 序列、去抖（PageWatchNoise）全部复用，
  不建平行数值管线。
- `PageWatch` 增可选 `dppField` 源：站点有适配器时建盯梢直接引用声明字段
  （如 `product.price`），免手写 selector；扫描回路发现的值变化喂进 ValuePoint。
- DPP monitor 画像增阈值声明（`alertWhen`：字段 + 比较 + 阈值）——适配器声明的
  阈值默认开但**面板有逐画像开关**；跨线走既有通知中心。

**验收**：E2E 夹具（适配器声明 price + 阈值 100 → 改价跨线 → 通知落盘断言 + 关开关
不再告）；PageWatch 既有 MUSCLE14 不回归；harness 纯逻辑（阈值判定/去抖进
Foundation-only 文件）。

**风险与回退**：误报骚扰——沿用 PageWatchNoise 去抖；DPP 声明阈值与用户手配盯梢
冲突时用户配置优先。

### 8. DPP 适配器保鲜（P2）

**现状依据**：`DPP-DESIGN-REVIEW-2026-10-11.md:106-114` 列 #8 未做——全仓
**零 `lastVerified`**（grep 无命中）；适配器供应链硬化 #1–#3 已落地（静态风险地板 /
https-only + 来源 URL / 按 host 键审批），缺"这适配器还新鲜吗"的机制。

**增量**

- `DPPAdapter` 增 `lastVerifiedAt` + 成败计数；桥 `POST /dpp/adapters/verify <id>`：
  跑一次声明校验（well-known 可达 + 字段抽取出样）更新时间戳。
- **失败率自动停用**：连续 5 次验证失败自动停用（面板标"已停用：验证失败 N 次"，
  可一键重启，只停用不删除）。
- 适配器面板列保鲜时间（>30 天标黄提示重新验证）。

**验收**：桥端点 E2E 2 项（verify 成功更新时间戳 / 连败自动停用）；停用判定抽
Foundation-only 进 harness。

**风险与回退**：误伤慢更新站点——阈值宽松（连续 5 次）+ 手动重启；停用只影响
适配器参与解析，不动数据。

## 四、浏览器替人干活的能力

### 9. DPP 规范收口：测试账号声明 + 公开托管（P2）

**现状依据**：`DPP-IMPLEMENTATION-STATUS.md:35`（well-known 登录态指引已解析
`DesireProtocol.swift:420`，但**测试账号声明不在 schema**）与 `:39`（规范与 Schema
公开托管"已就绪，待部署"——产品页未挂）。chat-profile 真机 E2E 仍 ⬜（`:27`）。

**增量**

- `dpp-schema.json` 增 `testAccounts` 字段（name / 用途 / 有效期，**非凭据**）；
  `DesireProtocol` 校验并透传给登录指引 UI。
- `website/` 部署规范页 + schema 原文件（走既有 CI 产站流程，先本地构建核）；
  `DPP-PROTOCOL.md` 版本进位 v1.2 + 变更记录（与件 6 的 `run:mcp` 语义一并发布）。
- chat-profile 真机 E2E：先补夹具近似 E2E（可自动化），真机观察留目测清单。

**验收**：website 构建含 /dpp 页且 schema 校验通过；夹具 well-known 带测试账号 →
指引面板显示；DPP E2E 不回归。

**风险与回退**：托管页发布措辞——发布前用户过目；schema 扩展向后兼容
（未知字段既有校验口径不拒）。

### 10. 使用模式 UI 补全（P2）

**现状依据**：`USAGE-MODES-DESIGN.md:244-246` 未落地清单中，cookies 快照与登录态
设置项已建（`AutomationServer` cookies/seed、`USAGE-MODES.md:34-42`）、"看现场"已建
（`ToolApprovalBar.swift:28`）；**仍缺**：工具栏模式徽标（`Toolbar.swift` 无
usageMode 面）、拖文件到标签栏（`TabBar.swift` 只有标签 `onDragStarted`，无
fileURL drop）、首次切换引导、通知分级按模式联动。

**增量**

- 工具栏地址区左端**模式徽标**（只在非默认模式显示，点击弹出当前模式说明 +
  切换菜单）。
- `TabBar` 接文件拖放 → 走既有本地文件打开管线开预览。
- 首次切到专注模式的引导卡（一次性，UserDefaults 记忆）。
- 通知中心按模式过滤分级（专注模式只留审批 / 盯梢类）。

**验收**：定向 E2E 各 1 项（徽标随模式变化 / 拖文件开本地页 / 引导只出现一次）；
界面清单随版附用户目测。

**风险与回退**：徽标占工具栏空间——非默认模式才显示；拖放只认文件 URL，不抢
标签拖拽手势（drop 目标限定标签栏空白区）。

## 五、贯穿（可靠性与可发现性）

### 11. 审计 P2 卫生批（P2）

**现状依据**：`FEATURE-AUDIT-2026-09-29.md:255-274` 遗留 P2 清单（9-29 记录，
**落地前逐项复核**，可能有已修项）：DevTools 四死文件（~833 行 Preview-only）、
容器删除后磁盘 dataStore 残留（`ContainerStore.swift:56` 只清内存字典）、
TabGroupPanel 死色控件、SyncQRLoginSheet status=2 静默续跑、Agent 图像 80ms flush
重解码、UpdateChecker seenTag 产品决策、R4 尾巴（桥索引缺 5 SSE 事件 /
ARCHITECTURE.md 漂移 / MSExInstaller 无解包超时）。

**增量**：逐项复核 → 修 / 删 / 记录决策，每项独立提交；UpdateChecker seenTag
由用户拍板（保留 or 弃）。

**验收**：harness 与约定巡检不回归；删除项零引用（grep 复核）+ 干净构建过；
每项定向检查登记 `targeted.json`。

**风险与回退**：死文件删除误伤 Preview——每删一批跑一次构建；行为类修复
（SyncQRLoginSheet）先写复现再改。

### 12. 发版日墙钟瘦身（P2 · 工程）

**现状依据**：`RELEASE-RETRO.md:73` 明列"**未做**：套件瘦身/降低固定 sleep
（当前 ~15 分钟是发版日最大单项）"；套件内借还前台停在运行器边界（套件内部
未按步 `with_foreground()`）。本次 0.8.100 发版正好留下基线：190 全量实跑 +
锁屏复跑两轮的墙钟都有日志可查。

**增量**

- execution-e2e / agent-eval 的固定 sleep 改**条件等待**（桥就绪 / 事件落盘轮询），
  目标墙钟 190 ≤ 10 分钟、agent-eval ≤ 30 分钟。
- 残余硬激活清零（非 FOREGROUND_MUSCLES 块一律后台）；等待点逐个登记、改一处跑
  该块定向两次再收。

**验收**：套件项数与断言**零漂移**（只改等待实现，不改语义）；发版日实跑对照
（0.8.100 的墙钟基线记录在案）。

**风险与回退**：等得不够造成假阴性——每个改点先复跑该块两次；出现抖动即回退
该处 sleep。

### 13. 惯例项（贯穿）

每项落 What's New 高亮（`tests/check-whatsnew.py --require` 过闸）、三语键、
`targeted.json` 登记、CHANGELOG 走 `scripts/changelog.py add`。

## 六、交付顺序（风险前置）

1. **DPP MCP 联动**（6，旗舰、新信任面、协议文档与件 9 联动）。
2. **DPP 盯梢阈值**（7，先核 PageWatch / monitor 接缝再动）。
3. **MCP sampling 审批**（4）→ **roots**（5）。
4. **断点体改写**（2，Rust 先行、单测锁 framing）。
5. **规范收口**（9，与件 6 的协议文档一并发布）。
6. **多档案清理**（3）、**适配器保鲜**（8）、**使用模式 UI**（10）。
7. **卫生批**（11）、**墙钟瘦身**（12）。
8. **Passkey**（1）挂外部闸门，授权到手即插队落地。

## 七、不做 / 候选

- DevTools 自绘面板 / CDP-over-WebDriver（`DEVTOOLS2-DECISION.md:48-52` 维持不做）。
- 纯文字缩放（`TEXT-ZOOM-SPIKE.md:9-19` 维持不做）。
- iOS 密码修改入口（`IOS-PASSWORD-DECISION.md:4-6`）；iOS Remote 上架与独立 CI（1.0）。
- 上游 HTTP 连接复用、SOCKS5 链路 MITM、按 URL 节流、WS 帧内容解析
  （0.8.98/0.8.100 候选沿用，收益单列）。
- 增长面板 admin 令牌 / 事件 TTL（`GROWTH-ATTRIBUTION.md:55-62`，运营侧单列）。
- SEO 发布执行（`SEO-LAUNCH-POSTS.md`，待 website `/en/` 部署后随 1.0 节奏单列）。

## 八、风险与回退（汇总）

- **新信任面**：DPP `run:mcp`（执行必过审批、永不静默）与 MCP sampling 审批
  （默认拒）都是"页面/服务器借用能力"的边界收口——两项的回退开关独立
  （禁 mcp 步解析 / samplingRequireApproval 回 false）。
- **协议发布**：schema v1.2 + 规范页托管一次成型，发布前用户过目。
- **Rust 改写面**：断点体改写单测锁 keep-alive framing，回退藏 UI 即回 v1。
- **墙钟瘦身**：只改等待不改断言，出现抖动逐点回退。

## 九、需要你点头

1. **范围**：12 项全做？建议全做；passkey 挂外部闸门不占排期。
2. **Passkey 申请**：用 `PASSKEYS-APPLE-REQUEST.md:21-40` 文本现在提交？（要你
   自己的开发者账号操作，我可以先把表单文本按最新模板再核一遍。）
3. **DPP 阈值方案**：接 PageWatch（复用存储/去抖/通知）而非独立触发器，同意否？
4. **MCP sampling 30 秒默认拒**（与断点的默认放行相反），同意否？
5. 版本号 **v0.9.0（构建 641）** 确认。
