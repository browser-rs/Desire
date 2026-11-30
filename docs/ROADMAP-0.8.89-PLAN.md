# v0.8.89 规划稿（2026-11-30）—— 专业剪辑：调色 · 关键帧 · 声音 · 出片

> **主题叙事**：VideoPro 在 v0.8.28–31 完成了多轨时间线、速度/音量包络、
> 交叉溶解、文字烧录、字幕、草稿与后台导出，之后几版都在补浏览器与 ImagePro。
> 本版回到剪辑台，补**专业剪辑的四块硬骨头**：画面（关键帧动画 + 调色/LUT）、
> 声音（归一化/ducking/速度曲线）、出片（代理 + 导出编码预设 + 队列）、
> 以及可发现性与 Agent 契约。目标是让"粗剪"进到"能交付"。
>
> **规模**：12 件（Track A 四主题 9 + Track B 性能与收口 3），四批实施。
>
> **规划前核实（HEAD `b2515b0d`，v0.8.88 已发版）**——以下**已存在，不重做**：
> - 时间线：多轨（video/audio/text）、片段 start/duration/sourceStart、
>   split/trim/move/delete/select、轨道静音/排序、重叠冲突、撤销/重做。
> - 片段效果：速度（0.25–4×）、音量（0–2）、淡入/淡出、音量包络、90° 旋转；
>   交叉溶解（相邻片段）；文字片段烧录（ProRes 4444 段，淡入淡出）。
> - 字幕：SRT 导入成文字轨、导出 SRT。
> - 预览：AVPlayer + 合成（AVMutableComposition/VideoComposition），编辑后重建。
> - 导出：AVAssetExportSession HighestQuality + 目标高度 + 纯音频；后台 Job +
>   产物历史 + 取消。
> - 草稿 3s、批量（VideoBatchStore）、波形、缩略图、源监视器、检查器效果行。
> - Agent：`analyzeMedia` / `listDetectedMedia` / `editTimeline`（含包络/转场）。
>
> **口径纪律**：关键帧/调色/LUT 的像素断言从**导出视频抽帧**读，不靠 UI 目测；
> 预览与导出同一条合成代码（避免"预览好看、导出不对"）；性能数字 Release
> 口径、先量后做；AVFoundation 做不到的（自定义编码器码率之外的插件）不假装。

## 存量收口（审计实锤，随批 1–4 修）

| # | 缺口 | 证据 | 影响 |
|---|------|------|------|
| V1 | **无关键帧**：片段只有静态 speed/volume/fade/rotation | `TimelineCore.Clip` 无 keyframe 字段 | 运镜/淡入淡出/缩放动画做不了 |
| V2 | **无调色/滤镜/LUT** | Clip 无 color/filter；合成只做转场/旋转/文字 | 画面风格化必须外部 App |
| V3 | **文字无样式**：只有 text 字符串 | `addTextClip` 只有内容；烧录用默认字体/位置 | 标题/字幕条不能按品牌排版 |
| V4 | **无代理**：4K/HEVC 直接进时间线 | 预览每次重建合成，源码原分辨率 | 高码率素材预览卡顿、风扇狂转 |
| V5 | **导出只有 HighestQuality + 高度** | `export()` 用 AVAssetExportSession 单预设 | 不能按平台/码率/编码交付 |
| V6 | **无标记/章节、无 ripple/roll/slip** | 命令表只有 split/trim/move/delete | 精剪效率低；删片段留空档 |
| V7 | **无速度曲线/音频归一化/ducking** | speed 恒定；audioMix 只有 volume/fade | 卡点/变调/人声压音乐做不了 |
| V8 | **无 Agent 契约/capabilities** | `editTimeline` 不含 keyframes/color/title/markers/export preset | Agent 用不上新能力，闭环无回归 |
| V9 | **播放性能无基线** | 无帧率/丢帧探针；合成每次编辑重建 | 4K 多轨是否可剪没有数字 |
| V10 | **标题/字幕无安全区/预设** | 文字烧录无位置/描边/背景 | 社媒/竖屏交付要外部对位 |

## Track A — 四主题（9 件）

### ① 浏览器基础（剪辑台，3 件）

**1. 关键帧动画系统**（V1，P0，旗舰）
- 片段新增 `keyframes: [Keyframe]`，属性：`positionX/Y`、`scale`、`rotation`、
  `opacity`（以及 `volume` 复用现有包络）；每属性独立轨道。
- 时间线 UI：选中片段展开关键帧轨道（菱形标记、拖拽移动、右键添加/删除）；
  检查器属性旁菱形按钮"在播放头打关键帧"；播放头吸附。
- 插值：linear / easeIn / easeOut / easeInOut / hold（先四档）；值在两个关键帧
  之间按归一化时间求值。
- 合成：预览与导出用**同一求值器**；画面属性经 custom compositor 或
  AVVideoComposition 的 layer instruction（transform/opacity）逐帧应用；
  音量走 AVMutableAudioMix 自动化（已有包络可复用）。
- 验收：导出 3 秒片段（位置 0→100、不透明度 1→0），抽帧 0/1.5/3s 断言
  位移/透明度单调；ease 与 linear 中间帧位置不同；撤销/重做恢复关键帧。

**2. 调色与滤镜（含 LUT）**（V2，P0）
- 片段级 `colorAdjust`（曝光/对比/饱和/色温/色调/高光/阴影/锐化/暗角）+
  `lutURL`（.cube 3D LUT 导入，含 identity 对照）+ 内置滤镜（黑白/暖/冷/
  胶片/清晰）。
- 预览/导出同源：custom compositor 里逐帧 CI（CIContext + CIColorControls/
  CIColorCube），先 1080p 预览，导出全分辨率。
- 验收：曝光 +1 后抽帧平均亮度 **+≥20%**；LUT 应用后像素与原图差异 ≥阈值、
  identity LUT 差异 ≈0；预览抽帧与导出抽帧同参数差异 ≤ 小容差。

**3. 标题设计器**（V3/V10，P1）
- 文字片段增 `titleStyle`（字体/字号/颜色/描边/阴影/背景/对齐/位置/安全区）；
  内置预设（下三分之一/字幕/标题/竖屏封面）；画布预览可拖位置。
- 烧录沿用 ProRes 4444 段，但按样式渲染；字幕导入可选"套用字幕预设"。
- 验收：导出抽帧在指定位置命中文字色块；描边/背景开启后包围盒扩大；
  预设切换改变位置/字号（像素断言）。

### ② Agent 基础（2 件）

**4. 命令契约同步 + capabilities**（V8，P0）
- `VideoProCommands` 新增 `keyframe`（add/move/remove/list）、`color`
  （set/lut/clear）、`titlestyle`、`marker`、`speedramp`、`proxy`、
  `exportpreset`；`state` 输出 capabilities 清单（与命令表同源）。
- `editTimeline` 描述同步新参数；回执带求值后的关键帧值/导出预设字段。
- 验收：capabilities 与命令表零差异（harness/桥断言）；每个新命令有
  成功/失败回执样例；Agent 能"读回"自己写的关键帧。

**5. E56–E59 评估**（P0）
- E56 关键帧：写入→导出→抽帧断言位置/透明度/ease。
- E57 调色/LUT：预览帧与导出帧亮度/色彩差。
- E58 标题：位置/样式/预设像素断言。
- E59 契约：capabilities/回执/Agent 走一遍 keyframe+color+exportpreset。

### ③ 融合（2 件）

**6. 关键帧/调色的 Agent 闭环**（V1/V2，P1）
- 桥/工具提供"抽当前帧"（`frame` 命令 → dataURI），Agent 可看预览；
  `look`-式流程：抽帧 → 设关键帧/调色 → 再抽帧对比 → 微调。
- 验收：Agent 用 `frame` 前后抽帧，断言差异方向正确；无头环境不依赖 UI。

**7. 声音与节奏**（V7，P1）
- 音频归一化（峰值/RMS 目标）、ducking（人声轨自动压音乐，基于包络）、
  速度曲线（speed ramp：两关键帧之间线性变速，音频变调保持开关）。
- 预览/导出同源；导出用 piecewise scaleTimeRange + audioMix。
- 验收：归一化后峰值落在目标 ±1dB；ducking 时人声段音乐音量下降 ≥6dB；
  speed ramp 导出时长与斜率断言。

### ④ 替人干活（2 件）

**8. 代理媒体**（V4，P0）
- 导入 >1080p 或 HEVC 素材时自动（可关）生成 960×540/ProRes 422 代理；
  时间线保留 `sourceURL`，预览用 `proxyURL`；导出用原片；代理缺失自动回退。
- 代理生成走后台 Job（进度/取消）；代理目录可清理。
- 验收：4K HEVC fixture 导入 → 代理生成 → 预览 player item 指向代理 →
  导出抽帧分辨率=原片；删代理后预览回退原片不崩。

**9. 导出预设与队列**（V5，P0）
- 导出面板预设：H.264/HEVC/ProRes 422/纯音频 + 分辨率/帧率/码率
  （AVAssetWriter 自定义码率；AVAssetExportSession 预设作对照）+ 命名规则；
  预设保存/导入导出；多任务排队（JobStore）。
- 验收：H.264 1080p 8Mbps 导出码率 ±15%；ProRes 产物可读；队列两任务顺序
  完成；取消不产生残件。

## Track B — 性能与收口（3 件）

**10. 播放性能与稳定性**（V9，P1，先量后做）
- 基线探针：`/videopro/diag` 输出预览合成耗时、帧率/丢帧（AVPlayer
  accessLog）、内存；4K HEVC 3 轨项目 10 分钟会话无崩溃。
- 优化：合成结果缓存（只在时间线/关键帧变化时重建）、预览降采样、
  代理默认开；目标 4K 多轨预览丢帧率 **<5%**（1080p 输出）。
- 验收：基线写 `perf-baseline.json`（`videopro.previewDroppedRatio4K`）；
  长会话内存回落。

**11. 标记与精剪**（V6，P1）
- 标记/章节（添加/命名/跳转/导出章节？）、ripple delete、roll/slip
  （拖动改变入出点不移动时间线位置）、ripple trim。
- 验收：ripple delete 后后续片段前移且无空档；slip 改变 sourceStart
  不改 start；标记跳转准确。

**12. 可发现性与闸门**（P1）
- What's New v0.8.89；快捷键（关键帧/标记/代理/导出预设）；首启提示；
  i18n 三语；套件扩节（keyframes/color/title/audio/proxy/export/markers）；
  harness、190、Release clean 零警告。
- 验收：新增节全绿；E56–E59 本地门控；发版闸门一次过。

## 不做（已拍板/已核实）

- 多机位、HDR/RAW、360°、运动跟踪/稳定器、GPU 自定义渲染管线（CI 之外）、
  音频插件/ EQ 插件、协作/云工程、AI 生成式补帧。
- 自定义编码器之外的平台（AVAssetWriter 支持 H.264/HEVC/ProRes/音频）。
- 与 ImagePro 的图片序列互通（留后续）。

## 批次

1. **画面**：1 关键帧 → 2 调色/LUT → 3 标题设计器（每件独立可验收；
   E56/E57/E58 随批 1 先红后绿）。
2. **声音与节奏**：7 归一化/ducking/speed ramp → 11 标记/精剪。
3. **出片**：8 代理 → 9 导出预设/队列 → 10 播放基线。
4. **台面与收口**：4 契约/capabilities → 6 Agent 闭环 → 12 What's New/
   套件/闸门。

## 风险

- **关键帧合成性能**：逐帧 transform/opacity 在 custom compositor 里做，
  4K 下可能掉帧；先用 1080p 预览 + 代理，导出全分辨率；必要时按轨道
  预渲染。
- **调色 CI 成本**：CIColorCube/LUT 全分辨率逐帧昂贵；导出走异步
  AVAssetWriter + progress，预览降采样；基线先行。
- **AVFoundation 变速**：speed ramp 的 piecewise scaleTimeRange 需要音频
  变调处理；先做画面+静音/原声两档，不承诺变调自然。
- **代理一致性**：代理与原片时间映射（帧率/时长）必须严格对齐；用
  AVAssetExportSession 同源导出，导出前校验 duration 差 <1 帧。
- **导出码率**：AVAssetWriter 的 bitrate 是目标均值；断言放宽到 ±15%，
  不把单帧大小当码率。
- **工程文件兼容**：Clip 新增字段要宽松解码（旧工程缺键取默认），
  harness 覆盖解码。

## 批 1 实施记录（2026-11-30，件 1 完成）

- **件 1 关键帧动画（完成）**：`TimelineCore.Keyframe`（positionX/Y、scale、rotation、
  opacity；linear/easeIn/easeOut/easeInOut/hold；`value(in:at:)` 求值、setKeyframe 同属性同
  时间覆盖、removeKeyframe、`rebased` 裁切重定基——关键帧钉在源内容上，裁头/分割在切点补
  求值帧、裁掉的 hold 段保持前值）；`Clip.keyframes` 可选（旧工程缺键解码 nil）；音频分离不带帧。
  合成：`layerConfiguration`（文字层/视频层共用）按采样点设 transform ramp + opacity 坡，
  入场转场因子与不透明度关键帧相乘（带位置关键帧的片段不再丢交叉溶解淡入）。检查器：
  属性菜单/前后帧跳转/菱形打帧/值滑杆（拖动即落帧）/缓动/帧位胶囊；时间线菱形轨（分色、
  同刻错行、拖动吸附播放头、右键删）；⌃K。命令：`keyframe` add/move/remove/clear/list、
  `state.capabilities`（与命令表同源，套件逐个发空体断言零差异）、`editTimeline` 每片段
  `keyframes`；工具/桥描述同步（`video-pro-actions.py` 对账）。
- **抽帧实证（video-pro E2E keyframes 节 40/40，main 节 28/28）**：位置线性
  [0,24,48,76,100]、easeIn [8,24,56]、easeOut 76、hold (0→100)、缩放绕中心（左右 80px
  黑边）、位置 Y 正向向下（顶部 90px）、旋转正向顺时针（左红到顶）、不透明度线性
  [255,202,136,65,1]、文字层淡出（全亮→半透→消失）、裁边重定基、undo、错误回执。
  harness **4229/0**（新增 44 条：插值/缓动/重定基/宽松解码/值域钳制）。
- **三个实证纠正的假设**（已沉淀 AGENTS.md「VideoPro 合成与测试」）：① AVF
  `setTransform(_:at:)` 是阶跃语义，线性动画必须 `addTransformRamp`；② CGAffineTransform
  `a.concatenating(b)` = 先 a 后 b（两次推理全反）；③ 文字小视频自带 0.2s 淡入淡出、
  细笔画不能用 8× 缩图取样。
- **顺手修的存量缺陷**：纯文字工程导出恒失败（被当纯音频走 m4a 预设）；**预览恒黑屏**
  （播放面视图没显式 `wantsLayer = true`，`makeBackingLayer` 从不触发——HEAD 即如此，
  最小宿主复现 + 一行修复后截图实证）。
- **测试隔离缺口**：封闭实例经 AppKit 窗口位置自动保存写进了真实偏好
  `NSWindow Frame main-AppWindow-1`（06:29:59 激活时，指纹核对逮到）——**用户的主窗口
  尺寸/位置记忆已被覆盖为 900×632 居中，旧值无快照不可还原**；已在封闭模式清空自动保存名
  （SwiftUI 探针对照验证），后续不会再写。
- clean 构建零警告。待办：批 1 件 2 调色/LUT → 件 3 标题设计器。

## 批 1 实施记录（2026-11-30，件 2 完成）

- **件 2 调色与滤镜（含 LUT，完成）**：`TimelineCore.ColorGrade`（曝光/对比/饱和/色温/色调/
  高光/阴影/锐化/暗角 + 预设名 + LUT 路径/强度；`normalize` 把中性归 nil——**没调色的工程
  不进自定义合成器**）；内置滤镜 = 参数预设（选中写进滑杆并记名，动滑杆变自定义）；
  `TimelineCore.ColorLUT`（`.cube` 3D/1D 解析、红最快、域折算、≤64³）。管线
  `ColorGrading`（CI：曝光→色温/色调→高光/阴影色调曲线→对比/饱和→LUT 按强度混合→锐化→暗角，
  sRGB 查表）。合成 `GradedVideoCompositor`（自定义 `AVVideoCompositing` + 自定义指令携带
  图层采样与调色；坐标系翻转与矩阵语义见 AGENTS.md）——有调色工程才启用，图层采样与内置
  路径共用 `layerSamples`；预览封顶 1080p、导出全分辨率。命令 `color`（set/preset/clear/
  lut/lutoff）、`frame`（预览同一条 compositor → PNG dataURI/落盘）、state `color`、
  capabilities/工具/桥描述同步。检查器「调色」区（预设菜单/LUT 导入与强度/9 滑杆自适应多列；
  拖动实时预览不进撤销栈、松手落一步撤销）。
- **验证（video-pro E2E color 节 32/32）**：灰片基线 128；曝光 +1 → 194（+51%）；暖色
  R−B=+14；黑白两半 channel spread 0；identity LUT 差 **1.04/255**；R↔B 交换 LUT 左半变蓝/
  右半变红；LUT 强度 0.35 介于两端；暗角四角比中心暗 67；预览抽帧 vs 导出抽帧差 **0.33/255**；
  调色 + 关键帧共存（缩放末帧 79px 黑边 ≈80）；错误回执 5 类全有。keyframes 40/40、main
  28/28、harness **4256/0**。
- **实测修正的假设**：① `CITemperatureAndTint` 的 `neutral.x` 是**增大变暖**（原按减小写了，
  E2E 暖色断言方向反了）；② 内置合成器对单层满帧有 passthrough 优化 → 未标签 SD 素材与 CI
  路径差 7/255，显式声明 709 + fixture 打标签后 1/255；③ `.cube` 整行注释的 split 坑。
- 待办：批 1 件 3 标题设计器。

## 批 1 实施记录（2026-11-30，件 3 完成）

- **件 3 标题设计器（完成）**：`TimelineCore.TitleStyle`（字体/字重/字号/颜色/描边/阴影/
  背景/内边距/对齐/位置/文本框宽/安全区；字号与位置都是**渲染尺寸比例**，1080p 与 4K
  出片比例一致）+ 4 套预设（下三分之一/字幕/标题/竖屏封面，选中写字段并记名）+
  `TitleLayoutCore`（纯 Double，锚点/90% 安全区钳制，进 harness）。`TitleRenderer`
  用 CTFramesetter 排版（自动换行、对齐、描边、阴影、圆角背景），烧进 ProRes 4444
  小视频——预览与导出同一份；缓存键加入样式（改样式自动重烧）。检查器「标题样式」区：
  预设/字体/字重/字号/颜色、描边/阴影/背景/内边距/对齐/最大宽度/安全区、**位置拖拽盘**
  （拖动实时预览、松手一步撤销）。命令 `titlestyle` set/preset/clear、`addtext preset`、
  state `title`、capabilities/工具/桥描述同步。
- **验证（video-pro E2E title 节 28/28，连跑 3 次稳定）**：默认白字贴底；positionY 0.85
  到顶部；title 预设白像素 ×17；红字 178px；蓝底块 2692px 且无背景时 0；绿字+洋红描边
  各自可见；左对齐贴 15%；安全区挡底、关掉可贴底；addtext 预设；错误回执 4 类。
  keyframes 40/40、color 32/32、main 28/28、harness **4270/0**。
- **顺手修的两个存量 bug（都是"白字掩盖"型）**：① 文字画布 RGBA/BGRA 位图信息错配 →
  彩色标题红蓝互换（旧版全白字看不出来）；② 文字小视频生成的像素缓冲池 nil 被当成"结束"
  → 0 帧写入 → finish 失败 → 空合成 → 导出 -11838（E2E 3 次必现其一）。三道防线：
  手动创建像素缓冲、生成串行化（AsyncGate）+ 重试、导出前空合成明确报错 + 失败时打印
  轨道/段落形态。
- **测试口径调整**：文字默认观感从 CTLine 换成 framesetter（几何/描边一致），两字标题的
  纯白像素数 ~13（原 49）——关键帧淡出用例的计数阈值相应下调（判据仍是"有→半→无"）。
- 待办：批 1 完成；下一批 2（声音与节奏：归一化/ducking/speed ramp → 标记/精剪）。

## 批 2 实施记录（2026-11-30，件 7 完成）

- **件 7 声音与节奏（完成）**：`Clip.normalizeDBFS`（归一化目标）/ `ducking`（闪避：幅度 dB +
  进入/退出过渡）/ `speedRampTo`（速度曲线，平均速度参与源出点/裁切折算）。`AudioAnalysis`
  用 AVAssetReader 读 PCM 浮点取峰值（按 URL+mtime 缓存，`gain()` 换算目标增益）。混音统一走
  `TimelineCore.audioRamps(for:gain:duckIntervals:)`（包络/淡变 × 归一化增益 × 闪避，闪避边界
  按毫秒断点分段线性，sidechain = **全工程其他音频片段**）。速度曲线在合成里分段常速近似
  （piecewise scaleTimeRange，每段 80ms）。命令 `audionorm`/`duck`/`speedramp`、`addclip trackID`
  指名轨道、state 三项、检查器按钮/菜单、工具与桥描述同步。
- **验证（video-pro E2E audio 节 18/18）**：quiet（−11.8dB）归一化到 −1 → 导出峰值 **−0.7dB**；
  闪避 −12dB → 人声段 440Hz 频段下降 **10.8dB**；速度曲线 1→2× → 时长 **2.998s**、中点亮度
  **0.652**（常速对照 0.501）；错误回执 4 类。main 28/28、keyframes 40/40、color 32/32、
  title 28/28、harness **4287/0**。
- **踩坑（lldb 实证，已进 AGENTS.md）**：改音频循环时把"闪避 sidechain"的全工程片段列表误当
  成插入循环的遍历源——每条音频轨都把别人的片段再插一遍，同一 mix 收到**重叠音量坡**，
  AVFoundation 抛 NSInvalidArgumentException，沿 async 帧上行把主 actor 变成僵尸（桥无响应、
  主线程空闲在 runloop、无崩溃报告）。规矩：插入/坡只遍历本轨片段，sidechain 才用全工程；
  坡端按合成轨实际时域钳制并插值（素材比片段短 25ms 也会越界）。诊断路径：lldb 断
  `objc_exception_throw` + `po $x0`（异常 reason 直接给出"ramp 重叠"）。
- 待办：件 11 标记/章节 + ripple delete/roll/slip。

## 批 2 实施记录（2026-11-30，件 11 完成）

- **件 11 标记与精剪（完成）**：`Project.markers`（时间+名字，去重/排序/改名/章节文本
  "MM:SS 名称"）；标尺上标记书签可点击跳转、右键改名（sheet）/删除，M 键播放头加标记；
  精剪四件：`rippleDelete`（同轨后续前移无空档）、`rippleTrim`（尾裁 + 后续跟随）、
  `rollEditPoint`（相邻两段移动剪辑点，左段时长/右段起点与入点联动，越界拒绝）、
  `slip`（只改源入点，钳到素材边界）。命令 `marker`/`ripple`/`roll`/`slip` + state
  `markers` + capabilities/工具/桥描述同步；片段右键菜单加入波纹删除/滑移±0.2s/滚动±0.2s。
- **验证（video-pro E2E markers 节 17/17）**：标记去重/排序/改名/删除/播放头缺省/章节文本；
  ripple delete 后时长 3s 无空档；ripple trim 后续跟到 1.5s；roll +0.5 → 左 3.5/右 2.5/
  入点 0.5；slip −0.4 入点联动、+99 钳到 0.5（=素材上界）；标记工程导出成功。main/keyframes/
  color/title/audio 全绿；harness **4301/0**。
- **踩坑（两条对账器/目录的硬约束）**：① 工具描述的 Actions 列表里**不能出现双引号**
  （drift 检查的正则截到第一个 `"`，后续动作全被判"缺失"——用单引号写 `'MM:SS name'`）；
  ② 新文案键**不能只差省略号**（"Rename Marker" 与 "Rename Marker…" 生成同一符号 → 构建
  失败；复用既有 "Rename…"）。
- 批 2 完成。

## 批 3 实施记录（2026-11-30，件 8 完成）

- **件 8 代理媒体（完成）**：`ProxyMediaStore`（960×540 H.264 代理、manifest 记源
  mtime+大小、JobStore 台账、占用统计、清理）；>1920 长边素材在素材池探测后自动生成
  （`videopro.autoProxy` 可关）；合成 `buildComposition(proxyMap:)` **只给预览**映射，
  导出/抽帧传空 = 原片；代理就绪/移除/清空发 `videoProProxyChanged` → 编辑器重建预览
  （切代理或回退原片）；素材池徽标（生成中/就绪/失败）与右键菜单；`proxy` 命令 +
  state（sources 带代理状态、previewSources、proxyUsageBytes、autoProxy）。
- **验证（video-pro E2E proxy 节 13/13）**：4K HEVC 导入 → 自动生成 960×540 代理
  （ffprobe 核对）→ `previewSources` 指向代理 → 导出 3840×2160（用原片）→ 删代理后
  预览回退原片、桥仍响应；status/off/on/clear 全通。
- 待办：件 9 导出编码预设/队列、件 10 播放基线。

## 批 3 实施记录（2026-11-30，件 9 完成）

- **件 9 导出编码预设与队列（完成）**：`VideoExportPreset`（编码 h264/hevc/prores422/audio、
  高度/帧率/视频码率/音频码率；0 = 源分辨率/不定码率哨兵）+ `VideoExportPresetStore`
  （内置 4 + 自定义 + JSON 导入导出）；`VideoExportEngine`（AVAssetReader 合成 +
  videoComposition/audioMix → AVAssetWriter，帧率/码率/缩放可控；纯音频走 AppleM4A）；
  `VideoExportQueue`（串行 + JobStore 台账 + 取消）+ `exportqueue` 命令；`export` 支持
  `preset`（名称/内联）与 `queue`；导出面板编码预设菜单。
- **验证（video-pro E2E export 节 20/20）**：H.264 1080p 8Mbps → 实测 **7.81 Mbps**
  （−2.4%，±15% 内）；4K 源 → 1920×1080；ProRes 产物 codec=prores；两个队列任务串行完成；
  取消收敛且不留残件；预设保存/删除/导入/apply/错误回执。其余节全绿；harness **4306/0**。
- **踩坑（lldb 实证）**：① Reader 采样**直接 append** 到压缩输出输入 → writer 停在 .writing、
  finishWriting 永不返回（48 帧全 append 成功仍挂）——必须走像素缓冲 adaptor（官方
  AVReaderWriter 路径）；② ProRes 不支持 AverageBitRate，而"不定码率"哨兵 0 被 clamped()
  的 `max(500, 0)` 改成 500 → 初始化抛 NSInvalidArgumentException（僵尸）。**哨兵值原样
  透传**（第二次同类：v0.8.84 下载并发 0=不限）。
- 待办：件 10 播放基线。

## 批 3 实施记录（2026-11-30，件 10 完成）

- **件 10 播放基线（探针完成，数据入基线）**：`GET /videopro/diag` 输出预览构建耗时
  （`lastPreviewBuildMs`）、渲染尺寸（代理/调色降采样后实际值）、AVPlayer accessLog
  丢帧/停顿、导出队列、进程足迹（`task_info.phys_footprint`）。**Release 实测（4K HEVC
  单轨 + 自动代理）**：合成构建 **1.2ms**、渲染 **960×540**、足迹 **154MB**；Debug 同一
  工程 9.5ms/84MB。基线写 `tests/perf-baseline.json`（videoproPreviewBuildMs4K=60 阈值、
  videoproFootprintMB4K=420）。**10 分钟 4K 多轨 soak 未跑**（记录为待办）；短片段
  AVF 常来不及落 accessLog 事件，diag 对字段存在与否都测了结构。
- 批 3 完成（8/9/10）。

## 批 4 实施记录（2026-11-30，进行中）

- **件 4/5/6（命令契约 + 评估）**：命令表/capabilities 与工具描述每批同步（`video-pro-actions.py`
  零差异），桥状态自带 `capabilities`/`exportPresets`/`exportQueue`/`previewSources`；
  `tests/agent-eval.py` 新增 **E56–E59**（本地门控）：E56 关键帧闭环（读 state 取 id → 写
  位置/不透明度 → 导出抽帧单调）、E57 调色（预览抽帧 vs 导出、亮度 ≥1.2×基线）、E58 标题
  （addtext 预设 + titlestyle 改色/位置 → 红字纵向带）、E59 契约（capabilities 可发现、
  非法关键帧/坏 LUT 回执 `Error:`、exportpreset list/apply）。评估审批白名单补
  `editVideoPro`/`editTimeline`（**漏加时回执是 `[User denied this action]`，回合会卡住**）
  ——E56–E59 **尚未实跑**：执行时桌面锁屏（CGSSessionScreenIsLocked=1），GUI 激活不可用。
- **件 12（部分）**：What's New v0.8.89 五亮点三语；新增文案目录 735 键 0 问题；构建零警告。
- **待办**：解锁后实跑 E56–E59、190 全量、Release clean 复验（发版闸门）。
