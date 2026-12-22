import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 悬浮球「Web Apps」打开形式：手机抽屉式图标网格，最近使用优先，支持过滤与管理入口。
struct AgentBallWebAppsPanel: View {
    @ObservedObject var state: AgentBallPanel
    @ObservedObject private var store = WebAppStore.shared
    @ObservedObject private var registry = WebAppWindowRegistry.shared
    @Environment(\.appAccent) private var appAccent: Color
    @State private var query = ""
    @State private var hoveredID: UUID?
    @State private var draggingID: UUID?
    @State private var showManager = false

    private let columns = Array(
        repeating: GridItem(.flexible(minimum: 54, maximum: 80), spacing: 8, alignment: .top),
        count: 4)

    private var filteredApps: [WebApp] {
        let items = BallOpenModeCore.sortedWebApps(store.apps.map { app in
            BallOpenModeCore.WebAppItem(
                id: app.id, name: app.name, host: app.host,
                isSharedSession: app.shareSession, createdAt: app.createdAt,
                lastVisitedAt: app.lastVisitedAt, manualOrder: app.manualOrder)
        })
        return BallOpenModeCore.filterWebApps(items, query: query)
            .compactMap { store.app(id: $0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if store.apps.count > 1 {
                filterField
            }
            if store.apps.isEmpty {
                emptyState
            } else if filteredApps.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(String(localized: "No matching Web Apps"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else {
                LazyVGrid(columns: columns, alignment: .center, spacing: 10) {
                    ForEach(filteredApps) { app in
                        appTile(app)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .sheet(isPresented: $showManager) {
            WebAppsPanel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ball.mode.webApps")
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "square.grid.2x2.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(appAccent)
            Text(String(localized: "Web Apps"))
                .font(.system(size: 13, weight: .semibold))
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
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(appAccent)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Manage Web Apps…"))
            .accessibilityLabel(Text(String(localized: "Manage Web Apps…")))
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
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color.primary.opacity(0.065)))
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 22, weight: .light))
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
        .padding(.vertical, 14)
    }

    private func appTile(_ app: WebApp) -> some View {
        Button {
            state.openWebAppFromBall(app.id)
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    appIcon(app, size: 54)
                    if registry.open.contains(app.id) {
                        Circle()
                            .fill(.green)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                            .offset(x: 3, y: -3)
                            .accessibilityLabel(Text(String(localized: "Open")))
                    }
                }
                .padding(5)
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color.clear)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                        .opacity(hoveredID == app.id ? 1 : 0)
                        .scaleEffect(hoveredID == app.id ? 1 : 0.92)
                }
                .scaleEffect(hoveredID == app.id ? 1.03 : 1.0)
                Text(app.name)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.horizontal, 4)
            .padding(.vertical, 7)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .opacity(draggingID == app.id ? 0.32 : 1.0)
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: hoveredID)
        .onHover { hovering in
            if hovering {
                hoveredID = app.id
            } else if hoveredID == app.id {
                hoveredID = nil
            }
        }
        .onDrag {
            draggingID = app.id
            return NSItemProvider(object: app.id.uuidString as NSString)
        }
        .onDrop(of: [UTType.plainText],
                delegate: AgentBallWebAppDropDelegate(targetID: app.id, store: store,
                                                      draggingID: $draggingID))
        .help(app.host)
        .accessibilityLabel(Text(app.name))
        .accessibilityIdentifier("ball.webapp.\(app.id.uuidString)")
    }

    private func appIcon(_ app: WebApp, size: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
        return Group {
            if let icon = store.icon(for: app) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    shape.fill(Color.primary.opacity(0.08))
                    FaviconView(urlString: app.startURL, size: size * 0.56)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
    }
}
