# ⑦ 办公能力：表格、演示、文档、PDF、Markdown与白板：分析与迭代建议

> **基线与口径**：2026-12-16，`main` / `5976e7b1`，v0.9.29已实现待发版；v0.9.30仍为设计稿。事实来自本次生产源码抽查，判断与建议分开；未运行本主题行为/性能测试，不将历史用例成绩当成本次成绩。
> **用途**：独立支持后续版本取项；配合[七主题总览](ANALYSIS-THEMES-2026-12-16.md)、[跨模块分析](IMPROVEMENT-ANALYSIS-2026-12-16.md)、[当前详细设计](ROADMAP-0.9.30-PLAN.md)。报告保留为分析快照，后续追加结论。

## 1. 结论与目标

办公主题已有大量只读提取、局部编辑和格式输出能力。下一阶段优先保证“用户知道可编辑范围，修改不会损坏未改结构，产物能在外部打开并保持含义”。它不是一个单一编辑器：表格、OOXML、PDF和白板的数据/显示语义不同，不适合用一个“支持Office”概括。

本次重点核对表格、DOCX、PPTX批注、PDF安全和白板模型；Markdown只确认现有文档工作台入口，未全面审计编辑/预览/分页管线。Rust提取归可选工具轨道，与原生编辑区别表达。

## 2. 能力与边界证据

| 子域 | 已核事实 | 依据 | 不应宣称 |
|---|---|---|---|
| XLSX读取/编辑 | 20k行/100列护栏，不同格式保存策略 | [SpreadsheetLimitsCore.swift](../apps/macos/Desire/Features/Agent/SpreadsheetLimitsCore.swift) | 无限大表或完整公式引擎 |
| XLSX写回 | 改格XML补丁、fullCalcOnLoad、结构重打包/验证 | [SpreadsheetXLSXWriter.swift:215](../apps/macos/Desire/Features/Agent/SpreadsheetXLSXWriter.swift:215)、[重算标志:470](../apps/macos/Desire/Features/Agent/SpreadsheetXLSXWriter.swift:470) | 本机已重算所有公式 |
| 冻结结构/显示 | pane可读写，Viewer主布局单ScrollView+固定表头 | [StructureCore:111](../apps/macos/Desire/Features/Agent/SpreadsheetStructureCore.swift:111)、[Viewer:738](../apps/macos/Desire/Features/Browsing/SpreadsheetViewerView.swift:738) | 完整冻结显示已交付 |
| DOCX | part/段落/表格补丁、readonly原因，文本框/域标记 | [DocxTextPatcher.swift:29](../apps/macos/Desire/Features/Office/DocxTextPatcher.swift:29)、[DocxParagraphCore.swift:16](../apps/macos/Desire/Features/Office/DocxParagraphCore.swift:16) | Word完整排版、域重算、任意结构安全编辑 |
| PPTX | legacy批注写回并回读，modern明确拒绝 | [PPTXCommentPatcher.swift:3](../apps/macos/Desire/Features/Office/PPTXCommentPatcher.swift:3) | modern threaded完整编辑 |
| PDF | 应用涂黑按页渲染重建，是安全新产物路径 | [PDFSecurity.swift:82](../apps/macos/Desire/Features/Browsing/PDFSecurity.swift:82) | 内容流级可编辑涂黑或保留所有矢量/文本 |
| PDF比较 | 文本和视觉比较独立Core/Service | [PDFVisualDiffCore.swift](../apps/macos/Desire/Features/Browsing/PDFVisualDiffCore.swift) | 视觉相同等于语义/安全相同 |
| 白板 | 有序block、插入/重排/编辑/批注 | [WhiteboardSpec.swift:60](../apps/macos/Desire/Features/Whiteboard/WhiteboardSpec.swift:60)、[重排:164](../apps/macos/Desire/Features/Whiteboard/WhiteboardSpec.swift:164) | 自由画布/空间布局已存在 |

## 3. 分子域分析

### O-F1 表格：原始坐标、展示排序与公式缓存必须分开

已有cell补丁写出能保未改内容，重要但不能保证显示的公式结果最新。fullCalcOnLoad通知Excel重算，并不等于Desire实现了计算器。后续优先显示公式/缓存/待外部重算状态，避免用户看到旧数却不知道。

冻结显示是有价值的闭环，但需原始CellRef、首行表头、隐藏行列和合并范围共同设计。四区布局不应复制四份Buffer，排序不能把视觉顺序误保存成磁盘行序。R=0行为变化先原型验证，复杂合并只读降级要可理解。

### O-F2 DOCX/PPTX：局部补丁是产品定位，不必变成完整排版引擎

精确保留未改部件的补丁路径，比重建整个OOXML更适合浏览器内轻编辑。只读不是失败：复杂域、修订、组合图形需要明确边界。每个只读区域说明原因和可用操作，不提供点击后才报错的虚假编辑入口。

稳定段落索引依赖同一文件版本；外部同时修改源文件时索引可能漂移。建议核实现有mtime/hash校验，缺失才补保存前版本冲突提示；不要通过“找相同文本”猜目标。

### O-F3 PDF：安全类操作要验证信息移除，不只看截图

当前涂黑走栅格重建，牺牲矢量/文本以处理敏感信息；这与内容流级编辑是不同能力。后续要明确输出可搜索性、DPI/文件大小和选择范围。输出新文件不能覆盖源；保存后用独立文本/对象检查确认敏感内容不残留。

视觉比较适合发现渲染差异，但不能单独证明涂黑安全、附件移除或元数据清理；文本比较也不能覆盖图像变化。两种报告并列，让用户知道哪些页面跳过或不可用。

### O-F4 白板：有序块适合报告编排，自由画布需独立数据模型

现有block模型能插入、重排、编辑和评论，不要把“自由拖动一块”当成小CSS变化。自由画布涉及稳定坐标、层级、连线、缩放、导出分页和Agent定位，若无明确场景，优先改善现有报告块与文档导出的结构保持。

### O-F5 Markdown与格式转换：预览并非最终分页产物

当前有Markdown工作台入口，但本次不对全部实现下结论。后续应以代码块、长表格、图片/链接、中文字体和分页样本评估导出；看HTML预览正确不能替代DOCX/PDF回读。转换输出需明确丢失结构，不追求“所有格式双向无损”。

## 4. 候选改进卡

| ID | 建议与场景 | 可评审交付 | 验收/依赖 | 优先级/量级 |
|---|---|---|---|---|
| O-01 | XLSX冻结真实显示 | 四区几何/编辑原型和降级说明 | 原CellRef、合并只读、20k虚拟化 | v0.9.30前置，M |
| O-02 | 表格公式状态诚实 | 缓存/公式/外部重算说明差异稿 | 不改原公式，不伪造新计算值 | 近期核查，S–M |
| O-03 | DOCX/PPTX安全轻编辑 | 只读原因与保存前源版本核查 | 未改zip部件保持、外部改动拒绝 | 后续，M |
| O-04 | PDF涂黑结果可验证 | 栅格输出与残留检查样例 | 新文件、文本/对象检查、页面回读 | 按安全改动随交，M |
| O-05 | 办公兼容矩阵明确 | 读/显/改/保/降级五维更新 | 源码+标准文件，不复制历史宣称 | 近期维护，S |
| O-06 | Markdown/白板产物保持 | 长表/中文/图像最小转换语料 | 独立打开/分页对照 | 后续，M |
| O-07 | 50k只读流式/公式引擎/自由白板 | 三个独立spike而非一项大表升级 | 用户样本、数据模型和性能出口 | 暂缓，L各自评估 |

## 5. 迭代包建议

优先O-01结构验证，再配O-05事实矩阵；若布局不闭环就完整顺延，改做O-02或O-03中的一个明确小项。PDF安全与OOXML结构变更分别提交，不能把文件损坏定位范围扩大到所有格式。

长期先提升有限编辑范围内的正确性，再考虑计算引擎/自由画布。Rust新提取格式只代表readDocument多一种输入，不记作原生可编辑能力。

## 6. 统一文件验证矩阵

| 文件情形 | 必须断言 | 不能只看 |
|---|---|---|
| XLSX单格改动 | 原公式/样式/未改sheet保持、原CellRef、zip有效 | 新值显示出来 |
| DOCX安全段落/文本框 | 目标正确、readonly拒绝、未改部件、回读内容 | 正则替换数量 |
| PPTX批注 | author/comment/rels一致、modern拒绝、页面回读 | commentN.xml存在 |
| PDF安全输出 | 新文件、页面可读、敏感内容不可恢复、已知降级 | 黑块像素存在 |
| Markdown/白板导出 | 长内容不丢、中文可读、结构/分页可解释 | 文件大小非0 |

先.bak，zip类unzip -t，再独立回读；安全/转换类写新文件。超限CSV不覆盖源，xlsx按格补丁保持未加载尾部；不放宽现有护栏来“支持大表”。外部Office人工观感可补，但自动路径不要求用户守屏或授权。

## 7. 架构与跨主题

⑦是产物与文件结构的所有者；①负责文件打开/下载边界，②负责编辑权限与工具结果，④批量调度。桥与Agent必须进入同一补丁层，View不直接解包重写文件。新增格式能力沿用OFFICE-SUPPORT，不在工具提示、网站、规划各写一套独立支持矩阵。

## 8. 待调查

需知道用户更常做阅读、局部更正、批量转换还是完整创作。采集匿名化标准样本，并保留外部生成文件，避免自家reader/writer互证。未测试加密、复杂宏、字体缺失等全组合，不做兼容率百分比。

## 9. 优先候选展开：O-03局部编辑与源文件版本

**用户旅程**：用户在Desire打开DOCX/PPTX后，又在外部应用修改源文件；回到Desire保存时，不能按过期段落索引改错内容或覆盖外部修改。

**前置核实**：检查现有打开/保存是否已记录mtime/size/hash及原始XML。若已有就补冲突说明，不再另加Store；若只有mtime，需评估同时间戳替换文件的夹具。

**保存计划**：编辑绑定原源版本和目标part/索引；保存前复核版本→不一致阻止原地写，允许另存新文件或重载重新编辑。不能按相同文本猜目标段落。备份成功、目标包完整验证和回读通过才报告成功。

**只读规则**：域、修订、modern批注等不支持区域保留解释与查看/复制能力；同一判断由Core产生，UI和桥一致。编辑数量0应区分无变化、全部只读、目标过期，不能统称成功。

**验收**：外部替换源、mtime相同不同内容、坏zip、只读目标、文件写失败、目标part缺失；原文件和已有备份按契约保持。未编辑部件比摘要而非zip整体字节（压缩重打包可变）。独立读取器抽查结果，避免自家解析器互证。

**回退**：先做明确冲突拒绝和另存，不引入三方自动合并。未来如需自动合并，另定OOXML对象身份和冲突策略。

## 10. 冻结布局与安全PDF的进入门槛

O-01必须证明固定格几何与编辑原CellRef、排序过滤不写错行、跨边界合并只读；大固定区降级不改文件。O-04必须证明敏感文本/对象不残留，输出新文件；PDF视觉比较只能作补充，不能代替信息移除验证。

## 11. 后续结论（2026-12-16 v0.9.30 实施后）

- O-01 已按 [v0.9.30 规划稿](ROADMAP-0.9.30-PLAN.md) 实施并提交 `a3fb2229`（XLSX 冻结窗格实际显示，`sheet-frozen-panes` 31/31；实现记录见 §10「实际记录」）；原始分析结论不改写。


## 12. 后续结论（2026-12-16 v0.9.31 实施后）

- O-02 已按 [v0.9.31 规划稿](ROADMAP-0.9.31-PLAN.md) 实施并提交 `cd4c0e90`（XLSX 公式缓存/重算状态诚实，`xlsx-formula-status` 13/13；实际数字与五维证据见 [规划稿 §10.1](ROADMAP-0.9.31-PLAN.md#101-实施记录2026-12-16)）；原始分析结论不改写。


## 13. 后续结论（2026-12-17 v0.9.32 实施后）

- O-03 已按 [v0.9.32 规划稿](ROADMAP-0.9.32-PLAN.md) 实施并提交 `559236af`（DOCX/PPTX 源文件版本冲突保护，`office-source-conflict` 17/17）；O-04 同步实施并提交 `97f9a099`（PDF 涂黑结果自动验证，`pdf-redaction-verify` 16/16）；实际数字与边界见 [规划稿 §16.1](ROADMAP-0.9.32-PLAN.md#161-实施记录2026-12-17)；原始分析结论不改写。
