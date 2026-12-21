# v0.9.47 规划稿（2026-12-21）—— 用得顺 · 查得清 · 补得全

> **状态**：**已发版（2026-12-22，tag `v0.9.47` → `caa8dc4d` / 构建 **688**；闸门回执 `eb63ffae`；`release/v0.9.47` 已合回 main 并推送）**。分支 `feat/v0.9.47`（基线 `main` / `29620c30`）八主题八项 + 贯穿 ⑩ U-01 全部落地并通过发版：规划 `14ee9b1b` → `7e67b60b`(U-01A) → `10f1bb92`(B-21) → `12e73f1b`(A-17) → `d12d0769`(F-17) → `8eedff03`(I-18) → `d495096f`(V-19) → `ed4f3600`(O-20) → `cc51a675`(P-18) → `72599f6f`(W-19) → `767d92e6`(U-01B) → `559b8462`(接线) → `ce860f45`(文档) → `8316824b`(What's New 0.9.47) → `eb63ffae`(闸门回执) → `caa8dc4d`(release freeze)。harness **10476/0**、本地化 **10704** 键、What's New **53** 个版本记录最新 **0.9.47**、Release 增量构建/冒烟 **48/48**、Rust 闸门全过、双架构 Release 各 **0 警告** 并以 Apple Development 新证书 `9243E9F9…` 签名上传（资产/SHA 见 §18）。
> **基线**：`main` / `29620c30`。**v0.9.46 已发版**（2026-12-21，tag `v0.9.46` → `e9e97137` / 构建 **687**；闸门回执 `c81d614b`；harness 10351/0、本地化 10591 键、八项 E2E 190/190；见 [ROADMAP-0.9.46-PLAN.md](ROADMAP-0.9.46-PLAN.md) §16/§17）。**当前 `main` 另含四项 v0.9.46 之后的未发版改动**：Web App 启动器独立兜底图标（`2674cfc7`）、Web Apps 管理器/Manifest 更新页重做（`9eaf43e9`）、共享 Sheet 组件与首批 6 个弹窗迁移（`03c811d7`）、CLI/Sheet 规划输入（`29620c30`）；当前基线 harness **10355/0**、本地化 **10595** 键、定向登记 **385** 面、`CHANGELOG.md [Unreleased]` 已记三项用户可见改动（见 §10）。
> **参考分析**：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) 候补池（§2.9 未取候选 + §2.11 用户输入）、[ANALYSIS-THEMES-2026-12-16.md](ANALYSIS-THEMES-2026-12-16.md) 及七份主题分析、[OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md](OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md)、[VIDEOPRO-PROFESSIONAL-UPGRADE.md](VIDEOPRO-PROFESSIONAL-UPGRADE.md)、[APIDEBUG-IMPROVEMENTS.md](APIDEBUG-IMPROVEMENTS.md)。分析/候补只作取项辅助，不是事实结论或范围约束。2026-12-21 对 `main` `29620c30` 重新逐项 grep/读码复核，纳入并引用候选 ID：**B-21、A-17、F-17、W-19（新增候补）、V-19、I-18、O-20、P-18、U-01**。
> **版本号规则**：0.9 段内按 patch `0.9.47` 排；每项独立提交/独立构建；不推送、不合 main、不发版直到用户明确说「发」。
> **主题**：八主题各 1 项（① B-21 / ② A-17 / ③ F-17 / ④ W-19 / ⑤ V-19 / ⑥ I-18 / ⑦ O-20 / ⑧ P-18）+ 贯穿 ⑩ **U-01 Sheet 统一视觉体系**（用户明确输入，含新 Sheet 原生接入与 12 个现有高流量 Sheet 迁移）。可选轨道：⑪ 由 F-17 承担本轮 DPP 盘点；⑫ Website 无改版；⑬ desire-tools 本版无 Rust 改动。
> **交付清单（目标；实测数字落地时回填 §17）**：
>
> | # | 主题 | 条目 | 量级 | 定向检查（新增） |
> |---|---|---|---|---|
> | 1 | ① 浏览器基础 | **B-21 `desire` 命令行工具**（P0 旗舰） | L | harness `CLIContractCore`；E2E `desire-cli` |
> | 2 | ② Agent 基础 | **A-17 月度用量/成本报告与本地导出核验** | M | harness `MonthlyUsageReportCore`；E2E `monthly-usage-report` |
> | 3 | ③ 融合 | **F-17 DPP 生效声明来源/优先级检查器** | M | harness `DPPProvenanceCore`；E2E `dpp-provenance` |
> | 4 | ④ 自动化 | **W-19 任务/工作流配置迁移包（预览/脱敏/冲突）** | M | harness `AutomationPackCore`；E2E `automation-pack` |
> | 5 | ⑤ VideoPro | **V-19 工程内自定义调色 Look 预设库** | M | harness `ColorLookCore`；E2E `video-color-look` |
> | 6 | ⑥ ImagePro | **I-18 单图导出水印与实时预览** | M | harness `ImageWatermarkCore`；E2E `image-export-watermark` |
> | 7 | ⑦ 办公能力 | **O-20 PPTX 插入文字页** | S–M | harness `PPTXTextSlideCore`；E2E `pptx-text-slide` |
> | 8 | ⑧ 运营能力 | **P-18 实验决策证据快照与本地决策历史** | M | harness `PromotionExperimentDecisionCore`；E2E `promotion-experiment-decisions` |
> | 9 | 贯穿 ⑩ 可发现性 | **U-01 Sheet/弹窗统一视觉体系（二批迁移 + 新 Sheet 接入 + 防回归）** | L | `check-sheet-scaffold.py`；E2E `sheet-design` |
>
> **最终闸门（已通过，2026-12-22；实际数字见 §17/§18：harness 10476/0、本地化 10704、What's New 53 条最新 0.9.47、闸门回执 eb63ffae、双架构各 0 警告）**：`bash tests/run.sh`（目标全绿，新增断言约 70–90）；9 个新定向套件 + 相关回归面；`tests/run-190.sh` **一次**（B-21 改启动/深链/控制面路径）、`tests/agent-eval.py` **一次**（无新工具名，但启动与工具描述路径有改动）；本地化三语覆盖/格式/冲突检查；What's New ≥3 条三语；`scripts/release-gates.sh 0.9.47` Release 增量构建 + 冒烟；双架构 Release clean（警告仅记录不阻塞）；无 Rust 改动（`release.sh` 仍跑 `scripts/check-rust.sh`）。数字发版后回填 §17/§18。
> **不做**：不新增同步域（服务端 19 域白名单固定）；不新增 Agent 工具名/`toolDefs` 数量（V-19 仅在既有 `videoEditor` 工具动作说明追加 `colorlook` op，若实现阶段评审认为不必暴露给 Agent 则只留 `/video/edit` 桥与 UI）；不改 DPP 协议/schema/合并优先级；不做 XLSX 工作表管理（O-19，结构前置未评估完）；不做书签健康重定向预览（B-18）；不把剩余 150+ 旧 Sheet 一次性全迁；不做 CLI 新窗口/通用 raw API 代理/远程控制；不做 Website 改版；不新增 Rust extractor；不重开 App Sandbox；不改更新/签名体系（仅把 CLI helper 纳入现有签名链路）。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| # | 主题 | 基线成熟度（2026-12-21） | 本版落点 | 下一版候补 |
|---|---|---|---|---|
| ① | 浏览器基础能力 | 高（标签/会话/下载/隐私/WebApps/悬浮球完整） | **B-21** `desire` CLI：把已有浏览器与受控本机控制带到终端；**U-01** 把高流量弹窗统一到共享 Sheet 体系（贯穿 ⑩ 落点） | B-18 书签健康重定向预览/批量更新/撤销；CLI v2（新窗口、更多只读查询） |
| ② | Agent 基础能力 | 高（会话/记忆/技能/档案/预算/轨迹；统计页只有 7/30 天滚动窗） | **A-17** 自然月用量/成本报告 + CSV/JSON/manifest 导出与只读核验 | A 系候补（见 BACKLOG §2.10） |
| ③ | 浏览器 + Agent 融合 | 高（DPP L0–L3/适配器/事件/审批/预检/Studio；来源与遮盖不可见） | **F-17** 只读来源/优先级检查器（DevTools + `/protocol/inspect` 增量字段；不改合并语义） | 后续 DPP/融合候补（见 BACKLOG §2.9/§2.11） |
| ④ | 浏览器替人干活 | 高（任务/工作流/队列/运行归档/配置历史；独立迁移只有旧任务 JSON 与全量备份） | **W-19** 任务 + 工作流配置迁移包：脱敏白名单、manifest 校验、预览/冲突、导入默认禁用 | W-07 持久 Webhook 投递/幂等（门槛暂缓）；更多自动化候选（BACKLOG §2.4） |
| ⑤ | VideoPro | 高（多轨/调色/LUT/预设包/范围导出/专业化两批；调色无自定义 Look 库） | **V-19** 工程内自定义调色 Look：保存/命名/管理/应用/随 `.dtl` 与 `.dtlpack` 重开 | VideoPro 专业化后续路线（实时效果帧管线/虚拟化/专业工具事务等） |
| ⑥ | ImagePro | 高（画布/图层/导出选项/水印渲染器；单图导出 UI/桥未接水印） | **I-18** 单图导出水印 + 实时预览（复用 `ImageWatermarkRenderer`，raster 格式） | ImagePro 候补（BACKLOG §2.6） |
| ⑦ | 办公能力 | 高（PPTX 查看/改字/图片页/结构操作/批注/裁剪；缺纯文字页插入） | **O-20** PPTX 插入文字页（标题+正文要点，选位置，绝不覆盖源文件） | O-19 XLSX 工作表新增/复制/重命名/删除/重排（先做关系解析评估） |
| ⑧ | 运营能力 | 高（台账/实验/强指标/业务包/决策；实验结论只留最新值） | **P-18** 实验决策证据快照与本地决策历史（不可变、可核验、仅本地） | 运营候补（BACKLOG §2.8） |
| ⑨ | 可靠性与质量（贯穿） | 每版随交 | 所有项按五维证据验收；静态门 + 定向 E2E + 离线快照；发版走完整闸门 | 持续 |
| ⑩ | 可发现性（贯穿） | 每版随交 | **U-01** 共享 Sheet 体系扩展、12 个现有 Sheet 迁移、新 Sheet 全部用 Scaffold、静态防回退基线 | 剩余旧 Sheet 分批迁移 |

### 0.2 范围守卫与容量裁剪

- **必做（不可裁）**：B-21 CLI、U-01 Sheet 体系与迁移；两者是用户 2026-12-21 明确点名的下版输入。
- **八主题必做**：A-17、F-17、W-19、V-19、I-18、O-20、P-18（每主题 1 项，不静默缺席）。
- **可裁剪顺序（容量不足从后往前顺延，并在规划稿/发版记录写明）**：P-18 → V-19 → W-19 → I-18 → F-17 → A-17 → O-20。裁剪不得让八主题静默缺项；若某项顺延，须把该主题明确标注「顺延」并写原因，不可假装交付。
- **本版不做**：见头部「不做」；额外排除：CLI 自动改 shell PATH、CLI TCP 监听、CLI 通用执行 JS/页面文本/文件系统、U-01 第 3 批（Downloads/Bookmarks/Reader 等）留给后续；V-19 跨工程/全局 Look 库与导出包不在本版（先工程内闭环）；I-18 水印写入导出预设（仅本次导出状态）；W-19 覆盖同名现有项（只 skip/rename）；P-18 跨设备同步（不新增同步域，快照仅本地）。
- **容量评估**：9 项中 B-21/U-01 为 L，其余 M（O-20 S–M）；B-21 先做核心与离线命令、再做控制面与打包分步提交；U-01 先落共享组件/巡检基线再按三组迁移，避免所有项都等大重构。

### 0.3 已拍板 / 默认决策（未获回复按此执行）

- **用户 2026-12-21 拍板**：`desire` CLI 放进下个版本规划；很多弹窗风格各异/UI 潦草，统一优化；原文要点「好放到下个版本的规划里吧。然后还有很多弹窗 风格各异 UI 很潦草 看能否优化一下」「开始设计规划下个版本吧」。
- **CLI 形态（默认）**：原生 Swift 命令行工具 `desire`，**不依赖** `desire-tools` sidecar、不加 Rust 命令、不走 `desire-admin`；离线命令走 LaunchServices 指向自身伴生 app；控制命令走**独立 Unix socket + 0600 token**，**默认关闭**，显式在设置开启；**不**复用/静默开启 `--automation` 测试桥或 `--mcp-server`。
- **CLI 安装**：随 app 打进 `Contents/Helpers/desire`；`install-cli` / 设置页只创建指向 app 内二进制的软链接（默认 `~/.local/bin`，可指定目录），不自动改 shell 配置、不请求 sudo。
- **U-01 范围**：本版完成共享组件增强 + 12 个现有高流量 Sheet 迁移 + 6 个本版新 Sheet 直接接入 + 静态基线巡检；其余旧 Sheet 保留在基线中，后续批处理。
- **W-19 边界**：新 schema 的独立迁移包，**不替换**旧 `/agent/tasks/export|import`；只新增任务/工作流，冲突策略默认 `skip`、可选 `rename`（**无 replace**）；导入任务默认禁用；导入工作流 webhook 禁用、`offerOnVisit=false`、机器绑定字段剥离。
- **A-17 导出**：目录包（`manifest.json` + `report.json` + `report.csv`），只写新目录、不覆盖，提供只读 verify + UI 核验。
- **F-17**：只读观测；不改 DPP 合并结果、协议 schema、适配器选择顺序；不新增 Agent 工具。
- **V-19**：Look 属于工程（随 `.dtl`、`.dtlpack` 保存/迁移），不建全局库；允许保存当前 `ColorGrade`（含 LUT 引用）；旧工程无 Look 时编码字节不变。
- **I-18**：水印只用于 flatten 栅格导出（PNG/JPEG/WebP/HEIF/TIFF）；PSD/OpenRaster 明确禁用并解释；不改导出预设格式。
- **O-20**：文字页为纯文本（标题+正文要点），位置可选「末尾」或「某页之后」，输出新 `.pptx`，绝不覆盖源文件。
- **P-18**：决策历史仅本地 JSON 文件；随实验删除而清理；写入失败不静默改决策（先保全证据或明确报错回滚）。

### 0.4 开放问题（不阻塞按默认开工）

1. CLI 控制是否需要「锁定为只读（仅 status/tabs）」档位？默认不设，仅启用/关闭 + Rotate Token；后续可加。
2. CLI `open` 是否要 `--new-window`？默认本版不做；`open` 语义沿用外部链接新标签；如需新窗口后续加深层参数。
3. V-19 Look 是否在 v0.9.47 加入跨工程导出包？默认不做（先工程内 + `.dtlpack` 随工程迁移）。
4. U-01 是否同步迁移 `ImageExportOptionsSheet` 为 Sheet？默认由 I-18 直接替换成新的 `ImageExportSheet`（用 Scaffold），原 popover 退场；避免迁移两次。
5. W-19 导入任务是否保留原 `isEnabled` 状态？默认不保留：一律禁用，用户复核后手动启用。
6. P-18 实验删除是否保留历史？默认随实验删除清理（本地文件不成为孤儿）；如需长期归档可后续导出。

---

## 1. ① 浏览器基础 B-21：`desire` 命令行工具（P0 旗舰，L）

### 1.1 用户场景

- 终端用户/脚本：`desire open https://…`、「`desire search 关键词`」、「`desire internal apidebug`」直接在当前 Desire 打开/搜索/进内置页；不用查 URL scheme、不用 AppleScript。
- 开发者/自动化：在用户明确开启「命令行控制」后，用 `desire status/tabs/navigate` 查看窗口标签并导航；没开启时明确报「控制未启用」，绝不偷偷开放端口。
- 安装分发：Terminal 可执行 `desire install-cli`；设置页也能一键建软链接到 `~/.local/bin/desire`，换机器/更新 app 后链接仍指向 app 内 helper。

### 1.2 现状依据（2026-12-21 `main` `29620c30` 复核）

- **MISSING（用户 CLI）**：仓内只有 app 本体、Rust sidecar `desire-tools`（扩展宿主 stdin/stdout 协议）和服务端运维 `desire-admin`；`tools/` 是脚本探针，没有面向用户的 `desire` 可执行。
- **EXISTS（不直接复用的桥）**：自动化桥仅在 `--automation` 时启动，监听 `127.0.0.1:8799`，token 可选（默认 localhost 无令牌）——`AutomationServer.swift:13-21`、`:89-94`、`:127-147`；MCP 服务端仅 `--mcp-server`（8798）——`MCPService.swift:8-10`、`:74-79`。两者都不适合让 CLI 默认开启。
- **EXISTS（可复用的打开路径）**：`application(_:open:)` 接收外部网页/文件/`desire://` URL（`DesireApp.swift:333-372`）；`handleDesireURL` 缓冲深链并在窗口就绪后开新标签（`:477-503`、`:541-562`）；`InternalPageKind` 内置页列表（`InternalPages.swift:10-74`）；外部 web URL 在 `flushPendingOpenURLs` 走新标签（`DesireApp.swift:390-435`）。
- **EXISTS（数据根/鉴权/打包）**：`StorageRoot.directory` 支持 `--data-dir=` 隔离（`StorageRoot.swift:25-46`）；`BearerAuthentication.matches`（`BearerAuthentication.swift:3-13`）；`release-local.sh` 当前只校验主程序 + `desire-tools` 架构/签名（`:112-125`、`:178-180`），`sign-app.sh` 用 `codesign --deep`（`:49-50`），尚无 CLI 随包与显式 helper 签名/校验。
- **结论**：需要新增原生 CLI 目标 + 伴生 app 深链 + 独立受控本机 socket；**不**改既有自动化桥/MCP 默认行为。

### 1.3 设计契约

**产品形态**

- 新 Xcode command-line tool target `DesireCLI`，产物 `desire`；无 SPM/无第三方依赖；`Foundation + AppKit(NSWorkspace)`。
- 随 app 复制到 `Desire.app/Contents/Helpers/desire`；`Contents/MacOS/Desire` 主程序与 `desire-tools` sidecar 不动。
- 运行期通过自身可执行文件路径（解析符号链接）定位 `Contents/Helpers/desire` 所属的 `Desire.app`，读取其 `Info.plist` bundle id/版本；**绝不按 `/Applications/Desire.app` 硬编码**，也不调用 `open -a Desire` / AppleScript。
- 共享无业务核心：`apps/macos/Shared/CLIContractCore.swift`（Foundation-only；同时加入 `Desire`、`DesireCLI` 两个 target 与 `tests/run.sh` 的 SOURCES）：参数解析、URL/深链构造、控制路径推导、token 校验逻辑、socket 请求/响应编码、退出码、安装软链接；不引用 AppKit/SwiftUI。

**命令表**

| 命令 | 通道 | 语义 |
|---|---|---|
| `desire open <url\|absolute-or-tilde-path>` | 无桥（LaunchServices） | 仅接受 `http/https/file` 或存在的本地文件路径；直接以自属 app bundle 打开（新标签语义，沿用外部链接路径）；**拒绝** `desire://task/...` 等副作用深链（归类到 `internal` 且白名单校验）。 |
| `desire search <query...>` | 无桥（新深链） | 构造 `desire://cli/search?q=<percent-encoded>`；app 用当前设置的搜索引擎（`URLResolution.searchURL`）在新标签打开搜索结果。query 1…2048 UTF-8 字符，拒绝控制字符/空。 |
| `desire internal <page>` | 无桥（LaunchServices） | `page` 必须是 `InternalPageKind` 允许的 rawValue（如 `apidebug`、`videopro`、`tools`、`settings`、`history`、`downloads`、`bookmarks`、`passwords`、`plugins`、`agent`、`whiteboard`、`whatsnew`、`search`、`sync`、`research`、`artifacts`、`performance`、`capabilities`、`books`、`about`、`newtab`）；构造 `desire://<page>`，沿用 app 内置页新标签路由；未知页/`task`/`webapp` 拒绝。 |
| `desire version [--json]` | 纯本地 | 输出 CLI 版本、所属 app 版本/构建号/bundle id。 |
| `desire install-cli [--dir <dir>] [--force]` | 纯本地 | 默认 `~/.local/bin`；创建目录与指向真实 helper 二进制的软链接 `desire`；目标已存在：是自身软链接则成功幂等，是别的文件/软链接则退出 5，`--force` 仅替换软链接或普通文件（打印将替换路径）。不写 shell rc、不改 PATH。 |
| `desire status [--json]` | 本地 + 可选 socket | 读自身 app 版本/控制文件状态；若控制开启则经 socket 拿窗口/标签计数；控制未开也成功（exit 0），返回 `control.state = disabled/unreachable/ready`。 |
| `desire tabs [--json]` | 控制 socket | 需要控制已启用且 app 在跑；列出窗口与标签（无页面正文/无输入值/无 cookie）。 |
| `desire navigate <url\|path> [--tab <uuid>] [--window <sessionKey>] [--json]` | 控制 socket | 默认导航活动窗口的选中标签；`--tab` 按 UUID 精确指定；`--window` 指定窗口的选中标签；URL 解析与桥 `navigate` 同源（含 `desire://` 内置页、本地文件、搜索词回落）；返回 `tabID/navigatedTo`。 |

- 全局选项：`--json`（所有命令支持；`--json` 时 stdout 只输出一个 JSON 对象，错误也输出 `{ok:false,code,error}`）、`--data-dir <path>`（开发/封闭测试：控制路径/数据目录解析，不改 app 启动；默认用所属 app bundle id 对应的默认数据根）、`--help`、`--version`。
- 退出码：`0` 成功；`1` 操作/输入失败（非法 URL、IO、导航失败、pack/校验错误等）；`2` 用法/未知参数；`3` app 未运行/控制 socket 不可达；`4` 控制未启用/凭据无效/被拒绝；`5` 目标冲突或找不到（`install-cli` 非自身占用、`tab-not-found`、`no-active-window` 时的目标缺失；`no-active-window` 可归 5）。人类模式错误写 stderr（`desire: <message>`），JSON 模式错误写 stdout；日志绝不打印 token。
- JSON 输出最小字段：成功至少 `{ok:true, ...}`；`version` 为 `{ok:true, cliVersion, appVersion, build, bundleID}`；`status` 为 `{ok:true, app:{version,build,bundleID}, control:{state:"disabled|unreachable|ready", socketPath, tokenPresent, windows?, tabs?}}`（不返回 token 内容）；`tabs` 为 `{ok:true, windows:[{id, title, active, selectedTabID, tabs:[{id, index, title, url, selected, incognito, suspended}]}]}`，窗口 id=`TabManager.sessionKey`，标签 id=`Tab.id.uuidString`；`navigate` 为 `{ok:true, tabID, navigatedTo}`。

**无桥 app 深链扩展**

- 仅新增一条 `desire://cli/search`：`AppDelegate.handleDesireURL` 识别 host `cli`/path `/search`，解析 `q`（1…2048），用 `AppState.live?.settings` 当前搜索引擎 + `URLResolution.searchURL(query:target:)` 得到 URL；窗口未就绪同 `pendingOpenURLs` 缓冲，用现有新标签路径打开（`TabManager.addTab(url:)`）；非法 q 记日志忽略、不打开标签。
- `open`/`internal` 复用 `application(_:open:)` 的既有 URL 投递（`NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration:)`，`createsNewApplicationInstance=false`）；不新增打开语义。测试时若目标是 Debug bundle，只向该 bundle 的 app URL 投递，不触发默认 handler 指向的安装版。

**控制面（显式 opt-in）**

- 偏好 `cli.control.enabled`（`AppPrefs.defaults` bool，默认 false，Optional 语义；关闭即不监听、不创建文件）。
- 设置 → General 增加「Command Line」分组（沿用 `SettingsContainer` 组件，不建新顶级分区）：安装状态（软链接路径/目标、Install/Repair 按钮、PATH 提示）、控制开关（打开前确认框说明：本机同用户进程可列出标签并导航；不含页面正文/文件读写/模型/审批；可随时关闭）、Rotate Token、关闭状态。
- 开启/轮换：生成 32 字节随机 token（`SecRandomCopyBytes`，64 hex）；token 文件路径 `<StorageRoot.directory>/cli/<hash16(bundleID)>.token`，权限 0600（创建时 `O_CREAT|O_EXCL`/临时文件替换并 chmod）；socket 路径 `/tmp/desire-cli-<uid>/<hash16(bundleID + "|" + dataDir.path)>.sock`，目录 0700（校验属主、非符号链接、目录权限），socket 0600；路径长度固定短路径避免 `sun_path` 104 字节上限。
- 服务：`CLIControlService`（MainActor）管理偏好/文件/生命周期；`CLIControlServer` 在专用后台队列用 POSIX `AF_UNIX/SOCK_STREAM` `bind/listen/accept` + `DispatchSourceRead`（不用主队列）；每连接只处理一行 JSON（最大 16 KB），3 秒超时，响应最大 256 KB，最多 4 并发；关闭/退出删除 socket 文件。陈旧 socket：开启时探测连接，若无人监听则清理重建；目录校验失败则拒绝启用并提示。
- 请求 `{v:1, token:"<hex>", command:"status|tabs|navigate", params:{...}}`；token 常量时间比较（沿用/扩展 `BearerAuthentication` 语义）；失败返回 `{ok:false, code:"unauthorized"|"invalid-request"|"unknown-command"}`；无 token/无 socket 不应答外部 TCP。
- 命令语义：`status` 返回 app 版本/构建号、窗口数、标签数；`tabs` 用 `TabSessionCoordinator.shared.liveManagers()` 枚举所有 live 窗口（不创建 webview，沿用 `/state` 的懒加载保护与字段口径）；`navigate` 解析 URL/搜索词/本地文件/内置页后调用与 `AutomationServer.navigate` 相同路径（关闭查看器覆盖、本地文件查看器、内置页、`URLResolution.resolve`），目标标签由 `--tab`/`--window`/活动窗口选中标签决定，成功返回 `tabID/navigatedTo`；不提供 JS、页面文本、文件、模型或任意桥端点转发。
- 仅供测试/自动化的只读桥管理端点（新增 `ep` 文档）：`GET /cli/control` → `{enabled, socketPath, tokenPath, socketExists, tokenExists, running}`（**绝不返回 token**）；`POST /cli/control {enabled?:bool, rotate?:bool}` 改开关/轮换；与 UI 同一服务实现；仅在 `--automation` 桥存在时可访问。
- 安全：关闭时零监听、零文件；开启时无 TCP、仅本机文件 socket + 0600 token；所有错误/日志/JSON 输出不含 token；响应不包含标签页面文本/查询参数以外内容（`tabs` 只给 title/url 与布尔状态，与 `/state` 已有口径一致）；不自动修改 PATH 或 shell profile。

**打包与签名**

- 新增 `apps/macos/DesireCLI/` 源码与 `DesireCLI` Xcode target（Debug/Release，继承标准 `ARCHS`/deployment target）；app target 加 target dependency 与 Copy Files build phase（Wrapper → `Contents/Helpers`，关闭 “Code Sign On Copy”，由 release 签名脚本统一签）。
- `scripts/sign-app.sh`：在有 CLI helper 时先用同一 identity/options (`--options runtime --timestamp=none`) 显式签 `Contents/Helpers/desire`，再签 app，并 `codesign --verify --strict` 校验 helper + `--deep --strict` app。
- `scripts/release-local.sh` `verify_app` 增补：`Contents/Helpers/desire` 存在且可执行；`lipo -archs` 含目标架构；`codesign --verify --strict`；主机架构可执行时跑 `desire version --json` 校验版本/bundle id；交叉架构无 Rosetta 时跳过执行（同 sidecar 口径）；签名/打包流程仍产出同样四个资产（helper 在 zip 内，不改资产名/SHASUMS 流程）。`sign-app.sh` 缺 p12 的旧 ad-hoc 分支行为不变（本地发布仍禁止静默 ad-hoc）。

### 1.4 状态机、真值表与错误码

**控制状态机**

| 状态 | 触发 | 产物/行为 |
|---|---|---|
| disabled（默认） | 初始/关闭 | 无 socket/token；`status` exit 0 显示 disabled；`tabs/navigate` exit 4，code `control-disabled`。 |
| enabled/starting | 设置开启/桥 POST enabled | 生成 token（0600）→ 校验/建 `/tmp/desire-cli-<uid>`（0700）→ bind socket（0600）→ listen；失败回滚：删 socket，保留 enabled=false 并提示，不假装成功。 |
| ready | 监听成功 | socket 可达；`status` 显示 ready；请求校验 token。 |
| rotating | Rotate | 生成新 token 原子替换 → 旧 token 立即失效；现有 socket 继续；响应新指纹（不返回 token）。 |
| disabled 清理 | 关闭/退出/崩溃后下次开启 | 关闭时 unlink socket + 删 token；崩溃残留：下次开启探测失败则删陈旧 socket 重建。 |

**CLI 错误码表**

| code | exit | 场景 |
|---|---|---|
| `usage` / `unknown-option` | 2 | 缺参数/未知 flags/额外参数 |
| `invalid-url` / `invalid-query` | 1 | `open` 非 http/https/file/不存在路径；`search` 空或含控制字符；`navigate` 不可解析 |
| `app-not-found` | 1 | CLI 不在 app bundle 内或伴生 app Info.plist 不可读 |
| `control-disabled` | 4 | token 不存在/偏好关闭/服务拒绝 |
| `control-unreachable` | 3 | token 在但 socket 不存在/连接失败（app 未运行或启动失败） |
| `unauthorized` | 4 | token 不匹配/请求被拒 |
| `tab-not-found` / `no-active-window` | 5 | `--tab/--window` 不匹配或无活动窗口 |
| `navigate-failed` | 1 | 导航解析/执行失败 |
| `install-conflict` | 5 | `install-cli` 目标不是自身软链接且无 `--force` |
| `io-error` | 1 | 写软链接/token/socket 失败 |

**离线命令真值表**

| 输入 | 目标 | 输出/行为 |
|---|---|---|
| `open https://a.test` | 自属 app | LaunchServices 投递 URL；新标签；不要求控制开启 |
| `open /tmp/a.pdf` | 自属 app | 存在文件转 `file://`；沿用本地文件查看器路由 |
| `open desire://task/x` | — | 拒绝（exit 1 `invalid-url`），避免意外触发任务 |
| `search hello world` | 自属 app | `desire://cli/search?q=hello%20world`；app 用当前搜索引擎开新标签 |
| `internal apidebug` | 自属 app | `desire://apidebug`；沿用内置页新标签 |
| `internal task` | — | 拒绝（exit 1），不在内置页白名单 |
| 控制关闭时 `tabs` | — | exit 4，`control-disabled`；不打开任何端口 |
| 控制开启时 `tabs` | socket | 与 `/state` 同窗口/标签口径（不创建懒建 webview） |

### 1.5 命令行与设置 UI（文字线框）

```
$ desire --help
desire — Desire browser command line
USAGE
  desire open <url|path>              Open a URL or file in a new tab
  desire search <query...>            Search with Desire's current search engine
  desire internal <page>              Open a built-in page (apidebug, videopro, settings, …)
  desire status [--json]              Show app and control status
  desire tabs [--json]                List windows and tabs (requires control)
  desire navigate <url|path> [--tab <uuid>] [--window <key>] [--json]
  desire install-cli [--dir <dir>] [--force]
  desire version [--json]
GLOBAL
  --json  --data-dir <path>  --help  --version
EXIT CODES  0 ok · 1 failed · 2 usage · 3 app unreachable · 4 control disabled/unauthorized · 5 target conflict

$ desire status --json
{"ok":true,"app":{"version":"0.9.47","build":"688","bundleID":"me.siwi.Desire"},"control":{"state":"disabled","socketPath":"/tmp/desire-cli-501/ab12…c3.sock","tokenPresent":false}}

$ desire tabs --json
{"ok":true,"windows":[{"id":"main-…","title":"Desire","active":true,"selectedTabID":"…","tabs":[{"id":"…","index":0,"title":"Example","url":"https://example.com/","selected":true,"incognito":false,"suspended":false}]}]}
```

Settings → General → **Command Line**（卡片，Scaffold/SectionCard 风格）：

```
┌ Command Line ────────────────────────────────────────────────┐
│ Command-line tool   ~/.local/bin/desire  [Installed → app]   │
│                     [Install / Repair…]  Copy PATH hint      │
│ ───────────────────────────────────────────────────────────  │
│ Local control       [ OFF ] (toggle)                         │
│ Allow local processes with this account to list tabs and     │
│ navigate. No page text, files, or agent actions are exposed. │
│ [Rotate Token]  (enabled only while ON; confirm on enable)   │
└──────────────────────────────────────────────────────────────┘
```

### 1.6 性能与安全预算

- 性能：`desire --version` / `--help` < 50 ms（不初始化 AppKit 重逻辑）；离线 `open/search/internal` 进程内 < 100 ms（投递返回不等 app 加载）；控制单请求 p95 < 200 ms、超时 3 s；开启控制后 app 空闲开销：一个后台队列 + 一个 listener fd，无定时器；关闭零开销。`tabs` 100 标签响应 < 30 KB、< 100 ms。
- 安全：控制默认关；Unix socket 目录 0700/文件 0600 + token 0600 常量时间校验；无 TCP 端口；请求 16 KB/响应 256 KB/4 并发/3 s 超时；不暴露 token、页面正文、输入值、JS、文件、模型调用；`open` 不放行 `desire://task` 等副作用 scheme；`install-cli` 不写 repo/app 内容、不碰 `/Applications` 以外的系统目录；测试只向建立指向的临时目录安装，不写真实 `~/.local/bin`。
- 兼容：无新持久 Codable 字段（仅 `AppPrefs` bool `cli.control.enabled` 默认 false）；Debug/Release bundle id 不同，socket/token 哈希含 bundle id，互不串扰；已有 `--automation`/`--mcp-server` 行为不变。

### 1.7 实现拆解与验收矩阵

- **共享核心**：`Shared/CLIContractCore.swift`（CLI 参数/命令解析、深链构造、路径哈希、token 读写与常量时间匹配、请求响应编解码、退出码、软链接安装/冲突判定），新旧测试进 `tests/run.sh` SOURCES + `tests/main.swift`。
- **CLI 可执行**：`apps/macos/DesireCLI/`（entry、launcher、socket client、install、formatters）；新 Xcode target；app Copy Files helper。
- **App 侧**：`CLIControlService`（偏好/文件/启动/停止、测试桥 GET/POST）、`CLIControlServer`（AF_UNIX POSIX）、`CLIDeepLinkCore` + AppDelegate `desire://cli/search` 处理、General 设置分组。
- **打包**：`sign-app.sh` helper 显式签名与校验；`release-local.sh` verify_app/sign_app helper 检查；`Desire.xcodeproj` 新 target、copy phase、测试/工程引用。
- **文档**：`docs/BRIDGE.md`（CLI 控制端点/协议/权限）、`docs/AGENT-TESTING.md`（CLI 测试注意：只指向 debug app、临时目录软链接）、`CHANGELOG.md [Unreleased]`、`WhatsNewCatalog` 亮点（三语）。

**验收矩阵（目标；实测回填）**

| 层 | 断言 |
|---|---|
| harness（Foundation） | 参数解析/退出码/帮助；深链构造与编码；`internal` 白名单拒绝 task/webapp；socket 路径长度/哈希稳定且 Debug/Release/dataDir 不同；token 生成/权限/常量时间匹配；软链接安装幂等/冲突/force/不碰目录外；JSON 输出成功/失败形状；`--data-dir` 路径解析。 |
| 定向 E2E `desire-cli`（封闭实例） | 用 `launch-hermetic` 起实例并获取其 Debug app 路径；`--help/version --json`；控制默认 disabled：`tabs` exit 4 且无 socket 文件；经桥 `POST /cli/control {enabled:true}` 后断言目录 0700、token/socket 0600、无 TCP 端口；`status --json` 与 `/state` 窗口/标签数一致；`tabs --json` 含 fixture 标签 id/url；`navigate <fixture URL>` 改标签且返回 tabID；`--tab` 不存在 exit 5；关闭控制后 socket/token 清理、旧 token 请求 unauthorized；Rotate 后旧 token 失效；token 不出现在 stdout/stderr/日志（grep 日志）；`install-cli --dir <temp>` 创建指向 bundle 内 helper 的软链接、重复幂等、普通文件冲突 exit 5、`--force` 替换；`open`/`search`/`internal` 只向 hermetic Debug 实例投递（校验 PID 未新增、`/state` 多出新标签；不撕前台；测试前断言目标 bundle 路径非 `/Applications`）。 |
| 回归 | `tests/check-routes.py`（新 ep 唯一/有 dispatch）；`tests/check-conventions.py`；`tests/check-targeted.py`；`tests/check-instance-targeting.py`；`tests/check-ignored-sources.py`；既有 `storage/startup` 相关定向；发版前 190 一次 + agent-eval 一次。 |
| 构建/打包 | Debug clean build（0 error，尽量 0 warning）；Release arm64+x86_64 helper 架构/签名/`codesign --verify --deep --strict`/主机可执行握手；zip 内 helper 存在且解包后签名仍有效；不新增发布资产名。 |

### 1.8 风险与回退

- 风险：新增 Xcode target/Copy Files 破坏现有构建或 file-system-synced 组自动成员；`--deep` 签名 nested helper 顺序不当导致 Gatekeeper/更新验签失败；LaunchServices 投递到错误实例；socket 路径超长/权限被其他用户抢占；验收测试误触安装版。
- 缓解：helper 放 `Contents/Helpers`（不放进同步组）；签名脚本显式先 helper 后 app + 双重 verify；CLI 只通过自身 bundle 解析伴生 app URL；socket 用短路径 + 目录属主/权限校验 + 0600；E2E 强制校验 app 路径为 DerivedData Debug 且通过守卫启动；默认关闭控制面。
- 回退：移除 `DesireCLI` target/Copy Files/helper 验收即可恢复旧 app 包结构；偏好键默认 false 且可忽略；CLI 控制服务可整体停用（保留 CLI 离线命令不影响 app）；无任何同步/数据迁移需要回退。单提交回滚 `B-21A`（离线+安装+打包）与 `B-21B`（深链+控制面）互不阻塞（B 依赖 A 的共享核心）。

### 1.9 依赖与顺序

- 依赖：无跨项强依赖；U-01 的 Settings/Card 视觉规范供设置分组参考（不阻塞）。
- 顺序：先 `B-21A`（Shared core + CLI 离线/安装 + target/打包/签名验收），再 `B-21B`（app 控制服务/socket/settings/深链/search/桥管理端/Tests）。打包签名必须与 CLI 一起先过，避免后期改 target 引发发布回归。

---

## 2. ② Agent 基础 A-17：月度用量/成本报告与本地导出核验（M）

### 2.1 用户场景

用户想看「这个自然月花了多少、花在哪些模型/日期、有没有缺单价的漏账、和月预算对不对」，并把这份数据交给同事/存档/表格核对；目前统计页只有最近 7/30 天滚动窗且不能导出，月末无法直接对账。

### 2.2 现状依据（`main` `29620c30` 复核）

- **EXISTS**：`UsageStats.derive` 从已存盘会话派生 token/模型/日桶/成本/未定价调用，并含归档账本（`UsageStats.swift:37-87`、`:86-270`）；按日补空/最近 N 天（`:295-316`）；`AgentStatsView` 趋势窗只有 `.week=7 / .month=30`，标题为 “Last 30 days” 不是自然月（`AgentStatsView.swift:37-44`、`:83-107`）；`/agent/stats?days=` 复用同一派生（`AutomationServer.swift:416`、`:5157`、`:18179-18245`）；`CostBudgetMonitor.refreshCosts` 已按自然月（`CostBudgetCore.monthKey`）聚合与预算判定（`CostBudgetMonitor.swift:45-60`、`CostBudgetCore.swift:66-67`）；成本状态口径 `AgentCostPresentationCore.CostState` = known/partial/unknown（`AgentCostPresentationCore.swift:4-87`）；周报 `WeeklyDigestStore` 只做 7 天摘要且不含金额（`WeeklyDigestStore.swift:79-150`、`WeeklyReportPipeline.swift:9-20`）。
- **MISSING**：自然月报告（指定 `YYYY-MM`）、按模型月度成本拆分、导出包（JSON/CSV/manifest）与本地核验接口/UI。**PARTIAL**：预算月口径存在但只给哨兵/桥零散字段，无可读月报与导出。
- **可见事实**：成本不可知是合法状态；未定价不得显示 `$0`（`AgentUsage.swift:6-16`、`AgentCostPresentationCore.swift:59-75`）。

### 2.3 设计契约

**纯逻辑核心 `MonthlyUsageReportCore`（Foundation-only，进 harness）**

- 输入：`conversations`、单价查询闭包、月份 `YYYY-MM`（本地时区 `Calendar.current`，起止为该月 1 日 00:00 至下月 1 日 00:00 左闭右开）、`now`、可选当月预算 `monthlyLimit` + 当前成本状态（仅当月报告填入）。
- 月份过滤与口径：复用/抽取 `UsageStats` 的消息/旁路/归档账本归因规则，禁止未来消息/非当月消息混入；月末边界按本地日键（`CostBudgetCore.dayKey`/`monthKey`）；**校验等式**：当月 `days` 汇总 token/成本与 `CostBudgetMonitor.refreshCosts()` 的 month 值一致（允许两者都 nil），当日在月内日桶与 `/agent/stats` 同口径。
- `MonthlyUsageReport`（Codable，可选字段手写 `decodeIfPresent`，新结构也保持宽容）：
  - `schema = "desire-usage-report/1"`, `month`, `periodStart`, `periodEnd`, `generatedAt`, `appVersion?`
  - `totals`: `tokens`, `promptTokens`, `completionTokens`, `cachedTokens`, `cacheHitRate`, `bypassTokens`, `turns`, `activeDays`, `conversations`（当月有消息/用量的去重会话数）
  - `cost`: `state`（known/partial/unknown）、`totalUSD?`（仅 known）、`knownUSD?`（known/partial）、`unpricedTokens`, `unpricedCalls`, `unpricedModels`
  - `models[]`: `model`（含 `UsageStats.subagentModelKey` 显示为未归属）、tokens/prompt/completion/cached/cacheHitRate、`costUSD?`、`costState`、`unpricedTokens`
  - `days[]`: 当月每天补空：`date`, `tokens`, `turns`, `costUSD?`, `costState`
  - `budget?`（仅当月且配置了 `monthly > 0` 时）：`limit`, `spent?`, `preferredState`（按 `CostBudgetCore.evaluate` 的 ok/warn80/reached/unknown）、注记 `limitIsCurrentSetting: true`（历史月不填 budget，避免拿今天的限额解释过去）。
  - `contentSHA256`（对不含本字段的 canonical JSON 计算；manifest 再记文件哈希）。
- CSV：`report.csv`，表头固定 `date,model,tokens,promptTokens,completionTokens,cachedTokens,turns,costUSD,costState`，每天×模型一行（无用量日可省略或 0 行；按日期+模型排序）；`costUSD` 空字符串当未知；`costState=known|partial|unknown`；RFC4180 转义（模型名含逗号/引号/换行）；UTF-8 无 BOM、LF；月份空时仅表头 + 报告 JSON 空 totals。
- 导出包（目录）：`UsageReport-YYYY-MM/` 包含 `report.json`、`report.csv`、`manifest.json`；`manifest` schema `desire-usage-report-pack/1`，记录 `createdAt`, `month`, `files:[{path,bytes,sha256}]`（恰好两个固定文件）, `reportContentSHA256`；不写其它文件、不写源数据、不覆盖已有目录（`output-exists`）。导出后自动回读校验哈希与内容哈希。
- `verify(packURL)`：只读；检查目录/固定文件无缺失、拒绝额外文件或记 warning（建议：额外文件→`invalid-pack` 防止夹带；至少报告 errors），字节数/SHA-256 匹配、`report.json` schema/month/内容哈希匹配、CSV 表头/行数与 report 可对账（只做轻量一致校验）；不改文件。
- 导出文件权限默认 0600（报告含用量但不含对话正文）。

**服务/桥/UI**

- 新端点（`AutomationServer` + `ep(...)` + `docs/BRIDGE.md`）：
  - `GET /agent/usage-report?month=YYYY-MM`（缺省当月）→ `{ok:true, report}`；非法月份 `{ok:false, code:"invalid-month", error:"Error: invalid-month"}`。
  - `POST /agent/usage-report/export {month, directory}` → `directory` 为父目录；创建 `<directory>/UsageReport-YYYY-MM`；已存在返回 `{ok:false, code:"output-exists", error:"Error: output-exists"}`；成功 `{ok:true, path, month, files:[…], manifestSha256}`；校验失败 `{ok:false, code:"verification-failed", ...}`。
  - `POST /agent/usage-report/verify {path}` → `{ok:true, valid:true|false, month?, files?, errors?:[{code,path,detail}]}`（只读；`ok` 表示请求完成，`valid` 才是核验结果；路径不存在 `ok:false, code:"invalid-input"`）。
  - 既有 `/agent/stats`、`/agent/cost-budget` 字段不变；`/agent/stats` 可加可选 `month=YYYY-MM`？默认不加，避免混淆；新端点负责自然月。
- UI：`AgentStatsView` header 加按钮「Monthly Report…」打开 `MonthlyUsageReportSheet`（用 `DesireSheetScaffold`，宽 760 高 580，标题/副标题当前月）：
  - 顶栏月份切换（←/→ + 菜单列出有数据月份及当月；当前月默认）；刷新按钮；KPI 卡（Tokens / 成本状态及金额 / 轮次 / 活跃天数）；未定价/部分定价提示条（`DesireSheetNotice`）明确 `knownUSD` 与缺单价模型；模型表（模型/tokens/成本状态）；日表/简单趋势（滚动）；当月预算对账行（limit 与状态，仅当月）。
  - 底部 `Export Pack…`（选父目录→导出→显示路径/打开 Finder 按钮）、`Verify Pack…`（选已有 `UsageReport-YYYY-MM`→显示 valid/错误列表）、`Close`；AX 标识 `agent.monthly.*`；空月份显示空态与可导出空报告。
  - 新增离屏快照 `GET /panel/snapshot?name=agentmonthlyreport`（固定样例：部分定价 + 两模型 + 日桶），夹具在 init 备好（遵循离屏规则）。
- 可发现性：新文案三语；无新 Agent 工具（避免 `toolDefs` 变动），不新增同步域；`WhatsNewCatalog`/CHANGELOG 记录。

### 2.4 状态机、真值表与错误码

| 场景 | totals/cost | UI / 导出 |
|---|---|---|
| 无任何用量月 | tokens 0，cost.state=known? 无调用应为 `known` 且 `totalUSD=0` 或不显示金额？定义：无调用 `cost.state=known`、`totalUSD=0`、`knownUSD=0`，UI 显示 「No usage」而非 `$0`；导出空数组 + 0。 |
| 所有调用有单价 | state=known，totalUSD=Σ；knownUSD=total | 显示唯一总价；预算比较用 totalUSD。 |
| 有缺单价也有已定价 | state=partial，totalUSD=nil，knownUSD=下界，列出 unpricedModels/Calls/Tokens | 显示「Partially priced」+ known 金额；不得显示为总价；预算状态按 unknown/unenforced（若配置）。 |
| 全部缺单价 | state=unknown，totalUSD=nil，knownUSD=nil，unpricedTokens>0 | 显示「Price not set」；不显示 `$0`。 |
| 归档压缩账本 | 按 `compactedUsage` 归属月（与 UsageStats 同源）且不双计恢复消息 | 与预算月值一致。 |
| 历史月 | budget=nil | 不展示当前月预算误导；只展示用量与成本。 |
| 未来/空月份 | 合法 `YYYY-MM` 返回空报告 | UI 可切换但空态；非法格式/13 月返回 invalid-month。 |

错误码：`invalid-month`、`invalid-input`（导出目录不可写/缺失）、`output-exists`、`write-failed`、`verification-failed`、`pack-not-found`（verify 路径不存在→invalid-input/invalid-pack 可区分：不存在 `invalid-input`，内容坏 `valid:false`）。

### 2.5 UI 线框（文字）

```
┌ Monthly Usage · 2026-12 ─────────────────────────────── [Refresh] [Close] ┐
│ ‹ 2026-12 ▾ ›                                                           │
│ ┌ Tokens 1.28M ┐ ┌ Cost: Partial pricing ┐ ┌ Turns 142 ┐ ┌ Days 18 ┐    │
│ │ prompt 900k  │ │ known $12.40 · 2 calls │ │          │ │         │    │
│ │ comp 380k    │ │ unpriced · gpt-x      │ │          │ │         │    │
│ └──────────────┘ └────────────────────────┘ └──────────┘ └─────────┘    │
│ ⚠ Some calls have no price; total cost is unknown. known part: $12.40   │
│ ┌ Models ──────────────────────────────────────────────────────────────┐ │
│ │ modelA   1.1M  $12.40  known                                          │ │
│ │ gpt-x    180k  —      unknown (unpriced)                              │ │
│ └──────────────────────────────────────────────────────────────────────┘ │
│ ┌ Daily ── (scroll) date tokens turns cost ─────────────────────────────┐ │
│ └──────────────────────────────────────────────────────────────────────┘ │
│ [Export Pack…] [Verify Pack…]                    Export: UsageReport-… │
└──────────────────────────────────────────────────────────────────────────┘
```

### 2.6 性能与安全预算

- 报告派生基于已存盘会话单次扫描；月报在 10k 消息/500 会话下 p95 < 300 ms；UI 不在 body 重复派生（init/切换/刷新时一次性算，放后台若 > 100 ms）；导出 1 MB 内；日表最多 31 行，模型行上限实际模型数（不设人为截断但衍生自然小）。
- 隐私：导出只含聚合 token/成本/模型 id/日期，不含 prompt/completion 文本、会话标题/ID、网页内容、密钥；本地写新目录；文件权限 0600；不联网；verify 只读不改；不写同步域。

### 2.7 实现拆解与验收矩阵

- Core `MonthlyUsageReportCore.swift` + `UsageReportPackCore`（导出/verify/manifest/CSV/canonical hash）；加入 `tests/run.sh` SOURCES + `tests/main.swift`；`MonthlyUsageReportService`（读 AppState/ConversationStore/AI preference，桥/UI 共用）；`MonthlyUsageReportSheet.swift`；`AutomationServer` 三路由 + ep + `docs/BRIDGE.md`；快照夹具；本地化新键。

| 层 | 断言 |
|---|---|
| harness | 自然月边界（1 日 00:00/月末 23:59/跨月/闰年）；与 `UsageStats.recentDays` 窗口对照；bypass/compacted ledger 不双计；known/partial/unknown 三态与 `totalUSD`/`knownUSD`；当月预算对账与 `CostBudgetCore.evaluate`；CSV 转义/未知成本空列/空月；manifest 字节/SHA/内容哈希；verify 发现篡改/缺文件/多文件/schema 错/月不一致；JSON canonical 稳定；旧/缺失可选字段 decode。 |
| E2E `monthly-usage-report` | 封闭实例写入/生成含两月数据（fixture 会话）；`GET /agent/usage-report?month=` 返回正确月且 totals 等于 `/agent/stats` 对应日窗口；invalid-month；当月有预算时 budget 正确、历史月无 budget；导出到临时父目录产生 3 文件、0600、再次导出 output-exists、源数据不变；verify 通过；篡改 report.json/csv/manifest 后 verify valid=false；额外文件 invalid；快照 `agentmonthlyreport` 尺寸/PNG；AX/桥字段；UI 导出/核验按钮存在（可经 AX 或快照夹具）。 |
| 回归 | `context-continuity-e2e.py`（/agent/stats 不变）、`tool-policy-e2e.py`、`check-routes.py`、本地化/格式门；快照不影响 `agentstats` 快照。 |

### 2.8 风险与回退

- 风险：月聚合与预算/统计口径漂移；缺单价伪造 `$0`；CSV 公式注入（模型名以 `=`/`+`/`-`/`@` 开头在表格软件可能成公式——导出值需要防 CSV 注入：在模型名首字符前加 `'` 或拒绝？模型名通常安全但防御：CSV 单元格以 `=+-@` 开头时前置 `'`，并保持 report.json 原值；verify 对 CSV 只校验结构不反解模型名）；大历史扫描卡主线程；verify 误报。
- 缓解：Core 共用/对照测试；所有 UI 派生移出 body；CSV 注入转义；verify 只读且错误定位到 file/code。
- 回退：新增端点/Sheet/文件均为增量；删除按钮/路由即回退，不影响既有统计与预算；无同步/迁移。

### 2.9 依赖与顺序

- 复用 `UsageStats`/`CostBudgetCore`/`AgentCostPresentationCore`；U-01 的 `DesireSheetScaffold`/`DesireSheetNotice` 先落地；批 2 实现，可与 F-17/W-19 并行。

---

## 3. ③ 融合 F-17：DPP 生效声明来源/优先级检查器（M）

### 3.1 用户场景

站点作者/运营/排障：页面既有 JSON-LD，又装了社区适配包，还有跨源 iframe 和站点 well-known；某个 view/action 生效值不是预期的那个，需要一眼看清「最终这个字段来自哪一层/哪个适配器/哪一帧/哪个站点声明，谁被谁盖住、哪个适配器因为禁用/自动停用/名称排序被跳过」，而不需要手工翻 JSON、猜合并顺序。

### 3.2 现状依据（`main` `29620c30` 复核）

- **EXISTS**：JS 解析器按 L3 SDK > L2 声明块 > L1 data-dpp-* > L0 JSON-LD 取首个非空层（`desire-protocol.js:3`、`:154-360`、`:362`），返回归一化协议 + warnings（`:461-464`），**不返回层来源**；页面无原生声明时取适配器（`WebView.swift:2783-2792`），有原生声明时把适配器作为 site 合并（`:2804-2809`）；`DesireProtocol.merged(site:page:frames:)` 页面优先逐键合并、actions 按名去重、ignore 并集、warnings 并集（`DesireProtocol.swift:66-115`）；frames 补缺并给 view/action 盖 `sourceFrame`（`:122-146`）；`effectiveProtocol` 再合并 well-known 站点与 frames、profile 可由 site pageMap 回补（`WebView.swift:212-226`）；适配器选择按启用且未自动停用的包名称 `.min`（`DPPAdapterStore.swift:58-64`；`DPPAdapter.swift:7-12`）；DevTools DPP 面板已有声明树、adapter 徽标、frames 列表、warnings（`DevToolsDPPPanel.swift:18-66`、`:99-118`、`:384-395`）；`/protocol/inspect` 返回合并结果、adapter 名、siteLevel、warnings（`AutomationServer.swift:3349-3420`）。
- **PARTIAL/MISSING**：没有逐字段/逐条目的生效来源，没有遮盖列表，没有同 host 候选适配器（禁用/自动停用/名称排序落选）解释；JS 层来源没有保留；`sourceFrame` 只在 view/action 上且 frames 自身无解析层；`DesireProtocol.merged` 不记录来源。
- **优先级事实（必须如实呈现，不改）**：页面内部 L3>L2>L1>L0；有原生页时 `pageProtocol` 先 merges 适配器（页面键胜、适配器补缺）；`effectiveProtocol` 再把 frames 补进 `pageProtocol`（页面+适配器键胜、frame 补缺、先登记 frame 优先），最后 site well-known 补缺；profile 若仍空则 site pageMap 兜底。无原生页时适配器就是 `pageProtocol`，再被 frame/site 补缺。

### 3.3 设计契约

**纯逻辑 `DPPProvenanceCore`（Foundation-only，进 harness）**

- 输入（全部 `DesireProtocol` 候选 + 元数据）：`pageNative?`（无适配器合并前的页面协议）、`pageLayer`（L3/L2/L1/L0/unknown）、`appliedAdapterName?`/`appliedAdapterVersion?`（解析时快照）、`adapterCandidates`（当前同 host 匹配的所有启用/禁用/自动停用适配器）、`frameCandidates`（url/layer/declaration）、`siteProtocol?`、`pageMapProfile?`；输出 `effective` 与 `report`。
- 解析顺序严格复刻现有合并语义（同一 `DesireProtocol.merged` 逻辑/复用其 core 辅助）；`report.verified = (effective == 当前 effectiveProtocol)`（不相等时仍展示但标 `verified:false`，不伪造）。
- 报告结构（`/protocol/inspect` 增量 `provenance` 与 DevTools 共用）：
  - `verified: Bool`、`pageLayer: "L3"|"L2"|"L1"|"L0"|"unknown"|null`
  - `adapter`: `{applied: {name, version?}? , candidates:[{name, enabled, autoDisabled, selected, version?}]}`（candidates 按 name 升序，最多 50；selected 是当前 `adapter(for:)` 结果；applied 是解析时快照）
  - `frames`: `[{url(host+path 去 query/fragment), layer}]`（按登记顺序）
  - `fields`: `profile/pageType/contentMain` 等顶层单值字段来源 `{source, detail}`；`sources` 枚举 `page`, `adapter`, `frame`, `site`, `sitePageMap`, `unknown`
  - `collections`: `views/signals/events/sections/context` 每键 `{source, detail}`；`actions` 按名；`ignore` 每条 selector 的来源列表（并集）
  - `shadowed`: `[{collection, key, winner:{source,detail}, loser:{source,detail}, sameValue:Bool, detail?}]`（被高优先候选覆盖/同名去重的落选声明；最多 200 条，`truncated` 标记）
  - `warnings`: 解析警告（沿用现有 warnings 中非来源戳的警告；adapter 来源戳转为结构化来源后不重复显示）
  - 来源 detail：`page:L2`、`adapter:<name>`、`frame:<host>`、`site:well-known`、`site:pageMap` 等；不包含新的页面正文/输入值。
- 解析层采集（内部非协议字段）：JS 在最终 `merged` 上附内部键 `__declaredSource`（取所选 `readSDK/readBlock/readAttributes/readJSONLD` 对应 `L3/L2/L1/L0`），宿主读取后从 `DesireProtocol` 解码数据中剥离，**不写进 `pageProtocol`/适配器/导出/工具输出**；`DesireProtocol` Codable 输出保持不变（测试确保无该键）。frame 解析同样提取并存入 `FrameProtocolEntry.layer?`（运行时字段，不加协议 schema、不参与 Codable/持久化）。页面状态新增运行时 `appliedAdapterSnapshot` 与 `pageNativeProtocol`（仅内存，导航清空）；旧路径/无法取得原始页（如适配器-only 页面）按已知 `pageProtocol` + `appliedAdapter` 处理并标 `unknown` 合理来源。
- 无协议时 `/protocol/inspect` 仍返回 `declared:false`，可附 `provenance` 候选摘要（哪些适配器匹配但为何未生效）。
- `DPPProvenanceCore` 逐字段来源判定必须通过对照表测试：对每种候选组合，`report.effective == DesireProtocol.merged(...)`，且 winner 与覆盖规则一致；绝不改变运行时的协议合并结果。

**UI（DevTools DPP 面板，只读）**

- 在 `DevToolsDPPPanel` 的 Declaration 段顶部加「Sources & priority」区块：
  - 一行摘要：`Page L2 · Adapter: foo (applied) · 1 frame · Site well-known`（缺失项灰显）；
  - 可展开优先级链（从高到低）：page(L?) → adapter(applied/当前候选) → frames → site → site pageMap，每项显示贡献键数/遮盖数；禁用/自动停用/被名称顺序挤掉的适配器列为 Shadowed candidates 并标原因；
  - Views/Actions/Events 每行加来源 tag（`L2`/`adapter`/`frame: host`/`site`）；Declaration 的 profile/pageType/contentMain/sections/ignore 行同样可显示来源；
  - 「Shadowed declarations」折叠列表（collection/key/winner/loser/sameValue），最多展示前 100 条并标总数；Parse warnings 继续保留；
  - 不新增弹窗；沿用 DevTools 列表样式、`.secondary`/`appAccent`（不用 `Color.accentColor`）；AX 标识 `dpp.provenance.*`。
- `GET /protocol/inspect` 响应**只增字段** `provenance`（结构同上；无协议时也可有候选摘要）；既有 `declared/views/actions/.../adapter/warnings` 字段不变；不改 `pageProtocol` 工具输出/提示词（避免 token 膨胀），不新增 Agent 工具。

### 3.4 状态机、真值表与错误码

| 候选组合 | 生效来源 | shadowed 示例 |
|---|---|---|
| 页面 L2 view `items` + 适配器同名 view | page (L2) | adapter→page overwritten, sameValue 标记 |
| 页面无 `likes` view，适配器有，frame 也有 | adapter | frame→adapter overwritten |
| 页面+适配器均无 `comments` view，两个 frame 都有 | 先登记 frame | 后登记 frame→winner overwritten |
| 站点 well-known 有 `contentMain`，其余无 | site | — |
| profile 全缺，site `pages` 路径匹配 | sitePageMap | — |
| 适配器 A 启用、B 启用且 B 名称排前 | B | A candidate shadowed `adapter-order` |
| A 禁用/自动停用，B 启用 | B | A candidate shadowed `disabled`/`auto-disabled` |
| 页面原生存在（即使只有 L0）且适配器有独有键 | 页面键 page；独有键 adapter | 无冲突 |
| 无协议无适配器 | 无 | `declared:false` + 候选空 |
| 旧状态无 layer 元数据 | unknown | 不伪造 L?；仍显示合并候选来源 |

错误/退化：`provenance.verified=false` 或 `pageLayer=unknown` 仅展示降级说明；不抛错；无页/无候选时空报告。

### 3.5 UI 线框（文字，DevTools DPP 页签）

```
Declaration
  Sources & priority                                      [Show details]
  Page L2 · Adapter: community-site (applied) · 1 frame · Site well-known
  ▸ Shadowed: 3 entries · Adapter candidates: 2 (1 selected, 1 auto-disabled)
  Profile        video-site          [L2]
  Content main   main                [site]
  ┌ Views (2) ─────────────────────────────────────────────┐
  │ items                        [L2]                       │
  │ likes                        [adapter: community-site]  │
  └────────────────────────────────────────────────────────┘
  Shadowed declarations
  │ views.likes ← adapter …, page L2 overrides (same value: false)
```

### 3.6 性能与安全预算

- 来源报告只在 DevTools 打开/`/protocol/inspect` 请求时计算（解析时不额外构建大对象，只记 layer/快照）；对 200 views/actions 以内 p95 < 20 ms；shadowed 上限 200、candidates 50、展示 100，避免大页面 JSON 膨胀；`/protocol/inspect` 总体仍保持原有尺寸量级。
- 安全：只读；不改变动作审批/执行/解析结果；不引入新页面读取；frame URL 在 provenance 中去 query/fragment（避免 token 泄露，沿用 host+path 可读性）；不新增权限面；内部 `__declaredSource` 永不出现在协议输出、导出、日志（可测）。

### 3.7 实现拆解与验收矩阵

- 新 `DPPProvenanceCore.swift`（merge 重放/来源/shadowed/上限）Foundation-only + `tests/main.swift`；`DesireProtocol` 内部层来源存储（runtime only）；`desire-protocol.js` 附 `__declaredSource` 并在宿主剥离；`BrowserState` 运行时快照字段 + frame layer；`WebView.parsePageProtocol` 保存候选快照；`AutomationServer` `/protocol/inspect` 增量 `provenance`；`DevToolsDPPPanel` 来源区块+行 tag；快照夹具（固定协议+候选，`dppprovenance`）与 targeted 条目。`DPPAdapterStore.adapter(for:)` 可抽候选选择辅助供检查器与选择共用（确保一致，不改选择策略）。

| 层 | 断言 |
|---|---|
| harness | 真值表 10 组：页/适配器/frame/site/pageMap、actions 按名去重、ignore 并集、warnings 并集、sameValue、candidate 禁用/自动停用/名称排序；`effective == DesireProtocol.merged` 对所有组合；上限截断；`__declaredSource` 不进入编码；无协议/未知 layer 降级；canonical 输出稳定。 |
| E2E `dpp-provenance` | 起封闭实例，装两个适配器（一个禁用/一个启用）与本地 fixture 页面（L2 + frame + well-known）；`/protocol/inspect` 返回 `provenance`，断言 winner/shadowed/candidate 原因与真实 `effectiveProtocol` 字段；关闭适配器/自动停用状态变化反映候选但解析结果符合既有规则；整页 `pageProtocol` 工具/warnings 无 `__declaredSource`；DevTools 打开 DPP 页签，AX/快照 `dppprovenance` 含 Sources 区块；现有 `dpp-adapter`/`dpp-action-preflight`/`dpp-forms` 回归。 |
| 回归 | `/protocol/inspect` 既有字段不变（字段级对比测试）；不新增 route 则 check-routes 仅 ep 改动；`check-conventions.py`；本地化新键；快照不影响已有 devtools 快照。 |

### 3.8 风险与回退

- 风险：重放合并逻辑与真实 `DesireProtocol.merged` 漂移，给出错误“真相”；JS 内部键污染协议输出/适配器导出；解析时快照开销或旧状态缺元数据；大页面 provenance 响应过大。
- 缓解：Core 只读重放且每次报告带 `verified` 与真实 effective 对比；优先复用/抽公共合并 helper 而非复制一套规则；内部键在宿主即时剥离并有测试；按需计算 + 上限截断；`unknown` 如实显示。
- 回退：删 `provenance` 字段与 DevTools 区块、JS 内部键即可回退；`pageProtocol`/适配器格式/执行路径未改，无数据迁移；若发现任何合并输出变化立即 revert 该提交（测试硬性比对）。

### 3.9 依赖与顺序

- 复用 `DesireProtocol`/`DPPAdapterStore`/`DevToolsDPPPanel`；不依赖其他项；批 2 与 A-17/W-19 并行；U-01 组件不强制用于 DevTools List。

---

## 4. ④ 自动化 W-19：任务/工作流配置迁移包（M；新增候补）

### 4.1 用户场景

换机/重装/备份到另一台 Mac 时，用户想只带走「定时任务 + 网页工作流」的配置，而不带整个 app 全量备份（书签/历史/记忆/对话）；又不想把 webhook token/signing secret、本机目录路径、档案/容器 UUID 一并带出去。导入前想看清哪些会新建、哪些重名、哪些绑定被剥离、哪些任务会保持禁用，确认后才落库。

### 4.2 现状依据（`main` `29620c30` 复核）

- **EXISTS（旧任务 JSON）**：`AgentScheduler.exportJSON()` 仅导出 name/prompt/isEnabled/recurrence/chainTo/dependsOn/jobTemplate/dailyTokenBudget/deferQuiet（`AgentScheduler.swift:407-432`）；`importJSON` 按名称冲突跳过、创建新任务（`:434-480`）；UI 有 Export/Import Tasks…（`AgentTasksView.swift:410-458`）；桥 `/agent/tasks/export|import`（`AutomationServer.swift:493-494`、`:6784-6790`）。**不含** triggers/timeZone/profile/container/context packs/retryLimit/builtin 等，且无 manifest/预览/哈希。
- **EXISTS（工作流能力）**：工作流模型含 host/startURL/steps/inputs/webhook（token/secretRef/previousSecret 等，`Workflow.swift:8-170`）；`WorkflowSkillExport` 是「工作流→SKILL.md」单向转换（`WorkflowSkillExport.swift:8-10`），不是配置往返；无专用工作流配置导出/导入菜单/桥。
- **EXISTS（全量备份，非独立包）**：`BackupService` 导出 workflows（经 `sanitizedForExport` 去秘密，`BackupService.swift:104-111`）与 schedules（任务+templates，`:135-142`）；导入按 UUID merge（`:483-504`）、workflow merge（`:368-380`）；是整包/按域的全量恢复，没有独立任务+工作流文件、哈希校验、逐项预览/改名/绑定剥离清单。
- **EXISTS（可复用配置白名单）**：`TaskConfigHistoryCore.Config`（排除运行态与 webhook secret，`TaskConfigHistoryCore.swift:1-65`）；`WorkflowConfigHistoryCore.Config`（排除 token/secretRef/previousSecret、运行记录，`WorkflowConfigHistoryCore.swift:13-100`）；两边历史服务已有校验/应用模式（`TaskConfigHistoryService.swift`、`WorkflowConfigHistoryService.swift`）可参考。
- **MISSING**：独立 `desire-automation-pack/1` 配置迁移包（任务+工作流）、脱敏/剥离绑定、预览/冲突策略、导入默认安全（任务禁用/webhook 禁用/API URL 处理）、manifest 哈希与 UI/桥。

### 4.3 设计契约

**包格式（单 JSON 文件，新 schema）**

- `desire-automation-pack/1`；结构与限制：
  - 顶层：`schema`, `exportedAt`, `appVersion`, `tasks: [TaskEntry]`, `workflows: [WorkflowEntry]`, `contentHash`（对不含 contentHash 的 canonical JSON 排序键 SHA-256）；文件 ≤ 1 MB；tasks ≤ 200、workflows ≤ 200；JSON 编码 ISO8601 UTC。
  - `TaskEntry`：`name`, `prompt`（≤64 KB）, `builtin?`（仅已知 builtin 白名单）, `recurrence`（everyMinutes/daily/weekly/monthly/once 对象形态）, `chainTo?`, `deferInQuietHours?`, `jobTemplate?`, `retryLimit?`, `dailyTokenBudget?`, `timeZone?`（合法 IANA，否则置 nil+warning）, `dependsOn?`, `trigger?`（脱敏后：deeplink 保留 name；feed 保留 URL（去 userinfo/query/fragment 仅保留合法 URL？定义：保留 scheme/host/path，剥离 userinfo 与 query/fragment 以防 token，预览标 `feed-query-stripped` 并必须重填完整 feed URL 才能启用？——触发条件会失效，改为一律不携带 feed URL 到导入后的启用态：保留 `trigger.kind=feed` 但 `value=""` 且 `requiresReconfig=["feedURL"]`；folder→丢弃路径、`requiresReconfig=["folderPath"]`；webhook→丢弃 trigger、`requiresReconfig=["webhookToken"]`；deeplink 保留安全 name）。这样不泄漏任何本机路径/feed 私有 token，且导入后不会以半残配置自动触发。`TaskEntry` 不含 `profileID/containerID/contextPackIDs/targetSessionID/pendingSince/last*/trigger token/signingSecret/previous*`。
  - `WorkflowEntry`：`name`, `host`, `startURL`, `steps: [Workflow.Step]`（≤200，sensitive 步骤 `value` 强制 nil、非敏感保留；`selectors/assertion/control-flow` 等保留）, `offerOnVisit?`（导入时强制 false）, `inputs: [Workflow.Input]?`（保留声明；`sensitive==true` 的 `defaultValue` 强制 nil；其余默认值保留）, `webhook: {wasEnabled: Bool, signingEnabled?: Bool, requireTimestamp?: Bool}`（仅状态布尔，**不含** token/secretRef/previous*），`profileID/containerID` 不导出；导入后 `webhook=nil`、`offerOnVisit=false`。
  - 导出：不含任何 secrets、webhook tokens/secretRef、previous*、profile/container/context pack UUID、session ID、绝对 folder 路径、feed 私有 URL、运行历史/输出、版本草稿、workflow 录制状态。
- **预览（只读）**：`POST /automation/pack/preview` 或 UI 选文件；返回 `packHash`, 导出时间/appVersion, `tasks:[{name, action:"new|conflict-rename|conflict-skip|invalid", finalName?, reason?, strippedBindings:[...], warnings:[...], enabledOnImport:false}]`, `workflows:[…offerOnVisit:false, webhookDisabled:true…]`, counts；`policy` 默认 `skip`，可选 `rename`（自动后缀 `Name (2)`、`Name (3)` 避开已有与包内重名，大小写不敏感）；任何项 invalid（空名、坏 recurrence、坏步骤、超限、未知 builtin、坏 hash/schema/大小）整包 `valid:false` 不 apply（需回到来源修好或重新导出）。只读：不创建/不修改任务/工作流/历史。
- **应用（`/automation/pack/apply`）**：参数 `path`, `policy?:skip|rename`, `expectedPackHash`, `confirm:true`（缺失/错 → `confirm-required`；pack hash 变 → `pack-changed`）；重新读取校验并规划，新增到现有任务/工作流：
  - 任务：新 UUID、`createdAt=now`，**`isEnabled=false`**（即使导出时启用）；`requiresReconfig` 的字段清空/触发置空；`chainTo`/`dependsOn` 指向包内任务时按冲突策略的 finalName 重写；指向未导入/被跳过/目标不存在名字时记录 warning `unresolved-reference` 并保留名称（任务仍禁用，用户可编辑修复）；写入后走 `TaskConfigHistoryStore` 记创建快照。
  - 工作流：新工作流 UUID 与新步骤 UUID（保留 selectors/inputs 等），`offerOnVisit=false`、`webhook=nil`、剥离 profile/container；写入 `WorkflowStore` 并经 `WorkflowConfigHistoryStore` 记录创建；不会自动运行/建任务。
  - 原子性：两 store 分别批量写入；先校验两方全部，再写入；若任一写入失败回滚已写入项（内存+持久化，记录失败码 `apply-failed`）；**不删除/不覆盖任何已有项**。
- **桥/UI**：
  - `POST /automation/pack/export {path, includeTasks?:bool(default true), includeWorkflows?:bool(default true)}`：写新文件（已存在返回 `output-exists`；不覆盖），原子写 + chmod 0600，回读校验 hash；返回 `{ok, path, tasks, workflows, bytes, sha256, packHash}`。只导出所选类别，至少选一类。
  - `POST /automation/pack/preview {path, policy?}`（只读）；`POST /automation/pack/apply {path, policy?, expectedPackHash, confirm}`。
  - 共享 `AutomationPackSheet`（`DesireSheetScaffold` 620×560）在 AgentTasksView 顶部菜单（加在既有 Export/Import Tasks 旁）和 WorkflowPanel 菜单都能打开：Export 页（勾选 Tasks/Workflows、Save panel 选保存路径、导出成功/错误）、Import 页（选文件→预览列表/冲突策略 Skip/Rename/警告绑定剥离、确认复选框「I understand imported tasks are disabled; webhooks are off」→ Apply 按钮、结果摘要）；不替换既有旧 Export/Import Tasks… 行为。
  - 新文件 `Features/Automation/`：`AutomationPackCore.swift`、`AutomationPackService.swift`、`AutomationPackSheet.swift`；复用 `TaskConfigHistoryCore`/`WorkflowConfigHistoryCore` 校验辅助但不把运行态/秘密带进包。

### 4.4 状态机、真值表与错误码

| 输入/状态 | preview | apply |
|---|---|---|
| 合法包、无冲突 | 全部 new | 新建、任务 disabled、工作流无 webhook/无 offer；返回 finalNames |
| 同名现有、policy=skip（默认） | 该条 conflict-skip | 跳过；包内引用它的 chain/dep 标 unresolved warning |
| 同名现有、policy=rename | conflict-rename，finalName=`X (2)` | 以 finalName 新建；包内引用重写；不触碰现有 |
| 包内自身重名 | invalid（duplicate-name） | 拒绝整包 `invalid-pack` |
| schema/版本/大小/坏 JSON/hash 不匹配 | valid:false + errors | `invalid-pack` / `pack-changed` |
| `expectedPackHash` 与当前文件不一致 | — | `pack-changed`，零写入 |
| 无 `confirm:true` | — | `confirm-required`，零写入 |
| 任务含 webhook/folder/feed trigger | 脱敏+`strippedBindings`/`requiresReconfig`，preview 明示 | 导入任务 disabled；触发清空/需重配；绝不带入 token/path/URL |
| 工作流含 webhook 或敏感输入默认值 | 显示 `webhookDisabled`/`sensitiveDefaultsStripped` | webhook=nil；敏感默认值 nil；不自动监听/不弹访问提示 |
| 导出路径已存在 | — | `output-exists`，不覆盖 |

错误码：`invalid-input`、`invalid-pack`、`unsupported-schema`、`pack-too-large`、`too-many-items`、`invalid-item`、`duplicate-name`、`pack-changed`、`confirm-required`、`output-exists`、`write-failed`、`apply-failed`。

### 4.5 UI 线框（文字）

```
┌ Automation Pack ────────────────────────────────────────── [Close] ┐
│ (Export)  (Import)                                                  │
│ Import: /tmp/desire-pack.json        SHA256 9f2a…  [Choose File…]  │
│ ┌ Tasks (3) ─────────────────────────────────────────────────────┐  │
│ │ ✓ Morning brief        new                                     │  │
│ │ ✓ Weekly ops           conflict → rename "Weekly ops (2)"      │  │
│ │ ⚠ Folder watcher       new · folder trigger cleared (re-set)  │  │
│ └────────────────────────────────────────────────────────────────┘  │
│ ┌ Workflows (2) ─────────────────────────────────────────────────┐  │
│ │ ✓ Login and export     new · webhook disabled                   │  │
│ │ ⚠ Lead capture         skipped (name exists)                    │  │
│ └────────────────────────────────────────────────────────────────┘  │
│ Policy: (•) Skip existing  ( ) Rename conflicts                     │
│ [x] I understand imported tasks stay disabled and webhooks are off  │
│                                             [Cancel]  [Import 2 items]│
└─────────────────────────────────────────────────────────────────────┘
```

### 4.6 性能与安全预算

- 性能：1 MB 包解析/预览 < 100 ms；apply 写入 < 300 ms；无网络；包文件上限 1 MB/200+200 项/200 步/64 KB prompt。
- 安全：导出剥离 secrets/token/secretRef/previousSecret/profile/container/contextPack/session/folder 路径/feed query；不含运行记录与提示词以外的页面值；导出文件 0600、原子写；导入只新建、无覆盖/无删除、任务默认 disabled、工作流无 webhook、无自动运行/无计划创建；不触碰页面/网络；错误不含 secret；包明文含 prompts/steps，UI 明示「pack is not encrypted」。

### 4.7 实现拆解与验收矩阵

- Core `AutomationPackCore.swift`（DTO、白名单转换、脱敏、canonical hash、校验、冲突/改名/引用重写、sensitivity 剥离）；`AutomationPackService.swift`（读 stores/导出/预览/应用/回滚）；`AutomationPackSheet.swift`；桥三端点+ep+`docs/BRIDGE.md`；AgentTasksView/WorkflowPanel 入口；本地化；快照夹具 `automationpack`；targeted 条目 `automation-pack`。新候补 W-19 同步补进 `docs/ROADMAP-BACKLOG.md` §2.4。

| 层 | 断言 |
|---|---|
| harness | DTO 白名单往返/缺省 Optional decode；所有敏感字段（token/secretRef/previousSecret/folder path/feed query/userinfo/profileID/containerID/contextPackID/sessionID/sensitive step value/sensitive input default）导出后 raw 文本不存在；canonical hash 稳定/篡改检出；大小/项数/步骤限制；冲突 skip/rename/同名去重/后缀生成；chainTo/dependsOn 重写与 unresolved；tasks 强制 disabled；workflow offerOnVisit false/webhook nil；invalid 分类；preview 纯函数不改输入；未知 builtin 拒绝。 |
| E2E `automation-pack` | 封闭实例创建带 webhook token/签名、folder trigger、profile/contextPack 的任务与带 webhook/sensitive 默认值的工作流；`POST /automation/pack/export` 到临时文件，检查权限 0600、文件内无任何 secret/UUID/path/query、hash 正确、已存在 output-exists；`preview` 不改变 `/agent/tasks` 与 `/workflow/list`；`apply` 缺 confirm / 错 hash 拒绝且零写入；skip 与 rename 两轮：新任务 disabled、新工作流 webhook 关闭/offerOnVisit 关闭/新 UUID、旧项不变、配置历史出现 created 记录；篡改包/hash 拒绝；旧 `/agent/tasks/export|import` 与备份导入回归不变；快照 `automationpack`；AX 按钮/复选框。 |
| 回归 | 既有任务导入导出 E2E/backup-e2e、workflow-config-history、task-config-history、workflow-hook-signing-e2e 的备份/恢复部分；`check-routes.py`、`check-conventions.py`、本地化。 |

### 4.8 风险与回退

- 风险：遗漏某个秘密字段（如 future 字段）进入导出；重命名引用重写不完整；两 store 应用部分成功；明文包含 prompts 被用户误当安全；旧任务 JSON 行为被影响。
- 缓解：采用**显式字段白名单构造**而非删字段，测试用哨兵秘密扫描 raw bytes；引用重写有 focused tests；先校验后写并失败回滚；UI 明示纯文本与剥离项；旧代码/端点完全不动。
- 回退：删除新端点/Sheet/入口，保留本地新文件仅 JSON 配置；无 DB/同步变更；已导入项是普通新任务/工作流（用户可删），回滚不破坏既有数据。

### 4.9 依赖与顺序

- 依赖 U-01 `DesireSheetScaffold`/`DesireSheetNotice`；复用 `TaskConfigHistoryCore`/`WorkflowConfigHistoryCore` 的配置校验与历史记录；批 2。

---

## 5. ⑤ VideoPro V-19：工程内自定义调色 Look 预设库（M）

### 5.1 用户场景

剪辑时反复调出喜欢的「胶片冷暖」或「人像通透」参数，希望保存成命名 Look，一键套到别的片段/片子，能重命名/删除，随工程保存和 `.dtlpack` 迁移，不再每次重新拉 9 个滑杆或重选 LUT。

### 5.2 现状依据（`main` `29620c30` 复核）

- **EXISTS**：`ColorPreset` 固定枚举 none/mono/warm/cool/film/clarity/custom（`TimelineCore.swift:1881-1890`）；`ColorGrade` 含 9 滑杆 + preset + lutPath + lutIntensity（`:1929-1985`）；调色检查器预设菜单固定 6 项、LUT 选择/健康/导出（`MultiTrackEditorView.swift:3538-3705`，菜单 `:3630-3632`）；`VideoEditorStore.setColorGrade/applyColorPreset/previewColorGrade/exportLUT/applyLUTToClips`（`VideoEditorStore.swift:941-985`、`:1133-1250`）；`TimelineCore.Project` 可编码字段含混音/范围等但无自定义 Look 集合（`TimelineCore.swift:649-735`）；`.dtl` 保存/加载（`VideoEditorStore.swift:2203-2270`）；`.dtlpack` 工程包与 LUT 重链已存在（`AutomationServer.swift:622-630`）；导出预设包 `VideoExportPresetPackageCore` 独立于调色（`VideoExportPresetPackageCore.swift:1-20`）。
- **MISSING**：工程级自定义 Look 模型/持久化/校验、管理 UI、命令/桥接口；`.dtlpack` 对 Look LUT 的收集/重映射（现有仅按 clip/项目 LUT 引用；需核实/扩展）。**已确认不是缺失**：内置预设、LUT 导入/烘焙/批量应用、调色撤销与 LUT 健康。

### 5.3 设计契约

**数据模型（Foundation-only，进 harness）**

- `TimelineCore.ColorLook`（新 `ColorLookCore.swift` extension）：`id UUID`, `name String`, `grade ColorGrade`, `createdAt Date`, `updatedAt Date`；`grade` 为保存时 `ColorGrade.normalize/clamped` 后的完整值（含 `preset`、`lutPath`、`lutIntensity`）；不接受中性 grade（无滑杆效果且无 LUT 强度 → `neutral-grade`）。
- `Project.colorLooks: [ColorLook]? = nil`（Optional，`CodingKeys`/`init(from:)`/`encode(to:)` 手写；缺键=nil；空数组归一为 nil；编码时 `nil` 不写键 → 无 Look 的旧工程 `.dtl` 字节不变；损坏/重复/非法条目 in-memory 宽容：`colorLooks` 解码失败降级为 nil 不拖垮整份 `.dtl`，逐条 sanitize（clamp grade、去重 id/名、截断 >50），必要信息写日志不静默覆盖用户工程）。
- 约束：name trim 后 1…40 字符、工程内大小写不敏感唯一、最多 50 个；`grade` 必须非中性；保存/重命名同名校验；删除只移 Look 不改任何 clip；应用把 `grade` 复制到 clip（一次 undo，旧 grade 被替换，LUT 路径/强度/预设一起复制；若 LUT 缺失沿用现有 LUT 健康提示，不阻止应用）。
- `ColorLookCore` 纯函数：`sanitized(looks)`, `upsert(project:name:grade:now:)`, `rename(project:id:newName:now:)`, `remove(project:id:)`, `apply(project:lookID:clipID:)`；失败码 `look-limit`/`duplicate-name`/`invalid-name`/`neutral-grade`/`look-not-found`/`clip-not-found`/`project-invalid`。工程内操作收口到 `VideoEditorStore`：
  - `saveColorLook(name:from clipID:) -> Result<ColorLook, ColorLookError>`
  - `applyColorLook(id:on clipID:)`, `renameColorLook(id:name:)`, `removeColorLook(id:)`；每个成功的写操作走 `commit()`（可撤销，工程脏标记/草稿/保存链路照旧）。
- `.dtlpack`：工程包收集与 LUT 重链把 `project.colorLooks[].grade.lutPath` 与 clips 的 LUT 引用同等对待（打包入包/打包后 remap 到包内路径/打开后恢复）；无 Look 的旧包行为不变；`.dtl` 重开保留 looks。
- 命令/桥：`POST /video/edit` 新增 action `colorlook`：`{action:"colorlook", op:"list|save|apply|rename|remove", id?, name?, newName?}`（支持既有 `session`/`file` 定向；作用于对应 `VideoEditorStore`）；返回 `{ok:true, looks:[{id,name,preset?,lutPath?,createdAt?}], ...}`，错误 `{error:...}` 统一风格；`videoEditor` Agent 工具描述追加 `colorlook` op 说明（**工具名不变**，若 Day-0 评估提示词/工具面变更成本过高则仅保留桥/UI，plan 注明可裁）；更新 `docs/BRIDGE.md`/ep 描述。
- UI：
  - 调色检查器预设 Menu（`ColorInspector`）保持内置项，追加 `Divider()` + 「Project Looks」区（列出自定义 Look，点击应用）+ 「Save Current as Look…」+ 「Manage Looks…」；无 Look 时显示灰字/不显示分组。
  - 新 `ColorLookSheet`（`DesireSheetScaffold`，宽 460 高 480）：列表（name、摘要：预设名/LUT 文件名/滑杆摘要、LUT missing 警告标）、行内 Apply/Rename/Delete（删除确认）；底部名称输入 + 「Save Current as Look…」；错误 banner 用 `DesireSheetNotice`；重命名弹出小输入（sheet 内 alert/TextField）；AX 标识 `video.colorlook.*`；新文案三语。
  - 菜单直接点 Look 应用（一步 undo）；管理 Sheet 内应用后关闭?（可选择保持打开或关闭；规划默认应用后关闭按快速操作，管理可重复）；重命名唯一性即时提示。
  - 快照夹具 `videocolorlook`（固定 2 个 Look，一个带 LUT 文件名）与 targeted 条目。

### 5.4 状态机、真值表与错误码

| 操作 | 前置 | 结果/错误 |
|---|---|---|
| save | clip 有非中性 grade、name 合法唯一、looks<50 | 新 Look 进入列表；无 grade/中性 → `neutral-grade`；重名 → `duplicate-name`；超限 → `look-limit` |
| apply | Look/clip 存在 | clip.colorGrade = look.grade（clamped/preset 保留），一步 undo；缺 LUT 文件仍应用但健康提示亮起 |
| rename | 新名合法且不等于其他 Look 名 | 更新 name/updatedAt，一步 undo；同名自身允许（无变化成功） |
| remove | Look 存在 | 只删 Look；不影响 clips；undo 可恢复 |
| 保存 `.dtl`/加载 | looks nil/空 | 同字节旧工程无 `colorLooks`；有 Look 往返相等（sort 保持） |
| `.dtlpack` | Look 引用受管 LUT | 打包收集/重链该 LUT；打开后 Look 的 lutPath 指向包内/恢复路径 |
| 坏数据 | project 含坏 Look 数组 | 仍能打开工程（不丢 clip）；坏项被忽略/sanitize，报告日志/诊断；不崩溃 |

### 5.5 UI 线框（文字）

```
Color Grading       [ Film ▾ ]  [Choose LUT…]  [Reset]
                    ├ None / Mono / Warm / Cool / Film / Clarity
                    ├ ─────────────
                    ├ Project Looks ▸  Portrait Warm   (apply)
                    │                 Night Film · LUT Kodak.cube
                    ├ ─────────────
                    └ Save Current as Look… / Manage Looks…

┌ Color Looks ─────────────────────────────── [Close] ┐
│ Portrait Warm   Film + sliders      [Apply][Rename][Delete] │
│ Night Film      Warm · Kodak.cube ⚠missing  [...]           │
│                                                     │
│ New look name: [____________]  [Save Current as Look]      │
└─────────────────────────────────────────────────────────────┘
```

### 5.6 性能与安全预算

- 性能：Look 列表最多 50；菜单/列表渲染 O(50)；保存/重命名/删除 < 10 ms；应用 = 复制结构体 + 既有调色预览重建（无新增渲染路径）；工程 JSON 增加每 Look 约 300–500 B，上限 < 30 KB；不引入后台任务/定时器。
- 安全/兼容：无文件读取新增（仅保存已有 LUT 路径字符串；渲染层已有健康/加载校验）；名字限长/唯一避免注入/UI 撑爆；旧 `.dtl` 无该键不变，新手写 Optional decode；撤销只改当前工程不写回已保存 `.dtl` 直到用户保存（既有行为）；`.dtlpack` 不新增外部路径泄漏。

### 5.7 实现拆解与验收矩阵

- 新 `ColorLookCore.swift`（模型 + 纯逻辑）进 `tests/run.sh` SOURCES；`TimelineCore.Project` 字段手写编解码；`VideoEditorStore` 方法；`MultiTrackEditorView` 菜单/Sheet；`ColorLookSheet.swift`；`VideoProCommands` `colorlook` op + tool desc；`.dtlpack` 收集/重映射扩展；快照/靶向登记。

| 层 | 断言 |
|---|---|
| harness | 保存/重命名/删除/应用纯函数真值表；名字 trim/长度/大小写唯一/上限 50/中性拒绝；grade clamp/preset/lut 字段保留；旧 Project JSON（无 colorLooks）解码且 encode 无 colorLooks 键；新 Project 往返（含 LUT 路径）；坏 colorLooks 不拖垮 Project；删除不改 clip；apply 替换整个 grade；undo 栈行为在 store 层由 E2E 验。 |
| E2E `video-color-look` | 起封闭实例/VideoPro 编辑会话，创建 fixture 工程（两视频/图片片段）；经 `/video/edit` 对 clip 设置滑杆+LUT，`colorlook save`；`list` 返回；`apply` 到另一 clip 后 `/video/state` 两 clip colorGrade 相等；`undo` 后第二 clip 恢复；`rename`/`remove`；保存 `.dtl` 重开 looks 仍在；`.dtlpack` 导出含 Look LUT 文件且重开/remap 后保留；错误码（中性/重名/超限/不存在）；菜单/Sheet AX 与快照 `videocolorlook`；既有 `video-clip-replace`/LUT 健康/调色测试回归。 |
| 回归 | `video-clip-replace-e2e.py`（colorGrade 保留）、LUT health/export 相关、`.dtlpack` 相关（project pack）回归；`check-conventions.py`；本地化；工具描述变更跑 capture/tool 夹具检查（无新工具名）。 |

### 5.8 风险与回退

- 风险：Project 编解码变更破坏旧 `.dtl`/`.dtlpack` 字节或解码；LUT 路径迁移遗漏导致 `.dtlpack` 打开后 Look LUT 丢失；撤销/草稿链漏提交；菜单/Sheet 复杂度导致检查器过宽。
- 缓解：字段手写 Optional + 无 Look 不写键 + 往返/旧文件测试；`.dtlpack` 复用现有 LUT 收集/重映射函数扩展并加测试；所有写操作走 `commit()` 与既有草稿调度；Sheet 内滚动固定宽 460。
- 回退：移除 `colorlook` 命令/UI/菜单即可；旧/新 `.dtl` 中 `colorLooks` 是可选键，回滚 app 版本会忽略该键（clip 已应用的 grade 仍在，只是丢管理列表）；`.dtlpack` 若扩展有问题可只保留工程内 Look 并关闭 pack 对 Look LUT 的收集（plan 明确该降级为可裁剪）。

### 5.9 依赖与顺序

- 依赖 U-01 的 `DesireSheetScaffold`；复用现有 LUT/Project 编解码/包机制；批 3；可与 I-18/O-20/P-18 并行。

---

## 6. ⑥ ImagePro I-18：单图导出水印与实时预览（M）

### 6.1 用户场景

给图片加水印发社交/交付时，用户希望在导出面板直接勾选/编辑文字或图片水印、实时看到最终位置/透明度/平铺效果，再导出 PNG/JPEG/WebP/HEIF/TIFF；不用打开 Agent 工具或批量目录，也不用另存后用别的软件叠加。

### 6.2 现状依据（`main` `29620c30` 复核）

- **EXISTS**：`ImageWatermarkParams`（text/image/位置 0…8/opacity/scale/rotation/tile/tileSpacing/colorHex，clamp）与 `ImageWatermarkValidation.error`（`ImageWatermarkRenderer.swift:8-59`）；渲染器 `render(_:params:)` 返回新 CGImage（`:61-88`）；Agent 工具 `setImageWatermark`（`BrowserToolProvider+Jobs.swift:647-681`，并支持 overwrite/Converted 输出）与批量水印 `ImageBatchWatermarkCore`/`batchWatermarkImages`（`ImageBatchEditCore.swift:86-100` 等）；ImagePro 导出管线 `ImageEditorSession.export`（composite→crop→scale→flatten→save，`ImageEditorSession.swift:1462-1550`）；导出 UI 是 popover `ImageExportOptionsSheet`（`ImageEditorView.swift:594-600`、`:1589-1740`）与 `ImageEditorCommands` `export` 动作（`ImageEditorCommands.swift:1444-1500`）；导出预设 `ImageExportPreset` 无 watermark 字段（`ImageExportPresetStore.swift:5-15`）。
- **MISSING/PARTIAL**：单图导出 UI/会话/桥导出参数均无 watermark；无导出前预览；PSD/ORA 分支绕过栅格 flatten（需明确不支持水印，不能静默忽略）；`ImageWatermarkParams` 校验/渲染在 AppKit 文件里，未进 harness（仅 Agent 路径用过）。

### 6.3 设计契约

- **纯逻辑抽取**：`ImageWatermarkCore.swift`（Foundation-only，进 harness）承载 `ImageWatermarkParams`（原 struct 移入并保持 Codable 字段兼容）、clamp、校验错误文案、导出参数解析/格式支持判定；`ImageWatermarkRenderer`（AppKit/CoreGraphics）只留 CG 渲染；原有 Agent 工具/批量调用点不需改字段。错误：`watermark-empty-text`、`watermark-image-missing`、`watermark-unsupported-format`（PSD/ORA 明确不支持）、`watermark-invalid-params`（非法位置/NaN 等经 clamp 后仍不合法的情况尽量直接 clamp，非法类型才拒绝）。
- **导出管线**：`ImageEditorSession.export(format:to:quality:scale:options:watermark:)` 新增默认 `nil` 参数（旧调用不变）：
  1. 若 `watermark != nil` 且格式为 `psd`/`ora`（含大小写扩展）→ 返回失败，设置 `lastExportErrorCode = "watermark-unsupported-format"`，不写文件；
  2. raster 格式：composite → cropRect → scale → 若 jpg 先铺白底 flatten → `ImageWatermarkRenderer.render`（最终输出像素上按短边比例定位/缩放，保持透明 PNG 的 alpha；校验失败不写文件）→ 保存；导出报告（`ImageExportIntegrityCore`）标记 `watermarkApplied` 不改变既有降级字段；不覆盖源文件（沿用 Save 新路径/命令显式 path，命令行为不改）。
  - 顺序与参数以最终输出尺寸为准：scale 后加水印，保证预览与导出观看一致；tile 平铺覆盖整图。
- **桥**：`POST /image/edit` 的 `export` 动作新增可选 `"watermark"` 对象（字段同 `ImageWatermarkParams`：kind/text/imagePath/position/opacity/scale/rotation/tile/tileSpacing/colorHex）；缺省/空 = 不加水印；非法/格式不支持返回 `{error: "...", code:"watermark-…"}` 且不写文件；成功 payload 追加 `"watermarkApplied": true`；更新 `ep`/`docs/BRIDGE.md` 对应 `/image/edit` 说明；不新增端点/工具名。`ImageWatermarkParams` 保持 Codable 字段名与现有 Agent 工具一致（`watermarkImagePath` 工具参数映射 `imagePath`）。
- **UI**：
  - 把 `Export Options…` 的 popover 改为新 `ImageExportSheet`（`DesireSheetScaffold`，宽 760 高 580；原 `ImageExportOptionsSheet` 内部布局复用/替换，保留预设菜单/格式/质量/缩放/色彩配置/位深/DPI/锐化）。
  - 左侧卡片：导出设置（格式分段/菜单、质量/缩放/锐化、Profile/位深/DPI、预设菜单 + Save Current as Preset…）。
  - 右侧卡片：**Watermark**（开关；类型 Text/Image 分段；文本输入或 Choose Image…（只接受 png/jpg/jpeg/tiff? 现有 renderer 用 NSImage 读取，选择面板限制 image types）；3×3 position 按钮组；Opacity/Scale/Rotation 滑杆；Tile 开关 + Spacing 滑杆（tile 时可用）；颜色 ColorPicker；Clear/Reset；显示 `watermark-unsupported-format` 提示当格式 PSD/ORA 且开关打开，且 Export 按钮禁用并说明原因）。
  - 预览区：输出效果缩略图（按最终 crop/scale/jpg白底/水印合成；最长边 ≤ 1024px，debounce 120ms，后台 `Task.detached`，generation token 丢弃过期结果；不修改 document/undo）。切换格式/比例/水印参数/预设即时刷新；无文档时占位。
  - 底部：`Cancel` + `Export…`（保存 panel → 后台/同步导出 → 成功 flash/既有 export report；失败显示错误 notice）。保留 AX 标识（新 `image.export.*`/`image.watermark.*`），原 `image-export-ora` 等既有标识继续存在。
  - 导出预设仍只保存编码参数；UI 小字注明水印不随预设保存（或预设菜单仅作用于编码设置）。水印状态保存在 `ImageEditorView` 会话内（关闭编辑器/换图清除或重置为 off；口径写清：每张图导出时设置，不写工程）。
  - 快照夹具 `imageexportwatermark`（固定预览图 + 文本水印参数）与 targeted 条目 `image-export-watermark`。
- **校验/限制**：text trim 后非空或 imagePath 存在可读；opacity clamp 0.05…1；scale 0.02…0.15；rotation -180…180；tileSpacing 0.1…0.5；position 0…8；colorHex 必须 #RRGGBB（非法回退 #FFFFFF 但 UI 保持可见格式）；图片水印文件只读本地；预览/导出不联网。

### 6.4 状态机、真值表与错误码

| 条件 | 预览 | 导出 |
|---|---|---|
| watermark=nil/off | 不叠水印 | 原样导出（与旧行为逐字节/像素一致） |
| raster + 合法 text/image | 叠加预览（debounce 最新） | 按上述顺序叠加后保存；`watermarkApplied:true` |
| raster + 空文本/坏图 | 提示校验错误，不显示错误叠加 | 拒绝写文件，error `watermark-empty-text`/`watermark-image-missing` |
| psd/ora + watermark on | 显示不支持提示；预览可仍显示普通导出效果但标灰/禁用 Export | 拒绝 `watermark-unsupported-format`，不写文件（绝不静默忽略） |
| scale ≠ 1 / cropRect 生效 | 预览按同一 crop/scale 算 | 水印基于最终输出尺寸；位置/比例与预览一致 |
| 快速拖动滑杆 | 取消/丢弃旧任务（token） | 不涉及导出 |
| 图片水印文件被删/不可读 | 提示错误/移除叠加 | 拒绝写文件 |

### 6.5 UI 线框（文字）

```
┌ Export Image ─────────────────────────────────────────────── [Close] ┐
│ ┌ Export settings ─────────────┐  ┌ Preview & Watermark ────────────┐ │
│ │ Format [PNG|JPEG|WebP|…]     │  │ [: preview thumb (fit)        ] │ │
│ │ Quality/Scale/Sharpen        │  │ [x] Add watermark                │ │
│ │ Profile / Bit depth / DPI    │  │ Text | Image  [ text field… ]    │ │
│ │ Preset… Save as preset…      │  │ Position  ┌─┬─┬─┐                │ │
│ │                              │  │           ├─┼─┼─┤                │ │
│ │                              │  │           └─┴─┴─┘                │ │
│ │                              │  │ Opacity ▬▬▬ Scale ▬▬ Rotation ▬▬ │ │
│ │                              │  │ [ ] Tile  Spacing ▬▬  Color ●    │ │
│ └──────────────────────────────┘  └─────────────────────────────────┘ │
│                                              [Cancel]  [Export…]     │
└───────────────────────────────────────────────────────────────────────┘
```

### 6.6 性能与安全预算

- 性能：预览源最长边 ≤1024px；水印预览 p95 < 150 ms（含 debounce 后），滑杆拖动不阻塞主线程且丢弃 stale 结果；全尺寸导出额外水印渲染（≤24MP）< 1.5 s，不重复合成超过一次；内存退出 sheet 释放预览位图；导出仍用原有保存路径。
- 安全：水印文字/图片路径仅本地；图片路径来源限制为面板选择或桥用户传入；不读取网络；不覆盖源文件；不注入脚本；错误不泄漏绝对路径以外敏感信息（路径用户自选）；PSD/ORA 明确拒绝避免“看似加水印实际没有”。

### 6.7 实现拆解与验收矩阵

- `ImageWatermarkCore.swift` 纯参数/校验/格式判定进 harness；`ImageWatermarkRenderer` 保留渲染；`ImageEditorSession.export` 扩展；`ImageExportSheet.swift`（替换 `ImageExportOptionsSheet` popover；`ImageEditorView` 改 `.sheet`）；`ImageEditorCommands` export 解析 watermark；`ep`/BRIDGE 更新；快照夹具/本地化/targeted。

| 层 | 断言 |
|---|---|
| harness | 参数 clamp 边界（opacity/scale/rotation/spacing/position）；文本空/纯空白、图片缺失/目录、颜色非法回退；格式支持判定（psd/ora 拒绝，大小写/带点）；Codable 往返；错误码稳定；导出顺序纯函数（若有）与不覆盖判定。 |
| E2E `image-export-watermark` | 封闭实例生成 fixture 图片/文档；`/image/edit` 打开或用现有 fixture 文档；无 watermark 导出 PNG 与基线一致；带文本水印导出 PNG/JPEG/WebP/HEIC/TIFF 成功且 `watermarkApplied:true`，用像素探针确认水印区域颜色变化/非水印区域保持；空文本/坏图/psd/ora 返回对应错误且不产生文件/不改已有输出；scale/裁剪下预览与导出尺寸关系；`GET /panel/snapshot?name=imageexportwatermark`；AX 开关/按钮存在；原有 `/image/edit` export 无 watermark 参数回归。 |
| 回归 | 既有 ImagePro 导出/预设/ORA/PSD/图层测试与快照；`check-routes.py`（若 `/image/edit` ep 文档更新）、本地化/格式门；`ImageWatermarkRenderer` 原 Agent `setImageWatermark`/批量水印无回归。 |

### 6.8 风险与回退

- 风险：修改 `ImageEditorSession.export` 影响 PSD/ORA 或多格式分支；预览/导出坐标不一致（crop/scale/白底顺序）；大图预览卡主线程；PNG alpha 被水印破坏；导出预设用户误以为保存水印。
- 缓解：参数默认 nil 保持旧调用；纯函数校验；预览和导出共用同一“准备输出图→叠水印”函数；预览限 1024px + generation 取消；格式明确护栏；预设旁注明。
- 回退：移除 watermark 参数/Sheet 新字段恢复到旧 popover/导出行为；无数据持久化/无 schema 变更；`ImageWatermarkCore` 抽取保持 Agent 调用兼容，可独立保留或撤。

### 6.9 依赖与顺序

- 依赖 U-01 `DesireSheetScaffold`/`DesireSheetNotice`；复用 `ImageWatermarkRenderer`/`ImageExportPresetStore`；批 3。

---

## 7. ⑦ 办公能力 O-20：PPTX 插入文字页（S–M）

### 7.1 用户场景

用户打开一份已有 `.pptx`，想快速补一页纯文字（标题 + 若干要点）而不破坏原有排版/图片/主题；可选择插入到末尾或某一页之后，保存为新文件，原文件不动；需要时还能在列表里读回这一页并继续编辑文字。

### 7.2 现状依据（`main` `29620c30` 复核）

- **EXISTS**：`PresentationViewerView` 有 `Insert Image Slide…` 菜单（宽/窄栏，`PresentationViewerView.swift:245`、`:293`、`insertImageSlide()` `:786-820`），无文字页入口；`PresentationSlideStructure.Op` 只有 reorder/duplicate/delete/hide/show（`PresentationSlideStructure.swift:8-16`），duplicate 在 `:122-172` 调 `PPTXSlideStructureCore.inserting`；`PPTXSlideStructureCore.inserting` 当前**继承被插页的 `hidden`**（`PPTXSlideStructureCore.swift:90-105`）；`PPTXImageCore` 已有 slide 路径/rId/slideID 分配、relationship/Content_Types 追加、图片页 XML 生成（`PPTXImageCore.swift:140-243`）；`PresentationImageInsert` 是完整 unzip→新增 slide/rels→写 presentation/rels/types→zip→`unzip -t`→读回校验并拒绝覆盖源/已存在输出的 I/O 模板（`PresentationImageInsert.swift:1-190`）；`PptxTextCore` 可读写已有 slide 段落（`PptxTextCore.swift:1-80`）；桥已有 `/documents/presentation/image-slide` 与 `/documents/presentation/structure`（`AutomationServer.swift:689-690`、dispatch `:5383-5386`）；测试 `pptx-image`/`pptx-slides`/`pptx-export` 等。
- **MISSING**：文字页 XML 生成、文字页 I/O 插入（指定位置/不继承隐藏）、UI/桥/测试；现有 `PresentationWriter` 只能从 outline 新建整套 deck，不能向已有 deck 插入单页。

### 7.3 设计契约

- **纯逻辑 `PPTXTextSlideCore.swift`（Foundation-only，进 harness）**：
  - `validate(title:body:)`：title trim ≤200 字符（换行折成空格）；body 文本按行拆、trim、去空行、每行 ≤300 字符、行数 ≤20、总字符 ≤8000；title 与 body 至少一个非空；剥离/拒绝非法 XML 控制字符（除 tab/newline 外）；返回规范化 `PresentationTextContent` 或失败码 `empty-content`/`title-too-long`/`body-too-long`/`too-many-lines`/`invalid-control-char`。
  - `slideXML(content:canvasWidth:canvasHeight:)`：生成标准 `<p:sld>`（`p:cSld/p:spTree` 必需 nvGrpSpPr/grpSpPr；标题与正文两个显式文本框或占位形状？采用显式文本框：标题框 + 正文框，使用主题色 `a:schemeClr val="tx1"`、`latin`/`ea` 默认字体、标题 28–32pt、正文 18–20pt、项目符号 `buChar`「•」、合理边距/宽度/高度（按 canvas 16:9 或已有尺寸比例，例如左右 5% / 上 6% / 标题高 14% / 正文剩余）；XML 全部转义 `&<>"'`；保留段落换行符转义；文本为空时框仍可出现但为空（或省略框；规范：标题/正文为空则仍建空文本框便于用户后续编辑？更简单：有内容才加对应 `<p:sp>`；两者至少一）。
  - `slideRelsXML(layoutPath:)` 仅 layout 关系（无媒体）；`addingSlideContentType` 仅加 slide override（不添加 media Default）。
  - 修改 `PPTXSlideStructureCore.inserting` 增参数 `hidden: Bool? = nil`：nil 沿用继承（保持 duplicate 旧语义与现有测试）；新文字页传 `hidden: false` 显式不继承；并加 `appending(_ xml:slideID:relationshipID:)`（或复用 after 最后一项 + false）与错误 `emptySlideList`（若 presentation 无 slide 无法插在末页：允许插入为空？PPTX 至少一页；拒绝 `malformed` 或直接支持生成首张？保持简单：空 deck 拒绝 `malformed`，已有 deck 至少 1 页）。
- **I/O `PresentationTextSlideInsert.swift`**（仿 `PresentationImageInsert`）：`insert(from:content:afterSlideIndex:to:)`，`afterSlideIndex` nil = 末尾，1-based 放映顺序（调用方换算 0-based 传 `after`）；校验源可读、输出 ≠ 源、输出不存在、内容合法；解包；选择版式（同 image insert 首个 `slideLayout*.xml`，或优先含 `<p:type type="obj">` / `<p:type type="body">` 的 layout？定义：优先找 `p:sldLayout` 根 `type` 为 `obj`/`titleOnly` 等正文布局，找不到回退第一个 layout；保证 rId1 指 layout）；分配 slide 路径/id/rId；写 slide XML + rels；更新 presentation.xml（用 `PPTXSlideStructureCore.inserting` 插到指定位置/末尾、`hidden:false`）、presentation rels、`[Content_Types].xml`；zip；`unzip -t`；`PresentationReader.read` 读回验证页数 +1、目标位置标题/要点文本匹配、其余页内容文本保持；失败清理输出；源文件只读不改（哈希前后断言）；所有其它 zip 成员字节保持（输入未改动；只新增两个部件并更新三个索引文件；新增 slide 无媒体）。
- **桥**：`POST /documents/presentation/text-slide {path, output, title?, bodyLines?:[string], body?:string, after?:int}`：`after` 为 1-based 放映顺序；省略/`0` = 末尾；`body` 与 `bodyLines` 二选一（lines 优先/拼接？判定：若都传报 `invalid-input`）；成功 `{ok:true, slides, slidePath, position, titleCharacters, bodyLines}`；错误 `invalid-input`（缺参/非法内容/内容空/非法 after）、`output-exists`、`same-path`、`malformed-package`、`io-failed`；不覆盖源/输出；加入 ep 文档 + `docs/BRIDGE.md`；`PPTXTextSlideCore` 经桥可测；不新增 Agent 工具名（若后续要暴露给 Agent 由工具面评审另开）。
- **UI**：
  - `PresentationViewerView` 宽栏/窄栏 Actions 在 `Insert Image Slide…` 旁新增 `Insert Text Slide…`（AX `pptx-insert-text-slide`）；打开 `PresentationTextSlideSheet`（`DesireSheetScaffold`，宽 540 高 520）：标题输入（单行）、正文 `TextEditor`（多行，说明每行一个要点）、位置 Picker「End of deck」/「After slide N」（列出 `1...document.slides.count`，显示页标题截断）、错误 notice、底部 Cancel/`Save As…`；确认后开 `NSSavePanel` 默认名 `<原名>-with-text-slide.pptx`；后台 `Task.detached` 调用 `PresentationTextSlideInsert`；`exporting` 锁按钮；成功 flash `Text slide added → <file> (N slides)`（与原文件/源不变）；失败 flash 具体错误；不关闭当前查看器、不修改源文档。若保存目标已存在：沿用原 image slide 行为由 `PresentationTextSlideInsert` 拒绝并有错误提示（不覆盖）；可在 UI 提示换名。
  - 快照夹具 `pptxtextslide` 与 targeted `pptx-text-slide`。

### 7.4 状态机、真值表与错误码

| 输入/操作 | 结果 |
|---|---|
| title 非空、body 空 | 一页仅标题框；成功 |
| title 空、body 多行 | 一页仅要点框；成功 |
| 两者空/全空白 | `empty-content`，不写文件 |
| body 有 `&<>"'`/中文/emoji | XML 正确转义，读回文本一致 |
| 位置末尾（nil/0/after=N） | 追加到 sldIdLst 末尾，不隐藏 |
| 位置 after=隐藏页 | 新页**不隐藏**（`show` 不继承），原隐藏页仍隐藏；顺序正确 |
| after 超出 1...N 或非法 | `invalid-input`，不写文件 |
| 源=输出或输出已存在 | `same-path` / `output-exists` |
| 源损坏/缺 presentation 等 | `malformed-package`，不写文件 |
| 原 deck 文本/媒体/版式/备注 | 其余 zip 成员逐字节不动；读回所有旧页文本/图片计数不变 |
| 输入含私有控制字符 | 拒绝或按校验规则处理，不产出坏 XML |

### 7.5 UI 线框（文字）

```
┌ Insert Text Slide ────────────────────────────── [Close] ┐
│ Title  [_____________________________________________]   │
│ Body   ┌─────────────────────────────────────────────┐   │
│        │ One bullet per line                         │   │
│        │ - …                                          │   │
│        └─────────────────────────────────────────────┘   │
│ Insert  (•) At end   ( ) After slide  [ 1 ▾ ]            │
│ ⚠ error notice (if any)                                  │
│                                 [Cancel]  [Save As…]     │
└──────────────────────────────────────────────────────────┘
```

### 7.6 性能与安全预算

- 性能：50–200 页典型 deck 解包/插入/重打包 < 1.5 s（后台，不阻塞主线程）；`unzip -t` + readback 保持现有成本；文本/文件上限避免超大文件；不加载媒体到内存。
- 安全：输出新文件，绝不覆盖源；zip 路径/成员仅按包内相对路径处理（沿用 `PresentationImageInsert` 的 `relativeFiles` 防路径逃逸）；XML 全量转义；非法控制字符拒绝；不执行宏/不解压外部路径；不联网；文件面板用户选择。`unzip -t` 与读回校验；失败删除半成品输出。

### 7.7 实现拆解与验收矩阵

- `PPTXTextSlideCore.swift` 纯逻辑；`PPTXSlideStructureCore.inserting` 增 `hidden`（默认兼容）；`PresentationTextSlideInsert.swift` I/O；`PresentationTextSlideSheet.swift` + `PresentationViewerView` 菜单；桥路由/ep/BRIDGE；快照/本地化/targeted；harness tests。

| 层 | 断言 |
|---|---|
| harness | title/body 边界/空/多行 trim/非法控制字符/转义 `&<>"'`；XML 包含必需结构/主题色/项目符号且不含注入标签；`inserting` 新参数 `hidden:false` 不继承隐藏、nil 保持旧继承；越界 after 错误；canonical 读回文本匹配纯函数输出。 |
| E2E `pptx-text-slide` | 用 `PresentationWriter` 生成 fixture deck（多页含隐藏页/媒体）；`POST /documents/presentation/text-slide` 末尾插入及 after 指定页插入两次：校验原文件 SHA 不变、输出存在且新页位置正确、隐藏被插页后新页不隐藏、旧隐藏页仍隐藏、`PresentationReader` 读回全部旧标题/新标题/要点、媒体/旧部件字节与源一致（zip 对比排除允许变更的3个索引 + 新部件）、`unzip -t`、`output-exists`/`same-path`/`invalid-input`/空内容、UI 菜单/Sheet AX 与快照 `pptxtextslide`。 |
| 回归 | `pptx-slides-e2e.py`、`pptx-image-e2e.py`、`pptx-slide-order-e2e.py`、`pptx-export-e2e.py`、`pptx-edit-e2e.py`；`check-routes.py`；本地化/格式。 |

### 7.8 风险与回退

- 风险：新页 XML 在 PowerPoint/Keynote 中版式不兼容（缺必需元素/命名空间）；隐藏继承回归导致新页不可见或 duplicate 行为改变；ZIP 重打包破坏其它部件；路径逃逸/非法字符。
- 缓解：显式文本框用标准 DrawingML 最小完整结构；`hidden` 参数默认 nil 保旧行为并加测试；源对照/逐字节检查；沿用已验证的 `PresentationImageInsert` I/O 模板；Day-0 用 LibreOffice/QuickLook/PresentationReader 打开；测试覆盖隐藏源页。
- 回退：新菜单/Sheet/桥/核心独立于既有 structure 路径（只增 `inserting` 可选参数）；回退提交即恢复旧行为，不涉及数据迁移/持久化。

### 7.9 依赖与顺序

- 依赖 U-01 Scaffold/Notice；复用 `PPTXSlideStructureCore`/`PresentationImageInsert`/`PresentationReader`/`PptxTextCore` 约定；批 3。

---

## 8. ⑧ 运营能力 P-18：实验决策证据快照与本地决策历史（M）

### 8.1 用户场景

运营者把 A/B 实验从 `running` 改为 `adopted/rejected/inconclusive` 时，需要留下“当时为什么这么判”的不可变证据：样本数、各变体均值、是否达到计划样本、是否口径可比、来源/时间窗/缺失样本/警告、关联帖子明细；之后指标继续更新或编辑实验，也能回看当时证据，而不是只看到一个会变的当前 verdict/最新 decision。

### 8.2 现状依据（`main` `29620c30` 复核）

- **EXISTS**：`PromotionExperiment`（title/hypothesis/campaign/metric/variants/plannedSamples/startedAt/endedAt/decision/notes）只存最新 decision（`PromotionExperiment.swift:8-113`）；`PromotionExperimentAnalysis.report` 从当前 posts 即时重算（`:124-230`，含 samples/average/missing/comparability/sources/windowedSamples/leader/warnings/detail）；`PromotionStore.setExperimentDecision` 直接改 `decision`/`endedAt`/`updatedAt` 并 persist（`PromotionStore.swift:874-883`）；面板实验行显示即时 report、决策菜单直接调用 set（`PromotionView.swift:495-578`）；周期报告 `PromotionReport` 只给实验一行摘要（`PromotionReport.swift:163-167`），冻结报告快照 `PromotionReportArchive*` 是按周期的整体周报（`PromotionReportArchiveCore.swift:1-12`、`:216-243`），不是按实验的决策证据；`PromotionReportArchiveService` 提供本地 `StorageRoot/promotion/reportSnapshots` 先例（`PromotionReportArchiveService.swift:6-17`）；无 decision history 存储/桥/UI。
- **MISSING**：决策时冻结证据快照、历史持久化/容错读取/上限/核验、决策变更事务、桥列表/详情/设置接口、历史 Sheet。

### 8.3 设计契约

- **纯逻辑 `PromotionExperimentDecisionCore.swift`（Foundation-only，进 harness）+ `PromotionExperimentAnalysis.Report/VariantResult` 增 Codable（手写宽容 decodeIfPresent 兼容未来字段）**：
  - `Snapshot` schema `desire-experiment-decision/1`：`id UUID`, `experimentID UUID`, `capturedAt Date`, `decision`, `previousDecision?`, `experiment`: `{title,hypothesis,campaignID?,metric,plannedSamples,variants,notes,startedAt}`, `report`（冻结 Report：metric/plannedSamples/variants[samples/average/missing]/isReady/leader/detail/missingSamples/comparable/warnings/sources/windowedSamples）, `samples`: `[Sample]`（postID, title, platform, variant, value?, source?, windowStart?, windowEnd?, publishedAt?；最多 200 条，>200 截断并置 `samplesTruncated=true`；仅取与 report 相同匹配规则且带指标的已发布帖）+ `samplesTruncated`, `contentSHA256`（对不含该字段 canonical JSON 排序键 SHA-256）。
  - 统计/报告从传入的 `(experiment, posts)` 生成；决策本身不自动变（只冻结）。容量：单快照 ≤ 256 KB（超限按采样截断近似？直接 `snapshot-too-large`，UI 提示；正常远小于）；每实验历史 ≤ 50 条（超出丢最旧，保留最新）；历史文件 ≤ 2 MB（写前裁剪旧条目）；文件名 `<experimentID>.json` 位于 `StorageRoot/promotion/experimentDecisionHistory/`。
  - `HistoryFile`: `{version:1, experimentID, entries:[Snapshot]}`；宽容解码：坏 JSON/缺字段条目跳过并生成 loadWarning，不让整文件失效；`validate(snapshot)` 校验 schema/experimentID/contentHash/样本计数/大小；`contentHash` 篡改 → `invalid-entry`；排序 `capturedAt` 倒序、同时间按 id 稳定。
  - 样本口径：复刻/复用 `PromotionExperimentAnalysis.report` 的匹配与 value 规则（已发布、variantLabel、campaign 过滤、metric 值、latest provenance/window）；保证快照内 report 与 samples 同一次输入一致（samples 的 variant average 可由 samples 复算且等于 report；有 missing 帖计入 report.missing 但不进 samples）。
- **存储/服务 `PromotionExperimentDecisionService`（@MainActor）**：
  - `history(experimentID:)` 读文件/内存缓存；`detail(experimentID:entryID:)` 校验并返回；`list` 只返 metadata（id/capturedAt/decision/previousDecision/leader/isReady/comparable/contentHash/changedFields?）。
  - `setDecision(experimentID:decision:note?:confirm:) -> Result`：
    1. 实验不存在 → `experiment-not-found`；decision 未变 → 无操作返回成功/或 `same-decision`（UI 菜单已禁用；桥返回 ok=true same=true 不写快照）；
    2. 计算当前 `report`（当前 posts，决策前）；若 `decision != .running` 且（!report.isReady || !report.comparable）且 `confirm != true` → 返回 `confirm-required` 并附报告摘要，不改变实验/不写文件；
    3. 构造 Snapshot（新 UUID，capturedAt now，previousDecision=当前 decision，decision=目标，note? 写入 snapshot 的 `note` 字段；不改变实验 notes）；写历史文件（临时文件+原子替换，chmod 0600；先保存旧内存状态用于回滚）；成功后更新实验（decision/endedAt（running→nil，其它→now）/updatedAt）并 persist（`PromotionStore.saveExperiment` 语义）；
    4. 若写历史失败 → 不改变实验，返回 `history-write-failed`；若更新实验失败（persist 无返回值时查询 store 状态/异常）→ 从历史文件恢复旧条目并返回 `apply-failed`；最多重试一次；最终状态必须满足“决策变了 ⇔ 历史有对应快照”。
  - 旧 `PromotionStore.setExperimentDecision` 保留，但 UI/桥改走 Service；删除实验：`PromotionStore.removeExperiment` 删除 `<experimentID>.json` 历史（本地文件 + 内存缓存）；同步删除路径也清；若删除失败记录日志不阻塞实验删除（孤儿文件可被后续清理/忽略）。
  - 不新增同步域/不改同步字段：`PromotionExperiment` 结构不增加历史字段；历史只本地文件；`GET /promotion/experiment/decisions` 等桥只在本地。
  - 历史文件/快照不写网络；不写页面文本；样本含 post title/url/platform 属本地运营台账。
- **桥/UI**：
  - `POST /promotion/experiment/decision {experimentID, decision, confirm?:bool, note?:string}` → `{ok:true, experiment:{...}, snapshot:{id,capturedAt,decision,...}, recorded:true}`；错误 `experiment-not-found`、`same-decision`(或 ok same)、`confirm-required`（附 `report` 摘要字段）、`history-write-failed`、`invalid-input`。
  - `GET /promotion/experiment/decisions?experimentID=<uuid>` → `{ok:true, experimentID, entries:[metadata], warnings?}`。
  - `GET /promotion/experiment/decisions/detail?experimentID=&entryID=` → `{ok:true, snapshot}` 或 `entry-not-found`/`invalid-entry`。
  - 新增 `ep` 文档与 `docs/BRIDGE.md`；不新增 Agent 工具名；决策菜单/历史不影响 `promotionReport` 生成（周期报告仍即时摘要）。
  - UI：`PromotionView.experimentRow` 增加历史图标按钮（clock.arrow.circlepath，AX `promotion.experiment.history.<uuid>`），打开 `PromotionExperimentDecisionHistorySheet(experimentID:)`（`DesireSheetScaffold` 720×540）：左侧/顶部历史条目列表（decision badge、日期时间、previous→decision、leader/readiness/cost?）；右侧/下侧详情（实验标题/假设/计划样本/各变体样本均值缺失/可比性/来源/时间窗/warnings/样本明细前 100 条、hash 前 12 位）；空态「No decision history yet」；刷新；只读 Close；坏文件 warning 条。决策菜单改走 Service：若 `!isReady || !comparable` 先弹确认 alert（说明原因，按钮 `Record Decision`/`Cancel`→ confirm true）再写快照；失败弹错误；`running` 可重开（记录快照）。成功后可刷新历史；保持现有颜色/布局。
  - 快照夹具 `promotionexperimenthistory`（固定两条快照，一条截断/警告）与 targeted 条目。

### 8.4 状态机、真值表与错误码

| 操作/状态 | 行为 |
|---|---|
| running → adopted/rejected/inconclusive 且 report ready+comparable | 不需 confirm（UI 菜单/桥直接可）；写快照含 frozen report 与 samples；实验 decision/endedAt 更新 |
| report !ready 或 !comparable 或无 leader | UI 需确认；桥无 `confirm:true` 返回 `confirm-required`；确认后仍记录，快照 report 如实 isReady=false/comparable=false/leader=nil，不伪造结论 |
| 目标 decision == 当前 | 不写快照；UI 菜单禁用；桥返回 ok + same=true 或 `same-decision`（定为 `{ok:true, recorded:false, same:true}`） |
| adopted → rejected（终态改判） | 记录新快照 previousDecision=adopted；endedAt 更新为 now |
| terminal → running（重开） | 记录快照 decision=running previous=旧值；endedAt=nil；保留旧历史 |
| 写入历史失败 | 实验不改，返回 `history-write-failed`；不存在“决策改了但无证据” |
| 实验不存在 | `experiment-not-found` |
| 历史文件损坏/条目被篡改 | 列表跳过坏条目并返回 warning；detail 返回 `invalid-entry`；不自动修复/删除原文件 |
| 删除实验 | 历史文件一并删除；失败只记日志 |
| 历史超过 50 条 | 写新条目后裁剪最旧，保留最新 50 |
| samples >200 | 只存前 200（按稳定顺序：帖子 publishedAt/id），`samplesTruncated=true`；report 仍按全量计算 |

### 8.5 UI 线框（文字）

```
Experiments
  [flask] Variant test · views        [inconclusive ▾] [↻ history] [✎] [🗑]
  A 3/2 · 120   B 3/2 · 98   Tied

┌ Decision History — Variant test ─────────────────────── [Close] ┐
│ ● 2026-12-21 14:20  running → inconclusive   [ready · comparable] │
│ ● 2026-12-20 09:10  running → adopted         [not ready]         │
│                                                                   │
│ Frozen evidence · 2026-12-21 14:20 · hash 9f2a…                  │
│ Hypothesis: …            Planned samples: 2/variant               │
│ A 3 samples avg 120 missing 0 · B 3 samples avg 98 missing 0      │
│ Sources: manual, export · Window: 2026-12-01~2026-12-21 · warn…   │
│ Evidence samples (6)                                              │
│  A  Post title … · views 120 · manual                             │
│  B  Post title … · views 98  · manual                             │
└───────────────────────────────────────────────────────────────────┘
```

### 8.6 性能与安全预算

- 性能：快照捕获 O(posts in experiment match)（通常 < 数千帖）；生成 + 哈希 < 50 ms；写文件 < 30 ms（原子）；历史读取按需文件；列表最多 50 条；文件 ≤2 MB；UI 详情按需解码，不在行 body 里扫描磁盘。
- 安全/隐私：仅本地文件（0600）；不含网页正文/凭据；不新增同步域/不写云端；样本 URL/title 属用户运营数据，仅本地 Sheet/桥（受现有本机桥/自动化权限保护）；历史只读显示；contentHash 可检篡改但不阻止本地用户修改；删除实验清历史；不修改既有同步实验结构。

### 8.7 实现拆解与验收矩阵

- `PromotionExperimentAnalysis.Report/VariantResult` Codable；新 `PromotionExperimentDecisionCore.swift`（快照/hash/文件/校验/裁剪）；`PromotionExperimentDecisionStore`（本地文件/缓存/load warning）+ `Service`（setDecision 事务/桥/删除）；`PromotionView` 菜单确认/历史按钮/错误；`PromotionExperimentDecisionHistorySheet.swift`；桥三端点+ep+BRIDGE；快照夹具；本地化/targeted；harness tests。

| 层 | 断言 |
|---|---|
| harness | 快照冻结：同一实验/帖子输入捕获后，改 posts 指标/追加帖子/改实验标题，旧快照 report/samples 不变；sample 复算均值与 report 一致；缺失帖计入 report.missing 不进 samples；samples>200 截断标记；samples 缺失/窗口 provenance 字段保留；Report Codable 往返/缺省字段；contentHash 稳定/篡改检出；历史裁剪 50/文件大小；宽容加载坏条目/坏 JSON；同 decision 不写；confirm 规则；id/顺序稳定。 |
| E2E `promotion-experiment-decisions` | 封闭实例种子 2 实验 + 多帖（含不同 campaign/未发/缺失/不同来源 window）→ `POST /promotion/experiment/decision` 未就绪无 confirm 返回 confirm-required 且无历史/实验不变；confirm=true 记录快照并改 decision/endedAt；列表/详情字段与 posts 相符；随后更新 metrics/追加帖子/编辑实验，旧快照不变；新决策产生第二条 previousDecision 正确；同 decision 不新增；重开 running endedAt nil 且保留历史；篡改历史文件后重启/列表 warning+detail invalid；桥错误 `experiment-not-found`/`invalid-input`；删除实验清理历史文件；Sheet AX/快照 `promotionexperimenthistory`；既有 promotion 实验/P-17 业务包测试回归。 |
| 回归 | `promotion-business-pack-e2e.py`（实验存储结构/字段不变）、既有 experiment harness、报告/快照测试；`check-routes.py`、`check-conventions.py`、本地化；同步域静态检查（无新域名）。 |

### 8.8 风险与回退

- 风险：决策与历史写入不一致；Report 结构未来扩展导致旧快照解码失败；样本口径与即时 report 漂移；同步/业务包无意包含/排除历史；本地文件损坏影响实验显示；删除实验误删历史或反向。
- 缓解：显式 Codable + 宽容缺省字段 + 快照冻结测试；setDecision 事务与回滚 + 单测；samples/report 同源函数；历史独立目录不碰 promotion 同步集合；加载容错/警告；删除只按精确 UUID 文件。
- 回退：历史文件/Sheet/桥/Service 均可独立移除；实验结构无变化、同步域无变化；已写的本地历史文件可保留或忽略；决策菜单可退回旧 setExperimentDecision（旧行为无历史）。

### 8.9 依赖与顺序

- 依赖 U-01 Scaffold/Notice；复用 `PromotionExperimentAnalysis`/`MetricProvenanceCore`/本地 `StorageRoot`/archive 模式；批 3。

---

## 9. 贯穿 ⑩ 可发现性 U-01：Sheet/弹窗统一视觉体系（二批迁移 + 新 Sheet 接入 + 防回归）

### 9.1 用户场景

用户打开任意设置的弹窗/导出/审批/查看器 Sheet 时，标题层级、图标块、分组卡片、字段间距、主次按钮、错误提示、空态与底部操作区保持一致，不再出现“有的像系统设置、有的像临时拼的”割裂感；开发者新增 Sheet 有现成外框与巡检，不再各写各的。

### 9.2 现状依据（2026-12-21 `main` `29620c30` 复核）

- **EXISTS（先行基础，未发版）**：`Views/Components/DesireSheetScaffold.swift:7-114`（窗口背景 + 38×38 accent 图标头 + 标题 16/副标 11.5 + actions/close + Divider + ScrollView 20/14 内边距 + 可选固定底栏 20/12；`appAccent` 经 environment）；`DesireSectionCard.swift:4-29`（controlBackgroundColor 0.45 + primary 0.06 描边 + 圆角 12）；已迁移 6 个：`WebAppInstallSheet`、`PasswordGeneratorSheet`、`PasswordEditorSheet`、`DownloadInspectionSheet`、`AddCustomFilterURLSheet`、`SiteFontSheet`（`03c811d7`）；WebApps 管理器/Manifest 更新页已重做（`9eaf43e9`）。定向验证：`text-zoom` 15/15、`webapp-launcher` 18/18、`webapp-manifest-update` 33/33；Debug build 0 warning。
- **基线统计（2026-12-21 `29620c30`）**：`grep -rn '\.sheet(' apps/macos/Desire --include='*.swift'` = **266** 处、跨 **77** 文件；`struct *Sheet` = **174** 文件，其中 **167** 个未使用 `DesireSheetScaffold`（含该文件自身不匹配命中，实际旧 Sheet 约 160+）。典型粗糙证据：
  - `PromotionExperimentEditorSheet.swift:30` 裸 `VStack`、`:104` 固定 560×430、`:113` 手写 110pt 标签列，无图标头/分组/底部操作区；
  - `PromotionReportArchiveSheet.swift:21`/`:176` 裸 VStack 860×560；`PromotionRunbookSheet.swift:38`/`:49` 580×620；
  - `TaskConfigHistorySheet.swift:59`/`:92` 760×580；`WorkflowConfigHistorySheet.swift:62`/`:95` 700×560；
  - 已迁移的 `DownloadInspectionSheet.swift:32-48`、`AddCustomFilterURLSheet.swift:48-65`、`PasswordEditorSheet.swift:38-55` 仍各自复制同一段红色 error banner（应收敛为共享 `DesireSheetNotice`）。
- **MISSING**：共享 notice/empty-state 组件；旧 Sheet 防回归基线/静态巡检；批量迁移的明确范围与视觉验收 fixtures。**不做**：一次性重写全部 160+ 旧 Sheet。

### 9.3 设计契约

**共享组件（`Views/Components/`）**

- 保留 `DesireSheetScaffold` 现有尺寸/间距/标题/头部/底栏 API；不破坏已迁移 6 个 Sheet 与 WebApps 两页；如需微调只做向后兼容默认值。
- 新增 `DesireSheetNotice`：`kind: .error/.warning/.info/.success`，图标 + 11.5/11 pt 文本 + 圆角 10 淡色底/描边 + 可选重试/关闭 actions；错误用 `.red.opacity(0.08/0.18)`，警告 `.orange`，信息 `.secondary/appAccent`；替换三处重复 error banner 与新 Sheet 的提示。
- 新增 `DesireSheetEmptyState`：SF Symbol + 12.5 medium 标题 + 11 secondary 说明 + 可选按钮；统一空态内边距/居中；用于新/迁移 Sheet 空列表。
- 规范（不新增运行时 token 系统，写进组件注释 + 验收）：
  - 宽度档：紧凑 420–480（小表单）、标准 520–620、宽 700–860（历史/报告/双栏）；高度固定或 `minHeight`；既有 fixture 依赖的尺寸保持原值（如 ReportArchive 860×560、Experiment 560×430、TaskHistory 760×580、WorkflowHistory 700×560）。
  - 头部：38 图标块（10 圆角 accent 0.14 + 15 semibold SF Symbol）+ 标题 16 semibold + 副标 11.5 secondary；右上 actions 小按钮 + 可选 Close；Divider opacity 0.5。
  - 内容：统一进 `ScrollView`（Scaffold 已提供）；分组用 `DesireSectionCard`（默认 padding 12/radius 12/fill 0.45）；组间距 10–12；字段标签 11 medium secondary、输入 roundedBorder 12.5；分割线 0.5。
  - 底部：固定 Divider + HStack，trailing Cancel（bordered/cancelAction）+ 主操作（borderedProminent + `.tint(appAccent)` + defaultAction）；destructive 加 `.role(.destructive)` 并按需确认框；禁止 `Color.accentColor`。
  - 列表行：图标/标题 12–12.5 medium/副标 11 secondary/右侧状态胶囊；hover 仅 List/按钮默认即可；不新增平涂强调色背景（沿用既有 `UI chrome` 规则；需要 hover 动效时按既定 Liquid Glass 规范）。
  - 无障碍/本地化：保留全部既有 AX identifier；新图标按钮必须有 `.help` + `accessibilityLabel`；新文案三语且避免仅省略号/大小写差异撞符号；错误/状态文案不硬编码英文。
- **静态防回归巡检**：`tests/check-sheet-scaffold.py` + 基线 `tests/sheet-migration-baseline.txt`（当前所有未迁移 `struct *Sheet` 文件按路径排序，一次性生成）：
  - 规则 1：任何 `*Sheet.swift`/定义 `struct ...Sheet` 的 Swift 文件若不含 `DesireSheetScaffold`，必须在基线中，否则失败（新 Sheet 必须用 Scaffold，或显式更新基线并说明理由）；
  - 规则 2：基线中的文件一旦使用 Scaffold 但未从基线删除 → 失败（保持基线单调缩小，防“迁了没登记”）；
  - 规则 3：基线文件不存在/重复 → 失败；
  - 排除 `DesireSheetScaffold.swift` 自身与 `Preview`/fixture 名称不误判；脚本自测样例；加入 `tests/run.sh` 静态门。
  - 目标：本版基线从 ~167 降到 ≤155（迁移 12 个旧文件；新 Sheet 不进入基线）。

**本版迁移范围**

- **已落地（基线）**：6 个既有 + WebApps 管理器/更新（`03c811d7`/`9eaf43e9`）；顺手把 3 个已迁移 Sheet 的重复 error banner 换 `DesireSheetNotice`（`DownloadInspectionSheet`、`AddCustomFilterURLSheet`、`PasswordEditorSheet`，保持视觉/AX 不变）。
- **Batch 1（12 个现有高流量 Sheet，全部保留原尺寸/AX/桥/快照行为）**：
  - Promotion（4）：`PromotionExperimentEditorSheet`、`PromotionReportArchiveSheet`、`PromotionRunbookSheet`、`PromotionBusinessPackSheet`；
  - 自动化/工作流（4）：`TaskConfigHistorySheet`、`WorkflowConfigHistorySheet`、`TriggerDecisionLogSheet`、`TaskRunArchiveSheet`；
  - Office（4）：`OfficePreflightSheet`、`OfficeCleanupSheet`、`OfficeBackupHistorySheet`、`PresentationTextEditorSheet`。
  - 每个文件：迁到 `DesireSheetScaffold`（icon/title/subtitle/actions/footer），原内容分组用 `DesireSectionCard`、错误/空态用共享组件，保持所有状态/回调/按钮 title/AX identifier/桥/快照夹具；不改变业务逻辑/持久化。
  - 例外：若某 Sheet 内嵌复杂分栏（如 ReportArchive 的 master-detail）可保留主体布局但套 Scaffold 头脚+滚动；尺寸仍按既有 fixture。
- **新 Sheet 直接接入（6 个本版新增）**：`AutomationPackSheet`(W-19)、`MonthlyUsageReportSheet`(A-17)、`ColorLookSheet`(V-19)、`ImageExportSheet`(I-18，替换原 popover)、`PresentationTextSlideSheet`(O-20)、`PromotionExperimentDecisionHistorySheet`(P-18)；必须用 Scaffold + SectionCard/Notice/EmptyState，不进入基线。
- **剩余 150+ 旧 Sheet**：保留基线，后续版本按模块分批；本规划 §15 记录下一批候选。

**视觉验证**

- 新增离屏快照 fixtures（6 个代表，覆盖三类宽度与卡片/列表/错误/空态）：`sheetpromotionexperiment`、`sheetpromotionreport`、`sheettaskhistory`、`sheetworkflowhistory`、`sheetofficepreflight`、`sheetimageexport`（I-18 的 ImageExportSheet 可复用其 fixture；U-01 只验外框；如 I-18 未落地则不拍该项，用 `sheet-colorlook` / `sheet-automationpack` 补位）；在 `AutomationServer` 的 panel snapshot 名单登记并加 `tests/sheet-design-e2e.py` 检查每个 PNG 非空、尺寸正确、可重复渲染。旧 Sheet 既有快照/测试保持通过（如 `promotionreportsnapshot`、`taskconfighistory`、`workflowconfighistory`、`promotionbusinesspack`、`office...`）。
- 手动观感检查留给用户过目（不假装自动验证）。所有代表性修改可通过既有 `--activate` 调试实例人工检视。

### 9.4 状态机、真值表与错误码

| 检查场景 | 结果 |
|---|---|
| 新 `struct XSheet` 未用 Scaffold 且不在基线 | `check-sheet-scaffold.py` 失败并列出文件 |
| 基线内旧 Sheet 迁移完并用了 Scaffold | 未从基线删除 → 失败（提示更新基线） |
| 基线文件被删/改名 | 失败（stale baseline entry） |
| 迁移 Sheet 删除既有 AX id / 改按钮标题 | 对应 E2E/AX 失败；review 拒绝 |
| 迁移后业务逻辑/桥/持久化变更 | 非 U-01 范围，单独拆项 review 拒绝 |
| 屏幕锁定/无 AX 权限的 UI 测试 | 按约定退出码 3 跳过（不计失败） |
| 快照 fixture 过大/尺寸不符 | E2E 失败（按既有 snapshot 检查口径） |

### 9.5 UI 线框（文字：组件结构）

```
DesireSheetScaffold
┌──────────────────────────────────────────────┐
│ [icon 38] Title 16 semibold        [actions] [Close] │
│           Subtitle 11.5 secondary            │
├──────────────────────────────────────────────┤
│ ScrollView (pad h20 v14)                     │
│  DesireSectionCard                           │
│   label 11 medium + control / rows           │
│  DesireSheetNotice (error/warning/info)      │
│  DesireSheetEmptyState (when empty)          │
├──────────────────────────────────────────────┤
│ Footer (pad h20 v12)     [Cancel] [Primary]  │
└──────────────────────────────────────────────┘
```

### 9.6 性能与安全预算

- 性能：Scaffold/Notice/EmptyState 为纯轻量 SwiftUI，不引入新状态/定时器；迁移不改变各 Sheet 数据加载/刷新路径；滚动容器保持单层（避免嵌套 ScrollView）；快照 fixture 在 init 备好数据（离屏可拍）。
- 安全：不改变各 Sheet 保存/导出/删除/审批语义；保留确认框（destructive）；不新增加载外部资源；不修改桥/持久化/AX 权限；三语新键避免撞符号（按 localization workflow 校验）。

### 9.7 实现拆解与验收矩阵

- `DesireSheetNotice.swift`、`DesireSheetEmptyState.swift`；`DesireSheetScaffold` 保持兼容；`check-sheet-scaffold.py` + baseline + `tests/run.sh` 接线；3 个已迁移 Sheet error banner 收敛；12 个现有 Sheet 迁移（可按 Promotion/自动化/Office 三个独立提交，减少评审面）；6 个新 Sheet 由各自条目使用；6 个快照 fixtures + `tests/sheet-design-e2e.py`；targeted 条目 `sheet-design`；本地化新键；文档（`docs/ARCHITECTURE-DECISIONS.md` 若需补“Sheet 体系”条目/AGENTS 设计约定不动则不加）。

| 层 | 断言 |
|---|---|
| 静态门 | `check-sheet-scaffold.py` 自测 + 当前仓库通过（基线约 155）；新增一个临时 `struct ProbeSheet` 未用 Scaffold 会失败；迁一个基线文件后不删基线会失败；`check-conventions.py` 无 `Color.accentColor` 等；本地化/格式门。 |
| 定向 E2E `sheet-design` | 6 个 snapshot fixture PNG 生成成功、尺寸匹配；迁移的 12 个 Sheet 对应既有定向/AX 套件通过（promotion report/business pack/runbook/experiment、task/workflow config history/trigger decisions/task run archive、office preflight/cleanup/backup history/pptx-edit）；`text-zoom`、`webapp-launcher`、`webapp-manifest-update` 回归；抽查迁移 Sheet 无缺失 AX 标识（脚本/测试清单）。 |
| 构建 | Debug clean build 通过（0 error；关注 warning 清零）；不改 pbxproj 文件列表（file-system-synced 组自动纳入新 Swift 文件；仅新增共享组件/Sheet/fixture 文件）。 |

### 9.8 风险与回退

- 风险：迁移固定尺寸 Sheet 导致原快照/坐标点击/布局溢出错位；改动业务回调引入行为回归；静态基线误伤合法例外（如非弹窗 `*Sheet` 类型、预览/fixture）；三语键/符号生成冲突；一次性改 12 个文件 review 面大。
- 缓解：保留原 frame 尺寸与 AX id；业务逻辑零改动；按 Promotion/自动化/Office 三个独立提交 + 每批跑对应旧测试；基线规则只针对定义 `*Sheet` 且未用 Scaffold 的源文件，例外名单显式；本地化逐批跑覆盖/格式/冲突检查。
- 回退：每个迁移文件独立/按组可 revert；共享 Notice/EmptyState 为增量组件；静态巡检脚本若误报可先从 `tests/run.sh` 摘除再修（不阻塞发版回归）；旧 Sheet 保持原样可用。

### 9.9 依赖与顺序

- U-01A 共享组件 + 巡检基线 + 3 个已迁移 banner 收敛必须最先（批 0），后续所有新 Sheet 依赖；U-01B 12 个现有 Sheet 迁移按组在批 1–2 完成，不阻塞各主题新功能实现（新 Sheet 只需 Scaffold API 已存在）。U-01 为贯穿 ⑩，不占八主题配额。

---

## 10. 已落地先行项（main 已有，未发版，随本版发布）

以下均为 v0.9.46 之后落在 `main` 的改动，已计入基线，不重复作为 v0.9.47 新项：

1. **Web App 启动器独立兜底图标**（`2674cfc7`）：无 manifest/favicon 时用按名称/host 稳定的字母渐变图标替代浏览器图标，启动时刷新既有启动器；`webapp-launcher` 18/18、harness 10355/0。
2. **Web Apps 管理器 / Manifest 更新页重做**（`9eaf43e9`）：卡片列表 + 搜索 + 胶囊 Open 菜单 + 紧凑图标动作；更新页状态摘要/Changes/History 卡片 + 固定头脚；新增 4 个三语键（本地化 10595）；`webapp-manifest-update` 33/33。
3. **共享 Sheet 组件与首批 6 弹窗迁移**（`03c811d7`）：`DesireSheetScaffold`/`DesireSectionCard` + WebAppInstall/PasswordGenerator/PasswordEditor/DownloadInspection/AddCustomFilterURL/SiteFont；`text-zoom` 15/15、conventions 1999 文件无违规。
4. **规划输入记录**（`29620c30`）：B-21 CLI、U-01 Sheet UI 入 `ROADMAP-BACKLOG.md` §2.11 与 `ROADMAP.md`。`CHANGELOG.md [Unreleased]` 已记前 3 项用户可见改动。

---

## 11. 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）

| 轨道 | 本版取值 | 说明 |
|---|---|---|
| ⑪ DPP 持续完善 | **F-17 承担本轮盘点** | 本轮盘点覆盖适配器契约/优先级、JS 解析层、DevTools 检查器、桥 `/protocol/inspect`、相关 E2E/回归：结论是来源/遮盖可见性缺口（F-17），不修改协议/schema/适配器选择顺序、不新增适配器。 |
| ⑫ Website | **本版无改版** | 无站点内容/SEO/页面改版；发版日按 §4.2/发版清单同步版本号、下载链接、SHASUMS、What's New 要点；保持 tag 对齐。 |
| ⑬ desire-tools（Rust 扩展） | **本版无 Rust 改动** | B-21 CLI 为原生 Swift，不走 sidecar、不加侧车命令；W-19/A-17 等均在 Swift/Foundation；无新 extractor。`release.sh` 仍跑既有 Rust 质量门（基线应全过），推送后无需 Rust 改动 CI 额外关注（B-21 无 Rust task）。 |

---

## 12. 贯穿、跨条目契约与工程约定

### 12.1 可靠性与可发现性（⑨⑩）

- 每项随交：Foundation-only Core（进 `tests/run.sh` SOURCES + `tests/main.swift`）、定向 E2E（登记 `tests/targeted.json` + 过 `check-targeted.py`）、适用时离屏快照、三语新键（过覆盖/格式/冲突门）、AX 标识与 help、桥端点 `ep(...)`/`docs/BRIDGE.md` 同步、`CHANGELOG.md [Unreleased]`（`python3 scripts/changelog.py add <Type>`）、`WhatsNewCatalog` 三语亮点（≥3 条）。
- 无新 Agent 工具名：`toolDefs` 数量不变（V-19 仅既有工具描述增 action 说明，更新后跑 capture/tool 夹具静态门；若评分担心工具描述改动则裁为只留桥/UI）；无新同步域；无新持久必需字段（新增字段全 Optional + 手写 `decodeIfPresent`）。
- 错误约定：新 Agent 工具没有；新桥/服务错误用 `{ok:false, code, error:"Error: <code>"}` 或既有对应端点风格（如 `/image/edit` 的 `{error, code?}`、`/video/edit` 的 `{error}`）保持一致；CLI 统一 `{ok:false,code,error}` + 退出码；不把失败写成成功或静默降级。

### 12.2 共享文件、新目录与 Xcode 工程

- 新目录：`apps/macos/DesireCLI/`（CLI 目标）、`apps/macos/Shared/`（`CLIContractCore.swift`，同时加入 app/CLI 两个 target 与 harness SOURCES）；app 内：`Features/Automation/`（W-19）、`Features/CLIControl/`（B-21 app 控制/设置）、`Features/Agent/MonthlyUsage…`（A-17 可放 Agent 目录内）；其他按 Feature 目录分层（Model/Store/View 规则）。
- Xcode 工程：新增 `DesireCLI` command-line tool target、app target dependency、Copy Files 到 `Contents/Helpers`；`apps/macos/Shared/` 显式 PBX 文件引用（两 target）不走同步组以免影响 app 同步组；新文件若在 `apps/macos/Desire/` 下则自动纳入（无需改 pbxproj 文件列表，但需确保新 target 不误收 app 源）。Day-0 先验证 `xcodebuild -project ... -target DesireCLI` / scheme 构建与架构。
- 禁止并发构建/测试（按 AGENTS 规则）；每次构建用指定 `DEVELOPER_DIR` 与 `SWIFT_ENABLE_BATCH_MODE=NO`；Release 双架构干净构建记录 warning（仅记录不阻塞，但本地清零）。

### 12.3 统一约定（本地化 / 安全 / 数据）

- 本地化：新增键必须三语（en/zh-Hans/zh-Hant），用 `json.dumps(ensure_ascii=False, indent=2)+"\n"` 往返；避免只差省略号/大小写/符号的键（会撞 Swift 符号生成）；动态 UI 字符串用 `String(localized:)`/format 顺序与英文一致；新键先查重再入 catalog，跑 `check-localization-coverage.py`/`check-localized-formats.py`。
- 持久化：新字段 Optional + `decodeIfPresent`；本地文件写原子/临时替换 + 校验；导出类文件默认 0600；不覆盖源/已存在输出（除非明确 overwrite，本版各导出不设覆盖）；OOXML 写后 `unzip -t` + 独立回读；安全/转换写新文件；不改用户现有偏好（测试封闭）。
- 安全：不重开 Sandbox；不触碰 `/Applications/Desire.app`；测试只走封闭实例/开发构建；不接新网络请求（A-17/F-17/W-19/V-19/I-18/O-20/P-18 全本地；B-21 仅本机 Unix socket/LaunchServices）；token/秘密不落日志/包/导出；不把用户页面/输入值带进新数据。

### 12.4 跨条目依赖与耦合

- U-01A（Scaffold 兼容/Notice/EmptyState/巡检基线）先于所有新 Sheet 与 12 个迁移；U-01B 不阻塞其他项新 Sheet（只需 Scaffold API 存在）。
- B-21 与 U-01 设置分组共用组件视觉，但 CLI socket/打包独立。
- A-17 复用 UsageStats/CostBudgetCore；不依赖 F-17/W-19。
- F-17 与 DPP 既有模块强关联，不改运行语义；不依赖其他项。
- W-19 与 U-01 Scaffold；复用 Task/Workflow 配置历史 Core 的校验/白名单，不依赖两者新变更。
- V-19 与 `.dtl`/`.dtlpack` 耦合，需同步扩展 pack LUT 收集/重映射；不涉及其他项。
- I-18 替换 `ImageExportOptionsSheet`，与 U-01 重叠：由 I-18 一次完成新 Sheet 并满足 U-01 规范（不重复迁移）；U-01 的 `sheetimageexport` fixture 可由 I-18 提供/补位，两个提交按依赖先后 land。
- O-20 与 U-01 新 Sheet；`PPTXSlideStructureCore.inserting` 签名变更需保持旧调用测试。
- P-18 与 U-01 新 Sheet；不改 PromotionExperiment 同步结构；与 P-17 业务包回归。

---

## 13. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 13.1 五维能力证据（每项验收按此）

| 项 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| B-21 | CLI 子命令/帮助/退出码；控制开关偏好默认 false | LaunchServices 伴生 app；深链 search；socket 命令→Tab 操作；打包签名 | 终端命令生效；状态/标签列表；设置页开关/安装；helper `version` | token/socket 文件权限与跨重启重建；安装软链接幂等 | 控制关闭/未运行/未授权/冲突退出码；陈旧 socket 清理；签名/架构校验失败阻断发布 |
| A-17 | 月份参数/报告 schema/导出包 schema/预算仅当月 | 桥 GET/export/verify；UI Sheet 按钮；AgentsStats 入口 | 月份切换/KPI/模型日表/导出核验结果；快照 | 导出包 manifest/hash/CSV 回读校验；源数据不变 | invalid-month/output-exists/篡改验证失败；unknown/partial 不伪造 `$0` |
| F-17 | provenance 字段/source 枚举；内部 layer 键 | parse 保存快照；`/protocol/inspect` 增量；DevTools 区块 | 行来源 tag/优先级链/遮盖列表；AX/快照 | 导航清空；解析后快照与当前候选区分；无持久 schema | verified=false/unknown 降级；不改合并结果；无协议/禁用/自动停用显示 |
| W-19 | pack schema/白名单/限制；UI sheet | 桥 export/preview/apply；两 Store 新建；历史记录 | 导出文件、预览冲突/剥离警告、导入结果 | 包 hash/回读；导入项重启后存在且 disabled；无覆盖 | 缺 confirm/hash 变/坏包/部分写失败回滚；旧导出/备份不变 |
| V-19 | ColorLook 模型/项目 Optional 字段/50 上限 | Store 方法/菜单/Sheet/`/video/edit colorlook` | 保存/应用/重命名/删除、菜单快捷应用、Sheet 列表 | `.dtl` 旧文件无键/新文件往返；`.dtlpack` LUT 收集/重映射 | 中性/重名/超限/不存在错误；坏数组不拖垮工程；undo 恢复 |
| I-18 | watermark 参数/校验/格式支持判定 | export 管线/桥参数/新 `ImageExportSheet` | 实时预览 + 导出文件像素验证；不支持格式提示 | 预览会话不写文档；导出文件回读/像素；旧导出无参数一致 | 空文本/坏图/PSD/ORA 拒绝且不写文件；预览取消丢弃旧任务 |
| O-20 | 文字内容校验/PPTX 模板/after 参数 | 新 IO/桥/UI Sheet/菜单 | 菜单插入、Sheet 标题正文位置、flash 成功 | 输出新 pptx 回读；源哈希不变；重开可读 | 空内容/越界/已存在/损坏拒绝；zip/readback 失败清理输出；隐藏不继承 |
| P-18 | 快照 schema/上限/confirm 真值 | Service setDecision 事务；三桥端点；历史 Sheet | 决策确认/历史列表/冻结详情 | 历史文件 0600/50 条/删除清理；重启读取/坏条目隔离 | confirm-required/写入失败不改决策/篡改 invalid-entry/同决策不写 |
| U-01 | 组件规范/迁移名单/基线 | 12 迁移 + 6 新 Sheet + 静态巡检 | 视觉一致、AX 保留、离屏快照 | 无新持久化；旧文件/测试不回归 | 巡检抓新增/陈旧基线；逐组 revert；UI 跳过按退出码 3 |

### 13.2 定向 E2E 与回归矩阵（目标；实测回填）

| 检查 | 覆盖 | 目标断言（概要） |
|---|---|---|
| `desire-cli` | B-21 | 离线命令/安装软链接/控制开关/权限/令牌轮换/导航/不碰安装版/helper 签名（打包后置检查） |
| `monthly-usage-report` | A-17 | 月份边界/三成本态/预算当月/导出/verify/篡改/快照 |
| `dpp-provenance` | F-17 | 候选优先级/遮盖/适配器原因/inspect 字段/DevTools 快照/无副作用 |
| `automation-pack` | W-19 | 脱敏扫描/预览只读/冲突 skip+rename/导入安全默认/哈希/旧接口回归 |
| `video-color-look` | V-19 | 保存/应用/撤销/重开/`.dtlpack`/错误码/快照 |
| `image-export-watermark` | I-18 | 无参数回归/像素验证/格式拒绝/预览快照/AX |
| `pptx-text-slide` | O-20 | 末尾/指定位置/隐藏不继承/源不变/回读/错误/快照 |
| `promotion-experiment-decisions` | P-18 | confirm 门槛/冻结/后续指标不改快照/篡改/删除清理/快照 |
| `sheet-design` | U-01 | 6 fixtures 快照 + 静态基线 + 迁移 Sheet 相关旧套件通过 |
| 回归面 | 跨项 | `text-zoom`、`webapp-launcher`、`webapp-manifest-update`、`dpp-adapter`、`dpp-action-preflight`、`context-continuity`、`workflow-config-history`、`task-config-history`、`workflow-hook-signing` 备份段、`backup-e2e`、`video-clip-replace`、VideoPro LUT/工程包相关、ImagePro 导出/ORA/PSD/预设、`pptx-image`/`pptx-slides`/`pptx-slide-order`/`pptx-export`/`pptx-edit`、`promotion-business-pack` 与实验测试、`check-routes.py`、`check-localization-coverage.py`、`check-localized-formats.py`、`check-conventions.py`、`check-targeted.py`、`check-instance-targeting.py`、`check-ignored-sources.py` |

发版级：`release-gates.sh 0.9.47`（Release 增量构建 + 冒烟）；`tests/run-190.sh` 一次（B-21 启动/深链/控制路径）；`tests/agent-eval.py` 一次（英文封闭实例；无新工具名，V-19 若更新工具描述需确认类型）；perf 按需（B-21 启动新增偏好读取/监听判定，默认关闭应无回归；若实施时测到启动路径变化明显，跑 `perf-probe --only perf` 后台自动项，不算阻塞）；`check-whatsnew --require 0.9.47`；本地化门。

### 13.3 第 0 天 Go/No-Go（编码前最小验证，失败整项顺延并记录）

1. **B-21 打包/签名**：先用最小 `hello` CLI target 验证 Xcode 构建/复制到 `Contents/Helpers`/双架构 `lipo`/`sign-app.sh` 签名/`codesign --verify --deep --strict`/zip 后仍有效；验证 `NSWorkspace.open([desire://cli/search], withApplicationAt: debugAppURL)` 只把事件送给 Debug 实例。失败 → 降级为独立构建脚本产物（仍随 app 打包）或顺延 B-21。
2. **B-21 socket**：最小 AF_UNIX 服务验证 `/tmp/desire-cli-<uid>` 0700/文件 0600/长 dataDir 路径哈希短路径/并发与超时；失败 → 调整 socket 路径策略（不改用 TCP）。
3. **U-01 基线**：跑 `check-sheet-scaffold.py` 对当前仓库生成基线，确认 12 个目标文件均在基线、6 个新 Sheet 不会误入；至少迁一个 Sheet 验证 AX/快照/编译不变。失败 → 调整规则/候选文件名。
4. **F-17 来源可行性**：在 fixture 页加 JS 内部键并验证 `DesireProtocol` 解码忽略未知键、`effectiveProtocol` 不变、pageProtocol 工具输出无该键；`DPPProvenanceCore` 重放结果与 `merged` 相等。失败 → 不改 JS 返回，仅做宿主已知候选来源（缩范围/顺延）。
5. **V-19 旧工程**：用真实旧 `.dtl` fixture 验证加 `colorLooks` 后无键编码字节不变/旧文件解码；`.dtlpack` LUT 收集点清单确认。失败 → Look 只存滑杆+内置预设、不存 LUT 路径（裁剪）或顺延。
6. **I-18 预览/导出**：最小 fixture 验证 preview 1024px 渲染与最终导出像素位置一致、PSD/ORA 拒绝不写文件、现有导出加默认参数输出不变。失败 → 缩小为仅弹窗选项不再实时预览（降级）或顺延。
7. **O-20 读回**：生成最小文字页 XML 用 `PresentationReader.read` 读回标题/要点正确；隐藏源页插入后新页不隐藏且旧页仍隐藏。失败 → 调整 XML 模板或顺延。
8. **W-19/P-18/A-17 Core**：分别验证白名单导出哨兵秘密扫描、快照哈希/Decision 事务回滚、月报与预算/统计等式 harness 测试雏形。失败 → 按对应设计降级（如 P-18 只做历史查询/先不做 confirm 事务、A-17 仅导出 JSON、W-19 不含工作流）或顺延。

---

## 14. 批次、依赖与提交顺序

> 每项独立提交；允许 B-21/U-01 按可独立构建的子步拆 commit，但每步必须绿灯；不把无关改动混在一起。

| 批 | 提交/条目 | 依赖 | 提交内容（验证） |
|---|---|---|---|
| 0 | `U-01A` 共享 Sheet 组件增强 + 静态巡检基线 + 3 个已迁移 banner 收敛 | 无 | `DesireSheetNotice/EmptyState`、`check-sheet-scaffold.py` + baseline、`tests/run.sh` 接线；`text-zoom`/webapps 回归；harness/静态门 |
| 0 | `B-21A` `desire` CLI 离线/安装/打包签名骨架 | 无（可与 U-01A 并行但顺序提交） | `Shared/CLIContractCore`、`apps/macos/DesireCLI`、新 target/Copy Files、`sign-app.sh`/`release-local.sh` helper 校验、`install-cli`/open/search/internal/version；harness + 构建 + helper 签名冒烟（控制面可空实现） |
| 1 | `B-21B` CLI 控制面 + 深链 + 设置页 + 桥管理端 + E2E | B-21A | `CLIControlService/Server`、`desire://cli/search`、Settings Command Line、`/cli/control`、`desire status/tabs/navigate`、`desire-cli` E2E、BRIDGE 文档 |
| 1 | `U-01B1` Promotion 4 个 Sheet 迁移 | U-01A | `PromotionExperimentEditor/ReportArchive/Runbook/BusinessPack` + 相关旧测试/快照通过、基线缩小 |
| 1 | `U-01B2` 自动化/工作流 4 个 Sheet 迁移 | U-01A | `TaskConfigHistory/WorkflowConfigHistory/TriggerDecisionLog/TaskRunArchive` + 旧测试/快照、基线缩小 |
| 1 | `U-01B3` Office 4 个 Sheet 迁移 + 6 个快照 fixtures + `sheet-design` E2E | U-01A/U-01B1/B2 | `OfficePreflight/OfficeCleanup/OfficeBackupHistory/PresentationTextEditor`、fixtures、`tests/sheet-design-e2e.py`、baseline 更新 |
| 2 | `A-17` 月度用量/成本报告与导出核验 | U-01A | Core/Service/Sheet/桥/快照/E2E/本地化/文档 |
| 2 | `F-17` DPP 来源/优先级检查器 | 无 | Core/JS layer/state/inspect 增量/DevTools 区块/快照/E2E/BRIDGE |
| 2 | `W-19` 自动化配置迁移包 | U-01A | Core/Service/Sheet/桥/入口/快照/E2E/BACKLOG 更新（W-19 行） |
| 3 | `V-19` 自定义调色 Look 预设库 | U-01A | Core/Project 字段/Store/菜单/Sheet/`.dtlpack` 扩展/桥/E2E/快照 |
| 3 | `I-18` 单图导出水印与预览 | U-01A | WatermarkCore/export 管线/`ImageExportSheet`/桥/E2E/快照/BRIDGE |
| 3 | `O-20` PPTX 插入文字页 | U-01A | TextSlideCore/inserting hidden/I/O/Sheet/菜单/桥/E2E/快照/BRIDGE |
| 3 | `P-18` 实验决策证据快照与本地历史 | U-01A | Report Codable/Core/Store/Service/View/Sheet/桥/E2E/快照/BRIDGE |
| 4 | 文档收口（实施记录/ROADMAP/BACKLOG/AGENT-HISTORY/CHANGELOG 校验） | 全部 | 只追加状态与链接；不提前改历史结论 |

- 推荐实际执行顺序：U-01A → B-21A → B-21B → U-01B1/B2/B3（可穿插）→ A-17 → F-17 → W-19 → V-19 → I-18 → O-20 → P-18。每个 commit 后跑该条定向检查 + harness；构建不要与测试并发；Debug 构建至少每批一次；发版前 Release 双架构。

---

## 15. 风险登记、候补池与 DoD

### 15.1 风险总表

| 风险 | 影响 | 缓解 | 回退 |
|---|---|---|---|
| 9 项容量偏大 / U-01 迁移面广 | 半成品或延期 | P0 先做 B-21/U-01A；按 §0.2 指定裁剪顺序；U-01 分 3 组提交；新 Sheet 仅依赖 Scaffold API | 顺延后段项并在规划/发版记录写明，不静默缺主题 |
| B-21 新 target/packaging/signing 破坏发布 | 发版阻塞/更新验签失败 | Day-0 最小 target + helper 显式签名 + release-local 校验 + 双架构；不改 app bundle id/entitlements | 移除 helper target/copy；离线命令可先裁只留 install? 整体回滚提交 |
| B-21 socket/令牌本机攻击面 | 未授权控制标签 | 默认关；0700/0600；token 常量时间；无 TCP；只窄命令；超时/限大小；不记录 token；测试封闭 | 关闭控制面服务/整段回退；离线命令不受影响 |
| U-01 改布局破旧快照/AX | 回归失败 | 保留原 frame/AX/桥；逐组跑旧套件；新 Sheet 才用新布局 | 按组 revert；巡检脚本可单独停用 |
| F-17 误报来源 | 信任受损/排障误导 | Core 重放 `verified` 对比真实 effective；测试覆盖真值表；不改运行路径；unknown 如实表示 | 移除 provenance 字段/面板区块；无数据迁移 |
| W-19 秘密泄漏/半残导入 | 隐私/意外触发 | 显式白名单构造 + 哨兵扫描；任务强制 disabled；webhook/folder/feed 清空需重配；无覆盖/无自动运行；apply 事务 | 移除新端点/包；旧导入导出与备份不变 |
| V-19 `.dtl`/`.dtlpack` 兼容 | 工程打不开/LUT 丢 | Optional 字段旧文件字节不变测试；坏数组不拖垮；pack LUT 收集/重映射测试 | 移除 Look 列表/命令；旧版本忽略 `colorLooks`；`colorlook` 功能可裁 |
| I-18 预览卡顿/PSD 静默漏图 | 性能/交付错误 | 1024px 预览+debounce+token；PSD/ORA 明确拒绝；预览/导出共用 prepare 函数 | 移除 watermark 参数/Sheet 新字段；旧 popover 可恢复 |
| O-20 XML 兼容/隐藏继承 | PPTX 打不开/新页不可见 | 标准模板 + `hidden:false` 显式 + 旧 duplicate 语义测试 + readback/zip -t + 源哈希 | 移除新菜单/桥/文件；旧结构操作不变 |
| P-18 决策/历史不同步/坏文件 | 审计失真 | setDecision 事务回滚；contentHash 校验；宽容读取隔离坏条目；测试冻结/篡改 | 移除 Service/Sheet/桥；实验结构/同步域不动 |
| A-17 月报与预算/统计口径漂移 | 数字对不上 | 复用 Core 规则 + 等值测试；unknown/partial 明示；CSV 注入防护 | 移除新端点/Sheet；既有 stats/预算不变 |
| 本地化新键撞符号/漏三语 | 构建/发布失败 | 遵守 localization workflow，逐批跑覆盖/格式/碰撞检查 | 修键名/补三语；不阻塞其他项 |
| 测试/构建并发或触安装版 | 脏数据/事故 | 按 AGENTS 测试红线；封闭实例 + 固定 DerivedData Debug；CLI E2E 校验 app 路径非 `/Applications`；不跑前台依赖项 | 清理隔离 dataDir/prefs；不修改安装版 |

### 15.2 候补池（本版未取，后续迭代逐步完善）

- B-18 书签健康重定向预览/批量更新/撤销（①）
- O-19 XLSX 工作表新增/复制/重命名/删除/重排（⑦，先做关系解析 spike）
- U-01 第 3+ 批：Downloads / Bookmarks / Reader / Settings 其他 / VideoPro / ImagePro 剩余旧 Sheet（按基线继续缩小）
- B-21 v2：`--new-window`、只读状态档位、更多只读查询、CLI 子命令补全（不扩通用 raw API）
- V-19 后续：跨工程 Look 库/导出包、Look 预览缩略图、批量套用
- I-18 后续：水印写入导出预设/批量模板、图片水印管理
- O-20 后续：文字页版式选择/项目符号层级/备注、与 `PresentationWriter` 复用
- P-18 后续：历史导出包/对比两条决策、跨设备（需先同步白名单设计）
- W-19 后续：模板/技能导入导出统一、可选 replace（确认保留密钥/运行态）
- A-17 后续：按会话/工具成本明细、定时生成月报
- F-17 后续：可点击字段筛选、导出检查报告
- 分析/审计报告的其余合理候选保留在 `ROADMAP-BACKLOG.md`，不因本版未选而丢弃。

### 15.3 Definition of Done（每项通用）

1. 设计契约落地且未越界（§0 不做项未偷做）；新代码遵守 AGENTS 三层/文件/命名/导入规则与编码红线（Optional decode、`.tint`、无 `Color.accentColor`、无 `UserDefaults.standard`、无 `ForEach(indices)`、错误约定等）。
2. Debug 构建通过（尽量 0 warning）；必要定向检查 + harness 通过并记数字；新 E2E/靶向登记；UI/视觉项有离屏快照或明确手动观感入口。
3. 三语本地化齐全、AX 标识保留/新增、桥 ep/BRIDGE 文档同步；CHANGELOG `[Unreleased]` 已加；What's New 亮点在发版阶段写满 ≥3 条三语。
4. 发版后回填：规划稿状态、`ROADMAP.md` 摘要/索引、`ROADMAP-BACKLOG.md` 状态链接、`AGENT-HISTORY.md` 增补、§17/§18 实施/发版记录；不改历史结论。

---

## 16. 规划检查记录（2026-12-21）

- **基线核验**：`git status` clean；HEAD `29620c30`；分支 `main`；最新 tag `v0.9.46` → `e9e97137`（v0.9.46 已发版记录）；无 `feat/v0.9.47` 分支（规划提交在本分支创建）。
- **基线数字**：`tests/targeted.json` `areas` = **385**；`Localizable.xcstrings` keys = **10595**；最近记录 harness 10355/0（`2674cfc7` 后）、`text-zoom` 15/15、`webapp-launcher` 18/18、`webapp-manifest-update` 33/33。
- **源码复核范围**：`UsageStats.swift`/`CostBudget*`/`AgentStatsView.swift`/`AutomationServer.swift`（A-17）；`DesireProtocol.swift`/`DPPAdapter*.swift`/`desire-protocol.js`/`WebView.swift`/`DevToolsDPPPanel.swift`（F-17）；`AgentScheduler.swift`/`Workflow*.swift`/`TaskConfigHistory*`/`WorkflowConfigHistory*`/`BackupService.swift`/`AgentTasksView.swift`/`WorkflowPanel.swift`（W-19）；`TimelineCore.swift`/`VideoEditorStore.swift`/`MultiTrackEditorView.swift`/`VideoLUTHealthSheet.swift`/`VideoProjectPack` 桥端点（V-19）；`ImageWatermarkRenderer.swift`/`ImageEditorSession.swift`/`ImageEditorView.swift`/`ImageEditorCommands.swift`/`ImageExportPresetStore.swift`/`BrowserToolProvider+Jobs.swift`（I-18）；`PresentationViewerView.swift`/`PresentationSlideStructure.swift`/`PPTXSlideStructureCore.swift`/`PPTXImageCore.swift`/`PresentationImageInsert.swift`/`PptxTextCore.swift`（O-20）；`PromotionExperiment.swift`/`PromotionStore.swift`/`PromotionView.swift`/`PromotionReport*.swift`（P-18）；`DesireSheetScaffold.swift`/`DesireSectionCard.swift` 及已迁移/候选 Sheet、`AutomationServer.swift` 设置/桥（U-01）；`AutomationServer.swift`/`MCPService.swift`/`DesireApp.swift`/`StorageRoot.swift`/`sign-app.sh`/`release-local.sh`（B-21）。
- **已核实「看起来缺但已存在」并排除的项**：
  - 旧任务 JSON 导出/导入（`AgentScheduler.exportJSON/importJSON` + 桥）与全量备份 workflows/schedules 已存在 → W-19 明确定位为**独立脱敏迁移包**，不重做旧接口，不把「任务无导出」写进现状；
  - 定时任务配置历史（W-15）与工作流配置历史（W-16）已存在 → W-19 复用其白名单/校验模式；
  - DPP 适配器健康、Studio、动作预检（F-18）、来源徽标/帧列表已存在 → F-17 只补逐字段来源/优先级/遮盖，不重复做健康/Studio；
  - `ImageWatermarkRenderer`/Agent 水印/批量水印已存在 → I-18 只补单图导出 UI/管线/预览/桥参数；
  - PPTX 插入图片页、幻灯片结构操作（duplicate/reorder/delete/hide）、文字编辑已存在 → O-20 只补纯文字新页且显式禁隐藏继承；
  - VideoPro 内置调色预设/LUT 烘焙/导出预设包/工程包已存在 → V-19 只补工程内自定义 Look 库；
  - 周期报告冻结快照（P-09）与指标来源（P-07）已存在 → P-18 只补按实验的决策证据快照/历史；
  - `UsageStats` 月成本、预算月口径已存在 → A-17 只补自然月报告/导出/核验/UI；
  - 共享 Sheet 组件与 6 个迁移已落地 → U-01 不重做基础组件，扩展 Notice/EmptyState 并迁移新范围；
  - `AgentStatsView` 30 天窗口、周报摘要不是自然月报告 → 明确区分，不混用口径。
- **候补/参考文档结论**：B-21/U-01 来自用户输入与 BACKLOG §2.11；A-17/F-17/V-19/I-18/O-20/P-18 来自 BACKLOG §2.9 未取候补，复核后均仍成立；W-19 为新发现的「独立迁移包」缺口（旧任务导出字段有限、工作流无专用配置往返、全量备份边界不同），已在本稿提出并实施时补 BACKLOG §2.4 行。
- **计划登记待实施项**：`tests/targeted.json` 新增 9 条目及回归引用；`tests/check-routes.py` 通过；`docs/BRIDGE.md` 新增/更新端点说明；`WhatsNewCatalog` 发版阶段；`CHANGELOG.md [Unreleased]` 实现时逐项加（不提前写未实现内容）。
- **本规划提交**：仅新增 `docs/ROADMAP-0.9.47-PLAN.md`、更新 `docs/ROADMAP.md` / `docs/README.md` / `docs/ROADMAP-BACKLOG.md`（候选状态/W-19 行），不改代码/测试/网站/CHANGELOG；提交在 `feat/v0.9.47`，未推送。

---

## 17. 实施记录

**2026-12-22 实施完成（未发版）**——本分支交付八主题八项 + U-01；未调用发版流程、未推送、未合 main。

| 项 | 提交 | 交付与验证 |
|---|---|---|
| U-01A | `7e67b60b` | `DesireSheetScaffold` 已有组件扩展 `DesireSheetNotice`/`DesireSheetEmptyState`；`check-sheet-scaffold.py` + 基线并入 `tests/run.sh`；3 个旧 Sheet error banner 收敛。基线 174 个 `*Sheet` 文件，迁移前 163 旧。 |
| B-21 | `10f1bb92` | 原生 Swift `desire` CLI（`applications/DesireCLI` 源码在 `apps/macos/DesireCLI` + `Features/CLIControl`；离线 open/search/internal + Settings Command Line + 显式开启 Unix socket/token 控制 + `desire://cli/search`）；`scripts/build-cli.sh`、pbxproj 构建阶段、`sign-app.sh`/`release-local.sh` 校验；`desire-cli` E2E **31/31**；harness `CLIContractCore`。 |
| A-17 | `12e73f1b` | `MonthlyUsageReportCore/Service/Sheet` + `/agent/usage-report`（查询/export/verify）+ `agentmonthlyreport`；`monthly-usage-report` E2E **11/11**（快照 Retina 2x 断言按长宽比修正）；harness 月份/成本/CSV/打包/篡改。 |
| F-17 | `d12d0769` | `DPPProvenanceCore/Service` + `/protocol/inspect provenance` + DevTools DPP Sources & priority；`__declaredSource` 不入协议输出；`dpp-provenance` E2E **13/13**；harness 重放/遮盖/帧/桥形状（`revisedAt` 比较归一化）。 |
| W-19 | `72599f6f` | `AutomationPackCore/Service/Sheet`（`desire-automation-pack/1`，≤1MB/≤200/≤64KB/白名单脱敏、contentHash、skip/rename、引用重写、新任务 disabled/工作流 webhook off/offerOnVisit false）；`/automation/pack/export|preview|apply`；`automation-pack` E2E **15/15**；快照 `automationpack`；harness 零密钥泄漏/篡改/冲突/ISO 解码回归。 |
| V-19 | `d495096f` | `ColorLookCore/Sheet/Fixture` + `TimelineCore.Project.colorLooks` Optional 手写编解码 + `VideoEditorStore` + 调色检查器菜单 + `/video/edit colorlook`（三处 action 文档同步）+ `.dtlpack` 收集/重映射 Look LUT；`video-color-look` E2E **23/23**；快照 `videocolorlook`；harness 保存/重命名/应用/undo/损坏宽容/旧工程无键/包 LUT 往返。 |
| I-18 | `8eedff03` | 拆分 `ImageWatermarkCore`（稳定错误码 `watermark-empty-text/image-missing/unsupported-format/invalid-params/render-failed`）；新 `ImageExportSheet`（`DesireSheetScaffold` 760×580，左导出设置/右预览+水印，`ImageExportOptionsSheet` popover 退场）；`ImageEditorSession.export(watermark:)` 在最终输出叠加、PSD/ORA 拒绝零写；`/image/edit export` 解析 watermark 并返回 `watermarkApplied`；`image-export-watermark` E2E **11/11**（PNG 像素探针/JPEG/错误码/源文件不变/快照 `imageexportwatermark`）；harness 参数/校验/格式/往返。偏差：预览为同步计算（最长边 480，未做 1024/120ms 后台防抖）；水印仅本次导出状态不写预设。 |
| O-20 | `ed4f3600` | `PPTXTextSlideCore` + `PresentationTextSlideInsert` + `PresentationTextSlideSheet` + 查看器菜单 + `/documents/presentation/text-slide`；输出新 `.pptx`、其余部件保留、`unzip -t` + 独立回读、新页显式显示；`pptx-text-slide` E2E **15/15**（末尾/指定页后/错误码/源不变/快照 `pptxtextslide`）；harness XML/校验/插入语义。 |
| P-18 | `cc51a675` | `PromotionExperimentDecisionCore/Service/HistorySheet` + `PromotionStore.removeExperiment` 清理 + PromotionView 历史按钮/决策确认 + 三桥端点 + `promotionexperimenthistory`；`promotion-experiment-decisions` E2E **21/21**（重启种子、冻结不变、二次决策、同决策、confirm-required、宽容加载、篡改拒绝）；harness 冻结/截断/裁剪/同时间稳定排序回归。修复：prune 同 `capturedAt` 改按原顺序稳定排序（避免同秒决策按 UUID 乱序）。 |
| U-01B | `767d92e6` | 12 个旧 Sheet 迁移到 `DesireSheetScaffold`（Promotion experiment/report/runbook/business pack、Task/Workflow config history、Trigger decision log、Task run archive/cleanup、Office preflight/cleanup/backup history、Presentation text editor），保留 AX/business 逻辑；基线条目删除（现 174 Sheet 文件 / 24 Scaffold / 150 legacy）；6 个新快照 + `sheet-design` E2E **23/23**。 |
| 接线 | `559b8462` | `AutomationServer.swift` 新路由/快照调用、`Localizable.xcstrings` 10696 键（新增三语）、`tests/main.swift` 新增各 Core harness 断言、`tests/run.sh` SOURCES、`tests/targeted.json` 394 面、`docs/BRIDGE.md` 全部新端点说明、`videoEditor` 工具/桥 `colorlook` action 文档同步（`video-pro-actions` 64/64/64）。 |

**验证汇总**：
- `bash tests/run.sh`：**10476/0**；静态门含 `check-sheet-scaffold.py`（自测+基线）、`check-conventions.py`、`check-routes.py`、`check-targeted.py`、`video-pro-actions.py`、本地化覆盖 **10696** 键/格式 1330 键 0 问题。
- 新功能 E2E：`desire-cli` 31/31、`monthly-usage-report` 11/11、`dpp-provenance` 13/13、`automation-pack` 15/15、`video-color-look` 23/23、`image-export-watermark` 11/11、`pptx-text-slide` 15/15、`promotion-experiment-decisions` 21/21、`sheet-design` 23/23。
- 迁移回归（抽跑）：`office-preflight` 7/7、`task-config-history` 57/57、`workflow-config-history` 60/60、`trigger-decision-log` 30/30、`promotion-runbook-edit` 33/33、`promotion-report-snapshot` 16/16、`office-backup-history` 17/17、`office-cleanup-copy` 33/33。
- 构建：Debug 增量构建 **0 error / 0 warning**（`/tmp/desire-build-v0947-inc3.log`）。
- 未决：发布阶段（标签/版本号/What's New 0.9.47/Release 双架构/闸门回执）等用户说「发」；`ImageExportSheet` 预览异步防抖、`.dtlpack` Look LUT 跨机重链回归可在后续迭代加强。

---

## 18. 发版记录（2026-12-22）

- 用户明确说「发」。`feat/v0.9.47` 快进合入 `main` 并推送（`8316824b` 为 What's New/文档最后一笔；随后 `release-gates` 在 main 提交回执 `eb63ffae`：**releaseBuild=passed（增量 Release 构建零警告）**、**smoke=passed（48/48）**；harness/190/agentEval/perf skipped）。
- `DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh bash scripts/release.sh 0.9.47`：创建并推送 `release/v0.9.47`，冻结提交 **`caa8dc4dd32a2ca6ef110db68ce21a409250489f`**（版本 **0.9.47** / 构建 **688**；CHANGELOG 冻结、website zh/en/llms.txt/sitemap + pbxproj 同步；脚本内 `tests/run.sh` **10476/0**、本地化 **10704** 键（格式串 1330 键 0 问题）、What's New **53** 个版本记录最新 **0.9.47**、`scripts/check-rust.sh` fmt/clippy/test 全过、`check-gate-receipt.py` 通过）。
- 本地双架构 Release（`scripts/release-local.sh`，Xcode **27.3**）**arm64 / x86_64 各 0 警告**；Apple Development 新证书（SHA-1 `9243E9F928CEC9363DB7224355A66A0BC1E542BA`，Team `F8JZTX6J52`，`apple-env.sh`）签名；app + sidecar + `Contents/Helpers/desire` CLI（arm64/x86_64）签名/架构校验通过；无 Rosetta，跳过 x86_64 sidecar/CLI 执行握手（架构与签名已校验）。
- 发布资产（远端 digest 与本地三方一致，解包版本/架构/签名通过）：
  - arm64 `Desire-v0.9.47-macos-arm64.zip` **83,067,343 B** SHA-256 `5e94f064fb0589f5ce8bd54f52e97a4bdd5e1f2177f02200bb0b9c21a4963108`
  - x86_64 `Desire-v0.9.47-macos-x86_64.zip` **87,335,375 B** SHA-256 `6145db4b5b7791c6b01a4fd6176777a7640233733b23400fe7098bc4d132b620`
  - `SHASUMS256.txt` **195 B** SHA-256 `f11295ecc691366d85d57ca4131e8f1c6487cc1315d187ea6982985270b96542`
  - `rollout.json` **35 B** SHA-256 `65f74b5f312aedf27b41fbb2ca31a6d520b2e97af287fc9a20a2a3ad8ab23e94`
- tag `v0.9.47` → `caa8dc4dd32a2ca6ef110db68ce21a409250489f`；Release https://github.com/browser-rs/Desire/releases/tag/v0.9.47 ；`release/v0.9.47` 已 ff 合回 `main` 并推送；文档回填本文件 §17/§18、`docs/ROADMAP.md`、`docs/README.md`、`docs/ROADMAP-BACKLOG.md`、`docs/AGENT-HISTORY.md`（tag 仍指 `caa8dc4d`）。差量包未构建（可选资产）。
