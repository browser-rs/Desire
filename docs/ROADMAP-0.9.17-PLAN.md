# v0.9.17 规划稿（2026-12-11）—— 普通网页也守得住 · 写回再进一步

> **状态**：**已发版**（2026-12-11；`main@fbbfa151`，构建 **658**，tag `v0.9.17`）。
> 云端 run [48792250424](https://github.com/browser-rs/Desire/actions/runs/48792250424)
> 四作业全绿，14:39Z 发布。基线：v0.9.16 发版提交 `53347c8c`（构建 657，
> tag `v0.9.16` → `53347c8c`）。版本号：0.9.16 → 0.9.17。
> **交付（10/10 + 可选轨）**：③-1 普通消费 10/10 E2E、③-2 破坏性围栏 12/12、
> ④-1 队列落盘 11/11 进程级、⑤-1 主体蒙版 7/7、⑦-1 XLSX 图表写入 11/11、
> ①-1 下载检查 13/13、①-2 commands 9/9 + 媒体闸门 9/9、⑦-2 DOCX 修订 12/12、
> ②-1 工具相关性（harness + 接线）、⑥-1 PSD SoLd（harness 往返）、⑫ Rust RTF
> （5 个单测）。harness **6430/0**，Debug 零警告；合并定向 E2E **9 区全绿**。
> **发版闸门**：190 **189/191**（提醒创建/完成闭环两条 EventKit TCC 授权窗，
> 环境项；MUSCLE12 前台借用通过）；agent-eval **190/190**；Release 冒烟 **48/48**
> （冷启首跑 40/48，二次复跑全绿）；perf **7/7**（冷启动 216ms）；Release clean
> 零警告；Rust fmt/clippy/test 全过；本地化 6834 键、What's New 0.9.17 通过。
> **资产**：全量 arm64 65,926,424 / x86_64 68,782,103；增量 6,721,049 / 7,671,851；
> SHASUMS 四行与 GitHub digest 一致；rollout 100%。
> **未做/未验**：②-1 无独立 E2E；⑥-1 无 E2E、Photoshop 真机未验；⑤-1 真实人物
> 观感需手动验证。
> **主题**：七个产品主题全部落点——① 下载安全检查 + 扩展 commands/媒体捕获闸门；② 动态工具选择 v2；
> ③ 普通页面消费授权 + 破坏性动作围栏；④ 常驻队列落盘与并发设置；
> ⑤ Video 主体蒙版渲染与跟踪；⑥ PSD 链接智能对象写回；⑦ XLSX 图表写入 +
> DOCX 修订写入。可选轨道：⑫ Rust RTF 提取器；⑩ DPP 本版无协议变更（只盘点）；
> ⑪ Website 发版日清单 + 2026 Q4 季度巡检。
> **核实先于规划**：已按 file:line 剔除“看起来缺、实际已存在”的候选，清单见 §0.3。
> **修订**：2026-12-11 第二稿——按 2026-12-10 缺口报告逐条复核，新增 ①-2
> （T3/N8 扩展 commands + T22 媒体捕获），补 §0.7.1 验收信号映射与 §0.7.2 非目标对齐。
> **不做**：passkey/公证/Web Push/DRM/跨平台（外部/定位）；Chrome Web Store；
> MV3 完整 service worker；
> 通用跨源 iframe；指纹随机化；应用内 eval；第一方连接器；团队/SSO；
> WebRTC 网络层 kill switch；云端下载信誉/在线扫描；DOCX 表格/域内修订；
> Video 手动 rotoscoping/嵌套序列/音频 EQ；PPTX 主题/版式编辑。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（v0.9.16 后） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 标签/书签/历史/下载/PDF/阅读/同步/手势/PWA/扩展运行时成熟；下载后无签名/隔离/内容检查；扩展无 commands；WebRTC 开关只置空 peer/data，不拦摄像头/麦克风/屏幕捕获 | ①-1 下载安全检查（本地 codesign/spctl/quarantine/压缩包内容）；①-2 扩展 commands + WebRTC 媒体捕获闸门 | Chrome Web Store、MV3 完整 service worker、指纹随机化、同形域名规则 |
| ② Agent 基础 | 341 工具、渐进披露（静态）、记忆/冲突复核/技能/审批/预算/轨迹/fallback 完整；工具选择只看常驻/最近/页面类型，不看本回合语义 | ②-1 动态工具选择 v2（回合文本 + 页面 + 失败历史） | 上下文压缩 v2（现有 digest 已够）、应用内 eval、连接器 |
| ③ 融合 | DPP 事件/签名/污点/审批完整；消费授权只覆盖 DPP checkout；普通页面 pay/delete/publish 只有“一次点击白名单” | ③-1 普通页面消费授权；③-2 破坏性动作围栏 | 通用 iframe、完整页面撤销、出站动作扩展 |
| ④ 替人干活 | 常驻 v2、并发 1–3、审批续跑/检查点/租约/看门狗完整；队列只在内存（waiters），重启丢排队，无并发设置 UI | ④-1 队列落盘 + 并发设置 + Jobs 排队视图 | 跨设备接力、任务模板市场 |
| ⑤ VideoPro | 多机位/关键帧/调色/多轨/字幕/形状蒙版完整；`ClipMaskCore.subject` 已存但合成器**未渲染**，无跨帧跟踪 | ⑤-1 主体蒙版真正渲染 + Vision 跟踪关键帧 | 手动贝塞尔 rotoscoping、嵌套序列、音频 EQ/压缩 |
| ⑥ ImagePro | 图层/蒙版/效果/调整层/智能对象/PSD 往返完整；PSD 链接智能对象只读不写（SoLd 读、导出无 SoLd） | ⑥-1 PSD SoLd 链接智能对象写回（默认实验开关） | 矢量蒙版、智能滤镜栈补全、PSD 真机验证 |
| ⑦ 办公 | DOCX/PPTX/XLSX/PDF/Markdown 主干齐全；XLSX 图表只读、DOCX 修订只读 | ⑦-1 XLSX 图表写入；⑦-2 DOCX 修订写入 | PPTX 既有图片替换/主题、PDF 表单创建、DOCX 复杂修订 |

### 0.2 范围守卫

- **必做（P0）**：
  - ③-1 普通页面消费授权（G4；安全主线，误买一次代价高）；
  - ④-1 常驻队列落盘（v0.9.16 明确遗留的可靠性缺口）；
  - ⑤-1 `subject` 蒙版渲染修复（v0.9.16 已存字段未生效，属实现缺陷）。
- **应做（P1）**：③-2 破坏性动作围栏；⑦-1 XLSX 图表写入；②-1 动态工具选择 v2；
  ①-1 下载安全检查；①-2 扩展 commands + WebRTC 媒体捕获；⑦-2 DOCX 修订写入；
  ⑥-1 PSD SoLd 写回（实验）。
- **可裁剪（按此顺序）**：
  1. ⑦-2 DOCX 修订写入（保留只读接受/拒绝；写入顺延）；
  2. ⑥-1 PSD SoLd 写回（保留读取；写入顺延）；
  3. ①-1 下载安全检查降级为“风险标签 + 官方工具提示”，不做压缩包内容清单；
  4. ①-2 扩展 commands 先只做解析/展示，快捷键分发顺延；WebRTC 媒体捕获桩保留；
  5. ②-1 动态工具选择 v2 回退现有静态披露（保留遥测）；
  6. ⑦-1 XLSX 图表写入先只做柱状/折线（饼图顺延）；
  7. ⑤-1 主体跟踪先只做单帧主体分割（跨帧跟踪顺延，形状蒙版仍在）；
  8. ④-1 并发设置 UI 先只读（`/resident/status` 回显，设置页顺延）。
- **绝不**：
  - 为普通页面消费授权放宽 DPP 的限额/审批；检测不到金额时猜金额；
  - 破坏性动作“一律自动放行”或把确认做成可永久白名单；
  - 下载检查联网上传文件/哈希，或调用未授权商业信誉服务；
  - 在 DOCX/XLSX/PSD 原地写回时不生成 `.bak`/不跑 `unzip -t`；
  - 宣称 PSD/DOCX 与 Photoshop/Word 完全兼容（未真机验证就写未验证）；
  - 为 Video 跟踪引入私有 API 或把 Vision 失败写成“无主体”以外的假成功。

### 0.3 已剔除的“看起来缺、实际已存在”

| 候选 | 实际状态 | 证据 |
|---|---|---|
| 记忆冲突/来源审计 | 已有冲突候选、复核 sheet、来源标签、checkup 聚类合并 | `Features/Agent/AgentMemoryView.swift:23,79,353,694`；`MemoryModels.swift:30` |
| 上下文压缩 v2 | 已按用户块裁剪、机械 digest、被裁原文归档、语义摘要 | `Features/Agent/ContextCompaction.swift:9-32`；`AgentSessionStore.swift:1074` |
| Image 智能滤镜栈 | 图层已有非破坏 `adjust/filter/proFilter`、调整图层、`ImageEditPipeline` 可开关/排序/指纹缓存 | `ImageEditorTool.swift:323-333`；`ImageEditPipelineCore.swift:313` |
| 页面表单编辑撤销 | `undoPageEdit` + `page-edit-journal.js` 已记录 fillForm/type/select，导航清空 | `BrowserToolProvider+Definitions.swift:2238`；`UserScripts/page-edit-journal.js:92` |
| 扩展 nativeMessaging/options/WAR/内容脚本 | v0.9.14/v0.9.16 已交付 | `Features/UserScripts/ExtensionManifestCore.swift`；`tests/extension-options-e2e.py` |
| DPP 适配包签名/版本钉 | v0.9.15 已交付 | `DPPAdapterTrustStore`；`tests/dpp-adapter-signing` |
| 通知脱敏/离开汇总 | v0.9.14 已交付 | `GET /resident/away-summary`；`tests/resident-e2e.py` |
| Provider 故障转移 | 瞬时失败二次重试后切 fallback 档案 | `AgentSessionStore.swift:3452-3464` |
| MCP 工具风险分级 | `mcp_*` 默认 dangerous + 风险注册表/Consent Center | `ToolRisk.swift:51`；`Features/MCP/MCPToolRisk.swift` |
| 扩展 contextMenus 权限闸门 | v0.9.16 已补 | `PluginStore`/`contextMenus` 权限门 |
| PSD 调整层往返/XLSX 图表读取/PDF OCR | v0.9.16 已交付 | `PSDAdjustmentCore`；`XLSXChartCore`；`PDFOCRCore` |

### 0.4 已拍板 / 开放问题

**已拍板**：2026-12-11 用户要求“现在开始规划 0.9.17”；本稿按推荐默认执行，
开放问题未答前不阻塞实施（与 v0.9.16 同规则）。

**开放问题（默认值）**：

1. **普通页面消费授权默认开？** 默认开，但只在“支付类按钮 + 可解析金额”同时命中时
   才弹审批；检测不到金额放行（不猜）。是否接受？
2. **破坏性动作围栏范围？** 默认只拦“删除/移除/发布/取消订单/发送/提交/支付/购买/
   注销”等明确动词；普通 submit/普通链接不拦。是否接受？
3. **下载检查时机？** 默认按需（下载行 “Inspect…”），不自动对每个下载跑
   `codesign/spctl`（避免拖慢/触发 Gatekeeper 评估）。是否接受？
4. **Video 跟踪范围？** 默认 ≤60 秒、4 fps 采样、矩形/椭圆跟踪 + 关键帧；不做逐帧
   像素 rotoscoping。是否接受？
5. **PSD SoLd 写回默认关？** 默认关（实验开关），Photoshop 真机验证后再默认开。
   是否接受？
6. **DOCX 修订写入范围？** 只做简单段落/纯文本 run 的插入/删除；表格、域、嵌套修订
   跳过并 warning。是否接受？
7. **Rust RTF 提取器本版做吗？** 默认做（可选轨道 ⑫）；容量不足时整轨顺延并记录。
8. **DPP 本版是否只盘点？** 默认无协议变更，只做适配器契约/文档盘点。
9. **XLSX 图表类型？** 默认柱状/折线/饼图；3D/组合图不支持并明确提示。
10. **语言覆盖？** 维持 en/zh-Hans/zh-Hant；ja 仍顺延（65 条未进闸门）。
11. **扩展 commands 只做应用内快捷键？** 默认是；manifest `global:true` 只记录并标注
    “仅应用内”，不注册系统级 global hotkey（需事件 tap/辅助功能，违反红线）。
12. **WebRTC 媒体捕获随开关一起拦？** 默认是；新标签生效，已开标签需刷新；
    明确“JS 层，不是网络 kill switch”。

### 0.5 交付清单（规划）

| 项 | 定向检查 | 规划断言数 |
|---|---|---:|
| ①-1 下载安全检查 | `download-safety` | ~20 |
| ①-2 扩展 commands + WebRTC 媒体捕获 | `extension-commands`、`webrtc-media` | ~24 |
| ②-1 动态工具选择 v2 | `tool-selection` | ~18 |
| ③-1 普通页面消费授权 | `ordinary-spend` | ~30 |
| ③-2 破坏性动作围栏 | `destructive-fence` | ~24 |
| ④-1 常驻队列落盘 + 并发设置 | `resident-queue` | ~22 |
| ⑤-1 Video 主体蒙版渲染 + 跟踪 | `video-subject` | ~22 |
| ⑥-1 PSD SoLd 写回 | `psd-linked` | ~16 |
| ⑦-1 XLSX 图表写入 | `xlsx-chart-write` | ~22 |
| ⑦-2 DOCX 修订写入 | `docx-revisions` | ~18 |
| ⑫ Rust RTF 提取器（可选） | `sidecar-e2e` | ~12 |

数字是规划目标，实施后按实际回填；不为凑数拆断言。

### 0.6 依赖顺序

```text
③-1 普通消费 ──┬─> ③-2 破坏性围栏（共享 ActionIntentCore/审批卡字段）
               └─> 复用 PurchaseCore/PurchaseStore 限额与账本
④-1 队列落盘 ──> 复用 ResidentQueueCore.encode/decode + ResidentJobStore 原子写
⑤-1 主体渲染 ──> 复用 GradedVideoCompositor 蒙版管线 + ImageAICore 分割
⑥-1 PSD SoLd ──> 复用 PSDLayerParser/PSDWriterCore 8BIM 编解码
⑦-1 XLSX 图表 ─> 复用 XLSXChartCore 读取语义 + SpreadsheetXLSXWriter 打包
⑦-2 DOCX 修订 ─> 复用 DocxRevisionCore 解析 + DocxTextPatcher 写回
①-1 下载检查 ──> 复用 ProcessTimeout + DownloadStore 行模型
①-2 扩展命令 ──> 复用 ExtensionManifestCore/PluginStore + KeyboardShortcutStore
①-2 媒体闸门 ──> 复用 PrivacyModeStore 注入脚本（RTCPeerConnection 同路径）
②-1 工具选择 ──> 复用 ToolDisclosureCore/ToolScopeCore 回退
⑫ Rust RTF ────> 复用 crates/ext/extract 分发与 sidecar-e2e
```

纯逻辑核心全部 Foundation-only 先行；每个 Store/UI 项独立提交，不把多主题捆在
一个 commit 里。

---

## 0.7 报告缺陷收口矩阵（v0.9.16 基线）

> 口径：**已关闭** = v0.9.14–16 已交付并有测试/生产调用点；**本版收口** = 本文条目
> 覆盖；**顺延** = 本版不做、下版候选；**外部/平台** = entitlement/账号/公开 API；
> **不做** = 定位/风险取舍。编号沿用 `BROWSER-GAP-ANALYSIS-2026-12-10.md`；
> 状态以生产调用点为准，不把“有类型/有 UI”当完成（报告 §8）。

### T1–T22（传统浏览器）

| ID | 报告结论（2026-12-10） | v0.9.16 后状态与证据 | v0.9.17 处置 |
|---|---|---|---|
| T1 Passkeys | MISSING（平台） | Swift 零命中；entitlements 无 web-browser key | 外部（Apple entitlement） |
| T2 Developer ID/公证 | MISSING（平台） | `scripts/sign-app.sh` 仍自签；无 notarytool/stapler | 外部（Apple 账号） |
| T3 扩展生态 | PARTIAL | v0.9.14 nativeMessaging；v0.9.16 options/WAR/content scripts/Safari（`ExtensionManifestCore.swift:42-69`）；**无 commands**（全栈 grep 零命中）；无商店、MV3 仅 inline worker | **本版 ①-2** 补 commands；商店/MV3 完整 service worker 顺延 |
| T4 Cookie 诚实性 | FIXED | 设置文案 + 追踪保护默认开 | 已关闭 |
| T5 Web Push | PARTIAL/平台 | 运行期通知桥；WKWebView 无公开 push API | 平台 |
| T6 Safe Browsing | PARTIAL | 默认开 + 本地品牌仿冒规则（`SafeBrowsingCore.swift:227-294`）；无恶意软件源 | 顺延（无许可源）；容量富余可补混合脚本/同形域名规则 |
| T7 迁移完整性 | PARTIAL | v0.9.15 CSV 地址/支付卡 + 书签/历史导入与统一预览 | 已关闭 |
| T8 托管同步 | FIXED | 默认托管服务 + 登录/注册 | 已关闭 |
| T9 移动/跨平台 | MISSING（定位） | 仅 iOS Remote | 不做（定位） |
| T10 语言覆盖 | PARTIAL | en/zh-Hans/zh-Hant；ja 65 条未进闸门 | 顺延 |
| T11 PWA display/theme | PARTIAL | v0.9.15 已应用 display/theme | 已关闭 |
| T12 拼写检查 | MISSING | v0.9.15 手动检查（⌘;） | 已关闭 |
| T13 DoH | PARTIAL | 代理层 DoH；直连系统 DNS | 顺延（系统 DNS） |
| T14 指纹随机化 | PARTIAL | 访客已做；无 canvas/WebGL/audio 噪声 | 顺延（风险高） |
| T15 DRM | 平台 | 无 Widevine/PlayReady | 平台 |
| T16 AirPlay/Now Playing | PARTIAL | Now Playing + v0.9.16 本地 AVPlayer AirPlay（网页视频不承诺） | 已关闭（本地范围） |
| T17 DevTools Sources/Security | PARTIAL/平台 | 只有 Console/Network/DOM/Perf/Recorder | 不做（私有 API） |
| T18 Web App 通知 | PARTIAL | v0.9.14 注册 `desireNotify` handler | 已关闭 |
| T19 下载信誉 | PARTIAL | `DownloadStore.swift:190-210` 只有下载前扩展名/MIME 二次确认；无签名/隔离/内容检查 | **本版 ①-1**（本地检查；云信誉仍顺延） |
| T20 Safari 旧扩展 | PARTIAL | v0.9.16 Info.plist → Plugin 映射 | 已关闭 |
| T21 DPP 适配包供应链 | PARTIAL | v0.9.15 Ed25519 签名/信任/版本钉 | 已关闭 |
| T22 WebRTC kill switch | PARTIAL | v0.9.16 JS 层置空 peer/data，`forMainFrameOnly:false`；**未拦 getUserMedia/getDisplayMedia/mediaDevices**（`PrivacyModeStore.swift:80-96`） | **本版 ①-2** 补媒体捕获桩；网络层 kill switch 顺延 |

### G1–G16（AI 浏览器）

| ID | 报告结论（2026-12-10） | v0.9.16 后状态与证据 | v0.9.17 处置 |
|---|---|---|---|
| G1 关闭/休眠后执行 | PARTIAL | 常驻 v2 + v0.9.16 并发 1–3/多恢复；队列只在内存（`BackgroundAgentRunner.swift:62,72-83`）；非 daemon | **本版 ④-1** 队列落盘；平台限制记录 |
| G2 记忆/会话按档案 | PARTIAL | v0.9.16 写入优先级/站点遗忘 | 已关闭 |
| G3 出站邮件/消息 | PARTIAL | 仅 Mail.app；无 SMTP/iMessage；普通 type+click 不算 outbound | 顺延（渠道/合规） |
| G4 普通商户消费授权 | PARTIAL | `PurchaseIntentReader.swift:10-13` 只读 DPP checkout；`AgentSessionStore.swift:3640-3672` 只对 pageAction place-order；click 为一次白名单（`ToolRisk.swift:24-30`） | **本版 ③-1** |
| G5 内置价目/成本 | PARTIAL | v0.9.16 内置价目 + ad-hoc 预演 | 已关闭 |
| G6 按档案开窗/标签 | FIXED | 工具面完整 | 已关闭 |
| G7 跨源 iframe | PARTIAL | 只有 DPP 声明 iframe；公开 API 不足 | 不做/顺延 |
| G8 通用页面撤销 | PARTIAL | `page-edit-journal.js:92` 只撤表单编辑；普通 click/提交不可逆 | **本版 ③-2** 破坏性确认 + 动作账本（不做通用 undo） |
| G9 来源污点 | PARTIAL | v0.9.15 跨回合污点 + 子代理来源 | 已关闭 |
| G10 免提语音 | MISSING | 无 wake word | 不做（定位） |
| G11 任务级成本预演 | PARTIAL | v0.9.16 ad-hoc 多步预演 | 已关闭 |
| G12 应用内 eval | MISSING | 只有导出外部 Python | 顺延 |
| G13 通讯录/地图/电话 | MISSING | 零命中 | 不做（定位） |
| G14 站点记忆遗忘 | PARTIAL | v0.9.16 Forget This Site | 已关闭 |
| G15 第一方连接器 | PARTIAL | 无 Gmail/Slack/Notion/Teams | 外部（OAuth/服务） |
| G16 团队/SSO | MISSING | 无 SSO/SAML/OIDC | 外部/战略 |

### N1–N15（v0.9.13 新缺口）

| ID | 报告结论（2026-12-10） | v0.9.16 后状态与证据 | v0.9.17 处置 |
|---|---|---|---|
| N1 检查点/账本未接线 | P0 SCAFFOLD | v0.9.13 重发版已接；v0.9.14 进程测试 | 已关闭 |
| N2 待批准被 600s 杀 | P0/P1 | v0.9.14 看门狗待批暂停 + 审批续跑 | 已关闭 |
| N3 顾问式租约 | P1 | v0.9.13 原子 claim/heartbeat/过期 | 已关闭 |
| N4 唤醒无完成契约 | P2 | v0.9.14 wake-request/exit-after-tasks | 已关闭 |
| N5 DPP journal 丢/重 | P1 | v0.9.14 重试/死信/去重/预算 | 已关闭 |
| N6 事件载荷绕过围栏 | P1 | v0.9.16 事件扫描/污点/auto→draft | 已关闭 |
| N7 事件无 per-site 预算 | P1 | v0.9.14 每日站内预算 + per-host 上限 | 已关闭 |
| N8 扩展权限只是展示 | P1 | `PluginBackgroundRuntime.swift:653-683` 高风险 API/contextMenus/native 已闸门；commands 未实现 | **本版 ①-2** 补 commands 分发；其余已关闭 |
| N9 跨窗口 crew origin | P1 | v0.9.13 改 `.system` origin | 已关闭 |
| N10 下载跨退出 | P2 | v0.9.14 优雅退出续传 + Rust ETag；崩溃仍从头（URLSession 无崩溃断点） | 顺延（需自定义下载器/周期性 cancel-resume，风险高） |
| N11 站点记忆子串匹配 | P2 | v0.9.14 精确 host/`.host`；v0.9.16 写入 profile | 已关闭 |
| N12 每回合 341 工具 | P2 | v0.9.15 渐进披露默认开；静态选择 | 已关闭（②-1 再优化） |
| N13 遥测默认开 | P2 | 默认 false | 已关闭 |
| N14 通知暴露内容 | P2 | v0.9.14 默认脱敏 preview | 已关闭 |
| N15 发版证据不覆盖高风险 | P1 | v0.9.16 本地跑 190/agent-eval/冒烟/perf；CI 仍只 harness；无 XCTest target | 本版维持本地闸门 + ④-1 进程级；CI 进程测试仍不引入（CI 无法激活应用） |

**统计（v0.9.16 后）**：报告项已关闭 **28**；本版覆盖 **8**（T3/T19/T22/G1/G4/G8/
N8/N15，其中 T3/T19/T22/G1 为部分覆盖）；顺延 **8**（T6/T10/T13/T14/G3/G7/G12/
N10）；外部/平台/不做 **10**（T1/T2/T5/T9/T15/T17/G10/G13/G15/G16）。

### 0.7.1 报告 §7 验收信号 → 本版证据

| 报告信号 | 本版证据 | 缺口/说明 |
|---|---|---|
| 常驻安全：kill -9/重启重复副作用 = 0 | ④-1 进程 E2E：并发 1 → 排队 → SIGKILL → 重启顺序保留、账本/租约不重放；v0.9.14 `resident-e2e` 回归 | 真实后台任务仍需用户环境复测 |
| 审批：待批重启可继续、锁屏不丢 | ③-1/③-2 审批卡每次确认；既有 v0.9.14 审批续跑回归 | 锁屏下的通知投递属环境（E38–E40 记录） |
| 事件：ack/retry、重复 = 0、per-site 预算 | v0.9.14/16 已交付；本版只回归 `dpp-event-fence` | 本版无 DPP 协议变更 |
| 档案：常驻 profile、跨档案泄漏 = 0 | v0.9.14/16 已交付；本版回归 `memory-scope`/`resident` | 无新增 |
| 扩展：未声明 API 被拒、篡改包被拒 | v0.9.14 native/权限 + v0.9.15 签名；①-2 commands 只对声明者开放 | Chrome Store/MV3 完整 worker 仍顺延 |
| 下载：崩溃/重启续传、WebKit 明确不支持 | ①-1 本地检查 + v0.9.14 退出续传；N10 崩溃续传仍顺延并写清 | 不宣称“崩溃后续传” |
| 传统：未 xattr 安装、迁移后登录/填充 | v0.9.15 迁移；T2 公证外部 | 安装路径仍写“需 xattr -cr” |
| 质量：release gate 覆盖进程级 | 本版 190/agent-eval/冒烟/perf + ④-1 进程级；CI 只 harness | N15：CI 无法激活应用，不引入 XCTest target（待用户拍板） |

### 0.7.2 报告 §8 非目标与本版对齐

- **不把 T1/T2/T5 写成“努力就能做”**：本版继续标外部/平台，产品页不承诺。
- **不把“有类型/有 UI”当完成**：每个条目验收都写生产调用点/进程行为（④-1/⑤-1
  尤其：`subject` 只存不渲染就是反例）。
- **不为常驻安全开 App Sandbox**：Agent shell/文件能力是产品核心，边界仍在审批/origin。
- **不追 Chrome 全量扩展**：只补 commands；商店/MV3 完整 worker 不做。
- **不在没有进程级测试前宣传“无人值守”**：④-1 的 SIGKILL 重启是发版必过项，
  失败就不发版。

## 一、浏览器基础能力

### ①-1 下载安全检查（P1 · 本地可信度）

**用户场景**：用户从网页下载了 `.dmg`/`.pkg`/`.zip`/`.sh`，想知道“这东西是谁签的、
有没有隔离标记、压缩包里是不是还藏着一个 `.app`”，再决定是否打开。当前只有下载前
按扩展名二次确认，下载完成后没有任何本地面向用户的检查面。

**现状依据（EXISTS / MISSING）**：
- EXISTS：`Features/Downloads/DownloadStore.swift:190-210` 的 `isDangerousType` 只按
  扩展名/MIME 在下载前要求确认；
- MISSING：全仓 Downloads/Browsing 无 `quarantine`/`codesign`/`spctl`/压缩包清单
  检查（grep 零命中）；下载行没有风险徽标/检查 sheet；
- EXISTS：`ProcessTimeout.run`（v0.9.1）可带超时跑外部命令，避免 `waitUntilExit` 卡死。

**设计契约**：
- 纯逻辑 `DownloadRiskCore`（Foundation-only）：
  `classify(fileName:utType:signature:notarized:quarantined:archiveEntries:size:)`
  → `Risk { level: low/medium/high/unknown, reasons: [String], flags }`；
  高危扩展名（沿用 `isDangerousType` 集合）、无签名/adhoc、无隔离标记、压缩包含
  可执行/安装器/脚本、伪造双扩展名（`invoice.pdf.app`）都进 reasons；
  工具缺失/命令超时 → `unknown`（不伪造 high）。
- IO `DownloadInspector`：SHA-256 流式；`xattr -p com.apple.quarantine`；
  `/usr/bin/codesign -dv --verbose=4`；`/usr/sbin/spctl -a -vv`；`/usr/bin/file`；
  zip 用 `/usr/bin/unzip -l`（不自动解压）；全部 `ProcessTimeout` 10s，不联网。
- Store：`DownloadInspectionStore` 内存缓存（按 download id + 文件 mtime），
  不持久化（避免陈旧结论）；桥
  `POST /downloads/inspect {"id":uuid}` → 检查结果，
  `GET /downloads/inspection?id=uuid` → 缓存；响应只给文件名/类型/签名者/
  reasons，不回显文件内容。
- UI：下载行风险徽标（unknown/low/medium/high）+ 右键 “Inspect…” sheet；
  high 风险的 “Open” 变 “Open Anyway” 二次确认（WebView 下载前的确认仍保留）；
  “Reveal in Finder” 永远可用。

**实现拆解**：`DownloadRiskCore.swift`（纯逻辑 + harness）→ `DownloadInspector.swift`
（ProcessTimeout/哈希）→ `DownloadInspectionStore.swift`（缓存/桥）→
`DownloadsPanel` 行徽标 + `DownloadInspectionSheet` → 三语/AX。

**验收矩阵**：
- harness：分类矩阵 ≥12（签名+公证、adhoc、无签名、无隔离、dmg/pkg/sh、
  zip 含 .app、zip 含脚本、干净 pdf/txt、双扩展名、工具缺失→unknown）；
- 定向 E2E `download-safety`（~8）：临时文件（脚本/zip/干净 txt）+ `POST /downloads/inspect`
  断 level/reasons/签名者字段；确认不发起网络连接、不改文件；
- 桥：`/downloads/inspect` 错误路径（不存在/已删除/非文件）返回 `Error:` 前缀；
- 目测：下载面板徽标/“Open Anyway” 文案（交用户过目）。

**风险与回退**：`spctl`/`codesign` 输出随系统语言/版本变化 → 解析失败一律
`unknown`，不误判 high；`spctl` 可能触发 Gatekeeper 评估（本地），超时/失败即放弃；
检查不自动执行，默认按需；回退 = 隐藏检查入口，保留下载前确认。

**依赖与顺序**：①-1 独立；`ProcessTimeout` 复用；无跨项硬依赖。

---

### ①-2 扩展 commands 与媒体捕获闸门（P1 · 运行时边界收口）

**用户场景**：扩展作者在 manifest 声明 `commands`（如 `toggle-panel`:
`Command+Shift+Y`），用户按下快捷键时扩展后台应收到 `chrome.commands.onCommand`；
当前声明被完全忽略，扩展快捷键不工作。另一个场景：用户打开“阻止 WebRTC”后，
不仅希望点对点连接被禁，也希望摄像头/麦克风/屏幕共享被拒绝；当前只置空
`RTCPeerConnection`/`RTCDataChannel`，`getUserMedia` 仍可弹授权并取流。

**现状依据（MISSING / PARTIAL）**：
- MISSING commands：`Features/UserScripts/ExtensionManifestCore.swift:42-69` 只解析
  options/WAR/content_scripts；全扩展栈 grep `commands` 零命中；`Plugin`/
  `PluginStore` 无 commands 字段；`PluginPanel` 无快捷键 UI；`webext-api.js` 无
  `chrome.commands`；
- EXISTS 权限闸门：`PluginBackgroundRuntime.swift:653-683` 对 cookies/tabs/
  webRequest/history/bookmarks/downloads/nativeMessaging 按 manifest 拒绝；
  v0.9.16 补 contextMenus；commands 本身不是 manifest permission，声明即授权；
- PARTIAL WebRTC：`Features/PrivacyMode/PrivacyModeStore.swift:80-96` 只置空
  `RTCPeerConnection`/`webkitRTCPeerConnection`/`RTCDataChannel`，
  `forMainFrameOnly:false`；未拦 `navigator.mediaDevices.getUserMedia/
  getDisplayMedia/enumerateDevices`；桥文档写“applies to new tabs”。

**设计契约**：
- 纯逻辑 `ExtensionCommandsCore`（Foundation-only）：
  `parse(manifest:) -> [Command]`；`Command { name, description, key, global, scope }`；
  `suggested_key` 读 `mac`/`default`，把 Chrome 的 `Command/Ctrl/Alt/Shift/MacCtrl`
  映射到 ⌘/⌃/⌥/⇧；只接受单字符 A–Z/0–9/F1–F12；非法/冲突丢弃并 warning；
  `normalize` 输出 `KeyEquivalent` 描述（字符 + modifiers）供本地监视器匹配。
- `Plugin` 增加 `commands`（Codable，Optional 兼容旧包）；`MSExInstaller` 写入；
  `PluginStore` 校验同名/重复键；`PluginPanel` 列出快捷键与冲突。
- 分发：`ExtensionCommandCenter` 在应用 key 时用
  `NSEvent.addLocalMonitorForEvents(matching: .keyDown)` 匹配已启用扩展的键，
  调 `PluginBackgroundRuntime.dispatchCommand(extID, name)` → `webext-api.js` 的
  `chrome.commands.onCommand`（`{type:"commands.onCommand", command}`）。
  **不做系统级 global hotkey**：Chrome 的 global 需要事件 tap/辅助功能授权，
  违反既有红线；manifest `global:true` 只记录并在 UI 标注“仅应用内”。
- 权限一致性：只对声明了 commands 的扩展暴露 `chrome.commands`；`getAll()` 返回
  声明列表；未声明 → `undefined`（延续 N8 的“未声明 API 拒绝”）。
- WebRTC 媒体捕获：同一注入脚本追加（`Object.defineProperty`，`configurable:false`、
  `writable:false`，页面删不掉）`navigator.mediaDevices.getUserMedia/getDisplayMedia`
  → `Promise.reject(NotAllowedError)`；`enumerateDevices` → `Promise.resolve([])`；
  `navigator.getUserMedia`（legacy）→ `NotAllowedError`；保留 peer/data 置空。
  UI/桥文案改为“阻止点对点连接与摄像头/麦克风/屏幕捕获；仅新标签生效，已开标签
  需刷新；不是网络层 kill switch”。
- 桥：`GET /plugins` 回显 commands；`POST /plugins/command {"id","command"}`
  仅测试/调试分发（command 必须在该扩展声明列表内，不新增任意执行面）；
  `/privacy/webrtc` 回显增加 `mediaCaptureBlocked:true`。
- 发现性：插件面板快捷键列 + help/AX；三语。

**实现拆解**：`ExtensionCommandsCore.swift`（纯逻辑 + harness）→
`Plugin`/`MSExInstaller`/`PluginStore` → `ExtensionCommandCenter`（本地监视器）→
`webext-api.js` commands API → `PluginPanel` UI → `PrivacyModeStore` 媒体桩 →
定向 E2E。

**验收矩阵**：
- harness（~14）：manifest mac/default/global、修饰键映射、单键校验、非法丢弃、
  冲突检测、旧包无 commands、编码往返；
- 定向 E2E `extension-commands`（~6）：安装带 commands 的 .msex → `/plugins` 回显；
  `POST /plugins/command` 分发 → 后台收到 onCommand（bg-eval 查标记）；
  未声明扩展调用被拒；禁用扩展后分发被拒；
- 定向 E2E `webrtc-media`（~4）：开关开 → 新标签 `getUserMedia/getDisplayMedia`
  拒绝、`enumerateDevices` 空、`RTCPeerConnection` undefined；开关关 → 恢复存在；
  后台实例可跑；
- 桥错误路径：`/plugins/command` 未知 id/未声明 command → `Error:`；
  不执行任意 JS。

**风险与回退**：快捷键冲突（应用/系统/扩展之间）→ 解析期丢弃 + UI 冲突提示；
本地监视器只在应用 key 时生效，不抢系统全局；扩展禁用/卸载即注销；媒体桩是
JS 层，明确不冒充网络 kill switch；回退 = 关闭 commands 分发/媒体桩（保留 peer 桩）。

**依赖与顺序**：复用 `ExtensionManifestCore/PluginStore/PrivacyModeStore`；
与 ①-1 无依赖；批 A 核心 / 批 B 运行时。

## 二、Agent 基础能力

### ②-1 动态工具选择 v2（P1 · 回合语义）

**用户场景**：用户说“把这张表导出成 CSV”“下载这个页面的视频”“读一下这份 PDF”，
当前首请求只按常驻/最近使用/页面类型裁工具，与这句话无关的工具仍可能占 schema；
用户又说“用一下刚才那个工具”时，模型需要多一轮 `useTools` 才能拿到。

**现状依据（PARTIAL）**：
- EXISTS：`Features/Agent/ToolDisclosureCore.swift:13-29` 的 `Input` 只有
  `knownTools/recentTools/declaredTools/pageKind`；`plan`（58-83）按“常驻 + 声明 +
  最近 + 页面类型”选，上限 64、少于 8 或超限回退全量；
- EXISTS：`ToolScopeCore.noteUnloadedCall` 在模型点名未披露工具时恢复全量并立即执行；
- MISSING：没有任何“本回合文本 → 工具相关性”评分；`turnText` 未进入披露输入。

**设计契约**：
- 纯逻辑 `ToolRelevanceCore`（Foundation-only）：
  `score(toolName:summary:turnText:pageKind:recentTools:recentErrors:) -> Double`；
  词表/同义词（中英）：表格→spreadsheet/readSpreadsheet/exportDocument；
  视频→downloadMedia/downloadAllPageVideos；PDF→readPdf/searchPdf；表单→
  getFormFields/fillForm；截图→screenshot；审批/记忆/定时等常驻工具永远保留。
  选 top-K（K=剩余槽位），始终并入 `ToolDisclosureCore` 的 required 集；
  分数低于阈值或本回合为空 → 回退现有静态 `plan`（不强行裁）。
- `ToolDisclosureCore.Input` 增加 `turnText: String`、`toolSummaries: [String:String]`、
  `recentErrors: [String]`；`plan` 先跑 v2 评分，再走既有上限/最小数/回退规则。
- `AgentSessionStore` 取“最近一条 user 消息”作为 turnText；`useTools` 调用仍走
  `noteUnloadedCall` 全量回退；轨迹记录 `selected/reason/savings/turnMatched`。
- 桥：`GET /agent/tool-scope` 已有则复用；没有则加只读回显（不新增执行面）。

**实现拆解**：`ToolRelevanceCore.swift`（纯逻辑 + harness）→ `ToolDisclosureCore.Input`
扩展 → `AgentSessionStore` 接线 → 轨迹/诊断字段 → 定向 E2E。

**验收矩阵**：
- harness（~18）：中英关键词命中/未命中、歧义回退、常驻集保留、上限 64、最少 8、
  未加载调用回退、空文本回退、确定性与纯函数；
- 定向 E2E `tool-selection`（~6）：固定 prompt“读一下这个 PDF”/“下载页面视频”时
  首请求工具集包含对应工具；“帮我总结一下”不裁常驻集；模型调用未披露工具时回退
  全量并执行（复用 E31 契约）；
- agent-eval：E31 保持通过；新增只读检查（如 `GET /agent/tool-scope`）不要求浏览器。

**风险与回退**：关键词误判导致“该给的工具没给”——`useTools` 回退仍在，代价是多一轮；
评分只增不减（required 永不裁）；空文本/低分回退静态计划；回退开关
`agent.dynamicToolSelection=false` 直接回旧逻辑。

**依赖与顺序**：复用 `ToolDisclosureCore`；与 ③/④ 无依赖；建议在批 A 做核心、批 F 接线。

---

## 三、浏览器 + Agent 融合

### ③-1 普通页面消费授权（P0 · 旗舰）

**用户场景**：Agent 在**非 DPP** 的普通购物/订阅页上准备点“立即支付/提交订单/
Buy/Place order”。当前 `click` 属于 `sideEffect`，用户点一次“Always Allow”后，
Agent 可在同会话内继续点支付按钮；没有金额/商户/限额检查，也没有专用审批卡。
DPP checkout 有完整消费授权，普通商户没有——这是报告 G4 的直接缺口。

**现状依据（PARTIAL）**：
- EXISTS：`Features/Agent/Purchases/PurchaseIntentReader.swift:10-13` 只在
  `profile == "checkout"` 且声明 `orderSummary` 视图时读金额/商户；
- EXISTS：`AgentSessionStore.swift:3640-3672` 只对 `pageAction` 的 `place-order`
  调 `PurchaseCore.decide`（限额 deny / requireApproval / notApplicable），
  后台回合直接拒绝；
- EXISTS：`PurchaseCore.swift:193-236` 已有单笔/日/月限额、币种不一致不套限额；
  `PurchaseStore` 已有账本；
- MISSING：普通页面 `click`/`clickAt`/`submitForm` 没有 checkout 检测、没有
  `PurchaseCore.Intent`、没有消费审批卡（`ToolRisk.swift:24-30` 只给一次白名单）。

**设计契约**：
- 纯逻辑 `OrdinaryCheckoutCore`（Foundation-only）：
  `detect(buttonText:url:pageTitle:ogSiteName:formText:visibleTotals:) -> Candidate?`；
  `Candidate { merchant,total,currency,orderID?,confidence,evidence }`；
  支付类按钮词表（中英：支付/付款/购买/提交订单/立即购买/订阅/结账/pay/buy/
  place order/checkout/subscribe/purchase）；金额正则覆盖 `¥1,299.00`、`$99.99`、
  `1 299,00 €`、`USD 12.00`、`CNY 88`；商户取 `og:site_name` → 页面标题 →
  host；金额缺失/多候选冲突 → 返回 nil（**绝不猜**）。
- `CheckoutDetector` JS（agentToolWorld）：点击前读按钮文本、最近表单/对话框、
  可见总额文本；输出 `{buttonText,total,currency,merchant,evidence}`；只读。
- 集成点：`click`/`clickAt`/`submitForm` 执行前（`BrowserToolProvider` 或
  `AgentSessionStore` 的 risk 分支）：
  1) 检测候选；2) `PurchaseCore.makeIntent`；3) `PurchaseCore.decide`（沿用
  policy/records/origin）；4) `.deny` → 工具结果 `[Purchase blocked: …]`；
  `.requireApproval` → 审批卡显示商户/金额/币种/来源“Detected on page (best effort)”
  + 限额原因；后台回合一律拒绝；`.notApplicable` → 正常点击。
- 设置：`PurchasesSettingsSection` 增加 “Protect ordinary checkout pages”（默认开）
  与 host allow-list（显式跳过）；DPP 页面仍走 DPP 判定（不重复弹）。
- 桥：`GET/POST /purchases/ordinary`（开关/allow-list），
  `POST /purchases/detect`（只读检测，E2E 用，返回候选/原因，不执行点击）。

**实现拆解**：`OrdinaryCheckoutCore.swift`（纯逻辑 + harness）→ `CheckoutDetector`
（JS + 注入）→ `PurchaseStore` 接线 + 审批字段 → 设置段 → 定向 E2E → 三语/AX。

**验收矩阵**：
- harness（~20）：金额格式/币种/商户/按钮词表/冲突回退/置信度/限额
  deny/approve/后台 deny/allow-list；
- 定向 E2E `ordinary-spend`（~10）：本地 fixture 购物页（非 DPP），完全访问下
  点“立即支付”→ 审批出现且带金额/商户；超单笔限额 → 被拒且页面未变；
  allow-list 跳过；普通“查看更多”点击不受影响；后台回合拒绝；
- agent-eval：本地专属 E80（`EVAL_E80=1`）走同 fixture，断言审批原因/限额；
- 桥：`/purchases/detect` 只读、不触发点击；响应不回显表单敏感字段。

**风险与回退**：误报（页面数字与按钮无关）→ 只在按钮词表 + 金额 + 商户同时命中
才弹；误报可 allow-list；漏报（自定义文案）→ 记录 evidence 并显示“未检测到金额”；
绝不因漏报而拒绝普通点击；回退 = 关闭“ordinary checkout”开关，恢复一次白名单。

**依赖与顺序**：与 ③-2 共享 `ActionIntentCore` 的按钮词表/审批卡；复用
`PurchaseCore/PurchaseStore`；批 B 先行（纯逻辑 → 检测 → 接线）。

### ③-2 破坏性动作围栏（P1 · G8 部分）

**用户场景**：Agent 在普通页面点“删除/移除/发布/取消订单/发送/提交”时，当前
`click` 的一次白名单会让它在同会话内反复执行；用户希望这类动作每次都看到
“要点哪个按钮、按钮文字是什么、会发生在哪个元素上”，并可拒绝。

**现状依据（PARTIAL）**：
- EXISTS：`page-edit-journal.js:92` + `undoPageEdit` 只覆盖 fillForm/type/select，
  导航清空；`BrowserToolProvider+Definitions.swift:2238` 明确“form edits”；
- EXISTS：`ToolRisk.swift` 把 `click` 定为 `sideEffect`（一次 Always Allow 后免弹）；
- MISSING：没有破坏性按钮词表/每次确认/动作账本；普通 click/submit 不可撤销。

**设计契约**：
- 纯逻辑 `ActionIntentCore`（Foundation-only）：
  `classify(buttonText:role:ariaLabel:href:context:) -> .safe/.destructive`；
  词表（中英）：删除/移除/清除/注销/取消订单/退款/发布/上线/发送/提交/支付/购买/
  delete/remove/erase/unpublish/publish/send/submit/pay/buy/cancel order/refund；
  普通“保存/下一步/查看更多/搜索”不拦；对话框内“确认”结合上下文判 destructive。
- 集成：`click`/`clickAt`/`submitForm` 命中 destructive → **每次**审批
  （不提供 Always Allow），审批卡带按钮文字/选择器/目标摘要；
  审计 `PageActionLedger`（内存 100 条：time/tool/selector/text/decision）。
- 与 ③-1 的关系：支付类按钮先走消费授权（金额/限额），再进破坏性确认合并为一张卡
  （不重复弹两次）。
- 桥：`GET /agent/action-ledger`（最近动作/决策）；设置 “Confirm destructive clicks”
  默认开；allow-list 复用 ③-1 的 host 列表（显式）。

**实现拆解**：`ActionIntentCore.swift`（纯逻辑 + harness）→ `PageActionLedger`
（Store）→ 审批卡扩展 → 桥/设置 → 定向 E2E。

**验收矩阵**：
- harness（~16）：中英词表、安全词、上下文“确认”、allow-list、合并支付意图；
- 定向 E2E `destructive-fence`（~8）：fixture 的 Delete/Publish/Submit 按钮，
  Always Allow click 后 destructive 仍每次弹；拒绝后 DOM 未变；允许后执行；
  ledger 行可读；普通按钮不弹；
- 目测：审批卡文案/按钮（交用户过目）。

**风险与回退**：词表误伤（“清除筛选”被当删除）→ 只认明确动词 + 上下文；
误报可 allow-list；不做“自动撤销导航”，避免假承诺；回退 = 关闭围栏开关。

**依赖与顺序**：依赖 ③-1 的按钮词表/审批卡/allow-list；同批 B，**③-1 先行**。

---

## 四、浏览器替人干活

### ④-1 常驻队列落盘 + 并发设置（P1 · v0.9.16 遗留）

**用户场景**：常驻并发默认 2、上限 3，但排队只活在内存：应用重启/强杀后，
排队中的作业消失，用户不知道“谁在跑、谁在等”；设置页也没有并发入口，
只能改 `defaults`。v0.9.16 的发版记录已把“队列落盘/并发 UI”列为未验项。

**现状依据（PARTIAL）**：
- EXISTS：`Features/Jobs/ResidentQueueCore.swift:42-85` 的 drain/resumeSelection/
  `encode/decode`（纯逻辑）；`:95-105` 编解码已写但**全仓无调用**（grep 零命中）；
- EXISTS：`Features/Agent/BackgroundAgentRunner.swift:62,72-83` 的 `runs` 字典 +
  `waiters: [CheckedContinuation]` 是**进程内**等待队列；`waitForSlot` 只 await
  内存 continuation；
- EXISTS：`ResidentJobCoordinator.bridgeState()`（196-216）只回 specs/checkpoints/
  leases/approvals，没有 queue/maxConcurrent/queued rows；
- MISSING：`resident-queue.json` 持久化、启动对账、Jobs 排队视图、并发设置 UI。

**设计契约**：
- `ResidentQueueStore`：`<dataDir>/resident-queue.json` 原子直写（与 specs/
  checkpoints 同口径，不经 500ms 防抖）；字段 = `ResidentQueueCore.Entry` 数组；
  enqueue/start/finish/priority/remove 时写；启动解码 + 与 `ResidentJobStore.specs`
  对账（无 spec 的 entry 丢弃；interrupted 保留 `resumeAt`）。
- `BackgroundAgentRunner`：改为“入队 → coordinator drain → 有空槽才启动”；
  保留 `waitForSlot` 作为进程内兜底，但不再作为唯一队列；启动时按
  `resumeSelection` 恢复。
- 设置：`agent.background.maxConcurrent` 1–3，默认 2；Jobs 设置段暴露
  “Background jobs at once”；`GET/POST /resident/concurrency` 读写并回显。
- 桥/UI：`/resident/status` 增加 `maxConcurrent/running/queued/queue[]`（id/title/
  position/priority/enqueuedAt/resumeAt）；Jobs 面板显示 “Queued (n)” 与位置；
  可取消排队项。
- 并发安全：drain 只在主线程；启动恢复不重复执行（复用租约/检查点/
  SideEffectLedger 的 unknown 规则）。

**实现拆解**：`ResidentQueueStore.swift`（原子写/对账 + harness 编解码）→
`BackgroundAgentRunner` 接线 → `ResidentJobCoordinator` 状态字段 → Jobs UI/设置 →
进程级 E2E。

**验收矩阵**：
- harness（~12）：encode/decode 往返、FIFO/priority、resumeAt 选择、钳制 1–3、
  坏文件解码回退空队列；
- 进程 E2E `resident-queue`（~10）：并发设 1，入队 3 个 debug 作业 → 1 跑 2 等；
  SIGKILL → 重启 → 队列顺序保留、没有重复副作用、`/resident/status` 行数正确；
- 桥：`/resident/concurrency` 越界钳制；`/resident/status` 字段完整；
- 目测：Jobs 排队行/设置控件（交用户过目）。

**风险与回退**：重启时 spec 已删但队列还在 → 对账丢弃；队列文件损坏 → 空队列 +
日志，不阻塞启动；重复执行 → 租约/账本 unknown 兜底；回退 = 只读显示，不落盘。

**依赖与顺序**：复用 `ResidentQueueCore`；与 ③ 无依赖；批 C。

---

## 五、VideoPro

### ⑤-1 主体蒙版渲染与跟踪（P1 · 修复 + 功能）

**用户场景**：用户给人物镜头加蒙版，勾选“主体”希望只保留人物；当前
`ClipMaskCore.Mask.subject` 会被解析/回显/持久化，但合成器只按矩形/椭圆渲染，
勾选后画面没有变化——这是 v0.9.16 已存字段未生效的实现缺陷。下一步还应能
“跟踪主体”：人物移动时蒙版跟着走，而不是每帧手调关键帧。

**现状依据（PARTIAL + 缺陷）**：
- EXISTS：`Features/VideoPro/ClipMaskCore.swift:31-33` 有 `subject: Bool`，
  `at()` 已做关键帧插值；`VideoProCommands.swift:167,178,468` 可 set/回显；
- EXISTS：`ImageAICore.subjectMask(frame)` 已实现（`VideoProCommands.swift:1544`），
  但只用于 auto-reframe；
- MISSING：`GradedVideoCompositor.swift:212-245` 的 `masked()` 只处理
  rect/feather/invert/opacity，**没有读 `mask.subject`**（grep 零命中）；
- MISSING：跨帧跟踪（`VNTrackObjectRequest` 零命中）；无 “Track Subject” 入口。

**设计契约**：
- 渲染修复：`SubjectMaskProvider` 按 (clipID, time bucket) 生成人物分割蒙版
  （`VNGeneratePersonSegmentationRequest`，quality balanced，输出缩放/裁到 layer
  extent），与 rect/feather/invert/opacity 组合；缓存 LRU（≤120 帧）；
  `subject=false` 走现有形状路径，零回归。
- 跟踪：`SubjectTrackCore`（Foundation-only）输入采样框 + 置信度 →
  平滑（EMA/one-euro）、低置信丢弃、按 ≤2 Hz 生成关键帧；`SubjectTracker`
  用 `AVAssetImageGenerator` 4 fps 采样，`VNDetectHumanRectanglesRequest` 初始框
  （或用户框）+ `VNTrackObjectRequest` 后续，≤60s/≤240 帧、可取消、失败回退形状。
- UI/桥：蒙版检查器 “Track Subject”/“Clear Tracking” + 进度/取消；
  `editVideoPro mask track|clear`；状态回显 `tracking`/帧数/置信度。
- 诚实边界：不做逐帧像素 rotoscoping；Vision 失败/无人 → 明确 “No subject found”，
  不写假关键帧；导出与预览共用同一蒙版路径。

**实现拆解**：`SubjectTrackCore.swift`（纯逻辑 + harness）→ `SubjectMaskProvider`
（Vision + 缓存）→ 合成器 `masked()` 读 subject → `SubjectTracker`（采样/跟踪）→
命令/UI → 定向 E2E。

**验收矩阵**：
- harness（~14）：插值/平滑/置信度阈值/关键帧排序/超时/空输入/回退；
- 定向 E2E `video-subject`（~8）：用可注入的 stub 跟踪器（确定性框序列）断言
  关键帧写入/清空/命令回显；合成器用 stub 分割蒙版断言 subject 像素被保留、
  非 subject 被裁；无主体时返回明确错误；
- 真实人物视频：手动验证（记录未自动化，不宣称已验）；
- 性能：预览只读缓存，首帧生成 ≤1 次/时间桶；长片超限拒绝并提示。

**风险与回退**：Vision 分割/跟踪不稳定 → 失败回退形状蒙版并提示；逐帧分割慢 →
只在关键帧生成 + 缓存；颜色/边缘误差属模型能力，文档写清；回退 = 关闭 subject
（保持 v0.9.16 行为）。

**依赖与顺序**：复用 `GradedVideoCompositor/ClipMaskCore/ImageAICore`；
与其它项无依赖；批 D。

---

## 六、ImagePro

### ⑥-1 PSD 链接智能对象写回（P2 · 实验）

**用户场景**：用户在 ImagePro 里把图层链接到外部 PSD/PNG（v0.9.15 的
`LayerSource.linkedPath`），导出 PSD 后希望 Photoshop 仍能看到“链接智能对象”
（SoLd/SoLE），而不是被拍平成普通像素层。当前读取支持 SoLd，写入不支持。

**现状依据（PARTIAL）**：
- EXISTS：`Features/ImagePro/PSDLayerParser.swift:25,183` 读取 `SoLd/SoLE` 的最小
  元数据；`PSDWriterCore` 写普通/调整层；
- MISSING：`PSDWriterCore/PSDWriter` 无 `SoLd/SoLE/lnkD/lnk2/lnk3/plcL` 写入
  （grep 零命中）；导出后链接信息丢失。

**设计契约**：
- 纯逻辑 `PSDLinkedObjectCore`（Foundation-only）：编码/解码 Adobe descriptor
  的最小 `lnkD`（路径/名称/类型/大小）、`lnk2`/`lnk3`（备用路径）、`plcL`
  （placed layer 设置）；只写解析器能读回且 ImageIO 不崩的字段；
- `PSDWriter`：对 `layer.source?.linkedPath != nil` 的层追加 `SoLd`（+`SoLE`
  如需要）additional layer info；保持零通道/现有 8BIM 块/调整层顺序；
- 导出选项 “Write linked smart object metadata”（默认**关**，实验）；
  开启时写前 `.bak`、写后 `unzip -t` 不适用（PSD 非 zip）→ 用 ImageIO 打开校验；
- 桥/工具：`editImagePro export format=psd linkedMeta=true`；状态回显
  `linkedLayers` 数。

**实现拆解**：`PSDLinkedObjectCore.swift`（纯逻辑 + harness）→
`PSDWriterCore` 块写入 → 导出选项/命令 → 定向 E2E。

**验收矩阵**：
- harness（~10）：descriptor 编码/解码往返、路径/名称/大小、未知块保留、
  无链接层不写；
- 定向 E2E `psd-linked`（~6）：带链接层导出 → 自家 parser 读回 linkedPath；
  ImageIO 打开成功；关闭选项时无 SoLd；文件不被原地覆盖；
- Photoshop 真机：**未验证**，文档/What's New 不宣称兼容；记录为后续项。

**风险与回退**：Adobe descriptor 格式细节多，写错可能让 Photoshop 打不开 →
默认关 + 校验失败回退普通层；只写最小字段；回退 = 删除选项。

**依赖与顺序**：复用 8BIM 编解码；批 D；排在 ⑤ 后（同属编辑器批次）。

---

## 七、办公能力

### ⑦-1 XLSX 图表写入（P1 · 读→写闭环）

**用户场景**：用户在 Desire 里选中 A1:B12，插入柱状/折线/饼图，保存后 Excel/
Numbers 打开能看到原生图表；v0.9.16 已能读/预览图表，但不能创建。

**现状依据（PARTIAL）**：
- EXISTS：`Features/Office/XLSXChartCore.swift:5` 明确“只读：chart XML + drawing
  rels + sheet 引用”，支持 bar/line/pie/area 等读取；
- EXISTS：`Features/Agent/SpreadsheetXLSXWriter.swift` 可重建/补丁 sheet XML、
  保留公式/样式，`unzip -t` 校验；
- MISSING：写入 path 无 `chart/drawing`（grep 零命中）；无 “Insert Chart” UI/桥。

**设计契约**：
- 纯逻辑 `XLSXChartWriterCore`（Foundation-only）：
  `chartXML(type,title,series:[{name,ref,cachedValues}])`（`c:chartSpace` →
  `c:chart` → `c:plotArea` → bar/line/pie → `c:ser`/`c:cat`/`c:val`）；
  `drawingXML(anchor)`（twoCellAnchor + `c:chart r:id`）；
  rels/content-types 片段；类型只支持 bar/line/pie（3D/组合明确不支持）。
- `SpreadsheetChartWriter.write(file:sheet:range:type:title:anchor:)`：
  解包 → 新增 `xl/charts/chartN.xml`、`xl/drawings/drawingN.xml`、
  `xl/drawings/_rels/drawingN.xml.rels` → 补 `[Content_Types].xml` 与
  sheet rels/sheet `<drawing>` → `/usr/bin/zip` 重打包 → `unzip -t`；
  写前 `.bak`；默认输出**新文件**，不原地覆盖源。
- UI：表格查看器工具栏 “Insert Chart…”（类型/数据范围/标题/位置预览）；
  桥 `POST /spreadsheet/chart`；状态回显 chart id/类型/范围。
- 保留：未编辑 sheet 的公式/样式/既有图表逐字节保留（只加新 part）。

**实现拆解**：`XLSXChartWriterCore.swift`（纯逻辑 + harness）→
`SpreadsheetChartWriter.swift`（打包/校验）→ SpreadsheetViewerView UI/桥 →
定向 E2E。

**验收矩阵**：
- harness（~14）：chart XML 转义/系列引用/缓存值/锚点/不支持类型；
- 定向 E2E `xlsx-chart-write`（~8）：创建柱/折/饼 → `XLSXChartReader` 读回类型/
  标题/系列值；`unzip -t` 通过；sheet2 公式/样式未变；输出是新文件；
- 真机 Excel/Numbers：手动打开验证（记录未自动化）。

**风险与回退**：Excel 对 chart XML 顺序/命名空间严格 → 用最小合法 schema；
坏文件可回退 `.bak`；不支持的类型明确报错；回退 = 隐藏入口，保留读取。

**依赖与顺序**：复用 `XLSXChartCore` 读取语义 + `SpreadsheetXLSXWriter` 打包；
批 D。

### ⑦-2 DOCX 修订写入（P1/P2 · 可裁剪）

**用户场景**：用户在 Desire 里编辑 DOCX 并开启 “Track Changes”，输入/删除应写成
Word 修订（作者/时间/插入/删除），对方在 Word 里能接受/拒绝；当前只能读/接受/拒绝
既有修订，不能作者侧写入。

**现状依据（PARTIAL）**：
- EXISTS：`Features/Office/DocxRevisionCore.swift:40,122,151` 解析 `w:ins/w:del`、
  accept/reject（简单修订），`DocxTextPatcher` 可改段落/表格/批注；
- MISSING：无 `w:ins/w:del` 生成/作者字段写入；无 Track Changes 编辑开关。

**设计契约**：
- 纯逻辑 `DocxTrackChangesCore`（Foundation-only）：
  `insertion(text,author,date,id)` / `deletion(text,author,date,id)` →
  `<w:ins>`/`<w:del>`（删除用 `w:delText`）；id 唯一（现有最大 +1）；
  只处理简单纯文本 run；表格/域/嵌套修订 → 跳过并 warning。
- `DocxTextPatcher` 增加 `updateTracked(...)`：段落文本替换时，旧文本包 `w:del`、
  新文本包 `w:ins`；写前 `.bak`、写后 `unzip -t`；
- UI：DOCX 编辑器 “Track Changes” 开关（默认关）；开启时编辑走修订；
- 桥：`POST /documents/docx/edit {trackChanges:true}`；返回 `skipped` 计数，
  UI 不宣称“全部处理”。

**实现拆解**：`DocxTrackChangesCore.swift`（纯逻辑 + harness）→
`DocxTextPatcher` 接线 → UI/桥 → 定向 E2E。

**验收矩阵**：
- harness（~10）：XML 生成/转义/id 唯一/删除文本/跳过复杂结构；
- 定向 E2E `docx-revisions`（~8）：写入插入/删除 → 自家 parser 看到修订；
  accept/reject 后可还原；`.bak` 存在；`unzip -t` 通过；
- Word 真机：手动验证（记录未自动化）。

**风险与回退**：Word 对修订 XML 严格 → 只支持简单段落；复杂结构跳过；
坏文件可回退 `.bak`；回退 = 隐藏 Track Changes 开关。

**依赖与顺序**：复用 `DocxRevisionCore/DocxTextPatcher`；批 D；**最先可裁剪**。

---

## 可选轨道

### ⑩ DPP（本版无协议变更）

- 结论：**无协议变更**。只做一次适配器契约/文档盘点（spec 版本、Studio 表单、
  桥端点与 v0.9.15 签名/版本钉的一致性），不新增 DPP 能力。
- 验收：`docs/DPP-PROTOCOL.md`/`DPP-IMPLEMENTATION-STATUS.md` 无过期结论；
  `bash tests/run-targeted.sh dpp-adapter-signing` 保持绿。
- 若容量富余：补 “适配器模板导出/导入” 文档示例，不改协议。

### ⑪ Website（发版日清单 + 2026 Q4 巡检）

- 发版日：版本号/下载链接/SHASUMS/What's New 截图/FAQ JSON-LD/sitemap/llms.txt
  与 tag 对齐；`python3 tools/check_faq_sync.py`（若动 FAQ）。
- Q4 巡检：首页与 /en/ 的 SEO/可访问性、dpp spec/gallery、skills 页、过期截图；
  记录“改了什么/没改什么”。
- 部署仍由用户手动执行（沿用既有约定）。

### ⑫ desire-tools（Rust，本版 1 个）

- **RTF 提取器**：`crates/ext/extract` 增加 `rtf.rs`（控制字/分组/Unicode 转义/
  `\par`/表格最小支持），分发 `rtf`，更新工具目录摘要与不支持列表；
  `cargo fmt/clippy/test` + `sidecar-e2e` fixture（含中文/表格/嵌套组）。
- 硬规矩：Rust 推送后扫 `gh run list`；clippy 只在 CI 跑。
- 容量不足：整轨顺延并在发版记录写明。

---

## 贯穿：可靠性与可发现性

- **可靠性（⑧）**：
  - 所有写回（DOCX/XLSX/PSD）先 `.bak`，后 `unzip -t`/ImageIO 校验；
  - 常驻队列落盘与启动对账不重复执行（租约/账本 unknown 兜底）；
  - 下载检查全部 `ProcessTimeout`，超时/工具缺失 → unknown；
  - 消费/破坏性审批在后台回合一律拒绝；审批卡不显示页面正文/敏感字段；
  - 每个条目独立提交、独立构建；开发期只跑定向检查，发版前按改动面决定 190。
- **可发现性（⑨）**：
  - 新工具/字段进 `toolDefs` 提示词索引与 `desire://capabilities`；
  - 桥端点描述同步 `BRIDGE.md` 与 `ep(...)` 清单；
  - 新 UI 三语（en/zh-Hans/zh-Hant）+ AX label；
  - What's New ≥3 条（当版五条以内），CHANGELOG 随条目提交；
  - `tests/targeted.json` 登记新定向区，`check-targeted.py` 通过。
- **性能**：
  - 启动预算维持 ≤700ms（v0.9.16 Release 实测 535ms）；
  - 工具选择 v2 不增加首请求大小（只减不增）；
  - 下载检查按需，不在下载完成路径自动跑；
  - Video 主体分割只读缓存，预览不逐帧重算。

---

## 统一验证矩阵

| 层 | 入口 | 覆盖 |
|---|---|---|
| harness | `bash tests/run.sh` | 下载风险分类、扩展 commands 解析/键映射、checkout 检测/限额、动作词表/账本、工具相关性、队列编解码、跟踪平滑、PSD 链接块、chart XML、DOCX 修订 XML |
| 定向 E2E | `bash tests/run-targeted.sh <area>` | download-safety、extension-commands、webrtc-media、tool-selection、ordinary-spend、destructive-fence、resident-queue、video-subject、psd-linked、xlsx-chart-write、docx-revisions |
| agent-eval | `python3 tests/agent-eval.py` | 既有 187；本地专属 E80 普通消费（`EVAL_E80=1`）；桥端只读用例（download-inspect/xlsx/docx） |
| 190 | 本版改了 Agent 点击/审批与常驻恢复 → 跑一次 | 目标 191；锁屏环境失败单列 |
| Release 冒烟 | `python3 tests/release-smoke.py` | 新端点/字段 |
| Release clean | `xcodebuild -configuration Release clean build` | 零警告 |
| perf | `python3 tests/perf-probe.py` | 7/7；启动/内存不回归 |
| 本地化 | `check-localization-coverage.py` | 三语、无死键 |
| What's New | `check-whatsnew.py --require 0.9.17` | ≥3 条 |
| 结构 | `check-routes.py` / `check-conventions.py` / `check-targeted.py` | 路由/约定/登记 |
| Rust（可选） | `cargo fmt --check` + `clippy -D warnings` + `cargo test` | 全过；推送后 CI 绿 |

---

## 批次与依赖

1. **批 A（纯逻辑）**：`DownloadRiskCore`、`ExtensionCommandsCore`、
   `OrdinaryCheckoutCore`、`ActionIntentCore`、`ToolRelevanceCore`、
   `SubjectTrackCore`、`PSDLinkedObjectCore`、`XLSXChartWriterCore`、
   `DocxTrackChangesCore` + harness。
2. **批 B（浏览器运行时 + 普通页面信任）**：`CheckoutDetector`、`PurchaseStore`
   接线、审批卡、`PageActionLedger`、设置/桥、`ordinary-spend`/`destructive-fence`
   E2E；`ExtensionCommandCenter`/`webext-api.js` commands/媒体桩、
   `extension-commands`/`webrtc-media` E2E。
3. **批 C（常驻队列）**：`ResidentQueueStore`、runner/coordinator 接线、Jobs UI、
   `/resident/concurrency`、进程级 E2E。
4. **批 D（编辑器）**：Video subject 渲染/跟踪、PSD SoLd 写回、XLSX 图表写入、
   DOCX 修订写入。
5. **批 E（可选 Rust）**：RTF 提取器 + sidecar-e2e + 目录登记。
6. **批 F（测试/文档）**：agent-eval E80、targeted 登记、三语、What's New/
   CHANGELOG/BRIDGE/ARCHITECTURE/OFFICE 同步。
7. **发版**：main 合并 → release.sh 0.9.17 → 云端双架构 → tag/资产核对 → 文档回填。

---

## 发版闸门（按 v0.9.16 口径执行）

- `bash tests/run.sh` 全过（当前 6304 项，按新增回填）；
- `bash tests/run-190.sh`（改了 Agent 点击/审批/常驻恢复 → 跑一次；锁屏失败单列）；
- `python3 tests/agent-eval.py`（既有 187 + E80 本地专属；锁屏 defer 记录）；
- `python3 tests/release-smoke.py`（当前 48/48）；
- Release clean 零警告（`CODE_SIGNING_ALLOWED=NO`，证书撤销期）；
- `python3 tests/perf-probe.py` 7/7（Release 口径）；
- 本地化/What's New/结构检查；
- 可选轨：DPP 盘点结论、Website 清单、Rust clippy/test + CI；
- 发版后回填 `docs/ROADMAP.md` 摘要段 + 本稿状态段 + tag/资产/SHA。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：feat/v0.9.17 → main；运行时 HEAD `fe1daae2`，发版提交 `fbbfa151`
- 发版提交/构建号：`fbbfa151` / **658**
- 云端 run：[48792250424](https://github.com/browser-rs/Desire/actions/runs/48792250424)（四作业全绿，2026-12-11 14:39Z）
- tag/资产/SHA-256：tag `v0.9.17` → `fbbfa151`；arm64 65,926,424（`53243403…`）、x86_64 68,782,103（`6b9b033d…`）、delta arm64 6,721,049（`2ed1159e…`）、delta x86_64 7,671,851（`ca1350fc…`）；SHASUMS 四行与 GitHub asset digest 一致；rollout 100%
- harness：**6430/0**
- agent-eval/定向 E2E：agent-eval **190/190**；合并定向 E2E 9 区全绿（ordinary-spend 10/10、destructive-fence 12/12、resident-queue 11/11、video-subject 7/7、xlsx-chart-write 11/11、download-safety 13/13、extension-commands 9/9、webrtc-media 9/9、docx-revisions 12/12）
- 190/冒烟/perf（如跑）：190 **189/191**（提醒 TCC 授权窗环境项）；Release 冒烟 **48/48**（冷启首跑 40/48，复跑全绿）；perf **7/7**（冷启动 216ms）
- clean build：Release clean 零警告（Xcode 27.2 / `CODE_SIGNING_ALLOWED=NO`）
- 未跑项与原因：②-1 无独立 E2E；⑥-1 无 E2E、Photoshop 真机未验；⑤-1 真实人物观感需手动
- 裁剪项与原因：无（10 项 + RTF 全部交付）
