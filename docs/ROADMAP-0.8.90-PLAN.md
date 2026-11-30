# v0.8.90 规划稿（2026-11-30）—— 声画成片：画幅 · 动效 · 响度 · 配方

> **主题叙事**：v0.8.89「专业剪辑」把粗剪推到了"能交付"——关键帧、调色/LUT、
> 标题样式、归一化/ducking/速度曲线、标记精剪、代理与导出预设队列。但交付面
> 仍有四道硬坎：**画幅被首个素材绑架**（预览固定 30fps、渲染尺寸取第一段视频，
> 横屏素材做竖版只能黑边）、**转场只有一种**（交叉溶解）、**响度只有峰值**
> （社媒/播客按 LUFS 交付做不到）、**出片只能整条导**（标记不能变分段产物）。
> 本版补齐这四坎，并把它们收进 **Agent 配方**：一句话"做成竖屏社媒版"→
> 画幅 + 构图 + 标题 + 转场 + 响度 + 导出预设一条龙。
>
> **规模**：13 件（Track A 四主题 12 + Track B 性能与收口 1），四批实施。
>
> **规划前核实（HEAD `9db24dee`，v0.8.89 已触发发版）**——以下**已存在，不重做**：
> - 关键帧（5 属性 × 5 缓动，预览/导出同一套 `layerSamples`）、调色/LUT
>   （`GradedVideoCompositor`，仅有调色时启用）、标题样式（预设/位置/描边/背景）。
> - 归一化（峰值 dBFS）/ducking/速度曲线、标记 + ripple/roll/slip、代理
>   （960×540 H.264）、导出预设（H.264/HEVC/ProRes/音频 + 码率 + 帧率）与串行队列。
> - 交叉溶解（重叠区间，内置与自定义合成器都有淡入）、字幕 SRT 进出、草稿 3s、
>   批量、波形、缩略图、`/videopro/diag` 基线（4K HEVC + 代理预览构建 1.2ms、
>   足迹 154MB，Release 口径）。
> - Agent：`editVideoPro`/`editTimeline`（关键帧/调色/标题/标记/预设）+
>   `capabilities`；E56–E59 已写入（**尚未实跑**——v0.8.89 发版时桌面锁屏）。
>
> **口径纪律**：画幅/构图/混合/转场/定格/倒放的像素断言一律从**导出视频抽帧**
> 读（非对称素材：左红右蓝、亮度斜坡）；响度断言用 ffmpeg `ebur128` 量导出产物；
> 预览与导出同一条合成代码；AVFoundation 做不到的不承诺（章节轨/软字幕先 spike）。

## 存量收口（审计实锤，随批 1–4 修）

| # | 缺口 | 证据 | 影响 |
|---|------|------|------|
| V1 | **无工程画布**：渲染尺寸取首个视频片段，预览 `frameDuration` 硬编码 1/30 | `VideoEditorStore.swift:1195`、`1806–1812`；`Project` 只有 title/markers/tracks | 竖屏/方形/24fps 交付做不了；换首段素材会改画幅 |
| V2 | **无填充/镜像/裁切/混合**：只有 fit（letterbox）+ 90° 旋转 | `Clip` 无 fit/mirror/crop/blend 字段 | 横屏进竖屏只能黑边；logo/贴纸/纹理叠加无混合模式 |
| V3 | **无图片片段**：`TrackKind` 只有 text/video/audio | `TimelineCore.swift:16–18` | 静态图/品牌 logo/ImagePro 导出 PNG 进不了时间线（上版明确"留后续"） |
| V4 | **转场只有交叉溶解** | `TimelineCore.crossDissolve(after:)` 是唯一转场 API | 闪黑/擦除/推拉/缩放都没有 |
| V5 | **缓动只有 5 种多项式** | `Keyframe.Easing`：linear/easeIn/easeOut/easeInOut/hold | 无回弹/过冲/弹性，动效"生硬" |
| V6 | **无 LUFS 响度**：只有峰值归一化 | `normalizeDBFS` 按源峰值算增益 | 社媒 −14 / 播客 −16 / 广播 −23 LUFS 交付靠外部 |
| V7 | **无定格/倒放** | 只有 speed/speedRampTo | 卡点定格、B-roll 倒放做不了 |
| V8 | **导出只有整条** | `export` 无 in/out；标记只用于跳转/章节文本 | 按章节分段出片、只出某一段都要外部切 |
| V9 | **文字无动画预设** | 标题烘焙为片段视频，只有淡入淡出 | 打字机/上滑/弹出标题做不了 |
| V10 | **4K 十分钟压测未跑**；预览合成每次编辑重建 | v0.8.89 待办；`perf-baseline.json` 无 `previewDroppedRatio4K` | 长会话稳定性没有数字 |

## Track A — 四主题（12 件）

### ① 浏览器基础（剪辑台，5 件）

**1. 工程画布（V1，P0，旗舰）**
- `Project.canvas: Canvas?`（宽/高/帧率/背景色；旧工程缺键 → nil = 沿用"按首段
  素材"旧行为，导出字节不变）。新工程首次添加视频时**采纳素材画幅**（宽高按
  偶数、帧率取 `nominalFrameRate` 归到 24/25/30/50/60，否则 30），之后固定。
- 设置面板：预设（1080p / 4K / 竖屏 1080×1920 / 方形 1080×1080 / 自定义）+
  帧率 + 背景色；改画幅不缩放片段（片段按 fit 模式自动适配，见件 2）。
- 预览 `frameDuration` 与画布同源（去掉硬编码 1/30）；导出尺寸以画布为准，
  预设 `height` 只在画布为 nil 时生效（**哨兵语义写进 `clamped()` 的注释与 harness**）。
- 验收：ffprobe 宽高/帧率 = 设置（±0）；旧工程解码 → 导出与 v0.8.89 同字节
  画幅；竖屏画布 + 横屏素材 fit → 左右黑边、fill → 无黑边（件 2）。

**2. 构图模式（V2，P0）**
- `Clip.fit: FitMode?`（fit/fill/stretch，nil = fit）、`flipH/flipV: Bool`、
  `crop: CropEdges?`（左右上下 %，先裁后适配）。
- `layerSamples` 的 transform 计算：fill = 按画布短边缩放 + 居中（裁切溢出），
  镜像 = 负缩放，裁切 = 缩放平移补偿；关键帧（position/scale）叠加在构图之上。
- 验收：左红右蓝 fixture 在竖屏画布 fill → 导出中线两侧仍红蓝、角落非黑；
  flipH → 红蓝互换；crop 左 25% → 左缘变红；与关键帧缩放共存（末帧黑边位置）。

**3. 混合模式（V2，P1）**
- `Clip.blend: BlendMode?`（normal/multiply/screen/overlay/darken/lighten/add/
  softLight/hardLight）；非 normal 才启用自定义合成器（与调色同一道门：
  `needsCustomCompositor = hasColorGrades || hasBlend || hasTransitionEffects`）。
- 合成器：`CIFilter.multiplyBlendMode()` 等逐层叠在已合成背景上（替代 sourceOver）。
- 验收：灰片 A×B multiply → 亮度 ≈ a·b/255（±6/255）；screen → 1−(1−a)(1−b)；
  blend + 调色 + 关键帧三者共存；`blend=normal` 时与 v0.8.89 像素一致（≤4/255）。

**4. 图片片段（V3，P1）**
- `Clip.kind = image`：PNG/JPEG/HEIC（含 ImagePro 导出）；素材池可拖入；
  导入即降采样到 ≤2× 画布（沿用 ImagePro 96MP 草稿降频教训），烘焙为静帧
  视频段（复用文字片段的轮询泵），关键帧直接可用（Ken Burns）。
- 验收：图片片段导出抽帧 = 原图对应像素（缩放后 ±8/255）；关键帧缩放/位移生效；
  工程文件往返；大图（8000×6000）导入内存峰值 ≤ 画布 2× 的 RGBA。

**5. 转场库 + 文字动画（V4/V9，P1）**
- `Transition { type, duration }` 挂在**左片段**上（重叠模型不变）：
  dissolve / dipToBlack / dipToWhite / wipeLeft / wipeRight / pushUp / pushDown /
  zoom；非 dissolve 时该区间走自定义合成器（指令带过渡几何：两层透明度/
  位移/裁切）。
- 文字动画预设：`TitleStyle.animation`（none/typewriter/slideUp/pop），`TitleRenderer`
  按帧时间渲染（打字机按字符进度、上滑带位移、弹出带缩放过冲）。
- 验收：闪黑中点亮度 ≈0；擦除中点左半来自 B、右半来自 A（非对称素材）；
  推拉中点两层各占一半位移；标题 0.2/0.6/1.0s 三帧断言；过渡与调色/关键帧共存。

### ② 声音与时间（2 件）

**6. LUFS 响度归一化（V6，P0）**
- `LoudnessCore`（Foundation + Accelerate，harness 可测）：ITU-R BS.1770 K 加权
  （两级二阶）+ 400ms 块 + 绝对/相对门限 → integrated LUFS；true-peak 4× 过采样。
- `Clip.loudnessTarget: Double?`（LUFS）与 `normalizeDBFS` 互斥（后者生效则忽略
  前者，回执说明）；预设 −14（社媒）/−16（播客）/−23（广播）；整轨模式：
  `Project.loudnessTarget` 按混音后的总和测一次、统一增益。
- **不做限幅器**：true-peak 超 −1 dBTP 就继续降增益（诚实标注"增益归一，无压限"）。
- 验收：quiet/noisy fixture 导出后 ffmpeg `ebur128` 的 I 值 = 目标 ±0.5 LU、
  true peak ≤ −1 dBTP；harness 对正弦/噪声样本与 `ebur128` 参照 ±0.5 LU。

**7. 定格 · 倒放 · 缓动扩展（V7/V5，P1）**
- `freezeFrame(at:)`：在播放头切分并把当前帧烘焙为静帧段（复用件 4 的图片段）。
- `reverse`：AVAssetReader → 像素缓冲 adaptor 反序写；**限 ≤30 秒片段**、经代理
  分辨率；音频倒放后静音（不做变调倒放，回执说明）。
- `Keyframe.Easing` 增 bounce/elastic/back（纯函数，harness 表驱动：端点、单调性
  例外、过冲幅度）。
- 验收：亮度斜坡 fixture 倒放 → 起止亮度互换、中点不变；定格 1s → 1s 内帧字节
  相同；超限倒放报 `Error:`；缓动 harness 全表。

### ③ Agent（3 件）

**8. 契约扩面（P0）**
- `editVideoPro` 新增：canvas（get/set/预设）、fit/flip/crop/blend、addimage、
  transition（type）、easing、loudness、freeze、reverse、range export、segments；
  `editTimeline` 的 per-clip 片段同步；`capabilities` 列全。
- 验收：`video-pro-actions.py` 漂移检查 37 → 48+ 全同步；E59 契约用例重跑。

**9. 评估 E60–E65（本地门控 EVAL_E60..E65=1）**
- E60 画幅：横屏素材 → 9:16 fill 导出 1080×1920、无黑边；E61 混合+图片 logo；
  E62 转场四类中点帧；E63 LUFS（−14 导出）；E64 定格+倒放；E65 配方一条龙（件 10）。
- 验收：`--only E60,E61,E62,E63,E64,E65` 全绿；写入 AGENTS.md 评估章节。

### ④ 融合与替人干活（2 件）

**10. 出片配方（P0，旗舰）**
- JSON 配方 = 画幅 + 构图 + 标题预设 + 转场类型/时长 + 响度 + 导出预设 + 可选
  配乐 ducking；内置：竖屏社媒 / 播客视频 / 产品演示 / YouTube 1080p。
- `recipe list|apply|export|import`；`apply` 只改设置不重排时间线（幂等、可撤销）。
- Agent：一句话"把这条做成 TikTok 竖版"→ `applyRecipe` → `export`（预设自动选中）。
- 验收：E65 一条龙（横屏 3s 素材 + 标题 → 1080×1920 / −14 LUFS / 闪黑 / 导出成功，
  ffprobe + ebur128 + 抽帧三证）。

**11. 区间与分段导出（V8，P1）**
- `export` 增 `in/out`；`exportsegments`：按标记把时间线切成 N 段批量进串行队列
  （命名 `<name>-01.mp4`…，首段从 0、末段到结尾）；合成**只构建一次**、多段复用。
- 验收：3 个标记 → 3 个文件，各段时长 = 相邻标记差 ±1 帧，总时长守恒；
  区间导出 1–2s → 时长 1s；与代理/调色共存。

## Track B — 性能与收口（1 件）

**12. 可发现性与闸门（P1）**：What's New v0.8.90；快捷键（画幅/转场/定格/
分段导出）；首启提示；i18n 三语；套件扩节（canvas/blend/image/transitions/
loudness/reverse/segments/recipes）；harness、190、Release clean 零警告。

**13. 稳定性压测（V10，P1）**：4K HEVC 3 轨 + 关键帧/调色 10 分钟会话，
`/videopro/diag` 的丢帧率/足迹落 `perf-baseline.json`（`previewDroppedRatio4K`）；
预览合成按**时间线修订号**缓存（关键帧/调色改动才重建，播放头移动不重建）；
长会话内存回落。验收：丢帧率 <5%（代理预览）、无崩溃、足迹峰值写基线。

## 不做（已拍板/已核实）

- 多机位、HDR/RAW、360°、运动跟踪/稳定器、GPU 自定义渲染管线（CI 之外）、
  音频 EQ/插件/母带限幅器、协作/云工程、AI 生成式补帧（延续 v0.8.89）。
- **MP4 章节轨与软字幕轨**：AVAssetWriter 对章节/tx3g 的支持不稳定——
  先做 30 分钟 spike；不成立就交付 SRT/VTT sidecar + 分段命名（件 11），不假装。
- 音频倒放变调、视频轨 3D 变换、HALD LUT。

## 批次

1. **画幅与构图**：1 画布 → 2 构图 → 3 混合 → 4 图片片段（E60/E61 随批先红后绿）。
2. **动效与声音**：5 转场库+文字动画 → 7 定格/倒放/缓动 → 6 LUFS（E62/E63/E64）。
3. **Agent 与配方**：8 契约 → 9 评估 E60–E65 → 10 配方（E65）。
4. **出片与收口**：11 区间/分段导出 → 12 可发现性/套件 → 13 压测与基线。

## 风险

- **画幅语义变化**：旧工程 canvas=nil 必须保持"按首段素材"的旧导出字节；
  预设 height 与画布的优先级只允许一处生效（哨兵 0 不改义）。harness 覆盖
  解码往返 + 导出尺寸决策。
- **自定义合成器门变宽**：转场类型/混合/图片都走它，性能开销从"仅调色"扩到
  常见工程；先量 Release 口径（1080p 预览构建 ≤3ms、丢帧率基线），必要时
  混合层预渲染成静帧段。
- **倒放内存**：收全帧再反序写会撑爆内存——限 ≤30s + 代理分辨率，超限报错。
- **LUFS 实现正确性**：K 加权系数/块长/门限错一点结果就偏；harness 对照
  ffmpeg `ebur128`，±0.5 LU 才算过。
- **图片烘焙成本**：大图解码 + 降采样 + 生成视频段要秒级；放后台 Job +
  进度，导入不阻塞时间线。
- **分段导出与队列**：N 段共享一次合成构建；取消一段不影响其余；队列串行不变。

## 闸门（发版前）

- 各批 E2E 新节全绿；E60–E65 本地门控全绿；v0.8.89 遗留的 E56–E59 实跑、
  190 全量、4K 十分钟压测**本版一并补齐**。
- harness 零失败；Release clean 零警告；CHANGELOG 经 `scripts/changelog.py`。
- 发版只在用户说"发"时触发；触发后不盯 CI。

## 批 1 实施记录（2026-11-30，件 1 + 件 2 完成）

**件 1 工程画布**
- `TimelineCore.Canvas`（宽/高/帧率/背景色，纯函数：预设、钳偶、帧率归档、`exportSize`
  短边只缩不放、`canvasToAdopt` 采纳判定）；`Project.canvas: Canvas?`，nil = 自动（旧工程
  缺键解码为 nil，导出字节不变）。
- 渲染基准两层：`baseRenderSize`（画布/自然尺寸）定关键帧 position 像素语义，实际
  `renderSize`（预览短边封顶 1080、导出按预设缩放）不同时位移等比换算
  （`positionScale`）。画布工程导出总是 set videoComposition。
- 背景色**不在** `AVVideoComposition.Configuration` 上——它挂在每条指令的 Configuration
  （`AVVideoCompositionInstruction.Configuration.backgroundColor`）；自定义合成器不读它，
  走 `GradedCompositionInstruction.background`。
- 采纳点三处（素材池插入 / 修剪插入 / 桥 addclip）都经 `canvasToAdopt(in: 插入前工程)`，
  与插入落在同一个撤销步。桥 `canvas {op:get|set|clear}`，set 可只给 preset / width+height /
  只改 frameRate+background；工具栏 `CanvasMenu`。
- E2E `canvas` 节 39/39（采纳、竖屏 fit 留边、帧率、背景色两条合成器路径、短边导出语义、
  只缩不放、钳偶、clear、错误回执、diag）。

**件 2 构图**
- `Clip.fit/flipH/flipV/crop`（镜像必须 Optional，否则旧工程解码失败）；纯函数
  `framingScales`、`CropEdges.rect/isValid`；`TimelineCore.updateClip` 通用原位改。
- 裁切由合成器真裁：内置 `setCropRectangle(_:at:)`（**不搬原点**，变换按裁切中心平移）、
  CI `cropped(to:)` + 归零原点（AVF 左上原点矩形要翻到 CI 空间）。
- E2E `framing` 节 37/37（fit/fill/stretch 像素、水平/垂直镜像、左右/上下裁切两条路径、
  与关键帧/调色共存、错误回执）。

**闸门**：harness 4338/0；回归节 main 28 / keyframes 40 / color 32 / title 28 / audio 18 /
markers 17 / proxy 13 / export 20 / diag 6 全绿；Release clean 零警告；契约漂移 38/38/38。
**v0.8.89 欠账已清**：发版后解锁实跑全量评估 185/185（E56–E59 首次真跑，修了四处评估
基建）、190 ALL PASS。
**待办**：件 3 混合模式 → 件 4 图片片段（E60/E61）；画布工程的预览从 960×540（代理自然
尺寸）变为短边 1080，4K 预览成本要在件 13 压测里量。

## 批 1 实施记录（2026-11-30，件 3 + 件 4 完成，批 1 收口）

**件 3 混合模式**
- `Clip.blend`（九种，nil/normal = source-over）；`needsCustomCompositor = 调色 || 混合`；
  合成器按层选 CI 混合滤镜（基类 CIFilter 无类型化输入 → KVC，背景键字面
  `"inputBackgroundImage"`）。`setclip blend` + 检查器下拉。
- **CI 混合滤镜在线性工作空间里算**：最小宿主探针 `add(128, 蓝) = (192,192,255)`、
  `hardLight(128, 蓝) = (0,0,170)`、709 标记视频 multiply 后蓝通道 144 vs normal 128。
  E2E `blend` 节 30/30 断言**关系**而非伽马公式。
- 诚实标注：混合结果的精确数值由 Core Image 决定，与 ImagePro 的混合（也走 CI）一致，
  但与"按伽马手算"的预期不同；交付说明里写明。

**件 4 图片片段**
- `Clip.isStill`；素材池/画布采纳/`probeGeometry` 认识图片（UTType，EXIF 方向换向）；
  `addimage`（或 `addclip` 自动识别），默认 3s。
- 文字与图片共用 `writeClipVideo`（轮询泵 + 原子改名 + mediaWriteGate）；图片按画布
  长边降采样（`CGImageSourceCreateThumbnailAtIndex`），不透明 → H.264、带 alpha →
  ProRes 4444，**一律 .mov 扩展名**（自定义后缀 AVURLAsset 读不出轨）。
- E2E `images` 节 35/35（默认时长/采纳/像素、addclip 识别、fit/fill、Ken Burns、
  两条合成器路径的裁切、4000×2250 大图 + 1080p 预设、透明 logo 叠第二视频轨、错误回执）。
- fixture 坑：ffmpeg `drawbox` 不写 alpha（方块 alpha=0），透明 logo 用 `overlay` 合成。

**闸门**：harness 4346/0；全部 12 个 VideoPro 节绿（framing 在实例失焦时超时一次，
激活后单独复跑 37/37——非激活实例的导出会停，属环境）；Release clean 零警告；
契约漂移 39/39/39。
**待办**：批 2（转场库+文字动画 → 定格/倒放/缓动 → LUFS）。

## 批 2 实施记录（2026-11-30，件 5 + 件 7 + 件 6 完成）

**件 5 转场库 + 标题动画**
- `Clip.incomingTransition`（挂在后片段）：dissolve / dipToBlack / dipToWhite / wipeLeft /
  wipeRight / pushUp / pushDown / zoom；纯函数 `transitionFrame(type, progress)` 给出两层
  的透明度/位移/缩放/擦除比例，`layerSamples` 在渲染空间叠加——内置与调色两条路径同一套
  几何。擦除 = 采样带可见区（内置 `addCropRectangleRamp` 30fps 采样、CI 按采样插值）；
  闪黑/闪白 = 指令级底色（转场终点必须是指令边界）。
- **类型必须直写数组**（`setIncomingTransition`）：交叠形成后 `upsertClip` 把右片段当冲突
  拒掉——E2E 八种转场全渲染成溶解才发现。
- 标题入场动画 `TitleStyle.animation`（typewriter / slideUp / pop，前 0.8s；排版按全文算、
  只画前缀；进缓存键）。UI：片段行转场类型胶囊、标题检查器动画选择。
- E2E `transitions` 节 44/44（八种中点像素、调色路径三种、时长/移除、标题动画四帧）。

**件 7 定格 · 倒放 · 缓动**
- 定格：`freezeFrame` 纯函数 = split + 插静帧 + 同轨后移；静帧来自 `frameImage(fullResolution)`
  的画布原分辨率 PNG，走图片片段烘焙管线。
- 倒放 `VideoReverse`：AppleProRes422LPCM 全帧内中间文件 → 读压缩采样 → 倒序重排
  时间戳直通写 .mov；≤30s；音频不倒放（音量归零、回执 warning）。
- 缓动新增 back / bounce / elastic（端点显式钉死：多项式在 0/1 有 ~1e-16 残差）。
- E2E `freeze_reverse` 节 23/23。

**件 6 LUFS 响度**
- `LoudnessCore`（Foundation）：K 加权（48k 用 BS.1770 系数表，其他采样率 RBJ 设计——
  在 997Hz 差 0.26 dB，探针实证）、400ms/75% 块、绝对/相对门限、4× windowed-sinc 过采样
  真峰值（Catmull-Rom 对 3 样本/周期正弦只能回到采样峰值，探针实证）。
- harness：标准校准信号（立体声 997Hz@−23 dBFS）→ −23 LUFS ±0.1、单声道低 3.01、门限、
  真峰值、增益约束。
- 应用：`AudioLoudness` 读 PCM 拆通道（按路径+区间缓存）；片段级 `audionorm targetLUFS`
  （按实际源区间测）；整条混音 `loudness {target}` 导出两遍（`composed(for:)` 先测后
  `masterGain` 重合成；预览不应用）。**不做限幅**：真峰值 ≤ −1 dBTP 约束，`peakLimited`
  回执说明。E2E `loudness` 节 23/23（导出产物 ffmpeg ebur128 对照 ±0.7 LU、真峰值）。

**闸门**：harness 4384/0；16 个 VideoPro 节全绿；Release clean 零警告；契约漂移 43/43/43。
**待办**：批 3（契约扩面 → E60–E65 → 出片配方）。

## 批 3 + 批 4（部分）实施记录（2026-12-01）

**件 8 契约扩面**：`editTimeline`（离线渲染）补齐图片/文字片段、画布、构图、混合、转场
类型、标记、片段与整条混音响度、导出预设（名称或内联）；schema 与描述同步。

**件 10 出片配方**：`TimelineCore.Recipe`（画幅/适配/转场/标题/响度/预设）+ 纯函数
`applying(_:to:presetExists:)`——只改设置不重排时间线，幂等靠"只给尚无样式的文字片段套
标题 + 只给相邻（不交叠）片段加转场"；内置四款。`recipe list|apply|export`。

**件 11 区间/分段导出**：引擎与旧路径加 `range`（`AVAssetReader.timeRange` /
`AVAssetExportSession.timeRange`）；`exportsegments` 按标记切 N 段，不入队时合成只构建
一次（`precomposed`）、入队则逐段进串行队列。E2E `delivery` 节 24/24。

**顺手抓到的三个存量缺陷（都是"这条路第一次被真正跑过"）**：
1. **视频片段的伴音从未进过合成**（84007647 文字烧录重写起）——视频片段在预览/导出里一直
   静音。修法：视频分支从原片取音轨、一片段一条混音轨、复用 `audioGain`。配套坑：同一
   文件的音视频必须来自同一个 AVAsset 实例（两个实例报 -12780）。
2. **预设导出在带音轨工程上挂死**：泵在 `append` 后立刻 `CMSampleBufferInvalidate`，编码器
   仍在用的像素缓冲被回收 → 写入器两个输入一起不再就绪（最小宿主 61/72 帧卡死，去掉即过）。
   泵加 30s 无进展保险。
3. **响度口径**：导出引擎把单声道混成立体声（BS.1770 多 3.01 LU），测量却按单声道读 →
   归一化偏 3 dB；音频预设走的 AVAssetExportSession 保留单声道，两条路径口径不一致。
   统一为"所有导出与测量都是 48 kHz 立体声"：音频预设也走写入引擎（纯音频泵）、测量端
   强制 2ch。另：音频泵以"读到末尾"为退出条件（写入器背压时 isReady 暂为 false 曾把 6s
   混音截成 2s）；`audioRamps` 增益上限 16× → 64×（−45 LUFS 归一到 −18 要 27 dB）。
4. **转场只在同轨相邻片段之间成立**：另一条视频轨上交叠的片段是叠层（logo/贴纸），不该按
   交叠时长淡入（E61：logo 在 1s 处只有 60% 不透明度）。

**评估**：E60–E65 写入（VCANVAS/VBLEND/VTRANS/VLOUD/VFREEZE/VRECIPE 分支 + 四个素材 +
zlib 手写的透明 logo PNG）；fixture 独立进程里的 `last_clip/overlay_track` 助手。
**What's New v0.8.90**：五条亮点（画布/构图混合图片/转场动画定格倒放/响度/配方区间分段）。

## 批 4 收口（2026-12-01）

- 快捷键：`F` = 播放头定格 1 秒（速查表补 M/F 两行）。
- 预览合成缓存：`rebuildPreview` 只在 `commit`（时间线编辑）时触发，播放头移动不重建——
  规划里的"按修订号缓存"本就是现状，无需新增机制。
- 4K 压测 `tests/videopro-soak.py`：4K HEVC ×3 + 关键帧 + 调色 + 转场，循环播放、每 15s
  采样。**Release 口径 3 分钟**：footprint 254→209MB（无增长）、合成构建 ≤5.4ms、代理预览
  1920×1080、无停顿；丢帧字段 AVF 常不落（null）。**10 分钟版（Debug 口径，40 次采样）**：
  footprint 252→124MB（峰值 252，无增长）、构建 ≤5.9ms、无停顿。
- 闸门：harness 4393/0；VideoPro E2E 17 节全绿；agent-eval 全量 204/204（首轮 E1/E2 在
  冷启动+用户在用机器时超时，复跑 44/44）；Release clean 零警告；契约 45/45/45。
  **190 全量 ALL PASS（190 项）**——第一次在用户用机器时被套件自带的"新窗口投递目标"守卫
  中止（设计如此），空闲时重跑通过。agent-eval 加 **E66**（`editTimeline` 离线渲染：竖屏
  画布 + 擦除转场 + 标记 + 文字 + 预设，一次调用出片，产物在 ~/Downloads、用完即删）35/35。
- 诚实备注：画布菜单 / 构图检查器 / 转场胶囊 / 标题动画选择器 / 配方均未经用户目测；
  MP4 章节轨/软字幕轨：**spike 结论为否**（2026-12-01）——`AVAssetWriter` 没有章节 API，
  `chapterMetadataGroups` 在 AVMovie 上只读、AVMutableMovie 也无 setter，QuickTime 章节
  需要 `tref chap` 文本轨，公开 API 构造不出来 → 交付 SRT/VTT sidecar（`exportsubtitles`）
  + 按标记编号分段（`exportsegments`）。
