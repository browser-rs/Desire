# v0.9.4 规划稿（2026-12-08）—— 把"看得见"变成"改得动"：数据可救回 · 页面可改写 · 专业面板会读数

> **状态（2026-12-08）**：**已发版**（提交 `8882c98c` / 构建 **645** / tag **`v0.9.4`**；
> 云端 run [48083993540](https://github.com/browser-rs/Desire/actions/runs/48083993540)
> 四作业全绿，arm64 **27m37s** / x86_64 **52m27s** / 发布 job **3m39s**，合计
> **56m10s**）。**真实差量**：v0.9.3→v0.9.4 arm64 **7.17MB** / x86_64 **7.92MB**
> （全量 62.3 / 64.9MB），四个 zip 的 SHA-256 与 SHASUMS256.txt/远端 digest 一致。
> **12 项主交付全部落地**（⑥-2 未裁剪）、可选轨道 ⑩/⑫ 完成；发版前按用户反馈补了
> 悬浮球全览布局/强调色和 VideoPro 全屏 + 可折叠工具侧栏（提交 `4ad7463e` /
> `87fbbc8d`）。190 在 UI 修复前连续两次 **191/191、03:31**；发版前 UI 改动按用户
> 明确要求只做构建与截图走查，未再重跑全量（细节见文末「实施记录」）。
> 基线：v0.9.3 发版提交 `17ca2d8d`（构建 644，tag 由云端 run 48035023729 全绿后创建）。
> **主题分布**：①2 ②2 ③1 ④1 ⑤2 ⑥2 ⑦2 = **12 项**，另加贯穿 1 项（合计 13）；可选轨道
> ⑩DPP 1 项、⑫desire-tools 1 项、⑪Website 发版日页（见轨道章）。
> **核实先于规划**：2026-12-08 三路只读审计 + 逐条 grep。**已剔除**：地址栏候选
> 下拉（已实现：`AddressSuggestionsView` 挂在 `SelectedTabContent.swift:753`，
> 键盘选择在 `Toolbar.swift:500-551`）、DPP 适配器更新检查（0.9.3 已做）、
> odt/epub 提取（0.9.3 已做，`crates/ext/extract/src/lib.rs:234,291`）。
> **不做**：生成式图像/视频模型（延续拍板）、passkey（Apple 账号未续费）、
> MCP server 工具面补齐、Remote/iOS 新能力、插件商店、新增同步域（服务端白名单）、
> mission 模式、多机位/调音台、PSD 写出、CMYK/浮点、钢笔工具、智能对象
> （后四项需要重新拍板，不在本版）。

## 0. 主题地图与范围守卫

| 主题 | 本版条目 | 优先级 | 规模 | 旗舰 | 可裁剪 |
|---|---|---|---|---|---|
| ① 浏览器基础 | 1. Site Data 按档案/容器/网页应用管理；2. 分屏配对跨重启 | P1 / P2 | M / S | — | 2 |
| ② Agent 基础 | 1. 会话回收站（30 天）；2. crew 账本与中断续跑 | P1 / P1 | M / L | — | — |
| ③ 融合 | 1. 就地改写选区（AI 改文案，带撤销） | P1 | L | ★ | — |
| ④ 替人干活 | 1. 作业面板搜索 / 批量取消 / 暂停恢复 | P1 | M | — | — |
| ⑤ VideoPro | 1. 调色示波器（直方图/分量/矢量）；2. 字幕样式导出（SRT/VTT/ASS） | P1 / P2 | M / S-M | — | 2 |
| ⑥ ImagePro | 1. 裁剪拉直角度；2. 路径文字（椭圆/圆角矩形） | P1 / P2 | S-M / M | — | 2 |
| ⑦ 办公 | 1. docx 段落/单元格纯文本编辑；2. 编辑表内公式保留 | P1 / P1 | M / M | ★ | — |
| ⑧ 可靠性 | 190 全量墙钟 ≤10 分钟（第四次承接） | P1 | M | — | — |

**必做**：②-1、③-1、④-1、⑦-1、⑦-2、⑧、⑤-1、⑥-1。
**可裁剪（容量不足按序砍）**：⑥-2 → ⑤-2 → ①-2 → ②-2（②-2 若砍，写回"不做续跑"）。
**不做**：见上；另明确 **PDF 签名/扁平化、PPTX 就地编辑、关键帧曲线编辑器、
VideoPro 帧→ImagePro 交棒** 本版不进（证据充分，进候补池）。

### 已拍板（2026-12-08 用户：按建议执行）

1. **办公优先级**：docx 纯文本编辑 + 编辑表公式保留；PDF 签名/扁平化与 PPTX
   编辑进候补池，不换。
2. **就地改写安全边界**：首版只对 `contenteditable` / 文本型 `textarea/input`
   生效；表单、密码/支付/验证码、`contenteditable=false`、跨域 iframe 一律拒绝。
3. **会话回收站**：保留 **30 天**，启动时清理过期项；回收站内可随时永久删除。
4. **ImagePro 路径文字**：进本版（P2、可裁剪；容量不足时第一个砍）。
5. **DPP 可选轨道**：一致性 CI + 静态适配器画廊（S）优先；Studio 表单构建器
   留候补。
6. **墙钟闸门**：190 ≤10 分钟继续作为硬发版门，连续两次 191/191。

### 沿用拍板

- 生成式图像/视频不做；沙盒保持关闭；发版 runner 固定 xcode-27/Xcode 27.1；
  CHANGELOG 只用脚本写；清理测试数据只按脚本自己记的 id。

## 一、浏览器基础能力

### 1. Site Data 按档案 / 容器 / 网页应用管理（P1）

**用户场景**：用户有 Work/Personal 档案、多个容器和网页应用。打开隐私设置的
"网站数据"，只想清掉 Work 档案里某站的 Cookie，却看到（并清掉）默认档案的数据；
锁图标里的"清除本站数据"同样打错 store。

**现状依据**：`SiteDataManager` 的读取辅助已接受任意 store
（`SiteDataManager.swift:16,33`），但 `removeAll(forHost:)` 写死
`WKWebsiteDataStore.default()`（`:60-62`）；设置页调用不带 store、加载也是
`.default()`（`PrivacySettingsSection.swift:461-476`）；锁图标的站控面板同样走
默认 store（`SiteControlsView.swift:381`）。档案/容器/网页应用各有独立 store
（`ProfileStore.swift:94-101`、`ContainerStore.swift:33-36`、`WebAppStore.swift:49-52`）。

**设计契约**
- `SiteDataScope`：`default` / `profile(id)` / `container(id)` / `webApp(id)`；
  `SiteDataManager` 增加 `records(scope:)`、`remove(host:scope:types:)`，内部只
  解析一次 store；保留现有默认参数签名给旧调用方。
- 设置页加 scope 选择器（默认 Default；选项来自 ProfileStore/ContainerStore/
  网页应用列表），选择持久化到本窗口（不进全局偏好）。删除按钮文案标明目标
  scope（"清除 Work 档案的 example.com 数据"）。
- 锁图标站控：由当前标签的档案/容器推导 scope；网页应用窗用应用 store。
- 桥：`GET /sitedata?scope=…`、`POST /sitedata/remove {host|scope}`（只读/清理
  各一条），E2E 不碰 UI。

**实现拆解**：① 纯逻辑 `SiteDataScope.resolve(tab)`（可进 harness，用 id 而非
对象）；② SiteDataManager 泛化；③ 设置页 picker + 空状态/计数；④ 站控接线；
⑤ 桥端点 + 文档。

**验收矩阵**

| 层 | 断言 |
|---|---|
| harness | scope 解析：默认/档案/容器/网页应用；无 store id 回落 default |
| E2E | 在 Work 档案种 cookie → 默认 scope 列表不含它 → Work scope 可见 → 只清 Work 后默认档案 cookie 仍在 |
| 回归 | 默认档案的现有清理路径逐字节不变；网页应用窗站控命中应用 store |

**风险**：网页应用 store 的标识若不稳定，准备"按应用名解析"的兜底；档案删除后
scope 回落 Default 并在 UI 明示。**依赖**：无。

### 2. 分屏配对跨重启（P2 · 可裁剪）

**用户场景**：把资料页 A 与正文页 B 分屏对照，退出再开，两个标签都回来了，
但配对没了，需要重新拖一次。

**现状依据**：`splitPartnerID` 只是运行时的 `@Published`（`TabManager.swift:375`）；
切换分屏时已经调用 `persistSession()`（`:1023-1032`），但 `SavedTab`
（`:1217-1240`）与 `SavedSession`（`:1255-1259`）都没有配对字段，写盘只写
tabID/url/pinned/sessionState/containerID（`:1395-1402`），恢复路径从不赋值
`splitPartnerID`（`:1126-1178`）。

**设计契约**
- `SavedSession.splitPartnerTabID: UUID?`（Optional，旧文件解码安全）；保存时只在
  双方都在 `tabs` 里时写入。
- 恢复：所有标签建好、选中项落定后，若两个 id 都存在且都非无痕/非内页，
  恢复配对；否则清空，不阻塞启动。
- 分屏开/关/关标签都刷新落盘（现有的 persist 调用已覆盖，补配对字段）。

**验收**：harness 编解码旧/新 session；E2E 分屏→退出→重启→配对仍在；删掉一侧
标签后重启不报错、不恢复半对。**风险**：标签 id 在恢复时的稳定性（SavedTab 用
tabID 建 Tab，已有保证）；无痕标签不持久化。

## 二、Agent 基础能力

### 1. 会话回收站（P1）

**用户场景**：清理列表时误删一段长会话（或批量删），当前立即连活档与压缩归档
一起消失，没有找回入口。

**现状依据**：`ConversationStore.delete(_ ids:)` 立刻删活档与 `.archive`
（`ConversationStore.swift:208-218`）；`Conversation` 没有删除时间字段
（`Conversation.swift:3-30`）；历史列表 UI 明示不可撤销
（`AgentHistoryListView.swift:79-90`、`AgentWindowSidebar.swift:207-213,340-347`）。

**设计契约**
- `Conversation.deletedAt: Date?`（Optional，旧文件安全）。软删除只写这个字段并
  保存，**不删**活档/归档。
- 列表、搜索、语义源、Agent `readConversation` 默认排除 `deletedAt != nil`；
  `trashed` 视图单独列出（标题/时间/消息数/归档数），支持恢复与永久删除。
- 永久删除复用现有 `delete`（活档 + 归档 + 缓存）。启动时清理超过 **30 天**的
  回收站项（只清软删且过期的；写的测试只按自己 id 断言）。
- 桥：`POST /conversations/trash {ids}`、`POST /conversations/restore {ids}`、
  `POST /conversations/purge {ids}`；现有 `/conversations/delete` 保持**永久删除**
  语义（自动化清理不受影响），UI 改调 trash。
- UI 文案从"不可撤销"改为"移入回收站，30 天内可恢复"。

**实现拆解**：① 模型字段 + 纯逻辑 `TrashPolicy.expired(now:)`（harness）；
② store 过滤/恢复/清空；③ 侧栏/历史面板回收站段；④ 桥；⑤ 三语文案。

**验收矩阵**

| 层 | 断言 |
|---|---|
| harness | 30 天边界（29/30/31 天）；旧会话无字段=正常；恢复后字段清空 |
| E2E | 删除→列表/搜索消失、回收站可见→恢复→原话与归档回读；永久删除→文件消失；过期软删在启动后消失 |
| 回归 | `/conversations/delete` 仍立即删文件；语义索引不含回收站会话 |

**风险**：软删文件仍占盘（30 天上限，可在回收站显示占用）；批量恢复与搜索缓存
需要失效；不能误删用户会话（测试只清自己创建的 id）。

### 2. Crew 账本与中断续跑（P1）

**用户场景**：多标签 crew 跑到一半崩溃/退出，重启后目标、子任务状态、报告与
token 用量全部消失，也无法继续未完成的工作。

**现状依据**：`AgentCrewStore` 是内存单例（`AgentCrewStore.swift:14-18`），
`Crew`/`WorkerTask` 非 Codable（`:35-47`），只有 Preset Codable（`:130`）；
文件里没有 save/load，桥 `/crew` 只读内存单例（`AutomationServer.swift:14048-14050`）。

**设计契约**
- 纯数据 `CrewSnapshot`（目标、任务 id/标题/依赖/状态/结果摘要/用量、时间戳）
  Codable 到 DiskStore `agent-crew`（最多保留最近 5 次）。
- 运行时状态变化（开始/完成/失败/取消）防抖落盘；启动时把 `running` 标成
  `interrupted`，不自动重跑。
- UI：crew 面板顶部"上次运行"卡，按钮 Resume（只重跑 pending 或依赖已就绪且
  未开始的任务）/ Dismiss；恢复前确认，已完成任务绝不重跑。桥
  `GET /crew/history`、`POST /crew/resume`。
- 副作用安全：恢复仍走原审批链；只读 worker 直接跑，写操作照旧逐次确认。

**实现拆解**：① Snapshot Codable + harness 往返；② store 持久化与状态机；
③ 启动恢复/中断标记；④ Resume 选择纯函数（依赖拓扑，harness）；⑤ UI/桥。

**验收**：harness 快照往返、中断标记、resume 选择（待办/就绪/已完成不选、环
拒绝）；E2E 启动 crew→中途退出→重启→历史卡可见→resume 只跑未完成任务且不重复
已完成；无历史时 UI 不出现空卡。

**风险**：任务结果含大文本 → 摘要 + 产物路径，不整段落盘；恢复后标签可能已关，
任务标失败并说明；不能绕过审批。

## 三、浏览器 + Agent 融合能力

### 1. 就地改写选区（P1 · 旗舰）

**用户场景**：选中网页里一段拗口的文字，让它"改短/改正式/翻译成中文并润色"，
结果直接写回页面原位置，而不是复制到聊天再手工粘贴。

**现状依据**：`SelectionAssistMode` 只有解释/翻译/词典（`SelectionAssistMode.swift:5-8`）；
选区只带文本与视口坐标（`WebView.swift:12-16,1972`），没有 DOM Range；卡片只有
复制/朗读/白板/问 Agent（`SelectionInPlaceCard.swift:83-90`）；服务只流式返回文本
（`SelectionAssistService.swift:14-25`）。全仓没有 apply/undo/range 句柄。

**设计契约**
- 选区采集新增 `SelectionAnchor`：可编辑元素标记（`data-desire-edit-id`）、
  元素类型（contenteditable / textarea / input[type=text]）、原文、光标偏移
  （`selectionStart/End` 或 Range 文本偏移 + 前后各 32 字符指纹）。不执行任意
  HTML 注入，替换一律以纯文本 `textContent` / `value` 写入。
- 新 assist 模式 `rewrite`，带预设（更短/更正式/更口语/润色）与自由指令；
  流式预览显示在卡片里，用户点"应用"才写回。
- 撤销：写入前保存目标元素的原文与偏移快照，卡片提供"撤销这次改写"；页面导航/
  元素消失/指纹不匹配时禁用应用或撤销，并说明原因。
- 安全边界（首版）：只对 `contenteditable` 与文本型 `input/textarea` 生效；
  `contenteditable=false`、密码/邮箱/支付/验证码等敏感输入、跨域 iframe、
  有 `data-desire-no-edit` 的元素一律拒绝。锁定元素后如果页面脚本把它改成只读，
  应用前二次校验失败即放弃。
- 桥：`POST /selection/rewrite {instruction, apply?}`、`POST /selection/undo`，
  返回状态机（preview/applied/undone/rejected）供 E2E。

**实现拆解**：① `selection-editable.js` 采集/校验/写入/撤销（fixture 三变体：
contenteditable、textarea、拒绝项）；② Swift 侧锚点模型与状态机（harness 纯逻辑：
指纹匹配、偏移换算）；③ 卡片改写模式 + 预设；④ 服务调用复用旁路档案；
⑤ 桥与错误文案。

**验收矩阵**

| 层 | 断言 |
|---|---|
| harness | 锚点指纹匹配/失配；偏移换算；敏感类型拒绝；状态机 preview→apply→undo |
| E2E | contenteditable：只改选中片段、其余文本不变→撤销逐字节恢复；textarea 同；密码框/只读元素拒绝；导航后再撤销拒绝 |
| 评估 | 一次"把这段改短"回合：卡片出现预览，应用后 look 到新文本 |
| 回归 | 解释/翻译/词典模式行为不变；选区卡片无改写能力时仍可复制/提问 |

**风险**：React/Vue 受控输入可能回滚 DOM 值（检测 input 事件后值被框架重置 →
标记"该页面不支持就地改写"）；富文本结构（跨节点选区）首版只支持同一文本节点；
撤销只在本次页面会话内有效。

## 四、浏览器替人干活的能力

### 1. 作业面板搜索 / 批量取消 / 暂停恢复（P1）

**用户场景**：作业列表几十条时找不到某次批量转换；想一次取消所有排队的命令；
跑长命令时想暂停而不是杀掉。

**现状依据**：`JobsPanel` 只有 kind 过滤（`JobsPanel.swift:13-17,25-27`），行内只有
单个取消且仅限 `.command`（`:241-244`）；没有搜索框/多选/批量操作；
`JobControl` 只有 cancel/retry（`JobControl.swift:7,47`），
`BackgroundCommandStore` 同样（`:369,398`）。`.paused` 是模型状态
（`JobRecord.swift:77,95`）但没有任何暂停入口。

**设计契约**
- 搜索：标题/detail/error/receipt 子串过滤（大小写不敏感），与 kind 过滤叠加；
  结果计数；清空即恢复。
- 多选 + 批量取消：只对可取消状态（queued/running/paused）显示勾选；批量执行走
  `JobControl.cancel`，逐条返回成功/失败原因，完成后汇总（"3 已取消 / 1 不可取消"）。
- 暂停/恢复：`.command` 且进程在跑 → SIGSTOP/SIGCONT 整个进程组；排队/非命令
  作业不显示暂停。暂停状态跨重启不保留（重启即标记 interrupted）。
- 桥：`GET /jobs?q=`（服务端过滤，便于 E2E）、`POST /jobs/cancel {ids}`、
  `POST /jobs/pause|resume {id}`。

**验收**：E2E 起 3 个命令 job（一个长跑），搜索命中、批量取消只影响选中；
暂停后输出停止、系统状态为 paused、恢复后继续到完成；批量取消回执含逐条结果；
排队作业没有暂停按钮。**风险**：SIGSTOP 对子进程组的信号顺序；暂停期间超时计时
必须挂起（不能把暂停算成超时）。

## 五、VideoPro

### 1. 调色示波器（P1）

**用户场景**：调曝光/LUT/饱和度时只能凭眼睛猜；需要直方图、RGB 分量和矢量示波器
判断过曝、偏色与肤色线。

**现状依据**：调色是纯滤镜管线（`ColorGrading.swift:14-75`）；VideoPro 内没有
直方图/示波器（grep 只命中音频波形，`MultiTrackEditorView.swift:2643`）；取帧源
已存在（`VideoEditorStore.swift:2725`）。

**设计契约**
- 纯逻辑 `VideoScopeCore`：输入 RGBA 缩略（≤480p），输出 luma 直方图 256 桶、
  RGB parade 三通道 256 桶、vectorscope 64×64 密度（U/V 平面，肤色线角度常量）。
- 面板：调色检查器内折叠区；播放时最多 4Hz 采样，暂停时立即刷新；显示峰值与
  clipping 计数（luma 0/255、通道 0/255）。
- 不改变导出/调色结果；只读分析。

**验收**：harness 纯色/三原色图（R 峰值在 R 桶、矢量方向正确、clipping 计数）；
E2E 切面板→断言三组数组与峰值、播放时采样频率受限；1080p 采样 <50ms；关闭面板
后无额外取帧。**风险**：P3/HDR 元数据不参与（UI 标注 SDR 分析）；播放期性能。

### 2. 字幕样式导出（P2 · 可裁剪）

**用户场景**：字幕在 Desire 里已经调好字体/颜色/描边，交付 YouTube/Premiere
时导出 ASS 却全变成 Arial 20，需要重新排版。

**现状依据**：`SubtitleCore` 能编码 SRT/VTT/ASS（`SubtitleCore.swift:187-229`），
但 VideoPro 导出写死 `.srt`（`VideoEditorStore.swift:1112-1129`），保存面板只允许
`.srt`（`MultiTrackEditorView.swift:1058-1067`）；ASS 写入器写死 Arial 20
（`SubtitleCore.swift:211-218`），而 `TitleStyle` 已有字体/字号/颜色/描边/阴影/
对齐（`TimelineCore.swift:1657-1691`）。

**设计契约**
- 导出面板加格式选择 SRT / VTT / ASS，默认 SRT；ASS 时读取字幕轨（或选中的文字
  轨）的 TitleStyle 生成 `[V4+ Styles]` 头（fontname/fontsize/primary colour/
  outline/shadow/alignment/margins），时间与文本沿用现有编码。
- 双语/多轨：首版按当前字幕轨导出；多文字轨时提示选择，不合并样式。
- SRT/VTT 输出逐字节不变；ASS 转义（逗号、花括号、换行）补测试。

**验收**：harness ASS 样式映射/转义/时间格式；E2E 设字体/颜色/描边→导出 ASS→
重新解析断言样式；SRT 默认不变。**风险**：字体可用性（只写名字，不嵌入）；
多轨样式选择。

## 六、ImagePro

### 1. 裁剪拉直角度（P1）

**用户场景**：照片地平线倾斜，裁剪工具只有矩形/比例，没法拉直；Agent 工具里明明
有拉直能力，编辑器却用不到。

**现状依据**：裁剪条只有尺寸/Apply/Cancel，没有角度（`ImageCanvasView.swift:658-678`）；
全分辨率拉直算法已存在（`ImageTransforms.swift:154-180`），唯一调用方是 Agent 的
文件工具（`BrowserToolProvider+Jobs.swift:664`）。

**设计契约**
- 裁剪条增加角度滑杆 ±45°（Shift 0.1° 微调）+ 数值显示；画布叠加三分线/网格。
- 应用顺序：拉直（straightened）→ 取最大内接矩形（无透明角）→ 按比例裁剪；
  与现有 run 的"画布裁剪"同一 undo。
- 大图先过 `LargeImageGuard`（拉直会临时放大像素）；16-bit 走既有 context。
- 桥 `crop {rect, angle}`；Agent 工具描述补 angle。

**验收**：harness 旋转几何（0/±45、内接矩形不透明）；E2E 倾斜 fixture→角度→
保存→四角 alpha/像素无透明、水平线回正；一次 undo 还原；150MP 走护栏。
**风险**：与比例锁定/旋转 90° 的交互；拉直后裁剪框坐标换算。

### 2. 路径文字（P2 · 可裁剪）

**用户场景**：做海报/徽章时想把文字沿圆弧或圆角矩形排布；现在文字只能水平/
垂直锚点。

**现状依据**：工具集没有钢笔/路径（`ImageEditorTool.swift:5-19`）；`ImageTextSpec`
无 path/arc 字段（`:136-164`）；渲染只在锚点画文字
（`ImageEditorRaster.swift:1114-1119`）。

**设计契约**
- 不新增钢笔工具（已拍板不做）：文字可附着到已有椭圆/圆/圆角矩形形状图层，
  参数 startAngle/clockwise/offset/radiusPadding；沿路径逐字旋转，CJK 按字宽。
- 形状/文字变化即失效重绘；保存/恢复 `.desimage` 带附着力参数；导出一致。
- 首版只支持单行（超长按路径溢出截断并提示）。

**验收**：harness 弧长/角度/字序（左右方向）纯计算；E2E 椭圆+弧形文字→保存→
重开→像素采样在弧线上、非弧线区域无字；无形状附着时退回普通文字。
**风险**：CJK 字宽与旋转基线、路径变换后的坐标系；形状删除时文字回退锚点。

## 七、办公能力

### 1. docx 段落 / 单元格纯文本编辑（P1 · 旗舰）

**用户场景**：打开一份现成 Word 文档，改几句错字/标题，保存回 .docx——不丢样式、
图片、页眉和表格。

**现状依据**：查看器是 textutil→HTML→只读 webview（`DocumentViewerView.swift:5-7,293-311`）；
`DocumentText.exportDocument` 只能新建 docx（`DocumentText.swift:57-62`）；
`editDocument` 明确拒绝富文本（`BrowserToolProvider+DOMTools.swift:4415-4416`）；
Office 矩阵把 docx 标为只读（`docs/OFFICE-SUPPORT.md:9`）。

**设计契约**
- 纯逻辑 `DocxTextPatcher`（Foundation + quick-xml 思路的 Swift 版）：把
  `word/document.xml` 的正文段落（含表格单元格内段落）映射为稳定索引
  （body 顺序 + 表/行/格），读出纯文本；按索引替换文本时**保留段落第一个 run
  的格式**，删除其余 run 的文本（不合并样式）；未编辑段落/表格/图片/页眉
  节点不改动；写回前 `.bak`，原子替换 zip，`unzip -t` 校验。
- 拒绝边界（明确报错，不静默）：含 track changes、内容控件 `w:sdt`、域代码
  `w:fldChar` 的段落不进入可编辑列表；只支持 `.docx`（`.doc` 让用户另存）。
- UI：文档查看器加"编辑文本"模式（段落列表 + 多行编辑 + 保存/放弃），保存后
  重新加载预览；行内格式不在本版编辑范围（段落首 run 样式沿用）。
- Agent `editDocument` 支持 docx：`{path, edits:[{paragraph: N, value}]}`（1-based
  body 段落索引）；回执说明哪些索引被跳过。
- 桥 `POST /documents/paragraphs {path}` 读列表、`POST /documents/paragraphs/edit`。

**实现拆解**：① 包读取/写回（复用 SpreadsheetXLSXWriter 的 zip 经验）；② XML
段落索引与纯文本 patcher（纯逻辑，harness）；③ 查看器编辑模式；④ Agent/桥；
⑤ 三语与边界文案。

**验收矩阵**

| 层 | 断言 |
|---|---|
| harness | 多 run 段落替换保留首 run 格式；表格单元格；跨段落索引；拒绝 sdt/域；rename/zip 往返 |
| E2E | 10 页 fixture（标题/粗体/表格/图片/页眉）改 3 段 → 保存 → 重新打开文本正确 → 未编辑 XML 节点哈希不变 → .bak 存在 |
| 手工 | Word/LibreOffice 打开无修复提示（发版前一次） |
| 回归 | 新建 docx（exportDocument）与 docx 阅读不变 |

**风险**：namespace/rsid/xml:space；run 拆分导致段落样式只保留第一个 run；zip
重打包顺序差异（用固定顺序 + unzip -t）；超大文档内存。

### 2. 编辑表内公式保留（P1）

**用户场景**：表格里有 `=SUM(A1:A3)`，只改 A1 的值并保存；现在整张编辑表的公式
都被写成值，Excel 打开再也不会重算。

**现状依据**：读取只取缓存值（`SpreadsheetReader.swift:7-9,51`，解析忽略 `<f>`）；
原地更新只保留**未编辑工作表**的部件（`SpreadsheetXLSXWriter.swift:158-203`，
E2E 断言未编辑表公式保留），但编辑表的 `sheetXML` 只写数值/inlineStr
（`:32-47`）；UI 已警告"值级保存、公式会丢"（`SpreadsheetViewerView.swift:364`）。

**设计契约**
- 新增 `patchSheetXML(original:rows:editedCells:)`：按单元格引用找到原 `<c>`；
  **未编辑格子原样保留**（含 `<f>`、样式 `s`、类型）；编辑过的格子写成字面值
  （移除该格 `<f>`，写 `<v>`/`inlineStr`）；共享公式 `t="shared"` 的从属格不碰。
- 保存时 workbook.xml 设 `calcPr fullCalcOnLoad="1"`，让 Excel/LibreOffice 重新
  计算缓存值；不删除 `calcChain.xml`（Excel 会自愈），若存在多表共享公式给出
  回执说明。
- UI 警告改成准确口径："只改你编辑的单元格；其他格公式保留，打开时由 Excel
  重算"；`.bak` 不变。
- Agent `editDocument` 的 xlsx 分支同样走 patcher；回执列出保留的公式格数。

**验收**：harness XML patcher（未编辑 `<f>` 保留、编辑格字面值、样式保留、共享
公式从属不动、列/行越界）；E2E fixture B1 公式 + 编辑 A1 → 保存 → 解压断言
`<f>` 仍在且 A1 为新值 → LibreOffice/Excel 重算（发版前手工一次）；未编辑第二
工作表公式仍保留。**风险**：shared formula 的 `si` 引用、跨表引用、calcChain
过期——首版不重算缓存值，只保证结构。

## 可选轨道

### ⑩ DPP 持续完善（本版取 1 项：一致性 CI + 适配器画廊，S）

**现状**：Studio 有原始 JSON 编辑器与结构校验（`DPPStudioSheet.swift:85-101,175-188`），
但校验只查 name/hosts/prefixes（`DPPAdapterAuthoring.swift:10-24`）；spec/schema/
SDK/website 版本分散（`docs/DPP-PROTOCOL.md:8-10`、`docs/dpp-schema.json:3-4`、
`website/dpp/spec.html:6`、`packages/dpp-sdk/package.json:3`）；CI 没有 DPP 作业，
`tests/dpp-e2e/README.md` 是手工 runbook；网站只有文字列表
（`website/dpp/index.html:173-193`），没有适配器画廊。

**设计契约**：`tools/dpp_consistency.py`（CI 调用）验证 `docs/dpp-adapters/**/*.json`
全部可解码、host/action 合法，并断言显式版本映射表（spec/ schema/ SDK/ website
各自轴，不做"相等"断言）；`tools/gen-dpp-gallery.py` 从同一批 JSON 生成
`website/dpp/adapters/index.html`（名称/hosts/说明/raw 安装链接），CI 检查生成物
与源一致（防漂移）。**验收**：CI 新增 DPP job；版本漂移或坏适配器会让 CI 红；
画廊列出全部 9 个包且链接可下载。**风险**：版本轴不同步时映射表要显式维护。

### ⑪ Website（发版日页 + 季度巡检）

0.9.4 发版页（What's New 三条亮点 + 截图：就地改写、docx 编辑、调色示波器）。
`release.sh` 已自动同步中英文页/llms/sitemap 版本；发版日人工项仍按
`website/README.md` 清单。季度：截图/SEO/坏链巡检。

### ⑫ desire-tools（本版取 1 项：EML/MSG 提取器，M）

**现状**：extract 已覆盖 xlsx/xlsb/xls/ods、docx、pptx、odt、epub、csv/tsv
（`crates/ext/extract/src/lib.rs:22,75-89`）；Rust 设计稿把 EML/MSG 列为后续池
（`docs/RUST-TOOLS-DESIGN.md:145-146`）；HTML 正文提取已有
（`crates/ext/fetch/src/lib.rs:182-200`），不重复做。

**设计契约**：新 `eml`（RFC 822 文本）/ `msg`（CFB，必要时引入 `cfb` crate）→
`{kind, subject, from, to, date, text, attachments:[names]}`；MIME 多段优先
text/plain，无则 text/html 去标签；附件只列名与大小，不解码落盘。注册一行
（`crates/tools/src/main.rs:214-221`）+ sidecar E2E fixture + 工具目录。
**验收**：cargo 单测（多段/编码/附件）；sidecar E2E 读 eml fixture；坏文件
usage 错误不崩。**风险**：MSG 的 CFB 依赖与体积；编码（GB18030/Quoted-Printable）。

## 贯穿（可靠性与质量）

- **190 墙钟 ≤10 分钟（第四次承接）**：基线 v0.9.3 实测 **11:51**（17:39:40→
  17:51:31）。做法：把 `tests/execution-e2e.py` 的固定 `sleep` 换成条件等待
  （桥状态/回合完成/文件落盘），把彼此独立的桥轮询合并；每处改动登记
  `tests/targeted.json`，独立双跑 191/191 且墙钟 ≤10:00 才算完成。**不做**：
  删用例、放宽断言、无头档。
- **可发现性**：新桥端点/命令/工具全部进 capability 清单、工具描述与桥 doc；
  `tests/*-actions.py` 与评估登记同步。
- **三语**：新增 UI 文案 en/zh-Hans/zh-Hant 齐全；What's New 条目同步。
- **无障碍**：会话回收站、作业多选/搜索、示波器面板、docx 段落编辑各一次 AX 走查
  （标签、键盘路径、焦点顺序）。
- **性能预算**：示波器 1080p <50ms/帧、播放采样 ≤4Hz；docx 10 页保存 <2s；
  Site Data 列表（100 条）<300ms；就地改写首 token 与原 assist 相同。
- **文档**：AGENTS 增补（docx patcher 边界、公式保留口径、就地改写安全边界、
  回收站语义）；`docs/OFFICE-SUPPORT.md` 更新 docx/xlsx 行。

## 统一验证矩阵

| 条目 | harness | 定向 E2E | agent-eval | 性能/回归 |
|---|---|---|---|---|
| ①-1 Site Data scope | scope 解析 | `sitedata-scope-e2e.py`（9） | — | 默认路径不变 |
| ①-2 分屏配对 | session 编解码 | `split-pair-restore-e2e.py`（6） | — | 关闭窗口恢复套件 |
| ②-1 回收站 | 30 天/恢复 | `conversation-trash-e2e.py`（13） | — | delete 永久语义 |
| ②-2 crew 账本 | 快照/恢复选择 | `crew-ledger-e2e.py`（24） | — | 审批链不变 |
| ③-1 就地改写 | 锚点/状态机 | `selection-rewrite-e2e.py`（19） | 卡片交互（人工） | 解释/翻译回归 |
| ④-1 作业面板 | 过滤/多选 | `jobs-panel-e2e.py`（8） | — | 取消/台账；暂停缓做 |
| ⑤-1 示波器 | 桶/矢量/峰值 | video-pro `scopes` 节（4） | — | 调色抽帧不变 |
| ⑤-2 字幕样式 | ASS 映射/转义 | video-pro `subtitles_style` 节（8） | — | SRT 逐字节 |
| ⑥-1 裁剪拉直 | 内接矩形 | imagepro `cropangle` 节（4） | — | 大图护栏 |
| ⑥-2 路径文字 | 弧长/字序 | imagepro tools 路径文字节（5） | — | 普通文字 |
| ⑦-1 docx 编辑 | patcher 往返 | `docx-edit-e2e.py`（13） | 工具链（桥） | 新建 docx/阅读 |
| ⑦-2 公式保留 | XML patch | `spreadsheet-writeback-e2e.py`（16） | — | xlsx 写回 E2E |
| ⑧ 墙钟 | — | 190 ×2 | — | 191/191 两次 |

## 批次与依赖

1. **批 A（快赢/安全）**：①-2 分屏配对、⑥-1 裁剪拉直、⑤-2 字幕样式、
   ⑩ DPP 一致性 CI。
2. **批 B（数据正确性）**：②-1 回收站、⑦-2 公式保留、①-1 Site Data scope。
3. **批 C（旗舰）**：⑦-1 docx 编辑、③-1 就地改写、②-2 crew 账本、⑤-1 示波器。
4. **批 D（收口）**：⑥-2 路径文字（若未裁剪）、⑧ 墙钟双跑、⑫ EML/MSG、
   website 发版页。
依赖：③ 需要假端点与 fixture 页面；⑦-2 复用 0.9.3 的 xlsx patcher；⑧ 在功能
冻结后跑；⑩ 依赖 9 个适配器 JSON 与版本映射表。

## 发版闸门（v0.9.4）

- harness 全绿；190 全量 **两次 191/191，墙钟 ≤10:00**；agent-eval 全绿；
  release 冒烟 39/39；Release clean 零警告；perf-probe 7/7；本地化三语齐全；
  What's New `--require 0.9.4`；website 中英/llms/sitemap 同步；tag 由云端全绿创建。

## 实施记录（2026-12-08）

**状态**：12 项全部实现（⑥-2 未裁剪），可选轨道 ⑩/⑫ 完成；⑪ 留发版日。
逐项提交与验证：

| 项 | 提交 | 验证 |
|---|---|---|
| ①-1 Site Data | `11ccd2b7` | sitedata-scope 9/9 |
| ①-2 分屏配对 | 批 A | split-pair-restore 6/6 |
| ②-1 回收站 | `98ee6d9e` | conversation-trash 13/13；harness |
| ②-2 crew 账本 | `112ed0dd` | crew-ledger 24/24；harness |
| ③-1 就地改写 | `06c8b39c` | selection-rewrite 19/19；harness |
| ④-1 作业面板 | `a21b76b2` | jobs-panel 8/8 |
| ⑤-1 示波器 | `5bc386b3` | video-pro scopes 4/4；harness |
| ⑤-2 字幕样式 | 批 A | subtitles_style 8/8；harness |
| ⑥-1 裁剪拉直 | 批 A | imagepro cropangle 4/4；harness |
| ⑥-2 路径文字 | `774e57d4` | imagepro tools 路径文字 5/5；harness |
| ⑦-1 docx 编辑 | `dc0b5174` | docx-edit 13/13；harness |
| ⑦-2 公式保留 | `806a6cbc` | spreadsheet-writeback 16/16；harness |
| ⑩ DPP 一致性 | 批 A | dpp-consistency 4/4；CI job |
| ⑫ EML/MSG | `c8af3d0e` | cargo 13 项；email-extract 5/5 |

**与规划稿的差异**

- **④-1 暂停/恢复缓做**：sidecar `run` 是一次性进程且请求后关闭 stdin，宿主没有
  暂停控制通道；直接 SIGSTOP 会被 sidecar 自己的墙钟超时杀掉。本版只交付搜索 +
  批量取消（UI 不放假按钮、桥无 pause/resume）。进候补池：先给 `run` 加控制协议
  与"暂停时长不计超时"，再接 UI/桥。
- **⑫ 附件只做正文**：EML/MSG 输出标题/收发件人/时间/正文；附件名与大小未列
  （规划稿结果字段里的 `attachments` 留候补）。
- **⑦-2 编辑过的单元格写为字面值**：未编辑单元格的公式/样式保留，但被编辑的单格
  本身不再保留原公式（值级编辑的既定语义）。
- **⑥-2 支持形状**：椭圆/圆与矩形（含圆角）；线/箭头不参与；竖排与路径同时给出
  时路径优先；超长截断。
- **⑪ Website**：`release.sh` 已自动同步中英/llms/sitemap 版本号；发版日按
  `website/README.md` 人工更新亮点与巡检（What's New 三条已写进应用内目录）。

**发版前用户反馈修复（2026-12-08，提交 `4ad7463e` / `87fbbc8d`）**：
悬浮球全览的簇/行改为统一左对齐列（行高按图标圆 + 标签重算、随 Hub Size 缩放），
并把 `.appAccent` 移到 `.overlay` 之后——此前悬浮球拿不到设置强调色、hover 退成
系统蓝；静态格保持中性，只 hover 用强调色（用户明确"只改 hover"）。VideoPro 改为
独占标签内容区的全屏编辑器（不再套工具箱侧栏/标题卡/滚动内边距），原横向动作行
收进可折叠侧栏（Project / Media / Subtitles / Edit，折叠状态记忆），预览随窗口
长高，悬浮球在 VideoPro 页让位；顶栏「工具箱」返回工具列表。

**性能/回归**：harness 5461/0；本地化 6190 键三语齐全；What's New 10 条含 0.9.4。
190 首跑 **191/191、12:12**（超 10 分钟门），根因是**测试侧空等**而不是产品慢：
`/agent/messages` 在新窗口成为 key 前仍指向旧会话，而回合标记已落进新会话的
`conversation-*.json`；MUSCLE17A 又只等 `-DONE`（夹具首轮回 `-OK`）。把等标记
统一成 `wait_turn_markers`（投递目标 + 最近 8 个会话文件）后连续两次：
**191/191、03:31** 与 **191/191、03:31**（`real 211.56` / `211.01`），远低于
10 分钟门。应用二进制未变，只改 `tests/execution-e2e.py`。**发版前 UI 修复后未再
重跑 190**（用户明确要求不要动不动跑全量）：这两次 190 覆盖的是 UI 修复前的二进制；
之后的悬浮球/VideoPro 只做了 Debug 零警告构建、亮/暗/强调色截图走查、AX 列坐标
核对与本地化覆盖，未跑 190/agent-eval。该口径按用户指令执行，记录在此避免误读为
"最终二进制也跑过双 190"。

