# v0.9.32 规划稿（2026-12-17）—— 改得安全 · 留得完整 · 说得明白

> **状态**：**已发版**（2026-12-17；tag `v0.9.32` → `7483fe63` / 构建 **673**；本地双架构稳定签名构建上传，无云端 run；详见 §16.2 发版记录）。五项全部落地并各自提交在 `feat/v0.9.32`，定向/回归/harness/Debug 构建通过。
> **主题**：⑤ VideoPro 快速编辑预览结果防覆盖（V-02，P0 旗舰）；⑦ 办公 DOCX/PPTX 源文件版本冲突保护（O-03，P0）；⑦ 办公 PDF 涂黑结果自动验证（O-04，P1）；⑥ ImagePro PSD/OpenRaster 导出降级摘要（I-02，P1）；① 浏览器隐私控件作用域说明（B-03，P1 小项）。
> **参考分析**：[VideoPro 分析](ANALYSIS-VIDEOPRO-2026-12-16.md) V-02、[Office 分析](ANALYSIS-OFFICE-2026-12-16.md) O-03/O-04、[ImagePro 分析](ANALYSIS-IMAGEPRO-2026-12-16.md) I-02、[Browser 分析](ANALYSIS-BROWSER-2026-12-16.md) B-03；[跨模块分析](IMPROVEMENT-ANALYSIS-2026-12-16.md) R3/R4；[后续候补池](ROADMAP-BACKLOG.md)「主题方向 B：产物与文件保持」。所有 `file:line` 已按 `a37d4652` 源码复核；分析报告原始结论不改写。
> **交付清单（实际已运行）**：`video-preview-lifecycle` **16/16**、`office-source-conflict` **17/17**、`pdf-redaction-verify` **16/16**、`image-export-integrity` **16/16**、`privacy-scope` **18/18**；全部已登记 `tests/targeted.json`，实际结果与五维证据见 §16。
> **最终闸门**：已运行 **通过**——`release-gates.sh 0.9.32` 回执 `da03b030`（Release 增量构建零警告 + 发版冒烟 **48/48**；harness/190/agentEval/perf 默认 skipped）；`release.sh 0.9.32` 内 harness **8044/0**、本地化 8355 键、What's New 38 条、约定巡检 1575 文件零违规、`check-rust.sh`（fmt/clippy/test）全过；双架构 Release 各 0 警告。结果与资产见 §16.2。
> **范围守卫**：五项都围绕「已有机制的最小缺口 / 如实说明 / 可验证证据」，不新增音频视频引擎、不重写 OOXML/PDF 引擎、不引入自动合并、不新建同步域、不重开 App Sandbox、不新增 Agent 工具名、不触碰安装版。容量不足时固定裁剪顺序：B-03（最小）→ I-02 → O-04 → O-03；V-02 为 P0 旗舰不可半项。
> **不做**：HDR/HLG、嵌套序列、实时电平表、自由画布；DOCX/PPTX 完整排版引擎或三方自动合并；PDF 内容流级涂黑或保证元数据/附件清除；RAW/CMYK/PatchMatch/超大图分块；50k 表格/公式引擎；网络层 WebRTC kill switch；新同步域。
> **已核实剔除（不重复立项）**：V-01/V-03 已有共享合成器、混音快照（v0.9.30 `3db9edd5`）；I-01 透明裁边已完成（v0.9.30 `ab824557`）；I-03 `setCrop` 非破坏路径和工程字段已核对，破坏式 `flattenCrop` 只留文档说明；O-01/O-02 冻结窗格与公式状态已完成（v0.9.30 `a3fb2229`、v0.9.31 `cd4c0e90`）；B-02 下载恢复与 W-02 unknown 恢复已完成（v0.9.31 `e5c842e3`、`81997b20`）；O-05 防御性兼容矩阵维护不改写历史结论。

## 0. 主题地图与范围守卫

| 主题 | 现状成熟度 | 本版落点 | 下一版候补 |
|---|---|---|---|
| ① 浏览器基础 | 标签/下载/隐私/拦截/同步均已有生产实现；隐私设置说明未覆盖全部 WebView 类型 | B-03 五类 WebView 作用域矩阵 + WebApp 接线补齐 + 说明修订 | B-01/B-05；B-04 已交付 |
| ② Agent 基础 | 审批解释/恢复/轨迹/预算已形成闭环；无本版直接改动 | 无（保持稳定） | A-02/A-03/A-04 |
| ③ 浏览器 + Agent 融合 | 工作流失败分类/输入/Webhook 已交付；本版只触达 Office/PDF 的桥字段 | O-03/O-04 补桥回执与文档（不新增工具名） | F-03/F-04；F-05 暂缓 |
| ④ 浏览器替人干活 | 常驻作业/恢复/批处理/研究已有基础 | 无直接项（O-03/O-04 走既有文件桥） | W-03/W-06/W-05 |
| ⑤ VideoPro | 多轨/混音快照/导出/代理可用；快速连续编辑的预览提交仍有陈旧结果窗口 | **V-02（P0 旗舰）**：预览请求代次与迟到结果丢弃 | V-01 随改动交；V-04 后续 |
| ⑥ ImagePro | 非破坏裁切/PSD/ORA 已有警告计数；UI 与桥展示不一致、降级细节不可见 | **I-02（P1）**：PSD/ORA 降级摘要统一可见 | I-03/I-04/I-05；RAW/HDR 等暂缓 |
| ⑦ 办公能力 | OOXML 局部补丁/PDF 安全导出已有；源文件版本不一致未拦截、涂黑结果未验证 | **O-03（P0）**：DOCX/PPTX 源版本冲突保护；**O-04（P1）**：PDF 涂黑自动验证与报告 | O-03/O-04 已落地后；O-05 维护；O-06 后续 |

**可选轨道**：
- ⑩ **DPP**：本版无 DPP 协议/适配器核心变更（仅发版前跑一致性盘点并如实记录「本版无 DPP 变更」）。
- ⑪ **Website**：发版日清单（版本号/下载链接/SHASUMS/What's New/FAQ JSON-LD/sitemap/llms.txt）按既有流程执行。
- ⑫ **desire-tools（Rust）**：本版无新增提取器/工具（明确「本版无」）；`scripts/check-rust.sh` 仍随 `release.sh` 执行。

**已拍板 / 建议默认**（用户尚未逐项拍板，实施前可调整；下列为建议默认）：
1. 版本号：`0.9.32`（当前 0.9 段内下一个 patch）；开发分支 `feat/v0.9.32`。
2. O-03 覆盖范围：DOCX 段落/表格编辑、修订/批注面板、PPTX 文字编辑/表格编辑/批注/裁剪的**原地保存入口**；不改自动合并，不改新建文件导出流程；桥端点接受可选 `expectedSha256`，结果返回 `sourceSha256`；旧调用不带参数保持兼容。
3. O-04 失败处理：自动验证失败时**删除本次输出**、源文件保持不变、不把未验证 PDF 留在用户路径；报告只含计数/问题码，不写敏感摘录；不宣称附件/文档级元数据已清除。
4. I-02 展示策略：PSD/ORA 导出存在降级/跳过项时展示报告 Sheet；无降级时保持简短提示（避免每次导出都弹窗）；桥/工具回执统一结构化字段。
5. B-03 范围：补齐 WebApp 窗口的 WebRTC JS 限制与 Cookie 策略接线（新建 WebApp 窗口/已注册窗口立即策略），扩展宿主与离屏助手不伪装策略已应用，矩阵显式标「未应用 / 保持隔离」；不改网络层能力。
6. V-02 测试钩子：仅 DEBUG 自动化桥提供可释放的预览阶段门闩（`POST /video/preview/hold`），默认关闭，不进入 Agent 工具；用于稳定复现旧任务跨 await 的竞态。

## 1. ⑤ V-02 快速编辑不被旧预览覆盖（P0 旗舰 · VideoPro）

**用户场景**：用户拖调色滑杆、快速连续改参数、切换/清理代理、切工程或关闭编辑器时，上一个异步合成任务在 await 后回来，用旧项目的画面/调色/尺寸替换最新预览，或把播放头 seek 回旧位置；用户看到的是旧参数，不知道预览还在更新。

**现状依据（PARTIAL）**：`VideoEditorStore.rebuildPreview()`（`VideoEditorStore.swift:1912`）每次取消 `rebuildTask` 并捕获 `snapshot`、`playhead`、代理映射；但取消检查只在 `buildComposition` 之后（`:1932`），之后还经过 `await Self.compositionNaturalSize(composition)`（`:1936`、`:1946`），随后无检查地写入 `lastPreviewRenderSize`（`:1944`/`:1947`）、`lastPreviewBuildMs`（`:1949`）、`player.replaceCurrentItem(with: item)`（`:1950`）与 `await player.seek(...)`（`:1951`）。`lastPreviewSources` 在任务开始前就覆盖（`:1925`），旧任务被取消时诊断仍显示未应用来源。代理变化经通知触发重建（`:258-264`），但没有代次/请求票据；`deinit` 未显式取消 `rebuildTask`。导出路径已独立捕获 snapshot（`VideoEditorStore.export()` `:3117` 起），不应受预览重建影响。**结论：已有取消与快照基础，缺「跨全部 await 的代次提交闸门 + 可观察计数 + 确定性验收」。**

**设计契约**：
- 新增 Foundation-only `VideoPreviewLifecycleCore`（进 `tests/run.sh` SOURCES）：
  - `Ticket = UInt64`；`Decision = commit | discard(DiscardReason)`；`DiscardReason = cancelled | superseded | staleSnapshot | released`。
  - `Facts(ticket, latestTicket, isCancelled, capturedRevision, liveRevision)`；`evaluate` 固定优先级：`cancelled` > `superseded`（ticket != latest）> `staleSnapshot`（revision 不符）> `commit`。`apply` 只接受当前 ticket 且未提交过，返回是否更新 `appliedTicket`；计数 `issued/applied/discardedCancelled/discardedSuperseded/discardedStale` 单调不减，重复 apply 同一 ticket 只计一次或返回 false。
  - `Snapshot` 可编码用于 `/video/state` 诊断；无持久字段。
- Store 接线（`VideoEditorStore.swift`）：
  - 增加 `private var previewLifecycle = VideoPreviewLifecycleCore()`、`previewRevision`、`@Published private(set) var isPreviewBuilding = false`、`previewDiagnostics()`；`rebuildPreview()` 先 `previewRevision += 1`、`issue()` 新 ticket、取消旧任务、捕获 snapshot/proxyMap；`rebuildTask` 在每个 await 之后调用 `previewCanCommit(ticket, capturedRevision)`（若取消/被取代/项目代次变化直接返回并计 discarded）；最终在**同一主 actor 同步临界区**构造 `AVPlayerItem`、写 `lastPreviewSources`/`lastPreviewRenderSize`/`lastPreviewBuildMs`、`player.replaceCurrentItem` 并派发 seek（最终检查与提交之间不再有 await）；`loadProject/newProject/管线切换/代理移除通知` 都递增代次；`deinit` 取消 `rebuildTask` 并计入 released；导出不消费预览 ticket（导出 snapshot 已独立）。
  - `lastPreviewSources` 仅在应用成功时更新；诊断字段：`issued/applied/discardedCancelled/discardedSuperseded/discardedStale/pendingTicket/appliedTicket/latestTicket/busy`。
- UI：播放器/时间线头部增加轻量「Updating preview…」状态徽标（本地化三语，AX `video.preview.updating`；仅在 `isPreviewBuilding` 时出现，不阻塞编辑控件；应用最新预览后消失；被丢弃的旧任务不触发闪烁）。
- 桥：`GET /video/state` 与 `POST /video/edit {"action":"state"}` 的 `preview` 旁新增 `previewLifecycle`（上述计数字段，无敏感路径）；新增 DEBUG 自动化 `POST /video/preview/hold`（`{"stage":"build"|"naturalSize","release":false|true}`）用于确定性门闩（仅 automation 模式、不进 Agent 工具名/工具夹具）。
- 文档：同步 `docs/BRIDGE.md` 的 `/video/edit`/`/video/state` 描述；`docs/AGENT-HISTORY.md` 记 V-02 经验。

**实现拆解**：① `VideoPreviewLifecycleCore.swift` + harness 真值表（补发/取消/取代/旧快照/重复应用/计数）；② Store 接线（ticket、代次、最终同步提交、deinit 取消、诊断）；③ 徽标 UI + 三语 + AX；④ DEBUG 门闩与桥字段；⑤ `tests/video-preview-lifecycle-e2e.py` + `tests/targeted.json` 的 `video-preview-lifecycle`；⑥ 回归 `video-audio-fx`、`video-lut-export`、`video-mix-snapshots`、`videopro`、`video-pro-export`（按现有定向名）。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | `evaluate` 优先级/幂等/计数；取消任务不能 apply；取代后旧 ticket 不提交；revision 变化判 stale；重复 apply 不双计 |
| 假工程/桥 | 1) 开始 hold 的 build；2) 发第二次调色/改标题；3) 释放旧 build → 旧结果 discardedSuperseded 且 `appliedTicket == latestTicket`；4) hold 在 naturalSize 时切工程/load → staleSnapshot；5) 删除/清空代理触发重建，最终 `lastPreviewSources` 与当前代理状态一致；6) 反复 20 次快速编辑后 applied 数 ≤ 最新修订且无 pending；7) 导出启动后继续编辑/重建不改变导出 snapshot（用已有导出 E2E 或小型 fixture 验证）；8) 关闭编辑器无迟到提交/崩溃 |
| 诊断/UI | `/video/state.previewLifecycle` 字段齐全、计数守恒 `issued = applied + discarded* + pending`；徽标 AX `video.preview.updating` 在构建时可见、应用后消失（快照可拍） |
| 回归 | `video-audio-fx` 23/23、`video-lut-export` 17/17、`video-mix-snapshots` 22/22、`video-frame-export`/`video-animation-export` 不回归；主 actor 无同步阻塞新增 |

**风险与回退**：AVFoundation player 只能在主 actor 替换；确保最终提交同步、无 await 插入；`AVPlayer.seek` 异步完成可能晚到，新 `replaceCurrentItem` 后旧 seek 由 AVPlayer 队列丢弃/被后一次 seek 覆盖，测试验证播放头不被旧 seek 拉回。若门闩影响真实路径，默认关闭且无 UI 入口；若代次提交影响既有预览（黑帧/不更新），可临时退回只加诊断与 await 后检查（不回退核心修复）。**依赖/顺序**：无跨项依赖，批次 A 先行。

**边界与不宣称**：不改变合成器/播放器对外行为（除不再提交陈旧结果）；不承诺 AVFoundation 底层合成计算可中断（只保证旧结果不应用）；不新增可编辑的视频参数；预览徽标不阻塞用户继续拖动；`POST /video/preview/hold` 仅测试模式存在，正常模式/Agent 工具不可见。若 buildComposition 自身异常/超时，保留现有错误路径与预览状态（不崩溃/不替换 item）。

**详细接口草案（实现参考）**：
```swift
nonisolated enum VideoPreviewLifecycleCore {
    enum DiscardReason: String, Codable, Sendable { case cancelled, superseded, staleSnapshot, released }
    enum Decision: Equatable, Sendable { case commit; case discard(DiscardReason) }
    struct Report: Codable, Equatable, Sendable {
        var issued = 0; var applied = 0
        var discardedCancelled = 0; var discardedSuperseded = 0; var discardedStale = 0
        var pendingTicket: UInt64?; var appliedTicket: UInt64?; var latestTicket: UInt64?
        var busy: Bool
    }
    struct State: Equatable, Sendable { /* counters + current/applied */ }
    mutating func issue() -> UInt64
    mutating func evaluate(ticket: UInt64, cancelled: Bool,
                           capturedRevision: UInt64, liveRevision: UInt64,
                           isCancelledTask: Bool = false) -> Decision
    mutating func markApplied(_ ticket: UInt64) -> Bool
    mutating func releaseAll() // deinit/close
    var report: Report { get }
}
```
Store 侧伪代码：
```swift
func rebuildPreview() {
    endNowPlaying()
    previewRevision &+= 1
    let revision = previewRevision
    let ticket = previewLifecycle.issue()
    rebuildTask?.cancel()
    isPreviewBuilding = true
    let snapshot = project, at = playhead, proxyMap = currentProxyMap(snapshot)
    rebuildTask = Task { [weak self] in
        let started = Date()
        let built = await Self.buildComposition(project: snapshot, proxyMap: proxyMap)
        guard let self, self.commitAllowed(ticket, revision) else { return } // 内部调用 evaluate + 计数
        let sizeInfo = await Self.previewLayout(for: built, snapshot: snapshot)
        guard self.commitAllowed(ticket, revision) else { return }
        self.applyPreview(ticket, revision, built, sizeInfo, started, at, snapshot, proxyMap) // 同步无 await
    }
}
```
最终 `applyPreview` 先调用 `previewLifecycle.markApplied(ticket)` 再一次性写入诊断字段/替换 item/发起 seek，`isPreviewBuilding = (appliedTicket != latestTicket)`。

## 2. ⑦ O-03 DOCX/PPTX 源文件版本冲突保护（P0 · Office）

**用户场景**：用户在 Desire 打开 DOCX 段落编辑/PPTX 文字编辑/批注面板，切到 Word/PowerPoint/其他编辑器修改同一文件并保存；回到 Desire 点保存时，当前代码按旧段落索引/旧 slide 结构直接解包写回，可能把外部修改改坏或覆盖；旧 `.bak` 也会被覆盖成外部版本。用户需要看到「源文件已被外部修改」，并能重载或另存，而不是猜相同文本继续改。

**现状依据（PARTIAL）**：`DocxTextPatcher.update`（`DocxTextPatcher.swift:92-172`）直接从 `file` 解包 → 按 `paragraph` 索引改写 → 重打包 → 原子替换；`formatRuns`、`editRevisions`、`addComment`、`editTables` 等同路径；`PptxTextPatcher.update`（`PptxTextPatcher.swift:95` 起）与 `PPTXCommentPatcher.apply`（`PPTXCommentPatcher.swift:64-160`）同样只校验 zip 结构/现代批注/输出路径，不比对打开时的源版本。`DocxParagraphEditorView`（`save()` 约 `:332`；`load()` `:324`）和 `PresentationTextEditorSheet`（`load()` `:202`、`save()` `:228-274`）在 sheet 打开时读完内容，保存时先 `copyItem` 覆盖 `.bak` 再调用 patcher；`PPTXCommentSheet`/`DocxCropSheet`/`DocxRevisionPanel` 也是打开后保存。桥端点 `/documents/docx/edit`、`/documents/docx/paragraph-ops`、`/documents/docx/table/edit`、`/documents/docx/format`、`/documents/docx/revisions`、`/documents/docx/comment*`、`/presentation/tables/edit`、`/documents/pptx/comments`、`/documents/pptx/crop-image` 无 `expectedSha256` 参数，也无来源版本回执。**结论：`.bak`/zip/回读保护已有，缺「打开时版本快照 → 保存前比对 → 冲突拒绝/另存」。**

**设计契约**：
- 新增 Foundation-only `OfficeSourceVersionCore`（进 harness）：
  - `Stamp(size: Int64, modifiedMillis: Int64, sha256: String)`（sha256 为 64 位小写十六进制）；`ChangeReason = size | modified | digest`；`Check = match | changed([ChangeReason]) | missing | unreadable`；`quota`? `allowedMaxSourceBytes` 不新增大限制，沿用现有内存/文件能力。
  - `classify(expected: Stamp?, current: Stamp?)`：`nil` 预期 = legacy 放行（调用方不传 `expectedSha256` 时保持旧行为，但返回当前 stamp 供后续链式使用）；内容摘要相同即使 mtime 变化也只报 modified（不当作内容改变？**按内容为准**：`sha256` 相同视为 `match` 并返回新 stamp，但 UI 可更新保存的 stamp；size/mtime 仅用于快速失败和展示）；`sha256` 不同必判 `changed`（覆盖 mtime 相同同大小替换）。
  - 错误码：`source-changed`、`source-missing`、`source-unreadable`、`output-same-as-source`、`output-exists`、`write-failed`、`backup-failed`；`OfficePatchOutcome = applied(count, sourceStamp) | noChanges(sourceStamp) | conflict(currentStamp) | failed(code)`（不把 Error 文案当协议）。
- IO 层 `OfficeSourceVersionIO`（Office 内部，`@MainActor`/detached 计算）：
  - 流式 `FileHandle` 读 + CryptoKit `SHA256`（不整文件读入内存），`stamp(for:)` 返回 size/mtimeMillis/digest；文件不存在→`missing`，读失败→`unreadable`。编辑器打开时创建私有临时快照 `office-snapshot-<uuid>.<ext>`（同目录/临时目录，0600）保存原始字节，并记录 `Stamp`；解析到的段落/表格/批注来自该快照（或读取后立即计算 stamp 并再验证源未变，二次一致才接受）。
  - 补丁 IO 顺序（原地保存）：在临时目录生成补丁包并 `unzip -t` 验证 → 比较当前源 stamp 与预期（第一道闸门）→ 把原文件复制到临时 `.bak` 并校验摘要等于预期 → 再次比较源 stamp（第二道闸门，缩小竞态）→ 原子移动备份到 `.bak`、原子替换源 → 回读校验（或失败恢复原文件/备份）。任一校验失败：删除临时包，源文件与既有 `.bak` **逐字节不变**；不把外部内容写进备份。
  - 成功返回 `sourceSha256`（当前新 stamp）供桥调用方链式使用；所有错误 JSON 统一 `{"ok":false,"code":"…","error":"…"}`（`error` 仍人类可读），不返回文件内容/段落摘录。
  - 冲突另存（Save Copy）：使用打开时的原始快照临时副本作为输入，把用户本地草稿应用到快照副本，写到用户选择的新路径（输出已存在先留 `.bak` 再写，或拒绝覆盖由既有路径策略统一）；**绝不读写当前外部修改后的源**。`inPlace:false` 的既有新文件导出继续从当前源读取，不纳入冲突拒绝；若传 `expectedSha256` 则校验当前源。
- 接线范围（默认）：
  - DOCX：`DocxParagraphEditorView`（段落/表格编辑）、`DocxRevisionPanel`（修订/批注增删/回复）、表格结构菜单、桥 `/documents/docx/edit|paragraph-ops|table/edit|format|revisions|comment*` 接受可选 `expectedSha256`。
  - PPTX：`PresentationTextEditorSheet`（文字+表格）、`PPTXCommentSheet`、`PPTXCropSheet`、`PresentationViewerView` 的原地批注/裁剪/结构保存；桥 `/presentation/tables/edit`、`/documents/pptx/comments`、`/documents/pptx/crop-image` 接受可选 `expectedSha256`。
  - 所有新增 Optional 字段/参数不改变旧调用；`/documents/pptx/comments` 等 `inPlace:false` 不接受期望哈希覆盖新路径权限。
- UI：新增共享 `OfficeSourceConflictSheet`（由编辑 sheet 触发，模态覆盖在当前 sheet 上）：
  - 标题「This file changed outside Desire」/三语；正文显示文件名、外部修改时间/size、简短摘要（不显示文档内容）；按钮：**Reload from Disk**（丢弃当前本地修改，确认后重新加载外部版本；重新加载失败显示明确错误并保留 sheet）、**Save Copy…**（把本地草稿按打开时快照另存到新文件，成功后保留外部源不变、关闭 sheet；若冲突已消失但用户仍选择另存则同样写新文件）、**Cancel**（保留本地草稿/留在编辑界面，不写文件）。
  - AX ids `office.conflict.title`、`office.conflict.reload`、`office.conflict.save-copy`、`office.conflict.cancel`；错误码映射本地化文案；离屏快照 `officeconflict`（含 fixture 文件名/计数，不含真实内容）。
- 文档：`docs/BRIDGE.md` ep 描述与 `OFFICE-SUPPORT.md` xlsx/docx/pptx 行同步「可选 expectedSha256 / source-changed / 冲突另存」；不新增工具名。

**实现拆解**：① `OfficeSourceVersionCore.swift` + harness；② `OfficeSourceVersionIO`（stamp/快照/备份两阶段/结果类型）与 `DocxTextPatcher`/`PptxTextPatcher`/`PPTXCommentPatcher` 及结构/裁剪 patcher 的 guarded 入口，保留旧入口；③ 桥端点可选参数/错误 JSON/成功 `sourceSha256`；④ 四个编辑 UI 捕获快照 + 冲突状态 + `OfficeSourceConflictSheet` + 三语/AX；⑤ `officeconflict` 快照；⑥ `tests/office-source-conflict-e2e.py` 与 `office-source-conflict` 定向，回归 `docx-edit`、`docx-comment`、`docx-revisions`、`docx-paragraph-ops`、`docx-table`、`pptx-edit`、`pptx-table`、`pptx-comments`、`pptx-image-crop`。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | `classify`：相同/内容同 mtime 变/大小变/摘要变（mtime 相同同大小）/missing/unreadable；legacy nil 放行；错误码/结果映射；备份仅一次且摘要等于打开版本；两次闸门第二道失败时源与旧 `.bak` 不变 |
| DOCX/PPTX 夹具 | 打开编辑器读段落/批注 → 外部替换文件（1) 新内容+新 mtime，2) 同 mtime/同 size 不同内容）→ 保存被拒 `source-changed`；源字节与已有 `.bak` 不变；重载后显示外部新内容；Save Copy 写新文件且草稿应用在打开快照上、外部源未变；期望摘要匹配时成功且 `.bak` 为打开版本、独立 `unzip -t`+解析回读一致；缺失/坏 zip/只读目标/输出同源拒绝 |
| 桥/UI | 所有受影响端点参数与错误码一致；成功响应 `sourceSha256`；原调用不带参数仍工作；冲突 sheet 三语/AX/快照 `officeconflict` 可拍；无内容/段落文本泄漏进错误或快照 |
| 回归 | 既有 docx/pptx 定向套件全过；UI 正常保存后刷新内容/关闭 sheet 不回归 |

**风险与回退**：临时快照占磁盘（编辑结束清理；清理失败只留临时目录）；对超大文件哈希在后台，不阻塞主线程；两次闸门仍存在极小窗口（平台无原子 compare-and-swap 文件操作），但已最小化且绝不把外部源作为索引依据；若某 patcher 无法安全改为守护写入，保持该入口旧行为并在 UI/文档明确「仅文本/批注/表格/裁剪原地保存受保护」，记录偏差。**依赖/顺序**：无外部依赖；批次 B，O-04/其他可并行复核。

**边界与不宣称**：只保护原地编辑/保存链路；不会把外部修改自动合并回草稿，不会按相同文本猜测段落位置；Save Copy 写的是用户本地草稿基于打开快照的结果，不是外部新版本；新文件导出（inPlace:false）不需要来源快照；桥调用方不传 `expectedSha256` 时保留旧兼容行为。临时快照不持久化、不进入同步/备份；哈希/临时文件失败不得覆盖源或旧 `.bak`。

**详细接口草案（实现参考）**：
```swift
nonisolated enum OfficeSourceVersionCore {
    struct Stamp: Codable, Equatable, Sendable { var size: Int64; var modifiedMillis: Int64; var sha256: String }
    enum Check: Equatable, Sendable {
        case match(stamp: Stamp)
        case changed(reasons: [String], current: Stamp) // reasons: size|modified|digest
        case missing
        case unreadable(String)
    }
    enum PatchOutcome: Equatable, Sendable {
        case applied(count: Int, source: Stamp)
        case noChanges(source: Stamp)
        case conflict(current: Stamp)
        case failed(code: String, message: String)
    }
    static func classify(expected: Stamp?, current: Stamp?) -> Check
    static func normalizedDigest(_ raw: String) -> String? // 64 位小写 hex
}
```
IO 层（`OfficeSourceVersionIO`）：
```text
openSnapshot(for url):
  data stream -> sha256/size/mtime（后台 detached）
  copy original bytes -> temp snapshot file (0600, temp dir, cleanup token)
  recheck current stamp == snapshot stamp? else retry once / fail
saveGuarded(patcher, source url, expected stamp, edits, snapshotURL):
  temp patched archive + unzip -t
  current = stamp(url); classify(expected, current)
    conflict/missing/unreadable -> 删 temp，返回对应错误（不触 .bak/源）
  temp backup <- copy(url, preserving bytes); verify backup digest == expected.sha256
  recheck current = stamp(url); classify(expected, current) -> 失败删 temp+temp backup，返回冲突
  atomic move backup -> "<name>.<ext>.bak"；replace source -> patched archive；verify readback
saveCopy(patcher, snapshotURL, outputURL, edits):
  在 snapshot 上打补丁 -> 写 outputURL（输出已存在按既有规则留 .bak 或拒绝；不碰当前 source）
```
冲突 JSON 示例（`POST /documents/docx/edit`）：
```json
{"ok":false,"code":"source-changed","error":"The file changed outside Desire. Reload or save a copy.",
 "currentSha256":"<64 hex>","currentSize":45056,"currentModifiedMillis":1790000000000}
```
成功示例：`{"ok":true,"applied":2,"path":"…","backup":"…docx.bak","sourceSha256":"<64 hex>"}`。缺文件/坏包：`code=source-missing|source-unreadable`，不创建备份。

## 3. ⑦ O-04 PDF 涂黑结果自动验证与报告（P1 · Office）

**用户场景**：用户导出涂黑副本（矩形批注或 `/pdf/redact` 指定区域）后，不能只凭「写入成功」相信敏感文字真的没了；需要自动回读输出 PDF 验证：页数/页面尺寸一致、被涂页无可提取文字、涂黑区域实际为黑、未涂页文本保留，以及明确的失败问题码；失败不应把未验证文件留在目标路径。

**现状依据（PARTIAL）**：`PDFSecurity.rebuildRasterized`（`PDFSecurity.swift:33`）把被涂页整页栅格化并保留未涂页；`redactRegions`（`:83`）与 `redactRectangleAnnotations`（`:141`）返回涂黑页数或 nil；`AutomationServer.pdfRedact`（`AutomationServer.swift:14920-14934`）只返回 `{ok,pages}`；`PDFViewerView+Security.exportRedactedCopy`（`PDFViewerView+Security.swift:11-23`）只设 `statusNote`。现有 `PDFSecurityCore` 只校验输入矩形；**缺输出回读验证、问题分类、UI/桥报告与失败清理**。

**设计契约**：
- 新增 Foundation-only `PDFRedactionVerifyCore`（进 harness）：
  - `IssueCode`：`output-unreadable`、`page-count-mismatch`、`page-bounds-changed`、`redacted-text-extractable`、`redaction-rect-not-dark`、`unredacted-text-lost`、`unredacted-annotation-lost`、`output-same-as-source`；`Status = verified | failed`（有任 issue 即 failed）；`Issue(code, page?)`；`Report(status, sourcePages, outputPages, redactedPages, checkedRects, issues, textRemovedPages)`。
  - 输入抽象 `PageObservation(pageIndex, isRedacted, sourceTextLength, outputTextLength, sourceAnnotationCount, outputAnnotationCount, boundsMatch, redactionSamples: [(rectIndex, darkFraction, averageLuma)])`；规则：被涂页 `outputTextLength == 0`（忽略空白后）且 `redactionSamples` 每框内部采样 `darkFraction >= 0.98` 且 `averageLuma <= 0.18`；未涂页文本归一化后与源相等（源无文本则输出也无）、批注数不少于源；页数/边界（容差 ≤1pt）一致；输出路径不得等于源。阈值/容差写入 Core 常量并有真值表；报告**不含被涂文字/参数**，仅计数与码。
- IO 验证器 `PDFRedactionVerifier`（`PDFSecurity.swift` 同文件或独立 `PDFSecurity+Verify.swift`）：
  - 用独立 `PDFDocument(url:)` 重新打开输出（与写入对象分离），逐页取 `page.string`（只用于计算字符数/归一化比较，不输出原文）、annotations、mediaBox；对被涂页按 `page.thumbnail`/CGContext 渲染到固定像素（例如 144 DPI，上限每页 2MP），在每框内缩 2pt 采样网格计算暗像素比例与平均亮度；被涂页还要求输出 annotations 为空（栅格页不留批注），未涂页检查文字/批注保持；失败时删除输出文件（仅当路径不等于源且为本次新建；若输出原本存在由 `securityRefusal` 已拒绝）。
  - 写入流程：`rebuildRasterized` 写临时输出或直接写目标后立刻验证；验证失败删除目标并返回 `redaction-unverified`，源文件不变；成功返回 `RedactionVerification` 供 UI/桥。
  - 性能预算：验证渲染每被涂页 ≤2MP、单页 ≤200ms（Apple Silicon 实测基线记录，不达标降采样并记录降级；总时长 ≤ 页数 × 250ms；主线程外计算/后台 Task，不阻塞 UI）。
- UI：新增 `PDFRedactionReportSheet`（或在 `PDFViewerView` 既有安全面板结果上展示 compact sheet）：成功显示 `Verified redacted copy` + 页数/被涂页数/检查区域数/「红acted pages have no selectable text」/「Unredacted pages keep text」；失败显示问题码列表与「未写入/已删除副本，源文件未改动」；按钮 `Reveal in Finder`、`Done`；AX ids `pdf.redaction.report`、`pdf.redaction.issue.<code>`；三语。`exportRedactedCopy` 与安全面板动作改调带验证路径；旧 `statusNote` 保留简短结果。
- 桥：`POST /pdf/redact` 成功返回 `{ok,pages,verification:{status,sourcePages,outputPages,redactedPages,checkedRects,issues:[{code,page?}],textRemovedPages}}`；失败返回 `{ok:false,code:"redaction-unverified",error:...,verification:...}` 且输出文件不存在；新增只读诊断 `POST /pdf/redaction/verify`（`source`,`output`,`redactedPages?`，可选 `rectsByPage?`）供 E2E/复核，不新增 Agent 工具；`/panel/snapshot?name=pdfredactionreport` 可拍报告。
- 文档：`BRIDGE.md` 更新 `/pdf/redact` 响应并加 `/pdf/redaction/verify`；`OFFICE-SUPPORT.md` PDF 行补「涂黑副本自动验证与报告；不宣称附件/文档级元数据清除」。

**实现拆解**：① `PDFRedactionVerifyCore.swift` + harness 真值表（所有 IssueCode/阈值/排序/计数）；② `PDFRedactionVerifier` 独立回读/渲染采样/失败删除/结果结构；③ `PDFSecurity` 导出入口返回 `Result`/结构化报告并接失败清理；④ UI 报告 Sheet + 三语/AX/快照 fixture；⑤ 桥字段 + `/pdf/redaction/verify`；⑥ `tests/pdf-redaction-verify-e2e.py` + `pdf-redaction-verify` 定向，回归 `pdf-security`、`pdf-form-flatten`、`pdf-export-pages`、`pdf-compress`。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 每 IssueCode 触发/不触发；阈值边界（darkFraction 0.97/0.98、luma 0.18/0.19、页边界 1pt）；被涂页文字非空判失败；未涂页文字丢失判失败；问题排序稳定；报告无文本泄漏 |
| 夹具/桥 | 3 页 PDF（文字+矩形批注在页 1/2）；导出涂黑副本 → `verification.status=verified`、页数/尺寸一致、被涂页 `page.string` 为空、未涂页文字与批注保留、采样暗覆盖率达标；源文件字节不变；同路径/已存在/加密/签名域仍拒绝；只读/写失败/坏输出路径不留下半成品；`/pdf/redaction/verify` 复验通过；伪造未涂/无文本输出触发问题码路径（Core + 通过夹具注入或坏 PDF） |
| UI/快照 | `pdfredactionreport` 快照可拍，成功/失败两种 fixture 状态字段正确；AX id/三语齐全；失败时 Reveal 不可用、Done 可关闭 |
| 回归 | `pdf-security` 既有矩形候选/水印/加密通过；PDF flatten/compare/export pages 不回归；验证总耗时满足预算（记录实测） |

**风险与回退**：PDFKit 对扫描图页 `page.string` 可能返回空（符合要求）或偶发不可预测；Core 用归一化文本与阈值，IO 采样固定 DPI/区域，跨样本先验证再定阈值，不达标则保留文本/页数/边界强校验并把像素采样标为 warning（写规划偏差）。若验证库导致现有各 PDF 导出不稳定，可只在「涂黑副本」路径启用验证，不影响水印/加密/flatten；失败删除仅针对本次新建输出。**依赖/顺序**：批次 C；与 O-03 独立。

**边界与不宣称**：验证只覆盖页面文本层、涂黑像素覆盖、页数/页面边界、未涂页文本/批注保持；不宣称文档级元数据、附件、嵌入文件、书签或未知注释类型已清除；不提供可逆/可编辑涂黑；不会修改源文件；验证失败只删除本次新建的输出（输出路径必须已由 `securityRefusal` 确认不同于源且原本不存在）。

**详细接口草案（实现参考）**：
```swift
enum PDFRedactionVerifyCore {
    enum IssueCode: String, Codable, CaseIterable {
        case outputUnreadable = "output-unreadable"
        case pageCountMismatch = "page-count-mismatch"
        case pageBoundsChanged = "page-bounds-changed"
        case redactedTextExtractable = "redacted-text-extractable"
        case redactionRectNotDark = "redaction-rect-not-dark"
        case unredactedTextLost = "unredacted-text-lost"
        case unredactedAnnotationLost = "unredacted-annotation-lost"
        case outputSameAsSource = "output-same-as-source"
    }
    struct PageObservation: Equatable, Sendable {
        var pageIndex: Int; var isRedacted: Bool
        var sourceTextLength: Int; var outputTextLength: Int
        var sourceAnnotations: Int; var outputAnnotations: Int
        var boundsMatch: Bool
        var darkFractions: [Double]; var averageLumas: [Double] // per redaction rect
    }
    struct Report: Codable, Equatable, Sendable {
        var status: Status // verified | failed
        var sourcePages: Int; var outputPages: Int
        var redactedPages: [Int]; var checkedRects: Int
        var textRemovedPages: [Int]
        var issues: [Issue] // sorted by page then code
    }
    static func evaluate(sourcePages: Int, pages: [PageObservation]) -> Report
}
```
采样规则：每被涂页 `page.thumbnail`/CGContext 以 144 DPI 渲染（封顶 2MP；Overlay? 不，直接渲染），按页面旋转 unwrap 与 mediaBox 映射把每个涂黑 rect 转到位图坐标；框内缩 2pt 后按约 4pt 网格采样；`darkFraction = luma <= 0.18` 比例，平均 luma 阈值 0.18，要求 `darkFraction >= 0.98`。未涂页文本做 whitespace 归一化后与源相等（避免 PDFKit 抽取空白差异）；批注计数不少于源。验证失败删除输出；结果无原始文本。报告 JSON：
```json
{"status":"verified","sourcePages":3,"outputPages":3,"redactedPages":[1],
 "checkedRects":2,"textRemovedPages":[1],"issues":[]}
```
失败：`{"status":"failed",... ,"issues":[{"code":"redacted-text-extractable","page":1}]}`，桥层 `ok:false, code:"redaction-unverified", error:"Redaction verification failed: …"`，输出路径不存在。

## 4. ⑥ I-02 PSD/OpenRaster 导出降级摘要可见（P1 · ImagePro）

**用户场景**：用户把 16 位/含调整层/矢量蒙版/非连续组/带蒙版图层导出为 PSD 或 OpenRaster，导出成功并不代表所有可编辑细节完整保留；现在 UI 只有一行临时 toast，桥/工具对 PSD 只回 `downgradedTo8Bit`，对两种格式的字段不一致，用户和自动化都看不出实际丢了什么。

**现状依据（PARTIAL）**：`PSDWriter.Result`（`PSDWriter.swift:9-17`）已有 `layers/skipped/downgradedTo8Bit/groups/flattenedGroups/flattenedVectorMasks`，`export` 返回这些计数（`:120-126`）；`OpenRasterIO.ExportResult`（`OpenRasterIO.swift:9-16`）有 `layers/groups/flattenedGroups/skipped/warnings/downgradedTo8Bit`，导出时在 `:71-224` 写入多条英文 warning；`ImageEditorSession.export`（`ImageEditorSession.swift:1118-1164`）只在 `flash` 里拼计数（PSD 含 groups/flattened/masks，ORA 只拼 skipped/downgraded），无持久报告/详情；`ImageEditorCommands` 的 export 响应（`ImageEditorCommands.swift:1447-1463`）对 PSD 仅回 `downgradedTo8Bit`，ORA 回 layers/groups/skipped/warnings/downgraded；Agent 工具也经同一命令回执。**结论：真实计数/警告已完成，缺统一结构化摘要、PSD 回执字段补齐、详情 UI 与快照。**

**设计契约**：
- 新增 Foundation-only `ImageExportIntegrityCore`（进 harness）：
  - `Format = psd | ora`；`NoticeCode = bit-depth-downgraded | layer-skipped | group-flattened | vector-mask-flattened | blend-mode-fallback | mask-omitted | adjustment-skipped | crop-layer-skipped`；`Notice(code, count)` 去重/固定顺序；`Report(format, layers, groups, skipped, flattenedGroups, flattenedVectorMasks, downgradedTo8Bit, notices, hasLoss)`。
  - 工厂 `reportForPSD(result)` / `reportForORA(result)` 只读现有计数、warnings 中的计数映射（ORA 的 warning 逐条原因以结构化 notices 加入 `OpenRasterIO.ExportResult`；不改导出行为/像素/zip 规则）；`hasLoss` = 任一通知为降级/跳过/展平；摘要文本由本地化层生成，不包含图层名/路径（避免桥泄漏内容）。
- Writer/IO：`PSDWriter.Result` 增 `notices`（由工厂生成或字段侧生成）；`OpenRasterIO.ExportResult` 增 `notices` 并保留旧 `warnings` 字段（兼容旧调用/测试）；导出逻辑/备份/`unzip -t` 不变。
- Session/UI：`ImageEditorSession` 增 `@Published private(set) var lastExportReport: ImageExportIntegrityCore.Report?`（内存态，随下次导出/关闭清空）；`export` 成功后生成报告；存在 `hasLoss` 时展示 `ImageExportReportSheet`（紧凑 420×?；标题「Export report · PSD/ORA」，行：保留图层数/组数、跳过项、展平项、位深降级、多格式 warning 列表；按钮 `Reveal in Finder`、`Done`；AX `image.export.report`、`image.export.report.notice.<code>`）；无降级时保留现有 flash「Exported …」摘要，不打扰普通导出；三语文案。
  - 离屏快照 `imageexportreport`：fixture 报告（PSD 16-bit→8-bit + 1 skipped + 1 flattened vector mask）渲染 Sheet，返回 PNG/report 字段。
- 桥/工具：`POST /image/edit` action `export` 对 PSD/ORA 统一回 `{ok,path,exportReport:{format,layers,groups,skipped,flattenedGroups,flattenedVectorMasks,downgradedTo8Bit,notices:[{code,count}],hasLoss}}`，同时保留 ORA 旧 `layers/groups/skipped/warnings/downgradedTo8Bit` 字段及 PSD 旧 `downgradedTo8Bit`；Agent image 工具回执同 JSON（不新增工具名/参数）；`/panel/snapshot` 新 fixture；文档 `BRIDGE.md`/`MODULE-IMAGEPRO.md`。

**实现拆解**：① Core + harness 真值表（PSD/ORA 计数→通知、去重/排序、hasLoss、零通知）；② Writer/IO 字段回填（不改像素算法）；③ Session 报告状态 + 报告 Sheet/三语/AX + 快照 fixture；④ 桥响应统一字段与旧字段保留；⑤ `tests/image-export-integrity-e2e.py` + `image-export-integrity` 定向；回归 `image-ora`、`psd-16bit`、`image-vector-mask`、`image-crop`、`image-alpha-trim`。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 16 位降级、跳过调整/空像素层、组展平、矢量蒙版展平、ORA blend fallback/mask omitted 等通知码与计数；去重排序；`hasLoss` 假/真；无通知报告；不含图层名/内容 |
| 夹具/桥/UI | 16 位含调整层+矢量蒙版+非连续组文档导出 PSD：`.psd.bak`/写后回读? PSD 回读已有测试；桥 `exportReport.notices` 含预期码与 count，旧 `downgradedTo8Bit` 保持；ORA 导出含 skip/blend/mask：旧 `warnings` 仍存在且 `notices` 结构化；正常低复杂度文档 `hasLoss=false` 不弹报告；`imageexportreport` 快照可拍且字段/三语/AX 正确 |
| 回归 | `image-ora` 21/21、`psd-16bit`、`image-vector-mask`、`image-crop`、`image-alpha-trim`；导出像素/zip/`.bak` 行为不变 |

**风险与回退**：ORA warning 文本解析不可取——在产生 warning 的 IO 位置同步构造结构化 notices；若某 warning 暂无码，先归 `layer-skipped` 并在测试/文档注明，不丢计数；报告 Sheet 只读展示，不改导出文件；回退仅删除报告展示/字段，导出像素/文件不变。**依赖/顺序**：批次 D，可与 O-04 并行。

**边界与不宣称**：报告只展示降级/跳过/展平摘要，不改变 PSD/ORA 的像素、层顺序、blend/蒙版/裁剪算法；不宣称“导出成功=完全可编辑往返”；不把图层名/路径加入桥/工具报告；打开 PSD/ORA 的导入警告维持现有计数逻辑，不在本项扩为完整导入报告（记为已知边界，后续如有需求单列）。

**统一回执示例（PSD 与 ORA 同形）**：
```json
{"ok":true,"path":"/tmp/out.psd",
 "exportReport":{"format":"psd","layers":12,"groups":3,"skipped":1,
  "flattenedGroups":1,"flattenedVectorMasks":1,"downgradedTo8Bit":true,
  "notices":[{"code":"bit-depth-downgraded","count":1},
             {"code":"layer-skipped","count":1},
             {"code":"group-flattened","count":1},
             {"code":"vector-mask-flattened","count":1}],
  "hasLoss":true},
 "downgradedTo8Bit":true}
```
ORA 同时保留 `layers/groups/skipped/warnings/downgradedTo8Bit` 旧键；新增 `groups` 等统一键不删除旧键。Notice 排序固定：`bit-depth-downgraded`, `layer-skipped`, `adjustment-skipped`, `group-flattened`, `vector-mask-flattened`, `blend-mode-fallback`, `mask-omitted`, `crop-layer-skipped`；相同码合并 count。

## 5. ① B-03 隐私控件作用范围与生效时机（P1 小项 · Browser）

**用户场景**：用户在设置里打开「Disable WebRTC」或切换 Cookie 策略，不知道这影响当前已打开页面、下一个新标签、无痕窗口、WebApp、扩展页还是后台离屏读取；也不知道哪些控件是 JS 级限制、哪些由 WebKit 默认实现。需要一张如实的矩阵和说明，而不是靠猜。

**现状依据（PARTIAL）**：`PrivacyModeStore.applyPrivacySettingsStore`（`PrivacyModeStore.swift:69-159`）在配置创建时设 Cookie 策略和 WebRTC JS 脚本（`atDocumentStart`/`atDocumentEnd`，`forMainFrameOnly:false`）；浏览器标签 `WebView.makeConfiguration` 调用它（`WebView.swift:612`），创建/重建后 `registerWebView`（`:779`、`:963`）让 Cookie 策略热更新到已打开标签；`PrivacyModeState`（`PrivacyMode.swift:4-10`）有 `blockThirdPartyCookies/blockAllCookies/preventCrossSiteTracking/hideIPAddress` 等字段未参与任何接线（历史残留）。`WebAppWindowView`（`:169-205`）创建 WebApp WebView 时只应用 Content Blocker/GPC，**没有调用** `PrivacyModeStore.applyPrivacySettingsStore` 或 `registerWebView`；扩展宿主 `PluginBackgroundRuntime.swift:129`、`ExtensionPopupWebView.swift:22`、`ExtensionOptionsWindow.swift:70` 与离屏 `URLReader.swift:44`/`WorkflowScheduledRunner.swift:29`/`ResearchBriefPageFetcher.swift:31` 等也都不经过该入口。`PrivacySettingsSection`（`:110-125` 等）只有零散「applies to new tabs / JS-level」说明；桥有 `/privacy/cookie-policy`、`/privacy/webrtc`（`AutomationServer.swift:5186-5206`），无作用域查询。**结论：浏览器普通/无痕/访客/容器标签已有接线，WebApp 缺接线；全局缺可核对矩阵与说明。**

**设计契约**：
- 新增 Foundation-only `PrivacyScopeCore`（进 harness）：
  - `Target = browserTab | incognitoTab | guestWindow | containerTab | webApp | extensionHost | offscreenHelper`；`Control = cookiePolicy | webRTCBlock | trackingProtection | httpsUpgrade | clearData`；`Timing = atCreation | newPages | currentAndNew | notApplied`；`Row(control, target, timing, noteCode)`；`Matrix(rows)` 固定枚举顺序、稳定编码/查询。
  - 事实映射（据实现填写；WebApp 补接线后 `webRTCBlock`/`cookiePolicy` 为 `newPages`/`newPages`（新窗口/重载；Cookie 策略对已注册 WebApp 窗口可即时）；`extensionHost`/`offscreenHelper` 明确 `notApplied`；`httpsUpgrade` 仅浏览器标签导航；`clearData` 覆盖默认/档案/容器/无痕/WebApp 隔离库，扩展与离屏临时 store 另行处理）；矩阵不包含网络层保证，`webRTCBlock` 文案固定「JS-level restriction; not a network kill switch」。
- 接线补齐：`WebAppWindowView` 创建 WebView 时调用 `PrivacyModeStore.shared.applyPrivacySettingsStore(to:)`（Cookie 策略 + 启用时 WebRTC 脚本）并在创建后 `registerWebView(webView)`（窗口关闭释放弱引用；沿用现有弱表机制）；WebApp 的 Content Blocker/GPC 顺序不变。扩展宿主/离屏助手保持不应用（避免改变扩展 API 语义/内部抓取行为），矩阵与 UI 明确说明「not applied / isolated」。
- UI：`PrivacySettingsSection` 顶部/尾部新增「Where These Settings Apply…」按钮打开 `PrivacyScopeSheet`（`SettingsContainer` 风格或独立 sheet；标题 + 矩阵表：列 = 普通标签/无痕/访客/容器/WebApp/扩展宿主/离屏；行 = Cookies/WebRTC/追踪保护/HTTPS 升级/清除数据；单元格用本地化档位「新页面 / 新窗口与重载 / 当前与新建 / 不适用」；底部说明 WebKit 默认拦第三方 Cookie、WebRTC 是 JS 层、部分设置改后对已开页面需重载）；AX `privacy.scope.open`、`privacy.scope.matrix`；三语；离屏快照 `privacyscope` fixture 渲染 Sheet。
- 桥：`GET /privacy/scope` 返回 `{ok, controls:[...], rows:[{control,target,timing,note}], limitations:[...]}`（与 UI 同源，无用户数据）；现有 `/privacy/cookie-policy`、`/privacy/webrtc` 保持；`/privacy/scope` 仅自动化/诊断，不新增 Agent 工具。
- 说明修订：Settings 中 WebRTC/Cookie/HTTPS 文案与矩阵一致（COOKIE 三级仍由 WebKit 默认拦截第三方，WebRTC 不宣称网络层），`docs/ARCHITECTURE.md`/`BRIDGE.md` 同步作用域名。

**实现拆解**：① `PrivacyScopeCore` + harness（矩阵顺序/查询/编码/限制文案）；② `PrivacyModeStore` 补 WebApp 应用入口与注册；③ Settings 按钮/`PrivacyScopeSheet`/三语/AX/快照；④ `GET /privacy/scope`；⑤ `tests/privacy-scope-e2e.py` + 定向，回归 `cookie-policy`、`webapp-window`、`extension-options`、`extension-event-queue`（如涉扩展宿主）、`webapp-notifications`。

**验收矩阵**：
| 层 | 断言 |
|---|---|
| harness | 7×5 矩阵每行存在/固定顺序/duplicate 无；WebApp/extension/offscreen 档位符合事实；timing/noteCode 映射；JSON/桥 key 稳定 |
| E2E | `/privacy/scope` 返回 35 行/limitations；正常新标签启用 WebRTC 后 `typeof RTCPeerConnection === 'undefined'` 且 `navigator.mediaDevices.getUserMedia` reject；无痕新标签同样拦截；WebApp 新开窗口（`/webapps/add`+`/webapps/open`/`/webapps/eval` 或现有 fixture）同样拦截且 Cookie 策略生效（allow 可写/never 不可写，按 fixture 判）；已有 WebApp 窗口在策略改变后 Cookie 行为即时生效（registered）；扩展/离屏矩阵标 notApplied 且未宣称拦截（不要求扩展页面跑 WebRTC）；`privacyscope` 快照可拍、字段/三语/AX 正确；`cookie-policy` 回归通过 |
| 回归/范围 | `webapp-window` 下载/麦克风权限回归；`extension-options` 不回归；不改 WebKit 默认第三方 Cookie 行为；无新网络层拦截宣称 |

**风险与回退**：WebApp 补 Cookie/WebRTC 可能影响 WebApp 页面脚本/登录态，先在 `webapp-window`/`webapp-notifications` 回归；若 `registerWebView` 对已销毁 WebApp 窗口产生残留，使用弱引用清理（现有 `PrivacyModeStore.registeredWebViews` 已用 `WeakWebViewBox`，在 `applyCookiePolicy` 清理）；若 WebApp 策略导致兼容性问题，可仅保留说明矩阵（WebApp 标 notApplied）并记录偏差，不阻断其它四项。**依赖/顺序**：最小项，批次 E 最后；矩阵与实现必须同源。

**B-03 细节补充**：WebApp 窗口接线采用 `PrivacyModeStore.shared.applyPrivacySettingsStore(to: config)`（在 Content Blocker/GPC 配置之后、创建 `WKWebView` 之前）并在 `noteWebView` 后调用 `registerWebView(webView)`；由于 `registeredWebViews` 为弱引用，窗口关闭自动失效。扩展宿主/离屏助手不应用 WebRTC JS/Cookie 策略（保持 extension storage/内部抓取语义），但 `PrivacyScopeCore` 明确标 `notApplied` 及原因码 `extension-host-isolated`/`offscreen-helper-isolated`，设置页与 `/privacy/scope` 不夸大为全局拦截；`PrivacyModeState` 历史未使用字段不做数据迁移/删除（避免旧 blobs 解码变化），矩阵只展示实际控件。E2E 的 WebApp 用例通过 `/webapps/add` + `/webapps/open` + `/webapps/eval` 检查 `typeof RTCPeerConnection`/`getUserMedia` 拒绝与 `document.cookie`；扩展宿主不做 JS 断言，仅矩阵与既有扩展回归。

## 6. 跨条目契约、错误码与兼容

| 项 | 新字段/协议（全部 Optional 或内存态，旧数据兼容） | 错误/原因码 | 回退 |
|---|---|---|---|
| V-02 | `/video/state.previewLifecycle` 计数（issued/applied/discarded*/pendingTicket/appliedTicket/latestTicket/busy）；`isPreviewBuilding` 内存态；DEBUG `/video/preview/hold` | 无新持久错误码；诊断状态枚举 commit/discard(cancelled/superseded/stale/released) | 只加提交闸门/诊断，不改合成结果；回退保留旧 `preview` 字段 |
| O-03 | 桥请求可选 `expectedSha256`；成功响应 `sourceSha256`；编辑器快照临时文件（不入库）；冲突 sheet 内存态 | `source-changed`、`source-missing`、`source-unreadable`、`output-same-as-source`、`output-exists`、`write-failed`、`backup-failed`；旧调用不传参数行为不变 | 保护只作用于原地保存/UI 编辑；新建导出/自动调用不受影响；不自动合并 |
| O-04 | `/pdf/redact` 成功/失败附加 `verification`；新只读 `POST /pdf/redaction/verify`；报告 Sheet 内存态 | `redaction-unverified` + `output-unreadable/page-count-mismatch/page-bounds-changed/redacted-text-extractable/redaction-rect-not-dark/unredacted-text-lost/unredacted-annotation-lost/output-same-as-source` | 仅涂黑副本启用；水印/加密/flatten 旧路径不变；失败删本次输出、源不变 |
| I-02 | `exportReport`（PSD/ORA 统一），旧 ORA 字段保留；`PSDWriter.Result`/`OpenRasterIO.ExportResult` 增 `notices`（内存）；`lastExportReport` 内存态 | Notice codes（bit-depth-downgraded/layer-skipped/group-flattened/vector-mask-flattened/blend-mode-fallback/mask-omitted/adjustment-skipped/crop-layer-skipped） | 仅展示/回执增强；导出像素/文件 `.bak`/`unzip -t` 不变 |
| B-03 | `GET /privacy/scope` 只读矩阵；WebApp 配置接线；`PrivacyScopeSheet`/快照；无持久字段 | 不适用（只读说明）；WebApp 创建失败沿用现有错误 | 若 WebApp 接线有回归，可仅保留矩阵并标 notApplied |

**统一原则**：新持久字段一律 Optional + 手写 `decodeIfPresent`（本版多数为内存态/桥派生字段，无新同步域）；不保存文档正文/敏感内容/图层名/参数；错误响应统一 `error` 可读文本 + 稳定 `code`（不把 `Result<_,String>` 用于 Swift 错误类型）；新增桥端点/字段/快照同步 `ep()` 文档、`tests/check-routes.py`、`tests/targeted.json`；`JSONSerialization` 标量带 `.fragmentsAllowed`；新 UI 三语+AX+离屏快照。

## 7. 统一验证矩阵、性能预算与五维证据

**定向检查（每项实施后跑一次自身定向，不每版全量）**：
| 项 | 定向区域/测试 | 夹具/判据 | 目标数字 |
|---|---|---|---|
| V-02 | `video-preview-lifecycle` (`tests/video-preview-lifecycle-e2e.py`) | 合成短视频/静帧工程 + DEBUG 门闩；旧任务跨 await 不提交；同 ID/无重复应用；代理切换；导出 snapshot 独立 | ≥12 |
| O-03 | `office-source-conflict` (`tests/office-source-conflict-e2e.py`) | 脚本生成 DOCX/PPTX（含段落/表格/批注）+ 外部替换（不同 mtime 与同 mtime 同 size 不同内容）；保存/另存/重载；`.bak`/zip 校验 | ≥12 |
| O-04 | `pdf-redaction-verify` (`tests/pdf-redaction-verify-e2e.py`) | 3 页文字+矩形批注 PDF；导出涂黑副本后 PDFKit 独立回读/采样；`/pdf/redaction/verify`；失败清理 | ≥12 |
| I-02 | `image-export-integrity` (`tests/image-export-integrity-e2e.py`) | 16 位/调整层/矢量蒙版/非连续组/蒙版混合文档；PSD/ORA 导出桥字段+UI 快照 | ≥12 |
| B-03 | `privacy-scope` (`tests/privacy-scope-e2e.py`) | `/privacy/scope` 35 行矩阵；普通/无痕/WebApp WebRTC+Cookie 行为；快照；回归 | ≥12 |

**回归（按改动面，不每次 190/agent-eval）**：`video-audio-fx`、`video-lut-export`、`video-mix-snapshots`、`video-frame-export`、`video-animation-export`；`docx-edit`、`docx-comment`、`docx-revisions`、`docx-paragraph-ops`、`docx-table`、`pptx-edit`、`pptx-table`、`pptx-comments`、`pptx-image-crop`；`pdf-security`、`pdf-form-flatten`、`pdf-export-pages`、`pdf-compress`；`image-ora`、`psd-16bit`、`image-vector-mask`、`image-crop`、`image-alpha-trim`；`cookie-policy`、`webapp-window`、`webapp-notifications`、`extension-options`。每项落地跑相关回归 + harness + Debug 构建；全量 190/agent-eval 仅在后续发版闸门按 VERSION-PLANNING §4.2 的改动面规则决定（本版未改 Agent 回合循环/会话/启动，默认不跑全量，规划实施记录写明）。

**纯逻辑 harness**：每个新 Core 加入 `tests/run.sh` SOURCES 和 `tests/main.swift` 真值表；`tests/run.sh` 静态闸门（本地化三语/格式/无死键、约定巡检、桥路由文档、What's New）每项收口必过。
**性能预算**：
- V-02：预览提交检查 O(1)/任务；不增加主线程同步 I/O；旧任务丢弃计数最终一致（`issued = applied + discarded* + pending`）；UI 徽标更新不触发合成；记录快速 20 次编辑时重建次数/主线程最长阻塞（目标 <16ms 单帧，实测写入记录）。
- O-03：源文件 SHA-256 流式哈希在后台（≤2MB 分块，64MB 文件目标 <300ms on Apple Silicon，实测；大文件不阻塞主线程）；保存两阶段临时目录清理；快照临时文件只在打开编辑器期间存在，关闭/取消清理；编辑 sheet 打开时无额外整文件内存峰值。
- O-04：验证独立回读 ≤2MP/页（144 DPI），每被涂页采样 ≤200ms（实测记录），总验证≤页数×250ms；失败删除 ≤1 次原子移除；不上传/不联网。
- I-02：报告生成 O(通知数) ≤微秒；不复制图层/不重编码；只读取现有 result。
- B-03：矩阵静态 35 行；WebApp 创建只多一次配置/注册；无全页遍历；UI 打开 Sheet 最坏 <1ms。

**五维证据**（声明/配置 → 执行接线 → 用户可见结果 → 持久化/重开 → 异常恢复）：
- V-02：无持久字段；声明=票据规则/诊断 → `rebuildPreview` 每 await 校验 + 最终同步应用 → 预览不闪回/徽标 → 导出 snapshot 独立/切工程旧任务丢弃 → 取消/代理删/关闭/门闩竞态。
- O-03：`expectedSha256`/快照（内存/临时）→ 所有原地 patcher 两阶段闸门 + 桥参数 → 冲突 sheet/另存/重载 → 成功 `.bak`/外部替换/同 mtime 同 size/缺失/坏 zip/旧调用兼容。
- O-04：报告结构/阈值/IssueCode → PDF 写入后独立回读渲染验证 + 失败删除 → 报告 Sheet/桥字段 → 源不动/输出路径/新文件；加密/签名拒绝与坏输出。
- I-02：Notice 类型/归一映射 → PSD/ORA result 回填 + Session + 桥统一 → 报告 Sheet 与既有 toast → 文件/备份/回读不变；16→8/跳过/展平/蒙版/ORA blend。
- B-03：矩阵事实 → PrivacyModeStore/WebApp 接线 + `/privacy/scope` → Settings 矩阵 Sheet/说明 → 新标签/无痕/WebApp/扩展/离屏实际断言 → 现有 Cookie/WebApp 回归。

## 8. 批次与依赖

| 批次 | 内容 | 顺序/依赖 | 验收出口 |
|---|---|---|---|
| A | V-02 预览代次与迟到结果防覆盖（Core+Store+UI+DEBUG 门闩+桥+E2E） | 独立，先做（P0 旗舰） | harness + `video-preview-lifecycle` ≥12 + 相关 video 回归 + Debug 构建 |
| B | O-03 DOCX/PPTX 源版本冲突保护（Core+IO 两阶段+快照+UI+桥+E2E） | 独立（可并 A 后半） | harness + `office-source-conflict` ≥12 + DOCX/PPTX 回归 + Debug 构建 |
| C | O-04 PDF 涂黑自动验证（Core+Verifier+UI+桥+E2E） | 独立 | harness + `pdf-redaction-verify` ≥12 + PDF 回归 + Debug 构建 |
| D | I-02 PSD/ORA 降级摘要（Core+Writer/Session+UI+桥+E2E） | 独立 | harness + `image-export-integrity` ≥12 + ImagePro 回归 + Debug 构建 |
| E | B-03 隐私作用域矩阵 + WebApp 接线 + UI/桥/E2E（小项） | 最小，最后可裁 | harness + `privacy-scope` ≥12 + cookie/webapp/extension 回归 + Debug 构建 |
| F | 收口：文档/What's New/CHANGELOG/本地化/静态闸门/harness/Debug 构建 | 全部后 | `tests/run.sh` 全过；规划 §10.1 实际记录；不自动发版 |

每项独立提交（一 commit/项，不混大改动）；开发期分支 `feat/v0.9.32` 只提交不推送；用户明确说「发」后按 `docs/VERSION-PLANNING.md` §4.2/§5：`scripts/release-gates.sh 0.9.32` → `scripts/release.sh 0.9.32`（本地稳定签名双架构默认轨道；Rust 无改动仍跑 `check-rust.sh`；§4.2 190/agent-eval 按改动面决定，默认不跑全量并在回执记录）。

## 9. 第 0 天 Go/No-Go 与 DoD

- **G-V（V-02）**：用 DEBUG 门闩证明旧任务能在 `buildComposition` 后、`naturalSize` await 后晚到并覆盖新结果（当前代码真实缺口）；实现后同一夹具 `discardedSuperseded/stale` 增加、`appliedTicket == latestTicket`。若门闩无法稳定复现（只偶发），保留诊断计数并先修所有 await 后校验，不宣称已覆盖所有时序。
- **G-O（O-03）**：先在最小 DOCX/PPTX 夹具证明外部替换（含同 mtime/同 size）会触发 `source-changed`，且源/旧 `.bak` 逐字节保持；快照临时文件清理与旧不带 `expectedSha256` 调用回归通过后才推广所有受影响 patcher；任一 patcher 失败保持旧行为并记录范围偏差。
- **G-P（O-04）**：PDFKit 独立回读能稳定区分被涂页文本为空/未涂页文本保留；采样在固定 144 DPI 夹具上阈值稳定；若任何一项跨样本不稳定，保留文本/页数/边界强校验，将像素采样降为 warning 并写清不宣称项。
- **G-I（I-02）**：PSD/ORA 每个已有计数/警告都能映射到稳定 Notice 且不丢计数；若 ORA warning 无法结构化，宁可在 IO 处加码也不从字符串猜；UI/桥字段一致。
- **G-B（B-03）**：WebApp 补接线后 `webapp-window`/`webapp-notifications`/`cookie-policy` 回归通过且扩展宿主/离屏行为无变化；若 WebApp 接线引起兼容回归（登录/脚本），降级为只读矩阵并在矩阵/说明中标 `notApplied`，不阻断主线。
- **DoD**：五个 Core 均 Foundation-only 进 harness；每项 `tests/targeted.json` 登记并自跑 ≥12；新增 UI 三语、AX、离屏快照；桥/工具文档 `ep()` 同步与 `check-routes` 通过；旧 JSON/旧文件/旧桥调用兼容；`.bak`/`unzip -t`/安全新文件规则保持；无敏感内容进入报告/桥/快照/日志；不触安装版、不重开沙箱、不新增同步域；`tests/run.sh` 全过；每项及收口 Debug 构建通过；`docs/AGENT-HISTORY.md` 与候补池/分析报告结论链接回填；**发布等用户明确说「发」**。

## 15. 界面线框与状态机附录（供实现/验收对照）

### 15.1 V-02 预览票据状态机与线框

```text
idle ──issue(ticket=n)──▶ building(n)
building(n) ──await 后 canCommit? cancelled ──▶ discard(cancelled)  [计数+1]
building(n) ──当前 ticket != n ──────────────▶ discard(superseded) [计数+1]
building(n) ──capturedRevision != liveRevision ─▶ discard(stale)    [计数+1]
building(n) ──同步提交(无 await)─────────────▶ applied(n) [replaceItem + seek + 诊断字段]
任意状态 ──deinit/cancel──▶ released
```

| ticket | cancelled | isLatest | revision 同 | 结果 |
|---|---|---|---|---|
| 当前 | true | 是 | 是 | discard(cancelled) |
| 旧 | false | 否 | 是 | discard(superseded) |
| 当前 | false | 是 | 否 | discard(staleSnapshot) |
| 当前 | false | 是 | 是 | commit（apply 后 appliedTicket=ticket） |
| 已应用 | false | 是 | 是 | commit 但 apply 不重复计数（返回 false） |

```text
┌─ VideoPro ──────────────────────────────────────────────┐
│ [Updating preview…]  ← 仅在最新请求 building 时出现      │
│ ┌──────────── 预览画布（最新项目快照） ───────────────┐ │
│ │                                   AX: video.preview.updating │
│ └─────────────────────────────────────────────────────┘ │
│ ▶ 00:12 / 01:30   [诊断字段仅 /video/state 可见]          │
└─────────────────────────────────────────────────────────┘
```

### 15.2 O-03 冲突闸门与 Sheet 线框

```text
保存请求：expectedStamp(打开/上次成功) + 当前文件 stamp
  ├─ 当前缺失 ─────────────▶ source-missing（源/旧 .bak 不动）
  ├─ 当前不可读/解包失败 ───▶ source-unreadable（不动）
  ├─ sha256 不同 ──────────▶ source-changed（不动，显示冲突 Sheet）
  └─ sha256 相同
       ├─ 生成临时补丁包 + unzip -t 通过
       ├─ 第一闸门通过 → 临时备份校验摘要=expected
       ├─ 第二闸门通过 → 原子移备份 + 原子替换源 + 回读
       └─ 任一闸门失败 → 删临时包；源与旧 .bak 保持
```

```text
┌─ Source changed outside Desire ─────────────────────────┐
│ report.docx was modified by another app after you opened│
│ it. Nothing was written to the file or its .bak.        │
│ Opened: 2026-12-17 10:14 · 42 KB · <digest prefix>      │
│ Now:    2026-12-17 10:19 · 45 KB · <digest prefix>      │
│ Local edits in this window are kept until you choose.   │
│ [Reload from Disk]  [Save Copy…]          [Cancel]      │
│ AX: office.conflict.title/.reload/.save-copy/.cancel    │
└─────────────────────────────────────────────────────────┘
```

### 15.3 O-04 涂黑验证报告线框与问题码映射

```text
┌─ Redacted copy verified ────────────────────────────────┐
│ 3 pages · 1 redacted page · 2 redaction rectangles      │
│ ✓ Rasterized page has no selectable text                │
│ ✓ Redaction rectangles are covered in black             │
│ ✓ Unredacted pages keep their text and annotations      │
│ Saved: report-redacted.pdf        [Reveal in Finder] [Done] │
│ AX: pdf.redaction.report                                 │
└─────────────────────────────────────────────────────────┘
失败：输出被删除，源文件未改动；列出 issue codes，不显示被涂文字。
```

| 观察 | 结果问题码 |
|---|---|
| 输出打不开/不是 PDF | `output-unreadable` |
| 页数不同 | `page-count-mismatch` |
| 页大小差 >1pt | `page-bounds-changed` |
| 被涂页可提取非空文本 | `redacted-text-extractable` |
| 涂黑框内暗覆盖 <0.98 或均值亮度 >0.18 | `redaction-rect-not-dark` |
| 未涂页归一化文本与源不等 | `unredacted-text-lost` |
| 未涂页批注数少于源 | `unredacted-annotation-lost` |
| 输出路径等于源 | `output-same-as-source` |

### 15.4 I-02 导出报告 Sheet 与通知映射

```text
┌─ Export report · PSD ──────────────────────────────────┐
│ Exported 12 layers · 3 groups · 4 skipped · 1 flattened │
│ ⚠ 16-bit document downgraded to 8-bit output (1)        │
│ ⚠ 1 group flattened (non-contiguous members)            │
│ ⚠ 1 vector mask flattened to raster (no vmsk)           │
│ [Reveal in Finder]                              [Done]  │
│ AX: image.export.report / image.export.report.notice.<code> │
└────────────────────────────────────────────────────────┘
```

| 结果事实 | NoticeCode（去重计数） |
|---|---|
| `downgradedTo8Bit` | `bit-depth-downgraded` |
| `skipped > 0`（图层/调整层） | `layer-skipped` / `adjustment-skipped` |
| `flattenedGroups > 0` | `group-flattened` |
| `flattenedVectorMasks > 0` | `vector-mask-flattened` |
| ORA blend 无等价项 | `blend-mode-fallback` |
| ORA 图层蒙版未导出 | `mask-omitted` |
| ORA 裁剪外图层跳过 | `crop-layer-skipped` |

### 15.5 B-03 隐私作用域线框与矩阵样例

```text
┌─ Where These Settings Apply ─────────────────────────────────────────────┐
│ Control              Normal  Incognito Guest Container WebApp Ext Host Offscreen │
│ Cookies (1st party)  New+Open New+Open New+Open New+Open New Window  Not applied  Not applied │
│ Disable WebRTC (JS)  New page New page New page New page New window  Not applied  Not applied │
│ Tracking Protection  Rules+Reload …                                    Not applied  Not applied │
│ HTTPS Upgrade/Only   Navigations …                                     Not applied  Not applied │
│ Clear Data           Default/profile/container + WebApp isolated stores; extensions/offscreen separate │
│ Notes: WebKit blocks third-party cookies by default; WebRTC is JS-level, not a network kill switch;  │
│        open pages may need a reload for JS changes.                                    │
└──────────────────────────────────────────────────────────────────────────┘
AX: privacy.scope.matrix；设置入口按钮 privacy.scope.open；快照 fixture privacyscope。
```

## 10. 详细协议与接口样例

### 10.1 V-02 诊断/门闩协议

`GET /video/state` 与 `POST /video/edit {"action":"state"}` 追加：
```json
"previewLifecycle": {
  "issued": 14, "applied": 9,
  "discardedCancelled": 2, "discardedSuperseded": 2, "discardedStale": 1,
  "pendingTicket": 15, "appliedTicket": 14, "latestTicket": 15,
  "busy": true
}
```
约束：`issued = applied + discardedCancelled + discardedSuperseded + discardedStale + (pendingTicket != nil ? 1 : 0)`（`released` 计入 discardedCancelled 或单独 `discardedReleased` 字段，若单独保留则守恒式加入该字段）；无路径/项目内容。DEBUG 门闩：
```json
POST /video/preview/hold {"stage":"naturalSize","release":false}
→ {"ok":true,"stage":"naturalSize","held":true}
POST /video/preview/hold {"stage":"naturalSize","release":true}
→ {"ok":true,"released":true}
```
门闩只挂起下一次抵达该阶段的预览任务（带超时 10s 自动释放，避免测试挂死），仅当应用以 `--automation` 运行且 DEBUG 构建注册；release 可重复调用幂等；测试结束必须清理（`release:true`）。正常构建/用户交互不发请求、不受影响。

### 10.2 O-03 快照、冲突与另存协议

桥参数（所有受影响原地端点可选）：`"expectedSha256":"<64 hex 小写/大写归一>"`；成功响应新增 `"sourceSha256":"<写后 stamp digest>"`；错误示例见 §2。参数校验：非 64 hex → `{"ok":false,"code":"invalid-source-sha256","error":"expectedSha256 must be 64 hex characters"}`（不读写文件）；空串等价未提供或直接拒绝，规划取**拒绝非法格式**。
编辑器快照文件命名：`FileManager.default.temporaryDirectory/desire-office-snapshot-<UUID>.<ext>`，0600；由 `OfficeSourceSnapshot` 持有并在 sheet dismiss/取消/重新加载后 `defer` 删除；崩溃遗留由临时目录系统清理（不进入用户下载/文档目录）。冲突判定若为 `size/modified` 变化但 digest 相同：视为内容未变，允许保存并刷新 stamp（界面不弹冲突）；digest 变化必冲突。`expectedSha256` 与当前 digest 不同时返回 `currentSha256/currentSize/currentModifiedMillis`（允许调用方核心信息；不返回文本内容）。

### 10.3 O-04 验证与复核协议

`POST /pdf/redact` 新响应（成功）：
```json
{"ok":true,"pages":3,
 "verification":{"status":"verified","sourcePages":3,"outputPages":3,
  "redactedPages":[1],"checkedRects":2,"textRemovedPages":[1],"issues":[]}}
```
失败（内部验证问题）：
```json
{"ok":false,"code":"redaction-unverified","error":"Redaction verification failed: redacted page still has extractable text",
 "verification":{"status":"failed","sourcePages":3,"outputPages":3,
  "redactedPages":[1],"checkedRects":2,"textRemovedPages":[],
  "issues":[{"code":"redacted-text-extractable","page":1}]}}
```
并确认输出路径已被删除。只读复核 `POST /pdf/redaction/verify`：`{"source":"/tmp/a.pdf","output":"/tmp/a-redacted.pdf","redactedPages":[1],"rectsByPage":{"1":[[x,y,w,h]]}}`（`redactedPages/rectsByPage` 可省：只做页数/边界/文本检查；提供 rects 才做暗覆盖检查）→ `{"ok":true,"verification":{…}}`；源/输出不可读返回 `{"ok":false,"error":"…"}`，不修改文件。`POST /panel/snapshot?name=pdfredactionreport` 渲染成功/失败 fixture 需由 `?state=failed` 或 fixture 名 `pdfredactionreportfailed` 区分（规划取 `pdfredactionreport` + 可选 `state=ok|failed`）。

### 10.4 I-02 报告字段与 UI/工具映射

报告 Sheet 从 `ImageEditorSession.lastExportReport` 读取并用本地化构建文案；桥/Agent 工具从 `exportReport` 读取（字段见 §4）。`notices` 的排序固定；`hasLoss = notices.contains { $0.count > 0 }`；无通知时 `notices: []`、`hasLoss: false`。UI 的 `ImageEditorSession.export` 返回 Bool 保持不变（调用方兼容）；报告在导出成功后的同一主 actor 赋值；导出失败清空 `lastExportReport` 避免显示上一次结果。快照 `imageexportreport` 的 fixture 报告固定为 16→8 bit + 1 skipped + 1 group-flattened + 1 vector-mask-flattened；PLY 本地化键覆盖每条 notice code 的标题（三语），未知 code 回退通用「Export adjusted」不显示原始 warning 文本。

### 10.5 B-03 作用域 JSON 与全矩阵

`GET /privacy/scope` 响应：
```json
{"ok":true,"version":1,
 "controls":["cookiePolicy","webRTCBlock","trackingProtection","httpsUpgrade","clearData"],
 "targets":["browserTab","incognitoTab","guestWindow","containerTab","webApp","extensionHost","offscreenHelper"],
 "rows":[{"control":"webRTCBlock","target":"webApp","timing":"newPages","note":"webapp-new-window"},
         {"control":"webRTCBlock","target":"extensionHost","timing":"notApplied","note":"extension-host-isolated"}],
 "limitations":["third-party-cookies-webkit-default","webrtc-js-level-not-network-kill-switch"]}
```
完整矩阵（`timing` 值）：

| Control | browserTab | incognitoTab | guestWindow | containerTab | webApp | extensionHost | offscreenHelper |
|---|---|---|---|---|---|---|---|
| cookiePolicy | currentAndNew（已注册标签即时 + 新标签） | currentAndNew | currentAndNew | currentAndNew | newPages（注册后已开窗口可即时；补接线后实现 currentAndNew） | notApplied | notApplied |
| webRTCBlock | newPages（新建/重载注入脚本） | newPages | newPages | newPages | newPages | notApplied | notApplied |
| trackingProtection | newPages（规则应用/刷新；既有规则页按现有行为） | newPages | newPages | newPages | newPages | notApplied | notApplied |
| httpsUpgrade | newPages（导航，新/旧页按现有升级逻辑） | newPages | newPages | newPages | notApplied（WebApp 当前无 HTTPS 升级接线） | notApplied | notApplied |
| clearData | currentAndNew（默认/档案/容器库） | currentAndNew（nonPersistent 随窗口关闭清理） | currentAndNew（临时库） | currentAndNew | currentAndNew（隔离库，卸载清理） | notApplied（扩展资源/存储独立） | notApplied（临时/非持久） |

说明：实际值以代码复核与 `privacy-scope` 断言为准；WebApp 的 cookiePolicy 若实现 `registerWebView` 则 `currentAndNew`，否则如实写 `newPages`，规划默认实现 `currentAndNew`。`note` 稳定码用于三语映射；`limitations` 固定两项。

## 11. 文件地图与实现草案（预计改动）

| 项 | 新增文件 | 修改文件（主要） | 测试/文档 |
|---|---|---|---|
| V-02 | `Features/VideoPro/VideoPreviewLifecycleCore.swift`、`Features/VideoPro/VideoPreviewStatusBadge.swift` | `VideoEditorStore.swift`、`MultiTrackEditorView.swift`、`AutomationServer.swift`（state/hold）、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/video-preview-lifecycle-e2e.py`、`docs/BRIDGE.md`、`docs/MODULE-VIDEOPRO.md`、`AGENT-HISTORY.md` |
| O-03 | `Features/Office/OfficeSourceVersionCore.swift`、`Features/Office/OfficeSourceVersionIO.swift`、`Features/Office/OfficeSourceConflictSheet.swift` | `DocxTextPatcher.swift`、`PptxTextPatcher.swift`、`PPTXCommentPatcher.swift`、`DocxParagraphEditorView.swift`、`DocxRevisionPanel.swift`、`PresentationTextEditorSheet.swift`、`PPTXCommentSheet.swift`、`PPTXCropSheet.swift`、`PresentationViewerView.swift`、`AutomationServer.swift`/`AutomationServer+Office.swift`、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/office-source-conflict-e2e.py`、`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`、`AGENT-HISTORY.md` |
| O-04 | `Features/Browsing/PDFRedactionVerifyCore.swift`、`Features/Browsing/PDFRedactionVerifier.swift`、`Features/Browsing/PDFRedactionReportSheet.swift` | `PDFSecurity.swift`、`PDFViewerView+Security.swift`、`PDFViewerView.swift`、`AutomationServer.swift`、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/pdf-redaction-verify-e2e.py`、`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`、`AGENT-HISTORY.md` |
| I-02 | `Features/ImagePro/ImageExportIntegrityCore.swift`、`Features/ImagePro/ImageExportReportSheet.swift` | `PSDWriter.swift`、`OpenRasterIO.swift`、`ImageEditorSession.swift`、`ImageEditorCommands.swift`、`ImageEditorView.swift`、`AutomationServer.swift`（fixture）、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/image-export-integrity-e2e.py`、`docs/BRIDGE.md`、`docs/MODULE-IMAGEPRO.md`、`AGENT-HISTORY.md` |
| B-03 | `Features/PrivacyMode/PrivacyScopeCore.swift`、`Features/PrivacyMode/PrivacyScopeSheet.swift` | `PrivacyModeStore.swift`（如需 register 入口）、`WebAppWindowView.swift`、`Settings/PrivacySettingsSection.swift`、`AutomationServer.swift`（`/privacy/scope` + fixture）、`Localizable.xcstrings` | `tests/main.swift`、`tests/run.sh`、`tests/targeted.json`、`tests/privacy-scope-e2e.py`、`docs/BRIDGE.md`、`docs/ARCHITECTURE.md`（作用域）、`AGENT-HISTORY.md` |

**实现约束**：新 Core 全部 Foundation-only（`import Foundation`，无 SwiftUI/WebKit/AppKit）并加入 `tests/run.sh` 的 SOURCES；Store/IO 逻辑不写进 View；View 只做渲染；新桥端点/参数/响应字段同步 `ep()` 与 `tests/check-routes.py`；`JSONSerialization` 标量 `.fragmentsAllowed`；新 UI 文案三语齐全（en 键 + zh-Hans + zh-Hant）；AX id 命名遵循现有 `feature.area.control` 风格；每个快照 fixture 在 AutomationServer `panelSnapshot` 中可离屏渲染且不依赖前台/录屏权限。**构建节奏**：每项先用 `bash tests/run.sh`（含 swiftc harness 与静态闸门）验证 Core/文档/本地化，再做一次集中 Debug 构建后跑定向 E2E；不要每改一小处就 xcodebuild，不与双架构 Release/`clean` 并发；发版前才由闸门做 Release/双架构构建。

## 12. 风险登记与回退矩阵

| 风险 | 概率/影响 | 触发/检测 | 缓解 | 回退 |
|---|---|---|---|---|
| V-02 预览提交仍偶发旧结果 | 中/高 | 门闩 E2E 计数不符/快速编辑后诊断 `appliedTicket != latestTicket` | 所有 await 后统一走 `commitAllowed`；最终同步 apply；`previewRevision` 双重保护 | 保留 await 后检查+诊断，必要时移除门闩（默认关闭） |
| V-02 AVPlayer seek/replace 引起黑帧/播放头跳 | 低/中 | 回归 `video-pro`/帧导出/播放头断言 | 最终 apply 同步、seek 仅针对已应用 ticket；保持原有 `endNowPlaying` 顺序 | 回退到只加取消检查与诊断，不改提交结构（但保留最小 stale 修复） |
| O-03 临时快照磁盘/后台哈希延迟 | 中/低 | 打开编辑器的延迟、临时文件残留 | 流式分块哈希、临时目录 cleanup/ dismiss；`stamp` 异步不阻塞主线程；性能预算实测 | 若不满足性能预算，编辑器打开先读内容后异步定 stamp；保存时再校验一次（缩小保护窗口并记录） |
| O-03 两闸门间仍存微竞态 | 低/高 | 外部在同毫秒替换；测试难复现 | 生成临时包后+替换前两度比较；备份摘要校验；无法原子 CAS 在文档说明 | 接受极小窗口（平台限制），失败时源/旧`.bak` 不变；不牺牲数据完整性换便利 |
| O-03 旧调用/旧 UI 兼容 | 中/中 | 既有 docx/pptx 回归失败 | `expected=nil` 保持旧行为；新 UI 用快照+新重载；桥只加可选参数 | 单项回退桥参数/编辑器接线，保留核心/IO |
| O-04 PDFKit 文本抽取/渲染差异 | 中/高 | 夹具不同 PDF 文本长度差异/暗度阈值临界 | 归一化文本；固定 144 DPI/阈值；先测多夹具再定阈值；跨样本失败则降级为文本/页数/边界强校验+像素 warning | 仅保留强校验并记录未验证像素项，不把未验证结果宣称 verified |
| O-04 输出删除误伤 | 低/高 | 输出路径等于源/用户已有文件 | 复用 `securityRefusal`（同源拒绝/已存在拒绝）；仅删除本次新建路径；失败检查 `fileExists` | 修复前停止验证失败删除，只报告失败且不覆盖 |
| I-02 Notice 映射漏项/漂移 | 中/中 | 新 warning 文本未映射导致报告少项 | 在产生 warning 的 IO 位置同步产生结构化 code；未映射 warning 记 `layer-skipped`/`unknown-warning` 并保留计数 | 回退报告展示仍保留旧字段/警告计数，不改变导出 |
| I-02 报告 Sheet 干扰普通导出 | 低/低 | 正常文档每次导出弹窗 | 仅 `hasLoss` 弹 Sheet；无损失保持 flash | 改为仅状态条/详情按钮（不阻塞导出） |
| B-03 WebApp 补接线回归（登录/脚本/权限） | 中/中 | `webapp-window`/`webapp-notifications` 失败或 WebApp 登录态受影响 | 先加 `privacy-scope` 验证；仅新增 apply/register，不改其它 WebApp 逻辑；回归后保留 | 回退 WebApp 接线，仅保留只读矩阵并把 WebApp 标 `notApplied` |
| 本机 16GB 构建/内存压力 | 中/中 | 构建并发/长时间编译换页/强制退出 | 开发期 harness 先行、集中 Debug、不并发构建；发版期单独跑 release-local | 失败先看日志，按 `--from` 续跑，不整链重跑 |
| 文档/本地化漂移 | 中/低 | `tests/run.sh` 本地化/路由/约定失败 | 新键立即补三语，桥字段同步 `ep()`/BRIDGE，收口跑 harness | 修文档/键后补提交；不回滚代码功能 |

## 13. 候补池与此后方向

**本版不取（记录原因）**：
- V-01 预览/导出像素对照：属于相关新增能力的随交证据，不作为独立版本项；V-04 导出失败分类/局部重试：导出管线已有 JobStore/失败记录，后续按真实失败样本另立；HDR/嵌套序列测试门槛未满足，保持暂缓。
- I-03 对象重编辑：`setCrop` 非破坏路径已核对，破坏式 `flattenCrop` 的对象保持性需独立最小工程矩阵，不与 I-02 报告 UI 同批；I-05 批处理失败补跑属自动化主题后续。
- O-05 兼容矩阵维护：随改动更新 `OFFICE-SUPPORT.md` 即可，不单独立项；O-06 Markdown/白板产物保持与 O-07 50k/公式引擎/自由白板继续候补/暂缓；O-03/O-04 已覆盖本版办公重点。
- B-01 会话恢复激活状态、B-05 同步失败说明：动浏览器/同步运行路径，容量与本版主题不符；B-04 已交付。
- W-03 运行关联、W-06 批处理仅补失败项、F-03/F-04、A-02/A-03：按候补池阶段 C（自动化闭环与上下文连续）在 v0.9.33 候选讨论，先复核源码再取项；本版不占主题容量。

**后续版本候选表（不预占版本号）**：见 [ROADMAP-BACKLOG.md](ROADMAP-BACKLOG.md) 的 0.9.32+ 条目；本版实施完成后把 V-02/O-03/O-04/I-02/B-03 状态更新为已落地待发版，并在各分析报告末尾追加后续结论链接，不改写原文。

## 14. 实施前检查清单与决策记录

**实施前必须确认（第 0 天）**：
1. 工作区干净、位于 `main` 最新发版后基线；创建 `feat/v0.9.32`；不在未提交/发版中分支上并行开发。
2. 复核本稿引用的 `file:line` 未因 v0.9.31 发版/收口漂移；特别是 `VideoEditorStore.rebuildPreview` 的 await 后提交点、DOCX/PPTX UI 保存入口、PDF 涂黑入口、PSD/ORA result 结构、WebApp 配置漏调 `PrivacyModeSettingsStore`。
3. 先写五个 Core 的真值表并让 `tests/run.sh` 的 harness 绿，再改 Store/IO；每个夹具最小化并放临时目录/封闭实例。
4. 确认调试实例清理规则/不触碰 `/Applications/Desire.app`/不改用户偏好/不重开沙箱/不新增同步域。
5. 明确每项定向绿灯数字与回归清单；不并发 xcodebuild/Release；发版须等用户明确说「发」。

**决策记录（建议默认，待用户确认）**：
| # | 问题 | 选项 | 建议默认 | 影响 |
|---|---|---|---|---|
| D1 | 版本号/分支 | 0.9.32 / 其他 | `0.9.32` + `feat/v0.9.32` | 版本规划文档/发版号 |
| D2 | O-03 覆盖哪些原地入口 | 只文字/文字+表格+批注+修订+裁剪全部 | 全部原地 UI/桥入口（不含新建文件导出） | 保护面与实现量；漏掉的入口在文档明确 |
| D3 | O-03 冲突时是否允许 Overwrite | 不允许/二次确认覆盖 | 不允许，只 Reload / Save Copy / Cancel | 安全边界；如需覆盖后续独立设计 |
| D4 | O-04 自动验证失败处理 | 删除输出/留 `.unverified` 文件 | 删除本次新输出，源不动 | 不留未验证敏感副本；失败码可诊断 |
| D5 | O-04 像素校验失败是否阻断 | 阻断/降为 warning | 阻断并报 `redaction-rect-not-dark`/相关码；若阈值验证不稳定按 G-P 降级并记录 | 安全宣称与验证稳定性 |
| D6 | I-02 报告弹出条件 | 每次/仅 hasLoss | 仅 `hasLoss` 弹 Sheet，否则短提示 | 打扰度；所有桥字段始终返回 |
| D7 | B-03 WebApp 是否补 WebRTC/Cookie 应用 | 仅说明/说明+补接线/连扩展也应用 | 说明+补 WebApp；扩展/离屏明确 notApplied | 用户预期与兼容性；矩阵与实现同源 |
| D8 | V-02 DEBUG 门闩 | 不加/加仅自动化 | 加 `POST /video/preview/hold`（仅 DEBUG/automation，超时自动释放） | 确定性 E2E；不进工具/用户路径 |

**DoR（进入实施）**：决策 D1–D8 经用户确认或用户说「按默认开始」；基线干净；规划稿状态/backlog 同步更新；五项均纳入 `tests/targeted.json` 目标名（实施后登记）；无阻塞性开放问题。

**DoD（完成）见 §9**：五项各自提交（一 commit/项）；harness 全过；每项定向 ≥12；相关回归通过；Debug 构建通过；文档/三语/AX/快照/规划 §10.1 实际记录/分析报告追加链接完成；未发版（等用户说「发」）。

## 16. 实际记录

### 16.1 实施记录（2026-12-17）

**状态**：五项全部落地并各自提交在 `feat/v0.9.32`；实施完成待发版（未运行发版闸门、未签名/打包/未发版）。基线：`main` `4984cf97`（v0.9.32 规划提交）；开发分支本地提交未推送。

| 条目 | 提交 | 定向验收 | 实际结果与五维证据（声明/配置 → 执行接线 → 用户可见结果 → 持久化/重开 → 异常恢复） |
|---|---|---|---|
| V-02 VideoPro 预览取消生命周期（P0 旗舰） | `ed0a7835` | `video-preview-lifecycle` | **16/16**。`VideoPreviewLifecycleCore` 票据/取消/取代/旧快照/释放计数与 `isConsistent` 守恒；`VideoEditorStore.rebuildPreview` 捕获 snapshot/revision、每 await 后走本代次校验、最终同一主 actor 同步 `applyPreview`（无 await 写入诊断/替换 item/seek），`lastPreviewSources` 仅应用时更新，deinit 取消并释放票据；`isPreviewBuilding` 驱动 `VideoPreviewStatusBadge`（AX `video.preview.updating`）；`/video/state`、`/content/state?`（`/videopro/diag`）增 `previewLifecycle`；DEBUG 自动化 `POST /video/preview/hold` 门闩（10s 超时）与 `videopreviewbusy` 快照；E2E 挂起 build/naturalSize 旧任务后被新编辑/新工程取代、快速 25 次编辑/代理清理/新建工程均只应用最新票据且旧结果不覆盖；回归 `video-audio-fx` 23/23、`video-lut-export` 17/17、`video-mix-snapshots` 22/22。 |
| O-03 DOCX/PPTX 源文件版本冲突保护（P0） | `559236af` | `office-source-conflict` | **17/17**。`OfficeSourceVersionCore`（Stamp size/modifiedMillis/sha256、同摘要刷新 stamp、摘要变化 `size/modified/digest` 原因、64 hex 归一化）；`OfficeSourceVersionIO` 流式 1MB 分块 SHA-256、`precheck` 错误 JSON、成功 `sourceSha256`；`OfficeSourceSnapshot` 打开时临时副本 + 校验；`DocxParagraphEditorView`/`PresentationTextEditorSheet`/`PPTXCommentSheet` 接入 `OfficeSourceConflictSheet`（Reload from Disk / Save Copy… / Cancel，AX ids）；桥 `/documents/docx/edit|paragraph-ops|table/edit|format|revisions|comment*`、`/presentation/tables/edit`、`/documents/pptx/comments|crop-image` 接受可选 `expectedSha256`；错误码 `invalid-source-sha256`/`source-changed`/`source-missing`/`source-unreadable`，冲突时源与旧 `.bak` 逐字节不变；同 size/同 mtime 摘要冲突、大小写摘要归一、冲突另存基于打开快照、离屏快照 `officeconflict`；回归 `docx-edit`、`docx-comment`、`docx-paragraph-ops`、`pptx-edit` 27/27、`pptx-comments` 14/14 通过。 |
| O-04 PDF 涂黑结果自动验证（P1） | `97f9a099` | `pdf-redaction-verify` | **16/16**。`PDFRedactionVerifyCore`（问题码枚举、阈值 0.98/0.18、页数/边界/文本/批注/问题排序/报告编码）；`PDFRedactionVerifier` 独立 PDFKit 回读 + 144 DPI 采样（旋转映射与 2MP 封顶）；修正 `PDFSecurity.rebuildRasterized` 栅格页以原页点数缩放（旧代码把 2x 像素尺寸当页面点数）并填白底；`/pdf/redact` 成功/失败返回 `verification` 并在验证失败删除本次输出、源不动；新增只读 `POST /pdf/redaction/verify`；`PDFRedactionReportSheet`（成功/失败、AX ids）接入 `PDFViewerView`；`pdfredactionreport`/`pdfredactionreportfailed` 快照；独立 PDFKit 回读验证页数/边界/文字清空/未涂页保持；回归 `pdf-security` 15/15、`pdf-form-flatten` 19/19、`pdf-export-pages` 5/5。 |
| I-02 PSD/OpenRaster 导出降级摘要（P1） | `06441be6` | `image-export-integrity` | **16/16**。`ImageExportIntegrityCore`（8 个 NoticeCode、固定顺序、聚合/过滤、PSD/ORA 工厂、`hasLoss`、桥 JSON）；`PSDWriter.Result` 与 `OpenRasterIO.ExportResult` 增 `notices`（ORA 在产生 warning 的 IO 位置同步记录 code，保留旧 `warnings`）；`ImageEditorSession.lastExportReport` + 仅 `hasLoss` 展示的 `ImageExportReportSheet`（AX ids、不显示图层名/路径）；`/image/edit action=export` 对 PSD/ORA 统一返回 `exportReport` 并保留旧字段；`imageexportreport` 快照；回归 `image-ora` 21/21、`psd-16bit` 11/11、`image-vector-mask` 11/11、`image-crop` 14/14 通过。 |
| B-03 隐私控件作用域矩阵与 WebApp 接线（P1 小项） | `9b5e6fee` | `privacy-scope` | **18/18**。`PrivacyScopeCore` 5 控件 × 7 目标 35 行（timing/note/limitations 固定枚举）；`GET /privacy/scope` 与 Settings `PrivacyScopeSheet` 同源；`WebAppWindowView` 调用 `PrivacyModeStore.shared.applyPrivacySettingsStore(to:)` + `registerWebView`，WebApp 应用窗获得 Cookie 策略（含注册窗口即时变更）与 WebRTC JS 限制（新窗口生效）；扩展宿主/离屏助手明确 `notApplied` 与隔离 note；`PrivacySettingsSection` 新增「Where These Settings Apply…」入口（AX `privacy.scope.open`）与 `privacyscope` 快照；E2E 覆盖普通/无痕新标签 WebRTC 拦截与关闭恢复、WebApp 拦截/Cookie never→默认重载/新窗口恢复；回归 `cookie-policy` 17/17、`webapp-window` 27/27、`extension-options` 13/13 通过。 |

- **纯逻辑 harness / 静态闸门**：`bash tests/run.sh` 通过——**8044 项 0 失败**；本地化覆盖 **8355 键**三语齐全，What's New **38 条**最新 0.9.32，约定巡检 1575 文件零违规，桥路由文档检查通过。
- **定向**：五项均经 `bash tests/run-targeted.sh` 在全新封闭实例通过（`video-preview-lifecycle` 16/16、`office-source-conflict` 17/17、`pdf-redaction-verify` 16/16、`image-export-integrity` 16/16、`privacy-scope` 18/18）。
- **相关回归**：`video-audio-fx` 23/23、`video-lut-export` 17/17、`video-mix-snapshots` 22/22；`docx-edit`/`docx-comment`/`docx-paragraph-ops`/`pptx-edit`/`pptx-comments` 全过；`pdf-security` 15/15、`pdf-form-flatten` 19/19、`pdf-export-pages` 5/5；`image-ora`/`psd-16bit`/`image-vector-mask`/`image-crop` 全过；`cookie-policy` 17/17、`webapp-window` 27/27、`extension-options` 13/13 全过（`extension-options` 需独立封闭实例，不与 `webapp-window` 的退出流程连跑）。
- **构建**：改动后 Debug 增量构建多次通过且无 warning/error（最终收口再次构建）；未运行 Release/clean 双架构构建，发版前由闸门执行。
- **已知降级/边界（本版不宣称）**：
  - O-03 UI 冲突 Sheet 已接入 DOCX 段落/表格编辑器、PPTX 文字编辑器与 PPTX 批注 Sheet；`DocxRevisionPanel`/`PPTXCropSheet` 等其余原地即时动作仍走既有 patcher（桥端点可选 `expectedSha256` 已守护，但 UI 未挂快照冲突 Sheet）——记为范围偏差，后续按需补齐。
  - O-04 不宣称 PDF 文档级元数据/附件/书签/未知对象已清除；像素验证只在有矩形区域时执行，旋转页映射已实现但自动夹具未覆盖全部角度；验证失败删除本次新建输出，不覆盖已有文件。
  - I-02 只覆盖 PSD/ORA **导出**降级摘要；PSD/ORA **导入**警告仍是既有计数提示，未扩为导入报告；不改变任何导出像素/压缩/备份算法。
  - B-03 WebRTC JS 脚本在配置创建时注入，关闭设置后既有页面/窗口需**新开标签或应用窗**才恢复（重载不撤旧脚本）；扩展宿主/离屏助手明确未应用，不宣称网络层 WebRTC 阻断。
  - V-02 不承诺 AVFoundation 合成计算可中断，只保证旧结果不应用；DEBUG `/video/preview/hold` 仅自动化/DEBUG 生效、10s 自动释放，不进 Agent 工具。
  - 本版无 Rust 改动、无新同步域、无新 Agent 工具名；不触碰安装版、不重开 App Sandbox。

### 16.2 发版记录（2026-12-17）

- 用户明确说「发」。`feat/v0.9.32` 快进合入 `main`（`fa67859f`），`scripts/release-gates.sh 0.9.32` 在 `main` 运行并提交闸门回执 `da03b030`：Release 增量构建零警告、发版冒烟 **48/48** 通过（harness/190/agentEval/perf 默认 skipped）。
- `scripts/release.sh 0.9.32` 从 `main` 创建并推送 `release/v0.9.32`，冻结提交 **`7483fe63080d8daa89ae9a7b2844963eabaae403`**（版本 0.9.32 / 构建号 **673**，CHANGELOG 冻结、website zh/en/llms/sitemap 同步）；脚本内 `tests/run.sh` **8044/0**（本地化 8355 键三语齐全、What's New 38 条最新 0.9.32、约定巡检 1575 文件零违规、桥路由检查通过）、`check-rust.sh`（fmt/clippy/test）全过、What's New/回执校验通过。
- `scripts/release-local.sh 0.9.32` 本机双架构构建、稳定签名、打包、上传与回验完成（无 Rosetta 跳过 x86_64 sidecar 执行握手，架构与签名仍校验；差量包未构建（可选））：
  - arm64 `Desire-v0.9.32-macos-arm64.zip`：**71,111,837 B**，SHA-256 `80d338224d553d92662122c4244c59496d548d0f3ee86f01b5ef36aada50e21b`
  - x86_64 `Desire-v0.9.32-macos-x86_64.zip`：**74,464,865 B**，SHA-256 `b679fa271de1ea0a96f947475dd99205ad9a873a14e49a5a5baf6bb94f1ca294`
  - `SHASUMS256.txt`：195 B，SHA-256 `bf583f0d27044398344072882359847eeeaf6dddf09e927b930582c3c8ac749a`；`rollout.json`：35 B，SHA-256 `c4856895c5d8aeb1cc2025d73f5768971b882a13eac9f2d53eca5a0b5cc3a795`
  - 远端资产 digest 与本地校验一致（`gh release view v0.9.32` 核对）；解包后两架构版本 0.9.32/构建 673、架构 arm64/x86_64、stable identity `Desire Local Signing`（root `f72cd37e8b5bb96dc091c88b96346603bdcaae52`）签名验证通过；tag `v0.9.32` → `7483fe63`，Release 页 https://github.com/browser-rs/Desire/releases/tag/v0.9.32 。
- 发版后 `release/v0.9.32` 已 ff 合回 `main` 并推送（`origin/main` = `7483fe63`），本地/远端 tag 已核对；后续 docs 回填提交不改 tag 指向。回填更新本稿、`docs/AGENT-HISTORY.md`、`docs/ROADMAP.md`、`docs/ROADMAP-BACKLOG.md`、记忆状态。
