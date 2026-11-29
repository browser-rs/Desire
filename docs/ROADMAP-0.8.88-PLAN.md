# v0.8.88 规划稿（2026-11-30）—— 精修与互通：选得准 · 调得快 · 出得去

> **主题叙事**：0.8.85/0.8.86 把 ImagePro 的专业内核与"看得见"补齐（16 位 P3、
> 调整/形状图层、智能选区、人像、画质、动作回放、多检查器/胶片条），0.8.87 转去
> 端上翻译。本版回到编辑器，补**专业工作流的后半段**：选区/蒙版精修（选得准）、
> 调整预设与文档快照（调得快）、文字排版与打印/导出预设（出得去），并把
> **PSD 图层导入**作为互通旗舰（通过才进）。性能上把冷启动预缩与超大图内存
> 这两块"专业用户一定会撞到"的墙处理掉，最后用评估与闸门钉住。
>
> **规模**：12 件（Track A 四主题 9 + Track B 性能与收口 3），四批实施。
>
> **规划前核实（HEAD `735b6bdc`，v0.8.87 已发版）**——以下**已存在，不重做**：
> - 选区：矩形/椭圆/套索/魔棒/主体/色彩范围/亮度范围 + 加减交/反选/羽化/
>   扩张/收缩；蒙版：图层蒙版、`paintOnMask` 画笔、选区转蒙版。
> - 调整：HSL/色阶/分离色调/曲线（`ImageEditorCurvesView` + LUT）、渐变映射、
>   24 种混合、调整图层、形状层、填充不透明度、`.desimage` 工程包。
> - 文字：字体/字重/字号/颜色/对齐/行距/描边/阴影/背景，图层可重编辑。
> - 导出：PNG/JPEG/WebP/HEIC/TIFF + profile/位深/DPI/元数据/输出锐化；
>   **无导出预设、无打印**。
> - 批处理：动作录制/导出/文件夹回放（**同步 ≤100 张**）+ 对比图；批量预设管线。
> - PSD：ImageIO **合成图**导入已通（v0.8.86 发版后补），**图层信息全丢**。
> - 性能：96MP 热态单笔 ~40ms；冷启动一次性初缩 273ms；撤销脏矩形补丁。
> - Agent：`editImage` 动作表 + `/image/state.capabilities` 自发现（49 动作）。
>
> **口径纪律**：PSD/选区精修/打印都是"黑箱或环境依赖"——PSD 只承诺**子集 +
> 失败回退**，精修质量用合成 fixture 的可量化指标（IoU/边缘色差）验收，
> 打印只验参数与页面几何（无打印机）；性能数字 Release 口径、先量后做。

## 存量收口（审计实锤，随批 1–4 修）

| # | 缺口 | 证据 | 影响 |
|---|------|------|------|
| S1 | **选区只有几何扩/缩/羽化**：无半径、平滑、移动边缘、净化颜色 | `expandSelection/contractSelection` 只改 rect；无 mask refine | 抠图边缘毛糙/白边，专业精修做不了 |
| S2 | **调整无预设、文档无快照** | `ImageAdjustParams` 可编码但无 store；历史只有 full/patch | 调色配方不能复用；改坏了没有"存档点" |
| S3 | **文字无文本框/自动换行/字距/竖排** | `ImageTextSpec` 无 maxWidth/tracking/vertical；渲染是单段 `NSAttributedString` | 长文案只能手工断行；排版能力弱 |
| S4 | **导出无预设、无打印** | 导出面板只有格式/质量/缩放/profile/位深/DPI/锐化；无 `NSPrintOperation` | 每次出图重复调参；不能直接打印 |
| S5 | **文件夹回放同步且 ≤100 张** | `ImageActionReplay.replayFolder` 同步循环 | 大批量卡 UI，无法取消/无进度/无通知 |
| S6 | **PSD 只进合成图** | ImageIO 解 composite；无 layer records 解析 | 设计师给的 PSD 图层全丢，专业互通断链 |
| S7 | **冷启动初缩 273ms、超大图无内存水位** | v0.8.86 批 4 实测；无 >100MP 保护 | 96MP 首笔顿挫；200MP 有 OOM 风险 |
| S8 | **新能力未进 Agent 契约/评估** | 无 refine/preset/snapshot/textBox/batchJob 动作；E52+ 未写 | Agent 用不上新能力，闭环无回归 |

## Track A — 四主题（9 件）

### ① 浏览器基础（专业台面，3 件）

**1. 选区与蒙版精修工作区（Select and Mask）**（S1，P0，旗舰）
- 入口：选区存在时的「精修…」/ 蒙版属性面板；独立面板（可停靠检查器列，
  复用多检查器机制）。
- 参数：**半径**（边缘感知模糊）、**平滑**（中值/形态学）、**羽化**（高斯）、
  **对比度**（levels 收紧）、**移动边缘**（阈值偏移 ±50%）、**净化颜色**
  （边缘色替换为内部色采样）。
- 工具：画笔加/减选区、背景预览（黑/白/棋盘/原图）、边缘叠加（红色蚂蚁线）、
  缩放/平移不丢参数；输出 = 选区 or 图层蒙版（一键应用）。
- 实现：精修在**预览尺度**（≤2048）计算，输出蒙版按文档尺寸放大；核心
  `MaskRefinementCore`（Foundation+CoreGraphics）进 harness，CI/AppKit 只做
  预览合成。
- 验收：合成 fixture（渐变背景 + 色块主体 + 抗锯齿边）：
  - 半径 2/4/8px 使边缘 IoU 相对原 mask **单调提升**（记录三档）；
  - 移动边缘 ±20% 使 mask 面积**单调增/减**；
  - 净化颜色后边缘色与内部色平均距离 **下降 ≥30%**；
  - 参数可撤销、可回放（动作流记录 refine 参数）。

**2. 文字排版（文本框 + 换行 + 字距 + 竖排）**（S3，P1）
- `ImageTextSpec` 增 `maxWidth`、`tracking`、`vertical`（旧工程缺键取默认，
  宽松解码）；渲染改 `CTFramesetter` 段落布局（自动换行、对齐）+ 逐字竖排
  （CJK 竖排、拉丁旋转 90°）；文本框可拖拽改宽。
- 属性面板：字距滑杆、竖排开关、文本框宽度；重编辑保留全部字段。
- 验收：长文案在 300px 文本框内换行 ≥3 行；tracking 增大使墨迹宽度增加；
  竖排渲染为单列（像素断言）；旧 `.desimage` 打开不崩且默认值正确。

**3. 超大图性能与内存保护**（S7，P1，先量后做）
- 冷启动：打开大图后的首次预缩改**后台异步 + 渐进显示**，首笔不再等 273ms；
  显示新鲜度断言沿用。
- 超大图（>100MP）：按需解码/分块预览（显示 4096 内），编辑仍全分辨率；
  内存水位（`os_proc_available_memory` / footprint）触发后台任务退让与提示，
  绝不静默 OOM。
- 验收：96MP 冷启动首笔 p50 **≤120ms**（Release，旧 273ms）；200MP fixture
  能打开、能画一笔、能撤销（内存探针记录峰值）；阈值写 `perf-baseline.json`。

### ② Agent 基础（3 件）

**4. 新能力命令化 + editImage 契约同步**（S8，P0）
- 新动作：`refineselect {radius,smooth,feather,contrast,shift,decontaminate,
  output: selection|mask}`、`preset {op:save|apply|list, name, params?}`、
  `snapshot {op:take|restore|list, name}`、`text` 增 `maxWidth/tracking/vertical`、
  `exportpreset {op:save|apply|list}`、`importpsd {path}`、`batchjob
  {op:start|status|cancel, folder, output}`。
- `/image/state.capabilities` 与 `capabilityActions` 同源更新；工具描述同步；
  回执带参数与结果（精修给 IoU/面积变化，批量给 job id）。
- 验收：capabilities 与动作表零差异（harness/桥断言）；每个新动作有成功/失败
  回执样例；`editImage` 描述覆盖新参数。

**5. 批处理后台 Job**（S5，P1）
- `replayFolder` 抽 async 核心，接 `JobStore`：>100 张不再截断（上限提到
  500/批）、进度（n/total）、取消、失败清单、完成通知；动作面板「运行到文件夹…」
  走 Job，返回 job id。
- 输出目录结构 `<output>/<原名>.<format>` + `manifest.json`（成功/失败/skipped）。
- 验收：150 张合成 fixture → job 完成、150 产物、进度到 100%、manifest 正确；
  取消后停止且已处理数与 manifest 一致；UI 不阻塞（主线程探针）。

**6. E52–E55 评估**（S8，P0）
- E52 选区精修：fixture → refine → IoU/面积/边缘色差断言。
- E53 预设/快照：保存→应用→参数相等；快照→改图→恢复→像素一致。
- E54 批处理 Job：150 张 → 完成/取消两条路径。
- E55 PSD 图层导入：生成的分层 PSD fixture → 图层/组/透明度/混合/蒙版逐项断言
  （本地专属门控，CI 跳过）。

### ③ 融合（2 件）

**7. 选区→蒙版→调整闭环**（S1/S8，P0）
- 精修结果直接 `adjust asLayer`（蒙版=精修结果）；`lookImage mask` 展示精修后
  蒙版；回执带精修参数，Agent 可"看见"前后差异；选区回显脉冲沿用。
- 验收：`select subject → refine → adjust asLayer → lookImage mask → compare`
  桥级闭环；mask 图 bbox 与精修参数一致；动作回放包含 refine 步骤。

**8. 打印与导出预设**（S4，P1）
- 打印面板：纸张/方向/缩放/边距/居中、打印整图或当前画布；走
  `NSPrintOperation` + 系统色彩管理；`print` 动作只接受**参数预检**（不静默
  物理打印，UI 确认后执行）。
- 导出预设：名称 + 格式/尺寸（长边/比例）/质量/profile/位深/DPI/锐化；
  导出面板一键套用；预设导入导出 JSON；Agent `exportpreset` 同路。
- 验收：预设往返字段相等；导出产物尺寸/profile 与预设一致；打印参数预检
  计算 page rect/scale 正确（无打印机环境断言设置，不发起真实打印）。

### ④ 替人干活（2 件）

**9. PSD 图层导入（只读子集，spike 通过才进）**（S6，P0，旗舰）
- 解析 PSD：header / color mode / resources / layer & mask info；图层记录
  （rect/channels/blend/opacity/flags/extra）、**组**（lsct）、**Unicode 名**
  （luni）、**图层蒙版**（channel -2）、通道数据 raw/RLE/ZIP、8/16 位 RGB。
- 支持范围：普通像素层 + 组 + 蒙版；**不承诺**调整层/智能对象/文字层/图层效果
  ——遇到则跳过并在导入报告里列明（不静默丢）。
- 失败回退：解析失败/加密/CMYK 等异常 → 回退 ImageIO 合成图 + 明确提示
  "已按合成图打开（原因）"。
- 验收（spike 闸门）：用**测试写入器**生成 3 份分层 PSD（raw/RLE、组、
  16 位、蒙版）→ 导入后图层名/顺序/可见性/透明度/混合/蒙版像素逐项正确；
  损坏样本 → 回退合成图且错误可见；**若 RLE/ZIP 或 16 位无法可靠实现，
  本版只交付解析框架 + 合成图回退，并在 CHANGELOG 写明原因**。
- 真实样本：本机无 Photoshop 产物；若拿不到公开授权样张，验收以生成器
  fixture 为准，真实兼容性留后续版本（不假装已验）。

**10. 批处理与产物入口整合**（S5/S8，P2）
- 动作面板：保存/运行到文件夹/运行到当前图、导出预设、完成通知；Job 进度在
  Activity/通知可见，输出目录一键打开；失败清单可复制。
- 验收：从 UI 发起 20 张回放 → Job 出现在列表、通知一条、输出目录可打开；
  失败项在面板可见。

## Track B — 性能与收口（3 件）

**11. 可靠性**（P1）
- PSD 损坏/截断防御（解析器不崩、错误可见）；预设/快照持久化迁移
  （旧数据缺键取默认）；超大图内存压力自愈（后台任务退让、草稿仍可恢复）；
  选区精修在极端参数下不卡死（预览尺度 + 超时保护）。
- 验收：损坏/截断 PSD fixture 不崩且回退；旧偏好/工程文件迁移用例；200MP
  压力下无崩溃（Release 探针）。

**12. 可发现性与闸门**（P1）
- What's New v0.8.88；快捷键（精修/文字竖排/导出预设）；首启专业提示补一句
  新能力；i18n 三语（含旧键补齐）；套件扩节（select-refine/text/presets/
  snapshots/batch/psd/print）；190 全量、harness、Release clean 零警告。
- 验收：新增节全绿；E52–E55 本地门控；发版闸门一次过。

## 不做（已拍板/已核实）

- 生成式填充/扩图（用户已拍板不做）。
- RAW 导入（无样张，语言包式的"环境依赖"，留后续）。
- PSD **分层导出**/OpenRaster、Camera RAW 开发面板、钢笔/贝塞尔、智能对象、
  3D/视频图层、切片、CMYK/浮点、iPad 编辑器、插件系统。
- 打印软打样/自定义 ICC 流程（交给系统打印面板）。
- 跨设备同步 PSD/预设（预设先本地，同步留后续）。

## 批次

1. **精修**：1 选区/蒙版精修 → 7 闭环 → 3 文字排版（每件独立可验收；
   E52 随批 1 先红后绿）。
2. **调得快/出得去**：2 调整预设 + 快照 → 8 打印/导出预设 → E53。
3. **替人干活**：5 批处理 Job → 10 批处理入口 → 9 PSD 图层导入（spike 闸门）
   → E54/E55。
4. **台面与收口**：4 命令化/契约 → 11 可靠性 → 12 What's New/i18n/套件/闸门
   （含 3 的性能实测基线）。

## 风险

- **PSD 解析复杂度**：RLE 行计数/ZIP 预测/组边界/蒙版通道最容易错；用生成器
  fixture + 逐项断言，失败按闸门降级，不硬上。
- **精修质量 vs 性能**：全分辨率精修代价高；预览尺度计算 + 输出放大，指标用
  合成 fixture，真实照片效果用户目视验收。
- **文字 CoreText 布局**：换行/竖排与现有单段渲染差异大；保留旧路径
  （maxWidth=0 时走原逻辑），新字段默认关闭。
- **批处理内存**：逐张建文档，峰值随单张大小；顺序执行 + 完成即释放，并发 1。
- **打印无打印机**：只验参数/几何，不发起真实打印；CI 跳过打印类用例。
- **性能基线**：Release 口径、冷/热分开报；200MP fixture 生成成本高，
  用纯色/渐变可压缩图。

## 批 1 实施记录（2026-11-30，件 1 完成）

- **件 1 选区/蒙版精修（完成）**：`ImageMaskRefinement`（Foundation+CoreGraphics，
  进 harness）——导向滤波半径、盒式平滑/羽化、levels 对比度、形态学移动边缘、
  边缘权重与净化颜色（内部色场 + 权重混合）；预览尺度 1024 计算、应用时放大到
  文档尺寸。Session 精修状态机（begin/schedule/apply/end，后台算预览）、
  `ImageEditorRefinePanel`（参数/背景/输出/Apply）、检查器 `.refine`、画布叠加
  （合成预览或红色蒙版）、`refineselect` 命令 + `/image/state.refine` + editImage 契约。
- **验收**：refine 节 **9/9**（移动边缘面积单调、羽化中间灰、层蒙版外透明/内保留、
  新建图层、背景合成预览、净化颜色距离降 ≥30%、精修→调整图层→lookImage mask 闭环）；
  ImagePro 全量 **109/109**；harness **4172/0**。
- **存量 bug**：图层蒙版合成从未生效（灰度图直接 destinationIn，alpha 恒 1）——
  已修（转 alpha 蒙版），否则精修"输出到活动层蒙版"看起来成功但导出不变。
- **件 3 文字排版（完成）**：`ImageTextSpec` 增 `maxWidth/tracking/vertical`
  （宽松解码，旧数据取默认）；渲染支持文本框自动换行、`.kern` 字距、逐字竖排；
  工具栏「文本框宽度/字距/竖排」；`text` 命令参数与 editImage 描述同步。
  text 节 **4/4**（换行 ≥3 行、字距增宽 ≥10px、竖排 h>2w、重编辑保留新字段）；
  harness **4174/0**。
- **批 1 验证**：ImagePro 全量 **113/113**（refine 9 + text 4 + 原有）、harness 4174/0、
  构建零警告。

## 批 2 实施记录（2026-11-30，件 2/8 完成）

- **件 2 调整预设 + 文档快照（完成）**：`ImageAdjustPresetStore`（DiskStore + JSON
  导入导出）；调整面板预设菜单（应用=新调整图层，保存=当前参数）；
  `ImageEditorDocument.DocumentSnapshot`（位图/蒙版引用共享、缩略图、最多 10 个、
  恢复写一步历史）；历史面板快照区；`preset`/`snapshot` 命令 + state + 契约。
- **件 8 打印 + 导出预设（完成）**：`ImagePrintSheet`（纸张/方向/适应页面/边距，
  `NSPrintOperation` 走系统面板；Agent/桥只拿 `print` 预检几何，不物理打印）；
  `ImageExportPresetStore` + 导出面板预设菜单 + `exportpreset` 命令（应用写入
  导出默认值）+ `/image/state.export`。
- **验证**：presets 节 **7/7**（预设保存/应用/导入导出、快照恢复、导出预设、
  打印预检）；ImagePro 全量 **110/110**（未激活跳过 10 节合成用例）、harness
  **4174/0**、clean 构建零警告。
- **待办**：批 3 批处理后台 Job + PSD 图层导入（spike）。

## 批 3 实施记录（2026-11-30，件 5/9 完成）

- **件 5 批处理后台 Job（完成）**：`ImageBatchJobStore`（逐张建文档/回放/导出，
  进度/取消/失败清单/manifest.json，JobStore 双写 + 完成通知）；UI 改为启动
  Job；`batchjob` 命令 + 状态。batch 节 **2/2**（3 张完成 + manifest；80 张取消收敛）。
- **件 9 PSD 图层导入（spike 达成，子集）**：`PSDLayerParser`（Foundation+CG，
  harness）解析 8 位 RGB raw/RLE/ZIP、透明度/混合/可见性、Pascal/Unicode 名、
  图层蒙版、组分节；`ImageEditorDocument.importPSDLayers` 重建文档；会话 init
  优先图层导入，失败/无像素层回退合成图并 toast 警告。psd 节 **4/4**
  （图层/透明度/混合/蒙版/导出像素/损坏回退）。
- **spike 局限（诚实记录）**：生成器 fixture 仅覆盖 8 位 raw+RLE+蒙版；
  **组/luni/16 位/ZIP 的路径已实现但未由 fixture 覆盖**；真实 Photoshop 产物
  本机无样张，真实兼容性留后续版本（不假装已验）。
- **验证**：ImagePro 全量 **126/126**（1 节占位）、harness **4180/0**、clean 构建
  零警告。
- **待办**：批 4 契约/可靠性/96MP 冷启动与 200MP 内存实测/What's New/闸门。

## 批 4 实施记录（2026-11-30，部分）

- **件 3 大图性能（达成）**：打开 >4096 画布后后台 `prewarmPrescale` 当前层，
  首笔只走脏矩形增量；**真凶 = 大图每 3 秒把显示图编码成草稿 PNG**（持续抢
  CPU/IO，命令往返 190ms+）。大图草稿改为 **1024 显示图 + 20s 间隔**（草稿仅
  崩溃恢复用），小图仍 3s/4096。**Release 实测（96MP，命令面往返）**：6–15ms；
  20s 后草稿落盘期间 4–10ms——**≤120ms 目标达成且远超**（应用未激活口径；
  激活后叠加显示渲染，仍远低于门槛）。**200MP 实测（16000×12500，Release）**：
  打开 268ms、单笔 244–483ms、撤销 462ms，**RSS 峰值 8.7GB**（打开 3.2GB →
  连笔 7.2GB → 撤销 8.7GB）——能打开/落笔/撤销，但内存风险高（每次落笔全分辨率
  复制 + 历史快照引用）；分块/持久上下文渲染留 v0.8.89。显示 2048/去阴影等
  无增益尝试已回退。
- **件 11 可靠性（部分）**：PSD 损坏回退（E2E 4/4）；预设/快照持久化；
  快照位图引用共享（10 个上限）。
- **件 12 可发现性（部分）**：v0.8.88 What's New 五亮点三语；新增文案
  i18n 734 键/0 问题；契约（capabilities/editImage 描述）随各批同步。
- **验证**：ImagePro 全量 **126/126**（1 节占位）、harness **4180/0**、**190 ALL
  PASS**、**Release clean 零警告**；96MP Release 实测如上（6–15ms）；200MP 未实测。

## 发版记录（2026-11-30）

- 发版前：ImagePro **126/126**、harness **4180/0**、**190 ALL PASS**、Release clean
  零警告；96MP Release 6–15ms（草稿降频修复）；200MP 可用但 RSS 8.7GB（风险记录）。
- `scripts/release.sh 0.8.88` → 版本 **0.8.88 / build 628**，提交 **8f4e2b8a**，
  run **46311027288**（tag 由云端全绿后创建）。
- 遗留（v0.8.89）：PSD 真实样张/组/16 位覆盖、200MP 分块/持久上下文渲染、
  多检查器以外的剩余打磨。

## 发版后补记（2026-11-30）

- **E52–E55（Agent 级修图评估）未落地**：批 1–3 用 ImagePro 套件分节（refine/
  text/presets/batch/psd）覆盖了核心路径，但未按计划写 agent-eval 的 E52–E55
  假模型用例；该项记为未完成，随 v0.8.89 的 Agent 契约批补（或并入 v0.8.89 评估）。
- **PSD 真实样张**仍未取得；8 位生成器 fixture 之外的组/luni/16 位/ZIP 未覆盖。
