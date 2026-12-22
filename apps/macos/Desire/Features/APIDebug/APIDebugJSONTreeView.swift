import SwiftUI

/// Expandable structured preview for a parsed JSON response body.
struct APIDebugJSONTreeView: View {
    let root: APIDebugJSONNode
    @Environment(\.appAccent) private var appAccent: Color
    @State private var collapsed: Set<String> = []

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            VStack(alignment: .leading, spacing: 0) {
                row(root, depth: 0)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.panelBackground)
        .accessibilityIdentifier("apiDebug.jsonPreview")
    }

    private func row(_ node: APIDebugJSONNode, depth: Int) -> AnyView {
        switch node.kind {
        case .object(let children):
            let isCollapsed = collapsed.contains(node.id)
            return AnyView(VStack(alignment: .leading, spacing: 0) {
                containerHeader(node: node, depth: depth, open: "{",
                                countText: String(format: String(localized: "%lld keys"), children.count),
                                isCollapsed: isCollapsed, hasChildren: !children.isEmpty) {
                    toggle(node.id)
                }
                if !isCollapsed {
                    ForEach(children) { child in
                        row(child, depth: depth + 1)
                    }
                    closingRow(depth: depth, close: "}")
                }
            })
        case .array(let children):
            let isCollapsed = collapsed.contains(node.id)
            return AnyView(VStack(alignment: .leading, spacing: 0) {
                containerHeader(node: node, depth: depth, open: "[",
                                countText: String(format: String(localized: "%lld items"), children.count),
                                isCollapsed: isCollapsed, hasChildren: !children.isEmpty) {
                    toggle(node.id)
                }
                if !isCollapsed {
                    ForEach(children) { child in
                        row(child, depth: depth + 1)
                    }
                    closingRow(depth: depth, close: "]")
                }
            })
        case .string(let value):
            return AnyView(scalarRow(node: node, depth: depth,
                                     text: "\"\(value)\"", color: .green))
        case .number(let value):
            return AnyView(scalarRow(node: node, depth: depth, text: value, color: .orange))
        case .bool(let value):
            return AnyView(scalarRow(node: node, depth: depth,
                                     text: value ? "true" : "false", color: .purple))
        case .null:
            return AnyView(scalarRow(node: node, depth: depth, text: "null", color: .secondary))
        }
    }

    private func containerHeader(node: APIDebugJSONNode, depth: Int, open: String,
                                 countText: String, isCollapsed: Bool,
                                 hasChildren: Bool, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 4) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 11)
                if depth > 0 {
                    Text(verbatim: "\"\(node.key)\"")
                        .foregroundStyle(appAccent)
                    Text(verbatim: ":")
                        .foregroundStyle(.secondary)
                }
                Text(verbatim: open)
                    .foregroundStyle(.secondary)
                Text(verbatim: countText)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 3)
                if isCollapsed {
                    Text(verbatim: "…")
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .font(APIDebugDesign.smallCodeFont)
            .padding(.leading, CGFloat(depth) * 16)
            .frame(height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!hasChildren)
    }

    private func toggle(_ id: String) {
        if collapsed.contains(id) {
            collapsed.remove(id)
        } else {
            collapsed.insert(id)
        }
    }

    private func closingRow(depth: Int, close: String) -> some View {
        HStack(spacing: 4) {
            Spacer()
                .frame(width: 15)
            Text(verbatim: close)
                .font(APIDebugDesign.smallCodeFont)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(.leading, CGFloat(depth) * 16)
        .frame(height: 21)
    }

    private func scalarRow(node: APIDebugJSONNode, depth: Int, text: String,
                           color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Spacer()
                .frame(width: 15)
            if depth > 0 {
                Text(verbatim: "\"\(node.key)\"")
                    .font(APIDebugDesign.smallCodeFont)
                    .foregroundStyle(appAccent)
                Text(verbatim: ":")
                    .font(APIDebugDesign.smallCodeFont)
                    .foregroundStyle(.secondary)
            }
            Text(verbatim: text)
                .font(APIDebugDesign.smallCodeFont)
                .foregroundStyle(color)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .padding(.leading, CGFloat(depth) * 16)
        .frame(minHeight: 23)
    }
}
