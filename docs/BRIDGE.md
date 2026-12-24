# Desire 自动化桥速查（BRIDGE.md）

启动：`open Desire.app --args --automation`（可选 `--automation-token <token>`，
之后所有请求带 `-H "Authorization: Bearer <token>"`）。

**自描述端点**：`curl http://127.0.0.1:8799/` 返回全部 60+ 端点的
方法/参数/示例（机器可读 JSON，含 SSE 事件清单）——本文件是人读版速查。

## 浏览

```bash
B=http://127.0.0.1:8799
curl -s $B/state                                   # 标签列表 + 窗口状态
curl -s -X POST $B/navigate  -d '{"url":"https://example.com"}'
sleep 1
curl -s "$B/find?q=hello"                          # 页内查找 + 计数
curl -s "$B/page/text"                             # 可见文本
curl -s "$B/page/url"                              # url/title/zoom
curl -s  $B/screenshot                             # webview 截图 → ~/desire_automation.png
```

## 标签

```bash
curl -s -X POST $B/new-tab   -d '{"url":"https://example.com","incognito":true}'
curl -s -X POST $B/switch-tab -d '{"index":1}'
curl -s -X POST $B/close-tab  -d '{"index":1}'
curl -s -X POST $B/tabs/pin   -d '{"index":0,"pinned":true}'
curl -s -X POST $B/command    -d '{"name":"reopenClosedTab"}'   # 全部菜单命令可驱动
```

## 下载

```bash
curl -s -X POST $B/downloads/pause  -d '{}'        # 暂停最近活动下载
curl -s -X POST $B/downloads/resume -d '{}'
curl -s $B/downloads | python3 -m json.tool
```

## 事件流（SSE，替代轮询）

```bash
curl -sN $B/events          # pageReady / downloadStarted / downloadCompleted /
                            # downloadFailed / approvalPending / tabOpened /
                            # tabClosed / beforeunloadPending
```

## Agent

```bash
curl -s -X POST $B/agent/send -d '{"text":"总结这个页面"}'
curl -s $B/agent/messages
curl -s $B/approvals && curl -s -X POST $B/approvals/resolve -d '{"decision":"allow_once"}'
curl -s -X POST $B/agent/tasks/create -d '{"name":"t","prompt":"…","minutes":30}'
curl -s -X POST $B/agent/tasks/fire   -d '{"name":"t"}'
curl -s $B/resident/status                              # 常驻 spec/checkpoint/lease/待批准
curl -s -X POST $B/resident/handoff -d '{}'             # 模拟退出交接（测试）
curl -s "$B/dpp/events/journal?limit=20"                # DPP 事件日志
curl -s -X POST $B/dpp/events/drain -d '{}'             # 按站点档位 drain（测试）
curl -s -G $B/documents/docx/revisions --data-urlencode path=/tmp/a.docx
curl -s -X POST $B/documents/docx/revisions -d '{"path":"/tmp/a.docx","action":"accept"}'
curl -s -X POST $B/documents/docx/format -d '{"path":"/tmp/a.docx","paragraph":2,"text":"重要","format":"bold","on":true}'   # 词句级粗体/斜体/下划线（v0.9.21 ⑦-2）
curl -s $B/pdf/annotations
curl -s -X POST $B/pdf/flatten -d '{"output":"/tmp/a-flattened.pdf","confirm":true}'
curl -s $B/agent/taint                                  # 跨回合污点来源（无正文）
curl -s -X POST $B/agent/taint/clear -d '{}'
curl -s $B/dpp/adapter-trust                            # 已信任发布者指纹 + 版本钉
curl -s -X POST $B/dpp/adapter-trust -d '{"action":"trust","fingerprint":"sha256:…"}'
curl -s -X POST $B/spellcheck -d '{"text":"recieve"}'   # NSSpellChecker 手动检查
curl -s -X POST $B/payment-cards/import-csv -d '{"path":"/tmp/cards.csv"}'
curl -s -X POST $B/autofill/import-csv -d '{"path":"/tmp/addresses.csv"}'
curl -s -X POST $B/documents/presentation/reexport -d '{"path":"/tmp/a.pptx","output":"/tmp/a-out.pptx"}'
curl -s -X POST $B/documents/presentation/image-slide -d '{"path":"/tmp/a.pptx","imagePath":"/tmp/photo.png","output":"/tmp/a-plus.pptx"}'
```

## v0.9.32 新端点速查

```bash
# V-02 预览票据诊断（/video/state 或 /videopro/diag 的 previewLifecycle）；DEBUG 自动化门闩
curl -s "$B/video/state"
curl -s -X POST $B/video/preview/hold -d '{"stage":"naturalSize","release":false}'
curl -s -X POST $B/video/preview/hold -d '{"release":true}'
curl -s "$B/panel/snapshot?name=videopreviewbusy&w=320&h=96"

# O-03 DOCX/PPTX 源版本冲突：可选 expectedSha256（64 hex）；成功回 sourceSha256；冲突 code=source-changed
curl -s -X POST $B/documents/docx/edit -d '{"path":"/tmp/a.docx","expectedSha256":"<64 hex>","edits":[{"paragraph":1,"value":"new"}]}'
curl -s -X POST $B/documents/docx/paragraph-ops -d '{"path":"/tmp/a.docx","expectedSha256":"<64 hex>","ops":[{"op":"insertAfter","paragraph":1,"text":"new"}]}'
curl -s -X POST $B/presentation/tables/edit -d '{"path":"/tmp/a.pptx","expectedSha256":"<64 hex>","slide":1,"table":1,"row":1,"col":1,"value":"42"}'
curl -s -X POST $B/documents/pptx/comments -d '{"path":"/tmp/a.pptx","slide":1,"op":"add","text":"note","expectedSha256":"<64 hex>"}'
curl -s "$B/panel/snapshot?name=officeconflict&w=480&h=340"

# O-04 PDF 涂黑自动验证：/pdf/redact 返回 verification（失败删除输出 code=redaction-unverified）；只读复核
curl -s -X POST $B/pdf/redact -d '{"page":1,"rects":[[40,300,320,140]],"output":"/tmp/redacted.pdf"}'
curl -s -X POST $B/pdf/redaction/verify -d '{"source":"/tmp/a.pdf","output":"/tmp/redacted.pdf","redactedPages":[1],"rectsByPage":{"1":[[40,300,320,140]]}}'
curl -s "$B/panel/snapshot?name=pdfredactionreport&w=500&h=340"
curl -s "$B/panel/snapshot?name=pdfredactionreportfailed&w=500&h=340"

# I-02 PSD/OpenRaster 导出：统一 exportReport（notices/hasLoss），旧字段保留
curl -s -X POST $B/image/edit -d '{"action":"export","path":"/tmp/out.psd","format":"psd"}'
curl -s -X POST $B/image/edit -d '{"action":"export","path":"/tmp/out.ora","format":"ora"}'
curl -s "$B/panel/snapshot?name=imageexportreport&w=500&h=460"

# B-03 隐私作用域矩阵（与 Settings 同源；5 控件 × 7 目标 + limitations）
curl -s "$B/privacy/scope"
curl -s "$B/panel/snapshot?name=privacyscope&w=900&h=560"
```

## v0.9.31 新端点速查

```bash
# A-01 权限决定解释：历史/待批记录带执行时 gate 快照 explanation（旧记录 null）；离屏快照 approvalreasons
curl -s "$B/approvals/history?limit=5"
curl -s "$B/agent/approvals"
curl -s "$B/panel/snapshot?name=approvalreasons&w=420&h=220"

# F-02 工作流失败分类：results/历史含 failureCode/pageActionAttempted/outcomeKnown/retryable；快照 workflowfailure
curl -s -X POST $B/workflow/run -d '{"name":"login flow"}'
curl -s "$B/workflow/runs?name=login%20flow"
curl -s "$B/panel/snapshot?name=workflowfailure&w=420&h=180"

# W-02 未知副作用恢复：脱敏 unknownSideEffects；显式 completed|retry|cancel 写审计；DEBUG 种子
curl -s "$B/resident/status"
curl -s "$B/resident/away-summary"
curl -s -X POST $B/resident/unknown/resolve -d '{"callID":"call-1","action":"completed"}'
curl -s -X POST $B/resident/unknown/simulate -d '{"callID":"call-demo-1","title":"Send email","tool":"sendEmail","argsDigest":"dddd…"}'
curl -s "$B/panel/snapshot?name=residentunknown&w=660&h=580"

# B-02 下载恢复状态：recoveryPhase/keepsPartialBytes/resumableAfterRestart/canResume/pendingResume/hasResumeData/resumeUnavailable
curl -s "$B/downloads"

# O-02 表格公式缓存/重算状态：calcSettings + formulaSummary（旧字段保留）；快照 sheetformulastatus
curl -s "$B/spreadsheet?path=/tmp/report.xlsx&sheet=1"
curl -s "$B/panel/snapshot?name=sheetformulastatus&w=520&h=120"
```

## v0.9.30 新端点速查

```bash
# 工作流 2.5：类型化输入（type/choices/minimum/maximum；/workflow/run inputs；非法返回 error+errors）
curl -s -X POST $B/workflow/edit -d '{"name":"flow","op":"inputs","inputs":[{"name":"limit","type":"number","required":true,"minimum":1,"maximum":100},{"name":"mode","type":"enum","choices":["news","research"],"defaultValue":"news"}]}'
curl -s -X POST $B/workflow/run -d '{"name":"flow","inputs":{"limit":"20","mode":"news"}}'

# 工作流 Webhook 签名/防重放/轮换（X-Desire-Timestamp ±300s + X-Desire-Signature-256）
curl -s "$B/workflow/webhook?name=flow"
curl -s -X POST $B/workflow/webhook -d '{"name":"flow","action":"enable","requireTimestamp":true}'
curl -s -X POST $B/workflow/webhook -d '{"name":"flow","action":"rotate","graceHours":24}'
curl -s -X POST $B/workflow/webhook -d '{"name":"flow","action":"retire"}'

# 过滤订阅清单迁移：仅 URL 来源、预览/应用计划、过期/摘要/配置变化 stale-plan
curl -s "$B/filters/manifest"
curl -s -X POST $B/filters/manifest -d '{"op":"preview","manifest":{"schemaVersion":1,"subscriptions":[{"name":"Rules","url":"https://example.com/rules.txt","enabled":true}]}}'
curl -s -X POST $B/filters/manifest -d '{"op":"apply","planID":"<id>","selectedEntryIDs":["entry-..."],"enableImported":false}'

# 站点工具策略迁移：host 规则导出/冲突预览/显式 allow 选择/差异恢复（0600 备份）
curl -s -X POST $B/approvals/policy/transfer -d '{"op":"export"}'
curl -s -X POST $B/approvals/policy/transfer -d '{"op":"preview","manifest":{"schemaVersion":1,"rules":[{"toolName":"executeJS","host":"bank.example","decision":"deny"}]}}'
curl -s -X POST $B/approvals/policy/transfer -d '{"op":"apply","planID":"<id>","selectedEntryIDs":["entry-..."],"selectedAllowEntryIDs":[]}'
curl -s -X POST $B/approvals/policy/transfer -d '{"op":"restore"}'

# VideoPro：项目内混音快照（按 track UUID 应用，缺失/新轨报告，一步 undo）
curl -s -X POST $B/video/edit -d '{"action":"mixsnapshot","op":"save","name":"Dialogue"}'
curl -s -X POST $B/video/edit -d '{"action":"mixsnapshot","op":"apply","id":"<snapshot>"}'

# ImagePro：透明边自动裁切（源精度分块扫描；preview/apply；setCrop 一次 undo）
curl -s -X POST $B/image/edit -d '{"action":"trimAlpha","mode":"preview","threshold":0,"padding":0}'
curl -s -X POST $B/image/edit -d '{"action":"trimAlpha","mode":"apply","expectedRevision":12,"generation":1}'

# XLSX 冻结窗格实际显示诊断（活动 Viewer 同一布局帧；合成视口/滚动注入与 hitTest；automation-only）
curl -s "$B/spreadsheet/panes?path=/tmp/report.xlsx&sheet=1&viewportWidth=700&viewportHeight=420&scrollX=70&scrollY=90&hitX=80&hitY=76"
curl -s -X POST $B/spreadsheet/panes/action -d '{"path":"/tmp/report.xlsx","sheet":1,"action":"edit","row":5,"col":3,"value":"42"}'
```

## v0.9.29 新端点速查

```bash
# 工作流 2.4：Webhook 触发（回环 /workflow-hook/<token>；启用/轮换/停用；敏感/跨标签预检拒绝）
curl -s -X POST $B/workflow/webhook -d '{"name":"flow","enabled":true}'
curl -s -X POST $B/workflow/webhook -d '{"name":"flow","rotate":true}'
curl -s "$B/workflow/webhook?name=flow"

# 内容拦截：自定义过滤列表（URL 订阅 / 本地 ABP 导入 / 开关 / 删除）
curl -s -X POST $B/filters/custom -d '{"name":"Company","url":"https://rules.example.com/a.txt"}'
curl -s -X POST $B/filters/custom -d '{"name":"Local","path":"/tmp/local-rules.txt"}'
curl -s -X POST $B/filters/toggle -d '{"id":"custom-…","enabled":false}'
curl -s -X POST $B/filters/custom/remove -d '{"id":"custom-…"}'

# 站点 × 工具审批三态（allow/deny 写 host 规则；ask 删除覆盖回落全局；全局不动）
curl -s -X POST $B/approvals/policy/site-mode -d '{"tool":"executeJS","host":"bank.example","mode":"deny"}'

# 通知动作按钮自定义（GET 4 类固定顺序；POST 改一项或 reset:true）
curl -s "$B/notifications/actions"
curl -s -X POST $B/notifications/actions -d '{"category":"SCHEDULED_TASK_FAILED","action":"RETRY_TASK","enabled":false}'
curl -s -X POST $B/notifications/actions -d '{"reset":true}'

# VideoPro：轨道 solo/gain（state 轨道行含 solo/gainDB/audible）
curl -s -X POST $B/video/edit -d '{"action":"track","op":"solo","id":"<track>"}'
curl -s -X POST $B/video/edit -d '{"action":"track","op":"gain","id":"<track>","gainDB":-12}'

# ImagePro：OpenRaster .ora 导出/打开（format:"ora"；.ora 走分层导入）
curl -s -X POST $B/image/edit -d '{"action":"export","path":"/tmp/a.ora","format":"ora"}'
curl -s -X POST $B/open-file -d '{"path":"/tmp/a.ora"}'

# DOCX：文本框纯文本段可编辑；fieldInstruction 只读展示域指令
curl -s "$B/documents/docx/parts?path=/tmp/a.docx"
curl -s -X POST $B/documents/docx/edit -d '{"path":"/tmp/a.docx","part":"body","paragraph":3,"value":"New Label"}'

# Rust document 提取器新增 Kindle .mobi/.azw/.azw3（未加密 PalmDOC/KF8；缺省 kind/extra format）
curl -s -X POST $B/sidecar/run -d '{"command":"document","args":{"path":"/tmp/book.azw3"}}'
```

## v0.9.25 新端点速查

```bash
# 站点设置总览 / 清理（浏览覆盖 + Agent 偏好 + 权限 + 站点记忆开关）
curl -s "$B/settings/sites?q=js:off"
curl -s -X POST $B/settings/sites/clear -d '{"host":"example.com"}'

# 技能版本历史
curl -s "$B/skills/versions?name=my-skill"
curl -s "$B/skills/versions/diff?name=my-skill&id=20261215-010203-456.md"
curl -s -X POST $B/skills/versions/restore -d '{"name":"my-skill","id":"…"}'

# 工作流运行历史 / 断言编辑 / 清空
curl -s "$B/workflow/runs?name=My%20flow&limit=5"
curl -s -X POST $B/workflow/runs/clear -d '{"name":"My flow"}'
curl -s -X POST $B/workflow/edit -d '{"name":"My flow","op":"insert","index":1,"kind":"assert","selectors":["#qty"],"assertion":{"type":"value-equals","expected":"42"}}'

# 任务运行历史 2.0 / 重放（每任务 60s 冷却）
curl -s "$B/agent/tasks/runs?name=nightly&limit=20"
curl -s -X POST $B/agent/tasks/rerun -d '{"runId":"<uuid>"}'

# 会话查找 2.1：mode=regex + wholeWord + caseSensitive + fields
curl -s "$B/agent/find?q=deploy&mode=regex&wholeWord=true&caseSensitive=true&fields=content,reasoning"

# PDF 对比 / PPTX 图片裁剪
curl -s -X POST $B/documents/pdf/compare -d '{"a":"/tmp/a.pdf","b":"/tmp/b.pdf","ignoreWhitespace":true,"ignoreCase":false}'
curl -s -X POST $B/documents/pptx/crop-image -d '{"path":"/tmp/deck.pptx","slide":2,"imageIndex":0,"crop":{"l":0.1,"t":0.05,"r":0.2,"b":0.15},"inPlace":true}'

# VideoPro 片段导出动图 / ImagePro 堆栈相似变换 / 导出选项
curl -s -X POST $B/video/edit -d '{"action":"exportanimation","format":"gif","path":"/tmp/out.gif","start":0,"end":3,"fps":12,"maxWidth":640,"loop":0}'
curl -s -X POST $B/image/edit -d '{"action":"layer","op":"stack","mode":"median","align":true,"transform":true}'
```

## v0.9.28 新端点速查

```bash
# 网页纯文本缩放（75-200，100 = 关闭；站点 nil 跟随全局）；总览/读取回显 textScale/siteTextScale
curl -s -X POST $B/site-settings/font -d '{"host":"example.com","textScale":150}'
curl -s "$B/site-settings?host=example.com"

# MCP 提示与资源工作台（缺 required 本地拦截；预览截断 20k/60k；refresh 替换缓存）
curl -s "$B/mcp/catalog?server=local"
curl -s -X POST $B/mcp/prompt -d '{"server":"local","name":"summarize","arguments":{"topic":"MCP"}}'
curl -s -X POST $B/mcp/resource -d '{"server":"local","uri":"file:///tmp/readme.txt"}'
curl -s -X POST $B/mcp/catalog/refresh -d '{"server":"local"}'

# 工作流 2.3：inputs 声明/运行（敏感输入只能手动/桥提供）+ 步骤 retryCount/timeoutSeconds
curl -s -X POST $B/workflow/edit -d '{"name":"flow","op":"inputs","inputs":[{"name":"order","required":true}]}'
curl -s -X POST $B/workflow/run -d '{"name":"flow","inputs":{"order":"A-1"}}'
curl -s -X POST $B/workflow/edit -d '{"name":"flow","op":"update","step":"<uuid>","retryCount":2,"timeoutSeconds":15}'

# Webhook 2.0：任务创建 requireTimestamp=true；签名头 X-Desire-Timestamp ±300s + "<ts>.<body>"；
# 600s 重放缓存；rotate 默认 graceHours=24；retire 清旧密钥
curl -s -X POST $B/agent/tasks/create -d '{"name":"hook","prompt":"run","hours":24,"minutes":0,"trigger":{"kind":"webhook","requireTimestamp":true,"requireSignature":true}}'
curl -s -X POST $B/agent/tasks/webhook/signing -d '{"name":"hook","action":"rotate","graceHours":24}'
curl -s -X POST $B/agent/tasks/webhook/signing -d '{"name":"hook","action":"retire"}'

# VideoPro：调色烘焙导出 .cube + 批量套 LUT（ids 或 allVideoClips:true；一步 undo）
curl -s -X POST $B/video/edit -d '{"action":"color","op":"exportlut","id":"<clip>","path":"/tmp/grade.cube","dimension":17,"title":"Grade"}'
curl -s -X POST $B/video/edit -d '{"action":"color","op":"applylut","path":"/tmp/grade.cube","allVideoClips":true}'

# ImagePro：批量 EXIF/隐私清理（新目录输出、manifest.json、绝不改源文件；≤200 文件）
curl -s -X POST $B/image/batch-exif -d '{"folder":"/tmp/photos","recursive":true,"clearGPS":true,"artist":"Desire"}'
curl -s -X POST $B/image/batch-exif -d '{"folder":"/tmp/photos","clearAll":true}'

# PDF 视觉对比：visual=true 渲染页像素差异（max 100 页、longEdge 800、boxes 归一化）
curl -s -X POST $B/documents/pdf/compare -d '{"a":"/tmp/a.pdf","b":"/tmp/b.pdf","visual":true}'
```

## v0.9.27 新端点速查

```bash
# 工作流 2.2：extract/openTab/switchTab/closeTab 步骤 + {{variable}} 插值
curl -s -X POST $B/workflow/edit -d '{"name":"flow","op":"insert","index":1,"kind":"extract","selectors":["#order-id"],"variableName":"order","extractMode":"text"}'
curl -s -X POST $B/workflow/edit -d '{"name":"flow","op":"insert","index":2,"kind":"openTab","url":"https://example.com/item/{{order}}","variableName":"detail"}'

# 会话归档浏览/恢复/清空（恢复前写 .archive.json.bak）
curl -s "$B/agent/archive?q=deploy"
curl -s -X POST $B/agent/archive/restore -d '{}'
curl -s -X POST $B/agent/archive/clear -d '{}'

# Webhook HMAC 签名：enable/disable/rotate/set/retire（完整密钥只在成功配置时回显一次）
# 默认兼容旧任务：对原始请求体字节计算 HMAC-SHA256，放 X-Desire-Signature-256: sha256=<hex>。
# 开启 requireTimestamp=true 后：时间戳头 X-Desire-Timestamp（Unix 秒，允许 ±300 秒），
# 签名载荷为 "<timestamp>.<原始请求体>"；缺失/格式错/过期/错误签名统一 401 通用体，
# skip reason 区分 timestamp-missing/timestamp-invalid/timestamp-stale/signature-invalid；
# 同一 (task, timestamp, signature) 在 600 秒内重放返回 401 并记 replay-detected（不触发/不占节流）。
# rotate 默认 graceHours=24（0..168，0 = 旧密钥立即失效）；宽限期内旧密钥仍验签；
# retire 清旧密钥；disable 清当前+旧密钥与时间戳开关；triggers 只给 hint 与到期 epoch。
curl -s -X POST $B/agent/tasks/webhook/signing -d '{"name":"deploy hook","action":"rotate","graceHours":24}'

# 阅读器自定义配色（custom 主题三色）
curl -s -X POST $B/reader/settings -d '{"theme":"custom","customBackground":"#FBF7EE","customText":"#2B2620","customAccent":"#2F6FEB"}'

# 透明画布 + ProRes 4444（Alpha）导出 / 预设
curl -s -X POST $B/video/edit -d '{"action":"canvas","op":"set","background":"transparent"}'
curl -s -X POST $B/video/edit -d '{"action":"export","path":"/tmp/a.mov","preset":"ProRes 4444 (Alpha)"}'

# PPTX legacy 批注：add/delete（原地留 .pptx.bak 或 inPlace:false + output）；GET 读取字段见 /documents/presentation comments
curl -s -X POST $B/documents/pptx/comments -d '{"path":"/tmp/deck.pptx","slide":1,"op":"add","text":"Tighten this slide","author":"Reviewer"}'
curl -s -X POST $B/documents/pptx/comments -d '{"path":"/tmp/deck.pptx","slide":1,"op":"delete","idx":1}'
```

## 表单保护（beforeunload）

```bash
curl -s "$B/beforeunload?index=0"                       # {"pending":true,…}
curl -s -X POST $B/beforeunload/resolve -d '{"leave":false}'   # 留下
curl -s -X POST $B/beforeunload/resolve -d '{"leave":true}'    # 离开
```

## 后台任务与作业链

```bash
curl -s $B/jobs/chains                                   # 每条链：state、stopReason、每一步的 status / jobID、stepArtifacts、resumeFrom
curl -s -X POST $B/jobs/chains/resume -d '{"chainID":"…"}'                      # 从第一个没完成的步骤接着跑
curl -s -X POST $B/jobs/chains/resume -d '{"name":"nightly","patch":{"2":{"format":"pdf"}}}'   # 续跑时改这一步及之后的参数
curl -s -X POST $B/jobs/chains/cancel -d '{"chainID":"…"}'                      # 不再推进；当前步骤是命令作业的一并取消
```

- 续跑只从停住的那一步开始，**已成功的步骤不重跑**。`patch` 的键是 1 起的步号，只能改
  续跑点及之后步骤**已有的**参数（`kind` 因此改不了）；运行中 / 已完成的链拒绝续跑。
- 链记录落在本地（DiskStore `ops.jobs.chains`，不是同步域），留最近 20 条 / 7 天。退出时
  还在跑的链下次启动标成「应用重启导致中断」，同样可续。

## 运行关联 Trace（v0.9.33 W-03）

```bash
curl -s "$B/trace?runID=<uuid>"            # 定时触发记录 → 链/工作流/后台 job → 审批/产物
curl -s "$B/trace?jobID=<uuid>"            # 从作业反查同一 traceID 的上游触发与 retry-of
curl -s "$B/trace?chainID=<uuid>"          # 链 → step-N 作业 → 产物
curl -s "$B/trace?workflowRunID=<uuid>"    # 工作流运行（无上游时以自身为根）
```

- 四个查询参数**恰好给一个合法 UUID**；返回 `ok/traceID/query/roots/nodes/edges/missing/truncated`。
  非法组合或坏 UUID → `code:"invalid-query"`；合法 UUID 无记录 → `code:"not-found"`。
- 只按显式共享 `traceID` 分组及显式边（`started`/`step-N`/`awaiting-approval`/
  `needs-confirmation`/`produced`/`retry-of`）连接；旧记录缺 `traceID` 时以查询对象自身为根，
  沿既有 `startedJobIDs`/`retryOf`/产物/checkpoint/未知恢复回退。缺引用进 `missing` 并生成
  `status:"missing"` 节点；节点上限 64，超出标 `truncated:true`。
- `/jobs`、`/jobs/chains`、`/agent/tasks/runs`、`/workflow/runs` 每行新增可选 `traceID`，
  既有字段不变。Trace 只给安全标题与白名单 refs（`artifactPath`/`source`/`origin`/`trigger`），
  不返回 prompt/context/output/receipt/log/工具参数；实时会话里的工具临时 job 不在关联范围。

## Office 批量转换 manifest / 取消 / 失败项补跑（v0.9.33 W-06）

```bash
# 启动仍走既有 POST /office/batch（返回 jobID）；输出写入 Converted*/manifest.json
curl -s -X POST $B/office/batch/retry -d '{"jobID":"<old uuid>"}'
curl -s "$B/office/batch/manifest?jobID=<uuid>"
curl -s -X POST $B/diag/office-batch/hold -d '{"next":true}'   # DEBUG-only E2E
```

- 每项写入 `Converted*/manifest.json`（`version:1`；覆盖前留 `manifest.json.bak`）：
  `items[{id,sourceRelativePath,outputRelativePath,state,errorCode,attempts,lastAttemptAt}]`；
  `state` = `pending|done|failed|cancelled|skipped`，错误码 `source-missing|read-failed|
  unsupported-format|conversion-failed|write-failed|cancelled|unknown`；源文件只读/不改名，
  失败项删除本次新建目标、成功输出保留。
- `POST /office/batch/retry` 只补 `.failed` 项（`retryOf` 原 job、复制 `traceID`、复用
  manifest `format/recursive`），done 项不重读/不覆盖，新输出走既有 `uniqueFile` 后缀；
  返回 `{ok,jobID,retryOf,retried,kept}`。错误码 `invalid-job` / `not-office-batch` /
  `job-active` / `manifest-missing` / `manifest-invalid` / `no-failed-items`。
- `GET /office/batch/manifest?jobID=` 返回计数 `summary` 与 items（相对路径/状态/错误码/
  尝试数；不返回文件正文）。取消走 `POST /jobs/cancel {"id":"<uuid>"}`（`source ==
  "office-batch"` 分派）：当前项可完成，剩余 pending 标 `cancelled`、保留已完成输出。
- `POST /diag/office-batch/hold` 为 DEBUG-only 门闩（`jobID/release`、`next:true` 预挂下一个
  批量任务、`clear:true` 清空；10s 自动释放）。

## ImagePro 批量修图 manifest / 取消 / 失败项补跑（v0.9.33 I-05）

```bash
# 启动仍走既有 batchEditImages 工具（返回 job id）；输出写入 <folder>/Edited/
curl -s -X POST $B/image/batch-edit/retry -d '{"jobID":"<old uuid>"}'
curl -s "$B/image/batch-edit/manifest?jobID=<uuid>"
curl -s -X POST $B/diag/image-batch-edit/hold -d '{"next":true}'   # DEBUG-only E2E
```

- 每项状态写入 `Edited/manifest.json`（`version:1`；覆盖前留 `manifest.json.bak`）：
  `items[{id,sourceRelativePath,outputRelativePath,state,errorCode,attempts,lastAttemptAt}]`；
  `state` = `pending|done|failed|cancelled|skipped`，错误码 `source-missing|large-image-limit|
  load-failed|cutout-no-subject|cutout-failed|render-failed|write-failed|verify-failed|cancelled|
  unknown`。源文件只读；输出按长边规则回读尺寸/格式，抠图还要求 PNG + alpha；校验失败删除
  本次输出并记 `verify-failed`，已完成输出保留。
- `POST /image/batch-edit/retry` 只重试 `.failed` 项（`retryOf` 原 job、复制 `traceID`、
  复用 manifest 操作），done 项不重读/不覆盖，新输出按唯一命名写入；返回
  `{ok,jobID,retryOf,retried,kept}`。无失败项 `no-failed-items`；活动任务 `job-active`；
  非批量任务 `not-image-batch`；未知/非法 id `invalid-job`；坏/缺 manifest
  `manifest-invalid` / `manifest-missing`。
- `GET /image/batch-edit/manifest?jobID=` 返回计数 `summary` 与 items（相对路径、状态、错误码、
  尝试数；不返回像素/源内容）。取消走 `POST /jobs/cancel {"id":"<uuid>"}`（`source ==
  "image-batch-edit"` 分派）：当前项可完成，剩余 pending 标 `cancelled`、保留已完成输出。
- `POST /diag/image-batch-edit/hold` 为 DEBUG-only 门闩：`{"jobID","release"}` 挂起/释放，
  `{"next":true}` 预挂下一个到达检查点的批量任务，`{"clear":true}` 清空（10s 自动释放）。

## VideoPro 导出诊断与局部重试（v0.9.33 V-04）

```bash
curl -s -X POST $B/video/edit -d '{"action":"export","path":"/tmp/a.mp4","preset":"H.264 1080p"}'
curl -s -X POST $B/video/edit -d '{"action":"export","path":"/tmp/b.mp4","preset":"H.264 1080p","queue":true}'
curl -s -X POST $B/video/edit -d '{"action":"exportqueue","op":"list"}'
curl -s -X POST $B/video/edit -d '{"action":"exportqueue","op":"retry","job":"<old job uuid>"}'
curl -s -X POST $B/video/edit -d '{"action":"exportqueue","op":"cancel","job":"<uuid>"}'
curl -s "$B/video/state"        # exportReport + exportQueue（也保留旧 queue 字符串数组）
curl -s "$B/videopro/diag"     # 同步 exportReport/exportQueue
```

- 统一尝试管线：先在目标目录写隐藏临时文件 `.<dest>.<job>.partial.<ext>` →
  `AVURLAsset` 回读校验（可读/时长/轨道/已知尺寸）→ 目标不存在时原子移入；
  失败/取消只清理本次临时文件，**不覆盖已有目标**。
- 直接导出失败返回 `ok:false` + `code` / `stage` / `guidance` / `retryable` / `error`
  （`output-conflict`/`composition-empty`/`source-unreadable`/`verification-failed`/
  `write-failed`/`setup-failed`/`encoder-unavailable`/`cancelled`/…）。`exportReport`
  记录最近一次直接导出 `state/code/stage/guidance/retryable/verified/destination` 与
  回读 `durationSeconds/hasVideo/hasAudio/videoWidth/videoHeight/fileSize`，不含工程正文。
- 队列项（`exportQueue`/`exportqueue list`）除旧 `job/name/state/path` 外含
  `errorCode/stage/guidance/retryable/attempts/verified/progress/retryOf/retriedBy/issues`。
  `exportqueue op=retry` 只对 failed 且仍有参数负载的项创建**新 job**（`retryOf` 原
  job、复制 `traceID`），同目标/区间串行重跑；已完成/运行中/取消/已重试/无负载返回
  `retry-unavailable`（未知 job `job-not-found`，非法 id `invalid-job`）。队列与重试
  负载只在内存，重启不保留；已成功的段不重跑。
- `POST /diag/video-export/hold {"job":"<uuid>","release":false|true}`（DEBUG-only）：
  在临时文件写完、校验/落盘前挂起该导出（10s 自动释放），用于确定性取消/清理测试。

## 数据存储（书签/阅读列表/搜索历史/快拨/站点设置/元素屏蔽）

```bash
curl -s -X POST $B/bookmarks/add -d '{"title":"X","url":"https://a.b"}'
curl -s -X POST $B/site-settings/zoom -d '{"host":"example.com","zoom":1.5}'
curl -s -X POST $B/elements/add -d '{"selector":"nav","pattern":"example.com"}'
curl -s "$B/site-settings?host=example.com"
```

## 工作流（录制 / 回放 / 步骤编辑）

```bash
curl -s $B/workflow/list                                         # 每条带 stepDetails（id/kind/selectors/value/url/note/sensitive）
curl -s -X POST $B/workflow/start -d '{}'                        # 在选中标签上开始录制
curl -s -X POST $B/workflow/stop -d '{"name":"login flow"}'      # 停止并保存
curl -s -X POST $B/workflow/run -d '{"name":"login flow"}'       # 回放（敏感值用 values 映射，stepId → 值）
curl -s -X POST $B/workflow/edit -d '{"name":"login flow","op":"update","step":"<uuid>","value":"new"}'   # 改值 / 选择器 / URL / 备注 / 敏感
curl -s -X POST $B/workflow/edit -d '{"name":"login flow","op":"move","from":2,"to":0}'                   # 移动
curl -s -X POST $B/workflow/edit -d '{"name":"login flow","op":"delete","step":"<uuid>"}'                 # 删除（至少留一步）
curl -s -X POST $B/workflow/edit -d '{"name":"login flow","op":"insert","index":0,"kind":"navigate","url":"https://example.com/"}'   # insert/replace/update 支持 navigate/waitFor/key/assert/openTab/switchTab/closeTab/extract 与 variableName/extractMode/extractAttribute
```

## 弹窗（v0.9.21 ①-1）

```bash
curl -s $B/settings/popup-block                                  # 「拦截无用户手势的弹窗」设置现值（默认关）
curl -s -X POST $B/settings/popup-block -d '{"enabled":true}'     # 开 / 关；对开着的标签立即生效
curl -s "$B/popups/blocked?index=0"                              # 本页被拦的次数 + 当前 host 上的策略（blocked / siteRule / siteBlocked / gesturelessAllowed）
curl -s -X POST $B/popups/allow -d '{"host":"example.com"}'      # 本站始终允许（站点规则 allow，压过设置；不用刷新）
```

## 演示文稿导出（v0.9.22 ⑦-2）

```bash
curl -s -X POST $B/documents/presentation/export-pdf \
  -d '{"path":"/tmp/deck.pptx","output":"/tmp/deck.pdf"}'          # 查看器版式 + 图片 → PDF
curl -s -X POST $B/documents/presentation/export-pdf \
  -d '{"path":"/tmp/deck.pptx","output":"/tmp/deck.html","format":"html"}'  # 自包含 HTML
```

跳过隐藏页；图片按 data URI 内嵌（单张 ≤8MB，最多 40 张）；输出已存在则拒绝。

## 页面编辑账本（v0.9.22 ③-1）

```bash
curl -s "$B/page/edits?index=0"                                  # 本标签页的编辑批次摘要（值打码：只有选择器/类型/URL/时间/restorable）
curl -s "$B/page/edits/stack?index=0"                            # {"undo":N,"redo":M}——两本 journal 合并
curl -s -X POST $B/page/edits/undo -d '{"index":0,"steps":1}'    # 撤销（同 /page/undo-edit；跨导航可用）
curl -s -X POST $B/page/edits/redo -d '{"index":0,"steps":1}'    # 重做 / 导航后重新应用（当前值仍等于 before 才写）
curl -s -X POST $B/page/edits/clear -d '{"index":0}'             # 清空账本与两本 journal
```

账本按**标签页内存**保留（跨导航、关标签即清、不落盘）；导航提交后宿主把同 URL
（scheme+host+path，忽略 query）的批次灌回页面世界。页面已变化时 undo/redo 会如实
返回 `conflicts`，不猜值。敏感字段（密码/支付/OTP）永不记录。

## UI 验证（免屏幕录制权限）

```bash
curl -s -X POST $B/panel -d '{"name":"downloads","show":true}'
curl -s "$B/panel/snapshot?name=downloads"        # 进程内渲染 PNG → ~/desire_panel.png
curl -s "$B/panel/snapshot?name=sitecontrols&popupBlocks=3"   # 锁弹层的站点控制中心；popupBlocks > 0 时带「已拦截 N 个弹窗 · 本站始终允许」一行
curl -s "$B/panel/snapshot?name=sitecontrols&pageEditCount=2"  # v0.9.22：pageEditCount > 0 时带「本页编辑 N 步 · 撤销 · 重做」一行
curl -s -X POST $B/panel -d '{"name":"jobs","show":true}'   # 打开作业面板（工具栏的 sheet；只能开，关闭在界面里）
```

## v0.9.34 新增/扩展

```bash
# B-05 同步失败分类与逐域重试（/sync/status 逐域新增 failure 对象；lastConflictResolutionError）
curl -s $B/sync/status
curl -s -X POST $B/sync/retry -d '{"domain":"bookmarks"}'

# F-04 DPP Studio 只读校验与目标预览（零页面写；highlight 默认 false）
curl -s -X POST $B/dpp/studio/validate -d '{"name":"demo","hosts":["example.com"],"protocol":{"views":{}}}'
curl -s -X POST $B/dpp/studio/preview  -d '{"name":"demo","hosts":["example.com"],"protocol":{"views":{}}}'

# A-03/A-04 上下文/压缩/归档/成本实时状态 + 预算内恢复
curl -s $B/agent/context
curl -s $B/agent/archive
curl -s -X POST $B/agent/archive/restore -d '{}'
curl -s -X POST $B/agent/archive/restore -d '{"mode":"all","allowOverBudget":true}'

# W-05 研究简报证据/时间/回读（/research/briefs/state 新增 evidence；列表含 coverage/readback）
curl -s "$B/research/briefs/state?id=<uuid>"

# V-01 VideoPro 导出等价抽帧+响度对照（默认对比最近成功导出；显式 destination 可对旧文件）
curl -s -X POST $B/video/edit -d '{"action":"parity","maxMeanAbsDiff":6,"maxAudioDeltaDB":1}'
curl -s -X POST $B/video/edit -d '{"action":"parity","destination":"/tmp/old.mp4","times":[0.5,1.0]}'

# O-06 白板 .board 导入（new|replace|append）+ 多格式导出（html/markdown/pdf/board；comments=1）
curl -s -X POST $B/whiteboard -d '{"action":"import","mode":"append","spec":{"title":"t","blocks":[]}}'
curl -s -X POST $B/whiteboard/export -d '{"format":"html","comments":true,"dir":"/tmp/out"}'
curl -s -X POST $B/whiteboard/export -d '{"format":"markdown","comments":true,"dir":"/tmp/out"}'
curl -s -X POST $B/whiteboard/export -d '{"format":"pdf","comments":true,"dir":"/tmp/out"}'
curl -s -X POST $B/whiteboard/export -d '{"format":"board","dir":"/tmp/out"}'
```

快照：`syncfailures`、`dppstudiovalidation`、`dppstudiopreview`、`researchbriefevidence`、
`contextcompaction`、`archiverestore`、`imageobjectmatrix`、`videoparity`。

## 注意事项

- 窗口级命令（`/command`）遵循 key-window 语义：app 必须处于激活状态。
- `/command closeTab` 在多标签时会弹确认框（用户设置）并阻塞桥直至
  有人点击——自动化请改用专用的 `POST /close-tab`（无确认框）。
- `/command restoreArchivedSession` 会弹文件选择框，同样仅限有人在场的
  场景使用。
- 服务器默认只绑 127.0.0.1；对外暴露务必加 `--automation-token`。
- DiskStore 落盘为 500ms 防抖异步写；断言前留出时间。结束开发实例走桥的
  `POST /app/quit`，不要按应用名发 AppleScript（会同时命中用户开着的正式版），也不要 `kill -9`。


## 运营账号会话与发布预演（增补）

- `GET /promotion/accounts/sessions`：本机绑定列表，含containerAvailable，verification始终表示配置尚未核身份；不返回Cookie/密码。
- `POST /promotion/accounts/session`：`op:bind|open|verify|unbind, accountID`。bind需composerURL、identitySelector、expectedIdentity，可选identityAttribute；系统创建专用容器。open可传同origin的url，返回tabID/index，后台打开；unbind保留Cookie，不删除容器。绑定不跨设备同步。
- `POST /promotion/publish/prepare`：`id:<postID>, accountID`必需，可选同origin composerURL。只在该账号隔离会话核可见登录身份、按启用适配器opsComposer（否则标compatibility）填充并回读，返回identityVerified/adapterMode/tabID/code；不执行Publish，不修改帖子为published。身份/字段/回读不符拒绝成功；identityVerified仅是本次DOM规则匹配，不等于官方平台认证或公开发布证据。
- Agent工具`promotionAccountSession`提供list/open/prepare与publication-plan/publication-status/publication-reconcile（详见下文）；模型不能改绑定/身份规则。旧prepare调用需补accountID，不回退活动窗口身份。详见`OPERATIONS-ACCOUNT-SYSTEM.md`及`OPERATIONS-SYSTEM-PLAN.md`。


### 运营发布审阅与回执（OPS-2）

`GET /promotion/publications`：本机不可变发布尝试，含state/publicationVerified/contentHash/ledgerStatus及对象ID；ok不是公开成功。新尝试含可选submittedAt（Unix秒/submittedAtISO）；旧journal无该字段可正常解码。

`POST /promotion/publication`：
- `op=plan, postID, accountID, categoryID`：仅Discourse新主题，生成五分钟内有效的冻结审阅，不发请求；
- `op=reconcile, attemptID, candidatePostID?`：只读核对unknown/审核中对象，不重发；
- `op=approve-fixture, attemptID, reviewedHash`：只允许封闭实例和loopback目标，供全自动测试。真实动作只能通过本地审阅UI批准，不是模型工具或通用远程审批接口。
- 若被本机发布节奏护栏拦截，失败响应额外含`code`（`cadence-*`）与`cadence`预览（同GET预览结构）；审批前策略变严时尝试置`invalidated`、写盘、零页面打开、零POST；创建被拦不追加尝试、不落盘。

`GET /promotion/cadence?accountID=<uuid>`：运营发布节奏护栏本地预览（v0.9.41 P-13）。返回`{ok,accountID,configured,configUnreadable,allowed,code?,policy?:{maxPer24Hours,maxPer7Days,minIntervalMinutes,updatedAt?},usage:{used24h,used7d,remaining24h?,remaining7d?,lastSubmittedAt?,lastSubmittedAtISO?,nextAllowedAt?,nextAllowedAtISO?,nextAllowedInSeconds?,blockedBy:[...]}}`。滚动窗口按`(now-24h,now]`与`(now-7d,now]`；仅`submitting/pendingModeration/outcomeUnknown/verified`计数，未知/审核中保守占用；旧尝试无`submittedAt`回退`updatedAt/createdAt`；未来时间归一到`now`。`blockedBy`稳定顺序：`cadence-daily-limit`→`cadence-weekly-limit`→`cadence-interval`；`cadence-config-unreadable`为损坏配置 fail-closed。缺失accountID返回`account-id-required`，未知账号`account-not-found`。不返回帖子正文/标题或平台信息；只是本机护栏，不是平台限流。

`POST /promotion/cadence`：`{action:"set"|"clear"|"reset-config", accountID?, maxPer24Hours?, maxPer7Days?, minIntervalMinutes?, confirm?}`。`set`范围：24h 1–50、7d 1–200且≥24h、间隔0–1440分钟；成功返回预览+`ok:true`并写本地文件`storage/promotion.cadence.local.json`（不进同步域）；`clear`移除本账号策略；`reset-config`必须`confirm:true`，用于重写损坏配置为空。所有失败统一`{ok:false,code,error:"Error: <code>",message}`；错误码：`invalid-input`、`account-id-required`、`account-not-found`、`invalid-cadence-policy`（附`reason`）、`confirm-required`、`write-failed`、`cadence-config-unreadable`、`cadence-daily-limit`、`cadence-weekly-limit`、`cadence-interval`。策略文件损坏时除`reset-config`（及显式`set`修复）外所有发布入口 fail-closed。

详见`OPERATIONS-PUBLICATION-PIPELINE.md`；状态verified要求独立帖子回读和匿名主题可见性，不接受手工published标记作为证据。

### Agent运营查询与只读协调（OPS-3）

`promotionAccountSession`的`publication-status`和`publication-reconcile`必须提供accountID与attemptID，拒绝跨账号attempt；后者可带candidatePostID。前者返回当前进程本地账本，后者执行既有GET回读后返回账本；JSON用observation=local-journal标明来源，bindingCurrent/accountActive与历史publicationVerified分别呈现。两者不批准、不重发；无bind/approve/submit操作。详见[Agent验证](OPERATIONS-AGENT-VALIDATION.md)。


### 账号只读身份观测（OPS-4）

`POST /promotion/accounts/session`的`op=verify, accountID`使用账号专用容器打开并关闭临时后台标签。成功返回ok=true与observation：accountID/bindingHash/origin/checkedAt（Unix秒）/identityMatched/source/stableID?/code；失败ok=false及Error前缀诊断，不回退旧成功。所有平台核用户配置的唯一可见身份；Discourse再固定GET会话current用户并返回正整数ID。其他平台仅DOM来源，没有stableID。Agent工具promotionAccountSession的verify返回相同观测（失败为Error文本）；结果不含Cookie/完整接口响应，不批准发布，不持久化。绑定列表verification仍为not-checked。详见[OPS-4报告](OPERATIONS-IDENTITY-VALIDATION.md)。


### 运营账号管理

`POST /promotion/accounts/manage`支持list/save/active/unbind/remove；新建拒绝同领域/平台/handle重复，编辑按id并必须传list回执中的revision（Unix秒），资料字段整体替换，清空url/note受支持。停用保留会话Cookie但轮换绑定revision，使旧审阅与观测失效；改领域/平台/handle解绑，删除保留Cookie和发布回执。`GET /panel/snapshot?name=operationsaccounts`离屏展示管理面板。完整参数及边界见[账号管理](OPERATIONS-ACCOUNT-MANAGEMENT.md)。


### 账号接入引导

会话路由新增op=setup，action=status/save/open/verify；状态返回code/canUseSavedBinding/bindingHash/accountRevision，非status动作必须传expectedBindingHash与expectedAccountRevision。预览表单未保存/版本冲突时禁止打开或核验旧绑定；verify失败ok=false。同路由bind兼容可选版本围栏，等价配置保存保留原摘要。operationsaccounts离屏快照的tab可传账号UUID以预览三步接入表单。详见[账号接入契约](OPERATIONS-ACCOUNT-SETUP.md)。


### 多平台编辑器草稿预演

prepare回执新增bodyEditor。启用的DPP opsComposer可用context.opsBodyEditor=native|codemirror5及opsTitleRequired=true|false声明编辑器和标题要求；CM5必须是真实例wrapper，禁用包不授予访问权。填入后等待150ms重核目标、字段、身份与本地绑定，native排除CM5/CM6/Monaco内部输入；不证明服务器autosave或公开发布。详见[三平台接入报告](OPERATIONS-OTHER-PLATFORMS.md)与未验证现场模板。

## v0.9.35 运营与创作新增面（速查）

```bash
B=http://127.0.0.1:8799
# P-06 内容就绪预检（只读，零写入/零网络）
curl -s -X POST $B/promotion/readiness -d '{"postID":"<uuid>","channelSlug":"x","checkAssets":true}'
curl -s -X POST $B/promotion/readiness -d '{"title":"…","body":"…","platform":"X","evidenceRefs":["https://…"]}'
# B-07 战役素材来源清单（仅本地文件；manifest + .bak；不抓远程 URL）
curl -s "$B/promotion/campaign/assets?campaignID=<uuid>"
curl -s -X POST $B/promotion/campaign/asset -d '{"campaignID":"<uuid>","sourcePath":"/tmp/a.png","sourceURL":"https://example.com/a.png","channelSlugs":["x"]}'
# P-03 互动上下文/回复证据（fill:true 只填不发；replied 只是本地标记，永不 platformVerified）
curl -s $B/promotion/state                          # interactions 含 contextAssessment/replyEvidence
curl -s -X POST $B/promotion/interaction/reply -d '{"id":"<uuid>","fill":true,"accountID":"<uuid>","reply":"…"}'
curl -s -X POST $B/promotion/interaction/reply -d '{"id":"<uuid>","status":"replied","evidenceKind":"manual"}'
# F-05 Studio 动作计划/本地 fill-only 试跑
curl -s -X POST $B/dpp/studio/action-plan -d '{"protocol":{…},"hosts":["example.com"],"host":"example.com","pageURL":"https://example.com/…","targets":{"#title":"visible"},"action":"opsCompose"}'
curl -s -X POST $B/dpp/studio/action-trial -d '{"protocol":{…},"hosts":["example.com"],"action":"opsCompose"}'
# W-08 每日运营循环（确定性、无模型）
curl -s -X POST $B/promotion/competitor/source -d '{"action":"add","name":"Pricing","url":"https://example.com/pricing"}'
curl -s $B/promotion/loop
curl -s -X POST $B/promotion/loop/run -d '{"force":false}'
curl -s -X POST $B/promotion/review -d '{"kind":"operationsLoop","action":"schedule"}'
# V-07 渠道多画幅导出包 + 封面 + manifest
curl -s -X POST $B/video/edit -d '{"action":"channelExport","directory":"/tmp/out","channels":["x","xiaohongshu"],"covers":true,"height":360}'
# I-04 大图内存预算估算（只读，不分配像素、不改阈值）
curl -s -X POST $B/image/memory-estimate -d '{"width":8000,"height":6000,"layers":3,"bitsPerComponent":16,"masks":1,"hasSelection":true}'
# O-08 分页证据字段（Markdown PDF / 白板 PDF）
curl -s -X POST $B/diag/office-markdown -d '{"path":"/tmp/a.md","output":"/tmp/a.pdf","format":"pdf"}'   # pagination/pages/avoidedSplits/splitCount
curl -s -X POST $B/whiteboard/export -d '{"format":"pdf","dir":"/tmp/out"}'                                # 同上 + fallbackReason/complete/warnings
```

## v0.9.36 新增面（速查）

```bash
B=http://127.0.0.1:8799
# P-07 指标来源/观测窗口与 CSV 导入/覆盖（不伪造缺失值）
curl -s -X POST $B/promotion/metrics -d '{"idOrURL":"<uuid|url>","views":320,"likes":12,"sourceKind":"manual","observedAt":"2026-12-17","windowStart":"2026-12-10","windowEnd":"2026-12-16"}'
curl -s -X POST $B/promotion/metrics/import -d '{"text":"url,views,likes,date,source kind,window start,window end\nhttps://…,320,12,2026-12-17,csv,2026-12-10,2026-12-16","apply":false}'
curl -s "$B/promotion/metrics/coverage?periodDays=30"
# B-06 扩展能力矩阵/评估（只读）
curl -s $B/extensions/capabilities
curl -s -X POST $B/extensions/capabilities/check -d '{"manifest":{"permissions":["tabs","nativeMessaging"],"host_permissions":["https://example.com/*"]}}'
# A-06 技能契约体检（只读，不返回正文）
curl -s "$B/skills/contracts?name=<skill>"
# F-07 Studio 受控本地执行（用户确认 + 一次性票据）
curl -s -X POST $B/dpp/studio/action-prepare -d '{"protocol":{…},"hosts":["example.com"],"action":"opsRefresh"}'
curl -s -X POST $B/dpp/studio/action-approve -d '{"protocol":{…},"hosts":["example.com"],"action":"opsRefresh","planHash":"<hash>","confirm":true}'
curl -s -X POST $B/dpp/studio/action-execute -d '{"ticketID":"<uuid>"}'
# W-04 待跑队列接管（DEBUG/封闭实例）
curl -s -X POST $B/resident/queue/debug -d '{"action":"status"}'
# V-08 渠道交付伴随文件
curl -s -X POST $B/video/edit -d '{"action":"channelExport","directory":"/tmp/out","channels":["x"],"covers":false,"subtitles":{"format":"srt","tracks":"all"},"chapters":true}'
# I-07 .desimage 预检/链接源收集（只写新包）
curl -s -X POST $B/image/project/audit -d '{"path":"/tmp/demo.desimage"}'
curl -s -X POST $B/image/project/collect -d '{"path":"/tmp/demo.desimage","output":"/tmp/packed.desimage","acceptChanged":false}'
# O-09 办公打开前预检（只读）
curl -s -X POST $B/documents/preflight -d '{"path":"/tmp/report.docx"}'
```

**v0.9.36 边界速记**：`P-07` 的 `nil` 表示未测而非 0，跨来源/窗口返回 `notComparable`；`B-06` 旧包 `permissions=nil` 保持 legacy 标记并放行，新建包未声明/仅可选/范围越界/不支持返回结构化码；`A-06` 只诊断不改技能，`useSkill` 追加最多 6 条 warning 码；`F-07` 仅 `effects=local` 且非 danger 的 `fill/select/click` 可一票一次执行，票据 120s 仅内存，目标变化/失败也消费，回执无值，outbound/persist/danger 仍只给计划；`W-04` 只有 `outcome.jobID != nil` 才移除队列，running 不自动接管；`V-08` sidecar 缺失/无内容为 skipped 不阻断，旧 manifest 缺 `sidecars` 可解；`I-07 collect` 不改源工程/源文件；`O-09` 不改文件且不返回正文。

## v0.9.37 新增面（速查）

```bash
B=http://127.0.0.1:8799
# P-09 运营周报冻结与可交付证据包（本地、不可变）
curl -s -X POST $B/promotion/reports/freeze -d '{"periodDays":7,"includeMarkdown":true}'
curl -s $B/promotion/reports
curl -s "$B/promotion/reports/detail?id=<uuid>"
curl -s -X POST $B/promotion/reports/export -d '{"id":"<uuid>","directory":"/tmp/out"}'
curl -s -X POST $B/promotion/reports/delete -d '{"id":"<uuid>"}'
# v0.9.38 P-10：独立只读核验已导出的交付包（目录直接含 manifest.json）
curl -s -X POST $B/promotion/reports/verify-pack -d '{"directory":"/tmp/out/PromotionReport-…"}'
# P-08 竞品变化历史（本地、不同步）
curl -s -X POST $B/promotion/competitor/check -d '{"id":"<uuid>"}'
curl -s "$B/promotion/competitor/history?sourceID=<uuid>"
# B-08 扩展可选权限显式授予/撤销
curl -s -X POST $B/extensions/optional-permissions -d '{"id":"<uuid>","action":"grant","permission":"storage"}'
curl -s -X POST $B/extensions/optional-permissions -d '{"id":"<uuid>","action":"revoke","permission":"storage"}'
curl -s -X POST $B/extensions/capabilities/check -d '{"permissions":["tabs"],"optionalPermissions":["storage"],"grantedPermissions":["storage"]}'
# A-08 技能包导入只读预览 / 确认安装 / 恢复上一版导入备份
curl -s -X POST $B/skills/import/preview -d '{"path":"/tmp/example.skill"}'
curl -s -X POST $B/skills/import -d '{"path":"/tmp/example.skill","confirmReplace":false,"allowWarnings":false}'
curl -s -X POST $B/skills/import/restore-last -d '{"name":"my-skill"}'
# F-08 Studio 本地执行回执历史（脱敏、不存值）
curl -s "$B/dpp/studio/executions?limit=20"
curl -s -X POST $B/dpp/studio/executions/clear -d '{"confirm":true}'
# W-09 待跑队列可见/取消/满队列拒绝
curl -s $B/resident/queue
curl -s -X POST $B/resident/queue/cancel -d '{"id":"<uuid>"}'
curl -s -X POST $B/resident/queue/clear -d '{}'
# V-09 渠道交付包只读校验（deep 默认 true）
curl -s -X POST $B/video/channel-export/verify -d '{"directory":"/tmp/ChannelExports/demo-20261218-100000","deep":true}'
# I-08 .desimage 从备份恢复（需 confirm；保留 .corrupt-*）
curl -s -X POST $B/image/project/recover -d '{"path":"/tmp/demo.desimage","confirm":true}'
# O-10 PDF 只读兼容预检
curl -s -X POST $B/documents/pdf/preflight -d '{"path":"/tmp/report.pdf"}'
```

**v0.9.37 边界速记**：P-09 快照/导出仅本地文件、不进入同步，重复导出不覆盖；P-08 历史仅本机、尽量截断摘录、不返回整页快照；B-08 只允许显式授予 manifest `optional_permissions` 中受支持 API，不实现 `chrome.permissions.request`，legacy 包保持兼容；A-08 预览只读，同名需 `confirmReplace`，warning 需 `allowWarnings`，先备份完整旧技能；F-08 永不持久化 fill/select 值，URL 去 query/userinfo，未知 ticket 不写历史；W-09 满队列返回 `queue-full` 不丢弃最旧，running/活跃 claim 不可取消，队列桥/快照不回显 prompt；V-09/O-10 只读、不修改文件；I-08 保存失败回滚旧目标，恢复需显式 `confirm=true`。

## v0.9.38 新增面（速查）

```bash
# B-09 下载完整性基线核验（只读文件；无 hash 基线时可显式记录）
curl -s -X POST $B/downloads/verify -d '{"id":"<uuid>","recordBaseline":false}'
# A-09 技能整树历史：目录技能（含 companion 文件）每步快照、diff 含文件变更、恢复替换整目录
curl -s "$B/skills/versions?name=my-skill"
curl -s "$B/skills/versions/diff?name=my-skill&id=tree-…"
curl -s -X POST $B/skills/versions/restore -d '{"name":"my-skill","id":"tree-…"}'
# F-09 Studio 回执脱敏审核包（≤50 条；永不包含 fill/select 值）
curl -s -X POST $B/dpp/studio/executions/export -d '{"directory":"/tmp/out"}'
# W-10 待跑队列暂停/恢复（暂停保留条目、不停止运行中；取消唤醒等待者）
curl -s -X POST $B/resident/queue/pause -d '{"paused":true}'
curl -s $B/resident/queue
# V-10 VideoPro 工程收集包（.dtlpack：manifest.json/project.dtl/files）
curl -s -X POST $B/video/project/pack -d '{"output":"/tmp/demo.dtlpack"}'
curl -s -X POST $B/video/project/pack/verify -d '{"directory":"/tmp/demo.dtlpack","deep":true}'
curl -s -X POST $B/video/project/pack/open -d '{"directory":"/tmp/demo.dtlpack"}'
# I-09 ImagePro 多代备份历史（隐藏 .<name>.history，最多 3 份；指定恢复先 confirm）
curl -s -X POST $B/image/project/backups -d '{"path":"/tmp/demo.desimage"}'
curl -s -X POST $B/image/project/recover -d '{"path":"/tmp/demo.desimage","backupID":"backup-…","confirm":true}'
```

**v0.9.38 边界速记**：P-10 独立只读核验已导出 pack，不改文件；B-09 校验/记录基线不改下载文件，仅在无 hash 基线时允许显式记录，旧 `HistoryItem` 无 `sha256` 兼容；A-09 目录技能使用 `tree-history`（manifest+files/，≤200 文件/4MB 单文件/16MB/10 版，恢复先备份当前树），旧 `.md` 历史保持可读且恢复只写 `SKILL.md`；F-09 审核包固定 `receipts.json`+`receipts.md`+`manifest.json`，白名单键构造、`platformVerified=false`、不覆盖已有目录；W-10 `paused` 持久化在本机偏好，暂停不影响运行中作业/不删队列，取消条目会让等待者返回 `queue-cancelled`；V-10 `.dtlpack` 只写新目录、内容寻址存素材/LUT，源缺失阻断，open 映射到包内文件且不改包；I-09 固定 `.bak` 语义保留，旧 `.bak` 轮换进 `.<name>.history`（最多 3 份），指定恢复需 `confirm=true`，当前目标进 `.bak`、选中历史条目保留；O-11 的 DOCX revisions/comment/reply/delete 与 PPTX crop-image/comments-delete 桥端点同样支持 `expectedSha256`（过期返回 `source-changed`），UI 侧 `DocxRevisionPanel`/`PPTXCropSheet`/`PresentationViewerView` 删除批注统一接 `OfficeSourceSnapshot` + `OfficeSourceConflictSheet`（重载/另存副本/取消）。

## v0.9.39 新增面（速查）

```bash
B=http://127.0.0.1:8799
# P-11 运营账号身份观测历史（只读时间线；清理需 confirm）
curl -s "$B/promotion/accounts/identity-history?account=<uuid>&limit=50"
curl -s -X POST $B/promotion/accounts/identity-history/clear -d '{"account":"<uuid>","confirm":true}'
# B-10 已完成下载重新定位并继承基线
curl -s -X POST $B/downloads/relink -d '{"id":"<uuid>","path":"/Users/me/Downloads/moved.zip"}'
# A-10 模型服务档案迁移包
curl -s -X POST $B/ai/profiles/export -d '{"path":"/tmp/model-profiles.json"}'
curl -s -X POST $B/ai/profiles/import/preview -d '{"path":"/tmp/model-profiles.json"}'
curl -s -X POST $B/ai/profiles/import/apply -d '{"path":"/tmp/model-profiles.json","conflictPolicy":"rename"}'
# F-10 DPP 适配包历史快照与回滚
curl -s "$B/dpp/adapters/history?name=demo"
curl -s -X POST $B/dpp/adapters/history/restore -d '{"name":"demo","id":"backup-…","confirm":true}'
# W-11 待跑队列手动排序
curl -s -X POST $B/resident/queue/reorder -d '{"id":"<uuid>","direction":"top"}'
# V-11 VideoPro 缺失素材批量重链
curl -s -X POST $B/video/project/relink/preview -d '{"folder":"/Volumes/Backup/ProjectMedia"}'
curl -s -X POST $B/video/project/relink/apply -d '{"mappings":[{"id":"<uuid>","newPath":"/Volumes/Backup/ProjectMedia/a.mp4"}]}'
# I-10 ImagePro 备份历史清理/另存
curl -s -X POST $B/image/project/backups/delete -d '{"path":"/tmp/demo.desimage","backupID":"backup-…","confirm":true}'
curl -s -X POST $B/image/project/backups/clear-invalid -d '{"path":"/tmp/demo.desimage","confirm":true}'
curl -s -X POST $B/image/project/backups/export -d '{"path":"/tmp/demo.desimage","backupID":"backup-…","output":"/tmp/copy.desimage"}'
# O-12 办公文档多代备份历史与恢复
curl -s -X POST $B/documents/backups -d '{"path":"/tmp/report.docx"}'
curl -s -X POST $B/documents/backups/restore -d '{"path":"/tmp/report.docx","id":"backup-…","confirm":true}'
```

**v0.9.39 边界速记**：P-11 历史只在本机、只收显式 verify 的脱敏元数据（不存 cookie/HTML/密钥、不参与授权），每账号 20 条/全局 200 条、300s 去重，删账号一并清理；B-10 只处理 completed 且文件缺失的下载，目标校验/有 hash 时流式 SHA-256 不符零修改，只更新历史引用不移动文件；A-10 迁移包不含 API Key/Keychain 引用/敏感请求头，导入只追加新档案（rename/skip）不改 active、不覆盖已有档案；F-10 覆盖前快照失败阻止替换，历史最多 8 份，回滚需 `confirm=true` 且校验 manifest/hash/decode/name/pin，先存 pre-restore 快照并默认禁用，删除适配器清历史；W-11 仅无 claim 的可取消条目可重排，重写 0..N-1 priority 持久化，运行/占用拒绝，等待者按队列顺序唤醒；V-11 仅同名匹配（跳过隐藏/符号链接，depth≤4/≤3000 文件），唯一匹配才自动选，预览只读，apply 全量校验失败零修改，保留 source id/顺序与片段时间/效果并一次 undo，不改素材；I-10 只允许操作历史目录，delete/clear 需 `confirm=true`，export 只读复制并校验、不碰当前/.bak；O-12 仅 `.docx/.pptx/.xlsx` 轮换历史（最多 3 份，`.bak` 永远上一版），restore 需 `confirm=true`、先 zip 校验/快照当前/临时副本原子替换并保留选中条目，写失败 rollback，JSON/CSV/TSV 保持旧 `.bak` 行为。快照：`operationsidentityhistory`、`downloadrelink`、`modelprofileimport`、`dppadapterhistory`、`residentqueueorder`、`videorelink`、`imageprojecthistorymanage`、`officebackuphistory`。


## v0.9.40 新增面（速查）

```bash
B=http://127.0.0.1:8799
# P-12 运营日历冲突预检与批量改期（只改草稿；应用需 confirm）
curl -s "$B/promotion/calendar/conflicts"
curl -s -X POST $B/promotion/calendar/reschedule/preview -d '{"postIDs":["<uuid>"],"maxShiftDays":14}'
curl -s -X POST $B/promotion/calendar/reschedule/apply -d '{"proposals":[{"postID":"<uuid>","plannedFor":"2026-12-22"}],"confirm":true}'
# B-11 下载库批量重链与失效记录清理
curl -s -X POST $B/downloads/library/preview -d '{"folder":"/Users/me/Backup"}'
curl -s -X POST $B/downloads/library/apply -d '{"mappings":[{"id":"<uuid>","path":"/Users/me/Backup/a.zip"}]}'
curl -s -X POST $B/downloads/library/clear-missing -d '{"confirm":true}'
# A-11 MCP 工具清单基线与变更审查
curl -s "$B/mcp/inventory?server=demo"
curl -s -X POST $B/mcp/inventory/accept -d '{"server":"demo","confirm":true}'
# F-11 DPP 适配包历史差异（只读）
curl -s "$B/dpp/adapters/history/diff?name=demo&id=backup-…&base=current"
# W-12 定时任务运行历史导出与保留清理
curl -s -X POST $B/agent/tasks/runs/export -d '{"path":"/tmp/runs.json","name":"nightly","includeContent":false}'
curl -s -X POST $B/agent/tasks/runs/cleanup/preview -d '{"olderThanDays":90,"keepLatestPerTask":1}'
curl -s -X POST $B/agent/tasks/runs/cleanup -d '{"olderThanDays":90,"keepLatestPerTask":1,"confirm":true}'
# V-12 VideoPro 工程 LUT 体检、重链与清除
curl -s "$B/video/project/luts/health"
curl -s -X POST $B/video/project/luts/relink/preview -d '{"folder":"/Volumes/Backup/LUTs"}'
curl -s -X POST $B/video/project/luts/relink/apply -d '{"mappings":[{"fromPath":"/missing/look.cube","newPath":"/Volumes/Backup/LUTs/look.cube"}]}'
curl -s -X POST $B/video/project/luts/clear -d '{"paths":["/missing/look.cube"],"confirm":true}'
# I-11 ImagePro 统一预设迁移包
curl -s -X POST $B/image/presets/export -d '{"path":"/tmp/presets.json"}'
curl -s -X POST $B/image/presets/import/preview -d '{"path":"/tmp/presets.json","conflictPolicy":"rename"}'
curl -s -X POST $B/image/presets/import/apply -d '{"path":"/tmp/presets.json","conflictPolicy":"replace","confirm":true,"expectedSHA256":"<packHash>"}'
# O-13 Office 备份历史清理/另存
curl -s -X POST $B/documents/backups/delete -d '{"path":"/tmp/report.docx","id":"backup-…","confirm":true}'
curl -s -X POST $B/documents/backups/clear-invalid -d '{"path":"/tmp/report.docx","confirm":true}'
curl -s -X POST $B/documents/backups/export -d '{"path":"/tmp/report.docx","id":"backup-…","output":"/tmp/report-old.docx"}'
```

**v0.9.40 边界速记**：P-12 只读冲突报告（≤200 条）与改期预览零写入，apply 需 `confirm:true` 且只改草稿 `plannedFor/updatedAt`，剩余冲突零容忍整批拒绝，不发布不改状态；B-11 扫描限 4 层/3000 文件且只处理 completed 非无痕缺失行，apply 全量复核失败零修改、只更新历史引用，clear 需 `confirm:true` 且绝不删文件；A-11 只存工具名/schema/描述摘要/注解风险（不存原文/密钥），首次连接建基线、连接失败不覆盖，accept 需 `confirm:true` 只推进基线不改工具启用/审批；F-11 只读 diff 忽略时间戳、sourceURL 仅 changed 布尔，每区 50/总 200 截断，不执行/不恢复；W-12 清理只删终态且 `finishedAt` 非空记录并保留每任务最新 N 条，`remainingCount`/`protectedCount` 按全部 runs 统计，导出默认仅元数据、可选内容脱敏截断 4000 字符、默认不覆盖；V-12 只读体检/预览，apply 仅非 ok 引用全量校验后受管复制并一次 undo，clear 需 `confirm:true` 只清非 ok 引用，源文件不删改；I-11 包 ≤1MB/≤300 条且只含四类预设值，默认 `rename`，`replace` 需 `confirm:true` 且保留 ID，`expectedSHA256` 防止预览后变化，默认拒覆盖；O-13 仅 `.docx/.pptx/.xlsx`，输出不能是当前文件/`.bak`/历史目录且须同扩展名，默认 `output-exists` 仅 `overwrite:true` 替换，delete/clear-invalid 需 `confirm:true`，临时文件失败清理。快照：`promotioncalendarconflicts`、`downloadlibrary`、`mcptoolinventory`、`dppadapterhistorydiff`、`taskrunarchive`、`videoluthealth`、`imagepresetpack`。


## v0.9.41 Web App manifest 更新检查与回滚（B-12）

```bash
# 无 Cookie 检查安装的 Web App manifest，返回字段差异/风险/10 分钟计划
curl -s -X POST "$B/webapps/manifest/check" -d '{"id":"<uuid>"}'
# 确认应用更新（把旧 manifest/图标存入本地 3 代历史）
curl -s -X POST "$B/webapps/manifest/apply" -d '{"id":"<uuid>","planID":"<plan>","confirm":true}'
# 查看历史并确认恢复（恢复前自动存 pre-restore）
curl -s "$B/webapps/manifest/history?id=<uuid>"
curl -s -X POST "$B/webapps/manifest/restore" -d '{"id":"<uuid>","entryID":"<entry>","confirm":true}'
```

**2026-12-23 Web Apps 整理**：`POST /webapps/edit {id,name?,url?|startURL?}` 修改显示名/起始 URL（校验 http(s)、重复 URL 拒绝 `duplicate-url`、缺 app `webapp-not-found`；换源或越过 manifest scope 清缓存 manifest/图标/历史并保留 id/登录数据/启动器），`POST /webapps/reorder {ids:[uuid]}` 持久化悬浮球手动顺序（`manualOrder`，`GET /webapps` 按该顺序返回并带可选 `manualOrder`）；错误统一 `{ok:false,code,error}`。

**v0.9.41 B-12 边界速记**：`GET /webapps` 新增可选 `hasManifestHistory`；`check` 只读且仅用无 Cookie ephemeral（优先同源已保存 manifest URL，否则页面 HTML 发现；5s/1MB），不写 app/图标；计划仅内存 10 分钟，新检查替换旧计划；`diff` 稳定顺序 `name→startURL→scope→display→themeColor→backgroundColor→icon`，`startURL/scope/display` 标 `breaking`（UI 二次确认）；`apply/restore` 均需 `confirm:true`，apply 校验 app+图标摘要 `baseSnapshot`（变化 `plan-stale`），更新前把旧 manifest/图标写 `StorageRoot/WebApps/manifest-history/<appID>/`（最多 3 条，原子写+.bak），新图标失败保留旧图标并 warning `icon-kept-old`/`icon-fetch-failed`；只改 manifest 字段/图标，保留 id/shareSession/独立 data store/窗口位置/启动器；新 scope 不含 `lastURL` 时清空恢复点；恢复先存 `pre-restore`；删除 app 清历史目录与图标；历史/桥不返回图标二进制/页面 HTML。错误统一 `{ok:false, code, error:"Error: <code>"}`：`webapp-not-found`、`manifest-unavailable`、`check-in-progress`、`plan-not-found`、`plan-expired`、`plan-stale`、`confirm-required`、`history-write-failed`、`write-failed`、`invalid-history`、`restore-failed`、`invalid-input`。快照：`webappmanifestupdate`。


**v0.9.41 会话 JSON 导出/导入 v2（A-12）**：`GET /agent/conversations/json` 输出 `format:"desire-conversation/2"`：`messages` 仅 live，`archivedMessages` 为压缩归档（与 live 去重），`compactedUsage` 为压缩用量账本（空则省略）；仍不导出 Cookie/密钥。`POST /agent/conversations/import` 同时接受 v1（全部按 live）与 v2；v2 总条数 `messages + archivedMessages ≤ 5000`、字节 ≤20MB、live 至少 1 条；导入统一重映射 live+archive 的消息/工具调用/引用/候选 id，将 archivedMessages 写入新会话伴生归档 `conversation-<newUUID>.archive.json`（先校验再写），`compactedUsage` 按文件显式值恢复（不伪造），再保存会话并切过去；归档写失败返回错误且不产生新会话/残留归档；`messages` 仍只有 live。旧 v1 缺字段照常解码；未来格式/坏 JSON/坏账本均拒绝。


**v0.9.41 DPP 选择器健康证据（F-12）**：`GET /dpp/adapters/selector-health?name=<adapter>&limit=`（name 可选；不传返回每个已安装适配器最新摘要，按名称排序）返回 `{ok, entries:[{id,adapterName,fingerprint,capturedAt,capturedAtISO,pageHost,pageState,hostMatched,pathMatched,protocolValid,counts:{visible,hidden,ambiguous,missing,invalid},targets:[{path,role,selector,state,count,visibleCount,errorCode?}],truncated,fresh,stale}], staleCount, invalidCount, loadWarning}`；`fresh=snapshot.fingerprint==当前已安装适配器指纹`，未知 name 返回 `adapter-not-found`。只在显式 Studio/桥预览、适配器已安装且输入指纹完全一致时记录；每适配器最多 10 条、30 天、单文件 ≤256KB；绝不保存页面文本/表单值/URL query/rect/错误原文；替换/恢复/删除适配器清空该适配器证据。`POST /dpp/adapters/selector-health/clear` `{name,confirm:true}` 缺 confirm `confirm-required`；返回 `cleared`；不删适配器/其历史；写盘失败 `write-failed`；配置损坏 `loadWarning="corrupt-selector-health"` 只告警不阻断预览（成功预览重写干净文件）。快照：`dppselectorhealth`。

**v0.9.41 待跑队列去重/来源上限（W-13）**：`/resident/queue` 响应新增 `perSourceCap:5`、`sourceCounts`，行可选 `sourceKey`/`dedupeKey`；`/resident/queue/simulate` entries 可选 `sourceKey`/`dedupeKey`（≤128、非空 trim、禁控制字符，非法 `invalid-input`）。`decide` 顺序：pending 同 dedupeKey → `duplicate-queued`（返回 `existingID`，不改已有）；全局 50 → `queue-full`；同 sourceKey pending ≥5 → `source-queue-limit`；仅 pending 计数，取消/出队后可重入；旧 Entry JSON 缺键解码 nil 并保持旧行为；`BackgroundAgentRunner.run` 对 scheduled/event/background 默认生成本地 `sourceKey` 与 SHA-256 `rq-…` 去重键（不存 prompt 明文），interactive 默认无键；错误统一 `Error: <code>` 且响应不回显 prompt。快照：`residentqueuededupe`。

**v0.9.41 VideoPro 工程保存校验/备份历史（V-13）**：`POST /video/edit save` 新增可选 `allowReplaceCorrupt?:bool`，成功返回 `{ok,path,bytes,sha256,backup?,history?,warnings}`，失败 `{ok:false,code,error:"Error: <code>",message}`；编码回读→临时文件校验→旧 `.bak` 轮入隐藏 `. <name>.history/`（最多 3 代）→旧目标写 `.bak`→原子替换→替换后回读/失败回滚；目标损坏默认 `target-corrupt` 零写，`allowReplaceCorrupt=true` 保留旧损坏字节为 `.bak` 并 warning `previous-target-corrupt`；仅 `.dtl`，拒绝目录/符号链接/缺父目录。`POST /video/project/backups` `{target}` 只读列出 `bak` 与历史（`kind/id/savedAt/bytes/sha256/valid/reason/errorCode?`）；`POST /video/project/backups/restore` `{target,entryID:"bak"|<id>,confirm:true}` 缺 confirm `confirm-required`、缺备份 `backup-not-found`、坏备份 `invalid-backup`，成功先存 `pre-restore` 历史、验证恢复目标、加载匹配的打开编辑器并清草稿；源媒体不触碰。快照：`videoprojectbackups`。

**v0.9.41 ImagePro 链接源批量重链（I-12）**：`POST /image/project/sources/relink/preview` `{folder, session?, file?}` 扫描文件夹（≤4 层/≤3000 文件/跳过隐藏与符号链接/允许 png/jpg/jpeg/tif/tiff/webp/bmp/gif）并按同名+尺寸+哈希分类返回 `{ok,planID,createdAt,expiresAt,folder,rows:[{layerID,layerName,fileName,currentStatus,state,candidates:[{path,relativePath,width,height,sha256,bytes}],messageCode?}],truncated}`（最多 200 行/每行 8 候选；不返回图像字节；plan 10 分钟过期）；错误 `invalid-input`、`editor-not-open`、`folder-not-found`、`not-directory`。`POST /image/project/sources/relink/apply` `{planID,mappings:[{layerID,path}],acceptChanged?,session?,file?}` 仅接受预览候选，重读文件校验哈希/尺寸/可读性（变更 `candidate-changed`）；`changed` 需 `acceptChanged=true` 否则 `changed-not-accepted`；`ambiguous/missing/invalid` 不批量应用；文本/形状/嵌入层拒绝 `unsupported-layer`；全量校验后一次文档历史更新（一步 undo），只改图层来源/像素，保留变换/效果/蒙版，不改源文件。错误统一 `{ok:false,code,error:"Error: <code>"}`。快照：`imagesourcerelink`。

**v0.9.41 办公文档属性预览与脱敏（O-14）**：只支持 `.docx/.pptx/.xlsx`（旧格式/加密/OLE `encrypted-or-legacy-format`，其它 `unsupported-type`）。`POST /documents/metadata/inspect` `{path}` 只读返回 `{ok,path,kind,readOnly,sizeBytes,entryCount,fields:[{key,label,present,valuePreview}],customProperties:[{name,valueLength}],hasPersonalMetadata,warnings}`；标准字段可显示 ≤120 字符预览，自定义属性只返回名称/长度不返回值；不返回正文；不写盘；坏 XML 标 `malformed-*` warning。`POST /documents/metadata/sanitize` `{path,output,overwrite?,keepTitle?,keepSubject?}` 生成新文件（不能等于源/`.bak`/隐藏历史目录、同扩展名、父目录存在；已存在无 overwrite `output-exists`）：清除 core 个人/追踪字段、app Company/Manager/HyperlinkBase/Template、移除 `docProps/custom.xml` 与 rels/Content_Types 对应项，保留 title/subject（按选项）、正文/批注/修订/宏但不保留签名有效性（warnings `macros-preserved`/`signature-invalidated`）；临时解压重打包 + `unzip -t` + 临时副本回读校验后原子移入输出；失败清理临时文件，源文件不改。错误 `invalid-input/not-found/unsupported-type/encrypted-or-legacy-format/invalid-package/metadata-too-large/invalid-output/output-exists/write-failed/verification-failed`。快照：`officemetadata`。

## v0.9.42 新增面（速查）

**运营发布审计包（P-14）**：`GET /promotion/publications/audit/preview?from=&to=&accountID=` 只读返回 `{ok,periodStart,periodEnd,entryCount,summary,redaction:"no-body-no-title-no-secrets"}`（默认最近 30 天，区间 ≤366 天；无条目 `no-attempts`，反转/超长 `invalid-period`；任何响应不含 title/body/cookie/header/key）；`POST /promotion/publications/audit/export` `{directory,from?,to?,accountID?}` 在 `directory` 下创建新的 `PublicationAudit-<UTC>/`（`audit.json`/`audit.md`/`manifest.json`，schema `promotion-publication-audit/1`、manifest schema `promotion-publication-audit-pack/1`、最多 100 条；临时目录写→回读校验→原子改名，不覆盖既有目录 `output-exists`）；`POST /promotion/publications/audit/verify` `{path}` 只读校验目录/三文件/字节/哈希/entriesSHA256/排序/forbidden keys，额外文件只 warning `extra-files`。快照：`promotionpublicationaudit`。

**过滤订阅更新历史与回滚（B-13）**：`GET /filters/history?id=` 返回当前 raw 统计与历史元数据（最多 3 项/列表，仅统计/sha256/原因/时间，无规则全文）；`GET /filters/history/diff?id=&entryID=` 只读返回规则多集差异摘要与有界样例（`addedRules/removedRules/unchangedRules/sampleAdded/sampleRemoved/truncated`）；`POST /filters/history/restore` `{id,entryID,confirm:true}` 先临时 probe 编译，再取消进行中更新并保存当前 raw 为 `before-rollback`，写回旧 raw 并以 canonical 标识符编译/安装（失败保持旧列表，`confirm-required`/`invalid-history`/`compile-failed`/`history-write-failed`/`write-failed`/`rollback-failed`）；`POST /filters/history/clear` `{id,confirm:true}` 只删历史目录、保留活动列表/raw/编译结果。更新写新 raw 前自动捕获旧 raw 为 `update` 快照（同 sha 去重，每列表最多 3 代）。快照：`filterlisthistory`。

**模型档案健康检查（A-13）**：`GET /ai/profiles/health` 只读返回 `{ok,results:[{profileID,name,host,model,format,hasKey,active,fallback,bypass,fingerprint,category,stale,httpStatus?,latencyMs?,checkedAt?,checkedAtISO?}],summary,checking,loadWarning?}`（未检查 `unchecked`；指纹包含非密钥配置与 header 名，不含 key/header 值/响应正文，配置变更后旧结果 `stale:true`）；`POST /ai/profiles/health/check` `{profileIDs?:[uuid],timeoutSeconds?:1-30(默认8)}` 显式并发≤3 检查最多 32 个档案；无 key → `missing-key` 且不发请求，非法 endpoint/model → `invalid-config`，HTTP 200 流首行 `ok`、401/403 `unauthorized`、404 `not-found`、429 `rate-limited`、5xx `server-error`、其它非 200 `http-error`、超时 `timeout`、连接失败 `network-error`；结果写 `StorageRoot/model-health.json`（≤128KB/64 条，损坏告警 `corrupt-model-health`）；未知 ID `profile-not-found`，空列表/未配置 `profiles-empty`，并发 `check-in-progress`，持久化失败 `write-failed`；不修改 profile/active/fallback/bypass/Keychain。快照：`modelprofilehealth`。

**DPP 适配器健康回归与审核包（F-13）**：`GET /dpp/adapters/selector-health/diff?name=&baseline=&current=` 只读对比两份脱敏健康快照（按 target path；`appeared/disappeared/regressed/improved/changed`、`newMissing/newInvalid/newAmbiguous/recovered/visibleDelta`、`fingerprintChanged`，最多 200 行）；缺 baseline `no-baseline`、未知适配器/快照 `adapter-not-found`/`snapshot-not-found`；`POST /dpp/adapters/checkup/export` `{name,directory,baselineID?,currentID?}` 新建 `DPPAdapterCheckup-<name>-<UTC>/`（`adapter.json`/`checkup.json`/`checkup.md`/`manifest.json`，schema `dpp-adapter-checkup/1`、pack schema `dpp-adapter-checkup-pack/1`；适配器 sourceURL/loginURL 去查询凭据，health ≤10，包上限 4MB；冲突 `output-exists`、超限 `checkup-too-large`）；`POST /dpp/adapters/checkup/verify` `{path}` 只读校验文件/字节/哈希/schema/计数/forbidden keys；不安装/执行/修改 adapter/health。快照：`dppadaptercheckup`。

**待跑队列来源级暂停与按来源取消（W-14）**：`GET /resident/queue` 增加 `pausedSources`（排序），每行可含 `sourcePaused`；`POST /resident/queue/source/pause` `{sourceKey,paused:bool}` 规范化来源键并写入隔离偏好 `jobs.residentQueuePausedSources`（≤64，超限 `too-many-paused-sources`）；来源暂停时新入队返回 `source-paused`（零写），已排队该来源等待者保留不启动且不阻塞其它来源，运行中任务继续；`POST /resident/queue/source/cancel` `{sourceKey,confirm:true}` 按来源批量取消可取消项（缺 confirm `confirm-required`），跳过运行中/活跃 claim 并在回执 `removed/skippedRunning/skippedActive/remainingForSource` 报数；暂停集合重启保留。快照：`residentqueuesource`。

**混音方案跨项目迁移（V-14）**：`POST /video/project/mix/export` `{path,snapshotIDs?,session?,file?}` 导出新的 JSON 包（`schema:"desire-video-mix/1"`，≤1MB；只含方案名与轨道名/类型/顺序/静音/独奏/增益，绝不含媒体路径/片段/轨道 UUID）；`POST /video/project/mix/import/preview` `{path,session?,file?}` 只读返回内存计划 `planID/expiresAt(10min)/packSHA256/snapshots[{name,status,conflictExistingID?,tracks:[{state:matched-name|matched-index|ambiguous|unmatched,proposedTrackID?}]}]/targetTracks`；`POST /video/project/mix/import/apply` `{planID,selectedIndices?,mappings?,policy?:rename|skip|replace,confirmReplace?,session?,file?}` 一次 `VideoEditorStore.commit`（一步 undo），不修改当前混音；replace 缺 confirm `confirm-required`；映射缺失/类型冲突/项目轨道变动/过期分别 `mapping-required`/`mapping-conflict`/`plan-stale`/`plan-expired`；最多 12 方案 `too-many-snapshots`。快照：`videomixpack`。

**`.desimage` 工程整理副本（I-13）**：`POST /image/project/compact/preview` `{path}` 只读返回 `{ok,path,layerCount,expectedCount,keptCount,orphanFiles:[{path,bytes}](≤200),orphanCount,orphanBytes,totalBytes,alreadyCompact,truncated}`；任何包内符号链接 `symlink-rejected`，缺期望文件 `missing-files`，>5000 文件或 >2GB `too-large`；`POST /image/project/compact/apply` `{path,output,overwrite?:bool}` 仅复制 `manifest.json` 与期望图层/蒙版到临时目录，逐文件 sha256 回读并复用 exact 包校验（manifest/期望集合/图像可解码），验证后原子安装；输出 `.desimage` 不能等于/位于源内/隐藏/历史/缺父目录/符号链接，已有目录无 overwrite `output-exists`、overwrite 采用备份交换失败恢复；源包字节与 mtime 不变。快照：`imageprojectcompact`。

**Office 批注/修订/宏清理副本（O-15）**：`POST /documents/cleanup/preview` `{path}` 只读返回 `{ok,kind,commentCount,modernCommentCount,revisionCount,complexRevisionCount,macroParts,hasSignatures,capabilities:{removeComments,removeRevisions,removeMacros},warnings}`；`POST /documents/cleanup/apply` `{path,output,removeComments?,revisionsMode?:accept|reject,removeMacros?,overwrite?:bool}` 生成同扩展名新文件（临时解压/重打包/`unzip -t`/二次解包逐文件哈希与语义回读，未改部件字节保持不变；源文件不改；输出守卫复用 OfficeMetadata）；DOCX 批注清理移除 commentRange/Reference 与 comments/commentsExtended/commentsIds/people 部件、rels、Content_Types；简单修订 accept/reject，复杂/嵌套修订保留并计 `revisionsSkipped` + warning `complex-revisions-kept`；PPTX 旧式批注清理、现代 threaded 批注请求 removeComments 拒绝 `unsupported-modern-comments`（仅 removeMacros 可执行），不支持修订；XLSX 仅 removeMacros；宏清理移除固定白名单 vbaProject/vbaData 部件、其 rels、文档 rels 中 vbaProject 关系与 Overrides；签名存在时 warning `signature-invalidated`。快照：`officecleanup`。

## v0.9.43 新增面（速查）

**运营帖文案修订历史（P-15）**：`GET /promotion/post/revisions?id=<uuid>&limit?` 返回最新在前编辑字段快照摘要（id/capturedAt/reason/title/bodyBytes/contentHash/current，无 status/URL/metrics）；`GET /promotion/post/revisions/detail?id=&revisionID=` 返回当期编辑字段、diff（changedFields/bodyCharDelta/evidence 增减）与 `restoreAllowed`；`POST /promotion/post/revisions/restore` `{id,revisionID,confirm:true}` 仅恢复 title/body/plannedFor/variantLabel/evidenceRefs（保留 status/url/publishedAt/metrics/metricHistory/goalID/campaignID/createdAt；当前版本先存 `before-restore`，已发布 `published-read-only`，缺 confirm `confirm-required`，未知/跨帖条目 `revision-not-found`/`invalid-revision`，超限/写失败 `body-too-large`/`write-failed`/`restore-failed`）；`POST /promotion/post/revisions/clear` `{id,confirm:true}` 只删该帖本地历史；历史文件 `promotion.postRevisions` 非同步，每帖 ≤10/全局 ≤200，正文 ≤256KB（超过跳过捕获不阻塞编辑），`removePost` 清该帖历史；快照：`promotionpostrevisions`。

**扩展更新前快照与回滚（B-14）**：`GET /plugins/history?id=<uuid>` 返回元数据（id/valid/capturedAt/reason/name/version/packageHash/resourcesBytes/resourceFileCount，无代码/资源原文）；`GET /plugins/history/diff?id=&entryID=` 返回版本/权限/主机/可选权限/代码/popup/background/资源计数 diff；`POST /plugins/history/restore` `{id,entryID,confirm:true}` 恢复旧配置+资源，保留当前 `id/createdAt/isEnabled/pinned`（保留当前启用态）与 `ExtensionCapabilityCore.sanitizeGranted` 重过滤授权，当前态先存 `before-restore`，资源临时写/备份/失败回滚，成功后 `PluginStore.update` 刷新内容脚本/DNR；`POST /plugins/history/clear` `{id,confirm:true}`；快照写入 `StorageRoot/plugin-history/<pluginID>/<entryID>/{meta.json,plugin.json,resources/}`（每插件 3 版/单版 50MB/全局 120 条 256MB，路径/符号链接/大小守卫；`MSExInstaller` 两路更新/手改保存前捕获，捕获失败 `history-write-failed` 中止覆盖；移除插件清历史）；错误 `invalid-input/invalid-id/plugin-not-found/history-not-found/invalid-history/resources-too-large/history-write-failed/confirm-required/restore-failed/write-failed`；快照：`pluginhistory`。

**审批历史审计包（A-14）**：`GET /approvals/history/audit/preview?from?&to?&tool?&decisionClass?&source?&host?` 只读返回过滤后计数/汇总（`decisionClass=allowed|denied|held|other`，`source` 白名单归一，不输出原始 decision/hook 文本/工具参数/结果）；`POST /approvals/history/audit/export` `{directory,from?,to?,tool?,decisionClass?,source?,host?}` 在 directory 下新建 `ApprovalAudit-<UTC>/`（`audit.json`/`audit.md`/`manifest.json`，schema `approval-history-audit/1`、manifest `...-pack/1`，最多 200 条/默认 30 天/跨度 ≤366 天；临时写→回读 verify→原子改名，不覆盖 `output-exists`，无匹配 `no-history`）；`POST /approvals/history/audit/verify` `{path}` 只读校验三文件/字节/SHA/entriesSHA/count/schema/forbidden keys（额外文件仅 warning `extra-files`）；不改审批历史/规则/审批状态；错误 `invalid-input/invalid-period/no-history/output-exists/write-failed/verification-failed/invalid-manifest/unsupported-schema/missing-file/bytes-mismatch/sha-mismatch/entries-sha-mismatch/count-mismatch/forbidden-field/invalid-json`；快照：`approvalhistoryaudit`。

**DPP Studio 校验修复建议（F-14）**：`POST /dpp/studio/repair/suggest`（同 `/dpp/studio/validate` 入参）只读返回 `suggestions:[{id,diagnosticCode?,path,severity,kind:auto-fix|manual,title,detail,action,autoFixable}]`，仅对 name 首尾空白/hosts 去空白空项/pathPrefixes 补前导 `/`·去空白·去空项给安全 autoFix，其余均为 manual；`POST /dpp/studio/repair/apply` 加 `suggestionID` 返回 patched `draft{name,hosts,pathPrefixes}` + 重新校验 `report`，不写 Store/不保存/不安装/不执行页面动作；错误 `invalid-input/suggestion-not-found/not-auto-fixable/apply-failed`；快照：`dppstudiorepair`。

**定时任务配置历史（W-15）**：`GET /agent/tasks/config-history?id=<uuid>&limit?` 返回配置快照摘要（无 prompt 全文/webhook 密钥）；`GET /agent/tasks/config-history/detail?id=&entryID=` 返回 diff 摘要/prompt 字符差；`POST /agent/tasks/config-history/restore` `{id,entryID,confirm:true}` 恢复配置（保留运行态字段/ID/createdAt/当前 webhook token/signing/previous 密钥；先校验名称冲突 `name-conflict` 与依赖/链图 `invalid-graph`；缺密钥 warning；当前配置先存 `before-restore` 并刷新触发中心）；`POST /agent/tasks/config-history/clear` `{id,confirm:true}`；本地 `agent.taskConfigHistory` 每任务 5 版/全局 200/prompt ≤64KB（超限跳过捕获不阻塞保存），快照排除运行态与 webhook 密钥，删除任务清理历史；错误 `invalid-input/task-not-found/revision-not-found/invalid-revision/confirm-required/name-conflict/invalid-graph/prompt-too-large/history-write-failed/restore-failed`；快照：`taskconfighistory`。

**VideoPro 代理缓存清理（V-15）**：`POST /video/proxies/cleanup/preview` `{policy?:{maxBytes?,maxAgeDays?,removeOrphans?,removeStale?}}` 只读返回计划（scannedBytes/reclaimBytes/projectedBytes/items[{proxyPath,sourcePath?,bytes,reason:stale|orphan|over-age|over-budget,lastModifiedAt}]/protectedCount/skippedSymlinks/warnings/truncated；预算 64MB–64GB 默认 2GB、maxAgeDays 0/1–365 默认 30；只扫 `VideoProProxies` 普通文件，不跟随符号链接，保护打开编辑器源代理与生成中代理）；`POST /video/proxies/cleanup/apply` 同上 + `confirm:true` 重算新鲜计划后逐项删除（失败项 `failed:[{path,code}]` 保留 manifest，成功更新 manifest/states 并通知 `.videoProProxyChanged`，不触碰源媒体/工程/导出）；错误 `invalid-policy/invalid-path/scan-failed/confirm-required/apply-busy/delete-failed`；快照：`videoproxycleanup`。

**ImagePro 自定义模板（I-14）**：`GET /image/templates` 返回自定义模板摘要/数量（`builtinCount`）；`POST /image/templates/save` `{name,width,height,backgroundHex?,starterLayers?:[object],id?}` 校验并保存（≤50 模板/≤12 起始层/单边 ≤32768/≤250MP/名称 ≤80/仅 text/shape/adjust 规格）；`POST /image/templates/delete` `{id}`；`POST /image/templates/apply` `{id}` 在当前会话新建文档并应用（复用 `makeNewDocument`+现有层 API+`LargeImageGuard`，取消返回 `cancelled`）；`POST /image/templates/export` `{path,ids?,overwrite?}` 写 `desire-image-templates/1` JSON 包（≤1MB，无位图/路径）；`POST /image/templates/import/preview` `{path,conflictPolicy?:rename|skip|replace}` 只读冲突计划；`POST /image/templates/import/apply` `{path,conflictPolicy?,confirmReplace?,expectedPackHash?}` 全量校验后一次写 Store（replace 保留 existing id/createdAt 且需 confirm），不碰文档/工程；错误 `invalid-input/invalid-template/invalid-name/canvas-too-large/too-many-templates/too-many-layers/unsupported-schema/file-too-large/invalid-pack/no-templates/output-exists/confirm-required/pack-changed/write-failed`；本地存储键 `image.documentTemplates`；快照：`imagetemplatelibrary`。

**PDF 清理副本（O-16）**：`POST /documents/pdf/cleanup/preview` `{path}` 只读返回页/批注/Widget/字段/附件计数、metadata 键名与值总字节（不返回文本/值/附件名/批注内容）；`POST /documents/pdf/cleanup/apply` `{path,output,removeMetadata?,removeAnnotations?,removeFormFields?,removeAttachments?,removeOutline?,overwrite?}` 生成新 `.pdf`（默认参数见规划稿；临时写→重新打开回读验证→raw 哨兵检查→原子移入；源文件不改；输出已存在无 overwrite `output-exists`，overwrite 备份替换失败恢复；加密/锁定/坏 PDF/非 PDF/symlink/同路径/扫描超限拒绝）；错误 `invalid-input/not-found/not-pdf/invalid-pdf/encrypted-input/locked-input/source-equals-output/output-exists/scan-limited/write-failed/verify-failed`；快照：`pdfcleanup`。

## API 调试面板（新模块）

`Features/APIDebug`（独立全屏内置页 `desire://apidebug`，工具箱条目 `desire://tools/apidebug` 会重定向；Postman/Apifox 风格）：本地 Collections / History / Environments 经 `AppPrefs` 持久化（`apiDebug.*` 键，不可见密钥不在 `GET /api-debug/state` 的 request 摘要回显）。请求支持 HTTP / SSE / WebSocket，环境变量 `{{baseUrl}}` 等与内置 `{{$timestamp}}`、`{{$isoTimestamp}}`、`{{$guid}}` 在发送前解析；`Authorization`/Cookie 等敏感头在 AI 解读上下文中脱敏。

- `GET /api-debug/state`：当前草稿请求摘要（含 assertions 数组，旧数据为空）、HTTP 响应（status/headers/body/isBinary/truncated/sizeBytes/durationMs，可带 timing）、工作区 `tabs`（id/title/method/protocol/url/dirty/isSending/isStreaming/requestSection/responseSection/savedID?/status?）与 `activeTabID`（多标签草稿持久化键 `apiDebug.workspace`，旧快照缺键兼容）、SSE/WS `streamItems`（kind/text/timestamp）、isSending/isStreaming/streamConnected/error、saved/history/environments 摘要与 activeEnvironmentID。
- `POST /api-debug/request`：设置草稿（protocol/http|sse|websocket、method、url、headers、bodyMode/body/formFields、authType/authToken/...、timeoutSeconds、可选 assertions[{target,name,comparison,expected,enabled?}]）。
- `POST /api-debug/send`：执行 HTTP 草稿并等待结果（解析变量/鉴权/表单，记录 history；404 等仍返回 ok:true + status；校验失败/网络错误 ok:false + code:request-failed）。仅 HTTP 草稿可调用；response 可带可选 `timing{totalMs,dnsMs?,connectMs?,tlsMs?,ttfbMs?,downloadMs?}`（URLSession 事务指标，用于时间线）。
- UI（2026-12-23 重做；含工作区持久化、⌘⇧K Quick Open、Collapsible JSON 预览、Copy cURL 菜单）：多请求标签会话（每标签独立草稿/响应/流状态）、文件夹分组集合、环境快捷编辑、参数/标头/正文/认证/断言标签、响应正文美化/原始/预览树/标头/Cookie/时间线/断言结果，代码片段、AI 快捷解读与流式消息面板；`POST /api-debug/save` 支持可选 `folder` 写入集合分组（旧数据缺键仍为空），`POST /api-debug/request` 可携带 `assertions` 数组（可选，旧草稿无此字段默认为空）。
- `POST /api-debug/sse/start` / `POST /api-debug/ws/connect` / `POST /api-debug/ws/send {message}` / `POST /api-debug/stop`：SSE 事件流与 WebSocket 收发（协议不匹配 `wrong-protocol`，WS 未连接 `not-connected`）；SSE 以原始字节行保留空行分隔、支持 CRLF/多行 data/id/retry；事件与收发进入 state.streamItems。
- `POST /api-debug/save {name?,folder?}`、`POST /api-debug/saved/delete {id}`、`POST /api-debug/history/clear`：Collections/History 操作（folder 用于分组，旧数据缺键不分组）；`POST /api-debug/environment {name,variables}` 创建/更新并激活变量环境。
- `POST /api-debug/ai/generate {prompt}`：调用当前 Agent 模型把自然语言/cURL 生成请求草稿（返回 request JSON）；`POST /api-debug/ai/explain`：解读当前请求/响应/流（输出文本）；无模型或解析失败返回 `code:ai-failed`。

## v0.9.44 新增面（速查）

**运营回复模板库（P-16）**：`GET /promotion/reply-templates` 返回自定义模板与只读内置模板摘要（不含账号密钥/日志）；`GET /promotion/reply-templates/detail?id=`、`GET /promotion/reply-templates/history?id=` 返回模板/版本元数据（每模板保留 5 版、全局 200）；`POST /promotion/reply-templates/save` `{id?,name,body,kind?,channel?}` 校验名称 1–60 不分大小写唯一、正文 1–4000、最多 40 条，编辑前捕获旧版本并做内容 hash 去重；`POST /promotion/reply-templates/render` `{id?,body?,context?}` 预览占位符 `{{author}}/{{topic}}/{{platform}}/{{account}}/{{channel}}`（超长截断、未知占位符保留并警告）不自动发送；`POST /promotion/reply-templates/restore` `{id,versionID,confirm:true}` 先保存 `before-restore` 并保留 id/createdAt；`POST /promotion/reply-templates/delete` 删除模板并清历史，`POST /promotion/reply-templates/clear-history` `{id,confirm:true}` 仅清历史。本地键 `promotion.replyTemplates`/`promotion.replyTemplateHistory`（坏 JSON 回退空库 + `loadWarning`，不覆盖旧字节）；错误 `invalid-input/name-conflict/template-not-found/template-limit/body-too-large/placeholder-too-many/history-empty/history-not-found/confirm-required/restore-failed/write-failed`；快照：`promotionreplytemplates`。

**过滤订阅规则清洗（B-15）**：`POST /filters/cleanup/preview` `{id?|text?|path?,options?}` 只读分类/清洗本地列表 raw、本地文件或内联文本（≤5MB/≤200k 行，选项 removeComments/removeBlank/removeDuplicates/dropUnsupported/dropCosmetic/normalizeWhitespace 默认全开），返回 planID/统计/丢弃样本（≤100，不含原文预览）/清洗结果预览，零写不联网；`POST /filters/cleanup/apply` `{planID,outputPath?,overwrite?,saveAsCustomList?:{name?},confirm:true}` 原子写新 `.txt`（临时写→回读验证→改名，已存在需 overwrite 且 `.bak` 备份/失败回滚）和/或通过 `FilterListStore.importCustomList` 新建停用自定义列表，原列表/历史不变；`POST /filters/cleanup/clear-plan` `{planID}` 丢弃内存计划；错误 `invalid-input/input-too-large/output-too-large/empty-input/no-rules-kept/unsupported-encoding/write-failed/output-exists/verification-failed/compile-failed/stale-preview/plan-not-found/confirm-required`；快照：`filterlistcleanup`。

**技能使用效果报告（A-15）**：`GET /skills/effect-report` 只读聚合本地 usage（每技能 count/observedSamples/successes/failures/successRate?/health/recentFailureStreak/lastUsedAt/topTools≤8；样本 <5 时 successRate 为 null，永不返回 triggers/原始用户文本/lastUsedConversationId）；`POST /skills/effect-report/export` `{directory,overwrite?}` 新建 `SkillEffectReport-<UTC>/` 写 `report.json`/`report.md`/`manifest.json`（schema `skill-effect-report/1` 与 `skill-effect-report-pack/1`，≤1MB，不覆盖既有目录，只读 usage/技能）；`POST /skills/effect-report/verify` `{path}` 只读校验 manifest/schema/字节/SHA/计数/forbidden 字段与额外文件警告；错误 `no-skills/invalid-input/output-exists/write-failed/verify-failed/invalid-manifest/unsupported-schema/missing-file/bytes-mismatch/sha-mismatch/count-mismatch/forbidden-field/invalid-json`；快照：`skilleffectreport`。

**DPP Studio 失败选择器候选（F-15）**：`POST /dpp/studio/selector-candidates` `{role?,hint?:missing|ambiguous|invalid|hidden}` 只读扫描当前活动标签页顶层 document（元素上限 2000），仅用 `data-testid/id/name/aria-label/role/type` 属性生成至多 12 条唯一可见候选（评分 data-testid 100>稳定 id 90>name 75>aria-label 65>role+type 50；不读 value/文本/HTML/query/COOKIE、不写 DOM/不滚动/不执行动作）；无候选返回 `{ok:true,candidates:[],reason:"no-stable-candidates"}`；错误 `no-tab/unsupported-page/loading/invalid-input/preview-failed/no-stable-candidates`；Studio UI `Suggest Selectors` 仅 Copy/Use 写草稿选择器；快照：`dppselectorcandidates`。

**工作流配置版本历史（W-16）**：`GET /workflows/config-history?id=<uuid>&limit?` 返回配置快照元数据（id/capturedAt/reason/hash/name/host/startURL/stepCount，每工作流 5 版/全局 200/单快照 ≤256KB，不含 webhook token/secretRef/previousSecretExpiresAt、运行记录、录制与敏感值）；`GET /workflows/config-history/detail?id=&entryID=` 返回 diff；`POST /workflows/config-history/restore` `{id,entryID,confirm:true}` 校验名称冲突/步骤/输入/webhook，保留 id/createdAt 与当前 webhook 密钥，先存 `before-restore`，预检失败禁用 webhook 并警告，失败回滚内存/历史/磁盘；`POST /workflows/config-history/clear` `{id,confirm:true}` 仅清该工作流历史，删除工作流自动清历史；本地 DiskStore 文件 `agent.workflowConfigHistory`（schema 1，坏文件回退空 + `loadWarning`）；错误 `invalid-input/workflow-not-found/snapshot-not-found/invalid-snapshot/confirm-required/name-conflict/invalid-steps/invalid-inputs/invalid-webhook/webhook-preflight-failed/snapshot-too-large/history-write-failed/restore-failed`；快照：`workflowconfighistory`。

**VideoPro 导出预设包（V-16）**：`POST /video/export-presets/pack/export` `{directory}` 新建 `VideoPresetPack-<UTC>/` 写 `presets.json`+`manifest.json`（schema `desire-video-export-presets/1`、`desire-video-export-presets-pack/1`，≤100 预设/≤1MB/名称 1–60 唯一/codec/range 校验，不覆盖不修改 Store）；`POST /video/export-presets/pack/preview` `{path,policy?:rename|skip|replace}` 只读全量校验并返回冲突计划（内置名只可 rename/skip，replace 需确认）；`POST /video/export-presets/pack/apply` `{path,policy?,confirmReplace?,expectedPackHash?}` 校验 `pack-changed`/内置名保护后原子替换 Store（`.bak`+临时写回读+失败回滚；replace 保留原 id），旧 raw `/video/edit exportpreset import|export` 兼容；`POST /video/export-presets/pack/verify` `{path}` 只读校验 manifest/字节/SHA/计数/schema 与额外文件警告；错误 `invalid-input/invalid-pack/invalid-preset/invalid-codec/invalid-range/duplicate-name/pack-too-large/too-many-presets/unsupported-schema/builtin-name-reserved/output-exists/write-failed/confirm-required/pack-changed/verification-failed/missing-file/bytes-mismatch/sha-mismatch/count-mismatch/invalid-manifest`；快照：`videoexportpresetpack`。

**批量 EXIF 清理失败补跑（I-15）**：`POST /image/batch/exif/retry` `{manifestPath?,job?,output?,folder?}` 校验 v1/v2 manifest 与失败列表（输出不得等于源、拒绝符号链接/路径越界、attempts≤10），只重试仍存在的失败源并写入唯一新输出（不覆盖源/旧成功输出），成功项移出 failures 并加入 files(retried:true)，更新 manifest 为 v2（可选 `operation`/`retryOfBatchID`/`attempts:[{attempt,retried,succeeded,failed,remaining,failureCodes}]`）经临时文件+回读验证+`.bak` 原子替换；v1 无 operation 且无显式 job -> `missing-operation-snapshot`；错误 `invalid-input/invalid-manifest/unsupported-version/no-failures/missing-operation-snapshot/attempt-limit/source-outside-folder/path-escape/output-invalid/write-failed/manifest-write-failed/verification-failed`，单文件码 `source-missing|write-failed`；桥回执不回显 EXIF 文本值；快照：`imagebatchexifretry`。

**Office 全故事区与 PPTX 现代批注清理（O-17）**：扩展 `POST /documents/cleanup/preview`（响应新增 `storyParts`/`modernCommentParts`/`capabilities.removeModernComments`）与 `POST /documents/cleanup/apply`（新增 `removeModernComments?:bool`，仅 PPTX 且需 `removeComments:true`，否则 `invalid-input`）；DOCX 覆盖 `word/document.xml`、`word/header*.xml`、`word/footer*.xml`、`word/footnotes.xml`、`word/endnotes.xml` 全部故事区批注标记与简单修订接受/拒绝，聚合计数并清理 comments/people/rels/Content_Types；PPTX opt-in 删除 `ppt/comments/modernComment*.xml` 部件、rels、Content_Types、p188 标记，未知结构 fail-closed `unsupported-modern-comments`；默认 PPTX 现代批注行为保持拒绝；输出仍为新副本 + 临时解包/重打包/`unzip -t`/二次解包逐字节比对与语义回读，源只读；快照：`officefullcleanup`。

## v0.9.45 新增面（速查）

**运营业务台账恢复包（P-17）**：`POST /promotion/business/export` `{directory}` 新建 `PromotionBusiness-<UTC>.json`（schema `promotion-business-pack/1`，九类台账 goals/posts/accounts/lessons/interactions/campaigns/mentionSources/experiments/competitorSources，16MB/20,000 条上限、禁键扫描、原子写回读、不覆盖）；`POST /promotion/business/import/preview` `{path}` 只读校验并返回每集合 new/existing/conflict 计数、悬挂引用/素材警告、planID 与 10 分钟 planHash；`POST /promotion/business/import/apply` `{planID,planHash,confirm:true}` 仅追加缺失 UUID（既有记录保留、导入账号保持 unbound、不写会话/密钥/模板/墓碑，失败回滚）；设备本地 sessions/identity/cadence/revisions/templates/publication attempts/tombstones/secrets 不进包；错误 `invalid-input/invalid-pack/unsupported-schema/pack-too-large/too-many-records/forbidden-key/output-exists/write-failed/verification-failed/pack-changed/plan-expired/confirm-required/apply-failed`；快照：`promotionbusinesspack`。

**清除浏览数据作用域化（B-16）**：`POST /privacy/clear` 新增 `scope?: default|profile:<uuid>|container:<uuid>|webapp:<uuid>`（缺省为活动档案/默认）；已删/不存在作用域返回 `scope-unavailable` 不回落默认档案；仅 default/profile 清历史，container/webapp 返回 `historySkipped` 与 `shared-session` 警告；WebKit `removeData` 15 秒超时返回 `webDataCompleted:false` 与 `web-data-timeout` 警告（不伪造完成），并发 `clear-busy`；回执新增 `scope/scopeTitle/webDataCompleted/historyCleared/historySkipped/warnings`；快照：`browsingdataclear`。

**记忆知识库导入预览/撤销（A-16）**：`POST /memory/import/preview` `{markdown?|path?,profileID?}` 只读解析并分类 new/duplicate(exact|near)/needsReview/invalidScope，返回 `planID/planHash/createdAt/expiresAt/counts/capacity/rows`（行预览 ≤160 字符，≤200 行；200 条容量不淘汰既有）；`POST /memory/import/apply` `{planID,planHash,confirm:true,selectedIndices?,profileID?}` 仅导入所选 new（`origin=import`、保留 pinned/scope/source，失败回滚）；`POST /memory/import/undo` `{confirm:true,importID?,profileID?}` 校验事实内容/pinned 未变后走正常删除墓碑；错误 `invalid-input/not-found/too-large/empty-facts/invalid-plan/stale-plan/plan-expired/confirm-required/cap-exceeded/not-importable/empty-selection/undo-unavailable/undo-conflict/write-failed`；快照：`memoryimportpreview`。

**DPP Studio 草稿恢复与审查（F-16）**：`GET /dpp/studio/drafts` 仅返回元数据列表（≤20，不含 notes/protocolText/downloadText）；`GET /dpp/studio/drafts/detail?key=` 返回草稿全字段；`POST /dpp/studio/drafts/save` 保存/更新本地草稿（`key?` 或 `baseName`/`initialHost`；≤1MB；超出 20 条自动清理最旧，损坏草稿跳过 + `loadWarning`）；`POST /dpp/studio/drafts/discard` `{key,confirm:true}`；`POST /dpp/studio/drafts/diff` `{key,installedName?}` 只读复用历史 diff 返回 `baseChanged/newAdapter/riskFlags/protocolUnreadable` 与 hosts/pathPrefixes/actions/download 差异；草稿操作不保存/安装/启用适配器；错误 `invalid-input/invalid-key/not-found/confirm-required` 等；快照：`dppstudiodraft`。

**视频批量 manifest/重试/取消（W-17）**：`GET /video/batch/manifest?jobID=` 只读摘要（相对路径、逐项 state/errorCode/attempts、计数）；`POST /video/batch/retry` `{jobID}` 只重试 failed 项、旧 done 输出保持不动、新 job 记 `retryOf/traceID`，合并模式拒绝 `concat-not-retryable`；取消在文件间检查并保留已写输出；manifest 临时写回读 + `.bak` 原子替换；错误 `invalid-input/job-not-found/not-completed/manifest-unavailable/no-failed-items/concat-not-retryable/retry-busy/retry-failed/write-failed`；快照：`videobatchdetail`。

**替换片段素材保留时间/特效（V-17）**：`POST /video/project/clips/replace/preview` `{clip,path,session?,file?}` 只读探测并为本地媒体；`POST /video/project/clips/replace/apply` 加 `confirm:true`（可选 `updateLabel`）替换 source 并保留 clip ID/位置/时长/speed/ramp/fades/volume/envelope/grade+LUT/keyframes/mask/audioFX/transitions/blend/fit/crop/linkID；清空并回报源派生 `reversed/deflicker`；短源/不可解码/同源/并发修改拒绝，一次 commit 一步 undo，不删除旧媒体；错误 `invalid-input/clip-not-found/media-not-found/media-unreadable/unsupported-media/source-too-short/same-source/clip-changed/confirm-required/write-failed`；快照：`videoclipreplace`。

**ImagePro 分层崩溃草稿（I-16）**：既有 `POST /image/edit action:"draft"` 增量：结构化 `.draft` 目录（`draft.json` + `layers/<uuid>.png` + `masks/<uuid>.png`，临时写回读原子替换），损坏/超限回退旧 `<hash>.png` 像素草稿；键按 `fileURL?.path ?? projectURL?.path ?? untitled-<sessionID>` 隔离；`status` 保留旧 `ok/exists/modified/path` 并追加 `structured/legacy/layers/kind/bytes/structuredPath/legacyPath/structuredExists`；`save/restore` 追加 `structured/legacy/layers/kind`；恢复保留图层/文字/形状/调整/滤镜/蒙版/裁切；保存/放弃/revert 清两代草稿；错误 `draft-invalid/draft-too-large/draft-fallback-pixel/draft-write-failed`；快照：`imagelayereddraft`。

**PDF 工作台插入页/撤销（O-18）**：`GET /pdf/pages` 只读返回当前工作台 `pageCount/pageIndex/canUndo/hasUnsavedChanges`；`POST /pdf/pages/insert` `{source,spec?,at?,save?}` 从本地 `.pdf` 插入/追加页面（`at` 为 1-based 槽位 1...pageCount+1，默认追加；`spec` 用 `PageRangeParser`，空=全部；≤300 选中/≤2000 结果/≤100MB；加密/锁定/同源拒绝；源文件只读）；`save:true` 原子保存并回读验证失败回滚，否则内存变更；`POST /pdf/pages/undo` 撤销最近一次页操作（含多页插入）；错误 `invalid-input/no-open-pdf/source-not-found/encrypted/locked/same-source/range-invalid/selection-too-large/result-too-large/file-too-large/no-undo/save-failed/verification-failed`；快照：`pdfpageinsert`。


### VideoPro 工作区与交互性能探针

`POST /video/workspace/probe {source:<媒体路径>}`仅Debug封闭实例可用，媒体必须位于data-dir内；独立1000片段Store检查时钟通知边界、真实AVPlayer seek合并、连续调色合并与撤销，不操作当前用户工程。输出clockTicks/documentEventsDuringClock/seekQueue/gradeRequests/gradeBuilds/undoRestored等；计数不是UI FPS结论。

`GET /video/workspace/snapshot`渲染当前VideoPro工作区至Automation目录，无屏幕录制或前台要求；`GET /videopro/diag`的playback增补clockUpdates、seekQueue、interactionPreviewRequests/Builds。布局与验收边界见VIDEOPRO-PROFESSIONAL-UPGRADE.md。

### APIDebug 优化专项（2026-12-21）

- `GET /api-debug/state`：新增派生 `formattedResponseReady`，表示当前响应的后台JSON美化缓存已就绪，不持久化。
- `GET /api-debug/snapshot`：离屏渲染真实API工作区，1440×900逻辑点；返回PNG `path`、像素 `width/height`，输出走AutomationOutput。
- `POST /api-debug/send` 与UI共享可取消任务；`POST /api-debug/stop` 能停止等待中的HTTP。取消/替换的旧请求返回失败且不覆盖新响应或写历史。


## v0.9.46 新增面（速查）

**会话 fork 谱系（A-18）**：`POST /conversations/fork {conversationID,messageID}` 复制到指定消息并追加系统说明，写入 `forkOrigin{parentConversationID,parentMessageID,forkedAt}`，不改 live 会话、不变更源会话；`GET /conversations/lineage?id=` 只读返回 `isFork/parent{id,title,available?}/parentMissing/rootID/depth/truncated/hasCycle/siblingIndex/siblingCount/siblings/childrenCount/path/forkOrigin`；`GET /conversations` 行追加 `forkParentID/forkOriginMessageID`；旧会话缺 `forkOrigin` 解码 nil；错误 `invalid-input/not-found/message-not-found`。

**Reader 查找/打印路由（B-17）**：`GET /reader` 追加 `readerReady/printTarget(reader|page|none)/find{count,currentIndex,hasMatch,snippet}`；`POST /reader/find {query,action?:all|next|previous|clear,caseSensitive?,wholeWord?}` 只查 Reader 文档（未进阅读模式 `not-reading`、未就绪 `reader-not-ready`、空/超长 `invalid-query`），命中计数/当前索引/片段，不清隐藏原页；界面 FindBar 与打印都走 `ReaderTargetCore` 同一目标路由。

**DPP Action 参数契约预检（F-18）**：`POST /dpp/action/preflight {protocol?|protocolText?,index?,action,args?}` 只读校验 action 存在/required/number/boolean 并返回 `{ok,valid,action,code?,message?,missing?,invalid?,normalizedArgCount,source:provided|page}`；无协议 `no-protocol`（`ok:true,valid:false`），非法参数类型 `invalid-input`；不写 Store/不弹审批/不执行页面。`GET /protocol/inspect` 的 actions 追加 `params:[{name,type?,required,description?}]`（仅声明，无值）。`POST /dpp/studio/validate` 可选 `action:string,args:object`，响应仅在提供 action 时追加 `actionPreflight{action,valid,code?,message?,missing,invalid,normalizedArgCount}`。Agent 回合/子代理/Inspector 在审批前用同一 `DPPActionArgumentCore` 预检：失败 tool 回执 `[pageAction blocked before approval: <message>]`、审批历史记 `blocked (DPP action preflight)`/`source=dpp preflight`，不弹审批、不执行；合法调用照常审批/执行。执行期复用同一 Core 规范化参数。

**时间线范围导出（V-18）**：`POST /video/edit action:"range"` `op:status|set|mark|clear` 读写项目 `rangeStart/rangeEnd`（秒；`set` 校验 ≥0.05s 且在项目时长内；`mark` 用 `at`/`edge:in|out`，项目过短 `project-too-short`，非法 `invalid-range`）；`state`/`exportReport` 的 `range` 摘要含 `in/out/effective{start,end}/duration/exportDuration/lastRange/retryRange`；`export`/`exportqueue` 可选显式 `in`/`out` 覆盖并严格校验，响应/失败重试快照记 `range` 与 `exportDuration`；`parity` 默认按项目范围、显式 `in/out` 覆盖。范围导出/队列重试/parity 引用帧同步偏移，源工程与预览不变。

**触发决策日志（W-18）**：`GET /agent/tasks/triggers/decisions?taskID?&workflowID?&surface?&limit?` 返回本机脱敏决策 `{entries:[{id,at,surface,targetID,targetName,source,outcome,reasonCode?,detail?,runID?}],count,total,loadWarning?}`（新→旧，最多 200 条，不存请求体/token/签名/条件值）；`POST /agent/tasks/triggers/decisions/clear {confirm:true,taskID?,workflowID?}` 仅清日志（需 confirm，缺 confirm `confirm-required`；不改任务/工作流/运行历史）。任务 webhook/深链/文件夹/feed 与工作流 webhook 各拒绝/触发分支记 outcome；任务 webhook 200 fired 响应追加 `runId`；工作流 202 响应追加 `runId` 且运行记录 `id == runId`；本地 `agent-trigger-decisions.json`。

**Runbook 编辑（P-19）**：`GET /promotion/runbook?campaignID=` 返回步骤（含 `autoSatisfied/complete/dueAt/note/doneAt`）与 `progress{done,total}`；`POST /promotion/runbook/step/add|update|remove|move|mark` 对步骤增改删/移动/手动完成（`done=true` 写 `doneAt`，取消清空；发布步骤自动满足仍由已发帖派生）；每次成功一次持久化、不改帖子/发布记录；错误 `invalid-input/invalid-title/invalid-offset/invalid-kind/invalid-platform/invalid-capability/invalid-note/too-many-steps/duplicate-step/step-not-found/cannot-move/not-found`。

**ImagePro 帧序列/延时工程往返（I-17）**：`.desimage` manifest 新增可选 `frameSequence:[uuid]`、`frameDelays:[number]`（旧工程缺键 nil，普通工程不写键）；恢复时校验帧 ID/重复/层存在/延时范围（0.02…10、等长），无效序列整组丢弃并提示 `frames-invalid`，仅延时无效保留序列回落默认并提示 `frame-delays-invalid`；`POST /image/edit action:"state"` 已有 `frameSequenceCount/frameDelayCount/uniform/frameDelays` 追加 `frameWarning`（最近加载降级码，新文档/保存后清 nil）；`frames` 命令不变。

**CSV/TSV 方言保留（O-21）**：`GET /spreadsheet` 对 CSV/TSV 追加 `textDialect{encoding:utf8|gb18030,delimiter,delimiterLabel,hasUTF8BOM,newline:lf|crlf|cr,trailingNewline,summary}`；查看器读取检测分隔符/编码/BOM/换行，保存按同一方言写回（GB18030 不可表示内容拒绝且零写：不建 `.bak`、不改源文件）；`POST /spreadsheet/panes/action action:"save"` 响应追加 `saved:bool,code?` 与 `dialect`/`summary`；错误 `encoding-unsupported`。

## v0.9.47 新增面（速查）

**desire CLI 与本地控制（B-21）**：随 app 分发 `Contents/Helpers/desire`（原生 Swift；`open/search/internal/version/status/tabs/navigate/install-cli/help`）。离线命令经 LaunchServices 指向自身伴生 app（`open` 仅 http/https/file/存在的路径；`search` 走 `desire://cli/search?q=…` 用当前搜索引擎开新标签；`internal` 仅内置页白名单）；控制命令需显式开启 **Settings → General → Command Line → Local Control**（偏好 `cli.control.enabled`，默认 false），只监听 Unix domain socket（`/tmp/desire-cli-<uid>/<hash16>.sock`，目录 0700/socket 0600）并用 `<dataDir>/cli/<hash16>.token`（0600）鉴权；只支持 `status`（窗口/标签计数）、`tabs`（窗口 sessionKey + 标签 id/index/title/url/selected/incognito/suspended）、`navigate`（`url` + 可选 `tab` UUID / `window` sessionKey；复用桥 `navigate` 解析与本地文件/内置页/搜索词路径）；无 TCP、不暴露页面正文/输入值/JS/文件/Agent 动作；`--json` 输出 `{ok:false,code,error}` 且退出码 0/1/2/3/4/5。测试辅助桥端点：`GET /cli/control`（enabled/running/socketPath/tokenPath/socketExists/tokenExists，**不返回 token**）、`POST /cli/control {enabled?:bool,rotate?:bool}`（与设置页同一 `CLIControlService`）。`release-local.sh`/`sign-app.sh` 显式签名并校验 helper 架构/签名/握手。

**月度用量/成本报告（A-17）**：`GET /agent/usage-report?month=YYYY-MM`（缺省当月）返回 `{ok,report}`（schema `desire-usage-report/1`：month/periodStart/periodEnd/totals/cost{state:known|partial|unknown,totalUSD?,knownUSD?,unpriced*}/models/days/可选当月 budget/contentSHA256；自然月本地时区边界、归档账本不重计）；`POST /agent/usage-report/export {month?,directory}` 在父目录新建 `UsageReport-YYYY-MM/`（`report.json`/`report.csv`/`manifest.json`，schema `desire-usage-report-pack/1`，0600、原子写、绝不覆盖，失败回读校验并清理；`output-exists/write-failed/verification-failed`）；`POST /agent/usage-report/verify {path}` 只读校验固定文件集合（额外/缺失/字节/SHA/schema/月/报告内容哈希/CSV 表头），返回 `{ok,valid,errors,month?,manifestSha256?}`；非法月份 `invalid-month`；快照：`agentmonthlyreport`。

**DPP 生效声明来源/优先级检查（F-17）**：`GET /protocol/inspect` 仅新增 `provenance` 只读对象：`verified`（重放合并是否等于当前 effectiveProtocol）、`pageLayer`（L3/L2/L1/L0）、`adapterApplied/adapterVersion/adapterCurrent`（解析时快照 vs 当前选择）、`adapterCandidates[{name,enabled,autoDisabled,selected,version?}]`、`frames[{url(去 query/fragment),layer?}]`、`fields{profile/pageType/contentMain→来源}`、`collections{views/signals/events/sections/context/actions→key→来源}`、`ignore→selector→来源`、`shadowed[{collection,key,winner,loser,sameValue}]`（上限 200 + `shadowedTruncated`）、`warnings`；来源标签 `page:L?`/`adapter:<name>`/`frame:<host>`/`site:well-known`/`site:pageMap`/`unknown`；不改既有 inspect 字段、DPP 协议/schema、适配器选择顺序或任何动作/审批/执行路径。页面/帧解析器只在内存结果附 `__declaredSource` 供宿主剥取，不进入 `DesireProtocol` 编码、适配器导出或工具输出。DevTools DPP 页签新增「Sources & priority」区块与视图/动作来源标签（AX `dpp.provenance.*`）。

**自动化配置迁移包（W-19）**：`POST /automation/pack/export {path,includeTasks?,includeWorkflows?}` 写出新文件（schema `desire-automation-pack/1`，≤1MB，0600，绝不覆盖，回读校验；`output-exists/write-failed/invalid-input`）；显式字段白名单只导出任务/工作流可迁移配置，剥离 profile/container/context pack 绑定、文件夹/feed/webhook 触发（记录 `redacted`）、敏感工作流默认值与敏感步骤值、工作流 webhook token/secret（仅保留 `WebhookFlags{wasEnabled,signingEnabled?,requireTimestamp?}`），不导运行态/历史/密钥；`POST /automation/pack/preview {path,policy?:skip|rename}` 只读校验 schema/contentHash/限制并返回冲突计划 `{ok,valid,packHash,policy,tasks:[{name,finalName,action:new|skip|rename,redacted,enabledOnImport:false}],workflows:[...],warnings,counts}`；`POST /automation/pack/apply {path,policy?,expectedPackHash?,confirm:true}` 重新校验并在 `expectedPackHash` 不符返回 `pack-changed`，冲突仅 skip/rename（无 replace），新任务默认禁用，新工作流 `offerOnVisit=false` 且无 webhook/绑定/敏感值，引用按最终名重写，警告 `unresolved-reference:*`；错误 `invalid-input/invalid-pack/unsupported-schema/pack-too-large/too-many-items/invalid-item/duplicate-name/pack-changed/confirm-required`；快照：`automationpack`。

**工程内自定义调色 Look（V-19）**：`POST /video/edit` action `colorlook`：`{action:"colorlook",op:"list|save|apply|rename|remove",id?,name?,clip?}`，作用于目标项目 `colorLooks`（随 `.dtl` 保存/重开，`.dtlpack` 收集/重映射 Look 的 LUT 引用，旧工程无键编码不变）；`save` 要求非空白 ≤40 字符、大小写不敏感唯一、最多 50、当前 clip 调色非中性；`apply` 一次 undo 复制完整 grade（含 LUT/preset）；错误码 `invalid-name/duplicate-name/look-limit/neutral-grade/look-not-found/clip-not-found`；快照：`videocolorlook`。

**单图导出水印（I-18）**：既有 `POST /image/edit` action `export` 新增可选 `watermark:{kind:text|image,text?,imagePath?,position?,opacity?,scale?,rotation?,tile?,tileSpacing?,colorHex?}`；仅 flatten 栅格格式（PNG/JPEG/WebP/HEIF/TIFF）支持，PSD/OpenRaster 拒绝且不写文件；校验/渲染失败不写文件，错误码 `watermark-empty-text/watermark-image-missing/watermark-unsupported-format/watermark-invalid-params/watermark-render-failed`；成功追加 `watermarkApplied:true`；源文件不改，水印不写入导出预设；快照：`imageexportwatermark`（`sheetimageexport` 复用）。

**PPTX 插入纯文字页（O-20）**：`POST /documents/presentation/text-slide {path,output,title?,body?|bodyLines?,after?}`；`after` 为 1-based 放映页序号（缺省追加末尾）；标题/每行要点校验（≤200 字/≤300 字每行/≤20 行/非法控制字符），输出新 `.pptx` 不覆盖源文件，保留其余部件并写入新 slide/rels/Content_Types/presentation 关系（新页显式 `hidden:false`），unzip + 独立回读验证；错误码 `same-path/output-exists/malformed-package/invalid-input/io-failed`；快照：`pptxtextslide`。

**实验决策证据快照与本地历史（P-18）**：`POST /promotion/experiment/decision {experimentID,decision:running|adopted|rejected|inconclusive,confirm?,note?}` 记录决策并冻结报告+样本（最多 200 条样本，超出标记 `samplesTruncated`）到本地 `StorageRoot/promotion/experimentDecisionHistory/<experimentID>.json`（仅本地、不进同步域）；未就绪/不可比且无 `confirm:true` 返回 `{ok:false,code:"confirm-required",confirmRequired:true,report}` 零写入；同决策返回 `{ok:true,recorded:false,same:true}`；历史写失败不改实验（失败回滚）；`GET /promotion/experiment/decisions?experimentID=` 返回列表元数据与 `loadWarning?`（坏条目宽容跳过计数）；`GET /promotion/experiment/decisions/detail?experimentID=&entryID=` 返回冻结快照（`schema`, `capturedAt`, `decision`, `previousDecision?`, `isReady`, `comparable`, `leader?`, `samples[]`, `contentSHA256`, `variantsReport`, `sources`, `warnings` 等）；错误 `invalid-input/experiment-not-found/confirm-required/history-write-failed/apply-failed/entry-not-found/invalid-entry`；删除实验同时清理该实验历史文件；快照：`promotionexperimenthistory`。

**Sheet 统一体系（U-01）**：共享 `DesireSheetScaffold`/`DesireSheetNotice`/`DesireSheetEmptyState`/`DesireSectionCard`；12 个高流量 Sheet 已迁移（Promotion experiment/report/runbook/business pack、Task/Workflow config history、Trigger decision log、Task run archive/cleanup、Office preflight/cleanup/backup history、Presentation text editor），新增 Sheet 全部使用 Scaffold；`tests/check-sheet-scaffold.py` 静态基线只减不增；快照：`sheetpromotionexperiment`/`sheetpromotionreport`/`sheettaskhistory`/`sheetworkflowhistory`/`sheetofficepreflight`/`sheetimageexport`。

## v0.9.48 新增面（速查）

**书签重定向批量安全更新（B-18）**：`POST /bookmarks/redirects/preview {entries?:[{id,title,oldURL,destination}]}` 生成计划（缺省读取 `BookmarkLinkChecker.redirected` 并按 `bookmarkID` 匹配书签；无条目 `no-report`，超量 `too-many-redirects`），返回 `{ok,planID,counts,defaultSelectedIDs,items[{id,title,oldURL,destination,classification,selectable}]}`；分类 `updatable/alreadyUpdated/loop/invalidDestination/duplicateDestination`，默认只选安全项。`POST /bookmarks/redirects/apply {entries,bookmarkIDs?,planHash?,confirm:true}` 重新生成计划并校验 hash/stale/ID/确认后应用选中项，返回 `{ok,updated,canUndo}`；未确认 `confirm-required`、hash 不符 `plan-hash-mismatch`、stale `stale-plan`、无可选集 `invalid-selection`/`no-updates`，失败零写。`POST /bookmarks/redirects/undo {confirm:true}` 一步恢复上次更新；冲突零写并返回 `{ok:false,code:"undo-conflict",ids:[…]}`，无撤销 `no-undo`。

**Agent 输入草稿与排队消息恢复（A-19）**：会话文件新增 Optional `inputDraft{text,quotedMessageId?,images?,attachments?}` 与 `queuedDraftRecords[{id,text,origin,quote?,images?,attachments?}]`（手写 `decodeIfPresent`，旧会话与旧 `queuedMessages:[string]` 兼容）；输入草稿 450ms 防抖与切会话/提交前落盘，跨重启打开会话恢复草稿及完整排队记录。DEBUG 辅助桥 `POST /diag/agent-draft {action:"state|set|seedQueue|clear|reset",text?,rich?}` 操作当前 live 会话：`set` 支持 `rich:true` 注入引用/图片/附件草稿，`seedQueue` 注入含图片/附件/引用/来源的两条队列夹具，`state` 返回 `draft/draftImageCount/draftAttachmentCount/draftQuote/queuedCount/queued[{id,text,origin,imageCount,attachmentCount,attachmentNames,hasQuote,quote}]`；草稿与排队记录不进会话 JSON 导出、搜索/预算。

**DPP 适配器更新预检与安全安装（F-19）**：`POST /dpp/adapters/update/preview {name}` 单次下载并校验签名/固定版本，生成 10 分钟有效的内存计划（不落盘、不改已装适配器），返回 `{ok,planID,name,sourceURL,rawSHA256,signatureState,pinState,riskFlags[{code,severity,detail}],downloadChanged,diff{hosts,pathPrefixes,actions,views},signerFingerprint?}`；`POST /dpp/adapters/update/apply {planID,confirm:true,expectedSHA256?}` 复用同一 payload 安装并返回 `{ok,installed{name,packageHash,version}}`；计划过期/哈希变化/未确认/固定版本/非可信签名分别拒绝并返回 `plan-expired/plan-not-found/pack-changed/confirm-required/version-pinned/untrusted-key/invalid-signature/checksum-mismatch/unsigned-remote/backup-failed`。DEBUG/E2E 辅助桥 `POST /diag/dpp/update/preview-local {name,path,sourceURL?}` 用本地签名包走同一 `prepareUpdatePayload` + 预检/差异/planHash/安装路径（只替代下载步骤，sourceURL 默认 https fixture）；安装仍需正常调用 `/dpp/adapters/update/apply`。

**定时工作流非敏感输入与预检（W-20）**：`POST /workflow/schedule` 新增可选 `inputs` 对象（声明式非敏感输入，拒绝敏感输入/步骤），校验后持久化 `ScheduledTask.workflowInputs` 与 `workflowInputSignature`（旧任务缺字段兼容）；`GET /workflow/schedules` 行返回 `inputs`（仅显式非敏感覆盖）、`ready`、`reason` 与 `lastResult`；到期执行前按保存签名预检，签名不符/needs-review 阻断并记失败原因（不产生 workflow run 记录），合法输入走统一 `WorkflowScheduledRunner`；既有 Agent 工具 `scheduleWorkflow` 同步接受 `inputs`。E2E 可用 `POST /agent/tasks/evaluate {now}` 模拟时钟触发到期任务。

**工程调色 Look 迁移包（V-20）**：UI 与桥统一导出目录包 `DesireColorLookPack-<UTC>/`（schema `desire-video-color-look/1`：`manifest.json`、`looks.json`、`luts/<sha256>.cube`，≤50 Look、单 LUT ≤4MB、总计 ≤24MB；父目录须已存在且非符号链接）。`POST /video/color-look-pack/export {parent,session?,file?}` 导出当前工程 Look 并返回 `{ok,path,packHash,lookCount,lutCount}`；`POST /video/color-look-pack/preview {packURL}` 只读校验 manifest/哈希/LUT 并返回 `{ok,packURL,packHash,schema,lookCount,lutCount,looks[],luts[]}`（不写工程）；`POST /video/color-look-pack/apply {packURL,expectedPackHash,policy?:rename|skip|replace,confirmReplace?,session?,file?}` 校验哈希后按冲突策略应用（`replace` 需 `confirmReplace:true`），返回 `{ok,applied,lookCount}`，一次 `store.commit` 可一步 undo；错误码 `invalid-input/invalid-package/pack-changed/confirm-required/look-limit/duplicate-name/lut-missing/lut-invalid/lut-too-large/pack-too-large`；入口也在 `ColorLookSheet` 的 Export Pack…/Import Pack…。

**ImagePro 批量水印作业（I-19）**：`POST /image/batch-watermark/start {folder,watermark:{kind?,text?,imagePath?,position?,opacity?,scale?,rotation?,tile?,tileSpacing?,colorHex?}}` 创建 `image-batch-watermark` Job 与 manifest（任务启动即写 artifactURL，运行中即可读 manifest；同一输出避让/绝不覆盖源图；参数也接受扁平字段）；`GET /image/batch-watermark/manifest?jobID=` 读取该项 manifest 与 `jobState`；`POST /image/batch-watermark/retry {jobID}` 仅补跑失败项并继承 `retryOf`/traceID（无失败项 `no-failed-items`，尝试上限 `attempt-limit`）；Agent `batchWatermarkImages` 与 `JobControl` 取消统一委托同一 `ImageBatchWatermarkStore`，本地参数预设存 DiskStore `imageWatermarkPresets`（Store 初始化即加载）；`JobDetailView` 展示 manifest 摘要/失败项并支持补跑，`ImageBatchWatermarkSheet` 为统一入口。DEBUG/E2E：`POST /diag/image-batch-watermark/hold {next?|clear?|jobID?/release?}` 在项间挂起 10s 自动放行用于确认取消；`POST /diag/image-batch-watermark/preset {action:list|save|remove,name?,params?,id?}` 列表/保存/删除本地预设；快照 `imagebatchwatermarkdetail`。

**XLSX 工作表结构管理（O-19）**：`GET /spreadsheet/sheets?path=` 返回 `{ok,sheets[{key(partPath),name,sheetId,ordinal}]}`；`POST /documents/spreadsheet/sheet-op {path,op:"add|duplicate|rename|delete|move",outPath?|output?,sheet?,name?,after?,direction?,to?,confirm?}` 新增/复制/重命名/删除/左右移动工作表（`delete` 需 `confirm:true`），解析 workbook/rels 定位真实 `xl/worksheets/sheetN.xml`，先备份、原子写、`unzip -t` 与独立回读（失败回滚 `.bak`），清 calcChain 并拒绝公式引用/未支持关系/非法重名等危险操作；成功返回 `{ok,op,output,sheets[…]}`；错误含 `invalid-input/invalid-index/confirm-required/invalid-name/duplicate-name/last-sheet/formula-reference/unsupported-part/backup-failed/verify-failed` 等。

**运营日历 ICS 导出（P-20）**：`GET /promotion/calendar/ics/preview?drafts=&published=&campaigns=&runbook=&runbookDone=` 只读返回计数/首末日期/`truncated`；`POST /promotion/calendar/ics/export {path,drafts?,published?,campaigns?,runbook?,runbookDone?,overwrite?}` 生成本地 RFC 5545 `.ics`（转义、75 octet 折行、CRLF、全天 `VALUE=DATE`、确定性 UID，≤5000 事件/≤2MB），默认不覆盖（`overwrite:true` 覆盖前留 `.bak` 并校验），返回 `{ok,path,bytes,events,sha256}`；错误码 `invalid-input/invalid-path/too-many-events/too-large/write-failed/verification-failed/output-exists/backup-failed`。

### v0.9.49 新端点与字段

- **B-22 书签健康**：`GET/POST /bookmarks/health/schedule`（日/周计划、限额、next/last 状态；`invalid-schedule`）；`POST /bookmarks/health/report {path,overwrite?,confirm?}`（仅异常条目/汇总的自校验 JSON，覆盖需 overwrite+confirm，保留 `.bak`；`no-report/report-running/invalid-path/output-exists/confirm-required/write-failed/verify-failed`）；DEBUG `POST /diag/bookmark-health/run-scheduled` 走同一 Monitor 计划路径。
- **A-20 Agent 草稿中心**：`GET /agent/drafts?query=&allProfiles=1`（只返回截断预览与计数，不含图片 base64/附件正文）；`POST /agent/drafts/discard {conversationID,mode:"draft"|"queue"|"all",confirm:true}`（活跃会话拒绝 `conversation-active`，保存留 `.bak`；`confirm-required/conversation-not-found/no-draft/invalid-mode/write-failed`）；DEBUG `POST /diag/conversation-drafts {action:"seed"|"clear"}` 仅隔离测试夹具。
- **F-20 DPP 更新偏好**：`GET/POST /dpp/adapters/update-prefs`（`action:"ignore"|"clear"`，按 64 位规范化摘要精确匹配；`invalid-input/invalid-digest/adapter-not-found/prefs-limit`）；`/dpp/adapters/update-monitor` 报告行增加 `ignored/remoteDigestPrefix/remoteVersion`；既有 `/dpp/adapter-trust` 信任/钉住端点与签名/固定版本拒绝语义不变。
- **W-21 定时工作流周期**：`POST /workflow/schedule` 新增结构化 `schedule:{kind:"everyMinutes"|"daily"|"weekly"|"monthly"|"once", everyMinutes?, hour?, minute?, weekday?, day?, at?}`（保留 legacy `everyMinutes`/`dailyAt`；`interval-out-of-range/invalid-time/invalid-weekday/invalid-day/invalid-date/once-in-past`）；`GET /workflow/schedules` 每行增加 `taskID/schedule/hasTrigger`，更新已有计划保留 task id/trigger。
- **V-21 Look 批量应用**：`POST /video/color-look/apply-batch {lookID,clipIDs?,session?,file?}`（只对视频轨生效并返回 `applied/unchanged/skipped/changed/undoAvailable`；`look-not-found/clip-not-found/no-targets/no-eligible-targets/invalid-input`）。
- **I-20 水印预设包**：`POST /image/batch-watermark/presets/export {parent}`、`POST /image/batch-watermark/presets/preview {packURL,policy?}`、`POST /image/batch-watermark/presets/apply {planID,planHash,confirmReplace?}`、`POST /image/batch-watermark/presets/undo {}`；错误含 `invalid-pack/unsupported-schema/image-asset-missing/image-asset-mismatch/image-asset-too-large/assets-too-large/preset-limit/confirm-required/plan-changed/plan-expired/no-undo`。
- **O-22 XLSX 可见性**：`GET /spreadsheet/sheets` 每行增加 `visibility`（visible/hidden/veryHidden）与 `visible`；`POST /documents/spreadsheet/sheet-op` `op` 新增 `hide|show`（1-based `sheet`），成功回到 `sheets` 带可见性；错误新增 `last-visible-sheet/sheet-not-visible/sheet-not-hidden/unsupported-file` 等，`duplicate` 新表默认 visible、已有 rename/move/add/delete 保持可见性。
- **P-21 运营提醒**：`GET /promotion/reminders`（config/state/todayDue/todayOverdue，无标题）；`POST /promotion/reminders {enabled?,hour?,minute?,runNow?,forceTime?}`（`invalid-time`；`runNow` 遵守每日去重与通知闸）；DEBUG `POST /diag/promotion-reminder/evaluate {now?,force?}` 注入时间走同一决策路径。

## v0.9.50 新端点与字段（2026-12-22）

- **B-23 CLI Skill 指南**：`desire skill [--json]` 输出随 app 打包的 `Contents/Resources/CLI/desire-skill.md` 原始字节（或 JSON 含 `schemaVersion=2/appVersion/build/bundleID/guidePath/guideSHA256/guide`）；`desire help [--json]` 输出只读命令能力 schema（`commands[{name,usage,summary,requiresControl,launchesApp}]`，不读 token/socket/页面）；`skill` 缺指南 `guide-missing` exit 1、坏参数 exit 2。无新桥端点。
- **A-21 高风险写操作预览/票据**：`GET /agent/approvals` 新增 `actionPlan`（脱敏 preview：target/summary/changes/warnings/planHash）；`POST /agent/approvals/resolve` 对带预览的审批拒绝 `alwaysAllow/allowTurn/siteGrant/batch`（`plan-requires-once`）；旧审批/恢复语义不变，跨重启恢复的带预览快照不授予直接执行权（只提示重新发起）。DEBUG `POST /diag/action-plan/preview {tool,arguments?}`（只读构建不建票据）、`POST /diag/action-plan/reset`、`POST /diag/tool-direct {tool,args?}`（返回未截断工具结果，用于 F-22/A-21 E2E）。预览/票据 Core 纯逻辑含 `planHash`、脱敏、120 秒单次票据 `ticket-missing/consumed/expired/tool-mismatch/plan-stale`；工具失败 `Error: action-plan-ticket-invalid (...)`。审批历史条目新增可选 `actionPlanHash`（`/approvals/history` 返回）。
- **F-22 Snapshot 作用域/ref**：`getPageSnapshot` 参数新增可选 `scope=document|viewport|full_page|subtree` 与 `rootRef`（仅 subtree 必填，必须来自当前代际/目标 frame）；`maxChars` 500–40000、`maxElements` 1–120。结果 schema `desire-page-snapshot/2` 增加 `generation`、`scope`、`truncation`、`counts`、元素 `ref` 改为代际绑定 `eN@gK`/`fN@gK` 与仅唯一时出现的 `locator`；旧裸 `eN` 或导航/接管/副作用/新快照后的旧代际 ref 返回 `Error: stale-ref (...)` 且不执行 DOM 动作；`getFormFields` ref 同样带代际。无新生产端点。
- **W-22 定时任务时区与批量偏移**：`POST /agent/schedules/timezone/preview {taskIDs?|names?,setTimeZone?,timeZone?,shiftMinutes?}` → `{ok,planID,planHash,updateCount,skipCount,items[{taskID,name,oldRecurrence,newRecurrence,oldTimeZone,newTimeZone,oldNextRun,newNextRun,action,reason?}]}`；`apply {planID,planHash,selectedTaskIDs?}` → `{ok,updated,skipped,undoToken}`；`undo {undoToken}` → `{ok,restored}`。错误码 `invalid-timezone/invalid-shift/no-targets/no-changes/invalid-selection/plan-not-found/plan-expired/plan-stale/undo-missing/undo-stale`；行级 skip `day-carry-unsupported/once-in-past/shift-unsupported/unchanged/invalid-recurrence`。`scheduleWorkflow` 工具 schema 新增可选 `timeZone`（非法返回 `Error: invalid-timezone` 零排程）；`WorkflowScheduleSheet`/任务卡提供时区编辑 UI，任务页菜单提供批量时区/偏移 Sheet。
- **V-22 全局调色 Look 库**：`GET /video/color-look-library`（`looks[]` 含 `lutStatus`、`count/limit`）；`POST /video/color-look-library/save {name,clipID?|projectLookID?,session?,file?}`；`rename {id,newName}`、`remove {id}`、`apply {id,clipIDs?,session?,file?}`（复用批量一步 undo，返回 applied/unchanged/skipped/changed）；`copy-to-project {id,session?,file?}`（新 ID、50 条上限/唯一名）。错误码 `invalid-name/duplicate-name/look-limit/neutral-grade/look-not-found/lut-missing/lut-invalid/lut-too-large/project-look-limit/invalid-input/write-failed`；DEBUG `POST /diag/video-colorlook-library/reset`。本机库持久化不参与同步。
- **I-21 ImagePro 统一预设包 v2**：`POST /image/presets/pack/v2/export {parent}` 创建 `DesireImagePresetPack-<UTC>/`（`manifest.json`/`presets.json`/`images/`，schema `desire-image-presets/2`，五段 adjust/export/text/brush/watermark + 受管图片资产，≤380 项、资产 ≤10 张/2MB/8MB）；`preview {path,policy?}` 兼容 v2 目录、legacy v1 JSON 文件、legacy v1 水印目录，返回 planID/planHash/counts/resultingCounts/items/issues/requiresConfirmReplace/assetCount；`apply {planID,planHash,confirmReplace?}` 全量重读+五 Store 原子应用（失败回滚/清理新资产）；`undo {}` 一步恢复并删新资产；`verify {path}` 只读校验；错误码 `invalid-input/invalid-pack/unsupported-schema/file-too-large/too-many-items/too-many-presets/too-many-assets/invalid-preset/duplicate-name/no-presets/image-asset-missing/image-asset-mismatch/invalid-asset/assets-too-large/image-asset-too-large/preset-limit/confirm-required/plan-not-found/plan-expired/plan-stale/plan-changed/write-failed/undo-missing`。旧 `/image/presets/*` 与 `/image/batch-watermark/presets/*` 端点保留兼容。
- **O-23 XLSX 改名跨表公式安全重写**：既有 `POST /documents/spreadsheet/sheet-op` `op:"rename"` 现自动重写本工作簿公式引用（worksheet `<f>`/CF/DV 公式、workbook `<definedName>`、table 公式；字符串/外部引用不动；3D/引号规范化；清 calcChain + fullCalcOnLoad）；成功响应新增 `formulaRewrite:{rewrittenReferences,formulaElements,definedNames,tableFormulas,conditionalFormulas,validationFormulas,changedParts}`；图表/透视/外部链接等不支持公式载体含旧表引用返回 `formula-unsupported` 零写、坏公式 `formula-syntax`、超限 `formula-rewrite-limit`；删除工作表仍保持 `formula-reference` 拒绝。
- **P-22 运营提醒多时段/星期**：`GET /promotion/reminders` config 新增 `slots[{id,hour,minute}]/weekdays`，state 新增 `handledSlotKeys`（旧 `hour/minute/enabled` 字段保留）；`POST /promotion/reminders` 新增 `slots?/weekdays?/slotID?`（旧 `hour/minute` 仍走单时段兼容），错误码 `too-many-slots/no-slots/duplicate-slot/invalid-weekday/no-weekdays/invalid-time/invalid-input`；`POST /diag/promotion-reminder/evaluate {now?,force?,slotID?}` 支持按时段注入；DEBUG `POST /diag/promotion-reminder/reset {clearConfig?}`；通知 identifier `desire.promotion.reminder.<dayKey>.<slotID>`（无 slotID 兼容旧格式）。

## v0.9.51 新端点与字段（2026-12-24）

- **A-22 侧栏会话全文搜索**：`GET /conversations/search/hits?q=&limit=1…60` 只读返回 `{ok,query,totalMatches,truncated,scannedConversations,archiveUnavailable,results[{conversationID,title,updatedAt,titleHit,messageHitCount,hits[{messageID?,role,snippet,matchKind:message|archive,matchRangeLocation?,matchRangeLength?}]}]}`；按标题命中优先、再会话 `updatedAt` 降序；每会话最多 3 条命中、计数封顶 99、总命中 999；查询 2–120 字符，过短 `query-too-short`、过长 `query-too-long`；侧栏 250ms 防抖 + 点击命中复用 `.agentJumpToMessage`；既有 `GET /conversations/search` 返回字段不变。
- **B-24 Web Apps 配置迁移包**：`POST /webapps/pack/export {path,overwrite?}` 写出 `.desirewebapps`（JSON schema `desire-webapps-pack/1`，≤500 应用/≤1MB，含 `createdAt/appVersion/appCount/apps/checksum`；只含 name/startURL/shareSession/manualOrder?/manifest 安全快照，排除 Cookie/站点数据/历史/启动器/图标；已存在默认 `file-exists`）；`POST /webapps/pack/preview {path}` 只读返回 `{ok,planID,packHash,storeFingerprint,orderWillChange,warnings,counts:{new,unchanged,conflict,invalid},entries[{index,name,startURL,status,code?,existingAppID?,existingName?,differences}]}`；`POST /webapps/pack/apply {planID,confirm:true,resolutions?:[{index,action:"skip"|"replace"}],expectedPackHash?}` 保留既有 id/登录数据，一次 `replaceAllForPackApply` + `save()`，返回 `{ok,added,replaced,skipped,unchanged,invalid,undoAvailable}`；`POST /webapps/pack/undo {}` 恢复导入前配置快照（不清站点数据/不删启动器）。错误 `invalid-schema/unsupported-version/pack-too-large/too-many-apps/empty-pack/checksum-mismatch/duplicate-in-pack/invalid-url/url-credentials/invalid-name/path-invalid/read-failed/file-exists/write-failed/confirm-required/plan-not-found/stale-plan/invalid-resolution/nothing-to-apply/undo-unavailable/apply-failed`；DEBUG `POST /diag/webapp-pack/reset`。
- **F-21 任务页归属与显式交还/收尾**：`GET /agent/task-pages?conversationId=` 返回账本 `{ok,conversationId,entries[{tabID,title,owner:agent|user,state:active|userTakeover|finished|orphaned,openedByAgent,keepOnFinish,userTouched,needsReobserve,lastActor,url?}],counts}`（读取时把不存在的 tab 标 orphaned）；`POST /agent/task-pages/takeover {conversationId,tabID}` 加 SurfaceLock `user takeover` 锁并置 `state=userTakeover`（Agent 工具返回 `Error: page-taken-over`）；`POST /agent/task-pages/handback {conversationId,tabID}` 仅限 `userTakeover`（否则 `invalid-state`），解锁、失效观察缓存/快照代际（旧 ref 走既有 `stale-ref`）并置 `needsReobserve=true`，下一次成功观察/导航清除；`POST /agent/task-pages/keep {conversationId,tabID,keep}`；`POST /agent/task-pages/finish {conversationId,keep?,confirm?,planID?}`：无 `confirm` 返回 dry-run `{ok,dryRun:true,planID,signature,closeCount,keepCount,items[{tabID,title,action:close|keep|alreadyClosed|orphaned,reason}]}`；`confirm:true` + 有效 `planID` 才执行（过期 `finish-stale-plan`），只关闭 `agent-opened && owner=agent && active && !userTouched && !keepOnFinish && !needsReobserve` 的页面，**用户页/接管中/已接触/待重观察/孤儿永不关闭**；最后一张标签不关闭（`last-tab-in-window` 失败项）；错误 `invalid-input/conversation-not-found/tab-not-found/invalid-state/ledger-full/ledger-corrupt/finish-confirm-required/plan-not-found/finish-stale-plan/nothing-to-finish/close-failed`。`Conversation.taskPageLedger` 为 Optional 字段（旧会话缺键 nil），不新增同步域/工具名。
- **W-23 定时任务 DST 风险报告**：`GET /agent/tasks/dst-report?taskID?&days=1…400&onlyRisks?=1` 只读返回 `{ok,generatedAt,windowDays,truncated,tasks[{id,name,enabled,timeZone,validTimeZone,riskLevel:none|low|high,warnings,occurrences[{requestedLocal,scheduledAt,actualLocal,classification:normal|gap-shifted|ambiguous-first|ambiguous-second|none|interval-unaffected,deltaMinutes,transition?}],transitions[{kind,instant,fromOffsetSeconds,toOffsetSeconds,localBefore,localAfter}]}]}`；`scheduledAt` 直接来自 `TaskCalendar.upcoming`，分类仅描述现状、不修改任务；`everyMinutes` 为 `interval-unaffected`；非法时区回退本机并带 `timezone-fallback`；错误 `invalid-days/task-not-found`。
- **V-23 全局 Look 库导入/导出包**：`POST /video/look-library/pack/export {parent,overwrite?}` 创建 `DesireLookLibrary-<UTC>/`（schema `desire-video-look-library-pack/1`：`manifest.json`/`looks.json`/`luts/<sha256>.cube`，上限 100 Look、单 LUT 4MB、总 LUT 16MB、manifest 64KB、looks 1MB；不写绝对路径/工程数据）；`POST /video/look-library/pack/preview {packURL}` 只读校验 schema/哈希/LUT/路径并返回 `{ok,planID,packHash,libraryFingerprint,capacityRemaining,canApply,counts:{new,identical,conflict,invalid},entries[{index,name,status,code?,existingLookName?,lutSHA256?}]}`；`POST /video/look-library/pack/apply {planID,confirm:true,confirmReplace?,resolutions?:[{index,action:"skip"|"rename"|"replace"}],expectedPackHash?}`（replace 需 `confirmReplace:true`；先校验再装 LUT 资产→原子写库，失败回滚并清理新 LUT；一步 undo）；`POST /video/look-library/pack/undo {}` 恢复导入前库快照并删除本次新增且不再被引用的 LUT（apply 后库又被修改返回 `undo-stale`）。错误 `invalid-schema/unsupported-version/invalid-manifest/pack-too-large/looks-too-large/too-many-looks/pack-hash-mismatch/looks-hash-mismatch/duplicate-in-pack/invalid-name/neutral-grade/invalid-grade/lut-missing/lut-invalid/lut-too-large/total-lut-too-large/path-traversal/symlink-rejected/empty-library/file-exists/read-failed/write-failed/capacity-exceeded/confirm-required/replace-confirm-required/plan-not-found/stale-plan/nothing-to-import/invalid-resolution/undo-unavailable/undo-stale/path-invalid`；既有工程 Look 包 `/video/color-look-pack/*` 语义不变；DEBUG `POST /diag/video-look-library-pack/reset`。
- **I-22 批量水印逐图参数覆盖**：`POST /image/batch-watermark/override {jobID,itemID,params:object|null}`（`null` 清除；仅作业非运行态可编辑，运行中 `job-active`；完成项 `item-done`；空文本/坏图片路径返回 `invalid-override`；保存前校验 + `.bak`/读回）；`POST /image/batch-watermark/override/clear {jobID,itemID?}`（缺省清全部，返回 `{ok,cleared}`）；`POST /image/batch-watermark/base-operation {jobID,params}`（只更新无覆盖项的基础参数，返回 `{ok,affectedCount}`）；`GET /image/batch-watermark/manifest?jobID=` 每项新增 `effectiveSource:custom|batch` 与 `effectiveParams`（manifest schema `image-batch-watermark/2`，解码兼容 `/1`）；处理/补跑按 `override ?? operation` 生效，非法 override 使该项失败 `invalid-override` 零输出；其他错误 `item-not-found/manifest-not-found/read-failed/manifest-write-failed/invalid-input`。
- **O-24 XLSX 工作表/工作簿保护**：`GET /spreadsheet/sheets?path=` 每表新增 `protected`，顶层新增 `structureProtected`（`workbookProtection lockStructure`）；`POST /documents/spreadsheet/sheet-op` 对受保护表（rename/duplicate/delete/move/hide/unhide 及其源表/涉及表）或 `lockStructure=1` 下所有结构操作返回 `code:"sheet-protected"` 零写无备份；`POST /documents/xlsx/conditional`、Agent `editDocument`（xlsx 单元格/条件格式）对受保护表返回 `Error: sheet-protected` 零写；Viewer 打开受保护表显示只读锁条、禁用编辑/结构/条件格式按钮，`saveWithResult` 在备份前拒绝 `sheet-protected`；写回保留原 `<sheetProtection>`/`<workbookProtection>` XML，不校验/不解除密码；原有 sheet-op/conditional 响应字段保持。
- **P-23 运营日历 ICS 导入对照与只读外部层**：`POST /promotion/calendar/ics/import/preview {path}` 只读解析（RFC 5545 子集：折行、TZID/UTC/floating、`VALUE=DATE`、`DURATION`；`RRULE/RDATE/EXDATE/RECURRENCE-ID` 不展开计入 `skippedRecurrence`；≤2MB/5000 事件）并对照本地日历，返回 `{ok,sourceName,sourceSHA256,generatedAt,counts:{parsed,matched,conflicts,new,invalid,skippedRecurrence},matched[],conflicts[{...conflictKind:same-title-different-day|time-overlap|same-day-different-title,relatedLocalEntries}],new[],invalid[],skippedRecurrence[],warnings[]}`；`POST /promotion/calendar/ics/import/apply {path,confirm:true}` 将合法事件存为独立只读外部层文件 `<dataDir>/storage/Promotion/calendar-external.json`（schema `desire-promotion-external-calendar/1`，`.bak` + 读回，失败原层不变），不修改本地条目；`GET /promotion/calendar/external` 返回 `{ok,layer:{schema,sourceName,sourceSHA256,importedAt,events[]}|null}`；`POST /promotion/calendar/external/clear {confirm:true}` 清除活动层（保留 `.bak`，活动文件缺失时 `empty-layer`）；错误 `path-invalid/read-failed/ics-too-large/too-many-events/invalid-ics/no-events/confirm-required/write-failed/empty-layer`；外部事件仅在日历以只读徽标显示（`promotion.calendar.showExternalLayer`），不参与提醒/冲突改期/Agent 发送；DEBUG `POST /diag/promotion-ics-import/reset`。

## v0.9.52 新端点与字段（2026-12-24）

- **B-25 阅读列表迁移/导入导出与安全清空**：`POST /reading-list/export {path,scope?:all|filtered|unread,format?:json|html,query?,filter?:all|unread|offline,tag?,overwrite?}` 写出 `.desire-readinglist`（schema `desire-readinglist/1`，字段白名单：title/url/savedDate/isRead/summary/tags/urlHash；不含离线副本/进度/内部 id；已存在默认 `file-exists`）或 Netscape HTML（`ADD_DATE`/`TAGS`/`DESIRE_READ`/`DESIRE_SUMMARY`）；`POST /reading-list/import/preview {path}` 只读分类 `new|duplicate|conflict|invalid`（返回 `planID/packHash/storeFingerprint/counts/entries`，零写）；`POST /reading-list/import/apply {planID,confirm:true,resolutions?:[{index,action:skip|replace}]}`（缺 confirm `confirm-required`；冲突默认 skip，replace 只更新 title/tags/summary 保留 id/isRead/progress/cachedFile/savedDate；过期 `stale-plan`；全跳过 `nothing-to-apply`；一次内存 undo）；`POST /reading-list/import/undo {}` 恢复精确快照（重启后 `undo-unavailable`）；`POST /import/preview` 增加 `readingList` 计数、`POST /import/run` 增加 `readingList?:bool` 与 `readingListImported/readingListSkipped`（Safari `com.apple.ReadingList` 导入阅读列表而非书签树）；DEBUG `POST /diag/reading-list-pack/reset`。
- **A-23 技能开关与停用门禁**：`GET /skills` 每行新增 `enabled`、顶层新增 `disabledCount`（`skills` 仍列全量，供历史/契约/效果报告/UI）；`POST /skills/enabled {name,enabled}` 本地启停（未知技能返回 `error`；幂等；`desire.skills.disabled` 持久化，不删文件/不改同步与效果报告）；停用技能从提示词 `<skills>`、`useSkill`/`listSkills`、重复指令直通、工具精简与子代理技能列表中隐藏；`useSkill` 对停用技能返回 `Error: Skill '<name>' is disabled…`；DEBUG `GET /diag/skills-section` 返回当前启用技能生成的 `<skills>` 段与字符数。
- **F-23 DPP Studio 草稿库管理与草稿对比**：`POST /dpp/studio/drafts/compare {a,b}` 只读对比两份本地草稿（复用适配器历史 diff：`hosts/pathPrefixes/protocol/metadata/download/riskFlags/summary`；任一侧协议不可解析返回 `protocolUnreadable:true` + `issues` + `hosts:null`；不返回草稿正文/notes）；`POST /dpp/studio/drafts/cleanup {confirm:true}` 仅删除 `dpp-studio-drafts` 下损坏/无效草稿文件（有效草稿与已安装适配器不动；缺 confirm `confirm-required`；返回 `removed`）；`GET /dpp/studio/drafts|detail|save|discard|diff` 字段不变。
- **W-24 定时任务原地编辑与无损更新**：`POST /agent/tasks/update {id?|name, newName?, prompt?, minutes?|hour+minute(+weekday 1=Sun…7=Sat,+monthlyDay 1–28)|onceAt?, enabled?, timeZone?, chainTo?, dependsOn?, contextPackIDs?, deferQuiet?, retries?, dailyTokenBudget?, trigger?:object|null}` 白名单原地更新（保留 id/createdAt/运行态/profileID/containerID/builtin/jobTemplate；同 kind webhook 保留 token/签名密钥/时间戳/轮换宽限，换 kind 清旧签名并按需生成新 token；改名同步重写其它任务 `chainTo/dependsOn` 引用并用 `TaskDAGCore` 校验图；一次 `save()` 一次配置历史捕获；失败零写）；错误码 `task-not-found/builtin-read-only/invalid-name/invalid-prompt/name-conflict/invalid-recurrence/graph-invalid/invalid-input`；响应不含 webhook token/密钥。
- **V-24 VideoPro 未命名草稿按会话隔离与草稿恢复清单**：未保存工程草稿键改为 `untitled-<sessionID>`（工程文件=路径键不变），旧全局 `untitled` 草稿由首个无己键会话在 init 一次性迁移（读旧→写新→删旧）；`POST /video/edit {"action":"draft"}` 新 `op`：`list`（仅元数据 `{ok,currentKey,corruptCount,drafts:[{keyHash,title,modified,bytes,corrupt,current,projectPath?}]}`，不返回 `.dtl` 正文）、`open {keyHash}`（载入到当前会话为内存工程、`projectFileURL=nil`、不写工程文件；缺失 `Error: draft-not-found`）、`delete {keyHash}`、`cleanup`（仅删无法解析的 `.dtl`，返回 `removed`）；`VideoProDrafts/index.json` 为旁路元数据索引（损坏可忽略/重建）。
- **I-23 批量修图逐图参数覆盖与取消后恢复**：`POST /image/batch-edit/override {jobID,itemID,operation:{format,quality?,longEdge?,cutout?,presetName?,filterRaw?,adjustJSON?}}`（仅作业非运行态、item 非 done；运行中 `job-active`；done 项 `item-done`；参数非法返回细分码 `invalid-format/invalid-quality/invalid-long-edge/invalid-cutout-format` 并以 `reason` 携带）；`POST /image/batch-edit/override/clear {jobID,itemID}`；`POST /image/batch-edit/base-operation {jobID,operation}`（保留既有逐图覆盖，返回 `affected`）；`POST /image/batch-edit/resume {jobID}` 取消后起新 Job 只重跑 `cancelled/pending` 项（新 Job `retryOf` 原 job，`resumed/kept`；done 产物不重跑；无剩余 `no-remaining-items`）；`GET /image/batch-edit/manifest` 新增 `version`、每项 `override/effectiveSource/invalidOverrideCode` 与 `errorCode:"invalid-override"`（无效 override 项运行时失败零输出）；manifest v2 兼容读取 v1。
- **O-25 XLSX 删除工作表引用安全改写**：`POST /documents/spreadsheet/sheet-op` 既有 `op:"delete"` 新增 `rewriteReferences?:bool`（默认 false 保持 `formula-reference` 拒绝）：为 true 时把其它工作表 `<f>`/CF/DV 公式、workbook `definedName`、table 公式中对被删表的引用（单格/区间/引号/大小写/3D 含被删表）改写为 `#REF!`（字符串字面量/外部引用/已有 `#REF!` 不动，未闭合字符串 `formula-syntax`），图表/透视等不支持载体 fail-closed `formula-unsupported` 零写；成功响应新增 `formulaRewrite:{rewrittenReferences,formulaElements,definedNames,tableFormulas,conditionalFormulas,validationFormulas,changedParts}`；新 `op:"delete-preview"` 只读返回 `{ok,referencingParts,referenceCount,unsupported?,truncated?}`。
- **P-24 运营账号健康检查结果持久化**：`GET /promotion/accounts/health` 返回本机持久化健康记录 `{ok,count,loadWarning?,records:[{accountID,host,state,detail,code?,contextMode?,bindingHashPrefix?,checkedAt,stale}]}`（按 accountID+host 合并、≤200 条、detail 截断、只存元数据不含 Cookie/container）；`POST /promotion/accounts/health/clear {confirm:true,account?}` 清除单账号或全部（缺 confirm `confirm-required`）；`POST /promotion/accounts/health/check {accountID,host}` 在账号隔离容器执行一次只读健康检查并落盘（不发布；未知账号 `no-such-account`；未知 host/缺参 `invalid-input`）；文件 `<dataDir>/storage/promotion.accountHealth.json`（`.bak`+读回+损坏回退）；删除账号自动清理其记录。

## v0.9.53 新端点与字段（2026-12-25）

- **B-26 书签可移植导出/导入保真与合并标签保留**：`POST /bookmarks/export {path,format?:json|csv|html,overwrite?}` 写出可移植文件（JSON schema `desire-bookmarks/1` 含 title/url/folder/tags/added + checksum，CSV 5 列 title,url,folder,added,tags，HTML 带 `TAGS` + `ADD_DATE`；已存在默认 `file-exists`，`overwrite:true` 才覆盖）；`POST /bookmarks/import/preview {path}` 自动识别 JSON/CSV/HTML 并只读分类 `new|duplicate|conflict|invalid`（冲突含 differences/withinFile；返回 `planID/planHash/sourceFormat/storeFingerprint/expiresAt/counts/entries`，零写）；`POST /bookmarks/import/apply {planID,planHash,confirm:true,resolutions?:[{index,action:"skip"|"merge"}]}`（缺 confirm `confirm-required`；冲突默认 skip，merge 并集 tags、更新非空标题并保留既有 id/folder；过期/树变动 `stale-plan`；全跳过 `nothing-to-apply`；一次内存 undo）；`POST /bookmarks/import/undo {}` 恢复精确书签树快照（树已变动返回 `undo-conflict`，重启后 `undo-unavailable`）；既有 `mergeImportedTree`/`mergeImported` 合并时保留 tags 与 added；其他错误 `invalid-input/invalid-entry/invalid-pack/checksum-mismatch/too-large/too-many/empty-pack/path-invalid/read-failed/write-failed/plan-not-found/invalid-resolution`。
- **A-24 记忆 JSON 备份导出/导入统一（P0 旗舰）**：`GET /memory/export` 响应新增 `"format":"json","schema":"desire-memory/1"`（兼容旧 `{profile,facts}` 对象形态）；`GET /memory/export?inline=1` 返回 `{ok,format,schema,json,bytes,count}`（`json` 为字符串化备份）；`POST /memory/import/preview` 接受 `json` 参数（或 `path` 指向 `.json`/内容首字符 `{`/`[` 自动识别）并走既有 A-16 预览/计划/apply/undo 流，响应新增 `sourceFormat`/`schema`/`profile`；`desire-memory/1` 支持 checksum 校验，兼容旧对象 `{profile?,facts}` 与裸数组；失败码新增 `invalid-json/unsupported-schema/invalid-pack`；`POST /memory/import/apply`、`/memory/import/undo` 流不变；AgentMemoryView 工具栏 Export 菜单新增 Export JSON Backup…（`memory.export.open`）。
- **F-24 DPP 适配器本地 Ed25519 签名导出包**：`GET /dpp/signing-key` 返回本机签名密钥公开信息 `{ok,exists,trustedSelf,fingerprint?,publicKeyBase64?}`（绝不返回私钥）；`POST /dpp/signing-key {action:"ensure"|"rotate",confirm?}` 创建/轮换本机签名密钥（rotate 需 `confirm:true`；新 fingerprint 自动写入信任为 `This Mac`；失败 `vault-unavailable/confirm-required/invalid-input`）；`POST /dpp/adapters/export {name,path,overwrite?,signed:true}` 导出带 Ed25519 签名的适配器包（envelope `payload/signature/publicKey/keyFingerprint`，响应新增 `signed:true,fingerprint,keyFingerprint,publicKeyBase64`；缺密钥 `signing-key-missing`；未传 `signed` 保持旧行为）；`DPPPublisherTrustSheet` 顶部新增 My Signing Key 卡片（`dpp.mySigning.*`）。
- **W-25 定时任务配置 JSON 往返补全与迁移包触发恢复**：任务导出/导入升级为 schema `desire-tasks/2`（兼容 `desire-tasks/1` 与旧 `{"tasks":[…]}`）：全字段往返（isEnabled/builtin/jobTemplate/retryLimit/dailyTokenBudget/timeZone/deferInQuietHours/chainTo/dependsOn/contextPacks 按名/toolAllowlist 等），trigger 仅 `deeplink` 导出（folder/feed/webhook 标记 redacted），旧 v1 行强制 `isEnabled:true`；`POST /agent/tasks/import` 走批量 `importPortable` 校验（非法复发/内置名/改名引用、DAG 环整批拒绝 `dag-invalid` 零写；缺引用/坏时区/未知模板记录 warnings 不阻断），响应扩展 `{ok,added,skipped:[names],details:[{name,reason}],warnings}`；导入恢复 deeplink trigger 并 `TaskTriggerCenter.reload()`；`AutomationPackService.apply` 恢复 deeplink trigger 并 reload。
- **V-25 VideoPro 导出队列持久化、重启中断标记与队列管理**：队列条目持久化到 `video.exportQueue`（schema `desire-video-export-queue/1`，≤20 条、单 payload 1.5MB、文件 12MB、`.bak` + 损坏回退 `loadWarning:"corrupt-export-queue"`；最多保留取消项的 payload 供 requeue）；重启时 `queued/running → interrupted` 且不自动执行，`retryable:false`、`errorCode/guidance:"interrupted"`，尽力清理隐藏 partial 文件；`POST /video/edit {"action":"exportqueue"}` 新 `op`：`list` 新增 `loadWarning`、`requeue {job}`（仅 interrupted/cancelled 且 payload 可用，创建新 job `retryOf` 原 job；不可用 `requeue-unavailable`）、`clear-finished`（返回 `removed`）；`cancel` 对不存在/非运行态返回 `job-not-found`/`cancel-unavailable`；`GET /jobs` 的 `videopro` 来源条目可经 `POST /jobs/control?`/Job 详情取消（`JobControl` 新增 videopro 分支）；`MultiTrackEditorView` 导出区新增 Queue 按钮与 `VideoExportQueueSheet`（`video.exportQueue.*`）。
- **I-24 ImagePro 批量修图预设与统一预设包 v2 `batch` 段**：`GET /image/batch-edit/presets` 返回 `{ok,count,limit,presets:[{id,name,format,quality,longEdge?,presetName?,filterRaw?,adjustJSON?,cutout,recursive,createdAt}]}`；`POST /image/batch-edit/presets/save {name,operation:{format,quality?,longEdge?,presetName?,filterRaw?,adjustJSON?,cutout?},recursive?}`（同名更新保留 id；≤50 条；校验失败细分码 `invalid-name/invalid-format/invalid-quality/invalid-long-edge/invalid-cutout-format/preset-limit`: 等）；`POST /image/batch-edit/presets/delete {id|name}`；统一预设包 v2 新增 Optional `batch` 段（`Counts.batch`、`maxBatch 50`、`maxTotal 430`；旧包不含 `batch` 时 hash 不变，旧版读新包见边界文档）；`ImagePresetPackV2Service` export/preview/apply/undo/verify 纳入 batch；`ImageBatchEditSheet` 新增 Batch preset 菜单（保存当前为预设/套用/删除）。
- **O-26 XLSX 打印区域/页面设置解析与表格打印保真**：`GET /documents/xlsx/print-setup?path=&sheet=` 只读返回 `{ok,path,sheet,sheetName,setup:{printAreas[{ref,firstRow,firstCol,lastRow,lastCol}],titleRows,titleColumns,orientation,paperSize?,fitToWidth?,fitToHeight?,scale?,margins?,printOptions?,warnings},applied:{rowsIncluded,columnsIncluded,sectionCount,repeatedTitleRows,titleColumns,truncated,htmlBytes,warnings}}`（不返回单元格数据；支持 `_xlnm.Print_Area`/`_xlnm.Print_Titles`、引号/多区域、pageMargins/pageSetup/printOptions；错误 `invalid-input/not-xlsx/not-found/malformed-workbook/invalid-sheet`）；表格 Viewer 打印按 setup 生效（landscape/纸张/边距/缩放、网格线默认开、标题行/列重复、列字母+物理行号表头、多区域分页）；越界区域按已加载范围截断并写 warning。
- **P-25 运营指标导入旧→新 diff 预览、计划确认与一步撤销**：`POST /promotion/metrics/import/preview {text}` 只读分类 `unchanged/replace/append/invalid`（匹配帖子 + 旧快照 → after，返回 `planID/planHash/expiresAt/counts/entries[{rowIndex,postTitle,action,before?,after,notes,matchedPostID?}]/rows/matched/unmatched/skipped/errors/delimiter/truncated`，10 分钟 TTL，零写）；`POST /promotion/metrics/import/apply {planID,planHash,confirm:true}`（缺 confirm `confirm-required`；stale 校验帖子指纹 `stale-plan`；一次 undo 落盘 `promotion.metricsImportUndo`，返回 `{ok,imported,replaced,appended,unchanged,skipped,unmatched,failed,undoAvailable,planID,planHash,expiresAt}`）；`POST /promotion/metrics/import/undo {confirm:true}` 恢复受影响帖子的 metrics/metricHistory（指标已被改动返回 `undo-conflict` 零写；无可用 `undo-unavailable`）；`GET /promotion/metrics/import/undo-status` 只读 `{ok,undoAvailable,undoAvailableAt?,expiresAt?,importID?}`；旧 `POST /promotion/metrics/import` 字段保持并扩展 `action/before/after/notes/planID/planHash/expiresAt/counts/replaced/appended/unchanged/undoAvailable`；`PromotionMetricsImportSheet` 显示旧→新列/Action chips/Undo；DEBUG `POST /diag/promotion-metrics-undo/reset`。
