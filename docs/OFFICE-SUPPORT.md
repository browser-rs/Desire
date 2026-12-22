# 办公文件支持矩阵（v0.9.33；2026-12-17 补 Office 批量转换 manifest/取消/失败项补跑）

应用内直开（拖入 / 地址栏 / 最近本地文件）与 Agent 工具使用同一套端上管道，
不依赖 Office、不上传文件。

> **v0.9.45（O-18）**：PDF 工作台支持插入/追加另一份本地 PDF 的页面并撤销：`POST /pdf/pages/insert`（1-based `at` 槽位默认追加、`PageRangeParser` 选择源页、≤300 选中/≤2000 结果/≤100MB，加密/锁定/同源拒绝，源文件只读；`save:true` 保存并回读验证失败回滚，`save:false` 仅内存并走现有保存链路）；`GET /pdf/pages` 查看页数/索引/可撤销/未保存状态，`POST /pdf/pages/undo` 撤销最近页操作（含多页插入）；工作台页菜单与 `PDFPageInsertSheet` 提供入口，快照 `pdfpageinsert`。静态合并/批处理策略不变。
>
> **v0.9.38（O-11）**：源版本冲突保护覆盖全部原位写入口：`DocxRevisionPanel`（修订接受/拒绝与批注添加/回复/删除）、`PPTXCropSheet`（裁剪保存）、`PresentationViewerView`（删除批注）统一接入 `OfficeSourceSnapshot`，冲突时弹出 `OfficeSourceConflictSheet` 可重载/另存副本/取消，不写源文件也不覆盖有效 `.bak`；对应桥端点支持 `expectedSha256`，过期返回 `source-changed`。
>
> **v0.9.37（O-10）**：PDF 打开前只读兼容预检 `POST /documents/pdf/preflight`（不改文件、不返回页面文本/表单值/附件名）：用 PDFKit + 有界 CGPDF 目录扫描给出加密/锁定/签名域/表单字段计数/批注类型计数/附件数（不确定为 `attachmentCount: nil`）/文本层特征，以及 `editLevel`（`full-editor`/`limited-edit`/`read-only`/`unsupported`）和动作风险矩阵（create-forms/flatten-forms/ocr-searchable/redact/watermark/set-password 等与既有拒绝条件对齐；`fill-forms`/`annotate`/`page-organize` 在加密/签名时给出风险提示，锁定则阻断）；PDF 查看器工具条增加 Compatibility… 入口与 `PDFPreflightSheet`，`pdfpreflight` 快照；扫描上限 300 页/5000 批注/200 字段，超限标 `scan-limit-exceeded`。预检只读，不改变现有 PDF 编辑/安全导出路径。
>
> **v0.9.36（O-09）**：打开前兼容预检 `POST /documents/preflight`（只读，不改文件、不返回正文）：扫描 docx/pptx/xlsx ZIP 部件与轻量 XML，给出特性清单（宏/嵌入对象/外链/修订/内容控件/域/文本框/现代与旧注释/图表/SmartArt/共享公式/透视表/数据验证/条件格式/合并单元格/冻结窗格等）、`editLevel`（`full-editor`/`limited-edit`/`unsupported`/`not-scanned`）、诊断与 `summary`；坏包/旧格式（.doc/.ppt/.xls 或 OLE 魔数）/非法类型/超扫描上限明确错误码；docx/pptx/xlsx 查看器增加 Compatibility 入口与 Sheet，`officepreflight` 快照。预检只做部件级/特征级扫描，不替代实际编辑器的逐项校验。
>
> **v0.9.35**：Markdown/白板 PDF 分页改为按 DOM 块/卡片边界（`PrintPaginationCore`）：表格行/段落/卡片原子尽量不跨页，超高 `pre`/卡片允许拆分并记录 `splitCount`/`splitIDs`，输出仍为 A4；坐标不可信、空内容、超 2000 原子或合成失败时明确退回几何切片并标 `pagination="geometric-fallback"` + warning（不静默假称块保持）。`/diag/office-markdown` 与 `/whiteboard/export` 返回 `pagination/pages/avoidedSplits/splitCount/fallbackReason`；白板 PDF 渲染错误/12k 截断字段保留。
>
> **v0.9.33**：Office 文件夹批量转换（`POST /office/batch`）在 `Converted*/manifest.json` 记录逐项状态/错误码/尝试数（覆盖前留 `.bak`，源文件只读），新增 `POST /office/batch/retry` 仅补 `.failed` 项（新 job `retryOf` 原 job、复制 `traceID`，done 输出不重跑）、`GET /office/batch/manifest` 只读摘要，`POST /jobs/cancel` 支持协作取消保留已完成项；`officebatchdetail` 快照。
>
> **v0.9.32**：DOCX 段落/表格编辑器、PPTX 文字/批注编辑器在外部修改源文件后拒绝保存（`OfficeSourceVersionCore` 摘要快照；冲突 Sheet 支持 Reload from Disk / Save Copy / Cancel；桥可选 `expectedSha256`、成功回 `sourceSha256`，冲突不改源与旧 `.bak`）；PDF 涂黑副本导出后自动独立回读验证（页数/边界保持、被涂页无可选择文本、涂黑矩形暗覆盖/亮度、未涂页文字与批注保持；失败删除本次输出且源不变）并提供 `POST /pdf/redaction/verify` 只读复核与报告 Sheet；不宣称 PDF 文档级元数据/附件清除。
>
> **v0.9.31**：表格查看器新增公式状态 chip（`spreadsheet.formula.status`）：读取 workbook `<calcPr>`（`fullCalcOnLoad`/`calcMode`/`calcId`，缺失/损坏安全降级），汇总公式/共享公式/数组公式与缓存展示数，明确区分 `cachedOnly` / `recalcOnOpen` / `recalcManual` / `noFormulas`；保存仍只写 `fullCalcOnLoad="1"` 请求外部重算，不计算/不伪造缓存值；`GET /spreadsheet` 新增 `calcSettings`/`formulaSummary`（旧字段保留），离屏快照 `sheetformulastatus`。
>
> **v0.9.30**：XLSX 冻结窗格在查看器真正按原始坐标显示四区（固定行/列、独立行号栏、隐藏列过滤、结构行高/列宽、跨冻结边界合并只读降级；滚动/选择/编辑保存仍按原始 CellRef；R=0 首行随内容滚动且不参与排序/筛选，CSV/TSV 保留旧首行固定；冻结区超 50% 或单行/列超视口降级普通滚动并在放大后恢复，不改文件）；新增自动化诊断 `/spreadsheet/panes` 与离屏快照 `sheetfrozenpanes`。ImagePro 画布菜单/命令支持按源精度扫描透明边并预览/应用 `setCrop`（8/16 位、阈值/边距/全画布、保存重开与 OpenRaster 导出遵循同一裁切）。
>
> **v0.9.29**：DOCX 段落编辑改轻量 XML 标签扫描器，支持文本框（`w:txbxContent`）内纯文本段落就地编辑（保留首个 run 格式、不可插入/删除；外层 anchor/域/内容控件/修订/表格/图片仍只读），段落新增只读 `fieldInstruction`（`w:instrText` 拼接展示，≤200 字）与 `isTextBox`/`textBoxDepth`，桥 `/documents/docx/parts` 回显、查看器显示 `Text box` 与 `Field: …`，修订模式跳过文本框；`readDocument` 新增 Kindle `.mobi/.azw/.azw3`（Rust 原生 PalmDOC/KF8 未加密取文，回 title/author/format，DRM/HUFF 明确报错）与 ImagePro OpenRaster `.ora` 分层导入/导出（`stack.xml`、`data/*.png`、`mergedimage.png`，覆盖前 `.ora.bak`、zip 校验）。
>
> **v0.9.28**：PDF 对比新增**渲染级视觉对比**（UI 默认开启：A/B/并排/覆盖 + 透明度 + 差异框；
> 每页白底 800px 渲染、通道/alpha 差 >24、变化占比阈值、最多 8 个归一化框，视觉上限 100 页，
> 超出标 skipped；桥 `POST /documents/pdf/compare` 加 `visual?:bool` 默认 false，Agent
> `comparePDFs` 加 `visual` 并在报告追加视觉摘要）。`readDocument` 新增 FictionBook `.fb2`
> （UTF-8/UTF-16/windows-1251；标题/作者/递归 section 标题与段落；跳过 binary/annotation；
> 回 `sectionCount` → Sections）与扁平单文件 ODF `.fodt/.fods/.fodp`（`office:document` 单 XML；
> FODT 段落/标题、FODP `## Slide N` + `slideCount` → Slides、FODS `## Sheet N` Markdown 表格 +
> `sheets` 数组 → Sheets；支持 maxRows/maxCols 与重复行列）。
>
> **v0.9.19**：XLSX 结构（合并单元格/列宽/行高/冻结窗格/超链接）可读可写
> （桥 `GET/POST /documents/spreadsheet/structure`）；DOCX 内嵌图片在查看器里
> 显示、可替换（桥 `/documents/docx/images|html|replace-image`）；PPTX 查看器
> 给图片缩略图并可替换已有图。
>
> **v0.9.23**：XLSX 条件格式可读可写（色阶/数据条/图标集/cellIs/top10/expression；
> 查看器「Conditional Formatting…」sheet、Agent `editDocument op:"conditional"`、
> 桥 `GET/POST /documents/xlsx/conditional`）；未知规则保留，新增的带填充规则追加
> dxf 并引用新索引；公式类规则只写不本地求值；原地写先留 `.bak` 且 `unzip -t`。
>
> **v0.9.27**：PPTX legacy 批注可读可写（`p:cmLst` + `ppt/commentAuthors.xml`；
> 查看器显示/新增/删除、桥 `POST /documents/pptx/comments`、`POST /documents/presentation`
> 返回 comments/commentCount/commentsUnsupported；原地保存留 `.pptx.bak` + `unzip -t` +
> 回读校验，现代 threaded 批注只读标记并拒绝写入）；PSD 导出 16 位文档保持 depth=16
> （大端 16-bit 通道与 8→16 蒙版，8 位路径不变）；`readDocument` 新增 Visio
> `.vsdx/.vsdm`（Rust extract 按 pages.xml 顺序抽 Text，忽略 media/solutions/vba，
> 显示 Pages）。
>
> **v0.9.25**：PDF 查看器「Compare with PDF…」按页文本对比（same/changed/added/removed +
> 行级 diff，可忽略空白/大小写，导出 Markdown 报告；桥 `POST /documents/pdf/compare`，
> Agent 工具 `comparePDFs`；扫描/无文本页标 textless，不做 OCR）；PPTX 图片缩略图右键
> 「Crop Image…」写 `<a:srcRect>`（不碰媒体/布局，默认原地保存留 `.pptx.bak` + `unzip -t`
> + 回读校验，或另存新文件；桥 `POST /documents/pptx/crop-image`）；`readDocument` 新增
> `.odp`/`.odg`（Rust extract 按 `draw:page` 分页取文，跳过批注/脚本）。

| 类型 | 直接查看 | 编辑 | 转换 / 导出 | Agent 工具 |
|---|---|---|---|---|
| PDF | PDF 工作台（大纲/缩略图/批注/搜索/表单；**密码保护可解锁**；**与另一份 PDF 文本/视觉对比** v0.9.25/v0.9.28；**涂黑副本导出后自动回读验证与报告** v0.9.32） | 批注（高亮/下划线/便签/箭头/矩形/**墨迹**，可改颜色/备注）+ 表单字段（文本/勾选/单选/下拉；签名与普通按钮只读）+ **表单创建**（文本/勾选/单选/下拉）+ **页旋转/删除/移动**；**注释 flatten 副本**（栅格化，文本不再可搜索）；**表单 flatten 副本**（v0.9.14：当前值烘进页面、widget 移除；加密/锁定/带签名域拒绝） | → md/txt/docx/rtf/html；**可搜索副本（OCR 不可见文本，中文/英文）**；对比报告 → Markdown | readPdf / pdfPageScreenshot / mergePDFs / splitPDF / **comparePDFs（v0.9.25；v0.9.28 visual）** |
| Word .docx/.doc | 文档查看器（textutil 保结构；**内嵌图片显示**，v0.9.19） | **.docx 正文 + 页眉/页脚段落 + 表格单元格纯文本编辑 + 词句级粗体/斜体/下划线（v0.9.21 ⑦-2）**（查看器「编辑段落」/ editDocument；只改已有 part，保留首个 run 格式，内容控件/域（只读显示 fieldInstruction）/外层 text box anchor/修订/合并/嵌套单元格跳过，写 .bak）；**简单修订可接受/拒绝**（作者/日期/文本；嵌套/表格/域类跳过）；**批注可读写**（v0.9.14：新增/删除单段落批注，写 comments.xml + rels + Content-Types；v0.9.15：回复形成线程，写 commentsExtended.xml，Accept All/Reject All 只处理简单修订、嵌套/移动修订原样保留；外部批注可读）；`.doc` 只读；**内嵌图片可替换**（按文档顺序，输出新文件；同扩展名覆盖 media，异扩展名补 rel/Content-Type） | → pdf | readDocument（正文 + 表格 + 批注 + 外部超链接 + 脚注/尾注）/ editDocument / convertDocument |
| RTF / ODT / ODP / ODG / FODT / FODP / FODS / HTML / FB2 | 文档查看器（ODP/ODG/FODT/FODP/FODS/FB2 只走 readDocument） | 只读 | → pdf | readDocument（ODP/FODP 回 slideCount、FODS 回 sheets、FB2 回 sectionCount） |
| 邮件 .eml / Outlook .msg | 不直接开（Agent 取文） | 只读 | — | readDocument（MIME/CFB 解析为标题 + From/To/Date + 正文 + 附件名/大小清单） |
| PowerPoint .pptx | 演示文稿查看器（标题/要点/备注/**批注** + **图片页/缩略图**，v0.9.15；v0.9.19 缩略图可点开预览；v0.9.27 批注区 + 新增/删除） | **文字就地编辑**（查看器「编辑文字」/ editDocument：普通文本框的标题/正文/备注 + 标准 `a:tbl` 表格单元格，保留首个 run 格式；组合形状只读，合并/嵌套单元格只读，图表/SmartArt 不改；写 .pptx.bak）；**legacy 批注读写**（v0.9.27：`p:cmLst` + `commentAuthors.xml` + slide rels/Content_Types 最小补丁，`.pptx.bak`，现代 threaded 只读）；再导出保留 `p:pic`/rels/media，不重写未编辑 slide；**插入全屏图片页**（PNG/JPEG，另存新文件）；**替换已有图片**（缩略图右键，共用 media 新增一份、只改本页 rel） | → md/txt/html/docx/rtf/pdf（含 Comments）；**.pptx 再导出保留图片** | readPresentation（含 comments/commentCount/commentsUnsupported；`paragraphs:true` 列可编辑段落；回显 images/imageSlides）/ editDocument |
| Visio .vsdx/.vsdm | 不直接开（Agent 取文） | 只读（不碰 media/solutions/validation/vba） | — | readDocument（按 pages.xml 顺序抽 pageN.xml 的 Text；回 pageCount → Pages） |
| 表格 .xlsx/.csv/.tsv | 表格查看器（多工作表/排序/筛选/编辑；xlsx 按 `cellXfs`/`numFmt` 显示日期/百分比/货币/千分位，原始值不变；**合并单元格跨列渲染、文件列宽/行高、超链接可点**，v0.9.19；**冻结窗格四区显示/原始 CellRef 编辑/隐藏列/跨界合并只读/超视口回退**，v0.9.30；**公式缓存/重算状态 chip：缓存值不冒充计算结果**，v0.9.31） | 查看器内编辑；保存 .xlsx 只替换改动过的单元格（未编辑行/单元格的公式/样式/共享字符串/行高逐字节保留，`calcPr fullCalcOnLoad` 让 Excel 打开时重算，先留 `.bak`）；公式可见/可编辑（前导 `=` 写 `<f>`，共享/数组公式只读）；Agent `editDocument` 支持 xlsx（任意工作表、值级/公式）与 csv/tsv；**结构写回**（合并/拆分/列宽/行高/冻结/超链接，桥 `/documents/spreadsheet/structure`，新文件或原地 `.bak`，未编辑表逐字节保留） | → md/csv/tsv/xlsx（值级） | readSpreadsheet / editDocument / tableExport |
| 图片 png/jpg/heic/tiff/gif/psd/ora | 图片编辑器（裁剪/旋转/调色/标注/OCR；PSD 图层 8/16 位导入；OpenRaster `.ora` 分层导入 v0.9.29；**透明边自动裁切 `trimAlpha` 预览/一步应用** v0.9.30） | 编辑 + 历史 | → png/jpeg/heic/tiff（16 位文档支持 16-bit PNG/TIFF）；→ PSD（8 位或 16-bit depth，保留图层/蒙版/组）；→ OpenRaster `.ora`（stack.xml + PNG 图层 + mergedimage，`.ora.bak`、跳过调整层、遵循 cropRect）；图片 → pdf | convertImage / ocrImage |
| Kindle .mobi/.azw/.azw3 | 不直接开（Agent 取文；书架走 Calibre 路径） | 只读（无 DRM，仅未加密 PalmDOC/KF8 文本；HUFF/CDIC 明确报错） | — | readDocument（Rust 原生取文，回 title/author/format → Book 摘要；`document` 命令同样支持） |
| 压缩包 .zip | 压缩包查看器（条目列表/预览/多选解压） | — | 解压全部 / 解压所选；zipFiles 打包 | listArchive / unzipArchive / zipFiles |
| JSON .json/.jsonl/.ndjson/.geojson | JSON 查看器（语法着色） | 格式化/压缩/键排序后保存（.bak） | → csv/xlsx/md/txt | formatJSON |
| Markdown .md/.markdown | Markdown 工作台（预览/表格/代码块/大纲侧栏；v0.9.34 共享表格语义：转义 `\|`、行内代码内竖线、空单元格、对齐；无分隔行不再误判表格；行内代码内强调/链接不替换；围栏语言 class） | 可编辑，原子写 + `.md.bak` | → docx/rtf/html/pdf/txt（v0.9.34 显式源类型，不再用 `<h/<p/<ul` 子串猜 HTML；本地相对图片在文档目录内嵌为 data URI（单图 20MB/总量 64MB 上限，缺失/越界/超限给出 warning）；PDF 打印样式 `pre-wrap`/避切；A4 几何切片且分页边界披露；DOCX/RTF 结构受系统 textutil 能力边界） | writeFile / editFile（文本级）；导出经 `MarkdownExportCore`（显式源类型/资源嵌入/回读） |
| 白板 `.board` / 面板白板 | 结构化有序块（mermaid/chart/note/table/image/flow/mindmap，≤60 块）、评论（≤200）、`desire-board/1`；v0.9.34 `.board` 导入保留评论/schema/块 UUID（追加保留原块与原评论，带走导入块绑定评论与整板评论；桥 `import` 报告 `commentsPreserved/commentsSkipped`） | 面板/桥编辑、Agent 工具（v0.9.34 `insert` 按 1-based index 插入并保留原块，越界/超限拒绝） | → HTML（可见板标题 + note Markdown + 共享表格解析；评论可选附录）、Markdown（表格规范序列化/图片 data URI；`includeComments` 追加 Comments 节）、PDF（整板栅格 A4 切片；v0.9.34 渲染错误/12k 高度截断显式 `complete=false/truncated`；`includeComments` 追加评论 note 块）、PPTX（文本/图片页；v0.9.34 共享表格解析、首 bullet 不再重复为标题）、PNG；`.board` 导出含评论 | 桥 `/whiteboard`（含 v0.9.34 `import`）、`/whiteboard/export`（png/pptx/html/markdown/pdf/board，`comments=1`）；面板导出 Include Comments 开关；`insert` 与桥等价 |

**v0.9.34 办公产物边界**：Markdown DOCX/RTF 走系统 `textutil`——标题/正文/链接与本地图片的实际保留以回读结果为边界，缺失/超限资源在导出 warnings 可见（不静默丢图）；PDF 仍是 WebView 渲染 + A4 几何切片（非文本框/分页重排），长表/代码块可能跨页；白板 PDF 仍为栅格整板切片（不宣称可搜索文本），渲染错误/超 12,000pt 截断会显式标记；PPTX 白板仍为大纲文本/图片页（非完整表格样式）。

**JSON 工作台**：查看器工具条可直接切换格式化 / 压缩 / 键排序 / 缩进档位；
状态条显示字节数、行数、合法性；解析失败显示行号列号并在顶部告警条给出原因。
保存会先把原文件复制为 `.bak`；导出 CSV/Excel 需要数组形态（对象数组 / 数组的数组）。

**演示文稿**：只支持 .pptx（OOXML）。旧版二进制 .ppt 会提示另存为 .pptx。
备注页来自 `ppt/notesSlides`，页码/页脚占位符会被过滤。文字编辑只覆盖普通
`p:sp` 文本框（含备注页），保留首个 run 的 `a:rPr`；组合形状只读，表格/图表/
SmartArt 不在可编辑范围；输出尺寸/版式/主题/动画不重排。v0.9.15 起查看器
解析并显示 slide 里的 `<p:pic>`（含 alt 与框），再导出原样复制、保留原
slide XML、关系、`ppt/media` 与主题；「Insert Image Slide…」可向既有 deck
追加一页全屏 PNG/JPEG，输出到新文件（原文件不动，其余部件逐字节保留）。
**v0.9.19 起已有图片可替换**（PPTX 缩略图右键 / 桥 `replace-image`；共用 media 新增一份、只改本页 rel）；**v0.9.25 起图片可裁剪**（缩略图右键「Crop Image…」/ 桥 `crop-image`：只改该 `<p:pic>` 的 `<a:srcRect>`，不裁剪媒体字节、不动 xfrm/布局；原地保存先留 `.pptx.bak` 并 `unzip -t` + `PresentationReader` 回读，或另存新文件；矩形裁剪支持 0–49% 四边、对边和 ≤98%）。
**幻灯片结构**（v0.9.20 桥 `/documents/presentation/structure`，v0.9.21 进界面：卡片的 ⋯ 菜单与右键菜单）：
复制 / 移动 / 删除 / 隐藏 / 显示，编号一律放映顺序；复制页共享媒体、不继承备注；删除不动节、自定义放映
与跳页链接（确认框里写明）。**隐藏页**的标记按规范写在幻灯片部件的根元素上（`<p:sld show="0">`）——
v0.9.20 把它写在了 `presentation.xml` 的 `<p:sldId>` 上（规范里没有这个属性，别的软件不认）；v0.9.20 写过
的文件仍读得出隐藏页，经任意一次结构操作自动改成规范位置。隐藏的页导出 Markdown / PDF 时跳过。

**邮件**：`.eml`/`.msg` 用端上解析器取正文；附件只列文件名与解码后字节数
（≤50 条，不解码/不落盘）。

**边界**：xlsx 数字格式只做显示（日期/百分比/货币/千分位；未知格式回退原文，
1900/1904 日期系统都支持），编辑预填仍是原始值，保存不新增/修改格式；xlsx 编辑的单元格写值或公式（前导 `=` 写 `<f>`；原公式被新内容替换），
未编辑行的公式/样式保留；共享/数组公式首版只读，不本地求值，只靠 Excel 打开时
`fullCalcOnLoad` 重算；查看器与 Agent 的 xlsx 写回都按格补丁，不再按已载入行重建
整表；PDF 表单只写 AcroForm 控件值，v0.9.12 起支持 JSON/CSV 批量填充与导出（原子预检，未知/只读/签名字段拒绝）；v0.9.13 起注释可加墨迹/改颜色备注并导出**注释 flatten 副本**（逐页栅格化，文本不再可搜索；表单/签名仍不 flatten），不签名；v0.9.14 起表单可导出**表单 flatten 副本**（当前值烘进页面、widget 移除，加密/锁定/签名域拒绝），docx 修订可接受/拒绝简单 `w:ins/w:del`，批注可新增/删除；v0.9.15 起 docx 批注可回复（commentsExtended/paraId 线程，删除只删本次新增的回复），Accept All/Reject All 只处理简单修订、嵌套/移动修订跳过并计数；docx 正文
抽取含段落/表格/批注/外部超链接与脚注/尾注（分隔项跳过、内部锚点不展开），
页眉页脚读取已交付（v0.9.7）且 v0.9.10 起可编辑已有 part（图片/图表仍不抽取）；v0.9.11 起表格单元格可编辑（合并/嵌套/多段落只改第一段，其他内容原样保留）；v0.9.12 起简单表支持插/删行、列与水平合并/拆分（同步 tblGrid；嵌套/垂直合并/复杂表拒绝）；
pptx 读取
不渲染版式/主题（文本大纲 + 图片页；v0.9.19 起图片可替换，v0.9.25 起图片可裁剪；v0.9.27 起 legacy 批注可读可写，现代 threaded 批注只读标记不写，批注作者/时间显示与编辑平台一致）；
查看器路由的压缩包只支持 .zip（`ArchiveKit` 解包支持更多格式，但查看器只挂 .zip）；
HEIC 导出失败会回退 PNG。webp 未接入图片编辑器路由（`imageExtensions` 不含 webp）。
v0.9.30 起 XLSX 冻结窗格四区已在查看器实际显示（v0.9.24 起查看器有结构编辑 Sheet，桥
`/documents/spreadsheet/structure` 与界面入口并存；不再只有桥）。v0.9.19 的其他边界保留：
跨行合并只画锚点行、组合/复杂表等仍有局部只读提示；DOCX 浮动图片可列出/替换但查看器不显示；
替换只覆盖 `word/document.xml` 正文（页眉/页脚图片不在此列）。

## 办公文档多代备份历史（v0.9.39 O-12）

- 支持范围仅 `.docx/.pptx/.xlsx` 的原位写入：旧 `.bak` 在写入前轮换进同目录隐藏 `.<name>.history/backup-<UTC yyyyMMdd-HHmmss-SSS>-<uuid8>/<original-name>`（最多保留最近 3 份；`.bak` 始终是上一版本）。首次保存只创建 `.bak`；第 2 次起产生历史；最旧条目在成功保存后裁剪。
- 全部写入入口统一走 `OfficeBackupHistoryService.beginBackup` / `commitBackup` / `rollbackBackup`：DOCX 段落/表格/修订/批注/格式与保存、PPTX 文字/表格/批注/裁剪/结构操作、XLSX 单元格保存/结构写回/条件格式、桥端点、Agent `editDocument` 与另存副本。写入失败或补丁被拒绝时回滚恢复保存前 `.bak`/历史；源文件冲突检查仍先于备份，冲突不写也不轮换。
- 桥 `POST /documents/backups` 只读列出 `.bak` 状态（available/valid/bytes）与历史条目（每条 `unzip -t` 校验，损坏条目标 `valid:false` 但不删除）；`POST /documents/backups/restore` 需 `confirm=true` + 历史 `id`，先校验所选条目，再快照当前文件（当前进 `.bak`、旧 `.bak` 进历史），临时副本校验后原子替换目标；失败回滚，选中历史条目保留（裁剪时受保护）。错误码：`invalid-input`、`unsupported-type`、`confirm-required`、`history-not-found`、`invalid-backup`、`backup-failed`、`backup-history-failed`、`write-failed`、`restore-failed`。
- 查看器入口：DOCX（DocumentViewerView）、PPTX（PresentationViewerView）、XLSX（SpreadsheetViewerView）头部的「Backup History」按钮/Sheet（确认恢复、成功/失败提示、离屏快照 `officebackuphistory`）；恢复后刷新当前查看器。非支持扩展（JSON/CSV/TSV 等）保持原有 `.bak` 行为且不建历史；历史不影响补丁器/ZIP 校验语义，也不执行文档内容。定向检查 `office-backup-history`。


## 备份历史清理与历史版本导出（v0.9.40 O-13）

- 承接 O-12：`OfficeBackupHistoryCore` 增加 `validateOutputPath`（展开 `~`/标准化；拒绝当前文件、`.bak`、历史目录及其子路径、错扩展、缺父目录、已存在目录/符号链接；普通文件由调用方按 `overwrite` 判定）与 `invalidIDs`；`OfficeBackupHistoryService` 增加 `deleteHistory`（需 `confirm:true`，仅删除历史目录内该直接子目录，校验 ID/containment/目录类型，不碰当前/.bak/其他条目）、`clearInvalidHistory`（需 `confirm:true`，只删除合法 entryID 且 `isValidOOXML` 失败的条目，返回 `removed/removedIDs/remaining/invalidRemaining`）与 `exportHistory`（有效历史源 + 输出守卫；普通文件默认 `output-exists`，`overwrite:true` 才替换；后台 1MB 分块流式复制到同目录临时文件，校验大小与 `unzip -t` 后原子换入，失败清理临时文件；不触碰 current/.bak/history）。
- 桥 `POST /documents/backups/delete`、`/documents/backups/clear-invalid`、`/documents/backups/export`；错误码：`invalid-input`、`unsupported-type`、`confirm-required`、`history-not-found`、`invalid-backup`、`invalid-output`、`output-exists`、`write-failed`。
- `OfficeBackupHistorySheet` 行内新增 Export…（有效行）/Delete（所有行，确认弹窗），底部在有无效条目时显示 Clear Invalid (N)…（确认弹窗），`busyID` 防重复点击并刷新列表；提示说明导出创建新文件、删除只改历史；`officebackuphistory` 快照复用新按钮布局；定向检查 `office-backup-history-manage`。

## 文档属性预览与脱敏副本（v0.9.41 O-14）

- 新增 `OfficeMetadataCore`（Foundation-only）+ `OfficeMetadataService` + `OfficeMetadataSheet`：只支持 `.docx/.pptx/.xlsx`，旧格式/OLE/加密返回 `encrypted-or-legacy-format`；`POST /documents/metadata/inspect` 只读预览 core/app 标准字段与 custom 属性名称/值长度（绝不返回自定义属性值、正文或写盘），坏 XML 仅标 `malformed-*` warning；`OfficeMetadataService.inspect` 修复归档成员大小写比较与 `kind` 返回扩展名。
- `POST /documents/metadata/sanitize` 生成新文件（拒绝等于源/`.bak`/隐藏历史目录、不同扩展名、缺父目录、已存在无 `overwrite:true`；目录/符号链接拒绝）：清除 core 个人/追踪字段、app Company/Manager/HyperlinkBase/Template、移除 `docProps/custom.xml` 与 `_rels/.rels`/`[Content_Types].xml` 对应引用，保留 title/subject（`keepTitle/keepSubject` 可关）、正文/批注/修订/宏；回执警告 `macros-preserved`/`signature-invalidated`（保留宏但不保留签名有效性）。
- 输出先在父目录临时解压重打包并 `unzip -t` + 临时副本回读校验无个人/自定义属性且保留 title/subject，再原子移入；失败清理临时目录/临时包，源文件与 `.bak`/历史不变；`DocumentViewerView` 顶部 `Document Properties…` 入口打开 Sheet；`officemetadata` 快照；错误 `invalid-input`/`not-found`/`unsupported-type`/`encrypted-or-legacy-format`/`invalid-package`/`metadata-too-large`/`invalid-output`/`output-exists`/`write-failed`/`verification-failed`；定向检查 `office-metadata-sanitize` 22/22。

## Office 批注/修订/宏清理副本（v0.9.42 O-15）

- 新增 `OfficeCleanupCore.swift`（Foundation-only，进 harness）、`OfficeCleanupService.swift`、`OfficeCleanupSheet.swift`：支持 `.docx/.pptx/.xlsx`，`POST /documents/cleanup/preview` 返回批注/修订（简单/复杂）/宏部件/签名/能力/警告；`POST /documents/cleanup/apply` 仅复制并重打包白名单变换：DOCX 清批注标记与 `comments*`/`people` 部件+rels+Content_Types、简单修订 accept/reject（复杂嵌套计数跳过）、清宏；PPTX 清旧式批注/commentAuthors/rels/types，现代 threaded 批注请求 removeComments 返回 `unsupported-modern-comments`（仅宏仍可清）、不支持修订；XLSX 仅宏。
- 服务后台解包（≤100MB/5000 文件、unsafe/symlink/旧格式拒绝），重打包 `zip` + `unzip -t` + 二次解包逐文件哈希和未改部件字节比对 + 语义回读（批注/修订/宏消失）后才原子安装；输出复用 `OfficeMetadataCore.validateOutput` 守卫（同扩展名、非源/`.bak`/历史、父存在、symlink/目录拒绝、已存在需 overwrite）；源文件只读；警告 `complex-revisions-kept`/`modern-comments-present`/`signature-invalidated`。
- v0.9.44 O-17：DOCX 清理扩展到全部故事区（`word/document.xml`、`word/header*.xml`、`word/footer*.xml`、`word/footnotes.xml`、`word/endnotes.xml`），批注/简单修订跨故事区计数与回读，批注部件/rels/Content_Types 全量清理；PPTX 通过 `removeModernComments:true` 显式 opt-in 安全删除 `ppt/comments/modernComment*.xml` 部件、rels、Content_Types 与 p188 标记，未知现代结构 fail-closed；仍不支持 PPTX 修订与模板；`officefullcleanup` 快照与 `office-full-cleanup` 定向 E2E。
- 查看器入口：DocumentViewerView(docx)/PresentationViewerView(pptx)/SpreadsheetViewerView(xlsx) 顶部 `Clean Copy…` 打开 `OfficeCleanupSheet`；`OfficeCleanupFixtureView` 快照 `officecleanup`；定向检查 `office-cleanup-copy`。

## PDF 文档属性/批注/附件清理副本（v0.9.43 O-16）

- 新增 `PDFCleanupCore/Service/Sheet`：`POST /documents/pdf/cleanup/preview` 只读计数（不返回值/正文/附件名/批注内容）；`POST /documents/pdf/cleanup/apply` 生成新 `.pdf`，按选项清除文档属性（Info/XMP）、非 Widget 批注/链接、可选表单 Widget（`removeFormFields`）、嵌入附件、可选大纲；源文件只读不变。
- 拒绝加密/锁定/坏/非 PDF/符号链接/同路径输出/缺父目录；已有输出默认 `output-exists`，`overwrite:true` 备份替换失败恢复；扫描上限 300 页/5000 批注/200 字段，`scanLimited` 预览警告、apply 返回 `scan-limited`（不交无法完整验证的清理）；数字签名仅 warning `signature-invalidated`，不修签名。
- 输出临时写→重开回读校验（页数/页框/旋转/文本保持、元数据/批注/附件/大纲目标为 0 或按选项保留、raw 哨兵检查）→原子移入；`PDFViewerView` 导出菜单 `Export Clean Copy…` 打开 Sheet；快照 `pdfcleanup`；定向检查 `pdf-cleanup`。不宣称清除页面内容里绘制的水印/印章/正文，不清理未解锁文档。


## CSV/TSV 方言保存保留（v0.9.46 O-21）

- 读取 CSV/TSV 时检测并保留方言：分隔符（首行引号外 `, ; \t` 最多者）、编码（UTF-8 BOM / UTF-8 / GB18030 回退）、UTF-8 BOM 标记、换行风格（CRLF/LF/CR 多数者）与末尾换行；`SpreadsheetTextDialectCore` 为 Foundation-only 公用实现（进 harness）。
- 查看器保存时在创建 `.bak` **之前**按读取方言重新编码整表（同 RFC 4180 转义、原分隔符/编码/BOM/换行/末尾换行）；目标编码无法表示内容（如 GB18030 遇到不可编码码点）时拒绝保存、flash 本地化提示，且零写：不创建/替换 `.bak`、不改源文件。成功写入用 Data 原子替换并保留 `.bak` 原始字节。
- `GET /spreadsheet` 对 CSV/TSV 返回 `textDialect` 摘要；`POST /spreadsheet/panes/action action:"save"` 返回 `saved`/`dialect`/`summary`，拒绝时 `{ok:false,code:"encoding-unsupported"}`；xlsx 写回/批处理/Agent 默认输出格式不变。


## v0.9.50 O-23 工作表改名跨表公式安全重写

- `.xlsx` 工作表改名不再因公式引用直接拒绝：`XLSXFormulaRewriteCore` 手写公式 tokenizer 重写 worksheet `<f>`（普通/共享主公式/数组/数据表）、条件格式/数据验证 `<formula*>`、workbook `<definedName>`、table `<calculatedColumnFormula>/<totalsRowFormula>` 中的本工作簿旧表引用；支持带引号/撇号/大小写/3D range，规范输出单引号形式。
- 字符串字面量与外部工作簿引用不重写；图表/透视缓存/外部链接等不支持公式载体若含旧表引用即 `formula-unsupported` 零写拒绝；坏语法 `formula-syntax`、超上限 `formula-rewrite-limit`。
- 重写后移除 `calcChain.xml` 并置 `fullCalcOnLoad`；原地写沿用 OfficeBackupHistoryService 备份/回滚，另存不覆盖且先临时目录 `zip`/`unzip -t`/独立回读校验；删除工作表仍对公式引用拒绝（`formula-reference`）。表格/绘图/其他格式不变。
