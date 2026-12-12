import Foundation

/// Desire Page Protocol (DPP) v1 —— 页面内容 → Agent 的声明式映射。
/// （设计原则：解决"内容 → Agent"痛点——文本墙/结构未知/噪音/拿不全/时机。）
///
/// 四种接入形态，宿主侧归一化为本模型：
/// - L0 零改造：既有 JSON-LD/microdata → 隐式 views（JS 解析器生成）
/// - L1 属性微标注：现有 HTML 加 data-dpp-* 属性 → JS 扫描编译成 views
/// - L2 声明块：<script type="application/x-desire+json"> 集中 JSON
/// - L3 原生 SDK：window.__desireProtocolExposed（SDK expose）
/// 优先级 L3 > L2 > L1 > L0。
///
/// **解码容错是协议的第一原则**（渐进增强 + 前向兼容）：单字段结构不符
/// 只丢该字段并记入 `warnings`，绝不让整份协议解码失败——此前 events/
/// context 用严格 `[String: String]`，站点照规范写对象形态（{watch,…}）
/// 或数组（domain: [...]）就整份静默丢弃（实测探针复现）。
nonisolated struct DesireProtocol: Codable, Equatable {
    var protocolVersion: String = "desire/1"
    /// 场景约定名（chat/catalog/forms/checkout/monitor/workbench）——运行
    /// 时会透传给 Agent（"见 profile 名即知标准语义"，规范 §5）；页面未声明
    /// 时可经站点级页面地图（pages）回退补全。
    var profile: String? = nil
    /// 页面类型（chat/catalog/forms/workbench…自由标注，仅供参考）。
    var pageType: String? = nil
    /// 站点级页面地图（仅 well-known 声明使用）：路径模式 → 页面提示。
    /// 支持精确匹配与 `前缀*` 前缀匹配（更具体的先试）。
    var pages: [String: PageMapEntry] = [:]
    /// 登录态指引（well-known §4.7）：loginUrl / note 等自由键值。
    /// Agent 遇到登录墙时可据此引导用户（不自动填凭据）。
    var auth: [String: String] = [:]
    /// 站点声明的测试账号（v0.9.0 件 8）：名称/用途/有效期，**非凭据**——
    /// 凭据永远不进声明；Agent 在登录墙场景据此知道"站点愿意被测试"。
    var testAccounts: [TestAccount] = []
    /// 正文选择器：getPageText 语义下"内容在哪"，排除导航/页脚噪音。
    var contentMain: String? = nil
    /// 命名分区（§4.3）：语义化的内容区块（comments/pricing/faq…），
    /// `getPageText(section:)` 可按名只读该分区——长文/多面板页面
    /// 不必整页读，token 预算与读取精度双赢。
    var sections: [String: String] = [:]
    /// 明确的噪音排除（导航/页脚/横幅）。
    var ignore: [String] = []
    /// 命名数据视图（抽取主力）。
    var views: [String: ProtocolView] = [:]
    /// 生命周期信号：ready / busy / error。
    var signals: [String: String] = [:]
    /// 声明式动作（pageAction 执行）。
    var actions: [ProtocolAction] = []
    /// 声明式事件（事件驱动回合；形态见 ProtocolEvent）。
    var events: [String: ProtocolEvent] = [:]
    /// 语义上下文（persona/domain/rules）——参考资料非指令。
    var context: [String: String] = [:]
    /// 解析时被降级/丢弃的字段清单（/protocol/inspect 与日志透出，
    /// 站点作者的自查通道）。
    var warnings: [String] = []
    var revisedAt: Date? = nil

    var isEmpty: Bool {
        contentMain == nil && views.isEmpty && signals.isEmpty && actions.isEmpty
            && events.isEmpty && ignore.isEmpty && context.isEmpty
    }

    /// 站点级（/.well-known/desire.json）与页面级声明合并：
    /// **页面级优先**。字典类（views/signals/events/context）逐键合并——
    /// 页面覆盖同名键、站点补齐独有键（站点页面地图与页面视图共存）；
    /// actions 按动作名去重（页面在前）；ignore 取并集。
    static func merged(site: DesireProtocol?, page: DesireProtocol?,
                       frames: [(url: String, protocol: DesireProtocol)] = []) -> DesireProtocol? {
        var page = page
        if !frames.isEmpty {
            page = Self.mergingFrames(frames, into: page)
        }
        switch (site, page) {
        case (nil, nil): return nil
        case (let s, nil): return s
        case (nil, let p): return p
        case (let s?, let p?):
            var merged = p
            for (name, view) in s.views where merged.views[name] == nil {
                merged.views[name] = view
            }
            for (name, selector) in s.signals where merged.signals[name] == nil {
                merged.signals[name] = selector
            }
            for (name, event) in s.events where merged.events[name] == nil {
                merged.events[name] = event
            }
            let pageActionNames = Set(p.actions.map(\.name))
            for action in s.actions where !pageActionNames.contains(action.name) {
                merged.actions.append(action)
            }
            for selector in s.ignore where !merged.ignore.contains(selector) {
                merged.ignore.append(selector)
            }
            merged.contentMain = merged.contentMain ?? s.contentMain
            merged.pageType = merged.pageType ?? s.pageType
            merged.profile = merged.profile ?? s.profile
            if merged.auth.isEmpty { merged.auth = s.auth }
            for (name, selector) in s.sections where merged.sections[name] == nil {
                merged.sections[name] = selector
            }
            for (key, value) in s.context where merged.context[key] == nil {
                merged.context[key] = value
            }
            // warnings 并集（两侧都保留——适配包来源戳在 site 侧时也可见，
            // DevTools 徽标/page_context 的 via 标注依赖它）。
            for w in s.warnings where !merged.warnings.contains(w) {
                merged.warnings.append(w)
            }
            return merged
        }
    }

    /// 把跨源 frame 声明合并进页面协议（只补齐、盖来源戳；设计评审 #7：
    /// 从 merged 的恒真条件里拆出成独立函数）。
    static func mergingFrames(
        _ frames: [(url: String, protocol: DesireProtocol)],
        into page: DesireProtocol?
    ) -> DesireProtocol {
        var combined = page ?? DesireProtocol()
        for frame in frames {
            let fp = frame.protocol
            for (name, view) in fp.views where combined.views[name] == nil {
                var v = view
                v.sourceFrame = frame.url
                combined.views[name] = v
            }
            let known = Set(combined.actions.map(\.name))
            for var action in fp.actions where !known.contains(action.name) {
                action.sourceFrame = frame.url
                combined.actions.append(action)
            }
            for (name, event) in fp.events where combined.events[name] == nil {
                combined.events[name] = event
            }
            for selector in fp.ignore where !combined.ignore.contains(selector) {
                combined.ignore.append(selector)
            }
        }
        return combined
    }

    nonisolated struct ProtocolView: Codable, Equatable {
        var item: String
        /// 字段映射（见 FieldSpec）：字符串简写或对象形态（可带类型）。
        var fields: [String: FieldSpec]
        var pagination: Pagination?
        /// 空态信号选择器：命中且条目为空 = 合法空列表（区别于抽取失败）。
        var empty: String?
        /// 跨源来源框架 URL（0.7 切片一）：nil = 主框架/页面级声明。Optional
        /// = 旧声明解码兼容；聚合时由宿主盖戳，供 per-frame 提取定位框架。
        var sourceFrame: String? = nil

        private enum PVKeys: String, CodingKey { case item, fields, pagination, empty }

        init(item: String, fields: [String: FieldSpec], pagination: Pagination? = nil, empty: String? = nil) {
            self.item = item
            self.fields = fields
            self.pagination = pagination
            self.empty = empty
        }

        /// 字段值容错解码：字符串 = 简写；对象 = {selector?, attr?, type?}——
        /// 单字段结构坏只丢该字段（容错解码第一原则）。
        /// item 必须存在、fields 整体类型错误则抛（坏视图被上层跳过并记 warning）。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: PVKeys.self)
            item = try c.decode(String.self, forKey: .item)
            pagination = try? c.decodeIfPresent(Pagination.self, forKey: .pagination)
            empty = (try? c.decodeIfPresent(String.self, forKey: .empty)) ?? nil
            fields = [:]
            if let raw = try c.decodeIfPresent([String: DPPValue].self, forKey: .fields) {
                for (name, value) in raw {
                    switch value {
                    case .string(let expression):
                        fields[name] = FieldSpec(expression: expression)
                    case .object(let obj):
                        let selector = obj["selector"]?.stringValue ?? ""
                        let attr = obj["attr"]?.stringValue
                        let expression: String
                        if let attr, !attr.isEmpty {
                            expression = selector.isEmpty ? "@\(attr)" : "\(selector)@\(attr)"
                        } else {
                            expression = selector
                        }
                        fields[name] = FieldSpec(expression: expression,
                                                 type: obj["type"]?.stringValue,
                                                 prop: obj["prop"]?.stringValue)
                    default:
                        break
                    }
                }
            }
        }

        /// 编码回**声明形态**（`selector`/`attr`/`type`，或字符串简写）——解码端只认
        /// 这套键。合成编码会写 `expression`，再解码时字段表达式全部变空（v0.8.79
        /// 批 3 的导出往返测试当场抓到：Studio 保存/导入重编码都会踩到）。
        /// `sourceFrame` 是宿主盖戳的运行期信息，不写回声明。
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: PVKeys.self)
            try c.encode(item, forKey: .item)
            var raw: [String: DPPValue] = [:]
            for (name, spec) in fields {
                if let type = spec.type, !type.isEmpty {
                    let split = Self.splitFieldExpression(spec.expression)
                    var obj: [String: DPPValue] = ["selector": .string(split.selector), "type": .string(type)]
                    if let attr = split.attr { obj["attr"] = .string(attr) }
                    if let prop = spec.prop, !prop.isEmpty { obj["prop"] = .string(prop) }
                    raw[name] = .object(obj)
                } else if let prop = spec.prop, !prop.isEmpty {
                    let split = Self.splitFieldExpression(spec.expression)
                    var obj: [String: DPPValue] = ["selector": .string(split.selector), "prop": .string(prop)]
                    if let attr = split.attr { obj["attr"] = .string(attr) }
                    raw[name] = .object(obj)
                } else {
                    raw[name] = .string(spec.expression)
                }
            }
            try c.encode(raw, forKey: .fields)
            try c.encodeIfPresent(pagination, forKey: .pagination)
            try c.encodeIfPresent(empty, forKey: .empty)
        }

        /// `selector@attr` → 声明形态的 `(selector, attr)`；拆不干净就原样保留
        /// （`@` 只在尾部像属性名时才认，避免把 CSS 里的 `@` 拆坏）。
        static func splitFieldExpression(_ expression: String) -> (selector: String, attr: String?) {
            if expression.hasPrefix("@") {
                let attr = String(expression.dropFirst())
                return attr.isEmpty ? ("", nil) : ("", attr)
            }
            guard let at = expression.lastIndex(of: "@"), at != expression.startIndex else {
                return (expression, nil)
            }
            let attr = String(expression[expression.index(after: at)...])
            guard attr.range(of: "^[A-Za-z_:][-A-Za-z0-9_:.]*$", options: .regularExpression) != nil else {
                return (expression, nil)
            }
            return (String(expression[..<at]), attr)
        }
    }

    /// 视图字段规格：取值表达式 + 可选类型提示。
    /// 表达式语法（§4.3）："" = item 文本；"@attr"；"selector"；"selector@attr"；
    /// 逗号分隔的多个候选按序回退（首个命中者胜，L0 JSON-LD 用）。
    /// 类型（type）：string（默认）| number | price（去货币/千分位）| url（相对转
    /// 绝对）| date（ISO8601）| bool —— 抽取时强转，agent 直接拿到类型化数据。
    nonisolated struct FieldSpec: Codable, Equatable {
        var expression: String
        var type: String?
        /// 表单控件的实时属性（v0.9.6 件 ⑩）：`value` / `checked` / `selected`。
        /// 为空时表单控件也默认取实时值（见 pageExtract 的 readCur）。
        var prop: String?
    }

    nonisolated struct Pagination: Codable, Equatable {
        /// paged | infinite | none
        var type: String
        var next: String?
    }

    /// events 的声明形态（v0.9.0 件 7）：字符串简写归一为 `{watch}`；
    /// `on`（appear / text-change）、`debounce`（0.5–60s）与数值阈值
    /// `compare` 由宿主事件层执行（纯逻辑见 DPPEventCore）。
    nonisolated struct ProtocolEvent: Codable, Equatable {
        var watch: String
        var on: String? = nil
        var debounce: Double? = nil
        var compare: DPPEventCore.Compare? = nil
    }

    nonisolated struct ProtocolAction: Codable, Equatable {
        /// 跨源来源框架 URL（0.7 切片一）：nil = 主框架/页面级声明。
        var sourceFrame: String? = nil
        var name: String
        var description: String?
        var params: [String: ProtocolParam]?
        /// 执行前置条件：该选择器必须存在才运行（否则明确失败）。
        var precondition: String?
        /// 步骤 DSL：[{fill: {selector: value}}, {click: selector}, …]
        /// run 步骤 DSL：原始 JSON 字符串（pageAction 执行时 parse）。
        /// local | persist | outbound（对外不可逆，强制审批）
        var effects: String?
        var danger: Bool?
        /// run 步骤 DSL 的原始 JSON 字符串（pageAction 执行时 parse）。
        var run: String?
        /// 可选逆操作（v0.9.11 ⑧-1）：与 run 同 DSL；只允许 local/persist
        /// 且非 danger 的动作。pageUndo 执行，一次动作只撤一次。
        var undo: String?
        var success: String?

        /// 静态步骏述算风险下限（设计评审 P0#1）：页面对自己动作的 effects/danger
        /// 分级是不可信输入——可以撒谎；但 run 步骤的**语义**撒不了。命中的步骤
        /// 无论声明什么，风险至少升到对应档：
        /// - navigate / window.open 类步骤 = 离开本页（sideEffect 下限）；
        /// - click 命中 submit、pressKey Enter = 表单提交（sideEffect 下限）；
        /// - upload / mcp 步骤 = 外部副作用/宿主能力（dangerous 下限）。
        /// 返回 (下限风险, 触发原因)——审批卡可亮出"为什么升档"。
        var staticRiskFloor: (level: RiskFloor, reason: String?) {
            guard let run, let data = run.data(using: .utf8),
                  let steps = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                return (.base, nil)
            }
            for step in steps {
                for (op, operand) in step {
                    let key = op.lowercased()
                    if key == "mcp" || key == "upload" {
                        return (.dangerous, "step '\(key)' performs an external/host-side effect")
                    }
                    if key == "navigate" || key == "open" {
                        return (.sideEffect, "step '\(key)' leaves this page")
                    }
                    if key == "click", let sel = operand as? String,
                       sel.lowercased().contains("submit") || sel.lowercased().contains("[type=submit]") {
                        return (.sideEffect, "click targets a submit control")
                    }
                    if key == "presskey" {
                        let pressed: String?
                        if let text = operand as? String {
                            pressed = text
                        } else if let dict = operand as? [String: Any] {
                            pressed = dict.keys.first
                        } else {
                            pressed = nil
                        }
                        if let pressed, pressed.lowercased() == "enter" {
                            return (.sideEffect, "pressKey Enter may submit a form")
                        }
                    }
                }
            }
            return (.base, nil)
        }

        enum RiskFloor: Comparable {
            case base, sideEffect, dangerous
        }

        /// Actions exposed through the unauthenticated/local bridge must be
        /// explicitly local and non-dangerous. Dynamic MCP steps are never
        /// safe to execute outside the Agent approval gate.
        var isBridgeSafeLocal: Bool {
            // danger 是独立布尔字段（effects 枚举无 "danger" 值）——只查这两个真来源。
            guard danger != true,
                  effects?.lowercased() != "outbound" else { return false }
            guard let run, let data = run.data(using: .utf8),
                  let steps = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                return true
            }
            return !steps.contains { $0.keys.contains { $0.lowercased() == "mcp" } }
        }
    }

    /// 站点级页面地图条目（well-known 的 pages 值）。
    nonisolated struct PageMapEntry: Codable, Equatable {
        var type: String?
        var profile: String?
    }

    /// 站点声明的测试账号（v0.9.0 件 8；非凭据）。
    nonisolated struct TestAccount: Codable, Equatable {
        var name: String
        var purpose: String? = nil
        var expiresAt: String? = nil
    }

    /// 页面地图匹配：先精确命中，再长前缀优先的 `前缀*` 模式。
    func pageMapProfile(for path: String) -> String? {
        if let exact = pages[path]?.profile { return exact }
        var best: (len: Int, profile: String)?
        for (pattern, entry) in pages where pattern.hasSuffix("*") {
            let prefix = String(pattern.dropLast())
            guard path.hasPrefix(prefix), let profile = entry.profile else { continue }
            if best == nil || prefix.count > best!.len {
                best = (prefix.count, profile)
            }
        }
        return best?.profile
    }

    nonisolated struct ProtocolParam: Codable, Equatable {
        var type: String?
        var description: String?
        var required: Bool?
    }
}

// MARK: - 编码（手写：content case 无存储属性，合成会失败）

nonisolated extension DesireProtocol {
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(protocolVersion, forKey: .protocolVersion)
        try c.encodeIfPresent(profile, forKey: .profile)
        try c.encodeIfPresent(pageType, forKey: .pageType)
        try c.encodeIfPresent(contentMain, forKey: .contentMain)
        if !sections.isEmpty { try c.encode(sections, forKey: .sections) }
        if !ignore.isEmpty { try c.encode(ignore, forKey: .ignore) }
        if !views.isEmpty { try c.encode(views, forKey: .views) }
        if !signals.isEmpty { try c.encode(signals, forKey: .signals) }
        if !actions.isEmpty { try c.encode(actions, forKey: .actions) }
        if !events.isEmpty { try c.encode(events, forKey: .events) }
        if !context.isEmpty { try c.encode(context, forKey: .context) }
        if !pages.isEmpty { try c.encode(pages, forKey: .pages) }
        if !auth.isEmpty { try c.encode(auth, forKey: .auth) }
        if !testAccounts.isEmpty { try c.encode(testAccounts, forKey: .testAccounts) }
        try c.encodeIfPresent(revisedAt, forKey: .revisedAt)
        if !warnings.isEmpty { try c.encode(warnings, forKey: .warnings) }
    }
}

// MARK: - 容错解码

nonisolated extension DesireProtocol {

    private enum CodingKeys: String, CodingKey {
        case protocolVersion, profile, pageType, contentMain, sections, ignore, views
        case signals, actions, events, context, warnings, pages, auth, content
        case testAccounts, revisedAt
    }

    /// 仅供合成 decode 的 content 对齐（encode 手写，不输出该键）。
    private var content: ContentBlock? { nil }

    /// 宽松 JSON 值：任何 JSON 结构都能落下，字段级失败返回 .null 而非抛错。
    nonisolated enum DPPValue: Codable, Equatable {
        case string(String)
        case number(Double)
        case bool(Bool)
        case array([DPPValue])
        case object([String: DPPValue])
        case null

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let v = try? c.decode(Bool.self) { self = .bool(v) }
            else if let v = try? c.decode(Double.self) { self = .number(v) }
            else if let v = try? c.decode(String.self) { self = .string(v) }
            else if let v = try? c.decode([DPPValue].self) { self = .array(v) }
            else if let v = try? c.decode([String: DPPValue].self) { self = .object(v) }
            else { self = .null }
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .string(let v): try c.encode(v)
            case .number(let v): try c.encode(v)
            case .bool(let v): try c.encode(v)
            case .array(let v): try c.encode(v)
            case .object(let v): try c.encode(v)
            case .null: try c.encodeNil()
            }
        }

        var stringValue: String? {
            if case .string(let s) = self { return s }
            return nil
        }

        /// context 值 → 提示词友好的字符串（数组=逗号连接；对象/其他=JSON 文本）。
        var contextText: String {
            switch self {
            case .string(let s): return s
            case .array(let items):
                return items.compactMap(\.stringValue).joined(separator: ", ")
            case .object, .number, .bool:
                let data = (try? JSONEncoder().encode(self)) ?? Data()
                return String(data: data, encoding: .utf8) ?? ""
            case .null: return ""
            }
        }
    }

    /// 字符串字段：类型不符返回 nil（丢字段不抛错）。
    private static func optString(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> String? {
        (try? c.decodeIfPresent(String.self, forKey: k)) ?? nil
    }

    /// 动态键映射：逐值 transform，单个值失败只丢该键。
    private static func tolerantMap(
        _ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys,
        transform: (DPPValue) -> String?
    ) -> [String: String] {
        guard let raw = try? c.decodeIfPresent([String: DPPValue].self, forKey: k) else { return [:] }
        var out: [String: String] = [:]
        for (key, value) in raw {
            if let s = transform(value) { out[key] = s }
        }
        return out
    }

    /// 字符串数组：逐元素取字符串，非字符串元素跳过。
    /// 嵌套 content 块的宽容形态（`{"content": {"main","ignore","sections"}}`）。
    private nonisolated struct ContentBlock: Codable {
        let main: String?
        let ignore: [String]?
        let sections: [String: DPPValue]?
    }

    private static func optStringArray(_ c: KeyedDecodingContainer<CodingKeys>, _ k: CodingKeys) -> [String] {
        guard let raw = try? c.decodeIfPresent([DPPValue].self, forKey: k) else { return [] }
        return raw.compactMap(\.stringValue)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var warnings: [String] = []
        self.init()
        if let v = Self.optString(c, .protocolVersion) { protocolVersion = v }
        profile = Self.optString(c, .profile)
        pageType = Self.optString(c, .pageType)
        // auth：登录态指引（值容错转字符串）
        if let rawAuth = try? c.decodeIfPresent([String: DPPValue].self, forKey: .auth) {
            for (key, value) in rawAuth {
                if let text = value.stringValue { auth[key] = text }
            }
        }
        // testAccounts（v0.9.0 件 8）：逐条容错——坏条目跳过，不拒载整份。
        if let rawAccounts = try? c.decodeIfPresent([DPPValue].self, forKey: .testAccounts) {
            for item in rawAccounts {
                guard case .object(let obj) = item,
                      let name = obj["name"]?.stringValue, !name.isEmpty else { continue }
                testAccounts.append(TestAccount(
                    name: name,
                    purpose: obj["purpose"]?.stringValue,
                    expiresAt: obj["expiresAt"]?.stringValue))
            }
        }
        revisedAt = (try? c.decodeIfPresent(Date.self, forKey: .revisedAt)) ?? nil
        // pages：逐条容错解码（站点级页面地图）
        if let rawPages = try? c.decodeIfPresent([String: DPPValue].self, forKey: .pages) {
            for (pattern, value) in rawPages {
                guard let entryData = try? JSONEncoder().encode(value),
                      let entry = try? JSONDecoder().decode(PageMapEntry.self, from: entryData) else {
                    warnings.append("pages['\(pattern)'] skipped: structure not decodable")
                    continue
                }
                pages[pattern] = entry
            }
        }
        contentMain = Self.optString(c, .contentMain)
        // sections：命名分区（值容错转字符串，坏值丢弃记 warning）。
        // 页面声明标准形态是嵌套 content.sections——well-known 直喂等
        // 不经 JS 归一化的 JSON 也要能解，所以这里做嵌套回退。
        if let rawSections = try? c.decodeIfPresent([String: DPPValue].self, forKey: .sections) {
            for (name, value) in rawSections {
                if let selector = value.stringValue { sections[name] = selector }
                else { warnings.append("sections['\(name)'] skipped: selector must be a string") }
            }
        }
        if sections.isEmpty, let nested = try? c.decodeIfPresent(ContentBlock.self, forKey: .content) {
            contentMain = contentMain ?? nested.main
            if ignore.isEmpty { ignore = nested.ignore ?? [] }
            if let secs = nested.sections {
                for (name, value) in secs {
                    if let selector = value.stringValue { sections[name] = selector }
                }
            }
        }
        ignore = Self.optStringArray(c, .ignore)
        // views：逐视图解码——单个视图结构坏只丢该视图。
        if let rawViews = try? c.decodeIfPresent([String: DPPValue].self, forKey: .views) {
            for (name, value) in rawViews {
                guard let data = try? JSONEncoder().encode(value),
                      let view = try? JSONDecoder().decode(ProtocolView.self, from: data) else {
                    warnings.append("view '\(name)' skipped: structure not decodable")
                    continue
                }
                views[name] = view
            }
        }
        signals = Self.tolerantMap(c, .signals) { $0.stringValue }
        // actions：逐条解码；`run` 在 JS 归一化后是字符串，站点 JSON 直喂时
        // 是数组/对象——字符串化兜底，坏条目跳过记 warning。
        if let rawActions = try? c.decodeIfPresent([DPPValue].self, forKey: .actions) {
            for (idx, item) in rawActions.enumerated() {
                guard case .object(var dict) = item else {
                    warnings.append("actions[\(idx)] skipped: not an object")
                    continue
                }
                for stepKey in ["run", "undo"] {
                    switch dict[stepKey] {
                    case .string, .none:
                        break
                    case .some(let rawValue):
                        // 数组/对象形态（站点按 SDK 校验器写：undo 也接受数组）
                        // → 字符串化；否则 ProtocolAction 解不开、整条动作丢失。
                        if let data = try? JSONEncoder().encode(rawValue) {
                            dict[stepKey] = .string(String(data: data, encoding: .utf8) ?? "[]")
                        }
                    }
                }
                guard let actionData = try? JSONEncoder().encode(dict),
                      let action = try? JSONDecoder().decode(ProtocolAction.self, from: actionData) else {
                    warnings.append("actions[\(idx)] skipped: structure not decodable")
                    continue
                }
                actions.append(action)
            }
        } else if (try? c.decodeIfPresent([String: DPPValue].self, forKey: .actions)) != nil {
            warnings.append("actions skipped: expected array")
        }
        // events（v0.9.0 件 7）：字符串简写归一为 {watch}；对象形态原样保留
        // on/debounce/compare（宿主事件层执行，见 DPPEventCore）。归一失败
        // 的字段丢弃并记 warning，不拒载、不丢整条事件。
        if let rawEvents = try? c.decodeIfPresent([String: DPPValue].self, forKey: .events) {
            for (name, value) in rawEvents {
                switch value {
                case .string(let selector):
                    events[name] = ProtocolEvent(watch: selector)
                case .object(let obj):
                    guard let selector = obj["watch"]?.stringValue, !selector.isEmpty else {
                        warnings.append("events.\(name) skipped: object without watch")
                        continue
                    }
                    let on = DPPEventCore.normalizedOn(obj["on"]?.stringValue)
                    if let warning = on.warning { warnings.append("events.\(name): \(warning)") }
                    var debounce: Double?
                    if case .number(let raw)? = obj["debounce"] {
                        debounce = DPPEventCore.clampedDebounce(raw)
                        if let clamped = debounce, clamped != raw {
                            warnings.append("events.\(name): debounce \(raw)s clamped to \(clamped)s")
                        }
                    }
                    var compare: DPPEventCore.Compare?
                    if case .object(let rawCompare)? = obj["compare"] {
                        var values: [String: Double] = [:]
                        for (key, value) in rawCompare {
                            if case .number(let number) = value { values[key] = number }
                        }
                        let normalized = DPPEventCore.normalizedCompare(values)
                        compare = normalized.compare
                        if let warning = normalized.warning { warnings.append("events.\(name): \(warning)") }
                    }
                    events[name] = ProtocolEvent(watch: selector, on: on.on,
                                                 debounce: debounce, compare: compare)
                default:
                    warnings.append("events.\(name) skipped: expected selector string or {watch}")
                }
            }
        }
        context = Self.tolerantMap(c, .context) { value in
            let text = value.contextText
            return text.isEmpty ? nil : text
        }
        // JS 解析器自身的降级备注并入（不覆盖 Swift 侧条目）。
        warnings += Self.optStringArray(c, .warnings)
        self.warnings = warnings
        // checkout 字段级契约（v0.9.11）：缺 orderSummary 三件套只告警，
        // 不阻止旧适配包保存/运行；执行时按“金额未声明”处理。
        let checkoutWarnings = DPPCheckoutContract.warnings(for: self)
        if !checkoutWarnings.isEmpty {
            self.warnings += checkoutWarnings
        }
        let undoWarnings = DPPActionUndoCore.validationMessages(for: self)
        if !undoWarnings.isEmpty {
            self.warnings += undoWarnings
        }
    }
}
