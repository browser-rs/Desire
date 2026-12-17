# 掘金、知乎、V2EX：编辑器接入增补（2026-12-17）

## 核实现状

V2EX的[官方API 2.0说明](https://www.v2ex.com/help/api)列出PAT、自身Profile、主题/回复等读取及部分主题操作；这些范围不能推导出通用发帖接口。公开访问new入口本次跳转到登录页面，未拿到已登录编辑器DOM，严格同源会话需按实际最终origin配置，不能自动把不同子域当同一账号来源。

本次尝试掘金编辑器、知乎文章编辑器未取得可读页面；[知乎数据开放平台](https://developer.zhihu.com/)页面也没有可读接口正文。因此未核实两者授权发布范围，更没有用第三方抓包接口代替官方稳定契约。四平台真实L3/L4不升级。

原能力已有普通字段与contenteditable填入，但掘金类CodeMirror正文无法通过普通DOM值证明编辑器状态；原掘金compose包还把文章与短内容形态混在一起，不能把声明存在当成真实接入成功。本轮保留旧包历史，另交五份明确标注未验证的现场配置模板。

## 实现

- 启用DPP适配器的opsComposer可通过context.opsBodyEditor显式选择codemirror5。body选择器必须唯一匹配可见wrapper，并提供setValue/getValue/getOption；尊重readOnly，再通过真实编辑器API写入和回读。API依据[CodeMirror 5官方手册](https://github.com/codemirror/codemirror5/blob/master/doc/manual.html#getValue)，不依赖私有平台端点。
- 未启用的适配器不提供CM5权限；native模式排除CodeMirror、CM6和Monaco内部输入，避免把隐藏输入框当作正文成功。未知编辑器或错误契约失败关闭。
- opsTitleRequired=false可明确声明只有正文，不再强求短内容拥有文章标题。未声明时沿用渠道既有要求，不靠字段缺失猜测。
- 填后使用后台可运行的150ms等待，再核当前账号、目标节点是否仍连接且唯一、实例是否被替换、读回值和本地绑定是否有效。异步受控组件改写、DOM hydration替换和身份切换不再误报成功。检测窗口之外的变化与远端autosave不在本轮证明范围。
- CLI prepare回执新增bodyEditor，adapterMode可为dpp-codemirror5；既有native DPP模式保持dpp-composer。模型工具目录说明能力与边界。

## 分平台交付与边界

| 平台 | 本轮可复用能力 | 仍待验证 |
|---|---|---|
| 掘金 | 真CM5 Markdown预演、文章/仅正文分型、异步回读；两份现场模板 | 当前编辑器家族/版本、身份selector、分类标签/附件、服务器草稿、审核与公开回执 |
| 知乎 | 文章标题textarea＋contenteditable纯文本预演、受控编辑器异步改值检测；现场模板 | 文章/回答真实DOM差异、授权API、格式/附件、审核与公开回执 |
| V2EX | 标题＋textarea scoped预演、DOM替换检测；现场模板与官方接口范围记录 | 真实登录身份、节点和发帖规则、服务器端提交及回执 |

模板与操作步骤见[operations-templates](operations-templates/README.md)，不会加入“已验证适配器”画廊。所有身份仍由账号专用容器和用户绑定规则核对。本轮不点击Publish、不接入逆向发布接口、不将正文填入等同公开成功。

## 实测

- Debug增量构建通过，最终日志 `/tmp/desire-platforms-build-verified.log`；记录原PrivacySettingsSection actor警告，未clean/Release。只对DerivedData Debug包设置ad-hoc测试签名。
- 新定向 `promotion-platform-editors` **40/40（8秒）**，日志 `/tmp/desire-platforms-targeted-final.log`。三平台五种内容形态、真实CM5、只读/缺API/多实例拒绝、异步重置/目标替换/身份变化、错号、禁用包、未知策略、零Publish POST均覆盖。
- 首轮34/35暴露真实CM5内部输入可被native误判的缺口；加排除后复测上述40项通过。原有隔离会话回归在异步管线修改后 **33/33（6秒）**，日志 `/tmp/desire-platforms-targeted.log`；最后排除内部输入的分支由新定向中的禁用包与普通字段用例覆盖，不重复已绿的无关套件。
- DPP一致性画廊检查通过（13个已核对适配包，五份未验证模板不入画廊）；约定/实例寻址/工具名夹具/路由/登记检查通过。没有修改纯逻辑Core，不重复全量harness。
- 测试启动封闭实例；结束后用户真实活动档案与plist mtime/hash未变，8799无监听、无假端点遗留。模板仅声明占位字段，无发布动作，不预装启用。

测试使用三平台形态的loopback页面，CM5使用固定5.65.16真实发行版而非模拟API；有来源、MIT许可证与SHA-256校验，测试离线可跑。真实库测试证明编辑器接口兼容性，仍不证明掘金线上版本兼容性。商用模型自主策略、真实附件/草稿保存/审核和公开回执均未运行。
