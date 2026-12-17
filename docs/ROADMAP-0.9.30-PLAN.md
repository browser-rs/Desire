# v0.9.30 规划稿（2026-12-16，详细设计版）—— 输入有约束，自动化有凭据，编辑可复用

> **状态**：规划中，待用户过目；尚未实施。规划落在 `main`，实施建议分支 `codex/v0.9.30`，开发期独立提交、不推送。
> **基线**：源码分析基线 `5976e7b1`；提交文档时已对齐远端 `de846d72`（v0.9.29发版记录回填）。最近已发版为 v0.9.29（tag `v0.9.29` → `2b08fc26`，build 670），本稿不改变其发布内容；此前取证和分析时该版尚待发布。版本继续使用 patch 段：0.9.29 → 0.9.30。
> **主题**：① 过滤订阅清单迁移；② 站点工具策略迁移；③ 工作流 2.5 类型化参数（旗舰）；④ 工作流 Webhook 签名、防重放与轮换；⑤ VideoPro 轨道混音快照；⑥ ImagePro 透明边自动裁切；⑦ XLSX 冻结窗格实际显示。
> **交付清单（目标，均未运行）**：`filter-list-manifest` ≥12、`agent-policy-transfer` ≥16、`workflow-input-types` ≥24、`workflow-hook-signing` ≥22、`video-mix-snapshots` ≥14、`image-alpha-trim` ≥16、`sheet-frozen-panes` ≥16。名称为拟新增定向登记，不代表已有命令或实际成绩。
> **最终闸门**：尚未运行。实施后逐项回填数字；发版前 Release 构建/冒烟；只有用户明确说「发」才发布。tag 由发布流程在验证通过后创建，本地稳定签名为默认轨道。
> **不做**：表达式执行器、工作流断点续跑、远端公网监听、自动授权导入策略、视频声像/总线/实时电平表、HDR/嵌套序列、RAW/PatchMatch/超大图分块、公式重算与 50k 表格、PDF 内容流涂黑、新同步域。

> **阅读导航**：§0–10 为范围与基线；§11 为产品主线；§12–13 为工作流详细设计；§14–18 为其余五项交互与实现契约；§19–21 为兼容矩阵、文件地图与验收；§22 为本次修订记录。

> **七主题专项报告**：[总览与独立报告入口](ANALYSIS-THEMES-2026-12-16.md)，其中ImagePro本次源码复核将自动裁边收窄为复用既有非破坏裁切。

> **配套分析**：[后续改进分析报告](IMPROVEMENT-ANALYSIS-2026-12-16.md)：评估本版取项的价值与结构风险，并提供后续版本参考；不替代本稿交付范围。

## 0. 主题地图与容量

现状依据均相对 `apps/macos/Desire/`；行号以基线为准。EXISTS 表示已有能力，PARTIAL 表示本版补齐已有链路。没有把候补池当作缺失证明。

| 主题 | 现状成熟度与本版落点 | 下一版候补 |
|---|---|---|
| ① 浏览器基础 | 高；自定义 ABP 订阅已交付，本版补订阅清单导入导出 | 本地规则文本打包迁移 |
| ② Agent 基础 | 高；站点策略已能逐项配置，本版补可预览的批量迁移 | 会话分支树、应用内评估运行器 |
| ③ 浏览器 + Agent | 高；工作流参数仍统一字符串，本版补类型约束与表单 | 中断续跑、有限表达式 |
| ④ 替人干活 | 高；任务 Webhook 已签名，工作流 Webhook 补同等级凭据 | 调度运行窗口增强 |
| ⑤ VideoPro | 高；已有 solo/mute/gain，本版补项目内混音快照 | 声像技术验证、总线 |
| ⑥ ImagePro | 高；已有分层裁切，本版补透明边界计算与预览 | RAW 开发、CMYK 软校样 |
| ⑦ 办公 | 高；冻结配置可读写，本版让查看器真正显示 | 大表只读流式加载 |

**范围守卫**：P0 = 类型化参数 + Webhook 签名；P1 = 其余五项。细化后预计 12–18 个工作日，见§21；仅为容量估算。超出容量先裁混音快照，再裁过滤清单迁移；冻结窗格若需要重写表格布局则整项顺延，禁止只保留设置入口却宣称已支持。每主题最多一项；不以凑足七项降低验收要求。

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

扫描范围默认当前cropRect（无则全画布）；可选“全画布重新计算”显式替换旧crop。apply用setCrop更新base像素rect，一次undo；已有文字/形状/蒙版/隐藏层保持原参数，清crop恢复原内容。显示“导出区域尺寸”与“原画布尺寸”，不把导出尺寸冒充canvasSize。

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


## 25. 七主题专项分析带来的勘误（2026-12-16）

- 自动裁边已有非破坏底座：setCrop与manifest crop字段。§6/17已改为复用该路径；§19中裁切撤销/重开仍适用，但不新增坐标迁移。此前要求“扩画布恢复”改为“清除裁切恢复”，因为原画布并未缩小。
- §20实施文件地图中的ImageCanvasCropPlan不再是必需新增；可直接用既有cropRect和alpha边界结果。破坏式flattenCrop对象保持性的独立调查不阻塞本项。
- 视频已有rebuildTask.cancel和取消检查；§16要求先定向验证现有保护，只有发现具体迟到结果边界才增加generation，不重复造取消体系。
- 当前12–18工作日仍是未测量容量区间，不因缩小一项范围就机械减天数；待核心/布局原型后再估。
- 分主题依据与后续候选见[七主题报告](ANALYSIS-THEMES-2026-12-16.md)。


## 26. 运营专项增补（2026-12-16）

用户在七主题分析后要求单独评估并实现社媒/论坛运营与账号管理，并指定掘金、知乎、V2EX、Discourse为首批范围，要求融合DPP/desire-tools和AI浏览器。专题设计、分期与实际验证见[运营系统规划](OPERATIONS-SYSTEM-PLAN.md)、[账号设计](OPERATIONS-ACCOUNT-SYSTEM.md)、[能力审计](OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md)。

首批OPS-1已实现独立账号绑定/会话、明确身份的发布准备、DPP composer优先与读取核对、UI/桥/工具，定向33/33、Debug构建通过；不执行真实公开动作。此增补不表示原七项已实施，也不把四平台真实发布能力提前算入交付；版本最终范围和What’s New在实施收口时重审。


### OPS-2发布闭环基础（用户要求继续，2026-12-16）

冻结审阅→本地明确批准→Discourse会话提交→提交前持久账本/文件锁→独立对象与匿名主题回读→unknown只读协调已实现。`promotion-publication` 40/40、harness7876/0、Debug构建通过。真实平台验证和原七项状态不据此升级；详见[OPS-2设计与实测](OPERATIONS-PUBLICATION-PIPELINE.md)。


### OPS-3 Agent运营执行链（2026-12-17）

账号范围状态查询和只读回执协调已实现；正式Agent回合E98 **30/30（18秒）**，Debug构建通过，用户偏好未变。测试采用脚本模型与loopback论坛，重启后显式恢复登录，不升级四平台真实L3/L4或原七项状态。详见[OPS-3验证报告](OPERATIONS-AGENT-VALIDATION.md)。


### OPS-4账号只读身份观测（2026-12-17）

账号面板/桥/Agent增加verify；Discourse用可见DOM与会话用户ID交叉核对，其他平台明确DOM-only，失败/改绑/解绑不沿用旧证据。Debug构建通过；promotion-identity **25/25（5秒）**，扩充E98 **32/32（19秒）**。真实四平台L3/L4和原七项状态不升级；详见[OPS-4报告](OPERATIONS-IDENTITY-VALIDATION.md)。


### 统一账号管理（2026-12-17）

用户要求的账号管理已实现：运营页入口、搜索筛选、资料新增编辑、启停、会话/核验、解绑与确认删除，revision保护与生命周期联动。promotion-accounts **32/32（3秒）**，Debug构建通过，离屏面板与真实偏好隔离核对通过。真实平台能力不据此升级；详见[账号管理报告](OPERATIONS-ACCOUNT-MANAGEMENT.md)。


### 账号接入引导（2026-12-17）

三步接入、未保存表单围栏、账号/绑定版本保护与幂等保存已实现。Debug构建通过，setup **24/24**，必要回归sessions **33/33**、accounts **32/32**；偏好隔离疑点经安装版运行中两次独立24/24复测记录。详见[接入验证与边界](OPERATIONS-ACCOUNT-SETUP.md)，不升级真实平台等级或原七项状态。


### 回执等待撤销竞态（2026-12-17）

发布回读的网络等待前后复核账号和绑定，撤销后的响应不再升级verified或误标草稿。新定向 **18/18**，发布回归 **40/40**，Debug构建通过；偏好隔离两次独立复测通过，初次指纹变化经过保留在[发布报告](OPERATIONS-PUBLICATION-PIPELINE.md)。未验证真实平台，不升级原七项状态。


### 三平台编辑器预演（2026-12-17）

掘金CM5/短内容、知乎文章/回答、V2EX表单形态通过DPP显式契约与异步回读完善；新定向 **40/40（8秒）**，Debug构建与DPP一致性13包通过。五份模板不进入已验证画廊；真实平台等级不升级，详见[接入报告](OPERATIONS-OTHER-PLATFORMS.md)。
