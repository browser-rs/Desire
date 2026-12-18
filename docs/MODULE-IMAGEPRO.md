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
