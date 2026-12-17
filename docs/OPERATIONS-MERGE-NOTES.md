# 运营分支合入说明

本分支原以v0.9.30规划为基线开发；期间main已发布至v0.9.34。以下记录保留原分支实施经过，运营改动进入本次合并后的Unreleased，不属于已发布的v0.9.30。已发版规划以main归档为准。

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


### 合入 main 验证（2026-12-17）

合并 `origin/main`（v0.9.34）的冲突文件已复核：双方改动均保留，`ROADMAP-0.9.30-PLAN.md` 以 main 已发版归档为准，运营记录移入本说明；合并结果相对 main 仅包含运营专项新增的 70 个文件。Debug 增量构建（`CODE_SIGNING_ALLOWED=NO`）通过、0 警告；harness **8295/0**（首次运行相似对齐计时阈值在负载下 26.8s 失败，空闲复跑两次均 8295/0）、process contract **8/8**；静态检查（本地化覆盖/格式、工具与路由、约定、登记表、实例寻址、DPP 13 包）通过。运营定向 8 项全过：`promotion-sessions` 33/33、`promotion-publication` 40/40、`promotion-agent` E98 32/32、`promotion-identity` 25/25、`promotion-accounts` 32/32、`promotion-setup` 24/24、`promotion-receipt-revocation` 18/18、`promotion-platform-editors` 40/40（均后台封闭实例）。测试前后用户 `aiActiveProfileID` 与偏好文件 mtime/hash 一致，实例退出、8799 未占用、无假端点遗留。
