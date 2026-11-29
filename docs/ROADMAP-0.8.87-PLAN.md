# v0.8.87 规划稿（2026-11-29）—— 端上翻译 · 日常入口 · 找得到（不花配额）

> **主题叙事**：v0.8.85/0.8.86 把 ImagePro 做到了专业内核 + 看得见（智能选区/
> 人像/画质/动作回放），本版把镜头转回**每天都会用到的浏览器**：翻译不该把页面
> 送给第三方挂件、也不该每次都烧模型配额；地址栏该能 `gh rust` 直达；划词翻译
> 该在本机就完成。Apple `Translation` 框架的整页翻译在 Reader（v0.8.43）与电子书
> 里已经跑通，本版把它**升为网页翻译的一级引擎**，AI 双语退为"高质量档"，两条
> 管线共用术语表与缓存。再补地址栏搜索引擎关键字与 Agent/批量的端上翻译入口，
> 最后收口可发现性（ImagePro 首启提示、What's New）与评估。
>
> **规模**：12 件（Track A 四主题 10 + Track B 实测与收口 2），四批实施。
>
> **规划前核实（2026-11-29，HEAD `b83529c2`）**——以下**已存在，本版复用不重写**：
> - **系统翻译已可用**：`ReaderTranslationModel`（v0.8.43）已用
>   `Translation.TranslationSession` 做阅读模式整页翻译：8 段一批、批间回填、
>   按页+语言缓存、语言对自动检测；电子书整章翻译同管道。
> - **本机语言对实测**（2026-11-29，`LanguageAvailability`）：en→zh-Hans /
>   zh-Hans→en / ja→zh-Hans 均 `supported`（无需下载即可用）。
> - **网页双语块管线**：`BilingualReadingService` 已有块收集/回填 JS
>   （`data-desire-bi` 序号）、块级缓存 `TranslationCache`（urlKey+hash+序号）、
>   host 级术语表 `TranslationGlossaryStore`、对照/替换两模式、导出 Markdown。
> - **划词卡**已有 AI 翻译/解释入口（SelectionAssistService）。
> - **Agent 侧**已有 `translatePage` 以外的文本翻译旁路（双语/标题/摘要）；
>   文档读取（PDF/EPUB/TXT）与 Job 队列/产物登记均现成。
> - **旧网页翻译 = Google 远程挂件**：`TranslationService` 注入
>   `translate.google.com/translate_a/element.js`（页面内容出第三方；离线不可用；
>   脚本被拦即整块不可用）——**本版替换掉**。
>
> **口径纪律**：像素/文本断言读落盘或 DOM；系统翻译是 Apple 黑箱（质量/时延不
> 跨版本承诺），只承诺"语言对 supported 时可用 + 流程正确 + 不烧模型"；质量
> 对比用固定 fixture 人工抽检，不写死阈值。CI 无法保证系统翻译语言包，评估
> 一律本地专属（同 E19 惯例）。

## 存量收口（审计实锤，随批 1–4 修）

| # | 缺口 | 证据 | 影响 |
|---|------|------|------|
| S1 | **网页翻译靠 Google 远程挂件** | `TranslationService` 注入 translate.google.com 脚本 | 页面内容出第三方、离线不可用、被拦即死 |
| S2 | **网页没有端上翻译**：只有 AI 双语（烧配额）与 Google 挂件 | `TranslateBar` 的 `service`/`bilingual` 两态；无系统引擎 | 日常翻译每页都花 token |
| S3 | **术语表只服务 AI 管线** | `TranslationGlossaryStore` 只在 `BilingualReadingService` 用 | 端上引擎译名不一致 |
| S4 | **翻译缓存不区分引擎/语言** | `TranslationCache` 键 = urlKey，页面块不分引擎 | 切引擎命中错译文的风险；无法分别统计体量 |
| S5 | **划词只能 AI 翻译** | `SelectionAssistService` 的翻译动作走旁路档案 | 简单句也要一次模型调用 |
| S6 | **Agent 翻译只能烧 token** | `editImage`/文本工具无端上翻译入口；`translatePage` 工具不存在 | 批量/长文翻译成本高 |
| S7 | **批量文档翻译缺失** | 无 PDF/EPUB→译稿的 Job 流程 | 文档翻译只能一段段复制 |
| S8 | **Reader 与网页口径分叉** | Reader 用系统翻译+自有缓存；网页用 AI/Google | 同一页面两种结果、两套缓存 |
| S9 | **ImagePro 缺首启引导** | v0.8.86 规划遗留；新用户不知道专业功能在哪 | 可发现性 |

## Track A — 四主题（9 件）

### ① 浏览器基础（旗舰：端上翻译，3 件）

**1. 端上整页翻译（系统 Translation 引擎）**（S1/S2，P0）
- 复用 `BilingualReadingService` 的块收集/回填（`data-desire-bi`），新增
  `SystemPageTranslationService`：`TranslationSession` 分批（8 段/批）→ 逐批
  回填 → 完成落缓存；支持**替换式**与**对照式**（沿用现有 body class 切换）。
- 翻译条三档：**端上（默认）** / AI 双语（高质量） / 关闭；进行中显示
  `n/总块数` 与引擎。
- **移除 Google 挂件路径**（`TranslationService` 的远程脚本整体退役，保留
  接口名给兼容，内部改走端上）。
- 无 URL（离线副本）只做会话内缓存；页面重导航后按缓存回填。
- 验收（本地 fixture 静态英文页 ≥20 段）：点端上翻译 → 页面 ≥90% 块含 CJK；
  **假端点 `/requests` 零新增**（端上不触发模型）；重开同页零翻译会话
  （缓存命中计数器断言）；`translate.google.com` 无任何请求。

**2. 语言对能力与回退**（S2，P0）
- 入口先用 `LanguageAvailability.status` 判 supported：
  - supported → 直接开跑；
  - unsupported → 明确提示"系统翻译不支持该语言对"，给"用 AI 翻译"一键切换
    （不静默失败、不无限转圈）。
- 端上翻译失败（会话中断/取消）保留已回填块，错误如实显示；重试可续。
- 设置页"翻译"分区：默认引擎（端上/AI）、目标语言（跟随系统/固定）、
  术语表管理入口、缓存体量（端上/AI 分项）+ 清除。
- 验收：构造 unsupported 语言对（如 en→th 若系统不支持）断言提示与 AI 切换；
  supported 路径断言直接开跑。

**3. 术语表与缓存按引擎统一**（S3/S4，P1）
- `TranslationGlossary` 供两条管线共用；端上引擎用**占位保护**实现术语：
  命中术语替换为不可译标记（如 `⟦T3⟧`），翻译后回填指定译法（与 AI 提示词
  同一份术语表）。
- `TranslationCache` 键扩为 `(urlKey, engine, targetLanguage)`；旧数据按
  `engine=ai` 迁移；LRU 预算分引擎统计（同一 UI 显示）。
- 验收：含术语块端上翻译后包含术语表指定译法；同 URL 切引擎不命中旧缓存；
  harness 覆盖缓存键/迁移/淘汰纯逻辑。

**12. 地址栏搜索引擎关键字（bangs）**（P0，批 2）
- `gh rust async` → GitHub 搜索、`ddg`/`bd`/`g`/`yt`/`wiki`/`npm`/`so`；与既有
  "引擎全名当关键字"、自定义引擎 keyword 共用同一解析层；裸关键字仍按普通搜索。
- 解析先于 URL 启发式（`URLResolution`），建议下拉与回车走同一承诺；
  自定义 keyword 已存在于设置 ▸ 搜索引擎，本版只补内置短词与提示文案。
- 验收：harness 覆盖匹配/裸词/自定义；桥 `/navigate "gh swift concurrency"`
  → 标签 URL 精确为 GitHub 搜索地址（不依赖网络加载成功）。

### ② Agent 基础（2 件）

**4. Agent 端上翻译工具 + 批量文档**（S6/S7，P1）
- 新工具 `translateText` / `translatePage`：默认端上引擎（零 token），返回
  引擎/源语言/块数/字符数；`engine=ai` 时走旁路档案（有成本，结果里注明）。
- 新工具 `translateDocument {path, output?, format?}`：PDF/EPUB/TXT → 译稿
  （Markdown/TXT）落 `~Documents/DesireAgent/` 或指定目录，走 Job 队列
  （长任务立刻返回任务 id，完成通知 + 产物登记；照既有长任务模式）。
- `editImage` 不掺和；翻译工具不放命令面（浏览器无关）。
- 验收：假端点抓请求——`translateText` 一次调用**不新增模型请求**；
  `translateDocument` 对一个 2 章 EPUB 产出译稿（文件存在、含 CJK、章节数
  对得上）；Job 完成通知一条。

**5. E49–E51 评估**（P0）
- **E49 端上整页翻译**：fixture 英文页 → 端上 → DOM 中文比例 + 假端点零请求
  + Google 零请求（本地专属：系统翻译语言包）。
- **E50 术语表/回退**：术语命中 + unsupported 语言对提示与 AI 切换。
- **E51 批量文档翻译**：EPUB→译稿 Job 产物断言（本地专属）。
- 三者沿用 agent-eval 的 fixture 分支与本地门控（EVAL_E49/E50/E51），CI 跳过。

### ③ 融合（2 件）

**6. 划词"翻译（本机）"**（S5，P1）
- 划词卡增加"本机翻译"：选中文本 → 端上翻译就地显示（语言对自动检测）；
  "AI 翻译"保留为第二入口（成本 chip 照旧）。
- 端上路径不写会话、不计成本（与 Reader 口径一致）；失败给"用 AI 翻译"。
- 验收：合成选中 → 卡片出现译文（CJK），模型端点零请求；AI 入口仍带成本。

**7. 阅读器/网页/电子书统一翻译口径**（S8，P2）
- 三处共用：语言对检测、目标语言设置、术语表、缓存键规范；`TranslateBar`
  显示引擎来源与进度；Reader 模型内部改调同一 `SystemTranslationCore`。
- 验收：同一 URL 的网页翻译与 Reader 译文语言一致、缓存可分别清理；
  `run.sh` 覆盖语言检测/缓存键纯逻辑。

### ④ 替人干活（2 件）

**8. 翻译类旁路可选端上**（P1）
- 双语成书/网页翻译导出/批量摘要等"翻译类旁路"在设置里可选引擎；
  默认端上（零配额），需要润色时切 AI。旁路成本记账对端上路径记 0 并
  在轨迹里标 `engine=system`。
- 验收：切端上后触发双语翻译，假端点零请求、轨迹引擎标注正确。

**9. 译文产物与导出**（P2）
- 整页翻译导出 Markdown（对照/单语）；批量文档译稿进产物中心（已有产物
  登记复用），命名 `<原名>.zh.md`；重复导出覆盖提示与去重。
- 验收：导出文件含 CJK 且块数/段落数匹配；产物中心可见并可预览。

## Track B — 实测与收口（2 件）

**10. 实测基线与质量抽检**（P0）
- 端上翻译时延基线：1k/5k/20k 字符（Release，本地）→ 记录 p50/p95；
  20k 字符整页目标 ≤ 8s（不达标先查批大小/回填频率）。
- 质量抽检：固定 en/ja 样张 20 段，端上 vs AI 双语各译一遍，人工对照
  记录"术语/数字/代码块保留"三类问题的数量（不写死通过线，交给用户看）。
- 数字进 `docs/ROADMAP-0.8.87-PLAN.md` 实施记录与 CHANGELOG（不吹）。

**11. 可发现性与闸门**（P1）
- ImagePro 首启提示（"专业功能在哪"：一次性的编辑器内提示条 + 设置入口）、
  快捷键提示面板（⇧J/⌘T 等）。
- i18n 三语（手工补键，注意 `%@` 顺序）、What's New v0.8.87、CHANGELOG。
- 闸门：harness、ImagePro 套件 100/100、190 全量、agent-eval（本地 E49–E51）、
  Release clean 零警告。

## 不做（已拍板/已核实）

- **端上大模型档案**：`FoundationModels` 在本机 `deviceNotEligible`（2026-11-29
  实测），不做无法验证的功能。
- **替换 AI 双语**：保留为"高质量档"（端上质量不承诺等同模型）。
- **图片/视频内文字 OCR 翻译**（页面截图 OCR）：留待后续。
- **术语自动学习入表**：只用手工术语表，避免误学。
- **翻译记忆库/TM**：块缓存已覆盖重复页面。
- **Android/iOS 端上翻译**：桌面优先。

## 批次

1. **端上内核**：1 端上整页翻译 → 2 语言对/回退/设置 → 3 术语表+缓存按引擎
   （每件独立可验收；E49 随批 1 先红后绿）。
2. **入口融合**：12 地址栏 bangs → 6 划词本机翻译 → 7 统一口径 → 8 翻译类旁路端上。
3. **替人干活**：4 Agent 工具 + 批量文档 → 9 译文产物/导出 → E51。
4. **收口**：10 实测基线/质量抽检 → 11 ImagePro 引导/快捷键面板 →
   i18n/What's New/闸门。

## 风险

- **系统翻译黑箱**：语言包缺失/质量波动不跨版本承诺；所有断言以
  `LanguageAvailability.supported` 为前置，unsupported 走明确回退。
- **块回填与站点脚本互踩**：沿用双语管线的 `data-desire-bi` 标记与还原逻辑；
  SPA 路由变化需重收集（与现有双语实现同路径），套件覆盖"导航后重译/还原"。
- **缓存键迁移**：旧 `translation-cache` 数据要按 `engine=ai` 平移，
  迁移逻辑进 harness；迁移失败只丢缓存不丢功能。
- **移除 Google 挂件**：`TranslationService` 外部调用面要全仓扫一遍
  （菜单/桥/快捷键入口），确认没有依赖"Google 已翻译"文案的分支。
- **质量预期**：端上是"够用/零成本"，AI 是"高质量"；UI 必须写清引擎差异，
  避免用户把端上质量当成产品退步。

## 批 1 实施记录（2026-11-29）

- **端上整页翻译内核**：`SystemPageTranslationService` 复用双语块管线
  （`bilingual-translate.js` 的 collect/apply/replace/clear），
  `TranslationSession` 8 段/批渐进回填；`.translationTask` 宿主挂在
  **ContentView 根**（翻译条可关、自动翻译也能跑）。缓存键
  `(urlKey, engine=system, 目标语言)`；术语表用占位保护（`TranslationTermProtection`）。
  纯逻辑（语言目标/同语言判定/占位/缓存分键与分引擎统计）进 harness，**4143/0**。
- **UI/设置**：翻译条三档入口（本机译/本机双语/AI 在 More 菜单）+ 本机进度/待下载
  提示 + 缓存分账；设置 ▸ 翻译新增「默认引擎」（本机默认/AI）。
- **Google 挂件退役**：`TranslationService` 只做语言检测；源码内已无
  translate.google 注入。
- **桥**：`POST /translate/system|stop`、`GET /translate/state`（供 E49/Agent 用）。
- **E49**：agent-eval 本地专属（EVAL_E49=1）——英文 fixture → 端上翻译 → 页面
  CJK 比例 + 假端点零请求 + 无 Google 脚本 + 二次全缓存命中。**本机 en/zh 语言包
  均未安装**：新增 DEBUG 假翻译引擎（`POST /translate/mock`）跑通块管线/回填/
  缓存/术语全链，**24/24 通过**；Apple 真引擎等语言包安装后再补一遍。
- **待办（批 1 余）**：目标语言固定档 UI（当前跟随系统，与 Reader 同规则）；
  语言包下载完成后的 E49 全量回归；端上翻译质量抽检（留批 4）。

## 批 2 实施记录（2026-11-29，部分）

- **件 6 划词本机翻译（已完成）**：`SelectionAssistCardModel.runLocal` + 卡片
  `.translationTask`——系统翻译、术语占位、待下载提示；语言对不支持明确报错，
  AI 入口保留。
- **件 7 统一口径（部分）**：Reader / 电子书 / 网页目标语言统一走
  `TranslationLanguageCore`（含 zh-Hans/zh-Hant 脚本区分）；Reader 缓存仍独立
  （迁移收益低、风险高，留后续）。
- **件 8 翻译类旁路（部分）**：工具栏「双语阅读」与站点自动双语按**默认引擎**
  路由（本机 → 端上对照；AI → 既有管线）；双语成书/导出仍走 AI（需要模型润色）。
- **件 12 地址栏 bangs（完成）**：SearchBangCore（gh/ddg/bd/g/yt/wiki/npm/so），
  与引擎全名/自定义 keyword 同层；桥实测 URL 正确；harness 覆盖匹配/裸词/自定义。
- **件 11 可发现性（部分）**：ImagePro 首启「专业提示」条（一次性、偏好记住），
  真机截图 + AX 点掉验证。
- **验证**：harness 4151/0、ImagePro 套件 100/100、构建零警告。
- **目标语言固定档（完成）**：设置 ▸ 翻译「跟随系统 / 简体中文 / 繁体中文 /
  英文 / 日文」，网页、划词、Agent 文本共用；源已是目标语言 → 英文兜底，
  逻辑进 harness（4154/0）。
- **语言包下载入口（完成）**：设置 ▸ 翻译「端上语言包」显示已安装/需下载/
  不支持，「下载…」直接触发系统确认（真机截图：按钮可拉起系统下载弹窗）；
  `SystemTextTranslationService.prepareLanguagePack` 与翻译共用会话宿主。
- **待语言包**：Apple 真引擎的质量/时延验收（管线已由假引擎覆盖）。

## 批 3 实施记录（2026-11-29，假引擎验收）

- **件 4 Agent 端上翻译（完成）**：`SystemTextTranslationService`（排队串行 +
  术语占位 + 语言包/语言对明确错误）；工具 `translateText` / `translatePage`
  （等页面服务完成，语言包缺失给可操作错误）/ `translateDocument` /
  `listTranslationJobs`。`translateText`/文档/任务列表按只读分级，`translatePage`
  为页面副作用走默认档。
- **文档翻译 Job**：`DocumentTranslationStore`——txt/md/html/pdf/epub 提取 →
  1200 字符分段（按句切超长段）→ 端上逐段翻译 → `<原名>.translated.md`；
  上限 400 段；状态/进度/产物可经 `GET /translate/jobs` 与工具查询。
- **桥**：`POST /translate/ondevice|document`、`GET /translate/jobs`。
- **验证**：E49（整页替换/零模型/无 Google/二次全缓存）、E50（translateText +
  translatePage 两笔工具）、E51（txt/PDF/EPUB 文档 Job 产物）合跑（DEBUG 假引擎）；
  harness 4154/0、clean 构建零警告。**顺带修了评估设施一个静默 bug**：审批预置
  调用了未定义的 `br()`，异常被吞 → 预设 allow 从未生效（translatePage 挂审批）；
  用例间补 `/translate/stop` 清理。Apple 真引擎仍待语言包。

## 阶段闸门（2026-11-29，批 1–3 完成后）

- harness **4160/0**（新增文档分段核心）；ImagePro 套件 100/100；**190 全量回归
  exit 0**；clean Debug / Release 均零警告；E49–E51 合跑 **38/38**（DEBUG 假引擎；
  E51 覆盖 txt/PDF/EPUB）。
- What's New v0.8.87 与 i18n 审计已完成（733 键 / 0 问题）；设置 ▸ 翻译页、
  语言包下载入口、What's New 弹窗均真机截图确认。
- 仍待：Apple 真引擎验收（系统语言包未安装）与发版。

## 发版记录（2026-11-29）

- 发版前闸门：harness 4160/0、ImagePro 100/100、**190 ALL PASS（190 项）**、
  clean Debug/Release 零警告、E49–E51 38/38（DEBUG 假引擎）。
- `scripts/release.sh 0.8.87` → 冻结 CHANGELOG、版本 **0.8.87 / build 627**，
  提交 **f15b0ee5**，run **46272270258**（tag 由云端双架构零警告构建 + 单测
  全绿后创建）。
- **遗留（发版后补）**：Apple 真引擎实测——本机语言包未安装；用户可在
  设置 ▸ 翻译 ▸ 端上语言包 ▸ 下载… 触发系统下载，装好后补 E49 真路径、
  1k/5k/20k 时延基线与端上 vs AI 质量抽检。
