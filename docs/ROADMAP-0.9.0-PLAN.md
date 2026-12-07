# v0.9.0 规划稿（2026-12-07）—— 委托闭环：信得过 · 盯得住 · 还得清

> **状态（2026-12-07）**：**已发版**（`87b6a414` / 构建 641 / tag `v0.9.0` / 2026-12-07；
> 云端 run [47817102957](https://github.com/browser-rs/Desire/actions/runs/47817102957)
> 四作业全绿）。最终闸门：harness **5217/0**、190 全量 **191/191**（含 MUSCLE12 借
> 前台）、agent-eval **186/186**（含 E38/E39/E40）、release 冒烟 1/1、perf-probe
> Release 7/7（冷启动 264ms）、Release clean 零警告、本地化 6037 键三语齐全。
> **真实差量**：v0.8.100→v0.9.0 arm64 **5.5MB** / x86_64 6.3MB（全量 58.7 / 61.1MB）。
> 已交付 9 项 + 审计批：件 7 DPP 事件对象形态（monitor E2E 17/17）、件 6 断点体改写
> （Rust 22/22、network E2E 40/40，另修 v0.8.100 遗留的 body 转发多读丢弃 bug）、
> 件 4+5 MCP sampling 逐次审批/roots 目录（mcp-reverse 18/18）、件 2 档案删除清远端
> （桥冒烟 + 后端 E2E 段已加）、件 3 使用模式徽标/标签栏拖文件（首切引导、通知分级、
> 开新标签助手经核实早已存在）、件 8 testAccounts 声明、件 9 适配器体检按钮、
> 件 12 更新抗限流（现场事故追加，本地 E2E 复刻 403 限流实证）、件 10 审计批
> （SSE 索引补齐 9 事件 / 扫码登录静默续轮修复 / 死文件结论复核过期）。
> **待办**：件 1 passkey 等 Apple 账号续费后提交授权申请（文本已备好）；件 11 发版
> 墙钟瘦身**顺延**（改套件等待语义需要独立验证窗口）；件 10 余项（TabGroupPanel
> 颜色、容器 dataStore、BlockedElementRule、80ms 图片 flush、R4 文档类）留后续批次。
>

> 按 `docs/ROADMAP.md`「版本主题框架」：**每一版围绕四个主题展开，各 1–3 项**，
> 另加贯穿项。本稿 **12 项**：① 3 项、② 2 项、③ 2 项、④ 2 项，贯穿 3 项 + 惯例 1 项
>（第 12 项为 2026-12-07 用户现场反馈追加：安装版因共享出口 IP 被 GitHub API
> 限流，更新器把 403 误报成"没有资产"）。
> 版本号规则（ROADMAP.md:2601）：0.8 段吃满（…0.8.99、0.8.100）才进位 0.9.0——
> 这是第一个 0.9.x。0.8.97–100 把网络栈与 MCP 建了起来；这版把"页面 ↔ Agent"的
> **委托链**做成闭环：页面事件声明带阈值（盯得住）、MCP 反向能力补齐信任面
> （sampling 逐次审批 / roots 目录）、断点从改头到改体、适配器有体检入口；
> passkey 提交 Apple 授权申请；档案删除清远端、审计 P2 与发版日墙钟两笔旧账清掉。
>
> 依据均为 2026-12-07 代码实测（基线 `b0021bf0`，v0.8.100 已实现待发版；路径相对仓库根）。
> **核实先于规划**：本轮剔除七个已交付候选（其中五条来自设计文档/调研线索的**过期 MISSING**，
> 教训：MISSING 断言必须全仓 grep，不能只在子目录里找）——
> ① 语义历史检索（`BrowserToolProvider+Definitions.swift:1174` 语义模式 + 设置页
> `SemanticIndexSettingsSection`，UI 侧 `SearchEverywherePanel` 也已建）；
> ② 向量记忆（`MemoryRetrieval.rankWithVectors` + `BGEEmbedder.swift`，BGE int8 22MB 随包）；
> ③ pageExtract 截断契约（`BrowserToolProvider+DOMTools.swift:1844` 已带 `items/truncated`，
> `WhiteboardExtract.swift:26` 认 `moreAvailable`）；
> ④ 审批卡"看现场"（`ToolApprovalBar.swift:28`，v0.8.23 已建——`USAGE-MODES-DESIGN.md:244` 过期）；
> ⑤ DPP `run:{"mcp":…}` 执行器（`BrowserToolProvider+DOMTools.swift:1480-1507`：模板填充、
> `MCPStore.callTool`、错误传播齐全，且 `effectiveRisk` 已把含 mcp 的动作升为 dangerous
> 走审批——`DPP-IMPLEMENTATION-STATUS.md:36` 过期；调研线索只扫了 `PageProtocol/` 目录漏掉了执行器）；
> ⑥ 适配器保鲜两端已建（`POST /dpp/adapters/verify` 逐视图元素计数 + rot 检测，
> `AutomationServer.swift:990`；下载规则连败待重学 `DPPAdapter+Download.swift:88,266`）——
> 原 #8 只剩"设置页入口"，收缩为件 9；
> ⑦ Mock 规则编辑已建（`LocalProxyMitmEditors.swift:4`，URL 包含命中 + 状态/类型/体，持久化）。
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

### 2. 多档案 v2：删除档案时清远端（P2）

**现状依据**：`SYNC-MULTI-PROFILE-DESIGN.md:43-46` 明列 v2——v1 落地后"档案删除
不清理远端数据，给设置页一条手动清理入口进 v2"；`ProfileStore.removeProfile`
（`ProfileStore.swift:64-78`）只清本地：WK dataStore `removeData` + 三个
scopedBucketKeys + webext 桶，**不碰 Sync 远端**；`domain@<profileID>` 后缀方案与
`SyncModels.swift:77-87` 的 `profileScopedDomains` 已就位。

**增量**

- 设置页（同步/档案区）加"删除档案并清理远端数据"动作：按 `profileScopedDomains`
  逐域删除 `domain@<profileID>` 键并写墓碑；**先干跑预览**（列出将删的键数）再确认。
- 桥端点 `POST /sync/profiles/<id>/purge-remote`（E2E 用）；
  确认对话走既有删除授权 UI 口径（主密码/二次确认）。

**验收**：harness 纯逻辑（清理键集计算，Foundation-only）；双端夹具 E2E
（建档→同步→删档清远端→远端无残留→**其它档案数据不动**）；三语文案。

**风险与回退**：误删别的档案——只按 `<profileID>` 后缀精确匹配 + 干跑预览 +
影响面显示；墓碑走既有同步冲突路径，无新协议。

### 3. 使用模式 UI 补全（P2）

**现状依据**：`USAGE-MODES-DESIGN.md:244-246` 未落地清单里，cookies 快照与登录态
设置项已建（`AutomationServer` cookies/seed、`USAGE-MODES.md:34-42`）、"看现场"已建
（`ToolApprovalBar.swift:28`）、模式切换在设置页已有（`UsageModeSettingsSection.swift`）；
**仍缺**：工具栏模式徽标（`Toolbar.swift` 无 usageMode 面）、拖文件到标签栏
（`TabBar.swift` 只有标签 `onDragStarted`，无 fileURL drop）、首次切换引导
（`UsageModeSettingsSection`/`AppUsageMode` 无引导态）、通知分级按模式联动。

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

## 二、Agent 基础能力

### 4. MCP sampling 逐次审批（P1）

**现状依据**：sampling 只有每服务器开关
（`MCPStore.swift:491-496`，`setAllowSampling` 还把 `samplingRequireApproval` 置回
false）；开关打开后 `sampling/createMessage` **直打活动模型**
（`MCPStore.swift:297-320`：MemoryExtractor 生成、截断、回传），无逐次审批——
服务器可静默烧用户配额，事后只补一条 token 备注。字段
`samplingRequireApproval` 全仓仅两处引用（声明 + 被置 false），没有任何生效路径。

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
（`MCPStore.swift:352-358`）；全仓无 per-server 目录清单（grep
`rootDirectories`/`extraRoots` 零命中）。0.8.100 明确"v1 只给工作目录"。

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

### 6. 断点 v2：请求/响应体改写（P1）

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

### 7. DPP 监视闭环：事件对象形态与阈值（P1 · 旗舰）

**现状依据**：事件运行时已建——PageEventHub（off/draft/auto 三档、默认 off、
单 host 10 次/分限频、事件驱动回合带协议摘要，
`PageEventPolicy.swift:5-45`）；**但事件声明语义没有落地**：events 对象形态
（`{watch, on, debounce}`）在解析时被**展平成 watch 选择器**，`on`/`debounce`
显式"未实现"、宿主固定 3 秒防抖（`DesireProtocol.swift:552-554` 的 warning；
`PageEventPolicy.swift:10` `debounceInterval = 3.0`）；数值阈值
（price < X / stock = 0）无比较逻辑（`DPP-IMPLEMENTATION-STATUS.md:32` ⬜；
`desire-protocol.js` 只有抽取无判定）。

**增量**

- 对象形态落地：事件可带 `debounce`（0.5–60s，按事件生效，替换固定 3s）与
  `on` 类型校验（`text-change` 已认；未知值协议校验器给 warning，不拒载）。
- 数值阈值：事件可带 `compare`（`gt`/`lt`/`eq` + 数值），跨线才触发一次
  （复用"穿越"语义——previous 为 nil 的首测只记基线不告警）；非数值文本事件
  不受影响，解析失败按普通文本事件处理（不静默丢）。
- 事件详情带当前值 / 阈值 / 跨线方向；事件回合提示词与通知都能看到。
- **不动** PageEventHub 的档位、限频与审批不变量（auto 档也不免审批）。

**验收**：harness 纯逻辑（对象形态解析 / 阈值跨线判定 / 非法 compare 处理）；
DPP E2E 夹具（monitor 画像声明
`price-change{watch,on:text-change,debounce:1,compare:{lt:100}}` → 改价跨线 →
事件恰一次、debounce 按 1s 而非固定 3s、限频内不重发）；PageEventHub 既有策略
用例不回归。

**风险与回退**：事件风暴——debounce 上限 60s、限频窗口不动；compare 解析失败
降级为纯文本事件；回退 = 忽略对象形态字段（回到展平 + 固定 3s）。

## 四、浏览器替人干活的能力

### 8. DPP 规范收口：测试账号声明 + 公开托管（P2）

**现状依据**：`DPP-IMPLEMENTATION-STATUS.md:35`（well-known 登录态指引已解析，
`DesireProtocol.swift:420`，但**测试账号声明不在 schema**——`docs/dpp-schema.json`
grep `testAccounts` 零命中）与 `:39`（规范与 Schema 公开托管"已就绪，待部署"——
产品页未挂）。chat-profile 真机 E2E 仍 ⬜（`:27`）。

**增量**

- `dpp-schema.json` 增 `testAccounts` 字段（name / 用途 / 有效期，**非凭据**）；
  `DesireProtocol` 校验并透传给登录指引 UI。
- `website/` 部署规范页 + schema 原文件（走既有 CI 产站流程，先本地构建核）；
  `DPP-PROTOCOL.md` 版本进位 v1.2 + 变更记录（含件 7 的事件 `debounce`/`compare`
  语义）。
- chat-profile 真机 E2E：先补夹具近似 E2E（可自动化），真机观察留目测清单。

**验收**：website 构建含 /dpp 页且 schema 校验通过；夹具 well-known 带测试账号 →
指引面板显示；DPP E2E 不回归。

**风险与回退**：托管页发布措辞——发布前用户过目；schema 扩展向后兼容
（未知字段既有校验口径不拒）。

### 9. DPP 适配器体检入口（P2）

**现状依据**：`POST /dpp/adapters/verify` 已建
（`AutomationServer.swift:990`、`:2397`——对打开中的匹配标签**逐视图数元素**、
rot 检测，design review #8 的服务端部分）；但设置页没有任何验证入口
（`DPPSettingsSection.swift` grep verify/验证/体检 零命中）；下载规则只有
"连败待重学"提示（`DPPSettingsSection.swift:232`），适配器本体无从体检。

**增量**

- 设置页适配器行加"验证"按钮：跑 verify 端点，回显每视图元素计数 / 缺失字段 /
  时间戳；大面积缺失标黄（**只提示，不改状态**，不自动停用）。
- 桥结果供 E2E；验证历史只保留最近一次（不新增存储域）。

**验收**：端点 E2E（夹具标签页 + 适配包 → 按钮跑 → 计数/缺失回显）；
既有 DPP 套件不回归；UI 目测清单随版附。

**风险与回退**：页面动态导致误报——只提示不改状态；按钮不自动执行、不后台轮询。

## 五、贯穿（可靠性与可发现性）

### 10. 审计 P2 卫生批（P2）

**现状依据**：`FEATURE-AUDIT-2026-09-29.md:255-274` 遗留 P2 清单（9-29 记录，
**落地前逐项复核**，本轮已核部分过期：容器删除已有显式 `purgeData`
`GeneralSettingsSection.swift:919`，删除容器不自动清盘是**有注释的设计**——
`ContainerStore.swift:46-50`，按"复核后处置"处理）：DevTools 四死文件（~833 行
Preview-only）、TabGroupPanel 死色控件、SyncQRLoginSheet status=2 静默续跑、
Agent 图像 80ms flush 重解码、UpdateChecker seenTag 产品决策、R4 尾巴
（桥索引缺 5 SSE 事件 / ARCHITECTURE.md 漂移 / MSExInstaller 无解包超时）。

**增量**：逐项复核 → 修 / 删 / 记录决策，每项独立提交；UpdateChecker seenTag
由用户拍板（保留 or 弃）。

**验收**：harness 与约定巡检不回归；删除项零引用（grep 复核）+ 干净构建过；
每项定向检查登记 `targeted.json`。

**风险与回退**：死文件删除误伤 Preview——每删一批跑一次构建；行为类修复
（SyncQRLoginSheet）先写复现再改。

### 11. 发版日墙钟瘦身（P2 · 工程）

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

### 12. 更新链路抗限流（P2 · 追加 · 用户现场反馈）

**现状依据**：2026-12-07 19:10 安装版（v0.8.98）点「安装更新」连续失败，界面报
"Release has no macOS zip asset for this architecture"（`UpdateChecker.swift`
的 `UpdateError.noAssets`）。统一日志查明（`me.siwi.Desire:app`：
`update install: begin tag=v0.8.100` → 1.3 秒后 `update install failed: …`）：
用户系统代理（xray）的**共享出口 IP 被 api.github.com 限流**，
`/releases/latest` 返回 `403 {"message":"API rate limit exceeded…"}`——payload
里没有 `assets`，`releaseAssets()` 的守卫直接抛 noAssets，错误文案把"限流"
误报成"没有资产"。检查路径同样只在 API 可用时工作（`check()` 拿不到
tag_name 就 `.failed("no release info")`）。

**增量**

- **安装路径回退**：`releaseAssets()` 失败（403 限流/非 JSON/网络错）→ 用已知
  tag 构造 **github.com 下载直链**（`Desire-<tag>-macos-<arch>.zip` +
  `SHASUMS256.txt`，下载端点不受 API 限流；SHA 校验照旧）。构造逻辑在
  `UpdateFeedCore`（Foundation-only）。
- **检查路径回退**：`/releases/latest` 不可用 → **releases.atom**（不走 API
  限流）取首条 `<entry>` 的 `<id>` 尾段作 tag；资产同法构造（size 未知，
  横幅不显示体积）。
- **错误分诊**：鉴权限流（body 含 `rate limit`）→ 明确提示"当前网络被 GitHub
  限流，稍后重试或暂时关闭代理/VPN"；其余非 200 → HTTP 状态码文案；
  只有真缺资产才报 noAssets。

**验收**：`UpdateFeedCore` harness（atom 解析/资产命名/直链）；本地验证：
`update.apiURL` 指向返回限流 JSON 的假端点 → `/update/check` 仍能经 atom
拿到 tag、`/update/install` 仍能经直链走完（`update.allowAnyPath` 隔离副本）。
**手动分流**：用户当前可用"临时关代理直连更新"或从发行页手动下载 zip。

**风险与回退**：atom/直链依赖发布命名约定（`Desire-<tag>-macos-<arch>.zip`）
——命名变了回退会 404，但**只在 API 失败时兜底**，主路径不变；回退失败仍报
原错误，不会更糟。

### 13. 惯例项（贯穿）

每项落 What's New 高亮（`tests/check-whatsnew.py --require` 过闸）、三语键、
`targeted.json` 登记、CHANGELOG 走 `scripts/changelog.py add`。

## 六、交付顺序（风险前置）

1. **DPP 监视闭环**（7，旗舰；先锁纯逻辑：对象形态解析/阈值判定进 harness）。
2. **断点体改写**（6，Rust 先行、单测锁 framing）。
3. **MCP sampling 审批**（4）→ **roots**（5）。
4. **更新链路抗限流**（12，现场反馈优先——装不了新版会卡住一切后续分发）。
5. **多档案清远端**（2）、**使用模式 UI**（3）。
5. **规范收口**（8，与件 7 的协议语义一并进 v1.2）→ **适配器体检**（9）。
6. **卫生批**（10）、**墙钟瘦身**（11）。
7. **Passkey**（1）挂外部闸门，授权到手即插队落地。

## 七、不做 / 候选

- DevTools 自绘面板 / CDP-over-WebDriver（`DEVTOOLS2-DECISION.md:48-52` 维持不做）。
- 纯文字缩放（`TEXT-ZOOM-SPIKE.md:9-19` 维持不做）。
- iOS 密码修改入口（`IOS-PASSWORD-DECISION.md:4-6`）；iOS Remote 上架与独立 CI（1.0）。
- 上游 HTTP 连接复用、SOCKS5 链路 MITM、按 URL 节流、WS 帧内容解析
  （0.8.98/0.8.100 候选沿用，收益单列）。
- 增长面板 admin 令牌 / 事件 TTL（`GROWTH-ATTRIBUTION.md:55-62`，运营侧单列）。
- SEO 发布执行（`SEO-LAUNCH-POSTS.md`，待 website `/en/` 部署后随 1.0 节奏单列）。

## 八、风险与回退（汇总）

- **协议语义**：件 7 的事件对象形态与阈值是协议 v1.2 的一部分——校验器先给
  warning 不拒载（向后兼容），回退开关 = 忽略对象形态字段。
- **MCP 信任面**：sampling 审批默认拒（30s 超时拒），与断点的默认放行相反；
  roots 默认空。两项回退都只动各自开关。
- **Rust 改写面**：断点体改写单测锁 keep-alive framing，回退藏 UI 即回 v1。
- **墙钟瘦身**：只改等待不改断言，出现抖动逐点回退。
- **外部闸门**：passkey 不占排期，授权周期不影响本版其余项的交付与发版。

## 九、需要你点头

1. **范围**：11 项全做？建议全做；passkey 挂外部闸门不占排期。
2. **Passkey 申请**：用 `PASSKEYS-APPLE-REQUEST.md:21-40` 文本现在提交？（要你
   自己的开发者账号操作，我可以先把表单文本按最新模板再核一遍。）
3. **DPP 监视阈值**走协议事件对象形态（`on`/`debounce`/`compare`，不动 PageWatch
   也不扩它），同意否？
4. **MCP sampling 30 秒默认拒**（与断点的默认放行相反），同意否？
5. 版本号 **v0.9.0（构建 641）** 确认。
