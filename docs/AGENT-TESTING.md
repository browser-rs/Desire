# 测试与自动化细则（踩坑经过）

> 2026-12-13 从 `AGENTS.md` 整段搬来（AGENTS 瘦身），内容原样保留。**规则版在 `AGENTS.md`「测试与自动化」**；这里是每条规则背后的现场、判据与取证手法——规则没写清为什么、或要复现某个环境问题时，再读对应条目。

## 测试与自动化：只用 CLI 桥，禁用 UI 自动化

- **查编译警告只有一种正确姿势：`xcodebuild … clean build 2>&1 | grep -E "warning:"`**
  （2026-09-23 踩，代价是 v0.3.12 带着 6 条警告发了出去，用户从 Xcode 里贴回来才发现）：
  ① xcodebuild 输出里**路径在 `warning:` 之前**（`<path>.swift:12:3: warning: …`），
  惯用的 `warning:.*\.swift` 一条都匹配不到，据此报"零警告"是假的；
  ② **增量构建只重编改动的文件**，没碰过的文件里的警告根本不会出现——要下结论
  必须 `clean build`。另：`appintentsmetadataprocessor` 那行不是代码警告，可忽略。
- 应用以 `--automation` 启动后，`127.0.0.1:8799` 提供完整 JSON 接口

- **强杀（`pkill -9`）后首启可能没有主窗**（2026-10-20 实测）：桥活着、/state
  可响应但 tabs=0、无 Agent 会话——强杀跳过了退出路径的会话/窗口状态落盘。
  **优雅退出（`osascript quit`）后重启即恢复**。所以自动化探针/套件/发版验证一律
  **以 tabs≥1 为主窗就绪判据、失败时先 quit 再 open**（不是再 pkill）。产品侧
  "崩溃后首启无窗"已有多层兜底：主窗场景 `.defaultLaunchBehavior(.presented)` +
  `LaunchWindowHealer`（2.5s 早救 + 4/8/12/20s 阶梯 + 最终重启一次）+ 空窗重试恢复；
  探针 `tools/crash-restore-probe.sh`（连续强杀/重启，判 tabs≥1）。2026-12-05 复核
  后**不再列为待修项**，继续按用户实测观察。
- **桥开不了第二窗口**（2026-10-20 会话接力实测）：`POST /command {"name":"newWindow"}`
  返回 ok 但**没有新窗**——它走 SwiftUI `openWindow`，桥上下文里拿不到场景环境。
  双窗自动化：`osascript -e 'tell application "Desire" to activate'` + CGEvent
  `postToPid` 注入 ⌘N（`virtualKey 45 + .maskCommand`），再用 `GET /agent/windows`
  确认两个注册会话。另：`windowVisible` 判据扫 webview 的 window，新标签页上的
  webview 没挂载会误报 false——判窗口存在用 `CGWindowList`（本机实测两窗两条）。
  （见 `Desire/App/AutomationServer.swift` 头注释）。
- **禁止** System Events 键盘注入 / 坐标点击：多全屏 Space 环境下会
  切空间、误注入前台其他应用，且 SwiftUI 窗口内 Menu 无法按名点击。
- **禁止**把"打开某页面"做成 UI 操作 — 一律
  `curl -X POST .../navigate -d '{"url":"…"}'`。
- 截图两条路：`/screenshot` 只拍 **webview 内容**（SwiftUI 覆盖层如
  错误页/手柄/标尺不在其中）；要拍整窗用
  `screencapture -o -x -l <winid>`（winid 用 CGWindowList 取）。
- 启动流程（顺序敏感，2026-11-25 修订——**一律用脚本**）：
  `tools/launch-hermetic.sh [dataDir|--fresh] [--activate] [--release]`（默认 `/tmp/desire-e2e/data`；
  `--fresh` 每次 mktemp 唯一目录并打印路径，**并清空隔离偏好域**，套件连续跑用它
  避免脏基线——固定偏好域会跨实例继承，2026-11-28 实测上一个测试设的下载时段窗口
  把 190 的下载用例卡在窗口外；`--activate` 启动后立即激活，启动指标/190 用它；
  `--release` 跑 Release 产物——perf-probe 的阈值口径，Release 产物与安装版同
  bundle id，寻址仍按 bundle 路径），然后 `curl /state` 验证桥活着再继续。桥端点的
  落盘输出（整页 PDF / 截图 / 面板快照 / 记忆导出）在封闭实例里统一进
  `<dataDir>/Automation/`（`AutomationOutput`），不再写用户主目录。
  脚本做三件事：按 DerivedData 路径结束旧的
  开发实例（先 SIGTERM 再兜底 -9）、`open -g` 后台启动（不抢前台）、带 `--data-dir`。
  三条都是踩出来的：
  ① **不要 `pkill -x Desire`**——按进程名会连 `/Applications` 的安装版一起杀
  （不可触碰清单）；按 DerivedData 路径只影响开发实例。
  ② **必须带 `--data-dir`**——否则启动时会恢复安装版保存的会话，并把停滞采样、
  系统诊断、E2E 业务数据写进用户真实存储。
  ③ **系统偏好在应用内隔离**（2026-11-25 真事故）——`--data-dir` 只重定向文件存储，
  偏好按应用标识存放、不随它走：测试里"激活假档案"把用户的活动模型服务改掉，
  用户的安装版随后整晚指向错误的模型服务（同一晚发生了三次，其中两次是我
  "验证修复"时造成的）。现状：全应用 560 处偏好读写都经 `AppPrefs.defaults`
  （`UserDefaults.standard` 与不带 store 的 `@AppStorage` 全仓零残留），封闭模式下
  它是独立域 `me.siwi.Desire.automation`，不进用户偏好；`HermeticLaunchGuard`
  在 `DesireApp.init` 第一行自检这一点，不成立即拒绝启动（放在
  `applicationWillFinishLaunching` 里太晚——那时 AppState 已构造完、偏好已被写）。
  **别再试 `CFFIXED_USER_HOME`**：命令行小程序实验里看似有效，对真实应用包无效
  ——守卫日志写着"已隔离"而偏好照样被写。
  **验证任何会启动进程的改动前后，都要核对**
  `defaults read me.siwi.Desire aiActiveProfileID` 与偏好文件的修改时间/指纹没变，
  并等后台任务（25→8 秒的回填等）跑完后再核对一次。**
  隔离后测试实例的偏好是全新的一份：依赖既有设置的套件（访问等级、通知策略等）
  要经桥在实例内设置（`/agent/send "/access full"`）。封闭性断言看 `/state` 的
  `startup` 四项：`dataDir`（存储）、`prefs == "isolated"`（偏好）、
  `secrets == "file"`（密钥）、`windowFrames == "blocked"`（窗口位置，见下）。
  清理隔离域：`defaults delete me.siwi.Desire.automation`
  （cfprefsd 可能在实例退出后再落一个空壳，重删即可）。
  **钥匙串是第四类污染（2026-11-25 批 4 实测，当晚的事故）**：这里上一版写着
  "仍然共享 Keychain——假档案的 key 会写进登录钥匙串，删档案即清"，事实严重得多。
  v0.8.0 起全部 AI Key 与同步令牌合并存在**同一个** InternetPassword 条目里
  （service `me.siwi.Desire` / account `app-secrets-v1`），读写都是整条读—改—写：
  隔离实例启动即读出用户全部密钥（日志 `[me.siwi.Desire:keychain] read
  account=app-secrets-v1 … status=0`），保存测试 Key 时把该条目整个重写——而
  **写入 = 先删后加，重建条目的进程成为条目属主**。开发构建（Apple Development
  签名、Team F8JZTX6J52）重建之后，本机自签、无 Team 的安装版不再在访问名单里，
  下次读 Key 要重新授权。现状：带 `--data-dir` 时 `KeychainService` 的全部读写转到
  `<data-dir>/keychain/` 文件库（`FileKeychain`，明文、只放假凭据），真实钥匙串
  连读都不读；`HermeticLaunchGuard` 同时自检这一项，不成立即拒绝启动。
  **跑任何会碰密钥的测试前先断言 `startup.secrets == "file"`**，跑完核对真实
  钥匙串的条目数与 `app-secrets-v1` 的修改时间没变。查元数据用
  `security dump-keychain`（不带 `-a`、不带 `-d`）：条目是 InternetPassword 类，
  `find-generic-password` 与 `find-internet-password -s` 都查不到它；
  `dump-keychain -a`（导访问名单）会挂住，别用。`"acct"<blob>="ai-key-profile-`
  的 10 条是 v0.8.0 之前的旧版独立条目，不代表现在的存放位置——按它数会得出
  "测试没写钥匙串"的假结论。
  **窗口位置自动保存是另一条旁路（2026-12-04 E71 那次运行逮到，上一版守卫从未生效）**：
  SwiftUI 的 Window 场景存窗口位置（`NSWindow Frame main-AppWindow-1`、
  `settings-AppWindow-1`）走 `UserDefaults.standard` = 用户的真实偏好，而且**实测它
  不给窗口挂 autosave 名、直接 `saveFrame(usingName:)`**。2026-11-30 写的守卫靠 KVO 听
  `frameAutosaveName`、变了再清——**是死的**，两头都不成立：`setFrameAutosaveName:`
  返回 Bool，Foundation 明写 "KVO autonotifying only supports -set<Key>: methods that
  return void"（这行就在实例的启动日志里，当时没看）；写入走的也不是挂名那条路。
  泄漏形状：`WindowChromeGuard` 照常打 "autosave cleared (was '')"、从未出现
  "re-cleared"，而偏好文件里的主窗口位置换成了封闭实例居中的 900×632（启动后 17 秒，
  激活 + 批量任务期间）。现状：
  `HermeticWindowAutosave` 在 `DesireApp.init`（任何窗口出现之前）于 `NSWindow` 上替换
  `setFrameAutosaveName:`（非空名字一律拒绝）与 `saveFrame(usingName:)`（丢弃），清名
  （空串）放行；`WindowChromeGuard.protect` 对窗口自己的类再补一份，并摘掉进窗口时
  已挂着的名字。`/state` 的 `startup.windowFrames` 报 `blocked` / `leaking:<名字>`，
  agent-eval 把它列为第四项闸门；其余套件只查前三项，**跑完仍要核对偏好文件指纹**
  （`stat` 的修改时间 + `shasum`）。**KVO 挂在非 void 的 setter 上不报错、也没有任何
  通知**——依赖某个观察者兜底之前，先在统一日志里搜 `KVO autonotifying`。
- **正式版开着是常态，脚本只认开发实例**（2026-12-05，v0.8.92 件 6）：用户日常开着
  `/Applications` 的正式版、测试起 Debug 构建，两者同名、bundle id 不同（`me.siwi.Desire` /
  `me.siwi.Desire.debug`）。一切寻址走 `tests/e2e_guard.py`：`activate_dev_instance()` 按桥
  所在进程的 bundle 路径 `open -a`、`quit_dev_instance()` 走桥、`kill_dev_instances()` 只杀
  非 `/Applications` 的实例、`launch_dev_instance()` 重启必带 `--data-dir`、
  `pids_with_data_dir()` 认回自己起的实例。`guard_single_dev_instance()` 不再把正式版算作
  多实例（只拒绝桥开在正式版上、或多个开发实例）。**不许**写按应用名字发的 AppleScript、
  `pkill -x Desire`、取「第一个 Desire 进程」——会落到正式版上；
  `tests/check-instance-targeting.py` 在 `tests/run.sh` 里拦。
- **无头档结论（v0.8.93 件 4，2026-12-05）：不做**。要跑的判据（新窗成为 key、屏上像素、
  AX 按下、菜单）全部依赖 WindowServer 与窗口层——"无头"只能靠私有 CGSSetBackgroundEventMask
  类似的接口或虚拟显示，代价与稳定性不成立；现有替代已经够用：实例默认后台启动、
  `with_foreground()` 按需借用（`tests/e2e_guard.py`），SI 层探针用 `CGWindowList` +
  `/panel/snapshot`（离屏渲染，不需要屏幕录制）。**落地**：运行器边界、focus-loan、
  execution-e2e 的 MUSCLE12（归档恢复到新窗：借到前台跑完再归还）都用
  `with_foreground()`；**入口不再要求激活**（v0.8.94 件 8）：`FOREGROUND_MUSCLES = {12}`
  是唯一的按块清单，其余块在后台实例上跑（2026-12-05 锁屏实测 186/191——4 个提醒/日历
  块卡在无人点的 TCC 授权窗、MUSCLE12 借不到前台，都不是产品失败）。**仍有两类环境
  约束**：EventKit 的授权窗要人点（每个新构建身份第一次）、真正的前台激活要解锁；
  别要求用户防锁屏，锁屏下的失败等用户回来复测。
- **测试实例一退出，前台会自动切回安装版**（2026-12-05 实测，Release 口径的 perf-probe）：
  测试实例经桥退出后系统把安装版设为前台，**1.8 秒后安装版经"退出"菜单动作退出了**
  （安装版日志 `perform action for menu item → terminate:`——是用户输入，不是脚本发的，
  应用里也没有按 bundle id 结束别的实例的代码）：用户多半在按 ⌘Q 关抢焦点的测试窗口，
  落到了刚回到前台的安装版上；当时它有 1 个活动下载。这不是脚本能挡的——**跑会占
  前台的套件前先看安装版是否在跑**（`pgrep -x Desire` 后按 bundle 路径区分），在跑就
  先说明一声；能不占前台的检查就别占（件 9 起桥输出与快照类验证在后台实例上就能做）。
- **CI runner 上应用无法激活**（0.7.0 发版实测：`isActive` 恒 false，
  osascript activate 无效）——**浏览器端点（/navigate /new-tab /execute 等）
  在 CI 上全部挂起**（未激活进程里 WKWebView 创建阻塞）。浏览器依赖的
  eval 用例必须 `EVAL_E*=1` 门控本地跑（E10-E13/E15 惯例）；CI 只跑
  agent/桥纯接口用例。另注：`/state` 的 `"selected": 0` 在零标签页时
  也存在——启动探活别拿它当"有标签页"的证据。
- **网络抖动会造成假阳性**（example.com 白屏、baidu 间歇失败均发生过）。
  任何"加载失败"结论必须复测两次以上才能定性。
- **中键/鼠标事件的合成测试**（2026-09 摸索；**2026-10-06 更新：postToPid 鼠标
  注入已失效**）：webview 内事件用 `/execute` 注入 `new MouseEvent("auxclick",{button:1})` 即可；
  标签栏等 SwiftUI 层事件**曾**用 CGEvent.postToPid——**当前 OS（darwin 27）上
  postToPid 的鼠标事件不再被主窗消费**（warp 后三种坐标/源变体全试过，新标签
  按钮零反应；9 月的success案例都在 OS 升级前），键盘注入未复测别依赖。替代：
  **AXUIElement 直按**（`tools/axpress.swift <pid> <按钮名>`，走无障碍树
  AXPress，不需要坐标、不碰光标、授权用终端已有的辅助功能权限即可）。
  `axpress` 按**子串**找、取深度优先的第一个，标题 / 描述 / 值 / help 里出现都算——
  确认框这类与页面上别的按钮共用一个词时会按错（2026-12-13：「禁用」撞上了筛选片
  help 里的"只看已禁用的工具"，按下的是筛选片，看起来像"确认没生效"）。按标识找用
  `tools/axfield.swift <pid> press <id>`；确认框的按钮没有标识，用
  `axfield <pid> tap <标题>`（标题**完全相等**）；整棵树的 help 用 `axdump` 读。
  **`/editor/synthetic` 的真实 NSEvent 鼠标点击到不了 SwiftUI 宿主里的网页视图**（2026-12-14
  实测：`POST /editor/synthetic` 坐标对、窗口对，页面收不到任何 mousedown；同样的事件投给
  独立小程序里的 WKWebView 就正常——宿主层级里的命中测试没走通，原因未查）。要"带手势"的点击
  用 `POST /execute` 注入 `document.querySelector(…).click()`：**`/execute` 的脚本运行在用户
  手势里**（`navigator.userActivation.isActive` 为真），点击处理器里的 `window.open` 等手势
  接口照常可用——弹窗拦截的 E2E（`popup-block-e2e.py`）就是这么验的。
- **后台标签的网页视图不挂委托**：`/state` 里没被选中的标签，导航 / 开窗 delegate 已被摘掉
  （`stopObserving`），对它 `/navigate` 既不经过决策树、也不计弹窗数、`window.open` 恒为 null。
  按标签验行为的检查每一步先 `POST /switch-tab` 切回自己那个；页面合成的点击开出的新标签会抢
  走选中，别假设选中不动。`/state` 的标签行**没有 id 字段**，用带记号（`?run=…`）的地址找回
  自己那一个。
  要看一棵窗口的完整无障碍树（VoiceOver 读什么就查什么）用
  `tools/axdump.swift <pid> <窗口标题子串|#index> [maxDepth]`——2026-11-28 用它
  抓到设置页开关全部无名、工具栏排序中英混杂、周视图 help 重复两遍；
  胶囊实际矩形可从 `log stream --predicate
  'subsystem == "me.siwi.Desire" AND category == "tabs"' --level info`
  的 middle-click 日志里读到。`/downloads/pause|resume` 端点可直接
  驱动下载暂停/恢复复现竞态。SwiftUI 面板（下载 popover 等）用
  `POST /panel {"name":"downloads","show":true}` 打开后
  `GET /panel/snapshot?name=downloads` 在进程内渲染成 PNG——
  不需要屏幕录制权限，锁定屏幕/捕获遮罩下也能用（screencapture -l
  在这些情况下只会报 could not create image）。

- **读应用/WebKit 日志要用 `/usr/bin/log`**：zsh 有同名 builtin，直接敲
  `log` 会报 "too many arguments"（曾据此误判"统一日志不可用"）。
  `/usr/bin/log show --last 2m --info --debug --predicate 'process == "Desire"' --style compact`
  能看到 WebKit 的 `com.apple.WebKit:Fullscreen`/`ImageAnalysis`、VisionKit
  的 DD element/VKC 等机制日志——全屏与浮层问题的第一现场。配合
  `GET /diag/geometry?index=N`（webview frame/bounds/父视图链/子视图树 +
  每个窗口的 frame/contentLayout/styleMask/全屏状态/所在屏幕）定位几何归属。

- **后台实例的浏览器端点分两种状态**（2026-12-05 修订；11-19 的"未激活即不可跑"在
  当前构建不复现）：
  ① **实例不在前台，但显示器亮着、会话没锁**：`/state.isActive=false`，而导航 /
  executeJS / 新标签 / 整页 PDF / `/screenshot` / 面板快照 / 合成输入**都能跑**（12-05
  实测两次）；真正的依赖只有"新窗口要成为 key 窗口"（MUSCLE12A 的判据）和"页面被
  遮挡后 rAF 停摆"。
  ② **显示器休眠 / 会话锁定**（用户离开约 15 分钟后）：需要前台的用例跑不了，桥 /
  模型流 / 后台任务 / 存储照常。**但别急着把失败归给它**：12-05 E11 / E67 的超时
  恰好与锁屏重合，我据此写了归因，解锁后复测照样超时——真因是审批卡（见下面
  「本地专属用例自己设访问档」那条）。判据：`ioreg -c IOHIDSystem` 的 HIDIdleTime、`CGSessionCopyCurrentDictionary`
  的 `CGSSessionScreenIsLocked`。这种状态下的失败**不是产品失败**，等用户回来复测，
  不要要求用户防锁屏。
  探针仍是桥 `/state` 的 `isActive`（System Events frontmost 查询在该场景会报"无效的
  索引"、NSWorkspace.frontmostApplication 显示的是用户的前台应用）。跑浏览器类 E2E 走
  `bash tests/run-targeted.sh …`（默认拉到前台）或 `tools/launch-hermetic.sh --activate`；
  套件已内置 fail-fast（execution-e2e 硬退、agent-eval 警告 + 浏览器用例入口硬检）。
  能不占前台的检查就在后台实例上做（跑前先看安装版是否在跑，见上面"测试实例一退出"）。

- **前台按需借用、用完归还（v0.8.92 件 7）**：桥 `POST /app/focus {"action":"borrow"|"release"}`、
  `/state.focus`（held / from / loans / lastLoanMs）；套件侧 `tests/e2e_guard.py` 的
  `with_foreground()` / `borrow_foreground()` / `release_foreground()`。规矩：
  ① 实例默认后台启动，只有真需要前台的步骤才借（新窗口成为 key、屏上像素）；
  ② **没借就不还**——`release` 没有对应的 borrow 时什么都不做，别把用户从自己正在用的
  应用上拽走；
  ③ "还给谁"有三处来源，缺一个都会把前台留在测试实例上：借用时读当前前台应用（桥启动时
  用户的应用往往已经在最前，之后没有"别的应用被激活"的通知——只靠观察者，首跑就是空的）、
  启动时立刻采样 + 每 2 秒采样（启动器 `--activate` 把实例拉到前台不经过借用）、别的应用
  被激活的通知（应用自己二十多处 `NSApp.activate`）；都只在 `--automation` 下装；
  ④ 桥的 `/app/quit` 退出前先归还（套件被硬杀、atexit 不跑时的兜底）；
  ⑤ 套件侧 `release_foreground()` 等到实例真的离开前台才返回（目标应用的激活是异步的，
  紧接着读 `/state.isActive` 还是 true）。
  每次借用的时长与归还对象落统一日志（`category == "focus"`）。查当前前台用
  `lsappinfo front` + `lsappinfo info -only bundleid`（不需要辅助功能权限；System Events
  在锁屏 / 无前台时会报"无效的索引"）。定向检查 `bash tests/run-targeted.sh focus-loan`
  （17 项，会借用前台两次、各一两秒）。`run-targeted.py` 默认 `--activate` 启动后会向桥记
  一笔借用，收尾时归还。未做：各套件内部按步骤改用 `with_foreground()`（现在只有运行器
  边界与 focus-loan 在用）；无头档。
- **v0.8.60 探针评估（tests/agent-eval.py E22-E25）**：E22 自动压缩 / E25 Doctor
  走桥可直接跑（`--only E22,E25`）；E23 转存检索需浏览器（`EVAL_E23=1`）；E24
  看门狗前置 = **先 quit 再 `defaults write me.siwi.Desire.debug agentStreamStallSeconds
  -int 30` 再启动**——顺序反了会被退出时的偏好缓存 flush 覆盖（CLI 写入运行中
  进程也不可见），测完 `defaults delete`。fixture 的 SPILLMARKER 放页面**中部**
  （转存 stub 只带头 4000+尾 1000，放头尾会被预览覆盖、探测前提失效）。

- **测试用假端点：登记 + 按模式全清，并且一定要放掉端口**（2026-09-23 真踩）：
  我用来验证脱敏的 `/tmp/fake_leak.py` 监听在 **127.0.0.1:8889 —— 那正是用户 `amd` 档案的
  端点**；收尾时我只按文件名清了 `fake_openai.py`（`pgrep -f fake_openai.py`），这个假端点
  活了下来，几小时后用户发任何消息都得到同一句回复（假端点对任何输入都固定回一个
  `readFile leak.txt`），看起来就是"聊天坏了"。规矩：
  ① 收尾用 **`pgrep -fl "fake_"` 这种模式扫**，别只按你记得的那个文件名；模式里要带
  **`.eval-fixture`**——agent-eval 的夹具叫 `eval-fixture.py` / `fixture.py`，按 `fake_`
  扫不到（2026-12-05 又踩：两个遗留假端点，其中一个活了一天多；起因是测试脚本被
  超时硬杀、它的 atexit 清理没跑）。`tests/run-targeted.py` 现在超时先 SIGTERM、收尾按
  模式清一遍，手跑套件时仍要自己扫；
  ② **占的端口要确认释放**（`lsof -nP -iTCP:<port>`），尤其别占用**用户真实服务**的端口——
  假端点优先另开端口（我用 8880 的 fixture 就没这个问题）+ 用**临时档案**指向它；
  ③ 配套的假凭据文件（如 `~/Documents/DesireAgent/leak.txt`）放在 agent 工作目录里，
  别留在项目根目录（会被顺手提交）。
  诊断这类"行为不对"的入口：`AI request — endpoint: …` 这行 info 日志（见 CHANGELOG）。
  **④ 手动验证切过的"活动档案"必须切回原档并删测试档**（v0.8.63 真踩）：把 active
  指到假档案验证完没切回，用户下次打开发现聊天模型变成 fake（`/ai/profiles` 里还留着
  两个 bi-fake 档）。收尾固定动作：`POST /ai/profiles/activate` 切回原档（可从最近真实
  会话消息上的 `model` 反查是哪一档）→ `POST /ai/profiles/delete` 删测试档 →
  `POST /ai/calibration/prune {"models":[…]}` 清假模型名的校准条目（否则诊断页出现
  fake-1/muscle-fake 行）→ `/diag/health` 的 activeModel/calibrations 两处都核一遍。
  **⑤ 旁路类验证（双语翻译/标题/记忆整理…）触发前必须先把 active 切到假档案**
  （v0.8.64 批 2 真踩）：`/ai/bypass-profile` 为 null 时旁路跟随 active 档案——
  忘了切就触发翻译，8 段文本直打用户真实网关烧配额。顺序 = 建临时假档案 →
  activate → 再触发 → 结束按 ④ 清理。

- **清理测试数据别按"含测试字样"搜出来就删**（2026-09-23 我删掉了用户一个会话）：
  `POST /conversations/delete` 的 ids 来自 `conversations/search?q=<测试词>`，但命中的那条
  会话**可能原本就是用户的**——测试消息只是被追加进去的（它同时含有用户自己的提问与工具轨迹）。
  规矩：只删**这次自己全新创建**的会话（内容自己清楚）；拿不准就留着，并在汇报里说明留了什么。
  另外 `POST /conversations/delete` 的响应里 `liveConversationDeleted: true` 表示那是**面板里
  正在显示**的会话——它的消息还在内存里、下一回合落盘会写回文件，光删文件不解决问题。
  **2026-11-21 第二次重犯（误删归档）+ 硬规矩升级**：体检清理脚本按"内容含 FAILOVER-TEST/
  QUEUE-LONG"glob 全量 conversation-*.json 删除——把用户一个 600KB 会话**归档**（*.archive.json，
  含同样测试词）一起删了，且 *.archive.json 会绕过"dict 有 messages"的保护检查（归档是另一种
  结构）。**硬规矩：清理代码只允许按"脚本自己当场记录的会话 id 列表"删除（建会话时记下 id，
  收尾按 id 删）；按内容搜索匹配后必须逐条打印标题+首条用户消息+时间，人工确认后才能删——
  且这条人工确认不可省略，脚本作者本人确认也不算。**归档/*.archive.json 一律不进清理范围。**

- **评估用例三查（v0.8.56 实测）**：① **插入新用例时函数名要当场核对**——E19 曾把
  函数错写成 `case_image_tool_contract`（与 E16 同名，第二个 def 静默遮蔽第一个，
  `case_look_image` 从未存在），语法检查全过、CASES 引用也不报错，**只有 live 跑的
  NameError 才暴露**；② **假端点的分支判定按线格式写**——图片工具结果在线上是
  content 数组（text + image_url part），按"裸字符串 data:image/"找永远匹配不到
  （E20 的 has_image 教训）；③ **评估期间要关会话预算**——历史 execution-e2e 的
  MUSCLE17 把 `agentTokenBudget=500` 留在共享偏好域，新实例继承后每个评估对话
  第一回合（system+292 工具 ≈ 12.8k tokens）就被预算停机，预算提示占据回复位
  （E2 的"模型没复述错误"教训）——agent-eval 的 install_profile 现已关断、
  restore_profile 按原值恢复。④ **假端点源码是 agent-eval.py 里的
  `FIXTURE_SOURCE` 字符串、自带独立 import 区**（v0.8.63 E27 实踩）：在字符串里
  新加分支用了外层脚本的 import（如 `re`）会 NameError → 500 空响应，表面症状是
  "所有批次翻译失败"、日志里连分支命中行都没有——**在字符串的 import 区里补**；
  同理桥 `/execute` 的 result 是**数字类型**不是字符串（判据别只认 `str.isdigit`）。

- **视觉点击链的坐标纪律（v0.8.56）**：`screenshot` 在视口长边 >1024 CSS px 时
  等比缩小——**缩放系数烧在截图底部 caption 条里**（`viewport W×H | image w×h |
  scale S`），模型读图自行换算；改动截图管线时 caption 不能丢（丢了宽窗口的
  clickAt 会漂 ~1.4x，E20 会挂）。`clickAt`/`drag` 落点前闪准星环（非激活透明
  浮层 `ClickCrosshair`，非激活面板不会抢焦点），拍准星用 `screencapture -o -x -l
  <winid>`（0.6s 内拍，`/panel/snapshot` 拍不到它——它不是 SwiftUI 面板）。
  canvas/自绘 UI 点击后 DOM 指纹不变，后验走**像素对比兜底**（`PixelDiff`
  160px 灰度缩略图，>2% 差异即判 changed）；像素差 = nil 时退回 DOM 指纹。

- **经无障碍树驱动界面（v0.9.21 ⑦-1，`tests/ui-tails-e2e.py` + `tools/axfield.swift`）**：
  只走 AX——不占前台、不动鼠标键盘、不弹真实菜单，用户在用机器时也能跑。2026-12-13 的实测口径：
  ① **闭合的 SwiftUI 菜单不在无障碍树里**：`Menu` 按钮的 `AXChildren` 为空、只有 `AXPress`
  （打开真菜单会在屏幕上弹东西、还可能吞用户一次点击）；`.contextMenu` 完全不暴露；
  `.accessibilityAction(named:)` 既列不出来也触发不了，而且**对任意动作名都回"成功"却什么都没做**
  ——别拿返回码当证据。做法 = `accessibilityChildren { 同一组 Button }`，菜单项成为不打开菜单
  即可按下的子元素（每项给 `accessibilityIdentifier`）。
  ② **输入框赋值**走"聚焦 → 全选 → 插入"（`AXSelectedText`），界面状态会跟着变。**全选范围必须
  精确**（给个超大范围让控件钳：NSTextField 拒绝、NSTextView 报成功却没改）。写之前先问
  `AXUIElementIsAttributeSettable`：**安全输入框**的选区 / 选中文本不可设置，写入照样回"成功"但被
  静默忽略，直接写 `AXValue` 也进不到 SwiftUI 状态。要密码的界面用 DEBUG 桥预设草稿
  （`POST /diag/pdf-lock`，密码不进日志与回执）。
  ③ **按键事件不适用**：`AXUIElementPostKeyboardEvent` 在 Swift 里不可用；CGEvent 要键窗口，后台
  实例 `hasKeyWindow=false`。所以快捷键（⌘F / ⌘G / Esc）没有自动检查，只能在规划稿里如实写"未覆盖"。
  ④ **撤销栈是窗口共享的**：经 AX 插进输入框的文字，撤销记录要到编辑会话结束才落栈，会排在正文
  替换的上面——替换前先把焦点移回正文（`axfield focus`），再 `POST /diag/undo`。
  ⑤ **按标识找，别按名字**：`accessibilityChildren` 让"Delete Slide…"这类名字在树里出现多次，
  按名字会按错；对话框的确认 / 取消按钮各给标识。会把自己所在元素关掉的按钮（确认框、面板）
  按下后 AX 回 `-25205`，动作其实已发生——以数据层断言为准。
  ⑥ **语言**：`run-targeted.sh` 起的实例跟系统语言走；期望文案从 `Localizable.xcstrings` 按实例
  语言取（拿一个已知元素对账判断语言），别写死英文。读 AX 值只去掉工具 `print` 加的那一个换行，
  正文自带的结尾换行是内容。
  ⑦ **`@State` 持有的模型不会被观察**：`PDFViewerView` 的 `model` 是 `@State`，只改
  `model.statusNote` 界面不重绘，提示要等别的状态变化才冒出来（加密 / 锁定 PDF 上的拒绝原因
  一直是这样"没反应"）。要即时响应的浮层抽成 `@ObservedObject` 的子视图。
  ⑧ **环境不具备就自检跳过，退出码 3**：`axfield ping` 读不到窗口列表（多半是调用方没有辅助
  功能权限）或屏幕锁着，E2E 打印 SKIP 并 exit 3——`run-targeted.sh` 把 3 显示成「－」，既不算失败
  也不算通过。另存面板由 DEBUG 桥 `/diag/save-panel` 预设目标路径，不弹面板。
  ⑨ **锁屏时窗口的无障碍子树不物化**：`AXWindows` 只回一个角色是 AXApplication 的空元素，读不到
  任何界面元素，表现为一整串"找不到"。这不是产品失败（2026-12-13 一次四区域连跑在第四项折了
  22 条，根因是屏幕在前面三项跑的时候自动锁了）。判据 = 桥 `/state` 的
  `focus.from == "com.apple.loginwindow"`；开跑前查一次、每段之间再查，锁了就 exit 3。
  ⑩ **后台实例会偶发地自己跑到前台，"没抢前台"要靠守卫而不是靠运气**：2026-12-13 实测，
  经无障碍按下按钮、弹出对话框 / 查找条时，AppKit 会**偶发**地从实例进程自己发激活请求
  （WindowServer 日志 `[SkyLight.processes:Focus] … [SetFrontProcessWithInfo] Making … the front
  process`，连接号是实例自己的；应用代码没有一处调 activate，`LaunchWindowHealer` 也没触发），
  同一步骤两次运行一次发生一次不发生，没法在检查里绕开。处置 = 应用侧守卫
  （`FocusLoan.startGuardingForeground`）：后台启动的实例（启动器不带 `--activate` → 没有
  `--foreground-allowed`）只要没借用却成了活动应用，立刻还给桥记的上一个应用，
  `/state.focus` 报 `strayActivations / strayUnreturned / maxStrayMs`；`focus-loan-e2e` 用
  LaunchServices 路径（`open -a`，模拟一次不经借用的激活）验证。真实暴露（WindowServer 日志
  "设为前台"→"回到用户应用"）实测 **51 / 134ms** 两次，`ui-tails` 一趟出现一到三次；检查里
  150ms 采样的监视线程多半抓不到，以应用侧计数为准。**残余**：这百来毫秒里用户若恰好按键，
  会落进实例刚弹出的对话框——概率很低；要再压只能让守卫不等主线程通知（先确认
  `NSRunningApplication` 跨线程读取的口径），记在 v0.9.21 规划稿候补池。别用 DEBUG 桥调
  `NSApp.activate` 来模拟——用户正在输入时系统会忽略它。连带改动：`e2e_guard.activate_dev_instance()` 改走
  借用——此前 `release-smoke` / `imagepro-e2e` / `capture-e2e` / agent-eval 的若干用例靠它直接
  `open -a`，**从不归还**。检查里的断言写成"没有**占住**前台"（连续超过 1 秒才算），别写成
  "从没被激活过"。
  取证口径：(a) 真激活的标记 = `TUINSCursorUIController activate:` + 输入法组件被加载进实例，
  以及 `/state` 的 `isActive`；`scheduleUpdateCursorLocation` 与 WindowServer 的
  `viewbridge-key-window` 焦点链在实例**始终后台**时也照常出现，**不是**证据（据它们误判过
  一次）。(b) 是谁发起的看 WindowServer 那行 `SetFrontProcessWithInfo` 前面的连接号：等于实例
  自己的 `mainConnectionID` 就是实例进程发的（程序性），不是用户点击。(c) 对齐两次运行的时间线：
  tccd 的 `TCCAccessRequest`（`sender_pid` = 实例）一行对应一次无障碍请求，据此定位到哪一步。
  (d) 另起线程每 100–150ms 读 `/state.isActive`，对齐带时间戳的逐步输出。(e) 桥的
  `/app/focus release` 只归还**借来的**前台，没借时要自己激活桥记的上一个应用。
  ⑪ **目录闸门的盲区**：`String(localized: "key")` 的键不在目录里时闸门不报（2026-12-13：中文
  界面下 PPTX 头部露出两个英文按钮）。查法 = 扫源码里的 `String(localized:)`，插值键换成骨架
  （`\(n)` → `%lld` / `%@`）再对目录；全应用不含插值的缺失键 244 个 / 46 个文件（多在 What's New、
  表单填充、视频多轨——那里自带三语或是内部文案），记在 v0.9.21 规划稿候补池；界面改动落地时
  顺手扫本项动过的文件。
  ⑫ **AX 验的是结构，布局要看图**：后台实例的窗口 `screencapture -o -x -l <winid>` 拍得到，不用
  激活。这次靠看图才发现缺翻译的键、查找栏替换框没有边框（占位文字被读成标签）、头部一排按钮在
  900pt 默认窗口宽度下被截断——无障碍树里这些全是"正常"。
