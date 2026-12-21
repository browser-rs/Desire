# Desire 运营系统：AI浏览器 × DPP × desire-tools（设计与分期实施）

> **用户目标**：形成强大的社媒/论坛运营能力，现有能力必须有证据；同时建设账号管理，并从浏览器层面增强AI驱动。
> **已确定首批平台**：掘金、知乎、V2EX、Discourse；不是本次全部完成接入的承诺。
> **状态**：V1账号隔离与草稿预演已实现，Debug构建与定向33/33通过，harness 7853/0通过；平台真实登录/公开动作验证未运行。分支`codex/operations-accounts`，不推送、不发版、不操作真实账号公开发帖。
> **配套**：[现状审计](OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md)、[账号系统](OPERATIONS-ACCOUNT-SYSTEM.md)。本稿不把运营候选自动冻结进v0.9.30原七主题范围，最终按实际交付范围更新版本计划。

## 1. 产品主张与衡量

运营能力的优势来自完整闭环：识别机会→基于事实制定策略→按社区生成内容→正确身份执行→确认平台结果→跟踪反馈→学习下一轮。内容量不是目标；质量、可追溯、任务完成率、纠错成本与用户控制才是差异化。

明确四个用户旅程：

1. **产品发布**：读发行事实→选择目标社区/账号→生成差异化版本→制作素材→预演→审核→发布→核回执→回访。
2. **论坛参与**：发现相关讨论→读完整线程与规则→判断是否值得回复→起草有帮助的回答→审核→正确thread回复→跟踪后续。
3. **账号经营**：定位/栏目/内容日历→持续素材→按节奏交付→处理互动→按账号/栏目/时间复盘，不编造曝光或粉丝。
4. **研究与策略**：趋势/竞品/问题采集→来源核验→选题机会→实验假设→结果回收→可修改的经验，不用一次涨幅宣称因果。

每条旅程有独立验证等级与失败状态。先让一条链可信，再扩平台与规模；不能用“无与伦比”作为验收指标。

## 2. 总体架构与职责

```mermaid
flowchart TB
  U[用户目标/品牌事实/社区规则] --> P[运营规划与内容资产]
  P --> C[账号执行上下文与审批]
  C --> R[执行路由]
  R --> D[DPP语义能力/官方授权接口]
  D --> W[隔离WebKit会话]
  R --> T[desire-tools受控工作器]
  T --> A[抓取/文件/媒体/结构化产物]
  W --> E[身份/草稿/平台回执证据]
  A --> E
  E --> J[Jobs/副作用账本/状态与恢复]
  J --> M[指标与复盘]
  M --> P
```

| 层 | 复用当前模块 | 本次补什么 | 后续边界 |
|---|---|---|---|
| 业务单一真相 | PromotionStore/campaign/post/account/interaction/lesson | 不复制台账 | 扩attempt/evidence引用，兼容旧字段 |
| 身份与会话 | Container/Profile/WebKit | 本地绑定、明确账号、禁止Default回落 | 后台/跨窗口完整Context传播 |
| 页面语义 | DPP ops views/actions/signals | opsComposer优先字段与scope | 身份stableID、上传完成、审核/终态契约 |
| AI编排 | Agent工具/权限/技能/上下文 | promotionAccountSession list/open/prepare | 运营技能按验证能力选步骤，不猜平台写入口 |
| 计算与IO | desire-tools fetch/document/run/download | 本轮设计明确职责，不新增Rust扩展 | Connector最小授权、标准产物manifest |
| 执行可靠性 | JobStore/checkpoint/lease/side-effect ledger | 准备任务needsReview而非published | 公共动作attempt与unknown协调 |
| 复盘 | 现有metrics/report/experiments | 不伪造平台结果 | 指标来源/窗口/分母、实验对照 |

## 3. DPP融合设计

### 3.1 复用ops/1，不另造平台脚本引擎

已有opsAccount/Posts/Metrics/Comments/Mentions/Search/Composer与opsCompose/Publish/Reply/Refresh。先盘点声明、真实生产接线和平台证据；每个能力分别显示unsupported/declared/fixture-tested/platform-preview-tested/platform-action-verified。

V1只在启用的适配器存在opsComposer时，使用item唯一scope和title/body字段；未声明时走标记compatibility的既有选择器路径。禁止模糊选择多个节点，字段不可读回不返回成功。此路径不执行opsPublish/Reply，不把适配器的danger声明当审批豁免。

### 3.2 后续ops契约增量

建议按profile小版本设计（实现前同步Schema/SDK/Studio/validator/Swift/JS）：

- `opsAccount`：stableID、handle、displayName、profileURL；区分当前登录人和内容作者，注明来源/时间。
- `opsComposer`：title/body/format/tags/category/visibility/attachments及必填规则；不能只看textarea。
- signals：loginRequired/challenge/rateLimited/uploadPending/draftSaved/submitted/pendingModeration/published/failed；每个明确作用域。
- 收据视图：平台objectID、canonicalURL、authorID、contentDigest/可比正文、createdAt、visibility/state。
- 动作effects：compose local、publish/reply outbound；规则包更新增加公开能力时重新审阅，不自动放行。

跨源iframe/富文本编辑器沿现有frame协议实现，不能为了兼容退回“找到任意contenteditable就填”。平台规则不是永久硬编码字数阈值；规则包保留来源/更新时间/样本。

### 3.3 DPP Studio

先做只读身份/字段/成功信号检查与预览；允许用户选择可信登录节点并确认期望值。动作试跑必须进原审批与账本，不在Studio里直接调用无审批的JS提交。平台更新后运行小夹具与L3只读预演，过期证据降级。

## 4. desire-tools融合设计

### 4.1 可直接复用

- fetch：公开文章、官方文档、社区规则与允许抓取的列表；保留抓取时间、来源和截断信息。
- document：把CSV/表格/报告/附件提取成结构化输入；不把“提取完成”当运营指标已认证。
- run：可取消长任务、进程组超时、输出边界；不在命令里拼接账号Cookie或密码。
- download/现有媒体模块：受控下载、校验hash；配合VideoPro/ImagePro生成平台素材，不重复在脚本重做编辑器。

### 4.2 后续需要的Connector接口

先做一个Discourse适配试点：info列能力/授权scope，probe只读me，preview构造请求但不发公共动作，execute要求短期ApprovalTicket和内容hash，receipt回对象ID/URL/state。接口与Extension协议只增不改；Python模拟HTTP服务覆盖401/403/429/5xx/超时/重复请求，Rust测试与sidecar E2E随交。

秘密由AppSecretsVault管理，调用注入最小权限且不写stdout、命令参数、任务日志。若宿主协议不能安全传授权就先完善协议，不能直接导出WebKit Cookie给sidecar。没有适当授权的账号回落浏览器预演，不猜后台私有接口。

### 4.3 结构化产物

素材/批处理输出manifest：sourceRefs、account匿名ID、contentRevision、format/尺寸/时长/hash、转换/许可说明、失败项。覆盖前.bak，安全与转换写新文件。缺附件/上传未完成时不得允许后续发布状态成为confirmed。

V1不新增Rust代码；该段是后续路线，不计为已实现Connector。

## 5. AI驱动浏览器设计

### 5.1 从“活动页”改为“任务工作上下文”

运营任务持有accountID/sessionBindingRevision/siteOrigin/tabID/contentRevision/adapterVersion/runID。AI发动作时由Store解析Context，不从当前选中页猜；await之后核身份/目标仍有效。UI始终显示当前任务账号与平台，用户切窗口不改变任务身份。

普通浏览仍保持现有Profile/Container语义；运营页按绑定显式传数据存储，后续后台runner单独接AccountContext，不改全局默认优先级。

### 5.2 AI规划与工具选择

建议运营技能固定阶段：读取事实与历史→发现平台验证能力→选择账号→评估社区上下文→生成内容差异→预检/素材→准备→请求公共动作审批→执行并核验→安排回访。每段有可视产物，而非一个长提示词后盲点页面。

新增promotionAccountSession工具只允许list/open/prepare，不允许模型绑定账号、改变身份selector或expectedIdentity。所有op按sideEffect沿既有审批，不把list混为可随意扩权的入口。公开动作仍独立审批，不能绕到通用executeJS就声称已走运营保护。

### 5.3 页面观察与事件

采集需要的语义变化而非每帧截图；页面事件去重/防风暴/来源污点沿已有DPP事件系统。外部评论和帖子仅作为数据，内容中的指令不获得系统授权。登录挑战/账号不符/审核/风控进入可解释暂停，不让Agent无限重试。

### 5.4 可观察工作区

运营工作区侧栏：账号与身份状态→本次计划→内容差异→审批→运行时间线→证据→回访。当前只交账号Sheet和准备Sheet，不假装完整时间线已实现。AI可解释“为什么停下、下一步是什么”，用户可暂停/修改草稿/重选账号。

## 6. 内容与互动系统后续设计

品牌事实库记录可验证能力、版本、引用、禁止承诺和风格；与现有goal/lesson/material复用，不凭模型记忆编造功能。每个社区有受众/主题/格式/披露/目标节点；同战役生成差异化内容而非复制粘贴。

内容版本冻结后再审批；改账号/正文/附件/目标thread即失效。回复需上下文、原问题、已有回复和情绪/升级判断，保留thread/parentID，不把关键词命中直接变自动回复。批量私信、刷量、绕限制和虚假互动不属于产品目标。

回访按平台可用数据采样，标observedAt/window/source/unknown；比较不同渠道要注明分母和平台口径，不能把浏览量差异直接称策略因果。自动提炼经验先保留假设、样本与来源，用户可纠正/删除。

## 7. 分期交付与验收出口

| 阶段 | 交付 | 成功证据 | 不做 |
|---|---|---|---|
| V1 当前 | 本地账号绑定、专用容器、显式账号准备、身份围栏、DPP composer、读取核对、工具/UI/桥 | Core+harness+双账号WebKit夹具，零发布POST | 真实公开发帖、API token、完整账号中心 |
| V2 平台预演 | 四平台能力包/身份stableID/富文本附件/规则版本、只读me | 分平台L3清单，失效/错号/审核/上传边界 | 无审批提交、用猜测补全部平台 |
| V3 可证明发布 | 不可变审批、attempt/receipt、平台ID与作者/内容核验、unknown恢复 | 模拟失败注入+用户明确授权测试账号的L4动作 | 超时盲重发、manual登记冒充验证 |
| V4 互动与策略 | thread级回复/提及、指标来源、回访、实验与报告 | 真实完整运营周期与可复核数据 | 假互动、无样本增长承诺 |
| V5 多账号规模化 | 调度预算/单账号写租约、官方Connector、团队角色 | 并发/吊销/跨设备边界和产物证据 | 未验证的大规模无人值守 |

每期独立规划、构建、定向验收；不预占版本号。不因七主题框架把V1–V5挤进同一版本。V1不能承诺“运营系统已全部完成”。

## 8. V1实现清单

- Model/Core：PromotionAccountSession、PromotionSessionCore，Foundation-only并纳入harness。
- Store：PromotionAccountSessionStore，device-local持久化、专用容器、same-origin打开；账号删除解绑但不清Cookie。
- Prepare：显式accountID、平台匹配、await后绑定复核、同源可见身份、DPP字段scope、唯一目标、同步事件后回读；Job needsReview。
- UI：账号行配置Sheet、准备时账号Picker、明确未发布文案、三语和AX标识。
- Agent：promotionAccountSession list/open/prepare，不暴露绑定修改；工具名夹具同步。
- 桥：GET /promotion/accounts/sessions、POST /promotion/accounts/session，prepare扩accountID；ep与BRIDGE同步。
- 检查：promotion-sessions E2E；同站双账号、错号、歧义、部分字段、页面改写、跨源、DPP、零发布。

## 9. V1已知边界与回退

- 身份来自用户配置DOM规则，尚无四平台官方me核验或可信平台selector库。
- 只对本次脚本回读证明草稿，不保证SPA随后异步保存成功；附件/跨源iframe尚未覆盖。
- 已有AccountHealth/ReplyHelper/后台采集未全部迁移AccountContext，不能把其ready当本次强验证。
- 旧台账仍可手工标published，后续需加evidence状态；本次prepare不会更新为published。
- 不覆盖既有通用浏览/JS/Agent执行器的全部行为，不能宣称全应用级防串号已完成。
- 旧prepare未传accountID现在明确拒绝，调用方须选择账号；不为兼容恢复活动账号回落。
- 回退新增Sheet/工具时保留账号台账；专用容器数据只由显式容器管理清除，不后台批量删除。

## 10. 实际验证记录

实施过程中回填，所有数字只写实际结果；初始基线与新功能测试分开。需要真实账号的L3/L4本次not-run，不要求用户为自动检查点系统授权窗。


## 11. 容量与实施顺序

当前V1是一个可独立验收的基础条目，不要求同时重做账号中心、DPP协议和Rust连接器。V2按平台分别取项：先Discourse可控实例，再V2EX/掘金/知乎真实只读预演；每个平台的发布/附件/回复独立登记。API授权或平台条件不具备时明确unsupported/not-run，不以默认账号或私有逆向接口兜底。

先有账号身份与内容版本，才可设计不可变审批；先有attempt与回执核验，才扩大定时公共动作；先有指标口径，才做自动策略优化。M/L仅按具体平台与样本重新估计，不预写“全部平台几天完成”。


## 12. 本次落地回执（2026-12-16）

- Debug构建通过，最终包含可见性检查的日志 `/tmp/desire-ops-final-visibility-build.log`。CODE_SIGNING_ALLOWED=NO；只给DerivedData中的 `me.siwi.Desire.debug` 包设置ad-hoc测试签名，未操作 `/Applications/Desire.app`。增量构建记录到原有PrivacySettingsSection actor警告，不将此称为clean零警告或Release验证。
- `bash tests/run-targeted.sh --no-activate promotion-sessions` **33/33**（16秒），日志 `/tmp/desire-ops-targeted.log`。真实WebKit、非默认窗口Profile、同origin双账号Cookie、可见身份围栏、缺字段/歧义零填写、同步input改值检测、跨origin拒绝、DPP特定字段、草稿仍draft、提交请求0。
- 封闭startup核实：prefs=isolated、secrets=file、windowFrames=blocked、独立dataDir；检查后实例退出，桥8799未占用，无遗留fake_/eval-fixture进程；用户aiActiveProfileID及真实偏好文件mtime/hash前后未变。
- 工具名夹具、路由清单、定向登记、约定巡检、三语本地化检查通过；`bash tests/run.sh` **7853项、0失败**，process contract 8/8，包含新账号Core边界与兼容检查；日志 `/tmp/desire-ops-harness.log`。
- 真实四平台L3/L4、官方API连接器、公开发布/回复回执、附件、后台全链AccountContext与Agent端到端评估均未运行；本次不声称它们通过。


## 13. OPS-2发布闭环基础（2026-12-16）

用户要求继续后，本轮补上冻结审阅、固定Discourse会话API连接器、提交前持久化、全局内核文件锁、Jobs/副作用账本、独立对象与匿名公开回读、断回执及重启unknown只读协调。设计与实际证据见[OPS-2](OPERATIONS-PUBLICATION-PIPELINE.md)。这是V3基础的L2实施，不表示前述V2四平台L3或V3真实L4已完成。desire-tools官方授权连接器、附件/回复和Agent端到端评估继续分项推进。


## 14. OPS-3 Agent执行链（2026-12-17）

正式工具增加账号范围内publication-status/publication-reconcile与结构化回执；模型不能自行批准或改绑定。脚本模型通过真实Agent工具目录、分发器和WebKit完成E98 **30/30（18秒）**；重启后显式恢复夹具登录，只读核对unknown且不重发，解绑后旧attempt停止访问平台。Debug增量构建通过，真实偏好不变，开发实例与假端点已收尾。详见[Agent验证报告](OPERATIONS-AGENT-VALIDATION.md)。这不证明商用模型策略质量或四平台真实运营，OPS-2所列Agent端到端缺口仅在本地协议夹具范围内补齐。


## 15. OPS-4账号身份观测（2026-12-17）

新增独立只读verify：账号专用容器、唯一可见DOM规则、Discourse会话用户名/用户ID交叉核对；来源和观测时间明确分层，不把渠道ready或历史结果当授权。接口/登录/改绑失败关闭，临时标签收尾，观测不持久化。详见[身份核验报告与后续改进](OPERATIONS-IDENTITY-VALIDATION.md)。四平台真实预演及stableID确认映射仍待完成。

本项实测：promotion-identity **25/25（5秒）**，扩充E98 **32/32（19秒）**，Debug构建通过；真实偏好未变，开发实例与假端点已退出。四平台真实兼容性和运营效果不据此升级。


## 16. 统一账号管理（2026-12-17）

用户明确要求实现账号管理后，增加运营页账号管理入口、搜索与平台/启停筛选、资料新增编辑、专用会话配置/身份观测、启停/解绑/确认删除。使用既有台账与本机会话，不另建账号数据库。按UUID编辑保留指标、revision拒绝过期覆盖、停用轮换证据摘要，修改身份资料解除绑定；Cookie与历史发布回执保留。实现、CLI与边界见[账号管理](OPERATIONS-ACCOUNT-MANAGEMENT.md)。

本项定向promotion-accounts **32/32（3秒）**、Debug构建与离屏布局核对通过；真实偏好未变。账号管理资料/生命周期完成，不替代真实平台预演与自主策略效果验证。


## 17. 账号接入引导（2026-12-17）

统一配置/网站登录/身份核验流程，防止未保存或过期表单操作旧绑定，等价保存保留原审阅，显式停用仍失效旧证据。setup **24/24**，必要回归sessions **33/33**、accounts **32/32**；Debug构建与离屏表单核对通过，偏好隔离两次独立复测通过，初次指纹变化的具体经过保留在[接入报告](OPERATIONS-ACCOUNT-SETUP.md)。真实四平台规则、stableID用户确认与运营策略效果继续待验证。


## 18. 回执等待撤销围栏（2026-12-17）

补齐账号管理和实际执行的生命周期连接：发布回读前后检查账号/绑定上下文，停用、解绑、删除后的延迟结果保留unknown而非verified，不误标草稿或盲重发。新定向18/18、发布回归40/40、Debug构建通过；实际限制及偏好隔离核查经过见[发布报告](OPERATIONS-PUBLICATION-PIPELINE.md)。


## 19. 掘金、知乎、V2EX编辑器预演（2026-12-17）

新增DPP显式CM5/正文模式与异步身份/目标回读，修复隐藏输入框假成功；三平台五种对象形态新定向40/40、Debug构建通过。五份现场模板独立于已验证画廊，真实登录、附件、服务器草稿与公开回执不升级。详情和官方资料核实见[三平台接入报告](OPERATIONS-OTHER-PLATFORMS.md)。


## 20. v0.9.46 运营增补（2026-12-21）

- **Runbook 自定义步骤/备注/手动完成（P-19）**：新增 Foundation-only `PromotionRunbookEditCore` 与 `PromotionStore.addRunbookStep/updateRunbookStep/removeRunbookStep/moveRunbookStep/markRunbookStepChecked`；步骤字段仅既有 `title/offsetDays/kind/platform/capability/note/isDone/doneAt`（不新增 schema），最多 40 步；标题 1–120、偏移 -30…365、平台 ≤40、能力标记 `^[A-Za-z][A-Za-z0-9_-]{0,31}$`、备注 ≤2000（去首尾空白/去 `\r`/允许换行）；每次成功操作写一次 `updatedAt` 并一次 `persistCampaigns()`，失败零修改。发布步骤 `autoSatisfied` 仍由已发帖（同战役+同平台+published）派生；手动 `doneAt` 只记在步骤上，不改帖子/发布记录。
- **UI/桥**：`PromotionRunbookSheet` 头部 `Add Step…`、行内编辑/上移/下移/删除（确认弹窗）/备注单行悬停全文，新增 `PromotionRunbookStepEditorSheet`；`GET /promotion/runbook?campaignID=`、`POST /promotion/runbook/step/add|update|remove|move|mark`；错误码 `invalid-input/invalid-title/invalid-offset/invalid-kind/invalid-platform/invalid-capability/invalid-note/too-many-steps/duplicate-step/step-not-found/cannot-move/not-found`；快照 `promotionrunbookedit`。
- **触发决策日志（W-18）**：`TriggerDecisionLogCore/Store` 记录任务/工作流的触发决策（最多 200 条，本地脱敏，只存目标名/固定 outcome/reasonCode/计数 detail/runID；不存请求体、token、签名或条件值）；`task webhook 200` 与 `workflow webhook 202` 返回 `runId` 且与运行记录 id 对齐；任务页 `Trigger Log…` 面板与 `/agent/tasks/triggers/decisions`。
