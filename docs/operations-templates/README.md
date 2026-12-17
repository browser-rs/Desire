# 三平台草稿预演模板（未验证真实登录页面）

这里是需要现场配置的DPP模板，**不在已核对适配器画廊中，不预装、不自动启用**。所有`.REPLACE_ME_*`字段必须用DPP Studio在自己的登录页面核对后替换，导入默认禁用。没有发布动作，也不自动选择节点/分类/标签、上传附件或调用服务器草稿保存接口。页面自身可能因输入而自动保存，字段回读不证明其成功。

| 模板 | 预演形态 | 需要现场确认 |
|---|---|---|
| v2ex-topic-draft.json | 标题＋普通正文表单 | 站点最终origin、当前登录人、节点选择、表单选择器 |
| zhihu-article-draft.json | 文章标题＋contenteditable纯文本 | 文章与回答区别、当前身份、受控组件是否接收内容、编辑器路径 |
| zhihu-answer-draft.json | 仅正文的回答预演 | 问题与回答对象、编辑器scope、账号身份；不选择提交目标 |
| juejin-article-codemirror5-draft.json | 标题＋显式CodeMirror 5 Markdown API | 实际是否CM5、实例是否可用、草稿路径；CM6/Monaco不能套用 |
| juejin-note-draft.json | 仅正文、无需标题 | 沸点身份与正文scope；不要与文章编辑器混用 |

流程：先建账号和专用会话并在站点登录 → Studio现场核对scope/fields → 替换模板占位符与hosts/pathPrefixes → 保存为禁用草稿 → 用户启用 → 账号指定的prepare预演。身份规则仍在账号会话设置中，不由适配器自授身份。

`context.opsBodyEditor`支持`native`（默认，textarea/input/contenteditable纯文本）或`codemirror5`（仅启用适配器可声明，body必须指向唯一可见的实例wrapper）。`context.opsTitleRequired`可选`true`/`false`，后者用于只有正文的短内容。值不合法明确失败，不能用拼写错误退回猜测。编辑器内部的CodeMirror/CM6/Monaco输入区域不走native兜底，避免隐藏输入框造成假成功。

预演会等待150ms后复核目标、身份和字段值，能发现该窗口内的异步重置，不保证以后不再变化，也不证明服务器保存完成。原生富文本仅输入纯文本，不承诺Markdown转格式、图片或附件。真实平台L3/L4状态见运营验证矩阵。
