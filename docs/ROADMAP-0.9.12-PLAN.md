# v0.9.12 规划稿（2026-12-10）—— 出站闭环 · 说出去之前先让你看

> **状态**：**规划稿，待用户确认后开工**。分支 `feat/v0.9.12` 从 v0.9.11
> 发版提交 `10974989`（构建 652）切出；v0.9.11 tag 与资产仍由云端发布流程
> 生成，**tag 落定后把本稿基线改为 tag 指向的提交并复核一次**。
> **版本号**：0.9 段继续 → **0.9.12**（0.9.11 已进入发版流程，patch 顺延）。
> **主题分布**：①1 ②1 ③1 ④1 ⑤1 ⑥1 ⑦2 = **8 项**；⑧可靠性 1 项（灰度发布）；
> ⑨可发现性贯穿；可选轨 ⑩ DPP（出站契约/Studio，与 ③ 同一项）、⑪ Website
> （发版日清单 + 出站/PDF 隐私说明）、⑫ Rust（本版不新增，端上能力已够）。
> **已拍板（2026-12-10，用户四项选择）**：
> - **主方向**：**出站动作闭环**。把 0.9.11 的消费授权扩展成发信/发站内消息/
>   提交表单的统一出站授权：收件人、正文、附件预览，发送前显式确认，不自动
>   发送，保留本地审计记录。
> - **浏览器/融合**：**DPP 出站动作授权**。对页面声明的 `effects=outbound`
>   动作（send-message / submit / reply 等）显示收件人/正文预览，强制确认；
>   非 DPP 页面不猜测发送意图。
> - **专业编辑器**：**四项全做**——Video 多机位自动同步、PSD 保留更多图层
>   语义（组/蒙版）、DOCX 表格结构编辑、PDF 表单批量填充。
> - **可靠性**：用户未指定；本稿**建议**做**灰度发布/回滚**（release 资产
>   `rollout.json` + 客户端确定性分桶），不把诊断上传服务端挤进本版。
> **本版一句话**：让 Agent 能完成“把话发出去”的最后一步，但每一条出站消息
> 都能在发送前看清收件人、正文和来源；同时把多机位同步、PSD 组/蒙版、DOCX
> 表格结构和 PDF 表单批量填充补到日常可用。

---

## 报告证据地图

| 报告/文档 | 结论 | 本版采用/校正 |
|---|---|---|
| `docs/BROWSER-GAP-ANALYSIS-2026-12.md:222` G3 | **出站邮件/消息 MISSING**：只有 `.eml/.msg` 读取与系统分享；没有发送闭环 | ②/③ 做“显式确认后发送”，不做 SMTP 凭据、不自动发送 |
| 同报告 `:227` G8 | 通用页面动作撤销 PARTIAL；现有表单 undo 与 0.9.11 DPP undo | 本版不把任意 click 回滚当承诺；出站动作用“发送前确认”替代事后撤销 |
| 同报告 `:133` T3 | 扩展生态 PARTIAL：商店/原生消息/MV3 覆盖仍缺 | 本版不做；迁移/扩展留 0.9.13+ |
| 同报告 `:136` T7 | 迁移完整性 PARTIAL：自动填充/支付卡无导入 | 本版不做；PDF 表单批量填充不等于支付卡导入 |
| `apps/macos/Desire/Features/Agent/MailBridge.swift:4-5` | 只建**可见草稿**，绝不调用 send | ② 新增 `MailBridge.send`，只由 `sendEmail` 的显式确认路径调用 |
| `apps/macos/Desire/Features/Agent/ComposeEmailComposer.swift:5-10` | `composeEmail` 三条路径都只打开草稿 | 保留“draft 永不发送”；`sendEmail` 是独立危险工具 |
| `apps/macos/Desire/Features/Agent/BrowserToolProvider+Definitions.swift:1717` | `composeEmail` 明确 NEVER sends | 不作为发送路径；新增 `sendEmail` 与审批卡 |
| `apps/macos/Desire/Features/Agent/PageProtocol/DesireProtocol.swift:281-333` | `effects=outbound` 升 danger；`pageAction` 已走审批 | ③ 对 outbound 动作增加收件人/正文预览与强制确认（含完全访问） |
| `apps/macos/Desire/Features/Agent/AgentSessionStore.swift:4922` | 0.9.11 已有 `forceApproval` 购买路径 | 复用同一闸门模式，扩展到 outbound，避免复制两套审批 |
| `apps/macos/Desire/Features/VideoPro/MulticamCore.swift:10-13` | 多机位只有手动 `syncOffset` | ⑤ 新增自动音频对齐；手动偏移保留 |
| `apps/macos/Desire/Features/VideoPro/AudioAnalysis.swift:7` | 只有峰值分析（归一化用） | ⑤ 新增 RMS 包络/互相关，不复用峰值当同步 |
| `apps/macos/Desire/Features/ImagePro/PSDWriterCore.swift:10-30,115-140` | writer 只有扁平像素层，mask length 固定 0 | ⑥ 增加组记录（lsct）与蒙版 channel -2 |
| `apps/macos/Desire/Features/ImagePro/PSDLayerParser.swift:6-7,162-169,271` | parser 已能读组/蒙版 | ⑥ 以 parser 往返作为验收 |
| `apps/macos/Desire/Features/Office/DocxTableCore.swift:5-8` | 只解析已有表格；不改结构 | ⑦-1 增加插/删行、列、合并/拆分（简单表） |
| `apps/macos/Desire/Features/Browsing/PDFWorkbenchModel.swift:169-235` | 表单只支持逐字段写值 | ⑦-2 增加 JSON/CSV 批量填充、导出与保存新文件 |
| `apps/macos/Desire/App/UpdateChecker.swift:26-42,699-706` | stable/beta 检查齐全；无灰度比例 | ⑧ 增加 release 资产 `rollout.json` 与确定性分桶 |

> **核实先于规划（2026-12-10）**：以上 PARTIAL/MISSING 已用类型名/API 名/
> 字符串三种写法 grep 复核。特别校正两条旧说法：
> ① 0.9.9 的定时唤醒只覆盖到期的定时任务/页面监视，不等于通用后台作业
> 执行；0.9.12 不把“关闭应用后跑任意长任务”当作已完成。
> ② `composeEmail` 的系统邮件草稿是**安全边界**，不是“发送功能”；本版新增
> `sendEmail` 时不能顺手把 compose 改成发送。

## 跨条目原则

1. **出站永远不自动**：`sendEmail`、DPP `effects=outbound`、表单提交都必须
   交互确认；即使 Agent 在完全访问档、即使收件人在信任列表，也不自动发送。
   信任列表只减少“陌生收件人”提示，不跳过确认。
2. **发送前看清**：审批卡显示渠道、收件人、主题/正文预览、附件名、页面
   host/action；正文/附件内容只在内存预览，不写审计账本。
3. **只发用户能看见的东西**：邮件只走系统 Mail.app 的已配置账户；不做 SMTP
   凭据、不内置邮件服务、不绕过 Mail 的发送队列。Mail 不是默认客户端时
   明确失败并建议 `composeEmail` 草稿，不假装发送。
4. **DPP 只认声明**：非 DPP 页面不检测“看起来像发送”的按钮；DPP 只对
   `effects=outbound`（或声明为 danger 且语义为出站）的动作弹出发送卡。
5. **可审计、可拒绝、不可悄悄重试**：账本记录状态/渠道/收件人/host/时间/
   主题，不存正文；发送失败不自动重试（避免重复发信）。
6. **专业编辑器的诚实子集**：PSD 只增加组/蒙版，不宣称调整层/文字层完整；
   DOCX 只做简单表结构；PDF 只做批量填值/导出，不做签名/flatten；多机位只
   做自动偏移，不做实时多画面。
7. **旧数据安全**：所有新 Codable 字段 Optional/默认值；旧 `.dtl`、`.psd`、
   `.docx`、PDF、outbound 文件可读；不重写未编辑内容。
8. **证据先于 UI**：每项先做 Foundation-only Core/harness，再接 Store/桥/UI；
   新工具进 `toolDefs`，新端点进 `ep()` 与路由清单；三语/AX/SettingsSearch
   同步；每项独立 commit。

## 0. 主题地图与范围守卫

| # | 主题 | 现状 | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础 | 安全/DPP/购买指示齐全；无出站动作提示 | **①-1 出站动作指示**（页面有 outbound 动作时） | 迁移向导、扩展商店 |
| ② | Agent 基础 | 购买授权/账本/审批齐全；`composeEmail` 只开草稿 | **②-1 sendEmail + 出站政策/账本/历史工具**（旗舰） | SMTP、团队发信策略 |
| ③ | 融合 | DPP 动作审批/购买卡/undo 齐全；outbound 只有 danger | **③-1 DPP 出站预览 + 强制确认**（旗舰） | DPP 批量发送/收件人目录 |
| ④ | 替人干活 | 定时任务/后台禁买齐全；后台可打开草稿 | **④-1 后台/定时回合禁发 + 草稿交接** | 队列式出站审批 |
| ⑤ | VideoPro | 多机位手动偏移/切换/拍平齐全 | **⑤-1 音频自动同步** | 实时多画面、时间码 |
| ⑥ | ImagePro | PSD 8-bit 像素层导出；parser 已读组/蒙版 | **⑥-1 PSD 组/蒙版语义** | 调整层/文字层/16-bit/CMYK |
| ⑦ | 办公能力 | DOCX 单元格文字、PDF 单字段表单齐全 | **⑦-1 DOCX 表格结构；⑦-2 PDF 表单批量填充** | 复杂合并、PDF 签名/flatten |
| ⑧ | 可靠性 | stable/beta、回滚、差量齐全；无灰度比例 | **⑧-1 rollout 资产 + 客户端分桶**（建议） | 诊断上传服务端、XCTest target |
| ⑨ | 可发现性 | 三语/搜索/What's New 流程 | 新设置/工具/桥端点全登记 | 日文 UI、站点 FAQ |

**必做**：①-1、②-1、③-1、④-1、⑤-1、⑥-1、⑦-1、⑦-2、⑧-1（七主题
各至少一项；⑦ 两项）。**核心不裁**：出站永远确认、后台禁发、DPP outbound
强制确认、账本不存正文/附件内容、Mail 非默认时明确失败。

**容量不足的裁剪顺序**（从后往前）：
1. ⑧-1 灰度只做 Core/harness，不做 release 资产/UI；
2. ⑦-2 PDF 只做 JSON 批量填充，不做 CSV/导出（或整项延后）；
3. ⑦-1 DOCX 只做插/删行，不做列/合并；
4. ⑥-1 PSD 只写组，不写蒙版；
5. ⑤-1 自动同步只保留手动偏移（本版不交付）；
6. ⑧-1 整项延后。

**不裁**：出站确认卡、收件人/正文预览、后台/定时禁发、Mail-only 的诚实
边界、PSD/ DOCX/PDF 的 `.bak` 或新文件保存、自动同步不覆盖手动偏移。

**不做**：
- 自动发送/定时直发/批量群发；SMTP 账户、邮件 API、第三方发信服务；
- 从网页自动抓取通讯录、猜收件人、把 Bcc 改 To；
- 非 DPP 页面的“发送意图”识别（按钮文字/OCR/启发式）；
- 发送失败自动重试（可能重复发信）；发送后“撤回”承诺（邮件协议不支持）；
- 完整 Photoshop 兼容（调整层/智能对象/文字层语义/CMYK/16-bit 全量）；
- DOCX 嵌套表/复杂合并/跨页行高重排；
- PDF 数字签名、证书、表单 flatten（本版只填值与导出）；
- 多机位实时多画面/时间码同步/自动剪辑决策；
- 灰度百分比的服务端远程调控（本版只用 release 资产 + 客户端分桶）；
- Passkeys/公证/扩展商店/Web Push/DRM、日语 UI、Windows/iOS 独立浏览器。

---

## 一、Agent：sendEmail 与出站政策/账本（②-1，旗舰）

### ②-1 Outbound policy, sendEmail and ledger

**用户场景**：用户说“把这封邮件发给张三，说明周五的会议改到三点”。Agent 可
以写正文、带上工作区附件，但 Desire 在发送前把收件人、主题、正文预览、附件
和来源页面展示出来；用户点“Send Email”才真正交给 Mail 发出。发出去后本地
账本留下一条“发给了谁、什么时候、什么主题、成功/失败”，但不保存正文。

**现状依据（MISSING/PARTIAL）**：
- `composeEmail` 是唯一邮件工具，三条路径都只打开草稿
  （`ComposeEmailComposer.swift:5-10`）；`MailBridge.compose` 明确不 send
  （`MailBridge.swift:4-5`）。
- 没有 `sendEmail`、SMTP、发件账本、收件人名单或发送限频。
- 现有 `forceApproval` 只服务购买的 `place-order`
  （`AgentSessionStore.swift:4922`）；需要把同一闸门扩展为出站。
- 现有 `AgentActionRecord` 只覆盖文件/Office/workflow/download，不记录出站。

**设计契约**：
- **OutboundCore（Foundation-only）**：
  ```swift
  struct Request {
      var channel: Channel        // email | dppAction
      var recipients: [String]
      var subject: String?        // email
      var bodyPreview: String?    // 只用于审批卡，最多 2000 字符
      var attachmentNames: [String]
      var host: String?
      var actionName: String?
      var pageURL: String?
  }
  struct Policy {
      var enabled: Bool = false
      var blockedRecipients: [String] = []
      var blockedDomains: [String] = []
      var hourlyLimit: Int = 20
      var dailyLimit: Int = 100
  }
  enum Decision { case notApplicable, requireApproval([String]), deny(String) }
  struct Record { channel, recipients, subject, host, actionName, status, createdAt }
  ```
  - `OutboundGuardCore.decide(request, policy, records, origin, now, calendar)`：
    - `origin == .background` → `.deny("scheduled/background turns cannot send")`；
    - blocked recipient/domain → `.deny`；
    - hourly/daily 已发数（status=sent）达到上限 → `.deny`；
    - 其余 → `.requireApproval(reasons)`；**永远不返回 allow**。
  - 收件人地址只做基础语法校验 + 头注入拒绝（复用 `ComposeEmailCore`）；
    DPP 没有明确收件人时 `recipients=[]`，审批卡写“recipient not declared”。
  - 限频只统计 `sent`；denied/failed 不占额度。
- **sendEmail 工具**（危险级）：
  - 参数：`to`、`cc`、`bcc`、`subject`、`body`、`attachments`、`dryRun`。
  - 校验/附件走 `ComposeEmailCore.plan`（工作区文件、≤25MB、头注入拒绝）。
  - `dryRun:true` 只返回预览，不弹审批、不记录。
  - 正常路径：`OutboundGuardCore` 通过后进入审批；审批卡显示收件人/主题/
    正文前 500 字/附件名；用户确认后才调用 `MailBridge.send`。
  - **只支持 Mail.app**：`MailBridge.send` 检查 Mail 是否可用/默认邮件
    客户端；不是 Mail 或不可用时返回明确失败，建议 `composeEmail` 草稿；
    不尝试 `mailto:` 发送，不存 SMTP。
  - 发送失败不自动重试；账本记 `failed` + 错误摘要（不含正文）。
  - 工具 defs 写清“never sends without interactive approval; Mail.app only”。
- **审批整合**：
  - `PendingToolApproval` 增加可选 `outbound: OutboundRequest?` +
    `outboundNotes`；`PendingApprovalSnapshot` 同步 Optional。
  - `AgentSessionStore` 在 gate 前为 `sendEmail`/DPP outbound 构建 request；
    `gate(forceApproval:)` 复用 0.9.11 的购买路径；完全访问也强制审批。
  - `ToolApprovalBar` 增加出站卡（与购买卡互斥）：渠道、收件人（最多 5 个）、
    主题、正文预览、附件名、host；按钮 `Send Email` / `Cancel`；不显示
    Always Allow / 站点级 / 批量。
- **账本/设置**：
  - `OutboundStore`（`@MainActor ObservableObject`）：本地 JSON，500 条上限；
    记录渠道/收件人/主题/host/action/status/time；**不存正文或附件内容**。
  - 设置 ▸ Agent ▸ Outbound：启用限频、小时/日上限、收件人黑名单、域名
    黑名单、最近记录、导出 CSV、清空（二次确认）。
  - `outboundHistory` 只读工具（period/limit）返回汇总与记录，不含正文。
  - 桥：`GET /outbound`、`POST /outbound/policy`、`POST /outbound/check`；
    **不提供**直接发送端点（发送只能走 Agent 审批）。
- **账本状态**：`sent` / `denied` / `blocked` / `failed`；失败记录错误码/摘要，
  不记录完整响应。

**实现拆解**：
1. `OutboundCore.swift`（模型/判定/账本汇总/CSV）+ harness。
2. `OutboundStore` + 设置页 + `outboundHistory` + SettingsSearch。
3. `MailBridge.send`（AppleScript send，仅 Mail） + `sendEmail` 工具 + defs。
4. 审批卡/`forceApproval` 接线；拒绝/失败/成功记账。
5. 桥 + fixture E2E（不真实发信，验证审批与拒绝路径）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 后台 deny；黑名单/域名；时/日上限边界；只统计 sent；收件人语法/头注入；空收件人 require；body 不落账本 |
| 工具 | `sendEmail dryRun` 不弹审批/不记账；真实调用弹卡；完全访问仍弹；拒绝后不调用 Mail；Mail 非默认明确失败 |
| 账本 | sent/denied/failed 状态；重启后保留；CSV 转义；500 上限 |
| E2E | fake Mail transport（测试注入）或审批前拒绝；桥 `/outbound` 汇总；`outboundHistory` 不泄露正文 |

**风险与回退**：
- Mail AppleScript 受 TCC 自动化权限影响；首次发送可能弹“Desire 想控制
  Mail”，用户拒绝时返回明确错误，不重试。Mail 发送是外部副作用，测试不能
  真发；用审批前拒绝/注入 transport 验证。
- 账本含收件人和主题（隐私）；只本地、不同步、不进诊断包；导出需用户显式。
- 回退：移除 `sendEmail`，`composeEmail` 草稿路径不变。

---

## 二、融合：DPP 出站动作授权（③-1，旗舰）

### ③-1 DPP outbound preview and forced confirmation

**用户场景**：页面声明了 `send-message`（IM 回复）或 `submit`（表单提交）。
Agent 调 `pageAction` 时，Desire 不只显示“pageAction / DANGER”，而是先把
动作名、站点、参数里的收件人/正文预览展示出来；用户确认后才会点击页面
按钮。完全访问档也不能静默发送。

**现状依据（PARTIAL）**：
- `ProtocolAction.effects` 的 `outbound` 已把风险升级为 dangerous
  （`DesireProtocol.swift:281-333`），但审批卡只有参数摘要。
- 购买 `place-order` 已有购买卡；其他 outbound 动作没有结构化预览。
- 后台回合目前可能把 pageAction 挂到无人看的审批；没有“出站禁发”语义。

**设计契约**：
- `OutboundGuardCore` 识别 DPP 出站：
  - 动作 `effects` 归一化为 `outbound`，且动作名不是 `place-order`（购买卡
    优先，避免双卡）；
  - 或动作名属于 `send-message`/`submit`/`reply`/`publish` 且 `danger=true`；
  - `OutboundRequest` 从 action params + args 提取：收件人键
    `to/recipient/email/user`，正文键 `text/body/message/content`，其余参数
    以“参数名 + 截断值”预览；最多 5 行/600 字符。
- 审批卡：
  - 标题“Outbound action”; 动作名、站点/frame host、effects；
  - 收件人（未声明则明确“recipient not declared”）；正文预览；
  - 来源页面 URL（截断 query）；
  - 按钮 `Allow Send`/`Cancel`；不出现 Always Allow/批量/站点长期允许。
- `AgentSessionStore` 的 gate 前构建 outbound request（同步，不读 DOM），
  `forceApproval` 覆盖完整访问；后台 origin 直接 deny，并写账本
  `blocked` + 工具消息。
- 限频按 policy 的 hourly/daily（与邮件共用账本）；同一 host/action 只按
  sent 计数。
- 执行成功写 `sent`；用户拒绝 `denied`；页面错误 `failed`；**不记录正文**。
- 不改变 DPP 执行步骤；不自动重试；不绕过 DPP danger 规则。
- 页面指示（①-1）：当前页 effectiveProtocol 有 outbound 动作时，地址栏显示
  `paperplane` 图标；popover 列出动作名与“发送需要确认”，明确“不是安全认证”。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | outbound 识别（effects/danger/动作名）；place-order 排除；收件人/正文提取；后台 deny；限频；不存正文 |
| 审批 | 完全访问仍弹 outbound 卡；卡片显示 host/action/recipients；无 Always Allow；拒绝不执行 |
| E2E | 本地 chat fixture：send-message 弹卡；拒绝后页面计数不变；批准后执行并账本 sent；后台回合 blocked |
| 回归 | 购买 place-order 仍走购买卡；普通 danger 动作仍普通审批；DPP undo/pageExtract 不回归 |

**风险与回退**：页面可通过 params 撒谎（正文/收件人）；卡片展示的是声明值，
不是验证后的真实收件人；文案必须写“来自页面声明”。非 DPP 页面不识别。
回退：移除 outbound 卡，回到普通 danger 审批；购买卡不受影响。

---

## 三、浏览器：出站动作指示（①-1）

**设计契约**：
- `Toolbar` 在 `effectiveProtocol.actions` 存在 `effects=outbound` 动作时显示
  `paperplane` 小图标（固定占位，不挤压地址栏）；help/AX：
  “This page declares outbound actions — sending requires confirmation.”
- 点击图标显示 popover：动作名列表（最多 8 个）+ “Actions can send messages,
  submit forms or publish; Desire asks before each.”
- 不显示未声明动作；不对普通页面猜测；不替代安全指示；不改变布局宽度。
- 三语/AX；无新设置项。

**验收**：fixture chat/forms 页出现；普通页不出现；AX label；窄窗不抖动。

---

## 四、替人干活：后台/定时回合禁发（④-1）

**设计契约**：
- `OutboundGuardCore.decide(origin:.background)` 先于任何审批，返回 deny；
  `sendEmail`、DPP outbound、`composeEmail` 均不允许后台发起。
- 工具消息明确：“This turn was started by a scheduled task; outbound actions
  require an interactive window.”
- 账本 `blocked`，taskName 若可获取则记录；通知走既有 ProactiveNotification
  （不弹审批卡）。
- 用户在任务运行中手动开新回合（origin=.user）可以正常发送；旧 system 回合
  仍禁发。
- 不新增“任务允许发送”开关；本版一律禁发。

**验收**：harness origin 分支；模拟定时回合调用 sendEmail/DPP send-message
不产生发送、不挂审批、账本 blocked；普通用户回合不变。

---

## 五、VideoPro：多机位自动同步（⑤-1）

**现状依据**：`MulticamCore.Angle.syncOffset` 只有手动值（`:10-13`）；
`AudioAnalysis` 只算峰值；`WaveformSampler` 采集 400 桶 min/max，不是对齐
算法。0.9.11 的手动偏移/切换/拍平已交付。

**设计契约**：
- `MulticamSyncCore`（Foundation-only）：
  ```swift
  struct Envelope { var samples: [Float]; var sampleRate: Double }
  struct Offset { var seconds: Double; var confidence: Double }
  static func estimate(reference: Envelope, candidate: Envelope,
                       maxLag: Double = 10, minConfidence: Double = 0.45) -> Offset?
  ```
  - 输入为单声道 RMS 包络（约 50 Hz，取前 60 秒）；归一化均值/方差，做
    ±maxLag 的互相关，取峰值；返回秒偏移 + 归一化置信度（0…1）。
  - 低置信度/静音/时长为 0 → nil；不猜。
- `MulticamAudioSync`（app 侧，AVFoundation）：
  - 每个机位用 `AVAssetReader` 读前 60 秒单声道浮点，按 20ms 窗算 RMS；
    复用/扩展现有音频读取逻辑，不复制 `AudioAnalysis` 的峰值实现。
  - 以第一个机位为基准，返回每个机位的相对 offset；**只由 UI 的
    “Auto Sync” 按钮触发**，显示进度/取消；成功后一次 commit（一次 undo）。
  - 置信度低于阈值/无音轨的机位保持手动值，并在结果里列原因；不覆盖用户
    已设置的手动偏移（除非用户确认“Replace offsets”）。
- UI：MulticamSheet 增加 `Auto Sync` 按钮；结果行显示 `±0.00s · 92%`；
  低置信度橙色；文案明确“自动同步只估偏移，不保证采样级对齐”。
- 不改 `flatten`/手动偏移语义；自动同步只是写 `syncOffset`。

**实现拆解**：`MulticamSyncCore` + harness（合成脉冲/噪声/平移）；音频读取
service；Sheet/进度；视频 fixture E2E（ffmpeg 生成两条有脉冲的音频，偏移
0.5s，断言估计误差 ≤80ms）。

**验收**：合成信号 ±10s 范围、0.5s 偏移、低置信度 nil、静音 nil；手动偏移
不被覆盖；拍平入点随同步更新；一次 undo；无音轨明确提示。

**风险与回退**：不同机位可能录到不同混音/噪声，自动对齐会错；低置信度
不写 + 手动覆盖是退路。不做实时多画面/时间码。

---

## 六、ImagePro：PSD 组与蒙版语义（⑥-1）

**现状依据**：writer 只输出扁平像素层，layer mask 长度固定 0
（`PSDWriterCore.swift:10-30,115-140`）；parser 已能读 `lsct` 组与
channel -2 蒙版（`PSDLayerParser.swift:6-7,162-169,271`）。0.9.11 已交付
8-bit 像素层导出。

**设计契约**：
- `PSDWriterCore.Layer` 增加 `mask: [UInt8]?`（灰度，画布尺寸）与组标记
  entries；`Document.layers` 改为 `[Entry]`：
  - `.groupStart(name, visible)` / `.groupEnd` / `.layer(Layer)`；
  - group start/end 记录 channel count 0，extra data 写 `lsct`（type 1/3）；
  - layer mask data 写 20 字节（top/left/bottom/right + default/flags），
    channel -2 写画布尺寸灰度；parser 读回 maskRect/mask。
- `PSDWriter` 构建：
  - 只对**成员连续**的组写 group start/end；成员不连续 → 拍平为
    `Group/Layer` 名称并 warning（不伪造组结构）；
  - 组可见性/名称保留；图层蒙版从 `document.masks` 写入；`maskInverted`
    若不能无损表达则烘焙/警告；
  - 调整层仍跳过并提示（不计入“完整 PSD”承诺）。
- 验收：导出 → `PSDLayerParser` 读回 group count/名称/可见性、mask 尺寸/
  像素；ImagePro 重新打开显示组/蒙版；非连续组有 warning；旧 PSD 无影响。
- 不做：调整层/文字层/智能对象/图层效果/CMYK/16-bit。

**风险**：PSD 组/蒙版的二进制细节多；以自身 parser 往返 + ImageIO 读图为
下限，Photoshop 兼容性不宣称。回退：组/蒙版写回退为 0.9.11 扁平模式。

---

## 七、办公：DOCX 表格结构与 PDF 表单批量填充

### ⑦-1 DOCX table structure editing

**现状依据**：`DocxTableCore` 只读解析（`:5-8`）；`DocxTextPatcher` 只替换
已有段落/单元格文字；无插/删行、列、合并。

**设计契约**：
- 新增 `DocxTableEditCore`（Foundation-only）：
  - 操作：`insertRow(after:)`、`deleteRow`、`insertColumn(after:)`、
    `deleteColumn`、`mergeHorizontal(row:col:span:)`、`splitHorizontal`；
  - 仅支持**简单表**：无嵌套表、无 vMerge 复杂结构、无内容控件/域；否则
    `unsupported` 明确失败；
  - 维护 `w:tblGrid/w:gridCol` 与 `w:tr/w:tc` 顺序；克隆行保留 `trPr/tcPr`
    与段落格式；空单元格写空 `<w:p/>`。
- `DocxTextPatcher` 增加 `tableOps`（一次解包/重打包）；写前 `.bak`、写后
  `unzip -t`；不改其他 part。
- UI：`DocxParagraphEditorView` 表格行菜单 Add/Delete Row/Column、Merge/Split
  Cells；确认破坏性操作；只对简单表启用；合并/拆分只做水平（垂直合并首版
  只读）。
- Agent `editDocument` 增加 `tableOps: [{op,table,row,col,span?}]`；桥同步。
- 不做：嵌套表、复杂垂直合并、跨页行高重排、样式主题重算。

**验收**：harness XML 变换（2×2 → 3×2 / 2×1 / merge 2 格 / split）；表格
外内容逐字不变；`.bak`/`unzip -t`；UI/Agent/桥一致；复杂表拒绝且不写文件。

### ⑦-2 PDF form bulk fill

**现状依据**：`PDFWorkbenchModel.formFields()` 只列字段（`:169`），
`setFormValue`/`setFormButton`/`setFormChoice` 逐字段写（`:209-235`）；无
批量导入/导出/校验。

**设计契约**：
- 新增 `PDFFormBulkCore`（Foundation-only）：
  - JSON `{values:{field:value}}` / CSV `field,value` 解析；
  - 字段名精确匹配；跳过签名/普通按钮/只读；checkbox/radio 接受
    `on/off/true/false/1/0`；choice 校验选项；未知字段/非法值收集为错误；
  - 输出 `FillPlan { assignments, skipped, errors }`，不直接碰 PDFKit。
- `PDFWorkbenchModel.applyBulk(plan)`：写文本/勾选/下拉；保持现有单选兄弟
  off 逻辑；标记 dirty；不覆盖只读；失败不写半套（先全部校验再应用）。
- UI forms pane：Import Values…（JSON/CSV）、Export Values…、错误清单、
  “Fill” 按钮；保存仍走现有另存流程（不 flatten、不签名）。
- 桥：`POST /pdf/form/bulk`（path + values/format + out?），`GET /pdf/form`
  回显字段；Agent 不新增工具（PDF 工具已有）。
- 不做：PDF 签名、证书、flatten、自动识别字段语义/OCR。

**验收**：JSON/CSV 解析；未知字段/只读跳过；checkbox/radio/choice；批量
应用后保存新文件；原文件不变；错误清单可读；旧单字段路径不变。

---

## 八、可靠性：灰度发布（⑧-1，规划建议）

**现状依据**：`UpdateChecker` 已有 stable/beta、差量、SHA-256、回滚
（`UpdateChecker.swift:26-42,699-706`）；无 release 比例/分桶。

**设计契约**：
- release workflow 在 publish job 上传可选资产 `rollout.json`：
  ```json
  { "version": "0.9.12", "percent": 25, "notes": "staged rollout" }
  ```
  缺失/非法 = 100%；资产随 release 更新，不重新构建。
- `UpdateRolloutCore`（Foundation-only）：
  - 安装 ID（首次启动生成、存本地）做 SHA-256 → 0…99 桶；
  - `percent` 0…100；`shouldOffer(bucket, percent)`；`percent=100` 恒 true；
  - 手动 “Check Now” 绕过分桶；自动检查只对命中桶提示；不自动安装。
  - 版本/渠道判定仍由 UpdateChecker 负责；rollout 只影响“是否提示”。
- `UpdateChecker` 拉 release 资产列表时找 `rollout.json`（可选，≤4KB），
  失败静默 100%；状态桥回显 `rolloutPercent/bucket/eligible`；设置页可显示
  “staged rollout” 只读状态（不暴露安装 ID）。
- 不做：服务端实时调控、强制升级、分桶灰度安装（只影响提示；安装仍是
  用户点击 + 验签）。

**验收**：harness 分桶确定性/0/100/非法 percent；fixture release with
rollout.json；未命中不提示但手动检查可见；缺失资产 100%；不改稳定/beta
逻辑；发版记录说明。

---

## 九、实施批次与依赖

| 批次 | 内容 | 依赖 | 产出 |
|---|---|---|---|
| A | `OutboundCore` + `OutboundStore` + harness | 无 | 纯逻辑/账本 |
| B | `sendEmail` + `MailBridge.send` + 审批卡 + 强制确认 | A | ②-1 |
| C | DPP outbound request/卡 + 后台禁发 + 页面指示 | A/B | ③-1/①-1/④-1 |
| D | `MulticamSyncCore` + 音频读取 + Sheet | 无 | ⑤-1 |
| E | PSD 组/蒙版 writer + UI 提示 | 无 | ⑥-1 |
| F | `DocxTableEditCore` + patcher + UI/桥 | 无 | ⑦-1 |
| G | `PDFFormBulkCore` + UI/桥 | 无 | ⑦-2 |
| H | `UpdateRolloutCore` + release 资产 + 设置/桥 | 无 | ⑧-1 |
| I | 可发现性/三语/What's New/CHANGELOG/docs/website | A–H | 收口 |
| J | 定向套件/harness/clean build/发版闸门 | 全部 | 发版 |

**建议顺序**：A → B → C（出站闭环先安全落地）→ D/E/F/G 并行 → H → I → J。
每项独立 commit；A/B/C 可拆 3 个；D–H 互不阻塞。

**依赖细节**：
- `sendEmail` 复用 `ComposeEmailCore` 的收件人/附件校验，不复制地址解析。
- DPP outbound 复用 0.9.11 的 `forceApproval` 和 `PendingToolApproval`，
  购买卡与出站卡按动作类型互斥。
- 多机位自动同步复用 `MulticamCore` 的 `syncOffset/flatten`，不新增时间线
  模型。
- PSD writer 的组/蒙版以 `PSDLayerParser` 往返验收；不碰 import 路径。
- DOCX 表格结构复用 `DocxTextPatcher` 的 zip/`.bak`/`unzip -t`。
- PDF 批量填充复用 `PDFWorkbenchModel` 的 setFormValue/setFormButton/
  setFormChoice，不复制 PDFKit 单选逻辑。
- rollout 只改 UpdateChecker 的提示资格，不改下载/验签/回滚。

## 十、统一验收矩阵

| 闸门 | 内容 | 通过标准 |
|---|---|---|
| harness | OutboundCore/OutboundGuardCore/MulticamSyncCore/PSD writer 组蒙版/DocxTableEditCore/PDFFormBulkCore/UpdateRolloutCore | 全绿；旧用例不回归；预计 +100–150 条 |
| 定向 E2E | outbound 拒绝/确认/后台禁发；DPP send-message fixture；多机位自动同步；PSD 组/蒙版往返；DOCX 结构；PDF 批量；rollout fixture | 每项独立脚本；不真实发信/不写用户文件 |
| 桥/路由 | `/outbound*`、`/pdf/form/bulk`、`/video/multicam` 扩展、文档端点 | `ep()` + 路由清单一致；不提供发送旁路 |
| 工具 | `sendEmail`、`outboundHistory`、`editDocument tableOps` 进 `toolDefs` | tool index ↔ defs 零差异 |
| UI | Outbound 设置/卡、DPP 指示、Auto Sync、PSD 提示、DOCX 菜单、PDF 导入 | 三语；AX；SettingsSearch；窄窗不竖排 |
| 旧数据 | 旧 `.dtl`/`.psd`/`.docx`/PDF/outbound 文件 | 可读/不崩；不重写未编辑内容 |
| 安全 | 完全访问仍确认出站、后台禁发、账本无正文、无 SMTP 凭据、PDF 不签名 | 逐条断言 |
| 构建 | Debug clean build 零警告；Release 发版时 | `xcodebuild ... clean build \| grep warning:` 为空 |
| 回归 | 购买授权、DPP undo、PSD 0.9.11 层导出、多机位手动、DOCX 单元格 | 相关定向套件全绿；190 按发版口径，不反射式跑 |

## 十一、开放问题（建议默认值）

1. **sendEmail 传输**：建议只支持系统 Mail.app，不做 SMTP/第三方 API；
   Mail 非默认时明确失败并引导 `composeEmail` 草稿。是否接受？
2. **出站限频默认**：建议 20 封/小时、100 封/天；用户可在 Outbound 设置
   调整；只统计成功发送。是否接受？
3. **账本内容**：建议本地保存收件人/主题/host/action/状态，不存正文和附件
   内容；导出 CSV 需用户显式。是否接受？
4. **多机位自动同步**：建议 ±10s、前 60 秒、50Hz RMS、置信度 <0.45 不写；
   手动偏移优先。是否接受？
5. **PSD 组/蒙版**：建议只保留连续组成员和非反向蒙版；不连续组拍平+警告；
   adjustment/text 仍不承诺。是否接受？
6. **DOCX 结构**：建议只做简单表的插/删行、列、水平合并/拆分；垂直合并/
   嵌套只读。是否接受？
7. **PDF**：建议批量填值/导出/另存新文件，不 flatten、不签名。是否接受？
8. **灰度**：建议 release 资产 `rollout.json` + 客户端分桶，只影响提示，
   不强制升级；手动 Check Now 绕过。是否接受？

> 以上为建议默认值；用户确认后写入「已拍板」，实施中不反复询问。

## 十二、已验证 backlog（不进本版，留候选）

- SMTP/第三方邮件 API、团队发信策略、发送失败自动重试/撤回。
- 自动发送/定时直发/批量群发；通讯录抓取。
- 任意页面 click 级回滚（只保证表单/DPP undo）。
- PSD 调整层/文字层/智能对象/图层效果/CMYK/16-bit 全量。
- DOCX 嵌套表/复杂合并/跨页重排。
- PDF 数字签名/flatten/OCR 字段识别。
- 多机位实时多画面/时间码同步/自动剪辑。
- 诊断上传服务端/工单系统；XCTest target；扩展商店/nativeMessaging；
  Passkeys/公证；Web Push/DRM；日语 UI；xlsx 公式求值。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- 定向 E2E：
- clean build：
- 190/agent-eval/perf（如跑）：
- 未跑项与原因：
- 裁剪项与原因：
