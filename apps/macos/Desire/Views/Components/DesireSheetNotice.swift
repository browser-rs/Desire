import SwiftUI

/// 统一 Sheet 内提示条：错误 / 警告 / 信息 / 成功。
///
/// 只负责呈现，不持有业务状态；调用方通过 `message` 与可选 `detail`/动作驱动。
struct DesireSheetNotice: View {
    enum Kind {
        case error
        case warning
        case info
        case success

        var symbol: String {
            switch self {
            case .error: return "exclamationmark.triangle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .info: return "info.circle.fill"
            case .success: return "checkmark.circle.fill"
            }
        }

        var color: Color {
            switch self {
            case .error: return .red
            case .warning: return .orange
            case .info: return .secondary
            case .success: return .green
            }
        }
    }

    let kind: Kind
    let message: String
    var detail: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: kind.symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(kind.color)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(kind == .info ? .primary : kind.color)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(kind.color.opacity(kind == .info ? 0.06 : 0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(kind.color.opacity(kind == .info ? 0.12 : 0.18), lineWidth: 0.5))
    }
}
