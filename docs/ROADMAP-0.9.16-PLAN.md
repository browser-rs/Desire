# v0.9.16 规划稿（2026-12-11）—— 扩展兼容与日常收口

> **状态**：规划中（推荐草案；用户尚未逐项拍板，先按本文默认值执行，随时可调）。
> 基线：v0.9.15 发版提交 `87fb57d8`（构建 **656**；云端 run `48702782887`，
> tag 由双架构构建全绿后创建）。版本号：**0.9.16**（0.9 段继续）。
> **主题分布**：①3 ②1 ③1 ④1 ⑤1 ⑥1 ⑦2 = **10 项**；⑧可靠性、⑨可发现性
> 贯穿；可选轨 ⑩ DPP = 本版无协议变更（只做盘点）、⑪ Website = 发版日清单 +
> 季度巡检、⑫ Rust = 本版无。
> **主方向（推荐）**：**扩展兼容与日常收口**。v0.9.14/15 已把迁移、PWA、
> 拼写、DPP 签名、常驻安全补齐；浏览器侧剩下的最大外部短板是**扩展生态的
> 兼容深度**——不是“能不能装”，而是装上后配置页打不开、`runtime.getURL`
> 不存在、content script 只注主框架且 `document_start` 不前置。
>
> **核实先于规划（已剔除“看起来缺、实际已有”）**：
> - 扩展 action popup 已存在（`Features/UserScripts/ExtensionPopupWebView.swift:6-46`、
>   `Features/Toolbar/Toolbar.swift:746-770`）；
> - `contextMenus` 已接线（`PluginContextMenuStore.swift`、
>   `PluginBackgroundRuntime.swift:174-204`）；
> - DNR 静态/动态规则已编译为 content rule list（`PluginDNRStore.swift:164-204`、
>   `DNRConverter.swift`）；`webRequest` 只有观察面；
> - 鼠标手势/超级拖拽已存在（`MouseGestureStore.swift:17-171`、
>   `super-drag.js`）；
> - 启动行为（继续会话/主页/页集/多窗口）与崩溃恢复已存在
>   （`TabBehavior.swift:8-18`、`SessionRestore.swift:135-203`）；
> - 下载并发/限速/QuickLook/拖到 Finder 已存在（`DownloadStore.swift:643-719`、
>   `DownloadPreviewSheet.swift`、`DownloadPanel.swift:1184-1195`）；
> - 命名工作区/会话快照已存在（`WorkspaceStore.swift:5-70`）；
> - 搜索引擎关键字与跨标签查找已存在（`SearchBangCore.swift:21-52`、
>   `CrossTabFindStore.swift`）；
> - VideoPro LUT、多轨混合、关键帧曲线、音频响度/ducking 已存在
>   （`ColorGrading.swift`、`GradedVideoCompositor.swift:207-235`、
>   `KeyframeCurveCore.swift`、`LoudnessCore.swift`）；
> - ImagePro 调整图层/智能滤镜、动作录制/回放已存在
>   （`ImageEditorDocument.swift:486-508`、`ImageActionReplay.swift`）；
> - PDF 页面 OCR 取文本已存在（`OCRToolEngine.swift:41-75`），缺的是可搜索输出。
>
> **不做（本版明确排除）**：Chrome Web Store 安装/审核、完整 MV3 service worker
> 语义、Web Push、Passkeys（Apple entitlement）、Developer ID/公证（外部账号）、
> 平滑滚动/双指灵敏度（WKWebView 无公开 API，JS 拦截滚轮会破坏页面语义）、
> 通用跨源 iframe 枚举（公开 API 不足）、WebRTC 网络层 kill switch（端上代理
> 大改，顺延）、指纹随机化、下载云端信誉、Gmail/Slack/Notion 连接器、SSO/团队、
> PPTX 主题/布局编辑、DOCX 修订写入、XLSX 图表写入、PSD SoLd 写入。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状 | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 标签/书签/历史/下载/PDF/阅读/同步/手势/工作区成熟；扩展配置与内容脚本生命周期不足；AirPlay 缺失 | 扩展 options/getURL/WAR、content script 生命周期、AirPlay | Chrome Web Store、MV3 全 API、平滑滚动（平台限制）、下载信誉 |
| ② Agent 基础 | 341 工具、渐进披露、记忆/技能/审批/预算/轨迹完整；价目靠手填、临时任务无总成本 | 内置价目表 + ad-hoc 多步成本预演 | 动态语义工具选择、上下文压缩 v2 |
| ③ 融合 | DPP 事件/签名/污点/审批完整；pageAction 执行前只有原始参数摘要 | pageAction 步骤预览（不改变执行语义） | 通用 iframe、通用页面撤销、出站动作扩展 |
| ④ 替人干活 | 定时/常驻/crew/研究/数据集完整；常驻仍单作业、一次唤醒只恢复一个 | 常驻多作业并发（默认 2） | 跨设备接力、任务模板市场 |
| ⑤ VideoPro | 多机位/关键帧/调色/多轨/字幕完整；无 clip 蒙版 | 形状蒙版 + Vision 主体抠像（采样/跟踪） | 手动贝塞尔 rotoscoping、嵌套序列、音频 EQ/压缩 |
| ⑥ ImagePro | 图层/蒙版/效果/批量/PSD 导出完整；调整层导出被拍平 | PSD 调整层写回（曲线/色阶/色相饱和度/亮度对比度） | PSD SoLd 写入、智能滤镜栈、矢量蒙版 |
| ⑦ 办公 | DOCX/PPTX/XLSX/PDF/Markdown 主干齐全；XLSX 图表不显示、PDF 扫描件不可搜索 | XLSX 图表读取/预览、PDF OCR 可搜索导出 | XLSX 图表写入、PPTX 主题/布局、DOCX 修订写入、PDF 表单创建 |

### 0.2 范围守卫

- **必做（P0）**：①-1 扩展配置页与资源 URL；①-2 content script 生命周期；
  ④-1 常驻多作业并发；⑦-2 PDF OCR 可搜索导出。
- **应做（P1）**：②-1 内置价目 + ad-hoc 预演；⑤-1 Video 蒙版/抠像；
  ⑦-1 XLSX 图表读取。
- **可裁剪（按此顺序）**：
  1. ①-3 AirPlay 输出（独立小项，容量不足先顺延）；
  2. ⑥-1 PSD 调整层写回（先只做曲线/色阶，色相/亮度再顺延）；
  3. ③-1 pageAction 步骤预览（审批原文已可见，预览是增强）；
  4. ⑦-1 XLSX 图表（先只读折线/柱状/饼图，其他类型显示“不支持”）；
  5. ⑤-1 Video 主体跟踪（先只做形状蒙版 + 单帧主体分割）；
  6. ②-1 ad-hoc 多步预演（先做内置价目 + 单回合区间）；
  7. ④-1 并发上限从 2 降到 1（保留队列与租约隔离，并发顺延）。
- **绝不**：为扩展兼容引入 WebKit 私有 API；用 JS 拦截滚轮伪造平滑滚动；
  为了“像 Chrome”而放宽扩展权限/签名；把“没装 Key/没授权”写成产品 bug；
  在 PDF OCR 里覆盖源文件；在并发改造中放弃每作业租约/账本/预算。

### 0.3 拍板状态

用户尚未逐项回答 2026-12-11 的四个问题。本文按证据给出**推荐默认**；
“已拍板”一栏在用户确认后补日期与原话。未确认前：

- 主方向按 **扩展兼容与日常收口** 执行；
- 七个主题按上表落点；裁剪顺序按 §0.2；
- 细节默认值见文末“开放问题”。

### 0.4 交付清单（规划）

| 项 | 定向检查 | 规划断言数 |
|---|---|---:|
| ①-1 扩展配置页与资源 URL | `extension-options` | ~24 |
| ①-2 content script 生命周期 | `extension-content-scripts` | ~18 |
| ①-3 AirPlay 输出 | `media-airplay` | ~8 |
| ②-1 内置价目 + ad-hoc 预演 | `agent-cost` | ~18 |
| ③-1 pageAction 步骤预览 | `page-action-preview` | ~12 |
| ④-1 常驻多作业并发 | `resident-concurrency` | ~22 |
| ⑤-1 Video 蒙版/抠像 | `video-mask` | ~18 |
| ⑥-1 PSD 调整层写回 | `psd-adjustment` | ~16 |
| ⑦-1 XLSX 图表读取 | `xlsx-chart` | ~16 |
| ⑦-2 PDF OCR 可搜索导出 | `pdf-ocr` | ~18 |

数字是规划目标，实施后按实际回填；不为凑数拆断言。

### 0.5 依赖顺序

```text
①-1 扩展 origin/WAR ──┬─> ①-2 content script 生命周期（共享 manifest/资源层）
                       └─> ③-1 pageAction 预览（无硬依赖，可并行）
②-1 价目/预演 ─────────> ④-1 并发（预算按作业隔离）
⑤-1 Video 蒙版 ────────> 复用 GradedVideoCompositor/ Vision
⑥-1 PSD 调整层 ────────> 复用 PSDWriterCore/PSDLayerParser
⑦-1 XLSX 图表 ─────────> 复用 Office zip/XML 解析
⑦-2 PDF OCR ───────────> 复用 Vision OCR + PDF 渲染
```

纯逻辑核心全部 Foundation-only 先行；每个 Store/UI 项独立提交，不把多主题
捆在一个 commit 里。

---

## 一、浏览器基础能力

### ①-1 扩展配置页与资源 URL（P0 · 旗舰）

**用户场景**：用户从 Chrome 迁来一个密码管理器/翻译/笔记扩展。图标能显示、
popup 能打开，但：
- 扩展没有“设置”入口——`options_page`/`options_ui` 不被解析，用户无法配置；
- popup 里点“打开设置”调用 `chrome.runtime.openOptionsPage()` 直接报 undefined；
- 扩展用 `chrome.runtime.getURL("icons/active.png")` 加载图标/字体/WASM 全部失败；
- 页面脚本通过 `web_accessible_resources` 引用扩展图片时 404。
结果：扩展“装上了但没法用”，用户退回 Chrome。

**现状依据**：
- action popup EXISTS：`ExtensionPopupWebView.swift:6-46`、`Toolbar.swift:746-770`；
- `options_page`/`options_ui` **MISSING**：全仓零命中；安装器只解析文档化子集
  （`MSExInstaller.swift:7-8`）；插件详情只有权限/编辑/目录
  （`PluginPanel.swift:88-96`）；
- `runtime.getURL` **MISSING**：`webext-api.js:288-332` 只有 id/getManifest/
  events/messaging；`getManifest` 是硬编码 stub；
- `web_accessible_resources` **MISSING**：全仓零解析；包内资源只为
  `scripting.files` 复制（`PluginResources.swift:6` 注释）；
- 扩展资源目前通过 `popupBaseOrigin`/内联 HTML 绕开（`ExtensionPopupWebView.swift:43-45`），
  没有扩展 origin，也没有路径访问控制。

**设计契约**：
- Manifest 模型（Optional，旧包缺键安全）：
  - `optionsPage: String?`（`options_page`）；
  - `optionsUI: OptionsUI?`（`options_ui.page`、`open_in_tab`，缺省 true）；
  - `webAccessibleResources: [WAREntry]`（字符串数组或
    `{resources:[…], matches:[…]}` 对象数组，两种都收）。
- `ExtensionManifestCore`（Foundation-only）：解析/归一化上述字段；
  `WAREntry.matches` 缺省 `<all_urls>`；路径不允许 `..`、绝对路径、空段。
- 资源服务：新增 `ExtensionResourceSchemeHandler`（`WKURLSchemeHandler`）：
  - `desire-extension://<uuid>/<path>`：扩展页面（popup/options）专用，可读包内
    全部资源；
  - `desire-war://<uuid>/<path>`：页面/内容脚本专用，只允许
    `web_accessible_resources` 命中的路径；其余 403；
  - 两个 scheme 都在 `WebView`/`ExtensionPopupWebView`/`ExtensionOptionsWindow`
    的 configuration 里注册；路径做标准化与包根约束，MIME 按扩展名映射，
    未知类型 `application/octet-stream`。
- `webext-api.js`：
  - `runtime.getURL(path)` → `desire-extension://<uuid>/<normalized path>`；
  - `runtime.openOptionsPage()` → RPC `openOptionsPage`；无 options 页时
    reject `Error: this extension has no options page`；
  - popup/options 里的 `chrome.runtime.getManifest()` 返回真实 manifest 子集
    （name/version/manifest_version/action/options_ui/web_accessible_resources）。
- UI：插件详情增加「Options…」（仅当 manifest 有配置页）；打开独立窗口
  `ExtensionOptionsWindow`（复用 `ExtensionPopupWebView` 的 RPC/页面世界注入，
  但窗口尺寸按 options 页自适应，`open_in_tab` 时用普通标签页打开扩展 origin）。
- 权限：options 页与 popup 同等 RPC 面；不因 options 页放宽 host 权限。
- 桥：`GET /plugins` 增加 `hasOptionsPage/optionsPage`；`POST /plugins/options`
  `{id}` 打开配置页（自动化测试用；不暴露任意路径）。

**实现拆解**：
1. `ExtensionManifestCore` + WAR 归一化 + 路径校验，进 harness；
2. `ExtensionResourceSchemeHandler` + 两个 scheme 注册；
3. `webext-api.js` getURL/openOptionsPage/getManifest；
4. `ExtensionOptionsWindow` + 插件详情入口 + 桥；
5. E2E fixture：带 options 页、WAR 图标、非 WAR 私有文件的扩展。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | options_page/options_ui 两种写法、WAR 字符串/对象、路径穿越拒绝、缺键安全 |
| 定向 E2E | 装 fixture → Options… 打开并显示配置页；`getURL` 返回可加载 URL；WAR 图片在页面可加载；非 WAR 路径 403；`..` 403；无 options 页时 openOptionsPage 报错 |
| 回归 | 现有 action popup、contextMenus、DNR、storage、nativeMessaging 不受影响；旧 manifest 缺键仍可安装 |
| 安全 | 扩展页面不能读别的扩展目录；WAR 只暴露清单内路径；日志不打印用户文件路径 |

**风险与回退**：自定义 scheme 在 WebKit 里对 fetch/CORS 的行为与 http 不同；
popup 已用 `loadHTMLString` 绕开，options 页优先用 scheme；若 scheme 在
`WKWebView` 页面世界不可用，回退为 `desire-war://` 只服务 WAR、options 页用
本地临时目录 + `loadFileURL`（读权限仅该目录）。WAR 无法识别发起者时按“路径
白名单”执行，这是比 Chrome 更严的近似，需在 UI 说明。

**依赖**：无；①-2 共享 manifest/资源层。

---

### ①-2 content script 生命周期保真（P0）

**用户场景**：用户装的阅读器/去广告/翻译扩展依赖 `run_at: document_start`
在页面脚本之前改 DOM，或需要注入所有 iframe。Desire 现在统一在页面加载完成后
才注入、只注主框架，扩展“看起来装了但不生效”，控制台还报自己的初始化顺序错。

**现状依据**：
- 安装器把所有 `content_scripts` 块合并成**一份** pattern 列表 + **一份** JS +
  **最后一个** `run_at`（`MSExInstaller.swift:213-239,320-322`）；
- `all_frames`/`exclude_matches`/`include_globs`/`<all_urls>` 不解析；
- 注入发生在页面 finish 之后（`BrowsingActions.swift:896-898`、
  `ContentView+WebViewFactory.swift:138`），`runAt` 只加 0/60/200ms 延迟
  （`PluginStore.swift:180-206`）；
- 因此 `document_start` 不是真前置，iframe 永远收不到脚本。

**设计契约**：
- `PluginContentScript`（Model，Codable）保留每个块：
  `matches`、`excludeMatches`、`runAt`（document_start/document_end/
  document_idle）、`allFrames`、`js`、`css`；旧 Plugin 的合并字段只用于迁移，
  新安装按块存。
- 注入器：
  - 每个块生成一个 `WKUserScript`：
    - `document_start` → `.atDocumentStart`；`document_end` → `.atDocumentEnd`；
    - `document_idle` → `.atDocumentEnd` + 现有 idle 调度；
    - `forMainFrameOnly = !allFrames`；
  - 脚本外层是 dispatcher：检查 `location.href` 是否命中 `matches` 且不在
    `excludeMatches`；主框架块在 iframe 里直接 return；命中后才执行原 JS；
  - CSS 同样按块注入（`<style data-desire-plugin=…>`），支持 document_start。
- `matches` 编译：支持 `*://*/*`、`https://*.example.com/*`、`<all_urls>`；
  不支持 Chrome 的 `include_globs`（本版忽略并 warning）。
- 顺序：同一 run_at 内按 manifest 块顺序；多个扩展按安装顺序。
- 兼容：旧包（只有合并字段）迁移为一个块，行为不变；`run_at` 旧值映射。

**实现拆解**：
1. `PluginContentScriptCore`（matches 匹配/排除/路径归一化）+ harness；
2. Plugin 模型/安装器按块存储 + 旧数据迁移；
3. `PluginStore` 注入器改为按块 `WKUserScript`（start/end/idle）；
4. E2E fixture：document_start 哨兵、iframe 哨兵、两个不同 match/run_at 的块。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | `*://*/*`/子域/`<all_urls>`/exclude 匹配；路径归一化；旧合并字段迁移 |
| 定向 E2E | document_start 脚本在页面首段脚本之前执行；all_frames 块在 iframe 内执行；两个块各按自己的 match/run_at 注入；exclude 页面不注入；CSS 在 start 生效 |
| 回归 | 现有扩展（单块）仍注入；DNR/contextMenus/storage 不受影响；页面性能无明显回退 |
| 安全 | 脚本只来自已安装扩展；不把扩展 JS 注入到 `desire://`/设置页等内部页面 |

**风险与回退**：`WKUserScript` 的 documentStart 在部分页面早于 `<head>`，
扩展若假设 DOM 已存在会报错——这是 Chrome 同款语义，dispatcher 不额外兜底；
若某扩展因此坏掉，UI 提供“按旧方式（finish 后注入）”兼容开关（默认关）。

**依赖**：①-1 的 manifest/资源层；可与 ①-1 同批。

---

### ①-3 AirPlay 输出（P2）

**用户场景**：用户在 Desire 里看本地视频/VideoPro 成片，想投到 Apple TV；
现在只能整屏镜像，没有输出选择。

**现状依据**：全仓 `AVRoutePicker`/`AirPlay` 零命中；本地媒体播放器是
AVPlayerLayer + PiP（`MediaViewerView.swift:915`、`MediaPlayerModel.swift:314-320`），
Now Playing 已接（`:54-88`），但没有路由选择。

**设计契约**：
- `MediaViewerView`/VideoPro 播放器工具条加 `AVRoutePickerView`
  （`AVRoutePickerViewDelegate` 可选），`AVPlayer` 自动走选中路由；
- 记住上次路由由系统负责，不写自定义偏好；
- **只承诺本地 AVPlayer 播放**；WKWebView 内网页视频的 AirPlay 由 WebKit 控件
  决定，不在本项承诺（UI 不误导）。
- 桥：`GET /media/route` 返回当前路由名称/类型（只读，测试用）。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| 定向 E2E/快照 | 播放器工具条出现路由按钮；点击弹出系统路由面板（离屏快照可拍按钮，系统面板不拍） |
| 回归 | 本地播放/PiP/Now Playing 不受影响；无路由时按钮仍显示但面板为空 |
| 边界 | 网页 `<video>` 不出现 Desire 自绘按钮；不宣称网页视频 AirPlay |

**风险与回退**：无 Apple TV 时无法真机验证投送，只能验证按钮/路由 API 调用；
发版记录写“未真机投送”。若 AVRoutePickerView 在后台/锁屏不可用，按系统行为。

**依赖**：无。

---

## 二、Agent 基础能力

### ②-1 内置价目表 + ad-hoc 多步成本预演（P1）

**用户场景**：用户接了一个网关，模型名带回日期后缀（`gpt-4o-2024-08-06`），
成本 chip 永远是空的；每次都要手填单价。另一个场景：用户让 Agent 做一次
“调研 20 个页面并汇总”的临时任务，输入框只显示首条输入成本，不知道整趟
大概多少钱。

**现状依据**：
- `ModelPrice.swift:5-7` 明确“价目由用户输入，不内置”；
  `modelPrices` 只从磁盘/设置/导入/桥来（`AgentPreferenceStore.swift:270-272,803`）；
- 精确匹配 `price(forModel:)`（`:350-353`），日期后缀直接 miss；
- 单回合输入预演 EXISTS（`CostPreflightCore.swift:5-11`、
  `AgentSessionStore.swift:648-657`），定时任务中位数预演 EXISTS
  （`TaskCostForecastCore.swift:34-73`），**ad-hoc 多步** MISSING；
- 规划稿已两次顺延（`ROADMAP-0.9.15-PLAN.md:799`）。

**设计契约**：
- `ModelPriceCatalogCore`（Foundation-only）：
  - 内置常见模型价目（输入/输出 每 1M token，USD）：OpenAI GPT-4o/4.1/o 系列、
    Anthropic Claude 3.5/4、DeepSeek V3/R1、Zhipu GLM、Qwen、Gemini；
  - 归一化匹配：小写、去 provider 前缀（`openai/`）、去日期后缀
    `-YYYY-MM-DD`/`-YYYYMMDD`/`-latest`/`-preview`，再精确匹配；
  - 别名表（`gpt-4o` → `gpt-4o-2024-08-06` 的当前价）；
  - 用户 `modelPrices` **优先**于内置；UI 显示“Built-in / Custom”来源；
  - 未命中返回 nil（不猜）。
- `AdHocCostForecastCore`（Foundation-only）：
  - 输入：prompt 字符数、当前 scoped 工具 schema 字符数、最近 chars/token
    校准、模型价目、可选预计步数；
  - 输出：输入 token 区间、输出 token 区间（按 `maxOutputTokens` 与
    典型 0.5–1.5x）、总成本区间；未知价目 → 只给 token 区间；
  - 不阻塞发送；输入框下方 chip 显示 `≈$0.03–0.08 · 3–6 steps`，点击展开明细。
- 预演只做“临时多步”提示，不改预算/审批；预算硬停仍走既有
  `CostBudgetMonitor`。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 日期后缀/前缀/latest 匹配；用户覆盖优先；未知模型 nil；区间计算单调；零价目不显示 $ |
| 定向 E2E | 设 `gpt-4o-2024-08-06` → chip 有价；设自定义价 → Custom 覆盖；未知模型只显示 token；长 prompt + 多工具 → 区间变宽 |
| 回归 | 单回合预演/定时任务预演/预算硬停/成本账本不受影响；无价目时静默 |
| 安全 | 价目只是估算，不写账本；不把内置价当账单 |

**风险与回退**：内置价会过期——随版本更新表，UI 标注“估算，以服务商账单为准”；
用户可一键清空内置（只用自定义）。若某网关计价单位不同，不猜，显示未知。

**依赖**：无；④-1 的每作业预算可复用价目。

---

## 三、浏览器 + Agent 融合

### ③-1 pageAction 步骤预览（P2）

**用户场景**：Agent 对一个购物/表单页执行 `pageAction`，审批卡只显示
`{"name":"checkout","args":{...}}` 原始 JSON。用户不知道它要点哪些按钮、填哪些值，
只能盲批或拒绝。

**现状依据**：`pageAction` 的 DSL 在工具执行器里逐步执行；审批摘要来自
`argumentsSummary`（原始参数），没有解析步骤；`PageEventPolicy` 只给事件提示。
现有 `previewFormFill` 有表单预览，但 pageAction 没有。

**设计契约**：
- `PageActionPreviewCore`（Foundation-only）：解析 `pageAction` 的 run 步骤
  （`click`/`fill`/`select`/`waitForText`/`press` 等已有 DSL），输出
  `[StepRow]`：序号、动作、目标（selector 的可读化）、值摘要（密码/支付字段
  脱敏）、是否 outbound/danger。
- 审批卡在原始参数上方显示步骤表；超过 8 步折叠“还有 N 步”；selector 过长
  截断；值只显示前 80 字符。
- **不改变执行**：不新增 dry-run，不自动跳过审批；只是让审批可读。
- 桥：`POST /dpp/action-preview {name,args}` 返回步骤行（只读；自动化测试用）。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 步骤解析顺序、未知动作降级、密码/支付值脱敏、长 selector 截断 |
| 定向 E2E | 多步 pageAction 审批卡出现步骤表；outbound 步骤有标记；拒绝后不执行 |
| 回归 | pageAction 执行语义/审批/DPP effects 不变；现有表单预览不受影响 |
| 安全 | 预览不泄露密码/卡号；不把页面正文塞进审批标题 |

**风险与回退**：DSL 演进时预览解析可能落后——未知动作显示“未知步骤（原样）”，
不阻断执行；若预览解析失败，退回原始参数摘要。

**依赖**：无。

---

## 四、浏览器替人干活

### ④-1 常驻多作业并发（P1）

**用户场景**：用户设了两个定时任务（早报 + 竞品监控），又在离开前让 Agent
跑一个后台研究。唤醒后只恢复/执行了第一个，第二个报“another background job
is running”，要等下一次唤醒；用户回来发现少了一半工作。

**现状依据**：
- `BackgroundAgentRunner` 明确“同一时刻只跑一个”（`:9`），`isBusy` +
  `currentJobID` 单槽（`:61-63`），第二个 job/resume 直接拒绝（`:104-106,178-180`）；
- `ResidentJobCoordinator` 一次唤醒只恢复一个（`:41-61`，注释 `:59-60`）；
- `nextResumeFire` 只给单个 now+10s（`ResidentJobStore.swift:129-140`）；
- 调度器会把多个 due 任务投给单槽 runner，后到的失败而不是排队
  （`AgentScheduler.swift:1014-1031,1104-1107`）。

**设计契约**：
- `BackgroundAgentRunner` 改为 `runs: [UUID: Run]` + `maxConcurrent`
  （设置 `agent.background.maxConcurrent`，默认 2，范围 1–3）；`isBusy` 改为
  `runs.count >= maxConcurrent`；每个 Run 独立 session/checkpoint/ledger/lease。
- 调度器：due 任务先入队；有空槽即启动，满槽排队（不失败）；队列持久化到
  `resident-queue.json`（原子写，重启恢复）。
- `ResidentJobCoordinator`：一次唤醒恢复最多 `maxConcurrent` 个可恢复作业；
  `nextResumeFire` 支持多个最近到期时间。
- 预算：每作业独立 token/成本预算；全局日/月硬停仍生效；并发作业共享
  `CostBudgetMonitor` 的账本但按 jobID 归属。
- UI：Jobs 面板按作业显示运行/排队/待批；顶部显示“2/2 运行中，1 排队”。
- 进程测试：两个作业同时跑 → 各自租约/账本 → SIGKILL → 重启 → 两个都恢复且
  不重复副作用；第三个作业排队。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 队列排序、maxConcurrent 钳制、恢复选择、预算按作业归属 |
| 定向 E2E/进程 | 两作业并发运行；第三排队；租约互斥；SIGKILL 后两作业恢复；无重复工具调用 |
| 回归 | 单作业路径/审批续跑/唤醒退出/DPP drain/事件预算不变 |
| 性能 | 两作业并发时主线程无 >1s 卡顿；内存增量可接受（记录） |

**风险与回退**：并发会放大模型/网络/内存压力——默认 2，设置可降 1；共享
`WKWebView` 的作业必须串行（窗口级工具），只允许无窗口/离屏作业并发；
若出现竞态，回退单槽并保留队列（排队不失败）。

**依赖**：v0.9.13 检查点/账本/租约；v0.9.15 看门狗；②-1 价目（可选）。

---

## 五、VideoPro

### ⑤-1 形状蒙版 + 主体抠像（P1）

**用户场景**：创作者要给车牌/路人打码，或把人物从背景里抠出来做画中画；
现在只有色度键（chroma key）和自动重构的主体框，不能对单个 clip 做局部处理。

**现状依据**：
- `Clip` 有 `colorGrade/chromaKey/crop/blend/keyframes`，**没有 mask 字段**
  （`TimelineCore.swift:20-100`）；
- Vision 主体蒙版只用于 auto-reframe 的 bbox 采样（`VideoProCommands.swift:1479-1485`）；
- 合成器支持多轨/混合/LUT（`GradedVideoCompositor.swift:207-235`），可挂 mask。

**设计契约**：
- `ClipMask`（Codable，Optional）：
  - `shape: rect|ellipse|path?`（本版 rect/ellipse；path 预留）；
  - `rect/ellipse` 归一化到 clip 画面（0–1），支持 feather（0–100px）、
    invert、opacity；
  - `subject: Bool`（Vision 主体分割，按采样帧生成 mask）；
  - `tracking: [MaskKeyframe]`（time + rect/ellipse 参数；线性/缓动）；
  - 旧工程缺键 = 无蒙版。
- 渲染：`GradedVideoCompositor` 在 clip 层应用 CI 蒙版（`CIImage` mask +
  `CIBlendWithMask`），feather 用高斯模糊；蒙版在调色/混合之前或之后需固定
  顺序（先蒙版后调色，避免颜色溢出）。
- UI：检查器“Mask”段；画布上拖矩形/椭圆、羽化/反转滑杆；“Track Subject”
  按钮按 ~2fps 采样 Vision，写入关键帧；一键清除（一次 undo）。
- 命令：`editVideoPro mask {op:set|clear|track, id, shape?, rect?, feather?, invert?, subject?}`；
  桥 `POST /video/edit` 复用。
- 不做：手动贝塞尔 rotoscoping、逐帧手绘、遮挡物跟踪。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 蒙版参数归一化/羽化/反转；关键帧插值；旧工程缺键；rect/ellipse 边界钳制 |
| 定向 E2E | 导出带矩形蒙版的帧，蒙版外像素透明/被遮；羽化边缘渐变；主体蒙版生成关键帧；clear 恢复 |
| 回归 | 无蒙版项目导出逐像素不变；色度键/多轨/调色/字幕不受影响 |
| 性能 | 4K 单帧合成构建不超过基线 2x；采样不超过 60 帧 |

**风险与回退**：主体分割在运动/遮挡下抖动——只写采样帧关键帧并线性插值，
不承诺逐帧完美；用户可手动改矩形。蒙版与色度键同时存在时先蒙版后键控，
顺序写入文档。

**依赖**：Vision 主体分割（已有）；GradedVideoCompositor。

---

## 六、ImagePro

### ⑥-1 PSD 调整层写回（P2）

**用户场景**：设计师在 Desire 里调了曲线/色阶，导出 PSD 回 Photoshop 继续做；
现在调整层被拍平成像素，回到 PS 里不能再改，往返一次就损失可编辑性。

**现状依据**：
- `PSDWriter.swift:5,49-53` 明确跳过调整层；
- `PSDWriterCore` 只写像素层/蒙版/组（`:208-209`）；
- 读取端只解析 SoLd/SoLE 元数据（`PSDLayerParser.swift:181-183`），
  不解析 adjustment 键；
- UI 导出时提示“调整层会被拍平”（`ImageEditorView.swift:1453`）。

**设计契约**：
- `PSDAdjustmentCore`（Foundation-only）：
  - 支持类型：曲线（`curv`）、色阶（`levl`）、色相/饱和度（`hue2`）、
    亮度/对比度（`brit`）；
  - 参数编码：曲线控制点、色阶输入/输出黑白色标/Gamma、色相/饱和度/明度、
    亮度/对比度；
  - `8BIM` 键写入 layer extra；调整层无像素 channel（只保留透明/无）；
  - 读取端解析这些键 → `Layer.adjustment`，回读参数。
- `PSDWriterCore.Layer` 增加 `adjustment: PSDAdjustment?`；无像素层允许
  `rgba` 为空；合成预览仍用编辑器当前像素。
- `PSDLayerParser` 对无像素但有 adjustment 的层不再 warning 跳过，返回
  adjustment 元数据（仍无 bitmap，导入时建成调整图层）。
- 验收以“自家 parser 往返 + ImageIO 合成”为下限；不承诺 Photoshop 全兼容，
  但 `8BIM` 键按公开规范写。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 四种 adjustment 编码/解码往返；曲线点排序；无像素层合法；旧文件无键 |
| 定向 E2E | 含曲线/色阶调整层的工程导出 PSD → 重开 → 调整层参数一致；像素层不变；组结构不变 |
| 回归 | 无调整层导出逐字节/像素不变；蒙版/组/裁剪/混合不变 |
| 兼容 | 不支持的类型（色相除外）导出时降级拍平并 warning，不写坏包 |

**风险与回退**：Photoshop 对 `8BIM` 细节敏感——先只写四种高置信类型；
解析失败保持拍平，不阻断导出；写入前 `.psd.bak`，写后 `unzip -t`/ImageIO 校验。

**依赖**：PSDWriterCore/PSDLayerParser。

---

## 七、办公能力

### ⑦-1 XLSX 图表读取/预览（P1）

**用户场景**：分析师打开一份销售报表，里面已经有柱状图/折线图；Desire 只显示
数值网格，图表完全不见，用户以为文件坏了。

**现状依据**：
- `SpreadsheetReader.swift:5-11` 只读单表缓存值/公式/显示格式；
- `SpreadsheetXLSXWriter.swift:3-8` 只写最小 sheetData，无图表；
- 查看器“Chart with AI”只是把单元格发到白板（`SpreadsheetViewerView.swift:430-438,713`）；
- 全仓无 `xl/charts` 解析。

**设计契约**：
- `XLSXChartCore`（Foundation-only）：
  - 解析 `xl/charts/chartN.xml`：chart type（bar/line/pie/area/scatter）、
    title、series（name、categories ref、values ref）、legend；
  - 解析 `xl/drawings/drawingN.xml` + rels：chart 锚定的 sheet/单元格区域；
  - 解析 `xl/workbook.xml`/rels：sheet 名与 chart 的映射；
  - 解析 series 的 `c:f` 引用到具体 sheet 范围，按需从缓存值取数（不重算公式）；
  - 不支持的类型（3D/组合/股票等）返回 `unsupported` 与原因。
- 查看器：在 sheet 网格上方/右侧显示图表卡片；用 SwiftUI Canvas 画
  柱/线/饼（不引入 WebView）；series 图例、轴标签、空数据提示。
- 只读：不改写工作簿；导出仍走现有值级导出。
- 桥：`GET /spreadsheet/charts?path=` 返回图表元数据（测试/自动化）。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | chart XML 解析、series ref 解析、sheet 映射、 unsupported 原因、缺失缓存值 |
| 定向 E2E | fixture 工作簿含柱/线/饼 → 查看器显示 3 个图表；series 数值与单元格一致；无图表文件空态 |
| 回归 | 单元格编辑/公式/保存/CSV 导出不受影响；大表加载时间不明显增加 |
| 兼容 | 加密/损坏/无 chart part 的文件回退为纯网格并提示 |

**风险与回退**：图表 XML 方言多——先支持最常见的 2D bar/line/pie/area；
解析失败只隐藏图表，不阻断表格；不做图表写入（下一版）。

**依赖**：现有 zip/XML 读取；Office 查看器。

---

### ⑦-2 PDF OCR 可搜索导出（P1）

**用户场景**：用户收到扫描合同/发票 PDF，想用 ⌘F 或 Spotlight 搜里面的文字；
现在只能跑 OCR 得到一份 `.txt`，PDF 本身仍不可搜索。

**现状依据**：
- `OCRToolEngine.swift:41-75` 对渲染页跑 Vision，返回每页文本；
- 工具只保存 `OCR.txt`（`ToolsDocumentViews.swift:991-992`）；
- PDF 批处理只有 merge/split/extract/rotate（`PDFBatchCore.swift:8-17`）；
- 图像→PDF 只画栅格（`PDFToolEngine.swift:182-223`），没有文本层。

**设计契约**：
- `PDFOCRCore`（Foundation-only，纯逻辑）：
  - 页面/文本块/坐标模型；Vision 归一化框（左下原点）→ PDF 坐标转换；
  - 文本层字体大小按框高估算、水平缩放适配框宽；最小字号钳制；
  - 输出计划：每页原图 + 不可见文本块；加密/锁定/签名域拒绝。
- `SearchablePDFWriter`（AppKit/CoreGraphics）：
  - 用 `CGPDFContext` 新建 PDF；每页画原页位图；
  - `CGContext.setTextDrawingMode(.invisible)` 画 OCR 文本（可选 `textRenderMode 3`）；
  - 文本块按 Vision 行/词粒度；不改变页面视觉；
  - 输出必须是新文件（不覆盖源），写后 PDFKit 打开校验页数与文本。
- UI：PDF 工具条“Make Searchable…”→ 选输出；进度/取消；完成后提示
  “已生成可搜索副本（原文件未改）”。
- 桥：`POST /pdf/ocr-searchable {path, output}`；`GET /pdf/ocr/status`。
- 语言：跟随 Vision 自动识别；支持中英混排；失败页保留图像、不写空文本层。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 坐标转换、字号/缩放钳制、加密/签名拒绝、输出名/不覆盖 |
| 定向 E2E | 扫描 PDF fixture → 输出 PDF 页数一致；PDFKit `string` 含关键字；`findString` 命中；页面渲染像素与原页近似 |
| 回归 | 现有 OCR 文本导出、PDF 合并/拆分/注释/flatten 不受影响 |
| 边界 | 纯图片无文字 → 输出可打开、无文本层；加密 PDF 拒绝；输出路径已存在拒绝 |

**风险与回退**：不可见文本可能影响复制顺序——按行排序写；字体不含中文字形时
用系统字体 + 不可见模式（不渲染，但文本可提取）；若 PDFKit 校验失败，删除输出
并报错。发版记录写“以 PDFKit 查找为准，不承诺 Adobe 全兼容”。

**依赖**：Vision OCR（已有）；PDF 渲染管线。

---

## 可选轨道

### ⑩ DPP（本版无协议变更）

- 本版不做 DPP 协议/适配器/Studio 新功能；只做一次盘点：签名/信任/版本钉
  文档与 `DPP-IMPLEMENTATION-STATUS.md` 的“未签名包”旧结论保持一致。
- 规划稿记录“本版无 DPP 变更”，不占七主题配额。

### ⑪ Website（发版日清单 + 季度巡检）

- 发版日按 `VERSION-PLANNING.md` §4.2 跑：版本号四处、下载链接、SHASUMS、
  What's New、FAQ JSON-LD、sitemap、llms.txt。
- 本版做一次季度巡检：首页/下载/FAQ/DPP 页的可访问性（对比度、键盘）、
  JSON-LD 有效性、死链、`llms.txt` 与当前版本一致。
- 巡检发现的问题只修站点，不挤占产品条目；大改另开任务。

### ⑫ desire-tools（Rust，本版无）

- 本版容量集中在扩展兼容、并发与编辑器，不新增 Rust 提取器/工具。
- 现有 sidecar 的 CI/发版门不变；若实现 ⑦-2 时发现 Vision 之外需要 Rust
  预处理，再单独立项，不临时塞进本版。

---

## 贯穿：可靠性与可发现性

- **可靠性**：
  - ①-1/①-2 的扩展 fixture 必须覆盖旧包迁移、WAR 拒绝、iframe/start 时序；
  - ④-1 必须有进程级 SIGKILL/重启/双作业测试，证明不重复副作用；
  - ⑥-1 的 PSD 写出必须 `.bak` + 自家 parser 往返 + ImageIO 可读；
  - ⑦-2 的输出必须 PDFKit 可打开、可查找，失败删除半成品。
- **可发现性**：
  - 新工具（mask/pageAction preview/xlsx charts/pdf ocr）进 `toolDefs` 索引与
    能力页；桥端点描述同步 `BRIDGE.md`；
  - 新 UI 三语 + AX label；设置搜索登记“扩展配置/并发上限/价目来源”；
  - What's New 0.9.16 ≥3 条（扩展兼容、并发、编辑器各一条）；
  - 错误文案统一 `Error: ` 前缀，不把内部路径/密钥写进回执。

---

## 统一验证矩阵

| 层 | 入口 | 覆盖 |
|---|---|---|
| harness | `bash tests/run.sh` | manifest/WAR/内容脚本匹配、价目/预演、pageAction 预览、队列/并发、蒙版、PSD adjustment、chart XML、OCR 坐标 |
| 定向 E2E | `bash tests/run-targeted.sh <area>` | extension-options、extension-content-scripts、media-airplay、agent-cost、page-action-preview、resident-concurrency、video-mask、psd-adjustment、xlsx-chart、pdf-ocr |
| agent-eval | `python3 tests/agent-eval.py` | 新增 E77 扩展配置/getURL、E78 并发队列（桥端）；既有 187 |
| 190 | 本版改了浏览器/Agent 运行路径 → 跑一次 | 目标 191；锁屏环境失败单列 |
| Release 冒烟 | `python3 tests/release-smoke.py` | 新端点/字段 |
| Release clean | `xcodebuild -configuration Release clean build` | 零警告 |
| perf | `python3 tests/perf-probe.py` | 7/7；内容脚本注入/并发作业单列启动/内存 |
| 本地化 | `check-localization-coverage.py` | 三语、无死键 |
| What's New | `check-whatsnew.py --require 0.9.16` | ≥3 条 |
| 结构 | `check-routes.py` / `check-conventions.py` / `check-targeted.py` | 路由/约定/登记 |

---

## 批次与依赖

1. **批 A（纯逻辑）**：`ExtensionManifestCore`、`PluginContentScriptCore`、
   `ModelPriceCatalogCore`、`AdHocCostForecastCore`、`PageActionPreviewCore`、
   `ResidentQueueCore`、`ClipMaskCore`、`PSDAdjustmentCore`、`XLSXChartCore`、
   `PDFOCRCore` + harness。
2. **批 B（扩展运行时）**：scheme handler、options 窗口、getURL/WAR、
   内容脚本按块注入、旧包迁移、扩展 E2E。
3. **批 C（并发）**：BackgroundAgentRunner 多 Run、队列持久化、
   Coordinator 多恢复、Jobs UI、进程测试。
4. **批 D（编辑器）**：Video 蒙版 UI/渲染、PSD 调整层写回、XLSX 图表视图、
   PDF OCR 导出。
5. **批 E（测试/文档）**：agent-eval E77/E78、targeted 登记、三语、
   What's New/CHANGELOG/BRIDGE/OFFICE/ARCHITECTURE。
6. **发版**：main 合并 → release.sh → 云端双架构 → tag/资产核对 → 文档回填。

---

## 开放问题（默认值）

1. **扩展 origin**：用 `desire-extension://`（扩展页全量）+ `desire-war://`
   （页面只读 WAR）双 scheme；是否接受？默认接受。
2. **WAR 发起者识别**：WebKit scheme handler 拿不到 initiator，按“路径白名单”
   执行（比 Chrome 严）；是否接受？默认接受。
3. **content script 兼容开关**：是否提供“旧方式（finish 后注入）”逃生口？
   默认提供，默认关。
4. **AirPlay**：只承诺本地 AVPlayer（媒体查看器/VideoPro），不承诺网页视频；
   是否接受？默认接受。
5. **内置价目**：随版本打包静态表，用户自定义优先；价目过期不自动联网更新；
   是否接受？默认接受。
6. **并发默认**：常驻并发默认 2、上限 3；窗口级作业串行；是否接受？默认接受。
7. **Video 蒙版**：先形状（矩形/椭圆）+ Vision 主体采样，不做手动贝塞尔；
   是否接受？默认接受。
8. **PSD 调整层**：先曲线/色阶/色相饱和度/亮度对比度，其余拍平并 warning；
   是否接受？默认接受。
9. **XLSX 图表**：本版只读/预览，不写图表；是否接受？默认接受。
10. **PDF OCR**：输出新文件、不覆盖源；以 PDFKit 查找为验收，不承诺 Adobe
    全兼容；是否接受？默认接受。

---

## 已验证 backlog（不进本版）

- T1 Passkeys、T2 Developer ID/公证、T5 Web Push、T15 DRM、T9 移动/跨平台。
- Chrome Web Store 安装/审核、完整 MV3 service worker、扩展 commands 快捷键。
- 平滑滚动/双指灵敏度（WKWebView 无公开 API）、通用跨源 iframe 枚举
  （公开 API 不足）、WebRTC 网络层 kill switch、指纹随机化、下载云端信誉。
- Gmail/Slack/Notion/Teams 第一方连接器、SSO/团队策略。
- 通用页面动作撤销（G8）、DPP 出站动作扩展、任务模板市场、跨设备接力。
- PPTX 主题/布局/已有图片替换、DOCX 修订写入、XLSX 图表写入、PDF 表单创建。
- PSD SoLd 写入、Image 智能滤镜栈、Video 嵌套序列/音频 EQ/手动 rotoscoping。
- Rust 新提取器（本版无）、动态语义工具选择、上下文压缩 v2。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- agent-eval/定向 E2E：
- 190/冒烟/perf（如跑）：
- clean build：
- 未跑项与原因：
- 裁剪项与原因：
