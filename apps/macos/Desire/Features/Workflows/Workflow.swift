import Foundation

/// 网页工作流（v0.7.29）：把用户在页面上的一串操作（点击/输入/选择/导航）
/// 存成可回放的步骤。**纯数据结构**（Foundation-only，进 harness）。
///
/// 选择器是**多候选**的：录制时尽量同时存 data-testid / id / name / aria-label /
/// 文本 / nth-child 路径，回放按顺序尝试——单靠 nth-child 的规则在页面改版后必坏。
nonisolated struct Workflow: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    /// 站点作用域（小写 host；回放/列表按它匹配子域）。
    var host: String
    /// 录制开始时的页面 URL（回放先导航到这里）。
    var startURL: String
    var createdAt: Date
    var updatedAt: Date
    var steps: [Step]
    /// 访问匹配站点时是否提示运行（v0.8.0）。Optional：旧文件缺键解码为 nil。
    var offerOnVisit: Bool? = nil
    /// 创建时所在档案/容器（v0.9.3 件 3-1）：定时回放沿用同一登录态。
    /// nil = Default（旧文件缺键）。
    var profileID: UUID? = nil
    var containerID: UUID? = nil
    /// 工作流级输入参数（v0.9.28 ③-1）：手动/桥在回放前提供，插值同 {{name}}。
    /// Optional：旧文件缺键解码为 nil。
    var inputs: [Input]? = nil
    /// Webhook 触发配置（v0.9.29 ③-1）；旧文件缺键解码为 nil。
    var webhook: Webhook? = nil

    /// 工作流输入参数声明（v0.9.28 ③-1；v0.9.30 ③-1 类型化）。
    /// 类型/约束全部 Optional + decodeIfPresent：旧文件缺键 = string/无约束。
    nonisolated struct Input: Codable, Equatable, Sendable {
        var name: String
        var description: String? = nil
        var defaultValue: String? = nil
        var required: Bool = false
        var sensitive: Bool = false
        /// 磁盘保留 raw string（string/number/boolean/enum/url）；nil/空 = string。
        var type: String? = nil
        /// 仅 enum 适用。
        var choices: [String]? = nil
        /// 仅 number 适用。
        var minimum: Double? = nil
        var maximum: Double? = nil

        private enum CodingKeys: String, CodingKey {
            case name, description, defaultValue, required, sensitive
            case type, choices, minimum, maximum
        }

        init(name: String, description: String? = nil, defaultValue: String? = nil,
             required: Bool = false, sensitive: Bool = false,
             type: String? = nil, choices: [String]? = nil,
             minimum: Double? = nil, maximum: Double? = nil) {
            self.name = name
            self.description = description
            self.defaultValue = defaultValue
            self.required = required
            self.sensitive = sensitive
            self.type = type
            self.choices = choices
            self.minimum = minimum
            self.maximum = maximum
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            description = try c.decodeIfPresent(String.self, forKey: .description)
            defaultValue = try c.decodeIfPresent(String.self, forKey: .defaultValue)
            required = try c.decodeIfPresent(Bool.self, forKey: .required) ?? false
            sensitive = try c.decodeIfPresent(Bool.self, forKey: .sensitive) ?? false
            type = try c.decodeIfPresent(String.self, forKey: .type)
            choices = try c.decodeIfPresent([String].self, forKey: .choices)
            minimum = try c.decodeIfPresent(Double.self, forKey: .minimum)
            maximum = try c.decodeIfPresent(Double.self, forKey: .maximum)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(name, forKey: .name)
            try c.encodeIfPresent(description, forKey: .description)
            try c.encodeIfPresent(defaultValue, forKey: .defaultValue)
            try c.encode(required, forKey: .required)
            try c.encode(sensitive, forKey: .sensitive)
            try c.encodeIfPresent(type, forKey: .type)
            try c.encodeIfPresent(choices, forKey: .choices)
            try c.encodeIfPresent(minimum, forKey: .minimum)
            try c.encodeIfPresent(maximum, forKey: .maximum)
        }
    }

    /// Webhook 触发与发送凭据配置（v0.9.29 ③-1；v0.9.30 ④-1 签名/轮换）。
    /// v0.9.30 新字段全部 Optional + 手写 decodeIfPresent：旧文件缺键 = token-only。
    nonisolated struct Webhook: Codable, Equatable, Sendable {
        var token: String
        var enabled: Bool
        /// 是否要求 HMAC 签名（false/nil = 旧 token-only 兼容）。
        var signingEnabled: Bool? = nil
        /// 签名时是否要求 X-Desire-Timestamp（签名开启且缺省 = true）。
        var requireTimestamp: Bool? = nil
        /// AppSecretsVault.workflowWebhookKeys 的引用；明文密钥绝不进工作流 JSON。
        var secretRef: String? = nil
        /// 上一代密钥宽限到期；retire 或关闭签名后清空。
        var previousSecretExpiresAt: Date? = nil

        private enum CodingKeys: String, CodingKey {
            case token, enabled, signingEnabled, requireTimestamp, secretRef, previousSecretExpiresAt
        }

        init(token: String, enabled: Bool, signingEnabled: Bool? = nil,
             requireTimestamp: Bool? = nil, secretRef: String? = nil,
             previousSecretExpiresAt: Date? = nil) {
            self.token = token
            self.enabled = enabled
            self.signingEnabled = signingEnabled
            self.requireTimestamp = requireTimestamp
            self.secretRef = secretRef
            self.previousSecretExpiresAt = previousSecretExpiresAt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            token = try c.decodeIfPresent(String.self, forKey: .token) ?? ""
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
            signingEnabled = try c.decodeIfPresent(Bool.self, forKey: .signingEnabled)
            requireTimestamp = try c.decodeIfPresent(Bool.self, forKey: .requireTimestamp)
            secretRef = try c.decodeIfPresent(String.self, forKey: .secretRef)
            previousSecretExpiresAt = try c.decodeIfPresent(Date.self, forKey: .previousSecretExpiresAt)
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(token, forKey: .token)
            try c.encode(enabled, forKey: .enabled)
            try c.encodeIfPresent(signingEnabled, forKey: .signingEnabled)
            try c.encodeIfPresent(requireTimestamp, forKey: .requireTimestamp)
            try c.encodeIfPresent(secretRef, forKey: .secretRef)
            try c.encodeIfPresent(previousSecretExpiresAt, forKey: .previousSecretExpiresAt)
        }
    }

    struct Step: Codable, Identifiable, Equatable {
        var id: UUID
        var kind: Kind
        /// 有序候选选择器；`text:` 前缀表示按可见文本匹配（回放器解析）。
        var selectors: [String]
        /// input/select 的值；敏感字段恒为 nil（回放时由用户输入）。
        var value: String?
        /// navigate 的目标 URL。
        var url: String?
        /// 敏感字段（密码/卡号/验证码…）：值绝不落盘。
        var sensitive: Bool
        /// 人类可读说明（面板展示）。
        var note: String?
        /// 断言步骤（v0.9.25 ③-1）：`kind == .assert` 时必填；if 条件复用同一套断言。
        var assertion: Assertion? = nil
        /// repeatBlock 的循环次数（v0.9.26 ③-1）：1…50；Optional 让旧文件缺键安全。
        var repeatCount: Int? = nil
        /// 页面变量名 / 打开标签的句柄（v0.9.27 ③-1）；旧步骤缺键 = nil。
        var variableName: String? = nil
        /// extract 的抽取模式：text|value|attribute|title|url；缺省 text。
        var extractMode: String? = nil
        /// extract 的 attribute 模式属性名。
        var extractAttribute: String? = nil
        /// 步骤级重试次数（v0.9.28 ③-1）：0…3；可选，旧文件缺键 = nil（0 次）。
        var retryCount: Int? = nil
        /// 步骤级等待超时秒数（v0.9.28 ③-1）：1…60；仅 navigate/openTab/waitFor。
        var timeoutSeconds: Int? = nil

        enum Kind: String, Codable, CaseIterable {
            case navigate, click, input, select, key, waitFor, assert
            // v0.9.26 ③-1 控制流标记步
            case ifCondition = "if"
            case elseBranch = "else"
            case endIf = "endIf"
            case repeatBlock = "repeat"
            case endRepeat = "endRepeat"
            // v0.9.27 ③-1 跨标签 + 页面变量
            case openTab, switchTab, closeTab, extract
        }

        init(id: UUID = UUID(), kind: Kind, selectors: [String] = [],
             value: String? = nil, url: String? = nil,
             sensitive: Bool = false, note: String? = nil,
             assertion: Assertion? = nil, repeatCount: Int? = nil,
             variableName: String? = nil, extractMode: String? = nil,
             extractAttribute: String? = nil,
             retryCount: Int? = nil, timeoutSeconds: Int? = nil) {
            self.id = id
            self.kind = kind
            self.selectors = selectors
            self.value = value
            self.url = url
            self.sensitive = sensitive
            self.note = note
            self.assertion = assertion
            self.repeatCount = repeatCount
            self.variableName = variableName
            self.extractMode = extractMode
            self.extractAttribute = extractAttribute
            self.retryCount = retryCount
            self.timeoutSeconds = timeoutSeconds
        }
    }

    /// 断言步骤的声明（v0.9.25 ③-1）。selector 类断言复用 `Step.selectors`。
    nonisolated struct Assertion: Codable, Equatable, Sendable {
        enum Kind: String, Codable, CaseIterable, Sendable {
            case textPresent = "text-present"
            case textAbsent = "text-absent"
            case selectorExists = "selector-exists"
            case selectorAbsent = "selector-absent"
            case titleContains = "title-contains"
            case urlContains = "url-contains"
            case valueEquals = "value-equals"
        }
        var type: Kind
        var expected: String?
        var caseSensitive: Bool? = nil
    }

    init(id: UUID = UUID(), name: String, host: String, startURL: String,
         createdAt: Date = Date(), updatedAt: Date = Date(), steps: [Step],
         offerOnVisit: Bool? = nil, profileID: UUID? = nil, containerID: UUID? = nil,
         inputs: [Input]? = nil, webhook: Webhook? = nil) {
        self.id = id
        self.name = name
        self.host = host
        self.startURL = startURL
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.steps = steps
        self.offerOnVisit = offerOnVisit
        self.profileID = profileID
        self.containerID = containerID
        self.inputs = inputs
        self.webhook = webhook
    }
}

/// 工作流一次运行的留痕（v0.9.25 ③-1）：最近 20 条随面板/桥回看；截图只存路径。
nonisolated struct WorkflowRunRecord: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var workflowID: UUID
    var workflowName: String
    var startedAt: Date
    var durationMs: Int
    var ok: Bool
    var results: [WorkflowRunStep]
    var screenshotPath: String?
    var trigger: String  // manual | scheduled | offscreen | tool | webhook
    /// 运行 Trace 关联（v0.9.33 W-03）：旧记录缺键 nil。
    var traceID: UUID? = nil
}

nonisolated struct WorkflowRunStep: Codable, Equatable, Sendable {
    var index: Int
    var kind: String
    var ok: Bool
    var message: String
    var assertionType: String? = nil
    /// 本步实际尝试次数（v0.9.28 ③-1）：仅 retryCount > 0 时可能出现 >1；旧记录缺键 nil。
    var attempts: Int? = nil
    /// 失败分类（v0.9.31 F-02）；Optional 让旧运行历史缺键仍可读。
    var failureCode: String? = nil
    var pageActionAttempted: Bool? = nil
    var outcomeKnown: Bool? = nil
    var retryable: Bool? = nil

    init(index: Int, kind: String, ok: Bool, message: String,
         assertionType: String? = nil, attempts: Int? = nil,
         failureCode: String? = nil, pageActionAttempted: Bool? = nil,
         outcomeKnown: Bool? = nil, retryable: Bool? = nil) {
        self.index = index
        self.kind = kind
        self.ok = ok
        self.message = message
        self.assertionType = assertionType
        self.attempts = attempts
        self.failureCode = failureCode
        self.pageActionAttempted = pageActionAttempted
        self.outcomeKnown = outcomeKnown
        self.retryable = retryable
    }
}

/// 站点触发的工作流提示（v0.8.0）：页面加载后显示非模态条，用户点 Run 才执行。
nonisolated struct WorkflowSuggestion: Identifiable, Equatable {
    let id = UUID()
    let workflowID: UUID
    let name: String
    let host: String
}

nonisolated enum WorkflowLogic {
    // MARK: - 站点

    static func host(of urlString: String) -> String? {
        guard let host = URL(string: urlString)?.host, !host.isEmpty else { return nil }
        return host.lowercased()
    }

    /// 工作流是否适用于该 URL（同域或子域）。
    static func matchesSite(_ workflow: Workflow, url: String) -> Bool {
        guard let host = host(of: url), !workflow.host.isEmpty else { return false }
        let scope = workflow.host.lowercased()
        return host == scope || host.hasSuffix("." + scope)
    }

    // MARK: - 选择器

    /// 基本合法性：非空、长度有界、无控制字符；`text:` 候选要求有内容。
    static func isValidSelector(_ raw: String) -> Bool {
        let selector = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selector.isEmpty, selector.count <= 500 else { return false }
        if selector.hasPrefix("text:") {
            return selector.dropFirst("text:".count)
                .trimmingCharacters(in: .whitespacesAndNewlines).count >= 1
        }
        guard selector.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        return true
    }

    static func isValid(_ step: Workflow.Step) -> Bool {
        switch step.kind {
        case .navigate:
            return step.url?.isEmpty == false
        case .assert:
            guard let assertion = step.assertion else { return false }
            return isValidAssertion(assertion, selectors: step.selectors)
        case .ifCondition:
            guard let assertion = step.assertion else { return false }
            return isValidAssertion(assertion, selectors: step.selectors)
        case .repeatBlock:
            guard let count = step.repeatCount else { return false }
            return (1...WorkflowFlowCore.maxRepeatCount).contains(count)
        case .elseBranch, .endIf, .endRepeat:
            return true
        case .openTab:
            guard let url = step.url else { return false }
            return WorkflowVarsCore.isValidOpenURL(url)
        case .switchTab:
            guard let target = step.value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !target.isEmpty else { return false }
            return target == WorkflowVarsCore.reservedName || WorkflowVarsCore.isValidTabHandle(target)
        case .closeTab:
            return true
        case .extract:
            return WorkflowVarsCore.isValidExtractStep(
                variableName: step.variableName, extractMode: step.extractMode,
                extractAttribute: step.extractAttribute, selectors: step.selectors)
        case .click, .input, .select, .key, .waitFor:
            return step.selectors.contains(where: isValidSelector)
                || (step.kind == .key)
        }
    }

    /// 断言是否可执行（与回放器/编辑器共用）：文本类要 expected 非空；selector 类
    /// 要至少一个合法选择器；value-equals 要 expected 非 nil（允许空串）且有选择器。
    static func isValidAssertion(_ assertion: Workflow.Assertion, selectors: [String]) -> Bool {
        switch assertion.type {
        case .textPresent, .textAbsent, .titleContains, .urlContains:
            return !(assertion.expected ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .selectorExists, .selectorAbsent:
            return selectors.contains(where: isValidSelector)
        case .valueEquals:
            return assertion.expected != nil && selectors.contains(where: isValidSelector)
        }
    }

    // MARK: - 敏感字段

    /// 字段名/类型里出现这些片段就按敏感处理（宁严勿松：值不落盘）。
    static let sensitiveHints = [
        "pass", "card", "cvv", "cvc", "token", "secret", "otp",
        "one-time", "credit", "securitycode", "pin",
    ]

    static func isSensitiveField(type: String?, autocomplete: String?,
                                 name: String?, id: String?, placeholder: String?) -> Bool {
        if (type ?? "").lowercased() == "password" { return true }
        if (autocomplete ?? "").lowercased().hasPrefix("cc-") { return true }
        let hay = [name, id, placeholder]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        return sensitiveHints.contains { hay.contains($0) }
    }

    /// 录制入库前的净化：敏感步骤标记 + 清空值。
    static func sanitized(_ step: Workflow.Step, sensitive: Bool) -> Workflow.Step {
        var copy = step
        copy.sensitive = sensitive
        if sensitive { copy.value = nil }
        return copy
    }

    // MARK: - 回放准备

    /// 敏感步骤里还没填值的（面板先收集，再允许运行）。
    static func missingSensitiveValues(_ workflow: Workflow,
                                       values: [UUID: String]) -> [UUID] {
        workflow.steps
            .filter { $0.sensitive && (values[$0.id] ?? "").isEmpty }
            .map(\.id)
    }

    /// 回放用的步骤（把用户本次输入的值填进敏感步骤；不写回工作流本身）。
    static func stepsForReplay(_ workflow: Workflow,
                               values: [UUID: String]) -> [Workflow.Step] {
        workflow.steps.map { step in
            var copy = step
            if copy.sensitive, let value = values[step.id], !value.isEmpty {
                copy.value = value
            }
            return copy
        }
    }
}
