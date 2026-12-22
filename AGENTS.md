# Desire — macOS Browser (SwiftUI)

> **文档地图（2026-12-13 瘦身）**：本文只放**每次动手前都要知道的东西**——红线、规则、索引。
> 细则与历史按需再读，别往这里堆：
> - `docs/VERSION-PLANNING.md` = **版本规划/验收/发版/文档维护的唯一规范**；
>   `docs/ROADMAP.md` = 主题框架摘要与版本索引；`docs/README.md` = 全部文档索引。
> - **测试与自动化的踩坑经过** → `docs/AGENT-TESTING.md`（规则在本文「测试与自动化」）。
> - **架构决策全文** → `docs/ARCHITECTURE-DECISIONS.md`（标题索引在本文末尾）。
> - **模块专章** → `docs/MODULE-BACKEND.md`、`MODULE-RUST-EXT.md`、`MODULE-VIDEOPRO.md`、
>   `MODULE-IMAGEPRO.md`。
> - **各版本的实施沉淀与回归入口** → `docs/AGENT-HISTORY.md`（按版本追加）。
> - 架构/接口：`docs/ARCHITECTURE.md`、`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`；
>   DPP：`docs/DPP-*.md`；按版规划：`docs/ROADMAP-<version>-PLAN.md`。
>
> **读的顺序**：Project structure → Key conventions → 代码组织规范 → Agent 协作规范 →
> 已知半成品 → 发布流程；动手前再按文末「细则索引」去读对应细则。
>
> **维护本文**：保持精炼。通用规则写进对应小节；某一次的现场经过、模块细节、按版本的沉淀
> 写到上面的细则文件。版本结论先追加到 `docs/AGENT-HISTORY.md` 的「vX.Y.Z 增补」，其中属于
> 通用规则的再补进本文；不改写历史结论。

## Project structure

- **仓库布局（2026-10-04 重组）**：`apps/macos/` = 主浏览器 Xcode 工程（`Desire.xcodeproj` + `Desire/` 源码，二者相对布局不变）；`apps/ios/` = DesireRemote；`crates/` = rust 后端；`website/ docs/ scripts/ tests/ tools/` 留仓库根。下文所有 `Desire/…` 路径按项目内相对路径理解（省略 `apps/macos/` 前缀）。
- **macOS app** (`SDKROOT = macosx`) — not iOS. Target: macOS 26.5.
- Entrypoint: `apps/macos/Desire/App/DesireApp.swift:11` (`@main struct DesireApp`)
- 本机 Xcode **27.2**；CI/Release 固定 **Xcode 27.1**（`xcode-27` 镜像，同编译器）。`SWIFT_VERSION = 5.0` 语言模式；file-system-synchronized group（`apps/macos/Desire/` 下所有 `.swift` 自动纳入）。
- No package dependencies, no SPM, no test targets.

## Build & run

Open `apps/macos/Desire.xcodeproj` in Xcode and build (⌘B) or run (⌘R).
CLI build: `xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire build`

**Always build before reporting completion.** Unverified claims are unacceptable.

## Key conventions

- `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` — prefer `@MainActor` on observable types.
- Strict concurrency checking is on (`SWIFT_APPROACHABLE_CONCURRENCY = YES`).
- `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES` — each file must `import` every framework it uses directly (e.g. `import WebKit` for `WKWebView`, `import Combine` for `ObservableObject`). Cross-module re-exports are not visible.
- **App Sandbox is OFF** (`ENABLE_APP_SANDBOX = NO`, entitlements file is empty) — **deliberate**: the built-in AI Agent executes arbitrary shell commands / system operations, which a sandboxed app cannot. Do NOT "fix" this by re-enabling the sandbox. Consequence, not bug: the app process has full user-file access, so any file-scoping (e.g. downloads) is enforced in app logic, not by the platform.
- Hardened Runtime is enabled.
- `COMBINE_HIDPI_IMAGES = YES` — use `@2x` asset variants for Retina.
- Bundle ID: `me.siwi.Desire`（**Debug 构建是 `me.siwi.Desire.debug`**，2026-12-05 起：开发构建的偏好、窗口位置、分栏记忆落在自己的域里，与安装版彻底分开。此前靠守卫逐类去堵系统框架直写 `UserDefaults.standard` 的旁路，堵不完——窗口位置之后又漏了设置页分栏），team: `F8JZTX6J52`。
- **本机 Xcode 比 CI 新时，"本地全量构建绿"不等于"CI 绿"**（2026-10-06 v0.6.7 发版）：
  本机已升 Xcode 27（Swift 6.4），CI runner 还是 Xcode 26——OnboardingFlowView 的
  `@ObservedObject private var memory` 把 memberwise init 降成 private，Xcode 27 已
  放宽跨文件构造、26 仍拒绝。结果：本地 clean Release 构建全过、CI 两架构连红 5 次
  才在发版闸门暴露。规矩：**带新语法/访问级敏感的提交，推送后扫一眼
  `gh run list --limit 1`，别等发版**；struct 带 private 存储属性又要跨文件构造的，
  显式写 internal init。

## Browser-specific context

Building a web browser on macOS. Consider:
- `WKWebView` for page rendering
- No App Sandbox — network and file access need no entitlements; security boundaries are Hardened Runtime + app-level logic
- String catalogs (`LOCALIZATION_PREFERS_STRING_CATALOGS = YES`) for localization

---

---

## 代码组织规范

### 目录结构（Feature 模块化）

```
Desire/
├── App/            # 入口 + 窗口管理（DesireApp / Desire.entitlements / WindowChromeGuard）
├── Features/       # 每个功能一个目录：Browsing / ImagePro / Bookmarks / History / Downloads /
│                   # ContentBlocking / UserScripts / Settings / AddressBar / AI …
├── Views/          # 跨功能共享 UI：ContentView.swift = 组合根；Components/ = 通用基础组件
└── Assets.xcassets
```

### 三层分离（每个 Feature 目录内严格执行）

| 层 | 文件命名 | 职责 | import 规则 |
|---|---|---|---|
| **Model** | `Xxx.swift` | 纯数据结构（struct/enum），Codable/Identifiable，无任何逻辑 | 只 `import Foundation` |
| **Store** | `XxxStore.swift` | `@MainActor class: ObservableObject`，持有 `@Published` 状态，持久化（UserDefaults/JSON），业务逻辑 | Combine + Foundation（+ 按需 WebKit 等） |
| **View** | `XxxView.swift` / `XxxPanel.swift` | `struct: View`，纯渲染，通过 Store 方法驱动数据，零业务逻辑 | SwiftUI（+ 按需 AppKit 等） |

例外：

- **Domain Object**：需要 KVO 的"活动实体"可以是 `class: ObservableObject`，放 Store 层但命名不含
  `Store`（例：`Tab`）。认定标准 = 运行时实体（运行中的页面/标签/请求），被 SwiftUI 观察、生命周期
  由 Store 管理；Model 层仍保留对应的纯 struct（用于持久化/编码）。
- **NSViewRepresentable**：`WebView.swift` 可在同一文件放 NSView 子类 + State holder + View +
  Coordinator。
- **Store 依赖 Store**：Store 可以用 `let` 强持有别的 Store 做协调（例：
  `AddressSuggestionsModel.build()` 接收 `BookmarkStore`、`HistoryStore`）。
- **禁止**在 Store 文件里定义纯 Model（Codable struct）；**禁止**在 View 文件里写业务逻辑
  （持久化、数据处理放 Store）。

### UI 组件分类

| 类型 | 定义 | 命名后缀 | 位置 |
|---|---|---|---|
| **Primitive** | 单一用途的基础 UI 元素，无状态或纯本地状态 | `XxxButton` / `XxxField` / `XxxRow` / `XxxIndicator` | `Views/Components/` |
| **Composite** | 由多个 Primitive 组合、有特定功能、可跨标签页复用 | `XxxBar` / `XxxGroup` / `XxxSection` | 所属 `Feature/` 内 |
| **Panel** | 独立弹出的面板/Sheet，通常展示一个 Store 的数据 | `XxxPanel` | 所属 `Feature/` 内 |
| **Page** | 占据整个内容区域的页面 | `XxxPage` | 所属 `Feature/` 内 |

- 被 2 个以上 Feature 使用 → 提到 `Views/Components/`，去掉所有业务依赖；只被一个 Feature 使用但
  >50 行 → 独立文件放该 Feature 目录内；<50 行 → 使用它的 View 文件底部的 `private struct`。
- `ContentView` 是组合根，只负责拼装 Composite，不放任何 UI 渲染逻辑。

### 组件设计原则

1. **Props in, Callbacks out**：组件通过构造参数接收数据、通过闭包回调事件，不直接持有 Store
   （Panel 例外，可以 `@ObservedObject Store`）。
2. 构造参数（不含 `@Binding`）超过 8 个 → 回调聚合为 `struct Actions`（或 enum + 闭包分发）。
3. **无副作用**：Primitive 和 Composite 不做持久化、不发网络请求。
4. 推荐 `#Preview`（依赖多个 Store 的上层组件可跳过）。
5. **Style 一致**：胶囊统一 `Capsule()`，圆角统一 `RoundedRectangle(cornerRadius: 6)`，不要各写各的。

### 文件颗粒度与命名

- 一个文件 = 一个类型。例外：同一 View 的 `private struct` 子视图；NSViewRepresentable 封装
  （见上）；Domain Object 可与管理它的 Store 同文件。
- Model `Xxx.swift`；Store `XxxStore.swift`；View `XxxView.swift` / `XxxPanel.swift`；Composite
  `XxxBar` / `XxxGroup` / `XxxSection`；Page `XxxPage`；Primitive `XxxButton` / `XxxRow` 等。
  设置页的 Store 保留历史名 `Settings`。
- 加新 Feature：建目录 → 按 Model → Store → View 三层建文件 → 复用 UI 提到 `Views/Components/`
  → 在 `ContentView` 组合 → 构建验证。

---

# Agent 协作规范（AI 助手沉淀 · 必读）

## 测试与自动化：只用 CLI 桥，全自动

> 规则版。每条背后的现场、判据与取证手法在 `docs/AGENT-TESTING.md`——规则没写清为什么、
> 或要复现某个环境问题时再读对应条目。

**测什么、测多少（用户 2026-12-13 定）**

- **只测改过的**：每个修复/功能配一个定向检查，落地时跑一次、数字记进规划稿即算数——
  `bash tests/run-targeted.sh <area…>`（`--list` 看全部；登记表 `tests/targeted.json`）、
  `tests/execution-e2e.py --muscle 3,4`、`python3 tests/agent-eval.py --only E..`。全量套件不每版
  重跑；已经绿过的检查不为"确认"再跑。
- **必须全自动**：不许有任何步骤需要用户点「允许」或守在窗口前。不请用户点系统授权窗，不跑
  需要前台的检查（MUSCLE12 这类是手动项；perf-probe 自 v0.9.21 起默认后台启动、可无人值守），
  不要附"别锁屏/别动键鼠"的前提。封闭实例不弹授权窗；环境不具备的检查自动跳过
  （`env_guard` / `EnvSkip`；Python E2E 约定退出码 3 = 跳过，`run-targeted.sh` 显示「－」，不算
  失败也不算通过——锁屏、没有辅助功能权限都走它）。
- **偶发问题不能用"能复现一次"当验证**：先从所有权/生命周期/回调顺序读代码和日志找根因，再用
  针对那个生命周期的定向检查验证。失败也别先归给环境——条件好时复测两次再定性。
- 发版闸门、回执与 `--resume` 见「发布流程」。

**红线（碰了就是事故）**

- **不许触碰 `/Applications/Desire.app`**：不 `pkill -x Desire`、不按应用名发 AppleScript、不取
  "第一个 Desire 进程"。只按 DerivedData 路径结束开发实例；寻址一律走 `tests/e2e_guard.py`
  （`tests/check-instance-targeting.py` 在 `tests/run.sh` 里拦）。用户日常开着正式版，它与 Debug
  构建同名、bundle id 不同（`me.siwi.Desire` / `me.siwi.Desire.debug`）。
- **启动测试实例一律用 `tools/launch-hermetic.sh [dataDir|--fresh] [--lang <code>] [--activate] [--release] [--app PATH]`**，
  必带 `--data-dir`；先 SIGTERM 再兜底 -9；`curl /state` 确认桥活着再继续。不带 `--data-dir` 会把
  测试数据写进用户真实存储、并恢复安装版的会话。
- **偏好 / 钥匙串 / 窗口位置三类污染**：封闭模式下偏好是独立域 `me.siwi.Desire.automation`、
  钥匙串走 `<data-dir>/keychain/` 文件库、窗口位置自动保存被拦——`HermeticLaunchGuard` 在
  `DesireApp.init` 第一行自检，不成立即拒绝启动。别再试 `CFFIXED_USER_HOME`（对真实应用包无效）。
  全应用偏好读写只经 `AppPrefs.defaults`（巡检拦 `UserDefaults.standard`）。
- **跑任何会启动进程的改动前后**：核对 `defaults read me.siwi.Desire aiActiveProfileID` 与偏好
  文件的修改时间/指纹没变（等后台任务跑完再核一次）；封闭性看 `/state` 的 `startup` 四项——
  `dataDir` / `prefs == "isolated"` / `secrets == "file"` / `windowFrames == "blocked"`；清理隔离域
  `defaults delete me.siwi.Desire.automation`。
- **清理测试数据只按"脚本自己当场记录的 id"删**：按内容搜出来的会话可能是用户的（测试消息只是
  被追加进去）；归档 `*.archive.json` 一律不进清理范围；`liveConversationDeleted: true` 表示那是
  面板正在显示的会话，光删文件不解决。拿不准就留着并在汇报里说明。
- **假端点**：登记 + 收尾按模式全清（`pgrep -fl "fake_|\.eval-fixture"`），确认端口释放；别占
  用户真实服务的端口（8889 是用户的）。手动验证切过的"活动档案"必须切回原档并删测试档；旁路类
  验证（翻译/标题/记忆整理）触发前先把 active 切到假档案。
- **不许重开 App Sandbox**（Agent 要执行系统命令，见 Key conventions）；**不注入**覆盖
  `Element.prototype.requestFullscreen` 的脚本（会废掉全屏）；**不打开** VisionKit 的
  `systemTextExtractionEnabled`（浮层断言会杀进程）。

**怎么跑**

- **查编译警告只有一种正确姿势**：`xcodebuild … clean build 2>&1 | grep -E "warning:"`——路径在
  `warning:` **之前**（`warning:.*\.swift` 一条都匹配不到）；增量构建只重编改动的文件，下"零警告"
  的结论必须 clean build。`appintentsmetadataprocessor` 那行不是代码警告。**没构建过不许说完成。**
  **2026-12-15 起警告不再是发版/CI 硬门**（用户决定：warning 不是 error）——release.yml /
  ci.yml / release-gates 只把 `warning:` 记为非阻塞提示；本地仍应尽量清零，但不要因警告拦发版。
- 应用以 `--automation` 启动后 `127.0.0.1:8799` 提供完整 JSON 接口（端点见 `docs/BRIDGE.md` 与
  `AutomationServer.swift` 头注释）。"打开某页面"一律 `POST /navigate`；**禁止** System Events
  键盘注入 / 坐标点击，禁止把"打开页面"做成 UI 操作。
- 实例默认后台启动就能跑导航 / executeJS / 新标签 / 整页 PDF / `/screenshot` / 面板快照 / 合成
  输入；真正依赖前台的只有"新窗口成为 key 窗口"和"页面被遮挡后 rAF 停摆"。真要前台用
  `with_foreground()` 借用-归还（没借就不还；桥的 `/app/quit` 退出前先还）。手动跑要占前台的检查前，
  先看安装版是否在跑。**后台启动的实例不借用就拿不住前台**（应用侧守卫：没借却成了活动
  应用就立刻归还，`/state.focus.strayActivations` / `maxStrayMs` 记次数与最长占用；启动器
  `--activate` 才带 `--foreground-allowed`）。要把实例切到前台一律走借用（`with_foreground()`
  / `e2e_guard.activate_dev_instance()`），别自己 `open -a`。不占前台的检查断言"没有**占住**
  前台"（连续超过 1 秒才算）；取证口径见 `docs/AGENT-TESTING.md`。
- 强杀后首启可能没有主窗：探针以 **tabs≥1** 为主窗就绪判据，失败先 quit 再 open，不是再 pkill。
  桥开不了第二窗口（`newWindow` 走 `openWindow`，拿不到场景环境）——双窗用 CGEvent 注入 ⌘N，
  判窗口存在用 `CGWindowList`（`windowVisible` 在新标签页上会误报）。
- 截图：`/screenshot` 只拍 webview 内容；整窗 `screencapture -o -x -l <winid>`；SwiftUI 面板用
  `POST /panel {"name":…,"show":true}` + `GET /panel/snapshot?name=`（离屏渲染，不需要屏幕录制
  权限）。落盘输出在封闭实例里进 `<dataDir>/Automation/`。
- 点击：webview 内用 `/execute` 注入 `MouseEvent`；SwiftUI 层用 AX 直按
  `tools/axpress.swift <pid> <按钮名>`（按标识赋值 / 聚焦 / 按菜单项用 `tools/axfield.swift`），
  看无障碍树 `tools/axdump.swift`；`CGEvent.postToPid` 的鼠标注入在当前 OS 已失效。
- 日志用 `/usr/bin/log show`（zsh 有同名 builtin）；几何归属看 `GET /diag/geometry?index=N`。
- 锁屏 / 熄屏时需要前台的用例跑不了，经无障碍树驱动的界面检查同样读不到窗口（检查自己跳过）
  ——都不是产品失败；CI runner 上应用无法激活，浏览器依赖的
  eval 用例必须 `EVAL_E*=1` 门控本地跑。网络抖动会造成假阳性："加载失败"的结论必须复测两次以上。
- 评估用例（`tests/agent-eval.py`）：自设访问档（`ensure_full_access()`）、自开新标签与新会话，
  不依赖别的套件留下的档位/选中页/污点；新用例的函数名当场核对；评估期间关会话预算；假端点
  源码字符串有独立 import 区；模型可见的工具回执跟 UI 语言，断言别只认英文；`run_case` 不代批
  审批（超时会点名卡住的工具）。
- 视觉点击链：截图的缩放系数烧在底部 caption 条里，改截图管线时不能丢；canvas/自绘 UI 点击后
  验走像素对比兜底（>2% 差异即判 changed）。

## 通用编码红线（各版本沉淀里反复出现的几条）

- **新增持久化字段一律 Optional + 手写 `decodeIfPresent`**：合成 Decodable 不会用属性默认值补
  缺键，旧工程/旧文件整份解不开（v0.9.18 roto 路径、v0.9.19 `AudioFXSettings` 同款教训）。
- Swift 里 `Result<_, String>` 不合法（String 不是 Error）→ 用专用错误类型。
- 从不变异的局部变量写 `let`：`VariableNeverMutated` 这类警告**只在 Release 优化构建下才报**，
  Debug 零警告不代表 Release 零警告（v0.9.20 的 `SceneDetectCore` 就是被发版闸门的 Release 构建
  抓到的，不修会在云端零警告闸门被拦下）。
- `JSONSerialization` 编码标量（String/Number）必须带 `.fragmentsAllowed`——否则抛
  `NSInvalidArgumentException`，`try?` 接不住，整个桥请求挂死。
- **原地写文件前生成 `.bak`**；xlsx/docx/pptx 写后 `unzip -t`；安全类/转换类（涂黑、水印、加密、
  flatten、OCR…）输出必须是新文件，绝不覆盖源。
- 纯逻辑抽成 Foundation-only 文件进 `tests/run.sh`（新增文件同步加 SOURCES）；回合里 `runTurn`
  的每个 `return` 都要有人落盘。
- 新增 Agent 工具 / 桥端点：同步工具名夹具（`check-capture-actions.py --fix`）、
  `tests/targeted.json`、桥 `ep(...)` 文档（`tests/check-routes.py` 是静态闸门）；工具失败统一
  `Error: ` 前缀。
- **`tests/check-conventions.py` 巡检的六条**（非注释命中即失败）：强调色只能用 `.tint` 系样式、
  禁止 `Color.accentColor`；`ForEach(x.indices, id: \.self)` 是越界形态，用
  `Array(x.enumerated())`；`UserDefaults.standard` 一律走 `AppPrefs.defaults`；菜单栏入口用
  `NSStatusItem`（`MenuBarExtra` 会无限图更新）；退出统一走 `AppDelegate.requestTerminate()`；
  私有 KVC 键只允许 `BrowserWKWebView` 的 `_inspector` 守卫用法。
- 脚本：macOS 默认 `/bin/bash` 是 3.2（没有关联数组）；`set -euo pipefail` 下 `VAR=$(grep …)`
  无匹配会让脚本**静默退出**（提取成绩行一律 `|| true`，先看退出码再找外部原因）；`$var` 后紧跟
  全角字符要写 `${var}`；zsh 里别把变量叫 `status`。

## 已知半成品 / 未支持完整的功能

修功能前先查此清单，避免重复踩坑或误判"这是新 bug"：

- **响应式模式**：核心可用（UA 切换+重载、拖把手、触摸模拟、pixelRatio 模拟）；网络节流由端上
  Rust 本地代理实现。旧 `ResponsiveConfig.networkThrottle` / `ThrottlePreset` 已删除，勿再在
  WebKit 侧做假 UI。
- **快捷键设置页**已接线：单一共享实例 `SystemState.keyboardShortcutStore`；改键持久化、**下次
  启动生效**。勿尝试实时重绑（Commands body 会随 Store 重算，但 keyEquivalent 变化推不给已安装
  的 NSMenu 条目）。⌘1-9 切标签和 Esc 保持硬编码。
- **优雅退出挂起（BUG-K）**：已缓解——SIGTERM/SIGINT 由 `AppDelegate` 的 DispatchSource 接管并转
  `NSApp.terminate`。第二种挂起（2026-12-05）：有脏同步域时从**主队列的块里**调
  `NSApp.terminate` 必挂，所以三处统一走 `AppDelegate.requestTerminate()`
  （`SyncStore.quitFlushAttempted` 让一次退出只补推一轮）。判据：`/usr/bin/log show
  --predicate 'processID == <pid>'` 里 `NSTerminateLater` 之后有没有下文；`ShutdownDiagnostics`
  会打存活任务。复发时对照 fault 日志排查。
- **会话恢复**：首窗口 UUID 全新时采纳 index 中最近的会话。边界：强杀（-9）后 index 是上次干净
  退出的，可能还原较旧的会话；正常退出路径已实测。
- **下载**：暂停→秒恢复竞态已修（`DownloadStore.pendingResumeIDs`）；无痕下载不写共享历史
  （`DownloadItem.isPrivate`）；暂停行跨重启存活（`HistoryItem.isPaused`）；恢复无活动传输的行会
  自动从源 URL 重启。
- **中键**：关标签走 `TabMiddleClickMonitor`（闭包只捕获 `tab.id`、实时查 index——别改回捕获
  index 快照）；开链接走注入的 `middle-click.js`（`auxclick` button==1）→ `middleClickLink` →
  `onOpenLinkInNewTab`。
- **beforeunload 表单保护**：本版 WebKit 对无用户手势的卸载不派发 beforeunload，保护做在
  `decidePolicyFor` 主框架导航决策点——合成派发 `WebView.beforeUnloadProbeJS`，页面拒绝离开时弹
  sheet（`PendingBeforeUnload`；桥 `GET /beforeunload` / `POST /beforeunload/resolve`）。
  back/forward/reload 不在此保护内。
- **多窗口 Agent 联动**已实现（v0.8.52：listWindows/focusWindow/moveTabToWindow/organizeWindows + 桥）。
- **passkey**：需要 Apple 签发 private-key-credential entitlement，申请流程见 `docs/PASSKEYS*.md`。
- **Keychain 域**：沙盒移除后 API key 需在设置里重新保存一次（预期行为）。
- **WebRTC 开关只到 JS 层**：置空 `RTCPeerConnection` 等并桩掉 `getUserMedia/getDisplayMedia/
  enumerateDevices`，**不是**网络层 kill switch。
- **PSD 不写矢量蒙版**：导出时拍平成灰度蒙版与栅格蒙版相乘，不宣称 vmsk 往返。
- **大图 upscale 超 250MP 是拒绝，不是分块放大**（`TiledCanvas` 原型未集成），别在文档里宣称
  "自动分块"。

## 发布流程

完整规范见 `docs/VERSION-PLANNING.md`（§4.2 闸门、§5 发版）；这里只记操作事实与坑。

- **只在用户明确说「发」之后发版。** 入口 `scripts/release.sh <版本号>`，工作区干净；新发版在
  `main` 上跑（脚本自动创建 `release/v<版本>` 分支），重试则在 `release/v<版本>` 分支上跑。
  合并前先 `git fetch origin` 并把 `origin/main` 合进功能分支，再 ff `main`；合并时的
  `Cargo.lock` 冲突用纯 git 取一侧、立刻提交，别让合并悬着。**2026-12-16 起默认本地 build +
  上传**（`scripts/release-local.sh`）；`--cloud` 保留原 GitHub Actions 轨道。续跑单跑
  `scripts/release-local.sh <版本> --from build|package|publish|verify`。
- **调度前先出闸门回执**：`scripts/release-gates.sh <版本>`——默认只跑 Release 增量构建 + Release
  冒烟（后台封闭实例，全自动，约 8 分钟；警告只记录不阻塞），写并提交
  `tests/.release-gates-<版本>.json`；`release.sh` 经 `scripts/check-gate-receipt.py` 校验，回执
  缺失/过期、或回执之后又改了代码/测试/工具/脚本即拒绝。失败先看日志修因，再 `--resume` 只补未过
  的格，不整链重跑；190 / agent-eval / perf 是按需闸门（`--only` 点名，perf 要前台、是手动项）。
- **发版分支隔离（2026-12-15 定）**：新发版从 main 创建独立 `release/v<版本>` 分支，冻结
  CHANGELOG/版本号/website 都在该分支；main 不冻结、可继续推进下一版。tag 指向 release 分支
  已验证的 SHA；失败修复 cherry-pick 回 release 分支重跑闸门+release.sh，不影响 main/下一版；
  成功后把 release 分支合回 main。`release.sh` 拒绝在 main 之外创建新发版分支、也拒绝在已有
  release 分支之外重跑。
- `release.sh` 自己会跑 harness（`tests/run.sh`）、Rust（`scripts/check-rust.sh`：fmt / clippy /
  test）、What's New 闸门（`WhatsNewCatalog` 按版本维护，每版 ≥3 条三语亮点），然后在
  `release/v<版本>` 分支冻结 CHANGELOG、改版本号与构建号、提交推送该分支；默认随后调用
  `scripts/release-local.sh` 本机双架构构建/签名/打包/发布/回验，`--cloud` 才触发 release.yml。
- **Debug / Release 的结论分开写**：E2E、桥探针跑的是 Debug，证明"应用行为"不证明"发版构建"；
  Debug/Release 都仍应看警告（`#if !DEBUG` 分支只在 Release 编译），但 2026-12-15 起警告只记录
  不阻塞发版。本地闸门是增量 Release 构建，云端双架构 clean 构建只报告警告。
- **runner 一致性与本地构建坑**：云端轨道（`--cloud`）固定 `xcode-27` / Xcode 27.1，先跑
  `preflight` 快速失败再双架构 clean 构建（一趟 **57–78 分钟**正常；不要切
  `macos-latest`/`macos-26`，取消/换镜像先对照历史时长并取得用户同意）。**GitHub hosted
  `xcode-27` 容量不足时 job 排队 15 分钟会被取消**（2026-12-15 v0.9.27 实测，不是代码失败）；
  默认本地轨道用本机 Xcode（当前 27.3）做 arm64 + x86_64 Release 构建：16GB 机器上 x86_64
  whole-module 编译会吃满内存/换页，约 13 分钟，属正常；CoreML 编译需非 `/tmp` 符号链接的
  DerivedData 路径；Rust 官方源慢时可用镜像装 x86_64 target。**本地必须用稳定证书签名**
  （本机身份在 `~/.config/desire-signing/env.sh`，0600、不进仓库；`release-local.sh` 自动加载并
  调用 `sign-app.sh`）：应用内更新要求新包与运行中的 app 同证书（叶子证书 DER 一致），
  缺身份时脚本默认拒绝发布、禁止静默 ad-hoc（v0.9.27 首轮本地包因 ad-hoc 导致旧版更新报
  “updated app is not signed with a certificate”，删除重签后恢复）。无 Rosetta 时 x86_64
  sidecar 跳过执行握手（仍校验架构与签名）。CI（`ci.yml`）只在 PR/手动
  触发，不再每次 push main 全量构建。**2026-12-22 起固定用 `env.sh` 的稳定自签（`Desire Local Signing`）发版**：Personal Team Apple Development 证书在多台 Mac 的 Xcode 自动签名下会互相吊销（新证书 `9243E9F9…` 于 2026-12-22 再次 revoked，Gatekeeper 把签名 app 移入废纸篓）；不要把 `~/.config/desire-signing/apple-env.sh` 恢复启用（已封存为 `apple-env.sh.revoked-9243.bak`），默认不设 `DESIRE_SIGNING_ENV` 即走 `env.sh`。
- 云端看进度用 `gh run view <id> --json status,conclusion` 轮询到 `completed`，再核四个作业全绿；
  **不要管道 `gh run watch`**（退出码会丢，一次 API 502 就误报失败）。`gh` 在
  `/opt/homebrew/bin`，先 `export PATH`。本地轨道脚本同步返回，不需要轮询。
- **tag 由发布流程创建**（本地 `gh release create --target <已验证 SHA>` 或云端 publish）：只有
  双架构构建/单测通过后才创建并上传资产；构建失败则 tag 与 Release 都不存在。本地核对前先
  `git fetch --tags`。工作流不监听 tag push（避免手工 tag 绕过闸门）。
- publish 幂等：本地 `release-local.sh` 逐资产上传、远端已有同 size/sha256 则跳过、失败重试 4 次，
  最后用 `scripts/verify-release-assets.py` 回验；云端 Release 已存在则更新，资产逐个
  `--clobber` 上传并校验 size/sha256；上传/网络失败 `--from publish` 续传或
  `gh run rerun <id> --failed`。
- 失败语义：构建/单测失败 → 无 tag，修好重跑同一命令（版本号幂等）或 `release-local.sh --from`
  补段；publish 失败 → tag 已指向已验证的 SHA，本地 `--from publish` / 云端 rerun 补完。
- 自检：`scripts/release.sh <版本号> --cloud --build-only`（云端只构建不建 tag；等价于
  `--build-only`）、`--status` 看云端进度。产品页部署是手工步。
- 别绕的坑：发布前冻结发布内容（本次提交里不混入下一版开发；调度后继续开发不受影响，tag 钉在
  已验证的 SHA）；多资产一次性 `gh release create` 偶发 408——先建 Release 再逐个上传；安装
  说明单一真相 = `scripts/install-note.template.md`；带 Rust 改动的提交推送后扫一眼 `gh run list`
  确认 CI 绿。

## 细则索引：什么时候读哪个

| 要动的地方 | 先读 |
|---|---|
| WebView / 全屏 / 弹窗 / 内容拦截 / 扩展 / 启动退出 / 下载 | `docs/ARCHITECTURE-DECISIONS.md` 里对应标题（见下） |
| Agent 面板 / 流式渲染 / 回合循环 / 审批 / 系统提示词 / 评估 | 同上（Agent 一组） |
| 任何测试、探针、自动化实例 | 本文「测试与自动化」；不够再读 `docs/AGENT-TESTING.md` 对应条目 |
| 后端 `crates/`（api / migrate / 镜像 / 迁移 / 部署） | `docs/MODULE-BACKEND.md`、`docs/OPS-SYNC-DEPLOY.md` |
| 端上 Rust 扩展 `crates/ext`、`crates/tools` | `docs/MODULE-RUST-EXT.md`、`docs/RUST-TOOLS-DESIGN.md` |
| VideoPro 合成 / 导出 / 抽帧 / 调色 | `docs/MODULE-VIDEOPRO.md` |
| ImagePro 画布 / 文档 / 命令 / 坐标 | `docs/MODULE-IMAGEPRO.md` |
| 某个功能当初的边界口径、某版的回归入口 | `docs/AGENT-HISTORY.md` 对应版本段 |

## 架构决策索引（勿回退）

全文在 `docs/ARCHITECTURE-DECISIONS.md`，标题与这里一致（按标题搜）。每条都是实测收敛的结论，动到对应区域前先读那一条，不要凭直觉重做。

**浏览器内核 / 页面 / 窗口 / 扩展**

- 新窗口必须分两类处理（OAuth 弹窗 vs 链接新标签）
- 弹窗拦截：站点规则与「拦无手势弹窗」各管一段，默认关（站点 allow 压过设置）
- 视频全屏 = WebKit 原生 element fullscreen + `WebViewContainer`
- 视频广告拦截规则是热插拔的
- App Sandbox 有意关闭
- 窗口关闭/退出的三条实测事实
- 有 sheet 挂着时 `terminate:` 在问 delegate 之前就中止——收 sheet 放在发起终止之前
- 外层 `.help` 会盖掉子视图自己的提示——容器的提示只挂在需要它的那一块上
- 分栏拖拽
- 插件系统归一
- 扩展/插件存储的两个坑
- WebKit content-blocker 的三条硬约束
- 首次点击劫持要"只拦第一次 + 只拦体外链接/浮层"
- Element 的 DOM 树用 nth-child 链当路径
- `callAsyncJavaScript` 的字典键 = 包装函数的形参名
- Cookie 的 SameSite 用公开 API `HTTPCookie.sameSitePolicy?.rawValue`
- TCC/隐私授权必须懒请求
- 启动方式
- 本地测试服务端口用 8877
- executeJS 错误详情
- 历史标题
- 桌面 UA 是反爬基线
- 视频下载：装了 ffmpeg 就用它直连 HLS → MP4
- console 拦截绝不主动内省页面对象

**SwiftUI / 设置 / 视图**

- 应用内强调色只能用 `.tint` 系样式，禁止 `Color.accentColor`
- 菜单栏入口用 NSStatusItem，别用 SwiftUI `MenuBarExtra`
- SwiftUI 里"隔着另一个 store 读嵌套 ObservableObject"不会重绘
- `updateNSView` 里同步 `becomeFirstResponder()` 会一次性触发一串"更新中写状态"
- "跳一帧"的写入不要碰用户正在编辑的缓冲
- 互相递归的 SwiftUI 视图要类型擦除
- 绝不用"原文的 range"去改已经变过的 `AttributedString`
- 循环必须"结构性推进"，入口条件和循环条件要用同一个字符串
- `.task(id:)` 的取消不会传给 `Task.detached`
- `ForEach(x.indices, id: \.self)` + `x[i]` 是越界形态
- NSViewRepresentable 里"自己引发的回调"同样在更新事务内
- 视图回调里不许直接改 store：`.onKeyPress` 尤其
- 排查 SwiftUI 运行时警告看统一日志
- 视图 body 里不许读 Keychain
- SwiftUI 的 `.onKeyPress` 在 macOS `TextField` 上能收到方向键
- 地址栏没有候选下拉，别在那里处理 ↑/↓
- 面板里的仪表盘要"按宽度换档"，而不是自适应拉伸
- 离屏渲染（`/panel/snapshot`）要拍得出来，数据就得在 `init` 里备好
- Keychain 隐窗授权能把应用钉死在启动里
- 新增设置分区必须走 `SettingsContainer` 包裹
- 本地化格式串的参数顺序必须与英文一致

**Agent（面板 / 流式 / 回合 / 工具 / 评估）**

- 本地专属评估用例要自己设访问档，并定期在干净实例上跑
- 钓鱼防护（Safe Browsing）的几条硬规矩
- 调试面板按标签页收敛
- 流式 UI 的性能红线
- 思考过程（reasoning）三条约定
- 输入历史记在 `sendMessage`，不是面板里
- 请求里 system 只能有一条、且必须在开头
- Agent 回合永远不许"静默结束"
- 长任务不能阻塞 agent 轮次
- 广告识别与屏蔽是"候选 + 理由 → 用户确认 → 规则"三步
- 流式列表的四条滚动规则
- 消息气泡上的操作行（👍/👎/复制）要占位、且必须在气泡下方
- 聊天内容是一列同宽
- 弹性尺寸要挂在 VStack 的直接子视图上
- Agent 聊天面板的两条铁律
- askUser 的挂起要有兜底
- 模型配置的单一真相 = `AIProviderProfile`
- 系统提示词是分层拼的，别在身份段里手写工具清单
- 验证组装后的系统提示词：假 OpenAI 端点抓请求体
- 缓存前缀：按回合变化的内容只能放 system 末尾
- 定时任务的"补跑"语义
- 审批批量上限是硬约束
- 任务链运维的边界
- 工具失败的统一约定：`Error: ` 前缀
- 页面编辑账本按标签页内存保留、导航后回灌（不在宿主重编码 before/after）
- crew 用量记账
- Agent 评估脚本：`tests/agent-eval.py`
- 上下文压缩与超限重试
- 只读工具并行批 + 结果认领必须按 id
- 回合收尾必须落盘（`runTurn` 的每个 `return` 都要有人保存）
- ObjC 异常穿进 Swift async 帧会把主 actor 变成"僵尸"——必须避免陈旧 NSRange
- 白板前端的"渲染完成"信号只增不减，别存集合大小

**存储 / 纯逻辑 / 可观测 / CHANGELOG**

- DiskStore 是 500ms 防抖异步写
- 落盘的 Codable 读写两端必须用同一个编解码器
- CHANGELOG 规范
- CHANGELOG 的 `[Unreleased]` 会被发版改名
- 纯逻辑单测：`tests/run.sh`
- DSP 按 `CMSampleBuffer` 分块时整段 STFT 系算法必须流式；离屏快照别用 `List`
- 可观测性：轨迹是"派生"的，不是另存的一份
- 成本 = "用户填的单价 × 消息上的 token"，没有内置价格表
- 使用统计页与 `GET /agent/stats` 同源

