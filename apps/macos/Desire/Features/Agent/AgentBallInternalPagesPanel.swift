import SwiftUI

/// 悬浮球「内置页面」打开形式：列出 `desire://` 内置页，过滤并打开。
/// 行 hover 使用液态玻璃浮层（不用强调色平涂），与 Web Apps 抽屉统一手感。
struct AgentBallInternalPagesPanel: View {
    @ObservedObject var state: AgentBallPanel
    @Environment(\.appAccent) private var appAccent: Color
    @State private var query = ""
    @State private var hoveredRaw: String?

    private var filteredPages: [InternalPageKind] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return InternalPageKind.all }
        return InternalPageKind.all.filter { page in
            BallOpenModeCore.matches(trimmed, fields: [
                page.title, page.rawValue, "desire://\(page.rawValue)",
            ])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            filterField
            if filteredPages.isEmpty {
                Text(String(localized: "No matching built-in pages"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 2) {
                    ForEach(filteredPages, id: \.rawValue) { page in
                        pageRow(page)
                    }
                }
            }
        }
        .padding(14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ball.mode.internalPages")
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "square.stack.3d.up")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(appAccent)
            Text(String(localized: "Built-in Pages"))
                .font(.system(size: 12.5, weight: .semibold))
            Text(query.isEmpty
                 ? "\(InternalPageKind.all.count)"
                 : "\(filteredPages.count)/\(InternalPageKind.all.count)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            Spacer(minLength: 0)
        }
    }

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            TextField(String(localized: "Filter Built-in Pages"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .accessibilityIdentifier("ball.internalPages.filter")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ball.internalPages.filter.clear")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.055)))
    }

    private func pageRow(_ page: InternalPageKind) -> some View {
        let isHovered = hoveredRaw == page.rawValue
        return Button {
            state.openInternalPageFromBall(page)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: page.icon)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(appAccent)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(appAccent.opacity(0.12))
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(page.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("desire://\(page.rawValue)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.forward")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.clear)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 12))
                    .opacity(isHovered ? 1 : 0)
                    .scaleEffect(isHovered ? 1 : 0.94)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered ? 1.01 : 1.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: hoveredRaw)
        .onHover { hovering in
            if hovering {
                hoveredRaw = page.rawValue
            } else if hoveredRaw == page.rawValue {
                hoveredRaw = nil
            }
        }
        .help("desire://\(page.rawValue)")
        .accessibilityLabel(Text(page.title))
        .accessibilityIdentifier("ball.internalPage.\(page.rawValue)")
    }
}
