# ① 浏览器基础能力：分析与迭代建议

> **基线与口径**：2026-12-16，`main` / `5976e7b1`，v0.9.29已实现待发版；v0.9.30仍为设计稿。事实来自本次源码抽查；判断与建议不代表已验证缺陷或已批准排期。未运行本主题行为/性能测试，不沿用历史报告的未复核MISSING结论。
> **用途**：独立支持后续版本取项；与[七主题报告总览](ANALYSIS-THEMES-2026-12-16.md)、[跨模块分析](IMPROVEMENT-ANALYSIS-2026-12-16.md)、[v0.9.30详细设计](ROADMAP-0.9.30-PLAN.md)配合阅读。后续结论追加，历史不改写。

## 1. 结论与产品目标

浏览器基础应优先保证“日常使用连续、状态可信、异常可恢复”。新标签、隐私设置、下载引擎和同步都有生产实现，下一阶段不宜只用菜单和格式数量衡量进步。最值得观察的是：一天使用后标签能否恢复、下载是否准确描述状态、隐私设置是否如实说明边界、配置修改是否在正确的窗口/档案生效。

本报告覆盖标签/会话、导航与站点设置、下载、隐私/拦截、扩展、同步UI；不对WebKit引擎兼容性、公证/passkey申请或服务端可靠性做新的完成断言。它们需要独立核验，不能把平台约束当作短期功能实现项。

## 2. 现有能力与证据

| 子域 | 已核实能力 | 证据 | 本次未证明 |
|---|---|---|---|
| 标签/会话 | Tab有挂起状态捕获/恢复，TabManager管理运行实体 | [TabManager.swift:82](../apps/macos/Desire/Features/Tabs/TabManager.swift:82)、[恢复:133](../apps/macos/Desire/Features/Tabs/TabManager.swift:133) | 强杀、懒建、表单和导航栈所有组合的恢复正确率 |
| 下载 | 异步resume checkpoint、pendingResumeIDs、Rust checkpoint与URLSession路径 | [DownloadStore.swift:90](../apps/macos/Desire/Features/Downloads/DownloadStore.swift:90)、[恢复:431](../apps/macos/Desire/Features/Downloads/DownloadStore.swift:431) | 所有服务器Range/重定向/认证边界 |
| 隐私 | 非持久data store，已开WebView注册后更新Cookie策略 | [PrivacyModeStore.swift:63](../apps/macos/Desire/Features/PrivacyMode/PrivacyModeStore.swift:63)、[策略:163](../apps/macos/Desire/Features/PrivacyMode/PrivacyModeStore.swift:163) | 网络层隔绝/匿名性保证 |
| WebRTC限制 | JS补丁限制peer connection和媒体捕获 | [PrivacyModeStore.swift:82](../apps/macos/Desire/Features/PrivacyMode/PrivacyModeStore.swift:82) | 网络层kill switch，明确不是该能力 |
| 拦截 | 自定义URL列表、本地文本导入、选择性删除 | [FilterListStore.swift:247](../apps/macos/Desire/Features/ContentBlocking/FilterListStore.swift:247)、[删除:325](../apps/macos/Desire/Features/ContentBlocking/FilterListStore.swift:325) | 订阅有效性和网站兼容率 |
| 同步UI | 域状态、变更观察、网络/唤醒协调 | [SyncStore.swift:33](../apps/macos/Desire/Features/Sync/SyncStore.swift:33)、[变更:277](../apps/macos/Desire/Features/Sync/SyncStore.swift:277) | 服务端多设备冲突完全正确 |
| 扩展 | 有extension存储与变更事件 | [WebExtensionStore.swift:16](../apps/macos/Desire/Features/UserScripts/WebExtensionStore.swift:16)、[事件:67](../apps/macos/Desire/Features/UserScripts/WebExtensionStore.swift:67) | 完整MV3或商店生态兼容 |

## 3. 主要分析

### B-F1 状态连续性比单次打开成功更重要

挂起、恢复、关闭、跨窗移动、同步和Agent标签租用可能操作同一运行实体。现有恢复方法说明已有生命周期设计；风险在于新UI顺手读取webView造成懒建失效，或把“持久URL存在”误当作“页面运行态已恢复”。这是假设性风险类别，不是本次发现的新复现故障。

建议后续按运行态列出唯一所有者：谁创建WebView、谁保存恢复快照、谁释放、谁允许后台借用。新增标签相关能力都指定稳定tabID，禁止依赖捕获的数组index。验收看同一tabID在关键阶段的状态，而不是只看标签数量。

### B-F2 下载是多引擎状态机，展示不能依赖某一路回调

pendingResumeIDs说明“用户请求恢复”和“checkpoint已就绪”不是同一时刻。Rust/URLSession/WKDownload的失败和回退应被归一为用户可理解状态，但不应为了统一而丢失真实恢复能力。用户需要知道“等数据准备”“正在重连”“从头下载”差别。

建议先核实现有DownloadItem状态与UI表述，补一张转换图；只对真实缺失的展示/诊断补项。不再重复规划“支持下载暂停恢复”。重点关注引擎回退是否保留同一下载ID、是否错误显示已续传、取消后是否还会被迟到回调重新激活。

### B-F3 隐私控件要表达执行范围和生效时机

Cookie公共API只有allow/disallow，WebKit自身控制第三方行为；WebRTC现为JS限制。后续应将站点/全局/当前页/新页面的作用范围写进设置说明，并在后台/扩展WebView创建路径复用同一配置入口。不能通过更强的文案宣称引擎未提供的保证。

先列WebView类别：普通、无痕、WebApp、离屏、扩展宿主；逐一核查策略应用、cookie容器和数据清理范围。本次只确认普通注册逻辑，未声称其他路径有漏洞。

### B-F4 配置迁移应有需求排序

URL订阅清单迁移能降低换机成本，但本地规则、开关、元数据和缓存不应混成一个导出物。现有同步/备份是否已覆盖相同需求需要先查证；若已有恢复路径，优先补解释和可见性而非再建一个平行入口。

## 4. 改进候选卡

| ID | 场景与改进 | 第一份可评审交付 | 依赖/完成证据 | 优先级与量级 |
|---|---|---|---|---|
| B-01 | 用户恢复会话后知道哪些页尚未激活 | Tab生命周期表+仅补实际缺口的状态摘要 | tabID追踪；懒建、强退边界、无痕不持久化 | 近期核查，M |
| B-02 | 下载重连/从头重试可分辨 | 引擎状态映射与单条详情 | checkpoint迟到/取消/回退定向；偏好不污染 | 近期，S–M |
| B-03 | 隐私设置作用域可理解 | 五类WebView策略矩阵和说明修订 | 当前/新页、无痕、后台对应断言 | 近期核查，S |
| B-04 | 订阅配置换机迁移 | URL清单预览、默认禁用、按ID应用 | 依赖既有校验；无网络预览、重复幂等 | v0.9.30候选，M |
| B-05 | 同步失败知道可做什么 | 单域错误分类与安全重试说明 | 先复用DomainStatus；不重做同步协议 | 后续，M |
| B-06 | 安装扩展前知道能力范围 | 基于现有能力声明的兼容提示 | 复核已支持API；不承诺完整Chrome生态 | 后续核查，M |

量级是设计估算，不是工期；进入版本前重新核类型/API/字符串，避免重复现有诊断入口。

## 5. 迭代顺序与边界

第一轮选B-02/B-03中有证据的一个小改进，保障基础体验；与v0.9.30订阅迁移不混成一次大改。第二轮再按用户反馈取B-01或B-05。WebView容器、启动、退出和会话恢复的改动影响广，触及时按唯一规范决定190/性能检查一次，不能因UI看起来小而免除生命周期验证。

暂缓：完整扩展商店、跨平台浏览器、指纹随机化、网络层WebRTC隔绝。每项均需重新核实现和平台能力；本报告不是MISSING清单。明确不重开App Sandbox、不触碰安装版。

## 6. 验收与指标

主旅程：新开/挂起/恢复→站点设置→下载暂停/恢复→正常退出重开。只选择对应改动段测试，不每版整条重跑。证据包括tab实体生命周期、后台不占前台、下载真实字节/校验和、隔离存储、按域同步状态。

建议本机观测：恢复后意外WebView创建数、下载重试的状态解释一致性、失败是否有具体下一步、定向跳过原因。没有当前数据，不设虚构成功率；网站兼容率需定义站点样本和网络重试规则。

## 7. 与其他主题的接口

向②提供稳定档案/站点/标签身份；向③提供页面上下文与导航生命周期；向④提供租用后台页和下载；向⑤⑥⑦提供文件打开/保存/下载边界。跨主题问题优先在实体所有者处修复，不在每个调用方补“延迟一秒”。

## 8. 后续调查

优先问清用户最频繁的失败旅程：会话恢复、站点兼容还是下载。补2–3个匿名化复现夹具比扩一个笼统浏览器总分更有效。平台能力与签名分发需独立报告，不能从源码静态判断真实安装体验。

## 9. 优先候选展开：B-02下载状态与恢复说明

**用户旅程**：用户暂停正在下载的大文件，立刻点击恢复；重开应用后再次恢复。用户希望知道是否继续已有字节，不能把所有中间态都显示“正在下载”。

**设计前先核实**：枚举当前DownloadItem/UI/桥已有状态；只有状态不能准确表示的地方才改模型。建议领域层内部区分transfer-active、pause-requested、checkpoint-pending、paused、resume-requested、reconnecting、completed、failed、cancelled；这些是候选语义，不要求原样新增九个持久枚举值。

**操作规则**：checkpoint未到位的恢复意图只登记一次；暂停/恢复来回切换以最后有效意图为准；cancel清等待意图并拒绝迟到checkpoint重新启动；引擎回退继续使用同一下载ID，在详情说明是否保留已下载数据。重开只有元数据没有活动传输时不冒充running。

**可评审交付**：一张现有→候选状态映射、一条具体丢解释场景的修复、下载详情文案与桥state对应表。业务状态放Store/Core，View只按状态显示。

**自动验收**：本机假Range服务器按脚本可控时序延迟checkpoint/断连接；检查同ID、无重复传输、最终SHA一致、取消后不复活。跳过网络外站验证，用自身端口且释放。

**回退**：若只缺文案先不扩模型；若需新持久字段则Optional旧数据安全。回退保留既有下载与resume数据，不删除用户下载文件。

## 10. 报告用于取项的检查点

进入版本前：确认当前用户问题和具体引擎；实施后：记录B-02实际定向数字与状态证据；观察后：若问题集中在服务器不支持Range，补解释而非继续优化同一状态机。对B-01/B-05也沿用“现有实现核对→最小缺口→定向证据”的方法。

## 11. 后续结论（2026-12-16 v0.9.30 实施后）

- B-04 已按 [v0.9.30 规划稿](ROADMAP-0.9.30-PLAN.md) 实施并提交 `6e167da2`（过滤订阅清单迁移，`filter-list-manifest` 24/24；实现记录见 §10「实际记录」）；原始分析结论不改写。


## 12. 后续结论（2026-12-16 v0.9.31 实施后）

- B-02 已按 [v0.9.31 规划稿](ROADMAP-0.9.31-PLAN.md) 实施并提交 `e5c842e3`（下载恢复状态说明，`download-recovery` 14/14；下载回归通过，实际数字与五维证据见 [规划稿 §10.1](ROADMAP-0.9.31-PLAN.md#101-实施记录2026-12-16)）；原始分析结论不改写。


## 13. 后续结论（2026-12-17 v0.9.32 实施后）

- B-03 已按 [v0.9.32 规划稿](ROADMAP-0.9.32-PLAN.md) 实施并提交 `9b5e6fee`（隐私控件作用域矩阵 + WebApp 策略接线，`privacy-scope` 18/18；实际数字与边界见 [规划稿 §16.1](ROADMAP-0.9.32-PLAN.md#161-实施记录2026-12-17)）；原始分析结论不改写。
