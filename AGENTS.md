# Desire — macOS Browser (SwiftUI)

> **文档地图（2026-12-08 整理）**：`docs/VERSION-PLANNING.md` = **版本规划/验收/发版/
> 文档维护的唯一规范**（版本号、七主题 + 三条可选轨道、规划稿模板、闸门、发版后
> 记录）；`docs/ROADMAP.md` = 主题框架摘要与版本索引；`docs/README.md` = 全部文档
> 索引。架构/接口见 `docs/ARCHITECTURE.md`、`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`；
> DPP 见 `docs/DPP-*.md`；按版规划归档在 `docs/ROADMAP-<version>-PLAN.md`。
> **本文只放操作红线与踩坑记录**；新增版本结论按版本号追加「vX.Y.Z 增补」，
> 不改写历史结论。读这篇的顺序：Project structure → Key conventions → Agent 协作
> 规范（测试/自动化）→ 已知半成品 → 架构决策 → 发布流程 → 各模块专章 → 版本增补。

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

## 代码组织规范

### 目录结构（Feature 模块化）

```
Desire/
├── App/                        # 入口 + 窗口管理
│   ├── DesireApp.swift
│   ├── Desire.entitlements
│   └── WindowChromeGuard.swift
├── Features/
│   ├── Browsing/               # 浏览核心
│   ├── ImagePro/               # 图片编辑器（v0.8.46 重写：画布/文档/命令/面板）
│   ├── Bookmarks/
│   ├── History/
│   ├── Downloads/
│   ├── ContentBlocking/
│   ├── UserScripts/
│   ├── Settings/
│   ├── ImagePro/               # 图片编辑器：图层/选区/画笔/形状/文字/裁剪/调整/滤镜
│   ├── AddressBar/             # 地址建议/自动补全（不是地址栏 UI）
│   └── AI/                     # 预留
├── Views/                      # 跨功能共享 UI 组件
│   ├── ContentView.swift       # 主视图（组合各 Feature）
│   └── Components/             # 通用基础组件（Primitive）
└── Assets.xcassets
```

### 三层分离规则

每个 Feature 目录内严格按三层分离：

| 层 | 文件命名 | 职责 | import 规则 |
|----|---------|------|------------|
| **Model** | `Xxx.swift` | 纯数据结构（struct/enum），Codable/Identifiable，无任何逻辑 | 只 import Foundation |
| **Store** | `XxxStore.swift` | `@MainActor class: ObservableObject`，持有 `@Published` 状态，持久化（UserDefaults/JSON），业务逻辑 | Combine + Foundation（+ 按需 WebKit 等） |
| **View** | `XxxView.swift` 或 `XxxPanel.swift` | `struct: View`，纯渲染，通过 Store 方法驱动数据，零业务逻辑 | SwiftUI（+ 按需 AppKit 等） |

### 三层分离的例外

| 场景 | 允许模式 | 示例 |
|------|---------|------|
| **Domain Object** | 需要 KVO 的"活动实体"可以用 `class: ObservableObject` 放 Store 层，但命名不含 `Store` | `Tab`（Browsing）|
| **NSViewRepresentable** | WKWebView 封装允许在同一个 View 文件内放：辅助类型 + Coordinator + State holder | `WebView.swift` 含 `BrowserWKWebView`、`BrowserState`、`WebView`、`Coordinator` |
| **Store 依赖 Store** | Store 可以用 `let` 持有其他 Store 引用（强引用），用于协调业务逻辑 | `AddressSuggestionsModel.build()` 接收 `BookmarkStore`、`HistoryStore` |

Domain Object 认定标准：是一个**运行时实体**（运行中的页面/标签/请求），需要被 SwiftUI 观察其属性变化，并且其生命周期由 Store 管理。这种类型放在 Store 层，但 Model 层仍有对应的纯 struct 定义（用于持久化/编码）。

### UI 组件分类与组织

View 层再细分为**组件（Component）**和**页面/面板（Panel/Page）**，按层级管理：

| 类型 | 定义 | 命名后缀 | 示例 | 位置 |
|------|------|---------|------|------|
| **Primitive** | 单一用途的基础 UI 元素，无状态或纯本地状态 | `XxxButton` / `XxxField` / `XxxRow` / `XxxIndicator` | `CapsuleButton`、`EntryRow` | `Views/Components/` |
| **Composite** | 由多个 Primitive 组合而成，有特定功能，可跨标签页复用 | `XxxBar` / `XxxGroup` | `TabBar`、`FindBar`、`NavButtonGroup` | 所属 `Feature/` 内 |
| **Panel** | 独立弹出的面板/Sheet，通常展示一个 Store 的数据 | `XxxPanel` | `BookmarkPanel`、`HistoryPanel` | 所属 `Feature/` 内 |
| **Page** | 占据整个内容区域的页面 | `XxxPage` | `NewTabPage` | 所属 `Feature/` 内 |

### 组件存放规则

```
Views/
├── ContentView.swift              # 组合根（Composition Root）：拼装所有 Composite
├── Components/                    # 通用基础组件（Primitive）
│   ├── EntryRow.swift             # 通用列表行
│   ├── CapsuleButton.swift        # 胶囊按钮（统一圆角/背景/点击样式）
│   ├── LoadingDots.swift          # 加载指示器
│   ├── EmptyState.swift           # 空状态占位
│   └── FaviconView.swift          # 网站图标

Features/
├── Browsing/                      # Browsing 特有的 Composite 组件
│   ├── TabBar.swift               # 标签栏
│   ├── Toolbar.swift              # 导航工具栏 + 地址栏（锁图标 + TextField）
│   ├── FindBar.swift              # 查找栏
│   ├── NewTabPage.swift           # 新标签页
│   ├── TabManager.swift           # Store（含 Tab Domain Object）
│   └── WebView.swift              # WKWebView 封装
├── Bookmarks/
│   ├── Bookmark.swift             # Model
│   ├── BookmarkStore.swift        # Store
│   └── BookmarkPanel.swift        # Panel
├── AddressBar/
│   ├── AddressSuggestion.swift     # Model
│   ├── AddressSuggestionsModel.swift # Store（搜索建议/自动补全逻辑）
│   ├── AddressSuggestionsView.swift  # View（建议下拉列表）
│   ├── FaviconStore.swift          # Store（图标缓存）
│   └── SearchSuggestionService.swift # 纯工具类（无状态）
├── Settings/
│   ├── Settings.swift              # Store（命名保留，非 Store 后缀）
│   └── SettingsView.swift          # View
```

### 组件抽取规则

1. **被 2 个以上 Feature 使用** → 提取到 `Views/Components/`，去掉所有业务依赖。
2. **只被一个 Feature 使用但 >50 行** → 提取为独立文件放该 Feature 目录内。
3. **只被一个 Feature 使用且 <50 行** → 作为私有子视图（`private struct`）放在使用它的 View 文件底部。
4. **ContentView 是组合根**，只负责拼装 Composite，不放任何 UI 渲染逻辑。

### 组件设计原则

1. **Props in, Callbacks out**：组件通过构造参数接收数据，通过闭包回调事件，**不直接持有 Store**（Panel 例外，Panel 可以持有 `@ObservedObject Store`）。

2. **Callback 分组规则**：当 Composite 组件的构造参数（不含 `@Binding`）超过 8 个时，必须将回调聚合为结构体：

```swift
// ❌ 不OK — 参数过多
struct Toolbar: View {
    let onGoBack: () -> Void
    let onGoForward: () -> Void
    let onReload: () -> Void
    let onLoadHome: () -> Void
    let onNavigate: (String) -> Void
    let onBookmarkCurrentPage: () -> Void
    let onToggleFullScreen: () -> Void
    let onSuggestionSelect: (AddressSuggestion) -> Void
    ...
}

// ✅ OK — 聚合为 Actions
struct Toolbar: View {
    struct Actions {
        let goBack: () -> Void
        let goForward: () -> Void
        let reload: () -> Void
        let loadHome: () -> Void
        let navigate: (String) -> Void
        let bookmarkCurrentPage: () -> Void
        let toggleFullScreen: () -> Void
        let suggestionSelect: (AddressSuggestion) -> Void
    }
    let actions: Actions
    ...
}
```

也可以考虑用 enum + 闭包分发（适合回调间有明显种类区分时）。

3. **无副作用**：Primitive 和 Composite 不做持久化、不发网络请求。
4. **推荐加 `#Preview`**：方便 Xcode 预览开发，但上层组件（依赖多个 Store 的）可跳过。
5. **Style 一致**：胶囊形状统一用 `Capsule()`，圆角统一用 `RoundedRectangle(cornerRadius: 6)`，不要各写各的。

### 文件颗粒度规则

1. **一个文件 = 一个类型**。Model 文件只含一个 struct/enum；Store 文件只含一个 class；View/Component 文件只含一个主类型。
2. **例外 1**：仅供同一 View 使用的私有子视图（`private struct`），可以放在同一文件内。
3. **例外 2**：NSViewRepresentable 封装（WebView 等）可在同一文件放：NSView 子类 + State holder + View + Coordinator。这些类型紧耦合，拆开反而难维护。
4. **例外 3**：Domain Object（如 `Tab`）可以和管理它的 Store 放在同一文件，因为它本质是 Store 的内部状态载体。
5. **禁止**在 Store 文件里定义纯 Model（Codable struct）。
6. **禁止**在 View 文件里定义业务逻辑（持久化、数据处理放 Store）。

### 文件命名惯例

| 类型 | 命名 | 示例 |
|------|------|------|
| Model struct/enum | `Xxx.swift` | `Bookmark.swift` |
| Store class | `XxxStore.swift` | `BookmarkStore.swift` |
| 领域对象 (ObservableObject) | `Xxx.swift` 或随 Store 文件 | `Tab.swift` 或在 `TabManager.swift` 内 |
| View | `XxxView.swift` / `XxxPanel.swift` | `SettingsView.swift` |
| Composite | `XxxBar.swift` / `XxxGroup.swift` / `XxxSection.swift` | `TabBar.swift`, `AISettingsSection.swift` |
| Page | `XxxPage.swift` | `NewTabPage.swift` |
| Primitive | `XxxButton.swift` / `XxxRow.swift` 等 | `EntryRow.swift` |

### 示例：Bookmarks Feature

```
Features/Bookmarks/
├── Bookmark.swift           # struct Bookmark: Identifiable, Codable
├── BookmarkStore.swift      # class BookmarkStore: ObservableObject
└── BookmarkPanel.swift      # struct BookmarkPanel: View
```

### 加新 Feature 的步骤

1. 在 `Features/` 下建目录
2. 按三层创建文件（Model → Store → View）
3. 如有复用 UI，提取到 `Views/Components/`
4. 在 `Views/ContentView.swift` 中组合
5. Build 验证


---

# Agent 协作规范（AI 助手沉淀 · 必读）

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
  AXPress，不需要坐标、不碰光标、授权用终端已有的辅助功能权限即可）；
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

## v0.9.1 增补（2026-12-08）

- **页面监视历史是"有界消费型"**：`PageWatch.history` 每条摘录 ≤4KB、每 watch
  最多 12 条（`PageWatchDiff.historyCap`），只在 `check()` 判定 changed 时追加；
  旧 `page-watches` 文件没有 `history` 键，Optional 解码安全。桥只提供
  `GET /watches/history?name=`，**不要**把历史塞进 `GET /watches`（列表要保持轻）。
- **定时任务用量/预算**：`RunRecord.promptTokens/completionTokens/model` 与
  `ScheduledTask.dailyTokenBudget/lastBudgetNoticeDay` 都是 Optional（旧文件解码）。
  预算在 `deliver()` 投递前按"今天该任务 run 之和"判定，超了记 `status="skipped"`
  并**不请求模型**；`TaskRunAudit` 不应把 skipped 算 failed。用量增量在
  `processLoop` 每次 `runTurn` 前后取 `usagePromptTokens/Completion` 差，别用
  会话累计值直接当单次用量。
- **DPP 事件决策流**：`PageEventHub.decisions` 200 条、只在内存；outcome 为
  `fired/suppressedOff/disabled/debounced/rateLimited/noDeliveryTarget`。`fired`
  必须在限频通过之后才记（此前限频拒收也会进 `firedEvents`，检查器误报）。
  `POST /dpp/events/simulate` 走同一 `handleEvent`，**不绕过**模式/审批。
- **跨标签查找片段**：`CrossTabFindStore.scanJS` 返回 `{count, snippet}` JSON；
  桥 `POST /find/other-tabs` 与 FindBar popover 共用 `scanMatches`。E2E 用固定
  端口 8878（实测随机高端端口会被 WebKit/代理链路拒绝导航），不要改回 0。
- **解包子进程**：`ProcessTimeout.run`（30s、terminate→SIGKILL）取代
  `ditto.waitUntilExit()`；新增外部命令解包时不要再用无超时的 `waitUntilExit`。
- **审计复核后的真 bug**：历史"清除今天/昨天/本周/本月"此前用 `removeAll(before:)`
  删反了；去重 sheet 曾自建 `HistoryStore()`（改错档案）；Safari 书签导入曾只认
  顶层 `Title`（真实叶子在 `URIDictionary.title`）；技能编辑器保存曾丢
  `vars/tools/triggers`；空记忆库曾禁用导入。这些均已修，回归点见
  `tests/main.swift` 与 `tests/pagewatch-history-e2e.py`。

## v0.9.2 增补（2026-12-08）

- **混合内容警告只数"真正会发请求的子资源"**（用户实测：YouTube 视频页重启恢复后
  地址栏常亮橙色三角）。根因是 YouTube 视频页的 schema.org 微数据
  `<link itemprop="url" href="http://www.youtube.com/@jawed">`——它从不加载，
  而旧的被动档 `link[href^="http:"]` 一把抓。**别再用"所有带 http 属性的元素"当
  判据**：`WebView.mixedContentScanInlineJS` 的 link 只认 rel 白名单
  （stylesheet/preload/modulepreload/prefetch/manifest），canonical/alternate/
  preconnect/dns-prefetch/微数据/图标都不算；补了 `video[poster]`、`track[src]`、
  `input[type=image]`。回归：`tests/mixed-content-selectors-e2e.py`（把源码里的
  扫描段原样取出，在夹具 DOM 上执行；**改选择器要同步改夹具期望值**）。
- **重启恢复的"假警告"类问题先看页面微数据/旁挂属性**：这类链接是元数据，不是
  资源；只有"真正 `src`/`href` 被浏览器请求"的元素才该进安全指示器。
- **作业详情跟日志**：`JobDetailView` 的 `.task(id:)` 每秒读尾部、终态退出后再补读
  一次（最后一秒写入的行不能漏）；不要改回"只靠 Refresh"。
- **逐动作放行清单**：`DPPActionApprovals`（host × frameHost × action）在 DPP 设置段
  可查可吊销，与桥 `GET /dpp/action-approvals` 同一 store；新增入口时别绕过
  `allow/revoke(host:frameHost:actionName:)`。
- **设置行尾部别堆控件**（用户实测：诊断行按钮被压成竖排单字）：`SettingsRow` 的
  尾部是"宽度可压缩"的槽位，塞 5 个状态胶囊 + 3 个文字按钮后，窄窗会把每个控件压到
  ~40pt、文字逐字换行。规矩：尾部只放 1–2 个控件（多个动作改图标按钮 + help/AX label）；
  多枚状态胶囊放 `SettingsRow` 的 **footer** 槽（副标题下方，`FlowRow` 换行）。
  标题列有 120pt 下限、`StatusPill`/`SettingsCapsuleButton` 固定横排——验证用 AX 树
  量矩形（`tools/axdump.swift` + AXSize），竖排的特征是宽 < 20 且高 > 60。
- **加载空白期的白块**（用户实测：大窗口里一块 900×558 纯白 = 默认窗口内容区）：
  webview 停在启动时的默认尺寸、页面又还没画出来。现状是四道兜底——
  `underPageBackgroundColor`（跟随深浅色的"页面背后颜色"）+
  `WindowChromeGuard` 在窗口出现/resize 后给 hosting view 补布局（`needsLayout`
  + live resize 结束强制一轮）+ `WindowFrameRestorer.nudgeContentLayout`（窗口
  从默认 900×600 还原到大 frame 后再补 0/0.12/0.45/1.0s 四轮）+
  `WebViewContainer.viewDidMoveToWindow`（webview 挂进窗口时 0/0.15/0.6/1.5s
  补布局并同步 webview frame）。**排查**：先量 `/diag/geometry` 的
  `webViewFrame` 与 `windows[].contentLayout` 是否相等（三条路径：加载中 /
  新标签 / 缩放）。复现大窗启动：先在大窗里正常退出一次让会话存下 frame，再用
  同一 data-dir 重启——`WindowFrameRestorer` 会把 frame 还原，这正是白块出现的
  时序；开发实例只拦 NSWindow 自动保存，不拦这套会话 frame。
- **v0.9.2 其余回归点**：作业队列（`jobs-recovery`/`jobwatch-busy`）、DPP 自动停用
  恢复（`dpp-recovery`）、下载队列（`download-queue`）、标签组（`tab-groups`）、
  MCP（`mcp-edit`）、审批历史/归档回合（harness 5256/0）。

## v0.9.3 增补（2026-12-08）

- **Smart Cut 的留白语义**：`SmartCutCore.plan` 的 leadIn/leadOut 是"语音前后各留
  多少"，minSilence 才决定哪些空隙算静音；删完必须走 `TimelineCore.smartCutDelete`
  （头/尾/中间三种切法 + 字幕/音频轨 ripple），**整次一个 undo**。UI 只做确认，
  真正的区间计算在纯逻辑里（harness）——别再在 UI 里另算一套。
- **Auto-reframe**：`AutoReframeCore` 只做归一化框 → 平滑/限速/cover 缩放 → 关键帧
  （positionX/Y 单位=目标画布像素，y 顶部原点归一化，positionY 正负别猜，harness 有
  符号断言）。`autoreframe` 命令负责 AVAssetImageGenerator 采样（~1fps、≤60 帧）+
  Vision；丢帧沿用上一帧框，全程无主体必须 `No subject found` 且不写帧；已有
  position/scale 关键帧时必须 `confirmOverwrite`；换画布与写帧同属一个 commit。
- **PPTX 是最小 OOXML 子集**，别把它当通用写出器：标题/多级要点/备注/单图页；
  不含主题编辑/动画/表格页；`PresentationWriter.write` 不负责"同名不覆盖"（工具/
  桥在调用前查存在）；白板导出是 note/table 文本页 + 图块逐页 PNG（BoardRenderService）。
- **xlsx 写回只替换编辑过的表**：`SpreadsheetXLSXWriter.update` 解压→换 sheetN.xml
  →重打包→`unzip -t`；未编辑表的公式/样式必须原样保留（E2E 断言 sheet2 公式）。
  `.bak` 在任何原地写之前生成。
- **Markdown 工作台的保存路径是 `MarkdownDocumentIO`**（原子写 + `<name>.md.bak`），
  桥 `/markdown/save` 与编辑器按钮共用；`.md/.markdown` 现在路由到
  `MarkdownDocumentView`（不再是电子书只读阅读器）。表格渲染统一在
  `MarkdownHTMLCore`（聊天/电子书的 `MarkdownRendererView` 仍是两套之一，未合并）。
- **离屏任务的档案继承**：Workflow/PageWatch/DatasetSpec/ScheduledTask 的
  `profileID/containerID` 是"创建时从窗口捕获"的 Optional；运行时解析优先级
  "有效档案 > 容器 > Default"，档案被删回落 Default 并显示橙色徽标。桥切档案必须
  同时写 `tabManager.profileID` 与 `profileDataStore`（只写后者时捕获拿到旧值）；
  已打开的标签保留旧 data store 是产品语义，要新登录态请开新标签。
- **大图护栏覆盖所有改分辨率的入口**（resize/canvassize/upscale + 批量/回放的头部
  预检）；无人值守路径（批量、回放）**不弹确认**，超限直接跳过并记失败原因。
  **upscale 超 250MP 是拒绝，不是分块放大**（TiledCanvas 原型未集成）——别在文档
  里宣称"自动分块"。
- **任务/监视/数据集行上的档案徽标**只在捕获过档案时出现；`OffscreenProfileContext
  .payload` 是桥字段的唯一来源（profileID/profileName/profileMissing/containerID）。

## v0.9.14 增补（2026-12-11）

- **唤醒完成契约（N4）**：LaunchAgent 现在先用 `/bin/sh` 落
  `<dataDir>/wake-request` 再 `open`；已运行实例每 2s 轮询、删除成功的那一方
  才跑 due（两个实例同时看到也不会双跑）。`--wake-due --exit-after-tasks`
  启动的实例跑完且**无可见 titled 窗口**时自行退出；用户打开窗口就保留。
  `open --args` 对已运行实例不生效，别再把它当唯一通道。
  回归：`tests/wake-exit-e2e.py`（4 项，会重启实例）、`tests/wake-schedule-e2e.py`。
- **离开汇总（④-1）**：`GET /resident/away-summary` 只从检查点阶段与 `pendingCall`
  派生计数/行；不返回提示词、页面正文或完整参数（只有工具名 + argsDigest），
  并带 `redacted`（通知策略默认脱敏）。UI/桥/通知都别再另算一套口径。
- **nativeMessaging（①-1）**：host 只从 `Desire/NativeMessagingHosts`、
  用户 Chrome/Chromium 与 `/Library/Google/Chrome/...` 发现；manifest 名必须
  等于文件名、`type=stdio`、path 可执行、`allowed_origins` 含扩展 UUID，
  且扩展 manifest 必须显式声明 `nativeMessaging`（旧包 nil 也拒绝）。
  `sendNativeMessage` 一问一答后结束进程；`connectNative` 常驻，host EOF →
  `_portDisconnected`。native 端口的 `port.postMessage/disconnect` 不走
  page↔background 端口表。日志只写 host 名，不写可执行文件路径；桥只提供
  `GET /webext/native-hosts` / `POST /webext/native/install`，没有任意执行端点。
  回归：`tests/native-messaging-e2e.py`（14 项，本地 echo host）。
- **退出时下载续传（①-2）**：`DownloadStore.prepareForTermination()` 在
  `applicationShouldTerminate` 里对直连 URLSession 在跑行
  `cancel(byProducingResumeData:)`，最多等 2 秒，回调线程直接写
  `<dataDir>/download-resume/<id>.resume`（`resumeFileURL` 必须保持
  nonisolated——hop 回主线程会与等待的 DispatchGroup 死锁）。重启后
  `autoResumeInterruptedRows` 用 resumeData 从 Range 偏移继续；WebKit 行
  没有进程外断点，UI 明确写“重启后不会续传”。启动自动续扫必须跳过
  `startedThisSession` 与已有活传输的行——800ms 的扫描若落在新任务注册
  传输之前，会把刚建的下载误标“Interrupted”（v0.9.14 E2E 抓到）。
  Rust 检查点带 ETag/Last-Modified/长度，续传前 HEAD 比对；变了就
  `clearRustParts` 后从头（回归 `tests/download-validator-e2e.py`）。
- **Safe Browsing 默认开（①-3）**：`safeBrowsing.enabled` 缺省 true（显式关过
  的用户保持关闭）；`SafeBrowsingLocalRules` 只拦两类高置信仿冒——官方域名
  序列嵌在别家注册域（`paypal.com.evil.cn`）与品牌+login/verify/secure…
  连字符标签（`appleid-verify.com`），官方域及子域永远放行。本地规则不依赖
  远端名单新鲜度；警告页来源写 “Local rules”，不冒充 PhishTank。回归：
  `tests/safebrowsing-e2e.py`（44 项）。
- **站点记忆作用域**：注入/忘记本站必须走 `MemoryScopeCore.matches/shouldForget`
  （精确 host 或 `.host` 子域）；自动抽取只把模型明确标 `scope:"site"` 的事实落
  host，其余保持 global，别把“偏好中文”这类全局事实写成站点事实。
- **Web App 通知**：`WebAppWindowView` 的 configuration 必须注册
  `desireNotify`（与主 WebView 同一个 `WebNotificationBridge`）；只注入
  `web-notifications.js` 而不注册 handler，通知会被静默丢弃。
- **DOCX 批注写入（⑦-1）**：`DocxTextPatcher.addComment/deleteComment` 负责
  `comments.xml` + `word/_rels/document.xml.rels` + `[Content_Types].xml`；
  新 id = 现有最大 id+1，锚点插在目标段落；删除只按 id 移除锚点与批注。
  写前 `.bak`、写后 `unzip -t`。UI 只删除本次新增的 id（`ownCommentIDs`）。
- **PDF 表单 flatten（⑦-2）**：`page.thumbnail` 会带注释/表单外观，输出是
  纯位图页（widget 自然消失）；加密/锁定/带签名域直接拒绝，输出必须是新文件。
  `PDFFormFlattenCore` 只做拒绝条件与输出名，真正写文件在
  `PDFWorkbenchModel.flattenForm`。回归：`tests/pdf-form-flatten-e2e.py`。
- **图片外效果扩边（⑥-1）**：`styled()` 现在输出 `pad` 扩边位图；
  `drawLayer` 用 `bw - 2*pad` 作为内容尺寸重新定位，内容不会因扩边移动。
  合并烘焙（`bakeForMerge`）要先把扩边裁回内容尺寸再写回，否则图层会变大。
- **常驻规格必须立即落盘（N15 进程测试抓到）**：`ResidentJobStore.upsert`
  只走 `DiskStore.save` 的 500ms 防抖，SIGKILL 后重启会出现“检查点还在、
  作业规格没了”。现在 specs/leases 与 checkpoints 一样在 upsert/claim/
  heartbeat/release 时原子直写；`tests/resident-e2e.py` 用 SIGKILL + 重启
  断言规格/检查点仍在、恢复路径执行过。

## v0.9.15 增补（2026-12-11）

- **CSV 迁移只走已校验路径（①-1）**：`CSVTableCore.parse` 最大 500 行、只支持
  带表头的 UTF-8（BOM/CRLF 已处理）；支付卡先全量校验（Luhn/品牌/有效期/
  brand+last4+expiry 去重），通过后才逐张写 Keychain；CVV/CVC/security code
  列**忽略并警告**，不落任何地方。桥 `/payment-cards/import-csv` 与
  `/autofill/import-csv` 的响应只含计数/问题行，**不得**回显完整卡号或地址值。
  回归：`bash tests/run-targeted.sh migration-csv`。
- **PWA chrome 只对 standalone/fullscreen 收起（①-2）**：`PWADisplayCore`
  是 display→chrome 的唯一映射；`browser`/`minimal-ui` 不要跟着隐藏，否则普通
  Web App 找不到返回/刷新。隐藏态靠顶部 10pt 悬停条揭示，⌘[/⌘] 仍可用。
  `themeColor` 前景色由 `PWADisplayCore.foreground` 按 WCAG 对比度选，别在
  视图里另算。拼写检查只做手动入口（⌘;）：`SpellCheckCore` 跳过 URL/代码
  token，密码/支付/OTP 字段拒绝，写回走 `setRangeText`；**不要**用私有 KVC
  做实时下划线。回归：`bash tests/run-targeted.sh spellcheck`。
- **工具披露默认开（②-1）**：`scopedTools` 缺省 true；`ToolDisclosureCore`
  的上限 64、少于 8 个或超限回退全量、`useTools` 必含、未知工具恢复全量并
  立即执行（`ToolScopeCore.unloadedReceipt` 只保留给旧调用/测试，别再拿它当
  生产回执）——这几条是能力不丢的保险，别为了省 token 调窄。设置关闭后必须
  回到全量 schema；
  提示词 `<tools>` 索引永远列全部工具（可发现性不裁）。
- **DPP 签名只信任已登记指纹（③-1）**：URL/远程适配包必须是 Ed25519 信封，
  裸 JSON 仅本地文件放行；`DPPAdapterTrustStore` 只存指纹/标签/最低版本，
  私钥永不入仓/日志。钉住语义是“只接受更高版本”（`version > pinned`），
  不是“拒绝一切更新”；`revoke`/`unpin` 必须即时生效。回归：
  `bash tests/run-targeted.sh dpp-adapter-signing`。
- **污点跨回合但不落盘（③-2）**：`TaintCore` 只记录 messageID/source/tool/
  turn/fingerprint，**不存页面正文**；3 回合衰减，新会话/显式清除才归零。
  **只认之前回合**（`record.turn < now`）：同回合“读页面 → executeJS/click”
  是普通工作流，交给 InjectionGuardCore 的同回合扫描；把同回合也算进来会让
  full access 每个回合都弹审批（v0.9.15 190 实测卡死 MUSCLE）。
  只有 `sensitiveTools`（sendEmail/composeEmail/placeOrder/pageAction/
  fillLogin/runCommand/submitPayment/submitForm）在污点未衰减时追加一次确认；
  普通 click/fill/scroll **不要**加，避免审批疲劳。审批原因只能带来源/工具/
  回合，不能带正文。子代理/crew 报告也要 register（`untrustedSubagent`
  provenance）；回归 `bash tests/run-targeted.sh taint`（E76：读页面 →
  runCommand 审批理由含 getPageText → clear）。E76 是本地专属（浏览器 + 挂起
  审批），冷实例首回合要 150s 超时。
- **看门狗不是墙钟（④-1）**：`agent.background.timeoutSeconds` 是“无活动”
  秒数（默认 300，不是总时长），`hardMaxSeconds` 默认 2h（0=关）。只有工具
  开始/结束、模型流、结构化心跳能刷新 `lastActivityAt`——空 chunk 不算；
  `needsApproval` 时看门狗必须暂停，不能把等审批的作业杀掉。失败前先写检查点，
  已开始工具不重放。回归：`tests/resident-e2e.py`、`bash tests/run-targeted.sh
  job-resume`。
- **多机位分段偏移是可选键（⑤-1）**：`Angle.offsetSegments` 缺键 = 旧工程的
  常数 `syncOffset`；`offset(at:)` 取最后一个 `start <= t`，flatten 按分段写
  `sourceStart`。应用分段走一次 commit/undo，置信度低的不应用。转场改时长要
  ripple 同轨后续片段（`shiftClipAndFollowers`），不能只改重叠区留下黑缝。
- **图片外效果合并保留扩边（⑥-1，取代 v0.9.14 的“裁回内容”结论）**：
  `bakeForMerge` 现在保留 `styled()` 的 pad 位图并把 `offset` 左移/上移 pad，
  内容与阴影位置不变；蒙版必须先于样式应用（与 `preparedBitmap` 同序），
  否则阴影会被蒙版边缘切掉。PSD 往返回读：clipping 字节必须写出/读回；
  `blend(for:)` 已 lowercased，大小写混合 key（sLit/hLit/vLit/lLit/pLit/hMix）
  用小写匹配，别再写回驼峰。链接源用 `LayerSource.linkedPath` + 书签，
  不自动重载；missing 时保留旧像素等 Relink。回归：`bash tests/run-targeted.sh
  image-link`。
- **DOCX 线程与修订安全（⑦-1）**：回复写 `commentsExtended.xml` 的
  `paraId/paraIdParent`（父批注缺 paraId 时生成稳定 8 位 hex），必要时补
  rels/Content-Types；删除只删本次新增的 id。Accept All/Reject All 必须先过滤
  `isSimple`——嵌套的 `<w:del>` 不能靠 `contains("<w:del")` 判断
  （会命中 `<w:delText`）。桥返回 `skipped` 计数，UI 不要宣称“全部处理”。
- **PPTX 图片保真靠原样复制（⑦-2）**：`PresentationReader` 只读解析
  `<p:pic>`/rels/media；查看器 Export 与 `/documents/presentation/reexport`
  直接复制源文件（`reexport` 不重建 deck），所以未编辑 slide 的图片、主题、
  版式、动画全部保留。**不要**改回 `PresentationWriter` 重建既有 deck——
  它只保留标题/要点/单图，会丢多图与布局。插入单图页走
  `PresentationImageInsert.insert`：解包 → 只新增 `ppt/media/imageN`、
  `ppt/slides/slideN.xml` + rels、`presentation.xml`/`.rels` 与
  `[Content_Types].xml` 条目 → `/usr/bin/zip` 重打包 + `unzip -t`；
  **输出必须是新文件**，不原地改源。新 deck 的单图页仍走 writer。
  回归：`bash tests/run-targeted.sh pptx-image`。
- **v0.9.15 回归入口**：`bash tests/run-targeted.sh migration-csv spellcheck
  dpp-adapter-signing taint image-link pptx-image`；agent-eval `--only
  E73,E74,E75`（桥端，后台实例可跑）；E76 需 `EVAL_E76=1`（浏览器 +
  挂起审批，后台实例可跑，冷启动放宽到 150s）。

## v0.9.16 增补（2026-12-11）

- **扩展 WAR 的路径纪律**：`desire-war://` 只放 web_accessible_resources 白名单
  路径，`desire-extension://` 才是扩展页全量；scheme handler 传给
  `PluginResources.sanitizedRelativePath` 前**必须先剥前导 `/`**（它把绝对路径当
  非法，直接 404）。WebKit scheme handler 拿不到 initiator，WAR 按路径白名单放行
  （比 Chrome 严）。
- **PDF OCR 的 MediaBox**：`CGPDFContext` 的 media box 必须用**首页 bounds**；
  传 `.zero` 会写出 `/MediaBox [0 0 0 0]`——pdftotext 能读、PDFKit 搜不到。
  不可见文本用 `setTextDrawingMode(.invisible)`；加密/锁定/带签名拒绝，输出新文件。
- **PSD 调整层写回的字节序**：写 additional layer info 前必须把图层名（Pascal
  串）**补齐到 4 字节**，再写 8BIM 块；少这一步 parser 会把块首字节当 padding，
  往返后调整层消失。调整层是零通道 + `curv/levl/hue2/brit`。
- **Video 蒙版的已知缺陷**：`ClipMaskCore.Mask.subject` 会被保存/回显/持久化，但
  `GradedVideoCompositor.masked()` **没有读它**——勾选“主体”画面不变。形状蒙版
  （矩形/椭圆 + feather/invert）正常；主体渲染/跟踪是 v0.9.17 ⑤-1。
- **WebRTC 开关只到 JS 层**：置空 `RTCPeerConnection`/`webkitRTCPeerConnection`/
  `RTCDataChannel`（`forMainFrameOnly:false`），**没有拦** `getUserMedia/
  getDisplayMedia/enumerateDevices`，也不是网络层 kill switch；v0.9.17 ①-2 补
  媒体捕获桩。
- **常驻队列仍是内存**：`BackgroundAgentRunner.waiters` 只在进程内；
  `ResidentQueueCore.encode/decode` 尚无调用点，重启丢排队。v0.9.17 ④-1 落盘。
- **XLSX chart 读取的正则必须有捕获组**：`firstMatch/allMatches` 取 group 1；
  模式漏写括号会永远 nil（v0.9.16 实踩）。
- **v0.9.16 回归入口**：`bash tests/run-targeted.sh extension-options pdf-ocr
  agent-cost memory-scope dpp-event-fence webrtc-toggle xlsx-chart video-mask`；
  agent-eval 本版无新增用例；`tests/targeted.json` 已登记。

## v0.9.17 增补（2026-12-11）

- **`JSONSerialization` 编码标量必须带 `.fragmentsAllowed`**：桥/扩展事件把
  `String` 当 payload 传给 `JSONSerialization.data(withJSONObject:options:)` 时，
  不带该选项会抛 **NSInvalidArgumentException**（不是 Swift error，`try?` 接不住），
  整个桥请求直接挂死、后续所有端点无响应（v0.9.18 ①-1 实测）。标量 payload
  （commands.onCommand）一律 `.fragmentsAllowed`。
- **PDFKit 新建 widget 的字段名要在 `withProperties` 里给**：只设
  `annotation.fieldName` 不会写 `/T`，`document.write` 后 PDFKit 自动命名成
  `textN`；必须传 `["/T": name, "/FT": "/Tx"|"/Btn", "/V": …]`，复选框再加
  `/AS` + `widgetControlType=.checkBoxControl`。复选框枚举是
  `PDFWidgetCellState.onState/offState`。
- **contentEditable 撤销的快照边界**：`page-edit-journal.js` 对 contentEditable
  存 innerHTML（≤8KB），超限降级 innerText 并标记 text-only；恢复前用同一模式
  比较 `after`，用户改过即 conflict 不覆盖；密码/支付/OTP 仍不记录。
- **WebRTC 媒体桩要在 `Navigator.prototype.mediaDevices` getter 上打补丁**：
  主框架 documentStart/documentEnd 时 `navigator.mediaDevices` 可能还没挂载，
  直接 `Object.defineProperty(navigator.mediaDevices, …)` 会静默漏掉；在 getter
  里对每次取到的对象补 `getUserMedia/getDisplayMedia/enumerateDevices`
  （不可配置）。仍只是 JS 层。
- **扩展后台事件队**：`PluginBackgroundRuntime.fire` 统一走“宿主就绪且有监听
  → 立即；否则入队 + 重建 + 监听注册/500ms 兜底补投”；队列 TTL 30s/每插件 50 条；
  强制 suspend（DEBUG `/webext/suspend-background`）必须保留监听登记，否则重建
  后无法判断何时 flush。`/webext/pending-events` 只回计数。
- **v0.9.17 回归入口**：`bash tests/run-targeted.sh ordinary-spend destructive-fence
  resident-queue video-subject xlsx-chart-write download-safety extension-commands
  webrtc-media docx-revisions`；页面撤销走 `page-edit-undo`；agent-eval 本版无新增。

## v0.9.18 增补（2026-12-12）

- **WebKit 下载的归属必须是进程级**：`WKDownloadDelegate`/`progress` 观察/完成回调
  不能挂回标签页 Coordinator——切标签会拆视图、Coordinator 释放（delegate 是
  weak），WebKit 仍写完文件，UI 永远停在最后进度（用户实测“文件已下好、UI 卡死”）。
  现状：`WebKitDownloadRelay` 单例强持有 WKDownload 并统一收尾；回归
  `bash tests/run-targeted.sh download-tab-switch`。
- **Safe Browsing 官方域 + 国家后缀**：本地“官方域嵌在别家域”规则必须先用
  PSL 的 `isPublicSuffix` 判断后缀——`google.com.hk`/`amazon.com.au` 放行，
  `google.com.evil.cn` 仍拦。否则 Google 302 到 `.com.hk` 会被误判成钓鱼，
  表现为“Google 打不开”。同形规则命中时品牌键优先于品牌域名集合（icloud
  也含 apple.com，按域名遍历会把结果记成 icloud）。
- **搜索引擎切换要立即生效、菜单要有 ✓**：引擎变化后已解析的建议列表必须
  重建（地址栏 `onTextChange` + 新标签页 `.onChange(effectiveEngineName)`），
  `NewTabPage.settings` 必须是 `@ObservedObject`。菜单项用 `Toggle`——`Button`
  里的 HStack+SF Symbol 在 macOS 菜单中会被吞掉，看不到当前选中项。
- **挂起进程退出不是崩溃**：`BrowserState.suspendedIntentionally` 在挂起/恢复
  之间置位；挂起或空白页的 `webViewWebContentProcessDidTerminate` 不记
  `BrowserDiagnostics`、不弹“已自动恢复”横幅。真实崩溃路径保持原自愈逻辑。
- **roto/矢量路径的 Optional 解码纪律**：`ClipMaskCore.Mask.smoothPath` 这种新增
  非 Optional 键必须手写 `init(from:)` 用 `decodeIfPresent` 兜默认；合成
  Decodable 不会用属性默认值补缺键（旧工程会整份解不开）。路径点上限：Video 32、
  Image 64；Image 路径坐标是图层位图的左上原点归一化。
- **PSD 不写矢量蒙版**：`VectorMaskCore` 在 PSD 导出时拍平成灰度蒙版并与既有
  栅格蒙版相乘，`PSDWriter.Result.flattenedVectorMasks` 进导出提示；不要宣称
  vmsk/Photoshop 矢量蒙版往返。
- **PPTX 替换既有图片只动 media/rels**：同扩展名原子覆盖原 media（copyItem 对
  已存在目标会失败），异扩展名新增 media + 改 slide rels + Content-Types；
  slide XML（xfrm/crop）逐字节保留。`PresentationImageInsert` 追加图片页前
  必须先建 `ppt/media/`（纯文字 deck 解包后没有该目录）。
- **HTML/MHTML 提取在 Rust `document` 工具**：`.html/.htm/.mhtml/.mht` 走
  `html.rs` 容错标签扫描（跳过 script/style/nav/header/footer/aside/nosvg/
  template），MHTML 复用邮件 MIME boundary/传输编码/charset。N15 契约为
  `tests/process-contract.sh`（写入 → SIGKILL → 解码），已并入 `tests/run.sh`，
  CI 可跑，但不冒充应用进程测试。
- **v0.9.18 回归入口**：`bash tests/run-targeted.sh extension-event-queue
  safe-browsing-homograph page-edit-undo pdf-form-create job-template-share
  video-roto image-vector-mask pptx-image-replace download-tab-switch sidecar`；
  `bash tests/run.sh`（6569 项 + 进程契约）；发版记录见
  `docs/ROADMAP-0.9.18-PLAN.md`。

## v0.9.19 增补（2026-12-12）

- **挂起标签恢复的终局**：**活视图绝不回灌 `interactionState`**——对仍活着的 webview 回灌，
  WebKit 会在恢复导航进行中把内容进程发来的 `DidSameDocumentNavigationForFrameViaJS` 判为
  无效消息并主动终止它（spike 30 轮被杀 10 次；调用链 `restoreFromSessionState →
  goToBackForwardItem → invalid message`）。`TabRestorePolicy`：活视图 `go(to:)` 回退项
  → 失败 URL 重载；`.interactionState` 只给"从未创建过 webview"的标签（与启动恢复同类）。
  渲染路径（Toolbar/安全弹层/桥的标签列表）一律读 `BrowserState.existingWebView`，碰
  `webView` 会懒建。遗留：恢复后前进列表留一张空白页（v0.9.20 ①-1）。
- **同一片段音频渲染必须合并（同键 in-flight）**：试听与导出会同时请求同一段 CAF，两路
  `AVAssetWriter` 写同一路径互相截断，导出报"timeline has no audio track"。现状
  `AudioFXRenderService` 是 actor + `inFlight[String: Task<URL?, Never>]`；**刚写完的 CAF
  立刻用 `AVURLAsset` 可能读到 0 轨道**——缓存命中前要轮询可读性（20×50ms），否则误判未命中
  再写一次。
- **新增设置字段一律 Optional + 手写 `decodeIfPresent`**：`AudioFXSettings`（EQ 频段/压缩器）、
  `ImageProFilter.enabled` 这类后加键若靠合成 Decodable，属性默认值不参与解码——旧工程整份
  解不开（v0.9.18 的 roto/矢量路径同款结论）。
- **跨节点网页高亮的锚点**：`PageHighlightAnchorCore` 用 quote+prefix/suffix 定位；边界节点
  start 用 `< base+length`、end 用 `<=`（起点写成 `<=` 会落到前一个节点末尾）。DOM 侧
  `dom-tools.js` 的 highlight 段包 `data-desire-hl-id`，页内右键菜单走 `desireHlAction`
  消息；E2E 必须等 didFinish 注入完成（约 1.2s）再加高亮。
- **XLSX 结构写回只 patch sheet XML**：合并单元格/冻结窗格/列宽行高/超链接按**物理行号**
  （`<row r>`）映射——按位置算会改到错误的行；Swift 里 `Result<_, String>` 不合法（String
  不是 Error），用专用错误类型；原地写前生成 `.bak`、写后 `unzip -t`。
- **DOCX 图片 textutil 两头都不带**（读和写）：显示/导出走"占位符替换 → `<img>` + 临时资源
  目录"；替换既有图片只动 media/rels/Content-Types（与 v0.9.18 的 PPTX 结论同款）。
- **DPP 解码两端一致**：`undo` 与 `run` 同规则字符串化（字符串/数组都接受）；JS 侧只对
  **非字符串**做 `JSON.stringify`（对已是字符串的再编码会让 Swift 解出带引号的字符串、
  整条动作丢失）。评估用例自设访问档、开新标签，别依赖别的套件留下的档位/选中页。
- **模型可见的工具回执也跟着 UI 语言**：`String(localized:)` 在 zh-Hans 实例上回中文
  （「已订阅…2 篇文章」），评估断言与假端点别只认英文（v0.9.19 的 E18 因此红了 2 条，
  见记忆 `agent-eval-locale`）。本地化闸门按占位符骨架匹配插值键（v0.9.19 F5）。
- **发版**：`release.sh` 只跑 harness / Rust / What's New；§4.2 的 190、agent-eval、发布包
  冒烟、perf-probe 是**手动闸门**，v0.9.19 调度前漏跑（事后补：190 191/191、发布包冒烟
  48/48、agent-eval 188/190），perf 未跑。另：规划稿的验收矩阵要对账 `tests/`——v0.9.19
  规划的 E77/E78/E22 扩展/`model-pin` 没交付。v0.9.20 的 H0/H7 把这两条收口（回执脚本 +
  验收欠账补齐）。

## v0.9.20 增补（2026-12-13）

- **测试必须全自动、发版只测改过的（用户 2026-12-13 明确，取代上文相关做法）**：
  ① 自动化路径里不许有任何步骤需要用户点「允许」（TCC 授权窗等）或守在窗口前——做不到
  的用别的方式实现，或从自动路径里删掉；不要再请用户点授权，也不要附"别锁屏/别动键鼠"
  这类前提。② 发版不每版重跑未修改功能的套件：自动闸门只有发布产物两项（Release 增量
  构建零警告 + Release 冒烟，`scripts/release-gates.sh <版本>` 默认，全自动），
  `check-gate-receipt.py` 只强制这两项；harness 由 `release.sh` 自带。190 全量 / agent-eval
  全量**不每版必跑**——功能项落地时跑一次自己的定向检查（`run-targeted.sh <区>` /
  `agent-eval --only E..`）并把数字记进规划稿即算数；改动落到共享路径（会话循环/审批与
  污点/WebView 容器/启动）才 `--only 190,agentEval` 追加。perf-probe 要前台，是手动项，
  不算发版前提。③ 已经绿过的阶段不为"确认"重跑：闸门失败先读日志修因，再 `--resume`
  只补未过的格。
- **闸门链"死在固定位置"先看脚本自己的退出码，别先找外部凶手**：`set -euo pipefail` 下
  `VAR=$(grep … | tail -1)` 的正则一旦对不上日志格式，grep 无匹配返回 1 → 赋值语句让整个
  脚本**静默退出**（EXIT trap 照跑、没有任何信号）。2026-12-13 闸门三次"死在 190 收尾"
  就是这个（190 的成绩行是 `execution E2E ALL PASS（191 项）`，不是 `N/N 通过`）；我误判成
  "被外部 SIGTERM 收割"，三轮从头重跑，每轮 190 其实都 191/191。规矩：提取成绩行的 grep
  一律 `|| true`；`bash -x` 尾部与 EXIT rc 先看，再谈别的。另：bash 的 EXIT trap 只有一个，
  后一个会替换前一个；trap 里调用的函数必须在装 trap **之前**定义（否则收尾半途中断、
  留下死锁）。
- **"新对话"清污点**：`AgentSessionStore.clear()` 收尾调 `clearTaint()`。此前 `clearTaint()`
  零调用点，跨回合污点（v0.9.15 ③-2）跨"新对话"存活——危险级工具在新会话里也多弹一次
  审批（agent-eval E21 排在读了跨源 iframe 的 E80 之后必挂 90s）。评估用例本身也要自开
  新会话，`run_case` 超时会点名卡住回合的审批工具。
- **封闭实例不弹系统授权窗**：`EventKitBridge.request` 在 `StorageRoot.isOverridden` 下对
  notDetermined 直接返回 `.suppressed`，不调 `requestFullAccess…`；190 的 MUSCLE4（提醒/日历
  读写 5 项）未授权时整块跳过（`env_guard` + `EnvSkip`），MUSCLE12 借不到前台同样跳过——
  这两类检查只在环境恰好具备时才有覆盖，是用户知情的取舍。
- **v0.9.20 回归入口**：`bash tests/run-targeted.sh iframe-tools image-stack pdf-security
  pptx-slides tab-restore-forward model-pin taint`；agent-eval `--only E77,E78,E79,E80,E81,E21`。

## 已知半成品 / 未支持完整的功能

修功能前先查此清单，避免重复踩坑或误判"这是新 bug"：

- **响应式模式**：核心可用（UA 切换+重载、拖把手、触摸模拟、**pixelRatio 模拟**——
  0.6.6 起 `ResponsiveModeApplier` 调 `PixelRatioOverride.apply`，此前"遗留"的说法已过时）。
  网络节流已由端上 Rust 本地代理实现（批 3a/3b）；旧的 `ResponsiveConfig.networkThrottle`
  / `ThrottlePreset` 已在 v0.8.91 删除，勿再在 WebKit 侧做假 UI。
- **快捷键设置页**已接线（2026-09）：单一共享实例挂在
  SystemState.keyboardShortcutStore；菜单命令（App/AppCommands.swift）
  与 ContentView 隐藏快捷键按钮全部从 Store 构造 .keyboardShortcut，
  设置页改键持久化、**下次启动生效**。勿尝试实时重绑：macOS 26 的
  SwiftUI Commands body 会随 Store 变化重算（已用日志实证），但
  keyEquivalent 变化和 .id() 结构重建都不会推给已安装的 NSMenu 条目。
  savePage 已接线（App/AppCommands.swift 的 File 菜单 + ⌘S）；⌘1-9 切标签和 Esc 保持硬编码。
- **BUG-K 优雅退出挂起**：已缓解（2026-09，0.1.1）：SIGTERM/SIGINT 现在
  由 AppDelegate 安装的 DispatchSource 接管并转 NSApp.terminate(nil)——
  走 applicationShouldTerminate → 会话 flush → 干净退出，与 Cmd+Q 同
  路径（旧默认处置是硬终止，WebKit 分线程拆除时竞态卡 exit）。
  **2026-12-05 第二种挂起（已修）**：有脏同步域时，从**主队列的块里**调
  `NSApp.terminate`（桥 `/app/quit`、信号源、更新后重启）必挂——`applicationShouldTerminate`
  返回 `.terminateLater`，等的是主线程上的补推任务和 5 秒兜底，而嵌套在主队列块里的
  `terminate:` 事件循环不调度主线程任务，日志停在 `applicationShouldTerminate:
  NSTerminateLater` 之后再无下文（栈：`terminate: → _shouldTerminate →
  nextEventMatchingMask`）。从事件循环顶层发起的 ⌘Q / Apple 事件没有这个问题。
  现状：这三处统一走 `AppDelegate.requestTerminate()`——先 `flushOnQuit` 再
  terminate；`SyncStore.quitFlushAttempted` 让一次退出只补推一轮，所以之后的
  `applicationShouldTerminate` 直接 `.terminateNow`。**刚登录的实例默认就是脏的**，
  经桥退出前不用先同步；探针四变体（不动远程 / 远程开着 / 先关再退 / SIGTERM）均
  0.5 秒内退出。判据：`/usr/bin/log show --predicate 'processID == <pid>'` 里有没有
  `NSTerminateLater` 之后的下文。
  applicationShouldTerminate 里加了 ShutdownDiagnostics（存活 URLSession
  任务/下载/Agent 循环状态的 fault 日志）；SIGTERM 压测 100 轮通过
  （结果见 0.1.1 提交）。若复发，对照 fault 日志排查。
- **会话恢复**已修复（2026-09）：SwiftUI 在 macOS 上不写 Saved
  Application State，带 UUID 的窗口永远不会被还原，"按窗口 UUID 恢复"
  的设计在还原侧断链（保存侧正常，退出时写 session-index + 各
  session-<uuid>.json）。现首窗口 UUID 全新时采纳 index 中最近的会话
  （ContentView 采用路径，Window 重新绑到该 identity）。
  已知边界：强杀进程（-9）后 index 是上次干净退出的，可能还原较旧的
  会话；正常 Cmd+Q 路径已实测还原。
- **下载**：暂停→秒恢复竞态已修复（2026-09：resume 先挂起意图，
  checkpoint 数据落地后由 storeResumeData 触发；数据为空
  （服务器不支持 Range）则删残件、复用原文件名重启，见
  DownloadStore.pendingResumeIDs）。无痕下载已隔离：DownloadItem.isPrivate
  行内可见但不写入共享历史（BrowserState.isIncognito 来源）。
  暂停行已能跨重启存活：HistoryItem.isPaused 持久化（2026-09 之前
  暂停行重启会变成假活行）；恢复无活动传输的行会自动从源 URL 重启。
- **中键**（关标签/开链接）已实现（2026-09）：关标签走
  TabMiddleClickMonitor（本地 NSEvent 监视器 + 胶囊帧注册表，闭包只捕获
  tab.id、关闭时实时查 index——勿改回捕获 index 快照，会在增删标签后
  失效）；开链接走注入的 middle-click.js（auxclick button==1）→
  middleClickLink 消息 → onOpenLinkInNewTab。
- **beforeunload 表单保护**已实现（2026-09）：本版 WebKit 对无用户手势
  的卸载**完全不派发** beforeunload（实测 sendBeacon 在 handler 内都不
  触发，原生 `runJavaScriptBeforeUnloadConfirmPanelWithMessage` 永远
  不会被调用），因此保护做在 decidePolicyFor 主框架导航决策点：
  合成派发页面的 beforeunload 监听器（WebView.beforeUnloadProbeJS），
  页面拒绝离开时弹 sheet（PendingBeforeUnload，可经桥
  `GET /beforeunload` / `POST /beforeunload/resolve` 程序化决策）。
  back/forward/reload 沿用"不拦截"既定策略不在此保护内。
- **多窗口 Agent 联动**：已实现（v0.8.52——listWindows/focusWindow/moveTabToWindow/organizeWindows + 桥；此前的"未实现"条目已过时）。
- **passkey**：需要 Apple 签发 private-key-credential entitlement，
  已申请流程见 docs/。
- **Keychain 域**：沙盒移除后 API key 需在设置里重新保存一次
  （容器 keychain → login keychain 的域切换，预期行为）。

## 架构决策（勿回退、勿重复踩坑）

- **新窗口必须分两类处理（OAuth 弹窗 vs 链接新标签）**（2026-10-20 crates.io 登录实测）：
  脚本文档开的窗口（`window.open`，`navigationType == .other` 或带显式尺寸）必须返回
  **真弹窗 webview**（`PopupWindowController`：拿 WebKit 给的 configuration 建
  WKWebView 放进独立窗口，opener/cookie/进程池自动接好；`window.close()` 经
  webViewDidClose 关窗）——很多 OAuth/SSO 回跳页靠 `window.opener.postMessage`
  交回授权码，**把它转成普通标签会让 opener 为 null，登录静默永远完不成**
  （crates.io "Log in with GitHub" 就是这么坏的：回跳页看着是空白，实际它什么都
  没做）。链接的 `target=_blank`（`.linkActivated`）仍转标签（别把普通新窗口
  变成弹窗，UX 倒退）。诊断手法：`/execute` 读 `window.opener` + 页面
  outerHTML（空文档 + URL 有值 = 弹窗被转标签的典型现场）。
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

## 发布流程（2026-10-21 定稿：CI 与本地同编译器，云端构建全绿才建 tag）

**关键事实**：GitHub 的 `xcode-27` 镜像里装着 **Xcode 27.1 (27A9275)**，与本机
完全一致（镜像另有 27.0/27.2 beta，工作流显式选 27.1）。因此本地"零警告"与 CI
结论一致，云端构建可以作为发布闸门。公开仓库 Actions 免费不计分钟。

**runner 一致性是硬要求（2026-12-08 用户当场纠正）**：双架构 clean Release
构建本来就要 **45–55 分钟，加测试总计 57–65 分钟**（成功基线：run #138 65m22s、
v0.9.1 run 47978392953 57m35s）。**不要因为"看着慢"取消运行，也不要切
`macos-latest`/`macos-26`**（SDK 不匹配，会在 macOS 27 API 上编译失败）。要取消或
换镜像，必须先对照历史时长并取得用户同意。排障只读 `gh run view --json`，
**不要管道 `gh run watch`**（退出码会丢）。

> **规划与验收的完整规范见 `docs/VERSION-PLANNING.md`**（本节只记发布流程的
> 操作事实与踩过的坑）。

**CI（ci.yml，push main 自动跑）**：Rust 质量门（fmt / clippy / 单测 / 空库迁移计数 /
DB 级 E2E）+ 镜像构建并试跑（不推送）+ arm64/x86_64 并行 clean Release
构建，**零警告闸门** + 版本核对 + x86 架构校验。作用 = 每次 push 就发现编译/警告
问题，而不是等到发版；失败会在 Actions 里附构建日志 artifact。
**clippy 只在 CI 跑**：release.yml 的 Rust 闸门只有 fmt/test/build，不含
`cargo clippy -D warnings`——v0.9.0 件 6 引入的 4 条 clippy 错误让 main 的 CI 红了
一整天，而 v0.9.1 发版照样全绿（2026-12-08 发现并修复，`ec021940`）。**带 Rust
改动的提交推送后必须扫 `gh run list` 确认 CI 绿**；本地提交前跑
`cargo fmt --check` + `cargo clippy --workspace --all-targets -- -D warnings` +
对应 crate 测试。

**Debug / Release 的结论必须分开写（2026-11-27 用户当场要求）**：
- E2E、桥探针、190 全量跑的是 **Debug** 构建；它们证明"应用行为"，不证明"发版构建"。
- Release 只在发版闸门单独跑一次 `xcodebuild -configuration Release … clean build`；
  Debug 零警告 **不等于** Release 零警告（`#if !DEBUG` 分支不编译）。
- 全量 190 要用**全新 `--data-dir`**：同一实例连续跑会被上一次的站点缩放/标签/
  阅读进度/审批等级污染基线（本版实测：重复跑出现 4 条假失败，换干净目录一次 ALL PASS）。
- 本机没有 Docker/container daemon 时，`docker/Dockerfile.api` 的改动只能算"未构建验证"，
  不能拿本地 Debug/Release 构建冒充镜像验证。CI 的 image job（v0.8.92）在 Docker Hub
  基础镜像上构建 api / migrate 两个镜像并试跑（api 镜像在空库上自迁移、migrate 镜像
  幂等复核）——镜像改动以它为准。

**本地验证矩阵（2026-12-05 用户再定调：按改动定向，不每次全量）**：迭代走
`bash tests/run-targeted.sh <area…>`——`tests/targeted.json` 是「改动面 → 检查」登记表
（`--list` 看全部），运行器起一个全新封闭实例（默认拉到前台：浏览器类检查在后台实例上
跑不了；跑完经桥退出并清理），只跑点名的检查，汇总里带每项耗时。每个修复 / 新功能落地时
把它的定向检查登记进去（`tests/check-targeted.py` 在 `tests/run.sh` 里校验引用）。
**每次发版** = `bash tests/run.sh` + `bash tests/run-targeted.sh release` + 按 CHANGELOG
验收项做桥/快照探针。**190 全量（`bash tests/run-targeted.sh full`，约 15 分钟）只在
用户点名、或改核心浏览/Agent 回合循环/会话恢复时跑**；只要某几块时用
`tests/execution-e2e.py --muscle 3,4`（`--section` 仍可按节跑）。套件的预算 5 项存在
测试时序不稳，已用最小假端点探针（460→warning；续跑→920/stopLevel=2/无 B-DONE）单独
证明预算逻辑正确。

**发版（release.yml，仅 workflow_dispatch）**：
1. `scripts/release.sh <版本号>`（约 30 秒返回）：冻结 CHANGELOG、同步
   website/pbxproj 版本号（幂等）、跑纯逻辑单测、提交推送、触发云端；之后开发继续。
   **发版前必须本地跑一次 `-configuration Release` 的 clean build 并零警告**
   （`xcodebuild … -configuration Release … clean build | grep -E "warning:"`）：
   Debug 不编译 `#if !DEBUG` 分支，v0.8.35 就因该分支里的
   `LSCopyDefaultHandlerForURLScheme` 废弃警告在云端闸门被拦下（本地 Debug 全绿）。
2. 云端用 **Xcode 27.1** 做双架构零警告构建 + 单测；**全部通过后才执行 publish**：
   用 GITHUB_TOKEN 在**本次已验证的 SHA** 上创建 tag 并上传资产——构建失败则
   **tag 与 Release 都不存在**（铁律：发版必须成功）。
3. publish job 幂等（Release 已存在则更新、资产 `--clobber` 逐个上传并重试、
   最后校验远端 size/sha256）；上传/网络失败只需 `gh run rerun <id> --failed`。
   **tag 由云端工作流创建（只存在于远端）**——本地看 tag 要 `git fetch --tags`
   （2026-10-28 用户惊过一次"没打 tag 就发版"；仓库已配 `fetch.tagOpt --tags`
   日常 fetch 自动带，勿再误判）。
4. 发版前自检：`scripts/release.sh <版本号> --build-only`（publish=false，只构建，
   不建 tag）；`scripts/release.sh --status` 看进度。
5. 产品页部署是手工步。

**不监听 tag push**：tag 只能由已验证的流水线创建，避免手工 tag 绕过闸门。

**失败语义**：
- 构建/单测失败 → 无 tag、无 Release；修好重跑同一命令（版本段已冻结、版本号幂等）。
- publish 阶段失败 → tag 已指向已验证 SHA；`gh run rerun <id> --failed` 补完。
- 调度若解析到更新的 main → 脚本会取消错位运行并报错，重跑即可。

**回退路径（镜像不可用时）**：若 `xcode-27` 预览镜像被撤或 Xcode 27.1 不在镜像里，
CI/release 会在"pinned Xcode missing"一步明确失败；此时退回**本地手动发布**：
本地双架构零警告构建 → 打包 → `gh workflow disable release.yml` → tag →
`gh release create`（不带资产）→ 逐个 `gh release upload --clobber` → digest 校验 →
非 DerivedData 路径启动冒烟。完整命令见 git 历史与 RELEASE-RETRO。

- **发版前把 `WhatsNewSheet.highlights` 刷成当版亮点**（0.8.26 装上后用户看到的还是 0.8.0 的内容——那个列表是写死的，标题却是动态版本号）。
**别绕的坑**：
- 发布构建前**冻结发布内容**（本次要发的提交里不得混入下一版开发）；调度后继续开发
  不受影响，因为云端 run 钉在调度时的 SHA。
- 多资产一次性 `gh release create` 会偶发 408——先建 Release 再逐个上传。
- 安装说明单一真相 = `scripts/install-note.template.md`；下载侧要求 `xattr -cr`。
- bash 3.2：`$var` 后紧跟全角字符要写 `${var}`。

## ImagePro 图片编辑器（v0.8.46 彻底重写）

旧图片编辑器（ImageEditorView/Document/LayerStore/LayersPanel 等）已整体删除，图片相关代码统一在
`apps/macos/Desire/Features/ImagePro/`（文件系统同步组自动纳入，无需改 pbxproj）。目标 = 轻量 Photoshop：
图层 / 选区 / 画笔 / 形状 / 文字 / 裁剪 / 调整 / 滤镜 / 历史，**AI 与人工共用一套命令**。

### 坐标系统（唯一真相）

三个空间，任何换算只能走 `ImageCanvasTransform`（Foundation/CoreGraphics，进 tests/run.sh）：
- **canvas**：画布容器坐标，左上原点、y 向下（= `ImageEventCatcher` 的 NSView bounds）；
- **display**：显示图像素（管线渲染结果，>4096 时可降采样）；
- **base**：底图像素——**编辑真正落笔的空间**（几何逆映射 + 降采样归一）。

铁律：
1. **工具状态一律存 base 像素**（画笔点/选框/套索/裁剪框/文字锚点），不要存画布坐标；
2. 事件入口只做一次换算 `basePixel(fromCanvas:)`，覆盖层只做 `canvasPoint(fromBasePixel:)`；
3. 线宽/半径/字号用 `baseLength(_:)`（画布点 → base 像素）；
4. 命令行 API 的坐标**也是图片像素**（与缩放/平移无关），AI 驱动因此确定性。

### 组件边界

- `ImageCanvasView`：手势 → 文档操作 + 覆盖层（蚂蚁线/套索/形状预览/裁剪框/画笔光标/文字卡）。
  画面通知只在**尺寸真的变化**时回调（`layout()` 每帧都跑，无条件 `recomputeFit` 会把 pan 打回中心 —— "拖动抖"根因）。
- `ImageEditorDocument`：图层账本 + 位图 + 选区 + 历史（一份历史 = 一次拖动/命令）；合成缓存按 revision。
- `ImageEditorRaster`：画笔（软边等距落章）/形状/文字/马赛克/选区蒙版/调节滤镜（复用 ImagePipelineRenderer），
  输入输出全部 base 像素。
- `ImageEditorSession`：文档 + 视口 + 工具设置；`ImageEditorSession.active` 是桥/Agent 的入口；
  `ImageEditorCommands` 是唯一命令实现（`POST /image/edit`、Agent 工具 `editImage`）。
- 旧编辑器拆出来的纯工具（ImageTransforms / ImageSelectionAdvanced / ImageEditPipelineCore /
  ImagePipelineRenderer / ImageBatchEdit* / ImageAICore / ImageEXIF / ImageWatermarkRenderer）仍保留在 ImagePro，
  Agent jobs 与批量编辑继续用它们。

### 实测踩点（改这块前先看）

- **SwiftUI 单键 keyboardShortcut 在 NSView 当第一响应者时可能不触发**（实测 "C" 无效）：单键工具/确认键
  一律在 `ImageEventCatcher.keyDown` 处理（`onKey`），⌘⏎ 走 `performKeyEquivalent`。
- **桥 `key` 参数不能走 `Self.string`**（会 trim 掉 Return/空格）：支持 `return/esc/space/tab/delete` 别名。
- **局部几何值不要被闭包捕获**（NSViewRepresentable 闭包是快照）：事件处理里用当前 @State 现算 transform。
- **验收必须搭桥走真实事件链**：`/editor/synthetic` 合成 NSEvent → 用 `catcherRect`（事件层窗口坐标矩形）
  换算窗口点；命令 API 再走 `/image/edit`。保存后读 PNG 像素断言（画笔 bbox/选区效果/裁剪尺寸）。
- **xcstrings 符号名冲突**：键 "Eyedropper"/"Lasso"/"Magic Wand" 会与 SF Symbol 生成符号撞车导致构建失败，
  改叫 "... Tool"。
- **窄工具轨里不要放 ColorPicker**（会撑爆成一块）；色板放工具选项栏。

## 端点扩展模式

新自动化能力 = AutomationServer.route 加 case + 一个 static 实现，
数据源用 `TabSessionCoordinator.shared.activeTabManager`（活动窗口）
或 `AgentScheduler.shared.deliveryTarget`（活 Agent 会话）/ 各 Store
的 `.live` 弱注册（如 DownloadStore.live）。读写分离：查询用新实例
读盘即可，写操作必须走 UI 持有的同一实例。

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

## VideoPro 合成与测试（v0.8.89 立，全部抽帧/最小宿主实证）

- **AVF 的 `setTransform(_:at:)` 是阶跃语义**（头文件原话："fixed transform … until the next
  time at which a transform is set"），**不会**在相邻设置点之间插值——线性动画用它纹丝不动
  （E2E 抽帧：位置 0→100 的片段在 0.75s/1.5s 读数都是 0）。相邻采样点之间必须
  `addTransformRamp(.init(timeRange:start:end:))`；opacity 同理只有坡（`addOpacityRamp`），
  坡段互不重叠。非线性缓动按 30fps 采样做分段线性；hold 在跳变帧前 1/600s 补一个采样点。
- **CGAffineTransform 组合语义别靠推理，两次推理全错**：本机探针
  `S(2).concat(T(10))` 把 (0,0) 映到 (10,0) ⇒ **`a.concatenating(b)` = 先 a 后 b**；
  `t.translatedBy/scaledBy/rotated` = 先做该操作再做 t。按执行顺序串管线要写
  `current.concatenating(op)`；写成 `op.concatenating(current)` 会让缩放绕左上角偏出半个画面。
  方向约定（头文件 + 抽帧）：合成原点在左上，positionX 正=右、positionY 正=下、rotation 正=顺时针。
- **SwiftUI 宿主里 `makeBackingLayer` 返回 AVPlayerLayer 必须配 `wantsLayer = true`**：
  不显式置位则视图从不变成 layer-backed、`self.layer` 恒 nil、播放层挂不上——预览恒黑
  （HEAD 即如此，最小宿主 3 复现、宿主 4 加一行即愈）。媒体查看器的同款写法一直带着这一行。
  **预览黑别先怪截图**：最小宿主证明 `screencapture -R` 能拍到 AVPlayerLayer 画面。
- **像素断言的取样纪律**：一条素材只验一种动画（位置 + 淡出叠在一起，后半段红块淡到阈值以下
  会读成"没动"）；方向类断言要非对称素材（左红右蓝转 90° 看哪半在上）；细笔画文字别用 8×
  缩图（会被平均成黑，用 2×）；文字小视频自带 0.2s 烘焙淡入淡出，取样避开两端。
- **调色走自定义合成器，只在"有调色"时启用**（v0.8.89 spike + 实现实证）：`AVVideoComposition.Configuration`
  的 `customVideoCompositorClass` 在 AVAssetExportSession 与 AVPlayer 两条路径都能跑（最小宿主
  先验）；指令协议 `AVVideoCompositionInstructionProtocol` 的要求只有 `timeRange /
  enablePostProcessing / containsTweening / requiredSourceTrackIDs / passthroughTrackID`——
  **图层数据要自己带在指令对象里**（协议不含 layerInstructions）。未调色工程继续走内置合成器
  （零回归），有调色才切 CI，图层采样与内置路径共用 `layerSamples`。
- **色彩矩阵两条路径必须显式对齐**：合成 `Configuration` 要声明 `colorPrimaries /
  colorTransferFunction / colorYCbCrMatrix = ITU-R 709`。内置合成器对单层满帧有 **passthrough
  优化**（YUV 字节不改、只改标签），CI 合成器则真做 YUV→RGB→YUV 转换——**未打标签的 SD 素材**
  在两条路径下饱和色差约 7/255（E2E identity-LUT 对照逮到）；fixture 一律显式打
  `-colorspace bt709 -color_primaries bt709 -color_trc bt709` 后两条路径差降到 1/255。
  改色彩相关代码前先看 E2E 的 `identity LUT 差异` 与 `预览抽帧 vs 导出抽帧` 两个数。
- **`.cube` 解析两个坑**：① 顶点顺序**红最快**（与 CIColorCube 的 `cubeData` 一致，E2E 用
  非对称 R↔B 交换 LUT 验过）；② 拆行内注释不能丢掉空子序列——`split(separator: "#")` 默认
  `omittingEmptySubsequences: true`，整行 `# comment` 会把注释正文当成数据行（harness 逮到过）。
  LUT 数据按 sRGB（伽马）空间查表（`CIColorCube` 的 `inputColorSpace`），非 0…1 输入域先折算。
- **ProRes 小视频别用 requestMediaDataWhenReady 回调泵**（v0.8.89，最小探针实证）：回调模式下
  ProRes 4444 XQ 写到第 4 帧左右 append 返回 false（AVFoundation −11800 / OSStatus −16364），
  同一写入参数换成 `while input.isReadyForMoreMediaData { append }` 的轮询泵 48 帧完好——
  回调时机由 AVF 掌控，会把 encoder 的短暂"未就绪"当永久失败。且**重试要收进单飞任务内部**
  （两个调用者各自重试 = 两个 writer 写同一个 .partial，第二个从第 9 帧起连续失败）。
- **文字烧录的两个"看起来好了"的坑（v0.8.89 标题设计器）**：
  ① **CGContext 位图信息必须匹配像素格式**：往 `kCVPixelFormatType_32BGRA` 缓冲里画
  文字，`bitmapInfo` 必须是 `premultipliedFirst | byteOrder32Little`（内存里才是 BGRA）；
  写成 `premultipliedLast`（RGBA 布局）会**红蓝互换**——白字完全看不出来，彩色标题
  一上就暴雷（E2E 抽帧：红字导出成蓝字、蓝底变红底）。旧文字渲染一直白字，这 bug
  藏了多版。
  ② **ProRes 小视频生成偶发失败会静默毁掉导出**：`AVAssetWriterInputPixelBufferAdaptor.pixelBufferPool`
  在并发编码压力下偶发为 nil，旧代码把它当"结束"→ 写 0 帧 → `finishWriting` 失败
  （status=3）→ 文字层不进合成 → **空合成** → 导出被 -11838「不支持对此媒体执行该操作」
  拒绝（诊断：`videopro export rejected: … tracks=[] compDuration=0`）。现在的三道防线：
  池为 nil 时手动 `CVPixelBufferCreate`、连续分配失败才放弃、生成器串行化（`AsyncGate`）
  + 单次重试 + 导出前空合成明确报错（`MediaEditError.compositionEmpty`，绝不静默出黑片）。
  导出失败的 fault 日志会打每个轨道/段落的形态——`tracks=[]` 就是素材层没进合成。
- **音频混音：插入/音量坡只遍历"本轨片段"，sidechain 才用全工程**（v0.8.89，lldb 实证）：
  多音频轨时把"全工程音频片段"误当插入循环的遍历源，会让每条轨都把别人的片段再插一遍——
  同一 `AVMutableAudioMixInputParameters` 收到**重叠音量坡**，AVFoundation 抛
  `NSInvalidArgumentException`（"The timeRange of a ramp must not overlap the timeRange of an
  existing ramp"），沿 async 帧上行把**主 actor 变僵尸**（桥无响应、主线程空闲在 runloop、
  无崩溃报告）。诊断：lldb 断 `objc_exception_throw` → `po $x0` 直接给出 reason；
  breakpoint 要在触发前设好、用后台脚本注入复现命令。另外**音量坡要钳到合成轨的实际时域**
  并插值端点（素材比片段短 25ms 也会越界）。插入/坡只遍历本轨；闪避 sidechain 用全工程。
- **两个"新动作/新文案"会踩的检查器约束**（v0.8.89）：① 工具描述里的 `Actions:` 列表
  **不能出现双引号**——`video-pro-actions.py` 的正则截到第一个 `"` 为止，后面的动作全被判
  "缺失"（写 `'MM:SS name'` 用单引号）；② 新文案键**不能只差省略号**——"Rename Marker" 与
  "Rename Marker…" 生成同一个符号，String Catalog 编译直接失败（复用既有 "Rename…"）。
  同类：键与既有键仅大小写不同也会撞符号（"None"/"none"）。
- **代理只走预览，导出永远用原片**（v0.8.89）：`buildComposition(proxyMap:)` 的映射
  只由 `rebuildPreview` 传入，导出/抽帧/editTimeline 一律空映射。代理集合任何变化
  （就绪/移除/清空）都要发 `videoProProxyChanged` 通知——它驱动预览重建，否则会一直
  用旧素材（删了代理还在用代理文件）。代理 manifest 用源 mtime+大小判失效（源被替换
  必须重生成）；生成进 JobStore，别让 >1080p 素材静默拖慢预览。
- **AVAssetWriter 自定义编码的两条硬约束**（v0.8.89，lldb/实测）：① Reader 的采样缓冲
  **不能直接 append** 到带压缩输出的 Writer 输入——48 帧全部 append 成功、writer 停在
  `.writing`、`finishWriting` 永不返回（0 字节产物）。必须走 `AVAssetWriterInputPixelBufferAdaptor`
  取 `CMSampleBufferGetImageBuffer` 追加（官方 AVReaderWriter 路径），收尾把 finishWriting
  派到主队列。② **哨兵值 0（不定码率）不能被折算函数钳成下限**——ProRes 收到
  `AVVideoAverageBitRateKey` 直接抛 NSInvalidArgumentException（主 actor 僵尸），
  `clamped()` 要原样透传 0、引擎里 ProRes 不设码率。码率验收要用够长的素材（2 秒测试图案
  VT 只给 3.6Mbps，6 秒才收敛到 7.8Mbps）。
- **评估新增"会改状态"的工具必须同步审批白名单**（v0.8.89 E56 实测）：`install_profile`
  的 allow 列表漏了 `editVideoPro`，工具回执变成 `[User denied this action (editVideoPro).]`、
  回合随即卡在等待——新增工具用例前先把它加进列表。另：**视频/编辑器端点也需要实例被激活**
  （`/new-tab` 非激活会挂住）；已有编辑器会话时命令面（/video/edit）可离线用，所以评估的
  `ensure_video_editor` 先查会话、没有才激活开标签。激活 / 退出 / 强杀一律走
  `tests/e2e_guard.py`（v0.8.92 件 6：只认开发实例、按 bundle 路径激活、桥退出、重启必带
  `--data-dir`；`tests/check-instance-targeting.py` 盯着不许按应用名字寻址）——安装版与
  开发版同名，按名字会点到安装版。锁屏时（`CGSSessionScreenIsLocked=1`）任何激活都不会成功：先解锁再跑 GUI 类评估。
- **封闭实例会经 AppKit 的窗口位置自动保存写进真实偏好**（2026-11-30 偏好指纹核对逮到）：
  SwiftUI Window 场景的 `frameAutosaveName` 走 `UserDefaults.standard`，绕过 `AppPrefs` 隔离域，
  实例把自己居中的 900×632 覆盖进用户的 `NSWindow Frame main-AppWindow-1`。已在
  `WindowChromeGuard` 封闭模式下清空自动保存名（KVO 兜底），Agent 浮窗/白板面板同禁。
  独立 bundle id 的 SwiftUI 探针对照：不清名 → 启动即落盘；清名 → 域里没有这个键。
  **指纹核对仍要每次做**——它是唯一能发现这类"绕过应用层隔离"写入的探针。
- **工程画布的三条语义（v0.8.90 批 1，E2E canvas 节守着）**：① `Project.canvas == nil`
  = 自动 = 按首段视频素材（旧工程缺键解码为 nil，**导出字节不变**）；新工程首次插入
  视频时采纳素材的**显示画幅**（`preferredTransform` 90°/270° 换向）与归档帧率
  （23.976→24、29.97→30），判定在纯函数 `canvasToAdopt`（已含视频片段的旧工程永不改
  画幅）。② 导出预设 `height` 是**短边**目标、只缩不放——竖屏 1080×1920 配 1080p 预设
  就是它自己，4K 画布配 1080p 才缩成 1920×1080；自动画布沿用"按高度缩放"旧行为。
  ③ 渲染尺寸分两层：`baseRenderSize`（画布/自然尺寸）决定关键帧 position 的像素语义，
  实际 `renderSize`（预览短边封顶 1080、导出按预设缩放）不同时位移**等比换算**
  （`positionScale = renderSize.width / base.width`）——否则 4K 画布预览里位移只有导出
  的一半。画布工程导出**总是** set videoComposition（尺寸/帧率/背景色由它承载）；
  自定义合成器不读 `config.backgroundColor`，底色走 `GradedCompositionInstruction.background`。
- **评估里的视频用例有三条独立于产品的坑（2026-11-30 E56–E59 首次实跑才暴露）**：
  ① agent-eval 的 `check(name, cond, detail)` 现已收第三参（失败现场值）——此前四例
  全在 TypeError 上"假失败"，**从未真跑过**；② `/agent/messages` 只回 `suffix(12)`，
  一回合 10+ 条工具消息就把 user 挤出窗口，`last_exchange` 会 StopIteration——视频用例
  用 `last_assistant()`；③ fixture 里按"最后一条工具消息"找 state 会拿到关键帧回执
  → `first_clip` 空 id → 后续关键帧全 Error：`last_state()` 要往前找带 `clips` 的 JSON。
  排障开关：`EVAL_TRACE=1` 打印空消息异常的栈，`EVAL_KEEP=1` 保留 fixture 目录看产物
  （E57 的 64 就是 `vv_mean` 已是逐字节均值又 `/3` 的评估口径错，产物本身 192）。
- **裁切必须由合成器真裁，光靠位移藏不住**（v0.8.90 批 1 构图，E2E 两次红才对）：内置
  合成器用 `AVVideoCompositionLayerInstruction.Configuration.setCropRectangle(_:at:)`（Configuration
  API 里存在、`cropRectangle` 属性不存在），CI 合成器用 `cropped(to:)`。两条路径的坐标语义
  **不同**：内置的裁切矩形**不搬原点**（裁完仍在源坐标系里），变换要按"裁切矩形中心"平移
  （`layerSamples(sourceCenter:)`）；CI 路径裁完自己把原点归零，按有效尺寸居中即可，且 AVF
  的左上原点矩形要翻到 CI 空间（`y = extent.height - y - h`）。E2E 用左红右蓝 + 白方块素材
  分别验左右/上下裁切。另：**镜像字段必须是 Optional**——非可选 Bool 即使有默认值，合成的
  Codable 也会让缺键的旧工程解码失败（harness 的"旧工程缺键解码"用例当场拦下）。
- **Core Image 混合滤镜在线性工作空间里算，E2E 别断言伽马公式**（v0.8.90 批 1 混合）：最小
  宿主探针实测 `add(128, 蓝) = (192,192,255)`、`hardLight` 不是"不变"、709 标记视频乘法后蓝通道
  144 vs normal 128——同一算式在 `CIColor` 固体图与像素缓冲上还差 7/255。断言写**关系**（乘法把
  零通道乘没、滤色/加法提亮并保住纯色、叠加族保持底色色相、留边始终是底色）。另：基类
  `CIFilter` 没有类型化的 `inputImage/backgroundImage`（只在各具体滤镜协议上），KVC 的背景键
  没有公开常量，字面是 `"inputBackgroundImage"`。
- **图片片段的三条**（v0.8.90 批 1）：① 静帧小视频的缓存文件**扩展名必须是 AVURLAsset 认识的
  容器**（.mov）——自定义后缀（.clip）写完 72 帧、合成却 `tracks=[]`、导出 -11841；② 文字与图片
  共用 `writeClipVideo`（轮询泵 + 原子改名），不透明图用 H.264、带 alpha 的用 ProRes 4444；
  ③ ffmpeg `drawbox` **不写 alpha**（方块处 alpha=0），真透明底 + 不透明白块要用
  `[0][1]overlay=` 合成。新字段一律 Optional（`isStill`/`blend`/`flip*`）：Clip 没有
  自定义解码器，非可选新键会让旧工程解码失败。
- **转场类型不能经 `upsertClip` 写到右片段**（v0.8.90 批 2，E2E 八种转场全渲染成溶解才
  发现）：交叠一旦形成，右片段与左片段重叠，`upsertClip`/`updateClip` 的冲突检查会把它
  拒掉——用 `TimelineCore.setIncomingTransition` 直写数组。另：擦除转场在内置合成器是
  `addCropRectangleRamp`（采样要 30fps 加密，只在起/中/终点采样会变成两跳），CI 路径按采样
  插值；闪黑/闪白的底色是**指令级**的（`instructionConfig.backgroundColor` /
  `GradedCompositionInstruction.background`），转场终点必须是指令边界。E2E 的取样别把
  "导出一次多时刻取样"写成每个时刻都重新导出再取名（dip 三值错位就是这么来的）。
- **LUFS 的四条**（v0.8.90 批 2）：① 48 kHz 的 K 加权系数**直接用 BS.1770 表**——RBJ 设计
  公式在 997 Hz 处差 0.26 dB（探针实测），只给其他采样率兜底；标准校准信号（立体声
  997 Hz@−23 dBFS 峰）必须回到 −23 LUFS ±0.1。② 相对门限是 `L + (−10)`，写成 `L − (−10)`
  就一个块都过不了（gatedBlocks=0 但响度看着还对——静默的错）。③ 真峰值要 **4× 过采样
  滤波**（windowed-sinc），Catmull-Rom 对 3 样本/周期的正弦只能回到采样峰值；④ E2E 的
  ffmpeg `ebur128` 解析取**最后一个** `I:`/`Peak:`——逐帧行里门限前是 −70。别对 fixture
  电平想当然：quiet.m4a 是 volume=2.0（≈−15.7 LUFS），不是 0.1。
- **倒放的两遍**：`AVAssetExportSession(AppleProRes422LPCM)` 转全帧内中间文件 → `AVAssetReader
  ` 顺序读压缩采样 → 倒序、`CMSampleBufferCreateCopyWithNewTiming` 重排时间戳 → 直通
  （`outputSettings: nil`）写 .mov。H.264 的 P/B 帧依赖前帧，倒着写必花屏，所以中间文件
  必须是帧内编码；≤30s 的上限来自中间文件与内存里的采样量。
- **视频片段的伴音曾经从未进过合成**（2026-12-01 做分段导出时发现：所有视频导出都没有
  音轨）。合成只插音频轨片段；视频片段的 `volume`/淡变一直是对空轨调坡。修法：视频分支
  里从**原片**取音轨、一片段一条混音轨、复用同一个 `audioGain`。两个配套坑：
  ① **同一文件的音视频必须来自同一个 AVAsset 实例**——同一 URL 开两个实例各取一条轨插进
  同一个合成报 -12780（最小宿主实证），无代理时复用视频那个实例，有代理时音频走原片；
  ② **泵里 append 之后别 `CMSampleBufferInvalidate`**：有音频输入时编码器仍在用的像素
  缓冲被回收，写入器两个输入一起不再就绪、导出挂死（最小宿主 61/72 帧卡死，去掉即过）。
  这条路径（预设导出 + 真实音轨）此前从未被跑过——视频工程都没音轨、音频工程走
  AVAssetExportSession。泵现在有 30s 无进展保险（日志 `pump stalled`）。
- **配方/转场类"改设置"的操作别走 `upsertClip`**：交叠形成后右片段与左片段重叠会被当冲突
  拒绝，`TimelineCore.applying(recipe)` 与 `setIncomingTransition` 都直写数组；配方幂等靠
  "只给尚无样式的文字片段套标题 + 只给相邻（不交叠）片段加转场"。
- **响度的口径必须和导出一致：48 kHz 立体声**（2026-12-01 E63/E65 连偏两次才对上）：
  BS.1770 下两个全幅通道比单声道多 3.01 LU——导出引擎把单声道混成立体声、测量却按源的
  单声道读，归一化就偏 3 dB；音频预设原来走 AVAssetExportSession（保留单声道）又与视频
  导出差 3 dB。现在：音频预设也走写入引擎（纯音频泵），`AudioLoudness.read` 强制 2ch。
  三个配套坑：① 纯音频泵**以"读到末尾"退出**——写入器背压时 `isReadyForMoreMediaData`
  暂为 false，据此收尾会把 6s 混音截成 2s；② `reader.status` 在读到末尾的瞬间可能仍是
  `.reading`，别拿它当判据；③ `audioRamps` 的增益上限 16× 会把 −45 LUFS 归一到 −18
  （要 27 dB）硬截在 −20.7，现 64×，回执 `gainCapped` 说明。
- **转场只在同轨相邻片段之间成立**：另一条视频轨上交叠的片段是叠层（logo/贴纸），按交叠
  时长淡入会让 logo 前 3 秒都是半透明（E61 抓到）。`buildVideoConfiguration` 的 incoming/
  outgoing 表按**工程轨 id** 判定（`videoClips` 元组带 trackID）。
- `/videopro/diag` 只认 **GET**（POST 回 unknown route）；压测脚本 `tests/videopro-soak.py`
  （4K HEVC ×3 + 关键帧 + 调色 + 转场，循环播放、每 15s 采样；Debug 3 分钟：footprint
  257→125MB 无增长、构建 ≤4.9ms、代理预览 1920×1080；丢帧字段 AVF 常常不落，别拿 null
  当 0）。
- **MP4/MOV 章节轨做不出来，别再 spike**（2026-12-01）：`AVAssetWriter` 没有章节 API，
  `chapterMetadataGroups` 在 `AVMovie` 上只读、`AVMutableMovie` 也没有 setter；QuickTime 章节
  本质是 `tref chap` 文本轨，公开 API 构造不出来。交付用 SRT/VTT sidecar（`exportsubtitles`）
  + 按标记编号分段（`exportsegments`）。`editTimeline` 的产物按工具设计落 `~/Downloads`
  （评估 E66 用完即删——别让它留在用户目录里）。

## v0.8.91 实施沉淀（2026-12-04）

- **`addTab(url: "desire://…")` 只建标签、不开内页**：内页必须经 `InternalPages.open` /
  `openAnywhere` 路由（桥 `/new-tab` 也是加完标签再 open）。讲解视频「在 VideoPro 里
  打开」自件 12 起就是这么坏的——没开编辑器时静默等满 6 秒什么都不发生（E70 首跑抓到）。
  开内页一律 `InternalPages.openAnywhere(destination)`。
- **提交前对"暂存树"单独跑一遍**（件 15 的教训）：按内容拆分暂存时，件 10 的一处测试期望
  混进了件 15 的提交——工作区里 harness 是绿的，HEAD 单独跑是红的。流程：
  `git write-tree` → `git commit-tree` → worktree 里 checkout → 干净构建 + harness，
  绿了再 `git commit`（提交前再核一次 `write-tree` 没变）。
- **锁屏 = 什么都激活不了**：`open -a`、`NSRunningApplication.activate`、`tell app … to
  activate` 全部无效，`/state.isActive` 恒 false。排查先查
  `ioreg -n Root -d1 -a | grep -A1 IOConsoleLocked`（`<true/>` 即锁屏），再看用户输入空闲
  `ioreg -c IOHIDSystem | awk '/HIDIdleTime/'`（纳秒）——别把它误诊成"用户在用别的应用"。
  可行的激活姿势 = ZCode 先到前台（它是发起方）→ `open -a <开发实例路径>`。
- **能不依赖前台的验证就别依赖前台**：确认框这类 UI 留"桥能看、桥能答"的口子
  （`GET /image/large/pending` / `POST /image/large/answer`）；sheet 用 `beginSheetModal`
  （主线程不进模态循环，桥照常可用），不要 `runModal`。
- **测试断言别绑死环境**（本版四连踩）：① 路径两侧都取 realpath（`/tmp`→`/private/tmp`、
  `/var`→`/private/var`）；② 文案随系统语言变——按注入的标记（页面标题）认，别按英文原文；
  ③ 浮点回读别用精确相等（1920×0.03 回读是 57.599999999999994）；④ `/video/state` 的片段
  数组在顶层 `clips`，`tracks[i].clips` 只是条数。
- **系统剪贴板是用户的**：自动化要往里放图，用 `tools/pbkit.swift`（备份 → 写入 → 测完只在
  "剪贴板还是我们写的那份"时才还原 → 比指纹；任一类型读不出就不动剪贴板）。
  `tests/capture-e2e.py` 的 ball 节是范例。
- **截图目录默认是 `~/Pictures`**，隔离实例也往里写。菜单/悬浮球路径的整页截图用例前，
  先把隔离域的 `desire.screenshotFolder.path` 指到 /tmp——`--fresh` 会清掉它，所以顺序是：
  `--fresh` 起 → `POST /app/quit` → `defaults write me.siwi.Desire.automation
  desire.screenshotFolder.path -string /tmp/…` → 带同一个 dataDir 再起。
- **ImagePro 大图护栏**：判定在 `LargeImagePolicy`（纯逻辑进 harness；>100MP 先确认、
  >250MP 只给缩小副本；预计常驻 = 像素×4B×图层数×11 份），`LargeImageGuard` 读文件头、
  弹 sheet、走 ImageIO 缩略图路径做降采样解码。打开 / 置入 / 新建画布都过它；
  `ImageEditorSession.makeNewDocument` 是等得出结果的版本，命令入口用它。分块渲染 spike
  的结论是**不集成**（数字见 `docs/ROADMAP-0.8.91-PLAN.md` 实施记录）。
- **CoreGraphics 的两个测量陷阱**（spike 实测）：位图上下文会推迟光栅化，不 `flush()` 量到
  的只是命令记录；`makeImage()` 出来的图不急着拷——两次快照后 RSS 没动，要独立副本得自己
  画进一块新位图。
- **右键菜单的决定放在派发路径末尾，页面处理过的不接管**（件 5 回归，190 套件抓到）：
  件 5 让"页面空白处"也弹宿主菜单，但监听挂在 document 的**捕获阶段**——排在页面自己的
  `contextmenu` 处理器前面，页面调了 `preventDefault` 也被压过。Agent 的 `rightClick` 走
  真实事件链（`isTrusted`），190 的 fixture 明明自己处理了，宿主菜单照样弹出：
  `NSMenu.popUp` 是模态跟踪，主队列停摆，桥失联 7 分钟直到进程被杀。现状
  （`UserScripts/context-menu.js`）：window 捕获阶段只"上膛"——派发途中新增的冒泡监听在
  同一目标的同一阶段不触发、下一阶段才触发，所以它排在页面所有监听之后（含 window 上
  晚注册的）；`defaultPrevented` / `stopPropagation` = 页面自己管菜单。脚本合成的事件
  （`isTrusted=false`）只上报不拦，宿主也只拿它做干跑记录、不弹菜单。
  **排查手法**：主线程无响应时先找应用自己的停滞采样
  `<dataDir>/health/stall-*.txt`（看门狗 13 秒就落一份，栈底直接写着卡在哪）。
- **"发送到白板"的目标规则只有一条**：`AgentScheduler.shared.deliveryTarget?.conversationId`。
  `WhiteboardStore` 的 `conversationID: nil` 不是"当前会话"，是兜底的 `__default` 板——有
  活跃会话时白板面板显示的是会话板，追加进去的东西用户看不见。素材互通（件 10）第一版
  就踩在这里，E70 单跑还测不出（新实例没有活跃会话，两边都落 `__default`）——**凡是
  "当前会话的 X"，用例要先造出一个活跃会话再断言**（`/agent/new` 之后 `conversationId`
  仍是 nil，跑完一个回合才有）。
- **UI 读挂起标签的 URL 先看 `hasLiveWebView`**：鼠标悬到刚恢复的懒建标签上，悬停预览
  直接读 `tab.browser.webView` 会把 webview 建出来（perf-probe 的"懒建意外建 1"——光标
  正好停在恢复后的标签栏上）。写法统一成
  `hasLiveWebView ? (webView.url?.absoluteString ?? urlString) : urlString`。
- **封闭实例的下载目录跟随 `--data-dir`（`StorageRoot.downloadsDirectory`）**：此前"保存到
  下载"是封闭模式唯一漏掉的旁路——下载、整页截图、GIF、讲解视频、白板导出、研究简报全
  都写进用户真实的 `~/Downloads`（两天里测试在那里留了 7 个文件夹、4 个文件），而且
  **无人值守时首次访问会卡在系统的"访问下载文件夹"授权窗上**：adhoc 开发构建每次重签
  都是新的 TCC 身份，窗口没人点，WebKit 下载回调里的 sandbox extension 签发就停在内核
  （栈底 `__mac_syscall` ← `_sandbox_extension_issue` ← `download(_:decideDestinationUsing:)`），
  桥失联。190 套件两次"崩溃"都是它，不是代码。诊断链：`sample` 看主线程栈 →
  `/usr/bin/log show --predicate 'subsystem == "com.apple.TCC"'` 里找 `AUTHREQ_RESULT`（用户
  点允许的那一刻才出现）→ 用户回来后 `muscle-dl.txt` 当场落盘。独立探针：对
  `/private/tmp/x` 与 `~/Downloads/x` 各签一次 `sandbox_extension_issue_file`，前者 0.04ms、
  后者挂住。现状：39 处调用点（29 个文件）统一走 `StorageRoot.downloadsDirectory`（可选）/
  `requiredDownloadsDirectory`（非可选），桥 `/state.downloads` 报同一个目录——**套件里别再
  写死 `~/Downloads`**。同类漏网一起收掉：批量下载的根目录曾在 7 处用字符串拼 `"~/Downloads"`
  （现在 `BatchMediaPreferences.resolvedBaseDirectory`）；评估集导出写死了
  `~/Documents/DesireAgent`——"文稿"同样是受保护目录，190 的 MUSCLE33 步不带 path 调
  `/agent/eval-export`，下一个卡住的就是它（现在 `EvalExporter.defaultDirectory` = Agent 工作目录）。
  **新增"保存到某处"的功能时先问：封闭模式下它落哪。**
- **评估用例里写死的用户路径一律跟着实例走**（agent-eval E23/E26/E27 是存量，封闭闸门
  强制之后从没跑过）：转存文件查 `/state.agentWorkspace`/tool-results，会话与缓存查
  `STORAGE_DIR`（main() 已按 dataDir 重定向）。E27 开头的 `os.remove(cache_path)` 在老写法
  下删的是**用户真实的翻译缓存**。另：**访问等级是共享状态**——190 开头的
  `/access full` 不恢复会留在隔离偏好域里，E69 的工作区闸门就变成"不是图片文件"；
  190 收尾恢复原值，E69 自己也钉前提（完全访问就临时降档、结束恢复）。

## 端上 Rust 扩展（crates/ext + crates/tools，2026-12-06 起）

设计与实施记录见 `docs/RUST-TOOLS-DESIGN.md`。要点：

- **一个二进制** `desire-tools` 随包进 `Contents/MacOS/`；源码在 `crates/ext/*`（每个扩展
  一个库 crate）+ `crates/tools`（薄宿主：协议、注册表、超时、看门狗，不含功能代码）。
  加能力 = 新建一个 crate 实现 `Extension`（`spec()` 自述 + `call()`）+ 在宿主
  `registry()` 加一行；协议只增不改（`PROTOCOL = 1`），Swift 侧靠 `info` 握手发现能力。
- **构建**：Xcode 的 `Build Rust sidecar` 脚本阶段调 `scripts/build-sidecar.sh`——按
  `$ARCHS` 编译、thin LTO + 单 codegen unit + `opt-level=s`、裁符号、lipo、拷贝、用
  `EXPANDED_CODE_SIGN_IDENTITY` 签一次。为此工程把 `ENABLE_USER_SCRIPT_SANDBOXING`
  改成了 **NO**（cargo 要写 `~/.cargo`、首次构建要联网）；**App Sandbox 仍是 NO，
  勿混为一谈**。本机需要 cargo（`~/.cargo/bin`）；本机 Release 只出 arm64（工程默认），
  x86_64 切片由 CI 的 `ARCHS=x86_64` 作业验证，与 app 本身同口径。
- **调用**：Swift 侧 `SidecarClient`（`Features/Agent/`）按 stdin 一行 JSON 请求、stdout
  一行一条消息（`type == "result"` 收尾）读结果；不可用/协议不符/超时一律回退到原
  Swift 路径——辅助程序坏了只影响"快与好"，不让功能不可用。桥端点
  `GET /sidecar/info`、`POST /sidecar/run`、`POST /sidecar/override`（测试用）。
- **当前扩展**：`ping`（握手）、`fetch`（静态取页 + 正文抽取，`readURL` 先走它，正文
  过短或页面已开时回退离屏 webview）、`document`（xlsx/xlsb/xls/ods、docx、pptx、
  csv/tsv 取文；docx 标题/表格/批注、pptx 备注按 rels 映射）。
- **体积**（实测 aarch64）：默认 release 10.3MB → 裁符号 9.3MB → LTO + `opt-level=s`
  7.9MB（gzip 3.1MB）。二进制不变时差量成本为零；CI 构建日志会打印它的 sha256。
- **验证**：`cargo fmt --check`、`cargo clippy -p desire-ext -p desire-tools -p
  desire-ext-fetch -p desire-ext-extract --all-targets -- -D warnings`、`cargo test`
  同名四个包；`bash tests/run-targeted.sh --no-activate sidecar`（23 项，不占前台）。
- **Rust 代码不进 app target** 的老规矩不变（进包的只有构建产物）。

### 批 2/3 补充（2026-12-06）

- **`run` 监督器**：`runCommand` 与后台命令优先走它——独立进程组（超时/取消
  TERM→1s→KILL 整组，孙进程不漏）、头尾各 64KB 输出、rusage；可选 Seatbelt
  （AI → System Access → Command Sandbox：off / 只读 / 工作区可写，默认 off；
  沙箱不可用会明确失败，不静默降级）。宿主被 SIGTERM/SIGINT 时把信号转发给子进程组。
- **流式事件与服务模式**：`Extension::call_streaming` + `EventSink`，stdout 可带
  `{"type":"event","event":"output",…}` 行；`Spec.mode = service` 的扩展（`proxy`）
  走 `Context.control`（stdin 后续行转发，EOF = 关闭），不受一次性看门狗约束。
  后台命令靠它把**全量输出**写进作业日志（`DESIRE_JOB_ID`/`DESIRE_LOG_FILE` 经 `env` 传）。
- **本地代理（批 3a）**：`proxy` 服务只绑 127.0.0.1 随机端口，CONNECT 隧道与明文
  HTTP 都按字节节流（令牌桶 + 延迟/抖动）、按主机阻断/放行、按 host 记账；用户自己的
  HTTP/SOCKS5 代理作为上游。入口：响应式栏"网络条件"（Off / Slow 3G / Fast 3G /
  Wi-Fi / 自定义…）与桥 `GET|POST /proxy/local`。**回环/内网地址不走
  `proxyConfigurations`**（WebKit 行为），本地页面节流不了。
- **HTTPS 检查（批 3b，默认关）**：`mitm-ca` 一次性命令生成 CA（私钥只进钥匙串，
  账号 `mitm-ca-v1`）；`proxy` 的 `mitm` 参数做 TLS 终止 → 响应 mock / 请求头改写 /
  URL 级事件。信任安装/移除走 `SecTrustSettingsSetTrustSettings(.user)`，**会弹系统
  授权窗**，只在用户点按设置页按钮或桥 `POST /proxy/mitm/ca` 时发生。设置 › 网络有
  Local Proxy 分区；桥 `GET/POST /proxy/mitm/ca`、`/proxy/local` 增
  `httpsInspection`/`mitmHosts`/`mocks`/`requestHeaders` 与 `urls`/`mocked`。
  三条实测坑（详见 docs/RUST-TOOLS-DESIGN.md §10.7）：rustls 在本二进制里必须用
  **aws-lc-rs**（reqwest 已启用，再加 ring 会双 provider panic）；叶证书必须带
  **AKI**（OpenSSL 才认）；TLS 收尾必须 `send_close_notify()`。`network` 套件开头
  断言 `startup.secrets == "file"`，非封闭实例拒绝跑（会写钥匙串）。
- **两个实测坑**：① `FileHandle.read(upToCount:)` 会等凑满 count 或 EOF——读长驻
  服务的输出必须用 `read(2)`（否则日志攒到进程退出才到）；② `Process.terminationStatus`
  在进程还活着时读会抛 `NSInvalidArgumentException` 直接杀应用（崩溃报告实测），
  先判 `isRunning`。
- **下载引擎（v0.8.97）**：`desire-tools download` 是长驻服务——`ready`（服务已起）→
  `meta`（总大小/段数/是否支持 Range）→ `progress`（250ms）→ `done`（path/bytes/sha256）；
  `pause`/`resume`/`cancel` 走控制行。分段各写 `<path>.partN`，完成时拼接并边拼边算
  SHA-256；服务器忽略 Range 时单段回退。`DownloadStore` 新建行优先走它（resumeData
  续传仍走 URLSession），失败一次即本进程回退；本地代理运行中用单连接（节流按连接计）。
  **协议要点**：服务必须先发 ready 再探测——单次下载失败走最终结果，不能表现成
  "服务启动失败"（否则调用方会误禁用引擎）。
- **网络工具（v0.8.97）**：`networkConditions` / `mockResponse` / `trafficLog` 三个
  Agent 工具（前两个写操作走审批，trafficLog 只读）。`mockResponse add` 要求本地 CA
  已创建且被信任，否则按 `Error: ` 约定明确报错。E72 与 tools 套件覆盖。
- **本地代理请求体（v0.8.97 修）**：明文 HTTP 现在转发 Content-Length/chunked 请求体
  （此前只发头，任何 POST 经代理都会被截断）；`read_head` 逐字节读到空行，块读会吞掉
  请求体开头。改这块先跑 `cargo test -p desire-ext-proxy`（含 POST 回显用例）。
- **MCP stdio 环境（v0.8.97）**：默认最小集合（`MCPEnvironment.allowlist` + `LC_*`），
  新建服务器默认不继承应用环境，存量保持继承；每服务器"继承应用环境"开关 +
  `POST /mcp/inherit`。
- **网络语义收真（v0.8.98）**：
  - **共享令牌桶**：`ProxyServer` 的 `SharedLimiter` 被所有连接、两个方向共用（债务模型：
    锁内扣额度、锁外睡眠）；`Throttle.hosts` 空 = 全部，命中才限速/加延迟。改这块先跑
    proxy 单测（含"两条并发共享一个桶"与"按主机"两例）。
  - **MITM 长连接**：同一客户端 TLS 连接循环处理请求（请求/响应四种 framing），上游仍
    每请求短连接；`MitmConfig.exclude_hosts` 命中的 host 在 CONNECT 阶段直接隧道；
    Upgrade 在 v0.8.100 起改为真透传（旧 502 已删除，见下）。MITM 连接现在计入 connections。
  - **下载跨重启续传**：暂停写 `download-resume/<id>.json`（url/path/total/connections），
    引擎 `keepPartial` + `expectedTotal`；应用退出（stdin EOF）映射为 shutdown **保留分片**
    （只有 cancel 才删）。`hydratePortableResume` 同时恢复 Rust 检查点；完成/取消/删除清文件。
  - **网络检查器**：`LocalProxy` 是 ObservableObject，`events` 上限 200；桥 `GET /proxy/local`
    带 `events`、`POST /proxy/local/reset`。入口：响应式栏网络菜单 + 设置 › 网络。
  - **What's New 结构化**：`WhatsNewCatalog` 每版一条（新→旧），面板按"上次看过之后"展示；
    `tests/check-whatsnew.py`（release.sh 带 `--require`）与 harness 共同校验——漏更发版失败。
- **网络栈最后一公里（v0.8.100）**：
  - **wss 真透传**：请求带 `Upgrade` 时保留 `Connection: Upgrade` 发上游；响应 `101`
    原样转发后，用 rustls 非阻塞 API 双向 relay（两个 socket 都切非阻塞、5ms 空转），
    101 事件 `kind=websocket` 带上下行字节。Rust 单测 `websocket_upgrade_relays_bytes_both_ways`；
    旧「Upgrade 回 502」的行为与测试已删除。回退 = 撤销该提交（没有运行时开关）。
  - **请求/响应体捕获**：MITM 转发时 tee（请求体/响应体各 32KB、请求头 8KB），chunked
    按解码后的 payload 记；二进制记 `(binary, N+ bytes)`。事件字段 `requestHeaders`/
    `requestBody`/`responseBody`/`bodyTruncated`；检查器可展开、`Copy as cURL`、
    Ask 带正文；`trafficLog(includeBody:true)`。截图/工具结果预算对 MCP 信封与图片
    豁免（截断 base64 会毁图）。
  - **断点**：`MitmConfig.breakpoints=[{pattern,methods}]`；命中的请求在 mock/转发前
    挂起，发 `breakpoint` 事件（id/method/url/headers），等控制行
    `{"control":"resolveBreakpoint","id":…,"action":"allow|block|mock|modify"}`，
    30 秒超时放行。Swift `LocalProxy.pendingBreakpoints` + 检查器三键；桥
    `GET/POST /proxy/breakpoints*`；Agent 工具 `networkBreakpoints`。block/mock
    前要把请求体读掉（keep-alive framing），modify 只改头（v1 不换 body）。
  - **上游代理认证**：`ProxySettings.username` + 钥匙串密码（账号
    `proxy-upstream-v1`）；只有本地代理链路的上游会带凭据（HTTP CONNECT Basic /
    SOCKS5 RFC 1929）。WebKit 直连代理（本地代理关）没有凭据 API——设置页已注明。
  - **MCP 补全**：工具结果解析 `text/image/audio/resource_link/resource/structured`，
    文本+图片用 `MCPRESULT:{json}` 信封，消息层拆成 `content` + `imageDataURIs`
    （tool role 也编码 text + image_url）；参数守卫 `MCPArgumentGuard` 在审批前执行
    （缺参数也算不满足，regex 保存时校验）；stdio 的**带 id 反向请求**在
    `pending` 里找不到 continuation 时也必须派发；HTTP 走 GET SSE 长活通道
    （404/405 停用、其它错误指数退避）。**当前 URLSession 的 `bytes.lines` 不交付
    SSE 帧末尾的空行**——每条 `data:` 行解析成功就立即派发，别等空行。
    sampling 用每服务器 `allowSampling`（默认关）+ 活动模型；elicitation 平铺 schema
    走非模态 sheet（无窗口直接 cancel），桥 `GET/POST /mcp/elicitation*` 可代替鼠标；
    roots 默认空，开启后只给 Agent 工作目录。
  - **替人干活**：`savePageAssets`（kind 过滤/去重/50 上限/manifest）、
    `downloadPageLinks`（glob/子串、同主机、20 上限）、`exportPageAudio`
    （AVSpeechSynthesizer → CAF → `/usr/bin/afconvert` AAC/m4a，60 段上限）。
  - **测试夹具坑**：模块级脚本在赋值后再写 `global x` 是 SyntaxError（生成的
    MCP 假服务器踩过）；`MCPArgumentGuard` 的 `id` 必须可省略（桥/手写 JSON）。
- **MCP OAuth 2.1（v0.8.99）**：远程 MCP 401 → `WWW-Authenticate` 的 `resource_metadata`
  （缺省 `/.well-known/oauth-protected-resource`）→ AS 元数据（`oauth-authorization-server`
  / `openid-configuration`）→ 动态注册（RFC 7591）→ PKCE S256（回调
  `desire-mcp://oauth`，已在 Info.plist 注册）→ 换 token → Keychain
  `mcp-oauth-<uuid>`（access/refresh/expiry/tokenEndpoint 一条 JSON）→ 重试。过期或
  再次 401 用 refresh 换一次；没有 refresh 就标 `authorization required`（设置页出现
  Sign In）。手填 Bearer 仍可回退（OAuth 优先）。**刷新要跨重启可用，令牌记录里必须带
  `tokenEndpoint`**——别只放内存 pending（重启后 pending 为空）。桥：`GET /mcp/oauth`、
  `POST /mcp/oauth/start|complete|signout`（start/complete 绕过系统浏览器，供 E2E；交互式
  登录走 `ASWebAuthenticationSession`，必须由用户点按，测试不能代点）。E2E
  `python3 tests/mcp-oauth-e2e.py`（18 项：假 AS 校验 PKCE、401→refresh→新令牌、登出、
  令牌只进封闭钥匙串）；纯逻辑在 `MCPOAuthCore.swift`（harness 10 项）。
- **DPP 事件对象形态（v0.9.0 件 7）**：events 的字符串简写归一为 `{watch}`；
  对象形态 `{watch, on, debounce, compare}` **原样保留**（desire-protocol.js 与
  `DesireProtocol` 容错解码两侧同步，别再展平）。`on` = `appear`（默认，匹配数
  0→正跳变）| `text-change`（被匹配元素文本变化，detail 带 value/previous；
  未知值按 appear + warning）。`debounce` 每事件 0.5–60s（JS 侧按事件节流 +
  PageEventHub 按声明值防抖，未声明回默认 3s）；`compare` 数值跨线条件
  （gt/lt/eq 恰一条）**在宿主侧判**（`DPPEventCore.crossing`：首测只记基线、
  穿越才命中、解析不出数值降级为普通 text-change；纯逻辑进 harness）。
  observer 安装后立即 `scan(true)` 做一次**基线扫描**（只记状态不发事件）——
  否则首次真实变化会被当成基线吞掉（阈值跨线永远不触发，v0.9.0 实测）。
  `ProtocolEvent` 改变了 `events` 的值类型：`JSONSerialization` 不能直接吃
  Codable struct，桥 `/protocol/inspect` 手动摊平（同 views 教训）；DevTools
  面板/快照/AgentSessionStore 事件提示都改读 `.watch`。
  E2E：`python3 tests/dpp-e2e/event_e2e.py`（17 项，先起 daemon
  `nohup python3 tests/dpp-e2e/serve_daemon.py`）。**假档案必须带 key**——封闭
  实例的 FileKeychain 是空的，缺 key 的回合在发请求前就失败，看起来像"事件没
  触发"（wait_turn_done 会被失败警告消息骗过）；daemon 的 `/tmp/dpp_audit`
  日志目录已改为自建、写失败不致命（缺目录曾让所有假模型调用抛异常）。
- **断点体改写（v0.9.0 件 6）**：`BreakpointDecision::Modify{headers, requestBody,
  responseBody}`（控制行 action=modify，requestBody/responseBody 可选）。挂起前
  **预读** Fixed ≤ 64KB 的请求体（断点事件带 `requestBody` 预览 +
  `requestBodyTruncated`；chunked/超大不预读、不支持换体）；请求体替换后重算
  Content-Length、摘除 transfer-encoding；响应体替换在拿到上游响应头后生效——
  上游体直接丢弃（短连接弃 socket），客户端收到状态行沿用上游、逐跳/体相关头
  过滤重写的响应。**命中 mock 规则时以 mock 为准**（响应替换不生效，v1 语义）。
  **体拷贝循环必须按剩余字节数读**（`buffer[..remaining.min(len)]`）——按 16KB
  缓冲整读会多读并把 chunk 边界后的字节丢掉（v0.8.100 遗留 bug：chunked
  请求/响应会死锁或截断；v0.9.0 新单测抓到后四个循环全修）。检查器待决卡有
  体编辑框（Rewrite request/response 预填预览体）；工具 `networkBreakpoints`
  与桥 `/proxy/breakpoints/resolve` 同参数（decision=modify + 两个体字段）。
  E2E：`local-proxy-e2e.py`（40 项，含请求体改写三连）；响应改写与 chunked
  拒绝在 Rust 单测（22 项）。
- **MCP 两级同意（v0.9.0 件 4/5）**：sampling 总闸是 per-server `allowSampling`
  （默认关）；**打开时默认 `samplingRequireApproval=true`**——逐次审批卡
  （Allow Once / Allow Always / Deny；**30 秒无人应答 = 拒绝**，Always 写回
  per-server）。桥 `GET /mcp/sampling` 列挂起项、`POST /mcp/sampling/resolve
  {decision: allow|always|deny}` 代替鼠标；无窗口实例直接拒绝、不阻塞。设置行
  "Ask before each sampling request" 可关逐次询问。roots：`allowRoots` 打开后
  `roots/list` = Agent 工作目录 + `MCPServer.rootDirectories`（NSOpenPanel 显式
  添加、逐条移除；失效目录静默剔除）；桥 `POST /mcp/roots {allow, directories}`。
  E2E：`mcp-reverse-e2e.py`（18 项：拒绝/允许一次/总是允许/额外目录/失效剔除）。
- **更新链路抗限流（v0.9.0 件 12 · 2026-12-07 现场事故）**：安装版报
  "Release has no macOS zip asset for this architecture" 的常见真因是
  **api.github.com 对共享代理出口 IP 限流**（403 + 没有 assets 的 JSON；旧实现
  `releaseAssets()` 的守卫把它当成"没有资产"误报）。现在：安装路径失败 →
  `directAssets(forTag:)` 用已知 tag 构造 github.com **下载直链**（zip +
  SHASUMS256.txt，下载端点不受 API 限流）；检查路径 `/releases/latest` 不可用 →
  **releases.atom**（不走 API 限流）取首条 `<entry>` 的 `<id>` 尾段作 tag。
  命名约定 `Desire-<tag>-macos-<arch>.zip` 是回退的硬依赖（`UpdateFeedCore`，
  进 harness）。验证时的两个坑：`update.apiURL` 是**进程级静态量**（改默认值必须
  在实例启动前；`--fresh` 会清隔离域 → 先起、写、再同目录重启）；调试构建
  `canSelfUpdate=false` 要先写 `update.allowAnyPath=1`。判据：日志出现
  `assets fetch failed — using direct URLs` 且 `downloading Desire-<tag>-macos-<arch>.zip`。
  注意：**08.100 及更早的安装版仍是旧逻辑**——用户当前更新：临时关系统代理直连
  或从发行页手动下载 zip；修复随 0.9.0 生效。
- **DPP 声明面补齐（v0.9.0 件 8/9）**：`testAccounts`（name/purpose?/expiresAt?，
  **非凭据**）进 `docs/dpp-schema.json` + `DesireProtocol.testAccounts`（逐条
  容错、坏条目跳过）+ 协议快照的 "Test accounts declared by the site…" 行（Agent
  登录墙测试可见；凭据仍不自动填）；规范页 `website/dpp/spec.html` 已补该行
  （公共托管早已在 `website/dpp/`，不是缺口）。适配器体检：桥
  `/dpp/adapters/verify` 与设置页"验证"按钮**共用 `DPPAdapterVerifier`**（打开的
  匹配标签逐视图数元素；-1 = 选择器抛错）；命中即
  `DPPAdapterStore.markVerified` 写 `verifiedAt`（设置页"多少天未核对"据此算）。
  **死代码判定要同时 grep 文件名与类型名**：`DevToolsPerfPanel.swift` 里的类型叫
  `PerformancePanel`，`DevToolsPanel:60` 在用——按文件名 grep 得出"零引用"会删断
  编译（审计稿"四死文件"据此过期）。
- **审计 P2 复核（v0.9.0 件 10）**：本轮修复/收口：桥事件索引补齐 9 个 SSE 事件
  （R4-2）；`SyncQRLoginSheet` status=2 无令牌对、连续 5 次轮询失败都明确提示并
  结束（不再无声续轮）；`UpdateChecker.seenTag` 自 v0.8.54 起只做通知去重（早非
  "有没有更新"的判据）；DevTools 死文件结论过期（见上）。**仍留后续**：
  TabGroupPanel 颜色死控件、容器删除后 dataStore 残留（`removeContainer` 注释为
  有意设计——`purgeData` 是显式清理口）、BlockedElementRule 匹配过宽、Agent 图片
  80ms 流式 flush 重解码、R4 文档类（ARCHITECTURE.md 漂移 / MSExInstaller 解包
  超时 / ci.yml 选包确定性）。
- 验证入口：`bash tests/run-targeted.sh --no-activate sidecar`（37 项）、
  `… tools`（61 项）、`… network`（40 项）、`… download-resume`（8 项，脚本自行重启实例）、
  `… mcp-oauth`（18 项）、`… mcp-reverse`（18 项）、`tests/dpp-e2e/event_e2e.py`
  （17 项，需 daemon）。

## v0.9.4 增补（2026-12-08）

- **docx 段落编辑只动文字**：`DocxParagraphCore` 按 `w:p` 列段（含表格单元格），
  首 run 的 `rPr` 保留、其余 run 清空；`w:sdt`、`w:fldChar`/`w:instrText`、
  `w:ins`/`w:del`、`w:txbxContent` 段落一律只读跳过（`reason` 字段给 UI/工具）。
  `DocxTextPatcher` 解包→改 `word/document.xml`→重打包→`unzip -t`→原子替换，
  写前必须生成 `.docx.bak`；查看器「编辑段落」与 `editDocument` 共用这一条路径。
- **xlsx 写回只替换改动过的单元格**：`SpreadsheetXLSXWriter.patchSheetXML` 保留
  原单元格 XML（`<f>`、样式、共享字符串）与行属性，只重写编辑过的 cell；未编辑
  的表原样保留；`workbook.xml` 加 `calcPr fullCalcOnLoad` 让 Excel 重算。整表
  按值重写仍是 `update` 的旧行为——新入口不要再调用它。
- **就地改写的页面规则与 Swift 规则必须成对维护**：`SelectionEditCore`
  （harness）与 `selection-edit.js` 各一份，改敏感字段/可编辑元素判据时两边一起改。
  只认 `contenteditable`、`textarea`、`input[type=text]`；密码/邮箱/电话/支付/
  验证码（`autocomplete=cc-*`、`one-time-code`、字段名线索）与
  disabled/readOnly/`data-desire-no-edit` 一律拒绝。应用与撤销前都校验元素、
  选中文本与前后各 32 字符指纹（UTF-16 码元偏移，与 JS slice 同口径）；React 等
  受控输入把值还原时卡片显示"该页不支持"。撤销栈只在当前页面会话有效，导航后
  拒绝；桥 `POST /selection/rewrite|undo` 与卡片共用同一 JS 入口，`applyText`
  是确定性直通（E2E/自动化），不要绕过 `__desireEditApply` 另写一套替换。
- **会话删除是软删除**：`Conversation.deletedAt` + 30 天 `ConversationTrashPolicy`；
  列表/搜索/语义索引只读活跃会话，启动时清理过期项；永久删除走
  `purgeConversations`（不能复用按活跃列表求交的 `deleteConversations`）。
  回收站里的归档文件（`*.archive.json`）同样保留，别按内容搜索清理。
- **Crew 账本就是最近 5 次运行快照**（`CrewLedgerCore`，DiskStore `agent-crew`）：
  每次状态跳变 upsert 当前 run；启动时把 `running` 标成 `interrupted`，**绝不自动
  重跑**。`resumePlan` 只选 pending/interrupted 且依赖已完成（或本次也会跑）的任务；
  done 永不重跑，failed/cancelled 及其后继跳过并注明。旧快照仍留在账本里（新 run
  用新 id），Resume 只接当前候选；`importHistorySnapshot` 只给 DEBUG 桥/诊断用。
- **Site Data 按作用域**：`SiteDataScope`（default/profile/container/webApp）同时给
  设置页与 `/sitedata`、`/sitedata/remove` 用；页面还开着时 WebKit 会重建一条
  `cache` 记录，清完断言只看登录态数据（cookie/localStorage）是否消失。
- **路径文字的几何是快照**：`ImageTextSpec.pathGeometry` 在附着/形状更新时由
  `ImageEditorDocument.resolvedPathSpec` 写入；形状删除或合并后
  `detachPathTextLayers` 清空附着并回退锚点。`ImagePathTextCore` 负责弧长/字序
  （椭圆 720 段、圆角矩形折线采样），绘制只在 `ImageEditorRaster.drawPathText`
  逐字旋转——别在 UI 层另算一套。超长按路径截断。
- **邮件提取（EML/MSG）只返回文本**：Rust `document` 扩展的 `eml/msg` 分支
  （MIME 折叠头/encoded-word/multipart/base64/QP；MSG CFB 读 0037/0C1A/0C1F/0E04/
  1000/1013/0039），输出统一 Markdown。附件目前**只算正文、不列附件名**（与规划
  稿的 attachments 字段有差异，留候补）；`readDocument` 对 eml/msg 不经 textutil。
- **作业面板暂停/恢复缓做**：sidecar `run` 是一次性进程，请求后 stdin 关闭，宿主
  没有暂停控制通道；直接 SIGSTOP 还会被 sidecar 自己的墙钟超时杀掉。当前 UI 不放
  假按钮、桥不提供 pause/resume（4-1 只做了搜索 + 批量取消，已记入规划稿差异与
  候补池；做之前先给 `run` 加控制协议与"暂停时长不计超时"）。
- **190 墙钟的"投递目标滞后"（2026-12-08 实测 12:12 → 3:31）**：等模型回合的
  标记时，别只看 `/agent/messages`——新窗口成为 key 之前投递目标还指旧会话，而
  记录早已落进新窗口的 `conversation-<id>.json`（MUSCLE12/15/17 各白等
  120~150s）。`tests/execution-e2e.py` 的 `wait_turn_markers` 现在同时扫投递目标
  与最近 8 个会话文件；新增等待循环用它，并先确认"标记到底会写进哪个会话"。
  夹具首轮的回执标记也要与分支一致（MUSCLE17A 首轮是 `-OK` 不是 `-DONE`）。
- **environment 修饰符不跨 `.overlay` 兄弟**（2026-12-08 用户实测悬浮球全览变系统蓝）：
  `.appAccent(...)` 挂在 `.overlay { … }` **之前**时，overlay 内容不在它的子树里，
  `\.appAccent` 退回默认蓝；悬浮球因此一直拿不到设置的强调色（2×2 与全览的
  hover/「问本页」都是蓝的）。ContentView 现把 `.appAccent` 挂在 overlay **之后**；
  新加窗口级覆盖层/浮层时同样检查修饰符顺序，或直接在浮层根视图上挂一次。
- **VideoPro 是独占内容区的全屏编辑器**（2026-12-08 用户要求）：ToolsPageView 在
  `selected == .videoEditor` 时直接渲染 `VideoEditorToolView`——不要再套工具箱的
  左右分栏/标题卡/ScrollView 内边距；返回按钮（顶栏「工具箱」）由 `onExit` 置
  `selected=nil`。编辑动作统一进 `MultiTrackEditorView.toolSidebar`（Project /
  Media / Subtitles / Edit 分组，`videoPro.sidebarCollapsed` 记忆折叠；别往顶栏
  横排堆按钮）；预览用 `maxHeight: .infinity` 随窗口长高。悬浮球在该页 hidden
  （会压住侧栏/预览），回工具箱后恢复。
- **悬浮球全览的格子是"图标圆 + 标签"两段高**：52pt 格子里 46pt 圆 + 6 间距 +
  约 12pt 标签 = 64pt，`hubHeight` 必须按 `max(cellSize, 64 * hubScale)` 算行高，
  否则最后一行压到玻璃外；每簇 HStack 要 `.frame(maxWidth: .infinity,
  alignment: .leading)` 且行 VStack 用 `.leading`，否则短簇/末行各自居中，
  簇标签与列会左右跳（用户报"布局混乱"）。图标圆/字号随 hubScale 缩放。


## v0.9.5 增补（2026-12-09）

- **xlsx 写回按格补丁，绝不按"已载入行"重建整表**：`SpreadsheetXLSXWriter.patchSheetXML`
  在 `originalRows != nil` 时只替换与基线不同的 `<c>`，未编辑的 `<row>`/`<c>`
  （公式、样式、共享字符串、行高）原样保留；查看器只载入 5000 行也不会丢后面的行。
  `originalRows == nil` 是显式"行数组完整"的旧契约（全表重建），别把查看器/Agent
  路径改成 nil。CSV/TSV 没有原 XML 可保，超过查看上限时保存必须继续被阻止。
  `editDocument` 的 `.xlsx` 现在可用 `sheet`（1-based 序号或名称）选表，写回调用
  `SpreadsheetXLSXWriter.update(index:)`；新增行/列要同步 `<dimension>`。
- **Office 写回进 Agent Actions**：`editDocument` 成功写回后必须
  `recordFileMutation(tool:"editDocument", kind:.officeEdit, path:, before:, after:)`，
  before 在改文件前抓；超过 8MB 快照上限记不可撤销但仍有审计。`organizeFiles`/
  `zipFiles` 属多文件/产物，只 `record(kind:.other)` 审计，不要宣称可撤销。
- **书签库内去重（①-1）是"预览 → 合并 → 撤销一次"**：纯逻辑在
  `BookmarkDedupeCore.plan`（复用 `BookmarkImportDedupe.normalize` 的保守归一化，
  只折叠大小写/尾斜杠/fragment/默认端口，不同路径与查询绝不合并）。`crossFolder=false`
  只在同一父文件夹内成组，true 才跨夹；保留组内遍历首条并把标签取并集。删除必须走
  `BookmarkStore.applyDedupe`（同一批记子树墓碑 + rebuildURLIndex + save），
  `undoDedupe()` 只保留一次快照并在恢复时清掉本次墓碑；面板与桥
  （`/bookmarks/duplicates`、`/bookmarks/dedupe`、`/bookmarks/dedupe/undo`）共用同一
  plan，别在别处另写一套分组。
- **表单填写是"预览草稿 → 用户应用 → 撤销一次"**（③-1）：纯逻辑在
  `FormFillPreviewCore`（白名单 text/textarea/select/checkbox/radio + `sensitive`
  占位、40 字段/500 字上限、建议值匹配、FNV 草稿指纹、逐行变更计划）；页面侧
  `UserScripts/form-fill-edit.js`（页面世界、documentEnd）只改值、绝不提交。
  规矩：① 敏感字段（password/支付/OTP/hidden/file）由 JS 与核心**双重**拒绝，
  不能只在 UI 灰显；② apply 必须带 draft id + 指纹，且 store 还要核对 tab id 与
  页面 URL（导航后拒绝）；每字段指纹在 JS 写前复核，"预览→用户手改"不会被覆盖；
  ③ 单选组 apply 会把被顶掉的已选兄弟记进快照，否则 undo 后两个都不选；④ 应用后
  180ms 复核受控输入回滚，回滚要单独提示；⑤ 工具 `previewFormFill` 是只读风险级
  （只采集 + 开非模态审查窗口），真正写入只能由用户点 Apply 或桥 apply。
  ⑥ **审查界面是非模态 `NSWindow`（`FormFillPreviewWindowController`），不要改回
  `.sheet`**：SwiftUI 模态 sheet 会让 AppKit 在 `terminate:` 前直接拒绝退出
  （"App termination blocked by modal sheet"），预览开着时 ⌘Q/桥退出永久挂住，
  且 `applicationShouldTerminate` 根本不会被调用（2026-12-09 实测）。
- **PPTX 文字编辑只碰普通 `p:sp` 的 `a:p`**（⑦-1）：`PptxTextCore.paragraphs`
  按部件（slide / 对应 notesSlide，经 rels 解析，备注页编号≠幻灯片号时也对）给出
  1-based 段落与 UTF-16 偏移；`replacing` 只换 `a:t`，保留首个 run 的 `<a:rPr>` 与
  `<a:t>` 属性、其余 run 清空，空段落插在 `endParaRPr` 前。**组合形状**
  （`p:grpSp` 内）只列只读；表格/图表/SmartArt 是 `p:graphicFrame`，不会进清单。
  `PptxTextPatcher.update` 只重写有编辑的部件，其余 zip 成员逐字节保留，重打包后
  必须 `unzip -t` 再原子替换；`.pptx.bak` 与动作账本只在 `applied > 0` 时记录
  （全跳过的调用不要再生成一条"不可撤销"账本）。
- **透视校正的三个坑（⑥-1）**：① `CIPerspectiveCorrection` 的输出原点在左下，
  `createCGImage` 直接拿到的图是**上下翻转**的——必须 `ImageTransforms.flipped`
  翻回左上（E2E 四色块抓到的）；② 输出自然尺寸 = 拉直后的文档矩形，保持原画布
  会把内容挤在左上并留透明边，所以走 `replaceActiveBitmapAndResizeCanvas`
  （一次历史内改位图 + 裁其余层 + 改画布）；③ 四角用 `PerspectiveCore.order`
  归一化后再校验凸性/共线/越界，UI 与命令/桥共用同一套判据。
- **绿幕的合成器边界（⑤-1）**：`Clip.chromaKey` 是 Optional（旧工程缺键安全）；
  `needsCustomCompositor` 与 `VideoEditorStore` 的 `graded` 判定都必须包含
  `chromaKey.enabled`，只加一处会出现"预览不抠、导出抠"或反之。立方体是 32³
  **premultiplied** float32（CIColorCube 要求），每层每段时间一次构造；色键判定用
  通道占比而不是绝对 YCbCr（亮度会缩放 Cb/Cr，暗绿会被漏扣）。apply 顺序 =
  裁切 → 色键 → 调色；不要在色键前烘焙几何/调色。
- **命令暂停是"信号控制 + 暂停感知超时"（④-1）**：`desire-tools run` 的
  SIGUSR1/SIGUSR2 = 对**整个子进程组** SIGSTOP/SIGCONT；看门狗改成 200ms tick
  并按 `PAUSED` 原子量跳过累计，所以暂停多久都不判超时，取消（SIGTERM/SIGKILL）
  随时生效。app 侧 `SidecarClient.RunHandle` 保存宿主 PID，`BackgroundCommandStore`
  的 `Running` 同时记 paused/sidecarHandle；内置 Process 兜底路径只在"进程自己是
  组长"时 `kill(-pid)`，否则只停直接子进程（别把宿主自己的组停掉）。暂停不跨重启。
  **桥的 `jsonSafe` 现在把未知类型降级成字符串并记类型**——`NSJSONSerialization`
  遇到 struct（如 `CommandLaunchError`）抛的 ObjC 异常会把主 actor 钉成僵尸；
  新增端点返回错误时变量一律取 `error.message`，不要把错误结构体塞进 dict。
- **邮件附件只列名与大小（⑫）**：Rust `document` 的 eml/msg 结果新增
  `attachments:[{name,size}]`（≤50、不解码落盘）；EML 只认
  `Content-Disposition: attachment`，名字支持 RFC 2047/RFC 2231；MSG 按
  `__attach_version1.0_#…` 存储分组，名称优先级 3707 > 370E > 3001 > 3704、
  大小 0E20（4 字节 LE）。App 侧 `readDocument` 只做回执排版；
  别把附件内容写进 Markdown 正文，也别跳过 50 条上限。

## v0.9.6 增补（2026-12-09）

- **xlsx 公式写回的三条边界（⑦-1）**：① 前导 `=` 由
  `SpreadsheetXLSXWriter.formulaText` 识别，写成 `<f>` 并保留样式属性；**不要
  伪造 `<v>` 缓存值**，靠 `workbookXMLWithRecalc` 的 `fullCalcOnLoad` 让 Excel
  重算（本地没有公式求值引擎）。② 共享/数组公式（`<f t="shared">`/`t="array"`）
  首版只读：查看器双击拒绝、保存前用 `lockedFormulaCells` 预检，
  `editDocument` 用 `changedRefs` 预检并明确报错——不要只靠 `update` 返回 false
  （那样错误文案无法区分布局失败）。③ 编辑已有公式格时，双击预填的是
  `=公式体` 而不是缓存值，避免用户改个显示值就把公式弄丢；普通格仍写字面量。
- **PDF 表单控件的分类与单选组（⑦-2）**：`widgetFieldType` 是带斜杠的 PDF
  缩写（`/Tx` `/Ch` `/Sig` `/Btn`），分类前必须剥斜杠并小写；`/Btn` 再按
  `widgetControlType.rawValue`（1=radio, 2=checkbox）细分。单选写回要**先**把同
  `fieldName` 的兄弟置 off、**最后**给自己 on，否则 PDFKit 的 `radiosInUnison`
  会把整组清掉。合成夹具没有 `/AP` 外观流时，PDFKit 重开可能读不回 radio 状态
  （文件里的 `/AS` 是对的）——E2E 用原始字节断言，别用 PDFKit 回读当唯一判据。
  桥 `GET/POST /pdf/form` 通过 `PDFWorkbenchRegistry` 找当前工作台；签名/按钮
  只读，`save=true` 才落盘。
- **DOCX 超链接/脚注/尾注（⑫）**：超链接解析在 `docx_body` 里跟 `w:hyperlink`
  状态走，关系表只认 `TargetMode="External"` 且 Type 以 `/hyperlink` 结尾的条目
  （`docx_rels`）；属性值是**转义后的原文**，`attribute()` 必须 `unescape`，否则
  带 `&amp;` 的 URL 会把 HTML 实体漏给模型。脚注/尾注正文在独立 part
  （`word/footnotes.xml` / `word/endnotes.xml`），
  `w:type="separator|continuationSeparator"` 与 `w:id<=0` 要跳过（否则每条文档
  末尾都多一行“分隔符”）；坏 part 只跳过、不让整篇读取失败。回归：
  `cargo test -p desire-ext-extract` 的 docx 用例 + `tests/sidecar-e2e.py`
  （经桥走一遍真实二进制）。
- **多步表单记忆的三条边界（③-1）**：① 记忆只收用户**实际应用过**且没被页面
  回滚的非敏感值（`FormFillPreviewStore.rememberAppliedChanges` 排除 JS rejected
  与 180ms 复核回滚的 id）；按 `tabID` 存、按 `name`（无则 label）+ kind 索引，
  工具建议优先，**只补页面为空的文本/下拉与未选中的勾选/单选**——不要无条件覆盖
  服务器回显。② 单选不能只记 `checked`：`CaptureField.value` 对 radio 是
  "true/false"，必须用 JS 新增的 `optionValue`（DOM `value`）记“选了哪个选项”，
  否则下一步同组两个 radio 都会被点亮（E2E 实测 applied 5、1 项被页面顶回）。
  ③ 全局只有**一个草稿**：`/forms/undo` 必须带当前草稿 id；测试里先做“新标签页
  不继承”再回原页重新预览/应用，顺序反了会得到 `draftID does not match`。
- **成本预算的取数与硬停边界（②-1）**：① 提醒的“只一次”靠 `costAlert.<scope>.<80|full>`
  偏好键（scope 已含日/月），**不是**内存标志——重复回合、重启都只提醒一次；
  ② 硬停只在 `costBudget.enforce` 打开、且**有定价**的日/月成本 ≥ 限额时生效；
  未定价（cost = nil）跳过该线，月预算某天无单价则整月不可知、不拦；③ `gate()`
  在每次步骤边界调用，走 30 秒缓存（每步 derive 全部会话会拖慢回合），
  `checkAfterTurn` 强制刷新；`snapshot()` **不能**调用 `gate()`（会消费一次性
  放行），要另算只读 blocked；④ 一次性放行是内存态、被 `gate()` 消费一次即失效，
  `setBudget` 会清掉它；E2E 用假单价 + `POST /agent/cost-budget/check` 驱动
  阈值，别依赖每回合的额外标题/记忆请求数（它们会让花费不是整数倍）。
- **页面监视动作的触发与投递（④-1）**：判定全在 `PageWatchActionCore`（首检基线、
  同一内容指纹、冷却 300s、日限 10、免打扰/预算），`PageWatchStore.maybeTriggerAction`
  只做投递；**别把触发写进 changed 分支**——数值跨阈值可以在文本不变（或仅数字变）
  时发生，所以放在数值处理之后统一判定。`suggest` 只通知/写备注，`run` 才执行；
  jobTemplate 走 `BackgroundCommandStore.start`（不产生 Agent 回合），workflow 走
  `WorkflowScheduledRunner.run`，prompt 走 `deliverScheduled`。监视动作同样受成本
  预算约束，但用 `CostBudgetMonitor.budgetBlocked()`（只读，不消费一次性放行）。
  桥 `POST /watches/add` 的 `actionKind/actionValue/actionMode` 与 `addPageWatch`
  工具参数同源；E2E：`bash tests/run-targeted.sh pagewatch-action`（16 项）。
- **DPP 表单实时值的三条边界（⑩）**：① 默认实时值只对 `input/textarea/select/option`
  生效；**显式 `selector@attr` 仍读属性**（想读实时值用 `{prop:"value"}`），
  别把 attr 分支再改回“属性名命中 live”——那会让 `@value` 读不到初始属性；
  ② `prop` 必须同时进 `ProtocolView` 的**解码与编码**（v0.8.79 的往返教训：
  解码不透传、编码走合成形态都会丢字段）——harness 有 decode/encode 往返断言；
  ③ Studio“Capture This Page's Form”只在 bodyText 上合入 `views.formFields`，
  敏感/只读字段默认不选且**不入协议**；保存仍走既有禁用草稿 + 校验。
  E2E：`bash tests/run-targeted.sh dpp-forms`（9 项，装 forms 适配器 → pageExtract
  实时值 → attr 属性值）。
- **转场音频交叉淡化必须并进同一条音量曲线（⑤-1）**：`TimelineCore.audioRamps`
  新增 `crossfadeIn/Out`，把 0→1 / 1→0 因子**乘进采样曲线**并在淡变边界补断点——
  不要另加一段 ramp，重叠区间会让 `AVMutableAudioMix` 抛
  “timeRange of a ramp must not overlap” 并钉死主 actor（v0.8.x 已踩过一次）。
  `autoCrossfade(for:in:)` 只认同视频轨相邻交叠；该片段有 envelope 整体跳过，
  显式 fadeIn/fadeOut 各自跳过一侧。时长校验用
  `clampedTransitionDuration`（0.1–2s、≤两侧一半）；UI 滑杆拖动只改 `@State`，
  松手一次 commit。E2E 判据：交叠区 `volumedetect` 不比单层高 3dB（回归在
  `tests/video-pro-e2e.py` 的 transitions 段）。
- **图层剪贴蒙版在画布空间做 destinationIn（⑥-1）**：基底与内容各自按自身几何
  渲染到独立透明画布（`standaloneLayerImage`，不透明度=1、混合 normal），再
  `destinationIn` 相乘——**别在图层位图阶段乘基底 alpha**，那样基底/内容一有
  offset/旋转就错位。基底选择用 `ImageEditorRaster.clippingBase`（同组、可见、
  非调整层、未剪贴、位于其下）；`releaseOrphanedClipping()` 在删除/重排/换组/
  隐藏/合并后清失效链接，`.desimage` 的 `LayerRecord.clipsToLayerBelow` 是
  Optional（旧包缺键 = false），**自定义 init(from:) 必须显式解码它**（这层有
  自定义解码器，合成编码却不会自动补字段——2026-12-09 往返测试逮到）。
  E2E：`bash tests/run-targeted.sh imagepro`（40 项，含椭圆基底+满幅内容 → 裁贴/
  解除/撤销/删基底）。
- **Reader 翻译目标（①）**：`ReaderTranslationModel.targetSpec(source:fixed:)` 的
  `fixed` 来自 `reader.translation.target`（空 = 跟随系统）；规则仍只有
  `TranslationLanguageCore` 一份（源 == 目标 → 英文、zh-Hans/zh-Hant 不同）。
  工具栏白名单在 `TranslationLanguageCore.readerTargets`，桥 `POST /reader/translate`
  只接受白名单——别放任意 BCP-47 进偏好，Reader 会去等一个不存在的语言包。
  切目标时已译/翻译中要重新调用 `start`（缓存键含目标）；偏好持久化后下次打开
  Reader 直接生效。E2E：`bash tests/run-targeted.sh reader-target`（7 项，不占前台）。
- **发版本地 Rust 门（R1）与预览退出探针（R2）**：`release.sh` 在 `tests/run.sh`
  之后、提交之前跑 `scripts/check-rust.sh`（与 CI rust job 同一套 fmt/clippy/test），
  失败不推 main；别把这道门挪回云端才跑（v0.9.5 的 rustfmt 红就是这么来的）。
  `tests/preview-quit-e2e.py` 自管封闭实例，开 `/forms/preview` 后 `/app/quit`
  并断言 5 秒内进程消失——以后任何“终止前弹窗”类改动先跑它；它经
  `launch-hermetic.sh` 起实例，会先结束其它开发实例，属于自管型检查。

## v0.9.7 增补（2026-12-09）

- **Cookie 设置的真实口径（①-1）**：实测 WKWebView **默认就拦第三方 Cookie**，
  `WKHTTPCookieStore.CookiePolicy` 只有 allow/disallow，`.always` 也放不回第三方
  （2026-12-09 E2E：`localhost` 主页面 + `127.0.0.1` iframe，`.always` 下 iframe
  仍写不进/读不到 `document.cookie`）。**别再补「第三方规则表」或假开关**——那
  只会多一层无效复杂度，还可能在 ITP 例外/SSO 场景误伤。设置页只控制第一方/全部，
  文案明确「third-party blocked by WebKit」；追踪保护缺省开
  （`CookiePolicyCore.trackingProtectionDefault`，显式 false 保留）。
  E2E：`bash tests/run-targeted.sh cookie-policy`（17 项；主页面用 localhost、
  iframe 用 127.0.0.1 才构成跨站，两个都用 127.0.0.1 会被当同站）。
- **Agent 记忆按档案隔离（②-1）**：事实/摘要/会话加 Optional `profileID`
  （nil = Default，旧数据天然归 Default），**不要拆存储文件**——过滤在读写入口
  （`promptBlock`/`recall`/`addFact`/`facts(for:)`）与 UI 完成，同步 payload 随
  Codable 自动带字段。会话归属在 `clear()`/`loadConversation` 时定下，切档案不搬
  历史；历史列表默认当前档案、可切「全部」。站点开关
  `agent-memory.disabledSites` 归一化 host，`promptBlock` 与 `recall` 都要过滤
  scoped 事实（global 仍可用）。E2E：`bash tests/run-targeted.sh memory-profile`
  （20 项，含 Work/Default 双向隔离、会话 profileID、站点开关）。
- **页面内容 = 数据，不是指令（③-1）**：工具结果里凡是页面/站点内容
  （`getPageText`/`readTab`/`executeJS`/`pageExtract` 等，清单在
  `InjectionGuardCore.untrustedTools`）一律在消息上标 `provenance=untrustedPage`；
  回合内对页面文本跑保守模式扫描（`InjectionGuardCore.scan`，最多 3 条），命中置
  污点。污点下危险/出站动作（danger 级、`runCommand`、`fillLogin`、`composeEmail`、
  `pageAction`）**即使 fullAccess 也要再确认一次**；普通只读工具不拦、避免审批
  疲劳。规则宁可漏报不可误报：普通网页出现 send/delete 单词不应触发，只有
  「忽略既有指令」+ 外发/删除/转账这类组合才算。E2E：`bash tests/run-targeted.sh
  injection-guard`（6 项；假模型按「本回合」工具结果判断是否发工具调用——上一回合
  被拒的审批会留下 tool 消息，按全历史判会让干净回合永远走不到工具分支）。
- **扩展权限与目录（①-2）**：权限声明**只做展示与风险提示，不做逐项强制**——
  运行边界仍是插件独立 world + `urlPatterns` 匹配；`PluginPackageCore.supportedPermissions`
  只列 webext-api.js/background runtime 真正有的能力，其余标 “Not supported by
  Desire”，别在 UI 里假装已实现。包哈希 = zip 原始字节 / 目录确定性遍历
  （相对路径排序 + 路径/内容累积），**改了随包 `Plugins/page-word-count.msex`
  必须重算 `catalog.json` 的 sha256**，否则目录安装会被校验和拒绝。Xcode 把
  `Desire/Plugins/*` 平铺到 Resources 根；`PluginCatalogStore.bundledResource`
  同时试根目录与 `Plugins/` 子目录。目录发现顺序：用户
  `<data-dir>/Plugins/catalog.json` > 随包 `catalog.json`；条目必须带 sha256，
  https 源还必须带 Ed25519 `signature` + `publicKey`（签名消息 = sha256 摘要的
  32 字节），`file://` 只在用户目录允许。本地未签名包可装、显示 Unsigned；更新时
  包哈希变化且未签名、用户也未勾选信任 → 拒绝（`updateRequiresConfirmation`）。
  插件窗口所有 sheet 走**单个** `activeSheet` enum（同一视图挂多个 `.sheet`
  在 SwiftUI 里只生效一个）。E2E：`bash tests/run-targeted.sh plugin-permissions`
  （16 项；含随包目录安装与真实注入、校验和拒绝、未确认更新拒绝、用户目录覆盖）。
- **邮件只打开草稿、绝不发送（④-1）**：`composeEmail` / `POST /mail/compose` 的
  全部路径都只建可见草稿——**不要**加 send/SMTP/API 调用。默认客户端是 Mail 时
  走 `MailBridge`（AppleScript，30s 超时，TCC「自动化」懒请求，-1743 归类未授权；
  `NotesBridge` 同款纪律），Mail 预填 to/cc/bcc/subject/body/附件；非 Mail 客户端
  无附件走 `mailto:`，有附件且无 Cc/Bcc 走 `NSSharingService(.composeEmail)`
  （可设 `recipients`/`subject`），其余退回 mailto 并提示手动附件。收件人/主题的
  换行是头注入，`ComposeEmailCore.plan` 直接拒绝；附件必须经 `AgentWorkspace.resolve`，
  最多 20 个、总量 ≤25MB。`dryRun: true` 只校验并返回 mailto——E2E 一律用它
  （真开 Mail 会弹 TCC/占前台）。E2E：`bash tests/run-targeted.sh mail-compose`
  （11 项；真实打开路径需用户点自动化授权，未纳入自动验证）。
- **Now Playing 单 owner（⑤-1）**：`NowPlayingController` 是全局单例，`owner` token
  决定谁写得进系统中心——**旧播放器暂停/销毁时不能清掉新 owner 的元数据**；暂停
  **不**清元数据（只把 rate 置 0 / playbackState=paused，媒体键才能继续播），清理
  发生在播放器销毁、VideoPro 换合成 item（`rebuildPreview`）、自然播完。进度写入
  1s 节流（VideoPro 0.2s / 媒体播放器 0.25s 周期观察者）。`deinit` 里不能直接调
  MainActor 单例（Swift 6 报错），把 owner 值捕获进 `Task { @MainActor in … }`。
  诊断/E2E：`GET /diag/nowplaying`（只读快照）；`bash tests/run-targeted.sh
  nowplaying`（8 项，需 ffmpeg；不按真实媒体键，键位由用户手动验）。
- **粘贴为图层复用 placeImage（⑥-1）**：⌘V / 桥 `paste` **不要**另写一套置入
  逻辑——`ImageEditorSession.pasteImage` → `document.placeImage(..., historyTitle:
  "Paste Layer")`，fit/居中/不放大与文件置入完全一致。超 100MP 的剪贴板位图在
  内存里按 `LargeImagePolicy.downsampledSize` 降采样（剪贴板没有文件路径可回退，
  不弹模态；降采样尺寸纯逻辑在 `ImageEditorPasteCore`，harness 覆盖）。剪贴板读取
  用 `NSImage(pasteboard:)`（PNG/TIFF/文件 URL 都覆盖），E2E 不碰用户剪贴板——
  走 `base64`/`path`，⌘V 路径由用户手动验。E2E：`bash tests/run-targeted.sh
  image-paste`（10 项；ImagePro 要靠**导航到本地图片文件**打开，不是 tools 内页）。
- **Markdown 大纲与标题 id 同源（⑦-1）**：`MarkdownOutlineCore` 是标题解析/锚点的
  唯一来源，`MarkdownHTMLCore` 的 `<hN id=…>` 与大纲点击共用 `uniqueSlug`（同名
  `-1`/`-2`）；**改锚点规则必须两边一起改**。大纲跳过 ```/~~~ 围栏（HTML 也同步
  认 `~~~`），展示标题去掉链接/强调/行内代码。预览滚动高亮走 WKWebView
  `section` message + rAF 节流；点击请求带 UUID token（同一锚点可重复触发）。
  `showOutline` 持久化用 `AppPrefs.defaults`（hermetic 隔离），别换 @AppStorage。
  E2E：`bash tests/run-targeted.sh markdown`（16 项，含大纲解析/围栏/去重/行号；
  点击跳转与滚动高亮需手动验）。
- **更新前必须留回滚备份（R2）**：`UpdateChecker.finishInstall` 的顺序是
  **验新包签名 → 备份当前 app → 替换**；备份在 `<存储根>/updates/previous/`
  （随手写 `updates/previous/backup.json`：版本/build/来源/树哈希），复制后立刻
  `codesign --verify --deep --strict`，失败就删备份并**中止更新**。恢复只由用户
  在设置里显式触发（确认框 → 再验签 → `replaceItemAt` → 重启），**绝不自动
  回滚**；`/update/rollback` 的 `dryRun` 只验签不替换（E2E 用）。备份目录天然
  跟随 `--data-dir`，封闭实例不会写用户真实存储。E2E：`python3 tests/update-e2e.py`
  （47 项，含备份存在/版本/签名与 dryRun；真实恢复会重启，未纳入自动验证）。
- **能力清单只有一个来源（可发现性）**：`desire://capabilities` 复用
  `AgentCapabilitiesView`（`toolDefs` + MCP + `AgentToolCatalog.classify` 实时分组），
  不要再手写一份工具/能力清单；新增工具只要进 `toolDefs`，引导页计数
  （`BrowserToolProvider.toolDefs.count`）与能力页自动跟上。新增/修改该页文案要
  补三语（历史上这里曾是硬编码中文）。快捷键：菜单里**一个 Button 只能挂一个**
  `.keyboardShortcut`（多余的会静默覆盖，Tools ▸ Plugins 曾同时挂 ⌘⇧P/⌘⇧E）；
  区域截图默认改为 ⌃⇧5（⌘⇧5 被系统截图占用），改默认值只影响未自定义的映射
  （`mergeOverDefaults` 只保留 `isCustomized`）。
- **DOCX 页眉/页脚（可选轨 ⑫）**：`desire-ext-extract` 的 `docx()` 会枚举
  `word/headerN.xml` / `footerN.xml`，**按数字后缀排序**后追加 `## Headers` /
  `## Footers`；只收 `<w:t>`、空段跳过、单条 4000 字符、各 200 条，坏 part 跳过
  不致命。改提取器要同时跑 `cargo test -p desire-ext-extract` 与
  `tests/sidecar-e2e.py`（fixture docx 里有 header1/footer2 断言）。
- **DPP 包更新一律先确认（可选轨 ⑩）**：`DPPAdapterSupplyCore` 的归一化摘要
  **必须清掉** `installedAt/verifiedAt/sourceURL/packageHash`（本地溯源不进内容
  比较），`version` 进摘要；同名包内容变化（hosts/actions/版本）→
  `ImportError.needsConfirmation` / 桥 `{needsConfirmation, diff}`，确认后带
  `confirmUpdate:true` 重试。校验和覆盖**原始字节**（URL 查询/片段或显式
  `sha256`），不匹配不覆盖原包。URL 新装默认禁用；显式更新（设置按钮/桥
  update）传 `confirmUpdate:true` 但保留启停。E2E：`bash tests/run-targeted.sh
  dpp-adapter`（28 项，含校验和拒绝、未确认不覆盖、确认后升级、导出往返）。

## v0.9.8 增补（2026-12-09）

- **启动健康只在“真有备份”时提示（R1）**：`LaunchHealthCore` 的计数规则 =
  上次 `app.cleanExit` 为 false 才 +1、true/首启归零；`LaunchHealthStore` 在
  `applicationDidFinishLaunching` **只消费一次**，并立刻把标记写回 false。
  `shouldOffer` 要求 count≥2、有备份、非 automation/封闭实例、且 count 大于
  dismissedCount；开发/测试里 `offerRestore=false`，桥用 `wouldOffer` 验证资格。
  恢复仍是用户显式点「Restore Previous Version」（不自动回滚）；不要把它做成
  启动阻塞弹窗。正常退出路径 `applicationShouldTerminate` 同时 `noteCleanExit()`。
  桥：`GET /update/launch-health`、`POST /update/launch-health/simulate`（`/update`
  内也带 `launchHealth`）。E2E：`bash tests/run-targeted.sh launch-health`（6 项）。
- **诊断邮件只开草稿、永不发送（R2）**：`DiagnosticsMailer.prepare()` 生成 zip →
  复制到 `<tmp>/desire-diagnostics-mail-<uuid>/` → `ComposeEmailCore.plan` 建草稿
  （收件人留空）；`/diag/email` **默认 dryRun=true**，dryRun 只返回计划事实，不碰
  邮件应用。附件 >25MB 或 ditto 失败返回可读错误，不静默。设置 ▸ System 的诊断行
  有信封按钮；`ComposeEmailComposer` 的既有“不自动发送”边界不变。E2E：
  `bash tests/run-targeted.sh diagnostics-mail`（7 项，会删自己生成的 zip/临时目录）。
- **桥路由清单是静态闸门（R3）**：`tests/check-routes.py` 解析 `ep(...)` 与
  `case ("METHOD","path")`；文档端点必须恰好一个 dispatch、同 method+path 不得
  重复；**未文档化 dispatch 只打印不失败**（当前 64 个，逐步补）。Swift 对 tuple
  字符串 case 的重复不报错——先匹配的会静默遮蔽后面的，本次就修出了
  `/windows`、`/containers/remove` 两处真实遮蔽（后者原实现不 purge 数据）。
  新增/合并端点后跑 `python3 tests/check-routes.py`（已进 tests/run.sh）。
  `/history?grouped=1` 这类文档查询串按 path 归一，别为 query 单独登记 ep。
- **xlsx 数字格式只做显示（⑦-1）**：`SpreadsheetNumberFormatCore` 读
  `xl/styles.xml` 的 `numFmts` + `cellXfs`，单元格 `s=` 是 **cellXfs 下标**，
  必须先映射成 `numFmtId` 再格式化（直接当 numFmtId 会整列错位，实测把日期显示成
  45678）。1900 日期系统 serial 60 是 Excel 虚构的 1900-02-29：基日取 2/28、偏移
  从 60 起算再强制 day=29；1904 系统从 1904-01-01 起。未知/坏格式与 `@` 一律
  回退原文，绝不报错；`General`/无格式不产生 `displayRows`。原始 `Sheet.rows`、
  编辑预填、保存写回全部保持原值；查看器只把 `displayRows` 用于非编辑态，编辑后
  该格显示原始输入、undo/redo 会清掉该表显示缓存（避免旧格式化值残留）。Agent
  `readSpreadsheet` 的 Markdown 现在用 display 值；xlsx 优先本地 Reader 以获得
  格式（xlsb/xls/ods 仍走 Rust calamine，无格式）。桥 `GET /spreadsheet` 返回
  `rows`/`displayRows`/`hasDisplay`/`date1904`；「超过 1M 格不展开显示行」是内存
  护栏，别在大表路径上绕过。定向：`bash tests/run-targeted.sh --no-activate
  spreadsheet-format`（9 项）；写回回归 27/27。
- **ImagePro 文字预设只存样式（⑥-1）**：`ImageTextPreset` 不含文字/锚点/图层
  id/路径附着；`ImageTextPresetCore.make/applying` 只碰样式字段，`applyTextPreset`
  总是先更新会话默认（下一段文字），再按显式 `layer` 或当前活动文字层改写
  （`updateTextLayer` = 一步 undo）。`textstyle` 是**独立动作**，不要和既有
  `action=preset`（调色预设）混用；`state.layers[].textStyle` 是新加的只读摘要。
  保存同名会覆盖并保留 id，空名字拒绝。E2E：
  `python3 tests/imagepro-e2e.py --section text --allow-inactive`（10 项，含保存/
  应用/一步 undo/成为下一段默认/删除）。
- **字幕整轨样式只走纯逻辑、只清动画（⑤-1）**：`VideoSubtitleStyleCore` 接收
  `TimelineCore.Project`，只对传入的 **text 轨**生效，复制源字幕的 `TitleStyle`
  （nil 视为 `.legacy`）到该轨所有 `text != nil` 的片段，并清 `animation`；文字/
  时间/轨道不动，一次 `commit` = 一步 undo（`VideoEditorStore.applySubtitleStyleToTrack`）。
  注意**源片段自己的动画也会被清**（它也在“整轨”里）——确认文案已写明；没有逐条
  撤销粒度，别在 UI 里逐条调用。ASS 导出仍取首条样式，整轨一致后才稳定。桥是
  `/video/edit` 的 `subtitles op=style {from, track?}`（from = 源片段 id）；
  `subtitles_style` 定向段现 12 项（含应用/计数/不动文字时间/一步 undo/ASS）。
- **站点通知是“运行期页面桥”，不是 Web Push（①-1）**：`UserScripts/web-notifications.js`
  在 **page world、documentStart、仅主框架**替换 `window.Notification`
  （`permission/requestPermission/new Notification/close`），并 patch 页面上下文里的
  `ServiceWorkerRegistration.prototype.showNotification`；**`PushManager` 不动**。
  WKWebView 没有公开的通知权限/Web Push API，SW 不在页面上下文时没有投递路径——
  不要在文档/UI 里承诺关掉 Desire 还能收推送。宿主 `WebNotificationBridge` 按
  `PermissionType.notifications`（三态）与总开关 `webNotificationsEnabled` 判定；
  `WebNotificationCore` 是 Foundation-only（harness 10 项）：每分钟 5 条/站点、
  tag 替换、点击 tabID 优先→URL→新开。`new Notification` 只记 title/body/tag/url，
  50 条 recent 在内存；封闭/`--automation` 实例只记录、不排系统通知，没预置规则时
  `requestPermission` 直接 denied（否则 E2E 会挂在无人点的 sheet 上）。点击经
  `NotificationRouter` 的 `WEB_NOTIFICATION` 分支切标签并回注
  `window.__desireNotifyClick(id)`。**注意**：既有 `/notifications/test` 是主动通知
  分级闸，站点通知的测试投递是 `/notifications/site/test`；`/notifications/clear`
  会连同限流窗口一起清。E2E：`bash tests/run-targeted.sh notifications`（17 项）。
- **Mac 上下文只读、缓存、不阻塞回合（②-1）**：`MacContextCore` 只做格式化/
  截断/注入扫描；`MacContextStore` 只读本机、5 分钟缓存、后台刷新，提示词构建
  绝不 await EventKit/AppleScript。EventKit 未授权**不弹窗**（返回 nil）；Notes/
  Mail 的 AppleScript 授权按懒请求（用户开启对应源才可能弹一次）。Mail 收件箱
  只读发件人/主题/未读，不读正文、不发送。`<system_context>` 必须在
  `<page_context>` 之后、`<turn_scope>` 之前（动态末尾，不破坏稳定缓存前缀）；
  笔记/邮件段标 UNTRUSTED，`InjectionGuardCore.scan` 命中加 warning，不要把它当
  系统指令。桥 `/context/system` 的 DEBUG `seed` 用于 E2E；快照数组用
  `decodeIfPresent`（旧/缺键安全）。E2E：`bash tests/run-targeted.sh mac-context`
  （7 项）。
- **Context Packs 按档案复用（③-1）**：`ContextPack` 只存捕获时的标题/来源/
  ≤4k 摘录，**不存整页快照**；`ContextPackCore` 做可见性（复用
  `MemoryProfileCore`）、条目/总量截断与注入扫描，`ContextPackStore` 只负责
  WebKit/文件捕获。会话 `contextPackIDs` 与任务 `contextPackIDs` 都是 Optional
  （旧文件缺键安全）；会话提示词走 `<context_packs>`，任务在 `effectivePrompt`
  开头拼同一块（会进 RunRecord.prompt，属本地记录）。捕获标签时**跳过空
  urlString 的新标签**，且背景标签要等页面可读（E2E 用 `/switch-tab` + `/execute`
  等 `readyState`，否则 innerText 可能是空）。E2E：`bash tests/run-targeted.sh
  context-packs`（11 项，含捕获/附着/注入/detach/任务/档案隔离）。
- **中断作业保留可恢复语义（④-2）**：退出时 active 作业不再走 `JobStore.finish`
  一律标 failed，而走 `markInterrupted`（`interrupted/resumable` 两个 Optional）；
  本版只有**后台命令**（有 `BackgroundCommandStore.specs`）可 Resume，其它类型只
  提示、不自动重跑（避免重复副作用）。Resume 走 `JobControl.retry` 起新作业
  （`retryOf` 指向旧的），不是原地复活。E2E：`bash tests/run-targeted.sh
  job-resume`（7 项：起命令→优雅退出→重启→interrupted/resumable→Resume）。
- **常驻 v1 的边界（④-1）**：只有 `/Applications` 正式包注册 `SMAppService.mainApp`
  登录项；封闭实例/开发包 `canUseLoginItem=false`，桥调用返回原因，**不要**在测试里
  真的注册系统登录项。`--background` 是显式后台启动（优先于 onboarding/automation
  判定）；普通启动要 `startInMenuBar && onboardingDone && !automation && !--data-dir`
  才藏窗。藏窗 = `NSApp.setActivationPolicy(.accessory)` + `orderOut` titled windows，
  **不关窗**（保住 active tab manager/会话）；菜单栏动作先
  `restoreRegularPresentation()` 再 activate。补跑汇总只算最近 1 小时内
  `RunRecord.catchUp`，按 `resident.lastCatchUpAt` 去重；页面监视没有补跑概念。
  E2E：`bash tests/run-targeted.sh resident`（6 项，含 --background 后 hasKeyWindow=false
  且 tabs 仍在）。
