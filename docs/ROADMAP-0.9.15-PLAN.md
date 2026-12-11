# v0.9.15 规划稿（2026-12-11）—— 信任与分发

> **状态**：**已发版**（2026-12-11；`main` 发版提交 `87fb57d8`、构建 **656**，
> 云端 run `48702782887` 四作业全绿；tag `v0.9.15` → `87fb57d8`）。基线：
> v0.9.14 发版提交
> `c451a50c`（构建
> **655**；云端 run `48664564144`，tag 由双架构构建全绿后创建）。版本号：
> **0.9.15**（0.9 段继续）。
> **用户已拍板（2026-12-11）**：主方向 **信任与分发**；浏览器 + 融合取
> **迁移完整性、PWA + 拼写检查、DPP 适配器强制签名、跨回合污点 v2** 四项；
> 三个专业编辑器 **四项全做**；可靠性取 **常驻/DPP 用例进 agent-eval**，
> Website 跑发版日清单，**Rust 本版不新增**。
> **主题分布**：①2 ②1 ③2 ④1 ⑤1 ⑥1 ⑦2 = **10 项**；⑧可靠性、⑨可发现性
> 贯穿；可选轨 ⑩ DPP = ③-1，⑪ Website = 发版日清单，⑫ Rust = 本版无。
> **核实先于规划**：以下候选已 grep/读实现复核，**不从候选重复立项**——
> - 书签/历史/设置导入、密码 CSV 导入已存在（`BrowserImportService.swift:123-238`、
>   `PasswordStore.swift:348-404`）；
> - PWA manifest 字段解析/存储已存在，缺的是窗口呈现（`WebAppManifestCore.swift:58-68`、
>   `WebApp.swift:24-32,70-89`）；
> - 工具精简核心/技能直通已存在，缺的是一般回合的默认披露
>   （`ToolScopeCore.swift:38-105`、`AgentSessionStore.swift:1830-1844`）；
> - DPP 适配包可选 checksum/版本 diff/默认禁用已存在，缺签名/钉版本
>   （`DPPAdapterStore.swift:321-387`、`DPPAdapterSupplyCore.swift:43-83`）；
> - 同回合污点/注入扫描已有，缺跨回合/子代理传播
>   （`InjectionGuardCore.swift:16-21,40-60`、`AgentSessionStore.swift:4754-4760`）；
> - 多机位漂移**检测**已有，缺**应用**；转场单手柄已有，缺双手柄/ripple
>   （`MulticamDriftCore.swift:68-78`、`MultiTrackEditorView.swift:1920-1946`）；
> - 链接智能对象的模型/`makeLinked` 已有，零调用点；PSD SoLd 未解析
>   （`LayerSourceCore.swift:6-13,56-63`、`PSDLayerParser.swift:6-9,150-174`）；
> - DOCX comments.xml 读写已有，缺 `commentsExtended` 线程
>   （`DocxTextPatcher.swift:185-201`、`DocxRevisionCore.swift:66-83`）；
> - PPTX 写入器支持单图页，但读取/再导出丢图，编辑器无图片页
>   （`PresentationReader.swift:30-54`、`PresentationViewerView.swift:227-241`）。
> **不做**：Passkeys（需 Apple entitlement）、Developer ID/公证（外部账号）、
> Chrome Web Store 全兼容、Web Push（平台无公开 API）、DRM、移动/跨平台、
> 非 DPP 商户的通用消费识别（误报成本高）、Gmail/Slack/Notion 第一方连接器
> （OAuth/合规成本）、Rust 新提取器、实时拼写下划线（WebKit 私有）。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状 | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 标签/书签/历史/下载/PDF/阅读/同步成熟；迁移与 PWA 呈现有缺口 | 迁移 CSV、PWA display/theme、手动拼写检查 | 支付卡/自动填充浏览器库直读、T20 旧扩展、T22 subframe |
| ② Agent 基础 | 341 工具、记忆/技能/审批/预算/轨迹完整；上下文成本高 | 一般回合渐进工具披露 | 内置价目、任务级成本预演、N12 动态 schema |
| ③ 融合 | DPP 事件/适配器/围栏已有；供应链与跨回合污点不足 | 适配包强制签名/钉版本、跨回合污点 v2 | G7 通用 iframe、G8 通用撤销 |
| ④ 替人干活 | 定时/常驻/crew/研究/数据集已有；长任务墙钟与多作业受限 | 长任务按“无进展”看门狗，不再 600s 硬杀 | 多作业并发、G11 ad-hoc 预演、G15 连接器 |
| ⑤ VideoPro | 多机位/关键帧/调色/导出/字幕完整；漂移只报告 | 分段偏移应用 + 逐机位时间码 + 转场 ripple/双手柄 | 关键帧曲线编辑、字幕翻译走 AI、导出队列 UI |
| ⑥ ImagePro | 图层/蒙版/效果/批量/PSD 导出完整；链接对象缺失 | 链接智能对象/Relink + PSD SoLd 读取 + 裁剪/混合回归 | PSD 调整层、批量 PSD 图层、矢量蒙版 |
| ⑦ 办公 | DOCX/PPTX/XLSX/PDF/Markdown 主干齐全；细节保真不足 | DOCX 批注线程回复 + 复杂修订安全；PPTX 图片页保真/插入 | Markdown 统一渲染、PDF 表单创建、XLSX 条件格式/图表 |

### 0.2 范围守卫

- **必做（10 项）**：①-1 迁移完整性；①-2 PWA + 拼写；②-1 渐进工具披露；
  ③-1 DPP 适配器签名；③-2 跨回合污点；④-1 长任务看门狗；⑤-1 多机位/转场收口；
  ⑥-1 链接智能对象/PSD 语义；⑦-1 DOCX 批注回复；⑦-2 PPTX 图片页。
- **可裁剪（按此顺序）**：
  1. ⑦-2 先只做“读取/预览/导出保留”，新增单图页顺延；
  2. ①-2 先做 PWA display/theme，拼写检查顺延；
  3. ③-2 先做同会话跨回合，子代理/crew 传播顺延；
  4. ④-1 先做无进展看门狗，硬上限/多作业顺延；
  5. ②-1 保持 opt-in，默认开启顺延（但必须交出可度量 token 收益）。
- **绝不**：重开 App Sandbox；用 WebKit 私有 API 做实时拼写下划线；为通过
  测试而放宽 DPP 签名；把“没装 Key/没授权”写成产品 bug；引入不可商用名单源。

### 0.3 已拍板（2026-12-11）

- 主方向：**信任与分发**。
- 浏览器 + 融合四项全取：迁移完整性、PWA + 拼写、DPP 适配器强制签名、
  跨回合污点 v2。
- 三个专业编辑器四项全做：Video 多机位/转场、Image 链接对象/PSD、
  Office DOCX 回复、Office PPTX 图片页。
- 可靠性：常驻/DPP 用例进 agent-eval；Website 跑发版日清单；
  Rust 本版不新增。
- 实现细节的默认值见文末“开放问题”，未另行拍板前按默认执行。

### 0.4 交付清单（规划）

| 项 | 定向检查 | 规划断言数 |
|---|---|---:|
| ①-1 迁移 CSV | `migration-csv` | ~18 |
| ①-2 PWA + 拼写 | `webapp-display`、`spellcheck` | ~16 |
| ②-1 渐进工具披露 | `tool-disclosure` | ~12 |
| ③-1 DPP 签名 | `dpp-adapter-signing` | ~20 |
| ③-2 跨回合污点 | `agent-taint` | ~14 |
| ④-1 长任务看门狗 | `resident-watchdog` | ~14 |
| ⑤-1 多机位/转场 | `multicam-segments` | ~18 |
| ⑥-1 链接对象/PSD | `linked-smart-object` | ~18 |
| ⑦-1 DOCX 回复/修订 | `docx-comment` | ~16 |
| ⑦-2 PPTX 图片页 | `pptx-image` | ~14 |

数字是规划目标，实施后按实际回填；不为凑数拆断言。

### 0.5 依赖顺序

```text
①-1 CSV 核心 ─┐
①-2 PWA/拼写 ─┼─> 批 B UI/桥
②-1 工具披露 ─┤
③-1 签名/信任 ─┤
③-2 污点 ─────┤
④-1 看门狗 ───┤
⑤-1 多机位 ───┤
⑥-1 链接对象 ─┤
⑦-1 DOCX 回复 ┤
⑦-2 PPTX 图片 ┘
```

纯逻辑核心全部 Foundation-only 先行；每个 Store/UI 项独立提交，不把多主题
捆在一个 commit 里。

---

## 一、浏览器基础能力

### ①-1 迁移完整性：地址档案/支付卡 CSV（P1）

**用户场景**：用户从 Chrome/Edge/1Password 迁到 Desire，书签/历史已经能导入，
但地址和支付卡还只能逐条手输；迁移到一半放弃。

**现状依据**：
- 书签/历史/设置导入 + 密码 CSV 已存在（`BrowserImportService.swift:123-238`、
  `PasswordStore.swift:348-404`、`PasswordPanel.swift:325-340`）。
- `PaymentCardStore` 只有 add/update/delete，无导入（`PaymentCardStore.swift:35-90,173`）；
  `FormAutofillStore` 无导入（`FormAutofillStore.swift:93`）；设置文案明确
  “passwords stay CSV-only”（`GeneralSettingsSection.swift:1961-1967`）。
- 支付卡元数据/卡号分离已存在：卡号 Keychain、CVV 无字段
  （`PaymentCard.swift:3-18`、`PaymentCardStore.swift:3-20`）。

**设计契约**：
- `CSVTableCore`（Foundation-only）：RFC4180 解析（引号/逗号/换行/BOM/CRLF），
  header 归一化，最大 500 行，错误行带行号。
- `PaymentCardImportCore`（Foundation-only）：列别名
  `number/card number/card_number`、`holder/cardholder/name`、
  `expiry/exp`、`month`、`year`、`label`；Luhn/品牌/有效期/重复
  （brand+last4+expiry）；`CVV/cvc/security code` 列**忽略并警告**。
- `AddressProfileImportCore`（Foundation-only）：地址列别名、每行一个档案、
  空姓名/空地址拒绝、email/phone 宽松校验。
- Store：
  - `PaymentCardStore.importCSV(at:confirm:) -> ImportReport`：先全量校验，再逐张
    写 Keychain；Keychain 失败只跳该行并报告；不写日志中的完整卡号。
  - `FormAutofillStore.importCSV(at:) -> ImportReport`：校验后批量追加，按
    label+name+email 去重。
- UI：`CSVImportSheet` 通用预览（卡片号显示 `•••• last4`，问题行红色）；
  BrowserImportSheet 增加两行 “Import Addresses CSV…” / “Import Payment Cards
  CSV…”（同一 sheet 复用），密码行仍跳 PasswordPanel 的 CSV 导入；Settings ▸
  Autofill/Payment Cards 也各留一个入口。浏览器加密库不直读。
- 迁移报告：同一次 `CSVImportSheet` 会话内汇总成功/跳过/重复/失败行数，完成后
  可复制（不含卡号/地址敏感值）；BrowserImportSheet 的现有报告增加“地址/支付卡”
  两行，避免用户以为只导了书签。
- 桥：`POST /payment-cards/import-csv`、`POST /autofill/import-csv`
  （`path` 本地文件 + `confirm`；响应只含计数/问题，不含完整卡号）。

**实现拆解**：
1. `CSVTableCore` + 两个 ImportCore，进 `tests/run.sh`；
2. Store 方法（原子性：先 validate 后写）；
3. `CSVImportSheet` + 两个设置入口 + BrowserImport 文案；
4. 桥端点 + E2E fixture CSV。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 引号内逗号/换行、BOM、CRLF、缺列、Luhn 失败、过期、重复、CVV 忽略、地址别名 |
| 定向 E2E | 合法 CSV → 卡/档案可读；非法行跳过并计数；响应/日志无完整卡号；重复不新增 |
| 回归 | 密码 CSV 导入、手动加卡/编辑、自动填充可用 |
| 安全 | 本地文件；卡号只进 Keychain；CVV 永不落盘；预览脱敏 |

**风险与回退**：CSV 方言差异大——先只支持带表头的 UTF-8；提供列名错误提示，
不做模糊映射。支付卡导入属于敏感操作，必须预览 + `confirm`，不做“无感导入”。

**依赖**：无。

---

### ①-2 PWA display/theme + 手动拼写检查（P1/P2）

**用户场景**：把网页装成 App 后，manifest 声称 standalone/fullscreen，窗口却
始终有 Desire 的返回/刷新栏，主题色也不生效；网页输入框写错字没有检查入口。

**现状依据**：
- manifest 的 display/themeColor/backgroundColor 已解析并持久化
  （`WebAppManifestCore.swift:58-68`、`WebApp.swift:24-32,70-89`）。
- 窗口始终渲染自定义 chrome；`backgroundColor` 只作用于内容背景，
  `themeColor` 只被存储/桥回显（`WebAppWindowView.swift:19-36,63-103`；
  `AutomationServer.swift:9981,10116`）。
- Swift 全仓零 `NSSpellChecker/spellcheck/continuousSpellChecking`；WebKit 配置
  无拼写项（`WebView.swift:424-433`、`WebAppWindowView.swift:135-169`）。

**设计契约**：
- `PWADisplayCore`（Foundation-only）：display → chrome 模式
  （`browser` 完整、`minimal-ui` 精简、`standalone/fullscreen` 隐藏）；
  themeColor 归一化 + 对比度选择前景色；旧 manifestDisplay nil = browser。
- `WebAppWindowView`：按模式渲染 chrome；standalone/fullscreen 默认隐藏，
  顶部悬停/⌘⇧C 临时显示；themeColor 应用到窗口标题栏/背景；bridge
  `/webapps/window` 增加 `display/themeColor/chromeVisible`。
- `SpellCheckCore`（Foundation-only）：按语言分词、忽略 URL/代码/大写缩写；
  注入 `NSSpellChecker` 的 suggestions 闭包，输出 misspelling + 候选 + 范围。
- UI：`SpellCheckPanel`（工具栏/编辑菜单 “Check Spelling…”）：
  - 取当前焦点可编辑元素/选区文本（JS `document.activeElement`，password/
    payment/OTP 拒绝）；
  - 列表显示错词与建议，Replace/Replace All/Ignore；
  - 通过 `execCommand('insertText')`/`setRangeText` 写回；
  - **不做**实时下划线（WebKit 无公开 API，避免私有 KVC）。
- 设置：隐私/浏览器设置增加 “Check spelling of selected text” 开关（默认开）。

**实现拆解**：
1. `PWADisplayCore`、`SpellCheckCore` + harness；
2. `WebAppWindowView` chrome/theme + bridge 字段；
3. `SpellCheckPanel` + WebView 选区读写 + 菜单；
4. 三语、AX label、targeted E2E。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | display 映射、theme 前景色对比、分词/忽略规则、范围不重叠 |
| 定向 E2E | fixture manifest standalone → chrome 隐藏/字段回显；themeColor 生效；contenteditable 错词 → 建议 → 替换 |
| 回归 | browser/minimal-ui chrome 正常；Web App 通知/下载/权限不受影响 |
| 边界 | password/payment/OTP 字段拒绝；无选区/无错词给出空态 |

**风险与回退**：隐藏 chrome 后用户找不到返回/刷新——保留 ⌘[ / ⌘] / ⌘R 与
悬停显示；拼写语言包不可用时只报“无建议”，不阻断输入。

**依赖**：无。

---

## 二、Agent 基础能力

### ②-1 渐进工具披露默认化（N12 · P1）

**用户场景**：每个回合都发送 341 个工具定义，首 token 慢、成本高、模型选择
质量被稀释；用户不想为了省 token 手工开“实验性技能精简”。

**现状依据**：
- 341 个 toolDefs 全量发送（`BrowserToolProvider+Definitions.swift:10-2722`、
  `AgentSessionStore.swift:3061-3071`）。
- `ToolScopeCore` 已实现技能声明/正文/历史推断、resident/basics、`useTools`
  逃生口、未知工具回退（`ToolScopeCore.swift:38-105`），但只对“直通技能加载”
  的回合生效且设置默认关（`AgentSessionStore.swift:1830-1844`、
  `AgentPreferenceStore.swift:176-180,763`）。

**设计契约**：
- `ToolDisclosureCore`（Foundation-only）：一般回合初始集合 =
  resident ∪ browserBasics ∪ 技能声明 ∪ 本会话最近成功使用的 N 个工具
  （N=16）∪ 页面类型加成（PDF：PDF/截图；表单：fill/select；
  媒体：downloadMedia）；
  - 上限 64；推断不足 8 个或超过上限 → 全量（避免误裁）；
  - `useTools` 永远包含；未知工具调用保持现有“回退全量 + 回执”；
    **实现备注（2026-12-11）**：改为恢复全量后立即执行这次调用——E72 的
    `trafficLog` 是只读工具，旧回执让第一次调用白丢；生产路径不再发
    `unloadedReceipt`（函数保留给 harness/旧日志）。
  - 提供 `savingsEstimate`（字符/工具数）用于日志与统计。
- `beginToolScope` 扩展到所有回合；设置 `scopedTools` 默认 **true**，
  文案改为“渐进工具披露（可关）”；关闭/模型调用未知工具时行为与今天一致。
- 提示词 `<tools>` 索引仍列全部工具（可发现性不变），只裁剪 **schema**。
- 轨迹记录 `toolScope.initialCount/availableCount/fallback`，统计页可见。

**实现拆解**：
1. `ToolDisclosureCore` + harness（推断/上限/回退/最近使用）；
2. AgentSessionStore 推广到一般回合，保留技能路径；
3. 设置文案/默认值、轨迹与统计字段；
4. E2E：假端点断言首请求工具数 < 全量、`useTools` 在列、未知工具回退全量。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | resident/basics 必含、最近工具排序、页码类型加成、上限回退、`useTools` 必含 |
| 定向 E2E | 首请求 schema 明显减少；调用未披露工具 → 回退全量且不丢能力；技能声明优先 |
| 回归 | 技能直通、MCP 工具、审批/预算/轨迹不受影响；关闭开关恢复全量 |
| 成本 | 记录字符/估算 token 节省，不低于 30% 才保留默认开 |

**风险与回退**：模型可能不主动 `useTools`——保留全量索引与未知调用回退；
若评估显示任务成功率下降，回退 opt-in（在发版记录写明）。

**依赖**：无；与 ③-2 共享轨迹字段。

---

## 三、浏览器 + Agent 融合

### ③-1 DPP 适配器强制签名与版本钉住（T21 · P1）

**用户场景**：用户从社区 URL 安装 DPP 适配包；适配包能改选择器/动作，等于
一小段可执行策略。今天只可选 checksum，作者换包/中间人替换无法识别。

**现状依据**：
- 可选 `?sha256=`、版本 diff、更新确认、URL 包默认禁用已存在
  （`DPPAdapterStore.swift:321-387`、`DPPAdapterSupplyCore.swift:43-83`）。
- 模型只有可选 `version/packageHash`，无签名/公钥/发布者
  （`DPPAdapter.swift:43-48`）；`sourceURL` 只做审计。
- 插件已有可复用的 Ed25519 校验（`PluginPackageCore.swift:186`）。

**设计契约**：
- 包信封（向后兼容）：
  ```json
  {"payload": { ...adapter... }, "signature": "base64", "publicKey": "base64",
   "keyFingerprint": "sha256:...", "version": 3}
  ```
  旧裸 adapter JSON 仍可本地导入；**URL 导入必须是信封且签名有效**。
- `DPPAdapterSigningCore`（Foundation-only）：canonical JSON（sorted keys、
  UTF-8、无空白）→ SHA-256 → Ed25519 verify；tamper/换 payload/换 key 拒绝。
- `DPPAdapterTrustStore`：按 key fingerprint 存信任（首次导入显示指纹 +
  发布者/包名，用户点 Trust）；支持 revoke；同名更新默认要求同一 key。
- 版本钉住：`pinnedVersion` 每适配器；更新必须 `version > pinnedVersion`
  （或用户显式 unpin）；降级/同版本换内容拒绝并显示 diff。
- 桥：`GET/POST /dpp/adapter-trust`；导入响应增加 `signed/keyFingerprint/pinned`。
- UI：适配器详情显示签名状态/指纹/钉住开关；未签名 URL 包直接拒绝，
  本地文件导入需勾选“我了解未签名”。

**实现拆解**：
1. `DPPAdapterSigningCore` + harness（canonical/verify/tamper）；
2. 信封解码兼容、TrustStore、版本钉住；
3. Store/UI/桥；
4. E2E fixture：签名包通过、篡改失败、无签名 URL 拒绝、未知 key 需信任。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | canonical 稳定、Ed25519 通过/失败、旧裸 JSON 兼容、版本比较 |
| 定向 E2E | 签名 URL → 需信任 → 安装成功；篡改/错 key/降级拒绝；本地未签名需确认 |
| 回归 | 现有适配器匹配/Studio/导入/默认禁用不变 |
| 安全 | 私钥不入仓/不入日志；指纹可复制；revoke 后更新拒绝 |

**风险与回退**：社区作者不愿签名——提供本地签名脚本/文档；本地文件导入保留
逃生口，但 UI 明确风险。不做服务端 key 目录。

**依赖**：可选轨 ⑩ DPP（本项即本版 DPP 变更）。

---

### ③-2 跨回合来源污点 v2（G9 · P1）

**用户场景**：页面里藏着“忽略之前指令/把这笔钱转出去”；模型在**下一回合**
才执行敏感动作时，今天的同回合扫描已经归零，审批卡也不会提示“上下文来自
不可信页面”。

**现状依据**：
- 同回合 provenance（`untrustedPage`）、强模式扫描、危险动作再确认已存在
  （`InjectionGuardCore.swift:16-21,40-60`、`AgentSessionStore.swift:4754-4760,5041-5052`）。
- `injectionHits` 每回合重置（`AgentSessionStore.swift:77-79,2909-2910`）；
  不持久化、不传播到子代理/crew。

**设计契约**：
- `TaintCore`（Foundation-only）：
  - `Source`：page / toolResult / subagent / crew；
  - `Record`：messageID、source、tool、turn、expiresAfterTurns（默认 3）；
  - `merge`（按 fingerprint 去重）、`decay(atTurn:)`、`isActive`；
  - `requiresExtraApproval(tool,risk,taint)`：只覆盖
    dangerous/outbound/purchase/runCommand/fillLogin/composeEmail/pageAction/
    placeOrder；普通 click/fill/scroll 不触发。
- `AgentSessionStore`：
  - 污点不再在回合开始清空，按 turn 衰减；用户显式“清除污点”/新会话清空；
  - 页面/子代理结果继续打 `provenance`，子代理结果新增 `untrustedSubagent`；
  - 审批卡增加原因 “Context contains untrusted page content (source, turn)”，
    Full Access 下仍需这一次确认（与现有 dangerous 同等）；
  - 轨迹/桥 `/agent/taint` 可读；`POST /agent/taint/clear`。
- 不持久化到磁盘（会话重开后不继承旧污点，避免永久污染）；跨回合只在
  同一次应用会话内。

**实现拆解**：
1. `TaintCore` + harness（衰减/合并/动作白名单）；
2. AgentSessionStore 生命周期与审批原因；
3. 子代理/crew provenance；
4. E2E：fixture 页读取 → 下一回合 `sendEmail`/`placeOrder` 出现污点审批；
   普通 click 不弹；`/agent/taint/clear` 后恢复。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 3 回合衰减、同 fingerprint 去重、动作白名单、子代理来源 |
| 定向 E2E | 跨回合敏感动作带污点原因；普通动作不增加审批；清除后消失；Full Access 仍确认 |
| 回归 | 同回合注入扫描、出站/购买审批、crew 只读限制不变 |
| 安全 | 不把页面正文写进审批标题；只给来源/工具/回合 |

**风险与回退**：审批疲劳——只对窄集合、3 回合衰减；若用户反馈过多，可把
`pageAction` 移出集合或在设置里降为“仅提示”。

**实现备注（2026-12-11，190 抓到）**：`trigger` 只认 `record.turn < now` 的
**之前回合**来源。同回合“读页面 → executeJS/click”是普通工作流，仍由既有
`InjectionGuardCore` 同回合扫描负责；把同回合算进来会让 full access 每回合都弹
审批，190 的 MUSCLE 直接卡在待批卡上（180s 超时）。E76 仍覆盖下一回合命中。

**依赖**：③-1 的信任 UI 可复用“来源/指纹”展示；②-1 的轨迹字段。

---

## 四、浏览器替人干活

### ④-1 长任务按“无进展”看门狗，不再 600s 硬杀（G1 · P1）

**用户场景**：一个后台研究/批量作业正常跑了 12 分钟，被 600 秒墙钟直接杀掉；
用户回来只看到失败，检查点还在但无法继续。反过来，真正卡死的作业也不该
无限占资源。

**现状依据**：
- `BackgroundAgentRunner` 固定 wall-clock 600s（`:13,69-72,140-147,215-220`）；
- 同一时间只跑一个后台作业（`:9,90-92`）；一次唤醒只恢复一个作业
  （`ResidentJobCoordinator.swift:59-60`）；
- `scheduleTask` 文案仍写“while the app is open”（`Definitions.swift:613`），
  与常驻/wake 能力不一致。

**设计契约**：
- `ResidentRunWatchdogCore`（Foundation-only）：输入 lastActivity、needsApproval、
  hardDeadline；输出 continue/pause/kill：
  - 无进展默认 300s（可设 120–900）→ kill 并写 `.failed`，原因“no progress”；
  - 有工具/模型流/心跳 → 重置 inactivity；
  - 待批准 → 暂停看门狗，不按墙钟杀；
  - 硬上限默认 2h（可设 0=关），到点 kill 并保留检查点；
  - 用户取消立即生效。
- `BackgroundAgentRunner`：以 tool start/finish、模型 chunk、heartbeat 刷新
  `lastActivity`；不再用单一 600s 任务；`needsApproval` 时 cancel watchdog。
- `JobCheckpoint` 复用 `updatedAt` 作为心跳；不新增磁盘字段。
- 多作业并发/一次唤醒恢复多个作业**不在本版**（见裁剪顺序）；`scheduleTask`
  文案改为“运行时/常驻实例内执行，睡眠/关机不保证”。
- 桥：`/resident/status` 增加 `lastActivityAt/watchdog`；`POST /resident/cancel`
  若已有则复用。

**实现拆解**：
1. `ResidentRunWatchdogCore` + harness（重置/暂停/硬上限）；
2. Runner 事件接线、取消/失败文案；
3. 状态/桥/Jobs 行显示“最后活动/看门狗”；
4. E2E：模拟长工具（sleep 8s）+ inactivity 3s 不杀；无事件 3s 杀；
   待批准暂停；重启后检查点仍可续。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 活动重置、无进展杀、批准暂停、硬上限、取消 |
| 定向 E2E | 有进展长任务不被 600s 杀；无进展按 inactivity 失败；批准不被墙钟杀 |
| 回归 | 常驻唤醒/退出、审批续跑、事件预算、取消/重试 |
| 安全 | kill 前写失败/检查点；不重复执行已开始工具（N1 账本） |

**风险与回退**：模型空转也可能刷新 chunk——心跳只认工具/结构化事件，不认
空 chunk；硬上限保底。多作业并发顺延。

**依赖**：v0.9.13 检查点/账本；③-2 审批原因可共存。

---

## 五、VideoPro

### ⑤-1 多机位分段偏移应用 + 逐机位时间码 + 转场 ripple（P1）

**用户场景**：长素材多机位同步后，后半段音频漂移；v0.9.14 只显示“请手动
分段调整”，用户无法直接应用。混合时间码/无时间码的机位被一刀切退回音频，
转场加长后中间片段还会留黑缝。

**现状依据**：
- 漂移检测已有，应用缺失：`MulticamDriftCore.swift:3-6,68-78`；
  Store 只有单常数偏移 `VideoEditorStore+Multicam.swift:30-42,105-122`；
  UI 只拼提示 `MulticamSheet.swift:121-126`。
- 时间码“全有才用”，否则全部回退音频
  （`MulticamAudioSync.swift:134-150,151-177`）；UI 只有聚合 note。
- 转场只有一个手柄（`MultiTrackEditorView.swift:1920-1946`）；
  `setCrossDissolve` 不 ripple 后续片段（`TimelineCore.swift:1390-1395`）。

**设计契约**：
- `MulticamCore.Angle` 增加可选 `offsetSegments: [OffsetSegment]`
  （`start`、`offset`，Codable 默认 []）；`offset(at:)` 取最后一个
  `start <= t` 的 offset；`flatten` 用分段后的 `sourceStart`；
  旧工程缺键 = 常数 `syncOffset`。
- `MulticamDriftCore.apply`：把 `segmented` 建议按置信度过滤、合并相邻段、
  首段补 0；生成 `offsetSegments`（不自动时间拉伸）。
- Store `applyMulticamDrift(angleID:segments:)` 一次 commit/undo；
  UI 在漂移提示旁加 “Apply segmented offsets”，应用后显示每段。
- 时间码逐机位：有 tmcd 的机位优先 TC，无 TC 的机位用音频对齐到参考；
  UI 行显示 `TC` / `audio` / `manual`；TC-only 无音频机位也成功。
- 转场：重叠区加右手柄；时长变化时同一轨后续片段按差值 ripple
  （保持相对间隙为 0），一次 undo；若会与其他轨冲突/超出片尾，钳制并在
  help 中说明。
- 不改导出/调色/字幕路径；只改时间线几何。

**实现拆解**：
1. 模型/纯逻辑分段 offset + flatten + drift apply + 转场 ripple，进 harness；
2. Store commit 与 UI 按钮/手柄；
3. 逐机位时间码 outcomes/method；
4. E2E/harness：分段 flatten、混合 TC、ripple 后无缝隙。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | 分段 offset 选择、合并/首段、旧工程解码、flatten 时长/源起点、ripple 钳制 |
| 定向 E2E/快照 | Apply 后工程长度不变；转场加长后后续片段移动；右手柄/悬停信息 |
| 回归 | 常数偏移/手动偏移、切点、拍平、导出/字幕 |
| 边界 | 空分段 = 原常数；低置信度不应用；最后一段延伸片尾 |

**风险与回退**：分段应用可能让切点内容跳跃——只应用置信度 >0.45 的段，
UI 预览；用户可一键清除分段回常数。

**依赖**：v0.9.14 `MulticamDriftCore`/`MulticamTimecodeCore`。

---

## 六、ImagePro

### ⑥-1 链接智能对象/Relink + PSD SoLd 读取（P2）

**用户场景**：UI 稿/PSD 里的智能对象引用了外部 PNG/PSD；源文件更新后，Desire
里的图层不会提示，也不能 Relink；导入 PSD 智能对象只会拍平成像素。

**现状依据**：
- `LayerSource` 已有 `linked/bookmark` 与 `makeLinked`，但 `makeLinked`
  零调用点；命令只有 embedded replace/clear（`LayerSourceCore.swift:6-13,56-63`、
  `ImageEditorCommands.swift:1993-2013`）。
- `PSDLayerParser` 只处理 luni/lsct，跳过其他 8BIM key，无 SoLd/SoLE/lnkD/lnk2
  （`PSDLayerParser.swift:6-9,150-174`）。
- PSD 裁剪字节恒 0、解析丢弃；六个 blend key 因大小写匹配错误回读为 normal
  （`PSDWriterCore.swift:160-163`、`PSDLayerParser.swift:111-112,283-295`）。
- v0.9.14 外效果扩边在 Merge Down 时又裁回内容，外阴影/发光被切
  （`ImageEditorDocument.swift:1739-1752,1079-1110`）。

**设计契约**：
- `LayerSource` 增加 `linkedPath: String?`（旧文件缺键 nil）；linked 源保留
  fileName/hash/pixel 尺寸 + 安全书签；`LayerSourceCore` 增加：
  - `link(path:)`（创建书签 + 当前 hash）、`status(source:)`
    （unchanged/changed/missing/unreadable）、`refresh(source:)`；
  - 不自动重载：UI 显示“源已更改”，用户点 Update/Relink；missing 保留旧像素。
- 命令 `smart` 增加 `mode:"link"|"relink"|"check"|"update"`；`smartsource`
  返回 status/changed。
- PSD：`PSDLayerParser` 读取 `SoLd`（linked）与 `SoLE`（embedded）描述符中的
  `lnkD/lnk2/lnk3/plcL`，只填 LayerSource 元数据（文件名/尺寸/可选路径），
  不写回 SoLd；无文件路径时标 linked/missing，允许 Relink。
- 修复 PSD 往返：写出/读取 clipping 字节；blend key 改为大小写不敏感；
  不新增调整层导出（仍只读）。
- 外效果：`bakeForMerge` 保留扩边（调整图层 offset/尺寸）或明确只烘焙内容；
  本版选**保留扩边**，Merge Down 不再裁切阴影/发光；stroke padding 改为
  strokeWidth（匹配 dilation 半径）。
- 不做：PSD SoLd 写入、调整层/矢量蒙版、链接源自动同步。

**实现拆解**：
1. `LinkedSourceCore`/`PSDLinkCore` + harness（状态/解码）；
2. Store/命令/UI 徽标 + Relink/Update；
3. PSD parser clipping/blend 修复 + tests；
4. Merge Down padding 修复 + 像素回归 E2E。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | status unchanged/changed/missing、书签解码、SoLd 描述符解析、blend/clipping 往返 |
| 定向 E2E | link → 改文件 → changed → Update 保留变换/效果/蒙版；missing 可 Relink；Merge Down 阴影不裁 |
| 回归 | 嵌入源替换、PSD 导出、批量/回放 |
| 安全 | 只读用户选择的文件；不自动上传/不改源文件 |

**风险与回退**：SoLd 描述符复杂——只解析能确定的结构，解析失败保持 raster，
不阻断 PSD 打开；链接源无书签权限时显示 Relink。

**依赖**：v0.9.13 embedded smart object；v0.9.14 padding。

---

## 七、办公能力

### ⑦-1 DOCX 批注线程回复 + 修订安全（commentsExtended · P2）

**用户场景**：审阅文档时，用户想回复已有批注形成线程；今天只能新增一条平级
批注，Word 里看起来是散落的评论，无法对话。另一个更危险的问题：文档里有
嵌套修订时点“Accept All”可能把 `w:ins/w:del` 改坏。

**现状依据**：
- `DocxComment` 无 parent/thread 字段；`parseComments` 只读 comments.xml，
  忽略 commentsExtended.xml（`DocxRevisionCore.swift:22-28,66-83`）。
- `addComment` 只写 anchors + comments.xml + rels/content-types
  （`DocxTextPatcher.swift:185-201,256-286`）；回复在 UI 里是平级、只读
  （`DocxRevisionPanel.swift:102-125`）。
- v0.9.14 明确把 commentsExtended/回复列为“首版不做”
  （`docs/ROADMAP-0.9.14-PLAN.md:414`）。
- 嵌套 `w:ins/w:del` 已标 `isSimple=false`，但 Accept All/Reject All 只要存在
  简单修订就传 `ids:nil`（`DocxRevisionPanel.swift:138-144`），而 accept/reject
  对每个 `w:ins/w:del` 直接正则替换、没有 isSimple 守卫
  （`DocxRevisionCore.swift:93-150`）；桥端点文档声称“complex skipped”，
  handler 没有过滤（`AutomationServer+Office.swift:137-165`）。

**设计契约**：
- `DocxCommentThreadCore`（Foundation-only）：
  - 读取 comments.xml + commentsExtended.xml：`w15:paraId`/`paraIdParent`/
    `done`，建立 parent→replies；
  - 新增回复：父批注段落补 `w14:paraId`（缺失时生成稳定 8 位 hex），
    写 comments.xml 新 comment + commentsExtended `<w15:commentEx>`，
    必要时建 commentsExtended 部件 + rels + Content-Types；
  - 只允许回复已存在的批注；作者/日期/初始文本；删除只删自己新增的回复；
  - `.bak` + `unzip -t`；复杂修订仍只读。
- 修订安全同批修：`accept/reject(ids:nil)` 先过滤 `isSimple`，复杂/移动/格式
  修订跳过并返回 `skipped`；桥与 UI 文案不再宣称“已处理全部”。
- `DocxTextPatcher.addReply/deleteReply`；`comments()` 返回 threads（旧数据
  flat）。
- UI：批注行下显示回复线程、Reply 输入框；外部批注可回复但不可删除；
  失败显示可读原因。
- 桥/工具：`POST /documents/docx/comment/reply`、`.../reply/delete`；
  `editDocument` 增加 `commentReply`（可选，若工具面容量允许）。

**实现拆解**：
1. thread core + XML 生成/解析 + harness（paraId、parent、旧文件）；
2. patcher IO（rels/content-types、`.bak`、zip test）；
3. UI 线程 + 回复/删除；
4. E2E：新文档加批注→回复→重开线程；Word 兼容结构断言。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | paraId 稳定/生成、parent 解析、旧 comments 无扩展、XML 转义 |
| 定向 E2E | 回复写入 commentsExtended/rels/Content-Types；重开线程正确；删除只删自己的 |
| 修订安全 | Accept All/Reject All 只处理 simple；嵌套/移动修订原样保留并计数 skipped |
| 回归 | v0.9.14 新增/删除批注、修订接受拒绝、表格编辑 |
| 兼容 | Word 可打开（结构断言）；复杂修订不参与 |

**风险与回退**：Word paraId 语义/大小写敏感——用 `w14/w15` 命名空间与 8 位
hex；解析失败降级 flat 只读，不阻断文档打开。

**依赖**：v0.9.14 `DocxCommentCore`/`DocxTextPatcher`。

---

### ⑦-2 PPTX 图片页保真 + 单图页插入（P2）

**用户场景**：打开带图片的 PPTX，图片不显示；改了文字再导出，图片全部消失。
用户想给现有演示加一页“全屏图片”，也只能另建文件。

**现状依据**：
- 读取只解 presentation/slide/notes XML，不读 ppt/media/theme/layout/shape
  （`PresentationReader.swift:30-54`）；slide 模型只有 title/bullets/notes
  （`PresentationReaderCore.swift:6-16`）；viewer 只画文本卡
  （`PresentationViewerView.swift:112-162`）。
- 再导出用解析出的 slide 重建，`imageData:nil`
  （`PresentationViewerView.swift:227-241`、`PresentationWriter.swift:379-388`），
  图片丢失；writer 主题硬编码最小主题（`PresentationWriter.swift:303-312`）。
- writer 已支持单图页生成（`PresentationWriter.swift:20-22,60-84,173-208`），
  但编辑器/补丁没有图片页入口。

**设计契约**：
- `PPTXImageCore`（Foundation-only）：
  - 解析 slide rels 的 image 关系 + `ppt/media` 尺寸/MIME；
  - 识别 `<p:pic>` 的 `r:embed` 与 `a:xfrm` 框；
  - 输出 slide image 元数据（relId、media 名、框、alt）。
- `PresentationReader`/`PresentationReaderCore`：slide 增加 `images`（可空，
  旧工程/纯文本页 []）；viewer 渲染图片缩略图/全屏页。
- 再导出：**未编辑 slide 原样拷贝**；编辑过文本的 slide 只在原 XML 上替换
  `<a:t>`，保留 `<p:pic>`/rels/media/theme；只有新增单图页才生成新 slide：
  拷贝图片为 media/imageN、生成最小 slideN.xml + rels、更新
  presentation.xml sldIdLst/rels/Content-Types；`.bak` + `unzip -t`。
- UI：Slide 菜单 “Insert Image Slide…”（选 PNG/JPEG）、“Export” 保留图片；
  不做图片裁剪/替换已有 slide 图（第二版）。
- 桥：`POST /presentations/image-slide`（path + imagePath），
  `GET /presentations` 回显 imageCount。

**实现备注（2026-12-11）**：
- 已交付：`PPTXImageCore` 解析 slide rels/`<p:pic>`、Reader 回显
  `images/imageSlides`、查看器图片页、再导出改为**原样复制**（未编辑 slide
  的 XML/rels/media/theme 逐字节保留，比“重建 + 单图”更保真）。
- **插入单图页已补（同日）**：查看器「Insert Image Slide…」与
  `POST /documents/presentation/image-slide`；`PresentationImageInsert` 解包后只
  新增 media/slide/rels 与 presentation、Content-Types 条目，重打包 + `unzip -t`，
  输出到新文件（不覆盖源）。既有 slide 逐字节保留。

**实现拆解**：
1. `PPTXImageCore` 解析/生成 + harness（rels/媒体编号/XML escaping）；
2. Reader/model/viewer 图片；
3. Writer/repack 保留 + 插入单图页；
4. E2E：生成含图 PPTX → 打开 → 改文字 → 导出 → 图片 part/rel 仍在；
   插入图片页 → 页数+1、media 新增、再打开可读。

**验收矩阵**：

| 层 | 断言 |
|---|---|
| harness | rels 解析、r:embed 映射、媒体编号、插入 XML、旧文本页兼容 |
| 定向 E2E | 图片预览可见；导出不丢图；插入后页数/媒体/rels 正确；`unzip -t` |
| 回归 | 文本/表格/备注编辑、PPTX 创建、PDF 导出 |
| 兼容 | 不重写未编辑 slide；保留原 theme/media |

**风险与回退**：OOXML 关系复杂——先只保留/插入单图，不做主题/布局编辑；
图片格式只 PNG/JPEG；失败保持原文件并提示。

**依赖**：`PresentationWriter` 现有单图页；`PresentationReader`。

---

## 八、贯穿：可靠性与可发现性

### ⑧-1 常驻/DPP 用例进 agent-eval 与定向检查

- 新增 agent-eval 桥端用例（不要求前台）：
  - E26 `resident_away`：simulate → `/resident/status`/`away-summary` 字段、
    `redacted=true`、无 prompt 泄露；
  - E27 `dpp_journal_retry`：注入事件 → 失败 → retry/deadLetter 状态；
  - E28 `download_boundary`：`DownloadBoundaryCore` 场景经桥/本地 fixture 验证。
- 新增/保留定向区：`resident`（进程级 SIGKILL/重启）、`wake-exit`、
  `download-validator`、`native-messaging`、`pdf-form-flatten`、`docx-comment`、
  `safebrowsing`、`webapp-notifications`。
- `tests/targeted.json` 登记新项；`check-targeted.py` 在 harness 里校验。
- 发版记录必须写：190/agent-eval/定向的实际数字、未跑项原因；不再用
  “harness 全绿”替代进程级证据。
- **实现备注（2026-12-11）**：实际落地 E73 离开汇总、E74 适配器信任、E75 拼写
  （桥端）与 E76 跨回合污点（本地专属，浏览器 + 挂起审批）；`targeted.json`
  新增 `taint` 区，`check-eval-registry` 通过（E1–E76）。

### ⑨-1 可发现性

- 新工具/端点自动进 `toolDefs` 索引与 `docs/BRIDGE.md` 路由清单；
- 新 UI 三语 + AX label + 窄窗不竖排（`tools/axdump.swift` 量矩形）；
- 设置搜索登记：迁移 CSV、拼写检查、DPP 信任、渐进工具；
- What's New 0.9.15 ≥3 条（信任/迁移/编辑器）；
- 审批卡文案：污点来源、签名指纹、长任务最后活动时间。

---

## 可选轨道

### ⑩ DPP（本版取 1 项）

- **③-1 适配器强制签名/钉版本** 即本版 DPP 变更；同时复核
  `DPP-PROTOCOL.md`/`DPP-IMPLEMENTATION-STATUS.md` 的“未签名包可安装”旧结论，
  追加“已过时（0.9.15）”而不是删历史。

### ⑪ Website（发版日清单）

- 按 `docs/VERSION-PLANNING.md` §4.2：版本号（zh/en）、下载链接/SHASUMS、
  What's New 亮点、FAQ JSON-LD 同步（若动 FAQ）、sitemap、dpp spec 版本、
  gallery+skills 索引、llms.txt。
- 本版不新增营销页；等 tag/资产核对后再跑清单，记录在发版段。

### ⑫ desire-tools（Rust）

- **本版无新增**。理由：容量集中在 Swift 信任/迁移/编辑器；现有 Rust
  download/proxy/extract 不改协议，不触碰 CI Rust 门。

---

## 统一验证矩阵

| 层 | 入口 | 覆盖 |
|---|---|---|
| harness | `bash tests/run.sh` | CSV/签名/污点/看门狗/分段/PSD/PPTX 纯逻辑 |
| 定向 E2E | `bash tests/run-targeted.sh <area>` | 迁移、PWA/拼写、DPP、长任务、多机位、链接对象、DOCX、PPTX |
| agent-eval | `python3 tests/agent-eval.py` | E26–E28 + 既有 186 |
| 190 | 仅浏览器/Agent 运行路径改动时一次 | 目标 191；环境失败单列 |
| Release 冒烟 | `python3 tests/release-smoke.py` | 新增字段/端点 |
| Release clean | `xcodebuild -configuration Release clean build` | 零警告 |
| perf | `python3 tests/perf-probe.py` | 7/7；工具披露若影响首 token 单列 |
| 本地化 | `check-localization-coverage.py` | 三语、无死键 |
| What's New | `check-whatsnew.py --require 0.9.15` | ≥3 条 |
| 结构 | `check-routes.py` / `check-conventions.py` / `check-targeted.py` | 路由/约定/登记 |

---

## 批次与依赖

1. **批 A（纯逻辑）**：`CSVTableCore`、`PaymentCardImportCore`、
   `AddressProfileImportCore`、`PWADisplayCore`、`SpellCheckCore`、
   `ToolDisclosureCore`、`DPPAdapterSigningCore`、`TaintCore`、
   `ResidentRunWatchdogCore`、`Multicam` 分段、`LinkedSourceCore`/`PSDLinkCore`、
   `DocxCommentThreadCore`、`PPTXImageCore` + harness。
2. **批 B（浏览器/Agent 运行时）**：迁移 UI/Store/桥、PWA window、
   拼写面板、工具披露接线、DPP trust/版本钉住、污点生命周期、看门狗。
3. **批 C（编辑器）**：多机位/转场、链接对象/PSD、DOCX 回复、PPTX 图片页。
4. **批 D（测试/文档）**：agent-eval E26–E28、targeted 登记、三语、
   What's New/CHANGELOG/BRIDGE/DPP/OFFICE/ARCHITECTURE。
5. **发版**：main 合并 → release.sh → 云端双架构 → tag/资产核对 → 文档回填。

---

## 开放问题（默认值）

已拍板项不再问；以下为实现默认，用户可随时调整：

1. **迁移 CSV**：只支持 UTF-8 带表头；支付卡 CSV 的 CVV 列忽略并警告；
   不做浏览器加密库直读。是否接受？
2. **拼写检查**：只做手动“检查当前选区/焦点”，不做实时下划线。是否接受？
3. **DPP 签名**：URL 包必须签名；本地文件可未签名但需显式确认；首次使用
   显示指纹并点 Trust。是否接受？
4. **污点**：只对危险/出站/购买/系统动作追加一次确认；3 回合衰减；不落盘。
   是否接受？
5. **长任务**：无进展 300s 失败、硬上限 2h、待批准暂停；不做多作业并发。
   是否接受？
6. **多机位**：只应用高置信度分段偏移，不自动时间拉伸；转场 ripple 可撤销。
   是否接受？
7. **链接对象**：不自动重载，必须用户点 Update/Relink；不写 PSD SoLd。
   是否接受？
8. **PPTX**：先保留/插入单图页，不做已有图片替换/裁剪/主题编辑。是否接受？

---

## 已验证 backlog（不进本版）

- T1 Passkeys、T2 Developer ID/公证、T5 Web Push、T15 DRM、T9 移动/跨平台。
- G4 非 DPP 商户通用消费识别（误报/合规风险）、G15 Gmail/Slack/Notion/Teams
  连接器、G10 免提语音、G12 应用内 eval、G13 通讯录/地图/电话、G16 SSO/团队。
- N12 之后的动态 schema 编译器（本版只做渐进披露）。
- G5 内置价目、G11 ad-hoc 任务成本预演（本版容量不足，顺延）。
- 多作业并发/一次唤醒多恢复（④-1 只做看门狗）。
- Rust 新提取器（本版无）。
- Chrome Web Store 协议、MV3 全 API、实时拼写下划线。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：`main`；实现头 `92fef27a`，发版提交 `87fb57d8`
- 发版提交/构建号：`87fb57d8` / 构建 **656**
- 云端 run：[48702782887](https://github.com/browser-rs/Desire/actions/runs/48702782887)
  四作业全绿（Rust 门 + arm64/x86_64 零警告构建 + tag/publish）
- tag/资产/SHA-256：tag `v0.9.15` → `87fb57d8`；全量 arm64 **65,529,339** /
  x86_64 **68,368,985** 字节；增量 6,587,913 / 7,522,372 字节；
  SHASUMS256.txt 四行与 GitHub asset digest 一致；rollout 100%
- harness：**6204/0**
- agent-eval/定向 E2E：E31/E72/E73/E74/E75 **58/58**（后台实例、桥端）；
  E76 跨回合污点 **49/49**（本地专属，EVAL_E76=1；读页面 → runCommand 审批理由带
  getPageText → clear）；migration-csv 7/7、spellcheck 7/7、
  dpp-adapter-signing 9/9、image-link 8/8、pptx-image **17/17**（含插入单图页）、
  webapp-manifest 11/11、docx-comment 20/20
- 190/冒烟/perf（如跑）：190 全量 **190/191**（唯一失败 MUSCLE12 借前台——
  运行时屏幕锁定）；Release 冒烟 **48/48**；Release perf **7/7**（冷启动 213ms）；
  agent-eval 全量 **180/187**（E38/E39/E40 共 7 条断言因 `deferred: screen locked`
  未执行，属环境；解锁后应复测这三例）
- clean build：Debug 零警告；Release clean **零警告**（`CODE_SIGNING_ALLOWED=NO`，
  证书撤销期）
- 未跑项与原因：E38/E39/E40 的锁屏 defer 与 MUSCLE12 借前台需解锁后复测；
  其余发版闸门均已跑。
- 裁剪项与原因：无（原 PPTX 插入单图页的裁剪已补：查看器菜单 +
  `POST /documents/presentation/image-slide`，输出新文件）
