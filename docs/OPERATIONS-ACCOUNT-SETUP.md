# 账号接入引导与编辑围栏（2026-12-17）

## 用户流程

创建账号后，在账号管理中打开“账号浏览器会话”。面板按三步展示：配置并保存 → 在网站登录 → 核验登录身份。原有平台URL默认值继续复用，身份选择器仍是用户配置，不凭空提供尚未验证的平台规则。

“打开会话并登录”只使用已保存、与当前表单一致的绑定，选中专用账号标签页，关闭配置及外层管理面板，方便用户在网站自行登录；不会代填密码或把打开页面视为登录证明。桥测试保持后台打开，不选中标签页。

## 修复的状态问题

1. 原配置表单未保存时，打开/核验仍使用旧绑定，用户会误以为正在检查新配置。现在有独立SetupStore和表单Draft，只有当前账号版本、绑定摘要、表单规范值与容器都匹配，才可打开或核验；不匹配时隐藏旧观测。
2. 原Sheet可能在其他入口改绑、停用、删除或更新账号后仍写回旧配置。现在打开配置时捕获账号revision及bindingHash，保存前比较，冲突要求关闭重开，不复活已解绑的会话。
3. 原bind每次保存都刷新时间戳，即便配置完全相同也会让发布审阅失效。现在同一有效容器内的规范化等价配置直接复用原绑定；真正修改仍会更改摘要。停用调用显式invalidateEvidence，仍能强制撤销旧审阅与观测。

规范化仅trim表单字段外围空白，不折叠selector内部空白、不忽略身份大小写、不将不同URL路径视为相同配置。

## 接口

原 `POST /promotion/accounts/session` 的bind可选传expectedBindingHash、expectedAccountRevision；省略时保留原兼容调用。绑定列表新增bindingHash，不含任何秘密。

同一路由新增`op=setup`，action为status/save/open/verify：

- status返回code/canUseSavedBinding/bindingHash/accountRevision，可附表单字段预览未保存状态，不写盘、不检查登录。
- save/open/verify必须显式带expectedBindingHash（未绑定为空串）与expectedAccountRevision（Unix秒）。可附composerURL/identitySelector/identityAttribute/expectedIdentity；未传字段取当前配置或初始默认值。
- save复用原绑定验证、专用容器及持久化；open先检查草稿/版本围栏再后台打开；verify先检查围栏再执行原只读身份核验，返回脱敏observation，核验失败ok=false。
- canUseSavedBinding仅说明表单与可用本地绑定一致，绝不表示已登录或已获发布批准。status的ok仅表示读取状态成功。

`GET /panel/snapshot?name=operationsaccounts&tab=<accountID>&w=680&h=900`渲染该账号接入表单；不传tab时仍渲染账号管理列表。默认模型工具没有setup/bind操作，不能自行改身份规则。

## 验证与后续

- Debug增量构建通过，最终日志 `/tmp/desire-setup-build-verified.log`；原PrivacySettingsSection actor警告仍记录，未跑clean/Release。只给DerivedData Debug包设置ad-hoc测试签名。
- `promotion-setup` **24/24（2秒）**；针对bind与停用语义的必要回归：`promotion-sessions` **33/33（5秒）**、`promotion-accounts` **32/32（3秒）**。日志 `/tmp/desire-setup-targeted.log`。不重复无关全量harness。
- 新检查覆盖未绑定、显式版本围栏、未保存表单禁止打开/核验、未登录失败、隔离会话登录后核验、等价保存保留bindingHash和同一审阅、旧编辑器不能覆盖改绑/账号变更或复活解绑；本机夹具发布POST为0。
- 接入表单离屏视觉核对通过，预览 `/tmp/desire-setup-preview.png`；三步、字段、观测来源和时间均可见。后台CLI路径不选择标签页；原生登录按钮的选中/关闭回调未用前台自动化点击验证。
- 原始收尾发现真实偏好文件mtime/hash变化，活动模型档案未变；没有把该次“文件不变”记作通过。日志显示封闭开发实例42951于14:47:37退出，安装版42970于14:47:41启动，真实plist于14:47:58更新。未回写或恢复真实偏好。随后在安装版保持运行时独立复测接入两次，均24/24，真实活动档案及plist mtime/hash均未变（`/tmp/desire-setup-isolation-1.log`、`-2.log`）。
- 启动/重启四项隔离回归通过；结束后8799无监听、无开发或假端点遗留。路由、工具目录、约定、本地化8041键、实例寻址与登记检查通过。

此项验证本地接入流程与状态一致性；真实四平台规则、可信stableID映射和商用模型自主运营效果仍未获得证据。
