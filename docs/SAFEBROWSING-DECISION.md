# Safe Browsing 立项评估（v0.8.91 件 16，2026-12-04）

**结论：立项到 v0.8.92，走方案 B（第三方钓鱼域名名单 + 警告页），默认关闭、用户显式打开；
方案 A 作为后续可选项（用户自带 Google API Key），方案 C 关闭。**

本稿只做决策，不含实现。事实核对日期 2026-12-04，来源见文末。

## 1. 现状与目标

- Desire 目前只有内容拦截（`FilterListStore` + WebKit content blocker）。content blocker 只能
  "让资源加载不出来"，**没有警告页**这一形态——钓鱼防护要的是"拦下来并告诉用户为什么、允许继续"。
- 隐私原则（ROADMAP 既有口径）：**没有用户许可不上传任何数据**。任何方案都必须默认关闭、
  打开前说明"会联网取什么/发什么"。

## 2. 三方案对比

| | A. Google Safe Browsing API | B. 第三方钓鱼域名名单（本地集合） | C. 自托管隐私保留查询后端 |
|---|---|---|---|
| **怎么工作** | 客户端调 Lookup API v4（发 URL）或 Update API v4（发哈希前缀、下载增量名单） | 定期下载名单（PhishTank / OpenPhish 社区源），建本地主机名集合，在导航决策点（`decidePolicyForNavigationAction`）查注册域 | 客户端只把 URL 的哈希前缀发到自建服务，由服务代查 Google/名单 |
| **许可** | **仅限非商业用途**（"not for sale or revenue generating purposes"），商业用途须改用 Web Risk；需在 Google Cloud Console 建项目拿 API Key；警告文案必须用"疑似/可能"等限定词、链接到 antiphishing.org 与 Google Search Central、带 "Advisory provided by Google" 署名；启用前必须展示"保护并不完美"的声明；非 Google 来源的警告不得带 Google 署名；展示警告时数据必须仍在服务端给定的缓存有效期内（ToS：30 分钟内） | PhishTank：免费，站点与 API 数据"商用与非商用都可以"，需免费注册拿 API Key、请求带可识别的 User-Agent、每小时限流；站点内容页标注 CC BY-SA 2.5（**数据本体的许可条款需在立项时再向官方页面确认一次**）。OpenPhish 社区源：**明确禁止商业用途**（条款原文），商用需付费 Premium；Desire 当前免费分发，但一旦引入任何营收即须切付费或移除 | 取决于后端代理的数据源——代理 Google 即受同一份非商业条款约束；还要自己承担可用性与泄露面 |
| **隐私** | Lookup API **把完整 URL 发给 Google**（与"不上传"原则冲突，只能 opt-in 且要明示）；Update API 只发哈希前缀，隐私好得多但实现量大（增量名单、最小请求间隔、缓存寿命） | **日常浏览零外发**：只有"更新名单"这一步联网，且只下载文件、不带任何浏览数据 | 把"发哈希前缀"从 Google 换成自建服务——仍然外发（只是发给谁的问题），并且新增一台需要运维的服务 |
| **成本** | 免费（非商业）；默认配额在控制台可查、可申请提高；多一个用户要自己申请并粘贴的 Key | 名单体积小（钓鱼 URL 级名单数万到十几万条；取注册域后更小），建集合毫秒级；每条导航多一次内存查表 | 服务器 + 运维 + 故障时功能整体不可用；目前没有任何后端 |
| **覆盖** | 最全（钓鱼 + 恶意软件 + 无用软件），更新实时 | 只有钓鱼，且有滞后（社区源每天更新数次） | 同 A |
| **与"不上传"原则的相容方式** | 默认关；打开时弹一次性说明（"开启后会把你要访问的网址（或其哈希）发给 Google"）；BYO Key | 默认关；打开时说明"会定期从 PhishTank 下载名单"；更新通道可关（关了则超过 7 天的名单作废、功能显示"未更新"并停止拦截） | 不相容（除非用户自建后端）——关闭 |

## 3. 为什么是 B

1. **零外发**是硬约束，B 是唯一日常浏览不外发的方案。
2. 实现落点都在现有基建上：名单的"远程地址 / 上次更新时间 / 到期才刷新 / 手动刷新"
   照 `FilterListStore` 的 `sourceURL` / `lastUpdated` / `updateIfNeeded()` / `refresh(id:force:)`
   那一套写（**只借下载与调度，不进它的 WebKit 编译管线**——钓鱼名单要在导航决策点查，
   不是 content blocker 规则）；查询在导航决策点（与 beforeunload 探针同一处）；警告页复用
   既有错误页组件的视觉。不需要新权限、不需要 Key、不需要后端。
3. 许可干净：PhishTank 明确允许商用与非商用；OpenPhish 社区源只在"Desire 保持非商业"的
   前提下启用，并在代码里用独立开关注明——一旦引入营收，关掉这一个源即可。
   （**2026-12-05 §10 修订：Desire 是商业项目，OpenPhish 已移除，PhishTank 是唯一名单源。**）

## 4. 误拦处置（硬性设计）

- **警告页，不是静默 block**：命中时停在警告页——「该站点**疑似**钓鱼（来源：<名单名>，更新于 <时间>）」，
  三个动作：**返回** / **继续访问（本站 7 天内不再提醒）** / **报告误判**（打开 PhishTank 的误报页）。
- 白名单是**注册域级**、本地保存、可在设置里逐条删除；进白名单的站点不再拦。
- 名单**超过 7 天未更新**：停止拦截，设置页显示"名单已过期"；拿不到名单（离线/源失效）时
  功能显示"未就绪"，**绝不因为名单缺失而拦任何站**。
- 只拦**主框架导航**（含 iframe 顶层跳转），不碰子资源、不碰代理/扩展内部页、`desire://`。

## 5. 离线更新通道

- 首次打开：下载并校验（行数下限 + 可解析率 ≥ 99%），失败则保持"未就绪"并给出原因。
- 之后每 24 小时一次；手动「立即更新」按钮；更新失败保留上一份名单（最多用到 7 天）。
- 名单解析与存储是纯逻辑（进 `tests/run.sh`）：注册域提取（**需要随包带一份 Public Suffix
  列表——仓库里现在没有，也没有现成的"注册域"工具函数**，2026-12-04 grep 核过）、
  白名单合并、过期判定。

## 6. 验收口径（v0.8.92）

- 命中名单的 fixture 域名 → 出现警告页（不是空白/不是直接放行）；「继续访问」后 7 天内不再拦；
  「返回」回到上一页；报告误判按钮打开正确链接。
- 未命中域名导航耗时无可测回退（`tests/perf-probe.py` 导航守卫一项不回退）。
- 名单过期/缺失 → 不拦且设置页状态正确。
- 关闭开关后零代码路径执行（桥 `/diag/health` 可见 `safeBrowsing: off`）。
- 隐私审计：浏览任何站点期间**无任何**由本功能发起的网络请求（只在更新时访问名单源）。

## 7. 不做 / 以后再说

- Google Safe Browsing（A）：如果用户愿意自带 Key，可在 v0.8.93 之后做成"可选增强"，
  必须走 Update API v4（哈希前缀）而非 Lookup（完整 URL），并逐条满足其署名与声明条款。
- 恶意软件/无用软件名单：B 类公开源质量参差，本版不做。
- C：关闭。理由：新增外发面与运维负担，收益不比 B 高。

## 8. 来源（2026-12-04 核对）

- Google Safe Browsing v4 — Usage Restrictions：<https://developers.google.com/safe-browsing/v4/usage-limits>
- Google Safe Browsing v4 — Terms of Service：<https://developers.google.com/safe-browsing/v4/terms>
- PhishTank FAQ（"Is it OK to use the API for both commercial and non-commercial uses? Yes."；需注册与 User-Agent）：
  <https://www.phishtank.org/faq.php>；开发者信息：<https://phishtank.net/developer_info.php>
- OpenPhish Terms of Use（社区源禁止商业用途）：<https://openphish.com/terms.html>；
  Feed 说明：<https://openphish.com/phishing_feeds.html>
- StevenBlack/hosts（项目 MIT；聚合的各数据源各有许可，含 CC BY-NC-SA）：
  <https://github.com/StevenBlack/hosts> —— 它是广告/恶意**域名 hosts 表**，不是钓鱼名单，
  不适合本需求，仅作"聚合源的许可要逐个核"的例证。

## 9. 实施复核（2026-12-05，v0.8.92 件 5）

立项时向官方页面再确认一次（§2 / §3 留的作业），结论与三处偏离：

- **OpenPhish 社区源的地址变了**：`https://openphish.com/feed.txt` 现在 302 到 GitHub 上的
  `openphish/public_feed`（`refs/heads/main/feed.txt`，纯文本每行一个 URL，实测 15KB）。
  实现直接用 GitHub raw 地址，少一次跳转。
- **OpenPhish 的条款比 §2 记的更严**（<https://openphish.com/terms.html>，12-05 抓取原文）：
  "The Services are provided solely for your personal use"、"for academic, independent, or personal
  research"、"You agree not to use any part of the Services for any commercial purposes"（列举里
  含 product development、customer protection、detection），并禁止向第三方再分发数据。
  §3 只写了"非商业即可用"——把一个分发出去的产品功能建在它上面是否算"个人使用"是**需要
  项目所有者判断**的事。实现上的对冲：这个源是独立开关、设置页写明条款、Desire 不内置也
  不转发名单（只在你打开后由你的设备直接下载）。**是否保留这个预设源由项目所有者定**。
- **"报告误判"不打开 PhishTank 的误报页**：§4 写的是"打开 PhishTank 的误报页"，但
  PhishTank 整站对脚本抓取返回 403，核实不到这样的页面；OpenPhish 没有"联系我们"页
  （404），官网列出的反馈渠道是 `report@openphish.com`。实现只放核实得掉的渠道：
  OpenPhish → 预填"误报 + 域名"的邮件；PhishTank → 打开它的官网让用户自己核实。
  **不编造链接。**
- PhishTank（<https://phishtank.net/developer_info.php>）：数据文件要 app key
  （`data.phishtank.com/data/<key>/online-valid.json`，每小时更新）与描述性 User-Agent；
  商用 / 非商用都可用的 FAQ 原文这次没抓到（403），沿用 §8 在 12-04 的核对。

实现落点与 §3 / §5 一致，粒度上的一个后果写明：名单按**注册域**归并，PSL 取含私有域段的
全表（`foo.github.io` 各自独立），所以不在 PSL 里的建站 / 托管服务（如 `*.craftum.io`）
一个钓鱼页会让整个注册域被标——警告页有"继续访问"，不是硬拦。

## 10. 商业项目定论（2026-12-05）

§9 把"是否保留 OpenPhish 预设源"留给项目所有者；同日明确：**Desire 是商业项目**。结论：

- **OpenPhish 社区源移除**。条款（§9 第二条）只允许个人 / 非商业用途并禁止再分发，商业
  产品不能用；付费的 OpenPhish Premium 不在考虑范围（本功能不引入按量成本）。代码、设置页、
  桥、E2E 一并删掉，不再保留"独立开关"这种对冲。
- **PhishTank 是唯一的名单源**，许可这次核到了原文（`https://phishtank.net/faq.php`）：
  "Is it OK to use the API for both commercial and non-commercial uses? — Yes, it is OK." 与
  "PhishTank is free to everyone, both the website and the data (via the API)."。代价是每个
  用户要自己免费注册 app key（developer_info.php：没有 key「每天只能下载几次」，所以它做不了
  内置源）；没填 key 时功能显示"未就绪"、不拦任何站，设置页写明怎么拿 key。
- 其他候选不采用：Google Safe Browsing API 仅限非商业（§2），商业用途对应的是 Web Risk
  （按量付费 + 用户自带 Google Cloud Key），体量与成本模型都不属于本功能，留作以后的
  可选项；聚合型仓库（GitHub 上的钓鱼域名合集）多标注 MIT，但上游数据来自 OpenPhish /
  PhishTank 等各有条款的源，聚合者的许可覆盖不了上游，不采用。
- 误报处置随之简化：警告页只剩「在 PhishTank 核实」（打开官网，见 §9 第三条）。

复测：`bash tests/run-targeted.sh --no-activate safebrowsing` 37/37；harness 4644/0。

