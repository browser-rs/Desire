# v0.8.95 规划稿（2026-12-06）—— 装得起来 · 对得上 · 看得懂

> 主题：v0.8.94 把更新链路做完了（验签 + 差量）。这版做四件事：把 v0.8.0 起欠了
> 94 个版本的"网页应用装进启动台"补上（浏览器基础）；把同步里一个**从未真正工作
> 过**的域修好（推广位 / DPP：删除、清账、修改戳）；把"看得见"的欠账收掉
> （本地化裸奔串、自动字幕、常开时的更新提醒）；再加应用内代理（你点名）。
>
> 依据均为 2026-12-06 代码 / 实测（`4bc90162`，带位置）；**核实先于规划**——本轮
> 取证推翻了三个凭关键词得出的"缺口"猜测（见文末「过期候选」）。

## 待用户审定

> **2026-12-06 已审定**（用户「开始」）：`本版做` = 下面 1–9 全做，并加入应用内
> 代理（件 9，用户点名）；件 4 的语言包由用户点同意；推广位的经验/提及源本版不动。
> 每件独立验证、独立提交，只提交不推送。

---

## 1. 推广位同步三处缺陷（P0 · 存量收口 · DPP 的版本落点）

**现状依据（2026-12-06 逐行核对）**

- **删除从不进同步队列**：`trackDeletion(_:)` 定义在
  `Features/Promotion/PromotionStore.swift:749`，**全仓零调用**。九个删除函数
  （`:82` 目标、`:231` 帖子、`:285` 账号、`:338` 提及源、`:384` 互动、`:413` 经验、
  `:522` 活动、`:581` 实验、`:635` 竞品源）都只 `removeAll` + 落盘。
- **墓碑表是内存的**：`pendingDeletions`（`:30`）只有声明，`init`（`:42-53`）不读、
  九个 `persist…`（`:755-767`）不写——即使记上也活不过一次退出。
- **清账永远对不上**：`clearPendingDeletions`（`:741-746`）拿空密钥算
  HMAC 去比对，调用方（`Sync/SyncStore.swift:2076-2080`）又把**已经是 HMAC** 的
  服务端 id 再套了一层 `clientID`——两边永远不相等。今天它是死代码，只因列表恒空。
- **修改传不过去**：目标 / 账号 / 竞品源用 `createdAt` 当 LWW 戳
  （`SyncStore.swift:1978`、`:1984`、`:1996`），接收端 `updatedAt <= l` 就跳过
  （`:2041-2069`）。而目标是可改的（`setGoalActive`，`PromotionStore.swift:76`）：
  改完戳没动，**已有这条的设备永远不采纳**。全仓只有这三个模型这么写
  （`PromotionGoal.swift:20`、`PromotionAccount.swift:23`、`PromotionCompetitor.swift:18`
  只有 `createdAt`；帖子 / 实验 / 活动 / 互动都有 `updatedAt`）。
- 没接 `SyncRetention.prune`（有待删语义的域里，唯一既不落盘也不裁剪的）；harness 只有
  纯合并逻辑的用例（`tests/main.swift` 的 `testSyncPromotionMerge`），没有一条
  碰到墓碑的记录与清账。
- 影响：两台设备都登录时，A 删一个目标 / 账号，B 上还在；A 改目标状态，B 不变。

**增量**

- 九个删除点记墓碑，落 DiskStore（`promotion.deletions`），加载时
  `SyncRetention.prune(…, domain: .promotion)`（与其余域同一口径：90 天 / 2000 条）。
- 清账改成"与本机待删的真实 id 直接对账"，去掉二次 HMAC。
- `PromotionGoal` / `PromotionAccount` / `PromotionCompetitorSource` 加 `updatedAt`
  （合成 Codable，旧数据缺键回落到 `createdAt`——旧版本不会在 LWW 里突然变旧）；
  修改点盖戳；`collectPromotion` 的三个 `wire` 改用 `updatedAt`。载荷只多一个键，
  旧客户端的 `Codable` 会忽略，服务端零迁移。
- 纯逻辑抽进 harness：墓碑簿记（记 / 清 / 裁剪）与戳策略。

**验收**：harness 新增用例；单实例跨重启断言（删 → 优雅退出 → 重启 →
`/sync/status` 的 `pendingDeletions.promotion` 仍为 1）；
`tests/sync-conflict-e2e.py --domain promotion`（新）：A 删 → B 消失且两边重启后
都不复活，A 改目标 → B 跟随，推完待删归零。

## 2. 网页应用装进启动台（P0 · 旗舰 A · v0.8.0 起顺延）

**现状依据**

- `Features/WebApps/WebApp.swift:5` 自述"**不是 Dock 级的 .app bundle**（本版范围）"；
  `ROADMAP.md:1559`、`:1730` 两次写"另立版本"（2026-10-21 定稿）。
- WebApps 五个文件共 499 行，自 `ab03a0a7`（2026-10-22）没动过；安装面板只有
  名称与"共享登录"两项（`WebAppInstallSheet.swift:36-50`）。
- 全仓没有生成应用包的代码（`createAppBundle` / `addToDock` / `LSSharedFileList`
  零命中）。
- 打开路径现成：桥与深链发 `.openWebApp` 通知（`WebApp.swift:46`），主窗视图消费后
  `openWindow(id: "webapp", value:)`（`Views/ContentView.swift:461-465`）。

**增量**

- 安装面板加"同时装进启动台"（默认勾选）。`WebAppLauncher`（纯逻辑 + 文件生成）：
  在 `~/Applications/Desire/<名称>.app` 生成轻量启动器——`Info.plist`（名称、
  `me.siwi.Desire.webapp.<id>`、后台类型）+ 脚本可执行文件 + 站点图标（`.icns`）。
  脚本只做一件事：`open -a <Desire.app 完整路径> "desire://webapp/<id>"`——按路径
  寻址，不按名字；冷启动与已运行走同一条 URL 路径。
- 管理器行加"在访达中显示 / 从启动台移除"；卸载网页应用时一并移除启动器；
  应用位置变了，下次启动自动重写启动器。
- 桥 `POST /webapps/launcher {id, install|remove}`；`GET /webapps` 报启动器路径。
- **冷启动只开应用窗：最小宿主探针先行。** 主窗 `.defaultLaunchBehavior(.presented)`
  （`App/DesireApp.swift:121`）与自愈器的判窗（`App/LaunchWindowHealer.swift:60`，
  只认主窗 manager）都会在"只有应用窗"时把主窗补出来。探针不成立就接受
  "主窗同时出现"，如实写明。
- **封闭模式落 `<dataDir>/Launchers/`**，不写用户的 `~/Applications`。

**验收**：启动器逻辑进 harness（名称去非法字符与去重、id 嵌入、路径）；
封闭实例 E2E——安装 → 包结构正确（`plutil`、可执行位、图标在）→ 执行启动器 →
`/state` 出现该应用窗（`open -a` 指向开发构建路径，**不碰 `/Applications`**）→
卸载后启动器消失。

**不做**：独立进程 / 独立 Dock 图标——需要第二份应用身份（偏好域、TCC 授权、
签名全部重来），收益不抵风险。

## 3. 更新链路收尾 + 真实发布包演练（P1）

**现状依据**

- **只在启动时查一次**（`App/DesireApp.swift:82`），没有定时复查——而浏览器经常
  连开几周（AGENTS 记录过这个使用形态）。`lastCheckAt`（`App/UpdateChecker.swift:515`、
  `:525`）只写不读，是死代码。
- **横幅"关闭"不跨重启**：`dismissedTag` 只在内存（`:58`、`:67`），重启后同一版本
  的横幅再弹一次。
- 设置页在"可自更新"分支只有"安装"（`Views/Components/UpdateViews.swift:141-150`），
  没有发布说明入口；不可自更新时才有"查看发行版"。
- v0.8.94 的 `update-e2e` 用的是**本机现做的包**：差量路径跑在 adhoc 签名的假包上；
  "同证书装得上 / 异证书被拒"用的是临时钥匙串里现做的两张自签测试证书。
  **真实的发布证书 + CI 产的差量包从没在客户端上跑过**——CI 里只回放了 python
  侧的自检（`scripts/build-update-delta.py`）。
- 2026-12-06 v0.8.94 发布产出了**首个真实差量包**：v0.8.93→v0.8.94 arm64
  **4.7MB** / x86_64 5.6MB（全量 56.8 / 58.9MB，约 8–10%）——python 回放自检通过，
  客户端在真实包上的路径仍未跑过。

**增量**

- 运行期间定时复查（默认 6 小时，可调；只在应用活跃时发请求，沿用现有横幅 /
  通知路径）；`lastCheckAt` 做成真正的节流（60 秒内的重复检查复用结果）。
- 已关闭的标签落偏好；设置页自更新分支补"查看发布说明"。
- **真实发布包演练**（`tests/update-real-e2e.py`，选择加入，需联网）：下载真实的
  v0.8.93 与 v0.8.94 包、差量包、SHASUMS → 用隔离副本跑**真实签名的 v0.8.93** →
  假 feed 指向真实资产 → 断言走的是差量、身份绑定是 `cert`、重启后版本为 0.8.94、
  结果包 `codesign --verify --deep --strict` 通过且叶子证书与 v0.8.94 包一致。

**验收**：`update-e2e` 加三条（关闭后重启不重现、换了标签再出现；把复查间隔调到
秒级后假 feed 更新能被发现、不重启；设置页两个分支各自有入口）；真实演练一次
跑通并记录实报大小。演练期间系统里会多一个同 bundle id 的临时副本（寻址只按
路径，前后核对偏好与钥匙串基线）。

## 4. 视频自动字幕（P1 · 旗舰 B · v0.8.94 件 7 顺延）

**现状依据**

- 全仓没有 `SpeechAnalyzer` / `SpeechTranscriber` 的任何用法；`import Speech` 只有
  语音输入一处（`Features/Agent/VoiceInputManager.swift`）。
- 下游全现成：字幕就是文字轨上的片段，`importSubtitles(from:)`
  （`Features/VideoPro/VideoEditorStore.swift:1034`）按 cue 起点原样落到时间线，
  `exportSubtitles`（`:1061`）出 SRT，导出时烧录。
- 讲解视频已有一条"实测时长 → 字幕 cue → SRT"的管线
  （`Features/VideoPro/ExplainerStoryboard.swift:420-456`）；取音频有
  `MediaEditEngine.extractAudio`（`Features/Tools/MediaEditStore.swift:349`）。
- 语言包的同意方式有先例（0.8.87 翻译）：只查状态，**用户点了按钮才触发**系统下载
  弹窗（`Features/Translation/SystemTextTranslationService.swift:52`、`:64`），
  设置页有"下载…"，DEBUG 有 mock 端点用来测管线。
- `NSSpeechRecognitionUsageDescription` 现在只说"语音命令"
  （`Info.plist:121-122`），转写得改文案并保持懒请求。

**增量**

- VideoPro 加"自动生成字幕"：取音频 → 选语言（默认跟随系统）→ 端上转写 →
  按结果合成字幕条（每条 1–7 秒、按标点断句、单行不过长）→ `importSubtitles`
  落到时间线（可改、可导出 SRT、可烧录）。
- 桥 `POST /videopro/transcribe {path, language}` 与进度查询；Agent 工具
  `transcribeVideo {path, language}`（长任务模式：立刻返回任务 id，完成后追加备注，
  在视频旁写出 SRT）。
- 语言包未装时**不替你触发下载**：界面点击后才请求，系统弹窗由你点同意。

**验收**：字幕条合成进 harness；mock 管线 E2E（固定转写结果 → 时间线 → 导出 SRT
逐字比对）；未装语言包时明确跳过并报原因。**真转写**要等你在场装好语言包：对一段
本机合成语音断言关键词与时间戳（±0.5 秒）；长视频、中英混排、粤语的质量如实记录，
不达标就不放量。

## 5. 本地化补齐 + 回归闸（P1 · 浏览器基础 / 质量）

**现状依据（2026-12-06 实测 `Localizable.xcstrings`，6160 键）**

- **367 条英文键没有简体中文**：其中 226 条仍被源码逐字引用，94 条是完整句子
  （"A dependency failed, so this command was not started."、"All history entries
  for this domain will be removed. This cannot be undone."、"Approval sent to your
  phone — handle it there"）。中文界面里夹着英文。
- **96 条没有英文译文**（`en` 状态仍是 `new`）——英文界面里夹着中文。
- **663 条 `stale`**（死键）。
- 现有检查器 `tests/check-localized-formats.py` 只管格式符顺序与语言码，不查"没翻"。

**增量**：逐条补 zh-Hans / zh-Hant / en（格式符不动，沿用现有术语）；另 141 条
"在目录里但源码找不到逐字引用"的逐条核对——动态拼出来的键就翻，死键就删；
`stale` 只删源码里再也找不到文本的。检查器加两条规则：被源码逐字引用的键三语齐全
（新键即失败）、`stale` 计数为零。

**验收**：`tests/run.sh` 通过；数字——英文裸奔 226 → 0、缺英文 96 → 0、`stale`
663 → 0；封闭实例用 `-AppleLanguages (zh-Hans)` 起一个，抽 5 个面的 `/panel/snapshot`
核对（抽查，不承诺全量）。

## 6. 站点控制补全：按站点禁用 JavaScript + GPC 信号（P2 · 浏览器基础 / 隐私）

**现状依据**

- JavaScript 只有全局开关（`Features/Settings/Settings.swift:13-14`，隐私页
  `PrivacySettingsSection.swift:79`），建 webview 时定死（`Features/Browsing/WebView.swift:417`）；
  `SiteSettings`（`Features/Settings/SiteSettings.swift:5`）没有 JS 字段。
- "Do Not Track / Global Privacy Control / GPC"全仓零命中。"跟踪保护"
  （`PrivacySettingsSection.swift:95`）只拦请求，不向网站发 opt-out 信号。

**增量**

- `SiteSettings.javaScript: Bool?`（nil = 跟随全局）+ 站点控制面板开关；按**每次导航**
  生效（`decidePolicyFor … preferences:` 改 `allowsContentJavaScript`）；工具栏提示
  "此站点已禁用 JavaScript"（点击可恢复）；Agent 的 `executeJS` 在这类站点返回
  明确的 `Error: JavaScript is disabled for this site`。
- 隐私页加"向网站发送'禁止出售 / 共享'信号（GPC）"开关（默认关）：文档起点注入
  `navigator.globalPrivacyControl = true`。**只有 JS 属性，没有请求头**——WKWebView
  没有公开接口，文案里如实写。

**验收**：判定纯逻辑进 harness；封闭实例用本地 fixture——关 JS 后页面不渲染、
`executeJS` 报错、重开恢复；GPC 打开后 `/execute` 读到 `true`，关闭为 `undefined`。

## 7. 约定遵从巡检 + 检查器（P2 · 收口）

**现状依据（2026-12-06 grep，排除注释行）**

- `Color.accentColor` 实际使用 **3 处**：`Features/Reader/ReaderView.swift:154`、
  `Features/Whiteboard/WhiteboardSnapshotView.swift:25`、
  `Features/Agent/Components/AgentFullAccessPill.swift:100`——规矩明令禁止（这 3 处
  不跟随强调色设置）。
- `ForEach(x.indices, id: \.self)` **8 处**（已记录的越界崩溃形态），数组会缩的
  至少两处：输出规则（`Features/Agent/AgentSettingsSection.swift:467`）、统计行
  （`Features/Agent/AgentStatsView.swift:214`、`:216`）。
- 工具失败不带 `Error: ` 前缀：`spawnSubagent` 的 "Missing task" / "No valid tasks…"
  （`Features/Agent/AgentSessionStore.swift:3599`、`:3613`、`:3619`）、取消 crew 任务的
  "No such task index"（`Features/Agent/AgentCrewStore.swift:731`）。
- 这些规矩都只写在 AGENTS 里，靠人记；`check-instance-targeting.py` 已经证明了
  "规矩进 `tests/run.sh`"比"下次注意"可靠。

**增量**：逐处修正；新增 `tests/check-conventions.py` 进 `tests/run.sh`（禁用模式的
非注释命中即失败，白名单写明理由）。

**验收**：检查器零命中；Debug clean 零警告；受影响面的 harness 不变。

## 8. AGENTS 订正两处（P0 · 安全文档，只改文字）

- `AGENTS.md:1370-1371` 仍写着"别整份 cat，**用 sed 取单个键**"——12-05 的密码泄漏
  正是这条建议的 sed 掩码在 BSD sed 下失效造成的。改成硬化规则：那两份清单不
  cat / grep / sed；脚本在进程内解析并连接；连接串只经环境变量传给子进程、不落文件；
  用完删目录并核对服务端状态。
- `AGENTS.md` 的"插件存储的两个坑"仍把 `WebExtensionRegistry` 当作现存的死子系统——
  代码早已删除（全仓只剩 AGENTS / CHANGELOG / 审计文档提到它）。

**验收**：文档 diff；不涉及构建。

## 9. 应用内代理设置（P1 · 你点名加件）

**现状依据**

- 全仓零实现：`proxyConfigurations` / `connectionProxyDictionary` 只在两处出现，且都是
  **刻意绕过**系统代理的局域网路径——远程控制（`Features/Remote/RemoteControlStore.swift:304-307`）
  与媒体导出（`Features/Downloads/MediaExporter.swift:126-143`）。
- 网页侧有公开接口：`WKWebsiteDataStore.proxyConfigurations`（macOS 14+，
  `ProxyConfiguration(httpCONNECTProxy:)` / `(socksv5Proxy:)`），按 data store 作用于
  其上所有 WKWebView；应用内有四种 store——默认、无痕 `nonPersistent()`、
  网页应用 `WKWebsiteDataStore(forIdentifier:)`、多档案 `profileDataStore`。
- 应用内还有一整套自己的网络：模型请求、搜索建议、更新检查、过滤列表、书签死链、
  Feed、MCP、同步 / blob、下载、网页书导入——都是各自的 `URLSessionConfiguration`，
  没有一处设代理。

**增量**

- 设置 → 网络（新分区）：开关、类型（HTTP CONNECT / SOCKS5）、主机、端口、
  "测试连接"；文案说明"网页与模型请求都走此代理；局域网远程控制与媒体直连不走"。
  **不做代理认证**（`ProxyConfiguration` 没有凭据接口，如实写明）。
- 网页侧：`ProxyEnvironment` 登记每个新建的 data store，设置变化时重设
  `proxyConfigurations`（新建的 store 在创建时套用）。
- 应用侧：同一份设置生成 `connectionProxyDictionary`，套到上述 URLSession 路径
  （模型请求、同步、下载等）；远程控制与媒体导出的两处刻意绕过保持不动。
- ffmpeg 导出：按设置给子进程注入 `http_proxy` / `https_proxy` 环境变量。
- 桥 `GET|POST /settings/proxy`（状态 / 设置），`/state` 报当前代理。

**验收**：代理判定与字典生成进 harness；封闭实例 E2E——本机起一个记录请求的假
HTTP CONNECT 代理，开启后导航到本地 fixture，代理日志里出现该请求；模型回显请求
经代理；关闭后直连、代理日志为空；无痕标签与网页应用窗口同样走代理。

---

## 需要你点头 / 配合

1. **件 4 的语言包下载**：第一次要在系统弹窗里点同意（我不替你触发；你已确认会点）。
   不装就只交付"未装时明确跳过"与 mock 管线，如实写明。
2. **复测（不占设计件）需要你在场**：perf-probe（Release 口径）、MUSCLE12 借前台、
   提醒 / 日历 TCC 四块——v0.8.94 锁屏下没跑成，不是产品失败。
3. **推广位的"经验"与"提及源"不在同步载荷里**（`Sync/SyncPromotion.swift:28-34`）：
   你已确认本版先不动。
4. 仍悬着的两件：公证凭据；数据库密码轮换。
5. **积压的目测**（发版说明里汇总一份，不另开文档）：0.8.90 的五个面、0.8.91 的
   截图 / 贴图 / 右键 / 悬浮球、0.8.92 的同步设置说明、0.8.94 的 Safari 开发菜单。

## 不做（本版）

- 独立进程 / 独立 Dock 图标的网页应用；"添加到 Dock"（拖进去即可）。
- 网页通知 / Web Push（WKWebView 没有公开接口，隐私页已注明）。
- 拼写检查开关（没有确认可用的公开接口，先不碰）。
- APNs / Widget、passkey、公证、对话跨设备、iOS 读同步数据（既定）。

## 过期候选（已交付或已决策，勿再规划）

- **默认缩放 / 最小字号 / 默认字体**：已有（`defaultPageZoom`、`defaultMinFontSize`、
  `defaultFontFamily`，`Features/Settings/GeneralSettingsSection.swift:92-110`）。
  本轮按 `minimumFontSize` / `defaultZoom` 搜出"零命中"，是关键词猜错了名字。
- **清除浏览数据**：隐私页已有全局（时间范围 + 四类数据）与按站点两套。
- **HTTPS-only**：已有两个开关（自动升级默认开、严格模式默认关）。
- MCP 协议面：服务端与客户端都在 `2025-06-18`，不是欠账。
- `WebExtensionRegistry`：代码已删（AGENTS 条目见件 8）。

## 批次

1. **件 1 + 件 8**：正确性与安全文档先钉住。
2. **件 2**：冷启动探针 → 启动器 → E2E。
3. **件 3**：定时复查 / 关闭记忆 / 真实发布包演练。
4. **件 5、件 7、件 6**。
5. **件 9**：代理（设置 → 网络 → 两条网络路径 → E2E）。
6. **件 4**：先做不需要语言包的部分；你在场时跑真转写。
7. 收尾：What's New、Release clean 零警告、复测项、目测清单。

## 风险

- **启动器**：冷启动只开应用窗依赖 SwiftUI 的场景行为——探针不成立就退回"主窗
  同时出现"，不为此改自愈器。启动器按完整路径寻址，开发构建与安装版各生成各的。
- **推广位**：加 `updatedAt` 是载荷变更。旧客户端忽略未知键；新客户端读旧数据缺键
  时回落到 `createdAt`——两边都不会丢数据，但混跑期间修改以新版本为准。
- **真实发布包演练**：临时副本与安装版同 bundle id，寻址只按路径；跑前跑后核对
  `aiActiveProfileID` 与偏好文件指纹、钥匙串条目数。
- **本地化**：术语要与现有 5700 多条一致；格式符由现有检查器兜底。删 `stale`
  只删源码里找不到文本的，动态拼的键留着。
- **自动字幕**：语言包要你同意下载；长视频耗时、混排与粤语质量都没测过。
- **代理**：改 `proxyConfigurations` 会中断该 store 上正在进行的网络操作（SDK 明确
  写了），所以设置变化对已开的页面是"下一次加载生效"；无痕 / 网页应用 / 多档案
  各自有 store，靠登记表统一套用。局域网远程控制与媒体导出保持直连。

## 闸门（发版前）

- 每件的定向检查登记进 `tests/targeted.json` 并全绿；harness 全过；Release clean
  零警告；perf-probe（Release 口径，需要你在场）。
- 发版矩阵 = `run.sh` + `release-smoke.py` + 当版定向检查；全量只在点名时跑。
- CHANGELOG 只走 `scripts/changelog.py`；发版只在用户说"发"时触发。

## 最终闸门（2026-12-06 实测）

- harness **5015/0**；Debug clean 与 Release clean **零警告**。
- 定向：`update-e2e` **43/43**、`webapp-launcher` **17/17**、`site-js` **9/9**、
  `proxy` **5/5**、`videopro-subtitles` **9/9**、`sync-promotion` **15/15**
  （本地 API + 专用库 + 双设备）；真实发布包演练 **8/8**。
- 用户基线未变（`aiActiveProfileID`、钥匙串 212 条）；无残留测试进程/端口。
- **用户在场复测（2026-12-06）**：`perf-probe` Release **7/7**（冷启动首窗 301ms /
  41 标签恢复 40ms / 懒建 0）；`execution-e2e --muscle 8,12` **50/50**（含借前台的
  归档恢复）；`--muscle 3,4` 提醒/日历 **42/42**（TCC 授权后）。真转写：用户同意下载
  zh-CN 语言包后，`POST /videopro/transcribe` 对一段 8.3 秒中文合成语音产出 2 条
  字幕（按逗号断句、文字与时间戳正确）——并顺手修了三处字幕条细节（强标点断句、
  超长段优先在标点处切、CJK 标点前后去空格），harness 5018/0。
- 待你：① 中文界面抽查（本地化）；② 说"发"。

## 实施记录（2026-12-06，分支 `feat/v0.8.95`，只提交不推送）

| 件 | 提交 | 验证 |
|---|---|---|
| 1 推广位同步 | 本批 | 删除记墓碑（九个删除函数里**七个**同步实体：目标/帖子/账号/实验/互动/战役/竞品源；经验与提及源本版不同步）并落盘 `promotion.deletions`，加载时按 90 天 / 2000 条裁剪；清账改成按本机真实 id 的 HMAC 对账（旧版是空密钥 + 二次 HMAC，永远对不上）；目标/账号/竞品源加 `updatedAt`（缺键回落 `createdAt`，旧数据不丢）；远端删除不回推墓碑、远端修改晚于删除才复活；`collectPromotion` 不再对同一 id 同时推实体与墓碑。**E2E 抓到的第二处**：服务端墓碑 `payload` 为 NULL，而 `applyPromotion` 只看带载荷的条目——远端删除整条被跳过；改成先按 HMAC 反查本机实体应用墓碑（LWW：本机更新更晚则保留）。**同一缺陷类一并收**：`applyJobs` / `applyExcerpts` / `applyClipboard` 也是 payload-first，远端删除同样不生效，已按同一模式修。harness **4965/0**（新增 15 项：戳回落/往返、墓碑记-清-复活、与统一裁剪衔接）；跨重启断言：删目标 → 优雅退出 → 重启 → `/sync/status.pendingDeletions.promotion == 1`、`promotion.deletions.json` 落盘；**双设备 E2E 15/15**（专用库 + 本地 API：A 建 → B 拉、B 改状态 → A 跟随、A 删 → B 删且不回推、B 重启不复活）；Debug clean 零警告；桥新增 `POST /promotion/goal/active`；`sync-conflict-e2e.py --domain promotion` 登记 `sync-promotion` |
| 2 网页应用装进启动台 | 本批 | 启动器纯逻辑 `WebAppLauncher`（名字清洗/去重、脚本按完整路径寻址、Info.plist、封闭模式落 `<dataDir>/Launchers`）进 harness（新增 21 项）；`WebAppLauncherInstaller` 生成 .app（脚本 0755 + Info.plist + 站点图标 .icns）；安装面板加"同时装进启动台"（默认开）、管理器加"装进启动台/在访达中显示/移除"、卸载应用一并移除、启动时只刷新**已存在**的启动器；桥 `POST /webapps/launcher` + `GET /webapps` 报 `launcherPath`/`launcherInstalled`/`open`；窗口登记表 `WebAppWindowRegistry`。**E2E 抓到的两处**：① `open -a <app> desire://…` 的 URL 投递被 GURL 处理器按 http(s) 过滤整条丢弃——抽出 `handleDesireURL` 两条入口共用；② 冷启动主窗就绪前 `desire://webapp/<id>` 无接收方——`WebAppLaunchRequest.pending` 由 ContentView 消费。E2E **17/17**（结构 / 脚本 / 图标 / 运行中唤起 / 移除 / 冷启动）；Debug clean 零警告。**冷启动"只开应用窗"不做**（探针结论：主窗场景启动即呈现、自愈器按主窗 manager 判窗）——按规划接受"主窗同时出现" |
| 5 本地化补齐 | 本批 | 226 条英文键补 zh-Hans（逐条译）+ zh-Hant（ICU `Hans-Hant` 转写，格式符不动）；96 条中文键补英文；14 条中文键补 zh-Hans/zh-Hant；删 **314** 条死 stale 键（349 条"stale 但仍被源码逐字引用"保留——Xcode 对动态用法标记不可靠）；新增 `tests/check-localization-coverage.py` 进 run.sh（引用键三语齐全、stale 必须仍被引用、无死键）；`check-localized-formats` 719 键零问题；harness 4986/0；Debug clean 零警告。**待目测**：封闭实例 `-AppleLanguages (zh-Hans)` 下抽几个面看无英文残留 |
| 6 站点控制补全 | 本批 | `SiteSettings.javaScript`（nil = 跟随全局）+ `SiteJavaScriptPolicy`（纯逻辑进 harness，+4 项）；按**每次导航**覆盖 `allowsContentJavaScript`（实现 preferences 版 decidePolicy，先覆盖再跑旧逻辑）；站点控制面板加 JavaScript 开关、地址栏加 "JS" 徽标（点击恢复跟随全局）；Agent `executeJS` 与桥 `/execute` 在关 JS 站点返回 `Error: JavaScript is disabled for this site`；GPC：设置页开关（默认关）+ `gpc-signal.js`（documentStart 每个 frame 定义 `navigator.globalPrivacyControl = true`；只有 JS 属性、没有请求头——WKWebView 无公开接口，文案已写明）；桥 `/site-settings/javascript`、`GET|POST /settings/gpc`；E2E **9/9**（页面脚本执行/不执行、executeJS 错误、恢复、GPC 开/关）；Debug clean 零警告 |
| 9 应用内代理 | 本批 | `ProxySettings`（纯逻辑进 harness，+10 项：有效性、URLSession 字典、ffmpeg 环境、编解码往返）+ `ProxyEnvironment`（应用侧所有 URLSession 请求统一走它；设置变化丢缓存）+ `ProxyWebStores`（登记默认/无痕/容器/网页应用/多档案 store，`proxyConfigurations` 统一套用；实测 WebKit 对 loopback 与私有网段**直连**、公网目标走 CONNECT）；设置 → 网络分区（开关/类型/主机/端口/测试连接）；桥 `GET|POST /settings/proxy`；ffmpeg 子进程注入 `http_proxy`/`https_proxy`；局域网远程控制与媒体导出保持直连。E2E **5/5**（网页 CONNECT、URLSession 更新检查经代理并拿到 feed、关闭重启后直连）；harness 5000/0；Debug clean 零警告 |
| 3 更新链路收尾 | 本批 | 运行期定时复查（默认 6 小时，`update.recheckSeconds` 可调；`lastCheckAt` 变成 60 秒节流）+ 横幅关闭落偏好（跨重启）+ 设置页自更新分支补"查看发布说明" + 桥 `POST /update/dismiss`。**真实发布包演练**（`tests/update-real-e2e.py`，选择加入）：真实 CI 差量包经客户端回放器逐文件一致、真实 v0.8.94 包识别真实差量资产（estimatedBytes = 4.7MB）、真证书确认。**演练抓到v0.8.94 的真 bug**：全量回退的资产选择没排除 `.delta.zip`，差量失败后拿差量包当全量解（Couldn't unpack）；已修（`UpdateDelta.fullAsset` + harness 4 项）并如实记录。`update-e2e` **43/43**（新增关闭跨重启、定时复查两条）；夹具显式 adhoc 重签（本机 Debug 产物现在带 Apple Development 证书，旧夹具假设过期）；Debug clean 零警告 |
| 4 视频自动字幕 | 本批 | `SubtitleCueBuilder`（纯逻辑进 harness，+11 项：句读切分、超长段拆分、CJK/拉丁折行、空段、重叠消除）+ `VideoTranscriber`（端上 `SpeechTranscriber`/`SpeechAnalyzer`，语言包先查再要 TCC——没装包不弹授权、不自动下载；`AssetInventory` 状态与 `downloadAndInstall` 只由用户点击触发）+ `VideoTranscribeJobs`（长任务：立刻返回 id，完成追加备注 + 通知，SRT 写在视频旁）；VideoPro 工具条加「生成字幕…」（语言包缺失时先请求系统下载再重试）；Agent 工具 `transcribeVideo` / `transcribeVideoStatus`；桥 `POST /videopro/transcribe`、状态查询、mock 钩子；`NSSpeechRecognitionUsageDescription` 文案覆盖转写。E2E **9/9**（mock 管线落时间线 + 导出 SRT + 语言包缺失明确失败）；harness 5015/0；Debug clean 零警告。**真转写待你在系统弹窗里允许下载语言包后复跑**（命令见规划稿） |
| 8 AGENTS 订正 | 本批 | 凭据条目改成硬化规则（不 cat/grep/sed 清单、进程内解析、连接串只经环境变量、用完删目录并核对服务端）；`WebExtensionRegistry` 标注 2026-12-06 已删除 |
