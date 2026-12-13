# v0.9.20 规划稿（2026-12-12）—— 看得全 · 先商量 · 涂得净

> **状态**：**已发版（2026-12-13，tag `v0.9.20` → `5bf569e4` / 构建 661 / 云端 run
> `49081624979` 四作业全绿；发布包冒烟 48/48）**。P1 项全部落地；P2 项按容量取舍，
> 交付、顺延与发版后发现的缺陷见文末「版本验收记录」。闸门回执 `63344b2a`
> （Release 增量零警告 + 冒烟 48/48）。
> 原状态：实施中（2026-12-12 用户「按建议」批准全部默认值：旗舰 ③-1；PDF 涂黑接受
> 被涂页整页栅格化；默认弹窗拦截做成设置项、默认开、spike 先行；⑤/⑥ 的 P1 = 场景检测 +
> 自动对齐堆栈；PPTX 复制页不继承备注；⑫ 取字幕 / ipynb / ics·vcf；P0 位留给用户用
> v0.9.19 之后的现场问题）。基线：v0.9.19 发版提交 `4cec7b56`（构建 **660**；
> 云端 run `48966366602` 调度时仍在构建，**tag 由云端全绿后创建**）。开发分支
> `feat/v0.9.20`（自 `4cec7b56` 起）。
> **主题**：① 挂起恢复收尾（前进列表不再留空白页）+ 默认拦截无手势弹窗（P2）；
> ② 先计划后执行（计划卡：批准 / 改 / 拒）+ 会话工作目录（P2）；③ **通用跨源 iframe
> 工具**（旗舰）；④ RSS / Atom 新文章触发任务；⑤ 场景检测 + 音频降噪（P2）；
> ⑥ 自动对齐 + 堆栈合成 + 帧动画导出（P2）；⑦ PPTX 幻灯片结构（上版裁掉的 ⑦-3）+
> PDF 真涂黑 / 水印 / 打开密码 + Markdown 工作台查找替换与字数（P2）。
> 另含本版规划取证时读码确认的 6 处缺陷（H1–H6）、**v0.9.19 的验收欠账**（H0）与
> **发版闸门留痕**（H7）。
> 可选轨：⑩ DPP 盘点（跨源穿透随 ③-1 关闭；forms 字段类型提示 P2）；⑪ Website
> 发版日清单；⑫ Rust 字幕 / ipynb / ics·vcf 提取器（上版顺延）。
> **本版旗舰（P1）只有一件**：让 Agent 进得去页面里嵌着的跨源 iframe（③-1）。
> **P0 都是小改**（v0.9.19 的验收欠账、发版闸门留痕、5 处读码确认的缺陷）——没有来自
> 用户现场的 P0：规划时没有待处理的现场问题（见开放问题 1）；v0.9.19 你用上之后的
> 问题优先插队。
> **核实先于规划**：候选逐条 grep + 读码，已剔除"看起来缺、实际已存在"的 13 项、据实
> 改写 5 项（§0.3）；子代理与旧稿的结论没有直接采信。
> **不做**：passkey/公证/Web Push/DRM/跨平台；Chrome Web Store；指纹随机化；DoH 直连
> 加固；工作流步骤编辑器；消息引用/变体；应用内 eval；剪贴板触发；跨设备接力；
> DOCX run 级格式；PPTX 导出带图片；PDF 压缩/对比/内容流级涂黑；白板画布；XLSX 条件
> 格式；视频防抖/嵌套序列；内容识别填充。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（v0.9.19 后） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 标签/下载/PDF/阅读/同步/PWA/扩展/权限提示完整；v0.9.19 修掉切回挂起标签被 WebKit 终止内容进程。**恢复走"回到回退项"后前进列表里留着一张空白页**（上版 ①-1 实施记录的遗留）；无手势弹窗默认放行（`javaScriptCanOpenWindowsAutomatically = true`） | ①-1 恢复收尾；①-2 默认拦截无手势弹窗（P2） | DoH 直连加固、指纹防护、扩展商店/完整 MV3 worker |
| ② Agent 基础 | 会话/记忆/技能/审批/预算/计划清单/MCP/附件/模型钉选完整。**计划清单是边做边写的可见列表，不是闸门**——多步骤的活照样直接开干；工作目录是全局一个 | ②-1 先计划后执行；②-2 会话工作目录（P2） | 消息引用、应用内 eval、内置工具总开关 |
| ③ 融合 | DPP 事件/签名/污点/动作撤销/页面撤销 v3/网页高亮完整。**通用工具只进主框架**：页面里嵌着编辑器、支付台、后台报表（跨源 iframe）时 Agent 看不见也点不到；只有声明了 DPP 协议的帧可以按帧操作 | ③-1 通用跨源 iframe 工具（旗舰） | 工作流步骤编辑器、跨导航撤销历史 |
| ④ 替人干活 | 定时任务/链/模板/常驻/租约/检查点完整；v0.9.19 加了文件夹与 `desire://` 两类事件触发。**订阅阅读器（RSS/Atom）是现成的，但"有新文章"触发不了任务** | ④-1 RSS / Atom 新文章触发任务 | 剪贴板触发、跨设备接力（需服务端） |
| ⑤ VideoPro | 剪辑/关键帧/调色/字幕/多机位/蒙版/音频链（EQ·压缩·限制）完整。**粗剪靠人眼看**——没有镜头切换检测；录音没有降噪 | ⑤-1 场景检测；⑤-2 音频降噪（P2） | 防抖、嵌套序列 |
| ⑥ ImagePro | 图层/选区/蒙版/调整层/智能对象/PSD 往返/滤镜栈完整；对齐与分布是**手动**的；导出 png/jpg/tiff/heic/webp，没有动图 | ⑥-1 自动对齐 + 堆栈合成；⑥-2 帧动画导出（P2） | 内容识别填充、旋转/透视自动对齐 |
| ⑦ 办公 | PDF 很全（批注/页操作/表单/OCR/flatten/解锁）；XLSX 结构读写、DOCX/PPTX 内嵌图片（v0.9.19）。**PPTX 只能追加单图页，不能复制/重排/删除/隐藏**（上版裁掉）；**PDF 没有真涂黑、水印、打开密码**；**Markdown 工作台没有查找替换与字数**，列表不认嵌套，转 Word 时 `**` 与链接原样留在文档里。另有 3 处 PDF 表单缺陷（读码确认） | ⑦-1 PPTX 幻灯片结构；⑦-2 PDF 真涂黑/水印/打开密码；⑦-3 Markdown 工作台（P2）；H1–H5 修复 | DOCX run 级格式、PPTX 导出带图片、PDF 压缩/对比、XLSX 条件格式、白板画布 |

### 0.2 范围守卫

- **必做（P0，都是小改）**：
  - **H0 v0.9.19 验收欠账**：规划稿写了、实现没有的 agent-eval E77（附件）/ E78（模型钉选）、
    E22 的"无备用档案仍出语义摘要"断言、定向区 `model-pin`——②-2/②-3 目前只有 harness，
    端到端那层没按规划补上；
  - **H7 发版闸门留痕**：v0.9.19 调度前只跑了 `release.sh` 自带的 harness / Rust / What's New，
    190 全量、agent-eval、Release 冒烟、perf-probe 没有跑过就发车了（发版记录如实写，
    结果见 §0.8）。本版起这四项由脚本跑并写回执，`release.sh` 未见回执拒绝调度；
  - **H1–H5 读码确认的缺陷**（每件都是小改）：Markdown 转 Word 留行内标记、Markdown 渲染
    摊平列表、PDF 表单行身份不稳定、PDF 单选导出丢选项值、PDF flatten 忽略页面旋转。
- **应做（P1）**：①-1 恢复收尾；②-1 先计划后执行；③-1 跨源 iframe 工具（旗舰）；④-1 feed
  触发；⑤-1 场景检测；⑥-1 自动对齐 + 堆栈；⑦-1 PPTX 幻灯片结构；⑦-2 PDF 安全收尾。
- **可选（P2）**：①-2 默认弹窗拦截；②-2 会话工作目录；⑤-2 音频降噪；⑥-2 帧动画导出；
  ⑦-3 Markdown 工作台；H6 外部命令超时收口；⑩ forms 字段类型提示；⑫ Rust 提取器。
- **可裁剪（按此顺序）**：
  1. ⑦-3 Markdown 工作台（只保留 H1/H2 两处修复）；
  2. ⑥-2 帧动画导出；
  3. ⑤-2 音频降噪；
  4. ⑩ forms 字段类型提示；
  5. ②-2 会话工作目录；
  6. ⑫ Rust 提取器（整轨顺延并记录）；
  7. ①-2 默认弹窗拦截（spike 不成立直接不做）；
  8. H6 外部命令超时（只改文档/解包/导出类，其余登记）；
  9. ⑦-2 只做真涂黑 + 打开密码，水印顺延；
  10. ⑥-1 只做堆栈合成（手动摆好再堆），自动对齐顺延；
  11. ③-1 只做读类工具 + `listFrames`，帧内 click/fill 顺延。
- **绝不**：
  - 拿"本地跑一次没出事"当恢复类修复的证据——①-1 的 spike 是 30 轮挂起→恢复 + 实例日志
    零 `invalid message`（同 v0.9.19 ①-1 口径）；spike 不成立就退回"界面隐藏空白前进项"并记录；
  - 对**现有活视图**回灌 `interactionState`（v0.9.19 的结论不变；①-1 只在新视图上试）；
  - 跨源帧内容绕过注入围栏与污点登记；计划模式靠"提示模型别动手"而不设硬闸；
    feed 正文直接拼进系统提示词；RSS 触发形成"任务改写被监控源"的循环；
  - PDF 涂黑只画黑框不删文字；密码进日志/会话/动作账本；任何写回原地覆盖源文件
    （新文件或 `.bak` + `unzip -t`）；
  - 重开 App Sandbox；发版时跳过 §4.2 的任何一项闸门又不写进发版记录。

**裁剪记录（2026-12-13 发版前）**：P2 项 ①-2（弹窗 spike 未做）、⑤-2 降噪、⑥-2 帧动画、
②-2 会话目录（已做）、⑩ forms 类型提示、⑫ Rust 提取器、H6 超时收口（31 处）、⑦-3 的 ⌘F
浮条 UI、⑦-1 查看器右键菜单、⑦-2 查看器入口——均**进下版候补池**（规划稿文末附表），
本版按“8–11 件”口径已有：恢复落点修复、iframe 工具、计划模式、会话目录、feed 触发、
场景检测、图层堆栈、PPTX 结构、PDF 安全、Markdown 编辑十件主项 + 欠账/闸门两件贯穿。

**闸门脚本第一轮实测两坑（2026-12-13）**：① 未加豁免的 grep 把 appintentsmetadataprocessor
工具链行当警告（已修 `6291c149`）；② 无互斥——我重复启动闸门/190 时两实例互抢 8799，
第二跑死于连接拒绝（已加 mkdir 互斥锁 `2e6a521c`）。
**闸门脚本实测与口径修订（2026-12-13）**：
③ **闸门链三次"死在 190 收尾"是脚本自己的 bug**：`set -euo pipefail` 下提取成绩的 grep 对不上
190 的成绩行格式（`execution E2E ALL PASS（191 项）`），无匹配返回 1 → 赋值语句让脚本静默
退出；当时每轮 190 其实都已 191/191，我误判成外部信号并整链从头重跑三轮（提取行已一律
`|| true`）。
④ **口径按用户 2026-12-13 的两条决定收窄**：发版只测改过的——默认闸门只剩发布产物两项
（Release 增量构建零警告 + Release 冒烟），`check-gate-receipt.py` 只强制这两项，190 /
agent-eval / perf 改为 `--only` 点名；测试必须全自动——封闭实例不再弹提醒/日历授权窗
（`EventKitBridge.request` 在 `--data-dir` 下返回 `.suppressed`），190 的 MUSCLE4 未授权、
MUSCLE12 借不到前台时整块跳过（`env_guard` / `EnvSkip`），perf-probe 与 TCC 预检移出自动路径
（当天加的 `/system/integrations/request` 端点已删）。`--resume` 继承已绿格（回执之后只允许
文档类变更）。
⑤ 顺手修掉的真产品缺陷：`AgentSessionStore.clear()` 没调 `clearTaint()`，跨回合污点跨"新对话"
存活，危险级工具新会话里多弹审批——agent-eval E21 排在读了跨源 iframe 的 E80 之后必挂 90s
（`10525193`；修后 agent-eval 220/220）。
⑥ **首跑 Release 闸门抓到一条 Debug 看不到的警告**：`SceneDetectCore.swift:46` 的 `var bounds` 从未变异，
`VariableNeverMutated` 只在优化构建下才报——本版所有 Debug 零警告的结论都覆盖不到它，不修会在云端
零警告闸门被拦下（`e8e6c844`）。这正是只留"Release 构建 + 冒烟"两项每版必跑的理由。

**批次进度（滚动）**：

| 批 | 内容 | 状态 |
|---|---|---|
| A | H0 验收欠账 / H1–H5 缺陷修复 / H7 闸门留痕 / ①-1 恢复落点 | ✅ 完成：H0 `2b2d552e`、H3–H5 `bfa8c21e`、H1/H2 `b82cf93e`、H7 `b6edc5f9`、①-1 `51d0a6f3` |
| B | ③-1 跨源 iframe 工具（旗舰） | ✅ `cf8cbff2`（E2E 19/19、E80、harness 6778/0） |
| C | ②-1 先计划后执行 →（P2）②-2 会话工作目录 | ✅ ②-1 `2e8dbf2b`（E79 54/54）、②-2 `b995dddf`（E2E 11/11） |
| D | ④-1 feed 触发 | ✅ `7e475e1f`（E2E 20/20、E81） |
| E | ⑦-1 ✅（12/12）→ ⑦-2 ✅（15/15）→ ⑦-3 ✅ 核心+桥（harness 10 项、桥端点实测；⌘F 浮条 UI 下轮补） |
| F | ⑤-1 场景检测 → ⑥-1 堆栈 →（P2）⑤-2 降噪 / ⑥-2 帧动画 | ⑤-1 ✅ `0a9a6580`/`b358cb20`；⑥-1 ✅ 核心 `fea36962` + 命令 `7efeb47d`（E2E 8/8）；⑤-2/⑥-2 待开始 |
| G | H6 超时收口 /（P2）①-2 弹窗 / ⑩ DPP / ⑫ Rust / ⑪ Website / ⑨ 可发现性 | ⑨ ✅ What's New 0.9.20（9 条亮点）已入闸门；①-2/H6/⑩-P2/⑫ **裁剪**（P2 容量取舍，进下版候补池——弹窗 spike 尤其需要 spike 时间）；⑪ 发版日执行 |

### 0.3 已剔除的"看起来缺、实际已存在"（2026-12-12 逐条 grep + 读码）

| 候选 | 实际状态 | 证据 |
|---|---|---|
| 启动行为选择（继续上次 / 主页 / 页面集） | EXISTS | `App/SessionRestore.swift:136,174` |
| 最小字号 / 默认字体（含站点级覆盖） | EXISTS | `Settings/SiteFont.swift:9`；`Settings/Settings.swift:117-118` |
| 双语对照翻译 | EXISTS（替换模式与对照模式互斥） | `Translation/BilingualReadingService.swift:35,81` |
| 鼠标手势 / 超级拖拽 | EXISTS（0.7.13） | `Tabs/TabManager.swift:288-292` |
| 书签死链校验 | EXISTS | `Bookmarks/BookmarkHealthSheet.swift:61,99`；`AutomationServer.swift:9057` |
| 弹窗拦截 | EXISTS 按站点 deny 规则；缺的只是"默认拦" | `Browsing/WebView.swift:3398-3407`；`Settings/PermissionStore.swift:73-79` |
| 计划清单 | EXISTS `updatePlan`（可见清单）；缺的是闸门 | `Agent/BrowserToolProvider+Definitions.swift:148`；`+DOMTools.swift:747` |
| 命令二进制白名单 | EXISTS `allowedBinaries` | `Agent/SystemCommandStore.swift:31` |
| RSS / Atom 订阅 | EXISTS 完整阅读器 + Agent 订阅工具（6 个文件 1,263 行 + 工具 94 行） | `Feeds/Feed.swift`、`FeedCore.swift`、`FeedFetcher.swift`、`FeedStore.swift`、`FeedPanel.swift`、`FeedOPMLCore.swift`；`Agent/BrowserToolProvider+Feeds.swift` |
| 跨源子框架按帧提取 / 动作 | EXISTS（限声明了 DPP 协议的帧） | `Browsing/WebView.swift:195-201,2514-2551`；`+DOMTools.swift:1345-1351,1767-1773` |
| 同源 iframe `>>>` 穿透 | EXISTS（DPP 选择器） | `docs/DPP-IMPLEMENTATION-STATUS.md` 三期 |
| 图层对齐 / 分布 | EXISTS 手动；缺的是自动对齐 | `ImagePro/ImageEditorDocument.swift:1249,1260` |
| 降噪 | EXISTS 图片侧；缺的是视频音频降噪 | `ImagePro/ImageEditPipelineCore.swift:32`；`ImagePipelineRenderer.swift:161` |
| 速度斜坡 / 多机位 | EXISTS | `VideoPro/TimelineCore.swift:64`；`/video/multicam` |
| PPTX 追加单图页 / 放映顺序解析 / 图片缩略图与替换 | EXISTS | `Office/PPTXImageCore.swift:156-168`；`PresentationReader.swift:75`；`PresentationImageReplacer.swift` |
| 图片导出 png/jpg/tiff/heic/webp | EXISTS | `ImagePro/ImageTransforms.swift:289-293` |
| `MainActor.assumeIsolated` 余量 | 已收口：余 4 处均为 `.main` 队列回调或主线程同步 getter，带 F2 的逐个判断注释 | `Tabs/TabManager.swift:2015`；`Browsing/MediaPlayerModel.swift:83`；`VideoPro/VideoEditorStore.swift:194`；`UserScripts/PluginStore.swift:57` |
| 线上站点落后 10 个版本（R18） | 已关闭：用户已部署，`llms.txt` 现为 0.9.18（2026-12-12 实测） | `https://desire.mankong.icu/llms.txt` |

### 0.4 已拍板 / 开放问题

**已做（规划期，无需拍板）**：v0.9.19 的验收对账——规划稿列的 E77/E78/E22 扩展/`model-pin`
在仓库里都不存在（`tests/agent-eval.py` 最后一个用例是 E76；`tests/targeted.json` 无
`model-pin`），记为 H0 带进本版；v0.9.19 规划稿的状态段在发版后回填时如实补记。

**2026-12-12 已拍板（用户「按建议」）**：开放问题 1–7 全部按建议默认值执行——P0 位留空
（现场问题优先插队）、旗舰 ③-1、PDF 涂黑接受整页栅格化、弹窗拦截做成设置项默认开且
spike 先行、⑤/⑥ 的 P1 取场景检测与自动对齐堆栈、PPTX 复制页不继承备注、⑫ 取字幕 /
ipynb / ics·vcf。

**开放问题（默认值，已按上条批准）**：

1. **有没有要先进这一版的现场问题？** v0.9.19 你还没用上。**P0 位留空**，你用过之后的问题
   优先插队。另请顺手确认一件读码看是 bug 的事：**在 PDF 表单的文本框里连续打字，会不会每敲
   一个字焦点就掉、要重新点一下？**（H3：行 id 每次重绘都换新 UUID）。
2. **旗舰选哪件？** **建议 ③-1 跨源 iframe 工具**——两份缺口报告的 G7、DPP 状态文档的 ⬜
   "跨源 iframe 穿透"是同一件事，spike 已证可行；备选 ②-1 计划模式。
3. **PDF 涂黑的实现取舍？** 轻量做法是"被涂的页整页栅格化"：涂黑区域内的文字真的没了，
   代价是那一页其余文字也不再能选中/搜索。内容流级删除是 L–XL。**建议接受栅格化**，
   对话框如实说明；内容流级删除排以后。
4. **默认弹窗拦截（①-2）默认开还是默认关？** 做法是引擎级的"无用户手势的 `window.open`
   拦截"（`javaScriptCanOpenWindowsAutomatically = false`），点击触发的 OAuth 弹窗不受影响；
   先 spike 确认 WKWebView 里确实生效、且创建后改这个偏好也生效（按站点放行要用）。
   **建议做成设置项、默认开**；spike 任一条不成立则整项不做。
5. **⑤ / ⑥ 的 P1 取向？** **建议场景检测 + 自动对齐堆栈**（都能用合成夹具量化验收），
   降噪与帧动画放 P2。
6. **PPTX 复制页要不要继承备注？** **建议不继承**（新页没有备注，界面写明）——继承要连带
   复制 notesSlide 及其关系，易出孤儿部件。
7. **⑫ Rust 取什么？** **建议字幕（SRT/VTT/ASS）/ ipynb / ics·vcf**——上版裁掉的三个纯格式
   提取器，不引新依赖；容量不足则"本版无"。

### 0.5 交付清单（规划）

| 项 | 定向检查 | 规划断言数 |
|---|---|---:|
| H0 v0.9.19 验收欠账 | agent-eval E77/E78 + E22 扩展；`model-pin` | ~6 + 3 |
| H1–H5 缺陷修复 | `markdown`、`pdf-form-create`、`pdf-form-flatten` 扩展 + harness | ~14 |
| H7 发版闸门留痕 | `scripts/release-gates.sh` + `release.sh` 断言 | 规则 |
| ①-1 挂起恢复收尾 | `tab-restore-safety` 扩展 | +5 |
| ①-2 默认弹窗拦截（P2） | `popup-block` | ~7 |
| ②-1 先计划后执行 | `plan-mode` + agent-eval E79 | ~9 + 1 |
| ②-2 会话工作目录（P2） | `session-cwd` | ~5 |
| ③-1 通用跨源 iframe 工具 | `iframe-tools` + agent-eval E80 | ~10 + 1 |
| ④-1 feed 触发任务 | `task-triggers` 扩展 + agent-eval E81 | +7 + 1 |
| ⑤-1 场景检测 | `video-scene-detect` | ~7 |
| ⑤-2 音频降噪（P2） | `video-audio-fx` 扩展 | +5 |
| ⑥-1 自动对齐 + 堆栈合成 | `image-stack` | ~7 |
| ⑥-2 帧动画导出（P2） | `image-animation` | ~5 |
| ⑦-1 PPTX 幻灯片结构 | `pptx-slides` | ~9 |
| ⑦-2 PDF 真涂黑 / 水印 / 打开密码 | `pdf-security` | ~9 |
| ⑦-3 Markdown 工作台（P2） | `markdown` 扩展 | +6 |
| H6 外部命令超时收口（P2） | harness + `sidecar`/文档类回归 | 规则 |
| ⑩ DPP forms 字段类型提示（P2） | `dpp-forms` 扩展 | +4 |
| ⑫ Rust 提取器 | `sidecar` | +9 |

### 0.6 依赖顺序

```text
H0 验收欠账 ────> 与 C 批的 ② 项同一批人改同一片（AgentSessionStore），最先做
①-1 恢复收尾 ──> spike（新视图 + 归档 interactionState，30 轮）→ 成立则改 TabRestorePolicy
                  的活视图分支；不成立则 BackForwardButton 隐藏空白前进项
③-1 iframe ────> FrameRegistryCore（纯逻辑）→ callAsync/eval 增 frame 参数 → listFrames
                  → 工具参数铺开 → 污点/审批标注；⑩ 的"跨源穿透"随之关闭
②-1 计划模式 ──> PlanModeCore（工具分类表，未登记工具 = harness 失败）→ 会话字段与提示词节
                  → proposePlan 工具 + 硬闸 → 计划卡 → 桥
④-1 feed 触发 ──> EventTriggerCore 加 feed（上下文块/节流）→ FeedStore 合并后上报
                  → TaskTriggerCenter → 任务编辑器触发类型
⑦-1 PPTX ──────> 复用 F10（v0.9.19）的放映顺序编号 + 既有解包/重打包
⑦-2 PDF ───────> 涂黑复用 flatten 的栅格化路径（先修 H5 的旋转）；加密拒绝条件复用
                  formFlattenRefusal 的签名域判断
H1/H2 Markdown ─> H2 先于 H1（转 Word 改走真渲染器后，渲染器的保真决定导出质量）
                 → 再做 ⑦-3
⑤-1 场景检测 ──> SceneDetectCore（纯逻辑）→ AVAssetImageGenerator 采样 → 分段/打标记
⑥-1 堆栈 ──────> LayerStackCore（纯逻辑）→ 文档命令（结果为新图层，一次 undo）
H7 闸门留痕 ───> 不依赖任何条目；批 A 就做，本版发版即用
```

纯逻辑核心 Foundation-only 先行；每项独立提交、独立构建。

---

## 0.7 报告缺陷收口矩阵（v0.9.19 基线）

> 编号沿用 `BROWSER-GAP-ANALYSIS-2026-12-10.md`（T/G/N）与 v0.9.19 规划稿的 R 系列；
> **S 系列是本版规划取证新增的缺口**（S = v0.9.20 取证新项）；实施批次的修复编号用
> H（本版）与 F（v0.9.19），不混用。

### T1–T22（传统浏览器）

| ID | v0.9.19 后状态与证据 | v0.9.20 处置 |
|---|---|---|
| T1 Passkeys / T2 公证 | 仍需 Apple entitlement / Developer ID | 外部 |
| T3 扩展生态 | v0.9.19 ①-4 补了回调风格与 `tabs.query` 过滤；商店 / 完整 MV3 worker 仍缺 | 顺延 |
| T4 / T7 / T8 / T11 / T12 / T16 / T18 / T20 / T21 / T22 | 已关闭（JS/本地范围） | — |
| T5 Web Push / T15 DRM / T9 跨平台 / G10 / G13 | 平台或定位取舍 | 不做 |
| T13 DoH | 代理层 DoH；直连走系统 DNS | 顺延 |
| T14 指纹 | 只有固定 UA 与 GPC（`fingerprintProtect\|canvasNoise\|webglVendor` 0 命中） | 顺延（风险高） |
| R5 默认弹窗拦截 | 按站点规则可拦；默认放行（`WebView.swift:529`） | **本版 ①-2（P2，spike 先行）** |
| **S1** 挂起恢复的前进列表留空白页 | `go(to:)` 回到回退项后，挂起时 `loadHTMLString("")` 留下的空白项还在前进列表里；恢复路径不碰 `forwardList`（`TabManager.swift:133-171`，`forwardList` 全文件只在 `:1173` 读过一次） | **本版 ①-1** |

### G1–G16（AI 浏览器）

| ID | v0.9.19 后状态与证据 | v0.9.20 处置 |
|---|---|---|
| G1 / G2 / G4 / G5 / G6 / G9 / G11 / G14 | 已关闭 | — |
| G3 出站邮件/消息 | 仅 Mail.app 草稿 | 顺延 |
| G7 跨源 iframe | 声明帧可按帧提取/动作；通用工具写死 `in: nil`（`BrowserToolProvider.swift:89,186,208,211`）；无 `listFrames` | **本版 ③-1（旗舰）** |
| G8 页面撤销 | 已关闭（v0.9.19 ③-1）；跨导航撤销历史未做 | — |
| G12 应用内 eval | 只有 👍 回合导出成夹具（`EvalExporter` + 桥 `AutomationServer.swift:576-578`）；应用内无运行器（`EvalRunner\|evalRun` 0 命中） | 顺延 |
| G15 / G16 | 外部/战略 | 不做 |
| R6 / R7 / R8 / R9 | 已关闭（v0.9.19 ②-1 / ②-2 / ②-3 / ③-2） | 验收欠账见 **S7 → H0** |
| **S2** 先计划后执行 | `updatePlan` 是边做边写的清单；无计划闸门（`planMode\|proposePlan\|awaitingPlan` 0 命中） | **本版 ②-1** |

### N1–N15（常驻/DPP/扩展）

N1–N9、N11–N14 已关闭。N10 下载崩溃续传：v0.9.19 ①-2 让直连 URLSession 行退出时落
续传数据并在重启后接着下；WebKit 行仍无进程外断点，文案如实。N15：CI 仍无法激活应用，
本版不改主链路，只回归。

### S 系列续（本版取证：办公、文档转换、工具链）

| ID | 缺口 | 证据 | 处置 |
|---|---|---|---|
| **S3** | Markdown 转 Word 时行内标记原样留下：只有含表格的文档走真渲染器，其余按行拼 `<p>`，`**粗体**`、`[文字](链接)`、反引号都进了 Word；每个 `- ` 条目各包一对 `<ul>` | `Agent/DocumentText.swift:42-85`（行级分支 `:62-77`） | **H1** |
| **S4** | Markdown 渲染不认嵌套列表（每行先去首尾空白再判前缀，缩进层级丢失）、普通行逐行各成一段（无续行合并） | `Tools/MarkdownHTMLCore.swift:14,52-62,107` | **H2** |
| **S5** | PDF 表单行身份不稳定：`FormFieldRef.id = UUID()`，每次 `formFields()` 都是新 id；每敲一键 `hasUnsavedChanges` 发布 → 重绘 → `ForEach` 换身份 | `Browsing/PDFWorkbenchModel.swift:159-160,174,278-282`；`PDFViewerView.swift:545-572` | **H3**（掉焦点的运行时表现待你确认，见开放问题 1） |
| **S6** | PDF 单选导出丢选项值：同名控件后者覆盖前者，导出的是 `"on"/"off"` 而不是所选状态名；批量填充对单选组逐个置位 | `PDFWorkbenchModel.swift:228-263,268-274` | **H4** |
| S7 | v0.9.19 验收欠账：E77 / E78 / E22 扩展 / `model-pin` 未交付 | `tests/agent-eval.py`（最后 E76）；`tests/targeted.json` | **H0** |
| **S8** | PDF flatten 忽略页面旋转：用未旋转的 `mediaBox` 尺寸装已旋转的缩略图 | `PDFWorkbenchModel.swift:508-525` | **H5** |
| **S9** | 外部命令后的无超时 `waitUntilExit()` 余量：31 处 / 22 个文件（v0.9.19 F3 只改了文档/解包类） | `App/RuntimeHealthMonitor.swift`、`UpdateChecker.swift`、`Features/Ebooks/*`、`Features/Tools/ArchiveCore.swift` 等 | **H6（P2）** |
| **S11** | 评估对实例语言有依赖：工具回执经 `String(localized:)` 跟随 UI 语言（`+Feeds.swift:57,67,79`），而评估断言与假端点按英文回执判定；实例跟随系统 zh-Hans 时 E18 两条断言失败 | `tests/agent-eval.py:3350,3358`；夹具 `:1534` 一带；`Localizable.xcstrings` 的 `Subscribed %@ — %lld article(s)…` 自 11-05 起有 zh | **H0**（钉英文 + 断言去语言依赖）。产品行为不受影响；模型看到中文回执是否影响质量，本版不处理，登记 |
| S10 | 发版闸门不留痕：`release.sh` 只跑 harness / Rust / What's New；190 / agent-eval / 冒烟 / perf 靠人记得跑 | `scripts/release.sh:115,164,173` | **H7（P0）** |

### 0.8 v0.9.19 发版闸门的如实记录

规划取证时发现：v0.9.19 在调度云端前，本地只跑了 `scripts/release.sh` 自带的三项
（harness **6754/0**、Rust fmt/clippy/test、What's New 闸门）与本地化、版本同步断言；
`docs/VERSION-PLANNING.md` §4.2 要求的另外四项当时**没有跑**。发现后立即用与发版提交
一致的 Debug 构建产物（18:57，之后无 Swift 源码变更）补跑，结果见下表；本版起由
`scripts/release-gates.sh` 跑并写回执（H7）。

| 闸门 | 调度前 | 补跑结果 |
|---|---|---|
| harness `tests/run.sh` | 6754/0 ✓ | — |
| Rust fmt / clippy / test | ✓（本地 + 云端 Rust 门禁） | — |
| What's New / 本地化 / 版本同步断言 | ✓ | — |
| Release clean 零警告 | 由云端双架构构建强制（xcode-27 / Xcode 27.1） | — |
| 190 全量 `tests/run-190.sh` | 未跑 | **191/191**（19:28–19:32，后台实例；调度后、tag 之前补跑） |
| agent-eval `tests/agent-eval.py` | 未跑 | **188/190**（19:33）。两条失败都在 E18 订阅用例，**是测试对语言的依赖，不是产品回归**：断言只认英文回执（`article(s)`、夹具里的 `Unsubscribed`），实例跟随系统 zh-Hans 时回执是"已订阅…2 篇文章 / 已取消订阅"；轨迹确认订阅 → 读到 2 篇 → 退订后 0 条都正确。修法记入 H0（评估实例钉英文 + E18 断言去掉语言依赖） |
| Release 冒烟 `tests/release-smoke.py` | 未跑 | 对**实际发布的 arm64 包**补跑；见发版后回填 |
| perf-probe `tests/perf-probe.py` | 未跑 | 需要 Release 产物与前台（锁屏下数字无效）；见发版后回填 |

补跑后的隔离核对：`aiActiveProfileID` 不变；钥匙串条目数（230）与 `app-secrets-v1` 的修改
时间不变；无残留假端点，8880 端口空闲。用户真实偏好文件在 19:33:48 被写过一次——统一
日志显示那一刻测试实例刚退出、前台回到安装版（`setApplicationIsActive: isActive=1`），
是安装版自己写的；文件里窗口位置是真实的 2560 宽窗口，没有任何测试键。

---

## 0.9 取证记录：本版新发现是怎么核实的

- **候选一律先 grep 再读码**：每个候选按类型名 / API 名 / 字符串三种写法各搜一遍
  （`*.swift` / `*.js`，剔除 `echarts.min.js` 等第三方资源），0 命中再读相邻实现确认
  不是换了名字。§0.3 的 18 行都是这样逐条核出来的：13 项整项剔除，5 项据此把候选
  改写成"缺的那一半"。
- **"已存在"也要读到实现**：例如"弹窗拦截"确有拦截代码（按站点 deny），但默认放行
  （`WebView.swift:3398-3407`）——所以候选改写成"默认拦"，而不是当成已有或全无。
- **旧稿里的 [待实测] 逐条读码**：v0.9.19 规划稿登记的三处 PDF 表单疑点，这次读到
  实现（S5/S6/S8）：读码成立的写明行号；S5 的运行时表现（掉焦点）与 S8 的输出形变
  没有在运行的应用里复现，标"待实测"，验收用确定性断言（身份稳定 / 旋转后页宽高）。
- **规划与实现对账**：把 v0.9.19 规划稿的验收矩阵逐项对 `tests/`（S7）——这是本次
  最该早做的一步。

---

## 一、浏览器基础能力

### ①-1 挂起标签恢复收尾：恢复必须回挂起页（P1 · 已落地 `51d0a6f3`）

**用户场景**：在站内翻了两页（比如从列表进到 `?page=2`），切走一会儿再切回来——
**回到了上一页**，刚看的页面没了。这是 v0.9.19 修复（活视图改走 `go(to:)` 回退项）引入的
新问题；v0.9.19 记录里的"前进列表留一张空白页"在实测中**不成立**（见下）。

**现状依据（实测修正）**：
- EXISTS：挂起 = 记 URL/标题/滚动/`interactionState` 后 `stopLoading()` +
  `loadHTMLString("")`（`TabManager.swift:591-592`、`:612-613`）；
- **实测（2026-12-12，Debug + 封闭实例）**：`loadHTMLString("")` **不新增历史项**——
  挂起前 `history.length` 2，挂起后（about:blank）仍是 2。所以
  `backForwardList.backList.last` 是**上一页**，不是挂起页；
- 缺陷：`TabRestorePolicy.decide` 用 `equivalent()`（忽略 query/fragment）判回退项——
  停在 `?n=B`、上一页 `?n=A`（同 scheme/host/path）时命中 `.backItem(A)`，`go(to:)`
  把用户送回上一页。spike 复现：恢复后 `href=?n=A`（改前）→ `?n=B`（改后）；
- 前进：挂起前后/恢复后 `history.forward()` 都没有落在空白页（改前落到 B 或
  no-op）——"空白前进项"是错判，**不是**本版要修的症状。

**设计契约（已实现）**：
- `.backItem` 只认**完全相等**的回退项（`absoluteString` 逐字比较）：同 URL 的回退项
  仍走 `go(to:)`（保留前进/后退历史）；仅 query/片段不同的一律 `.reload(suspendedURL)`
  ——落点正确、滚动由 `pendingScrollRestore` 恢复；
- `equivalent()` 保留给 `goToBackItem` 的搜索（重定向改写回退项地址的场景）；
- 曾试过 DEBUG 开关的"新视图 + 归档 interactionState"（与启动恢复同类），实测也能回
  挂起页；但收紧回退项比较就能修好且改动面最小，实验钩子已撤（不进产品代码）。

**验收矩阵（已落地）**：
- harness 6762/0：新增"活视图回退项仅 query 不同 → URL 重载"；原有策略全组合保持；
- 新定向区 `tab-restore-forward` **16/16**：query 变体与不同路径各 5 轮恢复都回挂起页、
  前进不落空白页、崩溃总数不增、`restoreKills == 0`；
- `tab-restore-safety` **12/12**（原 30 轮挂起→恢复 + 骨架重建 + 懒建守卫不回归）；
- Debug 构建零警告。

**风险与回退**：`.reload` 会重新取文档（同 v0.9.19 的既定代价）；回退 = 恢复旧的
`equivalent()` 比较（一行）。

**依赖与顺序**：批 A 已完成。

---

### ①-2 默认拦截无手势弹窗（P2 · spike 先行）

**用户场景**：打开某些站点，没点任何东西就自己弹出广告/跳转窗口。

**现状依据（PARTIAL）**：
- EXISTS：按站点的弹窗 deny 规则与拦截计数（`WebView.swift:3398-3407`；
  `PermissionStore.swift:73-79`）；OAuth/SSO 的脚本文档弹窗走真弹窗（`:3409-3420`）；
- MISSING：默认放行——`javaScriptCanOpenWindowsAutomatically = true`
  （`WebView.swift:529`；Web App 窗 `WebApps/WebAppWindowView.swift:184`），只有自动播放
  策略为 `.never` 时才顺带关掉（`:541-542`）。

**设计契约**：
- spike（两条都成立才做）：(a) WKWebView 里 `javaScriptCanOpenWindowsAutomatically = false`
  确实拦掉无手势的 `window.open`、点击触发的照常；(b) 视图创建**之后**改这个偏好仍生效
  （按站点放行需要）。
- 设置"拦截无用户手势的弹窗"（默认开，见开放问题 4）；页面世界探针统计 `window.open`
  返回 null 的次数 → 地址栏安全指示器加"已拦截 N 个弹窗"，点开可"本站始终允许"（写既有
  站点规则 allow + 重新应用偏好）。
- 纯逻辑 `PopupPolicyCore`：设置 × 站点规则 → 决策（harness）。

**验收**：spike 记录进本稿；harness ~5；E2E `popup-block` ~7（夹具页加载时 `window.open`
→ 不开新标签；模拟点击 → 开；站点放行后 → 开；OAuth 形态的带尺寸弹窗 → 仍是真弹窗）。

**风险与回退**：引擎级拦截没有回调，被拦时应用不知道——靠探针计数兜底；探针被页面
清掉则只少计数、不影响拦截。回退 = 设置关。

**依赖与顺序**：批 G；spike 之前不写产品代码。

---

## 二、Agent 基础能力

### ②-1 先计划后执行：计划卡（P1）

**用户场景**：让 Agent 做一件多步骤、有副作用的活（批量改文件、在几个后台页面连续操作、
整理并删除归档）——现在它直接开干，`updatePlan` 的清单是边做边写给你看的。希望它先把
"打算怎么做"摆出来，你看完、改完再放行。

**现状依据（PARTIAL）**：
- EXISTS：`updatePlan` 可见清单（`Definitions.swift:148`；`+DOMTools.swift:747`），
  3 步以上任务必用，但不是闸门；
- EXISTS：逐次审批卡、挂起提问卡（`askUser`，`AgentSessionStore.swift:5579` 一带）、
  敏感工具的污点再确认（v0.9.15）；
- MISSING：计划闸门——`planMode|proposePlan|awaitingPlan|planApproval` 全仓 0 命中。

**设计契约**：
- 会话级开关：斜杠命令 `/plan on|off|once`（`once` = 只对下一条消息生效）；
  `Conversation.planMode: Bool?`（Optional，旧会话文件照常解码）；
- 纯逻辑 `PlanModeCore`（Foundation-only，进 harness）：
  - `classify(tool) -> .readOnly | .sideEffect`——**全部已登记工具必须有归类**，漏一个
    harness 失败（从 `toolDefs` 的工具名清单对账）；
  - 状态机 `off → awaitingPlan → pendingCard → approved → running → done | rejected`；
  - `validateEditedSteps`（编辑后至少一步、步骤非空）；
- 提示词：开启时系统提示加一节 `<plan_mode>`——只读工具随意；动手前先 `proposePlan`；
- 新工具 `proposePlan {title, steps:[{summary, detail?, tools?[], risk?}], notes?}` →
  生成计划卡并**结束回合**；
- **硬闸**（不靠模型自觉）：计划模式下 `sideEffect` 工具一律不执行，返回
  `Error: plan mode — call proposePlan first and wait for approval`；
- 计划卡：批准并执行 / 编辑后执行 / 拒绝；默认"批准后危险工具仍逐步审批"（既有审批链
  不变），"批准后本计划内不再逐个审批"是显式选项并二次确认；批准后步骤进 `updatePlan`
  清单，用户照旧看进度；
- 桥：`GET /agent/plan`（模式、待决计划）、`POST /agent/plan/mode {on|off|once}`、
  `POST /agent/plan/resolve {decision: approve|edit|reject, steps?}`；
- 后台任务（定时/链/常驻）不进计划模式；计划卡 10 分钟无人处理按拒绝收尾（沿用
  `askUser` 的超时口径）。

**实现拆解**：`PlanModeCore.swift`（harness）→ `Conversation` 字段 + 解析顺序 →
系统提示节 → `proposePlan` 工具 + 执行前硬闸 → 计划卡视图 → 斜杠命令与桥 → E2E + agent-eval。

**验收矩阵**：
- harness ~12：工具分类表覆盖 `toolDefs` 全部工具名、状态机全路径、编辑校验、
  旧会话解码（无 `planMode` 键）、`once` 一次性；
- E2E `plan-mode` ~9（假端点）：开启后发消息 → 回合结束于计划卡且零写工具调用；
  模型强行调用 `runCommand` → 回执是 `Error: plan mode`、进程未起；批准 → 执行；
  编辑第 2 步 → 执行的是编辑后的步骤；拒绝 → 无动作；`off` → 恢复直做；
  重启后模式保留；桥三端点；
- agent-eval E79：计划模式下首轮不含任何 `sideEffect` 工具调用（轨迹断言）。

**风险与回退**：模型在计划模式反复尝试写工具 → 硬闸回执明确指引，另有 3 次上限后
回合以错误收尾；用户忘了开 → 输入框上方常驻"计划模式"徽标；与审批叠加觉得烦 →
默认保持逐个审批，不做静默放行。回退 = 开关默认 off，字段保留。

**已落地 `2e8dbf2b`（2026-12-12/13）**：`PlanModeCore`（Foundation-only，分档复用 `ToolRisk`、
只豁免 `proposePlan`；步骤清洗/封顶 20；批准消息；状态模型）+ `Conversation.planMode: Bool?`
（随会话落盘）+ `/plan on|off|once`（不带参数仍是原"显示清单"语义）+ 系统提示 `<plan_mode>` 节
+ 新工具 `proposePlan`（toolDefs 344）+ **执行前硬闸**（`Provider.execute` 顶部：待批计划期间
非只读工具一律 `Error: plan mode …`，链式/桥调用同样受控）+ 计划卡（批准并执行 / 编辑后执行 /
拒绝；编辑=一行一步）+ 批准后的执行回合（提示词不带 plan 模式、仅该回合放行副作用工具）+
10 分钟无人处理自动失效 + `once` 只对下一次计划生效 + 桥 `GET /agent/plan`、
`POST /agent/plan/mode`、`POST /agent/plan/resolve`。顺带修了 `/model` 回执英文源串里夹中文
的问题（并补三语目录）。验证：**E79 54/54**（硬闸不留文件、计划卡一条步骤、批准后写文件、
拒绝不执行、关闭生效）、harness 6794/0、评估登记 74 项 0 问题、Debug 零警告。
**限定**：计划卡的实际观感（间距/按钮）要你目测一次；`proposePlan` 在模式外也允许（Agent
主动请求批准）；批准后危险工具仍逐个审批（不做"计划内静默放行"）。

**依赖与顺序**：批 C 首项；H0 先行（同一片代码）。

---

### ②-2 会话工作目录（P2）

**用户场景**："这个会话就处理这个项目"——产物、附件摘录、相对路径命令都落在项目的
目录里，不用每次贴绝对路径，也不会和别的会话的产物混在一起。

**现状依据（PARTIAL）**：EXISTS 全局工作目录（`SystemCommandStore.swift:38,41`；环境层
`AgentSessionStore.swift:2649,2673`）与 Agent 工作区（`AgentWorkspace.shared.directory`
`:2992`）；MISSING 会话级——`Conversation` 无目录字段（`Conversation.swift:3`），
`cwd|workingDir` 在会话存储里 0 命中。

**设计契约**：`Conversation.workingDirectory: String?`（Optional）；解析顺序
会话 > 全局；斜杠命令 `/cwd <路径>`（展开 `~`，必须是已存在目录）；`runCommand` 的默认
目录、`writeFile`/`exportDocument` 的相对路径基准随会话；输入框上方小胶囊显示并可清除。

**验收**：harness ~5（解析顺序、路径校验、旧会话解码）；E2E `session-cwd` ~5。

**已落地 `b995dddf`（2026-12-13）**：`Conversation.workingDirectory: String?`（旧文件缺键安全）
+ `/cwd <路径>`（空 = 显示；off/clear/default = 清除；`~` 展开、必须是存在的目录）+ 桥
`GET/POST /agent/cwd` + `runCommand` 的默认 cwd 改走 `ownerSession.effectiveWorkingDirectory`
（未设置 = Agent 工作区）+ 提示词 `<environment>` 加一行 "session working directory"。
验证：`session-cwd` **11/11**（初始工作区、设置/回读、runCommand 实际 cwd、无效路径拒绝且不改、
会话文件记下 `workingDirectory`、清除回工作区、`/cwd` 与 `/cwd off` 两个 slash 入口）、
harness 6794/0（slash 清单 29 条）。

**风险**：目录被移走 → 命令回执 `Error: working directory is missing`，不静默回落。
**注**：`writeFile`/`exportDocument` 的相对路径基准仍是 Agent 工作区（本条只覆盖 runCommand
与提示词环境行；文件工具改基准面更大，留待后续评估）。
**依赖与顺序**：批 C 末尾；可裁剪。

---

## 三、浏览器 + Agent 融合

### ③-1 通用跨源 iframe 工具：`listFrames` + 工具 `frame` 参数（P1 · 旗舰）

**用户场景**：网页里嵌着别家的东西——在线编辑器、支付台、后台报表、客服工单、嵌入的
文档。"帮我把里面的提交按钮点一下"，Agent 回"页面上没有这个按钮"：按钮在跨源 iframe
里，它的通用工具只看主框架。

**现状依据（PARTIAL）**：
- EXISTS：跨源可达性三项实测（注入 / 消息回传 / 按帧求值，
  `docs/DPP-CROSS-ORIGIN-SPIKE.md`，2026-10-06，macOS 27 WebKit）；
- EXISTS：`dom-tools` 对全部框架常驻注入（`UserScripts/UserScriptLoader.swift:88-89`，
  `forMainFrameOnly: false`）；帧探针脚本 `dppFrame`（首次用到时安装，
  `Browsing/WebView.swift:1358-1399`）；
- EXISTS：声明了 DPP 协议的跨源帧可按帧提取/动作——帧登记表 `frameProtocols`
  （`Browsing/WebView.swift:195-201`）、解析（`:2514-2551`）、按帧路由
  （`+DOMTools.swift:1345-1351,1767-1773`）；
- PARTIAL：登记表只在 DPP 开启时填、且只留"有声明的帧"（`:2515`
  `guard DPPConfigStore.shared.enabled`；解析结果 `isEmpty` 的帧不入表 `:2552`）；
- MISSING：通用工具全部写死主框架——`eval` 与 `callAsync` 的 `in: nil`
  （`BrowserToolProvider.swift:89,186,208,211`）；`listFrames` 0 命中。

**设计契约**：
- 纯逻辑 `FrameRegistryCore`（Foundation-only）：帧条目 `{index, url, sameOrigin,
  declared}`；按 index 或 URL 前缀解析；主框架导航清空；上限 64 帧（超出报错并提示
  用 URL 前缀）；`about:blank` / `srcdoc` 帧不登记；
- 帧登记独立于 DPP 开关：`noteFrameProtocol` 拆成"登记帧"（总是）与"解析声明"（DPP 开时）；
- 工具 `listFrames {}` → 帧清单（index、URL、面积占比、是否同源、是否声明协议），
  回执提醒"结果里的 URL 用于后续 `frame` 参数"；
- 工具参数 `frame: {index | urlPrefix}`：首批覆盖读类（`getPageText`、`getPageSnapshot`、
  `pageExtract` 的非 DPP 路径、`annotatePage`）与 `click` / `fill` / `select` / `scroll`；
  `callAsync(_:function:args:world:)` 与 `eval` 增 `frame: WKFrameInfo?`，透传给 `in:`，
  就地热补种 `dom-tools` 的重试（`:205-208`）同样按帧；
- 一致性：每次结果附带实际帧 URL；解析到的帧 URL 与调用时的登记不一致（帧已导航）→
  `Error: frame navigated away — call listFrames and retry`；
- 安全：跨源帧内容一律 `TaintCore.register(untrustedWebContent, source: "frame:<host>")`；
  附件/摘录进请求走 UNTRUSTED 围栏；审批卡与动作账本标注帧 host；
  `frame` 与既有 DPP `in:` 目标同时给出 → 报错；
- 桥：`GET /frames?index=<标签>`（诊断，只读）。

**实现拆解**：`FrameRegistryCore.swift`（harness）→ WebView 登记拆分 → `callAsync` /
`eval` 增参 → `listFrames` → 工具参数铺开 → 污点与审批标注 → `toolDefs` → E2E + agent-eval。

**验收矩阵**：
- harness ~10：登记/失效/上限/前缀解析/空白帧排除；
- E2E `iframe-tools` ~10（双源夹具，固定端口、避开 8878）：`listFrames` 列出跨源帧与
  同源帧；读帧内文本；点帧内按钮后帧内状态变化；填帧内表单；帧内导航后旧 index 报错；
  未声明协议的帧可用；DPP 关闭时可用；跨源帧内容触发污点登记；`about:blank` 帧不列；
  主框架导航后清单清空；
- agent-eval E80：夹具页里"按钮只在 iframe 内"的任务 → 模型用 `listFrames` + `frame`
  完成（轨迹含 `frame` 参数）；
- 既有 `dpp-board` / `dpp-forms` / `v0911` 回归不变。

**风险与回退**：沙箱 iframe 禁脚本 → `dom-tools` 不在帧内 → 明确报
`Error: scripts are disabled in this frame`；帧增删导致 index 漂移 → URL 一致性校验；
性能：登记只在探针上报时写，不轮询；隐私：`listFrames` 结果只含 URL 与几何，不含内容。
回退 = 工具层不暴露 `frame` 参数（核心保留）。

**已落地 `cf8cbff2`（2026-12-12）**：`FrameRegistryCore`（按 URL 登记、上限 64、主框架导航清空、
索引/子串选择与自纠文案）+ 帧登记与 DPP 开关解耦；`listFrames`；`getPageText`/`getPageSnapshot`
（结果**前缀** untrusted 尾注——工具消息按 prefix(8000) 截断）/`click`（帧内合成点击）/`fill`/
`select`/`scroll` 的 `frame` 参数；`eval`/`callAsync` 透传 `WKFrameInfo`；桥 `GET /frames`；
toolDefs 343。验证：`iframe-tools` **19/19**（双 origin：按索引与 URL 子串读、帧内 click/fill/
select/scroll 并以帧内回读验证、越界与无匹配报错、主框架不受影响、重新导航后登记重建）、
agent-eval **E80** 45/45（模型先 listFrames 再按 frame 点击）、harness 6778/0、Debug 零警告。
**v1 限制（记档）**：同 URL 的多个 iframe 只登记一条；帧内编辑不进 `undoPageEdit`（撤销只跑
主框架）；帧内点击是合成事件（不可信鼠标坐标带不进子框架）；帧快照不进缓存；`section` 与
`frame` 同给时报错。⑩ 的"跨源 iframe 穿透"随之关闭（见 DPP 状态文档）。

**依赖与顺序**：批 B（旗舰，先于其余新功能）；⑩ 的"跨源 iframe 穿透"随之关闭——
`>>>` 选择器语法的跨源段不做（跨源帧没有统一的文档树可查），在 DPP 文档里写明
"跨源帧请用 `frame` 参数"。

---

## 四、浏览器替人干活

### ④-1 RSS / Atom 新文章触发任务（P1）

**用户场景**：盯几个博客、GitHub Releases、期刊——有新文章就自动摘要、入库、写进周报。
现在只能建一个"每 N 分钟跑一次"的任务让模型自己去看有没有更新，白烧 token。

**现状依据（PARTIAL）**：
- EXISTS：订阅阅读器（抓取 `Feeds/FeedFetcher.swift:117`、订阅 `:173`、定时器 `:30`；
  合并去重 `FeedCore.swift:61`，新条目带 `firstSeenAt` `:84`；入台账
  `FeedStore.swift:89`）；Agent 订阅工具（`+Feeds.swift`）；
- EXISTS：事件触发器（`Agent/AgentScheduler.swift:72-84` 的 `TaskTrigger.Kind
  { folder, deeplink }`；`TaskTriggerCenter.swift:100-115` 节流投递；纯逻辑
  `EventTriggerCore.swift:8-38`）；
- PARTIAL：`triggerEvent` 只在提示词前加一行 `Event trigger: <reason>`
  （`AgentScheduler.swift:213-218`），不带"变了什么"；
- MISSING：feed 触发（`rssTrigger|feedTrigger|onNewFeedItem` 0 命中）。

**设计契约**：
- `TaskTrigger.Kind` 加 `.feed`，`value` = 订阅源 URL（必须是已订阅的源；桥校验）；
  `EventTriggerCore.TriggerKind` 加 `.feed`；
- `FeedStore.applyFetch` 之后把"本次新出现"（`firstSeenAt == 本次抓取时间`）的条目交给
  `TaskTriggerCenter.feedDidUpdate(feedURL:newItems:)`；
- 纯逻辑 `EventTriggerCore.feedContext(items, cap: 10)` → `## Trigger context (untrusted)`：
  标题 / 链接 / 摘要（每条 ≤300 字，超出的写"另有 N 条，用 listFeedArticles 读取"）；
  经新增的 `triggerEvent(taskID:reason:context:)` 注入提示词，并登记污点
  （`untrustedWebContent`，source `feed:<host>`）；
- 节流：feed 触发默认最小间隔 900 秒（钳 60–86400）；订阅的首次抓取不触发（以订阅
  时刻为界）；抓取失败/空抓取不触发；
- 成本：沿用每任务日预算（v0.9.1）；任务编辑器的触发类型多一项"订阅源有新文章"；
- 桥：`POST /agent/tasks/trigger` 的类型枚举加 `feed`；`GET /agent/tasks/triggers`
  回显源 URL 与"上次触发带了几条"。

**实现拆解**：`EventTriggerCore` 扩展（harness）→ `FeedStore` 上报 → `TaskTriggerCenter` →
`triggerEvent` 上下文 → 任务编辑器 → 桥 → E2E + agent-eval。

**验收矩阵**：
- harness ~10：新条目判定、首次不触发、空抓取/失败不触发、节流、上下文截断与转义、
  未订阅源拒绝；
- `task-triggers` 扩展 +7（本地夹具 feed，固定端口）：订阅 → 建任务 → 新增一条 →
  任务投递且上下文含标题与链接；无新条目不投递；节流生效；失败不投递；
- agent-eval E81：触发的回合里模型用到了上下文中的文章标题（假端点回显）。

**风险与回退**：feed 正文含指令注入 → UNTRUSTED 围栏 + 污点登记 + 敏感工具再确认；
高产源刷爆 → 最小间隔 + 日预算 + 单次 ≤10 条。回退 = 触发类型不显示，字段保留。

**已落地 `7e475e1f`（2026-12-13）**：`TaskTrigger.Kind.feed`（value = 已订阅源，桥校验）；
`FeedStore.applyFetch` 把**本轮新出现**的条目（`firstSeenAt == fetchedAt`）上报
`TaskTriggerCenter.feedDidUpdate`，但**首抓（订阅那一刻）不触发**；`EventTriggerCore.feedContext`
生成有界不可信块（标题/链接/摘要 ≤300 字、上限 10 条 + "另有 N 条"），投递时在目标会话登记
触发污点；feed 默认节流 900s（文件夹仍 60s）。任务编辑器加事件触发区（无/文件夹/深链/订阅源
+ 值输入），桥新增 `POST /feeds/refresh`（按需抓取）。验证：`task-triggers` **20/20**（订阅边界
不触发、新文章触发且投递提示词带不可信上下文、无新文章不重复、下一条只带自己、未订阅源拒绝）、
**E81** 45/45（模型收到触发上下文）、harness 6802/0、评估登记 75 项 0 问题、Debug 零警告。

**依赖与顺序**：批 D；与 ③-1 无依赖。

---

## 五、VideoPro

### ⑤-1 场景检测：找出镜头切换点（P1）

**用户场景**：一段几十分钟的活动录像或录屏要粗剪——先让编辑器把镜头切换的地方找出来，
一键按切点分段，或在切点打标记。

**现状依据（PARTIAL）**：EXISTS 按语音静音删段的 Smart Cut（`SmartCutCore.swift:39-50`
→ `TimelineCore.smartCutDelete`，整次一个 undo）；标记 / ripple / roll；MISSING 画面切点
检测（`sceneDetect|cutDetect|shotDetect` 0 命中）。

**设计契约**：
- 纯逻辑 `SceneDetectCore`：输入按时间的帧差分序列 → 自适应阈值（中位数 + 3×MAD，下限
  可调）+ 最小间隔 → 切点 `{time, confidence}`；输入为空/全平 → 空结果；
- 采样：`AVAssetImageGenerator`（4 fps，>30 分钟降 2 fps；缩到 64×36 灰度），后台执行、
  可取消，不进主线程；
- 命令 `scene {op: detect|split|mark, clip, threshold?, minGapSeconds?, cuts?}`：
  `detect` 只返回切点；`split` 按选中的切点分段（整次一个 undo）；`mark` 打标记；
- UI：片段检查器"检测场景…"→ 进度 → 结果列表（可取消勾选）→ 分段 / 打标记。

**验收矩阵**：harness ~10（合成序列：硬切 / 渐变 / 单帧闪光被抑制 / 最小间隔 / 无切点 /
空输入）；E2E `video-scene-detect` ~7（三段纯色夹具 → 2 个切点 ±1 帧；分段后 3 个片段、
总时长不变、一次 undo 还原；无切点素材回 `No scene changes`；取消采样不留后台任务）。

**风险与回退**：渐变转场检不出（写明"检硬切"）；闪光/快速运动误切 → 置信度 + 可取消
勾选；超长素材采样慢 → 进度与取消。回退 = 命令与按钮不显示，核心保留。

**依赖与顺序**：批 F 首项；Smart Cut 的 undo 组装方式可直接复用。

---

### ⑤-2 音频降噪（P2）

**现状依据（MISSING）**：v0.9.19 的音频链只有 EQ / 压缩 / 限制器
（`AudioFXSettings.swift:7-95`；`AudioDSPCore.swift:56`）；Video 侧降噪 0 命中。

**设计契约**：`AudioFXSettings.denoise: Denoise? {amount 0–1}`（Optional 兼容旧工程）；
谱减法（vDSP FFT 2048、50% 重叠；以开头 0.5 秒或最安静段估噪声谱；过减因子 2、谱底限）；
接在 EQ 之前；预设 vocal / podcast 开 0.4；桥 `audiofx {op:set}` 透传。

**验收**：harness（噪声谱估计、参数钳制）；`video-audio-fx` 扩展 +5（"正弦 + 白噪"夹具：
静音段能量下降 ≥ 6 dB，正弦段衰减 ≤ 1 dB；旁路不改动样本；旧工程无键可解）。
**风险**：音乐/非平稳噪声有"水声"伪影 → 默认关；听感交你判断。**依赖**：批 F 末尾。

---

## 六、ImagePro

### ⑥-1 自动对齐 + 堆栈合成（P1）

**用户场景**：夜景连拍、包围曝光、星空、车轨——多帧对齐后取中值降噪、取最大值出光轨、
每处取最清晰的一层做景深堆栈。

**现状依据（PARTIAL）**：EXISTS 手动对齐与分布（`ImageEditorDocument.swift:1249,1260`）、
图层多选（v0.9.10）、合并保留外效果（v0.9.15）；MISSING 自动对齐与堆栈合成
（`autoAlign|stackMode|focusStack|hdrMerge` 0 命中）。

**设计契约**：
- 纯逻辑 `LayerStackCore`：
  - `align(base, layer) -> {dx, dy, confidence}`：灰度降采样到 512×512、汉宁窗、相位相关
    （vDSP FFT）；置信度 < 0.15 → 报"无法对齐，请手动摆放"；**只做平移**，旋转/缩放/
    透视不做（界面写明）；
  - `stack(images, mode)`，`mode = mean | median | max | min | sharpest`（逐像素；
    `sharpest` 按局部梯度选层）；
- 命令 `layer {op:"stack", mode, layers:[…], align?:true}` → 结果是新图层；参与的图层
  移进隐藏组"堆栈来源"（可撤回，不是删除）；整次一个 undo；
- UI：多选图层右键"对齐并堆栈…" → 模式与是否自动对齐 → 运行。

**验收矩阵**：harness ~12（已知平移量的合成图 → 误差 ≤ 1px；纯色/重复纹理 → 低置信度；
五种模式的像素级期望；平移越界的填充）；E2E `image-stack` ~7（两层错位噪点图 → 中值
堆栈后图层 +1、来源组隐藏、一次 undo 还原；无法对齐时报错不改文档；桥回执含置信度）。

**风险与回退**：内存 = N 层 × 全尺寸 → 沿用大图护栏（>100MP 走分块）；16 位位深保留。
回退 = 右键菜单不显示，命令保留。

**已落地（2026-12-13，核心 `fea36962` + 命令 `7efeb47d`）**：`LayerStackCore`
（灰度降采样、±24px 全窗 SAD 对齐 + ±2 精扫、方差守卫拒绝纯色基准、置信度按零位移残差归一、
mean/median/max/min 逐像素模式；harness 7 项）+ 文档层 `alignAndStackSelectedLayers`
（选中层烘参数后渲染画布位图 → 对齐 → 逐像素 RGBA 合成**新图层**插在最上，原图层不动，
一次 undo）+ 命令 `layer op:"stack" {mode, align}`。验证：**image-stack E2E 8/8**
（复制基础层 → 平移 (3,-2) → 选两层 → align+median 堆栈出新层 → 一次 undo 还原）。
**实现教训**：随机纹理的 SAD 是非凸的——两段式粗搜(步长4)+精扫会漏掉真最小值，全窗步长 1
搜索（512px 约 240 万次采样）才能唯一恢复位移。**限定**：对齐只做平移（旋转/缩放不做，UI 写明）。

**依赖与顺序**：批 F，⑤-1 之后。

---

### ⑥-2 帧动画导出（P2）

**现状依据（MISSING）**：导出只有 png / jpg / tiff / heic / webp 静态图
（`ImageTransforms.swift:289-293`）；`frameAnimation|exportGIF` 0 命中。

**设计契约**：纯逻辑 `FrameAnimationCore`（帧顺序 = 图层自下而上或自上而下、每帧时长、
循环次数）；导出 GIF / APNG / WebP 动图（ImageIO 多帧 + 对应属性字典）；命令
`export {format:"gif|apng|webp", frameDuration, loop}`；对话框提示 GIF 为 256 色。
**验收**：harness ~5；E2E `image-animation` ~5（3 层 → 读回 3 帧、单帧时长与循环正确、
隐藏图层不算帧）。**依赖**：批 F 末尾。

---

## 七、办公能力

### ⑦-1 PPTX 幻灯片结构：复制 / 重排 / 删除 / 隐藏（P1）

**用户场景**：拿一份模板改新的一版——复制一页改内容、调顺序、删掉不要的页、先隐藏
备选页。现在只能追加单图页，其余都得回 PowerPoint。

**现状依据（PARTIAL）**：EXISTS 追加单图页（`PPTXImageCore.swift:156-168` 往
`<p:sldIdLst>` 追加 + `PresentationImageInsert`）、放映顺序解析（`PresentationReader.swift:75`
`slideOrder`、`PPTXSlideOrderCore.swift:5`）、v0.9.19 F10 统一的编号；MISSING
复制/重排/删除/隐藏（`reorderSlide|deleteSlide|duplicateSlide|moveSlide|hideSlide`
0 命中）。

**设计契约**：
- 纯逻辑 `PPTXSlideStructureCore`：`<p:sldIdLst>` 的重排 / 删除 / 复制（新 `id` = 最大 +1，
  `r:id` 复用或新增）、`show="0"` 隐藏 / 显示；删除时同步移除 `presentation.xml.rels`
  的关系与 `[Content_Types].xml` 的 override；
- 复制页 = 新 `slideN.xml`（内容原样）+ 新 rels（布局 / 备注母版关系原样引用，媒体关系
  共享）+ Content-Type override；**不继承备注**（开放问题 6）；
- IO 复用既有解包 / `/usr/bin/zip` 重打包 / `unzip -t`；**输出必须是新文件**；
- 桥 `POST /documents/presentation/structure {path, output, op: reorder|duplicate|delete|hide|show,
  …}`；编号一律按放映顺序（与 `/replace-image`、文字编辑一致）；
- UI：查看器侧栏缩略图右键菜单（复制 / 删除 / 隐藏 / 上移 / 下移），隐藏页半透明。
  拖拽排序不做（P2 之外）。

**验收矩阵**：harness ~14（重排 / 复制 / 删除 / 隐藏的 XML 结果、rels 与 Content-Types
同步、调过顺序的夹具 deck、空列表、越界索引）；E2E `pptx-slides` ~9（调序 → 查看器顺序
变、源文件不变、`unzip -t` 过；复制第 2 页 → 两页文字与图片一致；删除 → 页数 −1；
隐藏页在导出里跳过；重排后按新编号编辑文字落对页；拒绝覆盖源文件）；
`pptx-image*`、`pptx-slide-order` 回归不变。

**风险与回退**：节（`p14:section`）、自定义放映、跳页超链接在重排/删除后引用不更新 →
对话框写明"自定义放映与跳页链接不会自动更新"；备注母版关系缺失的 deck 复制页时如实
报错。回退 = 右键菜单不显示，桥保留。

**已落地（2026-12-13，`091802cb`+本条）**：`PPTXSlideStructureCore`（sldIdLst 解析/重排/删除/复制位/隐藏，harness 19 项）+ `PresentationSlideStructure`（IO：解包 → 动 presentation.xml + rels + [Content_Types] + 复制 slide 部件与 rels → zip → unzip -t → 读回校验；输出新文件）+ 桥 `POST /documents/presentation/structure`（1 起放映顺序，entries 带 hidden）。验证：**pptx-slides 12/12**（重排后放映顺序变化、复制后页数+1 且内容同源页、隐藏/取消隐藏、删尾页、越界拒绝、源文件字节不变、读回走 `POST /documents/presentation`）。
**E2E 首轮两处断言错误的教训**：① outline→页映射（`#` 是 deck 标题不是页，`##` 才是页）；② **改完源码必须重编译重签再跑 E2E**——首轮 7 项断言挂全在旧二进制（切片 bug 未修复的版本）上，白耗一轮排查。
**已落地（部分，2026-12-13，未完成——E2E 未通，不登记定向区）**：
`PPTXSlideStructureCore`（sldIdLst 解析/重排/删除/复制位/隐藏，harness 19 项全过）+
`PresentationSlideStructure`（IO：解包 → 动 presentation.xml + rels + [Content_Types] +
复制 slide 部件与 rels → zip → unzip -t → 读回校验；输出新文件）+ 桥
`POST /documents/presentation/structure`（op=reorder|duplicate|delete|hide|show，1 起放映顺序，
响应带 entries[path/hidden]）。**未完成（E2E 7/12，未登记定向区）**：进一步排查已缩小范围——
导出 deck 本身是干净的 3 页（rId2/3/4→slide1/2/3，dump 证实），坏的是 IO 层的
`relativeFiles`/`nextSlidePath`：复制页被命名成了 **slide1.xml**（覆盖原页、entries 出现两个
slide1），delete 的最终 entries 也因此出现 `?`。下一轮：修 `relativeFiles` 的枚举（疑似
`work` 目录符号链接根比较在结构路径上失效）→ 用 dump 的 deck 复测 duplicate/hide/delete →
读回改走 `POST /documents/presentation`（已改）→ E2E 全绿后登记 `pptx-slides`。
（读回通道与 outline 断言已在 E2E 里修正：读走 `/documents/presentation` 的 markdown，
outline 用 `# deck title + ## slides`。）
**依赖与顺序**：批 E 首项。

---

### ⑦-2 PDF 安全收尾：真涂黑 / 水印 / 打开密码（P1）

**用户场景**：对外发合同、账单、证件复印件之前，把身份证号、卡号、住址涂掉——现在只能
画个黑框盖住，复制文字照样拿得到。给草稿打"机密 / 草稿"水印。给含隐私的 PDF 设打开密码。

**现状依据（MISSING）**：工作台只有解锁、flatten、可搜索副本、表单、批注、页操作
（桥 `/pdf/form|annotations|flatten|ocr-searchable`，`AutomationServer.swift:618-623`）；
`kCGPDFContextOwnerPassword|kCGPDFContextUserPassword|PDFPassword` 0 命中；
`redact|watermark` 的命中全是图片水印与日志脱敏。

**设计契约**：
- **涂黑** `PDFRedactCore`（纯逻辑：区域合并 / 越界 / 空选拒绝 / 输出名）——
  实现 = **被涂的页整页栅格化**（复用 `flattenAnnotations` 的路径，先修 H5 的旋转），
  涂黑区域填黑；对话框如实说明"这一页的文字将不再能选中/搜索"；导出后用
  `PDFTextExtractor` 复核涂黑区域内零文字（E2E 断言）；
- **水印** `PDFWatermarkCore`：平铺文字（内容 / 透明度 / 角度 / 字号 / 仅指定页），
  `CGPDFContext` 逐页重绘进内容流，保留页数与旋转；批注外观随页绘出；
- **打开密码** `PDFEncryptCore`：`PDFDocumentWriteOption.ownerPasswordOption /
  userPasswordOption`；拒绝条件复用 `formFlattenRefusal` 的思路（已加密 / 锁定 / 带签名域）；
  输出新文件；**密码只经请求体与输入框，不进日志、会话、动作账本**（与密码导出同口径）；
- UI：批注工具加"涂黑"；页操作菜单加"水印…"、"设置打开密码…"；
- 桥 `POST /pdf/redact|watermark|encrypt`：`encrypt` 要求完全访问 + 二次确认，回执不含密码。

**验收矩阵**：harness ~12；E2E `pdf-security` ~9（含敏感串的夹具：涂黑后 PDFKit 搜索
与 `pdftotext` 零命中；未涂页文字仍可搜索；水印后页数 / 旋转不变、逐页像素采样有水印；
加密后无密码打不开、有密码可开；拒绝覆盖源文件；拒绝给带签名的文档加密；回执与日志
不含密码）。

**风险与回退**：栅格化页体积增大（2×）→ 涂黑页可选 150 / 300 dpi；该页的链接与书签
丢失（如实说明）；加密强度由 PDFKit 决定，文档写"PDFKit 标准加密"不宣称 AES-256。
回退 = 三个入口不显示，核心与桥保留。

**已落地（2026-12-13）**：`PDFSecurityCore`（纯逻辑进 harness 8 项：涂黑区域校验/合并、
水印平铺几何、输出名）+ `PDFWorkbenchModel` 扩展（栅格化重建含旋转修正；涂黑填黑、
水印平铺文字、加密走 `PDFDocumentWriteOption`）+ 桥 `POST /pdf/redact|watermark|encrypt`
（拒绝覆盖源、已加密/锁定/带签名域复用 formFlattenRefusal；密码不进日志/回执）。
验证：`pdf-security` **15/15**（涂黑页文字真没了、越界拒绝、源不变、水印页数保持、
缺 confirm 拒绝、加密后无密码读不到正文、源文件仍可打开）。**限定**：涂黑页整页栅格化
（该页文字全部不可搜索——规划稿已拍板接受）；查看器按钮入口（页操作菜单）下一轮补。
**依赖与顺序**：批 E 第二项；H5 先行。

---

### ⑦-3 Markdown 工作台：查找替换 + 字数（P2）

**现状依据（MISSING）**：编辑器是裸 `TextEditor`（`Browsing/MarkdownDocumentView.swift:232`），
`find|replace|wordCount` 0 命中；浏览器有跨标签查找与拼写检查。

**设计契约**：纯逻辑 `MarkdownEditCore`（查找：大小写 / 全词；替换：全部 / 逐个；
`TextStats`：CJK 按字、拉丁按词、字符、行数）；⌘F 浮条复用 FindBar 样式；"全部替换"
是一个 undo 组；状态栏"字数 · 字符 · 行"。桥 `POST /markdown/find|replace|stats`。

**验收**：harness ~10；`markdown` 定向区扩展 +6。

**已落地（2026-12-13，`56959c5a`）**：`MarkdownEditCore`（Foundation-only，harness 10 项：
大小写/整词查找带行号、全部替换、CJK 按字 + 拉丁按词的字数统计）+ 桥 `POST /markdown/find|
replace|stats`（replace 走 MarkdownDocumentIO 保留 .bak）。三端点在封闭实例上实测通过
（find 2 命中带行号 / replace 报计数并存 .bak / stats 字数·字符·行）。**限定**：⌘F 浮条与
状态栏字数计 UI 本版没接（核心与桥已发），顺延 v0.9.21 ⑦-1c。发版后发现核心里一处偏移
错位（含 `İ` 的正文上 `/markdown/replace` 越界崩溃），已修、随 v0.9.21 发——见文末验收记录。

**依赖**：H2 之后（渲染保真先修）。

---

## 可选轨道

### ⑩ DPP（本版 1 项并入 ③-1；另有 P2 小项）

**盘点（2026-12-12）**：协议标识 `desire/1`、适配包 `desire/adapter-1`、ops 契约 `ops/1`；
v0.9.19 ⑩ 修了两处正确性缺陷并把工具链对齐（schema 覆盖、步骤/档案单一来源、三份 SDK
字节一致）。状态文档里还没勾的只有两项：
- ⬜ 跨源 iframe 穿透 → **随 ③-1 关闭**（通用工具的 `frame` 参数）；`>>>` 的跨源段不做；
- ⬜ forms profile 字段语义标注（`data-dpp-field` 的 type=email/tel/date 提示）→
  **P2 小项**：`dpp-forms` 扩展 +4（提取结果带 `type`，填写时按类型校验）。
- ⏳ 规范与 Schema 公开托管：线上已到 0.9.18，发版后部署 0.9.19 / 0.9.20（用户执行）。

**不改协议**：不新增字段语义、不升版本号。

### ⑪ Website（发版日清单）

- 发版日清单：版本号、下载链接、SHASUMS、What's New 截图、FAQ JSON-LD、sitemap、
  dpp spec / gallery、`llms.txt`（`release.sh` 的版本同步断言已覆盖其中四处）；
- 线上：`desire.mankong.icu` 现为 0.9.18，v0.9.19 发版后需部署一次（用户执行）。

### ⑫ desire-tools（Rust，本版 1 个）

- **三个纯格式提取器**（上版 ⑫ 被裁、顺延）：字幕（SRT / VTT / ASS → 带时间戳文本）、
  Jupyter Notebook（`ipynb` → 单元格 Markdown + 代码 + 文本输出）、iCalendar / vCard
  （`ics` / `vcf` → 事件与联系人字段）。证据：分发表 `crates/ext/extract/src/lib.rs:79-105`
  没有这些扩展名，`unsupported document type` 的提示清单里也没有；不引新依赖。
- 随交：单元测试、`sidecar` 夹具（+9）、Swift 侧 `document` 工具描述的扩展名清单、
  Agent 附件分类（`AttachmentCore`）认这些扩展名。
- 硬规矩：Rust 推送后扫 `gh run list`；clippy 只在 CI 跑。容量不足：整轨顺延并记录。

---

## 贯穿：可靠性与可发现性

### ⑧-1 v0.9.19 验收欠账与修复批（读码确认，不占配额）

| # | 修什么 | 证据 | 验收 |
|---|---|---|---|
| **H0** | 补齐 v0.9.19 规划了却没交付的验收：agent-eval E77（附件正文进请求）、E78（钉选/删档案回落/清除）、E22 增"无备用档案仍得到语义摘要"、定向区 `model-pin`；**评估实例语言钉**（`launch-hermetic.sh --lang en` → `-AppleLanguages`），E18 断言去掉语言依赖 | `tests/agent-eval.py`（原最后 E76）；`tests/targeted.json` 无 `model-pin`；E18 在 zh-Hans 实例上 188/190（§0.8） | **已落地 `2b2d552e`**：E77 生成带 `SERIAL-731942` 的 PDF 走 `/agent/send` 附件，夹具在整份请求体里找它（只可能来自 `<attachment>` 块）；E78 用 `POST /agent/roster {action:bind-model}` 钉临时档案 → 请求 `model=fake-pin` → 删档案回落 `fake-1` → 清除仍 `fake-1`；E22 在"无备用/旁路档案"前置成立时断言会话文件里有模型生成的语义摘要（夹具压缩器分支回 `EVALSUMMARY`）；`model-pin` 定向区 7/7（bind 回执、`/model` 回读、落盘只在当前会话、删档案回落、清除）；E18 计数断言改 `\d+ (article\(s\)|篇文章)`、夹具接受中英文退订回执，zh-Hans 实例 47/47；`--lang en` 实测让回执变英文。harness 6754/0，评估登记 72 项 0 问题。**桥的钉选入口实为 `POST /agent/roster`**，v0.9.19 规划稿承诺的 `/agent/conversations/model` 不存在也不新增（钉选是会话自己的状态） |
| H1 | Markdown 转 Word：Markdown 源一律走真渲染器（`MarkdownPreviewHTML.document`），只有纯文本走行级转换 | `DocumentText.swift:42-85` | `markdown` E2E：`**粗体**`/链接/列表导出的 docx 再读回无标记字符 **已落地 `b82cf93e`**：`DocumentText.looksLikeMarkdown`（标题/列表/引用/表格/围栏/粗体/链接），纯文本保留行级路径且连续 `- ` 条目并进同一个 `<ul>`；`markdown-workspace-e2e` 新增“无表格 Markdown → docx 回读无 `**`/`](`”，18/18 | |
| H2 | `MarkdownHTMLCore`：按缩进深度建嵌套列表；相邻文本行合并成段（列表/标题/两个空格结尾除外） | `MarkdownHTMLCore.swift:14,52-62,107` | harness ~8；`markdown` E2E 回归（聊天面板是另一套渲染器，不动） **已落地 `b82cf93e`**：`listItem`（缩进/2 为层）+ `renderListItems` 递归（同层 ul↔ol 切换分开列表）；相邻文本行合并成段，遇空行/标题/列表/引用/表格/围栏/分隔线打断。harness 6761/0（新增 7 项） | |
| H3 | PDF 表单行稳定 id：页号 + 字段名 + 页内序号 | `PDFWorkbenchModel.swift:159-160,174` | harness/E2E：连续两次 `formFields()` 的 id 序列相同；打字手感请你确认 **已落地 `bfa8c21e`**：id = `p<页>-w<页内序号>-<字段名>`，桥 `GET /pdf/form` 每行带 `id`；`pdf-form-controls` 断言两次读取 id 相同（24/24）。打字手感请你随手确认一次 | |
| H4 | PDF 单选：按字段名分组导出"选中项的状态名"（未选中导出空串）；批量填充只置匹配状态名的那一个 | `PDFWorkbenchModel.swift:228-263,268-274` | `pdf-form-controls` 扩展：三选一夹具导出 `{"opt":"B"}` **已落地 `bfa8c21e`**：`formValues()` 单选取选中项状态名（顺手修掉 `buttonWidgetStateString` 非 Optional 的警告），`GET /pdf/form` 新增 `values` 导出视图；断言 `size == Small` 且导出值可原样批量填回 | |
| H5 | PDF flatten：旋转 90/270 的页按旋转后的宽高输出 | `PDFWorkbenchModel.swift:508-525` | `pdf-form-flatten` 扩展：旋转页 flatten 后页宽高交换 **已落地 `bfa8c21e`**：按显示方向算缩略图尺寸、烘出页 rotation=0；夹具工具加 `--wide/--rotate90/--geometry`；`pdf-form-flatten` 19/19（宽高比一致 + rotation=0） | |
| H6（P2） | 外部命令无超时 `waitUntilExit()` 31 处逐个判断：会卡住主流程的换 `ProcessTimeout.run`，确在后台且有终止处理的保留并注释 | 22 个文件（S9） | harness 不变；`sidecar`、文档类定向回归 |
| **H7（P0）** | 发版闸门留痕：新增 `scripts/release-gates.sh` 跑 190 / agent-eval / Release 冒烟 / perf-probe 并写 `tests/.release-gates-<版本>.json`（逐项结果 + 产物指纹）；`release.sh` 调度前要求回执存在且产物指纹匹配，否则 die | `scripts/release.sh:115,164,173` | 自测：无回执时 `release.sh` 在调度前退出 **已落地 `b6edc5f9`**：`scripts/release-gates.sh`（Debug 增量重编 + adhoc 重签 → harness / 190 / agent-eval（`--lang en`）/ Release 增量构建 / Release 冒烟 / perf-probe，逐项日志 + 回执，`--allow-not-run perf --reason` 记 not_run）；`scripts/check-gate-receipt.py` 被 `release.sh` 在版本号 bump 前调用（要求 harness/190/agentEval/releaseBuild/smoke 全 passed、perf passed 或 not_run+原因、回执 commit 是 HEAD 祖先且其后无 code/test/tool/script 变更）。自测：无回执/缺闸门/not_run 无原因/过期回执四路全部拒绝，全过回执放行；`--only harness` 实跑回执入盘。**2026-12-13 口径修订**（用户决定，见 §0.2 后的实测记录 ④）：默认闸门只剩 Release 构建 + Release 冒烟，`check-gate-receipt.py` 只强制这两项（按需闸门跑了就红着不能发）；`--resume` 继承已绿格；perf 与 TCC 预检移出自动路径。 |

### ⑧-2 v0.9.19 交付面的读码复核

批 A 实施时对 v0.9.19 的九个交付面各读一遍关键路径（附件 → 请求装配、模型钉选解析、
摘要路由、事件触发、页面撤销账本、高亮锚点、音频链缓存、滤镜栈兼容、XLSX 结构写回、
文档图片替换），新发现的缺陷按 H 编号追加到上表并写明证据；没有就写"复核无新增"。

### ⑨ 可发现性

- 顺带小修（②-1 落地时）：`/model` 回执的英文源串里夹着中文（`Pin with /model <名称>，clear with /model default.`）——
  英文用户会看到中英混排；改源串时同步三语。
- 新工具（`listFrames`、`proposePlan`）进 `toolDefs` 生成的提示词索引与 `desire://capabilities`；
  新参数（`frame`）写进受影响工具的描述；桥 `ep(...)` 同步；
- 新 UI（计划卡、帧相关回执、PPTX 右键菜单、PDF 涂黑/水印/密码、Markdown 查找条、
  场景检测面板、堆栈对话框、feed 触发类型）三语 + AX 标签；
- What's New ≥3 条；CHANGELOG 随条目提交（`scripts/changelog.py add`）；
- `tests/targeted.json` 登记新定向区，`check-targeted.py` 通过；
- agent-eval 新增 E79–E81 并补 E77/E78，过 `check-eval-registry.py`；
- 文档：`docs/VERSION-PLANNING.md` §4.2 的过期数字（harness 6728 → 实际值）一并更正。

### 性能预算

- 启动预算 ≤700ms 不变：本版不在启动路径加活（feed 上报挂在既有 `FeedFetcher` 定时器后）；
- ③-1：帧登记只在探针上报时写；`listFrames` 按需，不轮询；
- ⑤-1：采样在后台、缓冲有界（64×36 灰度 × 帧）、可取消；
- ⑥-1：FFT 只在 512×512 上做；全尺寸逐像素合并走分块（>100MP）；
- ⑦-2：栅格化只发生在用户显式导出时。

---

## 统一验证矩阵

| 层 | 入口 | 覆盖 |
|---|---|---|
| harness | `bash tests/run.sh` | 恢复策略新分支、弹窗策略、计划模式分类表与状态机、帧登记表、feed 触发上下文与节流、场景检测、降噪参数、堆栈对齐与模式、帧动画、幻灯片结构、涂黑/水印/加密的纯逻辑、Markdown 渲染与编辑、表单行身份、工具分类完整性 |
| 定向 E2E | `bash tests/run-targeted.sh <area…>` | tab-restore-safety、popup-block、plan-mode、session-cwd、iframe-tools、task-triggers、video-scene-detect、video-audio-fx、image-stack、image-animation、pptx-slides、pdf-security、pdf-form-controls、pdf-form-flatten、markdown、model-pin、dpp-forms、sidecar |
| agent-eval | `python3 tests/agent-eval.py`（封闭实例） | 既有 + 补交 E77/E78 + E22 扩展 + 新增 E79–E81。**实测 220/220**（2026-12-13，`10525193` 修掉 E21 之后） |
| 190 | 本版改浏览器/Agent 运行路径 → 发版前跑**一次**（`scripts/release-gates.sh`） | 目标全过；环境失败单列。**实测 191/191 ×4**（2026-12-13，同一份应用代码；此后唯一的产品改动是 `6c63c9b6`「封闭实例不弹授权窗」，按改动面只定向跑了 MUSCLE3/4：通过，MUSCLE4 未授权自动跳过；MUSCLE12 借到前台的真实路径本轮未跑） |
| Release 冒烟 | `python3 tests/release-smoke.py` | 新端点/字段。**实测 48/48**（2026-12-13，Release 产物、后台封闭实例，回执 `63344b2a`） |
| Release clean | `xcodebuild -configuration Release clean build` | 零警告（云端双架构同样强制）。本地 Release 构建：首跑抓到 1 条 Release-only 警告（实测记录 ⑥，`e8e6c844` 修），修后零警告（回执 `63344b2a`） |
| perf | `python3 tests/perf-probe.py` | 7/7。**手动项**（要把实例拉到前台），本版未跑，不进自动路径、不算发版前提 |
| 本地化 / What's New | `check-localization-coverage.py`、`check-whatsnew.py --require 0.9.20` | 三语、无死键；≥3 条。**实测**：6945 键三语齐全、无死键（2026-12-13）；What's New 0.9.20 九条已入闸 |
| 结构 | `check-routes.py` / `check-conventions.py` / `check-targeted.py` / `check-eval-registry.py` | 路由/约定/登记 |
| DPP（可选轨） | `tools/dpp_consistency.py` + `dpp-*` 定向区 | 一致性不倒退 |
| Rust（可选） | `cargo fmt --check` + `clippy -D warnings` + crate 测试 | 全过；推送后 CI 绿 |

**Debug 与 Release 的结论分开写**：E2E/桥探针/190 跑的是 Debug，只证明应用行为；
Release 的零警告与性能另跑一次。

**发版闸门的执行纪律（H7）**：上表每一项在调度云端**之前**跑完并写回执；跑不了的
（需要你在场的 perf-probe、锁屏下的前台用例）在回执里标 `not_run` 并写原因，发版记录
照抄——不再出现"调度了才发现没跑"。

---

## 批次与依赖

1. **批 A（欠账与修复）**：H0 验收欠账 → H3/H4/H5（PDF 三处小修）→ H2 → H1 → H7 闸门留痕
   → ①-1 spike 与收尾 → ⑧-2 读码复核。
2. **批 B（旗舰）**：③-1 跨源 iframe 工具。
3. **批 C（Agent）**：②-1 计划模式 →（P2）②-2 会话工作目录。
4. **批 D（替人干活）**：④-1 feed 触发。
5. **批 E（办公）**：⑦-1 PPTX 结构 → ⑦-2 PDF 安全 →（P2）⑦-3 Markdown 工作台。
6. **批 F（编辑器）**：⑤-1 场景检测 → ⑥-1 堆栈 →（P2）⑤-2 降噪 → ⑥-2 帧动画。
7. **批 G（贯穿与轨道）**：H6 超时收口 →（P2）①-2 弹窗 → ⑩ forms 类型提示 → ⑫ Rust
   提取器 → ⑨ 可发现性 → 本地化 → What's New。
8. **发版**：`scripts/release-gates.sh` → main 合并 → `release.sh 0.9.20` → 云端双架构 →
   tag/资产核对 → 文档回填。

每批独立提交、独立构建；开发期只跑与改动面相关的定向检查 + harness。

---

## 发版闸门（按 v0.9.19 口径 + H7）

- `bash tests/run.sh` 全过（当前 6754 项，按新增回填）；
- `scripts/release-gates.sh`：190 全量（改了浏览器/Agent 运行路径 → 跑一次；环境失败单列）、
  agent-eval（补交 + 新增）、Release 冒烟、perf-probe，逐项写回执；
- Release clean 零警告（本地 `CODE_SIGNING_ALLOWED=NO` + 自签合并 entitlements；云端强制）；
- 本地化 / What's New（`--require 0.9.20`）/ 结构检查；
- 可选轨：DPP 一致性检查、Website 清单与线上版本核对、Rust fmt/clippy/test + CI；
- `release.sh` 校验回执后调度；发版后回填 `docs/ROADMAP.md` + 本稿状态段 + tag/资产/SHA。

---

## 附：版本验收记录（发版后回填，2026-12-13）

- **分支/提交**：`feat/v0.9.20`（规划稿 `9394a34b` / `f9943b0d`，实施提交见各节「已落地」）；
  合入 main 后发版。
- **发版提交/构建号**：main `5bf569e4`，构建 **661**（闸门回执 `63344b2a`）。
- **云端 run**：`49081624979`，四作业全绿（Rust 质量闸 / Build x86_64 / Build arm64 /
  Create tag and publish），07:24:30Z → 08:44:31Z，80 分钟；`xcode-27` / Xcode 27.1。
- **tag/资产/SHA-256**：tag `v0.9.20` → `5bf569e4`（云端在双架构全绿后创建）。资产 6 个：
  `Desire-v0.9.20-macos-arm64.zip` 66,588,414 B（`9ebd6433…563d`）、`…-x86_64.zip`
  69,516,595 B（`f36e56cb…4aaa`）、两个 v0.9.19→v0.9.20 增量包（6,788,134 B / 7,633,243 B）、
  `SHASUMS256.txt`、`rollout.json`（v0.9.20，100%）。本地复核：`shasum -a 256 -c` 4/4 OK、
  `unzip -t` 4/4 无错；arm64 包的 `Info.plist` = 0.9.20 / 661 / `me.siwi.Desire` / 最低 26.5，
  二进制仅 arm64；签名 = 本地证书 `Desire Local Signing`（无 TeamIdentifier，安装说明的
  `xattr -cr` 步骤照旧）；`ditto -x -k` 解包后 `codesign --verify --deep --strict` 通过。
- **harness**：6846/0（`release.sh` 内）；Rust 113 项测试通过（fmt / clippy 在云端）。
- **agent-eval / 定向 E2E**：agent-eval **220/220**（含补交的 E77 / E78，及 E79 计划模式、
  E80 iframe、E81 feed 触发）。定向区在各项落地时各跑一次：`iframe-tools` 19/19、
  `tab-restore-forward` 16/16、`image-stack` 8/8、`pptx-slides` 12/12，另跑过
  `pdf-security`、`pdf-form-create`、`pdf-form-flatten`、`session-cwd`、`task-triggers`、
  `model-pin`、`taint`、`markdown`。
- **190 / 冒烟 / perf**：190 全量 **191/191**（同一份代码上跑了 4 次，都是环境复测，不是
  回归）；冒烟 **48/48**（回执 passed）；perf 在回执里是 `not_run`（当时按"要前台"处理），
  发版前同日另跑了一次后台 perf-probe **7/7**（首窗 338 / 300 / 250 ms，三次）。
  **发布包冒烟**：发版后拿 GitHub 上的 arm64 包（CI 的 Xcode 27.1 编译）在封闭实例上跑
  `release-smoke.py`，**48/48**。
- **clean build**：云端双架构 clean 构建零警告（本地闸门是增量 Release 零警告）。
- **spike**：本版没有做 spike（①-2 默认弹窗拦截整项顺延，spike 一并顺延）。
- **未跑项与原因**：无——190 / agent-eval / perf 是按需闸门，本版都跑过（见上）。
- **裁剪项与原因**（容量，不是缺陷）：①-2 默认拦截无手势弹窗、⑤-2 音频降噪、⑥-2 帧动画
  导出、⑦-1 的查看器入口（复制 / 重排 / 删除 / 隐藏的右键菜单；核心 + 桥已发）、⑦-3 的
  ⌘F 浮条与状态栏字数（核心 + 桥已发）、⑩ forms 字段类型提示、⑫ Rust 三个提取器、H6
  外部命令超时收口——全部顺延 **v0.9.21**。
- **发版后发现的缺陷**：`POST /markdown/replace` 在正文含 `İ` 这类小写后长度会变的字符、
  且其后还有匹配时抛 `NSRangeException`（`try?` 接不住）——查找在 `lowercased()` 副本上扫，
  偏移落回原文越界。已修（改为在原文上做大小写不敏感扫描，harness 2 条回归），随 v0.9.21 发。
- **打包备注（本版不修）**：zip 里带一条 AppleDouble 旁路（`BGEZh.mlmodelc/._metadata.json`，
  CI 生成的 `metadata.json` 自带扩展属性）。用 Finder 或 `ditto -x -k` 解压无影响；命令行
  `unzip` 会把它落成实体文件，`codesign --verify` 随之报封印 invalid（未签名构建不触发
  Gatekeeper 校验，照安装说明 `xattr -cr` 后可正常打开）。要去掉得在云端打包前清扩展属性。

---

## 附：已核实的候补池（本版不做，下一版从这里取）

> 每条都在 2026-12-12 grep + 读码核实过状态；取用时仍要重新核对行号。

| 候选 | 状态 | 证据 | 量级 |
|---|---|---|---|
| DOCX run 级格式（单独加粗一个词） | MISSING | `boldRun\|toggleBold\|runFormat` 0 命中；段落级编辑把整段并进第一个 run（v0.9.19 F11 把含链接/脚注的段落判为只读） | M |
| PPTX 导出带图片（PDF / HTML） | MISSING | `slideImage\|renderSlide\|pptxToPDF` 0 命中；导出只有文字大纲 | M |
| PDF 压缩 / 对比 | MISSING | `comparePDF\|PDFCompare\|compressPDF` 0 命中 | M |
| PDF 内容流级涂黑 | MISSING | 涂黑区域删文字而不栅格化整页 | L–XL |
| XLSX 条件格式 | MISSING | `conditionalFormatting\|dataBar\|colorScale\|iconSet` 0 命中 | M–L |
| 白板画布（形状 / 连线 / 手绘 / 坐标） | MISSING | `Whiteboard/WhiteboardSpec.swift:6-8`（块是有序列表，无坐标）、`:138-172`（移动/删除/插入/改内容） | XL |
| 工作流步骤编辑器 | MISSING | `WorkflowStepEditor\|editStep\|reorderStep` 0 命中；`Workflows/WorkflowStore.swift:23-182` 只有录制、模板、重命名/开关/删除，没有步骤编辑 | M |
| 消息引用（引用某条消息再问） | MISSING | `quotedMessage\|quoteMessage` 0 命中 | S–M |
| 应用内 eval 运行器 | MISSING | 只有导出夹具：`AutomationServer.swift:576-578,4089` | M |
| 内置工具总开关（按工具禁用） | PARTIAL | MCP 逐服务器有 `disabledTools`（`MCP/MCPServer.swift:25`）；内置工具无 | S–M |
| 剪贴板触发 | MISSING | `clipboardTrigger\|onClipboard\|pasteboardWatcher` 0 命中 | M |
| 视频防抖 | MISSING | `stabiliz` 0 命中 | L |
| 视频嵌套序列 | MISSING | `nestedSequence\|compoundClip` 0 命中 | L–XL |
| 内容识别填充 | MISSING | `contentAware\|generativeFill` 0 命中（修复/仿制图章已有） | M–L |
| DoH 直连加固 | PARTIAL | 代理层 DoH；直连走系统 DNS | M |
| 指纹防护 | MISSING | `fingerprintProtect\|canvasNoise\|webglVendor` 0 命中 | L（风险高） |
| 扩展商店 / 完整 MV3 worker | PARTIAL | 本地导入 + 目录；v0.9.17/18/19 补了 commands、事件唤醒、回调风格 | L |
