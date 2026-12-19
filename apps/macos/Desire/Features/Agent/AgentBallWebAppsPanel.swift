import AppKit
import SwiftUI

/// 悬浮球「Web Apps」打开形式：已安装 Web Apps 列表，最近使用优先，支持过滤与管理入口。
struct AgentBallWebAppsPanel: View {
    @ObservedObject var state: AgentBallPanel
    @ObservedObject private var store = WebAppStore.shared
    @ObservedObject private var registry = WebAppWindowRegistry.shared
    @Environment(\.appAccent) private var appAccent: Color
    @State private var query = ""
    @State private var hoveredID: UUID?
    @State private var showManager = false

    private var filteredApps: [WebApp] {
        let items = BallOpenModeCore.sortedWebApps(store.apps.map { app in
            BallOpenModeCore.WebAppItem(
                id: app.id, name: app.name, host: app.host,
                isSharedSession: app.shareSession, createdAt: app.createdAt,
                lastVisitedAt: app.lastVisitedAt)
        })
        return BallOpenModeCore.filterWebApps(items, query: query)
            .compactMap { store.app(id: $0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if store.apps.count > 1 {
                filterField
            }
            if store.apps.isEmpty {
                emptyState
            } else if filteredApps.isEmpty {
                Text(String(localized: "No matching Web Apps"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else {
                VStack(spacing: 1) {
                    ForEach(filteredApps) { app in
                        appRow(app)
                    }
                }
            }
        }
        .padding(14)
        .sheet(isPresented: $showManager) {
            WebAppsPanel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ball.mode.webApps")
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(appAccent)
            Text(String(localized: "Web Apps"))
                .font(.system(size: 12.5, weight: .semibold))
            Text("\(store.apps.count)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.07)))
            Spacer(minLength: 4)
            Button {
                showManager = true
            } label: {
                Text(String(localized: "Manage Web Apps…"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(appAccent)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("ball.webapps.manage")
        }
    }

    private var filterField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            TextField(String(localized: "Filter Web Apps"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .accessibilityIdentifier("ball.webapps.filter")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ball.webapps.filter.clear")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.055)))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(.tertiary)
            Text(String(localized: "No Web Apps installed yet."))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                showManager = true
            } label: {
                Text(String(localized: "Manage Web Apps…"))
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(appAccent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func appRow(_ app: WebApp) -> some View {
        Button {
            state.openWebAppFromBall(app.id)
        } label: {
            HStack(spacing: 9) {
                appIcon(app)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(app.host)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if registry.open.contains(app.id) {
                    Circle()
                        .fill(.green)
                        .frame(width: 6, height: 6)
                        .accessibilityLabel(Text(String(localized: "Open")))
                }
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(hoveredID == app.id ? appAccent.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering {
                hoveredID = app.id
            } else if hoveredID == app.id {
                hoveredID = nil
            }
        }
        .accessibilityIdentifier("ball.webapp.\(app.id.uuidString)")
    }

    @ViewBuilder
    private func appIcon(_ app: WebApp) -> some View {
        if let icon = store.icon(for: app) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            FaviconView(urlString: app.startURL, size: 22)
                .frame(width: 24, height: 24)
        }
    }
}
