# v0.8.94 规划稿（2026-12-05）—— 更得省 · 留得住 · 用得上

> 主题：前两版把跨设备与大负载的通道打通了（v0.8.92 / v0.8.93）。这版做三件事：
> **更新链路**（每次更新少下 80%、更新包验代码签名、Intel 能装）作为主线；
> 两处"用久了会掉"的数据（白板图片过期、墓碑清理漏了两域）补齐；再把
> v0.8.93 决策稿里的 Web Inspector 入口与欠的测试基建收掉。
>
> 依据均为 2026-12-05 代码 / 实测（带位置）；**不重复规划已交付项**（见文末）。

## 待用户审定

> 用户审定后开工：`本版做` = 下面 1–9 全做（件 7 需要你配合一次，见「需要你点头」）；
> 也可以点名子集。每件独立验证、独立提交，只提交不推送。

---

## 1. 更新包验签与版本判定（P0 · 安全 / 修真实缺陷）

**现状依据**

- 自更新只校验 zip 的 SHA256（`App/UpdateChecker.swift:144-146`），而 `SHASUMS256.txt`
  与 zip **同处一个 Release**（`:108-121`）——同一个信任来源，校验的是"下载没坏"，
  不是"是我们发的"。解包后直接替换（`:148-162`），**不看代码签名**。
- 发布包是自签的 `Desire Local Signing`（无 Team，`spctl -a` 判 rejected），但指定要求
  跨版本稳定：v0.8.92 与 v0.8.93 都是 `identifier "me.siwi.Desire" and certificate
  root = H"f72c…"`（实测 `codesign -d -r-`）——"新包必须满足**正在运行的这个 app**
  的指定要求"在本项目可行。
- 版本判定用"标签见过没有"而不是"比装的新不新"（`:257-269`）。后果两条：
  ① 全新安装最新版的用户，设置页显示"vX is available"并可点"安装更新"重装同版
    （`Views/Components/UpdateViews.swift:115-119` 只看 `.available`）；
  ② 比线上新的开发构建会被提示"降级"。
- `:16-17` 的注释"CFBundleShortVersionString 从未跟过发布标签"已过时：
  `release.sh` 会写 `MARKETING_VERSION`（现 0.8.93 / 构建 633），标签 = `v` + 它。

**增量**

- 解包（或差量重组）后、替换前：`/usr/bin/codesign --verify --deep --strict
  -R="<运行中 app 的指定要求>"`，不通过即拒绝（`UpdateError.signature`），fault 日志。
  运行中的包是 ad-hoc 签名（本机开发构建）时只做完整性校验并注明"无身份绑定"。
- 用"标签版本 > 已装版本"判定有无更新；同版与更旧一律算"已是最新"。
- **新建 `tests/update-e2e.py`**（现在没有任何更新链路的自动化：`tests/` 里没有
  update 用例，`update.apiURL` / `update.allowAnyPath` 两个钩子无人使用）：本机假
  feed 服务 + 隔离副本（绝不动 `/Applications`）。

**验收**：E2E 六条——同版不提示、旧版不提示降级、正常包可装、改一个字节的 zip
被拒、解包后动过一个资源（签名失效）的包被拒、验签失败时原 app 完好；纯逻辑
（版本比较）进 harness。

## 2. 差量更新（P0 · 旗舰）

**现状依据（实测，非估算）**

- v0.8.93 的 arm64 包 56.7MB；解包 67 个文件、142MB。
- v0.8.92 → v0.8.93 逐文件比对：**61 个完全相同（40.4MB），只有 6 个不同**，其中
  主二进制 97.16MB，其余 5 个合计不到 20KB（`Info.plist`、`CodeResources`、
  `Metadata.appintents`、两个 mlmodelc 元数据）。
- 主二进制的差量补丁（本机 `zstd --patch-from` 口径）：12 档 14.2MB、19 档 8.6MB，
  回放与 v0.8.93 的二进制逐字节一致。即**每次更新从 57MB 降到约 9–14MB**。
- 客户端侧系统自带 `/usr/bin/bspatch`（本机 darwin 27 实测在）；产补丁的 `bsdiff`
  本机没有，CI 的 ubuntu runner 可 `apt` 安装。

**增量**

- **CI（publish 作业）**：下载上一版 zip，与新 zip 逐文件比对，产出
  `Desire-v<旧>-to-v<新>-macos-<arch>.delta.zip`：`manifest.json`（每个文件：
  路径 / 权限 / 相同·打补丁·新增·删除 / 新文件 SHA256）+ 补丁 + 新增文件原文；
  进 `SHASUMS256.txt`。**作业内自检**：用 bspatch 回放，逐文件 SHA 对不上就让
  作业失败。差量是**可选资产**——生成失败时发布照常，客户端自然回退全量。
- **客户端**：已装版本能对上差量资产名就走差量——未变文件从已装包克隆（APFS
  写时复制，不占空间也不走网络）→ `bspatch` → 逐文件 SHA256 → 件 1 的验签 →
  替换。任何一步失败回退全量 zip。
- 补丁产物与全量包**逐字节相同**，所以原签名原样有效，客户端不需要、也不做重签
  （重签会换掉身份，TCC 授权与钥匙串访问名单都会丢——v0.8.92 的 AGENTS 条目记过
  这个坑）。

**验收**：CI 自检通过且 Release 上出现差量资产；E2E——差量装完的包与全量包
逐文件一致、缺差量资产时回退全量、补丁被篡改时回退并留日志、Intel 架构选对资产；
实报两个版本的差量大小。

## 3. 更新入口与收尾（P1）

**现状依据**

- 资产过滤写死 `macos-arm64`（`UpdateChecker.swift:101-106`）：Intel 包每版都发，
  应用内却报"Release has no macOS zip asset"。
- `UpdateBannerView`（`UpdateViews.swift:5-97`）从定义至今**没有任何调用点**（全仓
  只有声明）；入口只剩一条系统通知（首次安装被压掉，`:264-268`）和设置页一行。
- 进度只有 0.95 / 1.0 两个刻度（`:142`、`:158`），不显示大小。
- 临时目录 `desire-update-<UUID>`（`:128-131`）装完不删：本机 12-01 那次应用内更新
  留下的 53MB `update.zip` 至今还在。

**增量**：按运行架构选资产（arm64 / x86_64）；接上横幅（"新版本 vX · 9MB ·
安装 / 查看 / 关闭"，可关）；按字节报进度并显示大小；安装结束清理临时目录。

**验收**：并入 `update-e2e.py`（架构选择进 harness；横幅走 `/panel/snapshot`）。

## 4. 白板图片留得住（P1 · v0.8.93 件 2 的两处漏洞）

**现状依据**

- blob 引用缓存是**纯内存**的（`Features/Sync/SyncStore.swift:2673`，注释写"重启后
  按需重传"）：每次启动后的第一轮同步把**所有**白板图片重传一遍（`:2680-2705`），
  每图 ≤2MB、每板 ≤4 张。服务端配额每账号 1GB、blob 留 7 天
  （`crates/api/src/configs/mod.rs:99`、`:102`）——图多的账号反复启停会白白挤占
  配额，失败时日志只有一行 warning。
- blob 7 天过期（`remote_blob_service.rs:96` 的 `expires_at > now`）。浏览器经常
  连开几周：过期后新加入的设备拿到 404，`fillWhiteboardImages` 只记"下轮再试"
  （`:2724-2728`）——而那一轮永远不会成功，直到拥有原图的那台 Mac 重启。

**增量**

- 引用落盘（sha256 → blob id / 大小 / 上传时间，上限 200 条），重启不再重传。
- 到期前**续命**：上传超过 3.5 天的引用，服务端加 `POST /remote/blobs/{id}/renew`
  （同账号鉴权，只延长未过期的 blob 的 `expires_at`）。
- 续命遇 404（拥有端离线超过 7 天）：由持有原图的设备重传，并把该板的更新时间
  推进一次，让别的设备拿到新引用；补图仍然不推进更新时间（不制造来回推）。

**验收**：`whiteboard-image-e2e.py` 加节——A 重启后不新增 blob 行；把 blob 改成
已过期 → A 续命失败后重传、B 收到新引用且图片字节一致；未过期时续命后
`expires_at` 变长且不新增行。服务端冒烟加三条（续命 / 过期 404 / 别人的 blob 404）。

## 5. 墓碑清理收尾（P2 · v0.8.93 件 3 的欠账）

**现状依据**

- v0.8.93 接了 13 处，**漏了两域**：电子书签（`Features/Ebooks/EbookSyncStore.swift:20`
  直接 load）与推广位（`Features/Promotion/PromotionStore.swift:30`、`:743`、`:750`）。
- 规划稿要求"`/sync/status` 与 `/diag/health` 报每域删除记录数与被裁剪数"：桥的
  状态接口只列 5 个旧域，被裁剪数（`droppedCount`）全仓无人消费；15 域的
  `pendingTombstoneCounts`（`SyncStore.swift:1427`）只有设置页在用。
- 规划稿风险段的"设置页同步类目说明里一句"没写：`SyncRetention.swift:12` 的注释
  说已写进设置页，实际设置页只有裸计数（`SyncSettingsSection.swift:459`、`:667`）。

**增量**：两域接入 `SyncRetention.prune`；桥的同步状态报全 15 域的待删数与累计
被裁剪数；设置页同步说明加一句（90 天 / 每域 2000 条的口径与那个极小的复活窗口）；
改正那条不实注释。

**验收**：harness 不变（纯函数没动）；封闭实例 `/sync/status` 字段齐全；
两域造 2001 条删除后重启计数 ≤2000。

## 6. Web Inspector 入口（P2 · DEVTOOLS2 决策稿 §4 的落地切片）

**现状依据**：决策稿 `docs/DEVTOOLS2-DECISION.md` 选了 A + C、写明"下一版再排"；
全仓 `isInspectable` 零命中；C 路线里的"导出 HAR"其实已有
（`Features/DevTools/DevToolsPanel.swift:1499`），所以本件只做 A。

**增量**：Debug 与 `--automation` 下 `isInspectable = true`，Release 默认关、
设置 → 开发里可手动打开（持久化）；"开发"菜单与右键菜单加"用 Web Inspector
检查此页"，附一句"由 Safari 提供，需打开 Safari 的开发菜单"；`/diag/health`
报当前是否可检查。

**验收**：封闭实例上 `/diag/health` 的 inspectable 为真、Safari 开发菜单里能看到
页面（这一条要你目测）；Release 默认为假；设置改后重启仍生效。**不做**：
Sources / Timeline / Storage Audit 的自绘（决策稿 §5）。

## 7. 视频自动字幕（P1 · 旗舰 B，端上转写、零 token）

**现状依据**

- 0.8.91 规划稿把"给已有视频自动配字幕"列为不做，理由是"`Speech` 框架的权限与
  语言包依赖，另立 spike"。现在条件变了：SDK 里有 `SpeechAnalyzer` 与
  `SpeechTranscriber`（**整文件转写**，`analyzeSequence(from: AVAudioFile)`），
  标注 macOS 26 起可用，项目最低系统就是 26.5。
- 本机探针（只查不下载）：支持 45 种语言，含 **zh-CN / zh-TW / zh-HK / 粤语 /
  en-US / ja-JP**；本机语言包**未安装**（状态 `supported`，不是 `installed`）。
- 下游全是现成的：VideoPro 已有 `importSubtitles(from:)`（SRT / VTT / ASS →
  文字片段，`Features/VideoPro/VideoEditorStore.swift:1034`）、`exportSubtitles`
  （`:1061`）、`addsubtitles` / `exportsubtitles` 命令（`VideoProCommands.swift:265`、
  `:277`）、`SubtitleCore` 的解析与编码。缺的只是"音频 → 带时间戳的文字"。

**增量**：VideoPro 加"自动生成字幕"——取音频（有 ffmpeg 用 ffmpeg，否则
`AVAssetExportSession`）→ 选语言（默认跟随系统，菜单列支持的语言）→
语言包未装时提示下载（系统弹窗，一次性，之后离线）→ 转写结果按"每条 1–7 秒、
单行不过长"合成字幕条 → `importSubtitles` 落到时间线（可改、可导出 SRT、可烧录）；
Agent 工具 `transcribeVideo {path, language}`（在视频旁写出 SRT）。

**验收**：字幕条合成是纯逻辑（进 harness）；语言包装好后，桥
`POST /videopro/transcribe` 对一段本机合成语音的转写断言文字与时间戳；
没装语言包时明确跳过并说明原因。

## 8. execution-e2e 按块借用前台（P2 · v0.8.93 件 4 的欠账）

**现状依据**：套件入口仍要求实例已激活（`tests/execution-e2e.py:895`，不在前台
即退出码 2）；33 个块里只有 MUSCLE12 用了 `with_foreground()`（`:1566`），
其余块要么整段靠前台、要么没跑。

**增量**：给 33 个块各标一次"是否需要前台"（新窗成为 key、屏上像素才需要）；
入口去掉硬性激活；需要的块自己借、用完还，并打印每块借用时长。

**验收**：实例后台启动、安装版开着时整套跑通；日志里每次借用都有归还行；
**如实报告总借用时长**——多数块靠指针输入，不承诺"零前台"。

## 9. 测试脚本清剿与冷启动口径（P2）

**现状依据**

- `scripts/perf-launch.sh:18` 还有 `pkill -9 -x Desire`（按进程名杀，会连
  `/Applications` 的正式版一起杀），`:21` 起实例**不带 `--data-dir`**；而
  `tests/check-instance-targeting.py` 只扫 `tests/` 与 `tools/`，所以 v0.8.92 验收
  写的"全仓零命中"并不成立。该脚本全仓无调用方，是 `tools/launch-hermetic.sh`
  之前的老启动器。
- 冷启动"审计 816ms 超预算"是**探针口径问题**：`LaunchAudit.snapshot()` 的总时长
  算到**最后一个** mark（`App/LaunchAudit.swift:36-42`），而首窗之后还会有 mark
  （第二次 `ContentView.init`、窗口自愈的 `heal.*`，`App/LaunchWindowHealer.swift:35`）；
  `tests/perf-probe.py` 在启动 4 秒后读数（`:126-134`），把它们算进了启动。
  今天实测：perf-probe 报 457 / 816ms，而同一进程的首窗审计没超预算 fault；
  后台空数据目录启动读到 2854ms，其中 `heal.earlyReopen` 2669ms。真正的冷启动
  首窗是 457ms（暖 226–407ms），不是问题。

**增量**：删除 `scripts/perf-launch.sh`，检查器扫描范围加 `scripts/`；
`snapshot()` 的总时长只算到"首窗"，首窗之后的 mark 另列；顺手改掉
`AGENTS.md:245`"崩溃后首启无窗仍是待修项"的过时说法（现有三层兜底：默认呈现
主窗 + `LaunchWindowHealer` + 空窗重试恢复，探针是 `tools/crash-restore-probe.sh`）。

**验收**：`tests/run.sh` 的检查器覆盖三个目录且零命中；perf-probe 冷启动审计值
与首窗审计一致。

---

## 需要你点头 / 配合

1. **本机验证差量要一个产补丁的 bsdiff**：建议 `brew install bsdiff`（一次性，
   约 100KB）；不想装就把 bsdiff 4.3 的源码放进 `tools/` 测试时现编（BSD 许可）。
2. **件 7 的语言包下载**：第一次要在系统弹窗里点同意（我不会替你触发）；之后
   离线可用。所以件 7 排在最后，不阻塞其它件。
3. **公证（本版不做，除非你给凭据）**：发布包是自签、Gatekeeper 拒绝，用户首次
   安装要手动放行。要改需要 Developer ID 证书与公证凭据，只有你能提供；给了之后
   流水线改动很小（签名身份 + `notarytool` + `stapler`）。
4. **数据库密码**：今天我的一次命令把 MySQL / Redis 密码打进了会话输出，是否轮换
   由你定。

## 不做（本版）

- APNs / Widget（触发条件未到：后端推送服务未起）；Google Safe Browsing（许可）；
  passkey（等 Apple）；对话跨设备同步、iOS 读同步数据（既定）。
- 分块渲染、无头档、自绘 DevTools 与私有 `_WKInspector`（均已决策，见各自文档）。
- 登录项后台启动 + 全新安装时主窗延迟（现有 2.5 秒自救，继续观察，不立项）。

## 过期候选（已交付或已决策，勿再规划）

- 崩溃后首启无窗（三层兜底 + 探针脚本，见件 9）；Console 导出 HAR（已有）；
  E56–E59、4K soak、桥输出落 dataDir、perf-probe Release 口径、E11 / E67 / MUSCLE4
  （v0.8.92 / v0.8.93 已清）。

## 批次

1. **件 1 + 件 3 的修正部分 + `update-e2e.py`**：先把安全与正确性钉住。
2. **件 2**（CI 产差量 → 客户端应用 → CI 自检），件 3 的横幅与进度。
3. **件 4**（服务端 renew → 客户端落盘 / 续命）。
4. **件 5、6、9**（小件）。
5. **件 8**。
6. **件 7**（语言包装好后做；不达标就只保留现状并如实写明）。
7. 收尾：What's New、Release clean 零警告、perf-probe、目测清单。

## 风险

- **差量**：CI 上对 97MB 二进制做 bsdiff 的内存与耗时不小——差量是可选资产，
  生成失败不影响发布；补丁产物靠三道闸保证与全量一致（CI 回放自检、客户端逐文件
  SHA、验签）。本机 zstd 口径 9–14MB，bsdiff 的实测值要等工具装好才有。
- **验签**：签名身份（CI 的 P12）不能换——换了，存量用户的应用内更新会被自己的
  校验拒绝；要换得先发一版"信任双身份"。
- **白板续命**：`renew` 是新的写端点；验证服务端改动要再连一次 homelab 的库
  （同一套规矩，且这次凭据只经进程环境，不落文件）。
- **自动字幕**：语言包要用户同意下载；长视频耗时、中英混排与粤语的质量都没测过。
  spike 不达标就不放量。
- **execution-e2e**：借用前台会短暂打断你正在做的事；总时长如实报，不为了"零前台"
  把用例删掉。

## 闸门（发版前）

- 每件的定向检查登记进 `tests/targeted.json` 并全绿；harness 全过；Release clean
  零警告；perf-probe。
- 发版矩阵 = `run.sh` + `release-smoke.py` + 当版定向检查；全量只在用户点名时跑。
- CHANGELOG 只走 `scripts/changelog.py`；发版只在用户说"发"时触发。

## 实施记录（2026-12-05，分支 `feat/v0.8.94`，只提交不推送）

**进度（2026-12-05）**：件 1–6、8、9 已落地并各自验证、独立提交；**件 7（视频自动字幕）等你配合一次**——首次要下载语言包，系统弹窗需要你点同意，我不代为触发。锁屏期间无法验证的项（MUSCLE12 借前台、提醒/日历 TCC 块、perf-probe 的前台口径）留到你回来复测。

**最终闸门（2026-12-05）**：harness **4950/0**；`update-e2e` **37/37**（最终 Debug 产物）；Debug clean 与 Release clean **零警告**；`cargo build` / `cargo fmt --check` / `cargo test -p desire-api` 通过；封闭实例与偏好基线核对无变化。待复测：`perf-probe`（需要解锁/前台）、MUSCLE12 借用、提醒/日历 TCC 四块。


用户 2026-12-05 审定："开始"。

| 件 | 提交 | 验证 |
|---|---|---|
| 1 更新包验签 + 版本判定 | 本批（件 1+3 同一提交） | `UpdateVersion` 纯逻辑进 harness（新增 14 项，4920/0）；`tests/update-e2e.py` **30/30**（40 秒）：同版不重装、旧版不降级、坏哈希、坏签名、正常更新、adhoc 口径、**同证书装得上 / 异证书被拒**（临时钥匙串里现做两张自签证书）；Debug clean 零警告 |
| 3 更新入口收尾（修正部分） | 同上 | 架构按运行产物选资产（`lipo` 核对）；装完清临时目录（E2E 断言无残留）；重启用 `NSWorkspace` 强制新实例并保留 `--data-dir` / `--automation`（E2E 断言重启后 `startup.dataDir` 不变） |
| 2 差量更新 | 件 2+3 UI 同一提交 | 客户端：`UpdateDelta`（清单/资产解析/路径安全，纯逻辑进 harness 20 项）+ `UpdateDeltaApplier`（克隆已装包 → 回放 → 逐文件 SHA）+ 安装器重构（差量优先、失败回退全量）；发布：`scripts/build-update-delta.py`（逐文件比对 + bsdiff + 回放自检）、`release.yml` 在 publish 作业里产两个架构的差量包（可选资产，失败只告警）、`verify-release-assets.py` 不再假定 3 个文件；`tests/update-e2e.py` **37/37**（差量真装成功、坏清单回退全量、预估大小按差量算） |
| 3 更新 UI | 同上 | 顶部横幅接回（预计大小 + 下载百分比 + 按标签关闭）；下载进度改 delegate 逐块回报（`ProgressDownloader`）；桥 `/update` 新增 `estimatedBytes` / `installMethod` / `identityBinding` |
| 5 墓碑清理收尾 | 件 5 同一提交 | ebooks 域接入加载时裁剪（此前是唯一漏掉的落盘墓碑）；`SyncRetention.prune` 加 `domain` 与裁剪回调，16 处调用点全程记录累计条数（`SyncRetentionLog`，落偏好）；`/sync/status` 的 `pendingDeletions` 扩到全 15 域 + 新增 `prunedDeletions`；设置页同步说明加口径。实测 `/sync/status` 15 域齐全。**遗留（本版不做）**：promotion 域的墓碑只在内存、不落盘（离线删除在退出后丢，跨重启不收敛）——持久化它属于同步语义变更，单独排 |
| 6 Web Inspector 入口 | 件 6 同一提交 | `InspectorAccess` 纯判定（Debug / `--automation` 默认开、Release 默认关、设置可开，进 harness 4 项）；`makeWebView` 里设 `isInspectable`；「检查元素」显示前即时打开；设置 → Developer 加开关；`/diag/health.webInspector` 实测 `{enabled: true, debugBuild: true, automation: true}`。决策稿 §5 按存量代码订正（旧的"无私有用法"不实：菜单自 0.3.x 起用受守卫的 KVC）。**待你目测**：Safari「开发」菜单里能看到 Desire 的页面 |
| 8 execution-e2e 按块借用前台 | 件 8 同一提交 | 入口不再硬性要求激活（后台实例只提示"仅 MUSCLE12 借用前台"）；新增 `FOREGROUND_MUSCLES = {12}` 清单。**锁屏状态实跑 186/191**：失败 5 项 = 提醒/日历 TCC 4 项（授权窗无人点，各卡 30s 超时）+ MUSCLE12 借不到前台（锁屏不能激活）——环境约束，不是产品失败；等用户在场复测这两处。其余 186 项（含下载/剪贴板/WebArchive/离线缓存/归档恢复）在后台实例上全过 |
| 9 测试脚本清剿 + 冷启动口径 | 件 9 同一提交 | 删 `scripts/perf-launch.sh`（按名强杀 + 无 `--data-dir`）；检查器扫描扩到 `scripts/`（`check-instance-targeting.py` 通过）；`LaunchAudit` 总时长只算到首窗、首窗后另列 `postWindow`（实测：首窗 204ms / 审计 204ms，`postWindow` 里是二次 ContentView 与 didFinishLaunching 的 19–149ms）；AGENTS 崩溃条目订正（三层兜底 + `tools/crash-restore-probe.sh`） |
| 4 白板图片留得住 | 件 4 同一提交 | 服务端 `POST /remote/blobs/{id}/renew`（只延未过期的，同账号，120 次/小时）；客户端引用表落盘（`sync.whiteboard.blobs`，500 条上限）、按 3.5 天续命、404 重传换引用并把板推一次（`WhiteboardStore.markRefreshed`）、补图设备也记引用。服务端冒烟 **38/38**（新增续命 8 条，含"已过期不复活"）；`whiteboard-image-e2e.py` **18/18**（重启不重传、2 天→7 天、过期重传后新设备仍拿到同一张图）。踩到的：MySQL 服务端时区不是 UTC，拨过期时间一律用 `UTC_TIMESTAMP()` / 固定过去时间 |

**差量口径（实测）**：v0.8.92 → v0.8.93 两个真实发布包逐文件比对——67 个文件里 61 个逐字节相同，变的只有主二进制（97.16MB）与 5 个小文件；zstd `--patch-from` 口径的补丁 8.6–14.2MB，全量 57MB。CI 用 vendored bsdiff 4.3（`tools/third_party/bsdiff`，BSD 2-clause，`cc -include sys/types.h … -lbz2` 现编，macOS 客户端回放用系统 `/usr/bin/bspatch`）。**踩到的**：① `NSApp.terminate` 可能在 `install()` 返回前就把进程退掉（`NSTerminateNow` → `exit`），`defer` 清临时目录不保证跑得到——改成替换成功后立刻删；② `SecCodeCopySigningInformation` / `SecCodeCopyDesignatedRequirement` 只接受 `SecStaticCode`，运行中的 `SecCode` 要先 `SecCodeCopyStaticCode`；③ **`codesign -R <指定要求>` 对自签证书会被"证书不受信任"误杀**（实测：A 对自己都验不过）——改用比对叶子证书 DER 的 SHA-256（不依赖信任锚），完整性另走 `codesign --verify --deep --strict`；④ 自签证书的 p12 要用 `/usr/bin/openssl` 导出，Homebrew 的 OpenSSL 3 默认 p12 苹果 `security import` 拒收（MAC 校验失败）。

**E2E 口径**：假 feed 由脚本自己起（127.0.0.1 随机端口），`update.apiURL` / `update.allowAnyPath` 写进隔离偏好域；"已安装的旧版"是当前 Debug 产物的临时副本，"新版 9.9.9"改版本号 + 加标记文件后 adhoc 重签；坏签名版是签名之后再改资源（哈希仍然对得上）。重启后的新实例由 E2E 认回（`--data-dir` 在进程命令行里）。
