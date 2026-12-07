import AppKit
import Combine
import Foundation

/// MCP elicitation 的用户表单（v0.8.100）：平铺 schema → 字段。
///
/// 采样（sampling）两级同意：每服务器 `allowSampling` 开关（默认关）是总闸；
/// 打开后默认 `samplingRequireApproval` 为 true，逐次弹「允许一次/总是允许/
/// 拒绝」（v0.9.0 件 4；30 秒无人应答默认拒绝）。用户可在设置里关掉逐次询问。
/// 表单与采样审批都用非模态 sheet（`beginSheetModal`），主线程不被阻塞，桥端点
/// 可代替鼠标完成决策，E2E 因此是确定性的。没有窗口的后台实例直接按拒绝处理。
@MainActor
final class MCPConsentCenter: ObservableObject {
    static let shared = MCPConsentCenter()

    struct ElicitationResult {
        var action: String
        var content: [String: Any]?
    }

    struct PendingElicitation: Identifiable {
        let id: UUID
        let serverName: String
        let message: String
        let schema: [String: Any]
        let alert: NSAlert
        let form: MCPElicitationForm
        var resolve: ((ElicitationResult) -> Void)?
    }

    @Published private(set) var pendingElicitation: PendingElicitation?

    func requestElicitation(serverName: String, message: String,
                            schema: [String: Any],
                            timeout: TimeInterval = 120) async -> ElicitationResult {
        guard let fields = MCPReverseCore.elicitationFields(schema: schema) else {
            return ElicitationResult(action: "cancel", content: nil)
        }
        return await withCheckedContinuation { continuation in
            if pendingElicitation != nil {
                resolveElicitation(ElicitationResult(action: "cancel", content: nil))
            }
            let id = UUID()
            let form = MCPElicitationForm(fields: fields)
            let alert = NSAlert()
            alert.messageText = "MCP server “\(serverName)” has a question"
            alert.informativeText = message
            alert.alertStyle = .informational
            alert.accessoryView = form.view
            alert.addButton(withTitle: "Accept")
            alert.addButton(withTitle: "Decline")
            alert.addButton(withTitle: "Cancel")
            pendingElicitation = PendingElicitation(
                id: id, serverName: serverName, message: message, schema: schema,
                alert: alert, form: form,
                resolve: { continuation.resume(returning: $0) })

            Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { _ in
                Task { @MainActor in
                    guard self.pendingElicitation?.id == id else { return }
                    self.resolveElicitation(ElicitationResult(action: "cancel", content: nil))
                }
            }
            if let window = NSApp.keyWindow ?? NSApp.mainWindow
                ?? NSApp.windows.first(where: { $0.isVisible }) {
                alert.beginSheetModal(for: window) { response in
                    Task { @MainActor in self.finishElicitation(id: id, response: response) }
                }
            } else {
                // 无窗口（纯后台/无头）：不阻塞主线程，直接取消。
                resolveElicitation(ElicitationResult(action: "cancel", content: nil))
            }
        }
    }

    /// 桥/UI 统一入口：先收掉 sheet，再唤醒等待方（幂等）。
    func resolveElicitation(_ result: ElicitationResult) {
        guard let pending = pendingElicitation else { return }
        pendingElicitation = nil
        if let parent = pending.alert.window.sheetParent {
            parent.endSheet(pending.alert.window, returnCode: .alertThirdButtonReturn)
        } else {
            NSApp.abortModal()
        }
        pending.resolve?(result)
    }

    private func finishElicitation(id: UUID, response: NSApplication.ModalResponse) {
        guard pendingElicitation?.id == id, let pending = pendingElicitation else { return }
        switch response {
        case .alertFirstButtonReturn:
            if let values = pending.form.values() {
                resolveElicitation(ElicitationResult(action: "accept", content: values))
            } else {
                resolveElicitation(ElicitationResult(action: "cancel", content: nil))
            }
        case .alertSecondButtonReturn:
            resolveElicitation(ElicitationResult(action: "decline", content: nil))
        default:
            resolveElicitation(ElicitationResult(action: "cancel", content: nil))
        }
    }

    // MARK: - Sampling 逐次审批（v0.9.0 件 4）

    enum SamplingDecision: String {
        case allowOnce = "allow"
        case alwaysAllow = "always"
        case deny = "deny"
    }

    struct PendingSampling: Identifiable {
        let id: UUID
        let serverName: String
        let summary: String
        let maxTokens: Int
        let model: String
        let alert: NSAlert
        var resolve: ((SamplingDecision) -> Void)?
    }

    @Published private(set) var pendingSampling: PendingSampling?

    /// 借模型的逐次审批（`samplingRequireApproval` 打开时走这里）。
    /// **30 秒无人应答默认拒绝**——借模型与断点的默认放行相反。
    func requestSampling(serverName: String, summary: String,
                         maxTokens: Int, model: String,
                         timeout: TimeInterval = 30) async -> SamplingDecision {
        await withCheckedContinuation { continuation in
            if pendingSampling != nil {
                resolveSampling(.deny)
            }
            let id = UUID()
            let alert = NSAlert()
            alert.messageText = "MCP server “\(serverName)” wants to use your model"
            alert.informativeText = "\(summary)\n\nModel: \(model) · max \(maxTokens) tokens"
            alert.alertStyle = .informational
            alert.addButton(withTitle: "Allow Once")
            alert.addButton(withTitle: "Allow Always")
            alert.addButton(withTitle: "Deny")
            pendingSampling = PendingSampling(
                id: id, serverName: serverName, summary: summary,
                maxTokens: maxTokens, model: model, alert: alert,
                resolve: { continuation.resume(returning: $0) })
            Timer.scheduledTimer(withTimeInterval: timeout, repeats: false) { _ in
                Task { @MainActor in
                    guard self.pendingSampling?.id == id else { return }
                    self.resolveSampling(.deny)
                }
            }
            if let window = NSApp.keyWindow ?? NSApp.mainWindow
                ?? NSApp.windows.first(where: { $0.isVisible }) {
                alert.beginSheetModal(for: window) { response in
                    Task { @MainActor in self.finishSampling(id: id, response: response) }
                }
            } else {
                // 无窗口（锁屏/纯后台）：借模型默认拒绝，不阻塞等待方。
                resolveSampling(.deny)
            }
        }
    }

    /// 桥统一入口：先收掉 sheet，再唤醒等待方（幂等）。
    func resolveSampling(_ decision: SamplingDecision) {
        guard let pending = pendingSampling else { return }
        pendingSampling = nil
        if let parent = pending.alert.window.sheetParent {
            parent.endSheet(pending.alert.window, returnCode: .alertThirdButtonReturn)
        } else {
            NSApp.abortModal()
        }
        pending.resolve?(decision)
    }

    private func finishSampling(id: UUID, response: NSApplication.ModalResponse) {
        guard pendingSampling?.id == id else { return }
        switch response {
        case .alertFirstButtonReturn:
            resolveSampling(.allowOnce)
        case .alertSecondButtonReturn:
            resolveSampling(.alwaysAllow)
        default:
            resolveSampling(.deny)
        }
    }
}

/// 平铺 schema 的表单视图（字符串/数字/布尔/枚举）。
@MainActor
final class MCPElicitationForm {
    let view: NSView
    private let fields: [MCPReverseCore.ElicitationField]
    private let controls: [NSView]
    private let stack = NSStackView()

    init(fields: [MCPReverseCore.ElicitationField]) {
        self.fields = fields
        var views: [NSView] = []
        for field in fields {
            let label = NSTextField(labelWithString: field.title + (field.required ? " *" : ""))
            label.font = .systemFont(ofSize: 11, weight: .medium)
            let control: NSView
            if field.type == "boolean" {
                control = NSButton(checkboxWithTitle: "", target: nil, action: nil)
            } else if !field.options.isEmpty {
                let popup = NSPopUpButton()
                popup.addItems(withTitles: field.options)
                popup.controlSize = .small
                control = popup
            } else {
                let text = NSTextField()
                text.placeholderString = field.type == "string" ? "" : "Number"
                text.controlSize = .small
                text.widthAnchor.constraint(equalToConstant: 220).isActive = true
                control = text
            }
            stack.addArrangedSubview(label)
            stack.addArrangedSubview(control)
            views.append(control)
        }
        self.controls = views
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.frame = NSRect(x: 0, y: 0, width: 260,
                             height: CGFloat(max(1, fields.count)) * 42)
        view = stack
    }

    /// nil = 必填项缺失或数字非法（按 cancel 处理）。
    func values() -> [String: Any]? {
        var out: [String: Any] = [:]
        for (field, control) in zip(fields, controls) {
            if field.type == "boolean", let checkbox = control as? NSButton {
                out[field.name] = checkbox.state == .on
            } else if let popup = control as? NSPopUpButton {
                out[field.name] = popup.titleOfSelectedItem ?? ""
            } else if let text = control as? NSTextField {
                let value = text.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if value.isEmpty {
                    if field.required { return nil }
                    continue
                }
                if field.type == "integer" {
                    guard let number = Int(value) else { return nil }
                    out[field.name] = number
                } else if field.type == "number" {
                    guard let number = Double(value) else { return nil }
                    out[field.name] = number
                } else {
                    out[field.name] = value
                }
            }
        }
        return out
    }
}
