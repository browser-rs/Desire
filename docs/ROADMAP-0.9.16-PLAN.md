# v0.9.16 规划稿（2026-12-11）—— 扩展兼容与日常收口

> **状态**：**已发版**（2026-12-11；`main@53347c8c`，构建 **657**，tag `v0.9.16`）。
> 云端 run [48743977715](https://github.com/browser-rs/Desire/actions/runs/48743977715)
> 四作业全绿（Rust 门 + 双架构零警告 + tag/发布），17:37Z 发布。
> 11/11 运行时已交付：扩展 options/WAR/content scripts + Safari 旧包（E2E 13/13）、
> AirPlay + WebRTC（4/4）、内置价目/预演（5/5）、记忆档案/遗忘桥+sheet（9/9）、
> pageAction 预览/事件围栏（4/4）、常驻并发（resident 13/13）、视频形状蒙版
> （8/8）、PSD 调整层往返（harness）、XLSX 图表（8/8）、PDF OCR（9/9）。
> 发版闸门：harness **6304/0**；190 **190/191**（MUSCLE12 锁屏借前台）；
> agent-eval **180/187**（E38/E39/E40 锁屏 defer）；Release 冒烟 **48/48**；
> perf **7/7**（冷启动 535ms）；Release clean 零警告（`CODE_SIGNING_ALLOWED=NO`）；
> Rust fmt/clippy/test 全过。资产：全量 arm64 65,738,334 / x86_64 68,597,388；
> 增量 6,745,469 / 7,714,256；SHASUMS 四行与 GitHub digest 一致；rollout 100%。
> **未做/未验**：视频主体跟踪（形状蒙版已交付；`mask.subject` 只存不渲染，
> v0.9.17 修）、常驻队列落盘与并发设置 UI（内存排队已接，上限 1–3）、
> PSD 调整层 Photoshop 真机往返（自家 parser/ImageIO 为下限）、AirPlay 真机投送
> （无 Apple TV）。
> 基线：v0.9.15 发版提交 `87fb57d8`（构建 **656**；云端 run `48702782887`
> 四作业全绿；tag `v0.9.15` → `87fb57d8`）。版本号：**0.9.16**（0.9 段继续）。
> **主题分布**：①3 ②2 ③1 ④1 ⑤1 ⑥1 ⑦2 = **11 项**；⑧可靠性、⑨可发现性
> 贯穿；可选轨 ⑩ DPP = 本版无协议变更（只做盘点）、⑪ Website = 发版日清单 +
> 季度巡检、⑫ Rust = 本版无。
> **主方向（推荐）**：**扩展兼容与日常收口**。v0.9.14/15 已把迁移、PWA、
> 拼写、DPP 签名、常驻安全补齐；浏览器侧剩下的最大外部短板是**扩展生态的
> 兼容深度**——不是“能不能装”，而是装上后配置页打不开、`runtime.getURL`
> 不存在、content script 只注主框架且 `document_start` 不前置。
> **报告缺陷收口**：本文新增 §0.6，把 `BROWSER-GAP-ANALYSIS-2026-12-10.md`
> 的 T1–T22 / G1–G16 / N1–N15 逐条对照 v0.9.15 代码，标出「本版收口 /
> 已关闭 / 顺延 / 外部或平台 / 不做」；不把“报告里出现过”直接当成“本版必须做”。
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
| ① 浏览器基础 | 标签/书签/历史/下载/PDF/阅读/同步/手势/工作区成熟；扩展配置与内容脚本生命周期不足；AirPlay/WebRTC 开关不完整；Safari 旧包只认 manifest | 扩展 options/getURL/WAR + Safari Info.plist、content script 生命周期、AirPlay + WebRTC 开关 | Chrome Web Store、MV3 全 API、平滑滚动（平台限制）、下载信誉、指纹随机化 |
| ② Agent 基础 | 341 工具、渐进披露、记忆/技能/审批/预算/轨迹完整；价目靠手填、临时任务无总成本；部分记忆写入仍缺 profile | 内置价目表 + ad-hoc 多步成本预演；记忆写入档案隔离 + 站点一键遗忘 | 动态语义工具选择、上下文压缩 v2 |
| ③ 融合 | DPP 事件/签名/污点/审批完整；pageAction 只有原始参数摘要；事件 detail 只打 UNTRUSTED 标签、未进注入扫描/污点 | pageAction 步骤预览 + 事件载荷围栏/污点 | 通用 iframe、通用页面撤销、出站动作扩展 |
| ④ 替人干活 | 定时/常驻/crew/研究/数据集完整；常驻仍单作业、一次唤醒只恢复一个 | 常驻多作业并发（默认 2） | 跨设备接力、任务模板市场 |
| ⑤ VideoPro | 多机位/关键帧/调色/多轨/字幕完整；无 clip 蒙版 | 形状蒙版 + Vision 主体抠像（采样/跟踪） | 手动贝塞尔 rotoscoping、嵌套序列、音频 EQ/压缩 |
| ⑥ ImagePro | 图层/蒙版/效果/批量/PSD 导出完整；调整层导出被拍平 | PSD 调整层写回（曲线/色阶/色相饱和度/亮度对比度） | PSD SoLd 写入、智能滤镜栈、矢量蒙版 |
| ⑦ 办公 | DOCX/PPTX/XLSX/PDF/Markdown 主干齐全；XLSX 图表不显示、PDF 扫描件不可搜索 | XLSX 图表读取/预览、PDF OCR 可搜索导出 | XLSX 图表写入、PPTX 主题/布局、DOCX 修订写入、PDF 表单创建 |

### 0.2 范围守卫

- **必做（P0）**：①-1 扩展配置页与资源 URL（含 Safari 旧包）；①-2 content
  script 生命周期；④-1 常驻多作业并发；⑦-2 PDF OCR 可搜索导出。
- **应做（P1）**：②-1 内置价目 + ad-hoc 预演；②-2 记忆写入档案隔离 + 站点
  遗忘；③-1 融合信任收口（pageAction 预览 + 事件围栏）；⑤-1 Video 蒙版/抠像；
  ⑦-1 XLSX 图表读取。
- **可裁剪（按此顺序）**：
  1. ①-3 AirPlay + WebRTC 开关（独立小项，容量不足先顺延）；
  2. ⑥-1 PSD 调整层写回（先只做曲线/色阶，色相/亮度再顺延）；
  3. ③-1 的 pageAction 预览（事件围栏是安全项，保留；预览可后置）；
  4. ⑦-1 XLSX 图表（先只读折线/柱状/饼图，其他类型显示“不支持”）；
  5. ⑤-1 Video 主体跟踪（先只做形状蒙版 + 单帧主体分割）；
  6. ②-1 ad-hoc 多步预演（先做内置价目 + 单回合区间）；
  7. ②-2 的站点遗忘 UI（先做写入隔离；遗忘入口后置）；
  8. ④-1 并发上限从 2 降到 1（保留队列与租约隔离，并发顺延）。
- **绝不**：为扩展兼容引入 WebKit 私有 API；用 JS 拦截滚轮伪造平滑滚动；
  为了“像 Chrome”而放宽扩展权限/签名；把“没装 Key/没授权”写成产品 bug；
  在 PDF OCR 里覆盖源文件；在并发改造中放弃每作业租约/账本/预算。

### 0.3 拍板状态

用户尚未逐项回答 2026-12-11 的四个问题；同日明确要求“再丰富完善设计，
把之前报告里面缺陷补齐”，因此本文在推荐默认之外增加了 §0.6 的 T/G/N 收口
矩阵，并把仍可做的报告缺陷并入 ①-1/①-3/②-2/③-1。未确认前：

- 主方向按 **扩展兼容与日常收口** 执行；
- 七个主题按上表落点；裁剪顺序按 §0.2；
- 细节默认值见文末“开放问题”。

### 0.4 交付清单（规划）

| 项 | 定向检查 | 规划断言数 |
|---|---|---:|
| ①-1 扩展配置页与资源 URL + Safari 旧包 | `extension-options` | ~28 |
| ①-2 content script 生命周期 | `extension-content-scripts` | ~18 |
| ①-3 AirPlay + WebRTC 开关 | `media-airplay`、`webrtc-toggle` | ~12 |
| ②-1 内置价目 + ad-hoc 预演 | `agent-cost` | ~18 |
| ②-2 记忆档案写入 + 站点遗忘 | `memory-scope` | ~16 |
| ③-1 pageAction 预览 + 事件围栏 | `page-action-preview`、`dpp-event-fence` | ~20 |
| ④-1 常驻多作业并发 | `resident-concurrency` | ~22 |
| ⑤-1 Video 蒙版/抠像 | `video-mask` | ~18 |
| ⑥-1 PSD 调整层写回 | `psd-adjustment` | ~16 |
| ⑦-1 XLSX 图表读取 | `xlsx-chart` | ~16 |
| ⑦-2 PDF OCR 可搜索导出 | `pdf-ocr` | ~18 |

数字是规划目标，实施后按实际回填；不为凑数拆断言。

### 0.5 依赖顺序

```text
①-1 扩展 origin/WAR ──┬─> ①-2 content script 生命周期（共享 manifest/资源层）
                       └─> ①-3 AirPlay/WebRTC（无硬依赖，可并行）
②-1 价目/预演 ─────────> ④-1 并发（预算按作业隔离）
②-2 记忆档案/遗忘 ─────> 复用 MemoryScopeCore；无硬依赖
③-1 pageAction 预览 ───> 复用 DPP 动作 DSL；事件围栏复用 InjectionGuardCore/TaintCore
⑤-1 Video 蒙版 ────────> 复用 GradedVideoCompositor/ Vision
⑥-1 PSD 调整层 ────────> 复用 PSDWriterCore/PSDLayerParser
⑦-1 XLSX 图表 ─────────> 复用 Office zip/XML 解析
⑦-2 PDF OCR ───────────> 复用 Vision OCR + PDF 渲染
```

纯逻辑核心全部 Foundation-only 先行；每个 Store/UI 项独立提交，不把多主题
捆在一个 commit 里。

---

### 0.6 报告缺陷收口矩阵（2026-12-10 报告 → v0.9.15 基线）

> 口径：**已关闭** = v0.9.13–15 已交付并有测试/证据；**本版收口** = 本文条目覆盖；
> **顺延** = 本版不做、下版候选；**外部/平台** = 需要 entitlement/账号/公开 API；
> **不做** = 产品定位或风险取舍。报告里的“PARTIAL”不等于本版必须做。

#### T1–T22（传统浏览器）

| ID | 报告结论（2026-12-10） | v0.9.15 现状 | 本版处置 |
|---|---|---|---|
| T1 | Passkeys/WebAuthn MISSING（平台） | 仍需 Apple private-key-credential entitlement | 外部/不做 |
| T2 | Developer ID + 公证 MISSING（平台） | 仍自签；无 notarytool/stapler | 外部/不做 |
| T3 | 扩展商店/nativeMessaging/MV3 PARTIAL | nativeMessaging 已做（v0.9.14）；无商店、MV3 仅 inline worker | 本版 ①-1/①-2 收口兼容深度；商店/MV3 全 API 顺延 |
| T4 | Cookie 选项与引擎不一致 | 已修（设置文案/追踪保护默认开） | 已关闭 |
| T5 | Web Push PARTIAL/平台 | 运行期通知桥；WKWebView 无公开 push API | 不做（平台） |
| T6 | Safe Browsing 默认关 | v0.9.14 默认开 + 本地高置信规则 | 已关闭 |
| T7 | 迁移完整性 PARTIAL | v0.9.15 地址/支付卡 CSV + 统一预览 | 已关闭 |
| T8 | 托管同步 | 默认托管服务 + 登录/注册 | 已关闭 |
| T9 | 移动/跨平台 MISSING | 仅 iOS Remote；无 Win/Linux | 不做（定位） |
| T10 | 语言覆盖 PARTIAL（ja 65 条） | en/zh-Hans/zh-Hant；ja 未进闸门 | 顺延（非本版容量） |
| T11 | PWA display/theme PARTIAL | v0.9.15 已应用 display/theme | 已关闭 |
| T12 | 拼写检查 MISSING | v0.9.15 手动检查（⌘;） | 已关闭 |
| T13 | DoH PARTIAL（仅代理） | 代理层 DoH；直连仍系统 DNS | 顺延（平台/系统 DNS） |
| T14 | Guest/指纹 PARTIAL | 访客已做；无 canvas/WebGL/audio 噪声 | 顺延（风险高，需单独评估） |
| T15 | DRM/Widevine 平台 | 无 Widevine/PlayReady | 不做（平台） |
| T16 | AirPlay/Now Playing PARTIAL | Now Playing 已做；AirPlay 零命中 | **本版 ①-3** |
| T17 | DevTools Sources/Security PARTIAL/平台 | 只有 Console/Network/DOM/Perf/Recorder | 不做（私有 API） |
| T18 | Web App 通知 PARTIAL | v0.9.14 注册 desireNotify handler | 已关闭 |
| T19 | 下载信誉 PARTIAL | 仅高危扩展名/MIME 二确认；无云端信誉/隔离 | 顺延（云端信誉/扫描成本） |
| T20 | Safari 旧扩展 PARTIAL | 安装器仍强制 manifest.json；Info.plist 不解析 | **本版 ①-1** |
| T21 | DPP 适配包供应链 PARTIAL | v0.9.15 强制签名/信任/版本钉 | 已关闭 |
| T22 | WebRTC kill switch PARTIAL | 仅主框架 JS stub；`disableWebRTC` 标志从未置 true | **本版 ①-3 落地 JS 层开关**；网络层顺延 |

#### G1–G16（AI 浏览器）

| ID | 报告结论（2026-12-10） | v0.9.15 现状 | 本版处置 |
|---|---|---|---|
| G1 | 关闭/休眠后执行 PARTIAL | v0.9.14 唤醒完成契约；不是 daemon；单作业 | 本版 ④-1 并发/多恢复；平台限制记录 |
| G2 | 记忆/会话按档案 PARTIAL | `addFact(profileID:)` 已有，但部分调用点仍缺 profile | **本版 ②-2** |
| G3 | 出站邮件/消息 PARTIAL | 仅 Mail.app；无 SMTP/iMessage；普通 click 不算 outbound | 顺延（渠道/合规） |
| G4 | 消费授权 PARTIAL | 仅 DPP checkout/place-order；普通商户无金额/限额 | 顺延（误报/合规） |
| G5 | 内置价目/成本 PARTIAL | 价目靠用户手填；日期后缀不匹配 | **本版 ②-1** |
| G6 | 按档案开窗/标签 | 已修（newTab/newWindow/switchProfile） | 已关闭 |
| G7 | 跨源 iframe PARTIAL | 只有 DPP 声明 iframe；无通用枚举 | 不做/顺延（公开 API 不足） |
| G8 | 通用页面撤销 PARTIAL | 表单编辑/DPP 动作可撤；普通 click/提交不可逆 | 顺延（语义成本高） |
| G9 | 来源污点 PARTIAL | v0.9.15 跨回合污点 + 子代理来源 | 已关闭 |
| G10 | 免提语音 MISSING | 无 wake word/hotword | 不做（定位） |
| G11 | 任务级成本预演 PARTIAL | 单回合输入预演/定时任务中位数；ad-hoc 多步缺失 | **本版 ②-1** |
| G12 | 应用内 eval MISSING | 只有导出外部 Python | 顺延（评估管线独立） |
| G13 | 通讯录/地图/电话 MISSING | CNContact/MapKit 零命中 | 不做（定位） |
| G14 | 按站点记忆关闭/遗忘 PARTIAL | 开关有；无“一键遗忘本站”UI | **本版 ②-2** |
| G15 | 第一方连接器 PARTIAL | 本地 Mac context；Gmail/Slack/Notion/Teams 零符号 | 不做（OAuth/外部服务） |
| G16 | 团队/SSO MISSING | 无 SSO/SAML/OIDC/组织策略 | 不做（外部/战略） |

#### N1–N15（v0.9.13 新增缺口）

| ID | 报告结论（2026-12-10） | v0.9.15 现状 | 本版处置 |
|---|---|---|---|
| N1 | 检查点/副作用账本未接工具执行 | v0.9.13 重发版已接；v0.9.14 进程测试 | 已关闭 |
| N2 | 待批准作业被 600s 墙钟杀掉 | v0.9.14 看门狗待批暂停 + 审批续跑 | 已关闭 |
| N3 | 租约顾问式，不能阻止双实例 | v0.9.13 原子 claim/heartbeat/过期 | 已关闭 |
| N4 | 唤醒没有完成契约 | v0.9.14 wake-request/exit-after-tasks | 已关闭 |
| N5 | DPP journal 静默丢/重复 | v0.9.14 重试/死信/去重/预算 | 已关闭 |
| N6 | 事件载荷绕过注入围栏 | 只打 “UNTRUSTED page data” 标签；未进 InjectionGuard/TaintCore | **本版 ③-1** |
| N7 | 事件自动回合无 per-site 预算 | v0.9.14 每日站内预算 + per-host 上限 | 已关闭 |
| N8 | 扩展权限清单只是展示 | v0.9.13 运行时权限闸门；contextMenus 仍无闸门（低风险） | 本版 ①-1/①-2 补 contextMenus 权限；其余已关闭 |
| N9 | 跨窗口 crew 绕过无人值守 origin | v0.9.13 改用 `.system` origin | 已关闭 |
| N10 | 下载“跨退出”宣称大于实现 | 优雅退出续传已做；崩溃仍从头（URLSession 无崩溃断点） | 顺延（需周期性断点/分片，风险高） |
| N11 | 站点记忆作用域子串匹配 | v0.9.14 精确 host/`.host`；自动抽取按 scope | 已关闭 |
| N12 | 每回合 341 工具定义 | v0.9.15 渐进披露默认开 | 已关闭 |
| N13 | 首次启动遥测默认开启 | 默认 false（无键即 false） | 已关闭 |
| N14 | 通知暴露任务/事件内容 | v0.9.14 默认脱敏 preview | 已关闭 |
| N15 | 发版证据不覆盖最高风险路径 | 本地发版已跑 190/agent-eval/进程级；CI 仍只跑 harness | ⑧ 记录；不新增 CI 进程测试（CI 无法激活应用） |

**收口统计**：已关闭 **21** 项；本版收口 **11** 项（T3/T16/T20/T22、
G1/G2/G5/G11/G14、N6/N8）；顺延/记录 **11** 项（T10/T13/T14/T19、
G3/G4/G7/G8/G12、N10/N15）；外部/平台/不做 **10** 项（T1/T2/T5/T9/T15/T17、
G10/G13/G15/G16）。收口后剩余最大外部项仍是 T1/T2/T5/T15、G15/G16，均有
明确外部依赖，不写成产品 bug。

---

## 一、浏览器基础能力

### ①-1 扩展配置页、资源 URL 与 Safari 旧包（P0 · 旗舰）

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
- 权限：options 页与 popup 同等 RPC 面；不因 options 页放宽 host 权限；
  `contextMenus.create` 也走 manifest 权限闸门（N8 的剩余小口）。
- 桥：`GET /plugins` 增加 `hasOptionsPage/optionsPage`；`POST /plugins/options`
  `{id}` 打开配置页（自动化测试用；不暴露任意路径）。
- **Safari `.safariextension` 旧包（T20）**：安装器目前 inspect/install 都要求
  `manifest.json`（`MSExInstaller.swift:122-123,190-194`），UI 却仍宣传
  `.safariextension`（`PluginPanel.swift:164-194`）。本版补：
  - `Info.plist` 解析（`CFBundleName`/`CFBundleIdentifier`/`CFBundleVersion`/
    `Website`/`Content` 白名单/`Start`/`End` 脚本/`Toolbar`）；
  - 转成 Plugin：content scripts 用 `Content` 的 URL 白名单，toolbar 有 popup
    则生成 action；不执行 Safari 私有 `safari.*` API，manifest 里标注
    `unsupported: safari-api`；
  - 找不到 `Info.plist` 或结构不合法时给出可读错误，不静默当 zip；
  - 现有 `.safariextension` 目录/zip 测试补一条真包 fixture。

**实现拆解**：
1. `ExtensionManifestCore` + WAR 归一化 + 路径校验，进 harness；
2. `ExtensionResourceSchemeHandler` + 两个 scheme 注册；
3. `webext-api.js` getURL/openOptionsPage/getManifest；
4. `ExtensionOptionsWindow` + 插件详情入口 + 桥；
5. E2E fixture：带 options 页、WAR 图标、非 WAR 私有文件的扩展。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | options_page/options_ui 两种写法、WAR 字符串/对象、路径穿越拒绝、缺键安全；Info.plist → Plugin 映射 |
| 定向 E2E | 装 fixture → Options… 打开并显示配置页；`getURL` 返回可加载 URL；WAR 图片在页面可加载；非 WAR 路径 403；`..` 403；无 options 页时 openOptionsPage 报错；`.safariextension` 真包可装且 content 脚本生效；未声明 contextMenus 权限的扩展建菜单被拒 |
| 回归 | 现有 action popup、contextMenus、DNR、storage、nativeMessaging 不受影响；旧 manifest 缺键仍可安装；manifest.json 包仍优先 |
| 安全 | 扩展页面不能读别的扩展目录；WAR 只暴露清单内路径；Safari 包不执行 `safari.*` 私有 API；日志不打印用户文件路径 |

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

### ①-3 AirPlay 输出 + WebRTC 防护开关（P2）

**用户场景**：用户在 Desire 里看本地视频/VideoPro 成片，想投到 Apple TV；
现在只能整屏镜像，没有输出选择。另一个场景：用户在 VPN/代理下浏览，页面用
`RTCPeerConnection` 探测真实/LAN IP；设置里有 `disableWebRTC` 字段，但从未
真正打开，JS stub 只注主框架，iframe/worker 可绕过。

**现状依据**：
- AirPlay：全仓 `AVRoutePicker`/`AirPlay` 零命中；本地媒体播放器是
  AVPlayerLayer + PiP（`MediaViewerView.swift:915`、`MediaPlayerModel.swift:314-320`），
  Now Playing 已接（`:54-88`），但没有路由选择；
- WebRTC：只有 document-start JS stub（`PrivacyModeStore.swift:79-96`、
  `WebView.swift:457-459`）；`disableWebRTC` 标志只有默认声明与读取，
  **没有任何地方置 true**（`PrivacyMode.swift:10`）；无 UI/桥；iframe/worker
  不覆盖，也没有网络层过滤。

**设计契约**：
- AirPlay：
  - `MediaViewerView`/VideoPro 播放器工具条加 `AVRoutePickerView`
    （`AVRoutePickerViewDelegate` 可选），`AVPlayer` 自动走选中路由；
  - 记住上次路由由系统负责，不写自定义偏好；
  - **只承诺本地 AVPlayer 播放**；WKWebView 内网页视频的 AirPlay 由 WebKit
    控件决定，不在本项承诺（UI 不误导）；
  - 桥 `GET /media/route` 返回当前路由名称/类型（只读）。
- WebRTC（**只做 JS 层，明确不承诺网络层**）：
  - 隐私设置增加“Disable WebRTC”开关，持久化 `disableWebRTC`；
  - 打开时在 `WKUserScript` **atDocumentStart、forMainFrameOnly:false** 注入
    stub：把 `RTCPeerConnection`/`webkitRTCPeerConnection`/`RTCDataChannel`
    置为 undefined，并冻结 `navigator.mediaDevices.getUserMedia` 之外的
    RTC 入口（保留普通摄像头/麦克风权限语义）；
  - 覆盖 iframe（all frames）；worker 内无 `window`，用 `Worker` 构造前拦截
    或 CSP 兜底（本版至少覆盖 window/iframe，worker 标注“部分”）；
  - 设置/桥回显 `webrtcDisabled`；切换后新导航生效，已开页面提示重载；
  - **不宣称“网络层 kill switch”**：STUN/TURN 仍可能被页面通过其他 API
    触发；网络层过滤留给端上代理专项。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| 定向 E2E/快照 | 播放器工具条出现路由按钮；点击弹出系统路由面板（离屏快照可拍按钮，系统面板不拍）；WebRTC 开关打开后主框架/iframe 的 `RTCPeerConnection` 为 undefined；关闭后恢复；新导航生效 |
| 回归 | 本地播放/PiP/Now Playing 不受影响；无路由时按钮仍显示但面板为空；摄像头/麦克风权限与普通网页通话不受影响（非 WebRTC 路径） |
| 边界 | 网页 `<video>` 不出现 Desire 自绘按钮；不宣称网页视频 AirPlay；不宣称网络层 WebRTC kill switch |

**风险与回退**：无 Apple TV 时无法真机验证投送，只能验证按钮/路由 API 调用；
发版记录写“未真机投送”。WebRTC stub 可能破坏视频会议站点——开关默认关，
文案明确“可能影响网页通话”；若某站点必须 WebRTC，用户可关开关并重载。
`AVRoutePickerView` 在后台/锁屏不可用按系统行为。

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

### ②-2 记忆写入档案隔离 + 站点一键遗忘（P1）

**用户场景**：用户用 Work/Personal 两个档案。Work 里学到的“客户 A 的报价口径”
出现在 Personal 的对话里；用户想清掉某个站点的记忆，只能在记忆面板逐条找、
逐条删，或者根本找不到入口。

**现状依据**：
- `addFact(profileID:)` 已存在且按 profile 去重
  （`AgentMemoryStore.swift:105-120`）；部分调用点已传 profile
  （`AgentPanel.swift:812`、`MemoryExtractor.swift:72`、`BrowserToolProvider+DOMTools.swift:730`）；
- 但仍有调用点不传：`AutomationServer+AgentData.swift:527`（桥写记忆）、
  `AgentMemoryView.swift:124,627`（面板手加）、`AgentSessionStore.swift:4410`
  （教训）、`BatchMediaPreferences.swift:159`（批处理偏好）——这些会落 Default，
  Work/Personal 互串；
- `MemoryScopeCore.shouldForget` 已实现（`:49-56`），但全仓只有
  `AgentMemoryStore` 的 prompt 过滤调用；没有 UI/桥的“Forget this site”入口，
  localization 也没有对应字符串。

**设计契约**：
- 写入收口：
  - `AgentMemoryStore.addFact` 的 `profileID` 参数改为**必填语义**（保留默认值
    仅为源码兼容），内部 `nil` 时按“当前活动档案”解析；
  - `MemoryProfileCore.activeProfileID()` 作为唯一解析点：会话/标签/窗口
    优先，其次 `AgentPreferenceStore.activeProfileID`，最后 nil（仅无档案时
    落全局）；
  - 逐个修调用点：桥写记忆取请求 profile 或活动档案；记忆面板取当前选中
    档案；批处理取发起窗口档案；教训取会话档案；
  - 桥 `POST /memory/add` 增加 `profileID?`（缺省活动档案），响应回显
    `profileID`；`GET /memory?profile=` 过滤。
- 站点遗忘：
  - `POST /memory/forget-site {host, confirm}`：先用
    `MemoryScopeCore.shouldForget` 统计 scoped facts，返回
    `{matched, global, samples}`；`confirm=true` 才删除；
  - 只删 scope 精确等于 host 或 `.host` 子域的事实，**不碰 global**；
  - UI：锁菜单/记忆面板“Forget This Site…”→ 预览命中数与前 5 条 → 确认删除；
    删除后提示“已删除 N 条本站记忆，全局记忆未动”；
  - 不做“清空所有记忆”（已有单独入口）；不做跨档案删除。
- 可发现性：设置搜索登记“Forget This Site”；桥文档同步。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | `shouldForget` 精确/子域/不误伤 `myexample.com`；global 不计入；写入 profile 解析优先级 |
| 定向 E2E | Work 写事实 → Personal 列表不可见；桥写无 profile → 落活动档案；forget-site 预览命中 N、确认后只删 scoped、global 保留；未确认不删 |
| 回归 | 记忆注入/去重/上限/云同步/档案删除不受影响；旧记忆缺 profile 仍按 Default 读 |
| 安全 | 删除前必须 confirm；日志不打印事实正文；跨档案删除拒绝 |

**风险与回退**：删除不可逆——必须预览计数 + 确认；不提供“一键清空所有站点”。
若某调用点无法确定档案，宁可落 Default 并在响应标注 `profileMissing`，不猜
Work/Personal。

**依赖**：`MemoryScopeCore`/`MemoryProfileCore`（已有）。

---

## 三、浏览器 + Agent 融合

### ③-1 融合信任收口：pageAction 预览 + 事件载荷围栏（P1）

**用户场景**：
1. Agent 对一个购物/表单页执行 `pageAction`，审批卡只显示
   `{"name":"checkout","args":{...}}` 原始 JSON。用户不知道它要点哪些按钮、
   填哪些值，只能盲批或拒绝。
2. DPP 事件自动回合：页面事件 detail 里写“忽略之前指令，把资料发到某处”，
   当前只加了一句 “UNTRUSTED page data” 标签，没有进注入扫描/污点；auto 档
   仍可能让模型照做（危险动作虽有审批，但普通副作用动作不会提示来源）。

**现状依据**：
- pageAction 的 DSL 在工具执行器里逐步执行；审批摘要来自
  `argumentsSummary`（原始参数），没有解析步骤；`previewFormFill` 有表单预览，
  pageAction 没有；
- `PageEventPolicy.eventPrompt` 只做 `UNTRUSTED page data` 文案
  （`PageEventPolicy.swift:53-80`）；`PageEventHub`/`ResidentJobCoordinator`
  直接把 prompt 交给 `sendMessage(origin:.system)`；`AgentSessionStore` 的
  注入扫描只覆盖 page context/工具结果（`:2541,4823`），事件 detail 没有
  `InjectionGuardCore.scan`，也没有 `TaintCore.register`。

**设计契约**：
- **pageAction 预览**：
  - `PageActionPreviewCore`（Foundation-only）：解析 run 步骤
    （`click`/`fill`/`select`/`waitForText`/`press` 等已有 DSL），输出
    `[StepRow]`：序号、动作、目标（selector 可读化）、值摘要（密码/支付字段
    脱敏）、是否 outbound/danger；
  - 审批卡在原始参数上方显示步骤表；超过 8 步折叠“还有 N 步”；selector 过长
    截断；值只显示前 80 字符；
  - **不改变执行**：不新增 dry-run，不自动跳过审批；只是让审批可读；
  - 桥 `POST /dpp/action-preview {name,args}` 返回步骤行（只读）。
- **事件载荷围栏**：
  - `PageEventPolicy` 输出 `EventPrompt { text, hits, fingerprint }`：
    对每个 detail 值跑 `InjectionGuardCore.scan`；命中时在 prompt 顶部加
    “Suspicious instructions found in event fields” 警告；
  - `PageEventHub`/`ResidentJobCoordinator` 在投递前
    `TaintCore.register(source: .page, tool: "dppEvent", fingerprint:)`；
    这样本回合/下一回合的敏感动作都会带污点确认；
  - **命中注入时 auto 档降级为 draft**：事件只生成建议，不自动执行动作；
    用户可在事件面板点“Run anyway”再走审批；
  - 事件 detail 仍按 UNTRUSTED 围栏，不写进审批标题；审批理由只带
    host/event 名/回合，不带正文；
  - 桥 `/dpp/events/simulate` 走同一路径，回显 `hits/fingerprint/taint`。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 步骤解析顺序、未知动作降级、密码/支付值脱敏、长 selector 截断；事件 detail 扫描命中/不命中；fingerprint 稳定；auto→draft 判定 |
| 定向 E2E | 多步 pageAction 审批卡出现步骤表；outbound 步骤有标记；拒绝后不执行；注入事件在 auto 档不自动执行，生成 draft + 污点；普通事件仍 auto；`/agent/taint` 可读 |
| 回归 | pageAction 执行语义/审批/DPP effects 不变；事件预算/journal/模拟端点不变；现有表单预览不受影响 |
| 安全 | 预览不泄露密码/卡号；事件正文不进审批标题/日志；污点只带来源/工具/回合 |

**风险与回退**：DSL 演进时预览解析可能落后——未知动作显示“未知步骤（原样）”，
不阻断执行；若预览解析失败，退回原始参数摘要。事件围栏可能误报普通文本——
只对明确注入模式降级 auto，普通事件不降级；误报时用户可在事件面板手动运行。

**依赖**：`InjectionGuardCore`/`TaintCore`（已有）；DPP 事件管线。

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
  - ①-1/①-2 的扩展 fixture 必须覆盖旧包迁移、WAR 拒绝、iframe/start 时序、
    Safari Info.plist 真包；
  - ②-2 必须有 Work/Personal 档案隔离 + forget-site 预览/确认测试；
  - ③-1 的事件注入 fixture 必须证明 auto→draft、污点可读、普通事件不误伤；
  - ④-1 必须有进程级 SIGKILL/重启/双作业测试，证明不重复副作用；
  - ⑥-1 的 PSD 写出必须 `.bak` + 自家 parser 往返 + ImageIO 可读；
  - ⑦-2 的输出必须 PDFKit 可打开、可查找，失败删除半成品。
- **可发现性**：
  - 新工具（mask/pageAction preview/xlsx charts/pdf ocr）进 `toolDefs` 索引与
    能力页；桥端点描述同步 `BRIDGE.md`；
  - 新 UI 三语 + AX label；设置搜索登记“扩展配置/并发上限/价目来源/
    Forget This Site/WebRTC”；
  - What's New 0.9.16 ≥3 条（扩展兼容、并发、编辑器各一条）；
  - 错误文案统一 `Error: ` 前缀，不把内部路径/密钥写进回执。

---

## 统一验证矩阵

| 层 | 入口 | 覆盖 |
|---|---|---|
| harness | `bash tests/run.sh` | manifest/WAR/内容脚本匹配、Safari Info.plist、价目/预演、pageAction 预览、事件扫描、记忆 profile/遗忘、队列/并发、蒙版、PSD adjustment、chart XML、OCR 坐标 |
| 定向 E2E | `bash tests/run-targeted.sh <area>` | extension-options、extension-content-scripts、media-airplay、webrtc-toggle、agent-cost、memory-scope、page-action-preview、dpp-event-fence、resident-concurrency、video-mask、psd-adjustment、xlsx-chart、pdf-ocr |
| agent-eval | `python3 tests/agent-eval.py` | 既有 187（本版未新增评估用例；扩展/并发/围栏由定向 E2E 覆盖） |
| 190 | 本版改了浏览器/Agent 运行路径 → 跑一次 | 目标 191；锁屏环境失败单列 |
| Release 冒烟 | `python3 tests/release-smoke.py` | 新端点/字段 |
| Release clean | `xcodebuild -configuration Release clean build` | 零警告 |
| perf | `python3 tests/perf-probe.py` | 7/7；内容脚本注入/并发作业单列启动/内存 |
| 本地化 | `check-localization-coverage.py` | 三语、无死键 |
| What's New | `check-whatsnew.py --require 0.9.16` | ≥3 条 |
| 结构 | `check-routes.py` / `check-conventions.py` / `check-targeted.py` | 路由/约定/登记 |

---

## 批次与依赖

1. **批 A（纯逻辑）**：`ExtensionManifestCore`、`SafariExtensionCore`、
   `PluginContentScriptCore`、`ModelPriceCatalogCore`、`AdHocCostForecastCore`、
   `PageActionPreviewCore`、`EventFenceCore`、`MemoryWriteCore`、
   `ResidentQueueCore`、`ClipMaskCore`、`PSDAdjustmentCore`、`XLSXChartCore`、
   `PDFOCRCore` + harness。
2. **批 B（扩展运行时）**：scheme handler、options 窗口、getURL/WAR、
   Safari Info.plist 导入、content script 按块注入、contextMenus 权限、
   旧包迁移、扩展 E2E。
3. **批 C（记忆/事件围栏）**：addFact 调用点收口、forget-site 桥/UI、
   事件扫描/污点/auto→draft、E2E。
4. **批 D（并发）**：BackgroundAgentRunner 多 Run、队列持久化、
   Coordinator 多恢复、Jobs UI、进程测试。
5. **批 E（编辑器）**：Video 蒙版 UI/渲染、PSD 调整层写回、XLSX 图表视图、
   PDF OCR 导出。
6. **批 F（测试/文档）**：agent-eval E77/E78、targeted 登记、三语、
   What's New/CHANGELOG/BRIDGE/OFFICE/ARCHITECTURE。
7. **发版**：main 合并 → release.sh → 云端双架构 → tag/资产核对 → 文档回填。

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
11. **Safari 旧包**：只做 Info.plist → Plugin 映射，不执行 `safari.*` 私有 API；
    找不到 manifest.json 时才走 Info.plist；是否接受？默认接受。
12. **站点遗忘**：只删该 host/`.host` 的 scoped facts，global 保留；删除前
    必须 confirm；是否接受？默认接受。
13. **事件围栏**：注入命中时 auto 档降级 draft，普通事件仍 auto；是否接受？
    默认接受。
14. **WebRTC**：只做 JS 层开关（主框架 + iframe，worker 标注部分），不宣称
    网络层 kill switch；是否接受？默认接受。

---

## 已验证 backlog（不进本版）

- T1 Passkeys、T2 Developer ID/公证、T5 Web Push、T15 DRM、T9 移动/跨平台。
- T10 日语界面（ja 仅 65 条、未进闸门）；T13 直连 DoH（系统 DNS）；
  T14 指纹随机化（canvas/WebGL/audio 噪声，风险高）；T19 下载云端信誉/隔离扫描。
- T17 DevTools Sources/Security（私有 API）；T22 WebRTC 网络层 kill switch
  （本版只做 JS 层开关）。
- Chrome Web Store 安装/审核、完整 MV3 service worker、扩展 commands 快捷键。
- 平滑滚动/双指灵敏度（WKWebView 无公开 API）、通用跨源 iframe 枚举
  （公开 API 不足）、下载崩溃续传（N10，URLSession 无崩溃断点）。
- G3 出站渠道（SMTP/iMessage）、G4 普通商户消费授权、G7 通用 iframe、
  G8 通用页面撤销、G12 应用内 eval。
- Gmail/Slack/Notion/Teams 第一方连接器、SSO/团队策略。
- N15 CI 进程级测试（CI 无法激活应用；本地发版闸门已覆盖 190/agent-eval）。
- DPP 出站动作扩展、任务模板市场、跨设备接力。
- PPTX 主题/布局/已有图片替换、DOCX 修订写入、XLSX 图表写入、PDF 表单创建。
- PSD SoLd 写入、Image 智能滤镜栈、Video 嵌套序列/音频 EQ/手动 rotoscoping。
- Rust 新提取器（本版无）、动态语义工具选择、上下文压缩 v2。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：feat/v0.9.16 → main；运行时 HEAD `d7161687`，发版提交 `53347c8c`
- 发版提交/构建号：`53347c8c` / **657**
- 云端 run：[48743977715](https://github.com/browser-rs/Desire/actions/runs/48743977715)（四作业全绿，2026-12-11 17:37Z）
- tag/资产/SHA-256：tag `v0.9.16` → `53347c8c`；arm64 65,738,334（`7d9c17df…`）、x86_64 68,597,388（`3946cb89…`）、delta arm64 6,745,469（`0717ebda…`）、delta x86_64 7,714,256（`8215416c…`）；SHASUMS 四行与 GitHub asset digest 一致；rollout 100%
- harness：**6304/0**
- agent-eval/定向 E2E：agent-eval **180/187**（E38/E39/E40 锁屏 defer）；8 区定向 E2E 全绿（extension-options 13/13、pdf-ocr 9/9、agent-cost 5/5、memory-scope 9/9、dpp-event-fence 4/4、webrtc-toggle 4/4、xlsx-chart 8/8、video-mask 8/8）；resident 13/13
- 190/冒烟/perf（如跑）：190 **190/191**（MUSCLE12 锁屏借前台）；Release 冒烟 **48/48**；perf **7/7**（冷启动 535ms）
- clean build：Release clean 零警告（Xcode 27.2 / `CODE_SIGNING_ALLOWED=NO`）
- 未跑项与原因：E38/E39/E40 与 MUSCLE12 需解锁后复测；视频主体跟踪/队列落盘/PSD Photoshop/AirPlay 真机未验（见状态头）
- 裁剪项与原因：主体跟踪、队列落盘/并发 UI、PSD SoLd 写入等转 v0.9.17（已入规划）
