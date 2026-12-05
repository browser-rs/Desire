# v0.8.93 规划稿（2026-12-05）—— 传得动 · 收得净

> 主题：v0.8.92 把"跨设备 + 大文件"的通道打通了（blob 中转、文件互传、产物预览），
> 但通道的**大负载口径**还留着两处静默失败与一处已知残缺；跨设备存储的**清理**从
> 未做过。本版收口这三件事，外加两件基建/决策：测试套件内的前台借用、DevTools 2.0
> 的可行性与成本决策稿。
>
> 依据均为代码/文档实测（每条都带位置）；**不重复规划已交付项**（见文末「过期候选」）。

## 待用户审定

> 用户审定后开工：`本版做` = 下面 1–5 全做；也可以点名子集。每件独立验证、独立提交。

---

## 1. 远程大负载收口（P0 · 修真实缺陷）

**现状依据**

- `App/AutomationServer.swift:8399`（`readArtifact`）把 ≤10MB 的 PDF、≤5MB 的图片
  整份塞进**单帧** dataURI 回给手机（`:8414-8440`）。
- `Features/Remote/RemoteControlStore.swift:1549`（`pushPayload`）单帧直推，失败只
  进 `Self.remoteDebug`（`:1558`）。
- 服务端单帧硬顶 `MAX_PAYLOAD_BYTES = 32 * 1024`（`crates/api/src/modules/remote/
  remote_service.rs:13`，`remote_controller.rs:283` 拒收）。
- ⇒ 原文超过约 16KB（JSON 一层 base64 ×1.37、E2E 加密再 base64 ×1.37）的图片 / PDF
  **永远到不了手机**，两端都只表现为"转圈到超时"。文本路径（≤256KB 也是单帧，
  `:8444`）同样超限——只是小文本没撞上。

**增量**

- `readArtifact` 的图片 / PDF 改为**经 blob**（`to=controller`，与 v0.8.92 件 4 的
  片段同一形态）：回帧 `{ok, kind, mime, sizeBytes, blob, sha256}`；iOS 的
  `readArtifact` 自动取回、解密、校验后渲染（`PDFKitView` / 图片视图不变）。
  文本保持内联，但按**帧预算**收口（见下条）。
- `sendInner` 加**预算护栏**：序列化后超过 `MAX_PAYLOAD_BYTES` 的帧不再静默——fault
  日志点名帧类型与大小，并按类型处置（快照本来就自限 22k 字符；其余回一帧 `error`
  让手机侧显示原因）。`pushPayload` 的错误日志从 debug 提到 fault（限流：同类每小时一条）。
- 验收：`tests/remote-preview-e2e.py` 加节：200KB PDF、1MB 图片经 dispatch 回帧 →
  blob 取回 → SHA 一致、iOS 侧字段齐全；构造 40KB 文本帧 → 日志有 fault、手机收到
  `error`；既有小文本内联不回归。

## 2. 白板图片跨设备补齐（P1 · 跨设备一致收尾）

**现状依据**

- `Features/Sync/WhiteboardSync.swift:1-40`：白板域（0.6.8 第九域，默认关）collect 时
  把 image 块的 dataURI **剥成占位符** `__unsynced-image__`（截图数百 KB，超服务端
  单条 256KB），apply 时按块 UUID 从**本地板**回填——另一台设备没有那张图，看到的是
  占位符。这是白板同步唯一的功能性残缺。
- blob 通道已就绪（v0.8.92 件 3/4）：`POST /remote/blobs`、`GET /remote/blobs/{id}`
  （同账号鉴权、7 天过期、E2E 加密）。

**增量**

- 白板载荷（`WhiteboardSync.Payload`）加 `images: [{uuid, sha256, sizeBytes, blob}]`
  （可选键，旧载荷缺键 = 空）；image 块 content 改为 `__blob:<blobId>:<sha256>__`。
- collect：开启白板同步时，把**≤2MB 的图片块（每板最多 4 张）**上传成 blob
  （`to=sync`），载荷记清单；超限的仍用占位符（不改口径，日志点名）。
- apply：清单里的图若本地该块没有 → `GET /remote/blobs/{id}` 下载、解密、校验
  SHA-256、回填 dataURI；404（过期 / 被清理）→ 保持占位符，板内容不变。
- 服务端：`is_valid_recipient` 接受 `sync`（`to=sync` 的 blob 不进 desktop/controller
  的补投列表；`GET /{id}` 仍按账号隔离）。**零迁移**（`recipient` 已是 varchar(16)）。
- 验收：`tests/sync-conflict-e2e.py --domain whiteboard` 新节：A 板含 1 张截图（≤2MB）
  → B 收到板且**同一块**图片 SHA 一致；把 blob 行删掉模拟过期 → B 保持占位符不报错；
  超限图片（>2MB）仍占位符；旧载荷（无 images 键）解码不崩。

## 3. 同步存储健康：客户端墓碑与审计清理（P1）

**现状依据**

- 各凭据 Store 的删除记录只增不减：`Features/Password/PasswordStore.swift:56`
  （`pendingDeletions`）、`:452`（随 `SyncState` 落盘）；技能同步的删除清单
  （`SyncStore.swift` 的 `sync.agentSkills.state`）、冲突审计记录同样无上限。
- 服务端墓碑由 v0.7.21 的 GC 按游标 + 30 天宽限清理；客户端侧从未有过清理，长期
  使用（尤其多设备反复增删）后偏好文件与同步状态持续变大。
- 反向证据：`remote.receivedBlobIDs` 已有 300 上限（v0.8.92 件 3 自己做对了）——
  说明"有上限"是本仓既定口径。

**增量**

- 纯逻辑 `SyncRetention`（Foundation-only 进 harness）：按 **90 天** 与**每域 2000 条**
  双上限裁剪删除记录（90 天 ≫ 服务端 30 天宽限，裁剪不会让已同步的删除被"复活"；
  并列时先删最旧的）。
- 接入：`PasswordStore` / `PaymentCardStore` 保存路径、`SkillSyncState` 落盘、冲突审计。
- `/sync/status` 与 `/diag/health` 报每域删除记录数与被裁剪数（诊断可见）。
- 验收：harness（时间/条数/并列边界、裁剪后合并仍收敛）；E2E：造 100 条删除 → 计数
  正确 → 裁剪后另一台设备拉到的不再包含已过期记录且本地不复活；重启后不重复裁剪。

## 4. 测试基建续作：套件内按需借用前台（P2）

**现状依据**

- v0.8.92 件 7 只把借用-归还接到**运行器边界**与 focus-loan 套件；套件内部的
  "新窗口成为 key""屏上像素"步骤仍在整段拉前台或干脆跳过（`tests/e2e_guard.py`
  已有 `with_foreground()`，没有调用方）。
- 无头档依赖私有接口，结论尚未写死（`AGENTS.md` 只有"不成立就不做"）。

**增量**

- `tests/execution-e2e.py`（新窗用例）、`tests/batch4-e2e.py`、`tests/run-smoke` 类
  套件中需要前台的步骤改用 `with_foreground()`：只借用那几步、各 1–2 秒。
- 无头档：写一份短结论（依赖的私有接口清单 + 复现实验），**不做**，在 AGENTS.md
  与 `tests/README` 写死。
- 验收：三个套件在安装版开着、实例后台启动的条件下全绿；统一日志里每次借用有
  `focus returned after …` 行、总借用时长 ≤ 数秒；`tests/check-instance-targeting.py`
  零命中。

## 5. DevTools 2.0 可行性与成本决策稿（P2 · 只出结论，不承诺实现）

**现状依据**

- 现有 DevTools（Console / Network / Replay）按标签页收敛，能力停在"看日志 / 重放
  请求"；`docs/ROADMAP.md` 把 DevTools 2.0（Sources / Timeline / Storage Audit）列进
  候选池，但 WKWebView 的调试接口多为私有 API，可行性未验证。
- 决策先例：`docs/SAFEBROWSING-DECISION.md` 的写法（结论 / 验收口径 / 不做 / 风险）。

**增量**

- 调研并实测：`_WKInspector` / `WKWebView.inspectable`（公开）/ 私有 `_WKInspector`
  在 App Store 外分发（本站不分发 App Store）与本机运行下的能力边界；CDP over
  WebDriver 的可行路径；三条路线各给成本（人日）与风险。
- 产出 `docs/DEVTOOLS2-DECISION.md`：做 / 不做 / 部分做（Console 增强），
  **不写实现代码**。

---

## 不做（本版）

- **APNs / Widget**：需要 Apple 推送证书与推送服务，触发条件仍是"后台推送有真实场景
  且后端就绪"（v0.8.92 已把后端 blob/同步就绪，push 服务未起）。
- **Google Safe Browsing / Web Risk**：非商业许可 / 按量付费，已移除的 OpenPhish 也不再回。
- **passkey**：等 Apple 签发 private-key-credential entitlement。
- **对话跨设备同步**：既定不做（Remote 镜像已覆盖）。
- **分块渲染**：触发条件未到（需要 200MP 应用内内存剖析确认大头）。
- **应用内更新差量化**：候选池保留，本版不排（发版管线改动面大，单独一版）。

## 过期候选（已交付，勿再规划）

- **白板同步域 / 工作区同步**：白板是第九域（0.6.8）、工作区是第十域（v0.7.25）——
  本版只做**图片补齐**，不新建域。
- **旁路调用成本进账**：v0.8.91 已交付（title / critique / reflect / memory /
  readingList / bilingual / skillDistill / ocrTranslation / selectionAssist / research
  均经 `recordBypassUsage` / `attributeBypassUsage` 记到会话内消息）。
- **iOS 构建进 CI**：v0.8.92 已加（模拟器构建零警告）。

## 批次

1. **件 1 + 2 的服务端小改**（`to=sync` 白名单 + 帧预算护栏）：两端都能独立验证。
2. **件 2 的客户端**（载荷格式 + 上传/回填）：与件 1 的 E2E 共用 blob 通道。
3. **件 3**（纯逻辑先行 → 接线 → E2E）。
4. **件 4**（套件改造 + 无头结论）。
5. **件 5**（决策稿，可与其它件并行）。
6. 收尾：Release clean 零警告、perf-probe Release、What's New、目测清单。

## 风险

- **白板图片口径**：单图 ≤2MB、每板 ≤4 张是拍的口径；超限仍占位符（诚实限制，
  日志点名）。blob 7 天过期 → 过期后保持占位符、不破坏板。
- **帧预算护栏**：预算按序列化后字节判，可能误伤既有大帧（如超长工具结果的
  快照段）——先在日志里"只告警不拦"，观察一周后再拦（本版只做告警 + 明确回错）。
- **墓碑裁剪**：90 天口径依赖"设备至少 90 天上线一次"，否则已删条目可能在旧设备
  复活——服务端 30 天宽限 + 90 天客户端裁剪把这个窗口压到极小，但无法为零；写进
  `docs` 与设置页提示（同步类目说明里一句）。

## 闸门（发版前）

- 每件定向检查登记进 `tests/targeted.json` 并全绿；harness 全过；Release clean 零警告。
- 发版矩阵 = `run.sh` + `release-smoke.py` + 当版定向检查；全量只在用户点名时跑。
- CHANGELOG 只走 `scripts/changelog.py`；发版只在用户说"发"时触发。

## 实施记录（2026-12-05，分支 feat/v0.8.93，只提交不推送）

用户 2026-12-05 审定："全做 开始吧"。

| 件 | 提交 | 验证 |
|---|---|---|
| 1 远程大负载收口 | `1542a9fc` | harness 4900/0（帧预算）；`remote-preview-e2e.py` **40/40**（236KB PDF / 1.3MB PNG / 62KB 文本经 blob 取回 SHA 一致；40KB 帧被拦并回错）；Debug clean 零警告；iOS 模拟器构建零警告 |
| 3 客户端墓碑清理 | `4b81c6fa`（与件 2 同一提交，文件交叉） | harness 新增 16 项；各 Store 加载点接线；Debug clean 零警告 |
| 2 白板图片跨设备 | `4b81c6fa` | harness 新增 24 项；`whiteboard-image-e2e.py` **12/12**（两台顺序实例：字节一致、>2MB 占位、无重复 blob）；真库冒烟 32/32（新增 to=sync 两条） |
| 4 套件内借用前台 | `05b12442` | 无头档结论落档；execution-e2e 的 MUSCLE12 改为借用-归还并实跑 **30 项全过**。**欠账**：套件入口仍要求激活（多数块靠指针输入），按块 manifest 未做——不整段借 |
| 补强：整份产物下发 | `780110cc` | `artifactFile` → blob → 手机解密校验后交系统面板；预览 E2E 扩到 **44/44**（236KB PDF 逐字节一致、文件夹与索引外被拒）；iOS 模拟器构建零警告 |
| 5 DevTools 2.0 决策稿 | `docs/DEVTOOLS2-DECISION.md` | 只出结论：A（isInspectable + 入口）+ C（Console 增强）可行，自绘 2.0 不做；落地切片留待下一版 |

**踩到的**：白板图片上传被"必须配对"挡下（`to=sync` 是账号级，已放行）；补图后不写缓存
会让第二台设备重复上传；两台实例共享隔离偏好域，第二台要先 `/sync/cursors/reset`，
否则继承上一台的游标拉不到数据。
