# 后端专章（crates/，rust axum + mysql + redis）

> 2026-12-13 从 `AGENTS.md` 整段搬来（AGENTS 瘦身），内容原样保留。运行、迁移纪律、验证与端点扩展模式。

## 后端（crates/，2026-09-24 起，rust axum + mysql + redis）

- **Monorepo**：根 `Cargo.toml` workspace（members = crates/*）+ `rustfmt.toml`
  （edition 2024、2 空格）。Xcode 工程只同步 `apps/macos/Desire/` 目录，rust 代码不进 app
  target，互不干扰。组织方式**照抄 trove（`~/volumes/code/mankong-rs/trove`）**：
  `crates/api`（`desire-api`，用户侧 API，默认 `0.0.0.0:18090`）+ `crates/common`
  （`desire-common`：migrations + `desire-migrate` 执行器 bin）。新增模块 =
  `modules/<域>/{<域>_controller,<域>_model,<域>_service,mod}.rs` + `routes/<域>.rs`，
  在 `routes/mod.rs` 的 `protected`（过 `middleware/auth.rs::jwt_auth`）或 root（公开）
  挂载；响应统一 `{code, message, data}`（`ApiResponse`/`api_ok!`），错误收口
  `errors::AppError`（sqlx 唯一键冲突自动映射 409）；线上字段一律 snake_case；
  OpenAPI 注解增量加（`docs.rs` + `#[utoipa::path]`，dev 才暴露 `/openapi.json`）。
- **运行**（本地 dev）：`scripts/dev-stack.sh up`（v0.8.92 件 10）——MySQL 8 + Redis
  （docker compose）+ 迁移 + API（cargo run）一句拉起，`.env` 不存在时按
  `.env.api.example` 生成（API 与 desire-migrate 启动读的就是仓库根的 `.env`；env 全集
  见样例，前缀 `DESIRE_API_*` / `DESIRE_ENV` / `DESIRE_REDIS_URL`）。dev 启动自动跑迁移；
  prod 由 `cargo run -p desire-common --bin desire-migrate` 单独执行。另有 homelab k8s 集群上的
  MySQL 8.4.10 / Redis 实例（连接方式见「后端同步」一节的「DB 级脚本必须在真库上跑过」，
  验证一律用专用库）。镜像构建前过 `scripts/check-rust.sh`
  （fmt + clippy + test，与 CI 同一套；`DESIRE_SKIP_CHECKS=1` 跳过）。
- **迁移纪律**（trove post-mortem 的教训）：只写增量
  `crates/common/migrations/NNNN_name.sql`，**已应用的文件永不改**（sqlx 校验
  SHA-384，改动拒绝启动）；改 schema = 新增 NNNN。
- **验证**：`cargo build --workspace` / `cargo test --workspace`；接口冒烟 =
  `tools/api-smoke.sh [BASE_URL]`（9 步全链路：注册 / 重复 409 / 登录 / 错密码 401 /
  refresh 轮换+重放 401 / me / 改资料 / 改密码 / 设备吊销联动 / logout）。**注意**：
  脚本里 JSON 一律先入变量再传参——macOS 自带 bash 3.2 对 `$()` 内嵌 `\"` 解析有毛病
  （症状是 `[: too many arguments`）。
- **M0 已落地**：账号（username + password + bcrypt）/ 设备（客户端稳定 device_id，
  重复登录 = 显式行为，解除吊销）/ refresh token 轮换（**事务内 FOR UPDATE**，防
  并发重放）/ 设备吊销联动该设备全部 refresh token 失效（access ≤2h 自然过期）。
- **M1 已落地（2026-09-24）**：通用同步引擎 `modules/sync`——`0002_sync_items.sql`
  单表按 `(user_id, domain, client_id)` 存文档，`GET/POST /sync/{domain}`（白名单：
  bookmarks / quickdials / reading_list / keyboard_shortcuts / settings）。**语义**：
  push 逐条事务内 `SELECT .. FOR UPDATE` + `client_updated_at` **LWW**（旧的拒收并回传
  服务端胜者，客户端须采纳）；`deleted=true` = tombstone（`deleted_at` 置位 +
  **payload 置 NULL**，已删内容不留库）；pull 按服务端 `updated_at` 严格大于游标增量
  （datetime(6)，客户端把游标推进到末条；naive 格式 `2026-09-24T12:00:00.123456`
  与序列化一致，原样回传）。settings 域：client_id = 设置键名，payload = 值本体。
  冒烟 `tools/api-sync-smoke.sh`（9 步：applied / conflict 回胜者 / 覆盖 / tombstone /
  增量游标 / KV / 未知域 404）。**通用 tombstone GC 已落地（2026-10-18，v0.7.21 服务端批次）**：
  迁移 0016 `sync_pull_cursors`（拉取带 `device` 时记该设备复合游标）+ `sync_gc`
  模块（活跃设备最小游标 + 30 天宽限删墓碑；无游标兜底 180 天；过期游标清理）
  + `POST /sync/gc` + `desire-admin sync gc [--dry-run]`；拉取后每用户每小时
  限量跑。**残留风险的既定取舍**：180 天没同步的设备其游标被清理后、"没见过的
  删除"可能被 GC、该设备重连会把本地副本当新写入推上来（复活）——与"离线设备
  重连"同语义，不额外加锁。客户端 `device` 上报随 app 0.7.20+ 已随包发出。
  冒烟 `tools/api-sync-gc-smoke.py`（20 项：游标记账/判定支/dry-run/兜底支/
  过期游标清理/级联清理）。服务端不解读 payload，书签树结构/排序全在 payload
  里由客户端裁决。
- **客户端 SyncEngine 已落地（2026-09-24，首域 = 书签）**：`Features/Sync/`——
  `SyncStore`（登录态、Keychain 令牌**非交互读写**、每域游标、启动后 3s + 每 5 分钟
  自动同步，AppState.init 末尾 startAutoSync）、`SyncAPIClient`（**nonisolated enum**，
  信封解码、401 → 刷新令牌整体重试一次）、`SyncModels`/`SyncMerge`（Foundation-only，
  合并语义在 tests/run.sh：LWW/同刻 tombstone 收敛/环守卫/父缺失落根/naive 时间
  变长小数）。约定：`Bookmark.updatedAt` 是 **optional + 合成 Codable**（旧文件缺键
  → nil，不清数据；BookmarkStore 加载时归一化盖戳）；`BookmarkStore.pendingDeletions`
  = 本地删除 tombstone 待删清单（**删除必须显式推 tombstone**，否则全量 push 不含该
  节点、其他设备会把已删节点救活；push applied 后清除）；合并回写走
  `replaceForSync`（不再二次盖戳）。设置页新增 Sync 区块（SyncSettingsSection，
  SettingsView.Section.sync）。**已知边界**：双端都有书签时首绑 = 并集（UUID 不同
  不去重）；同步当前活跃 Profile 的桶（游标全局不分桶）；服务器地址默认
  `http://127.0.0.1:18090`（UserDefaults `sync.serverBaseURL` 覆盖，暂无 UI）。
  线路时间 = naive UTC 可变小数（SyncDate 统一解析），游标用服务端原文回传不解析。
- **客户端同步已扩到四域（2026-09-25）**：快拨/阅读列表/快捷键 + 书签共用
  `runDomainSync` 骨架（全量 push → conflict 胜者落地 → 清 applied 待删 → 游标增量
  pull）。三条域级规矩：① `FlatSyncMerge`（Foundation-only，进 tests/run.sh）是
  平铺域的合并核心，ShortcutMapping 依赖 AppKit 只能闭包适配复用；② **位移必须盖戳**
  ——`QuickDial.sort` 字段在每次结构变更后重编号 + 对编号变化的条目盖戳，否则新 sort
  因时间戳未变被远端 LWW 拒收、跨设备顺序分叉；③ **清空 = 逐条 tombstone**
  （ReadingListStore.clearAll）。快捷键域无删除语义（重置 = isCustomized=false 更新）。
  syncStore 挂 AppState（横跨 Browsing/System 两容器）。
- **同步审计五修复（2026-09-25）**：① **LWW 同刻 = 幂等 applied**（服务端仲裁改 `>=`，
  equal 分支不写库直接报 applied——此前"拉取/冲突采纳过的条目戳与服务端相等"，全量
  push 下每轮必吃 conflict 回包，纯噪音）；② **conflict 也清 pendingDeletions**
  （applied/conflict 都代表服务端已权威裁决；否则输掉 LWW 的删除每周期重推、永不收敛，
  客户端 clearApplied 改为全部 results）；③ **复合拉取游标 `updated_at|id`**（服务端
  `since_id` + `ORDER BY updated_at, id`，消除同刻行恰跨分页边界 `> ts` 永久跳过的
  静默丢失；客户端游标存 `ts|id`，ts-only 旧语义仍兼容）；④ 书签合并**两段式孤儿归位**
  （父在本批次晚于子出现时子先入队，批次后多轮重试挂回，链式依赖直至无进展，兜底挂根）；
  ⑤ 加固：login 双重限流（IP 20/min + 用户名 10/min，`AppError::RateLimited` → 429）、
  register 按 IP 10/小时 + `DESIRE_API_ALLOW_REGISTRATION` 开关（公网建完号可关）、
  client_updated_at 钳制 [2000-01-01, 服务器 now+5min]（防 .distantPast 撞 DATETIME
  下限 / 快钟永久霸占 LWW）、单条 payload ≤256KB。
- **桥同步端点**：`GET /sync/status`（auth/syncing/lastSyncAt/lastError/各域游标/
  待删计数）、`POST /sync/now|login|register|logout|server|setting`——同步链路全程
  curl 可验，E2E 手法：注册 → mysql 核对 sync_items 四域行数 → 第二设备 curl 直推 →
  桥 /sync/now → /bookmarks（**注意返回键是 `entries` 不是 `bookmarks`**）→ 删除后
  服务端 tombstone 行 payload 已置 NULL（按 deleted_at 查，别按 payload LIKE）。
  **`/sync/now` 后立刻查 `/bookmarks` 可能读到旧盘**——该端点按"查询读盘"惯例新建
  store 走 DiskStore（500ms 防抖），断言前 `sleep 1`。
- **E2E 加密（2026-09-25）**：`Features/Sync/SyncCrypto.swift`（CryptoKit）——主密钥
  256 位随机、只在客户端 Keychain（account `sync-master-key`）；每域 HKDF-SHA256
  派生载荷密钥（AES-256-GCM 信封 `{v,ct}`）与 client_id 密钥（**HMAC**，确定性，
  服务器保唯一性读不出真实 id）；真实 id/设置键名在密文内部。指纹校验：显示用 16 位
  （`fingerprint`）、**服务端存储/比对用全量 64 位（`keyCheckHex`）——两者别混用**
  （曾因上传 16 位版被服务端 64 位校验拒绝）。流程：`runSyncCycle` 先
  `uploadKeyCheck()`（服务端已有指纹且不同 → 拒同步，防拿错密钥覆盖旧密文）；无密钥
  → sync 阻止并提示。桥 `POST /sync/key`（generate 返回一次性 base64 / key 导入）。
  **base64 坑**：`ct` 用 URL-safe base64（`-_/`），解码必须先还原标准字母表+补 `=`，
  直接 `Data(base64Encoded:)` 会静默 nil。已知明文元数据：用户 id、域名、行数、
  时间戳、删除标记（文档口径）。密钥丢失 = 该账号密文不可恢复（按设计）。
- **Agent 内容同步（2026-09-25）**：`agent_memory`（画像 1 条 + 事实/摘要逐条，
  `AgentMemoryItem` 三选一枚举作为密文内部结构；tombstone 靠 SyncStore 里的
  **本机 HMAC 反查表**解析真实 id）与 `agent_prefs`（systemPrompt 单条，走 settings
  同款快照 diff 盖戳，快照键 `system-prompt` 存在共享的 settingsStamps/Snapshot 里）。
  `AgentMemoryStore` 是单例（`.shared`），SyncStore 直接引用；delete/衰减/容量淘汰/
  一键清空都会记 tombstone；事实与摘要共用一个待删清单（id 空间不重叠）。
  `AgentMemorySync.apply` 合并语义在 tests/run.sh（删除同样走 LWW）。
  **对话（conversation-*.json）依旧不同步**——用户 2026-09-24 的明确决定不因本功能改变。
- **口令策略与注册 UI（2026-09-25）**：口令 = **8-72 字节且同时含字母和数字**
  （`auth_service::validate_password` 注册/改密共用；desire-admin 重置同策略）。
  **登录不校验复杂度**——已有弱口令账号可登录，只在改密时收口。客户端镜像同规则
  （SyncSettingsSection 实时校验 + 强度条 0-3 档），服务端仍是权威（422）。注册 UI
  为登录/注册**分段模式切换**（同一表单，注册模式多确认密码字段）。
  **坑：改完服务端白名单等代码后 `cargo test` 不重建 bin——起服务前必须显式
  `cargo build`，否则新端点 404（本次踩：二进制 04:54 旧货服务到 05:43）**。
- **settings KV 域（2026-09-25，第五域）**：目录白名单 `SettingsSync.catalog`
  （23 键，刻意排除 screenshotFolder/selectedCustomEngineId 这类机器相关项）。
  设置没有 per-key updatedAt——SyncStore 用"**快照 diff 检测本地变更 → 变更盖新戳**"，
  stamps/snapshot 存 UserDefaults（`sync.settings.stamps/snapshot`）。桥
  `POST /sync/setting {key, string|bool|number}` 即时写入并盖戳（E2E 方向 B 用）。
  **测试提醒**：curl 推设置若得 conflict 是 LWW 正常行为——秒级 `date` 时间戳会输给
  应用侧微秒戳，要用 python 生成带微秒/更晚的时间戳。
  下一步 = 客户端 SyncEngine（Swift 侧按域 adapter + DiskStore 接线）。
- **同步已改变更驱动（2026-09-26，"全面优化"轮）**：**push 走脏域门控 + 5s 防抖**，
  不再每 5 分钟全量推——源 store 的 `objectWillChange`（init 里 `observeLocalChanges`
  订阅七个 store）→ `dirtyDomains` 标脏 → 防抖到点只推脏域；pull 始终游标增量 +
  5 分钟定时兜底 + 唤醒（`NSWorkspace.didWakeNotification`，延 10s 等网络）/断网恢复
  （NWPathMonitor）补拉。五条硬规矩：
  ① **远端回写必须包 `applyRemotely`**——`objectWillChange` 在属性写**之前**同步触发，
  `applyingRemote` 守卫窗口内的通知不是本地变更；不包的话 pull 回来的数据把自己标脏、
  推拉互振成死循环。窗口必须**同步闭合**（不能罩住 await——否则用户轮次中的真实变更会被吞）。
  ② **脏标记先摘再 collect，push 失败放回**——collect 同步、push 是网络窗口，摘早了
  窗口内的新变更会重新标脏；放回由退避重试兜（5s 翻倍至 300s 封顶）。
  ③ **新增域 checklist** = `domainAdapters` 加一行（collect/apply/clear/commit?）+
  init 订阅源 store；防抖/隔离/退避自动生效。settings/agentPrefs 类"快照 diff"域还要
  提供 `commit`（**push 全部成功后才落快照**，收集时先攒 pending）。
  ④ **快照语义 = "与服务器已一致"**——本地写路径（含桥 `/sync/setting`）只盖戳+标脏、
  **绝不写快照**（写了这变更永远推不上去，2026-09-26 当场修掉自己引入的这个回归；
  顺带修了旧缺陷：本地改过的设置键以前每轮重复推，因为 collect 盖新戳而快照不落）。
  ⑤ **错误口径分自动/手动**——`syncNow(isAuto:)`：自动失败只落 `domainStatus`
  （设置页逐域"✓ 相对时间 / ⚠ 错误"），手动失败才刷新全局 lastError；单域失败不阻断
  其他域（`SyncCycleOutcome` 聚合，401 仍上抛整体刷新重试）。离线时自动同步静默跳过。
  其他：**push 分块 400 条**（服务端 MAX_PUSH_ITEMS=500，大书签库全量一发会被整单拒）、
  **pull 整页 1000 自动翻页**（中途失败游标不落盘=幂等重拉）、登录/启动首轮仍全脏对账、
  退出登录清脏/退避/防抖任务。E2E 手法（桥即可全程验证）：`/bookmarks/add` 后**不调
  /sync/now**，轮询 `/sync/status` 看 `domains.bookmarks.dirty` 秒级转 false + ok 时间戳
  刷新；服务端落库用**第二客户端 curl 直登**（`/auth/login` 无需验证码 → GET
  /sync/bookmarks 数行），删除后核对 tombstone（deleted=true 且 payload NULL）。
- **历史同步（2026-09-26，第八类 opt-in）**：服务端**专表** `sync_history_items`
  （0007 迁移，`CREATE TABLE` 与 sync_items 同构；引擎 `sync_model::table_for`
  按域路由表名，SQL 经 `sqlx::AssertSqlSafe` 放行——**sqlx 0.9 对动态 SQL 有
  编译期审计**，format! 拼表名必须包这一层）。**服务端 90 天 TTL**：history
  push 提交后顺带 DELETE 该用户超期行（含 tombstone，best-effort）——历史是
  高频日志型数据，这是专表存在的意义。客户端三条语义：① `HistoryEntry` 补
  `updatedAt`（旧文件缺键以 timestamp 兜底归一；标题校正盖新戳）；② 墓碑
  **只记用户显式删除**（单删/清空/按域删/按时间删），滚动裁剪与合并溢出**不推
  墓碑**——否则本地 500 条上限与服务端全量日志互相拉扯永不收敛，超期行靠 TTL
  收尾；③ 合并复用 FlatSyncMerge（`HistorySync`，tests 覆盖）。类目开关
  **默认关**（enabledDomains 缺省按域特判）；生产服务端未部署 0007 前开启该
  类目会 404——默认关即安全。同轮：**会话过期自愈**（refresh 401 → 清令牌/
  游标回未登录态 + 明确文案，防每轮空转 401）；**退出前补推**（needsQuitFlush
  + flushOnQuit：只 push 脏域不 pull，5 秒必回调，AppDelegate 走
  `.terminateLater`；未登录/同步中直接跳过不拖慢退出）。**本地 dev 数据库
  连接串以 container-mysql 环境变量为准（`container inspect container-mysql`），
  仓库 .env 里的 root:root 是坏的**——本次据此修正 .env 并记入。
- **远程控制 / Desire Remote（2026-09-26，M0+M1，当日重构为 Trove im_ws 模式）**：
  手机经 api 中继远程对话本机 Agent（工作全在本地执行）。**部署是两台实例 +
  nginx 轮询（无 sticky）——一切进程内连接注册表必然失效**，现架构连接无状态：
  - **传输**：上行一律 REST `POST /remote/push?role=<发送方>&device=<桌面id>`
    （E2E 密文 INSERT remote_inbox[持久、离线 24h 可达] → Redis PUBLISH express
    [尽力而为]）；下行 = WS 订阅自己频道（express，即时）+ `GET /remote/pull`
    1s 兜底，**按信箱行 id 去重后走同一处理函数**。WS 只做"订阅下行 + 心跳"，
    不收发业务帧；服务端每连接一条独立 PubSub（照 Trove：订阅模式与复用
    ConnectionManager 互斥）。
  - **信箱语义**：`recipient` 列区分三条 lane——desktop（手机→桌面指令）、
    controller（桌面→手机回包：sessions 列表/error）、controller_snap（快照
    专用 lane）；**快照 `replace=true` 只清同 lane**——曾与回包共 lane，快照
    后到把先落地的 sessions 回包删掉，手机"新建会话"永远刷不出列表（pull 时
    controller 角色一次取两条 lane，按 id 排序）。取走即删（SELECT+DELETE
    同事务，**at-most-once、不重复派活优先**）。控制器两条 lane
    = 该桌面全部控制器共享（v1 语义；快照是全量幂等的所以安全）。
  - **ack（2026-11-27，v0.8.81 批 4）**：pull 取走即删，但 **WS express 不删行**
    ——Mac/iOS 处理完 express 后按 200 条/批、500ms 合并 `POST /remote/ack`；
    失败**不重排队**（1s pull 兜底会清行），否则旧服务端 404 会形成重试风暴。
    回执不影响业务：重复帧仍由两端 `processedIDs` 去重。诊断字段在
    `GET /remote/status` 的 `ackedFrames`/`pendingAck`/`lastAckAt`。
  - **role 参数方向相反**：push 的 role = 发送方（for_sender 映射到对端信箱），
    pull 的 role = 收件方自己——写反过一次（pull 空结果）。
  - **在线判定**：桌面 pull 时服务器盖 `desktop_last_seen_at`，15s 窗口；
    跨实例基于 DB，不依赖进程内状态。
  - **心跳**：服务端 20s WS Ping（防 nginx/LB 空闲回收——此前 Mac WS 每几分钟
    被 1001 掐断的根因）+ 客户端 20s `sendPing` 探活（半开连接 ≤20s 暴露，
    探活失败走统一断开→重连）。
  - **配对**：claim 后服务器向桌面频道 publish `{"kind":"notify","event":
    "pairing_claimed"}`（明文、无业务数据）→ Mac 即刻收起二维码；Redis 未配置
    时降级为二维码显示期间 2s 设备数轮询兜底。**claim 必须同账号**（防枚举，
    跨账号统一报"配对码无效或已过期"——E2E 时控制器用错账号会踩）。
  - **iOS 令牌铁律**：`login()` 必须存 refresh token、401 → 刷新重试一次 →
    失败清会话回登录页；WS 断线 `wsTask = nil` + 5s→30s 退避重连。此前
    access 过期后 WS 永远 401、界面永远"已断开"且永不恢复，即漏掉这条。
    `unpair()` 必须先 best-effort 调 `/remote/pairing/revoke` 再清本地
    （此前只清本地，Mac 设备列表里手机永远挂着）。
  - **E2E**：`tools/api-remote-smoke.py`（10 步：双角色 push/pull、replace、
    presence 窗口、express、吊销 403；express 顺序敏感——先连 WS 保持、push
    期间读帧）；Mac 侧走桥 `/remote/toggle|pair|status`（status 含配对码+密钥，
    **仅限本地自动化桥**；devices 字段已接真实数据）+ `/tmp/remote_mac_debug.log`
    看打点。**坑**：`recipient` 列 varchar(16)（"controller" 10 字符，varchar(8)
    上过当）；0009 曾在本地应用后修正宽度——本地库手工回滚过该迁移再重放。
  - **生产部署**：服务器先发（0009 + 代码）→ 立即发 Mac → 再发 iOS；**新服务器
    忽略旧客户端的 WS route 帧**，窗口期远程不可用，三件套需同批更新；**两实例
    必须共享同一 Redis（`DESIRE_REDIS_URL`）**，否则 express 全灭、降级纯轮询
    （功能仍可用，延迟 ≤1s）。
  - E2E 信道依旧 AES-256-GCM（会话密钥只在配对二维码）；axum 需 `features=["ws"]`；
    Mac 链路循环 1s 一拍：pull + 快照（变化才发、15s 强推兜底）+ 状态评估
    （8s 内有活动 = online，连续 3 次 pull 失败才报 error）+ 认领检测。
  - **`ConversationStore.create()` 只构造值对象**——不落盘、不进内存列表，
    调用方必须再 `save()`（落盘 + upsert + 排序）。远程 newSession 曾漏掉
    save：快照的 session 指向新 id 但列表里永远没有它（"新建会话没反应"的
    第二个根因）。远程关闭后不广播：`setEnabled(false)` 拆 WS + 停链路循环，
    push/pull 均有 isEnabled 守卫（最多一帧在途）。
- **远程大文件中转 blob（2026-12-05，v0.8.92 件 3 后端）**：帧通道单帧 ≤32KB，任意
  文件走 `POST /remote/blobs?device=&to=&meta=`（请求体 = E2E 密文原样；`meta` = 同一把
  会话密钥加密的文件名 / MIME / SHA-256，**服务器两者都不解读**）→ `{id, size}`，id 放进
  业务帧告诉对端去取；`GET /remote/blobs?device=&to=` 列表（补投：帧留 24 小时、blob 留
  7 天）、`GET|DELETE /remote/blobs/{id}`、`POST /remote/blobs/cleanup`。迁移 `0023`
  （`remote_blobs`：只有 id / 账号 / 桌面设备 / 收件方 / meta 密文 / size / 过期时间），文件落
  `DESIRE_REMOTE_BLOB_DIR/<user_id>/<id 前两位>/<id>`；限额与保留期见
  `docs/OPS-SYNC-DEPLOY.md`。设计上定下的几条：
  - **流式落盘、超限即断**：handler 直接取 `Body` 流式写 `.part`（axum 的
    `DefaultBodyLimit` 不约束 `Body` 提取器，上限自己判），超过单文件上限或账号剩余
    存量立刻回 413 并删残件。代价是**请求体没读完就回包、连接随即关闭**——客户端会
    看到发送中断：urllib 只抛 Broken pipe、读不到那个 413，冒烟脚本因此用
    `http.client`（发送失败后再 `getresponse()` 取早到的响应）。URLSession 正常收到 413。
  - **`SUM(size)` 在 MySQL 回 DECIMAL，sqlx 按 i64 解不出来**（真库首跑每次上传都 500，
    症状却是客户端的 Broken pipe）：必须 `CAST(COALESCE(SUM(size), 0) AS SIGNED)`，
    `sync_service` / `demo_service` 一直这么写，新代码照抄。
  - 路径参数只认 32 位小写十六进制（uuid simple），**绝不拿用户输入拼路径**；未配对的
    设备 403、空体 / 非法 id / 超长 meta / 非法收件方 422；按账号隔离（别人的 id 一律 404）。
  - **收件方是服务器记的一列**（`to=desktop|controller`，缺省 desktop），列表按它过滤：
    两个方向共用同一张表，Mac 补投时只认给自己的——否则自己上传给手机的产物会被当成
    "手机发来的文件"再落地一遍。方向不放进密文 meta 里让客户端下载后再判，就是为了
    列表侧能直接过滤。
  - 冒烟 `tools/api-remote-blob-smoke.py`（30 步，集群测试库 + 临时目录：落盘字节原样、
    库里无文件名 / 内容列、下载一致、隔离、单文件与存量 413、方向过滤、删除、过期与清扫）。
  - **Mac 端接收**（`RemoteControlStore` 的「文件中转」小节 + 纯逻辑 `RemoteBlobTransfer`，
    harness 有 50 项）：帧 `t:"file"`（清单平铺在顶层）→ 串行队列下载 → AES-GCM 解密 →
    与清单核对（GCM 管完整性，清单管"发送方有没有写错"）→ 落
    `workspace/RemoteUploads/<时间戳>-<名>` → 会话备注 → `file-saved` 回执 → DELETE。
    **失败分两类**：解不开 / 对不上 / 声称超限 / 服务器上已没了 = 永久（记进
    `remote.receivedBlobIDs`、让服务器删、回执 `file-error`）；网络与令牌问题 = 不记不回执，
    留给补投（回执了手机会显示失败，其实随后就成）。补投 30 秒一轮、只认 `to=desktop`、
    清单解不开的直接删；帧触发与补投排同一条队（`blobActiveIDs` + 已处理集去重，
    重放同一帧不重复落地）。
  - E2E `tests/remote-blob-e2e.py`（28 步，`bash tests/run-targeted.sh remote-blob`）：
    脚本当手机，加密走 `tools/remote-blob-fixture.swift`——**独立实现线格式、不引用 app
    代码**，Mac 能与它互通才算两头一致。桥 `GET /remote/blobs`（队列 / 已处理 / 最近落地）、
    `POST /remote/blobs/poll`（立刻补投一轮）、`/remote/status` 多了 `deviceID`。
    两个踩过的：配对码是**异步签发**的，`/remote/pair` 后要轮询 `/remote/status` 等它出现；
    查库助手把密码放进 `MYSQL_PWD` 而不是命令行——subprocess 的超时异常会把整条命令
    （含密码）带进报错输出（三个脚本的助手都已改）。
  - **整份产物下发（v0.8.93 补强）**：手机"保存到手机"发 `artifactFile`（`{t, text:
    path}`）→ Mac 按与预览同一套校验（产物索引里的文件或文件夹产物的直接子项；文件夹拒绝）
    读文件 → 会话密钥加密 → blob（`to=controller`）→ 回帧带 `blob`/`sha256`/`mime`/名字；
    iOS 下载解密校验后落临时文件，交给系统分享/存储面板。上限沿用单帧之外的 blob 上限
    （`maxOutgoingBytes`＝100MB 减 28 字节）。调试钩子对 `artifactFile` 与 `artifactPreview`
    一样**等待**异步回帧。
  - **大负载与帧预算（v0.8.93 件 1）**：中转单帧硬顶 32KB（payload 是 E2E 密文的
    base64，`RemoteBlobTransfer.encryptedPayloadLength` 换算），此前 `artifactRead` 把
    ≤10MB PDF / ≤5MB 图片整份塞一帧、超限被拒只有一行 debug 日志，手机上表现为
    "转圈到超时"。现状：`sendArtifactContent` 的图片 / PDF 与 >8KB 文本都经 blob
    （回帧带 `blob` / `sha256` / `mime`，iOS 取回解密校验后当成内联内容交给视图）；
    `sendInnerRaw` 有**护栏**——超限的帧 fault 日志点名类型（同类每小时一条）并回一条
    `error` 帧，不再静默。桥 `POST /remote/send-inner`（真发一帧）用来验护栏。
    E2E `tests/remote-preview-e2e.py` 40 步含 236KB PDF / 1.3MB PNG / 62KB 文本经
    dispatch + blob 取回 SHA 一致、40KB 帧被拦下并回错。
  - **产物预览（v0.8.92 件 4）**：帧 `artifactPreview`（`{t, text: path}`）→ 回帧带预览类型；
    **有体积的东西都走 blob**（帧上限 32KB）：音视频用 ffmpeg 切 ≤60 秒、高度 ≤720 的
    H.264/AAC 片段（`scale=-2:'min(ih,720)'`；音频只留音轨），**没有 ffmpeg 时视频退回首帧**
    （AVAssetImageGenerator）、音频没有预览；文件夹回**直接子项**清单（40 条上限，按词法
    校验不许 `..`、不跨层），Office 用 textutil（xlsx 走 SpreadsheetReader）抽文并按 UTF-8
    字节截到 10KB（帧里两层 base64 ≈ ×1.88）。目标必须是产物索引里的条目或文件夹产物的
    **直接子项**（`RemoteArtifactPreview.resolve`）。纯逻辑在 `RemoteArtifactPreview`
    （harness 52 项），IO 在 `RemoteArtifactPreviewBuilder`（分离任务里跑 Process）。
    桥 `POST /artifacts/register`（E2E 夹具）、`/remote/dispatch` 对 `artifactPreview`
    **等待**异步回帧（与 doctor 同类）；`tools/launch-hermetic.sh --arg --no-ffmpeg` 可模拟
    没装 ffmpeg。E2E `tests/remote-preview-e2e.py`（29 步，`bash tests/run-targeted.sh remote-preview`：
    1080p/75 秒视频 → 片段 ≤60 秒、高度 720，手机取回 SHA-256 一致，docx/xlsx 抽文命中，
    文件夹子项可预览、孙辈与索引外被拒，`--no-ffmpeg` 阶段视频回首帧）。**踩过的**：
    Mac 上传 blob 时清单的 base64 也要 percent-encode（iOS 端做了、Mac 端漏了，查询参数里的
    `+ / =` 会让上传失败）。**未实测**：真机上的播放与保存、100MB 级产物。
  - **iOS 端**（`RemoteClient.sendFile` / `RemoteCrypto.seal` / `API.sendRaw` / `ChatView`
    的文档选择器）：**偏离计划**——文档不分大小一律走 blob。经帧通道的话 Mac 会按
    `photo-*` 落盘并写"Phone sent a photo… Use lookImage"的备注，措辞不对；帧通道继续
    只管压缩图片。手机端上限 50MB（整份读进内存加密再上传，峰值约三倍；服务端是
    100MB）。不要求 Mac 在线（`sendPhoto` 要求在线，是因为分片帧没有补投）。清单的
    base64 进查询参数必须转义；MIME 用 `UTType(filenameExtension:)`（`URL.contentType`
    在这套 SDK 下类型检查报"没有这个成员"）。本地追加的回显会被下一帧快照整体替换
    ——发图的回显同样如此，既有行为。iOS 的 `RemoteCrypto.swift` 进 harness
    （只依赖 Foundation + CryptoKit），有 4 项与 Mac 端互通的断言。
  - **iOS 构建口径**：`xcodebuild -project apps/ios/DesireRemote.xcodeproj -scheme
    DesireRemote -sdk iphonesimulator -configuration Debug -derivedDataPath <临时目录> build`
    带同样的 adhoc 签名覆盖；**首次解析 `MarkdownUI`（GitHub）必须带系统代理的环境变量**
    （`https_proxy=http://127.0.0.1:10809` 等），否则卡在 Resolve Package Graph 一步不报错
    ——`xcodebuild -list` 与 `xcrun simctl list` 同样会卡，别据此判"模拟器服务坏了"。
- **部署体系（2026-09-25，照 trove 搬）**：`docker/Dockerfile.api|Dockerfile.migrate`
  + `.dockerignore`（上下文最小化：Swift 应用目录/构建产物/秘密文件一律不进构建层）+
  `scripts/build-api.sh|build-migrate.sh|push.sh|run.sh|migrate.sh`。**部署顺序铁律**：
  先 build-migrate → 一次性容器跑迁移（`run.sh migrate --env-file`）→ 再 build/run api；
  改迁移只需重建 migrate 镜像。prod 下 api 不自动跑迁移（`DESIRE_MIGRATE_ON_START`
  可覆盖）。多架构构建的 cache mount 按架构分 id + sharing=locked（并发 cargo 互踩
  是 trove 踩过的）。镜像仓默认 `registry.cn-shenzhen.aliyuncs.com/pura`，tag 推
  latest + commit 短 hash。清单与 env 表见 `scripts/README.md`。客户端对接：
  生产必须 HTTPS（ATS），地址在设置 → Sync 可改。
- **白板图片跨设备（2026-12-05，v0.8.93 件 2）**：白板域（第九域）此前把 image 块剥成
  占位符 `__unsynced-image__`——图片只在创建它的那台设备上有。现状：图片块经**账号级
  blob**（`to=sync`；服务端放行 `sync` 收件方**不需要配对**，鉴权只有"同账号"）同步，
  载荷里是 `__blob:<id>:<sha256>:<mime>` + `images` 清单；另一台设备 apply 后由
  `fillWhiteboardImages` 下载 → 解密（**同步主密钥**派生的白板域 blob 密钥，purpose
  "blob"——与远程会话密钥是两套）→ 校验 → `WhiteboardStore.attachImage` 回填
  （**不盖 updatedTimes**，否则补图会盖过远端、两设备每轮互推）。单图 ≤2MB、每板
  ≤4 张（超出仍用旧占位符，日志点名）；blob 7 天过期 → 过期后保持占位符、不破坏板。
  缓存按 **sha256** 记 blob 引用（内存态，重启后按需重传）；补回来的图也要进缓存，
  否则下一轮会重复上传。E2E `tests/whiteboard-image-e2e.py`（12 步，两台顺序实例；
  **共享隔离偏好域 ⇒ 第二台要先 `/sync/cursors/reset`**，否则继承第一台的游标拉不到东西）。
- **客户端墓碑清理（2026-12-05，v0.8.93 件 3）**：`SyncRetention.prune` 统一
  **90 天 + 每域 2000 条**双上限（纯逻辑，harness 16 项）。各 Store（密码 / 支付卡 /
  书签 / 快速拨号 / 阅读列表 / 工作区 / 白板 / 摘录 / 记忆 / 剪贴板 / 任务 / 技能删除
  清单）在**加载时**裁剪——服务端墓碑由 `sync_gc` 按游标 + 30 天宽限清理，客户端此前
  只增不减。History 在 0.6.8 自带上限（不动）；档案 / 引擎墓碑本就有 180 天时限。
  **已知窗口**：某设备 90 天没上线且删除尚未上推——裁剪后那条删除不会重推，别的设备
  可能把条目带回来；30 天服务端宽限 + 90 天客户端口径把这个窗口压到极小（类注释与
  设置页说明写了这一点）。新增同步域照这个口径接 `prune`，别再各自造上限。
- **同步类目开关（2026-09-25）**：用户可在设置 → Sync 按域开关（`enabledDomains`，
  UserDefaults `sync.enabled.<域>`，缺省全开）。语义：关 = 跳过该域 push/pull，
  **游标保留**（重开后自动补齐关闭期间增量），服务端数据不删；各 Store 的盖戳/
  tombstone 不受开关影响（关期间的本地删改在重开后照常上推）。桥 `POST /sync/domain`
  切换、`/sync/status` 的 `enabled` 字段可查。
- **坑**：2026-09-24 遇到 rustup stable 工具链损坏（bin 下 `cargo`/`rustc` 丢失但
  `rustup component add` 报 "up to date"）——修法
  `rustup toolchain uninstall stable && rustup toolchain install stable`；复发同法。

- **禁止修改 /Applications/Desire.app（2026-10-01 用户暴怒级立规）**：**/Applications 里的
  Desire.app 是用户自己升级管理的——绝对禁止 rm/cp/覆盖/xattr/移动等任何写操作**（哪怕"备份了
  会恢复"也不行——用户升级后的新版本会被旧备份覆盖）。E2E 测试一律用**独立进程跑构建产物**
  （`open <DerivedData 或 /tmp 构建路径> --args --automation`），需要 /Applications 前置条件的功能
  （自更新 canSelfUpdate）= 临时目录构建 + 隔离环境，或明确不测该分支。读取/查询版本号允许。
- **测试数据清理铁律（2026-09-25 差点误删事故后立规）**：① **禁止无条件 `DELETE FROM users`**
  ——清理必须带测试标记（`WHERE username LIKE 'smoke\_%' OR ...`），且只在本地 dev 库执行；
  ② **对 app 做 E2E 前必须先把服务器地址钉回本地**（`POST /sync/server {"baseURL":"http://127.0.0.1:18090"}`），
  跑完恢复——否则桥驱动的注册/同步会落到 app 当前指向的生产服务器（本次验证码 E2E 的
  sync_e2e 测试号即可能已泄漏到生产，待用户核对清理）；③ 同理 `/sync/now`、`/sync/register`
  等桥端点全部跟随 app 当前服务器地址，别当本地专用。

## 端点扩展模式

新自动化能力 = AutomationServer.route 加 case + 一个 static 实现，
数据源用 `TabSessionCoordinator.shared.activeTabManager`（活动窗口）
或 `AgentScheduler.shared.deliveryTarget`（活 Agent 会话）/ 各 Store
的 `.live` 弱注册（如 DownloadStore.live）。读写分离：查询用新实例
读盘即可，写操作必须走 UI 持有的同一实例。
