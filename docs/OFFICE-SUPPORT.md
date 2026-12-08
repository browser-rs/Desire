# 办公文件支持矩阵（v0.9.4；2026-12-08 校正工具名与编辑边界）

应用内直开（拖入 / 地址栏 / 最近本地文件）与 Agent 工具使用同一套端上管道，
不依赖 Office、不上传文件。

| 类型 | 直接查看 | 编辑 | 转换 / 导出 | Agent 工具 |
|---|---|---|---|---|
| PDF | PDF 工作台（大纲/缩略图/批注/搜索/表单） | 批注 + 文本表单字段（勾选/单选/签名只读） | → md/txt/docx/rtf/html | readPdf / pdfPageScreenshot / mergePDFs / splitPDF |
| Word .docx/.doc | 文档查看器（textutil 保结构） | **.docx 段落纯文本编辑**（查看器「编辑段落」/ editDocument；保留首个 run 格式，内容控件/域/修订段落跳过，写 .bak）；`.doc` 只读 | → pdf | readDocument / editDocument / convertDocument |
| RTF / ODT / HTML | 文档查看器 | 只读 | → pdf | readDocument |
| 邮件 .eml / Outlook .msg | 不直接开（Agent 取文） | 只读 | — | readDocument（MIME/CFB 解析为标题 + From/To/Date + 正文） |
| PowerPoint .pptx | 演示文稿查看器（标题/要点/备注） | 只读 | → md/txt/html/docx/rtf/pdf | readPresentation |
| 表格 .xlsx/.csv/.tsv | 表格查看器（多工作表/排序/筛选/编辑） | 查看器内编辑；保存 .xlsx 只替换改动过的单元格（未编辑单元格的公式/样式/行高原样保留，`calcPr fullCalcOnLoad` 让 Excel 打开时重算，先留 `.bak`）；Agent `editDocument` 支持 xlsx（首表、值级）与 csv/tsv | → md/csv/tsv/xlsx（值级、单表） | readSpreadsheet / editDocument / tableExport |
| 图片 png/jpg/heic/tiff/gif/webp | 图片编辑器（裁剪/旋转/调色/标注/OCR） | 编辑 + 历史 | → png/jpeg/heic/tiff；图片 → pdf | convertImage / ocrImage |
| 压缩包 .zip | 压缩包查看器（条目列表/预览/多选解压） | — | 解压全部 / 解压所选；zipFiles 打包 | listArchive / unzipArchive / zipFiles |
| JSON .json/.jsonl/.ndjson/.geojson | JSON 查看器（语法着色） | 格式化/压缩/键排序后保存（.bak） | → csv/xlsx/md/txt | formatJSON |
| Markdown .md/.markdown | Markdown 工作台（预览/表格/代码块） | 可编辑，原子写 + `.md.bak` | — | writeFile / editFile（文本级） |

**JSON 工作台**：查看器工具条可直接切换格式化 / 压缩 / 键排序 / 缩进档位；
状态条显示字节数、行数、合法性；解析失败显示行号列号并在顶部告警条给出原因。
保存会先把原文件复制为 `.bak`；导出 CSV/Excel 需要数组形态（对象数组 / 数组的数组）。

**演示文稿**：只支持 .pptx（OOXML）。旧版二进制 .ppt 会提示另存为 .pptx。
备注页来自 `ppt/notesSlides`，页码/页脚占位符会被过滤。

**边界**：xlsx 编辑的单元格写值（原公式被字面值替换），未编辑单元格的公式/样式保留；
整表另存仍可能按值级重写；pptx 读取不渲染版式/主题/图片（文本大纲）；
查看器路由的压缩包只支持 .zip（`ArchiveKit` 解包支持更多格式，但查看器只挂 .zip）；
HEIC 导出失败会回退 PNG。
