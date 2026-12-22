import AppKit
import SwiftUI

/// Shared visual tokens for the redesigned API debugger (View layer only).
@MainActor
enum APIDebugDesign {
    static let codeFont = Font.system(size: 11.5, design: .monospaced)
    static let smallCodeFont = Font.system(size: 10.5, design: .monospaced)
    static let metaFont = Font.system(size: 10.5)
    static let tinyFont = Font.system(size: 9.5)
    static let cardCorner: CGFloat = 8

    static var panelBackground: Color { Color(nsColor: .windowBackgroundColor) }
    static var surfaceBackground: Color { Color(nsColor: .controlBackgroundColor) }
    static var fieldBackground: Color { Color(nsColor: .textBackgroundColor).opacity(0.72) }
    static var codeBackground: Color { Color(nsColor: .textBackgroundColor) }
    static var border: Color { Color(nsColor: .separatorColor).opacity(0.42) }
    static var subtleFill: Color { Color.primary.opacity(0.055) }
    static var rowHover: Color { Color.primary.opacity(0.045) }

    static func methodLabel(_ method: APIDebugMethod, protocolKind: APIDebugProtocol) -> String {
        switch protocolKind {
        case .websocket: return "WS"
        case .sse: return "SSE"
        case .http: return method.title
        }
    }

    static func methodColor(_ method: APIDebugMethod, protocolKind: APIDebugProtocol,
                            accent: Color) -> Color {
        switch protocolKind {
        case .sse: return .purple
        case .websocket: return .teal
        case .http:
            switch method {
            case .get: return .blue
            case .post: return .green
            case .put, .patch: return .orange
            case .delete: return .red
            case .head, .options: return .secondary
            }
        }
    }

    static func statusColor(_ code: Int) -> Color {
        if (200..<300).contains(code) { return .green }
        if (300..<400).contains(code) { return .blue }
        if (400..<500).contains(code) { return .orange }
        return .red
    }

    static func statusTextColor(_ code: Int) -> Color {
        if (200..<300).contains(code) { return .green }
        if (300..<400).contains(code) { return .blue }
        if (400..<500).contains(code) { return .orange }
        return .red
    }

    static func byteText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    static func durationText(_ milliseconds: Double) -> String {
        if milliseconds >= 1000 {
            return String(format: "%.2f s", milliseconds / 1000)
        }
        return "\(Int(milliseconds.rounded())) ms"
    }

    static func resolvedSummary(_ request: APIDebugRequest,
                                environment: APIDebugEnvironment?) -> String {
        let variables = APIDebugCore.environmentValues(environment)
        let resolved = APIDebugCore.resolveTemplates(request.url, variables: variables).text
        return resolved.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalizedFolder(_ folder: String?) -> String {
        let trimmed = folder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? String(localized: "Ungrouped") : trimmed
    }
}
