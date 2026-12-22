# APIDebug 优化专项（2026-12-21）

> 分支 `codex/apidebug-improvements`，基线 `9ebc6b36`。VideoPro 四个提交已同步远端后快进合入本地 main；无冲突、未推送、未发版。本专项不添加新持久化字段或同步域。

## 现状与问题

已有 HTTP、SSE、WebSocket、环境变量、鉴权、cURL、收藏/历史与AI生成/解读，重点是可靠性和重负载体验。

- HTTP UI发送的取消回调没有任务代次判断，旧任务可能清掉新任务状态。桥等待发送直接调用传输，没有存入可取消任务，停止按钮不能真正取消它。
- SSE取消分支错误调用HTTP收尾，可能干扰后来启动的HTTP请求。
- `data(for:)` 完整载入响应后才裁剪2MB；展示上有限额，内存下载过程却没有这个边界。
- UTF8预览截在多字节字符中间时会误判二进制。完整坏字节与非法UTF8不能被“修复”为文本。
- 响应View在渲染时反复JSON解析/美化，并用单个SwiftUI Text布局大正文。
- WebSocket在resume时立即报连接成功，没有等服务端握手；接收消息也缺少显式大小限制。
- 请求区域最高318点固定限制，请求Body编辑与响应阅读不能自主分配空间。

## 实现

1. HTTP UI与桥统一使用Store持有的可取消Task，UUID代次守卫全部回执/错误/历史/收尾；取消或替换后旧结果无权写工作区。桥调用方取消也传到该Task。
2. SSE收尾只影响匹配代次的流状态，不再调用HTTP收尾。协议变化在Store内同步停止旧任务，移除View延迟onChange误关新连接的竞态；回归在真实API页面打开时切换协议。
3. HTTP响应下载到URLSession临时文件，读取文件大小后只载入2MB预览，离开函数关闭句柄并删除临时文件。仍完成整个下载，**不是2MB网络或临时磁盘上限**；时限沿原请求配置。
4. 预览只允许移除末尾合法的未完成UTF8标量，真实坏字节保留Base64路径；截断预览不尝试美化不完整JSON。
5. JSON美化后台执行、按响应代次缓存，取消传到工作任务；旧结果不能覆盖新响应。正文用只读NSTextView/NSScrollView，保留选择复制，只有正文变化才赋值。
6. WebSocket delegate确认握手后发布Connected，旧task回调无权影响新连接；单条接收消息限制2MB。
7. 请求/响应改为原生VSplitView，各自最小160点，可拖动分配高度。

## 验证契约

- `api-debug`：既有HTTP/鉴权/错误/SSE/WS/收藏/历史/页面路由回归。
- `api-debug-reliability`：本地延迟服务制造取消/替换竞态，断言旧请求不复活、不写历史、不清新发送状态；停止桥请求应在服务端释放前返回；2MB附近中文跨界仍为文本、实际字节数正确；握手挂起仍为Connecting、503失败从未Connected；真实工作区离屏渲染。
- Foundation核心：复用 `tests/api_debug_harness.swift` 定向编译执行，包含UTF8截断/坏字节/空响应等边界。
- `GET /api-debug/state` 增加派生 `formattedResponseReady`；`GET /api-debug/snapshot` 输出1440×900逻辑点真实工作区PNG。

## 实际结果

- 核心定向35/35通过；应用新增可靠性20/20、原有功能23/23。新增检查约10秒、原有约2秒；这些是回归耗时，不是交互延迟基准。
- 取消/替换的旧HTTP没有回写响应、没有清掉新发送状态、没有写入历史；桥停止在服务端释放前返回。SSE取消未干扰新HTTP。
- 2,098,178字节响应仅保留2MB预览；预览边界落在中文首字节后仍按文本展示，实际预览文本2,097,151字节。断言覆盖完整大小与截断标记。
- WebSocket服务端延迟握手时保持Connecting；503拒绝后从未发布Connected。既有成功握手与回显也通过。
- 最终Debug与本地化资源构建通过，未跑clean/Release/全量套件。约定/路由/工具夹具/实例寻址/定向登记通过；三语10505键齐全。
- 真实1440×900逻辑点工作区离屏快照已核对（Retina 2880×1800）；正文、标头、认证、响应、超时等术语修正后另补拍一次，无需重跑已绿功能套件。不是原生拖动延迟/FPS测量。
- 两次应用检查前后正式版profile/偏好mtime/SHA保持一致，测试均后台封闭启动，8799释放、临时服务与隔离偏好已清理。

## 后续迭代

- SSE字节解析离开主actor，事件/单行/日志总字节预算与批量发布；本轮未宣称解决高吞吐SSE性能。
- 多请求标签页与各自会话生命周期、未保存草稿保护、收藏分组/环境隔离、响应搜索与定位的快捷键整合。
- HTTP分阶段计时、重定向链、证书/连接诊断与响应文件另存；大响应临时磁盘预算。
- WebSocket关闭码/二进制消息操作与重连策略；以真实负载的交互延迟/内存峰值验证，不能用功能E2E代替性能基准。

## 提交状态

实现与定向检查：`bbd98c13`；本地分支 `codex/apidebug-improvements`，未推送、未合main、未发版。VideoPro已合回本地main，与本专项状态区分。

## 2026-12-23 重做：多标签 API 工作台（feat/apidebug-redesign）

> 基线 `main` `6c8c1080`（v0.9.50 发版后）；按 Apifox / Thunder Client / VS Code REST Client / Bruno / Hoppscotch 的共性重做交互，保留本地优先、无同步域、无新 Agent 工具名、不联网直到用户发送。

### 实现范围

- **多标签会话**：`APIDebugStore` 从单草稿改为 `tabs: [APIDebugWorkspaceTab]` + `activeTabID`，每标签独立草稿/响应/流/格式缓存/加载与错误状态；HTTP/SSE/WS 任务、取消代次、格式化缓存全部改为按 tabID 所有权，切换标签不打断后台请求，旧任务仍不能回写新状态；`newRequest/selectTab/closeTab/loadSaved/loadHistory`、`isDirty`（未保存点）与集合文件夹分组。
- **纯逻辑**：新增 `APIDebugInspectCore`（Foundation-only，已加入 `tests/run.sh`）——查询串解析/编码/URL 同步、Set-Cookie（含折叠头与 Expires 逗号）解析、`APIDebugAssertion` 声明式断言（状态码/耗时/标头/JSONPath/正文包含 + 操作符，输出 actual/detail）、cURL/JavaScript/Swift/Python 代码片段（按当前环境解析变量）、受限 JSON 预览树（节点/深度上限）。
- **模型兼容**：`APIDebugRequest.assertions`、`APIDebugSavedRequest.folder`、`APIDebugResponse.timing`、`APIDebugTiming`、`APIDebugCookie`、`APIDebugWorkspaceTab`、JSON 树节点等；旧持久化 JSON 缺键默认空/可选，不带新字段也能解码。`APIDebugNetworkMetricsCollector` 收集 URLSession 事务指标（DNS/TCP/TLS/TTFB/下载/总耗时）。
- **界面**：顶栏（上下文、保存状态、环境快捷按钮、保存、代码、AI 开关）；多请求标签条；集合/历史分栏 + 搜索 + 文件夹折叠 + 环境底栏；环境快捷编辑 popover（切换/编辑变量，进入完整管理 Sheet）；请求编辑器参数/标头/正文/认证/测试（JSON 编辑器填满请求区，查询参数与 URL 同步，断言行内编辑）；响应检查器正文（美化/原始/预览树）、标头、Cookie 表、真实时间线瀑布、断言结果（通过/失败/实际值）；代码片段 Sheet（4 语言 + 复制）；重做 AI 轨道（上下文脱敏徽标、输出卡、快捷操作）；WebSocket/SSE 消息面板（状态徽标、自动滚动、多行发送框）。
- **桥/文档**：`POST /api-debug/request` 可选 `assertions`，`POST /api-debug/save` 可选 `folder`，`GET /api-debug/state` 返回 request.assertions/saved.folder/response.timing；`docs/BRIDGE.md` 已同步；旧端点/字段/收集与历史上限不变。

### 验证

- `tests/run.sh`：**10653/0**（新增 16 项 API inspect 断言：查询/Cookie/断言/JSONPath/代码片段/JSON 预览/模型兼容）；本地化 **11251** 键，格式 **1411/0**；Sheet **186/186**；routes inventory ok；conventions **2094 文件零违规**。
- Debug arm64 构建：`BUILD SUCCEEDED`，**0 error / 0 warning**。
- 定向 E2E：`api-debug` **25/25**（新增 timing 字段、断言桥读写、保存 folder 分组）；`api-debug-reliability` **20/20**（取消/替换所有权、2MB UTF8 边界、WS 握手、1440×900 离屏快照）；离屏快照人工目检确认多栏布局、请求正文编辑器与响应检查器渲染。

### 本轮边界

- 未实现脚本执行（前置/后置 JS）与命令面板；保留为后续迭代，不用死 UI 占位。
- 多标签草稿为进程内会话状态（集合/历史/环境仍按既有 `apiDebug.*` 键持久化）；重启后打开集合或历史重新开标签。
- 未引入 Postman/OpenAPI 导入、GraphQL/gRPC 或 mock；`copy URL/cURL`、环境管理器等既有入口保留兼容。
- SSE/WS 收发仍沿用现有单连接流模型；只做展示与输入重做，不新增协议能力或同步域。

## 2026-12-23 增补：工作区持久化 · Quick Open · 交互完善

### 实现

- **多标签草稿跨重启持久化**：新增 `APIDebugPersistedTab` / `APIDebugWorkspaceSnapshot`（缺键默认、未知 section 回退）与 Foundation-only `APIDebugWorkspaceCore`（`snapshot`/`restore`：去重、上限 12、活动标签回退、失效 `savedID` 清空、WebSocket/SSE 非法 body 分区修复、未来版本拒绝）；Store 在 `apiDebug.workspace` 去抖 250ms 持久化，启动恢复 tabs/active/草稿/断言/分区；不持久化响应与流。草稿失焦重开仍在，`isDirty` 基线保留。
- **Quick Open（⇧⌘K / 顶栏搜索按钮）**：新增 `APIDebugPaletteCore`（纯条目构建/多词大小写检索/分组/上限 40，已进 `tests/run.sh`）与 `APIDebugPaletteView`：命令（新建/保存/代码片段/导入 cURL/复制 cURL/环境管理/AI/清历史）、打开的标签、集合、历史、环境；↑↓/↵/esc 键盘导航 + 自动滚动 + hover 选中；执行动作走 Store/回调，不改 Store 之外状态。
- **顶栏与上下文菜单**：顶栏搜索按钮（`⇧⌘K`）、`⋯` 菜单（复制 cURL/导入 cURL/管理环境/清历史）；标签右键（复制标签/关闭标签/关闭其他标签，`duplicateTab` 重置 request.id、保留区段、未保存点）；环境快捷弹层变量右键删除；JSON 预览树节点可折叠/展开（`@State collapsed`）。
- **桥/文档**：`GET /api-debug/state` 增加 `tabs` 摘要（id/title/method/protocol/url/dirty/isSending/isStreaming/requestSection/responseSection/savedID?/status?）与 `activeTabID`；`docs/BRIDGE.md` 记录 `apiDebug.workspace` 与 Quick Open。未新增端点/工具名/同步域/Rust。
- **验证**：harness **10662/0**（+9 工作区/命令面板断言）；本地化 **11264** 键、格式 1411/0、conventions **2097 文件零违规**、Sheet 186/186、routes inventory ok；Debug arm64 **0 error / 0 warning**；定向 `api-debug` **26/26**（新增工作区 tabs 元数据断言）、`api-debug-reliability` **20/20**；封闭实例同 dataDir 重启实测：请求名称/URL/方法/标头/正文/断言与活动标签分区均恢复（`quit` 后重开 `/api-debug/state` 核对）。SwiftUI 弹层/折叠树未另跑 AX 点击自动化。
- **仍保留边界**：未实现 JS 前置/后置脚本执行；未引入 Postman/OpenAPI 导入、GraphQL/gRPC/mock；SSE/WS 单连接流模型不变。
