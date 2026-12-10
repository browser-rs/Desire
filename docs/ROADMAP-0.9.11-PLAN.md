# v0.9.11 规划稿（2026-12-10）—— 消费授权 · Agent 能买，但不由它做主

> **状态**：**已发版**（2026-12-10）。tag `v0.9.11` → 提交 `10974989`，
> 构建 **652**，云端 run
> [48503061046](https://github.com/browser-rs/Desire/actions/runs/48503061046)
> 四作业全绿；四资产 SHA-256 与 `SHASUMS256.txt` / GitHub API digest 一致。
> 分支 `feat/v0.9.11` 从 v0.9.10 发版提交 `dbc0aa0c` 切出；v0.9.10 tag
> 已发布，发版记录 `cd128229` 已合入 main。
> **实施记录**（提交 `26e94842`）：消费授权/账本 `PurchaseCore` + 审批卡 + 后台禁买；PSD
> `PSDWriterCore`/`PSDWriter`；多机位 `MulticamCore` + Sheet + 桥；DOCX
> `DocxTableCore` + 单元格编辑；DPP `DPPActionUndoCore` + `pageUndo`；诊断
> `DiagnosticsUploadCore` + Store + Sheet + 桥。**验收**：harness 5902/0；
> Debug clean build 零警告；v0.9.11 定向 E2E **22/22**；实际 Agent 购买流程
> 手动验证（限额拒绝 / 完全访问仍强制确认 / 后台禁买 / 账本记录）；诊断
> dry-run + 本地 HTTPS 端点上传；PSD 重新导入、多机位拍平+undo、DOCX 单元格
> 写回均通过。**发版资产**：arm64 全量 **64,715,582 B**、x86_64
> **67,485,042 B**；v0.9.10→v0.9.11 增量包 arm64 **7,767,555 B** / x86_64
> **7,768,802 B**。**190/agent-eval/perf 未跑**（发版 workflow 只跑 harness/
> Rust/双架构构建；如实记录）。
> **版本号**：0.9 段继续 → **0.9.11**（0.9.10 已进入发版流程，patch 顺延）。
> **主题分布**：①1 ②1 ③1 ④1 ⑤1 ⑥1 ⑦1 = **7 项**；⑧可靠性 2 项（DPP 动作
> 撤销、诊断上传）；⑨可发现性贯穿；可选轨 ⑩ DPP（动作撤销，与 ⑧ 同一项）、
> ⑪ Website（结算 profile/演示页 + 发版日清单）、⑫ Rust（本版不新增，端上
> 能力已够，不为凑轨造工具）。
> **已拍板（2026-12-10，用户四项选择）**：
> - **主方向**：**消费授权**。不是做一个“代付/代买”按钮，而是把“谁在买、
>   买什么、多少钱、是否超过用户授权”变成 Agent 执行前的硬闸门与可审计账本。
> - **浏览器/融合**：**DPP checkout 消费授权**。只对页面自己声明的 checkout
>   profile 做结构化金额/商户读取；非 DPP 页面不猜测金额、不伪造保护。
> - **专业编辑器**：**PSD 导出 + Video 多机位**。PSD 是 8-bit RGB 子集导出；
>   多机位是“同步偏移 + 切换点 + 拍平时间线”，不承诺实时多画面播放。
> - **可选/可靠性**：**DPP 动作撤销 + 诊断上传**。撤销只对适配包显式声明的
>   `undo` 生效；诊断上传只到用户自己配置的 HTTPS 端点，不内置厂商后端。
> **本版一句话**：让 `place-order` 从“一个需要点确认的危险动作”变成“带金额、
> 商户、限额、账本和后台禁买的消费授权闭环”，同时把 PSD 导出、多机位切换、
> DOCX 表格单元格、DPP 撤销与诊断上传这几块日常面补齐。

---

## 报告证据地图

| 报告/文档 | 结论 | 本版采用/校正 |
|---|---|---|
| `docs/BROWSER-GAP-ANALYSIS-2026-12.md:223` §4.3 G4 | 结账/消费授权 **MISSING/P1**：无 checkout/purchase/pay 工具；支付字段敏感锁定；成本预算只管 token；缺金额确认/商户白名单/单笔与日限额 | **③-1 旗舰**；只做 DPP 结构化结算，不碰支付字段、不存卡号 |
| 同报告 `:181`、`:214` | “事务闭环（购物/预订/邮件/日程）”落后；通用工具无消费授权层 | ①/②/④ 三项围绕同一授权闭环，不新增“代付”能力 |
| `docs/DPP-PROTOCOL.md:451` | checkout profile 契约只有 steps、cart/orderSummary view、`place-order`（danger） | ③-1 把 orderSummary 的 `total/currency/merchant` 变成**可校验的购买意图** |
| `docs/DPP-PROTOCOL.md:504-514` | `place-order` 走 danger 强制审批，但审批卡只有工具参数摘要 | ③-1 在审批前读取订单摘要并展示；审批仍不可被“始终允许”绕过 |
| `apps/macos/Desire/Features/Agent/PageProtocol/DesireProtocol.swift:271-333` | `ProtocolAction` 有 effects/danger/run，无金额、商户、逆操作字段 | 增加 `undo`（可选）与结算意图检查；不把金额写进 action 声明让页面自证 |
| `apps/macos/Desire/Features/Agent/Components/ToolApprovalBar.swift:14` | 审批卡展示工具名、风险、参数摘要、站点/框架 scope；danger 禁用 Always Allow | ②/③ 给审批卡加“购买卡”：金额、币种、商户、限额状态 |
| `apps/macos/Desire/Features/Agent/AgentSessionStore.swift:4755` | `effectiveRisk` 只按动作声明与步骤语义升到 dangerous | 购买闸门必须在审批**之前**读订单摘要；不能让模型用参数自报金额 |
| `apps/macos/Desire/Features/Agent/TurnGuard.swift:16` | `TurnOrigin` 已有 `user/system`；定时任务走 `.system` | ④-1 后台回合禁买，不依赖“面板刚好开着” |
| `apps/macos/Desire/Features/ImagePro/PSDLayerParser.swift:4` | PSD **只读子集**：8/16 位 RGB、raw/RLE/ZIP、图层/组/蒙版；调整层/智能对象/文字不承诺 | ⑥-1 新增**写**子集；不宣称与 Photoshop 完全兼容 |
| `apps/macos/Desire/Features/ImagePro/ImageEditorSession.swift:164` | PSD 打开走 `PSDLayerParser`，失败回退 ImageIO 合成图 | 导出后可用同一解析器做往返验收 |
| `apps/macos/Desire/Features/ImagePro/ImageEditorSession.swift:1038` | 导出只走 `ImageTransforms.save`（PNG/JPEG/HEIC/TIFF），无 PSD 分支 | ⑥-1 在导出路由加 PSD writer |
| `apps/macos/Desire/Features/VideoPro/TimelineCore.swift:539` | `Project` 只有 sources/markers/canvas/tracks；`Track` 只有 text/video/audio；无多机位模型 | ⑤-1 新增 `MulticamCore` + Optional 工程字段；旧 `.dtl` 解码安全 |
| `apps/macos/Desire/Features/VideoPro/TimelineCore.swift:1-11` | 时间线不变量与 Flat tracks；导出/预览在 Store | ⑤-1 不改变旧时间线语义，拍平后仍是普通 Clip |
| `apps/macos/Desire/App/MetricsManager.swift:52` | 诊断只做本地 zip：MetricKit + 30 分钟 OSLog + 启动/健康/崩溃摘要 | ⑧-2 复用同一 zip；新增 opt-in HTTPS 上传，不内置厂商端点 |
| `apps/macos/Desire/App/DiagnosticsMailer.swift:6` | 已有“诊断邮件草稿”，永不自动发送 | ⑧-2 保留邮件路径；上传是另一条显式动作，也要确认 |
| `docs/DPP-PROTOCOL.md` 全文 | action 只有 `run`/`success`，无 inverse；通用 click 不可逆 | ⑧-1 只支持适配包声明 `undo` 的 local/persist 动作；outbound/danger 禁止自动撤销 |
| `apps/macos/Desire/Features/Office/DocxParagraphCore.swift:12` | 段落索引**含表格单元格里的段落**，但没有表格结构 | ⑦-1 增加表格/行/列解析与单元格编辑；合并/嵌套只读 |
| `apps/macos/Desire/Features/Browsing/DocxParagraphEditorView.swift:52` | 编辑器按 part 平铺段落列表，表格只能按段落索引盲改 | ⑦-1 按表格分组展示单元格 |
| `docs/OFFICE-SUPPORT.md:5` | Word 编辑行当前写“正文 + 页眉/页脚段落纯文本编辑” | ⑦-1 交付后改为“+ 表格单元格纯文本编辑（合并/嵌套只读）” |

> **核实先于规划（2026-12-10）**：以上 MISSING 均已用类型名、API 名、字符串
> 三种写法 grep 复核。特别校正两条旧说法：
> ① `crates/api/src/modules/demo/demo_service.rs:149` 有**演示后端**的
> `checkout`，但它是 website/demo 的订单接口，不是客户端消费授权；不能把它
> 当成“已有购买能力”。
> ② `crates/api/src/modules/demo/demo_service.rs` 的金额单位是“整数分”，但
> DPP `price` 字段在端上被归一为 number（`BrowserToolProvider+DOMTools.swift:1756`
> 用 `parseFloat` 去符号），所以客户端必须另取 `currency` 字段，不能从金额
> 字符串猜币种。

## 跨条目原则

1. **永远不自动下单**：本版不提供“商户白名单内自动购买”的开关。DPP danger
   审批仍然每次都问；限额只用于**拒绝**与提示，不用于放行。以后若要做预授权，
   必须另立版本、另做二次确认设计。
2. **金额只认页面声明的结构化数据**：只读 checkout profile 的 `orderSummary`
   视图；读不到就显示“金额未声明”，绝不从 DOM 猜、绝不让模型传参自报。
   非 DPP 页面保持通用危险审批，不冒充有金额保护。
3. **不碰支付凭据**：不读取/保存卡号、CVV、有效期、支付密码；支付字段仍走
   既有敏感字段锁定。账本只存商户、金额、币种、页面 host、时间、订单号（若
   页面声明）与状态。
4. **一步可回**：PSD 导出失败不留半成品；覆盖已有文件先 `.bak`；DOCX 写前
   `.bak`、写后 `unzip -t`；多机位拍平一次 undo；DPP undo 只撤最近一次且只
   撤声明了 `undo` 的动作。
5. **旧数据安全**：新增 Codable 字段全部 Optional/默认值；旧 `.dtl`、`.docx`、
   `.psd` 读取路径不重写；购买账本不存在时视为空；诊断上传配置不存在时视为关。
6. **证据先于 UI**：每项先做 Foundation-only Core/harness，再接 Store/桥/UI；
   桥端点同步 `ep()` 与路由清单；新工具同步 `toolDefs`；新 UI 同步三语、
   AX label、SettingsSearch。
7. **可独立提交/回退**：每项一个 commit；旗舰拆成“纯逻辑 → 审批 → UI/桥”
   三个可回退提交；任何一项失败不阻塞其它项发版（裁剪顺序见 §0）。

## 0. 主题地图与范围守卫

| # | 主题 | 现状 | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础 | 地址栏/安全指示/DPP 页面提示齐全；无结算页状态提示 | **①-1 checkout 安全指示**（与 ③-1 同一批） | 站点迁移向导补全、下载信誉 |
| ② | Agent 基础 | 审批/成本/预算/轨迹齐全；审批卡不显示消费金额，无消费账本 | **②-1 消费政策 + 账本 + 历史工具**（旗舰） | 预授权/自动购买（明确不做） |
| ③ | 融合 | DPP 适配包/Studio/事件/审批齐全；checkout 只有 danger 标记 | **③-1 DPP 结算意图 + 审批购买卡**（旗舰） | 非 DPP 通用金额识别（不做） |
| ④ | 替人干活 | 定时任务/任务链/作业恢复/预算齐全；后台回合可能弹审批 | **④-1 后台/定时回合禁买 + 授权记录** | 任务级消费预算（下一版） |
| ⑤ | VideoPro | 素材池/字幕/调色/ducking/导出齐全；无多机位 | **⑤-1 多机位同步偏移 + 切换点 + 拍平** | 自动音频对齐、实时多画面 |
| ⑥ | ImagePro | 图层/选区/画笔/对齐齐全；PSD 只读 | **⑥-1 PSD 8-bit RGB 子集导出** | 调整层/智能对象保留、CMYK |
| ⑦ | 办公能力 | DOCX 正文/页眉页脚、PPTX 表格、xlsx 齐全；DOCX 表格只能按段落盲改 | **⑦-1 DOCX 表格单元格编辑** | DOCX 表格结构编辑（增删行/合并） |
| ⑧ | 可靠性 | 更新/回滚/诊断导出/邮件草稿齐全；DPP 无撤销，诊断无上传 | **⑧-1 DPP 动作撤销；⑧-2 诊断上传** | 灰度比例、XCTest target |
| ⑨ | 可发现性 | 三语/搜索/能力页/What's New 流程 | 新设置/工具/桥端点全登记；DPP/Office 文档校正 | 日文 UI、站点 FAQ 扩展 |

**必做**：①-1、②-1、③-1、④-1、⑤-1、⑥-1、⑦-1（七主题各一项；①/④
是旗舰的浏览器与后台面，不另起炉灶）。**应做**：⑧-1、⑧-2（可靠性两项，
可独立裁剪）。

> ⑦-1 是本版为“办公能力”主题选的落点（DOCX 表格单元格），不是用户点名
> 方向；若开工前想换 PDF 表单/其他办公项，可单换这一项，不影响其余六项。

**容量不足的裁剪顺序**（从后往前）：
1. ⑧-2 诊断上传只做“导出 zip + 复制路径”，不做网络上传；
2. ⑦ DOCX 表格只做 UI 分组编辑，不做 Agent 结构化 `cells` 参数；
3. ⑧-1 DPP undo 只做桥/工具，不做面板按钮；
4. ⑤ 多机位只做“切换点 + 拍平”，不做播放头缩略图网格；
5. ⑥ PSD 只写可见像素层，组/蒙版全部烘焙，不写隐藏层；
6. ④ 后台禁买并入 ② 的 Core 判定，不单独做任务 UI。

**不裁**：`place-order` 永远需要交互确认、金额/商户展示、后台禁买、PSD
导出前的尺寸/内存预检、DOCX `.bak`/`unzip -t`、多机位一次 undo。

**不做**：
- 自动购买/自动支付/预授权扣款/订阅代管；
- 卡号、CVV、支付密码的读取、保存、导入或自动填充（`payment` 字段继续
  敏感锁定）；
- 非 DPP 页面的金额猜测、OCR 读金额、从按钮文字推断价格；
- 汇率换算、跨币种限额合并、税费/运费精算；
- 商户真实性认证、买家保护、退款/取消订单的自动操作（退款必须是站点自己的
  DPP action，单独审批）；
- 与 Photoshop 完全兼容的 PSD（调整层、智能对象、文字层、图层效果、CMYK、
  16-bit 导出）；
- 多机位实时多画面播放、自动音频波形对齐、机位同步的时间码解析；
- 内置诊断上传服务端/厂商账号、后台上传、自动重试；
- Passkeys/WebAuthn、Developer ID/公证、扩展商店、Web Push、系统级 DNS、
  灰度比例、MCP 厂商 OAuth 预设、拼写检查、日语 UI、DRM/Widevine、
  Windows/iOS 独立浏览器、xlsx 公式求值、直接发邮件/短信。

---

## 一、消费授权：DPP 结算意图（③-1，旗舰）

### ③-1 Checkout purchase intent

**用户场景**：用户在购物网站让 Agent 帮忙“把购物车结算了”。Agent 调
`pageAction {name:"place-order"}` 时，Desire 不是只弹一个“允许 pageAction”
的通用卡，而是先读出订单摘要：商户、总额、币种、商品行，再对照用户的单笔/
每日限额和商户黑名单，告诉用户“这次要付 ¥1,299.00 给 XX 店；超过你设置的
单笔 ¥500 限额，已阻止”。用户确认后才会真正点击下单；确认记录进账本。

**现状依据（MISSING/PARTIAL）**：
- `DesireProtocol.ProtocolAction` 只有 `effects/danger/run/success`，没有金额、
  商户、币种字段（`DesireProtocol.swift:271-333`）。
- `docs/DPP-PROTOCOL.md:451,504-514` 的 checkout profile 只承诺
  `views.cart/orderSummary` 和 `place-order`，没有字段级契约；demo 页的
  `checkout` 动作甚至不是 `place-order`（`website/demo/index.html:338`）。
- `AgentSessionStore.effectiveRisk` 只把 danger/outbound/步骤语义升到
  dangerous（`:4755`）；审批卡展示 `argumentsSummary`，没有订单摘要。
- 客户端没有 purchase/checkout 工具或账本；`crates/api/src/modules/demo` 的
  checkout 是演示后端，不是消费授权。

**设计契约**：
- **协议侧（desire/1 增量，旧适配包不破坏）**：
  checkout profile 的 `views.orderSummary` 必须提供：
  ```json
  "orderSummary": {
    "item": "#order-summary",
    "fields": {
      "merchant": ".merchant",
      "total": { "selector": ".grand-total", "type": "price" },
      "currency": ".currency",
      "orderId": ".order-id"
    }
  }
  ```
  - `merchant`/`total`/`currency` 是**购买意图三件套**；`orderId` 可选。
  - `total` 必须用 `type:"price"`（端上归一为 number，不带符号）；`currency`
    必须是 ISO-4217 三字母代码（USD/CNY/EUR/GBP/JPY…），大小写归一。
  - `items` 可选：`{item, fields:{name, qty, amount}}`，只用于审批卡展示，
    不参与限额计算（限额以 total 为准，避免行项目不完整时算错）。
  - DPP 校验器（Studio / `tools/dpp-validate.py` / SDK `validate()`）对
    checkout profile 缺 `orderSummary` 或三件套字段给 **warning**（不 error，
    避免旧适配包无法保存）；执行时缺字段按“金额未声明”处理。
  - `place-order` 仍是唯一触发购买闸门的动作名；其他动作（apply-coupon、
    add-address 等）按普通 danger/outbound 规则走，不读金额。
- **购买意图（Foundation-only `PurchaseIntentCore`）**：
  ```swift
  struct PurchaseIntent: Equatable, Codable {
      var merchant: String
      var amount: Decimal?        // nil = 页面未声明/不可解析
      var currency: String?       // 大写 ISO-4217；nil = 未声明
      var orderID: String?
      var items: [Line]
      var host: String
      var pageURL: String
      var actionName: String      // place-order
      var rawTotal: String?       // 仅供排查，不参与判定
  }
  ```
  - 金额解析：接受 number、带千分位/货币符号的字符串；只接受非负、位数合理
    （≤ 9 位整数 + 2 位小数）的值；币种只接受 3 字母代码。解析失败 → amount
    nil，**不猜**。
  - `PurchaseGuardCore.decide(intent:policy:ledger:origin:)` 返回：
    - `.deny(reason)`：后台/定时回合；商户黑名单；已知金额且超过单笔/日/月限额；
    - `.requireApproval(reason)`：默认；金额未知、币种与政策不一致、商户未在
      信任列表，都附加提示但**仍然要求交互确认**；
    - `.notApplicable`：非 place-order / 非 checkout profile。
  - 判定顺序固定：背景回合 → 动作类型 → 商户 → 金额/币种 → 限额；任何一步
    失败都不得继续执行。
- **读取时机**：在 `AgentSessionStore` 的审批闸门**之前**，由
  `PurchaseIntentReader` 从当前 tab 的 `effectiveProtocol` + 活 webview 读取
  `orderSummary`（复用 DPP view 提取路径，不新写 DOM 选择器引擎）。读取失败/
  超时（≤1.5s）→ amount nil，仍展示“金额未声明”，不阻塞审批。
- **审批卡**：`PendingToolApproval` 增加可选 `purchase: PurchaseSnapshot?`；
  `ToolApprovalBar` 在参数摘要下方插入购买卡：
  - 大字金额 + 币种；商户名；host；可选订单号/商品行（最多 3 行）；
  - 限额状态（未设置/在限额内/超过单笔/超过今日/超过本月/币种不匹配）；
  - `Allow Once` 文案在购买场景改为 `Place Order`，`Deny` 改为 `Cancel`；
  - **不显示 Always Allow / 站点级允许 / 本轮批量**（购买不可批量授权）；
  - `Show Page` 保留，让用户看现场；
  - 后台/定时回合不弹卡，直接失败并给 Agent 明确文案。
- **执行后记账**：批准后执行 `pageAction place-order`；若工具返回成功，写
  `status=completed`；失败/异常写 `status=failed`；用户拒绝写 `status=denied`。
  记账只发生在真实 `place-order` 路径，不从模型文本推断。
- **桥**：
  - `GET /purchases/intent`：读取当前页 checkout 购买意图（只读，不执行）。
  - `POST /purchases/policy`：设置政策（见 ②-1）。
  - `POST /purchases/check`：对给定 intent 做纯判定（E2E/诊断用，不记账）。
  - `GET /purchases`：账本 + 政策 + 当日/当月汇总。
  - 所有端点进 `ep()` 与路由清单；`/purchases/check` 不接受 `execute` 参数，
    避免变成绕过审批的下单口。

**实现拆解**：
1. `PurchaseIntentCore.swift`（Foundation-only：金额/币种解析、intent 结构、
   限额判定）+ harness。
2. DPP `orderSummary` 字段校验 + `PurchaseIntentReader`（读活页；复用
   `pageExtract` 的视图执行路径）。
3. `AgentSessionStore` 审批前预取 + `PendingToolApproval.purchase`；
   `ToolApprovalBar` 购买卡；桥 intent/policy/check。
4. 执行结果记账 + 拒绝/失败状态；背景回合禁买。
5. 本地 checkout fixture + E2E；`website/demo/index.html` 改为 checkout
   profile + `place-order` + `orderSummary`（仅演示数据），
   `website/desire-sdk.js` 的 profile 校验补三件套字段提示。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | `¥1,299.00`/`$129.00`/`1.299,00 €` 等格式解析；`total` 为 number；币种大写归一；非法/负数/超长拒绝；未知金额返回 nil；限额边界（等于限额放行、超过拒绝）；日/月求和只算 completed；币种不匹配不套限额但要求确认；后台 origin 直接 deny |
| DPP | checkout profile 缺 orderSummary 三件套 → warning；补全后 `/purchases/intent` 返回 merchant/total/currency；`/dpp/adapters` 保存不受影响 |
| 审批 | 审批卡显示金额/商户/限额；danger 不出现 Always Allow/批量；用户拒绝 → 无执行、账本 denied；用户批准 → 执行、账本 completed；执行失败 → failed |
| E2E | 本地 fixture：cart→orderSummary→place-order；金额 ¥129.00、商户 Demo Store；设单笔 ¥100 后拒绝执行；改成 ¥200 后批准执行、订单计数 +1、账本一条；`/purchases/intent` 不产生订单 |
| 回归 | 非 checkout 页的 pageAction 不受影响；`pageAction` danger 既有审批不回归；旧适配包（无 orderSummary）仍能保存/执行，只是显示金额未声明 |

**风险与回退**：
- 页面可以撒谎（声明假金额/假商户）。本版**不承诺识别欺诈**，只承诺“把页面
  声明的数字原样交给用户，并对照用户限额”。审批卡必须写“金额来自页面声明”。
- 订单摘要选择器可能读到运费前/税费前的小计。契约要求 `total` 是**应付总额**，
  但无法验证；审批卡展示 raw 值并提示“以页面为准”。
- 读取超时/页面变化：审批时 host 变化沿用既有 `dppActionHost` 校验；页面导航
  后购买卡失效，重新审批。
- 回退：删除 purchase 预取后，`place-order` 回到普通 danger 审批；账本与政策
  独立，不影响浏览器。

**依赖与顺序**：先做 `PurchaseIntentCore`，再做读取/审批，最后账本/桥。
②-1、④-1 共享同一 Core；①-1 只是 UI 指示，可在审批卡完成后接。

---

## 二、Agent：消费政策与账本（②-1，旗舰）

### ②-1 Spend policy, ledger and history

**用户场景**：用户不想每次购物都被问“这是不是你要的”，但也不想 Agent
偷偷花钱。设置里可以设“单笔最多 ¥500、每天最多 ¥1000、只允许/禁止这些商户”。
Agent 买单前先对照；超过就拒绝并告诉用户改限额。每笔确认/拒绝/失败都进账本，
用户能查“这个月 Agent 帮我下了几单、花了多少”，也能让 Agent 读账本回答
“本月网购花了多少”。

**现状依据（MISSING）**：
- 全仓 `purchase|buy|placeOrder` 在 Agent 侧零命中（只有 `Playbook.swift:107`
  的提示词文字“Never purchase without approval”）。
- 无消费账本文件/Store；无单笔/日/月限额；无商户白名单/黑名单。
- `AgentSessionStore` 有 `currentTurnOrigin`（`:574`）但没有“该回合是否允许
  购买”的概念。
- 成本预算（`TaskCostForecastCore`、token budget）只管模型 token，不涉真实
  消费（报告 G4 已指出）。

**设计契约**：
- `SpendPolicy`（Codable，默认全关）：
  ```swift
  struct SpendPolicy: Codable, Equatable {
      var enabled: Bool = false
      var currency: String = Locale.current.currency?.identifier ?? "USD"
      var perPurchaseLimit: Decimal?   // nil = 不限
      var dailyLimit: Decimal?
      var monthlyLimit: Decimal?
      var blockedMerchants: [String] = []   // 大小写不敏感子串/精确？
      var trustedMerchants: [String] = []   // 仅消除“陌生商户”提示，不自动放行
  }
  ```
  - 商户匹配：先精确（忽略大小写/首尾空白），再包含匹配；`blocked` 优先于
    `trusted`。只匹配页面声明的 merchant + host，不做模糊 OCR。
  - 默认 `enabled=false`：不改变现有行为；一旦用户设置限额，超过即拒绝。
  - 币种不匹配：不套限额、不换算，`requireApproval` 并写“未按限额校验
    （币种不一致）”；用户可在设置里改政策币种。
  - 限额只作用于 `place-order` 的 total；不把运费/税/行项目重复相加。
- `PurchaseLedger`：
  ```swift
  struct PurchaseRecord: Codable, Identifiable {
      var id: UUID
      var createdAt: Date
      var merchant: String
      var host: String
      var amount: Decimal?
      var currency: String?
      var orderID: String?
      var status: Status  // completed | denied | failed
      var conversationID: UUID?
      var taskName: String?  // 定时任务来源（若有）
      var pageURL: String
  }
  ```
  - 存 `<storage>/purchases.json`，上限 500 条（超出丢最旧）；写入走 `DiskStore`
    的 500ms 防抖；读取用同一编解码器（编码/解码都用 `SyncJSON` 口径，避免
    v0.8.72 的日期类型坑）。
  - 汇总：当日/当月只统计 `completed` 且币种等于政策币种；跨币种只计数不
    合并金额，UI 明示“未合并”。金额未知（页面未声明）的记录也计数，但不
    参与金额求和；UI 显示“N 笔金额未声明，未计入限额”，避免把未知当 0。
  - 不存卡号、CVV、支付密码、完整页面 HTML；`pageURL` 保留 scheme+host+path，
    查询参数截断（避免把 token 写进账本）。
- 设置页 `Agent › Purchases`（或 `General › Agent` 内的独立段）：
  - 开关、币种、单笔/日/月限额（空 = 不限）、商户黑名单/信任列表（逗号分隔/
    可增删）、最近记录（最多 50 行）、导出 CSV、清空记录（二次确认）。
  - 文案必须写“限额只对本应用内经 DPP checkout 的 place-order 生效；不拦截
    用户手动下单/其他应用”。
  - SettingsSearch 新增 `agent.purchases`；三语；AX label；空状态。
- Agent 工具 `purchaseHistory`（只读）：
  - 参数 `period: today|week|month|all`（默认 month）、`limit`（默认 20）。
  - 返回汇总 + 最近记录（商户/金额/币种/状态/时间）；**不返回** pageURL 查询
    参数、不返回任何支付字段。
  - 进 `toolDefs`；提示词工具索引自动跟随。
- 桥：
  - `GET /purchases` 返回 `{policy, records, summary}`。
  - `POST /purchases/policy` 更新政策（字段级校验；未知币种拒绝）。
  - `POST /purchases/clear` 清空账本（`confirm:true` 必填）。
  - `GET /purchases/export?path=…` 导出 CSV（路径限制在用户选择的文件；桥
    默认只允许 Automation 输出目录，避免任意写）。
  - 新端点进 `ep()` 与路由清单。
- 不做“自动放行”：即使 `trustedMerchants` + 在限额内，`place-order` 仍走
  交互审批；`trusted` 只去掉“陌生商户”提示。这样本版不会产生“Agent 自己
  下单”的能力。

**实现拆解**：
1. `SpendPolicyCore.swift` / `PurchaseLedgerCore.swift`（Foundation-only：
   校验、商户匹配、汇总、CSV）+ harness。
2. `PurchaseStore`（`@MainActor ObservableObject`，持久化、汇总、导出）。
3. 设置段 + SettingsSearch + 三语；`purchaseHistory` 工具。
4. 桥端点 + E2E；与 ③-1 的审批卡对接。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 默认政策不启用；单笔/日/月边界；blocked 优先 trusted；商户大小写/空白；币种不匹配不套限额；汇总只算 completed 同币种；500 条上限；CSV 转义（逗号/引号/换行）；日期编解码 round-trip |
| 持久化 | 写入后 `sleep 1` 读回；重启后账本/政策仍在；旧文件缺字段解码为默认；文件损坏不崩（空账本 + 日志） |
| UI | 设置段可增删商户、限额空值=不限、非法输入有行内错误；记录空状态；清空需二次确认；三语/AX |
| 工具 | `purchaseHistory period=month` 返回汇总与记录；不泄露 URL query；无记录返回明确空文案 |
| E2E | 设单笔 ¥100 → fixture ¥129 拒绝；改 ¥200 → 批准并记账；`GET /purchases` 汇总正确；`purchaseHistory` 能看到；清空后归零 |

**风险与回退**：
- 账本含商户/金额，属于隐私数据：只存本地、不参与同步/上报；导出需用户
  显式操作。诊断包**不包含**账本（除非用户单独导出）。
- 限额币种与站点币种不一致会让限额“失效但不静默”：UI 明示，Agent 文案也
  明示。宁可多问，不误拦。
- 回退：关闭 `enabled` 即恢复旧审批；删除账本不影响页面。

**依赖与顺序**：与 ③-1 共用 `PurchaseIntentCore`；先 Core，再 Store/设置，
最后桥/E2E。④-1 只读 `TurnOrigin`，可在 Store 完成后接。

---

## 三、浏览器：checkout 安全指示（①-1）

**用户场景**：用户看到地址栏/工具栏上出现一个“结算页”盾牌标记，知道当前
页面声明了 checkout profile；点帮助提示“本页下单会要求确认，金额来自页面
声明”。这不是安全认证，只是把“这是结算页”暴露出来，避免用户在不知情时
让 Agent 操作。

**现状依据（MISSING）**：
- `BrowserState` 已解析 `effectiveProtocol`，但没有 checkout 专用 UI；
  地址栏只有锁/混合内容/拦截等指示。
- 工具栏/地址栏组件没有 `profile == checkout` 的读取点。

**设计契约**：
- `BrowserState` 增加 `checkoutProfileActive: Bool`（由 `effectiveProtocol
  .profile == "checkout"` 派生；无协议/其他 profile = false）。
- 在地址栏右侧安全指示区增加一个 `cart`/`shield` 小图标（仅在 checkout 页
  出现），`help` + `accessibilityLabel`：
  “Checkout page — orders require your confirmation. Amount and merchant are
  read from the page's declared order summary.”
- 中文本地化：“结算页 — 下单需要你确认；金额与商户来自页面声明。”
- 图标不拦截点击、不改变布局宽度（用固定占位），避免地址栏抖动；若地址栏
  已有多个指示，按现有优先级排在锁图标后。
- 不显示金额（金额要读 DOM；地址栏不宜异步读页），金额只在审批卡出现。
- 非 checkout 页面完全不出现；不影响 DPP Studio/适配包页面。
- AX 测试：`axdump` 能看到 label；三语；SettingsSearch 不需要（不是设置）。

**实现拆解**：`BrowserState` 派生 + 地址栏小图标 + 三语 + AX/E2E 快照。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| 单元 | profile checkout → true；catalog/无协议 → false |
| UI | checkout fixture 页出现图标；普通页不出现；地址栏宽度不变；help/AX label 正确 |
| 回归 | 混合内容/锁/拦截指示仍按原优先级显示；不引入布局抖动 |

**风险与回退**：图标可能被误读为“安全认证”。文案必须写“结算页，不是安全
认证”；tooltip 不承诺商户可信。回退：移除图标即可，不影响审批。

---

## 四、替人干活：后台/定时回合禁买（④-1）

**用户场景**：用户设了一个“每天检查购物车并结算”的定时任务。到点时用户
不在电脑前，Agent 不能自己下单；它应当停下来，给用户一条“需要你确认”的
通知/记录，而不是弹一个没人看的审批卡或超时后继续。

**现状依据（PARTIAL）**：
- `TurnOrigin` 已区分 `.user/.system`（`TurnGuard.swift:16`），定时投递走
  `.system`（`AgentSessionStore.deliverScheduled`）。
- 审批卡只存在于面板；后台回合若触发 danger，会挂起等待审批（超时后 deny），
  但没有“购买类动作一律禁买”的明确语义，也没有审计记录。

**设计契约**：
- `PurchaseGuardCore.decide` 第一道：`origin == .system` → `.deny("scheduled
  or background turn cannot place orders")`，不进入审批、不执行。
- 工具结果写清楚：“This turn was started by a scheduled task; purchases
  require an interactive window. Ask the user to approve it manually.”
- 记录账本 `status=denied`，`taskName` 从当前 scheduled context 取（若可取；
  取不到留 nil）；通知走既有 ProactiveNotification 通道，标题“定时任务需要
  你确认下单”，正文含商户/金额（若已读）。
- 不新增“任务允许购买”开关；本版后台一律禁买。
- 若用户在定时任务运行中手动打开面板并发送新消息，该新回合 origin=.user，
  可以正常审批；旧 system 回合仍禁买。

**实现拆解**：Core 判定 + `AgentSessionStore` 接线 + 账本 taskName + 通知 +
harness/E2E（可只测 Core + 模拟 origin）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | `.system` + place-order → deny；`.user` → requireApproval；非 place-order 不受影响 |
| E2E/模拟 | 定时投递的回合调用 place-order 不产生订单、不挂审批、账本 denied、有通知/工具文案 |
| 回归 | 普通用户回合购买审批不变；定时任务的非购买工具不受影响 |

**风险与回退**：用户可能希望“定时任务自动买”，本版明确不做；文案要说明。
回退：删掉 system 分支即恢复旧行为（但仍不安全，不建议）。

---

## 五、VideoPro：多机位切换（⑤-1）

### ⑤-1 Multicam: sync offsets, angle cuts, flatten

**用户场景**：用户拍了两/三台机位的同一场活动，想把它们放进时间线，按
时间点切换机位，最后当普通片段继续调色/导出。Desire 提供“多机位”面板：
把素材池里选中的 2–4 个视频作为机位，手动对齐偏移，播放头处点机位记录切换，
最后“生成时间线”把切换点拍平成一条普通视频轨。

**现状依据（MISSING）**：
- `TimelineCore.Project` 只有 sources/markers/canvas/tracks（`:539`）；
  `Track` 只有 text/video/audio（`:114`）；无 multicam/angle 类型。
- `VideoEditorStore.insertSource` 只把单个素材插到主视频轨（`:1496`）；
  无同步偏移、无切换点、无拍平。
- `VideoThumbnailCache` 已有按 URL 抽帧能力（`:21`），可复用在机位缩略图。
- 全仓 `multicam|multi-cam` 零命中。

**设计契约**：
- `MulticamCore`（Foundation-only，新文件）：
  ```swift
  struct Angle: Codable, Equatable, Identifiable {
      var id: UUID
      var sourcePath: String
      var label: String
      var syncOffset: Double   // 秒；timeline = source + offset
  }
  struct Cut: Codable, Equatable, Identifiable {
      var id: UUID
      var start: Double        // 时间线秒
      var angleID: UUID
  }
  struct Group: Codable, Equatable {
      var angles: [Angle]      // 2...4
      var cuts: [Cut]          // 按 start 升序；首段 start=0
      var frameRate: Double
  }
  ```
  - 操作：`normalized`（排序/去重/首段补 0/裁掉超出时长）、`activeAngle(at:)`、
    `addCut(at:angle:)`、`removeCut`、`flatten(group:duration:start:) -> [Clip]`。
  - `flatten`：每个区间生成 `TimelineCore.Clip`，`sourceStart = max(0,
    segmentStart + offset)`，`duration = segmentEnd - segmentStart`；源尾不足
    时截断；区间 <0.1s 合并到前一段；同 angle 相邻合并。
  - 同步偏移只做手动；不做音频波形自动对齐（明确不做）。偏移可为负，但
    `sourceStart` 钳到 0。
- `TimelineCore.Project` 增加 `multicam: MulticamCore.Group? = nil`（Optional，
  旧 `.dtl` 解码安全）。拍平不删除 multicam 组，用户可改切换点后重建。
- Store：`VideoEditorStore` 增加 `multicamGroup` 读写、`createMulticam(from:
  [SourceMedia])`（2–4 个视频源，去重）、`setAngleOffset`、`addMulticamCut`、
  `removeMulticamCut`、`buildMulticamTimeline`（替换第一条视频轨；先确认覆盖；
  一次 undo）。组随工程保存。
- UI：`MulticamSheet`（从媒体池/工具栏“多机位”入口打开）：
  - 顶部机位缩略图网格（播放头处每机位一帧；`VideoThumbnailCache` + 
    `AVAssetImageGenerator`，异步、可取消；无缩略图时显示文件名）。
  - 每机位偏移输入（秒，步进 0.01）+ 当前机位高亮。
  - 播放头处“切到机位 1/2/3”按钮（键盘 1/2/3 仅 sheet 内生效）；切换点列表
    可删除；首段必须有机位。
  - “生成时间线”按钮：检查 ≥2 机位、至少 1 个切换点（或默认机位 1）、
    时间线不为空；覆盖确认；成功后关闭 sheet，播放头保留。
  - 空状态/错误文案；三语/AX/SettingsSearch（“Multicam”）。
- 桥：`GET /video/multicam`（当前组）、`POST /video/multicam`（`create` /
  `offset` / `cut` / `removeCut` / `build`）；端点进 `ep()` 与路由清单。
  桥只操作当前打开的 VideoPro 工程；未打开返回明确错误。
- 不做实时多画面同步播放/切换预览；缩略图是“同一播放头附近的帧”，不是
  同步视频墙。文案必须写清楚。

**实现拆解**：
1. `MulticamCore` + harness（切点/偏移/拍平/边界）。
2. `Project.multicam` Optional + Store 方法 + 旧工程解码。
3. `MulticamSheet` + 缩略图 + 桥。
4. E2E：两个合成夹具视频（不同颜色/时长），建组、偏移、两个切点、拍平，
   断言片段数/源/入点/时长；undo 恢复；旧 `.dtl` 打开不变。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 首段补 0；切点排序/去重；同 angle 合并；<0.1s 区间合并；负偏移 sourceStart 钳 0；源尾截断；flatten 总时长 = 末切点/工程时长；空组/单机位拒绝 |
| 工程 | `multicam` 缺键解码 nil；写入后重启读回；拍平后仍是普通 Clip；undo 恢复原视频轨 |
| UI/桥 | 2–4 机位；偏移修改即时反映在拍平入点；覆盖确认；桥 create/cut/build 回显；错误路径明确 |
| E2E | 两个夹具：机位 A 0–4s、B 0–4s，offset B=0.5；切点 0→A、2→B；拍平得 A[0,2] + B[1.5,3.5]（sourceStart 0.5），总时长 4；再 undo 恢复 |

**风险与回退**：多机位是“离线切换”，不是 NLE 的实时多画面；用户可能期待
自动同步。文案/文档明示手动偏移。覆盖视频轨前确认；拍平是可 undo 的普通
编辑。回退：删除 `multicam` 字段不影响旧工程；UI 入口可隐藏。

**依赖与顺序**：独立于消费授权；先 Core，再工程字段/Store，最后 UI/桥。
缩略图可后置（裁剪顺序第 4）。

---

## 六、ImagePro：PSD 导出（⑥-1）

### ⑥-1 PSD export (8-bit RGB subset)

**用户场景**：用户在 ImagePro 里修完图，希望把图层带回 Photoshop 继续做，
而不是只导出一张拼合 PNG。Desire 导出 `.psd`：画布尺寸、图层顺序、名称、
可见性、不透明度、普通混合模式保留；文字/形状栅格化；调整层不单独导出但
计入拼合预览；蒙版烘焙进 alpha。

**现状依据（MISSING）**：
- `PSDLayerParser` 明确是“只读子集”（`:4`），支持 8/16 位 RGB、raw/RLE/ZIP、
  像素层/组/蒙版。
- 导出只有 `ImageEditorSession.export` → `ImageTransforms.save`（`:1038`），
  格式走 `CGImageDestination`（PNG/JPEG/HEIC/TIFF），没有 PSD 分支。
- 图像文档有图层账本/位图/组/蒙版（`ImageEditorDocument`），但没有 PSD 写
  出器。
- 全仓无 `PSDWriter|writePSD|export.*psd`。

**设计契约**：
- `PSDWriterCore`（Foundation-only，负责字节布局/记录）+ `PSDWriter`（IO，
  负责 FileHandle 流式写）：
  - 文件头：`8BPS`、version 1、6 字节 0、channels=4（RGBA）、height/width、
    depth=8、colorMode=3（RGB）。
  - color mode data 长度 0；image resources 长度 0（不写分辨率/ICC）。
  - Layer & Mask Info：layer count、每层 top/left/bottom/right、4 个通道
    （-1 alpha、0 R、1 G、2 B）、blend signature `8BIM` + 4 字符 key、
    opacity、clipping=0、flags（bit1 隐藏）、filler、extra data（mask length 0、
    blending ranges 0、Pascal name、可选 `luni` Unicode 名）。
  - 通道数据：compression=0（raw），planar；图层 bounds 用**画布全幅**简化
    （每层全画布 RGBA，透明处 alpha=0），避免负坐标/裁剪复杂度。
  - 复合图：compression=0，按 R/G/B/A 四个平面写拼合图（`document.flattened`）。
  - 只写 8-bit；16-bit 文档先转 8-bit sRGB（导出前提示“位深已降为 8-bit”）。
  - 图层来源：所有可见/隐藏的**像素层**（含文字/形状栅格化后的位图）；组按
    “组名/层名”前缀拍平（PSD 组结构不写）；调整层跳过并计数警告；蒙版
    烘焙进 alpha（不写 -2 通道）；剪贴蒙版/混合模式按当前显示效果的普通层
    导出（不承诺可编辑剪贴）。
  - 尺寸护栏：任一边 > 30000、总像素 > 100MP、预计文件 > 2GB → 拒绝并给
    明确文案；不静默降采样。
  - 覆盖已有文件：先复制 `<name>.psd.bak`，再原子替换；写临时文件，成功
    后再替换；失败不留半成品。
- UI：导出面板格式加 `PSD`；选中 PSD 时显示“8-bit RGB · 图层名称/可见性/
  不透明度保留 · 文字/形状栅格化 · 调整层跳过”说明；导出完成后 toast 报告
  写入层数/跳过层数/是否降位深。
- 桥/工具：`ImageEditorCommands` 的 `export` 支持 `format=psd`；Agent
  `editImage`/`exportImage` 若已有导出参数，补 PSD；不新增无意义工具。
- 文档：`docs/OFFICE-SUPPORT.md` 图片行/`docs/ARCHITECTURE.md` 注明 PSD
  导出子集与不做项。

**实现拆解**：
1. `PSDWriterCore` + harness（头部/图层记录/通道长度/名称填充/大端序）。
2. `PSDWriter` IO（FileHandle、临时文件、`.bak`、尺寸护栏）。
3. 导出 UI/命令/桥 + 三语文案。
4. E2E：构造 3 层文档（普通/隐藏/文字或调整层），导出 → 用
   `PSDLayerParser` 重新解析 → 层数/名称/可见性/不透明度/画布尺寸/复合图
   一致；`sips -g pixelWidth -g pixelHeight` 能读；重新拖入 ImagePro 能打开。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | header 字节序/签名/通道数/尺寸；图层记录 rect/通道 id/长度；Pascal 名 4 字节对齐；隐藏 flag；opacity 0–255；空图层/超大尺寸拒绝；raw 通道长度 = w*h |
| IO | 临时文件成功才替换；覆盖前 `.bak`；失败不留半成品；2GB/100MP 预检 |
| E2E | 导出文件 `8BPS`；解析层数/名称/可见性/opacity；复合图像素与 `flattened` 近似（容差 1）；ImageIO/`sips` 可读；重新打开 ImagePro 成功 |
| 回归 | PNG/JPEG/HEIC/TIFF 导出不变；不导出 PSD 时不触发 writer；大图导出仍有护栏 |

**风险与回退**：PSD 格式细节多，第三方（Photoshop）兼容性无法在本机完全
验证；以“自家解析器往返 + ImageIO 读取”为验收下限，文档明确子集。调整层
不单独导出可能让用户误以为丢层；toast/说明必须列出。回退：格式菜单移除
PSD 即可，不影响其他导出。

**依赖与顺序**：独立；先 Core，再 IO，最后 UI/桥。可与 ⑤/⑦ 并行。

---

## 七、办公：DOCX 表格单元格编辑（⑦-1）

### ⑦-1 DOCX table cell editing

**用户场景**：用户打开一份带表格的 Word 文档，想改表格里的文字。现在只能
在“段落”列表里按 `#12` 这样的索引盲改，不知道它属于哪张表/哪一行。新版
按表格分组显示行/列，点单元格改文字，保留首个 run 的格式；合并/嵌套单元格
只读并注明原因。

**现状依据（PARTIAL）**：
- `DocxParagraphCore.paragraphs` 的正则匹配所有 `w:p`，索引**含表格单元格**
  （`:12` 注释），但没有表格/行/列结构。
- `DocxParagraphEditorView` 按 part 平铺段落（`:52`），表格单元格只显示为
  普通段落。
- `DocxTextPatcher` 已支持按段落索引替换、跨 part、`.bak`/`unzip -t`
  （`:9-114`），可直接复用于单元格文字。
- `docs/OFFICE-SUPPORT.md:5` 的 Word 编辑行未承诺表格结构。

**设计契约**：
- `DocxTableCore`（Foundation-only）：
  ```swift
  struct Table { var index: Int; var rows: [Row] }
  struct Row { var index: Int; var cells: [Cell] }
  struct Cell {
      var row: Int; var column: Int
      var text: String
      var paragraphIndex: Int?   // 映射到 DocxParagraphCore 的 1-based 索引
      var editable: Bool
      var reason: String?        // merged / nested / content control / field
  }
  ```
  - 解析 `w:tbl` → `w:tr` → `w:tc`；单元格内 `w:p` 按文档顺序计数，与
    `DocxParagraphCore.paragraphs` 的索引对齐（同一套正则/顺序）。
  - `w:gridSpan`（跨列）、`w:vMerge`（纵向合并）、嵌套 `w:tbl`、内容控件/
    域/修订 → 单元格 `editable=false`，原因写入；不尝试改结构。
  - 只支持“改已有单元格文字”，不新增/删除行/列、不合并/拆分、不改列宽。
- `DocxTextPatcher` 新增 `tableCells(in:)`（读）与 `update(file:cellEdits:)`
  （写）：cell edit 映射到 paragraphIndex，复用 `DocxParagraphCore.replacing`；
  写前 `.bak`、写后 `unzip -t`；其他部件/表格结构原样保留。
- UI：`DocxParagraphEditorView` 增加“表格”分段（与 Body/Header/Footer 并列
  或二级 tab）：
  - 每张表显示 `Table 1`，行号/列号；单元格用 TextField（多行）；
  - 合并/嵌套单元格显示只读文本 + 橙色原因；
  - 保存时只提交改动单元格；`.bak`；错误提示不关闭 sheet。
- Agent 工具：`editDocument` 的 docx 分支增加可选 `cells: [{table,row,col,
  text}]`；`readDocument paragraphs:true` 同时列出表格结构（或新增
  `tables:true`，避免输出膨胀）。工具 schema 进 `toolDefs`，描述写清“只改
  已有单元格文字，合并/嵌套只读”。
- 桥：沿用 `/document/edit`（若有）或 `editDocument` 路径；新增只读
  `GET /office/docx/tables?path=…` 供 E2E/预览（路径限制在用户文件/自动化
  输出目录）。

**实现拆解**：
1. `DocxTableCore` + harness（表格/行/列、合并、嵌套、段落索引对齐）。
2. `DocxTextPatcher.tableCells/update(cellEdits:)` + E2E fixture。
3. UI 分段 + 三语/AX；`editDocument cells` + `toolDefs`。
4. 桥只读端点 + 回归（正文/页眉页脚编辑不变）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 2×3 表格解析行列/文本/段落索引；gridSpan/vMerge 只读；嵌套表只读；空单元格可写；索引与 `DocxParagraphCore` 一致 |
| IO | 改单元格后其他单元格/表格结构/图片/页眉不变；`.bak` 存在；`unzip -t` 通过；越界/合并单元格拒绝 |
| UI/工具 | 表格分组显示；合并单元格有原因；保存只写改动；`editDocument cells` 生效；`readDocument` 能看到表格结构 |
| 回归 | 正文/页眉页脚编辑、PPTX 表格、xlsx 保存不回归 |

**风险与回退**：Word 表格的 `w:tc` 内可能有多个段落/嵌套表；首版只取第一个
可编辑段落作为单元格文本，其余显示只读/警告，避免静默丢内容。合并单元格
只读。回退：隐藏表格分段，段落编辑仍可用。

**依赖与顺序**：独立；先 Core，再 IO，最后 UI/工具。

---

## 八、可靠性：DPP 动作撤销（⑧-1）

### ⑧-1 DPP action undo

**用户场景**：Agent 在 DPP 页面上执行了一个本地动作（比如套用优惠券、改了
筛选条件、填了表单），用户发现不对，说“撤销”。如果适配包为这个动作声明了
`undo` 步骤，Desire 可以安全地反向执行；没有声明就明确说“这个动作不可撤销”，
不猜测。

**现状依据（MISSING）**：
- `ProtocolAction` 只有 `run/success`，无 `undo`（`DesireProtocol.swift:271`）。
- `pageAction` 执行后不记录可撤销状态；全仓 DPP 侧 `undo` 零命中。
- 通用 click 不可逆；不能为所有动作自动生成 inverse。

**设计契约**：
- 协议增量：`ProtocolAction` 增加 `undo: String?`（与 `run` 同 DSL 的 JSON
  步骤数组字符串）。
  - 只允许 `effects` 为 `local`/`persist` 且 `danger != true` 的动作声明
    `undo`；`outbound`/danger 动作声明 `undo` → 校验 **error**（退款/取消订单
    必须是独立 action，单独审批，不能自动反向）。
  - `undo` 步骤禁止 `navigate/open/upload/mcp` 与 `click` 命中 submit/Enter；
    只允许 fill/click 普通控件/waitFor 等本地步骤；校验给出逐条错误。
- 执行记录：每次成功 `pageAction` 后，在 `BrowserState` 记录最近一条
  `DPPActionRecord`（名称、args、host、pageURL、时间、是否有 undo、消耗标记），
  只存内存、每 tab 1 条；页面导航/刷新即失效。
- 新工具 `pageUndo`：
  - 参数：无（只撤当前 tab 最近一条）或 `name`（校验与记录一致）。
  - 前置：当前 host/pageURL 与记录一致；记录未消耗；动作有 `undo`；原始动作
    不是 outbound/danger。
  - 执行 `undo` 步骤（同一套步骤 DSL/参数替换），成功标记消耗；失败保留记录
    并返回错误。
  - 风险级别：走与 `pageAction` 相同的 `ToolRisk` 闸门（不新增永久放行）；
    工具描述明确“只撤适配包声明的本地逆操作”。确认档下仍会弹审批，full
    access 下按既有本地动作规则执行。
  - 进 `toolDefs`；提示词工具索引自动跟随。
- 桥：`GET /dpp/undo`（可撤销状态）、`POST /dpp/undo`（执行最近一条；仅供
  自动化/E2E，和工具共用同一服务）；进 `ep()`。
- UI：DPP 动作工具结果若有 undo，在工具卡底部显示“可撤销”小标记（不新增
  面板按钮；裁剪顺序第 3 可只做工具/桥）。
- 文档/Studio：`docs/DPP-PROTOCOL.md` 增加 `undo` 章节与示例；Studio 模板/
  校验提示；SDK 的 `validate()` 可提示“danger 动作不应有 undo”。
- 不做多级撤销栈；一次动作一次 undo；不自动撤销导航/提交/支付。

**实现拆解**：
1. `ProtocolAction.undo` + 校验 + docs/Studio 模板。
2. `DPPActionRecord` + `pageAction` 成功记录 + `pageUndo` 工具。
3. 桥 + E2E fixture（apply-coupon + undo 恢复 total；无 undo 动作明确失败；
   outbound 动作不能声明 undo）。
4. UI 标记（可后置）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| 校验 | local/persist + undo 通过；outbound/danger + undo error；undo 含 navigate/mcp/upload error；空/非数组 error |
| 执行 | 成功后记录最新动作；`pageUndo` 执行 undo 步骤、消耗记录；第二次失败；导航后失效；host 变化拒绝；无 undo 动作明确失败 |
| E2E | fixture：apply-coupon 把 total 100→80，undo 恢复 100；无 undo 动作返回“not declared”；outbound action 无法保存 undo |
| 回归 | pageAction 非 undo 路径不变；审批/DPP 事件/适配包加载不回归 |

**风险与回退**：适配包可以写一个“看起来像撤销、实际做别的事”的 undo 步骤；
静态检查能挡危险原语，但挡不住业务语义。文案写“按适配包声明的撤销步骤执行”，
不承诺等同于服务端回滚。回退：移除 `undo` 字段与工具，旧适配包忽略未知键。

---

## 九、可靠性：诊断上传（⑧-2）

### ⑧-2 Opt-in diagnostics upload

**用户场景**：用户遇到问题，开发者需要一个诊断包。现有“导出 zip / 邮件草稿”
已经可用；新版允许用户配置自己的 HTTPS 收集端点（公司内网/自建服务），在
设置里点“上传诊断”，确认包内容后 POST 上去。没有内置厂商后端，也不自动上传。

**现状依据（PARTIAL）**：
- `MetricsManager.exportDiagnosticsArchive` 生成 zip（`:52`），
  `DiagnosticsMailer` 生成邮件草稿（`:6`），都只本地。
- 全仓无 `diagnostics upload`/`telemetry` 客户端；后端也没有诊断接收端点。
- 设置页 `DiagnosticsRow` 有 Export/Email/Memory Snapshot（`GeneralSettingsSection.swift:1450`）。

**设计契约**：
- `DiagnosticsUploadSettings`（Codable，默认关）：
  - `enabled: Bool = false`
  - `endpoint: String = ""`（必须 `https://`；`http://127.0.0.1`/`localhost`
    仅 automation 测试允许）
  - `tokenKeychainAccount` 固定 `diagnostics-upload-token`（可选 Bearer；
    存在 Keychain，不写 UserDefaults）
  - `lastUploadAt: Date?`、`lastStatus: String?`（只存状态，不存响应体）
- `DiagnosticsUploader`：
  - 复用 `MetricsManager.exportDiagnosticsArchive()`；上传前重新生成，确保
    包含最新日志。
  - 确认 sheet：端点、文件大小、包含项（MetricKit/30 分钟本进程日志/启动/
    健康/崩溃）、隐私说明（不含页面内容/密码/API key 的**有意**收集；日志
    可能含 URL，建议先看包）、`Upload` / `Cancel`。
  - `multipart/form-data`，字段 `archive`（文件名/大小），可选 `manifest`
    JSON（version/build/OS/timestamp）；`Authorization: Bearer <token>`（若有）。
  - 超时 60s；单次最多 100MB；HTTP 非 2xx → 显示状态码与响应前 500 字节
    （不写日志）；成功显示 2xx + 耗时；失败不自动重试。
  - 上传成功后不删除本地 zip；记录 `lastUploadAt/status`。
  - 不包含购买账本（除非用户手动导出）；不读取页面内容。
- 设置页 `Agent/General › Diagnostics`：
  - 在现有 Export/Email 旁增加“Upload Diagnostics…”（未配置端点时置灰，
    help 指向设置）；
  - 端点/开关/Token 放在“高级”子段（或 Diagnostics 内折叠），Token 输入用
    SecureField，保存到 Keychain；显示“已配置/未配置”。
  - SettingsSearch 新增 `general.diagnosticsUpload`。
  - 三语/AX；上传中进度/取消。
- 桥：`POST /diag/upload`（`confirm:true` 必填；`dryRun` 默认 true 只做校验
  与打包，不联网）；`GET /diag/upload` 返回配置状态（不返回 token）；
  进 `ep()`。
- 不做：内置上传服务、后台自动上传、崩溃自动上报、遥测开关、响应体解析/
  工单创建。

**实现拆解**：
1. `DiagnosticsUploadSettings` + endpoint 校验 + Keychain token + harness。
2. `DiagnosticsUploader`（multipart/URLSession/超时/大小/状态）+ 本地 fake
   端点 E2E。
3. 设置 UI/确认 sheet/桥 + 三语/AX/SettingsSearch。
4. 文档隐私说明 + 回归（Export/Email 不变）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | https 通过；http 非 loopback 拒绝；loopback 仅 automation；空端点拒绝；大小上限；token 不落 UserDefaults；manifest 字段 |
| E2E | 本地 fake HTTP 端点收到 multipart、zip 头 `PK`、manifest version/build、Authorization；2xx 成功；500 显示状态不崩；`dryRun` 不联网；100MB 预检 |
| UI | 未配置时按钮置灰/说明；确认 sheet 列出内容；上传中可取消；成功/失败文案；三语/AX |
| 回归 | `/diag/export`、`/diag/email` 不变；诊断包内容不新增账本/密钥 |

**风险与回退**：诊断包可能含敏感 URL/日志；必须显式确认 + 用户自建端点。
Token 存 Keychain，不进偏好/日志。回退：关闭开关/移除端点即完全停用；本地
导出/邮件仍可用。

---

## 十、实施批次与依赖

| 批次 | 内容 | 依赖 | 产出 |
|---|---|---|---|
| A | `PurchaseIntentCore` + `SpendPolicyCore` + `PurchaseLedgerCore` + harness | 无 | 纯逻辑/验收基线 |
| B | DPP orderSummary 校验 + `PurchaseIntentReader` + 审批购买卡 + 背景禁买 | A | ③-1/②-1/④-1 主链 |
| C | 账本 Store/设置段/`purchaseHistory`/桥 + checkout 指示 | A/B | ②-1/①-1 完成 |
| D | `PSDWriterCore`/IO/导出 UI/命令 | 无 | ⑥-1 |
| E | `MulticamCore`/Project 字段/Store/Sheet/桥 | 无 | ⑤-1 |
| F | `DocxTableCore`/Patcher/UI/`editDocument cells` | 无 | ⑦-1 |
| G | DPP `undo` 字段/校验/工具/桥 | 无 | ⑧-1 |
| H | 诊断上传设置/Uploader/UI/桥 | 无 | ⑧-2 |
| I | 可发现性/What's New/CHANGELOG/OFFICE-SUPPORT/DPP docs/网站演示 | A–H | 收口 |
| J | 定向套件、harness、clean build、190（按用户口径，不反射式跑全量） | 全部 | 发版闸门 |

**建议顺序**：A → B → C（旗舰先闭环）→ D/E/F 并行 → G/H → I → J。
每项一个 commit；A/B/C 可拆 3 个 commit，便于回退。D/E/F 独立，任何一项
失败不阻塞其他项。

**依赖细节**：
- ③-1 的读取复用 `pageExtract` 的 DPP 视图执行，不新写选择器引擎；跨源
  frame 仍走 `sourceFrame` 路由。
- ②-1 的账本与 ④-1 的 taskName 共用 `PurchaseRecord`；`TurnOrigin` 已存在。
- ①-1 只读 `effectiveProtocol.profile`，不参与金额读取。
- ⑥-1 的图层渲染复用 `ImageEditorRaster.composite(matching:)`/单层导出路径；
  不复制图层变换算法。
- ⑤-1 拍平产出普通 `TimelineCore.Clip`，之后导出/调色/字幕路径零改动。
- ⑦-1 复用 `DocxParagraphCore.replacing`，不新写 OOXML 文字替换。
- ⑧-1 复用 `pageAction` 的步骤执行器；`undo` 只是另一组步骤。
- ⑧-2 复用 `MetricsManager` 的 zip；不复制诊断收集逻辑。

## 十一、统一验收矩阵

| 闸门 | 内容 | 通过标准 |
|---|---|---|
| harness | 新增 Foundation-only Core：PurchaseIntent/SpendPolicy/Ledger/PSDWriter/Multicam/DocxTable/DPPUndo/DiagUpload | 全绿；旧用例不回归；预计新增 80–120 条 |
| 定向 E2E | checkout 授权、PSD 往返、multicam 拍平、docx 表格、DPP undo、诊断上传 | 每项独立脚本；本地 fixture，不依赖真实购物站；不写用户数据 |
| 桥/路由 | 新端点全部 `ep()` + 路由清单；`/purchases/check` 不执行；`/diag/upload` 需 `confirm` | route inventory 无未登记端点 |
| 工具 | `purchaseHistory`、`pageUndo` 进 `toolDefs`；`editDocument cells` schema | 提示词工具索引与 `toolDefs` 零差异（既有审计口径） |
| UI | 购买卡、购买设置、checkout 指示、Multicam sheet、DOCX 表格、诊断上传 | 三语；AX label/help；SettingsSearch；窄窗不竖排（SettingsRow 尾部 ≤2 控件） |
| 旧数据 | `.dtl` 无 multicam、`.docx` 无表格、旧账本/设置缺失、PSD 旧文件 | 全部可读/不崩；不重写未编辑内容 |
| 安全 | 后台禁买、danger 无 Always Allow/批量、金额来源标注、支付字段不读、诊断不自动上传 | 逐条断言；无“静默放行”路径 |
| 构建 | Debug clean build 零警告；Release clean build（发版时） | `xcodebuild ... clean build 2>&1 \| grep -E "warning:"` 为空（忽略 appintents 行） |
| 回归 | 既有 DPP/Agent/Video/Image/Office/诊断套件 | 相关定向套件全绿；190 仅在发版闸门按既定口径跑，不反射式全量 |

**验收口径**：
- 金额断言用 `Decimal`，不用 `Double` 比较；展示用 `NumberFormatter` 按币种
  小数位。
- 账本日期编解码必须用同一 `SyncJSON` 口径；跨重启断言（同一进程读回不算）。
- E2E 的 checkout 页面必须是本地 fixture（固定端口/独立进程），不请求真实
  商户；测试结束按 `pgrep -fl "fake_"` 与 `eval-fixture` 模式清理，确认端口释放。
- 任何“金额未声明/币种不匹配/限额未校验”都必须有可见文案，不能静默当 0。

## 十二、开放问题（实施前建议确认）

1. **限额默认与超限处理**：建议默认 `enabled=false`；用户一旦设置限额，
   超限即拒绝，不提供一键“仍然购买”；要买先改限额。是否接受？
2. **政策币种**：建议一个政策币种（默认跟随系统区域）；其他币种不换算、
   不套限额，只提示并要求确认。是否需要多币种独立限额？
3. **商户名单**：建议“黑名单硬拒绝、信任名单只消除陌生提示”；不做自动
   放行。是否接受？
4. **PSD 子集**：建议只写 8-bit RGB 像素层；文字/形状栅格化；调整层不单独
   导出但计入拼合；蒙版烘焙进 alpha；组拍平。是否接受？
5. **多机位深度**：建议“手动偏移 + 缩略图切换点 + 拍平”，不做实时多画面/
   自动音频对齐。是否接受？
6. **DOCX 表格**：建议只改已有单元格文字，合并/嵌套只读；不做增删行/列。
   是否接受？
7. **诊断上传**：建议只支持用户自建 HTTPS 端点（Bearer 可选），无内置
   后端、无自动上传。是否接受？

> 以上为建议默认值；用户确认后写入“已拍板”，实施中不再反复询问。

## 十三、已验证 backlog（不进本版，留候选）

- 消费预授权/自动购买（需要二次确认/额度管理/撤销订单，风险高）。
- 任务级消费预算（定时任务单独限额；本版一律禁买）。
- 非 DPP 页面的金额识别（OCR/结构化抽取；误报与欺诈风险）。
- 多币种限额与汇率换算。
- PSD 调整层/智能对象/文字层/图层效果/CMYK/16-bit 导出。
- 多机位自动音频对齐、时间码同步、实时多画面。
- DOCX 表格结构编辑（增删行/列、合并/拆分、列宽）。
- 诊断上传服务端/工单系统/崩溃自动上报。
- 跨源 iframe 通用读取、DPP 动作链/回滚栈。
- 灰度比例、XCTest target、日文 UI。
- xlsx 本地公式求值（明确不做）。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- 定向 E2E：
- clean build：
- 190（如跑）/agent-eval/perf（如跑）：
- 未跑项与原因：
- 裁剪项与原因：
