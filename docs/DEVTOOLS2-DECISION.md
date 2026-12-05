# DevTools 2.0 决策稿（v0.8.93 件 5，2026-12-05）

> 结论：**不做自绘 DevTools 2.0；改为两条小步（见 §4）**。理由是公开接口的边界——Sources
> 断点 / Timeline / Storage Audit 这类能力在 WKWebView 上没有公开 API，自绘等于维护一整套
> 私有接口适配层。本文记录依据、候选路线与成本，作为"候选池里不再反复评估"的结论。

## 1. 现状（代码实测）

- `Features/DevTools/`（Console / Network / Replay）：数据来自注入的 JS 与消息处理器，
  按标签页收敛（`DevToolsStore` 的 `TabScope`）；这是**自绘面板**，不是引擎级调试。
- 全仓没有 `isInspectable`：SDK 有公开接口
  （`WKWebView.h:691`，`NS_SWIFT_NAME(isInspectable)`，macOS 13.3+），应用未打开。
- 没有任何 `_WKInspector` / WebDriver / CDP 的使用或实验记录（`docs/ROADMAP.md` 的
  DevTools 2.0 只是候选条目，既往从未 spike）。

## 2. 候选路线与成本

| 路线 | 能力 | 接口 | 成本（人日） | 风险 |
|---|---|---|---|---|
| A. 打开 `isInspectable` + "用 Web Inspector 检查"入口 | 完整系统 Web Inspector（元素 / 网络 / 源码断点 / 存储 / 计时） | **公开**（macOS 13.3+） | 1–2 | 需要 Safari 的"开发"菜单（系统级开关；应用内给提示）。检查器是独立窗口，不能嵌入自绘面板 |
| B. 自绘 Sources / Timeline / Storage Audit | 面板内一体体验 | 无公开 API；需 `_WKInspector` 私有接口或 CDP over WebDriver | 15–30+，且每次系统升级要重新适配 | **高**：私有接口、不可回归测试、与 WebKit 版本强绑定 |
| C. 增强现有 Console/Network（保留） | 过滤、持久化、导出 HAR、与 Agent 工具联动 | 自有代码 | 2–3 | 低 |
| D. 内嵌私有 `_WKInspector` 视图 | 看起来"像浏览器 DevTools" | 私有 + 未文档化视图层级 | 10+ | 高（崩溃/白屏/审核与稳定性） |

## 3. 判定

- **A + C**：A 让"真调试"可用（断点、源码映射、性能），C 让日常查看不离开 Desire。
  A 的入口放"开发"菜单与右键菜单，文案说明"Web Inspector 由 Safari 提供，需要打开系统的
  Safari 开发菜单"。
- **B / D 不做**：私有接口适配层的维护成本与应用升级节奏不匹配；`_WKInspector` 在不同
  macOS 版本上行为不稳定，且没有回归测试手段（本仓没有 XCUITest/WebKit 单元测试面）。
- 若将来 Apple 把 Web Inspector 前端以公开 API 暴露（或 WebDriver 成为可嵌入组件），
  重新评估 B。

## 4. 建议的落地切片（**下一版再排**；本版只出结论，不写实现）

1. `WKWebViewConfiguration`/`WKWebView` 打开 `isInspectable = true`（仅 Debug 构建与
   自动化桥的 `--automation` 下；Release 保持关闭，避免用户侧零信任面扩大——默认关闭，
   设置 → 开发里可手动打开）。
2. 菜单/右键"用 Web Inspector 检查此页"：打开系统检查器，并给出"需要 Safari 开发菜单"
   的一行说明。
3. 现有 Console/Network 面板保持（已按标签页收敛）。

**验收**：Debug/封闭实例上 `isInspectable` 为真、Safari 开发菜单能看到页面；Release
默认关闭；设置项持久化；`/diag/health` 报当前是否可检查。**不做**：Sources/Timeline/
Storage Audit 的自绘实现。

## 5. 不做清单（长期）

- 自绘 Sources / Timeline / Storage Audit；CDP over WebDriver 的集成（未验证其稳定性，
  且与"浏览器本体"路线无关）。
- **新增**私有 `_WKInspector` 用法。

> **现状澄清（2026-12-05，v0.8.94 件 6 落地时复核）**：存量代码里已有一处受守卫的
> 私有调用——`BrowserWKWebView.requestInspector()` 用 KVC 取 `_inspector` 再
> `show`（0.3.x 起支撑「检查元素」菜单，`responds(to:)` 先探、键没了就静默返回）。
> 本版没有新增私有用法；新增的是公开 `isInspectable`（§4 的 A 路线）：Debug 与
> `--automation` 默认开、Release 默认关、设置 → Developer 可开，`/diag/health`
> 的 `webInspector` 报当前口径。"检查元素"在显示前会把当前页的 `isInspectable`
> 打开（即时生效），Safari「开发」菜单则按上面的开关列出页面。
