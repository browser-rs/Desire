# 运营账号管理（2026-12-17）

## 用户入口与交付

运营页“账号”标题旁进入“管理运营账号”。统一管理已有PromotionAccount台账：搜索平台/账号名/备注/主页，按平台筛选、包含或隐藏停用账号；支持新建、编辑、启停、配置隔离会话、只读核身份、解绑和删除。新建提供掘金、知乎、V2EX、Discourse预设，也允许其他平台名称。

每行区分业务启用状态、专用会话配置、容器是否可用、最近身份观测时间和来源、指标快照数量。不以“已配置”宣称已登录或已验证发布；真实平台能力等级仍见原验证矩阵。

## 数据与生命周期

- 复用PromotionStore持久账号资料与指标，PromotionAccountSessionStore持久本机容器映射，PromotionIdentityStore保留临时观测，PromotionPublicationStore保留发布账本；不建立第二套账号库，不保存密码或导出Cookie。
- 管理入口新建使用同领域＋平台＋账号名的大小写不敏感去重，重复明确拒绝；编辑按UUID定位，保留createdAt和指标历史。旧通用upsert入口保持既有兼容语义。
- 编辑器携带打开时的revision；保存前从真实台账读取最新记录，revision不同则要求重新编辑，防止覆盖期间新增的指标或其他更改。支持清空主页和备注；主页限HTTP(S)，拒绝内嵌用户名/密码。
- 修改领域、平台或账号名会解除旧会话绑定，保留Cookie容器；后续需明确重新绑定，避免新业务身份继承旧绑定的含义。仅改备注/主页不动绑定。
- 停用保留绑定和Cookie，但更新绑定revision，使旧身份观测与发布审阅hash失效；账号会话打开、准备、核验与发布现有入口均检查启用状态。重新启用后须重新创建发布审阅，不复活旧批准。
- 解绑仅删除映射，不删除Cookie、不代表网站退出登录。删除经用户确认后删除业务记录和指标，并复用既有解绑/同步墓碑流程；历史发布回执保留。用户若需清Cookie，应通过容器/站点数据管理显式处理。
- 管理行为不会撤回已经发送到平台的请求，也不会删除公开内容；正在发送/unknown账本仍需按原回执流程处理。此处管理的是本地运营账号，不是平台账号注册、密码管理或团队权限系统。

## CLI与自动化

`POST /promotion/accounts/manage`：

| op | 参数 | 结果 |
|---|---|---|
| list | query?、platform?、includeInactive?（默认true） | accounts，包含revision（Unix秒）、sessionBound及原账号资料/快照摘要 |
| save | 新建不传id；编辑传id与revision；domain、platform、handle、url?、note? | ok；编辑会完整替换可编辑资料，省略url/note表示清空 |
| active | id、active布尔 | 启停并失效旧绑定证据 |
| unbind | id | 保留Cookie的解绑 |
| remove | id | 删除台账，保留容器与回执 |

失败统一ok=false和Error前缀；新增管理桥不作为模型自授身份/批准工具。会话配置和核验继续使用原session接口。

`GET /panel/snapshot?name=operationsaccounts&w=1000&h=720`离屏渲染真实管理面板，不需要前台或系统录屏权限，输出进Automation目录。

## 验证与后续

- Debug增量构建通过，主实现日志 `/tmp/desire-accounts-build-final.log`，最终状态文案构建另记 `/tmp/desire-accounts-ui-build.log`；记录原有PrivacySettingsSection actor警告，未跑clean/Release，不声称零警告。
- `bash tests/run-targeted.sh --no-activate promotion-accounts` **32/32（3秒）**，日志 `/tmp/desire-accounts-targeted.log`：新建、重复拒绝、URL凭据拒绝、筛选、过期编辑保护、指标/ID/创建时间保留、启停与旧审阅失效、身份改动解绑、显式解绑、容器保留、离屏面板、重启与删除生命周期。
- 封闭startup四项、真实偏好活动档案/mtime/hash不变、后台实例退出与无假端点遗留均核对；仅对DerivedData Debug包设置ad-hoc测试签名，未操作安装版。
- 面板截图人工视觉检查发现旧Active文案未译，改为账号专用启用/停用标签；布局没有遮挡或截断。状态文案修正不重复跑已绿的完整生命周期检查，另作最终构建与离屏预览核对。
- 路由、工具目录、代码约定、实例寻址、本地化与登记检查通过；没有改纯逻辑Core，不重复全量harness。

后续账号中心可继续增加用户确认的平台stableID映射、真实平台预演向导、官方授权连接器、分账号任务预算和团队权限；这些不由本次资料管理或DOM观测替代。本次没有真实平台登录/发布动作，不升级四平台L3/L4。
