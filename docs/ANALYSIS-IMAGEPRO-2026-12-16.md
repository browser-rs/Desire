# ⑥ ImagePro 专业图片编辑：分析与迭代建议

> **基线与口径**：2026-12-16，`main` / `5976e7b1`，v0.9.29已实现待发版；v0.9.30仍为设计稿。事实来自本次生产源码抽查，判断与建议分开；未运行本主题行为/性能测试，不将历史用例成绩当成本次成绩。
> **用途**：独立支持后续版本取项；配合[七主题总览](ANALYSIS-THEMES-2026-12-16.md)、[跨模块分析](IMPROVEMENT-ANALYSIS-2026-12-16.md)、[当前详细设计](ROADMAP-0.9.30-PLAN.md)。报告保留为分析快照，后续追加结论。

## 1. 结论与对上一轮分析的修正

ImagePro的优先方向是“非破坏编辑一致、格式降级可知、工程重开可信、内存可控”。透明裁边应作为现有裁切能力的自动化补充，不应先重构全部对象坐标。

**本次补充核实**：已存在`setCrop`非破坏裁切，保留canvasSize和图层数据；工程manifest已有cropX/Y/Width/Height持久字段。上一轮主要盯住`crop(to:)`和bakeOffsets，提出优先无损坐标迁移，忽略了更直接的既有路径。本报告修正建议：**先复用setCrop，只新增alpha边界计算、预览及对应导出/重开验证**。破坏式flattenCrop的对象保持性作为独立调查，不能作为自动裁边必需重构。

## 2. 能力与证据

| 子域 | 事实 | 依据 | 边界 |
|---|---|---|---|
| 非破坏裁切 | setCrop只改文档cropRect；flattenCrop才烙位图 | [ImageEditorDocument.swift:2283](../apps/macos/Desire/Features/ImagePro/ImageEditorDocument.swift:2283)、[flattenCrop:2298](../apps/macos/Desire/Features/ImagePro/ImageEditorDocument.swift:2298) | 需核显示/命令/每种导出是否一致应用 |
| 工程保存 | manifest含crop字段、图层位图/蒙版与text/shape规格 | [ImageEditorProject.swift:14](../apps/macos/Desire/Features/ImagePro/ImageEditorProject.swift:14)、[LayerRecord:33](../apps/macos/Desire/Features/ImagePro/ImageEditorProject.swift:33) | 不等于所有对象组合往返均验证 |
| 坐标 | canvas/display/base三空间，工具状态base像素 | [MODULE-IMAGEPRO.md:11](MODULE-IMAGEPRO.md:11) | UI降采样不能改变命令坐标 |
| PSD | 导出按文档位深尝试16bit；可回退并记降级，统计展平 | [PSDWriter.swift:33](../apps/macos/Desire/Features/ImagePro/PSDWriter.swift:33) | 不承诺矢量蒙版vmsk或所有对象可编辑往返 |
| ORA | 分层IO与警告/跳过统计 | [OpenRasterIO.swift:49](../apps/macos/Desire/Features/ImagePro/OpenRasterIO.swift:49)、[load:214](../apps/macos/Desire/Features/ImagePro/OpenRasterIO.swift:214) | 调整/文本等可烘焙或跳过，需如实显示 |
| 大图 | >100MP确认、>250MP拒原尺寸、11份估算模型 | [LargeImagePolicy.swift:12](../apps/macos/Desire/Features/ImagePro/LargeImagePolicy.swift:12) | 不是自动分块大图编辑器 |

## 3. 主要分析

### I-F1 裁切有非破坏与烘焙两种语义，入口要让用户选对

非破坏setCrop保留外部内容；flattenCrop/crop烘焙并可能转换对象。建议UI与命令回执区分“设置裁切区域”和“应用为像素裁切”。既有原始数据不该为了新自动边界功能提前丢失。

自动裁边建议默认在现有cropRect内扫描当前可见合成并生成更小rect；若没有crop则扫描全画布。提供“全画布重新计算”选项时明确会替换现有裁切。结果仍为base像素，保持canvasSize，显示“导出区域640×480，画布1200×900”；不要为文案把canvasSize偷偷改小。

全透明返回无内容、不新建undo；无需变化也是无操作。清除裁切可恢复，undo一次恢复原crop。动态帧先整项拒绝或单独明确多帧并集规则，不扫描当前帧就裁所有帧。

### I-F2 所见即所得需要对象级和产物级两种验证

显示正确可能只来自缓存。文字/形状导出烘焙、调整层和蒙版叠加时，还要证明工程重开和再次编辑后正确。后续每种几何/格式操作记录四种结果：当前合成、对象规格、重编辑、保存重开。

无需为每项写庞大测试；用含位移/旋转文字、隐藏层、局部蒙版和矢量蒙版的最小工程参数化验证。破坏式crop若存在保持缺口，要说明该操作本来就烘焙哪些对象；不能把有意烘焙一律报为bug。

### I-F3 格式互通应提供清楚的降级摘要

PSDWriter已有downgraded/skipped/flattened计数，是可复用基础。下一步先查UI和工具是否把这些真实展示给用户，确保导出成功不等于“所有图层可编辑性完整保留”。ORA同样不承诺调整层/文字对象可编辑往返。

建议把每个导出目的说清：交付像素、保留图层、保留原生可编辑工程。只在用户选择外部格式时展示实际警告和可选保留.desimage；不强迫所有普通PNG导出走繁琐确认。

### I-F4 内存估算要跟位深、层和缓存实测对齐

LargeImagePolicy用4B×层数×11的保守经验模型。已有16位与浮点路径后，是否还准确需要实测；本次没有重新测峰值，不把它直接定为错误。

建议将估算误差和额外扫描buffer区分，固定8/16位、单/多层工程采样。tile alpha扫描能限制临时内存，但若合成仍为整幅图，不宣称完整流式处理。超250MP自动分块继续留独立研发轨道。

### I-F5 批量编辑需要以新文件和manifest证明逐项结果

批量EXIF/隐私清理已有能力，不再规划“新增清理”。后续关注坏文件、同名、取消、输出存在、元数据删除是否真正回读生效，及安全类操作不覆盖源文件。画面看起来相同不能证明敏感元数据已删除。

## 4. 改进候选卡

| ID | 场景/建议 | 可评审输出 | 验收/依赖 | 优先级/量级 |
|---|---|---|---|---|
| I-01 | 自动裁透明边 | alpha边界+setCrop预览/应用 | base rect、旧crop、undo、工程重开、导出尺寸 | 当前，S–M，较原设计收窄 |
| I-02 | 外部格式降级可知 | PSD/ORA实际警告到UI/工具映射 | 不隐藏16→8、展平、跳过项 | 近期核查，S–M |
| I-03 | 对象重编辑可信 | 最小工程保持性矩阵 | 裁切/变换/重开后再编辑 | 按改动随交，M |
| I-04 | 大图提示可信 | 位深/多层峰值与估算误差记录 | 不改既有250MP护栏前提 | 后续测量，M |
| I-05 | 批处理失败可补跑 | manifest与回读差异清单 | 原文件不变、取消仅清本次ID | 后续核查，M |
| I-06 | RAW/CMYK/PatchMatch/分块 | 单主题spike和格式/性能出口 | 独立需求和真实样本 | 暂缓并分开，L |

## 5. 近期实施建议

先把I-01设计改为现有非破坏裁切；不引入文档原点新持久字段、不迁移所有对象位置。Core只计算有效alpha包围盒，Store负责后台/取消/revision，View显示预计导出范围。失败不改crop，取消不回滚用户其它编辑。

I-03对flattenCrop的独立调查可以留后续：明确烘焙语义、蒙版和变换结果，再决定是修缺陷还是增加操作说明。不要为自动裁边顺带重做全部几何函数。

## 6. 验收与性能

透明/不透明/半透明、四角像素、padding、已有crop、全透明、16bit极淡边缘、动图拒绝是基本夹具。比较原合成的目标rect与导出结果，工程重开后清crop恢复原内容；检查图层/textSpec/shapeSpec参数未变。

性能记录固定10MP/50MP样本的总合成时间、扫描时间和峰值，任务取消在tile边界响应；不要混为一个“处理耗时”。验收无需用户前台，桥命令与真实事件入口按改动面各证明接线。

## 7. 跨主题与架构

⑥通过ImageEditorSession/Commands提供统一命令，②决定访问文件与编辑权限，④可批量调度，①提供文件打开/下载。任何新命令都准确寻址会话，不能在异步预览后误改另一个活动文档。

模型、Core、Store、View分层；新字段若确有需要Optional+decodeIfPresent，工程包图片不塞JSON；格式导出后结构/像素回读。不要把render缓存当永久事实。

## 8. 后续调查

实际需求是网页图片整理、设计素材还是专业照片处理？三者决定RAW/色彩管理/分块投入排序。无样本不宣称专业级性能。外部格式需独立读取器或人工对照样本，以防自家writer和reader共享同一偏差。

## 9. 优先候选展开：I-01透明裁边复用setCrop

**用户旅程**：用户给PNG抠图后想去掉透明边，同时保留日后改变裁切和编辑文字的能力。

**预览流程**：捕获document revision和当前crop→按当前可见合成计算alpha包围盒→显示原画布/当前导出范围/建议范围→调阈值与padding→应用setCrop。默认扫描当前裁切范围；明确选全画布才替换这个约束。

**数据契约**：结果rect是base像素整数半开区间，阈值用归一alpha比较，16bit极淡内容不能先转8bit判定丢掉；padding扩展后夹进扫描范围。透明图无内容返回empty，全幅内容返回unchanged，不额外commit。

**任务生命周期**：参数变化合并请求，旧任务取消；apply校验revision，不匹配就重算。只生成边界和缩略预览，不复制持久图层。canvasSize/textSpec/shapeSpec/offset/masks全部不改；清crop恢复原范围。

**验收**：对比输出像素与原合成rect，检查工程crop字段、图层规格完全未变，保存重开后清crop能见原边界外内容；隐藏层不决定扫描边界但仍保留。每种相关导出确认消费同一crop，不因为PSD/ORA多层导出而错位。

**回退**：删除自动扫描入口，原手工setCrop与工程裁切继续可用。扫描失败/取消不写文件，自动化不触发大图授权窗。若某外部多层格式不能保持crop视图，列明确降级，不在本项扩大到通用坐标迁移。

## 10. 后续色彩与性能门槛

大图先记录既有合成缓存和新扫描buffer的峰值，8/16位分别测；RAW/CMYK需要工作色彩、ICC、显示和导出端到端契约。PatchMatch单独证明画质/遮罩/耗时，不把现有克隆式填充改名即算升级。

## 11. 后续结论（2026-12-16 v0.9.30 实施后）

- I-01 已按 [v0.9.30 规划稿](ROADMAP-0.9.30-PLAN.md) 实施并提交 `ab824557`（透明边自动裁切，`image-alpha-trim` 27/27；实现记录见 §10「实际记录」）；原始分析结论不改写。


## 12. 后续结论（2026-12-17 v0.9.32 实施后）

- I-02 已按 [v0.9.32 规划稿](ROADMAP-0.9.32-PLAN.md) 实施并提交 `06441be6`（PSD/OpenRaster 导出降级摘要，`image-export-integrity` 16/16；实际数字与边界见 [规划稿 §16.1](ROADMAP-0.9.32-PLAN.md#161-实施记录2026-12-17)）；原始分析结论不改写。
