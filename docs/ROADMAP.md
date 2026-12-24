# Desire 路线图（0.1.x → 0.9.x）

> 基线：**v0.9.52**（2026-12-24，构建号 693，tag `v0.9.52` → `3ee9f252`）。最新发版稿 [ROADMAP-0.9.52-PLAN.md](ROADMAP-0.9.52-PLAN.md)；上一版发版稿见 [ROADMAP-0.9.51-PLAN.md](ROADMAP-0.9.51-PLAN.md)；更早见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md)、[ROADMAP-0.9.49-PLAN.md](ROADMAP-0.9.49-PLAN.md)、[ROADMAP-0.9.48-PLAN.md](ROADMAP-0.9.48-PLAN.md) 等。
> [ROADMAP-0.9.48-PLAN.md](ROADMAP-0.9.48-PLAN.md)；上一版发版稿见 [ROADMAP-0.9.47-PLAN.md](ROADMAP-0.9.47-PLAN.md)；更早发版稿见 [ROADMAP-0.9.46-PLAN.md](ROADMAP-0.9.46-PLAN.md)、[ROADMAP-0.9.45-PLAN.md](ROADMAP-0.9.45-PLAN.md)、[ROADMAP-0.9.44-PLAN.md](ROADMAP-0.9.44-PLAN.md)、[ROADMAP-0.9.43-PLAN.md](ROADMAP-0.9.43-PLAN.md)、[ROADMAP-0.9.42-PLAN.md](ROADMAP-0.9.42-PLAN.md)、[ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md)、[ROADMAP-0.9.40-PLAN.md](ROADMAP-0.9.40-PLAN.md)、[ROADMAP-0.9.39-PLAN.md](ROADMAP-0.9.39-PLAN.md)、[ROADMAP-0.9.38-PLAN.md](ROADMAP-0.9.38-PLAN.md)、[ROADMAP-0.9.37-PLAN.md](ROADMAP-0.9.37-PLAN.md)。
> 0.1.x–0.6.0 的历史结论保留在文末归档。
> 定位：**AI 原生浏览器**——浏览器本体是 Agent 的执行环境。证据即结构：
> `apps/macos/Desire/Features/Agent/` 为最大模块（百余个工具面、多模型双协议、
> MCP 服务端+客户端、审批/记忆/技能/调度/轨迹/成本），60+ 端点自动化桥是对外
> 驱动与 QA 的一等接口；`crates/` 为自托管后端（E2E 加密同步 + Desire Remote 中继）。
> 节奏：0.6.x 延续 1–2 周一个 tag；每个版本含桥端点与回归验收。
> 本文档 2026-10-05 重写：0.1.x–0.3.x 规划归档于文末（全部交付），0.4.x–0.6.0
> 期间未编路线图直接迭代（四条产品线：白板、DPP、悬浮球、同步/远程），本版起恢复
> "先规划后发货"。

> **当前发版**：v0.9.52（2026-12-24，构建 **693**，tag `v0.9.52` → `3ee9f252`；闸门回执 `c246d118`、Release 增量构建通过（警告 10 条非阻塞）、冒烟 48/48；`release/v0.9.52` 已合回 main 并推送）已发布。主题《收得住 · 迁得全 · 改得稳》——八主题八项：B-25 阅读列表迁移/导入导出与安全清空、A-23 技能开关与停用门禁（P0 旗舰）、F-23 DPP Studio 草稿库管理与草稿对比、W-24 定时任务原地编辑与无损更新、V-24 VideoPro 未命名草稿按会话隔离与草稿恢复清单、I-23 图像批量修图逐图参数覆盖与取消后恢复、O-25 XLSX 删除工作表引用安全改写为 `#REF!`、P-24 运营账号健康检查结果持久化与批量检查。harness **10821/0**、本地化 **11475** 键、What's New **58** 条最新 0.9.52、新定向 **138/138**、Rust 全过、稳定自签 `Desire Local Signing` 双架构 Release 成功（各 10 条非阻塞警告；arm64 86,425,585 B `fff30015…`、x86_64 90,923,922 B `b6faeaeb…`、`SHASUMS256.txt` 195 B `3b4eec1d…`、`rollout.json` 35 B `f60fbd4f…`）。详见 [ROADMAP-0.9.52-PLAN.md](ROADMAP-0.9.52-PLAN.md) §14/§15。
> **上一版发版**：v0.9.51（2026-12-24，构建 **692**，tag `v0.9.51` → `2222a668`；闸门回执 `ba202eb5`、Release 增量构建通过（警告 6 条非阻塞）、冒烟 48/48）——《接得稳 · 查得清 · 带得走》八主题八项；harness 10757/0、本地化 11356 键、新定向 87/87；含 Web App 全屏修复 `e88e9e08`。
> **上一版发版（v0.9.50）**：v0.9.50（2026-12-22，构建 **691**，tag `v0.9.50` → `80a81418`；闸门回执 `1248facb`、Release 增量构建零警告、冒烟 48/48；`release/v0.9.50` 已合回 main 并推送）——《审得明 · 查得准 · 改得稳》八主题八项；harness **10637/0**、本地化 **11176** 键、What's New **56** 条最新 0.9.50、新定向 **67/67**、Rust 全过、双架构 Release 各 0 警告（稳定自签 `Desire Local Signing`；arm64 84,251,525 B `be9141ce…`、x86_64 88,610,216 B `8d37b790…`、`SHASUMS256.txt` 195 B `288e49c2…`、`rollout.json` 35 B `f8a512c4…`）。详见 [ROADMAP-0.9.50-PLAN.md](ROADMAP-0.9.50-PLAN.md) §14/§15。
> **下一版规划**：**v0.9.53《带得全 · 签得真 · 印得准》规划中（2026-12-25，未开工）**，见 [ROADMAP-0.9.53-PLAN.md](ROADMAP-0.9.53-PLAN.md)；八主题八项：B-26 书签可移植导出/导入保真与合并标签保留、A-24 记忆 JSON 备份导出/导入统一与预览流纳管（P0 旗舰）、F-24 DPP 适配器本地 Ed25519 签名导出包、W-25 定时任务配置 JSON 往返补全与迁移包触发恢复、V-25 VideoPro 导出队列持久化/重启中断标记与队列管理、I-24 ImagePro 批量修图预设与统一预设包 v2 `batch` 段、O-26 XLSX 打印区域/页面设置解析与表格打印保真、P-25 运营指标导入旧→新 diff 预览与一步撤销；基线 `main` `49276f39`（v0.9.52 已发版，无未发版修复）。不预占实现。
> **更早发版**：v0.9.46（2026-12-21，构建 **687**，tag `v0.9.46` → `e9e97137`；闸门回执 `c81d614b`、Release 增量构建零警告、冒烟 48/48）已发布并把 `release/v0.9.46` 合回 main。主题《找得着 · 保得真 · 接得上》——八主题八项：V-18 时间线 In/Out 点与范围导出 P0 旗舰、B-17 Reader 视图内查找与打印一致、A-18 会话 fork 谱系与分支导航、F-18 DPP Action 参数契约审批前预检、W-18 触发决策日志与 webhook runId 关联、I-17 `.desimage` 帧序列/逐帧延时往返、O-21 CSV/TSV 保存保留原始方言、P-19 Runbook 自定义步骤/备注/手动完成记录；同版交付先行专项 VideoPro 专业化首批+第二批（`f90ac1b9`/`18a49bd2`/`ea86a29d`）与 APIDebug 优化（`bbd98c13`），以及用户反馈：划词就地卡拖动修复、悬浮球 Built-in Pages 打开形式与 Web Apps/内置页面 hover 液态玻璃（`37efe328`）。harness **10351/0**、本地化 **10591** 键、What's New **52** 条最新 0.9.46、八项新定向 E2E **190/190** + `ball-open-modes` **21/21**；双架构 Release 各 0 警告（发版时 Apple Development 证书被吊销曾按 `legacy-rollback` 用旧自签发布；随后本机换发新 Apple Development 证书 `9243E9F9…` 并重签覆盖上传最终资产：arm64 82,270,860 B `a9bbb064…`、x86_64 86,520,111 B `3652a137…`、`SHASUMS256.txt` 195 B `8375592a…`、`rollout.json` 35 B `7e0622a6…`，tag `e9e97137`/回执 `c81d614b` 不变）。详见 [ROADMAP-0.9.46-PLAN.md](ROADMAP-0.9.46-PLAN.md) §16/§17。
> **更早发版**：v0.9.44（2026-12-20，构建 **685**，tag `v0.9.44` → `29969aca`；闸门回执 `f35214a7`、Release 增量构建零警告、冒烟 48/48）——《补得全 · 验得实 · 回得稳》八主题八项 + 先行 API 调试面板/VideoPro 独立全屏页；harness 9762/0、本地化 10338 键、What's New 50 条最新 0.9.44；双架构 Release 各 0 警告（arm64 80,732,818 B `7efe2ef9…`、x86_64 84,924,054 B `4943e941…`、`SHASUMS256.txt` `26b4a2fc…`、`rollout.json` `84e90b46…`）。详见 [ROADMAP-0.9.44-PLAN.md](ROADMAP-0.9.44-PLAN.md) §16/§17
> **更早发版**：v0.9.43（2026-12-19，构建 684，tag `v0.9.43` → `1764c0c5`；闸门回执 `d4ff96af`、Release 构建零警告、冒烟 48/48）——《改得稳 · 清得净 · 带得走》八主题八项；详见 [ROADMAP-0.9.43-PLAN.md](ROADMAP-0.9.43-PLAN.md) §16/§17。
> **更早发版**：v0.9.42（2026-12-19，构建 683，tag `v0.9.42` → `02cbab71`；闸门回执 `74d17a5d`、Release 构建零警告、冒烟 48/48）——《查得清 · 带得走 · 收得回》八主题八项；详见 [ROADMAP-0.9.42-PLAN.md](ROADMAP-0.9.42-PLAN.md) §14/§15。
> **更早发版**：v0.9.41（2026-12-19，构建 682，tag `v0.9.41` → `b53e610b`；闸门回执 `2d2b85ae`、Release 构建零警告、冒烟 48/48）——《维护有据 · 恢复有路 · 发布有度》八主题八项；详见 [ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §14/§15。
> **更早版本**：[v0.9.40 规划与发版记录](ROADMAP-0.9.40-PLAN.md)（已发版，2026-12-19，tag `v0.9.40` → `310bcc46` / 构建 681；闸门回执 `016121a2`）；[v0.9.39 规划与发版记录](ROADMAP-0.9.39-PLAN.md) 已发版（tag `v0.9.39` → `8313cfb7` / 构建 680；§14/§15）；[v0.9.38 规划稿](ROADMAP-0.9.38-PLAN.md) 已发版（§14/§15）；[v0.9.37 规划稿](ROADMAP-0.9.37-PLAN.md) 已发版（§15/§15.5）；[v0.9.36 规划稿](ROADMAP-0.9.36-PLAN.md) 已发版（§14/§14.1）；[v0.9.35 规划稿](ROADMAP-0.9.35-PLAN.md) 已发版（§15/§15.3）。
> **本版并入的先行专项（已随 v0.9.46 发布）**：VideoPro 专业化首批+第二批（`f90ac1b9`/`18a49bd2`/`ea86a29d`；文档 `9ebc6b36`）与 APIDebug 优化专项（`bbd98c13`；文档 `d42bac84`）；详见 [VIDEOPRO-PROFESSIONAL-UPGRADE.md](VIDEOPRO-PROFESSIONAL-UPGRADE.md)、[APIDEBUG-IMPROVEMENTS.md](APIDEBUG-IMPROVEMENTS.md) 与 [v0.9.46 规划稿](ROADMAP-0.9.46-PLAN.md) §9。
> **后续规划**：v0.9.52 已发版（见上）；v0.9.53 规划中（见上）；候补池见 [ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md)（v0.9.53 取项见 §2.18，v0.9.52 取项见 §2.17，其余后续候补保留）。
>
> **后续版本参考**：[后续版本规划参考（0.9.38+ 候补池）](ROADMAP-BACKLOG.md)（按分析候选 ID 维护跨版本候补、建议主题与取项检查；非交付承诺，后续规划持续引用并先复核源码）。

---

## 0.6.x 起点盘点（2026-10-04）

**已发布（v0.6.0）**：白板全套（四期：结构化块/双引擎本地渲染/持久化/四级入口/
.board 文件）、聊天内嵌白板卡、悬浮球 V3「辅佐触盘」、DPP 配置面 + 十场景演示场、
会话多选、八类 E2E 同步、Desire Remote（会话镜像/语音/计划/记忆/审批）、
MCP 双向、批量 HLS 下载、AI Auto-Clean、插件系统（Chrome MV3 装载）。

**已迭代未发版（0.6.1 收口范围）**：白板五+六轮深化（Agent 读板/单块编辑闭环、
image 块与 evidence 引用、undo/redo、增量渲染、离屏成图、拖拽排序、Markdown 导出）、
chip 化吞卡与边距两个用户实测修复、Desire Remote 对齐（白板帧 + 截图预览 +
32KB 帧预算修复）、仓库重组（apps/macos | apps/ios | crates）。

**诚实的存量缺口**（散落在 AGENTS.md 与记忆中的"已知半成品"，本路线图收编）：
回合检查点/恢复、旁路调用成本不进账、成本感知路由、多窗口 Agent 联动、
向量记忆（BM25 为下限替代）、网络拦截/真节流/像素比（响应式遗留）、
白板不同步、历史 tombstone 客户端 GC、DPP 跨源 iframe 与逐动作审批、passkey（等
Apple entitlement）。

---

## 0.6.x 主线（六条）与持续轨道

1. **Agent 闭环** —— 记忆→执行→**恢复**→**成本**全闭环：跑一半能续、每一分
   token 都记账、便宜活用便宜模型、多窗口不再割裂。
2. **浏览器本体** —— Agent 之外，浏览器自身的日常体验逐项打磨：标签页与导航、
   信息管理、阅读与朗读、隐私可见性、媒体控制。每个条目都要"能日常用"而不是
   demo（可用性取舍按用户口径判）；共三个专版。
3. **跨设备一致** —— 白板进同步域（第九类）；Remote 从"看"走向"及时"（完成通知、
   长会话不哑）；同步可诊断。
4. **页面控制** —— 在 WebKit 允许的范围内把"拦截/改写/节流"做成 Agent 可驱动的
   一等能力（先 spike 后落地，结论诚实写进文档）。
5. **创作工具链** —— 截图（标注/OCR）→ 白板（模板/演示）→ 悬浮球（可定制
   触盘/拖拽投递）→ DPP 管线（提取一键上板）：把"页面 → 素材 → 作品"的独有
   面做深。
6. **生态可发现** —— DPP 审批粒度/检查器/文档站；白板可分享（单文件 viewer）；
   首启引导；系统快捷指令集成。

**持续轨道（每版必过，不占版本主题）**：clean build 零警告（appintentsmetadataprocessor
豁免）、`tests/run.sh` 全过、agent-eval 全过（新增工具面必须进评估集）、远程 smoke 10 步、
发布七阶段闸门、启动 ≤700ms（现基线 632ms）、流式期间主线程 0 卡顿（`pending main
thread dispatch stuck` 计数 = 0）、三语补全（新键 en/zh-Hant 显式）、CHANGELOG 纪律
（条目随对应 fix 一起提交）、新 UI 的 VoiceOver 标签。

---

## 版本总览

| 版本 | 主题 | 一句话 | 状态 |
|---|---|---|---|
| 0.9.44 | 补得全 · 验得实 · 回得稳 | 运营回复模板库、变量预演与本地版本回滚（P-16 旗舰）；过滤订阅规则清洗预览与安全另存（B-15）；技能使用效果报告与本地导出（A-15）；DPP Studio 失败选择器候选推荐与只读 DOM 证据（F-15）；工作流配置版本历史与安全回滚（W-16）；导出预设包迁移校验与冲突预览（V-16）；批量 EXIF 清理失败补跑与 v2 manifest（I-15）；Office 全故事区修订/批注与 PPTX 现代线程批注安全清理（O-17）；并含先行 API 调试面板与 VideoPro 独立全屏页 | **已发版（2026-12-20，tag `v0.9.44` → `29969aca` / 构建 685；本地双架构 Apple Development 签名上传）**。闸门回执 `f35214a7`（releaseBuild passed 零警告 + smoke 48/48）；`release/v0.9.44` 冻结 `29969aca` 并已 ff 合回 main；harness **9762/0**、本地化 **10338** 键、What's New 50 个版本记录最新 0.9.44、`check-rust.sh` 全过、八项新定向 E2E **302/302**、相关回归 35 面过；arm64 `Desire-v0.9.44-macos-arm64.zip` 80,732,818 B `7efe2ef9…`、x86_64 `Desire-v0.9.44-macos-x86_64.zip` 84,924,054 B `4943e941…`、`SHASUMS256.txt` 195 B `26b4a2fc…`、`rollout.json` 35 B `84e90b46…`，远端 digest 三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。详见 [ROADMAP-0.9.44-PLAN.md](ROADMAP-0.9.44-PLAN.md) §16/§17 |
| 0.9.43 | 改得稳 · 清得净 · 带得走 | 运营帖文案修订历史与安全恢复（P-15 旗舰）；扩展更新前快照/差异预览/确认回滚（B-14）；审批历史审计包导出与只读核验（A-14）；DPP Studio 校验修复建议与安全草稿补丁（F-14）；定时任务配置版本历史与安全回滚（W-15）；VideoPro 代理缓存清理策略与安全清理计划（V-15）；自定义图像模板库与 `desire-image-templates/1` 迁移包（I-14）；PDF 文档属性/批注/附件清理副本（O-16）；并含先行悬浮球打开形式与追加 UI 反馈修复（划词结果卡可拖动、Web Apps 手机抽屉网格） | **已发版（2026-12-19，tag `v0.9.43` → `1764c0c5` / 构建 684；本地双架构 Apple Development 签名上传）**。闸门回执 `d4ff96af`（releaseBuild passed 零警告 + smoke 48/48）；`release/v0.9.43` 冻结 `1764c0c5` 并已 ff 合回 main；harness **9333/0**、本地化 **10071** 键、What's New 49 个版本记录最新 0.9.43、`check-rust.sh` 全过、八项新定向 E2E 345/345、相关回归 19 面全过；arm64 `Desire-v0.9.43-macos-arm64.zip` 79,222,564 B `49427143…`、x86_64 `Desire-v0.9.43-macos-x86_64.zip` 83,305,593 B `fb929854…`、`SHASUMS256.txt` 195 B `a1051505…`、`rollout.json` 35 B `9aea5035…`，远端 digest 三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。详见 [ROADMAP-0.9.43-PLAN.md](ROADMAP-0.9.43-PLAN.md) §16/§17 |
| 0.9.42 | 查得清 · 带得走 · 收得回 | 运营发布审计包导出与独立核验（P-14 旗舰）；过滤订阅更新历史与回滚（B-13）；模型服务档案健康检查与连接诊断（A-13）；DPP 选择器健康回归对比与自包含审核包（F-13）；待跑队列来源级暂停与按来源取消（W-14）；混音方案跨项目迁移包（V-14）；`.desimage` 工程整理副本（I-13）；Office 批注/修订/宏清理副本（O-15） | **已发版（2026-12-19，tag `v0.9.42` → `02cbab71` / 构建 683；本地双架构 Apple Development 签名上传）**。闸门回执 `74d17a5d`（releaseBuild passed 零警告 + smoke 48/48）；`release/v0.9.42` 冻结 `02cbab71` 并已 ff 合回 main；harness **9197/0**、本地化 **9865** 键、What's New 48 个版本记录最新 0.9.42、`check-rust.sh` 全过；arm64 `Desire-v0.9.42-macos-arm64.zip` 78,005,241 B `8c77d0d4…`、x86_64 `Desire-v0.9.42-macos-x86_64.zip` 81,988,793 B `7dfb2c07…`、`SHASUMS256.txt` 195 B `3197de8b…`、`rollout.json` 35 B `0c1670c9…`，远端 digest 三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。详见 [ROADMAP-0.9.42-PLAN.md](ROADMAP-0.9.42-PLAN.md) §14/§15 |
| 0.9.41 | 维护有据 · 恢复有路 · 发布有度 | 运营发布节奏护栏与每日/每周配额（P-13 旗舰）；Web App manifest 更新检查/差异预览/回滚（B-12）；会话 JSON v2 归档边界与压缩账本（A-12）；DPP 适配器选择器健康证据（F-12）；待跑队列同源去重与来源上限（W-13）；VideoPro 工程保存校验/备份历史/恢复（V-13）；ImagePro 链接源批量重链与变化接受（I-12）；办公文档属性预览与脱敏副本（O-14） | **已发版（2026-12-19，tag `v0.9.41` → `b53e610b` / 构建 682；本地双架构 Apple Development 签名上传）**。闸门回执 `2d2b85ae`（releaseBuild passed 零警告 + smoke 48/48）；`release/v0.9.41` 冻结 `b53e610b` 并已 ff 合回 main；harness **9068/0**、本地化 **9739** 键、What's New 47 个版本记录最新 0.9.41、`check-rust.sh` 全过；arm64 `Desire-v0.9.41-macos-arm64.zip` 77,082,547 B `ab682235…`、x86_64 `Desire-v0.9.41-macos-x86_64.zip` 80,961,065 B `c56ae9f0…`、`SHASUMS256.txt` 195 B `d422096c…`、`rollout.json` 35 B `3ee66090…`，远端 digest 三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。详见 [ROADMAP-0.9.41-PLAN.md](ROADMAP-0.9.41-PLAN.md) §14/§15 |
| 0.9.40 | 查得明 · 理得净 · 搬得稳 | 运营日历冲突预检与批量改期（P-12 旗舰）；下载库批量重链与失效记录清理（B-11）；MCP 工具清单快照与变更审查（A-11）；DPP 适配包历史差异与回滚预检（F-11）；定时任务运行历史导出与保留清理（W-12）；LUT 体检与缺失 LUT 重链（V-12）；图像预设库统一迁移包（I-11）；办公备份历史清理与历史版本导出（O-13）；另含用户反馈修复（新窗口分类、休眠唤醒静默重载、标签关闭 hover、设置页懒加载、划词就地卡按钮换行、Web App 原生标题栏） | **已发版（2026-12-19，tag `v0.9.40` → `310bcc46` / 构建 681；本地双架构 Apple Development 签名上传）**。闸门回执 `016121a2`（releaseBuild passed 零警告 + smoke 48/48）；`release/v0.9.40` 冻结 `310bcc46` 并已 ff 合回 main；harness **8901/0**、本地化 **9545** 键、What's New 46 条最新 0.9.40、`check-rust.sh` 全过；arm64 `Desire-v0.9.40-macos-arm64.zip` 76,404,130 B `a0c9a1de…`、x86_64 80,240,172 B `f2792b1e…`、`SHASUMS256.txt` 195 B `da21b802…`、`rollout.json` 35 B `fa3f225b…`，远端 digest 三方一致；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。详见 [ROADMAP-0.9.40-PLAN.md](ROADMAP-0.9.40-PLAN.md) §14/§15 |
| 0.9.39 | 找得回 · 迁得走 · 管得清 | 运营账号身份观测历史与变更审计（P-11 旗舰）；下载文件重新定位与基线继承（B-10）；模型服务档案迁移包（A-10）；DPP 适配包更新前快照与回滚（F-10）；待跑队列手动排序与优先级唤醒（W-11）；缺失素材批量重链预检与应用（V-11）；备份历史清理与历史版本另存（I-10）；办公文档多代备份历史与恢复（O-12） | **已发版（2026-12-18，tag `v0.9.39` → `8313cfb7` / 构建 680；本地双架构 Apple Development 签名上传）**。闸门回执 `9844736a`（releaseBuild passed 零警告 + smoke 48/48）；`release/v0.9.39` 冻结 `8313cfb7` 并已 ff 合回 main；harness **8747/0**、本地化 **9331** 键、What's New 45 条最新 0.9.39、`check-rust.sh` 全过；arm64 `Desire-v0.9.39-macos-arm64.zip` 75,434,846 B `475f14f5…`、x86_64 79,183,278 B `1471bb61…`、`SHASUMS256.txt` 195 B `21cb8b29…`、`rollout.json` 35 B `60f59366…`，远端 digest 三方一致；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。详见 [ROADMAP-0.9.39-PLAN.md](ROADMAP-0.9.39-PLAN.md) §14/§15 |
| 0.9.37 | 交得清 · 验得实 · 回得去 | 运营周报冻结与可交付证据包（P-09 旗舰）；竞品变化历史（P-08）；扩展可选权限授予/撤销（B-08）；技能包导入预检与原子替换（A-08）；Studio 执行回执历史（F-08）；待跑队列可见/可取消/满队列拒绝（W-09）；渠道交付包完整性校验（V-09）；`.desimage` 原子保存/备份恢复（I-08）；PDF 打开前只读预检（O-10）；补充修复 WebKit 下载状态、标签栏自动滚动、更新签名过渡策略 | **已发版（2026-12-18，tag `v0.9.37` → `bf2ce175` / 构建 678；本地双架构稳定签名构建上传）**。闸门回执 `e8723af4`（releaseBuild passed 零警告 + smoke 48/48）；`release/v0.9.37` 冻结 `bf2ce175` 并已 ff 合回 main；harness **8559/0**、本地化 **9113** 键、What's New 43 条最新 0.9.37、`check-rust.sh` 全过；arm64 `Desire-v0.9.37-macos-arm64.zip` 74,427,482 B `1802eaa8…`、x86_64 78,072,102 B `e0581dbc…`、`SHASUMS256.txt` 195 B `e8fc959d…`、`rollout.json` 35 B `3d722a45…`，远端 digest 三方一致；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。详见 [ROADMAP-0.9.37-PLAN.md](ROADMAP-0.9.37-PLAN.md) §15/§15.5 |
| 0.9.36 | 算得准 · 交得全 · 接得稳 | 运营指标来源/观测窗口/缺失值诚实（P-07 旗舰）；扩展能力契约与运行时权限闸门（B-06）；技能契约体检（A-06）；DPP Studio 受控本地执行（F-07，F-05 第二阶段）；待跑队列跨进程接管（W-04）；渠道交付包字幕/章节伴随文件（V-08）；`.desimage` 工程预检与链接源收集（I-07）；办公打开前兼容预检（O-09） | **已发版（2026-12-18，tag `v0.9.36` → `52fe5d28` / 构建 677；本地双架构稳定签名构建上传，无云端 run）**。`feat/v0.9.36` 八项独立提交 `95b090a7`/`bb5fcbaf`/`e05a8f83`/`c07b1cf6`/`72b6c5b0`/`b110287d`/`1b98ab6e`/`ba7b7b4d` + 文档 `b1771860`；闸门回执提交 `bd7c5b31`（`releaseBuild=passed` 增量 Release 零警告 + `smoke=passed` 48/48）；`release/v0.9.36` 冻结 `52fe5d28`（版本 0.9.36 / 构建 677，website zh/en/llms/sitemap 同步）并已 ff 合回 main；脚本内 harness **8490/0**、本地化 **8990** 键、What's New 42 条最新 0.9.36、`check-rust.sh` 全过；资产 arm64 `Desire-v0.9.36-macos-arm64.zip` 73,736,602 B SHA-256 `9c39489d…`、x86_64 `Desire-v0.9.36-macos-x86_64.zip` 77,321,109 B SHA-256 `9429b93a…`、`SHASUMS256.txt` 195 B `49811a7f…`、`rollout.json` 35 B `44b67205…`，远端 digest 三方一致；无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）。详见 [ROADMAP-0.9.36-PLAN.md](ROADMAP-0.9.36-PLAN.md) §14/§14.1 |
| 0.9.35 | 运营有据 · 行动有界 · 交付有证 | 运营内容就绪预检（P-06）；互动上下文与回复证据（P-03）；账号执行上下文（A-07）；页面图片→运营战役素材（B-07）；每日运营循环确定性编排（W-08）；DPP Studio 动作计划与受控试跑第一阶段（F-05）；VideoPro 渠道多画幅导出（V-07）；ImagePro 大图内存预算解释（I-04）；Office 打印分页核心与 PDF 块边界（O-08） | **已发版（2026-12-17，tag `v0.9.35` → `807ce9ea` / 构建 676；本地双架构稳定签名构建上传）**。`feat/v0.9.35` 九项独立提交 `af8a0b2b`/`cfa1b3f4`/`ad5b353e`/`6ffa00bf`/`1ee51023`/`e873d651`/`74fdb423`/`8f0dd197`/`bd55eb51`，发版前补 What's New 三语亮点与本地化 `82c3adf7`；最终闸门回执提交 `5deaa5c4`（`releaseBuild=passed` 增量 Release 零警告 + `smoke=passed` 48/48），`release/v0.9.35` 冻结 `807ce9ea` 并已 ff 合回 main；脚本内 harness **8421/0**、本地化 **8917** 键、What's New 41 条最新 0.9.35、Rust 质量门全过；资产 arm64 `Desire-v0.9.35-macos-arm64.zip` 73,195,230 B SHA-256 `16b292d0…`、x86_64 `Desire-v0.9.35-macos-x86_64.zip` 76,765,247 B SHA-256 `ceafc480…`、`SHASUMS256.txt` 195 B、`rollout.json` 35 B，远端 digest 三方一致；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构/签名已校验）；差量包未构建（可选）。详见 [ROADMAP-0.9.35-PLAN.md](ROADMAP-0.9.35-PLAN.md) §15/§15.3 |
| 0.9.34 | 查得准 · 接得稳 · 保得真 | 浏览器同步失败下一步（B-05）；Agent 压缩/归档连续 + 成本诚实（A-03/A-04）；DPP Studio 只读校验与目标预览（F-04）；研究简报证据/时间/回读（W-05）；VideoPro 预览↔导出对齐证据（V-01）；ImagePro 对象保持矩阵/裁切蒙版/缩放导出（I-03）；Markdown/白板产物保持与回读（O-06） | **已发版（2026-12-17，tag `v0.9.34` → `2bcf5c09` / 构建 675；本地双架构稳定签名上传，闸门回执 `f6fccf48`）**。实现提交 `ed03907d`，后续补全 `f2ce923e`/`b515f09b`/`38adb763`，发版冻结 `2bcf5c09`；[规划稿](ROADMAP-0.9.34-PLAN.md) §14/§14.1/§14.2 含交付/偏差/发版；harness **8254/0**、本地化 8681 键、What's New 40 条最新 0.9.34；闸门 Release 增量零警告 + 冒烟 48/48；定向 E2E：sync-failure-nextstep 19/19、dpp-studio-preview 22/22、context-continuity 24/24、research-evidence 13/13、video-parity 17/17、image-object-preservation 21/21、office-preservation 18/18；arm64 `Desire-v0.9.34-macos-arm64.zip` 72,208,157 B（`2bd215e9…`）、x86_64 `Desire-v0.9.34-macos-x86_64.zip` 75,671,411 B（`2b0aae24…`）；`release/v0.9.34` 已合回 main |
| 0.9.32 | 改得安全 · 留得完整 · 说得明白 | VideoPro 快速编辑预览结果防覆盖（V-02 旗舰）；Office DOCX/PPTX 源文件版本冲突保护（O-03）；PDF 涂黑结果自动验证（O-04）；ImagePro PSD/OpenRaster 导出降级摘要（I-02）；浏览器隐私控件作用域说明 + WebApp 接线（B-03） | **已发版（2026-12-17，tag `v0.9.32` → `7483fe63` / 构建 673；本地双架构稳定签名构建上传，无云端 run）**。`scripts/release-gates.sh 0.9.32` 回执 `da03b030`（Release 增量构建零警告 + 冒烟 **48/48**；harness/190/agentEval/perf 默认 skipped）；`scripts/release.sh 0.9.32` 冻结 `release/v0.9.32`（提交 `7483fe63`，版本 0.9.32 / 构建 673，website zh/en/llms/sitemap 同步），脚本内 harness **8044/0**、本地化 8355 键、What's New 38 条、约定零违规、`check-rust.sh` 全过；`release-local.sh` 稳定证书签名双架构（各 0 警告）并上传回验：arm64 **71,111,837 B**（`80d338224d553d92662122c4244c59496d548d0f3ee86f01b5ef36aada50e21b`）、x86_64 **74,464,865 B**（`b679fa271de1ea0a96f947475dd99205ad9a873a14e49a5a5baf6bb94f1ca294`）、`SHASUMS256.txt` 195 B（`bf583f0d27044398344072882359847eeeaf6dddf09e927b930582c3c8ac749a`）、`rollout.json` 35 B（`c4856895c5d8aeb1cc2025d73f5768971b882a13eac9f2d53eca5a0b5cc3a795`）；远端 digest 三方一致；无 Rosetta 跳过 x86_64 sidecar 握手；差量包未构建（可选）；`release/v0.9.32` 已 ff 合回 main 并推送。详见 `ROADMAP-0.9.32-PLAN.md` |
| 0.9.33 | 追得到因 · 补得上缺 · 续得下去 | 运行关联 Trace（W-03 P0 旗舰：`traceID` 传播 + `GET /trace` + 三入口）；VideoPro 导出失败诊断/回读校验/临时尝试/队列失败项 retry（V-04）；ImagePro 批量修图 manifest/取消/失败补跑/回读（I-05）；Office 批量转换 manifest/取消/失败补跑（W-06）；标签生命周期（B-01）；记忆来源与显式范围纠正（A-02）；DPP 适配器健康原因/恢复指引（F-03） | **已发版（2026-12-17，tag `v0.9.33` → `35672d0f` / 构建 674；本地双架构稳定签名构建上传，无云端 run）**。闸门回执 `d5b9880e`（Release 增量零警告 + smoke 48/48）；脚本内 harness **8119/0**（本地化 8492 键、What's New 39 条最新 0.9.33）；`release/v0.9.33` 冻结 `35672d0f` 并已 ff 合回 main；资产 arm64 71,666,044 B（`a1c325aa...`）、x86_64 75,059,977 B（`723b2529...`）、`SHASUMS256.txt` 195 B（`6ac16f9d...`）、`rollout.json` 35 B（`f6171b3b...`），远端 digest 三方一致。详见 `ROADMAP-0.9.33-PLAN.md` §14/§14.1 与 `AGENT-HISTORY.md` v0.9.33 增补/发版记录 |
| 0.9.31 | 解释得清 · 等得明白 · 恢复得住 | 权限决定解释（A-01）；工作流失败分类与业务终态（F-02）；未知副作用恢复指引（W-02）；下载恢复状态说明（B-02）；XLSX 公式缓存/重算状态诚实（O-02） | **已发版（2026-12-17，tag `v0.9.31` → `a37d4652` / 构建 672；本地双架构稳定签名构建上传，无云端 run）**。`scripts/release-gates.sh 0.9.31` 回执 `f2414e4b`（Release 增量构建零警告 + 冒烟 **48/48**；harness/190/agentEval/perf 默认 skipped）；`scripts/release.sh 0.9.31` 从 main 建 `release/v0.9.31` 冻结并推送（冻结提交 `a37d4652`，版本 0.9.31 / 构建 672，website zh/en/llms/sitemap 同步），`release-local.sh` 用稳定证书 `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）签名双架构构建上传并回验：arm64 **70,855,972 B**（SHA-256 `174a77fea6a513f7629684d5e9a77ed70e5d94a87328ae9b72dcf58781426127`）、x86_64 **74,174,606 B**（`11fce291eb8dce781dfd834124ca97362ba0a6cf38b9893e848fb60e26a22d94`）、`SHASUMS256.txt` 195 B（`b11b1704ebb746d4a0daf90307ee83a6217ced1f2ab82aa00e62eb186815ffcc`）、`rollout.json` 35 B（`1cea5c76c024979c1ae1db6af3865c9ab09d610ccab6f7ef1a5ddab2d279bab7`）；远端 digest 与本地三方一致，解包/版本/架构/签名通过；本地无 Rosetta 跳过 x86_64 sidecar 执行握手；差量包未构建（可选）；harness **8001/0**、`check-rust.sh`（fmt/clippy/test）全过；五项定向 13/13、12/12、13/13、14/14、13/13；`release/v0.9.31` 已 ff 合回 main 并推送。详见 `ROADMAP-0.9.31-PLAN.md` 发版记录 |
| 0.9.30 | 输入有约束 · 迁移可审阅 · 编辑可复用 | 工作流 2.5 类型化参数（旗舰）；工作流 Webhook 签名/防重放/轮换；过滤订阅清单迁移；站点工具策略迁移；VideoPro 混音快照；ImagePro 透明边自动裁切；XLSX 冻结窗格四区实际显示 | **已发版（2026-12-16，tag `v0.9.30` → `1e235233` / 构建 671；本地双架构稳定签名构建上传，无云端 run）**。`scripts/release-gates.sh 0.9.30` 回执 `f2eb19cd`（Release 增量构建零警告 + 冒烟 **48/48**；harness/190/agentEval/perf 默认 skipped）；`scripts/release.sh 0.9.30` 从 main 建 `release/v0.9.30` 冻结并推送（冻结提交 `1e235233`，版本 0.9.30 / 构建 671，website zh/en/llms/sitemap 同步），`release-local.sh` 用稳定证书 `Desire Local Signing`（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）签名双架构构建上传并回验：arm64 **70,684,382 B**（SHA-256 `895ae9deccf807348fa5c8556460467f480cc73e73b3fcf24098330833b184ef`）、x86_64 **73,994,949 B**（`abd16542554d0609f7b57c5520d58bc8dabf473ca972d0ecf69c908ea5b5e8e4`）、`SHASUMS256.txt` 195 B（`9172059d620e56a3949c5773a42167ab76f992606a076d997249c95f1d9778f1`）、`rollout.json` 35 B（`f3689ed12993f5222c89128aaeda46883cef1029046d43946ad0dc33ea8c481b`）；远端 digest 与本地校验三方一致，解包/版本/架构/签名通过；本地无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）；harness **7954/0**、`check-rust.sh`（fmt/clippy/test）全过；七项定向 25/25、40/40、24/24、23/23、22/22、27/27、31/31；发版后已把 `release/v0.9.30` ff 合回 main 并推送。详见 `ROADMAP-0.9.30-PLAN.md` 发版记录 |
| 0.9.29 | 管得细 · 串得活 · 交得出 | 工作流 2.4 Webhook 触发（旗舰）；自定义过滤列表（URL 订阅 + 本地 ABP 导入）；站点 × 工具三态治理；通知动作按钮自定义；VideoPro 轨道 solo/mute/增益；ImagePro OpenRaster `.ora` 导入导出；DOCX 文本框编辑与域指令只读检视；Rust `.mobi/.azw/.azw3` 提取 | **已发版（2026-12-16，tag `v0.9.29` → `2b08fc26` / 构建 670；本地双架构稳定签名构建上传，无云端 run）**。`scripts/release.sh 0.9.29` 从 main 建 `release/v0.9.29`（冻结提交 `2b08fc26`，闸门回执 `fbc12b5f`），本地 `release-local.sh` 用稳定证书 `Desire Local Signing`（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）签名上传并回验：arm64 69,985,653 B（SHA-256 `c6fde2077febe7ef7b9d090f65b8c0a3bdb2ca01f86853181a9622fb43c9c777`）、x86_64 73,210,264 B（`f3f31052dcc120e2f914e2fc003de93a07d2839504f502d53760ebf7b45d9077`）、`SHASUMS256.txt` 195 B、`rollout.json` 35 B，远端 digest 三方一致，解包/签名/版本/架构校验通过；差量包未构建（可选资产，客户端回退全量）；闸门回执 `fbc12b5f`（releaseBuild passed，4 条警告非阻塞；smoke **48/48**；harness/190/agentEval/perf skipped 默认）；harness **7835/0**、`check-rust.sh` 全过（extract 53→60）、Rust 60 测试；定向：`workflow-webhook` 31/31、`filter-lists-custom` 18/18、`agent-site-policy` 12/12、`notification-actions` 13/13、`video-audio-mixer` 30/30、`image-ora` 21/21、`docx-textbox` 15/15、`sidecar` 71/71；回归：workflow-params/vars/assert、webhook-trigger/replay/signature、video-audio-fx 23/23、DOCX 六套件等通过。`release/v0.9.29` 已 ff 合回 main 并推送；⑩ DPP 一致性检查 13 适配包通过（本版无 DPP 核心变更）；⑪ Website 版本号/llms/sitemap 已随发版提交同步，线上部署为手工步。详见 `docs/ROADMAP-0.9.29-PLAN.md` |
| 0.9.28 | 跑得稳 · 对得真 · 管得全 | 工作流 2.3：输入参数 + 步骤重试/超时（旗舰）；网页纯文本缩放；MCP 提示与资源工作台；Webhook 2.0 时间戳防重放 + 多密钥轮换宽限；调色 3D LUT 烘焙导出 + 跨片段批量复用；PDF 视觉对比；批量 EXIF/隐私清理；Rust `.fb2` + 扁平 ODF `.fodt/.fods/.fodp` 提取 | **已发版（2026-12-16，tag `v0.9.28` → `3f332630` / 构建 669；本地双架构构建上传，无云端 run）**。`scripts/release.sh 0.9.28` 从 main 建 `release/v0.9.28` 冻结并推送；本地 `release-local.sh` 用稳定证书 `Desire Local Signing`（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）签名上传并回验：arm64 69,638,162 B（SHA-256 `83b39535687b696ac2fff66e30f9b6ca6ffabbb9dd1f1c2ce3b82e8cc663d0a8`）、x86_64 72,831,659 B（`fe5d2b66a68e5adb894b6240fe86b264634246b46c2bf4f47ad6f2ffa55f14ca`）、`SHASUMS256.txt`、`rollout.json`，远端 digest 三方一致；差量包未构建（可选资产，客户端回退全量）。闸门回执 `1a8c3bf9`（releaseBuild 零警告 + smoke **48/48**；默认 harness/190/agentEval/perf skipped）；本地轨道第一次因 `/private/tmp` DerivedData 的 CoreML 沙盒权限 513 改 home DerivedData 后零警告通过；首回执 smoke 失败因 `launch-hermetic.sh` 按 `.app` 目录 mtime 误选旧 x86_64 产物，已修 `0911084a`（按可执行文件 mtime）并重跑。harness **7726/0**；定向：`workflow-params` 21/21、E97 49/49、`webhook-replay` 25/25、`text-zoom` 15/15、`mcp-catalog` 19/19、`video-lut-export` 17/17、`pdf-visual-compare` 12/12、`image-batch-exif` 13/13、`sidecar` 66/66；Rust `check-rust.sh` 全过（extract 46→53）；回归 `webhook-signature` 20/20、`webhook-trigger` 14/14、`task-conditions` 15/15、`mcp-edit/oauth/reverse`、`site-settings-center` 14/14、`pdf-compare` 15/15、`video-alpha-export` 12/12、`video-frame-export` 17/17。`release/v0.9.28` 已合回 main 并推送。⑩ 本版无 DPP 核心变更（一致性检查通过）；⑪ Website 版本号/llms/sitemap 已随发版提交同步，线上部署为手工步。详见 `docs/ROADMAP-0.9.28-PLAN.md` |
| 0.9.27 | 串得起来 · 找得回来 · 签得可信 | 工作流 2.2：跨标签页 + 页面变量（旗舰）；会话归档浏览与恢复；Webhook HMAC 签名校验；阅读器自定义配色；透明画布 + ProRes 4444（Alpha）导出；PSD 16-bit 导出往返；PPTX legacy 批注读写；Rust `.vsdx/.vsdm` 提取 | **已发版（2026-12-16，tag `v0.9.27` / `28243a52` / 构建 668；本地双架构构建上传，无云端 run）**。云端 run `49565308290`/`49579829916` 因 GitHub hosted `xcode-27` runner 容量不足被取消，按用户决定改本地 `scripts/release-local.sh` 构建上传：arm64 69,223,909 B（SHA-256 `8bda179e2907aaf30030bdfb73475265c45cc2638686abfa792bfe77c988b4c5`）、x86_64 72,387,904 B（`069e341bf6fcfdfac4f3180fc4b6896a0bfc3d0182bd480bf287d06e246ec50a`）、`SHASUMS256.txt`、`rollout.json`，远端 digest 三方一致；app+sidecar 用原稳定证书 `Desire Local Signing` 签名（certificate root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`；首轮 ad-hoc 包导致旧版自动更新报签名失败，已删除并用旧证书重签重发，本地签名身份保存在 `~/.config/desire-signing/env.sh`）；发布包 arm64 冒烟 **48/48**、解包+codesign+版本/架构校验通过；差量包未构建（可选资产，客户端回退全量）。闸门回执 `0735da0e`（Release 增量零警告 + 冒烟 48/48）；harness **7622/0**（静态闸门全过）；定向：workflow-vars 18/18、archive-browser 18/18、webhook-signature 20/20、reader-colors 11/11、video-alpha-export 12/12、psd-16bit 11/11、pptx-comments 14/14、sidecar 64/64、E96 49/49；Rust extract 46 项；回归 workflow-flow 17/17、workflow-assert 17/17、workflow-edit 15/15、webhook-trigger 14/14、task-conditions 15/15、agent-find 16/16、archive-search 17/17、agent-json 22/22、video-frame-export 17/17、video-animation-export 16/16、video-pro-e2e canvas 39/39 / export 20/20、imagepro psd 4/4、pptx-image-crop 18/18、pptx-export-images 9/9、pptx-export 24/24、reader-typography 10/10。`release/v0.9.27` 已合回 main。详见 `docs/ROADMAP-0.9.27-PLAN.md` |
| 0.9.26 | 找得全 · 控得住 · 导得出 | 工作流 2.1 条件/循环（旗舰）；searchFiles 工作区搜索；任务触发条件表达式；通知历史中心；阅读排版自定义；视频帧序列导出；ImagePro 帧序列编辑；XLSX 20k 行；Rust `.xps/.oxps` 提取 | **已发版（2026-12-15，tag `v0.9.26` / `e28354a0` / 构建 667 / 云端 run `49508815278` 四作业全绿，publish success）**；tag 指向 release/v0.9.26，Release 资产含 arm64/x86_64 全量包与两份 delta zip，SHA-256 与 `SHASUMS256.txt` 一致。开发期提交：批 A `045c7421`、批 B `95432db0`、批 C/D `6177798c`、计划状态 `b40de93b`、回执 `6a09de0e`；release 分支提交 `4cad4f80`/`1fc728b3`/`e28354a0`。`release/v0.9.26` 已合回 main。详见 `docs/ROADMAP-0.9.26-PLAN.md` |
| 0.9.25 | 查得清 · 改得细 · 跑得稳 | 工作流 2.0：断言步骤 + 失败现场截图 + 运行历史（旗舰）；站点设置总览；技能版本历史与回滚；会话查找 2.1（正则/全词/大小写/字段）；任务运行历史 2.0（分类/提示词/上下文/重放）；PDF 对比审阅 + comparePDFs；PPTX 图片裁剪；视频片段导出 GIF/APNG；图层堆栈自动对齐旋转/缩放；动图逐帧延时保留与导出；Rust `.odp/.odg` 提取；工作台矮窗收口 | **已发版（2026-12-15，tag `v0.9.25` / `release/v0.9.25` head `1c73b733` / 构建 666 / 云端 run `49488250663` 四作业全绿）**；Release 资产含 arm64/x86_64 全量包与 delta zip；arm64 冒烟 48/48；门槛阈值修复 `a414752a`。harness **7433/0**（静态闸门全过）；定向 E2E：workflow-assert 17/17、site-settings-center 14/14、skill-history 13/13、task-run-history 13/13、pdf-compare 15/15、video-animation-export 16/16、pptx-image-crop 18/18、image-stack-autotransform 13/13、image-animated-import 12/12、image-stack 8/8、image-animation 9/9、agent-find 16/16、sidecar 60/60；Rust extract 41 项；Debug 零警告。详见 `docs/ROADMAP-0.9.25-PLAN.md` |
| 0.9.24 | 分得清 · 连得上 · 修得精 | 子代理/crew 角色化：人设 + 模型覆盖（旗舰）；会话查找 2.0（思考/工具参数结果/引用）；点击账本 + 存为工作流；Webhook 触发（回环 + 每任务 token 轮换）；后台作业时限设置进界面；视频去闪烁；动图导入为帧序列；表格结构编辑进查看器；DOCX 段落插入/删除；鼠标手势自定义 + 超级拖拽即开即用；平滑滚动；Rust `.emlx` + OOXML 宏/模板提取；顺延：⑤-2 GIF/APNG 导出、⑥-2 自动对齐旋转缩放 | **已发版（2026-12-15，tag `v0.9.24` / `380ce353` / 构建 665 / 云端 run `49424343002`，四作业全绿约 80 分钟）**：发布包 arm64 冒烟 48/48；SHA-256 与 `ditto -x -k` + codesign 核对通过。开发期提交：②-1 `144119c7`、⑦-1 `e20a2acf`、⑦-2 `942746ca`、①-1 `a1d95048`、④-1 `eaadc87c`、⑤-1 `a0e99088`、⑥-1 `d3c1fb2e`、④-2 `6b74a8cf`、①-2 `04e4b676`、②-2 `2c56044e`、③-1 `7bd15fc5`、⑫-1 `c0391dc4`。定向 E2E：agent-roles E92 55/55 + 7/7、mouse-gestures 16/16、webhook-trigger 14/14、video-deflicker 13/13、image-animated-import 7/7、background-limits 8/8、smooth-scroll 12/12、agent-find 8/8、click-ledger 7/7、docx-paragraph-ops 21/21；Rust 39 项。欠账：⑤-2/⑥-2 顺延（v0.9.25 已做）；任务编辑器 sheet/划词设置页等目检未成图；E90/E91 未写（v0.9.25 维持豁免）；网站发版日清单待发版执行。发版后 main 工作台修复随 v0.9.25 发布 |
| 0.9.23 | 挑得准 · 串得顺 · 收得全 | 回复多候选 + 并排对比（旗舰）；会话 JSON 导出/导入；定时任务每月/一次性 + 任务 DAG 多前驱；音视频联动片段 + 图片序列导入；矢量形状布尔；XLSX 条件格式写回；PDF 压缩（栅格/保文字）；划词动作自定义；阅读列表批量离线缓存；DPP 逐动作 deny；邮件附件落盘 + 保存工具；PSD/帧动画接 cropRect | **已发版（2026-12-15，tag `v0.9.23` / `70523636` / 构建 664 / 云端 run `49386264307`，四作业全绿约 98 分钟）**：云端双架构 clean 零警告；assets SHA-256 与 `ditto -x -k` + codesign 核对通过（arm64 `d817b6ff…`、x86_64 `0973e257…`、delta arm64 `68450522…` / x86_64 `af8ebf5b…`）；发布包 arm64 冒烟 48/48；闸门回执 `15e00273`（Release 增量零警告 + 冒烟 48/48；190 190/190、agent-eval 269/269）。**开发期提交**：②-1 `adc7626d`、②-2 `47ae99a1`、④-1 `c57ef4a0`、④-2 `f60e9948`、⑤-1 `623357c7`、⑤-2 `5dcc5b93`、⑥-1 `28e71031`、⑦-1 `e37eed67`、⑦-2 `dcc5eea9`、③-1 `5fdb7e10`、①-1 `ce4bf6e7`、⑩ `eaf138e6`、⑧-2 `ae9d360d`、⑫-1 `0e6ffb8e`。harness 7209/0；定向 E2E：agent-variants 51/51（E89）、agent-json 22/22、task-triggers 31/31+3 跳过（锁屏）、task-dag 15/15、video-linked-clips 17/17、video-image-sequence 11/11、image-shape-boolean 25/25、xlsx-conditional 18/18、pdf-compress 13/13、selection-actions 12/12、reading-list-cache 11/11、dpp-forms 19/19、image-crop 14/14、sidecar 58/58、email-extract 通过；Rust 38 项。⑧-1 已收口（2026-12-15 解锁补跑：agent-tool-toggle 16/16+5 跳过、job-triggers 12/12；目检修掉裁剪覆盖层/音频检查器裁切/PPTX 窄窗三项，提交 `36649d70`/`f6f55473`/`cf87fcef`）。欠账：v0.9.23 新面板/sheet 目检；E90/E91 可选；网站发版日清单 |
| 0.9.22 | 改得回 · 接得上 · 交得出 | 页面操作账本（跨导航撤销/重做，旗舰）；工具三态权限；消息引用；工作流事件触发 + 定时跑多步作业链 + 链步骤/重试/停链通知；PPTX 导出带图 + 查看器窄窗；XLSX 条件格式只读渲染；音频噪声门；非破坏裁剪；崩溃恢复提示 + 退出时自动清除；Rust mbox 提取器；可靠性：网络监控手势修复、本地化存量 214 键补齐、AppleDouble、前台守卫后台化；视频防抖 spike 判据不成立（顺延） | **已发版（2026-12-14，tag `v0.9.22` / `6e1dd400` / 构建 663 / 云端 run `49295820404`，四作业全绿约 52 分钟）**：云端双架构 clean 零警告；assets SHA-256 与 `ditto -x -k` + codesign 核对通过；发布包 arm64 冒烟 48/48。**此前开发期提交**：③-1 `d891ea38`、⑧-1 `8e73db33`、⑧-2 `036c28e1`、②-1 `ad4b9946`、②-2 `1c5c02ee`、③-2/④-1 `0273a6d4`、④-2 `3ff55f0f`、⑦-2/⑧-3 `3997af75`、⑦-1 `737708a0`、⑤-2 `e637b6d2`、⑤-1 spike `eb2e779e`、⑥-1 `94f04b07`、①-1 `c851722c`、①-2 `a3b67347`、⑧-4/⑧-5 `101b4fc8`、⑫ `42b1f40e`、⑩/⑪ `8a59c257`。harness 7066/0；定向 E2E：page-ledger 23/23、network-monitor-gesture 5/5、agent-tool-toggle 8/8+13 跳过（锁屏）、job-triggers 10/10+2 跳过（锁屏）、video-noise-gate 13/13、image-crop 11/11、pptx-export-images 9/9、xlsx-conditional 7/7、crash-recovery 13/13、clear-on-quit 12/12、email-extract 12/12、focus-loan 25/25（maxStrayMs <50ms）、dpp-forms 15/15；agent-eval E83/E84/E87 全过；Rust 35 项。欠账：锁屏跳过项、⑧-3/⑤-2/⑥-1 观感目检、⑦-1 写回、⑫-2 附件落盘、PSD/帧动画接 cropRect |
| 0.9.21 | 接着干 · 管得住 · 收干净 | 作业链看得见 + 从失败步续跑（旗舰）；工具逐个开关；拦截无手势弹窗（spike 先行；判据 (c) 不成立，设置默认关）；工作流步骤编辑器；音频降噪；帧动画导出；v0.9.20 留下的界面尾巴（PPTX 幻灯片右键菜单、PDF 涂黑副本/水印/打开密码入口、Markdown 查找替换条与字数）；DOCX 词句级格式；订阅关键词与任务时区；DPP forms 类型提示；Rust 字幕/ipynb/ics·vcf 三个提取器；可靠性：子进程等待有界、性能探针后台化、提醒/日历文件替身（MUSCLE4 不再跳过） | **全部落地**（2026-12-14；批次 A–F 完成，开发期只提交未推送）。提交：②-2 `adc30e30`、⑧-2 `f716a19d`、⑧-1 `e0dd11a7`、Markdown 偏移越界修复 `d44dc26b`、④-1 作业链 `1ad6170a`、退出挂起修复 `c47e601f`、②-1 工具开关 `18b410bd`、①-1 弹窗 `c3be7a38`、⑫ Rust 提取器 `c31ec697`、③-1 工作流步骤编辑 `6817372c`、⑤-1 音频降噪 `920fd960`、⑥-1 帧动画导出 `da3557ff`、⑦-2 DOCX 词句级格式 `ce4d8455`、④-2 关键词与时区 `1b9f2181`、⑩ 填表类型校验 `bb7278fc`。待用户说「发」再走发版闸门。详见 `docs/ROADMAP-0.9.21-PLAN.md` |
| 0.9.20 | 看得全 · 先商量 · 涂得净 | 通用跨源 iframe 工具（`listFrames` + 工具 `frame` 参数，旗舰）；挂起恢复收尾（前进列表不留空白页）；先计划后执行（计划卡 + 硬闸）；RSS/Atom 新文章触发任务；Video 场景检测；Image 自动对齐 + 堆栈合成；PPTX 幻灯片结构（复制/重排/删除/隐藏）；PDF 真涂黑/水印/打开密码；可选默认弹窗拦截、会话工作目录、音频降噪、帧动画导出、Markdown 工作台、DPP forms 类型提示、Rust 字幕/ipynb/ics·vcf；可靠性：H0 v0.9.19 验收欠账、H1–H5 读码确认缺陷、H7 发版闸门留痕 | **已发版（2026-12-13，tag `v0.9.20` / `5bf569e4` / 构建 661 / 云端 run `49081624979`，四作业全绿、80 分钟）**。闸门回执 `63344b2a`（Release 增量零警告 + 冒烟 48/48）；harness 6846/0、Rust 113 项；同一份代码上 190 全量 191/191（×4）、agent-eval 220/220、perf-probe 7/7（后台）；云端双架构 clean 零警告；发布包 arm64 冒烟 48/48，四个包 SHA-256 与完整性核对通过。**实际交付**：①-1 挂起恢复收尾、②-1 先计划后执行、②-2 会话工作目录、③-1 通用 iframe 工具（旗舰）、④-1 feed 触发任务、⑤-1 场景检测、⑥-1 自动对齐 + 堆栈合成、⑦-1 PPTX 幻灯片结构（核心 + 桥）、⑦-2 PDF 安全、⑦-3 Markdown 查找替换与字数（核心 + 桥）、H0–H7。**顺延 v0.9.21**：①-2 默认弹窗拦截、⑤-2 音频降噪、⑥-2 帧动画导出、⑦-1 的查看器入口、⑦-3 的 ⌘F 浮条、⑩ forms 类型提示、⑫ Rust 提取器、H6 外部命令超时收口。详见 `docs/ROADMAP-0.9.20-PLAN.md`（文末验收记录） |
| 0.9.19 | 切回来还是原页面 · 发得出文件 · 触发得了任务 | 挂起标签恢复根因修复（切回标签不再被 WebKit 终止内容进程）+ HTTP Basic/Digest 认证 + 按站点广告豁免；文件附件 + 会话级模型钉选 + 语义摘要不依赖备用档；页面撤销 v3；事件触发器 v1（文件夹 / `desire://`）；Video 音频处理链；Image 图层滤镜栈；XLSX 结构读写 + 文档内嵌图片（DOCX/PPTX）；可选 DPP 正确性修复与对账（⑫ Rust 提取器本版裁掉、顺延） | **已发版（2026-12-12，tag `v0.9.19` / `4cec7b56` / 构建 660 / 云端 run `48966366602`，四作业全绿、72 分钟）**。harness 6754/0、190 全量 191/191（调度后补跑）、发布包冒烟 48/48；agent-eval 188/190——E18 两条断言只认英文回执、实例跟随系统 zh-Hans，订阅→读取→退订行为经轨迹确认正确，测试侧修复在 v0.9.20 H0；perf-probe 未跑（需前台）。**验收欠账**：E77/E78/E22 扩展/`model-pin` 规划了未交付（v0.9.20 H0）；⑪ 线上站点待部署 0.9.19。详见 `docs/ROADMAP-0.9.19-PLAN.md` |
| 0.9.18 | 可逆的一步 · 写回的下一层 | 扩展后台事件唤醒队列 + 本地同形域名规则；长会话关键事实保全；页面编辑可逆 v2（contentEditable）；任务模板导入导出；Video 贝塞尔 rotoscoping；Image 矢量蒙版；PPTX 既有图片替换/主题色 + PDF 表单创建；可选 Rust HTML/MHTML 提取器 | **已发版（2026-12-12，tag `v0.9.18` / `1f451990` / 构建 659 / run `48853104901`）**。另修复用户实测：下载跨标签卡死、Google 误拦、搜索引擎切换/选中标识、挂起进程误报崩溃。harness 6569/0、190 191/191、agent-eval 190/190、perf 7/7、smoke 48/48；详见 `docs/ROADMAP-0.9.18-PLAN.md` |
| 0.9.17 | 普通网页也守得住 · 写回再进一步 | 下载安全检查（本地签名/隔离/压缩包内容）+ 扩展 commands/WebRTC 媒体捕获闸门；动态工具选择 v2（回合语义）；普通页面消费授权 + 破坏性动作围栏；常驻队列落盘 + 并发设置；Video 主体蒙版渲染/跟踪；PSD SoLd 写回；XLSX 图表写入 + DOCX 修订写入；可选 Rust RTF 提取器 | 已发版（`fbbfa151` / 构建 658 / tag `v0.9.17` / 2026-12-11；云端 run [48792250424](https://github.com/browser-rs/Desire/actions/runs/48792250424) 四作业全绿，14:39Z 发布）。harness **6430/0**；190 **189/191**（提醒 TCC 环境项）；agent-eval **190/190**；Release 冒烟 **48/48**、perf **7/7**（冷启动 216ms）、Release clean 零警告；定向 E2E 9 区全绿。**全量** arm64 65,926,424 / x86_64 68,782,103 字节；增量 6,721,049 / 7,671,851 字节；SHASUMS 四行与 GitHub digest 一致；rollout 100%。未验：②-1/⑥-1 无独立 E2E、Photoshop 真机、⑤ 真实人物观感 |
| 0.9.16 | 扩展兼容与日常收口 | 扩展 options/getURL/WAR + Safari Info.plist、content script 生命周期、AirPlay + WebRTC JS 开关；内置价目 + ad-hoc 成本预演、记忆档案写入/站点遗忘、pageAction 预览 + 事件载荷围栏；常驻多作业并发；Video 蒙版/主体抠像、PSD 调整层写回、XLSX 图表读取、PDF OCR 可搜索导出；附 T/G/N 报告缺陷收口矩阵 | 已发版（`53347c8c` / 构建 657 / tag `v0.9.16` / 2026-12-11；云端 run [48743977715](https://github.com/browser-rs/Desire/actions/runs/48743977715) 四作业全绿，17:37Z 发布）。harness **6304/0**；190 **190/191**（MUSCLE12 锁屏）；agent-eval **180/187**（E38–E40 锁屏 defer）；Release 冒烟 **48/48**、perf **7/7**（冷启动 535ms）、Release clean 零警告；8 区定向 E2E 全绿。**全量** arm64 65,738,334 / x86_64 68,597,388 字节；增量 6,745,469 / 7,714,256 字节；SHASUMS 四行与 GitHub digest 一致；rollout 100%。未验：主体跟踪/队列落盘/PSD Photoshop/AirPlay 真机 |
| 0.9.6 | 把“改”做到底 | xlsx 公式可见/可编辑（共享/数组只读）、PDF 表单勾选/单选/下拉、DOCX 脚注/尾注/超链接、多步表单值携带、成本预算 80/100% + 可选硬停、页面监视→提示词/模板/工作流、DPP 实时值与 Studio 采集、转场时长 + 音频交叉淡化、ImagePro 图层剪贴蒙版、Reader 翻译目标；可选：DPP Studio、DOCX 脚注 | 已发版（`b0119131` / 构建 647 / tag `v0.9.6` / 2026-12-09；云端 run [48225093495](https://github.com/browser-rs/Desire/actions/runs/48225093495) 四作业全绿）。190 全量 191/191（234s）；**真实差量** v0.9.5→v0.9.6 arm64 **6.72MB** / x86_64 **7.51MB**（全量 62.78 / 65.40MB）；四个资产 SHA-256 核对通过 |
| 0.9.7 | 可信与兼容 | Cookie 选项诚实化 + 追踪保护默认开、扩展权限清单/包校验和/签名/内置目录、Agent 记忆与会话按档案隔离 + 站点记忆开关、页面注入污点与敏感动作再确认、系统邮件草稿（绝不发送）、Now Playing + 媒体键、剪贴板图片粘贴为图层、Markdown 大纲/TOC；可靠性：更新前备份上一版 + 用户恢复入口、可发现性（`desire://capabilities`、onboarding 实时工具数、快捷键冲突）；可选：DPP 适配包供应链、DOCX 页眉页脚 | 已发版（`a57d6be7` / 构建 648 / tag `v0.9.7` / 2026-12-09；云端 run [48270953951](https://github.com/browser-rs/Desire/actions/runs/48270953951) 四作业全绿）。190 全量 191/191（214s）；**真实差量** v0.9.6→v0.9.7 arm64 **7.05MB** / x86_64 **7.89MB**（全量 63.11 / 65.75MB）；四个资产 SHA-256 核对通过。website 版本号已同步（部署需手动） |
| 0.9.9 | 关得掉 · 装得像 · 改得回 | 定时唤醒 v1（应用关闭后 LaunchAgent 唤醒隐藏实例跑 due 任务/页面监视）、PWA manifest 安装、访客窗口、Agent 档案定向开窗/开标签、Agent 表单编辑撤销、VideoPro 素材池持久化、ImagePro 自定义画笔预设、PPTX 表格单元格编辑；可靠性：更新 beta 渠道 | 已发版（`5dfcf855` / 构建 650 / tag `v0.9.9` / 2026-12-10；云端 run [48444804308](https://github.com/browser-rs/Desire/actions/runs/48444804308) 四作业全绿）。**真实差量**：v0.9.8→v0.9.9 arm64 6.95MB / x86_64 7.72MB（全量 63.6 / 66.3MB）；四资产 SHA 校验通过。定向 9 区 + 更新链路 47/47；**190/agent-eval/perf 未跑**（如实记录）。可选 DPP/Website 留 0.9.10 |
| 0.9.10 | 深度收口 | DoH（代理层）、会话输入成本预演、DPP 适配包每日自动检查、定时任务成本预演/预算预警、Video ducking 参数 UI + 导出预设分享、ImagePro 图层多选/对齐分布、DOCX 页眉页脚写回、AutomationServer 按域拆分（16,269 → 11,876 行） | 已发版（`dbc0aa0c` / 构建 651 / tag `v0.9.10` / 2026-12-10；云端 run [48477905769](https://github.com/browser-rs/Desire/actions/runs/48477905769) 四作业全绿）。8 项定向区全绿，harness 5850/0，Debug clean build 零警告，190 191/191（209s），agent-eval 186/186，Release perf 7/7（冷启动 459ms）；**全量** arm64 64.35MB / x86_64 67.10MB，v0.9.9→v0.9.10 增量包 7.19MB / 8.34MB；SHASUMS 与服务端 digest 一致 |
| 0.9.11 | 消费授权 | DPP checkout 订单摘要 + 单笔/日/月限额 + 本地购买账本 + 后台禁买；PSD 8-bit RGB 导出；VideoPro 多机位同步偏移/切换点/拍平；DOCX 表格单元格编辑；DPP 动作 undo；诊断上传到自建 HTTPS 端点 | 已发版（`10974989` / 构建 652 / tag `v0.9.11` / 2026-12-10；云端 run [48503061046](https://github.com/browser-rs/Desire/actions/runs/48503061046) 四作业全绿）。harness 5902/0，Debug clean build 零警告，定向 E2E 22/22；**全量** arm64 64.72MB / x86_64 67.49MB，v0.9.10→v0.9.11 增量包 7.77MB / 7.77MB；SHASUMS 与服务端 digest 一致；190/agent-eval/perf 未跑（如实记录） |
| 0.9.12 | 出站闭环 | sendEmail/MailBridge.send + 出站政策/账本/后台禁发；DPP send-message/submit 出站卡与远程结构化审批；VideoPro 多机位音频自动同步；PSD 连续组/蒙版导出；DOCX 表格结构编辑；PDF 表单批量填充；release rollout.json 灰度分桶 | 已发版（`9d2f67bc` / 构建 653 / tag `v0.9.12` / 2026-12-10；云端 run [48528695955](https://github.com/browser-rs/Desire/actions/runs/48528695955) 四作业全绿）。harness 5935/0，定向 E2E 16/16，Debug clean build 零警告，iOS 构建成功；**全量** arm64 64.90MB / x86_64 67.69MB，v0.9.11→v0.9.12 增量包 7.14MB / 7.21MB；SHASUMS 与服务端 digest 一致；190/agent-eval/perf 未跑（如实记录） |
| 0.9.13 | 关掉也能干 | 常驻 v2（逐工具检查点/副作用账本/跨进程租约/审批续跑）+ DPP 事件离线日志；直连下载跨重启续传；常驻作业中心；Video 关键帧曲线、Image 内阴影/颜色叠加/斜面与嵌入智能对象、DOCX 修订接受拒绝/批注只读、PDF 墨迹/注释 flatten | 已发版（`3fe947a1` / 构建 654 / tag `v0.9.13` / 2026-12-11；云端 run [48574061926](https://github.com/browser-rs/Desire/actions/runs/48574061926) 四作业全绿）。harness 6035/0，定向 E2E 26/26，下载 6/6，190 187/191（4 项 TCC 弹窗等待），冒烟 39/39，clean build 零警告；**全量** arm64 65.15MB / x86_64 67.96MB，v0.9.12→v0.9.13 增量包 6.33MB / 8.27MB；SHASUMS 与服务端 digest 一致 |
| 0.9.14 | 把常驻做成可证明安全 | 唤醒完成契约 + wake-request、常驻档案隔离、DPP journal 重试/死信/预算、通知脱敏；扩展目录更新 + nativeMessaging；退出时下载续传、Safe Browsing 默认开、Web App 通知；多机位时间码/漂移/转场手柄、图片外效果扩边、DOCX 批注写入、PDF 表单 flatten | 已发版（`c451a50c` / 构建 655 / tag `v0.9.14` / 2026-12-11；云端 run [48664564144](https://github.com/browser-rs/Desire/actions/runs/48664564144) 四作业全绿）。harness **6106/0**；定向 E2E：native 14/14、Safe Browsing 44/44、Web App 通知 8/8、wake 13/13、下载 7/7、DOCX 批注 15/15、PDF flatten 15/15、常驻进程级 13/13、下载资源变更 5/5；190 全量 186/191（4 项提醒/日历 TCC 需人点 + MUSCLE12 借前台，运行时显示器休眠/会话锁定）；冒烟 45/45；Debug clean build 零警告。**全量** arm64 65,307,797 / x86_64 68,124,689 字节；增量 6,100,898 / 7,921,726 字节；SHASUMS 四行与 GitHub asset digest 一致；tag 指向 `c451a50c` |
| 0.9.15 | 信任与分发 | 地址/支付卡 CSV 迁移；PWA display/theme + 手动拼写检查；渐进工具披露默认开；DPP 适配器 Ed25519 签名 + 信任/版本钉；跨回合来源污点；长任务无进展看门狗；多机位分段偏移 + 逐机位时间码 + 转场 ripple；图片链接智能对象/PSD SoLd + PSD clipping/blend 往返 + Merge Down 保留外效果；DOCX 批注线程 + 修订安全；PPTX 图片页读取/原样再导出/插入单图页；agent-eval E73–E76 | 已发版（`87fb57d8` / 构建 656 / tag `v0.9.15` / 2026-12-11；云端 run [48702782887](https://github.com/browser-rs/Desire/actions/runs/48702782887) 四作业全绿）。harness **6204/0**；定向 E2E：migration 7/7、spellcheck 7/7、dpp-adapter-signing 9/9、image-link 8/8、pptx-image 17/17、webapp-manifest 11/11、docx-comment 20/20；agent-eval E31/E72/E73–E75 **58/58**、E76 **49/49**、全量 **180/187**（E38/E39/E40 锁屏 defer）；190 全量 **190/191**（MUSCLE12 锁屏借前台）；Release 冒烟 **48/48**、perf **7/7**、Release clean 零警告。**全量** arm64 65,529,339 / x86_64 68,368,985 字节；增量 6,587,913 / 7,522,372 字节；SHASUMS 四行与 GitHub asset digest 一致；rollout 100% |
| 0.9.8 | 上下文与常驻 | 站点通知桥（运行期、按站点权限）、Mac 系统上下文摘要（日历/提醒/笔记 + 可选 Mail 收件箱只读）、Context Packs（跨标签/文件可复用包，按档案隔离，附着会话/定时任务）、常驻执行 v1（登录项+后台驻留+补跑汇总）、长任务恢复（中断作业可见/可 Resume）；专业：VideoPro 字幕样式整轨应用、ImagePro 文字样式预设、Office xlsx 日期/百分比/货币显示；可靠性：连续异常退出→恢复上一版、诊断一键邮件、桥路由清单校验 | 已发版（`46315019` / 构建 649 / tag `v0.9.8` / 2026-12-09；云端 run [48317338596](https://github.com/browser-rs/Desire/actions/runs/48317338596) 四作业全绿）。harness 5772/0、190 191/191（210s）、Release clean 零警告、perf 7/7；**真实差量** v0.9.7→v0.9.8 arm64 **6.61MB** / x86_64 **7.30MB**（全量 60.44 / 62.99MB）；四个资产 SHA-256 核对通过。website 版本号已同步（部署需手动） |
| 0.8.79 | 站点会学习 | 画像跳过测速、下载记录页、Studio 表单、适配器导出、滑窗直播、190 全量 | 已发布（619/a25849b0） |
| 0.8.80 | 心里有数 | 权限与隐私中心、密码/多档案、下载续传、提示词缓存、审批批处理、自评修订、Remote 控制帧、存储/锁屏、API 账号安全 | 已发布（620/172f9bad，2026-11-27） |
| 0.8.81 | 把承诺跑通 | 定时补跑、缓存前缀、审批预览/上限、修订 diff、Remote 标签/批量/ack/同步动作、任务链重试与继续、模板输出交接、下载窗口、设置搜索/Storage、iOS 账号只读 | 已发布（621/a19e84f6，2026-11-27） |
| 0.8.82 | 对得上 | 同步冲突采用本地/远端、加密密码导出/健康处理、支付卡、任务日历/运行历史/链恢复、失败诊断/通知动作、窗口总览、DB/镜像验证、无障碍标签 | 已发布（622/07b6bdf4，run 46064176048 成功，tag v0.8.82） |
| 0.8.83 | 顺手与可证 | 工具栏自定义、标签概览键盘、支付卡编辑、下载优先级、E34–E40、通知/链失败 E2E、双设备冲突 E2E、冲突审计、值守周视图、AX 走查修复、首次引导、iOS 账号契约 | 已发布（623/5cb7aed5，run 46082502303 成功，tag v0.8.83）；发版后补丁 60143489 = 存储页缺 SettingsContainer |
| 0.8.84 | 轻装上阵 | WebView 提速（懒建/守卫零 JS/page-perf/快照瘦身/后台退避）、内存管家、资源退避、Agent 资源工具、Doctor 性能体检、性能面板、perf-probe | 已发布（624/9809d276，run 46164183427 成功，tag v0.8.84）；发版后补丁 37e12e25 = What's New 语言码 |
| 0.8.85 | 真功夫 | 批 1–3 专业内核：回归套件（64/64）、色彩管线 16 位 P3、HSL/色阶/分离色调、混合 24、调整图层、矢量形状、.desimage 工程、⌘T 手柄、画笔引擎、撤销脏矩形补丁 | 已触发发版（29a2c14d/build 625，run 46206028347，2026-11-29） |
| 0.8.86 | 看得见 | 智能选区（主体/色彩范围/亮度范围）、人像工具、画质增强（超分/文档增强）、工作区（多检查器/胶片条）、Agent 契约+capabilities、自然语言选区、lookImage mask、动作录制回放、批量对比图、评估 E47–E48（E45/E46 由 `imagepro-e2e.py` 节覆盖）、96MP 笔速翻倍、涂抹、PSD 导入/RAW spike | 已触发发版（c2c53405/build 626，run 46246450674）；发版后补：涂抹+PSD+选区回显+E47/E48（套件 100/100） |
| 0.8.87 | 端上翻译 · 日常入口 | 系统 Translation 整页翻译（零 token/离线，替换 Google 挂件）、语言对回退、术语表/缓存按引擎、划词本机翻译、地址栏搜索引擎关键字、Agent/批量文档端上翻译、E49–E51 | 已发版（f15b0ee5/627，run 46272270258）；真引擎待语言包 |
| 0.8.88 | 精修与互通 | 选区/蒙版精修工作区、调整预设/文档快照、文字排版、打印/导出预设、批处理后台 Job、PSD 图层导入（8 位子集）、大图预热/草稿降频（96MP Release 6–15ms）、200MP 实测（RSS 8.7GB） | 已发版（8f4e2b8a/628，run 46311027288）；E52–E55 于 0.8.91 补写并首次实跑（`0df989a9`） |
| 0.8.89 | 专业剪辑 | 关键帧动画（transform/opacity/volume + 缓动）、调色/滤镜/LUT、标题设计器、音频归一化/ducking/速度曲线、代理媒体、导出编码预设与队列、标记/精剪、播放性能基线、Agent 契约/capabilities、E56–E59 | 已发版（9db24dee/629，tag v0.8.89，2026-11-30）；E56–E59 于 0.8.90 首次实跑通过 |
| 0.8.90 | 声画成片 | 工程画布、构图（fit/填充/镜像/裁切）、混合模式、图片片段、转场库 + 标题动画、定格/倒放/缓动、LUFS 响度、区间/分段导出、出片配方、`editTimeline` 补齐、4K 压测、评估 E60–E66 | 已发版（16c7e1fd/630，tag v0.8.90，2026-12-01）；画布菜单/构图检查器/转场胶囊/标题动画选择器/配方五个面未经用户目测 |
| 0.8.91 | 页面到成片 | 整页截图（PNG）、贴图、窗口捕获、GIF 录制、右键菜单补全与系统分享、出声标签中心、评估补洞（E52–E55、E41–E44 处置）与登记自检、旁路记账、讲解视频（网页 → 旁白 + 画面 + 字幕）、批量成片、素材互通、悬浮球能力盘、ImagePro 大图护栏、陈旧注释与死配置清理、Safe Browsing 评估 | 已发版（`dd5ebca4`/631，run 47419114850，2026-12-05）。分支 `feat/v0.8.91` 自 `23096168` 起 19 个提交，每个提交都做过独立干净构建 + harness；12-05 前台回归后修掉右键菜单回归、白板落板目标、悬停预览唤醒懒建标签，并让封闭实例的下载落 dataDir；发版前复跑：capture-e2e 全量（93 项，仅屏幕录制权限一项失败）、perf-probe 7/7（Debug 口径）、190 一轮 82 项通过（MUSCLE12A 因实例不在前台中止，其后未跑）。欠账转 v0.8.92：E11 / E67 定向复测、屏幕录制权限相关的窗口/GIF 实录、悬浮球与大图确认框的目测——实施记录、验收口径调整与目测清单见 `docs/ROADMAP-0.8.91-PLAN.md` |
| 0.8.92 | 接得上 · 防得住 · 测得动 | 跨设备 2.0（密码 / 支付卡 / 技能 / 模型档案同步、手机传任意文件、iOS 产物预览）、Safe Browsing（B 案）、回归基建（只认 Debug 实例、默认后台与借用-归还焦点、按改动定向）、桥输出不落主目录、后端本地开发栈、欠账复测与文档更正 | 已发版（`043da309` / 构建 632 / tag `v0.8.92` / 2026-12-05；云端 run [47493164595](https://github.com/browser-rs/Desire/actions/runs/47493164595) 双架构零警告 + Rust 门禁全绿） |
| 0.8.93 | 传得动 · 收得净 | 远程大负载收口（图片 / PDF / 整份产物经 blob + 帧预算护栏）、白板图片跨设备（`to=sync` blob）、客户端墓碑清理（90 天 + 每域 2000 条）、套件内借用前台（MUSCLE12）与无头档结论、DevTools 2.0 决策稿 | 已发版（`ebce549c` / 构建 633 / tag `v0.8.93` / 2026-12-05；云端 run [47501934757](https://github.com/browser-rs/Desire/actions/runs/47501934757) 双架构零警告 + Rust 门禁全绿）；欠账：execution-e2e 入口仍要求激活、按块前台 manifest 未做 |
| 0.8.94 | 更得省 · 留得住 · 用得上 | 更新包验签与版本判定、差量更新（CI 产包 + 客户端 bspatch + 可选资产回退）、更新入口与收尾（架构选择 / 横幅 / 字节进度 / 临时包清理）、白板图片引用落盘与续命、墓碑清理收尾（ebooks 域 + 15 域诊断 + 裁剪计数）、Web Inspector 入口、execution-e2e 按块借用前台、测试脚本清剿与冷启动口径 | 已发版（`4bc90162` / 构建 634 / tag `v0.8.94` / 2026-12-06；云端 run [47550026702](https://github.com/browser-rs/Desire/actions/runs/47550026702) 双架构零警告 + Rust 门禁全绿）。**首个真实差量包**：v0.8.93→v0.8.94 arm64 **4.7MB** / x86_64 5.6MB（全量 56.8 / 58.9MB，约 8–10%）；件 7 自动字幕转 v0.8.95（待语言包） |
| 0.8.95 | 装得起来 · 对得上 · 看得懂 | 推广位同步三处缺陷（墓碑落盘 / 清账 / 修改戳）、网页应用装进启动台（轻量启动器 .app）、更新链路收尾（定时复查 / 关闭跨重启 / 真实发布包演练）、视频自动字幕（端上转写 + SRT）、本地化补齐与覆盖检查、站点 JS 开关 + GPC、约定巡检、AGENTS 订正、应用内代理 | 已发版（`9a71702e` / 构建 635 / tag `v0.8.95` / 2026-12-06；云端 run [47571643751](https://github.com/browser-rs/Desire/actions/runs/47571643751) 双架构零警告 + Rust 门禁全绿）。**真实差量**：v0.8.94→v0.8.95 arm64 **5.6MB** / x86_64 6.5MB（全量 54.2 / 56.3MB）；真转写实测 2 条字幕（8.3 秒中文合成语音），并修了三处字幕条细节（强标点断句 / 标点处切分 / CJK 标点去空格） |
| 0.8.96 | 用得上 · 译得出 · 带得走 | 网页应用窗下载/上传/权限、应用窗弹窗与钓鱼防护与窗口位置、字幕列表与双语轨、字幕端上翻译、转写进度与讲解视频字幕、统一备份补全 8 域、会话置顶、Agent 工具补齐（控制台/下载控制/网页应用/语义历史）、GPC `Sec-GPC`、execution-e2e 按块前台 | 已发版（`f1ddfa6d` / 构建 636 / tag `v0.8.96` / 2026-12-06；云端 run [47591177768](https://github.com/browser-rs/Desire/actions/runs/47591177768) 四作业全绿）。**真实差量**：v0.8.95→v0.8.96 arm64 **5.6MB** / x86_64 6.2MB（全量 54.3 / 56.3MB）；界面清单待用户目测 |
| 0.8.97 | 端上 Rust 扩展 · 网络能力 | Rust 扩展宿主（取页/文档/监督器/本地代理/HTTPS 检查）、下载引擎（多段+校验和+暂停恢复）、Agent 网络工具、MCP 最小环境 | 已发版（`244f6629`/637，tag `v0.8.97`，run 47626922132 四作业全绿）；首次 run 47623096204 红在 CI 无 sandbox-exec，测试修复后重跑 |
| 0.8.98 | 网络语义收真 | 共享令牌桶 + 按主机节流、MITM 长连接/排除清单/Upgrade 502、下载跨重启续传、网络检查器、What's New 结构化与发版闸门 | 已发版（`eae07880`/638，tag `v0.8.98`，run 47688722322 四作业全绿）；真实差量 4.3 / 5.2MB |
| 0.8.99 | MCP 与工具链收口 | MCP 令牌入钥匙串 / 注解风险 / 工具开关 / prompts 面板 / OAuth 2.1、下载限速与完成动作、检查器按请求记账与行内动作、批量图片 / 页面 Markdown / readURLs | 已发版（`9119a2b0` / 构建 639 / tag `v0.8.99` / 2026-12-07；云端 run [47701239241](https://github.com/browser-rs/Desire/actions/runs/47701239241) 四作业全绿）。**真实差量**：v0.8.98→v0.8.99 arm64 **5.9MB** / x86_64 6.6MB（全量 61.2 / 63.7MB） |
| 0.8.100 | 连接的最后一公里 | WebSocket 真透传、请求/响应体捕获与 Copy as cURL、上游代理认证（Basic / SOCKS5）、MCP 富内容 / list_changed / 反向请求（sampling/elicitation/roots）/ 参数守卫、请求断点（allow/block/mock/header 改写）、页面资源 / 批量链接 / 朗读导出、网络检查器增强 | 已发版（`c1e6b439` / 构建 640 / tag `v0.8.100` / 2026-12-07；云端 run [47722910289](https://github.com/browser-rs/Desire/actions/runs/47722910289) 四作业全绿）。**真实差量**：v0.8.99→v0.8.100 arm64 **5.5MB** / x86_64 6.3MB（全量 58.6 / 61.0MB）。锁屏复验欠账：MUSCLE12 借前台、E38/E39/E40；首轮云端红在 Rust fmt，修后重跑全绿 |
| 0.9.0 | 委托闭环 | DPP 事件对象形态（text-change/去抖/阈值跨线）、断点体改写（含 body 转发丢字节修复）、MCP sampling 逐次审批与 roots 额外目录、档案删除清远端、使用模式徽标与标签栏拖文件、testAccounts 声明、适配器体检、审计 P2 批（SSE 索引/扫码登录）、更新抗限流 | 已发版（`87b6a414` / 构建 641 / tag `v0.9.0` / 2026-12-07；云端 run [47817102957](https://github.com/browser-rs/Desire/actions/runs/47817102957) 四作业全绿）。**真实差量**：v0.8.100→v0.9.0 arm64 **5.5MB** / x86_64 6.3MB（全量 58.7 / 61.1MB）。顺延：件 11 发版日墙钟瘦身、passkey（Apple 账号未续费）、件 10 余项 |
| 0.9.1 | 观察与账本 | 页面监视变更历史、跨标签查找片段、定时任务用量/日预算、DPP 事件决策流、缩略图缓存、解包超时与架构快照校正、审计修复批 | 已发版（`ea961603` / 构建 642 / tag `v0.9.1` / 2026-12-08；云端 run [47978392953](https://github.com/browser-rs/Desire/actions/runs/47978392953) 四作业全绿）。**真实差量**：v0.9.0→v0.9.1 arm64 5.1MB / x86_64 5.9MB（全量 58.7 / 61.1MB）。顺延：件 6 墙钟瘦身、件 8 passkey（Apple 账号未续费） |
| 0.9.5 | 改得放心 · 文件可撤 · 专业编辑补全 | 书签库重复扫描/合并、Office 写回进动作账本、表单先审后填可撤销、后台命令暂停/恢复、绿幕抠像、四角透视、PPTX 幻灯片/备注文字编辑、xlsx 按格保存保真 + 多表；可选：EML/MSG 附件名/大小 | 已发版（`2057309f` / 构建 646 / tag `v0.9.5` / 2026-12-09；云端 run [48182401174](https://github.com/browser-rs/Desire/actions/runs/48182401174) 四作业全绿）。**真实差量**：v0.9.4→v0.9.5 arm64 6.73MB / x86_64 7.47MB（全量 62.6 / 65.2MB）。190 最终 191/191；首轮因 rustfmt 门禁失败，修复后重跑全绿 |
| 0.9.4 | 改得动 · 救得回 · 会读数 | Site Data 分作用域、分屏配对、会话回收站、crew 账本续跑、选区就地改写、作业搜索/批量取消、示波器、字幕样式、裁剪拉直、路径文字、docx 编辑、xlsx 公式保留；可选：DPP 一致性 CI/画廊、Rust EML/MSG；发版前修悬浮球与 VideoPro 全屏侧栏 | 已发版（`8882c98c` / 构建 645 / tag `v0.9.4` / 2026-12-08；云端 run [48083993540](https://github.com/browser-rs/Desire/actions/runs/48083993540) 四作业全绿）。**真实差量**：v0.9.3→v0.9.4 arm64 7.17MB / x86_64 7.92MB（全量 62.3 / 64.9MB）。顺延：暂停恢复、EML/MSG 附件名、passkey |
| 0.9.3 | 七主题首版 | 下载队列跨重启、跨会话归档检索、离屏工作继承档案/容器、数据集快照差异、Smart Cut、Vision Auto-reframe、AI 蒙版/批量抠图 + 大图护栏、xlsx 写回、最小 PPTX（含白板导出）、Markdown 工作台；可选：DPP 更新检查、Rust odt/epub + clippy 门禁 | 已发版（`17ca2d8d` / 构建 644 / tag `v0.9.3` / 2026-12-08；云端 run [48035023729](https://github.com/browser-rs/Desire/actions/runs/48035023729) 四作业全绿）。**真实差量**：v0.9.2→v0.9.3 arm64 6.3MB / x86_64 7.1MB（全量 59.1 / 61.5MB）。顺延：件 8 墙钟、passkey、website 发版页 |
| 0.9.2 | 无人值守靠得住 | 作业队列恢复（忙碌不预占/跨 kind drain/重启对账）、DPP 自动停用恢复、下载队列真话、标签组跨重启、审批历史、归档回合可搜索/导出、MCP 生命周期、审计余项三件；增补：作业日志跟随、混合内容误报、DPP 逐动作放行清单、设置行窄窗、加载白块、前进后退组左缘 | 已发版（`ed1e8f6a` / 构建 643 / tag `v0.9.2` / 2026-12-08；云端 run [47995620344](https://github.com/browser-rs/Desire/actions/runs/47995620344) 四作业全绿）。**真实差量**：v0.9.1→v0.9.2 arm64 5.2MB / x86_64 5.9MB（全量 58.8 / 61.2MB）。顺延：件 8 发版日墙钟瘦身、passkey（Apple 账号未续费） |

<!-- 以下正文于 2026-12-12 恢复：提交 f967b063（2026-12-11）在更新版本总览时误删了其后全部章节。内容逐字节取自 `git show f967b063^:docs/ROADMAP.md` 第 80–5615 行；原文末的「近期版本索引」已并入上方版本总览，不再重复。 -->
---

## 0.6.1 — 收口与地基

**P0（发版必含）**
- Unreleased 存量全量交付（见起点盘点），发版走七阶段（CHANGELOG 已按段备好）。
- 白板增量渲染回归：追加/单块编辑时既有节点不重渲（E2E 断言渲染统计 `rendered`
  不随无关块重推）；拖拽排序手测路径文档化。
- Remote 预算降级的分级单测（22K 预算四级裁剪的纯逻辑进 tests/run.sh）。

**P1**
- Agent 面板聚焦竞态复查（面板聚焦/失焦与 deliveryTarget 的一致性，2026-09-24
  修过一轮，重组后复测）。
- 诊断导出补远程链路摘要（最近快照尺寸/推送失败计数——32KB 修复的可观测面）。

**验收**：七阶段全绿 + 白板/远程桥回归（wb5/wb6 fixture）全过 + 产品页版本四处同步。

## 0.6.2 — Agent 可靠性

**P0**
- ✅ **回合检查点/恢复 v1（提前交付，3f4303d）**：核心机制（turnActive 标志/
  面板继续放弃/resumeInterruptedTurn）此前已存在；本轮补齐**回合中检查点保存**
  （工具结果边界 flushSync，强杀最多丢一个执行中的工具）、桥 `POST /agent/open`
  （强杀后显式装载被中断的会话）与崩溃恢复提示。验收通过：强杀 → 重开 → open →
  resume → 最终回答产出、goal/answer/steps 轨迹连续。
- ✅ **多窗口 Agent 联动 v1**：会话列表跨窗徽标（哪个窗口装载/运行中）+ 右键
  「在新窗口打开」+ 桥 `/agent/windows` 补 conversationId/hasInterruptedTurn；
  顺带修掉 ⌘N/newWindow 静默失效（带值组 openWindow 需传真 UUID，nil 是 no-op）。
  验收通过：桥按 window 分别 send，双窗会话零串台、conversationId 独立。
- **崩溃恢复对话框**：启动时检测上次异常退出（(existing 已有会话恢复，补显式
  "恢复了 N 个标签/会话"提示与"重新打开"动作）。

**P1**
- Agent 面板聚焦竞态复查（deliveryTarget 一致性，重组后复测）。
- 定时任务可靠性：错过触发的补偿策略（app 未运行时错过的任务补跑提示）。

**依赖/风险**：检查点与 DiskStore 500ms 防抖的交互（强杀丢写窗口）——检查点写
走同步路径；多窗口联动与"面板单例"假设的冲突面（WhiteboardPanel 等单例面板要跟）。


## 0.6.3 — 浏览器①：标签页与导航

**P0**
- ✅ **盘点结论（2026-10-05）**：本清单多数项**已有实现**——标签搜索（⌘⇧A/
  tabSearch → TabOverviewView）、最近关闭恢复（recentlyClosed 栈 + ⌘⇧T +
  菜单项）、hover 地址条（hoverLink 消息 + 链接预览条 R2-11）、挂起策略
  （60s 巡检 + 音频/无痕/固定豁免 + `suspendAfterMinutes` 设置 UI + 内存压力
  源）。真实增量收窄为：**站点静音劫持升级（✅ 本版交付）**、Agent 操作豁免
  （✅ 本版交付）、垂直标签栏、后台打开偏好。
- ✅ **垂直标签栏（2026-10-05）**：设置开关（General「Vertical Tab Bar」）——
  全高侧栏（HSplitView 可拖、宽度持久化）、固定/普通分区、组色点、静音/播放
  状态、拖拽排序（onMove）、右键动作集同源；窄窗自动收成图标列；站点整屏时
  随 chrome 收起。截图目视 + `/state` 顺序一致断言通过。
- **"在后台打开"偏好**：⌘点击/中键默认后台开（设置项），中键现状保持。

**P1**
- 跨窗口标签拖拽合并（TabTransfer 已有底层，补交互闭环）。

**依赖/风险（WebKit 边界，诚实口径）**：WKWebView **无公开的单标签静音 API**——
站点静音走 documentStart 注入劫持 `audio/video.muted` 属性方案（对 Shadow DOM
深处的播放器可能漏），spike 先行、文档写明局限；音频播放检测用注入 hook 播放
事件（同一管线，一并 spike）。

## 0.6.4 — 性能优化

**P0**
- **渲染进程崩溃自愈**：WebContent 进程崩溃（Debug+视频页有过 SIGSEGV 前科）
  目前表现为白屏——`webView(WebContentProcessDidTerminate:)` 自动重载 + 状态
  提示条 + 会话内表单不保（如实标注）。验收：注入崩溃 → 2s 内自恢复可见提示。
- **标签自动挂起策略升级**：手动/容量驱动升级为内存压力 + 时长双阈值（可配），
  固定标签/播放音频/Agent 正在操作的标签豁免，挂起/唤醒事件进 DevTools。
  验收：开 30 个标签触发压力 → 非豁免标签挂起、点击即恢复。
- **大页面守护**：单标签内存超阈值挂起 + 通知（无公开 per-tab 内存 API——用
  挂起策略驱动的代理指标：DOM 节点数/历史导航深度，诚实口径写进设置页）。
- **启动深化**：启动分段打点常驻化（当前 632ms 基线），设置页"性能自检"报告
  （启动分段/挂起计数/最近崩溃）。
- **性能预算 CI 化**：启动 ≤700ms 与流式主线程卡死计数进入 CI 门禁（探针手法
  已有：`pending main thread dispatch stuck` 计数）。

**P1**
- 后台标签能耗审计（定时器/动画的后台节流盘点，WebKit 层为主，应用层补齐
  自家 Timer——悬浮球轮询、同步防抖等自查）。
- 流式渲染回归集固化（40KB 流式探针进 CI，防退化）。

**风险**：性能预算 CI 在 Actions 上抖动（macOS runner 10 倍计费且噪声大）——
预算门禁跑本地模式（release.sh --ci local 同路径）。


## 0.6.5 — 浏览器②：信息管理

**P0**
- **历史聚类时间线**：按域/主题聚合的天级时间线视图，"当天轨迹一键回放"为
  会话（复用会话恢复）；本地检索已有 BM25 打底。
- **书签管理大修**：批量编辑（多选移动/删除/打标签）、去重向导、死链校验
  （Agent 批量任务驱动，校验报告进白板）。
- **跨标签页搜索**：在全部打开的标签中找词（复用标签搜索浮层管线 + 页内
  find 注入），结果列表点击跳转并高亮。
- **site search 关键字**：地址栏 `gh rust` 式站点搜索（关键词 → 搜索引擎
  URL 模板，设置页管理）。

**P1**
- 阅读列表离线全文缓存（Reader 管线复用，离线可读）。
- 集中搜索入口（⌘⇧F：跨历史/书签/打开标签统一搜索）。


## 0.6.6 — 浏览器③：阅读·隐私·媒体

**P0**
- **TTS 朗读**：Reader 模式内"朗读本文"（`AVSpeechSynthesizer` 端上合成，
  零费用），语速/ voice 可选、朗读中进度高亮跟随、悬浮控制条。验收：中文
  长文朗读断点续读、切标签暂停。
- **划词工具条**：选中文字浮出轻工具条（搜索/复制/翻译/问 Agent/加入白板），
  定位选区 rect（JS `getBoundingClientRect` 上报），与右键菜单项并存可配。
  验收：五动作各通其既有管线，浮条不遮选区。
- ✅ **隐私仪表盘点盘（2026-10-05）**：拦截统计**已存在**——AdBlockStatsStore
  （total/today/perDomain/recent）+ AdBlockPanel（大数字/Top 站点/最近事件）+
  菜单（工具 → Ad Blocking Stats）+ 桥 /ads/stats。**平台限制**：WKContentRuleList
  无拦截回调 API，EasyList 内容规则的拦截数无法精确计数（诚实口径，除非未来
  走 JS 近似扫描）。增量 = Cookie 弹窗自动处理（见下）。
- **Cookie 弹窗自动处理（轻量版先行）**：cookie-banner-guard.js 按已知 CMP
  词表（OneTrust/CookieBot/cookie-banner/gdpr 等关键词）识别弹窗与按钮，
  按用户偏好自动点击"拒绝/接受"；设置三档（关/全拒/全受，默认关）；
  命中走提示条通道。
- **视频速度控制**：页面内视频悬浮控制（0.5–3x、快捷键步进），注入管线
  复用（页面世界 user script + 悬浮 UI）；与 PiP/全屏共存。

**P1**
- **per-site 强制暗色**：CSS filter 方案（`invert(1) hue-rotate(180deg)` 调优 +
  图片/视频反滤），标注已知瑕疵（阴影/半透明失真）；与系统深色联动。
- **DoH（DNS over HTTPS）**：诚实口径——WKWebView 网页流量走系统解析，
  应用内 DoH 只覆盖自身 URLSession（同步/下载/Agent 取数）；设置页写明
  覆盖范围，网页级 DoH 列 spike（NetworkExtension 侵入性评估）。
- 系统媒体控制集成（Now Playing 信息与播放键接管）。

**依赖/风险**：强制暗色与站点自适配冲突面（双暗化）——默认关、per-site 记忆；
Cookie 处理误伤登录流程——白名单 + 可回滚（AI Auto-Clean 同款豁免范式）。

## 0.6.7 — Agent 成本与检索

**P0**
- ✅ **旁路成本归账（2026-10-06 交付）**：crew/critic/标题/记忆整理的 token 记到会话（挂消息或会话级
  汇总字段），成本页区分"主回合/旁路"。验收：一次含标题生成与 crew 的回合，
  `GET /agent/stats` 总量 = 主回合 + 旁路。**实现**：旁路逐笔（种类 + 实际模型）挂尾助手消息
  的 `bypassUsage` 数组随会话落盘，`AgentUsage.of`/`UsageStats.derive` 按各笔自己的模型定价，
  统计页与 `/agent/stats` 给 `bypassTokens`；crew 此前已由系统备注归账。
- ✅ **成本感知路由 v1（2026-10-06 交付）**：偏好里可选"旁路调用用便宜模型"（默认关）；标题/记忆整理
  走指定档。验收：假端点断言旁路请求的 model 字段。**实现**：设置 → AI「Bypass Calls」选择器 +
  桥 `/ai/bypass-profile`（评估 E7 断言 fixture 收到的标题请求 model = 旁路档案模型、主回合不变）；
  评审档案（criticProfileID）语义独立保留。

**P1**
- ✅ **向量记忆 spike（2026-10-06，结论：不可行）**：`NLEmbedding` zh-Hans 句向量
  存在（640 维）但区分度不足——原始余弦挤在 0.93–0.98、均值居中后改写/无关仍重叠，
  查询→事实 top-1 仅 1/4（BM25 同池 3/4）。结论与重测触发条件写进
  docs/VECTOR-MEMORY-SPIKE.md（探针入库 tools/vector-spike/，Apple 更新资产后可复测）；
  0.7 向量记忆不按此路径立项，BM25 保留。
- ✅ **评估集扩面（2026-10-06，E8 白板契约已进）**：E8 一条消息 10 个调用按序驱动
  whiteboard 全部 action——成功文案、Error: 契约分支（越界/缺参/移动越界）、读板
  闭环（编辑后 get 读回新内容）、screenshot→evidence 引用链（image 块零 base64 回传）。
  附带修掉真 bug：whiteboard 虽归 `.readonly`（免审批）但写共享板状态，曾被并入
  只读**并行批**乱序执行——现在顺序敏感的只读工具不进批（orderSensitiveReadonly）。
  剩余：多步工具链扩面随用例增量补。
- ✅ **工具结果摘要缓存（2026-10-06 交付，0.6.7 收官）**：超长工具结果在请求组装时
  替换为"头部摘要 + 重取句柄"——`getToolResult(callId, offset, length)`（readonly）
  按句柄读回全文/切片，落盘保持全文。验收：评估 E9 全链（20KB readFile → stub 遮住
  尾部哨兵 → 句柄尾部切片 → 哨兵可见）；纯函数进单测 harness（380 项）。

**依赖/风险**：旁路记账不得阻塞回合收尾（落盘纪律：收尾先保存）；成本路由
切换模型时 profile 语义（模型只属于服务）不破坏——复用 AIProviderProfile。


## 0.6.8 — 跨设备一致

**P0**
- ✅ **白板同步域（第九类，2026-10-06 交付）**：`whiteboard` 域进 sync（块为结构化 JSON，E2E 套路
  现成：FlatSyncMerge/墓碑/游标）；类目开关默认**关**（板属个人创作，默认仅本机）。
  验收：双设备 curl 直推 + 客户端合并断言；tombstone 语义与既有八类一致。
  **实现**：每会话一文档 KV 域（HMAC 会话 UUID + 整板密文）；image data URI 不随同步
  （占位符 + 按块 UUID 本地回填）；拉取侧跨设备删除用正向 HMAC 匹配——**八类平铺域的
  墓碑从未在拉取侧落地**（decryptItems 跳过 payload=NULL + 无匹配机制，真缺口，
  待补批次），白板域首个做对。单测 +12；服务端 E2E tools/wb-sync-e2e.sh 4/4。
- ✅ **Remote 完成通知（2026-10-06 交付）**：Agent 回合结束且手机端页面不在前台 → iOS 本地通知
  （app 被杀收不到是平台事实，快照通道在线即触发；不承诺推送）。
  **实现**：Mac 链路循环 busy→idle 沿 → controller lane `turnDone` 帧（标题+摘要）；
  iOS 收帧发本地通知（前台不展示 = 系统默认行为）；权限配对成功时懒请求。
  iOS 通知展示待真机实测（Mac 侧帧链路已过编译与协议审查）。
- ✅ **Remote 长会话不哑（2026-10-06 交付）**：快照分帧拉取（控制器按需拉更早消息，32KB 预算内分页）。
  验收：200 条消息会话在手机端可上翻到头。
  **实现**：`fetchEarlier`/`earlierMessages` 独立帧（20 条 ×800 字符）——快照每秒整体替换
  messages，更早消息在 iOS 走侧缓冲（去重、不参与替换、会话切换清空）。分批 UI 待真机实测。

**P1**
- ✅ **同步诊断页（2026-10-06 交付）**：设置 → Sync 增加"同步日志"（逐域最近成功/失败/冲突计数，
  LWW 输掉给条目级提示）。验收：人为制造冲突可见。
  **实现**：SyncStore 逐域累计 推送/拉取/冲突（UserDefaults 持久化）+ 待删墓碑计数
  （长期不为 0 = 该域同步持续失败的可见信号）；冲突行给最近时间 + clientId 尾段记号。
- ✅ **历史 tombstone 客户端 GC（2026-10-06 交付）**：本地 500 条滚动淘汰时对已同步条目落墓碑的内存占用
  收口（已有语义，补上限与诊断）。**实现**：pendingDeletions 超 5000 淘汰最旧（服务端 90 天 TTL
  收敛兜底）+ 同步日志"待删 N"可见。
- ✅ **平铺域拉取侧跨设备删除补齐（2026-10-06 交付，白板域交付时发现的真实缺口）**：decryptItems
  跳过 payload=NULL 的远端墓碑、本地也无正向 HMAC 匹配——设备 A 删的书签/快拨/阅读列表/历史
  条目在设备 B 不会被删。**实现**：四域 apply 合并后按正向 HMAC 落地墓碑（墓碑 ≥ 本地戳 → 删、
  本地新 → 留待复活）；书签树命中节点连整棵子树移除。白板域的匹配模式照搬。
  （快捷键域无删除语义，不涉及。）

**依赖/风险**：白板同步与"板属用户"边界——页面仍无权写（spec §5.1 不变）；
iOS 本地通知权限要懒请求（TCC 纪律）。

## 0.6.9 — 创作工具链（截图 · 白板 · 悬浮球）

**P0**
- ✅ **截图标注编辑器（盘点确认已存在，2026-10-06）**：截图后进入轻量标注（箭头/矩形/文字/马赛克），保存覆盖
  原格式；编辑器复用白板渲染面（Canvas 层）。验收：标注后导出 PNG 与预览一致。
  **盘点结论**：该能力早已随截图功能交付（捕获浮层内七种工具 + 调色板 + 撤销重做，标注烘焙进
  保存的 PNG）——路线图列重了，本版不重复建设。
- ✅ **截图 OCR（2026-10-06 交付）**：Vision 框架端上文字提取（Live Text 关闭的决定不变——那是
  WebKit 自动浮层；这是显式 API 调用），结果一键复制/进白板 note。
  验收：中文/英文截图 OCR 准确率抽检；数据不出机。
  **实现**：截图浮层工具栏「识别文字」→ 选区 Vision 精确档（zh-Hans + en-US）→ 结果浮层
  （复制 / 进白板 note）。已用渲染已知中英文本的位图验收（两段全中）；UI 走查待用户。
- ✅ **悬浮球 v4：可定制触盘（2026-10-06 交付）**：2×2 触盘槽位可自定义（八个能力中选四：白板/
  总结/语音/翻译/截图/计划/自定义提示词 + Agent 对话），拖拽到球上 = 把链接/选区投喂给
  Agent（拖拽投递）。验收：槽位配置持久化、拖链接到球触发带上下文的回合。
  **实现**：BallCapability 目录（八选四 + 坏档回退 V3 布局，解码器进单测 harness）+ 设置页
  四选择器（同能力换槽 = 互换）+「自定义提示词」可编辑文本 + `dropDestination`（URL/文本
  双通道，悬停放大 + 强调环）+ `onSendPrompt`/`onScreenshot` 宿主钩子。拖拽/触盘走查待用户实测。
- **白板模板库**：面板"+"入口增加模板集（竞品对比/周报/流程复盘…），模板
  即预置块组合（本地 JSON，可导出分享）。
  ✅ **交付（2026-10-06）**：内置五套（竞品对比/周报/流程复盘/会议纪要/SWOT）
  一键追加成板；分享复用既有 .board 导入/导出，不另设格式。
- **DPP board 一键管线**：`pageExtract` 结果 → `whiteboard` 渲染的约定升级为
  一键（工具参数 `from: "extract"`），spec §5.1 语义不变（页面仍无权写板）。
  验收：demo news 页一条指令出图。
  ✅ **交付（2026-10-06）**：`from: "extract"`（说明 note + Markdown 表格，键并集
  排序/单元格截短/40 行封顶）；E11 全链验收（demo 商店 pageExtract → 一条指令出
  note+table 两块）。转换器纯函数进单测 harness（406 项）。

**P1**
- **白板快照定格（缓办，2026-10-06 评估）**：历史白板卡显示"当时的板"需要给每张卡
  一个"第 N 次变更"序号（消息挂序号或列表预计算字典），默认关的 P1 不值得引入这条
  脆弱关联；undo 栈（50 条全局、先变前快照）语义对不上卡片时机。需求再现时按
  "AgentMessage 挂 boardChangeIndex" 方案做。
- ✅ **白板演示模式（2026-10-06 交付）**：块逐条步进放映——面板工具条「演示」进入，
  复用同一双引擎渲染管线出单块 spec，←/→ 步进、Esc 退出。
- ✅ **悬浮球多显示器跟随（2026-10-06 盘点：天然满足）**：球是**主窗 ZStack 内的
  覆盖层**（V3 定稿形态，非独立面板），随窗口走——窗口在哪个屏球就在哪个屏；
  多窗时每窗各有一枚。无独立屏锚定物，无需额外代码。

**依赖/风险**：标注编辑器与 OCR 都在端上（Vision/Canvas），无隐私外流面；
悬浮球拖拽投递与既有 hitTest 穿透的交互要仔细（透明区域穿透 ≠ 投递区）。


## 0.6.x 全面复盘（2026-10-07，0.6.9 发版后）

十版规划全部交付或进入发布管道。逐版状态与遗留处置：

| 版本 | 主题 | 状态 | 遗留 |
|---|---|---|---|
| 0.6.1 | 收口与地基 | 已发布 | 无 |
| 0.6.2 | Agent 可靠性 | 已发布 | 无（检查点/多窗口/崩溃恢复全在） |
| 0.6.3 | 浏览器① | 已发布 | 垂直标签栏/标签搜索/站点静音/后台打开在码；hover 地址条经 hover-link.js 在码 |
| 0.6.4 | 性能优化 | 已发布 | **本复盘补**：启动预算门禁进 CI（CI 门禁 2s 挡退化/实测值打印；本机预算 700ms 不变）；"流式卡死计数"探针仍为手动手法，未 CI 化 |
| 0.6.5 | 浏览器② | 已发布 | 死链校验（书签大修项）走 Agent 任务报告的形态，无专项 UI——维持 |
| 0.6.6 | 浏览器③ | 已发布 | **DoH 未交付**（代码零实现）→ 移入不做清单：WKWebView 网页流量无法 DoH，app 自身流量的 DoH 收益窄；如做进 0.7 需先立 NetworkExtension 侵入性评估 |
| 0.6.7 | Agent 成本与检索 | 已发布（用户手发） | 向量记忆 spike 结论不可行已归档；E4 偶发挂起因未明（探针在位） |
| 0.6.8 | 跨设备一致 | 已发布 | 平铺域删除补齐 ✓；同步诊断页/墓碑上限 ✓；白板快照定格缓办（0.6.9） |
| 0.6.9 | 创作工具链 | 已发布 | 快照定格缓办（方案已记）；标注编辑器经盘点系已有能力（规划重复，已更正） |
| 0.6.10 | 页面控制+生态 | 已交付待发布 | App Intents 与跨源两切片在 Unreleased；Shortcuts 编排/跨源真实站点走查待用户 |

**横切缺口与处置**：
1. **性能预算 CI 化（0.6.4 补）**：launch→/state 墙钟进 ci.yml 门禁（CI 2s、打印实测；
   本机 700ms 预算不变）。流式卡死计数 CI 化维持手动（BIGSTREAM+日志计数探针手法在
   [[desire-testing-env]]），收益/抖动比不划算。
2. **平铺域拉取侧删除（0.6.8 补）**：四域已落地（正向 HMAC 匹配）——0.6.x 最大的
   既有行为缺口，白板域交付时暴露。
3. **切片三 ignore 按框架（盘点即达成）**：抽取/动作 JS 进所属框架执行后，各框架的
   ignore 声明随其声明生效——无需代码。
4. **文档一致性**：README 补 0.6.7–0.6.9 能力（OCR/悬浮球 v4/演示模式/创作工具条/
   App Intents/跨源 DPP）；产品页 featureList 更新与部署是发版手动活（提醒制）。
5. **评估资产**：E6 本地专属、E10/E11/E12/E13 本地专属（CI 上无 GUI/网络/多源前提），
   本地全量 = EVAL_E10=1 EVAL_E11=1 EVAL_E12=1 EVAL_E13=1；CI 口径 39 项检查。
6. **测试痕迹**：本地 dev 库存有 sync/wb 冒烟的一次性账号（wbtest*/wbe2e*/syncsmoke*）
   ——本地 dev 环境自清理，无生产痕迹。

**收口判定**：0.6.x 十版规划——功能面全部交付（DoH 一项按诚实口径移出不做的清单），
性能预算 CI 化以 CI 现实阈值落 gate。0.7 展望按既有记录执行（Android Remote/passkey 等
外部依赖项除外，跨源 iframe 已提前完成主体）。

## 0.6.10 — 页面控制与生态（双主题收官）

**页面控制 P0**
**Spike 先行（0.6.4 第一周，结论写进 docs/）**
- WebKit 下"真拦截"的可行域盘点：WKContentRuleList 的 redirect/header 动作边界、
  进程内代理（需信任 CA，侵入性高）、`URLSchemeHandler` 适用面。**结论驱动交付，
  不做假 UI**（网络节流若无真实现路径就明说"模拟"并标注）。

**P0（按 spike 结论裁剪）**
- ✅ **ContentRuleList 动态封装 v2（提前交付 694f2f9/ca3ee31）**：会话级动态规则
  （InterceptStore.sessionRules，不持久化、app 退出即消失）；Agent `networkRules`
  工具（add/list/clear）+ 桥 /intercept/session/* + DevTools Network 右键
  「Block This URL (Session)」。E2E：marker 法断言主框架拦截、/state 含
  suspended/domNodes。**spike 结论**：主框架 block 生效但导航静默终止（无委托
  事件，marker 法断言）；主框架 redirect 在本 WebKit 不生效（工具描述已标注）。
- **响应式收尾**：pixelRatio 覆写已随 0.6.4 交付（PixelRatioOverride）；
  剩余 = 响应式桥 bug（/responsive 杀 listener，根因 CGSize 进 JSON 已修
  30c39a3）后的 E2E 回归 + UA swap 时机验证。

**P1**
- DevTools Network 页签加"动态规则"入口（右键请求 → 拦截/重定向）。

**依赖/风险**：WebKit 每版行为漂移（全屏/VisionKit 前车之鉴）——所有拦截能力
默认关、按站点开；与视频广告拦截规则的热插拔代数机制兼容。

**生态 P0**
**P0**
- ✅ **DPP 逐动作审批（提前交付 a4dfe0f，2026-10-06）**：审批策略支持 per-(host, action) 记忆（"本站此动作始终允许"），
  与现有三级访问等级正交。验收：同站 A 动作免批、B 动作仍逐次。
- ✅ **DPP 检查器（提前交付 f70b046，2026-10-06）**：DevTools 增加页签——当前页声明树（views/actions/events）、
  最近解析与事件流、逐字段命中选择器高亮。验收：demo 商店页逐视图可展开。
- ✅ **白板单文件分享（提前交付 3e3ac52，2026-10-06）**：导出独立 HTML viewer（单文件内联块数据 + 按需提示加载
  vendored 引擎或离线降级为静态文本）。验收：导出文件双击在无 Desire 机器可读。
- ✅ **首启三步引导（提前交付 7bdfb95，2026-10-06）**：OnboardingFlowView 取代旧单屏——选模型（端上卡按
  availability 显隐）/ 隐私防护（真实 ContentBlockerStore 开关）/ 同步与个性化；全部可跳过，导航统一自适应
  footer，`finish()` 空输入不覆写既有档案。
- ✅ **跨源 iframe spike（2026-10-06 完成，结论：完整可行）**：三问实测全 Yes——
  用户脚本进跨源子框架（forMainFrameOnly:false，双世界）、子框架消息带 frameInfo 到达、
  `evaluateJavaScript(in: frameInfo)` 定向跨源框架读声明与 DOM。0.7 立项：声明聚合 +
  per-frame 提取（实现路径与两个时序注意点见 docs/DPP-CROSS-ORIGIN-SPIKE.md）。

**P1**
- ✅ **App Intents（2026-10-06 交付）**：暴露"打开 URL / 问 Agent（文本入、结果出）/
  截当前页到白板 / 启动定时任务"四个 Intent——Shortcuts.app 与 Siri 可编排
  Desire（AI 原生定位的系统级出口）。验收：快捷指令 App 里编排"早报"自动化
  （打开站点 → 问 Agent 总结 → 结果进白板）。
  **实现**：Features/Intents/DesireIntents.swift 四意图 + AppShortcutsProvider 四短语；
  问 Agent 的"结果出"按"新 assistant 消息 + 不再处理中"轮询收敛（5 分钟上限，与
  评估脚本同一判据）。全部类名进构建产物 Metadata.appintents（系统动作库可见）；
  Shortcuts 编排走查待用户（快捷指令 App 里搜 Desire 即见四个动作）。
- **首启引导**：三步（选模型：端上一键 / 填 key；开拦截默认档；配同步可选），
  每步可跳过；完成后落一个样例会话。
- DPP 文档站（website/dpp/：规范速览 + SDK 三行接入 + 在线校验器）。

**P1（双主题共用）**
- DevTools 轻量性能页签（long task/布局抖动计数可视化；flame graph 不做——
  Web Inspector 自带）+ Network 页签"动态规则"入口（右键请求 → 拦截/重定向）。
- 首启引导三步（选模型：端上一键 / 填 key；开拦截默认档；配同步可选），每步
  可跳过；完成后落一个样例会话。
- DPP 文档站（website/dpp/：规范速览 + SDK 三行接入 + 在线校验器）。



## 明确不做（0.6.x 内，含既定决策）

- **Web Push**：WebKit SPI 无公开路径（实测过，不再投入）。
- **白板自由画画**：白板 = 结构化数据渲染器的定位不变（自由画是无边记的活）。
- **内置 ffmpeg / yt-dlp**：外挂探测模式不变（Homebrew 路径探测；yt-dlp 同款
  待评估，不打包）。
- **重开 App Sandbox**：Agent 需要系统级执行能力，安全边界 = Hardened Runtime
  + 审批策略（AGENTS.md 立规）。
- **默认遥测/崩溃上报**：无用户许可不上传任何数据；诊断靠本地导出。
- **服务端全文检索**：E2E 加密下服务器不可见明文，检索只在端上。
- **DASH 直连**：Homebrew ffmpeg 无 dash demuxer（实测），不裸写 demuxer。

## 质量门（每版通用，延续既有纪律）

1. `xcodebuild clean build` 零警告（路径在 `warning:` 之前——grep 口径用
   `grep -E "warning:"`，增量构建不算数）；iOS 侧同口径。
2. `tests/run.sh` 全过（新增纯逻辑必须进 harness）；agent-eval 全过。
3. 发版只走 `scripts/release.sh`（七阶段）；CHANGELOG 条目随对应 fix 提交、
   只用 changelog.py。
4. 性能预算：冷启动 ≤700ms（基线 632ms）；流式 40KB 回答面板可交互（主线程
   卡死计数 0）。
5. 三语：新文案三键齐（zh-Hans 可键名回退，en/zh-Hant 必须显式）。
6. 安全复核：新工具面必须过审批策略矩阵（readonly/sideEffect/dangerous 定级）、
   新同步域必须 E2E 加密 + 墓碑语义。
7. 用户实测收口：UI 交付必须真截图目视（chip 吞卡的教训——数据链路绿 ≠ 看得见）。

## Backlog（按需提前，不占版本）

**浏览器长尾**
- 鼠标手势 / 超级拖拽（拖链到页面空白即开；可选装，默认关）。
- 双指滑动导航灵敏度设置；滚轮平滑滚动开关。
- 最小字号/默认字号/自定义字体（per-site 字体设置）。
- 启动行为选择（继续上次 / 主页 / 指定页集）；崩溃恢复对话框（区分崩溃与正常退出）。
- 下载限速/并发设置、媒体文件行内预览、拖拽下载到 Finder。
- 书签死链校验（Agent 批量任务驱动）；导入时去重向导。
- 搜索引擎关键字（地址栏 `gh rust` 式 site search）、集中搜索（跨全部标签找词）。
- 窗口级工作区（命名标签组 + 会话快照的组合，一键整体恢复）。
- 双语对照翻译模式（现有翻译升级：原文/译文对照排版）。
- 页面查找增强：全部标签页查找入口（配合标签搜索）。

**系统级 Agent 工具**
- 提醒事项/备忘录（EventKit/AppleScript，审批定级 dangerous）。

**其他**
- 阅读列表离线全文缓存（Reader 管线复用）。
- 应用内更新差量化（当前全量 zip）。
- 翻译引擎可插拔（系统翻译之外的端上模型翻译）。
- macOS 菜单栏快速入口（悬浮球之外的常驻形态）。
- 同步多档案（跨设备按档案选择性同步）。
- 标签页自动分组（Agent 依语义分组）。

---
---

# 归档：0.1.x → 0.3.x 规划（✅ 全部交付，原文保留）

## 版本总览（历史）

| 版本 | 主题 | 一句话 |
|---|---|---|
| 0.1.1 | Agent 可靠性 | 审批/定时任务全链路桥测，BUG-K 诊断 |
| 0.1.2 | 交互补漏 | savePage、密码提示条、下载通知节流 |
| 0.1.3 | 质量门 | CI 启动冒烟、启动性能基线、崩溃诊断导出 |
| 0.1.4 | 桥事件流 | SSE 推送替代轮询 |
| 0.1.5 | 桥自描述+安全 | `GET /` 端点索引、可选 token 鉴权 |
| 0.1.6 | MCP Server v1 | 外部 AI 直连驱动 Desire（核心工具面） |
| 0.1.7 | MCP Server v2 | 多标签/下载/审批联动，真实客户端联测 |
| 0.1.8 | 多窗口 Agent | 跨窗定位、并行任务 |
| 0.1.9 | 无人值守作业 | 运行历史、失败通知、重试策略 |
| 0.1.10 | 页面监控 | watch/diff/notify 预设 |
| 0.1.11 | 结构化提取 | 表格/列表 → JSON/CSV |
| 0.1.12 | 媒体流水线 | 嗅探+下载+ffmpeg 技能包 |
| 0.1.13 | 网络拦截 v1 | mock/改写（Agent 测试台） |
| 0.1.14 | 网络拦截 v2 | 真节流 + pixelRatio，响应式正名 |
| 0.1.15 | Agent 记忆与技能管理 | 记忆可查可编辑、技能导入/版本化 |
| 0.1.16 | 视觉与命令面板 | 全页/元素截图、⌘K 统一入口 |
| 0.2.x | 成熟弧线 | passkey、Profiles、WebExtension、自动更新… ✅ |
| 0.3.x | 智能体浏览器 | Tab Crew 并行作业、页面感知、WebExtension v2、同步… ✅ |

> 0.1.x–0.3.x 的逐条详细规划原文见 git 历史（本文件重写前的版本）；
> 0.4.x–0.6.0 的交付记录以 CHANGELOG 各版本段为准。


# 0.7 路线篇（2026-10-07 用户定稿）

> 用户拍板：**B（记忆检索升级）+ C（DPP 收尾）+ E（社区分享轻量）先行；跨平台
> （Android）明确不做**。在此基础上扩三条新主线：DPP demo 丰富扩展、悬浮球
> 功能扩充与展开动画设计、安全性多轮迭代、自研 DevTools 持续迭代。passkey
> 维持外部依赖观察。版本序列（每主题独立成版，安全性贯穿多版）：
>
> **✅ v0.7.0 已发布（2026-10-07）**——定稿主题**全部开发完成并入此版**：
> B 记忆检索 / C DPP 收尾 / 悬浮球 v5 / 安全两轮 / DevTools 首轮，另含发版途中
> 顺手修掉的三个真 bug（窗口挂载竞态、dppFrame 重复注册崩溃、回复徽章死代码）。
> **后续路线重新规划中**——当前未动工的只剩两项：0.7.E 社区分享轻量、
> 0.7.D passkey（外部依赖观察）。节奏 = 一版一发（用户立规 2026-10-07）。
>
> ### 随 v0.7.0 交付（按主题）
> - **记忆检索升级（B）**：阶段一 NLE 混合 ✗ 不达标（8/15 持平，结论驱动放弃）；
>   阶段二 bge-small-zh CoreML ✓（13/15 vs BM25 8/15，int8 22MB，向量主排 + BM25 降级）。
> - **DPP：demo 扩展 + C 收尾**：演示场 12 场景（feed/embed/widget 新增）、
>   审批卡与检查器跨源标注、spec/SDK 文档页（website/dpp/，生成器入库）。
> - **悬浮球 v5**：方向 A「绽放」展开动画 + 全 8 能力触盘 + 页面上下文菜单头 +
>   回复预览气泡 + 拖投动作选择 + 微交互精修（原型评审后拍板）。
> - **安全迭代两轮**：桥 Host/Origin 双闸、窗口标题消毒、下载名穿越收口、
>   插件 ext 身份绑定、DPP 名字消毒、MCP 工具描述声明；桥 token 定论不做
>   （全文：docs/SECURITY-AUDIT-0.7.4.md）。
> - **DevTools 首轮**：后台标签页记录（DevToolsRecorder）+ HAR 1.2 导出 +
>   桥 query 解析修复。
>
> ### 未动工 / 观察项
> - **0.7.E 社区分享轻量**：.board schema 版本化 + 导入信任提示 + 产品页
>   Gallery 页（静态零后端）；重社区功能明确不做。
> - **0.7.D passkey**：Apple private-key-credential entitlement 未批复，不动工。
> - **走查回归**：依赖网站部署（用户手动），部署后按走查结果立项。

## 0.7.A — Android Remote（**用户定稿：跨平台不做**——保留此节备查）
- Kotlin/Compose 从零建 `apps/android/DesireRemote`，对齐 iOS DesireRemote 的
  能力子集：会话列表/镜像对话/语音输入/审批与提问卡/白板帧。
- 复用服务端零改动（remote_inbox 双 lane + WS express 已是平台无关）；
  E2E 走 tools/api-remote-smoke.py 同一套（Android 端推送/拉取语义对齐）。
- 里程碑：M0 连接与配对（扫码）→ M1 会话镜像与对话 → M2 审批/语音 → M3 白板帧。
- 依赖：Android Studio 工程、一台安卓真机（推送与通知的走查）。

### 记忆检索升级（B）
- 阶段一 NLE 混合规则 ✗ 不达标、阶段二 bge CoreML ✓ 实装——交付摘要见上
  「随 v0.7.0 交付」；完整数据/结论/重测条件：docs/VECTOR-MEMORY-SPIKE.md，
  探针与转换脚本：tools/vector-spike/。

### DPP 深化收尾（C）
- 交付摘要见上；演示场走查依赖网站部署（用户手动）。

## 0.7.D — passkey 与 WebAuthn（外部依赖观察项）
- 前置：Apple 签发 private-key-credential 相关 entitlement（申请流程在 docs/，
  未获批复前不动工）。
- 获批后的范围：ASAuthorizationPlatformPublicKeyCredentialProvider 接入
  密码库（自动填充联动）+ Agent 场景的"登录态指引"联动。

## 0.7.14（已规划 · 2026-10-14 定稿）—— 集中搜索 + 查找增强

> 主菜：⌘⇧F 集中搜索（0.6.x 遗留 P1，Backlog 两次点名）。

**集中搜索（Search Everywhere）**
- ⌘⇧F 打开统一搜索面板：跨 **打开标签 / 历史 / 书签 / 阅读列表** 四源同搜。
- 结果分组展示（标签/历史/书签/阅读列表），高亮匹配片段；回车直达
  （打开标签 → switchTab，其余 → 新标签打开/恢复）。
- 搜索即输即滤（去抖 + 多源并发查询）；空查询显示打开标签作为默认结果。
- 预检口径：面板有桥端点（/search/everything?q=），四源结果结构化断言。

**页面查找增强**
- 全部标签页查找入口（Find in Page 的结果扩展到其他标签，配合标签搜索）。

**DPP 小项（随批）**
- forms profile 字段语义标注（data-dpp-field type=email/tel/date）。

验收口径：⌘⇧F 四源同搜且结果点击可达；查找增强不改变现有 ⌘F 行为；
全部走预检五闸门。

## 0.7.13（已规划 · 2026-10-12 定稿）—— 浏览器日常体验 + DPP 运维收尾

> 主题定稿：Backlog 里用户点过名的浏览器长尾 + DPP 评审遗留（#6/#9）+ 适配包日常化。

**浏览器日常体验（Backlog 提前）**
- 鼠标手势 / 超级拖拽（默认关，设置页可开；拖链到空白即开）。
- 搜索引擎关键字（地址栏 `gh rust` 式 site search）+ 集中搜索（跨全部标签找词）。
- 窗口级工作区（命名标签组 + 会话快照组合，一键整体恢复）。

**DPP 运维收尾（评审 #6/#9 + 存活度补全）**
- 规范拆分：normative 规范发布到产品页（dpp/spec），实现状态/E2E 留仓库文档。
- page_context 按 host 的注入开关（用户可整体关闭某站的语义注入）。
- 适配包 `lastVerified` 字段 + 设置页陈旧提示（存活度 #8 的展示面）。

**回归与走查**
- 悬浮球 v7 触盘/拖拽、适配包日常体验（v0.7.12 实测反馈修复通道）。

验收口径：手势/关键字有设置行与桥端点；工作区可跨会话恢复；quick-fixes 订阅
失效时设置页有手动刷新入口；全部走预检五闸门。

## 0.7.1（下一版 · 规划中）
> 范围待用户定稿后动工；候选如下（一版一发，不混装）：
- **社区分享轻量（原 0.7.E）**：.board schema 版本化 + 导入信任提示
  （宏/脚本类内容不进白板格式）+ 产品页模板 Gallery 页（静态零后端）。
- **走查回归**：网站部署后的悬浮球手感、跨源 DPP 真站、演示场走查问题修复。
- **DevTools 二轮**：面板能力扩展（开工前盘点再定具体项）。

**节奏**（2026-10-08 用户修订）：**累计一定量再发版**——单个主题不单独成版，
攒够一批（多个主题或主题+一批修复）打一个 tag。**后续路线重新规划中**——
待定方向（候选，非承诺）：DevTools 二轮、按走查结果立项的回归修复；
0.7.E 社区分享已随 v0.7.1 发布。

---

# 版本主题框架（2026-10-16 定稿；2026-12-08 扩充为七大主题；2026-12-17 增补运营能力为第八主题）

> **2026-12-08 用户扩充**：四个主题 → 七个产品主题，新增 ⑤ **VideoPro**、
> ⑥ **ImagePro**、⑦ **办公能力**；**2026-12-17 用户增补**：新增
> **⑧ 运营能力（Operations / Promotion，候选前缀 P）**——社媒/论坛/内容与账号
> 运营：账号身份与会话隔离、内容/素材准备、发布与回复审批、平台回执核验、
> 互动提及、指标/复盘/实验与运营工作区；复用 DPP、任务/工作流、VideoPro/
> ImagePro/办公产物，不另建平台脚本或任务引擎。运营红线：真实公开发布/回复
> 必须人工审批或明确授权且可核验，不刷量/不批量私信/不虚假互动/不绕过平台规则；
> 账号隔离不回落 Default；平台未验证不宣称 L3/L4；不新增同步域（沿既有
> promotion 域，跨设备字段先核服务端白名单）。既有运营专项见
> [运营能力审计](docs/OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md)、
> [运营系统设计与实施](docs/OPERATIONS-SYSTEM-PLAN.md)、
> [账号系统](docs/OPERATIONS-ACCOUNT-SYSTEM.md) 与
> [运营分支合入说明](docs/OPERATIONS-MERGE-NOTES.md)。
> 现在八个产品主题 = ① 浏览器基础能力 ② Agent 基础能力 ③ 浏览器 + Agent 融合能力
> ④ 浏览器替人干活的能力（通用定时/任务链/后台作业/研究/批处理；内容/账号运营归 ⑧）
> ⑤ VideoPro ⑥ ImagePro ⑦ 办公能力 ⑧ 运营能力。
> 两条贯穿性主题继续：⑨ **可靠性与质量**（每项新能力都进 execution E2E /
> tests/run.sh / 离屏快照三件套；发版走预检五闸门）⑩ **可发现性**
> （能力页/引导页自动跟上——新工具从 toolDefs 生成索引，能力页从注册表读取，
> 不需要手写清单）。每版在八个产品主题内取项（每个主题 1–2 项，不要求八块
> 等量；主题地图覆盖全部八个产品主题，每主题至少 1 项，容量不足显式记录裁剪
> 顺序），贯穿项随实现一起交。
>
> **可选轨道（2026-12-08 用户增补；不占八主题配额，每版视容量取 0–2 项）**：
> ⑪ **DPP 持续完善**——每版至少一次盘点（适配器契约 / Studio / spec+SDK /
> 网站文档 / 桥与测试），有则取 1 项，无则在规划稿记录"本版无 DPP 变更"；
> ⑫ **Website 定期更新**——每个 tag 发版跑站点检查清单（版本号 / 下载链接与
> SHASUMS / What's New 亮点与截图 / FAQ JSON-LD 同步 / sitemap / dpp spec 版本 /
> gallery+skills 索引 / llms.txt），每季度一次内容与 SEO/可访问性巡检；
> ⑬ **desire-tools（Rust 扩展）及时丰富**——每版至少 1 个新提取器/工具（随交
> sidecar-e2e 与工具目录登记）或明确"本版无"；Rust 改动推送后必须扫 CI，
> release 的 Rust 闸门与 CI 同口径（含 clippy）。
>
> **编号说明（2026-12-17）**：新增 ⑧ 运营能力后，原贯穿 ⑧/⑨ 顺延为 ⑨/⑩、
> 可选轨道 ⑩/⑪/⑫ 顺延为 ⑪/⑫/⑬；历史规划稿保留当时编号。
>
> **规划细则**（版本号、规划稿模板、验收矩阵、发版流程、文档维护）统一见
> [`docs/VERSION-PLANNING.md`](VERSION-PLANNING.md)。
>
> 版本节奏不变：一版一发（累计一定量再发）；发版时机由拄手择机决定
> （2026-10-15 授权）。

## v0.7.18 规划稿（分布四主题，各 1–3 项）

### 一、浏览器基础能力
1. **每站点缩放记忆**（Chrome 惯例）：手/智能体调过某站的缩放后，重开该站
   自动恢复（全局默认缩放仍可设）。现状：缩放有 4 处独立调用点
   （CommandDispatcher 菜单 / BrowsingActions / zoomIn·zoomOut·resetZoom /
   setZoom 工具），先收口成单一 setter 再接记忆。验收：桥 setZoom → 重新
   导航同站 → 断言缩放保持；不同站互不影响。
2. **标签组 UI 收口**：右键「重命名 / 删除组 / 移除出组」入口补齐（v23/v24
   已有智能体侧 rename/collapse；UI 缺改名入口），组名与折叠态在侧栏/标签栏
   一致展示。验收：AX 驱动重命名 → 断言 /tab-groups 变化。

### 二、Agent 基础能力
1. **朗读工具**：`readAloud`（当前页或指定文本，走既有 ReaderSpeechService
   TTS）/ `stopSpeaking`——"把这篇念给我听"目前智能体够不着（TTS 只挂在阅读
   模式 UI 上）。验收：E2E 工具调用后断言语音服务在讲/停了。
2. **会话预算与超支提醒**：给对话设 token 预算（UserDefaults，可桥配），
   用量达 80% 在面板状态行给一次提示、超 100% 不再静默继续（提示 + 可续跑）。
   逻辑进 tests/run.sh（复用 AgentUsage 口径）。验收：假端点定长回复把用量
   推过阈值 → 断言提示事件与字段。

### 三、浏览器 + Agent 融合能力
1. **`readURL`：离屏取正文**——不开标签读任意链接的正文（复用阅读列表的
   离屏装载管线；返回标题/正文/链接清单，封顶截断）。这是"批量读一下这几篇"
   与热点选题的地基。验收：E2E 对本地 fixture 页 readURL → 断言正文片段；
   离屏失败（离线/超时）走 Error: 约定。
2. **DPP 逐动作审批（per host + action）**（协议评审遗留）：同一站点同一
   动作授权一次后记住（与现有 per-(host,action) 策略同源），不再每次弹。
   验收：DPP E2E 扩展——授权后二次执行不再弹审批卡。

### 四、浏览器替人干活的能力
1. **网页数值盯梢（页面监视 v2）**：监视条目可标注"数值字段"（CSS 选择器
   或纯文本规则）→ 每次检查记录数值历史 → 阈值跨线/涨跌告警 + 面板迷你
   走势。电商价格、运营数据、库存三用。验收：fixture 页改价 → check-now →
   断言历史追加与阈值告警（通知分级照走）；历史/解析逻辑进 tests/run.sh。
2. **热点选题助手（内容运营）**：内置"今日热点采集"剧本（借 readURL 读热榜
   页 → 提炼 → `promotionSave` 成 idea 入库）＋ 桥/面板一键安排每日采集。
   验收：fixture 热榜页 → 断言生成选题条目（领域/来源链接带齐）。

### 五、贯穿（可靠性与可发现性，不占版本主题）
- 每项能力的 E2E/harness/快照三件套随实现一起交；CHANGELOG 照 changelog.py
  纪律；发版走 `tools/pre-release-check.sh` 五闸门 + `scripts/release.sh` 七
  阶段。
- 能力页/工具索引自动生成（toolDefs / MCP 注册表），新工具不手写清单。

## v0.7.25 — 手边的智能（就地智能 + 跨端收口）

> **实况（2026-10-20 收官）**：**八件全部交付**——旗舰**划词就地卡**、**workspace 同步域**、
> **每日简报**、**同步状态指示器**、**截图浮层分享卡**、**归档历史检索**（范围修正：E2E
> 加密否决服务端检索 → 客户端全量拉取解密；**生产真库 3/3**）、**OAuth 弹窗登录修复**
> （crates.io 真站登录成功）、**会话接力**（双窗探针 7/7）。**中断恢复经核实早已存在**
> （turnActive 落盘 + 面板继续/放弃条 + `/agent/resume` + 收件箱可见）——本轮补
> **9/9 手工中断会话探针**（open → 标志 → resume → 标志清除+回复；discard → 清标志不增消息；
> 清理干净），未新增代码。**待发版闸门**（app 代码变化多，套件必须重跑走新 gates+套件戳流程）。

叙事：把"要用的东西"放在手边——划词就地出结果（不再绕道 Agent 面板烧回合）、
跨端与跨窗口的资产补齐（标签组同步/全量历史可查/会话可接力/健康可见），
并给"无人值守"与"中断恢复"补上可靠性台阶。
现状盘点（2026-10-19 逐项核实）：划词条 6 动作在（解释/翻译**走整回合**塞进
Agent 面板）；同步九域（workspace 仅本地）；服务端历史专表 90 天 TTL 但**无
检索接口**；多窗口可点名投递但**会话绑死窗口**；同步健康只在失效时可见；
builtin 任务框架（v0.7.24）已有第一个（weeklyReport）；checkpointSave 只保
会话文本、**无回合级中断恢复**。

**旗舰：划词就地卡（解释/翻译不再烧回合）✅ 已交付（2026-10-19）**
- 现状依据：`SelectionAIBar` 已有 搜索/复制/解释/翻译/问Agent/高亮 六动作，
  但解释/翻译把整段文本塞进 Agent 面板开新回合——切换上下文、烧 token、
  结果落在别处；划词这个最高频入口与"就地"体验不匹配。
- 增量：就地悬浮结果卡——**旁路模型**（bypassPreferences 优先）**流式**输出、
  贴在划词处；卡上动作 = 复制/朗读/进白板/追问（追问才开面板并带上下文）；
  无 Key/失败优雅降级（提示 + 一键转面板）。词级输入给"词典模式"（音标/释义）。
- 验收：假端点流式探针（断言旁路调用、卡片文本、不产生会话消息）+ harness
  （卡片状态机/文本裁剪/词级判定纯逻辑）。

**主力件**
1. **workspace 同步域（第十域）✅ 已交付（2026-10-19，E2E 待）**：现状 = 九域已通、`WorkspaceStore`（标签组
   快照，Codable）仅本地；增量 = `SyncDomain.workspace` + adapter（collect/apply，
   savedAt LWW）+ 类目开关 + 桥；验收：harness（FlatSyncMerge 复用/编解码）+
   dev-server 双客户端 E2E。
2. **归档历史检索 ✅ 已交付（2026-10-19，范围修正）**：原“服务端检索”被 **E2E 加密**否决
   （服务端存密文、不可读）——改为客户端按需全量拉取+本地解密过滤（`searchHistory` 工具 +
   桥 `/history/archive-search`；**生产真库 3/3**）。现状 = 本地历史 500 条上限、服务端专表存全量（90 天 TTL）
   `SyncAPIClient.searchHistory` + Agent 工具 `searchHistory`（本地未命中回退
   服务端）+ 桥；验收：rust 侧 api smoke + 真 dev-server E2E。
3. **会话接力（多窗口互通）✅ 已交付（2026-10-20，双窗探针 7/7）**：现状 = 任务可点名窗口、工具带 window 参数、通知
   深链已通，但会话绑死窗口；增量 = 接力：把当前会话交给另一窗口接管（转移
   deliveryTarget + 面板跟随），桥 `POST /agent/handoff`；验收：双窗探针
   （A 发话 → 接力 B → B 收尾，A 面板如实清空）。
4. **同步状态指示器（可发现性）✅ 已交付（2026-10-19）**：现状 = 失效有通知+横幅（v0.7.24），常态健康
   无处可见；增量 = 工具栏尾/菜单栏快速入口的同步状态点（✓/同步中/⚠/未登录），
   点击进设置 Sync；验收：桥状态驱动 + 快照走查。
5. **每日简报内置流水线（第二个 builtin）✅ 已交付（2026-10-19）**：现状 = builtin 框架 + weeklyReport
   已通；增量 = `builtin=dailyBrief`：今日会话数/用量/收件箱/新记忆 → 会话备注 +
   routine 通知（可选上板）；纯确定性零模型调用；验收：桥探针（创建/触发/内容
   断言 + run 记录）。
6. **截图浮层分享卡（v0.7.24 欠账）✅ 已交付（2026-10-19）**：现状 = 网页分享卡在 ⋯ 菜单（整页首屏），
   截图浮层无入口；增量 = 浮层加"分享卡"动作：选区图 + 页标题/域名 +（可选）
   旁路摘要合成卡片；验收：浮层渲染探针（像素/尺寸断言）+ 桥。
7. **Agent 回合中断恢复（检查点/恢复 v1）✅ 已存在（2026-10-20 核实，9/9 探针）**：现状 = `checkpointSave` 只保会话
   文本、`AgentPlanStore` 按会话持久化、crew 有状态——**回合中途崩溃/退出后
   没有"继续"**；增量 = 回合级检查点（每步工具后落 {turnID, 已完成步骤摘要,
   计划状态}）；启动发现未完成回合 → 会话系统备注 + 面板提示条（继续/放弃）；
   继续 = 以检查点摘要重启回合（模型看到已完成步骤，不重做）；验收：harness
   （检查点编解码/摘要派生）+ 桥探针（模拟中断 → 重启 → 提示 → 继续收尾）。

**贯穿**：就地卡/指示器走截图与快照走查；服务端改动随下次部署机更新；全部
导出物过 `file`/尺寸三查。

---

## v0.7.26 — 精打细算（Agent 成本与路由）

> **实况（2026-10-21 收官）**：**九件全部交付**——旗舰**路由审计与失败回退**（既有
> RoutingProvider 上补 routeReason/强制云回退/桥状态；真端点 4/4）+ **预算可视化** +
> **划词卡成本入账**（+198 tokens 实证）+ **本对话成本明细**（模型×类型弹层；真端点 3/3）+
> **路由审计进轨迹**（真端点 2/2）+ **首启无主窗缓解**（场景关闭 SwiftUI 恢复；5/5 强杀
> 重启出主窗）+ **启动预算进 /state 与套件断言** + **定价编辑增强**（按档案分组 + 导入导出，
> harness 1095/0、桥 2/2）。规划期两次"已存在"教训见 [[desire-verify-existing-first]]。
> **待发版闸门**：app 代码改动多 + 套件新增启动预算断言 → 必须重跑套件。

叙事：Agent 跑得越勤，"花了多少钱、该花在哪"越要算得清。本版围绕**成本可见、
可控、可省**：让预算不再是一个只有工具能改的隐藏开关，让简单任务用便宜模型跑，
让每一分旁路开销都入账，并给"省钱"配上失败回退与审计。
现状盘点（2026-10-20 逐项核实）：成本单价表 + 统计页/轨迹页成本在（"有一笔没
定价就不给总额"口径）；旁路归账已覆盖 reflect/critique/title/facts/summary/guard；
**预算只有桥/工具/UserDefaults 能改、无任何 UI**（用户机器上因此留着 500 token
的遗留值无人察觉）；**无成本感知路由**；划词就地卡（v0.7.25）是唯一未归账的旁路
调用；启动阶段只有日志、无指标/断言。

**旗舰：路由审计与失败回退 ✅ 已交付（2026-10-20，真端点 4/4）**
- 现状依据（**修正**）：既有 `RoutingProvider`（providerKind=.routing）已按
  `RoutingDecision` 把简单文本回合路由到端上/ollama、复杂/工具回合留云，并有
  `via X` 标签——**缺口是审计、失败回退与可观测**（规划首稿"无路由"是漏查）。
- 增量（已落地）：`routeReason` 审计字段（消息级 + 桥透传）、自动路由失败**强制云
  重试一次**、桥 `GET/POST /ai/routing` 状态。
- 验收（已过）：真端点 4/4（routing 模式下回答正常、routeReason=via Cloud、
  lastProviderUsed 一致）；harness 1081 全过。

**主力件**
1. **预算可视化与控制 ✅ 已交付（2026-10-20）**：设置页新增"预算"卡片——
   当前档位/生效预算/本对话已用/80% 预警；**一键关闭（0）**与建议档位；状态行
   预算 chip 点击直达该卡；预算超限文案里给"调大/关闭"按钮（现在只有文字指引）。
   验收：桥 `/agent/budget` 断言 + 快照走查（窄宽度）。
2. **本对话成本明细弹层 ✅ 已交付（2026-10-21，真端点 3/3）**：状态行成本 chip 点开——按 **模型 × 类型**（主回合/
   子代理/旁路:X）分解本对话花费，数据全部从消息派生（AgentUsage 同源，不另算）；
   未定价模型如实标"未定价"、总额按既有 `≥` 规则。验收：harness 聚合 + 快照走查。
3. **划词卡成本入账 ✅ 已交付（2026-10-20，真端点 2/2）**：SelectionAssistService 的旁路调用补 onUsage → 记到会话
   内最近助手消息的旁路属性（与 title/facts 同路径）——v0.7.25 留的最后缺口。
   验收：假端点触发划词卡 → `/agent/messages` 里该回合 token 增长。
4. **路由审计进轨迹 ✅ 已交付（2026-10-21，真端点 2/2）**：每回合记录 {requestedModel, effectiveModel, routeReason,
   estSavedTokens}；轨迹页展示、桥可断言。验收：假端点两档模型对比 + 轨迹字段。
5. **廉价模型失败回退**：路由目标超时/HTTP 错误 → **主模型重试一次**并记录
   （省钱绝不换卡死）；两档都失败 = 正常报错。验收：假端点 500 探针断言回退与记录。
6. **定价编辑增强 ✅ 已交付（2026-10-21，harness 1095 + 桥 2/2）**：按当前服务档案列出模型 + 单价行（输入/输出）批量编辑、
   导入导出 JSON；现在只能逐模型手填。验收：桥 `/ai/prices` 往返 + 设置页走查。
7. **崩溃/强杀后首启无主窗（可靠性）✅ 缓解已交付（2026-10-21，5/5 强杀重启出主窗）**：`pkill -9` 后
   首启偶发"桥活着、tabs=0、无 Agent 会话"；**优雅退出后重启即恢复**（强杀跳过
   了退出路径的会话/窗口状态落盘）。产品侧需在启动后检测"无主窗"并自动补开一扇
   （恢复数据损坏时也要能起来）；本轮已验证的是**工具侧兜底**（预检/发版验证/
   套件启动器改为"tabs≥1 判据 + 优雅退出后重开"）。验收：强杀→首启必有一扇主窗。
8. **启动预算指标 + 套件断言（可靠性）✅ 已交付（2026-10-21）**：`GET /state` 暴露 launch phases
   （init/didFinish/firstWindow ms），套件断言首窗在预算内（阈值留观后再收紧）。
   验收：桥字段 + 套件新增断言。

**贯穿**：成本/路由相关文案统一走 `AgentUsage` 口径；快照走查窄/宽两档；
发版仍按"先验后发"checklist（预检含产物启动 + 套件一次）。

**遗留待办（随 dev-server 会话清理）**：workspace 域双设备 E2E、会话失效 401
实弹演练、报告流水线的触发步/备忘录实弹。

---

> 更远批次候选（不承诺）：白板同步域回顾、历史 tombstone 服务端 GC、
> workspace 同步域（需服务端发版）、跨源 DPP iframe、响应式 pixelRatio
> （WebKit 边界待再评估）、阅读列表批量摘要（readURL 落地后自然延伸）。


## v0.7.19 规划稿（分布四主题，各 1–2 项）

> 承接四主题框架（①浏览器基础 ②Agent 基础 ③融合 ④替人干活 + ⑤可靠性 ⑥可发现性）。
> 素材来自 Backlog 长尾与各专项评审遗留；发版时机由拄手择机（2026-10-15 授权）。

### 一、浏览器基础能力
1. **启动行为与崩溃恢复提示**：设置 › 通用新增「启动时」三选一——继续上次会话
   （默认，现行为）/ 打开主页 / 打开指定页集；**崩溃后首次启动**在面板顶部给一条
   可关闭的恢复提示（"上次异常退出，已按最近会话恢复 N 个标签"/"从空白开始"），
   把现在全静默的采纳过程亮出来。验收：桥改设置 → 重启 → 采纳行为切换断言；
   `/state` 带 `launchedAfterCrash` 与恢复来源字段。
2. **下载体验补件**（Backlog 长尾）：下载限速/并发设置 + 媒体行内预览。

### 二、Agent 基础能力
1. **备忘录工具（Notes）**：`addNote` / `listNotes` / `searchNotes`——AppleScript
   驱动 Notes.app（缺省建/用「Desire」文件夹）；risk = **dangerous**（写用户的外部
   App 数据，每次都显式确认）。验收：E2E 建一条带标记的笔记 → 列表读回 → 删除
   收尾（只动自造标记，先确认 Notes.app 存在）。

### 三、浏览器 + Agent 融合能力
1. **DPP 检查器（DevTools 面板内）**：DevTools 新增「页面协议」标签页——当前标签页
   的协议来源（host/frame）、views 清单、actions 清单（含 effects/danger 标注）与
   命中适配包；每个 action 一键试跑（local 直跑；persist/outbound 照走审批链）。
   与工具/桥同一数据源（effectiveProtocol）。验收：fixture 声明 → 面板列出
   views/actions → 试跑 local action 生效（重跑快照断言）。

### 四、浏览器替人干活的能力
1. **阅读列表批量摘要**：`summarizeReadingList {limit?, force?}`——对未摘要条目
   逐篇 **readURL 取正文 → 一次旁路模型摘要**（当前档案口径），摘要随条目落盘并
   走云同步（`ReadingListItem.summary`），面板行内可见；长任务模式（工具立刻
   返回、后台跑、逐条写上、完成系统通知 + 会话备注）；阅读列表面板加
   「全部摘要」一键入口。验收：fixture 两篇入库 → 桥触发 → 轮询条目带 summary
   （内容含页面实读回显标记）→ 完成通知；摘要调用不阻塞回合。

### 五、贯穿（可靠性与可发现性，不占版本主题）
- 每项能力随实现交 E2E/harness/快照三件套；CHANGELOG 照 changelog.py 纪律；
  发版走 tools/pre-release-check.sh 五闸门 + scripts/release.sh 七阶段。
- 能力页/工具索引自动生成（toolDefs / MCP 注册表），新工具不手写清单。

> 更远批次候选（不承诺）：跨源 DPP iframe（宿主 frame API）、白板同步域回顾、
> 历史 tombstone 服务端 GC、workspace 同步域（需服务端发版）、日历双向写入、
> 标签页自动分组（Agent 依语义分组）、响应式 pixelRatio（WebKit 边界待再评估）。


## 规划方法论（2026-10-17 用户定稿 · 长期有效）

**四主题是骨架，不是配额。** 每版围绕「浏览器基础 / Agent 基础 / 融合 / 替人干活」
四块**扩展**——具体的件数、配比、切入点由项目实际情况决定，不机械地"每块填一项"。
选材五条依据（按优先级）：

1. **存量收口**：已知半成品清单、跑单中发现的缺口、上几版遗留的"下版再说"；
2. **用户现场反馈与历史请求**：用户点名过的模块（悬浮球/DPP/白板/截图/Agent/性能）
   必须持续有版本落点，反馈过的痛点优先；
3. **模块成熟度不均处补强**：成熟模块（媒体下载/同步引擎/插件系统）做深，
   单薄模块（检索/复盘/跨端）补骨架；
4. **组合成叙事**：每版要有**旗舰 1 件 + 主力 3-5 件 + 收口若干 + 贯穿线**，
   版本说明能讲出一个故事（"这版解决什么问题"），不是功能清单的堆叠；
5. **每版 8–11 件起步**——2026-10-17 用户反馈"发版需要内容详实"，低于这个体量
   的版本宁可并版不发。

每条规划项必须写全三段：**现状依据**（现在是什么样，先核实）→ **增量**
（这版要变成什么样）→ **验收**（怎么证明做到了）。核实先于规划：
规划前先扫代码/CHANGELOG 确认该项**真的还没做**（2026-10-17 有四项候选
被查出早已交付，见「过期候选清理」）。

---

## v0.7.20（在飞 · 2026-10-17 收官中）——日常输入与阅读补件

实际交付（7 件，全部探针/E2E 实测）：

1. **标签页自动分组**（Agent 语义聚类，`autoGroupTabs`）✓
2. **日历/提醒双向补全**（`updateCalendarEvent`/`deleteCalendarEvent`/`updateReminder`）✓
3. **书签死链校验**（`checkBookmarkLinks`，长任务 + 报告不自动删）✓
4. **手势设置入口**（鼠标手势/超级拖拽开关进设置页）✓
5. **站点级字体**（最小字号 + 字体族；弹层/设置页/桥/工具四入口；原值保存式注入还原）✓
6. **书签导入去重向导** + **HTML 解析器修复**（带文件夹的导出整份解析为空的真 bug）✓
7. **AI 双语对照**（分块旁路翻译 + 段落后回填 + 导航重施）✓

~~顺延项~~**已收口（2026-10-18）**：**通用 tombstone 服务端 GC**——迁移（0016）+
服务端模块（sync_gc）+ 客户端 `device` 上报（随 0.7.20+ 发出）+ 桥 `POST /sync/gc`
+ `desire-admin sync gc`；**本地 E2E 冒烟 20/20 全过**（设备游标记账/判定支/
dry-run/兜底支/过期游标清理/级联清理）。**生产部署 = 部署机执行三连**
（迁移与业务镜像已推注册表：`run.sh migrate --env-file .env.prod` → 重启
`run.sh api --env-file .env.prod`；详见 scripts/README.md 部署铁律）——
本机无生产机 SSH 通道，这一步归部署机。

---

## 过期候选清理（2026-10-17，防重复规划）

以下候选经核实**早已交付或已被既有能力覆盖**，从一切候选清单移除：

- 「地址栏搜索关键字（gh rust 式）」——0.7.13 自定义搜索引擎的 keyword 字段已覆盖；
- 「DevTools 计算样式面板」——`InspectedElement.computedStyle` + 命中规则面板已存在；
- 「白板同步域（第九类）」——0.6.8 已交付（HMAC client_id + 跨设备删除首落地）；
- 「全部标签页查找」——0.7.14 CrossTabFindStore 已交付；
- 「历史 tombstone GC」——history 域 0007 起已有 90 天 TTL（通用域见 v0.7.20 顺延项）。

---

## v0.7.21 — 找得到、打得开（检索与日常输入）

叙事：把"输入 → 检索 → 打开"这条**每天走几十遍**的主线做顺——命令面板当总入口、
站内查找能多词、下载能直接拖进访达、读到哪里下次接着读。

> **实况（2026-10-18 收官）**：**八件全部交付**——命令面板五源混合检索 ✓ /
> 查找大小写敏感+命中片段 ✓ / 站点控制中心 ✓ / 下载完成行拖拽 Finder+双击打开+
> Copy Path ✓ / 阅读进度记忆 ✓ / 会话内查找 ✓ / 历史站点组折叠+站内相对时间+
> 聚合抽纯 ✓ / 书签死链清理向导 ✓；全部有定点探针与 E2E MUSCLE24-27 覆盖。
> 额外收获：修掉回合末 usage 偶发少记一轮的真竞态（预算 E2E 8 连绿后偶发照出）。
> **明确不做（已记账）**：查找的"多词 AND"（需 JS 全量接管高亮与导航，否则出现
> "计数按 AND、跳转按字面量"双口径——留后续专项）、批量面板→单条面板跳转
> （批量引擎条目不在 DownloadStore，无真实落点）；下列规划稿中的"历史分组视图"
> 经核实 date/site 双模式早已交付，本版只补折叠/相对时间/同源聚合。

**旗舰：命令面板升级为全局混合检索（⌘K）**
- 现状依据：`toggleCommandPalette` 已有面板，但只承载命令开关；`SearchEverywhere`
  （0.7.14）与 `AddressSuggestions` 各自解决一块。
- 增量：面板聚合五类源——命令 / 打开中的标签 / 书签 / 历史 / Agent 会话，
  分组显示、每源计数徽标、键盘直达（↑↓ 选择，回车执行，⌘回车新标签打开），
  排序复用既有建议排序 + 最近使用加权。
- 验收：桥断言分组计数与排序；AX 键盘走查（开面板→输入→回车）；E2E MUSCLE 用例。

**主力件**
1. **站内查找升级**：现状 = 单串查找 + 0.7.14 跨标签计数列表；增量 = 空格分词
   AND、大小写敏感/正则脚注选项、命中预览片段（±40 字），跨标签列表合进查找栏
   一处（不再两个入口）；验收：fixture 多词页断言命中数与跳转。
2. **地址栏站点信息弹层**：现状 = 站点控制散在 ⋯ 菜单（暗色/自动播放/字体/缩放/拦
   截/就地权限）；增量 = 点击锁图标弹"站点控制中心"（Chrome 惯例），一站管理
   当前站点全部覆写 + 快速清除全部站点设置；验收：AX 走查 + `/site-settings`
   桥断言（字体/缩放/暗色三项联动）。
3. **下载三补**：现状 = 面板/预览/并发队列已有，无法拖出；增量 = 完成行可拖拽
   到 Finder（NSDragging 起点）、完成行右键"打开"、批量面板条目跳单条面板；
   验收：拖拽走查（人工）+ 右键动作 AX 断言 + 批量跳转逻辑 E2E。
4. **阅读进度记忆**：现状 = 阅读列表只存条目/摘要，阅读模式不记位置（已核实无
   readingProgress）；增量 = 阅读模式滚动位置随条目落盘（LWW 盖戳随同步），
   列表行显示"读到 xx%"，点击恢复；验收：E2E 滚动→退出→重进断言恢复偏移。
5. **历史分组视图**：现状 = 历史面板平铺列表；增量 = 按域名折叠聚合 + 站点行内
   时间线（当天/本周/更早分组）、按站点删除入口收敛到组标题；验收：桥断言聚合
   计数一致性。
6. **会话内查找**：现状 = 会话列表能搜（桥 `/conversations/search`），面板内部
   不能定位消息；增量 = Agent 面板 ⌘F 在会话内查找 + 命中高亮 + 跳转；验收：
   长会话 fixture 断言命中定位。
7. **书签死链清理向导**：现状 = 0.7.20 `checkBookmarkLinks` 只报告不删；增量 =
   健康页勾选清单 + 批量移除（走既有 removeBookmark，删除显式推墓碑）；验收：
   E2E 两死链一好链 → 勾选删除 → 好链零误伤。

**收口件**
8. **server GC E2E + 部署**（若本地/远端库就绪）——见 v0.7.20 顺延项。
9. **明确不做追加**：响应式 pixelRatio（WebKit 边界，写入不做清单）、
   WKDownload 限速（无 API）、浏览器内核行为仿真类需求。

**贯穿**：全部件走三件套 + 新入口进能力页；面板类改动窄宽快照各一张（380/900）。

---

## v0.7.22 — 越用越顺（Agent 复盘 · 记忆 · 成本）

> **实况（2026-10-18 收官）**：**七件全部交付**——从会话提炼技能（旗舰，
> 旁路草稿→编辑器预填）/ 记忆冲突复核向导（四决议+自动队列）/ 轨迹复盘卡→
> 输出规则草稿 / 周报（确定性 7 天回顾，零模型）/ 收件箱批处理（忽略/稍后/
> 恢复）/ Crew 运行观察面（逐 worker 实时步骤/用时/工具数）/ 评估集管理
> （👍 回合导出 JSONL）。**规划核实淘汰**：「旁路调用成本入账」经查六类
> kind（title/facts/summary/critique/reflect/guard）早已全记账，从清单移除。
> **同批修复**：① 套件"假档案接力"事故——被打断的轮次把 `E2E Muscle（临时）`
> 留活动位、下轮又把它当"原档案"，真档永久失活；套件启动自愈 + 非假档断言
> （387df0e），本机活动档已恢复 amd；② 双语/缩放类失败的环境根因记账：
> DerivedData 被系统清理（磁盘 92%）会让 bundle 资源中途消失——长跑测试前
> 先看磁盘。

叙事：Agent 的"闭环后半段"——干过的活能沉淀成技能、账算得清、每周有复盘。
现状盘点：轨迹/统计/记忆/技能/任务/收件箱页面都在（0.6.7-0.7.x），
差距在**从数据到行动**这一段。

**旗舰：从会话提炼技能**
- 现状依据：技能库有编辑/导入 zip/扫描（SkillAuthoring/SkillScanner），
  但没有"把这次成功的流程存下来"的入口。
- 增量：会话页一键「提炼为技能」——旁路模型把该回合的步骤链总结成
  SKILL.md 草稿（名称/描述/步骤/注意事项），进 SkillAuthoring 编辑器待用户
  剪裁保存；过程的工具调用序列作为草稿骨架（keyFacts 从 trace 派生）。
- 验收：假端点回填固定草稿 → 断言编辑器内容；保存后 `/skills` 可见。

**主力件**
1. **记忆冲突向导**：现状 = `MemoryModels.areNearDuplicates` 只用于去重；
   增量 = 新事实入库与相近事实**语义冲突**（同主题不同结论）时不再静默并存，
   面板给出"保留哪条/合并"向导；验收：注入两条矛盾事实断言提示与合并结果。
2. **旁路调用成本入账**：现状 = 主循环 + crew 已记账，**critic/标题生成/记忆整理/
   心跳**这些旁路调用不计入对话成本（既定缺口）；增量 = `bypassUsage` 覆盖全部
   旁路点（已有字段机制，补记账点），统计页与轨迹页口径自动跟进；
   验收：假端点固定 usage → 断言面板总额含旁路明细。
3. **轨迹复盘卡**：现状 = 轨迹页有逐回合步骤/耗时/反馈；增量 = 每回合生成
   "复盘卡"——耗时分布/失败重试/拒绝/成本 + 一键"写进输出规则"（把失败模式
   作为规则草稿）；验收：给定轨迹断言卡片派生字段。
4. **周报**：现状 = 心跳巡检（HEARTBEAT_OK 契约）已有；增量 = 每周一次跨会话
   汇总（完成/失败/花销/待办/记忆新增），落会话备注 + 通知分级走 routine；
   验收：桥强制触发断言备注内容与分级。
5. **收件箱批处理**：现状 = Inbox 六类条目（interrupted/unanswered/interaction/
   heldNotification/watchChange/failedRun）；增量 = 多选批量处理（重试/忽略/稍后）
   + 稍后到点重新入箱；验收：E2E 造两类条目批量操作。
6. **crew 运行观察面**：现状 = crew 用量落账、面板只有最终状态；增量 = 运行中
   每 worker 的当前步骤/耗时/花费实时视图（复用 AgentCrewStore 事件）；
   验收：假端点慢流断言中间态。
7. **评估集管理**：现状 = export-thumbsup-eval 脚本 + agent-eval fixtures；
   增量 = 面板内导出 👍 回合到评估目录、fixtures 列表/删除管理；
   验收：桥断言导出文件与 fixtures 计数。

**收口件**
8. **成本口径复查**：全部金额显示走 `AgentUsage.of` 单源（含新增旁路），
   一处没定价不给总额的三条诚实性规矩复核。

**贯穿**：本版全部数字类改动在统计页/轨迹页/桥三处同源校验。

---

## v0.7.23 — 到哪都是你的浏览器（跨设备与远程）

> **实况（2026-10-19 更新）**：**五件全部交付，本版收官**——iOS 白板可读化
> （旗舰：载荷补 note 全文/表格行/图片缩略+真实字节预算、iOS 详情页；桌面探针
> 5/5 + harness +8 + **iOS 构建通过**）/ 同步冲突明细（解密可读标签 + 设置面
> sheet + 桥；真冲突端到端需第二设备、手法已记账）/ 设备面板（服务端
> `/sync/devices` + 设置页 + 桥；本地 dev 全链 3/3；**api 镜像已重推 f90fc99
> 待部署机**）/ **任务结果未读接力**（会话帧 unread + select/浏览即清 + 配对
> 基线；iOS 红点角标；**真端点探针 4/4**）/ **新设备接入引导**（四步派生
> checklist + 设置入口 + 首登自动弹；快照/桥走查验收，harness 978 全过）。
> 环境记账：iOS 的 SPM 依赖（swift-markdown-ui）在慢链下克隆卡死——修复手法=
> 带低速看门狗的重试循环 `git clone --mirror` 到 `SourcePackages/repositories/
> <name>-<hash>` 期望路径（SPM 离线可用），已进 [[desire-testing-env]]。

叙事：桌面是主场，手机是遥控与袖珍窗口——把"跨端可见、可读、可接力"补齐。
现状盘点：同步九域 + 远程 M0/M1（对话/任务/快照/QR 登录）+ iOS 端
Trace/Stats/Memory 页面已在；差距在**内容浏览（白板）**、**未读接力**与
**同步可观测**。

**旗舰：iOS 白板只读浏览**
- 现状依据：远程快照已携带白板数据（超限降级时保留白板），iOS 端无白板视图。
- 增量：手机端板列表 + 块渲染（note/table/flow/mindmap/chart 降级为静态呈现，
  图片块走快照内联），只读；板名/更新时间/来源会话；验收：快照 fixture
  编解码 round-trip 单测 + iOS 构建（渲染走查由用户过目）。

**主力件**
1. **任务结果未读接力**：现状 = 桌面通知分级（urgent/routine）已有、iOS 有
   RemoteNotifications；增量 = 远程会话快照带"未读轮次"标记，手机端列表角标 +
   打开即清除（回执经 remote push 上行）；验收：桥造未读 → 断言快照字段 →
   回执后归零。
2. **同步冲突明细面**：现状 = 设置页只显示逐域 ✓/⚠ 与最后时间；增量 =
   "本轮明细"展开：哪些 client_id 被远端胜出/本地胜出（从 SyncCycleOutcome
   派生，不新增状态）；验收：双端构造冲突断言明细行。
3. **设备面板**：现状 = 服务端 `sync_pull_cursors`（v0.7.20 顺延项）台账将记录
   每设备游标；增量 = 设置页"设备"区显示各设备名/最后同步时间/游标位置，
   异常设备（180 天未见）标灰；验收：curl 双设备断言面板数据。
4. **新设备接入引导**：现状 = 密钥/指纹/域开关散多页；增量 = 首次登录后的
   接入 checklist 页（密钥导入/核对指纹/选同步域/试拉一次），一步一屏；
   验收：桥走查 + 快照。
5. **跨端契约测试**：现状 = 快照编码无回归用例；增量 = 快照编解码
   round-trip（含降级路径）进 harness；验收：新增单测。
6. **server GC 部署收口**（若 v0.7.21 未清）。

**贯穿**：远程/同步改动全部附桥端点，E2E 双设备脚本（curl 第二客户端）。

---

## v0.7.24 — 做出来、发出去（创作与分享）

> **实况（2026-10-19 收官）**：**八件全部交付**——旗舰**白板批注与评论**（模型/
> Store/同步载荷/面板侧栏/桥三动作/远端载荷+iOS 只读；harness 1002 全过、双端
> 构建绿、桥探针全 PASS）+ **同步会话失效提醒**（routine 通知 + 未登录表单失效
> 横幅；代码就绪，401 实弹演练待 dev-server 会话）+ **白板 PDF 导出**（A4 分页
> 切片 + 桥 format=pdf；探针 6 项 + 目录核对）+ **报告流水线**（汇总→周报板上板
> →可选备忘录 + 内置定时任务；桥探针 14/14）+ **截图标注增强**（放大镜像素探针
> 6/6 + OCR 表格真 Vision 链路 6/6）+ **网页分享卡**（首屏+旁路摘要+sips 尺寸
> 核对）+ **模板社区站内化**（机读索引 + 应用内导入；fixture 全链全过；站点需
> 部署 index.json）+ **DPP 收尾**（登录墙指引 + 跨源/shadow 三 fixture 探针 3/3；
> 修 callAsyncJavaScript IIFE 真 bug）。规划期核实修正一处：骨架里
> "截图序号/马赛克"**早已交付**（ScreenshotTool 里 .number/.mosaic 都在）——
> 该项收窄为"放大镜 + OCR 表格"。八件齐——待发版闸门。

叙事：白板是创作台、截图是素材、Agent 是排版工——把"产出物"做完整。
现状盘点（2026-10-19 逐项核实）：白板（模板/演示/分享卡/HTML/Markdown/.board
导出/撤销重做/截图回填/评论 ✅）、截图（选区/标注/序号/马赛克/OCR 已齐）；
差距在**正式导出（PDF）**、**流水线闭环**、**网页素材化**与**评论的移动端补全**。

**旗舰：白板批注与评论 ✅ 已交付（2026-10-19）**
- 现状依据：板本体无评论概念；白板域按整板文档同步（评论搭车零成本）。
- 落地：`WhiteboardComment`（块级/整板，resolved 语义，200 条上限丢最旧已解决）+
  WhiteboardSpec.comments（可选解码兼容旧文件）+ Store 三方法（走 apply = 白送
  撤销/落盘/同步标脏）+ WhiteboardSync 载荷带评论 + 面板评论侧栏（未解决在前、
  块号标签、解决/删除、目标选择器）+ 桥 comment 三动作 + 远端载荷评论段 +
  iOS 详情页只读评论。验收：harness +18（round-trip/旧文件兼容/上限/排序/载荷
  落地）、桥探针全 PASS（含远端排序翻转）、双端构建绿。

**主力件**
1. **白板 PDF 导出 ✅ 已交付（2026-10-19）**：现状 = PNG/HTML/.board/Markdown 导出齐全，无 PDF；
   增量 = 分页 PDF（复用 BoardRenderService 渲染 + 纸张切分），进导出菜单；
   验收：导出文件 `pdfinfo`/页数断言 + 目视。
2. **报告流水线 ✅ 已交付（2026-10-19）**：现状 = Scheduler（Recurrence 三形态）+ WeeklyDigest（模板化
   摘要 + run-now + 通知）+ addNote 工具（备忘录桥）+ 白板周报模板**都在但没连**；
   增量 = 内置"周报"任务模板：定时 → 汇总会话/统计 → 建板（周报模板）→ 可选
   写备忘录；验收：假端点全套 E2E（桥断言板与备忘录）。
3. **截图标注增强（收窄）✅ 已交付（2026-10-19）**：现状 = 序号/马赛克/箭头/文字/画笔已齐；增量 =
   放大镜工具（取源图局部放大贴回）+ OCR 结果"复制为 Markdown 表格"（识别出
   表格时）；验收：已知位图渲染断言放大区域像素 + OCR fixture 断言表格文本。
4. **网页分享卡 ✅ 已交付（2026-10-19）**：现状 = 分享卡导出仅白板有（标题头+长图）；增量 = 网页整页 →
   分享卡（标题/域名/摘要/首屏，摘要走旁路模型），进 ⋯ 菜单与截图浮层；
   验收：fixture 页导出断言 PNG 尺寸与文本渲染。
5. **DPP 内容管线收尾 ✅ 已交付（2026-10-19）**：现状 = 同源 iframe/shadow `>>>`/分页已支持（0.7.11-13）；
   增量 = 跨源 iframe（frame API 逐帧评估，不可达如实报告）+ shadow DOM 内 L1
   扫描 + 登录墙指引文案；验收：三 fixture（跨源 iframe/shadow 表单/登录墙）探针。
6. **模板社区站内化 ✅ 已交付（2026-10-19）**：现状 = 产品页 gallery 静态分发 .board；增量 = 应用内
   "从社区添加模板"（拉取 gallery JSON → 导入确认面板，走既有信任摘要）；
   验收：fixture gallery 断言导入清单。
7. **同步会话失效提醒 ✅ 已交付（代码就绪，401 演练待）**（新增，来自 2026-10-19 实况）：现状 = refresh 被拒自愈
   回未登录态，但**只写 lastError/清单**——本机曾静默断联 11 天无人察觉（发版
   走查才暴露）；增量 = 自愈时发一条 routine 系统通知（一次性，防打扰预算内）
   + 设置页同步行标黄；验收：桥模拟会话失效（dev server 401）断言通知送达与
   设置面状态。

**贯穿**：全部导出物过 `file`/尺寸/可打开三查；创作类入口截图走查。

---

> 更远批次候选（不承诺）：workspace 同步域、服务端历史检索接口、
> 词典就近翻译条、多窗口 Agent 会话互通、内核级下载限速（待 WebKit API）。

---

## v0.7.27 — 看得清、算得全（Agent 可观测性与成本闭环）

> **现状依据（2026-10-21 逐项审计，带 path:line）**：
> - crew：`WorkerTask` 只有 `currentStep/toolCallCount`，`usage` 只在 crew 级且未
>   `@Published`；面板只展示**非终态** worker（跑完即消失）；两个提前失败路径
>   （tab vanished / model error）不调 `settleIfDone`，最后一个 worker 这样失败时
>   crew 永远不落定；`WorkerTask.task` 从未赋值（cancel 实际靠 state 标志）。
> - 收件箱：多选 + 批量「稍后 1h / 明早 9 点 / 永久忽略」已有；缺**批量重试**
>   （failedRun/interrupted）、单条 snooze/ignore、按类型筛选；watchChange 行无动作。
> - 旁路记账：critique/reflect/title/facts/summary/guard 已记；**heartbeat 未记**，
>   ReadingListSummarizer / BilingualReadingService / SkillDistiller /
>   PageShareCardService / BrowserToolProvider+PageTools 均未传 onUsage。
> - 轨迹复盘卡：已有步数/耗时/成本/点赞与「写进输出规则」；缺耗时分布、重试次数、
>   按模型/旁路的回合成本拆分。
> - 评估集：应用内可导出 👍 回合并列出最近 5 份；无应用内删除/登记 fixture；
>   `EvalExporter` 的 JSONL 与 `tests/agent-eval.py --fixtures` 的 JSON 格式不互通。
> - 记忆冲突：`MemoryConflict` + 向导 + `pendingConflicts` 已在；但**自动抽取的事实
>   在用户复核前已入库并参与提示注入**，没有批量决议。

**旗舰：crew 运行观察面收尾**
- 逐 worker 记录模型与 token，面板/桥按 worker 展示成本（未定价只显 token）；
- 终态 worker 保留（已用时、工具数、token/金额、结果悬停）；
- 修两个提前失败不结算的洞与失效的 `WorkerTask.task` 取消句柄。
- 验收：harness（用量汇总/格式化边界）+ 假端点 crew E2E（两 worker 不同模型 →
  各自 token/金额正确）；桥 `/agent/crew` 断言逐 worker 字段。

**主力件**
1. **收件箱批处理补齐**：批量重试（failedRun → 重跑对应任务；interrupted →
   续跑会话）、单条 snooze/ignore、类型筛选 chips；桥 `POST /inbox/batch`。
   验收：桥造两类条目 → 批量重试断言状态迁移；筛选纯逻辑进 harness。
2. **旁路成本入账收尾**：统一 `BypassUsageRecorder`（活动会话 deliveryTarget），
   覆盖 heartbeat 与五个服务；kind 命名与 CostBreakdown 分类一致。
   验收：假端点固定 usage → 断言 `bypassUsage` 出现新 kind，面板/轨迹/统计三处同源。
3. **轨迹复盘卡增强**：耗时分布条、同工具同参数失败≥2 的重试计数、按模型/旁路
   拆分的回合成本；「写进输出规则」沿用。
   验收：给定轨迹 fixture 断言派生字段（纯逻辑进 harness）。
4. **评估集闭环**：应用内 fixtures 列表/删除/「登记为评估 fixture」；JSONL → fixture
   转换与 CLI 共用同一格式定义。
   验收：round-trip 测试 + 桥导出/登记/删除 E2E。
5. **记忆冲突注入保护**：自动抽取且存在未复核冲突的事实标记 pending，
   `<user_memory>` 暂不注入；面板支持批量「保留新/保留旧/都保留」。
   验收：纯逻辑断言 prompt 过滤；面板批量决议桥探针。

**收口**：成本口径复核——面板状态行/成本弹层/轨迹/统计/桥全部走 `AgentUsage`
与同一份价格表；任何一处未定价不给总额。

**贯穿**：数字类改动三处同源校验；新旁路必须带模型与 token，否则不记账。

> **实况（2026-10-21 开发中）**：六件全部落地——crew 运行观察面（逐 worker
> token/模型/成本、终态保留、两处提前失败不结算与取消句柄修复）；收件箱批量重试
> （失败任务 `fireNow` + 旧条目稍后隐藏）、单条 snooze/ignore、类型筛选 chips、
> 桥 `/inbox/batch`；旁路记账收尾（heartbeat/readingList/bilingual/skillDistill/
> shareCard/tabGroup，统一 `AgentSessionStore.recordBypassUsage`）；轨迹复盘卡
> （耗时分布条、同参数失败重试计数、按模型/旁路成本拆分）；评估集闭环（JSONL →
> 脱敏 fixture、列表/删除、桥三端点）；记忆冲突注入保护（待复核事实不进
> `<user_memory>`、批量保留新/旧）。harness **1113/0**、Debug 构建绿；桥探针与
> 发布待做。

---

## v0.7.28 — 带得走、读得顺、找得到（浏览器基础 × 可靠性 × 融合）

> 叙事：上一版把「Agent 看得清」做完了；这一版回到**浏览器本体**——让数据带得走
> （统一备份）、文章读得顺（阅读模式与离线）、后台不悄悄消失（挂起/崩溃可诊断）、
> 想要的东西找得到（历史/阅读列表/记忆/命令面板）。Agent 侧只做一个融合件
> （回复朗读）与一个可发现性收口。
>
> **现状依据（2026-10-21 逐项审计，带 path:line）**：
> - 备份只有零散导出（书签 HTML/记忆 JSON/价格表），历史完全无导出，无统一恢复。
> - 阅读模式 `ReaderView` 的 `loadHTMLString(baseURL: nil)` 让相对图片/链接全裂；
>   `ReaderWebView` 无导航代理（链接困在阅读视图）；`isReadingMode` 导航后不复位；
>   无滚动记忆；提取器不清洗 nav/ad、不处理懒加载图片。
> - `TabManager.memoryPressureActive` 置 true 后**从不复位**——首次内存警告后每次
>   巡检都挂起全部后台候选；只监听 `.warning`，无 critical/normal；无手动卸载入口。
> - 内容进程崩溃自动重载一次，但无持久计数、无滚动恢复；防循环命中时横幅仍写
>   "已自动恢复"（误导）。
> - 可访问性：macOS 全仓仅 3 处 `accessibilityLabel`，0 处 Reduce Motion；
>   `HoverIcon`（66 处）只有 `.help`。
> - 历史：有搜索/分组/按域删除，无多选批量删除、无"只看某站"、云归档搜索只有桥。
> - 阅读列表：无搜索/筛选（只有列表与逐条操作）；离线缓存机制已在。
> - 记忆面板：无搜索/筛选；事实列表较长时只能滚动。
> - 诊断：只有 MetricKit 报告目录 + zip，无 OSLog 导出、无崩溃计数。
> - Agent 回复没有朗读入口（TTS 只在阅读模式）。
> - 设置页只有"快捷键搜索"，没有全局设置搜索；命令面板未收录本版新能力。
>
> 主题分布：浏览器基础 4 · 融合 1 · Agent 基础 2 · 可靠性 2 · 可发现性 1。

**旗舰：统一备份与恢复（含选择性恢复）** ✅ 核心已落地，待补选择性/预览
- 落地：`BackupArchive`（版本化 JSON，按域 payload + counts）+ `BackupService`；
  覆盖设置（同步目录 23 键）/书签树/历史/阅读列表/快拨/Agent 记忆；
  **不含 Keychain/API Key/主密钥/对话正文**。
- 待补：导入前的**预览**（version/日期/各域条数）；按域勾选导入；
  Merge（书签进 "Imported" 文件夹、历史/阅读/快拨按 URL 补缺、设置不动、
  记忆按近似重复去重）与 Replace（二次确认）。桥补 `POST /backup/preview` 与
  `import` 的 `domains` 参数。
- 验收：harness（归档 round-trip/未来版本拒绝/设置值）；桥 E2E（导出→改数据→
  预览→按域 Merge→Replace 抽样）；**备份文件密钥模式扫描零命中**。

**主力件**
1. **阅读模式修复与离线保存** ✅ 核心已落地，待 fixture 验收
   - baseURL=页面 URL；链接/`target=_blank` 回原标签打开；主文档导航提交到新 URL
     自动退出；按 URL 记忆滚动；提取器清洗 + 懒加载图片 + 绝对化 URL；
     阅读视图"保存离线" → 阅读列表离线缓存（可离线打开）。
   - 验收：本地 fixture（相对图片/链接/懒加载/长文）逐项；离线保存后在阅读列表
     "Open Offline Copy" 断网可读；滚动恢复断言。
2. **标签挂起与内存治理修复** ✅ 已落地
   - 消费 `memoryPressureActive`；`.critical` 立即巡检、`.normal` 清除；标签右键
     **Unload Tab**（选中/新标签页禁用）。
   - 验收：日志断言（同一警告不会每轮重复挂起）；手动卸载后点标签恢复状态。
3. **历史管理收口**（批量删除/站点筛选 ✅；云归档搜索 UI 待补）
   - 选择模式 + Delete N；站点组漏斗"只看该站"；搜索叠加；
     **云归档搜索**：搜索框旁云图标，签名后调用 `SyncStore.searchArchivedHistory`，
     结果分节展示并可打开（仅登录态）。
   - 验收：harness（筛选纯逻辑）；面板走查；归档搜索在登录态返回真实命中。
4. **阅读列表搜索与筛选**（待实现）
   - 搜索 title/url/summary；筛选：全部 / 未读 / 已缓存；与批量摘要入口并存。
   - 验收：纯逻辑 `ReadingListFilter` 进 harness；面板走查。
5. **记忆面板搜索与筛选**（待实现）
   - 搜索 content/category/source；筛选 pinned / 待复核；结果计数。
   - 验收：纯逻辑 `MemoryFactFilter` 进 harness；面板走查。
6. **Agent 回复朗读**（待实现）
   - 助手消息操作行加喇叭按钮（复用 AVSpeechSynthesizer 端上合成）；开读时按钮
     变停止；新消息/切换会话自动停。
   - 验收：手动走查（中文/英文、停止、切会话不残留）。
7. **浏览器诊断包**（计数/横幅 ✅；OSLog 导出待补）
   - 设置 → 诊断行显示崩溃计数（悬停最近一次）；"Export…" 的 zip 追加
     `oslog-<stamp>.log`（`OSLogStore(scope: .currentProcessIdentifier)` 最近 30 分钟）。
   - 验收：`/diag/browser` 字段齐全；导出 zip 内含 oslog 文件且非空。
8. **可访问性横切** ✅ 已落地
   - `HoverIcon` 统一 accessibilityLabel；动画令牌接 Reduce Motion；
     关键点击目标（挂起页已有 Button）键盘可达。
   - 验收：构建零警告；Reduce Motion 开关前后对照（无动画但状态正确）。
9. **可发现性收口**（待实现）
   - 命令面板收录：备份导出/导入预览、阅读模式保存离线、诊断包导出、历史"只看该站"；
     菜单/快捷键与既有命令同源（不新增平行路径）。
   - 验收：命令面板搜索上述关键词可执行；桥 `/command` 同名可用。

**收口**
- 备份文件**不含密钥**（grep 断言）；Merge/Replace 全链跑一遍；
- 新增文案补三语（或确认走目录自动抽取）；
- harness 全绿、CI 双架构零警告、手动走查清单逐项打勾；
- 发布仍走 `scripts/release.sh`（云端同编译器构建全绿才建 tag）。

**明确不在本版**
- 备份口令加密（KDF/凭据轮换需单独设计评审）；
- 崩溃后滚动恢复（`interactionState` 在内容进程崩溃后不可靠，需另找信号）；
- 全局设置全文搜索（先做命令面板入口，避免大改设置页结构）；
- passkey（Apple entitlement）、真网络节流、DASH 下载（平台/API 限制）。


> **实况（2026-10-21）**：十件全部落地——备份（核心 + 预览 + 按域；桥 3/3）、
> 阅读模式（baseURL/链接/导航退出/滚动记忆/提取清洗 + 保存离线；fixture 探针
> `active=true / 699 chars / baseURL 正确`）、挂起修复 + Unload、崩溃诊断
> （计数/横幅/OSLog 导出；zip 探针 oslog 232KB）、可访问性、历史（批量删除/
> 站点筛选/云归档 UI）、阅读列表搜索筛选、记忆搜索筛选、Agent 回复朗读、
> 命令面板/菜单收录。harness **1129/0**、Debug 构建零警告；E2E 套件与 CI 待跑，
> 全绿后才发版。

---

## v0.7.29 — 把活干完（可回放的自动化 × 读有所得）

> 叙事：v0.7.28 把"带得走、读得顺、找得到"补齐；这一版让浏览器**替人重复干活**——
> 把一次网页操作录下来、下次一键重放；把读到的重点留住；把散落的任务收进一个
> 活动中心；备份再补一层口令加密。Agent 侧提供录制/重放的工具面，但重放本身
> **不烧模型**。
>
> **现状依据（2026-10-21 审计）**：
> - 没有任何"录制用户网页操作并回放"的能力：只有 Agent 的 click/fill/navigate
>   工具、DPP 适配器与 DevTools 的请求 Replay；用户想重复一套操作只能再让模型跑一遍。
> - 阅读模式没有高亮/笔记：`ReaderView` 只有字号/主题/朗读/离线保存。
> - 备份是明文 JSON；`SyncCrypto` 已有 PBKDF2-SHA256 + AES-GCM（wrap/unwrap）可复用。
> - 内容进程崩溃只自动重载，滚动位置丢失（挂起恢复走 `interactionState`，崩溃后不可用）。
> - 下载、批量媒体、媒体导出、定时任务、crew 分散在各自面板，没有一个"现在在跑什么"的聚合页。
> - 命令面板只收录 `showSettings` 一个设置入口；设置分区（Agent/Sync/Privacy…）无法直达。
>
> 主题分布：替人干活 2 · 浏览器基础 3 · Agent 基础 1 · 可靠性 2 · 可发现性 1。

**旗舰：网页工作流录制与回放**
- 现状依据：Agent 已能 click/fill/navigate，但没有"把用户自己的操作序列存下来"。
- 落地：
  - `Workflow` 模型（站点 host、名称、步骤：navigate/click/input/select/key/waitFor；
    每步存**多候选选择器**：data-testid → id → aria-label → 文本 → nth-child 路径）。
  - 注入 `workflow-recorder.js`（main frame，capture 阶段）：记录 click/change/submit
    与 SPA URL 变化；**敏感字段不存值**（password / autocomplete cc-* / name/id 含
    pass/card/cvv/token/secret → 存占位符，回放时提示用户输入）。
  - 回放器：打开目标 URL → 逐步解析选择器、滚动到元素、执行、收集每步成败；
    支持 dry-run 预览与失败中止；**不调用模型**。
  - 入口：工具栏菜单（开始/停止录制）、`WorkflowPanel`（列表/运行/改名/删除/导出）、
    桥 `/workflow/*`、Agent 工具 `startWorkflowRecording/stopWorkflowRecording/
    listWorkflows/runWorkflow`。
- 验收：fixture 表单（姓名/邮箱/密码/提交）+ SPA 跳转；录制 → 重放 → 终态一致；
  **密码值绝不出现在存储/日志**；选择器失效时如实报"第 N 步失败"；harness（模型/
  选择器校验/脱敏/站点匹配/回放计划）。

**主力件**
1. **阅读高亮与笔记**：阅读视图选中文本 → 高亮（颜色/备注），按 URL 持久化；
   侧栏列表可跳转/删除；导出 Markdown、进白板/备忘录；随备份（新增域
   `readerMarks`）。验收：选区→锚点（quote+前后缀）在重开/字号变化后仍能定位；
   harness（锚点匹配/模型）；备份 round-trip。
2. **备份口令加密（v2）**：可选口令 → PBKDF2-SHA256 + AES-GCM 包裹整个归档；
   文件头带 `encrypted/kdf/iter/salt`；导入自动识别并提示口令，错误口令明确拒绝；
   v1 明文备份继续可读。验收：加密文件 grep 无明文/密钥；错误口令拒绝；v1/v2
   往返；桥 `passphrase` 参数。
3. **从 Agent 轨迹提炼工作流**：把一次成功回合里的 click/fill/navigate 工具序列
   （含参数脱敏）转成工作流草稿，用户确认后保存；纯逻辑进 harness。验收：给定
   trace 断言步骤顺序、敏感参数占位、非操作类工具被忽略。
4. **崩溃后滚动恢复**：注入节流的滚动位置上报（scroll + visibilitychange，
   ~1s），按 tab 保存；内容进程崩溃重载完成后 `scrollTo` 恢复；不影响挂起恢复
   既有的 interactionState。验收：长页 fixture 滚到中部→重载/崩溃路径→位置恢复
   （桥可模拟 reload 对照；真实崩溃手动走查）。
5. **活动中心（Activity Center）**：聚合下载/批量媒体任务/媒体导出/定时任务/
   运行中的 Agent 与 crew；统一状态（运行/暂停/失败/完成）、进度与时间；工具栏
   入口带角标；桥 `GET /activity`。纯逻辑分组排序进 harness。验收：桥字段齐全；
   面板走查；角标随任务数变化。
6. **设置直达（可发现性）**：⌘K 命令面板收录各设置分区（General/Agent/Sync/
   Privacy/Autofill/Page Watch/Batch Downloads/Remote/快捷键），执行即打开设置
   并选中该分区（复用 `SettingsSectionNavigator`）。不做全局全文搜索（设置页是
   手写 section，全文索引需大改，留待以后）。验收：面板搜索"同步/隐私/批量"直达。
7. **阅读模式站点级偏好**：字号/行距/主题可按 host 记忆（默认跟随全局）；阅读
   工具栏提供"仅本站"切换。验收：harness（偏好解析优先级）；两站点对照走查。

**收口**
- 工作流/高亮/活动数据纳入备份（域版本兼容：旧文件缺域即跳过）；
- 隐私：敏感输入永不落盘（grep 断言）；导出/重放都走本地，不上传；
- 新增文案补三语；harness 全绿、双架构零警告、targeted smoke 扩到本版链路。

**明确不在本版**
- 跨源 iframe 内的录制/回放（先主框架；跨源需要 frame 级注入与权限模型）；
- 工作流的云端同步（先本地文件 + 备份域，跨端另行设计）；
- 全局设置全文搜索（先做分区直达）；
- passkey、真网络节流、DASH 下载（平台/API 限制）。

> **实况（2026-10-21 收官）**：八件全部落地——**网页工作流录制/回放**（含 Agent
> 工具与轨迹提炼；fixture E2E 录制 4 步→重放终态一致、密码零落盘）、**阅读高亮与
> 笔记**（锚点/持久化/面板/Markdown/备份域）、**备份口令加密 v2**（PBKDF2+AES-GCM，
> 桥 E2E 全过，v1 兼容）、**活动中心**（六类聚合 + /activity + ⌘K/工具菜单）、
> **崩溃后滚动恢复**、**设置直达（10 分区）**、**阅读站点级偏好**。另修两处用户实测
> 问题：批量删除会话崩溃/卡死（分组稳定 ID + SwiftUI alert + 分两拍删除）、工具栏
> 溢出菜单 14 寸截断/排版（分组 + 28pt 行 + hover + 封顶滚动）。harness **1167/0**、
> Debug 零警告、用户 UI 实测通过；发版走云端同编译器双架构零警告构建。

---

## v0.8.0 规划稿（2026-10-22）—— 当主力用（搬得进来 · 装得起来 · 找得到 · 托得住）

> 叙事：0.7.x 把 Agent 和浏览器揉在一起；这一版反过来补**浏览器该有的地基**。
> 目标不是再加一个 AI 按钮，而是让 Desire 能当日常主力：从别的浏览器把书签/
> 历史搬过来；把常用站点装成独立窗口；读过的东西能按正文搜到；大下载能排到
> 夜里；密码只在用户点时读一次；崩溃/强杀后标签还在；自动化能定时、能按站点
> 触发，并且钥匙串和签名不再每条 key 弹一次。
>
> **版本原则**：这一版不再走“三个修复就发版”。下面 12 项按 P0/P1 排，P0 全部
> 完成、harness/Release 冒烟/双架构零警告全绿、你过目后才发版；中途只提交，
> 不发 Release。

### 现状依据（2026-10-22 逐项核实）

- **数据迁移**：只有书签 HTML 导入（`BookmarkHTMLParser` / `BookmarkImportDedupe`）
  与密码 CSV；没有 Chrome/Edge/Brave/Arc/Safari 的整包导入（history/bookmarks/
  settings）。`HistoryEntry` 只有 url/title/timestamp/visitCount，无正文。
- **网页应用**：`Tab`/`BrowserState` 只有普通标签与弹窗；没有 chrome-less 的
  站点窗口、独立 data store、Web Apps 管理器。`grep WebApp/PWA` 为空。
- **历史全文**：`HistoryPanel` 只按 title/url 过滤；没有正文快照/索引。
- **下载**：`DownloadStore.maxConcurrentDownloads` 只有全局并发；批量媒体有
  `maxConcurrent`/磁盘预留/断点续传，但没有**时段调度**、低电量暂停、通用下载
  的自动分类/重复检测。
- **密码**：v0.7.31 的钥匙串修复（a593c0b）已把启动读 data 改成属性查询，页面
  加载不再自动填充；目前只有密码面板显示/复制与 Agent `fillLogin` 能读，缺一个
  用户可见的“填充本站密码”入口。
- **会话恢复**：`session-index` + 各 `session-<uuid>.json` 只在**优雅退出**时
  可靠落盘；`pkill -9`/崩溃后可能回到旧会话或首启无主窗（v0.7.26 只做了工具侧
  兜底与“首启补窗”缓解）。
- **Agent 多窗口**：已有 per-window session registry / `window` 工具参数 /
  scheduled-task 按最新窗口投递；**没有**“把正在跑的任务从 A 窗交接到 B 窗”。
- **标签组**：`TabGroupStore`/`TabGroupPanel` 已有手动分组；没有按主题/站点自动
  整理，也没有撤销。
- **工作流**：`WorkflowStore`/`WorkflowPlayer` 有录制/回放/桥/Agent 工具，但
  `Workflow` 没有 schedule/trigger 字段；站点访问不会提示“这里有个工作流”。
- **监视**：`PageWatchStore` 已有单页 diff、数值阈值、opt-in AI 分析、通知；
  没有跨页面的“监视中心”视图与每日变更摘要。
- **可发现性**：没有“更新后新功能”页，也没有把一次性迁移（钥匙串/同步）做成
  可见引导。
- **签名**：Release 资产是 adhoc/linker-signed（designated requirement = cdhash）；
  Keychain ACL 认签名，所以每次换构建仍可能为首个条目弹一次。

主题分布：浏览器基础 5 · Agent 基础 1 · 融合 3 · 替人干活 1 · 可靠性 2 · 可发现性 1（共 12 项，部分项跨主题）。

### 旗舰 A：浏览器数据导入（搬得进来）

- **范围**：Chrome / Edge / Brave / Arc（Chromium 系）与 Safari。
  - 书签：Chromium `Bookmarks` JSON、Safari `Bookmarks.plist`；复用
    `BookmarkImportDedupe` 的 URL 归一化与撞库折叠。
  - 历史：复制 Chromium `History` SQLite 到临时目录后只读查询（原库常被锁）；
    Safari `History.db` 同理；按 URL+访问时间去重，保留 visitCount 合并策略。
  - 设置：默认搜索引擎、主页/新标签页、下载目录（只映射能对应的项，逐项报告）。
  - 密码：不直接解 Chromium 的加密库（Safe Storage/Keychain 依赖）；保留 CSV
    导入并在报告里给出一句指引。
  - 文件选择用 `NSOpenPanel`（用户显式授权，绕开 TCC 全盘访问）；导入前预览
    计数，导入后给逐项结果（成功/折叠/跳过）。
- **验收**：Chromium/Safari 两套 fixture profile；书签/历史计数与折叠断言；
  重复导入幂等；不写目标浏览器目录；导入报告可桥查询。

### 旗舰 B：网页应用（App Mode，装得起来）

- **范围**：把站点装成**独立窗口**（不是 Dock 里的 .app bundle）：
  - 站点信息：读取 `/manifest.json` 的 name/icons/short_name，失败回退 host +
    favicon；名称可编辑。
  - 独立 `WKWebsiteDataStore`（cookie/缓存与主浏览器隔离；可在安装时选“共享登录”）。
  - 窗口：无地址栏/标签栏的最小 chrome，保留红绿灯、刷新、后退与“在浏览器打开”；
    记住尺寸/位置；启动时可选择自动恢复。
  - 管理器：设置/⌘K 里的 Web Apps 列表（打开/编辑/重置数据/卸载）；卸载删除
    对应 data store。
- **验收**：fixture 站点（含 manifest）安装→独立窗口无浏览器 chrome→cookies
  与主窗隔离→退出重开仍在→卸载后数据目录消失；harness（manifest 解析/合并）。

### 主力件（P0 / P1）

1. **密钥单入口 + 稳定签名（P0，可靠性；起点已落地 a593c0b）**
   - 现状：启动已只查属性、同步已合并为 `sync-secrets-v1`；剩余是 6 个 AI Key
     仍是独立条目（首次 Agent 回合各弹一次）与 adhoc 签名导致每次升级一条 prompt。
   - 落地：新增/扩展单条目 `app-secrets-v1`（`aiKeys` map + `sync` 子结构），
     AI Key 首次读取时懒迁移；同步的 `sync-secrets-v1` 一并并入或保留兼容读取。
     发布流水线用**稳定自签名 identity**（CI secrets 保存 .p12/口令；本地
     `codesign` 同一 identity），让 designated requirement 跨构建稳定。
   - 验收：启动零 data 读（仅属性查询）；多档案/多密码场景不再逐 key 弹；
     连续两个签名构建读同一条目**不再弹**；无 identity 时退化为“每次升级最多一条”。

2. **崩溃/强杀会话恢复 2.0（P0，可靠性）**
   - 现状：强杀/崩溃可能丢标签或首启无主窗；只在优雅退出路径可靠落盘。
   - 落地：每 N 秒或标签结构变化时写轻量快照（窗口 id/标签 URL/顺序/pinned/
     group/active，滚动位置复用既有 `scroll-memory`）；启动检测 unclean exit
     （运行标记 + 时间戳），快照比 session-index 新则采纳；无窗口时强制开一扇；
     菜单/⌘K 增加 “Restore Previous Session”；快照损坏时逐窗降级。
   - 验收：`kill -9` → 重启恢复标签/组/活动标签；三次连续强杀不退化为空窗；
     快照损坏 fixture 能起主窗。

3. **历史全文检索（P0，浏览器基础/融合）**
   - 现状：History 只有标题/URL；读过但记不住标题的页面搜不到。
   - 落地：页面 `didFinish` 后按**opt-in**抓取正文前 N 千字（去脚本/样式/重复
     空白）写入独立索引文件（不进 `HistoryEntry`、默认不随云同步）；本地倒排/
     BM25（复用记忆检索的纯逻辑），History 面板与 ⌘K 展示命中片段+高亮；设置页
     提供开关、索引大小、清除索引；隐私说明。
   - 验收：fixture 两页正文各含唯一词；搜正文命中并给片段；关闭开关不抓取；
     清索引后搜不到；索引大小封顶；harness（分词语料/BM25/片段截取）。

4. **下载中心 2.0（P0，浏览器基础/替人干活）**
   - 现状：全局并发上限有；没有时段调度、低电量暂停、通用下载归类/去重。
   - 落地：队列项加 `scheduledStart`/`timeWindow`（开始时间/夜间窗口）；到点由
     Timer 启动；`ProcessInfo.isLowPowerModeEnabled` + 电池状态暂停并在恢复后
     续跑；通用下载支持按类型/日期/站点自动归档（规则可编辑）与同 URL/同名
     文件重复检测；完成通知合并。
   - 验收：fixture 下载排到 1 分钟后自动开始；低电量暂停/恢复；重复 URL 只留
     一份并提示；批量媒体引擎不回归（并发/磁盘预留/断点续传）。

5. **密码填充显式入口（P0，浏览器基础；修复 v0.7.31 回归）**
   - 现状：页面加载不再读 Keychain（避免弹窗），但也没有替代的填充入口。
   - 落地：`passwordDetect` 只在内存里查元数据；有存档凭据时在页面顶部/
     工具栏显示**非模态** “Fill saved password for host” chip；点击才读**这一条**
     （一次授权），填完可撤销；面板显示/复制与 Agent `fillLogin` 保留。
     绝不在页面加载时读 data。
   - 验收：fixture 登录页无存档→无 chip；有存档→chip；点击前零 data 读，
     点击后只读一条并填入；取消不发请求；密码不落日志。

6. **Agent 任务跨窗口接力（P1，Agent 基础）**
   - 现状：多窗口 session/工具寻址已有；没有把运行中任务从一个窗口交到另一个。
   - 落地：`AgentSessionStore` 增加 handoff（目标 window id、迁移消息/工具状态/
     队列/审批挂起；源窗口停机但不重发）；通知/菜单入口“移动到窗口…”；交接
     期间锁定输入，失败回滚；scheduled task 可改投递窗口。
   - 验收：A 窗发起长任务→交接 B 窗→B 继续同一回合且消息/用量不重复；A 窗
     状态为“已移交”；交接失败回滚到 A；桥/窗口注册表可断言。

7. **AI 标签整理（P1，融合）**
   - 现状：TabGroup 手动分组；没有按主题/站点自动整理与撤销。
   - 落地：⌘K/标签菜单 “Organize Tabs”：本地启发式（同站/标题关键词/时间簇）
     先分组；可选“用模型再细分”（仅发送标题+URL，确认后调用，成本入账）；
     生成组名/颜色、折叠、保留 active；一次撤销快照；不关闭任何标签。
   - 验收：15 个混合 fixture 标签→3–5 组、名称可读、active 不变；撤销恢复原
     顺序/组；模型失败回退启发式；不产生标签关闭。

8. **工作流定时与站点触发（P1，融合）**
   - 现状：录制/回放/桥/Agent 工具齐全；`Workflow` 无 schedule/trigger。
   - 落地：`Workflow` 增加 `schedule`（复用 `AgentScheduler` 的 recurrence）与
     `offerOnVisit`；定时到点在后台新建标签回放（不调模型），结果写活动中心+
     通知；访问匹配 host 的页面时给一次性 chip “运行工作流 X”（默认不自动跑）；
     敏感值仍走运行前的输入 sheet。
   - 验收：定时 fixture 工作流按时跑；站点访问出现 chip 且可忽略；不自动创建
     重复标签；失败步骤如实报告；harness（调度/触发解析）。

9. **监视中心 2.0（P1，替人干活/融合）**
   - 现状：PageWatch 单页 diff/阈值/AI 分析/通知都有；没有跨页汇总与每日摘要。
   - 落地：监视面板改为“监视中心”列表（状态/上次检查/最近变化）；新增每日/
     每周摘要（把各页 diff 汇总成一条，可写到备注/通知）；“只看有意义的变化”
     （忽略空白/时间戳噪声，可选 AI 判定）；一键暂停/恢复全部。
   - 验收：3 个 fixture 监视页产生变化→摘要含三页要点；噪声变化被过滤；摘要
     成本入账；暂停后不再检查/通知。

10. **更新后 What's New + 迁移助手（P0，可发现性）**
    - 现状：无更新说明页；钥匙串/同步迁移只能靠设置页发现。
    - 落地：按 `CFBundleVersion` 记录已读版本；更新后首启弹**一次**可关闭的
      What's New（本版亮点 + 发布页链接 + 需要的迁移 CTA：重新授权同步/钥匙串
      说明）；Help 菜单常驻 “What's New”；迁移完成后不再显示；不阻塞首窗。
    - 验收：版本号变化只弹一次；同一版本重启不弹；CTA 直达对应设置分区；
      无网络时静默降级不阻塞。

### 贯穿（不占独立条目）

- **质量门**：每项完成即跑 harness + 相关桥/fixture 探针；P0 全部完成后跑
  `tests/run.sh`、`tests/release-smoke.py`、clean Release 双架构零警告；**全绿且
  你过目后**才发版。
- **隐私**：历史正文索引、AI 标签整理、监视摘要都明确“发送了什么”；默认不进
  云同步；所有新密钥/令牌只进单条目 vault，不进日志。
- **兼容**：旧数据（session 快照/历史/工作流/密钥）缺字段即降级，不做破坏性迁移。
- **i18n**：新增文案补三语或确认走目录自动抽取；桥端点同步更新文档。
- **可发现性**：每个新能力至少有一个入口（菜单/⌘K/工具栏/设置），不做“只有桥
  能触发”的功能。

### 明确不在本版（避免范围失控）

- **Web 通知**：macOS WKWebView 没有公开的 notification permission delegate
  （本机 SDK 头文件核实），不做假 UI；等 WebKit 公开 API。
- **Dock 级 PWA .app 安装**：本版只做 App Mode 窗口；真正的独立 .app bundle/
  Dock 图标另立版本。
- **字节级带宽限速**：URLSession 无公开限速 API；本版做时段/并发/电源策略，
  不承诺 bytes/sec 滑动条。
- **Chromium 加密密码库直读**：涉及 Safe Storage/Keychain 依赖，保留 CSV。
- **跨源 iframe 工作流/DPP**、passkey、DASH 下载：平台/既有决策边界，维持现状。

> **实况（2026-10-22，v0.8.0 已发布）**：
> **P0 全部落地**——密码填充显式入口（3540724）、密钥单条目 app-secrets-v1
> （e7391f7，启动只读一条；稳定签名仍需 CI secrets）、崩溃/强杀多窗会话恢复
> （ab369eb）、浏览器数据导入（b07d7c3）、网页应用 App Mode（46fcbe3）、历史
> 正文检索（169bd00）、What's New + 迁移助手（b0ae82e）、下载中心 2.0
> （b11b723：定时/重复检测/低电量暂停/按类型归档）。
> **P1 已落地**——/agent/handoff 已在树内（核实，无需重做）、标签按站点整理
> + undo（75b653c）、工作流站点触发（7d4be57）、监视中心 + 24h 摘要
> （b18baa3）。
> **本批明确未做**（不假装完成）：稳定签名（需一次性证书/CI secrets）、
> 工作流**定时**触发（只做了站点触发）、监视每日定时推送与噪声过滤。
> 全量验收：harness **1209/0**、clean Release 本机零警告、release-smoke 22/22；
> 云端双架构零警告构建全绿后自动发布（tag a3f7555，build 541），产物已下载校验
> shasum/版本（0.8.0/541）并从非 DerivedData 路径启动（3 标签恢复）。

---

## v0.8.1 规划稿（2026-10-22）—— 可托付（信任 · 研究 · 收尾）

> 叙事：v0.8.0 把 Desire 变成能当主力的浏览器；v0.8.1 解决"敢不敢把活交给它"——
> 签名和钥匙串不再反复打扰；Agent 的副作用操作有审计、能撤销、可按站点授权；
> 读过的网页和本地文档能带着引用回答；工作流的"定时"、监视的"每日摘要"、
> 多窗口接力这些 v0.8.0 的半成品收尾；设置能被搜到，标签/网页应用更顺手。
>
> **版本原则不变**：P0 全部完成 + clean Release 双架构零警告 + harness/smoke 全绿 +
> 你过目后才发版；中途只提交，不发 Release。版本号按 v0.8.1 规划（内容版）。

### 现状依据（2026-10-22 核实）

- **签名**：Release 仍是 adhoc/linker-signed（designated requirement = cdhash），
  每次换构建读 `app-secrets-v1` 仍可能问一次；v0.8.0 把条目收敛到一条，但没有
  解决"跨版本稳定签名"。
- **Agent 副作用**：`ApprovalPolicyStore` 是**按工具名**放行/拒绝；审批历史有 200 条；
  文件写入/编辑、工作流回放、下载启动等**没有统一审计与撤销**（`writeFile`/`editFile`
  会直接覆盖，旧内容不留存）；没有"只允许该站点"的权限粒度。
- **研究**：v0.8.0 已有 opt-in 历史正文索引与关键词检索；没有"用自然语言问历史并
  给出来源引用"；当前页只有划词卡，没有页面级问答/引用跳转。`readURL`、`readDocument`、
  `readPdf`、`readSpreadsheet`、`ocrImage` 工具都在，但没有"一个文件夹的文档建索引 +
  问答 + 报告"的工作台。
- **设置检索**：只有快捷键页内部搜索；设置分区/行没有全局搜索，`SettingsSectionNavigator`
  已有深链能力可复用。
- **工作流**：v0.8.0 已做站点访问触发（`offerOnVisit`）；**定时触发未做**，也没有
  内置模板/导入导出模板库。
- **监视**：v0.8.0 有 Watch Center + 可复制 24h 摘要；**每日/每周定时推送、噪声过滤
  （时间戳/广告位/空白变化）未做**。
- **多窗口 Agent**：`/agent/handoff` 桥已在树内（v0.7.25），但**没有 UI 入口**；
  用户不知道任务可以移到另一扇窗。
- **标签整理**：v0.8.0 只做"按站点 ≥3 个成组"；没有按主题的模型细分、预览与命名。
- **网页应用**：App Mode 窗口/独立 data store/管理器已有；没有开机启动、全局快捷键、
  菜单栏入口；Dock 级独立 .app 仍未做。
- **标签资源**：每个标签已有 DOM 节点数、long task 计数、挂起/加载状态指标；没有
  一个按标签排序的资源面板与"一键挂起"入口。
- **站点动作**：现有功能散在 ⋯ 菜单（总结/监视/工作流/下载媒体/阅读）；没有按当前
  站点聚合的快捷动作栏。

主题分布：可靠性 1 · Agent 基础 2 · 融合 3 · 替人干活 2 · 浏览器基础 2 · 可发现性 2（共 12 项，部分跨主题）。

### 旗舰 A：研究助手（历史 + 当前页，带引用）

- **范围**：
  - **历史问答**：基于 v0.8.0 的本地正文索引检索 top-N 片段 → 一次旁路模型调用回答
    "我之前看过/记过关于 X 的内容"；答案中的每条引用带标题/URL/时间，可点击打开原页，
    并高亮命中片段（复用历史检索的 snippet）。索引未开启时明确提示去设置开启，不偷偷抓取。
  - **当前页问答**：页面正文/选中文本 → 回答带段落引用，点击引用滚到并高亮该段
    （复用 `selection-ai` 的页面侧能力，不新增注入面）。
  - 成本：一次问答一次旁路调用，记入会话成本；历史检索/片段抽取在本地完成。
- **验收**：fixture 三篇正文各含唯一事实 → 问一个只能从正文回答的问题 → 答案引用对应
  页面且链接可打开；未开启索引时给引导不报错；当前页问答引用可定位；成本入账。

### 旗舰 B：文档研究工作台

- **范围**：选择一个文件夹（或拖入多个 PDF/DOCX/XLSX/TXT/MD）→ 用现有端上读取管线
  抽文本（readDocument/readPdf/readSpreadsheet/readFile）→ 本地分块索引 → 对这批文档
  提问并给"文件名 + 页码/段落"引用 → 导出 Markdown/PDF 报告；批处理有进度/失败清单，
  不阻塞界面；索引和文件不上传（只有问答时选中的片段进模型请求）。
- **验收**：fixture 文件夹 3 个文档 → 索引进度/计数正确 → 问题引用到正确文件与片段 →
  导出的报告含引用；删除索引/关闭工作台不残留大文件。

### 主力件（P0 / P1）

1. **稳定签名 + 零钥匙串打扰（P0，可靠性；v0.8.0 遗留）**
   - 生成/导入一个稳定的代码签名 identity（自签名或现有 Apple Development；私钥只进
     CI secrets，不进仓库），release workflow 用它签名；本地 adhoc 构建仍可用。
   - 验收：连续两个签名构建读同一个 Keychain 条目**不弹授权**；未配置 identity 时
     构建照常（一次提示降级），发版说明写清。
   - 依赖：需要你生成证书/配置一次 GitHub secrets；代码与文档我先做好。

2. **Agent 操作审计与撤销 + 按站点授权（P0，Agent/可靠性）**
   - 统一"副作用动作"记录：文件写入/编辑（存旧内容快照）、工作流运行（工作流 id/
     步骤结果）、下载启动/取消、表单提交类工具；在 Agent 窗口/活动中心可查最近动作。
   - 撤销：文件编辑/移动可一键恢复旧内容；工作流/下载给出"回到运行前"可做的部分
     （不能撤销的明确标"不可撤销"）。
   - 审批策略加 `host` 维度：审批卡提供"本工具 + 本网站总是允许/拒绝"；无 host 的工具
     仍按工具名。保留审批历史。
   - 验收：假端点驱动 writeFile/editFile/click 三类动作 → 审计三条、文件编辑可还原、
     站点规则只对匹配 host 生效、不可撤销动作有明确标记。

3. **设置全文检索 + 深链（P0，可发现性）**
   - 设置页顶部搜索框：索引所有分区标题/行标题/副标题/关键开关，结果按分区分组；
     回车/点击跳到该分区并高亮目标行（复用 `SettingsSectionNavigator`，必要时加行锚点）。
   - ⌘K 同时收录设置项（执行即打开设置到对应分区）。
   - 验收：搜"同步/隐私/低电量/网页应用/监视"直达对应分区；无结果空态；不引第三方索引。

4. **工作流定时 + 模板库（P0，融合；v0.8.0 遗留）**
   - 定时：每个工作流可设 daily/weekly + 时间；到点后台新建标签回放（不调模型），
     结果写活动中心 + 通知；关闭期间到点下次启动补跑（口径同下载定时）。
   - 模板：内置 4–6 个安全模板（如"导出当前报表 CSV""批量打开收藏分组""站点搜索 +
     保存结果"），模板只含公开页面操作，敏感步骤默认占位；支持导出/导入 JSON。
   - 验收：定时 fixture 按点跑、结果可见；模板一键建工作流并可改；导入导出往返。

5. **监视每日摘要推送 + 噪声过滤（P0，替人干活；v0.8.0 遗留）**
   - 设置里选每日/每周时间；到点把 Watch Center 的 24h 摘要推送系统通知/收件箱；
     可选 AI 生成一段"真正重要的变化"（一次旁路调用，成本入账）。
   - 噪声过滤：忽略只有时间戳/访问计数/空白变化；数值监视只在跨阈值时算"有意义"；
     可在监视行开关。
   - 验收：fixture 页面只改时间戳 → 摘要不列该变化；改价格 → 列出；定时推送有记录。

6. **多窗口 Agent 接力 UI（P1，Agent）**
   - Agent 窗口/侧栏加"移动到窗口…"菜单（列出 `/agent/windows` 的窗口，显示忙/空闲），
     走既有 handoff；交接后源窗口显示"已移交"，目标窗口继续；失败回滚。
   - 定时任务投递目标可在任务行切换窗口。
   - 验收：两窗 E2E 交接 → 目标继续同一会话、消息/用量不重复；源窗清空；失败回滚。

7. **标签主题整理（模型细分）（P1，融合）**
   - 在 v0.8.0 站点分组基础上增加"按主题整理"：发送标签标题+URL（不发正文）→ 模型
     返回组名/分组 → **先预览**（可改组名/拖动）再应用；失败回退站点分组。
   - 撤销沿用现有快照；不关闭标签；成本入账。
   - 验收：混合 fixture 标签预览出 3–5 组、改名后应用、undo 还原；无 Key 时回退站点分组。

8. **Web Apps 2.0（开机启动 / 全局快捷键 / 菜单栏）（P1，浏览器）**
   - 每个 Web App 可选"登录时打开"（写 LaunchAgent 或登录项）、设置全局快捷键（复用
     快捷键 Store）、菜单栏快速打开；卸载时清理 LaunchAgent/快捷键。
   - **明确不做** Dock 级独立 .app bundle（继续是 App Mode 窗口）。
   - 验收：开启登录启动后重启（或模拟登录项）自动打开；快捷键打开；卸载清干净。

9. **标签资源中心（P1，浏览器/性能）**
   - 面板按标签列：DOM 节点数、long task 计数、媒体是否播放、挂起/加载、固定；按
     "资源占用"排序；一键挂起/恢复/关闭（关闭需确认）；显示当前内存压力状态。
   - 复用现有 `lastDomNodeCount`/`lastLongTaskCount`/`isSuspended`/内存压力观察，不引入
     私有 API；不承诺精确内存字节数（WebKit 无公开 per-tab 内存）。
   - 验收：fixture 多标签（含一个长任务页）→ 面板可排序、挂起/恢复生效；内存压力
     触发时挂起建议可见。

10. **站点动作栏（P1，融合/可发现性）**
    - 工具栏新增"This Site"入口（或 ⋯ 内聚合段）：按当前站点显示 Summarize / Watch /
      Run workflow / Download media / Reader 等适用动作，记住最近使用；新标签页隐藏。
    - 验收：视频页出现 Download media/Watch，文章页出现 Summarize/Reader；点击走既有
      实现；不重复造功能。

11. **密码健康检查（P1，浏览器/安全，选做）**
    - 用户显式点击"检查已保存密码"后，逐条读取（每次授权）计算弱/重复/过长未改；
      结果只在本机展示，不上传、不进模型；可跳转到对应站点改密。
    - 若实现成本高（逐条授权体验）则本版不做，宁可留给后续。

### 贯穿（质量门）

- **发版**：P0 全部完成；harness + release-smoke + clean Release 双架构零警告；
  你过目后 `scripts/release.sh 0.8.1`（云端同编译器全绿才建 tag）。
- **隐私**：研究索引/文档索引/密码健康默认本地；明确"哪些片段会发给模型"；
  不把正文索引写进云同步。
- **兼容**：新增字段用 Optional 保持旧文件解码；工作流/监视/设置迁移不破坏现有数据。
- **可发现性**：每个新能力至少一个 UI 入口（菜单/⌘K/设置），不做"只有桥能触发"。

### 明确不在本版

- **Dock 级 PWA .app 安装**（继续 App Mode 窗口；独立 app bundle/图标另立版本）。
- **Web 通知**（macOS WKWebView 无公开 notification permission delegate）。
- **passkey/WebAuthn**（依赖 Apple 的 web-browser entitlement，申请中）。
- **字节级下载限速**（URLSession 无公开限速 API）。
- **跨源 iframe 工作流/DPP**、DASH 下载（平台边界维持现状）。

---

## v0.8.2 规划稿（2026-10-22）—— 自己推广自己 + 把活交出去

> 叙事：v0.8.0 能当主力；v0.8.1 可托付（审计/授权/研究/文档/定时/摘要）。
> v0.8.2 把两条主线合成一条：**Desire 用自己的浏览器与 Agent 做自己的增长**，
> 同时把这套"接活 → 干活 → 交付 → 复盘"的能力交给用户干任何活。
> 运营不是外挂的营销脚本：推广素材、发布、监测、回复、数据回收全部在浏览器内完成，
> 由 Agent 驱动、用户点头、Jobs 留痕。
>
> 版本号按 **v0.8.2** 规划（内容版，不跨版本）。本稿只规划，过目后才开发；
> 中途只提交，不发 Release。

### 存量盘点（先确认不重复建设）

- **已有运营底座**：PromotionStore（目标/帖子/账号/经验/互动台账五类单一真相）、
  PromotionView（运营页）、promotion* 工具族、`/promote` 斜杠、桥 `/promotion/*`、
  每日采集/每周复盘/热点选题三个内置定时任务、发布前预检（标题/占位符/过度承诺/
  版本号/撞车/裸链）、机械洞察（平台表现/最佳星期）、帖子与账号的 metricHistory
  快照、PageShareCard（分享卡）、工作流录制/回放/定时、PageWatch、研究助手、
  文档工作台、收件箱、通知分级、审计与按站点审批。
- **缺口（本版要补的）**：
  1. **没有"战役"概念**：目标 → 内容散成单帖，没有 release/feature 维度的 campaign
     （渠道、素材、排期、状态、复盘一体）。
  2. **没有发布流水线**：起草靠人喊、发布靠手动；浏览器能填 composer，但没有
     "多平台草稿 → 素材 → 排期 → 人工确认发布 → 记录 URL → 采数据"的闭环。
  3. **没有提及雷达**：只能回访自己账号；外部社区/搜索里的提及、讨论、竞品对比
     没有监测入口（PageWatch 是页面 diff，不是关键词雷达）。
  4. **归因与实验缺失**：没有 UTM 规范、没有落地页/下载转化口径、没有 A/B
     （标题/钩子/时段）；只有事后浏览均值。
  5. **产品内没有"分享 Desire"入口**：分享卡存在，但没有一键生成带二维码/UTM 的
     推广卡与文案；What's New/菜单栏/站点动作没有"把这个功能分享出去"。
  6. **作业化不足**：采集/发布/雷达/回复都靠人在对话里盯；没有 Jobs 账本、
     后台执行、审批队列、回执。
  7. **批量数据**：趋势/竞品/榜单类"列表 → 表格"没有确定性采集作业。
  8. **模板**：运营 Playbook（发版宣传/功能聚焦/周报/回复/选题）没有沉淀成
     可复用、可参数化、可定时的定义。

主题分布：运营 6 · 替人干活 2 · Agent 基础 1 · 可靠性 1 · 可发现性 1（共 11 项，
按主主题计；部分跨主题）。

### 旗舰 A：增长驾驶舱（Growth Cockpit，P0，运营）

- 在现有 PromotionStore 上增加 **Campaign（战役）** 一层，不另起炉灶：
  - 字段：标题（如 "v0.8.2 发布"）、目标、渠道列表、状态（选题/起草/待发/发布中/
    已完成/复盘）、排期、素材（分享卡/截图/链接）、关联帖子、复盘结论。
  - UI：运营页升级为"战役 → 渠道 → 内容 → 数据"四段；内容日历（按 `plannedFor`），
    今日待发清单；预检结果内联展示（复用 PromotionPreflight）。
  - **一键从版本生成战役**：读 CHANGELOG / What's New / 产品页 / 仓库特性清单 →
    生成各平台草稿（不同语气/长度/标签）、UTM 链接、分享卡；草稿全部进选题/草稿箱，
    不自动发布。
  - 渠道风格档案：每平台保存语气/长度/标签/敏感词/最佳时段（可编辑，预置常见平台）。
- **验收**：对 `v0.8.2` 一键生成 4 个平台草稿 + 素材 + 排期；日历可见；预检能挡住
  占位符/超长/版本号不一致；无模型 Key 时明确提示而不是空跑。

### 旗舰 B：多渠道发布流水线（P0，运营/融合）

- 每个渠道定义"发布配方"：打开 composer 的 URL + 工作流（录制一次）+ 字段映射
  （标题/正文/标签/图片/链接）+ 成功判据（发布后 URL / 成功提示 / DOM 变化）。
- 执行：Jobs 里逐条跑——打开 composer → 填入（工作流确定性回放；账号密码走密码
  填充）→ **停在"待确认发布"** → 用户看一眼（可改）→ 批准 → 点发布 → 回执
  （URL/截图/确认文案）→ 自动登记 `markPublished` + 排程每日采数据。
- **红线**：任何公开发布/回复都必须人工批准；不提供"总是自动发布"；不做刷量/
  机器人/批量私信；失败可重试，回执说清卡在哪一步。
- **验收**：fixture 发帖页 → 草稿填入 → 未批准不发布 → 批准后 URL 入库；某平台
  composer 改版导致失败 → 回执给失败步骤与截图，不误报成功。

### 旗舰 C：提及雷达与回复台（P0，运营）

- **雷达**：对配置的关键词（产品名、版本号、竞品对比等）在指定站点/搜索入口定期
  检索（复用 readURL/研究助手/工作流；DPP 站点优先结构化），去重后进
  PromotionInteraction；高价值提及同时进收件箱。
- **回复台**：按平台语气拟稿 → 用户批准 → 浏览器发布回复（同上"人工确认"红线）→
  状态闭环；把有效的回复角度沉淀成 PromotionLesson。
- 监测自己账号下的评论/私信（已有）与外部提及（新）统一到一个队列。
- **验收**：fixture 提及页 → 雷达发现并去重 → 收件箱可见 → 拟稿 → 批准后回复 →
  状态 replied；重复提及不重复入队。

### 旗舰 D：产品内自推广入口（P1，运营/可发现性）

- **"分享 Desire"**：菜单栏 / Help / What's New 入口 → 生成分享卡（产品页截图 +
  二维码 + UTM 链接 + 一句文案），可复制/保存/走系统分享；不同渠道不同 UTM。
- **"分享这个功能"**：v0.8.1 的 Site Actions 增加入口——把当前页/选中文本/刚用的
  功能变成分享卡 + 平台草稿（进 Campaign）。
- **落地归因（P1，依赖服务端/页面）**：UTM 链接 + 可选隐私友好 beacon 到
  desire-api（访问/下载/安装口径）；未部署时降级为 UTM + 手工数据，不假装有漏斗。
- **验收**：菜单栏生成分享卡与文案；UTM 链接打开产品页带 tag；页面一键生成草稿。

### 基础件（把运营与干活跑起来）

5. **Work Queue 2.0（P0，替人干活/可靠性）**
   - 统一 `JobRecord` 与 Jobs 页面：战役/发布/采集/雷达/下载/定时/Agent 长任务
     一处可见（已有子系统用 adapter，不复制状态）；取消/重试/继续/批准/打开产物/
     查看回执；桥 `GET /jobs`、`POST /jobs/action`。
   - 验收：发布作业与下载同时跑，状态正确；关窗重开后账本还在；产物一键打开。

6. **后台 Agent Runner（P0，Agent 基础/可靠性）**
   - 定时/后台任务不再依赖活窗口：无会话时创建隐藏后台会话跑完整工具循环；
     审批进 Jobs/收件箱；token/时长/步数预算；连续失败暂停；重启后 interrupted
     可继续；一键停止所有后台作业；后台不允许静默 fullAccess。
   - 验收：关掉所有窗口，到点的每日采集/雷达仍执行；需要审批时停在 needsApproval
     而不是失败；批准后继续。

7. **Playbooks（P0，运营/融合）**
   - 技能（说明）+ 工作流（确定性）+ 参数 + 输出目标 = 可运行定义；一次运行一个
     Job；可从技能/工作流"另存为"；导入导出 JSON；可定时。
   - 预置运营模板：发版宣传、功能聚焦、每周运营周报、提及回复、热点选题、列表转
     表格；同时保留通用模板（网页简报/文件夹报告）。
   - 验收：带 URL + 渠道参数的 Playbook 表单运行；从当前页一键预填参数；定时走
     后台 Runner；导入导出往返。

8. **增长分析与实验（P1，运营）**
   - UTM 规范与链接生成；平台/时段/钩子维度对比（复用 PromotionInsights）；
     A/B 记录（同战役两个标题/封面，手动或分渠道）；周复盘升级为"下周做什么"
     （具体选题/渠道/时间），结论写 lessons 并注入下次起草。
   - 样本不足不给结论（沿用现有 ≥3 规则）；不编造漏斗数字。
   - 验收：两渠道同战役对比可读；A/B 记录可回看；周报给出可执行计划。

9. **作业回执与无人值守信任（P0，可靠性）**
   - 每个 Job 有 receipt：做了什么、证据（URL/截图/DOM/文件哈希/确认号）、成本、
     产物、可撤销性、失败原因；发布/回复类必须含"人工批准人 + 时间"。
   - 作业级预算/工具子集/按站点授权/审批队列/全局急停；不可逆动作（发布、支付、
     下单、删除账号）永远人工确认，不提供"总是允许"。
   - 验收：发布回执含 URL 与批准记录；超预算暂停；急停后无新动作；审计可查。

10. **列表 → 表格作业（P1，运营/替人干活）**
    - 确定性采集：起始 URL + 行/字段选择器（或 DPP 声明）+ 翻页方式 + 上限；
      跨页去重、缺失标注；预览前 20 行再写 CSV/XLSX；可定时覆盖/追加。
    - 运营用法：趋势榜/竞品功能表/社区话题清单 → 表格 → 喂给选题与复盘。
    - 验收：3 页 fixture 30 行去重后 28 行；翻页失败给页号；定时追加不重复。

11. **收件箱 = 运营/作业控制面 + "Do this for me"（P1，融合/可发现性）**
    - 收件箱合并：待批准发布/回复、提及、排期到期、失败可重试、完成待查看；
      一键转到对应 Job/Campaign 处理，不新建第二个收件箱。
    - 入口：选中文本/链接/页面右键 "Do this for me…"；⌘K 收录 Playbook 与运营
      模板；Site Actions 增加"用 Playbook 处理本页"。
    - 验收：待批准发布出现在收件箱 → 批准后作业继续；选中文本一键生成草稿。

### 贯穿（质量门）

- **发版**：P0 全完成；harness + release-smoke + clean Release 零警告；你过目后
  `scripts/release.sh 0.8.2`（云端同编译器全绿才建 tag）。
- **自推广验收（dogfooding）**：v0.8.2 自己的发布宣传必须用 Desire 的增长驾驶舱
  生成（草稿/素材/排期/发布/采数据），不接受手工外挂脚本；发布当天的宣传动作作为
  本版验收的一部分——浏览器先证明能推广自己，再拿去推广别的。
- **不静默失败**：任何作业/发布/回复结束都有状态与原因；发布类失败绝不误报成功。
- **运营红线**：不自动公开发布/回复（必须人工批准）；不做刷量/机器人/批量私信；
  尊重平台规则；不编造数据与热度；只推广自己有权推广的内容。
- **隐私**：运营数据本地；UTM/落地统计若启用必须匿名聚合、可关闭、不写个人信息；
  只有明确选中的片段进模型请求。
- **兼容**：Campaign/Job/Playbook 新字段用 Optional；现有 PromotionStore 五类数据
  与面板迁移不破坏；adapter 只读旧 store。
- **可发现性**：每个新能力至少一个 UI 入口（运营页/Jobs/收件箱/⌘K/右键/Site
  Actions），不做"只有桥能触发"。

### 明确不在本版

- **自动发布/自动回复**（红线，永远人工确认）。
- **刷量、买粉、机器人互动、批量私信**。
- **Dock 级 PWA .app 安装**、**Web 通知**、**passkey/WebAuthn**、**字节级下载
  限速**、**跨源 iframe 工作流/DPP**、**DASH 下载**（沿用平台边界）。
- **桌面级 RPA**、**团队协作/多用户**（先做单机可托付）。
- **文件整理作业、表单作业、密码健康**（让位给运营主线，下一版候选）。


## v0.8.3 规划稿（2026-10-23）—— DPP 驱动的运营台：有协议、有节奏、有回复、有数据

> 存量：v0.8.2 已交付增长驾驶舱（战役/渠道/草稿/发布准备/提及雷达/互动台账/
> Jobs/Playbooks/后台 Runner/A-B/周报）；DPP 已支持页面级/站点级声明、第三方
> 适配包、shadow DOM/同源 iframe、`pageExtract/pageAction/pageProtocol`、
> signals/events、按 (host, action) 审批与 DevTools 协议面板。
>
> 但运营层仍在**给每个平台写死选择器/工作流**：改版就坏、数据靠回访页面、
> 发布靠尽力而为的 composer 填表。v0.8.3 换底座——**运营优先走 DPP**：
> 站点（或我们自己）声明 views/actions/signals，Desire 确定性读取/执行；
> 没有适配就明确降级，绝不假装成功。
>
> 这才是"浏览器替人干运营"的差异：**任何后台，只要能声明，就能被确定性操作**
> ——不需要平台开放 API、不需要 API Key、不需要给每个站点写爬虫。
>
> 版本号 **v0.8.3**，包含 `5140979` 的五个修复（思考等级线值映射 / 记忆面板 /
> B 站灰卡 / YouTube 补播 / 批量任务持久化）。本稿只规划，过目后才开发；
> 中途只提交，不发 Release。

### 为什么是 DPP（四条路径，覆盖全部运营场景）

| 场景 | 做法 | 结果 |
|---|---|---|
| 自己的产品页/后台 | L2 声明块或 L3 SDK 写 `ops` 契约 | 原生结构化；站点改版自己同步，不依赖社区包 |
| 第三方平台（X/小红书/V2EX/掘金/HN…） | 官方或自定义适配包（纯 JSON，`desire/adapter-1`） | 不改站点也能确定性采集/填表/回复 |
| 公司内部系统/小众后台 | DPP Studio 现场生成**本地适配包** | 不需要 API、不写爬虫、数据不出本机 |
| 没有适配 | 通用 Agent/工作流 + 人工 + CSV/OCR | 明确显示"通用降级"，不伪造数据 |

DPP 的现有硬约束正好适合运营：适配包是声明式 JSON、零代码；`pageAction` 的
`effects`（local/outbound/persist/danger）走既有审批闸门；页面原生声明优先于
适配包——站点自己接入后适配包自然失效。

### 存量盘点（先确认不重复建设）

- **DPP 已有**：四形态解析（L0 JSON-LD / L1 data-dpp-* / L2 声明块 / L3 SDK）、
  `pageProtocol/pageExtract/pageAction`、signals/events、站点级 well-known、
  第三方适配包（文件/URL/目录）、shadow DOM/同源 iframe、审批链（per host+action）、
  DPP DevTools 面板、schema + `tools/dpp-validate.py`、产品页 SDK。
- **运营已有**：目标/帖子/账号/经验/互动、战役层、6 个渠道档案、确定性草稿
  （UTM/排期）、预检、composer 填表（停发布前）、提及雷达、回复拟稿/状态、
  A-B 标记、周报、Jobs/Playbooks/后台 Runner、分享卡、PageWatch、DailyBrief。
- **缺口**：
  1. **没有运营契约**：DPP 只有 article/forms/monitor 这类通用 profile，运营需要的
     metrics/comments/mentions/search/compose/reply 没有统一名字，工作台无法
     发现"这个平台支持哪些运营能力"。
  2. **没有官方运营适配包**：现有适配包偏"读文章"，没有账号数据、评论、搜索、
     发布/回复动作的运营包。
  3. **不能现场自定义**：写适配包要手写 JSON、手抄选择器、手动放目录；没有
     录制/预览/校验/修复的工作台；Agent 也不能代写。
  4. **运营动作没有 DPP 优先**：发布准备是通用选择器；回复只到拟稿；指标靠回访
     页面或 OCR。
  5. **没有适配健康度**：不知道某站点当前用的是哪个包、上次成功/失败、改版后
     哪些字段已失效。
  6. 时间视图/素材库/归因/竞品/实验/账号健康这些运营能力仍缺（见下）。

主题分布：DPP 运营底座 2 · 运营 6 · 跨栈数据 1 · 可靠性 1（共 10 项，按主主题计）。

### 旗舰 0：DPP Ops 契约 + 官方运营适配包（P0，DPP/运营）

- **`ops` profile 契约（约定，不是新 major）**：在 `protocolBody` 里声明一组
  运营语义名字，工作台据此发现能力；没声明就视为不支持，不猜：
  - **views**：`opsAccount`（handle/粉丝/认证）、`opsPosts`（id/title/url/
    publishedAt/views/likes/comments）、`opsMetrics`（日期区间+指标）、
    `opsComments` / `opsMentions`（author/text/url/createdAt）、`opsSearch`
    （结果列表）、`opsComposer`（标题/正文/提交按钮/登录提示）、`opsAnalytics`
    （平台侧点击/转化，可选）、`opsCompetitor`（价格/功能/changelog 条目）。
  - **actions**：`opsCompose`（**只填表，effects=local**）、`opsPublish`
    （persist + danger，必须人工批准）、`opsReply`（outbound，必须人工批准）、
    `opsSearch`（local）、`opsRefresh`（local）。
  - **signals**：`opsReady`、`opsLoginRequired`、`opsBusy`、`opsPosted`、`opsError`。
  - **context**：`channelSlug`、标题/正文上限、语气、建议节奏、数据日期口径；
    `auth.loginUrl` 给登录指引（**不存凭据**）。
  - **硬规则**：填表与提交必须是两个动作；提交/回复永远不自动调用；适配包
    必须标 `effects`，不允许"一个动作既填又发"。
- **官方运营适配包** `docs/dpp-adapters/ops/`：先覆盖用户实际在用的渠道（X /
  小红书创作中心 / V2EX / 掘金 / Hacker News；其余按真实 DOM 核对后增量）。
  每个包带 `opsVersion`、`verifiedAt`、`source`、能力清单；**只声明核对过的
  视图/动作**，读不到就少声明，不猜。仓库 raw 链接即安装源（现有
  `POST /dpp/adapters/install {url}` 直接可用）。
- **适配健康度**：按 host 显示当前生效的包/版本/来源、上次成功读取/动作、
  失败率、warnings；连续失败自动建议禁用（DPP 设计评审里的失败率建议）；运营页与
  DevTools DPP 面板同源。
- **验收**：URL 安装运营包；运营页显示各渠道"原生声明/适配包/通用降级"三种
  状态；fixture + 一个真实页面 `pageExtract(opsMetrics)` 数字正确；
  `pageAction(opsCompose)` 只填不发布；`opsPublish` 必须走审批。

### 旗舰 1：DPP Studio + Agent 协议作者（P0，DPP/运营）

- **站点作者路径（自己的产品）**：文档与 SDK 增加 `ops` 契约示例；产品页自己
  接入（L2）作为 dogfooding——声明版本/下载/分享/更新日志等运营视图。
- **自定义适配路径（别人的站点/内部系统）**：应用内 DPP Studio：
  - 用现有元素选择器圈出列表容器/字段/按钮，自动生成**保守多候选选择器**
    （id/data-*/aria/稳定 class；nth-child 标警告）；
  - 当场预览 `pageExtract` 的逐字段值与缺失项；`pageAction` 只做 fill-only
    试跑，**测试永远不点 persist/danger 动作**；
  - 保存为适配包（hosts/pathPrefixes/名称/备注/版本），**默认禁用**，用户
    过目后启用；导入/导出 JSON；显示来源与将影响的站点；
  - 改版修复：字段失败时并排显示旧/新选择器，生成补丁供确认。
- **Agent 协议作者**：新增 `draftDPP` / `repairDPP` 工具——Agent 读当前页面
  结构，产出符合 schema 的运营契约，跑校验，保存为**禁用草稿**并贴出差异；
  绝不自动启用、绝不自动执行 outbound/persist 动作。用户说"把这个后台接进来"
  就能在对话里完成 80%，剩下的是过目与启用。
- **验收**：fixture 站点 10 分钟内做出可用的 ops 适配包；抽取字段正确；
  compose 只填不发；坏选择器精确报字段；保存默认禁用；Agent 草稿通过
  `dpp-validate.py` 且保持禁用。

### 旗舰 2：DPP 驱动的运营日历 + 发布日 Runbook（P0，运营）

- **日历**：月/周视图聚合草稿 `plannedFor`、已发帖、战役节点；拖拽改期
  （盖戳供同步/周报）；今日队列到期/逾期；空状态不伪造内容。
- **节奏**：每渠道每周条数/偏好时段；建议槽位、错过标"已错过"并可顺延；
  不自动补发。
- **Runbook**：模板（版本发布/功能发布/复盘）生成 T-1 预告、T0 发布、
  T+1 跟进、T+7 复盘；每步声明需要的能力（`opsCompose`/`opsMetrics`/
  `opsReply`）与当前渠道的 DPP 就绪状态；缺适配的步骤显示"通用降级"及具体
  兜底；发布步骤生成 Job，停在待批准。
- **验收**：v0.8.3 战役生成 4 渠道 × 4 时间点；每步显示 DPP/降级；拖拽改期；
  今日队列正确；发布必须人工批准。

### 旗舰 3：DPP 回复台（P0，运营）

- 互动队列按等待时长/SLA/优先级排序；超时标橙/红；待回复计数进运营页与简报。
- **回复优先走 `opsReply`**：打开互动 URL → DPP 动作填回复（可编辑）→
  **停在发送前**；用户按发送后 Mark replied。适配包只声明填表也行（fill-only），
  提交由用户完成；没有适配时退回复用 composer 填表 + 人工发送。
- 渠道回复模板与 lessons 注入拟稿；**不自动回复、不批量私信**；失败回执
  精确到步骤与选择器。
- **验收**：fixture 有 ops 适配 → 填入回复未发送 → 审批链正确 → Mark replied；
  无适配 → 明确"通用降级"；重复提及不重复入队。

### 基础件

4. **DPP 采集与归因（P1，运营/跨栈）**：指标采集优先 `opsMetrics`/`opsAccount`
   视图（带 `adapter@version` 来源），按天去重；`opsAnalytics` 能提供平台侧
   点击时并入漏斗。UTM 链接 + desire-api 匿名事件（page_view/download_click/
   first_launch）仍用于**落地页之后**的漏斗；无采集端点时显示"归因未配置"，
   无适配时明确降级到 CSV/OCR。不存 IP/cookie/PII，可关闭。
5. **DPP 竞品/市场监测（P1，运营）**：竞品价格/功能/changelog 用适配包或页面
   原生 `opsCompetitor` 视图；变化进周报，一键转选题/经验；无变化保持安静；
   不做大规模爬取。
6. **DPP 账号健康（P1，可靠性）**：`opsLoginRequired` 信号 + `opsAccount` 视图，
   发布前显示 Ready / Login required / Adapter missing / Composer changed；
   只读检查，不读 Keychain、不发布。
7. **运营简报 2.0 + 一键开始今天的运营（P1，运营/融合）**：DailyBrief 增加
   今日到期/逾期、待回复、战役进度、7 日指标变化、各渠道 DPP 就绪；
   "Start today's ops" 跑 Playbook（采数据 → 查到期 → 拟回复 → 出简报），
   发布/回复仍走审批。
8. **实验生命周期（P1，运营）**：假设、变体（关联帖子）、主指标、计划样本、
   开始/结束、决策（采纳/否决/证据不足）；指标优先来自 `opsMetrics`；样本不足
   明确说"证据不足"；决策沉淀为 lesson 注入下次起草。
9. **指标导入（P2，运营）**：平台导出 CSV/TSV 与后台截图 OCR，仅在无适配/无
   采集端点时使用；按帖子 URL/标题落快照、同日去重；报告标注"导入"来源。

### 贯穿（质量门）

- **发版**：P0 全完成；`tests/run.sh` 全过（ops 契约校验、日历槽位/节奏、
  runbook 生成、回复 SLA、漏斗聚合、实验阈值等纯逻辑必须进 harness）；
  release-smoke；clean Release 零警告；你过目后 `scripts/release.sh 0.8.3`。
- **自推广验收（dogfooding）**：v0.8.3 自己的发布必须走新链路——产品页用
  `ops` 声明（L2）、渠道用官方运营包、T-1/T0/T+1 走日历/Runbook、首日提及走
  回复台、数据用 DPP 采集 + 归因看漏斗。浏览器先证明能运营自己。
- **不静默失败**：每个作业/发布/回复都有状态与原因；DPP 字段/动作失败精确到
  选择器与步骤；无适配/未配置/样本不足如实说。
- **运营红线**：不自动发布/回复；不刷量/买粉/机器人/批量私信；尊重平台规则；
  不编造数据与热度；只推广有权推广的内容。
- **DPP 安全**：适配包纯 JSON、零代码；导入默认禁用并显示来源/hosts；提交/回复
  类动作必须 `effects=persist/outbound` 且走既有审批；Studio 测试不触发副作用；
  私域适配包只存本机；不允许远程包执行任意 JS。
- **兼容**：Campaign/Post/Runbook/Asset/Adapter 新字段用 Optional；现有五类
  数据与面板不破坏；`ops` 是 profile 约定，不改 `desire/1` major。
- **可发现性**：每个能力至少一个 UI 入口（运营页/日历/DPP 面板/Jobs/收件箱/
  ⌘K/右键），不做"只有桥能触发"。

### 明确不在本版

- **自动发布/自动回复/自动私信**（红线，永远人工确认）。
- **刷量、买粉、机器人互动、批量私信**。
- **远程适配包执行任意 JS / 代码插件**（只允许声明式 JSON；`runJS` 仍默认禁用）。
- **团队协作/多用户、CRM/计费、邮件 newsletter 基础设施**（先做单机可托付）。
- **广告投放/买量**、**多品牌/多产品工作区**（先服务 Desire 自身的增长）。
- **桌面级 RPA、passkey/WebAuthn、DASH 下载**（沿用平台边界）。

### 建议批次

- **第一批**：旗舰 0 契约 + 官方运营包 + 健康度；旗舰 1 Studio + Agent 作者。
- **第二批**：旗舰 2 日历/Runbook + 旗舰 3 回复台 + 6 账号健康。
- **第三批**：4 采集/归因 + 5 竞品 + 7 简报 + 8 实验 + 9 导入兜底。
- 每批独立提交；P0 全绿且你过目后才发版。


## v0.8.4 规划稿（2026-10-23）—— 运营自动化闭环：每天自己跑、自己攒、自己报告

> v0.8.3 交付了运营台的全部**能力**（日历/Runbook/回复台/归因/竞品/导入/实验），
> 但它们都是**被动的**——用户说了才动。真实的运营是每天循环：到点采数据 →
> 扫提及 → 拟回复 → 检查排期 → 出简报，一周再出周报和实验结论。
> 这版把这些能力串成一个**不需要人盯的每日自动循环**，再把渠道适配包补齐
> （用户实际在用的渠道用 Studio 现场生成），让运营从"工具箱"变成"员工"。
>
> 版本号 **v0.8.4**（内容版，不跨版本）。包含 v0.8.3 之后的部署与实测反馈修复。
> 本稿只规划，过目后才开发；中途只提交，不发 Release。

### 存量盘点（先确认不重复建设）

- **v0.8.3 已有**：`ops/1` 契约、DPP Studio、官方运营包、日历/今日队列、
  Runbook（T-1/T0/T+1/T+7）、回复台（DPP `opsReply` 只填不发）、账号健康、
  运营简报 2.0、增长实验、竞品监测（Market Watch）、CSV/TSV 导入、
  归因转化（growth_events + beacon + Attribution 漏斗）、Playbooks、
  Jobs/后台 Runner、每日采集/每周复盘/热点选题/提及雷达四个定时任务。
- **缺口**：
  1. **四个定时任务各自为政**——每日采集、提及雷达、热点选题、周报各跑各的，
     没有"今日运营循环"把结果汇总成一条待办（用户要分别看四份输出）。
  2. **没有每日自动内容排期**——日历上到期草稿只提醒不推进；Runbook 步骤
     到期不发 Job；"今天该发什么"需要用户自己看。
  3. **渠道适配包缺口**——官方包只覆盖公开页面（V2EX/HN/掘金文章），
     X/小红书/知乎/公众号等需要登录的渠道没有适配包，用户需要 Studio 逐个生成。
  4. **素材库是空壳**——`PromotionCampaign.assets` 只有字段，没有 UI/生成/变体。
  5. **归因数据没有回流创作**——Attribution 面板只展示，没有"哪条内容效果最好
     → 生成同角度选题"的回流。
  6. **文件整理/表单作业/密码健康**——v0.8.2 让位给运营主线的候选，本版收编。
  7. **DPP Studio 的可视化圈选**——v0.8.3 只做了 JSON 编辑 + 只读测试，
     元素圈选还没接。

主题分布：运营自动化 4 · 渠道接入 2 · 替人干活 3 · 浏览器 1（共 10 项）。

### 旗舰 A：每日运营循环（P0，运营/自动化）

把散落的定时任务收进一条**有状态的每日循环**，结果汇总成一条收件箱待办：

- **循环编排**（`OperationsLoop`，后台 Runner 驱动）：
  1. 采集（复用每日采集任务，产出指标快照）
  2. 提及扫描（复用 Mention Radar，产出互动台账）
  3. 排期检查（扫日历今日/逾期 → 到期草稿标"该发"、Runbook 步骤标"该做"）
  4. 回复检查（扫互动台账待处理 → 超 SLA 的标"该回"）
  5. 竞品检查（扫 Market Watch 来源 → 变化标"该看"）
  6. 归因读取（拉 `/growth/summary`，与上次比变化）
  7. 汇总 → **一条收件箱待办**（"今日运营：3 件事"），展开逐件处理/一键交 Agent
- 循环结果进 Jobs 账本；可从运营页手动触发（▶ 按钮升级）或定时自动跑。
- **红线不变**：发布/回复必须人工批准；循环只做采集/汇总/拟稿，不自动发布。
- **验收**：定时到点 Jobs 里出现循环 Job；收件箱一条"今日运营 N 件事"；
  逐件处理刷新状态；手动触发同链路。

### 旗舰 B：渠道适配包实战（P0，DPP/运营）

- **Studio 圈选（补 v0.8.3 缺口）**：DPP Studio 增加"从页面圈选"——在当前
  YouTube/小红书/知乎页面上，用现有元素拾取器点选列表/字段/按钮，自动生成
  保守多候选选择器并填入 JSON；仍保存为禁用草稿。
- **用户实际渠道的适配包**（需用户登录后逐个生成，不走公开包）：
  - X：`opsComposer`（填推文）+ `opsReply`（只填不提交）
  - 小红书创作中心：`opsMetrics`（笔记数据）+ `opsComposer`（图文笔记）
  - 知乎创作者：`opsMetrics`（回答/文章数据）
  - 公众号后台：`opsMetrics`（文章数据）
- 每个包生成后在 Attribution 面板看到该渠道 readiness 从"通用降级"变"已就绪"。
- **验收**：每个渠道 `pageExtract opsMetrics` 数字正确、`pageAction opsCompose`
  只填不发、适配包默认禁用待用户启用。

### 旗舰 C：归因 → 选题回流（P0，运营）

- Attribution 面板每条已发帖有归因数据（`growth_events` 按 UTM 归因）。
- 新增"做得好的内容"区块：按点击率/安装率排序，显示 top 3 与最差 1。
- 每条可一键"生成同角度选题"——把表现好的标题/角度/渠道交给 Agent
  （`promotionSave status=idea`），由模型改写成新选题。
- 周报新增"归因洞察"段（替代手写"下周建议"里的猜测）。
- **验收**：本地 fixture 归因数据 → 面板排序正确 → 一键生成选题入库。

### 基础件

4. **素材库与渠道适配（P1，运营）**：`PromotionCampaign.assets` 有字段没 UI。
   新增素材库——从截图/分享卡/上传图片添加素材，按渠道规格生成变体
   （X 16:9 / 小红书 3:4 / OG 1200×630），挂到战役/草稿；不上传第三方。
5. **文件整理作业（P1，替人干活）**：v0.8.2 延期候选。给定目录 + 规则
   （按扩展名/日期/正则），Agent 整理文件到子目录；预览再执行；审计记录。
6. **密码健康（P1，替人干活）**：扫已保存密码——弱密码/重复密码/过期提醒
   （不上传任何数据，全部本地判定）；结果进运营安全报告。
7. **表单作业（P2，替人干活）**：给定 URL + 表单字段映射（DPP 声明或手填），
   Agent 批量填表提交（每条人工批准）；产物进 Jobs。
8. **运营数据同步域（P2）**：PromotionStore 进同步（第十一类域）——
   多设备共用目标/帖子/账号/实验；沿用 `ops/1` 同款加密。

### 贯穿（质量门）

- **发版**：P0 全完成；harness 全过；release-smoke；clean Release 零警告；
  你过目后 `scripts/release.sh 0.8.4`。
- **自推广验收（dogfooding）**：v0.8.4 自己的发布流程走每日循环——
  到点自动采数据/扫提及/查排期 → 收件箱一条待办 → 逐件处理 → 周报含归因洞察
  与实验结论。浏览器先证明能自己跑运营，再拿去运营别的。
- **不静默失败**：循环 Job 的每一步都有状态与原因；无适配/未配置/样本不足如实说。
- **红线**：不自动发布/回复；不刷量；不编造数据；循环只做采集/汇总/拟稿。
- **隐私**：归因/运营数据本地 + 匿名聚合（v0.8.3 已定的边界不放宽）。

### 明确不在本版

- 自动发布/自动回复（红线）。
- 多品牌/多产品工作区（等第二个产品出现再抽象）。
- 广告投放/买量。
- passkey（等 Apple entitlement 批复）。
- 桌面级 RPA（表单作业是第一步，不是通用 RPA）。

### 建议批次

- **第一批**：A 每日循环 + C 归因回流 + 旗舰 B Studio 圈选。
- **第二批**：4 素材库 + 5 文件整理 + 6 密码健康。
- **第三批**：7 表单作业 + 8 运营同步域（可选，P2）。
- 每批独立提交；P0 全绿且你过目后才发版。


## v0.8.5 规划稿（2026-10-24）—— 多设备与生产就绪：浏览器跨设备一致 + 本体打磨

> v0.8.x 五个版本把 Agent、运营台、归因、素材库、密码/文件/表单工具全部建好。
> 但这些都是**单机能力**——运营数据不跨设备、多窗口 Agent 联动没有 UI、
> 浏览器基础体验久未打磨、密码填充还是手动。v0.8.5 回归本位：
> 把已有的能力**跨设备打通**，把浏览器本体**回归打磨**，把 deferred 的
> 多窗口/密码/iframe 逐项收口。这是一个**大版本**——0.9 意味着"快到 1.0"。
>
> 版本号 **v0.8.5**。包含 v0.8.4 发布后的实战反馈修复。本稿只规划，
> 过目后才开发；中途只提交，不发 Release。

### 为什么是 0.9（不是 0.8.5）

0.8.x 五个版本的主线是**单机运营**——从工具箱到自动化到归因，全在本机。
0.9.0 的主线是**多设备与生产就绪**——运营数据跨设备同步、浏览器基础回归、
密码自动填充、DPP 跨源收口。这是能力层面的跨越，值得升 minor。

### 存量盘点（不重复建设）

- **同步已覆盖**（十类）：bookmarks / quickdials / reading_list / keyboard_shortcuts /
  settings / agent_memory / agent_prefs / history / whiteboard / workspace。
- **未同步**：PromotionStore（目标/帖子/账号/实验/互动/战役/七类数据）、
  JobStore（JobRecord）、PasswordStore（密码元数据——密码本体已 Keychain）。
- **多窗口 Agent**：`/agent/handoff` 桥在树内（v0.7.25），菜单入口已做（v0.8.1），
  但缺"运行中任务移交"和"跨窗口 Agent 面板状态同步"。
- **浏览器基础**：标签/导航/搜索/阅读在 0.6.x 打底后未大改；
  启动基线 632ms；流式卡顿已修但大页面守护/内存回归未扫。
- **密码**：保存/自动填充已做但 v0.7.31 关闭了自动填充（逐条弹窗）；
  v0.8.0 加了显式入口 chip；但填充后的"更新已存密码"没有。
- **DPP**：跨源 iframe（宿主 frame API）在评审遗留；L1 属性扫描不进 shadow DOM。

### 旗舰 A：运营数据同步（P0，融合/跨设备）

PromotionStore 进同步（第十一类域），沿用现有 sync 引擎 + 加密：

- **域设计**：`promotion` 一个域承载七类数据（目标/帖子/账号/实验/互动/战役/竞品来源）。
  每条记录的 `client_id` = 记录 UUID 的 HMAC（与 agent_memory 同款）；
  `payload` = 密文 JSON（AES-256-GCM，主密钥 HKDF 派生）。
- **类型分片**：payload 内带 `kind: goal|post|account|experiment|interaction|campaign|competitor`
  （同 agent_memory 的枚举分片模式）；pull 侧按 kind 分发到对应 store。
- **冲突**：LWW（client_updated_at），与现有域一致；删除走 tombstone。
- **适配包不同步**（设备本地，含 URL 可能有隐私）。
- **验收**：双设备 E2E——桌面建目标/帖子 → sync → Remote/iOS 可见 →
  对端修改 → sync → 桌面 LWW 收敛；tombstone 正确清理。

### 旗舰 B：多窗口 Agent 联动 UI（P0，Agent/浏览器）

v0.8.1 的菜单入口只有"移交会话"，这版补齐：

- **Agent 面板跨窗口同步**：Agent 面板的状态行/进度/流式输出跨窗口可见
  （每个窗口的 Agent 面板能看到其他窗口的活跃会话摘要）。
- **运行中任务移交**：工具调用中断点保存 → 目标窗口从断点继续。
- **会话列表面板跨窗口**：会话列表面板显示所有窗口的会话（含运行状态）。
- **验收**：双窗口同时开 → 窗口 A 的会话在窗口 B 可见 → 移交后 A 恢复空闲。

### 旗舰 C：浏览器基础回归（P0，浏览器基础）

逐项打磨浏览器核心体验（v0.6.x 打底后的首次回归）：

1. **地址栏升级**：内联建议（历史/书签/搜索）改为即时下拉——现有建议只在
   NewTabPage 搜索框上，改为任意页面输入 → 下拉建议即时出现；键盘 ↑/↓ 全链路。
2. **标签页增强**：标签预览（hover 缩略图）；拖拽排序体验回归；
   固定标签（pin tab）已有——补"关闭固定标签需确认"。
3. **阅读模式增强**：注释导出（Markdown）；阅读进度同步进 workspace 域。
4. **下载体验**：下载完成通知带"打开/在 Finder 显示"操作按钮。
5. **性能回归**：启动 ≤700ms 重扫（当前 632ms）；大页面守护重扫
   （100k DOM 节点阈值）；内存基线（50 标签 ≤1.5GB）。
- **验收**：地址栏在任意页面输入 → 下拉建议即时出现；hover 标签预览；
  阅读注释可导出；性能指标达基线。

### 基础件

5. **密码自动填充 v2（P1，替人干活）**：表单检测到登录表单且本站有存档
   → 自动填入用户名（密码仍需点击确认）；填充后如密码不匹配 →
   提示"更新已存密码"；按站点粒度可关闭。
6. **DPP 跨源 iframe（P1，DPP）**：宿主经 `WKFrameInfo.frame` API 跨源查询；
   协议声明 `frame:` 前缀选择器（设计评审遗留）。
7. **远程命令执行（P1，Remote/跨设备）**：iPhone Remote 发"帮我做 X" →
   Mac 收到 → 后台 Runner 执行 → 结果推回 iPhone；复用后台 Runner + 中继。
8. **代理感知（P2，浏览器）**：系统代理变化自动重载标签页；
   代理不可达时标记标签状态（不静默超时）。

### 浏览器基础回归明细（P0，浏览器基础）

9. **地址栏建议增强**：已有基础（SelectedTabContent overlay + 键盘导航）。
   增强：最近历史条目按频率加权排序；粘贴 URL 自动跳过建议（直接导航）；
   `Tab` 键补全到首个命中。
10. **标签增强**：关闭固定标签时弹确认（防误触）；拖拽排序动画平滑化。
11. **阅读模式注释导出**：现有 exportText 只到剪贴板；增加"导出为 .md 文件"
    （NSSavePanel 选路径，文件含页面标题 + 高亮 + 备注）。
12. **下载体验增强**：批量下载完成通知摘要面板（已完成/失败/总大小/耗时），
    而非逐条通知；面板可直接打开文件夹。
13. **性能回归**：启动路径审计（⌘R 前后日志对比）；内存基线（50 标签）；
    大页面守护重扫（100k DOM 节点阈值是否仍有效）。

### 贯穿（质量门）

- **发版**：P0 全完成；harness 全过；release-smoke；clean Release 零警告；
  你过目后 `scripts/release.sh 0.9.0`。
- **自推广验收（dogfooding）**：v0.8.5 发版后，双设备使用真实运营数据——
  桌面建内容 → iPhone 看到目标进度 → 回复台在任一设备处理 →
  归因数据双设备一致。
- **不静默失败**：同步冲突/密码填充失败/跨源受限都有明确 UI 状态。
- **红线**：同步永远 E2E 加密；密码本体永远 Keychain 不出站；
  自动填充可按站点关闭。
- **兼容**：同步域向后兼容（旧设备 pull 到 promotion 域返回 404 = 忽略）。

### 明确不在本版

- passkey（等 Apple entitlement）。
- 响应式模式的 pixelRatio/真节流（WebKit 限制）。
- 多品牌工作区（等第二个产品）。
- 广告投放/买量。
- 通用 RPA。

### 建议批次

- **第一批**：A 运营同步 + B 多窗口联动（两者都动 Agent/Sync 核心，同步推）。
- **第二批**：C 浏览器回归（地址栏/标签/阅读/下载/性能）。
- **第三批**：5 密码 v2 + 6 DPP iframe + 7 Remote 命令 + 8 代理感知。
- 每批独立提交；P0 全绿且你过目后才发版。


## v0.8.6 规划稿（2026-10-25）—— 浏览器核心增强：效率 · 洞见 · 安全

> v0.8.3–0.8.5 三个版本的重心在运营台。v0.8.6 回归浏览器本体——
> 地址栏/标签/下载/搜索/隐私这些**每天碰几十次**的功能，
> 用真实效率提升把使用摩擦降到最低。
>
> 版本号 **v0.8.6**（内容版，不跨版本）。本稿只规划，过目后才开发。

### 存量盘点

- **已有**：⌘K 五源检索（命令/标签/书签/历史/会话）、自定义搜索引擎关键字
  （`gh rust` 语法）、per-site 设置（zoom/dark/auto-play/fonts）、
  Tab hover 预览、固定标签、标签分组（手动+AI）、阅读高亮+备注+导出、
  HTTPS 自动升级、 Cookie 弹窗自动处理、FindBar、密码 chip（v0.8.0）、
  下载面板+批量引擎、Private window、图片 OCR、划词工具条。
- **缺口**：
  1. **地址栏没有"切换到标签"匹配**——输入已在打开标签里的 URL 时，
     应显示"切换到该标签"而不是重复导航（Chrome 核心功能）。
  2. **地址栏没有内联计算器**——`123*456` 直接显示结果。
  3. **下载面板无实时速度**——只显示进度条和字节数，没有 KB/s。
  4. **权限没有汇总面板**——camera/mic/location 分散在各站弹窗，
     没有"所有网站 × 权限"矩阵视图。
  5. **Find-in-page 无匹配计数**——"3/17" 的位置指示器缺失。
  6. **无 Vim 模式**——j/k 滚动、x 关标签、gg/G 顶部/底部。
  7. **书签无标签系统**——不能给书签打 tag 或建智能文件夹。
  8. **无 per-site 用户脚本**——现有 user scripts 是全局的，无法按站点启用/禁用。
  9. **历史无时间线视图**——只有列表，没有可视化时间线。

### 旗舰 A：地址栏/万能栏（P0，浏览器基础）

1. **"切换到标签"匹配**：输入的 URL/host 与已打开标签匹配时，建议列表
   首位显示"⧉ 切换到 {标题}"而非重复导航；回车/点击跳到那个标签并高亮。
2. **内联计算器**：输入数学表达式（`123*456`、`15% of 200`）→ 首条建议
   显示结果 + 复制；不导航。
3. **开放标签匹配**：输入文字与已打开标签标题匹配 → 建议"切换到该标签"。
4. **Tab-to-Search**：输入自定义搜索引擎关键字后按 Tab → 地址栏切换为
   "在 {引擎名} 中搜索"模式（同 Chrome 的 Tab-to-Search）。
- **验收**：输入 `example.com`（已打开）→ 首条"切换到标签"；
  输入 `123*456` → 首条"56088"；输入 `gh ` + Tab → 地址栏变搜索模式。

### 旗舰 B：隐私与安全面板（P0，浏览器/隐私）

1. **权限汇总面板**：设置新增"网站权限"页——所有已授权/拒绝的站点 ×
   权限类型（camera/mic/location/notification/download）矩阵；每格可改。
2. **追踪器拦截指示器**：工具栏锁图标旁显示拦截计数（本页拦截了 N 个
   追踪器/广告）；点击显示明细（哪些域名被拦、按哪个列表）。
3. **HTTPS 状态增强**：锁图标点击弹层显示证书摘要（颁发者/有效期/协议）。
- **验收**：权限面板可批量允许/拒绝；拦截计数与 ContentBlocker 统计一致。

### 旗舰 C：搜索与效率（P0，浏览器基础）

1. **Find-in-page 匹配计数 + 样式增强**：FindBar 显示 "3/17"；
   匹配高亮改为圆角胶囊（同 Chrome）；Enter 循环下一个。
2. **Vim 模式**（可选开关）：设置 › 实验 › Vim 模式——
   `j/k` 上下滚动、`h/l` 左右、`gg/G` 顶/底、`x` 关标签、`t` 新标签、
   `/` 进入查找、`Esc` 退出模式。仅当焦点在页面（非输入框）时生效。
3. **书签标签系统**：书签可打 tag；⌘⇧F 或命令面板按 tag 过滤；
   智能文件夹（tag 组合自动聚合）。
4. **多标签搜索**：⌘⇧F 增强——新增"搜索已打开标签页内容"模式
   （executeJS 抓各标签正文，客户端匹配，不高亮、只跳转）。
- **验收**：FindBar 显示位置计数；Vim 模式仅页面焦点生效；
  书签 tag 可过滤；多标签搜索返回匹配标签列表。

### 基础件

5. **下载速度实时显示（P1，浏览器）**：下载面板每行显示当前 KB/s；
   批量引擎汇总行显示总速度。底层用 `progress` 回调的时间差计算。
6. **站点权限批量管理（P1，浏览器）**：权限汇总面板的子功能——
   按权限类型列出全部已授权站点，批量撤销。
7. **标签内存指示器（P2，浏览器）**：Tab hover 预览里显示该标签
   大约内存占用（webview process 的 approximatedMemoryFootprint）。
8. **历史时间线（P2，浏览器）**：设置 › History 增加"时间线"视图——
   按小时分组的可视化时间线（类似 Chrome History 的日期分组增强版）。

### 贯穿（质量门）

- **发版**：旗舰 A+B+C 全完成；harness 全过；release-smoke；
  clean Release 零警告；你过目后 `scripts/release.sh 0.8.6`。
- **dogfooding**：自己用一周——地址栏算器/切换标签、FindBar 计数、
  Vim 模式日常滚动、权限面板管理真实站点权限、书签 tag 分类。
- **不静默失败**：计算器无法解析时不出结果（保持普通搜索）；
  Vim 模式仅页面焦点生效（输入框不劫持按键）。
- **隐私**：权限面板只读本机存储的决策，不上传。

### 明确不在本版

- 垂直标签栏（侧栏已有会话列表/Agent，混合后复杂度大增）。
- Tab stacking（折叠组已有标签分组替代）。
- 插件商店/分发平台（插件系统已有 Load unpacked + .msex 导入）。
- 内置 VPN / 代理（需要网络基础设施）。
- 同步域新增（v0.9.0 已加 promotion，密码填充在 Keychain 不出站）。

### Agent 基础增强（P0/P1，Agent）

9. **Skill 导入/导出 + 商店骨架**（P1，Agent）：Skill 系统已有（SKILL.md +
   frontmatter + useSkill），缺**打包分发**——导出 .skill 包（zip：SKILL.md +
   附带文件）、导入 .skill、Skill 面板"分享"按钮（AirDrop/拷贝路径）。
   商店骨架：设置 › Skills 增加"从 URL 安装"（GitHub raw 链接即装，
   同 DPP 适配包模式）。验收：导出 → 删除 → 导入 → 技能恢复全链路。
10. **工具使用分析（P2，Agent/可发现性）**：Agent 面板新增"工具统计"页——
    过去 7/30 天每个 Agent 工具的调用次数、成功率、平均耗时（从轨迹
    `toolDurationMs` 派生）；帮用户发现"哪些工具最常用/哪些总失败"。
    可发现性：能力页自动跟上（toolDefs 生成索引已有）。
11. **会话摘要搜索（P1，Agent/融合）**：⌘⇧F 或 /search 命令——
    搜索**全部历史会话**的内容（不只标题），用 BM25 + 向量（已有基础设施）
    打分；结果跳转到会话并高亮命中轮次。此前 recallConversation 只按 id。
    验收：fixture 会话内容含关键词 → /search 命中并跳转。

### 融合增强（P1，融合/替人干活）

12. **网页变更监控 → Agent 分析**（P1，融合）：PageWatch 已有（0.7.x），
    新增"变更自动分析"选项——检测到变化后自动让 Agent 分析变化含义
    （一条模型调用，不改页面）；结果进通知。可按来源开关。
13. **下载智能建议**（P1，融合/替人干活）：粘贴/点击一个视频/文件 URL 时，
    Agent 面板自动建议"用 downloadMedia 下载？"；批量 URL 时建议用
    批量引擎。可按站点关闭。
14. **阅读模式 Agent 摘要**（P1，融合）：Reader 模式增加"AI 摘要"按钮——
    当前文章让 Agent 做一次摘要/要点提取/翻译（用旁路调用，不占回合），
    结果覆盖在阅读面板底部（可展开/收起）。
    验收：fixture 文章 → AI 摘要 → 内容相关、非编造。

### 可靠性与质量（P1，可靠性）

15. **启动路径审计**（P1，可靠性）：启动日志（lap() 已有）自动分析——
    每次 Debug 构建后打印 top 5 耗时步骤；超预算（700ms）标红。
    不需要 UI，日志即可。
16. **内存基线扫描**（P1，可靠性）：设置 › 诊断新增"内存快照"按钮——
    当前 app 内存 + 各 TabManager 标签数 + webview 数量，日志输出；
    用于回归对比（不是自动化监控，是手动触发的一次性快照）。

### 可发现性（P1，可发现性）

17. **键盘快捷键速查表**（P1，可发现性）：设置 › 快捷键新增"速查表"按钮——
    弹出全部快捷键的打印友好视图（⌘P 可导出 PDF）；帮助用户发现已存在
    但不知道的快捷键。
18. **能力页自动更新**（P1，可发现性）：能力页（capabilities）从 toolDefs
    生成索引已有，增强：每个工具显示"上次调用时间 + 成功率"（来自
    第 10 项的工具使用分析），帮助用户发现未用过的能力。

### 建议批次

- **第一批**：A 地址栏（切换标签/计算器/Tab-to-Search）+ C1 FindBar + C2 Vim + C3 书签标签 + C4 多标签搜索。
- **第二批**：B 隐私面板 + 9 Skill 打包 + 11 会话内容搜索 + 12 网页变更→Agent + 14 Reader AI 摘要。
- **第三批**：5 下载速度 + 6 权限批量 + 7 内存指示器 + 8 历史时间线 + 10 工具统计 + 13 下载建议 + 15 启动审计 + 16 内存快照 + 17 速查表 + 18 能力页增强。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.8 规划稿（2026-10-25）—— 协议补完与可靠性：把断的接上、把晃的钉牢

> v0.8.5/0.8.6 连续两版做浏览器基础，v0.8.7 收口其后的四轮查缺补漏，
> v0.8.8 按主题轮换转向**融合侧的协议
> 补完**（DPP 最后一块：跨源 iframe），同时把今天四轮查缺反复踩到的
> **可靠性坑**（强杀后首启无主窗，一天触发三次）正式收口。
>
> 版本号 **v0.8.8**（内容版）。本稿只规划，过目后才开发。

### 存量盘点（2026-10-25 核实）

- **已落地**（记忆/清单里标"剩余"但代码核实已完成的）：DPP L1 扫描进
  open shadow root（`>>>` 跨界选择器）、会话接力（v0.8.1 UI 入口）、
  多窗口联动 v1（定时任务定向投递窗口）、历史内容检索/中断恢复（v0.8.0）、
  Chrome/Edge/Brave/Arc/Safari 档案直读导入（sqlite3 复制后只读）、
  整页翻译入口与工作区同步（≈跨设备标签接力，已由命名工作区覆盖）。
- **真缺口**：
  0. **整页翻译是 Google 挂件注入**——`TranslationService` 注入
     google_translate 脚本：依赖第三方（页面内容出站 Google）、国内不可用、
     随 Google 改版而断。自家明明有双语对照的旁路流式管道（v0.7.20）。
  1. **DPP 跨源 iframe**——同源 iframe 的声明上报已通（frameProtocols），
     跨源 frame 因同源策略拿不到声明；适配包对"关键交互在第三方 iframe
     里的站点"（支付/评论/嵌入登录）仍然盲。
  2. **DPP 登录态指引**——opsLoginRequired 信号有了，但用户看到信号后
     没有"这一步怎么走"的指引（去哪登、OAuth 弹窗会发生什么、登完回来
     怎么续）。
  3. **强杀/崩溃后首启无主窗**——桥活、tabs=0、无窗（强杀跳过退出路径
     的会话/窗口落盘；2026-10-25 一天三次实测复现）。ROADMAP v0.7.26
     就挂着的待修项。
  4. **会话恢复的确定性**——强杀后 index 是上次干净退出的，可能还原
     较旧会话；回合进行中落盘只有 turnActive 标志，窗口列表本身不落。
  5. **套件时序不稳 5 项**（v0.7.20 记录）——最小探针已证预算逻辑正确，
     剩余为稳定性收尾。
  6. **密码填充多账号/字段容错**——同域多账号时无选择 UI；非常规字段
     名（非 email/username/password）识别不到。

### 旗舰 A：DPP 跨源 iframe（P0，融合/协议）

> **开发中勘误（2026-10-26）**：1/2 两项经代码核实**已由 0.7 切片一/二落地**
> （跨源声明聚合 + 动作/提取按 sourceFrame 路由，spike 文档在
> docs/DPP-CROSS-ORIGIN-SPIKE.md）；本旗舰实际只剩 3（登录态指引，v0.8.8 已落）。

1. **跨源 frame 的声明发现**：跨源 frame 内无法注入读取 → 改从**宿主侧**
   拿（frame 的 name/title/尺寸/schema.org 嗅探）+ 适配包显式声明
   `frames: [{origin, views}]`（适配作者知道第三方是谁）；SDK 同步加
   `declareFrame()`。
2. **动作路由进跨源 frame**：适配包动作可指定目标 frame（origin 匹配 →
   WebKit 的 `callAsyncJavaScript(in:)` 按帧执行——WKFrameInfo 遍历已
   在 frameProtocols 通路里）。
3. **登录态指引**：opsLoginRequired 触发时，运营面板/Agent 回复给出一
   步式指引（打开登录页按钮 + OAuth 弹窗预期说明 + 登录完成信号回调）。
- **验收**：fixture 站点把表单放进跨源 iframe（本地同一 fixture 起两份、
  分别绑 `127.0.0.1` 与 `localhost` 两个 host——同机天然跨源，无需第二台
  服务）→ 适配包声明 frame → 动作填表成功；登录指引 E2E（假登录页 →
  指引出现 → 完成登录 → opsReady）。
- **设计要点**：帧路由用 `callAsyncJavaScript(in: WKFrameInfo)`——
  frameProtocols 通路已在收集 WKFrameInfo，按 origin 匹配目标帧；声明
  schema 进 DesireProtocol（`frames: [{origin, views?, actions?}]`），
  SDK `declareFrame()` 与适配包 markdown 同步加；宿主侧嗅探兜底（frame
  name/title/尺寸）仅在无声明时用于提示"检测到未声明 iframe"。

### 旗舰 B：崩溃/强杀恢复闭环（P0，可靠性）

1. **首启无主窗修复**：恢复路径发现 session-index 有会话但零活窗口 →
   自动按最近会话补建窗口/标签（而不是停在无窗）；补建路径打日志可审计。
2. **会话 checkpoint 节奏**：不再只靠退出路径落盘——每回合结束 +
   每 5 分钟定时把 index（含窗口清单）写盘（防抖，DiskStore 现有管线）。
3. **强杀恢复确定性**：checkpoint 后强杀 → 重启还原的是"最后 5 分钟内"
   的窗口集合；与现有 turnActive（回合中断恢复）衔接不打架。
- **验收**：E2E 三连（干净退出/回合中强杀/闲置期强杀）各自恢复出正确
  窗口与标签集合；`pkill -9` 循环 20 次无"无窗"案例。
- **设计要点**：checkpoint 写盘挂在回合收尾（runTurn 兜底保存点之后）
  + NSWindow willClose 归档路径已有——补"定时 5 分钟"一格即可，三处共写
  同一 index；首启补窗在 SessionRestore 采纳侧（tabs=0 且 index 非空 →
  按 mostRecentSessionKey 建窗）；**补窗路径必须排除 isTerminating**
  （AppKit 终止流程补发 willClose 的既有坑，见 AGENTS）。

### 基础件

4. **密码填充多账号选择**（P1）：同域多条凭据时 chip 展开账号列表；
   字段识别放宽（autocomplete 属性 → placeholder 启发 → 相邻 label）。
5. **跨窗 crew v2**（P1，Agent）：多窗口各绑档案并行接活——领队按窗口
   分发子任务（每窗独立会话与工具作用域），完成汇总回主会话。
   多窗联动 v1（定向投递）为地基。
6. **PageWatch 分析进收件箱**（P2）：自动分析的结果作为可批处理条目
   进收件箱（一键转 Agent 追问/标记已读），不再只有通知。
7. **启动预算消费**（P2）：LaunchAudit 的 top5 数据写进诊断导出包
   （回归对比有据可查，不用翻日志）。
8. **套件时序 5 项收尾**（P2）：逐项做确定性化（假端点分支序、轮询
   上限、资源清理），目标 `execution-e2e` 全绿通过率 100% 连续三次。
9. **自研流式整页翻译**（P1，浏览器基础）：替代 Google 挂件——旁路模型
   逐段翻译（复用 BilingualReadingService 的分块/回填管道与
   SelectionAssistService 的流式旁路），段落后渐进上屏（原文保留可切换），
   翻译走用户自配模型、页面内容不出第三方。Google 挂件降级为"引擎选项"
   之一（默认关）。
10. **翻译词典与术语**（P2）：整页翻译可挂用户术语表（Agent 记忆的
    site-scope 事实复用——"这个站把 X 译成 Y"），逐站生效。

### 贯穿（质量门）

- **发版**：旗舰 A+B 全完成；harness 全过；release-smoke（含 v0.8.6
  固化的地址栏旗舰探针）；clean Release 零警告；过目后 release.sh。
- **dogfooding**：强杀恢复修完后，日常使用故意 ⌘Q 与强杀交替一周。
- **不静默失败**：跨源 frame 匹配不到声明时，动作报"frame 未声明"
  （Error: 前缀约定），不猜。

### 明确不在本版

- passkey（等 Apple web-browser entitlement 批复，批后几分钟接通——
  路径已探明存档）。
- Tab 内存指示器（WebKit 无公开 per-tab API，已记档）。
- 真网络节流/pixelRatio 模拟（WebKit 无 API，勿做假 UI——AGENTS 既有）。
- 垂直标签栏增强/Tab stacking（v0.8.6 已排除，理由不变）。

### 建议批次

- **第一批**：B1+B2+B3（恢复闭环——一天踩三次的坑优先）+ 8（套件稳定）。
- **第二批**：A1+A2（跨源 iframe 两件）+ 4（密码多账号）+ 9（自研整页
  翻译——与 A2 共用旁路管道经验）。
- **第三批**：A3（登录指引）+ 5（跨窗 crew）+ 6+7+10（小件：收件箱联动、
  启动审计进诊断、翻译术语表）。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.10 规划稿（2026-10-26）—— 按四主题骨架的常规量迭代

> 版本规划规则（2026-10-26 用户定稿）：**patch 段一路吃满才进位**——
> 0.8.10、0.8.11 … 0.8.99、0.8.100，然后才 0.9.0。本稿是 0.8.10，
> 后续 patch 版依次顺延；每版仍按四主题骨架分布、累计一定量再发。
>
> 本稿只规划，过目后才开发。

### 存量盘点（2026-10-26 核实）

- 同步十一域全通（含 promotion）；JobStore/密码元数据未同步（候选）。
- 跨窗 Agent：定向投递 v1 + 跨窗 crew v2 + handoff 会话移交已通；
  缺"运行中回合移交"。
- 密码：chip 手动确认是设计取舍；多账号/字段容错 v0.8.8 已补。
- iOS Remote：26 文件独立演进，等 1.0 一并考虑上架。

### 一、浏览器基础能力（2-3 项）

1. **标签分组自动整理 v2**（P1）：按"正在进行的事"聚合（一个目标的
   搜索页+文档+Agent 会话锚点收进一个组）；一句话整理指令；组可
   命名/着色/整组挂起。
2. **下载中心 v2**（P2）：按日聚合、重复下载检测（同 URL 近 7 天提示
   复用）、失败项一键全部重试、批量另存为。
3. **历史去重与清理向导**（P2）：同 URL 多条合并访问计数、按域名批量
   清理进历史面板（现要进设置清数据）。

### 二、Agent 基础能力（2-3 项）

4. **回合移交 handoff v2**（P1）：运行中的回合在工具调用边界 checkpoint，
   移交另一窗口续跑（源回合取消、记录跟随）——"进行中的事也能搬家"。
5. **Agent 写入回滚**（P2）：对书签/阅读列表/白板的批量写入带
   "撤销本次全部改动"（快照+一键还原），多步写入翻车不残留半成品。
6. **技能分享二维码**（P2）：技能页出 QR/直链（gist raw），对方扫码
   即装（installFromURL 已通，补分享侧）。

### 三、融合能力（2 项）

7. **JobStore 同步域**（P1，第十二域）：作业记录跨设备，照 SyncPromotion
   模板（Codable LWW + tombstone）；手机端看 Mac 定时任务状态的地基。
8. **每日简报纳入 PageWatch**（P2）：变化摘要进简报（复用
   PromotionSummary 管道）；关键词/阈值命中直推通知并预填追问。

### 四、替人干活（2 项）

9. **crew 可靠性三件**（P0）：worker 失败自动换窗重试一次；crew 摘要带
   逐 worker 耗时；crewCancel 级联取消目标窗口已派发的回合。
10. **定时任务审计页**（P1）：运行历史/平均耗时/失败率聚合进轨迹页
    （AgentRunRecord 已记，补视图与 30 天过滤）。

### 贯穿

- 可靠性：全部件三件套；crew 重试配双假端点 E2E；1.0 前清单启动
  （7 天零崩溃 / 启动 P95 ≤700ms / 强杀探针三连绿）。
- 可发现性：新工具进能力页（toolDefs 自动）；新同步域进设置页（枚举驱动）。

### 明确不在本版

- iOS Remote 任务面板/上架（1.0 一并）；密码页面加载自动填充重开
  （设计取舍）；垂直标签栏（多次排除）；DPP 新能力（L4 已完整）。

### 批次

- 第一批：4 + 9 + 7；第二批：1 + 5 + 10；第三批：2 + 3 + 6 + 8。

## v0.8.11 规划稿（2026-10-27）—— 远端在场 + 浏览器深耕：替人干活的遥控面

> 按四主题骨架（①浏览器基础 ②Agent 基础 ③融合 ④替人干活；贯穿⑤可靠性
> ⑥可发现性）。主线两层：**远端在场**——人不在 Mac 前，手机接管审批、
> 任务与结果（iOS Remote 读面已全，本版补全遥控面）；**浏览器深耕**——
> 标签/下载/历史/阅读这些每天碰几十次的面再降一档摩擦。
>
> 版本号 **v0.8.11**（patch 顺延）。只规划，过目后才开发。

### 存量盘点（2026-10-27 核实）

- iOS Remote 已有：会话列表/审批交互卡/语音/统计/轨迹/能力页（读面全）；
  缺：定时任务遥控、下载监控、免打扰透传。
- 通知分级已通（urgent 直推 / routine 过免打扰+预算）；缺远端口径。
- crew v2 已通；缺 crew 完成远端通知。
- 下载中心 v2 已通（重复检测/批量重试）；缺"另存为"。
- 历史去重向导已通；缺"按域名批量清理"面板入口（store API 已有）。
- 阅读模式：高亮/导出/朗读/AI 摘要全通；缺稍后读与阅读列表的联动打磨。
- ⌘⇧F 五源检索已通；缺"检索结果里直接预览"（现在只能跳转）。

### 一、浏览器基础能力（5 项）

1. **下载产物另存为**（P1）：下载行右键"Save As…"（选目录移动，保留
   台账）；完成通知加"另存为"动作按钮（与 OPEN/Reveal 同级）。
2. **历史按域名批量清理进面板**（P2）：行右键"Delete All from this
   domain"（store.removeAll(from:) 已有——入口补齐 + 确认带估删条数）。
3. **标签页快照恢复**（P1）：窗口级会话恢复已有；补**标签级**——误关的
   标签从归档会话/会话文件里找回（⌘⇧T 语义补全：不只恢复最后一扇窗
   的最后状态，而是逐标签可恢复；归档索引已有 SessionArchive）。
4. **阅读列表 → 稍后读闭环**（P2）：阅读列表行显示已存进度与"继续读"
   （进度记忆已通——补面板入口与"读完自动勾已读"选项）；离线副本行
   内可见（Offline 标签已有，补一键打开）。
5. **⌘⇧F 预览面板**（P1）：检索结果回车前先预览——历史/书签/会话命中
   在右侧小窗渲染首屏（历史直接渲染快照，会话渲染命中消息上下文），
   方向键上下换行预览跟随；回车才是真正跳转。

### 二、Agent 基础能力（5 项）

6. **crew 远端通知**（P1）：settleIfDone 发 urgent 系统通知（objective +
   完成/失败计数 + 总耗时），点击开 Jobs 面板——长任务不必盯着。
7. **审批卡透传策略**（P1）：Settings ▸ Agent"审批透传到手机"开关
   （默认开）——手机审批卡与 Mac 卡**互斥呈现**（远端先响应为准）。
8. **技能检查更新**（P2）：URL 安装的技能记 sourceURL+installedAt，
   "Check Updates"比对远程 hash，变更一键重装。
9. **会话内引用回链**（P2）：Agent 回答里引用过 readTab/readFile 的
   来源（URL/路径）自动带引用角标——点击回看当时的工具结果（消息里
   已有 tool 消息，补 UI 锚点）。
10. **输出长度偏好**（P2）：个性化增强加"默认回答长度"档（简洁/标准/
    详尽），进 <output_rules> 层（管道已有，补档位与注入文案）。

### 三、融合能力（4 项）

11. **Remote 定时任务面**（P0）：手机新建/启停/删除定时任务（Mac 侧
    /agent/tasks* 端点已有，Remote 补 TasksView + 通道消息）；
    jobs 同步域已通，跨设备可见。
12. **免打扰的远端透传**（P2）：手机只读展示 Mac 免打扰时段/预算 +
    临时改（写回 Mac），"今晚别吵我"一键生效。
13. **Remote 下载监控**（P2）：手机看下载列表（状态/进度）+ 远端暂停/
    恢复单条（桥 /downloads* 已有全套端点——纯 Remote 侧补页面）。
14. **页面监视 → 收件箱条目化**（P2）：监视变化（无 AI 分析的）也进
    收件箱（现在只有通知）——补 collector 一行；Ask Agent 动作复用
    （v0.8.8 已有）。

### 四、替人干活（4 项）

15. **夜间批处理档**（P1）：任务可标记"夜间完成"——免打扰时段继续跑
    （预算放宽到夜间余量），早晨收汇总（digest 管道复用）；夜间产物
    routine 级合并通知、紧急仍直推。
16. **Jobs 三栏并行看板**（P2）：正在跑/排队/今日完成三栏（数据已有，
    补视图层）——crew/下载/定时任务同一屏。
17. **表单填写回执截图锚点**（P2）：formFillPlan 回执带逐字段截图裁剪
    （DPP signals 定位已有——补截图裁剪与缩略排列），"Agent 替我填的
    表"可逐字段核对。
18. **会话模板**（P2）：常用任务（周报/翻译/比价）存为模板——输入框
    slash 菜单"Templates"一键套用（预填目标/约束/输出格式），复用
    快捷模板（v0.8.0 个性化）与 skills 的分界：模板是**提示词骨架**，
    技能是**操作剧本**。

### 贯穿⑤ 可靠性

- crew 远端通知与审批互斥各配双假端点 E2E（逼双端响应竞态）；
  Remote 侧随 Mac 冒烟（桥断言，无独立 CI）。
- 1.0 前可靠性清单继续：dogfooding 连续无崩溃 / 启动 P95 ≤700ms /
  强杀探针全绿（每月对账记 ROADMAP）。
- 新增 UI 面板（预览面板/三栏看板）窄宽快照各一张（380/900）。

### 贯穿⑥ 可发现性

- 透传开关/夜间档/输出长度进设置搜索（中文关键词登记）；
  groupTabs/crew windowMode 等新工具描述随 toolDefs 自动进能力页；
  Remote 新页随远端能力页（AgentCapabilitiesView）自动跟上。

### 明确不在本版

- iOS Remote 独立上架/独立 CI（1.0 一并）。
- 密码页面加载自动填充重开（设计取舍不变）。
- 新同步域（十二域已覆盖当前需求）。
- 垂直标签栏/Tab stacking（多次排除，理由不变）。

### 建议批次

- **第一批**：11（Remote 任务面 P0）+ 6（crew 远端通知）+ 7（审批互斥）。
- **第二批**：3（标签快照恢复）+ 5（⌘⇧F 预览）+ 15（夜间档）+ 1（另存为）。
- **第三批**：2 + 4 + 8 + 9 + 10 + 12 + 13 + 14 + 16 + 17 + 18（小件收口）。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.12 规划稿（2026-10-27）—— 文档优先：浏览器就是办公文件的查看器

> 按四主题骨架（①浏览器基础 ②Agent 基础 ③融合 ④替人干活；贯穿⑤可靠性
> ⑥可发现性）。用户定调的三大专项做旗舰：**表格（CSV/XLSX）直开 + 简易
> 编辑、办公文档（Word 等）全面支持、ZIP 解压缩**——本地文件拖进浏览器
> 就能看能改，"浏览器即文档查看器"。
>
> 现状地基（2026-10-27 核实，不重复建设）：
> - **读取面已全**：DocumentText（docx/doc/rtf/odt/html → textutil 取文）、
>   SpreadsheetReader（xlsx=zip+XML 解析、csv/tsv 嗅探，缓存值）、readPdf、
>   DocumentResearch（跨文档检索引用）——**都是 Agent 工具，浏览器 UI 没有**。
> - **打开路由已有**：openLocalFileInTab（pdf→PDF 查看器、音视频→AVPlayer、
>   其余 file:// 导航）——docx/xlsx/csv/zip 现在要么裸渲染要么打不开。
> - **zip 能力为零**：全仓只有 backup/skill 打包用 ditto，无解压缩 UI。
- **图片无编辑面**：媒体查看器（AVPlayer）只管音视频；图片拖入走 file://
  裸渲染（WebKit 显示但无任何操作）；OCR/截图捕获已有，编辑（裁剪/旋转/
  标注）没有。用户定调（2026-10-27）：**图片编辑做成 macOS 预览（Preview）
  那样的能力**，并入本版为旗舰 D。
>
> 版本号 **v0.8.12**。只规划，过目后才开发。

### 旗舰 A：表格直开与简易编辑（P0，浏览器基础）

1. **CSV/TSV/XLSX 标签页直开**（P0）：openLocalFileInTab 加路由——表格
   类型 → SpreadsheetTabView（复用 SpreadsheetReader 解析，UI 网格化）：
   冻结首行、列宽自适应、单元格选中复制、大表虚拟化（LazyVStack）。
2. **简易编辑 + 保存**（P0）：双击单元格编辑（csv/tsv 原样写回；xlsx 走
   值写回——只改缓存值单元格，公式列标警示"重开由 Excel 重算"）；
   ⌘S 保存前快照 .bak。
3. **表格工具条**（P1）：列排序（点表头）、筛选（首行关键字）、跳转单元格
   （A1 语法）、导出另存为 CSV（xlsx 也可导出 CSV）。
- **验收**：本地 csv 拖入 → 网格显示；改 3 个单元格 ⌘S → 重开值保持；
  xlsx 打开读缓存值 + 编辑保存；1MB 大表滚动不掉帧。

### 旗舰 B：办公文档全面支持（P0，浏览器基础）

4. **Word/RTF/ODT 标签页直开**（P0）：openLocalFileInTab 加路由——
   docx/doc/rtf/odt → DocumentTabView（DocumentText 取文 + 分段渲染，
   结构（标题/列表）尽力保留：textutil 转 html 而非 txt，属性字符串渲染）。
5. **文档内查找与大纲**（P1）：⌘F 复用 FindBar 语义（文档内查找）；
   标题级大纲侧栏（html h1-h3 解析）。
6. **Agent 联动**（P2）：文档标签页内划词 → "让 Agent 解释/翻译此段"
   （selection AI bar 已有——补文档标签页的接线）。
- **验收**：docx 拖入 → 可读渲染 + ⌘F 命中；rtf/odt 同路径；划词出
  AI 工具条。

### 旗舰 C：ZIP 解压缩（P0，浏览器基础）

7. **ZIP 直开浏览**（P0）：openLocalFileInTab 加路由——zip → ArchiveTab
   View（ditto -x 到临时目录 + 文件树列表：名称/大小/层级；点文本/图片
   文件直接预览，不支持类型显示"用系统打开"）。
8. **解压缩动作**（P0）：工具条"解压到…"（选目录 + 进度 + 完成通知，
   复用 MediaExportStore 后台任务模式）；右键单文件"提取此文件"。
9. **压缩创建**（P2）：下载面板/访达拖入多文件 → "压缩为 zip"（ditto
   -c -k）；Agent 工具 zipFiles/unzipArchive（路径白名单内）。
- **验收**：zip 拖入 → 文件树可见；解压到指定目录内容完整（嵌套/中文
  文件名）；Agent 可在白名单路径解包/打包。

### 旗舰 D：图片编辑器——macOS 预览同级（P0，浏览器基础）

> 入口：图片文件拖入/本地打开 → ImageEditorTab（替换现在的 file:// 裸渲染；
> AVPlayer 模式同款路由）。核心约束：**零第三方依赖**（CoreImage/CoreGraphics
> + PencilKit 手势标注），写回前 .bak 快照，⌘Z 单步撤销。

19. **图片直开 + 基础变换**（P0）：png/jpeg/heic/tiff/gif(静帧) 拖入即
    ImageEditorTab——旋转 90°/翻转（水平/垂直）、裁剪（拖拽选框 + 比例
    锁定：自由/1:1/4:3/16:9）、尺寸调整（按宽/高/百分比，Lanczos）。
20. **标注工具**（P0）：画笔（颜色/粗细）、箭头、矩形/椭圆框、文字
    （字体/字号/颜色）、马赛克/高斯模糊涂抹（CI 滤镜）——PencilKit
    手势层叠加，导出时烙进位图。
21. **调色与导出**（P1）：亮度/对比度/饱和度/锐化滑杆（CIColorControls
    实时预览）；格式转换（png/jpeg/heic + 质量档）、"存储"/"存储为新
    文件"（.bak 快照语义同表格编辑）。
22. **OCR + Agent 联动**（P1）：编辑器工具条"取文字"（Vision 框架——
    ocrImage 管线复用）；划区 →"让 Agent 解释/翻译此图"（selection AI
    bar 复用）。
- **验收**：png 拖入 → 裁剪+标注+文字 ⌘S → 重开保持；⌘Z 回退；
  heic 导出 jpeg；OCR 命中中文；全部操作零第三方库。

### 一、浏览器基础能力（2 项）

10. **本地文件最近列表**（P2）：新标签页"最近打开的本地文件"区
    （pdf/文档/表格/zip 统一记账——重开即再入查看器）。
11. **拖入多文件**（P2）：一次拖多个文件进窗口 → 各自开标签（现在只
    取第一个）。

### 二、Agent 基础能力（3 项）

12. **表格问答强化**（P1）：readSpreadsheet 结果带"本表结构摘要"
    （列名/行数/类型推断）进系统提示——模型问数不盲目；大表自动
    分页策略（readSpreadsheet 已有截断，补"第 N 页"参数）。
13. **文档改写工具**（P1）：Agent 工具 editDocument（白名单路径、
    csv/tsv 单元格写、纯文本追加/替换；docx 只读提示导出）——与
    旗舰 A 的 UI 编辑共用写回层。
14. **zip 探查工具**（P2）：Agent 工具 listArchive（不解包列内容 +
    总大小），配合 9 的 zipFiles/unzipArchive 构成压缩包全套。

### 三、融合能力（3 项）

15. **表格 → 运营指标**（P1）：PromotionMetricsImportSheet 支持"从
    已打开的表格标签导入"（现在只有文件选择器）——CSV 指标导入的
    直通路径。
16. **文档摘要进阅读列表**（P2）：DocumentTab "加入阅读列表"——
    摘要进列表行（isRead/进度复用）。
17. **Remote 文件面**（P2）：手机看 Mac 最近打开的本地文件（条目 +
    远端打开命令）——与 10 的记账同源。

### 四、替人干活（1 项）

18. **批量文档处理任务**（P1）：Agent 指令"把这个文件夹的 csv 各生成
    摘要"——DocumentResearch + editDocument 组合的批量模板（逐文件
    JobRecord 进 Jobs 面板）。

### 贯穿⑤ 可靠性

- 表格写回/解压全走沙箱化路径校验（AgentWorkspace.resolve 白名单语义
  与既有工具一致）；.bak 快照、原子写。
- E2E：csv 编辑保存回读、xlsx 缓存值编辑、zip 中文文件名解压、
  大表截断标注——各一条进 execution E2E；SpreadsheetReader/Archive
  纯逻辑进 tests/run.sh。
- 编辑器/查看器窄宽快照（380/900）。

### 贯穿⑥ 可发现性

- 三类新标签页进"最近本地文件"与拖入引导提示（新标签页空态文案）；
  zipFiles/unzipArchive/listArchive/editDocument 进能力页（toolDefs 自动）；
  设置搜索登记"表格/压缩/Word"。

### 明确不在本版

- .xls/.numbers/.pages 私有格式（既有口径：提示导出，不引解析器）。
- docx 在线协作编辑/版本树（只做本地简易编辑与快照）。
- 压缩格式 rar/7z（ditto 不支持；提示用系统工具——保持零第三方依赖）。
- Office 套件级功能（公式重算/图表/宏）——只做查看 + 缓存值编辑。
- 图片编辑的第三方标注库、RAW/PSD、多图层与非破坏性编辑历史
  （单次会话 ⌘Z + .bak 即可，对齐预览.app 的量级）。

### 批次

- **第一批**：1+2+3（表格旗舰）+ 13（editDocument 共写回层）。
- **第二批**：19+20（图片编辑核心）+ 7+8（zip 旗舰）。
- **第三批**：4+5（文档旗舰）+ 21+22（图片调色/OCR）+ 14。
- **第四批**：6 + 10+11 + 15+16+17+18（联动与小件收口）。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.13 规划稿（2026-10-27）—— 编辑器长大：把 0.8.12 的四大查看器做成"能干活的工作台"

> 按四主题骨架（①浏览器基础 ②Agent 基础 ③融合 ④替人干活；贯穿⑤可靠性
> ⑥可发现性）。v0.8.12 交付了四大查看器的"第一版"——本版把每个查看器
> 往"工作台"推一步：编辑器补深度功能、补历史与恢复、补 Agent 深度联动。
> 素材 = 0.8.12 遗留 P2（表单截图锚点/会话模板/引用角标深化）+ 各查看器
> 的自然生长点。
>
> 版本号 **v0.8.13**。只规划，过目后才开发。

### 存量盘点（2026-10-27 核实）

- 表格查看器：网格/编辑/排序/筛选/A1 跳转已通；**缺**：多表 xlsx 工作表
  切换（Reader 只读第 1 个表）、编辑历史、导出 xlsx、单元格格式。
- 图片编辑器：变换/标注/调色/OCR/导出已通；**缺**：操作历史面板（⌘Z
  只有单步栈）、截图直接进编辑器、更多形状（直线/多边形/序号气泡）。
- ZIP：直开/解压已通；**缺**：压缩创建（zipFiles）、Agent 工具（unzip
  在 Agent 侧不可用，只有 UI）、加密 zip 提示。
- 文档查看器：HTML 渲染/查找/大纲已通；**缺**：打印/导出 PDF、转纯文本。
- 表单截图锚点（v0.8.11 P2 遗留）、会话模板（P2 遗留）、引用角标深化
  （P2 遗留）——随本版收口。

### 一、浏览器基础能力（5 项）

1. **xlsx 多工作表**（P0）：表格查看器底部工作表标签栏（SpreadsheetReader
   加 sheet 清单与按名读取）——现在永远只看第 1 个表，多表文件信息丢失。
2. **图片编辑历史面板**（P1）：侧栏列出操作栈（旋转/裁剪/标注…每步缩略
   图标），点击跳回任意一步（栈快照化：每次操作存全图引用，上限 20 已有）。
3. **截图直通编辑器**（P1）：截屏捕获完成后可选"在编辑器中打开"——标注
   截图是高频需求（ScreenshotCapture 与编辑器打通）。
4. **文档打印/导出 PDF**（P2）：文档查看器 ⌘P（WKWebView print operation）
   与"导出 PDF"（printToPDF）。
5. **表格/图片查看器记住布局**（P2）：列宽手动调整后按文件记忆（UserDefaults
   按路径 hash），重开保持。

### 二、Agent 基础能力（4 项）

6. **引用角标深化**（P1，v0.8.11 P2 收口）：回答正文里的 readTab/readFile
   来源自动渲染为 [1][2] 角标——点击气泡底部来源条跳到对应工具卡（消息里
   tool 消息已有，补正则识别与锚点渲染）。
7. **会话模板**（P1，v0.8.11 P2 收口）：常用任务（周报/翻译/比价）存为
   模板——slash 菜单 "Templates" 一键套用（预填目标/约束/输出格式）；
   与 skills 分界：模板=提示词骨架，技能=操作剧本。
8. **zipFiles / unzipArchive 工具**（P1）：Agent 在白名单内压缩/解压
   （ditto 封装；zipFiles 支持多路径 → 单 zip；unzipArchive 支持指定
   目标目录），与 listArchive 凑齐压缩包三件套。
9. **表格转 Markdown/CSV 工具**（P2）：xlsx → csv/md 导出（Agent 可
   转换格式），补齐"读得了写不回"的缺口（editDocument 只支持 csv/tsv）。

### 三、融合能力（3 项）

11. **表单截图锚点**（P1，v0.8.11 P2 收口）：formFillPlan 回执带逐字段
    截图裁剪（DPP signals 定位 + 字段矩形裁图），回执卡缩略图排列。
11. **表格数据 → Agent 图表**（P2）：表格查看器选中区域 → "让 Agent
    画图"（白板 Mermaid/ECharts 管线复用）——选区直接成图。
12. **文档问答模式**（P2）：文档查看器内 ⌘⇧A 预填"就这篇文档"上下文
    （DocumentText 取文进 page_context）——问文档不用再复制粘贴。

### 四、替人干活（2 项）

13. **批量文档处理升级**（P1）：batchDocuments 加进度逐文件上报（现在
    只有整批 done）——JobRecord 进度字段逐文件更新（基建已有，补回调）。
14. **定时任务产文件自动入账**（P2）：定时任务生成的本地文件（csv/md）
    自动记入 RecentLocalFiles + Jobs 产物链接——产出可追溯。

### 贯穿⑤ 可靠性

- 表格多表读取/图片历史栈/zip 工具各进 tests/run.sh（纯逻辑部分）；
  editDocument 多表写回走 xlsx 缓存值警示口径（既有）。
- ImageTransforms 补单测（旋转/翻转/裁剪的像素断言——纯 CG 可测）。
- 查看器三件套窄宽快照（380/900）。

### 贯穿⑥ 可发现性

- 新工具（zipFiles/unzipArchive/tableExport/editDocument 扩展）进能力页
  （toolDefs 自动）；编辑器历史面板/大纲入口进设置搜索；新标签页"最近
  本地文件"类型过滤（表格/图片/文档/压缩包 chip）。

### 明确不在本版

- 图片：图层/RAW/非破坏性历史（对齐预览.app 量级不变）。
- 表格：公式引擎/单元格格式刷（写缓存值口径不变）。
- xlsx 写回（无公式重算管线，维持 editDocument 现有报错口径）。
- rar/7z（ditto 不支持）。

### 批次

- **第一批**：1（xlsx 多表）+ 2（图片历史面板）+ 6（引用角标）+ 7（会话模板）。
- **第二批**：8+9（Agent 压缩/转换三件套）+ 3（截图直通）+ 13（批量进度）。
- **第三批**：4+5+10+11+12+14（收口）+ 1.0 前可靠性清单对账。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.14 规划稿（2026-10-27）—— 办公深化：从"能看"到"能改能出能管"

> 按四主题骨架。v0.8.12/13 把四大查看器做成了"能看 + 轻编辑"，本版主线
> 是**办公写回与出件**：Agent 能产出 docx/xlsx 正式文件、表格编辑器有
> 撤销/多表写回、文档可导出多格式、打印/导出覆盖图片——把 Desire 从
> "办公文件查看器"推进为"轻办公工作台"。
>
> 版本号 **v0.8.14**。只规划，过目后才开发。

### 存量盘点（2026-10-27 核实）

- **读取面已全**（0.8.12/13）：docx/doc/rtf/odt、xlsx 多表、csv/tsv、pdf、图片。
- **写回面**：csv/tsv 单元格（editDocument）、纯文本（writeFile）；**缺**
  docx 导出、xlsx 多表写回、rtf 导出。
- **出件面**：文档打印/导出 PDF 已通；图片导出 png/jpeg/heic 已通；
  **缺**图片打印、表格打印。
- **压缩**：Agent zipFiles/unzipArchive/listArchive 三件套已通；
  UI 侧有解压，**缺**"压缩为 zip"右键。
- 其他：表单截图锚点（0.8.11 P2 遗留）、会话模板已有 /templates，
  **缺**模板管理 UI（增删改查自定义模板）。

### 一、浏览器基础能力（5 项）

1. **docx 导出**（P0）：DocumentViewer/Agent 工具 exportDocument——
   纯文本/Markdown/HTML 经 textutil 转 docx/rtf（textutil 支持 txt→docx
   正向转换），"写回面"补上正式文档格式；白名单路径口径与既有工具一致。
2. **表格打印**（P1）：表格查看器 ⌘P——渲染快照进系统打印面板
   （横向自适应、表头重复）。
3. **图片打印**（P2）：图片编辑器 ⌘P（NSSPrintOperation，适配页面方向
   随图片横竖）。
4. **表格编辑撤销/重做**（P1）：SpreadsheetBuffer 操作栈（编辑/粘贴），
   ⌘Z/⌘⇧Z——现有 dirtyCells 只是标记，补真 undo。
5. **zip 右键"压缩为…"**（P2）：访达拖入/最近文件列表对已有条目
   右键"压缩为 zip"（UI 侧补齐——Agent 侧 zipFiles 已通）。

### 二、Agent 基础能力（4 项）

6. **exportDocument 工具**（P0）：Agent 产出正式文档——content
   （md/txt/html）+ format（docx/rtf/html）+ path；经 textutil 转换，
   白名单写口径。运营周报/研究纪要可交付为正式文件（写回面旗舰）。
7. **editDocument xlsx 多表写回**（P1）：sheet 参数 + 按 sheet 写缓存
   值单元格（报错口径不变：公式重算提示）——多表 xlsx 只能读不能改的
   缺口补齐。
8. **readSpreadsheet 分页参数**（P2）：offset/limit（现只有截断）——
   大表逐页读，Agent 可遍历全量。
9. **listRecentFiles 工具**（P2）：Agent 查询最近本地文件清单（Recent
   LocalFiles 同源）——"我刚打开的那个文件"类指令可直接命中。

### 三、融合能力（3 项）

10. **表格选区 → Agent 分析**（P1）：表格查看器选中区域 →"让 Agent
    分析此选区"（选区内容注入提问，与文档问答同模式）。
11. **指标导入直通 v2**（P2）：metrics 导入 sheet 支持从已打开表格的
    **选中范围**导入（不只整文件）。
12. **会话模板变量表单**（P1）：/templates 套用时弹变量表单（每变量
    一个输入框，替代"复制后手改"），填完即发——模板从"骨架参考"
    变"一键产出"。

### 四、替人干活（2 项）

13. **定时任务产物导出**（P1）：定时任务产出的 .summary.md/报告
    自动可选导出为 docx（走 1 的转换管线）——给老板的周报不用手动转。
14. **批量重命名工具**（P2）：Agent 工具 batchRename（白名单内、
    模式化改名 + 预览确认）——下载文件名整理的高频痛点。

### 贯穿⑤ 可靠性

- exportDocument/editDocument xlsx 写回走白名单 + .bak + 原子写三件套
  （与既有口径一致）；textutil 转换失败报错明确（不静默出空文件）。
- ImageTransforms/SpreadsheetBuffer undo/ArchiveKit 补单测；表格打印
  快照一张。
- 规划稿外零新增依赖（textutil/ditto/CoreImage 口径不变）。

### 贯穿⑥ 可发现性

- exportDocument/editDocument 扩展参数进能力页（toolDefs 自动）；
  表格/图片/文档查看器的新工具条按钮带 help 文案；设置搜索登记
  "导出/打印/模板"。

### 明确不在本版

- xlsx 公式重算/单元格样式（写缓存值口径不变）。
- 在线协作/云文档（Numbers/Google Docs 编辑）。
- PPT/Keynote（textutil 不覆盖；提示导出 PDF）。
- 表单截图锚点（0.8.11 P2 再顺延——依赖 DPP signals 深水区）。

### 批次

- **第一批**：1（docx 导出）+ 6（exportDocument P0）+ 4（表格 undo）。
- **第二批**：7（xlsx 多表写回）+ 2（表格打印）+ 12（模板变量表单）。
- **第三批**：3+5+9+10+11+13+14（收口）。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.15 规划稿（2026-10-28）—— PDF 工作台：办公闭环的最后一块拼图

> 四主题骨架。0.8.12–14 三版把表格、图片、文档、压缩包做成了工作台，
> 唯独 PDF 还停在"能看"（渲染 + 缩放，Safari 标签页预览量级，全文 129 行）。
> 本版主线 = **PDF 升级成工作台**：导航面（大纲/缩略图/查找）、批注与导出、
> 页面管理，与四大查看器对齐；Agent 侧补 PDF 问答与 readPdf 深化；
> 融合与替人干活做出件与落盘的自然生长。
>
> 版本号 **v0.8.15**。只规划，过目后才开发。

### 存量盘点修正（2026-10-28 执行期核实）

- 项 12（翻译引擎可插拔）**撤项**：spike 证实 `TranslationSession` 无法脱离
  SwiftUI `.translationTask` 修饰符独立初始化——整页分段管线与其耦合代价高；
  系统未来开放独立 session 再入池。
- 项 14（DPP 跨源动作路由）**撤项**：0.7 切片二已交付
  （pageAction 的 sourceFrame → frameProtocols 匹配 → 步骤 JS 进所属框架执行）。
- 项 15（Remote 文件搜索）以最小面落地（iOS 端 searchable 过滤）。

### 存量盘点（2026-10-28 核实）

- PDF：渲染 + 缩放（PDFKit，双向缩放已通）；无大纲/缩略图/查找/批注/表单/页面管理。
- Agent PDF 工具面已全：readPdf（整本平铺 ≤60k，无页码参数）/ mergePDFs /
  splitPDF / saveAsPDF / exportPageAsPDF——"批量 PDF 处理"无需再规划。
- 文档问答模式（⌘⇧A）只挂在文档查看器；PDF 没有。
- 图片编辑器工具：画笔/箭头/矩形/椭圆/文字/马赛克——缺直线/多边形/序号气泡。
- 全局字号：per-site 字体已通（0.7.20 原值保存式注入）；全局默认/最小字号无。
- crew 摘要只在会话与通知里，不落产物文件；Jobs 审计页无导出。
- 转换现状（2026-10-28 用户点名补充）：文档查看器可导出 PDF/docx/rtf/html、
  exportDocument 工具可产出 docx/rtf——但**反向没有入口**：PDF→docx/rtf/md
  要靠模型自己拼 readPdf+exportDocument 两步，UI 更是无处可点；
  图片→PDF（单图/多图合成）、表格→md 均无直接动作。
- 密码健康（0.8.4）、Cookie 弹窗自动处理（0.6.6）、下载行内预览（0.7.19）已通，
  不再立项。

### 一、浏览器基础能力（7 项）

1. **PDF 导航面**（P0，旗舰 A）：左侧栏双 tab——大纲（PDFOutline 树，点击跳转）
   与页面缩略图（PDFKit thumbnail，懒生成）；页码跳转框（回车即跳）+
   "n / N" 指示；⌘F 查找（PDFDocument find，命中高亮 + 逐个跳转 + 计数条，
   对齐文档查看器的查找口径）。
2. **PDF 批注与导出**（P0，旗舰 B）：工具条高亮/下划线/文字便签/箭头/矩形
   （PDFAnnotation 原生类型，选区驱动）；批注列表侧栏（点击跳转、右键删除）；
   ⌘S 导出带批注 PDF（另存面板；覆盖原文件走 .bak 快照口径）；打开即提示
   "含 N 条批注"。
3. **PDF 页面管理**（P1）：缩略图栏拖拽重排、单页旋转、删除页（可撤销， ⌘Z）；
   "提取当前页为 PDF"右键动作（extractPdfPages 管道复用）。
4. **图片编辑器形状扩充**（P2，素材池收口）：直线、多边形（多点点击、双击
   闭合）、序号气泡（自动编号 ①②③，点击落位、编号随删除重排）。
5. **全局默认字号与最小字号**（P2）：设置页两档（默认 16px 基准 + 最小字号），
   走站点字体同一条注入管线（默认档 = 全站生效；per-site 覆盖优先级不变）。
6. **下载行拖拽到 Finder**（P2，Backlog 长尾）：完成的下载行可拖出
   （file promise），拖到 Finder / 其他 app 即存副本；拖拽与既有双击打开、
   右键菜单共存不互抢。
7. **统一转换菜单**（P1，用户点名）：最近本地文件卡片与各查看器的右键/
   导出菜单加"转换为…"——PDF→docx/rtf/md（readPdf 取文 + exportDocument
   管道，转换后提示"扫描件无文字层走 OCR"）、docx/rtf/odt→PDF（文档查看器
   导出管道复用）、图片→PDF（单图直接转、新标签页多选合成一份，PDFKit）、
   表格→csv/tsv/md（SpreadsheetBuffer 序列化复用）；产物落源目录旁、
   自动入账最近本地文件。

### 二、Agent 基础能力（5 项）

8. **PDF 问 Agent**（P1）：PDF 查看器 ⌘⇧A——PDFKit 取文（≤8000 字，带页码
   标记）预填提问进活会话，管道对齐 askAboutDocument；无活会话给指引行。
9. **readPdf 深化**（P2）：`pages` 范围参数（"1-5,8"）；返回按页分节并带
   `[p3]` 标记（长文档分段读、引用可溯源）；扫描件仍指引 ocrImage（口径不变）。
10. **任务产出统一出件**（P1）：Jobs/定时任务/crew 的产物行内"导出 docx/rtf"
   按钮（exportDocument 管道复用）——产出的 md/csv 一键变能交出去的文件。
11. **表单截图锚点**（P1，0.8.11 P2 三连顺延的收口尝试）：formFillPlan 回执带
    逐字段截图裁剪（DPP signals 矩形 → 截图裁剪 → 回执卡缩略图排列）。
    **若 signals 深水区再卡，此项目即撤项归池，不再顺延。**
12. **convertDocument 一体转换工具**（P1，与 UI 转换菜单同批）：统一转换端点
    （源路径 + 目标格式），内部路由到既有管道（pdf→docx/rtf/md、文档→PDF、
    图片→PDF、表格→csv/tsv/md），返回产物路径与页数/字数回执——模型不必
    自己拼 readPdf+exportDocument 两步，转换原子化、失败给 `Error:` 前缀。

### 三、融合能力（4 项）

13. **PDF 选区上白板**（P2）：PDF 查看器划选 →"上白板"，文本块带页码引用
    进板（from:"pdf-selection"）；与网页选区/截图上板同管线。
14. **周报导出正式格式**（P2）：运营中心周报（确定性生成）一键导出 docx/rtf
    （exportDocument 管道）——周报发出去就是附件而不是聊天气泡。
15. **最近本地文件内容检索**（P2）：⌘⇧F 全局搜索第六源——最近 N=50 个本地
    文件（pdf/docx/csv/md）后台取文建轻量索引（DocumentText/readPdf 复用），
    命中带文件类型徽标，点击直接在查看器打开；索引后台增量、不阻塞搜索。
16. **Remote 文件面深化**（P2）：recentFiles 帧带文件类型 chip（表格/文档/
    PDF/图片/压缩包）；新增"在 Mac 上打开"远端命令（指定文件唤起查看器），
    与既有 recentFiles/openRecentFile 命令族对齐。

### 四、替人干活（2 项）

17. **crew 报告落盘**（P1）：crew 收尾把各窗报告合成一份 Markdown 存产物目录
    （`crew-<日期>-<主题>.md`），自动入最近本地文件（Remote 端随之可见）；
    会话内备注附产物路径。跑完的成果不再只活在聊天记录里。
18. **下载完成自动分析**（P2，opt-in 默认关）：下载完成的 pdf/docx 可选让
    Agent 生成一句话摘要，进系统通知与收件箱（复用长任务备注管道）；
    设置页开关 + 类型白名单，绝不自动烧回合之外的成本。

### 贯穿⑤ 可靠性

- **崩溃后首启无窗**：先复测——探针已 19/20+20/20（B1 激活自愈后疑似已愈），
  以 0.8.14 实装版实测为准；仍复现才修，不为不存在的 bug 动刀。
- **1.0 前可靠性清单月度对账**：dogfooding 连续无崩溃 / 启动 P95 ≤700ms /
  强杀探针全绿。
- **YouTube 预览暂停（0.8.14）实测反馈收尾**：用户装 0.8.14 后的"假加载"
  反馈落到结果（改善/仍差/回归），结论记档。

### 贯穿⑥ 可发现性

- 新工具（readPdf pages 参数、convertDocument）进能力页（toolDefs 自动）；
  PDF 工作台、转换菜单与下载拖拽进设置搜索与速查表；最近本地文件类型 chip 与 ⌘⇧F 第六源进
  帮助提示。

### 明确不在本版

- **PDF 表单填写（AcroForm）**：PDFKit 表单 API 平台坑深（部分字段类型
  渲染不全），批注站稳后留 0.8.16 评估。
- PDF OCR（扫描件走既有 ocrImage，不重做）；PDF 编辑正文（改文字重排是
  排版引擎量级，不做）。
- CSV→xlsx 另存（纯数据 xlsx 写入器可 0.8.16 评估；既有"xlsx 写回不做"
  口径不变）。
- 下载限速（WebKit 无 API，勿做假 UI——既有红线）；垂直标签栏（多次排除）；
  passkey（等 Apple entitlement 批复）。

### 存量盘点修正（2026-10-28 第四批执行时补充）

- 项 16（Remote 文件面深化）核实为**已交付**：recentFiles 帧已含 kind 字段、
  iOS RemoteFilesView 已显示类型与 macwindow 一键打开（0.8.12/13 顺带落地），
  撤项记档。

### 存量盘点修正（2026-10-28 第三批执行时核实）

- 项 5（全局默认字号与最小字号）**已交付**：Settings.defaultMinFontSize/
  defaultFontFamily 全局档 + GeneralSettingsSection 设置 UI 均在（0.7.20
  站点字体批次），撤项记档不写代码。
- 项 6（下载行拖拽到 Finder）**已交付**：DownloadPanel 完成行已挂
  CompletedFileDraggable（文件 URL 载体），撤项记档。
- 项 11（表单截图锚点）：核实 formFillPlan 从未存在——实际表单工具是
  fillForm；截图锚点按 fillForm 落地（字段裁图拼图附回执）。

### 批次

- **第一批**：1+2+3（PDF 工作台三件——导航面/批注/页面管理）。
- **第二批**：8+9+10+12+17（Agent×PDF 问答与深化 + 出件统一 + 一体转换
  工具 + crew 落盘——出件与转换同属"拿出去"链路）。
- **第三批**：7+11+4+5+6（UI 转换菜单 + 表单锚点收口 + 编辑器形状/全局
  字号/下载拖拽）。
- **第四批（收口）**：13+14+15+16+18 + 贯穿对账。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.16 规划稿（2026-10-28）—— PDF 深水区与办公互转补全

> 四主题骨架。0.8.15 把 PDF 做成工作台（看/批注/拆合/转换），本版往深水区走：
> **加密解锁、AcroForm 表单、扫描件 OCR、阅读进度**；转换面补上最后一块
> （CSV→xlsx 写入器）；融合面做**翻译引擎可插拔**与 DPP 跨源收尾；
> 替人干活深化 crew 编排与定时任务韧性。
>
> 版本号 **v0.8.16**。只规划，过目后才开发。

### 存量盘点（2026-10-28 核实）

- 系统级 Agent 工具（提醒事项/日历/备忘录）**已交付**：EventKitBridge
  （addReminder/listReminders/addEvent/complete/update/delete）与 NotesBridge
  （addNote/listNotes/searchNotes）全线接通工具面——Backlog 该条撤项记档。
- 下载面板**搜索框已交付**（Search Downloads）；定时任务**单次自动重试已交付**
  （失败后 ~30s 重试一次）——本版 16 是"次数可配+退避"的深化，不是新建。
- PDF：无 isLocked/unlock 处理（加密 PDF 打开即卡白）；无 AcroForm；无 OCR。
- 翻译：自研整页翻译（替换/对照双模式）无引擎选择——Backlog"可插拔"是真项。
- xlsx：只有读（SpreadsheetReader unzip+XMLParser）；无写入器——
  CSV→xlsx 是转换面最后缺口。
- DPP 跨源：切片一（声明合并+来源戳）已交付；剩余 = pageAction 的
  per-frame 动作目标路由。
- 定时任务产物、crew 报告落盘（0.8.15）已通。

### 一、浏览器基础能力（7 项）

1. **加密 PDF 密码解锁**（P1）：PDFWorkbenchModel 检测 `isLocked` →
   密码浮层 → `unlock(with:)`；错误密码原地重试、三次后提示"受密码保护"；
   解锁状态入会话（不落盘）。
2. **PDF 表单填写（AcroForm）**（P1，**spike 先行**）：PDFKit formFields
   枚举/填值/保存（可选 flatten）；工作台加"表单"侧栏 tab 列字段。
   **平台坑深——spike 不过（字段类型渲染不全/写保存丢值）即撤项归池，
   与表单截图锚点同纪律，不再顺延。**
3. **CSV→xlsx 纯数据写入器**（P2）：SpreadsheetBuffer → 最小 xlsx
   （zip + XML parts，复用读侧设施；只写值不写公式——既有口径）；
   查看器"另存为 xlsx"与 convertDocument 双入口；roundtrip 测试进
   harness（写 → SpreadsheetReader 读回核对）。
4. **扫描件 PDF OCR 直读**（P2）：readPdf 无文本层时 Vision OCR fallback
   （显式标注 scanned、页数上限 20）；convertDocument 的 pdf→docx/md 同步
   贯通——扫描件也能转出文档。
5. **PDF 阅读进度记忆**（P2）：按路径哈希记 lastPage + zoom（列宽记忆
   同款 UserDefaults 键族），重开恢复并轻提示"回到上次位置"。
6. **PDF 合并/拆分进 UI**（P2）：最近本地文件多选右键"合并为一个 PDF"
   （mergePDFs 管道）；单 PDF 右键"拆分页码范围…"（splitPDF 管道，
   弹页码输入）——工具能力上 UI。
7. **历史与书签轻量导出**（P2）：历史/书签面板各加"导出"——JSON 与
   CSV 两格式（全量备份 zip 之外的轻量迁移格式）。

### 二、Agent 基础能力（4 项）

8. **pdfPageScreenshot 工具**（P2）：按 path+page 返回单页位图（vision）
   ——图表/版面问答不再依赖整页截图；readPdf 扫描件回执标注 OCR 来源。
9. **convertDocument 表格→xlsx**（P2）：目标格式集加 xlsx（项 3 管道），
   工具描述同步。
10. **会话产物气泡**（P2）：回合产出的本地文件（exportDocument/
    convertDocument/zipFiles/crew 报告…）在消息流里渲染成文件 chip——
    点击直接进查看器；工具回执里的产物路径自动识别（复用最近文件类型图标）。
11. **crew 依赖编排**（P1）：crewDispatch 任务加 `dependsOn`（前序任务
    done 才派发，failed/cancelled 级联跳过并注明）——"先采集再汇总"
    两段式一条指令跑完，不再要两轮对话。

### 三、融合能力（4 项）

12. **翻译引擎可插拔**（P1，Backlog 提前）：设置页三档——自研（默认）/
    macOS 系统翻译/自定义 OpenAI 兼容端点；翻译栏快捷切换；术语表对
    自研档继续生效（系统档透传不动）。
13. **同步多档案**（P2，**设计稿先行**）：现状只同步活跃档案桶——
    设计"每档案独立游标 + 域后缀"方案（服务端零迁移优先），设计稿过目
    后再动工；动不了就只交设计稿。
14. **DPP 跨源动作路由补全**（P2，评审遗留）：pageAction 支持 frame 指定
    目标（同源/跨源 iframe 内动作），审批卡标注目标 frame 来源。
15. **Remote 文件搜索**（P2）：RemoteFilesView 加搜索框（文件名/kind
    过滤）+ ⌘⇧F 命中的本地文件可从手机远端打开（openRecentFile 已通，
    补搜索侧）。

### 四、替人干活（3 项）

16. **定时任务重试策略可配**（P2）：次数（1/2/3）+ 指数退避（30s 起）
    设置页可调、任务级可覆盖；重试耗尽才发失败通知（现状语义不变）。
17. **下载中心统计摘要**（P2）：面板顶部一条汇总（本周条数/体积、
    按类型分布 mini 条形）——纯本地派生。
18. **视频下载完成回执摘要**（P2）：下载完成的视频文件 ffprobe
    （已装时）取时长/分辨率进完成通知（与文档自动摘要同 opt-in 开关族）。

### 贯穿⑤ 可靠性

- 1.0 前清单月度对账：dogfooding 连续无崩溃 / 启动 P95 ≤700ms /
  强杀探针全绿（0.8.15 后首月）。
- YouTube 预览暂停（0.8.14）与崩溃后首启无窗：以用户实测为准，
  仍复现才修。

### 贯穿⑥ 可发现性

- 新工具（pdfPageScreenshot、convertDocument xlsx、crew dependsOn）
  进能力页（toolDefs 自动）；AcroForm spike 结论（做/不做+原因）写进
  docs/；翻译引擎档位进设置搜索。

### 明确不在本版

- xlsx 公式重算（既有红线）；PDF 正文重排编辑（排版引擎量级）。
- 下载限速（WebKit 无 API，勿做假 UI）；passkey（等 Apple 批复）。
- 应用内更新差量化（全量 zip 够用，Backlog 保留）。
- Notes/Reminders 系统工具（已交付——本稿盘点撤项，不再立项）。

### 批次

- **第一批**：1+2+5+6（PDF 深水区——加密解锁/AcroForm spike/进度记忆/
  合并拆分 UI）。
- **第二批**：3+4+8+9（xlsx 写入器 + OCR 直读 + 工具面扩展 + 产物气泡）。
- **第三批**：11+12+14（crew 依赖编排 + 翻译引擎 + DPP 跨源收尾）。
- **第四批（收口）**：7+10+13+15+16+17+18 + 贯穿对账。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.17 规划稿（2026-10-28）—— 沉淀与同步：把读到的东西留下来

> 四主题骨架。0.8.15/16 把 PDF 做成了工作台、把办公写回补全；本版主线是
> **沉淀**：阅读高亮、PDF 批注、网页摘录统一成一个可搜索的摘录库并跨设备
> 同步（第十三同步域）；**同步**侧补完多档案方案（0.8.16 遗留设计稿）。
> 办公三连的自然延伸：迁移闭环（导入对偶导出）与 PDF 生态细活。
>
> 版本号 **v0.8.17**。只规划，过目后才开发。

### 存量盘点修正（2026-10-28 执行期核实）

- 项 1（PDF 大纲书签编辑）**撤项**：spike 实证 PDFKit 程序化建树
  （PDFOutline + insertChild + outlineRoot 赋值）写入后重读 outlineRoot
  为 nil——document.write 不保真大纲。
- 项 3（双指灵敏度/滚轮平滑滚动）**撤项**：WebKit 无公开 API，按
  "勿做假 UI"红线归池。
- 项 13（同步状态面板）核实为**已交付 + 一处增量**：逐域状态本就在
  类目开关副标题、设备+游标在 DevicesSection（v0.7.23）；本批补上
  待删墓碑计数展示。

### 存量盘点（2026-10-28 核实）

- 阅读高亮/笔记：ReaderHighlightStore + AnnotationStore 本地齐备；
  **未进同步**（服务端 DOMAINS 12 类无 excerpts）——多设备研究笔记断链。
- 技能：SKILL.md 无参数槽位（无 vars 概念）；会话模板已有 {{变量}} 套用
  （SessionTemplates.variables/render）——UX 可复用。
- 同步多档案：SyncStore 单桶（活跃档案），0.8.16 项 13 设计稿未做——遗留。
- 历史/书签：0.8.16 已有 JSON/CSV **导出**；导入侧只有 HTML——迁移闭环差一半。
- PDF：大纲只读（无写侧）；单页视图；批注列表可看不可导出。
- 双指滑动灵敏度/滚轮平滑滚动设置：无（Backlog 长尾确认仍在）。
- crew dependsOn（0.8.16）只管一次派发内的任务间依赖；**定时任务之间**无链。

### 一、浏览器基础能力（5 项）

1. **PDF 大纲书签编辑**（P2）：侧栏大纲可添加（当前页）、重命名、删除、
   上下移；与批注一并 ⌘S 落盘（PDFOutline 写侧，PDFKit 支持）。
2. **历史/书签 JSON·CSV 导入**（P2）：与 0.8.16 导出对偶——设置页或面板
   导入入口 + 冲突处理（书签走既有导入去重向导基建；历史按 URL+时间去重）；
   轻量迁移闭环成形。
3. **双指滑动灵敏度与滚轮平滑滚动**（P2，Backlog 长尾）：设置页两档
   （灵敏度：系统默认/高；平滑滚动：开/关，注入 CSS scroll-behavior 或
   事件拦截按实测选型， spike 先行——若 WKWebView 层不可控即只交灵敏度档）。
4. **PDF 双页对开**（P2）：工具条单页/双页切换（PDFView displayMode，
   连续模式保持）；横排文档与书籍阅读场景。
5. **新标签页最近文件搜索**（P3）：最近本地文件区加过滤框（按文件名；
   内容检索仍走 ⌘⇧F）。

### 二、Agent 基础能力（4 项）

6. **技能参数化**（P1）：SKILL.md frontmatter 支持 `vars:`（名/默认值/
   说明），运行技能时弹变量表单（复用会话模板 {{变量}} 套用 UX）；
   无 vars 技能行为不变；SkillScanner/SkillAuthoring 两端同步。
7. **同步多档案**（P1，0.8.16 遗留设计稿这次真做）：设计稿先行——每档案
   独立游标与键域（domain 后缀 `bookmarks@<profileID>` 方案 vs 专表行键，
   服务端零迁移优先）；设计稿过目后落地，动不了只交设计稿并说明堵点。
8. **记忆时间线**（P2）：记忆页按月分组 + 按来源（页面/对话/手动/点踩）
   筛选 + 多选批量清理——200 条上限的治理面。
9. **定时任务产物附件化**（P2）：任务完成通知带产物文件 chip（复用
   ArtifactPaths 检测），点开直达应用内查看器。

### 三、融合能力（4 项）

10. **摘录库**（P1，主题旗舰）：阅读高亮/笔记 + PDF 批注（高亮/便签）+
    网页选区摘录统一进本地库（来源 URL/标题/时间/类型），跨文档搜索、
    按来源与类型过滤、一键导出 Markdown 笔记本（按来源分节）；独立面板
    （Agent 窗口新目的地 + 设置搜索收录）。
11. **摘录同步第十三域**（P1）：`excerpts` 域（服务端 DOMAINS 加一行、
    走通用表零迁移；客户端 SyncEngine domainAdapters 加一行——既有
    checklist 全自动生效）；tombstone/衰减语义照 agent_memory 先例。
12. **PDF 批注收入摘录库**（P2）：PDF 工作台批注列表逐条/全选"收进摘录库"
    （带页码引用）；网页划词工具条加"存为摘录"。
13. **同步状态面板**（P2）：设置 Sync 区块加"设备与游标"展开——各域最近
    同步时间、游标、待推条数（读 SyncStore 本地状态；服务端台账仍归 admin）。

### 四、替人干活（3 项）

14. **定时任务依赖链**（P2）：任务设置可选"完成后触发"另一任务（一次性
    链，防环校验照 crew dependsOn 先例）——采集任务跑完自动接汇总任务。
15. **crew 报告模板**（P3）：报告 Markdown 段落结构可自定义（设置项存
    模板串，占位符 objective/tasks/usage/duration），默认模板=现状。
16. **下载自动归档规则**（P3，默认关）：规则表（扩展名/来源域匹配 →
    子目录）完成后自动移动；规则可增删、移动有 toast 可撤销（移动回原处）。

### 贯穿⑤ 可靠性

- 1.0 前清单月度对账：dogfooding 连续无崩溃 / 启动 P95 ≤700ms / 强杀探针。
- YouTube 预览暂停与崩溃后首启无窗：持续以用户实测为准。
- 摘录库同步走既有闸门：api-sync-smoke 扩 excerpts 域用例。

### 贯穿⑥ 可发现性

- excerpts 域进设置同步开关（枚举自动）；摘录库/技能 vars 进设置搜索；
  导入向导入口进历史/书签面板帮助提示。

### 明确不在本版

- 翻译引擎可插拔（TranslationSession 无法独立 init——0.8.16 spike 证伪，
  等系统开放独立 session）。
- xlsx 公式重算 / PDF 正文重排 / 下载限速 / passkey（既有口径不变）。
- 摘录库不做编辑器（只沉淀+搜索+导出；做笔记应用是另一个产品）。
- 应用内更新差量化（全量 zip 够用，Backlog 保留）。

### 批次

- **第一批**：10+12+11（摘录库旗舰：库 + PDF 批注收入 + 第十三同步域）。
- **第二批**：6+7+8（技能参数化 + 多档案同步 + 记忆时间线）。
- **第三批**：1+2+3+4（PDF 大纲编辑/导入向导/滚动设置/双页对开）。
- **第四批（收口）**：5+9+13+14+15+16 + 贯穿对账。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.18 规划稿（2026-10-29）—— 同步收官与治理面：让已有的能力有门可走

> 四主题骨架。0.8.17 完成摘录库与第十三同步域；本版主线两条：
> **同步收官**（多档案落地——0.8.17 设计稿方案 A、服务端 excerpts 部署、
> Remote 摘录）与**治理面补全**（0.8.17 两个 UserDefaults 后门规则表
> 补设置 UI、审批沉淀规则可查可清、crew 上限可配）。
>
> 版本号 **v0.8.18**。只规划，过目后才开发。

### 存量盘点修正（2026-10-29 执行期核实）

- 项 4（查找栏大小写开关）**撤项**：FindBar 的 Aa 切换 + WebView JS flags
  早已交付（findCountJS/findSnippetJS caseSensitive 全链路在）。

### 存量盘点（2026-10-29 核实）

- 多档案同步：设计稿已批路线（docs/SYNC-MULTI-PROFILE-DESIGN.md 方案 A
  domain 后缀），服务端零迁移、客户端域键后缀——待实施。
- 下载归档规则（0.8.17）与 crew 报告模板（0.8.17）：**只有 UserDefaults
  键、无 UI**——普通用户无门可走，本版补面板。
- 审批 host 规则：`.alwaysAllow`/`.deny` 会沉淀进 ApprovalPolicy（0.8.1 起），
  **无查看/清理 UI**——沉淀久了用户不知道放行过什么。
- crew 规模上限 6 硬编码（AgentCrewStore）。
- 阅读列表离线缓存、审批规则沉淀（resolveApproval siteGrant）、阅读高亮
  同步缺口的摘录面（0.8.17）：**已交付**，不再立项。
- 下载面板无多选；表格查看器只冻结首行（首列无）；⌘F 无大小写开关；
  PDF 选区复制带硬换行。

### 一、浏览器基础能力（5 项）

1. **表格查看器冻结首列**（P2）：横向滚动时第一列（行号/标识列）固定，
   与既有首行冻结对齐（大宽表可读性）。
2. **PDF 选区复制段落化**（P2）：⌘C 去除行内硬换行（段落重排，原始
   布局用 ⇧⌘C 原样复制兜底）。
3. **下载面板多选批量**（P2）：⌘点多选 → 批量打开/在 Finder 显示/删除；
   与既有单行双击/右键不互抢。
4. **查找栏大小写敏感开关**（P2）：⌘F 加 Aa 切换（默认不敏感，现状）。
5. **新标签页最近文件右键"重命名…"**（P3）：单文件重命名（复用
   batchRename 管道校验），改名后台账与各处显示同步。

### 二、Agent 基础能力（4 项）

6. **crew 报告模板编辑 UI**（P2）：Agent 窗口设置区 textarea + 占位符
   速查（objective/done/failed/duration/usage/tasks）+ 恢复默认；
   存储键沿用 "crew.reportTemplate"。
7. **审批沉淀规则面板**（P1）：查看 ApprovalPolicy 已沉淀的
   allow/deny host 规则（哪个站、哪个工具、何时），逐条删除/全清；
   挂 Agent 窗口"能力"或设置页。
8. **定时任务运行时间线**（P2）：任务页加"最近 7 天运行分布"小节
   （RunRecord 已有数据，纯视图）。
9. **摘录库 Agent 起草**（P2）：摘录面板多选 → "让 Agent 起草"——
   选中摘录拼进 prompt（带来源），交付活会话出周报/笔记/摘要。

### 三、融合能力（4 项）

10. **多档案同步实施**（P1，本版主菜）：方案 A 落地——服务端 DOMAINS
    前缀匹配放宽 + api-sync-smoke 用例；客户端域键 `domain@<profileID>`
    （游标/开关/脏标记按档案隔离）+ 设置页显示当前同步的档案名；
    切档案全量对账一轮。E2E：双档案 roundtrip。
11. **服务端 excerpts 部署**（P1，运营项）：API 镜像构建（含 0.8.17
    DOMAINS 增量）+ 生产部署步骤核对 + app 侧摘录同步真实端点 E2E。
12. **Remote 摘录**（P2）：Mac 端摘录帧（excerpts 前 20 条：标题/类型/
    来源）+ iOS 端视图 + "在 Mac 上打开"复用 openRecentFile 语义。
13. **摘录来源 PDF 跳转带页码**（P3）：file:// 来源存 `#page=N`
    fragment，查看器路由解析后 requestGoToPage——摘录点击直达所在页。

### 四、替人干活（3 项）

14. **下载归档规则编辑 UI**（P1）：设置 Downloads 节规则表增删改
    （扩展名/来源域 → 子目录 + 启停），存储沿用 "downloadArchiveRules"；
    交互预览"下次下载将移入 …"。
15. **crew 规模上限可配**（P3）：2-10（默认 6），UserDefaults 键，
    crewDispatch 校验读配置。
16. **归档规则桥端点**（P3）：GET/POST /downloads/rules（读/写规则表）——
    Agent 与自动化可代管。

### 贯穿⑤ 可靠性

- 多档案同步 E2E（双档案 roundtrip）+ excerpts 真端点 E2E（部署后）。
- 1.0 前清单月度对账：dogfooding 连续无崩溃 / 启动 P95 ≤700ms / 强杀探针。
- 崩溃后首启无窗 / YouTube 预览暂停：持续以用户实测为准。

### 贯穿⑥ 可发现性

- 新 UI（模板/规则/审批面板）进设置搜索；Remote 摘录进帮助提示；
  新桥端点进端点索引。

### 明确不在本版

- PDF 大纲编辑（PDFKit 写入不保真——0.8.17 spike 证伪，维持撤项）。
- 翻译引擎可插拔（TranslationSession 独立 init 未开放，等系统）。
- 下载限速 / passkey / 更新差量化（既有口径不变）。
- 摘录库不做编辑器（0.8.17 口径：只沉淀+搜索+导出）。

### 批次

- **第一批**：10+11+12（同步收官主线——多档案 + 服务端部署 + Remote 摘录）。
- **第二批**：1+2+3+4+5（浏览器基础五件）。
- **第三批**：6+7+8+9+13（Agent 治理 + 摘录深化）。
- **第四批（收口）**：14+15+16 + 贯穿对账。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.19 规划稿（2026-10-29）—— 顺手的日常：浏览器个性化与 Agent 的存在感

> 四主题骨架，按用户要求扩量（21 项）。0.8.18 完成同步收官与治理面；本版
> 主线两条：**浏览器日常个性化**（新标签页组件开关、标签悬停预览、剪贴板
> 历史——三个 Chrome/Safari 用户天天摸的面）与 **Agent 的存在感**（技能
> Gallery、成本预算告警、子代理观察面、Remote 任务编辑——让 Agent 的
> 能力看得见、够得着、管得住）。
>
> 版本号 **v0.8.19**。只规划，过目后才开发。

### 存量盘点修正（2026-10-29 执行期核实）

- 项 2（标签悬停预览）**撤项**：TabBar 已有完整 hover 250ms + 后台缩略图
  缓存 + 现场抓帧推送管线。
- 项 4→5（地址栏粘贴直达）**撤项**：URLBarField 的 paste-and-go 菜单已有。
- 项 9（子代理观察面）**撤项**：AgentPanel runningSubagents 实时行已交付。
- 项 12（技能参数化进 Remote）**撤项**：vars 缺失 → Error 清单 → 模型
  askUser → 手机问题卡，天然全链路。
- 项 17（监视历史时间线）**撤项**：PageWatch historyCap 60 + 中心面板已交付。
- 项 16（WebApp 徽标）**撤销**：macOS Dock 徽标是 app 级单数，per-WebApp
  无系统支持。
- 项 1 排序子项、14（剪贴板同步）、15（数据集调度）、21（简报进 Remote）
  **顺延 0.8.20**（机制级理由见 CHANGELOG 收官批条目）。

### 存量盘点（2026-10-29 核实）

- 整页截图（fullPageScreenshot 命令）、地址/表单自动填充
  （FormAutofillProfile 全字段）、阅读列表离线缓存：**已交付**，撤项不立项。
- 标签悬停预览：无（TabBar 无预览形态）；剪贴板历史：无；成本预算告警：
  无（UsageStats 只有统计）；WebApp 徽标/通知：无；Remote 任务编辑：无
  （RemoteTasksView 只读）；子代理独立观察面：无（crew 有、单发子代理无）；
  新标签页各区显隐开关：无；摘录未进 ⌘⇧F。
- 数据集（DatasetCollector）：单次采集直通指标导入；无定时/版本化。
- BackupService：手动 + 桥触发；无调度。

### 一、浏览器基础能力（6 项）

1. **新标签页组件开关与排序**（P1）：设置页或新标签页编辑模式——
   快速拨号/最近访问/最近本地文件/阅读列表速览/摘录速览各区显隐 +
   拖拽排序；配置随同步走（settings 域新键）。
2. **标签悬停预览**（P1，旗舰）：悬停标签 300ms 弹缩略图卡（320×200，
   页面标题+host+快照）；活动标签实时 takeSnapshot，后台标签用挂起时
   缓存快照（无则站名占位）；Escape/移开即收。
3. **剪贴板历史**（P1，旗舰）：应用内 ⌘⇧V 面板——最近 30 条文本/URL/
   文件路径复制记录，搜索过滤、点击回灌剪贴板；隐私热区：密码字段复制
   不记录、可一键清空、默认保留 24h。
4. **摘录库进 ⌘⇧F**（P2，第七源）：内容命中带类型徽标，回车开来源
   （复用 ExcerptsPanel 的 openSource 路由含 #page 深链）。
5. **地址栏粘贴直达**（P3）：剪贴板是 URL 时地址栏空态显示
   "粘贴并前往"chip（Chrome 惯例）；⌘L 后 ⌘V 直达。
6. **标签页挂起管理**（P2）：挂起列表页——哪些标签挂了/挂起时长/手动
   挂起与唤醒（挂起策略 0.6.4 的可视化治理面）。

### 二、Agent 基础能力（6 项）

7. **技能 Gallery**（P1，旗舰）：白板 Gallery 同款——产品页 /gallery/
   加技能分栏（.skill 包 + SKILL.md 渲染预览），应用内技能页"发现"tab
   浏览/一键安装（installFromURL 已通）；官方收录第一批：现有内置技能
   + README 精选。
8. **成本预算告警**（P1）：设置页日/月预算线（美元，按 UsageStats 已有
   单价核算）——达到 80% 提醒、100% routine 通知+面板横幅；默认关。
9. **子代理观察面**（P2）：spawnSubagent 运行中列表（目标/状态/耗时/
   token）+ 取消；crew 观察面的单发对偶（数据在会话工具消息，补
   进行中登记表）。
10. **Remote 定时任务编辑**（P2）：手机端创建/编辑/启停任务（tasks 帧
    带 id 全量回传 + createTask/updateTask/toggleTask 远端命令——
    0.8.11 只读面的写侧）。
11. **定时任务失败诊断卡**（P2）：失败通知带错误分类（网络/审批/超时/
    模型）与"一键重跑"深链（RunRecord.error → 分类启发式）。
12. **技能参数化进 Remote**（P3）：带 vars 的技能在手机"使用"时同样
    弹填值表单（Mac 端 0.8.17 表单的远端对偶）。

### 三、融合能力（5 项）

13. **摘录分享卡**（P2）：单条摘录导出精美图片（分享卡管线复用：
    引文排版+来源+强调色），右键"导出分享卡"。
14. **剪贴板历史进跨设备**（P3，opt-in 默认关）：文本剪贴板历史走
    settings 域新键同步（24h 过滤、E2E 加密管道直接复用）；手机端
    Remote 显示最近 10 条。
15. **数据集定时采集**（P2）：DatasetCollector 加调度（复用
    ScheduledTask 管道：到点采集 → 版本快照落盘）+ 快照 diff 摘要
    （新增/消失行数）进任务回执。
16. **Web App 徽标与通知**（P2）：独立 Web App 窗口的 Dock 徽标
    （页内未读/计数经 DPP/JS 桥上报）+ 系统通知路由到所属 App 窗口。
17. **监视历史时间线**（P3）：PageWatch 每次检查的 diff 累积成
    时间线视图（某监视条目 → 变化历史列表，每步前后文对照）——
    PageWatchDiff 已有，补存储与视图。

### 四、替人干活（4 项）

18. **自动备份调度**（P1）：每日/每周 → 指定目录 + 保留最近 N 份
    （BackupService 补定时与轮转清理；备份完成 routine 通知）。
19. **crew 对比矩阵**（P2）：多 worker 任务可标 `compare: true`——
    收尾时把各窗报告的关键结论抽成对比表上白板（crew 摘要的结构化
    升级，模板占位符 {{comparison}}）。
20. **任务夜间窗口**（P3）：任务级"免打扰时段顺延"开关——开则
    到点落在 quiet hours 时延迟到窗口结束集中跑（NotificationPolicy
    复用），关则照常夜间执行（通知走既有分级）。
21. **每日简报进 Remote**（P3）：简报生成后推帧到手机（recentFiles
    同款通道），iOS 侧只读列表 + "在 Mac 上处理"。

### 贯穿⑤ 可靠性

- 1.0 前清单月度对账：dogfooding 连续无崩溃 / 启动 P95 ≤700ms /
  强杀探针全绿；新标签页开关/剪贴板历史等新 UserDefaults 键进
  BackupArchive 备份域核对。
- 多档案同步/excerpts 真端点 E2E（生产部署 OPS-SYNC-DEPLOY 后）。

### 贯穿⑥ 可发现性

- 技能 Gallery 上产品页（featureList/llms/sitemap 同步 + FAQ 一条）；
  剪贴板历史/标签预览/组件开关进设置搜索与速查表；新桥键进端点索引。

### 明确不在本版

- 翻译引擎可插拔（等系统开放 TranslationSession 独立 init）。
- PDF 大纲编辑（PDFKit 写入不保真——维持撤项）。
- 下载限速 / passkey / 更新差量化 / 垂直标签栏（既有口径）。
- 摘录库不做编辑器；剪贴板历史不做图片/文件内容预览（只登记元数据）。

### 批次

- **第一批**：2+3（两大旗舰：标签悬停预览 + 剪贴板历史）+ 5+6（小件）。
- **第二批**：7+9+10+12（Agent 存在感：技能 Gallery + 子代理面 +
  Remote 任务编辑）。
- **第三批**：1+4+8（个性化收尾：组件开关 + 摘录第七源 + 预算告警）
  + 11。
- **第四批（收口）**：13+14+15+16+17+18+19+20+21 + 贯穿对账。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.20 规划稿（2026-10-29）—— 自动化管线：让机器替机器干活

> 四主题骨架，21 项。0.8.19 顺延三件（剪贴板同步/数据集调度/简报进 Remote）
> 是本版现成主力；主线 = **自动化管线**——工作流转技能、下载后处理链、
> 数据集定时采集、任务链/crew 对比已就位的编排面继续加深。
>
> 版本号 **v0.8.20**。只规划，过目后才开发。

### 存量盘点（2026-10-29 核实）

- 顺延池（0.8.19 有据顺延）：剪贴板同步（需专用 adapter）、数据集调度
  （DatasetSpec 需 id 化 + builtin kind 白名单扩展）、简报进 Remote
  （简报文本未产物化）。三项本版全部收口。
- 标签自动刷新 / 会话分支 / 记忆导入 / 工作流转技能：**无**（真项）。
- Remote：手机端不能发起下载、无会话归档管理（真项）。
- 记忆知识库导出（0.7.7）已有，导入侧无——对偶缺口。
- 任务链 chainTo、crew 对比、备份调度、成本预算（0.8.17–19）编排基建全在。

### 一、浏览器基础能力（5 项）

1. **标签自动刷新**（P2）：标签右键"自动刷新"档位（10s/30s/1m/5m/关），
   后台标签照刷；活动指示（胶囊角标秒针）；快照管线兼容（预览不吃抖动帧）。
2. **摘录标签与收藏**（P2）：Excerpt 加 tags + pinned；面板过滤 chip +
   置顶；同步 payload 自然携带（Excerpt Codable 加字段，旧数据兼容）。
3. **PDF 全文朗读**（P3）：朗读管线对 PDF 取文（当前页起、逐页游标、
   页码指示）；工具条朗读钮（readAloud 的 PDF 对偶）。
4. **下载磁盘空间卫士**（P2）：下载目录剩余空间低于阈值（可配，默认 2GB）
   时暂停新任务启动 + 面板横幅提示（批量已有预留 5GB 硬线，单下载补齐）。
5. **网页右键"收藏此页到摘录"**（P3）：页面级快速收录（title + URL +
   meta description / 选区文本），与划词摘录同一去向。

### 二、Agent 基础能力（5 项）

6. **工作流 → 技能转换**（P1，旗舰）：录制回放（0.7.29）的步骤序列转
   SKILL.md——每步转自然语言指令 + 选择器/等待；可加 vars 参数化；
   转换后仍可回放引擎执行（技能是"可读可改的回放"）。
7. **会话分支**（P1）：从任意消息 fork 新会话——历史截断复制 + 新
   conversationID；分支标记来源会话；面板消息右键入口。
8. **记忆导入**（P2）：md/JSON → AgentMemoryStore（对偶 0.7.7 导出）；
   冲突走既有去重与冲突复核向导。
9. **定时任务周历视图**（P3）：7 天 × 24 小时热力网格（调度落点/最近
   运行叠加）——0.8.18 条形的深化。
10. **crewDispatch 预设**（P3）：命名 crew 配置（objective+tasks+compare+
    windowMode）存模板，/crew 模板一键派发。

### 三、融合能力（5 项）

11. **剪贴板同步第十四域**（P1，顺延收口）：ClipboardHistoryStore 补
    upsertForSync/removeForSync/pendingDeletions 口 + SyncEngine adapter
    （excerpts 同款纪律）；opt-in 默认关（隐私敏感——开关文案写明"复制
    内容全量跨设备"）；TTL 24h 双端一致。
12. **数据集定时采集**（P2，顺延收口）：DatasetSpec 加 id（旧数据兼容）
    + builtin kind `dataset:<id>` 白名单扩展 + deliverBuiltin 跑
    DatasetCollector.collect → 版本快照落盘 + diff 摘要回执；
    采集面板加"定时"入口（复用任务编辑器）。
13. **每日简报产物化进 Remote**（P2，顺延收口）：简报文本落 workspace
    `brief-<date>.md` + RecentLocalFiles 入账 + briefs 帧推手机（最近 7
    份），iOS 只读 + "在 Mac 上打开"。
14. **监视变化进摘录**（P3）：PageWatch 检查到变化 → 中心面板"收进摘录"
    （变化文本 + URL + 时间），监控结果进沉淀管线。
15. **Remote 发起下载**（P2）：手机端粘贴 URL → startDownload 远端命令
    → Mac 下载（进度走既有 downloads 帧）；危险扩展名照走审批。

### 四、替人干活（4 项）

16. **下载后处理链**（P1，旗舰）：0.8.17 归档规则升级为"归档 + 动作"——
    命中规则可选触发 convertDocument（pdf→md、表格→xlsx 等），产物入账
    并通知；规则编辑器加目标格式列。
17. **Remote 会话归档管理**（P3）：手机端查看归档会话列表 + 一键恢复到
    Mac（listArchivedSessions/restoreArchivedSession 的遥控对偶）。
18. **定时任务导出/导入**（P2）：任务配置 JSON 导出（名称/提示词/节奏/
    链/夜间开关）→ 导入重建——团队任务模板分享；导入按名冲突询问覆盖。
19. **备份自检**（P3）：调度备份完成后 BackupService.preview() 自检 +
    通知附校验结果（条目数/版本/可导入）。
20. **Remote 下载管理增强**（P3）：手机端批量清已完成/全部暂停（
    clearFinished/pauseAll/resumeAll 远端命令补齐——单条已有）。

### 贯穿⑤ 可靠性

- 1.0 前清单月度对账：dogfooding 连续无崩溃 / 启动 P95 ≤700ms / 强杀探针。
- 剪贴板同步域 E2E（api-sync-smoke 扩 clipboard 用例）；数据集调度
  E2E（fake 端点采集 roundtrip）。
- 崩溃后首启无窗 / YouTube 预览暂停：持续以用户实测为准。

### 贯穿⑥ 可发现性

- **技能 Gallery 上产品页**（0.8.19 遗留：featureList/llms/sitemap +
  FAQ 一条 + gallery 页互链）；clipboard 第十四域进设置同步开关（枚举
  自动）；新桥命令进端点索引；工作流转换进技能页帮助。

### 明确不在本版

- 翻译引擎可插拔（TranslationSession 独立 init 未开放，等系统）。
- PDF 大纲编辑（PDFKit 写入不保真——维持撤项）。
- 下载限速 / passkey / 更新差量化 / 垂直标签栏 / 摘录编辑器（既有口径）。
- 剪贴板历史不做图片/文件内容预览；工作流转换不做视觉编辑器
  （SKILL.md 手改——转换是单向生成，不是双向同步）。

### 批次

- **第一批**：6（工作流→技能旗舰）+ 1（自动刷新）+ 11（剪贴板同步域）。
- **第二批**：7+8+9（fork/记忆导入/周历）+ 2（摘录标签）。
- **第三批**：12+13+14（顺延三件收口）+ 16（下载后处理链）。
- **第四批（收口）**：3+4+5+10+15+17+18+19+20 + 贯穿对账。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.22 规划稿（2026-10-30）—— 找得到、连得上：全库语义检索 × 跨标签上下文 × 系统存在感

> 四主题骨架，20 项。0.8.0–0.8.21 把"内容"堆起来了（历史正文索引、摘录库、
> 阅读高亮、会话、记忆），但**检索仍全是字面匹配**：端上向量模型（22MB bge）
> 只服务记忆事实，其余沉淀搜不到"意思"。本版主线 = 把本地语料变成**端上语义
> 索引**，再让 Agent 看见"所有标签"、让 macOS 各入口（Spotlight/Services/
> Quick Look）都能找到 Desire。
>
> 版本号 **v0.8.22**。只规划，过目后才开发。

### 存量盘点（2026-10-30 核实，逐条对代码）

- **语义检索：无**。`BGEEmbedder`/`MemoryRetrieval` 只被记忆事实调用；
  `SearchEverywhere` 七源（tab/history/bookmark/readingList/agentConversation/
  excerpt/localFile）全是 `lowercased().contains`；`HistoryContentSearch`
  是中文单字+双字确定性匹配，无向量。
- **多标签摘要：无**。`toolDefs` 无 `summarizeTabs`/`readTabs` 类工具；
  已有 `summarizeReadingList`（后台逐页摘要）可复用其"离屏取文+后台任务"管线。
- **聊天 @ 标签引用：无**。输入框无 `@` 解析（全仓 `@` 命中都在 URL/邮箱场景）。
- **Spotlight / Services / Quick Look：全仓 0 引用**（`CoreSpotlight`、
  `NSProviderService`/`NSPasteboard.services`、`QLPreviewPanel` 各 0 文件）。
- **摘录/高亮分享：无**。仅有页面分享（`Toolbar.swift` 的
  `NSSharingServicePicker`）；摘录面板与阅读高亮面板无分享入口。
- **间隔复习：无**。`dueDate` 命中全在运营日历（Promotion），与摘录无关。
- **站点数据定期清理：无**。只有设置页手动 `clearBrowsingData` 与
  逐站点记录清理；无保留期规则、无定时。
- **知识周报：无**。`WeeklyReportPipeline` 是"Agent 用量周报"（确定性、零模型），
  不是阅读/摘录聚类。
- **已交付、本版不重复**：历史正文索引（0.8.0，字面）、阅读高亮+批注+Markdown
  导出（0.7.29）、阅读模式朗读（ReaderSpeechService）、页面分享（0.7.x）、
  记忆向量检索（0.7.1）、多窗口感知（`<environment>` 列窗口 + `listWindows` +
  crew `windowMode`，0.7.6/0.8.10）、集中搜索七源（0.7.14/0.8.17）、
  设置全文检索（0.8.1）。

### 一、浏览器基础能力（5 项）

1. **语义索引内核**（P0，旗舰）：新增 `SemanticIndex`——把**历史正文 / 书签 /
   摘录 / 阅读高亮 / 会话消息**切成条目（每源上限：历史 2 万条 × 3000 字、
   摘录 500、书签全量、高亮全量、会话最近 200 个 × 每会话 40 条），
   端上向量化后分源分片落盘（原子写、可续建、内容哈希去重）。
   **语种路由**：中文条目走 `BGEEmbedder`（bge-small-zh，~4ms/条），
   英文条目走 `NLEmbedding.sentenceEmbedding(for: .english)`；
   任一模型不可用 → 该源退回字面检索，检索路径绝不因模型挂掉。
   **先 spike 后动工**：200 条真实历史 + 20 条中文/英文查询做召回对照，
   英文侧不达标就只做中文语义（英文退回 BM25），不硬撑。
   构建放后台低优先级、分批让出主线程；纯本地、不进同步、不进备份。
2. **集中搜索语义模式**（P0）：⌘⇧F 增加"语义"档（默认"智能"=字面优先、
   语义补位）：命中带相关度与来源 chip，与字面结果按 URL/条目 id 去重合并；
   查询为空时不出请求；键盘导航/高亮沿用。
   顺带把**记忆事实**加为第八源（现在只能靠 Agent 回忆，搜不到）。
3. **相似内容**（P1）：摘录详情、阅读高亮面板、书签详情显示"相关"（跨源
   向量近邻 top 5，标注来源与相关度），点击直达对应面板/标签页——
   把沉淀从"各自孤岛"变成互相可发现。
4. **地址栏语义兜底**（P2）：点回车无字面候选命中时，下拉底部给 1–2 条
   "相关页面/摘录"（阈值高、可关）；不改变既有回车语义（仍打开输入内容）。
5. **索引管理面板**（P2）：设置 → 搜索与索引：各源条数/体积/最后构建时间、
   逐源开关、立即重建、清空索引；桥端点 `GET /index/status`、
   `POST /index/rebuild`、`GET /search/semantic?q=&source=`。

### 二、Agent 基础能力（5 项）

6. **多标签摘要工具**（P1，旗舰）：`summarizeTabs`——入参
   `urls?`（缺省 = 当前窗口全部标签）/`group?`/`maxCharsPerTab`；
   后台逐页取文（优先复用已开标签，登录态生效；无标签则离屏加载），
   每页 2–3 句 + 末尾总览；**立刻返回任务 id**，完成回执走既有
   `onCrewSettled` 同款备注 + 通知（长任务不许阻塞回合）。
7. **问所有标签**（P1）：一键把当前窗口标签（标题+URL+正文，逐页 6k 字符、
   总量 60k 封顶）合成上下文开启回合，回答带 `[1][2]` 来源编号，
   面板可点编号跳到对应标签；入口 = 标签概览工具栏 + 桥端点。
8. **@ 标签引用**（P2）：聊天输入框打 `@` 弹出标签选择（标题/URL 过滤），
   选中后以 chip 附在本轮（正文按 6k 截断），发送时并入 `page_context`
   之后的 `<tab_refs>` 段；chip 可单独移除；不改变现有输入历史语义。
9. **会话语义排序**（P2）：`searchConversations` 增加语义档（复用 1 的
   会话分片），命中消息高亮并给相关度；桥参数 `mode=literal|semantic`。
10. **阅读列表正文入索引**（P3）：`HistoryContentStore` 目前只覆盖"访问过的
    页面"；阅读列表条目在打开/摘要时补建正文（同源同开关），供字面与语义
    检索共用。

### 三、融合能力（5 项）

11. **Spotlight 索引**（P1）：`CSSearchableIndex` 索引历史/书签/摘录
    （标题、URL、摘要/正文前 500 字、来源标记），增量更新（增删改各自
    入队去抖）；Spotlight 点结果 → 应用内对应位置（历史条目/书签/摘录）；
    设置开关（默认开，隐私说明写明"只在本地索引"）。
12. **Services 菜单**（P2）：Info.plist 声明 + provider——任意应用选中文本 →
    "收进摘录" / "问 Desire"；选中链接 → "在 Desire 中打开"；
    结果走通知回执（不在前台时也不丢）。
13. **Quick Look 预览**（P2）：下载列表与最近本地文件列表支持空格预览
    （`QLPreviewPanel` 数据源接本地文件 URL）；预览窗不抢主窗焦点，
    Esc 关闭。
14. **摘录与高亮分享**（P3）：摘录面板、阅读高亮面板加系统分享
    （文本 + 来源 URL + 时间），复用 `NSSharingServicePicker`。
15. **菜单栏快速检索**（P3）：菜单栏快速入口（现有"问 Agent"）增加
    "搜历史/摘录"档：输入即时出前 5 条，回车在浏览器打开/跳到摘录面板。

### 四、替人干活（5 项）

16. **知识周报**（P2）：每周日汇总本周新增摘录/高亮/常访问站点，
    用 1 的向量做主题聚类（3–6 个主题簇，每簇给代表条目），
    产物 `knowledge-weekly-<date>.md` 落 workspace + RecentLocalFiles 入账 +
    通知；**确定性优先**（聚类不调模型，摘要句可由 Agent 在通知里一键补）。
17. **复习队列**（P2）：摘录/高亮间隔重复（1/3/7/21/60 天档），
    Activity 收件箱出"今日回顾"（到期条目 + 原文 + 来源）；
    "记得/忘了"调档（忘了回到第 1 档），本地存储（不随同步，口径写明）；
    与语义索引共用条目 id。
18. **收件箱语义聚类**（P3）：Activity 收件箱列表按主题聚类分组
    （同 16 的聚类器），组头显示主题词与条数，可折叠。
19. **站点数据定期清理**（P2）：规则式清理——仅对**用户点名的站点清单**
    生效，保留期 N 天，`WKWebsiteDataStore.removeData(ofTypes:modifiedSince:)`
    执行；默认关闭、首次开需确认清单；执行前 dry-run 预览条数、
    执行后写活动日志（复用备份调度定时器，不新增守护进程）。
20. **索引与存储自检**（P3）：诊断卡新增"索引"块——各源覆盖率（已索引/
    可索引）、体积、最近构建、失败原因；站点数据总量与最近清理时间；
    异常给"重建索引"入口。

### 贯穿⑤ 可靠性

- 索引构建：分片原子落盘 + 中断续建（每片完成即提交进度），
  1 万条历史构建的后台耗时/内存预算实测并记录；构建期间检索可用（读旧片）。
- harness（Foundation-only）：语种路由判定、条目切分/去重、向量 top-k 与
  相关度阈值、复习档位推进、聚类器确定性（同输入同输出）。
- E2E：灌 200 条假历史 → 语义命中断言；多标签摘要用本地三页 fixture
  （复用 reading-list 摘要 fixture 形态）；Spotlight 用 `CSSearchableIndex`
  查询回读；Services 用 `pbs` 手动验（脚本无法注入系统菜单）。
- i18n：新增文案三语（含繁体）；英文源空骨架（现 477 条）随批分源清理
  （不占主线，每批顺手 40–60 条）。

### 贯穿⑥ 可发现性

- 设置 → 搜索与索引 进设置搜索目录；桥新端点进端点索引；
  技能页/能力页补 `summarizeTabs` 与新工具。
- 产品页特性行发版时补（手工活，发版提醒）。

### 明确不在本版

- 翻译引擎可插拔（TranslationSession 独立 init 未开放，等系统）。
- PDF 大纲编辑（PDFKit 写入不保真，0.8.17 spike 证伪）。
- 下载限速 / passkey / 应用内更新差量化（既有口径不变）。
- 摘录库不做编辑器；剪贴板不做图片/文件内容预览；xlsx 公式不重算。
- 语义索引不覆盖页面实时正文（只索引已沉淀内容与历史正文，避免全站抓取）。

### 批次

- **第一批**：1 + 5（索引内核 + 管理面）+ 语种 spike + harness。
- **第二批**：2 + 3 + 4（检索 UI 三件）。
- **第三批**：6 + 7 + 8（跨标签上下文三件）。
- **第四批**：11 + 12 + 13 + 14 + 15（系统存在感五件）。
- **第五批（收口）**：9 + 10 + 16 + 17 + 18 + 19 + 20 + 贯穿对账。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.23 规划稿（2026-10-30）—— 模式与人机分工：Agent 大升级

> 四主题骨架，20 项。核心 = **三种使用模式**（Agent 专注 / 纯浏览器 / 混合），
> 解决"Agent 干活时用户没法好好浏览、用户浏览时 Agent 又不敢动"的结构性冲突。
> 本版主菜是模式与工作区，其余为常规补齐。
>
> 版本号 **v0.8.23**。只规划，过目后才开发。

### 存量盘点（2026-10-30 核实）

- **Agent 独立窗口：有，但只是浮动 NSPanel**（`AgentFloatingPanel` 承载
  `AgentWindowRoot`：对话 + 任务/技能/记忆/统计/轨迹/能力/体检），没有浏览器
  内容；主 Scene 只有 main / settings / onboarding / webapp。
- **每窗口会话与工具面：有**。`AgentScheduler.liveSessions`、`WindowToolSurface`
  按 `tabManager` 绑定（ContentView:402），每个窗口的 Agent 各管各的标签。
- **容器（cookie 隔离）：有**。`TabContainer`（Firefox 式多账号容器），
  桥 `GET /containers`。
- **使用模式（Agent / 浏览器 / 混合）：无**。`AgentMode`（standard/research/
  writing）是"工具子集 + 模式提示词"，不是界面模式——两者别混。
- **通知分级（routine/urgent）、审批卡、handoff v2（回合移交）、
  crew `windowMode`（分发到其他窗口会话）：均有。**
- **拖放**：文件已支持任意页面开新标签（0.8.22 已修）；**URL/文本拖入页面、
  拖文件到标签栏**：无。

### 三种模式（定稿定义）

| | 主界面 | 浏览器 | Agent 操作对象 | 打扰规则 |
|---|---|---|---|---|
| **Agent 专注** | Agent 工作台窗口（对话 + 任务/审批/产物） | 专属浏览窗口**后台隐藏**，必要才 Peek | 专属浏览窗口 | 不抢焦点；需要人时 Peek + 横幅 |
| **纯浏览器** | 现状（标签栏 + 页面 + 侧栏 Agent） | 用户窗口 | 用户当前窗口（现状） | 现状 |
| **混合** | 用户窗口 + Agent 工作台（可平铺） | 两个窗口：用户的 / Agent 的（独立容器） | 默认 Agent 窗口；动用户窗口需显式 + 审批 | 互不抢焦点、互不切标签 |

### 混合模式：为什么选"双窗口 + 独立容器"（方案 A）

- **方案 A（推荐，本版做）**：两个浏览器窗口——用户的窗口保持现状；Agent 的
  窗口有独立 `TabManager`（已支持）、专属 `TabContainer`（cookie 隔离）、
  自己的聊天侧栏/工作台。焦点、键盘、滚动、标签天然隔离，复用现有窗口级
  会话与工具面，不需要重构标签栏。
- **方案 B（不做）**：同一窗口两套标签集/第二套标签栏——共享焦点与键盘，
  最容易"互踩"；还要动标签栏与 TabManager 的核心结构。
- **方案 C（不做默认）**：应用内分屏（一边用户页、一边 Agent 页）——共享同一
  标签栏，独立性差；HSplitView + webview 历史上还有 resize 闪烁的坑。用户想
  并排时手动平铺两个窗口即可。
- **数据边界**：Agent 窗口默认用**专属容器**（同一档案、独立 cookie），可选
  "用独立档案"做彻底隔离；书签/历史/记忆/技能仍是同一份（同一个 Agent）。
- **绝不 reparent webview**：Peek 只把 Agent 已有的浏览窗口前置/收起，不在窗口
  之间搬 WKWebView（历史教训：全屏 reparent 后 SwiftUI 覆盖 frame）。

### 一、模式与工作台（8 项）

1. **使用模式模型与切换**（P0，旗舰）：`AppUsageMode`（agent / browser /
   hybrid）持久化；设置页新区块 + 菜单 + `⌃⌘1/2/3`；桥 `GET/POST /app/mode`；
   MCP `getAppMode/setAppMode`。切换**不丢**对话、标签、在跑回合。
2. **Agent 工作台窗口**（P0）：把浮动面板升级为**单实例真窗口**（对话为主 +
   目的地侧栏 + 审批/任务/产物），模式 1/3 使用；模式 2 仍用浮动面板/侧栏。
3. **Agent 专属浏览窗口**（P0）：模式 1/3 自动创建/恢复（独立会话 key +
   专属容器）；标签集合独立持久化（含被挂起标签的恢复）；标题标识
   "Agent 工作区"；永不与用户窗口合并。
4. **Peek 按需显示**（P0）：三个触发——用户点迷你条 / Agent 请求人工
   （登录、验证码、必须看一眼）/ 审批需要现场；前置 Agent 浏览窗口 + 顶部
   横幅（原因 + "完成，收回"），完成后收起并把焦点还给工作台；**回合不中断**。
5. **工具目标规则**（P0）：模式 3 默认作用于 Agent 窗口；要动用户窗口必须显式
   `window:"user"` 且危险动作走审批；模式 1 全部在后台 Agent 窗口；模式 2 现状。
   系统提示词注入 `<usage_mode>` 段（当前模式/可操作窗口/打扰规则）。
6. **用户活动保护**（P1）：Agent 操作不抢焦点、不切用户标签、不覆盖用户滚动；
   审计 Agent 工具路径里所有 `NSApp.activate` / `makeKeyAndOrderFront`
   （后台执行一律去掉或改成"仅通知 + Peek"）。
7. **迷你浏览条**（P1）：Agent 工作台顶部一条——当前在看哪页、开了几个标签、
   最近动作；点开 Peek。不展示用户窗口的标签（除非 Peek 用户窗口）。
8. **模式迁移与恢复**（P1）：切换模式时在跑回合/排队消息/待批审批的落点；
   重启按模式恢复（Agent 窗口缺席时自动补建，**不把用户窗口顶成 Agent 窗口**）。

### 二、人机交接（4 项）

9. **接管请求卡**（P1）：Agent 说"需要你操作"（登录/验证码/确认现场）——卡片
   带页面标题与原因，一键交接并 Peek；办完"交还 Agent"。
10. **接管锁**（P1）：用户接管期间该窗口 Agent 操作暂停（互斥）；归还时对比
    页面状态（URL/表单是否变化）并如实告知 Agent。
11. **通知与模式**（P2）：Agent 模式下 routine 合并成摘要、urgent 直推；混合
    模式下菜单栏/工具栏徽标提示"Agent 窗口有事"（不弹窗抢焦点）。
12. **审批卡的现场上下文**（P2）：审批卡附"看现场"（Peek 目标页 + 高亮相关
    元素），允许/拒绝后自动收起。

### 三、常规浏览器（4 项）

13. **拖 URL/文本进页面**（P2）：Safari 行为——拖链接开该链接、拖文本按默认
    引擎搜索；落在可编辑输入框时插入文本。与 0.8.22 的文件拖放共用"落点判定"
    思路（页面接得住就交还页面）。
14. **拖文件到标签栏/工具栏**（P3）：直接开新标签（与页面拖放同路由）。
15. **模式徽标与切换入口**（P2）：工具栏/菜单栏显示当前模式与"Agent 正在
    操作"指示；点击即切。
16. **首次切换引导**（P3）：一屏讲清三种模式的界面与打扰边界，只出现一次，
    可在设置里重看。

### 四、贯穿：可靠性与可发现性（4 项）

17. **模式 E2E**（P1，桥可跑）：切换三模式 → 断言窗口数量/角色、标签归属
    （Agent 操作不落进用户窗口）、会话存活、Peek 前后 key window；不依赖真实
    鼠标，CI 可跑。
18. **焦点与打扰回归探针**（P1）：后台 Agent 操作时 keyWindow 不变；静态扫描
    Agent 工具路径里的激活调用 + 运行时日志告警。
19. **统一窗口角色解析**（P2）：crew `windowMode` / handoff / Remote / MCP 在
    三种模式下的目标解析统一走"窗口角色"（user / agent），不再各自猜
    `activeTabManager`。
20. **文档与可发现性**（P3）：`docs/USAGE-MODES.md`（三模式 + 边界 + 快捷键）、
    设置搜索目录、产品页特性行（发版手工）。

### 明确不在本版

- 不做同窗口双标签集/第二套标签栏（方案 B）；不做应用内任意分屏（方案 C）。
- 不改 `AgentMode`（standard/research/writing）语义——两套"模式"并存但分层。
- 不引入云端/多机模式（Remote 维持现状）。
- passkey / 翻译引擎可插拔 / PDF 大纲编辑 / 站点数据定时清理等既有撤项不变。

### 风险与取舍

- **窗口角色要落盘**：角色必须写进会话索引（重启、崩溃恢复、强杀后都成立），
  不能只存在内存——否则重启会把 Agent 窗口恢复成用户窗口。
- **Peek 不搬 view**：只前置/收起窗口；跨窗口搬 webview 必出帧问题。
- **切换模式时的在跑回合**：默认"让它跑完，输出去目标会话"，不静默取消；
  取消只在用户显式选择时发生。
- **焦点保护是硬约束**：任何 Agent 后台路径不得激活应用/抢 key（除 Peek 与
  用户显式操作）。

### 批次

- **第一批**：1+2+3（模式模型 + 工作台 + 专属浏览窗口）+ 窗口角色落盘。
- **第二批**：4+5+6（Peek + 工具目标规则 + 活动保护）+ 17 初版。
- **第三批**：7+8+9+10（迷你条/迁移/接管请求/接管锁）。
- **第四批（收口）**：11–16 + 18–20 + 贯穿对账。
- 每批独立提交；P0 全绿且你过目后才发版。

### v0.8.23 设计补强（2026-10-30 调研后，覆盖上文对应条目）

调研含：本仓库窗口/会话/容器/焦点机制实证 + 业界三种隔离思路对照。完整设计见
`docs/USAGE-MODES-DESIGN.md`。以下是**对上面 20 项的修正与新增**，冲突时以本节为准。

**架构修正（条目 2/3/4）**

- **模式一改为"单窗工作台 + 可折叠内嵌浏览面板"**，不再"工作台 + 隐藏浏览窗口"。
  理由：SwiftUI 无法静默创建窗口（openWindow 必前置，orderOut 会闪且抢一次 key）；
  同窗内嵌面板零焦点问题，且离屏 webview 已有先例（URLReader 用窗口外 WKWebView）。
- **Peek 在模式一 = 面板就地展开**（焦点不变）；**模式三 = 非激活浮层 + 徽标**
  （点击才激活）。避免"为了看一眼把焦点从用户手里抢走"。
- **工作台窗口**承载：对话 + 目的地侧栏 + 迷你浏览条 + 浏览面板（紧凑标签条/
  地址栏/WebView）。复用 `AgentPanel` 与 `AgentWindowRoot` 的既有内容。
- **混合模式**不变：用户窗口 + Agent 完整浏览器窗口，Agent 窗口默认用专用
  容器（`ContainerStore.addContainer`）。提供菜单"并排两个窗口"（只调 frame）。

**新增条目（21–24）**

21. **窗口角色注册表 + 收养过滤**（P0）：`WindowRoleRegistry`（DiskStore
    `window-roles`，sessionKey → role/containerID/createdAt）；`mostRecentSessionKey`
    与 `crashRestoreSessionKeys` 必须跳过 agent 角色（否则 Agent 会话被首窗收养）。
    理由：`session-index` 只是 `[String]`，且**多窗口仅在崩溃路径补开**——干净重启
    的模式恢复要自己补开。
22. **登录态策略**（P1，设置项）：Agent 浏览默认"独立容器"（隔离优先）；可切
    "沿用当前档案登录态"（便利优先，审批链兜底）。不做按站点混合。
23. **并排窗口动作**（P2）：菜单/桥一键把用户窗口与 Agent 窗口平铺左右（仅
    `setFrame`，不做应用内分屏）。
24. **迷你浏览条快照**（P2）：定时 `takeSnapshot` 缩略图（非 live reparent）。

**焦点违规清单（并入条目 6/18）**

- 必修：`newWindow` 工具无条件 `NSApp.activate` + 强制 key（模式一应静默创建，
  模式三由 Agent 窗口自带）。
- 保留（用户动作）：菜单栏快速入口、浮动面板、跨窗会话指示器。
- 新增诊断端点 `GET /diag/windows`（role/key/title/frame）供 E2E 断言"焦点不变"。

**Spike 闸门（S1–S4，P0；不过则降级，见设计稿 §14）**

- S1 折叠（移出层级）后 webview 仍可 load/取文/执行 JS；记录定时器节流表现。
- S2 面板反复展开/收起 50 次 + 全屏视频，无 0×0/NaN/崩溃、webview 不重建。
- S3 混合模式静默补开 Agent 窗口不改 key window；不行则退回"用户点一次打开"。
- S4 角色恢复在干净重启/崩溃重启/强杀三路径下都成立。

**验收补充（并入条目 17）**

- 混合模式 `POST /navigate` 只动 Agent 窗口；用户窗口 selected/url 与 key 均不变。
- 专注模式折叠时 `getPageText/readTabs` 可用；`POST /peek` 展开/收起后 key 不变。
- 接管锁期间同窗口写操作返回 `Error: surface is being used by the user`。
- 混合模式重启后 Agent 窗口按角色恢复、不被收养成用户窗口。

**批次调整**

- **第零批（闸门）**：S1–S4 spike + `GET /diag/windows`。
- 其余批次不变；21 并入第一批，22/23/24 并入第四批。

**设计补强 2（竞品/同类实现对照后，追加条目 25–28）**

可验证依据：开源 agent 浏览器框架的隔离模型文档（持久档案 / 隔离会话 / 扩展
接管；持久档案单实例约束；storage-state 仅 cookie+localStorage 可迁移）。AI
浏览器官方帮助页本次网络不可达，只作常识归纳、不进设计依据。

25. **临时（内存）Agent 会话**（P1）：`WKWebsiteDataStore.nonPersistent()` 承载
    一次性/敏感任务，结束即清；桥 `POST /agent/session {kind:"ephemeral"}`。
26. **并行任务隔离策略**（P1）：持久容器是**单写者**——crew worker 与并行子任务
    各自独立（临时会话或独立容器），禁止共用 Agent 容器；`crewDispatch` 增加
    `isolation: persistent|ephemeral`（默认 ephemeral for windowMode? 见实现时定）。
27. **登录态快照（仅 cookies）**（P2）：把当前档案 cookies 拷进临时会话，解决
    "隔离但不想重登"的折中；UI 明确写"localStorage/IndexedDB 不迁移，部分站点
    仍需重登"。
28. **审批卡元素可读描述**（P2）：点击/输入类审批卡附元素名/角色/附近文字
    （现在只有选择器），降低"盲批"风险；与 12（看现场）配套。

## v0.8.24 规划稿（2026-10-30）—— 模式收口与隔离深化

> 四主题骨架，20 项。v0.8.23 把三种模式的主体做出来了，但有几处"能用但
> 不完整"的地方（混合模式 Peek 没有呈现、专注面板不能手动导航、crew 没有
> 隔离、通知不感知模式）。本版 = **把模式做完整 + 把隔离做扎实**。
>
> 版本号 **v0.8.24**。只规划，过目后才开发。

### 存量盘点（2026-10-30 核实）

- **混合模式 Peek 无呈现**：`PeekCenter.present()` 只在 agentFocus 锁面板，
  其他模式只置状态；用户收到的只有一条通知，没有"看一眼"的浮层/徽标。
  （真实缺口，P0）
- **专注面板不能手动导航**：`AgentWorkspaceView` 只有标签条 + WebView，没有
  地址栏/前进后退/刷新/关闭；Peek 接管时用户没法办事。（真实缺口，P0）
- **Agent 窗口没有身份标识**：标题为空、无角色徽章；Mission Control 里两窗难分。
- **crew 无隔离参数**：`crewDispatch` 没有 `isolation`；worker 共用同一档案。
- **通知策略不感知模式**：`NotificationPolicy` 只有 routine/urgent/免打扰，
  没有"Agent 模式下合并 routine"。
- **角色化解析未统一**：crew/handoff/Remote/桥仍各自用 `activeTabManager` 猜。
- **consent/迁移提示缺**：切模式时对在跑回合/排队消息/待批审批没有提示。
- 已有可复用件：`tabPreviewPanel` 的 `.nonactivatingPanel` 先例；
  `WKWebsiteDataStore.nonPersistent()`（无痕已在用）；`/diag/windows`。

### 一、模式收口（8 项）

1. **混合模式 Peek 浮层**（P0，旗舰）：非激活 `NSPanel`
   （`.nonactivatingPanel` + `.canJoinAllSpaces`）+ 定时 `takeSnapshot` 缩略图
   （**非 live reparent**）+ 原因 + "去处理"；点击才激活 Agent 窗口；完成后
   自动收起并写回备注。`/diag/windows` 与 `/peek` 暴露 visible/locked。
2. **专注面板升级为可用浏览器**（P0）：地址栏（URL/搜索，复用 URLResolution）、
   前进/后退/刷新/停止、新建/关闭标签、下载按钮；Peek 接管时用户能完成
   登录/验证码/确认。面板标签的加载状态/标题实时反映到迷你条。
3. **Agent 窗口身份**（P1）：标题"Agent 工作区"、角色徽章/细色条、最小尺寸；
   Mission Control 可辨；关窗后保留角色，按需补开（只在用户在场时）。
4. **启动与关窗语义**（P1）：启动严格按模式恢复（agentFocus 只开工作台；
   hybrid 恢复两窗；browser 现状）；关掉工作台且 agentFocus → 降级 browser
   并提示；关掉 Agent 窗不改角色，hybrid 下需要时补开（用户在场才补）。
5. **通知 × 模式**（P1）：agentFocus 下 routine 合并成摘要、urgent 直推；
   hybrid 下 Agent 窗口任务用菜单栏/工具栏徽标，不弹窗；免打扰仍优先。
6. **角色化统一**（P1）：`WindowTargetResolver`（user/agent/agentPane）统一
   crew `windowMode`、handoff、Remote、桥端点的目标解析；找不到目标时明确
   报错，不再落到"活动窗口"。
7. **焦点回归探针进 CI**（P1）：`tests/release-smoke.py` 增模式矩阵——
   后台 Agent 操作前后 key 不变；切模式后角色/容器正确；Peek 前后 locked 正确。
8. **模式对比与迁移提示**（P2）：设置页"模式对比"表（界面/隔离/登录态/
   打扰规则）；切换时若在跑回合/有排队消息/待批审批 → 明确提示落点。

### 二、隔离与登录（4 项）

9. **临时（内存）Agent 会话**（P1）：`WKWebsiteDataStore.nonPersistent()` 承载
   一次性/不可信任务，结束即清；桥/MCP `POST /agent/session {kind:"ephemeral"}`。
10. **crew 并行隔离**（P1）：`crewDispatch` 增 `isolation: persistent|ephemeral`
    （默认 ephemeral）；持久容器**单写者**断言（第二个会话尝试同一容器 → 明确
    报错）；worker 的结果回执注明隔离级别。
11. **登录态快照（仅 cookies）**（P2）：把当前档案 cookies 拷进临时会话；
    UI 明示"localStorage/IndexedDB 不迁移，部分站点仍需重登"。
12. **共享登录态的安全提示**（P2）：选择"沿用当前登录态"时二次确认 +
    常驻提示（Agent 能看到你的登录态）；切换回隔离容器时清理提示。

### 三、常规（5 项）

13. **拖文件到标签栏/工具栏**（P2）：与页面拖放同路由（开新标签/多文件），
    不干扰标签重排（按 pasteboard 类型分流）。
14. **工具栏模式徽章 + Agent 活动指示**（P2）：显示当前模式、哪个窗口正被
    Agent 操作、一键切换；browser 模式下不占额外空间（仅图标 + tooltip）。
15. **迷你条缩略图**（P2）：定时 `takeSnapshot`（非 reparent），折叠时显示
    Agent 当前页缩略图；展开后隐藏（省 CPU）。
16. **Agent 窗口的面板一致性**（P2）：Agent 窗口里打开的 DevTools/分屏/侧栏
    必须作用于该窗口的 manager（现有 WindowToolSurface 已按窗口，补 UI 标识
    与"不会动用户窗口"的说明）。
17. **并排窗口动作**（P3）：菜单一键平铺用户窗与 Agent 窗（仅 `setFrame`，
    不做应用内分屏）。

### 四、贯穿（3 项）

18. **模式 E2E 矩阵**（P1）：Peek 请求/呈现/完成（桥 + snapshot）；临时会话
    隔离（两个会话互不可见 cookie）；crew ephemeral（结果回执带隔离级别）；
    关工作台降级；关 Agent 窗后补开。
19. **文档与可发现性**（P3）：`docs/USAGE-MODES.md` 定稿（三模式速查 + 登录态
    四策略 + 常见问题）；设置搜索目录补条目；产品页特性行（发版手工）。
20. **可靠性取值**（P2）：强杀/崩溃下角色恢复实测（S4 崩溃路径补测）；补开
    Agent 窗口失败（无窗口/后台）时的降级提示与重试；面板折叠 8 小时长跑无泄漏。

### 明确不在本版

- 同窗口双标签集/第二套标签栏；应用内任意分屏（用户可手动平铺）。
- 云/VM 隔离；按站点混合登录态；改 `AgentMode` 语义。
- passkey / 翻译引擎可插拔 / PDF 大纲编辑 / 站点数据定时清理等既有撤项。

### 批次

- **第一批**：1+2+3（Peek 浮层 + 面板升级 + 窗口身份）。
- **第二批**：4+5+6+7（启动/关窗、通知×模式、角色统一、探针进 CI）。
- **第三批**：9+10+11+12（临时会话 + crew 隔离 + cookies 快照 + 安全提示）。
- **第四批（收口）**：8+13–20 + 贯穿对账。
- 每批独立提交；P0 全绿且你过目后才发版。

## v0.8.25 候选清单（2026-10-30 竞品做法对照后）

> 详细对照与取舍见 `docs/AGENT-BROWSER-LANDSCAPE.md`。以下 12 项按优先级排列，
> 与常规四主题合并后成为 v0.8.25 规划稿；先列候选，待过目后再定版。

1. 动作后自动核验（副作用动作前后快照对比，verified/unchanged/diverged 进轨迹）P0
2. 按标签的接管锁（用户只看某页时 Agent 仍可动同窗其他标签）P0
3. Agent 登录态引导（首次遇登录页：导入 cookies / 在此登录一次）P0
4. 观测缓存 observe-once-act-many（一轮复用页面观测与元素引用）P1
5. worker 级隔离（crew 每 worker 独立临时会话，回执标注）P1
6. 专注面板会话续跑（选中页 + 滚动位置随重启恢复）P1
7. 接管回放摘要（去敏的点击/输入/跳转，交还时告知 Agent）P1
8. Peek 浮层快捷动作（允许/拒绝/重试）P1
9. 站点级 Agent 偏好（允许自动操作/隔离容器/需确认，并入站点权限面）P2
10. 轨迹页失败步骤一键重跑 P2
11. 隔离默认值首启引导（询问后写默认）P2
12. 观测节流（不可见时缩略图/快照降频）P2

## v0.8.27 规划稿（2026-10-31，待过目）—— desire:// 内置页面体系 + 工具集合再扩充

> 三条线：① desire:// 从"只有 tools"扩成**内置页面体系**（发挥想象的主战场）；
> ② 工具集合第二批 +15（凑 58 项）；③ 常规迭代（Agent 接入工具箱核心、可发现性）。
> 规划前已核实：地址栏无 desire:// 建议、新标签页无工具箱入口、Agent 无 hash/random
> 类工具、Settings 的 11 个 Section 全是 String rawValue（可直接深链）。

**一、desire:// 内置页面体系（旗舰，10 项）**

1. **Router 升级**：`InternalPages.parse` 从"只认 tools"扩成内置 host 白名单——
   `tools / newtab / settings / history / bookmarks / downloads / agent /
   whiteboard / whatsnew / about / search / passwords / containers / plugins /
   sync / stats / doctor / shortcuts`；`desire://<page>` 与
   `desire://<page>/<param>?query` 两级；未知 host 落**兜底页**（列出全部内置页可点击）。
2. **两类页面**：标签内渲染页（tools/about…）与**面板唤起页**
   （settings/downloads/agent/whiteboard…——深链只负责打开对应面板，不抢标签）。
3. **desire://settings/<section>**：直达设置分区（复用
   `SettingsSectionNavigator`；11 个 Section 都是 String rawValue，天然支持）。
4. **desire://search?q=…**：集中搜索预填并打开（复用 RelatedSearchCenter 通道）。
5. **desire://agent/new、desire://agent/<conversationId>**：Agent 新会话 / 装载指定会话。
6. **desire://whiteboard?text=…**：快速投递——划词/外部文本一键进白板笔记块。
7. **desire://whatsnew、desire://about**：更新说明弹层；about 做成标签内页
   （版本/构建/桥地址/工具数/系统信息摘要）。
8. **desire://newtab** 转正：现在只有 agent 工具层特殊判断，Router 收编。
9. **可发现性**：新标签页加"工具箱"快捷卡；地址栏输入 tools/工具箱 出
   `desire://tools` 建议；命令面板与 Help 菜单收录常用内置页。
10. **桥同步**：`/open-url` 放行全部内置 host；`/state` 的 toolsPage 字段泛化成
    internalPage；`/diag/pages` 列出全部内置页与深链（文档用）。

**二、工具集合第二批（+15 → 58 项，全部端上）**

11. **roman** 罗马数字 ↔ 阿拉伯数字（1–3999）。
12. **a1** Excel 列号 ↔ 序号（A1→1，ZZ→702；顺带行列互换）。
13. **crc32** CRC32 校验（文本/文件）。
14. **sha3** SHA3-256/512（CryptoKit 现成）。
15. **base58** Base58 编解码（Bitcoin 字母表）。
16. **regexreplace** 正则替换（模式 + 替换模板 + 实时预览，复用 RegexToolCore）。
17. **markdown** Markdown → HTML（标题/列表/粗斜体/代码/链接，可复制 HTML）。
18. **ascii** ASCII 码表查询（字符 ↔ 码位，含控制字符说明）。
19. **lorem** 占位文本生成（段落/句子，中英两版）。
20. **httpheaders** 常见 HTTP 请求/响应头速查（静态表 + 搜索）。
21. **fileinfo** 文件信息（大小/类型/创建修改时间/图片 EXIF 摘要）。
22. **discount** 折扣计算（原价×折数，叠加满减可先不做）。
23. **billsplit** AA 分账（总额 + 人数 + 小费比例 → 每人应付）。
24. **barcode** Code128 条码生成（纯逻辑编码 + 手绘条空渲染）。
25. **uuid** 升级：加 UUID v7 选项（时间有序，落库友好）。

**三、常规迭代（6 项）**

26. **Agent 工具接入工具箱核心**：新增 agent 工具 `toolbox`（action 分发：
    hash/random/roman/a1/crc32/markdown/…），纯计算不再绕 executeJS。
27. **浏览器基础**：新标签页"工具箱"入口卡（地址栏建议同 9）。
28. **融合**：工具详情页跨页跳转——结果卡上直接给相关 desire:// 链接
    （如 JSON 工具 → desire://tools/csvjson）。
29. **替人干活**：`collectDataset` 导出格式补 xlsx（复用 SpreadsheetXLSXWriter）。
30. **可靠性**：What's New 守卫已落地（0.8.26 之后每版刷亮点，AGENTS.md 有清单）。
31. **可发现性**：About 页 + /diag/pages 让所有内置页"能被找到"。

**四、贯穿**

32. i18n：新增键三语（工具名/副标题 ~120 键 + 内置页 ~60 键）。
33. 文档：docs/DEEPLINKS.md（全部 desire:// 页面与参数），docs/TOOLBOX.md 更新到 58 项。

**批次**：① Router + 兜底页 + settings/search/agent/whiteboard 深链（1/2/3/4/5/6/8/10）
→ ② 工具第二批 + uuid v7（11–25）→ ③ Agent 工具接入 + 可发现性（26/27/28/29/31）
→ ④ about/whatsnew 页 + i18n/文档（7/32/33）。

## v0.8.26 办公增强 + 内置工具集合（2026-10-30，开发完成待发）

> 目标：把"办公文件在浏览器里能看、能转、能出活"补齐；用户点名 JSON 格式化/美化。

**JSON 工作台**
1. ✅ `JSONFormatterCore`：校验（行列）/美化/压缩/键排序/JSONL/表格化（数组对象→表头并集）/CSV 转义，纯逻辑进 harness。
2. ✅ `JSONViewerView`：.json/.jsonl/.ndjson/.geojson 直开——语法着色、格式化/压缩/键排序/缩进 2·4、查找定位、复制、保存（先写 .bak）、导出 CSV / Excel。
3. ✅ 浏览器路由：拖入/地址栏/最近文件都识别 JSON 家族。
4. ✅ Agent `formatJSON`（inline/path → format/minify/sort/validate/toCSV，可选写文件）。
5. ✅ 桥 `POST /json/format`、`POST /json/validate`。

**演示文稿（PPTX）**
6. ✅ `PresentationReaderCore`：DrawingML 幻灯片 XML → 标题/要点（层级）/备注，Markdown/HTML 渲染，纯逻辑进 harness。
7. ✅ `PresentationReader`：系统 unzip 解包、按 `presentation.xml` sldId 顺序、slide rels 找备注页。
8. ✅ `PresentationViewerView`：幻灯片卡 + 备注开关 + 复制 Markdown + 导出 Markdown/PDF。
9. ✅ 路由 .pptx（.ppt 给"另存为 pptx"提示）。
10. ✅ Agent `readPresentation`（只读工具）。
11. ✅ `convertDocument` 支持 pptx → md/txt/html/docx/rtf/pdf。

**表格 / 图片 / 压缩包**
12. ✅ `convertDocument` 支持 JSON/JSONL → md/txt/csv/xlsx；最近文件"转换为…"菜单同步。
13. ✅ Agent `convertImage`：png/jpeg/heic/tiff 格式转换 + 长边缩放（不放大，同名输出加 -converted）。
14. ✅ 图片编辑器：补上此前点了没反应的"Resize…"（历史栈可撤销）、导出 TIFF。
15. ✅ 压缩包查看器：多选条目 + "解压所选"（`ArchiveKit.extract(entries:)`）。
16. ✅ i18n：33 个新键三语；harness + 桥探针收口。

**内置工具集合（desire://tools，同日两批）**
17. ✅ 纯逻辑：`ToolboxCore`（时间戳、进制、文本、Base64/URL、HTML 实体、Unicode 转义、Hex、颜色、密码）、`FinanceCalcCore`（房贷/存款/百分比/BMI）、`UnitConvertCore`（长度/重量/温度/面积/体积/速度/数据/时间）、`ExpressionParser`（函数与常量）、`DateCalcCore`、`RegexToolCore`、`ToolsCrypto`——全部进 harness。
18. ✅ 页面重构：`ToolboxCatalog` 注册表（分类/图标/关键词）+ 23 个工具、收藏与最近使用（`ToolboxUsageStore`）、搜索、分类分组侧栏、首页卡片网格、详情页图标头 + 收藏星标。
19. ✅ 新增 11 个工具：房贷计算器（等额本息/等额本金 + 还款计划表）、存款计算器（复利/单利 + 定投）、百分比、科学计算器、BMI、日期计算器（天数/工作日/加减）、单位换算、HTML 实体、Unicode 转义、Hex 编解码、正则测试；JSON 工具补"转 CSV"。
20. ✅ `desire://tools[/<tool>]` 路由：地址栏、桥 `/navigate` `/new-tab`、`/state` 的 `toolsPage`/`tool` 字段、复制标签、goBack 关闭；会话保存退化为空白新标签；菜单 Tools ▸ Utility Toolbox；深链直达（如 `desire://tools/mortgage`）。
21. ✅ 工具扩充第二批（43 项）：文本 diff、XML/SQL 美化、摩斯、Data URI、全角/半角、CSV↔JSON、URL 解析、IP/CIDR、HTTP 状态码、MIME、UA、Cron、AES-GCM、HMAC、文件摘要、随机生成、身份证/Luhn 校验、图片转换；悬浮球能力新增「工具箱」。
22. ✅ 新增纯逻辑与断言：`DiffCore` / `XMLCore` / `SQLToolCore` / `MorseCore` / `DataURICore` / `CSVJSONCore` / `URLParseCore` / `NetworkToolsCore` / `CronCore` / `ValidationToolsCore` / `AESCrypto`；harness 2184/0。

### v0.8.25 规划稿（扩充版，2026-10-30）—— 基础框架补齐 + Agent 可靠性

> ✅ 全部 20 项已交付（2026-10-30，v0.8.25）。

> 前一版候选只覆盖了模式收口与 Agent 可靠性，浏览器/融合/替人干活的基础面没排进来。
> 本稿按四主题补成 20 项，已随 v0.8.25 全部交付。

**一、浏览器基础（5 项）**

1. ✅**站点数据管理 2.0**（P1）：按站点 × 类型（cookies / 缓存 / localStorage / IndexedDB）
   查看与清除（`WKWebsiteDataRecord` + `removeData(ofTypes:for:)`）——替代此前"按保留天数
   清理"的撤项方案（WebKit 记录级删除不带时间，按站点点名是可行形态）；设置页现有
   站点数据区块升级，桥加 `POST /site-data/remove`。
2. ✅**历史洞察**（P2）：站点访问排行、时段分布、搜索词统计（全部从本地历史派生，面板 +
   桥端点同源；不做云）。
3. ✅**下载面板搜索与过滤**（P2）：按文件名/站点搜索、按类型与状态过滤、失败原因列
   （现有队列/批量管理不动）。
4. ✅**阅读列表分组与标签**（P2）：与摘录标签同构（tags + 过滤 chip），同步载荷加字段
   （旧数据兼容）；Offline 缓存状态在分组视图里保留。
5. ✅**书签多选移动与批量标签编辑**（P3）：多选后移动到文件夹 / 批量加删标签（现有批量
   删除不动）。

**二、Agent 基础（6 项）**

6. ✅ **动作后自动核验**（P0，已交付）：副作用动作前后指纹对比，`[verify]` 进工具结果。
7. ✅ **按标签的接管锁**（P0，已交付）：Peek 只锁用户正在处理的那一页。
8. ✅ **Agent 登录态引导**（P0，已交付）：登录表单检测 + `requestUserHelp` / `/cookies/seed` 指引。
9. ✅**观测缓存 observe-once-act-many**（P1）：一轮工具序列复用同一份页面观测与元素引用，
   导航/DOM 大变更时失效；减少往返与上下文重复。
10. ✅**工具级检查点续跑**（P1）：回合中途崩溃后从**下一个工具**继续（现有回合级
    `turnActive` resume 的细化）；桥 `/agent/resume` 扩展。
11. ✅**失败步骤一键重跑**（P2）：轨迹页对失败步骤"只重跑这一步"（沿用参数），成功后继续。

**三、融合（4 项）**

12. ✅ **接管回放摘要**（P1，已交付）：Peek 期间点击/输入字段名/跳转，去敏后交还。
13. ✅**Peek 快捷动作**（P1）：浮层直接给"允许 / 拒绝 / 重试"，少一次窗口切换。
14. ✅**选中文字 → 语义检索**（P2）：划词卡与右键菜单加"找相关内容"，复用 SemanticIndex
    跨历史/摘录/高亮（语义检索已有，补入口）。
15. ✅**摘录 ↔ 白板双向回链**（P2）：引用角标已有，补"这条摘录被哪些白板/会话引用"的反查。

**四、替人干活（3 项）**

16. ✅**worker 级隔离**（P1）：`crewDispatch` 每 worker 独立临时会话（`isolation=worker-ephemeral`），
    与整组隔离并存；回执标注隔离级别；持久容器单写者断言。
17. ✅**站点级 Agent 偏好**（P2）：按 host 记录"允许自动操作 / 始终隔离容器 / 需要确认"，
    并入现有站点权限面。
18. ✅**隔离默认值首启引导**（P3）：首次进入专注/混合时询问"隔离 or 沿用登录态"，按选择写默认。

**五、贯穿（2 项）**

19. ✅**可访问性审计**（P2）：工具栏/面板/工作台补 VoiceOver 标签与键盘焦点顺序；菜单命令
    覆盖检查（纯本地，无 API 依赖）。
20. ✅**i18n 空骨架清理**（P3）：477 条英文源空骨架分批补三语（每批 40–60 条，不占主线）。

**批次**：① 6/7/8/12（已交付）→ ② 1+9+10（站点数据/观测缓存/检查点）→ ③ 13+14+16+17
（Peek 快捷/语义入口/worker 隔离/站点偏好）→ ④ 2+3+4+5+11+15+18+19+20（收口）。

---

## v0.8.27 追加批：媒体编辑能力（2026-10-31，已落地）

> 用户追加："支持基础的剪辑功能 视频 音频 剪辑拼接 图片的编辑（简易ps）"。
> 盘点后发现图片编辑器 v0.8.12 已有裁剪/标注/OCR/调色/历史栈——图片侧只补缺口，
> 视频/音频是全新能力。并入未发布的 v0.8.27。

**已落地（8 项）**

1. ✅ **视频剪辑工具**（toolbox `videoEditor`）：入/出点剪切（快速=流复制吸关键帧 /
   精确=重编码逐帧）+ 多段拼接（可排序）；AVPlayerView 预览 + 播放头一键设入出点。
2. ✅ **音频剪辑工具**（toolbox `audioEditor`）：剪切 / 拼接 / **从视频提取音轨**（统一 m4a·AAC）。
3. ✅ **双引擎路线**（MediaEditStore）：AVFoundation 优先（无外部依赖；`export(to:as:)`
   async + `states(updateInterval:)` 进度流——`progress` 属性 macOS 27 已废弃、`states()`
   须与 export 并发消费）；失败或异形容器（mkv/webm/flac…）回退 ffmpeg；同壳同编码同尺寸
   的拼接自动走 concat demuxer 流复制（秒级）。
4. ✅ **长任务模式**：任务立即登记（cap 12）、后台执行、进度可观察、可取消；产物落源目录
   （不可写退 Downloads，重名自动加序号）。
5. ✅ **媒体查看器「剪辑」入口**：剪刀按钮把当前文件经 ToolboxHandoff（token 通知式，
   覆盖"目标工具已在位"的场景）递进对应工具页。
6. ✅ **新增 `media` 分类**：两个剪辑工具 + imageConvert 移入。
7. ✅ **图片编辑器补缺**：滤镜预设 9 款（CIPhotoEffect 家族 + CIVibrance，点击烙印可撤销）
   + 曝光/色温滑杆（CITemperatureAndTint，正=暖）。
8. ✅ **深链匹配修复**：`desire://tools/<param>` 小写化导致驼峰 rawValue 匹配失败
   （excelColumn/videoEditor 全中）——改大小写不敏感匹配。

**验证**：ffmpeg 参数全链路真实样本实测（复制剪切 1.508s 吸关键帧 / 重编码精确 1.500s /
流复制拼接 8.02s / filter_complex 含音轨 8.000s / 提音轨 m4a）；harness 2257/0；
clean build 零警告；i18n 3537 键三语零骨架。

---

## 0.8.x 近期版本索引（2026-10-31 → 2026-11-01）

> 逐条交付以 CHANGELOG 为准；详细规划稿见 `docs/ROADMAP-0.8.30-PLAN.md` …
> `docs/ROADMAP-0.8.35-PLAN.md`。

| 版本 | 主题 | 一句话 | 状态 |
|---|---|---|---|
| 0.8.28 | 剪辑台专业化 | 磁吸/多选/源监视器/键盘/导出预设 + `editTimeline` | 已发布 |
| 0.8.29 | 声音与编辑历史 | 关键帧音量包络、轨道排序、撤销历史面板 | 已发布 |
| 0.8.30 | 媒体感知 | 波形、分离音轨、播放列表、媒体 Agent 工具族 | 已发布 |
| 0.8.31 | 日常回摆 | 图片反搜/编辑、Markdown 复制、多行地址栏、编辑重发 | 已发布 |
| 0.8.32 | 自动播放专项 | 广告拦截改内置插件、页面内打架脚本退役、暂停 oracle | 已发布 |
| 0.8.33 | 工具箱 2.0 | 81 工具、PDF/OCR/字幕/批量改名、Agent 调用与 ⌘K | 已发布 |
| 0.8.34 | 电子书 | EPUB/TXT/CBZ 书架、分页 3D 翻页、搜索/书签/划词、读书工具 | 已发布 |
| 0.8.35 | 读有所得 | 书内笔记闭环 + 整章朗读/划词翻译 + 网页存成书 | 已发布（575，tag dcd95c1） |
| 0.8.36 | 读得懂、听得见、找得到、带得走 | 整章双语翻译 + 逐词朗读高亮 + 全库搜索 + EPUB 导出 | 已发布（576，tag 296937f） |
| 0.8.37 | 接得上 | 电子书同步域（书架/进度/书签/统计）+ 摘录回跳 + Agent 同步工具 | 已发布（577，tag ce1285d） |
| 0.8.38 | 连成一片 | 常规四主题迭代 + Remote 2.0（书架/工具箱/工作区/通知/离线/iPad/文件）+ API 2.0（配额/ack/能力声明/可观测/账号生命周期） | 开发完成，待发 |
| 0.8.39 | 后台值守 | Agent 启动/查询/订阅后台任务（批量下载/导出/转码/命令与 CI），完成自动回报；Jobs 面板/通知/Remote 同一账本 | 已触发发版（579，run 41492672408） |
| 0.8.40 | 后台值守 2.0 | 条件 watcher（失败/进度/日志正则/心跳/文件）、队列与依赖、自动重试、进度/产物协议、Jobs 工作台、Office 批量 | 已触发发版（580，run 41682570157） |
| 0.8.41 | 图片编辑 1/3：管线与影调 | 非破坏编辑管线 + 曲线/色阶/HSL/直方图/选区/拉直/导出面板 | 已发布（581，tag v0.8.41；含迭代 2/3 全部能力） |
| 0.8.42 | 图片编辑 2/3：图层与修复 | 图层/混合模式、克隆/修复/加深减淡、套索/魔棒/蒙版、.cube LUT | 随 0.8.41 发布（581） |
| 0.8.43 | 图片编辑收官 + 阅读器 3.0 | 透视校正/拼图/几何非破坏化/快捷键/回发 Remote + 逐段朗读/翻译对照升级/全文搜索升级 + Agent 工具补齐 | 已触发发版（583，run 41942480530） |
| 0.8.42 | 编辑器打磨 + EXIF/水印 | EXIF 查看/编辑/GPS 清除、水印（文字/图片/平铺）、前后对比滑杆/取色器/裁剪预设/批量水印/快照持久化/回发手机/Agent 工具族 | 开发完成，待验收 |
| 0.8.44 | PDF 上书架 | 阅读生态收官：PDF 进书架（进度/书签/目录/统计）+ 文本层三大件（朗读/翻译/搜索）+ 批量 PDF Jobs + C7 admin CLI + 崩溃首启无窗修复 | 已触发发版（584，run 41955862279） |
| 0.8.45 | 订阅与信息流 | RSS/Atom 订阅器（解析/抓取/未读/阅读模式打开）+ 新标签页今日阅读卡 + Agent 订阅工具族 + 简报/通知并入 + feeds 第十六同步域（opt-in） | 开发完成，待验收 |
> 0.8.46–0.8.63 逐条以 CHANGELOG 为准（各自规划稿 `docs/ROADMAP-0.8.4x/5x/6x-PLAN.md`
> 不再回填本表）；0.8.64-0.8.68 五连发布（读以致用/账实相符/一路顺子/一接到底/各就各位）；
0.8.75 已发布（615，智能体驾驶舱）。0.8.76 已发布（616，做过的不重做：
`docs/ROADMAP-0.8.76-PLAN.md`；「无人值守」草案降为备选
`docs/ROADMAP-0.8.76-ALT-unattended.md`——定时任务真实使用量为 0）。
**当前规划 = `docs/ROADMAP-0.8.77-PLAN.md`「准确的批量下载」**（浏览器取地址、
引擎下分片、站点技能定正片：正片识别与杂项排除 + 按域名绑定且持续打磨的站点下载
技能 + 分片并发与中途过期续传 + 工具组合。由 0.8.76 发版当晚"内置批量下载被智能体
弃用、自写脚本"的真实使用定题）。

## v0.8.35 规划稿（2026-11-01，已发布）—— 读有所得：笔记本、朗读与网页成书

> 详情见 `docs/ROADMAP-0.8.35-PLAN.md`。0.8.34 给了阅读器身体，本版补**记忆**与
> **来路**：高亮/笔记留在书上、能导出；整章能听、选词能译；任意网页能变成书架里的
> 一本离线书。旗舰 = **书内笔记闭环** + **网页存成书**。

**十件**：①书内高亮与笔记（偏移锚点 + 正文重绘 + 侧栏 + 摘录同步）②笔记/高亮导出
Markdown（单书/全部）③整章朗读 + 自动翻页/切章 ④划词端上翻译（Translation.framework）
⑤网页存成书（阅读模式/阅读列表 → 书架，图片本地化、URL 去重、离线 HTML 书）
⑥Markdown/HTML 原生导入 + `.md/.html` 本地路由 ⑦书架收藏分组/改名/排序
⑧阅读统计（时长/页数/连续天数）⑨Agent 读书 2.0（当前书上下文、`openBook`、
`listBookHighlights`、`saveWebPageToLibrary`）⑩收口（阅读器键盘、按书排版覆盖、
i18n/WhatsNew/产品页；含已提交的 `desire://` 注册自愈 `adc45cd`）。

**批次**：批一 ①+②（记忆）→ 批二 ⑤+⑥（来路）→ 批三 ③+④+⑦+⑧（用得顺）→
批四 ⑨+⑩（Agent 与收口）。**不做**：CFI、跨设备阅读同步、DRM、CBR/FB2、固定版式
完整排版、网页→EPUB 导出、逐词朗读高亮。**发版**：用户说「发」才发。

## v0.8.36 规划稿（2026-11-02，已发布）—— 读得懂、听得见、找得到、带得走

> 详情见 `docs/ROADMAP-0.8.36-PLAN.md`。不铺新地基，只做读者的四件高频事：
> **外语书对照读、听书跟字、全库能搜、书能带走**。跨设备阅读同步继续押后
> （需要服务端白名单 + 用户部署），本版全部端上完成。

**十件**：①整章双语对照翻译（按段插入译文/目标语言/缓存）②逐词朗读高亮（JS 文本源 +
DOM 偏移、自动滚动/翻页）③全库正文搜索（书架 UI + Agent `searchLibrary`）④阅读摘要
（`readingDigest` + 统计页回顾预填 Agent）⑤网页书 → EPUB 导出（mimetype stored 首位、
round-trip）⑥FB2 导入 + 固定版式检测/降级 ⑦书架"继续阅读"大卡 + 最近笔记
⑧正文图片查看器（缩放/平移）⑨朗读声音与语速设置 ⑩收口（i18n/探针/E2E/发版）。

**批次**：批一 ①+③（读得懂/找得到）→ 批二 ②+⑧+⑨（听得见）→ 批三 ④+⑤+⑦
（带得走/顺）→ 批四 ⑥+⑩（格式与收口）。**不做**：电子书跨设备同步、CFI、DRM、
CBR/RAR、固定版式完整排版、整本一次性翻译、逐词翻译、书城书源、模型/云端翻译。
**发版**：本地 Release clean build 零警告；用户说「发」才发。

## v0.8.37 规划稿（2026-11-02，已发布）—— 接得上：跨设备阅读与同步收口

> 详情见 `docs/ROADMAP-0.8.37-PLAN.md`。0.8.34–36 的阅读能力全在本机；本版补
> **跨设备**：书架/进度/书签进同步域，笔记带书/章/偏移可回跳，统计按天/按书取 max
> 合并，Agent 能 `syncNow`/`syncStatus`。服务端只加一行 `DOMAINS`（无迁移），
> 需重启 API；未部署时只有 ebooks 域失败，其他域照常。

**十件**：①电子书同步域（book/bookmark，进度最远）②合并语义与 orphan（本机没有的书
不建幽灵条目，导入同 hash 再接上）③摘录 locator +「在书中打开」④阅读统计按天/按书
max 合并 ⑤书架/继续阅读跨设备徽标与接续 ⑥书签墓碑与同步 UI ⑦Agent `syncNow`/
`syncStatus`、`openBook` 接最远进度 ⑧同步诊断（域状态/orphan/冲突）⑨服务端白名单 +
smoke ⑩收口（i18n/测试/E2E/Release 零警告）。

**批次**：批一 ①+②+⑨（地基）→ 批二 ③+⑥（摘录与书签）→ 批三 ④+⑤+⑦（状态与 Agent）
→ 批四 ⑧+⑩（诊断与收口）。**不做**：书籍文件同步、对话同步、多档案同步
（`domain@profile` 另开版本）、实时设备 presence、PDF/CBZ 批注 locator。
**发版**：本地 Release clean build 零警告；服务端部署手工；用户说「发」才发。


## v0.8.38 开发稿（2026-11-02，开发完成待发）—— 连成一片：常规迭代 + Remote 2.0 + API 2.0

> 详情见 `docs/ROADMAP-0.8.38-PLAN.md`。0.8.33–37 新增的工具箱/电子书/媒体/办公/同步，
> Remote 和 API 都没跟上；本版三轨并行：**常规四主题迭代不能缺席** + **Remote 2.0** +
> **API 2.0**。

**常规七件**：①工作区与标签接力 ②Agent 会话分叉（旁路成本已有实现）③Agent 工具面/评估集刷新
④当前页/选区/书摘发送到手机 ⑤工具箱多步流水线+文件夹批处理 ⑥视频转码/视频→GIF
⑦Office 批量转换队列。

**Remote 八件**：阅读页/工具箱/通知升级（审批提问）/离线缓存与发件箱/iPad 横屏/
工作区标签接力/文件媒体详情/连接配对体验。

**API 九件**：sync 配额与限流、remote inbox ack/TTL/清理/指标、账号生命周期（删除/
全吊销/最后在线）、OpenAPI 补齐、DB 索引与查询审计、可观测性、admin CLI、配对安全审计、
服务端能力声明/灰度。

**批次**：批一 A1+A2+A4 → 批二 B1+B2+B6 → 批三 B3+B4+B5+B7+B8 →
批四 C1+C2+C6+C9 → 批五 A3+A5+A6+A7+C3–C5+C7+C8。**不做**：APNs、手机端 EPUB/PDF
正文、大文件传输、对话/书籍文件同步、多档案同步、API 重写、账号找回。
**发版**：macOS Release + Remote 模拟器构建零警告 + Rust 测试；用户说「发」才发。

## v0.8.39 规划稿（2026-11-02）—— 后台值守：交给它跑，跑完回来告诉你

> 详情见 `docs/ROADMAP-0.8.39-PLAN.md`。起因：发版时用户在终端盯 CI，问能不能把
> “后台监控”做进 Agent——比如批量视频下载完成、媒体导出/转码、构建/CI 命令，
> 起任务后回合立即结束，完成/失败时回来汇报。

**现状不重复造轮子**：已有 `JobStore/JobRecord` 统一账本、`ActivityCenter` 采集、
`JobsPanel` 与 `/jobs` 桥、批量下载 `finalize` 完成备注、`MediaExportStore` 长任务模式。
缺的是 **Agent 可查询/订阅**、**通用后台命令**、**统一终态回报** 与 **Remote 任务面**。

**四主题**：① Jobs 面板升级/菜单栏计数；② 6 个 Agent 工具（list/status/
watch/cancel/runBackgroundCommand/retry）；③ 任务起于对话、完成回对话，Remote 任务页
与通知深链；④ 批量下载/媒体导出/转码/CI 命令的完成汇报与失败重试。

**核心机制**：`JobEventCenter` 单一终态事件 + `JobWatchCore`（纯逻辑进 harness）
组订阅/去重/汇总；`notify` 默认只备注+通知，`resume` 在会话空闲时自动跑一轮“汇报
结果”的短回合（每组一次，防自激）；后台命令复用 runCommand 允许名单与 argv-only 模型；
app 退出不承诺任务继续，重启标 interrupted。

**批次**：批一核心工具+命令 → 批二 watcher/统一回报 → 批三 Jobs 面板/会话内联卡 →
批四 Remote 任务页/桥/E2E。**不做**：常驻守护进程、APNs、跨设备执行、无限日志、
把 PageWatch 并入 Job 状态机。

## v0.8.40 规划稿（2026-11-03）—— 后台值守 2.0：盯条件、会自愈、能排队

> 详情见 `docs/ROADMAP-0.8.40-PLAN.md`。v0.8.39 把“启动 → 离开 → 完成回报”打通；
> 本版专门做厚后台值守：从“跑完告诉我”升级为“盯住我关心的条件、失败自动处理、
> 多个任务排队跑、在哪都能看”。

**基础四主题（常规迭代，独立成立）**：① 浏览器：最近关闭中心 + 跨窗口标签搜索；
② Agent：回合断点恢复 2.0 + 工具失败自愈；③ 融合：PageWatch 变化写回会话 +
后台任务订阅；④ 替人干活：Office 文件夹批量 + 定时命令/模板链 + 批量下载/媒体。

**后台值守专项**：条件 watcher（终态/失败/进度/日志正则/心跳/文件）+ 队列依赖 +
自动重试 + 进度/产物协议；Jobs 中心 2.0（详情/订阅/模板/指标）；Agent 面板条件卡、
Remote 任务详情/日志/重试、通知动作。

**核心机制**：`JobWatchCondition` 纯函数 + 增量游标/触发日志（重启不重复）；条件动作
（notify/resume/retry/runTemplate）有次数与审批约束；`JobQueueStore` 并发/优先级/
依赖/资源闸；命令可用 `@@desire:progress|artifact|link` 协议自报；日志写入即脱敏。

**批次**：批零常规四主题 → 批一条件引擎/PageWatch → 批二队列/依赖/重试/协议/脱敏 →
批三界面 + 断点恢复 → 批四 Remote + 批量/媒体/Office 消费者。**不做**：常驻守护进程、
任意 shell、APNs、跨设备执行、通用工作流引擎、重写 PageWatch 调度。


## 图片编辑专业化路线（2026-11-04，三个迭代 0.8.41–0.8.43）

> 详情见 `docs/ROADMAP-IMAGE-EDIT-PLAN.md`。现状（旋转/裁剪/标注/滤镜/6 滑杆/OCR）
> 只到"预览量级"；三个迭代把它做成专业级：**非破坏管线 → 图层与修复 → AI 与批量**。

- **迭代 1（0.8.41）**：`ImageEditPipelineCore` + `ImageEditorDocument`（从 1116 行大视图
  抽出状态机），曲线/色阶/HSL/白平衡/清晰度/降噪/晕影/分离色调，直方图与 Before/After，
  矩形/椭圆选区 + 羽化，拉直/数字裁剪/参考线，导出面板（格式/质量/尺寸/剪贴板/EXIF 开关）。
- **迭代 2（0.8.42）**：图层（图像/文字/形状）+ 混合模式/变换，可编辑标注；克隆图章/
  修复刷/加深减淡；套索/魔棒/选区蒙版；透视校正；.cube LUT；EXIF/水印。
- **迭代 3（0.8.43）**：Vision 主体抠图/自动增强，批量流水线走 v0.8.40 Job 队列，
  Agent `batchEditImages` + 桥，快捷键/全屏/性能收尾。
- **不做**：Photoshop 级矢量/通道运算/智能对象、RAW 开发、第三方依赖、内容感知移动。
- **发版口径**：每迭代独立发版，用户说「发」才发；编辑器 UI 主战场必须实机过验收清单。


## v0.8.42 规划稿（2026-11-04）—— 编辑器打磨 + EXIF/水印 + 四主题常规

> 详情见 `docs/ROADMAP-0.8.42-PLAN.md`。图片编辑三迭代已随 0.8.41 发布；本版收尾
> （EXIF/水印/透视/性能/快捷键）+ 四主题常规各 1–2 件。

**四主题**：① 大图降采样护栏 + 编辑器快捷键全流程；② Agent 编辑工具族
（imageInfo/setImageWatermark/straightenImage/autoEnhanceImage）；
③ 右键编辑直接进图层/预设面板 + 编辑完成回发 Remote；④ 水印模板 + EXIF 一键清除
（工具箱卡片）。

**批次**：批 1 EXIF → 批 2 水印 → 批 3 透视/性能/快捷键/Agent 工具。
**不做**：图层蒙版运算、内容感知缩放、RAW 开发、通道调色、批量透视校正。


## v0.8.43 规划稿（2026-11-04）—— 图片编辑收官 + 阅读器 3.0 + 四主题常规

> 详情见 `docs/ROADMAP-0.8.43-PLAN.md`。图片编辑三迭代已随 0.8.41 发布；本版收尾
> 编辑器余项（透视/拼图/几何非破坏化/快捷键/回发 Remote）+ 新增阅读器 3.0
> （逐段朗读/翻译对照升级/全文搜索升级）+ Agent 图片工具补齐。

**四主题**：① 阅读器 3.0（逐段朗读 + 段落高亮 + 翻译对照升级 + 搜索升级）；
② Agent 图片工具补齐（cropImage/flipImage/resizeImage）；③ 编辑完成回发 Remote +
阅读器高亮同步；④ 拼图合成 + 透视校正（一键 + Agent 工具）。

**批次**：批 1 几何非破坏化 + 快捷键/回发 → 批 2 透视 + 拼图 + Agent 工具补齐 →
批 3 阅读器 3.0。**不做**：生成式 inpaint、通道调色、RAW 开发、书内绘图、字幕翻译。

## v0.8.44 规划稿（2026-11-05）—— PDF 上书架：阅读生态收官 + Agent 成本自觉

> 详情见 `docs/ROADMAP-0.8.44-PLAN.md`。阅读生态（0.8.34–37、0.8.43）缺的最后
> 一块大拼图：**PDF 不是书架公民**。本版把 PDF 接进书架/进度/书签/朗读/翻译/
> 搜索/统计全套体验；同时补 Agent 旁路调用记账（架构盘点挂账缺口）、
> 0.8.38 留下的 C7 admin CLI 与 A3 评估集、遗留可靠性项"崩溃后首启无窗"。

**四主题**：① 浏览器基础 = PDF 书籍化阅读 + 文本层三大件；② Agent 基础 =
旁路记账 + 成本感知引导 + A3 评估集；③ 融合 = PDF 批注/书签/进度进同步域 +
阅读统计；④ 替人干活 = 批量 PDF 进 Jobs + C7 服务端运维。**贯穿**：可靠性 =
崩溃后首启无窗修复；可发现性 = 书架徽标/空态 + C7 运维面。

**批次**：批 1 导入/书架/阅读器 → 批 2 文本层三大件 + 批注同步 →
批 3 记账/引导/评估集/崩溃修复 → 批 4 批量 PDF/服务端/收口。
**不做**：PDF 内容编辑、OCR 全文索引、DRM、表单填写、扫描件版面分析、
旁路独立计费报表、C7 web 管理界面。**发版**：本地 Release clean 零警告；
用户说「发」才发。

**实况（2026-11-05，四批全部落地）**：批 1 导入/书架/PDFKit 阅读器
（b9f8c1f）→ 批 2 文本层三大件 + annotations.pdf 批注（24c434d）→
批 3 零标签窗修复 + 成本引导 + 评估集 E16/E17（4d30baf）→ 批 4
batchProcessPDFs + C7 admin CLI（device/remote inbox 子命令，无配额表故未加
quota）。**规划修正**：旁路记账经核实已全覆盖（title/facts/reflect/assist 等 11
call），只补了 readerSummary 一处缺口；逐段朗读状态归 harness（PDFTextCore）
不进桥评估。harness 2835/0、rust workspace 全绿、cargo fmt 干净。

## v0.8.45 规划稿（2026-11-05）—— 订阅与信息流：RSS 阅读器 + 每日阅读流

> 详情见 `docs/ROADMAP-0.8.45-PLAN.md`。阅读生态收官后，"读什么"是新的缺口：
> 浏览器有阅读列表（手动存）、页面监视（盯单页），但没有**订阅**。本版补上
> RSS/Atom 订阅器，与三条既有管线接通：阅读模式（打开即读）、每日简报（新文章
> 进简报）、同步（第十六域，opt-in）。

**四主题**：① 浏览器基础 = RSS 订阅器 + 今日阅读卡 + feed 发现入口；
② Agent 基础 = 订阅工具族（subscribeFeed/listFeeds/readFeedArticles…）；
③ 融合 = feeds 同步域（服务端白名单+重启，无迁移）+ Remote 未读快照；
④ 替人干活 = 定时抓取走 Jobs、新文章通知分级、简报并入订阅摘要。

**批次**：批 1 FeedCore/FeedStore（harness）→ 批 2 抓取/面板/阅读打开 →
批 3 工具族/简报/通知 → 批 4 同步域/Remote/收口。**不做**：播客 enclosures、
社交流、逐源正文适配、OPML（下版看需求）、手机端全文阅读、付费 feed。
**发版**：本地 Release clean 零警告；用户说「发」才发。

**实况（2026-11-05，四批全部落地）**：批 1 FeedCore（RSS 2.0/Atom 解析 +
台账合并，460c2b8）→ 批 2 抓取器（退避/304/定时）+ feed 发现 + 订阅面板 +
今日阅读卡（aeeba60）→ 批 3 Agent 工具族（subscribeFeed/listFeeds/
readFeedArticles/unsubscribeFeed/markArticleRead）+ 简报/通知 + E18 评估
（0808b21）→ 批 4 feeds 第十六同步域（整体快照 LWW，opt-in 默认关；服务端
DOMAINS 白名单，无迁移需部署）+ FeedSyncCore 进 harness。**规划调整**：
Remote 手机侧 UI 本版未做（sync 行 /sync/status 自动可见，手机端读取留下一
版）；OPML 维持不做。harness 2879/0。

## v0.8.48 规划稿（2026-11-10）—— VideoPro 收官：剪辑软件补全 + 可靠性贯穿

> 详情见 `docs/ROADMAP-0.8.48-PLAN.md`。视频剪辑已升级为独立模块 VideoPro
> （0.8.47 后批：命令 API / 桥 / Agent 工具 / 活动会话，见 CHANGELOG），本版
> 补齐"剪辑软件"差距并清掉 E2E 暴露的已知限制。

**四主题**：① 旗舰 = VideoPro 剪辑软件补全（文字烧录导出修复 P0、多标签
会话路由、视频轨缩略图条、导出看门狗、工程自动草稿、导出产物直达）；
② 融合 = 媒体池增强（双击插入/过滤/徽标）；③ 替人干活 = batchTrimVideos
（批量 trim/concat 走 Jobs）；④ Agent 基础 = editVideoPro 进桥评估。
**贯穿**：可靠性 = 导出看门狗 + assumeIsolated 余量审计；可发现性 =
VideoPro 空态引导 + 快捷键速查卡。

**批次**：批 1 文字烧录 + 看门狗 → 批 2 会话路由 + 草稿 + 缩略图 →
批 3 媒体池 + batchTrim + 评估 + 收口。**不做**：多机位、色轮、混音台、
关键帧动画、字幕轨编辑器、4K 导出专项、时间线框选、Remote 剪辑面、音频降噪。

## v0.8.49 规划稿（2026-11-10）—— 稳与通：崩溃韧性 + 字幕/音频闭环

> 详情见 `docs/ROADMAP-0.8.49-PLAN.md`。0.8.48 把 VideoPro 推到"能交付"，
> 也暴露了浏览器本体的韧性债：强杀/崩溃后丢标签、首启偶发无主窗、主 actor
> 僵尸态没有崩溃报告。本版先把地基焊死，再用两个小闭环把已有能力接起来。

**四主题**：① 旗舰（浏览器基础）= 会话快照 2.0（原子写 + 周期快照）、首启无窗
自愈、异常退出恢复提示、挂起标签可恢复；② Agent 基础 = 主线程心跳/僵尸检测、
全局 ObjC 异常探针、被中断回合的面板入口；③ 融合/替人干活 = SRT 字幕 ↔ 文字
片段（导入/导出）、批量音频提取（Jobs）、导出预设记忆。**贯穿**：可观测性
（体检页"上次停滞"卡、诊断包）、i18n/WhatsNew、套件扩展。

**批次**：批 1 会话快照 + 无窗自愈 → 批 2 心跳/探针/恢复提示 → 批 3 字幕 +
批量音频 + 预设 → 批 4 收口。**不做**：关键帧、色轮、混音台、多机位、时间线
框选、4K 导出、表单草稿恢复、Remote 剪辑面、passkey、DASH 下载。

## v0.8.50 规划稿（2026-11-11）—— 招牌菜：研究简报（Web Research Brief）

> 详情见 `docs/ROADMAP-0.8.50-PLAN.md`。给一个题目，浏览器自己在后台检索 →
> 抓取 → 阅读 → 成文，交一份**带引用、逐句可核验**的简报，全程不占用用户标签。
> 零件（离线来源排序/正文提取/ephemeral 会话/Jobs 台账/旁路模型/DOCX 工具/
> 白板摘录）都有了，本版把它们编排成产品。

**四主题**：① 旗舰 = 研究简报编排（选题拆解 → 检索 → 抓取 → 每源要点 →
按模板成文 → Markdown/DOCX 交付）+ **引用契约**（行内 [n] 与来源一一对应、
逐句精确匹配核验、未找到来源必须标注）；② 融合 = 简报卡 / 白板章节回填 /
关键引用进摘录（带回链）；③ 替人干活 = Job 台账 + 完成通知 + 产物直达；
④ Agent 基础 = `researchBrief` 工具 + 桥端点 + 独立成本记账。**贯穿**：
抓取纪律（ephemeral 会话、并发/限速/预算/超时/取消）、失败归因逐项可见
（gated/404/超时/提取空/预算截断）、deep link `desire://research` + 侧栏研究页。

**批次**：批 1 模型/存储/引用契约 + 本地 fixture → 批 2 实时抓取与纪律 →
批 3 模板/核验/DOCX/回填 → 批 4 UI/桥/i18n/套件。**不做**：付费墙与登录墙
绕过、自动发布、无头引擎替换、学术数据库 API、整篇全文翻译。

## v0.8.51 规划稿（2026-11-11）—— 工具面 3.0：找得到、串得起来、看得见表现

> 详情见 `docs/ROADMAP-0.8.51-PLAN.md`。工具数量已经不是短板（Agent 283 /
> 工具箱 81），缺的是工具面的**可用性**：系统提示词每回合塞全量索引（弱模型挑不
> 准）、没有工具搜索、没有组合调用、单个工具能吐爆上下文、没有按工具的成败统计。

**四主题**：① 旗舰（Agent 基础）= 按需工具目录（`listTools` + 分组索引，`<tools>`
段降 ≥60% 且 tools 数组不缩水）、工具链 `runToolChain`（`$prev`/`$n` 变量、
stop|continue、可后台进 Jobs）、结果预算（24k 截断带显式标记）、工具统计
（`GET /agent/tool-stats` + 侧栏工具页）；② 浏览器基础 = 标签页批量（复制全部链接
为 Markdown、关闭左侧/右侧/其他）；③ 融合 = 工具结果一键发白板/存摘录/复制
Markdown；④ 替人干活 = 批量跑纯工具（正则替换/哈希/编码转换）走 Jobs。**贯穿**：
超时分级与取消传播、i18n/WhatsNew、假端点提示词度量。**不做**：再堆工具数量、
工具市场、第三方工具热加载、重写 function-calling 协议、MCP 工具自动信任。

**批次**：批 1 目录与瘦身 → 批 2 工具链 → 批 3 预算/超时/统计 → 批 4 四主题常规 +
收口。

**实况（2026-11-11，四批全部落地并发布 v0.8.51 / 591）**：批 1 分组索引
（28.8KB→1.7KB，6%）+ `listTools`（6c970007）→ 批 2 `runToolChain`
（8d00f1fb）→ 批 3 结果预算/超时/取消/工具统计（33c0239b）→ 批 4 标签批量 +
结果分发 + 批量纯工具 Jobs + 悬空档案指针自愈（178ae793 + b63af368）。
**规划修正**：原文写的"侧栏工具页"经核实统计页早已有工具卡，本版只补三档排序；
`runBatchTool` 初版被分到 other 组，已归 files；全量套件 82✓ 后止于
MUSCLE12A 多窗口限制（归档恢复需要工具再开第二扇窗）——正是 v0.8.52 的旗舰动机。
harness 3093/0、release-smoke 25/25、Release clean 零警告。

## v0.8.52 规划稿（2026-11-11）—— 窗口 2.0：多窗口恢复与窗口操作

> 详情见 `docs/ROADMAP-0.8.52-PLAN.md`。地址栏/标签/书签/查找等"浏览器基础"
> 经逐项核实大多已完备（候选下拉、Tab-to-Search、拖出成新窗、跨窗拖拽、
> 最近关闭面板、跨标签查找都在），真正的成体系欠账只剩**窗口**：退出只恢复
> 一扇窗、窗口位置完全不落盘、所有"恢复"都只能覆盖当前窗、没有窗口菜单/
> 整窗重开/跨窗搜索，Agent 也不能定向某扇窗。

**四主题**：① 旗舰（浏览器基础）= 多窗口恢复 2.0（`WindowSnapshot` +
`window-index-v2` + 启动逐窗复活 + frame/多屏裁剪 + 崩溃恢复上限/年龄过滤 +
`/diag/windows`）；第二件 = 窗口操作面（Window 菜单、⌘⇧T 空队列时回退整窗重开、
`WindowSnapshotStore`、Move Tab to Window、跨窗标签搜索）；② Agent 基础 =
多窗口定向（`focusWindow` / `moveTabToWindow` / `listWindows` 增强 + 桥）；
③ 融合 = 窗口快照 ↔ 工作区/归档统一（恢复可选"替换当前窗/开新窗"、工作区带
frame）；④ 替人干活 = `organizeWindows`（按站点拆窗/合并/跨窗去重，>60 标签走
Jobs）。**贯穿**：恢复计划纯逻辑进 harness、绝不复活空窗/Agent 窗、恢复只急切
加载选中标签、i18n/WhatsNew/多窗 E2E。**不做**：跨设备窗口布局同步、自研替代
SwiftUI 场景体系、多屏像素级还原、Agent 多窗联动全量、书签栏多级文件夹。

**批次**：批 1 快照/索引/多窗恢复/诊断 → 批 2 窗口菜单/整窗重开/标签移动/跨窗
搜索 → 批 3 Agent 定向/organizeWindows/工作区开新窗 → 批 4 右键补齐 + i18n/
WhatsNew + 多窗 E2E + 发版闸门。

**实况（2026-11-12，四批全部落地并发布 v0.8.52 / 592，run 43040658116 全绿）**：
批 1 多窗恢复（4ce58ba2）→ 批 2 整窗重开/移动标签/跨窗搜索（7a657169）→ 批 3
Agent 定向/organizeWindows/工作区开新窗（d4ea3f8d）→ 批 4 右键/设置/i18n/
WhatsNew（06156326）。**回归迭代（不做新功能）**：全量套件 189/190（唯一 ✗ 为
page-watch 时序断言，产品行为由相邻检查证实）——修掉 **dblclick 静默失真**
（darwin 27 trusted clickCount=2 不再触发页面 dblclick：探针 + 合成兜底 +
如实回报，2eb23ee1）、**索引重复键/幽灵 manager 自愈**、**首窗按最近活跃采纳**、
**Jobs 启动清扫**（18c12578），并新增 **E2E 多实例/已安装版守卫**（用户开着
正式版跑套件 = 双实例互踩用户数据的事故防线）。harness 3114/0、clean Debug
零警告。

## v0.8.53 规划稿（2026-11-12）—— 收藏与整理 2.0：书签能管、右键全了、处处可"发送到"

> 详情见 `docs/ROADMAP-0.8.53-PLAN.md`。书签是浏览器最老的功能，也是手感最旧
> 的模块：栏上单层、不能拖、不能批量开；右键欠"下载链接文件/复制链接文字"
> 两项；"发送到"在工具结果卡上很好用但没推广到历史/下载/书签行。Agent 侧
> 顺带做架构盘点的最后一小段：成本感知路由 2.0（主回合可选的轻任务降档策略 +
> 决策可视化）。

**四主题**：① 旗舰（浏览器基础）= 书签 2.0（栏上多级文件夹/拖拽排序/打开全部/
中键后台打开/溢出 + 面板拖拽与批量移入）；第二件 = 右键补齐（Download Linked
File 走台账引擎 + Copy Link Text）；② Agent 基础 = 成本感知路由 2.0（三档策略、
决策记录进轨迹与统计、便宜档失败回退主模型）；③ 融合 = "发送到…"统一动作推广
（历史/下载/书签行 → 摘录/白板/Agent/工具箱，复用既有路径不新增存储）；④ 替人
干活 = 死链检查内置流水线值守（jobTemplate + 免打扰分级）。**贯穿**：下载/拖拽
可靠性、i18n/WhatsNew、`BookmarkBarTree`/路由决策纯逻辑进 harness。**不做**：
书签同步冲突合并策略改动、凭据类新功能、passkey、VideoPro 大件、Remote/iPad。

**批次**：批 1 书签 2.0 → 批 2 右键两项（走台账引擎）→ 批 3 成本感知路由 2.0 →
批 4 发送到…推广 + 死链值守 + i18n/WhatsNew + 闸门。

## v0.8.55 规划稿（2026-11-13）—— AI 修图闭环：让 Agent 看得见、修得好、批量替你修

> 详情见 `docs/ROADMAP-0.8.55-PLAN.md`。v0.8.54 把 ImagePro 推到专业级，但 Agent
> 用它是"盲修"——`editImage` 只回结构化元数据，模型看不见画布。图片编辑的核心判断
> （构图/曝光/瑕疵/修完干不干净）恰恰是视觉判断。本版接通视觉通道（工具结果 dataURI
> 即 vision input 的既有机制），形成看见 → 诊断 → 修 → 自检 → 报告的闭环；
> 已落盘的批 7（液化/透视）随本版一起发。

**四主题**：① 融合（旗舰）= `lookImage`（canvas/layer/before/after/**compare 并排
自检**五模式 vision 返回）+ 修图工作流进工具面 + 右键"让 Agent 修这张图" + 白板
修图报告卡；② 浏览器基础 = ImagePro 收官小件（选区内容填充·简化版——分离式 heal
的区域化放大，诚实标注适用边界；全屏编辑模式且工具轨保留）；③ Agent 基础 =
vision 工具面规范化（editImage 描述反盲修、自检句式三处统一、agent-eval fixture）；
④ 替人干活 = AI 批量修图值守（逐张 look 缩略图定参 → 既有批量管线 → Job 通知 +
汇总，成本显式）。**贯穿**：强杀/崩溃后首启无主窗收口（v0.7.26 老条目残余路径，
10/10 强杀验证）、i18n/WhatsNew、compare 拼图进 harness + 假端点断言 vision part。
**不做**：RAW/PSD/调整图层/通道蒙版/矢量系统、PatchMatch 级纹理合成、白板改造、
Agent 无确认自动修图、视频大件、iPad 编辑器、视觉通道协议改动。

**批次**：批 1 lookImage 通道（地基）→ 批 2 修图工作流面（右键/模板/报告/评估）→
批 3 contentfill + 全屏编辑 → 批 4 AI 批量值守 + 首启无窗收口 + i18n/WhatsNew + 闸门。

**实况（2026-11-13，四批全部落地推送，894a750f）**：批 1 lookImage 视觉通道
（e561eb77，顺带修掉两个 vision 通道既有 bug：预算对 dataURI 截断、OpenAI 端点
只认两个工具名）→ 批 2 右键"让 Agent 修这张图"+ E19 评估（c9e0a57e）→ 批 3
contentfill + heal 融合公式修复（12b04324+e4342f74——healedTexture 实参错位是
潜代 bug，heal 小笔刷靠局部性掩盖，contentfill 大比值直接花掉；全屏编辑经核实
**已存在**：编辑器是标签页内容、原生窗口全屏保 chrome，无需新代码）→ 批 4
lookImageFile + batchEditImages 内联 adjust + 自愈加档（894a750f）。harness
3172/0；增量构建绿。**待办**：E19 live 跑 + 10/10 强杀首启验证（dev 实例被
用户正式版占用时挂起）；发版闸门（Release clean 零警告）等"发"指令。

## v0.8.56 规划稿（2026-11-13）—— 跑得快·点得准：性能预算闭环 + 视觉操作收口

> 详情见 `docs/ROADMAP-0.8.56-PLAN.md`。四版功能轰炸后的工程复利版。盘点发现两个
> 真缺口：① **视觉点击链坐标漂移**——captureScreenshot 在视口 >1024 CSS px 时
> 等比缩小且模型无从知道缩放系数（全屏 1512px 时漂 ~1.4x），screenshot→clickAt
> 兜底回路在宽窗口不可信；② **性能无预算线**——StartupMetric 打点在、≤700ms
> 口径在案，CI 却没有断言。规划前证伪排除：端上模型（FM/Ollama/Routing 已建成）、
> 数据搬运值守（PageWatch+Dataset 已深建）、端上翻译（Reader 已走 Translation
> framework）、下载限速（WebKit 无 API）、密码多账号 UI（v0.8.8 chip）、clickAt
> 后验（已在 verifier 列表）。

**四主题**：① 浏览器基础（旗舰）= 性能预算闭环（`GET /diag/launch` 分段耗时+
慢段 top3+设置诊断卡；CI 预算断言 ≤700ms 超线标黄不阻塞先建观测；流式/挂起护栏
复验）；② Agent 基础 = 视觉操作收口（screenshot 图内烧 caption 自述坐标换算、
clickAt 准星环 0.6s 用户可见、E20 canvas fixture 评估 EVAL_E20=1、DOM/视觉切换
决策规则句式）；③ 融合 = 准星可视化（Agent 落点第三层可观测：DOM 高亮/坐标准星/
审批现场）；④ 替人干活 = 欠账清零（E19 live + 10/10 强杀 + 套件时序 5 项确定性化）。
**贯穿**：换算纯逻辑进 harness、AGENTS.md 记坐标纪律、i18n/WhatsNew。**不做**：
下载限速/翻译插拔/端上模型深化/数据搬运新形态/ImagePro 大图重做/预算阻塞化。

**批次**：批 1 点得准（caption+准星+换算进 harness）→ 批 2 评估与欠账（E20+
E19 live+强杀 10/10+时序确定性化）→ 批 3 跑得快（/diag/launch+诊断卡+CI 预算）→
批 4 收口（密码字段容错批前核实 + i18n/WhatsNew + 闸门）。

**实况（2026-11-13，批 1-4 代码全部落地，待发）**：批 1 点得准（5961edc7——
caption 烧图 + clickAt 准星 + 工具面纪律 + ScreenshotScaleNote 进 harness
3183/0 + caption PNG 目检）→ 批 2/3 代码件（8f0ed3fc——E20 canvas fixture +
/diag/startup.launchAudit + 诊断 pill + ci.yml launch 预算探针 >5s 硬失败/
>700ms 标黄不阻塞）→ 批 4（密码填充同源：fill 调 `__desirePickUsername` 打分
选字段 + aria/tel 信号；WhatsNew 三条三语）。**挂起（dev 实例被占用）**：E19/
E20 live 跑、10/10 强杀首启、套件时序 5 项确定性化、流式/挂起护栏复验。

**实况补（2026-11-13 晚，完善两批 + live 验证全过）**：完善批 1（6a5b5be7——
clickAt right/double 变体、hoverAt、drag 起点准星、**clickAt 像素后验兜底**
（PixelDiff：canvas 点击 DOM 指纹不变曾误报 unchanged 误导模型））→ 完善批 2
（ef008d70——scrollAt 滚轮（CGEvent 转制）、像素后验扩到 drag/scrollAt、
screenshotElement 坐标警告）→ 评估修复批（7e183baf——E19 函数遮蔽、E20 线格式/
坐标稳定窗/标题通道命中断言、E2 预算残留、smoke 700ms 观测行）。
**Live 验证全过**：agent-eval 79/79（E19 修图闭环 + E20 视觉点击链）、强杀首启
10/10（476-508ms，全在 700ms 预算内）、harness 3191/0、增量构建零警告。

**完善两轮补（2026-11-13 深夜，6a5b5be7→0b2254b9）**：视觉操作面再补全
（clickAt right/double 变体、hoverAt、scrollAt 坐标滚轮、drag 准星、**clickAt
像素后验兜底**——canvas 点击 DOM 指纹不变曾误报 unchanged 误导模型重试）；
性能预算三接线（/diag/startup.launchAudit、设置诊断 pill、ci.yml launch 预算
探针 >5s 硬失败/>700ms 标黄不阻塞）；密码填充与检测同源（fill 调
__desirePickUsername 打分选字段 + aria/tel 信号——"非常规字段名"缺口核实后
大半已随 v0.8.8 修复，本批收掉剩余边角）。**Live 验证全过**：agent-eval
79/79（E19 修图闭环 + E20 视觉点击链真实命中——评估修复三件：E19 函数名
遮蔽 live 才暴露、E20 线格式/坐标稳定窗/标题通道断言、评估期预算关断——
历史 MUSCLE17 残留 agentTokenBudget=500 让每个评估对话第一回合被停机，E2
假失败根因）；强杀首启 **10/10**（476-508ms）；全量套件四轮跑失败**轮换**
（改价告警系告警文本本地化——断言已改数值+alert 标记语言无关匹配并通过；
splitView/收件箱/阅读进度等轮换出现 = 长套件尾部退化已知类，各失败在相邻
轮通过；分节隔离留后续）。harness 3191/0。

## v0.8.57 规划稿（2026-11-14）—— 产物闭环：干完的活有地方看、拿着就能继续干

> 详情见 `docs/ROADMAP-0.8.57-PLAN.md`。**替人干活旗舰**（主题轮换，该主题上次
> 当旗舰是 0.8.40）。产能面已极厚（批量下载/剪辑/修图/转码/PDF/纯工具/研究简报/
> 死链值守全部走 Job 台账），但产出物是散的——Edited/Converted/下载目录/简报
> md 各回各家、Jobs 面板随 Job 老化只显近期、没有跨 Job 的产物视图。产物没有
> 组织，活就没有连续性。规划前证伪排除：多窗 Agent 联动（0.8.52 已落，AGENTS.md
> 条目过时）、回合检查点、记忆 decay、任务分组、离线阅读缓存、提醒/备忘录
> （EventKitBridge）、C7 admin CLI（0.8.44）均已存在；后台命令 dependsOn 已有
> 但只覆盖 runBackgroundCommand。

**四主题**：① 替人干活（旗舰）= 产物中心（`ArtifactIndex` 派生清单进 harness +
`desire://artifacts` 页 + `GET /artifacts` + `listArtifacts` 工具 + 行右键
发送到…/拿去再加工）；② Agent 基础 = 作业链 2.0（JobChain steps + `{prev.artifact}`
占位符 + JobEventCenter 终态推进、失败停链不回滚、危险步骤整链预览审批、
JobTemplate 扩 steps 向后兼容单步）；③ 融合 = Remote 产物卡（结构化卡+深链+
手机发再加工指令）+ 响应式 pixelRatio 收口（真网络节流维持证伪）；④ 浏览器基础 =
execution-e2e 分节隔离（--section/--sections fast，轮换失败类逐节定位，agent-eval
E19/E20 归入 smoke 可选档）。**贯穿**：E21 评估（listArtifacts→自主发起再加工）、
AGENTS.md 过时条目修正、i18n/WhatsNew。**不做**：跨设备产物同步、新作业类型、
响应式网络节流、passkey、产物 OCR、Workflow 与作业链合并。

**批次**：批 1 产物中心地基 → 批 2 作业链 → 批 3 融合面（Remote 卡/发送到/
pixelRatio）→ 批 4 收口（分节隔离 + 闸门）。

**实况（2026-11-14，批 1-3 落地推送，b838c970）**：批 1 产物中心（c42dc908——
ArtifactIndex 派生进 harness 3211/0、desire://artifacts 面板、GET /artifacts、
listArtifacts 工具、Jobs 行双向跳转；live：office batch→pdf 产 Converted/ →
桥与面板同现〔截图目检〕）→ 批 2 作业链（8622a97a——JobChainCore 进 harness
3223/0、JobChainRunner 挂 recordTerminal 自动推进、JobTemplate.steps 向后兼容、
saveJobTemplate/runJobTemplate/桥全支持；live 三步链全通：python3 造文件自报
产物 → officeBatch 转 {prev.artifactDir} → 校验产物目录）。**批 2 验证时活体
复现强杀后首启无窗**（relaunch 也救不了——cold start 再来一次）→ heal 加
程序化 reopen 分支，复现现场验证 recovered by reopen。批 3 发送到/再加工右键 +
keep-going + AGENTS.md 过时条目修正 + WhatsNew。**遗留**：E16+ 回合卡死在
0.8.56 基线同样复现（日期相关环境问题，非回归——专项处理）；分节独立跑/
Remote 产物卡 UI（iOS 端）/pixelRatio 记档后延。

**完善补（2026-11-14，29648ee5）**：smoke 27/27（+产物中心探针）；E16 卡死定性
为**主 actor 僵尸活体**（lldb 探针 suspended|enqueued、0 AI request、0.8.56
基线 stash 对照同挂、日期相关——证据链进 [[desire-testing-env]] 记忆，待专项）。

## v0.8.58 规划稿（2026-11-14）—— 卡住即报警：僵尸专项 + 常驻探针 + 评估分节

> 详情见 `docs/ROADMAP-0.8.58-PLAN.md`。**Agent 基础旗舰（可靠性/可观测）**。
> v0.8.57 批 2 验证时活体复现主 actor 僵尸第 3 例（E16 起全部回合挂死；lldb
> 探针 suspended|enqueued 实锤；0.8.56 基线 stash 对照同挂——非回归、日期相关；
> 概率性与流式分块时序吻合）。僵尸恶劣在：无崩溃报告、界面照常、用户只觉得卡，
> 现在连评估套件都吞。规划前排除：SecretRedactor（已安全版）、MemoryExtractor
> （无正则）、路由/FM、批 2 新代码。根因候选 1 = Markdown 流式中间态
> AttributedString（0.8.55 第一例同源、"只在流式中间态"吻合）。

**四主题**：① Agent 基础（旗舰）= 僵尸专项（zombie-repro.sh 复现固化 → 二分
定位〔收尾/流式渲染逐段打点〕→ 修复 + **常驻主 actor 探针**：RuntimeHealthMonitor
扩、15s 未翻转 = 僵尸 → fault + actorHealthy 字段 + urgent 通知——两种死法
〔stall/僵尸〕都看得见）；② 浏览器基础 = execution-e2e 每节闭包化
（--section/--sections fast，轮换失败类逐节转稳）；③ Agent 基础第二件 =
agent-eval --only + E19/E20/E21 归 smoke 可选档；④ 融合 = 白板导出图一键进
ImagePro + 产物缩略卡。**贯穿**：AGENTS.md 僵尸手法更新（第 3 例）、纯逻辑进
harness、i18n/WhatsNew。**不做**：Remote 产物卡 UI、pixelRatio、跨设备产物
同步、Markdown 重写、评估集自动扩面。

**批次**：批 1 僵尸专项（复现→定位→修复→常驻探针）→ 批 2 分节 → 批 3 评估
可用性 + 融合小件 → 批 4 收口。

**v0.8.58 批 1 实况（2026-11-14，6aef0fbf）**：僵尸专项闭环——**E16+ 挂死真因 =
无人值守环境里 sideEffect 工具的审批卡挂 600s**（`tests/zombie-repro.py` 确定性
复现 1 轮即中 → `/agent/approvals` 铁证 → 答掉回合立即继续）；**"主 actor 僵尸"
定性被推翻**（lldb Task 探针是伪信号——健康 Debug 实例同样 enqueued；判定改
行为级）。两个修复：approvalHost 对文件/作业类工具返回 nil（站点归属污染修正）+
eval/repro 预置审批 allow 政策；修复后 repro 两轮 E16 全过、全套件解锁。ExceptionTrap
（NSSetUncaughtExceptionHandler 常驻）与 DiskStoreWriter 同步 IO 发现一并记档。

## v0.8.59 规划稿（2026-11-15）—— 上下文自治：Agent 上下文全链路治理 + 批量下载智能化

> 详情见 `docs/ROADMAP-0.8.59-PLAN.md`。**内容已全部落地**（27d6e48c…4020ceb2
> 六提交，随本版发布，不发热点版）。

**四主题**：① Agent 基础（旗舰）= 上下文自治——持久化自动压缩（超预算回合末
自动归档+摘要，/compact 同款手动，recallConversation 连归档可搜）+ 大结果转存
（ToolResultSpill：超预算全文落工作区 tool-results/，上下文留头尾预览+路径，
getToolResult query/offset 检索全文）+ 芯片发送侧口径（压缩态不再假红 100%）
+ 流式停摆看门狗（六调用点全覆盖，keepalive 黑洞不再挂死回合）；② 浏览器基础/
替人干活 = 批量下载智能化与可靠性——落点智能归并 BatchLocationResolver（=根/
根下/根外/裸名各有落位，21 单测）、CF 验证窗自愈（脚本收窄+CF 帧跳嗅探+45s
卡死重载）、一页多视频兄弟项（stem+目录亲缘聚类，9 单测）、单批 500、并发
1-16（两个死参数接线）、面板全量展示、后台任务条移头部 chip；③ 贯穿（可靠性）
= 压缩计数器回归修复（记忆学习停摆）、Doctor 压缩/转存体检、45 项新单测
（3223→3272）；④ 贯穿（可发现性）= /compact、芯片提示、空响应文案全面去
/new 化。**随版附带**：Rust jsonwebtoken 12 适配（随服务端部署）。

**验收门**：run.sh 3272/0 → 本地 Release clean 零警告 → release-smoke → 四
探针（自动压缩/转存/看门狗/Doctor）→ UI 用户过目 → WhatsNew 刷新 →
release.sh 0.8.59。**发布前清单**：agent-memory.json 两事实修正（需退 App）、
WhatsNew.highlights、changelog verify、冻结发布内容。**遗留**：token 校准
（需窗口口径）、归档 GC、agent-eval 扩面、execution-e2e 下里程碑。

## v0.8.60 规划稿（2026-11-15）—— 自校准与值守：Agent 上下文真值化 + 自主处置闭环

> 详情见 `docs/ROADMAP-0.8.60-PLAN.md`。**着重智能体本身的完善与改进**。规划前
> 核实：跨会话语义检索已存在（searchConversations mode=semantic）、watch 已有
> notify/resume 两档与条件触发面——真空白 = 窗口字段/请求字符落盘/处置档。

**四主题**：① Agent 基础（旗舰）= **上下文预算 token 真值化**——档案级
contextWindowTokens（模型名前缀默认表+设置页编辑）、请求字符落盘与 promptTokens
配对校准（TokenCalibrator EMA，夹逼 1.5–6，Foundation-only 进 harness）、芯片/
压缩触发/budget 全换 token 口径，样本 <3 灰度回退字符口径；② Agent 基础 =
**值守从"汇报"升级"处置"**——JobWatch.Mode 增 .handle（异常条件触发 → 空闲
会话自动发处置回合，走 guard/审批/无人值守超时），条件补 failureRate/stalled
两个 kind，五套守望统一走条件触发面，JobsPanel 加 mode 选择；③ Agent 基础 =
**记忆使用反馈闭环**——promptBlock 返回注入 factIDs，回合成功强化/点踩弱化，
检索得分乘 (1+0.1·ln(1+usage))，decay 整合；④ 工程 = v0.8.59 四探针产品化进
agent-eval（E22-E25）+ release-smoke 可选档 + AGENTS.md 更新。

**批次**：批 1 token 真值化 → 批 2 值守处置 → 批 3 记忆反馈 → 批 4 评估回归
收口。**不做**：动态成本路由、技能全自动沉淀、跨设备记忆同步、多代理协议、
MCP 新能力、passkey。**风险**：校准改预算语义（灰度+override 优先）、.handle
无人值守安全面（复用 guard/审批/限频）、promptBlock 签名变更（两调用点）。

## v0.8.61 规划稿（2026-11-17）—— 健康底盘：协作线程池卫生 + 生命周期 GC + 回归里程碑

> 详情见 `docs/ROADMAP-0.8.61-PLAN.md`。**三连 Agent 版后回到底盘**。三案同源
> 收口：AppSecretsVault Keychain 读（0.8.49）/ DiskStoreWriter 同步磁盘写
> （0.8.58）/ Watchdog 协作池轮询（0.8.60）——同一根因"协作线程池被长占 →
> 全局饿死"的不同切面。规划前核实：RuntimeHealthMonitor 只有主线程 stall
> （协作池水位 = 真空白）；DiskStoreWriter.flush 的 data.write 仍跑在 actor
> （=协作线程）；execution-e2e --section 未实现。

**四主题**：① 可靠性（旗舰）= **协作线程池卫生专项**——DiskStoreWriter 的
IO 外移到专用 GCD 串行队列（协作线程 IO 期间释放，防抖/原子写语义不变）+
全仓同步 IO/长循环审计清单 + RuntimeHealthMonitor 扩**协作池水位**（utility
探针测调度延迟 → p50/p95 → Doctor/诊断端点，超阈值 fault）；② Agent 基础 =
**落盘生命周期 GC**——归档单份 10MB 上限截断、tool-results 容量+30 天双阈值
自动清、芯片校准后常驻"≈Nk tokens"；③ 可发现性 = 设置诊断页"运行健康"卡 +
`GET /diag/health`；④ 贯穿 = **execution-e2e 分节化（--section）+ 190 项全量
回归跑一轮**（0.8.59 承诺的里程碑）+ agent-eval E26 值守处置链。

**批次**：批 1 协作池专项 → 批 2 GC + 芯片 token → 批 3 诊断健康卡 → 批 4
E2E 全量回归 + E26 → 收口。**不做**：新 Agent 大件（休整，等 0.8.60 的
校准/处置/记忆真实使用反馈）、动态成本路由、技能自动沉淀、网络节流/pixelRatio、
passkey、Remote 新能力。**风险**：DiskStoreWriter 外移的 flush barrier 语义
（0.8.58 记录的退出等待）；E2E 全量可能暴历史问题（目的所在，预留修复轮）。

## v0.8.62 规划稿（2026-11-17）—— 读遍世界：翻译 2.0 + 锁屏语义工具化（丰富版）

> 详情见 `docs/ROADMAP-0.8.62-PLAN.md`。**旗舰落在浏览器基础**（0.8.59-61
> 三连 Agent 后的首个浏览器旗舰）。规划前核实：双语对照/替换双模式、右键/桥
> 入口、导航重施均已存在（v0.7.20+v0.8.8，BLOCK_SELECTOR 不含 pre ✓）——本版
> 是**增强**而非重写；三个真实限制 + 一个新痛点逐一实锤：collect 只收前
> 60 块/15k 字符、走当前主模型（bypassPrefs 未接）、零缓存（同页导航重翻）、
> 段落内 inline code 被机翻弄坏。

**四主题**：① 浏览器基础（旗舰）= **翻译 2.0 六子项**——1a 全页滚动懒翻
（块数超 60 才启用，普通页面零回归；maxChars 改单批预算）/ 1b 翻译默认走
旁路档案（未配回落现状）/ 1c 块粒度翻译缓存（URL+序号+原文 hash，LRU
~50MB）/ 1d inline code 占位保护 + 失败批次重试一次 / 1e 站点自动双语
（站点偏好维度，常读外文站一次设置）/ 1f 双语导出 Markdown 对照（存下载
或送摘录库——"读后存档"闭环）；② Agent 基础两小件 = **锁屏语义工具化**
（.handle 锁屏"等解锁"自动重发 + /diag/health screenLocked）+ **记忆面板
使用反馈可视化**（usageCount/lastUsedAt 徽标 + 最近常用排序——0.8.60 数据
已有无展示）；③ 可发现性 = 设置"翻译"独立 Section + TranslateBar 升级
（进度/缓存命中/当前档案名——费用可见）；④ 工程 = 激活探针共享 helper +
缓存 LRU 复用 ArchiveGC。**批 5 可选**（反馈驱动）：术语表、TTS 朗读译文。

**批次**：批 1 懒翻+旁路 → 批 2 缓存+保护 → 批 3 站点自动双语+导出 →
批 4 锁屏+可视化+Section → 批 5 可选 → 收口。**不做**：新 Agent 大件、
第三方机翻引擎、沉浸式样式主题、iOS Remote 产物卡、--section、语音翻译。
**风险**：懒翻与 SPA 交互（白名单式保守：块数超 60 才启用）；缓存命中率受
动态内容影响（块粒度缓解）；inline code 嵌套边界（占位符找不到保留原文兜底）。

## v0.8.63 规划稿（2026-11-17）—— 随身产物：融合旗舰 + 值守收尾 + 统计可视（丰富版·四主题全覆盖）

> 详情见 `docs/ROADMAP-0.8.63-PLAN.md`。**融合主题旗舰**（0.8.38 后缺席），
> 兑现 0.8.57 遗留"Remote 产物卡 UI"。规划前核实：iOS 九视图无产物视图（真
> 空白）；产物推送通知已存在（排除）；**隐私统计候选否决**（CSS 拦截不可数）；
> 值守月报数据源 = watches 现有字段可派生。**批 1-3 已落地**（SessionGuard
> 等解锁重发/记忆排序徽标/iOS 产物卡模拟器绿/激活探针共享化/190 干净
> EXIT=0）。

**四主题**：① 融合（旗舰）= **iOS 产物卡**（已落地：ArtifactsView/DetailView/
发回再加工/AgentHome 入口/iOS 模拟器构建绿）+ 批 6 增强 = /artifacts 增
size+kind 过滤、iOS 端显示大小 + **真机联调（用户参与）**；② Agent 基础 =
批 1 已落地（.handle 等解锁重发链/记忆排序徽标）+ 批 4 增强 = **token 校准
可视化**（设置诊断+/diag/health：每模型窗口/样本数/EMA 比率/生效预算，override
标注）；③ 浏览器基础 = 反馈修复预留（**隐私统计候选否决记录**：CSS 拦截
不可数）；④ 替人干活 = **值守月报进每日简报**（今日处置次数/等解锁挂起数，
从 watches 现有字段派生，抽纯函数共用）+ 工程 = E27 翻译缓存 E2E + 探针
共享化已入。

**批次**：批 1-3 ✓ → 批 4（/artifacts 增强→校准可视化→值守月报→E27→收口）
→ 真机联调。**不做**：Agent 大件、隐私统计、第三方翻译引擎、--section、
批量下载新能力、iOS QuickLook 远程预览。

## v0.8.79 已发版（2026-11-27，619/a25849b0）—— 站点会学习：下载画像闭环 + 适配器完整化 + 可证明的可靠性

> 详情见 `docs/ROADMAP-0.8.79-PLAN.md`。0.8.77/78 让批量下载变准、变快、有依据；本版让**站点自己
> 记住**——每次任务的实测速度/连接数/失败原因沉淀回该站点的 DPP 规则，下次直接用；适配器能看能改
> 能带走；并把 0.8.77 事故的测试盲区制度化（形态矩阵 / 跨重启续传 / 直播 / 190 里程碑）。
> 规划前核实：DiskStore IO 外移 / ArchiveGC / Doctor 页**已落地**（勿重复规划）；`--section` 与
> 翻译 2.0 确实未实施。

**四主题**：① 融合（旗舰）= **站点下载画像**——速度证据落进 DPP `download.measured`（≤7 天且 ≥2
样本跳过逐次测速）、画像进回执与说明技能、下载记录/站点统计页（桥 `GET /downloads/history`）、
历史只提示不自动换路；② 浏览器基础 = **适配器完整化**——Studio 的下载规则字段化表单（JSON 高级
模式保留）、适配器导出（剥离打磨记录）；③ 可靠性 = **形态矩阵 + 跨重启续传**（quit→重启→resume，
夹具 stats 证明已抓分片不再请求）；④ 贯穿 = 直播流覆盖 + `execution-e2e --section` + 190 全量
里程碑（v0.8.61 遗留）。

**批次**：① 矩阵 + 跨重启续传 → ② 画像四件 → ③ 适配器表单 + 导出 → ④ 直播 + 分节 + 190 → 收口。
**不做**：翻译 2.0（下一版旗舰，v0.8.62 计划仍有效）、Remote 新能力、passkey、动态成本路由。
**风险**：画像缓存让慢站沿用旧参数（TTL/样本/失败计数兜底）；Studio 双入口一致性（JSON 为唯一
真相 + round-trip 测试）；直播语义边界（先定口径再实现）。

## v0.8.80 规划稿（2026-11-27）—— 心里有数：权限与隐私中心 · 省钱与放手 · 跨端掌控

> 详情见 `docs/ROADMAP-0.8.80-PLAN.md`。0.8.70–79 连续把 Agent 与下载做深，本版回到
> **掌控感**：看得见（权限/费用/存储/下载/体检）、管得住（权限/审批/配额/保留策略）、
> 放得开（缓存/成本建议/审批批处理/定时窗口）。**26 件**（四主题 16 + 收口贯穿 5 +
> Remote/API 5），七批实施。规划前三路只读审计逐条读代码核实：翻译 2.0、token 校准、
> 记忆徽标、.handle 等解锁重发、下载中心 v2 / 活动中心等**均已交付不进本版**；同时实锤
> 10 处存量缺陷（随批 1–5 修），其中两处是已发布的真缺陷：**iOS 产物屏走错通道**
> （直连中继 `/artifacts`，服务端无路由）与**翻译替换式不还原占位符**（默认按钮会把 `⟦N⟧`
> 写进页面）。

**四主题**：① 浏览器基础（旗舰）= **站点权限与隐私中心**——权限类型扩展（通知/弹窗/
剪贴板，先探针、不造假开关）+ 仅此一次 + 锁弹窗内改权限/清站点数据 + 清除数据时间范围与
"仅此站点" + 严格 HTTPS-only + 删死代码；主力 = 密码面板补全（手动增改/健康卡/HIBP k-匿名
泄露检查）、自动填充升级（多档案/支付卡/聚焦选择器/提交保存）、标签与阅读小件（组重色/
拖入组、整词查找、纯文本缩放）、媒体控制（站点级静音/全局媒体控制）、普通下载跨重启续传。
② Agent 基础（旗舰）= **省钱与放手**——提示词缓存（三家用量计量 + Anthropic cache_control
断点 + 统计显示命中率）、成本/延迟感知路由（**建议式**，不偷偷换模型）、审批批处理
（批准本轮剩余同类 + 待批持久化）、自评后一次有界修订。③ 融合 = Remote 批量下载控制
（逐项/暂停/恢复/跳过/重试/日志）、Remote 实时标签页（列表/切换/关闭/搜索/分组）、
Remote 体检与同步健康（Doctor + 同步 + 适配器启停）、截图 OCR 翻译。④ 替人干活 =
定时任务链输出交接（引用上一轮输出/产物）、批量下载定时窗口（02:00–08:00 式时段）。

**收口贯穿**：翻译存量收口（替换式占位符 P0 + 缓存驱逐接线与 UI + 自动双语入口 + 重试 +
费用可见）；存储健康面板 + 统一 GC（三处翻译缓存/会话保留/批次日志过度删除）；
锁屏真检测 + 全面守卫（定时/心跳/看门狗/通知 + 队列落盘 + Doctor 检查）；
上下文预算控件 + 转存可见；校准显示修复 + Doctor 稳定 ID/一键修复 + 轨迹全量导出。

**Remote/API 两轨**（0.8.38 起的规矩）：Remote 传输缺陷修复（产物改走控制帧 + `ok` 帧 +
错误横幅 + 三档访问，**P0 先做**）、Remote 下载记录与多 Mac；API 账号生命周期与安全
（logout/改密吊销、即时撤销、忘记密码、审计）、配额/存储/TTL-GC（原子配额、存储上限、
`history@<uuid>` 逃逸修复）、可观测/中继加固/运维（直方图/审计日志/WS 重验证/每配对密钥/
trusted proxy/修剪/admin user create）。

**批次**：批 1 浏览器旗舰（权限中心→密码→自动填充→下载续传）→ 批 2 浏览器补件 →
批 3 Agent 旗舰 → 批 4 跨端掌控（传输修复先行）→ 批 5 替人干活 + 翻译收口 → 批 6 可靠性
收口 → 批 7 API 运营面 → 收口（i18n/AGENTS/WhatsNew/190）。**不做**：passkey（等 Apple）、
Safe Browsing（下一版评估）、Chrome 应用商店安装、工具栏自定义、OTLP、Android Remote、
语义级记忆冲突、网络节流/pixelRatio、对话跨设备同步。**风险**：WKWebView 权限能力边界
（先探针）、HIBP 隐私（k-匿名 + opt-in）、各家缓存口径不一、审批批处理安全面、
Remote 真机联调依赖用户、API 变更需部署迁移。

---

## v0.8.82 规划稿（2026-11-27）—— 对得上：跨设备一致 · 账号安全 · 日常补全 · 可证明的交付

> 详情见 `docs/ROADMAP-0.8.82-PLAN.md`。0.8.81 把承诺的链路跑通后，仍有四处“对不上”：
> 同步冲突看得见但选不了、iOS 改密受密钥材料限制、浏览器日常差支付卡/加密导出/标签组
> 过滤、发版闸门仍有人工记忆与假失败。**22 件**（四主题 17 + 收口 5），五批实施。
>
> **四主题**：① 浏览器基础（旗舰）= **密码与支付安全**——加密密码导出/导入、健康
> “已处理/稍后”、支付卡自动填充（设计评审门，CVV 不落盘）、标签概览按组过滤/整组
> 挂起、纯文本缩放 spike；② Agent 基础（旗舰）= **任务链可观测与恢复**——任务日历/
> 下次运行、运行历史与产物、链级失败恢复、E34–E38 评估、预算测试时序修复；③ 融合
> （旗舰）= **跨设备一致闭环**——冲突台账 + 采用本地/远端（仅可逆域）、iOS 改密可行性
> spike（不能安全重包就不做）、Remote 冲突处理、同步健康审计；④ 替人干活 = **值守日历
> 与失败动作**——任务/批次/下载统一时间线、通知动作、失败诊断卡。
>
> **收口贯穿**：发版与测试纪律（启动指标/预算探针/190 fresh）、部署与迁移验证
> （MySQL/Docker，无环境明确 skip）、可发现性与无障碍、文档与版本收口。
>
> **不做**：passkey、APNs、Android Remote、对话跨设备同步、OTLP、语义级记忆冲突、
> 网络节流/pixelRatio、工具栏自定义、Chrome 商店、Safe Browsing、支付卡同步。
> **风险**：支付卡 Keychain/CVV 设计、冲突“采用本地”覆盖新数据、iOS 密钥重包、
> 测试修复不能掩盖真实回归、部署环境缺失不能假绿。

## v0.8.83 规划稿（2026-11-28）—— 顺手与可证：浏览器效率 · 评估闭环 · 跨端实测

> 详情见 `docs/ROADMAP-0.8.83-PLAN.md`。0.8.82 把跨设备冲突、密码/支付安全和任务
> 日历补齐后，还剩两类“最后一公里”：**日常顺手度**（工具栏固定、标签概览只能鼠标、
> 支付卡只能删了重加）与**可验证性**（E34–E38 未进评估、通知/冲突动作没有 E2E、
> 190 启动指标被后台启动污染、VoiceOver 只有静态标签）。**18 件**（四主题 14 +
> 收口 4），五批实施。
>
> **四主题**：① 浏览器基础 = **顺手三件**——工具栏显示/隐藏/排序、标签概览键盘
> 导航、支付卡编辑/替换、下载优先级可见；② Agent 基础 = **评估与门禁闭环**——
> E34–E38、通知动作 E2E、链失败恢复 E2E、启动/预算门禁加固；③ 融合 = **跨设备
> 实测**——双设备冲突 E2E、Remote 冲突动作 E2E、冲突解决审计、iOS 账号契约；
> ④ 替人干活 = **值守周视图**——任务/批量/下载窗口 7 天网格 + 重叠提示。
>
> **收口贯穿**：VoiceOver 全量走查与首次引导、生产迁移/镜像/DB E2E、190 fresh+
> activate 与 Release/Debug 分栏、文档与版本收口。
>
> **不做**：passkey、APNs、Android Remote、对话跨设备同步、OTLP、语义级记忆冲突、
> 网络节流/pixelRatio、Chrome 商店、Safe Browsing、支付卡同步、iOS 改密、纯文本缩放。
> **风险**：工具栏默认布局必须不变；支付卡换号原子重写；双设备 E2E 需真实 DB/Redis；
> 启动指标不能掩盖真实回归；生产迁移前备份与回滚路径。

## v0.8.84 规划稿（2026-11-28）—— 轻装上阵：WebView 提速 · 资源管家 · 可量的快

> 详情见 `docs/ROADMAP-0.8.84-PLAN.md`。性能债是量得出来的：41 个恢复标签把启动审计
> 顶到 791ms（预算 700ms）；每次主框架导航都为“离开确认”付一次 JS 往返；自家性能探针
> 在每个 iframe 每 5 秒遍历全 DOM 还覆盖大页面守护的数据；挂起快照以解码位图常驻；
> 插件后台宿主永不休眠；Agent 看不见也放不了内存。**20 件**（四主题 15 + 收口 5），
> 五批实施。规划前已核实**不进本版**的既有交付：标签挂起体系（闲置/大页面/压力水位/
> 两级深度挂起）、会话懒加载（只选中标签发请求）、启动埋点与缓存上限、渲染侧优化。
>
> **四主题**：① 浏览器基础 = **轻装上路**——恢复标签懒建 WebView（旗舰）、多窗恢复
> 错峰、导航守卫零 JS 化、`page-perf` 主框架修正、`didFinish` 按需、挂起快照瘦身 +
> 内存压力清道、后台定时器退避 + DevTools 零拷贝、插件后台宿主休眠、性能面板/设置分区；
> ② Agent 基础 = **用量增量缓存**（`conversationUsage` 每次渲染 O(n)）+ 评估 E41–E44；
> ③ 融合 = **Agent 资源工具**（`getTabResources`/`releaseMemory`）+ Doctor 性能体检；
> ④ 替人干活 = **内存管家**（按重量预算提前挂起）+ 资源紧张时后台作业退避。
>
> **收口贯穿**：性能回归探针 `tests/perf-probe.py`、强杀后后台首启无窗根治、启动分段
> 归因、发布/文档纪律、版本收口。
>
> **不做**：URLCache 调优（WKWebView 不经 NSURLCache）、自定义 WKProcessPool（拆池无
> 性能收益）、预连接/DNS 预取（无确定性验收环境）、per-tab 内存指示器（无公开 API）、
> DevTools 后台录制门控（v0.7.5 刻意为之）、PERF-2/PERF-5、FPS 采样器、网络节流/pixelRatio。
> **风险**：懒建的“意外建”会吃掉收益；守卫标志要不可探测；性能数字 Debug/Release 分开报。
>
> **实况（2026-11-29）**：五批全部落地；用户「发」后全量 190 首跑 187/190——**发版
> 闸门当场逮到批 3 下载并发闸的真回归**（默认“不限并发”0 被当成上限，每个下载永远
> 排队且回泵自旋；d1aa8c98 修复 + harness 断言），复跑全量 ALL PASS → Release clean
> 零警告 → 触发发版（9809d276/build 624/run 46164183427 成功，tag v0.8.84）。发版后
> 补丁 37e12e25 = What's New 十条亮点语言码错配（zh-CN/zh-TW → zh-Hans/zh-Hant，
> 中/繁用户看到的是英文），并加语言码白名单闸门。

## v0.8.85 规划稿（2026-11-29）—— 真功夫：色彩不降级 · 非破坏到底 · 选得准 · 批得动

> 详情见 `docs/ROADMAP-0.8.85-PLAN.md`。ImagePro 走过三轮加厚（v0.8.46–47、v0.8.54、
> v0.8.55），工具面够宽，缺的是底子：全管线 59 处硬编码设备色域 + 54 处硬编码 8 位
> （P3 的 16 位照片落一笔再存就是未标定的 8 位）；选区内调整烙像素；形状不可再改；
> 置入图层没有画布变换手柄；保存即压平；撤销栈存全量位图；**11k 行编辑器没有一条
> 入库回归**。**20 件**（四主题 18 + 贯穿 2），五批实施，护栏先行。
>
> **四主题**：① 浏览器基础 = **ImagePro 专业内核**——色彩管线与位深（P0）、调整项
> 补齐（HSL 分色/色阶/分离色调）、调整图层 + 选区转蒙版（P0）、矢量形状层（P0）、
> 自由变换（P0）、画笔引擎（压感/预设/平滑/涂抹）、混合模式 17→25、智能选区（主体/
> 色彩范围/亮度范围）、人像工具、画质增强（超分/文档增强）、工程文件 `.desimage` +
> 多检查器工作区；② Agent 基础 = **editImage 契约同步 + 能力自发现** + 修图评估
> E45–E48 + 修图技能模板；③ 融合 = **自然语言选区与局部调整** + lookImage mask 模式；
> ④ 替人干活 = **动作录制与文件夹回放** + 批量管线升级（对比图产物）。
>
> **收口贯穿**：ImagePro 回归套件入库（`tests/imagepro-e2e.py`，重建丢失的工具矩阵；
> 批 1 第一件）+ 撤销内存模型（脏矩形补丁）与大图手感。
>
> **不做**：PSD/OpenRaster 写入、Camera RAW 开发面板、钢笔/智能对象/3D、PatchMatch、
> CMYK/浮点、iPad 编辑器、App 菜单集成；生成式填充/扩图待拍板；PSD/RAW 导入列为 spike。
> **风险**：16 位让内存翻倍（与撤销模型须同版）；调整图层放大缓存失效面；压感事件
> 造不出来（E2E 注入曲线，手感留用户）；Apple 黑箱能力不承诺跨版本一致。
> **拍板（2026-11-29“按照建议来”）**：本版只做**批 1–3 专业内核**（11 件：回归套件、色彩
> 管线与位深、调整项补齐、混合模式、调整图层、矢量形状、工程文件、自由变换、画笔引擎、
> 撤销脏矩形），**批 4–5 整体滑到 v0.8.86**；**生成式填充不做**；PSD/RAW 只跑 spike（随
> 下版前置验证）。

## v0.8.86 规划稿（2026-11-29）—— 看得见：智能选区 · 人像与画质 · 批得动 · 笔速翻倍

> 详情见 `docs/ROADMAP-0.8.86-PLAN.md`。0.8.85 把底子做硬（色彩/非破坏/手感/护栏），
> 下版补**看得见与批得动**：选区只有框套魔棒（无选择主体/色彩范围/亮度范围）、
> 人像精修零入口、超分与文档增强没接、检查器一次只能开一个；Agent 的 editImage
> 不认识新能力、修好一张不能批一文件夹；96MP 单笔 **492.5ms**（Release 实测）
> 拖手感。**15 件**（四主题 11 + 性能收口 4），四批实施。
>
> **四主题**：① 浏览器基础 = 智能选区三件 / 人像四件 / 画质增强三件；
> ② Agent 基础 = editImage 契约+capabilities / E45–E48 / 修图技能模板；
> ③ 融合 = 自然语言选区 / lookImage mask 模式；④ 替人干活 = 动作录制回放 /
> 批量对比图 / 工作区（多检查器+胶片条）。
> **收口**：96MP 笔速翻倍（基线 492.5ms，目标 ≤250ms，先量后做）、涂抹工具、
> PSD/RAW spike（通过才进）、可发现性与发版闸门。
>
> **不做**：生成式填充（已拍板）、PSD 写入/Camera RAW 开发面板、钢笔/智能对象/
> CMYK/浮点/iPad 编辑器、内容感知缩放、App 菜单集成。**风险**：Vision/人脸黑箱
> （公共授权样张、不承诺跨版本一致）、动作回放覆盖面、分段渲染接缝、工作区布局。

## v0.8.91 规划稿（2026-12-04）—— 页面到成片：截得全 · 贴得住 · 讲得出 · 把欠的补齐

> 详情与实施记录见 `docs/ROADMAP-0.8.91-PLAN.md`。0.8.85–0.8.90 六版把 ImagePro / VideoPro
> 做成了专业工具，但创作链的**前半段**没跟上：截图只有整屏框选、去向只有存/复制，
> 菜单里的"Full-Page Screenshot"存下来的其实是 PDF；截图 / 白板 / 悬浮球三个点名
> 模块六周内只有个位数提交。另一头是欠账：0.8.84 计划的 E41–E44、0.8.88 计划的
> E52–E55 不在评估登记表，索引却按"已交付"写着；200MP 分块渲染两次顺延后无人
> 认领；Safe Browsing 连续四版"下一版评估"。**17 件**（四主题 13 + 收口 4），
> 五批实施（批 1 = 四个最小宿主探针）。
>
> **四主题**：① 浏览器基础 = 截图四件（整页 PNG / 贴图 / 窗口捕获 / GIF 录制）+
> 右键菜单补全与系统分享 + 出声标签中心与媒体键；② Agent 基础 = 评估补洞与登记
> 自检 / 旁路记账补全 / 契约同步与目录防漂移；③ 融合 = 素材互通（白板/截图/图片 →
> ImagePro / VideoPro）/ 悬浮球能力盘 2.0；④ 替人干活 = 讲解视频（网页 → 旁白 +
> 画面 + 字幕成片）/ 批量成片。
> **收口**：ImagePro 大图护栏 + 分块渲染 spike（先量后做）、陈旧注释与死配置清理、
> Safe Browsing 立项评估（决策件，二选一：立项到 v0.8.92 或关闭）、可发现性与发版
> 闸门（含交给用户的目测清单——0.8.90 欠五个面）。
>
> **不做**：跨应用滚动拼接、语音转文字、录屏增强、下载限速（`URLSessionDownloadTask`
> 无节流 API，不做只对一半下载生效的开关）、VideoPro 音频特效/色键/稳定器、
> ImagePro 钢笔/智能对象/RAW 面板、跨设备（缺口已审计，建议作为 v0.8.92 主题
> "跨设备 2.0"）。**风险**：TTS 落盘与系统语音可用性（探针先行，不成立整件顺延）、
> 屏幕录制权限与前台激活（仅本地门控）、整页 PNG 内存、贴图不夺焦点、讲解视频
> 时长累积漂移。

## v0.8.92 规划稿（2026-12-05）—— 接得上 · 防得住 · 测得动

> 详情见 `docs/ROADMAP-0.8.92-PLAN.md`。0.8.91 把"页面 → 素材 → 成片"接上了；这版把
> "设备之间"接上：同步引擎已有 16 个域、三端白名单一致、全部端到端加密，但密码、支付卡、
> 技能、自定义搜索引擎、模型档案都不在里面；手机端只能传图片且 Mac 必须在线，视频类产物
> 在手机上只能看到"请在 Mac 上打开"。另一头是两笔欠账：Safe Browsing 自 0.8.82 起连续评估、
> 0.8.91 已出决策（B 案），本版落地；回归基建在 2026-12-05 暴露了一串问题（套件必须占着
> 前台、全量耗时、三个脚本会连正式版一起杀、六处重启不带 data-dir、桥输出写主目录），用户
> 当天定调：**默认后台，需要前台就借用、用完归还；按改动做定向检查**。
>
> **11 件**（四主题 5 + 收口与贯穿 6），五批实施，**基建先行**。
>
> **四主题**：① 浏览器基础 = Safe Browsing（B 案）；② Agent 基础 = 技能与模型档案同步；
> ③ 融合 = 密码与支付卡同步；④ 替人干活 = 手机传任意文件给 Agent + iOS 产物预览。
> **收口与贯穿**：回归基建三件（实例身份与安全边界 / 借用-归还焦点与无头档 / 按改动
> 定向）、桥输出与 Release 口径、后端本地开发栈、欠账复测与文档更正。
> **不做**：iOS 读同步数据、APNs / Widget、Google Safe Browsing、对话跨设备同步、DevTools 2.0。
> **风险**：blob 是新的服务器存储面；凭据同步的安全说明；名单源许可；借用焦点时的输入
> 体验；无头档依赖私有接口。**状态**：规划稿待用户审定。

## v0.8.93 规划稿（2026-12-05）—— 传得动 · 收得净

> 详情见 `docs/ROADMAP-0.8.93-PLAN.md`。v0.8.92 打通了跨设备与大文件通道（blob 中转、
> 手机 ↔ Mac 任意文件、iOS 产物预览），但通道的**大负载口径**还留着静默失败（图片 / PDF
> 单帧超过中转 32KB 上限，两端都只表现为"转圈到超时"），白板同步的图片块跨设备仍只有
> 占位符，客户端同步墓碑从无清理。本版收口这三件，外加两件基建 / 决策。
>
> **5 件**：① 远程大负载收口（P0，真缺陷：图片 / PDF 走 blob + 帧预算护栏）；② 白板图片
> 跨设备补齐（P1，复用 blob 通道，`to=sync`）；③ 同步存储健康：客户端墓碑与审计清理
> （P1，90 天 + 每域 2000 条）；④ 测试套件内按需借用前台 + 无头档结论（P2）；⑤ DevTools 2.0
> 可行性与成本决策稿（P2，只出结论）。
> **不做**：APNs / Widget、Google Safe Browsing、passkey、对话跨设备、分块渲染、更新差量化。
> **过期候选（勿再规划）**：白板 / 工作区同步域（早已是第九、十域）、旁路调用成本（v0.8.91
> 已交付）、iOS 构建进 CI（v0.8.92 已加）。
> **状态**：已发版（`ebce549c` / 构建 633 / tag `v0.8.93` / 2026-12-05；分支 `feat/v0.8.93` 9 个提交，
> 实施记录与欠账见规划稿文末）。

## v0.8.94 规划稿（2026-12-05）—— 更得省 · 留得住 · 用得上

> 详情见 `docs/ROADMAP-0.8.94-PLAN.md`。v0.8.92 / v0.8.93 把跨设备与大负载的通道打通了；
> 这版把**更新链路**做成主线（实测 v0.8.92 → v0.8.93 只有主二进制变了：差量补丁 9–14MB，
> 对比全量 57MB），并补两处"用久了会掉"的数据。
>
> **9 件**：① 更新包验签与版本判定（P0：现在只校验同源 SHA256、不看签名；全新安装会
> 提示重装同版）；② 差量更新（P0，旗舰：CI 产差量 + 客户端 bspatch，可选资产、失败回退
> 全量）；③ 更新入口与收尾（P1：Intel 架构、横幅从死代码接回、大小与进度、临时包清理）；
> ④ 白板图片留得住（P1：引用落盘不再每次启动重传 + 到期前续命）；⑤ 墓碑清理收尾（P2：
> 漏掉的电子书签 / 推广位两域 + 诊断 + 设置说明）；⑥ Web Inspector 入口（P2，DEVTOOLS2
> 决策稿落地）；⑦ 视频自动字幕（P1，旗舰 B：`SpeechTranscriber` 端上转写，需用户配合
> 下载一次语言包）；⑧ execution-e2e 按块借用前台（P2）；⑨ 测试脚本清剿与冷启动口径（P2）。
> **不做**：APNs / Widget、Google Safe Browsing、passkey、对话跨设备、iOS 读同步数据、
> 分块渲染、公证（除非用户提供凭据）。
> **状态**：已发版（`4bc90162` / 构建 634 / tag `v0.8.94` / 2026-12-06；云端 run [47550026702](https://github.com/browser-rs/Desire/actions/runs/47550026702) 双架构零警告 + Rust 门禁全绿）。件 1–6、8、9 已落地（各自验证、独立提交），最终闸门通过（harness 4950/0、Debug/Release clean 零警告、update-e2e 37/37）；件 7 自动字幕顺延到 v0.8.95（待语言包）；实施记录见规划稿文末。

## v0.8.95 规划稿（2026-12-06）—— 装得起来 · 对得上 · 看得懂

> 详情见 `docs/ROADMAP-0.8.95-PLAN.md`。v0.8.94 把更新链路做完了；这版把 v0.8.0 起欠了
> 94 个版本的"网页应用装进启动台"补上，把同步里一个从未真正工作过的域修好
> （推广位：删除从不记墓碑、清账永远对不上、目标的修改传不过去），再收"看得见"的欠账。
>
> **9 件 + 1 项复测**：① 推广位同步三处缺陷（P0：`trackDeletion` 全仓零调用、墓碑表只在
> 内存、目标/账号/竞品源拿 `createdAt` 当版本戳）；② 网页应用装进启动台（P0，旗舰 A：
> 轻量启动器 .app，冷启动只开应用窗先做最小宿主探针）；③ 更新链路收尾 + 真实发布包演练
> （P1：定时复查、关闭跨重启、真实签名的 v0.8.93 → v0.8.94 差量路径）；④ 视频自动字幕
> （P1，旗舰 B，v0.8.94 件 7 顺延，需语言包）；⑤ 本地化补齐 + 回归闸（P1：226 条英文串
> 中文界面裸奔、96 条缺英文、663 条死键）；⑥ 按站点禁用 JavaScript + GPC 信号（P2）；
> ⑦ 约定遵从巡检 + 检查器（P2：`Color.accentColor` 3 处、`ForEach(indices)` 8 处）；
> ⑧ AGENTS 订正两处（P0 文档：sed 取键的建议、已删除的 `WebExtensionRegistry`）；
> ⑨ 应用内代理设置（P1，用户点名加件：HTTP CONNECT / SOCKS5，网页与模型请求共用一份）。
> **不做**：独立进程的网页应用、Web Push、拼写检查开关、APNs / Widget、passkey、公证。
> **状态**：已发版（`9a71702e` / 构建 635 / tag `v0.8.95` / 2026-12-06；云端 run
> [47571643751](https://github.com/browser-rs/Desire/actions/runs/47571643751) 双架构零警告 +
> Rust 门禁全绿）。9 件全部落地并各自验证：harness 5018/0、Debug/Release clean 零警告、
> update-e2e 43/43、启动器 17/17、站点 JS 9/9、代理 5/5、自动字幕 9/9、推广位双设备 15/15、
> 真实发布包演练 8/8。**真实差量**：v0.8.94→v0.8.95 arm64 **5.6MB** / x86_64 6.5MB
> （全量 54.2 / 56.3MB）。实施记录见规划稿文末。

## v0.8.96 规划稿（2026-12-06）—— 用得上 · 译得出 · 带得走

> 详情见 `docs/ROADMAP-0.8.96-PLAN.md`。v0.8.95 把网页应用装进了启动台、把自动字幕做出来了；
> 这版把两件事做完：应用窗现在连下载、选文件、摄像头 / 麦克风都做不了（v0.8.0 起没补过委托），
> 字幕只能生成、不能逐条改 / 翻译，讲解视频的字幕还只在旁边；再把统一备份补齐——它停在
> v0.8.21，之后七十多个版本新增的本机数据一个都不在里面。
>
> **10 件**：① 网页应用窗口的下载、上传与权限（P0，旗舰 A）；② 应用窗的弹窗 / 对话框 /
> 钓鱼防护 / 窗口位置（P1）；③ 字幕列表与双语轨（P1，旗舰 B）；④ 字幕端上翻译（P1）；
> ⑤ 转写进度与取消 + 讲解视频字幕进工程（P1）；⑥ 统一备份补全 8 域（P1）；⑦ 会话置顶（P1）；
> ⑧ Agent 工具补齐（控制台 / 下载控制 / 网页应用 / 语义历史，P2）；⑨ GPC 补 `Sec-GPC`
> 请求头（P2，macOS 27+）；⑩ execution-e2e 按块前台清单（P2，0.8.94 欠账）。
> **不做**：网页通知（SDK 无公开接口）、独立进程的网页应用、电子书库 / 推广位进备份、
> 对话正文进备份、网页深色模式、拼写检查开关、代理 PAC / 认证、APNs / Widget、passkey、公证。
> **需要你配合**：字幕翻译与英文转写的语言包（第一次点同意）；件 ⑩ 的实跑借用前台。
> **状态**：已发版（`f1ddfa6d` / 构建 636 / tag `v0.8.96` / 2026-12-06；云端 run
> [47591177768](https://github.com/browser-rs/Desire/actions/runs/47591177768) 四个作业全绿：
> Rust 门禁 + 双架构零警告 + publish）。最终闸门：harness **5054/0**、Debug/Release clean
> **零警告**、`webapp-window` 27/27、启动器 17/17、`site-js` 12/12（含 `Sec-GPC` 头）、
> `videopro-subtitles` 35/35、`backup` 31/31、`tools` 20/20、`safebrowsing` 37/37、
> release 冒烟 39/39、**后台实例整轮 190 191/191**、perf-probe Release 7/7。
> **真实差量**：v0.8.95→v0.8.96 arm64 **5.6MB** / x86_64 6.2MB（全量 54.3 / 56.3MB）。
> 待你目测的界面清单见规划稿文末。

## v0.8.97 规划稿（2026-12-06）—— 端上 Rust 扩展 · 让 Agent 会用网络

> 详情见 `docs/ROADMAP-0.8.97-PLAN.md`。一个随包的 `desire-tools` 宿主，加上取页、
> 文档、命令监督、本地代理与 HTTPS 检查五组扩展；这版把它发出去，并接上两处断点：
> 网络层只有桥、Agent 没有工具；下载既不受本地代理节流、也没有分段与校验。最后
> 收一个安全口子：MCP stdio 服务器不再默认继承应用的全部环境变量。
>
> **4 件**：① 端上 Rust 扩展层随版发布（宿主 / fetch / document / run 监督器 / proxy
> 3a / HTTPS 检查 3b，已落地）；② 下载引擎（Range 多段、进度、暂停/恢复、SHA-256，
> 走本地代理时单连接保持节流诚实）；③ 网络能力对 Agent 开放（`networkConditions` /
> `mockResponse` / `trafficLog`，写操作走审批）；④ MCP stdio 最小环境（新服务器默认
> 不继承应用环境，存量保持，每服务器开关）。
> **不做**：wss 双向流与 MITM keep-alive（3b v1 限制）、passkey、无头档、向量记忆。
> **状态**：已发版（`244f6629` / 构建 637 / tag `v0.8.97` / 2026-12-06；云端 run
> [47626922132](https://github.com/browser-rs/Desire/actions/runs/47626922132) 四个作业全绿）。
> 最终闸门：harness **5130/0**、`sidecar` 37/37、`network` 20/20、`tools` 49/49、
> agent-eval **186/186**、后台实例 190 全量 exit 0、perf-probe Release 7/7（冷启动
> 460ms）、Release clean 零警告。**真实差量**：v0.8.96→v0.8.97 arm64 **15.0MB** /
> x86_64 15.9MB（全量 58.2 / 60.5MB；Rust sidecar 改动大，差量比往常大）。
> 首次发版 run 47623096204 红在 CI 环境差异（runner 无 `sandbox-exec`），测试修复
> （`244f6629`）后重跑成功。

## v0.8.98 规划稿（2026-12-06）—— 网络语义收真：真节流 · 不断连 · 续得住 · 看得见

> 详情见 `docs/ROADMAP-0.8.98-PLAN.md`。v0.8.97 把本地代理、HTTPS 检查与 Rust 下载引擎
> 建了起来；这版把"看起来能用"变成"语义正确"：节流按整条链路算、HTTPS 检查不再每个请求
> 新开连接、暂停的下载跨重启能续、账本从桥里走到检查器。
>
> **4 件**：① 共享令牌桶 + 按主机节流（P0）；② MITM 长连接 + 不检查清单 + Upgrade 明确
> 报错（P0/P1）；③ Rust 下载跨重启续传（P0）；④ 网络检查器（P1）。另加：What's New
> 结构化（按版本目录 + 跳过版本也展示）与发版硬闸门。
> **不做**：wss 真透传、上游连接复用（单列）；MCP OAuth（转入 v0.8.99）。
> **状态**：已发版（`eae07880` / 构建 638 / tag `v0.8.98` / 2026-12-06；云端 run
> [47688722322](https://github.com/browser-rs/Desire/actions/runs/47688722322) 四作业全绿）。
> 最终闸门：harness **5140/0**、`network` 25/25、`sidecar` 37/37、`tools` 49/49、
> `download-resume` 8/8（真重启实例）、agent-eval **186/186**、190 全量 **191/191**、
> perf-probe Release 7/7（冷启动 242ms）、Release clean 零警告。
> **真实差量**：v0.8.97→v0.8.98 arm64 **4.3MB** / x86_64 5.2MB（全量 58.3 / 60.6MB）。

## v0.8.99 规划稿（2026-12-07）—— 四主题：浏览器基础 · Agent 基础 · 融合 · 替人干活

> 详情见 `docs/ROADMAP-0.8.99-PLAN.md`。12 项：每下载限速、下载完成动作；MCP 注解
> 风险分级、工具级开关、prompts/resources 面板、令牌入钥匙串、远程 OAuth 2.1；
> 检查器按请求记账与行内动作；批量保存图片、页面另存为 Markdown、批量读链接。
> **状态**：已发版（`9119a2b0` / 构建 639 / tag `v0.8.99` / 2026-12-07；云端 run
> [47701239241](https://github.com/browser-rs/Desire/actions/runs/47701239241) 四作业全绿）。
> 最终闸门：harness **5156/0**、190 全量 **191/191**、agent-eval **186/186**、
> perf-probe Release 7/7（冷启动 400ms）、Release clean 零警告。
> **真实差量**：v0.8.98→v0.8.99 arm64 **5.9MB** / x86_64 6.6MB（全量 61.2 / 63.7MB）。

## v0.8.100 规划稿（2026-12-07）—— 连接的最后一公里：看得见 · 改得动 · 连得全

> 详情见 `docs/ROADMAP-0.8.100-PLAN.md`。12 项：WebSocket 真透传、请求/响应体捕获与
> Copy as cURL、上游代理认证（HTTP Basic / SOCKS5）、MCP 富内容 / list_changed 通知通道 /
> 反向请求（sampling、elicitation、roots）/ 参数守卫、请求断点（allow/block/mock/
> header 改写）、页面资源保存、批量链接下载、页面朗读导出、网络检查器增强。
> **状态**：已发版（`c1e6b439` / 构建 640 / tag `v0.8.100` / 2026-12-07；云端 run
> [47722910289](https://github.com/browser-rs/Desire/actions/runs/47722910289) 四作业全绿）。
> 最终闸门：harness **5184/0**、190 全量 **190/191**（MUSCLE12 借前台断言失败于锁屏
> 会话 `focus.from=loginwindow`；归档恢复产品行为同轮全过，**待真前台复验**）、
> agent-eval **176/183**（E38/E39/E40 共 7 项为 v0.8.80 锁屏顺延设计的必然结果，统一
> 日志 `deferred: screen locked` 实证；解锁后 `python3 tests/agent-eval.py --only
> E38,E39,E40` 复验）、release 冒烟 1/1、perf-probe Release 7/7（冷启动 264ms）、
> Release clean 零警告。**首轮云端红在 Rust `cargo fmt --check`**（本机 Xcode/Rust
> 工具链不跑 fmt 检查）：修后重跑全绿——带 Rust 改动的提交推送后先扫一眼
> `gh run list`，别等发版日。
> **真实差量**：v0.8.99→v0.8.100 arm64 **5.5MB** / x86_64 6.3MB（全量 58.6 / 61.0MB）。

## v0.9.0 规划稿（2026-12-07）—— 委托闭环：信得过 · 盯得住 · 还得清

> 详情见 `docs/ROADMAP-0.9.0-PLAN.md`。12 项：DPP 事件对象形态（text-change/每事件
> 去抖/数值阈值跨线）、断点体改写（请求/响应体，含 v0.8.100 body 转发丢字节的修复）、
> MCP sampling 逐次审批与 roots 额外目录、档案删除清远端（干跑预览）、使用模式徽标与
> 标签栏拖文件、DPP testAccounts 声明、适配器体检按钮、审计 P2 批次（SSE 索引补齐 /
> 扫码登录静默续轮）、更新链路抗限流（2026-12-07 现场追加：共享代理出口 IP 被
> GitHub 限流被误报成"没有资产"）；passkey 走外部闸门（账号未续费）、发版日墙钟
> 瘦身顺延。
> **状态**：已发版（`87b6a414` / 构建 641 / tag `v0.9.0` / 2026-12-07；云端 run
> [47817102957](https://github.com/browser-rs/Desire/actions/runs/47817102957) 四作业全绿）。
> 最终闸门：harness **5217/0**、190 全量 **191/191**（含 MUSCLE12 借前台）、agent-eval
> **186/186**（含 E38/E39/E40）、release 冒烟 1/1、perf-probe Release 7/7（冷启动
> 264ms）、Release clean 零警告、本地化 6037 键三语齐全。
> **真实差量**：v0.8.100→v0.9.0 arm64 **5.5MB** / x86_64 6.3MB（全量 58.7 / 61.1MB）。

## v0.9.1 规划稿（2026-12-08）—— 观察与账本：找得到原话 · 看得见变化 · 算得清成本

> 详情见 `docs/ROADMAP-0.9.1-PLAN.md`。9 项：页面监视变更历史（12 条、4KB 摘录）、
> 跨标签查找片段、定时任务用量账本与日预算、DPP 事件决策流、附件缩略图缓存、
> 解包超时与架构快照校正、审计修复批；件 6 发版日墙钟瘦身顺延、件 8 passkey 等
> Apple 账号续费。
> **状态**：已发版（`ea961603` / 构建 642 / tag `v0.9.1` / 2026-12-08；云端 run
> [47978392953](https://github.com/browser-rs/Desire/actions/runs/47978392953) 四作业全绿，
> 双架构 45m13s / 53m55s，合计 57m35s）。
> 最终闸门：harness **5248/0**、190 全量 **191/191**（墙钟 **12:10**）、agent-eval
> **186/186**、release 冒烟 39/39、perf-probe Release 7/7（冷启动 **257ms**）、
> Release clean 零警告、本地化 **6051 键**三语齐全、What's New `--require 0.9.1` 通过。
> **真实差量**：v0.9.0→v0.9.1 arm64 **5.1MB** / x86_64 **5.9MB**（全量 58.7 / 61.1MB）。

## v0.9.2 规划稿（2026-12-08）—— 无人值守靠得住：队列不丢 · 停用可复 · 长聊可查

> 详情见 `docs/ROADMAP-0.9.2-PLAN.md`。10 项 + 增补 6 项：作业队列恢复（忙碌不预占 /
> 跨 kind drain / 重启对账）、DPP 自动停用恢复、下载队列真话、标签组跨重启、审批历史、
> 归档回合可搜索/导出、MCP 生命周期、审计余项三件；增补：作业详情日志跟随、混合内容
> 误报收口、DPP 逐动作放行清单、设置行窄窗布局、加载空白期白块、前进后退组左缘。
> **状态**：已发版（`ed1e8f6a` / 构建 **643** / tag `v0.9.2` / 2026-12-08；云端 run
> [47995620344](https://github.com/browser-rs/Desire/actions/runs/47995620344) 四作业全绿，
> 双架构 35m51s / 63m05s，合计 ~67m）。
> 最终闸门：harness **5256/0**、190 全量 **191/191**（墙钟 **11:51**）、agent-eval
> **186/186**、release 冒烟 39/39、Release clean 零警告、perf-probe 7/7、本地化
> **6076 键**三语齐全、What's New `--require 0.9.2` 通过。
> **真实差量**：v0.9.1→v0.9.2 arm64 **5.2MB** / x86_64 **5.9MB**（全量 58.8 / 61.2MB）。
> 顺延：件 8 发版日墙钟瘦身（只完成轮询间隔一档）、passkey（Apple 账号未续费）。

## v0.9.4 规划稿（2026-12-08）—— 把"看得见"变成"改得动"：数据可救回 · 页面可改写 · 专业面板会读数

> 详情见 `docs/ROADMAP-0.9.4-PLAN.md`。12 项主交付：Site Data 按档案/容器/网页应用、
> 分屏配对跨重启、会话 30 天回收站、crew 账本与中断续跑、选区就地改写、作业面板
> 搜索/批量取消、调色示波器、字幕样式导出、裁剪拉直、路径文字、docx 段落编辑、
> xlsx 编辑保留公式。可选轨道：DPP 一致性 CI + 适配器画廊、Rust EML/MSG 提取器；
> 发版前按用户反馈修了悬浮球全览布局/强调色与 VideoPro 全屏 + 可折叠工具侧栏。
> **状态**：已发版（`8882c98c` / 构建 **645** / tag `v0.9.4` / 2026-12-08；云端 run
> [48083993540](https://github.com/browser-rs/Desire/actions/runs/48083993540) 四作业
> 全绿，arm64 27m37s / x86_64 52m27s / 发布 3m39s，合计 56m10s）。
> **真实差量**：v0.9.3→v0.9.4 arm64 **7.17MB** / x86_64 **7.92MB**（全量 62.3 / 64.9MB）。
> 最终闸门：harness **5461/0**、本地化 **6190 键**、What's New `--require 0.9.4`、
> Release clean 零警告、cargo fmt/clippy 零警告；190 在 UI 修复前连续两次
> **191/191、03:31**，发版前 UI 改动按用户要求只做构建与截图走查、未再重跑全量。
> 顺延：④-1 暂停/恢复（sidecar 无控制通道）、EML/MSG 附件名、passkey。

## v0.9.3 规划稿（2026-12-08）—— 七主题首版：AI 编辑器深水区 · 办公真编辑 · 七线并进

> 详情见 `docs/ROADMAP-0.9.3-PLAN.md`。11 项主交付：下载队列跨重启、跨会话归档
> 检索、离屏工作继承档案/容器、数据集快照差异、Smart Cut + Vision Auto-reframe、
> AI 蒙版/批量抠图工作台 + 大图护栏收口、xlsx 写回、最小 PPTX 写出（含白板导出）、
> Markdown 工作台。可选轨道：DPP 适配器更新检查、Rust odt/epub 提取器 + 发版
> clippy 门禁；Website 发版页按清单顺延。
> **状态**：已发版（`17ca2d8d` / 构建 **644** / tag `v0.9.3` / 2026-12-08；云端 run
> [48035023729](https://github.com/browser-rs/Desire/actions/runs/48035023729) 四作业全绿，
> 双架构 32m03s / 63m23s，合计 67m30s）。
> 最终闸门：harness **5361/0**、190 全量 **191/191**（解锁复跑，约 11:51）、
> agent-eval **186/186**、perf-probe Release **7/7**（冷启动 247ms）、release 冒烟
> **39/39**、Release clean 零警告、cargo fmt/clippy 零警告、本地化 **6100 键**、
> What's New `--require 0.9.3` 通过。
> **真实差量**：v0.9.2→v0.9.3 arm64 **6.3MB** / x86_64 **7.1MB**（全量 59.1 / 61.5MB）。
> 顺延：件 8 墙钟 ≤10 分钟（仍约 11:51）、passkey（Apple 账号未续费）。

