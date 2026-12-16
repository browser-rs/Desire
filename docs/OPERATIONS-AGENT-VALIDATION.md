# OPS-3：Agent运营执行链验证

## 场景与现状

运营者需要让Agent准备草稿、创建发布审阅，并在提交丢失回执后查询和核对结果。OPS-1/2已有隔离会话与发布账本，但端到端证据只经过桥调用；Agent原工具只能创建审阅，无法查询指定attempt或协调未知结果。

## 实现契约

`promotionAccountSession`在list/open/prepare/publication-plan之外增加：

| op | 参数 | 行为 |
|---|---|---|
| publication-status | accountID、attemptID | 查询当前进程中的本地账本快照，不访问平台 |
| publication-reconcile | accountID、attemptID、可选candidatePostID | 先核attempt所属账号，再复用既有只读GET协调，不重发POST |

plan/status/reconcile返回结构化JSON：attemptID/accountID/postID/state/publicationVerified/bindingCurrent/accountActive/observation/updatedAt/code/url/remotePostID/ledgerStatus及本地化摘要。`observation=local-journal`明确这不是新鲜平台观察；updatedAt是attempt更新时间。verified表示历史回执证据，bindingCurrent/accountActive另行显示当前本地账号状态，不能由历史verified推断现在仍登录有效。

回执不包含冻结正文、Cookie、CSRF或批准期限；模型仍不能通过该工具bind、approve或submit。账号范围核对防止误用其他账号attempt，不构成团队权限系统，也不约束通用系统执行工具的全部行为。既有Discourse连接器与账本负责实际身份、内容、同源和不重发约束。

## 验收方式

`bash tests/run-targeted.sh --no-activate promotion-agent`运行E98：脚本化OpenAI兼容模型经真实Agent回合、正式工具目录与分发器，调用真实Store、WebKit和独立loopback论坛协议夹具。每个阶段独立会话，使用自己创建的账号/帖子/容器，重启保留同一封闭dataDir；无前台操作。夹具Cookie没有过期时间，重启后显式重新登录测试账号再协调；持久绑定不代表登录态必然存活。

覆盖草稿准备、审阅、状态、拒绝模型批准/改身份、拒绝错账号读取、回执脱敏、断回执、重启只读恢复、解绑后旧attempt停止平台请求。提交只由封闭loopback测试桥模拟本地用户批准。真实平台不接收任何动作。

这证明执行协议与边界，不证明商用模型的自主选题、策略质量、实际增长、完整Discourse兼容性或四平台真实登录/发布。下一步仍需分平台只读预演、官方授权连接器与真实运营周期指标。

## 验证回执

- Debug增量构建通过（未clean/Release），日志 `/tmp/desire-ops3-build-final.log`；记录原有PrivacySettingsSection actor警告，不声称零警告。仅给DerivedData Debug包ad-hoc签名用于测试。
- `promotion-agent`：**30/30，18秒**，日志 `/tmp/desire-ops3-targeted-final.log`。包含真实Agent工具发现/分发、三个独立回合、重启四项隔离、零重发、解绑停止平台访问。
- 首次测试脚本未等待重启桥就绪，随后暴露夹具会话Cookie重启后失效；补等待，并显式恢复测试登录后重跑通过，不将失败归为平台兼容性证据。
- 用户真实活动档案和偏好mtime/hash前后未变；开发实例退出，8799无监听，无fake_/eval-fixture进程遗留。
- 工具目录/本地化/评估登记/实例寻址/代码约定检查通过。上轮harness7876/0未重复跑；本轮没有新增纯逻辑核心。
- 四平台真实L3/L4、商用模型自主运营策略、附件、官方API/desire-tools连接器仍未验证，矩阵保持not_run。
