# v0.9.30 规划稿（2026-12-16，详细设计版）—— 输入有约束，自动化有凭据，编辑可复用

> **状态**：**已发版**（2026-12-16，tag `v0.9.30` → `1e235233` / 构建 **671**，本地双架构稳定签名发布；七项各自提交，闸门回执 `f2eb19cd`，见文末发版记录）。**分支**：`feat/v0.9.30` 实施，`release/v0.9.30` 冻结并推 tag，已 ff 合回 main 并推送。
> **基线**：最近已发版为 v0.9.29（tag `v0.9.29` → `2b08fc26` / 构建 **670**，2026-12-16 本地双架构稳定签名）；生产源码分析基线 `5976e7b1`，当前文档基线 `main` / `89aa3f66`（分析提交后又对齐 v0.9.29 发版记录，除发布冻结与文档外无生产源码差异）。本稿不改变已发布内容；版本继续使用 patch 段：0.9.29 → 0.9.30。
> **主题**：① 过滤订阅清单迁移；② 站点工具策略迁移；③ 工作流 2.5 类型化参数（旗舰）；④ 工作流 Webhook 签名、防重放与轮换；⑤ VideoPro 轨道混音快照；⑥ ImagePro 透明边自动裁切；⑦ XLSX 冻结窗格实际显示。
> **交付清单（实际已运行）**：`filter-list-manifest` 24/24、`agent-policy-transfer` 23/23、`workflow-input-types` 25/25、`workflow-hook-signing` 40/40、`video-mix-snapshots` 22/22、`image-alpha-trim` 27/27、`sheet-frozen-panes` 31/31；均已在 `tests/targeted.json` 登记，实际数字见 §10.1。
> **最终闸门**：`scripts/release-gates.sh 0.9.30` 回执 `f2eb19cd`：Release 增量构建零警告、冒烟 **48/48**；`release.sh` 自带 harness **7954/0**、What's New/本地化/路由/Rust 门全过；`release-local.sh` 双架构 Release 0 警告、稳定签名、上传与 digest/解包/签名校验通过；详见文末发版记录。
> **不做**：表达式执行器、工作流断点续跑、远端公网监听、自动授权导入策略、视频声像/总线/实时电平表、HDR/嵌套序列、RAW/PatchMatch/超大图分块、公式重算与 50k 表格、PDF 内容流涂黑、新同步域。

> **阅读导航**：§0–10 为范围与基线；§11 为产品主线；§12–13 为工作流详细设计；§14–18 为其余五项交互与实现契约；§19–21 为兼容矩阵、文件地图与验收；§22 为设计评审记录；§23–25 为协议样例、检查记录与分析勘误；§26–31 为第二轮完善（分析映射与五维证据、第 0 天 Go/No-Go、跨条目错误码与协议、各条目补完、跨版本引用机制、DoD）。

> **七主题专项报告**：[总览与独立报告入口](ANALYSIS-THEMES-2026-12-16.md)，其中ImagePro本次源码复核将自动裁边收窄为复用既有非破坏裁切。

> **配套分析**：[后续改进分析报告](IMPROVEMENT-ANALYSIS-2026-12-16.md)：评估本版取项的价值与结构风险，并提供后续版本参考；不替代本稿交付范围。
>
> **后续版本参考**：[后续版本规划参考（0.9.31+ 候补池）](ROADMAP-BACKLOG.md)：按分析候选 ID 维护跨版本候补、相对阶段、建议主题与取项检查；非承诺，后续规划须引用候选 ID 并先复核源码。

## 0. 主题地图与容量

现状依据均相对 `apps/macos/Desire/`；行号以基线为准。EXISTS 表示已有能力，PARTIAL 表示本版补齐已有链路。没有把候补池当作缺失证明。

| 主题 | 现状成熟度与本版落点 | 下一版候补 | 分析候选（详见 §26） |
|---|---|---|---|
| ① 浏览器基础 | 高；自定义 ABP 订阅已交付，本版补订阅清单导入导出 | 本地规则文本打包迁移 | B-04（本版）→ B-02/B-03/B-01/B-05 |
| ② Agent 基础 | 高；站点策略已能逐项配置，本版补可预览的批量迁移 | 会话分支树、应用内评估运行器 | A-05（本版）→ A-01/A-02/A-04 |
| ③ 浏览器 + Agent | 高；工作流参数仍统一字符串，本版补类型约束与表单 | 中断续跑、有限表达式 | F-01（本版）→ F-02/F-03/F-04 |
| ④ 替人干活 | 高；任务 Webhook 已签名，工作流 Webhook 补同等级凭据 | 调度运行窗口增强 | W-01（本版）→ W-02/W-03/W-06 |
| ⑤ VideoPro | 高；已有 solo/mute/gain，本版补项目内混音快照 | 声像技术验证、总线 | V-03（本版）→ V-02/V-04/V-01 |
| ⑥ ImagePro | 高；已有分层裁切，本版补透明边界计算与预览 | RAW 开发、CMYK 软校样 | I-01（本版）→ I-02/I-03/I-04 |
| ⑦ 办公 | 高；冻结配置可读写，本版让查看器真正显示 | 大表只读流式加载 | O-01（本版）→ O-02/O-03/O-04 |

**范围守卫**：P0 = 类型化参数 + Webhook 签名；P1 = 其余五项。细化后预计 12–18 个工作日，见§21；仅为容量估算。超出容量先裁混音快照，再裁过滤清单迁移；冻结窗格若需要重写表格布局则整项顺延，禁止只保留设置入口却宣称已支持。每主题最多一项；不以凑足七项降低验收要求。

**分析约束（2026-12-16 第二轮）**：本稿逐项对应候选 B-04 / A-05 / F-01 / W-01 / V-03 / I-01 / O-01，并把跨模块 R1（统一输入契约）、R2（凭据生命周期）作为 P0 主线，R3（图片对象保持性）、R4（冻结四区与原始坐标）作为前置原型；分析报告不是 MISSING 证明，实施前按 §27 重新取证。本版同时包含三项结构改造（签名秘密库、图像对象/导出语义、表格四区布局），风险不能简单相加：固定裁剪与整项顺延规则，不以字段或入口存在冒充执行完成（§26 五维证据）。每项一个所有者，不复制其他入口的权限/解析逻辑。

**已拍板依据**：沿用版本规范中用户 2026-12-13 的「只测改过的、全自动」及 2026-12-16 的本地发布默认轨道。以下产品选择是本稿建议，尚非用户已批准的决定。

**开放问题与建议默认**：策略导入默认保留本机冲突项，用户逐项选择覆盖；类型化参数先提供 string/number/boolean/enum/url 五类；混音快照仅存项目内；过滤清单只迁移 URL 订阅与开关，本地规则文件仅提示需单独导入。上述决定均已写入具体契约，实施前可整体调整。

## 1. ① 过滤订阅清单迁移（P1 · S）

**用户场景**：换电脑或分享订阅配置时，不必逐条复制 URL。

**现状依据（PARTIAL）**：`Features/ContentBlocking/FilterListStore.swift:247` 的 `addCustomList`、`:281` 的 `importCustomList`、`:325` 的 `removeCustomList` 已有添加/本地导入/删除；`:69,105` 持有并读取自定义定义。`FilterListCore.swift:44` 的来源模型已有 url/local。现有本地 ABP 导入不能当成订阅清单迁移。

**设计契约**：设置 ▸ 内容拦截 ▸ 自定义列表新增「导出订阅清单 / 导入订阅清单」。JSON `schemaVersion:1`、`subscriptions:[{name,url,enabled}]`，仅 URL 来源，不导出缓存、更新时间和编译产物；本地来源显示遗漏数量。导入上限 100 条/256KB，先预览新增/重复/无效；按规范化 URL 去重（保留 path/query 语义），重复项默认不覆盖。导入只保存定义且保持禁用，用户选择「按清单启用」后才允许拉取/编译；避免导入即联网。拟桥 `GET /filters/manifest`、`POST /filters/manifest {op:preview|apply,...}`，apply 必须携带已校验内容，不能盲信前次预览。

**实现拆解**：Foundation-only `FilterListManifestCore` 编解码/去重/计划 → Store 原子应用及失败回退 → 独立预览 Sheet → 定向夹具。模型独立文件，不继续堆进 Store。

**验收矩阵**：核心覆盖版本错误、坏 URL、重复、超限；定向 ≥12 检查导出无本地路径/缓存、预览不落盘不请求网络、默认导入禁用、重复不增殖、部分无效不偷偷应用；离屏快照检查预览计数。

**风险与回退**：订阅 URL 可能包含查询凭据，导出前显示完整来源并提示用户检查；禁止后台分享。仅增加迁移入口，保留逐项管理路径；写文件覆盖先 `.bak`。

**依赖**：复用 v0.9.29 的 URL 校验及编译生命周期，批次 B。

## 2. ② 站点工具策略迁移（P1 · M）

**用户场景**：在另一台设备重建站点工具权限前，先看哪些规则会放宽或收紧。

**现状依据（PARTIAL）**：`Features/Agent/ApprovalPolicyStore.swift:15` 存储规则；`:46` 的 `addRule` 已按 tool/host upsert，`:73` 的 `removeRules` 支持定点删除。现有 resolver 和站点三态都复用；本版只新增传输和审阅层。

**设计契约**：能力页新增 JSON 导出/导入；`schemaVersion:1,rules:[{toolName,host,decision}]`，只迁移 host 非空的 allow/deny，不迁移全局档位、访问档、历史、审批回执。预览逐条标新增/冲突/未知工具/非法 host；≤500 条/512KB；未知工具阻止该条应用，不自动创建虚假能力。默认保留冲突、导入 deny；allow 必须在预览中逐条选中，最终一次本地应用。导入不改变 forceConfirm、DPP deny 等既有上层守卫。拟桥 `/approvals/policy/transfer`：export/preview/apply；apply 不接受未显式选中的 allow，重新校验工具和计划摘要，过期则拒绝。

**实现拆解**：`ApprovalPolicyTransferCore` 纯计划 → Store 批量单次持久化/备份 → 预览 Sheet → 桥与定向登记。

**验收矩阵**：核心测归一化、冲突、未知工具、上限；定向 ≥16 验默认不放宽、全局不变、非法批次无部分写、allow 选择有效、forceConfirm 不被覆盖；快照核对风险标识。变更不触及 Agent 回合核心。

**风险与回退**：不从文件自动执行授权；用户主动导入和本地确认才修改策略。保留应用前规则备份，一次恢复；ask 仍表示删除站点覆盖，不另造持久规则。

**依赖**：现有工具目录和 host resolver，批次 B。

## 3. ③ 工作流 2.5：类型化参数（P0 · 旗舰 · M）

**用户场景**：让同事运行工作流时选择枚举、勾选布尔值，输入错误在导航或填表前被拒绝。

**现状依据（PARTIAL）**：`Features/Workflows/Workflow.swift:31-37` 的 Input 只有名字/说明/字符串默认值/required/sensitive；`WorkflowInputsCore.swift:73` 校验声明、`:117` 的 resolveInputs 只检查未知名、长度与 required。`WorkflowWebhookCore.swift:60` 已把 JSON 标量规范为字符串；不重做参数传递。

**设计契约**：Input 新增 `type:String?`、`choices:[String]?`、`minimum:Double?`、`maximum:Double?`；全部 Optional + 手写 decodeIfPresent，旧文件 nil=string。支持 string/number/boolean/enum/url；不做表达式或脚本。运行时仍产出 `[String:String]`，插值协议不变。number 仅有限十进制数（禁 NaN/Infinity，明确拒绝科学计数法），按数值比较范围；Webhook的typed number必须字符串传输，精度与语法见§12.4；boolean 仅 true/false；enum 1–32 个不重复非空项，每项 ≤100 字，精确匹配；url 仅绝对 http/https、禁止 userinfo，校验通过不代表站点获权。可选参数空值保留为空串；有默认值则必须符合声明。敏感参数继续禁止默认值、后台触发和模型工具提供。

编辑器显示类型及适用约束；运行 Sheet 按类型生成输入控件。手动、工具、桥、定时和 Webhook 共用同一 resolver，在任何副作用之前验证；错误只带字段名与错误码，不回显值。扩展既有 `/workflow/edit` 的 inputs 与 `/workflow/list`，不新增平行运行器。

**实现拆解**：纯声明/数值语法校验 → 模型兼容解码 → Store/Player 统一预检 → 编辑和运行 UI → 桥/工具说明/定向。

**验收矩阵**：核心覆盖五类型、边界、非法默认值、旧 JSON；定向 ≥24 检查五入口一致、坏参数零导航、值不进历史、枚举控件和敏感限制。新增评估用例在实施时查 CASES 后分配编号，禁止预占不存在的编号；仅跑新增用例。

**风险与回退**：旧版会忽略类型约束，导出/降级说明必须提示；不宣称跨版本约束一致。修改类型不能偷偷保留非法默认值；校验失败阻止保存。旧字符串工作流行为保持。

**依赖**：作为 A1 先行，签名项 A2 复用其 payload 校验。

## 4. ④ 工作流 Webhook 签名、防重放与轮换（P0 · M）

**用户场景**：本机脚本触发工作流时，能识别可信发送方，并在轮换密钥期间不中断任务。

**现状依据（PARTIAL）**：`Features/Workflows/Workflow.swift:39-42` 的 Webhook 只有 token/enabled；`Features/Agent/WebhookTriggerServer.swift:227` 的任务路由已验签，`:306-346` 的工作流路由直接解 payload 并接受运行。`WebhookSignatureCore.swift` 已有时间戳、HMAC 与 replay 逻辑，本版复用而非另写算法。

**设计契约**：Webhook 扩展可选签名配置，管理动作 enable/disable/rotate/retire/set；扩展现有 `/workflow/webhook`，秘密不在 list/state/快照/日志中返回。确定复用 AppSecretsVault 并保存秘密引用，不复用任务trigger明文字段；具体字段、事务与导出规则见§13。新增配置默认开启时间戳，旧 token-only hook 保持兼容且清楚显示「未签名」。`X-Desire-Signature-256` 签 `<timestamp>.<raw body>`，`X-Desire-Timestamp` ±300 秒；轮换默认宽限24h，上限168h，retire 立即失效。

先验签、后解析/预检/占并发。401 通用体；错误签名不占重放缓存；已通过验签但因 busy 返回429的请求允许稍后重试，只有接受202时消费 replay key。重放缓存按工作流身份命名隔离、TTL600秒/上限2048，与任务 ID 不混淆；缓存为内存态，明确重启不保证窗口内去重。仍只监听回环、16KB、单流单飞和全局4并发。

**实现拆解**：审阅现有签名/存储 → 纯状态与验证 helper → 路由接线与原子接受 → 管理 Sheet → 伪发送器定向。

**验收矩阵**：≥22 覆盖错签/过期/未来时间/重复/当前旧密钥/retire/轮换零宽限/忙碌重试/跨任务隔离/旧配置。使用测试密钥和封闭实例；不触达外部服务。

**风险与回退**：时钟漂移返回可诊断原因但不泄漏密钥；disable 签名必须显式确认将降级 token-only，不能默默关闭。删除/禁用 hook 清相关缓存和秘密引用；保留原任务签名定向回归。

**依赖**：A1 之后 A2；不开放公网、不新增触发副作用类别。

## 5. ⑤ VideoPro 项目内轨道混音快照（P1 · S–M）

**用户场景**：在「人声突出」和「音乐突出」两套轨道音量间比较，随时恢复上一套设置。

**现状依据（PARTIAL）**：`Features/VideoPro/TimelineCore.swift:130-177` 已有 solo/gainDB 与修改函数；`VideoEditorStore.swift:1111` 的 setTrackGain 接入 Store。现有片段 audiofx preset 与轨道混音快照不同，本版不重复 EQ/响度预设。

**设计契约**：项目内 `mixSnapshots` Optional，≤12 个，名称1–60字；每项按 track UUID 存 muted/solo/gainDB。保存/重命名/删除/应用；缺失轨忽略并计数，新轨保持当前设置，不按轨道名字猜配。应用先完整校验，一次 commit/undo；不复制片段、FX、自动化包络。拟 `videoEditor action:mixsnapshot op:list|save|apply|rename|remove`，复用 session/file 寻址。UI 位于混音区域菜单，不增加播放回调负担。

**实现拆解**：Foundation-only 计划/校验与独立模型 → Store → 菜单/列表 Sheet → 定向。

**验收矩阵**：≥14，覆盖旧工程、UUID匹配、删轨/新增轨、坏增益不部分写、一步撤销、保存重开；以既有音频混音定向中的小样验证应用后导出可闻轨正确。

**风险与回退**：快照不持有音频资源，不引入实时渲染；Optional 手写解码；移除入口不影响原 solo/mute/gain。

**依赖**：C1 独立批次，可第一顺位裁剪。

## 6. ⑥ ImagePro 透明边自动裁切（P1 · M）

**用户场景**：抠图或导入 PNG 后，一次裁去四周透明空白，并可先预览边界。

**现状依据（PARTIAL）**：`Features/ImagePro/ImageEditorDocument.swift:2307` 已有导出裁切，`:2312` 有分层 crop(to:)；本版新增合成图 alpha 包围盒计算。现有手动裁切、选区边界和 PSD 图层导出裁边不等于画布自动裁切。

**设计契约**：菜单「裁去透明边…」，阈值0–254默认0，padding 0–1024像素默认0；扫描当前可见合成结果，以 alpha>阈值判内容。预览返回像素 rect/空白/无需变更，确认才改文档；全透明维持原画布并提示。一次undo，复用既有setCrop设置cropRect，保留canvasSize及所有对象位置；显示预计导出尺寸，不迁移对象坐标。动图文档本版拒绝，避免只扫描当前帧损坏其它帧。拟 `image/edit action:trimAlpha mode:preview|apply`，返回尺寸和rect，不自动保存源文件。

**实现拆解**：`ImageAlphaBoundsCore` 纯 RGBA 边界函数 → 后台分块扫描/取消/文档版本校验 → Document.setCrop非破坏应用（保留对象与画布数据；见§17及§25勘误）→ Sheet/命令 → 定向。

**验收矩阵**：≥16，角点/半透明/全透明/padding/clamp/带蒙版文字形状/隐藏层/undo/扫描期间文档变更/动图拒绝；比较裁前后内容像素。100MP以内分块读取，不额外分配一整份 RGBA；超既有画布护栏拒绝。

**风险与回退**：不使用flattenCrop/crop烘焙路径；优先验证setCrop在显示、导出和工程恢复中的一致性，不为本项重写共同几何管线。预览不改工程，失败不落部分变更。

**依赖**：C2 独立，需先读 MODULE-IMAGEPRO。

## 7. ⑦ XLSX 冻结窗格实际显示（P1 · M）

**用户场景**：打开他人设置冻结首两行、首两列的宽表时，滚动仍能看到相应标题。

**现状依据（PARTIAL）**：`Features/Agent/SpreadsheetStructureCore.swift:111-112` 读取 xSplit/ySplit，`:332-344` 写 pane；`Features/Browsing/SpreadsheetStructureSheet.swift:182-198` 可编辑配置。但 `SpreadsheetViewerView.swift:738-760` 仅 Section pinned header 和横向 offset；结构持久化存在，显示尚未按冻结计数实现，不能规划成「新增冻结文件支持」。

**设计契约**：只对 XLSX 支持现有 frozenRows/frozenColumns，坐标按工作表原始行列（首行属于原始第一行）解释，行号栏独立常驻不计列数。固定区域与滚动区域共享列宽/行高及选择状态；冻结本身不复制或重排数据。冻结模式下排序/过滤仅作用于非冻结数据区，用户界面明确说明，关闭冻结恢复原行为。跨冻结边界的合并单元格先采用可访问的降级显示并提示，不改源合并结构；如无法保证点击/编辑唯一性则整项顺延。CSV/TSV 沿用现有首行显示，不伪装保存冻结元数据。

**实现拆解**：Foundation-only `SpreadsheetPaneLayoutCore` 分区映射/裁剪 → Viewer 状态协调（逻辑放 Store/独立协调类型）→ 四区渲染复用单元格 → AX/离屏几何检查。不新增文件写出引擎或独立缓冲副本。

**验收矩阵**：≥16，0/1/多行列、横纵滚动后坐标、点击编辑原始单元格、排序过滤边界、合并降级、20k行窗口化、保存重读不改未编辑XML；离屏验证固定区域几何，不能仅断言 JSON 有 frozenRows 就算显示验收。

**风险与回退**：多视图可能重复渲染/编辑；保持单一 cell identity，范围以实际载入行列裁剪；冻结区超过可用视口50%时降级普通滚动并提示，不更改文件值；详见§18。布局复杂度失控则整项顺延。

**依赖**：D 独立批次，先验证布局原型再承诺最终支持范围。

## 8. 可选轨道与贯穿

- **⑩ DPP**：本版无 DPP 核心变更。实施收口盘点适配器契约/Studio/spec/SDK/桥/测试；只运行相关一致性静态检查一次并记录。动作试跑继续候补。
- **⑪ Website**：仅当 v0.9.30 实际发版时同步版本、下载、SHA、亮点和安装说明；规划阶段不改线上版本或提前部署。
- **⑫ desire-tools**：本版无 Rust 新工具/提取器；优先消化工作流和编辑体验，不为格式数量新增低价值分支。若后续纳入必须单独补设计/目录/sidecar定向。
- **⑧ 可靠性**：每项随交一次自己的定向验收，实际数字回填，不重复跑已绿检查。所有启动一律 launch-hermetic + e2e_guard，核对用户偏好前后指纹、startup隔离四项；不借前台、不碰安装版。环境不足自动跳过并记原因，不能算通过。
- **⑨ 可发现性**：新 UI 三语/AX/离屏快照；新增桥 ep 文档、check-routes、工具夹具与能力页同步。定向名称实施时登记 targeted.json；评估编号核对 CASES。用户可见变化进入 Unreleased，WhatsNew至少三条三语；规划本身不写成已交付。

## 9. 批次、统一验收与发布

| 批次 | 内容 | 出口 |
|---|---|---|
| A1 | 类型化参数 | 核心/harness + 定向 + Debug build，一项提交 |
| A2 | 工作流 Webhook签名 | 签名/任务回归 + 定向 + Debug build，一项提交 |
| B | 过滤清单、策略迁移 | 两项各自预览/落盘验收、各自构建和提交 |
| C | 混音快照、透明裁切 | 项目往返/撤销/像素证据，各自构建和提交 |
| D | 冻结窗格 | 几何/编辑/大表证据，独立构建和提交 |
| E | 文档与可发现性 | 三语、桥路由、工具目录、亮点和实际数字收口 |

每项核心新增文件加入 harness SOURCES；只跑有关定向。所有原地写文件先 `.bak`，OOXML 写后 `unzip -t`，新增持久字段 Optional + decodeIfPresent；Model/Store/View 分层。A2改路由需先读启动/Agent相关架构决策，不因加入传输能力重写回合循环。

发版默认 `scripts/release-gates.sh 0.9.30`（Release增量构建+后台Release冒烟）；harness/Rust/What's New由release.sh自带。190/agent-eval是否全量在落地后按实际改动面判断：若触及运行路径则按规范跑一次，不能以规划时声称“不触核心”免除；纯参数/路由功能先用自身定向与新增评估。性能只在改启动/页面生命周期时点名，表格/图片使用本项预算检查。警告记录非阻塞，未clean build不称零警告。

## 10. 实际记录

- 2026-12-16：完成基线与源码取证，仅新增规划及入口索引；尚无实现、定向成绩、发版回执。
- 规划验证：七项固定结构与入口索引检查通过，`git diff --check` 通过。默认 xcodebuild 首次因 active developer directory 指向 CommandLineTools 未执行；指定 Xcode 后因缺少团队 Mac Development 私钥证书失败。随后 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire CODE_SIGNING_ALLOWED=NO build` 成功（Debug 增量编译，不代表签名或 Release 验证；日志 `/tmp/desire-v0930-plan-build-unsigned.log`）。规划没有启动应用或改用户偏好。


### 10.1 实施记录（2026-12-16）

**状态**：七项全部落地并各自提交在 `feat/v0.9.30`；实施完成（随后已按用户「发」完成发版，见文末发版记录）。基线：`main` `df5ad3f4`（文档规划提交）；开发分支本地提交未推送。

| 条目 | 提交 | 定向验收 | 实际结果与五维证据（声明/配置 → 执行接线 → 用户可见结果 → 持久化/重开 → 异常恢复） |
|---|---|---|---|
| ③-1 工作流 2.5 类型化参数（P0 旗舰） | `17f747f7` | `workflow-input-types` | **25/25**。`Workflow.Input` 新增 Optional `type/choices/minimum/maximum`（手写 `decodeIfPresent`/`encodeIfPresent`）；`WorkflowInputsCore` 声明校验与 resolver；手动表单/步骤编辑、`/workflow/run`、离屏/定时、工作流 Webhook、任务五入口统一；输入类型控件/枚举 Picker/布尔三态/敏感 SecureField；坏类型/坏默认/坏范围/未知类型/敏感默认拒绝，非法 Webhook 值 400 `error`+`errors` 行且零导航、不写历史/日志/结果值；Webhook typed number 必须 JSON 字符串（`numeric-input-requires-string`），旧无 type 输入保持 string 兼容。 |
| ④-1 工作流 Webhook 签名/防重放/轮换（P0） | `8ee24f43` | `workflow-hook-signing` | **40/40**。`WorkflowWebhookSecret` 与 `AppSecretsVault` 独立记录（current/previous/到期）；`/workflow/webhook` enable/disable/rotate/retire/set + 状态；`WorkflowWebhookSheet` 签名开关/时间戳/指纹/宽限/停用确认/一次性密钥；HMAC-SHA256(`timestamp.rawBody`) ±300s + 独立 10 分钟 replay guard；401 通用体、429 `Retry-After:1`、vault 不可读 503 不降 token-only；vault/偏好故障补偿、导出/复制剥离 secretRef/token/previous 到期并禁用、删除清理引用。任务侧 `webhook-trigger` 14/14、`webhook-replay` 25/25、`webhook-signature` 20/20 回归。 |
| ①-1 过滤订阅清单迁移（P1） | `6e167da2` | `filter-list-manifest` | **24/24**。`FilterListManifestCore` 容错解码/URL 规范化/四类分类/摘要；Store 10 分钟内存计划、revision/摘要/过期 stale 409、原子事务标记 + 启动恢复、`enableImported` 仅启用新增源、导出仅 URL 来源并报 `omittedLocalCount`；Settings 导出/导入 Sheet；桥 `GET/POST /filters/manifest`；`filtermanifest` 快照；`filter-lists-custom` 18/18 回归。 |
| ②-1 站点工具策略迁移（P1） | `e1b13b53` | `agent-policy-transfer` | **23/23**。`ApprovalPolicyTransferCore` 严格 host 解析与只迁移 host 规则；预览 new/conflict/unchanged/unknown-tool/invalid-host/duplicate/shared；默认不放宽，allow 需显式 `selectedAllowEntryIDs`；apply 重算计划/待摘要/revision 校验；0600 备份 before/after；restore 只回退 before/after 并保留后来规则，备份删除失败回滚报 `backup-delete-failed`；能力页入口、桥 `POST /approvals/policy/transfer`、`agentpolicytransfer` 快照；resolver/全局/forceConfirm/DPP deny 不变；`agent-site-policy` 12/12 回归。 |
| ⑤-1 VideoPro 混音快照（P1） | `3db9edd5` | `video-mix-snapshots` | **22/22**。`Project.mixSnapshots` Optional + `VideoMixSnapshotCollection` opaque 未知/坏版本原位保留；`VideoMixSnapshotCore` capture/apply/rename/remove 按轨道 UUID，false/0 归一 nil，缺轨计数、新轨保持、无变化不新增 undo、一次 undo；`Mix Snapshots…` Sheet 与 `video/edit action=mixsnapshot`；`videomixsnapshots` 快照；导出启动快照；`video-audio-mixer` 30/30 回归。 |
| ⑥-1 ImagePro 透明边自动裁切（P1） | `ab824557` | `image-alpha-trim` | **27/27**。`ImageAlphaBoundsCore` 源精度 RGBA8/RGBA16 判定、padding/全画布/半开矩形/状态；`ImageAlphaTrimStore` 后台 512×512 tile、150ms 去抖、取消/代数/revision 重试、100MP 上限、动图拒绝；Sheet 阈值/边距/全画布/尺寸摘要；`trimAlpha` preview/apply 校验 expectedRevision/generation 后一次 `setCrop` undo；OpenRaster 导出 cropRect/尺寸一致，修正 `ImageTransforms.cropped` Y 翻转；`image-crop` 14/14、`image-ora` 21/21 回归。 |
| ⑦-1 XLSX 冻结窗格实际显示（P1） | `a3fb2229` | `sheet-frozen-panes` | **31/31**。`SpreadsheetPaneLayoutCore` 四区/原始 R/C/独立行号栏/隐藏列/行高列宽/前缀和+二分/跨边界合并只读降级/超 50% 或单行超视口 fallback；Viewer 四区实际渲染与统一 CellRef 命中编辑；R=0 XLSX 首行滚动且不参与排序筛选、独立排序控件，CSV/TSV 旧首行固定；跨边界合并降级提示、普通合并保留；降级横幅+结构设置入口+放大恢复；诊断桥 `GET /spreadsheet/panes` / `POST /spreadsheet/panes/action` 与离屏 PNG `sheetfrozenpanes`；保存 `.bak`、原 pane/merge XML 与另一张表字节保持；`spreadsheet-writeback` 27/27、`spreadsheet-format` 9/9、`xlsx-structure` 17/17、`xlsx-large-sheet` 13/13 回归。 |

- **结构前置验证（G1–G4 原型）**：① typed number 各入口保持原始字符串/默认值校验（25/25）；② vault 扩字段不破坏旧 AI/sync JSON 且隔离文件库（harness + 40/40）；③ `setCrop` 与 ORA 导出消费同一 cropRect、保存重开/清零恢复（27/27 + `image-crop`/`image-ora`）；④ 四区布局命中/滚动/降级与 20k 行窗口（harness + 31/31）。
- **纯逻辑 harness**：`bash tests/run.sh` 最终收口复跑通过——**7954 项 0 失败**；本地化覆盖 8188 键三语齐全、格式 946 键 0 问题；约定巡检 1555 文件 0 违规；桥路由清单/What's New 36 个版本记录最新 0.9.30 均过。
- **定向**：七项均经 `bash tests/run-targeted.sh …` 在警告清理后的新封闭实例再次通过：`workflow-input-types` 25/25（10s）、`workflow-hook-signing` 40/40（13s）、`filter-list-manifest` 24/24（2s）、`agent-policy-transfer` 23/23（1s）、`video-mix-snapshots` 22/22（3s）、`image-alpha-trim` 27/27（3s）、`sheet-frozen-panes` 31/31（4s）。
- **相关回归**：`workflow-params` 21/21、`workflow-webhook` 31/31、`workflow-edit` 15/15（默认激活实例下“全程没有占住前台”为环境断言失败；`--no-activate` 下 15/15）、`webhook-trigger` 14/14、`webhook-replay` 25/25、`webhook-signature` 20/20、`filter-lists-custom` 18/18、`agent-site-policy` 12/12、`video-audio-mixer` 30/30、`image-crop` 14/14、`image-ora` 21/21、`spreadsheet-writeback` 27/27、`spreadsheet-format` 9/9、`xlsx-structure` 17/17、`xlsx-large-sheet` 13/13 全过。
- **构建**：`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire -configuration Debug clean build CODE_SIGNING_ALLOWED=NO` 通过且 **0 warning**；`xcodebuild -configuration Release build CODE_SIGNING_ALLOWED=NO`（前次 clean 后 Products/Release 为空、arm64 全量编译）通过且 **0 warning**；清理警告提交 `1fe9ba37`（`fix(v0.9.30): clear new-code compiler warnings`）。（发版阶段的闸门/签名/双架构构建见文末发版记录。）
- **Rust/同步/工具边界**：本版无 Rust 改动（无需 `check-rust.sh` 变更验证）；无新同步域；无新 Agent 工具；`/spreadsheet/panes*` 仅自动化诊断不进工具目录。`git diff --check` 收口核对。
- **已知降级与环境口径**：冻结窗格隐藏行在 Core 有单测但现有 Structure 模型只解析隐藏列（视图接隐藏列，不宣称隐藏行）；冻结降级不改文件、不视为解除合并；R=0 是 XLSX 可见行为变化且 UI/三语已说明；v0.9.30 只跑本项定向/相关回归，不每版跑 190/agent-eval；`workflow-edit` 前景断言需 `--no-activate`；待发版后由 `release-gates.sh`/`release.sh` 记录 Release 闸门/冒烟/资产。

## 11. 产品设计展开：本版具体解决什么

### 11.1 主线与取舍

本版的主场景是「把已经能运行的操作，交给别人或交给后台稳定复用」。v0.9.29 已补齐触发入口，但工作流仍把所有输入视为字符串，调用方容易把错误带进页面；配置也大多靠逐项修改，编辑结果缺少可以命名和恢复的状态。因此本版分三条用户路径：

1. **作者交付工作流 → 使用者填写参数 → 后台可信触发**：类型定义、运行表单、统一校验和签名是同一条链，优先完成。
2. **在另一台设备恢复配置 → 看清差异 → 选择应用**：订阅清单与站点策略都先生成预览，但网络订阅与权限授权使用不同的确认内容，不能做成通用“导入后全选应用”。
3. **专业编辑 → 预览变化 → 一步应用/恢复**：混音快照保存方案，透明裁切预览边界，冻结窗格让文件已有的阅读意图在应用里成立。

七主题的条目数服从容量。尤其冻结窗格和透明裁切涉及现有编辑语义，先做结构验证；若验证不通过，完整顺延并在发版记录说明，不能通过删除异常场景换取一个“通过”的入口。

### 11.2 用户可感知的完成标准

| 路径 | 用户操作前 | 完成后的可见结果 | 不足以证明完成的结果 |
|---|---|---|---|
| 工作流参数 | 依赖说明文字猜填法 | 表单能选类型、就地说明错误；无效值不会启动 | JSON 多一个 type 字段 |
| 工作流签名 | 知道 URL 即可触发 | 能设置发送凭据、轮换、看认证状态 | 请求头存在但工作流分支未使用 |
| 配置迁移 | 逐条重建 | 预览差异、保持原设置、准确报告新增/保留 | 文件可被解码 |
| 混音快照 | 手动记住各轨设置 | 命名方案、恢复、一次撤销 | 列表里出现快照名字 |
| 透明裁切 | 手工估矩形 | 看到像素边界，裁后仍能编辑图层对象 | 扁平PNG看起来正常 |
| 冻结窗格 | 文件设置存在但滚动丢失标题 | 滚动、选择、编辑和保存坐标一致 | 端点回显冻结计数 |

### 11.3 通用交互规则

- 长列表的预览 Sheet 可调整窗口尺寸；摘要和主操作固定，列表独立滚动。导入、确认、运行失败时保留用户输入与选择，取消则丢弃本次草稿。
- 主操作文案写结果，例如「导入 8 个订阅」「应用 4 条规则」「裁为 640 × 480」，不能只写 OK。空计划、无变化、过期计划均禁用主操作并说明原因。
- 文件读取/解码失败显示文件名和可恢复操作；不把底层堆栈直接展示给用户。完整路径只在需要定位文件时显示。
- 所有新增表单支持 Tab 顺序、Return 提交、Esc 关闭；运行中 Esc 只关闭可关闭的预览，不静默取消已接受的后台工作流。用户可见业务确认不等于测试需要人工守候：测试通过桥和封闭夹具全自动完成。
- View 只持有展示草稿/选择；解析、差异、错误分类、应用计划及异步生命周期由 Store/独立 Core 管理。超过50行的新增子组件独立文件。

## 12. 旗舰详细设计：类型化工作流参数

### 12.1 作者路径与表单布局

入口仍为工作流卡片 ▸ 编辑 ▸ 输入参数，避免创建第二套参数编辑器。每个参数以可折叠行展示：`名称 · 类型 · 必填/敏感标记`，展开后按顺序显示名字、说明、类型、约束、默认值、必填、敏感。编辑器同时保留原有步骤区。

```text
输入参数                                      [添加参数]
▾ limit         数字 · 必填                    [删除]
  名称           [limit                         ]
  说明           [最多处理多少条                 ]
  类型           [数字 ▾]
  最小值         [1       ]  最大值 [100       ]
  默认值         [20                            ]
  [✓] 必填       [ ] 敏感
  本次运行前校验；不会自动限制页面最终返回条数。
▸ category      选项 · 可选
▸ target        网页地址 · 必填
                                      [取消] [保存工作流]
```

改类型立即更新适用字段，但只在本地草稿中变更；不兼容默认值保留在输入框并标错，不替用户清空。切离 enum 时 choices 先保留在草稿，最终保存时去掉不适用字段；取消整个编辑可恢复原对象。开启敏感时清除草稿默认值并显示原因；取消编辑仍不影响原配置。输入名是协议键，重命名不自动替换步骤内的任意字符串；若旧名在 `{{name}}` 引用中使用，保存前列出引用并要求作者修正，不做可能误伤的全局文本替换。

### 12.2 使用者路径与控件

工作流卡片 ▸ 运行打开同一运行 Sheet：顶部为工作流名字、站点、参数数量，正文为输入表单，底部为「值仅用于本次运行」与运行按钮。必填参数空值或格式错误时不能启动，首个错误字段聚焦；首次打开不满屏报红，失焦或点击运行后显示错误。若没有参数，保留原快捷运行路径。

| 类型 | 控件 | 空值语义 | 校验错误示例 |
|---|---|---|---|
| string | 单行输入；敏感时 SecureField | 可选为空串；必填只判断空串，空格不隐式裁掉 | `query：需要填写` |
| number | 文本输入+数字键盘语义，不能依赖本地化 Formatter 自动截断 | 空值与0不同 | `limit：请输入1到100之间的数字` |
| boolean | 三态 Picker：未提供/是/否；必填也保留未提供初态 | false 是有效输入，未提供不等于 false | `enabled：请选择是或否` |
| enum | Picker，首项“未选择”；选项原样展示 | 不默认选第一项；只有声明默认值才预选 | `category：请选择有效选项` |
| url | 单行地址输入；敏感时仍遮挡 | 不补 https://，不自动纠错 | `target：需要完整的 http 或 https 地址` |

敏感约束与类型不是同一个维度：所有敏感字段在运行 UI 均用遮挡的文本输入（包括 enum/boolean），提示其合法格式；不使用可能显露敏感枚举值的 Picker。这是少数高级场景的明确降级，不能把敏感值暴露在辅助功能摘要或快照中。

### 12.3 数据结构与版本兼容

建议持久结构（字段名为本版契约；实现可为 type 提供运行时 enum，但磁盘保留 raw string，以识别未来类型）：

```json
{
  "name": "limit",
  "description": "最多处理条数",
  "defaultValue": "20",
  "required": true,
  "sensitive": false,
  "type": "number",
  "minimum": 1,
  "maximum": 100
}
```

- 旧 Input 缺 type/choices/minimum/maximum → string/无约束。新增字段逐一 decodeIfPresent；未知非空 type 可解码为原始值，但声明校验返回 unsupported-input-type，禁止运行，不能默默按 string 解释。
- minimum/maximum 仅 number 适用，必须有限且 minimum≤maximum；choices 仅 enum 适用；桥提交不适用约束返回400，避免保存无效配置。UI 保存时清掉切换类型留下的非适用草稿字段。
- 默认值沿用 String?：nil=没有默认值，显式空串可作为 string 默认值，但 required 仍不接受空串。number/boolean/enum/url 默认值如存在则必须有效。
- 项目/工作流导出保留类型声明，但 UI 明确旧版会忽略约束；类型声明不携带实际运行值。

### 12.4 解析顺序与跨入口一致性

统一顺序：校验声明 → 拒绝未知输入名 → 按键是否存在选择 provided 或 default → 检查长度 → 处理可选空值/必填 → 类型验证 → 产出字符串变量表 → 无人值守资格预检 → 开始执行。不能在某个 UI 已验证就跳过 Player 侧校验。

数值文本语法定为 `-?(0|[1-9][0-9]*)(\.[0-9]+)?`；禁止 `+1`、`01`、`.5`、`1.`、指数和千分位，不随界面语言变化。允许去除数值/布尔/URL 的首尾空白再校验，string/enum 不裁空白；数值范围用确定性的十进制解析比较，解析溢出拒绝，不用 Double.rounded/int64Value 把大整数改掉。已验证数字用于插值时保持规范后的原数字文本（只去首尾空白），不引入区域格式。

**对第一版设计的重要修正**：Webhook 当前 NSNumber→Double/String 转换会改变大整数和数字词法，不能直接作为新类型的可信解析入口。本版 typed number 要求 Webhook JSON 中以字符串传数值；JSON number 对 typed number 返回400 `numeric-input-requires-string`，错误只指字段名。旧 string 输入继续接受现有 number/bool转换，避免改变旧hook。boolean 接受 JSON bool 或字符串 true/false，string/enum/url 接受字符串；旧未标类型的 string 保留旧标量兼容。这个边界必须同时写入生成的调用示例。

| 入口 | provided形式 | 默认值 | 敏感字段 | 验证位置 |
|---|---|---|---|---|
| 手动Sheet | 文本/控件转换后的字符串 | 可以 | 可以，本次内存 | Store预览 + Player执行前 |
| runWorkflow工具 | 既有字符串字典 | 可以 | 拒绝 | 工具适配层 + Player |
| `/workflow/run` | 既有字符串字典 | 可以 | 沿用现有桥限制，不扩权 | 路由 + Player |
| 定时 | 不提供运行值 | 必填必须有合法默认值 | 拒绝 | 保存/排程预检 + 执行前 |
| Webhook | 按上段类型适配 | 可以 | 拒绝 | 验签后decodePayload + Player |

错误契约建议 `{code,inputName,message}`；工具文本前缀 `Error: `，桥400附 errors 列表。列表按声明顺序，最多16项，无实际值、URL、默认值或choices的敏感内容回显。运行期间修改定义不影响已开始的工作流：运行捕获 validated workflow/value 快照；下一次才采用新定义。

### 12.5 核心接口、状态与定向场景

建议 Core 接口分开 `validateDefinitions`、`resolveInputs`、`validateValue`；新增 `WorkflowInputError` 独立纯模型；运行 Sheet 只观察 Store 的 `idle/invalid/ready/running/failed/completed`。编辑中不修改执行实例，运行中禁止重复提交但允许关闭 Sheet，结果留在既有历史。

24个目标检查按场景分配：旧JSON/未知type/五类型成功/false和0/三种默认值覆盖/枚举重复与超长/范围颠倒/数字精度和非法语法/URL凭据/敏感默认/未知名/声明冲突/五入口一致/错误无值/坏输入零页面副作用/运行捕获快照。实施可合并参数化断言，实际数字按检查器口径记，不能用目标数字冒充成绩。

## 13. Webhook详细设计：凭据、状态机与接受事务

### 13.1 管理界面

沿用 `WorkflowWebhookSheet`，分为「监听状态」「发送凭据」「调用示例」三段。监听开关和签名开关独立：监听关闭时仍可管理凭据；签名开关只决定已启用hook的认证方式。URL token 与签名密钥分别命名，原 Rotate Token 文案改为「更换URL」，新增「轮换签名密钥」，避免用户误以为两者相同。

```text
工作流 Webhook                         [完成]
订单汇总                               example.com
监听                       [已启用]
本地地址  http://127.0.0.1:…/workflow-hook/…   [复制地址]
                                       [更换URL…]
发送凭据                   [签名 + 时间戳]
当前密钥指纹                …a72f
旧密钥                      宽限至 12月17日 10:30 [立即撤销…]
[轮换密钥…]  [设置已有密钥…]  [关闭签名…]
调用示例                    [复制示例]
最近认证失败                时间戳已过期 · 10:34
```

首次设置/轮换成功后单独展示一次新密钥，关闭后不再从普通详情接口读明文；用户需要再次使用时设置已知密钥或轮换。Sheet的离屏快照、AX名称不含密钥；复制示例只含环境变量占位符，不含token/secret真实值；复制地址与复制密钥是明确的用户动作。错误状态保留旧可用凭据。

### 13.2 持久字段与秘密库落点

已核实 `AppSecretsVault` 读写的是一个 app-secrets-v1 条目，启动/后台路径必须 non-interactive；`AppSecrets` 当前仅有 aiKeys/aiChecked/sync。本版确定复用这个vault，新增 `workflowWebhookKeys:[String:WorkflowWebhookSecret]?` 并更新 isEmpty；新增类型独立文件。该字段和 nested 新字段手写兼容解码，旧vault缺键无损。

Workflow.Webhook 只新增 `signingEnabled:Bool?`、`requireTimestamp:Bool?`、`secretRef:String?`、`previousSecretExpiresAt:Date?`；引用按稳定随机ID生成，不把密钥放工作流JSON、导出或同步模型。vault记录持有current/previous明文，元数据只回显短指纹。签名密钥采用既有32–128 hex校验及HMAC算法（规范化hex字符串的UTF-8字节作为key），字符编码完全复用现有实现和夹具，不能另行把hex解成字节导致客户端不兼容。

**导入/复制规则**：导出可含“此工作流原先要求签名”的非秘密标记，剥离secretRef/token；导入一律关闭监听，重新生成本机token、配置密钥后才可启用。复制工作流不得共享secretRef。普通备份/恢复若现有机制含token，也需在恢复入口重置签名监听状态，不能带着悬空引用启动。

**任务兼容**：现有任务trigger中的signingSecret本版不迁移；不改变其磁盘格式或验签语义。只复用验证算法，工作流和任务分别持有replayGuard实例即可隔离命名空间，不必把通用guard的taskID字段全仓重命名。

### 13.3 配置操作的事务顺序

| 操作 | vault写入 | workflow元数据 | 失败与运行中行为 |
|---|---|---|---|
| 首次启用签名 | 先写新记录 | 写引用/签名开启/时间戳默认true | vault失败不启用；元数据失败删除新孤立记录 |
| 轮换 | current→previous，新current，最多一代previous | 更新宽限到期 | 两步均成功再切内存验证快照；失败继续旧配置 |
| retire | 先停用内存previous资格 | 清到期，再清vault previous | 删除失败仍不能继续用已撤销旧密钥 |
| 关闭签名 | 保留密钥，便于再启用 | signingEnabled=false | 明确降级确认；不顺带开启监听 |
| 关闭监听 | 不删密钥 | enabled=false | 拒绝新请求；已接受运行完成 |
| 删除工作流 | 先关闭监听并移除路由 | 删除定义 | 清vault引用；失败记待清理ID，不恢复监听 |
| 更换URL | 不变 | 替换token | 旧地址立即404，已接受运行不取消 |

跨vault与prefs不是原子数据库事务，因此配置用串行Store操作和补偿；失败绝不写“成功”。启动时引用缺失/密钥不可读 → `credentialsUnavailable`，带签名hook不得降级token-only；桥返回503，设置页给重设入口，不弹系统授权窗。vault preload异步完成后重建只读内存认证快照，View.body不读Keychain。

### 13.4 请求管线和响应

先在现有handle中把signature/timestamp传入handleWorkflow，这是实际必改接线点（当前分流时丢弃这两个参数）。固定顺序如下：

```mermaid
flowchart LR
  A[POST与长度检查] --> B[解析本机路由]
  B --> C[获取认证快照]
  C --> D[签名与时间戳验证]
  D --> E[查询重放缓存]
  E --> F[参数解码和资格校验]
  F --> G[检查并发]
  G --> H[登记重放与占用并发]
  H --> I[返回202并执行]
  I --> J[defer释放并发]
```

E→H运行在MainActor同一段无await事务内，避免两个相同请求同时通过缓存查询。现有ReplayGuard只有accept会写入，需补一个不变异的contains或在临时副本检查；成功接受时才调用真正accept。不得为调整工作流busy语义顺带改变任务的现有消费时机。

| HTTP | 条件 | 是否写replay/占并发 | 客户端后续 |
|---|---|---|---|
| 400 | JSON/参数错误 | 否/否 | 修请求，不自动重试 |
| 401 | 错签/缺时间戳/过期/重复 | 否/否（重复项已存在） | 通用响应；本机诊断显示原因码 |
| 404/405/413 | 无路由/方法/超长 | 否/否 | 修地址/请求 |
| 422 | 认证通过但工作流不再符合无人值守资格 | 否/否 | 改工作流或手动运行 |
| 429 | 单流或全局忙 | 否/否 | Retry-After:1；重签时间戳后退避重试 |
| 503 | 签名凭据未加载/不可读 | 否/否 | 稍后重试或用户修凭据 |
| 202 | 已接受 | 是/是 | 不代表完成，不自动重发 |

已启用但资格失效的hook在现有Store.save中自动关闭，随后旧URL自然404；422只用于路由匹配后资格变化的执行前检查，不保证所有已关闭hook都返回422。日志仅记录workflowID/短原因码/时间，绝不存原body、输入、token、签名头。计数器内存有界，认证失败摘要每工作流只保留最后一条，避免无限增长。

202不是恰好一次执行保证：进程在接受后退出可能丢失该次运行，本版不加持久投递队列；重启后的replay缓存为空。文案直接说明“已接受，执行结果见运行历史”，不宣称送达/完成。

## 14. 过滤订阅清单：完整迁移流程

### 14.1 导出与导入体验

导出对话框显示URL订阅数、本地列表数、是否包含查询参数。默认选中URL订阅，可逐条取消；本地列表不能选择，说明“规则文本请单独导入”。输出UTF-8 JSON，不附本机id、绝对路径或编译错误堆栈。

导入依次为选文件 → 读取/解析 → 差异预览 → 应用定义 → 可选启用/拉取。预览列为`导入名称、URL、现有状态、处理方式`。新增默认勾选，已存在不可重复新增；重复名不同URL可以新增，重复URL不同名称默认保留本机名字。文件内部同URL多条判冲突，不能按最后一条静默覆盖。

底部默认“仅导入，保持关闭”。可选“按清单启用新订阅”只作用新增项中源enabled=true的列表；不改现有列表开关。提交完成分开报告“新增N、已存在M、跳过K”；后续拉取/编译有自己的进度和错误，不把编译失败说成导入失败，也不撤销其它成功定义。

### 14.2 计划和落盘契约

JSON必须schemaVersion=1；结构错误整份拒绝，单项URL错误可在预览中显示并默认不选，用户只应用有效已选条目。apply传selectedEntryIDs；若选择中含非法项，整批拒绝，无部分写。ID是本次计划内稳定索引，不采信外部文件提供的custom-id。

去重仅统一scheme/host小写和标准默认端口，移除fragment；path大小写、尾斜线、query顺序和编码差异均不擅自合并。URL有userinfo沿用既有拒绝规则；查询凭据不自动删除，以免破坏订阅。

Store先校验全计划、生成新定义+meta集合和备份，再单次提交；现有definitions/meta分开保存需有可恢复事务记录，重启仅对脚本记录的本次ID集合回滚/补齐，不按名字搜删。编译阶段串行或最多2并发，复用既有按controller定点管理，禁止removeAllContentRuleLists。

`GET /filters/manifest`返回清单与omittedLocalCount；`POST /filters/manifest`的preview返回planID/digest/entries，apply要求planID+selectedEntryIDs+enableImported。计划内存有效期10分钟，绑定定义revision和内容摘要；现有配置变更返回409 `stale-plan`，重新预览保留可匹配的选择。

定向用本机随机端口假订阅服务统计请求：preview=0，默认apply=0，启用后才>0；成功/编译失败/404分别断言定义和开关真实状态。导出再导入相同清单不新增条目。

## 15. 站点策略迁移：差异与授权边界

### 15.1 预览不是逐条审批回合

从能力页主动打开“导入站点规则…”，整页预览显示站点、工具、现有决定、导入决定、最终处理。文件不触发工具执行，不借Agent审批卡作迁移界面。默认策略是：

| 本机状态 | 文件规则 | 默认处理 | 用户可选 |
|---|---|---|---|
| 无站点规则 | deny | 选中新增 | 跳过 |
| 无站点规则 | allow | 不选 | 逐条选择导入 |
| 相同规则 | 同决定 | 无变化、禁选 | — |
| allow | deny | 保留本机（冲突） | 明确覆盖为deny |
| deny | allow | 保留本机（冲突） | 单条明确放宽 |
| 未知工具/坏host/全局host空 | 任意 | 无效、禁选 | 修文件重导入 |

新增deny可“选择全部有效新增拒绝”，allow无默认全选。最终按钮说明“应用4条：新增拒绝3、允许1”，放宽项以文字标识，不能仅靠颜色。原先第一版“默认导入deny”只适用于无冲突新增，不能覆盖用户现有allow。

host严格校验在normalizeHost前完成：只接受裸主机名/合法IP，不接受scheme/path/port/userinfo/通配符；空值和只含点的值直接拒绝，不能normalize后变nil从站点规则升级为全局。精确host匹配，不增加子域继承。

### 15.2 桥、备份和恢复

拟端点统一用POST `/approvals/policy/transfer`，op=export/preview/apply/restore。export返回schemaVersion/rules，不导出createdAt/id/suspendedDecision。preview返回planID、expiresAt、policyRevision、每项before/after/classification。apply只接本次选择和明确selectedAllowEntryIDs，不接自由拼接的“最终规则”；Core从原计划重算。

UI操作和本机桥均是授权写入入口；桥apply沿用现有本机自动化边界，不注册成Agent可调用工具，避免模型自行生成选择来放宽自己的权限。若未来开放为Agent工具，需单独审批设计，不属于本版。

备份仅为站点规则全集，另存本机受限目录、最多保留最近一次迁移，不含用户运行记录。恢复也生成差异预览；若迁移后已有规则变更，默认仅恢复仍与本次结果一致的key，冲突需用户选择，不能把后来新建的规则全部清掉。文件备份失败即不应用，Store只保存一次；文件删除失败不能误报恢复成功。

验收除Core外还要从resolver观察effectiveRule：全局deny+站点allow的优先级、全局allow+站点deny，以及工具总开关/强制确认不被导入旁路。未知工具不能仅在UI灰掉而桥仍可导入。

## 16. VideoPro混音快照：方案管理与精确恢复

### 16.1 界面和数据

在轨道区现有S/M/增益附近增加“混音方案…”菜单入口，打开项目内列表。顶部“保存当前混音…”，列表显示名字、保存时间、有效轨道数/已删除轨道数，选中后展示差异：`对白 -3→0dB，音乐 solo→关`，然后应用。保存时可输入名字；同名不自动覆盖，显式选择更新已有方案或改名。

建议模型 `VideoMixSnapshot {id,name,createdAt,tracks:[VideoMixTrackState]}`、`VideoMixTrackState {trackID,muted,solo,gainDB}` 独立Foundation文件。Project增加可选mixSnapshots；每项≤工程轨道数量的捕获值，总数≤12；只捕获audio/video轨（包括视频伴音），忽略text轨。

存储快照的solo为Bool、gainDB为有限Double（-60…12），不把nil语义丢给UI；应用到Track时false/0可规范回nil。解码坏快照不能让整个工程打开失败：可恢复的快照条目错误按项隔离并显示遗漏数量，Project原媒体/轨道必须可打开；未知schema版本快照只读忽略并提示，不写坏回去。

### 16.2 生命周期规则

- 保存/更新/重命名/删除快照属于工程编辑，标脏且参与现有undo；应用也一步undo，旧undo快照必须包含mixSnapshots，避免撤销轨道操作把方案悄悄清掉。
- 选中快照不自动试听；应用后重建预览一次。连续应用A/B使用现有取消/替换预览机制，旧异步composition结果不得覆盖最新方案；先验证已有rebuildTask.cancel及取消检查，仅在证实具体缺口后增加generation或复用现有版本号。
- 快照ID与项目内轨道UUID关联；复制工程随项目保留；跨项目导入不做名字匹配。缺失轨跳过，新轨保留；缺失solo轨后不得让其它轨继续被不可见solo压静音，以实际剩余轨重新计算audible。
- 不维护“当前方案=某名字”的永久真值。应用后手动改一个增益，显示“已修改”；状态通过当前轨集合比较得到，不新增容易失真的activeSnapshotID。
- 导出开始时捕获当前轨设置，运行中的导出不因随后应用方案改变结果；应用不修改片段FX/响度目标。

桥回执含appliedTrackIDs/missingTrackIDs/unchangedCount，不含音频资源路径；未命中session/file仍按既有规则报错，不能退回活动编辑器。定向用两轨不同频率音频检验mute/solo，不只检查JSON字段。

## 17. ImagePro透明裁切：坐标、像素与可取消预览

### 17.1 对现有路径的修正（七主题源码复核后更新）

已核实ImageEditorDocument.setCrop只修改cropRect，canvasSize与位图/对象保持；manifest已有cropX/Y/Width/Height。自动裁边优先复用该非破坏路径，不调用flattenCrop或crop，也不新增文档原点或全对象坐标迁移。第一轮设计只读到破坏式crop而提出过重前置，本次明确收回。

扫描范围默认当前cropRect（无则全画布）；可选“全画布重新计算”显式替换旧crop。padding 默认扩展后夹在扫描范围内（仅“全画布重新计算”时可扩到画布内），避免默认把裁切框扩出原范围。apply用setCrop更新base像素rect，一次undo；已有文字/形状/蒙版/隐藏层保持原参数，清crop恢复原内容。显示“导出区域尺寸”与“原画布尺寸”，不把导出尺寸冒充canvasSize。实施第 0 天需核对 PNG/PSD/ORA/批量等既有导出是否全部消费cropRect；现有 OpenRasterIO 导出按 canvasSize 写原始图层，若确认未应用cropRect，本项须补齐其裁切或明确降级提示，不能只验证单格式。

### 17.2 精确定义

所有桥rect统一为**左上原点的整数像素、半开区间**：包含(minX,minY)，不包含(maxX,maxY)。内容像素扫描得到含端点范围后转为`width=maxX-minX+1`；padding向四边扩展后与画布相交。坐标不使用SwiftUI points，也不因Retina比例变化。

坐标转换遵守 MODULE-IMAGEPRO 的 canvas/display/base 三空间规范：命令和持久对象位置均以base像素为准，UI换算仅走 ImageCanvasTransform，禁止使用降采样display尺寸计算裁边。最终合成可能使用浮点/16bit；阈值UI用0…254表示归一alpha阈值 threshold/255，扫描必须在源精度判断，不能先转8bit抹掉极淡边缘；opaque RGB图像直接返回无需裁切。可见效果（阴影、描边、蒙版）参与合成边界；隐藏层不决定边界，但其对象与像素数据完整保留，位置不变。

裁切rect沿用base像素，setCrop不改变对象位置和原画布尺寸，无需对文本、形状或蒙版做额外平移；预览叠框、显示裁切及导出都通过既有ImageCanvasTransform/裁切消费路径。应用后只清本Sheet临时预览，选区/活动层沿用现有setCrop规则，不增加无关状态重置。

### 17.3 预览界面与任务生命周期

```text
裁去透明边
原画布 1200 × 900     预计 640 × 480
[棋盘格缩略图 + 新边界实线 + 原画布虚线]
透明阈值 [0 ---|------- 254]  [0]
边距     [0] px
边界依据：当前可见合成；隐藏层内容保留
                                 [取消] [设置裁切640 × 480]
```

Store持有documentID/revision、generation、progress和扫描任务；参数变化150ms合并，旧任务取消，回执generation不匹配直接丢弃。扫描在后台逐tile处理，tile边长256–1024、临时buffer预算≤16MB；不能仅把已分配的整幅RGBA再切片伪装分块。合成器若必须先分配整幅图，应单列为既有缓存成本并测峰值，不承诺不存在的流式合成。

预览期间文档变化 → 结果标过期、禁用应用并自动重算；应用请求携带expectedRevision，无await地校验并提交。全透明/无需改变是成功的无变更状态，不新增undo。取消扫描只清本任务，不回滚用户期间的其它编辑。

性能验收固定10MP/50MP夹具，记录环境与墙钟、峰值内存；主线程没有扫描循环，取消在下一个tile边界响应。首次实施记录基线后确定可接受预算，不虚构测量值。100MP以上本项先拒绝并解释，不能改变全局既有250MP upscale护栏。

像素验收比较裁前rect与裁后合成同一像素位置，8bit允许每通道≤1的渲染舍入差，16bit用明确归一容差；文字/形状须修改属性后重渲染再比对，以抓住仅缓存看起来正确的假通过。保存.desimage再打开，清除crop恢复边界外内容另列检查。

## 18. 冻结窗格：四区布局、坐标与兼容降级

### 18.1 原始坐标与表头

已确认SpreadsheetBuffer.rows[0]就是原文件第一行；Viewer.headers是它的展示，不得再虚拟加一行算进冻结数。冻结行R表示原始[0,R)，冻结列C表示[0,C)。行号栏宽度独立，不能把它当作第1列。文件R=0但现有Viewer默认固定第一行的旧习惯，本版对XLSX改为遵守文件R=0（首行随内容滚动、排序按钮使用独立列控件），CSV/TSV继续旧首行行为。该可见变化需三语说明和回归，不只在实现注释里解释。

| 分区 | 原始坐标范围 | 滚动关系 |
|---|---|---|
| 左上角 | row<R,col<C | x/y均固定 |
| 顶部 | row<R,col≥C | 只随x |
| 左侧 | row≥R,col<C | 只随y |
| 主体 | row≥R,col≥C | 随x/y |

选择和编辑唯一引用`CellRef(row,col)`，四个分区渲染不得各持有独立编辑草稿。每个cell在正常情况下只属于一个分区；当前编辑器位于统一overlay，根据CellRef映射几何，滚动到视口外提交或取消遵循原编辑规则，不能创建第二个TextField来同步。

### 18.2 排序/过滤规则（明确本版行为变化）

冻结行作为固定记录不参与本次UI排序/过滤；非冻结数据区使用原始行ID映射。R=0时沿用第一行是表头的现有数据模型，第一行仍不参与排序，但可以滚动；R≥1时前R行保留。列冻结不影响列的排序键含义。过滤无匹配仍显示冻结行和“无匹配数据”，隐藏行/列先按文件结构投影再计算可见尺寸，冻结计数仍按原始索引，不按可见个数重解释。

关闭冻结并不还原或修改磁盘数据；只重新计算展示排序/过滤映射，沿用用户当前排序键/过滤条件。保存单元格仍按原始CellRef打补丁，绝不把视觉行序写成文件行序。原稿“关闭冻结恢复原行为”具体指这条映射规则，不代表替用户清掉条件。

### 18.3 合并格与超大固定区

跨分区合并格采用**视图临时降级**：不在本轮视图中合并，只有原anchor单元格显示值，其余格显示轻微边界提示；整个跨界范围只读并提示“此合并跨越冻结边界，可在结构设置取消冻结后编辑”。文件merge XML不变；整范围只读保证不能在空白尾格误写。未跨界合并仍复用原渲染。工具/桥不得把这个UI降级当作解除文件合并。

冻结区域超视口一半时不得静默显示截断固定区而隐藏无法到达的单元格。建议自动进入“冻结布局暂不可显示”的普通滚动模式，顶部显示原冻结数与“在此视图恢复/打开结构设置”；不改文件。窗口放大后重新评估恢复；阈值采用可用内容宽高50%，首个原始行/列超宽也走同一降级。这是明确、可测试的回退，取代初稿含糊的“限制显示占用”。

### 18.4 布局实现与证据

Core输入：原始行列尺寸、隐藏集、冻结数、合并范围、显示行映射、viewport和scrollOffset；输出：四区clipRect、可见CellRef集合、hitTest映射和降级原因。共享前缀和计算坐标，滚动每次只二分可见区，不遍历20k行；冻结区同样要虚拟化或触发上述降级，不能一次创建万行SwiftUI节点。

自动验证以桥注入合成scrollOffset并离屏渲染，返回可见CellRef+几何用于断言；若新增诊断端点，仅自动化模式开放，不进Agent工具。至少验证同一个固定单元格前后rect不变、主体位移正确、命中后写回原位置、保存重开XML一致。整窗视觉观感可以后续人工过目，但不把用户守屏当作自动验收前提。

## 19. 跨模块契约与持久化矩阵

| 能力 | 新增持久内容 | 读旧数据 | 撤销/恢复 | 导出/同步 |
|---|---|---|---|---|
| 参数类型 | Workflow.Input可选类型/约束 | nil=string，未知类型不可运行 | 编辑取消不写；沿用工作流编辑保存 | 导出声明，无运行值；不新增同步域 |
| hook签名 | webhook元数据+vault可选密钥字典 | nil=原token-only | 操作失败补偿；关闭监听不删凭据 | 工作流导出剥秘密/token引用；导入禁用 |
| 订阅迁移 | 既有definitions/meta新增条目 | 既有读法 | 当场记录ID的事务恢复 | 仅URL清单，不是缓存备份 |
| 策略迁移 | 既有rules+最近一次站点备份 | 无新规则字段 | 差异恢复，保留后来修改 | 仅host规则 |
| 混音方案 | Project.mixSnapshots? | nil=空 | 方案管理/应用均纳入undo | 随工程，不独立跨项目套用 |
| 透明裁切 | 既有cropRect/manifest裁切字段 | 既有工程可读 | 单次undo保原始像素对象 | 工程往返保留可编辑性 |
| 冻结显示 | 无新增文件字段 | 读现有pane | 视图降级不写文件 | 仍由既有writer维护pane |

导入计划通用部分建议只共用`planID/expiresAt/sourceDigest/baseRevision`与过期检测，不合并两种业务Core。基于原对象计算before/after，apply重新验证选中项；没有planID/过期/配置revision改变均返回409，不默默重新计算后执行不同结果。计划不落盘、不含秘密，进程退出失效。

## 20. 实现文件地图与实施前检查

以下为建议新增文件，目的在于限定职责，不是声称文件已存在。实施前如已有同职责类型则复用，不机械新增。

| 条目 | Model / Core | Store与UI接线 | 必须同步 |
|---|---|---|---|
| 类型参数 | WorkflowInputError.swift、WorkflowInputTypeCore.swift；Workflow.Input扩字段 | WorkflowStore/Player/InputsCore、编辑/运行表单 | 桥inputs文档、runWorkflow描述、typed夹具 |
| hook签名 | WorkflowWebhookSecret.swift、WorkflowWebhookSigningCore.swift | AppSecrets/Vault、WebhookTriggerServer、WorkflowWebhookSheet | 备份/复制/导出入口、认证回执、任务回归 |
| 订阅清单 | FilterListManifest.swift、FilterListManifestCore.swift | FilterListStore、FilterListManifestSheet | filters桥、定向、快照 |
| 策略迁移 | ApprovalPolicyTransfer.swift、ApprovalPolicyTransferCore.swift | ApprovalPolicyStore、ApprovalPolicyTransferSheet | 工具目录校验、策略桥、回退 |
| 混音方案 | VideoMixSnapshot.swift、VideoMixSnapshotCore.swift | VideoEditorStore、VideoMixSnapshotsSheet | Project Codable/undo、命令目录 |
| 透明裁切 | ImageAlphaBoundsCore.swift；裁切计划优先复用既有rect | Document.setCrop、ImageTrimStore/Sheet | 工程往返、位深、ImagePro命令 |
| 冻结显示 | SpreadsheetPaneLayoutCore.swift、SpreadsheetPaneLayout.swift | SpreadsheetPaneStore、Viewer分区组件 | 原cell编辑/排序/过滤/合并/AX |

实施前必须完成四个小型验证，结果进入同稿实施记录：① typed number在各传输入口不丢精度；② vault扩字段不丢原AI/sync内容且封闭模式不请求授权；③ setCrop在显示/导出/重开的一致性及清crop恢复内容；④ 四区布局点击映射和跨界合并降级。它们验证结构而非新增一轮全量套件，验证失败先调整设计，不堆更多外围UI。

## 21. 场景验收矩阵与容量修订

初稿8–12工作日没有充分计入vault补偿、图片裁切一致性验证和表格布局；本次细化修订为**12–18工作日的容量估算**，不是排期承诺。先交A两项形成可用主线，再按容量取B/C/D；三项结构验证通过后再缩小估算范围。

| 场景编号前缀 | 必须提供的正向证据 | 必须提供的失败证据 |
|---|---|---|
| WT | 五类型经不同入口产生相同字符串表；旧工作流照常 | 无效值零导航；未知type拒绝；敏感值不泄漏 |
| WH | 签名触发、轮换宽限、202后有运行历史 | 401不执行；429可重试；vault不可读503不降级 |
| FL | 两个新订阅导入关闭、重复跳过、显式启用后拉取 | 坏选择无部分写；过期计划409；编译失败保定义 |
| AP | 预览/应用/差异恢复能从resolver观测 | host空不变全局；未选allow不写；restore不抹后改 |
| VM | A/B切换、撤销、保存重开、音频小样可闻性 | 删轨/新轨/坏快照；旧composition不覆盖新方案 |
| IT | 合成像素一致；对象重编辑；保存重开；清除裁切恢复原范围 | 空白无undo；取消无写；旧revision拒绝；动图拒绝 |
| SF | 固定几何、主体位移、原格编辑与XML回读 | 跨界合并只读；超大固定区降级；无匹配不丢标题 |

所有目标检查名和数量沿用状态头，实施可按真实断言调整，最终填实际通过/失败/跳过，不只写一个“绿”。UI文案三语和AX标识属于同项完成标准，不能推到版本末才发现组件不可定位。新AX建议前缀：workflow.input.*、workflow.webhook.signing.*、filters.manifest.*、policy.transfer.*、video.mixsnapshot.*、image.trim.*、sheet.panes.*。

**裁剪修订**：第一顺位混音快照；第二顺位订阅清单；冻结窗格与透明裁切任一结构验证失败可整体顺延（保留原因），不拆成只有入口的半项。P0两项不可只交一个字段或管理开关；若签名秘密库方案不能通过兼容验证，整项暂缓，不把明文塞回Workflow作为赶工方案。

## 22. 设计评审记录（本次补充）

- 用户反馈“设计好简略”，本次把概览展开为交互流程、状态/事务、协议样例、坐标和兼容契约；仍处于设计阶段，不代表用户已批准每一项默认。
- 修正初稿的四个含糊点：typed number的Webhook精度；secret的具体存储和失败补偿；透明裁切第一轮曾改为验证无损坐标迁移（后续已核实setCrop并在§25收窄）；冻结窗格明确R=0、排序/过滤、跨边界合并及超视口降级。
- 文档完成不等于功能完成；实施成绩、结构验证和发版回执继续留空，实际运行后再填。
- 2026-12-16 第二轮完善：吸收 GPT6.1 SOL 的后续改进分析与七大主题报告，补 §26–31——候选映射/五维证据矩阵、本版不做边界、实施第 0 天 Go/No-Go、跨条目协议与错误码、各条目 UI 线框/真值表/状态机/性能预算、跨版本引用机制与 DoD；同步新建 `ROADMAP-BACKLOG.md`。仍为设计文档，未修改生产代码、未运行功能测试、未发版。

## 23. 可直接实现的协议示例与失败样例

本节为拟定契约样例，不表示当前应用已支持。字段名在实施中若因现有桥协议需要调整，必须同时改本稿、BRIDGE与定向夹具。

### 23.1 参数定义、传值与拒绝

`POST /workflow/edit` 沿用现有op=inputs语义扩充声明（workflow寻址键以既有路由为准）：

```json
{
  "op": "inputs",
  "inputs": [
    {"name":"limit","type":"number","required":true,"defaultValue":"20","minimum":1,"maximum":100},
    {"name":"category","type":"enum","choices":["news","research"],"defaultValue":"news"},
    {"name":"enabled","type":"boolean","required":true,"defaultValue":"false"},
    {"name":"target","type":"url","required":true}
  ]
}
```

Webhook body `{"limit":"30","enabled":false,"target":"https://example.com/list"}` 应解析为limit="30"、enabled="false"、category="news"、target原地址。缺target与limit="101"同时发生时，返回按声明排序的错误列表；body中limit=30则返回数值需字符串的错误。

```json
{
  "ok": false,
  "error": "invalid workflow inputs",
  "errors": [
    {"code":"out-of-range","inputName":"limit"},
    {"code":"required","inputName":"target"}
  ]
}
```

Webhook与桥返回结构化errors；工具只按字段名生成人类可读文本；结构化error不回显用户提交值。UI具体范围说明来自非敏感声明，敏感字段只展示通用“输入不符合声明”。

### 23.2 签名计算示例

发送方签名约定明确为UTF-8：`HMAC_SHA256(key=normalizedSecret.utf8, data=timestampASCII + "." + rawBodyBytes)`，输出小写hex并加sha256=前缀。密钥规范化去首尾空白并小写，与现有WebhookSignatureCore相同；不是对hex解码后的32字节签名。

```text
POST /workflow-hook/<token>
Content-Type: application/json
X-Desire-Timestamp: <Unix秒>
X-Desire-Signature-256: sha256=<64位摘要>

{"limit":"30","enabled":false,"target":"https://example.com/list"}
```

发送方必须对实际发送的同一份body字节签名，不能签完再JSON重排或增加换行。复制示例使用用户环境变量读取URL/SECRET，脚本只在用户主动执行后发请求；预览不触发真实工作流。

### 23.3 预览计划与应用结果

两类迁移都采用以下外壳，但entries业务内容不同：

```json
{
  "ok": true,
  "planID": "<随机ID>",
  "expiresAt": "<UTC时间>",
  "baseRevision": "<本机配置版本>",
  "entries": [
    {"entryID":"0","classification":"new","selectable":true},
    {"entryID":"1","classification":"unchanged","selectable":false},
    {"entryID":"2","classification":"invalid","selectable":false,"code":"invalid-host"}
  ]
}
```

apply请求只使用已生成计划ID和选中entryIDs；服务端不信任UI的classification/selectable。用户在另一个窗口改了配置，返回409 `stale-plan`，当前预览显示“配置已变化，请刷新预览”，不会自动应用旧diff。相同apply请求成功后重发，返回已应用结果摘要或明确`plan-already-applied`，不得再次新增条目；进程内最多保留最近20个已应用摘要，过期后按无效计划拒绝，不承诺跨重启幂等。

混音方案apply携带snapshotID、session/file和expectedProjectRevision；透明裁切apply携带预览generation/expectedDocumentRevision。所有预览的共同约束是“应用的对象与用户刚看到的对象一致”，不能在等待异步结果时切换编辑器导致改错项目。

## 24. 设计细化后的检查记录

- 本次为文档补充，未新增生产代码、未启动应用、未改用户偏好、未执行发版。
- Debug无签名增量构建通过：`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project apps/macos/Desire.xcodeproj -scheme Desire CODE_SIGNING_ALLOWED=NO build`；日志 `/tmp/desire-v0930-design-build.log`。不将此结论扩展为签名/Release验证。
- §12–18的设计前置项与定向用例均未实施；本节不填虚构测试通过数。文档格式、章节与索引一致性由本次静态检查确认。
- 2026-12-16 第二轮设计完善：吸收 GPT6.1 SOL 的后续改进分析与七大主题报告，补 §26–31 与 `ROADMAP-BACKLOG.md`，同步 README/ROADMAP/VERSION-PLANNING 引用；仅文档改动，未修改生产代码、未启动应用、未运行功能测试、未改用户偏好、未发版。链接/代码块/`git diff --check` 检查通过。


## 25. 七主题专项分析带来的勘误（2026-12-16）

- 自动裁边已有非破坏底座：setCrop与manifest crop字段。§6/17已改为复用该路径；§19中裁切撤销/重开仍适用，但不新增坐标迁移。此前要求“扩画布恢复”改为“清除裁切恢复”，因为原画布并未缩小。
- §20实施文件地图中的ImageCanvasCropPlan不再是必需新增；可直接用既有cropRect和alpha边界结果。破坏式flattenCrop对象保持性的独立调查不阻塞本项。
- 视频已有rebuildTask.cancel和取消检查；§16要求先定向验证现有保护，只有发现具体迟到结果边界才增加generation，不重复造取消体系。
- 当前12–18工作日仍是未测量容量区间，不因缩小一项范围就机械减天数；待核心/布局原型后再估。
- 分主题依据与后续候选见[七主题报告](ANALYSIS-THEMES-2026-12-16.md)。


## 26. 分析映射、五维能力证据与本版不做边界

### 26.1 本版条目 ↔ 分析候选

| 本版条目 | 分析候选 | 关联跨模块发现 | 分析原文入口 |
|---|---|---|---|
| ③ 工作流 2.5 类型化参数 | F-01 | R1、F2（多入口语义分叉）、F8（证据对象） | [改进分析](IMPROVEMENT-ANALYSIS-2026-12-16.md) §5/§13/§17；[融合报告](ANALYSIS-FUSION-2026-12-16.md) §4/§9 |
| ④ 工作流 Webhook 签名 | W-01 | R2、F3（接受/完成/恢复分层）、F4（秘密生命周期） | [改进分析](IMPROVEMENT-ANALYSIS-2026-12-16.md) §6/§7/§17；[自动化报告](ANALYSIS-AUTOMATION-2026-12-16.md) §3/§9 |
| ① 过滤订阅清单迁移 | B-04 | B-F4（先核实现有备份/同步，不造平行入口）、R6 | [浏览器报告](ANALYSIS-BROWSER-2026-12-16.md) §3/§4/§9；[改进分析](IMPROVEMENT-ANALYSIS-2026-12-16.md) §13 |
| ② 站点策略迁移 | A-05 | A-F1（权限决定多层约束）、R6 | [Agent 报告](ANALYSIS-AGENT-2026-12-16.md) §3/§4/§9；[改进分析](IMPROVEMENT-ANALYSIS-2026-12-16.md) §14 |
| ⑤ 项目内混音快照 | V-03 | V-F2（先验证已有 rebuildTask 取消链）、V-F3（方案管理不是新音频引擎） | [VideoPro 报告](ANALYSIS-VIDEOPRO-2026-12-16.md) §3/§9；[改进分析](IMPROVEMENT-ANALYSIS-2026-12-16.md) §19 |
| ⑥ ImagePro 透明边自动裁切 | I-01 | I-F1（复用 setCrop）、I-F2（对象级与产物级双证据）、R3 | [ImagePro 报告](ANALYSIS-IMAGEPRO-2026-12-16.md) §1/§9；[改进分析](IMPROVEMENT-ANALYSIS-2026-12-16.md) §8/§19 |
| ⑦ XLSX 冻结窗格显示 | O-01 | O-F1（原始坐标/排序/公式缓存分离）、F6/R4 | [办公报告](ANALYSIS-OFFICE-2026-12-16.md) §3/§9；[改进分析](IMPROVEMENT-ANALYSIS-2026-12-16.md) §9 |

### 26.2 五维能力证据矩阵（实施后逐格填证据，不以声明字段代替执行）

分析 F1 指出“声明/配置、执行接线、用户可见结果、持久化/重开、异常恢复”不能互相替代。本版每项在 §10 与规划验收中按以下五维记录证据，桥调用必须走到实际产物或解析器，不能只回显 state：

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| 类型化参数 | Input 新字段/旧 JSON 兼容/未知类型拒绝 | 手动/工具/桥/定时/Webhook 共用同一解析链，坏参数零页面导航 | 类型化表单控件、就地错误、敏感遮挡；错误不含值 | 保存/重开/导出保留类型声明；类型与默认值冲突阻止保存 | 旧客户端忽略约束的说明；非法/缺省/未知类型阻止运行；运行捕获定义快照 |
| Webhook 签名 | Webhook 元数据与 vault 秘密引用；旧 token-only 兼容 | `handle` 传参→验签→时间戳→重放→payload/预检→并发→202，先于解析与占槽位 | Sheet 显示监听/签名状态、短指纹、宽限到期/撤销；复制示例无真实秘密 | vault 重开、备份/复制/导出剥离 secretRef、导入禁用；任务签名回归不回归 | 401 不写缓存不执行；429 可退避重试；503 不降级 token-only；禁止/删除清理引用 |
| 过滤清单迁移 | schemaVersion/URL 规范化/上限/仅 URL 来源 | preview 零网络；apply 按 planID+选择原子应用，显式启用后才拉取/编译 | 导出显示本地遗漏与 URL 查询凭据提醒；预览分类/计数；编译失败独立保留定义 | 导出→再导入幂等；保存定义+meta 重开；不导出缓存/时间/source id | stale-plan 409、无部分写、失败不误报、事务恢复仅按本次记录 ID |
| 站点策略迁移 | host 严格校验、仅 host 规则、schemaVersion/上限 | preview/apply/restore 从原计划重算；resolver 观测 host 优先级；桥不注册为 Agent 工具 | 冲突/新增拒绝/放宽逐条标识；按钮写“应用 N 条：新增拒绝…允许…”；恢复差异预览 | 规则与备份重开；只保留最近一次站点备份；恢复后保留后来改动/冲突选择 | 未选 allow 不写；未知工具整条拒绝；stale/backup 失败无部分写；不改变 forceConfirm/DPP deny/全局 |
| 混音快照 | Project Optional、schemaVersion、≤12、仅 audio/video 轨 | snapshot apply 按 trackID 匹配、先校验全部再一次 commit/undo；重建预览一次 | 列表显示有效/缺失轨与差异；应用后“已修改”比较而非永久 activeID；不自动试听 | 保存重开保留；方案管理/应用均入 undo；导出启动捕获设置 | 坏快照按项隔离保留原始 opaque、未知版本只读忽略提示；缺轨重算 audible；坏增益不部分写 |
| 透明裁切 | base 像素 rect/阈值 0–254/padding 0–1024/16bit 判定 | 后台 tile 扫描、取消/参数合并、revision 校验后 `setCrop`；预览零写 | 显示原画布/当前导出/建议边界/尺寸；全透明与无变化无 undo；隐藏层保留说明 | manifest crop 字段/保存重开/清 crop 恢复；对象规格未变；导出消费同一 crop | 动图拒绝、超限拒绝、取消不回滚其它编辑、文档变化标过期待重算、扫描失败不写 |
| 冻结窗格显示 | 读现有 frozenRows/frozenColumns；R/C 原始坐标；有效值钳制策略 | 四区布局/命中/滚动偏移/隐藏行列/排序过滤映射；编辑原 CellRef；Writer 原样保持 | 固定区域与主体滚动、行列标题可见、降级横幅与跨界合并只读提示；R=0 可见变化三语说明 | 保存重开不改未编辑 XML；关闭冻结不改文件/条件映射可恢复 | 跨界合并只读；超视口 50% 或超宽高降级普通滚动且不改源；无匹配不丢冻结行；20k 行虚拟化不 O(rows) 扫描 |

### 26.3 分析列出但本版明确不做（写入后续参考）

| 候选/方向 | 本版处理 | 后续入口（`ROADMAP-BACKLOG.md`） |
|---|---|---|
| A-01 权限决定解释、A-02 记忆来源、A-03 归档连续性、A-04 未知费用、A-06 技能契约 | 不在本版；A-05 迁移独立，不复制 resolver | 阶段 B1/B3 候选；先查审批历史/记忆/预算现有字段 |
| F-02 运行失败分类/业务终态、F-03 适配器健康原因、F-04 只读 Studio 校验、F-05 动作试跑、F-06 表达式/续跑 | 本版只做 F-01 输入；不新增失败分类或动作试跑 | F-02/F-03/F-04 近期核查；F-05/F-06 暂缓（审批/DSL 前置） |
| W-02 unknown 副作用恢复、W-03 触发到产物关联、W-04 队列接管、W-05 研究来源、W-06 批处理局部重试、W-07 持久投递 | 本版只补 W-01 认证；明确 202 不承诺必达/恰好一次 | W-02/W-03 优先；W-07 在 W-01/02/03 稳定且有真实断电需求后另设计 |
| V-01 预览/导出特征素材、V-02 取消链实测、V-04 导出失败分类、V-05 HDR、V-06 嵌套/总线 | 本版 V-03 混音快照仅按 §16；V-02 做成第 0 天验证，不预造 generation | V-02 近期；V-04 后续；V-05/V-06 独立 spike/暂缓 |
| I-02 格式降级摘要、I-03 对象重编辑矩阵、I-04 大图内存、I-05 批处理补跑、I-06 RAW/CMYK/PatchMatch/分块 | 本版 I-01 只做透明边 + setCrop；按 §17/§27 保留四层证据，不扩格式/色彩 | I-02/I-03 近期核查；I-04/I-05 后续；I-06 独立 spike 暂缓 |
| O-02 公式缓存状态、O-03 源文件版本冲突、O-04 PDF 涂黑残留检查、O-05 兼容矩阵、O-06 Markdown/白板、O-07 50k/公式引擎/自由画布 | 本版 O-01 只做冻结显示；不宣称公式重算/涂抹安全/大表引擎 | O-02/O-03 近期；O-04/O-05/O-06 后续；O-07 独立 spike 暂缓 |
| B-01 会话恢复状态、B-02 下载恢复说明、B-03 隐私作用域、B-05 同步失败、B-06 扩展能力 | 本版 B-04 迁移独立；不重开已实现的挂起恢复/下载 checkpoint/隐私容器 | B-02/B-03 近期小核查；B-01/B-05/B-06 后续 |
| R7 领域路由拆分试点、R8 活跃文档事实对齐、R9 表达式/持久投递、R10 广度扩张 | 本版不改 AutomationServer 大路由结构、不强推文档全量重构；只新增单领域路由/文档入口 | R7 随工作流触达做小试点；R8 作为后续低风险维护；R9/R10 暂缓 |

## 27. 实施第 0 天：前置验证与 Go/No-Go

以下验证先于任何用户可见 UI，结果写入 §10 与对应提交；验证失败先改设计或整项顺延（并记录原因），不能把失败隐藏为“稍后补”，也不能为了通过而缩小到只交入口。

| 编号 | 验证对象 | 最小夹具与做法 | 通过条件 | 失败时处理 |
|---|---|---|---|---|
| G1 | typed number 跨入口精度（F2） | Core/Player 参数化夹具过五入口；大整数、`-0`、前导零、科学计数、Webhook JSON number、布尔/字符串边界；错误无值回显 | 五入口产生同一规范字符串表；typed number 不接受 JSON number → 400 `numeric-input-requires-string`；旧 string hook 行为保持 | 调整解析适配而非在 UI 先兜底；无法兼容则 P0 类型项暂缓，不降级为“只改表单” |
| G2 | vault/凭据生命周期与故障注入（R2/F4） | 读旧 vault 样本（aiKeys/sync 键完整）、非交互路径、注入 vault 写失败/prefs 写失败/清理失败/preload 延迟/秘密不可读，验证旧字段不丢且无授权弹窗 | 旧 AI/sync 数据不变；非交互可用；任何失败 fail-closed（503/恢复入口），不自动降 token-only，不把密钥写回 Workflow/导出/日志 | 签名项整项暂缓（不能用明文 trigger 字段赶工）；先补最小凭据事务与补偿 |
| G3 | 图像 crop 与对象保持（R3/I-01） | 最小工程含平移/旋转文字、形状、位图局部蒙版、矢量蒙版、隐藏层；在现有 crop 与全画布分别扫 alpha；核对 PNG/PSD/ORA/批量导出对 `cropRect` 的一致性；清除裁切恢复；保存重开再编辑 | 合成像素按声明容差一致；textSpec/shapeSpec/offset/masks 未变；`setCrop` 一次 undo；清 crop 恢复原内容；各导出消费同一 crop（若 ORA 等未消费，列入本项前置修正/明确降级） | 先修最小共同消费路径；若必须改文档原点/全对象坐标或无法保持对象，I-01 整项顺延 |
| G4 | 冻结四区布局原型（R4/O-F1） | 合成 R=0/1、C=0/1、隐藏行列、跨界合并、排序/过滤、20k 行夹具；注入 scrollOffset 验证固定 rect、主体位移、命中编辑原 `CellRef`、降级阈值与恢复 | 同固定格前后 rect 不变；编辑写回原始坐标；跨界合并整范围只读；>视口 50% 或超宽高进入可解释普通滚动降级；无匹配保留冻结行；虚拟化不扫全表 | 布局/命中任一不成立则 O-01 整项顺延；不先做“只显示固定标题”半项 |
| G5 | 预览重建取消链（V-F2/V-03） | 快速连续应用 A/B、切项目、删轨、关编辑器的封闭夹具；记录重建次数/旧 composition 是否迟到覆盖及取消响应 | 现有 rebuildTask.cancel + 取消检查已阻止旧结果覆盖新状态；若发现具体 await 后迟到点再在该边界加版本保护 | 不重复造取消体系；确认缺口后做最小 generation/revision 修复并补定向 |
| G6 | 迁移需求与现有备份/同步（B-F4） | 查现有备份/同步/导入导出是否有订阅清单或策略覆盖；记录用户可见缺口与不重叠范围 | 确认 v0.9.30 manifest/transfer 只补确实缺失的带预览迁移；若已有等价入口则改做解释/发现入口并降级范围 | 不造平行导出入口；把已覆盖功能记入后续参考而非硬塞版本 |
| G7 | 表格/图片/视频基线测试成本 | 为 G3/G4/G5 记录固定夹具体积、墙钟、峰值内存和测试跳过条件（无前台依赖） | 夹具可在后台封闭实例自动执行；预算先记录基线，再由实测定回归阈值 | 不把合成整幅缓存与 tile buffer 混为一个数；未测不写虚构预算 |

**容量与裁剪规则补充**：G2、G3、G4 是三项结构风险；若三者同时需要扩大范围，按 §21 裁减顺序先裁混音快照、再裁订阅清单，冻结/透明裁切任一 Go/No-Go 不通过则整项顺延；P0 两项只通过 G1/G2 后才继续投入，不以“有字段/有开关”替代。A1/A2 先形成可用主线，B–D 按容量接入。

## 28. 跨条目协议、错误码与失效规则

### 28.1 统一预览壳与校验顺序

复用 §19/§23.3 的 plan 生命周期，不合并业务 Core：`parse (schemaVersion/大小/上限) → 规范化/严格校验条目 → 对当前 baseRevision 分类差异 → 生成内存 plan（id/expiresAt/digest/entries）→ 用户选择 → apply 重验 planID/digest/baseRevision/选择子集 → 写备份/事务提交 → 返回计数摘要`。过程顺序固定：
1. 解析与大小/数量上限失败：整份拒绝，不产生 plan；
2. 预览不写盘、不联网、不执行工具；
3. apply 只接受 `planID` 与显式选择 ID，不信任客户端分类/最终规则；已选非法项整批拒绝；
4. `baseRevision`/`digest` 改变返回 409 `stale-plan`，展示刷新提示，不自动应用旧 diff；
5. 同一 plan 已应用后重发返回原结果摘要或 `plan-already-applied`（仅进程内最近 20 条；不承诺跨重启幂等）；
6. 事务前备份失败不写主数据；写后校验失败回退到事务开始状态，不报告成功。

**稳定错误/状态约定**：桥返回 `{ok:false,"error":"<稳定短码或摘要>","errors":[...]}`（需要时）；工具文本以 `Error: ` 开头，不回显用户输入值、URL 查询参数、秘密、文件内容或敏感枚举值；UI 按 code 生成本地化文案，核心只返回 code/字段名。新增桥端点必须同步 `ep()`、`docs/BRIDGE.md`、`tests/check-routes.py` 与定向夹具；不注册能批量放宽权限的新 Agent 工具（策略迁移仅本机桥/UI）。

| 域 | 代表错误/状态码 | 触发条件 | HTTP / 返回 | 副作用与说明 |
|---|---|---|---|---|
| 通用预览 | `stale-plan` / `invalid-selection` / `plan-already-applied` / `expired-plan` | revision 改变、选中项失败、重复 apply、超时 | 409 / 400 / 200 摘要 / 404 | 无写入；保留可重试信息；不自动重算旧 diff |
| 类型化参数 | `unsupported-input-type` / `invalid-default` / `range-invalid` / `duplicate-choice` / `required` / `length-exceeded` / `invalid-number` / `out-of-range` / `invalid-boolean` / `invalid-enum` / `invalid-url` / `numeric-input-requires-string` / `sensitive-not-allowed` | 声明或值不符合 §12/§23 | 400 + errors 列表；工具 `Error: ` | 拒绝保存声明或阻止运行；零页面副作用；不返回值/默认值内容 |
| Webhook 认证 | `missing-timestamp` / `invalid-timestamp` / `stale-timestamp` / `missing-signature` / `invalid-signature` / `replay-detected` / `busy` / `workflow-ineligible` / `credentials-unavailable` | 见 §13.4 | 401 通用体 / 429 Retry-After / 422 / 503；仅本机诊断原因 | 401 不执行不写缓存；429 可退避重试；503 不降级 token-only；日志不含 body/token/签名 |
| 订阅清单 | `unsupported-schema` / `too-large` / `too-many` / `invalid-url` / `duplicate-in-file` / `invalid-selection` / `compile-failed` | schema/大小/URL/选择/后续编译 | 400 整份或预览无效项；编译失败保存在行 error | 导入不联网；失败不部分写；编译失败保留定义并另报状态 |
| 站点策略迁移 | `invalid-host` / `unknown-tool` / `allow-not-selected` / `stale-plan` / `backup-write-failed` / `restore-conflict` | host/目录/选择/过期/备份冲突 | 400 / 409 / 413 / 失败无写入 | 未知工具整条禁选；放宽需显式 ID；forceConfirm/DPP deny/全局不动 |
| 混音快照 | `snapshot-limit` / `name-invalid` / `duplicate-name` / `unsupported-snapshot-version` / `malformed-snapshot` / `project-revision-conflict` / `unknown-snapshot` | 模型/名称/旧版本/并发 revision | 400 / 404 / 409；列表项带错误摘要或忽略计数 | 坏项隔离不阻断工程打开；无变化不 commit；应用一次 undo；不改音频资源 |
| 透明裁切 | `unsupported-animation` / `too-large` / `no-content` / `unchanged` / `invalid-threshold` / `invalid-padding` / `scan-cancelled` / `stale-preview` | 动图/超 100MP/全透明/无变化/参数/取消/文档变更 | 状态或 400；预览/应用带 generation+revision | 全透明/无变化成功但无 undo；取消仅清任务；应用前 revision 不符拒绝 |
| 冻结窗格 | `unsupported-format` / `frozen-layout-fallback` / `cross-boundary-merge-readonly` / `invalid-pane-state` | CSV/TSV、超视口/超宽高、跨界合并、坏 pane 值 | 诊断状态（自动化模式）与 UI 提示；不写文件 | 降级不改 XML；跨界合并整范围只读；排序/过滤不写视觉行序；有效冻结数按原始索引钳制 |

### 28.2 跨条目共享约束

- **稳定身份**：跨 await/异步预览只绑定 `session/file`、`documentRevision`、`projectRevision`、`policyRevision`、`workflowID`、`planID`、`tabID` 等稳定 ID；不退回“当前活动编辑器/选中标签”猜目标，预览期间切换对象一律报过期/冲突。
- **内存计划与秘密隔离**：plan 只驻内存、不含秘密/完整文件内容（清单条目 URL 按用户导出场景返回），重启失效；密钥仅走 AppSecretsVault 引用，View.body 不读 Keychain、普通 state/list/快照/日志不出现秘密。
- **不新增同步域**：本版所有配置迁移/方案/裁切/冻结显示均复用既有本地存储和工程文件，不新增后端同步域；工作流导出/复制剥离监听 token 与签名引用，导入/恢复重新生成本机凭据并保持禁用。
- **并发/取消语义**：UI 预览可取消，后台已接受运行不静默取消；提交前无 await 的 revision 检查 + 单次 commit/undo；快速连续操作只允许最新结果生效。

## 29. 各条目补完：线框、真值表、状态机与预算

### 29.1 过滤订阅清单（补 §1/§14）

```text
导出订阅清单
  URL 订阅 3 条（2 条启用） · 本地规则 2 个需单独导入
  [✓] 展开完整来源（查询参数可能含凭据）
  [取消] [导出订阅清单]

导入订阅清单
  新增 2 · 已存在 1 · 无效 1 · 本地列表不迁移
  [✓] 公司订阅    https://rules.example.com/a.txt    新增 · 默认保持关闭
  [✓] 内部订阅    https://intranet.example/b.txt      新增 · 规则列表 enabled=true
  [ ] 已存在同 URL（保留本机名称/开关）
  导入后 [保持关闭] / [按清单启用新增 2 项]   [取消] [导入 2 个订阅]
```

| 输入状态 | 是否可选 | 默认选择 | apply 行为 | 说明 |
|---|---|---|---|---|
| 新增有效 URL | 是 | 选 | 创建定义，默认 enabled=false；仅在显式“按清单启用”且源 enabled=true 时启用新增项 | 仅 URL 来源，本地来源计入 `omittedLocalCount`，不迁移缓存/时间/source id |
| 已是本机同规范化 URL | 否 | — | 不改本机名称、开关、错误 | 保留本机优先，不重复新增 |
| 文件内同 URL 重复 | 否 | — | 整组 duplicate-in-file，提示修正文件 | 不按最后一条静默覆盖 |
| URL 非法/凭据/超长 | 否 | — | invalid 条目只显示 code，不写入 | 非法选择被服务端拒绝，不部分写 |
| 结构/版本损坏或 >100 条/256KB | 整份失败 | — | 无 plan/无写入 | 错误码不包含 URL 查询凭据 |
| apply 后编译失败 | — | — | 定义/开关保留，行错误显示，其他成功项不回滚 | 拉取/编译是 apply 后的独立状态 |

**状态**：`idle → previewing → previewed(planID,targetRevision,digest,expiresAt) → applying → applied`；`previewed → stale(409 刷新)`、`applying` 失败回退原位。预览不发起网络请求；显式启用后才按既有并发上限拉取编译；编译结果不阻塞其它定义导出。

### 29.2 站点策略迁移（补 §2/§15）

```text
导入站点规则
  文件：site-rules.json（12 条，1 个未知工具、1 个非法 host 不可选）
  新增拒绝 3 · 新允许 2（默认不选） · 冲突 2 · 相同 4 · 无效 2
  [ ] 新允许仅显式勾选（放宽项以“允许”文字标出，不靠颜色）
  [取消] [应用 3 条规则：新增拒绝 3]
```

| 文件条目 | 本机状态 | 默认选中 | 覆盖规则 | 失败/恢复 |
|---|---|---|---|---|
| 合法 host + 已知工具 | 无规则 | deny=选；allow=不选 | 写 host 规则；ask 不写；全局/forceConfirm/DPP deny 不动 | allow 未显式 ID → 400；未知工具/坏 host 整条不可选 |
| 任意 | 同决定 | — | unchanged 禁选 | 不产生无变化 commit |
| allow/deny | 现有 allow 冲突 deny | 不选 | 保本机；只有明确覆盖才改 | 覆盖也以文本记录“放宽/收紧” |
| allow | 现有 deny 冲突 allow | 不选 | 本质为放宽，必须显式勾选 | 不默认放宽 |
| 任意 | 迁移后本机又有改动 | — | restore 预览只恢复仍与本次结果一致的 key，冲突逐项选择 | 备份文件失败不应用；恢复不抹后来新建规则 |

**状态**：预览页不借 Agent 审批卡、不执行工具；apply 只收 `planID + selectedEntryIDs + selectedAllowEntryIDs`，Core 重算 before/after；备份为站点规则全集的本机受限目录（仅最近一次）且写失败不应用；恢复是差异预览，不是清空重写。

### 29.3 混音快照（补 §5/§16）

```text
混音方案
[保存当前混音…]
  对白清楚   12-16 10:40  3 轨有效   [应用]
    对白 0 → -3 dB · 音乐 solo 开 → 关
  音乐突出   历史        2 轨有效 · 1 轨已删除（忽略）  [应用]
  [取消] [重命名] [删除]
```

```json
{
  "schemaVersion": 1,
  "id": "UUID",
  "name": "对白清楚",
  "createdAt": "2026-12-16T10:40:00Z",
  "tracks": [
    {"trackID":"UUID","muted":false,"solo":false,"gainDB":-3.0}
  ]
}
```

- **错误隔离/未知版本**：`Project.mixSnapshots` 为可选封装；逐元素先按原始 JSON/信封解码，合法 v1 进 `VideoMixSnapshot`，坏项或未知 `schemaVersion` 进只读 opaque 保留并在编码时原位写回（不丢未知项、不把整工程解失败），列表显示“已忽略 N 项”；未知版本不可应用/修改，只可提示升级。
- **匹配真值表**：轨道存在且 audio/video → 应用 muted/solo/gainDB（false/0 规范回 nil）；仅 text → 忽略；缺失轨 → 计数 missingTrackIDs，不新建；新轨 → 保持现值；缺失 solo 轨后按剩余轨重算 `anySolo/audible`，不得让不可见 solo 压静音。
- **生命周期**：保存/重命名/删除/应用均标脏并参与既有 undo（旧 undo 快照保存方案列表，撤销轨道操作不清方案）；无变化应用不新增 undo；导出启动捕获 snapshot/project revision，之后切方案不影响运行中导出；切换 A/B 依赖已有 `rebuildTask.cancel` 检查，仅在 G5 发现具体迟到 await 点后加最小版本保护；不维护永久 activeSnapshotID，差异由当前轨集合比较。
- **性能/体积预算**：仅存 UUID/名称/布尔/有限 Double，不存音频路径/资源；12 方案 × 每方案 ≤ 轨道数，JSON 体积按项目实测记录（目标 ≤32KB/工程）；应用只触发一次重建预览，列表差异计算 O(轨道数)，不引入实时混音/总线。

### 29.4 透明裁切（补 §6/§17）

| 场景 | 扫描范围 | 阈值/边距 | 结果/写行为 | undo/状态 |
|---|---|---|---|---|
| 四边透明内容居中 | 全画布（无旧 crop） | 阈值 0，纯透明；alpha>阈值 为内容 | 返回内容 base 像素 rect；apply setCrop | 一次 undo；清 crop 恢复原图 |
| 不透明满幅 | 全画布 | 任意 | `unchanged` | 无 commit/无 undo |
| 全透明画布 | 全画布 | 任意 | `no-content` 保持原画布 | 无 commit |
| 半透明/16bit 极淡边缘 | 源精度 | 阈值/255，严格 `alpha_norm > threshold/255` | 16bit 不能先转 8bit 抹掉边缘 | 预览/应用一致 |
| padding >0 | 默认旧 crop 或全画布 | 0–1024，与扫描范围相交 clamp | 裁切框不大于扫描范围；pixel 半开区间 `[minX,maxX)` | 一次 undo |
| 已有 crop | 默认现有 cropRect | 阈值/padding | 更小 rect 替换；显式“全画布重新计算”可替换旧 crop | 旧 crop 在 undo 快照 |
| 动图/多帧 | — | — | `unsupported-animation` 拒绝，不按当前帧改所有帧 | 不改文件 |
| 文档变化/取消 | — | — | revision 不符标过期禁用；取消仅停任务 | 不回滚期间其它编辑 |

- **状态机**：`idle → scanning(gen, revision, progress) → ready(rect, empty|unchanged|changed) → applying`；参数变化 150ms 合并并取消旧任务；`ready` 遇文档变化→`stale` 自动重算；`apply` 无 await 校验 `expectedDocumentRevision` 后 `setCrop` 一次 undo；`no-content/unchanged` 是成功无操作。
- **导出一致性（I-F2/R3）**：以 base 像素为准，核对显示、PNG/PSD/ORA/批量等消费 `cropRect` 的路径；ORA 等若未消费 crop 必须在本项补齐或明确降级并显示，不得在 UI 宣称跨格式一致。验证对象四层：合成像素（容差 8bit≤1、16bit 归一）、对象规格（textSpec/shapeSpec/offset/masks）、重编辑后渲染、保存重开/清 crop 恢复。
- **性能预算（先量后定阈值）**：后台 tile 256–1024，tile 临时 buffer ≤16MB；主线程无扫描循环；取消在下一 tile 边界；不得把已分配整幅合成缓存算作流式内存。10MP/50MP 夹具记录总耗时/扫描耗时/峰值内存，再加既有缓存成本；超 100MP 先拒绝并给原因；不改变全局 250MP upscale 护栏。

### 29.5 冻结窗格（补 §7/§18）

```text
[冻结 2 行 / 2 列 · 原始坐标不重排 · 排序仅作用于非冻结区]
┌ 行号 │ 冻结列 A B          │ 可横向滚动列 C D … ─┐
│ 1 ✓  │ [固定]              │ [随 x 滚动]          │  ← 顶部固定（随 x）
│ 2 ✓  │ [固定]              │ [随 x 滚动]          │
├──────┼─────────────────────┼──────────────────────┤
│ 3…   │ [随 y 滚动]         │ [随 x/y 滚动]        │  ← 主题区
└──────┴─────────────────────┴──────────────────────┘
```

| 条件/输入 | 显示行为 | 编辑/写入 | 文件影响 |
|---|---|---|---|
| 有效 R/C（钳制 `min(max(0,R),rowCount)` 同理 C） | 四区 clipRect/可见集；行号栏独立；隐藏行列先按原索引过滤尺寸 | 固定区/主体命中原 `CellRef`，唯一编辑 overlay | 不改文件；坏 pane 值只在视图钳制并提示 |
| R=0（XLSX 文件未冻结） | 遵守文件 R=0：首行随内容滚动；排序按钮用独立控件（CSV/TSV 保留旧首行行为） | 首行仍可编辑；排序不写视觉行序 | 三语说明可见变化；CSV/TSV 不伪装冻结元数据 |
| 排序/过滤 | 冻结行不参与 UI 排序/过滤；非冻结数据区用原始行 ID 映射；无匹配仍显示冻结行 | 保存按原始 CellRef 打补丁 | 不改磁盘值/合并/条件；关闭冻结保留条件只换映射 |
| 跨边界合并 | 临时降级不合并，仅 anchor 显示值，其余格轻微边界提示；整范围只读并提示 | 不能在尾格写；工具/桥不视为解除合并 | merge XML 原样 |
| 冻结区 > 可用内容宽高 50% 或单行/列超视口 | `frozen-layout-fallback` 普通滚动模式+横幅显示原冻结数与恢复/设置入口；窗口放大重评估 | 可正常滚动编辑，不隐藏不可达单元格 | 不改文件 |
| 20k 行/大表 | 前缀和+二分求可见区，不遍历全表；冻结区同样虚拟化或降级 | 无全量 SwiftUI 节点 | 不改变 20k 护栏 |

**状态/证据**：`layout(frozenCounts, hiddenRows/Cols, mergeRanges, visibleMapping, viewport, scrollOffset) → regions + visibleCellRefs + hitTest + fallbackReason`；原型验收（G4）通过后才接完整 Viewer，失败整项顺延；自动化注入 scrollOffset 断言固定 rect 不变、主体位移、命中写回原位置、保存重开 XML 一致；AX/离屏几何与 20k 行虚拟化是验收证据，不是“JSON 回显 frozenRows”。

### 29.6 类型化参数与 Webhook 签名（补 §3/§4/§12/§13）

| 输入示例 | 类型 | 首尾空白 | 有效/结果 | 规范变量 |
|---|---|---|---|---|
| `" 42 "` | number | 去除 | 是/范围比较后 | `"42"`（不重写数字） |
| `"01"` / `"+1"` / `".5"` / `"1."` / `"1e3"` / `NaN` | number | 去除 | 否 `invalid-number` | 不产生变量 |
| `" TRUE "` / `"false"` | boolean | 去除并小写归一 | 是（只接受 true/false；Webhook JSON bool 亦可） | `"true"`/`"false"` |
| `"news"` / `" News"` | enum | 不裁 | 仅精确匹配声明 choices | 原值 |
| `"https://a.example/x"` / `"ftp://..."` / 含 userinfo | url | 去除 | http/https 绝对地址且无 userinfo；不自动补 scheme | 原地址（去首尾空白） |
| `""`（可选） | 任意 | — | 保留空串；required 拒绝 `required` | 空串 |
| `false` / `0` / 缺键 | boolean/number/可选 | — | false/0 是有效值；缺键走默认或未提供；可选无默认为空串 | 按声明 |

- **Webhook 签名状态真值表**：`listenerEnabled=false` → 404；`listenerEnabled=true && signingEnabled!=true` → 旧 token-only 兼容，Sheet 标“未签名”；`signingEnabled=true && secretState=current` → 时间戳 ±300s + HMAC + replay 后进入 payload/预检/并发；`signingEnabled=true && secretState=unavailable` → 503 且绝不降级 token-only；`rotate` 后 current+previous 均有效直到 `previousSecretExpiresAt`，`retire` 立即失效，`disable signing` 清空/降级需显式确认并保留密钥以便再启用。所有认证失败原因仅本机诊断，401 响应体通用。
- **Webhook 故障注入矩阵（G2 扩展）**：vault 写失败不启用；prefs 元数据写失败回收孤立 vault 新记录；rotation 第二步失败继续旧配置；retire 先停内存 previous 再清 vault；删除工作流先停路由再清引用，清理失败记待清 ID 不恢复监听；preload 未完成按 `credentialsUnavailable` 处理；旧 vault 缺字段/旧 AI/sync 键无损；复制/导出/备份恢复剥离 secretRef/token 并保持禁用；日志/快照/错误不回显 token/secret/签名/body/输入值。
- **签名计算细节**：`HMAC_SHA256(key=normalizedSecret.utf8, data=UTF8(timestampASCII + "." + rawBodyBytes))`，secret 规范化去首尾空白+小写，hex 字符串的 UTF8 字节作为 key（不是解码后的 32 字节）；示例仅用环境变量占位符，不打印真实值；发送方必须对原样 body 字节签名。

## 30. 跨版本持续参考的落地机制

1. **每个后续版本规划必须显式引用分析候选与报告**：在 `ROADMAP-0.9.xx-PLAN.md` 头部写 `> 参考分析：...候选 IDs...`，条目设计先给出当前源码/文件:行证据与“为何不是已存在能力”；不复制历史 MISSING 断言，进入前用 grep/读码复核。
2. **候补池作为唯一跨版本索引**：`docs/ROADMAP-BACKLOG.md` 维护候选 ID（B/A/F/W/V/I/O 与 R/F）、来源报告、前置核验、首交付、验收/依赖、相对阶段与状态（候补/已纳入 vX 规划/实施中/已交付/暂缓）。取项时更新状态，实施完成后追加链接，不改写分析原文；分析文档末尾仅追加后续结论链接。
3. **本版完成后的延续关系（供下一版取项）**：F-01 → F-02/F-03/F-04；W-01 → W-02/W-03/W-06；V-03 → V-02/V-04/V-01；I-01 → I-02/I-03/I-04；O-01 → O-02/O-03/O-04；B-04 → B-02/B-03/B-01/B-05；A-05 → A-01/A-02/A-04/A-06。每项后续先复核本版是否已顺延或解决，不能因为本稿列出就当成必须做。
4. **分析→计划→实现→历史闭环**：规划引用候选 ID 与五维证据目标；实现/验收记录实际命令、数字、失败/跳过原因与 commit；AGENT-HISTORY 记录本版沉淀；分析报告末追加“后续结论见 …”链接（保留原结论不改写）。
5. **不预占版本号、不自动发版**：`ROADMAP-BACKLOG.md` 的阶段/主题只是候选取项参考；实际版本范围、优先级和是否发布由用户按 `VERSION-PLANNING.md` 决定；每版仍遵守只测改过项、全自动、环境跳过单列、发布只在用户说「发」后。

## 31. 完成定义（DoD）与第二轮验收清单

- [ ] 每项 Core 为 Foundation-only（或 Rust 等价纯逻辑）并加入 `tests/run.sh` SOURCES；纯逻辑单测覆盖声明/计划/真值表/旧数据/错误码，不依赖 UI。
- [ ] 每项有独立定向检查写入 `tests/targeted.json`，至少覆盖：正向用户旅程、失败零副作用、取消/过期/重开/旧版本兼容、五维证据中跨入口/回读断言；实际数字回填规划稿，不预填成绩。
- [ ] 桥端点/命令有 `ep()` 文档、路由与静态闸门；工具描述同步（本轮无新工具名，新增/改动的 description 必须同步夹具）；错误统一 `Error: ` 前缀、不泄漏值/秘密。
- [ ] UI 有明确可见结果（非仅 state 字段）、三语文案、AX 标识/顺序/帮助、空态/错误态/失焦与取消；适用项有离屏快照且不要求前台。
- [ ] 持久化/Old data：新字段 Optional + 手写 `decodeIfPresent`；旧工程/旧配置/未知 schema 可读或明确隔离；不新增同步域；`git diff --check` 干净。
- [ ] 文件类：原地写先 `.bak`，zip/OOXML `unzip -t` + 独立回读；安全/转换写新文件；不覆盖源；不重开 App Sandbox、不触安装版、不注入全屏覆盖脚本。
- [ ] 安装/运行类：只用封闭 `launch-hermetic.sh` + 数据目录 + e2e_guard；验证用户偏好指纹未变、startup 四项隔离；不借前台、不留假端点/进程。
- [ ] 每项在规划 §10 和实施记录中填五维证据、实际测试数字、环境跳过原因、已知降级与回退；分析候选状态同步到 `ROADMAP-BACKLOG.md` 并在相关报告末尾追加结论链接（不改写旧结论）。
- [ ] 版本收口：CHANGELOG（Unreleased）、What's New ≥3 条三语、本地化覆盖/格式、桥/工具/约定/定向登记静态闸门、Debug 构建、相关回归；发版仅按 `VERSION-PLANNING.md` 与 `scripts/release-gates.sh` / `scripts/release.sh`，等待用户明确说「发」。

## 发版记录（2026-12-16）

- **用户授权与合并**：用户明确说「发」。`git fetch origin` 初次因 HTTPS 超时失败后经 GitHub API 核实 `origin/main` 为 `89aa3f66`（与 `origin/main` 本地 ref 一致），将 `feat/v0.9.30` 快进合入 `main` 到 `42ca102c`；随后用 SSH fetch 取回 tag `v0.9.30`。
- **发版闸门**：在 `main` 跑 `scripts/release-gates.sh 0.9.30`，回执 `tests/.release-gates-0.9.30.json` 由提交 `f2eb19cd` 落库：`releaseBuild=passed`（增量 Release 构建，0 条非阻塞警告）、`smoke=passed`（48/48，后台封闭实例）；`harness/190/agentEval/perf` 默认 `skipped`（按需口径不跑）。日志目录 `/var/folders/1y/m98f29c92xx6bsdn0p50n5zh0000gn/T//desire-release-gates-0.9.30-20261216-203448`（本机本次）。
- **冻结/推送**：`scripts/release.sh 0.9.30` 从 main 创建 `release/v0.9.30`，冻结 CHANGELOG（`[Unreleased]` → `[v0.9.30]`）、版本号 `MARKETING_VERSION=0.9.30` / `CURRENT_PROJECT_VERSION=671`、website zh/en/llms/sitemap 同步，提交 `1e2352330ea27502dfafe1676523d23469f905b8` 并推送 release 分支；脚本内 `tests/run.sh` **7954/0**、What's New 0.9.30、本地化 8188 键/格式 946 键、约定/路由静态门与 `check-rust.sh`（fmt/clippy/test）全过。
- **本地双架构发布**：`scripts/release-local.sh 0.9.30 --from build` 加载 `~/.config/desire-signing/env.sh`，用稳定身份 `Desire Local Signing`（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）签名并上传/回验；Xcode 27.3 (27C47) 构建 arm64 + x86_64 Release 均为 **0 警告**；本机无 Rosetta 按脚本跳过 x86_64 sidecar 执行握手（架构与签名已校验）。
  - Release：https://github.com/browser-rs/Desire/releases/tag/v0.9.30
  - tag：`v0.9.30` → `1e2352330ea27502dfafe1676523d23469f905b8`（已验证 SHA 与 Release targetCommitish 一致）
  - 资产：`Desire-v0.9.30-macos-arm64.zip` **70,684,382 B**（SHA-256 `895ae9deccf807348fa5c8556460467f480cc73e73b3fcf24098330833b184ef`）、`Desire-v0.9.30-macos-x86_64.zip` **73,994,949 B**（`abd16542554d0609f7b57c5520d58bc8dabf473ca972d0ecf69c908ea5b5e8e4`）、`SHASUMS256.txt` 195 B（digest `9172059d620e56a3949c5773a42167ab76f992606a076d997249c95f1d9778f1`）、`rollout.json` 35 B（digest `f3689ed12993f5222c89128aaeda46883cef1029046d43946ad0dc33ea8c481b`）；远端 digest 与本地 `SHASUMS256.txt` 校验三方一致，arm64/x86_64 解包、版本 0.9.30、架构与 `codesign --verify --deep --strict` 通过；差量包未构建（可选资产，客户端回退全量）。
- **收尾**：`release/v0.9.30` 已 ff 合回 `main` 并 `git push origin main`（main 与 origin/main 均为 `1e235233`）；线上 Website 部署为手工步（仓库 zh/en/llms/sitemap 已随 release 提交同步）。清理隔离偏好域 `me.siwi.Desire.automation`；用户偏好 `aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`，无测试进程/假端点/占用 8799。
