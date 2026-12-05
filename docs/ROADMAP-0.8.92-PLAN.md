# v0.8.92 规划稿（2026-12-05）—— 接得上 · 防得住 · 测得动

> **主题叙事**：0.8.91 把"页面 → 素材 → 成片"接上了；这版把"设备之间"接上。同步引擎
> 已经有 16 个域、三端白名单一致、全部端到端加密，但最该跨设备的几样东西**都不在里面**
> ——密码、支付卡、技能、自定义搜索引擎、模型档案。手机端只能传图片、必须 Mac 在线、
> 24KB 分片挤在帧通道里；做出来的视频在手机上只能看到一句"请在 Mac 上打开"。
> 另一头是两笔欠账：Safe Browsing 自 0.8.82 起连续评估、0.8.91 已出决策（B 案），
> 本版落地；回归基建在 2026-12-05 暴露了一串问题——套件必须占着前台、全量一轮十几分钟、
> 三个脚本会连正式版一起杀、六处重启不带 data-dir、桥的十几处输出写进用户主目录。
> 用户当天定调：**默认后台，需要前台就借用、用完归还；按改动做定向检查**。
>
> **规模**：11 件（Track A 四主题 5 + Track B 收口与贯穿 6），五批实施，**基建先行**。
>
> **规划前核实（HEAD `dd5ebca4`，v0.8.91 发版提交）**——以下**已存在，不重做**
> （路径相对 `apps/macos/Desire/`，后端相对 `crates/api/src/`）：
> - **同步引擎**：客户端、`domainAdapters`、服务端各 16 域且集合一致
>   （`Features/Sync/SyncModels.swift:7-37`、`SyncStore.swift:901-923`、
>   `modules/sync/sync_model.rs:16-33`）；全部端到端加密、无明文模式
>   （`SyncStore.swift:877-881,1198-1200`、`SyncCrypto.swift:5-10`）；逐域冲突卡与审计
>   （`SyncStore.swift:1005-1049`）；服务端能力门控（`SyncStore.swift:1231-1242`）。
> - **远程通道**：配对码 / 二维码登录 / 设备列表与吊销 / WS + 拉取兜底 / ack 与收件箱
>   清理；手机可遥控 Mac 的 Agent 并切换活动模型档案；手机传图片、文本 / 图片 / PDF
>   产物预览；本地通知（带批准 / 拒绝动作）与 App Intents。
> - **后端**：axum + sqlx 的 API、`desire-migrate`、`/health`、运行时环境变量覆盖
>   （服务器地址可在设置页或经桥 `POST /sync/server` 改，不必重新构建）。
> - **测试**：`tests/run.sh` 覆盖 SyncModels / SyncCrypto / SyncMerge 等；`sync-conflict-e2e.py`
>   （双设备冲突，仅书签域）、`remote-batch4-e2e.py`、`api-db-e2e.py` 均为手工跑。
>
> **口径纪律**：同步类断言一律**直接查库 + 两端对照**（不只看桥的回显），并断言库里
> 只有密文；blob 类断言从**产物文件**读（SHA-256 一致）；iOS 侧没有测试 target，
> 只能靠 CI 构建检查 + 人工目测，如实写；每件自带定向检查并登记进
> `tests/targeted.json`（件 8），不靠全量。

## 存量收口（审计实锤，2026-12-05）

| # | 缺口 | 证据 | 影响 |
|---|------|------|------|
| S1 | **密码、支付卡不跨设备** | 密码只在本地钥匙串 + 手动导出导入（`Features/Password/PasswordStore.swift:417-445`、`:280-328`）；支付卡号在钥匙串、元数据在 DiskStore（`Features/FormAutofill/PaymentCardStore.swift:6,43`），无同步、无导出 | 换机 / 双机要手工搬 |
| S2 | **技能、自定义搜索引擎、模型档案不跨设备** | 技能是本地目录（`Features/Agent/SkillStore.swift:294-297`）；`agent_prefs` 域只有一条 `system-prompt` 记录（`SyncModels.swift:274-280`、`SyncStore.swift:2116-2145`）；自定义引擎被同步白名单显式排除（`SettingsSync.swift:6-7,20`）；模型档案在本地 `aiProfiles`（`AIProviderProfile.swift:11-42`） | 每台机器重配一遍 |
| S3 | **手机只能传图片** | `PhotosPicker(matching: .images)`、最多 3 张（`apps/ios/DesireRemote/Views/ChatView.swift:415-416`）；24,000 字节 base64 分片（`RemoteClient.swift:1415-1429`），服务端帧上限 32KB、每分钟 240 帧（`modules/remote/remote_controller.rs:276-285`）；Mac 必须在线（`RemoteClient.swift:1411`）；`crates/` 无任何对象存储 | 文档 / 压缩包 / 大图传不了 |
| S4 | **iOS 产物预览只到文本 / 图片 / PDF** | 视频 / 音频 / 压缩包 / docx 一律"请在 Mac 上查看"（`Views/ArtifactsView.swift:195-196`），其它二进制"暂不支持预览"（`:218`）；文件夹产物没有预览（`:124,176`） | 讲解视频在手机上打不开 |
| S5 | **后端没有本地开发栈** | 无 compose / Makefile；本地 MySQL / Redis 的建法不在仓库（`docs/OPS-SYNC-DEPLOY.md:69-70`）；`scripts/build-api.sh` 只构建；CI 只跑 fmt / test / build，clippy 从未跑过，镜像从未在 CI 构建；迁移目录没打进 `Dockerfile.api`（`:33-36`） | 跨设备的双设备测试没法稳定跑 |
| S6 | **三个脚本会连正式版一起杀** | `session-recovery-e2e.py:91`、`zombie-repro.py:63,229`、`tools/regression.py:156,264` 的 `pkill -9 -x Desire`；六处重启不带 `--data-dir`（`closed-window-restore-e2e.py:104`、`multi-window-restore-e2e.py:93`、`session-recovery-e2e.py:93`、`zombie-repro.py:67`、`regression.py:158`、`tools/crash-restore-probe.sh:13`） | 用户开着正式版时跑测试 = 数据事故 |
| S7 | **守卫与脚本按应用名字寻址** | `guard_single_dev_instance` 用 `pgrep -x Desire` 把正式版也算进去（`tests/e2e_guard.py:19,31`）；10 处 `tell application "Desire"`（`release-smoke.py:205,528`、`closed-window-restore-e2e.py:82,94`、`multi-window-restore-e2e.py:82,107`、`imagepro-e2e.py:82`、`agent-eval.py:3995`、`e2e_lib/activation.py:51`、`tools/launch-hermetic.sh:86`） | 正式版与 Debug 并存时目标有歧义 |
| S8 | **套件必须占着前台** | 约 40 处 `isActive` 闸 + 5 个调用方的 `--activate`；应用内 27 处 `NSApp.activate`；CommandBus 消费守卫要求 key 窗口。12-05 实测：未激活实例上导航 / JS / 新标签 / 截图 / 合成输入都即时可用（AGENTS.md「后台实例浏览器端点失效」在当前构建不复现），真正的依赖只有"新窗口成为 key 窗口"和"页面被遮挡后 rAF 停摆" | 用户在用机器时跑不了 |
| S9 | **全量耗时、几乎没有子集** | `execution-e2e.py` 约 15 分钟、33 个 MUSCLE 块只有 5 个粗粒度 `--section`；其余批套件不支持子集 | 改一行也要等全量 |
| S10 | **桥的输出写进用户主目录** | `AutomationServer.swift:6345`（`~/desire_automation.png`）、`:5796`（整页 PDF 默认路径，路由把 `dir` 丢了）、`:5906`、`:6737`、`:7363`、`:7565-7769`（六个面板快照）、`:12215`（记忆导出） | `--data-dir` 管不到 |
| S11 | **perf-probe 只有 Debug 口径** | 基线 `tests/perf-baseline.json` 按 Release 标定，脚本写死启动 Debug 产物（`tests/perf-probe.py:68`、`tools/launch-hermetic.sh:57`） | `--strict` 从来没法按文档用 |
| S12 | **三条欠账未定性** | E11、E67（`ROADMAP-0.8.91-PLAN.md` 未能验证）；MUSCLE4 提醒完成两项（同上，12-05） | 悬而未决 |
| S13 | **文档过期** | `AGENTS.md:1446-1447`（默认服务器地址写错）、`AGENTS.md:362`（后台端点结论）、`AGENTS.md:1721`（"共用 bundle id"）、`scripts/README.md:115`（Rust 镜像版本）、`modules/sync/sync_controller.rs:58`（OpenAPI 只写 5 个域） | 误导排查与审计 |

## Track A — 四主题（5 件）

**1. 密码与支付卡同步**（S1，P0，旗舰 1/4 · ③ 融合）
- **增量**：
  - 新增两个域 `passwords`、`payment_cards`：客户端枚举 + 适配器 + 服务端白名单与建表
    （迁移 `0023`，沿既有域的做法）。一条记录 = 一条密码 / 卡片，卡号随记录走、仍在
    密文内；合并 = 记录级 LWW + 墓碑（同 history 域），不做冲突卡。
  - **默认关**，逐设备打开；打开时一次性说明"凭据将用账号密码派生的密钥加密后经服务器
    中转"（同步密钥是密码托管的，`SyncStore.swift:614-637`）。
  - iOS 不读（维持 iOS 账号只读的设计，`AGENTS.md:1250-1252`）；本件只做 Mac ↔ Mac。
    自动填充、泄露检查读同一份本地库，同步落库后无需额外动作。
- **验收**：harness 覆盖记录合并 / 墓碑 / 编解码往返；`sync-conflict-e2e.py` 参数化成三域
  （bookmarks / passwords / payment_cards）：A 新增 → B 出现 → A 删除 → B 消失 → 两端各改
  同一条 → 收敛且审计可见；直接查库断言两域只有密文；`password-autofill-e2e.py` 加一条
  "同步落库后表单填充仍可用"。

**2. 技能与模型档案同步**（S2，P1，旗舰 2/4 · ② Agent 基础）
- **增量**：
  - 新域 `agent_skills`：一个技能文件一条记录（相对路径 + 内容 + 时间），默认关。
  - `agent_prefs` 域加两类记录：`search-engines`（自定义搜索引擎）与 `model-profiles`
    （`AIProviderProfile` 的端点 / 模型 / 模型清单 / 上下文窗口 / 显示名）。**Key 永不出
    本机**；档案里的"额外请求头"可能夹带密钥，**整个字段不同步**。
- **验收**：harness——记录编解码往返 + **无密钥断言**（把本机钥匙串里全部 AI Key 的值
  当禁用串，扫描编码后的记录）；`sync-conflict-e2e.py` 加 `agent_skills` 域；桥验证：
  A 端建技能 → B 端 `/agent/skills` 出现且技能加载命中；A 端改档案 → B 端 `/ai/profiles`
  出现且 `hasAPIKey == false`。

**3. 手机传任意文件给 Agent**（S3，P0，旗舰 3/4 · ④ 替人干活 · 依赖件 10）
- **增量**：
  - 后端 blob 端点（上传得 id、Mac 拉取），落服务器本地卷：限额 100MB、7 天过期、按账号
    隔离，迁移 `0024`。内容沿远程会话密钥端到端加密（`RemoteCrypto.swift:4-5`），服务器
    只见密文与大小。
  - iOS 加文档选择器（任意类型）；≤1MB 仍走现有帧通道，更大的走 blob。
  - Mac 收到通知后拉取、解密、落 `workspace/RemoteUploads/`（现有目录，
    `RemoteControlStore.swift:2449-2451`）；**Mac 离线时文件留在服务器，上线后补投**。
- **验收**：`tests/remote-blob-e2e.py`（本地后端栈上跑）：模拟手机端上传 5MB → Mac 工作区
  出现、SHA-256 一致；离线再上线补投成功；库与磁盘抽样为密文；超限 413；过期清理；
  harness 覆盖分片与加密纯逻辑。

**4. iOS 产物预览**（S4，P1，旗舰 4/4 · 依赖件 3 的 blob 通道）
- **增量**：视频 / 音频由 Mac 按需生成 ≤60 秒、≤720p 的预览片段 + 一张缩略图（有 ffmpeg
  才转码，没有就只给缩略图帧），经 blob 通道送到手机；文件夹产物（如讲解视频文件夹）
  可展开、逐个文件预览；docx / xlsx 抽取文本预览（复用 Mac 端已有的 Office 取文）。
  iOS 工程进 CI 做一次模拟器构建（现在只构建 macOS scheme，iOS 编译错误无人发现）。
- **验收**：harness——产物分类 → 预览类型的纯逻辑；`remote-batch4-e2e.py` 加节：
  mp4 / 文件夹 / docx 三类产物的帧里带预览类型与大小；iOS 界面人工目测。

**5. Safe Browsing（B 案）**（P0 · ① 浏览器基础）
- **现状依据**：`docs/SAFEBROWSING-DECISION.md`（结论、验收口径 §6、不做 §7）；全仓零实现；
  没有 Public Suffix 列表、没有"注册域"工具函数（决策稿 §5）。
- **增量**：`PhishingListStore`（下载 / 校验 / 24 小时更新 / 7 天过期；调度照 `FilterListStore`
  的 `sourceURL` / `lastUpdated` / `updateIfNeeded()`，**不进 WebKit 编译管线**）；
  `RegisteredDomain`（随包带 Public Suffix 列表）；导航决策点查表（与 beforeunload 探针
  同处，只拦主框架）；警告页三动作（返回 / 继续访问本站 7 天 / 报告误判）；设置开关默认关 +
  开启时说明；`/diag/health` 报 `safeBrowsing` 状态；桥 `/safebrowsing`（状态 / 刷新 /
  注入 fixture 名单）。名单源：只有 PhishTank（需免费注册的 key，设置页填写；FAQ 明确允许
  商用与非商用）。原计划的 OpenPhish 社区源因条款仅限个人 / 非商业、而 Desire 是商业项目，
  已移除（决策稿 §10）。
- **验收**：决策稿 §6 五条；harness——域名规范化（大小写、尾点、端口、IDN、子域、PSL
  边界）、白名单合并、过期判定；`tests/safebrowsing-e2e.py`；perf-probe 的导航守卫不回退。

## Track B — 收口与贯穿（6 件）

**6. 回归基建 · 实例身份与安全边界**（S6/S7，P0）
- **增量**：
  - `tests/e2e_lib/activation.py` 收口成唯一入口：按桥端口找开发实例 → 路径激活 / 桥退出；
    10 处按名字的 AppleScript 与启动器的 `--activate` 全部改走它。
  - `guard_single_dev_instance` 只数开发实例（bundle 路径在 DerivedData 下，或 bundle id 为
    `me.siwi.Desire.debug`）；正式版在跑不再拒绝。
  - 清掉三处 `pkill -9 -x Desire`，改按 data-dir 或 DerivedData 路径；六处重启补 `--data-dir`；
    更正三处"共用 bundle id"的过期注释。
- **验收**：正式版开着时跑 `release-smoke.py` 全绿，且正式版进程 PID 前后不变；
  `application "Desire"` 与 `pkill -9 -x Desire` 全仓零命中（check 脚本进 `tests/run.sh`）。

**7. 回归基建 · 借用-归还焦点（默认后台）+ 无头档**（S8，P0）
- **增量**：
  - 桥 `POST /app/focus`：`borrow`（记下当前前台应用并激活自己）/ `release`（把前台还给
    记下的应用）；`/state.focus` 报告是否正持有。
  - 套件不再全程激活：启动器默认不 `--activate`，"已激活"的闸改成"主窗就绪"（tabs ≥ 1）；
    按审计分类，只有真需要前台的步骤（新窗口成为 key、屏上像素）用 `with_foreground()`
    包住，退出时归还（`atexit`）。应用自身的 27 处 activate：在用例边界归还，不做方法替换。
  - **无头档（可选）**：独立启动参数（**不跟 `--automation` 走**——用户自己就是用它开桥的）：
    窗口挪到屏幕外、页面不因离屏被判 hidden。已知坑：AppKit 会把屏外窗口拉回屏内；
    需要 WebKit 的私有开关 `_setWindowOcclusionDetectionEnabled:`（先问 `responds`，不认就
    不装）。不成立则只交借用-归还。
- **验收**：用户正常使用机器时，190 的非前台节、capture-e2e、agent-eval 的非浏览器用例
  通过；每次借用的时长落日志；无头档下白板 / 讲解视频等依赖 rAF 的用例通过。
  原则（用户 12-05 定）：需要占用就占用、用完释放，不要求完全不影响用户。

**8. 回归基建 · 按改动定向**（S9，P1）
- **增量**：`tests/targeted.json`——"改动面 → 检查"登记表（例：`contextmenu →
  capture-e2e.py contextmenu`、`downloads → execution-e2e --muscle M17`、`hover →
  perf-probe.py`、`whiteboard → agent-eval --only E70`）+ `tests/run-targeted.sh <area…>`；
  `execution-e2e.py` 支持按 MUSCLE 块选择；批套件补 `--only`。发版矩阵改为：
  `run.sh` + `release-smoke.py` + 当版登记的定向检查，全量只在用户点名时跑。
- **验收**：改一处只跑对应检查、单次 ≤2 分钟；登记表引用的套件与节都存在（check 脚本进
  `tests/run.sh`）；AGENTS.md 的发版矩阵一节同步。

**9. 桥输出不落主目录 + perf-probe 的 Release 口径**（S10/S11，P2）
- **增量**：封闭实例下 `AutomationServer.swift` 的 13 处写死主目录的输出统一落
  `StorageRoot.directory`（沿 `1fe54155` 的做法），非封闭不变；`perf-probe.py` 可选 Release
  产物，`--strict` 只在 Release 口径生效。
- **验收**：封闭实例跑完 capture-e2e / release-smoke / 密码面板快照后 `~/desire_*` 无新文件；
  `perf-probe --release --strict` 通过。

**10. 后端本地开发栈**（S5，P1 · 件 3 的前置）
- **增量**：`docker/compose.yml`（MySQL 8 + Redis + 迁移一次性容器 + API）与
  `scripts/dev-stack.sh up|down|reset`；提交的环境样例与 API 实际加载的 `.env` 规则对齐；
  `Dockerfile.api` 把迁移目录打进镜像；`build-api.sh` 前置 fmt + clippy + test；CI 的 Rust job
  加 MySQL 服务——空库跑全部迁移 → `tests/api-db-e2e.py`，并加 clippy 与镜像构建（不推送）。
- **验收**：清空状态下一句 `up` 后 `/health` 200；`api-db-e2e.py`、`sync-conflict-e2e.py` 在
  本地栈上通过并进 CI；CI 日志可见 22 个迁移全部应用。

**11. 欠账复测、文档更正与可发现性**（S12/S13，贯穿）
- **欠账**：E11、E67、MUSCLE4 提醒完成——各定向复测两次定性（件 8 之后按登记表跑）。
- **文档**：S13 五处。
- **可发现性**：What's New v0.8.92；两个新同步域的开关进设置页同步清单。
- **目测清单顺延**：0.8.90 欠的五个面 + 0.8.91 的面（见 `ROADMAP-0.8.91-PLAN.md` 未能验证）
  + 本版新面（警告页、同步开关、iOS 预览）。

## 不做（本版）

- **iOS 读同步数据**（维持账号只读的设计）；**APNs / Widget**（触发：后台推送有真实场景
  且后端就绪）。
- **Google Safe Browsing**（A 案）：v0.8.93 之后可做"可选增强"，须走 Update API；恶意软件
  名单不做。
- 对话跨设备同步（既定）、DevTools 2.0（候选池，先 spike WKWebView 调试接口）、语音转文字
  spike、跨应用滚动拼接、分块渲染（触发条件未到）。

## v0.8.93 候选池

- DevTools 2.0（Sources 调试器 / Timeline / Storage Audit）。
- APNs 与 Widget：Mac 上的定时任务、长任务完成推到手机通知中心。
- 应用内更新差量化（当前全量 zip）。
- 分块渲染：拿到 200MP 的应用内内存剖析、且确认快照 / 合成是大头时再 spike。

## 批次

1. **基建先行**（件 6、8、9、10）：解锁"正式版开着也能测""按改动跑""本地后端"。
2. 件 7（借用-归还；无头档放批尾，不成立则只交归还）+ 件 11 的欠账复测。
3. 件 5 Safe Browsing（Public Suffix 与注册域先行）。
4. 件 1、2 同步域（迁移 `0023`）。
5. 件 3、4（blob 与 iOS 预览，迁移 `0024`）+ iOS 构建进 CI。

件 11 贯穿。每批结束做一次独立干净构建 + harness，按件提交。

## 风险

- **blob 是新的服务器存储面**（磁盘、备份、清理）：限额 / 过期 / 按账号隔离是硬要求。
- **凭据同步的安全责任**：同步密钥由账号密码托管，开启时必须把这一点说明白。
- **名单源许可**：PhishTank FAQ 明确允许商用与非商用（12-05 核到原文）；OpenPhish 仅限
  非商业，已移除（决策稿 §10）。
- **借用焦点时的输入体验**：用户正在输入时被借走；无头档依赖私有接口，不成立就不做。
- **iOS 没有测试 target**：只能靠 CI 构建检查 + 人工目测。

## 闸门（发版前）

- 每件的定向检查全绿并已登记进 `tests/targeted.json`；harness；Release clean 零警告。
- 发版矩阵 = `run.sh` + `release-smoke.py` + 当版定向检查；全量只在用户点名时跑。
- CHANGELOG 只走 `scripts/changelog.py`；发版只在用户说"发"时触发；目测清单随发版说明交付。

## 实施记录（2026-12-05 起，分支 `feat/v0.8.92`，只提交未推送）

用户 2026-12-05 审定："本版做"（含件 3、4 的服务器文件存储面）。每件独立验证、独立提交；
验证只跑与改动相关的检查（件 8 落地后登记进 `tests/targeted.json`），不跑全量。

| 件 | 提交 | 验证 |
|---|---|---|
| 规划稿 | `6f092a59` | 三块只读审计（跨设备 / 后端栈 / 测试基建） |
| 6 只认开发实例 | `test-infra: address only the dev instance` | 静态：`tests/check-instance-targeting.py` 零命中、17 个脚本语法通过；实例上：寻址与守卫 10/10（含"桥开在正式版上 → 拒绝""两个开发实例 → 拒绝"的分支）、按路径激活后 `isActive=true`、`release-smoke.py --quit` 39/39 且经桥退出后进程消失。**未实测**：正式版同时开着时跑套件（当时正式版没开，只验证了分类逻辑）。`zombie-repro.py`、`tools/regression.py`、`tools/crash-restore-probe.sh`、`tools/soak.py` 四个旧脚本只做了语法检查，没有实跑 |
| 8 按改动定向 | `test-infra: targeted checks` | 静态：`tests/check-targeted.py` 14 个改动面引用全有效，故意写错 7 处（不存在的脚本 / 节 / 块 / 用例号、非法 instance、非法 timeout）全部被拦；`tests/run.sh` 4585/0。实跑：`bash tests/run-targeted.sh contextmenu reminders` 全新实例起 → 45 秒跑完 → 经桥退出、临时目录与隔离偏好域清空；跑前跑后真实偏好指纹、活动档案、钥匙串条目数与 `app-secrets-v1` cdat 均未变。**顺带定性了 190 遗留的两条 ✗**（"提醒完成闭环"）：不是产品问题——`completeReminder` 命中多条就一条都不完成，而测试的提醒标题每轮固定，一次中途失败留下的同名项让之后每轮级联失败（实测 4 条同名残留）；标题改为每轮唯一后缀后 `--muscle 3,4` 42/42。第一次为什么会留下残留没有复现（最可能是新 bundle id 的首次提醒授权弹窗，未证实）。**未实测**：登记表里其余改动面（tools / capture / E67–E71 / windows / videopro）只是引用校验通过，没有逐个跑 |
| 9 桥输出 + perf-probe 口径 | `fix: hermetic bridge outputs and Release perf probe` | Debug 与 Release 各构建一次零警告（均为增量构建：Debug 只对改动文件下结论，Release 是整模块重编）。桥输出：后台封闭实例上整页 PDF / `/screenshot` / 面板快照 / 记忆导出都落 `<dataDir>/Automation/`，跑完主目录 `~/desire_*` 为 0；主目录里 01:29 那个来源不明的 `desire_fullpage.pdf` 由源码确认是桥写的 fixture 页（内容 `band 0 | band 1`），已删。perf-probe：默认 Release 口径 **7/7**（首窗 231ms / 审计 429ms，预算 700ms；41 标签恢复 42ms；懒建意外建 0）。**首次在安装版开着时跑同 bundle id 的 Release 测试实例**：封闭四项成立、真实偏好里活动档案与钥匙串未变；但测试实例退出后前台自动切回安装版，1.8 秒后安装版经"退出"菜单动作退出（用户输入，见 AGENTS.md 条目）。**偏离计划**：`perf-probe --release --strict` 写成了默认即 Release 口径（`--config debug` 只 WARN），`--strict` 参数取消。**未实测**：`release` 与 `capture` 两个改动面在封闭实例上的整轮（改用上面的单端点验证 + 后台实例，避免再占前台） |
| 10 后端本地开发栈 | `build(backend): local dev stack, clippy gate, CI with MySQL and images` | 静态：compose 与 ci.yml 的 YAML 解析通过、脚本 `bash -n`、没有 docker 的机器上 `dev-stack.sh` 的提示路径实跑。Rust：`fmt` 干净、`clippy -D warnings` 0——存量 17 条 lint（clippy 此前从未跑过），14 条机械修掉（嵌套 if / 多余引用 / 文档缩进 / 复杂类型别名 / 撞名方法改 `parse` / 打印字面量），3 条带理由豁免（axum `Response` 作 Err ×2、8 参数的连接处理函数）；`cargo test` 29/29、`cargo build` 通过。**未实测**：本机没有 docker compose（Apple `container` CLI 装了但系统服务未启动、没有 compose 子命令）——`up` / `reset`、迁移计数、`api-db-e2e.py` 与 `sync-conflict-e2e.py` 在本地栈上通过、`Dockerfile.api` 的改动都只做了静态核对；CI 的 rust job（MySQL 服务 / 迁移计数 / DB 级 E2E）与 image job（构建并试跑两个镜像）要推送后才见分晓。**偏离计划**：默认 compose 只起 MySQL + Redis，迁移与 API 跑宿主机 `cargo run`（增量构建快、能直接调试；"迁移一次性容器 → API 容器"放 `--profile image`）；`sync-conflict-e2e.py` 需要两个 Desire 应用实例，进不了 ubuntu CI，留在本地栈 |
| 11 欠账复测与文档更正 | `docs: …` + `fix(dpp): …` + `test(agent-eval): …`（三笔） | **三条欠账全部定性**。MUSCLE4 提醒完成两条 = 测试级联（见件 8）。**E11 / E67**：解锁后复测照样超时，现场是一张待批的 `pageExtract`——五个本地浏览器用例（E11 / E67 / E69 / E70 / E71）都不自己设访问档，以前接着 190 跑继承了完全访问，`--fresh` 清空偏好域后回到确认档；补 `ensure_full_access()` 后 E67 62/62、E69 61/61、E70 65/65、E71 69/69。E11 随后暴露**产品回归**：`pageExtract` 的结果信封自 `cbf0ad35` 起是 `{items, truncated, …}` 对象，出板解析器只认裸数组，`whiteboard from:"extract"` 一直报"先调用 pageExtract"——`WhiteboardExtract` 改为两种信封都认（harness 新增 7 条），E11 43/43。我一度把超时归因于显示器休眠（05:44 那次确实与锁屏重合），是错的，已在 AGENTS.md 更正。文档五处：后台端点结论改写（未激活但屏幕亮着 → 可跑；显示器休眠 / 锁定 → 不可跑）、同步 OpenAPI 的域清单补全为 16 个；Rust 镜像版本（件 10）、"共用 bundle id"（件 6）已改；"默认服务器地址写错"一条在 AGENTS.md 里已不存在，无需处理 |
| 5 Safe Browsing（B 案） | `feat(safebrowsing): phishing list protection, off by default` | harness 4637/0（新增 52 项：注册域——大小写 / 尾点 / 子域 / `co.uk` / 通配 `*.ck` / 例外 `!www.ck` / 私有域段 / IDN punycode / IP / 单标签；三种名单格式解析与 99% 可解析率、条目下限校验；白名单；判定）。`bash tests/run-targeted.sh safebrowsing` **35/35**（4 秒，不联网）：默认关闭、四态切换、名单内注册域与子域警告、后缀伪装 / 非 http(s) / IP / 本地主机放行、**真实导航在决策点被取消并挂上警告**、继续访问 7 天白名单与移除、过期与缺失不拦。Debug 与 Release 各构建一次零警告；perf-probe Debug 档 7/7，启动与导航守卫数字与改动前一致（首窗 210ms / 审计 402ms / 恢复 45ms）。第一轮 e2e 26/35 抓到一个真 bug："最近更新时间 / 是否有过名单"只在启用的源里取，fixture 名单被判成过期而放行——改为从有效期内的快照取。**偏离决策稿**：见 `SAFEBROWSING-DECISION.md` §9（OpenPhish 社区源地址变更与更严的条款、"报告误判"只放核实得掉的渠道）。**未做**：真实源的一次下载（PhishTank 没在实例里真跑过——e2e 刻意不联网）、设置分区与警告页的目测、Release 口径的 perf-probe。**2026-12-05 定论**：Desire 是商业项目，OpenPhish 预设源移除，PhishTank 是唯一名单源（FAQ 明确允许商用，决策稿 §10）；复测 `bash tests/run-targeted.sh --no-activate safebrowsing` **37/37**、harness 4644/0、Debug 零警告。e2e 的"真实导航"一段改为不抢前台（按后台实例直接试），安装版开着也能跑 |
| 件 10 验收补齐（真库） | `fix(sync): make the garbage collection finish its pruning steps` + `fix(build): name the binary when running desire-api` + `docs(backend): …`（三笔） | 用用户 homelab k8s 集群的 MySQL 8.4.10 / Redis 8.8（专用库 `desire_e2e_092`，用完删）：空库迁移 **22/22**（26 张表）、`tests/api-db-e2e.py` **15/15**、迁移幂等。`tools/api-sync-gc-smoke.py` 第一轮抓到**线上 bug**：真跑 `/sync/gc` 500（`sync_pull_cursors` 没有 `id` 列），v0.8.81 起每轮 GC 在删完各域墓碑后中断，审计修剪 / 游标上限 / 过期游标清理从未执行；修后冒烟 25/25（新增上限与审计修剪 5 条断言——其中一条又抓到我改写语句时的绑定顺序错误）。另一处：`cargo run -q -p desire-api` 缺 `--bin`，`dev-stack.sh up` 与 CI rust job 都会直接失败。**仍未实测**：两个 Docker 镜像的构建与试跑、CI 的 rust / image job（要推送） |
| 1 密码与支付卡同步 | `feat(sync): accept the passwords, payment_cards and agent_skills domains` + `feat(sync): passwords and payment cards sync across devices`（两笔） | **偏离计划**：服务端零迁移（通用表，加域只是白名单；`0023` 留给 blob 那件）。设计上的两处硬约束是做的时候才定下来的：① 秘密只在后台线程预取（`interactive: false` 挡不住系统的授权窗，主线程读钥匙串 = 应用冻住）；② 密码库不进启动路径（取用闭包 + 域打开时才订阅）。读代码时还抓到一个接入前必须堵的口子：冲突标签的兜底规则会把密码明文写进冲突记录——已加专门规则并钉了 harness。harness 4679/0（新增 35 项：身份单射、记录级 LWW / 墓碑 / 同刻删除收敛、墓碑按 HMAC 认领、卡号重算品牌与末四位、信封与 client_id 的线上外观、冲突标签无秘密）。真库双设备 E2E（`tests/sync-conflict-e2e.py --domain passwords,payment_cards`，两个后台封闭实例，不占前台）：passwords **43/43**、payment_cards **39/39**——默认关闭、A 新增 → B 出现且**秘密本体一致** → B 改 → A 采纳 → A 删 → B 消失 → 两端各改同一条 → A 输掉 LWW、冲突记录可见且不含秘密 → 收敛；每个落库点直接查库：条数、墓碑行没有 payload、`client_id` 是 43 字符的 HMAC、payload 是 `{v, ct}`、秘密与明文身份在库里搜不到。书签域的原流程改成后台实例后 17/17。Debug 构建零警告。**未做**：`password-autofill-e2e.py` 的"同步落库后表单填充仍可用"没有做成页面级填充（桥没有触发密码填充的入口）——改用秘密本体一致性断言（B 上读出的密码与 A 写入的相同，走的是填充用的同一条读取路径）；设置页一次性说明的目测；Release 构建与 perf-probe 留到版本收尾 |
| 2 技能与模型档案同步 | `feat(sync): skills, model profiles and custom search engines sync across devices` | harness 4743/0（新增 64 项：相对路径安全判定与符号链接、文本 / 二进制 / BOM 载荷往返、合并计划、档案子集的无密钥断言、按条 LWW、冲突标签）。Debug 全量构建零警告。双设备 E2E 五域 **260/260**（bookmarks 17 / passwords 43 / payment_cards 39 / agent_skills 128 / agent_prefs 33；后台封闭实例，真库只有密文）。**偏离计划**：档案与引擎不是两条"列表记录"，而是在 `agent_prefs` 域里**按条各一条**、复用 `FlatSyncMerge`（整张列表比时间会让两台设备各自新建的条目被对方抹掉）；内置预设不同步（各设备的内置档案 id 不同）。**E2E 抓到五个真问题**：相对路径按根路径长度硬截断（`/tmp` 实为 `/private/tmp`）；技能的"上次见过的文件清单"存偏好里，换数据目录会把别的目录的文件当成被删（改存数据目录）；桥写文件裁剪首尾空白；桥的引擎端点写进 `Settings()` 的一次性实例；`@Published` 属性在 init 里赋值也触发 didSet，每次启动全部档案被盖成当前时间——重启过的设备永远在 LWW 里赢（会让真用户丢另一台设备的修改）。未做：iOS 不读这些域；设置页技能开关的目测；Release 构建。 |
| 3 任意文件中转（后端 + Mac + iOS） | `feat(remote): relay large files through server-side blobs` + `fix(remote): record who each blob is for` + `feat(remote): land files sent from the phone` + `feat(ios): send any file to the Mac through the blob relay`（四笔） | 后端：迁移 `0023`（只有 id / 账号 / 桌面 / 收件方 / 清单密文 / 大小 / 过期），流式落盘、超限即断。集群测试库冒烟 **30/30**。**真库首跑抓到一个**：`SUM(size)` 在 MySQL 回 DECIMAL、sqlx 按 i64 解不出，每次上传 500 而客户端只看到 Broken pipe。**偏离计划**：加了一列收件方——两个方向共用一张表，没有它 Mac 补投会把自己上传给手机的产物当成来电文件再落地一遍（0023 未部署，测试库回滚重放）。Mac 端：harness 4793/0（新增 50 项），Debug 全量干净构建零警告，E2E **28/28**（后台封闭实例；5MB 文件 SHA-256 一致、回执、落地后删 blob、无帧补投、密文被改一个字节即拒、清单不符、声称超限、外来密钥、重放、路径穿越）。测试账号与 blob 跑完为 0，用户偏好与钥匙串未变。iOS 端：输入栏加文档选择器（任意类型），`sendFile` 加密 → blob 上传 → 推一帧 `file`，不要求 Mac 在线；harness 4797/0（iOS 的 `RemoteCrypto` 与 Mac 端互通 4 项），iOS 模拟器完整构建**成功、零警告**（本机首次构建 iOS 应用：拉 `MarkdownUI` 必须带代理环境变量）。**偏离计划**：文档不分大小一律走 blob，手机端上限 50MB。**未实测**：真机 / 模拟器上实际选文件发送、100MB 量级的真实下载耗时与内存峰值。 |
| 4 产物预览（Mac + iOS + CI） | `feat(remote): preview artifacts for the phone` + `feat(ios): preview artifacts`（两笔） | Mac：纯逻辑 harness 4849/0（新增 52 项：分类 / ffmpeg 参数 / 子项合法性与穿越 / 抽文按字节截断 / 帧预算），Debug 全量干净构建零警告；E2E **29/29**（1080p / 75 秒视频 → 片段经 blob 取回、SHA-256 一致、ffprobe 量出 ≤60 秒与 720 高；音频同理；文件夹子项可预览、孙辈与索引外被拒；docx / xlsx 抽文命中夹具；`--no-ffmpeg` 重启后视频退回首帧 JPEG）。iOS：类型检查零警告 + 模拟器完整构建零警告；CI 加"Build iOS app for the simulator (zero warnings)"一步。**未实测**：真机播放与保存、大产物（100MB 级）的转码内存与耗时。 |
| 存量：经桥退出挂起 || 存量：经桥退出挂起 | `49f39bb2` | 有脏同步域时从主队列的块里调 `terminate` 必挂（`.terminateLater` 的回复永远不来）；刚登录的实例默认就是脏的，所以本件的 E2E 一跑就撞上。四变体（不动远程 / 远程开着 / 先关再退 / SIGTERM）修前 20 秒不退、修后 0.5 秒内退出（干净构建零警告）。 |
| 7 借用-归还焦点（最小切片） | `test-infra: borrow and return the foreground around foreground-only steps` | 桥 `POST /app/focus` + `/state.focus` + `e2e_guard.with_foreground()`。`focus-loan` E2E **17/17**（后台实例借到前台、归还给借用前的应用、时长落日志、桥退出时归还）；运行器路径实跑 `run-targeted.sh safebrowsing` 37/37，日志 `focus returned after 3644 ms to com.apple.finder`；Debug 全量构建零警告、harness 4743/0。E2E 首跑抓到："还给谁"只靠激活通知时是空的（用户的应用在桥启动前就已在最前）→ 借用时读 + 启动即采样 + 每 2 秒采样。**未做**：各套件内部逐步改用 `with_foreground()`（只有运行器边界在用）、无头档。 |
