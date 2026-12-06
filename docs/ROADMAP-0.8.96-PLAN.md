# v0.8.96 规划稿（2026-12-06）—— 用得上 · 译得出 · 带得走

> 主题：v0.8.95 把网页应用装进了启动台、把自动字幕做出来了。这版把两件事**做完**：
> 装进去的网页应用窗口现在连下载、选文件都做不了——让它像个应用（浏览器基础）；
> 自动字幕只能"生成"，不能逐条改、不能翻译、讲解视频的字幕还只在旁边——
> 把字幕做成闭环（替人干活）。再把"换机带得走"的欠账补上：统一备份停在
> v0.8.21，之后七十多个版本新增的本机数据一个都不在里面。
>
> 依据均为 2026-12-06 代码 / SDK 头文件实测（`9a71702e`，带位置；应用路径相对
> `apps/macos/Desire/`，SDK 路径相对 `MacOSX.sdk/System/Library/Frameworks/`）。
> **核实先于规划**：本轮五个方向的取证结论里，有四条经复核是误报，已改写或剔除
> （见文末「过期候选」）。

## 待用户审定

> **2026-12-06 已审定**（用户「开始」）：`本版做` = 下面 1–10 全做；密码 / 支付卡不并入
> 统一备份（已有单独的加密导出）；件 4 / 件 5 的语言包与件 10 的前台借用按「需要你点头」
> 一节配合。每件独立验证、独立提交，只提交不推送。

---

## 1. 网页应用窗口：下载、上传与权限（P0 · 旗舰 A · 浏览器基础）

**现状依据**

- 应用窗用的是一份最小封装 `WebAppWebView`（`Features/WebApps/WebAppWindowView.swift:107-229`）：
  配置只设了 data store、内容过滤、内置脚本、UA、自动播放（`:119-131`）；Coordinator
  只实现了导航回调与 `createWebViewWith`（`:153-227`）。这份封装自 2026-10-22（v0.8.1）
  之后只为了启动器动过一次（`30cd2544`），委托能力没补过。
- **下载直接失败**：没有 `WKDownloadDelegate`，`navigationResponse didBecome` /
  `navigationAction didBecome` 都没接。主浏览器自己的注释写着「WebKit 找不到 delegate
  就没人给 destination，下载 3ms 内失败删档（2026-10-14 E2E 实测）」
  （`Features/Browsing/WebView.swift:3445-3451`，两个回调在 `:3441`、`:3449`）。
- **选文件等于点了取消**：`runOpenPanelWith` 没实现，SDK 头文件明写「If you do not
  implement this method on macOS, the web view will behave as if the user selected the
  Cancel button」（`WebKit.framework/Headers/WKUIDelegate.h:291`）——网页邮箱加附件、
  网盘上传，在应用窗里都做不了。主窗口实现在 `WebView.swift:3373`。
- **摄像头 / 麦克风不走我们的权限库**：媒体捕获委托没实现，SDK 写明此时等同
  `WKPermissionDecisionPrompt`（`WKUIDelegate.h:163`）——WebKit 自己弹，决定不落
  `PermissionStore`、隐私页的权限矩阵与站点拒绝规则对它不生效。定位委托同样没实现。
  主窗口的两段提示在 `WebView.swift:3307-3344`、`:3346-3371`（sheet + "记住决定"）。
- 影响：从启动台点开的应用（网盘、邮箱、文档类站点是最常装的）是「能看不能用」。

**增量**

- 应用窗接上下载：两个 `didBecome` 回调 + destination + 完成/失败回执，进同一个
  `DownloadStore`（下载面板、排队、暂停恢复都照旧）。
- 选文件：sheet 形式的打开面板（同主窗口；Agent 的上传意图 `UploadIntent` 一并生效）。
- 摄像头 / 麦克风 / 定位：沿用主窗口的提示与「记住决定」，读写同一个 `PermissionStore`
  ——站点规则（允许 / 拒绝 / 每次问）与隐私矩阵对应用窗生效。
- 实现方式：把「下载接管」与「权限提示」各抽成一个小对象，主窗口改为调用它；
  抽不动（主窗口路径耦合太深）就在应用窗单独落一份精简实现，**不动主窗口**。
- 桥：`POST /webapps/eval {id, code}`、`GET /webapps/window {id}`（url / title /
  frame / 最近一次权限决定）——自动化要能在应用窗里驱动与观察。

**验收**：新建 `tests/webapp-window-e2e.py`（封闭实例 + 本地 fixture 页，登记
`webapp-window`）：安装 → 打开应用窗 → fixture 触发下载，`GET /downloads` 里有这一条、
文件落在 `<dataDir>/downloads`；fixture 调 `getUserMedia`，站点规则为允许时不弹、
拿到流；规则为拒绝时无提示且被拒；`<input type=file>` 经上传意图拿到文件名。
主窗口的下载路径回归：`execution-e2e` 的下载相关块不变。Debug clean 零警告。

## 2. 网页应用窗口：弹窗、对话框、钓鱼防护与窗口位置（P1 · 旗舰 A）

**现状依据**

- `target=_blank` 一律留在同一窗口（`WebAppWindowView.swift:212-222`，注释自己写着
  「OAuth 需要真弹窗的站点可先用主浏览器登录后共享会话」）。而「脚本文档开的窗口必须给
  真弹窗，回跳页靠 `window.opener.postMessage` 交回授权码」是 AGENTS 的既定架构决策
  （主窗口 `WebView.swift:3166-3178`、`PopupWindowController.present`，
  `Features/Browsing/PopupWindowController.swift:29`）——在应用窗里 Google / GitHub
  登录会静默完不成；站外链接还会把应用窗带走。
- JavaScript 对话框没实现：alert 自动点 OK、confirm / prompt 自动取消
  （`WKUIDelegate.h:118`、`:134`、`:152`）——靠 `confirm()` 二次确认的站点等于没有确认。
- 钓鱼防护只在主窗口的导航决策点（`WebView.swift:2794-2801`），应用窗不查；
  HTTP 认证的质询处理（主窗口 `WebView.swift:2079`）也没有。
- 窗口大小位置不记：场景是 `.windowResizability(.contentMinSize)` +
  `.restorationBehavior(.disabled)`（`App/DesireApp.swift:96-107`），只有下限
  520×380（`WebAppWindowView.swift:30`）。

**增量**

- `createWebViewWith` 改用主窗口同一棵决策树：脚本打开或带尺寸 → 真弹窗
  （`PopupWindowController.present`，opener 自动接好）；站外链接 → 主窗口新标签；
  站内链接 → 留在应用窗（现状）。
- alert / confirm / prompt：sheet（复用主窗口的三个实现）；HTTP 认证同主窗口。
- 钓鱼防护：主框架导航前查 `safeBrowsingStore.verdict(for:)`，命中挂同一个警告视图
  （`Features/ContentBlocking/SafeBrowsingWarningView.swift`，可「继续访问」）。
- 窗口位置按**应用**记（尺寸 + 位置，存偏好；封闭模式不写）：**探针先行**——SwiftUI
  自己的场景位置保存与它可能打架，打不过就只记尺寸，如实写明。

**验收**：并入 `webapp-window` E2E：fixture 页 `window.open` 一个带尺寸的同源页 →
出现独立弹窗、弹窗里 `window.opener` 非空、`postMessage` 回到应用窗；站外链接在主窗口
开标签；alert / confirm / prompt 各一条（页面拿到 OK / true / 输入值）；桥注入 fixture
名单后导航到名单内地址 → 应用窗显示警告且未导航。窗口位置：改大小 → 关 → 重开一致
（探针成立才有）。Debug clean 零警告。

## 3. 字幕列表与双语轨（P1 · 旗舰 B · VideoPro）

**现状依据**

- 字幕就是文字轨上的文字片段（`Features/VideoPro/TimelineCore.swift:18`、`:32`）；
  模型支持多条文字轨（`addTrack`，`:1150`；工具条有加轨按钮，
  `MultiTrackEditorView.swift:222`）。
- 但导入只进**第一条**文字轨（`VideoEditorStore.swift:1037`），导出把**所有**文字轨
  按起点混成一份 SRT（`:1062-1066`）——双语字幕导出后两种语言交错。
- 没有字幕列表：文字只能在选中片段的行内输入框改（`MultiTrackEditorView.swift:495`），
  入点 / 出点只能拖，没有数值、没有合并 / 拆分。
- 双语合并的纯逻辑已经有了（`SubtitleCore.mergeBilingual`，
  `Features/Browsing/SubtitleCore.swift:282`；工具箱的「字幕转换」在用，
  `Features/Tools/ToolsDocumentViews.swift:1092`），VideoPro 没接。
- 导出时所有文字片段都会烧录（`VideoEditorStore.swift:1360-1370`）——两条轨时间重叠时
  会叠在同一个位置。

**增量**

- 字幕列表（新 `SubtitleListView`，放检查器一侧）：按时间列出**选中文字轨**的条目；
  行内改文字、数值改入点 / 出点 / 时长、合并相邻、拆分、删除、点击跳转。
- 导入可选目标轨（当前轨 / 新轨），轨可改名；导出按轨（SRT / VTT / ASS，沿用
  `SubtitleCore.encode`）或「双语合并」（原文在上、译文在下，`mergeBilingual`）。
- 双语预设：第二条文字轨的默认样式排在主轨上方、字号小一号，烧录不重叠。
- 命令：`addsubtitles {path, track?}`、`exportsubtitles {path, track?, bilingual?}`
  （`VideoProCommands.swift:263-281`）；Agent 的 `editVideoPro` 自动获得。

**验收**：纯逻辑（按轨选择、合并 / 拆分后的时间计算、双语预设的位置）进 harness；
`videopro-subtitles` E2E 扩：两份 SRT 导入两条轨 → 各轨导出与原文件逐条一致、双语导出
每条两行；导出抽帧，两条字幕上下排列不重叠。Debug clean 零警告。

## 4. 字幕端上翻译（P1 · 旗舰 B）

**现状依据**

- 端上翻译服务只有单串入口 `translate(_ text: String, target:)`
  （`Features/Translation/SystemTextTranslationService.swift:89`），内部调
  `translations(from:)` 时只传一条（`:153-156`）。SDK 的 `TranslationSession`
  本来就接受批量（`translations(from:)` / `translate(batch:)`，还有 `cancel()`；
  `Translation.framework` 的 swiftinterface）。
- VideoPro 里没有任何翻译代码；Agent 已有 `translateText` / `translatePage` /
  `translateDocument`（`BrowserToolProvider+TranslationTools.swift:18-19` 起的同一条
  服务），唯独字幕这条最常用的长文本没有。
- 语言包的同意方式沿用 0.8.87：只查状态（`packAvailability`，`:52`），用户点了按钮才
  触发系统下载（`prepareLanguagePack`，`:64`）。

**增量**

- 服务加批量入口 `translate(batch:target:)`：按 `clientIdentifier` 回填、保持顺序、
  分批（每批 ≤ 40 条）、可取消；相邻短句先并句再译、按原条回填（逐条翻译会丢上下文）。
- VideoPro「翻译字幕…」：选一条文字轨 + 目标语言（默认跟随页面翻译的偏好）→ 结果写进
  新的第二条文字轨（默认双语；可选「替换原轨」）。长任务模式：立刻返回任务 id、有进度、
  可取消；语言包未装时**不替你下载**。
- 逐条缓存（文本哈希 + 语言对）落盘，重跑不重复请求。
- Agent 工具 `translateSubtitles {srt|工程, target, track?}`；桥
  `POST /videopro/subtitles/translate`（+ 状态 / mock 钩子）；工具箱的「字幕转换」加
  同一个按钮。

**验收**：分批 / 顺序回填 / 并句再拆回 / 取消的纯逻辑进 harness；mock E2E（固定译文）：
N 条主轨 → 第二轨 N 条、起止与主轨逐条一致、双语导出正确；取消后任务终态为
cancelled 且不落轨。**真引擎要你在场**（语言包）：对 20 条中文字幕译成英文抽检，
记录耗时；质量如实记录，不达标就不放量。Debug clean 零警告。

## 5. 转写收尾与讲解视频字幕进工程（P1 · 旗舰 B · v0.8.95 件 4 的直接后续）

**现状依据**

- **没有进度、不能取消**：状态只有枚举（`VideoTranscriber.swift:12-17`），取音频的进度
  被丢弃（`:92`），没有取消 API；任务只有 running / done / failed
  （`VideoTranscribeJobs.swift:8-14`）；界面「生成字幕…」发起后不管，失败才发通知
  （`MultiTrackEditorView.swift:917-935`）。SDK 里 `SpeechAnalyzer` 是 actor，
  `cancelAndFinishNow()` / `cancelAnalysis(before:)` 都是现成的。
- **编辑器里只转写第一个带源片段，且不按时间线偏移**：取的是第一条
  `sourceURL != nil` 的片段（`MultiTrackEditorView.swift:909-912`），字幕按
  「片段文件内的时间」落轨（`Clip(start: cue.start, …)`，`VideoEditorStore.swift:1045`）
  ——片段不在 0、或裁过入点（`sourceStart`，`TimelineCore.swift:26`）时整组字幕错位。
- **讲解视频的字幕只在旁边**：`.srt` 单独落盘（`ExplainerComposer.swift:804-805`），
  工程 `buildProject` 只建画面与旁白两条（`:911-932`）——成片 mp4 没有字幕、工程里
  也没有文字轨，发到不支持外挂字幕的平台就没有字幕。`makeExplainer` 已有 `language`
  参数（`BrowserToolProvider+Definitions.swift:812`），没有字幕开关。
- 真实样本只测过 8.3 秒中文；长视频的耗时、混排与粤语质量都没数。

**增量**

- 进度 = 已出结果的音频位置 ÷ 总时长（`result.range.end` 对音频长度），2% 一档；
  取消走 `cancelAndFinishNow()`；任务加 `progress` / `cancelled`；界面显示进度与取消。
- 时间线转写：按起点逐条转写视频 / 音频片段（取音频带时间范围，不整条导出），字幕按
  「片段起点 +（结果时间 − 源内入点）÷ 速度」落轨；速度 ≠ 1 的片段按比例换算。
- 讲解视频：字幕作为文字轨进工程（`.subtitle` 样式）；`makeExplainer` 加 `captions`
  （默认开：烧进成片）；`.srt` 照旧另存。
- 真实长样本：用本机合成语音做一段 ≥ 10 分钟的中文视频，记录耗时（实时率）与内存；
  中英混排各一段，如实记录。

**验收**：偏移换算与进度分档的纯逻辑进 harness；E2E（mock 转写）：片段起点 5 秒 +
源内入点 2 秒 → 首条字幕落在 5 秒；进度单调不减、取消后终态 cancelled 且不落轨；
讲解视频 E2E（E67）断言工程含文字轨、成片抽帧底部有字幕、`captions:false` 时没有。
长样本的数字写回本稿。Debug clean 零警告。

## 6. 统一备份补全（P1 · 存量收口）

**现状依据**

- 备份只有 10 个域（`Features/Settings/BackupArchive.swift:18-28`），最后一次加域是
  2026-10-29（`6976004f`，摘录 + 剪贴板）。此后七十多个版本新增的本机数据一个都不在
  备份里——每一样都落在本机、未登录同步账号就只此一份：白板（`WhiteboardStore.swift:28,62`）、
  定时任务与运行记录（`AgentScheduler.swift:170-181`、`:544-556`）、作业模板
  （`Jobs/JobTemplateStore.swift:14,45`）、技能（`Agent/SkillStore.swift`，目录 + 清单）、
  RSS 订阅（`Feeds/FeedStore.swift:11,24`）、表单自动填充档案
  （`FormAutofill/FormAutofillStore.swift:21-32`）、站点设置（`SiteSettingsStore.swift:237`）、
  权限规则（`PermissionStore.swift:108`）、标签组（`TabGroups/TabGroupStore.swift:90`）。
- 换机 / 重装又没有同步账号时，这些数据带不走；设置页的说明只列了旧的六个域
  （`GeneralSettingsSection.swift:1387`）。
- 摘录 / 剪贴板的做法是对的（条目 + 墓碑一起存，「恢复后同步语义不倒退」，
  `BackupService.swift:108-123`）——新域照这个做。

**增量**

- 新增 8 个域：whiteboards、schedules（任务 + 运行记录 + 作业模板）、skills、feeds、
  formProfiles、siteSettings、permissions、tabGroups；同步域连墓碑一起存。
- 归档版本升到 2（v1 仍可导入；旧版本读 v2 归档时跳过不认识的域）；导入预览按域
  列条数；Merge / Replace 两种模式与现有域一致；自动备份走同一份。
- 密码 / 支付卡**不并入**（已有单独的加密导出，少一个敏感面），设置说明加一句指引；
  对话正文仍不进（既定）。

**验收**：版本兼容 / 域选择 / 计数的纯逻辑进 harness；新建 `tests/backup-e2e.py`：
造数据 → 导出 → 全新数据目录的实例导入 → 各域条数与关键字段一致；v1 旧归档仍能导入；
归档明文里不含密码条目标题（断言归档 JSON）。设置说明与新域名三语齐全
（`check-localization-coverage`）。Debug clean 零警告。

## 7. 会话置顶（P1 · Agent 基础）

**现状依据**

- `Conversation` 没有置顶 / 收藏字段（`Features/Agent/Conversation.swift:3-31`）；历史列表
  只按「今天 / 昨天 / 本周 / 更早」分桶（`AgentHistoryListView.swift:438-458`、
  `AgentHistoryGroup.buckets`，`:475`）。会话一多，常用的那几个每次要靠搜索。
- 会话已有改写重发、分支、搜索、导出 Markdown；「置顶」只在记忆条目上有
  （`AgentSessionStore.swift:1160`）。

**增量**：`Conversation.pinnedAt: Date?`（合成 Codable，旧文件缺键 = 未置顶）；列表顶部
「已置顶」分组（按置顶时间倒序）；行右键「置顶 / 取消置顶」；斜杠 `/pin`；桥
`POST /agent/pin {id, pinned}`。会话是本地数据，不进同步（对话不同步，既定）。

**验收**：分桶（置顶优先、解码兼容）纯逻辑进 harness；封闭实例：置顶 → 优雅退出 →
重启仍在最上 → 取消回到时间分组。Debug clean 零警告。

## 8. Agent 工具补齐：控制台、下载控制、网页应用、语义历史（P2 · Agent 基础 / 融合）

**现状依据**

- **读不到控制台**：只有 `getNetworkLog`（`BrowserToolProvider+Definitions.swift:882`、
  `+PageTools.swift:248`）；console 数据就在 `DevToolsStore.consoleMessages`
  （`DevToolsStore.swift:7`，按标签页收敛），没有工具取——页面报错时 Agent 只能自己
  埋点。
- **下载只能列**：`listDownloads`（`:1309`）、`waitForDownload`（`:1810`）；暂停 / 恢复 /
  移除只有桥端点（`App/AutomationServer.swift:447-449`）。
- **网页应用零工具**：桥有 `/webapps`、`/webapps/add`、`/webapps/open`、`/webapps/delete`
  （`AutomationServer.swift:718-721`、`:2789-2797`），工具定义里没有任何 web app 引用
  ——「把这个站点装成应用」这件事 Agent 做不了。
- **语义检索只对会话开放**：`searchHistory` 是词法匹配（`+PageTools.swift:1109-1127`）；
  语义索引覆盖 history / bookmark / excerpt / highlight / conversation
  （`Search/SemanticIndexCore.swift:17-23`），只有 `searchConversations {mode:"semantic"}`
  用到（`:1065-1066`）。

**增量**：`getConsoleLogs {level?, limit?, filter?}`（只读，当前标签页作用域）；
`manageDownloads {action: pause|resume|remove, id}`；`listWebApps` /
`installWebApp {url, name?}` / `openWebApp {id|url}` / `closeWebApp {id}`；
`searchHistory` 加 `mode:"semantic"`（复用语义索引，标明命中来源）。工具夹具同步
（`tests/fixtures/tool-names.txt`、capture-actions、定向登记）。

**验收**：各工具契约进 agent-eval（假端点确定性）；E2E：安装 → 打开 → 关闭 → 删除；
下载暂停 / 恢复与桥端点同一实现；`searchHistory` 语义模式返回带来源标注的命中。
`check-capture-actions.py` / `check-targeted.py` 通过。Debug clean 零警告。

## 9. GPC 补请求头（P2 · 隐私 · v0.8.95 件 6 的订正）

**现状依据**

- 0.8.95 的 GPC 只有 JS 属性：开关打开时在文档起点注入
  `navigator.globalPrivacyControl = true`（`Features/UserScripts/UserScriptLoader.swift:49-53`、
  `Features/UserScripts/gpc-signal.js`），设置文案写明「没有请求头」。
- SDK 里有公开接口：`WKWebpagePreferences.globalPrivacyControlEnabled`（macOS 27+，
  `WebKit.framework/Headers/WKWebpagePreferences.h:148`）——「both
  navigator.globalPrivacyControl and the Sec-GPC: 1 request header are active for the
  main frame, its subframes, and their subresources」。本机与 CI 都是 27。
- 项目最低系统是 26.5，所以要做可用性分支；26.x 保持现状。

**增量**：开关打开时，在既有的 `decidePolicyFor … preferences:` 包装
（`WebView.swift:2740-2746`）里对主框架导航设 `globalPrivacyControlEnabled = true`
（`#available(macOS 27, *)`）；26.x 保留 JS 注入作为回退；应用窗与弹窗同样套用；
文案改为「macOS 27 起同时发送 `Sec-GPC: 1` 请求头，更早系统只有 JS 属性」；桥
`GET /settings/gpc` 报 `header: true|false`。

**验收**：`site-js` E2E 扩一条：开关开 → fixture 服务端记录到主文档与子资源请求都带
`Sec-GPC: 1`，关闭后没有；JS 属性两条路径都为 `true`。本地化覆盖检查通过。
Debug clean 零警告。

## 10. execution-e2e 按块前台清单（P2 · v0.8.94 件 8 的欠账）

**现状依据**

- 33 个块里只有 MUSCLE12 借前台（`tests/execution-e2e.py:896`
  `FOREGROUND_MUSCLES = {12}`）；0.8.94 规划的「给每个块标一次是否需要前台」只落了这一块。
- 运行器默认仍 `--activate`（`tests/run-targeted.py:107`）；7 个套件还有 `isActive`
  硬闸（batch-content、batch5、batch6、browser-batch2、password-autofill、permissions、
  remote-batch4），agent-eval 的 E67 / E69 / E70 / E71 也硬检前台。

**增量**：后台实例上整轮实跑 33 块，把真正依赖前台的块逐个改成「块内借用-归还」，
`FOREGROUND_MUSCLES` 按实测收敛；每块打印是否借用与时长；运行器 `full` 默认不激活；
7 个硬闸逐个确认是否还需要（多数改成「需要时借用」）。

**验收**：安装版开着时整套跑通；日志每次借用都有归还行；**如实报告总借用时长**。

---

## 需要你点头 / 配合

1. **语言包**（我不替你触发）：① 字幕翻译用到的语言对（中↔英）——第一次要你在系统弹窗
   里点同意；不装就只交付 mock 管线。② 英文视频的转写同理（zh-CN 已装）。
2. **件 10 的实跑会借用前台**：需要你在场，每次几秒，如实报总时长。
3. **备份范围**：件 6 的域清单可增删；密码 / 支付卡我建议不并入（已有单独的加密导出）。
4. 仍悬着的两件不变：公证凭据；数据库密码轮换。
5. **积压的目测**（发版说明里汇总一份）：0.8.90 的五个面、0.8.91 的截图 / 贴图 /
   右键 / 悬浮球、0.8.92 的同步说明、0.8.94 的 Safari 开发菜单、0.8.95 的中文界面与
   代理设置；本版新增：网页应用窗口、字幕列表。

## 不做（本版）

- 网页通知 / Web Push：SDK 头文件里没有 `WKUserNotificationController`，0.8.95 的结论
  维持。
- 独立进程 / 独立 Dock 图标的网页应用；开机自启的登录项。
- 电子书库与推广位进备份（体积 / 域太大，另排）；对话正文进备份（既定）。
- 网页深色模式：SDK 没有主题接口，现有「按站点反色」是唯一路径，不立项。
- 拼写检查开关：`WKWebView` 没有公开开关（只有旧 `WebView` 类暴露），维持不碰。
- 代理 PAC / 认证；发布通道；Console 持久化与网络节流（无公开接口）。
- APNs / Widget、passkey、公证、对话跨设备、iOS 读同步数据（既定）。

## 过期候选（取证误报或已交付，勿再规划）

- **代码块复制**：已有（`Views/Components/MarkdownRendererView.swift:345`「Copy code」）。
- **`makeExplainer` 的旁白语言**：已有 `language` 参数（`Definitions.swift:812`）。
- **网页通知**：SDK 无公开接口（同上）。
- **网页深色模式 / 拼写检查**：无公开接口（同上）。
- 密码自动填充、地址与支付卡填充、密码健康与泄露检查、证书详情、打印、截图 OCR、
  标签组与标签卸载 / 自动挂起、整页查找：全部已有（逐项对过代码）。

## 批次

1. **件 1 + 件 2**：网页应用窗口（下载 / 上传 / 权限 → 弹窗 / 对话框 / 钓鱼 → 窗口位置 → E2E）。
2. **件 3 → 件 4 → 件 5**：字幕列表与双语轨 → 批量翻译 → 转写收尾 / 讲解视频。
3. **件 6、件 7**：备份补全、会话置顶。
4. **件 8、件 9**：工具补齐、GPC 请求头。
5. **件 10**：你在场时跑。
6. 收尾：What's New、Release clean 零警告、目测清单。

## 风险

- **网页应用窗口**：抽取共用对象会动主窗口路径——抽不动就单独落精简实现；OAuth 弹窗是
  独立窗口（与主浏览器同一条路）。窗口位置记忆可能与 SwiftUI 的场景位置保存打架，
  探针先行。
- **字幕**：翻译与转写都要语言包；逐条翻译会丢上下文（并句再译）；时间线逐片段转写比
  「导出后整条转写」多几次准备，但不用先导出。质量如实记录。
- **备份**：新域导入后要盖戳才会同步出去（与现有域同一口径）；归档 v2 向后兼容。
- **GPC**：接口仅 macOS 27+，26.x 行为不变；请求头对子资源同样生效，个别站点可能
  改变行为——开关默认关。
- **件 10**：借用前台会短暂打断你正在做的事。

## 闸门（发版前）

- 每件的定向检查登记进 `tests/targeted.json` 并全绿；harness 全过；Debug clean 与
  Release clean 零警告；perf-probe（Release 口径，需要你在场）。
- 发版矩阵 = `run.sh` + `release-smoke.py` + 当版定向检查；全量只在点名时跑。
- CHANGELOG 只走 `scripts/changelog.py`；发版只在用户说"发"时触发。

## 最终闸门（2026-12-06 实测）

- harness **5054/0**；Debug clean 与 Release clean **零警告**。
- 定向：`webapp-window` **27/27**、`webapp-launcher` 17/17、`site-js` **12/12**（含文档与
  子资源的 `Sec-GPC: 1`）、`videopro-subtitles` **35/35**、`backup` **31/31**、`tools`
  **20/20**、`safebrowsing` 37/37、`release` 冒烟 **39/39**。
- **后台实例整轮 190：191/191**（`activated: 0`，仅 MUSCLE12 借前台）。
- `perf-probe` Release **7/7**（冷启动首窗 273ms / 41 标签恢复 40ms / 懒建 0）。
- 用户基线未变（`aiActiveProfileID` = `3A07FA2D-…`、钥匙串 212 条）；无残留假端点/端口。

## 待你（发版前）

1. **目测**（发版说明里汇总一份）：0.8.90 的五个面、0.8.91 的截图/贴图/右键/悬浮球、
   0.8.92 的同步说明、0.8.94 的 Safari 开发菜单、0.8.95 的中文界面与代理设置；
   本版新增——应用窗（下载/选文件/弹窗/对话框/钓鱼警告/窗口位置）、字幕列表与译轨、
   讲解视频字幕、备份导入、会话置顶、GPC。
2. **字幕翻译真引擎**：E2E 用的是假引擎（不碰语言包）；真翻译要翻译语言包（中↔英），
   第一次系统弹窗要你点。转写的长视频/中英混排/粤语质量仍只有 8.3 秒样本的结论。
3. 悬着的两件不变：公证凭据；数据库密码轮换。

## 实施记录（2026-12-06，分支 `feat/v0.8.96`，只提交不推送）

| 件 | 提交 | 验证 |
|---|---|---|
| 1 网页应用窗口：下载/上传/权限 | `e3989e59` | `WebAppWindowView` 接上两个 `didBecome` 回调 + destination + 完成/失败回执（同一个 `DownloadStore`，排队/暂停恢复照旧）；选文件与媒体/定位提示抽成 `WebFilePicker` / `WebPermissionPrompts` 与主窗口共用；桥新增 `/webapps/window`（url/title/frame/委托在线/最近一次权限决定）与 `/webapps/eval`、`/upload-intent`。E2E **18/18**（下载落 `<dataDir>/downloads`、站点规则拒绝定位、上传意图交文件）；启动器 E2E 17/17 回归；clean 构建零警告。**偏离**：定位/媒体的实时请求会先碰系统 TCC（无人值守会挂），E2E 只验存储往返与"应用窗按规则拒绝"（由弹窗拒绝证明同一委托路径），真机授权留用户在场目测 |
| 2 应用窗：弹窗/对话框/钓鱼/窗口位置 | `15dd9eab` | `createWebViewWith` 与主窗口同一决策树（脚本/带尺寸 → 真弹窗，站内留窗，站外交默认浏览器）；alert/confirm/prompt + 证书质询 + 钓鱼警告（`SafeBrowsingWarningView` 抽成闭包版，主窗口回归 37/37）；窗口位置按应用记（`WebApp.windowFrame` + 移动/缩放观察者 + 重开恢复）。E2E **29/29**（opener 回跳、站点弹窗拒绝、对话框策略、钓鱼警告与离开、位置恢复）。**踩到的**：实现 action 侧导航策略后 WebKit 不再自动把附件转下载——补 `decidePolicyFor navigationResponse` 对 `!canShowMIMEType` 显式 `.download` 才恢复 |
| 3 字幕列表与双语轨 | `94d18392` | `SubtitleEditingCore`（合并/拆分/改时间/CJK 拼接，harness +16）；`SubtitleListEditor`（逐条改字/入出点、合并/拆分/删除/跳转、轨名可改）；导入可选轨或新轨、导出单轨或双语（`mergeBilingual`）；命令 `addsubtitles {track?,newTrack?}` / `exportsubtitles {track?,bilingual?}` / 新 `subtitles`（list/merge/split/retime/delete/rename）；工具与桥的动作表同步。E2E **23/23**（双轨导入、按轨/双语导出、列表五种操作）；harness 5034/0 |
| 4 字幕端上翻译 | `efd764bf` | `SystemTextTranslationService.translate(batch:)`（按 `clientIdentifier` 回填、空串不发请求、mock 兼容）；`SubtitleTranslationJobs`（长任务：进度/取消/逐条缓存，译轨样式上移小一号）；编辑器「Translate Subtitles…」+ 进度条/取消；工具 `translateSubtitles`/`translateSubtitlesStatus`（320 个工具，夹具已刷新）；桥 `/videopro/subtitles/translate`(+status)。E2E **28/28**（假引擎译轨、时间一致）。**偏离**：逐条批量翻译（1:1，时间轴不变）——"并句再译、按字符拆回"会切在词中间，实现时否掉 |
| 5 转写进度/取消 + 讲解视频字幕 | `af2d22f8` | 转写进度（`result.range.end` ÷ 总时长，2% 一档）与取消（`cancelAndFinishNow`）；任务加 progress/cancelled + `cancel` + DEBUG 假任务；编辑器逐片段转写（音频带源内范围）并按「片段起点 +（结果 − 入点）÷ 速度」换算（`SubtitleTiming`，harness +5）；讲解视频字幕进工程文字轨（`.subtitle` 样式，烧进成片），`captions:false` 可关。E2E **35/35**（假任务进度/取消、讲解视频 captions 开/关的工程检查）。**修**：视频转写的语言包检查要在取音频之前（否则坏文件先报 ffmpeg） |
| 6 统一备份补全 | `2a07b351` | 归档 v2（v1 仍可导入）：白板 / 定时任务+作业模板 / 技能（文本文件）/ RSS 订阅 / 表单档案 / 站点设置 / 权限规则 / 标签组 8 域，Merge/Replace 各自语义；设置页说明同步更新；桥补 `/feeds`。E2E **31/31**（播种→导出→新目录导入→逐域断言→再导出计数；v1 兼容）；harness 5050/0 |
| 7 会话置顶 | `da655166` | `Conversation.pinnedAt`（可选，旧文件缺键为 nil）；`AgentHistoryBucketing` 抽成纯逻辑（置顶按置顶时间倒序、其余日期桶）；行内 pin 徽标 + 右键 Pin/Unpin；桥 `/agent/pin`。harness +4 |
| 8 Agent 工具补齐 | `e730aad9` | `getConsoleLogs`（按标签页、级别/文本过滤）、`manageDownloads`（暂停/恢复/移除）、`listWebApps`/`installWebApp`/`openWebApp`/`closeWebApp`、`searchHistory {mode:"semantic"}`；工具 314 → 320，夹具刷新。工具链 E2E **20/20**（安装→列出→打开→关闭、控制台、下载控制失败语义） |
| 9 GPC 补请求头 | `6da07320` | 主窗口在 preferences 决策里按设置设 `globalPrivacyControlEnabled`（macOS 27+）；应用窗在**创建时**把默认 preferences 带上（只实现新版策略时定位/媒体委托不被调用，实测挂住——保留旧版策略）；弹窗同样在创建时带上；设置文案与桥 `/settings/gpc.header` 更新。site-js E2E **12/12**（文档与子资源都带 `Sec-GPC: 1`，关闭后没有）；应用窗 E2E 27/27 回归 |
| 测试守卫修复（独立） | 见下 | `e2e_guard.is_installed` 的 marker 带尾斜杠、`process_bundle` 不带——`kill_dev_instances` 会把 `/Applications` 的正式版一起 SIGKILL（2026-12-06 实际发生一次，已修并核对用户基线未变：`aiActiveProfileID` 与钥匙串 212 条） |
| 10 execution-e2e 按块前台清单 | `2d1591b9` + 本批 | 后台实例整轮实跑 **191/191**（`activated: 0`，只有 MUSCLE12 借用前台）——`FOREGROUND_MUSCLES = {12}` 由实测坐实；`run-190.sh` 默认不再激活（`DESIRE_190_ACTIVATE=1` 可回到整段前台）；**踩到的**：MUSCLE8 的 workspace 恢复落在投递会话所在窗口（用户窗口），会换掉 fixture/flaky 标签——MUSCLE9/13 补了「找不到就重开」的兜底，readURL 断言带失败现场；守卫 `is_installed` 的尾斜杠事故另见 `bc39302a` |

