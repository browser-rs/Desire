# v0.9.23 规划稿（2026-12-14）—— 挑得准 · 串得顺 · 收得全

> **状态**：已发版（2026-12-15；tag `v0.9.23` / `70523636` / 构建 664 / 云端 run `49386264307` 四作业全绿约 98 分钟；发布包 arm64 冒烟 48/48）。
> **基线**：v0.9.22 发版提交 `6e1dd400`（构建 **663**；云端 release run `49295820404`
> 全绿后由云端创建 tag `v0.9.22`，tag 只存在于远端）。开发分支 `feat/v0.9.23`
> （自 main `6e1dd400` 开出）。
> **主题**：① 阅读列表批量离线缓存；② **回复多候选 + 对比（旗舰）** + 会话 JSON
> 导入导出；③ 划词动作自定义；④ 触发词表扩展（每月 / 一次性）+ 任务 DAG；⑤ 音视频
> 联动 + 图片序列导入；⑥ 形状布尔；⑦ XLSX 条件格式写回 + PDF 压缩。贯穿 ⑧：
> v0.9.22 未验项收口 / PSD 与帧动画接 cropRect / 锁屏欠账。可选轨：⑩ DPP 逐动作
> 拒绝持久化；⑪ Website 发版日清单；⑫ Rust 邮件附件提取 + 附件落盘。
> **本版旗舰（P1）**：回复多候选——同一问题保留多版回答，随时切换、并排对比，选中的
> 那一版参与后续对话与导出（②-1）。v0.9.21 的"不做：回复多候选"、v0.9.22 的候补池
> 连续两版点名，本版收掉。
> **核实先于规划**：候补池 2026-12-14 已用类型名 / API 名 / 字符串三种写法复核；本稿
> 逐条重新核对行号，另剔除 1 项"看起来缺、实际已存在"（§0.3）。行号以 `6e1dd400` 为准。
> **不做**：指纹防护、DoH 直连、扩展商店 / 真 Service Worker、签名公证（要开发者账号）、
> passkey / DRM / 跨平台；白板画布；XLSX 公式引擎；PDF 对比 / 内容流级涂黑；视频嵌套
> 序列 / 10-bit HDR；内容识别填充升级；自动对齐旋转/缩放；PSD 16-bit；复杂修订；
> 剪贴板触发；防抖（spike 已判不成立，等新算法再排）。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（2026-12-14 取证） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 很高。下载限速行内菜单、手势五式、集中搜索、工作区、启动行为都在；阅读列表离线缓存只能逐条手动 | ①-1 | 手势自定义、平滑滚动、纯文本缩放 |
| ② Agent 基础 | 高。审批/记忆/技能/预算/轨迹齐全；重新生成会**删掉**旧答案；会话只有 Markdown 导出 | **②-1（旗舰）**、②-2 | 应用内评估运行器、persona 作为子代理角色 |
| ③ 浏览器 + Agent 融合 | 高。页面账本、工作流编辑、DPP 都在；划词 8 个动作写死 | ③-1 | 跨导航点击账本 |
| ④ 浏览器替人干活 | 高。任务/触发器/作业链/crew 都在；只有线性 chainTo，没有并行扇入 | ④-1、④-2 | 剪贴板触发、webhook 触发 |
| ⑤ VideoPro | 高。多机位/字幕/导出预设/噪声门在；音视频各自为政，图片序列只能一张张加 | ⑤-1、⑤-2 | 去闪烁/去隔行、嵌套序列、防抖（算法重做后） |
| ⑥ ImagePro | 高。图层/蒙版/智能对象/非破坏裁剪在；矢量形状不能布尔 | ⑥-1 | 动图导入为帧、自动对齐旋转缩放 |
| ⑦ 办公 | 中高。XLSX 条件格式只读渲染、PPTX 导出带图、PDF 安全/表单在；条件格式写不回去，PDF 不能压缩 | ⑦-1、⑦-2 | DOCX 域代码/文本框、表格大表虚拟化 |

### 0.2 范围守卫

- **必做**：②-1（旗舰，两版顺延）；①-1、③-1、④-1 三个小件；⑧ 的上版欠账。
- **应做**：②-2、④-2、⑤-1、⑤-2、⑥-1、⑦-1、⑦-2、⑫-1。
- **可裁剪（按此顺序）**：⑤-2 图片序列导入 → ⑫-1 邮件附件 → ④-2 任务 DAG →
  ⑦-2 PDF 压缩 → ①-1 批量缓存 → ⑥-1 形状布尔 → ③-1 划词动作自定义。
- **不做**：见状态头。
- 容量不足时整轨顺延并在本稿记录，不挤占七主题。

### 0.3 已剔除的"看起来缺、实际已存在"（2026-12-14 复核）

1. **下载限速 UI**（v0.9.22 候补池记为"只有桥"）——下载行已有「Speed Limit」菜单
   （`DownloadPanel.swift:1107-1124`，`store.speedLimitSupported`）。→ 不进本版。
2. **工具输出搜索**（v0.9.22 审计称"看不到"）——`AgentMessageSearch.matches` 扫所有
   消息的 `content`，工具结果消息的 `content` 就是结果正文；面板命中高亮对工具气泡
   也走同一 id（`AgentPanel.swift:1121-1139`）。→ 只把"思考折叠块/工具参数"作为候补，
   不当缺失。
3. **下载行拖拽到 Finder**——已在（`DownloadPanel.swift:801,1192-1201`）。
4. **阅读列表离线缓存**——单条已在（`ReadingListStore.swift:139-168`）；缺的是批量/
   自动，不是功能缺失。
5. **会话导出**——Markdown 在（`AgentConversationExport.swift:7-35`）；缺 JSON/导入。
6. **任务链输出交接**——`chainTo` + `{{prev.output}}` 在（`TaskChainGraph.swift:25-40`）；
   缺的是多前驱（DAG），不是输出传递。
7. **图片序列**——单张 `addimage` 在（`VideoProCommands.swift:62-65`）；缺文件夹批量。
8. **形状布尔**——选区布尔在（`ImageEditorRaster.swift:1158-1182`）；**矢量形状**布尔
   没有；CGPath 的 union/intersect/subtract 本机可用（macOS 13+ SDK），可落地。

### 0.4 已拍板 / 开放问题

**已拍板（沿用）**

- 发版闸门只跑发布产物两项，其余按需（用户 2026-12-13）；只测改过的。
- 每项一个已验证的提交；开发期只提交不推送；只在用户说「发」之后调度。
- 工具三态只做全局（v0.9.22 开放问题 4）；站点×工具三态仍留。

**开放问题（2026-12-14 提出）**

1. **旗舰**：默认 ②-1 回复多候选 + 对比。备选：④-2 任务 DAG、⑦-1+⑦-2 办公交付面。
2. **多候选的保留策略**：默认每回合最多 4 版、随会话落盘、只保留文本（工具调用照旧
   只保留选中版的轨迹）；旧答案不参与后续请求。
3. **对比 UI**：默认「‹ 2/3 ›」切换 + 一个「对比…」sheet 选两版并排看差异；不默认
   并排常驻（面板太窄）。
4. **任务 DAG 的语义**：默认"全部前驱在本次触发周期内成功才跑，输出按定义顺序拼接"；
   循环拒绝；最多 5 个前驱。
5. **PDF 压缩的诚实边界**：默认两档——「栅格化（150/96 DPI，文字变图）」与
   「仅重写结构（不降采样，收益有限）」；界面写明前者不可搜索。
6. **⑫ 范围**：默认邮件附件**字节提取**（Rust）+ `saveEmailAttachments` 工具落盘
   （Swift），sanitize 文件名、不覆盖。
7. **v0.9.22 用下来的问题**：有就插到 P0。

### 0.5 交付清单（规划）

| # | 条目 | 优先 | 定向检查（预估） |
|---|---|---|---|
| ①-1 | 阅读列表批量离线缓存 | P2 | `reading-list-cache` 10 |
| ②-1 | **回复多候选 + 对比（旗舰）** | **P1** | `agent-variants` 16、harness +12、E89 |
| ②-2 | 会话 JSON 导出/导入 | P2 | `agent-json` 12、harness +10 |
| ③-1 | 划词动作自定义 | P2 | `selection-actions` 10、harness +8 |
| ④-1 | 触发词表：每月 / 一次性 | P2 | `task-triggers` +6、harness +10 |
| ④-2 | 任务 DAG / 条件边 | P1 | `task-dag` 14、harness +14 |
| ⑤-1 | 音视频联动 clip group | P1 | `video-linked-clips` 12 |
| ⑤-2 | 图片序列导入 | P2 | `video-image-sequence` 8 |
| ⑥-1 | 矢量形状布尔 | P1 | `image-shape-boolean` 12、harness +10 |
| ⑦-1 | XLSX 条件格式写回 | P1 | `xlsx-conditional` +8、harness +8 |
| ⑦-2 | PDF 压缩 | P1 | `pdf-compress` 10 |
| ⑧-1 | v0.9.22 未验项收口（锁屏欠账 + 观感） | P0 | 补跑 `agent-tool-toggle`、`job-triggers` |
| ⑧-2 | PSD / 帧动画接 cropRect | P2 | `image-crop` +4 |
| ⑩ | DPP 逐动作拒绝持久化 | P2 | `dpp-forms` +2、harness +4 |
| ⑪ | Website 发版日清单 | — | 清单逐项 |
| ⑫-1 | Rust 邮件附件提取 + 落盘工具 | P1 | crate 测试、`sidecar` +3、`email-extract` +3 |

---

## 一、浏览器基础

### ①-1 阅读列表批量离线缓存（P2）

**用户场景**：出差前想把阅读列表里十几篇文章都存下来离线看——现在只能逐条右键「离线
保存」，一篇篇点。

**现状依据（PARTIAL）**：
- EXISTS 单条缓存：`ReadingListStore.swift:139-168`（`cachedFile`/`cachedAt`、`cacheURL`），
  `ReadingListCache.swift:21-84`（webarchive + reader HTML，复用打开标签的登录态）。
- MISSING 批量/自动：面板只有逐条菜单（`ReadingListPanel.swift:241-251`）；0 处
  `cacheAll|cacheAllItems`；新增条目没有"自动缓存"选项。

**设计契约**：
- `ReadingListCacheCore`（Foundation-only）：待缓存队列、并发上限 2、失败重试一次、
  已缓存跳过、已删除条目跳过；进度模型 `{total, done, failed}`。
- Store：`cacheAll()` 串行调度（复用 `ReadingListCache` 的离屏装载）、`cancelCacheAll()`；
  新增设置 `readingList.autoCacheOnAdd`（AppPrefs，默认关）：添加条目后入队。
- UI：面板工具栏「全部离线缓存」按钮 + 进度条；行内状态（缓存中/已缓存/失败重试）。
- 桥：`POST /reading-list/cache-all`、`GET /reading-list/cache-status`、
  `POST/POST /settings/reading-list-auto-cache`。
- 三语 + AX。

**实现拆解**：core（队列/并发/进度）→ Store → 面板 → 桥 → E2E。

**验收矩阵**：harness +10（队列去重/并发/失败重试/已缓存跳过/进度）；E2E
`reading-list-cache` 10（3 条夹具页入列 → cache-all → 每条的 cachedFile 存在且非空；
再次调用全部跳过；自动开关注入后新增条目自动缓存；删除条目后队列跳过）；离屏快照。

**风险与回退**：批量抓取触发站点限流 → 并发 2 + 间隔；离屏 webview 登录态缺失
（缓存的是公开页）；磁盘占用 → 沿用单条缓存的上限与清理入口。回退 = 按钮隐藏，
设置默认关。

**依赖与顺序**：批 E；可与 ②-2 同批。
**已落地（2026-12-14，ce4bf6e7）**：
- ReadingListCacheCore（队列/并发 2/重试一次/进度）+ Store cacheAll/cancel/自动缓存开关
  + 面板「全部离线缓存」/进度/取消/自动缓存菜单 + 桥三端点；ReadingListCache 离屏
  webview 改为集合保活以支持并发 2；排队中被删条目跳过并清理孤儿文件。
- **验收数字**：harness **7204/0**（+9）；`reading-list-cache` E2E **11/11**。
- **没有自动覆盖的**：面板进度条/徽标观感；取消按钮中途停止的 E2E（实现走 Task 取消）。

---

## 二、Agent 基础

### ②-1 回复多候选：同一问题留多版，切换与对比（P1 · 旗舰）

**用户场景**：同一个问题，第一版回答太啰嗦、第二版又删掉了关键细节。现在点「重新生成」
会把旧答案**直接删掉**（`messages.removeSubrange`），想回头找第一版只能翻归档导出；
也没有并排对比，选哪版全凭记忆。

**现状依据（PARTIAL）**：
- EXISTS 重新生成：`AgentSessionStore.swift:1917-1931`（删 `lastUser+1...` 后重跑）、
  面板按钮 `AgentQuickActionBar.swift:69-74`。
- EXISTS 自评修订的单次 diff：`AgentMessage.originalAnswer`、`AgentPanel` 的修订
  diff/撤销（v0.8.80 批 3）——那是**同一条**答案的自动修订，不是用户要的多候选。
- MISSING 变体：全仓 `variantOf|candidatesCount|answerVariants` 0 命中；`AgentMessage`
  没有候选数组/当前下标；重新生成不保留旧答案；导出只导当前那条。
- MISSING 对比：没有两版并排 UI。

**设计契约**：
- 模型：`AgentMessage.AnswerVariant { id, content, model, createdAt, tokens? }`；
  `AgentMessage.variants: [AnswerVariant]?` + `activeVariantID: UUID?`（Optional，
  手写 decode；旧会话缺键 = 单版）。`content` 始终等于当前选中版（兼容所有既有读取点）。
- 生成：`regenerate(variant: Bool)`——不再删旧答案，把当前内容推进 `variants`，流式写
  入新 variant；上限 4 版（超出丢最旧并提示）。工具调用轮次不做多候选：只有"最终回答"
  可多版，工具轨迹保留选中版（文档写明）。
- 请求：只把**选中版**作为 assistant 消息回传（旧版不参与上下文，避免 token 翻倍）。
- UI：气泡底部「‹ 2/3 ›」切换（切换立即改 `activeVariantID` 与 `content`）；「对比…」
  打开 sheet：左右两个 Picker 选版本 + 差异高亮（复用修订 diff 的渲染）+ 「用这版」；
  流式期间不显示切换。
- 持久化：随会话落盘（`DiskStore` 会话文件），旧文件可解；导出 Markdown 只导选中版，
  JSON 导出（②-2）带上全部版本。
- 工具：无新工具；Agent 自己不能看到旧版（避免上下文污染）。
- 三语 + AX + 离屏快照（`variantcompare`）。

**实现拆解**：模型/编解码 → Store 生成/切换/上限 → 请求只取选中版 → 面板切换条与
对比 sheet → 导出 → 测试。

**验收矩阵**：
- harness +12（变体编解码、旧消息缺键、上限丢最旧、切换后 content 同步、请求消息只
  含选中版）。
- E2E `agent-variants` 16（假端点：同一问题生成 3 版 → `‹ 1/3 ›` 切换 → content 变化 →
  重启后三版仍在且选中版不变 → 对比 sheet 快照 → 第 5 版触发上限 → 导出只含选中版）。
- agent-eval E89（脚本模型：两版回答，切换后追问，请求里只有选中版的内容）。
- 离屏快照：对比 sheet + 切换条。

**风险与回退**：token/存储翻倍（上限 4 + 只回传选中版）；工具轮次语义（不做多候选）；
旧会话兼容（Optional）。回退 = 「重新生成」退回删除旧版的行为（设置项）。

**依赖与顺序**：批 A（旗舰先行）；②-2 的 JSON 导出依赖变体模型。

**已落地（2026-12-14，adc7626d）**，与设计契约的出入与验收数字：
- **模型位置**：候选放 `Conversation.answerVariants: [String: [AnswerVariant]]?`（key =
  该轮用户消息 id），不是 `AgentMessage.variants/activeVariantID`——消息体不膨胀、旧
  消息天然兼容；`content` 仍始终等于当前选中版，既有读取点（导出/轨迹/请求）不变。
  `AnswerVariantCore`：同内容去重、每轮上限 4 丢最旧、当前正文未捕获时合成一项。
- **生成**：`regenerate()` 先把旧答案 `captureAnswerVariant` 再删重跑；工具轮次同样只
  保留最终回答（工具轨迹在会话消息里，不在候选里）。
- **请求**：请求组装读 `messages[].content` ⇒ 只回传选中版；未选版不进上下文（E89 用
  假端点逐请求断言）。
- **UI**：气泡操作行「‹ 2/3 › 对比…」，**不随 hover 隐藏**（多于一版才出现）；流式期间
  不显示；对比 sheet = 两版并排 + `AnswerDiff` 行级着色 + 交换左右 + 每侧「用」+
  仅最后一轮给「再生成」。
- **桥**：`GET /agent/variants`、`POST /agent/variants/select`（variantID 或 1 起
  index）、`POST /agent/regenerate`；运行中拒绝切换。
- **顺手修**：v0.8.31 遗留的助手操作行复制按钮重复（同排两个 `CopyChip`）。
- **验收数字**：harness **7075/0**（新增 9 条：去重/上限/忽略空白定位/合成项/空正文/
  会话往返/旧会话缺键）；`agent-variants` → E89 **51/51**（A 保留、B 为当前版、切回 A
  正文跟随、会话文件里两版都在、下一轮上下文只带 A 且 B 不回流）；本地化 7381 键三语齐，
  约定巡检 1446 文件零违规；Debug 零警告。
- **没有自动覆盖的**：切换条与对比 sheet 的观感/点按（未截无头快照，留待用户过目）；
  重启后候选仍在（harness 覆盖编解码 + E89 直读会话文件；未做退出重启 E2E——桥没有
  "载入指定会话"入口，不值得为它加 UI 点击链）；第 5 版上限只由 harness 覆盖。

### ②-2 会话 JSON 导出 / 导入（P2）

**用户场景**：换机器、备份或把一段对话交给同事——现在只能导 Markdown（丢工具调用、
引用、变体、用量）；也没有导入，只能从归档里翻。

**现状依据（PARTIAL）**：
- EXISTS Markdown 导出：`AgentConversationExport.swift:7-35`；面板菜单
  `AgentPanel.swift:830-831,1504-1507`；`/export`（`AgentSessionStore.swift:1506-1511`）。
- MISSING JSON/导入：0 处 `importConversation|conversationJSON`；`ConversationStore`
  没有从文件创建会话的入口。

**设计契约**：
- `AgentConversationCodec`（Foundation-only）：`export(messages:meta:) -> Data`（版本号
  `desire-conversation/1`、会话标题/模型/档案、消息全字段含 `quoted`/`variants`/
  `toolCalls`/用量；附件只存元数据+文本，不存二进制）；`import(data:)` 校验版本、
  重映射 id（消息/工具调用）、未知字段忽略。
- Store：`exportJSONData()`、`importConversation(data:) -> UUID?`（新会话，不覆盖当前；
  工具调用与结果按 id 配对保留）。
- UI：会话列表右键「导出 JSON…」「导入会话…」；导入后跳到新会话。
- 桥：`GET /agent/conversations/<id>/json`、`POST /agent/conversations/import`。
- 限制：单文件 ≤ 20MB / 消息 ≤ 5000；超限拒绝并说明。
- 三语 + AX。

**实现拆解**：codec → Store → UI/桥 → 测试。

**验收矩阵**：harness +10（编解码往返、id 重映射、未知字段、超限、旧格式缺字段）；
E2E `agent-json` 12（导出 → 删除 → 导入 → 消息/引用/变体/工具调用一致；坏文件被拒；
20MB 上限）；agent-eval 可选 E90。

**风险与回退**：id 冲突（全部重映射）；敏感内容（导出文件由用户保管，不写入日志）。
回退 = 菜单隐藏，Markdown 导出照旧。

**依赖与顺序**：批 E；变体模型先于本项。

**已落地（2026-12-14，47ae99a1）**，与设计契约的出入与验收数字：
- **格式**：`desire-conversation/1` 信封（标题/模型/档案/消息/候选）；`AgentMessage`
  直接走自己的 Codable——工具调用、引用、附件文本、用量、旁路明细都在，附件不含
  原文件。压缩归档按 id 去重并入 `messages`（导出的是一段完整对话）。
- **重映射**：消息/工具调用/引用目标/候选 key 与候选 id 全部换新；工具调用与结果
  按 id 保持配对；候选 key 里的 UUID 先按规范形归一——**Python `uuid4()` 的小写
  key 曾把候选挂到一条不存在的消息上**（E2E 首跑抓到）。
- **限制**：20MB / 5000 条在导入与导出两侧都校验；未来格式先报"不支持"而不是
  "文件坏了"。
- **UI/桥**：会话列表右键「导出 JSON…」、头部「导入会话…」；`GET
  /agent/conversations/json?id=`（缺省 = 实时会话，正文以字符串给）`POST
  /agent/conversations/import`（运行中拒绝、导入后切过去）。
- **验收数字**：harness **7093/0**（往返、重映射、配对、小写 key、未知字段、旧文件
  缺字段、五类拒收）；`agent-json` E2E **22/22**；本地化 7393 键三语齐、约定巡检
  1447 文件零违规；Debug 零警告。
- **没有自动覆盖的**：保存/打开面板的真机点按（用导入端点 + 导出端点走同一 codec，
  面板只是包了一层 NSSave/OpenPanel）；20MB 的 E2E（harness 直线覆盖上限）；
  agent-eval E90 未写（本项无模型行为，桥级 E2E 已覆盖全部契约）。

---

## 三、浏览器 + Agent 融合

### ③-1 划词动作自定义（P2）

**用户场景**：划词条的 8 个动作（解释/翻译/改写……）是写死的；用户想换成自己的提示词
（"按会议纪要格式整理"），或者删掉不用的、调换顺序。

**现状依据（MISSING）**：
- EXISTS 固定 8 动作：`Views/Components/SelectionAIBar.swift:5-17`（回调集合）、
  `SelectedTabContent.swift:358-420`（按钮与动作写死）。
- MISSING 配置：0 处 `SelectionActionStore|selectionActions` 配置模型；没有设置页。

**设计契约**：
- `SelectionActionCore`（Foundation-only）：动作模型 `{id, title, symbol, prompt,
  enabled, order}`、默认 8 条、校验（标题 ≤ 20 字、提示词 ≤ 2000 字、上限 12 条、
  至少一条启用）、提示词模板 `{selection}` 占位符；归一化/排序。
- Store：`SelectionActionStore`（UserDefaults JSON，Optional 迁移）；默认项不可删除，
  可禁用/改提示词；自定义项可增删。
- UI：设置 → Agent →「划词动作」列表（拖拽排序、启用开关、编辑 sheet）；划词条只渲染
  启用的动作，超出宽度收进「更多」。
- 桥：`GET/POST /selection/actions`。
- 三语 + AX。

**实现拆解**：core → Store → 设置页/划词条 → 桥 → 测试。

**验收矩阵**：harness +8（默认集、校验、排序、上限、占位符）；E2E `selection-actions`
10（桥改动作 → 划词条快照反映；禁用后按钮消失；自定义提示词在假端点请求里带
`{selection}` 替换值）；离屏快照。

**风险与回退**：自定义提示词注入（只作为用户消息，不拼系统提示词）；动作过多（收
「更多」）。回退 = 恢复默认集。

**依赖与顺序**：批 E。
**已落地（2026-12-14，5fdb7e10）**：SelectionActionCore（默认 8 条/校验/排序/渲染）
+ Store（AppPrefs JSON，内置不可删/新增内置自动补齐）+ 划词条按配置渲染（>5 个收
「更多」；自定义与改过提示词的内置动作走模板消息）+ 设置侧栏「划词动作」分区 +
桥 `GET/POST /selection/actions`。
- **验收数字**：harness **7195/0**（+13）；`selection-actions` E2E **12/12**。
- **没有自动覆盖的**：划词条快照与设置页观感；自定义提示词真正发到假端点的请求体
  断言（E2E 只验证配置与 `{selection}` 存储/渲染由 harness 覆盖）；默认标题从旧
  硬编码中文改为三语键（英文界面默认英文）。

---

## 四、浏览器替人干活

### ④-1 触发词表扩展：每月 / 一次性（P2）

**用户场景**：月报任务只能"每 N 分钟/每天/每周"；想"每月 1 号 9 点跑"或"明天 15:00
跑一次"只能用分钟数硬凑。

**现状依据（PARTIAL）**：
- EXISTS 三种节奏：`AgentScheduler.swift:20-27`（everyMinutes/daily/weekly）；
  `ScheduleDue.Rule` 与纯逻辑评估在（`ScheduleDue`）。
- MISSING 每月/一次性：0 处 `monthly|onceAt`；UI 只有三档。

**设计契约**：
- `Recurrence` 增加 `.monthly(day: Int, hour: Int, minute: Int)`（day 1–28，避免月末
  歧义）与 `.once(at: Date)`；`ScheduleDue.Rule` 对应规则（一次性：触发后 `isEnabled`
  自动置 false，留在列表可回看）；时区沿用任务时区。
- 纯逻辑：`ScheduleDue` 的每月/一次性判定（含跨月、补跑语义：一次性错过不补）进
  harness。
- UI：任务编辑器节奏 Picker 两档；一次性显示具体时间；桥 `/agent/tasks/create`
  接受 `monthlyDay` / `onceAt`。
- 三语 + AX。

**实现拆解**：模型 → ScheduleDue → UI/桥 → 测试。

**验收矩阵**：harness +10（每月跨月/闰年、一次性触发后禁用、时区、补跑不适用）；
E2E `task-triggers` +6（创建每月任务 → 回显下次运行；一次性任务 backdate → 触发且
自动禁用）。

**风险与回退**：每月 29–31 日（限制 1–28）；一次性错过的语义（不补，文档写明）。

**依赖与顺序**：批 B；④-2 之前。

**已落地（2026-12-14，c57ef4a0）**：
- `Recurrence.monthly(day: 1–28, hour, minute)` / `.once(at:)`；任务 JSON 导出/
  导入带 `monthly`/`onceAt`，旧文件照解。
- `ScheduleDue` 每月（跨月/跨年/补跑开关/31→28 钳制）与一次性（准点宽限内触发、
  错过不补）判定；`TaskCalendar.upcoming` 未来三次 / 一次性只有一次。
- `evaluate` 返回触发任务名；一次性触发即 `isEnabled = false`；三处 rule 映射补齐。
- UI：编辑器四档（Minutes/Daily/Monthly/Once）+ 日输入 / DatePicker。
- 桥：`/agent/tasks/create` 的 `monthlyDay` / `onceAt`；新增 `POST
  /agent/tasks/evaluate {now?}`（模拟时钟，E2E/调试）。
- **验收数字**：harness **7107/0**（新增 16 条）；`task-triggers` E2E **31/31 +
  3 跳过（锁屏投递内容）**；本地化 7399 键三语齐；Debug 零警告。
- **没有自动覆盖的**：编辑器四档的观感/点按（未截无头快照）；一次性任务在真实
  20s tick 里的自然到点（用 evaluate 模拟时钟验证了同一判定与禁用路径）。

### ④-2 任务 DAG / 条件边（P1）

**用户场景**：一条流水线要"抓取 A 与 B 都成功后，再合并成 C"——现在只能线性
`chainTo`（C 只能挂在一个前驱后面），另一条要么手动跑，要么重复跑。

**现状依据（PARTIAL）**：
- EXISTS 线性链：`TaskChainGraph.swift:33-36`（单前驱便利语义，注释写明"真正分叉应由
  用户显式建两条任务"）；命令模板的 `after` 扇入（最多 5，成功门控）只在
  `BackgroundCommandStore`（`BackgroundCommandStore.swift:385-406`）。
- MISSING 任务多前驱：`ScheduledTask` 只有 `chainTo: String?`；0 处 `dependsOn`。

**设计契约**：
- `ScheduledTask.dependsOn: [String]?`（Optional，decodeIfPresent；上限 5；不得自指/
  成环，复用 `TaskChainGraph.hasCycle` 的扩展）。
- 触发语义：定时到点只标记"ready"；DAG 协调器在该任务**所有前驱本次周期内成功**
  （有成功 RunRecord 且时间 ≥ 本任务上次触发）后投递；前驱失败 → 本任务写
  `skipped (dependency failed)`；任一前驱取消/未跑 → 等待到周期结束再跳过。
- 输出合并：`{{prev.<task>.output}}` 占位符按 dependsOn 定义顺序注入（新纯逻辑
  `TaskDAGCore`，harness）；兼容既有 `chainTo`（dependsOn 为空时走老路径）。
- UI：任务编辑器「依赖任务」多选（只列已存在任务）；卡片显示依赖链与等待/跳过状态。
- 桥：`/agent/tasks` 行补 `dependsOn`/`dependencyState`；创建/编辑接受 `dependsOn`。
- 三语 + AX。

**实现拆解**：模型 → 纯逻辑 `TaskDAGCore`（解析/环/ready 判定/输出合并）→ 调度器
协调 → UI/桥 → 测试。

**验收矩阵**：harness +14（无环、ready 判定、失败跳过、输出顺序、chainTo 兼容）；
E2E `task-dag` 14（两条前驱 + 一条 sink：都成功才跑；一条失败 → skipped；环形拒绝；
重启后 pending 状态仍在）；agent-eval 可选 E91。

**风险与回退**：调度复杂度/死锁（每 tick 只推进 ready；周期超时跳过）；旧任务兼容
（dependsOn nil = 老路径）。回退 = 编辑器隐藏依赖多选，chainTo 照旧。

**依赖与顺序**：批 B；在 ④-1 之后（同一编辑器）。

**已落地（2026-12-14，f60e9948）**，与设计契约的出入与验收数字：
- 模型/纯逻辑照契约：`dependsOn`（≤5）+ `pendingSince`（等待起始也落盘），
  `TaskDAGCore` 校验/判定/渲染/超时；`setChain` 防环同时看两套边。
- **等待语义落地为**：到点 `pendingSince = now`（发现到点那一刻起算整周期——
  补跑迟到数小时不会一上来就超时）；边界 = `lastFiredAt ?? createdAt`；前驱取
  边界之后最新一条 RunRecord（成功/失败/其他）；超时 = 本任务下一应跑时刻
  （`TaskCalendar.upcoming`，每小时任务即 1 小时）。输出合并同时作用于 prompt 与
  命令模板参数（`deliver(..., dagOutputs:)`）。
- **E2E 驱动方式**：桥新增 `POST /agent/tasks/evaluate {now}`（模拟时钟）与
  `POST /agent/tasks/runs/seed`（注入前驱结果）——锁屏时投递会被 SessionGuard
  挂起，不能靠真实模型回合产出成功/失败记录。
- 界面：编辑器「Depends on」多选菜单 + 卡片依赖 chip / 「等待依赖完成」。
- **验收数字**：harness **7123/0**（新增 16 条）；`task-dag` E2E **15/15**（五类
  校验拒绝、等待不投递、单前驱成功仍等、双成功离开等待、失败跳过、超时跳过、
  重启后 pending 仍在）；本地化 7402 键三语齐；Debug 零警告。
- **没有自动覆盖的**：满足后**实际投递的合并文本**在锁屏下看不到（投递被挂起；
  prompt/模板参数合并由 harness 的 `TaskDAGCore.render` 覆盖）；编辑器的多选菜单
  观感；agent-eval E91 未写（判定/合并均为纯逻辑 + 桥级 E2E 覆盖）。

---

## 五、VideoPro

### ⑤-1 音视频联动 clip group（P1）

**用户场景**：相机素材的视频与音频是两条轨；移动/裁剪/删除视频时音频不跟随，口型
立刻错位。专业剪辑里这两条是"链接"的。

**现状依据（MISSING）**：
- EXISTS 多轨与音频轨：`TimelineCore.Clip`（`TimelineCore.swift:21-112`）含
  `sourceURL`/`volume`/`fadeIn` 等，但没有 link 字段；0 处 `linkID|linkedClip`。
- MISSING 联动：移动/分割/删除按单条 clip 处理（`TimelineCore` 的编辑操作与
  `VideoProCommands` 的 move/split/delete）。

**设计契约**：
- `Clip.linkID: UUID?`（Optional，decodeIfPresent）：同一 linkID 的视频/音频片段成组
  （通常 1 视频 + 1 音频）。组内任意一条的 move/trim/split/delete 同步到其它条；
  分割时新片段继承同一 linkID（成对分裂）。
- 纯逻辑 `LinkedClipCore`（Foundation-only）：给定操作与组内片段，返回每条的新
  start/duration/sourceStart；边界对齐（组内最短时长决定 trim 上限）；解散组。
- UI：时间线选中显示「链接」开关；链接组整体高亮；检查器「取消链接」。
- 桥：`/video/edit` 的 `state` 回 `linkID`；`action:"link"|"unlink" {ids}`。
- 持久化：工程文件 Codable 可选字段。

**实现拆解**：模型 → `LinkedClipCore` → 编辑操作接线 → UI/桥 → E2E。

**验收矩阵**：harness +12（移动/trim/split/delete 联动、最短时长、解散、旧工程）；
E2E `video-linked-clips` 12（加视频+音频 → link → 移动视频音频跟随 → split 成对 →
unlink 后独立 → 保存重开 link 仍在）；离屏快照。

**风险与回退**：split 的 sourceStart 计算错位（纯逻辑逐帧断言）；多机位素材的 link
不自动建立（只手动/同源自动建议）。回退 = 开关默认关。

**依赖与顺序**：批 B；图片序列（⑤-2）之前。

**已落地（2026-12-14，623357c7）**，与设计契约的出入与验收数字：
- 模型：`Clip.linkID`（Optional；旧工程缺键安全）；复制/分离音频副本清 linkID。
- 纯逻辑：`LinkedClipCore`（移动/左裁/右裁共用位移与裁量，钳到组内最紧约束）。
- 行为：move/trim 整组联动（先整组摘出再落位，组内不挡冲突）；split 成对分裂
  （跨越切点的成员一起切——左段留原组，右段共享一个新 linkID）；delete/deleteClips
  带上同组全部成员。**未联动**：rippleDelete/smartCut/removeTimelineRange 与
  freezeFrame 插入（它们各自有整轨搬移语义，按单轨处理；契约的"删除"落在
  deleteClip/deleteClips 与右键删除/批量删除）。
- 界面：片段右键「Link Clips」（多选 ≥2）/「Unlink」+ 联动片段角上的链环角标。
- 桥：`/video/edit` 的 `link {ids}` / `unlink {id}`，`state` 每片段回 `linkID`。
- **验收数字**：harness **7139/0**（新增 16 条）；`video-linked-clips` E2E
  **17/17**（含保存重开 link 仍在、导出帧可用）；Debug 零警告、video-pro-actions
  55/55。
- **没有自动覆盖的**：右键菜单/角标观感；ripple/freeze 与联动组的交互（见上）。

### ⑤-2 图片序列导入（P2）

**用户场景**：渲染出来的 PNG 序列（frame_00001.png …）想当视频素材用；现在只能一张张
`addimage` 拖进时间线。

**现状依据（MISSING）**：
- EXISTS 单张图片片段：`VideoProCommands.swift:62-65`（`addimage`）、`VideoEditorStore`
  识别 still。
- MISSING 文件夹序列：0 处 `addimagesequence|imageSequence`。

**设计契约**：
- `ImageSequenceCore`（Foundation-only）：目录扫描（png/jpg/jpeg，自然排序，编号前缀
  一致）、帧率 1–60、每帧时长 1/fps、上限 600 帧、缺号警告（不拒绝）。
- Store：`addImageSequence(folder:fps:)` → 逐帧 still 片段（首尾相接、同一 track），
  并入一次批量插入（若 VideoPro 无 undo，则记录一次操作日志+可整体删除）。
- UI：素材区/菜单「导入图片序列…」（选文件夹 + 帧率）。
- 桥：`/video/edit {action:"addimagesequence", folder, fps}`。
- 三语 + AX。

**实现拆解**：core → Store → UI/桥 → 测试。

**验收矩阵**：harness +8（扫描/自然排序/编号一致/上限/缺号）；E2E
`video-image-sequence` 8（3 帧序列 → 3 个片段、总时长 3/fps、导出首帧存在）；离屏快照。

**风险与回退**：600 帧片段数过多（上限 + 警告）；非编号目录（按名排序）。回退 =
菜单隐藏。

**依赖与顺序**：批 B；可裁剪。

**已落地（2026-12-14，5dcc5b93）**：
- `ImageSequenceCore`（Foundation-only）：扫描/编号解析/自然排序/缺号/600 上限/
  帧率 1–60 校验（默认 24）；`TimelineCore.appendImageSequence` 等长 still 追加。
- 桥 `addimagesequence {folder, fps?}`；Store `addImageSequence(folder:fps:)`；
  素材栏「导入图片序列…」（选文件夹 + 帧率输入框）。
- **验收数字**：harness **7148/0**（新增 9 条）；`video-image-sequence` E2E
  **11/11**；本地化 7409 键三语齐；Debug 零警告。
- **没有自动覆盖的**：素材栏按钮与帧率输入框的观感；损坏图片跳过只由命令的
  `imageSize` 过滤保证（E2E 未造坏图）。

---

## 六、ImagePro

### ⑥-1 矢量形状布尔（P1）

**用户场景**：画了圆和矩形想合成"圆角缺口"的图标——现在只能手动锚点或用蒙版；
矢量形状之间没有并集/差集/交集。

**现状依据（MISSING）**：
- EXISTS 形状层：`ImageEditorTool.swift:88-94`（形状种类）、`:226`（`ImageShapeSpec`）；
  矢量渲染在 `ImageEditorRaster`。
- EXISTS 选区布尔：`ImageEditorRaster.swift:1158-1182`（选择集的并/交/差，不是形状）。
- MISSING 形状布尔：0 处 `shapeBoolean|booleanOp`；`ImageShapeSpec` 没有组合字段。
- 平台：CGPath 的 `CGPathCreateCopyByUnioningPath` / `…IntersectingPath` /
  `…SubtractingPath` / `…SymmetricDifferenceOfPath`（macOS 13+）可用。

**设计契约**：
- 纯逻辑 `ShapeBooleanCore`（Foundation-only 的部分）：形状规格 → 归一化路径点
  （矩形/椭圆/路径）、操作（union/subtract/intersect/exclude）、结果路径命令序列、
  面积/包围盒（用于断言）；CGPath 调用在 Store/Raster 层（`ShapeBooleanGeometry`）。
- 模型：`ImageShapeSpec` 增加 `boolean: ShapeBoolean?`（操作 + 另一形状 id）或把结果
  写成一个新的 `path` 形状（更简单：布尔一次 → 烘焙成新路径形状，两个源形状隐藏。
  非破坏组合留给以后）。默认选**烘焙成新路径形状**，一步撤销。
- UI：同时选中两个形状层 → 检查器「布尔」菜单四操作；结果层命名「Union/Subtract…」。
- 工具/命令：`/image/edit {action:"shapeboolean", op, ids:[a,b]}`；文档写明结果不可
  再拆回。
- 三语 + AX。

**实现拆解**：core（路径归一/面积）→ CGPath 几何 → 命令 → UI → 测试。

**验收矩阵**：harness +10（路径命令往返、面积/包围盒、退化/不相交、椭圆近似）；
E2E `image-shape-boolean` 12（两形状 → 四种操作 → 导出像素断言各操作区域；undo 还原；
旧工程无 boolean 字段）；离屏快照。

**风险与回退**：奇偶填充规则（even-odd ≤ 0）；路径烘焙后不可编辑（文档写明）。
回退 = 菜单隐藏，选区布尔照旧。

**依赖与顺序**：批 C；在 ⑦ 之前或同批。
**已落地（2026-12-14，28e71031）**：
- ShapeBooleanCore（CoreGraphics + Foundation，进 harness）：形状→CGPath、四操作、
  展平折线、包围盒/面积、归一化烘焙；ImageShapeSpec.pathContours（Optional）；
  Document.applyShapeBoolean（源形状隐藏、命名、一步 undo、不可拆回）；renderShape
  path 分支（even-odd）；图层面板「布尔」菜单；`/image/edit shapeboolean` + 工具文档。
- **验收数字**：harness **7162/0**（+14）；`image-shape-boolean` E2E **25/25**（含
  导出像素区域断言）。
- **没有自动覆盖的**：面板菜单观感；布尔结果再参与第二次布尔（capability 允许，
  但只有 harness 路径+E2E 单次；后续操作按同样 CGPath 逻辑）。

---

## 七、办公能力

### ⑦-1 XLSX 条件格式写回（P1；完成 v0.9.22 的只读渲染）

**用户场景**：v0.9.22 能在查看器里**看见**条件格式，但改不了；用户想给一段区域加
"大于 80 标绿 / 数据条"，或者删掉一条旧规则，保存后 Excel 打开仍生效。

**现状依据（PARTIAL）**：
- EXISTS 只读：`XlsxConditionalCore`（解析/求值/渲染）、`SpreadsheetViewerView` 的
  背景/数据条/图标；桥 `GET /documents/xlsx/conditional`。
- EXISTS 单元格补丁写回：`SpreadsheetXLSXWriter.patchSheetXML`（`:215`）、
  `patch` 路径（`:527-532`）——但只补 `<c>` 单元格，不碰 `<conditionalFormatting>`
  与 `styles.xml` 的 `<dxfs>`。
- MISSING 写回：条件格式核心没有序列化；0 处写出 `<conditionalFormatting>`。

**设计契约**：
- `XlsxConditionalCore` 增加序列化：`xml(for rules:)`、`stylesPatch(dxfs:)`、
  `apply(to sheetXML: adding/removing rules)`；保留未知规则与既有 sqref/priority。
- `SpreadsheetXLSXWriter` 增加 `patchConditional(file:sheet:rules:) -> Bool`：
  unzip → 替换/插入 `<conditionalFormatting>` 块 → 更新 `styles.xml` 的 `<dxfs>`
  与 `dxfId` → zip → `unzip -t` → 原地替换前 `.bak`（沿用 xlsx 写回纪律）。
- UI：查看器「条件格式…」sheet（选中区域 → 类型/颜色/阈值 → 添加；列表可删；
  应用即写回）。
- 工具：`editDocument` 新增 `op:"conditional"`；桥 `POST /documents/xlsx/conditional`
  （add/remove）。
- 文档：OFFICE-SUPPORT 写支持范围（色阶/数据条/图标集/cellIs；未知规则保留）。
- 三语 + AX。

**实现拆解**：core 序列化 → writer patch → UI → 工具/桥 → 测试。

**验收矩阵**：harness +8（序列化往返、未知规则保留、dxf 索引、删除规则）；
E2E `xlsx-conditional` +8（加一条色阶 → 重开仍渲染；删一条 → 消失；`.bak` 存在；
`unzip -t` 通过；Excel 打开不报错由夹具结构断言）；离屏快照。

**风险与回退**：dxf 索引错位（写后重开自检 + `unzip -t`）；Excel 兼容（块顺序按
schema 插在 `sheetData` 之后）；公式规则不求值（只存不渲染）。回退 = 只读渲染。

**依赖与顺序**：批 C。

**已落地（2026-12-14，e37eed67）**：
- XlsxConditionalCore 序列化（cfRuleXML/stylesAddingDXFs/removingRules/apply + 工厂
  + cellName/sqrefString）；SpreadsheetXLSXWriter.patchConditional（.bak/unzip -t/output）；
  桥 POST /documents/xlsx/conditional；Agent editDocument op:"conditional"；查看器
  「Conditional Formatting…」sheet；OFFICE-SUPPORT 更新。
- **验收数字**：harness **7174/0**（+12）；`xlsx-conditional` E2E **18/18**。
- **没有自动覆盖的**：条件格式 sheet 观感；公式规则本地求值（只写不渲染）；
  Excel 真机打开（夹具结构断言 + unzip -t；未装 Office 无可自动化验证）。

**用户场景**：扫描/导出的 PDF 一份几十 MB，发邮件被拒。想压到几 MB 且能看。

**现状依据（MISSING）**：
- EXISTS PDF 批处理只有合并/拆分/提取/旋转：`PDFBatchCore.swift:7-16`。
- EXISTS 页面栅格化能力：`PDFSecurity.swift:100-113`（涂黑时整页重绘）。
- MISSING 压缩：0 处 `compressPDF|downsampl.*pdf|lineariz`。

**设计契约（诚实两档）**：
- `PDFCompressCore`（Foundation-only 参数/结果）：档位 `{rasterDPI: 150|96, jpegQuality:
  0.7|0.5}` 与 `keepText`；输出新文件（不覆盖源），报告输入/输出字节与页数。
- 栅格档：`PDFPage` 按 DPI 渲染成位图 → JPEG → 新 PDF；**文字变图、不可搜索**（界面
  写明）；可选接 Vision OCR 生成可搜索文本层（复用 `SearchablePDFWriter`，P2）。
- 结构档：`CGPDFContext` 逐页复制（保留文字/矢量），只做对象流压缩（收益有限，写明）。
- UI：PDF 查看器/批处理「压缩…」sheet（档位、预估、输出另存）；桥
  `POST /pdf/compress`。
- 三语 + AX。

**实现拆解**：core 参数 → 渲染/写出 → UI/桥 → 测试。

**验收矩阵**：E2E `pdf-compress` 10（生成 5 页含文字 PDF → 栅格档输出更小、页数一致、
`pdfimages`/像素可读；结构档保留可选中文字（PDFKit 抽取）；不覆盖源；坏 PDF 报错）；
离屏快照。

**风险与回退**：体积不降（小文件结构档）；文字不可搜索（选项与提示）；OCR 依赖系统
语言包（P2 可选）。回退 = 菜单隐藏。

**依赖与顺序**：批 C。

**已落地（2026-12-14，dcc5eea9）**：
- PDFCompressCore（三档位/别名/像素尺寸钳制/报告）+ PDFCompressor（栅格档 JPEG 往返
  嵌入 / 结构档 drawPDFPage；写后重开校验页数；输出≠源）+ 桥 POST /pdf/compress +
  查看器导出菜单「Compress…」sheet。
- **验收数字**：harness **7182/0**（+9）；`pdf-compress` E2E **13/13**（含 pdftotext
  断言结构档保留文字/栅格档不可提取）。
- **没有自动覆盖的**：压缩 sheet 观感；OCR 可搜索文本层（P2 未做）；加密输入的密码
  流程只有实现（无 E2E 夹具）。

### ⑧-1 v0.9.22 未验项收口（P0 欠账，非功能项）

- 解锁后补跑 `agent-tool-toggle` 的界面段 13 项、`job-triggers` 的调度投递 2 项
  （锁屏时被 SessionGuard 挂起）。
- 目检 ⑧-3 PPTX 窄窗工具栏、⑤-2 噪声门检查器、⑥-1 裁剪覆盖层（整窗截图）。
- 数字与截图补进 v0.9.22 规划稿/历史。
**已完成（2026-12-15 解锁后）**：
- `agent-tool-toggle` 补跑：先按三态 Picker 更新了过期断言（`36649d70`）——Picker 的
  AXValue 是本地化模式说明，菜单在后台会话不暴露 AXMenu。结果 **16/16 通过、5 项跳过**
  （菜单/确认路径），退出码 3；E83 53/53。
- `job-triggers` 补跑：**12/12**（含「offscreen 回放点到 /hit」「链跑完两步」两条此前
  锁屏跳过的投递检查）。
- **目检并修掉 3 个 UI 缺陷**（截图核对）：
  1. ⑥-1 裁剪：桥/工程恢复的 cropRect 在裁剪工具里不显示覆盖层（要等一次点击）——
     同步本地状态后实拍：暗化外部 + 白框 + 8 手柄 + 320×220 标签（`f6f55473`）。
  2. ⑤-2 噪声门：音频处理检查器向下弹出只剩 117pt，噪声门以下被裁——改向上弹出 +
     ScrollView 后实拍 481pt，降噪/噪声门/阈值/区域/EQ/压缩器/限制器全部可见
     （`cf87fcef`）。
  3. ⑧-3 PPTX 窄窗：900pt 窗口下按钮收进「更多」，颜色/显示备注/导出 PDF 正常。
- 另：任务卡 DAG 依赖 chip/「等待依赖完成」、条件格式 sheet、变体对比 sheet（两栏
  diff/正在显示/使用/交换）、联动片段链环角标、「导入图片序列…」入口均实拍正常；
  任务编辑器与划词设置页仍未成图（任务编辑 sheet 要侧栏窗口；设置页在标签页内是
  unsupported URL，需菜单开设置窗）。
- 回归：`image-crop` 14/14、`video-audio-fx` 23/23、harness 7209/0、Debug 零警告。

### ⑧-2 PSD / 帧动画接 cropRect（P2）

v0.9.22 的非破坏裁剪只在普通图片导出与批量生效；PSD 导出仍全画布，帧动画
`FrameAnimationExport` 直接合成图层、不读 `cropRect`。改为：
- `PSDWriter.export` 按文档 `displaySize` 裁每个图层（或导出前 `flattenCrop` 到副本）；
- `FrameAnimationExport` 每帧合成后按 cropRect 裁；
- E2E `image-crop` +4（PSD 页尺寸、GIF 帧尺寸）。

**已落地（2026-12-14，ae9d360d）**：PSDWriter 合成/图层/栅格蒙版/矢量蒙版（先全画布
栅格化再裁）/调整层尺寸按 cropRect/displaySize；FrameAnimationExport 每帧按
croppedForExport 裁。`image-crop` E2E **14/14**（+3：PSD/GIF/APNG 均 100×60）。

---

## 可选轨道

### ⑩ DPP 持续完善

**盘点**：契约/Studio/spec/SDK/桥/测试无缺口（`DPP-IMPLEMENTATION-STATUS.md`；规范托管
仍是部署动作）。
**本版取一件**：逐动作审批目前只持久化 allow（`DPPActionApprovals.swift:13-80`），
没有 per-action deny；补 `deny` 持久化并让闸门在 allow 之前检查 deny（与工具级 deny
同序思路相反：站点动作 deny 应压过 allow）。harness +4；`dpp-forms` +2。无协议变更。

**已落地（2026-12-14，eaf138e6）**：DPPActionApprovalCore（allow/deny，deny 压过
allow、frameHost 维度独立）+ DPPActionApprovals decision/denies/deny + 闸门 allow 前
检查 deny 直接拒绝 + 桥 POST /dpp/action-approvals/deny 与 GET decision 字段。harness
**+5**、`dpp-forms` E2E **19/19**（+4）。

### ⑪ Website 定期更新

发版日清单：版本/构建、下载链接与 SHASUMS、What's New 0.9.23 亮点与截图、
sitemap/llms.txt；DPP spec 无变更；部署仍手工。

**状态（2026-12-15）**：发版日执行；DPP spec 无变更（不触发部署）。

### ⑫ desire-tools（Rust 扩展）

**⑫-1 邮件附件提取 + 落盘（P1）**：`extract` 目前只回附件名/大小，字节被丢弃
（`lib.rs:160,1626,1891`）。`document` 增加 `attachmentsDir` 选项：把 eml/msg/mbox
的附件写到目录（sanitize 文件名、拒绝 `..`/控制字符、重名追加 `-1`、不覆盖），JSON
回 `{name, path, size}`；Swift 新增工具 `saveEmailAttachments`（审批 sideEffect）与桥
`POST /documents/email/attachments`；`email-extract` +3、`sidecar` +3、crate 测试 +3。
不新增依赖（复用 MIME 解码）。

**已落地（2026-12-15，0e6ffb8e）**：extract `attachmentsDir`（eml/msg/mbox 附件字节落盘：
消毒命名、重名 -1、不覆盖；msg 读 PT_BINARY 3701 流；JSON 带 path/data 不进 JSON）+
工具 `saveEmailAttachments`（默认 email-attachments，sideEffect 审批）+ 桥端点。
crate **38 tests** 全过（+3）、`sidecar` **58/58**（+3）、`email-extract` 通过（+5）。
**清理**：工具与桥仍复用同一 sidecar 解析（解析后附件字节只在落盘时给出）。

---

## 统一验证矩阵

| 条目 | harness | 定向 E2E | agent-eval | 离屏 / AX |
|---|---|---|---|---|
| ①-1 | +10 | `reading-list-cache` 10 | — | 面板进度条 |
| ②-1 | +12 | `agent-variants` 16 | E89 | 对比 sheet + 切换条 |
| ②-2 | +10 | `agent-json` 12 | E90（可选） | — |
| ③-1 | +8 | `selection-actions` 10 | — | 划词条快照 |
| ④-1 | +10 | `task-triggers` +6 | — | 节奏 Picker |
| ④-2 | +14 | `task-dag` 14 | E91（可选） | 任务卡片 |
| ⑤-1 | +12 | `video-linked-clips` 12 | — | 时间线链接高亮 |
| ⑤-2 | +8 | `video-image-sequence` 8 | — | 素材菜单 |
| ⑥-1 | +10 | `image-shape-boolean` 12 | — | 布尔菜单 |
| ⑦-1 | +8 | `xlsx-conditional` +8 | — | 条件格式 sheet |
| ⑦-2 | 0 | `pdf-compress` 10 | — | 压缩 sheet |
| ⑧-1 | — | 补跑两个套件 | — | 三张整窗截图 |
| ⑧-2 | — | `image-crop` +4 | — | — |
| ⑩ | +4 | `dpp-forms` +2 | — | — |
| ⑫-1 | Rust 测试 +3 | `sidecar` +3、`email-extract` +3 | — | — |

**登记**：新定向区进 `tests/targeted.json`；E89–E91 进 `tests/agent-eval.py` 的 CASES
并过 `check-eval-registry.py`；新工具 `saveEmailAttachments` 同步
`tests/fixtures/tool-names.txt`（`check-capture-actions.py --fix`）；用户可见行为用
`python3 scripts/changelog.py add <Type>`；当版亮点进 `WhatsNewCatalog`（≥3 条三语）。

---

## 批次与依赖

- **批 A（旗舰）**：②-1（模型 → Store → 请求 → UI → 导出）。
- **批 B（编排）**：④-1、④-2、⑤-1、⑤-2（调度器 + 时间线，一起构建）。
- **批 C（专业工具）**：⑥-1、⑦-1、⑦-2（几何/Office 写回，独立构建）。
- **批 D（Agent 周边）**：②-2、③-1、①-1、⑩、⑫-1。
- **批 E（收尾）**：⑧-1 欠账、⑧-2、⑪。
- 每批独立构建（Debug 零警告）、每项一个已验证提交；开发期只提交不推送。

依赖：②-1 → ②-2（变体进 JSON）；④-1 → ④-2（同一编辑器）；⑦-1 依赖 v0.9.22 的
`XlsxConditionalCore`；⑤-2 依赖 ⑤-1 的片段模型（可独立）。

---

## 发版闸门（按 2026-12-13 口径）

- **功能项验收在落地时完成**：只跑自己的定向检查 + harness，数字记进本稿。
- **调度前**：`scripts/release-gates.sh 0.9.23`（Release 增量零警告 + 冒烟，全自动
  约 8 分钟）→ 回执提交；`release.sh` 未见有效回执拒绝调度。
- **按需闸门**：本版改会话消息模型/请求组装（②-1/②-2）、调度器（④）、视频时间线
  （⑤）→ 点名 `--only 190,agentEval`；`--only perf` 仅当动了 WebView 创建/页面
  生命周期（本版不预判）。
- harness / Rust（fmt + clippy + 测试）/ What's New 由 `release.sh` 自带。
- 本地化闸门：本版新文案多，必须跑 `check-localization-coverage.py`。
- 只在用户说「发」之后调度；runner 固定 `xcode-27`。

### v0.9.23 闸门回执（2026-12-15）

- 回执：`tests/.release-gates-0.9.23.json`，钉在 `d43d027b`，提交 `15e00273`
  （`check-gate-receipt.py 0.9.23` 通过）。
- releaseBuild：增量 Release 构建零警告；smoke：48/48。
- `--only 190`：**190 项全过**（ALL PASS 190）。
- `--only agentEval`：**269/269 通过**（含 E89 答案变体；E90/E91 未写，非遗漏）。
- perf / harness：`not_run`（perf 未动 WebView 创建/页面生命周期；harness 由 release.sh 自带，
  本版过程值 7209/0）。
- Rust：`scripts/check-rust.sh`（fmt + clippy + 测试）绿。
- 待用户明确说「发」后才合并 main 并调度云端。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：`feat/v0.9.23` 合并 `main`；发版提交 `70523636`
- 发版提交/构建号：`70523636` / 构建 **664**
- 云端 run：`49386264307`（双架构 clean Release 零警告 + Rust 质量门 + 发布作业，四作业全绿约 98 分钟）
- tag/资产/SHA-256：tag `v0.9.23` → `70523636`；arm64 zip 67,831,244 B `d817b6ffabddc1ab725cb66c211c6a0c58109258bcbb56352a8767001ab8ed8a`；x86_64 zip 70,867,060 B `0973e2578f81f5d45210c545720a9460c071fba6e3f30af46e81ffbaaeeaf04e`；delta arm64 8,505,648 B `68450522b43173d1f6fa75b9a3907b09a8b9cecd12c1e281eab1d6e91aa868ec`；delta x86_64 9,332,955 B `af8ebf5b9b11b806742379e7ba58b59630e63810f51273a8261f863561ce8efb`；SHASUMS256.txt 424 B；arm64 资产 `ditto -x -k` + `codesign --verify --deep --strict` 通过，Info.plist 0.9.23 / 664
- harness：7209/0（开发期）；`release.sh` 自带重跑通过
- agent-eval（E89–E91）/定向 E2E：E89 51/51，agent-eval 269/269（回执）；E90/E91 未写（欠账）；定向 E2E 数字见 0.9.23 摘要行
- 190 / 冒烟 / perf（回执逐项；`not_run` 的写原因）：190 190/190；Release 增量冒烟 48/48；发布包 arm64 冒烟 48/48；perf skipped（未改 WebView 创建/页面生命周期）
- clean build：云端 arm64 + x86_64 clean Release 零警告；本地 Release 增量零警告
- 未跑项与原因：perf 按需未跑；E90/E91 可选未写；v0.9.23 新面板/sheet 部分目检未成图（任务编辑器 sheet/划词设置页）
- 裁剪项与原因：无

---

## 附：候补池（本版不做，下一版从这里取）

| 候选 | 状态 | 证据 | 量级 |
|---|---|---|---|
| 鼠标手势自定义 + 开设置回溯已开标签 | PARTIAL | 五条固定轨迹（`MouseGestureTrail.swift:8-24`）；`Tab.init` 才挂 | S–M |
| 平滑滚动 / 双指灵敏度 | MISSING | 0 命中；WebKit 系统默认 | M |
| 纯文本缩放（只放大文字） | MISSING | 只有 pageZoom + 最小字号 | M |
| 动图导入为帧图层 | MISSING | 载入只取第一帧（`ImageTransforms.swift:193-200`） | M |
| 自动对齐旋转/缩放 | PARTIAL | 平移 SAD（`LayerStackCore.swift:52-95`） | M–L |
| 内容识别填充升级（PatchMatch） | PARTIAL | 相邻矩形克隆（`ImageEditorRaster.swift:1484-1505`） | L |
| 去闪烁 / 去隔行 | MISSING | 0 命中 | M |
| 视频防抖 | SPIKE 未过 | 估计器不可靠；已知轨迹 74.9%（`docs/SPIKE-VIDEO-STABILIZE.md`） | L（重做） |
| 嵌套序列 / 10-bit HDR | MISSING | — | XL / M–L |
| DOCX 域代码 / 文本框 | PARTIAL | 明确只读（`DocxParagraphCore.swift:7-48`） | M |
| 表格大表虚拟化（>5000 行） | PARTIAL | 硬上限 5,000×100（`SpreadsheetViewerView.swift:157-160`） | M–L |
| PDF 对比 / 内容流级涂黑 | MISSING / PARTIAL | — / 整页栅格化（`PDFSecurity.swift:82-113`） | L / L–XL |
| 白板自由画布 | MISSING | 有序块列表（`WhiteboardSpec.swift:4`） | L |
| 应用内评估运行器 | PARTIAL | 只有夹具导出 | M |
| persona 作为子代理/crew 角色 | MISSING | `spawnSubagent` 只收 task/maxSteps/isolated | M |
| 会话查找覆盖思考/工具参数与归档跳转 | PARTIAL | `AgentMessageSearch.swift:8-17` 只扫 content | S–M |
| 压缩归档回合不可交互 | PARTIAL | 归档命中只给 5 条纯文本（`AgentPanel.swift:1148-1171`） | M |
| 剪贴板触发 | 只差接线 | 轮询已有；隐私边界未定 | S + 设计 |
| webhook 触发 | MISSING | 只有 folder/deeplink/feed | S |
| 600s/2h 只有偏好没有设置 UI | PARTIAL | `BackgroundAgentRunner.swift:98-116` | S |
| 扩展商店 / 真 Service Worker | PARTIAL | 本地导入 + 常驻 webview | XL / L |
| 仍依赖前台的旧用例 | PARTIAL | `release-smoke.py:205`、`imagepro-e2e.py:85`、`capture-e2e.py:182`、E23/E28/E56–59 | M |
