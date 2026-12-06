# Rust 辅助程序设计稿（2026-12-06）—— `crates/tools` · `desire-tools`

> 目标：在 `crates/` 里新增**端上**的 Rust 扩展，给浏览器和智能体加它们现在没有的能力。
> 服务端两个 crate（`desire-api` / `desire-common`）不动。
> 依据为 2026-12-06 的代码与实测（`f1ddfa6d`；应用路径相对 `apps/macos/Desire/`）。下文每条"缺口"
> 都逐条 grep / Read 复核过（两个只读子代理的清单只当线索）。
> **2026-12-06 用户已定**：先做批 1；grep 这类常用工具直接进白名单预设，不用 Rust 重做；
> Rust 的定位是"写扩展浏览器和智能体的功能"，并且要留出扩展空间（见 §2.7）。

## 0. 结论

- Rust 侧是一个**扩展宿主**：薄二进制 `desire-tools` + 每个扩展一个 crate。加能力 = 加一个 crate、
  注册一行，协议 / 进包 / 签名 / Swift 客户端都不动。
- Rust 只做**没有现成工具**的事：静态读网页并抽正文、稳妥地读 xlsx / docx / pptx。
  系统工具或纯 Swift 能做的（grep / find、分段读文件、递归列目录、7z 等压缩包）就不进 Rust。
- **分三批**：① 扩展宿主 + 首批两个扩展 + 智能体的文件手；② 命令监督器 + 沙箱；
  ③ 网络层（本地代理）+ 下载引擎。
- 实测代价（最终构建，aarch64）：**7.9 MB / 架构**（thin LTO + 单 codegen unit +
  `opt-level=s`，裁符号；gzip 后 3.1 MB），冷启动 3.7 ms；二进制不随版本变化时差量成本为零。
  通用包多约 15.7 MB 安装体积、约 6.2 MB 下载体积。

## 1. 现状（已核实）

| # | 事实 | 位置 |
|---|------|------|
| 1 | `crates/` 只有服务端；根 `Cargo.toml` members = `crates/api`、`crates/common`。端上零 Rust，也不链接任何 C 库 | `Cargo.toml:2` |
| 2 | 智能体**没有**文件内容搜索 / glob 工具；`grep` 也不在命令白名单里。`runCommand` 属于"运行代码"档：非完全访问下**每次**都审批；完全访问下本来就绕过白名单——所以只加白名单并不让 grep 变得"直接能用" | `SystemCommandStore.swift:30-33,126-151`；`ToolRisk.swift:164-171`；`AgentSessionStore.swift:4671` |
| 3 | `readFile` 只有 `path` 一个参数；只认 UTF-8；只留**前** 60 000 字符 | `+Definitions.swift:96-100`；`+DOMTools.swift:1149-1153` |
| 4 | `listDirectory` 不递归、跳过隐藏项、只留前 200 条 | `+DOMTools.swift:1171` |
| 5 | xlsx / pptx 是 `/usr/bin/unzip -p` + 手写 XML 解析；docx 走 `textutil` | `SpreadsheetReader.swift:69`、`PresentationReader.swift:106`、`DocumentText.swift:16` |
| 6 | 压缩包只支持 zip 与 tar.gz；rar / 7z 明确"不支持"。**实测**：系统 `/usr/bin/tar`（bsdtar 3.5.3 / libarchive 3.7.4）能列能解 7z / tar.xz / tar.zst / tar.bz2 / zip | `ArchiveCore.swift:10-11,140`；`ArchiveViewerView.swift:194` |
| 7 | `readURL`：起一个离屏 WKWebView，每 100ms 轮询、最多 20s，加载完再固定等 500ms，取整页 `innerText`（含导航、页脚、广告）；阅读模式是手写打分的 JS | `URLReader.swift:35-60,126-127`；`UserScripts/reader-content.js:9` |
| 8 | `runCommand`：超时只对**直接子进程** SIGTERM→SIGKILL，孙进程会漏；输出超 64KB 即丢、结果只留 stdout 前 8000 + stderr 前 2000 字符；全应用没有进程组、没有任何沙箱 | `SystemCommandStore.swift:196-199,224-238,267-278`；`BackgroundCommandStore.swift:351-356` |
| 9 | Xcode 工程**没有任何脚本构建阶段**，且 `ENABLE_USER_SCRIPT_SANDBOXING = YES` | `project.pbxproj:183,251` |
| 10 | 发版：分架构构建（`CODE_SIGNING_ALLOWED=NO`）→ `codesign --deep --options runtime`（自签身份，无公证）→ 按文件 bsdiff 差量 | `release.yml:75,86,128,139`；`scripts/sign-app.sh:48-50`；`scripts/build-update-delta.py:147-155` |
| 11 | Rust 质量门跑在 **ubuntu**：`clippy -D warnings` + `cargo test` 必须在 Linux 上也绿 | `ci.yml:21-49`；`release.yml:31-41` |
| 12 | 被"WebKit 无 API"否决过多次、至今空着的两处：下载限速、响应改写 | `GeneralSettingsSection.swift:610`；`InterceptStore.swift:6-12`；`DNRConverter.swift:71` |

## 2. 架构

### 2.1 进程，不是库

不做 FFI 静态库，也不在运行时往应用里加载 Rust 动态库：那要进 app target、要桥接头文件，解析器
一旦崩溃会带走整个浏览器，签名与公证也过不去。独立进程里，一个畸形文档 / 网页最坏的结果是
"这次调用报错"。进程启动 3.7 ms，开销可以忽略。

### 2.2 一个二进制，不是多个

每次调用本来就是独立进程，隔离性不变；合成一个后网络依赖只链一次，签名、打包、握手、差量都只需
盯一个文件。"一个二进制"是批 1 的实现选择，不是架构上限——见 §2.7 第 3 层。

### 2.3 进包

- `scripts/build-sidecar.sh`：按 `$ARCHS` 逐架构 `cargo build --release --locked`，裁符号、`lipo`，
  拷进 `$BUILT_PRODUCTS_DIR/$WRAPPER_NAME/Contents/MacOS/desire-tools`；允许签名时用
  `$EXPANDED_CODE_SIGN_IDENTITY` 签一次。
- Xcode 工程加**唯一**一个 Run Script 阶段，并把 `ENABLE_USER_SCRIPT_SANDBOXING` 改成 NO——
  cargo 要写 `~/.cargo`、首次构建要联网拉 crate，沙箱化的脚本阶段做不到。
  **这是构建脚本的沙箱，与应用运行时的 App Sandbox 无关**：`ENABLE_APP_SANDBOX` 保持 NO（Agent
  要跑系统命令，永不重开）；它跟批 2 的可选命令沙箱也是两件事。
- `Cargo.lock` 入库，构建一律 `--locked`（Xcode 构建不会弄脏工作区）。**不钉 `rust-toolchain.toml`**：
  服务端镜像 `rust:1.100-trixie` 里已有 1.100，钉版本会在本机 / CI 触发额外的工具链下载；
  改为 CI 打印 `rustc --version` 与二进制 sha256，观察工具链漂移对差量的影响。
- CI 两个构建作业补 cargo 探测 / 安装 + `cargo test -p desire-tools`；发布闸门核对包内有该二进制、
  `lipo -archs` 含对应架构，并打印它的 sha256（与上一版比，判断差量是否为零）。
- **Rust 源码不进 app target**（现有规矩不变），进包的只有构建产物。

### 2.4 调用协议

stdin 第一行是 JSON 请求；stdout 是一行一条的消息流，以一条 `result` 收尾；日志只走 stderr。
参数走 stdin，不进 `ps`。

```
→ {"protocol":1,"command":"fetch","args":{…}}
← {"type":"result","protocol":1,"ok":true,"elapsedMs":12,"result":{…}}
   {"type":"result","protocol":1,"ok":false,"error":{"code":"…","message":"…"}}
```

退出码：0 成功 / 1 失败 / 2 用法错 / 3 策略拒绝 / 4 超时被杀 / 5 协议不匹配。

### 2.5 四条规矩

1. **不占端口**：一律 stdio，不监听 TCP（吸取"假端点占着用户端口"那次事故）。
2. **随父进程退出**：长驻模式读到 stdin EOF 即自杀并清掉自己的子进程；一次性命令有硬超时。不留孤儿。
3. **尊重 `--data-dir`**：产物只写 Swift 指定的目录（封闭实例里在 dataDir 内）；不碰 `~/Library`、
   不读写偏好和钥匙串。
4. **策略在 Swift**：路径授权仍走 `AgentWorkspace.resolve` + 访问档，sidecar 只做第二道规范化校验；
   每个命令在二进制里带硬上限（字节 / 条数 / 时间），调用方只能往下调。

### 2.6 兜底

二进制缺失或握手失败 → `SidecarClient.available = false`，相关工具回到今天的 Swift 路径。
辅助程序坏了只影响"快与好"，不让任何功能不可用。

### 2.7 扩展空间（三层）

```
crates/
├── api/  common/     服务端（不动）
├── ext/
│   ├── core/         desire-ext：协议类型 + Extension trait + 注册表（无重依赖）
│   ├── fetch/        desire-ext-fetch：静态读网页 + 正文抽取
│   └── extract/      desire-ext-extract：xlsx / xlsb / xls / ods、docx、pptx → 文本
└── tools/            bin desire-tools：宿主——读请求、查注册表、管上限、写结果；不含功能代码
```

1. **加能力不改地基**。新建一个 crate 实现 `Extension`（`spec()` 自述、`call()` 执行），在宿主的
   注册表加一行。每个扩展自带依赖与单测，改一个只重编一个。
2. **自描述**。`info` 返回每个命令的参数 JSON Schema 与读写性质。Swift 侧有契约测试核对工具定义
   与它一致；以后要改成直接由它生成工具定义，路是通的。读写性质只用于核对，审批策略仍由 Swift 决定。
3. **协议是边界，二进制不是**。stdout 是消息流、以 `result` 收尾，Swift 客户端第一天就按流读：
   批 2 的命令输出、批 3 的长驻服务（代理、下载）用同一套协议，不需要新协议。将来某个功能要独立成
   二进制（比如发布节奏不同），只要讲同一套协议，客户端不用改。

浏览器的功能和智能体的工具是同一批调用方：同一个扩展，查看器能用，智能体也能用。

## 3. 三批

### 批 1 · 扩展宿主 + 首批扩展 + 智能体的文件手

见第 4 节（8 件）。只读能力与 `readFile` 同一风险类：不审批、可并行。

### 批 2 · 命令监督器 + 沙箱（`run`）

- 增量：独立进程组、组级 TERM→KILL、事件驱动的退出检测、输出头尾各留一段（现在只留头部，而日志里
  有用的通常是尾部）、取消即杀整组、返回资源用量。可选 Seatbelt 模式 `readonly` / `workspace` /
  `network-off`。接入 `runCommand`、后台命令、MCP stdio 三处。
- 实测前提（2026-12-06，macOS 27.2.1）：`/usr/bin/sandbox-exec` 仍然有效——禁写、禁网络、子进程继承
  都成立，没有弃用告警，每次多约 6 ms。两个坑：白名单子目录必须用**真实路径**（`/tmp` 是符号链接，
  写 `/tmp/…` 不匹配）；要放行 `/dev/null` 与临时目录，否则 zsh 的启动脚本都会报错。
- 它是已弃用但仍存在的系统程序：运行时探测，不可用就明示"未沙箱"，不把它当唯一的安全边界。
- 审批策略先不动（2026-12-06 用户同意按建议）。

### 批 3 · 网络层

- 本地代理：返回假响应、改请求头、网络节流——正是现状 #12 里两处"等一个代理层"的空白。
  **已落地**（3a 节流/规则/账本，3b HTTPS 检查；见 §10.6/§10.7）。
- 下载引擎：限速、多段并发、断点续传、校验和。**已落地**（v0.8.97，见 §10.8；
  限速由本地代理承担，引擎做多段 + 校验和 + 暂停/恢复）。
- 这批牵涉长驻进程、与用户自有代理的串联、回环 / 内网地址不走代理等约束，体量更大，届时单独出设计。

### 明确不做

- 用 Rust 重写 grep / find / 分段读文件 / 压缩包（系统工具与 Swift 已够用）。
- 用 Rust 重写 PDF（PDFKit + Vision 已经够用）、MOBI（纯 Rust 的 `mobi` crate 2022 年后停更，
  Calibre 路径保留）、向量嵌入（已有 CoreML）、ffmpeg、同步引擎。
- Rust 里写产品逻辑或 UI；iOS 端接入。
- 老的 `readability` crate（2023 年底后没更新），正文抽取用 `dom_smoothie`（在维护）。

## 4. 批 1 拆件（现状依据 → 增量 → 验收）

| 件 | 现状依据 | 增量 | 验收 |
|----|---------|------|------|
| 1 扩展骨架 | #1、#11 | `crates/ext/core`（协议、`Extension` trait、注册表）+ `crates/tools`（宿主：分发、`info` 自描述、退出码、超时与输出硬上限）。单测夹具含中文与畸形输入 | `fmt` / `clippy -D warnings` / `cargo test -p desire-tools` 本机与 Linux CI 全绿 |
| 2 进包 | #9、#10 | 第 2.3 节全部 | Debug 与 Release clean build 零警告；`codesign --verify --deep --strict` 通过；能从 `.app` 里跑 `desire-tools info`；两个架构包切片正确 |
| 3 Swift 接入与兜底 | — | `Features/Agent/SidecarClient.swift`：定位、`Process` + 管道、按流读、握手、超时、输出上限，失败按 `Error: ` 约定返回；桥 `GET /sidecar/info`；契约测试；`tests/targeted.json` 新增 `sidecar` 区域 | 把二进制改名后相关工具回到旧路径（定向 E2E） |
| 4 读网页扩展 | #7 | `fetch`：静态取页 + 正文抽取（标题 / 作者 / 正文 / 摘要 / 语言 / 链接），字节与时间上限。`readURL` 先走它，正文过短或需要 JS 渲染时自动回到离屏 webview；一次性读不再起 webview。UA 与代理沿用现有设置 | 静态文章页耗时与正文命中率对比（目标耗时 ≥5×）；JS 渲染页回退成功；190 的 readURL 用例不变 |
| 5 文档扩展 | #5 | `extract`：`calamine`（xlsx / xlsb / xls / ods）+ `quick-xml`（docx / pptx 的段落、标题、表格、批注、备注）→ Markdown / JSON；`readSpreadsheet` / `readPresentation` / `readDocument` 走扩展，旧路径保留为兜底 | 同一批夹具（合并单元格、共享公式、日期、批注）新路径不弱于旧路径 |
| 6 常用只读命令 | #2 | 白名单预设加 `grep` `find` `ls` `cat` `head` `tail` `wc` `file` `diff` `stat` `du` `which`（macOS 自带、纯读取），存量白名单一次性并入。**不新增审批档位**：`gate` 里的"命令级允许列表"本来就对名单内的二进制免逐次审批（2026-12-06 复核后更正了此前的误判），`rg` 不装就不进预设 | harness：全新安装 / 存量并入 / 并过之后删掉的不会被加回。E2E：受限档下 `runCommand grep` 直接出结果、白名单里能看到这批工具 |
| 7 读文件与列目录 | #3、#4 | 纯 Swift：`readFile` 增 `startLine` / `endLine` / `tail` 与编码识别（BOM、UTF-8、GB18030），结果带总行数；`listDirectory` 增 `recursive` / `glob` / `limit` | harness（分段、编码、glob）；E2E 读到 6 万字符之后的内容 |
| 8 压缩包 | #6 | 不用 Rust：`listArchive` / `unzipArchive` / 压缩包查看器对 7z / tar.xz / tar.zst / tar.bz2 分流到系统 `tar`；解压前预检（绝对路径、`..`、链接、条目数、总大小） | 四种格式的列表与解压正确；恶意包被拒且不落文件。rar 未实测，如实标注 |

Rust 依赖（2026-12-06 查过 crates.io 的最近发布时间，都在近三个月内发过版；`encoding_rs`、`serde`
当时没查到，落地时补核）：`calamine` `quick-xml`、`dom_smoothie`、`reqwest` `tokio` `rustls`、
`rustix`、`serde` / `serde_json`。
许可证原则与"不内置 ffmpeg"同一条线：只用 MIT / Apache / BSD 类宽松许可，落地时以 Cargo 元数据逐个核。

## 5. 实测数字（2026-12-06，本机 arm64）

- 探针（tokio + reqwest + rustls + serde + rustix）：Release **4.28 MB**，裁符号 3.50 MB，
  gzip 1.56 MB；只链接 `libSystem` 与 `libiconv`。依赖冷编 15.6 秒（10 核）。冷启动 3.7 ms。
- 最终二进制（ping + fetch + document）：默认 release 10.3 MB → 裁符号 9.3 MB →
  thin LTO + 单 codegen unit + `opt-level=s`：**7.9 MB 裁符号、gzip 3.1 MB**；
  `opt-level=s` 的压缩率明显更好（3.1 vs 3.7 MB）。
- 对照：现在每个架构的发布包 54–56 MB，差量 5–6 MB。
- 系统 `tar`：bsdtar 3.5.3 / libarchive 3.7.4，7z（含 lzma2）/ tar.xz / tar.zst / tar.bz2 / zip / xar
  均能创建、列出。rar 没有样本，未测。
- 本机工具链 rustc 1.100.1，只装了 aarch64 目标（本地要出双架构产物需一次性
  `rustup target add x86_64-apple-darwin`）。

## 6. 风险

1. **CI 构建镜像里有没有 cargo 没核实**（不是本机）。实现的第一步就是探测；没有就在工作流里装 rustup。
2. **差量稳定性**：Rust 构建不保证逐位可复现。CI 打印 sha256 观察；若每版都变，再改成"只在改动
   sidecar 时重编"。
3. **`ENABLE_USER_SCRIPT_SANDBOXING = NO`**：关掉后工程里唯一的脚本就是我们自己这一行。
4. **首次构建时间**：冷编每架构几十秒，之后秒级；每次 Xcode 构建多一次 cargo 空跑。
5. **只读命令档靠"危险开关表 + 路径策略"**：表是手工维护的，所以名单从短开始，不认识的参数一律
   回到审批。

## 7. 审定记录

- 2026-12-06 用户："先按照建议来吧"——先做批 1，批 2 的审批策略不动。
- 2026-12-06 用户："grep 这些常用的直接加到预设的白名单里面就可以了"——件 6 照此落地；
  搜文件、分段读、压缩包三件不进 Rust。
- 2026-12-06 用户："是否预留扩展的空间"——按 §2.7 的三层设计。

## 8. 实施记录（2026-12-06，批 1）

| 件 | 提交 | 验证 |
|----|------|------|
| 1 扩展骨架 | `bdd58af2` | clippy `-D warnings` 干净；core 3 + 进程级 7 项测试 |
| 6/7/8 文件手 | `7db463f5` | harness **5120/0**（+70 项）；`tools` 定向 **35/35**（+15 项，含 xlsx/docx 工具级用例）；Debug 构建零错误 |
| 2/3/4/5 扩展宿主 | `8ab2d001` | cargo 测试 fetch 5 + extract 7 全过；`sidecar` 定向 **25/25**（含 xlsx / docx / GB18030 表格）；Debug 构建零错误；**Release clean build 零警告**（本机只出 arm64——工程默认架构；x86_64 切片由 CI 的 `ARCHS=x86_64` 作业验证，与 app 本身同口径），包内二进制 7.84 MB、`flags=runtime`、Team 一致、`ping` 正常 |

**落地与设计稿的差异**（都已反映到上文）：

1. **没有"只读命令档"**：复核 `gate` 后发现"命令级允许列表"本来就对名单内二进制免逐次审批，
   加白名单就够（用户 2026-12-06 的判断是对的）。件 6 缩成"扩预设 + 存量一次性并入 +
   更正 `runCommand` 的过时描述"。
2. **搜文件 / 分段读 / 压缩包不进 Rust**：grep/find 与系统 `tar` 实测够用；Rust 只做没有
   现成工具的事（静态读网页、稳妥读 OOXML）。
3. **不钉 `rust-toolchain.toml`**：镜像里已有 1.100，钉版本会触发额外下载；改为 CI 打印
   rustc 版本与二进制 sha256 观察漂移。
4. **体积比探针大**：加了 dom_smoothie / calamine / quick-xml / zip 后默认 release 到
   9.3 MB，用 LTO + `opt-level=s` 压到 7.9 MB（gzip 3.1 MB）。差量只在二进制变化时产生。
5. **pptx 备注按 rels 映射**：`slideN` 与 `notesSlideM` 的编号不保证一一对应，按
   `ppt/slides/_rels/slideN.xml.rels` 里的 Relationship 找。
6. **rar 仍未支持**：系统 tar 能读 rar 的说法没有样本可证，工具描述如实标注"不支持"。
7. **readURL 的耗时对比只到量级**：本地文章页 `fetch` 14ms；旧路径固定 500ms 结算 + 页面
   加载，≥5× 成立，但没有做真实站点的对照跑。

## 9. 批 2：命令监督器 + 沙箱（2026-12-06 实施）

- `run` 扩展（`crates/ext/run`）：独立进程组（超时 / 取消时 TERM → 1s → KILL **整组**）、
  头尾各 64KB 的输出捕获（报告总字节与是否截断）、rusage（CPU / 峰值 RSS）、
  可选 Seatbelt：`readonly`（临时目录之外禁写、禁网络）/ `workspace`（只允许写工作区）。
  沙箱不可用**明确失败**，不静默降级；profile 里的路径用真实路径（`/private/tmp`）。
- `runCommand` 先走它（`SidecarClient` 可用时），任何失败回退内置 Process 路径。
  设置入口：AI → System Access → Command Sandbox（Off / 只读 / 工作区可写，默认 Off）；
  审批策略不变（2026-12-06 用户决定）。
- 验证：`cargo test -p desire-ext-run` 9 项（含孙进程整组击杀、两档沙箱、大输出头尾、
  流式事件）；`sidecar` 定向 33 项（含事件行在结果行之前、宿主被杀整组带走）；
  `tools` 定向扩到 42 项（后台命令全量日志尾部 + 取消整组）。
- **流式事件已就绪**：stdout 可以带 `{"type":"event","event":"output","chunk":…}` 行
  （`Extension::call_streaming`，默认退化成一次性 `call`）；`run` 边跑边发，结果行仍在最后。
  宿主被 SIGTERM/SIGINT 时 `run` 带走整个子进程组（客户端超时 / 应用退出不留孤儿）。
- **后台命令已接入**：`BackgroundCommandStore` 优先走监督器——输出块经流式事件逐块写进
  作业日志（全量，不再只有头尾），取消/超时由宿主带走整组；`DESIRE_JOB_ID` /
  `DESIRE_LOG_FILE` 经 `env` 参数传进去。sidecar 不可用时回退原 Process 路径。
  重试、依赖、队列、恢复逻辑保持不动（两条路径共用同一个收尾）。
- **仍未接**：MCP stdio 是长驻交互进程，需要会话模式，不在本批假装做了。
- 边界：`sandbox-exec` 是已弃用但仍随系统的程序；profile 只约束文件写与网络，读仍按
  用户权限放行（与 `readFile` 的路径策略同一口径）。

## 10. 批 3 设计（网络层，待审定）

### 10.1 现状依据（已核实）

- 代理只有"指向用户自己的代理"这一种用法：`ProxySettings`（HTTP CONNECT / SOCKS5）→
  `WKWebsiteDataStore.proxyConfigurations`（`ProxyWebStores.apply`，改它会中断该 store
  上正在进行的网络操作、下一次加载生效）；没有 PAC、没有认证、没有按站点绕过。
- **真网络节流**被"WebKit 无 API"否决过多次（`docs/ROADMAP-0.8.57/0.8.64/0.8.66`）；
  **下载限速**同理（`GeneralSettingsSection.swift:610`）。
- 响应改写停在声明式规则：`InterceptStore` 只能 block/redirect，**给不出响应体**
  （`InterceptStore.swift:6-12` 明写"需要 Service Worker / 代理层——future work"）；
  DNR 的 `modifyHeaders` 被丢弃（`DNRConverter.swift:71`）。
- 实测记录（v0.8.95 代理工作）：回环 / 内网地址**不走** `proxyConfigurations`。

### 10.2 结论：先做**不碰 TLS 的本地代理**（3a），MITM 单独审定（3b）

一个长驻扩展 `desire-tools serve proxy`（会话模式，协议里预留的事件流）：

- 只监听 `127.0.0.1` 的随机端口，握手事件 `{"event":"ready","data":{"port":…}}`；
  app 把它写进 `proxyConfigurations`（用户自己的代理作为**上游**串联，不再直连）。
- **3a（不需要证书，建议本批做）**：
  1. **节流**：每连接带宽上限 + 延迟 + 抖动（令牌桶 + 定时器），CONNECT 隧道与明文
     HTTP 都按字节限速——"真网络节流"与"下载限速"两个被否过多年的空白由此补上；
  2. **按主机阻断 / 放行**：HTTPS 只看 CONNECT 的 host（看不到路径，如实标注）；
  3. **流量账本**：host + 字节 + 连接数（HTTPS 没有 URL 级明细）。
- **3b（需要 MITM，单独审定）**：本地 CA + TLS 终止 → 响应 mock、请求头改写、
  URL 级日志。代价是用户要在钥匙串里信任一张本地 CA（私钥只在本机、可一键删除），
  默认关闭。**没有用户明确点头不做**。
- 下载引擎**不单独立项**：网页下载与媒体下载都经过 webview → 本地代理，节流即覆盖
  "下载限速"；校验和/多段并发留给以后的独立需求。

### 10.3 约束与边界

- 回环 / 内网地址不走代理 → **本地页面节流不了**（如实标注，不做假开关）。
- 桥（127.0.0.1:8799）、RemoteControl、MediaExporter 保持直连（前两者本来就是回环 /
  局域网；MediaExporter 是刻意旁路）。
- 代理开关**默认关闭**；开启后对已开页面是"下一次加载生效"（与现有代理文案一致）。
- 进程随 app 退出（stdin EOF 自杀），不占固定端口，不做认证（只绑回环）。

### 10.4 验收

- 本地 HTTP fixture 经代理下载固定大小的文件：实测吞吐落在设定带宽 ±20% 内；
  延迟注入可测（首字节时间）。
- 按主机阻断：命中规则的 CONNECT 被拒（错误页/连接失败口径明确），放行规则不受影响。
- 账本能对上 fixture 的字节数；关闭代理后一切回到直连（190 全量不变）。
- `sidecar` 定向新增 proxy 段；`tools` / 190 复跑。

### 10.5 待你定

1. 本批只做 **3a**（节流 + 主机规则 + 账本），还是连 3b（MITM + 本地 CA）一起做？
   我建议先 3a：不碰证书、不改变信任面，先把两个"被否多年"的空白补上。
2. 节流的入口放哪：DevTools / 响应式模式旁边加"网络条件"下拉（Slow 3G 等预设 + 自定义），
   还是只给桥端点 + 设置页？

### 10.6 实施记录（2026-12-06，3a 落地）

| 提交 | 内容 |
|------|------|
| `0b985a10` | 协议 `Mode::Service` + `Context.control`；`proxy` 扩展（CONNECT/明文、令牌桶节流、主机规则、账本、HTTP/SOCKS5 上游）；`SidecarClient.startService`；`LocalProxy` + 设置 + `ProxyWebStores` 分流 + 桥 `/proxy/local` + 响应式栏"网络条件"菜单 |

- 验证：proxy crate **7/7**（转发、隧道、节流、两种规则、账本）；`network` 定向 **10/10**
  （节流实测 40KB @50KB/s = 0.86s、403 阻断、账本 41097 字节、关闭恢复直连；
  以及 **WebKit 真的走本地代理**——阻断 example.com 后导航，账本记到 21 次被拦请求）；
  `sidecar` 33/33、`tools` 42/42、harness **5126/0**、190 全量 **191/191**、
  Release clean 零警告。
- 两个真 bug 顺手修掉：`FileHandle.read(upToCount:)` 会等凑满 count 或 EOF——长驻
  服务的输出永远读不出来、后台日志其实攒到进程退出才到；改用 `read(2)`。
  `startService` 在服务进程还活着时读 `terminationStatus` 会抛 ObjC 异常直接杀应用
  （崩溃报告实测）；先判 `isRunning`。
- **已知边界**：回环/内网地址不走 `proxyConfigurations`（WebKit 行为），本地页面节流
  不了；Python 的 urllib 也按系统清单绕过回环，所以 `network` E2E 直接向代理端口发
  absolute-URI 请求来测。UI 的"自定义"档目前只能经桥或设置文件改。
- **3b 已获批并落地**（本地 CA + MITM → 响应 mock / 请求头改写 / URL 级日志），
  实现记录见 §10.7。

## 10.7 批 3b 实现记录：HTTPS 检查（本地 CA + TLS 终止）

用户 2026-12-06 同意后落地。默认关闭；开启前必须有本地 CA 并被系统信任。

**形态**

- CA 由 Rust 一次性命令 `mitm-ca` 生成（rcgen，ECDSA P-256），返回
  `certPem` + `keyPem`；Swift 侧 `MitmCAStore` 把两者存进钥匙串（账号
  `mitm-ca-v1`，封闭实例走 `FileKeychain`）。**私钥不落盘、不进日志、不经桥返回**。
- 信任走用户域：`SecTrustSettingsSetTrustSettings(cert, .user, nil)` /
  `SecTrustSettingsRemoveTrustSettings`，会弹一次系统授权窗——只在设置页按钮
  或桥 `POST /proxy/mitm/ca {"action":"install"}` 时发生，启动路径零动作。
- `LocalProxy.reload()` 在 `httpsInspection` 开启且 CA 存在时给 `proxy` 服务加
  `mitm` 参数（certPem/keyPem/hosts/mocks/requestHeaders）。CA 缺失时照常起
  代理（节流/规则仍可用），`/proxy/local` 的 `error` 说明原因。
- MITM 引擎（`crates/ext/proxy/src/mitm.rs`）：CONNECT 回 200 → rustls 服务端
  用 CA 现签叶证书（SAN 支持 DNS/IP，缓存按 host）→ 读请求头 → mock 命中直接
  回响应（不连源站）→ 否则改写请求头、作为客户端连源站（系统根 + 可选测试根，
  ALPN 固定 http/1.1）→ 强制 `Connection: close` 流式回传响应（节流照常生效）。
- 事件：MITM 连接的 `request` 事件带 `url`（`https://host/path`）与 `mocked`；
  Swift 记 `urls`（最近 50 条）与 `mocked` 计数，`GET /proxy/local` 可查。

**验收**

- proxy crate **10/10**：新增 `mitm_mocks_and_rewrites_headers_over_tls`——
  本地 TLS 源站用同一 CA 签证书，rustls 客户端信任 CA 后经 CONNECT：
  ① 透传响应回得来、源站收到改写后的 `X-Desire-Test: 1`；
  ② mock 命中返回 `mocked-body` 且源站连接数不变；③ 账本记到该 host。
- `network` 定向 **15/15**：经桥生成 CA → 用 Python `ssl` 以该 CA 校验代理叶证书
  → `GET https://example.com/mocked` 命中 mock（example.com 不被解析）
  → `/proxy/local` 的 `urls`/`mocked` 对上。套件开头断言 `startup.secrets == "file"`，
  非封闭实例拒绝运行（CA 会写钥匙串）。
- `sidecar` **36/36**（新增 mitm-ca 契约与生成检查）、harness **5128/0**、
  本地化 **5933 键**全绿。
- 信任安装/移除**没有自动化**：系统授权窗必须用户点按；UI 与桥端点都在，
  由用户目测。

**踩坑（改这块前先读）**

1. **rustls 的 CryptoProvider 不能靠 feature 自动选**：本 crate 原来启用 `ring`，
   而同一二进制里的 reqwest 启用 `aws-lc-rs`（feature 合并后两个都在），
   `ClientConfig::builder()` 直接 panic "could not automatically determine the
   process-level CryptoProvider"。单独跑 proxy 测试时只有 ring，测不出来——
   是 `cargo test -p desire-ext-proxy -p desire-tools` 一起跑才暴露。现在统一用
   `aws-lc-rs`（与 reqwest/rcgen 一致），不要再加回 ring。
2. **叶证书必须带 Authority Key Identifier**：rcgen 的 `IsCa::NoCa` 不写 AKI，
   rustls 客户端能过，但 OpenSSL（Python ssl）报
   `Missing Authority Key Identifier` 拒绝握手。`use_authority_key_identifier_extension = true`
   必须保持。
3. **TLS 收尾要发 close_notify**：直接 drop `StreamOwned` 会让对端读到
   "peer closed connection without sending TLS close_notify"（Python 直接抛错）。
   服务端在 mock/正常两条返回路径都 `send_close_notify()` + flush；测试源站同理。
4. `SecTrustSettingsCopyTrustSettings` 的第三参在当前 SDK 是
   `UnsafeMutablePointer<CFArray?>`（不是 `CFTypeRef?`）。
5. v1 限制（如实标注）：**每个连接只处理一次请求-响应**（转发强制
   `Connection: close`）；`wss` 升级后的双向流会被断开；只支持 HTTP/1.1
   （ALPN 固定）；证书固定的应用会失败；信任安装需要用户授权。


## 10.8 v0.8.97：下载引擎（`desire-tools download`）

**形态**

- 长驻服务：`ready{started}`（服务已起）→ 探测 → `meta{total,segments,supportsRange,resumable}`
  → `progress{received,total,speed}`（250ms）→ `done{path,bytes,sha256,segments,elapsedMs}`。
  控制行：`pause`（停在各分片当前偏移）/`resume`/`cancel`（删分片与半成品）。
- 分段：`Range: bytes=…`，默认 4 连接、每段 ≥1 MiB（可传 `connections`/`minSegmentBytes`）；
  服务器忽略 Range（探测返回 200）时单段回退。分片写 `<path>.partN`，完成后按序拼接并
  边拼边算 SHA-256；可选 `expectedSha256` 不匹配即失败并删产物。
- 代理：可选 `proxy`（http CONNECT / socks5）与 `headers`；Swift 侧本地代理运行中传它
  并限 1 连接（节流按连接计，多段会把带宽放大 N 倍）。
- `DownloadStore` 新建 URLSession 行优先走引擎（`resumeData` 续传仍走 URLSession）；
  启动失败一次即本进程回退；`GET /downloads` 暴露 `sha256` 与失败原因 `error`。

**验收**

- Rust 单测 6/6：4 段并发 + SHA-256、Range 不支持回退、校验和不匹配删产物、
  暂停/恢复完成、取消清分片、分段规划边界。
- `network` 20/20：引擎下载完成并带 SHA-256、经本地代理被阻断、暂停后字节冻结、
  恢复后续传完成；`sidecar` 37/37（契约 + 生成）、harness 5130/0。
- 实测坑：① 服务必须先 `ready` 再探测——单次失败不能表现成"启动失败"，否则调用方
  会禁用引擎；② `read_head` 不能块读（会吞请求体开头）；③ 明文转发必须带请求体
  （Content-Length/chunked），否则任何 POST 经代理都会挂。


## 10.9 v0.8.98：网络语义收真

- **共享令牌桶 + 按主机节流**：`SharedLimiter`（债务模型）被所有连接/方向共用；
  `Throttle.hosts` 空 = 全部，命中才限速/加延迟。验收：两条并发 40KB @50KB/s ≥1.2s
  （旧实现各自 ~0.8s）；proxy 13/13。
- **MITM 长连接 + 排除清单**：同一客户端 TLS 连接循环处理请求（定长/chunked/无体/EOF
  四种 framing），上游仍每请求短连接；`excludeHosts` 命中的 host 直接隧道；Upgrade 回
  502 并提示排除清单。验收：同连接两请求、排除主机无 URL 日志、Upgrade 明确报错；
  proxy 16/16。
- **下载跨重启续传**：暂停写检查点，引擎 `keepPartial` + `expectedTotal`（不一致即清分片
  重下）；应用退出 = shutdown 保留分片（cancel 才删）。验收：`download-resume` 8/8
  （暂停 1.4MB → 退出 → 同 dataDir 重启 → 恢复 → 字节不回 0、SHA-256 一致）。
- **网络检查器**：事件上限 200，桥 `events` / `reset`，面板过滤/复制 JSON/一键排除主机。
- 本版闸门：harness 5140/0、network 25/25、tools 49/49、sidecar 37/37、agent-eval
  186/186、perf-probe 7/7（冷启动 242ms）、Release clean 零警告。
