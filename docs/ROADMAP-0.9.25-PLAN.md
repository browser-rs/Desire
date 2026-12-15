# v0.9.25 规划稿（2026-12-15）—— 查得清 · 改得细 · 跑得稳

> **状态**：实施完成（2026-12-15；用户「按默认开始」后全项落地；未发版，等待用户「发」）。
> **基线**：v0.9.24 发布提交 `380ce353`（构建 **665**；云端 release run `49424343002` 四作业全绿，
> tag `v0.9.24` 只存在于远端）；开发分支 `feat/v0.9.25` 自 `main` `a7f62e03` 开出（含发版后
> Agent 工作台两栏/矮窗修复 `5be02bd0`、`66fcb7b3`、`a7f62e03`）。
> **主题**：① 站点设置总览；② **技能版本历史与回滚** + 会话查找 2.1；③ **工作流 2.0：断言 +
> 失败现场 + 运行历史（旗舰）**；④ 任务运行历史 2.0（分类/提示词/重放）；⑤ 视频片段导出 GIF/APNG
> （顺延收口）；⑥ 图层堆栈自动对齐旋转/缩放 + 动图逐帧延时；⑦ PDF 对比审阅 + PPTX 图片裁剪。
> 贯穿 ⑧：v0.9.24 欠账与工作台修复收口。可选轨：⑩ DPP 盘点（本版无核心变更）；⑪ Website
> 发版日清单；⑫ Rust OpenDocument 演示/绘图 `.odp`/`.odg` 提取。
> **本版旗舰（P1）**：工作流 2.0——工作流能写断言步骤（文本/元素/标题/URL/值），失败时留下
> 失败步骤、错误与整页截图，最近运行可回看；无人值守的网页回放第一次"失败可诊断"。
> **核实先于规划**：候补池与 deferred 项逐条在当前 `main` 重新 grep 取证（类型名/API/字符串三写）；
> 另剔除 9 项「看起来缺、实际已存在」（§0.3），行号以 `a7f62e03` 为准。
> **不做**：指纹防护、DoH 直连、扩展商店/真 Service Worker、签名公证（要开发者账号）、
> passkey / DRM / 跨平台；白板自由画布；XLSX 公式引擎；PDF 内容流级涂黑 / 图片像素级对比；
> 视频嵌套序列 / 10-bit HDR；视频防抖（spike 仍不成立）；内容识别填充升级（PatchMatch）；
> PSD 16-bit；剪贴板触发（macOS 15+ 粘贴隐私提示）；纯文本缩放（无公开 API/L 级风险）；
> 表格大表 >5000 行（留候补）；DOCX 域代码/文本框编辑（L 级，本版不做）。

---

## 0. 主题地图与范围守卫

### 0.1 主题成熟度与本版落点

| 主题 | 现状（2026-12-15 取证） | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 很高。站点弹层可以改本站全部覆盖（`SiteControlsView.swift:8`），但散落在 `SiteSettingsStore`/`SiteAgentPreferenceStore`/`PermissionStore`/`AgentMemoryStore.disabledSites`，没有一处能看全部站点与批量清理 | ①-1 站点设置总览页 | 纯文本缩放、书签/历史导入向导、扩展权限补件 |
| ② Agent 基础 | 很高。技能可安装/导出/检查更新/补丁备份，但编辑保存直接覆盖、无版本历史；会话查找只做子串（v0.9.24 扩了字段） | ②-1 技能版本历史与回滚、②-2 会话查找 2.1 | 应用内评估运行器、工作区全文 grep 工具 |
| ③ 浏览器 + Agent 融合 | 高。工作流可录制/编辑/定时/从点击账本生成，但只有 navigate/click/input/select/key/waitFor 六种步骤，失败只留一行 message，无断言与截图 | **③-1 工作流 2.0（旗舰）** | 跨标签动作回放、工作流条件分支 |
| ④ 浏览器替人干活 | 高。任务有触发/重试/预算/DAG/运行历史（最近 20 条），但历史不能看实际 prompt、不能重放某条、失败分类只进通知 | ④-1 任务运行历史 2.0 | 触发条件表达式、通知历史中心 |
| ⑤ VideoPro | 高。多机位/字幕/调色/降噪/去闪烁/导出预设都在；导出只有视频/音频，**片段 GIF/APNG 仍缺**（v0.9.24 顺延） | ⑤-1 视频片段导出 GIF / APNG | 去隔行、嵌套序列、防抖 |
| ⑥ ImagePro | 高。帧动画 GIF/APNG 导出在；堆栈对齐只做整数平移；动图导入会把逐帧延时压成统一众数 | ⑥-1 自动对齐旋转/缩放、⑥-2 动图逐帧延时 | 动图 WebP 逐帧写出（平台无 ImageIO 目标）、PatchMatch |
| ⑦ 办公 | 中高。PDF 工作台/注释/表单/压缩/涂黑/可搜索副本都在，**没有两版 PDF 对比**；PPTX 文字/图片/结构都能改，**图片仍不能裁剪** | ⑦-1 PDF 对比审阅、⑦-2 PPTX 图片裁剪 | 表格大表 >5000 行、DOCX 域/文本框、PDF 内容流级涂黑 |

### 0.2 范围守卫

- **必做**：③-1（旗舰）；①-1、②-1、⑤-1、⑥-1、⑦-1、⑧-1 六项主线；⑦-2。
- **应做**：②-2、④-1、⑥-2、⑫-1、⑩/⑪。
- **可裁剪（按此顺序）**：⑥-2 逐帧延时 → ④-1 任务历史 2.0 → ②-2 会话查找 2.1 → ⑦-2 PPTX
  图片裁剪 → ⑫-1 Rust `.odp/.odg` → ⑥-1 自动对齐旋转/缩放 → ⑤-1 GIF/APNG 导出。
- **不做**：见状态头。可选轨容量不足时整轨顺延并在本稿记录，不挤占七主题配额；
  任何 3 天内未闭环的条目移入下一版候补池而不是硬塞。

### 0.3 已剔除的「看起来缺、实际已存在」（2026-12-15 复核）

1. **站点权限矩阵**——`PermissionStore.allRules`（`PermissionStore.swift:12`）、矩阵单元格
   三态循环（`:103`）与设置页 Privacy 矩阵已在；①-1 只做跨 store 的总览与清理，不重造矩阵。
2. **站点控制弹层**——`SiteControlsView`（`Views/Components/SiteControlsView.swift:8`）已有
   每站缩放/暗色/JS/自动播放/字体/静音/广告豁免/权限/Agent 偏好/记忆开关；缺的是全站列表。
3. **技能导出/导入/更新检查**——`/skills/export`（`AutomationServer.swift:759`）、
   `SkillStore.installFromURL`（`SkillStore.swift:594`）、`SkillGallerySheet` 与检查更新入口都在；
   ②-1 只补版本历史与回滚，不重做分发。
4. **技能补丁备份**——只有 `SkillCandidateStore.adoptDetailed` 在采用 patch 时把旧版写进
   `skill-backups/`（`SkillCandidateStore.swift:132-133,191-196`）；编辑器保存（`AgentSkillsView.swift:733`）、
   导入与更新不备份。②-1 统一所有写入路径，不是从零做备份。
5. **任务运行历史**——`AgentScheduler.RunRecord`（`AgentScheduler.swift:655-678`）有
   prompt/output/tokens/status，`AgentTaskRunsSheet`（`AgentTasksView.swift:1169`）展示最近 20 条、
   输出/错误/尝试次数都在；缺的是失败分类展示、prompt 回看、指定历史重放与 bridge 细节。
6. **任务失败分类**——`TaskFailureClassify`（`TaskFailureClassify.swift`）已实现并被通知使用；
   ④-1 只是把它接进运行历史与重放入口。
7. **文档/Office 既有能力**——PDF 压缩/涂黑/水印/打开密码/表单/可搜索副本/合并拆分/OCR 都在
   （`PDFViewerView.swift:810-878`、`PDFSecurity.swift`、`PDFCompressSheet.swift`）；PPTX 图片
   插入/替换/缩略图已在（`PresentationViewerView.swift:229-266,607-619`、`PresentationImageReplacer.swift`）；
   ⑦-1/⑦-2 只加对比与裁剪，不重复既有导出。
8. **视频图片序列 / 帧动画定时 / 动图导入**——`FrameAnimationCore` + `FrameAnimationExport`
   + `AnimatedFrameImportCore` 均在（`FrameAnimationCore.swift:7-85`、`AnimatedFrameImportCore.swift:6-46`）；
   ⑤-1 是**视频时间线**导出 GIF/APNG，⑥-2 是把逐帧延时从「统一众数」扩展为保留每帧，两者不重做已有功能。
9. **下载续传校验器 / 站点锁弹层**——`RustDownloadCheckpoint` 已带 etag/lastModified/contentLength
   （`RustDownloadCheckpoint.swift:14-17`），不再把「下载断点校验」列为缺项；站点弹层见第 2 条。

### 0.4 已拍板 / 开放问题

**已拍板（沿用）**

- 发版闸门只跑发布产物两项（Release 增量零警告 + 冒烟），其余按需（用户 2026-12-13）；只测改过的。
- 每项一个已验证的提交；开发期只提交不推送；只在用户说「发」之后调度。
- 新增持久化字段一律 Optional + `decodeIfPresent`；原地写文件前 `.bak`；xlsx/docx/pptx 写后
  `unzip -t`；安全/转换类输出新文件；`scripts/changelog.py add` 写 Unreleased。
- 发版后默认分支保持单线可回溯；错误提交不 force-push，后续修正提交写清关系。

**开放问题（2026-12-15 提出；待用户拍板，建议如下）**

1. **旗舰**：建议 ③-1 工作流 2.0（断言 + 失败现场 + 运行历史）；备选 ⑦-1 PDF 对比审阅。
2. **工作流断言语义**：建议新增步骤类型 `assert`，支持 7 种断言：
   `text-present` / `text-absent`（页可见文本包含/不包含，大小写不敏感可选）、`selector-exists` /
   `selector-absent`、`title-contains`、`url-contains`、`value-equals`（配合选择器）。任一失败即
   停止回放并把该步结果标 fail；不做条件分支/循环（留下一版）。
3. **失败截图**：建议失败时 `WorkflowPlayer` 在给定 webView 上 `takeSnapshot`，裁剪/缩放到长边
   ≤1600px 存 PNG 到 `StorageRoot/workflow-runs/<workflowID>/<runID>.png`，最多保留最近 10 次
   失败现场（每次运行记录也存最近 20 条到 `desire.workflowRuns`，含渲染后的步骤结果与时间，不含敏感输入值）；桥
   `/workflow/runs` 返回元数据与截图路径，`/workflow/run` 结果带 `runId`/`screenshot`。
4. **技能历史**：建议每次「编辑保存 / 导入 / URL 更新 / patch 采用 / 恢复」写快照到
   `StorageRoot/skill-backups/history/<sanitized-name>/<timestamp>.md`（目录技能只快照 SKILL.md）；
   每个技能最多 10 份，超出按时间淘汰；恢复前再备份当前版本；运行时不自动加载历史。UI 列表 +
   行内 diff（复用文本行 diff 工具或新建 Foundation-only `SkillHistoryCore.lineDiff`）+「恢复到此版」。
5. **任务重放**：建议只允许重放仍存在的任务的历史记录；用该条 `RunRecord.prompt` + 新增的
   `RunRecord.context`（Optional）重投，**不**改写原记录的 attempts/状态；产生新的 RunRecord，
   reason/origin 标 `replay`；UI 需二次确认（避免重复发信/下单类副作用），并在提示里写明
   「重放会再次执行任务」；同任务并发中拒绝。
6. **GIF/APNG 导出**：建议仅片段范围（不导整工程）；时长 ≤30s、fps 5–30（默认 12）、输出宽 ≤960
   （保持比例）、无音频；GIF 用 `GIFEncoder` 两遍调色（有 ffmpeg 就用，否则 ImageIO 量化），
   APNG 用 ImageIO 多帧 PNG；GIF 帧上限 360（12fps×30s）；先写 `.partial` 成功再改名；
   原片段/工程不动。
7. **自动对齐旋转/缩放**：建议范围 ±10°、缩放 0.9–1.1；先旋转粗扫（1°步长）再缩放/平移精修，
   低纹理或置信度低一律拒绝并保持原行为；旧桥 `align:true` 继续只做平移，新增 `transform:"full"`
   （UI 勾选「同时校正旋转/缩放」默认开）才启用；结果写回选中图层的 offset/rotation/scale（一次 undo）。
8. **PPTX 图片裁剪**：建议只支持矩形裁剪 `a:srcRect`（l/t/r/b 百分比 0–49%，对边之和 <100%，
   至少留 1%）；原地保存先写 `.pptx.bak`、写后 `unzip -t` + `PresentationReader` 回读校验；
   不重采样媒体字节、不处理形状裁剪/旋转裁剪；图表/SmartArt 不在此列。
9. **⑫ 范围**：建议只做 OpenDocument 演示 `.odp` 与绘图 `.odg` 的只读文本提取（zip → content.xml
   文本/页数），不写回、不执行宏。
10. **v0.9.24 使用中问题**：有任何截图/复现就插入 P0（当前已知：工作台侧栏/矮窗输入栏已在 main
    修复，随本版发布）。

### 0.5 交付清单（规划）

| # | 条目 | 优先 | 定向检查（预估） |
|---|---|---|---|
| ①-1 | 站点设置总览页（跨 store 列表/搜索/清理） | P1 | `site-settings-center` E2E 10、harness +10 |
| ②-1 | 技能版本历史与回滚 | P1 | `skill-history` E2E 12、harness +12 |
| ②-2 | 会话查找 2.1（正则/全词/字段筛选） | P2 | `agent-find` 扩展 +8、harness +10 |
| ③-1 | **工作流 2.0：断言步骤 + 失败现场截图 + 运行历史（旗舰）** | **P1** | `workflow-assert` E2E 18、harness +16、快照 |
| ④-1 | 任务运行历史 2.0（失败分类/提示词/重放） | P2 | `task-run-history` E2E 10、harness +8 |
| ⑤-1 | 视频片段导出 GIF / APNG（顺延收口） | P1 | `video-animation-export` E2E 12、harness +10 |
| ⑥-1 | 图层堆栈自动对齐旋转/缩放（顺延收口） | P1 | `image-stack-autotransform` E2E 10、harness +14 |
| ⑥-2 | 动图逐帧延时保留与导出 | P2 | `image-animated-import` 扩展 +6、harness +10 |
| ⑦-1 | PDF 对比审阅（文本页级 diff + 并排视图 + 报告） | P1 | `pdf-compare` E2E 14、harness +16、E93 |
| ⑦-2 | PPTX 图片裁剪 | P2 | `pptx-image-crop` E2E 10、harness +8 |
| ⑧-1 | v0.9.24 欠账 + 工作台回归收口 | P0 | 补 E90/E91、emlx bridge 断言、目检、CHANGELOG/What's New |
| ⑩ | DPP 盘点（本版无核心变更） | — | 文档核对 |
| ⑪ | Website 发版日清单 | — | 清单逐项 |
| ⑫-1 | Rust OpenDocument 演示/绘图 `.odp`/`.odg` 提取 | P2 | crate 测试、`sidecar` 扩展 |

---

## 一、浏览器基础

### ①-1 站点设置总览页（P1）

**用户场景**：用户改过某个站的缩放/暗色/自动播放/JS/字体/静音/广告豁免，或者给某站开过
「Agent 不需要确认 / 始终隔离 / 不记忆本站 / 权限永远拒绝」，过几周想清查：哪些站被改过、
每个站改了什么、一键恢复哪个站或全部恢复。现在这些覆盖分散在四个 store、只能逐个站打开锁图标弹层
看，也没法批量清理。

**现状依据（PARTIAL）**：
- EXISTS 站点级浏览覆盖：`SiteSettings`（`SiteSettings.swift:5-49`）字段覆盖缩放/暗色/拦截选择器/
  自动播放/自动双语/静音/字号/字体族/JS/广告豁免；`SiteSettingsStore.allSettings`/`clearOverrides(for:)`/
  `resetAll()`（`SiteSettingsStore.swift:225-252`）已具备整表读与清理能力。
- EXISTS 站点级 Agent 偏好：`SiteAgentPreferenceStore.preferences`（`SiteAgentPreferenceStore.swift:10`）、
  `update`/`remove(host:)`（`:25-52`），三开关 autoOperate/requireConfirmation/alwaysIsolate。
- EXISTS 站点权限规则：`PermissionStore.allRules`（`PermissionStore.swift:12`）、`remove(host:)`
  （`:82`）、`removeAll()`（`:97`）。
- EXISTS 站点记忆禁用：`AgentMemoryStore.disabledSites`（`AgentMemoryStore.swift:30`）、
  `setSiteMemoryDisabled`/`isSiteMemoryDisabled`（`:493-501`）。
- PARTIAL 入口：`SiteControlsView`（`Views/Components/SiteControlsView.swift:8`）与 `Toolbar.swift:489`
  只显示当前 host；`SettingsView.Section`（`SettingsView.swift:26-92`）没有站点总览分区；
  `SettingsSearch.swift` 也没有全站搜索。
- MISSING 汇总模型/列表 UI/批量清理/桥：0 命中 `SiteSettingsOverview|siteOverrides|/settings/sites`。

**设计契约**：
- 纯逻辑 `SiteSettingsOverviewCore`（Foundation-only，进 harness）：
  - 输入 `BrowseEntry`（host, SiteSettings）、`AgentPreference`、`PermissionRule`、`MemoryDisabled`；
  - `rows(...)` 按 host 合并成 `SiteOverrideRow { host, summaryKeys: [String], hasAgentPref,
    hasSiteMemoryDisabled, permissions: [String: String] }`，按 host 排序；无任何覆盖的 host 不出现。
  - `filter(rows, query)` 大小写不敏感匹配 host 与 summary 关键词；`clearPlan(host)` 由 UI/Store
    执行；`counts`.
  - `normalizedHost(_:)` 复用 `MemoryProfileCore.normalizedHost`/`SiteAgentPreferenceCore` 口径。
- Store：`SiteSettingsOverviewModel`（@MainActor ObservableObject）只读汇总四个 store，对外暴露
  `rows` 与 `clearAllOverrides(host:)` / `clearAllOverrides()`；清理动作分别调用
  `SiteSettingsStore.clearOverrides` + `setZoom(1.0)`（或新 API `clearAllIncludingZoom`）、
  `SiteAgentPreferenceStore.remove`、`PermissionStore.remove(host:)`、`AgentMemoryStore.setSiteMemoryDisabled(false, host:)`。
  清理前弹确认（写清会移除哪些类别的覆盖，不动书签/历史/密码/站点数据）。
- UI：`SettingsView.Section.siteSettings`（标题 "Sites" / "站点"，图标 `globe`）→ `SiteSettingsOverviewView`；
  顶部搜索框 + 全站覆盖数量；每行 host + 覆盖徽标（缩放 110% / 深色 / JS 关 / 自动播放 / 字体 /
  静音 / 双语 / 广告豁免 / Agent 自动 / 需确认 / 始终隔离 / 不记忆 / 权限项）；行尾「清除本站」；
  底部「清除全部站点设置」（仅清覆盖，不动站点数据）；空态文案。三语 + AX。
- 桥：`GET /settings/sites` → `{sites:[{host, overrides:[...], agentPreference?, siteMemoryDisabled,
  permissions:[...] }], total}`；`POST /settings/sites/clear {host?}`（无 host = 清全部覆盖）。
  `ep(...)` 文档 + `tests/targeted.json`。
- 不并入备份域改动；`BackupService` 现有站点设置/权限/记忆域保持兼容（只读引用）。

**实现拆解**：`SiteSettingsOverviewCore` + harness → Model → Settings section/View + 三语 + 搜索注册 →
桥端点 → E2E `site-settings-center` → 离屏快照/目检。

**验收矩阵**：
- harness +10：四 store 合并/去重/排序、无覆盖 host 不显示、关键词过滤、清除某站只动对应四类、
  清除全部、空/非法 host、权限类型标签稳定。
- E2E `site-settings-center` 10：先通过站点控制弹层或桥分别给 a.test/b.test 写缩放/暗色/JS/静音/
  Agent 偏好/权限/记忆禁用 → `GET /settings/sites` 列出两行且徽标正确；过滤 `a.test` 只剩一行；
  `POST /settings/sites/clear {host:"a.test"}` 后 a 消失、b 保留；无 host 清除全部后 total=0；
  再次 GET 确认；设置页离屏快照（若 Settings 快照受限则用 `SiteSettingsOverviewView` 单页 fixture）。
- 静态：本地化覆盖、`check-routes.py`、`check-targeted.py`、`check-conventions.py`。
- 回归：`SettingsSearch` 跳转、`/privacy` 权限矩阵、`site-settings/clear` 旧桥端点。

**风险与回退**：清理误删覆盖——确认框写明「只移除站点覆盖，不删 Cookie/存储」；`SiteSettingsStore`
里 `cleanEmpty` 只在全空时删行，清理后缩放复位/持久化要复用既有函数避免残留空记录；权限规则
与记忆禁用是不同数据源，单个 Store 写入失败时汇总清理要继续其余并报告失败项。回退 = 隐藏 Settings
section（桥与 core 可留）即回原状态。

**依赖与顺序**：批 A；core 可独立先写；桥/E2E 与 UI 并行。**不改**备份格式与站点同步域。

---

## 二、Agent 基础

### ②-1 技能版本历史与回滚（P1）

**用户场景**：用户通过「从会话提炼技能」或手改 SKILL.md 迭代一个技能，改坏了（提示词、触发词、
vars/tools frontmatter），现在只能凭记忆改回去，或者从 Finder 找 `.md`。希望每次保存/更新都能
回看前几版、看差异、一键恢复，同时目录技能的附属文件不被误改。

**现状依据（PARTIAL / MISSING）**：
- EXISTS 技能目录与读写：`SkillStore`（`SkillStore.swift`）管理 `skills/*.md` 与目录 skill 的
  `SKILL.md`；`body(for:)`（`:629`）、`reload()`（`:396`）、`installFromURL`（`:594`）。
- EXISTS 编辑/提炼/更新：`AgentSkillEditorSheet`（`AgentSkillsView.swift:615`）保存时直接
  `markdown.write(to: target)`（`:733` 起）覆盖旧内容；`SkillCandidateStore.adoptDetailed` 在补丁
  采用时写一份 `skill-backups/<name>-<stamp>.md`（`SkillCandidateStore.swift:132-133,191-196`），
  但编辑器、导入、URL 更新都不备份；备份是平铺文件、无恢复入口、无保留上限。
- EXISTS 桥：`/skills/export`（`AutomationServer.swift:759`）、`/skills/file/write`（`:754`）、
  `/skills/import`（`:7396`）、`/skills/reload`（`:7348`）、`/skills/delete`（`:7394`）。
- MISSING 版本历史：0 命中 `SkillHistory|skill-history|SkillHistoryCore|skill.*versions|restoreSkill`。

**设计契约**：
- 纯逻辑 `SkillHistoryCore`（Foundation-only，进 harness）：
  - `snapshotName(skill:date:) -> String`：`<safeName>-<yyyyMMdd-HHmmss-SSS>.md`，sanitize 文件名，
    时间戳 UTC；同毫秒冲突加 `-2`。
  - `keepLast(_ entries: [Entry], limit: Int = 10) -> [Entry]` 淘汰最旧；`Entry { id, skillName,
    url, savedAt, bytes, contentHash }`。
  - `lineDiff(old:new:) -> [DiffLine]`（LCS 行级；输出 equal/insert/delete + 行号，供 UI 渲染；
    `maxLines` 截断标记，避免大段爆内存）。
  - `validateRestore(entry:currentName:directorySkill:)`（只允许同技能目录内、内容非空、
    不跨技能名）。
- Store：`SkillHistoryStore`（@MainActor ObservableObject）：
  - `historyDirectory = StorageRoot.directory/skill-backups/history/<sanitized-name>/`；
  - `snapshot(skillName:content:)` 在**所有写入路径**前调用：编辑器保存、`/skills/file/write`、
    `installFromURL` 更新、`SkillCandidateStore` patch 采用（保留旧 `skill-backups/` 平铺备份兼容）、
    恢复前；快照失败不阻止写但记日志/提示。
  - `versions(for:)` 按时间倒序；`prune(keeping: 10)`；`restore(entry:)` 读旧版 → 先给当前写快照 →
    写 SKILL.md（原子）→ `SkillStore.reload()`。仅单文件技能和目录技能的 `SKILL.md`；目录 skill
    的其他附件不版本化、不删除（恢复只改 SKILL.md）。
  - 旧平铺 `skill-backups/` 不动（兼容已有补丁备份），UI 只列新 history，不把旧文件误当新版本。
- UI：`AgentSkillsView` 行菜单/右键加「Version History…」→ `SkillHistorySheet`：左侧版本列表
  （时间/字节/当前标记），右侧 diff（插入绿/删除红/等宽行号），按钮「Restore This Version」
  （确认 + 说明会先备份当前）；空态「No saved versions yet」；三语 + AX id。
- 桥：`GET /skills/versions?name=` 返回 `{versions:[{id,name,savedAt,bytes,current}]}`；
  `GET /skills/versions/diff?name=&id=` 返回 `{diff:[{kind,line,text}], truncated}`；
  `POST /skills/versions/restore {name,id}` → `{ok, backedUp}`；`POST /skills/versions/snapshot`
  （E2E/手动打点，可选）。全部 `ep(...)`。

**实现拆解**：`SkillHistoryCore` + harness → `SkillHistoryStore` + 写入路径接线 → UI sheet →
桥 → E2E `skill-history` → 快照/目检。

**验收矩阵**：
- harness +12：快照命名/sanitize/同毫秒去重、保留 10 份淘汰、lineDiff 插入/删除/替换行号、
  大文本截断、restore 校验、目录技能仅 SKILL.md。
- E2E `skill-history` 12：`/skills/file/write` 写三版 → `GET /skills/versions` 三份倒序 →
  diff 命中改动行 → restore 第二版后 `/skills/file` 内容回滚且当前写入了新快照（versions+1）→
  超过 10 版淘汰最旧 → `/skills/candidates/adopt` 补丁采用前后各一份 → 目录 skill 只恢复
  SKILL.md、附属文件保留 → 桥 404/非法 id 被拒。
- 离屏快照/目检：`skillhistory` sheet（若快照注册方便）；否则 AX/数据路径验证 + 记录目检欠账。
- 静态：`check-routes.py`、本地化覆盖、`check-capture-actions`（工具名无新增）。

**风险与回退**：技能文件可能被外部编辑器直接改（不经 Store）——只有应用内写入和桥写入自动快照，
文档写明；快照过多占磁盘——每技能 10 份上限；目录 skill 恢复只改 SKILL.md 不碰 scripts；
恢复失败回滚不覆盖当前（先备份）。回退 = 忽略 history 目录，原文件仍在；删除 history 目录无影响。

**依赖与顺序**：批 A；core 先于 Store；所有写入路径接线需逐个搜索确认（编辑器/桥/URL 更新/patch/恢复）。

### ②-2 会话查找 2.1：正则 / 全词 / 字段筛选（P2）

**用户场景**：会话变长后想查 `Error: .*timeout` 或全词 `plan`（不要 `explain`），或只看工具结果/
只看标题；现在查找只做大小写不敏感子串（v0.9.24 虽扩了思考/引用/工具参数结果，但仍无正则/全词/
字段过滤）。

**现状依据（PARTIAL）**：
- EXISTS 查找核心：`AgentMessageSearch.search`（`AgentMessageSearch.swift:38-73`）按 content →
  reasoning → quoted → toolCall 子串匹配，返回 `Hit { messageID, field, snippet }`；`matches`/`archivedMatches`/
  `merged` 在（`:76-100`）。
- EXISTS UI/桥：面板查找条/归档命中区（`AgentPanel.swift:1201-1256`）；`/agent/find`（`AutomationServer.swift`）；
  `AgentHistoryListView` 跨会话搜索用 `ConversationStore.search`（`ConversationStore.swift:136-160`）。
- MISSING 选项：0 命中 `regex` / `wholeWord` / `fieldFilter` 相关查找开关。

**设计契约**：
- `AgentMessageSearch.Query`（Foundation-only）：`{text, mode: substring|regex, wholeWord: Bool,
  caseSensitive: Bool, fields: Set<Field>?}`；`compile(pattern:)` 拒绝非法正则（返回明确错误，不崩）；
  正则长度/回溯上限（pattern ≤200 字符 + 每消息字符上限，避免灾难性回溯简单检测嵌套量词或设超时
  阈值）；`snippet` 在正则/全词下同样返回命中上下文；`matches/search` 委托 Query 口径，旧调用默认
  保持 substring 行为不破现有 harness。
- UI：查找条加「Aa」「.*」「词」三个小 toggle（或等价 Menu），仅在打开时生效；归档命中同样按
  Query；非法正则提示条（不关闭查找框）；三语 + AX。
- 桥：`/agent/find` 增加可选 `mode/wholeWord/caseSensitive/fields` 参数，返回同 `hits` 结构 +
  `error`（非法 pattern）；`ConversationStore.search` 跨会话搜索也接受 `Query`（默认旧行为）。
- 字段筛选遵循 v0.9.24 扩展字段权重（正文/工具结果优先，reasoning/quoted/toolCall 次之）。

**验收矩阵**：harness +10（正则命中/分组编号、非法正则、全词、大小写、字段过滤、snippet 适配、
归档匹配一致）；E2E `agent-find` 扩展 +8（面板/桥正则 `Error: .*timeout` 命中、全词 `plan` 不命中
`explain`、字段仅工具结果、非法正则返回错误且旧查找仍可用）；目检查找条 toggle；本地化。

**风险与回退**：正则性能（限制 pattern 长度 + 每消息 TextKit 不参与，纯 Foundation 字符串索引；
超时保护可用简单长度/嵌套检测）；不改变默认行为（开关默认关）；旧桥字段缺省保持向后兼容。

**依赖与顺序**：批 C；core 与 UI 可并行；依赖 v0.9.24 的 Hit 字段结构。

---

## 三、浏览器 + Agent 融合

### ③-1 工作流 2.0：断言步骤 + 失败现场截图 + 运行历史（P1 · 旗舰）

**用户场景**：用户录了一个「登录后加载更多 → 检查是否真的出结果」的网页工作流，定时在离屏
webview 里跑。以前只能看到某步 `not found` 或 `ok`，不知道页面到底停在哪、结果对不对。现在能
在步骤里加入断言（页面出现「加载完成」/ 不含「失败」/ URL 包含 `/orders` / 某输入值等于…），
任何一步失败都会保存失败步骤、错误、整页截图，运行面板能回看最近几次结果与截图——工作流真的
可以无人值守。

**现状依据（PARTIAL / MISSING）**：
- EXISTS 工作流步骤：`Workflow.Step.Kind` 六种 `navigate/click/input/select/key/waitFor`
  （`Workflow.swift:39-40`）；`WorkflowLogic.isValid`（`:107-117`）。
- EXISTS 回放器：`WorkflowPlayer.run` 逐步骤 `perform` 返回 `(ok, message)`，失败 `break`
  （`WorkflowPlayer.swift:7-64`），只有 `StepResult { index, kind, ok, message }`，无截图/运行历史。
- EXISTS 编辑/插入：`WorkflowEditCore.inserted` 只允许 `.navigate/.waitFor/.key`（`WorkflowEditCore.swift:116-130`），
  `WorkflowStepEditorSheet` 插入菜单同样只有三类（`WorkflowStepEditorSheet.swift:73,352-362`）。
- EXISTS 面板：`WorkflowPanel` 只有 `@State results` 显示 "Last run"（`WorkflowPanel.swift:12,39-47`），
  `WorkflowRunSheet` 展示当前一次结果；重新打开面板即丢。
- EXISTS 桥：`/workflow/run`、`/workflow/run-offscreen`、`/workflow/edit` 等（`AutomationServer.swift:513-526`）。
- MISSING 断言/截图/历史：0 命中 `assert|WaitForText` 作为步骤类型；无 workflow run 存储键；
  `WorkflowPlayer` 无 `takeSnapshot`。

**设计契约**：
- 模型（`Workflow.swift`，全部 Optional 解码安全）：
  - `Kind` 增加 `.assert`。
  - `Step` 增加 `assertion: Assertion?`：`{type: String, expected: String?, selector: String?,
    caseSensitive: Bool?}`；类型词表：`text-present`、`text-absent`、`selector-exists`、
    `selector-absent`、`title-contains`、`url-contains`、`value-equals`。
  - `WorkflowLogic.isValid`：`.assert` 要求 assertion 非 nil 且 type 合法；`text-present/absent`
    要 expected 非空；`selector-*`/`value-equals` 要至少一个合法 selector；`title/url-contains`
    要 expected 非空；assert 步骤不要求 `sensitive`。
- 纯逻辑 `WorkflowAssertCore`（Foundation-only，进 harness）：
  - `evaluate(assertion:page: ) -> AssertResult { ok, detail }`，输入页面快照值
    `{text, title, url, elementExists: Bool?, values: [selector: String]}`（JS 侧只负责取原始值，
    判定在 Swift 纯逻辑，便于 harness 全覆盖）。
  - 文本匹配默认大小写不敏感、折叠连续空白；`caseSensitive` 选 true 才区分；文本上限 200k 字符。
  - `summarize(run:) -> {ok, passed, failed, failedIndex, failedKind, failedMessage, screenshotPath?}`。
  - `historyCap = 20`；截图保留最近 10 次失败（见开放问题 3）。
- 回放器：
  - `perform` 对 `.assert` 执行 JS 取页面快照（复用现有 `evaluateJavaScript`/`callAsyncJavaScript` 范式；
    selector 查询走 `document.querySelector` / `innerText`），按 `WorkflowAssertCore.evaluate` 出结果；
    返回 `message = "assert: text-present “加载完成” — ok/expected … found not"`。
  - 失败（任一步 fail，含 assert）：调用 `webView.takeSnapshot(with:)`（或 `WKWebView.snapshot` 异步 API）
    存 PNG 到 `StorageRoot/workflow-runs/<workflowID>/<runID>.png`，缩放到长边 ≤1600px；截图失败
    不改变 run 结果（记 `screenshotError`）。
  - `RunRecord`：`{id, workflowID, startedAt, durationMs, ok, results: [StepResult], screenshotPath?,
    trigger: manual|scheduled|offscreen}`；存 `WorkflowStore`（`desire.workflowRuns`，DiskStore JSON；
    每个工作流最多 20 条，整体上限 200 条；旧用户无键 = 空）。`StepResult` 增加 `assertionType?`/`detail?`
    或沿用 message；敏感步骤值绝不写入历史（只记 step id/index/message）。
  - `WorkflowStore.recordRun` / `runs(for:)` / `clearRuns(for:)`；定时/离屏回放（`WorkflowScheduledRunner`）
    同样记录 + 截图。
- 编辑 UI：
  - `WorkflowStepEditorSheet` 插入菜单加入 `.assert`；assert 行编辑：类型 Picker（三语 label）、
    expected 文本框、selector 文本框、大小写 toggle；展示「断言」图标；
  - `WorkflowEditCore.inserted` 允许 `.assert`（校验同上，仍然不许手工插入 click/input/select）；
    `WorkflowEditCore.updated` 支持断言字段；`WorkflowEditCore.valid` 同步。
  - 回放结果 `WorkflowRunSheet`：每步结果带断言详情；失败时显示截图缩略图 + 点击放大（Quick Look/预览 sheet）；
    历史记录列表（最近 20 条：时间/成功失败/来源/耗时/失败步），可点开查看与删除历史。
- 桥：`/workflow/edit` 的 insert/update 接受 `kind:"assert"` + `assertion`；`/workflow/run` 与
  `/workflow/run-offscreen` 返回 `runId/ok/results/screenshotPath?`；新增
  `GET /workflow/runs?id=&name=` 返回历史元数据（含 screenshotPath），`POST /workflow/runs/clear`
  （按 id 或 name 清空）。截图直接由 `screenshotPath` 读取，不经桥下载正文。
- 三语 + AX（断言编辑器字段/历史行动作）+ 离屏快照（workflow assertion editor / run history）。

**实现拆解**：`WorkflowAssertCore` + `Workflow` 模型/编解码 → `WorkflowEditCore` 校验/插入 →
`WorkflowPlayer` 执行 + 截图 + 历史记录 → `WorkflowStore` 历史存储 → 编辑/运行 UI → 桥 →
E2E `workflow-assert` + harness。

**验收矩阵**：
- harness +16：7 种断言各通过/失败；大小写/空白折叠；selector 缺失；非法 assertion 被 isValid /
  inserted 拒绝；旧无 assertion 步骤解码；历史 cap 20 / 淘汰；summary 统计；敏感值不落历史字段。
- E2E `workflow-assert` 18（本地 fixture 页，含按钮/延迟元素/文本/输入框）：
  1/. 合法工作流（navigate→click→waitFor→assert text-present）跑通 ok，`runs` 多一条 ok；
  2/. assert text-absent 失败：返回 ok=false、failedIndex、screenshotPath 存在且 PNG >0 字节、
  `runs` 记录含 screenshotPath；
  3/. selector-exists / selector-absent / title-contains / url-contains / value-equals 各自
  成功/失败断言；
  4/. 非法步骤插入（缺 expected/missing selector）被拒；
  5/. `/workflow/run-offscreen` 同样写入历史与截图；
  6/. 历史最多保留 20 条（seed/循环或直接评估 cap）；
  7/. 历史清空端点；
  8/. 敏感步骤值不出现在 `GET /workflow/runs` 返回或 run JSON；
  9/. 旧 `/workflow/list` 结构兼容（assertion 仅新字段）。
- 离屏快照：`workflowAssert` 编辑 sheet / run history sheet（若离屏登记可用）；三语覆盖；
  `check-targeted`、`check-routes`、`check-eval-registry`（若加 eval case E93）。
- 回归：`workflow-edit`（v0.9.21 3-1）与 `click-ledger`（v0.9.24）不破；legacy workflows 可读。

**风险与回退**：断言选择器/文本在新页面版本变化会 fail——这是特性，message 要写清「期望 vs 实际」；
截图可能含敏感页面内容——与工作流本身登录态一致，存本机 `StorageRoot/workflow-runs/`，不写日志
不传到桥响应（只给路径）；截图失败不把成功变失败；历史文件膨胀——每工作流 20 条 + 全局 200 +
截图保留 10 失败；旧工作流解码兼容（Optional assertion）。回退 = 不插入 assert 步骤即旧行为；
历史/截图目录可删除。

**依赖与顺序**：批 A（旗舰先写 core/model，再接 player/UI）。依赖 v0.9.21 工作流编辑器与
v0.9.24 点击账本草稿；与 ④-1 无关。

---

## 四、浏览器替人干活

### ④-1 任务运行历史 2.0：失败分类 + 提示词回看 + 重放（P2）

**用户场景**：定时任务 `nightly-report` 昨晚失败，通知说网络超时但重试后还是失败；打开运行历史
只看到一条错误截断，看不到实际投递的 prompt 与触发上下文，也没法用同一 prompt 重跑一次（只能
点 "Run now" 重走任务当前提示词——可能已被改过）。希望运行历史里能看分类建议/完整 prompt、
对某条历史记录「重放」，以及从记录直接复制/定位。

**现状依据（PARTIAL）**：
- EXISTS 运行记录：`AgentScheduler.RunRecord` 含 id/taskName/firedAt/finishedAt/status/success/
  error/attempts/prompt/output/catchUp/scheduledFor/tokens/model（`AgentScheduler.swift:655-678`）；
  存 `agent-task-runs`，最多 100 条（`:730-742`）。
- EXISTS 运行历史 UI：`AgentTaskRunsSheet`（`AgentTasksView.swift:1169-1265`）显示最近 20 条、
  状态/错误/输出（限 6 行）/尝试次数；无分类/无 prompt/无重放按钮。
- EXISTS 失败分类：`TaskFailureClassify.classify/diagnosisLine`（`TaskFailureClassify.swift`）已在
  失败通知里使用；运行历史没用它。
- EXISTS 重试/触发：`scheduleRetry`（`AgentScheduler.swift:929`）、`fireNow`（`:562`）、
  `triggerEvent(taskID:reason:context:)`（`:245`）、`recordRun`（`:733`）。
- MISSING 重放与上下文持久化：`RunRecord` 没有 `context`；0 命中 `replay|rerunRun|rerun` 任务级入口；
  桥 `/agent/tasks/runs/seed` 只有 seed（`:1051`）。

**设计契约**：
- 模型：`RunRecord` 增加 `context: String? = nil`（Optional，旧文件缺键安全）与
  `origin: String? = nil`（`schedule/event/chain/rerun/manual`）；`prompt` 已存在。
- 纯逻辑 `TaskRunHistoryCore`（Foundation-only，进 harness）：
  - `row(run:) -> {statusKind, category?, diagnosis?, promptPreview, canReplay}`；
  - `category` 委托 `TaskFailureClassify`；`canReplay = prompt 非空 && !isRunning`；
  - `replayPlan(task:record:) -> {prompt, context, note}`：优先用 record.prompt；缺失 fallback 到
    task.prompt（并标明 fallback）；context 原样带上。
- Scheduler：`rerun(recordID:) -> Result<UUID, RerunError>`：
  - 找 record 与 task；task 不存在 → error；正在运行 → error；构造新 RunRecord（新 id，
    `origin = "rerun"`，prompt/context 用 record 的），通过既有投递路径触发（同 `triggerEvent`/fireNow
    的 deliveryTarget 投递逻辑，复用不复制）；原 record 不改；返回新 runId。限制 1 分钟冷却避免连点。
  - 桥：`GET /agent/tasks/runs?name=&limit=` 返回既有 RunRecord 字段与分类（沿用现有 `/agent/actions`
    的输出口径，不额外增加泄漏面）；`POST /agent/tasks/rerun {runId}` → `{ok, runId}`；
    `POST /agent/tasks/runs/seed` 增加可选 `context/origin`；全部 `ep(...)`。
- UI（`AgentTaskRunsSheet`）：每条加失败分类 chip（`TaskFailureClassify.Category.title` + hint tooltip）、
  「Show Prompt」展开/收起（monospaced，复制按钮）、失败/成功都可点「Replay」→ 确认 alert
  「Replay will run this task again with the saved prompt; may repeat side effects」→ 调 store.rerun，
  刷新列表并在顶部提示新 run；显示 origin；无 prompt 的旧记录禁用 Replay 并 tooltip 说明。
- 三语 + AX；无新工具。

**实现拆解**：`RunRecord` Optional 字段 + `TaskRunHistoryCore` + harness → Scheduler rerun + record context →
桥 → RunsSheet UI → E2E `task-run-history` → 目检/快照。

**验收矩阵**：
- harness +8：分类映射（网络/审批/模型/上下文/工具/其他/空）；canReplay 条件；replayPlan prompt 优先/
  fallback；旧无 context/prompt 记录；row 摘要/截断；冷却。
- E2E `task-run-history` 10：seed 一条失败记录（含 error/prompt/context/origin）→
  `GET /agent/tasks/runs` 返回分类/prompt/origin；`POST /agent/tasks/rerun` 产生新 runId，投递到
  活跃会话并新增一条 origin=rerun 记录；原记录未改；不存在/空 prompt/运行中拒绝；冷却期拒绝；
  再 seed 后旧字段缺省解码 OK；面板离屏快照（若可）或 AX 断言。
- 静态：`check-routes`、本地化、targeted 登记、`check-capture-actions`（无新工具名）。
- 回归：`job-triggers`、`task-triggers`（既有 runs 行为）、`agent-tasks` 相关现有 tests。

**风险与回退**：重放会重复副作用（发信/提交）——必须确认框 + origin 标记 + 冷却；`RunRecord.prompt`
可能含用户敏感数据——仅本机落盘（既有行为），UI 展开需显式点；旧文件兼容 Optional；并发中拒放。
回退 = UI 隐藏 Replay（桥可留）。

**依赖与顺序**：批 B；先改模型/harness，再接 seed 桥/E2E；复用既有投递（TriggerCenter/AgentScheduler）
不新开通道。

---

## 五、VideoPro

### ⑤-1 视频片段导出 GIF / APNG（P1，v0.9.24 顺延收口）

**用户场景**：用户做了 6 秒调色/加字幕的片段，想发到聊天/文档当动图；现在只能导出 mp4/m4a 再找
第三方转 GIF。希望从时间线选范围直接导出 GIF（兼容性最好）或 APNG（全彩/透明），复用已调色的
合成结果与已有 GIF 编码器。

**现状依据（MISSING）**：
- EXISTS 合成与导出：`GradedVideoCompositor`/`VideoEditorStore.makeComposition` 生成 AVMutableComposition，
  `VideoExportEngine.export` 输出视频/音频（`VideoExportEngine.swift:31`、`VideoEditorStore.swift:2944`）；
  `VideoProCommands` 的 `export`/`exportsegments`/`exportpreset`（`VideoProCommands.swift:2470,2101,1960`）
  只有视频/音频容器；`VideoEditorStore` 无 animation 导出。
- EXISTS GIF 编码：`GIFEncoder.encode(frames:delays:to:ffmpeg:)`（`Features/Screenshot/GIFEncoder.swift:52-99`）
  转帧序列 → ImageIO GIF，可选 ffmpeg 两遍调色；`GIFPolicy` 延时工具；写 `.partial` 成功改名。
- EXISTS APNG 编码先例：ImagePro `FrameAnimationExport.writeAPNG`（`Features/ImagePro/FrameAnimationExport.swift:118-150`）
  用 ImageIO 多帧 PNG 写 APNG（loop/delay 属性），可直接复用写法/抽共享核心。
- MISSING 视频时间线 GIF/APNG：0 命中 `exportanimation|video.*apng|video.*gif` 于 VideoPro；
  无 UI 入口/命令/桥端点。

**设计契约**：
- 纯逻辑 `VideoAnimationExportCore`（Foundation-only，进 harness）：
  - `Format { gif, apng }`；`Plan { format, start, end, fps, maxWidth, loop, frameCount, frameDelay }`；
  - `plan(rangeStart:rangeEnd:timelineDuration:fps:maxWidth:loop:format:)` 校验：范围夹取到
    [0, duration]，start<end，时长 ≤30s，fps 5–30（默认 12），maxWidth ∈ {320,480,640,960}（默认
    640），frameCount ≤360，超限返回明确错误或夹取（按开放问题 6 拒绝对超限不静默截断）；
  - `frameIndices(plan:)`（按 fps 均匀取时间点，含首帧不含尾帧）；`fileExtension`；`delayCS`
    （GIF min 2 厘秒，APNG 用秒）。
- 渲染服务 `VideoAnimationExporter`（@MainActor/async）：
  - 用当前 `VideoEditorStore` 的合成（含调色/去闪烁/字幕/文字）生成 `AVMutableComposition` +
    `AVVideoComposition`（与 `VideoExportEngine` 同一条 `makeComposition` 路径），用
    `AVAssetImageGenerator(asset: composition)` 配置 `videoComposition` 逐时间点取 CGImage；
    归一化到目标宽度（CGImage 缩放），写入临时 PNG 帧；支持取消（Task cancellation）与进度。
  - GIF：交 `GIFEncoder.encode`（ffmpeg 可用则调色）；APNG：ImageIO 多帧 PNG 写文件（复用/抽取
    ImagePro 的 APNG writer 到共享 helper，避免两处逻辑漂移——保持 ImagePro 现有行为）。
  - 输出：GIF 为 `.gif`，APNG 为 `.png`（APNG 是 PNG 容器，沿用 ImagePro `FrameAnimationExport`
    的落盘约定；UI 上标明 APNG 格式）。不修改工程/片段；导出产物进 `exportHistory` + Jobs 台账
    `.media`（含格式/帧数/尺寸）；失败清理 partial。
- 命令/桥：VideoPro 命令 `exportanimation {format, path, start?, end?, fps?, maxWidth?, loop?}`
  （`VideoProCommands` 分发 + `ep(...)`/工具描述更新：`videoEditor` 动作清单里加 `exportanimation`；
  `video-pro-actions` 静态闸门）。UI：查看器导出菜单「Export Animation…」→ `VideoAnimationSheet`：
  格式 Picker（GIF/APNG）、范围（整个片段/自定义起止秒）、fps、宽度、循环（0=无限）、说明
  「无音频；GIF 256 色；APNG 全彩」、进度条/取消。
- 三语 + AX；测试 `tests/fixtures` 现有测试视频可用（ffmpeg 合成彩条/运动）。

**验收矩阵**：
- harness +10：plan 默认/夹取/拒绝（0 时长、>30s、fps 超界、宽度白名单、帧数超限）、frameIndices
  数量/首尾、delayCS/APNG delay、格式扩展名。
- E2E `video-animation-export` 12：用测试视频新建工程/加 clip → `exportanimation` GIF 出文件，
  读回帧数/尺寸/时长接近 plan 且文件 >0；APNG 出文件 ImageIO 读回多帧/像素非空；夹取范围
  start/end 生效；fps/宽度影响帧数/尺寸；超限被拒（命令返回 error 字段，沿用既有约定）；
  调色 clip 导出后颜色/去闪烁路径不崩（至少合成成功）；导出不修改工程；UI sheet 离屏快照；
  `video-pro-actions` 静态检查。
- 回归：`video-deflicker`、`video-export`、`video-audio-fx` 相关既有 E2E；`GIFEncoder` harness 不破。

**风险与回退**：GIF 调色/时间基（GIFEncoder 已有：ffmpeg 只管调色不管时间，不要直出 GIF）；
APNG 体积大——30s/960 宽限制 + 说明；AVAssetImageGenerator 对自定义 compositor 的兼容性需早做
spike（若某些滤镜/去闪烁在 image generator 不生效，降级为逐帧用 AVAssetReader 或直接用
GradedVideoCompositor 渲染路径；写进实现记录）；长视频/多轨渲染耗时可取消。回退 = 移除命令/菜单，
隐藏入口默认不可见。

**依赖与顺序**：批 C；先核实 AVAssetImageGenerator + 自定义 videoComposition 的 spike（半天），
再 core → exporter → command → UI → E2E。复用 `GIFEncoder` 与 ImagePro APNG 写入核心（可提前抽取共享）。

（⑤ 本版只列 ⑤-1；去隔行留候补池。）

---

## 六、ImagePro

### ⑥-1 图层堆栈自动对齐：旋转 / 缩放（P1，v0.9.24 顺延收口）

**用户场景**：拍同一天空/建筑的多张照片堆栈时，手持轻微旋转和变焦导致只有平移对齐不够，
叠出来星星/边缘仍糊。希望「对齐并堆栈」除了平移也估计小角度旋转与缩放，把每层变换校正后再
按均值/中位/最大/最小/最锐合成。

**现状依据（PARTIAL）**：
- EXISTS 平移对齐 + 堆栈：`LayerStackCore.align(base:layer:search:)`（`LayerStackCore.swift:52-110`）
  降采样灰度 ±24 像素穷举 SAD + ±2 精扫，返回 `Alignment { dx, dy, confidence }`；低纹理拒绝；
  `stackPixel`（`:113-140`）均值/中位/最大/最小/最锐；文档 `ImageEditorDocument.alignAndStackSelectedLayers`
  （`ImageEditorDocument.swift:1241-1330`）只把 canvas 坐标平移 `sx=x-shift.dx`，不改 rotation/scale；
  桥 `ImageEditorCommands.swift:2077-2087` `stack` op `align` bool；UI 入口同一动作。
- MISSING 旋转/缩放：0 命中 `alignRotation|alignScale|rotationScale|similarity`；`ImageLayerAlignCore`
  （`ImageLayerAlignCore.swift:1-100`）明确「旋转用 AABB 近似（不改 rotation/scale）」。
- 既有 `ImageEditorLayer` 有 rotation/scale/offset 字段（由 `ImageLayerAlignCore.frame` 可见）。

**设计契约**：
- 纯逻辑 `LayerStackCore.Transform { dx: Double, dy: Double, rotationDegrees: Double, scale: Double, confidence }`；
  `alignSimilarity(base:layer:search:maxAngle:maxScale:) -> Result<Alignment/Transform, AlignError>`：
  - 在降采样灰度（≤512）上做粗-精搜索：先角度步长 2°（−10…+10）中心缩放（围绕画面中心），
    再在最佳角度 ±1.5° 用 0.5° 与缩放步长 0.01 精修，最后 dx/dy 平移；使用插值采样（双线性）
    或变换后的 CGContext 重采样（纯 Swift 双线性采样，不依赖 CoreGraphics：在 `Gray` 上提供
    `transform(rotation:scale:dx:dy)` 纯数组实现，估计与测试共用）。
  - 角度/缩放搜索范围常量（maxAngle=10°, maxScale range 0.9…1.1），文本/低纹理拒绝
    （沿用 variance 阈值与 confidence）；最大迭代/采样点上限控制性能（例如 512×512 采样步长 4）。
  - 低置信度处理：full 失败先回退到既有平移对齐；平移也失败则返回 nil（沿用旧错误提示），
    不让原本能跑通的堆栈因新开关失败。
- 应用：`ImageEditorDocument.alignAndStackSelectedLayers(mode:align:transform:)`：
  - `transform=false` 完全走现有平移路径（兼容旧 UI/桥/测试）；
  - `transform=true`：对每层用相似变换（旋转/缩放围绕层中心，再平移 dx/dy）重采样到画布位图
    （复用 `ImageEditorRaster`/CGContext 绘制，带双线性插值），然后堆栈；结果新图层一次 undo。
  - 变换后若旋转/缩放接近 0/1 不做多余重采样；记录每层估计值进撤销标题/日志（不落盘文档）。
- 桥/命令：`image` 工具 `layer` op `stack` 增加 `transform?: bool`（默认 false 以兼容；或 `align:
  "full"` 兼容 `align:bool` 两种写法；优先保留 `align` bool + 新 `transform` bool）；返回每层
  `transform` 估计（dx/dy/rotation/scale/confidence）供 E2E 断言。
- UI：堆栈弹窗（现有「对齐并堆栈」入口，`ImageEditorCommands` 对应面板）加勾选「Also correct
  rotation & scale (up to ±10°, ±10%)」默认开；说明仅对选中像素层。三语 + AX。
- 测试 fixture 生成：纯 Swift/Foundation 合成带随机纹理的高斯/棋盘噪声图，旋转 3.5°/缩放 1.04/平移 +（24,−16）后验证估计误差（角度 ≤0.6°、缩放 ≤0.015、dx/dy ≤2px）；E2E 用命令在同一 fixture 上 stack 验证产出非空/尺寸/层数/undo。

**验收矩阵**：harness +14（平移兼容、纯旋转/纯缩放/组合、边界 ±10°/1.1、低纹理拒绝、置信度、
误差门限、sample 上限性能 <预算、transform=false 不变）；E2E `image-stack-autotransform` 10
（seed 图片文档含底层+转动/缩放图层 → `image` layer stack with transform:true 成功、返回变换近真值、
新层数+1、undo 恢复；transform:false 仍按旧平移；低纹理两纯色层返回错误；桥兼容旧 align:true）；
离屏快照/面板勾选；回归 `image-stack` 既有测试、`image-edit`。

**风险与回退**：旋转+缩放估计误收敛——粗扫多初值 + 置信度阈值 + 失败回退平移；性能（512×512×角度×
缩放×位移全穷举太重）——分步搜索（先角度+缩放用固定中心，再平移已有 SAD 小窗；采样步长 4，
最大评估次数封顶），目标 <1s；大画布只在降采样估计、应用全分辨率重采样；无 Bitmap 变化时
不重写。回退 = UI 勾选默认关/移除 transform 分支即旧平移。

**依赖与顺序**：批 D；core 与合成夹具先写；文档层重采样与桥/UI 后接；⑤-1 独立。

### ⑥-2 动图逐帧延时保留与导出（P2）

**用户场景**：从聊天保存的 GIF 每帧延时不同（有的 50ms，有的 200ms），导入为帧序列时被压成
统一「众数」帧间隔，再导出就变成均匀播放；另一个场景：手作帧动画想给部分帧更长停留（如 2s
的封面帧），现在只能所有帧同一时长。

**现状依据（PARTIAL / MISSING）**：
- EXISTS 导入解码保留原始 delays：`ImageTransforms.animatedFrames(from:)` 返回 `(frames, delays)`
  （`ImageTransforms.swift:204-234`）；但 `AnimatedFrameImportCore.plan` 只取 `modalDelay(delays)`
  统一时长（`AnimatedFrameImportCore.swift:16-45`），`ImageEditorDocument.importAnimatedFrames(_:frameDuration:)`
  （`ImageEditorDocument.swift:295-315`）只存 `suggestedFrameAnimationDuration`，无 per-frame delays。
- EXISTS 帧动画导出：`FrameAnimationCore.Plan` 只有 `frameDuration: Double`（`FrameAnimationCore.swift:24-31`），
  `delayCentiseconds(_:)` 单值（`:82-85`）；`FrameAnimationExport` 写 GIF/APNG 用单一 `plan.frameDuration`
  （`FrameAnimationExport.swift:91-150`）；`FrameAnimationSheet` 单一时长/循环（`FrameAnimationSheet.swift:9-90`）。
- MISSING 逐帧时长：0 命中 `frameDelays|delays:|perFrameDelay` 于 ImagePro 文档/导出；`FrameAnimationCore.Plan`
  无数组字段。

**设计契约**：
- 模型：`ImageEditorDocument.frameDelays: [Double]?`（Optional，旧工程缺键 = nil，表示统一时长）；
  `importAnimatedFrames(_ frames:delays:)` 保留每帧延时（夹取 0.02–10s；数量不匹配回退统一）；
  `suggestedFrameAnimationDuration` 保留（统一档默认值仍取众数）。
- 纯逻辑 `FrameAnimationCore` 扩展（Foundation-only）：
  - `Plan` 增加 `frameDelays: [Double]?`（nil = 用 frameDuration；入 plan 时校验长度 == layerIDs.count、
    每项 0.02…10 且有限，越界返回 `invalidDelay` 错误不静默钳制）；新增 `plan(..., frameDelays:)`
    重载保留旧 `plan` 签名；`delayCentiseconds(_ delays: [Double]) -> [Int]`；
  - 导出 `FrameAnimationExport`：GIF `GIFEncoder` 传每帧 delays（`delayCentiseconds`）；APNG 写入
    per-frame `kCGImagePropertyAPNGDelayTime`（`<dictionary>` 或每帧属性，按 ImageIO 多帧写法）；
    plan 校验/错误文案沿用。
  - 导入：`AnimatedFrameImportCore.plan` 保留 `frameDuration`（众数，统一档默认值）+ 新增
    `frameDelays: [Double]?`（仅当各帧有效且不全相同时给出；相同时 nil 走统一）；
    `ImageEditorSession` 把逐帧延时传入 `importAnimatedFrames`。
- UI：`FrameAnimationSheet` 增加「Use source timing」开关：文档有 `frameDelays` 时显示且默认开
  （旁注「Per-frame timing from import」），关闭则用统一时长 Picker（沿用既有控件）；无
  `frameDelays` 时不显示开关。三语 + AX。
- 桥/命令：`exportanimation`（ImagePro 已有 op）返回 `frameDelays?`/`uniform`；`image` 工具文档更新；
  `read` 状态回显 `frameDelayCount`/`uniform`。
- 测试：生成 3 帧延时 0.05/0.2/0.05 的 GIF fixture（或合成 APNG）→ 导入保留 → 导出 GIF/APNG 读回
  各帧 delay 与源匹配（GIF min 2cs 规则）；混合 uniform/per-frame 计划。

**验收矩阵**：harness +10（plan 校验/长度不匹配拒绝、delayCentiseconds 逐帧、modal/不同延时返回
frameDelays、相同延时 nil、旧 plan 默认统一、夹取）；E2E `image-animated-import` 扩展 +6（源 GIF
逐帧延时导入后 state 带 per-frame；exportanimation GIF 读回延时数组匹配；切换 uniform 后导出一致）；
回归现有 `image-animation` 9/9、`image-animated-import` 7/7；离屏快照/目检 sheet。

**风险与回退**：ImageIO GIF 延时厘秒取整/浏览器 <2 规则（沿用 `minDelayCentiseconds=2` 并测试）；
APNG 每帧属性 API 需要验证（用 CGImageDestinationAddImage 的每帧
properties 写 `kCGImagePropertyAPNGDelayTime`；正常放首帧前验证；ImageIO 逐帧延时确实不可写时，
GIF 仍支持逐帧、APNG 退回统一时长并在 UI 明示，不自写 chunk）；旧文档/旧导出兼容 Optional。
回退 = 忽略 frameDelays 即回统一时长行为。

**依赖与顺序**：批 D；与 ⑥-1 独立；可与 ⑤-1 共享 APNG/GIF 延时工具但先做 core。

---

## 七、办公能力

### ⑦-1 PDF 对比审阅（P1）

**用户场景**：合同第二版/报告修订版来了，用户想快速知道哪几页改了、改了哪些句子，而不是两篇
PDF 左右开着肉眼找。希望在 PDF 查看器里选「与另一份 PDF 对比…」：看到每页状态（相同/变更/
新增/删除）、变更页的并排文本差异（删除红/新增绿），并导出/复制 Markdown 差异报告；Agent 也能
调用对比工具处理两份文档。

**现状依据（MISSING）**：
- EXISTS PDF 读取/渲染：`PDFTextExtractor.extractText`（`PDFTextExtractor.swift:10-48`，支持
  maxChars/pages 范围）；`PDFWorkbenchModel` 基于 PDFKit 的页数/缩略图/搜索/注释/表单/压缩/涂黑/
  可搜索副本；`PDFViewerView.exportActions`（`PDFViewerView.swift:810-878`）没有对比入口。
- EXISTS 文本 diff 先例：修订 diff/工作流等有行 diff 思路，但无通用 PDF 对比核心；0 命中
  `PDFCompare|comparePDF|/documents/pdf/compare`。
- MISSING 页级配对/差异报告/UI/工具：无 `PDFCompareCore`；无 `comparePDFs` 工具名；
  `readPdf`（`BrowserToolProvider+DOMTools.swift`）不比较。

**设计契约**：
- 纯逻辑 `PDFCompareCore`（Foundation-only，进 harness）：
  - `Options { ignoreWhitespace: Bool = true, ignoreCase: Bool = false, maxPages: Int = 300 }`；
  - 输入每页文本 `[String]`；`normalizePage(_:options:)`；`lineDiff(old:new:)` 返回 `[DiffLine{kind:
    equal|insert|delete, oldLine?, newLine?, text}]`（LCS，行数上限/截断标记）；
  - `compare(aPages:[String], bPages:[String], options:) -> Report { pages: [PageDiff { index,
    status: same|changed|added|removed, aOldLineCount?, bNewLineCount?, diff: [DiffLine], summary }],
    summary { same, changed, added, removed, totalChangedLines } }`；
  - 页配对按 index（A/B 同 index 比较）；A 多出的页 = removed，B 多出的页 = added；不猜页移动
    （文档写明边界）；封面/页码变化即 changed 正常。
  - `reportMarkdown(report:titleA:titleB:) -> String`（每页 heading + diff 代码块，封顶长度）。
  - 文本抽取/渲染在 Service：`PDFCompareService.compare(aURL:bURL:options:) async -> Result`：
    用 `PDFDocument(url:)` 检查可读且未加密（locked 拒绝提示「Unlock first」）；按页 `page.string`
    上限（如每页 100k 字符、总 2M 字符、300 页）；在后台 detached 做 PDFKit 读取/比较（注意 PDFKit
    线程约束参照 `PDFBatchStore.swift:7` 注释：detached 任务内创建/使用/释放 document）。
- UI：`PDFViewerView` 导出菜单加「Compare with PDF…」→ NSOpenPanel 选另一份 PDF → `PDFCompareSheet`：
  标题 A vs B、摘要 chip（N same / M changed / +added / -removed）、左侧页列表（页号+状态色点）、
  右侧选中页并排/统一 diff 文本（删除红/新增绿，可复制）；底部「Export Markdown Report…」「Copy
  Summary」；关闭不改任何文件；可切换忽略空白/大小写。三语 + AX id。
- Agent 工具/桥：新增 `comparePDFs { a, b, pages?, ignoreWhitespace?, ignoreCase?, maxLines? }`（只读、
  无副作用）返回 Markdown/结构摘要（截断沿用 `readPdf` 同档上限 60,000 字符）；工具描述进
  `BrowserToolProvider+Definitions.swift`，同步 `tests/fixtures/tool-names.txt`（`check-capture-actions.py --fix`）、
  能力页自动生成；桥 `POST /documents/pdf/compare {a,b,...}` 返回 JSON report（摘要+页 diff，封顶）；
  `ep(...)` 更新。新增 eval E93：脚本模型调用 `comparePDFs` 并断言返回含变更页摘要；
  登记 `check-eval-registry` 与 `tests/agent-eval.py` CASES。
- 失败约定：不支持文件/加密/无文本（扫描件）明确 `Error:` / error 字段；扫描 PDF 文本为空时
  返回提示「no extractable text (OCR not applied)」，不静默当相同：report 附
  `textlessPages: [Int]`，空文本页照常按文本比较但 UI/摘要注明该页无文本（扫描件提示先 OCR）。

**验收矩阵**：
- harness +16：normalize whitespace/case；lineDiff 增删替换/空行/截断；页数不等 added/removed；
  status 分类/汇总；Markdown report 结构/截断；maxPages 拒绝；空页/textless 标记。
- E2E `pdf-compare` 14：用 Foundation/PDFKit 或现有 fixture 生成三份小 PDF（A 原文、B 改一句+加一页、
  C 少一页/加密用 PDFSecurity 生成）；`POST /documents/pdf/compare` A vs B 返回 changed/added 页与
  变更行；A vs C removed；A vs A all same；ignoreWhitespace 对仅换行/空格变化判 same；加密拒绝；
  E93 经假模型/脚本模型验证 `comparePDFs` 工具调用；报告导出 Markdown 含页标题/变更行；
  UI sheet 离屏快照（可加 panel fixture）；性能大文档 (300 页) 不崩/有上限错误。
- 静态：`check-routes.py`、`check-capture-actions.py`、tool-names fixture、本地化、targeted。
- 回归：`pdf` 既有 E2E（压缩/涂黑/安全/表单/OCR）、`docx-paragraph-ops` 等不受影响。

**风险与回退**：PDF 文本抽取顺序/断行差异导致噪声——提供忽略空白/大小写开关 + 报告明确 textless；
PDFKit 加密/损坏拒绝；300 页/2M 字符上限防内存 CPU；后台 detached 防主线程卡；只读不写文件。
回退 = 移除菜单/桥/工具（0 改原 PDF 的路径）；无数据迁移。

**依赖与顺序**：批 B；`PDFCompareCore` 先做（纯逻辑 + 合成页文本 harness），再 Service/桥/UI/工具；
可在 ③-1 之后并行做。

### ⑦-2 PPTX 图片裁剪（P2）

**用户场景**：演示文稿里插入的截图/照片有多余白边或想聚焦局部，用户希望在查看器里对某张图片
裁剪（不改原媒体文件、不重排布局），保存回新 pptx 或原地备份，Excel/Keynote 打开仍正常。

**现状依据（PARTIAL / MISSING）**：
- EXISTS PPTX 图片解析/替换：`PPTXImageCore` 解析 slide rels / `<p:pic>` r:embed（`PPTXImageCore.swift:16,35-45`）；
  `PresentationImageReplacer` 替换已有图片（只改 media/rels/Content-Types，不动 slide XML，
  `PresentationImageReplacer.swift:8-10,50-65`）；查看器缩略图右键「Replace Image…」
  （`PresentationViewerView.swift:229-266,607-619`）；`OFFICE-SUPPORT.md` 明确「仍不做图片裁剪」。
- MISSING `a:srcRect` 读写：0 命中 `srcRect|imageCrop|PPTXCrop`；`PPTXImageCore` 的 `ImageRef` 无
  crop 字段（`PPTXImageCore.swift`）。

**设计契约**：
- 纯逻辑 `PPTXCropCore`（Foundation-only，进 harness）：
  - `Crop { left, top, right, bottom: Double }`（每个值 0…0.49、四舍五入到 3 位小数、
    left+right ≤0.98、top+bottom ≤0.98，至少留 2% 可见）；`validate(_:)`；
  - `srcRectXML(_ crop:)` → `<a:srcRect l="…" t="…" r="…" b="…"/>`（OOXML 单位为 1/1000 百分比：
    `l="12500"` = 12.5%；转换函数四舍五入到整数并夹到 0…49000，写单测锁住）；
  - `read(xml)` 解析已有 srcRect 用于 UI 回显，无 = 0；
  - `apply(slideXML: pictureIndex: crop:) -> String`：只在该 `<p:pic>` 的 `<a:blipFill>` 内插入/
    替换 `<a:srcRect .../>`（位于 `<a:blip>` 后、`<a:stretch>` 前），保留其他字节；支持
    `<p:pic>` 多候选定位（index 与现有 `PPTXImageCore` 顺序一致）；不修改 `xfrm`/媒体。
- IO：`PresentationImageCropper`（或扩展 `PPTXImageReplacer`）：
  - 打开源 pptx（zip 解包到 temp），定位 slideN.xml，按 pic index 应用 `PPTXCropCore` → 重打包
    zip（复用 `PresentationImageReplacer` 的打包/校验路径）；
  - 输出：默认原地保存（与文字/结构编辑一致）：先复制 `.pptx.bak`，解包改 slide XML 后打到
    临时 `.pptx`，`unzip -t` + `PresentationReader` 回读校验通过才替换源文件；任一失败恢复原文件。
    桥 `inPlace?: bool` 默认 true，传 false 时写同目录 `<name>-cropped.pptx` 新文件。
- UI：`PresentationViewerView` 图片缩略图右键/点击菜单加「Crop Image…」→ `PPTXCropSheet` 四边
  数字输入（百分比 0–49，含现有 srcRect 回显）、图片预览（现有缩略图/按包内 media 加载），
  「Reset」清空 srcRect、Save；保存后重新读取文档并 flash 结果（含 backup 名）；只对 `pptx` 开放。
- 桥：`POST /documents/pptx/crop-image {path, slide, imageIndex, crop:{l,t,r,b}, inPlace?}` →
  `{ok, path, crop, backup?}`；`ep(...)` 文档；`readPresentation` 的 images 条目回显 `crop` 便于
  回读断言。Agent 工具侧本版不新增 edit op（桥/UI 先行），留作后续。
- 三语 + AX；离屏快照（`pptxcrop` sheet fixture）。

**验收矩阵**：harness +8（srcRect 读写单位/边界/对边和、插入位置、已有 srcRect 替换、多 pic
定位、无效索引、XML 特殊转义不碰、readback）；E2E `pptx-image-crop` 10（用测试 fixture 或
`PresentationWriter` 生成含两图页 → 桥裁剪 image 0 → 输出重读 srcRect 值正确、其他部件/第二图
未变、`.bak` 存在、`unzip -t` 成功、bad crop 被拒、reset 清除 srcRect、inPlace=false 新文件）；
回归 `presentation` 既有 E2E / `PresentationImageReplacer`；离屏快照；本地化/路由/工具夹具。

**风险与回退**：a:srcRect 单位/位置易错（1000×percent；PowerPoint/Keynote 打开验证不在 CI，
按 OOXML 规范 + XML 字段断言 + PresentationReader 回读）；只支持
矩形 `<a:srcRect>`，对已有 `<a:srcRect>` 覆盖保留其他属性（如 `stretch`）；加密/损坏 pptx 拒绝；
in-place 写前 `.bak`；`unzip -t` + 回读失败恢复 `.bak`。回退 = 删除菜单/端点，原文件未变（除非已
原地保存有 .bak 可恢复）。

**依赖与顺序**：批 C；复用 `PPTXImageCore` 的 pic 定位与 `PresentationImageReplacer` 打包路径；
core/xml 先做，E2E fixture 可用 `PresentationWriter` 生成。

---

## 贯穿 ⑧：可靠性与质量

### ⑧-1 v0.9.24 欠账 + 工作台回归收口（P0）

- **v0.9.24 欠账**（`ROADMAP-0.9.24-PLAN.md` 顺延/未做）：
  - E90/E91 可选评估用例（`check-eval-registry.py` 标 UNUSED）：要么补写成脚本模型用例（若无法
    稳定则从 registry 标豁免并说明），不占本版主题但需在收口前处理或显式延期。
  - ⑫-1 `.emlx`/OOXML 宏格式：`sidecar-e2e.py` / `email-extract-e2e.py` 未追加桥级断言——补
    emlx 正文/附件桥断言与 docm/pptm readDocument 路由断言。
  - 任务编辑器 sheet / 划词设置页 / 新 sheet 观感未成图——解锁/离屏可用时补快照或写明未验。
  - Website 0.9.24 发版日清单（待 v0.9.24 云端 release 完成后执行，见 ⑪）。
- **发版后 main 上的 Agent 工作台修复**（不在 v0.9.24 产物 `380ce353`，随本版发布）：
  - `5be02bd0` 工作台复用 `AgentWindowRoot`（去掉自绘顶栏/工具条）+ `66fcb7b3` 安全区 +
    `a7f62e03` 空态可滚动（矮窗输入栏不裁切）；补一个可重复的布局回归断言（AX/宽高检查）与
    CHANGELOG 条目，并在 `AGENT-HISTORY` v0.9.25 段记录「窗口高度不足会让空态挤压输入栏」教训。
  - 检查 `docs/AGENT-TESTING.md` / `ARCHITECTURE-DECISIONS.md` 是否需要补一条「工作台窄窗/安全区」
    规则（只补新通用结论，不改写历史）。
- **文档收口**：CHANGELOG Unreleased、WhatsNewCatalog 0.9.25（≥3 条三语）、ROADMAP 0.9.25 行、
  `OFFICE-SUPPORT.md`（PDF 对比/PPTX 裁剪）、`BRIDGE.md`、`DPP-PROTOCOL.md`（若 ⑩ 无变更注明）、
  `AGENT-HISTORY.md` v0.9.25。

---

## 可选轨道

### ⑩ DPP 持续完善

**本版盘点（2026-12-15）**：近版 DPP 能力已很完整——适配包导入/导出/验签/更新检查/健康降级/下载
规则/Studio 编辑校验/验证器（`DPPAdapterStore.swift:42-471`、`DPPAdapterVerifier.swift:8-37`、
`DPPSettingsSection.swift:333-352`、`DPPStudioSheet.swift:91,620`）都在；v0.9.24 的 forms 类型
提示已在核心里（v0.9.21 `bb7278fc`：字段类型透传 + `FormFillPlan.validationErrors`；`dpp-forms`
13/13）。`DPP-IMPLEMENTATION-STATUS.md` 二期里的 ⬜ forms 行是旧账。**结论**：本版无 DPP 核心
变更，不挤占七主题配额；只做一次状态文档勘误（把过期的 ⬜ forms 行按实际实现更新，并核对
`DPP-PROTOCOL.md` 与 `DPP-IMPLEMENTATION-STATUS.md` 的 v0.9.24 行）。

### ⑪ Website 定期更新（发版日清单）

- 发版当天（每个 tag）：`website/index.html` / `website/en/index.html` 版本号与下载链接/说明
  （`release.sh` 自动同步后复核 diff）；GitHub Release 资产名/大小/SHA256SUMS 与站点下载区一致；
  What's New 0.9.25 亮点（≥3 条与 `WhatsNewCatalog` 对齐）与产品页更新日志/截图（新 UI 选 1–2 张：
  工作流断言/运行历史、PDF 对比、站点设置总览）；FAQ JSON-LD / `tools/check_faq_sync.py`；
  sitemap 首页/`/en/` lastmod；`website/llms.txt` 版本行；`website/dpp/spec` 与 SDK 哈希（若
  DPP 文档改动则同步）；SEO/可访问性季度巡检若到期；部署（手工步）后线上 URL 复核版本号与下载
  HEAD/SHA。同时补做 v0.9.24 发版日清单（若尚未做）。

### ⑫ desire-tools（Rust 扩展）：OpenDocument 演示/绘图 `.odp`/`.odg` 提取

**用户场景**：用户收到 LibreOffice 导出的 `.odp` 演示或 `.odg` 绘图，交给 Agent `readDocument`
现在报不支持（分发只认 `odt`）；希望只读提取标题/页/文本（不执行宏、不写回）。

**现状依据（MISSING）**：
- Rust `crates/ext/extract/src/lib.rs:92-149` 的分发只有 `"odt" => odt(file)`；`odp`/`odg` 落入
  `other => unsupported document type`。
- Swift `DocumentText.supportedExtensions`（`DocumentText.swift:10`）与 `readDocument` 路由
  （`BrowserToolProvider+DOMTools.swift:3814-3815`）同样未列 `odp`/`odg`。

**设计契约**：
- Rust `extract`：
  - 新增 `odp(file) -> (text, slides)` 与 `odg(file) -> text`：zip 读 `content.xml`，用 quick-xml
    （现有依赖）按 `draw:page` / `presentation:page` 分页，抽 `text:p`/`text:h` 与表格单元格文本，
    跳过样式/注释/脚本/宏（`content.xml` 之外不读；不执行任何内容）。
  - `match extension`: `"odp" => ("odp", text, None, slides, None)`；`"odg" => ("odg", text, None, 0, None)`
    （先核对 `odt` 分支返回的 kind 字符串并保持一致；`slideCount` 字段复用现有 pptx 的同名字段）。
  - `spec.summary` 与不支持类型提示列表更新；crate 单测 +2（odp 两页 + odg 文本；空/损坏包报错）。
- Swift：`DocumentText.supportedExtensions` 加 `odp`、`odg`；`readDocument` 描述补两格式；
  `editDocument` 仍只接受 docx/pptx/xlsx（不放开写）；工具描述/能力页自动带出。
- 桥级测试：`tests/sidecar-e2e.py` +2（生成最小 ODP/ODG zip fixture → 调 sidecar 断言 kind/文本/
  页数）；Swift 侧补 `readDocument` 对两扩展名的路由断言（现有 document E2E 或桥手测）。
- `tests/fixtures/tool-names.txt` 工具名无新增（`readDocument` 已存在）；`DocumentText` 描述更新。

**验收矩阵**：crate 单测 +2（odp/odg 正常 + 损坏拒绝）；`scripts/check-rust.sh` 绿；推送后
`gh run list` 扫 CI；sidecar-e2e +2；Swift 读文档路由测试/桥手测；本地化无新 UI 文案（只有错误
字符串走 Rust 英文/映射）。

**风险与回退**：ODF 包变体（fodp 单 XML 不处理，只 zip ODP/ODG）；命名空间/分页标签差异——用真实
LibreOffice fixture（测试内 zip 构造）验证；加密/宏忽略；只读限制内存（沿用 text 截断/上限）。
回退 = 移除两个扩展名映射，旧格式不受影响。

---

## 贯穿（可靠性 / 可发现性）

- **每项随交**：Debug 零警告；Foundation-only 纯逻辑进 `tests/run.sh`（新文件同步 SOURCES）；
  定向 E2E 登记 `tests/targeted.json`（`check-targeted.py` 校验）；新增桥端点同步 `ep(...)`
  （`check-routes.py`）；新增/变更工具名同步 `tests/fixtures/tool-names.txt`
  （`check-capture-actions.py --fix`）与能力页描述；用户可见条目按需 `scripts/changelog.py add`
  写 `[Unreleased]`；`WhatsNewCatalog` 0.9.25 ≥3 条三语。
- **三语**：所有新文案（设置、sheet、错误、AX 标签）入 `Localizable.xcstrings` 并过
  `check-localization-coverage.py`；格式串参数顺序与英文一致。
- **无障碍**：新控件有 accessibilityLabel/AX identifier；关键按钮可 AX 驱动；离屏快照夹具命名
  可进 `/panel/snapshot`。
- **性能**：PDF 对比/视频 GIF/APNG/自动对齐/截图写盘都在后台或按上限（页数/帧数/分辨率/超时）
  运行；主线程不阻塞；长操作可取消；测试在封闭实例跑，不依赖前台。
- **持久化**：新字段全部 Optional + `decodeIfPresent`（`Workflow.Step.assertion`、`RunRecord.context/origin`、
  `ImageEditorDocument.frameDelays`、`FrameAnimationCore.Plan.frameDelays` 等）；旧文件缺键安全；
  写文件先 `.bak`；pptx 写后 `unzip -t` + 回读。
- **隐私与安全**：工作流失败截图/历史只落本机 `StorageRoot`、不写日志不传桥正文；任务重放需确认；
  PDF 对比只读不写源文件；技能历史只存文本内容；Rust 只读不执行宏；测试实例一律封闭实例。
- **文档**：规划稿状态回填；`docs/AGENT-HISTORY.md` v0.9.25；`docs/ROADMAP.md` 版本行与摘要；
  `OFFICE-SUPPORT.md`（PDF 对比/PPTX 裁剪/odp/odg）；`BRIDGE.md`（新端点）；DPP 状态勘误；
  `ARCHITECTURE-DECISIONS.md`/`AGENT-TESTING.md` 有新通用结论才补。

---

## 统一验证矩阵

| 条目 | harness（预估） | 定向 E2E / 评估 | 静态/人工 |
|---|---|---|---|
| ①-1 站点设置总览 | +10 | `site-settings-center` 10 | 设置页快照/目检、本地化 |
| ②-1 技能版本历史 | +12 | `skill-history` 12 | 历史 sheet 快照/目检 |
| ②-2 会话查找 2.1 | +10 | `agent-find` 扩展 +8 | 查找条目检、桥参数 |
| ③-1 工作流 2.0（旗舰） | +16 | `workflow-assert` 18 | 断言编辑器/运行历史快照、本地化 |
| ④-1 任务历史 2.0 | +8 | `task-run-history` 10 | 运行 sheet 目检、桥 |
| ⑤-1 视频 GIF/APNG | +10 | `video-animation-export` 12 | 导出 sheet 目检、`video-pro-actions` |
| ⑥-1 自动对齐旋转/缩放 | +14 | `image-stack-autotransform` 10 | 堆栈弹窗目检、旧 `image-stack` 回归 |
| ⑥-2 动图逐帧延时 | +10 | `image-animated-import` 扩展 +6 | 动画 sheet 快照、导出读回 |
| ⑦-1 PDF 对比 | +16 | `pdf-compare` 14、E93 | 对比 sheet 快照、`check-capture-actions` |
| ⑦-2 PPTX 图片裁剪 | +8 | `pptx-image-crop` 10 | 裁剪 sheet 快照、`unzip -t`/回读 |
| ⑧-1 欠账/回归 | — | 补 E90/E91、emlx 桥断言 | 目检记录、文档回填 |
| ⑩ DPP 盘点 | — | — | 文档勘误 diff |
| ⑪ Website | — | — | 发版日清单逐项 |
| ⑫ Rust `.odp/.odg` | crate +2 | `sidecar-e2e` +2 | `check-rust.sh`、推送后 CI 扫一眼 |
| **合计** | **+114 左右** | **约 110 项定向检查 + E93** | 本地化/路由/静态闸门每项过 |

**通用回归（每批/发版）**：`bash tests/run.sh`、`python3 tests/check-conventions.py`、
`tests/check-routes.py`、`tests/check-localization-coverage.py`、`tests/check-capture-actions.py`、
`tests/check-targeted.py`、`tests/check-eval-registry.py`、`tests/check-whatsnew.py`；
Rust 改动后 `bash scripts/check-rust.sh` 并在推送后 `gh run list` 看 CI。

---

## 批次与依赖

- **批 A（旗舰 + Agent/浏览器主线）**：③-1 工作流 2.0（core → model/edit → player/store → UI → 桥）、
  ①-1 站点设置总览、②-1 技能版本历史。
- **批 B（自动化 + PDF 主线）**：④-1 任务历史 2.0、⑦-1 PDF 对比审阅。
- **批 C（媒体 + Office）**：⑤-1 视频 GIF/APNG（先 AVAssetImageGenerator/compositor spike）、
  ⑦-2 PPTX 图片裁剪、②-2 会话查找 2.1。
- **批 D（图像 + Rust）**：⑥-1 自动对齐旋转/缩放、⑥-2 动图逐帧延时、⑫-1 Rust `.odp/.odg`。
- **收口（贯穿 ⑧⑨）**：⑧-1 v0.9.24 欠账与工作台回归、⑩ DPP 文档勘误、⑪ Website 发版日清单、
  What's New 0.9.25、CHANGELOG 未发布条目、ROADMAP/规划稿状态。

**依赖关系**：
- ③-1：`WorkflowAssertCore` + 模型 Optional 字段先于 edit/player；截图依赖既有 `WKWebView`
  snapshot；历史存 `WorkflowStore`；桥 `/workflow/run` 返回 runId 需更新 `tests/targeted.json`。
- ①-1：`SiteSettingsOverviewCore` 与四 store 只读聚合；清理动作复用各自 Store API。
- ②-1：`SkillHistoryStore` 依赖 `SkillStore.directory` 与 `StorageRoot`；写入路径接入编辑器/桥/URL/patch。
- ④-1：`RunRecord.context/origin` 解码安全先上；rerun 复用 `AgentScheduler` 既有投递。
- ⑤-1：先验证 AVAssetImageGenerator 带自定义 videoComposition 取帧（spike），否则改用
  `AVAssetReaderVideoCompositionOutput` 逐帧；GIF 复用 `GIFEncoder`，APNG 复用/抽取 ImagePro writer。
- ⑥-1：`LayerStackCore` 相似变换估计先于文档重采样；与 `ImageLayerAlignCore` 不混（后者是图层对齐
  UI 动作，不改 rotation/scale 语义）。
- ⑥-2：`FrameAnimationCore.Plan` 增延迟数组需兼容旧 `plan` 调用点；GIF/APNG 写回依赖 ImageIO
  逐帧属性验证。
- ⑦-1：`PDFCompareCore` → Service（PDFKit 后台）→ 桥/工具/UI；工具名 fixture 与 eval 登记同步。
- ⑦-2：`PPTXCropCore`（srcRect 单位/XML 插入）→ IO 打包（复用 `PresentationImageReplacer`）→ UI/桥。
- ⑫-1：Rust 改动 `cargo fmt` 会影响下游格式检查；推送后必须看 CI（clippy）。

---

## 发版闸门（按 2026-12-13 口径）

- **功能项验收在落地时完成**：只跑自己的定向检查 + harness，数字记进本稿。
- **调度前**：`scripts/release-gates.sh 0.9.25`（Release 增量零警告 + 冒烟，全自动约 8 分钟）→
  回执提交；`release.sh` 未见有效回执拒绝调度。
- **按需闸门**：本版改了工作流/任务会话路径（③-1/④-1/②-2）→ 点名 `--only 190,agentEval`；
  改了视频合成/导帧（⑤-1）→ 如涉及导出链路，按需 `--only 190`；改了 WebView 创建/页面生命周期
  才考虑 `--only perf`（本版不预判动创建路径，默认 not_run + 原因）。
- harness / Rust（fmt + clippy + 测试）/ What's New 由 `release.sh` 自带；本地化本版新文案多，
  必须 `check-localization-coverage.py`。
- Website 发版日清单（⑪）在发版当天逐项核；DPP 文档勘误（⑩）随收口提交。
- 只在用户说「发」之后调度；runner 固定 `xcode-27`；`gh` 用 `/opt/homebrew/bin`；不管道 watch。

---

## 落地汇总（2026-12-15）

**落地内容**：①-1 站点设置总览（Settings ▸ Sites + `/settings/sites`、`/settings/sites/clear`）；
②-1 技能版本历史（最新 10 份快照/行级 diff/恢复，`/skills/versions*`，卡片右键 Version History）；
②-2 会话查找 2.1（正则/全词/大小写/字段筛选，查找条 + `/agent/find` 参数）；③-1 工作流 2.0
（7 种断言步骤、失败现场截图、运行历史/清空、offscreen/scheduled 历史、值断言不回显敏感值，
`/workflow/runs`、`/workflow/runs/clear`）；④-1 任务运行历史 2.0（失败分类/prompt/context/origin、
按任务 60 秒冷却重放且先落 queued 记录，`/agent/tasks/runs`、`/agent/tasks/rerun`）；⑤-1 VideoPro
导出 GIF/APNG（`exportanimation` + 弹层 + 共享 APNG writer + GIF 循环次数）；⑥-1 图层堆栈相似
变换对齐（降采样粗搜 + 整幅精修 + 低置信度回退平移，UI Align & Stack 弹层，`image` layer stack
`transform:true`/`align:"full"` 返回 transforms）；⑥-2 动图逐帧延时（导入保留、GIF/APNG 写回、
Use source timing 开关、`uniform` 覆盖 + state 回显）；⑦-1 PDF 对比审阅（查看器 Compare with
PDF、PDFCompareCore/Service/Sheet、`comparePDFs` 工具 + E93、`/documents/pdf/compare`）；⑦-2 PPTX
图片裁剪（`a:srcRect` 读写、`.pptx.bak`、`unzip -t` + 回读校验、`/documents/pptx/crop-image`、
imageDetails 回显 crop、裁剪弹层）；⑫-1 Rust `.odp`/`.odg` 提取（按 draw:page 分页、跳过批注/脚本，
sidecar 桥级断言）；⑧-1 工作台矮窗修复收口（复用 AgentWindowRoot、空态 ScrollView；CHANGELOG +
AGENT-HISTORY 记录）；⑩ DPP 状态勘误（forms 字段类型已实装）；本地化 7699 键三语齐全；What's New
0.9.25（31 个版本记录、6 条三语亮点）；CHANGELOG `[Unreleased]` 12 条 Added + 1 条 Fixed。

**验收数字（落地时）**：
- ③-1 工作流 2.0：`workflow-assert` **17/17**；harness `WorkflowAssertCore` 16+ 项（含历史封顶/截图保留）。
- ①-1 站点总览：`site-settings-center` **14/14**；harness `SiteSettingsOverviewCore` 用例。
- ②-1 技能历史：`skill-history` **13/13**；harness `SkillHistoryCore`（命名/保留 10/diff/restore 校验）。
- ②-2 查找 2.1：`agent-find` **16/16**；harness `AgentMessageSearchV3`（正则/全词/大小写/字段/拒绝）。
- ④-1 任务历史 2.0：`task-run-history` **13/13**；harness `TaskRunHistoryCore`（分类/重放计划/冷却）。
- ⑤-1 视频 GIF/APNG：`video-animation-export` **16/16**（GIF/APNG 字节读回帧数/尺寸/延时/循环、范围夹取、调色路径、拒绝、本体未改、快照）；harness `VideoAnimationExportCore` 15 项。
- ⑥-1 自动对齐旋转/缩放：`image-stack-autotransform` **13/13**；旧 `image-stack` **8/8**；harness 相似对齐 16 项（平滑纹理误差门限/低置信度/采样上限/耗时）。
- ⑥-2 逐帧延时：`image-animated-import` **12/12**；旧 `image-animation` **9/9**；harness 逐帧延时 11 项。
- ⑦-1 PDF 对比：`pdf-compare` **15/15**；E93 登记（`check-eval-registry` 82 项）；harness `PDFCompareCore` 16 项。
- ⑦-2 PPTX 裁剪：`pptx-image-crop` **18/18**；harness `PPTXCropCore` 17 项。
- ⑫-1 Rust `.odp/.odg`：`cargo test -p desire-ext-extract` **41/41**（+2）；`sidecar` **60/60**（含桥级 odp/odg 断言）；`readDocument` 路由同步。
- 静态闸门：harness **7433/0**（本地化/格式/What's New/评估登记/动作表/工具夹具/约定/定向登记/路由全过）；
  最终 Debug 构建零警告（`BUILD OK (v0925n) warnings=`）。
- v0.9.24 发版后核对：tag/资产 SHA-256/`ditto -x -k` + codesign 通过；发布包 arm64 冒烟 **48/48**。

**未验 / 欠账 / 注意**：
- ⑧-1：E90/E91 维持 `check-eval-registry.py` UNUSED 豁免（会话 JSON / 任务 DAG 由桥 E2E 覆盖）；
  工作台矮窗布局已通过 AX 在 652/800 高度实测（空态 ScrollView）；未新增独立自动化布局脚本。
- 网站发版日清单（⑪）与最终 relaxation/发版闸门回执待用户说「发」后执行；v0.9.24 网站已同步。
- `190` / `agent-eval` / `perf` 按 2026-12-13 收窄口径按需运行；本版改动面以定向 E2E + harness 覆盖。
- PDFKit `page.string` 抽取时会归一空白，`ignoreWhitespace=false` 对普通空格/换行差异在桥级不可分辨；
  核心逻辑与 harness 保留该选项语义。
- PPTX 裁剪只支持矩形 `<a:srcRect>`（保留其他属性），不裁剪媒体字节；PowerPoint/Keynote 人工打开未在 CI 验证。

---

## 附：版本验收记录模板（发版后填）

- 分支/提交：
- 发版提交/构建号：
- 云端 run：
- tag/资产/SHA-256：
- harness：
- agent-eval（E..）/定向 E2E（逐区数字）：
- 190 / 冒烟 / perf（回执逐项；`not_run` 的写原因）：
- clean build：
- 未跑项与原因：
- 裁剪项与原因：
- Website 清单与部署：

---

## 附：候补池（本版不做，下一版从这里取）

| 候选 | 状态 | 证据 | 量级 |
|---|---|---|---|
| 纯文本缩放（只放大文字） | MISSING | 只有 `pageZoom` + 最小字号；WebKit 公开 API 无 textZoom | M |
| 会话查找 2.2 / 归档浏览页 | PARTIAL | 2.1 若落地后仍有筛选/时间范围需求 | S–M |
| 工作区全文搜索工具（`searchFiles`） | MISSING | 有 `listDirectory` 递归/glob，无内容 grep 工具（`Definitions.swift:112`） | S–M |
| 任务触发条件表达式（webhook JSON 字段过滤等） | MISSING | `TaskTrigger` 只有 folder/deeplink/feed/webhook + feed 关键词（`AgentScheduler.swift:84-115`） | M |
| 通知历史中心 | MISSING | `ProactiveNotificationStore.heldLines` 仅内存（`:25-36`）；AgentInbox 是当前收件箱 | S–M |
| 应用内评估运行器 | PARTIAL | 只有夹具导出；运行器在 `tests/agent-eval.py` | M |
| 去隔行 | MISSING | SDK 无公开 deinterlace CI 滤镜；AVPlayerItemTrack 仅播放层 | M |
| 视频防抖 | SPIKE 未过 | 估计器不可靠；已知轨迹 74.9% | L（重做） |
| 嵌套序列 / 10-bit HDR | MISSING | `TimelineCore` 无嵌套序列/HDR 字段 | XL / M–L |
| 动图 WebP 逐帧写出 | 平台限制 | ImageIO 无动图 WebP 目标类型（`FrameAnimationCore.swift:15-16` 实测） | M（需自写容器/编码） |
| 内容识别填充升级（PatchMatch） | PARTIAL | 相邻矩形克隆（`ImageEditorRaster.swift:1484-1505`） | L |
| DOCX 域代码 / 文本框编辑 | PARTIAL | 明确只读（`DocxParagraphCore.swift` 边界）；本版不做 | M–L |
| 表格大表 >5000 行 | PARTIAL | 硬上限 5,000×100（`SpreadsheetViewerView.swift:173-200`） | M–L |
| PDF 对比图像/版面级 diff | PARTIAL | 本版 ⑦-1 只做文本级；像素/版面比对留此 | L |
| PDF 内容流级涂黑 | PARTIAL | 整页栅格化（`PDFSecurity.swift:82-113`） | L–XL |
| 白板自由画布 | MISSING | 有序块列表（`WhiteboardSpec.swift:4-10`） | L |
| 扩展商店 / 真 Service Worker | PARTIAL | 本地导入 + 常驻 webview | XL / L |
| 剪贴板触发 | 不排 | macOS 15+ 程序读剪贴板会弹粘贴确认 | S + 设计 |
| 视频 GIF/APNG、自动对齐旋转缩放 | 本版 ⑤-1/⑥-1 | 已排 | — |
| PDF 对比、PPTX 图片裁剪 | 本版 ⑦-1/⑦-2 | 已排 | — |
| 站点设置总览、技能历史、任务历史 2.0 | 本版 ①-1/②-1/④-1 | 已排 | — |
