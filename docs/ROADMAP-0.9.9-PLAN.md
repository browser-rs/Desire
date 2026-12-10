# v0.9.9 规划稿（2026-12-09）—— 关得掉 · 装得像 · 改得回

> **状态**：**已发版**（2026-12-10）。tag `v0.9.9` → `5dfcf855`，构建 **650**；
> 云端 run [48444804308](https://github.com/browser-rs/Desire/actions/runs/48444804308)
> 四作业全绿（arm64/x86_64 clean Release 零警告 + Rust 门禁 + tag/publish）。
> 资产：arm64 63,622,048 / x86_64 66,325,407 字节；差量 v0.9.8→v0.9.9
> arm64 6,950,428 / x86_64 7,719,969 字节；`SHASUMS256.txt` 四个资产
> SHA-256 全部校验通过。分支 `feat/v0.9.9`（从 v0.9.8 发版提交 `46315019` 切出）。
> **闸门实记**：harness **5822/0**；Debug clean **零警告**；9 个定向区
> （PWA 9/9、访客 11/11、档案 8/8、撤销 7/7、唤醒 8/8、素材池 8/8、画笔 12/12、
> PPTX 表格 21/21、beta 渠道 10/10）+ 原有更新链路 **47/47**。**未跑** 190 全量 /
> agent-eval / perf-probe / 本地 Release clean（本版按用户“只跑定向”的约束推进；
> 上述缺口如实记录，不冒充已跑）。
> **实施记录**：①-1 PWA `55a958cf`（9/9）；①-2 访客窗口 `1d1d14cc`（11/11）；
> ②-1 档案定向 `947bc32f`（8/8）；③-1 表单撤销 `a1ec1845`（7/7）；
> ④-1 定时唤醒 `ce0d63f1`（8/8）；⑤-1 素材池 `cea436aa`（8/8）；
> ⑥-1 画笔预设 `51546b3c`（12/12）；⑦-1 PPTX 表格 `5635caa1`（21/21）；
> R1 beta 渠道 `55e2e56b`（10/10，更新链路回归 47/47）。harness 5822/0；
> Debug clean build 零警告。可选轨 ⑩ DPP 自动检查/⑪ Website FAQ 本版未做，
> 留 0.9.10 / 发版日按 checklist；⑫ 本版无 Rust 变更。
> **基线**：v0.9.8 —— 提交 `46315019`，构建 **649**，云端 run
> [48317338596](https://github.com/browser-rs/Desire/actions/runs/48317338596)；
> tag `v0.9.8` 由云端全绿后创建。v0.9.8 本地闸门：harness 5772/0、190
> 191/191（210s）、Release clean 零警告、perf 7/7、Rust 门绿。
> **版本号**：0.9 段继续 → **0.9.9**（0.9.8 已发，patch 顺延）。
> **主题分布**：①2 ②1 ③1 ④1 ⑤1 ⑥1 ⑦1 = **8 项**；贯穿 ⑧可靠性（R1）、
> ⑨可发现性；可选轨 ⑩ DPP（自动检查更新）、⑪ Website（发版清单 + FAQ）、
> ⑫ desire-tools（本版无 Rust 变更，DoH/新格式留 0.9.10）。
> **核实先于规划**：2026-12-09 四路只读审计（浏览器平台 / Agent 与融合 /
> 三个专业编辑器 / 可靠性与更新）+ 逐条 grep/file:line 复核；子代理的
> MISSING 结论均已二次确认。
> **本版一句话**：让定时任务在应用关闭后也能到点跑（唤醒隐藏实例），让网页
> 按标准 manifest 装成应用，让 Agent 能按档案分工、并撤销自己填的表；专业
> 编辑器补素材池/画笔预设/PPTX 表格三块日常面，更新通道加 beta。
> **已拍板（2026-12-09，用户四项选择）**：
> - **关闭后执行**：做。LaunchAgent 单次唤醒隐藏实例，不常驻独立进程；
>   睡眠/关机不保证。
> - **浏览器主题**：**PWA + 访客模式**（访客窗口复用无痕 store 与窗口角色；
>   拼写检查因 WKWebView 无公开 API 留 spike，DoH 留 0.9.10）。
> - **专业编辑器**：**Video 素材池 + PPTX 表格 + ImagePro 自定义画笔预设**
>   （图层对齐/分布需多选架构，留 0.9.10）。
> - **可靠性 R1**：**更新 beta 渠道**（stable/beta，prerelease 解析；灰度比例
>   留 0.9.10；诊断上传后端留 0.9.10）。
> **不做**：Passkeys/WebAuthn（缺 Apple 浏览器 entitlement）；Developer ID/
> 公证（无 Apple 账号，继续 ad-hoc/固定自签）；扩展商店/nativeMessaging/
> 阻塞式 webRequest；真正的 Web Push / Service Worker 推送；独立后台 helper
> （不启动独立进程，只做 LaunchAgent 唤醒隐藏实例）；Windows/iOS 独立浏览器；
> DRM/Widevine；系统级 DNS/DoH；直接发邮件/短信；xlsx 本地公式求值。
> **关于拼写检查**：WKWebView **没有公开的 spellcheck 开关**（旧 WebView 的
> `continuousSpellCheckingEnabled` 不适用），要做只能在 JS/NSSpellChecker
> 上叠层，本版不做，留 spike。

## 参考报告与审计依据

本稿不是从空白开始：v0.9.7/v0.9.8 的缺口报告、按版规划与专业文档已经给出
结论，0.9.9 只取其中**未被外部闸门挡住、且能独立验收**的部分。

| 报告/文档 | 与本版相关的结论 | 本版如何采用 |
|---|---|---|
| `docs/BROWSER-GAP-ANALYSIS-2026-12.md` §5–§6 | P0 仍是签名/公证、Passkeys、扩展生态、常驻执行、Agent 档案隔离；P1 有档案定向开窗（G6）、通用页面动作撤销（G8）、跨源 iframe（G7）；P2 有 PWA（T11）、拼写检查（T12）、访客/指纹（T14）、DoH（T13） | v0.9.7/0.9.8 已交付 Cookie 诚实化、扩展权限/校验、档案隔离、注入污点、站点通知、常驻 v1；本版继续做**可独立落地的 P1/P2**：G6、G8（表单子集）、G1 的“退出后唤醒”、T11、T14 的访客隔离。签名/Passkeys/扩展商店仍是外部/生态闸门，不做假 UI |
| `docs/ROADMAP-0.9.8-PLAN.md`「已验证 backlog」 | PWA manifest、Video 素材池、ImagePro 画笔预设、PPTX 表格、更新 beta 渠道、诊断上传、DoH 均被点名留候选 | 本版取前五项中用户拍板的 PWA/访客、素材池、画笔预设、PPTX 表格、beta 渠道；诊断上传/DoH 留 0.9.10 |
| `docs/OFFICE-SUPPORT.md`（2026-12-09 校正） | PPTX 只改普通 `p:sp`，表格/图表/SmartArt 不在可编辑范围；DOCX 页眉页脚只读；xlsx 数字格式只显示 | ⑦-1 只扩到标准 `a:tbl` 单元格文字，不碰图表/合并布局；DOCX 页眉写回与 xlsx 求值仍不做 |
| `docs/RUST-TOOLS-DESIGN.md` | Rust 是扩展宿主，只做没有现成工具的事；二进制进包、stdio、随父退出 | 本版无 Rust 变更；DoH 代理解析器/新格式留 0.9.10，避免为“可选轨”硬塞 |
| `docs/DPP-PROTOCOL.md` + v0.9.7 供应链 | 适配包已有版本/校验和/同名确认；手动检查更新存在，`checkAll()` 无调用点 | ⑩ 只做自动检查（不自动安装），不改 DPP 契约 |
| `docs/PASSKEYS.md` / `docs/SIGNING.md` | passkey 需 Apple entitlement，当前代码已移除；Release 仍 ad-hoc/固定自签，未公证 | 明确列入“不做/外部闸门”，不把“装不上/登不进”包装成已解决 |
| `docs/ARCHITECTURE.md` + `AGENTS.md` | App Sandbox 有意关闭；窗口身份由 `WindowBrowsingContext` 承担；不启动独立 helper | ④-1 只唤醒隐藏应用，不引入 XPC/daemon；②-1 走窗口级 profile，不改全局活动档 |

**从报告里继承的验收信号**（§7）：安装信任、登录兼容、扩展、Agent 信任、
档案隔离、常驻、上下文、消费。本版重点量化：
- 档案隔离：跨档案 cookie/记忆/会话泄漏 = 0；
- 常驻：应用退出后定时任务触发成功率、睡眠恢复后补跑完成率、重复触发 = 0；
- Agent 信任：表单撤销成功率/冲突率、敏感字段未入 journal；
- 浏览器：PWA 安装成功率/回退率、访客清理失败率；
- 专业：素材缺失/relink、PPTX 表格编辑后文件可打开率；
- 更新：beta 用户升级成功率、回滚成功率。

## 跨项设计原则

1. **降级优先，不伪造能力**：manifest 抓不到 → 手工 URL 安装；LaunchAgent
   写不进 → 保留应用内调度并报 `lastError`；prerelease 没有 → stable；PPTX
   合并单元格 → 只读并说明；访客 store 清理失败 → 明确报错，不假装干净。
2. **敏感数据不落盘**：表单编辑 journal 只在内存（密码/支付/OTP 字段不记录）；
   访客会话不写 session/history；唤醒 plist 只含 bundle 路径与固定参数，不含
   任务正文；PWA manifest 字符串先清洗再入库。
3. **旧数据 Optional 解码**：`WebApp` 新字段、`Project.sources`、画笔预设文件、
   `update.channel` 全部缺键安全；旧工程/旧 WebApp/旧更新偏好不改写。
4. **单一真相**：WebApp 的 manifest 快照在安装时定格；素材池 = `Project.sources`；
   档案解析按 id 优先；表单撤销按 tab journal；beta 渠道只影响检查源，不影响
   验签/回滚。
5. **窗口/身份边界**：跨档案不共享 `WKWebsiteDataStore`；访客窗口不继承活动
   档案、不写长期记忆、不参与同步；唤醒只启动 /Applications 的正式包。
6. **可观测**：每个新子系统有统一日志 category（`webapp`/`guest`/`profile`/
   `pageedit`/`wake`/`video`/`image`/`pptx`/`update`）与桥状态字段；失败有
   可读原因，不静默。
7. **登记完整**：新设置进 `SettingsSearch`，新工具进 `toolDefs`，新桥端点进
   `ep()` 与 `tests/check-routes.py`，新 UI 三语 + AX label + help。
8. **不扩大攻击面**：`pageAction`/`runCommand` 的既有审批不因本版降低；manifest/
   PPTX XML 都按不可信输入处理；LaunchAgent 不接受用户拼接的命令。

## 0. 主题地图与范围守卫

| 主题 | 现状成熟度 | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 高：WebApp 壳/独立 store/启动器都在，但安装只有手工 URL/名称；无访客窗口；无 manifest 解析 | ①-1 PWA manifest 安装；①-2 访客窗口 | 拼写检查（需 WKWebView spellcheck spike）、DoH、迁移向导、下载信誉 |
| ② Agent 基础 | 高：会话/记忆/技能/工具/审批/预算/档案隔离；Agent 工具不能按档案开标签/窗口 | ②-1 档案定向开窗/开标签 + listProfiles/switchProfile | 任务成本预演、第一方 MCP 连接器预设、按档案的 Agent 冷却 |
| ③ 融合 | 高：DPP/页面观察/工作流/划词/页面事件；表单仅 preview 流可撤销，直接 fillForm/type 无撤销 | ③-1 Agent 表单编辑撤销（journal + undo 工具/桥/UI） | 跨源 iframe 通用读取、DPP 页面动作撤销 |
| ④ 替人干活 | 高：定时/任务链/crew/作业/研究；全部要求应用进程存活，退出只补跑 | ④-1 定时唤醒 v1（LaunchAgent 单次唤醒隐藏实例） | 独立 helper/launchd 常驻、睡眠/关机补跑 |
| ⑤ VideoPro | 高：多轨/转场/调色/字幕/代理/导出；素材池只在内存，重开工程丢失 | ⑤-1 素材池持久化（Project.sources + 缺失文件状态） | ducking 参数 UI、导出预设分享 UI、媒体池分组 |
| ⑥ ImagePro | 高：图层/选区/画笔/形状/文字/调整/滤镜/批量；画笔预设固定 8 个 | ⑥-1 自定义画笔预设（保存/应用/删除） | 图层多选/对齐分布（需多选架构）、PSD 导出、CMYK |
| ⑦ 办公能力 | 高：xlsx/docx/pptx/PDF/Markdown 读写；PPTX 表格只读 | ⑦-1 PPTX 表格单元格文字编辑 | DOCX 页眉页脚写回、xlsx 本地公式求值 |
| ⑧ 可靠性 | 更新验签/差量/回滚/启动健康齐；无 beta 渠道/灰度 | R1 更新 beta 渠道（stable/beta 解析 prerelease） | 灰度比例、诊断上传后端、AutomationServer 拆域 |
| ⑨ 可发现性 | v0.9.7/0.9.8 能力页+实时工具数；本版新增工具/设置/桥需登记 | 新设置进 SettingsSearch、三语、AX；新工具进 toolDefs、桥进 ep() | 引导分步任务 |

**范围守卫**

- **必做（已拍板）**：①-1 PWA、①-2 访客窗口、②-1 档案定向、③-1 表单撤销、
  ④-1 定时唤醒、⑤-1 素材池、⑥-1 画笔预设、⑦-1 PPTX 表格、R1 beta 渠道。
- **可裁剪（只限可选轨）**：⑩ DPP 自动检查 → ⑪ Website 额外 FAQ。主项已拍板，
  不按容量静默砍；若确实做不完，先报再做，砍掉的写进发版记录并留 0.9.10。
- **绝不砍**：①-1 PWA、①-2 访客窗口、②-1 档案定向、④-1 定时唤醒（本版四根
  支柱：装得像、分得清、关得掉、访客可清）。
- **容量红线**：每个主题 1–2 项；新增 UI 必须三语 + AX；新增工具必须进
  `toolDefs`（提示词索引与能力页自动跟上），新增桥端点必须进 `ep()` 与
  `tests/check-routes.py` 的清单。

## 一、浏览器基础

### 1. PWA manifest 安装（P0 · M）

**用户场景**：用户把 Figma/Notion/Slack 一类站点当应用用；现在「Install as Web
App…」只弹一个名称输入框，安装出来的窗口用页面 URL 和 favicon，不是站点声明的
manifest 名称/图标/start_url/display。希望点安装时读取 manifest，显示最终名称与
图标，装成独立窗口。

**现状依据（PARTIAL）**：
- 安装入口只有手工表单：`Features/WebApps/WebAppInstallSheet.swift:5-59`
  （URL/名称/共享登录/启动台三个开关），入口 `Features/Toolbar/Toolbar.swift:1248-1250`。
- `WebApp` 只有 id/name/startURL/host/shareSession/launcher/frame：
  `Features/WebApps/WebApp.swift:35-45`；`WebApp.make` 只从 URL 推导。
- 独立窗口与独立 store 已存在：`App/DesireApp.swift:102-104`、
  `Features/WebApps/WebAppWindowView.swift:19-33`、
  `WebAppStore.swift:49-56`。
- 全仓无 manifest 解析：`short_name|start_url|theme_color|background_color`
  在 Swift/Rust/JS 零命中；`beforeinstallprompt|appinstalled|WebAppManifest`
  零命中；`Features/WebApps` 里的 `manifest` 只出现在 `CFBundleDisplayName` 等。
- 图标仍来自 favicon：`WebAppStore.swift:113-119`；启动器 `.icns` 写出
  `WebAppLauncherInstaller.swift:57-76`。
- 结论：WebApp 壳 EXISTS，manifest 安装 MISSING。
- **报告依据**：缺口报告 T11（P2，PARTIAL）明确“有 Web App 壳；不解析
  manifest/start_url/display/theme_color”；v0.9.8 backlog 将其列为 0.9.9 候选。
  本版不把 PWA 当“离线上帝”：Service Worker/Web Push/offline 仍由 WebKit
  自身能力决定，Desire 只负责安装与窗口身份。
- **交互补充**：
  - 打开安装面板先显示 `Loading manifest…`；找到后显示图标/名称/start_url/
    display 三个只读字段，名称仍可改；找不到显示 `No manifest found` 并保留
    手工安装按钮。
  - 同源但 `start_url` 指向登录跳转/第三方域时不安装（提示“manifest start_url
    is outside this site”），避免把 OAuth 一次性地址固化成应用。
  - `display: browser` 仍可安装，但 UI 标“Will open as a normal window”；
    `fullscreen` 在独立窗口里按 standalone 处理并标注意外。
  - 已有 WebApp 再次安装同 URL：提示“Replace existing app?”；替换保留原 id/
    launcher/frame，更新 manifest 快照与图标。
  - 图标下载失败不回滚安装（用 favicon），并在 `GET /webapps` 的 warnings 里
    报 `iconFallback`。

**设计契约**：
- 新增 `WebAppManifestCore`（Foundation-only）：
  - JSON → `Manifest`：`name/short_name/start_url/scope/display/theme_color/
    background_color/icons[]`；`start_url` 相对页面 URL 解析，默认页面 URL；
    `scope` 默认 start_url 目录；只接受 http(s)；严格同源（scheme+host+port）
    才可安装，跨源 start_url 拒绝；空 name 回退 host。
  - 图标选择：按 `sizes` 解析（`192x192`/`512x512`/`any`），优先 512、再 192、
    再最大可用；只接受 PNG/JPEG/WebP 声明；无 icons 回退 favicon；单图 ≤5MB。
  - `display` 映射：standalone/minimal-ui/fullscreen → 独立窗口；browser →
    仍允许安装但用普通窗口样式（首版按 standalone 处理并标注）。
  - 颜色只接受 `#RGB/#RRGGBB/#RRGGBBAA`，非法丢弃。
- 新增 `WebAppManifestService`（MainActor）：页面 `document.querySelector(
  'link[rel~="manifest"]')` 取 href（相对页面 URL 解析）→ URLSession 抓取
  （5s 超时、≤1MB、不携带页面 cookie），失败返回 nil 让安装面板回退手工。
- `WebApp` 新增 Optional 字段：`manifestName`、`manifestScope`、
  `displayMode`、`themeColor`、`backgroundColor`、`iconPath`（旧文件缺键安全）。
  `startURL` 改用 manifest `start_url`；`resumeURL` 的 scope 校验从 host 收紧到
  manifest scope（无 scope 仍按 host）。
- 安装面板：打开时异步取 manifest，展示图标预览/最终名称/start_url/display；
  失败显示 "No manifest found — installing by URL"；用户仍可改名。安装时下载
  图标到 `<storage>/WebApps/icons/<id>.png`，启动器用同一图标。
- 窗口：标题栏用 manifest themeColor（无则系统色），窗口背景用
  backgroundColor；不实现 PWA service worker/offline（WebKit 本身负责）。
- 桥：`GET /webapps/manifest?url=`（只读解析结果）、`POST /webapps/install
  {url,name?,shareSession?,addToLaunchpad?}`；`GET /webapps` 回显新字段；
  `desire://webapps` 列表显示 manifest 图标。
- 不做：`beforeinstallprompt`（WebKit 无公开事件）、Chrome 式安装气泡、SW 离线。

**实现拆解**：Core（parse/URL/scope/icon/color）→ Service（页面发现+抓取）→
WebApp 字段/Store/启动器 → 安装面板/窗口主题 → 桥 → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 相对 start_url/scope；跨源拒绝；名称回退；图标 sizes 选择；非法颜色/坏 JSON 回退；旧 WebApp 解码 |
| 定向 E2E | 本地 fixture 页面 + manifest（图标/start_url=/app/）→ 安装 → `/webapps` 字段正确、独立窗口加载 start_url、图标落盘；无 manifest 页面走手工回退 |
| 回归 | 现有 WebApp 启动器/独立 store/窗口 frame；不改变普通标签；`webapp-window-e2e`/`webapp-launcher-e2e` 不回归 |

**风险与回退**：manifest 抓取可能被站点拒绝/超时——回退手工安装；跨源
start_url 可能是合法 PWA 但首版拒绝并提示；图标格式不支持时回退 favicon；
manifest 变更不自动更新已装应用（首版只读安装时快照）。

**依赖**：`WebAppStore`/`WebAppLauncherInstaller`；无新库（Foundation + URLSession）。

### 2. 访客窗口（P1 · S/M）

**用户场景**：借用别人的 Mac 临时登录邮箱/网银；希望开一个「访客窗口」，
关闭即清空，不碰主浏览器的历史、书签、下载记录与同步；与无痕标签相比，访客
窗口是整窗语义、入口明确、退出有提示。

**现状依据（MISSING）**：
- 无痕标签 EXISTS：`Features/Browsing/WebView.swift:439-441`（非持久
  `WKWebsiteDataStore`）、`Tab.isIncognito` `Features/Tabs/TabManager.swift:11`。
- 多档案/容器 EXISTS：`Features/Profile/ProfileStore.swift:92-104`、
  `Features/Containers/ContainerStore.swift:7,31-35`。
- 全仓 `guest` 零命中（Swift/JS/xcstrings）；无访客窗口/整窗清理入口。
- 结论：临时会话能力有底层，访客语义 UI/生命周期 MISSING。
- **报告依据**：缺口报告 T14（P2）把 Guest 与指纹防护并列；本版只做**访客
  隔离与清理**，不做 canvas/WebGL/navigator 指纹随机化（那会破坏站点兼容，
  且难验证）。访客窗口不是“第二个无痕标签”，而是整窗身份：入口明确、退出
  有提示、关窗即清。
- **生命周期补充**：
  - 打开：File ▸ New Guest Window；新窗不写 `window-roles`/session-index，
    `WindowRoleRegistry` 只记内存态；`TabManager.sessionKey` 用一次性
    `guest-<uuid>`，退出不落盘。
  - 数据：每个访客窗口一个 `WKWebsiteDataStore.nonPersistent()`，窗口内所有
    标签共享；不继承活动档案/容器；不加载用户插件与用户脚本（避免扩展把
    访客数据写进持久桶）；内置内容拦截/视频规则可保留（无用户数据）。
  - 记录：history/bookmarks/reading list 的写入口在访客上下文里拒绝并记录
    debug 日志；同步域全部跳过；下载进 `<dataDir>/guest-downloads/<session>/`，
    DownloadStore 只保留内存列表，窗口结束删目录。
  - Agent：访客窗口默认禁用 Agent 面板（按钮禁用 + 说明“Guest windows do
    not use agent memory or conversations”）；若后续要开，必须单独设计
    “无记忆/不落盘”的会话，不在本版偷跑。
  - 结束：关窗/菜单 End Guest Session → 取消进行中的下载 → `removeData(
    ofTypes: .all)` → 删 guest 下载目录 → 移除窗口角色；失败时保留窗口并
    显示 `Cleanup failed: …`，日志带 data store 标识。
  - 崩溃/强杀：下次启动清理 `guest-downloads` 下无主目录；不恢复访客窗口。
- **UI/桥**：窗口标题旁 “Guest” 胶囊；工具栏/菜单无“添加到书签/阅读列表”
  或置灰；`/state` 每窗 `guest: true`；`POST /guest/window`、`/guest/end`
  返回 `cleaned/removedBytes/errors`。

**设计契约**：
- 新增窗口角色 `WindowRole.guest`（不写入 `window-roles` 持久注册表，不参与
  会话恢复/归档）；`WindowBrowsingContext` 增加 `isGuest`，使用独立
  `WKWebsiteDataStore.nonPersistent()`，不继承活动档案 store。
- 文件/窗口菜单新增「New Guest Window」；窗口顶部显示 "Guest" 胶囊与
  「End Guest Session」；关闭窗口即结束。
- 访客窗口内所有 `Tab` 强制 `incognito=true`；历史/书签/阅读列表不记录；
  下载进 `<dataDir>/guest-downloads/`（或系统临时目录），窗口关闭时删除；
  不参与同步（SyncStore 跳过游客会话）、不写会话文件、不弹恢复。
- Agent：访客窗口可开 Agent 面板，但默认不读/不写长期记忆与站点记忆
  （`AgentMemoryStore`/`AgentSessionStore` 按上下文跳过；会话本身只读当前
  窗口），避免把访客操作写进个人记忆。
- 桥：`POST /guest/window`（打开）、`GET /state` 每窗 `guest` 标记、
  `POST /guest/end`（关闭并清理）；`/app/quit` 前清理所有访客数据。
- 不做：指纹随机化（canvas/WebGL/navigator spoof），首版只做隔离与清理；
  不做独立 Guest profile（不持久）。
- 后续：如果底层 store 清理失败，窗口关闭仍结束会话并记录 `cleanupFailed`，
  设置里可手动清 `guest-downloads`。

**实现拆解**：WindowRole/Context（guest + ephemeral store）→ 菜单/窗口 UI →
TabManager 强制 incognito/会话跳过 → 下载/同步/Agent 记忆边界 → 桥 → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| E2E | 开访客窗口 → cookie/localStorage 与主窗口不互通；历史不新增；关窗后重新开同站是未登录；`/state` guest 标记正确 |
| 回归 | 普通窗口/无痕标签/档案切换/同步不回归；关闭主窗仍正常 |
| 纯逻辑 | 访客 sessionKey/窗口角色判定（若抽 Core）；下载目录清理 |

**风险与回退**：WKWebsiteDataStore 非持久 store 仍可能落磁盘缓存——关闭时
显式 `removeData`；访客下载可能被用户误当正式文件——目录名与 UI 提示；
Agent 记忆跳过可能让访客窗口 Agent 变“健忘”——文案说明这是预期。

**依赖**：WindowRoleRegistry/WindowBrowsingContext/TabManager/DownloadStore/
SyncStore/AgentMemoryStore。

## 二、Agent 基础

### 1. Agent 档案定向开窗/开标签（P0 · M）

**用户场景**：Agent 说「去工作档案查邮件，再回个人档案比价」；现在
`newTab`/`newWindow` 没有 profile 参数，Agent 只能切全局活动档案，影响用户
当前窗口。

**现状依据（MISSING，底层 EXISTS）**：
- `newTab` 只有 `url`/`container`：`Features/Agent/BrowserToolProvider+Definitions.swift:1001-1005`；
  `newWindow` 只有 `url`：`:1114-1117`；没有 `switchProfile`/`listProfiles`
  工具。
- 底层已支持：`TabManager.addTab(... profileDataStore:)`
  `Features/Tabs/TabManager.swift:793-798`；`WindowBrowsingContext` 按
  `profileID` 建 manager/store `Features/Browsing/WindowBrowsingContext.swift:25-31`；
  `ProfileStore.dataStore(for:)` `Features/Profile/ProfileStore.swift:94-104`。
- 桥 `/profiles/active` 只能切全局活动档案：`App/AutomationServer.swift:780,14453-14472`；
  UI 切换 `Views/ContentView.swift:1015-1018`。
- 结论：数据层 EXISTS，Agent 工具面 MISSING。
- **报告依据**：缺口报告 G6（P1）明确“Agent 工具定义无 profile 参数；
  `newTab` 只有 container/incognito，`newWindow` 只有 url”；§7 的验收信号
  要求“按档案开窗任务成功率、跨档案记忆/会话泄漏 = 0”。
- **语义补充（避免把档案混进一个窗口）**：
  - `newTab {profile}`：目标档案 = 当前窗口档案 → 普通新标签；不同 → **新开
    一个该档案的窗口**（返回 `window` 与 `tab`），不在同一窗口混 store。
    这样窗口级 profile/会话/Agent 上下文仍只有一份真相。
  - `newWindow {profile}`：创建新窗口并设 profile；活动档案不变。
  - `switchProfile {name}`：只切**当前窗口**（与 UI 的切档一致）；不广播到
    其他窗口；若窗口是访客/Agent 窗口则拒绝。
  - `listProfiles` 只读；返回 `active` 是全局活动档，另带 `windowProfile`
    表示当前窗口档案，避免 Agent 误判。
  - `profile` 与 `container` 同时给 → 明确 `Error:`；找不到档案 → 列出可用
    名称，不回退 Default。
- **窗口创建时序**：`WindowBrowsingContext.pendingProfileID` 在 openWindow
  前写入，窗口 init 消费一次；2 秒内未消费则清除并报错。创建完成后通过桥
  `/profiles/open-window` 回读实际 profile，避免“看起来开了但落在 Default”。
- **安全边界**：不同档案的 cookie/localStorage/IndexedDB 不共享；Agent 的
  记忆/会话仍按当前活动档案（v0.9.7），不在跨档案窗口里读取另一档记忆。

**设计契约**：
- 新增工具：
  - `listProfiles`：返回 `[{id,name,active,hasIsolatedStore}]`；
  - `switchProfile {name}`：只切当前窗口（不全局改所有窗口）；
  - `newTab {url?, container?, profile?}`：profile 名称/id 解析后传
    `profileDataStore`；
  - `newWindow {url?, profile?}`：新增窗口级 pending profile（`WindowBrowsingContext`
    的创建参数或 `WindowRoleRegistry.pendingProfileID`），窗口建好后把 manager
    的 profileID/store 设为目标档案，再开标签。
- 解析规则：profile 名大小写不敏感；找不到返回 `Error: no profile named …`
  并列出可用名称（不静默回退 Default）。`profile` 与 `container` 同时给 →
  `Error:`（容器属于某档案，不叠加）。
- 桥：`POST /profiles/open-window {name,url?}`、`POST /profiles/open-tab
  {name,url?,window?}`；`/state` 每窗 `profile` 已有则复用。
- Agent 提示词/能力页自动获得工具；工具风险只读/低（开标签是本地动作）。

**实现拆解**：Profile target 解析（Foundation-only 小核心）→ 工具 schema/分发 →
newTab store 传递 → 新窗 pending profile 消费 → 桥 → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | profile 名/ID 解析、大小写、缺省/重复、profile+container 冲突 |
| 定向 E2E | 建 Work/Personal 两档；Agent `newTab profile=Work` 后 cookie 隔离；
  `newWindow profile=Personal` 新窗 profile 正确；当前窗口活动档不被改 |
| 回归 | 默认（无 profile）行为不变；`/profiles/active` 切档仍影响新标签；
  离屏档案上下文不回归 |

**风险与回退**：新窗口 scene 创建异步——pending profile 只消费一次，超时回退
活动档并报错；档案删除/改名——按 id 优先，名称只在创建时解析；不要在
off-screen/Agent 窗口里跨档案复用 cookie。

**依赖**：ProfileStore/WindowBrowsingContext/TabManager/CommandBus openWindow。

## 三、浏览器 + Agent 融合

### 1. Agent 表单编辑撤销（P0 · M）

**用户场景**：Agent 帮忙填一个长表单，某几项填错；希望一键撤销 Agent 刚才对
表单字段做的修改，而不是逐项手改。现在只有 previewFormFill 的一次撤销，
直接 `fillForm`/`type` 写入没有撤销。

**现状依据（PARTIAL）**：
- 表单预览流有 undo：`FormFillPreviewStore.undo()` `Features/Agent/FormFillPreviewStore.swift:177-221`；
  UI `FormFillPreviewSheet.swift:83`；桥 `/forms/undo` `AutomationServer.swift:514,4013,8696`；
  页面脚本快照 `UserScripts/form-fill-edit.js:241-276`。
- 直接 `fillForm` 绕过：`BrowserToolProvider+DOMTools.swift:2246-2262` 直接
  `evaluateJavaScript` 写值，无快照。
- 选区改写有 undo：`SelectionEditCore.undo()` `Features/Agent/SelectionEditCore.swift:189-197`；
  `selection-edit.js:213-257`。
- 通用动作账本只覆盖文件/Office/workflow/download：
  `AgentActionRecord.swift:22-31`、`AgentActionsPanel.swift:16,85-88`；无
  click/submit/navigation 或 form 字段 journal。
- 结论：preview 撤销 EXISTS；直接表单写入撤销 MISSING；点击/提交/导航的通用
  回滚不在本版（平台不可靠）。
- **报告依据**：缺口报告 G8（P1）把它列为“通用页面动作撤销 PARTIAL”；本版
  只承诺**表单字段级**撤销，避免宣称“Agent 点了删除也能回滚”。这是有意的
  范围收缩：DOM 点击/提交/导航没有可靠 inverse，表单字段有确定的
  value/checked 快照。
- **交互补充**：
  - Agent 每次 `fillForm`/`type`/`setValue`/`selectOption`/`setChecked` 成功
    后，面板底部出现一次 “Undo form edits” 胶囊（只在本轮有可撤销项时）；
    用户手动再改同一字段后，旧 journal 条目标记 conflict，不覆盖用户新值。
  - 工具 `undoPageEdit {steps?}`：默认撤销最近一批；`steps` 可连续回退多批；
    返回 `{restored, skipped, conflicts}`。没有可撤销项 → `Error: no page
    edits to undo`（不静默成功）。
  - 页面导航/主框架刷新/标签关闭 → journal 清空；不跨标签、不跨窗口。
  - 页面脚本还原后触发 `input`/`change`/`blur`，让 React/Vue/表单校验器看到
    变化；受控组件若拒绝还原，记录 selector 并计入 conflicts。
- **敏感字段**：复用表单预览的敏感判定（password/payment/OTP/hidden），
  不记录值；只记录“有编辑但不可撤销”的计数，UI 说明原因。

**设计契约**：
- 新增 `PageEditJournalCore`（Foundation-only）：
  - Entry：`{tabID,frameHost,selector,name,kind(text/select/checkbox/radio),
    beforeValue,beforeChecked,afterValue,at}`；LIFO，每标签 cap 50；导航
    (`didStart` 主框架) 或标签关闭即清空。
  - 只保存表单字段值，不保存页面正文/密码以外的敏感输入（密码/支付/OTP
    字段**不记录**，与表单预览同口径）；不落盘，只在内存。
- 新增页面脚本 `form-edit-journal.js`（或扩展 `form-fill-edit.js`）：
  `__desireSnapshotField(el)`/`__desireRestoreFields(entries)`；对
  input/textarea/select/checkbox/radio 读取 value/checked；对 React/Vue 受控
  输入用原生 setter + input/change 事件还原。
- 工具埋点：`fillForm`、`type`、`setValue`/`selectOption`、`setChecked` 及
  `pageAction` 的表单步骤在写入前快照、写入后记 journal；`press`/`click`/
  `submit`/导航不记（明确边界）。
- 新增 `undoPageEdit` 工具（无参数，撤销最近一批；可 `steps` 撤销多批）+
  桥 `POST /page/undo-edit {steps?}`；Agent 面板/页面 toast 提供 "Undo" 按钮。
- 不持久化 journal；不跨标签；新导航/新页清空；`write` 到文件等非表单动作
  仍走既有 AgentActionStore。
- 可选：把 previewFormFill 的 undo 也接入同一 journal，保持一条撤销链
  （若两套状态冲突则保留 preview 自身 undo，不强行合并）。

**实现拆解**：Core（entry/栈/敏感字段过滤）→ JS snapshot/restore → DOMTools
埋点 → 工具/桥 → UI toast → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | LIFO/上限/导航清空；密码/支付字段不入 journal；敏感过滤；空栈返回错误 |
| 定向 E2E | Agent 填 3 个字段 → undo 全部还原（input/select/checkbox）；连续两批
  undo 按 LIFO；导航后 undo 返回空；页面自身 onChange 能收到还原事件 |
| 回归 | previewFormFill 原 undo 不变；selection rewrite undo 不变；普通 type/
  click 不受影响；190 MUSCLE 表单用例 |

**风险与回退**：受控组件/自定义控件可能忽略原生 setter——还原后触发
input/change 并做值校验，失败时报告具体字段；页面导航/刷新后 journal 失效
（预期）；密码字段不记录，若用户要求撤销密码需手动。

**依赖**：DOMTools/PageTools/form-fill-edit.js/AgentActionStore/ContentView toast。

## 四、浏览器替人干活

### 1. 定时唤醒 v1（应用关闭后到点跑）（P0 · M/L）

**用户场景**：用户设了每天 9:00 的简报任务/页面监视，晚上退出 Desire；希望
第二天 9:00 任务仍能跑，而不是等下次打开补跑。接受边界：Mac 睡眠/关机时不跑；
不是独立后台进程，而是到点唤醒隐藏的 Desire 实例。

**现状依据（MISSING；resident PARTIAL）**：
- 常驻 v1 只做登录项+菜单栏+启动补跑：`Features/Settings/ResidentModeStore.swift:7-11`
  明确“不启动独立 helper”；`SMAppService.mainApp` `:54-63`；`pausedWhileQuit: true`
  `:154`。
- 调度器只在进程内：`Features/Agent/AgentScheduler.swift:5-12`；补跑
  `:1303-1326`；页面监视 20s Timer `Features/PageWatch/PageWatchStore.swift:5-8,31`。
- 全仓无 launchd plist/XPC；只有 `SMAppService.mainApp`。
- 退出会中断在跑作业并标 interrupted：`Features/Jobs/JobStore.swift:106-117`；
  已有 `job-resume` 兜底。
- 结论：关掉应用后的执行 MISSING。
- **报告依据**：缺口报告 G1（P0）明确“关掉应用就停、Agent 记忆不按档案隔离、
  不能发信/不能安全消费、Agent 不能指定档案开窗”；§7 的常驻验收信号是
  “应用退出后定时任务补跑成功率；合盖恢复后任务完成率”。v0.9.8 只做到登录项/
  菜单栏/启动补跑，并明确 `pausedWhileQuit: true`；本版把“退出后到点跑”补上，
  但仍**不承诺睡眠/关机期间执行**。
- **两级语义（必须在 UI 写清）**：
  1. **Wake（本版）**：应用退出但 Mac 醒着 → LaunchAgent 到点 `open -gj`
     隐藏启动应用，跑 due 任务后退出；成功/失败都记 RunRecord。
  2. **Catch-up（既有）**：Mac 睡眠/关机/LaunchAgent 失败 → 下次正常启动时
     按 `ScheduleDue` 补跑（v0.9.6/v0.9.8 已有）。两者不重复：同一 due 运行
     先写 `scheduledFor`/RunRecord，补跑跳过已执行。
- **安全/边界补充**：
  - plist 只写固定 `/usr/bin/open -gj -a <bundle> --args --background
    --wake-due --exit-after-tasks`；bundle 路径来自 `Bundle.main.bundleURL`，
    必须 `hasPrefix("/Applications/")` 且存在，绝不拼接用户输入/任务正文。
  - 用户级 `~/Library/LaunchAgents/me.siwi.Desire.wake.plist`，0644、原子写；
    旧 plist 先 bootout 再写；关闭开关/无任务/移到非 /Applications 时删除。
  - `launchctl bootstrap gui/<uid>` 失败（权限/已加载/旧版系统）→ 保留应用内
    调度，`lastError` 可读，不阻塞应用启动。
  - 唤醒启动走 `--background`，不激活、不建主窗、不弹 onboarding；若用户
    正在使用应用，`open` 不夺前台，由应用内调度照常处理。
  - 跑完 `--exit-after-tasks` 只在“本次由 wake 启动 + 无用户窗口 + 无新交互”
    时退出；用户一旦点开窗口就保留。
  - TCC/网络/AppleScript 授权在唤醒时可能弹窗或失败：只在任务需要时请求，
    RunRecord 写 `wake` 原因与失败文本；不在后台静默重试无限次。
- **观测**：`/app/wake` 返回 `{enabled, mode, nextFire, agentLoaded, plistPath,
  lastError, lastWakeAt, lastRunCount}`；日志 category `wake` 记录
  registered/fired/skipped/error；RunRecord 增加 `wake: true`（本地记录）。
- **不承诺**：Mac 睡眠/关机期间准时执行；唤醒失败后的无限重试；独立进程
  在浏览器不运行时执行任意任务（本版语义是“隐藏启动应用”）。

**设计契约**：
- 新增 `WakeScheduleCore`（Foundation-only）：
  - 计算下一次唤醒时刻：所有启用定时任务的 `nextFire` + 页面监视下一次
    `lastCheck + max(interval, 300s)` 的最小值；无任务返回 nil。
  - 生成用户级 LaunchAgent plist XML（`Label=me.siwi.Desire.wake`，
    `ProgramArguments=["/usr/bin/open","-gj","-a",bundlePath,"--args",
    "--background","--wake-due","--exit-after-tasks"]`，
    `StartCalendarInterval` 精确到分钟，`RunAtLoad=false`，`ProcessType=Background`）；
    只允许 `/Applications` 正式包；开发/封闭实例只读不写。
  - 校验/清理：无任务、用户关闭开关、app 退出到无任务时删除 plist 并
    `launchctl bootout gui/<uid> me.siwi.Desire.wake`（失败不阻塞）。
- 新增 `ScheduledWakeController`（MainActor）：
  - 开关 `Background ▸ Wake for Scheduled Tasks`（默认关，文案说明“会隐藏启动
    Desire，跑完自动退出；睡眠/关机不保证”）；`app.wakeAgentEnabled`。
  - 任务/监视变更、应用启动/退出时重算并 `launchctl bootstrap` 重写；每批
    跑完重算下一次。
  - `--wake-due` 启动：强制 `--background`，`AgentScheduler.fireDueNow()`、
    `PageWatchStore.checkDueNow()`；跑完 3 秒无用户窗口/无新任务则
    `AppDelegate.requestTerminate()`（`--exit-after-tasks`）。
  - 若用户正在使用应用，`open -gj` 不夺前台；不重复注册；多实例互斥用
    `NSRunningApplication`/bridge 检测。
- 桥：`GET /app/wake`（enabled/nextFire/agentLoaded/plistPath/lastError）、
  `POST /app/wake {enabled}`、`POST /app/wake/run-due`（E2E 模拟 due，不真
  launchd）。
- 权限边界：TCC/通知/网络在唤醒时可能需要授权；只在任务/监视需要时请求；
  Agent 工具若需要前台/交互，可能在后台失败并在 RunRecord 记录原因。
- 不做：独立 XPC/launchd daemon 执行任务（不启动 UI 进程）；睡眠/关机期间
  的“准时”执行；多用户/系统级 LaunchDaemon。
- 若 `launchctl` 不可用/plist 被用户删除：保留应用内调度+启动补跑，桥报
  `lastError`，不崩溃。

**实现拆解**：Core（nextFire/plist/校验）→ Controller（写/删/重载）→
`--wake-due` 启动分支 → scheduler/pagewatch due 方法 → 设置 UI/桥 → harness/
E2E/手动 2 分钟验证。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | nextFire 取最小、无任务 nil、页面监视下限 300s；plist XML 合法；
  非 /Applications 不生成；开关关闭清理 |
| 定向 E2E | `POST /app/wake {enabled:true}` → `/app/wake` 有 nextFire/plist；
  `/app/wake/run-due` 跑 due 任务并记录；关闭后清理；不真正 launchctl 影响本机 |
| 手动 | 设 2 分钟后任务 → 退出 Desire → 到点隐藏启动、任务产出、自动退出；
  睡眠/关机场景只记录不承诺 |
| 回归 | 应用内定时/补跑/常驻菜单栏/190 调度用例；不重复弹窗/不偷前台 |

**风险与回退**：LaunchAgent 写入/加载失败（权限/签名）→ 保留应用内调度并报
错；隐藏启动可能触发 TCC 授权窗（首次）→ 文案提前说明；任务需要前台交互会
失败 → RunRecord 标注；用户觉得打扰 → 默认关，可一键清除。回退：关闭开关删
plist，回到 v0.9.8 的启动补跑。

**依赖**：AgentScheduler/PageWatchStore/ResidentModeStore/AppDelegate/
LaunchWindowHealer（隐藏启动不抢窗）。

## 五、VideoPro

### 1. 素材池持久化（P1 · M）

**用户场景**：剪一个项目时媒体池里放了 10 个素材，只用了 3 个上时间线；保存
工程/重启 Desire 后希望媒体池还在，缺失素材有标记并可重新链接，而不是只剩
时间线片段。

**现状依据（PARTIAL）**：
- `TimelineCore.Project` 只有 title/markers/canvas/loudnessTarget/tracks：
  `Features/VideoPro/TimelineCore.swift:523-536`；片段用绝对 `sourceURL`。
- 素材池是运行时 `@Published sources`：`VideoEditorStore.swift:146`；
  `saveProject` 只编码 project `:1484-1488`；`loadProject` 不重建 sources
  `:1490-1501`；只有 `newProject` 清空 `:1503-1506`。
- 草稿同样只存 `Project`：`VideoEditorDraft.swift:27-35`。
- 后果：重开 `.dtl` 时间线恢复但媒体池空/显示上一个工程的残留。
- 结论：时间线持久化 EXISTS；素材池持久化 MISSING。
- **报告依据**：v0.9.8 backlog 点名“VideoPro 媒体池持久化/素材箱（sources 只在
  内存 `VideoEditorStore.swift:146`，`Project` 无 sources；S/M）”；本版把
  “重开工程媒体池不丢”做成可验收项，不做跨工程共享库。
- **数据/交互补充**：
  - `ProjectSource` 用标准化绝对路径去重；若工程已保存到磁盘，额外存
    `relativeToProject`（相对工程目录）用于同盘移动后自动修复；绝对路径仍是
    主键。无沙盒，不需要 security-scoped bookmark。
  - 旧工程 `sources=nil` → 从 `tracks[].clips[].sourceURL` 去重重建
    （视频/音频/图片按扩展名判 kind）；只读旧工程不会写盘，首次保存才落
    sources。
  - 缺失文件：`isMissing` 在打开工程/刷新时探测；媒体池行显示红色 Missing
    与 Relink；Relink 选择新文件后替换所有引用同旧路径的 clip `sourceURL`
    （时间线/时长不变），并更新 `ProjectSource.path`。不自动猜测同名文件。
  - 媒体池移除：只从池移除，不删文件；若仍有时间线引用 → 确认框；移除后
    写草稿，undo 不覆盖媒体池（媒体池变更不进时间线 undo，单独 dirty 标记）。
  - 新增素材通过拖拽/addmedia 后立即进 `Project.sources` 并 scheduleDraftSave；
    关闭工程时若 sources 变更但未保存，纳入工程 dirty 提示。
- **桥/测试补充**：`GET /video/state` 的 `sources` 带 `missing`；新增
  `POST /video/source/relink|remove`；E2E 覆盖“只进池不上时间线”的素材、
  外接路径缺失/relink、旧工程重建、draft。

**设计契约**：
- `Project` 新增 Optional `sources: [ProjectSource]?`（旧工程缺键 = nil）：
  `{path, displayName, kind(video/audio/image), duration, addedAt, bookmark?}`。
  无沙盒，绝对路径够用；外接盘移动时用缺失状态提示，不做 security-scoped
  bookmark（首版）。
- `VideoEditorStore.saveProject`/draft 编码 sources；`loadProject` 先清空
  `sources` 再按 `Project.sources` 重建 `SourceMedia`；不依赖时间线片段。
  旧工程 sources=nil 时从 clips 的 `sourceURL` 去重重建（兼容）。
- 缺失文件：`SourceMedia` 增加 `isMissing`（探测 FileManager）；媒体池行显示
  红色 "Missing" 与 "Relink…"（NSOpenPanel）；relink 更新 Project.sources 与
  引用该源的片段 `sourceURL`（同路径替换，时间线不变）。
- 媒体池 UI：按 kind 分组、搜索、移除（仅移出池，不删文件；时间线仍在用时
  警告）；新增 `addmedia` 后立即写 project 草稿。
- 桥：`GET /video/state` 的 `sources` 回显 path/kind/duration/missing；
  `/video/edit addmedia` 持久化；新增 `relink {from,to}` / `removesource {path}`。
- 不做：媒体池跨工程共享库、代理文件迁移、云同步素材。

**实现拆解**：ProjectSource/Codable 兼容 → Store sources 编解码/重建 →
缺失检测/relink → UI 行/菜单 → 桥 → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 旧工程无 sources 解码；sources 编解码；从 clips 去重重建；缺失判定 |
| 定向 E2E | 加 3 个素材（1 个不上时间线）→ save → new → load → sources 全在；
  删除一个文件 → missing 标记；relink 后片段/池恢复；draft 同源 |
| 回归 | 时间线/代理/导出/草稿恢复；`videopro` 既有 202 项；工程文件旧版可开 |

**风险**：绝对路径迁移/外接盘拔掉——缺失+relink 而非丢数据；同名文件 relink
覆盖需确认；sources 里的敏感路径随工程保存（本地文件，与片段同权限）。

**依赖**：TimelineCore/VideoEditorStore/VideoEditorDraft/SourceMedia/媒体池 UI。

## 六、ImagePro

### 1. 自定义画笔预设（P1 · S）

**用户场景**：做插画时调好一套笔刷（硬度/间距/流量/圆度/角度/平滑/压感），
希望保存为「我的铅笔」下次一键套用；现在只有固定 8 个预设。

**现状依据（MISSING）**：
- 固定静态预设 8 个：`Features/ImagePro/ImageBrushSettings.swift:78-105`；
  菜单 `ImageEditorView.swift:553-558`；应用 `ImageEditorSession.applyBrushPreset`
  `:829-839`。
- 无用户预设 Store/Codable/导入导出/保存当前笔刷 UI；
  harness 只断言固定 8 个 `tests/main.swift:19099-19104`。
- 结论：固定预设 EXISTS；自定义预设 MISSING。
- **报告依据**：v0.9.8 backlog 点名“自定义画笔预设（固定列表
  `ImageBrushSettings.swift:78-104`；S）”；本版只做参数预设，不做纹理/材质
  导入。
- **细节补充**：
  - 预设字段与 `ImageBrushSettings` 全字段一致（size/hardness/spacing/flow/
    roundness/angle/smoothing/pressureSize/pressureFlow 等）；不含前景色/
    工具/图层，套用时只改画笔参数。
  - 同名覆盖保留 id（UI ForEach 稳定）；内置 8 个只读，用户预设可改可删；
    cap 50，超限拒绝并提示；空名/纯空白拒绝。
  - 保存时从 session 当前画笔捕获（不是选中图层）；应用时写回 session 并
    走 `applyBrushPreset` 同路径，保证绘制引擎参数一致。
  - UI：画笔工具条 Presets 菜单分 “Built-in / My Brushes”；Save Current
    Brush… 弹名称输入；Delete 需确认。桥 `brushpreset op=save|list|apply|
    delete` 与固定 id 兼容（`id` 优先，用户预设名不覆盖内置 id）。
  - 旧数据无 `imagepro.brushPresets` → 空列表；坏 JSON → 空列表 + 日志，
    不崩溃。

**设计契约**：
- `ImageBrushPreset`（Codable：id/name + `ImageBrushSettings` 全字段，不含
  颜色/工具/图层）；Store `ImageBrushPresetStore`（DiskStore
  `imagepro.brushPresets`，同名覆盖、空名拒绝、cap 50）。
- `ImageBrushSettings` 增加 Codable/Equatable（若尚未）；从 session 当前
  画笔设置捕获，应用时写回 session 并 `applyBrushPreset` 同路径。
- UI：画笔工具条 Presets 菜单新增「Save Current Brush…」「Manage/Delete…」；
  用户预设与内置预设分组显示；保存弹名称输入。
- 桥：`/image/edit` 现有 `brushpreset` 扩展 `op=save|list|apply|delete`（name），
  与固定预设 id 兼容；`GET /image/state` 回显 userBrushPresets（名称/id）。
- 不做：笔刷纹理/材质导入、压感曲线编辑器、跨设备同步。

**实现拆解**：Model/Core（捕获/应用/校验）→ Store → UI 菜单 → 桥 → harness/E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 捕获/应用只改画笔字段；同名覆盖保留 id；空名/超限拒绝；Codable 往返 |
| 定向 E2E | 改 5 个参数 → 保存 → 重置 → 应用 → state 参数一致；删除后不可应用；
  内置 8 个预设不回归 |
| 回归 | 画笔绘制/压感/橡皮/涂抹；`imagepro` 既有套件；Agent `brushpreset` |

**风险**：用户预设与内置同名——分层显示（内置只读、用户可删）；参数越界——
应用时 clamp；旧数据无 Store 文件——空列表。

**依赖**：ImageBrushSettings/ImageEditorSession/ImageEditorView。

## 七、办公能力

### 1. PPTX 表格单元格文字编辑（P1 · M）

**用户场景**：演示文稿里的数据表需要改几个数字/文字；现在只能改普通形状
段落，表格（`p:graphicFrame/a:tbl`）在编辑器里完全看不到，只能回 PowerPoint。

**现状依据（MISSING）**：
- `PptxTextCore` 明确只扫 `p:sp`，表格/图表/SmartArt 是 `p:graphicFrame`，
  不在范围：`Features/Office/PptxTextCore.swift:5-8,39`。
- `PptxTextPatcher` 只替换 slide/notes 的 `p:sp` 段落：
  `PptxTextPatcher.swift:27-49,52-104`；编辑器 sheet 只列 `p:sp`：
  `PresentationTextEditorSheet.swift:112-132`，保存 `:151-173`。
- 读取大纲会遍历所有 `a:p`，所以表格文字可能在只读大纲里出现；编辑面
  MISSING；E2E 断言表格文字不在可编辑列表、文件中原样保留：
  `tests/pptx-edit-e2e.py:122,144`。
- 结论：表格只读/保留 EXISTS；表格编辑 MISSING。
- **报告依据**：`docs/OFFICE-SUPPORT.md` 明确“组合形状只读，表格/图表/
  SmartArt 不改”；v0.9.8 backlog 点名“PPTX 表格单元格文字编辑
  （`PptxTextCore.swift:40-85` 只扫 `p:sp`；表格编辑 M）”。本版只扩到标准
  `a:tbl` 单元格文字，不碰图表/合并布局/样式。
- **OOXML 细节**：
  - 解析 `p:graphicFrame/p:graphic/a:graphicData/a:tbl` 的 `a:tr/a:tc`；
    每个 cell 的 `a:txBody/a:p` 可有多段；记录 `gridSpan/rowSpan/hMerge/
    vMerge` 与 `a:tcPr`。
  - 可编辑条件：普通 cell、非合并、非空 `<a:t>` 可替换；合并 cell 标
    `merged`，图表/SmartArt/嵌套表标 `unsupported`，只读并给原因。
  - 替换只改目标 `a:t` 文本：保留首个 run 的 `a:rPr`，多余 run 清空；空
    cell 插入一个 run；`a:tcPr`/边框/填充/对齐/列宽/行高原样。
  - 表格/行列不增删、不重排；编辑后 zip 重打包，其他 part 逐字节保留；
    写 `.pptx.bak` 后原子替换，`unzip -t` 校验。
  - UI “Edit Text…” 增加 Tables 分组：slide/table/row/col + 文本；点击
    编辑单格；只读格显示原因。Agent `editDocument` 增加
    `pptxTable {slide,table,row,col,value}`。
  - 错误：`table not found`、`cell is merged`、`cell text is not editable`
    （图表/嵌套）。
- **测试补充**：2×2 表 + 合并单元格 + 两段文本；改一格后 XML 断言只变目标
  `<a:t>`；`a:rPr`/`tcPr`/其他 cell 不变；`.bak`/`unzip -t`；PowerPoint/
  Keynote 可打开（结构校验）；`pptx-edit-e2e` 非表格路径不回归。

**设计契约**：
- 新增 `PptxTableCore`（Foundation-only）：
  - 解析每个 slide 的 `p:graphicFrame/a:graphic/a:graphicData/a:tbl`，
    输出 `Table {slide, index, rows, cols, cells[{row,col,text,paragraphs,
    merged, editable}]}`；跳过嵌套表格/图表/SmartArt。
  - 单元格编辑：只替换 `a:tc/a:txBody/a:p` 内 `<a:t>` 文本（保留首个 run
    `a:rPr`，清空多余 run），保留 `a:tcPr`/边框/填充/合并属性；合并单元格
    （`gridSpan`/`rowSpan`/`hMerge`/`vMerge`）标只读并给出原因；空单元格
    插入 run。
  - 表格整体顺序/行列不重排；只改文字，不增删行列（首版）。
- `PptxTextPatcher` 扩展表格替换：按 slide part + table index + row/col
  定位；zip 重打包、`.bak`、`unzip -t` 同现有约定。
- UI：演示文稿「Edit Text…」sheet 增加 "Tables" 分组，按 slide/表格/行/列
  列出单元格文本；可编辑单元格进入编辑，合并/图表只读并标原因；
  `editDocument` 支持 `pptxTable {slide,table,row,col,value}`（或复用
  `paragraph` 路径但明确表格 id）。
- 桥：`GET /presentation/tables?path=`、`POST /presentation/tables/edit`
  （或扩展 `/document/pptx`）；错误信息明确"merged cell/table not found"。
- 不做：表格增删行列、合并拆分、样式编辑、图表数据编辑；只做单元格文字。

**实现拆解**：Core 解析/定位/替换 → Patcher 写回 → UI 列表/编辑 →
桥/Agent 工具 → E2E。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 表格解析行列/合并标记；替换只改目标 `<a:t>`；`a:rPr`/`tcPr` 保留；
  合并单元格拒绝；坏 XML 不崩 |
| 定向 E2E | fixture 含 2×2 表格 + 合并单元格 → 改一格 → 文件文本变化、
  样式/边框/其他格原样；`.bak` 生成；`unzip -t` 通过；UI 列表包含表格 |
| 回归 | `pptx-edit-e2e` 的非表格路径；普通形状/备注编辑；文件可被
  PowerPoint/Keynote 打开（结构校验） |

**风险**：OOXML 表格命名空间/嵌套复杂——只支持标准 `a:tbl`，其余跳过；
合并单元格布局易错——首版只读；写回破坏格式——只替换文本节点 + 保留
rPr/tcPr，写前 `.bak` + 写后 zip 测试。

**依赖**：PptxTextCore/PptxTextPatcher/PresentationTextEditorSheet/
PresentationViewerView。

## 八、贯穿：可靠性与可发现性

### R1 更新 beta 渠道（S/M）

- 现状：`UpdateChecker` 只查 `releases/latest`：`App/UpdateChecker.swift:676-678`；
  解析 tag/assets `:784-801`；`UpdateVersion` 显式忽略 beta/build 后缀
  `App/UpdateVersion.swift:12-22`；全仓无 channel/prerelease/staged；回滚/验签
  已齐（`UpdateChecker.swift:328-413`、`UpdateRollbackCore.swift`）。
- **报告依据**：v0.9.8 backlog 点名“更新 beta 渠道/灰度（审计 C：无
  channel/staged；S/M）”；本版只做渠道，不做灰度比例。报告 §7 的“更新失败
  回滚成功率”继续作为验收信号。
- **渠道语义**：
  - `stable`（默认）：现有 `releases/latest` 行为不变；忽略 prerelease。
  - `beta`：GitHub `releases?per_page=20`，取非 draft 的最新 prerelease
    （tag 形如 `v0.9.10-beta.1`）；若 prerelease 不比已装版本新，不提示。
  - 切回 stable：只接受正式版；不会自动把 beta 降级到较旧 stable；提示
    “继续使用当前 beta 直到下一个正式版”并保留手动回滚。
  - 版本排序：semver `major.minor.patch` + prerelease 序列（`beta.2` >
    `beta.1`；prerelease < 同版本正式版）；`v` 前缀、build 后缀忽略但记录。
  - 资产：beta release 仍必须有相同 arch 资产 + SHASUMS + 验签；beta 不改变
    `UpdateFeedCore` 的 URL 构造与回滚。
  - 频率/限流：beta 检查沿用现有定时；GitHub API 失败回退 atom/stable，不
    报“无更新”假成功。
- **UI/桥**：设置 ▸ 系统更新行新增 Stable/Beta 选择 + 当前渠道/最近检查；
  `GET /update` 回显 `channel/lastCheckChannel/betaAvailable`；
  `POST /update/channel {channel}`；切渠道立即触发一次检查（可取消）。
- **观测**：日志 `update channel=`；beta 安装失败/验签失败进既有诊断。
- 契约：新增 `UpdateChannelCore`（Foundation-only）解析 semver + prerelease
  （`v0.9.10-beta.2` 的排序：beta.1 < beta.2 < 正式）；设置 ▸ 系统更新行新增
  Stable/Beta 选择（`update.channel`，默认 stable）；Beta 查
  `releases?per_page=20` 取最新 prerelease（排除 draft），stable 仍走 latest；
  切换回 stable 只在有更新的正式版时提示（不会把 beta 自动降级）。下载/验签/
  回滚/差量完全复用现有链路；资产命名不变。
- 桥：`GET /update` 回显 `channel`；`POST /update/channel {channel}`；E2E 用
  假 feed 验证 stable 忽略 prerelease、beta 看到；harness 版本排序。
- 不做：灰度百分比/staged rollout（留 0.9.10）、自动降级、beta 与 stable
  不同资产。

### 可发现性

- 新设置项进 `SettingsSearch`：PWA 安装、Guest Window、Wake for Scheduled
  Tasks、Update Channel。
- 新工具进 `toolDefs`：listProfiles/switchProfile、undoPageEdit；能力页自动
  计数。
- 新桥端点进 `ep()` 与 `tests/check-routes.py` 清单：`/webapps/manifest`、
  `/guest/window|end`、`/profiles/open-*`、`/page/undo-edit`、`/app/wake*`、
  `/video/... sources`、`/image/edit brushpreset`、`/presentation/tables*`、
  `/update/channel`。
- What's New ≥3 条（关闭后唤醒、PWA/访客、Agent 档案定向/表单撤销、专业三件）。
- 三语 + AX labels；新菜单项/按钮有 help。

## 可选轨道

- **⑩ DPP**：本版做「自动检查更新」小项——现有手动检查器
  `Features/Agent/PageProtocol/DPPAdapterUpdates.swift:8-60` 已能查版本/差异，
  但 `checkAll()` 无调用点；新增设置开关 + 每日一次后台检查，发现更新只发
  通知/标记，不自动安装；桥回显 `lastCheck`。不改变供应链校验。
- **⑪ Website**：发版日按 checklist 更新版本/下载/SHASUMS/What's New；
  新增 FAQ 两条：「应用关闭后任务如何运行/不保证什么」「PWA 安装与 Web App
  窗口的区别」；sitemap/llms 同步。不做独立 changelog 页面（首版）。
- **⑫ desire-tools**：本版无 Rust 变更。候选 DoH 解析器（代理层 M）、新格式
  提取器留 0.9.10；本版不占 Rust 轨。

## 兼容与迁移矩阵

| 旧数据/旧行为 | 本版处理 | 失败/回退 |
|---|---|---|
| 旧 `WebApp` JSON（无 manifest 字段） | 新字段全部 Optional；打开/列表按旧值工作 | 升级后首次安装同 URL 才写 manifest 快照；旧应用不重装 |
| 旧 `.dtl` 工程（无 `sources`） | 打开时从 clips `sourceURL` 去重重建媒体池 | 保存前不写盘；缺失文件标 Missing，不删片段 |
| 旧 `imagepro.brushPresets` 不存在/坏 JSON | 空用户预设列表 + 内置 8 个照常 | 日志记录坏文件，不阻塞编辑器 |
| 旧 `update.channel` 不存在 | 默认 stable，行为与 v0.9.8 相同 | 用户手动切 beta 才变 |
| 旧 `app.wakeAgentEnabled` 不存在 | 默认 false；不写 LaunchAgent | 用户开启才注册；关闭即删 |
| 旧访客/无痕标签 | 访客窗口不参与会话恢复；普通无痕标签行为不变 | 强杀后只清 guest 临时目录，不碰普通会话 |
| v0.9.8 已有启动补跑 | 保留；wake 与补跑按 RunRecord/scheduledFor 去重 | 唤醒失败回落补跑 |
| 旧 PPTX 表格 | 仍只读/原样保留；进入 Tables 列表只读并标原因 | 合并/图表/嵌套不写，文件不变 |
| 旧 WebApp 启动器/窗口 frame | 不改存储键/路径；manifest 安装复用同一 launcher | 图标下载失败回退 favicon，不破坏 launcher |

## 观测与指标

每项都要有“做没做成”的可观测面，不能只靠 UI 看起来对：

| 子系统 | 桥/日志 | 指标 | 失败口径 |
|---|---|---|---|
| PWA | `GET /webapps/manifest`、`GET /webapps`、`POST /webapps/install`；`Log.webapp` | 安装尝试/成功/无 manifest 回退/跨源拒绝/图标回退 | 失败返回可读 `warnings`；不写半成品 WebApp |
| 访客 | `/state.guest`、`/guest/window|end`；`Log.guest` | 开窗数/清理 removedBytes/cleanupFailed | 清理失败保留窗口并报错，不假报成功 |
| 档案定向 | `/profiles/open-tab|window`、`/profiles`；`Log.profile` | 目标解析失败/新窗 pending 超时/跨档拒绝 | 不回退 Default；错误列出可用档案 |
| 表单撤销 | `/page/undo-edit`、`/page/edits`；`Log.pageedit` | restored/skipped/conflicts/敏感字段跳过 | 无条目/受控组件拒绝要报 conflicts，不静默 |
| 定时唤醒 | `/app/wake*`；`Log.wake`；RunRecord `wake` | registered/fired/skipped/error、nextFire、lastRun | launchctl 失败 → `lastError` + 应用内调度 |
| 素材池 | `/video/state.sources`、`/video/source/*`；`Log.video` | sources 数/missing/relink 成功 | relink 失败不改时间线；缺失不删引用 |
| 画笔预设 | `/image/state.userBrushPresets`、`/image/edit brushpreset`；`Log.image` | 保存/应用/删除/上限拒绝 | 坏文件空列表；同名覆盖保留 id |
| PPTX 表格 | `/presentation/tables*`；`Log.pptx` | 表格数/可编辑格/合并拒绝/写回成功 | 合并/图表只读；写前 `.bak`、写后 `unzip -t` |
| beta 渠道 | `/update.channel`、`/update`；`Log.update` | channel/lastCheckChannel/betaAvailable/失败原因 | API/资产失败回退 stable，不伪造“无更新” |

统一日志 category 建议：`me.siwi.Desire` 下的 `webapp`/`guest`/`profile`/
`pageedit`/`wake`/`video`/`image`/`pptx`/`update`；关键状态 info，失败 error，
launchctl/文件清理失败 fault。桥状态只返回可序列化的摘要，不返回页面正文/
表单值/任务正文。

## 安全、隐私与失败边界

- **App Sandbox 仍关闭**（有意）：本版不新增 entitlement、不重开沙盒；新增的
  文件/LaunchAgent 写权限靠应用层路径校验。
- **PWA manifest 是不可信输入**：名称/颜色/图标 URL 都清洗；manifest fetch
  不带页面 cookie；图标只落 `WebApps/icons`；跨源 start_url/scope 拒绝。
- **访客不做指纹伪装**：不注入 canvas/WebGL/navigator spoof；只保证数据隔离
  与关闭清理，避免给用户“反指纹”的错误安全感。
- **表单 journal 只存内存**：密码/支付/OTP/hidden 不记录值；不把 values 写
  日志/桥响应；用户手动改过的字段不覆盖。
- **唤醒不执行任意命令**：LaunchAgent 只启动 bundle 固定参数；不接受任务
  正文/用户输入拼进 plist；仅 /Applications 正式包注册。
- **PPTX XML 不可信**：只替换文本节点，不解析外部实体（XMLParser 默认）；
  写前 `.bak`、写后 zip 校验；合并/图表不写。
- **beta 不降低安全**：prerelease 仍走现有 SHA-256 + codesign 验签 + 同身份
  校验；验签失败不安装、不自动回滚。
- **失败边界**：每一项都有降级路径（见各条“风险与回退”），不允许“看起来
  成功但实际没做”（PWA 图标失败、访客清理失败、唤醒注册失败、撤销冲突、
  relink 失败都必须可见）。

## 开关与默认值

| 能力 | 默认 | 开关/存储 | 说明 |
|---|---|---|---|
| PWA manifest 安装 | 开（入口仍在） | 无新全局开关 | manifest 缺失自动回退手工安装 |
| 访客窗口 | 入口可见，按需打开 | 无持久开关 | 不占普通窗口；关窗即清 |
| Agent 档案定向 | 工具可用 | 无新开关 | 只在显式 `profile` 参数时生效 |
| 表单撤销 | 开 | 无新开关 | 仅 Agent 表单编辑记录；无条目时不显示 Undo |
| 定时唤醒 | **关** | `app.wakeAgentEnabled` + Background 设置 | 仅 /Applications；默认不写 LaunchAgent |
| 素材池持久化 | 开 | 随工程 | 旧工程自动重建；不新增全局开关 |
| 自定义画笔预设 | 开 | `imagepro.brushPresets` | 内置预设只读 |
| PPTX 表格编辑 | 开 | 无新开关 | 合并/图表只读 |
| beta 渠道 | **stable** | `update.channel` | 切 beta 需用户显式选择；可切回 |

## 报告未覆盖、但本版必须守的回归

- **分栏/全屏/窗口几何**：PWA 独立窗口/访客窗口不改变现有 `WebViewContainer`
  全屏规则；不做 webview frame 手动改动（AGENTS.md 视频全屏禁令）。
- **设置行窄窗**：新增更新渠道/唤醒开关放进现有 `SettingsRow` 的 footer/尾部
  约束，不用 5 个胶囊压垮窄窗（v0.9.2 件 14）。
- **本地化/AX**：所有新菜单/按钮/说明三语；图标按钮有 help + AX label；`SettingsSearch`
  能搜到 PWA/Guest/Wake/Update Channel。
- **桥/工具登记**：新端点必须进 `ep()` 与 `tests/check-routes.py`；新工具进
  `toolDefs` 与 `tests/fixtures/tool-names.txt`；`check-targeted.py` 引用有效。
- **用户数据**：测试夹具只写临时目录/dataDir；不按内容搜索删用户会话；访客/
  唤醒测试不真注册系统登录项/LaunchAgent（用模拟端点/临时 plist 校验）。

## 统一验证矩阵

| 条目 | harness | 定向 E2E | 回归/性能 |
|---|---|---|---|
| ①-1 PWA | manifest/URL/scope/icon/旧解码 | webapp-manifest | webapp-window/launcher |
| ①-2 访客 | 会话生命周期（若抽 Core） | guest-window | 无痕/档案/同步/历史 |
| ②-1 档案定向 | 名称/ID 解析/冲突 | profile-target | 现有 profile/offscreen |
| ③-1 表单撤销 | journal 栈/敏感过滤 | page-edit-undo | preview/selection undo |
| ④-1 定时唤醒 | nextFire/plist/清理 | wake-schedule（模拟） | 190 调度/常驻/作业恢复 |
| ⑤-1 素材池 | 旧工程/编解码/重建 | videopro 素材池节 | videopro 既有 202 项 |
| ⑥-1 画笔预设 | 捕获/应用/覆盖/上限 | imagepro 画笔预设节 | imagepro 既有套件 |
| ⑦-1 PPTX 表格 | 解析/替换/合并拒绝 | pptx-table | pptx-edit 非表格 |
| R1 beta 渠道 | semver prerelease | update 扩展 | 更新全量/差量/回滚 |
| ⑩ DPP 自动检查 | — | dpp-adapter 扩展 | DPP 手动检查 |
| ⑪ Website | — | 发版清单 | 站点版本/FAQ/sitemap |

## 批次与依赖

1. **批 A（浏览器）**：①-1 PWA、①-2 访客窗口。WebApp 壳/独立 store 已有，先
   做 manifest Core，再接安装面板；访客复用 incognito store 与窗口角色。
2. **批 B（Agent/融合）**：②-1 档案定向、③-1 表单撤销。先做 profile 解析与
   `newTab` store 传递，再做新窗 pending profile；表单撤销先做 journal Core
   与 JS snapshot，再埋点/工具/桥。
3. **批 C（关得掉）**：④-1 定时唤醒。依赖 AgentScheduler/PageWatchStore 的
   due 入口；先 Core/plist，再 `--wake-due` 启动分支，最后设置/桥/手动验证。
4. **批 D（专业）**：⑤-1 素材池、⑥-1 画笔预设、⑦-1 PPTX 表格；彼此独立。
5. **批 E（可靠/发版）**：R1 beta 渠道、⑩ DPP 自动检查、可发现性、What's New、
   Website、190、Release clean、perf、发版记录。

依赖细节：① 复用 `WebAppStore`/`WebAppLauncherInstaller`；② 复用
`ProfileStore`/`WindowBrowsingContext`；③ 复用 `form-fill-edit.js`/
`FormFillPreviewStore`；④ 复用 `AgentScheduler`/`PageWatchStore`/
`AppDelegate.requestTerminate`；⑤ 复用 `TimelineCore.Project`/SourceMedia；
⑥ 复用 `ImageBrushSettings`/`ImageEditorSession`；⑦ 复用
`PptxTextCore`/`PptxTextPatcher`；R1 复用 `UpdateChecker`/`UpdateFeedCore`/
`UpdateRollbackCore`。

## 发版闸门（v0.9.9 建议）

- harness 全绿；每项定向 E2E 全绿；三语齐全；What's New `--require 0.9.9`；
- Release clean 零警告；`cargo fmt/clippy/test` 全绿（本版无 Rust 变更，仍跑
  门）；Rust 若推送则扫 `gh run list`；
- 190：本版改浏览器/Agent/调度路径（PWA/访客/档案/表单/唤醒），发版前跑一次
  191/191，记录墙钟（目标 ≤10 分钟）；
- perf-probe 7/7（Release 口径）；agent-eval 现有用例全过，新增工具（listProfiles/
  switchProfile/undoPageEdit）至少各一条只读/干跑用例；
- 网站 0.9.9 版本/下载/SHASUMS/sitemap/llms/FAQ 对齐；生产托管同步提醒；
- tag 由云端全绿创建；发版后 `git fetch --tags`、核资产/差量、docs 回填。

## 已验证 backlog（不进本版，留候选）

- 拼写检查（WKWebView 无公开 spellcheck API，需 JS/NSSpellChecker 叠层 spike）。
- Secure DNS / DoH（代理层 M；系统级需 NEDNSProxyProvider，L）。
- 迁移向导补全（自动填充/支付卡/设置；Chrome cookies 加密无法导入）。
- 下载信誉/恶意扫描（无云端源；可接 VirusTotal? 需 key 与商业许可）。
- 任务成本预演（用户价目表已有；pre-run chip S/M）。
- 第一方 MCP 连接器预设（generic OAuth 已有；目录 S）。
- 跨源 iframe 通用读取（需 host frame API/DPP；M）。
- DPP 页面动作撤销（adapter 无 inverse 契约；需 spec）。
- 更新灰度比例/staged rollout（beta 渠道之后再）。
- 诊断上传后端（opt-in；需服务端与隐私页）。
- AutomationServer 拆域（15,989 行/699 文档路由；内部债）。
- ImagePro 图层多选/对齐分布（需多选架构，M）。
- VideoPro ducking 参数 UI、导出预设分享 UI（S）。
- DOCX 页眉页脚写回（Rust 已读；写回 M）。
- xlsx 本地公式求值（明确不做）。
- PSD 导出/CMYK（M/L）。
- 独立后台 helper/launchd 常驻（本版只唤醒隐藏实例）。
- 日语 UI（6k+ 键，L）；DRM/Widevine；Windows/iOS 独立浏览器；直接发送。

## 已拍板（2026-12-09）

1. **关闭后执行：做**。LaunchAgent 单次唤醒隐藏实例；不常驻独立进程；
   睡眠/关机不保证；仅 /Applications 正式包；默认关、可一键清除。
2. **浏览器：PWA + 访客模式**。PWA manifest 安装 + 整窗访客会话；
   拼写检查留 spike（WKWebView 无公开 spellcheck API），DoH 留 0.9.10。
3. **专业编辑器：Video 素材池 + PPTX 表格 + ImagePro 自定义画笔预设**。
   图层对齐/分布需要新增多选图层架构，留 0.9.10；Video ducking 参数 UI/
   导出预设分享 UI 留 0.9.10。
4. **可靠性 R1：更新 beta 渠道**。stable/beta 选择 + GitHub prerelease 解析；
   不回退验签/差量/回滚；灰度比例与诊断上传后端留 0.9.10。
