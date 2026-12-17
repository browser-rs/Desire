# 版本规划规范（Desire · 2026-12-08 定稿）

> 本文是**版本怎么排、规划稿怎么写、怎么验收、怎么发版、发完记什么**的唯一规范。
> AGENTS.md 只保留红线、规则与索引；主题框架的摘要仍在
> `docs/ROADMAP.md`「版本主题框架」，细节以本文为准。
> 历史的按版规划稿（`docs/ROADMAP-<version>-PLAN.md`）是**归档记录**，不再修改，
> 例外只有各版自己的状态段（发版后回填 commit/build/tag/run/闸门数字）。

---

## 1. 版本号与节奏

- **patch 段一路吃满才进位**（2026-10-26 用户定稿）：`0.9.0 → 0.9.1 → … → 0.9.99
  → 0.9.100 → 0.10.0`。当前在 0.9 段。
- **一版一发**：累计一定量再发，发版时机由用户拍板（原话："发吧"）。
- **发布内容冻结**：要发的提交里不得混入下一版开发；调度后继续开发不受影响
  （云端 run 钉在调度时的 SHA）。
- **每项独立提交**：一个已验证的条目一个 commit，不把大改动捆在一起；开发期
  只提交不推送（`feat/*` 分支），发版时合并 main。
- **不做"版本号空转"**：没有用户可见变化的纯文档/测试批次可以不单独发版，
  但必须在规划稿状态里记录。

## 2. 主题框架（八个产品主题 + 两条贯穿 + 三条可选轨道）

### 2.1 八个产品主题

每版在这些主题内取项，每个主题 **1–2 项**（不要求八块等量）；主题地图须覆盖全部八个产品主题（每主题至少 1 项，容量不足按裁剪顺序在规划稿显式记录，不静默缺席）：

| # | 主题 | 范围 |
|---|---|---|
| ① | 浏览器基础能力 | 标签/导航/下载/历史书签/隐私/媒体/WebApps/同步 UI |
| ② | Agent 基础能力 | 会话/记忆/技能/工具/模型档案/审批/预算/轨迹/上下文 |
| ③ | 浏览器 + Agent 融合 | DPP 页面协议、页面观察、工作流、划词、页面内编辑、页面事件 |
| ④ | 浏览器替人干活 | 定时任务/任务链/crew/后台作业/研究/数据集/批处理（内容/账号运营归 ⑧） |
| ⑤ | VideoPro | 专业 AI 视频编辑器 |
| ⑥ | ImagePro | 专业 AI 图片编辑器 |
| ⑦ | 办公能力 | 表格 / PPT / 文档 / Markdown / PDF / 白板 |
| ⑧ | 运营能力 | 社媒/论坛/内容与账号运营（2026-12-17 用户增补，候选前缀 **P**）：账号身份与会话隔离、内容/素材准备、发布与回复审批、平台回执核验、互动提及、指标/复盘/实验与运营工作区；复用 ③ DPP、④ 任务/工作流、⑤–⑦ 产物，不另建平台脚本/任务引擎 |

> 运营能力的边界：真实公开发布/回复必须人工审批或用户明确授权的不可变审批；不刷量、不批量私信、不虚假互动、不绕过平台规则；账号隔离不回落 Default；平台未验证不宣称 L3/L4；不新增同步域（运营台账沿既有 promotion 域，跨设备字段先核服务端白名单与同步设计）。既有运营专项见 `OPERATIONS-ACCOUNT-SYSTEM.md`、`OPERATIONS-SYSTEM-PLAN.md`、`OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md`。

### 2.2 两条贯穿（每版必过，不占配额）

- ⑨ **可靠性与质量**：每项新能力随交 execution E2E / `tests/run.sh` /（适用时）
  离屏快照；发版走完整闸门。
- ⑩ **可发现性**：新工具进 `toolDefs` 生成的提示词索引与能力页；桥端点描述同步；
  新 UI 进三语文案与 AX 标签。

### 2.3 三条可选轨道（2026-12-08 用户增补，每版取 0–2 项）

| # | 轨道 | 节奏 | 本版候选（示例） |
|---|---|---|---|
| ⑪ | DPP 持续完善 | 每版至少一次盘点：适配器契约 / Studio / spec+SDK / 网站文档 / 桥 / 测试；有则 1 项，无则记录"本版无 DPP 变更" | 适配器更新检查、Studio 表单/预览、spec 版本化、website/dpp 画廊 |
| ⑫ | Website 定期更新 | 每个 tag 发版跑站点清单；每季度内容与 SEO/可访问性巡检 | 版本/下载链接/SHASUMS/What's New 截图/FAQ JSON-LD 同步/sitemap/dpp spec/gallery+skills/llms.txt |
| ⑬ | desire-tools（Rust 扩展） | 每版至少 1 个新提取器/工具（随交 `sidecar-e2e` 与工具目录登记）或明确"本版无" | extract 新格式（odt/epub/eml…）、下载器/代理能力、run 超时/沙箱、协议能力声明 |

> 编号说明（2026-12-17）：新增 ⑧ 运营能力后，原贯穿 ⑧/⑨ 顺延为 ⑨/⑩，可选轨道 ⑩/⑪/⑫ 顺延为 ⑪/⑫/⑬；历史规划稿保留当时编号。

**可选轨道的三条硬规矩**：
1. 不挤占八主题配额：容量不足时整轨顺延，在规划稿与发版记录里写明。
2. Rust 改动推送后**必须扫一眼 `gh run list`**（clippy 只在 CI 跑；release 闸门
   默认不含 clippy）。
3. Website 的落点永远跟当版 tag 对齐：版本号、下载链接、SHASUMS、What's New。

## 3. 规划稿规范（`docs/ROADMAP-<version>-PLAN.md`）

### 3.1 状态头（必须）

开头引用块，至少包含：
- **状态**：规划中 / 实施中 / 实施完成、发版中 / 已发版；分支名。
- **基线**：上一版发版提交（或当前 HEAD），以及"tag 由云端全绿后创建"。
- **交付清单**：每项一行（名称 + 定向检查数字）。
- **最终闸门**：harness / 190 / agent-eval / 冒烟 / Release clean / perf / 本地化 /
  What's New 的实际数字（发版后回填）。
- **不做**：本版明确排除的项与理由。

### 3.2 每项的固定结构

> **核实先于规划**：任何"MISSING"断言必须先 grep 全仓（按类型名/API 名/字符串
> 三种写法），并把已存在但看起来缺的能力从候选里剔除。子代理的 MISSING 结论
> 必须自己复核一遍再写进稿子。

1. **用户场景**：谁在什么情况下受益；没有场景的功能不进稿。
2. **现状依据**：file:line 证据（读到实现，不只看注释）；明确 EXISTS / MISSING /
   PARTIAL。
3. **设计契约**：命令/工具/桥端点名、状态字段、存储键、UI 入口；与既有约定对齐
   （`Error: ` 前缀、能力页、三语、AX）。
4. **实现拆解**：纯逻辑核心（Foundation-only，进 harness）→ Store → UI → 测试。
5. **验收矩阵**：harness / 定向 E2E / agent-eval / 性能与回归，逐层写断言。
6. **风险与回退**：误操作、数据完整性、性能、兼容（旧文件/Optional 解码）。
7. **依赖与顺序**：跨条目依赖（如 PPTX 写出复用 zip 打包经验）与批次位置。

### 3.3 其余必备段落

- **主题地图**：八主题的现状成熟度 / 本版落点 / 下一版候补。
- **范围守卫**：必做 / 可裁剪 / 不做；容量不足时的裁剪顺序。
- **已拍板 / 开放问题**：用户拍板的决定写日期与原话要点；未决问题列选项与建议。
- **可选轨道**：⑪⑫⑬ 各取什么，或明确"本版无"。
- **批次与依赖**：P0/旗舰先行；每批独立提交、独立构建。
- **发版闸门**：见 §4。

### 3.4 规划稿之外的登记

- 每个修复/新功能的定向检查登记到 `tests/targeted.json`（`check-targeted.py`
  在 `tests/run.sh` 里校验引用）。
- 新的评估用例登记到 `tests/agent-eval.py` 的 CASES，并过 `check-eval-registry.py`。
- 影响用户可见行为的条目用 `python3 scripts/changelog.py add <Type>` 写 CHANGELOG
  （只写 Unreleased，禁止手改已发布段）。
- 当版亮点写 `WhatsNewCatalog`（≥3 条，三语）。

## 4. 验收与闸门

### 4.1 条目级（随实现交）

- **构建**：Debug 构建通过（警告尽量清零，但 2026-12-15 起警告不阻塞发版/CI）；改 Swift 的条目至少跑一次相关定向检查。
- **纯逻辑**：能抽的抽成 Foundation-only 文件进 `tests/run.sh`（新增文件同步加
  SOURCES）。
- **E2E**：浏览器/Agent 路径的条目进对应定向套件；只跑点名的检查
  （`bash tests/run-targeted.sh <area…>`）。**开发期不跑 190 全量**——每项只跑
  与改动面相关的定向检查 + harness；全量只在发版前按 §4.2 的改动面规则决定。
- **UI/视觉**：开发构建没有屏幕录制权限时，用离屏快照/AX 树/桥端点验证数据
  路径，最终观感交用户过目，不假装已验证。

### 4.2 发版级（每个 tag）

**只测改过的，且全自动（用户 2026-12-13 明确）**：每个版本自动跑的只有"发布产物"两项；
其余套件按改动面点名，未修改的功能不每版重跑。自动路径里的任何闸门都不许需要人点
「允许」或守在窗口前——做不到的不进自动路径。

| 闸门 | 命令/口径 | 通过线 | 何时跑 |
|---|---|---|---|
| **发布产物（每版必跑）** | `scripts/release-gates.sh <版本>`：Release 增量构建 + Release 冒烟（`tests/release-smoke.py`，后台封闭实例） | 构建/冒烟全过；警告只记录不阻塞（2026-12-15 用户决定） | 每个 tag，全自动，约 8 分钟；云端双架构也仅把警告标成 warning |
| 纯逻辑 | `bash tests/run.sh` | 全过 | `release.sh` 自带 |
| What's New | `check-whatsnew.py --require <version>` | 有当版记录 | `release.sh` 自带 |
| 190 全量 | `bash tests/run-190.sh`（`release-gates.sh --only 190` 并入回执） | 全过 | 本版改了浏览器/Agent 运行路径（会话循环、审批与污点、WebView 容器、启动）时**一次**；纯 UI/文档版本不跑，发版记录写一句 |
| Agent 评估 | `python3 tests/agent-eval.py`（封闭实例，语言钉英文） | 全过 | 同上；单个功能项用 `--only E..` 只跑自己的用例 |
| 本地化 | `check-localization-coverage.py` | 三语齐全、无死键 | 本版改了界面文案/`.xcstrings` 时（静态检查，几秒） |
| 性能 | `python3 tests/perf-probe.py`（Release 口径，默认后台启动） | 7/7 | 按需：改了启动 / 恢复 / 页面生命周期路径时 `--only perf`；全自动、不占前台（v0.9.21 起），不算发版前提 |
| DPP / Website（可选轨） | 规划稿结论 / 发版日清单 | 有变更或明确无 / 对齐 | 按轨 |
| Rust（可选轨） | `cargo fmt --check` + `clippy -D warnings` + crate 测试 | 全过；推送后 CI 绿 | `release.sh` 自带 |

**闸门回执（v0.9.20 H7）**：`release-gates.sh` 把结果写进 `tests/.release-gates-<版本>.json`
并提交；`release.sh` 未见有效回执拒绝调度。`check-gate-receipt.py` 只强制发布产物两项；
按需闸门跑了就红着不能发，没跑记 `skipped`，跑不了记 `not_run` + 原因。**已经绿过的格
不为"确认"重跑**：失败先读日志修因，再 `--resume` 只补未过的格。

**功能项的验收在落地时完成**（§4.1）：每项跑一次自己的定向检查并把数字记进规划稿即算数，
发版时不再重跑。**全自动**：封闭实例不弹系统授权窗（提醒/日历未授权时相关检查自动
跳过），perf-probe 默认后台启动、可无人值守；其它确实依赖前台的检查（如视觉点击链）
是手动项——不要再请用户点授权，也不要附"别锁屏/别动键鼠"这类前提。

## 5. 发版流程

1. **合分支**：`git checkout main && git merge --ff-only feat/<version>`（工作区
   必须干净；发版内容冻结）；在 main 上先跑 `scripts/release-gates.sh <version>`
   并提交回执。
2. **跑脚本**：`bash scripts/release.sh <version>`（自动从 main 创建独立
   **`release/v<version>`** 分支；在该分支冻结 CHANGELOG、改 website/pbxproj 版本号、
   跑 `tests/run.sh` + Rust 质量门、提交并推该分支；**2026-12-16 起默认调用
   `scripts/release-local.sh <version>` 在本机双架构构建、签名、打包、创建 tag/Release 并
   上传验证**）。**main 不参与冻结，可立即继续下一版开发**；tag 指向 release 分支上
   已验证的 SHA。发版成功后把 `release/v<version>` 合回 main（带入版本号/CHANGELOG）。
   失败重试：修复提交 cherry-pick 到 `release/v<version>`，在该分支重跑
   `release-gates.sh` + `release.sh`（版本号/CHANGELOG 幂等），或单独用
   `scripts/release-local.sh <version> --from package|publish|verify` 续跑；无需等 main
   或阻塞下一版。`--cloud` 仍可走原 GitHub Actions 轨道。
3. **构建与上传**：
   - **本地默认（2026-12-16 用户决定）**：GitHub hosted `xcode-27` runner 容量不足时会
     排队 15 分钟后取消；`scripts/release-local.sh` 在本机做双架构 Release 构建（arm64 +
     x86_64；16GB 机器 x86_64 whole-module 编译耗时且会换页，v0.9.27 实测约 13 分钟）→
     校验版本/构建号/主程序与 sidecar 架构/握手/`codesign --verify --deep --strict` →
     `ditto -c -k --norsrc --keepParent` 打包 + `SHASUMS256.txt` →
     `gh release create --target <已验证 SHA>` 建 tag/Release → 逐资产上传（按远端 digest
     跳过相同资产、失败重试）→ `scripts/verify-release-assets.py` 回验。**签名必须用稳定
     证书**：本机身份在 `~/.config/desire-signing/env.sh`（0600，不进仓库），`release-local.sh`
     自动加载并调用 `scripts/sign-app.sh`；缺身份时默认拒绝发布（不能静默 ad-hoc，应用内更新
     只认与当前安装包相同的叶子证书；v0.9.27 首轮本地 ad-hoc 包曾导致旧版自动更新报签名
     失败，已取回原证书重签重发恢复）。无 Rosetta 的机器跳过 x86_64 sidecar 执行握手（仍校验
     架构与签名）。差量包是可选资产，本地轨道默认不构建（客户端回退全量）。
   - **云端备用（`--cloud`）**：`xcode-27` 镜像 / Xcode **27.1**（与本机同编译器）；先跑
     `preflight`（纯逻辑单测，约 2 分钟）快速失败，通过后才启动 arm64/x86_64 clean Release
     构建；单测失败不会再把双架构构建跑满一小时。runner 一致性是硬要求：不要切
     `macos-latest`/`macos-26`（SDK 不匹配）、不要因为"看着慢"取消运行。
   - **警告放宽**（2026-12-15 用户决定）：构建/单测必须通过，但编译 `warning:` 只作为
     非阻塞提示记录下来，不再因零警告硬门拦发版；本地仍尽量查警告清零。
4. **云端轮询**：不要管道 `gh run watch`（退出码会丢）；用 `gh run view --json` 轮询到
   `completed` 并逐 job 核对。本地轨道不需要轮询，`release-local.sh` 同步返回结果。
5. **发版后记录**（必做）：
   - `git fetch --tags`；核验 tag 指向的 SHA、Release 资产名与大小/差量。
   - `docs/ROADMAP.md` 加当版摘要段 + 版本索引行；规划稿状态回填
     commit/build/tag/run/闸门数字；推送 docs 到 main。
   - 清理测试痕迹：`defaults delete me.siwi.Desire.automation`、确认用户偏好
     `aiActiveProfileID` 与钥匙串条目数未变、无遗留假端点/占用端口。
6. **失败语义**：构建/单测失败 → 无 tag、无 Release；在 `release/v<version>` 上修复
   （cherry-pick 回 release 分支）并重跑 `release-gates.sh`、`release.sh` 或
   `release-local.sh --from` 阶段（幂等），main 和下一版分支不受影响；publish 阶段失败 →
   tag 已指向已验证 SHA，重跑 `scripts/release-local.sh --from publish`（本地）或
   `gh run rerun <id> --failed`（云端）补完。CI（`ci.yml`）只在 PR / `workflow_dispatch`
   运行，不再在每次 push main 时跑全量双架构构建。

## 6. 文档维护

- **AGENTS.md** = 每次动手前都要知道的红线、规则与索引（自动加载，保持精炼；
  2026-12-13 瘦身，细则分文件）。红线以外的细则写到对应文件：
  `AGENT-TESTING.md`（测试踩坑经过）、`ARCHITECTURE-DECISIONS.md`（架构决策全文）、
  `MODULE-*.md`（模块专章）、`AGENT-HISTORY.md`（按版本增补——版本结论按版本号追加到
  这里，不改写历史结论；属于通用规则的同步补进 AGENTS.md 对应小节）。
- **docs/ROADMAP.md** = 主题框架摘要 + 版本索引 + 每版摘要段。
- **docs/ROADMAP-\<version\>-PLAN.md** = 按版归档；只回填状态段。
- **活跃规格**：`ARCHITECTURE.md`、`BRIDGE.md`、`OFFICE-SUPPORT.md`、
  `DPP-PROTOCOL.md`、`DPP-IMPLEMENTATION-STATUS.md`、`MCP-SERVER.md` 等；
  代码行为变化时同步更新，过期结论标注"已过时（版本）"而不是删掉。
- **审计/决策稿**：`*-AUDIT-*.md`、`*-DECISION.md`、`*-SPIKE.md` 等为一次性
  记录，不改写，只追加"后续结论见 …"。
- **Website**：`website/README.md` 是站点维护说明；发版清单见 §4.2 与规划稿。
- 任何文档改动后跑 `python3 tools/check_faq_sync.py`（若动 FAQ）与
  `scripts/changelog.py verify`（若动 CHANGELOG）。

## 7. 规划稿骨架（复制用）

```markdown
# vX.Y.Z 规划稿（YYYY-MM-DD）—— 一句话主题

> **状态**：规划中（待用户过目）。基线：<上一版发版提交 / 当前 HEAD>。
> **参考分析**：<相关分析报告 + ROADMAP-BACKLOG 候选 ID；先复核源码再立项>。
> 版本号规则：<patch 段位置>。
> **主题**：八主题中的分布 + 可选轨道取值。
> **核实先于规划**：已剔除的"看起来缺、实际已存在"列表。
> **不做**：…

## 0. 主题地图与范围守卫
（表 + 必做/可裁剪/不做 + 已拍板/开放问题）

## 一～八、各主题条目
### N. 标题（P0/P1/P2 · 旗舰？）
用户场景 / 现状依据（file:line）/ 设计契约 / 实现拆解 / 验收矩阵 / 风险与回退 / 依赖

## 可选轨道（⑪ DPP / ⑫ Website / ⑬ desire-tools）
本版各取什么或明确无

## 贯穿（可靠性 / 可发现性）
墙钟、三语、无障碍、性能预算、文档

## 统一验证矩阵 / 批次与依赖 / 发版闸门
```

规划前先读 [后续版本规划参考（0.9.31+ 候补池）](ROADMAP-BACKLOG.md) 与相关分析报告：在规划稿头部引用候选 ID，进入任一候选项前重新 grep/读码核对现状，不复制历史 MISSING 断言、不重复规划已核实存在的机制；候选纳入/交付后同步更新候补池状态，分析报告只在末尾追加后续结论链接（不改写原结论）。每项按“声明/配置—执行接线—用户可见结果—持久化/重开—异常恢复”五维证据设计验收。
