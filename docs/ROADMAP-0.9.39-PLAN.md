# v0.9.39 规划稿（2026-12-18）—— 找得回 · 迁得走 · 管得清

> **状态**：**规划中（待用户过目/确认）**。基线：`main` / `6d9b0ef7`（v0.9.38 已发版，tag `v0.9.38` → `ef6a0519` / 构建 **679**；本轮规划在 `feat/v0.9.39` 分支，仅新增规划与索引文档，未改产品代码、未构建/未跑测试、未发版、未推送）。v0.9.39 发版沿用已切换完成的 Apple Development 签名（Team `F8JZTX6J52`，`~/.config/desire-signing/apple-env.sh`），不再做签名身份迁移；闸门/发版按既有 `release-gates.sh` + `release.sh` 本地双架构流程。
> **主题**：八个产品主题全部覆盖，每主题一项：**⑧ 运营 P-11（P0 旗舰，账号身份观测历史与变更审计）+ ① 浏览器 B-10（下载文件重新定位与基线继承）+ ② Agent A-10（模型服务档案迁移包）+ ③ 融合 F-10（DPP 适配包更新前快照与回滚）+ ④ 自动化 W-11（待跑队列手动排序与优先级唤醒）+ ⑤ VideoPro V-11（缺失素材批量重链预检与应用）+ ⑥ ImagePro I-10（备份历史清理与历史版本另存）+ ⑦ 办公 O-12（办公文档多代保存备份历史与恢复）**。
> **参考文档定位**：`docs/ROADMAP-BACKLOG.md`、`docs/ANALYSIS-*-2026-12-16.md`、`docs/OPERATIONS-*.md`、`docs/OPERATIONS-CAPABILITY-AUDIT-2026-12-16.md` 仅作**取项与方向辅助参考**，不是事实结论或固定范围；所有现状按 2026-12-18 当前 `main`（v0.9.38 已发版）源码复核（见 §13），分析报告原文不改写、后续只在报告末追加结论链接；未取合理候选继续保留在 `ROADMAP-BACKLOG.md`，后续迭代逐步完善。
> **范围守卫**：不新增同步域（全部为本机文件/本机偏好/本机历史，不碰同步模型与后端白名单）；不新增 Agent 工具名（`toolDefs` 保持 351，不改 `agent-eval` 用例数）；不新增 Rust 提取器（⑬ desire-tools 本版无，保留 `scripts/check-rust.sh`）；不重写 Agent 回合、WebKit、Office/VideoPro/ImagePro 底层补丁/合成/导出引擎；不覆盖源文件/源素材（除显式确认的恢复/重链引用更新），不自动发布/回复/登录真实账号；不触碰 `/Applications/Desire.app`、不重开 App Sandbox、不要求前台/系统授权/守屏；不伪造“已验证”或“平台已核验”。
> **可选轨道（2026-12-18）**：⑪ DPP：F-10 承接适配包供应链审计做更新前快照/回滚，不新增 DPP 协议/适配包 schema；⑫ Website：仅随发版同步版本号/下载链接/llms/sitemap，不做新页面；⑬ desire-tools：本版**无新增 Rust 提取器**，保留 `scripts/check-rust.sh`。

---

## 0. 主题地图、范围守卫与默认决策

### 0.1 八主题落点与容量

| 主题 | 条目 | 编号/定位 | 量级 | 核心交付 |
|---|---|---|---|---|
| ⑧ 运营能力 | **P-11** 账号身份观测历史与变更审计 | 新编号，承接 OPS-4/P-06/P-10，**P0 旗舰** | M | `PromotionIdentityHistoryCore/Store` + 本地身份观测时间线（仅元数据、不存 cookie/HTML/密钥）+ 变更/失配/变绑提示 + 桥/Sheet |
| ① 浏览器基础 | **B-10** 下载文件重新定位与基线继承 | 新编号，承接 B-09/下载历史 | M | `DownloadRelinkCore/Service` + 缺失行 Locate File + 基线字节/SHA 校验继承 + 桥/快照 |
| ② Agent 基础 | **A-10** 模型服务档案迁移包 | 新编号，承接模型档案/同步 | M | `ModelProfilePortableCore/Service` + `desire-model-profiles/1` 导出/导入预检（剥密钥/敏感头、重命名冲突）+ UI/桥/快照 |
| ③ 融合 | **F-10** DPP 适配包更新前快照与回滚 | 新编号，承接 F-03/F-07/DPP 供应链 | M | `DPPAdapterHistoryCore` + `dpp-adapter-history` 快照/列表/回滚（回滚后默认禁用）+ 设置页 History Sheet/桥 |
| ④ 自动化 | **W-11** 待跑队列手动排序与优先级唤醒 | 新编号，承接 W-04/W-09/W-10 | M | `ResidentQueueOrderCore` + 置顶/上移/下移/置底（仅无 claim 条目）+ `wakeQueueWaiters` 按队列顺序唤醒 + UI/桥 |
| ⑤ VideoPro | **V-11** 缺失素材批量重链预检与应用 | 新编号，承接 V-10/media pool relink | M–L | `VideoMediaRelinkCore/Service` + 选文件夹扫描按文件名/大小/元数据消歧 + 预览 Sheet 应用（一次 undo）+ 桥/快照 |
| ⑥ ImagePro | **I-10** 备份历史清理与历史版本另存 | 新编号，承接 I-08/I-09 | S–M | `ImageProjectBackupHistoryCore` 扩展 + 删除单条/清无效/只读另存为副本（confirm）+ 桥/Sheet/快照 |
| ⑦ 办公能力 | **O-12** 办公文档多代保存备份历史与恢复 | 新编号，承接 O-03/O-11/备份约定 | M–L | `OfficeBackupHistoryCore/Service` + 统一 `.bak` 轮换进 `.<file>.history`（最多 3 份）+ 列表/确认恢复 + 查看器入口/桥/快照 |

**容量与批次**：P-11 旗舰先行；不增第九项；八项各自独立提交、独立验证、随交定向 E2E/harness/回归；若某项第 0 天 Go/No-Go 失败，按 §11.4 裁剪该整项并在规划稿记录，不做半项。

### 0.2 不做与非目标

- **不重做已存在能力**：不重写 `PromotionIdentityStore.verify` 的容器/同名/DOM/Discourse 校验逻辑（只把观测结果记录到新历史）；不重做 B-09 哈希/状态机（复用 `DownloadVerificationCore` 与流式 probe）；不重做模型档案同步、Keychain 存储或设置页编辑器；不重做 DPP 适配包签名/更新检查/导入确认（只在替换前加历史快照）；不重做队列 claim/取消/暂停/等待者机制（W-10）；不重做单文件视频 Relink 和 V-10 `.dtlpack`；不重做 I-09 生成/恢复；不重写 Office 各补丁器/裁剪器/ZIP 写回逻辑。
- **不改变底层引擎/限额**：不改 WebKit、TimelineCore/导出引擎、ImagePro 图层模型、Office ZIP/XML 部件结构、下载引擎状态机；不改 250MP、XLSX 20k、技能 200 文件/4MB/16MB、DPP 包 2MB 等既有护栏。
- **不新增同步域**：P-11 身份历史只在本机；B-10 更新本地下载历史；A-10 只写用户选的本地文件；F-10 历史在 `StorageRoot/dpp-adapter-history/`；W-11 队列在既有 `jobs.residentQueue`；V-11 更新当前工程/草稿引用；I-10/O-12 只写本机工程/文档备份。全部不写 `Sync*`、不进 `PromotionStore` 同步域、不改服务端模型。
- **不扩大网络/权限/平台动作**：不联网导出/导入/恢复；不读取/记录 Cookie、密码、页面 HTML、API Key；不登录真实账号、不调用真实平台 L3/L4；不自动启用回滚的适配器/恢复的模型档案；不自动删除当前 `.bak` 或覆盖源文件（除用户确认恢复目标并保留 `.bak`）。
- **明确不做/暂缓**：P-01/P-02 真实平台 L3/L4、P-04 团队化、F-06 有限表达式、W-07 持久 Webhook、V-05/V-06 HDR/嵌套序列、I-06 RAW/CMYK/PatchMatch/超大图分块、O-07 50k 流式/公式引擎/自由白板继续留在候补/暂缓，不因本版未取丢弃。

### 0.3 默认决策（用户说「按默认开始」即按此实施）

- **D1（P-11 身份历史形态）**：`PromotionIdentityHistoryCore`（Foundation-only）定义 `Entry`（accountID/bindingHash/origin/checkedAt/identityMatched/source/stableID/code/changeKind）；`DiskStore` 键 `promotion.identityHistory` 存本地历史（损坏回退空列表并给 loadWarning）。仅显式 `verify`（UI 按钮、桥 verify/setup verify）记录；最多每账号 20 条、总量 200 条；同账号同绑定同结果（bindingHash/origin/matched/source/stableID/code 相同）且距上次 ≤300 秒只刷新时间不重复追加；变更分类优先级 = `first` → `binding-changed` → `unavailable`/`identity-mismatch` → `recovered` → `stable-id-changed` → `unchanged`；历史仅展示、绝不授权准备/发布；删除账号同时清理其历史，解绑/重绑保留旧条目但以 bindingHash 标记旧 lineage；不存 cookie、HTML、预期身份明文或密钥。
- **D2（B-10 重新定位与基线）**：仅 `completed` 条目可重定位；当前文件仍存在时默认拒绝（`file-still-present`，桥可选 `replace:true` 才允许）；目标路径标准化后必须是已存在、非目录、可读的普通文件，且不得与另一条未删除的 `completed` 非无痕条目指向同一路径（`path-in-use`）；若已有 SHA-256 基线，必须后台 1MB 流式重算并同时满足字节数+哈希一致（`verified`）才更新；无 hash 基线时只要求字节数一致（`sizeOnly`），字节数未知则 `noBaseline`；不修改目标文件、不自动重新下载；成功后更新 `fileURL`/`filename`（取新文件名）、清 `missingFiles` 缓存并走既有 `saveHistory()` 持久化，保留原 `sourceURL` 与基线。
- **D3（A-10 模型档案迁移包）**：pack schema `desire-model-profiles/1`，最大 1MB、最多 50 个档案；默认只导出非内置档案（UI 可选包含内置，但导入时作为自定义档案）；导出字段只含 `name/endpoint/model/modelList/apiFormat/contextWindowTokens/headers`（`headers` 过滤敏感头，命中名称包含 authorization/cookie/api-key/apikey/api_key/token/secret/password/credential/x-auth 之一即剥离并计数）；永不包含 id/keychainAccount/API Key/createdAt/updatedAt；导入只预览/应用，不写 Keychain、不联网；新档案分配新 UUID 与新 `keychainAccount`，默认 `conflictPolicy=rename`（同名加 ` (Imported)`/` (Imported 2)`…），可 `skip` 同名；endpoint 重复只作 warning 不阻断；导入档案默认非激活、不进内置预设；预览/应用都不覆盖已有档案。
- **D4（F-10 适配包历史与回滚）**：目录 `StorageRoot/dpp-adapter-history/<safeName>/<entryID>/`（`manifest.json` + `adapter.json`，entryID=`backup-<UTC yyyyMMdd-HHmmss-SSS>-<uuid8>`）；每个适配器最多 8 份，超限裁最旧；适配包 JSON 上限沿用 2MB；在 `importFile`/`installFromURL`（覆盖已有）与 `saveDraft`（覆盖已有）写前生成 `reason`（`update`/`draft-replace`）快照，快照失败则终止替换（`backup-failed`）；`refineDownloadRules` 既有 `dpp-adapter-backups` 备份语义不动；回滚需 `confirm:true`，校验 manifest/hash/解码、同名、信任 pin（违反返回 `version-pinned`），先把当前版本快照为 `pre-restore`，再原子写入旧包，回滚后该适配器默认禁用并清 autoDisabled/health 计数，需用户显式启用；被选中的历史条目保留；`remove` 同时清理该适配器历史目录；历史只存声明式 JSON，不执行适配包代码、不联网。
- **D5（W-11 队列排序）**：`ResidentQueueOrderCore` 定义 `up/down/top/bottom`；仅无 claim 且非 `running` 的条目可移动（`entry-running`/`claim-active` 拒绝）；移动在 `ordered()` 当前顺序内改变位置后，将全部条目的 `priority` 重写为当前顺序的连续 `0..N-1`（`enqueuedAt` 不变），保证重启与后续排序精确复现当前可见顺序；`wakeQueueWaiters` 对带 `queueID` 的等待者按 `ordered()` 位置升序唤醒（同位置按 waiter 注册顺序），无队列等待者保持在队列等待者之后；暂停/禁用/槽位判断仍走 `ResidentQueueControlCore.startDecision`，不改变取消/暂停/claim 语义；桥 `POST /resident/queue/reorder`；UI 仅对无 claim 条目显示上移/下移/置顶/置底。
- **D6（V-11 缺失素材批量重链）**：`SourceRef`/`SourceMedia` 新增 Optional `fileSizeBytes: Int64?`（手写 `decodeIfPresent`，旧工程 nil；新探测/重链/保存写入）；选目录递归扫描最多 4 层、最多 3000 个普通文件，跳过隐藏/符号链接/目录；候选匹配按小写 basename 相同；同名候选时用已记录 `fileSizeBytes` 精确过滤，仍多个则用媒体类型（still/video/audio）+ 时长误差 ≤0.5s + 宽高过滤；唯一剩余才 `matched`（reason `same-name+size` / `same-name+metadata` / `same-name`），多个 `ambiguous`，无 `missing`，不可探测 `unreadable`；预览不写任何状态；应用只接受 preview 中确认的 `{id,newPath}` 映射，校验目标仍为普通文件/非符号链接/类型与大小相符，更新 `sources` 及所有引用旧路径的 clip `sourceURL` 并保留时长/特效/转场，整批一次 undo、保存/草稿更新；不改素材文件、不复制/移动素材、不做全量视频哈希。
- **D7（I-10 备份历史管理）**：固定 `.bak` 语义与 3 份历史上限不变；新增 `delete`（仅删除指定历史条目，`confirm:true`；不碰目标与 `.bak`）、`clearInvalid`（只清 `inspectPackage` 判无效的历史条目，保留有效条目；`confirm:true`）、`export`（将指定有效历史条目复制到新的输出路径，默认拒绝已存在输出，`overwrite:true` 才覆盖；校验后临时目录复制再换入，输出必须是新 `.desimage` 工程包；不修改当前工程/`.bak`/历史目录）；所有操作先校验 entryID 仅位于 `.<target>.history/` 内；历史列表显示总占用；失败清理临时产物并回滚输出。
- **D8（O-12 办公备份历史）**：适用于 `.docx/.pptx/.xlsx` 原位写入；统一辅助 `OfficeBackupHistoryService` 管理固定 `.bak` 之外的隐藏目录 `.<targetName>.history/backup-<UTC yyyyMMdd-HHmmss-SSS>-<uuid8>/<targetName>`，最多 3 份（旧 `.bak` 轮换进去，最新一份始终是固定 `.bak`）；写前 `beginBackup` 若已有 `.bak` 则先轮换再复制当前目标为 `.bak`；失败调用 `rollback` 恢复原 `.bak` 与历史，写成功 `commit` 剪枝；所有 `.docx/.pptx/.xlsx` 原位写入入口（查看器/面板与桥/Agent 工具路径）统一调用该 helper，不再各自直接 copy `.bak`；恢复需 `confirm:true`，校验历史条目 ZIP（`unzip -t`），先对当前目标做 `beginBackup`，临时副本回读后原子替换，失败 `rollback`，历史条目保留；无效历史条目只标注不可恢复；支持扩展名以外的 `.bak`（JSON/CSV 等）保持原行为不变。
- **D9（五维证据与验证）**：每项独立 commit；Core Foundation-only（P-11/B-10/A-10/F-10/W-11/V-11/I-10/O-12 可测部分进 harness，新增文件同步 `tests/run.sh` SOURCES）；每项登记一个定向 E2E area（`tests/targeted.json`）；只跑改动面 + harness + 相关回归；测试全自动/后台/封闭，不触安装版、不要求前台/授权/守屏；环境不足走退出码 3/跳过，跳过不算通过；新增快照 fixture 注册 `panelSnapshot` 且 init 备好数据。
- **D10（可发现性与文档）**：新桥端点全部在 `AutomationServer.swift` 用 `ep(...)` 文档化并同步 `docs/BRIDGE.md`；A-10/F-10/W-11/V-11/I-10/O-12/P-11 的边界同步到 `docs/ARCHITECTURE-DECISIONS.md` 对应条目/追加小节，Office 同步 `docs/OFFICE-SUPPORT.md`，VideoPro/ImagePro 同步 `docs/MODULE-VIDEOPRO.md`/`docs/MODULE-IMAGEPRO.md`；新 UI 全部三语 `Localizable.xcstrings`（en/zh-Hans/zh-Hant）与 AX 标识；不新增工具名、`tests/tool-names` 夹具不变。
- **D11（发布）**：v0.9.39 发版不在规划阶段执行；用户说「发」后按既有本地轨道：`release-gates.sh 0.9.39` → `release.sh 0.9.39`（带动 `DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`，Apple Development Team `F8JZTX6J52` 已在 v0.9.38 完成切换与 37→38 回放），发版前确认双架构签名与资产回验。

### 0.4 已核实剔除（2026-12-18，不再重复规划）

| 被误认为缺口/已经存在的能力 | 当前已存在及源码依据 | 本版只做什么 |
|---|---|---|
| 运营账号身份核验与当前观测展示 | `PromotionIdentityObservation`（`PromotionIdentityObservation.swift:4-12`）；`PromotionIdentityStore.verify` 容器内 DOM/Discourse 核验（`PromotionIdentityStore.swift:21-77`）；账号行已显示最近观测（`PromotionManagedAccountRow.swift:16,40-46,53`）；桥 `promotion/accounts/session` 返回 observation（`AutomationServer+PromotionSessions.swift:80,88,104-106`） | P-11 只补**本地历史持久化、变更分类、时间线 UI/清理**；不改核验规则，历史绝不授权 |
| 下载缺失检测、单文件核验、记录基线 | `missingFiles` 后台扫描（`DownloadStore.swift:1183-1210`）；行 UI “File deleted”/Download Again（`DownloadPanel.swift:938-941,1021-1030`）；B-09 `DownloadVerificationService`/`/downloads/verify`、`HistoryItem.sha256`（`DownloadStore.swift:2006-2007`） | B-10 只补**缺失文件重定位**、基线继承校验与行按钮；不重做 hash/状态机 |
| 模型档案统一备份与同步 | `BackupService` 域列表只含 formProfiles/skills 等，不含 `aiProfiles`（`BackupService.swift:152-155` 等）；同步 `ModelProfileSyncItem` 有意不带 headers/keychainAccount（`SyncAgentItems.swift:14-60`）；设置页有服务列表/编辑/复制/删除（`AgentSettingsSection.swift:1378-1460`）；桥 `/ai/profiles` 已有增删查/激活（`AutomationServer.swift:932-943,5492-5510,5594`） | A-10 只做**本地可迁移 pack 导出/导入预检**，密钥/敏感头剥离、只新增不覆盖、不联网 |
| DPP 适配包导入/更新/签名/备份 | 导入预检与确认、URL 签名/校验和/pin（`DPPAdapterStore.swift:380-525,560-593`）；更新检查/每日监控（`DPPAdapterUpdates.swift:8-58`、`DPPAdapterUpdateMonitor.swift`）；下载规则微调已有单独备份目录（`DPPAdapterStore.swift:285-314`） | F-10 只补**覆盖前通用历史快照、列表、确认回滚与禁用保护**；不动签名/下载规则备份 |
| 待跑队列优先级排序/取消/暂停 | `Entry.priority` 与 `ordered()` 已按 priority/enqueuedAt 排序（`ResidentQueueStore.swift:25-36,167-176`）；cancel/clear/暂停与 claim 规则（`ResidentQueueStore.swift:81-160`、`ResidentQueueControlCore`）；行 UI 已显示 position/priority、取消/暂停（`ResidentQueueSectionView.swift:4-100`、`JobsPanel.swift:126-150`） | W-11 只补**手动重排 UI/桥、优先级持久化重写、等待者按队列顺序唤醒**；不改取消/暂停/claim |
| VideoPro 单文件缺失素材 Relink、素材池、工程包 | `SourceMedia.isMissing`（`VideoEditorStore.swift:107-123`）；`relinkSource` 单素材更新（`VideoEditorStore.swift:1479-1496`）；素材池上下文菜单单条 Relink（`MultiTrackEditorView.swift:569-600,628-636`）；V-10 `.dtlpack` 收集/打开映射 | V-11 只补**批量扫描预览/消歧/一次应用与 undo**；不重做单条 relink/V-10 |
| ImagePro 多代备份列表与指定恢复 | I-09 `ImageProjectBackupHistoryCore`（`...BackupHistoryCore.swift:8-84`）；`backupHistory`/`recoverHistory`（`ImageProjectPackageService.swift:320-500`）；审计 Sheet 历史列表与 Restore（`ImageProjectAuditSheet.swift:110-150,173-203`） | I-10 只补**历史管理（删除单条/清无效/另存副本）**；不改固定 `.bak`/恢复事务 |
| 办公原位保存 `.bak` 与源冲突保护 | 固定 `.bak` 由各写入器创建（`DocxParagraphEditorView.swift:286-288,384-395`、`DocxRevisionPanel.swift:320-325`、`PresentationTextEditorSheet.swift:301-305`、`PPTXCommentPatcher.swift:208-217`、`PresentationImageCropper.swift:101-110`、`PresentationViewerView.swift:631-633`、`SpreadsheetViewerView.swift:292-295`、`AutomationServer+Office.swift:414` 等）；O-11 冲突保护/另存副本（`OfficeSourceSnapshot`、`OfficeSourceConflictSheet`）已覆盖 | O-12 只补**多代历史轮换/列表/确认恢复与统一 helper**；不改补丁器、不删除既有 `.bak` 语义 |
| Excel/Pptx/PDF 等既有兼容/预检/验证 | O-09/O-10 预检、O-11 冲突保护、`OfficeSourceVersionIO`、PDF 涂黑验证等已存在 | 不重复规划格式支持/预检；O-12 只做备份历史 |

---

## 1. ⑧ 运营 P-11：账号身份观测历史与变更审计（P0 旗舰，M）

### 1.1 用户场景与现状依据

**用户场景**：运营同时管理多个平台账号，常在不同时间点检查“当前浏览器容器里登录的还是不是这个账号”。现在只在当前内存里看到最近一次结果；重启后丢失，切换绑定/账号被顶号/切换账号后无法回看之前的观测证据；主管问“上次核对是什么时候、换绑后有没有核过、稳定 ID 是否变过”时无记录可查。

**当前源码核实（2026-12-18，main `6d9b0ef7`）**：
- `PromotionIdentityObservation` 已是 `Codable` 数据（`PromotionIdentityObservation.swift:4-12`：accountID/bindingHash/origin/checkedAt/identityMatched/source/stableID/code）。
- `PromotionIdentityStore` 顶部明确“Observations are not persisted and cannot authorize preparation/publication”（`PromotionIdentityStore.swift:5-6`）；仅 `@Published private(set) var observations: [UUID: PromotionIdentityObservation]`（`:10`）；`observation(for:)` 校验当前绑定与活跃账号后返回最新内存值（`:13-19`）；`verify` 执行容器内 DOM/Discourse 身份校验并只写入 `observations[accountID]`（`:21-77`）。
- 账号管理 UI 只展示最近一次 observation（`PromotionManagedAccountRow.swift:16,40-46`），按钮 `Check Account Identity`（`:53`）；管理面板无历史入口（`PromotionAccountManagementPanel.swift:40-54`）。
- 桥 `/promotion/accounts/session` 的 `verify`/`setup verify` 返回当前 `observation`（`AutomationServer+PromotionSessions.swift:80,88,104-106`）；无历史查询/清理端点。
- 既有运营审计建议账号中心统一显示近身份观测、平台实测等级与回执历史，且稳定 ID 不自动钉入绑定（`OPERATIONS-IDENTITY-VALIDATION.md:27`）。本项只做历史/审计，不改变授权/发布校验。

### 1.2 设计契约

**新增 `Features/Promotion/PromotionIdentityHistoryCore.swift`（Foundation-only，进 `tests/run.sh`）**：
- 常量：`schemaVersion = 1`、`maxEntriesPerAccount = 20`、`maxTotalEntries = 200`、`dedupeWindow = 300`。
- `Entry: Codable, Equatable, Sendable`：`id: UUID`、`accountID: UUID`、`bindingHash: String`、`origin: String`、`checkedAt: Date`、`identityMatched: Bool`、`source: String`、`stableID: String?`、`code: String`、`changeKind: ChangeKind`；`init(from:)` 手写 `decodeIfPresent`（可选字段/未来字段兼容）。
- `ChangeKind: String, Codable`：`first`、`unchanged`、`recovered`、`stable-id-changed`、`identity-mismatch`、`binding-changed`、`unavailable`。
- `UnavailableCodes: Set<String>`（确定性）：`identity-check-in-progress`、`account-session-unavailable`、`account-container-or-window-unavailable`、`identity-page-unavailable-or-origin-mismatch`、`account-session-changed`、`session-identity-unavailable`、`identity-check-failed`；其余未匹配/失配码按 `identity-mismatch`。
- `classify(previous: Entry?, bindingHash:origin:identityMatched:source:stableID:code:) -> ChangeKind` 按 D1 优先级顺序。
- `record(entries: [Entry], accountID:..., now: Date = Date(), uuid: UUID = UUID()) -> [Entry]`：先找该账号最近一条；同 binding/origin/matched/source/stableID/code 且 `now - last.checkedAt <= 300` → 更新最近一条的 `checkedAt=now`（保留 id/changeKind，不新增）；否则新建 Entry 插到最前；然后 prune（按 checkedAt desc/id desc 保留每账号 20、总数 200）。
- `prune(_ entries:)`、`clear(_ entries:, accountID: UUID?)`、`validate(_:)`；`schemaVersion` 存在 store 文件信封 `IdentityHistoryFile` 中（`version`, `entries`），解码失败返回 `nil` 并给 `loadWarning`。
- 纯逻辑不读盘、不访问网络、不保存任何秘密。

**新增 `Features/Promotion/PromotionIdentityHistoryStore.swift`（`@MainActor final class: ObservableObject`）**：
- `@Published private(set) var entries: [PromotionIdentityHistoryCore.Entry] = []`、`@Published private(set) var loadWarning: String?`。
- `init()` 从 `DiskStore.load` 读 `promotion.identityHistory`（JSON 编码的 file 信封，失败设 loadWarning 并置空）；`record(_ observation: PromotionIdentityObservation)` 调 Core 追加并 `DiskStore.save` 到同一键；`entries(for accountID, limit: Int = 50)`；`clear(accountID: UUID?)` 过滤并保存；`clearAllForRemovedAccount(accountID:)`（由 `PromotionAccountManagementStore.remove` 调用）。
- `PromotionIdentityStore.verify` 在 `finish` 写入 `observations` 后同步调用 `PromotionIdentityHistoryStore.shared.record(value)`；不改 verify 失败/成功判定，不参与任何授权。
- `PromotionIdentityStore.observation(for:)` 保持当前语义；历史单独读 `historyStore.entries(for:)`。

**桥（`AutomationServer+PromotionSessions.swift` + `AutomationServer.swift` `ep(...)`）**：
- `GET /promotion/accounts/identity-history?account=<uuid>&limit=<int>` → `{ok:true, account?:uuid, count, entries:[{id,accountID,bindingHash,origin,checkedAt,checkedAtISO,identityMatched,source,stableID?,code,changeKind,currentBinding:bool}]}`；`limit` 默认 50、最大 200；未传 account 返回全部（按 checkedAt 新→旧）；account 不存在返回 `{ok:false,code:"account-not-found",error:"Error: account-not-found"}`。
- `POST /promotion/accounts/identity-history/clear` `{"account":"<uuid>"|null,"confirm":true}` → 删除指定账号或全部历史；缺 `confirm:true` 返回 `confirm-required`；成功 `{ok:true,removed,remaining}`。
- 在 `AutomationServer.swift` 的 `ep(...)` 与 `docs/BRIDGE.md` 记录；不新增 Agent 工具名。

**UI**：
- `PromotionManagedAccountRow` 增加：最近一条 `changeKind` 徽标（如 `Identity changed` / `Binding changed` / `Check failed`，仅非 `first/unchanged/recovered` 时显示橙色/红色）、`Identity History…` 按钮（打开 sheet）；保留 `Check Account Identity`。历史非空时按钮带条数 `Identity History (N)`。
- 新增 `PromotionIdentityHistorySheet`（`Features/Promotion/`）：标题账号 platform·handle；当前绑定状态；按时间倒序的条目列表（时间、匹配/失败图标、changeKind 标签、source、code、stableID 末 8 位/完整可选、binding 当前/旧 line）；底部 `Clear History…`（确认弹窗，account 范围）；空历史占位；`accessibilityIdentifier("ops.identityHistory.sheet")`、`ops.identityHistory.row.<id>`、`ops.identityHistory.clear`；本地化 en/zh-Hans/zh-Hant。
- `PromotionAccountManagementPanel` 持有 `@State private var historyAccount: PromotionAccount?`，行回调 `history: { historyAccount = account }`，`.sheet(item: $historyAccount)` 展示；`ops.accounts.manager` 不改变现有布局宽度逻辑。
- 离屏夹具 `PromotionIdentityHistoryFixtureView`：固定 4 条（first、unchanged、stable-id-changed、identity-mismatch）在 `init` 备好，注册为 `/panel/snapshot?name=operationsidentityhistory`。

### 1.3 状态机、真值表与错误码

| 情形 | 判定优先级 | `changeKind` | 展示/行为 |
|---|---|---|---|
| 该账号无历史 | 1 | `first` | 新增条目；行显示最新观测，无变更徽标 |
| 上次 bindingHash ≠ 本次 | 2 | `binding-changed` | 新增条目；徽标“Binding changed”；旧接头保留但标旧 binding |
| 本次未匹配且 code ∈ UnavailableCodes | 3 | `unavailable` | 新增条目；徽标“Check failed”；不提示账号被换 |
| 本次未匹配（其它码） | 3 | `identity-mismatch` | 新增条目；红色“Identity changed”；不修改绑定/账号 |
| 上次未匹配、本次匹配（同绑定） | 4 | `recovered` | 新增条目；徽标“Recovered” |
| 本次/上次均匹配，同绑定，stableID 均非 nil 且不同 | 5 | `stable-id-changed` | 新增条目；橙色“Stable ID changed”；不自动改绑定 |
| 本次/上次均匹配且无上述差异 | 6 | `unchanged` | 新增条目；无徽标 |
| 300 秒内完全相同的观测（binding/origin/matched/source/stableID/code） | dedupe | 保留上一条 changeKind，只更新 checkedAt | 不增加条数 |
| 超过 20/200 上限 | prune | 删除最旧 | 不修改其它账号当前观测/绑定 |

**错误码**：`invalid-input`（bad account UUID / limit）、`account-not-found`、`confirm-required`、`write-failed`（DiskStore 失败时桥返回，内存仍保留本次追加并设 loadWarning 供下次重试/展示）。存储损坏：`PromotionIdentityHistoryStore` `loadWarning = "corrupt-history"` 且空列表启动，不崩溃、不清账号/绑定；下一次 record 重建文件。

### 1.4 UI 线框

```
┌─ Operations Accounts ─────────────────────────────────────────────┐
│ [Search accounts] [Platform ▾] [ ] Include paused                │
│ ┌─ Discourse · demo ───────────────────────────────────────────┐  │
│ │ Account enabled                 [Edit] [Pause] [Delete]      │  │
│ │ Dedicated session configured  [Check Account Identity]       │  │
│ │ ● Identity matched at check time  12-18 15:40  [Identity History (3)]│
│ │   discord-session-and-visible-dom · session-and-dom-matched  │  │
│ └──────────────────────────────────────────────────────────────┘  │
└──────────────────────────────────────────────────────────────────┘

┌─ Identity History — Discourse · demo ──────────────────────────┐
│ Current binding: configured (hash 9f3a…)                       │
│ [x] 12-18 15:40  matched  unchanged     session-and-dom-matched│
│ [!] 12-18 14:10  matched  binding-changed  ...  (old binding)  │
│ [!] 12-18 12:02  failed   identity-mismatch  visible-identity-…│
│ [i] 12-18 10:00  matched  first         ...                    │
│                                            [Clear History…][Close]│
└────────────────────────────────────────────────────────────────┘
```

### 1.5 性能与安全预算

- 内存/磁盘：≤200 条 × ~300 B ≈ 60 KB 文件；追加/剪枝/分类 O(N)（N≤200）<2ms；DiskStore 防抖保存不阻塞 UI；历史加载 <10ms。
- 不发起网络/WebKit 请求（verify 原有请求不变）；不访问 Keychain；不存 cookie/HTML/页面文本/密码/API Key；`stableID` 只在本地历史/桥返回，不写日志。
- 无权限扩大：历史只读展示，不参与 `prepare`/publish/identity check 授权；删除账号时清历史；不新增同步域。

### 1.6 实现拆解与验收矩阵

- **Core**：`PromotionIdentityHistoryCore.swift`（Foundation-only）进 `tests/run.sh` SOURCES。
- **Store/Service**：`PromotionIdentityHistoryStore.swift`、修改 `PromotionIdentityStore.swift`（verify finish 追加）、`PromotionAccountManagementStore.swift`（remove 清理历史）。
- **UI**：`PromotionManagedAccountRow.swift`、`PromotionAccountManagementPanel.swift`、新 `PromotionIdentityHistorySheet.swift` + fixture。
- **桥/文档**：`AutomationServer+PromotionSessions.swift`、`AutomationServer.swift` `ep`、`docs/BRIDGE.md`、`docs/ARCHITECTURE-DECISIONS.md` 追加 P-11 边界。
- **Harness（目标 ≥16）**：classify 全分支（first/binding/unavailable/mismatch/recovered/stableID-changed/unchanged）、dedupe 时间阈值边界（299/300/301s）、每账号 20/总 200 剪枝、clear single/all、decode 兼容缺可选字段、损坏/未知 schema fallback、Entry 编码往返、id 排序稳定。
- **定向 E2E `operations-identity-history`（目标 ≥14）**：账户/绑定夹具；verify 后历史新增；再次 verify 同结果 300s 内不重复（或时间刷新）；更换绑定/失配/不可用夹具产生对应 changeKind；`GET history?account&limit` 过滤/排序/截断；`POST clear` 无 confirm 拒绝、confirm 清理；账号删除清理历史；重启后历史仍在（封闭实例）；未授权/未改绑定；旧数据无该键启动正常；`operationsidentityhistory` 快照端点返回 PNG。
- **回归**：`promotion-identity`、`promotion-accounts`、`promotion-account-context`、`promotion-session-setup`（按 `--list` 复核实际名）；`tests/run.sh` 静态门/本地化检查。
- **DoD**：上述通过；无 cookie/密钥入库；无新工具名；无 `Color.accentColor`/`UserDefaults.standard` 违规；文档/三语/AX 完成。

### 1.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 历史被误当成授权依据 | 历史只展示，所有 prepare/publish 仍走 `PromotionIdentityStore`/`AccountExecutionContext` 实时校验；桥/文档明确写“not an authorization grant” |
| 误存敏感页面内容 | Entry 固定字段白名单；只存 `stableID/code/source/origin/bindingHash`；不存 response/HTML/cookie；测试哨兵值不泄漏 |
| 陈旧 binding 混淆 | `binding-changed` 与 `currentBinding` 标记；UI 区分旧 lineage；删除账号清理；解绑不删历史但标明旧绑定 |
| 历史文件损坏/膨胀 | 文件信封 + fallback 空 + loadWarning；20/200 剪枝；单测损坏 JSON |
| 性能/主线程 | DiskStore 异步防抖；Core O(N) 小数据；verify 记录仅内存追加 |

### 1.8 依赖与顺序

- 无前置依赖；P-11 独立实现/提交，置批次 A 首项；不依赖其它条目；后续可被账号中心/审计使用。

---

## 2. ① 浏览器 B-10：下载文件重新定位与基线继承（M）

### 2.1 用户场景与现状依据

**用户场景**：用户把一个已完成下载的文件拖到别的文件夹或改名后，下载历史显示“File deleted”，现在只能重新下载（浪费流量/离线不可用）。用户希望选一下新位置，让历史记录重新指向该文件；若有 SHA-256 基线，必须确认是同一个文件（字节+哈希），没有 hash 基线时至少确认字节数一致，不能把错文件挂到历史，也不能改文件本身。

**当前源码核实（2026-12-18，main `6d9b0ef7`）**：
- `DownloadItem` 含 `fileURL: URL?`、`sha256: String?`（B-09，`DownloadItem.swift:10,23`）；`HistoryItem` 持久化 `fileURL`、`sha256` 并手写 `decodeIfPresent`（`DownloadStore.swift:1981-2068`）。
- `DownloadStore.missingFiles` 后台扫描与卷挂载/卸载重扫（`DownloadStore.swift:1183-1210`）。
- 行 UI：缺失时显示 “File deleted” 和仅 `Download Again` 按钮（`DownloadPanel.swift:938-941,1021-1030`）；上下文菜单 `Verify File…` 打开 B-09 核验 Sheet（`DownloadPanel.swift:1077-1080`）。
- 搜索无 `relink`/重新定位逻辑、无 `/downloads/relink` 桥端点；`missingFiles` 只有存在性缓存与重新下载路径。

### 2.2 设计契约

**新增 `Features/Downloads/DownloadRelinkCore.swift`（Foundation-only，进 `tests/run.sh`）**：
- `enum Failure: String, Error, Equatable, Sendable`：`invalid-input`、`download-not-found`、`not-completed`、`file-still-present`、`path-in-use`、`target-missing`、`not-regular-file`、`unreadable`、`size-mismatch`、`digest-mismatch`。
- `struct Target: Equatable`（standardized path、exists、isDirectory、isSymlink、readable、sameAsCurrent、usedByAnotherEntry）。
- `struct RelinkPlan: Equatable`（accepted、state/outcome、baselineBytes、baselineSHA256、actualBytes、actualSHA256?、normalizedFilename、newPath）。
- 纯函数 `evaluate(itemState:completed?`, baselineDownloaded/total, baselineSHA raw, target: Target, replace: Bool) -> Result<RelinkPlan, Failure>`：按 D2 顺序校验目标存在/普通文件/可读/非相同路径（相同视为 no-op? 若与当前路径标准化相同且旧路径存在则 `file-still-present` 或 `invalid-input`；统一 `file-still-present`）、旧文件仍存在且 !replace、path-in-use；输出 state 候选：`verified`（有 hash 且字节+hash 匹配）、`sizeOnly`（无 hash 且字节匹配）、`noBaseline`（无 hash 且无基线字节）；失配分别 `size-mismatch`/`digest-mismatch`；路径标准化/非法路径 `invalid-input`；只做判定不读盘/不哈希。
- `reconcile` 成功更新字段的纯函数：`updatedBaseline(downloadedBytes, totalBytes, sha256, plan)` 保证只保留已有基线不改写文件哈希；新文件 `filename` 取 `newPath` 最后段。

**扩展 `DownloadVerificationService`（复用 B-09 流式探针）**：
- 把现有 `private static func probe(path: String)` 改为内部可复用的 `static func probeFile(path: String) async -> Probe`（仍 1MB 分块、detached、`Task.isCancelled` 中止），不改变 B-09 verify 行为。
- 新 `DownloadRelinkService`（`@MainActor enum` 或放在 `DownloadVerificationService` 旁）：`static func relink(id: UUID, path raw: String, replace: Bool = false, store: DownloadStore) async -> Result<Outcome, RelinkError>`：
  1. 校验 id 存在、`item.state == .completed`、路径非空/标准化；
  2. 若 old URL 存在且 !replace → `file-still-present`；若存在且 replace 允许；
  3. 检查其它完成非无痕条目的 `fileURL` 标准化路径唯一（`path-in-use`）；
  4. probe 新路径（missing/dir/不可读 → 对应码）；若 `item.sha256` 存在 → `DownloadVerificationCore.evaluate(baseline, observation present(bytes,sha))` 必须为 `.verified`；否则由 `DownloadRelinkCore` 用实际字节比对（不需要哈希，直接 sizeOnly/noBaseline）；
  5. 成功才修改 `store.downloads[index].fileURL = newURL`、`filename = newURL.lastPathComponent`、`missingFiles.remove(id)`、`store.saveHistory()`（需将 `saveHistory` 从 private 提升为 internal 或新增 `applyRelink` store 方法）；返回 `{state, bytes, sha256?}`。
  6. 失败零修改（不改变 fileURL/missingFiles/历史/目标文件）。

**Store/桥**：
- `DownloadStore` 增加 `@discardableResult func applyRelink(id: UUID, newURL: URL) -> Bool`（更新行+清 missing 缓存+saveHistory；不触发网络/下载）。
- `AutomationServer.swift` 新 `POST /downloads/relink`（`ep` 文档 + `docs/BRIDGE.md`）：`{"id":"<uuid>","path":"/abs/file","replace":false}`；成功 `{ok:true,id,path,filename,state,bytes,sha256?}`；失败 `{ok:false,code,error:"Error: <code>",message}`；成功/失败都不修改文件，成功才持久化。

**UI**：
- `DownloadPanel` 缺失 completed 行：在 `Download Again` 旁新增 `Locate File…` 按钮（SF Symbol `folder.badge.plus` 或 `arrow.triangle.turn.up.right.diamond`，help/tooltip），仅缺失行显示；点击 `NSOpenPanel` 单选文件（不限制类型），确认后 task 调 `DownloadRelinkService.relink`，期间行上显示小 ProgressView/禁用重复点击；失败弹 `NSAlert`（本地化 message + code）；成功行即时更新（File deleted 消失，Open/Verify 可用）。
- 新增 accessibilityIdentifier：`downloads.row.locate.<uuid>`、`downloads.relink.progress`；失败 alert 文案三语；不改下载行整体布局宽度。
- 离屏夹具 `DownloadRelinkFixtureView`：固定缺失行状态（Locate + Download Again + Remove）注册为 `/panel/snapshot?name=downloadrelink`。

**真值表**：

| 基线 | 新文件观测 | 结果 | 行为 |
|---|---|---|---|
| 有 sha256，字节+哈希一致 | `.verified` | 成功，state=`verified` | 更新 fileURL/filename，清 missing，保存历史 |
| 有 sha256，字节不同 | `.sizeMismatch` | `size-mismatch` | 不改历史/文件，报错 |
| 有 sha256，字节同哈希异 | `.digestMismatch` | `digest-mismatch` | 不改历史/文件，报错 |
| 无 sha256，有字节基线且相等 | `.sizeOnly` | 成功，state=`sizeOnly` | 更新，之后可手动 Record Baseline |
| 无 sha256，有字节基线且不等 | `.sizeMismatch` | `size-mismatch` | 不改历史/文件 |
| 无 sha256，无字节基线 | `.noBaseline` | 成功，state=`noBaseline` | 更新，不伪造 hash |
| 新路径不存在/目录/符号链接/不可读 | — | `target-missing`/`not-regular-file`/`unreadable` | 不改历史/文件 |
| 旧文件仍存在且 replace=false | — | `file-still-present` | 不改历史/文件 |
| 其它完成条目已指向该路径 | — | `path-in-use` | 不改历史/文件 |
| 条目非 completed/不存在 | — | `not-completed`/`download-not-found` | 不改历史/文件 |

### 2.3 UI 线框

```
Dowloads row (missing):
┌──────────────────────────────────────────────────────────────┐
│ 📄 archive.zip   12.3 MB · 12-18 14:20 · File deleted       │
│                              [Locate File…] [Download Again] [🗑] │
└──────────────────────────────────────────────────────────────┘

After relink success:
│ 📄 moved-archive.zip  12.3 MB · 12-18 14:20                  │
│                              [Open] [Show in Finder] [Verify…]│
```

### 2.4 性能与安全预算

- 校验只读目标文件，1MB 分块 detached 流式计算 SHA-256；内存 O(1)；可取消（任务取消停止读并在 UI 复位）；无网络；不修改目标文件。
- 哈希仅在已有 sha256 基线时进行；无 hash 基线只 `stat` 字节数，避免对大文件强制全量哈希。
- 标准化路径/拒绝目录/可读性校验；路径比较用 `standardizedFileURL`，前端不拼接 shell 命令。

### 2.5 实现拆解与验收矩阵

- **Core** `DownloadRelinkCore.swift` 进 `tests/run.sh`；**Service** `DownloadRelinkService.swift` 复用 `DownloadVerificationService.probeFile`；**Store** `DownloadStore.applyRelink`；**UI** `DownloadPanel.swift`、`DownloadRelinkFixtureView.swift`；**桥/文档** `AutomationServer.swift`、`docs/BRIDGE.md`。
- **Harness（目标 ≥14）**：目标校验全分支、状态真值表、path-in-use、replace 语义、标准化路径/符号链接、成功字段更新纯函数、无基线不伪造 hash、旧存档 decode 兼容。
- **定向 E2E `download-relink`（目标 ≥14）**：真实下载（假附件/本地 HTTP）完成并移走文件 → 行显示 missing → `POST /downloads/relink` 到新路径成功（无 hash 时 `sizeOnly`/`noBaseline`）；`Record Baseline` 后移走/再 relink 同内容 `verified`；改内容/截断失败 `digest-mismatch`/`size-mismatch` 且历史不变；旧文件仍在拒绝；`replace:true` 成功；另一行 path 冲突 `path-in-use`；`Verify File…` 在重链后仍可用；重启封闭实例后 fileURL/filename 持久化；`downloadrelink` 快照 PNG。
- **回归**：`download-integrity`、`download-queue`、`download-recovery`、`download-resume`、`download-tab-switch`、`download-validator`。
- **DoD**：全部通过；源文件哈希/内容不变；无新工具名；三语/AX/文档/快照。

### 2.6 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 把错文件挂到历史 | 有 hash 必须字节+hash verified；无 hash 至少字节一致；失败零修改；不自动写基线 |
| 大文件卡/主线程 IO | 复用 detached 1MB probe；无 hash 不哈希；取消检查；UI 小进度 |
| 同名/多记录指向同一文件 | 标准化路径 path-in-use 检查；允许 replace 显式覆盖旧路径语义 |
| 旧存档/无 fileURL | 仅处理 completed 且有效路径；旧 HistoryItem decodeIfPresent 不变 |

### 2.7 依赖与顺序

- 复用 B-09 `DownloadVerificationCore`/probe；批次 B（与 A-10/F-10 可并行）；独立 commit。

---

## 3. ② Agent A-10：模型服务档案迁移包（M）

### 3.1 用户场景与现状依据

**用户场景**：用户换机/重装/给同事复用自己的自定义网关配置（多个模型服务档案、端点、模型清单、API 格式、上下文窗口、非敏感路由头）。当前统一备份明确不含 API 档案，同步也不带上 headers/keychainAccount；用户只能逐个手抄，或复制含密钥的配置造成泄漏。需要一个**不含密钥、可预检、不覆盖现有配置**的本机迁移包。

**当前源码核实（2026-12-18，main `6d9b0ef7`）**：
- `AIProviderProfile`（`AIProviderProfile.swift:11-70`）：id/name/endpoint/model/modelList/modelContextWindows/headers/isBuiltin/createdAt/apiFormat/keychainAccount/contextWindowTokens/updatedAt；注释明确 Authorization/Content-Type/x-api-key 不参与 headers，但 headers 为任意字典（`:31`）；`keychainAccount` 存在档案内（`:39`）。
- `AgentPreferenceStore`：`profiles` didSet 持久化 `DiskStore.save(profiles, key: "aiProfiles")`（`AgentPreferenceStore.swift:12-18`）；`addProfile`/`duplicateProfile`/`deleteProfile`（`:408-445`）；同步专用 `ModelProfileSyncItem` 有意不带 headers/keychainAccount（`SyncAgentItems.swift:14-72`）。
- `BackupService` 域列表包含 `formProfiles`/`skills` 等，但无 `aiProfiles`（`BackupService.swift:144-155` 等）；全仓无模型档案本地导出/导入文件格式；设置页只有服务列表与编辑/复制/删除（`AgentSettingsSection.swift:1378-1460`、`1758-1830`）；桥仅 `/ai/profiles` CRUD/激活/删除（`AutomationServer.swift:932-943,5492-5510,5594`、`AutomationServer+ModelServices.swift:9-120`）。
- 用户最担心的是把 `key`/`headers`/keychainAccount 带进可分享文件，且导入覆盖当前配置。

### 3.2 设计契约

**新增 `Features/Agent/ModelProfilePortableCore.swift`（Foundation-only，进 `tests/run.sh`）**：
- 常量：`schema = "desire-model-profiles/1"`、`maxProfiles = 50`、`maxFileBytes = 1_048_576`、`maxModels = 100`、`maxHeaders = 64`、`maxFieldLength = 2048`。
- 敏感 header 过滤：名称 lowercased 后归一化（去 `_`/`-`? 用统一包含判断）命中 `authorization`、`cookie`、`apikey`、`token`、`secret`、`password`、`credential`、`xauth` 任一 → 剥离并计入 `strippedHeaderCount`（例如 `Authorization`、`Proxy-Authorization`、`Cookie`、`Set-Cookie`、`X-Api-Key`、`Anthropic-Api-Key`、`X-Auth-Token`、`X-Access-Token` 全部被剥离）；其余 header 保留。导出和导入都调用同一过滤函数（导入时文件里若含敏感头也剥离并计数）。
- `struct PortableProfile: Codable, Equatable, Sendable`：`name`、`endpoint`、`model`、`modelList`、`headers`、`apiFormat: String?`、`contextWindowTokens: Int?`（手写 decodeIfPresent，可选字段兼容/严格校验）；不包含 id/keychainAccount/createdAt/updatedAt/isBuiltin/modelContextWindows。
- `struct Pack: Codable, Equatable, Sendable`：`schema`、`exportedAt`、`profiles`、`strippedHeaderCount`；`struct PreviewItem`（resolvedName、endpoint、model、nameConflict、endpointConflict、strippedHeaders）；`struct Preview`（items、canImport、existingNameConflictCount、endpointConflictCount、strippedHeaderCount、error?）。
- 纯函数：`sanitizeHeaders(_:) -> (headers: [String:String], stripped: Int)`；`validateProfile`（name trim 1…80、endpoint http/https URL 含 host 且 ≤maxFieldLength；model/modelList 非空/去重/长度；maxHeaders；contextWindowTokens > 0 若存在；apiFormat openai|anthropic 或 nil）；`makePack(profiles: [AIProviderProfile], includeBuiltins: Bool, now: Date) -> Pack`（过滤内置；过滤敏感头；不含 id/keychainAccount）；`encode(pack) -> Data`（JSONEncoder `.sortedKeys` + `.iso8601`）；`parse(_ data: Data) -> Result<Pack, Error>`（先查 ≤1MB，JSON 解码，schema 校验，profiles 数量与字段校验，过滤敏感头并统计）；`preview(pack:, existingNames: Set<String>, existingEndpoints: Set<String>) -> Preview`（name 冲突区分大小写不敏感比较；endpoint 冲突只标记 warning）；`apply(pack:, existingNames: Set<String>, policy: ConflictPolicy) -> ApplyPlan`（`skip` 跳过 nameConflict；`rename` 生成 `name (Imported)` / `name (Imported N)` 确保不与现有/本批重名；endpoint 冲突不跳过；结果列表按包内顺序，保留 headers/modelList/apiFormat/contextWindowTokens；不生成 id，由 Store 分配）。
- 错误码：`invalid-json`、`unsupported-schema`、`too-large`、`too-many-profiles`、`invalid-profile`、`invalid-endpoint`、`invalid-header`、`empty-pack`；`output-exists`、`write-failed`、`read-failed` 由 Service 层返回。

**新增 `Features/Agent/ModelProfilePortableService.swift`（`@MainActor enum`）**：
- `exportProfiles(includeBuiltins: Bool, includeHeaders: Bool = true, to url: URL, overwrite: Bool = false, store: AgentPreferenceStore) -> [String: Any]`：从 `store.profiles` 构造 Pack（不读 Keychain），拒绝已存在目标除非 `overwrite:true`；写入临时文件后原子 mov；返回 `{ok,path,profileCount,strippedHeaderCount,bytes,sha256}`；失败清理临时文件，返回 `Error: code`。
- `previewImport(from url: URL, store:) -> [String:Any]`：读文件（≤1MB，不写任何状态），parse + preview，返回 `{ok, schema, profileCount, items:[{name,endpoint,model,nameConflict,endpointConflict,strippedHeaders}], existingNameConflictCount, endpointConflictCount, strippedHeaderCount, code?}`。
- `applyImport(from url: URL, policy: ConflictPolicy = .rename, store:) -> [String:Any]`：重新 parse+preview+apply；为每条 resolved 构造 `AIProviderProfile(id: UUID(), name: resolvedName, endpoint:..., model:..., modelList:..., isBuiltin:false, apiFormat:..., contextWindowTokens:...)` 设置 headers；**不调用 `keychainWrite`/`saveAPIKey`**；追加到 `store.profiles`（一次保存），不改变 `activeProfileID`/`providerKind`；返回 `{ok, importedCount, skippedCount, imported:[{id,name}], strippedHeaderCount}`；如果全部 skip 返回 ok true 0；不覆盖任何已有档案。
- 桥（`AutomationServer.swift` 新路由 + `ep`/`docs/BRIDGE.md`）：
  - `POST /ai/profiles/export` `{path, includeBuiltins?:bool, includeHeaders?:bool(default true), overwrite?:bool(false)}`
  - `POST /ai/profiles/import/preview` `{path}`
  - `POST /ai/profiles/import/apply` `{path, conflictPolicy?:rename|skip(default rename)}`
  - 错误统一 `{ok:false,code,error:"Error: <code>"}`；成功不返回 Key/密钥；不新增工具名。

**UI**：
- `AgentSettingsSection.cloudSection` 在 “Add Custom Service” 行上方/标题下加工具栏按钮 `Import Profiles…`、`Export Profiles…`（或 `More` menu 两项；为避免布局膨胀用一行 HStack 小按钮，AX `agent.profiles.import` / `.export`）。
- 导出：NSSavePanel 默认 `model-profiles.json` → 调 Service 写文件；成功/失败 toast/alert；勾选项 includeBuiltins 可在导出前小确认框或默认不包含（简化：UI 默认排除内置，导出全部自定义；不增加额外 checkbox；内置可由用户自行添加）。Pack 中若剥离敏感头，成功后提示 `strippedHeaderCount`。
- 导入：NSOpenPanel 选 JSON → Service preview → 展示 `ModelProfileImportSheet`（`Features/Agent/`）：列表每项名称/端点/模型/冲突徽标/敏感头剥离提示；冲突策略 Picker `Rename duplicates` / `Skip duplicates`；Import/Cancel 按钮；Apply 成功后显示导入/跳过数量；空/非法/过大错误显示本地化 code；AX `agent.profiles.import.sheet`、`agent.profiles.import.confirm`、`agent.profiles.import.policy`；三语本地化。
- 离屏夹具 `ModelProfileImportFixtureView`：固定 2 项（1 重名、1 无冲突 + strippedHeaderCount 1）在 init 备好，注册 `/panel/snapshot?name=modelprofileimport`。

### 3.3 真值表与错误码

| 输入/状态 | 规则 | 结果 |
|---|---|---|
| export 非内置/含内置 | 默认排除内置；`includeBuiltins:true` 时可包含，导入当自定义 | 导出 profile 字段白名单 |
| header 名称敏感 | lowercased 去分隔符后包含敏感词 | 剥离，`strippedHeaderCount += 1` |
| 文件 >1MB / 非法 JSON / 错 schema | parse 前/中校验 | `too-large` / `invalid-json` / `unsupported-schema` |
| profiles 为空 / >50 / 字段非法 | validate | `empty-pack` / `too-many-profiles` / `invalid-profile` / `invalid-endpoint` |
| 导入 name 与现有同名，policy=rename | 生成 `name (Imported)` / ` (Imported N)` | 新增，不改现有 |
| 导入 name 与现有同名，policy=skip | 跳过 | 不新增，计入 skippedCount |
| 导入 endpoint 已存在但 name 不冲突 | 仅标记 endpointConflict warning | 仍可新增（可不同 key/模型） |
| 导入含 keychainAccount/id/key | 忽略未知/禁止字段；只按 PortableProfile 解析（allowlist 解码） | 绝不导入 id/key/Keychain |
| 导出/导入文件存在目标 | export overwrite=false | `output-exists`，不覆盖 |
| 导入 apply | 不读写 Keychain / 不联网 / 不改 activeProfileID | 只新增 profile 记录 |

### 3.4 UI 线框

```
┌─ Model Services ───────────────────────────────────────────────┐
│ Each service carries its own endpoint, model, headers and key. │
│                                   [Import Profiles…] [Export…] │
│ ● OpenAI  api.openai.com · gpt-4o                Key saved     │
│ ○ My GW   gw.corp.local · qwen3                  No key        │
│ + Add Custom Service                                           │
└────────────────────────────────────────────────────────────────┘

┌─ Import Model Profiles ───────────────────────────────────────┐
│ model-profiles.json · 2 profiles · 1 sensitive header stripped│
│ [ ] My GW        gw.corp.local · qwen3     Rename (name exists)│
│ [ ] Team API     api.example.com · gpt-4o  Ready              │
│ Conflict policy: (•) Rename duplicates  ( ) Skip duplicates   │
│                                         [Cancel] [Import]     │
└───────────────────────────────────────────────────────────────┘
```

### 3.5 性能与安全预算

- parse/validate/preview ≤1MB、50 profiles，纯内存 <50ms；不访问 Keychain/网络；不把 key/headers 敏感值写日志、错误或桥返回。
- 导出文件仅白名单字段；服务层写文件用临时文件+原子替换；导入不覆盖现有数据，失败零写入；JSON 解析对字段长度/数量有界，避免 DoS。

### 3.6 实现拆解与验收矩阵

- **Core/Service/UI**：`ModelProfilePortableCore.swift`、`ModelProfilePortableService.swift`、`ModelProfileImportSheet.swift`、`AgentSettingsSection.swift`、fixture、`tests/run.sh` SOURCES；**桥/文档** `AutomationServer.swift`、`docs/BRIDGE.md`、`docs/ARCHITECTURE-DECISIONS.md`。
- **Harness（目标 ≥18）**：敏感 header 过滤全名单/大小写/下划线变体；导出白名单不含 id/keychainAccount/key；`makePack` 含内置开关；parse schema/大小/数量/非法端点/非法字段/空包；preview name/endpoint 冲突；apply rename/skip 命名唯一性与批内冲突；roundtrip 字段一致；headers 导入二次过滤；无 Keychain/网络调用路径（Core 无 import Security/WebKit）。
- **定向 E2E `model-profile-portable`（目标 ≥18）**：创建带 key 与敏感 header 的自定义档案 → 导出到临时文件 → 断言文件不含 key/Authorization/id/keychainAccount、含普通 header、strippedHeaderCount；导出目标已存在拒绝、overwrite 可写；导入 preview 不新增档案、返回冲突和 stripped；apply rename 新增新 id/新 keychainAccount/无 key、active 不变；apply skip 不新增；非法/超限/错 schema 报稳定码；重复导入不重复/不覆盖；重启封闭实例后导入档案仍在；`modelprofileimport` 快照 PNG；无新工具名。
- **回归**：`model-pin`、`memory-profile`、`backup`、`sync-agent-prefs`（如适用；按 `--list` 复核）。
- **DoD**：导出文件无任何密钥/敏感头值；现有档案、Keychain、activeProfileID 不变；三语/AX/文档/快照。

### 3.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 敏感头/Key 泄漏进包 | Core 白名单 + 敏感名过滤 + 导出不读 Keychain；E2E 哨兵 key/header 断言；单元测试覆盖大小写/下划线 |
| 导入覆盖现有配置 | 只 append 新 id；默认 rename/skip；不写 active；不调用 addProfile 可能覆盖同名检查 |
| 恶意 JSON/超大文件 | ≤1MB、数量/字段上限、严格 schema/URL 校验；失败不写 |
| 旧/未来 schema | 明确 unsupported-schema；可选字段 decodeIfPresent；后续 bump schema 扩展 |

### 3.8 依赖与顺序

- 无前置依赖；批次 B；独立 commit；不改同步模型/备份域（避免服务端白名单）。

---

## 4. ③ 融合 F-10：DPP 适配包更新前快照与回滚（M）

### 4.1 用户场景与现状依据

**用户场景**：用户导入/更新社区 DPP 适配包后，站点改版导致新版本解析出错、动作点不到；现在只能手工找旧文件或删掉重装（若没有本地旧文件就回不去）。更新检查只提示有新版，安装直接覆盖；下载规则微调虽有单独备份目录，但导入/草稿更新没有通用历史/回滚入口。

**当前源码核实（2026-12-18，main `6d9b0ef7`）**：
- `DPPAdapterStore` 有 `downloadBackupDirectory`（`StorageRoot/dpp-adapter-backups`），但只被 `refineDownloadRules` 使用（`DPPAdapterStore.swift:285-314`）；`persist` 直接 `enriched.write(to: target, options:.atomic)` 覆盖已有适配器（`:404-424`）；`importFile`/`installFromURL` 调 `persist`（`:426-472`）；`saveDraft` 直接写 `target` 无备份（`:509-522`）；`remove` 直接删文件（`:525-534`）。
- `ImportError` 提供 invalid/notFound/checksumMismatch/needsConfirmation/unsignedRemote/invalidSignature/untrustedKey/versionPinned（`:560-593`）；`inspect`/`enforcePin` 已有（`:380-402,496-503`）。
- 设置页有导入/导出/URL 安装/Install Update（`DPPSettingsSection.swift:476-560`），无适配器版本历史/回滚 UI；无桥端点（`AutomationServer.swift` 仅有 `/dpp/adapters*` 的原有 CRUD/supply/update-monitor）。
- 更新检查只通知不安装（`DPPAdapterUpdates.swift:8-58`、`DPPAdapterUpdateMonitor.swift`）；安装仍走显式动作。

### 4.2 设计契约

**新增 `Features/Agent/PageProtocol/DPPAdapterHistoryCore.swift`（Foundation-only，进 `tests/run.sh`）**：
- 常量：`schemaVersion = 1`、`maxHistory = 8`、`maxEntryBytes = 2_000_000`；`entryID(date:uuid:) = "backup-<UTC yyyyMMdd-HHmmss-SSS>-<uuid8>"`；`validateEntryID`（固定长度/前缀/时间/8 位 hex）、`parseDate`、`pruned(entries:keep:)`（按日期/id 新→旧保留最新，返回应删旧 id 升序）、`validateRelative`（name/entry 安全）。
- `Manifest: Codable, Equatable, Sendable`：`schemaVersion`、`adapterName`、`savedAt`、`reason: String`（`update`/`draft-replace`/`pre-restore`）、`adapterVersion: Int?`、`packageHash: String`、`bytes: Int`、`sourceFile: String`、`valid: Bool?`（仅列表展示用、不持久化无效）。手写 `decodeIfPresent` 兼容可选字段。
- `struct EntryInfo: Equatable, Sendable`：`id`、`savedAt`、`reason`、`adapterVersion: Int?`、`bytes`、`packageHash`、`valid`、`invalidReason: String?`。

**新增 `Features/Agent/PageProtocol/DPPAdapterHistoryStore.swift`（`@MainActor enum` 或 service）**：
- 目录：`StorageRoot.directory/dpp-adapter-history/<sanitizedName>/<entryID>/{manifest.json,adapter.json}`；`sanitized` 只允许安全 basename（`FilePathing.sanitizeFileName` 或 Core validate）；临时目录写后 `replaceItemAt`/move 到 entry 目录。
- `snapshotBeforeReplace(adapterName: String, reason: String) -> Result<URL?, DPPAdapterHistoryError>`：若目标文件不存在返回 `.success(nil)`（新装无需快照）；读取原始文件（≤2MB），计算 SHA-256，构造 Manifest（version 从解码 adapter 取，packageHash 存实际字节摘要），写 entry；失败返回 `backup-failed` 且**不覆盖目标**（调用方 abort）；成功后 `prune(adapterName)`（保留 8 份，删除最旧）。
- 接入 `DPPAdapterStore.persist`（覆盖已有且 `preview.isUpdate` 时调用，reason=`update`）、`saveDraft`（目标已存在时调用，reason=`draft-replace`）、并将 `snapshotBeforeReplace` 失败包装为 `ImportError.backupFailed(String)`（新增 case，errorDescription 稳定）；`refineDownloadRules` 不改。`remove(name)` 清理 `dpp-adapter-history/<safeName>/`。
- `history(adapterName:) -> [String:Any]`：解码/读取每个 entry 的 manifest + adapter.json，校验 hash/bytes/`DPPAdapter.decode`/name 一致，标记 `valid`；损坏条目不删除、标记 `invalid`；返回 `{ok,name,entries:[EntryInfo...],invalidCount}`；按 savedAt 新→旧。
- `restore(adapterName:, entryID:, confirm:) -> [String:Any]`：
  1. `confirm == true` 否则 `confirm-required`；validate entryID，加载并校验 manifest+adapter bytes+hash+decode/name；失败对应 `invalid-backup`；
  2. 若存在当前适配器快照 `pre-restore`（失败则 `backup-failed` abort）；若当前不存在则无当前快照；
  3. 检查 `DPPAdapterTrustStore.shared.pinnedVersion(adapter: name)`：若存在且 restored.version 非 nil 且 <= pinned? 采用与 `enforcePin` 一致语义（还原到旧版不应绕过 pin）→ `version-pinned`；
  4. 写回 `DPPAdapters/<fileName>.json`（atomic replace；目标文件名沿用 store `fileNames[name]` 或 `<name>.json`）；成功后 `disabled.insert(name)`、清 `autoDisabled`/health 计数（使显式启用可用），持久化 disabled 偏好，`reload()`（通知打开页面重解析）；
  5. 被选历史条目保留；返回 `{ok:true, restored:true, name, historyID, version:Int?, needsEnable:true}`。
  错误码：`adapter-not-found`、`history-not-found`、`invalid-input`、`confirm-required`、`invalid-backup`、`version-pinned`、`backup-failed`、`write-failed`。
- **桥**：`GET /dpp/adapters/history?name=<adapter>` → history payload；`POST /dpp/adapters/history/restore` `{name, id, confirm:true}` → restore payload；`ep`/`docs/BRIDGE.md` 同步；不新增 Agent 工具。

**UI**：
- `DPPSettingsSection` 每个适配器行/详情增加 `Version History…` 按钮（或现有操作菜单入口；AX `dpp.adapter.history.<name>`），打开 `DPPAdapterHistorySheet(adapterName:)`。
- 新 `DPPAdapterHistorySheet`：标题 adapter name；当前状态（enabled/disabled）；历史列表每行日期、`vN` / unversioned、reason、sha 前 8 位、大小、valid；有效行 `Restore…` 按钮（确认弹窗说明“回滚后默认禁用，需启用”），无效行标 `Invalid backup` 不可恢复；空占位；`Refresh`/`Close`；错误消息；AX `dpp.adapter.history.sheet`、`dpp.adapter.history.restore.<id>`、`dpp.adapter.history.list`；三语本地化。
- 离屏夹具 `DPPAdapterHistoryFixtureView`：固定 3 条（update v2→v1、draft-replace、invalid）在 init 备好，注册 `/panel/snapshot?name=dppadapterhistory`。

### 4.3 真值表与错误码

| 操作/条件 | 快照/结果 |
|---|---|
| 导入/URL 更新覆盖已有 adapter | 写前 `update` 快照；失败 abort 保留原包 |
| `saveDraft` 新建 | 无旧包，不快照 |
| `saveDraft` 覆盖已有 | 写前 `draft-replace` 快照；失败 abort |
| 修复/微调下载规则 `refineDownloadRules` | 保留既有 `dpp-adapter-backups` 行为，不进新历史 |
| 回滚确认且条目有效、pin 允许 | 当前快照 `pre-restore` → 原子写旧包 → 默认 disabled → reload；旧条目保留 |
| 回滚条目损坏/hash 不符/decode 失败 | `invalid-backup`，不改当前/不写回 |
| 回滚违反 pin | `version-pinned`，不改当前 |
| 快照写入失败 | `backup-failed`，原包不替换 |
| 历史 >8 条 | 剪除最旧（含 pre-restore 后仍保 8） |
| 删除适配器 | 删除 adapter 文件 + 该适配器历史目录 |

### 4.4 UI 线框

```
┌─ Adapters ──────────────────────────────────────────────────────┐
│ Discourse (v2)  · enabled   [Edit] [Export] [Version History…]   │
│ Juejin (v1)     · disabled  [...] [Install Update]             │
└─────────────────────────────────────────────────────────────────┘

┌─ Adapter History — Discourse ──────────────────────────────────┐
│ Current: v2 · enabled                                          │
│ [12-18 15:40] v2 → backup  update          9f3a1c2d · 18 KB    │
│ [12-18 14:05] v1  backup  pre-restore? ...       [Restore…]    │
│ [12-18 12:10] invalid backup  hash mismatch                     │
│                                              [Refresh] [Close] │
└────────────────────────────────────────────────────────────────┘
```

### 4.5 性能与安全预算

- 适配包 ≤2MB；快照/校验 <20ms；历史最多 8 × ~2MB = 16MB/adapter，读写 atomic；列表仅解码 8 个 JSON；无网络。
- 历史只保存本地声明式 JSON，不执行任何内容；回滚不绕过 `DPPAdapter.decode`/校验/信任 pin；回滚默认禁用避免坏包自动生效；不记录 secrets（适配包本身不含密钥；仍避免日志输出内容）。

### 4.6 实现拆解与验收矩阵

- **Core/Service/UI**：`DPPAdapterHistoryCore.swift`、`DPPAdapterHistoryStore.swift`、`DPPAdapterStore.swift`（persist/saveDraft/remove + new ImportError case）、`DPPAdapterHistorySheet.swift` + fixture、`DPPSettingsSection.swift`；**桥/文档** `AutomationServer.swift`、`docs/BRIDGE.md`、`docs/ARCHITECTURE-DECISIONS.md`、`tests/run.sh` SOURCES。
- **Harness（目标 ≥14）**：entryID 合法/非法/日期 roundtrip；pruned 8 条顺序/边界；manifest 编解码可选字段/旧缺省；相对路径/名称安全；hash 校验；损坏 manifest decode 返回 nil；valid/invalid 分类纯逻辑。
- **定向 E2E `dpp-adapter-history`（目标 ≥16）**：本地导入 v1 → 导入 v2（confirm）产生 update 历史 v1；断言 v1 快照 manifest/hash；history 桥列出有效条目；缺少 confirm 拒绝；restore v1 成功、当前内容回 v1、默认 disabled、enable 后生效；restore 后 history 保留并被 pre-restore 保护；无效/篡改快照 `invalid-backup` 且当前不变；pin 高版本时 `version-pinned`；saveDraft 覆盖产生 draft-replace 快照；超过 8 条剪枝；remove 清历史；`dppadapterhistory` 快照 PNG。
- **回归**：`dpp-adapter`、`dpp-adapter-health`、`dpp-adapter-signing`、`dpp-update-monitor`、`dpp-consistency`（按 `--list` 复核）。
- **DoD**：上述通过；未签名/URL 规则不放宽；无新工具名；三语/AX/文档/快照。

### 4.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 快照写失败却覆盖旧包 | 写前同步快照失败即 abort `backup-failed`，原目标不动 |
| 回滚旧包绕过 pin/签名 | 回滚校验 decode/hash/name/pin；不绕过 pin；保留签名包原始字节；默认 disabled 需显式启用 |
| 历史膨胀/损坏 | 8 条上限；无效条目只标不恢复；remove 清历史 |
| 与下载规则备份目录冲突 | 使用独立 `dpp-adapter-history`，保留 `dpp-adapter-backups` 原语义 |

### 4.8 依赖与顺序

- 无前置依赖；批次 B（与 B-10/A-10 并行）；独立 commit；可复用 v0.9.37 F-09 导出包结构风格但独立格式。

---

## 5. ④ 自动化 W-11：待跑队列手动排序与优先级唤醒（M）

### 5.1 用户场景与现状依据

**用户场景**：队列里同时有多个待跑/等待槽位的后台任务时，用户想把某个任务提前或置顶；当前 UI 只能取消/暂停，不能调整顺序。另外，`ordered()` 按 priority 排序但 `waitForSlot` 等待者按注册顺序唤醒，高优先级/手动置顶的等待任务可能被后注册的低优先级任务先启动，队列显示优先级与实际启动不一致。

**当前源码核实（2026-12-18，main `6d9b0ef7`）**：
- `ResidentQueueStore.Entry` 有 `priority: Int`、`enqueuedAt`（`ResidentQueueStore.swift:25-36`）；`ordered()` 按 priority 升序、enqueuedAt、id（`:167-176`）；没有修改 priority/重排方法；`statusRows` 计算 position（`:303-333`）。
- `BackgroundAgentRunner.waitForSlot(queueID:)` 把 `QueueWaiter(id, queueID, continuation)` append 到 waiters（`BackgroundAgentRunner.swift:85-111`）；`wakeQueueWaiters` 直接按 `waiters` 数组顺序遍历并 resume（`:115-145`），未按 `ResidentQueueStore.ordered()` 位置排序。
- `ResidentQueueRowsView` 只显示 `#position`/`p<priority>` 和 Cancel；无排序按钮（`ResidentQueueSectionView.swift:4-102`）；`JobsPanel` 只传 rows/cancel/clear/pause（`JobsPanel.swift:126-150`）；桥 `AutomationServer+ResidentQueue.swift:6-38` 只有 payload/pause/cancel/debug；无 reorder 端点。

### 5.2 设计契约

**新增 `Features/Jobs/ResidentQueueOrderCore.swift`（Foundation-only，进 `tests/run.sh`）**：
- `enum MoveDirection: String, Codable, Equatable, Sendable { case up, down, top, bottom }`。
- `struct Item: Equatable, Sendable { var id: UUID; var priority: Int; var enqueuedAt: Date }`。
- `enum MoveError: String, Error, Equatable, Sendable { case invalidInput = "invalid-input", entryNotFound = "entry-not-found", entryRunning = "entry-running", claimActive = "claim-active" }`。
- `static func ordered(_ items: [Item]) -> [Item]`：完全复现 `ResidentQueueStore.ordered()` 排序（priority 升、enqueuedAt 升、id uuidString 升）。
- `static func moved(_ items: [Item], id: UUID, direction: MoveDirection, locked: Set<UUID> = []) -> Result<[UUID: Int], MoveError>`：
  - id 不存在 → `.entryNotFound`；`locked.contains(id)` → `.claimActive`（由 Store 先按 claim 判断具体 `entry-running`/`claim-active` 后传入或直接返回对应错误，Core 可接受 `lockCodes: [UUID:String]` 更精确）；为保持纯逻辑简单：`moved(items, id, direction, denied: [UUID: String] = [:])`；若 denied[id] 返回对应 error（未知 error 归 claimActive）。
  - 按 ordered 排序；找 idx；目标索引：up max(0,idx-1)、down min(n-1,idx+1)、top 0、bottom n-1；移除插入；返回新顺序上每个 id 的 priority = index（0…n-1）；若目标==idx 返回当前 index 映射不变。
- `static func wakeOrder(waiters: [WaiterKey], entries: [Item]) -> [WaiterKey]`? WaiterKey 有 `id: UUID`（waiter id）、`queueID: UUID?`、`seq: Int`；排序：有 queueID 且存在对应 entry 的按 queue position 升序、同位置按 seq；已不在 entries 的（将返回 false）放最前按 seq 清理；无 queueID 的按 seq 排在队列入列等待者之后；返回排序后列表。`BackgroundAgentRunner.wakeQueueWaiters` 用此顺序遍历（仍需保留 `startDecision` 对运行中槽位判断与 wake start count 逻辑；等待者队列保持剩余顺序稳定）。

**`ResidentQueueStore` 扩展**：
- `func reorder(id: UUID, direction: ResidentQueueOrderCore.MoveDirection) -> Result<Void, ResidentQueueOrderCore.MoveError>`：
  - 找 entry 否则 `entryNotFound`；
  - 计算 claim/cancel 语义：`ResidentQueueControlCore.cancelDecision(claim: now:bootID:)`；denied → 对应 `.entryRunning` / `.claimActive`；
  - 构造 items（含所有 entries）；Core.moved(items,id,direction, denied for locked? only id lock matters); 成功把返回 priority 映射写回 `entries`（保留其它字段/enqueuedAt）；`persist()`；`objectWillChange.send()`（@Published entries 赋值触发）；不改变 claims/暂停/等待者；
  - 重新排序后若 runner 正在等槽位，无需唤醒（没有槽位变化），但若将来有 waiters 重新 wake 将按新顺序；可在成功后对 `ResidentQueueStore.shared` 已发布触发 UI。
- `ordered()` 仍用现有比较（与 Core 一致；测试锁定两者同序）。
- `BackgroundAgentRunner.wakeQueueWaiters`：构造 `WaiterKey` 对应现有 waiters，调用 `ResidentQueueOrderCore.wakeOrder`，按排序结果处理；保留一次性 resume、取消/移除检测与 `runningCount + resumeStartCount` 容量判断；不改变暂停/禁用语义；新增 tests。
- **桥**：`POST /resident/queue/reorder` `{id, direction: up|down|top|bottom}` → 成功 `{ok:true,id,direction,priority,items:...statusRows}`；失败 `{ok:false,code,error}`；`ep` / `docs/BRIDGE.md`；不返回 prompt 文本。

**UI**：
- `ResidentQueueRowsView` 每个可取消/queued 行增加排序控件：`↑`/`↓`（以及上下文/长按？简单做法：行上提供 up/down 小按钮 + 行首“置顶”按钮或菜单 `Move Up / Move Down / Move to Top / Move to Bottom` 4 项 Menu）。设计用一行 trailing `Menu`（ellipsis.circle）含 Move to Top/Up/Down/Bottom + Cancel；或直接四个小按钮；为紧凑用 `Menu`（AX `jobs.queue.reorder.<uuid>`）；running/claimed 行禁用；回调 `onReorder: (UUID, MoveDirection)`。
- `JobsPanel` 新增 `onReorder` 调用 `queueStore.reorder(id:direction:)`，失败设置 `queueNote=error.rawValue`；刷新 rows；行位置更新。
- 新 fixture 或扩展 `residentqueue`：新增 `ResidentQueueOrderFixtureView`（固定 3 行带 Move 菜单/按钮与位置），注册 `/panel/snapshot?name=residentqueueorder`；保留 `residentqueue` 原 fixture 不变（避免旧快照回归）。
- 三语本地化 + AX id；不改变暂停/取消按钮。

### 5.3 状态与真值表

| 当前条目状态 | 允许排序 | 结果/错误 |
|---|---|---|
| queued 无 claim | 是 | 新顺序写回，priority 0..N-1，持久化 |
| 已到顶/到底再移 | 是（no-op） | 顺序不变，返回 ok |
| claimed 未过期（非 running） | 否 | `claim-active`，顺序不变 |
| running（claim.state=running） | 否 | `entry-running`，顺序不变 |
| 已有 stale claim | 可移动？按 cancelDecision allowed(stale) → 允许 | 允许重排（不动 claim），或按实现选择仅 `claim == nil` 可移动；采用 cancelDecision：stale claim 允许，active 拒绝 |
| 条目不存在 | 否 | `entry-not-found` |
| 方向非法/参数坏 | 否 | `invalid-input` |
| wakeQueueWaiters 多等待者 | — | 有 queueID 按 ordered 位置升序唤醒；同位置按注册 seq；无 queueID 排最后；条目已删的 waiters 优先收到 false 清理 |
| 暂停/禁用/槽位不足 | — | 仍走 startDecision 等待，不启动；排序不触发额外启动 |

### 5.4 UI 线框

```
┌─ Waiting Queue 3/50  Paused  [Resume Queue] [Clear queued] ────┐
│ #1  Background: research · scheduled · p0  [Cancel] [⋯]        │
│ #2  Background: weekly   · scheduled · p1  [Cancel] [⋯]        │
│ #3  Background: publish  · background · p2 [Cancel] [⋯]        │
└────────────────────────────────────────────────────────────────┘
  ⋯ menu: Move to Top / Move Up / Move Down / Move to Bottom
```

### 5.5 性能与安全预算

- 队列 N≤50；排序/映射 O(N log N) 与持久化 JSON 极小，<5ms；无网络/文件 IO 除既有 `persist()`；等待者排序 O(W log W)（W 并发等待数很小）。
- 只改 priority/顺序，不改变条目内容/标题/prompt/claim/暂停；桥不回显 prompt（复用 `statusRows`）；不新增线程/任务。

### 5.6 实现拆解与验收矩阵

- **Core/Service/UI**：`ResidentQueueOrderCore.swift`、`ResidentQueueStore.swift`、`BackgroundAgentRunner.swift`、`ResidentQueueSectionView.swift`、`JobsPanel.swift`、fixture、`tests/run.sh` SOURCES；**桥/文档** `AutomationServer+ResidentQueue.swift`、`AutomationServer.swift`、`docs/BRIDGE.md`、`docs/ARCHITECTURE-DECISIONS.md`。
- **Harness（目标 ≥12）**：ordered 与 store 排序一致；up/down/top/bottom 边界/clamp/no-op；重复 priority/enqueuedAt 的 tie-break；locked/denied 错误；新 priority 唯一连续 0..N-1；wakeOrder 排序/已删条目清理/无 queueID 位置；持久化 roundtrip。
- **定向 E2E `resident-queue-order`（目标 ≥14）**：通过 DEBUG `/resident/queue/simulate`/debug 写入多条队列条目 → `GET /resident/queue` 初始位置/priority → reorder up/down/top/bottom 后位置/priority 变化且 `items` 无 prompt 泄漏 → 对 running/active claim 记录 reorder 拒绝且顺序不变 → 重启封闭实例顺序保持（或 queue JSON 持久化）→ 暂停状态/取消/清空仍正常 → `residentqueueorder` 快照 PNG；回归 `resident-queue-control`、`resident-queue-pause`、`resident-queue-takeover`。
- **DoD**：无回归；等待者按顺序唤醒有 harness + `resident-queue-pause`/`resident` 回归验证；三语/AX/文档/快照。

### 5.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 重排改变 priority 语义导致显示突兀 | 明确 priority 重写为当前顺序 0..N-1；UI 同时显示 `#position`；文档记录；可在后续增加“保留原始优先级”模式 |
| 移动运行中/已 claim 条目 | Store 用 cancelDecision 拒绝，Core 也提供 denied 检查 |
| 唤醒顺序改动引发重复/不唤醒 | 仅改变 waiter 遍历顺序，保留一次性 resume、取消检测、容量计数；回归 `resident`/pause/cancel |
| 队列 JSON 旧条目无异常 | Entry 字段不变（只改 priority 值）；旧 JSON 正常解码 |

### 5.8 依赖与顺序

- 依赖 W-10 `waitForSlot`/waiters（已发版）；批次 C；独立 commit；不改 claim/cancel 真值表。

---

## 6. ⑤ VideoPro V-11：缺失素材批量重链预检与应用（M–L）

### 6.1 用户场景与现状依据

**用户场景**：用户把视频工程和素材文件夹一起搬到外置盘/新 Mac 后，素材池里多个素材显示 Missing。当前只能对每个素材右键 `Relink…` 手动找一次；素材多/子目录多时非常费时，且同名文件可能选错。需要选一个目录批量扫描，按文件名/大小/元数据找出候选，列出唯一匹配、多个候选（让用户选）和仍缺失；预览确认后一次应用，保留剪辑时间/特效/转场，并可撤销。

**当前源码核实（2026-12-18，main `6d9b0ef7`）**：
- `SourceMedia` 含 `url/duration/hasVideo/resolution/displayResolution/frameRate/isStill/isMissing`（`VideoEditorStore.swift:107-123`），无文件大小字段；`TimelineCore.SourceRef` 字段见 `TimelineCore.swift:576-588`。
- `rebuildSources` 用 `FileManager.fileExists` 设置 `isMissing`（`VideoEditorStore.swift:1432-1443`）；`relinkSource(_:to:)` 更新单素材与所有匹配旧路径的 clip `sourceURL`，并 `scheduleDraftSave()`，但不 push undo（`:1479-1496`）；素材池单条 `Relink…` 菜单 `NSOpenPanel`（`MultiTrackEditorView.swift:569-600,628-636`）；无批量扫描/预览代码/桥端点。

### 6.2 设计契约

**数据模型（Minor Optional 兼容）**：
- `TimelineCore.SourceRef` 与 `VideoEditorStore.SourceMedia` 增 `fileSizeBytes: Int64?`（手写 `decodeIfPresent`/encodeIfPresent；旧工程/旧 `.dtlpack` 缺键=nil；`SourceMedia` 新探测/添加时填 `FileManager` 文件大小；`syncProjectSources` 写入；`rebuildSources` 读取）。
- `VideoProjectPackCore` 的引用收集/映射不依赖该字段但原样保留 project.dtl 字节；确保不改变既有 V-10 校验/测试（旧工程输出无新增键? 对已保存 SourceRef 会新增 optional? 若值 nil，`encodeIfPresent` 省略以保持旧输出）。

**新增 `Features/VideoPro/VideoMediaRelinkCore.swift`（Foundation-only，进 `tests/run.sh`）**：
- 常量：`maxScanDepth = 4`、`maxCandidates = 3000`、`maxAmbiguousCandidates = 12`、`durationToleranceSeconds = 0.5`。
- `enum Kind: String { image, video, audio, unknown }`；`struct Request { id: UUID; originalPath: String; displayName: String; duration: Double; hasVideo: Bool; isStill: Bool; width: Double?; height: Double?; fileSizeBytes: Int64? }`。
- `struct Candidate { path: String; name: String; kind: Kind; fileSizeBytes: Int64?; duration: Double?; width: Double?; height: Double?; readable: Bool }`（Service 填充 probe 信息；Core 仅判定）。
- `enum MatchStatus: String { matched, ambiguous, missing, unreadable }`；`enum MatchReason: String { sameNameSize = "same-name+size", sameNameMetadata = "same-name+metadata", sameName = "same-name" }`；`struct Match { id, originalPath, status, reason?, candidatePath?, candidates:[Candidate] }`。
- `static func normalizeName(_:) -> String`（lastPathComponent lowercased，可标准化 Unicode）；`static func match(request:, candidates:) -> Match`：
  1. 按 normalizeName 相同过滤候选（排除 !readable → 若唯一同名但不可读 → unreadable）；
  2. 若同名多个：若有 request.fileSizeBytes → 保留候选 fileSizeBytes 相同者（unknown size 排除）；若剩 1 → matched `sameNameSize`；若仍 >1 → 再按 kind 兼容（isStill/image vs hasVideo/video/audio）与 duration（若均非 nil 且差 ≤0.5s）和 width/height（若均有且相等）过滤；剩 1 → matched `sameNameMetadata`；剩 >1 → ambiguous 返回最多 12 个；剩 0 → missing（或无同名时 missing）；
  3. 若同名仅 1：若 request.fileSizeBytes 非 nil 且 candidate size 非 nil 且不等 → 不算匹配（missing）；若 kind 不兼容 → missing/unreadable；否则 matched `sameName`（若 size 相等可记 sameNameSize? 简单：size known equal → sameNameSize else sameName）；
  4. 不跨名称模糊匹配；没有候选 → missing；若同名候选全部不可读 → unreadable。
- Match result pure; no file IO.

**新增 `Features/VideoPro/VideoMediaRelinkService.swift`（nonisolated/MainActor 协调）**：
- `scan(folder: String, requests: [Request]) -> [String:Any]`：`folder` 标准化、存在且为目录（否则 `invalid-input`/`folder-not-found`）；后台 detached 递归枚举（深度≤4，跳过隐藏文件和符号链接、只普通文件，最多 3000 个；超过设 `truncated:true` 并保留前 3000? 按稳定路径排序后截断）；按 normalizeName 建索引；只为每个缺失请求收集同名候选；必要时 probe 候选（`kind` 由扩展名/ImageIO/AVFoundation；duration/width/height 对 video/audio/image 进行，失败标记 unreadable；`isStill` 用 `VideoEditorStore.isImageURL` 纯 helper 或 Core 扩展/Uti）；返回 `{ok:true,folder,scannedCount,truncated,missingCount,items:[{id, originalPath, displayName,status,reason?,candidatePath?,candidates:[...]}]}`；不修改 store/文件；整体可取消（Task cancellation 返回 `cancelled`）。
- `apply(mappings: [[String: String]], store: VideoEditorStore) -> [String:Any]`（MainActor）：
  - 校验每个 `{id, newPath}`：id 必须是当前 `sources` 中 `isMissing` 的 SourceMedia；newPath 存在/非目录/非符号链接/普通可读；kind 与 source（image/video/audio）兼容；若 `source.fileSizeBytes != nil` 则新文件大小必须相等；同一 newPath 不得映射多个 source；不合法返回 `candidate-missing`/`candidate-invalid`/`size-mismatch`/`not-media`/`source-not-found`/`source-not-missing` 且整个 apply 零修改（先全量校验再应用）。
  - 用新方法 `store.applyBatchRelink(_ mappings: [UUID: URL]) -> Int`：构造一次 `updated = project`，替换每个 source id 对应 `sources[index].url`、`isMissing=false`、`fileSizeBytes` 更新为新文件大小（`SourceMedia` id 需保持？`SourceMedia.id` 是 `let id = UUID()` 每次初始化新值！当前 `relinkSource` 用新的 SourceMedia 替换会生成新 id；但 clips 只引用 path。为了保持 source id 稳定，应改造 SourceMedia.id 为可传入或 var；或设计 `SourceMedia` add `var fileSizeBytes` and `var url` mutable? Currently `let id = UUID(); let url`, `let duration` etc. We can add `var url: URL`? Plan should specify modify `SourceMedia` to allow updating URL while preserving id? Need check if id used in UI/source row; better preserve id. We can add `var fileSizeBytes: Int64?` and change `let url` to `var url`? That is source change; plan can say make `url`/`isMissing`/`fileSizeBytes` updatable or add `SourceMedia.replacing(url:)` preserving id; simpler in plan: add `var fileSizeBytes` and `func updated(url:)` copy retaining id? Since struct has `let id = UUID()`, a memberwise copy impossible with let default? Actually `let id = UUID()` is not in memberwise init? Struct with `let id = UUID()` can still initialize? `SourceMedia(url:...)` synthesized init has no id parameter and generates new id. We can change to `let id: UUID` with init(id: UUID = UUID(), ...) and update; plan specify preserve id across relink. Good.)
  - Update all clips `sourceURL` matching old source URL path to newURL across tracks; keep clip timing/effects; update `project.sources = sources.map` via Serialize; preserve source list order/id; call `commit(updated)` once pushUndo (one undo step) and scheduleDraftSave; return `{ok, appliedCount, sources:...}`; no file mutation.
  - Existing single `relinkSource` can delegate to same path preserving id/undo? Careful existing tests might expect behavior; plan says keep single relink UI contract and ensure same id-preserving/undo behavior if feasible; or keep single untouched but use shared helper for batch. We'll specify batch uses `applyBatchRelink`; single may be refactored to use it with one mapping (behavior improvement note).
- **UI**：
  - `MultiTrackEditorView.sourcePool` header (where filter/search is) add `Relink Missing (N)…` button when `store.sources.contains(where: \.isMissing)`; opens `VideoBulkRelinkSheet(store: store)`.
  - `VideoBulkRelinkSheet`: choose folder button/path field (`Choose Folder…`), scan button; states idle/scanning/result; result summary matched/ambiguous/missing; rows grouped: matched (checkbox checked default, candidate path), ambiguous (Picker candidate list), missing/unreadable (info, no apply); apply button `Apply Selected` (disabled if none); progress; errors; accessibility IDs `video.relink.sheet`, `video.relink.chooseFolder`, `video.relink.scan`, `video.relink.apply`, `video.relink.row.<id>`; three-language.
  - Stage offscreen fixture `VideoRelinkFixtureView` with fixed preview (1 matched, 1 ambiguous, 1 missing) in init; register `/panel/snapshot?name=videorelink`.
- **桥（`AutomationServer.swift` ep/docs/BRIDGE）**：
  - `POST /video/project/relink/preview` `{folder, session?:uuid, file?:string}` → resolves `VideoEditorStore.resolve(body)`; syncs sources? source requests from store.sources where isMissing; calls scan off-main; returns payload.
  - `POST /video/project/relink/apply` `{mappings:[{id,newPath}], session?, file?}` → resolve store; await apply (validation on main, applies one commit); returns `{ok, appliedCount, sources:...}` or stable error.
  - Error codes: `invalid-input`, `no-session`, `folder-not-found`, `not-directory`, `scan-failed`, `cancelled`, `source-not-found`, `source-not-missing`, `candidate-missing`, `candidate-invalid`, `size-mismatch`, `not-media`, `mapping-conflict`, `write-failed`.
  - No new agent tool names; scripts/targeted; snapshot.

### 6.3 真值表

| 请求源 & 候选 | 规则 | status/结果 |
|---|---|---|
| 源文件已存在（isMissing=false） | 不在 missing 列表 | 不参与 preview/apply（`source-not-missing` if apply） |
| 目录无同名候选 | — | `missing` |
| 唯一同名，大小一致（有 size）或大小未知 | 类型兼容、可读 | `matched`（same-name+size / same-name） |
| 唯一同名，已知大小不同 | — | `missing`（不匹配） |
| 多个同名，仅一个 size 等于源 size | 过滤后唯一 | `matched` `same-name+size` |
| 多个同名，size 都相同，唯一种类型/时长/宽高匹配 | 过滤后唯一 | `matched` `same-name+metadata` |
| 多个同名仍多个候选 | — | `ambiguous` + candidates（最多 12） |
| 同名候选全部不可读/类型不符 | — | `unreadable`/`missing` |
| apply 映射含不存在/非缺失 source / 重叠路径 / 目标缺失/目录/符号链接 / 大小不符 / 类型不符 | 全量预检任一项失败 | 整个 apply 拒绝，零修改 |
| apply 全部合法 N 条 | 一次 commit pushUndo + draft save | `appliedCount=N`，sources 保留 id/顺序，clips 旧 path 全部更新，时间/特效不变 |
| 扫描超 3000 文件/超深 | 截断并 `truncated:true`，只扫前 3000 | preview 仍可用，UI 提示可能漏项 |

### 6.4 UI 线框

```
Media Pool: [🔍 Filter media…] [Relink Missing (3)…]
┌─ Relink Missing Media ─────────────────────────────────────────┐
│ Folder: /Volumes/Backup/ProjectMedia     [Choose Folder…] [Scan]│
│ Scanned 128 files (truncated: no)                              │
│ ✓ clip-a.mp4  →  …/ProjectMedia/clip-a.mp4  same-name+size     │
│ ? clip-b.mov  →  (2 candidates) [ …/a/clip-b.mov ▾ ]           │
│ ✗ clip-c.wav  →  Not found                                     │
│                                             [Cancel] [Apply (2)]│
└────────────────────────────────────────────────────────────────┘
```

### 6.5 性能与安全预算

- 扫描 detached；限制深度 4/文件 3000；按文件名索引仅 stat/目录项，不读大文件内容；仅对同名多候选做轻量 probe（最多每候选一次，可取消；超出候选列表 12 个展示）；不计算整视频 SHA-256。典型 1000 文件扫描 <2s（APFS/SSD），UI 不阻塞。
- 预览/扫描只读文件系统；拒绝符号链接/隐藏目录避免逃逸/环；应用只更新工程内存/草稿/工程文件（用户保存），不移动/修改素材；不联网；路径显示完整但不进日志。
- 应用全量校验后一次更新，避免部分映射；一次 undo 可回退；重复路径冲突拒绝。

### 6.6 实现拆解与验收矩阵

- **Core/Service/UI**：`VideoMediaRelinkCore.swift`、`VideoMediaRelinkService.swift`、`VideoEditorStore.swift`（SourceMedia/fileSize/applyBatchRelink/relinkSource 复用/undo）、`TimelineCore.swift`（SourceRef Optional fileSize + decodeIfPresent）、`MultiTrackEditorView.swift`、`VideoBulkRelinkSheet.swift`、fixture、`tests/run.sh` SOURCES；**桥/文档** `AutomationServer.swift`、`docs/BRIDGE.md`、`docs/MODULE-VIDEOPRO.md`、`docs/ARCHITECTURE-DECISIONS.md`。
- **Harness（目标 ≥16）**：normalizeName；同名唯一/多个；size 过滤唯一/仍多；metadata（kind/duration tolerance 0.5/width/height）过滤；size mismatch → missing；unreadable；ambiguous cap 12；mapping 冲突/全量校验纯逻辑；SourceRef 旧缺 fileSize decode nil/roundtrip；relink 后旧 path 替换规则（可用 Core 辅助）等。
- **定向 E2E `video-project-relink`（目标 ≥18）**：ffmpeg 生成/复制多条小媒体（同名不同大小、不同目录、唯一、不可读/缺失）与 `.dtl` 工程（或通过 `/video/edit` 创建并保存）；移走素材后加载工程显示 missing；preview 对选定文件夹识别 matched/ambiguous/missing；应用一个 ambiguous 选择 + matched 后 `state` 中 sources 路径更新、isMissing 清除、clips reference 更新、source id 顺序保留、时长不变；一次 `undo` 回到全部旧引用；错误映射（不存在/大小不符/路径冲突/非缺失源）整批拒绝且状态不变；源文件字节/哈希未变；truncated/无会话错误；`videorelink` 快照 PNG；既有单条 relink/工程包测试回归。
- **回归**：`video-media-pool`、`video-project-pack`、`video-channel-export`、`video-delivery-verify`、`video-parity`（按需要）、`video-export-diagnosis`；`tests/run.sh` 静态门。
- **DoD**：所有新检查通过；无新工具名；三语/AX/文档/快照；旧工程兼容。

### 6.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 选错同名文件 | 默认 unique matched 才自动选；多个同名必须用户下拉选择；有 size/metadata 时优先过滤；预览显示完整路径/大小 |
| 破坏工程引用/时间线 | 应用只改路径字段并保留 source id/顺序/clip 时间/特效；全量校验后一次 commit + 一次 undo；回归现有 video 测试 |
| 大目录扫描卡顿 | detached、深度/数量上限、取消、同名才 probe；不哈希大文件 |
| 旧工程解码失败 | 新字段 Optional + 手写 decodeIfPresent；encodeIfPresent nil 时保持旧输出；旧 `.dtlpack` 兼容 |
| 不可读/符号链接安全 | 跳过隐藏/符号链接；拒绝目录；文件可读性探测；错误码明确 |

### 6.8 依赖与顺序

- 复用现有 `VideoEditorStore`/`MediaEditProbe`/TimelineCore；可参考 V-10 pack 端点解析方式；批次 D；独立 commit。

---

## 7. ⑥ ImagePro I-10：备份历史清理与历史版本另存（S–M）

### 7.1 用户场景与现状依据

**用户场景**：I-09 会在 `.desimage` 旁保留固定 `.bak` 与最多 3 份历史备份，长时间编辑后用户想知道每份多大、坏掉的条目怎么清掉、某个旧版本想另存出来交付/对比但不能动当前工程；现在只能恢复整份工程，不能删除单条/清无效/另存副本。

**当前源码核实（2026-12-18，main `6d9b0ef7`）**：
- `ImageProjectBackupHistoryCore` 已有 `maxHistory=3`、entryID/parse/prune/select（`ImageProjectBackupHistoryCore.swift:8-84`），没有删除/export/清理规则。
- `ImageProjectPackageService` 有 `backupHistory`/`backupStatus`/`recover`/`recoverHistory`（`ImageProjectPackageService.swift:320-500`）；`historyEntries` 以 `packageSummary` 验证；无 delete/clear/export 方法。
- `ImageProjectAuditSheet` 历史列表只有 `Restore…` 按钮（`ImageProjectAuditSheet.swift:110-150`），确认弹窗与 restore；无删除/另存；`AutomationServer.swift:583` recover 支持 backupID、`1537-1543` backups 列表接口，无管理端点。

### 7.2 设计契约

**扩展 `ImageProjectBackupHistoryCore.swift`（Foundation-only，继续进 harness）**：
- 新增纯函数：`invalidEntries(_ entries: [EntryInfo]) -> [EntryInfo]`；`summary(entries:) -> (validCount, invalidCount, totalBytes: Int64?)`；`removalTarget(entries: [EntryInfo], id: String) -> EntryInfo?`（仅返回有效/存在/合法 id 的条目 or even invalid allowed? Delete should allow deleting invalid entries too; define `lookup(entries,id)` any entry）；`validateOutputPath(target: URL, backup: URL, historyDir: URL, output: URL) -> Bool`（output standardized 不等于 target/backup，且不位于 historyDir 内，非空）；`pruned` 保持；`entryURL` 继续限制。
- 不改变 `entryID/parseDate` 格式与 `maxHistory=3`。

**`ImageProjectPackageService` 新增服务方法（主线程入口 + 重 IO detached）**：
- `deleteHistory(path rawPath: String, backupID: String, confirm: Bool) -> [String: Any]`：
  - 标准化 target；validate entryID/entry dir 存在且为目录（`history-not-found`/`invalid-input`）；`confirm` 必需（`confirm-required`）；删除该 entry 目录（不删除 `.bak`/target/其它条目）；返回 `{ok:true, deleted:backupID, remaining:valid+invalid 总数}`；失败 `delete-failed`（不部分删？删除单目录 `removeItem` 原子性质尽量；失败报错）。
- `clearInvalidHistory(path rawPath: String, confirm: Bool) -> [String: Any]`：
  - confirm 必需；遍历 `historyEntries`，对 `valid == false` 的 entry 删除目录；有效条目保留；返回 `{ok:true, removed, kept, remaining}`；失败清理中途已删条目不可避免？单条删除失败继续或返回? Define best-effort: 继续删其余，返回 `delete-failed` + removed count? Simpler: try each; if any fails return `{ok:false, code:"delete-failed", removed:...}`? For deterministic tests, normal fs delete succeeds; define if one fails stop and return error with removed count. Maybe avoid error complexity; `removeItem` failure rare; return `delete-failed`.
- `exportHistory(path rawPath: String, backupID: String, output rawOutput: String, overwrite: Bool = false) -> [String: Any]`：
  - validate target/entry exists and package valid (`inspectPackage(entry, exact:false).valid`; invalid → `invalid-backup`/`history-not-found`); output standardized non-empty, parent dir exists (`invalid-input`); output != target and != `.bak` and not inside historyDir (`invalid-output`); if output exists && !overwrite → `output-exists`; copy entry dir to sibling temp (`.<output>.tmp-<uuid>`) via FileManager copy; validate copied package `inspectPackage(temp, exact:false).valid`; if overwrite remove/replace output atomically (`replaceItemAt` or move after remove? Use `FileManager.replaceItemAt` if exists else move temp to output); cleanup temp on failure; return `{ok:true, output, bytes, fileCount, layerCount}`; current target/.bak/history untouched.
  - Large package copy off-main via `Task.detached` from bridge/UI service wrapper; but service is static synchronous? Existing methods sync; bridge can wrap `Task.detached` like V-10. For plan: expose service sync methods called inside `await Task.detached` at bridge/UI, or add `async` wrapper. We'll say bridge/UI run heavy copy detached; validation small.
- **桥**：
  - `POST /image/project/backups/delete` `{path, backupID, confirm:true}`
  - `POST /image/project/backups/clear-invalid` `{path, confirm:true}`
  - `POST /image/project/backups/export` `{path, backupID, output, overwrite?:false}`
  - 与现有 `POST /image/project/backups`（列表）和 `/recover` 并存；`ep`/`docs/BRIDGE.md`/`MODULE-IMAGEPRO.md` 更新；错误码：`invalid-input`、`history-not-found`、`confirm-required`、`invalid-backup`、`invalid-output`、`output-exists`、`delete-failed`、`copy-failed`、`write-failed`。
- **UI**：`ImageProjectAuditSheet` 历史区域：
  - 标题显示 `Backup history (N)` + 有效/无效与总占用（`validCount`/`invalidCount`/total bytes；总占用来自 `history` entries bytes 累加，invalid bytes nil 不计）；
  - 每行有效条目：`Restore…`（既有）+ `Save Copy…`（NSSavePanel 默认 `name-backup-<timestamp>.desimage`，调 export；已有输出按 save panel overwrite 或拖默认拒绝；UI 用 overwrite 确认选择）、`Delete`（trash button，确认弹窗，调用 delete）；
  - 无效条目：`Invalid backup` 标签 + `Delete` 按钮；顶部/底部若 `invalidCount > 0` 显示 `Clear Invalid` 按钮确认;
  - 所有操作完成调用 `runAudit()` 刷新列表；错误显示在 `image.project.message`；AX ids `image.project.history.delete.<id>`、`.export.<id>`、`image.project.history.clearInvalid`；三语本地化；
  - 夹具 `ImageProjectHistoryManageFixtureView` 固定有效 2/无效 1 历史与按钮，注册 `/panel/snapshot?name=imageprojecthistorymanage`（保留原有 `imageprojecthistory`）。
- 不改固定 `.bak` 恢复 UI/流程；不改 `recoverHistory` 语义。

### 7.3 真值表

| 操作/状态 | 结果 |
|---|---|
| delete：entry 合法存在、confirm=true | 删除该历史目录；当前 target/.bak/其它历史不变；返回 remaining |
| delete：缺 confirm / 不存在 / 非法 id | `confirm-required` / `history-not-found` / `invalid-input`，不变 |
| clearInvalid：有无效条目 | 仅删除 invalid entries，valid 保留；返回 removed/kept |
| clearInvalid：无无效条目 | ok true removed 0 |
| export：valid entry + 新 output | 复制+验证+移动到 output；历史条目仍保留；返回 bytes/files/layers |
| export：invalid entry | `invalid-backup`，不输出 |
| export：output 已存在且 overwrite=false | `output-exists`，不覆盖 |
| export：output=target/.bak/history 内 | `invalid-output` |
| export：复制/校验失败 | 清理 temp；output 不留下半成品；错误 `copy-failed` |
| 历史总字节 | 只统计 valid 条目 bytes；invalid 标注 |

### 7.4 UI 线框

```
┌─ Project Health ────────────────────────────────────────────────┐
│ Backup history (3) · 2 valid · 1 invalid · 42 MB               │
│ 2026-12-18 15:40  12 files · 18 MB  [Restore…] [Save Copy…] [🗑]│
│ 2026-12-18 14:05  11 files · 24 MB  [Restore…] [Save Copy…] [🗑]│
│ !! Invalid backup                 [Delete]                     │
│                              [Clear Invalid] [Restore Backup…] │
└────────────────────────────────────────────────────────────────┘
```

### 7.5 性能与安全预算

- 历史最多 3 条；删除/清理只操作 `.<target>.history/` 下合法 entryID 目录；导出最多 500MB 既有工程上限，复制/验证在后台线程（不阻塞主线程），1MB 级别内存；失败清理临时目录。
- 无网络、无 secret；不覆盖已有输出（除显式 overwrite）；路径标准化并限制在历史目录内（防止路径穿越）；不删除固定 `.bak`/当前 target。

### 7.6 实现拆解与验收矩阵

- **Core/Service/UI**：扩展 `ImageProjectBackupHistoryCore.swift`、`ImageProjectPackageService.swift`、`ImageProjectAuditSheet.swift`、新 fixture、`tests/run.sh`（无新文件？core existing；若有新文件加入）；**桥/文档** `AutomationServer.swift`、`docs/BRIDGE.md`、`docs/MODULE-IMAGEPRO.md`。
- **Harness（目标 ≥12 新增/总 ≥?）**：invalidEntries/summary/lookup；validateOutputPath（target/bak/history/子路径/正常）；delete/clear/export 的纯规则；entry 顺序/prune 不退化；ID/日期校验。
- **定向 E2E `image-project-history-manage`（目标 ≥14）**：构造含 4 次保存历史的 `.desimage` 工程（复用 I-09 夹具/保存流程）→ 列表含 3 条有效 + 总字节；delete 缺 confirm 拒绝、confirm 成功且 target/.bak/其它历史哈希不变；clear-invalid 手动破坏一条历史 manifest 后只清无效、有效保留；export valid 到新路径回读审计有效、原历史/当前未变；export 到已存在路径拒绝/overwrite 成功；export 到 target/.bak/history 内拒绝；invalid entry export 拒绝；`imageprojecthistorymanage` 快照 PNG；重启后历史变化持久化。
- **回归**：`image-project-history`、`image-project-save`、`image-project-collect`、`image-project-health`?（按 `--list` 复核）。
- **DoD**：全部通过；不破坏 I-08/I-09 既有恢复语义；三语/AX/文档/快照。

### 7.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 误删有效备份/当前工程 | 仅历史目录；confirm 必需；entryID 校验；不触碰 target/.bak；导出当前/历史不变 |
| 导出半成品/覆盖 | 临时目录复制+回读验证+原子换入；默认拒绝覆盖；失败清理 |
| 大工程复制卡主线程 | 后台 detached；限制既有 500MB；错误可读 |
| 历史管理界面破坏旧 sheet | 保留现有 restore 路径/测试夹具；新增按钮只追加；回归 `image-project-history` |

### 7.8 依赖与顺序

- 直接承接 I-09（v0.9.38）；批次 C；独立 commit；可复用 I-09 E2E 构造 helpers。

---

## 8. ⑦ 办公 O-12：办公文档多代保存备份历史与恢复（M–L）

### 8.1 用户场景与现状依据

**用户场景**：用户在 Desire 里连续编辑 `.docx` / `.pptx` / `.xlsx` 多次保存，每次保存都会把上一次覆盖进同一个 `.bak`；第二次保存后最初的版本就永远丢了。用户需要能回到前几次保存（最多保留最近 3 个旧版本），并且恢复前当前版本也要进 `.bak`、失败可回滚；不能破坏现有补丁/裁剪/冲突保护逻辑。

**当前源码核实（2026-12-18，main `6d9b0ef7`）**：
- 各写入入口自行直接覆盖 `.bak`，没有历史轮换：`DocxParagraphEditorView.swift:286-288,304-306,384-395`、`DocxRevisionPanel.swift:320-325`、`PresentationTextEditorSheet.swift:301-305`、`PPTXCommentPatcher.swift:208-217`、`PresentationImageCropper.swift:101-110`、`PresentationViewerView.swift:631-633`、`SpreadsheetViewerView.swift:292-295`、`AutomationServer+Office.swift:414,460,523,558,598,632,662,705,805`、`BrowserToolProvider+DOMTools.swift:4962,5031,5077,5130,5198,5301`、`SpreadsheetXLSXWriter.swift:649,721` 等；`OfficeSourceVersionIO.saveCopy` 另存副本也写 `.bak`（`:169-172`）。
- 写入后多数做 `unzip -t`/回读（如 `DocxTextPatcher`、`PresentationViewerView`、`SpreadsheetXLSXWriter` 等），失败时部分调用方删除 `.bak`（如 `DocxParagraphEditorView.save:394`）；无统一删除/恢复历史功能。
- 查看器入口：`DocumentViewerView`（docx，`DocumentViewerView.swift:62-160` header 有编辑/预检按钮）、`PresentationViewerView`（pptx）、`SpreadsheetViewerView`（xlsx）、`JSONViewerView`（json，暂不纳入工作簿历史但保持 `.bak` 原样）。
- 无 `OfficeBackupHistory` 文件/目录/桥端点；`docs/OFFICE-SUPPORT.md` 尚未定义多代历史语义。

### 8.2 设计契约

**新增 `Features/Office/OfficeBackupHistoryCore.swift`（Foundation-only，进 `tests/run.sh`）**：
- 常量：`supportedExtensions: Set<String> = ["docx","pptx","xlsx"]`、`maxHistory = 3`。
- `historyDirectory(for target: URL) -> URL`：`target.deletingLastPathComponent()/.<target.lastPathComponent>.history/`；`backupURL(for target:)`：`target.deletingPathExtension().appendingPathExtension("\(ext).bak")`（与原各调用一致，如 `report.docx.bak`）。
- `entryID(date:uuid:) = "backup-<UTC yyyyMMdd-HHmmss-SSS>-<uuid8>"`，`validateEntryID`/`parseDate`（与 I-09 同形但独立命名空间）；`entryDirectory(target,id)`、`entryFileURL(target,id)`（entry 目录内保持原文件名 `target.lastPathComponent`）；`pruned(entries,keep:3)` 返回最旧应删 id；`validateEntryID` 非法返回 nil；`EntryInfo { id, savedAt, valid, bytes }`；`summary(entries) -> (validCount, invalidCount, totalBytes)`。
- `isSupported(path:) -> Bool`。

**新增 `Features/Office/OfficeBackupHistoryService.swift`（`@MainActor` 协调 + detached IO 或同步文件操作）**：
- `struct BackupReceipt { target: URL, backup: URL, rotatedID: String? }`。
- `beginBackup(for target: URL) -> Result<BackupReceipt, BackupError>`：
  - 若 extension 不在支持集合：走旧行为？为兼容各写入器，helper 可对不支持扩展直接返回 `.success` 无历史？但调用方只在 docx/pptx/xlsx 调用；定义不支持扩展仍创建普通 `.bak`（兼容 JSON/CSV 原行为）或返回特殊回执由调用方决定；设计：`beginBackup` 对任何扩展创建 `.bak`；仅对支持集合在已有 `.bak` 时轮换进历史。
  - 若 `.bak` 已存在：创建 history dir + 新 entry 目录；将现有 `.bak` 移入 entry 目录（`report.docx`）；若 move 失败返回 `backup-history-failed`，不改 `.bak`；记录 rotatedID；
  - 复制当前 target → 临时文件（同目录）→ 校验存在后原子替换 `.bak`；若失败且已轮换则把 rotated entry 移回 `.bak`，返回 `backup-failed`；
  - 成功后返回 receipt（此时不 prune 或 prune 最旧？在 commit 前先不删以便 rollback；commit 时 prune。为防提交前崩溃产生 4 份，可接受；commit prune 3）。
- `commitBackup(_ receipt:)`：删除超过 3 份的最旧历史条目（best effort；若删除失败保留额外不阻塞保存，记录日志）；若初始没有旧 `.bak`，receipt.rotatedID=nil。
- `rollbackBackup(_ receipt:)`：删除刚写入的新 `.bak`；若曾轮换 `rotatedID`，把该 entry 文件移回 `.bak` 并删除空 entry 目录；若当前 target 未变（写失败）恢复原 `.bak` 状态；用于写入失败时替代之前调用方直接删除 `.bak`。
- `listHistory(path rawPath: String) async -> [String: Any]`：standardized target；读 `.bak` availability/valid? 返回 `{ok, path, supported, backupAvailable, backupValid, history:[{id,savedAt,savedAtISO,valid,bytes}], invalidCount, totalBytes, maxHistory}`；对每个历史条目做 zip 校验（`unzip -t`，超时 10s；docx/pptx/xlsx 均 OOXML zip；若扩展为 xlsx 也 zip；校验方法可用 `/usr/bin/unzip -t -q` 或现有 `ProcessTimeout`）；无历史返回空；损坏 manifest/文件标 invalid 不崩溃；在主线程外做磁盘/unzip（UI/桥 `Task.detached` 调用）。
- `restore(path rawPath: String, backupID: String, confirm: Bool) async -> [String: Any]`：
  - `confirm` 必需（`confirm-required`）；validate ID；entryFile exists；`validateOfficeFile(entryFile)` 必须通过（`invalid-backup`）；路径安全（不能越出 history dir）；
  - 若 target 存在：`beginBackup(for: target)`（rotate old `.bak` + copy current target into `.bak`）；若失败 → `backup-failed`/`backup-history-failed` abort；若 target 不存在：无当前快照，保留 `.bak` 原样（或若旧 `.bak` 存在? define step: if target missing and old `.bak` exists, rotate old `.bak` into history? Hmm simpler: call beginBackup only if target exists; if target missing and `.bak` exists, rotate `.bak` to history? Maybe restore missing target from history; keep `.bak`? We'll define: if target missing, no rotation/snapshot, `.bak` stays; copy selected to temp + validate + move to target.)
  - 复制 entry file → 同目录临时文件 `.desire-office-restore-<uuid>.<ext>`；校验 zip `unzip -t`（失败 cleanup temp + rollback if snapshot -> `invalid-backup`/`restore-failed`）；再验证目标路径未变成 symlink? 拒绝; atomic replace/move temp → target；成功 `commitBackup(receipt)`；失败 cleanup temp；如已有 receipt 则 `rollbackBackup(receipt)`；返回 `{ok:true, restored:true, path, historyID, backupPath}`；选中历史条目保留。
- **统一调用点（改造所有 `.docx/.pptx/.xlsx` 原位备份）**：
  - 识别清单：`DocxParagraphEditorView`（table/paragraph/save 3 处）、`DocxRevisionPanel.writeBackup`、`PresentationTextEditorSheet`、`PPTXCommentPatcher`（inPlace），`PresentationImageCropper`、`PresentationViewerView`（slide structure and comment/text save）、`SpreadsheetViewerView.save`、`AutomationServer+Office`（所有 docx/pptx 桥操作 backup 创建点）、`BrowserToolProvider+DOMTools`（docx/pptx/xlsx 工具操作点）、`SpreadsheetXLSXWriter`（若自身写 backup，避免双备份，统一由外层或 writer 单点调用 helper；实现时核对并消除重复）。
  - 每处用 `let receipt = OfficeBackupHistoryService.beginBackup(for: url)`；失败显示错误并 return（不写补丁）；写成功 `commitBackup(receipt)`；写失败 `rollbackBackup(receipt)`（替代原 `removeItem(backup)` 逻辑）。`.json`/`.csv/.tsv` 等非支持扩展保留旧行为（或同样用 begin 但不轮换历史；由实现明确文档）。
  - 不改各补丁器/裁剪器内部逻辑、不改变成功保存 `.bak` 内容语义（仍是上一版本）。
- **桥**：`POST /documents/backups` `{path}` → list（detached）；`POST /documents/backups/restore` `{path, id, confirm:true}` → restore（detached + main apply）；错误码 `invalid-input`、`unsupported-type`（非 docx/pptx/xlsx 时 list 可返回 supported:false 而非错，restore 返回 unsupported-type）、`confirm-required`、`history-not-found`、`invalid-backup`、`backup-failed`、`backup-history-failed`、`restore-failed`、`write-failed`；`ep`/`docs/BRIDGE.md`/`OFFICE-SUPPORT.md` 更新；不新增 Agent 工具。
- **UI**：
  - 新增共享 `OfficeBackupHistorySheet(targetURL:)`：标题文件名；`.bak` 状态行（可用/无/无效，若无效标橙）；历史列表每行时间、valid/invalid、大小、`Restore…` 按钮（确认弹窗：“当前文件会保留为 .bak；所选历史版本成为当前文件”）；无效行标 `Invalid backup` 不可恢复；空历史占位；Refresh/Close；错误/成功消息；AX `office.backupHistory.sheet`、`office.backupHistory.restore.<id>`、`office.backupHistory.close`；三语本地化。
  - 入口：`DocumentViewerView.header`（docx，`doc.badge.clock` 按钮 `Backup History…` AX `office.backupHistory.open`）、`PresentationViewerView` header（pptx）、`SpreadsheetViewerView` header（xlsx）；点击以 `.sheet` 打开；编辑面板保存后关闭/刷新不需要自动弹。
  - 夹具 `OfficeBackupHistoryFixtureView`：固定 3 条（valid 2、invalid 1）在 init 备好，注册 `/panel/snapshot?name=officebackuphistory`。

### 8.3 真值表

| 操作/状态 | 行为 |
|---|---|
| 首次保存（无 `.bak`） | 创建 `.bak`（当前旧文件）；不产生历史；成功 commit 无 prune |
| 第 2 次保存（已有 `.bak`） | 旧 `.bak` 轮换为 history entry；当前旧文件成为新 `.bak`；成功 commit 后历史数 1 |
| 第 4+ 次保存 | 历史轮换，commit 后保留最近 3 份（最旧删除）；`.bak` 始终为上次版本 |
| `beginBackup` 轮换/复制失败 | 返回错误，调用方不写补丁；原 target/`.bak`/历史保持可用（能回滚已移动的尝试） |
| 写入补丁失败 | `rollbackBackup` 删除新 `.bak`，把轮换 entry 移回 `.bak`；历史/目标恢复保存前状态 |
| restore confirm 缺失 / entry 不存在 / zip 校验失败 | `confirm-required` / `history-not-found` / `invalid-backup`，不改目标/.bak/历史 |
| restore 正常（target 存在） | 当前 target 轮换进 `.bak`（旧 `.bak` 进历史），选中 entry 复制校验后原子成为 target；选中 entry 保留；当前目标进 `.bak` |
| restore 时 target 不存在 | 直接从选中 entry 复制校验为 target，保留原 `.bak`/历史；成功返回 |
| 历史条目损坏 | 列表标 invalid，不自动删除，不允许 restore；≥3 条时 prune 优先旧条目（含 invalid）？定义 prune 按时间裁最旧，不管 valid；用户可接受；或保留 valid 优先？简单按时间裁 |
| 非 docx/pptx/xlsx（JSON/CSV/TSV） | 保持旧 `.bak` 行为，不建历史；list 返回 supported:false/空历史；restore unsupported-type |
| 写后 `unzip -t`/回读失败 | 调用方走 rollbackBackup，不留下新 `.bak`/部分目标；返回原有错误 |

### 8.4 UI 线框

```
DocumentViewer header: [← Back] report.docx      [🕘] [✎] [🛡] [🖨] ...
                                                      └ Backup History…

┌─ Backup History — report.docx ─────────────────────────────────┐
│ Current .bak: valid · 214 KB  (previous save)                  │
│ [12-18 15:40]  3 files · 214 KB   [Restore…]                   │
│ [12-18 14:05]  2 files · 210 KB   [Restore…]                   │
│ [12-18 13:10]  Invalid backup     invalid                        │
│                                                [Refresh] [Close]│
└────────────────────────────────────────────────────────────────┘
```

### 8.5 性能与安全预算

- 历史条目最多 3 × 文档大小；轮换用 move/rename 同卷近零拷贝；.bak 复制当前文件与现有行为等价；list 校验最多 3 个 `unzip -t`（各 10s 超时，超时视为 invalid），在后台线程执行；UI 不阻塞；restore 复制+校验+原子替换，失败清理临时文件。
- 只操作目标文档同目录 `.bak` 与 `.<name>.history/`；entryID 严格校验防路径穿越；zip 校验/解码保证不写入损坏历史；不联网；不修改非支持扩展的旧行为；不改源文档内容除明确恢复。
- Atomic replace 防半写；失败回滚保证 target/`.bak`/history 恢复保存前状态；并发（多窗口）没有新增锁？Existing writes already race; could add a per-path NSFileCoordinator? Maybe out of scope; note risk: single process UI main actor mostly; bridge async detached could overlap? We should serialize restore/backup operations? Could use a simple static actor/serial queue? Plan can mention service serializes restore operations per path via main actor / lock; all calls on MainActor except file IO; bridge await; maybe add `NSLock`/actor? Keep note: "同一文档的 begin/commit/rollback 由 MainActor 调用顺序执行；restore 在后台 IO 前抓取目标状态并在完成后回主线程提交；如未来并发写再补文件锁". Fine.

### 8.6 实现拆解与验收矩阵

- **Core/Service/UI**：`OfficeBackupHistoryCore.swift`、`OfficeBackupHistoryService.swift`、改造所有 `.bak` 写入点到 helper（逐文件核对清单）、`OfficeBackupHistorySheet.swift` + fixture、三个查看器入口；**桥/文档** `AutomationServer.swift`、`AutomationServer+Office.swift`、`docs/BRIDGE.md`、`docs/OFFICE-SUPPORT.md`、`docs/ARCHITECTURE-DECISIONS.md`、`tests/run.sh` SOURCES。
- **Harness（目标 ≥14）**：entryID/parse/validate；historyDirectory/backupURL 路径规则；supported ext；pruned 3 条边界/排序；summary；rollback receipt 规则纯逻辑；list/restore 校验组合；无效条目分类；旧 `.bak` 缺失/多余；目录名支持中文/多扩展（`报告.v2.docx` → `.报告.v2.docx.history`）。
- **定向 E2E `office-backup-history`（目标 ≥16）**：通过桥/查看器对同一 `.docx` 连续保存 4 次不同内容（可用现有桥 editDocument/段落/修订夹具或用桥 backup helper 真实写入）→ 断言 `.bak` 是上一次保存、history 3 条最旧被裁；`.pptx` 至少 3 次保存/裁剪/批注产生历史；`.xlsx` 保存产生历史；`POST /documents/backups` 返回 .bak valid + 3 条 valid + totalBytes；缺 confirm restore 拒绝；restore 成功目标内容=所选历史、当前文件变 `.bak`、选中历史保留；损坏一条历史后列表 invalid、restore invalid-backup、当前不变；写入失败路径 rollback 恢复旧 `.bak`（夹具/模拟错误或使用已有失败测试）；JSON/CSV 保持旧 `.bak` 不进历史；`officebackuphistory` 快照 PNG；既有 edit/revision/crop/comment/saveback 回归。
- **回归**：`docx-edit`、`docx-paragraph-ops`、`docx-revisions`、`docx-comments`、`pptx-edit`、`pptx-comments`、`pptx-image-crop`、`pptx-slide-order`、`pptx-table`、`spreadsheet-writeback`、`office-conflict-coverage`、`office-source-conflict`、`office-preservation`（按 `--list` 复核）。
- **DoD**：所有既有写路径仍生成 `.bak` 且新行为一致；restore/rollback 不损坏文件；三语/AX/文档/快照；无新工具名。

### 8.7 风险与回退

| 风险 | 缓解/回退 |
|---|---|
| 遗漏某个写入点的历史（行为不一致） | 实现前按 `grep -R 'bak'`/`.bak` 清单逐点核对并用共享 helper；E2E 覆盖 docx/pptx/xlsx 每类写入；代码评审列清单；未支持扩展保持旧行为 |
| 轮换后写入失败导致 `.bak` 状态异常 | `beginBackup` + `rollbackBackup` 事务式回滚，轮换仅在旧 `.bak` 存在时；失败路径测试；新 `.bak` 清除并还原旧轮换 |
| 恢复损坏历史/覆盖当前 | restore 先 `unzip -t` 校验；先备份当前为 `.bak`；临时副本+原子替换；失败 rollback；entryID 防穿越 |
| 大文件/zip 校验慢 | 后台 detached；每文件 `unzip -t` 10s 超时；最多 3 条；UI spinner/Refresh |
| 多入口双备份或 `.bak` 命名不一致 | Office helper 固定 `backupURL` 规则；核对 `SpreadsheetXLSXWriter`/外层是否重复，保留单点；测试验证 `.bak` 内容 = 上一版而非当前 |
| 与 O-11 冲突保护交互 | 冲突检查源版本在任何 backup 之前；冲突时不调用 beginBackup（不写 `.bak`）；仅真实保存路径调用 helper |

### 8.8 依赖与顺序

- 前置无（依赖既有 `OfficeSourceSnapshot`/补丁器）；批次 E（最大项，放后面）；独立 commit；不改补丁核心。

---

## 9. 跨条目契约与工程约定

### 9.1 错误回执与状态码

- 所有新桥端点失败统一返回 `{"ok": false, "code": "<stable-code>", "error": "Error: <stable-code>", "message": "<human readable>"}`；成功 `ok: true`；代码使用小写连字符。`Error: ` 前缀由桥统一补，不重复。
- UI 显示错误用本地化 `message`/code；不把绝对路径以外的秘密值写入错误/日志（路径本身可显示；不显示 API Key/Cookie）。
- `confirm` 破坏性/写回/回滚/清理操作强制布尔 `true`；缺失返回 `confirm-required`。
- 路径参数统一 `(raw as NSString).expandingTildeInPath` + `standardizedFileURL`；拒绝空路径；目录/符号链接按各条目规则校验；不在命令行/脚本拼接路径。

### 9.2 存储与兼容

| 条目 | 新存储/文件 | 旧数据兼容 |
|---|---|---|
| P-11 | `DiskStore` `promotion.identityHistory`（信封 version + entries） | 无旧键→空；损坏→空+loadWarning；Entry 可选字段 `decodeIfPresent` |
| B-10 | 复用 `HistoryItem.fileURL/filename/sha256`（不新增持久字段） | 旧 HistoryItem 原样可解；无 sha 的 sizeOnly/noBaseline；不写文件 |
| A-10 | 用户指定 JSON 文件；不写内部存储（仅导入后追加 `aiProfiles`） | 旧 `aiProfiles` 结构不变；新增档案由现有 fields 构成；`modelContextWindows` 不导入 |
| F-10 | `StorageRoot/dpp-adapter-history/<safeName>/<entryID>/{manifest.json,adapter.json}` | 新目录；旧 `dpp-adapter-backups` 不变；删除适配器清历史；manifest 可选字段手写 decodeIfPresent |
| W-11 | 复用 `jobs.residentQueue` 的 `Entry.priority`（值重写）；不新增字段 | 旧队列 JSON 原样解码；无 claim 判断沿用现有 claim 文件；不破坏暂停键 |
| V-11 | `TimelineCore.SourceRef.fileSizeBytes: Int64?` + `SourceMedia.fileSizeBytes` | Optional + 手写 decodeIfPresent；nil 不编码保持旧工程字节；旧 `.dtl`/`.dtlpack` 兼容；旧 `SourceMedia` 保留 id 需小改初始化 |
| I-10 | 复用 `.<target>.history/` 目录与现有 entry 格式；无新持久设置 | I-09 旧历史可直接列出/恢复；不改变 entryID/格式/max 3 |
| O-12 | 同目录 `.<target>.history/backup-<UTC>-<uuid8>/<targetName>` + 固定 `.bak` | 旧无历史目录→空；旧`.bak`存在则下次保存轮换；非 docx/pptx/xlsx 不改；不改变 `.bak` 命名 |

### 9.3 安全与隐私红线

- 不新增同步域、不写 `Sync*`、不改 `crates/` 后端模型。
- 不新增 Agent 工具名、不改 `tests/tool-names`（`toolDefs` 351 保持）。
- 不触碰 `/Applications/Desire.app`；测试/构建/封闭实例规则与 v0.9.38 相同；不要求前台/授权；不重开沙盒。
- 不存/回传 API Key、密码、Cookie、网页正文、敏感 header 值；A-10 导出文件/桥响应/E2E 断言用哨兵值确保不泄漏；P-11 只存观测元数据。
- 所有导出/恢复/导入/重链均不自动联网、不自动执行适配包/脚本、不自动启用导入/回滚的配置（F-10 回滚默认 disabled；A-10 导入不改 active；P-11 历史不授权；O-12 不改文档内容除非 restore；V-11 不改素材文件）。

### 9.4 性能预算汇总

| 条目 | 预算 |
|---|---|
| P-11 | ≤200 条/60KB；append/prune <2ms；load <10ms；DiskStore 异步 |
| B-10 | 流式 1MB chunk 哈希（仅已有 hash 基线）；O(1) 内存；主线程不读大文件；UI 进度/禁用重复点击 |
| A-10 | pack ≤1MB/≤50 profiles；parse/preview <50ms；无 Keychain/网络 |
| F-10 | 单包 ≤2MB；8 条/adapter；snapshot/list/restore <50ms；无网络 |
| W-11 | N≤50；排序/持久化 <5ms；wake 排序 O(W log W)；无额外任务 |
| V-11 | 扫描深度≤4/≤3000 文件；仅同名候选轻量 probe（≤12 展示）；典型 <2s；不哈希大文件；应用 O(clips) <20ms |
| I-10 | 历史 ≤3 条；删除/清理 O(3)；导出后台复制+校验；失败清理 temp；不阻塞主线程 |
| O-12 | 历史 ≤3 条；轮换 move O(1)/复制当前文件同旧行为；list 最多 3×`unzip -t`（10s 超时）后台；restore 复制+校验+原子替换 |

### 9.5 文档与可发现性

- `AutomationServer.swift` 新 `ep(...)` 全部登记；`docs/BRIDGE.md` 增加 v0.9.39 速查与边界段；`docs/OFFICE-SUPPORT.md`、`docs/MODULE-VIDEOPRO.md`、`docs/MODULE-IMAGEPRO.md`、`docs/ARCHITECTURE-DECISIONS.md` 按条目同步；本地化三语；快照 fixture 注册 `panelSnapshot` + `panel/snapshot` `ep` 名单更新。
- 不新增工具名；不新增 `agent-eval` 用例（本版无新 Agent 工具/回合逻辑；评估脚本 CASES 同步检查通过）。

---

## 10. 统一验证矩阵、五维能力证据与第 0 天 Go/No-Go

### 10.1 验证矩阵（预计目标，实施后回填实际数字）

| 条目 | Harness（目标） | 定向 E2E（目标） | 相关回归（按 `--list` 复核） | 环境跳过/注意 |
|---|---|---|---|---|
| P-11 | `PromotionIdentityHistoryCore` ≥16 | `operations-identity-history` ≥14 | `promotion-identity`、`promotion-accounts`、`promotion-account-context`、`promotion-session-setup`（按实际名单） | 封闭 dataDir；不登录真实平台；verify 夹具用测试/假页面，不弹 TCC |
| B-10 | `DownloadRelinkCore` ≥14 | `download-relink` ≥14 | `download-integrity`、`download-queue`、`download-recovery`、`download-resume`、`download-tab-switch`、`download-validator` | 临时假 HTTP/附件文件；不触真实 Downloads；结束清假服务/端口；大文件测试用小文件+单元流式 |
| A-10 | `ModelProfilePortableCore` ≥18 | `model-profile-portable` ≥18 | `model-pin`、`memory-profile`、`backup`（按实际名单） | 只写封闭 dataDir 临时 JSON；哨兵 key/header 不泄漏；不写真实 Keychain |
| F-10 | `DPPAdapterHistoryCore` ≥14 | `dpp-adapter-history` ≥16 | `dpp-adapter`、`dpp-adapter-health`、`dpp-adapter-signing`、`dpp-update-monitor`、`dpp-consistency` | 全本地 JSON 包，不访外网；不执行适配器；pin/签名夹具 |
| W-11 | `ResidentQueueOrderCore` ≥12 | `resident-queue-order` ≥14 | `resident-queue-control`、`resident-queue-pause`、`resident-queue-takeover`、`task-triggers` | DEBUG 队列夹具/模拟条目；不启动真实模型回合；不触前台 |
| V-11 | `VideoMediaRelinkCore` ≥16 | `video-project-relink` ≥18 | `video-media-pool`、`video-project-pack`、`video-channel-export`、`video-delivery-verify`、`video-parity` | 需要 ffmpeg/ffprobe（已有跳过口径）；临时目录在 dataDir/tmp；不改源素材；无前台 |
| I-10 | `ImageProjectBackupHistoryCore` 扩展 ≥12 | `image-project-history-manage` ≥14 | `image-project-history`、`image-project-save`、`image-project-collect` | 封闭 dataDir；临时工程目录；清理全部输出；大文件用小工程 |
| O-12 | `OfficeBackupHistoryCore` ≥14 | `office-backup-history` ≥16 | `docx-edit`、`docx-paragraph-ops`、`docx-revisions`、`docx-comments`、`pptx-edit`、`pptx-comments`、`pptx-image-crop`、`pptx-slide-order`、`pptx-table`、`spreadsheet-writeback`、`office-conflict-coverage`、`office-source-conflict`、`office-preservation` | 全自动/后台；zip 校验 unzip；不触真实 Office；测试后清理临时文档/历史 |

**发版级（等用户说「发」后才做）**：`release-gates.sh 0.9.39`（增量 Release 构建，警告非阻塞 + Release 冒烟 48/48）→ `release.sh 0.9.39`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`；harness 全量、本地化、What's New 0.9.39 ≥3 三语、`check-rust.sh`）；不改浏览器/Agent 核心回合/审批/WebView 容器/启动路径（P-11 只加记录、W-11 只排序；RUST 无改动），190/agent-eval 默认不点名，按 `--list` 规则如实记 skipped；签名沿用 Apple Development Team `F8JZTX6J52`，不做身份切换回放；不跑 perf（非启动/页面生命周期改动；需要时 `--only perf` 全自动后台）。功能项数字在实现时记录 §11/§14，不在发版时重跑。

### 10.2 五维能力证据映射（实施时逐项填“已验证/未验证/不适用”+证据）

| 条目 | 声明/配置 | 执行接线 | 用户可见结果 | 持久化/重开 | 异常恢复 |
|---|---|---|---|---|---|
| P-11 | 新桥端点/历史键、Core schema；不授权 | `PromotionIdentityStore.verify` 调用 history.record；面板读取 store；桥读/清 | 行徽标 + Identity History Sheet 时间线/clear | DiskStore 持久化、重启仍在、账号删除清理、旧键缺失兼容 | 损坏 JSON→空+loadWarning；dedupe/prune；binding 变更提示 |
| B-10 | `/downloads/relink` + Locate 按钮；无新字段 | Service 校验+probe；Store.applyRelink/saveHistory | 缺失行 Locate → 成功变可 Open/Verify；错误 alert | fileURL/filename 写 HistoryItem，重启保留 | 缺失/目录/不可读/大小或哈希不符/path-in-use 零修改；取消/失败不改文件 |
| A-10 | `desire-model-profiles/1` + 三端点/UI 按钮 | Core 白名单+过滤/预检；Service 写/读；Store append | Import Preview Sheet、冲突/剥离提示、导出成功提示 | 导入追加 `aiProfiles` 持久化；导出文件可重复导入 | JSON/schema/大小/字段错误码；不覆盖/不写 Key；敏感头/Key 永不输出 |
| F-10 | history 目录/schema + history/restore 端点 | persist/saveDraft 快照；restore 校验+回写+reload | 设置页 History Sheet 列表/恢复；默认禁用需启用 | 历史磁盘 8 份/manifest 校验；重启可列出/恢复 | 快照失败 abort；无效条目跳过；pin/decode 失败不写；remove 清历史 |
| W-11 | `/resident/queue/reorder` + 排序按钮/菜单 | Store.reorder→Core→persist；wakeQueueWaiters 排序 | Jobs 队列位置立即变化、菜单禁用运行中 | priority 写入 `jobs.residentQueue`，重启顺序保持 | 不存在/非法方向/运行/claim 拒绝；暂停/取消/清空不变；waiters 不重复唤醒 |
| V-11 | relink preview/apply 端点 + Missing 按钮/Sheet；SourceRef Optional size | Service 扫描/probe/应用；Store 一次 commit/undo/draft | 批量预览 matched/ambiguous/missing；应用后 Missing 消失/时间线引用更新 | source path/fileSize 持久化保存到 `.dtl`；旧工程 nil 兼容 | 扫描截断/不可读；apply 全量校验失败零修改；undo 回退；不改素材 |
| I-10 | delete/clear-invalid/export 端点 + Sheet 按钮 | Service 安全校验、后台复制校验、原子输出 | 历史总占用/删条目/清无效/另存副本 | 历史目录修改持久化；重启列表更新；`.bak`/target 不动 | confirm 校验；非法 id/路径不碰；复制失败清 temp；invalid 不可 export/restore |
| O-12 | backups/restore 端点 + 查看器入口；helper 统一写入口 | begin/rollback/commit 接入全部 `.bak` 写入点；list/restore | 查看器 Backup History Sheet、恢复确认、成功/错误消息 | `.<name>.history` + `.bak`；重启可列/恢复；旧 `.bak` 兼容 | 快照失败阻止写；写失败 rollback；zip 校验失败拒绝；临时文件清理 |

### 10.3 第 0 天 Go/No-Go（编码前先做，失败则裁剪/顺延并记录）

| 条目 | 0-day 检查（本地、只读/临时文件） | Go 条件 | No-Go 处置 |
|---|---|---|---|
| P-11 | 用现有 PromotionIdentityStore/账号夹具跑一次 verify；用临时 DiskStore key 做 300s dedupe/20/200 剪枝原型；核对桥 response | 历史写入不影响 verify 结果/授权；dedupe/prune 纯逻辑稳定；损坏回退不崩 | 若 DiskStore 键冲突或历史干扰现有测试，改为独立文件 `promotion-identity-history.json` 并记录 |
| B-10 | 构造 completed HistoryItem（有/无 sha）与临时文件，验证 probe 复用与 sizeOnly/verified 真值 | 旧 HistoryItem 解码；probe 复用不影响 B-09；失败零修改 | 若 B-09 probe 不可复用，抽 `DownloadFileProbe` 共享并记录 |
| A-10 | 用现有 `aiProfiles` JSON/哨兵 header 验证过滤名单与 pack roundtrip；核对设置页入口布局 | 哨兵 Authorization/key/cookie 不出现在 pack；导入只 append 新 id；preview 不写 | 若设置页空间不足，入口放服务列表底部菜单但仍保留三语/AX/桥 |
| F-10 | 用临时适配包 JSON 验证 import/persist 备份点、snapshot 目录与恢复 decode/原子写 | 覆盖前有快照；失败 abort；恢复默认禁用；旧下载规则备份不受影响 | 若 `persist` 路径无法统一覆盖，先覆盖 importFile/installFromURL/saveDraft 并记录 |
| W-11 | 用假 entries/waiter 数组验证排序/clamp/priority 重写与 wake 排序 | 顺序持久化、locked 拒绝、waiters 不重复/不丢 | 若 wake 排序影响 resume 行为，保留 resume 既有顺序，只做队列排序并记录 |
| V-11 | 用临时工程/小媒体验证同名多候选 size/metadata 过滤与一次 commit 更新引用 | 唯一/ambiguous/missing 真值；apply 全量校验；undo 可回旧引用 | 若 AVFoundation 探测不可在 detached 使用，先按文件名+size 匹配，把 metadata 消歧标为 warning 并记录 |
| I-10 | 在现有 I-09 历史夹具上手工构造 invalid entry/临时输出，验证删除/清理/export 规则 | target/.bak 不变；临时复制校验；output-exists/invalid-output 正确 | 若复制大工程不稳定，改用分块 FileHandle 复制+校验并记录 |
| O-12 | 用临时 docx/pptx/xlsx 验证 `unzip -t`、`.report.docx.bak` 命名、`begin/commit/rollback` 与现有写入器备份点 | 旧 `.bak` 轮换、失败回滚、恢复原子替换；既有测试不回归 | 若某写入点无法事务化改造，可先仅覆盖查看器/桥主要写入点并明确列出未覆盖工具点（不得宣称全入口） |

---

## 11. 批次、依赖与提交顺序（用户说「按默认开始」后）

| 批次 | 条目 | 依赖 | 提交/验证 |
|---|---|---|---|
| 批 A | ⑧ P-11 旗舰 | 无 | 单独 commit；harness + `operations-identity-history`；回归 `promotion-identity`/`promotion-accounts`/`promotion-account-context` |
| 批 B | ① B-10、② A-10、③ F-10 | 无（各自独立；B-10 复用 B-09 probe；A-10 复用 profile store；F-10 复用 adapter store） | 各自 commit；各自 harness + E2E + 回归；不同时占同一实例状态 |
| 批 C | ④ W-11、⑥ I-10 | W-11 依赖 W-10（已发）；I-10 承接 I-09 | 各自 commit；各自 E2E + 回归；W-11 不启真实模型回合 |
| 批 D | ⑤ V-11 | 依赖 TimelineCore/VideoEditorStore（已发）；可参考 V-10 端点 | 单独 commit；harness + `video-project-relink` + 视频回归 |
| 批 E | ⑦ O-12（最大项） | 无前置；横跨 Office 写入点，需逐点核对 | 单独 commit；harness + `office-backup-history` + office/docx/pptx/spreadsheet 回归；逐点 checklist 落盘 |
| 批 F（收口） | 本地化/What's New 0.9.39（≥3 条三语）/CHANGELOG `[Unreleased]`/plan §14 实施记录/ROADMAP/BACKLOG/AGENT-HISTORY/BRIDGE/OFFICE/MODULE docs；最终检查 | 全部条目完成 | 单独 commit；`check-conventions.py`、`check-routes.py`、本地化覆盖、`git diff --check`、Debug 构建；等用户说「发」才发版；发版按既有 Apple Development 脚本流程 |

**提交拆分规则**：一个已验证条目一个 commit（实现 + 其单元/定向测试随该项）；共享文件（`AutomationServer.swift`、`docs/BRIDGE.md`、`Localizable.xcstrings`、`tests/main.swift`、`tests/run.sh`、`tests/targeted.json`）按条目 hunk/顺序拆分暂存，不混 unrelated；不把实现项混入规划/收口 commit。每项新 Core 写入 `tests/run.sh` SOURCES，`tests/targeted.json` 加 area，E2E 新脚本放 `tests/` 并登记（`check-targeted.py` 校验）。收口后不自动发版，等用户「发」。

---

## 12. 开放问题、风险登记与后续候选池

### 12.1 待用户拍板/默认开放问题（不说则按 D1–D11 实施）

- **P-11 历史保留/清理**：默认每账号 20 条/总 200 条、删除账号清历史、解绑保留并标旧 binding；是否希望在设置里一键清全部历史？默认提供账号内 Clear History 与桥 clear，不做全局设置开关（可后续加）。
- **B-10 无 hash 基线重链**：默认只校验字节数（`sizeOnly`）；是否希望无 hash 时强制先算一次 hash 基线？默认不（大文件 I/O 成本），用户可在重链后显式 Record Baseline。
- **A-10 导出范围**：默认只导出非内置档案、敏感 header 全剥离；是否允许导出内置？默认 `includeBuiltins` 桥可选、UI 默认不包含；导入一律新建不覆盖。
- **F-10 回滚启用策略**：默认回滚后禁用，需显式启用；是否自动恢复原启用状态？默认不，避免坏包生效。
- **W-11 重排优先级语义**：默认重写当前顺序为连续 priority（0..N-1），显示位置为准；若希望保留原始优先级数值/分组，可在后续加模式。
- **V-11 同名匹配**：默认只同名匹配（大小/元数据消歧，不跨文件名模糊匹配）；是否允许“按内容哈希/相似文件名自动搜”？默认不，避免误挂；后续可加手动“Browse…”逐项选择。
- **I-10 历史清理范围**：默认只允许删除历史条目/清无效，不提供删除固定 `.bak`（保持 I-08/I-09 语义）；是否允许删除 `.bak`？默认不，后续可另设高级清理。
- **O-12 支持格式**：默认仅 `.docx/.pptx/.xlsx` 写入历史；JSON/CSV/TSV/其他保持旧 `.bak`；是否扩展？后续按需求。
- **签名**：v0.9.39 沿用 v0.9.38 的 Apple Development 身份，无身份迁移；发版按既有闸门/回放记录即可（无需再做 37→38 回放，除非用户要求重验）。

### 12.2 主要风险登记

| 风险 | 触发/检测 | 缓解/回退 |
|---|---|---|
| P-11 历史泄漏敏感信息/被误当授权 | 哨兵值/桥响应/回放；代码审查 | Entry 白名单；不存 HTML/cookie/key；文档标注 not authorization；历史不参与授权 |
| B-10 错文件挂历史/破坏记录 | 错误 hash/size E2E；旧 HistoryItem 回归 | 基线校验失败零修改；有 hash 必须 verified；saveHistory 兼容；不写文件 |
| A-10 导出含密钥/覆盖现有配置 | 哨兵 key/header 断言；导入 preview/apply 测试 | 白名单 pack + 敏感头过滤 + 不读 Keychain；只 append 新 id；默认 rename/skip；E2E 检查 |
| F-10 覆盖后无快照或回滚绕过 pin/签名 | 快照失败注入/pin E2E；adapter 回归 | persist/saveDraft 写前快照失败 abort；restore 校验 manifest/hash/decode/name/pin；默认禁用 |
| W-11 重排导致等待者漏唤醒/抢占运行任务 | fake waiters harness + resident 回归 | 保留一次性 resume/cancel 检测/容量计数；只排序遍历顺序；锁定/claim 拒绝移动；回归排队/暂停/接管 |
| V-11 同名误配/工程损坏 | 同名多候选/大小不同/apply 错误 E2E；movie 回归 | 唯一+size/metadata 才自动；ambiguous 用户选；全量校验后一次 commit；source id 保留；undo 回退；不改素材 |
| I-10 删错备份/导出半成品 | 路径/entryID/confirm 测试；失败注入 | 仅历史目录；confirm；临时复制+回读+原子换入；失败清 temp；回归 `image-project-history` |
| O-12 遗漏写入口/回滚破坏 `.bak` | 写入口 grep 清单复核 + docx/pptx/xlsx E2E + 回归 | 统一 helper；逐点引入 receipt begin/commit/rollback；失败恢复旧 `.bak`；单测/E2E 损坏历史/失败路径；范围如实记录 |
| 测试环境前台/锁屏/授权 | 所有新 E2E 后台封闭；环境跳过单列 | 不使用 AX 前台/系统授权；V-11 需 ffmpeg 时跳过；结束后清假服务/偏好/端口 |
| 范围过大（8 项） | 每项独立 commit + 定向检查；0-day 任一失败按裁剪顺序 | 固定裁剪顺序：I-10 → W-11 → A-10 → F-10 → B-10 → V-11 → O-12 → P-11；任一项不半交，顺延并记录 |

### 12.3 后续与候补池（不因本版未取而丢弃）

- **运营**：P-01 四平台只读预演（先 Discourse，真实测试账号需用户明确授权）、P-02 真实 L4 发布/回复与 unknown 恢复、P-04 多账号配额/团队审计、P-05 证据与规则包持续维护；P-11 只做本地身份观测历史，不升级真实平台 L3/L4。
- **其他主题**：F-06 有限表达式/断点续跑、W-07 持久 Webhook 投递、V-05 HDR/HLG、V-06 嵌套序列/总线、I-06 RAW/CMYK/PatchMatch/超大图分块、O-07 50k 流式/公式引擎/自由白板继续暂缓；下载/模型档案/DPP 适配/队列/视频/图像/办公的后续小项（如 P-11 全局历史导出、B-10 批量重链、A-10 单档案导出、F-10 历史 diff、W-11 优先级分组、V-11 更多自动重链策略、I-10 历史保留策略、O-12 历史导出/清理）保留在 `ROADMAP-BACKLOG.md` 候补池，后续按样本/证据逐步纳入。
- **文档**：`ROADMAP-BACKLOG.md` 为 8 个新编号建档并标 `已纳入 v0.9.39 规划`；分析报告原文不改写，后续只追加结论链接；实施后回填本稿 §14 实施记录与 `AGENT-HISTORY.md`；发版后同步 `ROADMAP.md`/`README.md`/BACKLOG 状态。

---

## 13. 规划检查记录（2026-12-18）

- 基线：`main` / `6d9b0ef7`（v0.9.38 已发版：tag `v0.9.38` → `ef6a0519` / 构建 679，闸门回执 `90e04344`，harness 8617/0，本地化 9184 键，WhatsNew 44 条）。规划分支 `feat/v0.9.39`（从 main 创建）；本轮只新增/更新规划与索引文档，未改产品代码、未构建/未跑测试、未发版、未推送。
- 已读：`docs/VERSION-PLANNING.md`、`docs/ROADMAP.md`、`docs/README.md`、`docs/ROADMAP-BACKLOG.md`、`docs/ROADMAP-0.9.38-PLAN.md`（§14/§15）、`docs/ANALYSIS-*-2026-12-16.md`、`docs/IMPROVEMENT-ANALYSIS-2026-12-16.md`、`docs/OPERATIONS-*.md`、`docs/SIGNING.md`、`docs/OFFICE-SUPPORT.md`、`docs/MODULE-VIDEOPRO.md`、`docs/MODULE-IMAGEPRO.md`。
- 当前源码核实（2026-12-18，`git grep`/读实现，精确位置见各节）：
  - **P-11**：`PromotionIdentityObservation.swift:4-12`（Codable 字段）；`PromotionIdentityStore.swift:5-6,10,13-19,21-77`（not persisted/内存字典/verify）；`PromotionManagedAccountRow.swift:16,40-46,53`（最近观测/按钮）；`PromotionAccountManagementPanel.swift:40-54`（无历史入口）；`AutomationServer+PromotionSessions.swift:80,88,104-106`（verify 响应 observation）；`OPERATIONS-IDENTITY-VALIDATION.md:27`（后续账号中心统一展示观测/回执建议）。
  - **B-10**：`DownloadItem.swift:10,23`（fileURL/sha256）；`DownloadStore.swift:1183-1210`（missingFiles 扫描）、`:1981-2068`（HistoryItem decodeIfPresent）；`DownloadPanel.swift:938-941,1021-1030,1077-1080`（File deleted/Download Again/Verify File）；无 relink 代码/桥。
  - **A-10**：`AIProviderProfile.swift:11-70`（headers/keychainAccount/modelList）；`AgentPreferenceStore.swift:12-18,408-445`（profiles 持久化/增删）；`SyncAgentItems.swift:14-72`（同步不含 headers/keychainAccount）；`BackupService.swift:144-155`（备份域无 aiProfiles）；`AgentSettingsSection.swift:1378-1460,1758-1830`（服务列表/编辑器）；`AutomationServer.swift:932-943,5492-5510,5594`（既有 /ai/profiles）；无 import/export 文件格式/按钮。
  - **F-10**：`DPPAdapterStore.swift:285-314`（仅 refineDownloadRules 备份）、`:404-424`（persist 无备份）、`:426-472`（import/install）、`:509-522`（saveDraft 无备份）、`:560-593`（ImportError）；`DPPAdapterUpdates.swift:8-58`（更新检查不安装）；`DPPSettingsSection.swift:476-560`（Install Update/import/export，无历史）。
  - **W-11**：`ResidentQueueStore.swift:25-36,81-160,167-176,303-333`（Entry/ordered/cancel/statusRows）；`BackgroundAgentRunner.swift:85-145`（waitForSlot waiters 数组顺序唤醒）；`ResidentQueueSectionView.swift:4-102`、`JobsPanel.swift:126-150`（无排序入口）；`AutomationServer+ResidentQueue.swift:6-38`（无 reorder）。
  - **V-11**：`VideoEditorStore.swift:107-123`（SourceMedia 无 fileSize）、`:1432-1443`（rebuildSources missing）、`:1479-1496`（单条 relinkSource）；`TimelineCore.swift:576-588`（SourceRef 无 fileSize）；`MultiTrackEditorView.swift:569-600,628-636`（单条 Relink 菜单）；无批量扫描/预览。
  - **I-10**：`ImageProjectBackupHistoryCore.swift:8-84`（id/prune/select）；`ImageProjectPackageService.swift:320-500`（list/recover/recoverHistory）；`ImageProjectAuditSheet.swift:110-150,173-203`（历史列表/仅恢复）；`AutomationServer.swift:583,1537-1543`（recover/backups）。
  - **O-12**：各 `.bak` 写入点（`DocxParagraphEditorView.swift:286-288,304-306,384-395`、`DocxRevisionPanel.swift:320-325`、`PresentationTextEditorSheet.swift:301-305`、`PPTXCommentPatcher.swift:208-217`、`PresentationImageCropper.swift:101-110`、`PresentationViewerView.swift:631-633`、`SpreadsheetViewerView.swift:292-295`、`AutomationServer+Office.swift:414,460,523,558,598,632,662,705,805`、`BrowserToolProvider+DOMTools.swift:4962,5031,5077,5130,5198,5301`、`SpreadsheetXLSXWriter.swift:649,721`）；`OfficeSourceVersionIO.swift:169-172` 另存副本 .bak；无统一历史/恢复。
- **本规划稿只新增 `docs/ROADMAP-0.9.39-PLAN.md` 并更新 `docs/ROADMAP.md`/`docs/ROADMAP-BACKLOG.md`/`docs/README.md` 的规划状态；未改产品代码、未构建、未跑测试、未发版、未推送。下一步等用户确认范围或说「按默认开始」。**

---

## 14. 实施记录（2026-12-18，feat/v0.9.39）

> 状态：八项实现、定向 E2E、相关回归与文档收口已完成；2026-12-18 用户说「发」后已合并 main、推送并发布 v0.9.39（tag `v0.9.39` → `8313cfb7` / 构建 680，见 §15）。

### 14.1 交付与提交

- 分支基线：`main` `6d9b0ef7`（v0.9.38 已发版）；规划提交 `561dc29c`。
- 八项独立提交（按实现顺序）：
  - P-11 `b8a3dbfd`：`PromotionIdentityHistoryCore/Store/Sheet` + verify 记录/清理/桥/快照；`operations-identity-history` **29/29**。
  - B-10 `c77b2632`：`DownloadRelinkCore/Service` + Download 面板 `Locate File…` + 桥/快照；`download-relink` **23/23**。
  - A-10 `f664e70f`：`ModelProfilePortableCore/Service/Sheet` + 设置导入/导出/桥/快照；`model-profile-portable` **19/19**。
  - F-10 `45931818`：`DPPAdapterHistoryCore/Store/Sheet` + persist/saveDraft 快照/回滚/桥/快照；`dpp-adapter-history` **20/20**。
  - W-11 `405588ae`：`ResidentQueueOrderCore` + 队列排序/持久化/`wakeQueueWaiters`/UI/桥/快照；`resident-queue-order` **15/15**。
  - I-10 `b0f4a5e8`：`ImageProjectBackupHistoryCore` 扩展 + delete/clear-invalid/export + Audit Sheet/桥/快照；`image-project-history-manage` **17/17**。
  - V-11 `494e2677`：`VideoMediaRelinkCore/Service/Sheet` + `SourceRef/SourceMedia.fileSizeBytes` Optional + `applyBatchRelink` 一次 undo + 桥/快照；`video-project-relink` **32/32**。
  - O-12 `7f1c1a2a`：`OfficeBackupHistoryCore/Service/Sheet` + 全部 Office 原位写入口事务化 + 查看器入口/桥/快照；`office-backup-history` **17/17**。
- 收口提交（CHANGELOG `[Unreleased]` / What's New 0.9.39 / 本地化 / docs 回填 / 本稿 §14）见 `feat/v0.9.39` 顶部 docs commit。

### 14.2 验证矩阵（实测）

| 条目 | Harness（实际） | 定向 E2E（实际） | 相关回归（实际） |
|---|---|---|---|
| P-11 | `PromotionIdentityHistoryCore` 用例通过（全套 harness 8747/0） | `operations-identity-history` 29/29 | 既有 promotion 相关已在此前回归（本次收口复跑静态门） |
| B-10 | `DownloadRelinkCore` 用例通过 | `download-relink` 23/23 | 既有下载面在 B-10 落地时核对；静态门通过 |
| A-10 | `ModelProfilePortableCore` 用例通过 | `model-profile-portable` 19/19 | 既有模型档案面在 A-10 落地时核对；静态门通过 |
| F-10 | `DPPAdapterHistoryCore` 用例通过 | `dpp-adapter-history` 20/20 | 既有 DPP 适配面在 F-10 落地时核对；静态门通过 |
| W-11 | `ResidentQueueOrderCore` 用例通过 | `resident-queue-order` 15/15 | 既有队列面在 W-11 落地时核对；静态门通过 |
| V-11 | `VideoMediaRelinkCore` 用例通过 | `video-project-relink` 32/32 | `video-media-pool`、`video-project-pack`、`video-channel-export`、`video-delivery-verify`、`video-parity` 全过（5/5） |
| I-10 | `ImageProjectBackupHistoryCore` 扩展用例通过 | `image-project-history-manage` 17/17 | 既有 I-09 审计/历史面在 I-10 落地时核对；静态门通过 |
| O-12 | `OfficeBackupHistoryCore` 17 项用例通过 | `office-backup-history` 17/17 | `docx-edit`、`docx-paragraph-ops`、`docx-revisions`、`docx-comment`、`docx-parts`、`docx-textbox`、`pptx-edit`、`pptx-comments`、`pptx-image-crop`、`pptx-table`、`pptx-slide-order`、`xlsx-structure`、`spreadsheet-writeback`、`office-source-conflict`、`office-conflict-coverage`、`office-preservation` 全过（16/16） |

- 收口时：`bash tests/run.sh` **8747/0**、本地化 **9331** 键三语齐全、What's New **45** 条最新 0.9.39（`--require 0.9.39` 通过）、约定/格式/路由/定向静态门全过；Debug 构建（`CODE_SIGNING_ALLOWED=NO`）**0 警告**通过（最终收口改动后复建）。
- 未跑：release-gates / Release 双架构构建 / 发版脚本；未推远端。

### 14.3 偏差与边界记录

- P-11 历史只读展示、不参与授权；不改共享账号/会话语义。B-10 只重链 completed 缺失行、只改历史引用；有 hash 时必须 verified，大小仅做等值校验。A-10 只导出非内置档案（默认）；导入只追加不覆盖。F-10 回滚后默认禁用；`saveDraft` 也做覆盖前快照。W-11 重写 priority 为连续 0..N-1，不保留原始数值分组。V-11 仅同名匹配，不跨名模糊；apply 保留 source id/顺序与片段效果；扫描 depth≤4/≤3000。I-10 不提供删除固定 `.bak`；export 不覆盖已有输出除非显式 overwrite。O-12 仅 `.docx/.pptx/.xlsx` 建历史；JSON/CSV/TSV 保持旧 `.bak` 行为；`OfficeSourceVersionIO.saveCopy` 的输出备份也走 helper（临时 work 备份清理），`SpreadsheetXLSXWriter.updateStructure/patchConditional` 内部事务化，避免双备份。
- 测试环境：全部定向 E2E 后台/封闭实例、`--no-activate`；未触碰 `/Applications/Desire.app`；结束清理测试目录与 `me.siwi.Desire.automation`。

### 14.4 后续候补（不丢弃）

分析/候补文档中未取但合理的候选继续保留在 `ROADMAP-BACKLOG.md`：P-11 全局历史导出、B-10 批量重链、A-10 单档案导出、F-10 历史 diff、W-11 优先级分组、V-11 更多自动重链策略 / Browse 手动选择、I-10 历史保留策略、O-12 历史导出/清理等，后续按证据逐步纳入。

---

## 15. 发版记录（2026-12-18）

- 用户明确说「发」。`feat/v0.9.39`（`2abfc815`）ff 合入并推送 `main`；`scripts/release-gates.sh 0.9.39` 回执提交 **`9844736a`**（`releaseBuild=passed` 增量 Release 零警告、`smoke=passed` 48/48；harness/190/agentEval/perf skipped）；`release/v0.9.39` 冻结提交 **`8313cfb7`**（版本 0.9.39 / 构建 **680**，CHANGELOG/website zh/en/llms/sitemap 同步），已 ff 合回 main 并推送（main=`8313cfb7`）。
- `scripts/release.sh 0.9.39`（`DESIRE_SIGNING_ENV=~/.config/desire-signing/apple-env.sh`）脚本内 `tests/run.sh` **8747/0**、本地化 **9331** 键、What's New **45** 条最新 0.9.39、`check-rust.sh`（fmt/clippy/test）全过、闸门回执/版本断言通过。
- `release-local.sh` 用 Apple Development 身份（`5080CCBB…`，Team `F8JZTX6J52`）完成双架构 Release 构建（各 0 警告）与签名/打包/上传回验：arm64 `Desire-v0.9.39-macos-arm64.zip` **75,434,846 B** SHA-256 `475f14f5cb7388191086d8d6e7229f4e303b251b80f6e1c738023a116cd78065`；x86_64 `Desire-v0.9.39-macos-x86_64.zip` **79,183,278 B** SHA-256 `1471bb611bfb34ef5816810fd86c84b786a366ad796616bf597bfb6cd220c783`；`SHASUMS256.txt` **195 B** SHA-256 `21cb8b2988b68b3c2642d97cfe9d7042531417f3cd50881ef4127610441c2faf`；`rollout.json` **35 B** SHA-256 `60f59366bf387a9bb22e345db844dea3e56a18613240e1c40379c1c62c900fcf`。远端 digest 与本地校验三方一致；解包版本/架构/签名通过；无 Rosetta 跳过 x86_64 sidecar 执行握手（架构与签名已校验）；差量包未构建（可选）。
- tag `v0.9.39` → `8313cfb767a186a5e5365c2c8ec9132250cf734e`，Release https://github.com/browser-rs/Desire/releases/tag/v0.9.39 ；发版后回填 `ROADMAP.md`、`README.md`、`ROADMAP-BACKLOG.md`、`SIGNING.md`、`AGENT-HISTORY.md` 与本稿 §15。
- 清理：`defaults delete me.siwi.Desire.automation`；用户 `me.siwi.Desire aiActiveProfileID` 保持 `3A07FA2D-A9FA-48ED-A368-FE66B186E4CE`；无残留 dev/fake/测试进程与 8799/8877 监听；未触碰 `/Applications/Desire.app`。
