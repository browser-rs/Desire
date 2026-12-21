import SwiftUI

/// PDF 安全入口的两个小面板（v0.9.21 ⑦-1b）：水印、打开密码。
/// 只收集参数，导出（另存面板 + 写文件）由 `PDFViewerView` 做——纯渲染、回调出参。

/// 水印草稿（视图层参数；落盘走 `PDFWorkbenchModel.watermark`）。
struct PDFWatermarkDraft: Equatable {
    var text = "DRAFT"
    /// 0.05–1。
    var opacity = 0.3
    /// 角度（度）。
    var angle = 30.0
    var fontSize = 36.0
}

/// 导出结果：`saved` 带文件名；`failed` 带给用户看的文案。
enum PDFSecurityExportOutcome: Equatable {
    case saved(String)
    case cancelled
    case failed(String)
}

struct PDFWatermarkSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft = PDFWatermarkDraft()
    @State private var failure: String?
    let onApply: (PDFWatermarkDraft) -> PDFSecurityExportOutcome

    var body: some View {
        DesireSheetScaffold(
            icon: "textformat.abc",
            title: String(localized: "Add a text watermark to a copy"),
            width: 380,
            height: 420,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(String(localized: "Watermark text"), text: $draft.text)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("watermark-text")
                            sliderRow(String(localized: "Opacity"), value: $draft.opacity,
                                      range: 0.05...1, step: nil, valueText: "\(Int((draft.opacity * 100).rounded()))%",
                                      identifier: "watermark-opacity")
                            sliderRow(String(localized: "Angle"), value: $draft.angle,
                                      range: 0...90, step: 5, valueText: "\(Int(draft.angle))°",
                                      identifier: "watermark-angle")
                            sliderRow(String(localized: "Font size"), value: $draft.fontSize,
                                      range: 12...120, step: 4, valueText: "\(Int(draft.fontSize)) pt",
                                      identifier: "watermark-size")
                        }
                    }
                    Text(String(localized: "Every page is redrawn as an image with the watermark tiled across it."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let failure {
                        DesireSheetNotice(kind: .warning, message: failure)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("watermark-cancel")
                    Button(String(localized: "Add Watermark…")) {
                        switch onApply(draft) {
                        case .saved: dismiss()
                        case .cancelled: break
                        case .failed(let message): failure = message
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("watermark-apply")
                }
            }
        )
    }

    /// 标签 + 滑块 + 当前值一行。
    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                           step: Double?, valueText: String, identifier: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            if let step {
                Slider(value: value, in: range, step: step)
                    .accessibilityIdentifier(identifier)
            } else {
                Slider(value: value, in: range)
                    .accessibilityIdentifier(identifier)
            }
            Text(valueText)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
    }
}

/// 自动化预设的密码草稿（仅 DEBUG 桥 `POST /diag/pdf-lock` 写入，取一次即清）。
/// 安全输入框没法经无障碍赋值：选区 / 选中文本属性不可设置，直接写值也进不到界面
/// 状态，后台实例又没有键窗口收按键（2026-12-13 实测）。预设草稿之后，面板的
/// 校验、按钮与导出照常走界面。草稿只在内存里，不进日志。
@MainActor
enum PDFAutomation {
    private static var draft: (password: String, confirmation: String)?

    /// `mismatch` = 只填第一栏，用来验证"两次不一致时按钮禁用"。
    static func setLockDraft(_ password: String, mismatch: Bool) {
        draft = (password, mismatch ? "" : password)
    }

    static func takeLockDraft() -> (password: String, confirmation: String) {
        defer { draft = nil }
        return draft ?? ("", "")
    }
}

struct PDFPasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var password: String
    @State private var confirmation: String
    @State private var failure: String?
    /// 密码只经这里传给导出函数；不进日志、会话或动作账本。
    let onSave: (String) -> PDFSecurityExportOutcome

    init(onSave: @escaping (String) -> PDFSecurityExportOutcome) {
        self.onSave = onSave
        let draft = PDFAutomation.takeLockDraft()
        _password = State(initialValue: draft.password)
        _confirmation = State(initialValue: draft.confirmation)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "lock.doc",
            title: String(localized: "Save a copy that needs a password to open"),
            width: 380,
            height: 380,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            SecureField(String(localized: "Password"), text: $password)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("lock-password")
                            SecureField(String(localized: "Confirm password"), text: $confirmation)
                                .textFieldStyle(.roundedBorder)
                                .accessibilityIdentifier("lock-confirm")
                            if !confirmation.isEmpty, confirmation != password {
                                DesireSheetNotice(kind: .warning, message: String(localized: "Passwords do not match"))
                            }
                        }
                    }
                    Text(String(localized: "The password is only used to write the copy — it is not stored."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let failure {
                        DesireSheetNotice(kind: .warning, message: failure)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("lock-cancel")
                    Button(String(localized: "Save Locked Copy…")) {
                        switch onSave(password) {
                        case .saved: dismiss()
                        case .cancelled: break
                        case .failed(let message): failure = message
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(password.isEmpty || password != confirmation)
                    .accessibilityIdentifier("lock-apply")
                }
            }
        )
    }

}
