# 运营账号管理系统设计（2026-12-16）

> 目标：让AI在正确身份、正确站点、正确权限和正确内容版本上操作；不是另建一个密码管理器或Cookie导出工具。
> 复用：PromotionAccount、Profile/Container、AppSecretsVault、DPP ops、Jobs/ledger、审批与站点策略。首批平台：掘金、知乎、V2EX、Discourse。
> 本稿区分本次实现的V1和后续设计。未完成项不因写入本稿被视为已支持。

## 1. 概念边界

| 实体 | 表示什么 | 不等同于 |
|---|---|---|
| Workspace/品牌项目 | 产品/品牌事实、目标、人设、素材和审批要求 | 浏览器Profile或服务端租户 |
| PromotionAccount | 一个站点上的业务身份与指标历史，沿用现有UUID | 当前登录身份或模型档案 |
| AccountSessionBinding | 本设备将账号绑定到隔离WebKit数据存储 | 可跨设备同步的Cookie包 |
| PlatformIdentityEvidence | me接口或DPP观测到的stableID/handle、来源、时间 | 用户手工填写的期望值 |
| ConnectorGrant | 可选官方API的授权范围与秘密引用 | 网站Cookie和浏览器全权限 |
| ExecutionContext | 某次运行捕获的账号、origin、tab、绑定revision、内容revision | 当前活动窗口 |
| ActionApproval | 对具体版本/账号/目的地的明确动作授权 | 一次登录或泛化“允许运营” |

V1只新增device-local AccountSessionBinding并接入准备路径；workspace角色、ConnectorGrant、独立Evidence/Approval模型后续分项落地，避免新同步域或不完整团队权限。

## 2. 账号记录与本地绑定

保留PromotionAccount现有domain/platform/handle/url/isActive/snapshots，后续稳定platformID/siteOrigin/brandID等字段必须Optional+手写decodeIfPresent。不要用handle当永久主键，改名不该另建账号。多Discourse实例必须按origin区分，同handle不是同账号。

V1 `PromotionAccountSession`：accountID、containerID、composerURL、identitySelector、identityAttribute?、expectedIdentity、updatedAt。配置存`promotion.accountSessions.local`，不参加promotion同步；不含密码、Cookie、令牌。容器由系统为账号单独生成，不能通过桥注入另一个账号的containerID。

规则：同账号同origin重新配置保留已有专用容器；更换origin新建容器，不把原站存储携入；绑定指向已删容器时拒绝open/prepare；解绑只解除关联，不清仍在使用的Cookie；删除账号解除本机绑定。旧容器的数据清理使用既有容器管理显式操作，不按名字批量删。

## 3. 浏览器会话优先级

当前通用浏览器有窗口Profile、标签Container、Default，Profile可能优先于Container。仅传containerID不足以约束运营身份。V1同时把专用WKWebsiteDataStore显式传入新标签，避免当前窗口档案覆盖；无有效绑定不回落Default，访客窗口拒绝。

每次准备打开独立后台标签，以稳定tabID寻址，不依赖selectedTab；页面加载等待后重新核对绑定、账号active和origin。删除/重绑或跳出origin后拒绝填充。

后续后台采集/提及/Workflow需扩展AccountExecutionContext，直接解析账号会话；不能把OffscreenProfileContext当前“缺失回落Default”的普通浏览语义拿来处理运营账号。现有页面健康/后台采集尚未全部迁移，本次不宣称全系统账号一致性已完成。

## 4. 账号状态与身份核对

配置状态、登录状态、身份状态和平台动作能力分开，禁止一个ready承载全部。

| 状态 | 解释 | 允许动作 |
|---|---|---|
| unbound | 本机未配置会话 | 配置/查看台账 |
| configured-not-verified | 有容器与期望规则，未核身份 | 打开登录页、只读预演 |
| login-required | 明确登录信号 | 用户在本站登录 |
| identity-mismatch | 当前页面身份与期望不符 | 停止填充/提交，提示切号 |
| identity-observed | 本次同源可见身份信号匹配 | 在该次上下文准备草稿；不自动授权发布 |
| session-unavailable | 容器/账号删除或配置变化 | 修复绑定；不回落其它账号 |
| challenge/limited | 验证码、2FA、限制、冷却 | 暂停并交人工；不绕过 |

V1身份围栏读取恰好一个可见DOM节点的文本或指定属性，与期望值精确比较，并在同一次脚本填充前/中/后重核origin和身份。规则由用户配置；Agent工具不能修改规则把错号“认证”成对号。

局限：DOM信号不是抗恶意网站的身份认证，必须选择登录用户节点，不可选帖子作者；SPA异步autosave/后续页面变化不能靠一次回读永久证明。后续优先官方me接口的stableID或经过平台验证的DPP opsAccount.accountID，统一保存证据来源、有效期、绑定revision。

## 5. UI设计

### 5.1 当前V1

运营页账号行新增“账号浏览器会话”入口。Sheet显示平台/handle、说明、编辑器URL、登录身份selector、可选attribute、预期身份、专用容器摘要、保存与打开会话。明确高级配置，不预填未经真实验证的平台selector。

发布准备改为选择运营账号→检查绑定→打开该容器编辑器→核身份→按DPP优先填充→读取核对→保留needsReview。未选择账号、平台不匹配、找不到/出现多个字段或回读不符均拒绝成功。仍不点击Publish，界面显示“已核身份并准备，尚未公开发布”。

### 5.2 后续账号中心

列表：项目/平台/站点/账号/本机绑定/身份核对时间/可用动作/冷却状态；详情：身份、授权、会话、内容、互动、指标、审计。多设备同一个业务账号分别显示本机绑定，不把另一设备登录态当本机可用。

新账号流程：选择平台与站点→新建业务身份→创建专用会话→用户在本站登录→只读识别stableID→用户确认映射→运行平台预演→展示能力等级。登录过程中不向模型展示密码/验证码，不索要Cookie粘贴。

## 6. 官方API与秘密

有官方接口且权限允许时选择最小scope token，AppSecretsVault存秘密、账号存reference。创建/轮换/撤销/失效/复制/导出均需事务补偿；后续实现前复核vault旧AI/sync数据兼容。

不把浏览器Cookie复制到Rust sidecar或模型上下文；不为了统一接口抓取私有API秘密。只有明确配置的ConnectorGrant可给desire-tools一个短期调用授权，stdout与日志均脱敏，不通过runCommand拼接明文令牌。

V1没有新增API token连接器，也没有保存密码；任何“API已接入”必须有独立实现和授权范围证据。

## 7. 动作授权与约束

公开发布/回复、删除、付费投放、私信等分别授权。审批绑定accountID/siteOrigin/destination/contentHash/assetHashes/revision/action/expiry；改正文、附件、目标节点或账号必须重新预检/审批。登录成功不是授权，排期到点不是授权。

默认自动化：采集公开数据、分析、生成草稿、构造候选回复、素材转换、只读核查。公共动作保留明确审批与终态核验；unknown不自动重试。既有Agent任意JS能力仍受原审批保护，本次不能声称系统已禁止所有绕路工具。

账号并发：相同账号写动作单飞，读动作限流；不同账号队列不共享Cookie。配额/冷却依据官方返回与用户预算，未知值不编造；挑战不自动跨账号规避。

## 8. 同步、备份和删除

业务档案沿既有promotion域；设备绑定/令牌/身份缓存不新增同步域。后续新增业务字段须核服务端白名单，不直接推出新19域之外的数据类型。

导出业务资料剥secretRef和本地containerID；导入保留台账但标unbound，不自动登录/执行。账号删除保留内容与审计的引用说明，不删用户真实帖子；本机Cookie彻底清理是显式独立操作，先检查在用标签/任务。

V1采用现有DiskStore保存惯例，尚未实现独立多资源事务日志、完整账号中心、跨设备角色/组织授权。它们在后续阶段单独验收。

## 9. 验证矩阵

- 同一origin的alpha/beta账号：独立容器Cookie值不同；准备A不能采用B的登录态。
- 错身份/未登录/多个身份节点/隐藏身份节点/selector非法：零字段写入，失败有code。
- 缺字段/多个候选：预检失败，不能写了title就报成功。
- 页面对input事件同步改值：回读失败；跨origin跳转：不填充。
- DPP特定class字段：优先声明、输出adapterMode；无声明兼容路径显式标记。
- 草稿状态保持draft、fixture POST /publish计数0，证明测试没有公共动作。
- 后续：绑定重开、profile切换、容器删除、sourceFrame、异步autosave、attachments、官方me核验和审批过期需要独立证据。

## 10. 实施边界

V1提供可使用的账号绑定、独立会话和发布准备基础；不等于四平台身份selector已认证，不等于官方连接器/公开发布/回执系统已完成。未验证的能力留在规划，不以示意UI代替实现。


## OPS-4身份观测增补（2026-12-17）

账号面板/桥/Agent增加只读verify；专用容器、唯一可见DOM规则、Discourse会话用户名和ID交叉核验。观测含来源、时间与绑定摘要，失败不复用旧成功；不持久化、不自动绑定stableID、不授权发布。详见[实施与改进报告](OPERATIONS-IDENTITY-VALIDATION.md)。真实四平台与可信ID映射仍待分项验证。


## 账号管理入口落地（2026-12-17）

运营页可进入统一管理面板，支持搜索/平台筛选、资料新建编辑、启停、会话配置与身份观测、解绑和删除。编辑保留ID与指标历史，revision防止过期覆盖；停用轮换本地绑定证据，恢复不会复活旧审批。详见[账号管理实施](OPERATIONS-ACCOUNT-MANAGEMENT.md)。可信stableID确认映射、官方授权连接器与团队权限仍未实现。


## 接入引导增补（2026-12-17）

配置、登录、核验按三步展示；未保存表单和过期编辑器不能打开/核验旧绑定。保存使用账号revision＋绑定摘要围栏，等价保存不使审阅失效，显式停用仍轮换证据。详见[账号接入](OPERATIONS-ACCOUNT-SETUP.md)。
