# VideoPro 专章（合成与测试）

> 2026-12-13 从 `AGENTS.md` 整段搬来（AGENTS 瘦身），内容原样保留。全部抽帧/最小宿主实证的结论。

## VideoPro 合成与测试（v0.8.89 立，全部抽帧/最小宿主实证）

- **AVF 的 `setTransform(_:at:)` 是阶跃语义**（头文件原话："fixed transform … until the next
  time at which a transform is set"），**不会**在相邻设置点之间插值——线性动画用它纹丝不动
  （E2E 抽帧：位置 0→100 的片段在 0.75s/1.5s 读数都是 0）。相邻采样点之间必须
  `addTransformRamp(.init(timeRange:start:end:))`；opacity 同理只有坡（`addOpacityRamp`），
  坡段互不重叠。非线性缓动按 30fps 采样做分段线性；hold 在跳变帧前 1/600s 补一个采样点。
- **CGAffineTransform 组合语义别靠推理，两次推理全错**：本机探针
  `S(2).concat(T(10))` 把 (0,0) 映到 (10,0) ⇒ **`a.concatenating(b)` = 先 a 后 b**；
  `t.translatedBy/scaledBy/rotated` = 先做该操作再做 t。按执行顺序串管线要写
  `current.concatenating(op)`；写成 `op.concatenating(current)` 会让缩放绕左上角偏出半个画面。
  方向约定（头文件 + 抽帧）：合成原点在左上，positionX 正=右、positionY 正=下、rotation 正=顺时针。
- **SwiftUI 宿主里 `makeBackingLayer` 返回 AVPlayerLayer 必须配 `wantsLayer = true`**：
  不显式置位则视图从不变成 layer-backed、`self.layer` 恒 nil、播放层挂不上——预览恒黑
  （HEAD 即如此，最小宿主 3 复现、宿主 4 加一行即愈）。媒体查看器的同款写法一直带着这一行。
  **预览黑别先怪截图**：最小宿主证明 `screencapture -R` 能拍到 AVPlayerLayer 画面。
- **像素断言的取样纪律**：一条素材只验一种动画（位置 + 淡出叠在一起，后半段红块淡到阈值以下
  会读成"没动"）；方向类断言要非对称素材（左红右蓝转 90° 看哪半在上）；细笔画文字别用 8×
  缩图（会被平均成黑，用 2×）；文字小视频自带 0.2s 烘焙淡入淡出，取样避开两端。
- **调色走自定义合成器，只在"有调色"时启用**（v0.8.89 spike + 实现实证）：`AVVideoComposition.Configuration`
  的 `customVideoCompositorClass` 在 AVAssetExportSession 与 AVPlayer 两条路径都能跑（最小宿主
  先验）；指令协议 `AVVideoCompositionInstructionProtocol` 的要求只有 `timeRange /
  enablePostProcessing / containsTweening / requiredSourceTrackIDs / passthroughTrackID`——
  **图层数据要自己带在指令对象里**（协议不含 layerInstructions）。未调色工程继续走内置合成器
  （零回归），有调色才切 CI，图层采样与内置路径共用 `layerSamples`。
- **色彩矩阵两条路径必须显式对齐**：合成 `Configuration` 要声明 `colorPrimaries /
  colorTransferFunction / colorYCbCrMatrix = ITU-R 709`。内置合成器对单层满帧有 **passthrough
  优化**（YUV 字节不改、只改标签），CI 合成器则真做 YUV→RGB→YUV 转换——**未打标签的 SD 素材**
  在两条路径下饱和色差约 7/255（E2E identity-LUT 对照逮到）；fixture 一律显式打
  `-colorspace bt709 -color_primaries bt709 -color_trc bt709` 后两条路径差降到 1/255。
  改色彩相关代码前先看 E2E 的 `identity LUT 差异` 与 `预览抽帧 vs 导出抽帧` 两个数。
- **`.cube` 解析两个坑**：① 顶点顺序**红最快**（与 CIColorCube 的 `cubeData` 一致，E2E 用
  非对称 R↔B 交换 LUT 验过）；② 拆行内注释不能丢掉空子序列——`split(separator: "#")` 默认
  `omittingEmptySubsequences: true`，整行 `# comment` 会把注释正文当成数据行（harness 逮到过）。
  LUT 数据按 sRGB（伽马）空间查表（`CIColorCube` 的 `inputColorSpace`），非 0…1 输入域先折算。
- **ProRes 小视频别用 requestMediaDataWhenReady 回调泵**（v0.8.89，最小探针实证）：回调模式下
  ProRes 4444 XQ 写到第 4 帧左右 append 返回 false（AVFoundation −11800 / OSStatus −16364），
  同一写入参数换成 `while input.isReadyForMoreMediaData { append }` 的轮询泵 48 帧完好——
  回调时机由 AVF 掌控，会把 encoder 的短暂"未就绪"当永久失败。且**重试要收进单飞任务内部**
  （两个调用者各自重试 = 两个 writer 写同一个 .partial，第二个从第 9 帧起连续失败）。
- **文字烧录的两个"看起来好了"的坑（v0.8.89 标题设计器）**：
  ① **CGContext 位图信息必须匹配像素格式**：往 `kCVPixelFormatType_32BGRA` 缓冲里画
  文字，`bitmapInfo` 必须是 `premultipliedFirst | byteOrder32Little`（内存里才是 BGRA）；
  写成 `premultipliedLast`（RGBA 布局）会**红蓝互换**——白字完全看不出来，彩色标题
  一上就暴雷（E2E 抽帧：红字导出成蓝字、蓝底变红底）。旧文字渲染一直白字，这 bug
  藏了多版。
  ② **ProRes 小视频生成偶发失败会静默毁掉导出**：`AVAssetWriterInputPixelBufferAdaptor.pixelBufferPool`
  在并发编码压力下偶发为 nil，旧代码把它当"结束"→ 写 0 帧 → `finishWriting` 失败
  （status=3）→ 文字层不进合成 → **空合成** → 导出被 -11838「不支持对此媒体执行该操作」
  拒绝（诊断：`videopro export rejected: … tracks=[] compDuration=0`）。现在的三道防线：
  池为 nil 时手动 `CVPixelBufferCreate`、连续分配失败才放弃、生成器串行化（`AsyncGate`）
  + 单次重试 + 导出前空合成明确报错（`MediaEditError.compositionEmpty`，绝不静默出黑片）。
  导出失败的 fault 日志会打每个轨道/段落的形态——`tracks=[]` 就是素材层没进合成。
- **音频混音：插入/音量坡只遍历"本轨片段"，sidechain 才用全工程**（v0.8.89，lldb 实证）：
  多音频轨时把"全工程音频片段"误当插入循环的遍历源，会让每条轨都把别人的片段再插一遍——
  同一 `AVMutableAudioMixInputParameters` 收到**重叠音量坡**，AVFoundation 抛
  `NSInvalidArgumentException`（"The timeRange of a ramp must not overlap the timeRange of an
  existing ramp"），沿 async 帧上行把**主 actor 变僵尸**（桥无响应、主线程空闲在 runloop、
  无崩溃报告）。诊断：lldb 断 `objc_exception_throw` → `po $x0` 直接给出 reason；
  breakpoint 要在触发前设好、用后台脚本注入复现命令。另外**音量坡要钳到合成轨的实际时域**
  并插值端点（素材比片段短 25ms 也会越界）。插入/坡只遍历本轨；闪避 sidechain 用全工程。
- **两个"新动作/新文案"会踩的检查器约束**（v0.8.89）：① 工具描述里的 `Actions:` 列表
  **不能出现双引号**——`video-pro-actions.py` 的正则截到第一个 `"` 为止，后面的动作全被判
  "缺失"（写 `'MM:SS name'` 用单引号）；② 新文案键**不能只差省略号**——"Rename Marker" 与
  "Rename Marker…" 生成同一个符号，String Catalog 编译直接失败（复用既有 "Rename…"）。
  同类：键与既有键仅大小写不同也会撞符号（"None"/"none"）。
- **代理只走预览，导出永远用原片**（v0.8.89）：`buildComposition(proxyMap:)` 的映射
  只由 `rebuildPreview` 传入，导出/抽帧/editTimeline 一律空映射。代理集合任何变化
  （就绪/移除/清空）都要发 `videoProProxyChanged` 通知——它驱动预览重建，否则会一直
  用旧素材（删了代理还在用代理文件）。代理 manifest 用源 mtime+大小判失效（源被替换
  必须重生成）；生成进 JobStore，别让 >1080p 素材静默拖慢预览。
- **AVAssetWriter 自定义编码的两条硬约束**（v0.8.89，lldb/实测）：① Reader 的采样缓冲
  **不能直接 append** 到带压缩输出的 Writer 输入——48 帧全部 append 成功、writer 停在
  `.writing`、`finishWriting` 永不返回（0 字节产物）。必须走 `AVAssetWriterInputPixelBufferAdaptor`
  取 `CMSampleBufferGetImageBuffer` 追加（官方 AVReaderWriter 路径），收尾把 finishWriting
  派到主队列。② **哨兵值 0（不定码率）不能被折算函数钳成下限**——ProRes 收到
  `AVVideoAverageBitRateKey` 直接抛 NSInvalidArgumentException（主 actor 僵尸），
  `clamped()` 要原样透传 0、引擎里 ProRes 不设码率。码率验收要用够长的素材（2 秒测试图案
  VT 只给 3.6Mbps，6 秒才收敛到 7.8Mbps）。
- **评估新增"会改状态"的工具必须同步审批白名单**（v0.8.89 E56 实测）：`install_profile`
  的 allow 列表漏了 `editVideoPro`，工具回执变成 `[User denied this action (editVideoPro).]`、
  回合随即卡在等待——新增工具用例前先把它加进列表。另：**视频/编辑器端点也需要实例被激活**
  （`/new-tab` 非激活会挂住）；已有编辑器会话时命令面（/video/edit）可离线用，所以评估的
  `ensure_video_editor` 先查会话、没有才激活开标签。激活 / 退出 / 强杀一律走
  `tests/e2e_guard.py`（v0.8.92 件 6：只认开发实例、按 bundle 路径激活、桥退出、重启必带
  `--data-dir`；`tests/check-instance-targeting.py` 盯着不许按应用名字寻址）——安装版与
  开发版同名，按名字会点到安装版。锁屏时（`CGSSessionScreenIsLocked=1`）任何激活都不会成功：先解锁再跑 GUI 类评估。
- **封闭实例会经 AppKit 的窗口位置自动保存写进真实偏好**（2026-11-30 偏好指纹核对逮到）：
  SwiftUI Window 场景的 `frameAutosaveName` 走 `UserDefaults.standard`，绕过 `AppPrefs` 隔离域，
  实例把自己居中的 900×632 覆盖进用户的 `NSWindow Frame main-AppWindow-1`。已在
  `WindowChromeGuard` 封闭模式下清空自动保存名（KVO 兜底），Agent 浮窗/白板面板同禁。
  独立 bundle id 的 SwiftUI 探针对照：不清名 → 启动即落盘；清名 → 域里没有这个键。
  **指纹核对仍要每次做**——它是唯一能发现这类"绕过应用层隔离"写入的探针。
- **工程画布的三条语义（v0.8.90 批 1，E2E canvas 节守着）**：① `Project.canvas == nil`
  = 自动 = 按首段视频素材（旧工程缺键解码为 nil，**导出字节不变**）；新工程首次插入
  视频时采纳素材的**显示画幅**（`preferredTransform` 90°/270° 换向）与归档帧率
  （23.976→24、29.97→30），判定在纯函数 `canvasToAdopt`（已含视频片段的旧工程永不改
  画幅）。② 导出预设 `height` 是**短边**目标、只缩不放——竖屏 1080×1920 配 1080p 预设
  就是它自己，4K 画布配 1080p 才缩成 1920×1080；自动画布沿用"按高度缩放"旧行为。
  ③ 渲染尺寸分两层：`baseRenderSize`（画布/自然尺寸）决定关键帧 position 的像素语义，
  实际 `renderSize`（预览短边封顶 1080、导出按预设缩放）不同时位移**等比换算**
  （`positionScale = renderSize.width / base.width`）——否则 4K 画布预览里位移只有导出
  的一半。画布工程导出**总是** set videoComposition（尺寸/帧率/背景色由它承载）；
  自定义合成器不读 `config.backgroundColor`，底色走 `GradedCompositionInstruction.background`。
- **评估里的视频用例有三条独立于产品的坑（2026-11-30 E56–E59 首次实跑才暴露）**：
  ① agent-eval 的 `check(name, cond, detail)` 现已收第三参（失败现场值）——此前四例
  全在 TypeError 上"假失败"，**从未真跑过**；② `/agent/messages` 只回 `suffix(12)`，
  一回合 10+ 条工具消息就把 user 挤出窗口，`last_exchange` 会 StopIteration——视频用例
  用 `last_assistant()`；③ fixture 里按"最后一条工具消息"找 state 会拿到关键帧回执
  → `first_clip` 空 id → 后续关键帧全 Error：`last_state()` 要往前找带 `clips` 的 JSON。
  排障开关：`EVAL_TRACE=1` 打印空消息异常的栈，`EVAL_KEEP=1` 保留 fixture 目录看产物
  （E57 的 64 就是 `vv_mean` 已是逐字节均值又 `/3` 的评估口径错，产物本身 192）。
- **裁切必须由合成器真裁，光靠位移藏不住**（v0.8.90 批 1 构图，E2E 两次红才对）：内置
  合成器用 `AVVideoCompositionLayerInstruction.Configuration.setCropRectangle(_:at:)`（Configuration
  API 里存在、`cropRectangle` 属性不存在），CI 合成器用 `cropped(to:)`。两条路径的坐标语义
  **不同**：内置的裁切矩形**不搬原点**（裁完仍在源坐标系里），变换要按"裁切矩形中心"平移
  （`layerSamples(sourceCenter:)`）；CI 路径裁完自己把原点归零，按有效尺寸居中即可，且 AVF
  的左上原点矩形要翻到 CI 空间（`y = extent.height - y - h`）。E2E 用左红右蓝 + 白方块素材
  分别验左右/上下裁切。另：**镜像字段必须是 Optional**——非可选 Bool 即使有默认值，合成的
  Codable 也会让缺键的旧工程解码失败（harness 的"旧工程缺键解码"用例当场拦下）。
- **Core Image 混合滤镜在线性工作空间里算，E2E 别断言伽马公式**（v0.8.90 批 1 混合）：最小
  宿主探针实测 `add(128, 蓝) = (192,192,255)`、`hardLight` 不是"不变"、709 标记视频乘法后蓝通道
  144 vs normal 128——同一算式在 `CIColor` 固体图与像素缓冲上还差 7/255。断言写**关系**（乘法把
  零通道乘没、滤色/加法提亮并保住纯色、叠加族保持底色色相、留边始终是底色）。另：基类
  `CIFilter` 没有类型化的 `inputImage/backgroundImage`（只在各具体滤镜协议上），KVC 的背景键
  没有公开常量，字面是 `"inputBackgroundImage"`。
- **图片片段的三条**（v0.8.90 批 1）：① 静帧小视频的缓存文件**扩展名必须是 AVURLAsset 认识的
  容器**（.mov）——自定义后缀（.clip）写完 72 帧、合成却 `tracks=[]`、导出 -11841；② 文字与图片
  共用 `writeClipVideo`（轮询泵 + 原子改名），不透明图用 H.264、带 alpha 的用 ProRes 4444；
  ③ ffmpeg `drawbox` **不写 alpha**（方块处 alpha=0），真透明底 + 不透明白块要用
  `[0][1]overlay=` 合成。新字段一律 Optional（`isStill`/`blend`/`flip*`）：Clip 没有
  自定义解码器，非可选新键会让旧工程解码失败。
- **转场类型不能经 `upsertClip` 写到右片段**（v0.8.90 批 2，E2E 八种转场全渲染成溶解才
  发现）：交叠一旦形成，右片段与左片段重叠，`upsertClip`/`updateClip` 的冲突检查会把它
  拒掉——用 `TimelineCore.setIncomingTransition` 直写数组。另：擦除转场在内置合成器是
  `addCropRectangleRamp`（采样要 30fps 加密，只在起/中/终点采样会变成两跳），CI 路径按采样
  插值；闪黑/闪白的底色是**指令级**的（`instructionConfig.backgroundColor` /
  `GradedCompositionInstruction.background`），转场终点必须是指令边界。E2E 的取样别把
  "导出一次多时刻取样"写成每个时刻都重新导出再取名（dip 三值错位就是这么来的）。
- **LUFS 的四条**（v0.8.90 批 2）：① 48 kHz 的 K 加权系数**直接用 BS.1770 表**——RBJ 设计
  公式在 997 Hz 处差 0.26 dB（探针实测），只给其他采样率兜底；标准校准信号（立体声
  997 Hz@−23 dBFS 峰）必须回到 −23 LUFS ±0.1。② 相对门限是 `L + (−10)`，写成 `L − (−10)`
  就一个块都过不了（gatedBlocks=0 但响度看着还对——静默的错）。③ 真峰值要 **4× 过采样
  滤波**（windowed-sinc），Catmull-Rom 对 3 样本/周期的正弦只能回到采样峰值；④ E2E 的
  ffmpeg `ebur128` 解析取**最后一个** `I:`/`Peak:`——逐帧行里门限前是 −70。别对 fixture
  电平想当然：quiet.m4a 是 volume=2.0（≈−15.7 LUFS），不是 0.1。
- **倒放的两遍**：`AVAssetExportSession(AppleProRes422LPCM)` 转全帧内中间文件 → `AVAssetReader
  ` 顺序读压缩采样 → 倒序、`CMSampleBufferCreateCopyWithNewTiming` 重排时间戳 → 直通
  （`outputSettings: nil`）写 .mov。H.264 的 P/B 帧依赖前帧，倒着写必花屏，所以中间文件
  必须是帧内编码；≤30s 的上限来自中间文件与内存里的采样量。
- **视频片段的伴音曾经从未进过合成**（2026-12-01 做分段导出时发现：所有视频导出都没有
  音轨）。合成只插音频轨片段；视频片段的 `volume`/淡变一直是对空轨调坡。修法：视频分支
  里从**原片**取音轨、一片段一条混音轨、复用同一个 `audioGain`。两个配套坑：
  ① **同一文件的音视频必须来自同一个 AVAsset 实例**——同一 URL 开两个实例各取一条轨插进
  同一个合成报 -12780（最小宿主实证），无代理时复用视频那个实例，有代理时音频走原片；
  ② **泵里 append 之后别 `CMSampleBufferInvalidate`**：有音频输入时编码器仍在用的像素
  缓冲被回收，写入器两个输入一起不再就绪、导出挂死（最小宿主 61/72 帧卡死，去掉即过）。
  这条路径（预设导出 + 真实音轨）此前从未被跑过——视频工程都没音轨、音频工程走
  AVAssetExportSession。泵现在有 30s 无进展保险（日志 `pump stalled`）。
- **配方/转场类"改设置"的操作别走 `upsertClip`**：交叠形成后右片段与左片段重叠会被当冲突
  拒绝，`TimelineCore.applying(recipe)` 与 `setIncomingTransition` 都直写数组；配方幂等靠
  "只给尚无样式的文字片段套标题 + 只给相邻（不交叠）片段加转场"。
- **响度的口径必须和导出一致：48 kHz 立体声**（2026-12-01 E63/E65 连偏两次才对上）：
  BS.1770 下两个全幅通道比单声道多 3.01 LU——导出引擎把单声道混成立体声、测量却按源的
  单声道读，归一化就偏 3 dB；音频预设原来走 AVAssetExportSession（保留单声道）又与视频
  导出差 3 dB。现在：音频预设也走写入引擎（纯音频泵），`AudioLoudness.read` 强制 2ch。
  三个配套坑：① 纯音频泵**以"读到末尾"退出**——写入器背压时 `isReadyForMoreMediaData`
  暂为 false，据此收尾会把 6s 混音截成 2s；② `reader.status` 在读到末尾的瞬间可能仍是
  `.reading`，别拿它当判据；③ `audioRamps` 的增益上限 16× 会把 −45 LUFS 归一到 −18
  （要 27 dB）硬截在 −20.7，现 64×，回执 `gainCapped` 说明。
- **转场只在同轨相邻片段之间成立**：另一条视频轨上交叠的片段是叠层（logo/贴纸），按交叠
  时长淡入会让 logo 前 3 秒都是半透明（E61 抓到）。`buildVideoConfiguration` 的 incoming/
  outgoing 表按**工程轨 id** 判定（`videoClips` 元组带 trackID）。
- `/videopro/diag` 只认 **GET**（POST 回 unknown route）；压测脚本 `tests/videopro-soak.py`
  （4K HEVC ×3 + 关键帧 + 调色 + 转场，循环播放、每 15s 采样；Debug 3 分钟：footprint
  257→125MB 无增长、构建 ≤4.9ms、代理预览 1920×1080；丢帧字段 AVF 常常不落，别拿 null
  当 0）。
- **MP4/MOV 章节轨做不出来，别再 spike**（2026-12-01）：`AVAssetWriter` 没有章节 API，
  `chapterMetadataGroups` 在 `AVMovie` 上只读、`AVMutableMovie` 也没有 setter；QuickTime 章节
  本质是 `tref chap` 文本轨，公开 API 构造不出来。交付用 SRT/VTT sidecar（`exportsubtitles`）
  + 按标记编号分段（`exportsegments`）。`editTimeline` 的产物按工具设计落 `~/Downloads`
  （评估 E66 用完即删——别让它留在用户目录里）。

## VideoPro 工程收集包 `.dtlpack`（v0.9.38 V-10）

- 输出为全新目录 `<name>.dtlpack`：`manifest.json`（`video-project-pack/1`）+ `project.dtl` + `files/<sha256>.<ext>`（素材与 LUT 内容寻址，重复内容只存一份）。
- 收集范围 = 工程 `sources` + 所有 clip `sourceURL` + 所有非空 `colorGrade.lutPath`；缺失/不可读阻断（`missing-media`/`unreadable-media`），不做静默跳过；复制前检查目标卷可用空间（总量 + 64MB 余量，`insufficient-space`）。
- 先写临时目录并回读校验后改名；不覆盖已有输出，不修改源素材/原工程。打开 pack 时把引用映射到包内文件，不改写包；新增 `/video/project/pack|verify|open`，定向检查 `video-project-pack`。

## 缺失素材批量重链（v0.9.39 V-11）

- `TimelineCore.SourceRef` 与 `VideoEditorStore.SourceMedia` 新增 Optional `fileSizeBytes: Int64?`（手写 `decodeIfPresent`/`encodeIfPresent`，旧工程缺键为 nil，nil 不编码保持旧工程字节输出）；`SourceMedia` 现在保留稳定 `id` 并允许更新 `url`/`isMissing`/`fileSizeBytes`。
- 新增 Foundation-only `VideoMediaRelinkCore` 与 `VideoMediaRelinkService`：选文件夹递归扫描（≤4 层、≤3000 个普通文件，跳过隐藏项与符号链接，截断时 `truncated:true`）；按小写 basename（Unicode 预组合）匹配，同名多候选按记录大小过滤，仍多则按媒体类型/时长容差 0.5s/宽高过滤；唯一才 `matched`（`same-name+size`/`same-name+metadata`/`same-name`），否则 `ambiguous`（最多 12 候选）/`missing`/`unreadable`；预览只读、不写工程或素材。
- 应用只接受预览确认的 `{id,newPath}` 映射并先全量校验（源存在且缺失、目标普通文件非符号链接且可读、类型兼容、有记录大小时大小一致、无重复映射），任一失败整批拒绝零修改；成功后更新 `sources` 与所有引用旧路径的 clip `sourceURL`，保留 source id/顺序及片段时长/速度/音量/淡入淡出/转场等效果，整批一次 undo + 草稿保存；不移动、不复制、不修改素材文件，不做整视频哈希。
- 新增 `POST /video/project/relink/preview|apply`、素材池 `Relink Missing (N)…` 按钮、`VideoBulkRelinkSheet` 与 `videorelink` 快照；错误码：`invalid-input`、`no-session`、`folder-not-found`、`not-directory`、`cancelled`、`source-not-found`、`source-not-missing`、`candidate-missing`、`candidate-invalid`、`size-mismatch`、`not-media`、`mapping-conflict`。定向检查 `video-project-relink`。


## 工程 LUT 体检与缺失 LUT 重链（v0.9.40 V-12）

- 新增 `VideoLUTHealthCore`（Foundation-only）与 `VideoLUTHealthService`：扫描工程片段 `colorGrade.lutPath` 去重分组，按 `ColorGrading.loadLUT` 判 `ok/missing/unreadable/invalid` 并返回 `pathKey/rawPath/clipIDs/title/dimension` 摘要；最多 256 引用，只读不改工程。
- 重链预览扫描所选文件夹（≤4 层、≤3000 文件、跳过隐藏/符号链接），按完整文件名或去掉 8 位 hex 前缀的逻辑名匹配有效 `.cube` 候选；唯一匹配 `matched`、多候选 `ambiguous`（最多 8 个）供 UI 选择、无候选 `missing`、坏候选 `invalid`；预览零写入。
- 应用只接受非 `ok` 引用映射并全量校验（候选存在/非符号链接/可解析/无冲突），导入受管目录 `ColorGrading.importLUT`，保留各片段其余调色与 `lutIntensity`，整批一次 commit/一步 undo，源文件不移动不删除；Clear 需 `confirm:true` 只清非 `ok` 引用的 `lutPath` 并复位强度（仅剩 LUT 的中性 grade 归一为 nil），一次 commit/undo。
- 桥 `GET /video/project/luts/health`、`POST /video/project/luts/relink/preview|apply`、`POST /video/project/luts/clear`；调色检查器显示缺失/无效提示与「Project LUT Health…」入口，`VideoLUTHealthSheet` + `videoluthealth` 快照；定向检查 `video-lut-health`。错误码：`invalid-input`、`no-session`、`folder-not-found`、`not-directory`、`candidate-missing`、`candidate-invalid`、`mapping-conflict`、`lut-not-found`、`lut-ok`、`confirm-required`。

## 工程保存校验、备份历史与恢复（v0.9.41 V-13）

- 新增 Foundation-only `VideoProjectSaveCore` + `VideoProjectSaveService` + `VideoProjectSaveBackupsSheet`：`.dtl` 保存走「编码回读 → 临时文件回读校验 → 旧 `.bak` 轮入隐藏 `.<name>.history/`（3 代）→ 旧目标写 `.bak` → 原子替换 → 替换后回读（失败回滚）」；只接受 `.dtl` 普通文件路径，拒绝目录/符号链接/缺父目录/超 64MB。
- 目标已存在但不是合法 `TimelineCore.Project` 时默认返回 `target-corrupt` 且零写入；用户显式 `allowReplaceCorrupt:true`（UI 弹出确认）才覆盖，并把旧损坏字节原样留在 `.bak`、回执带 `previous-target-corrupt` warning。
- `POST /video/project/backups` 只读列出 `.bak` 与历史（`id/kind/savedAt/bytes/sha256/valid/reason`，坏条目 `valid:false` 不删）；`POST /video/project/backups/restore` 需 `confirm:true`，先校验备份可解码，当前有效版本先存 `pre-restore` 历史，临时写+校验+原子换入，成功后重载匹配的打开编辑器并清草稿；媒体/素材文件不改。
- UI：编辑器侧栏 `Project Backups…` 打开 `VideoProjectBackupsSheet`（恢复需确认弹窗）；`videoprojectbackups` 快照；错误 `invalid-input`/`invalid-extension`/`invalid-path`/`too-large`/`encode-failed`/`target-corrupt`/`write-failed`/`verification-failed`/`confirm-required`/`backup-not-found`/`invalid-backup`/`restore-failed`；定向检查 `video-project-save-history` 29/29。

## 混音方案跨项目迁移包（v0.9.42 V-14）

- 新增 `VideoMixTransferCore.swift`（Foundation-only，进 harness）+ `VideoMixTransferService.swift` + `VideoMixTransferSheet.swift`：`PortableSnapshot/PortableTrack` 只含方案名与轨道 name/kind/order/muted/solo/gainDB（≤1MB/12 方案/128 轨），不取片段/媒体路径/轨道 UUID；`projectSignature` 绑定目标工程 tracks，计划 10 分钟过期。
- 导出 `POST /video/project/mix/export` 只读当前 Project（可 snapshotIDs 筛选），临时写+回读 decode 校验后移动，不覆盖已有；预览 `POST /video/project/mix/import/preview` 内存 plan（最多 8），按名称唯一匹配/空名同 kind 序号提案/多候选 ambiguous/unmatched；应用 `POST /video/project/mix/import/apply` 校验 plan/映射/类型/重复目标/容量，冲突 rename/skip/replace（replace 需 confirmReplace），一次 `VideoEditorStore.commit` 保留 opaque 条目且不改当前混音。
- `VideoMixSnapshotsSheet` 增加 Import Mix Pack…/Export All… 与 `VideoMixImportSheet`（勾选方案、每轨目标 Picker、策略 Picker、replace 确认），`VideoMixPackFixtureView` 快照 `videomixpack`；定向检查 `video-mix-pack`。

## 批量 manifest/失败补跑与替换片段素材（v0.9.45 W-17 / V-17）

- **W-17**：`VideoBatchManifestCore` + `VideoBatchStore` 为 trim/audio 批量记录逐项 `state/errorCode/attempts` 与相对源/输出路径（`manifest.json` 原子写+`.bak`，≤5000 项/≤1MB，拒绝绝对/逃逸路径）；`POST /video/batch/retry` 只重试 failed 项并写唯一新 job（`retryOf`/`traceID`），旧 done 输出不重跑不覆盖，合并任务拒绝 `concat-not-retryable`；取消在文件间检查并保留已写输出；`GET /video/batch/manifest`、`VideoBatchSummaryView` 摘要/确认重试与 `videobatchdetail` 快照。
- **V-17**：`VideoClipReplaceCore/Service` 只读探针新本地媒体（类型/可解码/时长），按 clip ID 替换 source 并保留位置/时长/speed/ramp/fades/volume/envelope/grade+LUT/keyframes/mask/audioFX/transitions/blend/fit/crop/linkID；清空并回执源派生 `reversed/deflicker`；短源/同源/类型拒绝，一次 commit 一步 undo，旧源媒体不删除；`POST /video/project/clips/replace/preview|apply`、剪辑菜单与 `videoclipreplace` 快照。
