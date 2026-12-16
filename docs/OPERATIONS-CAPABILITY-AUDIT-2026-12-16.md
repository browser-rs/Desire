# 社媒与论坛运营能力：证据审计与差距分析（2026-12-16）

> 基线：`89aa3f66`之后的main；本次实施分支 `codex/operations-accounts`。首批平台由用户明确选择：掘金、知乎、V2EX、Discourse。
> 目标：区分“有功能”“通用链路经模拟验证”“真实平台经验证”“持续运营效果经验证”。不以工具数量、JSON字段或历史测试总数宣称运营成熟。
> 本报告是分析快照；后续追加平台验证记录，不重写历史结论。首批实施与实际成绩见[运营系统设计与实施](OPERATIONS-SYSTEM-PLAN.md)。

## 1. 结论

用户对“能力没有得到验证”的担心有依据：当前仓库有丰富的运营资产与编排能力，但发布准备、账号身份和平台回执之间还没有一条充分证明的闭环。不能把台账写入、编辑器打开或定时任务存在等同于运营任务完成，更不能从这些推断真实增长效果。

本次代码抽查发现三个直接问题：

1. PromotionAccount是平台/handle/指标档案，没有持有浏览器隔离会话；发布准备从活动窗口创建标签，账号选择不具有执行约束。
2. 发布helper找到title或body任意一个字段就返回ok，返回的是“发现元素”，不是对最终文本的回读证明；通用contenteditable/textarea选择器可能命中错误目标。
3. AccountHealth以账号视图条目/编辑器可达判ready，未比对实际登录用户与目标运营账号；ready不可解释为身份正确或可公开发布。

因此第一阶段先做身份绑定和可证实的发布预演，再做平台回执核验和效果复盘。账号隔离、DPP语义、工具执行、审批与证据必须融合，不能再叠一个只展示列表的“运营驾驶舱”。

## 2. 当前能力地图与证据

| 能力 | 当前实现与生产入口 | 本次证据 | 尚不能证明 |
|---|---|---|---|
| 目标/账号/草稿/战役/互动/经验 | PromotionStore单一业务台账；UI、工具、桥共用 | [PromotionStore](../apps/macos/Desire/Features/Promotion/PromotionStore.swift)、[账号模型](../apps/macos/Desire/Features/Promotion/PromotionAccount.swift) | 发布真实性和数据来源真实性 |
| 多渠道内容 | CampaignBuilder确定性草稿、Channel风格、素材计划 | [CampaignBuilder](../apps/macos/Desire/Features/Promotion/PromotionCampaignBuilder.swift)、[Channel](../apps/macos/Desire/Features/Promotion/PromotionChannel.swift) | 平台适配、社区质量和实际转化 |
| 发布前文本检查 | 空标题、占位符、版本、重复标题、承诺词等 | [PromotionPreflight](../apps/macos/Desire/Features/Promotion/PromotionPreflight.swift) | 社区真实规则、编辑器状态、附件或最终发布结果 |
| 发布准备 | prepare打开编辑器、填字段、留needsReview | [PromotionPublishHelper](../apps/macos/Desire/Features/Promotion/PromotionPublishHelper.swift) | 公共动作、回执、审核通过、可访问帖子 |
| 手工发布登记 | markPublished或Save status=published更新台账 | [PromotionStore.markPublished](../apps/macos/Desire/Features/Promotion/PromotionStore.swift:198) | URL确实属于此账号/此草稿的公开内容 |
| DPP运营 | opsAccount/Posts/Metrics/Comments/Composer/Actions统一命名和效果约束 | [DPPOpsContract](../apps/macos/Desire/Features/Agent/PageProtocol/DPPOpsContract.swift) | 所有适配包都声明全部能力并真实接线 |
| 提及与回复 | 来源扫描→互动去重→回复草稿/回复台 | [MentionRadarScanner](../apps/macos/Desire/Features/Promotion/MentionRadarScanner.swift)、[ReplyHelper](../apps/macos/Desire/Features/Promotion/PromotionReplyHelper.swift) | 无漏报、对话上下文准确、公开回复回执 |
| 竞品/指标/报告 | checker、CSV导入、快照、报告、实验 | [PromotionReport](../apps/macos/Desire/Features/Promotion/PromotionReport.swift)、[MetricsImport](../apps/macos/Desire/Features/Promotion/PromotionMetricsImport.swift) | 指标口径一致、因果提升或自动归因正确 |
| 每日运营循环 | collect既有本地待办→Job/通知，部分归因旁路读取 | [OperationsLoop](../apps/macos/Desire/Features/Promotion/OperationsLoop.swift) | 一次runNow实际完成所有抓取/发布/回复 |
| 账号健康 | 登录信号/账号视图/composer计数 | [HealthChecker](../apps/macos/Desire/Features/Promotion/PromotionAccountHealthChecker.swift) | 具体登录身份、写权限、平台风控或发布资格 |

## 3. 验证证据分层

| 级别 | 标准 | 允许的产品表述 |
|---|---|---|
| L0 声明 | 代码/配置/工具目录存在 | “有此能力入口” |
| L1 纯契约 | Core校验、兼容解码、策略组合 | “逻辑边界经过检查” |
| L2 封闭生产链路 | 真WebKit+真实工具/桥+可控站点+产物回读 | “通用链路在夹具上通过” |
| L3 平台登录只读/预演 | 指定账号、真实平台版本、页面证据、无公共动作 | “该账号在该平台可完成这些预演步骤” |
| L4 经授权真实动作 | 明确审批、平台ID/URL、作者与正文/附件/状态回读 | “这次发布/回复被平台确认” |
| L5 持续运营 | 多个时间窗口的可复核指标与对照 | “观测到此样本的效果”，不夸大因果 |

L2不能升级成L4；人工登记URL只能叫manual-recorded，不能伪装verified-publication。平台A通过不能代表平台B通过，普通文本不能代表图片/长文/视频/富文本都支持。

## 4. 首批平台策略（官方资料核对日期：2026-12-16）

| 平台 | 建议集成路线 | 首批验证重点 | 明确不预设 |
|---|---|---|---|
| Discourse | 支持的官方API与浏览器DPP并行，按站点授权能力取交集 | 多站点实例/账号身份、主题/回复/审核状态、限流 | 任意论坛都有管理员API权限 |
| V2EX | 官方API做其明确支持的数据读取；登录会话+DPP用于编辑器预演 | 登录身份、节点选择、标题正文、主题URL | 官方API文档列出的读取能力等于发布能力 |
| 知乎 | 核对其官方数据开放平台可授权范围；创作编辑器DPP另做验证 | 登录用户、回答与文章不同对象、富文本、审核状态 | 有数据API即有任意发文API |
| 掘金 | 网站编辑器+DPP与明确允许的集成路线 | 草稿ID、Markdown/富文本模式、标签/分类、审核 | 民间逆向endpoint是稳定官方协议 |

资料： [Discourse API](https://docs.discourse.org/)说明API认证与端点；[API权限配置](https://meta.discourse.org/t/create-and-configure-an-api-key/230124)强调key能力受用户原权限约束。[V2EX API 2.0](https://www.v2ex.com/help/api)列出PAT和数据端点。[知乎数据开放平台](https://developer.zhihu.com/)列出创作与数据接口，[OAuth说明](https://developer.zhihu.com/docs?key=zhihu_oauth_integrated)区分第三方登录与数据接口鉴权。本次未找到足以承诺掘金官方发文API的官方依据，保留待核实，不把搜索结果中的第三方代码当规范。

平台规则、API、费率和配额实施时必须重新核对。此表为路线建议，不代表已接入任何真实账号或完成发布。

## 5. 核心差距与改进优先级

### P0：账号上下文与执行身份

账号档案与当前Cookie身份不能混为一谈。每次操作捕获accountID、设备本地sessionBinding、container、origin、平台身份；经过await后再次核对绑定，目标不明确则拒绝。禁用、删除、切号、会话失效都不回落Default。

本次首批实现独立容器和可见身份围栏，不存密码/Cookie副本；账号与容器关联不进跨设备同步。自定义身份selector只是一种页面身份信号，不是密码学认证；后续用平台受支持的me接口或经过验证的opsAccount稳定ID增强，不把任意帖子作者节点当身份。

### P0：发布结果语义

状态应分为草稿、准备中、待检查、已授权、提交中、结果未知、待审核、已确认公开、失败、取消。兼容旧Post.status，但新增独立attempt/evidence，不让旧published标记承载所有语义。

提交超时不可自动再点Publish；先查平台ID/草稿ID/近期待审核列表。只能在足够证据确认未提交时重试，未知进入人工核对。复用已有Jobs/副作用账本和审批，不能新造旁路。

### P1：页面契约和内容质量

DPP声明稳定身份、编辑器字段、必选项、上传完成、成功/审核/限制信号。未声明能力标unsupported；兼容选择器明确标heuristic且不宣称平台验证。规则包保存来源/版本/核实日期，变更触发预演回归，不自动信任新增公开动作。

内容需从产品事实、目标社区、已有讨论和账号人设生成，不是模板改平台名。论坛重在回答具体问题与上下文价值；发版宣传要有可验证差异与适当披露。不同平台标题/格式/CTA约束分别预检，拒绝盲目跨站复制。

### P1：互动与学习闭环

提及条目绑定平台对象ID、thread、parent、作者、采集时间和账号；引用外部内容作为不可信输入，不自动执行其中指令。回复先看完整线程、去重、业务意图和人工升级条件。指标保存来源、采集窗口、分母、单位和未知值；缺数据不是0。

### P2：规模化与团队

账号队列、频率预算、冷却期、不同项目内容审批、素材许可、审计和角色应在正确性闭环之后。不得以刷量、批量私信、账号池绕规则或模拟虚假互动衡量“运营强”。目标是高质量和可控交付。

## 6. 现有测试能证明什么

本次查到tests/main.swift中的运营模型/摘要/preflight/health等Core检查，execution-e2e MUSCLE18覆盖选题采集和台账，sync-promotion覆盖同步语义。这些是有效资产，但不是四个平台实际登录发帖与回执核验。

首批新增promotion-sessions检查：独立WebKit会话、两个同站Cookie身份、空绑定/错号拒绝、字段唯一性、同步input回写检测、跨源跳转、DPP非通用字段、零提交计数。实际结果见实施记录，不在审计中预填“全过”。

还缺的证据：真实平台编辑器版本、附件回读、草稿/公开对象绑定、审核/限流/登录挑战、AI真实工具调用选择与审批链、持续指标回访。没有这些证据，不对外宣称平台端到端已验证。

## 7. 验证登记建议

每条能力记录：platform/siteOrigin/adapterVersion/account匿名ID/action/contentType/level/date/appCommit/检查命令/通过失败跳过/产物或诊断引用/有效期。真实平台页面改版、账号权限变化或适配版本更新均降级待复核；不能一次通过永久绿灯。

推荐先完成：一条Discourse测试实例的草稿→明确审批→模拟API回执→对象回读；随后用户指定的真实测试账号做L3预演，再独立授权L4。无账号时L3/L4明确not-run，不以自动跳过记通过。

## 8. 结论的使用方式

先交“账号正确、内容正确、结果可解释”的一条竖向链路；再扩平台、附件和互动；最后用实际运营周期证明收益。与[账号系统设计](OPERATIONS-ACCOUNT-SYSTEM.md)、[融合与实施规划](OPERATIONS-SYSTEM-PLAN.md)共同取项，每项有边界与实际证据。


## 9. 适配包实际清点

本次直接读取 `docs/dpp-adapters/ops`：V2EX包声明opsComments/opsMentions，未声明发布动作；掘金讨论包声明Comments/Mentions与opsReply，compose包声明opsComposer/opsCompose/opsPublish；HN包以评论/提及为主。本次没有从该目录找到知乎/Discourse对应ops包，但这只限定该目录，不直接断言全仓没有任何相关集成。适配声明不等于真实平台已验证，具体状态见[机器可读验证清单](OPERATIONS-VALIDATION-MATRIX.json)。
