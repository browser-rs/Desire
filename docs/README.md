# Desire 文档索引

> 文档分工（2026-12-08 整理）：
> **每次动手前都要知道的红线、规则与索引** → [`AGENTS.md`](../AGENTS.md)（自动加载，保持精炼）
> **红线以外的细则**（按需读）→ [`AGENT-TESTING.md`](AGENT-TESTING.md)（测试踩坑经过）、
> [`ARCHITECTURE-DECISIONS.md`](ARCHITECTURE-DECISIONS.md)（架构决策全文）、
> [`AGENT-HISTORY.md`](AGENT-HISTORY.md)（按版本沉淀）、`MODULE-*.md`（模块专章）
> **版本规划/验收/发版/文档维护规范** → [`VERSION-PLANNING.md`](VERSION-PLANNING.md)
> **主题框架摘要与版本索引** → [`ROADMAP.md`](ROADMAP.md)

下一版规划：暂无（v0.9.53 已发版；下一版规划待自主设计）。

当前发版：[v0.9.53 规划、实施与发版记录](ROADMAP-0.9.53-PLAN.md)（已发版，2026-12-25，tag `v0.9.53` → `5bb2e259` / 构建 694；八主题八项《带得全 · 签得真 · 印得准》：B-26 书签可移植导出/导入保真与合并标签保留、A-24 记忆 JSON 备份导出/导入统一 P0 旗舰、F-24 DPP 适配器本地 Ed25519 签名导出包、W-25 定时任务配置 JSON 往返补全与迁移包触发恢复、V-25 VideoPro 导出队列持久化/重启中断标记与队列管理、I-24 ImagePro 批量修图预设与统一预设包 v2 `batch` 段、O-26 XLSX 打印区域/页面设置解析与表格打印保真、P-25 运营指标导入旧→新 diff 预览与一步撤销；闸门回执 `11056de5`（Release 增量构建通过 11 警告非阻塞 + 冒烟 48/48）、harness 10896/0、新定向 E2E 135/135、本地化 11608 键、What's New 59 条最新 0.9.53、稳定自签 `Desire Local Signing` 双架构上传回验：arm64 86,949,569 B `03b818f2…`、x86_64 91,482,593 B `e442ea2b…`、`SHASUMS256.txt` 195 B `cf1fd1a2…`、`rollout.json` 35 B `4f2cd758…`；§14 实施与 §15 发版记录）。

上一版：[v0.9.52 规划、实施与发版记录](ROADMAP-0.9.52-PLAN.md)（已发版，2026-12-24，tag `v0.9.52` → `3ee9f252` / 构建 693；八主题八项《收得住 · 迁得全 · 改得稳》；闸门回执 `c246d118`、harness 10821/0、新定向 138/138、本地化 11475 键；§14 实施与 §15 发版记录）。
上一版：[v0.9.51 规划、实施与发版记录](ROADMAP-0.9.51-PLAN.md)（已发版，2026-12-24，tag `v0.9.51` → `2222a668` / 构建 692；八主题八项《接得稳 · 查得清 · 带得走》：B-24 Web Apps 配置迁移包、A-22 侧栏会话全文搜索与命中跳转、F-21 Agent 任务页归属与显式交还/收尾 P0 旗舰、W-23 DST 风险报告、V-23 全局 Look 库导入/导出包、I-22 批量水印逐图覆盖、O-24 XLSX 保护识别/只读降级/写回保留、P-23 运营日历 ICS 导入对照与只读外部层；同版含 18 个先行专项与 Web App 全屏误收起浏览器 chrome 修复 `e88e9e08`；闸门回执 `ba202eb5`（Release 增量构建通过 + 冒烟 48/48）、harness 10757/0、新定向 87/87、本地化 11356 键、What's New 57 条最新 0.9.51、稳定自签 `Desire Local Signing` 双架构上传回验：arm64 85,870,746 B `a7dfc29b…`、x86_64 90,334,656 B `7b92e189…`、`SHASUMS256.txt` 195 B `d37dead9…`、`rollout.json` 35 B `d2b3da2b…`；§14 实施与 §15 发版记录）。

上一版：[v0.9.50 规划、实施与发版记录](ROADMAP-0.9.50-PLAN.md)（已发版，2026-12-22，tag `v0.9.50` → `80a81418` / 构建 691；八主题八项《审得明 · 查得准 · 改得稳》：B-23 `desire` CLI Skill 指南与只读能力清单、A-21 高风险写操作变更预演与一次性审批票据 P0 旗舰、F-22 Snapshot 作用域/ref 生命周期与稳定定位、W-22 定时任务/工作流时区编辑与批量偏移、V-22 全局调色 Look 库、I-21 ImagePro 统一预设包 v2、O-23 XLSX 改名跨表公式安全重写、P-22 运营提醒多时段与星期选择；闸门回执 `1248facb`（Release 增量构建零警告 + 冒烟 48/48）、harness 10637/0、新定向 67/67、本地化 11176 键、What's New 56 条最新 0.9.50、稳定自签 `Desire Local Signing` 双架构上传回验：arm64 84,251,525 B `be9141ce…`、x86_64 88,610,216 B `8d37b790…`、`SHASUMS256.txt` 195 B `288e49c2…`、`rollout.json` 35 B `f8a512c4…`；§14 实施与 §15 发版记录）。

更早版本：[v0.9.47 规划、实施与发版记录](ROADMAP-0.9.47-PLAN.md)（已发版，2026-12-22，tag `v0.9.47` → `caa8dc4d` / 构建 688；八主题八项《用得顺 · 查得清 · 补得全》：B-21 `desire` 命令行工具 P0 旗舰 + A-17 月度用量/成本报告与本地导出核验 + F-17 DPP 生效声明来源/优先级检查器 + W-19 任务/工作流配置迁移包 + V-19 工程内自定义调色 Look 预设库 + I-18 单图导出水印与预览 + O-20 PPTX 插入文字页 + P-18 实验决策证据快照与本地决策历史；贯穿 ⑩ U-01 Sheet 统一视觉体系二批迁移与防回归；闸门回执 `eb63ffae`（Release 增量构建零警告 + 冒烟 48/48）、harness 10476/0、本地化 10704 键、What's New 53 个版本记录最新 0.9.47、新功能/Sheet E2E 与迁移回归全过；Apple Development 新证书双架构上传：arm64 83,067,343 B `5e94f064…`、x86_64 87,335,375 B `6145db4b…`、`SHASUMS256.txt` 195 B `f11295ec…`、`rollout.json` 35 B `65f74b5f…`；§17 实施与 §18 发版记录）。

更早发版：[v0.9.46 规划、实施与发版记录](ROADMAP-0.9.46-PLAN.md)（已发版，2026-12-21，tag `v0.9.46` → `e9e97137` / 构建 687；八主题八项《找得着 · 保得真 · 接得上》：V-18 时间线 In/Out 点与范围导出 P0 旗舰 + B-17 Reader 视图内查找与打印一致 + A-18 会话 fork 谱系与分支导航 + F-18 DPP Action 参数契约审批前预检 + W-18 触发决策日志与 webhook runId 关联 + I-17 `.desimage` 帧序列/逐帧延时往返 + O-21 CSV/TSV 保存保留原始方言 + P-19 Runbook 自定义步骤/备注/手动完成记录；同版含先行 VideoPro/APIDebug 专项与悬浮球反馈；闸门回执 `c81d614b`（Release 增量构建零警告 + 冒烟 48/48）、harness 10351/0、本地化 10591 键、What's New 52 个版本记录最新 0.9.46、八项定向 E2E 190/190、`ball-open-modes` 21/21；发版时 Apple Development 证书被吊销曾用旧自签 legacy-rollback 上传；随后本机换发新 Apple Development 证书 `9243E9F9…` 并重签覆盖最终资产：arm64 82,270,860 B `a9bbb064…`、x86_64 86,520,111 B `3652a137…`、`SHASUMS256.txt` 195 B `8375592a…`、`rollout.json` 35 B `7e0622a6…`；§16 实施与 §17 发版记录）。
上一版：[v0.9.45 规划、实施与发版记录](ROADMAP-0.9.45-PLAN.md)（已发版，2026-12-20，tag `v0.9.45` → `503b3702` / 构建 686；八主题八项《清得准 · 留得住 · 带得走》：P-17 运营业务台账本地导出/导入恢复包 P0 旗舰 + B-16 清除浏览数据作用域化与失败关闭 + A-16 记忆知识库导入预览/冲突/容量门禁与撤销 + F-16 DPP Studio 未保存草稿恢复与保存前差异/风险审查 + W-17 视频批量逐项 manifest/失败补跑/取消 + V-17 替换片段素材保留时间与特效 + I-16 分层崩溃草稿与按文档隔离草稿键 + O-18 PDF 工作台插入/追加页面并可撤销；闸门回执 `66b0702d`（Release 增量构建零警告 + 冒烟 48/48）、harness 10164/0、本地化 10495 键、What's New 51 个版本记录最新 0.9.45、八项定向 E2E 344/344、相关回归 35 面通过；Apple Development 签名双架构上传：arm64 81,697,149 B `5c88b981…`、x86_64 85,958,571 B `5c9f05c7…`、`SHASUMS256.txt` 195 B `4df1ec56…`、`rollout.json` 35 B `7b53cdd5…`；§16 实施与 §17 发版记录）。

更早版本：[v0.9.44 规划、实施与发版记录](ROADMAP-0.9.44-PLAN.md)（已发版，2026-12-20，tag `v0.9.44` → `29969aca` / 构建 685；八主题八项《补得全 · 验得实 · 回得稳》：P-16 运营回复模板库/变量预演/本地版本回滚 P0 旗舰 + B-15 过滤订阅规则清洗预览与安全另存 + A-15 技能使用效果报告与本地导出 + F-15 DPP Studio 失败选择器候选推荐与只读 DOM 证据 + W-16 工作流配置版本历史与安全回滚 + V-16 导出预设包迁移校验与冲突预览 + I-15 批量 EXIF 清理失败补跑与 v2 manifest + O-17 Office 全故事区修订/批注与 PPTX 现代线程批注安全清理；另含先行 API 调试面板与 VideoPro 独立全屏页；闸门回执 `f35214a7`、harness 9762/0、本地化 10338 键、What's New 50 条最新 0.9.44；§16 实施与 §17 发版记录）。

上一版：[v0.9.43 规划与发版记录](ROADMAP-0.9.43-PLAN.md)（已发版，2026-12-19，tag `v0.9.43` → `1764c0c5` / 构建 684；八主题八项《改得稳 · 清得净 · 带得走》；闸门回执 `d4ff96af`、harness 9333/0、本地化 10071 键、What's New 49 条最新 0.9.43；§16 实施与 §17 发版记录）。

上一版：[v0.9.42 规划与发版记录](ROADMAP-0.9.42-PLAN.md)（已发版，2026-12-19，tag `v0.9.42` → `02cbab71` / 构建 683；八主题八项：P-14 运营发布审计包导出与独立核验 P0 旗舰 + B-13 过滤订阅更新历史与回滚 + A-13 模型服务档案健康检查与连接诊断 + F-13 DPP 选择器健康回归对比与自包含审核包 + W-14 待跑队列来源级暂停与按来源取消 + V-14 混音方案跨项目迁移包 + I-13 `.desimage` 工程整理副本 + O-15 Office 批注/修订/宏清理副本；闸门回执 `74d17a5d`、harness 9197/0、本地化 9865 键、What's New 48 个版本记录最新 0.9.42；§14 实施与 §15 发版记录）。v0.9.38 起已按 `docs/SIGNING.md` 切 Apple Development 签名（Team `F8JZTX6J52`），消除更新后钥匙串重复授权；候补参考见 [ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md)。

上一版：[v0.9.41 规划与发版记录](ROADMAP-0.9.41-PLAN.md)（已发版，2026-12-19，tag `v0.9.41` → `b53e610b` / 构建 682）；更早见 [v0.9.40 规划与发版记录](ROADMAP-0.9.40-PLAN.md)（已发版，2026-12-19，tag `v0.9.40` → `310bcc46` / 构建 681）、 [v0.9.39 规划与发版记录](ROADMAP-0.9.39-PLAN.md)（tag `v0.9.39` → `8313cfb7` / 构建 680）、[v0.9.38 规划与发版记录](ROADMAP-0.9.38-PLAN.md)（tag `v0.9.38` → `ef6a0519` / 构建 679）、[v0.9.37 规划与发版记录](ROADMAP-0.9.37-PLAN.md)（tag `v0.9.37` → `bf2ce175` / 构建 678）、[v0.9.36 规划与发版记录](ROADMAP-0.9.36-PLAN.md)（tag `v0.9.36` → `52fe5d28` / 构建 677）、[v0.9.35 规划与发版记录](ROADMAP-0.9.35-PLAN.md)（tag `v0.9.35` → `807ce9ea` / 构建 676）。

后续改进参考：[2026-12-16 分析报告](IMPROVEMENT-ANALYSIS-2026-12-16.md)（产品、架构、可靠性、证据与改进优先级；非交付承诺）。

按产品主题取项：[七大主题分析总览](ANALYSIS-THEMES-2026-12-16.md)（浏览器、Agent、融合、后台自动化、VideoPro、ImagePro、办公；各有独立报告）；2026-12-17 起规划规范新增第八产品主题「运营能力」，既有运营专项见下方运营文档。

运营系统专题：[能力证据审计](OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md) · [账号系统设计](OPERATIONS-ACCOUNT-SYSTEM.md) · [AI浏览器/DPP/desire-tools融合与实施](OPERATIONS-SYSTEM-PLAN.md)。

运营发布闭环增补：[OPS-2审阅、Discourse会话连接器与回执](OPERATIONS-PUBLICATION-PIPELINE.md)。

运营Agent执行链：[OPS-3工具回执、账号范围与只读恢复验证](OPERATIONS-AGENT-VALIDATION.md)。
后续几版候补与取项顺序：[后续版本规划参考（0.9.38+ 候补池）](ROADMAP-BACKLOG.md)（持续参考；非承诺，后续版本规划须引用候选 ID 并先复核源码）。

## 入口

| 文档 | 作用 |
|---|---|
| [AGENTS.md](../AGENTS.md) | 每次动手前都要知道的：构建/约定/代码组织/测试/发版的红线与规则、已知半成品、架构决策索引与细则索引（2026-12-13 瘦身，292 KB → 29 KB） |
| [AGENT-TESTING.md](AGENT-TESTING.md) | 测试与自动化的踩坑经过：每条规则背后的现场、判据与取证手法（规则版在 AGENTS.md） |
| [ARCHITECTURE-DECISIONS.md](ARCHITECTURE-DECISIONS.md) | 架构决策全文（勿回退）+ 性能与页面生命周期 + API 会话/配额/可观测 |
| [AGENT-HISTORY.md](AGENT-HISTORY.md) | 各版本的实施沉淀与回归入口（v0.8.91 → ，按版本追加，只追加） |
| [MODULE-BACKEND.md](MODULE-BACKEND.md) / [MODULE-RUST-EXT.md](MODULE-RUST-EXT.md) / [MODULE-VIDEOPRO.md](MODULE-VIDEOPRO.md) / [MODULE-IMAGEPRO.md](MODULE-IMAGEPRO.md) | 模块专章：后端（含端点扩展模式）/ 端上 Rust 扩展 / VideoPro 合成与测试 / ImagePro |
| [VERSION-PLANNING.md](VERSION-PLANNING.md) | 版本号与节奏、八主题 + 三可选轨道、规划稿模板、验收矩阵、发版流程、文档维护 |
| [ROADMAP.md](ROADMAP.md) | 主题框架摘要、版本总览与近期索引、按版摘要段 |

## 架构与接口

| 文档 | 作用 |
|---|---|
| [ARCHITECTURE.md](ARCHITECTURE.md) | 仓库与模块分层、数据流、关键子系统 |
| [BRIDGE.md](BRIDGE.md) | 自动化桥端点与约定 |
| [MCP-SERVER.md](MCP-SERVER.md) | MCP 服务端/客户端能力与边界 |
| [OFFICE-SUPPORT.md](OFFICE-SUPPORT.md) | 办公格式支持矩阵（查看/编辑/转换/Agent 工具） |
| [USAGE-MODES.md](USAGE-MODES.md) / [USAGE-MODES-DESIGN.md](USAGE-MODES-DESIGN.md) | 使用模式（浏览器/混合/Agent 工作区） |
| [TOOLBOX.md](TOOLBOX.md) | 内置工具箱与工具目录 |

## DPP（页面协议）

| 文档 | 作用 |
|---|---|
| [DPP-PROTOCOL.md](DPP-PROTOCOL.md) | 协议规范（页面声明、事件、动作、适配器） |
| [DPP-IMPLEMENTATION-STATUS.md](DPP-IMPLEMENTATION-STATUS.md) | 实现状态与已知边界 |
| [DPP-DESIGN-REVIEW-2026-10-11.md](DPP-DESIGN-REVIEW-2026-10-11.md) | 设计评审记录 |
| [DPP-CROSS-ORIGIN-SPIKE.md](DPP-CROSS-ORIGIN-SPIKE.md) | 跨源 iframe 探针结论 |

## 发布与运维

| 文档 | 作用 |
|---|---|
| [OPS-SYNC-DEPLOY.md](OPS-SYNC-DEPLOY.md) | 同步后端部署与运维 |
| [RELEASE-RETRO.md](RELEASE-RETRO.md) | 发版复盘与历史故障 |
| [PASSKEYS.md](PASSKEYS.md) / [PASSKEYS-APPLE-REQUEST.md](PASSKEYS-APPLE-REQUEST.md) | passkey 现状与 Apple 申请材料（外部闸门） |
| [PAYMENT-CARDS-DESIGN.md](PAYMENT-CARDS-DESIGN.md) | 支付卡保险库设计 |
| [IOS-PASSWORD-DECISION.md](IOS-PASSWORD-DECISION.md) | iOS 密码能力决策 |
| [GROWTH-ATTRIBUTION.md](GROWTH-ATTRIBUTION.md) | 增长归因口径 |
| [RESUME.md](RESUME.md) / [RESUME-DETAILED.md](RESUME-DETAILED.md) | 项目简历/能力总览 |

## 审计、决策与探针（一次性记录，只追加结论）

- `*-AUDIT-*.md`（代码/可访问性/功能审计）
- `*-DECISION.md`（决策稿，如 `DEVTOOLS2-DECISION.md`、`SAFEBROWSING-DECISION.md`）
- `*-SPIKE.md`（技术探针，如 `DPP-CROSS-ORIGIN-SPIKE.md`、`VECTOR-MEMORY-SPIKE.md`）
- `AGENT-BROWSER-LANDSCAPE.md`（竞品与能力面盘点）
- [`BROWSER-GAP-ANALYSIS-2026-12.md`](BROWSER-GAP-ANALYSIS-2026-12.md)（v0.9.6 基线：传统/AI 浏览器缺口报告与后续版本建议）
- [`BROWSER-GAP-ANALYSIS-2026-12-10.md`](BROWSER-GAP-ANALYSIS-2026-12-10.md)（v0.9.13 基线：复核 T1–T22/G1–G16；N1–N15 常驻/DPP/扩展风险；v0.9.13 发版取消说明）

## 按版规划归档

`ROADMAP-<version>-PLAN.md`：每版一份，状态头记录基线/交付/闸门/发版信息。
新稿从 [`VERSION-PLANNING.md`](VERSION-PLANNING.md) §7 的骨架复制；历史稿只回填
状态段，不改写结论。

- 最新已发版：[ROADMAP-0.9.53-PLAN.md](ROADMAP-0.9.53-PLAN.md)（v0.9.53，2026-12-25 已发版，tag `v0.9.53` / 构建 694）
- 上一版：[ROADMAP-0.9.52-PLAN.md](ROADMAP-0.9.52-PLAN.md)（v0.9.52，2026-12-24 已发版，tag `v0.9.52` / 构建 693）
- 更早：[ROADMAP-0.9.51-PLAN.md](ROADMAP-0.9.51-PLAN.md)（v0.9.51，2026-12-24 已发版，tag `v0.9.51` / 构建 692）
- 更早：[ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md)（v0.9.50，2026-12-22 已发版，tag `v0.9.50` / 构建 691）
- 更早：[ROADMAP-0.9.49-PLAN.md](ROADMAP-0.9.49-PLAN.md)（v0.9.49，2026-12-22 已发版，tag `v0.9.49` / 构建 690）
- 更早：[ROADMAP-0.9.48-PLAN.md](ROADMAP-0.9.48-PLAN.md)（v0.9.48，2026-12-22 已发版，tag `v0.9.48` / 构建 689）
- 候补池：[ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md)（v0.9.53 取项见 §2.18；v0.9.52 取项见 §2.17）
- 更早：[ROADMAP-0.9.24-PLAN.md](ROADMAP-0.9.24-PLAN.md)（v0.9.24，已发版 2026-12-15）
- 更早：[ROADMAP-0.9.23-PLAN.md](ROADMAP-0.9.23-PLAN.md)（v0.9.23，已发版 2026-12-15）
- 更早：[ROADMAP-0.9.22-PLAN.md](ROADMAP-0.9.22-PLAN.md)（v0.9.22，已发版 2026-12-14）
- 更早：[ROADMAP-0.9.21-PLAN.md](ROADMAP-0.9.21-PLAN.md)（v0.9.21，已发版 2026-12-14）
- 更早：[ROADMAP-0.9.20-PLAN.md](ROADMAP-0.9.20-PLAN.md)（v0.9.20，已发版 2026-12-13）
- 更早：[ROADMAP-0.9.19-PLAN.md](ROADMAP-0.9.19-PLAN.md)（v0.9.19，已发版 2026-12-12）
- 更早：[ROADMAP-0.9.18-PLAN.md](ROADMAP-0.9.18-PLAN.md)（v0.9.18，已发版 2026-12-12）
- 更早：[ROADMAP-0.9.17-PLAN.md](ROADMAP-0.9.17-PLAN.md)（v0.9.17，已发版）
- 更早：[ROADMAP-0.9.16-PLAN.md](ROADMAP-0.9.16-PLAN.md)（v0.9.16，已发版）
- 更早：[ROADMAP-0.9.15-PLAN.md](ROADMAP-0.9.15-PLAN.md)（v0.9.15，已发版）
- 更早：[ROADMAP-0.9.14-PLAN.md](ROADMAP-0.9.14-PLAN.md)（v0.9.14，已发版）
- 更早：[ROADMAP-0.9.13-PLAN.md](ROADMAP-0.9.13-PLAN.md)（v0.9.13，已发版）
- 更早：[ROADMAP-0.9.12-PLAN.md](ROADMAP-0.9.12-PLAN.md)（v0.9.12，已发版）
- 更早：[ROADMAP-0.9.11-PLAN.md](ROADMAP-0.9.11-PLAN.md)（v0.9.11，已发版）
- 更早：[ROADMAP-0.9.10-PLAN.md](ROADMAP-0.9.10-PLAN.md)（v0.9.10，已发版）
- 更早：[ROADMAP-0.9.9-PLAN.md](ROADMAP-0.9.9-PLAN.md)（v0.9.9，已发版）
- 更早：[ROADMAP-0.9.8-PLAN.md](ROADMAP-0.9.8-PLAN.md)（v0.9.8，已发版）
- 更早：[ROADMAP-0.9.7-PLAN.md](ROADMAP-0.9.7-PLAN.md)（v0.9.7，已发版）

## 站点

[`website/README.md`](../website/README.md)：静态站结构、FAQ 同步检查、
发版日检查清单（版本/下载/SHASUMS/What's New/sitemap/IndexNow）。

运营账号身份：[OPS-4只读观测、Discourse用户ID与失效边界](OPERATIONS-IDENTITY-VALIDATION.md)。

运营账号管理：[账号中心入口、生命周期与自动化](OPERATIONS-ACCOUNT-MANAGEMENT.md)。

运营账号接入：[三步引导、未保存围栏与幂等绑定](OPERATIONS-ACCOUNT-SETUP.md)。

其他运营平台：[掘金、知乎、V2EX 编辑器预演与实测边界](OPERATIONS-OTHER-PLATFORMS.md)；[现场配置模板](operations-templates/README.md)。

VideoPro 专业化专项：[布局重构、交互卡顿根因与性能验收路线](VIDEOPRO-PROFESSIONAL-UPGRADE.md)。

- [APIDebug优化专项](APIDEBUG-IMPROVEMENTS.md)：请求生命周期、大响应预览、真实WebSocket握手与工作区验收。
