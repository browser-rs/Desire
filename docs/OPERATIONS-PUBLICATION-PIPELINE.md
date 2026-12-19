# 运营发布闭环 OPS-2：审阅快照、Discourse会话连接器与回执（2026-12-16）

> 接续OPS-1（`9184ed9f`）的账号隔离与草稿预演。本轮交付发布闭环基础，不表示四平台真实发布已经验证。
> 范围：Discourse形态的新主题；明确本地审阅后提交，独立对象回读，结果未知时只读核对，进程重启防重发。测试只访问本机协议夹具。
> 不做：真实账号测试、自动回复/私信、附件、排期自动审批、API key连接器、跨平台通用发布引擎、desire-tools新增Rust功能。

## 1. 数据与状态

`PromotionPublicationAttempt`冻结accountID/postID/origin/username/title/body/categoryID/bindingHash/contentHash/createdAt，独立保存state、ledger、远端对象ID、核验URL与Job引用。正文快照保存在本机发布账本，是审阅内容，不保存Cookie/CSRF/API token。

| 状态 | 含义 | 可做动作 |
|---|---|---|
| needsApproval | 本机用户尚未批准这一份内容和目标 | 审阅；刷新过期计划 |
| submitting | 已将started写入磁盘；正在尝试提交 | 查看状态，不重复审批/重发 |
| outcomeUnknown | 中断、网络不确定、回执不一致或公开读取失败 | 只读核对；必要时提供候选postID |
| pendingModeration | 服务器明确返回入审核队列 | 等待/核对，不当作公开成功 |
| verified | 对象/作者/正文/标题/分类/匿名可见性都满足 | 打开核验URL；不得复用审批 |
| rejected | 明确拒绝（含CSRF/身份预检、HTTP 401/403/422/429等） | 用户重新生成计划再审阅，绝不自动重试 |
| invalidated | 草稿、绑定、账号或审阅时效已变 | 重新生成计划 |

HTTP 2xx、创建对象返回ID、桥`ok=true`均不等于verified。新桥单列publicationVerified；旧手工published记录仍只是台账，不能反向作为证据。

## 2. 审批绑定与失效

- 用长度分隔编码后SHA-256，绑定账号、帖子、站点、用户名、标题、正文、分类、本机会话绑定摘要和连接器版本。
- 审阅有效期五分钟；时钟倒退、hash不符、源草稿变化、账号停用/改名、容器缺失、重新绑定都会阻止提交。
- 相同且有效的待审计划复用同一ID；已verified/unknown/审核中计划不能以同一内容重新批准。明确拒绝或过期后，只有用户显式生成新审阅才可得到新ID；没有自动重试。
- 同账号/帖子尚有unknown或pending时，不允许改正文绕过未决记录再发。
- 审批按钮位于本地可见Sheet，显示站点、账号、分类和冻结全文，并二次确认。AI工具只可生成计划，不能批准或提交。
- 测试桥approve-fixture要求封闭数据目录且目标origin是loopback；即使封闭实例也拒绝外站目标。真实批准不开放为普通桥操作。

## 3. 执行与持久化顺序

1. 取得发布账本全局内核锁；重新读取磁盘最新状态，不按陈旧内存操作。
2. 校验审阅hash、时效与当前草稿/账号绑定。
3. 用OPS-1专用容器后台打开目标站点，读取`/session/current.json`核用户名。
4. 写入submitting和复用SideEffectLedgerCore生成的started；等待带.bak的原子写完成。
5. 写入屏障后再检查草稿/会话和批准期限。
6. 在同origin的WebKit隔离脚本世界中再次检查身份、取CSRF、再次核身份，按固定`/posts.json`提交。
7. 保存响应对象ID，再独立读取帖子与匿名主题，核验后写verified/completed；失败进入unknown或明确rejected。
8. 只有证据持久化成功，且源草稿仍是同一内容/平台时，才把原post记published并将Job完成。

账本最多100条，暂不自动淘汰或清空证据。不可读/文件消失/写失败均fail-closed，不把损坏当空历史。写后回执持久化失败时留unknown，不更新帖子为published。此处的持久化保证针对进程中断，不宣称断电存储硬件级事务。

全局文件锁保护整个操作（本轮保守地串行所有账号的发布），进程退出由内核释放，避免TTL租约刚重启不可取或过期后双写。复用既有Jobs与副作用账本状态规则，不新增后台任务队列；后续按账号并发需要重新设计账本合并，不能仅删除这把锁。

## 4. Discourse会话连接器

使用固定相对路径，不允许调用者注入发布URL：

- GET `/session/current.json`：核对登录用户名。
- GET `/session/csrf.json`：临时取得请求令牌，留在WebKit脚本中。
- POST `/posts.json`：title/raw/category，设置CSRF头；只创建新主题。
- GET `/posts/{id}.json`：在相同会话读取原始正文与作者。
- GET `/t/{topic_id}.json`：`credentials:omit`匿名读取，确认对应帖子出现在公开主题中。

依据：[Discourse API文档](https://docs.discourse.org/)的创建/读取帖子接口；[官方路由](https://github.com/discourse/discourse/blob/main/config/routes.rb)的current/csrf路由；[官方安全说明](https://github.com/discourse/discourse/security/policy)解释会话写请求的CSRF要求。本次选择浏览器已登录会话，不是API key或desire-tools连接器；不同站点配置/版本仍需真实预演，不对认证兼容性作超出夹具的保证。

所有fetch拒绝重定向，设置超时，不自动重复POST；脚本参数通过callAsyncJavaScript arguments传递，不拼接正文/账号字符串。令牌不返回Swift、模型或日志。访问前后核origin。

身份检查仍存在浏览器会话被用户在其他标签切换的竞态；两次me检查缩小窗口，回执再核作者，但不宣称与服务端原子绑定了主体。未来官方用户范围API授权可进一步固定执行主体。

## 5. 回执判定与未知态恢复

必须同时满足：正整数post/topic ID一致、首帖post_number=1、username匹配、raw正文精确匹配、topic标题匹配、category匹配、visible=true、archetype=regular、帖子未删除，并且匿名topic的post_stream确实含同ID和作者。

不使用服务端返回的任意URL，canonicalURL由已绑定origin和核实topicID构建。正文或标题被平台归一化而不再精确相等时也不会硬判成功；需后续平台适配说明，不通过放宽匹配掩盖差异。

缺回执ID时进入unknown，用户可输入候选postID做只读核对；只访问原站固定对象接口，不接受任意链接。错误候选不污染原对象引用。已知ID优先，不能换成另一个ID规避已有回执。

重启将submitting转换为outcomeUnknown，started账本转unknown，并清批准期限。不会自动恢复POST；仅GET核对已有结果。审核排队不标published。未知状态的核对成功后不再提交，直接补上证据与台账。

## 6. UI、工具和桥

- 运营页Discourse草稿的准备Sheet增加“审阅Discourse发布”；用户填写真实分类ID，创建快照后核对全文，再“批准并发布主题”。该按钮可能产生真实外部动作，本次自动测试不调用外站。
- unknown/pending显示“只核对，不重发”和候选帖子ID输入；不提供盲重试按钮。
- `promotionAccountSession op=publication-plan`仅创建计划，沿既有sideEffect审批；没有approve/submit操作。Agent实际规划能力仍需独立端到端评估，本轮不冒充已验证。
- `GET /promotion/publications`列本机尝试/状态/证据，原始正文不在列表桥回显；本地审阅UI使用冻结正文。
- `POST /promotion/publication op=plan|reconcile|approve-fixture`；最后一项仅为hermetic-loopback测试。

### 本机发布节奏护栏（v0.9.41 P-13）

`GET/POST /promotion/cadence` 与账号管理行“Publishing Cadence…”提供账号级本机策略：滚动24小时/7天上限与最小间隔（分钟）。策略只存 `storage/promotion.cadence.local.json`（accountID/整数/时间，不进同步域、不含正文或密钥），未配置时零行为变化；只限制本机创建审阅与真实审批提交，不冒充平台配额、不自动发布、不改平台请求。
- 计数状态：`submitting`、`pendingModeration`、`outcomeUnknown`、`verified`；`needsApproval/rejected/invalidated` 不计数。`approveAndSubmit` 进入 `.submitting` 同一事务写 `submittedAt`；旧 journal 无此字段回退 `updatedAt/createdAt`，未来时间归一到 `now`。
- `create` 在同内容复用/未决检查后、journal 上限前重读判定；被拦返回 `code` 与 `cadence` 预览，不 append/persist。`approveAndSubmit` 在锁内重读、`approvalError`/快照校验通过后再次判定；被拦置 `invalidated` + code、落盘、零页面打开、零POST；策略未配置时行为同旧版。
- 配置损坏 fail-closed 为 `cadence-config-unreadable`，需显式 `reset-config confirm=true`（或覆盖写入合法策略）恢复；预览/桥不返回正文。`PromotionPublicationSheet` 展示节奏摘要并在不允许时禁用创建/审批；账号管理行提供 `PromotionCadenceSheet` 配置与清除。

## 7. 测试设计

Core覆盖hash字段边界、分类/长度、审阅过期/倒退时钟、已用审批、重启协调、错误作者/正文/分类/私信/首帖、缺字段兼容和未来状态fail-closed。

本机Discourse协议夹具覆盖：

- 创建计划零POST、错误hash零POST、修改内容失效、登录账号不符零POST；
- 正常提交后独立对象回读；作者/正文/分类不符、匿名不可读不算verified；
- 入审核不算公开、429明确拒绝、断回执unknown；
- 候选对象错误不锁死恢复，正确对象只读核对且POST数不增加；
- 测试审批拒绝外站；提交中用仓库启动器TERM→必要时KILL并保留dataDir重启，禁止重发；
- 夹具在处理每次POST时读取磁盘，确认started先于请求；匿名读取不携Cookie；
- Python持有同一内核文件锁时，应用拒绝修改账本。

测试不是完整Discourse服务器，更不是四平台真实发布。结果只计L2；L3/L4与实际运营效果保持not-run。

## 8. 实际结果

- Debug无签名增量构建通过，日志 `/tmp/desire-ops2-journal-build.log`；原PrivacySettingsSection actor警告仍是非阻塞记录，未做clean/Release验证。
- `bash tests/run-targeted.sh --no-activate promotion-publication` **40/40**（7秒），日志 `/tmp/desire-ops2-targeted-final.log`；首轮38/38后补入启动/重启隔离门禁，最终40项。未重复无关或未修改功能套件。
- 启动和重启均核对独立dataDir、prefs=isolated、secrets=file、windowFrames=blocked；用户活动档案及真实偏好mtime/hash前后未变。收尾实例退出、8799无占用、无fake_/eval-fixture遗留。
- 三语覆盖、约定、定向登记、路由与CHANGELOG结构检查通过；`bash tests/run.sh` **7876/0**、process contract **8/8**，日志 `/tmp/desire-ops2-harness.log`。
- 没有访问真实账号执行公开动作；本机协议夹具通过只计L2，不是完整Discourse服务器集成、平台L3/L4或Agent规划能力评估。


## 回执等待中的账号撤销围栏（2026-12-17）

### 根因与修复

原流程在提交前和只读协调入口检查账号/绑定，但共享readback在等待对象和匿名主题GET返回后未再次核对。此时若用户停用、解绑或删除账号，页面Cookie仍可能完成网络请求；旧回执便可能变成verified，随后自动把同版本草稿标为published。

共享readback现在在网络调用前后都调用snapshotIsCurrent（账号存在且启用、用户名/平台、容器与bindingHash一致）。不符时返回outcomeUnknown与receipt-context-changed、清除verifiedURL，保留已有对象引用；账本保持unknown，不反映为已发布，不重发。提交后的立即回读和unknown/pendingModeration只读协调同时受保护。

这不是撤回请求：平台可能已经接收内容，远端事实仍待核对。它也不清除撤销前已完成的历史verified证据；历史状态与当前绑定是否有效仍需分别展示。围栏覆盖回读观察完成时的账号上下文；后续用户操作不抹去已完成的历史事实。

### 实测与限制

- Debug增量构建通过：`/tmp/desire-receipt-revoke-build.log`；原PrivacySettingsSection actor警告照常记录，未跑clean/Release。
- `promotion-receipt-revocation` **18/18（2秒）**：丢回执协调GET等待时停用、提交后GET等待时解绑、已接收POST但响应等待时删除；未知态/账本/草稿保持、对象引用保留、恢复后旧attempt不能绕过新绑定、三次显式loopback测试提交均先写started，零盲重发。
- 必要发布回归 `promotion-publication` **40/40（7秒）**；合并日志 `/tmp/desire-receipt-revoke-targeted.log`。仅Discourse形态loopback夹具，无真实公开操作。
- 原始收尾活动档案未变，但真实plist mtime/hash更新，故没有将该次文件不变记为通过。日志记录安装版42970于14:52:36退出，plist于14:52:38更新；未回写真实偏好。独立复测两次均18/18：第一次持续观测至测试退出后12秒，文件字节及活动档案未变；第二次前后mtime/hash与活动档案均未变（`/tmp/desire-receipt-revoke-isolation.log`、`-isolation-2.log`）。保留这个核查经过，不将原始差异隐去。
- 封闭startup/重启四项随40项回归通过；结束后8799无监听、无假端点遗留。约定、实例寻址、Python语法与定向登记检查通过；没有修改Foundation核心，不重复无关全量harness。

## 发布审计包导出与独立核验（v0.9.42 P-14）

- 新增 `PromotionPublicationAuditCore.swift`（Foundation-only，进 harness）、`PromotionPublicationAuditService.swift`、`PromotionPublicationAuditSheet.swift`：`Entry` 白名单不含 title/body/cookie/header/key，origin 仅 scheme://host[:port]，verifiedURL 去凭据/查询/fragment；区间 ≤366 天、最多 100 条、稳定排序；导出 `PublicationAudit-<UTC>/{audit.json,audit.md,manifest.json}`（schema `promotion-publication-audit/1`、manifest `promotion-publication-audit-pack/1`），临时目录写+逐文件回读 verify 后原子改名，不覆盖已有目录。
- `GET /promotion/publications/audit/preview`、`POST /promotion/publications/audit/export`、`POST /promotion/publications/audit/verify`；verify 只读并校验 manifest/文件字节/哈希/entriesSHA256/排序/forbidden 字段，额外文件仅 warning；不触发发布动作、不改 attempts/journal/账本/账号。运营账号管理面板顶部 `Publication Audit…` 打开 `PromotionPublicationAuditSheet`，`promotionpublicationaudit` 快照；定向检查 `promotion-publication-audit`。
