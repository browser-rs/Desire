# 架构决策（勿回退、勿重复踩坑）

> 2026-12-13 从 `AGENTS.md` 整段搬来（AGENTS 瘦身），内容原样保留。标题索引在 `AGENTS.md`「架构决策索引」。每条都是实测收敛的结论：动到对应区域前先读那一条，不要凭直觉重做；新结论按同样格式追加到对应小节。

## 架构决策（勿回退、勿重复踩坑）

- **内置 `desire://` 绝不交给 WKWebView 加载（2026-12-17 v0.9.34 实测）**：
  `Tab` 在 SwiftUI 视图挂载前就会创建 `WKWebView`，此时 `navigationDelegate` 还是 nil；
  把 `desire://tools/videoEditor` 之类 URL 直接 `webView.load` 会被 WebKit 当成外部 scheme
  调用 LaunchServices，按 `desire` 默认 handler 拉起 `/Applications/Desire.app` 并打开
  对应深链（跑 video-* 测试时正式版被打开 VideoPro）。规则：内置页面一律经
  `InternalPages.open` 在 SwiftUI 侧渲染；`InternalURLPolicy.shouldLoadInWebView` 守卫
  `Tab.init`/session 恢复，`TabManager.addTab` 负责路由内置 URL，WebView 导航策略遇到
  `desire://` 直接 cancel + 回调宿主路由（`onOpenInternalURL`），绝不 `webView.load` 或交给
  外部打开。
- **新窗口必须分两类处理（带显式尺寸的 OAuth 弹窗 vs 普通新标签）**（2026-10-20 crates.io 登录实测；2026-12-19 修正分类）：
  只有 `windowFeatures` 带显式尺寸/位置（`width`/`height`/`x`/`y`，如 crates.io
  `window.open('/github-auth-loading.html', '_blank', 'width=1000,height=450,…')`）的窗口才返回
  **真弹窗 webview**（`PopupWindowController`：拿 WebKit 给的 configuration 建
  WKWebView 放进独立窗口，opener/cookie/进程池自动接好；`window.close()` 经
  webViewDidClose 关窗）——OAuth/SSO 回跳页靠 `window.opener.postMessage`
  交回授权码，**把它转成普通标签会让 opener 为 null，登录静默永远完不成**
  （crates.io "Log in with GitHub" 就是这么坏的：回跳页看着是空白，实际它什么都
  没做）。普通 `target=_blank` 与**无尺寸** `window.open`（Google 搜索结果/广告、
  站点脚本新开链接等）一律由宿主转新标签——按 `navigationType == .other` 一刀切
  会把大量普通链接误开成独立弹窗窗口（2026-12-19 用户实测 Google 搜 trae 首个结果）；
  宿主转标签时短暂吃掉页面探针的 null 上报，避免虚增“已拦截弹窗”。诊断手法：
  `/execute` 读 `window.opener` + 页面 outerHTML（空文档 + URL 有值 = 弹窗被转标签
  的典型现场）。
- **运营发布节奏护栏是本地策略，不是平台限流（2026-12-19 v0.9.41 P-13）**：
  `PromotionCadenceCore/Store/Service` 按 accountID 本机保存 24h/7d/最小间隔（独立
  `storage/promotion.cadence.local.json`，不进同步域、不含正文/密钥）；窗口按滚动时间
  `(now-window, now]`，仅 `submitting/pendingModeration/outcomeUnknown/verified` 计数，
  旧 attempt 无 `submittedAt` 回退 `updatedAt/createdAt`，`attempt` 在进入 `.submitting`
  同一事务写 `submittedAt`；`create` 与 `approveAndSubmit` 双闸门重读最新 attempts，
  approve 被拦置 `invalidated` 且零页面/POST；未配置策略零行为变化；损坏配置 fail-closed
  `cadence-config-unreadable`，需 `reset-config confirm=true`（或显式合法 set）恢复；UI/桥
  只展示本地 preview/用量，不冒充平台配额、不自动发布、不改平台请求。
- **Web App manifest 更新只改 manifest 字段，检查无 Cookie、历史可回滚（2026-12-19 v0.9.41 B-12）**：
  检查更新用同源已保存 `manifestSourceURL` 或 startURL 回退，复用 `WebAppManifestService` 的
  ephemeral/无 Cookie/5s/1MB 抓取；结果只在内存建 10 分钟计划，不写盘；`WebAppManifestUpdateCore`
  按 name→startURL→scope→display→themeColor→backgroundColor→icon 稳定 diff，startURL/scope/display
  标 breaking，应用/恢复都要求 confirm；用户自定义显示名（`app.name != manifestName`）保留，只更新 manifestName。
  apply 前先核对 app+图标摘要 base snapshot（变化 `plan-stale`），并把旧 manifest/图标存入
  `StorageRoot/WebApps/manifest-history/<appID>/`（最多 3 条，原子写+.bak）；新图标失败保留旧图标并告警；
  恢复前自动保存 `pre-restore`。只改 manifest 派生字段/图标，保留 id/shareSession/独立 data store/窗口/启动器；
  新 scope 不覆盖 lastURL 时清空恢复点；删除 app 清历史与图标；历史/桥不返回图标二进制或页面 HTML。
- **会话 JSON v2 分离 live/archive/压缩账本，导入统一重映射并写伴生归档（2026-12-19 v0.9.41 A-12）**：
  `desire-conversation/2` 的 `messages` 只放 live，`archivedMessages` 去重保存归档，`compactedUsage` 保留真实账本；解码兼容 v1、v2 总条数（live+archive）≤5000、字节 ≤20MB、live 至少 1 条；remap 跨 live+archive 统一映射消息/工具调用/引用/候选 id（人工重复 id 去重），import 先校验再写新会话伴生归档（失败清理不留残档），再保存会话/切过去；归档写失败返回错误；导出/导入不新增同步域、不泄露正文到日志。
- **DPP 选择器健康证据只在已安装且指纹匹配的显式预览留存脱敏摘要（2026-12-19 v0.9.41 F-12）**：
  `DPPSelectorHealthCore/Store` 存本机 `StorageRoot/dpp/selector-health.json`（每适配器 ≤10 条、30 天、≤256KB，原子写+.bak）；只保存 path/role/selector/state/count/visibleCount/errorCode 与 host/pageState，不存页面文本、输入值、rect、URL query、错误原文；只在预览指纹与已安装适配器完全一致时记录；替换/恢复/删除适配器清空该适配器证据；文件损坏 `corrupt-selector-health` 只告警不阻断预览；旧记录在新指纹下标 stale 不作 fresh。
- **待跑队列 pending 同源去重/来源上限不改变全局队列语义（2026-12-19 v0.9.41 W-13）**：
  `ResidentQueueDedupeCore` 对仍在 pending 的条目先按 dedupeKey 去重（`duplicate-queued` 优先），再全局 50 上限（`queue-full`），再同 sourceKey pending ≥5（`source-queue-limit`）；取消/出队后重入；`Entry` 可选 sourceKey/dedupeKey 手写 Codable 兼容旧 JSON；`BackgroundAgentRunner` 对 scheduled/event/background 默认生成来源键与 SHA-256 请求键（不含 prompt 明文），interactive 默认无键；桥/UI 不回显 prompt，运行中由租约/幂等键保护而非 pending 去重。
- **VideoPro `.dtl` 保存走临时文件校验+`.bak`/3 代历史事务，损坏目标默认拒绝（2026-12-19 v0.9.41 V-13）**：
  `VideoProjectSaveCore/Service` 编码回读→临时文件回读→旧 `.bak` 轮入隐藏 `.<name>.history/`（3 代）→旧目标写 `.bak`→原子替换→替换后回读/失败回滚；目标损坏默认 `target-corrupt` 零写，`allowReplaceCorrupt=true` 才保留旧损坏字节为 `.bak` 并 warning；restore 需 confirm，先存 `pre-restore`，再校验备份/写回/加载打开编辑器；只碰 `.dtl`/`.bak`/历史目录，不改素材；保存成功才清草稿，失败保留草稿。
- **ImagePro 项目级链接源重链按同名+尺寸+哈希分类，批量应用一步 undo 且不改源（2026-12-19 v0.9.41 I-12）**：
  `ImageSourceRelinkCore/Service` 只处理无 textSpec/shapeSpec 的 linked/missing 层；扫描文件夹 ≤4 层/≤3000 文件、跳过隐藏与符号链接，候选每行 ≤8、行 ≤200、plan 10 分钟；唯一哈希精确匹配 matched，同名同尺寸不同哈希 changed（需 `acceptChanged`），多候选 ambiguous、尺寸不符 invalid，`ambiguous/missing/invalid/unreadable` 不批量应用；apply 重读候选校验哈希/可读性/尺寸后全量校验再一次性 `applySourceRelinkBatch`（一步 pushHistory/commit，保留变换/效果/蒙版），源文件只读。
- **办公文档属性脱敏只清 docProps 并保留正文/批注/修订/宏，输出新文件且回读校验（2026-12-19 v0.9.41 O-14）**：
  `OfficeMetadataCore/Service` 只支持 `.docx/.pptx/.xlsx`，旧格式/OLE/加密拒绝；inspect 只读预览 core/app 字段与自定义属性名称/长度（不回传自定义值、不写盘，坏 XML 仅警告）；sanitize 清除 core 个人/追踪字段、app Company/Manager/HyperlinkBase/Template、移除 `docProps/custom.xml` 及 rels/Content_Types 引用，保留 title/subject（按选项）、正文/批注/修订/宏（宏保留、签名将失效仅警告）；输出必须新文件且非源/`.bak`/历史目录，临时解压重打包+`unzip -t`+临时副本回读校验后原子移入，失败清理、源不改。
- **Web App 窗口用系统原生标题栏，别自绘浏览器式工具条（2026-12-19 用户实测反馈）**：
  `WindowGroup(id: "webapp")` 不要再挂 `.windowStyle(.hiddenTitleBar)` + 自绘
  chrome——系统红绿灯仍占着标题栏那一条，自绘工具条会落在它下面，叠成
  「红绿灯一行、返回/刷新/标题/关闭又一行」的双层头（用户截图反馈“很奇葩”）。
  应用窗只保留 macOS 原生标题栏（红绿灯 + `.navigationTitle(title.isEmpty ? app.name : title)`），
  内容紧贴标题栏，外观对齐 Chrome 安装的 Web App。去掉工具条后导航能力不能丢：
  `WebAppWindowView` 订阅 `CommandBus`，仅在 `webView.window === NSApp.keyWindow`
  时处理 `.goBack` / `.goForward` / `.reload` / `.forceReload` / `.stopLoading` /
  `.zoomIn` / `.zoomOut` / `.actualSize` / `.closeTab` / `.closeWindow`，与触控板
  前进后退手势互补；`PWADisplayCore.chromeMode` 只保留作 manifest display 分类/
  桥回显（`/webapps` 的 `chromeMode` / `chromeVisible` 字段兼容），不要再拿它在
  视图里拼自绘 chrome。
- **弹窗拦截：站点规则与「拦无手势弹窗」各管一段，默认关（2026-12-14 ①-1）**：
  两道闸——站点规则 deny 在开窗决策树里拦（有回调、能精确计数；`target=_blank` 走的是导航
  策略里"直接开标签"的捷径，**那条捷径上也要查站点规则**，v0.8.80 起漏了两年）；「拦截无用户
  手势的弹窗」是引擎偏好 `javaScriptCanOpenWindowsAutomatically = false`——WebKit 在页面侧就
  拦掉、宿主没有回调，页面只看到 `window.open` 返回 null，所以计数靠 page world 探针
  （`popup-probe.js`）。站点 deny 时引擎保持放行（每次尝试都走到决策树，计数才准），站点
  allow 压过设置（误拦之后的出口）。**默认关**：独立小程序 spike 实测「点击 → 异步回调里再
  开窗」在 XHR、≥1 秒定时器、读完 fetch 响应体之后都被拦——与 Safari 同源，但登录流程确实有
  这类写法（判据 (c) 不成立 → 默认关，见 v0.9.21 规划稿）。偏好同步点：创建期 + 主框架导航
  **决策点（提交前；didCommit 才改，页面加载即 window.open 会漏网）** + didCommit +
  `updateNSView` + 设置 / 站点规则变化通知；视图创建之后改这个偏好仍生效（实测）。
- **视频全屏 = WebKit 原生 element fullscreen + `WebViewContainer`**
  （2026-09-20 实测收敛；此前三轮返工的真根因）：
  - `isElementFullscreenEnabled = true` 必须保持。WebKit 会自建覆盖整屏的
    `WebCoreFullScreenWindow`，把页面视口放大到整屏，视频层随之铺满。
  - **任何覆盖 `Element.prototype.requestFullscreen` 的注入脚本都会废掉
    全屏**——历史 shim 正是这么把全屏降级成"CSS 把元素钉在 webview 视口"，
    于是视频只有网页区域大小、四周黑边。最小宿主对照实验：同页面不注入
    shim → `WebCoreFullScreenWindow` + 视口 2560x1440；注入同一份 shim →
    `fullscreenState` 停在 notInFullscreen、视口不变。**勿再注入全屏 shim**。
  - `WebView`（NSViewRepresentable）**必须返回 `WebViewContainer`，不要直接
    返回 webview**：SwiftUI 每轮布局都会重设"它返回的那个视图"的 frame——
    包括 webview 已被 WebKit 搬进全屏窗口之后。实测帧序列 1262 →
    1440（WebKit 设置正确）→ 1262 → 0×0（SwiftUI 用旧标签区尺寸盖回去），
    结果全屏视频锁死在过期视口（黑边）或页面渲染成 0×0（黑屏）。容器方案
    下 SwiftUI 只动容器、webview 靠 autoresizing mask 跟随，全屏期间没有
    应用侧代码再碰 WebKit 的几何。
  - **禁止**在全屏中手动改 webview frame：实测 WebKit 会把它重置成 0×0
    （黑屏）。
  - **窗口全屏与站点整屏必须分开判**（2026-09-21 现场指令）：原生窗口全屏
    （⌃⌘F）**保持标签栏/工具栏可见**——全屏浏览不能切标签等于没法用；只有
    **站点自己发起的整屏**（视频/元素全屏 = WebKit 自建的
    `WebCoreFullScreenWindow`）才收起 chrome。实现：ContentView 两个独立标志
    （`isWindowFullScreen` 只管标签栏给红绿灯留的边距，`isSiteFullScreen` 才收
    chrome），由 `NSWindow.didEnter/ExitFullScreenNotification` **按窗口身份**
    区分（`Self.isSiteFullscreenWindow(_:hosting:)`）。原先只用一个
    `isFullScreen` 一视同仁地收 chrome，用户实测"全屏时没有 tab 栏，很难用"。
    注意：站点整屏只认 `WebCoreFullScreenWindow` 类名；其它窗口（Web App、
    Agent、设置等）进入原生全屏不改变浏览器状态——2026-12-24 修复过
    "Web App 全屏导致浏览器也收起导航栏"，根因是曾用 `window !== hosting`
    把所有非宿主窗口都当成站点整屏。
  - VisionKit 图像分析（Live Text）已关（`config.setValue(false, forKey:
    "systemTextExtractionEnabled")`）：WebKit 对视频帧自动跑文本提取并在
    webview 里装 VKC 浮层，该浮层在布局过渡中以 0×0 bounds 算出 NaN
    contentsRect → `_NSViewValidateGeometry` 断言直接杀进程（2026-09-20
    崩溃报告）。Desire 没有 Live Text UI，勿再打开。
- **视频广告拦截规则是热插拔的（2026-09-20）**：CSS/JS 由
  `VideoAdRulesStore` 按 **本地覆盖 > 远程包 > 内置** 解析，注入时（新 webview /
  每次导航）才取值。改规则不用重新构建：改 `~/Library/Application
  Support/Desire/VideoAdRules/<site>.css|.js`（或远程包的 `remote/source.txt`
  指向的 rules.json）→ 设置里点“重新加载” → 刷新页面。注入是代数化的
  （CSS `data-gen`、JS `window.__desireRulesGen`）：导航时补投新代数，避免
  user script "创建 webview 时定格"导致新规则进不了已开的标签页。
  **信任边界**：远程包的 JS 默认不生效（会在页面上下文执行），必须显式打开
  “信任远程规则脚本”；没有配置源时缓存的包一律不参与解析。
  脚本清单里各站自己有 `window.__desire*` 一次性标志位，代数变化时由包装器
  清掉以重跑——新增站点脚本必须保留这个 guard 名对应关系（`VideoSite.guardFlag`）。
- **应用内强调色只能用 `.tint` 系样式，禁止 `Color.accentColor`**（2026-09-20）：
  `Color.accentColor` 既不跟随 macOS 系统强调色也不跟随 Desire 设置里的强调色
  （实测 `.tint(purple)` 环境下它仍返回 SwiftUI 默认蓝 #009DFF）——`.tint` 只对
  系统控件生效，自绘的胶囊/描边/图标会一直是默认蓝，于是"主题色在标签栏没应用"。
  需要 ShapeStyle 的地方写 `.tint` / `AnyShapeStyle(.tint.opacity(x))`；三目里混
  非强调色时用 `AnyShapeStyle(...)` 包两侧；确实要 `Color` 值（如
  `LinearGradient(colors:)`）就由调用方把 `settings.accentColor.color` 传进去。
  每个独立窗口/面板（设置窗、Agent 浮窗、截图层、引导页）都要在根视图自己挂
  `.tint(...)`——ContentView 的 tint 不跨 scene。
- **菜单栏入口用 NSStatusItem，别用 SwiftUI `MenuBarExtra`**（2026-10-15 v19）：
  本应用里 `MenuBarExtra(isInserted:)` 只要绑**动态值**就会在启动进入无限图更新
  循环——@AppStorage 与 @Published 实测都中招（主线程 100%、`makeMainMenu` 反复
  重建、自动化桥无响应）；二分验证：去掉绑定或把场景移出 `body` 即恢复。宿主改为
  `MenuBarQuickEntryController`（status item + NSPopover）：不参与 SwiftUI 场景图，
  且弹窗能代码收起（打开 Agent 面板前先收弹窗，key window 归还浏览器窗口）。
  显隐开关 = UserDefaults `general.showMenuBarExtra` + `UserDefaults.didChange`
  观察（设置页与 defaults 两端即时联动）。配套两条：
  ① `AgentPanelVisibilityStore` 登记键统一为 `tabManager.sessionKey`
  （"session-<uuid>"）——通知深链按这个键读，此前写点混用裸 UUID，
   面板已开时通知还会再 toggle 一次把面板关掉；
  ② 跨窗口亮面板走 NotificationCenter + 按"持有投递目标会话"收敛，
  **别走 CommandBus**（它有 `hostingWindow === NSApp.keyWindow` 守卫）。
  菜单栏 AX 探针 = `tools/axextras.swift`（extras 子树，`axpress.swift` 只走窗口树）。

- **App Sandbox 有意关闭**（`ENABLE_APP_SANDBOX = NO`、entitlements 为
  空）：Agent 功能要执行系统命令，沙盒做不到。**禁止**以"安全修复"
  名义重开沙盒——重开 = Agent 全部系统级能力失效。见上文 Key
  Conventions。
- **窗口关闭/退出的三条实测事实（2026-10-16，"关窗即归档"那批的现场）**：
  ① **AppKit 在终止流程里会给窗口补发 willClose**（`applicationShouldTerminate`
  之后、进程退出前，日志里是 "finishing close"，ContentView 的观察者照跑）
  ——任何"关窗时做副作用"的代码必须排除 `isTerminating`，否则退出路径会把
  索引里已写好的全部活动窗口会话变成采纳不到的死键；
  ② **SwiftUI 关窗后 manager 实例滞留 + 离屏快照等一次性实例**会留下
  **无会话键的空 manager**（`close:` 日志里是 `others=[nokey/0t]`）——
  "还有别的活窗口吗"**不能按存活 manager 计数**，判据看"别的 manager 里
  有没有标签的 webview 挂在活窗口上"；
  ③ **关最后一扇窗**的会话文件要留在 storage（归档了，采纳侧
  `mostRecentSessionKey` 的"跳过无文件的 key"会把整次恢复滤成空白窗口）。
  诊断入口：`/usr/bin/log show --predicate 'subsystem == "me.siwi.Desire"
  AND category == "tabs"'` 里的 `close: key=… others=[…] terminating=… archived=…` 行。
  另：应用窗口不在当前 Space/屏上时 **AX 窗口列表为空、CG 全部 onscreen=false**
  （进程活着、桥正常）——AX 探针查不到窗口不等于窗口不存在，先 `open -a` 激活再看。
- **有 sheet 挂着时 `terminate:` 在问 delegate 之前就中止（2026-12-13）**：主窗口上挂着
  sheet（作业面板、模板面板这类 `.sheet`）且挂稳两三秒后，`NSApp.terminate` / ⌘Q /
  SIGTERM 全部被 AppKit 以 "App termination blocked by modal sheet" → "Termination aborted"
  静默拦下，**`applicationShouldTerminate` 不会被调用**——收 sheet 的代码放在那里等于没放
  （开着不到 1.5 秒时 sheet 还没挂完，反而退得掉，容易误判成"偶发"）。规矩：**收 sheet 放在
  发起终止之前**（`AppDelegate.requestTerminate()`：先 `endSheet` 挂着的 sheet、
  `abortModal` 模态框，再 `terminate`）；菜单的「退出」也走 `requestTerminate`
  （`CommandGroup(replacing: .appTermination)`），别留一条直接 `terminate:` 的旁路。
  收完必须再 `sheet.close()`：`terminate:` 自己还会转几百毫秒主循环（状态恢复落盘），
  只 `endSheet` 不关窗口时 SwiftUI 的 `isPresented` 仍是 true，会在这几百毫秒里把 sheet
  **重新挂回来**，照样被拦（首版只 `endSheet` + `orderOut`，简单场景过、作业链 E2E 末尾
  挂）。
  验证：`tests/job-chain-e2e.py` 末尾（面板开着时按真实菜单项退出，`tools/menupress.swift`）；
  判据看 `/usr/bin/log show --predicate 'processID == <pid>'` 里有没有
  "Asking app delegate whether applicationShouldTerminate:"。
- **外层 `.help` 会盖掉子视图自己的提示（2026-12-13）**：`.help` 挂在容器上，子视图再写
  自己的 `.help` / `.accessibilityHint` 是盖不住的——鼠标悬停与无障碍树的 AXHelp 给的都是
  最外层那份。能力页的工具行把工具说明挂在整个 HStack 上，行尾"×N 次调用"的提示从 v0.8.6
  起就没显示过；v0.9.21 ②-1 给行尾开关写提示时才发现（`tools/axdump.swift` 读到开关的
  AXHelp 仍是整行的工具说明）。规矩：**容器的提示只挂在真正需要它的那一块上**（名称 +
  说明的文字），别的子视图各写各的。验证：`axdump` 里该元素的 `help=`。
- **分栏拖拽（0.3.10 终版，用户实测收敛）**：**HSplitView 原生分栏**——
  分屏右栏/MQ 检查器/Agent/DevTools 全部是其子视图，分隔条与拖拽由
  SwiftUI 提供，视图内**零拖拽代码**。宽度协商只走子视图
  `minWidth/idealWidth/maxWidth`，**禁止**面板内部固定 `.frame(width:)`
  （会顶住拖拽）。历史：2026-09-18 HSplitView+WKWebView 曾有
  HoverEventDispatcher 延迟崩溃记录（15d279c 回退），0.3.10 同组合
  实测未复现——旧禁令作废；反过来**系统 `.inspector` 在实机上分隔条
  不可拖**（75734fb 回退原因）。九轮自研机制（冻结/快照/盖布）全部
  因卡顿或宽度失控被否；webview resize 的过场闪是 WebKit 引擎行为，
  与分隔条组件无关，`drawsBackground` 保持默认**不透明**（KVC 关闭
  会破坏旧帧拉伸、加剧闪烁）。
- **本地专属评估用例要自己设访问档，并定期在干净实例上跑**（2026-12-05，E11 / E67 欠账的定性）：
  `pageExtract` / `makeExplainer` / `pinImage` 这类"改变状态"的工具在确认档（0）下会弹
  审批卡，而 `run_case` 只等回复标记——回合必然超时。E11 / E67 / E69 / E70 / E71 此前能过，
  是因为接着 190 套件跑、继承了它开头设的完全访问；封闭实例 + `--fresh` 清空偏好域后档位
  回到 0。现在五个用例开头都调 `ensure_full_access()`。**两条规矩**：① 新写的工具链用例
  别依赖别的套件留下的档位 / 设置；② "本地专属"不等于"不用跑"——补上前置之后 E11 立刻
  暴露出一个从 `cbf0ad35` 就存在的产品回归（出板解析器只认旧的裸数组信封，
  `whiteboard from:"extract"` 一直报"先调用 pageExtract"）。复测入口：
  `bash tests/run-targeted.sh dpp-board capture-contract explainer explainer-batch handoff`
  （约 80 秒）。
- **钓鱼防护（Safe Browsing，v0.8.92 件 5）的几条硬规矩**（决策稿 `docs/SAFEBROWSING-DECISION.md`，
  实施复核在其 §9）：名单是**注册域集合**，只在导航决策点查（`WebView` 的 decidePolicy，
  主框架 http(s)），**不进 WebKit content blocker**（它给不出警告页）；名单缺失 / 超过 7 天
  未更新一律放行——"绝不因为名单缺失而拦站"；关闭时 `verdict` 第一步就返回，启动路径
  零动作（348KB 的 PSL 只在启用后才在后台解析，perf-probe 的启动数字因此不变）。注册域用
  随包的 Public Suffix List 全表（含私有域段：`foo.github.io` 各自独立）；不在 PSL 里的
  建站服务会被整域标记，这是决策稿选的粒度（警告页有"继续访问"）。**Desire 是商业项目，
  名单源的许可必须允许商用**（用户 2026-12-05 明示）：OpenPhish 社区源条款仅限个人 /
  非商业并禁止再分发，**已移除，不要再加回来**；PhishTank 的 FAQ 明写「Is it OK to use
  the API for both commercial and non-commercial uses? — Yes, it is OK.」（12-05 复核原文，
  `https://phishtank.net/faq.php`），代价是要用户自己的 app key——没有 key「每天只能下载
  几次」，所以它做不了内置源；请求还必须带描述性 UA（developer_info.php 原文）。Google
  Safe Browsing API 同样仅限非商业（商业要 Web Risk，按量付费），不进本功能。**不要编造
  报告 / 反馈链接**——PhishTank 整站对脚本 403（curl 一律 403，要核实内容用远程抓取），
  核实不了的渠道就不放。纯逻辑在 `SafeBrowsingCore.swift`
  （harness 52 项）；e2e `bash tests/run-targeted.sh --no-activate safebrowsing`（37 项、
  几秒、不联网：没填 key 就没有任何源，桥 `/safebrowsing` 注入 fixture 名单，`check {url}`
  做只读判定；**真实导航一段在后台实例上就能跑，整个检查不抢前台**，安装版开着也可以跑）。
- **插件系统归一（2026-09-28，档位 B）**：历史上三次平行尝试（Plugin 7/5 →
  SafariExtension 7/9 → 0.3.3 给 Plugin 加 msex 装载器），现只保留 **Plugin
  系统**（`Features/UserScripts/`）——`Features/Extensions/`（SafariExtension
  四文件）已删除，其导入能力转为 **MSExInstaller.installSafariPackage**
  （.safariextension 目录/含 manifest.json 的目录/zip·crx·xpi → 转成 Plugin，
  background 脚本忽略）；Plugins 面板"安装扩展包"按钮统一入口。
  **勿再以"Safari 扩展"名义新建平行系统**；`showExtensions` 命令/
  SafariExtensionPanel 已随之移除。存储的两个坑见下。
- **扩展/插件存储的两个坑（2026-09-21 实测）**：
  - **插件列表 = `PluginStore`（UserDefaults `desire.plugins`），存储后端 =
    `WebExtensionStore`（UserDefaults 的 `desire.webext.storage.<uuid>` 桶）**。
    `WebExtensionRegistry`（`storage.json` 文件那套）是没接线的旧子系统，
    **2026-12-06 已删除**（v0.8.95 复核：全仓零引用）——历史文档里还会看到这个名字，
    别照它写新功能。
  - 插件世界的 `browser.storage` 走 `webext-api.js` 的 RPC，**必须带 `ext`
    （`window.__desireExtID`）**；不带的话宿主 `WebExtensionView ...handleExtensionMessage`
    取到 nil，所有插件的存储会混进共享桶 `desire.webext.storage`（已修，
    勿改回）。`/webext/eval` 没有插件身份，写的也是共享桶。
- **调试面板按标签页收敛（2026-09-21）**：`DevToolsStore` 是 **app 级单例**，
  Console / Network 的每条记录都带 `tabID`（`WebView.tabID` ← `Tab.id`，
  在 `ContentView+WebViewFactory` 扎进去），面板用 `TabScope`
  （current / all / tab(id)）过滤，计数、清除按钮、桥端点都跟着作用域走
  （`GET /devtools` 给作用域计数 + `totals`；`POST /devtools/config` 切 scope）。
  两个坑：① **后台/挂起标签页的 `navigationDelegate` 被置空**
  （`TabManager` 挂起路径），`didStart/didFinish` 不触发，所以"登记标签页"
  必须也从消息路径走（`Coordinator.noteTabInDevTools`）——顺带说明后台标签页
  的 console/network 消息本来就不上报（消息处理器随视图挂/卸），面板里的
  "全部标签页"= 本次会话里被前台化过的那些；② `noteTab` 内容没变时**不要
  发布**，它每条消息都会被调用，无条件写回会让面板跟着日志重绘。
  面板所在标签页由 `DevToolsPanel.onChange(of: tab?.id, initial: true)`
  写进 store（`activeTabID`），`.current` 靠它解析。
- **流式 UI 的性能红线（2026-09-21 实测，用户报"流式输出时卡死"）**：三个坑都在
  Markdown 渲染路径上——① 块解析曾放在 `.task(id: text)` 里 = 主线程，流式时每
  80ms 重解析越来越长的全文；② 内联渲染（每块 5 条正则 + AttributedString）在
  **每次重绘**对所有块重跑；③ 块渲染每次刷新重建上千个子视图（长回答含表格/代码块时
  实测偶发 0.5s 卡顿）。现状：解析在后台且可取消，内联结果按文本缓存（500 条上限），
  并且**块数 > 120 的流式中消息退化成纯文本**（`MarkdownRendererView.isLive`，由
  `AgentMessageBubble.isStreamingTail` 传入），流结束立刻恢复 Markdown。
  **复现/验证手法（可复用）**：假端点加一个 `BIGSTREAM` 模式流式吐 40KB Markdown，
  用聊天面板打开时 `/state` 的往返延迟当主线程探针，并数
  `/usr/bin/log show --predicate 'process == "Desire"'` 里的
  `pending main thread dispatch stuck` 行。**注意两次测量都要在同一实例的第二次运行上
  取**：冷启动首次流式仍有残余尖峰（字体/文本布局缓存未热）。
- **思考过程（reasoning）三条约定**（2026-09-21）：① 字段名有三种——`reasoning_content`
  （DeepSeek / Qwen vLLM）、`reasoning`（OpenRouter 等）、`thinking`，解析时都要认；
  ② **绝不回传**：`encodeMessage` 只发 role/content/tool_calls，把 reasoning 塞回请求会被
  DeepSeek 这类服务直接拒（400）；③ 展示是**折叠块**，流式思考时自动展开、正文一开始自动
  收起，用户手动点过之后不再自动切换（`ReasoningBlock`，`isLive = isStreamingTail &&
  content.isEmpty`）。
- **输入历史记在 `sendMessage`，不是面板里**（2026-09-21 用户需求后又修正）：Agent 输入框
  ↑/↓ 翻的是**按对话**保存的 `inputHistory`（随会话文件落盘，上限 100、相邻去重）。
  最初我把 `rememberInput` 放在 `AgentPanel.submit()`，结果**桥/排队的发送路径绕过了它**
  ——记录点放进 `sendMessage` 并加 `recordHistory`（默认 true = 用户输入；桥/调度传
  false，免得自动化提示词混进用户历史）。↑/↓ 只在输入框为空或已在翻阅时接管，否则
  交还 TextEditor（多行编辑的光标移动不能被历史抢走）。
- **请求里 system 只能有一条、且必须在开头**（2026-09-21 实测）：OpenAI 兼容服务
  （amd 网关实测）拒绝夹在对话中间的 system 消息，报 `System message must be at the
  beginning.`。所以**带外备注（`appendExternalNote`，下载完成之类的 system 消息）不能
  留在 `messages` 里直接发出去**——`buildRequestMessages` 会把它们摘出来并进开头那条
  组合提示的 `## Session notes` 一节。新增"往会话里塞 system 消息"的功能时照此处理。
  回归：`POST /agent/note` 写一条备注，再发一条消息，用回显端点确认
  `sysCount=1 / sysAt=[0] / notesInSystem=true`。
- **Agent 回合永远不许"静默结束"**（2026-09-21，用户实测"几次工具失败后再发消息没有回复"）：
  模型返回空内容时此前直接 `return`——不写消息、不报错，用户看到的就是"石沉大海"。
  现在空回合会写一条可见警告并把该轮标记失败。配套两条：① **OpenAI 兼容服务会把错误塞在
  流里**（`data: {"error":{…}}`，HTTP 仍是 200），`OpenAICompatSSE` 必须解析并抛出，
  否则又是一个空回合；② **`executeJS` 的结果必须能字符串化**——DOM 节点/NodeList/循环引用
  走 `BrowserToolProvider.jsStringifyScript` 包装器，别再让模型看到"返回结果的类型不受支持"
  （实测模型因此改用 `runCommand` 并超时 120s，把整轮拖垮）。排查这类"没回复"时：
  看会话 JSON（`~/Library/Application Support/Desire/storage/conversation-*.json`）+
  `/usr/bin/log show --predicate 'process == "Desire"' --info --debug` 里的
  `[me.siwi.Desire:ai] AI request — …` 行，确认请求发没发、返回了什么。
- **WebKit content-blocker 的三条硬约束（2026-09-21，过滤列表"更新失败"的真因）**：
  ① `resource-type` 只认 `document / image / style-sheet / script / font / media /
  svg-document / raw / popup`——**`style`、`other`、`websocket` 写了就整份列表编译失败**
  （`Invalid string in the trigger flags array`）；② 一个 trigger 的四个域条件
  （if-domain / unless-domain / if-top-url / unless-top-url）**只能有一个**，`domain=a|~b`
  这种正负都有的规则必须整条丢掉（`A trigger cannot have more than one condition`）；
  ③ **url-filter 的正则里不能有组内 `$`**——`(?:[/?#]|$)` 会让所有 `||host^` 规则失效
  （`Invalid or unsupported regular expression`），`^` 只能译成 `[/?#]`；裸的尾部 `$`
  是允许的。
  排查手法（本次三处根因就是这么找到的）：`POST /filters/probe {"abp": "…"}` 或
  `{"regexes": [...]}` 把规则真交给 WebKit 编译并读逐条错误；`GET /filters` 看各列表
  状态与失败原因；**注意独立小程序里的 `WKContentRuleListStore` 编译比应用内宽松**
  （同样内容小程序通过、应用报错），别拿它当判据。过滤器编译失败会走**二分自愈**
  （`FilterListStore.sanitize`）只丢坏规则，日志里能看到丢了哪些。
- **首次点击劫持要"只拦第一次 + 只拦体外链接/浮层"**（2026-09-21，用户反馈视频站
  播放键首击跳广告）：`UserScripts/first-click-guard.js`，随"拦截视频广告"开关注入，
  **主框架 + atDocumentStart**（晚于页面自己的处理器就拦不住）。三条边界必须守住：
  ① 只在存在 `<video>` 的页面生效；② 只处理**第一次**点击（否则会把站点正常交互全毁掉）；
  ③ 只拦**站外链接**与**覆盖视口 ≥25% 的定位浮层**，站内链接与播放器控件放行。
  首击期间临时禁 `window.open` 并 1.2s 后恢复（别永久改写）。验证用本地 fixture 三变体：
  站外锚点覆盖播放器 / 脚本 `window.open` / 站内链接（分别断言 不开新标签页、被拦、正常跳转）。
  提示条走既有 `videoAdBlocked` 通道（`action: "click-hijack"`）。
- **长任务不能阻塞 agent 轮次**（2026-09-21，用户实测"下载一直在等待"）：
  `downloadMedia` 曾 await 整个导出（HLS 几分钟）。现在的模式：工具**立刻返回任务 id**，
  工作在 `MediaExportStore` 的后台 Task 里跑，完成时 ① 往会话追加 system 备注
  （`AgentSessionStore.appendExternalNote`，面板不渲染 system 但模型能看到）
  ② 发系统通知（懒请求授权）。**新增长任务工具照这个模式做**，不要再 await 到底；
  进度用 `listMediaExports` / 桥 `GET /media/exports` 查。
- **广告识别与屏蔽是"候选 + 理由 → 用户确认 → 规则"三步**（2026-09-21）：
  `ad-candidates.js` 只读打分（class/id、跨域 iframe、广告联盟域名、覆盖层 z-index、
  广告位尺寸、Sponsored 文案），`blockElements` 写 ElementBlockStore 并**立刻注入**隐藏
  CSS（下次导航由 WebView 的 didFinish 自动注入）。**注意**：class 里带 `ad-` 这类元素
  **内置过滤列表已经会隐藏**（实测 0×0），验证时要用规则拦不住的形态，否则会误判成
  "AI 起效了"。规则可回滚：`GET /ads/rules`、`POST /ads/rules/clear`。
- **流式列表的四条滚动规则（2026-09-21 三轮收敛，2026-09-23 补第 ④ 条）**：① **锚点固定
  `.top`**——内容增长绝不移动视口；`.bottom`（最初）会在流式时把视口拽回底部（用户没法上滑），
  而"按跟随状态在 `.bottom`/`.top` 间切"（中间版本）会**反复切换、每次切换都跳**，
  用户看到的就是"上下抖动得厉害"。② 跟随只靠**显式 `scrollTo`**，且只在贴底时触发；
  ③ "贴底"判定必须带**迟滞**（进 60pt / 出 160pt），单一阈值在流式（内容每 80ms 长
  一截）时会来回翻转。④ **迟滞只能在"用户自己滚动"时判定**——用
  `onScrollPhaseChange` 的 `phase != .idle` 判断，**内容增长同样会触发
  `onScrollGeometryChange`**：单次增长超过 160pt（一次 flush 吐一大段、工具卡片/代码块/
  表格一次渲染出来、输入框长高把视口挤矮）会被误判成"用户上滑"→ 跟随**永久停住**，
  用户看到的就是"消息输出到一半被输入框挡住"（2026-09-23 用户报"经常"）。
  程序化滚动（发消息后的强制跟随、"回到最新"按钮）要自己把状态认领回贴底。
  另外**流式中增长的块要固定高度 + 内部滚动**（思考块 `ReasoningBlock` 就是），否则每段
  文字都会让整条会话重新排版，叠上跟随就是抖动。
- **消息气泡上的操作行（👍/👎/复制）要占位、且必须在气泡下方**（2026-09-23 用户实拍反馈）：
  曾经用 `.overlay(alignment: .topTrailing)` 叠在气泡上，短消息时压住正文第一行。规矩：
  ① **不要 overlay 在内容上**——放进"气泡 + 操作行"的 VStack 里，行在气泡下方；
  ② 显隐用 **`opacity` + `allowsHitTesting`**（不是 `if`），并且**宽度也一直占着**——否则
  hover 时下面的消息会跳、同排的复制按钮会左右横移；③ **贴着气泡的左缘**：行里**不要**放
  `Spacer` 把它撑满——撑满会把按钮推到面板右缘，看起来与消息"分两侧"（用户第二轮反馈）；
  ④ 只在有正文且非报错时出现。
  同一位置还有一条相关约定：判断 hover 是否生效时记得**应用必须在前台**（tracking area 在
  非 key window 不激活），而且**别去抢用户的鼠标**——warp 光标测 hover 会被真人的手一动就
  失效，静态布局照完剩下的交给用户看。

- **聊天内容是一列同宽（2026-09-21）**：消息、快捷按钮行、重新生成、提问卡、审批条、
  排队条、输入框**统一 `AgentPanel.contentMaxWidth = 960`**（居中）；头部与状态条通栏。
  改宽度只改这一个常量。此前消息列单独 760、输入框通栏，面板拖宽后是"上面窄一列、
  下面铺满"的错位感（用户实测反馈）。
- **弹性尺寸要挂在 VStack 的直接子视图上**（2026-09-21 实测）：Agent 面板里
  `messageScrollView` 的 `.frame(maxHeight: .infinity)` 原本挂在其内部 ScrollView 上，
  而 VStack 的直接子视图是 `ScrollViewReader`——剩余空间于是漏给了下面那条**横向**
  ScrollView（快捷按钮行），把它撑成一大块空白，按钮看起来"悬在面板中间"。改法：
  弹性挂在 reader 上 + 按钮行固定高度。**注意**：给横向 ScrollView 加
  `fixedSize(vertical:)` 会让内容塌成 0 高（整排按钮消失），要用 `.frame(height:)`。
- **Agent 工作台直接复用独立 Agent 窗口的两栏视图；矮窗口空态必须可滚动（2026-12-15）**：
  `AgentWorkspaceView` 不再自绘顶栏/工具条/分栏，直接渲染 `AgentWindowRoot`（与工具栏打开的独立
  Agent 窗口同一份 `NavigationSplitView` + 记忆侧栏）；唯一的动作区是由工作台自己控制的右侧面板。
  `AgentPanel` 的空态块若以 `VStack + maxHeight:.infinity` 放在消息列里，会反过来把面板的
  最小高度撑到 ~825pt：窗口矮到 652pt 时输入栏被挤出可视区、侧栏顶进标题栏。修法是把
  `AgentEmptyStateView` 包进 `ScrollView`。验证这类"矮窗口裁切"别靠截图猜：用 AX 在
  652/800 高度量输入控件与窗口底边、侧栏顶部间距。
- **Agent 聊天面板的两条铁律（2026-09-21 用户实测反馈后修）**：① **滚动锚点不能
  无条件钉在底部**——`ScrollView` 上的 `.defaultScrollAnchor(.bottom)` 会在**内容长高时
  把视口拽回底部**，流式期间用户根本没法上滑看历史；要按"是否贴底"在 `.bottom` 与
  `.top` 之间切（`isPinnedToBottom` 由 `onScrollGeometryChange` 维护）。②
  **`isProcessing` 必须在"答案流完"时就放掉**：`processLoop` 之后还跑生成标题与记忆
  整理（额外模型调用），此前它们占着 `isProcessing`，用户看到"消息都渲染完了还在流式
  输出"（输入区也一直忙碌）。现在先置 false 再做收尾。排查这类"忙不完"的问题时，
  用桥轮询 `GET /agent/messages` 的 `busy` 与正文长度、看两者是否同时收尾。
- **SwiftUI 里"隔着另一个 store 读嵌套 ObservableObject"不会重绘**（2026-09-21 实测）：
  `AgentModelMenu` 曾只 `@ObservedObject var store: AgentSessionStore`，却读
  `store.preference.model` / `.profiles`——点选后数据变了、界面纹丝不动（用户报
  "切换模型不起作用"）。嵌套的 ObservableObject **不会**自动转发
  `objectWillChange`：要么把那个 store 也 `@ObservedObject`（本次做法），要么在持有
  方 init 里显式 `nested.objectWillChange.sink { self.objectWillChange.send() }`。
- **`updateNSView` 里同步 `becomeFirstResponder()` 会一次性触发一串"更新中写状态"**
  （2026-09-23 用户两次贴出运行时问题才挖到）：它①装好 field editor、把控件内容灌进去时
  **同步**发 `controlTextDidChange`（**不在**任何"自己引发的变化"标志覆盖范围内，因为那不是
  你显式赋值那一次），②同步进输入法 IPC（Xcode 报 Hang Risk：User-interactive QoS 等
  Default QoS 线程）。表现是三条一起出现：`parent.text = …` 的 "Modifying state during view
  update" + 模型 publish 的 "Publishing changes from within view updates" + 一条 Hang Risk。
  **规矩**：这类"要 AppKit 真做点什么"的调用（夺焦、弹面板、启动拖拽）一律**跳一帧**再做；
  而且**别只在 delegate 那一侧挡** —— 先把"更新事务里到底谁写了状态"定位清楚，再决定在哪挡。
  另：这类警告走 Xcode 的运行时问题通道，**统一日志里没有**（`log show` 查不到，别拿它当判据）；
  想程序化验证只能在调试器下跑（`lldb -p` 附着后 `continue`，注意它在 continue 期间不读 stdin）。

- **askUser 的挂起要有兜底**（2026-09-24）：`UserPromptCenter.ask` 用 continuation
  无限挂起，只有面板里回答/取消才解除 —— **面板没开时用户根本看不见提问**（定时/后台
  回合的提问卡在看不见的地方）。现在：① 面板未开时经 CommandBus 自动弹出（已开不动 ✓）；
  ② `agentAskUserTimeout`（默认 600 秒，UserDefaults 可调）无人回答即以标记解除挂起；
  ③ `resume(with:)` **只恢复一次**（回答/取消/超时三方竞态，续两次会崩溃）✓。
  另：**记忆去重**（`MemoryModels.normalizeFact/areNearDuplicates`，归一化 + bigram ≥0.8）
  —— 注释曾说"近似重复"而实现只做精确匹配；语义重复会挤满 200 条上限（实测口径修正）。

- **"跳一帧"的写入不要碰用户正在编辑的缓冲**（2026-09-23 地址栏实测）：`URLBarField` 里
  "聚焦通知"是晚一帧到的（AppKit 的 begin/end editing 在 SwiftUI 更新事务里同步触发，
  同步置位会报 "Publishing changes from within view updates"）—— 于是任何**依赖聚焦状态**去
  写输入缓冲的逻辑，都可能在用户**已经开始打字之后**才执行，把刚打的字覆盖掉 ✓。
  规矩：① 这类"聚焦时播种"的优化先确认**是否多余**（地址栏本来就有未聚焦期间的同步逻辑，
  播种纯属重复）—— 多余就删掉，别保留；② 必须写的话先校验真实状态（`field.currentEditor() != nil`
  = 还在编辑中就跳过）；③ 症状组合很典型：**输入被清空 + 浮层闪一下 + "有内容时反而不出候选"**，
  三个一起出现基本就是"缓冲被重置"。

  改完顺手用桥验证"数据链路"（`POST /ai/model` → 假端点回显模型名），UI 重绘由用户
  过目——两者是不同的问题。
  **同一条又踩过一次（2026-09-23，成本 chip）**：`AgentHeaderView` 只观察
  `store: AgentSessionStore`，成本却是从 `store.preference.modelPrices` 算的——
  单价改完 chip 一直不出现（截图才看出来）。修法同上：给头部加
  `@ObservedObject var preference: AgentPreferenceStore` 并由面板传入。**判断口径**：
  view 里凡是"读到另一个 store 的字段"，那个 store 就必须是它自己的 `@ObservedObject`
  （或由持有方转发 `objectWillChange`）——`store.a.b` 这种链式读取一律不算依赖。
- **模型配置的单一真相 = `AIProviderProfile`**（2026-09-21 重做）：每个服务自带
  端点、模型、模型清单、额外请求头与**自己的 Keychain 账号**；
  `AgentPreferenceStore.endpoint` / `.model` 只是**当前档案的视图**（providers
  照旧读这两个名字，不用改）。**不要再往 `cloudProviderID` 式的全局字段里加东西**
  ——自定义网关正是被"Key 按 provider id 存"卡住的（4 个预设之外的端点只能共用
  预设的 Key）。老字段（`aiCloudProviderID`/`aiEndpoint`/`aiSavedEndpoints`/
  `ai-api-key`）只在首次迁移时读。改这块时注意：`profiles` 在 init 里赋值不触发
  `didSet`，迁移后要显式 `DiskStore.save`。
- **互相递归的 SwiftUI 视图要类型擦除**（2026-09-21 实测）：Console 的对象 chip
  （`objectChip` ↔ `refDetail`）互相调用，两个都返回 `some View` 时报
  "function opaque return type was inferred as … which defines the opaque type in
  terms of itself"。在递归的那一侧返回 `AnyView` 即可（另一侧保持 `some View`）。
- **Element 的 DOM 树用 nth-child 链当路径（2026-09-21）**：
  `UserScripts/dom-tree.js` 的 `path` 形如 `0/2/1`（"" = `<html>`），**一次只取
  一层**（面板懒展开），每个节点带一个可直接交给 `element-inspect.js` 的
  nth-child 选择器。**不要**改成"整棵树一次取回"：深层页面会撑爆 JSON 与面板。
  树的加载挂在 `.task(id: tab?.id)` 上，所以 `/panel/snapshot`（离屏宿主）里
  树是空的——别据此判"功能坏了"（同 [[desire-testing-env]] 的 .task 坑）。
- **`callAsyncJavaScript` 的字典键 = 包装函数的形参名（2026-09-21 实测）**：
  `arguments:` 的键会成为形参，脚本里再 `const url = arguments[0]` 直接
  `SyntaxError: Cannot declare a const variable twice: 'url'`——这条异常文本
  经 `WKJavaScriptExceptionMessage` 能拿到（`evaluateJavaScript` 拿不到，见下）。
  正解：按名直接用形参（`BrowserToolProvider.callAsync` 就是这个约定：`args`
  的键必须等于页面函数的参数名），或让脚本内声明与键错开。**DevTools 的
  Replay 与图片预览都踩过**：Replay 自 0.3.x 起一直抛语法错（面板里点了没反应），
  2026-09-21 修好并加了 `POST /devtools/replay` 做回归。**没传的键在脚本里根本
  不存在**——直接引用会 `ReferenceError`（`page-storage.js` 的 `scope` 踩过），
  可选参数一律 `typeof x === 'undefined'` 兜底。
- **Cookie 的 SameSite 用公开 API `HTTPCookie.sameSitePolicy?.rawValue`**
  （macOS 10.15+）：**禁止**用 KVC 猜 `_sameSitePolicy` 之类的私有键——
  `value(forKey:)` 遇到不存在的键抛 `NSUnknownKeyException` 直接 abort
  （2026-09-20 崩溃报告）。没显式声明 SameSite 的 Cookie 也会得到 `.none`，
  要区分得看 `properties` 里有没有该键。
- **TCC/隐私授权必须懒请求**：只在用户点击对应功能时发起
  （见 VoiceInputManager）。面板 init 时发起会在非标准启动方式下
  （nohup 直跑二进制，bundle 上下文残缺）被 TCC 直接杀进程。
- **启动方式**：测试一律 `open <app> --args --automation`；
  nohup 直跑二进制会破坏 bundle 上下文（TCC 崩溃的诱因之一）。
- **DiskStore 是 500ms 防抖异步写**：测试里改完数据要 `sleep 1` 再断言
  落盘；结束进程必须优雅退出（`osascript -e 'quit app "Desire"'`），
  `pkill -9` 会丢防抖窗口内的所有写入（已两次误判为"bug"）。
  改 UserDefaults 也必须非沙箱执行（沙箱 shell 的 defaults write
  写不进真实偏好域）。
  **但 sleep 1 只在空闲实例上够用**（2026-10-06 评估 E7 三轮排查）：评估/
  大会话连续落盘时 writer actor 积压，aiProfiles 的写入**分钟级**才落地——
  靠"读盘"消费刚写数据的代码（如旁路偏好视图）一律**直接注入内存值**，
  别指望盘上已经有。另：查构建产物里的字符串常量要 strings
  `Desire.debug.dylib`（Xcode 26 Debug 构建代码在 debug dylib 里，
  58KB 的主可执行只是启动壳，strings 它永远查不到新符号）。
- **本地测试服务端口用 8877**（8000 常被用户自己的开发服务占用）。
  **每轮测试开始前必须 curl http://127.0.0.1:8877/ 确认服务器活着**——
  服务器静默死亡会造成"导航失败/无事件/页面空白"的假象（已两次误判为
  app bug）
- **落盘的 Codable 读写两端必须用同一个编解码器**（2026-11-25，批 5 重启实测才发现）：
  技能使用记录写入用 `SyncJSON.makeEncoder()`（日期 → 字符串），读取却是裸
  `JSONDecoder()`（日期 → 数字）。只要一条记录带日期，整份解码失败并在启动时
  **静默清空**——0.8.72 起每次启动都如此：成功率归零、触发样本丢失，连带让
  "重复指令自动加载技能"跨启动基本不命中。两条规矩：① 写入端用了
  `SyncJSON.makeEncoder()` 的，读取端必须 `SyncJSON.makeDecoder()`（全仓已核，
  其余同步/远程各处都是成对的）；② **持久化状态要有一条跨重启的断言**——
  同一进程内读回的是内存值，永远测不出这类问题。纯逻辑类型（含编解码）抽成
  Foundation-only 文件进 harness，见 `SkillUsage.swift`。
- **executeJS 错误详情**：evaluateJavaScript 的错误对象不含真实异常
  文本；正确 key 是 `WKJavaScriptExceptionMessage`，经
  callAsyncJavaScript 重跑捕获（见 BrowserToolProvider+Execution）。
- **历史标题**：WebKit 的 title KVO 晚于 didFinish — 历史入库 800ms
  后有延迟校正（HistoryStore.updateEntryTitle），勿删。
- **桌面 UA 是反爬基线**：`BrowserState._desktopSafariUA` 刻意不带
  Desire 产品 token（Cloudflare 按 UA 判非 Genuine Safari 会拦站）。
  修改 UA 逻辑前先读 WebView.swift 内注释。
- **绝不用"原文的 range"去改已经变过的 `AttributedString`**（2026-09-23 崩溃报告）：
  `Range(_:in:)` 只按偏移映射，**不认字符串已被改短**——`MarkdownRendererView`
  曾按 `link → bareURL → code → bold → italic` 顺序在同一个 `AttributedString`
  上做五次 `replaceSubrange`，后一趟拿原文本的 `String.Index` 打上去，碰上多字节
  字符就落在 scalars 中间，`CollectionsInternal/BigString+Chunk+UnicodeScalar.swift`
  断言 + SIGTRAP。**正确姿势：先按原文本收集片段（span），排序后一次性拼接**，
  全程只对原文切片、不产生失效索引。最小复现（同一函数、`-Onone`）：
  `[a](b)**粗***斜体*`（纯 ASCII 的 `[](u)**a***b*` 不复现——需要多字节参与）。
  注意这类崩溃常发生在**流式的中间状态**，已落盘的消息文本往往复现不出来：
  按崩溃栈定位，别因为"历史消息跑不出崩溃"就否定修复。
- **循环必须"结构性推进"，入口条件和循环条件要用同一个字符串**（2026-09-23，和上面
  那条崩溃一起查出来的第二个 bug）：`MarkdownParser` 的有序列表分支入口看原始行
  （`line.contains(". ")`）、内层循环看 trim 后的行，于是 `"1. "` 能进循环但一个分支
  都不匹配 → `break` 出去而 `i` 没动 → 外层 `continue` 回到同一行 → **死循环**。修法：
  ① 两处条件统一（用 trim 后的行）；② 循环顶部 `defer { if i == iterationStart { i += 1 } }`
  兜底，任何分支忘了推进都会被补上。**这类输入的触发面几乎总在流式中间态**（模型写
  有序列表时就是 `"1. "`），350 条历史消息全跑也不复现。
- **`.task(id:)` 的取消不会传给 `Task.detached`**：Markdown 解析放在 detached 任务里，
  文本一变化只取消外层 task，旧解析会继续空转到底（死循环时就是**永久泄漏一个满核
  任务**）。要显式转发：持有 `Task.detached` 的句柄，用 `withTaskCancellationHandler`
  在 `onCancel` 里 `work.cancel()`，解析循环里再查 `isCancelled`。
- **`ForEach(x.indices, id: \.self)` + `x[i]` 是越界形态**：流式渲染里数量会**减少**
  （围栏一开吞掉后面几块、列表合并、附件被删），下标当 id 时 SwiftUI 可能在缩容那次
  更新里拿旧下标取新数组 → `Index out of range`。一律用
  `ForEach(Array(x.enumerated()), id: \.offset)` 只碰快照值。同理**流式尾部写回要按
  message id 找回**（`firstIndex(where: { $0.id == msg.id })`），别用 append 时记下的
  下标——会话中途被清空/切换时它会指向别的消息。

- **视频下载：装了 ffmpeg 就用它直连 HLS → MP4**（2026-09-23，用户提议后落地）：
  `MediaExporter.download` 的判定顺序 = **VOD HLS + 有 ffmpeg → `FFmpegExporter`
  直连**；否则回退内置下载器（原行为），内置出 `.ts` 且机器有 ffmpeg 时再转封装。
  实测定下的几条（改这块之前先读，都是踩过的）：
  - **必须把 master 播放列表交给 ffmpeg**，不能只给 variant URL：音轨分离
    （`EXT-X-MEDIA`）的站点媒体播放列表里只有视频，给 variant 会**丢音轨**
    （内置下载器一直有这个缺陷）。`-map 0:p:N` 的 N 是 variant 的**文件顺序**
    下标（= program 号），不是按码率排序后的下标——`listVariants` 的 `index` 字段
    就是干这个的。
  - **`-map` 是输出选项**，要排在 `-i` 之后；放前面 ffmpeg 直接拒收（退出码 234）。
  - **`-extension_picky`（ffmpeg ≥7.1 默认开）会拒收异形分片**：没有 `.m3u8` 后缀
    的播放列表、`.bin` 分片、无扩展名分片全都被挡。要
    `-f hls -allowed_segment_extensions ALL -extension_picky 0`；老版本不认这些
    选项（报 "Unrecognized option"）→ 退回只给 `-f hls` 重试一次。
  - **live 播放列表（无 `EXT-X-ENDLIST`）绝不能交给 ffmpeg**：它会一直等新分片，
    `-t` 拦不住（实测 40s 不退出）。live 走内置下载器（有"导出当前可用分片"的
    既有语义），再由 ffmpeg 转封装成 mp4。
  - 防盗链用 **`-referer` / `-user_agent`**（`-headers` 里写字面 `\r\n` 会被当成
    表头值的一部分传上去）；取消用 SIGTERM（实测立即退出、不留残件）；进度读
    `-progress pipe:1` 的 `out_time_us`（注意 `out_time_ms` 也是微秒，是 ffmpeg
    的笔误），百分比靠播放列表 `EXTINF` 之和换算。
  - **不内置 ffmpeg**（GPL/LGPL 的独立项目 + 体积），只探测
    `/opt/homebrew/bin`、`/usr/local/bin`、`/opt/local/bin`、`/usr/bin`——GUI 进程
    PATH 里没有 Homebrew（同 `SystemCommandStore.searchPaths`）。
  - E2E 全在应用内跑：桥 `POST /media/download {"url":…,"filename":…,"maxBandwidth":…}`
    （注意字段名是 `filename`），产物用 `ffprobe` 核对容器/流/分辨率；本地 HLS
    fixture 用 ffmpeg 自己切（`-hls_time 2 -hls_playlist_type vod`，要 `-g 50` 才有
    2 秒切片），音轨分离用 `#EXT-X-MEDIA:TYPE=AUDIO` + `AUDIO="grp"` 手写 master。

- **NSViewRepresentable 里"自己引发的回调"同样在更新事务内**（2026-09-23，地址栏聚焦时
  实测一次三条警告）：`updateNSView` 里同步 `stringValue` 会**同步**回调
  `controlTextDidChange`，`becomeFirstResponder()` 会**同步**回调 `controlTextDidBeginEditing`
  ——两者都在 SwiftUI 的更新事务里，于是 `@State` 写入与 `@Published` 发布分别报
  "Modifying state during view update" / "Publishing changes from within view updates"。
  两把对症工具：① **自己引发的变化用标志挡掉**（同步前后置位 `isSyncingFromSwiftUI`，
  回调里提前 return——它本来也不该重建候选）；② **系统发的通知跳一帧**
  （`Task { @MainActor in … }`）。别把①用在②上（会吞掉状态更新），也别用②去掩盖①。
- **视图回调里不许直接改 store：`.onKeyPress` 尤其**（2026-09-23，用户贴出的
  "Publishing changes from within view updates" 警告）：SwiftUI 的 `.onKeyPress`
  处理器在**更新事务内**执行，同步调 `store.sendMessage()` / `cancel()` 会让每一条
  `@Published` 写入都报这个警告（用户实测：**一次回车刷出 59 条**，全在同一线程、
  同一 activity、36ms 的突发里）。凡是从这类回调触发的 store 写都要跳一帧：
  `Task { @MainActor in … }`。已修：`AgentInputBar` 的回车提交、`AgentPanel` 的
  ⌘↩/Esc、语音结束后的自动发送。**注意别再"顺手"去改这些**：实测
  `.onReceive(CommandBus.shared.publisher)`（菜单/桥命令）与
  `.onChange(…, initial: true)`（DevTools 面板写 store）都**不**触发这个警告，
  没有证据就别动。
- **排查 SwiftUI 运行时警告看统一日志**（这些警告也确实会进日志，不必开着 Xcode）：
  `/usr/bin/log show --last 10m --info --debug --predicate 'subsystem == "com.apple.runtime-issues"' --style json`。
  记录里带 `threadID` / `activityIdentifier` / `backtrace`（frames 只有 imageUUID +
  imageOffset）——**按突发聚类**（本次 59 条挤在 36ms 内 = 一个动作里连环发布，不是
  用户点了 59 次），再和同一时刻 app 的其他日志对照：本次紧跟在
  `com.apple.inputAnalytics.client … LegacyTextInputActions signal:DidAction`（键盘输入）
  之后、`SecItemCopyMatching` + MCP 连接（回合启动）之前 → 一目了然是"回车发送"。
  注意：**附带的 backtrace 全是系统框架帧**（发布点在 SwiftUI 内部），别指望靠它定位。
- **视图 body 里不许读 Keychain**：`SecItemCopyMatching` 是阻塞的系统调用，Xcode 的
  Performance Diagnostics 会报 "This method should not be called on the main thread
  as it may lead to UI unresponsiveness"。设置页的服务档案行曾在**每次重绘读两次**
  （同一个 `StatusPill` 的两个分支各一次），已改为一次；新增需要"有没有 Key"的地方
  优先用 store 里发布好的 `hasAPIKey`，别在 body 里现读。

- **系统提示词是分层拼的，别在身份段里手写工具清单**（2026-09-23）：
  `AgentPromptBuilder.compose` 依次拼 `<identity>`（用户在设置里可编辑的提示词，默认值
  `AgentPreferenceStore.defaultPrompt`）→ `<user_memory>` → `<skills>` → **`<tools>`（生成）**
  → `<environment>` → `<page_context>`，合成**一条** system 消息插在请求第 0 位
  （调用点 `AgentSessionStore.buildRequestMessages`；子代理走另一处，用它自己的工具子集）。
  实测教训：默认提示词里手写的"可用工具速查"只有 30 个而实际有 **106** 个（缺
  `executeJS`/`switchTab`/`goBack`/`readTab`/`getNetworkLog`/`crewDispatch`…）——工具索引必须
  **从 `BrowserToolProvider.toolDefs` 生成**（`promptInventory(for:)`），手写的一定会漂移；
  新增工具只要写进 `toolDefs`，提示词自动跟上。
- **验证组装后的系统提示词：假 OpenAI 端点抓请求体**（可复用）：起一个 python SSE 服务，
  `POST /ai/profiles {"id":…,"endpoint":"http://127.0.0.1:8899/v1/chat/completions","model":"x"}`
  把某个 profile 临时指过去（**先记下原值，验完立刻还原并核对**）→ 开面板 +
  `POST /agent/send` 发一句话 → 服务端把请求体落盘。可断言：`tools` 参数条数 == `<tools>`
  索引行数（零差异）、对话里 system 只有 1 条且在第 0 位、六个分层段落齐全、`<environment>`
  带出工作目录/下载目录/ffmpeg 状态。注意一次发送会来 **3 个请求**（正文、标题生成、收尾），
  按体积挑最大的那个。
- **缓存前缀：按回合变化的内容只能放 system 末尾**（2026-11-27，v0.8.81 批 3）：
  `AgentPromptBuilder.compose` 的稳定段 = `<identity>` 到 `</tools>`；`<environment>`
  起含当前时间/页面内容，本来就动态。按任务精简工具的说明曾插在 `<tools>` 开头，
  一开精简就把 memory/skills/tools 的缓存全打断——现在放 system 末尾的
  `<turn_scope>`。`PromptCacheAudit` 只哈希稳定段（`\n\n<environment>` 之前），
  哈希/变化来源（tools/memory/skills/…）随助手消息落盘，轨迹 `cache.prefixChanges`
  与统计页"Prompt prefix changed"同源。**新增 system 层时先问：它每回合会变吗？**
- **定时任务的"补跑"语义**（2026-11-27）：判定在 Foundation-only 的 `ScheduleDue`
  （harness 有 5 组用例）。每日/间隔任务本来就有启动补跑；每周任务按"最近一次
  应跑时刻"判定，下一次 ≤2 小时则让正常时刻跑（避免补完立刻又跑）。`RunRecord`
  的 `catchUp`/`scheduledFor` 是审计字段，任务行"已补跑"来自 `lastResult` 前缀。
  改这里别只看"今天是不是设定星期"——那正是整周关机漏跑的旧根因。
- **审批批量上限是硬约束**（2026-11-27）：一次"批准本轮剩余"最多自动放行
  `ApprovalBatchPattern.maxBatch`（8）条后续同类调用，用完回到逐条问；恢复授权
  只对第一次匹配调用生效，不写进本轮批量模式。审批卡预览数来自当前 assistant
  批次的后续同形状调用（工具+站点+顶层参数键），不要宣称"全部剩余"。
- **任务链运维的边界**（2026-11-27，v0.8.81 批 6）：`TaskChainGraph` 只做只读
  拓扑（路径/上游/环），写入防环仍在 `setChain`；`continueChain(from:)` 用上游
  **最近一次成功**运行的回答重新渲染本步，不重跑上游、也不改变后续链的自动推进。
  任务级 `retryLimit`（0…3，nil = 全局）经 `TaskRetryPolicy` 解析，退避 30/60/120s。
  **模板作业已完成 → 下一任务的交接**（v0.8.81 批 7）：`BackgroundCommandStore.start`
  接受一次性 `completion(jobID,state)`，终态（含启动失败/排队取消/依赖失败）回调；
  调度器用日志尾部 12k + `artifactURL` 作为上一轮输出走 `finishRun` 链交接。作业
  自身重试/通知仍归 BackgroundCommandStore/JobWatch——调度器侧
  `scheduleRetryOnFailure:false`、`notifyOnFailure:false`，别造成双重重试/通知。

- **CHANGELOG 规范（2026-09-29 立，三次事故后）**：加条目**只用**
  `python3 scripts/changelog.py add <Fixed|Added|Changed|Deprecated|Removed|Security>`
  （条目从 stdin 读，heredoc 传入）——它会自动确保 `## [Unreleased]` 头存在、
  `### <Type>` 段存在、条目追加到段尾，且**永不触碰已发布版本段**。
  **禁止**手工或用 sed/python 直接 replace `## [Unreleased]` 头插条目——三次
  事故（吃头、版本假头重复、重建丢条目险些残缺发版）全是这一机制。
  `python3 scripts/changelog.py verify` 校验结构（版本头唯一/顺序/Unreleased
  位置），release.sh prep 阶段会自动跑。发版改名与补新头由 release.sh 自动完成。
- **CHANGELOG 的 `[Unreleased]` 会被发版改名**：`0.x.y: release —` 那一步把 `[Unreleased]`
  直接改成 `## [vX.Y.Z] - 日期`。发版**之后**的改动必须**另起**一段 `[Unreleased]`，不要
  接着往已发布的段里加（2026-09-23 踩：流式跟随的修复条目落进了已发布的 v0.3.12 段，而
  GitHub 上那版 release 正文是发版当时生成的、并不包含它 → 两边不一致）。

- **SwiftUI 的 `.onKeyPress` 在 macOS `TextField` 上能收到方向键**（2026-09-23 最小宿主
  实测；当时要确认"新标签页搜索框接 ↑/↓ 到底能不能收到"）。宿主 = 一个 TextField +
  `.onKeyPress(.upArrow/.downArrow)`，用 `CGEvent.postToPid` 注入按键，宿主里打出
  "UP fired"/"DOWN fired" —— 所以方向键**不会**被字段编辑器先吃掉，可以放心用它做
  列表选择。两个配套要点：
  ① **`@FocusState` 在 `onAppear` 里直接置真往往不生效**，要 `Task` 里延迟 ~400ms 再置
  （宿主与 Agent 面板都踩过；不聚焦的话注入的按键会被窗口丢弃，看起来像"注入失败"）；
  ② 键盘事件用 `postToPid` 注入是可靠的（鼠标事件才需要处理坐标/翻转），
  `CGEventSource(stateID: .combinedSessionState)` + 按下/抬起各一发即可。
- **地址栏没有候选下拉，别在那里处理 ↑/↓**：`Toolbar` 的 URL 输入框只把 `suggestionModel`
  用于"回车打开第 0 行"，列表视图只挂在新标签页的搜索框上（`AddressSuggestionsView`）。
  在那里接方向键会移动一个看不见的高亮 → 回车打开看不见的条目（2026-09-23 修掉）。
  要给地址栏也加下拉，得先把列表视图挂到工具栏上。

- **工具失败的统一约定：`Error: ` 前缀**（2026-09-23，P0）：所有工具执行失败（参数缺失/
  非法、目标不存在、前置不满足、操作出错、runCommand 非零退出/超时、MCP 报错、子代理流失败）
  一律返回 `Error: ` 开头的文本（收口在 `BrowserToolProvider.fail`；跨文件的 MCP/子代理就地拼前缀）。
  **查询成功但结果为空**（"No bookmarks"、"No history entries"）**不是失败**，保持原样。
  谁在消费：机械核验的"全部失败"硬判据、轨迹的 `threwError`、模型自己的重试决策 ——
  以前只有 `executeJS` 写 `Error:`，readFile 失败这类完全不可见（实测：机械核验对
  "读不存在的文件"毫无反应）。**新增工具的失败路径必须走这个约定**。

- **crew 用量记账（2026-09-23，P1）**：worker 的 token 按 crew 累计在 `AgentCrewStore.usage`，
  落定时由 `onCrewSettled` 写成**带 `promptTokens`/`completionTokens` 字段的系统备注**进会话
  —— 统计（`UsageStats`/`AgentUsage.of` 对任何带 token 的消息计数，不分 role）与成本因此把
  crew 算进去。**注意**：① 落账后要 `resetUsage()` 清零（setter 是 private）；② crew 可能被
  重复 settle（settleIfDone 没有"已结算"闸），但备注只 append 一次、对账无重复；
  ③ 领队消化子任务报告的那一**轮**有自己的用量，正常计入。

- **Agent 评估脚本：`tests/agent-eval.py`**（2026-09-23，P1）——**v0.8.76 起自带封闭实例闸门**：`/state.startup` 的 dataDir / prefs=isolated / secrets=file 三项缺一即拒绝运行（评估会装带 Key 的假档案、写技能文件、触发旁路调用；CI 不跑它，本机一律 `tools/launch-hermetic.sh` 起实例）。用例里创建的技能名按每次运行唯一（`RUN_TAG`），否则上一轮留下的使用记录会污染下一轮（E31 实测：历史里记过的工具会被算进工具集，拦截不再发生）。：固定 prompt 集 → 假端点 →
  断言轨迹与消息（系统提示契约、失败约定、脱敏、超限重试），全部确定性、不需要真模型。
  前置：应用以 --automation 跑、桥可达；fixture 自动启停。**清理只删脚本自己记录的
  会话 id**（默认不删，`--cleanup` 才删）—— 别按标题/关键词搜出来就删（会误删用户会话，
  见下）。**注意：用户正在用机器时别跑**——回合会与真人操作竞争，超时假阴性。
  另：这类 SwiftUI 运行时警告走 Xcode 通道，统一日志查不到；评估走桥，两者互补。

- **上下文压缩与超限重试（2026-09-23）**：压缩收口在 `ContextCompaction`
  （`compactWithDigest` 返回 kept + 被裁轮次的机械摘要；摘要并入开头 system 提示，
  模型据此知道前文要点 —— 被裁轮次不再无声消失）。**服务端报超限**（关键词归一识别，
  `isContextOverflowError`）时 `runTurn` 会把压缩预算减半重试一次，成功后把
  `compactionBudgetOverride` 记在会话里供后续回合沿用 —— **别把超限错误当瞬态错误重试**
  （原样重发必再失败）；面板"上下文占用%"用的是**生效预算**（`effectiveContextBudget`），
  改压缩预算时两处口径要一起看。

- **只读工具并行批 + 结果认领必须按 id**（2026-09-23，P2）：`runTurn` 里连续的
  `.readonly` 工具整段并发（`runReadonlyBatch`），gate 仍逐个过、结果按原顺序追加；
  **别把有副作用的工具混进批**（navigate/click 之间顺序就是语义）。轨迹的步骤-结果
  认领因此必须按 **toolCallId**（`AgentTrace` 的步骤带 `callId`）——位置配对
  （`lastIndex(result == nil)`）在并行批下把结果张冠李戴（实测 3 个并行 readFile
  全部错位）；单测 `tests/main.swift` 的"并行批按 id 配对"就是回归用例。

- **纯逻辑单测：`tests/run.sh`**（2026-09-23 起）：解析/压缩/脱敏/用量折算/轨迹派生这类
  **纯 Foundation 逻辑**有一套不依赖 Xcode 的 swiftc 测试（`tests/main.swift` + `run.sh`，
  CI 在构建前跑）。**新增纯逻辑或改它们之前先跑一遍**；新增受测文件就往 `run.sh` 的
  SOURCES 里加一行。约束：受测文件只能 import Foundation（AppKit/SwiftUI 依赖的文件
  进不了这个 harness）—— 把纯函数抽到独立文件（如 `ContextCompaction.swift`）既可测、
  也顺带让实现更清晰。**项目仍无 Xcode 测试 target**，UI/WebKit 层维持手测。

- **可观测性：轨迹是"派生"的，不是另存的一份**（2026-09-23）：`AgentTrace` 把会话编译成
  一行一个回合的 JSONL（`GET /agent/trace` ✓），字段含 goal / steps（动作、参数、观察、
  耗时、`denied`/`threwError`）/ answer / critique / verificationNote / **用户 👍👎**。
  **唯一无法派生的字段是工具耗时**——所以它记在**工具消息**上（`toolDurationMs` ✓）随会话
  落盘，这样历史回合导出也带耗时 ✓。失败标记只认应用自己写的两种（拒绝执行、JS 异常
  `Error:`），与机械核验同一口径——**普通工具失败没有统一约定，别用关键词猜**（会误报，
  实测 `executeJS` 参数写错时返回的是 `Missing code` ✗ 不是 `Error:`）。
  新加"以后要分析"的字段时照这个模式：能从消息派生就别新增状态；实在派生不出来（如耗时）
  就挂在消息上随会话落盘。**轨迹读的是盘上的会话**（`ConversationStore()`），所以它同时是
  "落盘完整性"的探针：`answer` 空 = 那条回答没落盘（见下面两条）。

- **成本 = "用户填的单价 × 消息上的 token"，没有内置价格表**（2026-09-23）：单价存
  `AgentPreferenceStore.modelPrices`（`模型 id → {input, output}`，美元/百万 token；桥
  `GET|POST /ai/prices`），**精确匹配、绝不做前缀**（`gpt-4o` 会顺手套到 `gpt-4o-mini`
  头上，差 10 倍）。三条诚实性规矩：① 没填单价 → 只显示 token，**不显示 `$0`**（会被读成
  "免费"）；② 一段对话里只要有一笔没定价，总额就不给（改标 `≥`）；③ 比 4 位小数还小的非零
  值写 `< $0.0001`。算法只有一处：`AgentUsage.of(messages, price: preference.usagePrice(for:))`
  ——**面板状态行、轨迹页、桥端点都走它**，否则同一个数会出现两个版本。
  token 与模型记在**消息**上（`promptTokens` / `completionTokens` / `model`；`model` 优先取
  响应里的，网关会路由/改写，成本得按真跑的那个算）——这是第二处"派生不出来就挂消息上"的
  字段（第一处是 `toolDurationMs`），所以历史会话也能重新定价重算。**子代理的用量由主循环
  认领到 `spawnSubagent` 的工具消息上**（它跑在自己的消息数组里，不认领就少报）；已知缺口：
  **多标签 crew / 自评 critic / 标题 / 记忆整理这些旁路调用不计入对话成本**。改这块时注意
  视图侧的观察依赖（见"隔着 store 读嵌套 ObservableObject"那条，2026-09-23 又踩一次）。

- **使用统计页与 `GET /agent/stats` 同源**（2026-09-23，用户："token 统计面板也要加"）：
  `UsageStats.derive(from: conversationStore.conversations, price:)` 从**已存盘的会话**派生出
  累计/峰值/最长对话/连续天数、逐日（含分模型）与分模型累计；页面（`AgentStatsView`）与桥端点
  都调它，禁止在视图里另算一套，否则同一屏会出现两个数。两条前提**必须留在页脚**：只有服务端
  上报过用量的调用才计入；**该功能上线前的历史对话一律为 0**（用户既有对话实测就是 0，
  不说清会被当成 bug）。没有模型归属的用量进 `UsageStats.subagentModelKey`（界面上写"子代理"）。
  金额沿用下面"成本"那条规矩：有一笔没定价就不给总额。
  页面用 Swift Charts（折线/环形）+ 手搓格子热力图；**配色必须显式给**
  `.chartForegroundStyleScale(domain:range:)`，否则 Charts 的自动配色会和列表里自己画的
  圆点对不上。热力图格子**固定宽度、按可用宽度决定显示多少周**（面板可拖拽，格子跟着变会一直抖）。

- **面板里的仪表盘要"按宽度换档"，而不是自适应拉伸**（2026-09-23 统计页第二轮）：
  面板宽度从 380 到 2000pt 以上都可能（用户会拖），三种做法配套用：
  ① **内容限宽居中**（`AgentStatsView.contentMaxWidth = 1100`）——限宽后再 `.frame(maxWidth:
  .infinity, alignment: .center)`；不限宽的话"最多 53 周"的热力图在 2000pt 下右边会空一大半；
  ② **离散内容换档**：`ViewThatFits(in: .horizontal)` 列几档固定尺寸的内容（头条指标条 =
  列数 6/4/3/2），**每档要 `.fixedSize()`** 让理想宽度等于真实宽度，它才能按宽度挑；
  ③ **连续内容要"量宽度现算"**：档位表对"能拉伸的元素"是错的——档与档之间必然留空
  （热力图 700pt 面板挑中 34 周 @13pt=508pt，右边空 136pt，用户一眼就看出来了）。
  做法：`GeometryReader { Color.clear.preference(键, value: geo.size.width) }` 挂在
  `.background` 上 + `.onPreferenceChange` 回写 `@State`，**下一次布局**再按这个宽度
  现算格子边长（`(宽 - 间隙)/列数` → 正好铺满）；高度自然由内容决定，所以**不要**用
  `GeometryReader` 直接包内容（拿不到内容高度）。注意这条链路要**两次布局**：
  **桥的离屏快照必须在 `cacheDisplay` 前等一小段**，否则拍到的是"量之前"那版
  （已在 `agentStatsSnapshot` 里处理）。等法是 `try? await Task.sleep(for: .milliseconds(200))`
  —— **不要写 `RunLoop.current.run(until:)`**：在 async 上下文里它阻塞协作线程池，
  Debug 增量构建看不出来、Release（WMO）会报两条 "unavailable from asynchronous contexts"
  （而且 Swift 6 语言模式下是错误）。`await` 让出主 actor 时 runloop 照常转，效果一样。
  圆形/圆角这类随尺寸变的装饰也跟着算：热力图圆角 = `min(5, max(2, 边长 × 0.24))`。
  另外两条与图表有关：`chartForegroundStyleScale(domain:range:)` 的 domain **只放画出来的
  序列**（放全量会让图例多出没画线的模型）；列表类内容在宽面板下**要铺满**（名字靠左、
  百分比靠右），限个 420pt 宽再留白会长出一块空洞。

- **离屏渲染（`/panel/snapshot`）要拍得出来，数据就得在 `init` 里备好**（2026-09-23）：
  离屏 `NSHostingView` **不触发 `onAppear`/`.task`**（无窗口即无 appear），所以"在 onAppear 里
  加载"的页面快照出来是空的——看着像功能坏了。把初始状态放进 init
  （`_stats = State(initialValue: UsageStats.derive(...))`）既让快照可拍，也顺带去掉了真实
  使用中的首帧空闪。新增快照支持：`GET /panel/snapshot?name=agentstats&w=&h=`（尺寸可指定——
  **窄面板是最容易挤坏的情况**，380/420/900 各拍一张再交付）。快照三坑（浅色外观、透明背景、
  缺 `.appAccent`）照旧见 [[desire-devtools-panel]] 那条。

- **回合收尾必须落盘（`runTurn` 的每个 `return` 都要有人保存）**（2026-09-23）：`runTurn`
  有 4 条退出路径（最终回答 / 报错 / 迭代上限 / 取消），"最终回答"那条是
  `guard … else { return }` **裸返回**——保存只挂在别的分支上，于是**回答只活在内存里**，
  直到用户再发一条消息才被顺带写下。症状：会话文件缺最后一条回答、轨迹 `answer` 永远为空、
  强杀即丢。现在由 `processLoop` 在回合序列结束后**无条件保存一次**兜底 ✓。
  两条配套规矩：① 新增任何"回合收尾"步骤（写字段、生成标题、记忆整理）都要确认之后有人
  落盘；② **改写正文的收尾（脱敏）必须排在保存之前**——标题生成/记忆整理是额外模型调用
  （几秒），先保存的话带原文的回答会在这段时间里躺在会话文件里。

- **ObjC 异常穿进 Swift async 帧会把主 actor 变成"僵尸"——必须避免陈旧 NSRange**
  （2026-09-23，本日**第二例**同类 bug）：`NSRegularExpression` 的 `firstMatch(in:range:)`
  拿到**越界**的 range 会抛 `NSRangeException`；这个 ObjC 异常沿 Swift async 帧上行时被
  HIServices 吞掉，**主 actor 的执行器就此损坏**：此后所有 `@MainActor` 任务只是排队、
  永不执行。表现极具迷惑性——**窗口照常渲染、事件循环照常、`osascript quit` 还能优雅退出，
  但桥端点全部无响应、数据文件停摆、没有任何崩溃报告**。踩法与规矩：
  - 踩法（`SecretRedactor`）：range 在循环**外**算一次，循环里却改写文本
    （`[redacted]` 比任何命中都短 → 串必然变短），下一轮就带着旧长度越界。
  - 规矩：**任何 NSRange 都现算现用，绝不跨"可能改写字符串"的调用缓存**；
    同理适用于 `AttributedString` 的失效索引（同日第一例，`MarkdownRendererView`）。
    复现很快：独立脚本喂两段命中文本，旧写法报
    `NSRangeException: … Range or index out of bounds`。
  - **诊断手法（可复用）**：① `/usr/bin/log show --last 30m --debug --predicate 'process == "Desire"'`
    里搜 `NSRangeException`——抛出点带着 Swift 堆栈（本次直接指到 `SecretRedactor.redact`
    被 `AgentSessionStore.runTurn` 调用）；② `sample <pid> 3` 看主线程——**空闲在 run loop**
    而不是卡在业务代码里；③ lldb 投一个主 actor 探针
    （`expr -l swift -- Task { @MainActor in NSLog("DSP-PING") }`）——返回里
    `flags:suspended|enqueued` 而日志里始终没有 PING = 执行器已死；④ 别被"界面正常"骗了：
    僵尸态与"卡死"的区别就在这里，**它还能优雅退出**。

- **Keychain 隐窗授权能把应用钉死在启动里**（2026-09-24，v0.3.14 发版冒烟抓到，
  **v0.3.13 同样中招**——与上一条外观相似但根因不同）：本地构建是 **adhoc 签名**
  （CI 构建是 `CODE_SIGNING_ALLOWED=NO` 同理），每次重建/换路径 cdhash 都变；
  Keychain 条目的 ACL 认不出当前构建时，`SecItemCopyMatching` 会向 SecurityAgent
  申请授权，而那个授权窗**可能永远不渲染**（`CGWindowList` 里进程和窗口都在、
  屏幕截图什么也没有）——启动路径上任何一处**同步** Keychain 读都会永久阻塞
  （`AgentPreferenceStore.init` 的 `refreshKeyState` 就是现场），且之后每次启动都
  排在同一个隐窗后面全部挂死：桥无响应、进程活着、无崩溃报告。
  - **诊断**：① `ps aux | grep SecurityAgent` 有近期生成的进程；② `swift -e`
    三行 CGWindowList 列 SecurityAgent 窗口；③ 屏幕截图无窗 = 隐窗确证；
    ④ `sample <pid>` 主线程**卡在 keychainRead 帧**（僵尸态是空闲在 run loop，
    这是两者的分界）。
  - **恢复**：`pkill -9 SecurityAgent`（取消排队请求 → 读失败成"无 Key"）+ 重启 app。
  - **修复（0.3.14 已落地）**：启动/脱敏/密码面板等**用户不在场路径**的 Keychain
    读全部带 `LAContext(interactionNotAllowed: true)` + `kSecUseAuthenticationContext`
    （`kSecUseAuthenticationUI` 已废弃，会吃警告）；设置页等在场路径保持交互，
    授权窗答一次"总是允许"即恢复。规矩：**新增 init/回合中路径的 Keychain 读
    一律非交互**——宁可显示"未配置 Key"，不许启动等一个看不见的系统弹窗。
  - **发版冒烟必须从非 DerivedData 路径（如 /tmp）启动一次**：ACl 失配只在
    换路径启动时触发，常规 DerivedData 路径测不出来。

- **新增设置分区必须走 `SettingsContainer` 包裹**（2026-11-28 逮到的存量
  事故，v0.8.80 起坏了四版才被用户看见）：裸 `SettingsSection` 直接铺会
  被窗口标题栏压住分区标题、行内容顶满窗口边——容器负责统一的标题避让
  与内边距。新分区照抄邻近分区的骨架（`SettingsContainer` → 横幅在卡外 →
  `SettingsSection`），首启说明横幅放卡片外面（与隐私/远程页同位）。

- **本地化格式串的参数顺序必须与英文一致**（v0.8.79 冒烟当场逮到的崩溃）：`String(format: String(localized: "%@…%@…%lld…"))` 的译文把格式符顺序换了（实测摘要的中文把第二个 `%@` 写成 `%lld`）→ 运行时把 Int 当对象发给 objc_msgSend，主线程 SIGSEGV。翻译可以改措辞，不能改格式符的顺序/类型；`tests/check-localized-formats.py` 已接入 `tests/run.sh`（700 个键，顺序不一致即失败）。
- **白板前端的"渲染完成"信号只增不减，别存集合大小**（2026-12-04 E71 逮到）：
  `WhiteboardWebApp/src/main.tsx` 的 App 曾用 `setDoneCount(doneRef.current.size)`
  触发统计副作用——块数没变（连续两块单块板）时 setState 同值、React 直接跳过更新，
  `postRender` 不再发；`BoardRenderService` 等 `__lastRenderStats.at > gen` 等到 15 s
  超时。形状极具误导性：**每个 webview 进程第一张卡片必成，之后同块数的板全部超时**，
  与前后台/可见性无关（前台同样复现，白板快照测试没撞上是因为同板命中缓存、
  追加式的板块数只增不减）；讲解视频每张文字卡片都是单块板，批量成片整批失败。
  现在是 `generation`（每板 +1，块卡片据此重新上报，同内容的块也重报）+ `doneTick`
  （每次上报 +1）。超时时日志有 `board render timed out — page state: {…}`（统计 /
  卡片数 / 错误块），先看它再怀疑可见性。改前端后要重建产物：
  `cd apps/macos/WhiteboardWebApp && npm ci && bash build.sh`（`bundle.js` 进仓库，
  app 构建不依赖 node）。

- **DSP 按 `CMSampleBuffer` 分块时，整段算法不能直接塞进块里（2026-12-14 ⑤-1）**：
  `AVAssetReader` 给的 PCM 块大小不定（实测 640–8192 帧，与采样率/编码器压缩包对齐有关），
  渲染管线是逐块调 DSP 的。EQ/压缩/限制这类"样本局部 + 少量状态"的算法逐块跑没问题；
  **STFT 系（谱减、降噪、任何要重叠相加的）必须做成流式**：跨块保留输入尾巴与已叠权重，
  按绝对位置记账，只输出"窗口重叠已经叠满"的采样（本版第一次实现把整段 STFT 塞进每块，
  块尾不足一帧的部分被当成未覆盖清零——正弦变小声、噪声反而变大，E2E 当场抓到）；多声道
  共用的帧起点只在声道循环外推进一次（否则第二个声道拿到已被推进的起点、一帧都不处理，
  直接下标越界崩溃）。噪声谱这类全局量在渲染前**预读一段**（本版限制 10 秒 / 3.8 MB）估计，
  不要整段解码。输出侧不要依赖解码块大小：重排成固定 4096 帧、自己算 PTS 写
  `CMAudioSampleBufferCreateReadyWithPacketDescriptions`。
- **离屏快照（`/panel/snapshot`）里不要用 `List`（2026-12-14 ③-1）**：SwiftUI 的 List
  在 macOS 上是 NSTableView 系，离屏宿主里整块空白（行一条都画不出来）；可拍的面板用
  `ScrollView` + `VStack` 行，高度用 `onGeometryChange` 量出来再 `frame(height:)`。另外
  `VStack` 分到多余高度时会把子块**居中**（详情区被拉开半屏空档）：要贴顶就放
  `Spacer(minLength: 0)`，要贴内容高就 `.fixedSize(horizontal: false, vertical: true)`。

- **页面编辑账本是"标签页内存 + 导航后回灌"，不是一份落盘日志（2026-12-14 ③-1）**：
  journal 在页面世界（agentToolWorld 另有一本）只活到文档结束；宿主 `PageEditLedgerStore`
  按 tabID 保留最近 10 批的原始 JSON，`didCommit` 时把同 URL（scheme+host+path，忽略
  query）的批次灌回对应世界。**不落盘、不跨重启、关标签即清**——页面里可能有个人信息，
  落盘要单独的隐私与清理设计。回灌的批次进入"可重新应用"栈：当前值等于 `before` 才写
  `after`（导航后的页面本来就是 before），当前值对不上就如实拒绝（conflicts），绝不猜。
  两个坑：批次的 `before/after` 是**异构 JSON**（boolean/string），宿主不要反序列化成
  Swift 值再编码回去（会丢类型/转义），payload 逐字保留；敏感字段在脚本侧拒绝记录，
  宿主与桥只露选择器/类型摘要。

- **待跑队列暂停是启动闸门，取消条目必须唤醒等待者（2026-12-18 v0.9.38 W-10）**：暂停偏好
  `jobs.residentQueuePaused` 只阻止尚未开始的队列条目出队/启动与重启接管（`adoptPersistedQueue`
  跳过保留队列），不删除条目、不停止运行中作业；恢复时必须唤醒等待者并触发 `resumePending`。
  `BackgroundAgentRunner.waitForSlot(queueID:)` 的等待者登记在内存表里，取消/清空/移除对应
  队列条目必须立即唤醒它并返回 `queue-cancelled`，绝不能在条目已删除后仍启动；恢复/释放也
  不能再造第二个 resume。测试在封闭实例验证暂停持久化、恢复出队与取消不启动。

## 性能与页面生命周期（v0.8.84 立，先量后做）

- **"不限/关闭"的哨兵值（0、-1、nil）喂进折算函数之前先查它的约定**（v0.8.84
  发版闸门逮到的真事故，190 当场拦下）：下载并发默认 `maxConcurrentDownloads
  = 0 = 不限`，被喂进 `ResourceGovernor.concurrency()` 后 `guard limit > 0`
  把"不限"判成"不许跑"——默认设置下**每个下载永远排队**，且队列回泵
  （resume → restart → remove → `.downloadSlotFreed` 再通知）自旋成环，
  单击一次下载产生 81 万条排队日志。规矩：① 哨兵值原样透传，折算函数
  不改写它的含义（0/1 不减半）；② 调用方用语义判（先 `load != .paused`）
  而不是拿数值判；③ **队列/重试类回泵要加重入闸**——凡是"失败再排队"
  的路径都可能借通知/定时器自旋，`isPumpingQueued` 这道闸必须有；④
  排队卡死的画像 = `/downloads` 行的 id 在轮询间不断换新 + 同一 URL 的
  "queued" 日志爆量——看到就查回泵环。
- **性能改动先量后做，量出来的口径要能跨会话复现**：didFinish 的页面求值
  计数 = `GET /page/timing` 的 `jsRoundTrips`（didStart 归零、按发起点计，
  简单页面验收线 ≤4，实测 example.com=2）；启动面 = `/diag/startup` 的
  `firstWindowMs / launchAudit / restoreTabs / lazyWebViews / navGuard`；
  聚合视图 = `/diag/performance`（与 desire://performance 同一份
  PerformanceSnapshot，禁止另算）。回归探针 = `tests/perf-probe.py`
  （阈值 `tests/perf-baseline.json` 是 **Release 口径**——v0.8.92 起默认就跑 Release
  产物、超阈即失败（启动器 `tools/launch-hermetic.sh --release`）；`--config debug`
  只 WARN。发版 checklist 在 Release clean 后直接跑它）。
  改 didFinish/启动/挂起路径之前先读一遍这几个数，改完再看一遍。
- **didFinish 的 JS 往返是计费资源**：新增 didFinish 期的页面探测必须
  ① 有前置门（站点设置/opt-in/host 匹配），② 能并进既有合并探针就并
  （Feed 发现+混合内容扫描已是合一往返，http 页连 mixed 段都不嵌）。
  双语重施（`reapplyIfActive` 的 isOn guard）、阅读进度（progress>0.02
  guard）、DPP 解析（enabled guard）是"内部自带门"的样板——新路径照这个
  形状写，别在 didFinish 里加无条件往返。
- **页面级聚合上报必须声明主框架口径**（v0.8.84 批 2 的真缺口）：任何
  "每个 frame 都会发消息"的注入脚本，其数据会**互相覆盖**——page-perf
  曾被 3 节点小 iframe 覆盖主框架的 30k domNodes，大页面守护（>25k）因此
  失效。现状是双保险：脚本注入 `mainFrameOnly: true` + 原生侧
  `message.frameInfo.isMainFrame` 兜底；新聚合上报照这个双保险写。
- **beforeunload 守卫的标志语义**：`BrowserState.hasBeforeUnloadListener`
  由 page world 眼线脚本（beforeunload-watch.js，自有 accessor 影子 +
  addEventListener Proxy）在页面**注册监听器那一刻**置位，didStart 复位；
  "命中即上报、移除不清零"（多探一次只是回到旧探针行为，无损）。计数
  对称看 `/diag/startup.navGuard`：skipped=零 JS 放行（收益面）、
  probes=合成探针（保护面），两个数都应该随导航增长。眼线脚本注入两遍
  （documentStart 装钩子 + documentEnd 兜底读 `<body onbeforeunload>`
  原生值——解析器转内容属性不经 JS setter）。

## API 会话/配额/可观测（v0.8.80）

- **token 版本是会话失效的唯一真相**：`users.token_version`（改密/全设备吊销）与
  `devices.token_version`（登出/单设备吊销）都进 JWT（`ver` / `dev` / `dver`），
  `jwt_auth` 每个请求核对；不要再用"等 access token 2 小时自然过期"解释吊销延迟。
  改密只保留当前设备的 refresh token，其它设备全部吊销；旧 token（无版本字段）
  按 0 处理，迁移后仍可用到过期。
- **恢复码**：`POST /auth/recovery-code` 登录态生成（只返回一次，库里只存 bcrypt），
  `POST /auth/recover` 公开重置；成功后 token 版本 +1、全部 refresh 吊销、恢复码作废。
- **改密必须同时重包同步密钥**：`PUT /auth/password` 的 `new_kdf_salt` +
  `new_wrapped_dek` 是把其它设备的同步 DEK 用新口令重新包裹；**iOS 端没有同步
  主密钥/DEK**，所以不要在手机上提供改密（改了会让其它设备的同步数据永久解不开）。
  手机端账号安全只做只读/吊销类动作；改密留在 Mac（它持有密钥材料）。
- **审计**：`audit_events` 记录 register/login/logout/password_changed/device_revoked/
  recover/recovered 等；`GET /auth/audit` 给自己看，`desire-admin user audit` 给运维看。
- **配额原子化**：push 在同一事务里 `INSERT IGNORE sync_quota_daily` → `SELECT … FOR UPDATE`
  → 预留/更新，再写业务行与 `sync_usage`；不要再加"先查后写"的配额检查。
- **S8**：`table_for` 把 `history@<profile>` 也映射到 `sync_history_items`（0021 已把该表
  domain 加宽到 64 并搬迁旧行）；通用 GC 还会扫 `sync_items` 里出现的档案后缀域。
- **迁移 0021 / 0022**：部署前必须跑 `desire-migrate`（0021：token_version/recovery_hash/
  审计表/配额表/历史表加宽与搬迁；0022：`sync_user_storage` 回填 + 每用户存储上限）。
  **DB 级脚本必须在真库上跑过才算过**——脚本是 `tests/api-db-e2e.py`（需要 dev 明验证码与
  已迁移的库，无库时退出码 2）和 `tools/api-sync-gc-smoke.py`（走 `mysql` 命令行客户端）。
  真库有三条路：① **用户 homelab 的 k8s 集群（2026-12-05 起的常规路径）**——MySQL 8.4.10 /
  Redis 8.8 各有 NodePort（30306 / 30379），任一节点 IP 都能连；连接信息在
  `~/volumes/code/pve-rs/h225/apps/db/` 的清单里。**那两份清单含明文密码，处理规则
  是硬性的（2026-12-05 泄漏事故后修订）**：不许 `cat` / `grep` / `sed` 它们（当时的
  "用 sed 掩码"在 BSD sed 下没生效，密码直接进了会话输出）；脚本必须**在进程内解析**
  清单并连接，连接串只经**环境变量**传给子进程、不落任何文件；用完删掉临时目录，
  并核对服务端状态（无 `desire_e2e_*` 库、Redis 测试 db `DBSIZE` 为 0）。**只用自己的专用库**
  （如 `desire_e2e_<tag>`，用完 DROP）和 Redis 里空闲的 db 号——实例上还有别的项目的库。
  本机没有 mysql / redis-cli 客户端：查询用 `uv run --with pymysql python …`，
  GC 冒烟要的 `mysql` 命令行放一个等价垫片进 PATH；② `scripts/dev-stack.sh up`
  （docker compose，本机没有 compose 就起不了）；
  ③ CI 的 rust job（MySQL 服务上跑同一套，推送后才有）。反面教材：v0.8.81 批 1 的「每用户
  游标行上限」按 `sync_pull_cursors.id` 取保留集，而那张表没有 id 列（主键是
  user_id+domain+device_id）——真跑 GC 每轮 1054，排在后面的审计修剪 / 过期游标清理从没执行
  过、`POST /sync/gc` 一直 500，直到 2026-12-05 在真库上跑冒烟才暴露（4c3127be）。**新增或
  改写 SQL 的提交，落地前在真库上跑一遍受影响的脚本**；`cargo test` 覆盖不到列名是否存在。
  另：`crates/api` 包有两个 bin（`desire-admin` / `desire-api`），`cargo run -p desire-api`
  必须带 `--bin desire-api`（8729df58）。
- **凭据同步域（v0.8.92 件 1：`passwords` / `payment_cards`，默认关）**（纯逻辑
  `Sync/CredentialSync.swift` 进 harness；决策见 `docs/ROADMAP-0.8.92-PLAN.md` 件 1）：
  ① **服务端零迁移**——`sync_items` 是通用表，加域只是 `DOMAINS` 白名单（此前 7 个域也都没
  配迁移）；客户端 `SyncDomain` 的 rawValue 与它逐项一致（Rust 单测钉了条数 19）。
  ② **身份**：密码 = `PasswordSyncCore.identity(域名, 用户名)`——那是钥匙串的身份；
  `PasswordEntry.id` 每次启动重新生成，不能当跨设备身份（域名带长度前缀保证单射）；
  卡片 = UUID。改域名 / 用户名在同步语义上是"删旧建新"，旧身份必须留墓碑
  （`PasswordStore.update`）。
  ③ **秘密只在后台线程读**：`interactive: false` 挡不住系统的"允许访问"授权窗，在主线程上
  读钥匙串 = 签名身份一变就整个应用冻住。SyncStore 在 collect 前
  `await prefetchCredentialSecrets`（20 秒超时；超时本轮不带还没读到的条目，下轮再试）；
  读不到的条目照常参与 LWW 裁决但**不上送**（绝不拿空密码盖掉别的设备）。凭据域的适配器
  排在最后，预取卡住也不挡别的域。
  ④ **`PasswordStore` 不能进启动路径**（构造要枚举钥匙串属性）：SyncStore 拿的是取用闭包
  `passwordStore: { privacyState.passwordStore }`，本地变更订阅在域打开时才装
  （`installCredentialObservers`）。往 SyncStore 加新域时**别照抄**别的域那行
  `observeLocalChanges(x.objectWillChange, …)`——先问它的源 store 是不是懒构造的。
  ⑤ **冲突标签不得带秘密**：`SyncConflictLabel` 的兜底规则是"第一个非空字符串值"，对密码
  载荷会取到密码本体并写进冲突记录（明文落偏好，桥 `/sync/conflicts` 读得出）。凭据形状
  排在一切兜底之前、兜底跳过秘密键；改这个函数先跑 harness 的 `testSyncConflictLabelSecrets`。
  ⑥ 定向检查 `bash tests/run-targeted.sh sync-credentials sync-conflict`（脚本自己起两个
  **后台**封闭实例，不占前台；需要本地 API 在 18090，查库断言需要 `DATABASE_URL`——连续
  跑会注册账号的脚本前清掉测试 Redis 库里的 `desire:rl:*`，否则撞"注册每小时 10 次"）。
  桥的 `/passwords/verify`、`/payment-cards/verify` 只回答布尔——必须知道秘密才问得出 true。
  未做：iOS 不读这两个域（账号只读的设计不变）；设置页一次性说明与关闭态副标题的目测。
- **技能 / 模型档案 / 自定义搜索引擎同步（v0.8.92 件 2）**（纯逻辑 `Sync/SyncAgentItems.swift`
  进 harness；服务端同样零迁移——`agent_skills` 已在 `DOMAINS` 白名单里）：
  ① **都是"一条记录"的 LWW，合并直接走 `FlatSyncMerge`**（`AgentItemSync`），没有另写列表合并：
  档案 / 引擎在 `agent_prefs` 域里**按条各一条**（client_id = HMAC(`"profile:<uuid>"` /
  `"engine:<uuid>"`)），技能是新域 `agent_skills`（技能目录下每个文件一条，身份 = 相对路径）。
  整张列表比时间会让两台设备各自新建的条目被对方抹掉。
  ② **档案的两个字段整个不进载荷**：`headers`（自定义网关的请求头常夹带密钥）与
  `keychainAccount`。`ModelProfileSyncItem` 是可同步子集；盖写到本机时保留本机的这两个字段，
  新建时请求头为空、Key 由本机自己填。harness 的无密钥断言扫的是**编码后的条目**。
  ③ **内置预设不同步**：各设备的内置档案 id 是各自生成的，同步过去会变成重复的一份。
  ④ **修改戳**：`AgentPreferenceStore.profiles` 的 didSet 按内容（`withoutStamp`）比对盖戳，
  自己盖戳引发的嵌套 didSet 靠 `isStampingProfiles` 挡掉；远端合并落地期间
  （`isApplyingProfileSync`）不盖"现在"——戳必须取远端的，否则会把刚收到的版本当成自己的
  新修改推回去。旧档案 / 旧引擎在载入时一次性补戳（没有戳 = LWW 里"从未改过"）。
  **`@Published` 属性在 init 里赋值同样触发 didSet**（属性包装器走的是计算 setter，
  "init 里赋值不触发观察器"只对存储属性成立）：首跑时每次启动都把全部档案盖成当前时间，
  重启过的设备永远在 LWW 里赢。所以盖戳要等基线就绪（`hasProfileBaseline`，init 末尾置真），
  基线没就绪只记不盖。排查手法：`Log.agent.info` 打调用栈（`Thread.callStackSymbols`）+
  `/usr/bin/log show --info --predicate 'subsystem == "me.siwi.Desire"'`（同一处先用 NSLog
  打探针，`log show` 里没出现，原因没追——要用就用应用自己的 `Log`）。
  ⑤ **技能目录没有变更通知**（设置页 / Agent 工具 / 访达都会改它）：每轮同步前
  `noteSkillTreeChanges()` 比对目录清单，不同就标脏；删除靠"上次见过的清单 vs 盘上"推导
  墓碑，谁删的都算。**清单与待删清单存数据目录（DiskStore `sync.agentSkills.state`），
  不进偏好**：清单说的是"这个目录上次有哪些文件"，与目录分开存就会把别的目录的文件
  当成"被删了"——双设备 E2E 首跑抓到（两套实例共享隔离偏好域，B 一启动就按 A 的清单
  给 A 的文件推了墓碑）；用户换数据目录 / 重置数据是同一种场景。戳 = mtime **取整秒**
  （清单落盘后还要与盘上比相等，亚秒精度存不住）；
  远端文件落盘时把 mtime 设成远端的戳，下一轮合并以此为准、不往返改写。单文件按载荷 JSON
  编码后 ≤150KB（服务器单条 ≤256KB，密文 base64 再涨 1/3），超限的不同步。带 BOM 的文件当
  二进制存（`String(contentsOf:)` 解码会把 BOM 吃掉，当文本存就改了文件）。远端路径过
  `SkillSync.isSafeRelativePath`（拒绝绝对路径、`.` / `..`、空段）才落盘。
  **相对路径不能按根路径长度硬截断**（E2E 首跑抓到）：封闭实例的数据目录在 `/tmp`（实为
  `/private/tmp`），目录枚举器给的是解析后的地址，硬截断得到的是 `S/skills/x.md` 这种残片
  ——而同步、桥、落盘三处都用这个路径。统一走 `SkillStore.syncFileRecords()` +
  `SkillSync.relativePath`（两边各自解析符号链接，harness 用现建的符号链接钉住）。
  新实例自带二十来个内置技能，所以技能域查库的行形状跟当时的目录走（线上的 client_id 是
  HMAC，认不出是哪条）。桥写文件取正文**不用 `string()`**——它裁剪首尾空白，文件内容要逐字节一致。
  ⑥ 定向检查 `bash tests/run-targeted.sh sync-skills sync-agent-prefs`（后台封闭实例 + 真库
  密文断言，前置同 `sync-credentials`）。桥：`GET /skills/files`、`GET /skills/file?path=`、
  `POST /skills/file/write|delete`、`GET /search-engines`、`POST /search-engines/add|remove`。
  **桥里改设置一律用 `AppState.live?.settings`**——`Settings` 不是单例，`Settings()` 每次
  新建实例，写进去的改动落了盘但在跑着的实例里看不见（要重启才生效；E2E 里表现为"引擎
  一直不上送"）。读一次就走的老端点（`GET /settings`）还在 `Settings()`，没动。
  未做：iOS 不读这些域；设置页里技能域开关的目测。
- **可信来源**：`ip()` 只读 `x-desire-client-ip`（`middleware::client_ip` 写）；只有
  `DESIRE_API_TRUST_PROXY=true` 才解析 XFF。不要在业务里直接读 `x-forwarded-for`。
- **每用户存储上限**在 push 事务内锁 `sync_user_storage` 行后按 delta 判定；0 = 不限。
- **可观测**：`/metrics` 有延迟直方图（`desire_api_request_duration_ms_bucket/_sum/_count`）
  与 `desire_api_ws_connections`；WS 每用户 8 条上限、60s 重验证。访问日志在 `jwt_auth`
  里补 `user_id`（`request_context` 在外层拿不到 claims）。

## v0.9.39 新增决策与边界（2026-12-18）

- **P-11 身份观测历史只读展示、不参与授权**：`PromotionIdentityHistoryCore` 只接受白名单元数据并在显式 verify 后记录；同账号 300s 去重、每账号 20/全局 200 裁剪；损坏历史回退空并保留 `loadWarning`；删除账号清历史；不存 cookie/HTML/密钥，不改变身份核验或发布判定。
- **B-10 下载重链先校验后改记录**：只处理已完成且文件缺失的条目；目标存在/非符号链接/非目录/可读，有 hash 时流式 SHA-256 必须匹配，大小不持久化新基线；基线失败零修改；只改历史 fileURL/filename，不移动文件；同路径占用需 `replace=true`。
- **A-10 迁移包不含秘密且导入只追加**：`desire-model-profiles/1` 白名单字段；导出默认排除内置档案，header 敏感键全部剥离，Keychain/API Key 永不写出；导入预览只读，apply 创建新 id/keychainAccount，冲突 `rename`/`skip`，不改 active、不覆盖现有档案；不新增同步域。
- **F-10 适配包覆盖前快照失败即中止**：persist（更新）与 saveDraft 在目标存在时先写 `dpp-adapter-history/<safeName>/<entryID>/{manifest,adapter.json}`（最多 8 份，manifest 用 `.secondsSince1970` 同一编解码器）；快照失败抛 `backup-failed` 阻写；回滚校验 manifest/hash/大小/decode/name/pin，先快照当前为 pre-restore，恢复后禁用需显式启用；删除适配器清历史。
- **W-11 队列排序改 priority 不改锁定与唤醒语义**：只有可取消且无 claim 的条目可 top/up/down/bottom；重写连续 priority 持久化；waiters 唤醒按队列当前位置（已删条目仍优先，随后 queued 按新顺序，无 queueID 靠后，同位置按 seq）；运行/占用拒绝；暂停/取消/resume/接管真值表不变。
- **V-11 批量重链只做同名匹配与一次提交**：SourceRef/SourceMedia 新增 Optional `fileSizeBytes`（旧工程 nil 兼容、nil 不编码）；扫描跳过隐藏/符号链接，depth≤4/数量≤3000，同名多候选按大小→类型/时长 0.5s/宽高过滤，多个仍 ambiguous 由用户选择；apply 全量校验失败零修改，source id/顺序与片段效果保留、一次 undo；不改素材文件、不做全量哈希。
- **I-10 备份历史操作只动历史目录**：delete/clear 需 confirm；export 输出路径不得落入当前/.bak/历史目录，已存在需覆盖确认；临时隐藏副本校验后原子落位；invalid 条目不可 export/restore；当前工程与 `.bak` 始终不动。
- **O-12 办公备份事务统一到 begin/commit/rollback**：`.docx/.pptx/.xlsx` 全部原位写入口在覆盖前轮换旧 `.bak` 到隐藏 `.<name>.history`（最多 3 份），失败回滚恢复原 `.bak`/历史；restore 先 zip 校验/快照当前/临时副本原子替换，选中条目保留；非支持扩展保持旧 `.bak` 不建历史；历史与固定 `.bak` 不参与同步。


## v0.9.40 边界与决策（2026-12-19）

### 运营日历冲突预检与批量改期（P-12）

- 冲突规则集中在 Foundation-only `PromotionCalendarConflictsCore`（8 类：date/overlap/readiness/campaign/runbook/duplicate/platform/window 等，按严重度排序、最多 200 条），只读报告与预览不写状态；改期建议最多顺延 `maxShiftDays`（1…30，默认 14）且每天草稿上限 5，无可用日期返回 `no-slot` 不静默。
- 应用只更新 draft 帖子的 `plannedFor`/`updatedAt`，一次 persist；不改状态、不发布、不删帖。应用前全量校验，任何剩余冲突/非法提案整批拒绝零变更；`confirm:true` 必需。桥三端点 + 日历冲突徽标/Sheet。

### 下载库批量重链与失效记录清理（B-11）

- 扫描所选文件夹递归 ≤4 层/≤3000 普通文件（跳过隐藏/符号链接），按 basename 匹配缺失 completed 非无痕记录；用记录字节基线 + `DownloadRelinkCore.plan`/probe 验证唯一候选，多候选 `ambiguous` 由用户选择。
- 应用为只读文件系统操作：对当前路径/目标/哈希/大小/占用做全量复核，失败零修改；成功更新历史引用并一次持久化，不移动/不写入/不删除下载文件。清缺失记录必须 `confirm:true`，仅删 completed 非无痕且仍缺失的行，不动进行中或有文件的行。

### MCP 工具清单基线与变更审查（A-11）

- `MCPToolInventoryStore` 只持久化服务器 ID/名、工具名、schema/描述 SHA-256 摘要与注解派生风险/提示位，不保存描述/schema 原文、token 或密钥；schema 摘要先解析 JSON 再 `.sortedKeys` 重编码，避免键序/空白误报。
- `MCPStore.setCachedTools` 是全部成功工具表写入的统一 hook（connect/stdio/refresh），首次观察即基线，后续只更新 latest；连接失败 nil 不覆盖。`accept` 需 `confirm:true`，只把 latest 设为基线，不改工具启用/禁用或审批配置；删除服务器清理记录；损坏文件回退空并标 `loadWarning`。

### DPP 适配包历史差异与回滚预检（F-11）

- `DPPAdapterHistoryDiffService` 只读读取当前适配器与 F-10 历史快照（`validSnapshot` 校验 manifest/decode/name）；`DPPAdapterHistoryDiffCore` 比较 metadata/version/opsVersion/logins/notes/packageHash、hosts/pathPrefixes/ignore、协议标量与字典/actions/download 规则，忽略时间戳，sourceURL 只暴露 changed 布尔，输出风险 flags。
- 每分区最多 50 条、总计 200 条（`truncated` 标记）；不执行适配器、不联网、不调用 restore/import、不修改任何配置。桥 `GET /dpp/adapters/history/diff` + Compare Sheet。

### 定时任务运行历史导出与保留清理（W-12）

- 导出 JSON `desire-task-runs/1` 默认只含元数据；`includeContent:true` 才带 prompt/context/output，经 `JobLogRedactor` 脱敏并截断到 4000 字符（`contentTruncated`）；error 始终脱敏截断到 500；先校验父目录/输出存在性，默认拒绝覆盖，临时/原子写。
- 清理只针对终态且 `finishedAt != nil` 的记录；按过滤条件选候选，每任务保留 `keepLatestPerTask` 最新 N 条（`keptLatestCount`），`remainingCount = runs.count - removedCount`、`protectedCount` 为全部 runs 中不满足基础条件的数量（非按任务筛选子集）；需 `confirm:true`，只删 runs 并保存一次，不改任务定义/调度/预算。

### 图像预设迁移包（I-11）与 LUT 重链（V-12）边界

- I-11 包只含四类预设字段值（不含图片/图层/路径/文本），在 1MB/300 条上限内全量校验；add 新 UUID、replace 保留现有 ID、内置画笔名保留不可替换；只写四个既有预设键且每 Store 一次赋值，不改文档/图层/撤销栈；旧 `/image/edit` 单类命令不变。
- V-12 仅检查工程引用的 LUT，不扫描未引用目录；预览/apply 只接受非 ok 引用并全量校验，受管导入保留其余调色，一次 commit/undo；clear 只清非健康引用的 `lutPath` 并复位强度（其余全中性时 grade 归一 nil），不改/不删源 LUT 文件。


- **休眠标签唤醒的恢复竞态不得弹“渲染进程崩溃”横幅**（v0.9.40 用户实测修复）：
  挂起时 `loadHTMLString("")` 清页后旧内容进程的退出回调可能在唤醒恢复期内才到达；
  `lastRestoreAt` 3 秒内归为 `restoreRace` 时只静默重载（记录诊断）并保持
  `contentProcessCrashed=false`，不显示顶部崩溃横幅；真正的页面崩溃仍走原有
  自动重载 + 10s 崩溃循环保护。回归 `tab-restore-safety`、`tab-restore-forward`。

## v0.9.42 边界与决策（2026-12-19）

### 运营发布审计包与脱敏导出（P-14）

- `PromotionPublicationAuditCore`（Foundation-only）只从已保存 attempts 派生白名单 `Entry`（无 title/body/cookie/header/key 字段），origin 仅保留 scheme://host[:port]，verifiedURL 去凭据/查询/fragment 并截 512；`periodStart <= createdAt < periodEnd`、区间 ≤366 天、最多 100 条、稳定排序；`makeAudit/auditJSON/auditMarkdown/makeManifest/verify` 均可独立测试。
- `PromotionPublicationAuditService` 导出仅在父目录创建 `.PublicationAudit-*.tmp-*`，写 audit.json/audit.md/manifest.json 后逐文件回读 + verify，再原子改名为新 `PublicationAudit-<UTC>/`；已有目录 `output-exists`、无 attempts `no-attempts`、失败清理临时；`verify` 只读目录/常规文件/非 symlink，非法字段/哈希/缺文件/计数/排序均报 issue，额外文件仅 warning `extra-files`。不触发发布动作、不改 attempts/ledger/账号。

### 过滤订阅历史与回滚事务（B-13）

- 历史仅保存 raw ABP 文本 + `VersionMeta`（`StorageRoot/filter-history/<listID>/<entryID>/{meta.json,rules.txt}`），每列表 3 代、单版本 8MB、总量预算 64MB；`FilterListStore.fetchAndCompile` 在覆盖旧 raw 前先捕获 `update` 快照（失败则 `history-write-failed` 且不覆盖）；`restoreHistory` 先校验 confirm/entry，取消进行中的更新并推进 generation，以临时 probe identifier 编译候选；成功后保存当前 raw 为 `before-rollback`，写旧 raw 并用 canonical identifier 编译/安装；编译失败恢复旧 raw（best-effort）且保留旧 active。历史目录损坏条目标 invalid，不删除其它有效版本；清理历史不动当前 raw/canonical/controller。

### 模型档案非密钥健康检查（A-13）

- `ModelProfileHealthCore` 指纹只含格式/端点/模型/header 名（排序）/keychain 账号/hasKey 的长度前缀哈希；结果不存端点/密钥/header 值/响应正文。`ModelProfileHealthService` 单飞（checking guard）、批量 ≤32、并发 3、timeout 1–30s（默认 8s 钳制），通过非交互 Keychain 读取；无 key/坏配置不发请求并归 `missing-key`/`invalid-config`；`AIConnectivity.probeChatOutcome` 与 `probeChat` 共用请求构造，200 流首行即 ok；结果持久化 `StorageRoot/model-health.json`（≤64 条/128KB，损坏告警）；不改 active/fallback/bypass/profiles/Keychain。

### DPP 健康回归对比与审核包（F-13）

- `DPPSelectorHealthDiffCore` 按 target path 对齐两份脱敏快照，状态严重度排序 visible<hidden<ambiguous<missing<invalid，输出 appeared/disappeared/regressed/improved/changed 及新增 missing/invalid/ambiguous/recovered/visibleDelta，最多 200 行 truncated；指纹变化单独标记；不记录页面值/rect/query/原文。
- `DPPAdapterCheckupCore/Service` 导出 `adapter.json`（sourceURL/loginURL 去查询凭据）、validation 摘要、最多 10 条 health、可选 diff、`checkup.json/md` 与 manifest（≤4MB，schema 固定）；临时写+回读 verify 后 rename，不覆盖已有；verify 只读校验文件/哈希/计数/schema/forbidden 字段，不安装/执行/改 health/history。

### 待跑队列来源级暂停/取消（W-14）

- `ResidentQueueSourceControlCore.Gate` 优先级 disabled > 全局暂停 > 来源暂停 > 槽位 > start；来源暂停集合经 `AppPrefs.defaults` 键 `jobs.residentQueuePausedSources` 持久化（规范化、去重排序、≤64）。`ResidentQueueStore.enqueue` 对暂停来源先返回 `source-paused` 零写；`BackgroundAgentRunner` waiter 对暂停来源保留不启动且不阻塞其它来源/槽位，恢复时按队列顺序唤醒；`cancelPending(sourceKey:confirm:now:)` 复用 claim 取消判定，跳过 running/活跃 claim，支持 stale/corrupt claim 清理并一次 persist；不停止运行中任务。

### 混音方案跨项目迁移（V-14）

- `VideoMixTransferCore` 包 schema `desire-video-mix/1` 仅含方案名 + 便携轨道（name/kind/order/muted/solo/gainDB），≤1MB/12 方案/128 轨；不含媒体路径/片段/UUID；decode 严格校验 schema/重复名/增益范围。`makePlan` 按名称唯一匹配、空名同 kind 序号提案、多候选 ambiguous、无匹配 unmatched；plan 10 分钟过期并绑定目标工程轨道签名（track id/kind/name）。
- `VideoMixTransferService` 仅存内存计划（最多 8）；apply 校验过期/签名/映射/类型/重复目标/容量，冲突策略 rename（唯一后缀）/skip（零改动）/replace（需 confirmReplace，保留现有 snapshot ID），一次 `VideoEditorStore.commit`（一步 undo），不修改当前轨道混音；失败零改动。

### `.desimage` 整理副本（I-13）

- `ImageProjectCompactCore` 以 `ImageProjectSaveCore.expectedSet` 为白名单，只接受 ≤5000 文件/≤2GB/无 symlink/无缺文件/无缺失 manifest 的包；orphan 统计全量字节、列最多 200；输出必须是源外新/可覆盖的 `.desimage` 目录路径，拒绝隐藏/历史/符号链接/缺父目录/缺扩展；已有目录无 overwrite 返回 `output-exists`，非目录文件始终 `invalid-output`。
- `ImageProjectCompactService` 在后台复制 manifest 与期望层/蒙版（1MB 分块 + 每文件 SHA-256/大小回读），复用 `ImageProjectPackageService.inspectPackage(exact:true)` + 图像可解码校验；临时目录验证通过后原子安装；覆盖时先隐藏备份旧目录，装新失败/验证失败恢复旧目录并清理临时，成功删备份；源包只读不改。

### Office 批注/修订/宏清理副本（O-15）

- `OfficeCleanupCore` 定义 docx/pptx/xlsx 能力矩阵与固定宏白名单：DOCX 清批注标记/部件/rels/Content_Types、accept/reject 简单修订（复杂/嵌套跳过并计数）、清宏；PPTX 清旧式批注/commentAuthors/rels/types，检测现代 threaded 批注时拒绝 removeComments（仅宏仍可清），不支持修订；XLSX 仅清宏；非法/空选项 `invalid-input`，签名存在告警 `signature-invalidated`。
- `OfficeCleanupService` 后台解析源 zip（≤100MB/5000 文件、unsafeMember/符号链接拒绝、主部件/Content_Types 必需、旧格式/OLE `encrypted-or-legacy-format`），解包仅做映射白名单变换；重打包 `zip` + `unzip -t`，二次解包逐文件哈希对比未改部件与编辑结果，语义回读断言批注/修订/宏确实消失；全部通过后才对输出原子替换（overwrite 需显式），失败清理工作/校验/临时目录，源文件只读。

### console 拦截绝不主动内省页面对象（2026-12-22）

- `console-intercept.js` 的日志路径不得对任意页面对象/函数调用 `String`/`toString`/`valueOf`、读取属性或 getter；反调试站点（Boss 直聘）把带计数陷阱的对象传给 `console.log`，预览触发计数 ≥2 即反复刷新页面。日志只用 `typeof` / `Array.isArray` 分类并保存对象句柄；用户显式展开时 `__desireConsole.describe` 只读 data descriptor（accessor 不调用）并用 `getAttribute` 读元素 id/class；console 包装保持 name/length/toString 的 native 外观。回归入口：`tests/console-trap-safety-e2e.py`（`console-trap-safety`）。
