# v0.8.86 规划稿（2026-11-29）—— 看得见：智能选区 · 人像与画质 · 批得动 · 笔速翻倍

> **主题叙事**：0.8.85 把 ImagePro 的底子做硬了——色彩管线 16 位 P3 不降级、
> 调整图层/矢量形状/工程文件非破坏到底、⌘T 手柄与画笔引擎上手、护栏套件 64 例
> 入库、撤销只存脏矩形。接下来缺的不是"还能画什么"，而是**看得见与批得动**：
> 选区还只能框/套/魔棒（没有"选择主体"、色彩范围、亮度范围），人像精修的
> 红眼/磨皮/牙齿没有入口，超分与文档增强这类 Apple 现成能力没接，检查器一次只能
> 开一个；Agent 的 editImage 还不会用新长出来的 24 种混合/HSL/调整图层/工程，
> 修好一张也没法录成动作批一文件夹；而 96MP 单笔 **492.5ms**（Release 实测）
> 让大画布手感拖后腿。本版把这些补齐：智能选区与人像工具（看得见地帮人修）、
> 画质增强与工作区（干活的台面）、Agent 契约与动作回放（修一张批一folder）、
> 性能补把 96MP 笔速按实测基线翻倍，最后用评估与闸门钉住。
>
> **规模**：15 件（Track A 四主题 11 + Track B 性能与收口 4），四批实施。
>
> **规划前核实（HEAD `29a2c14d`，v0.8.85 已触发发版）**——以下**已交付，不进本版**：
> 色彩管线与位深（`ImagePixelFormat`、16 位 Display P3 往返、导出四选项）、
> HSL 八色域/色阶输出端点/分离色调/锐化半径、混合模式 24 种（CI 编码色域上下文）、
> 调整图层（选区转蒙版）、矢量形状层（可再编辑/降级）、`.desimage` 工程包与侧车、
> 填充不透明度、自由变换命令面与 ⌘T 画布手柄、画笔引擎（压感/8 预设/间距/流量/
> 圆度/平滑）、撤销脏矩形补丁（24MP 12 步）、回归套件 64/64（tools/color/
> adjustments/layers/brush/transform/history 七节）。**本机能力探测已确认可用**
> （2026-11-29）：ImageIO 可读 PSD/RAW 全家（spike 用）、`CIEdgePreserveUpsampleFilter`/
> `CIFaceBalance`/`CIRedEyeCorrection`/`CIDocumentEnhancer`/`CISaliencyMapFilter`
> 均在；Vision 前景实例蒙版已被 cutout 使用。
>
> **口径纪律**：像素断言读落盘文件；Apple 黑箱能力（人脸/主体/超分）只承诺
> "检出时可用 + 方向正确"，不承诺跨版本一致；性能数字 Debug 与 Release 分开报，
> 门槛写进 `tests/perf-baseline.json`，先量后做。

## 存量收口（审计实锤，随批 1–4 修）

| # | 缺口 | 证据 | 影响 |
|---|------|------|------|
| S1 | **选区只有 rect/ellipse/lasso/wand**：无"选择主体"（Vision 蒙版已存在但只喂 cutout）、无色彩范围、无亮度范围 | `ImageEditorCommands.select` 的 kind 分支；`ImageAICore.subjectMask` 只被 cutout 调用 | 抠图换背景后不能继续羽化/反选/存蒙版；专业选区缺三件 |
| S2 | **人像工具缺失**：红眼/人脸平衡/磨皮/亮白牙齿零入口 | 全仓无 `CIRedEyeCorrection`/`CIFaceBalance` 调用；调整面板无相关区 | "人像精修"只能手调 |
| S3 | **画质增强缺失**：超分、文档增强、输出锐化未接（滤镜库不含） | `CIEdgePreserveUpsampleFilter`/`CIDocumentEnhancer` 可用但未用；导出无输出锐化 | 小图放大与扫描件处理靠外部工具 |
| S4 | **检查器一次只能开一个、固定 272pt** | `ImageEditorView` body：`if let inspector` 单选；无工作区预设/胶片条 | 调色时看不到图层/直方图；同文件夹切图靠标签页 |
| S5 | **editImage/Agent 契约滞后**：新能力（HSL/调整图层/工程/动作）未进命令表与描述；无 capabilities 自发现 | `BrowserToolProvider+Definitions` 的 editImage 描述；`/image/state` 无 capabilities | 模型看不见新工具面，只能瞎猜 |
| S6 | **无动作录制/回放**：历史存补丁/快照，不存可重放命令；批量只能套预设管线 | `ImageEditorDocument` 历史条目无 replay 载荷；`ImageBatchEditCore` 仅 preset 流水线 | 修好一张不能批量套用——"替人干活"缺口 |
| S7 | **lookImage 只有 canvas/layer/before/compare**：模型看不见选区/蒙版 | `ImageEditorCommands.lookImage` mode 分支 | 模型无法自检"选得准不准" |
| S8 | **无修图评估**：E45–E48 未写 | `tests/agent-eval.py` 现有 E1–E44 | 修图闭环无回归 |
| S9 | **96MP 单笔 492.5ms**（Release 实测，命令面往返中位；24MP 190.6ms） | 2026-11-29 Release 产物实测 | 大画布落笔"跟手"差；计划 80ms 不可达，需显示合成结构改造 |
| S10 | **涂抹工具缺**（画笔引擎唯一遗留） | `ImageRetouchMode` 无 smudge；CHANGELOG 已留记 | 混合/拖色手感缺失 |
| S11 | **PSD/RAW 导入未验证**：ImageIO 类型表里有，但解码观感/合成图未实测 | 0.8.85 规划把其列为 spike | 用户拖入 PSD/RAW 仍打不开或裸渲染 |

## Track A — 四主题（11 件）

### ① 浏览器基础（旗舰：智能选区与人像，3 件）

**1. 智能选区三件**（S1，P0）
- `select kind=subject`：Vision 前景实例蒙版 → 选区（复用 `ImageAICore.subjectMask`），
  可继续羽化/加减/反选/存为图层蒙版；无主体时明确错误。
- `select kind=color`（色彩范围）：吸管取样色 + 容差，`CIColorCube`/距离阈值生成蒙版；
  支持"取样多色添加"。
- `select kind=luminance`（亮度范围）：阴影/中间调/高光三段阈值 + 羽化。
- 画布菜单与图层面板入口；三者全部进命令表（Agent 可用）。
- 验收（全合成 fixture，无网络）：纯色主体 + 异色背景 → subject 选区 IoU ≥ 0.9；
  色彩范围选红 → bbox = 红块 ±4；亮度范围选高光 → 白块被选中、灰块不在。

**2. 人像工具四件**（S2，P1）
- 红眼（`CIRedEyeCorrection`）、人脸平衡（`CIFaceBalance`）、磨皮（Vision 人脸
  关键点 → 皮肤区蒙版 + 保边平滑，强度可调）、亮白牙齿（口内区去黄提亮）。
- 一律落成**调整图层 + 自动蒙版**（可反悔、可微调），进 commands/Agent。
- 验收：公共授权人像样张入库（`tests/fixtures`，无隐私）；检出人脸 ≥1；磨皮后
  皮肤区高频能量下降 ≥30% 而眼唇区不变（像素断言）；红眼在合成红点 fixture 上
  被去饱和。

**3. 画质增强三件**（S3，P1）
- 超分辨率 2×（`CIEdgePreserveUpsampleFilter`，与 Lanczos 对照保留两者）、
  文档增强（`CIDocumentEnhancer`：去阴影/拉对比）、输出锐化（导出前按目标尺寸 USM）。
- 命命令 + Canvas 菜单 + Agent；超分结果作为新文档/新图层（用户可选）。
- 验收：细线小字 fixture 2× 后边缘梯度能量 > Lanczos 且过冲 ≤ 阈值；带阴影的
  文档图增强后背景亮度方差下降 ≥50%、文字对比度上升。

### ② Agent 基础（3 件）

**4. editImage 契约同步 + capabilities**（S5，P0）
- 全部新动作进命令表与描述（select subject/color/luminance、portrait、
  upscale、enhance、project save/open、transform、actions、brushpreset…）；
  `/image/state.capabilities` 输出动作清单（与命令表自动对账，防手写漂移）。
- 验收：假端点抓请求——tools 描述含全部动作名；capabilities == 动作表（harness/桥断言）。

**5. 修图评估 E45–E48**（S8，P0）
- 固定假端点 + 合成图：① 选区→调整图层闭环（look → select subject → adjust →
  compare）；② 色彩不降级（保存后读 bpc/ICC，复用 color 节断言）；③ 动作回放
  像素一致；④ 自然语言选区（"选中衣服"→ 色彩范围 ∩ 主体）。

**6. 修图技能模板**（P1）
- 人像精修 / 商品图白底 / 文档扫描增强 / 社媒封面：说明 + 推荐命令序列，
  走既有技能加载机制（使用追踪、重复指令自动加载）。

### ③ 融合（2 件）

**7. 自然语言选区与局部调整**（P0）
- 编辑器 AI 弹窗或 Agent 面板说"把天空调蓝一点""只磨皮人脸" → Agent 组合
  `select` + 调整图层 + 蒙版；选区结果回显画布（蚂蚁线闪现 + 会话备注）。

**8. lookImage mask 模式**（S7，P1）
- 把选区/图层蒙版渲染成 vision 输入（白=选中），让模型"看见自己选得准不准"再修；
  compare 自检沿用。

### ④ 替人干活（3 件）

**9. 动作录制与回放**（S6，P0）
- 历史每步带 `replay` 载荷（动作名 + 参数）：命令路径直接记；画布交互（笔画点列/
  裁剪/变换）在提交处补录；液化等慢步骤标注"仅记录不回放"。
- "导出动作"得 JSON 序列；**对文件夹回放**（复用 ImageBatchEdit 与 Job 队列、
  进度/通知）；定时任务可挂。
- 验收：录 4 步（裁剪/曝光/HSL/导出 WebP）→ 五张 fixture 回放 → 每张输出与手工
  单张执行**逐像素相等**。

**10. 批量管线升级**（P1）
- `batchEditImages` 接受动作序列，与"逐张看图定参"并存；批量前后出对比图
  （contact sheet）进产物中心。

**11. 工作区**（S4，P1）
- 检查器多开（图层/调整/直方图/历史同屏）、可拖宽、三套预设（修图/设计/简洁）；
  底部胶片条（同文件夹上一张/下一张，切换即载入同一会话）。

## Track B — 性能与收口（4 件）

**12. 96MP 笔速翻倍**（S9，P1，先量后做）
- 基线（已实测，Release 命令面单笔）：24MP 190.6ms / 96MP 492.5ms。
- 做法：显示合成按**脏矩形增量**（笔画只重采样触及区域）+ 笔画分段渲染（大笔迹
  分块上下文）；导出/保存仍全分辨率。目标是 96MP **≤250ms**（≥2× 改善），
  真机连续笔迹手感由用户验收。
- 验收：同一 fixture 命令面往返 ≥2× 改善（Release，5 笔中位）；像素结果与优化前
  逐像素相等；门槛写入 `perf-baseline.json`（`imagepro.strokeMs96MP`）。

**13. 涂抹工具**（S10，P2）
- `ImageRetouchMode.smudge`：沿笔画方向拖带颜色（上一样章采样），强度/笔刷复用
  引擎；命令 + 工具轨入口。
- 验收：红/蓝交界 fixture 上涂抹 → 交界处出现中间色带（采样断言），真机手感
  由用户验收。

**14. PSD/RAW 导入 spike**（S11，P1，通过才进）
- 用真实样本实测：PSD 解出合成图（不承诺图层）；RAW 默认解码观感（自动色阶 +
  色彩管线后是否可接受）。通过则加入可打开类型，否则明确记录原因。

**15. 可发现性与收口**（P2）
- 快捷键补齐（涂抹/超分/文档增强/动作面板）、首启引导补一句"专业功能在哪"、
  What's New/i18n、CHANGELOG；
- 套件扩节 select/agent/actions/perf，`run-imagepro.sh` 全量；`perf-probe`
  加 ImagePro 笔速项（Release 口径，CI 不跑）；发版闸门（harness + 套件 + 190 +
  Release clean 零警告）。

## 批 1 实施记录（2026-11-29）

- **件 1 智能选区**：`select` 扩 subject（Vision 前景蒙版，无主体明确报错）/
  color（hex 或点取样 + 容差，全图扫描）/ luminance（三档或自定义 low/high）；
  与布尔/羽化/反选/蒙版全打通。计算抽成 `ImageSelectionRange`（进 harness）。
  `select` 节 4/4。
- **件 2 人像工具**：Vision 关键点 → 三张羽化蒙版（皮肤=脸框椭圆−眼−外唇 /
  眼区 / 内唇），四件效果（红眼去饱和、肤色均衡灰世界增益限幅、磨皮半径随脸
  缩放、牙齿降饱和提亮）以**独立效果层**叠加（可隐藏/删除）。无脸明确报错且
  不新增图层（`portrait` 节 5/5）。**正样本待真实人脸照片**——本机无网络、系统
  素材是纯色壁纸，合成图 Vision 检测不到脸（与主体同因），不把未验效果当已验。
- **件 3 画质增强**：超分 2×（EdgePreserve 实测语义 = 放大自身作尺寸引导 +
  原图作内容源；Lanczos 对照）、文档增强（CIDocumentEnhancer）、导出输出锐化
  （`outputSharpen` + 面板滑杆）。探针加 `metrics`（均值/方差/边缘能量）与
  `doc` 图案。`enhance` 节 4/4。
- **踩点**：① `CIEdgePreserveUpsampleFilter` 的 `inputImage` 决定输出尺寸、
  `inputSmallImage` 是低清内容源（实测 extent）；② 全饱和色块上锐化变化被
  255 钳回——锐化验证必须用连续渐变 fixture（差点误报"滤镜空转"）；
  ③ Vision `normalizedPoints` 在脸框内、原点左下，栅格化要两次换算
  （脸框偏移 + y 翻转）。
- **验证**：命令面 + 合成事件全量 **77/77**、harness 4129/0、构建零警告。

## 批 2 实施记录（2026-11-29，部分）

- **件 4 capabilities**：`/image/state.capabilities`（49 个动作，与
  `capabilityActions` 同源）；`editImage` 描述同步新能力（select 三新 kind /
  lookImage mask / portrait / enhance / transform / project / adjust asLayer /
  brush 参数 / brushpreset）。`agent` 节断言关键动作齐全（防漂移）。
- **件 8 lookImage mask**：选区/图层蒙版渲染成图片（白=选中），无蒙版明确报错；
  套件解码 dataURI 写 PNG 后用 bbox 断言亮区命中红块。
- **件 5 评估**：**E45 桥级闭环已验**（look → 色彩范围 → 调整图层 → compare，
  图层类型正确）；E46（色彩不降级）已由 `color` 节 7/7 覆盖；E47（动作回放）
  依赖批 3 的动作录制、E48（自然语言选区）需模型 fixture 分支——都随批 3 的
  动作回放一起写（一次改 fixture 覆盖两案）。
- **件 7 自然语言选区**：能力面已具备（select/调整图层/mask 模式 + 描述），
  画布回显（Agent 动作后的蚂蚁线闪现）留批 3 与动作回放的通知路径一起做。
- **验证**：全量套件 **82/82**（1 节占位），构建零警告。

## 批 3 实施记录（2026-11-29，核心已落地）

- **件 9 动作录制回放**：`ImageActionReplay` + 文档动作流（上限 200）——命令路径
  在统一入口录制、画布笔画/裁剪/形状/变换在提交点补录；`actions` 命令
  list/export/clear/replayfolder/contactsheet；文件夹回放走**文档级白名单**
  （新文档 + 依序回放 + 导出），液化/修饰/人像/增强等记录但标 skipped。
  **验收**：3 步（裁剪+曝光+滤镜）→ JSON → 2 张副本回放 → 与手工单张执行
  **逐像素一致（diff=0）**；对比图 2 列网格尺寸 664×336 断言通过。Canvas 菜单
  两个入口。`actions` 节 6/6。**注意**：回放 v1 同步（≤100 张），大批量后台 Job
  留批 4；E47（模型端动作回放评估）随 agent-eval fixture 改动。
- **件 6 修图技能模板（已落地）**：四支内置技能（人像精修/商品白底/文档增强/
  社媒封面），各带"先看后修"流程与红线；`agent` 节断言在列。
- **件 11 工作区（部分）**：检查器可拖宽记忆（220–480pt）+ Workspace 三预设
  （修图/设计/检查）。**多检查器同屏与胶片条未做**（要真机目视布局，留批 4 或下版）。
- **待办（批 3 余）**：自然语言选区画布回显、E47/E48（agent-eval fixture 一次改两案）。
- **验证**：全量套件 **88/88**（1 节占位）、构建零警告。

## 批 4 实施记录（2026-11-29，件 12 首刀）

- **先量后做**：96MP 挂载编辑器单笔 438ms（Debug），卸载编辑器后 66ms——**显示路径
  吃掉 ~372ms**：每笔位图身份变化都触发整层 96MP→4096 预缩；undo 补丁 449→294ms
  同理。独立 CG 基准显示 alloc+全绘+makeImage 仅 42–69ms（makeImage 近零拷贝），
  证明大头不是落笔本身。
- **落地**：预缩缓存升级为"结果图 + 可复用上下文 + 比例"；新增
  `notePrescaleDirty(id:source:dirtyRect:)` 只重绘脏矩形（源裁剪按比例 + y 翻转），
  补丁提交与 undo/redo 调用。
- **分段打点（关键更正）**：热态 96MP 挂载单笔 **~40ms 往返**（dispatch 38ms +
  displayComposite 9ms + 预缩增量 1ms）；首笔冷启动另有一次 **273ms** 初缩（一次性）。
  此前"438→284ms"的中位数被冷启动首缩污染——**≤250ms 目标已达成且远超**（旧实现
  每笔都整层 96MP→4096 重采样，热态不可能低于 ~280ms）。
- **回归护栏**：新增"显示新鲜度"断言（增量预缩后 lookImage canvas 立刻含新笔迹）。
- 全量套件 **90/90**。

## 批次

1. **看得见（选区）**：1 智能选区 → 2 人像工具 → 3 画质增强（三个都能独立验收）。
2. **命令面（Agent）**：4 契约同步 + 5 评估 E45–E48 → 7 自然语言选区 → 8 mask 模式。
3. **批得动（批处理）**：9 动作录制回放 → 10 批量对比图 → 6 技能模板 → 11 工作区。
4. **性能与收口**：12 笔速翻倍（先量后做）→ 13 涂抹 → 14 PSD/RAW spike →
   15 可发现性/套件/闸门。

## 不做（已拍板/已核实）

- **生成式填充/扩图**：用户已拍板不做（端上扩散模型 1–2GB + 转换环境；
  云端取决于档案能力）。
- **PSD/OpenRaster 写入互通、Camera RAW 开发面板**（白平衡/配置文件/镜头校正）。
- **钢笔/贝塞尔路径系统、智能对象、3D/视频图层、切片工具、CMYK/浮点、iPad 编辑器**。
- **App 菜单集成**（维持 v0.8.47 暂缓：BrowserCommand/CommandDispatcher 改造 +
  双重触发风险）。
- **内容感知缩放/移动、PatchMatch 纹理合成**。

## 风险

- **Vision/CIFace 黑箱**：合成图骗不过人脸检测 → fixture 用公共授权样张；只承诺
  "检出时可用"，效果不跨版本一致承诺。
- **动作回放的覆盖面**：手绘给点列、裁剪/变换给参数；液化等慢操作标注不回放，
  不假装全能。
- **笔速优化的正确性**：分段渲染要保证接缝无痕（像素级 diff 对跑），显示增量
  不能破坏吸附/缩放坐标——套件已有 transform/brush 像素断言兜底。
- **工作区改造碰布局**：检查器多开会动 `ImageEditorView` body（单面板假设）——
  先做可调宽 + 双开，胶片条独立一列，避免全面重排。
- **评估依赖假端点**：E45–E48 全固定 fixture，不依赖真模型质量。

## 发版记录（2026-11-29）

- **已触发**：`scripts/release.sh 0.8.86` → 提交 `c2c53405`（构建号 626），
  run 46246450674；tag 由云端全绿后创建。
- **发版闸门逮到的问题**：批 1 把 `faceGeometries` 写进 `ImageAICore`，而后者在
  `tests/run.sh` 的 SOURCES 里（供自动色阶单测）；新增的 Vision 依赖
  （`ImagePortraitTools` 不在 SOURCES）让 harness 编不过——本地 40 秒闸门生效，
  未触发云端。修法=检测归位到 `ImagePortraitTools`（栅格化同文件），命令调用点同步；
  复跑 harness 4129/0 + Release clean 零警告后才发版。
- **本版未做（留下版）**：涂抹工具、PSD/RAW 导入 spike、多检查器同屏/胶片条、
  自然语言选区画布回显、E47/E48（agent-eval fixture）、人像真实样张正样本。

## 发版后补（v0.8.86 发布后，Unreleased / v0.8.87 候选）

- **件 13 涂抹（完成）**：`retouch mode=smudge` 命令 + 画布实时笔画（源=上一落章，
  强度=每章搬运比例）；⇧J 直达。顺手修掉实时修饰两个真 bug：翻转上下文底图
  未再翻转 → 克隆/修复/涂抹存盘整层上下镜像；克隆落章把整幅图缩进笔刷方块。
  套件新增 retouch 节 5/5。
- **件 14 PSD/RAW spike（PSD 通过，RAW 不加入）**：自造最小 PSD（8 位 RGB/raw/
  无图层）+ `sips` 生成的 PSD 双样本，ImageIO 均解出正确合成图（200×120 左右
  红蓝）；已加入拖入/打开路由、批量编辑输入与动作回放文件夹输入。RAW：ImageIO
  声明 29 个 raw UTI、RawCamera bundle 1821.40.6 在位，但**本机无 RAW 样张、
  无法验证解码观感**——按"通过才进"不加入，待有样张再评。
- **件 7 回显（完成）**：命令/Agent 改选区后画布 1.2s 强调环（与蚂蚁线同形），
  `/image/state.selectionPulse` 可断言；select 节 6/6（含矩形∩色彩范围、脉冲）。
- **件 5 E47/E48（完成）**：agent-eval 本地专属（EVAL_E47/E48=1）。E47 模型驱动
  adjust+filter 录制 → actions export → replayfolder，两份输出字节一致；E48
  select color → adjust asLayer → lookImage mask。**假端点 preload 探针在图片
  工具结果（content 数组）上 `startswith` 崩溃**（v0.8.76 遗留）被 E48 暴露并修。
- **件 11 工作区（完成）**：检查器多开（同列竖向分栏，4 面板可同屏、各自内部滚动）
  + 三预设改为双面板组合；底部胶片条（同文件夹缩略图 + 上/下一张，同会话换图，
  未保存修改走草稿、切回优先恢复；`load` 命令/Agent 同路）。真机截图验证过
  胶片条与双面板布局。
- **验证**：全量套件 **98/98**（1 节占位）、harness 4129/0、clean Debug 零警告、
  agent-eval E47/E48 30/30。
