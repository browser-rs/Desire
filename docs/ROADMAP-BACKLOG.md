# 后续版本规划参考（0.9.38+ 候补池，2026-12-20）

> **性质**：跨版本**候补池与取项参考**，不是已批准的版本范围，不预占版本号，也不构成交付承诺。实际范围、优先级和是否发版仍由用户按 [VERSION-PLANNING.md](VERSION-PLANNING.md) 决定。
> **基线**：**v0.9.41 已发版**（2026-12-19，tag `v0.9.41` → `b53e610b` / 构建 682；[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §14/§15，release 分支已合回 main；闸门回执 `2d2b85ae`、harness 9068/0、本地化 9739 键、What's New 47 个版本记录最新 0.9.41、双架构 Release 各 0 警告）；v0.9.40 已发版（2026-12-19，tag `v0.9.40` → `310bcc46` / 构建 **681**；[ROADMAP-0.9.40-PLAN.md](ROADMAP-0.9.40-PLAN.md) §14/§15，release 分支已合回 main；闸门回执 `016121a2`、harness 8901/0、本地化 9545 键、八主题八项 + 用户反馈修复、双架构 Release 0 警告）；v0.9.39 已发版（tag `v0.9.39` → `8313cfb7` / 构建 680；§14/§15）；v0.9.38 已发版（tag `v0.9.38` → `ef6a0519` / 构建 679；§14/§15）。已按 [SIGNING.md](SIGNING.md) 用 Apple Development 签名（Team `F8JZTX6J52`）消除更新后钥匙串重复授权。**v0.9.41 已发版**（2026-12-19，tag `v0.9.41` → `b53e610b` / 构建 682；[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §14/§15：八主题八项各自独立提交，定向 E2E 与相关回归全过，harness 9068/0、本地化 9739 键、双架构 Apple Development 签名上传）。 **v0.9.42 已发版**（2026-12-19，tag `v0.9.42` → `02cbab71` / 构建 683；[ROADMAP-0.9.42-PLAN.md](ROADMAP-0.9.42-PLAN.md) §14/§15，release 分支已合回 main；闸门回执 `74d17a5d`、harness 9197/0、本地化 9865 键、What's New 48 个版本记录最新 0.9.42、双架构 Release 各 0 警告）。 **v0.9.43 已发版**（2026-12-19，tag `v0.9.43` → `1764c0c5` / 构建 684；[ROADMAP-0.9.43-PLAN.md](ROADMAP-0.9.43-PLAN.md) §16/§17，release 分支已合回 main；闸门回执 `d4ff96af`、harness 9333/0、本地化 10071 键、What's New 49 个版本记录最新 0.9.43、双架构 Release 各 0 警告；八主题八项 + 先行悬浮球打开形式 + 追加 UI 反馈修复）。 **v0.9.44 已发版**（2026-12-20，tag `v0.9.44` → `29969aca` / 构建 685；[ROADMAP-0.9.44-PLAN.md](ROADMAP-0.9.44-PLAN.md) §16/§17，release 分支已合回 main；闸门回执 `f35214a7`、harness 9762/0、本地化 10338 键、What's New 50 个版本记录最新 0.9.44、双架构 Release 各 0 警告；八主题八项《补得全 · 验得实 · 回得稳》+ 先行 API 调试面板/VideoPro 独立全屏页）。候选事实来自此前源码抽查与规划稿复核，行号会漂移，进入版本前必须按类型/API/字符串重新查仓。 **v0.9.45 已发版**（2026-12-20，tag `v0.9.45` → `503b3702` / 构建 686；[ROADMAP-0.9.45-PLAN.md](ROADMAP-0.9.45-PLAN.md) §16/§17，release 分支已合回 main；闸门回执 `66b0702d`、harness 10164/0、本地化 10495 键、What's New 51 条最新 0.9.45、八主题八项《清得准 · 留得住 · 带得走》、双架构 Release 各 0 警告；arm64 81,697,149 B `5c88b981…`、x86_64 85,958,571 B `5c9f05c7…`）
> **v0.9.48 已发版（2026-12-22，tag `v0.9.48` → `42cc1276` / 构建 689；闸门回执 `31aa9d4a`）**：[ROADMAP-0.9.48-PLAN.md](ROADMAP-0.9.48-PLAN.md)；八主题八项 B-18/A-19/F-19/W-20/V-20/I-19/O-19（P0 旗舰）/P-20，详见 §2.12 与规划 §16/§16.1/§17（harness 10526/0、本地化 10887、What's New 54 条最新 0.9.48、`v0948-features` 27/27 + `v0948-deep` 87/87、双架构 Release 各 0 警告；发版时 Apple 证书再次被吊销，使用稳定自签 `Desire Local Signing` 按 `legacy-rollback` 发布；`release/v0.9.48` 已合回 main 并推送）。
> **v0.9.49 已发版（2026-12-22，构建 690）**：规划稿 [ROADMAP-0.9.49-PLAN.md](ROADMAP-0.9.49-PLAN.md)，基线 `main` `a781c8ab`；八主题八项 B-22/A-20/F-20(P0 旗舰，兼 ⑪)/W-21/V-21/I-20/O-22/P-21，⑫ Website 无改版、⑬ 无 Rust 改动；仅规划文档，未实施未推送未发版；详见 §2.13。
> **v0.9.47 已发版（2026-12-22，tag `v0.9.47` → `caa8dc4d` / 构建 688）**：八主题八项 + 贯穿 ⑩ U-01（分支 `feat/v0.9.47`，基线 `main` `29620c30`，提交 `7e67b60b`…`559b8462`，harness 10476/0，已发版；详见 [ROADMAP-0.9.47-PLAN.md](ROADMAP-0.9.47-PLAN.md) §17/§18）：**B-21** `desire` CLI（① P0 旗舰）、**A-17** 月度用量/成本报告与本地导出核验（②）、**F-17** DPP 生效声明来源/优先级检查器（③；兼 ⑪ DPP 盘点）、**W-19** 任务/工作流配置迁移包（④，新增候补）、**V-19** 工程内自定义调色 Look 预设库（⑤）、**I-18** 单图导出水印与实时预览（⑥）、**O-20** PPTX 插入文字页（⑦）、**P-18** 实验决策证据快照与本地决策历史（⑧）、**U-01** Sheet 统一视觉体系二批迁移/新 Sheet 接入/静态巡检（贯穿 ⑩）；可选轨道 ⑫ Website 无改版、⑬ desire-tools 无 Rust 改动。详见 [ROADMAP-0.9.47-PLAN.md](ROADMAP-0.9.47-PLAN.md)。
> **v0.9.46 已发版（2026-12-21，构建 687，tag `v0.9.46` → `e9e97137`；release/v0.9.46 已合回 main；闸门回执 `c81d614b`、harness 10351/0、本地化 10591 键、What's New 52 条最新 0.9.46、八项定向 E2E 190/190、`ball-open-modes` 21/21）**：八主题八项《找得着 · 保得真 · 接得上》：V-18 时间线 In/Out 点与范围导出 P0 旗舰 + B-17 Reader 视图内查找与打印一致 + A-18 会话 fork 谱系与分支导航 + F-18 DPP Action 参数契约审批前预检 + W-18 触发决策日志与 webhook runId 关联 + I-17 `.desimage` 帧序列/逐帧延时往返 + O-21 CSV/TSV 保存保留原始方言 + P-19 Runbook 自定义步骤/备注/手动完成记录；同版交付先行 VideoPro/APIDebug 专项与悬浮球反馈；Apple Development 证书当日被吊销曾按 `legacy-rollback` 用旧自签发布，随后本机换发新 Apple Development 证书 `9243E9F9…` 并重签覆盖最终资产（arm64 82,270,860 B `a9bbb064…`、x86_64 86,520,111 B `3652a137…`，tag/回执不变）；详见 [ROADMAP-0.9.46-PLAN.md](ROADMAP-0.9.46-PLAN.md) §16/§17。
> **输入分析**：[2026-12-16 后续改进分析](IMPROVEMENT-ANALYSIS-2026-12-16.md)（R1–R10、F1–F9）与 [七大主题分析总览](ANALYSIS-THEMES-2026-12-16.md) 及七份独立报告；**2026-12-17 用户增补第八产品主题 ⑧ 运营能力，运营候选见 §2.8 及 [OPERATIONS-SYSTEM-PLAN.md](OPERATIONS-SYSTEM-PLAN.md)**；**分析报告仅作取项辅助参考，合理候选保留在候补池按真实样本/证据逐步纳入后续迭代**；[v0.9.30 规划稿](ROADMAP-0.9.30-PLAN.md) 是第一份按本页规则完善设计的版本；[v0.9.31 规划稿](ROADMAP-0.9.31-PLAN.md) 已发版（A-01/F-02/W-02/B-02/O-02）；[v0.9.32 规划稿](ROADMAP-0.9.32-PLAN.md) 已发版（V-02/O-03/O-04/I-02/B-03；tag `v0.9.32` / 构建 673）；[v0.9.33 规划稿](ROADMAP-0.9.33-PLAN.md) 已发版（tag `v0.9.33` → `35672d0f` / 构建 674；七主题七项 B-01/A-02/F-03/W-03/V-04/I-05/W-06 全部交付；合理候选按阶段在后续迭代逐步完善；`ROADMAP-0.9.33-PLAN.md` §14/§14.1）；[v0.9.34 规划稿](ROADMAP-0.9.34-PLAN.md) 已发版（B-05/A-03+A-04/F-04/W-05/V-01/I-03/O-06；tag `v0.9.34` → `2bcf5c09` / 构建 675；§14/§14.1/§14.2）；合理未取候选全部保留于本页并按阶段逐步纳入。
> **维护方式**：本页只维护候选索引、相对阶段、依赖与状态。每个候选首次进入某版规划时，在规划稿头部引用 ID 并在本页状态列标 `已纳入 vX.Y 规划`；实施/发版后在对应规划与 [AGENT-HISTORY.md](AGENT-HISTORY.md) 记录实际证据，本页追加链接与状态（不在此处改写各分析报告原始结论；报告末尾仅追加后续结论链接）。

> **2026-12-22 调研补充**：ego lite 与国内主流跨境电商/外贸浏览器的通用做法已筛选为 §2.14 候补（F-21/F-22/A-21/B-23），只取与 macOS 原生 + 内置 Agent 主线相合部分；不进入跨境电商防关联/多账号店铺 SaaS 赛道，不新增同步域。

## 0. 取项规则（每次规划前先读）

1. **分析报告不是 MISSING 证明**：先 grep/读当前实现，确认是新增、接线、说明、修复还是已经具备。不要重复规划已核实存在的租约、副作用账本、档案/站点记忆、DPP 健康停用与恢复、视频代理/预览取消、非破坏 `setCrop`/`cropRect` 等能力；本次也没有审计的子域不能断言不存在。
2. **用完整用户旅程取项**：日常浏览与 Agent 协助、自动化交付与运营、专业内容编辑三条旅程；优先让已有能力在入口、状态、产物、重开和失败恢复上闭环，不按“又支持一种格式/又一个开关”计数。
3. **每项按五维能力证据定义验收**（分析 F1/F8）：声明/配置 → 执行接线 → 用户可见结果 → 持久化/重开 → 异常恢复。Core 证明映射，定向证明生产接线，产物/回读证明最终效果；只有 state 字段或配置回显不算完成。
4. **先原型/第 0 天验证，再承诺结构改造**：涉及领域数据模型、对象几何、布局/坐标、秘密库/事务、生命周期取消的条目，先写最小夹具与 Go/No-Go；失败就改设计或整项顺延，不交只有入口的半项，不以捕获到的局部异常外推全仓。
5. **控制容量与变更扩散**：每版仍服从八主题框架与可选轨道容量；同时承担多个结构改造时固定裁剪顺序、逐项独立提交。每项一个领域所有者，不在调用方复制权限/解析/恢复逻辑；改动触达共享核心（Agent 回合、WebView 容器、启动/恢复）时按规范决定对应回归，而不是靠“看起来不影响”。
6. **兼容与安全红线**：新持久字段 Optional + `decodeIfPresent`；未知/坏条目与旧数据有明确隔离策略；先 `.bak`、zip/OOXML `unzip -t` + 独立回读；安全/转换写新文件；不新增同步域除非同时设计后端；秘密不进 Workflow JSON/导出/日志/快照；测试只自动、封闭、按改动面，不触安装版、不抢前台、环境跳过单列。

## 1. 跨模块工程主线（R/F）

| ID | 主线 | 首个落点 / 触发时机 | 后续版本使用方式 |
|---|---|---|---|
| R1 | 工作流统一输入契约 | v0.9.30 F-01；Core + 五入口适配对照 | F-02/表达式/跨步骤变量出现前先复核契约仍统一，禁止各入口复制规则 |
| R2 | 凭据生命周期 | v0.9.30 W-01；vault 引用、轮换/撤销、故障补偿、复制/导出剥离 | W-02/备份恢复/密钥不可用按同一 fail-closed 规则；不迁移所有历史秘密域 |
| R3 | 图片对象保持性 | v0.9.30 G3/I-01；合成/对象/重编辑/重开四层证据 | I-02/I-03/新几何操作沿用；flattenCrop 等破坏式语义独立调查，不隐藏大改 |
| R4 | 冻结四区与原始坐标 | v0.9.30 G4/O-01；CellRef 命中/编辑/降级/20k | 表格排序过滤/隐藏/合并改动先遵守原始坐标映射；不复制 Buffer 或写视觉行序 |
| R5 | runID 与运行状态关联 | W-03/W-02 前先画现有 history/ID/通知关联图 | 只有确认缺口才补轻量关联字段；不重建统一任务平台，不把接受/完成压成 isRunning |
| R6 | 导入预览与冲突恢复 | v0.9.30 B-04/A-05；内存 plan/revision/备份/恢复差异 | 复用小型预览外壳，不合并业务 Core；新迁移先查现有备份/同步是否已覆盖 |
| R7 | 领域路由拆分试点 | 随下次工作流/Agent 路由变更做小范围试点 | 路由适配器只接请求→Store→结果；先记录 2–3 次真实变更成本再决定扩展，不重写核心 |
| R8 | 活跃文档事实对齐 | 低成本维护，随触达修订 | 更新活跃入口的过期操作事实并标来源；历史审计保留 + 追加链接，不每版复制长发布说明 |
| R9 | 表达式/持久 Webhook 投递 | 暂缓 | 需真实需求 + R1/R2/W-01/02/03 稳定；先回答重启/未知副作用预期，不上第二套队列 |
| R10 | HDR/RAW/大表/自由白板等广度扩张 | 独立 spike/评估 | 每项单独给场景、数据模型、平台/性能限制、失败回退、通过出口，不捆绑进小版本主线 |

| 跨模块发现 | 持续要求 |
|---|---|
| F1 登记/接线/效果断层 | 每项规划与验收写五维证据；不因类型名/工具目录/字段存在宣称已支持 |
| F2 字符串不等于语义 | 传输适配→声明/值校验→规范变量表→资格预检→执行；错误码稳定、敏感值不泄漏 |
| F3 接受≠完成≠必达 | 202 只表示已接受；重启/异步边界如实说明；先补 run 关联再考虑持久投递 |
| F4 秘密与普通配置生命周期不同 | 引用+补偿、fail-closed、不可读显式状态；复制/备份/导出/删除全路径验证 |
| F5 结果截图≠对象保持 | 图片/文档改写按像素、对象规格、重编辑、保存重开四层证据 |
| F6 结构支持≠交互支持 | 办公矩阵分开读/显示/编辑/保持/降级；视图降级不修改源结构 |
| F7 变更集中度 | 不按行数机械切文件；领域适配试点与协议副本计数，无证据不动核心 |
| F8 检查数量≠证据质量 | 只测改过项，Core+定向+产物三层；跳过记原因不算通过，不为按钮文案增同构测试 |
| F9 历史/活跃事实隔离 | 活跃文档只写当前事实并标来源；旧分析保留快照并追加后续链接 |

## 2. 候选总表（按八大主题）

> 状态图例：`已发布 v0.9.34`（2026-12-17，tag `v0.9.34` → `2bcf5c09` / 构建 675）、`候补`、`随改动随交`、`暂缓（门槛）`。量级是设计估算，不是工期；进入版本前重新估算。

### 2.1 ① 浏览器基础（来源：[ANALYSIS-BROWSER-2026-12-16.md](ANALYSIS-BROWSER-2026-12-16.md)）

| ID | 候选/用户场景 | 第一份可评审交付 | 前置核验/依赖 | 完成证据 | 量级 | 状态/建议阶段 |
|---|---|---|---|---|---|---|
| B-01 | 恢复会话后知道哪些页尚未激活 | Tab 生命周期表 + 只补实际缺口的状态摘要 | 核查懒建/强杀/无痕与现有恢复；稳定 tabID | 同 tabID 各阶段状态、意外 WebView 创建数 | M | 已发布 v0.9.33（`452a620b`；[规划稿](ROADMAP-0.9.33-PLAN.md) §14；tab-lifecycle 19/19；未发版） |
| B-02 | 暂停/重开后知道是否续传已有字节 | 现有状态→候选状态映射 + 单条详情说明修复 | 先枚举 DownloadItem/UI/桥已有状态；不改统一引擎 | 假 Range 延迟 checkpoint/断连/取消后不复活、同 ID、SHA 一致 | S–M | 已交付 v0.9.31（tag `v0.9.31` / 构建 672；`e5c842e3`；[v0.9.31 实施记录](ROADMAP-0.9.31-PLAN.md#101-实施记录2026-12-16)） |
| B-03 | 隐私控件说明作用范围与生效时机 | 五类 WebView 策略矩阵与说明修订 | 查普通/无痕/WebApp/离屏/扩展宿主实际接线；WebRTC 仍是 JS 限制 | 当前/新页、无痕、后台对应断言；不夸大网络层保证 | S | 已交付 v0.9.32（tag `v0.9.32` / 构建 673；`9b5e6fee`；[v0.9.32 实施记录](ROADMAP-0.9.32-PLAN.md#161-实施记录2026-12-17)） |
| B-04 | 订阅配置换机迁移 | URL 订阅清单预览/默认禁用/按 ID 应用 | 复用 v0.9.29 校验；先核现有备份/同步是否已覆盖 | 预览零网络/零写、重复幂等、启用后才拉取；编译失败保定义 | M | 已交付 v0.9.30（tag `v0.9.30` / 构建 671；`6e167da2`；[v0.9.30 实施记录](ROADMAP-0.9.30-PLAN.md#10-实际记录)） |
| B-05 | 同步失败知道下一步 | 单域错误分类与安全重试说明 | 复用 DomainStatus；不重做同步协议 | 失败分类与操作、不丢本地变更、不用错误重试放大冲突 | M | 已发版（v0.9.34，tag `v0.9.34` → `2bcf5c09` / 构建 675；[规划稿](ROADMAP-0.9.34-PLAN.md) §14/§14.2） |
| B-06 | 安装扩展前知道能力范围 | 基于既有能力声明的兼容提示 | 复核已支持 API；不承诺完整 Chrome 生态 | 声明与实际 API 对照、未知能力明示 | M | 已发布 v0.9.36（tag `v0.9.36` → `52fe5d28` / 构建 677）（单矩阵 ExtensionCapabilityCore + 安装前支持/强制/legacy 标识 + 新建包运行时不放行未声明敏感命名空间；[规划稿](ROADMAP-0.9.36-PLAN.md)） |
| B-07 | 网页图片直接成为运营战役素材且来源可追溯 | 右键图片→选战役→保存原图+生成渠道变体+写 manifest（来源 URL/页面/时间/哈希） | 复核 `PageContextMenuModel`/动态子菜单静态夹具；复用 `CampaignAssetPlan` 规格与 Agent 工具路径，追加不覆盖旧 assets | `CampaignAssetCatalogCore`、manifest `.bak`、上下文菜单入口、旧 assets 兼容、服务/桥/快照；`browser-campaign-capture` E2E | M | 已发版 v0.9.35（[规划稿](ROADMAP-0.9.35-PLAN.md) §15/§15.3；tag `v0.9.35` → `807ce9ea` / 构建 676） |
| B-08 | 扩展的可选权限可按需授予/撤销且运行时真正生效 | 显式授予/撤销 `optional_permissions`、持久化、运行时 gate 放行/收回 | 承接 B-06 单一能力矩阵；只允许已声明且受支持 API 权限，不授予 host 模式、不自动授予、不改 legacy 包 | 授予后同 background context RPC 成功、撤销后拒绝；未声明/不支持/非法 host 原子拒绝；旧 Plugin JSON 解码；UI/桥/快照；E2E `extension-optional-permissions` | M | 已发版 v0.9.37（tag `v0.9.37` → `bf2ce175` / 构建 678；[规划稿](ROADMAP-0.9.37-PLAN.md) [规划稿](ROADMAP-0.9.37-PLAN.md) §3/§15） |
| B-09 | 下载完成后可核验文件与基线一致（确认未被截断/改坏） | 基线字节/SHA-256 核验 + 结果 Sheet/桥 | 复用 DownloadInspector/DownloadStore.missingFiles；Rust hash 持久化，WebKit/URLSession 显式记录基线；不改下载引擎 | 基线记录/重启保留、verified/sizeOnly/noBaseline/missing/sizeMismatch/digestMismatch/unreadable 真值、源文件不变；E2E `download-integrity` | M | 已发版 v0.9.38（tag `v0.9.38` → `ef6a0519` / 构建 679；[规划稿](ROADMAP-0.9.38-PLAN.md) §2/§14/§15） |
| B-10 | 下载文件移走/改名后能重新定位并继承基线 | `DownloadRelinkCore/Service` + 缺失行 Locate File + 基线字节/SHA 校验继承 + 桥/快照 | 承接 B-09 probe/HistoryItem；仅 completed、不写文件、path-in-use/replace 边界 | verified/sizeOnly/noBaseline、缺失/大小/哈希失败零修改、持久化、E2E `download-relink` | M | 已发版 v0.9.39（tag `v0.9.39` → `8313cfb7` / 构建 680；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.39-PLAN.md) §2） |
| B-12 | Web App manifest 更新检查、差异预览与回滚 | `WebAppManifestUpdateCore/Service` + 无 cookie 重抓/diff/确认/图标 + 3 代 manifest 历史与 restore + Sheet/桥 | 承接 WebApp/manifest 解析；不改 data store/shareSession；手动检查不轮询；图标失败保留旧图标 | 无变化/图标失败/stale/过期/breaking confirm/历史回滚/失败零修改；E2E `webapp-manifest-update` | M | 已交付（v0.9.41 已发版：提交 `357be6f2`，[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §15） |
| B-13 | 社区过滤订阅更新后可查看历史版本、差异并安全回滚 | `FilterListHistoryCore/Service` + 原始规则/元数据快照（3 代/列表）+ diff 预览 + 临时 probe 编译后确认回滚 + Sheet/桥 | 承接 B-04/FilterListStore/`FilterListManifestCore`；只存 raw ABP+meta 不存编译 JSON/密钥；回滚不改源站/手动触发；不改 manifest 迁移语义 | 版本 meta/sha/3 代 prune/diff/缺 confirm/坏版本/编译失败零改动/更新 generation 丢弃/回滚后 before-rollback/重启持久化；E2E `filter-list-history` | M | 已实现（v0.9.42 已发版） |
| B-11 | 下载库多条缺失记录可批量重链，失效历史可一键清理且不删文件 | `DownloadLibraryCore/Service` + 选目录递归匹配/多候选消歧/全量校验后一次更新 + clear-missing 确认 + Repair Sheet/桥 | 承接 B-09/B-10 `DownloadRelinkCore`/probe 与 `missingFiles`；只处理 completed 非无痕；不写/不删下载文件；批量全量校验零修改 | matched/ambiguous/missing/invalid 真值、哈希失败零修改、批量原子更新、清缺失保留进行中/文件仍在行；E2E `download-library-repair` | M | 已发版 v0.9.40（tag `v0.9.40` → `310bcc46` / 构建 681；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.40-PLAN.md) §2/§14） |
| B-14 | 扩展更新/手改前留存旧配置与资源并可安全回滚 | `PluginHistoryCore/Service/Sheet` + `plugin.json`/`meta.json`/资源树快照（3 代/插件、50MB/快照、全局 120/256MB）+ 权限/版本/资源 diff + 确认恢复/失败回滚 + 桥/快照 | 承接 B-12/B-13、`MSExInstaller`/`PluginStore`/`PluginResources`/`ExtensionCapabilityCore`；保留 `id/createdAt/isEnabled/pinned`、授权重过滤；不联网/不同步 | 捕获先于覆盖/两路更新/超限拒绝/坏条 invalid/confirm/资源回滚/保留启用态/卸载清历史；E2E `plugin-history` | M–L | 已交付（v0.9.43 已发版，tag `v0.9.43` → `1764c0c5` / 构建 684）（另一半过滤规则清洗留候补） |
| B-15 | 过滤订阅规则可清洗预览并安全另存/新建自定义列表 | `FilterListCleanupCore/Service/Sheet` + ABP 行分类/统计（注释/空白/重复/不支持选项/修饰符/异常/元素隐藏）+ 只读预览 + 新 `.txt`/新自定义列表原子输出 + 桥/快照 | 承接 `FilterListCore`/`FilterListStore.importCustomList`/`FilterListHistory`；不抓远端、不改源列表/历史/现网编译 | 分类真值/选项白名单/超限/stale/输出覆盖恢复/源不变/编译失败保留定义；E2E `filter-list-cleanup` | M–L | 已发版 v0.9.44（§2） |
| B-16 | 清除浏览数据按实际档案/容器/Web App 作用域且失败关闭 | `BrowsingDataClearCore/Service` + Scope Picker/确认/警告/回执 + `/privacy/clear scope` | 承接 B-03/`SiteDataScope`/`HistoryStore`/`PrivacySettingsSection`；不重做 Site Data 列表；缺失/已删 scope 不回落 default | scope 真值表/历史跳过/共享会话 warning/超时诚实/E2E `browsing-data-clear-scope` + `browsingdataclear` 快照 | S–M | 已纳入 v0.9.45 规划（§2） |

### 2.2 ② Agent 基础（来源：[ANALYSIS-AGENT-2026-12-16.md](ANALYSIS-AGENT-2026-12-16.md)）

| ID | 候选/用户场景 | 第一份可评审交付 | 前置核验/依赖 | 完成证据 | 量级 | 状态/建议阶段 |
|---|---|---|---|---|---|---|
| A-01 | 用户不理解为何设了 Allow 仍确认 | 真实审批路径的决定解释样例 | 先查审批轨迹/历史现有字段；来自执行时决策快照，不用今天策略重建过去 | host/global/forceConfirm/污点/工具开关组合的 reasonCodes 与 UI 一致、敏感值不泄漏 | M | 已交付 v0.9.31（tag `v0.9.31` / 构建 672；`555721e6`；[v0.9.31 实施记录](ROADMAP-0.9.31-PLAN.md#101-实施记录2026-12-16)） |
| A-02 | 记忆写到哪个档案/站点可追溯 | 来源/scope 展示/纠正流程差异稿 | 先审计写入/召回调用点、现 checkup/遗忘入口；不重复造隔离 | 写入→召回→禁用站点→遗忘→重开证据链；不自动升 global | M | 已发布 v0.9.33（`bf317aba`；[规划稿](ROADMAP-0.9.33-PLAN.md) §14；memory-provenance 14/14；未发版） |
| A-03 | 压缩后找回关键决策与约束 | 上下文/归档边界说明与恢复提示 | 核查现有 compaction/archive 搜索；恢复不能再注入超预算内容 | 长会话重要约束保留评估、恢复提示、不静默丢失 | M | 已发版（v0.9.34，tag `v0.9.34` → `2bcf5c09` / 构建 675；[规划稿](ROADMAP-0.9.34-PLAN.md) §14/§14.2） |
| A-04 | 不把预算误当绝对账单封顶 | 已知/未知计费显示与运行前说明 | 核已有价格/成本字段；nil 成本不按 0 伪造安全线 | 已知/未知/切模型/跨日显示诚实，不误阻断 | S–M | 已发版（v0.9.34 随附小项，tag `v0.9.34` → `2bcf5c09` / 构建 675；[规划稿](ROADMAP-0.9.34-PLAN.md) §14/§14.2） |
| A-05 | 站点策略迁移 | 冲突预览 + 逐项 allow + 差异恢复 | v0.9.30；host 空不能升级全局；不注册 Agent 自主放权工具 | 默认不放宽、resolver 观测、备份/stale 无部分写、forceConfirm 不被绕过 | M | 已交付 v0.9.30（tag `v0.9.30` / 构建 671；`e1b13b53`；[v0.9.30 实施记录](ROADMAP-0.9.30-PLAN.md#10-实际记录)） |
| A-06 | 技能可复用且不过时 | 选一技能的版本/权限/失败用例 | 查 SkillStore/评估入口；不按提示词长度评优 | 限定权限下完成任务、版本/回滚/失败用例一致 | M | 已发布 v0.9.36（tag `v0.9.36` → `52fe5d28` / 构建 677）（`SkillContractCore` 只读体检：未声明占位符/未知工具/缺失 companion/触发歧义/风险文本；useSkill 附提示不自动改；[规划稿](ROADMAP-0.9.36-PLAN.md)） |
| A-07 | 运营账号动作始终在正确隔离上下文执行 | `AccountExecutionContextCore` + scoped/ephemeral 服务；提及/健康/竞品/回复迁移，缺失/错号/停用/改绑 fail-closed | 复核 `PromotionAccountSessionStore` 与各调用点；公共扫描用 ephemeral 不碰 default store；不新增同步域 | harness 真值 + 双账号容器/错号/公共扫描零默认 Cookie/后台标签回收 E2E `promotion-account-context`；回归 `promotion-*` | M–L | 已发版 v0.9.35（[规划稿](ROADMAP-0.9.35-PLAN.md) §15/§15.3；tag `v0.9.35` → `807ce9ea` / 构建 676） |
| A-08 | 导入技能包前知道是否安全且不会丢旧技能 | `SkillPackageAuditCore` 只读预览 + 同名备份与原子替换 + 预览 Sheet | 复用 `ArchiveKit` `isLink/unsafeMemberPath` 与 `SkillContractCore`；不执行包内脚本；限制 200 文件/4MB 单文件/16MB 总量 | 路径穿越/符号链接/多根/超大阻断且不写盘；同名需 confirm；备份/`restore-last`；E2E `skill-import-preflight` | M | 已发版 v0.9.37（tag `v0.9.37` → `bf2ce175` / 构建 678；[规划稿](ROADMAP-0.9.37-PLAN.md) §4/§15） |
| A-09 | 修改/删除技能配套文件后能回到完整旧版技能目录 | `SkillTreeHistoryCore` + 目录整树版本（含 companion 文件）+ 文件变更 diff/原子回滚 | 承接 A-08 companion 支持；保留旧 `.md` 历史可读；200 文件/4MB/16MB/10 版；不执行脚本 | 目录快照/去重/diff/legacy 兼容/超限与 symlink 拒绝；回滚后完整树与恢复前快照；E2E `skill-tree-history` | M–L | 已发版 v0.9.38（tag `v0.9.38` → `ef6a0519` / 构建 679；[规划稿](ROADMAP-0.9.38-PLAN.md) §3/§14/§15） |
| A-10 | 自定义模型服务档案可安全迁移/分享且不泄露密钥 | `ModelProfilePortableCore/Service` + `desire-model-profiles/1` 导出/导入预览（敏感头/Key 剥离、同名重命名/跳过） | 复用 `AIProviderProfile`/`AgentPreferenceStore`；不读 Keychain、不覆盖现有档案、不联网 | 哨兵 key/header 不泄漏、schema/大小/冲突 rename/skip、导入新 id/keychainAccount、E2E `model-profile-portable` | M | 已发版 v0.9.39（tag `v0.9.39` → `8313cfb7` / 构建 680；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.39-PLAN.md) §3） |
| A-12 | 会话 JSON 导出/导入保留归档边界与压缩账本 | `AgentConversationCodec` `desire-conversation/2` + live/archive 分离 + `compactedUsage` + 全量 id remap + 导入写伴生归档 + v1 兼容 | 承接 A-03/会话导出；不改现有会话/归档 JSON 格式；限额 live+archive 5000/20MB | v1/v2 往返/重复导入/超限/坏文件/跨归档引用与工具配对/账本一致；`agent-json`/`context-continuity` 回归 | M | 已交付（v0.9.41 已发版：提交 `1c326d91`，[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §15） |
| A-13 | 模型服务档案可批量检查健康状态与连接错误分类 | `ModelProfileHealthCore/Store/Service/Sheet` + 非密钥配置指纹 + 分类/延迟/角色/过期 + 并发/超时 + 桥/快照 | 承接 A-10/`AIConnectivity`/AgentPreferenceStore；只显式触发不轮询；不存 key/header 值/响应体/endpoint 明文；不自动切换 active/fallback/bypass | 分类真值/401/500/超时/缺 key/未检查/stale、限并发与超时、无 key 不发请求、不改配置、坏文件告警、重启持久化；E2E `model-profile-health` | M | 已实现（v0.9.42 已发版） |
| A-11 | MCP 服务器工具表变更可审查：新增/移除/schema/描述/风险变化与基线确认 | `MCPToolInventoryCore/Store` + 每服务器基线/最新摘要（仅名/摘要/风险）+ diff + 设置页徽标/Sheet/桥 | 复用 MCPStore 连接/refreshTools/risk；只存摘要不存原文/密钥；accept 只更新基线，不自动改启用/禁用/审批；每快照 ≤256 工具 | canonical 摘要不误报、5 类变更/riskDirection、连接/刷新/stdio 接线、损坏回退、accept 确认；E2E `mcp-tool-inventory` | M–L | 已发版 v0.9.40（tag `v0.9.40` → `310bcc46` / 构建 681；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.40-PLAN.md) §3/§14） |
| A-14 | 审批历史可按范围筛选并导出脱敏审计包独立核验 | `ApprovalHistoryAuditCore/Service/Sheet` + 无原始 decision/hook 文本白名单 + `approval-history-audit/1` + manifest/entriesSHA + 只读 verify + 桥/快照 | 承接 A-01/`ApprovalPolicyStore.history`（≤200）/P-14 包模式；只输出 decisionClass/source 白名单/explanation 固定字段；不改规则/历史/审批/规则 | 过滤/period/分类/哨兵泄漏/包篡改/缺文件/forbidden/issue/零写；E2E `approval-history-audit` | M | 已交付（v0.9.43 已发版，tag `v0.9.43` → `1764c0c5` / 构建 684）（技能效果报告留候补） |
| A-15 | 技能使用效果可汇总为诚实报告并本地导出核验 | `SkillEffectReportCore/Service/Sheet` + 白名单报告（样本/成功率/health/连败/topTools）+ 富文本/MD + `skill-effect-report/1` 包/verify + 桥/快照 | 承接 `SkillUsageRecord`/`SkillStore`/`SkillHealth`；不输出 triggers/原始文本/conversationID；不写回 usage/技能 | 阈值/排序/脱敏 sentinel/verify 篡改/缺文件/空库；E2E `skill-effect-report` | M | 已发版 v0.9.44（§3） |
| A-16 | 记忆知识库导入前可见新/重复/冲突/容量，超限不淘汰并可撤销 | `MemoryImportPlanCore` + `AgentMemoryStore` 批量 apply/undo + `MemoryImportPreviewSheet` + `/memory/import/preview|apply|undo` | 复用 `MemoryImport.parse`/`MemoryConflict`/`MemoryProvenanceCore`/200 上限；不改 Markdown 格式；不自动合并/淘汰 | 分类真值/容量门禁/stale/undo conflict/原地 tombstone/E2E `memory-import-preview` + `memoryimportpreview` 快照 | M | 已纳入 v0.9.45 规划（§3） |

### 2.3 ③ 浏览器 + Agent 融合（来源：[ANALYSIS-FUSION-2026-12-16.md](ANALYSIS-FUSION-2026-12-16.md)）

| ID | 候选/用户场景 | 第一份可评审交付 | 前置核验/依赖 | 完成证据 | 量级 | 状态/建议阶段 |
|---|---|---|---|---|---|---|
| F-01 | 他人使用工作流不再猜输入 | 五类型表单 + 共享 resolver | v0.9.30 旗舰；Webhook 数值兼容与五入口对照 | 五入口同字符串表、坏参数零导航、默认/false/0、敏感不泄值 | M | 已交付 v0.9.30（tag `v0.9.30` / 构建 671；`17f747f7`；[v0.9.30 实施记录](ROADMAP-0.9.30-PLAN.md#10-实际记录)） |
| F-02 | 工作流失败知道卡在哪/是否已提交 | 失败分类与终态断言样例 | 先映射现有 StepResult/message/AssertCore；不把每个异常变新顶层类型 | 假站点：元素缺失/重名/登录跳转/响应丢失/成功迟到分类一致；outcome-unknown 不自动再点 | M | 已交付 v0.9.31（tag `v0.9.31` / 构建 672；`b465db4e`；[v0.9.31 实施记录](ROADMAP-0.9.31-PLAN.md#101-实施记录2026-12-16)） |
| F-03 | 站点变化后理解适配器为何停用 | 健康原因与恢复说明 | 核查失败分类是否混算网络/登录/取消/协议；不改阈值除非有证据 | 分类夹具、健康页原因/恢复指引；不自动高权限升级 | S–M | 已发布 v0.9.33（`1107a064`；[规划稿](ROADMAP-0.9.33-PLAN.md) §14；dpp-adapter-health 13/13；未发版） |
| F-04 | Studio 安全验证适配定义 | 只读检查 + 目标可见预览 | 复用协议校验；零页面写入；不绕过审批直接 executeJS | 预览零写、目标可见、定义校验错误可定位 | M | 已发版（v0.9.34，tag `v0.9.34` → `2bcf5c09` / 构建 675；[规划稿](ROADMAP-0.9.34-PLAN.md) §14/§14.2） |
| F-05 | 安全试跑动作 | 带审批的运行计划与审计 | ②审批 + ④副作用语义；先完成 F-04/审批设计 | 明确副作用计划、真实审批、结果/取消记录 | M–L | 已发版 v0.9.35 第一阶段（动作计划+本地 fill-only 受控试跑；[规划稿](ROADMAP-0.9.35-PLAN.md) §15/§15.3；tag `v0.9.35` → `807ce9ea` / 构建 676）；第二阶段见 F-07（规划中） |
| F-07 | Studio 本地动作可确认执行且不越权 | Effects/danger 分类 + 静态风险下限 + 一次性用户票据 + 白名单 fill/select/click 执行回执 | 承接 v0.9.35 F-05 第一阶段/F-04 校验；复用 pageAction 执行器/PageActionLedger/DPPActionUndoCore；outbound/persist/danger 仍只给计划 | local + 非 submit click 成功；目标/页面/planHash 变化或票据过期/复用拒绝；outbound/persist/navigate/mcp/upload/Enter 拒绝；回执不含值；E2E `dpp-studio-execution` | M–L | 已发布 v0.9.36（tag `v0.9.36` → `52fe5d28` / 构建 677）（[规划稿](ROADMAP-0.9.36-PLAN.md)） |
| F-08 | 关闭 Studio 后仍知道本地执行做过什么/为何被阻断 | `DPPStudioReceiptHistoryCore` + 本地上限 50 条脱敏回执 + 历史 Sheet/桥 | 承接 F-07 票据/白名单执行；只记录已知票据尝试；不存 fill/select 值、去 URL query；不重放 | 成功/阻断/后置失败均有记录且无哨兵值；未知 ticket 不写；清空/损坏回退；E2E `dpp-studio-receipt-history` | S–M | 已发版 v0.9.37（tag `v0.9.37` → `bf2ce175` / 构建 678；[规划稿](ROADMAP-0.9.37-PLAN.md) §5/§15） |
| F-09 | Studio 本地执行历史可导出为脱敏审核包供归档复核 | `DPPStudioReceiptExportCore/Service` + receipts.json/md + manifest 哈希 | 承接 F-08 回执历史（≤50 条，模型无 fill/select 值）；白名单键导出，`platformVerified=false`，只写目标目录新文件夹 | 空/50 条/哨兵值不泄漏/转义/manifest 回读/output-exists；E2E `dpp-studio-receipt-export` | S–M | 已发版 v0.9.38（tag `v0.9.38` → `ef6a0519` / 构建 679；[规划稿](ROADMAP-0.9.38-PLAN.md) §4/§14/§15） |
| F-10 | DPP 适配包更新后可回滚到旧版本 | `DPPAdapterHistoryCore` + 覆盖前快照（`dpp-adapter-history`，8 份）+ 列表/确认回滚（默认禁用；pin 校验） | 承接现有 import/install/saveDraft/pin；不改下载规则备份；不执行适配包 | 覆盖前快照、快照失败 abort、恢复默认禁用、无效/pin 拒绝、remove 清历史；E2E `dpp-adapter-history` | M | 已发版 v0.9.39（tag `v0.9.39` → `8313cfb7` / 构建 680；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.39-PLAN.md) §4） |
| F-12 | DPP 适配器选择器健康证据可回看且随版本失效 | `DPPSelectorHealthCore/Store` + 仅已装匹配指纹的显式预览结果脱敏留存（≤10/适配器，无页面值/URL/rect）+ 替换清理 + Sheet/桥 | 承接 F-03/F-04 只读预览；不改预览/协议/适配包/执行；不自动扫描 | targets states/counts/fresh/stale、替换清理、坏文件告警、哨兵不泄漏；E2E `dpp-selector-health` | M | 已交付（v0.9.41 已发版：提交 `e37a2fc0`，[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §15） |
| F-13 | DPP 选择器健康可对比回归并导出/核验自包含审核包 | `DPPSelectorHealthDiffCore` + `DPPAdapterCheckupCore/Service` + 审核包 schema/manifest/只读核验 + Sheet/桥 | 承接 F-12/F-11/DPPStudioReceiptExport；只读快照/适配器；不自动修复/安装/执行；包含 adapter 定义+健康+diff 但不含页面值/rect/query/错误原文 | 快照 diff 方向/新 missing/invalid/recovered/指纹变化/截断、包导出/缺文件/篡改/forbidden key/一旦导出不改 store；E2E `dpp-adapter-checkup` | M–L | 已实现（v0.9.42 已发版） |
| F-11 | DPP 适配包回滚前看清当前与历史/两历史差异与风险 | `DPPAdapterHistoryDiffCore/Service` + 结构化 diff（hosts/pathPrefixes/protocol 集合/actions/download/metadata）+ 风险 flags + 只读 Compare Sheet/桥 | 承接 F-10 历史快照与 pin/restore；纯只读不执行/不联网/不改配置；忽略时间戳、sourceURL 仅 changed，输出有界 | 空差异/各集合增删改/风险 flags/两历史比较/无效快照错误/只读不变；E2E `dpp-adapter-history-diff` | M | 已发版 v0.9.40（tag `v0.9.40` → `310bcc46` / 构建 681；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.40-PLAN.md) §4/§14） |
| F-06 | 有限表达式/断点续跑 | 有限 DSL 或恢复设计 | F-01/02 稳定后；禁止任意脚本求值 | 变量来源/权限约束、恢复不重复副作用 | L | 暂缓（门槛） |
| F-14 | Studio 校验诊断给出可解释修复建议并安全应用草稿字段 | `DPPStudioRepairCore/Service` + 诊断→建议映射/仅 name/hosts/pathPrefixes 安全规范化 + 内存补丁并重校验 + Studio UI/桥/快照 | 承接 F-04 `DPPStudioValidationCore`；不猜选择器/不改 protocol JSON/不写 Store/页面/不安装；只读/无写桥端点 | 诊断映射/autoFix 幂等/未知或 manual 拒绝/重校验/Store 零写/错误码；E2E `dpp-studio-repair` | M | 已交付（v0.9.43 已发版，tag `v0.9.43` → `1764c0c5` / 构建 684）（试跑证据包/选择器候选留候补） |
| F-15 | DPP Studio 失败选择器可推荐只读 DOM 候选 | `DPPSelectorCandidateCore/Service` + 只读扫描稳定属性（data-testid/id/name/aria-label/role/type）+ 唯一可见校验/评分≤12 + Studio 建议/桥/快照 | 承接 F-04/F-13/F-14、`DPPStudioPreviewService`/`ValidationCore`；不读 value/文本/HTML/query、不写 DOM、不自动改协议/不执行 | 属性白名单/唯一可见/转义/上限/无稳定；E2E `dpp-selector-candidates` | M | 已发版 v0.9.44（§4） |
| F-16 | DPP Studio 未保存草稿可恢复，保存覆盖前审查差异与风险 | `DPPStudioDraftCore/Store/Service/ReviewSheet` + Studio autosave/banner/Review + `/dpp/studio/drafts/*` | 复用 `DPPAdapterHistoryDiffCore`/`DPPAdapterHistoryStore`/现有 `saveDraft` 保护；不改协议/不安装/不自动启用 | 草稿 roundtrip/corrupt skip/baseChanged/diff risk/不写 adapter/E2E `dpp-studio-draft` + `dppstudiodraft` 快照 | M | 已纳入 v0.9.45 规划（§4） |

### 2.4 ④ 替人干活与后台自动化（来源：[ANALYSIS-AUTOMATION-2026-12-16.md](ANALYSIS-AUTOMATION-2026-12-16.md)）

| ID | 候选/用户场景 | 第一份可评审交付 | 前置核验/依赖 | 完成证据 | 量级 | 状态/建议阶段 |
|---|---|---|---|---|---|---|
| W-01 | 外部脚本可信触发工作流 | 签名/时间戳/轮换/503 状态 | v0.9.30；秘密库事务与故障注入；与输入解析协作 | 错签/过期/重放/宽限/忙碌可重试/凭据不可读不降级；202 后运行历史 | M | 已交付 v0.9.30（tag `v0.9.30` / 构建 671；`8ee24f43`；[v0.9.30 实施记录](ROADMAP-0.9.30-PLAN.md#10-实际记录)） |
| W-02 | 中断后用户知道哪些副作用需核对 | unknown 状态与恢复指引差异表 | 追踪真实使用 ledger 的工具全链；不重复执行；与审批/恢复动作合并 | completed 不重放、unknown 不自动重放、明确重试后次数与审计一致、故障注入 | M | 已交付 v0.9.31（tag `v0.9.31` / 构建 672；`81997b20`；[v0.9.31 实施记录](ROADMAP-0.9.31-PLAN.md#101-实施记录2026-12-16)） |
| W-03 | 从触发记录找到最终产物/审批 | 一条实际运行链 ID/状态关联图 + 最小补丁 | 先查既有 run/history/通知/产物映射；轻量关联不建统一平台 | 触发→接受→运行→产物可关联，queued/running/succeeded/failed/interrupted 分开 | S–M | 已发布 v0.9.33（P0 旗舰 `ba7b762c`；[规划稿](ROADMAP-0.9.33-PLAN.md) §14；run-trace 27/27；未发版） |
| W-04 | 队列接管边界可靠 | 移交/认领故障点表 | 双封闭进程、租约、接管前后终止；复用 ResidentJob 机制 | 唯一拥有者、无重复外部动作、取消无遗留进程 | M | 已发布 v0.9.36（tag `v0.9.36` → `52fe5d28` / 构建 677）（`QueueTakeoverCore` 条目级 O_EXCL claim/心跳/接管，先持久化 spec 后删队列，旧格式兼容；[规划稿](ROADMAP-0.9.36-PLAN.md)） |
| W-05 | 研究结果可核查 | 论断—来源—时间差异样例 | 复核现有 quote 契约/来源模型；抓取时间与发布/事件时间分开 | 错引用/无引用/来源失败/重复来源可见；不只报引用数量 | M | 已发版（v0.9.34，tag `v0.9.34` → `2bcf5c09` / 构建 675；[规划稿](ROADMAP-0.9.34-PLAN.md) §14/§14.2） |
| W-06 | 批处理只补失败项 | 单项 manifest 与恢复计划 | 复核既有批量 Store/manifest；输出新文件 | 失败项局部重试、取消保留已完成项、原文件不变 | M | 已发布 v0.9.33（⑦ `6e378570`；[规划稿](ROADMAP-0.9.33-PLAN.md) §14；office-batch-retry 18/18；未发版） |
| W-07 | 持久 hook 投递/业务幂等 | 接受事务与 unknown 恢复设计 | W-01/02/03 稳定且有真实断电/重启需求 | 幂等键/持久账本/副作用恢复设计与证据 | L | 暂缓（门槛） |
| W-08 | 每日运营循环到点真实执行且分步可核对 | `OperationsRunCore` 步骤计划/幂等/部分失败/通知去重 + 确定性 builtin + 手动 force | 复用 MentionRadar/CompetitorChecker/OperationsLoopPlan/JobStore；不调用模型、不发帖/回复、不落页面正文；依赖 A-07 上下文 helper | 步骤状态机/同日幂等/本地 fixture 扫描与竞品 diff/通知一次 E2E `operations-loop`；回归 `promotion-*`、`task-triggers` | M–L | 已发版 v0.9.35（[规划稿](ROADMAP-0.9.35-PLAN.md) §15/§15.3；tag `v0.9.35` → `807ce9ea` / 构建 676） |
| W-09 | 等待队列看得见、可取消，满队列不再静默丢最旧 | `ResidentQueueControlCore` + Observable 队列 UI + cancel/clear 边界 + `queue-full` | 承接 W-04 claim 状态；cap=50 满拒绝新入队；running/活跃 claim 拒绝取消；UI/桥不显示 prompt | 取消真值表 + 满 50 拒绝且最旧保留 + 取消运行中拒绝 + 快照/E2E `resident-queue-control` | M | 已发版 v0.9.37（tag `v0.9.37` → `bf2ce175` / 构建 678；[规划稿](ROADMAP-0.9.37-PLAN.md) §6/§15） |
| W-10 | 待跑队列可暂停/恢复且取消真正终止等待中的任务 | 暂停偏好/启动闸门 + `waitForSlot(queueID:)` 可暂停/可取消 + UI/桥 | 承接 W-09/W-04；暂停不删条目/不停运行中；取消条目必须唤醒等待者返回 queue-cancelled；不改满队列/claim 真值表 | 暂停持久化/恢复出队/adopt 跳过/取消等待者不启动；E2E `resident-queue-pause` + 回归 `resident-queue-control` | M | 已发版 v0.9.38（tag `v0.9.38` → `ef6a0519` / 构建 679；[规划稿](ROADMAP-0.9.38-PLAN.md) §5/§14/§15） |
| W-11 | 待跑队列可手动置顶/上移/下移且按队列顺序唤醒等待者 | `ResidentQueueOrderCore` + priority 重写/持久化 + `wakeQueueWaiters` 按队列顺序 + UI/桥 | 承接 W-10 waiters/claim 规则；仅无 claim 可移动；不改取消/暂停/claim 真值表 | up/down/top/bottom、tie-break、运行/claim 拒绝、重启顺序、wake 顺序；E2E `resident-queue-order` | M | 已发版 v0.9.39（tag `v0.9.39` → `8313cfb7` / 构建 680；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.39-PLAN.md) §5） |
| W-13 | 待跑队列同源去重与来源积压上限 | `ResidentQueueDedupeCore` + Entry 可选 sourceKey/dedupeKey + 每来源 pending 上限 5 + duplicate/source-limit 错误；全局 50 不变 | 承接 W-04/W-09..W-11；仅 pending 去重不阻止运行中；旧无 key 行为不变；interactive 默认不自动 key | dedupe/source cap/取消重入/满队列/旧 JSON/运行中不拦/错误不泄 prompt；E2E `resident-queue-dedupe` | M | 已交付（v0.9.41 已发版：提交 `ffea7011` + 测试 `53c86aa6`，[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §15） |
| W-14 | 待跑队列可按来源暂停/恢复与按来源批量取消 | `ResidentQueueSourceControlCore` + 来源暂停集合持久化 + runner waiter 跳过 + 按来源确认取消（不改 running/活跃 claim） | 承接 W-13/`BackgroundAgentRunner`；暂停只拦新入队与启动，不影响其它来源/运行中；全局暂停/排序/claim/50 上限不变 | 来源暂停/恢复/跨重启、新入队 source-paused、其它来源继续、批量取消 confirm/running/stale 计数、64 上限/坏偏好；E2E `resident-queue-source` | M | 已实现（v0.9.42 已发版） |
| W-12 | 定时任务运行历史可归档导出、旧历史可安全清理 | `TaskRunArchiveCore/Service` + JSON schema `desire-task-runs/1`（默认元数据、内容可选脱敏截断）+ cleanup preview/confirm + 运行历史 Sheet/桥 | 承接 AgentScheduler.runs（≤100）/seed/RunRecord；只删终态+finishedAt 非空且保留每任务最新，不动任务/调度/预算；导出不覆盖 | 默认不含 prompt/context/output、哨兵脱敏截断、筛选/无匹配、queued/运行中保护、keepLatest/确认清理、E2E `task-run-archive` | M | 已发版 v0.9.40（tag `v0.9.40` → `310bcc46` / 构建 681；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.40-PLAN.md) §5/§14） |
| W-15 | 定时任务配置可回看差异并确认回滚且不泄密钥 | `TaskConfigHistoryCore/Store/Service/Sheet` + 每任务配置快照（5/任务、200 全局、64KB prompt）+ diff/确认恢复 + 保留运行态/当前 webhook 密钥 + 桥/快照 | 承接 `AgentScheduler.save()`/W-12 运行归档/`TaskDAGCore`/TaskTriggerCenter；排除运行态与 token/signingSecret/previous*；恢复需图/名称校验 | 捕获去重/prune/运行态不产版本/secret 不出现/确认/名称与环拒绝/恢复保留运行态与当前密钥/清历史；E2E `task-config-history` | M–L | 已交付（v0.9.43 已发版，tag `v0.9.43` → `1764c0c5` / 构建 684） |
| W-16 | 工作流配置可回看版本差异并确认恢复且不泄密钥 | `WorkflowConfigHistoryCore/Store/Service/Sheet` + 每工作流 5 版/全局 200 配置快照 + diff/确认恢复/保留当前 webhook 密钥 + 桥/快照 | 承接 `WorkflowStore`/`WorkflowEditCore`/`WorkflowWebhookCore`/W-12/W-15 模式；排除 token/secretRef/previousSecret、运行 history、录制态、敏感值 | 捕获前移/全部 mutator 覆盖/去重/prune/名称与步骤校验/恢复回滚/密钥 sentinel；E2E `workflow-config-history` | M–L | 已发版 v0.9.44（§5） |
| W-17 | 视频批量逐项 manifest、只补跑失败项并可取消 | `VideoBatchManifestCore` + `VideoBatchStore` manifest/retry/cancel + JobDetail 摘要 + `/video/batch/retry|manifest` | 复用 Office/Image 批 manifest 模式与 `JobControl`；concat 原子拒绝补跑；旧 job 无 manifest 不猜 | 逐项真值/旧产物 hash+mtime 不变/attempts/cancel 文件间/E2E `video-batch-retry` + `videobatchdetail` 快照 | M | 已纳入 v0.9.45 规划（§5） |
| W-19 | 任务/工作流配置独立迁移包：白名单脱敏、哈希、预览/冲突、导入默认安全 | `AutomationPackCore/Service/Sheet` + `desire-automation-pack/1` 单 JSON（contentHash）+ 剥离 webhook token/secretRef/previous*、本机文件夹路径、feed 私密 query、profile/container/contextPack UUID、敏感输入默认值 + 冲突 `skip\|rename`（无 replace）+ 新任务禁用/新工作流无 webhook 无 offer + `/automation/pack/export\|preview\|apply` + 桥/快照 | 承接旧 `/agent/tasks/export\|import`（字段有限、按名跳过、无工作流）与全量备份（按 UUID/全量域）的缺口；复用 `TaskConfigHistoryCore`/`WorkflowConfigHistoryCore` 白名单/校验/历史记录；不改旧接口/备份/同步域；包 ≤1 MB、任务+工作流各 ≤200 | 哨兵秘密/路径/UUID 扫描零命中、白名单往返、hash/篡改/大小上限、skip/rename 引用重写、unresolved 警告、任务强制 disabled、工作流 webhook/offer 关闭、apply 回滚、旧导出/备份回归；E2E `automation-pack` + `automationpack` 快照 | M | 已实现（v0.9.47 已发版；§4） |

### 2.5 ⑤ VideoPro（来源：[ANALYSIS-VIDEOPRO-2026-12-16.md](ANALYSIS-VIDEOPRO-2026-12-16.md)）

| ID | 候选/用户场景 | 第一份可评审交付 | 前置核验/依赖 | 完成证据 | 量级 | 状态/建议阶段 |
|---|---|---|---|---|---|---|
| V-01 | 预览与导出一致可信 | 特征素材与抽帧/采音对照 | 共享合成器；固定时间容差；代理与原片区分 | 身份 LUT/红蓝交换/透明角点/多轨音频等预览与输出一致 | M | 已发版（v0.9.34，tag `v0.9.34` → `2bcf5c09` / 构建 675；[规划稿](ROADMAP-0.9.34-PLAN.md) §14/§14.2） |
| V-02 | 快速编辑不被旧结果覆盖 | 现有取消生命周期实测 | 核查 `rebuildTask.cancel` 与取消检查；记录重建次数/延迟 | 连续拖动/切项目/关闭/删代理无旧合成覆盖；有缺口才加最小版本保护 | S–M | 已交付 v0.9.32（tag `v0.9.32` / 构建 673；`ed0a7835`；[v0.9.32 实施记录](ROADMAP-0.9.32-PLAN.md#161-实施记录2026-12-17)） |
| V-03 | 混音多方案比较 | 项目内方案列表 + 差异/应用/undo | v0.9.30；trackUUID、旧工程、两频率音频；先验证取消链 | 保存/重开/应用/一步 undo/缺轨重算可闻性/导出冻结 | S–M | 已交付 v0.9.30（tag `v0.9.30` / 构建 671；`3db9edd5`；[v0.9.30 实施记录](ROADMAP-0.9.30-PLAN.md#10-实际记录)） |
| V-04 | 导出失败可定位与局部重试 | 输出状态与错误映射差异稿 | 先核 ExportState/JobStore；回读实际产物；清本次 partial | 不可读/空合成/编码器/冲突/取消分类，失败只重试必要段 | M | 已发布 v0.9.33（`20d82225`；[规划稿](ROADMAP-0.9.33-PLAN.md) §14；video-export-diagnosis 19/19；未发版） |
| V-05 | HDR/HLG | 端到端色彩/位深 spike 报告 | Reader/CI/Writer/元数据/平台输出都验证；不是加编码器枚举 | 10bit 样本编码参数/标签/亮度梯度/降级策略 | L | 暂缓（独立 spike） |
| V-06 | 嵌套序列/总线 | 引用与时间域设计 | 时间线/undo/资源/混音语义稳定；明确引用或复制/循环 | 时间映射/资源删除/导出/撤销证据 | L–XL | 暂缓（门槛） |
| V-07 | 一次导出多渠道多画幅视频与封面清单 | `VideoChannelExportCore` + Service/Sheet/桥 `channelExport`；复用 Canvas/导出回读/帧渲染，不覆盖已有文件 | 复用 `TimelineCore.Canvas.hd1080/vertical/square` 与 `VideoExportAttempt`；预置映射非官方规格、可取消；无自动上传 | 画布/封面/路径/manifest 真值 + 真实 2s 素材导出横竖屏/ffprobe/失败取消 E2E `video-channel-export`；回归 video 导出与 parity | M–L | 已发版 v0.9.35（[规划稿](ROADMAP-0.9.35-PLAN.md) §15/§15.3；tag `v0.9.35` → `807ce9ea` / 构建 676） |
| V-08 | 渠道交付包同时交付可核验的字幕与章节 | VideoChannelExport sidecar manifest + subtitles/chapters 伴随文件/哈希/回读 | 复用 v0.9.35 V-07 导出包与 `VideoEditorStore.exportSubtitles/exportChapters`；不改时间线/素材 | 字幕 cue/章节 marker/哈希/字节回读；空轨/空标记/覆盖/取消/失败状态；E2E `video-delivery-sidecars` | M | 已发布 v0.9.36（tag `v0.9.36` → `52fe5d28` / 构建 677）（[规划稿](ROADMAP-0.9.36-PLAN.md)） |
| V-09 | 渠道交付包拷走/改过之后能验证是否完整 | `VideoDeliveryVerifyCore` + 只读 Service（存在/字节/哈希/状态/路径安全）+ Verify Sheet/桥 | 承接 V-07/V-08 manifest；只读不修复；`deep=true` 流式 SHA-256 可取消；旧 manifest 无 sidecars 兼容 | 真包通过；缺失/同字节篡改/越界路径/未完成状态稳定报告；验证不改文件；E2E `video-delivery-verify` | M | 已发版 v0.9.37（tag `v0.9.37` → `bf2ce175` / 构建 678；[规划稿](ROADMAP-0.9.37-PLAN.md) §7/§15） |
| V-10 | 视频工程可连同素材/LUT 带得走且可校验重开 | `VideoProjectPackCore/Service` + `.dtlpack`（manifest/project.dtl/content-addressed files）+ verify/open | 承接 V-07/V-09；收集 sources/clip sourceURL/lutPath，缺失阻断；1MB 流式复制+哈希，空间预检，不覆盖/不改源 | 缺媒体/篡改/越界/空间/映射/打开后素材可读；E2E `video-project-pack`；回归 video export/verify | M–L | 已发版 v0.9.38（tag `v0.9.38` → `ef6a0519` / 构建 679；[规划稿](ROADMAP-0.9.38-PLAN.md) §6/§14/§15） |
| V-11 | 搬移视频素材后能批量扫描重链缺失素材 | `VideoMediaRelinkCore/Service` + 选目录按名称/大小/元数据消歧预览 + 一次应用/undo | 承接单条 relink；新增 Optional `fileSizeBytes`；不哈希大视频/不改素材 | matched/ambiguous/missing 真值、全量校验、source id/引用/时间线保留、undo；E2E `video-project-relink` | M–L | 已发版 v0.9.39（tag `v0.9.39` → `8313cfb7` / 构建 680；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.39-PLAN.md) §6） |
| V-13 | VideoPro 视频工程保存可验证、保留备份历史并确认恢复 | `VideoProjectSaveCore/Service` + 临时写/回读 `.bak`+最多 3 代历史 + 损坏目标保护 + restore confirm/pre-restore/失败回滚；草稿成功才清 | 承接 V-10/草稿；不改 `.dtl` 格式/素材；仅 `.dtl` 本地文件 | 保存校验/损坏拒绝/allow 覆盖/轮换/prune/恢复/失败回滚/草稿一致；E2E `video-project-save-history` | M–L | 已交付（v0.9.41 已发版：提交 `e2c72813`，[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §15） |
| V-14 | 混音方案可跨项目迁移并按轨道映射应用 | `VideoMixTransferCore/Service` + `desire-video-mix/1` pack + 轨道名/类型映射预览 + 冲突 rename/skip/replace + 一步 undo | 承接 V-03/VideoMixSnapshot/TimelineCore；只含方案与轨道描述符不含媒体/片段/路径；不改当前混音/opaque 保留/不自动应用 | pack 编解码/同名/唯一映射/歧义/无轨映射/冲突策略确认/容量 12/过期 stale/一步 undo/源项目不变；E2E `video-mix-pack` | M | 已实现（v0.9.42 已发版） |
| V-12 | 工程 LUT 丢失/损坏时能体检并批量重链或清除失效引用 | `VideoLUTHealthCore/Service` + LUT 健康状态/引用片段数 + 选目录逻辑名匹配（去 hash8 前缀）/候选验证 + 一次 commit/undo + Clear + Sheet/桥 | 复用 ColorGrading.loadLUT/importLUT 与 VideoEditorStore commit；只处理非 ok 引用；不改渲染/导出 LUT 逻辑、不删源文件；受管复制 | ok/missing/unreadable/invalid 真值、hashed 前缀匹配、全量验证、保留 intensity/其余调色、undo/清除确认；E2E `video-lut-health` | M–L | 已发版 v0.9.40（tag `v0.9.40` → `310bcc46` / 构建 681；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.40-PLAN.md) §6/§14） |
| V-15 | VideoPro 代理缓存可策略化预览并安全清理（保护在用/生成中） | `ProxyCacheCleanupCore/Service/Sheet` + 预算/年龄/孤儿/失效计划 + 会话源/生成中保护集合 + 确认 apply/逐项 failed + 桥/快照 | 承接 `ProxyMediaStore`/`VideoEditorStore` 会话/`DiagnosticGC`；只删 `VideoProProxies` 普通文件与 manifest 条目，不删源媒体/工程；不加 lastUsed 字段 | 分类真值/预算最旧优先/保护/符号链接/confirm/busy/失败回执/目录与 manifest 更新/源不变；E2E `video-proxy-cleanup` | M | 已交付（v0.9.43 已发版，tag `v0.9.43` → `1764c0c5` / 构建 684）（混音批量比较留候补） |
| V-16 | 导出编码预设可带校验迁移并预览冲突 | `VideoExportPresetPackageCore/Service/Sheet` + `desire-video-export-presets/1` 目录包/manifest/sha + rename/skip/replace 预览 + Store 原子写/verify + 桥/快照 | 承接 `VideoExportPreset`/`VideoExportPresetStore`；保留旧 raw JSON 入口；不覆盖内置/已有目录；不改编码/导出引擎 | 范围与重名/冲突/内置保护/confirm/pack-changed/失败回滚/旧 JSON 兼容；E2E `video-export-preset-pack` | M | 已发版 v0.9.44（§6） |
| V-17 | 替换片段素材但保留位置/时长/速度/调色/LUT/关键帧/蒙版/音频FX/转场 | `VideoClipReplaceCore/Service` + clip 菜单/确认 Sheet + `/video/project/clips/replace/preview|apply` | 复用 `TimelineCore.Clip`/`VideoEditorStore.commit`；保留字段、清源派生 `reversed/deflicker`、源长度校验；不改工程 schema | 保留/清理清单/短源/kind/一步 undo/导出像素验证/E2E `video-clip-replace` + `videoclipreplace` 快照 | S–M | 已纳入 v0.9.45 规划（§6） |

### 2.6 ⑥ ImagePro（来源：[ANALYSIS-IMAGEPRO-2026-12-16.md](ANALYSIS-IMAGEPRO-2026-12-16.md)）

| ID | 候选/用户场景 | 第一份可评审交付 | 前置核验/依赖 | 完成证据 | 量级 | 状态/建议阶段 |
|---|---|---|---|---|---|---|
| I-01 | 自动裁透明边 | alpha 边界 + setCrop 预览/应用 | v0.9.30；复用既有非破坏 cropRect；不扩全对象坐标 | base rect、旧 crop、undo、工程重开、导出消费同一 crop、对象规格未变 | S–M | 已交付 v0.9.30（tag `v0.9.30` / 构建 671；`ab824557`；[v0.9.30 实施记录](ROADMAP-0.9.30-PLAN.md#10-实际记录)） |
| I-02 | 外部格式降级可知 | PSD/ORA 实际警告到 UI/工具映射 | 先查现有 downgraded/skipped/flattened 是否真实展示 | 16→8/展平/跳过/对象不可编辑如实显示，导出成功不等于完整保留 | S–M | 已交付 v0.9.32（tag `v0.9.32` / 构建 673；`06441be6`；[v0.9.32 实施记录](ROADMAP-0.9.32-PLAN.md#161-实施记录2026-12-17)） |
| I-03 | 对象重编辑可信 | 最小工程保持性矩阵 | 裁切/变换/重开后再编辑；四层证据；不把有意烘焙都报 bug | 合成像素/文字形状规格/蒙版/重编辑/工程往返 | M | 已发版（v0.9.34，tag `v0.9.34` → `2bcf5c09` / 构建 675；[规划稿](ROADMAP-0.9.34-PLAN.md) §14/§14.2） |
| I-04 | 大图提示可信 | 位深/多层峰值与估算误差记录 | 不改 250MP 护栏前提；区分整幅合成缓存与扫描 buffer | 8/16bit、单/多层实测与估算误差、拒绝边界 | M | 已发版 v0.9.35（[规划稿](ROADMAP-0.9.35-PLAN.md) §15/§15.3；tag `v0.9.35` → `807ce9ea` / 构建 676） |
| I-05 | 批处理失败可补跑 | manifest 与回读差异清单 | 复核既有批量 Store；原文件不变、取消仅清本次 ID | 坏文件/同名/取消/元数据删除回读生效、失败项局部补跑 | M | 已发布 v0.9.33（`77241814`；ImageBatchEditStore；EXIF manifest 不重复；[规划稿](ROADMAP-0.9.33-PLAN.md) §14；image-batch-retry 20/20；未发版） |
| I-07 | `.desimage` 工程可预检并收集链接源后交付 | 工程级 audit + linked source collect 新包 + 缺失/changed/越限保护 | 复用 `LayerSourceCore.status`/project manifest/PNG 嵌入限制；不改源工程 | 缺失层/缺源/changed/未确认/越限阻断；collect 读回像素/变换/蒙版/裁切和哈希；E2E `image-project-collect` | M | 已发布 v0.9.36（tag `v0.9.36` → `52fe5d28` / 构建 677）（[规划稿](ROADMAP-0.9.36-PLAN.md)） |
| I-08 | 保存 `.desimage` 失败/崩溃不毁旧工程且可回到上一版 | `ImageProjectSaveCore` + 临时包写入→独立回读→备份→原子换入 + recover | 承接 I-07 audit/collect；保留最近 1 份 `.bak`；恢复需显式 confirm，损坏目标保留 `.corrupt-*`；拒绝符号链接目标 | 旧树备份/新树无陈旧文件；坏目标/中断态恢复；失败旧目标不变；E2E `image-project-save` | M | 已发版 v0.9.37（tag `v0.9.37` → `bf2ce175` / 构建 678；[规划稿](ROADMAP-0.9.37-PLAN.md) §8/§15） |
| I-09 | 连续保存后仍能回到更早的 `.desimage` 版本 | `ImageProjectBackupHistoryCore` + 3 代历史轮换/列表/指定恢复 | 承接 I-08；隐藏 `.<name>.history` 同父目录，保留固定 `.bak` 与旧 recover 语义；指定恢复需 confirm 且失败回滚 | 4 次保存轮换/列表有效性与损坏/指定恢复/回滚/旧 `.bak` 兼容；E2E `image-project-history` | M | 已发版 v0.9.38（tag `v0.9.38` → `ef6a0519` / 构建 679；[规划稿](ROADMAP-0.9.38-PLAN.md) §7/§14/§15） |
| I-10 | ImagePro 备份历史可清理无效、删除单条并另存旧版本 | `ImageProjectBackupHistoryCore` 扩展 + delete/clearInvalid/export 服务 + Audit Sheet 操作 | 承接 I-08/I-09；只动 `.<name>.history`；confirm/临时复制校验/不碰 `.bak` | 删除单条/清无效/另存副本、output-exists/invalid-output、当前与 `.bak` 不变；E2E `image-project-history-manage` | S–M | 已发版 v0.9.39（tag `v0.9.39` → `8313cfb7` / 构建 680；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.39-PLAN.md) §7） |
| I-12 | ImagePro 图像工程链接源批量重链与变化接受 | `ImageSourceRelinkCore/Service` + 文件夹扫描/同名+尺寸+哈希分类 + 预览/变化确认 + 一次应用一步 undo | 承接 I-07 审计与单层 smart；仅 linked/missing 且无文字/形状规格；不改嵌入/源文件 | matched/changed/ambiguous/missing/invalid/acceptChanged/尺寸不符/候选变化/撤销/源哈希不变；E2E `image-source-relink` | M | 已交付（v0.9.41 已发版：提交 `2257ef1a`，[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §15） |
| I-13 | `.desimage` 工程可只读预览孤儿文件并另存整理副本 | `ImageProjectCompactCore/Service/Sheet` + expected/孤儿统计 + 仅复制 manifest/被引用层与蒙版 + exact 校验/原子输出 | 承接 I-07/I-08/I-09/ImageProjectPackageService；源包只读，缺失/symlink 拒绝；overwrite 需显式且失败回滚；不删源文件 | 孤儿/缺失/已 compact、exact 新包可打开/层像素一致、源 bytes/mtime 不变、输出冲突/overwrite/symlink/坏包；E2E `image-project-compact` | M | 已实现（v0.9.42 已发版） |
| I-11 | 四类图像预设可统一打包迁移/分享，导入前预览冲突与无效条目 | `ImagePresetPackCore/Service` + `desire-image-presets/1` 包 + 四类校验/冲突策略 rename/skip/replace + Preset Library Sheet/桥 | 复用四类预设模型/Store 与 `ImageAdjustParams.clamped`/`ImageTextPresetCore`/`ImageBrushPresetCore`；不含图片/图层/路径/文本；replace 需 confirm 且保留 ID；大小/条数上限 | schema/大小/上限/无效原因/冲突三策略/brush 保留名/原子导出/packHash 变化/不碰文档；E2E `image-preset-pack` | M–L | 已发版 v0.9.40（tag `v0.9.40` → `310bcc46` / 构建 681；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.40-PLAN.md) §7/§14） |
| I-06 | RAW/CMYK/PatchMatch/超大图分块 | 独立 spike 与格式/性能出口 | 真实样本、工作色彩/ICC/显示/导出契约、质量/遮罩/耗时 | 每项单独通过才规划，不共用“裁边”预算 | L | 暂缓（独立 spike） |
| I-14 | 自定义图像模板可保存/应用并打包迁移 | `ImageTemplateCore/Store/Service/Sheet` + 自定义尺寸/背景可选/文字形状调整起始层（≤12）+ `desire-image-templates/1` 导出/冲突预览/应用 + 新文档入口 + 桥/快照 | 承接 `ImageEditorTemplate`/`ImageEditorDocument` 层 API/`LargeImageGuard`/I-11 预设包模式；模板不含位图/路径/外链；包 ≤1MB/50 项 | 模板/层校验/包 roundtrip/冲突三策略/rename/replace 确认/大图护栏/坏包零写/新文档层回读；E2E `image-template-library` | M–L | 已交付（v0.9.43 已发版，tag `v0.9.43` → `1764c0c5` / 构建 684） |
| I-15 | 批量 EXIF 清理失败项可安全补跑并保留 v2 manifest | `ImageBatchEXIFRetryCore/Service` + v1/v2 兼容 manifest + operation/attempts≤10/失败码 + 只重试 failures + `.bak`/原子 + 桥/快照 | 承接 `ImageBatchEXIFCore/Service/Sheet`、`ImageEXIF.writeCopy`；不改成功产物/源/旧输出；不合并批量修图 manifest | 成功旧产物 hash/mtime 不变/缺失失败码/attempt 上限/越界/Store 不改；E2E `image-batch-exif-retry` | M | 已发版 v0.9.44（§7） |
| I-16 | 崩溃草稿保留 ImagePro 图层/文字/形状/蒙版/裁切并隔离未命名草稿 | `ImageEditorDraftCore` + `ImageEditorDraft` structured IO + Session 接线/桥 status | 复用 `ImageEditorProjectManifest`/`restoreProject`；旧像素 PNG 回退；源/工程只读；不阻塞打开 | 结构化 roundtrip/损坏回退/两未命名隔离/source hash 不变/E2E `image-layered-draft` + `imagelayereddraft` 快照 | M | 已纳入 v0.9.45 规划（§7） |

### 2.7 ⑦ 办公能力（来源：[ANALYSIS-OFFICE-2026-12-16.md](ANALYSIS-OFFICE-2026-12-16.md)）

| ID | 候选/用户场景 | 第一份可评审交付 | 前置核验/依赖 | 完成证据 | 量级 | 状态/建议阶段 |
|---|---|---|---|---|---|---|
| O-01 | XLSX 冻结真实显示 | 四区几何/编辑原型与降级说明 | v0.9.30；原 CellRef、隐藏/合并、排序过滤、20k 虚拟化；原型失败整项顺延 | 固定 rect 稳定、主体位移、命中写回原格、跨界合并只读、超视口降级不改文件 | M | 已交付 v0.9.30（tag `v0.9.30` / 构建 671；`a3fb2229`；[v0.9.30 实施记录](ROADMAP-0.9.30-PLAN.md#10-实际记录)） |
| O-02 | 公式缓存/重算状态诚实 | 缓存/公式/外部重算说明差异稿 | 复核现有公式缓存与 fullCalcOnLoad；不伪造新计算值 | 旧缓存值可见且明确待外部重算，不改原公式/样式 | S–M | 已交付 v0.9.31（tag `v0.9.31` / 构建 672；`cd4c0e90`；[v0.9.31 实施记录](ROADMAP-0.9.31-PLAN.md#101-实施记录2026-12-16)） |
| O-03 | DOCX/PPTX 编辑与源文件版本冲突 | 保存前源版本核查与冲突拒绝/另存 | 先查 mtime/size/hash/原始 XML 现有字段；不按相同文本猜目标 | 外部替换/mtime 相同不同内容/坏 zip 拒绝或重载；未改部件保持 + 独立回读 | M | 已交付 v0.9.32（tag `v0.9.32` / 构建 673；`559236af`；[v0.9.32 实施记录](ROADMAP-0.9.32-PLAN.md#161-实施记录2026-12-17)） |
| O-04 | PDF 涂黑结果可验证 | 栅格输出与残留检查样例 | 已有安全新产物路径；输出新文件；区分内容流编辑 | 新文件可读、敏感文本/对象检查不残留、降级/可搜索性说明 | M | 已交付 v0.9.32（tag `v0.9.32` / 构建 673；`97f9a099`；[v0.9.32 实施记录](ROADMAP-0.9.32-PLAN.md#161-实施记录2026-12-17)） |
| O-05 | 办公兼容矩阵五维更新 | 读/显/改/保/降级对照表维护 | 源码 + 外部标准样本；不复制历史宣称 | OFFICE-SUPPORT 与实际行为一致、带样本/限制 | S | 候补；持续维护（触达即更新；v0.9.34 O-06 随附更新 Markdown/白板矩阵，规划中） |
| O-06 | Markdown/白板产物保持 | 长表/中文/图像最小转换语料 + 回读 | 独立打开/分页对照；区分预览与最终文件 | 长内容不丢、代码块/表格/图片/中文字体/分页可解释 | M | 已发版（v0.9.34，tag `v0.9.34` → `2bcf5c09` / 构建 675；[规划稿](ROADMAP-0.9.34-PLAN.md) §14/§14.2） |
| O-09 | 打开办公文件前知道哪些能改/会保留 | 文件级 `OfficePreflightCore`/服务/桥/Sheet：docx/pptx/xlsx 特性清单与只能读/保留说明 | 复用既有 readers/编辑边界与 OFFICE-SUPPORT 矩阵；只读、零写入；修正过期结构编辑说明 | macros/modern-comments/tracked/content-controls/charts/shared-formulas 等真值；坏包/加密/超限；源不变；E2E `office-preflight` | M | 已发布 v0.9.36（tag `v0.9.36` → `52fe5d28` / 构建 677）（[规划稿](ROADMAP-0.9.36-PLAN.md)） |
| O-10 | 打开 PDF 前知道哪些特性/动作受限或会丢内容 | `PDFPreflightCore` 只读特性/动作风险报告 + PDFKit Service + Sheet/桥 | 补齐 O-09 未覆盖 PDF；只读不返回正文/表单值；附件不确定返回 nil；动作矩阵对齐既有 refusal 且不改执行 | 普通/加密/锁定/签名/无文本/附件计数真值；源不变；E2E `pdf-preflight`；回归 `pdf-*` | M | 已发版 v0.9.37（tag `v0.9.37` → `bf2ce175` / 构建 678；[规划稿](ROADMAP-0.9.37-PLAN.md) §9/§15） |
| O-11 | DOCX 修订/批注、PPTX 裁剪/删批注也能识别外部修改并保护源文件 | `DocxRevisionPanel`/`PPTXCropSheet`/`PresentationViewerView` 接入 `OfficeSourceSnapshot` + 冲突 Sheet/另存副本 | 承接 O-03；不改补丁/裁剪核心；冲突不写、不覆盖有效 `.bak`；复制基于打开快照 | 三入口冲突重载/另存/取消、桥 stale expectedSha 拒绝、源与 `.bak` 不变；E2E `office-conflict-coverage`；回归 office 编辑 | M | 已发版 v0.9.38（tag `v0.9.38` → `ef6a0519` / 构建 679；[规划稿](ROADMAP-0.9.38-PLAN.md) §8/§14/§15） |
| O-12 | 办公文档连续保存后可回到更早版本 | `OfficeBackupHistoryCore/Service` + `.bak` 轮换进 `.<name>.history`（3 份）+ 列表/确认恢复 + 查看器入口 | 承接所有 `.docx/.pptx/.xlsx` 原位写入点；不改补丁器/ZIP 语义；失败 rollback | 多次保存轮换、`.bak` 始终上一版、恢复保留当前为 `.bak`、损坏条目标 invalid、失败回滚；E2E `office-backup-history` | M–L | 已发版 v0.9.39（tag `v0.9.39` → `8313cfb7` / 构建 680；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.39-PLAN.md) §8） |
| O-14 | 办公文档属性可预览并另存脱敏副本 | `OfficeMetadataCore/Service` + docProps core/app/custom 解析/清理 + 同扩展名新文件 ZIP 重打包+`unzip -t`/回读；保留正文/批注/修订/宏 | 承接 O-09 预检/O-12 历史；仅 `.docx/.pptx/.xlsx`；不原地；不宣称清正文/批注或保留签名 | 字段/custom 名/哨兵不泄漏/保留 title/源与 `.bak` 不变/输出冲突/坏 XML/坏包/宏 warning；E2E `office-metadata-sanitize` | M | 已交付（v0.9.41 已发版：提交 `672fc612`，[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §15） |
| O-15 | Office 文档可生成去批注/修订/宏清理副本并明确不支持边界 | `OfficeCleanupCore/Service/Sheet` + DOCX 批注/修订 accept/reject/宏清理、PPTX 旧式批注/宏、XLSX 宏；新文件/回读校验 | 承接 O-12/O-13/O-14/DocxRevisionCore/PPTXCommentPatcher；仅副本不改源；现代 threaded 拒绝、不支持的选项明确报错、复杂修订跳过计数+warning、签名失效警告 | 预览计数/能力、DOCX 清批注/简单修订/宏/保留正文与未改部件、PPTX 旧式/现代边界、XLSX 宏、输出守卫/回滚/源不变；E2E `office-cleanup-copy` | M–L | 已实现（v0.9.42 已发版） |
| O-13 | 办公备份历史可删除单条/清无效，并把有效历史版本另存新文件 | `OfficeBackupHistoryCore/Service` 扩展 + delete/clearInvalid/export + History Sheet 按钮/确认 + 桥 | 承接 O-12 历史目录/`unzip -t`/恢复；仅 `.docx/.pptx/.xlsx`；不碰目标/`.bak`/历史；导出新文件同扩展默认不覆盖、临时复制校验原子换入 | 路径真值/无效条目清理/导出字节校验/目标与 `.bak` 不变/output-exists/overwrite/现有 restore；E2E `office-backup-history-manage` | M | 已发版 v0.9.40（tag `v0.9.40` → `310bcc46` / 构建 681；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.40-PLAN.md) §8/§14） |
| O-07 | 50k 只读流式/公式引擎/自由白板 | 三个独立 spike 的报告 | 用户样本、数据模型、性能出口分别论证 | 单主题有意义结果与回退，不捆绑一大表升级 | L | 暂缓（独立评估） |
| O-08 | Markdown/白板 PDF 按块分页并可解释 fallback | `PrintPaginationCore` + Markdown 块边界切片 + 白板卡片 rects（可裁剪）+ `pagination`/warning 字段 | 0-day 验证 `WKPDFConfiguration.rect` 与 DOM 坐标；不可信/超限退回几何切片并显式告警；不改 PDF 栅格/文本可搜索边界 | 原子规划真值（小单元/超大拆分/乱序/零负/超限）+ PDFKit 页文本块边界/页数/fallback E2E `office-pagination`；回归 markdown/pdf/office | M–L | 已发版 v0.9.35（[规划稿](ROADMAP-0.9.35-PLAN.md) §15/§15.3；tag `v0.9.35` → `807ce9ea` / 构建 676） |
| O-16 | PDF 文档可生成去属性/批注/附件清理副本并回读验证 | `PDFCleanupCore/Service/Sheet` + 只读预览计数（无值/正文/附件名）+ 新 `.pdf` 清理元数据/非 Widget 批注/附件/可选表单与大纲 + raw sentinel+重开校验 + 桥/快照 | 承接 O-10 `PDFPreflight`/PDF 输出守卫/`PDFRedactionVerifier`；不原地改源、不处理加锁/加密、不修签名；0-day 验证 PDFKit/CGPDF 可靠清 XMP/附件/保留文本，否则整项顺延 | 预览零写/默认与组合选项/raw 哨兵不含/页面文本保持/输出冲突覆盖恢复/源 hash+mtime 不变/加密拒绝/scan-limited；E2E `pdf-cleanup` | M–L | 已交付（v0.9.43 已发版，tag `v0.9.43` → `1764c0c5` / 构建 684）（0-day Go/No-Go；备选 Office 清理补全留候补） |
| O-17 | Office 清理覆盖全故事区并安全清理 PPTX 现代批注 | 扩展 `OfficeCleanupCore/Service` + DOCX 全故事区（document/header/footer/footnote/endnote）批注/修订 + PPTX `removeModernComments` opt-in 清理 + 回读校验 + 桥/快照 | 承接 O-15/O-16、`DocxRevisionCore`；默认仍拒 modern、复杂修订保留、源不变；未知结构 fail-closed | stories 计数/ cleanup/rels/Types/现代 part 清理与 opt-in/旧默认兼容/坏包；E2E `office-full-cleanup` | M–L | 已发版 v0.9.44（§8） |
| O-18 | PDF 工作台插入/追加另一份 PDF 页面并可撤销 | `PDFPageInsertCore/Service` + `PDFWorkbenchModel.insertPages/undo` + 页菜单/Sheet + `/pdf/pages|insert|undo` | 复用 `PageRangeParser`/工作台 undo/PDFKit；不改静态 merge/extract/批处理；加密/锁定/同源/越界拒绝 | 页范围/位置/上限/页序回读/undo/保存/E2E `pdf-insert-pages` + `pdfpageinsert` 快照 | M | 已纳入 v0.9.45 规划（§8） |

### 2.8 ⑧ 运营能力（Operations / Promotion；候选前缀 P；来源：[OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md](OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md)、[OPERATIONS-SYSTEM-PLAN.md](OPERATIONS-SYSTEM-PLAN.md)、[OPERATIONS-MERGE-NOTES.md](OPERATIONS-MERGE-NOTES.md)）

> 已有基础（2026-12-16/17 已合入 main）：PromotionStore/PromotionView 台账与运营页；账号统一管理/接入引导；账号专用会话隔离与只读身份观测；DPP ops 契约与编辑器准备/三平台预演；OPS-2/3 发布闭环（Discourse 会话连接器/不可变审批/回执核验/unknown 只读恢复/撤销围栏）与 Agent 工具链；定向 `promotion-sessions` 33/33、`promotion-publication` 40/40、`promotion-agent` E98 32/32、`promotion-identity` 25/25、`promotion-accounts` 32/32、`promotion-setup` 24/24、`promotion-receipt-revocation` 18/18、`promotion-platform-editors` 40/40。
> 证据口径与红线：按 L0–L5 分层，夹具/L2 通过不等于真实平台 L3/L4；`OPERATIONS-VALIDATION-MATRIX.json` 中四平台真实登录/公开动作/长期指标均 `not_run`。真实公开发布/回复必须人工审批或用户明确授权且可核验；禁止刷量/批量私信/虚假互动/绕过平台限制；账号隔离不回落 Default；不新增同步域（运营台账复用既有 promotion 域，跨设备字段先核服务端白名单）。

| ID | 候选/用户场景 | 第一份可评审交付 | 前置核验/依赖 | 完成证据 | 量级 | 状态/建议阶段 |
|---|---|---|---|---|---|---|
| P-01 | 四平台账号身份与只读能力可预演（V2） | 掘金/知乎/V2EX/Discourse 的 DPP ops 能力包、stableID/只读 me 核验、规则版本与分平台 L3 清单 | 复用 OPS-4 身份观测、账号管理与三平台编辑器预演；真实测试账号仅在用户明确授权时使用；平台规则/API 先复核 | 每平台分别记录 L0–L3、错号/登出/审核/上传/规则变更边界；不以 L2 夹具顶替 L3 | L | 候补；按平台逐项取项（先 Discourse） |
| P-02 | 可证明发布闭环与回执恢复（V3） | 不可变审批票据、attempt/receipt、平台对象 ID/作者/内容/状态核验、unknown 只读核对与撤销围栏 | 复用 OPS-2/3 publication store/连接器/Jobs 副作用账本；真实 L4 仅限用户明确授权的测试账号与公开动作；超时绝不盲重发 | 模拟失败注入+回执一致/不一致/中断恢复；解绑/停用后的延迟响应不升级 verified 不误标草稿；真实 L4 单独登记 | L | 候补（基础/夹具已有；真实 L4 待授权） |
| P-03 | 互动/提及与回复台形成可核查闭环（V4） | thread 级回复/提及采集、上下文与已有回复判断、人工升级、指标来源/观测窗口/回访报告 | 复用 MentionRadar/ReplyDesk/ReplyHelper/PromotionReport；回复仍需审批；不把关键词命中变自动回复、不虚假互动 | 真实线程与公开回复回执（L4）/指标带 observedAt/window/source/unknown；实验结论区分观察与因果 | L | 已发版 v0.9.35（先做互动上下文/回复证据；指标 provenance 留 P-07 后续；[规划稿](ROADMAP-0.9.35-PLAN.md) §15/§15.3；tag `v0.9.35` → `807ce9ea` / 构建 676） |
| P-04 | 多账号调度、配额与团队审计（V5） | 账号队列、频率预算/冷却、单账号写租约、审计/角色/删除与跨设备边界 | 先完成 P-01/P-02；复用现有 promotion/设备本地绑定；不把账号 Cookie/绑定同步到云端 | 并发/取消/吊销/跨设备边界与证据；团队权限与审计不越过既有同步域约束 | L | 暂缓（门槛：P-01/P-02 真实证据） |
| P-05 | 运营证据与规则包登记持续维护 | 维护 `OPERATIONS-VALIDATION-MATRIX.json`、L0–L5 登记、平台改版/规则包变更回归清单 | 随任意平台适配/发布动作改动更新；不把历史夹具通过当永久绿灯 | 每项能力有 platform/origin/adapterVersion/level/date/检查命令/产物引用；平台改版降级待复核 | S–M | 随改动随交/持续维护 |
| P-06 | 发前知道渠道/素材/来源哪里不就绪 | `PromotionContentReadinessCore` 结构化诊断 + 渠道/素材/evidenceRefs 预检 + Prepare UI/桥/工具门禁 | 复用并收敛 `PromotionPreflight`；素材 manifest 可读（B-07）；blocker 阻止 Prepare，warning 仅提示；零网络写入 | 渠道限制/素材/证据真值 harness + 桥/工具/Prepare E2E `promotion-readiness`；兼容旧 preflight 文案与旧 post JSON | M | 已发版 v0.9.35（[规划稿](ROADMAP-0.9.35-PLAN.md) §15/§15.3；tag `v0.9.35` → `807ce9ea` / 构建 676） |
| P-07 | 交互与指标数据来源/窗口可解释 | `PromotionPost.Metrics`/`MetricSnapshot` 增可选 provenance/观测窗口/来源；缺失值不冒充 0；实验报告声明样本 | 复核 `PromotionMetricsImport`/`PromotionReport`/`PromotionExperimentAnalysis`；导出/导入/同步兼容；不与 P-03 混做 | 指标源/窗口/分母/unknown 真值 + CSV 导入与报告回读 E2E；不改指标反事实因果 | M | 已发布 v0.9.36（tag `v0.9.36` → `52fe5d28` / 构建 677） P0 旗舰（`MetricProvenanceCore` + Optional provenance/window + 覆盖率/实验可比性 + CSV/桥/报告；E2E `promotion-metrics-provenance`；[规划稿](ROADMAP-0.9.36-PLAN.md)） |
| P-08 | 竞品页每次变化可回看且不被下次检查覆盖 | `CompetitorHistoryCore` + 本机 history JSON（`lastSnapshot` 外独立）+ 时间线 Sheet/桥 | 承接 v0.9.36 §12.3；每源 40 条/摘录 6KB；本地不同步、不加 source 字段；URL 变更重置 baseline | baseline/unchanged/changed/legacy 真值、截断/上限/损坏回退；E2E `promotion-competitor-history` | M | 已发版 v0.9.37（tag `v0.9.37` → `bf2ce175` / 构建 678；[规划稿](ROADMAP-0.9.37-PLAN.md) §2/§15） |
| P-09 | 上周周报可复现、带哈希交付且不会被后来数据改变 | `PromotionReportArchiveCore` + 不可变快照 JSON + `report.md`/`report.json`/`manifest.json` 导出包 + 列表/详情入口 | 承接 P-07；快照本地不进同步；Markdown 2MB/JSON 5MB 上限；导出先临时再校验/改名、不覆盖 | 冻结后数据变更快照不变；导出包字节/哈希回读一致；损坏跳过/错误码；E2E `promotion-report-snapshot` | M–L | 已发版 v0.9.37（tag `v0.9.37` → `bf2ce175` / 构建 678；[规划稿](ROADMAP-0.9.37-PLAN.md) §1/§15，P0 旗舰） |
| P-10 | 周报交付包拷走后能独立核验未被改/缺且报告一致 | `PromotionReportPackVerifyCore/Service` + 只读 pack 核验（manifest schema/字节/SHA/快照/md 一致）+ Verify Sheet/桥 | 承接 P-09 `promotion-report-pack/1`；只读不修复；额外文件仅 warning；不重做冻结/导出 | 合法/缺文件/改字节/坏 schema/快照拼接/md 分叉/symlink/额外文件 + 只读不变；E2E `promotion-report-pack-verify` | M | 已发版 v0.9.38（tag `v0.9.38` → `ef6a0519` / 构建 679；[规划稿](ROADMAP-0.9.38-PLAN.md) §1/§14/§15） |
| P-11 | 账号身份核验历史可回看、变更可审计且不授权 | `PromotionIdentityHistoryCore/Store` + 本地身份时间线（元数据白名单）+ changeKind 分类 + 历史 Sheet/桥 | 承接 OPS-4 verify；只显式 verify 记录、20/200 上限、dedupe、删账号清理；不存 cookie/HTML/密钥 | classify/dedupe/prune/损坏回退、binding/mismatch/stableID 变更、清理/重启持久化；E2E `operations-identity-history` | M（P0 旗舰） | 已发版 v0.9.39（tag `v0.9.39` → `8313cfb7` / 构建 680；规划稿 §14/§15）（[规划稿](ROADMAP-0.9.39-PLAN.md) §1） |
| P-13 | 运营账号发布节奏护栏与每日/每周配额 | `PromotionCadenceCore/Store/Service` + 账号级本机策略（24h/7d/最小间隔）+ `create`/`approveAndSubmit` 双闸门 + preview/set/clear/reset + Sheet/桥 | 承接 OPS-2/3 发布账本；本地不进同步域；仅本地护栏不冒充平台限额；未配置不限制；损坏 fail-closed；不改发布/审批主链 | 状态计数/滚动窗口/nextAllowed/双闸门/旧 journal fallback/取消/损坏 reset/零 POST；E2E `promotion-cadence` | M–L | 已交付（v0.9.41 已发版：提交 `32faf1cf`，[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §15） |
| P-14 | 运营发布尝试可导出脱敏审计包并独立核验 | `PromotionPublicationAuditCore/Service/Sheet` + `promotion-publication-audit/1` + manifest/entriesSHA + 只读 verify + 桥/快照 | 承接 OPS-2/3/P-13/发布 journal；只从已持久化 attempts 导出；不含 title/body/cookie/header/key/未清洗 URL；不改 attempts/journal/发布链 | 过滤/排序/状态汇总/脱敏哨兵/包 manifest/hash/篡改/缺文件/forbidden key/extra warning/output-exists/零写；E2E `promotion-publication-audit` | M–L | 已实现（v0.9.42 已发版，P0 旗舰） |
| P-12 | 发版/战役前能体检运营日历冲突并批量改期避让 | `PromotionCalendarConflictsCore/Service` + 8 类冲突/到期规则 + 改期建议预览/确认应用 + Sheet/桥 | 承接 PromotionCalendar/Runbook/PromotionStore；只改草稿 `plannedFor/updatedAt`，不改状态/不发布；应用全量校验，三语/AX/快照 | 规则真值/排序截断/建议避让+no-slot/冲突剩余整批拒绝/confirm/持久化；E2E `promotion-calendar-conflicts` | M–L | 已发版 v0.9.40（P0 旗舰；tag `v0.9.40` → `310bcc46` / 构建 681；规划稿 §14/§15；[规划稿](ROADMAP-0.9.40-PLAN.md) §1/§14） |
| P-15 | 运营帖文案修订历史与安全恢复 | `PromotionPostRevisionCore/Store/Service/Sheet` + 本地非同步编辑字段快照（10/帖、200 全局、256KB）+ diff 预览 + 仅 idea/draft 确认恢复 + 桥/快照 | 承接 P-14/P-11 历史模式/`PromotionPost`；恢复只改 title/body/plannedFor/variantLabel/evidenceRefs；不改 status/URL/publishedAt/metrics/attempts/journal；删帖清历史 | 去重/prune/坏历史/已发布只读/confirm/恢复字段白名单/前缀状态零变/删除清理/持久化；E2E `promotion-post-revisions` | M–L | 已交付（v0.9.43 已发版，tag `v0.9.43` → `1764c0c5` / 构建 684）（P0 旗舰） |
| P-16 | 运营回复模板可自定义、变量预演并保留版本回滚 | `PromotionReplyTemplateCore/Store/Service/Sheet` + 本地模板（kind/channel/body/占位符）+ 渲染预演 + 5 版/200 历史 diff/确认恢复 + 回复台只填不发 + 桥/快照 | 承接 `PromotionReplyDesk`/`PromotionReplySheet`/`PromotionInteraction`；不改 `PromotionReplyHelper` 只填不发/账号隔离/审批；模板不自动发送 | 校验/渲染截断/未知占位符/重名/历史 prune/恢复回滚/坏 JSON/回复草稿不变；E2E `promotion-reply-templates` | M–L | 已发版 v0.9.44（§1 P0 旗舰） |
| P-17 | 运营业务台账本地导出/导入恢复包（只含九类台账，剥离设备本地/密钥） | `PromotionBusinessPackCore/Service/Sheet` + `promotion-business-pack/1` JSON + `/promotion/business/export|import/preview|apply` | 复用 `PromotionStore` 九类台账/通用备份边界；排除 sessions/identity/cadence/修订/模板/发布尝试/墓碑/竞品历史；add-only 导入 unbound | 九类 roundtrip/禁键/caps/stale/零会话绑定/E2E `promotion-business-pack` + `promotionbusinesspack` 快照 | M | 已纳入 v0.9.45 规划（§1 P0 旗舰） |

### 2.9 v0.9.45 审计发现未取候选（2026-12-20 审计；后续迭代逐步完善，不与 v0.9.45 混排）

| 建议ID | 主题 | 候选 | 关键证据/方向 | 状态 |
|---|---|---|---|---|
| B-17 | ① | Reader 视图内查找与打印 | `FindBar`/打印仍作用于隐藏原页；`ReaderController` 无 find | 已发版（v0.9.46；§2） |
| B-18 | ① | 书签健康重定向预览/批量更新/撤销 | `BookmarkLinkChecker` 已检出 redirect，Health Sheet 仅 manual | 已纳入 v0.9.48 规划（§1） |
| A-17 | ② | 月度用量/成本报告与本地导出核验 | `UsageStats`/`CostBudget` 已按月/模型派生，Stats 无月报导出 | 已实现（v0.9.47 已发版；§2） |
| A-18 | ② | 会话 fork 谱系/分支导航 | `forkConversation` 只复制消息/标题，`Conversation` 无 forkOrigin | 已发版（v0.9.46；§3） |
| F-17 | ③ | DPP 生效声明来源/优先级检查器 | Adapter 选择按名称 `.min`，merge 无来源/遮盖记录 | 已实现（v0.9.47 已发版；§3；兼 ⑪ DPP 盘点） |
| F-18 | ③ | DPP Action 参数契约审批前预检 | Approval 在 `pageAction` 参数校验前发生；Studio validate 无 params | 已发版（v0.9.46；§4） |
| W-18 | ④ | 触发决策日志与 webhook 202 runId 关联 | `TaskTriggerCenter`/`WebhookTriggerServer` 仅最新原因；202 仅 workflowID | 已发版（v0.9.46；§5） |
| V-18 | ⑤ | 时间线 In/Out 点与范围导出 | 导出引擎接受 range，但 Project 无范围/UI/retry 字段 | 已发版（v0.9.46；§1 P0 旗舰） |
| V-19 | ⑤ | 工程内自定义调色 Look 预设库 | `ColorPreset` 固定枚举，无 Project look 集合 | 已实现（v0.9.47 已发版；§5） |
| I-17 | ⑥ | `.desimage` 帧序列/逐帧延时往返 | 帧字段只在内存，重开项目清空并禁用帧编辑器 | 已发版（v0.9.46；§6） |
| I-18 | ⑥ | ImagePro 单图导出水印与预览 | `ImageWatermarkRenderer` 仅 Agent 工具；导出 UI/桥无 watermark 参数 | 已实现（v0.9.47 已发版；§6） |
| O-19 | ⑦ | XLSX 工作表新增/复制/重命名/删除/重排 | Sheet tabs 只切换；reader/writer 假设 sheetN 序号；需关系解析前置 | 已纳入 v0.9.48 规划（§7 P0 旗舰） |
| O-20 | ⑦ | PPTX 插入文字页 | 仅 Insert Image Slide；`PPTXSlideStructureCore.inserting` 可复用但需禁隐藏继承 | 已实现（v0.9.47 已发版；§7） |
| O-21 | ⑦ | CSV/TSV 保存保留分隔符/编码/BOM/换行 | 读取 sniff 但保存固定逗号/UTF-8 LF；S 级数据保持 | 已发版（v0.9.46；§7） |
| P-18 | ⑧ | 实验决策证据快照与本地决策历史 | `PromotionExperiment.Report` 即时重算；decision 只存最新值 | 已实现（v0.9.47 已发版；§8） |
| P-19 | ⑧ | Runbook 自定义步骤/备注/手动完成记录 | Step 已有 note/doneAt 但只固定模板生成/无编辑/桥 | 已发版（v0.9.46；§8） |

### 2.10 v0.9.46 规划取项与后续（2026-12-21）

> 规划稿 [ROADMAP-0.9.46-PLAN.md](ROADMAP-0.9.46-PLAN.md)（仅规划文档，未实施、未推送、未发版）；基线 `main` / `d42bac84`（v0.9.45 已发版 + 未发版先行专项 VideoPro 专业化首批+第二批 `f90ac1b9`/`18a49bd2`/`ea86a29d` 与 APIDebug 优化专项 `bbd98c13`）。八主题八项：**V-18** 时间线 In/Out 点与范围导出（⑤ P0 旗舰）、**B-17** Reader 视图内查找与打印一致（①）、**A-18** 会话 fork 谱系与分支导航（②）、**F-18** DPP Action 参数契约审批前预检（③；兼作 ⑪ DPP 盘点项，不改协议/schema/适配器优先级）、**W-18** 触发决策日志与 webhook runId 关联（④）、**I-17** `.desimage` 帧序列/逐帧延时往返（⑥）、**O-21** CSV/TSV 保存保留原始方言（⑦）、**P-19** Runbook 自定义步骤/备注/手动完成记录（⑧）。可选轨道：⑪ 由 F-18 承担；⑫ Website 无改版；⑬ desire-tools 无 Rust 改动。未取候选 B-18/A-17/F-17/V-19/I-18/O-19/O-20/P-18 与本页 §2.9 保留；先行专项剩余路线（APIDebug SSE 解析/多请求标签页/草稿保护/响应另存/WebSocket 扩展；VideoPro 实时效果帧管线/纵向虚拟化/锚点缩放/工作区记忆/专业工具事务/导出可靠性）保留后续迭代，不因本版未选而丢弃。

### 2.11 v0.9.47 规划取项与后续（2026-12-21）

> 正式规划稿 [ROADMAP-0.9.47-PLAN.md](ROADMAP-0.9.47-PLAN.md)（**已发版**，2026-12-22，tag `v0.9.47` → `caa8dc4d` / 构建 688，分支 `feat/v0.9.47` 已合回 main，基线 `main` `29620c30`，提交 `7e67b60b`…`caa8dc4d`）。八主题八项 + 贯穿 ⑩：**B-21** `desire` CLI（① P0 旗舰，原生 Swift + LaunchServices 离线命令 + 显式 opt-in 本机 Unix socket/token 控制面 + 随 app 打进 `Contents/Helpers` 并纳入签名/校验）、**A-17** 月度用量/成本报告与本地导出核验（②）、**F-17** DPP 生效声明来源/优先级检查器（③；兼 ⑪ DPP 盘点，不改协议/优先级）、**W-19** 任务/工作流配置迁移包（④，新增候补，已补 §2.4 行）、**V-19** 工程内自定义调色 Look 预设库（⑤）、**I-18** 单图导出水印与实时预览（⑥）、**O-20** PPTX 插入文字页（⑦）、**P-18** 实验决策证据快照与本地决策历史（⑧）、**U-01** Sheet/弹窗统一视觉体系（贯穿 ⑩：Notice/EmptyState + 静态巡检基线 + 12 个现有 Sheet 迁移 + 6 个新 Sheet 接入）。可选轨道：⑪ 由 F-17 承担；⑫ Website 无改版；⑬ desire-tools 本版无 Rust 改动。未取候选 B-18/O-19、U-01 后续旧 Sheet 批次与各项后续路线保留 §2.9/§3 及规划稿 §15.2；分析/候补文档仅作取项辅助，后续迭代逐步完善不丢弃。

| 建议ID | 主题 | 候选 | 关键证据/方向 | 状态 |
|---|---|---|---|---|
| B-21 | ① 浏览器基础 | `desire` 浏览器 CLI | 当前无面向用户的 `desire` 命令：已有 `--automation` 127.0.0.1:8799 JSON 桥、`--mcp-server` 8798 MCP、内嵌 `desire-tools` sidecar 与服务端 `desire-admin`。原生 Swift CLI + LaunchServices 无桥命令（`open/search/internal/status`），控制命令走显式 opt-in 本地 token/Unix socket（不静默无令牌开 `--automation`），统一 `--json`、退出码、`install-cli`；打包进 app 并纳入签名/资产校验；不加新 Agent 工具名/同步域/Rust 命令 | 已实现（v0.9.47 已发版；§1） |
| U-01 | 贯穿 ⑩ 可发现性 | 弹窗/Sheet 统一视觉体系与分批迁移 | 266 处 `.sheet`、174 个 `*Sheet` 文件（167 个未用 Scaffold）；已落地共享 `DesireSheetScaffold`/`DesireSectionCard` 并迁移 6 弹窗 + WebApps 管理器/Manifest 更新。本版补 `DesireSheetNotice`/`DesireSheetEmptyState`、`check-sheet-scaffold.py` 基线巡检、12 个现有高流量 Sheet 迁移与 6 个新 Sheet 接入；保持功能/桥/快照/AX/三语不变 | 已实现并迁移 12 Sheet（v0.9.47 已发版；§9） |

### 2.12 v0.9.48 规划取项与后续（2026-12-22）

> 正式规划稿 [ROADMAP-0.9.48-PLAN.md](ROADMAP-0.9.48-PLAN.md)（**已发版**，2026-12-22，tag `v0.9.48` → `42cc1276` / 构建 689；§16/§16.1/§17）。八主题八项《找得回 · 理得清 · 带得走》：**B-18** 书签健康重定向预览/批量安全更新与一步撤销（①）、**A-19** Agent 会话输入草稿与排队消息完整跨重启恢复（② 新增候补）、**F-19** DPP 适配器更新预检与安全安装（③ 新增候补，兼 ⑪ DPP 盘点）、**W-20** 定时工作流非敏感输入配置与运行前预检（④ 新增候补）、**V-20** 工程自定义调色 Look 跨工程迁移包（⑤ 新增候补）、**I-19** ImagePro 批量水印作业与参数预设（⑥ 新增候补）、**O-19** XLSX 工作表结构管理（⑦ P0 旗舰）、**P-20** 运营日历 ICS 导出（⑧ 新增候补）。可选轨道：⑪ 由 F-19 承担；⑫ Website 无改版；⑬ desire-tools 无 Rust 改动。未取候补与后续路线保留 §2.9/§3/§14.2 不丢弃。

| 建议ID | 主题 | 候选 | 关键证据/方向 | 状态 |
|---|---|---|---|---|
| B-18 | ① 浏览器基础 | 书签健康：跨站重定向预览、批量安全更新与一步撤销 | `BookmarkLinkChecker` 已记录 `RedirectNote` 但 `BookmarkHealthSheet.swift` redirect 区仅展示；复用 `BookmarkStore.update`/去重撤销模式；planHash/confirm/stale/undo-conflict 零写 | 已发版（v0.9.48，§17） |
| A-19 | ② Agent 基础 | 会话输入草稿与排队消息完整跨重启恢复 | `AgentPanel` `drafts` 仅内存，`AgentSessionStore` 保存队列仅 `queuedMessages.map(\.text)`、恢复丢 images/attachments/quote/origin；新增 Optional `Conversation.inputDraft/queuedDraftRecords`（手写 decodeIfPresent）+ 旧文本兼容 + 草稿不进导出/搜索/预算 | 已发版（v0.9.48，§17） |
| F-19 | ③ 融合（兼 ⑪ DPP 盘点） | DPP 适配器更新预检：单次下载、签名/固定版本校验、差异/风险审查与安全安装 | `DPPAdapterUpdateChecker` 只返布尔/message；`DPPSettingsSection` 直接 `installFromURL(confirmUpdate:true)`；无安装前 diff/风险/planHash；复用 F-10 历史快照、F-11 `DPPAdapterHistoryDiffCore`、H 签名/pin 语义 | 已发版（v0.9.48，§17） |
| W-20 | ④ 自动化 | 定时工作流非敏感输入配置与运行前预检 | `ScheduledTask` 无 inputs；`scheduleWorkflow` 不传 inputs；`WorkflowScheduledRunner` 默认空导致必填输入无法定时；新增 Optional `workflowInputs/workflowInputSignature`、needs-review 阻断、Schedule Sheet、已有 `scheduleWorkflow` 工具 schema 扩展 | 已发版（v0.9.48，§17） |
| V-20 | ⑤ VideoPro | 工程自定义调色 Look 跨工程迁移包（含受管 LUT） | `ColorLook` 仅工程内，`ColorLookSheet` 无导出/导入；`ColorGrading.importLUT` 可复用；`VideoProjectPackCore` 仅整工程打包；新目录包 schema `desire-video-color-look/1` + 冲突预览/一步 undo | 已发版（v0.9.48，§17） |
| I-19 | ⑥ ImagePro | 批量水印作业与参数预设（manifest/补跑/取消/UI+Agent 同源） | `ImageBatchWatermarkCore` 仅输出目录/校验；Agent `batchWatermarkImages` 内联无 manifest/补跑；导出预设不含水印；新增 `ImageBatchWatermarkStore/ManifestCore` + 本地水印预设 + Scaffold Sheet/JobDetail | 已发版（v0.9.48，§17；JobDetail 已接线） |
| O-19 | ⑦ 办公能力 | XLSX 工作表新增/复制/重命名/删除/重排 | `SpreadsheetViewerView` 只切 tabs 且全链按 `activeSheetIndex`；Reader/Writer 按 `sheetN.xml` 假设；需 workbook/rels 稳定 SheetRef；复用 PPTX `PresentationSlideStructure` 关系解析模式与 Office 备份历史 | 已发版（v0.9.48，§17） |
| P-20 | ⑧ 运营能力 | 运营日历 ICS 导出（帖子计划 + Runbook 步骤） | `PromotionCalendar.entries` 已汇总四类条目但全仓无 ICS 生成/导出；`PromotionCalendarSection` 无入口；纯本地 RFC5545 转义/折行/UID/all-day/选项预览/原子写 | 已发版（v0.9.48，§17） |

### 2.13 v0.9.49 规划取项与后续（2026-12-22）

> 正式规划稿 [ROADMAP-0.9.49-PLAN.md](ROADMAP-0.9.49-PLAN.md)（**已发版**，2026-12-22，tag `v0.9.49` → `58f696a9` / 构建 690；基线 `main` `a781c8ab`，v0.9.48 已发版：tag `v0.9.48` → `42cc1276` / 构建 689 / 闸门回执 `31aa9d4a`）。八主题八项《管得严 · 改得顺 · 记得住》：**B-22** 书签健康巡检计划与自校验报告导出（① 新增候补，B-18 后续）、**A-20** 会话草稿与排队消息集中管理/安全丢弃（② 新增候补，A-19 后续）、**F-20** DPP 更新偏好（忽略摘要）+ 发布者信任与版本钉住管理 UI（③ P0 旗舰，新增候补，兼 ⑪ DPP 盘点，F-19 后续）、**W-21** 定时工作流完整五模式周期编辑与无损更新（④ 新增候补，W-20 后续）、**V-21** 颜色 Look 批量套用与一步撤销（⑤ 新增候补，V-20 后续）、**I-20** 批量水印预设目录包导出/导入（含图片资产、冲突预览与一步 undo；⑥ 新增候补，I-19 后续）、**O-22** XLSX 工作表隐藏/取消隐藏与可见性保护（⑦ 新增候补，O-19 后续）、**P-21** 运营日历到期提醒/免打扰/每日去重（⑧ 新增候补，P-20 后续）。可选轨道：⑪ 由 F-20 承担；⑫ Website 无改版；⑬ desire-tools 本版无 Rust 改动。未取候补与后续路线保留 §2.9/§3 及规划稿 §13.2，不因未取而丢弃。

| 建议ID | 主题 | 候选 | 关键证据/方向 | 状态 |
|---|---|---|---|---|
| B-22 | ① 浏览器基础 | 书签健康巡检计划与报告导出 | `BookmarkLinkChecker` 手动检查/结果在内存；无 schedule/report JSON/hash/覆盖保护；复用现有探测与 Health Sheet | 已发版（v0.9.49，2026-12-22；§16） |
| A-20 | ② Agent 基础 | 会话草稿与排队消息集中管理 | A-19 已持久化 `inputDraft/queuedDraftRecords` 但无跨会话视图/历史徽标；需活跃会话拒绝清除+不读 base64/附件正文 | 已发版（v0.9.49，2026-12-22；§16） |
| F-20 | ③ 融合（兼 ⑪ DPP） | DPP 更新忽略偏好 + 发布者信任/版本钉住管理 UI | TrustStore/桥/校验已存在但无 UI；更新检查无 ignore digest；不改签名/pin 拒绝语义 | 已发版（v0.9.49，2026-12-22，P0 旗舰；§16） |
| W-21 | ④ 自动化 | 定时工作流完整周期编辑与无损更新 | `Recurrence` 五模式已存在；`WorkflowScheduleSheet` 只有三 preset 且 `recurrenceKey` 将 weekly/monthly/once 降级 hourly，更新重建 task 可能清 trigger | 已发版（v0.9.49，2026-12-22；§16） |
| V-21 | ⑤ VideoPro | 颜色 Look 批量套用到多选视觉片段 | Look 单片段 apply；`effectiveSelection` 多选已存在；新增批量分类/一次 commit/一步 undo/跳过非视频 | 已发版（v0.9.49，2026-12-22；§16） |
| I-20 | ⑥ ImagePro | 批量水印预设目录包导出/导入（图片资产受管） | 水印预设仅本机 DiskStore 含绝对 imagePath；复用 I-11 pack 模式，新增目录包/schema/资产哈希/冲突/撤销 | 已发版（v0.9.49，2026-12-22；§16） |
| O-22 | ⑦ 办公能力 | XLSX 工作表隐藏/取消隐藏与可见性保护 | O-19 SheetRef 无 visibility；Reader/Viewer 全显示且默认选 ordinal；需 last-visible 保护/state 保持/Writer 不丢 | 已发版（v0.9.49，2026-12-22；§16） |
| P-21 | ⑧ 运营能力 | 运营日历到期提醒/免打扰/每日去重 | `PromotionCalendar.todayQueue` 已有但无提醒；通知基础设施已有但未接入；需本地 config/state、点击路由、去重 | 已发版（v0.9.49，2026-12-22；§16） |

### 2.14 2026-12-22 调研补充候选（v0.9.50 规划部分取项）

> **来源**：2026-12-22 对 ego lite（开源 CLI/运行时与官方文档）及国内主流跨境电商/外贸浏览器（紫鸟、跨境卫士、飞跨、站斧、稳卖/原牛卖及通用指纹浏览器）的公开资料桌面调研。只取与 Desire 主线（macOS 原生浏览器 + 内置 Agent 工作台）相合的通用做法；**不进入跨境电商防关联/多账号店铺 SaaS 赛道**，不新增同步域，不引入 Chromium 内核，不做代理/IP 资源运营、指纹伪装或店铺账号管控。候补不是交付承诺，进入版本前仍须按 §0 重新 grep/读码取证。
>
> **已核实存在、不重复立项**：`runToolChain` 单次调用多步（最多 10 步、变量、后台 job；`BrowserToolProvider+Chain.swift`）；`PageObservationCache` 快照短窗复用（TTL 8s，副作用动作/导航失效）；`getPageSnapshot` 支持 maxChars/maxElements/refresh/frame 与可见元素 `eN` ref（`BrowserToolProvider+Definitions.swift:14-21`、`dom-tools.js:324+`）；标签级接管锁与 Peek 交还/回放（`PeekCenter.swift:18-62,64+`、`PeekReplayCore.swift`）；审批、待批快照、审批策略与审批历史审计（`AgentApproval.swift:15-30`、`ApprovalPolicy.swift`、`ApprovalHistoryAuditCore`）；技能沉淀/契约/导入/历史/效果报告（`SkillDistill.swift`、`SkillContractCore.swift`、A-06/A-08/A-09/A-15）；定时任务/工作流配置历史与迁移（W-15/W-16/W-19/W-20/W-21）。不重复造第二套。

| 建议ID | 主题 | 候选 | 关键证据/方向 | 状态 |
|---|---|---|---|---|
| F-21 | ③ 融合 | Agent 任务页归属与显式交还/收尾 | `SurfaceLock` 已有标签级接管锁、`PeekCenter` 已有请求/交还/回放（`PeekCenter.swift:18-62,64+`、`PeekReplayCore.swift`），`PageObservationCache` 已在副作用/导航后失效，`AgentScheduler.tabLeases`（`AgentScheduler.swift:179-192`）只是调度租约，`WorkspaceStore`（`Features/Browsing/WorkspaceStore.swift:11+`）是用户命名窗口快照。缺口：无任务/会话级页面账本与 agent/user 归属、接管→交还显式状态、`finish({keep})` 式收尾策略。方向：复用 SurfaceLock/Peek，新增本地 Optional 任务页账本（按会话/任务 ID，手写 `decodeIfPresent`，不新增同步域/工具名）；交还后强制重观察/刷新 refs，收尾只关闭 agent 自有且未明确保留的页面，用户页永不关闭。证据：归属/状态真值表、接管期间写操作拒绝、交还后旧 ref 失效、保留/关闭计划、重启兼容、E2E `agent-task-pages` | 已发版（v0.9.51，2026-12-24，P0 旗舰；见 [ROADMAP-0.9.51-PLAN.md](ROADMAP-0.9.51-PLAN.md)） |
| F-22 | ③ 融合 | Snapshot 作用域与 ref 生命周期/稳定定位 | 现有 `getPageSnapshot` 支持主文档/frame、maxChars/maxElements/refresh 与 `eN` ref（`BrowserToolProvider+Definitions.swift:14-21`），`__desireSnapshot` 每次清旧 `data-desire-ref` 并重排（`dom-tools.js:324+`），深查询覆盖 open shadow DOM，`PageObservationCache` 8s 复用；缺口：无显式 `scope`（viewport/full_page/subtree root）契约，ref 无跨调用账本/失效原因与稳定 locator 唯一性提示，frame 子树不能以 ref 为根。方向：复用现有 JS 快照与缓存，补纯逻辑 scope/ref 生命周期契约与 Swift/JS 接线；仅在唯一性可证时附稳定 locator（缺失/歧义省略，不伪造）；导航/接管/副作用动作后失效；不新增浏览器引擎、不读取 value/不扩大正文暴露。证据：作用域真值表、iframe 子树、shadow DOM、陈旧 ref 拒绝、缓存/失效、E2E `page-snapshot-scope` | 已发版（v0.9.50，2026-12-22，见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md) §15） |
| A-21 | ② Agent 基础 | 高风险写操作的变更预演与一次性审批票据 | `PendingApprovalSnapshot` 目前只存 toolName/argumentsJSON/risk/summary/siteHost/purchase/outbound/actionNotes/explanation（`AgentApproval.swift:15-30`）；审批策略/历史审计已有（`ApprovalPolicy.swift`、`ApprovalHistoryAuditCore`），DPP 侧已有 planHash/一次性票据模式（`DPPActionApprovals.swift`、`MemoryImportPlanCore.swift:157+`）。缺口：通用写工具审批前无结构化「对象/字段/旧值/新值/依据」预览，无统一 planHash 绑定与 stale/复用拒绝。方向：`ActionPlanPreviewCore` + Optional 审批快照 plan 字段（手写 `decodeIfPresent`），先接 workflow/定时任务/技能/记忆等 3–4 个高价值写入口，敏感值脱敏；确认后执行前校验 planHash/stale/一次有效，拒绝零写。证据：旧新差异/敏感不泄/planHash 过期与复用/拒绝零写/审批历史回执、E2E `approval-change-preview` | 已发版（v0.9.50，2026-12-22，见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md) §15） |
| B-23 | ① 浏览器基础 | `desire` CLI 版本匹配 Skill 指南与只读能力清单 | 现有 `desire` CLI 只有 open/search/internal/version/install-cli + 显式 opt-in socket 的 status/tabs/navigate（`DesireCLI/main.swift`、`Features/CLIControl/CLIContractCore.swift`），无按安装版本打印的使用指南/能力清单或 `desire skill` 入口。方向：复用 B-21 版本/路径解析与打包，新增 `desire skill`（打印与当前 app/CLI 同源、同版本的指南；输出与包内指南字节一致）与 `desire help --json` 命令/能力 schema；不读页面正文/不执行 JS/不写文件/不开 TCP、不自动安装/不改 PATH，仅沿用显式 opt-in 控制面。证据：版本/构建从伴生 app 读取、指南字节一致、旧 launcher 缺命令提示升级、错误参数退出码、CLI 契约/E2E `desire-cli-skill` | 已发版（v0.9.50，2026-12-22，见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md) §15） |

### 2.15 v0.9.50 规划新增候选（2026-12-22）

> 正式规划稿 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md)（**已发版，2026-12-22，tag `v0.9.50` → `80a81418` / 构建 691**）。八主题八项《审得明 · 查得准 · 改得稳》：§2.14 取 B-23/A-21/F-22，本表新增 W-22/V-22/I-21/O-23/P-22；F-21 保留候补。⑪ DPP 无变更、⑫ Website 无改版、⑬ 无 Rust。本表为规划取项与新增候补登记；已发版条目见 [规划稿](ROADMAP-0.9.50-PLAN.md) §15。

| 建议ID | 主题 | 候选 | 关键证据/方向 | 状态 |
|---|---|---|---|---|
| W-22 | ④ 自动化 | 定时任务/工作流时区编辑与批量偏移 | `ScheduledTask.timeZone`/`TaskCalendar`/`setTimeZone` 与 `/agent/tasks/timezone` 已有（`AgentScheduler.swift:74-76,1747,1870-1875`、`TaskCalendar.swift:9-26`），但 `WorkflowScheduleSheet.swift:4-17,150-157` 无时区 UI 且下次运行固定 local；`AgentTasksView.swift:1283-1291` 只读徽标。方向：WorkflowScheduleSheet/任务卡时区编辑 + 选中任务批量改区/分钟偏移预览/应用/内存 undo；不新增工具名（`scheduleWorkflow` 扩可选 `timeZone`） | 已发版（v0.9.50，2026-12-22，见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md) §15） |
| V-22 | ⑤ VideoPro | 全局调色 Look 库 | `TimelineCore.ColorLook` 仅 `project.colorLooks`（`ColorLookCore.swift:5-45`、`VideoEditorStore.swift:946-1006`、`ColorLookSheet.swift:15-35`）；跨工程迁移包已有（`VideoColorLookPackCore.swift:5-55`）但无本机全局库。方向：全局库 ≤100 条本地持久化、保存当前 clip/工程 Look、应用当前选择一步 undo、复制到工程、LUT 健康门禁 | 已发版（v0.9.50，2026-12-22，见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md) §15） |
| I-21 | ⑥ ImagePro | 统一预设包 schema v2（并入水印预设与资产） | v1 通用包 `ImagePresetPackCore.swift:7-33,100-132`（单 JSON、四段、300 上限）与 v1 水印目录包 `ImageWatermarkPresetPackCore.swift:5-45`/`ImageWatermarkPresetPackService.swift:330-440` 并存。方向：目录包 `desire-image-presets/2`（adjust/export/text/brush/watermark + images），读兼容两类 v1，统一预览/冲突/应用/撤销/资产回滚；保留旧端点行为 | 已发版（v0.9.50，2026-12-22，见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md) §15） |
| O-23 | ⑦ 办公能力 | XLSX 工作表改名跨表公式安全重写 | `XLSXSheetStructureCore.rename` 见引用即 `.formulaReference` 拒绝（`XLSXSheetStructureCore.swift:213-253,310-340`）；Service 已有 unzip/repack/verify/Office backup（`XLSXSheetStructureService.swift:77-175,273-332`）。方向：手写公式 tokenizer（普通/共享/数组、definedName、表公式、CF/DV；字符串/外部引用不碰；3D/引号规范化）；图表/透视/不支持结构 `formula-unsupported` 零写拒绝 | 已发版（v0.9.50，2026-12-22，见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md) §15） |
| P-22 | ⑧ 运营能力 | 运营提醒多时段与星期选择 | 当前 `PromotionReminderCore.Config` 单 hour/minute、State 每日一次（`PromotionReminderCore.swift:5-45,117-144`）、`PromotionReminderSheet.swift:7-115` 单时间；通知 identifier 按 dayKey（`ProactiveNotificationStore.swift:77-118`）。方向：≤4 时段 + weekday mask + v1 迁移 + 每 `dayKey#slotID` 去重 + 只评估最新已到时段防补发风暴 + 走既有通知闸 | 已发版（v0.9.50，2026-12-22，见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md) §15） |

### 2.16 v0.9.51 规划取项与新增候选（2026-12-24）

> 正式规划稿 [ROADMAP-0.9.51-PLAN.md](ROADMAP-0.9.51-PLAN.md)（**已发版，2026-12-24，tag `v0.9.51` → `2222a668` / 构建 692 / 闸门回执 `ba202eb5`**；基线 v0.9.50 已发版，`main` `440e9be1` 含 18 个先行专项）。八主题八项《接得稳 · 查得清 · 带得走》：§2.14 取 **F-21**（P0 旗舰）；本表新增 **B-24 / A-22 / W-23 / V-23 / I-22 / O-24 / P-23**。⑪ DPP 无功能变更、⑫ Website 无改版、⑬ 无 Rust。本表为规划取项与新增候补登记；未取候补保留 §2.9/§3 与规划稿 §12.2；实施/发版状态见规划稿 §14/§15。

| 建议ID | 主题 | 候选 | 关键证据/方向 | 状态 |
|---|---|---|---|---|
| B-24 | ① 浏览器基础 | Web Apps 配置迁移包 | `WebApp.swift:8-34`、`WebAppStore.swift:12-260,313`、`WebAppsPanel.swift:40-105`、`AutomationServer+WebAppsOrganize.swift:10-79`；无 export/import/preview。方向：`.desirewebapps` schema `desire-webapps-pack/1`，仅 name/startURL/shareSession/manualOrder/manifest 安全快照，排除 Cookie/站点数据/历史/启动器/图标；预览 new/unchanged/conflict/invalid，冲突 skip·replace，planID+confirm+stale 校验，一步 undo，零网络 | 已发版（v0.9.51，2026-12-24，见 [规划稿](ROADMAP-0.9.51-PLAN.md) §1） |
| A-22 | ② Agent 基础 | 侧栏会话全文搜索与命中跳转 | `AgentWindowSidebar.swift:298-305` 标题过滤；`ConversationStore.swift:94-180` 搜索内核无 messageID；`AgentPanel.swift:1754-1795,2389-2391` 跳转通知已有。方向：独立 Core 搜索标题+活消息+归档，snippet/角色/计数/归档标记，250ms 防抖+后台快照，点击命中走 `.agentJumpToMessage` 定位并开查找框；不改工具/既有桥默认返回 | 已发版（v0.9.51，2026-12-24，见 [规划稿](ROADMAP-0.9.51-PLAN.md) §2） |
| F-21 | ③ 融合 | Agent 任务页归属与显式交还/收尾 | `PeekCenter.swift:21-208`、`BrowserToolProvider+Execution.swift:258-281`、`PageObservationCache.swift:71-85`、`PageSnapshotLedger.swift:8-35`、`AgentScheduler.swift:184-198`、`TabManager.swift:8-9,884,963-980`。方向：任务页账本（Conversation Optional `taskPageLedger`）、agent/user 归属、接管/交还（交还后 refs 失效需重观察）、收尾 finishPlan（用户页/userTouched/接管/待重观察永不关）、TaskPages Sheet + 桥；不新增工具名/同步域 | 已发版（v0.9.51，2026-12-24，P0 旗舰；见 [规划稿](ROADMAP-0.9.51-PLAN.md) §3） |
| W-23 | ④ 自动化 | 定时任务/工作流 DST 风险预览与报告 | `TaskCalendar.swift:28-104` 直接 Calendar 归一化无 gap/overlap 检测；`AgentScheduler.swift:1861-1871`；`AgentTasksView.swift:293,1340-1350`。方向：`ScheduleDSTCore` 分类 gapShifted/ambiguousFirst/Second/normal/none/intervalUnaffected/timezoneFallback，只读报告 Sheet + 任务卡徽标 + 桥 `GET /agent/tasks/dst-report`；不改调度语义/不自动改任务 | 已发版（v0.9.51，2026-12-24，见 [规划稿](ROADMAP-0.9.51-PLAN.md) §4） |
| V-23 | ⑤ VideoPro | 全局 Look 库导入/导出包 | `VideoLookLibraryCore.swift:4-146`、`VideoLookLibraryStore.swift:7-230`、`ColorLookSheet.swift:23-45`（global 无 pack 按钮）、`VideoColorLookPackService.swift:46-240`。方向：目录包 `desire-video-look-library-pack/1`（manifest+looks+LUT 资产哈希），预览 new/identical/conflict/invalid/容量，skip·rename·replace，确认/stale/回滚/一步 undo；工程 pack 端点不变 | 已发版（v0.9.51，2026-12-24，见 [规划稿](ROADMAP-0.9.51-PLAN.md) §5） |
| I-22 | ⑥ ImagePro | 批量水印逐图参数覆盖 | `ImageBatchWatermarkManifestCore.swift:4-146` 单一 `operation`；`ImageBatchWatermarkStore.swift:175-360` 用 `manifest.operation`；`ImageBatchWatermarkSheet.swift:6-154`。方向：`Item.override` Optional + schema v2 兼容 v1，`effectiveParams = override ?? operation`，运行/补跑按项生效，非运行态编辑/清空，invalid override 使项失败 `invalid-override` 零输出，Overrides Sheet + 桥 | 已发版（v0.9.51，2026-12-24，见 [规划稿](ROADMAP-0.9.51-PLAN.md) §6） |
| O-24 | ⑦ 办公能力 | XLSX 工作表保护识别、只读降级与写回保留 | 全仓无 `sheetProtection`/`workbookProtection`；`SpreadsheetReader.swift:12-36,92-162`、`SpreadsheetViewerView.swift:329-455,1446-1453`、`SpreadsheetXLSXWriter.swift:499-640`、`BrowserToolProvider+DOMTools.swift:5250-5362`、`XLSXSheetStructureService.swift:52-211`。方向：解析 sheet/workbook 保护；保护表 Viewer 只读 banner/禁编辑与结构；保存/结构/Agent/桥写前 fail-closed `sheet-protected` 零写无 `.bak`；保留原保护 XML；不校验/不解除密码 | 已发版（v0.9.51，2026-12-24，见 [规划稿](ROADMAP-0.9.51-PLAN.md) §7） |
| P-23 | ⑧ 运营能力 | 运营日历 ICS 导入对照与只读外部事件层 | `PromotionCalendarICSCore/Service.swift` 仅导出；`PromotionCalendarSection.swift:82-96` 仅 Export ICS；`PromotionCalendar.swift:27-112` 条目模型；内部冲突报告已有。方向：RFC 5545 子集解析（折叠/TZID/Z/VALUE=DATE/DURATION，RRULE 不展开），对照 matched/conflict（same-title-different-day/time-overlap/same-day-different-title）/new/无效，预览零写；可选独立只读外部层文件（`.bak`/读回/损坏回退/清除），日历只读徽标，不改本地条目 | 已发版（v0.9.51，2026-12-24，见 [规划稿](ROADMAP-0.9.51-PLAN.md) §8） |

### 2.17 v0.9.52 规划取项与新增候选（2026-12-24）

> 正式规划稿 [ROADMAP-0.9.52-PLAN.md](ROADMAP-0.9.52-PLAN.md)（**已发版，2026-12-24，tag `v0.9.52` → `3ee9f252` / 构建 693 / 闸门回执 `c246d118`**；基线 v0.9.51 已发版，规划基线 `main` `9a26345b` 含 2 个先行修复）。八主题八项《收得住 · 迁得全 · 改得稳》：本表新增 **B-25 / A-23（P0 旗舰）/ F-23 / W-24 / V-24 / I-23 / O-25 / P-24**。⑪ 由 F-23 承担、⑫ Website 无改版、⑬ 无 Rust。本表为规划取项与新增候补登记；未取候补保留 §2 其余各表、§3 与规划稿 §12.2；实施/发版状态见规划稿 §14。

| 建议ID | 主题 | 候选 | 关键证据/方向 | 状态 |
|---|---|---|---|---|
| B-25 | ① 浏览器基础 | 阅读列表迁移/导入导出与安全清空 | `ReadingListItem.swift:4-37`、`ReadingListStore.swift:28-303`、`ReadingListFilter.swift:23-45`、`ReadingListPanel.swift:64-113`（Clear All 无确认）、`BrowserImportService.swift:123-238`、`SafariBookmarksParser.swift:19-23`（ReadingList 当书签 folder）、`BackupService.swift:298-310`；无 export/import。方向：`.desire-readinglist` JSON + HTML 书签互认（白名单 title/url/savedDate/isRead/summary/tags），按全部/当前筛选/未读导出，预览 new/duplicate/conflict/invalid，冲突默认 skip 可选 replace（保留 id/已读/进度/离线缓存），planID+confirm+stale+一步 undo；Safari Reading List 独立导入归 `ReadingListStore`（书签树不含）；`Clear All` 二次确认；桥 4 端点 | 已发版（v0.9.52，2026-12-24；tag `v0.9.52` → `3ee9f252` / 构建 693） |
| A-23 | ② Agent 基础 | 技能开关与停用门禁（P0 旗舰） | `SkillStore.swift:25-60,73,396-432,547-550` 无 enabled；消费点全量：`AgentPromptBuilder.swift:121-130`、`AgentSessionStore.swift:1578-1582,2504-2520,3254,3372,5133,5531`、`BrowserToolProvider.swift:41-95`、`BrowserToolProvider+DOMTools.swift:2192-2246`、`AgentSkillsView.swift:306-400,550-710`。方向：`disabledNames`（`AppPrefs.defaults` key `desire.skills.disabled`）+ `enabledSkills` 视图 + `setEnabled`；提示词/useSkill/listSkills/直通/精简/子代理/`/skills` 全部过滤；`loadSkillText` 单点 `Error: Skill '<name>' is disabled…`；静态缓存指纹纳入；技能页 Disabled 徽标/右键开关/过滤；`GET /skills` enabled + `POST /skills/enabled`；不同步不删文件 | 已发版（v0.9.52，2026-12-24；tag `v0.9.52` → `3ee9f252` / 构建 693） |
| F-23 | ③ 融合（兼 ⑪ DPP 盘点） | DPP Studio 草稿库管理与草稿对比 | `DPPStudioDraftCore.swift:8-140,394-522`、`DPPStudioDraftStore.swift:150-271`、`DPPStudioDraftService.swift:175-430`、`DPPStudioSheet.swift:754-830,1335-1342,1404-1478`（仅恢复当前 key 那一条）、`DPPStudioDraftReviewSheet.swift`、`AutomationServer+DPPStudioDrafts.swift`。方向：`draftToDraftDiff` 复用 `DPPAdapterHistoryDiffCore`；列表元数据/Open 装填/Compare（草稿↔草稿或↔已装）/Delete 确认/Clean Up Corrupt；`POST /dpp/studio/drafts/compare|cleanup`；全程不安装/启用/改适配器 | 已发版（v0.9.52，2026-12-24；tag `v0.9.52` → `3ee9f252` / 构建 693） |
| W-24 | ④ 自动化 | 定时任务原地编辑与无损更新 | `AgentScheduler.swift:24-152,301-353,365-400,502-557,653-666,798-810,1003-1050,1886`、`AgentTasksView.swift:55,604-1075,1083-1145`（Editor 仅新建，`save()` 总 `store.add`）、`TaskConfigHistoryCore/Service`、`AutomationServer.swift:1260-1289,8696` 无 update。方向：`AgentScheduler.update` 白名单原地写（保 id/createdAt/运行态/webhook 密钥/链/依赖；改名同步重写引用 + `TaskDAGCore` 校验；一次 save 一次配置捕获）；Editor 支持 `editing` 预填并补 weekly/isEnabled/chain/contextPacks/retry/budget；任务卡 Edit…；桥 `POST /agent/tasks/update` | 已发版（v0.9.52，2026-12-24；tag `v0.9.52` → `3ee9f252` / 构建 693） |
| V-24 | ⑤ VideoPro | 未命名草稿按会话隔离与草稿恢复清单 | `VideoEditorStore.swift:50-75,353-355,585-620,2294-2374`（`draftSourceKey` 未保存=`"untitled"` 共用；UI `newProject`/`loadProject` 不同步 `projectFileURL`）、`VideoEditorDraft.swift:8-48`、`MultiTrackEditorView.swift:67-86,398-403,1693-1699`、`VideoProCommands.swift:48-53,509-526,576-577`；对照 ImagePro I-16 `ImageEditorSession.swift:150-154`/`ImageEditorDraft.swift:654-663`。方向：`untitled-<sessionID>` + 旧 `untitled` 一次性迁移；UI/桥统一 `noteProjectFile`；`VideoEditorDraft` 清单/索引/corrupt 清理 + `VideoDraftLibrarySheet`；桥 `draft op=list|open` | 已发版（v0.9.52，2026-12-24；tag `v0.9.52` → `3ee9f252` / 构建 693） |
| I-23 | ⑥ ImagePro | 图像批量修图逐图参数覆盖与取消后恢复 | `ImageBatchEditManifestCore.swift:7-120,164-265`（单一 `operation`、version 1、`retryIndices` 只 failed、`cancelPending`）、`ImageBatchEditStore.swift:54-92,101-285,285-430`、`ImageBatchEditCore.swift:18-86`、`JobDetailView.swift:93-100,348-364`、`ImageBatchEditManifestView.swift`、`ArtifactsPanel.swift:243-250`；对照水印 I-22 `ImageBatchWatermarkManifestCore.swift:22-23,165-231`。方向：manifest v2 `Item.override: Operation?`（v1 兼容）+ `effectiveOperation` + 校验 + 运行/补跑按项生效（无效 override 失败 `invalid-override` 零输出）+ `resume` 只补 cancelled/pending；Overrides Sheet/Continue Remaining/Batch Edit 入口；桥 4 端点 | 已发版（v0.9.52，2026-12-24；tag `v0.9.52` → `3ee9f252` / 构建 693） |
| O-25 | ⑦ 办公能力 | XLSX 删除工作表引用安全改写为 `#REF!` | `XLSXSheetStructureCore.swift:251-258,315-348,513-544`（`delete` 见引用即 `formulaReference` 拒绝）、`XLSXSheetStructureService.swift:7-21,295-400`、`XLSXFormulaRewriteCore.swift:7-56,165-460`（仅 rename）、`SpreadsheetViewerView.swift:1031-1080`、`AutomationServer+V0948.swift:257-324`、`tests/v0948-deep-e2e.py:772-777`。方向：`rewriteDelete` + `previewDelete` 复用 tokenizer（单格/区间/引号/3D→`#REF!`，字符串/外部引用不动；definedName/table/CF/DV；图表/透视 `formula-unsupported` 零写）；`delete` 增 `rewriteReferences`（默认 false 保旧拒绝）；Viewer 确认展示「将改写 N 处引用」；桥 `op:"delete"+rewriteReferences` 与 preview | 已发版（v0.9.52，2026-12-24；tag `v0.9.52` → `3ee9f252` / 构建 693） |
| P-24 | ⑧ 运营能力 | 运营账号健康检查结果持久化与批量检查 | `PromotionAccountHealth.swift:5-100`、`PromotionAccountHealthChecker.swift:8-68`、`PromotionView.swift:47-49,687-876`（`@State accountChecks` 按 host 内存）、`PromotionStore.swift:366-372`、`PromotionIdentityHistoryStore.swift:1-75`、`AccountExecutionContextCore.swift:46-70`。方向：`PromotionAccountHealthStoreCore` 白名单 Record（state/detail 截断/code/contextMode/bindingHashPrefix/checkedAt），按 accountID+host 合并、≤200、删账号清理；本地 `promotion.accountHealth.json`（.bak+读回+损坏回退）；UI 按账号显示/相对时间/Stale/`Check All` 顺序与取消；桥 GET list/clear/check | 已发版（v0.9.52，2026-12-24；tag `v0.9.52` → `3ee9f252` / 构建 693） |




## 3. 建议的后续阶段与候选主题（相对阶段，不预占版本号）

以下只用于下一次规划讨论时缩小范围；每个候选进入版本前必须重新取证、估算，并满足 §0 与其来源报告的门槛。具体版本号由用户决定，不把候选表当成排期承诺。

### 3.1 主题方向 A：解释与恢复（建议下一版优先讨论）

- **主线候选**：A-01 权限决定解释、F-02 工作流失败类别与业务终态、W-02 未知副作用恢复、B-02 下载恢复状态说明；四项覆盖 Agent、融合、自动化与浏览器四条旅程，均以“把已有机制解释清楚/恢复安全”而非新增大引擎为主。
- **可搭车的小项**：A-04（未知成本显示）、B-03（隐私范围说明）、O-02（公式缓存说明）；容量不足时不与主线共存。
- **前置核验**：A-01 先查审批历史字段；F-02 先映射现有 StepResult/AssertCore；W-02 先追踪真实 ledger 工具链；B-02 先枚举现有下载状态与假 Range 时序。没有真实样例的候选项降级为后续核查。
- **非目标**：不重写 Agent 回合核心、不新增自动放权重试、不做持久 Webhook 投递/表达式；变更若触达共享回合路径，按规范点名单次回归，不能因“只是解释 UI”免除接线验证。
- **出口**：同一策略决定可从回执解释（敏感值不泄漏）；失败分类与实际阶段一致且 outcome-unknown 不自动重点击；unknown 状态不自动重放且可人工核对后继续；下载恢复状态与实际字节保持一致。
- **实施状态**：A-01/F-02/W-02/B-02/O-02 已按 [v0.9.31 规划稿](ROADMAP-0.9.31-PLAN.md) 交付（tag `v0.9.31` / 构建 672）；后续候补从 §2 其余条目按下一轮取项。

### 3.2 主题方向 B：产物与文件保持（再下一版候选）

- **主线候选**：V-01/V-02（预览/导出证据基线与取消生命周期）、I-02/I-03（PSD/ORA 降级摘要与对象重编辑）、O-03/O-04（DOCX/PPTX 源版本冲突与 PDF 涂黑残留检查）、B-03/O-02 中择一；每个专业编辑主题至多 1–2 项，避免同版同时做多个结构重写。
- **前置核验**：先复核 v0.9.30 I-01/O-01 实施结果（crop/裁切对象/表格布局）；复用既有导出回读、`.bak`、`unzip -t`、安全新产物路径，不新建第二套证据格式；外部标准样本与自家 reader/writer 互证风险要说明。
- **出口**：每项给出合成/对象/重编辑/重开四层或对应产物证据；降级可见、冲突拒绝或另存、安全输出敏感内容不可恢复；预览与输出容差有声明。
- **实施状态**：V-02/O-03/O-04/I-02/B-03 已按 [v0.9.32 规划稿](ROADMAP-0.9.32-PLAN.md) 交付（tag `v0.9.32` / 构建 673）；其余候补不变。

### 3.3 主题方向 C：自动化闭环与上下文连续（后续候选）

- **主线候选**：W-03 从触发到产物运行关联、W-06 批处理只补失败项、F-03 适配器健康原因、F-04 只读 Studio 校验、A-02 记忆来源追溯、A-03 压缩/归档连续性、B-01 会话恢复激活状态、B-05 同步失败可操作；W-04 队列接管仅在触达队列/租约时纳入。
- **前置核验**：W-03 先画现有 history/run/notification 关联图，只补缺口关联字段；A-02/A-03 先查已有 profile/scope 与归档恢复；F-03/F-04 先查 DPP 现有健康分类/校验入口，不重复造 Store。
- **出口**：接受/排队/运行/等待确认/终态可关联但状态不混成一个 isRunning；批处理失败项可局部重跑且原文件不变；记忆/上下文关键约束可追溯且恢复不超预算；Studio 预览零写入。
- **实施状态**：B-01/A-02/F-03/W-03/V-04/I-05/W-06 已在 [v0.9.33 规划稿](ROADMAP-0.9.33-PLAN.md) 中实施并发布（v0.9.33，tag `35672d0f` / 构建 674；§14/§14.1）；[v0.9.34 规划稿](ROADMAP-0.9.34-PLAN.md) 已发布（B-05/A-03+A-04/F-04/W-05/V-01/I-03/O-06，tag `v0.9.34` → `2bcf5c09` / 构建 675；§14/§14.1/§14.2）；其余合理候选（B-06/A-06/F-05/F-06/W-04/W-07/V-05/V-06/I-04/I-06/O-05/O-07 及新运营 P-01–P-05）保留在候补池，按后续版本逐步完善。

### 3.4 独立 spike/暂缓门槛（不占常规版本主线）

| 候选 | 启动前提 | 必须给出的材料 | 不通过时 |
|---|---|---|---|
| F-05 Studio 动作试跑 | F-04 只读校验完成 + ②审批/④副作用语义接入设计 | 计划预览、风险分类、稳定目标页、审批/取消/结果证据、审计 | 保持只读校验，不出现试跑按钮 |
| F-06 有限表达式/断点续跑 | F-01/F-02 稳定，真实需求 | 有限 DSL/变量来源与权限、未知副作用不重复、迁移/降级 | 维持显式参数与现有重试，不引入任意脚本 |
| W-07 持久 Webhook 投递/幂等键 | W-01/02/03 稳定且有断电/重启真实需求 | 持久账本、幂等键、接受事务、副作用恢复、与常驻作业对齐 | 保留 202 非必达说明，不承诺跨重启去重 |
| V-05 HDR/HLG | 真实 10bit 样本与播放/编码平台核对 | 读/合成/写像素格式、色彩标签、亮度梯度、降级与 UI | 不新增 HDR 开关/枚举 |
| V-06 嵌套序列/总线 | 时间线/undo/资源/混音语义稳定 | 引用或复制、时间映射、循环引用、资源删除、导出与撤销 | 保持单层时间线 |
| I-06 RAW/CMYK/PatchMatch/超大图分块 | 真实样本、工作色彩/ICC/显示/导出契约、质量与耗时基线 | 单主题完整契约与性能出口，不与裁边捆绑 | 不宣称专业 RAW/CMYK/分块 |
| O-07 50k 流式/公式引擎/自由白板 | 用户样本、数据模型、性能与导出/分页出口 | 各自独立报告，明确仅只读流式/计算范围/自由画布坐标语义 | 保持既有 20k 护栏与有序白板块 |

### 3.5 主题方向 D：运营能力（2026-12-17 新增）

- **定位**：把运营能力从既有自动化/融合中的零散条目提升为独立第八产品主题，后续版本主题地图必须明确其落点或后续路线，不再只作为 ④ 的附属项。
- **已有资产**：PromotionStore/运营页/账号管理与会话隔离/OPS-2/3/4 发布回执与身份观测/三平台编辑器预演（见 §2.8）；真实四平台 L3/L4 与持续运营效果仍为 `not_run`。
- **建议取项顺序**：先 P-01 平台只读预演与规则包证据（Discourse 可控实例优先，再 V2EX/掘金/知乎），再 P-02 真实 L4 可证明发布/回复与 unknown 恢复，随后 P-03 互动/指标/实验、P-04 多账号与团队审计；P-05 随改动维护。真实公开动作必须取得用户明确授权与测试账号，不自动发布/回复。
- **非目标**：不新建平台脚本引擎/第二套任务队列/新同步域；不把夹具或 L2 通过宣称为平台已验证；不刷量/批量私信/虚假互动/绕平台规则。

## 4. 建议的版本节奏（仅供规划讨论，不是承诺）

| 相对阶段 | 候选主题（暂拟） | 主要候选 ID | 工程主线 | 进入条件 |
|---|---|---|---|---|
| 下一版讨论（0.9.31 候选，不预占） | 解释与恢复 | A-01、F-02、W-02、B-02；小项 A-04/B-03/O-02 择一 | R5 关联图核验、R2/W-02 复用账本失败语义、R8 触达文档 | 各候选前置核验有具体样例；不触核心大改；只选 2–4 项保证容量 |
| 再下一版候选（0.9.32 候选，不预占） | 产物与文件保持 | V-01/V-02、I-02/I-03、O-03/O-04；B-03/O-02 择一 | R3/R4 承接 v0.9.30 结果；R6 复用预览壳但不造通用框架 | 先复核 v0.9.30 I-01/O-01 与 G3/G4；按主题≤2 项，结构改造不并行堆叠 |
| 后续候选（0.9.33 已发版，不预占发版） | 自动化闭环与上下文连续（七主题全覆盖） | B-01、A-02、F-03、W-03（P0）、V-04、I-05、W-06 已实施；其余 A-03/B-05/F-04/I-03/O-05/O-06 等按阶段 D1–D4 逐步完善 | R7 小范围路由试点成本记录后再决定扩展；R5 继续；后续迭代路线见规划稿 §12 | 各项第 0 天 Go/No-Go 通过；W-03 关联图先出；不新建同步域；核心变更按规范点名单次回归；合理分析候选不丢弃 |
| v0.9.37 已发版（2026-12-18，tag `v0.9.37` → `bf2ce175` / 构建 678） | 交得清 · 验得实 · 回得去（八主题九项，运营 P-09 旗舰） | P-09 周报冻结与交付包 + P-08 竞品历史 + B-08 可选权限授予 + A-08 技能导入预检 + F-08 Studio 回执历史 + W-09 队列可控 + V-09 交付包校验 + I-08 工程原子保存 + O-10 PDF 预检；补充修复 WebKit 下载状态、标签栏自动滚动、更新签名过渡 | 九项独立提交 `83e78184`/`74f81b08`/`5aafcb97`/`18063e89`/`89a46289`/`6edfabd1`/`d579e337`/`78f6c1b0`/`f189e145`；harness 8559/0、本地化 9113 键、九项定向 E2E 全过、41 相关回归通过、双架构 Release 0 警告稳定签名上传；真实平台 L3/L4 `not_run` | [ROADMAP-0.9.37-PLAN.md](ROADMAP-0.9.37-PLAN.md) §15/§15.5；已发版并把 `release/v0.9.37` 合回 main |
| v0.9.36 已发版（2026-12-18，tag `v0.9.36` → `52fe5d28` / 构建 677） | 算得准 · 交得全 · 接得稳（八主题覆盖，运营 P-07 旗舰） | P-07 指标来源/窗口/缺失诚实 + B-06 扩展能力契约/运行时闸门 + A-06 技能契约体检 + F-07 Studio 受控本地执行 + W-04 队列跨进程接管 + V-08 渠道交付包字幕/章节 + I-07 `.desimage` 工程预检/链接源收集 + O-09 办公打开前兼容预检 | 第 0 天核对 promotion 模型/扩展 catalog/A-06 工具目录/F-07 审批票据/W-04 O_EXCL/导出与工程兼容/ZIP 预检；每项独立 commit；真实平台 L3/L4 `not_run` | 见 [ROADMAP-0.9.36-PLAN.md](ROADMAP-0.9.36-PLAN.md) §14/§14.1；已发布并通过本地双架构稳定签名上传、闸门回执 `bd7c5b31`、harness 8490/0、本地化 8990 键 |
| v0.9.35 已发版（2026-12-17，tag `v0.9.35` → `807ce9ea` / 构建 676） | 运营有据 · 行动有界 · 交付有证（八主题全覆盖，运营重点） | P-06 内容就绪 + P-03 互动上下文/回复证据 + A-07 账号执行上下文 + B-07 页面素材入库 + W-08 运营循环 + F-05 Studio 计划/本地试跑 + V-07 渠道多画幅导出 + I-04 大图内存预算 + O-08 打印分页/PDF 块边界 | 0-day 核对 DPP/审批、WebKit 坐标/容器、Office/Markdown 回读；运营真实平台 L3/L4 仍 not_run；按主题逐项独立提交 | 见 [ROADMAP-0.9.35-PLAN.md](ROADMAP-0.9.35-PLAN.md) §15/§15.3；九项独立提交已发版，闸门回执 `5deaa5c4`、harness 8421/0、本地化 8917 键、九项定向 E2E 全过 |
| 运营能力后续（第八主题，不预占发版） | 运营闭环与平台证据 | P-01/P-02/P-04/P-05/P-07（先 V2 平台只读预演，再 V3 发布证据/互动指标/多账号） | 复用 OPS-2/3/4 与账号管理；真实平台 L3/L4 依赖用户明确授权与测试账号；不新增同步域 | 已有 V1/OPS-2/3/4 与夹具证据；真实四平台 L3/L4 not_run；合理运营候选不丢弃 |
| 独立轨道 | 大能力 spike 与维护 | F-06/W-04/W-07/V-05/V-06/I-06/O-07；R8/O-05 维护 | 每项独立报告与通过出口 | 有需求样本和明确数据/平台/性能/失败回退；不挤占普通版本交付 |

## 5. 进入任一后续版本的检查清单

- [ ] 在 `ROADMAP-0.9.xx-PLAN.md` 头部引用本页候选 ID、来源分析报告与当前 `main` 基线；旧版规划状态与发版记录不回写。
- [ ] 重新 grep/读码确认当前实现事实、文件:行与“为什么不是已存在能力”；引用分析报告时带日期/快照，必要时在报告末追加后续结论链接，而不改写原结论。
- [ ] 明确本版不做（来自分析报告）与暂缓门槛；每主题最多一项/容量裁剪顺序固定，结构项先写 Go/No-Go 最小夹具。
- [ ] 每项设计含：用户旅程、数据/状态机与真值表、UI 线框/错误状态、协议/错误码/失效规则、持久化/旧数据兼容、取消/并发/安全、性能预算（先基线后阈值）、五维证据矩阵与回退。
- [ ] 验收只自动、封闭、按改动面；核心进 harness 并加 version 定向/回归，实际数字回填；环境跳过单列；截图/快照不要求前台；不触安装版 /Applications/Desire.app、不重开沙箱、不泄密。
- [ ] 发版仍只用既有流程：用户说「发」→ `scripts/release-gates.sh <版本>` → `scripts/release.sh <版本>`（默认本地稳定签名双架构）；版本号/构建/tag/资产由发布流程维护，不手工预造。
- [ ] 交付后在 `ROADMAP-BACKLOG.md` 更新候选状态为 `已交付（提交/规划链接）` 并在相关分析报告末尾追加“后续结论见…”链接；在 AGENT-HISTORY 记录经验沉淀。
