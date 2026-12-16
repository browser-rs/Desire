# OPS-4：账号只读身份核验（2026-12-17）

## 问题与定位

旧渠道健康检查只看适配器登录提示、账号视图数量和编辑器是否存在，且使用普通浏览标签。它可以报告页面可达，不能证明哪个运营账号已登录。OPS-1在准备草稿时核身份，OPS-2在提交/回读时核Discourse会话，但尚无独立的只读账号核验入口。

本次增加独立观测，不把旧渠道ready升级为身份凭据，也不改变已有发布授权流程。

## 交付契约

- 账号会话面板增加“核验账号身份”；CLI `POST /promotion/accounts/session`增加`op=verify, accountID`；Agent `promotionAccountSession`增加`verify`。
- 必须账号存在且启用、有本地绑定、专用容器可用、浏览窗口非访客。临时后台标签显式采用账号数据仓库，检查完关闭，不使用窗口默认身份兜底。
- 当前origin必须与绑定相同；配置的身份selector必须唯一且可见，文本/属性必须精确匹配。未提供官方连接器的平台只报告`user-configured-visible-dom`，没有stableID，不假装官方认证。
- Discourse要求DOM匹配，再固定GET `/session/current.json`，校验`current_user.username`与期望身份相同、`id`为正安全整数；接口完成后再次核DOM、origin与本地绑定。只提取ID，不向模型返回接口完整响应、邮箱或token。请求拒绝重定向，有超时和响应长度检查。
- 返回`accountID/bindingHash/origin/checkedAt/identityMatched/source/stableID?/code`。失败不沿用旧成功；同账号并行检查拒绝，await后改绑/停用/删除不产生成功结果。
- 观测仅保存在内存，不同步、不落盘、不跨重启恢复。账号面板只显示与当前绑定和启用状态相符的结果，并显示观测时间；没有“永久已验证”标志。准备、提交和回读继续独立重新核验。

Discourse端点依据：[官方SessionController.current](https://github.com/discourse/discourse/blob/main/app/controllers/session_controller.rb)。这支持接口形态，不是当前部署站点兼容性证明；本站脚本、网络与服务端都不能凭本次观测获得额外发布权限。

## 分平台证据与后续改进

| 平台 | 本次实现 | 仍缺什么 |
|---|---|---|
| Discourse | 可见DOM与会话用户名/用户ID交叉核对 | 真实部署验证、用户确认stableID绑定、账号改名/重建策略 |
| V2EX、掘金、知乎 | 复用用户配置的唯一可见身份规则，明确DOM来源 | 分平台可信规则、官方只读授权接口、真实登录样本 |

本次不把stableID自动钉入旧账号绑定：首次发现、改名及ID变化的用户确认流程尚未实现。DOM匹配或服务端自报ID都不是抗恶意站点认证；通用浏览/系统工具的行为也不被这个入口统一限制。现有渠道健康的ready继续仅作可达性参考，后续账号中心应统一展示声明能力、最近身份观测、平台实测等级和回执历史，避免单一绿色状态混淆。

## 验证回执

- Debug增量构建通过，逻辑构建日志 `/tmp/desire-ops4-build-final.log`（最终UI增量构建另记 `/tmp/desire-ops4-ui-build.log`）；原PrivacySettingsSection actor警告非阻塞，未跑clean/Release。仅给DerivedData Debug应用设置ad-hoc测试签名。
- `bash tests/run-targeted.sh --no-activate promotion-identity promotion-agent`：身份 **25/25（5秒）**，扩充E98 **32/32（19秒）**，日志 `/tmp/desire-ops4-targeted.log`。E98新增正式Agent分发verify及绑定摘要回执断言。
- 独立身份夹具验证双账号Cookie隔离、非默认窗口Profile、DOM/API交叉核对、邮箱/token字段不外传、临时标签关闭、其他平台DOM-only、错误用户名/ID/JSON/登录/重定向、隐藏/重复DOM、并行与改绑围栏、解绑零请求、零发布POST。
- 路由/工具名夹具/本地化8001键/约定/实例寻址/评估登记/CHANGELOG结构检查通过。没有新增Foundation纯逻辑核心，不重复运行已绿的全量harness。
- 封闭startup四项通过；结束后开发实例退出、8799无监听、无fake_/eval-fixture进程遗留；用户真实活动档案与偏好mtime/hash前后未变。
- 真实四平台L3/L4继续保持not_run，脚本模型结果不证明商用模型的运营策略或增长效果。
