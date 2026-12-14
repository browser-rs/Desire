# v0.9.21 规划稿（2026-12-13）—— 接着干 · 管得住 · 收干净

> **状态**：已批准、实施中（2026-12-13 用户「开始」；开放问题 1–6 全部按默认值，
> 见 §0.4）。基线：v0.9.20 发版提交 `5bf569e4`（构建 **661**；云端 run `49081624979`
> 开分支时仍在构建，**tag 由云端全绿后创建**）。开发分支 `feat/v0.9.21`（自 main
> `5bf569e4` 开出；v0.9.20 的发版记录落 main 后合进来，ROADMAP 索引行随之补上）。
> 原状态：规划中（2026-12-13，同日）。
> **主题**：① 弹窗拦截收尾（全局默认档 + "已拦截"提示）；② 工具逐个开关 + 计划卡编辑
> 修缺陷；③ 工作流步骤编辑器；④ **作业链看得见、断了能续（旗舰）** + 触发器补件
> （订阅关键词 / 任务时区）；⑤ 音频降噪；⑥ 帧动画导出；⑦ 上版三处界面入口 +
> DOCX 词句级格式。贯穿 ⑧：子进程等待超时 / 性能探针回自动路径 / 提醒日历文件替身。
> 可选轨：⑩ DPP forms 字段类型提示（P2）；⑪ Website 发版日清单；⑫ Rust 字幕 /
> ipynb / ics·vcf 提取器（连续两版顺延，本版提到 P1）。
> **本版旗舰（P1）只有一件**：让作业链在界面上看得见，某一步失败后改好参数从那一步
> 继续（④-1）。**P0 都是小改**：计划卡编辑丢 `detail`、上版三处界面入口、四处无超时的
> 子进程等待。**P0 位留给 v0.9.20 上手之后的问题**——你用下来觉得不对的优先插队。
> **核实先于规划**：五路只读取证（浏览器 / Agent / 融合与替人干活 / 视频与图片 / 办公与
> Rust）的结论逐条自己 grep 或读码复核；已剔除"看起来缺、实际已存在"18 项、据实改写
> 3 项（§0.3）；性能探针"必须前台"的前提今天实测不成立（§0.8）。
> **不做**：指纹防护、DoH 直连、扩展商店 / 真 Service Worker、签名公证（要开发者账号）、
> passkey / DRM / 跨平台；跨导航撤销；消息引用 / 多候选；应用内评估运行器；剪贴板触发；
> 工具三态权限（总是允许 / 询问 / 禁用）；PDF 对比 / 内容流级涂黑；PPTX 导出带图片；
> XLSX 条件格式；白板画布；视频防抖 / 嵌套序列；内容识别填充；非破坏裁剪。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（2026-12-13 取证） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 高。弹窗已有站点级开关与计数，但默认放行、拦截了用户不知道；闲置挂起、大页面守护、拼写检查、支付卡/地址导入、密码健康都已在 | ①-1 | DoH 直连、扩展商店、公证（外部依赖） |
| ② Agent 基础 | 高。审批规则引擎与桥齐全，能力页却只能看；计划卡编辑会丢步骤说明 | ②-1、②-2 | 消息引用、多候选、应用内评估运行器 |
| ③ 浏览器 + Agent 融合 | 中高。工作流能录、能放、能定时、能转技能，就是不能改 | ③-1、⑩ | 跨导航撤销 |
| ④ 浏览器替人干活 | 中。作业链能跑，但没有界面、不能续、不落盘；触发器有关键词与时区两个缺口 | **④-1（旗舰）**、④-2 | 剪贴板触发、作业链的定时触发 |
| ⑤ VideoPro | 高。音频链 EQ / 压缩 / 限制齐全，没有降噪；字幕转写与烧录已在 | ⑤-1 | 防抖、嵌套序列 |
| ⑥ ImagePro | 高。导出只有静帧；全应用唯一的 GIF 编码器在截图模块 | ⑥-1 | 非破坏裁剪、内容识别填充、形状布尔 |
| ⑦ 办公 | 中高。v0.9.20 的幻灯片结构 / PDF 安全 / Markdown 查找核心与桥都在，界面入口没接；DOCX 只能整段改 | ⑦-1、⑦-2 | PDF 压缩 / 对比、PPTX 导出带图片、XLSX 条件格式 |

### 0.2 范围守卫

- **必做**：P0 小改（②-2、⑦-1 的三处、⑧-1）；旗舰 ④-1；⑧-2 与 ⑧-3（今天两条规则的
  直接落地——"只测改过的"与"测试全自动"）；⑫（连续两版顺延，再裁就说不过去）。
- **应做**：②-1、③-1、⑤-1、⑥-1、⑦-2。
- **可裁剪（按此顺序）**：⑩ forms 类型提示 → ④-2 任务时区 → ④-2 订阅关键词 →
  ⑥-1 的 APNG / WebP（只留 GIF）→ ⑤-1 噪声门 → ⑫ 的 ipynb → ⑦-2 → ①-1（仅在 spike
  不成立时整项转为"只交提示与放行"）。
- **不做**：见状态头。
- 容量不足时整轨顺延并在本稿记录，不挤占七主题。

### 0.3 已剔除的"看起来缺、实际已存在"（2026-12-13 逐条 grep + 读码）

1. **弹窗的站点级开关与拦截计数**——v0.8.80 就有（`PermissionStore.swift:73-80`、
   `WebView.swift:3418-3427`）；v0.9.20 稿 ①-2 只写了"默认放行"。→ 本版只补全局默认档与提示。
2. **按工具拒绝的执行**——审批规则 deny 前置，先于一切放行路径（`AgentSessionStore.swift`
   约 5571–5581）。→ ②-1 不新造权限模型。
3. **审批规则的桥管理**——`GET /approvals/policy`、`POST /approvals/policy/add|remove`
   （`AutomationServer.swift:7025-7040`）。→ ②-1 只差界面与"禁用的不进请求"。
4. **拼写检查**（2026-12-10 缺口报告记为缺失）——`SpellCheckCore` / `SpellCheckService` /
   `SpellCheckPanel` 三个文件在（v0.9.15）。
5. **支付卡 / 地址导入**（同一份报告说无导入）——`PaymentCardImportCore` / `AddressProfileImportCore`。
6. **PWA 显示模式与主题色**（同一份报告说未生效）——`PWADisplayCore.swift:17-27,62-64`。
7. **Web App 通知回调**（同一份报告说会丢）——`WebAppWindowView.swift:188` 已注册 handler。
8. **nativeMessaging**（同一份报告说缺）——`NativeMessagingCore` + `NativeMessagingHostStore`。
9. **闲置自动挂起与大页面守护**——`Settings.swift:152-157`（闲置分钟数，改了即时生效）；
   `TabManager.swift:574-611`（子代理取证）。
10. **密码生成 / 健康判定 / 泄露查询**——`PasswordGeneratorSheet` / `PasswordHealth` /
    `PasswordBreachService`。
11. **Markdown 查找替换与字数的核心和桥**——v0.9.20 ⑦-3 已落地（`MarkdownEditCore`，
    桥 `AutomationServer.swift:631-632`）。→ ⑦-1c 只接界面。
12. **PDF 涂黑 / 水印 / 打开密码的核心和桥**——v0.9.20 ⑦-2 已落地（`PDFSecurity.swift:75,105,135`）。
13. **PPTX 幻灯片结构的核心和桥**——v0.9.20 ⑦-1 已落地（`pptx-slides` 12/12）；隐藏标记的位置
    在 ⑦-1a 里修正并进了界面（现为 23/23）。
14. **带超时的子进程执行**——`ProcessTimeout.run`（`App/ProcessTimeout.swift:20-57`，v0.9.1）。
    → ⑧-1 是接线与修管道排空，不是新写。
15. **剪贴板变化监听**——`ClipboardHistoryStore` 每 1.5 秒轮询 changeCount
    （`ClipboardHistoryStore.swift:45-66`）。→ 剪贴板触发只差一根线（本版仍不做，见 §0.4）。
16. **定时任务的"未来 N 次运行"**与 OPML 导入导出——已在。→ ④-2 只补关键词与时区。
17. **视频侧**：关键帧过冲缓动（back / bounce / elastic）、字幕烧录入画、合成器真取
    Vision 前景蒙版、单帧 WebP 导出——都已在，不当新功能排期。
18. **性能探针"必须前台"**——见 §0.8，今天实测后台 7/7。

**据实改写的 3 项**：作业链不是"缺一个续跑按钮"，而是**没有界面 + 不能续 + 不落盘**
（④-1 因此够得上旗舰）；弹窗不是"没有拦截"，而是"默认放行 + 拦了不提示"（①-1）；
工具权限不是"没有规则"，而是"规则只能从桥和审批卡沉淀，界面上没有开关"（②-1）。

### 0.4 已拍板 / 开放问题

**已拍板（沿用）**

- 弹窗默认拦截做成设置项、**默认开**、spike 先行（v0.9.20，2026-12-12 用户「按建议」）。
  本版补一条判据（①-1 的 spike (c)），不成立时默认改关并在稿里记录。
- 发版闸门只跑发布产物两项，其余按需（用户 2026-12-13）。性能探针因此**保持按需**，
  不因为"现在能自动跑了"就加进默认闸门。
- 每项一个已验证的提交；开发期只提交不推送；只在用户说「发」之后调度。
- **2026-12-13 用户「开始」**：下面开放问题 1–6 全部按默认值拍板——旗舰 ④-1 作业链；
  工具开关只做"禁用 / 启用"两态；弹窗默认开 + spike 判据 (c)，不成立则默认改关；
  续跑可改失败步骤的参数；⑫ 三个提取器全做；剪贴板触发本版不做。

**开放问题（2026-12-13 提出，1–6 已按默认值拍板；第 7 条持续有效）**

1. **旗舰**：④-1 作业链（看得见 + 从失败步续跑）。默认就它。备选：③-1 工作流步骤
   编辑器、⑦-2 DOCX 词句级格式。
2. **工具开关的粒度**：默认只做"禁用 / 启用"两态；"总是允许 / 询问 / 禁用"三态留下一版。
3. **弹窗默认值**：沿用"默认开"，但新增判据——异步回调里打开的 OAuth 形态弹窗在默认
   拦截下仍能用；不成立则默认改关，只交"已拦截"提示与一键放行。→ 2026-12-14 落地时按此
   执行：(c) 不成立（XHR、≥1 秒定时器、读完响应体都被拦），**默认关**。
4. **续跑时允许改失败步骤的参数**：默认允许（这正是续跑的意义），界面写明"这一步可能
   已产生部分结果；已成功的步骤不会重跑"。
5. **⑫ 的范围**：默认字幕 + ipynb + ics/vcf 全做（都是纯文本解析，不引依赖）。
6. **剪贴板触发**：默认本版不做——剪贴板内容会进模型请求，需要单独想清楚隐私边界
   （只匹配模式、不存原文、密码管理器标记的拷贝永不触发）。
7. **v0.9.20 用下来的问题**：有就插到 P0。

### 0.5 交付清单（规划）

| # | 条目 | 优先 | 定向检查（预估项数） |
|---|---|---|---|
| ①-1 | 弹窗拦截收尾：全局默认档 + 已拦截提示 | P1 · spike 先行 | `popup-block` 20、`webapp-window`（已落地） |
| ②-1 | 工具逐个开关 | P1 | `agent-tool-toggle` 19、E83、`tools`（已落地） |
| ②-2 | 计划卡编辑不丢 `detail` | P0 小改 | harness ~3、E79 扩 1 条断言 |
| ③-1 | 工作流步骤编辑器 | P1 | `workflow-edit` 15（已落地） |
| ④-1 | **作业链：看得见 + 断了能续（旗舰）** | P1 | `job-chain` 55、E82、`tools`（已落地） |
| ④-2 | 触发器补件：订阅关键词 + 任务时区 | P2 | `task-triggers` +4 |
| ⑤-1 | 音频降噪 | P1 | `video-audio-fx` 23（+5，已落地） |
| ⑥-1 | 帧动画导出 | P1 | `image-animation` 9（已落地） |
| ⑦-1 | 上版三处界面入口（幻灯片右键 / PDF 安全 / Markdown ⌘F）+ 修正上版 PPTX 隐藏标记的位置 | P0 小改 ×3 | `ui-tails` 74、`pptx-slides` 23（已落地） |
| ⑦-2 | DOCX 词句级格式 | P1 | `docx-edit` +6 |
| ⑧-1 | 子进程等待超时 | P0 | `process-timeout` |
| ⑧-2 | 性能探针回自动路径 | P1 | 后台 `perf-probe` 连跑 2 次 |
| ⑧-3 | 提醒 / 日历文件替身 | P1 | `reminders`（MUSCLE4 5/5，已落地） |
| ⑧-4 | 后台实例不借用就拿不住前台（实施中新发现） | P0 | `focus-loan` +8（已落地） |
| ⑩ | DPP forms 字段类型提示 | P2 | `dpp-forms` +4 |
| ⑫ | Rust：字幕 / ipynb / ics·vcf 提取器 | P1 | `sidecar` 55（+9，已落地） |

### 0.6 依赖顺序

```
批 A（小改先清场，各自独立提交）
  ②-2 计划卡 ─┐
  ⑦-1a/b/c 三处界面入口 ─┼─ 互不依赖
  ⑧-1 子进程超时 ─┤
  ⑧-2 性能探针后台 ─┴─► ⑧-3 提醒日历替身（都动封闭实例的运行口径，先 ⑧-2 再 ⑧-3）
批 B（旗舰）   ④-1：纯逻辑 → 落盘 → Runner → 界面 → 桥 → 工具 → E82
批 C（管得住） ②-1 工具开关（在 ④-1 之后，一次收录新工具）→ ①-1 弹窗（spike 先行）→ ⑫ Rust
批 D（改得动） ③-1 工作流步骤编辑器（与 ④-1 无依赖，可并行）
批 E（编辑器） ⑤-1 降噪 → ⑥-1 帧动画
批 F（收尾）   ⑦-2 DOCX 词句格式 → ④-2 触发器补件 → ⑩ forms 类型提示
```

- ②-1 排在 ④-1 之后：两件都改请求里的工具表，一次把 `resumeJobChain` 收进索引与能力页。
- ⑧-2 排在 ⑧-3 之前：先确立"后台封闭实例能跑什么"，再让 MUSCLE4 回到自动路径。
- 每批独立构建；改了源码必须重编译重签再跑 E2E（v0.9.20 ⑦-1 的教训）。

### 0.7 上版尾巴收口矩阵（v0.9.20 → v0.9.21）

| v0.9.20 留下的 | 去向 |
|---|---|
| ①-2 默认拦截无手势弹窗（spike 未做） | ①-1（加判据 (c) 与"已拦截"提示） |
| ⑤-2 音频降噪 | ⑤-1 |
| ⑥-2 帧动画导出 | ⑥-1 |
| ⑦-1 幻灯片右键菜单 | ⑦-1a |
| ⑦-2 查看器按钮入口（页操作菜单） | ⑦-1b |
| ⑦-3 ⌘F 浮条与状态栏字数 | ⑦-1c |
| ⑩ forms 字段类型提示 | ⑩（P2） |
| ⑫ 字幕 / ipynb / ics·vcf 提取器 | ⑫（提到 P1） |
| H6 四处无超时等待 | ⑧-1 |
| perf 未跑（当时是手动项） | ⑧-2（已实测后台可跑） |
| MUSCLE4 的 5 项没有自动覆盖 | ⑧-3 |
| 计划卡编辑丢 `detail`（本版取证新发现） | ②-2 |

v0.9.20 的发版闸门数字（发版后回填到它自己的状态段）：回执 `63344b2a`（Release 增量构建
零警告 + 冒烟 48/48）；同一份应用代码上 190 为 191/191（×4）、agent-eval 220/220；
perf 未跑（当时需前台）。

### 0.8 取证记录：本版新发现是怎么核实的

- **五路只读取证**：浏览器、Agent、融合与替人干活、视频与图片、办公与 Rust。每条要进稿的
  "MISSING / PARTIAL" 都自己读到了实现，或用类型名 / API 名 / 界面字符串三种写法 grep
  （候补池 13 条换名复核全部 0 命中）。行号以 2026-12-13 的 main（`5bf569e4`）为准。
- **性能探针后台可行性（今天实测一次）**：把 `tests/perf-probe.py` 复制到 /tmp、只去掉
  `--activate`，其余不动，Release 产物：**7/7 通过**——首窗 338ms、启动审计 337ms、大页面
  domNodes 30008、导航守卫 probes +1 / skipped +4、内存压力下调速 paused 且下载并发 0、
  41 标签恢复 54ms、意外懒建 0（阈值 1500 / 700 / 250ms，`tests/perf-baseline.json`）。
  跑完无残留进程、桥已关。**未验证**：锁屏 / 熄屏下的后台运行；只跑了一次，属可行性信号，
  不是稳定性结论。
- **没有自己读、只采信子代理的行号**（进稿时都标了"子代理取证"，取用时复核）：
  `AudioFXRenderService.swift:118-134`、`ImageEditorSession.swift:1073-1075`、
  `PWADisplayCore.swift:17-27`、`scripts/sign-app.sh:44-52`、`TabManager.swift:574-611`、
  `PluginBackgroundRuntime.swift:17-21` 的语义描述。
- **不是本版范围、但值得记一笔的读码发现**：`ProcessTimeout.run` 在等进程退出期间不排空
  输出管道（子进程输出超过 64KB 会写满阻塞）——并进 ⑧-1 一起修。

---

## 一、浏览器基础能力

### ①-1 弹窗拦截收尾：全局默认档 + "已拦截"提示（P1 · spike 先行）

**用户场景**：打开内容站 / 下载站，没点任何东西就弹出广告窗或跳转标签。反过来，登录
弹窗被站点规则拦掉时，页面上没有任何提示，用户只会觉得"登录按钮坏了"。

**现状依据（PARTIAL）**：
- EXISTS 站点级规则与计数：`PermissionStore.popupsAllowed(for:)`（未设置 = 允许，
  `Settings/PermissionStore.swift:77-80`）、`notePopupBlocked()`（`:73-75`）；决策树
  `WebView.swift:3410-3447`（外链 → 系统应用；站点 deny → 拦截；脚本文档 / 带尺寸 →
  真弹窗，OAuth 靠 opener；否则转标签）。
- EXISTS 引擎偏好：`javaScriptCanOpenWindowsAutomatically = true`
  （`WebView.swift:538`；自动播放策略为 `.never` 时顺带关掉，`:549-551`）。
- MISSING 全局默认档；MISSING 用户可见提示——`popupBlocks` 全仓只有桥在读
  （`AutomationServer.swift:12425`）。

**设计契约**：
- spike 三条都成立才做"默认开"：(a) `javaScriptCanOpenWindowsAutomatically = false`
  确实拦掉无手势的 `window.open`，点击触发的照常；(b) 视图创建**之后**改这个偏好仍生效
  （按站点放行需要）；(c) **异步回调里打开的 OAuth 形态弹窗**（先取令牌再 `window.open`，
  调用时已无手势）在默认拦截下是否还能打开——这是"默认开"最可能翻车的地方。
- 设置「拦截无用户手势的弹窗」（默认开，见开放问题 3）；纯逻辑 `PopupPolicyCore`：
  设置 × 站点规则 → 决策（站点 deny 优先；显式 allow 次之；都没有时看设置）。
- 提示：页面世界探针统计 `window.open` 返回 null 的次数 → 既有消息通道回报 →
  `Tab` 上的本页计数；站点控件浮层加一行「已拦截 N 个弹窗 · 本站始终允许」
  （写既有站点规则 allow）。
- Web App 窗口同一棵决策树与偏好同步（`WebApps/WebAppWindowView.swift`）。
- 桥：`GET /popups/blocked?index=N`、`POST /popups/allow {host}`；设置的桥读写加新键。

**验收矩阵**：spike 结论记进本稿；harness ~6（决策表：设置开关 × 站点规则三态）；
E2E `popup-block` ~7（新定向区）：夹具页加载即 `window.open` → 不开新标签、计数 ≥ 1、
桥可读；模拟点击触发的 → 开；`POST /popups/allow` 后 → 开（是否需要重载按 spike (b)）；
带尺寸的 OAuth 形态 → 按 spike (c) 的结论断言；设置关 → 恢复放行；站点 deny 规则仍优先。
离屏快照：站点控件浮层的提示行。

**风险与回退**：引擎级拦截没有回调，被拦时应用不知道——靠探针计数兜底（探针被页面清掉
只少计数，不影响拦截）。默认开会误拦依赖无手势弹窗的站点 → 提示行就是出口，spike (c)
不成立就改默认关。回退 = 设置关。

**spike 结论（2026-12-14，独立 WKWebView 小程序，不碰产品代码）**：本地夹具页（加载即开、
2.5 秒后再开、合成 `<a target=_blank>` 点击；按钮：同步 / fetch → 开窗 / XHR → 开窗 /
setTimeout 0–3000 毫秒 → 开窗）跑在一个 `.prohibited` 的小程序里，真实 NSEvent 投给自己的窗口
（不占前台，锁屏下也能跑）：
- **(a) 成立**：`javaScriptCanOpenWindowsAutomatically = false` 时，页面加载即开的 `window.open`、
  2.5 秒后的、合成的 `<a target=_blank>` 点击（含子框架里发起的）全部被引擎拦掉——宿主回调都不
  发生，页面只看到 `null`；真实点击触发的照常开。
- **(b) 成立**：视图创建之后改这个偏好立即生效（两个方向都行）——站点 allow / 设置开关都不用刷新。
- **(c) 不成立**：点击之后的异步回调里再开窗——`fetch` 之后**不读响应体**：能开（任意延迟，试到
  3 秒），`await fetch()` 后在同一个 async 函数里：能开；**读完响应体**（`text()` / `json()`）再开：
  被拦；**XHR 之后**：即使 0 毫秒也被拦；`setTimeout`：< 1 秒能开、≥ 999 毫秒被拦。
  按开放问题 3 的判据（"不成立则默认改关"）：**设置默认关**。产品里还多一类被拦——DevTools
  网络监控会 `response.clone()` 采集响应体，克隆出的分流让手势传不进后续回调（独立小程序里装上
  同款包装即可复现），所以"fetch 完读完响应体再开窗"在 Desire 里也开不出来（修复方向见候补池）。

**已落地（2026-12-14）**，与设计契约的出入：
- 设置 `blockGesturelessPopups`（默认关）+ 纯逻辑 `PopupPolicyCore`（设置 × 自动播放「从不」档 ×
  站点规则）。站点 deny 时引擎保持放行——让每一次尝试都走到决策树，计数才准；站点 allow 压过
  设置，是误拦之后的出口。桥：`GET/POST /settings/popup-block`、`GET /popups/blocked?index=N`、
  `POST /popups/allow {host}`。
- 引擎偏好按同一个决策表同步：创建期、主框架导航决策点（**提交前**——等到 didCommit 才改，页面
  加载即 `window.open` 会赶在偏好前面漏网）、didCommit、`updateNSView`、以及设置 / 站点规则变化
  的通知（`popupPolicyChanged`）；值没变不重复写。
- 计数：站点规则拦的由决策树精确计；引擎拦的没有回调，靠 page world 探针 `popup-probe.js`
  （包一层 `window.open`，拿回 `null` 就报一笔；`toString` / `name` / `length` 看着像原生），宿主
  只在本页确实在拦时计数。站点面板「已拦截 N 个弹窗 · 本站始终允许」一行；离屏快照用
  `popupBlocks` 参数拍得出来。
- **补了一个既有漏洞**：`target=_blank` 链接走的是导航策略里"直接开标签"的捷径，从来不经过开窗
  决策树——站点规则设了「拦截弹窗」照样开标签。现在那条捷径也查站点规则并计数。
- 页面加载后**首个**无手势 `window.open` 有时被 WebKit 在委托前短路（`permissions-e2e` 里也记着
  这个既有观察）——E2E 的"放行"断言因此是 2–3 个而非固定 3 个。

**验收数字**：harness +7（6940 / 0，PopupPolicyCore）；`popup-block` E2E 20/20（新实例连跑三次，后台实例、
锁屏、全程不占前台）；`webapp-window` 27/27；`permissions-e2e` 20/21（唯一失败是它自己的"实例在
前台"前置——⑧-4 之后后台实例不再占前台，与本次改动无关）。站点面板离屏快照带 / 不带「已拦截」
一行各拍一张，按像素差异断言（离屏宿主高度固定，看图高看不出来）。pytest 无法覆盖的：真实用户
点击（E2E 用 `/execute` 的脚本手势——`/editor/synthetic` 的真实 NSEvent 到不了 SwiftUI 宿主里的
网页视图，原因没查清）；Web App 窗口的弹窗策略没有单独断言（只跑了既有 27/27）。

**依赖与顺序**：批 C；spike 之前不写产品代码（已按此执行）。

---

## 二、Agent 基础能力

### ②-1 工具逐个开关（P1）

**用户场景**：不想让 Agent 碰某个工具——`runCommand`、`downloadMedia`、某个 MCP 工具。
现在只能在审批卡上点拒绝后去规则里看，或者开白名单模式；没有一个直接的开关。

**现状依据（PARTIAL）**：
- EXISTS 规则引擎与桥：`ApprovalPolicyStore.addRule(toolName:decision:host:)`
  （`ApprovalPolicyStore.swift:43-60`；决策只有 allow / deny，`ApprovalPolicy.swift:20-23`）、
  `removeRules(toolName:host:)`（`:69-77`）；deny 前置执行；桥
  `GET /approvals/policy`、`POST /approvals/policy/add|remove`。
- EXISTS 白名单模式：`AgentPreferenceStore.allowedTools`（界面在
  `AgentSettingsSection.swift:1096-1138`）——语义是"白名单内的写类工具免询问"
  （`AgentSessionStore.swift:5717-5723`），不是"禁用其余"。
- MISSING 界面开关：能力页每行只有名称 / 说明 / 用量 / 风险标签
  （`AgentCapabilitiesView.swift:208-241`）；规则区只能查 / 删 / 全清（`:286-305`）。
- MISSING "禁用的不进请求"：请求的 tools 列表（`AgentSessionStore.swift:3435`）与提示词
  工具索引（`:2647`；子代理 `:4400,4440`）不过滤被 deny 的工具——模型照样看得见、照样会试。

**设计契约**：
- 能力页每行尾部开关（`.switch` / `.mini`）：关 = 写全局 deny 规则；开 =
  `removeRules(toolName:)`（只删全局规则，站点级规则不动）；显示态 =
  `approvalStore.decision(for: name) == .deny`。只做"禁用 / 启用"两态（开放问题 2）。
- 标题栏筛选片「已禁用 N」；禁用行置灰，灰字写明后果（"Agent 将无法…"）。
- 禁用工具不进请求：纯逻辑 `ToolGateCore.disabledNames(rules:) -> Set<String>`；
  `streamTools`、提示词索引、子代理请求按同一份集合过滤。工具表是请求前缀的一部分——
  开关只在下一次请求生效，回合中途不变。
- 兜底：在飞回合的旧请求里还带着的工具，闸门仍按 deny 前置拒绝（既有路径，`Error: ` 前缀）。
- 危险工具同样只能禁用，不能在这里"总是允许"。禁用 `askUser` 之类会断沟通的工具时二次确认。
- 三语文案 + AX 标签「禁用 <工具名>」。

**验收矩阵**：harness ~4；E2E `agent-tool-toggle` ~6（新定向区，假端点抓请求体）：
禁用一个读页工具 → 请求体 `tools[].function.name` 不含它、系统提示词索引不含 →
在飞的旧请求硬调它 → 回执是 `Error:` 拒绝 → 启用 → 请求体恢复；站点级 deny 规则在
开关开合后保留；重启后规则仍在。agent-eval E83：禁用某工具后让模型做需要它的事 →
模型不调用该工具并如实说明（断言双语）；工具目录对账 `tools` 不变红。离屏快照：能力页
开关态与"已禁用"筛选。

**风险与回退**：禁用读页类工具会让 Agent"看不见页面"——行内说明后果；禁用清单进同步
之前先确认 `approval-policy-rules` 是否同步域（不是则本机生效，界面注明"仅本机"）。
回退 = 开关逐个打开（规则可逐条删）。

**已落地（2026-12-13）**，与设计契约的出入：
- 开关落在既有审批规则上：关 = 一条**全局** deny 规则，开 = 删掉这条
  （`ApprovalPolicyStore.setToolEnabled`）。显示态不看 `decision(for:)`，看
  `ToolGateCore.disabledNames(rules:)`——站点级规则（host 非 nil）是"这个站点上问不问"，不参与
  判定。要确认的两个是 `ToolGateCore.criticalTools`（`askUser`、`useTools`）。
- 开关落规则是纯函数 `ToolGateCore.toggled`。比契约多一条：工具原本是"总是允许"时，关掉把这条
  规则改成 deny 并把原决策记在新字段 `ApprovalPolicy.suspendedDecision` 里，打开时**还原**——
  契约写的"开 = `removeRules`"会顺手删掉用户沉淀的放行（关一次再开，就回到每次询问）。
- 无障碍标签是**工具名本身**、值是开 / 关（契约写的「禁用 <工具名>」是三态语义下的动作标签；
  开关是两态，同一个标签在"开着"时会读反）。
- 请求侧在回合开始时快照（`turnDisabledTools`）：工具表、提示词索引、只读并行批、子代理工具表、
  `listTools`、crew 工具表与 `/tools` 命令用同一份集合；回合中途改开关从下一回合生效。
  `useTools` 被关时回合不再精简工具（没有加载口，精简出去的回不来）。在飞的旧请求里硬调，由
  审批闸的 deny 前置拒绝（既有路径）；串行调用与只读批另有一道名字闸，直接回 `Error: …`。
- 验收拆成两处：请求体那一侧（工具表 / 索引不含、硬调被拒、`listTools` 查不到、打开后恢复）放在
  agent-eval E83——抓请求体的假端点基建在那里；E2E `agent-tool-toggle` 管规则落盘、重启与界面。
- 界面两处是截图实踩后改的：①「已禁用 N」筛选片按下后**只留工具表并回到顶部**——首版只过滤行，
  常驻能力那一整段还在，点了筛选首屏看不出变化；②置灰只淡名称与说明，后果那一行保持可读。
  行内工具说明的提示只挂在文字上：挂整行会盖掉开关与用量各自的提示（无障碍树的 AXHelp 也跟着
  是整行那份）。

**验收数字**：harness +15（6933 / 0；ToolGateCore 的判定与落规则，含旧规则文件缺
`suspendedDecision` 的解码）；`agent-tool-toggle` E2E 19/19（界面段 10 条实跑，未跳过）；
E83 53/53；`tools` 三项通过。能力页五种状态（默认 / 关掉 / 筛选 / askUser 确认框 / 取消后）的
整窗截图已目检。

**没有自动覆盖的**（之后屏幕锁了，界面段按约定跳过，下面几条等解锁后随 `agent-tool-toggle`
补跑）：
- E2E 里后加的三条界面检查没有实跑过——"总是允许的工具关掉再打开，放行还在"（落规则的纯函数
  已由 harness 覆盖，这三条验的是开关到 `setToolEnabled` 那一段）。
- 行提示挪到文字上之后：开状态开关的 AXHelp 在锁屏前读到是对的，关状态的那句没有读到。
- 回合中途关掉开关、旧请求再调它（设计是下一回合生效 + 审批闸兜底，时序上没法稳定构造）。
- crew 工具表与 `/tools` 命令的过滤（同一份集合，没有单独断言）。

**依赖与顺序**：批 C，在 ④-1 之后。

---

### ②-2 计划卡编辑不丢 `detail`（P0 小改）

**现状依据（MISSING）**：「Save & Run」把草稿按行拆成步骤时只建 `Step(summary:)`
（`AgentPanel.swift:1894-1895`），原计划每一步的 `detail` 全丢（`PlanModeCore.Step`
是 `{summary, detail?}`）——用户只是改了个措辞，执行时步骤说明却没了。

**设计契约**：纯逻辑 `PlanModeCore.mergeEdits(original:, draftLines:) -> [Step]`——行数
与原步骤对得上时按序带回 `detail`；增删过行时只给能按序对上的行带回。

**验收**：harness ~3（等长、少一行、多一行）；E79 扩 1 条断言（带 `detail` 的计划 →
编辑保存 → 运行中的步骤仍带 `detail`）。

**已落地（2026-12-13）**：合并逻辑放在 `PlanModeCore.mergeEdits`（最长公共子序列对齐概要；
相同行直接对应、等长改动块按位置对应、行数不等的块不带 detail、编辑方自带的 detail 优先），
由 `AgentSessionStore.resolvePlan(.edit)` 调用——界面（`PlanCard`）与桥 `/agent/plan/resolve`
两条路都走它，视图仍只按行传概要。验证：**harness +7（6853/0）**；**E79 扩为 17 条断言**
（新增第三份计划 → 桥 `edit` 只传改了措辞的概要 → 假端点看到带原 detail 的批准消息才执行，
`--only E79` 59/59）。跑前跑后用户偏好与钥匙串基线不变。

**依赖与顺序**：批 A。

---

## 三、浏览器 + Agent 融合

### ③-1 工作流步骤编辑器（P1）

**用户场景**：录好的十二步工作流，站点改版后第 5 步选择器失效、某步的值填错、多录了
一步——现在只能整条重录或删掉。

**现状依据（PARTIAL）**：
- EXISTS 录制 / 回放 / 定时 / 转技能 / 模板库（`WorkflowStore.swift:23-132`、
  `WorkflowPlayer.swift:20`；桥 `/workflow/start|stop|list|run|delete|offer|schedule…`，
  `AutomationServer.swift:508-517`）。
- EXISTS 步骤模型字段齐全且可变（`Workflow.swift:25-54`：kind / selectors / value / url /
  sensitive / note）。
- MISSING 步骤编辑：库操作只有 `rename` / `setOfferOnVisit` / `delete`
  （`WorkflowStore.swift:150-172`）；面板行只有 Offer / Run / 转技能 / 定时 / 删除
  （`WorkflowPanel.swift:133-198`）；`editStep|reorderStep|updateStep(|WorkflowStepEditor`
  全仓 0 命中。

**设计契约**：
- 纯逻辑 `WorkflowEditCore`（Foundation-only）：`move`（越界拒绝）、`delete`（删到 0 步 =
  非法，返回原值）、`update`（选择器合法性走 `WorkflowLogic.isValidSelector`；navigate
  必须有 url；标成敏感 = 清空 value；敏感步骤不允许填值）、`insert`（只允许手工加
  navigate / waitFor / key，点击与输入仍靠录制）。
- Store：`updateStep` / `moveStep` / `deleteStep` / `insertStep`——都更新 `updatedAt`
  并保存。定时回放与"访问提示"运行时才读工作流，自动用到新步骤。
- UI：面板行加「Edit…」→ `WorkflowStepEditorSheet`（本 Feature 内的 Panel）：步骤列表
  （类型图标 + 备注 + 选择器 / 值摘要），行内改值 / URL / 选择器 / 备注，↑↓ 移动，删除，
  插入；保存 / 取消；带 `#Preview`。
- 桥：`POST /workflow/edit {id|name, op: update|move|delete|insert, …}`；
  `GET /workflow/list` 每条带 `steps[]`。
- 三语 + AX。

**验收矩阵**：harness ~10（四种操作的合法与非法分支、敏感值清空、删到 0 步拒绝）；
E2E `workflow-edit` ~8（新定向区）：模板生成 3 步 → 改第 2 步的值 → `/workflow/list`
读回新值 → 回放用到新值；移动后重启仍在；删除 1 步 → 2 步；非法选择器被拒且不改文档；
标敏感 → value 为 nil；插入 navigate 步 → 回放先到新 URL。离屏快照：编辑面板。

**风险与回退**：改坏选择器 = 回放失败（回放器本就按多候选顺序尝试，失败如实报）；
定时回放进行中编辑——回放拿的是启动时的值类型快照，不冲突。回退 = 「Edit…」不显示，桥保留。

**已落地（2026-12-14）**，与设计契约的出入：
- 纯逻辑 `WorkflowEditCore`：`validSelectors`（去空白 / 去重 / 保序）、`updated`（选择器全
  非法拒绝、navigate 的 URL 必须是 http(s)、`value` 空串 = 清空、`sensitive: true` 顺手清值、
  敏感步填值直接拒）、`moved`（越界拒绝、原位不变）、`deleted`（删到 0 步 = `lastStep`）、
  `inserted`（`0…count` 位置、只能 navigate / waitFor / key、插进去的步骤过同一套校验、200
  步上限）。失败统一是 `Failure` 枚举（带英文文案），桥原样回 `error`，界面换成三语文案。
- Store 四个方法 + `replaceSteps`（编辑器保存整份步骤表：逐条校验，任何一步不合法整份不落）；
  改动都更新 `updatedAt` 并落盘，回放与定时任务下次运行自动用新步骤。
- 桥 `POST /workflow/edit`（op = update | move | delete | insert）；`/workflow/list` 的
  `stepDetails` 补了 `note`。BRIDGE.md 补了工作流一节（此前没有）。
- 界面：面板行加铅笔「编辑步骤」→ `WorkflowStepEditorSheet`（560×560）：类型图标 + 摘要 +
  敏感徽章，↑↓ 移动、删除、插入菜单；选中一步在下方改 URL / 选择器（每行一个）/ 值 / 备注 /
  敏感开关。离屏快照名 `workflowedit`（夹具工作流在 init 里备好）。
- 与契约的出入：**模板只生成 1 步**，所以 E2E 用"真录制"造 3 步（在夹具页上点按钮、填
  input、改 select，走 `workflow-recorder.js`），顺带把编辑器用在真实录制产物上；手工插入的
  `wait` 步默认没有选择器，保存时会提示"每个点击 / 输入 / 选择步骤至少一个合法选择器"，
  由用户补上（不替用户编一个假选择器）。

**验收数字**：harness +19（测试里有 12 条断言、含同样内容的边界分支，6962 / 0）；E2E
`workflow-edit` 15/15（新实例一次通过：录制 3 步 → 改值 → 回放用新值 → 非法选择器被拒 →
移动 / 超界拒绝 → 重启后顺序仍在 → 删除 → 标敏感与再填值被拒 → 插入 navigate 后回放先到
新 URL 且剩余步骤照常）；编辑面板离屏快照已拍出（截图为 560×560 面板本身）；Debug 零代码
警告；新增 23 条三语文案。

**没有自动覆盖的**：编辑器的手工操作（AX 段没跑——锁屏；离屏快照只证明布局）；`waitFor`
与 `key` 步的回放行为（沿用既有回放器，本次没改）；"定时任务用上新步骤"只按"运行时读
工作流"的代码路径论证，没有单独的定时回放检查。

---

## 四、浏览器替人干活

### ④-1 作业链：看得见 + 断了能续（P1 · 旗舰）

**用户场景**：让 Agent 跑一条"抓取 → 转换 → 打包 → 发通知"的链，第 3 步因为路径写错
失败。现在链就停在那一刻，界面上只有几条叫「链名 · step N」的作业，看不出这是一条链、
停在第几步、为什么停；想继续只能整条重来——已成功的步骤再跑一遍（"发通知"重跑就是事故面）。

**现状依据（PARTIAL）**：
- EXISTS 推进引擎：`JobChainRunner`（`JobChainRunner.swift:39-81`；终态回调
  `JobEventCenter.swift:22`）、纯逻辑 `JobChainCore`（占位符替换 / 校验 / 推进，
  `JobChainCore.swift:42-99`，已进 harness：`tests/run.sh:176`）、三种步骤启动器
  command / officeBatch / imageBatch（`:93-139`）；入口 = 工具 `runJobTemplate`
  （`BrowserToolProvider+Jobs.swift:312-320`）与桥（`AutomationServer+Jobs.swift:315-325`）。
- MISSING 界面：全仓没有一处 View 引用 `JobChainRunner`；作业面板只有
  需复查 / 运行中 / 中断 / 失败 / 完成五段（`JobsPanel.swift:254-262`）。
- MISSING 续跑：某步非 `done` 即 `.stopped` 且是终态（`JobChainCore.swift:90-99`、
  `JobChainRunner.swift:70-72`），停因只进日志；`launchStep` 私有且需要上一步产物路径
  （`:84`）；启动失败的步骤不留 jobID（`:141-151` 只在成功时记）。既有的"恢复"只覆盖
  单命令作业（`JobResumeCore.swift:6-8`）；检查点把 failed 视为终态
  （`JobCheckpointCore.swift:186-188`）。
- MISSING 落盘：`runs` 只在内存（`:35`；头注释 `:12-13`"链本身不另落盘"）；上一步产物
  路径每次从作业台账现查（`:60,74`），台账只留 300 条且"清理已完成"会删
  （`JobStore.swift:19,224-228`）——隔几天再想续，产物路径可能已经查不到。

**设计契约**：
- 纯逻辑 `JobChainCore` 扩展（Foundation-only）：
  `stepStates(stepCount:startedJobIDs:jobStates:) -> [StepStatus]`
  （`pending / running / done / failed / cancelled / unknown`；没记 jobID 的步骤 = 未完成）；
  `resumePoint(_:) -> ResumeDecision`（`.at(index)` 第一个非 done 且非 running 的步骤 /
  `.busy` / `.finished`）；`validatePatch(steps:index:params:)`（与模板同校验：第一步不得
  含占位符、kind 不可改、未知键拒绝）。
- 落盘：`ChainRun` 改 Codable，**新增字段全部 Optional + `decodeIfPresent`**：
  `templateID`、`stopReason`、`createdAt`、`updatedAt`、`stepArtifacts: [String]?`
  （每步完成时把产物路径拍进链记录——续跑不再依赖台账还留着那条作业）。DiskStore 键
  `ops.jobs.chains`，**本地键，不是同步域**（同步域白名单在服务端，加域要发后端）；
  只留最近 20 条 + 7 天。
- Runner：`resume(runID:, patch: [Int: [String: String]]? = nil)`——定位续跑点 → 套补丁
  并校验 → 取 `stepArtifacts[index - 1]` 作 `{prev.artifact}` → 状态回 `.running`、清停因
  → `launchStep`。拒绝：运行中、已完成、补丁非法、"本步引用占位符但上一步产物路径已缺失"。
  启动时对账：落盘为 running 但其步骤作业已不活动 → 标 `.stopped("应用退出时中断")`。
- 工具：新增 `resumeJobChain {chainID|name, patch?: {"<步号>": {…}}}`，风险分级与
  `runJobTemplate` 同级（`ToolRisk.swift:177`、`AgentMode.swift:27,32` 的清单同步）；
  `runJobTemplate` 的回执末尾加一句"某步失败后修好原因，可用 resumeJobChain 从该步继续"。
  失败统一 `Error: ` 前缀。
- 界面：作业面板顶部加「作业链」段——卡片 = 链名 + 状态 + 步骤圆点行（✓ / ⟳ / ✗ / ○）+
  停因；停住的链有「从第 N 步继续…」→ `JobChainResumeSheet`（显示失败步骤的参数、可改、
  写明"这一步可能已产生部分结果；已成功的步骤不会重跑"）；运行中的链可取消；点卡片进
  链详情（步骤列表，每步链到对应作业）。
- 桥：`GET /jobs/chains`（stepStates / stopReason / 可续跑点）、
  `POST /jobs/chains/resume {chainID, patch?}`（单作业的 `/jobs/resume`、
  `/jobs/interrupted/resume` 保持不变）；`docs/BRIDGE.md` 与 `ep(...)` 文档同步
  （`tests/check-routes.py` 是静态闸门）；工具名夹具刷新（`check-capture-actions.py --fix`）；
  `tests/targeted.json` 登记。
- 三语 + AX；能力页与工具索引自动收录新工具。

**验收矩阵**：
- harness ~14：六态推导、续跑点三分支（含"启动失败未留 jobID"）、补丁校验、`ChainRun`
  编解码往返与缺键解码、保留策略。
- E2E `job-chain` ~10（新定向区 `tests/job-chain-e2e.py`；封闭实例、全自动）：三步链的
  第 2 步用 `officeBatch` + 不支持的 `format`——启动阶段就被入参校验挡回
  （`OfficeBatchStore.swift:21-29`，返回 failure、不留 jobID），正好覆盖"启动失败"这条
  最容易漏的路径；"作业已建但以失败结束"那条另配一个能稳定失败的夹具（实施时确认）。
  断言：`GET /jobs/chains` 显示 `done, failed, pending` 与停因 → 不带补丁续跑仍失败 →
  带补丁（`format` 改成 `pdf`）续跑 → 三步全 done，且第 2 步的 `{prev.artifactDir}` 替换成
  第 1 步的产物目录 → 运行中续跑被拒 → 已完成续跑被拒 → 补丁往第 1 步塞占位符被拒 →
  优雅退出 + 同 dataDir 重启后链仍在且可续 → 已成功步骤的产物不被重写。
- agent-eval E82：模型经 `runJobTemplate` 起链 → 某步失败 → 模型读停因、改参数、调
  `resumeJobChain` → 链完成；断言工具回执与链状态（回执语言跟随实例，断言双语）。
- `jobs-panel` 扩 +3：链段出现、步骤态、停因文案。
- 工具目录对账 `tools`（新工具进 `toolDefs` ↔ 桥 ↔ 提示词索引，`tool-catalog-e2e.py`）。
离屏快照：链卡片与续跑 sheet。

**已落地（2026-12-13）**，与设计契约的出入：
- 记录类型叫 `JobChainRun`（契约里写的是 `ChainRun`），新增字段多一个 `launchFailedStep`：
  起不来的那一步没留 jobID，光看台账只能算 pending——停住的链上靠它显示成 **failed**
  （界面红叉；桥、工具同口径），续跑点不变。
- 补丁校验落在 `JobChainCore.parsePatch` / `patchError` / `applying`：键是 1 起的步号；只能改
  续跑点**及之后**步骤已有的参数（改到已成功的步骤、未知参数、非数字键一律拒绝）；套完补丁
  再过一遍模板校验（给第 1 步塞占位符因此被拒）。
- Runner 比契约多做了三件事，都是实测撞出来的：
  ① **启动即失败要接上终态回调**——命令作业可能在自己的 `start` 里就失败（可执行文件解析不到、
  `process.run()` 抛错），终态回调早于链登记 jobID，链会永远停在"运行中、这一步待执行"；
  登记后补查一次终态。
  ② **只有"链最靠后一步"的终态能推进链**，推进时先同步占住下一格——重复的终态回调不会把
  后面某一步再起一遍。
  ③ **自动推进时停链要往发起会话写备注**（停在哪、为什么、怎么续）；`start` / `resume` 的
  调用方当场拿到失败回执，不重复写。首版漏了这条，模型起链后那边早就走远了，没人告诉它链停了。
- 界面：链段在作业面板统计行下面，**限高 210pt、超出在段内滚动**——首版不限高，三条链加一次
  "显示步骤"就把上面的统计挤变形、下面的作业列表挤成一行（截图实踩）。续跑确认贴着内容
  （一行一参，最多六行）。没有独立的"链详情页"：展开就是步骤列表，每步可点进对应作业。
- 桥 `POST /panel` 加了 `name: "jobs"`（只能开）给自动化用；链卡片与确认框带了无障碍标识。
- 界面那三条（链段出现 / 步骤态 / 停因文案）没有扩进 `jobs-panel`，放在 `job-chain` 的界面段里
  （无障碍树驱动；锁屏或没有辅助功能权限时自动跳过）。

**验收数字**：harness +25（6918 / 0）；`job-chain` E2E 55/55（界面段 9 条实跑，未跳过）；
agent-eval E82 53/53；`tools` 三项全过。链卡片（运行 / 已中断含展开步骤 / 已完成）与续跑确认
各截图目检过。

**没有覆盖到的**：
- 「取消任务链」按钮本身没有自动检查（取消走的是桥 `/jobs/chains/cancel`）；非命令步骤
  （办公批量 / 图片批量）的取消只做到"链不再推进"，那一步的作业会自己跑完——这些作业原本
  就没有取消口，不是本次引入。
- 链段内滚动（内容超过 210pt）只目检，没有自动断言。
- imageBatch 这一步类型没有进 E2E（续跑逻辑与 command / officeBatch 同一段代码，只有启动器不同）。
- 批量转换的扫描器不收 `.md`（`OfficeBatchStore.sourceExtensions`），而 `DocumentConvert` 自己
  支持 Markdown——E2E 夹具因此改用 `.html`。这是既有缺口，记进待办池。
- 顺手发现、另行修复：作业面板开着时应用退不出去（AppKit 在问 delegate 之前就以"modal sheet"
  中止终止流程）。

**风险与回退**：
- 重跑失败步骤的副作用：那一步可能已经写了一半——sheet 写明、不自动回滚（与"已成功步
  不回滚"同口径）；补丁只动失败步及之后。
- 误触发：`resumeJobChain` 与 `runJobTemplate` 同级审批；Agent 不能改已成功的步骤。
- 性能：链记录 ≤ 20 条，步骤态由内存与台账派生，面板渲染不新增扫描。
- 回退：链段与 sheet 不显示，工具与桥保留（链本身照旧能跑）。

**依赖与顺序**：批 B（旗舰先行）；②-1 的工具过滤在它之后，一次收录。

---

### ④-2 触发器补件：订阅关键词 + 任务时区（P2）

**用户场景**：订阅了高频源，只想要含"rust""webkit"的新文章触发任务——现在每篇都触发，
被节流吞掉或者刷屏。跨时区协作时想让任务按"北京时间每天 9 点"跑——现在只认本机时区。

**现状依据（PARTIAL）**：
- EXISTS 订阅触发（v0.9.20 ④-1）：`TaskTriggerCenter.feedDidUpdate` 对该源的每个启用
  任务各投递一次，上下文带全部新文章（`TaskTriggerCenter.swift:119-130`）；节流见 `:104-111`。
- MISSING 关键词：`TaskTrigger` 只有 kind / value / debounceSeconds / minIntervalSeconds
  （`AgentScheduler.swift:72-86`）。
- MISSING 时区：`recurrence` 为 `.daily(hour:minute:)` / `.weekly(weekday:hour:minute:)`
  （`AgentScheduler.swift:22-24,350-352`），文件内 `timeZone|TimeZone` 0 命中。

**设计契约**：`TaskTrigger.keywords: [String]?` 与 `keywordMode?`（any / all；Optional +
`decodeIfPresent`）；纯逻辑 `EventTriggerCore.filterFeedItems`（标题 / 摘要，大小写不敏感，
空关键词 = 不过滤）；先过滤再组上下文，全被滤掉则不投递、不计节流；任务卡显示"已滤掉 N 篇"。
任务级 `timeZone: String?`（IANA 标识；非法标识回退本机并在卡片标出）；`AgentScheduler`
在该时区取"下一个 HH:MM"；`upcomingRuns` 每项带时区后缀。工具 `scheduleTask` 增参
`keywords` / `timeZone`；触发器编辑行（`AgentTasksView.swift:655` 一带）加两个输入；三语。

**验收**：harness ~8（any / all / 空 / 大小写 / 节流不计；时区换算含夏令时边界、非法标识
回退）；`task-triggers` 扩 +4（E81 夹具加一篇不含关键词的新文章 → 不投递；含 → 投递；
时区任务的下一次运行时刻）。

**风险与回退**：关键词太窄会漏触发——任务卡如实显示滤掉篇数。回退 = 不填即旧行为。

**已落地（2026-12-14）**，与设计契约的出入：
- 触发器：`TaskTrigger.keywords: [String]?` + `keywordMode`（"any"/"all"，Optional，旧文件缺键
  = nil）；纯逻辑 `EventTriggerCore.filterFeedItems`（标题 + 摘要、大小写不敏感、空关键词全留；
  any / all）。`TaskTriggerCenter.feedDidUpdate` 先按任务过滤再组上下文：全被滤掉就不投递、
  也不占节流；滤掉篇数记在 `AgentScheduler.feedDropCounts`，任务卡显示「已滤掉 N 篇」。
- 时区：任务级 `timeZone: String?`（IANA）。解析与日历放在**纯逻辑** `TaskCalendar`
  （`resolvedTimeZone` / `calendar(forTimeZone:)`——放 Scheduler 里 harness 编不到）；
  `ScheduleDue.evaluate` 与 `upcomingRuns` 都按任务时区的日历算"每天 HH:MM"。非法标识
  回退本机并在任务行 / 卡片标出（`timeZoneValid=false`）。
- 桥：`/agent/tasks/create` 收 `timeZone` 与 `trigger.keywords/keywordMode`；任务行带
  keywords / timeZone / timeZoneValid / feedDropped；新增 `POST /agent/tasks/timezone`。
- 工具 `scheduleTask` 增 `timeZone` / `keywords` / `keywordMode`（keywords 只对已有 feed
  触发器的任务生效，否则在回执里说明忽略）。
- 界面：创建表单多了订阅关键词（feed 触发器下）、匹配模式与任务时区输入；任务卡显示时区
  与回退标记、滤掉篇数。

**验收数字**：harness +10（7002 / 0）：关键词 any / all / 空 / 大小写与空白 / 全滤掉；
上海 09:00 = 01:00Z；纽约跨 2026-03-08 夏令时的两次 09:00（14:00Z → 13:00Z）；非法标识
回退本机、合法原样、未设置 = 本机。`task-triggers` E2E 24/24（+4）：任务行带关键词、不含
关键词的新文章不触发并记滤掉篇数、含关键词的触发且上下文只带命中的那篇、任务时区合法落盘
与非法回退标出。

**没有自动覆盖的**：关键词触发与节流的组合（"被滤掉不占节流"按代码路径论证，E2E 只验了
滤掉时没触发）；任务卡上新加的两行（时区 / 滤掉篇数）没有离屏快照或 AX 断言。

---

## 五、VideoPro

### ⑤-1 音频降噪（P1；上版 ⑤-2 顺延）

**用户场景**：录讲解 / 口播，空调底噪、风扇声。EQ、压缩、限制都有，就是去不掉底噪。

**现状依据（MISSING）**：处理链 = EQ → 压缩 → 限制（`AudioDSPCore.swift:56-137`）；
`AudioFXSettings.swift` 内 `denoise|noise|gate` 0 命中。

**设计契约**（沿用 v0.9.20 已过目的设计）：`AudioFXSettings.denoise: Denoise? {amount 0–1}`
（Optional）；谱减法（vDSP FFT 2048、50% 重叠；以开头 0.5 秒或最安静段估噪声谱；过减因子 2、
谱底限）；接在 EQ 之前；预设 vocal / podcast 开 0.4；桥 `audiofx {op:set}` 透传；默认关。
可裁的进阶项：噪声门一级 `gate: Gate? {thresholdDB, ratio, attackMs, releaseMs, holdMs}`。

**验收**：harness（噪声谱估计、参数钳制、旧工程无键可解）；`video-audio-fx` 扩 +5
（"正弦 + 白噪"夹具：静音段能量下降 ≥ 6 dB，正弦段衰减 ≤ 1 dB；旁路不改动样本；清空设置
后回原样；旧工程解得开）。

**风险与回退**：音乐 / 非平稳噪声有"水声"伪影 → 默认关；听感交用户判断。回退 = 关。

**已落地（2026-12-14）**，与设计契约的出入：
- 设置：`AudioFXSettings.denoise: Denoise?`（`amount` 0–1，手写 `decodeIfPresent`——旧工程没有
  这个键）；`isActive` / `normalized()`（钳制 0–1）/ vocal、podcast 预设带 0.4，music 不带；
  桥 `audiofx set` 透传。噪声门没做（契约里就是可裁项）。
- DSP：`AudioDSPCore.denoise` = STFT（Hann、2048、50% 重叠）+ 谱减（over = 1 + 2.5×amount，
  默认 0.6 → 2.5；谱底限 0.02 + 0.05×amount），噪声谱取**最安静的 10% 帧**（1–8 帧）的平均
  幅度——不用"开头 0.5 秒"，一上来就说话的录音会把语音当噪声减掉。
- **渲染管线重写**：原来按 `CMSampleBuffer` 分块（实测 640–8192 帧不等）逐块调 DSP，谱减需要
  跨块重叠状态——首版把整段 STFT 塞进每块，块尾被当成"未覆盖"清零（正弦变小、噪声变大，E2E
  当场抓到）；改成 `StreamingDenoise`（绝对位置记帧、跨块保留输入尾巴与已叠权重），渲染器再
  把输出重排成固定 4096 帧、自己算时间戳（`CMAudioSampleBufferCreateReadyWithPacketDescriptions`）。
  调试中还踩了两个下标越界的真 bug（多声道之间推进了共享的帧起点；输出比"已定稿"多一个 hop
  导致下一帧累加落到负下标），都补了针对性断言。
- 噪声谱估计在渲染前**预读区间开头最多 10 秒**（3.8 MB 上限），不整段解码。

**验收数字**：harness +5（6974 / 0）：旧设置缺键解得开、强度钳制、预设带降噪、噪声段降 ≥ 6 dB
且正弦段衰减 ≤ 1 dB、旁路不改样本；**流式**另有 3 条——4096 帧分块等长、ULA 真实尺寸
（640–8192 不规则）等长且电平正确、整段与流式一致（≤ 0.5 dB）。E2E `video-audio-fx` 23/23
（+5）：正弦 + 白噪夹具上噪声段 −43 → −?（实测下降 9 dB 以上）、正弦段变化 < 1 dB、旁路与
清空都回到对照。Debug 零警告。

**没有自动覆盖的**：真实人声录音的听感（"水声"伪影只能人耳判断——默认关、由用户开）；
噪声门；超过 10 秒才有稳定底噪的素材（噪声谱只预读前 10 秒）。

---

## 六、ImagePro

### ⑥-1 帧动画导出（P1；上版 ⑥-2 顺延）

**用户场景**：做了逐帧涂鸦 / 表情包 / 步骤演示（每层一帧），要导出 GIF 发出去；现在只能
一层层导静帧再找别的工具拼。

**现状依据（MISSING）**：导出只有 png / jpg / tiff / heic / webp 静帧
（`ImageTransforms.swift:289-293` 的 UTI 表）；`frameAnimation|exportGIF` 0 命中。
EXISTS 可复用：全应用唯一的 GIF 编码器 `GIFEncoder`（`Screenshot/GIFEncoder.swift:18-60`：
PNG 帧序列 + 逐帧延时 → ImageIO，有 ffmpeg 先调色；已进 harness）。

**设计契约**（沿用 v0.9.20）：纯逻辑 `FrameAnimationCore`（帧顺序 = 图层自下而上或自上
而下、每帧时长、循环次数；隐藏图层不算帧）；导出 GIF（走 `GIFEncoder`）/ APNG / WebP 动图
（ImageIO 多帧 + 属性字典——实施时先实测 ImageIO 对两种动图编码的支持，不成立就只交 GIF）；
命令 `export {format:"gif|apng|webp", frameDuration, loop}`；导出对话框提示 GIF 为 256 色。

**验收**：harness ~5；E2E `image-animation` ~5（新定向区）：3 层 → 读回 3 帧、单帧时长与
循环正确、隐藏图层不算帧、空文档报错不改状态。离屏快照：导出对话框。

**风险与回退**：帧数 × 全尺寸位图的内存 → 沿用大图护栏（超限拒绝，不宣称自动分块）；
GIF 调色质量取决于有没有 ffmpeg（编码器已处理回落）。回退 = 格式选项不显示，命令保留。

**已落地（2026-12-14）**，与设计契约的出入：
- 纯逻辑 `FrameAnimationCore`：帧 = 可见图层（组不可见的成员不算）；顺序 bottomUp（图层列表
  顺序）/ topDown；每帧时长 0.02–10 秒、循环 0–1000（0 = 无限）、最多 120 帧；GIF 的厘秒
  延时四舍五入并抬到 2（浏览器把 < 2 当 10）。
- 渲染：`ImageEditorDocument.frameComposite(layerID:)` 只把指定图层画到画布上（不叠加其它
  层、不含实时预览、组不可见返回 nil、不进撤销历史）。导出服务 `FrameAnimationExport`：
  GIF 复用 `GIFEncoder`（有 ffmpeg 先调色，同既有口径）；APNG 用 ImageIO 多帧 PNG + APNG
  延时/循环字典；两者都先写 `.partial` 成功才改名。
- **动图 WebP 不提供**：实测本机 `CGImageDestinationCopyTypeIdentifiers` 里根本没有
  org.webmproject.webp（静帧 WebP 走的是 UTType.webP 那条既有路径），契约里"不成立就只交
  GIF"之外还多了 APNG（ImageIO 支持，实测两帧可读回）。
- 命令 `exportanimation {format, order, frameDuration, loop, path}`；`layer op:"visible"`
  现在可以点名 `id`（此前只认当前层——桥上的检查要逐个隐藏，E2E 抓到）。
- 界面：导出菜单「导出逐帧动画…」→ 弹层（格式 / 帧顺序 / 每帧时长 / 无限循环或次数 /
  「N 个可见图层 → N 帧」/ GIF 256 色提示）→ 保存面板；离屏快照名 `imageanimation`。

**验收数字**：harness +7（计划/边界/厘秒取整）；E2E `image-animation` 9/9：GIF 三帧、每帧
0.12 秒、无限循环、尺寸不变（从产物字节读回——`tools/animprobe.swift`）；隐藏一层后 APNG
两帧、循环 2 次；全部隐藏被拒且不落文件；动图 WebP 与越界时长被拒；导出弹层离屏快照目检。

**没有自动覆盖的**：帧的**画面内容**顺序（E2E 只断言帧数与时间；顺序由 harness 的计划断言
覆盖）；真机超大画布的内存（沿用大图护栏，未压测）；GIF 调色质量取决于本机有没有 ffmpeg
（既有编码器的口径）。

---

## 七、办公能力

### ⑦-1 上版三处界面入口收尾（P0 小改 ×3）

**用户场景与现状**（三处的核心与桥都在 v0.9.20 落地并通过 E2E，差的只是入口）：
- a. **幻灯片右键菜单**：幻灯片卡片（`PresentationViewerView.swift:147`）上只有图片缩略图
  的「Replace Image…」菜单（`:185-189`）；复制 / 重排 / 删除 / 隐藏只能走桥。
- b. **PDF 安全工具入口**：`PDFViewerView.swift` 内 `redact|watermark|encrypt` 0 命中；
  逻辑在 `PDFSecurity.swift:75,105,135`（`redactRegions` / `watermark` / `encrypt`）。
- c. **Markdown 查找与字数**：工具栏只有模式 / 保存 / 导出（`MarkdownDocumentView.swift:190-210`），
  编辑区是裸 `TextEditor`（`:231-238`）；`MarkdownEditCore` 与桥已在。

**设计契约**：
- a. 卡片 `.contextMenu`：复制 / 删除 / 隐藏（显示）/ 上移 / 下移 → 调既有结构操作；保存
  口径与「Edit Text…」一致（原地 + `.pptx.bak`，`:66-68`）；隐藏页半透明；对话框写明
  "自定义放映与跳页链接不会自动更新"。
- b. 批注工具栏加「涂黑」（拖框 → 区域列表 →「导出涂黑副本…」，写明被涂页整页栅格化、
  150 / 300 dpi）；页操作菜单加「水印…」「设置打开密码…」（密码只经输入框，不进日志 /
  会话 / 动作账本）。
- c. ⌘F 浮条（复用 FindBar 样式）：查找（大小写 / 全词）、上一个 / 下一个、替换 / 全部替换；
  状态栏「字数 · 字符 · 行」；全部替换是一个撤销组；替换前留 `.bak`（与保存同口径）。
- 三语 + AX 标签。

**验收**：逻辑层已绿的不重跑（`pptx-slides` / `pdf-security` / `markdown` 只在改动碰到
核心时跑）。界面层新定向区 `ui-tails`（`tests/ui-tails-e2e.py`，~8 项，全自动）：AX 树里
三个入口存在（`tools/axdump.swift`）→ 经 AX 走通最短路径（`tools/axpress.swift`；右键
菜单用 AX 的显示菜单动作，工具不支持就扩一个开关）→ 结果落到数据层断言（涂黑副本里搜索
零命中；幻灯片数变化；Markdown 替换后保存的内容）。离屏快照各 1 张。

**风险与回退**：风险在交互细节，逻辑已验证。回退 = 入口不显示。

**依赖与顺序**：批 A（三处各自独立提交）。

**已落地（2026-12-13）**，与设计契约的出入：
- a. 入口除了卡片右键菜单，每页卡片头部还有一个 ⋯ 菜单——闭合的 SwiftUI 菜单在无障碍树里
  没有菜单项，用 `accessibilityChildren` 把同一组按钮挂成子元素，不打开菜单即可驱动；右键
  菜单（`.contextMenu`）留给真人。隐藏标记 = 标题旁 `eye.slash` + 「隐藏的幻灯片」，卡片
  不透明度 0.55。原地保存走"临时文件（名字以 `.pptx` 结尾——结构 IO 写完会回读校验）→ 源文件
  复制为 `.pptx.bak` → `replaceItemAt`"。
- b. 三个入口放在**头部导出菜单**（文档级操作），没有做独立的"涂黑"工具：矩形批注就是涂黑
  区域，用户用现成的矩形工具画。只有**带矩形批注的页**被重绘成图片，其余页原样保留（修掉了
  上版"整份重绘"）；一个矩形都没画时直接提示，不写文件。另存面板经 `ExportSavePanel` 接缝
  （DEBUG 桥 `/diag/save-panel` 预设目标路径）。
- c. 源码编辑器是 `MarkdownSourceEditor`（NSScrollView + NSTextView，TextKit 1 临时属性做查找
  高亮）；查找栏输入框同网页查找条的圆角边框；一次替换 / 全部替换各是一步撤销。替换前**不留**
  `.bak`（契约里写了，实际没做）：替换走的是编辑器正文，落盘仍只发生在保存那一步，保存本身
  留 `.bak`——契约的那句是多写的。
- 顺手修掉四处既有缺陷：PDF 状态提示不刷新（`@State` 持有模型不被观察）、桥 `/markdown/*` 的
  `content` 被裁首尾空白、幻灯片 / PDF 查看器十条文案不在目录里（中文界面下露英文）、
  **PPTX 隐藏标记写错了位置**（上版已发布的缺陷，见下）。
- **PPTX 隐藏标记**：v0.9.20 把「隐藏」写成 `presentation.xml` 里的 `<p:sldId … show="0"/>`。
  规范（ISO/IEC 29500，对照 Microsoft Open XML 文档）里 `sldIdLst` 的条目只有 `id` 与 `r:id`，
  隐藏页的开关是**幻灯片部件根元素**的 `show` 属性（`CT_Slide`，缺省为显示）。后果：在这里
  隐藏过的页，别的软件照常放映；别的软件隐藏的页，这里读不出来。现在读写都走部件根元素
  （`PPTXSlideStructureCore.isHidden` / `settingHidden(inSlideXML:)`，只认根元素——`showMasterSp`
  与内层元素上的同名属性不算）；v0.9.20 写过的文件仍读得出隐藏页，经任意一次结构操作把旧标记
  迁到部件上（按 r:id 记，重排 / 复制后仍跟得住那一页）。IO 层写盘前先回读改完的部件、确认确实
  是目标状态——报出去的结果以文件为准。桥 `POST /documents/presentation` 的响应新增 `hidden`
  （隐藏页的页号，1 起），与查看器看到的一致。

验证：**`ui-tails` 74/74**（经无障碍树驱动，不占前台；`run-targeted.sh --no-activate`）；
harness 6871/0（含 `replacing(at:)` 三条、隐藏标记十五条）；改动碰到的核心只跑了各自定向区——
`pdf-security` 15/15、`pptx-slides` 23/23（其中 11 条不经应用、直接看 zip：标记在部件根元素上、
`p:sldId` 不带 `show`、其余页的部件字节不变、认出 PowerPoint 隐藏的页并跟着重排走、旧标记经
重排 / 取消隐藏 / 复制迁到部件上）、`markdown` 18/18；Debug 构建零警告。三处整窗截图目检过（后台
实例 `screencapture -l`）。**未覆盖**：⌘F / ⌘G / ⇧⌘G / Esc 快捷键（后台实例收不到按键事件）、真实
菜单的打开、安全输入框里键入（走桥预设草稿）、在 PowerPoint / Keynote 里实际打开隐藏过的文件
（本机没有，位置按规范文档核对）；Release 构建留到发版闸门。

**做这项时查出来的两件事**（都不在本项范围，已各自处置）：
1. 后台实例会被 AppKit 偶发地自己带到前台 → 新增 ⑧-4。
2. PPTX 查看器头部一排按钮在 900pt 默认窗口宽度下截断（上版起就有）→ 候补池。

---

### ⑦-2 DOCX 词句级格式（P1）

**用户场景**：改合同时要把某一句话加粗 / 加下划线。现在只能整段改文字（整段套第一个
run 的格式），加粗一个词得回 Word。

**现状依据（MISSING）**：段落级编辑只替换文字、保留第一个 run 的格式，头注释明写
"不承诺 run 级样式编辑"（`DocxParagraphCore.swift:3-5`）；含制表符 / 脚注 / 超链接 /
图片的段落只读（`:41-48`）；`boldRun|toggleBold|runFormat` 全仓 0 命中。

**设计契约**：
- 纯逻辑 `DocxRunFormatCore`（Foundation-only）：在指定段落里按**出现序号**定位一段文字
  （`occurrence`，默认 1；0 命中 / 越界 / 只读段落 → nil），把覆盖它的 run 拆成
  前 / 选中 / 后三段，给选中段写 `<w:rPr>`（粗体 / 斜体 / 下划线的开或关；保留原 rPr 的
  其余属性）；跨多个 run 的选区逐 run 拆分；`xml:space="preserve"`。
- IO 复用既有解包 / 重打包（`unzip -t` 校验）；输出口径与段落编辑一致（实施时对齐
  `docx-edit` 的既有做法：新文件，或原地 + `.bak`）。
- 工具 `editDocument {path, op:"format", paragraph, text, occurrence?, format, on}`；
  桥 `POST /documents/docx/format`；`docs/OFFICE-SUPPORT.md` 同步。

**验收**：harness ~10（单 run 内拆分、跨 run 选区、多个候选按序号、0 命中、只读段落拒绝、
重复设置幂等、rPr 其余属性保留）；`docx-edit` 扩 +6（加粗一个词 → 读回该 run 带 `<w:b/>`、
相邻 run 不变；关粗体；跨 run 选区；只读段落拒绝且不改文件；源文件不变；`unzip -t`）。

**风险与回退**：段落序号口径必须与段落编辑同一套（1 起、含表格单元格内段落）；域代码 /
修订里的文字不允许改。回退 = 工具报"暂不支持"，桥保留。

**已落地（2026-12-14）**，与设计契约的出入：
- 纯逻辑 `DocxRunFormatCore.applying(xml:paragraphIndex:text:occurrence:format:on:)`：定位第
  occurrence 次出现的文字 → 覆盖到的 run 拆成前 / 中 / 后三段（每段带原 rPr 与起始标签），
  中段加/去 `<w:b/>`+`<w:bCs/>` / `<w:i/>`+`<w:iCs/>` / `<w:u w:val="single|none"/>`；
  其余 rPr 属性逐字保留、`xml:space="preserve"`。只读边界与段落编辑同一口径（制表符 /
  脚注 / 超链接 / 图片 / 域 / 修订 / 内容控件 / 文本框）；重复设置返回原 XML + 0 改写
  （幂等）。**下划线"关"写显式 `none`**——删标签等于继承样式，可能仍是下划线。
- IO：`DocxTextPatcher.formatRuns` 解包 → 改 part → 重打包 + `unzip -t`；调用方 `.bak`
  （工具与桥都先复制 `.docx.bak`）。
- 工具 `editDocument {op:"format", paragraph, text, format, on?, occurrence?, part?}`；
  桥 `POST /documents/docx/format`（同一套实现）；`ep()` 与 BRIDGE 文档已加。

**验收数字**：harness +10（6992 / 0）：单 run 拆分、rPr 其余属性保留、幂等、关粗体、跨
run 选区、下划线显式 none、occurrence 只命中第 2 次、找不到/越界返回 nil、只读段落拒绝、
斜体拆分。`docx-edit` E2E 30/30（+7）：加粗一个词（`<w:b/>` 数 +1、相邻文字不带）、
重复设置幂等、关粗体回到原数、跨 run 选区（`changedRuns 2`、`<w:u w:val="single"/>`）、
只读段落被拒且文件哈希不变、`.bak` 存在且 `unzip -t` 通过。

**没有自动覆盖的**：Word / Pages 里打开产物目检版式（结构性断言过，但没在 Word 里看过）；
`part` 头尾（header/footer）的格式编辑（实现支持、E2E 只测正文）；域代码 / 修订里的文字
按只读拒绝（契约要求，未做"准改"）。

---

## 可选轨道

### ⑩ DPP（本版 1 个 P2 小项）

**盘点（2026-12-13）**：协议标识未变；状态文档里没勾的只剩 forms 字段语义标注。
**forms 字段类型提示**：现在只对声明了 `number` / `boolean` 的参数做校验
（`BrowserToolProvider+DOMTools.swift:1388-1403`），`email / tel / url / date` 的字段语义
没有透传。设计：`data-dpp-field` 提取结果带 `type`；填写时按类型校验，命中即失败让模型
自查；`dpp-forms` 扩 +4；**不改协议、不升版本号**。

**已落地（2026-12-14）**，与设计契约的出入：
- 字段类型其实**已经透传**：`DesireProtocol.FieldSpec.type` 与页面侧 `data-dpp-field-type`
  都在（`desire-protocol.js` 输出 `{selector, type}`），`getFormFields` 也回报输入框 type；
  缺的是**填写时的校验**。
- `FormFillPlan.Field.type: String?`（Optional）+ `validationErrors(fields:)`：email / tel /
  url / date / number / boolean；未知类型透传不校验。date 先卡 `yyyy-MM-dd` 形状再解析——
  DateFormatter 对分隔符很宽容（`2026/01/01` 也认，实测）。`fillForm` 在落任何一步之前
  校验，命中即 `Error: ` 前缀报出每个字段的期望与实值（多个错误一起报），页面不被碰。
- 工具的 `fields` 说明补了 `type`。协议与版本号未动。

**验收数字**：harness +7（7009 / 0）：不声明不校验、邮箱、电话、链接、日期、未知类型；
`dpp-forms` E2E 13/13（+4）：类型不符被拒且页面值不变、多个错误一起报、合法填入、未声明
类型照填。

**没有自动覆盖的**：`previewFormFill` / 采购意图读取那条路（不走 fillForm，本次没改）；
DPP 适配器把 `data-dpp-field-type` 自动带进 fill 参数（字段类型在抽取结果里已有，模型可
自己读；没有端到端的"自动按抽取类型校验"检查）。

---

### ⑪ Website（发版日清单）

版本号、下载链接、SHASUMS、What's New 截图、FAQ JSON-LD（`tools/check_faq_sync.py`）、
sitemap、dpp spec / gallery、`llms.txt`（`release.sh` 的版本同步断言已覆盖其中四处）。
线上版本：v0.9.20 规划时记录为 0.9.18，v0.9.19 / v0.9.20 是否已部署发版前核一次（用户执行）。

### ⑫ desire-tools（Rust，本版 P1）

三个纯格式提取器（v0.9.19、v0.9.20 两版顺延）：字幕（SRT / VTT / ASS → 带时间戳文本）、
Jupyter Notebook（`ipynb` → 单元格 Markdown + 代码 + 文本输出）、iCalendar / vCard
（`ics` / `vcf` → 事件与联系人字段）。证据：分发表（`crates/ext/extract/src/lib.rs:80-104`）
没有这些扩展名。不引新依赖。随交：单元测试、`sidecar` 夹具（+9）、Swift 侧 `document`
工具描述的扩展名清单、Agent 附件分类（`AttachmentCore`）认这些扩展名、
`docs/MODULE-RUST-EXT.md`。硬规矩：Rust 推送后扫 `gh run list`；clippy 只在 CI 跑。
裁剪顺序：ipynb → ics / vcf。

**已落地（2026-12-14）**，与设计契约的出入：
- `crates/ext/extract` 新增三个模块：`subtitles.rs`（srt/vtt/ass/ssa）、`notebook.rs`
  （ipynb，nbformat 4 的 `cells` 与 3 的 `worksheets[0].cells`/`input` 都认）、`contacts.rs`
  （ics + vcf）。分发表多一个"附加字段"出口：结果里带 `format`/`cues`、`cells`、
  `events`、`cards`，主流程仍是 `(kind, text)` 一条。
- 字幕：一条一行 `[起 → 止] 文本`；时间统一 `HH:MM:SS.mmm`；同一条被拆成多块（卡拉 OK /
  滚动字幕）合并成一行并延长到后一块的结束；ASS 按 `[Events]` 的 `Format:` 列序取值
  （`Text` 是最后一列、可以带逗号，按列数限分），`{\i1}` 与 `\N` 处理掉；VTT 的
  `NOTE`/`STYLE`/`REGION` 块跳过、cue 设置忽略、`<v 张三>` 留成 `张三: `；GBK 系编码走
  `decode_text`（与 CSV 同一条路）。上限：2000 条 × 每条 300 字符。
- ipynb：markdown/raw 原样、代码套 ```` ```python ```` 围栏、输出取 stream /
  execute_result / display_data 的 `text/plain` / error 的 `ename: evalue`，图片跳过；
  上限：200 个单元格 × 4000 字符、每格最多 3 个输出块。
- ics：`DTSTART/DTEND/DURATION` 按值格式出时间——带 `Z` 记 UTC、带 `TZID` 把时区名
  如实附在后面（**不做时区换算**）、`VALUE=DATE` 出全天日期；SUMMARY/LOCATION/ORGANIZER/
  ATTENDEE/RRULE/STATUS/CATEGORIES/DESCRIPTION 按字段列；折行按 RFC 接上（不留空格）。
- vcf：FN（缺则 N 拼起来）/ORG/TITLE/NICKNAME/BDAY/TEL/EMAIL/ADR/URL/NOTE；TYPE 参数
  括起来（cell / work / home）；vCard 2.1 的 quoted-printable 与 CHARSET 按
  `encoding_rs` 解码、分组前缀（`item1.EMAIL`）与 `\;` `\,` 转义处理。上限：500 条。
- Swift 侧：`readDocument` 把七种新扩展名路由到随包 `document`（textutil 不认它们），
  工具描述列出格式；`AttachmentCore.kind(forExtension:)` 认这些扩展名（按 `.text`
  原文带进制——附件层不解析，模型自己读）。
- 没做的：`document` 没有暴露成独立的 Agent 工具（一直只有 `readDocument` 入口）；
  真机大文件（几十 MB 的 vcf / 上千条事件）没压测过，上限是常量。

**验收数字**：crate 单测 34/34（+11：字幕 5、ipynb 3、日历/联系人 3）；`scripts/check-rust.sh`
绿（fmt / clippy `-D warnings` / 全工作区测试）；`sidecar` E2E 55/55（+9，新提取器 + 未知
扩展名的格式清单）；harness +3（AttachmentCore 新类别）；Debug 构建零代码警告。

---

## 贯穿：可靠性与可发现性

### ⑧-1 子进程等待超时（P0）

**现状依据**：全仓 31 处 `waitUntilExit()`；工具路径上 4 处没有任何超时——端上 Rust 扩展
的读线程在管道 EOF 后无限等进程退出（`SidecarClient.swift:247`：扩展不出 `result` 行，
回合的 continuation 就永不恢复）、`zipFiles` 的 `ditto`
（`BrowserToolProvider+DOMTools.swift:3938-3952`）、媒体探测 `ffprobe`（`:4210-4220`）、
朗读转码 `afconvert`（`PageAudioExporter.swift:82-98`）。`ProcessTimeout.run` 已有
（`ProcessTimeout.swift:20-57`），但它在等退出期间不排空 stdout / stderr——子进程输出超过
管道缓冲（64KB）会写满阻塞，变成假超时。

**设计契约**：
- `ProcessTimeout.run` 增加后台排空（stdout / stderr 各一个读线程，退出后 join；
  `discardStderr` 选项），既有签名与默认值不变。
- 四处接线：`zipFiles` → `ditto`，超时 120 秒；`ffprobe` → 超时 30 秒（捕获 stdout）；
  `afconvert` → 按输入时长（`max(60, 时长 × 4)` 秒），被杀时删除半成品输出；
  `SidecarClient` → EOF 后有界等待（10 秒，超时 terminate → 2 秒 → SIGKILL）+ 调用级上限
  （默认 10 分钟；`run` 工具按自身 `timeoutMs + 60` 秒传入）。
- 回执统一 `Error: <工具> 超时（N 秒），已终止`；回合照常收尾落盘。
- 主线程上的两处同步等待（`DownloadStore.swift:914`、`NewTabPage.swift:506`）本版读码定性：
  确在主 actor 上阻塞就挪到后台队列（小改），否则记录不动。

**验收**：新定向区 `process-timeout`（`tests/process-timeout-e2e.sh`），两段：
- 纯逻辑段（用 `ProcessTimeout.swift` 编一个小测试程序）：`/bin/sleep 30` + 1 秒超时 →
  约 3 秒内返回超时错误；子进程写 200KB 到 stderr 后退出 0 → 正常返回且 stderr 完整；
  `discardStderr` 生效。
- 接线段（封闭实例，各走一次成功路径）：这四处目前**没有按名覆盖的 E2E**
  （`tests/*.py` 里 grep `zipFiles` / `ffprobe` / `afconvert` 均 0 命中）——`zipFiles` 打包
  一个小目录、媒体探测一个夹具文件、朗读导出一段短音频，断言产物存在且回执无 `Error:`；
  端上扩展调用跑既有 `sidecar` 区不变。

**风险与回退**：超时太短误杀长操作（打包大目录）→ 取宽松上限并写进回执。回退 = 常量调大。

**已落地（2026-12-13）**：`ProcessTimeout.run` 等退出期间后台排空 stdout / stderr（新增
`discardStderr`；`Failure.timedOut` 区分"被我们终止"），新增 `wait(for:timeout:grace:)` 给
自带读线程的调用方。接线 **六处**（比规划多两处同类的）：`zipFiles`（ditto，120 秒，
后台执行，超时清半成品）、`analyzeMedia`（ffprobe，30 秒，后台执行）、朗读导出
（afconvert，`max(60, 输入秒数 × 4)`）、端上扩展宿主流式读线程（EOF 后最多等 10 秒，
兜底 terminate 升级到 SIGKILL；**调用级上限其实已由 `timeout` + 兜底提供**，没有新加）、
新标签页「压缩为 zip」（确在主线程上同步等——改后台执行、300 秒）、下载回执探测
（ffprobe，`nonisolated` 不在主线程但同样无超时——15 秒）。实施中查清一处：超时路径
不能等读线程——被终止的 shell 留下的孤儿子进程握着管道写端，会白等满 2 秒上限。
验证：新定向区 **`process-timeout` 18/18**（把 `ProcessTimeout.swift` 编成测试程序实测：
吞 SIGTERM 的进程 3.2 秒内升级到 SIGKILL、200KB stderr / stdout 不假超时、`discardStderr`、
`wait(for:)` 2.1 秒、非零退出与启动失败；桥 `/diag/tool-chain` 走通 zipFiles / 朗读导出 /
媒体探测）；既有 **`sidecar`、`tools`** 两区通过；harness 6853/0；Debug 构建零代码警告。

### ⑧-2 性能探针回自动路径（P1）

**现状依据**：`tests/perf-probe.py` 启动必带 `--activate`，注释写"浏览器端点只在激活实例
可用；firstWindowMs 的口径也以前台启动为准"（`:66-72`）——因此一直被列为手动项。
**2026-12-13 实测**：去掉 `--activate`、纯后台启动，Release 产物 7/7（§0.8）。注释里的前提
已不成立（后台实例早就能导航 / 新标签 / 读状态）。

**设计契约**：默认后台启动；`--foreground` 才带 `--activate`（留给要前台口径数字的场合）；
改头注释；后台跑出的三项计时仍按 Release 阈值判（今天实测远低于阈值）。
`scripts/release-gates.sh` 的 `do_perf` 去掉"要人守着"的说明；perf 仍是 `--only perf` 的
按需闸门。`docs/VERSION-PLANNING.md` §4.2 性能一行改为"后台封闭实例、全自动、按需"。

**验收**：`python3 tests/perf-probe.py` 后台连跑两次 7/7；`--foreground` 路径由用户方便时
手动跑一次（不算发版前提）。

**风险与回退**：后台口径的计时波动大（机器忙时）→ 阈值已留余量；锁屏下未验证 →
跑不了时如实记 `not_run` + 原因。回退 = 加回 `--activate`。

**已落地（2026-12-13）**：`tests/perf-probe.py` 默认后台启动（`--foreground` 才带
`--activate`），回执标明"后台 / 前台"；头注释、`release-gates.sh` 的 `perf` 说明、
`docs/VERSION-PLANNING.md` §4.2、AGENTS.md 的"手动项"一句、`launch-hermetic.sh` 里
"后台首窗会记成 ~20s"的旧注释一并改正。验证：**默认模式连跑两次 7/7**（首窗 300ms /
250ms、启动审计 300ms / 250ms、恢复 49ms / 47ms，阈值 1500 / 700 / 250）。

### ⑧-3 提醒 / 日历的文件替身（P1）

**现状依据（PARTIAL）**：封闭实例里 `EventKitBridge.request` 未授权直接返回 `.suppressed`
（`EventKitBridge.swift:56-60`，2026-12-13 加，为了不弹系统授权窗）——MUSCLE4 的 5 项
（提醒创建 / 完成 / 读回、日程写入 + 读回、日程删除走危险审批；
`tests/execution-e2e.py:1289-1297`）因此整块跳过（`:1252-1261`），只有"当前构建身份恰好
已授权"时才有覆盖。

**设计契约**：
- `FileEventStore`（封闭实例专用；`<dataDir>/eventkit.json`，Codable）：提醒（标题 / 备注 /
  到期 / 完成 / 列表）与事件（标题 / 起止 / 地点 / 备注 / 日历）。
- `EventKitBridge` 的八个入口在 `StorageRoot.isOverridden` 时走替身：`addReminder` /
  `listReminders` / `completeReminder` / `updateReminder` / `addEvent` / `updateEvent` /
  `deleteEvent` / `listEvents`；`request` 返回 `.granted`。唯一命中、多条列候选、错误文案
  与真机走同一套代码路径（替身只替换 `EKEventStore` 的存取）；Mac Context 的两个快照
  同样走替身。
- `GET /system/integrations` 增 `backing: "eventkit" | "file"`；MUSCLE4 的跳过条件改为
  "既未授权也不是替身"；`tests/targeted.json` 里 `reminders` 的说明同步。
- 数据随 `<dataDir>` 删除；**绝不碰真机的提醒事项 / 日历**。

**验收**：全新封闭实例上 `tests/execution-e2e.py --muscle 3,4` 的 MUSCLE4 5/5（不再跳过）；
harness ~5（替身的增删查、唯一命中、多条拒绝）；跑前跑后核对
`defaults read me.siwi.Desire aiActiveProfileID` 与偏好文件指纹不变（红线例行）。

**风险与回退**：替身与真 EventKit 行为漂移（默认日历、时区）→ 替身只覆盖工具层逻辑，
真机路径仍是人工冒烟（用户授权后手点一次，不算发版前提）。回退 = 开关关掉回到 `.suppressed`。

**已落地（2026-12-13）**，与设计契约的出入：
- 纪律与存取分家：新文件 `EventBridgeLogic`（纯逻辑，进 harness）放八个入口与"命中唯一才
  动手"，只认值类型的快照（`ReminderView` / `EventView`）；后端协议 `EventBacking` 的要求
  全是 async。第一版想让纪律函数直接操作 `EKReminder` / `EKEvent`（条目走协议），构建否掉了：
  这个 SDK 里 EventKit 的类型只在主线程上可用，而 harness 的顶层代码不在主 actor 上——
  两边没法同时满足。
- 真机后端 `EventKitBacking`（在主 actor 上，只包 `EKEventStore`）与文件后端 `FileEventBacking`
  （`<dataDir>/eventkit.json`，ISO 8601、排序键、原子写）各一个；`EventKitBridge` 只剩授权、
  选后端和转发，对外签名不变。Mac Context 的两个快照同样走后端（`snapshotEvents` 因此成了
  async）。
- 替身只有两个列表（`Reminders` / `Calendar`），别的名字落到默认——与真机找不到时一样。
- 真机路径的三处细微变化：改条目前先按标识重新取一遍（不沿用先前读出来的对象）；改日程时
  按名称找日历也忽略首尾空白；更新时把标题 / 到期 / 完成 / 备注按快照重写一遍（值不变）。
- 封闭实例下 `access` 直接回 `.granted`；`request` 里 `.suppressed` 那一支到不了了，留着兜底。

验证：全新封闭实例上 `reminders`（`execution-e2e --muscle 3,4`）**MUSCLE4 5/5，不再跳过**
（该段 42 项全过）；harness 6893/0（替身 +22：增删查、改名 / 换列表、唯一命中才完成、多条命中
列候选且一条都不动、窗口内读回 / 窗口外读不到、多条命中不删、编码往返、落盘后重开、坏文件
从空开始、列表按名称找）；Debug 构建零警告。跑前跑后 `aiActiveProfileID` 不变；偏好文件变过
两次，都对得上用户自己的正式版（19:40 重新启动、20:41 调窗口与视频播放统计）。**未覆盖**：
真机 EventKit 路径——adhoc 构建没有提醒 / 日历授权，这一条只做了逐函数读码对照（回执与纪律
一字未改）和编译；仍是用户授权后手点一次的人工冒烟，不算发版前提。

### ⑧-4 后台实例不借用就拿不住前台（P0 · 实施 ⑦-1 时新发现，已落地）

**现场（2026-12-13）**：`ui-tails` 加了"运行期间实例不得成为活动应用"的自证后，一趟里当场抓到
——WindowServer 日志 `[SkyLight.processes:Focus] [SetFrontProcessWithInfo] Making … the front process`，
连接号是实例自己的：**激活请求来自实例进程**，不是用户点击；发生在经无障碍按下「导出涂黑副本…」
（弹出确认框）之后 26 毫秒。同一步骤两次运行一次发生一次不发生；应用代码没有一处调 activate，
`LaunchWindowHealer` 也没触发。结论：AppKit 在处理无障碍动作、随后弹出对话框 / 查找条时会偶发地
自我激活，检查里绕不开——这正是用户反复强调的"不许抢前台"，所以提到 P0 当场做。

**设计契约（已落地）**：
- 应用侧守卫 `FocusLoan.startGuardingForeground`：`--automation` 启动且**没有**
  `--foreground-allowed` 的实例，只要没借用却成了活动应用（`didBecomeActive` 且未持有借用），立刻
  把前台还给桥记着的上一个外部应用（50ms 重试，最多 2 秒）。`/state.focus` 增 `foregroundAllowed` /
  `strayActivations` / `strayUnreturned` / `maxStrayMs`。正常使用零变化（守卫只在 `--automation` 装）。
- 启动器 `tools/launch-hermetic.sh --activate` 才带 `--foreground-allowed`——那种实例是给要前台的
  检查用的。
- 测试侧：`e2e_guard.activate_dev_instance()` 改走借用（进程退出兜底归还）。此前 `release-smoke` /
  `imagepro-e2e` / `capture-e2e` / agent-eval 的若干用例靠它直接 `open -a`，**从不归还**。新增的
  `activate_dev_instance_without_loan()` 只给 `focus-loan-e2e` 做模拟用。
- 断言口径："没有**占住**前台"（连续超过 1 秒才算失败），不是"从没被激活过"。

**验收**：`focus-loan` 25/25（没借却被激活 → 自己让出、最长一次 < 1 秒、前台回到原应用；借用期间
守卫不来打扰；借用-归还不计入意外占用；日志记了时长与归还对象）；`ui-tails` 74/74，自带"没有
占住前台"一条。Debug 构建零警告。

**残余与去向**：真实暴露（WindowServer 日志"设为前台"→"回到用户应用"）实测 51 / 134ms 两次，
`ui-tails` 一趟出现一到三次——这百来毫秒里用户恰好按键才会落进实例刚弹出的对话框 → 候补池
「前台守卫的眼睛放到后台线程」；仍要前台的旧用例 → 候补池同名条目。

### ⑨ 可发现性

- 新工具 `resumeJobChain` 进 `toolDefs` 生成的提示词索引与能力页；`editDocument` 的新 op、
  `export` 的新格式、`scheduleTask` 的新参数，工具描述同步。
- 桥端点描述（`ep(...)`）与 `docs/BRIDGE.md` 同步；`docs/OFFICE-SUPPORT.md`（DOCX 词句格式）、
  `docs/MODULE-RUST-EXT.md`（新提取器）、`docs/AGENT-HISTORY.md` 的「v0.9.21 增补」。
- 新 UI 全部三语（`check-localization-coverage.py`）+ AX 标签；`WhatsNewCatalog` 0.9.21
  （≥3 条三语）。
- 架构决策如有新增（作业链落盘、文件替身），写进 `docs/ARCHITECTURE-DECISIONS.md` 并在
  AGENTS.md 索引里加一行标题。

### 性能预算

工具开关过滤 = 每次请求一次集合差；链落盘走 DiskStore 防抖；降噪是离线渲染（沿用按设置
哈希的缓存）；动图导出受大图护栏约束；性能探针的三项计时不得因 ①-1 的偏好改动回退。

---

## 统一验证矩阵

| 条目 | harness | 定向 E2E | agent-eval | 离屏 / AX |
|---|---|---|---|---|
| ①-1 | +7（决策表，已落地） | `popup-block` 20、`webapp-window` 27、`permissions-e2e` 20/21（前台前置，已落地） | — | 站点面板「已拦截」一行的离屏快照按像素差异断言；真实 NSEvent 点击到不了宿主网页视图（见 AGENT-TESTING） |
| ②-1 | +15（已落地） | `agent-tool-toggle` 19（含界面段 10 条；后加的 3 条待解锁后补跑）、`tools` 三项 | E83 53/53（已落地） | 能力页五种状态的整窗截图已目检；锁屏后没读到的几项见 ②-1 的落地记录 |
| ②-2 | ~3 | — | E79 扩 1 条 | — |
| ③-1 | +19（已落地） | `workflow-edit` 15（已落地） | — | 编辑面板离屏快照已拍；手工编辑的 AX 段没跑（锁屏，见 ③-1 的落地记录） |
| ④-1 | +25（已落地） | `job-chain` 55（含界面段 9 条）、`tools` 三项 | E82 53/53（已落地） | 链卡片与续跑确认截图已目检；「取消任务链」按钮与链段内滚动没有自动断言（见 ④-1 的落地记录） |
| ④-2 | ~8 | `task-triggers` +4 | — | — |
| ⑤-1 | +5（已落地） | `video-audio-fx` 23（+5，已落地） | — | 听感 / 噪声门 / >10 秒的底噪没有自动覆盖（见 ⑤-1 的落地记录） |
| ⑥-1 | +7（已落地） | `image-animation` 9（已落地） | — | 导出弹层离屏快照已目检；帧内容顺序与大画布内存没有自动覆盖（见 ⑥-1 的落地记录） |
| ⑦-1 | +16（隐藏标记的纯函数） | `ui-tails` 74、`pptx-slides` +11（已落地） | — | 三处整窗截图已目检；隐藏标记按规范文档核对，没有在 PowerPoint / Keynote 里实际打开验证 |
| ⑦-2 | ~10 | `docx-edit` +6 | — | — |
| ⑧-1 | 不收（要起子进程） | `process-timeout` | — | — |
| ⑧-2 | — | 后台 `perf-probe` ×2 | — | — |
| ⑧-3 | +22（纪律函数走替身） | `reminders`（MUSCLE4 5/5，已落地） | — | 真机 EventKit 路径没有自动覆盖（见 ⑧-3 的落地记录） |
| ⑧-4 | — | `focus-loan` +8（已落地） | — | — |
| ⑩ | 新增项 | `dpp-forms` +4 | — | — |
| ⑫ | Rust 单元测试 +11（已落地） | `sidecar` 55（+9，已落地） | — | 真机大文件没压测（见 ⑫ 的落地记录） |

**登记**：新定向区进 `tests/targeted.json`（`check-targeted.py` 在 `tests/run.sh` 里校验引用）；
E82 / E83 进 `tests/agent-eval.py` 的 CASES 并过 `check-eval-registry.py`；用户可见行为用
`python3 scripts/changelog.py add <Type>` 写 Unreleased。

## 批次与依赖

见 §0.6。P0 小改与旗舰先行；每批独立构建、每项一个已验证的提交。

## 发版闸门（按 2026-12-13 口径）

- **功能项的验收在落地时完成**：只跑自己的定向检查 + harness，数字记进本稿，发版不重跑。
- **调度前**：`scripts/release-gates.sh 0.9.21`（默认 = Release 增量构建零警告 + Release
  冒烟，全自动约 8 分钟）→ 回执提交；`release.sh` 未见有效回执拒绝调度。
- **按需闸门**（本版改了会话循环的工具表 ②-1、WebView 配置 ①-1、作业链 ④-1，各点名一次）：
  `--only 190`、`--only agentEval`；`--only perf` 仅当 ①-1 的偏好改动进了 WebView 创建路径。
- harness / Rust（fmt + clippy + 测试）/ What's New 由 `release.sh` 自带。
- 只在用户说「发」之后调度；runner 固定 `xcode-27`。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- agent-eval（E82 / E83）/定向 E2E（逐区数字）：
- 190 / 冒烟 / perf（回执逐项；`not_run` 的写原因）：
- clean build：
- spike 结论（①-1 三条判据）：
- 未跑项与原因：
- 裁剪项与原因：

---

## 附：已核实的候补池（本版不做，下一版从这里取）

> 2026-12-13 用类型名 / API 名 / 字符串三种写法 grep 复核；取用时仍要重新核对行号。

| 候选 | 状态 | 证据 | 量级 |
|---|---|---|---|
| 消息引用（引用某条消息再问） | MISSING | `quotedMessage\|quoteMessage` 0 命中 | S–M |
| 回复多候选 / 变体 | PARTIAL | 只有单次重新生成；`variantOf\|candidatesCount` 0 命中 | L |
| 应用内评估运行器 | MISSING | 只有导出夹具；`runEvalCase\|evalRunner` 0 命中 | M |
| 工具三态权限（总是允许 / 询问 / 禁用） | — | ②-1 之后在它上面长 | S–M |
| 跨导航撤销 | MISSING | 日志只在页面世界内存里：`UserScripts/page-edit-journal.js:3-4`（导航 / 重载即丢） | L |
| 剪贴板触发 | 只差接线 | 轮询已有（`ClipboardHistoryStore.swift:45-66`）；隐私边界未定 | S + 设计 |
| 作业链的定时触发 | MISSING | 定时只挂单命令模板与工作流（`AgentScheduler.swift:22-24`） | S–M |
| DoH 直连 | PARTIAL | `Features/Settings/LocalProxySettings.swift:95`（只有经本地代理的流量走 DoH） | M |
| 指纹防护 | MISSING | `fingerprintProtect\|canvasNoise\|webglVendor` 0 命中；会破坏绘图 / 游戏页 | L（高风险） |
| 扩展商店 / 真 Service Worker | PARTIAL | 本地导入 + 签名目录已有；后台是常驻 webview（`PluginBackgroundRuntime.swift:17-21`，子代理取证） | XL / L |
| 签名与公证 | 外部依赖 | `scripts/sign-app.sh` 仍自签（子代理取证）；要开发者账号 | — |
| 视频防抖 / 嵌套序列 | MISSING | `stabiliz\|deshake` 0 命中 | L / XL |
| 内容识别填充 | MISSING | `contentAware\|inpaint` 0 命中 | XL |
| 非破坏裁剪 | MISSING（现状破坏性） | `ImageEditorDocument.swift:1942`（`crop(to:)` 直接重写各层位图） | M–L |
| 自动对齐扩展（旋转 / 缩放 / 特征点） | PARTIAL | `LayerStackCore.swift:50-95` 只做平移 | M–L |
| PDF 压缩 / 对比 / 内容流级涂黑 | MISSING | `compressPDF\|PDFCompare` 0 命中 | S–M / L / L–XL |
| PPTX 导出带图片（PDF / HTML） | MISSING | `renderSlide\|pptxToPDF` 0 命中 | M–L |
| XLSX 条件格式 / 公式计算引擎 | MISSING | `conditionalFormatting\|dataBar\|colorScale` 0 命中 | M–L / XL |
| 白板画布 | MISSING | 块是有序列表、无坐标（`WhiteboardSpec.swift:6-8`） | XL |
| 真前台路径的视觉点击链（MUSCLE12） | 手动项 | 依赖前台与像素对比 | — |
| PPTX 查看器头部一排按钮在默认窗口宽度下截断 | 既有 | 900pt 宽（新实例默认）时「复制 Markd…」「导出 Markd…」同形；按钮自 v0.9.19 起逐个累加（2026-12-13 目检截图） | S |
| 本地化闸门盲区：键本身不在目录时不报 | PARTIAL | F5 只补了插值键；2026-12-13 扫描全应用不含插值的缺失键 244 个 / 46 个文件（What's New 目录 42、视频多轨 29、表单填充 24——多自带三语或属内部文案） | S（闸门）+ M（补文案） |
| 发布包 zip 里带一条 AppleDouble 旁路 | 已知 | `BGEZh.mlmodelc/._metadata.json`：命令行 `unzip` 解出成真文件，`codesign --verify` 报封印损坏；`ditto -x -k` 与访达不受影响（v0.9.20 发布包复核） | S |
| 前台守卫的"眼睛"放到后台线程上 | 残余 | ⑧-4 的守卫等主线程的 `didBecomeActive` 通知，实例被设为前台后 50–135ms 才还回去（`FocusLoan.returnStrayForeground`，WindowServer 日志实测）；要先确认 `NSRunningApplication` 跨线程读取的口径 | S–M |
| 仍依赖前台的旧用例 | PARTIAL | `release-smoke.py:205`（阅读模式检查，`/command` 要 key 窗口）、`imagepro-e2e.py:85`、`capture-e2e.py:182`、agent-eval 的 E23 / E28 / E56–59：⑧-4 后改走借用并会归还，但运行期间仍占前台 | M |
| **网络监控的 `response.clone()` 切断手势往 fetch 回调的传递** | 已有缺陷（2026-12-14 ①-1 实测） | `UserScripts/network-monitor.js:169`：`response.clone().text()` 让响应体分流，之后页面再读响应体（`text()` / `json()`）拿到的 promise 在手势之外 resolve——`window.open` / `navigator.share` / `requestFullscreen` / 需要手势的 `video.play()` 等"读完响应体再调用"都受影响（独立小程序里装上同款包装即可复现：不读响应体照常、读了就被拦）。修复方向：不用 clone，改为包 `Response.prototype.text/json/arrayBuffer` 采集页面实际读到的内容 + 对没人读的响应延后一拍再 clone；或者体采集只在 DevTools 网络面板打开时开 | M |
