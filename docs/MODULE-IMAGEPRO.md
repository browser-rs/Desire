# ImagePro 专章（图片编辑器）

> 2026-12-13 从 `AGENTS.md` 整段搬来（AGENTS 瘦身），内容原样保留。坐标系统、组件边界与实测踩点。

## ImagePro 图片编辑器（v0.8.46 彻底重写）

旧图片编辑器（ImageEditorView/Document/LayerStore/LayersPanel 等）已整体删除，图片相关代码统一在
`apps/macos/Desire/Features/ImagePro/`（文件系统同步组自动纳入，无需改 pbxproj）。目标 = 轻量 Photoshop：
图层 / 选区 / 画笔 / 形状 / 文字 / 裁剪 / 调整 / 滤镜 / 历史，**AI 与人工共用一套命令**。

### 坐标系统（唯一真相）

三个空间，任何换算只能走 `ImageCanvasTransform`（Foundation/CoreGraphics，进 tests/run.sh）：
- **canvas**：画布容器坐标，左上原点、y 向下（= `ImageEventCatcher` 的 NSView bounds）；
- **display**：显示图像素（管线渲染结果，>4096 时可降采样）；
- **base**：底图像素——**编辑真正落笔的空间**（几何逆映射 + 降采样归一）。

铁律：
1. **工具状态一律存 base 像素**（画笔点/选框/套索/裁剪框/文字锚点），不要存画布坐标；
2. 事件入口只做一次换算 `basePixel(fromCanvas:)`，覆盖层只做 `canvasPoint(fromBasePixel:)`；
3. 线宽/半径/字号用 `baseLength(_:)`（画布点 → base 像素）；
4. 命令行 API 的坐标**也是图片像素**（与缩放/平移无关），AI 驱动因此确定性。

### 组件边界

- `ImageCanvasView`：手势 → 文档操作 + 覆盖层（蚂蚁线/套索/形状预览/裁剪框/画笔光标/文字卡）。
  画面通知只在**尺寸真的变化**时回调（`layout()` 每帧都跑，无条件 `recomputeFit` 会把 pan 打回中心 —— "拖动抖"根因）。
- `ImageEditorDocument`：图层账本 + 位图 + 选区 + 历史（一份历史 = 一次拖动/命令）；合成缓存按 revision。
- `ImageEditorRaster`：画笔（软边等距落章）/形状/文字/马赛克/选区蒙版/调节滤镜（复用 ImagePipelineRenderer），
  输入输出全部 base 像素。
- `ImageEditorSession`：文档 + 视口 + 工具设置；`ImageEditorSession.active` 是桥/Agent 的入口；
  `ImageEditorCommands` 是唯一命令实现（`POST /image/edit`、Agent 工具 `editImage`）。
- 旧编辑器拆出来的纯工具（ImageTransforms / ImageSelectionAdvanced / ImageEditPipelineCore /
  ImagePipelineRenderer / ImageBatchEdit* / ImageAICore / ImageEXIF / ImageWatermarkRenderer）仍保留在 ImagePro，
  Agent jobs 与批量编辑继续用它们。

### 实测踩点（改这块前先看）

- **SwiftUI 单键 keyboardShortcut 在 NSView 当第一响应者时可能不触发**（实测 "C" 无效）：单键工具/确认键
  一律在 `ImageEventCatcher.keyDown` 处理（`onKey`），⌘⏎ 走 `performKeyEquivalent`。
- **桥 `key` 参数不能走 `Self.string`**（会 trim 掉 Return/空格）：支持 `return/esc/space/tab/delete` 别名。
- **局部几何值不要被闭包捕获**（NSViewRepresentable 闭包是快照）：事件处理里用当前 @State 现算 transform。
- **验收必须搭桥走真实事件链**：`/editor/synthetic` 合成 NSEvent → 用 `catcherRect`（事件层窗口坐标矩形）
  换算窗口点；命令 API 再走 `/image/edit`。保存后读 PNG 像素断言（画笔 bbox/选区效果/裁剪尺寸）。
- **xcstrings 符号名冲突**：键 "Eyedropper"/"Lasso"/"Magic Wand" 会与 SF Symbol 生成符号撞车导致构建失败，
  改叫 "... Tool"。
- **窄工具轨里不要放 ColorPicker**（会撑爆成一块）；色板放工具选项栏。

## `.desimage` 多代备份历史（v0.9.38 I-09）

- 固定 `.bak` 与 `recover(confirm:true)` 语义不变；成功保存时把旧 `.bak` 轮换进同父目录隐藏目录 `.<targetName>.history/`（最多保留 3 份，当前 `.bak` 之外），失败时回滚目标与 `.bak`。
- `backupHistory` 列出历史版本并标注损坏条目（不崩溃、不改历史）；指定恢复需 `confirm:true` + `backupID`，先复制并校验到临时目录，再原子换入，当前目标保留为 `.bak`，失败回滚。
- 桥 `POST /image/project/backups`、`POST /image/project/recover` 可选 `backupID`；审计 Sheet 展示历史与恢复入口；定向检查 `image-project-history`。

## 备份历史清理与历史版本另存（v0.9.39 I-10）

- 承接 I-09：`ImageProjectBackupHistoryCore` 增加 `Summary`（有效/无效/有效总字节）、`invalidEntries`、`canDelete` 与另存路径校验；`ImageProjectPackageService` 增加 `deleteHistory`（需 `confirm=true`，只删 `.<name>.history` 内指定条目，不碰当前/.bak）、`clearInvalidHistory`（只清理无效条目并返回 removed/kept/remaining）与 `exportHistory`（校验条目有效、output 不能是当前/.bak/历史目录内、输出父目录存在、已存在需 `overwrite=true`；后台复制到隐藏临时文件并回读校验后原子移动，返回 bytes/fileCount/layerCount）。
- 审计 Sheet 显示历史统计（Valid/Invalid/总占用），增加单条删除（确认弹窗）、`Clear Invalid`（确认弹窗）、`Save Copy…`（NSSavePanel，后台另存并刷新列表/提示结果）；工具提示与确认弹窗三语本地化。
- 桥 `POST /image/project/backups/delete`、`/backups/clear-invalid`、`/backups/export`；新增 `imageprojecthistorymanage` 快照；定向检查 `image-project-history-manage`；错误码含 `invalid-input`、`confirm-required`、`history-not-found`、`invalid-output`、`output-exists`、`write-failed`。


## 图像预设库统一迁移包（v0.9.40 I-11）

- `ImagePresetPackCore`（Foundation-only 进 harness）+ `ImagePresetPackService` 统一打包调整/导出/文字/画笔四类预设为 `desire-image-presets/1` JSON：顶层 `{schema, exportedAt, appVersion?, presets}`，只含预设值；文件 ≤1MB、名称 trim 后 1–80 字符、adjust/export/text 各 ≤100、brush ≤50、总计 ≤300；错误码 `invalid-pack`/`unsupported-schema`/`file-too-large`/`too-many-items`。
- 预览逐项规范化：adjust 用 `ImageAdjustParams.clamped` 并限制曲线 16/渐变停靠 8/HSL 8、未知 filter 为 `invalid-filter`；export 校验 format/profile 枚举与 bitDepth、数值 clamp；text 校验颜色与数值范围；brush 用 `ImageBrushPresetCore.normalizedName/isReservedName` + `ImageBrushSettings.clamped`；无效条目列 `{section,index,name,reason}` 不导入，输入内部同名后者 `duplicate-name`。
- 冲突策略：`rename`（默认，追加 ` (Imported)`/` (Imported 2)`…并在 80 字符内截断基础名，新 UUID）、`skip`、`replace`（需 `confirm:true`，保留现有条目 ID 原地更新，不覆盖内置画笔）；按上限计算，失败/超限条目不半写。
- Service：`POST /image/presets/export`（可 `sections` 选择、默认拒绝覆盖已有文件除非 `overwrite:true`、原子写）、`POST /image/presets/import/preview`（只读，返回 `packHash`/counts/valid/invalid/conflicts/existingBefore）、`POST /image/presets/import/apply`（`expectedSHA256` 不符 `pack-changed`）；只写四个既有预设 Store 键（每 Store 一次赋值），不改文档/图层/撤销栈；旧单类 `/image/edit` 命令保持独立。
- UI：`ImageEditorView` 主菜单「Preset Library…」打开 `ImagePresetLibrarySheet`（四类计数、导出勾选、Choose Pack、预览摘要/冲突/无效、策略选择、Replace 确认、成功/错误消息），`ImagePresetPackFixtureView` 快照 `imagepresetpack`；定向检查 `image-preset-pack`。

## 链接源批量重链（v0.9.41 I-12）

- 新增 Foundation-only `ImageSourceRelinkCore` + `ImageSourceRelinkService` + `ImageSourceRelinkSheet`：对打开工程内 `linked/missing` 且无 textSpec/shapeSpec 的图层，扫描单个文件夹（≤4 层、≤3000 文件、跳过隐藏与符号链接，allow png/jpg/jpeg/tif/tiff/webp/bmp/gif）按同名（大小写不敏感、Unicode 预组合）+ 尺寸 + SHA-256 分类 matched/changed/ambiguous/invalid/unreadable/missing/unsupportedLayer；每行最多 8 候选、总行 ≤200、plan 10 分钟过期，不返回图像字节。
- `POST /image/project/sources/relink/preview` 只读扫描；`POST .../apply` 只接受预览候选与映射，重读文件校验候选未被改动（`candidate-changed`）与尺寸/可读性，`changed` 需 `acceptChanged=true`；全量校验通过后调用 `ImageEditorDocument.applySourceRelinkBatch` 一次性更新所有图层来源/像素、只推一步 undo、保留变换/效果/蒙版，源文件只读不写。
- 审计 Sheet 与编辑器入口 `Relink Linked Sources…` 打开 `ImageSourceRelinkSheet`；`imagesourcerelink` 快照；错误码 `invalid-input`、`editor-not-open`、`folder-not-found`、`not-directory`、`plan-not-found`、`plan-expired`、`candidate-changed`、`changed-not-accepted`、`unsupported-layer`、`dimension-mismatch`、`candidate-not-in-plan`、`file-unreadable`；定向检查 `image-source-relink` 21/21。

## `.desimage` 工程整理副本（v0.9.42 I-13）

- 新增 `ImageProjectCompactCore.swift`（Foundation-only，进 harness）、`ImageProjectCompactService.swift`、`ImageProjectCompactSheet.swift`：按 `expectedSet` 统计期望层/蒙版与孤儿普通文件（≤5000 文件/≤2GB，任意包内 symlink 拒绝，缺失期望文件拒绝，孤儿列最多 200 + 全量字节）；复用 `ImageProjectPackageService.inspectPackage(exact:true)`（已改为 nonisolated 共享 helper）与 `ImageTransforms.load` 解码校验。
- 预览 `POST /image/project/compact/preview` 只读；应用 `POST /image/project/compact/apply` 后台复制 manifest 与期望文件（流式 copy + SHA-256/大小回读）到同父临时目录，exact 校验通过后原子安装；覆盖已有输出目录先移备份，失败/验证失败恢复旧输出，成功删除备份并清理临时；源文件字节与 mtime 不变。输出路径拒绝等于源/源内/非 `.desimage`/隐藏/历史/符号链接/缺父目录，已有文件目录规则与 `overwrite` 语义见 BRIDGE。
- `ImageProjectAuditSheet` 新增 `Compact Copy…` 入口打开 `ImageProjectCompactSheet`（预览统计/孤儿列表/保存面板/覆盖确认/结果），`ImageProjectCompactFixtureView` 快照 `imageprojectcompact`；定向检查 `image-project-compact`。

## 分层崩溃草稿与按文档隔离（v0.9.45 I-16）

- 新增 Foundation-only `ImageEditorDraftCore`（进 harness）：结构化 `.draft` envelope（`version:1`、`sourceKey`、`savedAt`、`manifest`、`bitmaps/layers/<uuid>.png`、`masks/masks/<uuid>.png`、canonical `contentHash`），复用 `ImageEditorProjectManifest` 与 `LayerSourceCore` 上限（单资产 50MB/总 500MB、120 层）与严格资产一致性/路径安全校验；旧 `<hash>.png` 像素草稿键沿用 FNV-1a 64 位，作为回退/一次性迁移。
- 草稿键 `fileURL?.path ?? projectURL?.path ?? untitled-<sessionID>`：两个未命名会话互不覆盖；保存/放弃/revert 同时清结构化与旧像素两代草稿及临时/备份残留；结构化损坏/超限时 `draft-fallback-pixel` 回退旧像素且不删坏结构化目录；源文件/工程目录只读。
- `ImageEditorSession` 在 init/load/open 时优先恢复结构化草稿（经 `ImageEditorDocument.restoreProjectForDraft` 保留图层/文字/形状/调整/滤镜/蒙版/裁切并标脏），`ImageEditorView` 文档修订触发防抖保存；`POST /image/edit action:"draft"` 保留旧字段并追加 `structured/legacy/layers/kind/bytes/structuredPath/legacyPath/structuredExists`；`ImageDraftFixtureView` 快照 `imagelayereddraft`；定向检查 `image-layered-draft`。


## 帧序列/逐帧延时 .desimage 往返（v0.9.46 I-17）

- `.desimage` manifest 新增可选 `frameSequence: [UUID]` 与 `frameDelays: [Double]`（版本仍为 1；旧工程缺键解码 nil；显式 `encodeIfPresent`：无帧工程不写键）。保存工程/结构化草稿/压缩副本/备份均沿用同一 manifest 函数自动携带。
- 恢复 `restoreProject` 用 `ImageFrameRoundtripCore.sanitize` 校验：序列须非空、≤120、无重复、全部层存在；延时须与序列等长、有限且 0.02…10 秒。无效序列整组丢弃并记 `frames-invalid`；仅延时无效保留序列、延时回落默认并记 `frame-delays-invalid`；打开工程/恢复草稿成功但不可阻塞图层/蒙版/文字恢复，提示 `Frame sequence ignored (invalid data)` / `Frame delays reset (invalid data)`；`suggestedFrameAnimationDuration` 由首个有效延时钳制或保持默认。
- `POST /image/edit action:"state"` 追加 `frameWarning`（最近加载降级码；保存/新建/重置清除），既有 `frames` 命令/撤销/导出逻辑不变；旧工程/普通图片无帧键。
