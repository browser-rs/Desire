import AppKit
import SwiftUI

/// API 调试面板（v0.9.44）：类似 Postman / Apifox 的本地 API 工作台。
/// 左侧收藏请求与历史，中间请求/响应，右侧 AI 助手；支持 HTTP / SSE / WebSocket。
struct APIDebugView: View {
    @ObservedObject private var store = APIDebugStore.shared
    @Environment(\.appAccent) private var appAccent: Color
    /// nil = follow the window width (auto open on wide, collapsed on compact).
    @State private var aiManual: Bool?
    @State private var showEnvironmentSheet = false
    @State private var showCurlSheet = false
    @State private var showSaveSheet = false

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 960
            let aiVisible = aiManual ?? !compact
            let sidebarWidth: CGFloat = compact ? 196 : 224
            VStack(spacing: 0) {
                topBar(compact: compact, aiVisible: aiVisible)
                Divider()
                HStack(spacing: 0) {
                    APIDebugSidebarView(
                        store: store,
                        onNew: { store.newRequest() },
                        onImportCurl: { showCurlSheet = true })
                        .frame(width: sidebarWidth)
                    Divider()
                    VStack(spacing: 0) {
                        APIDebugRequestEditorView(store: store)
                            .frame(maxHeight: 318)
                        Divider()
                        APIDebugResponseView(store: store)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if !compact, aiVisible {
                        Divider()
                        APIDebugAIPanelView(store: store)
                            .frame(width: 286)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .trailing) {
                    if compact, aiVisible {
                        APIDebugAIPanelView(store: store)
                            .frame(width: min(300, max(248, geo.size.width - 48)))
                            .frame(maxHeight: .infinity)
                            .background(Color(nsColor: .windowBackgroundColor))
                            .overlay(alignment: .leading) {
                                Rectangle().fill(Color(nsColor: .separatorColor).opacity(0.5))
                                    .frame(width: 1)
                            }
                            .shadow(color: .black.opacity(0.20), radius: 12, x: -3)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                            .accessibilityIdentifier("apiDebug.aiPanel.overlay")
                    }
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showEnvironmentSheet) {
            APIDebugEnvironmentSheet(store: store)
        }
        .sheet(isPresented: $showCurlSheet) {
            APIDebugCurlSheet(store: store)
        }
        .sheet(isPresented: $showSaveSheet) {
            APIDebugSaveSheet(store: store)
        }
        .onChange(of: store.request.protocolKind) { _, _ in
            store.stopStream()
        }
        .accessibilityIdentifier("apiDebug.root")
    }

    private func topBar(compact: Bool, aiVisible: Bool) -> some View {
        HStack(spacing: compact ? 7 : 10) {
            Image(systemName: "network")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(appAccent)
            Text(String(localized: "API Debugger"))
                .font(.system(size: 13.5, weight: .semibold))
            if !store.request.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(verbatim: store.request.name)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Picker("", selection: Binding(
                get: { store.activeEnvironmentID },
                set: { store.setActiveEnvironment($0) })) {
                Text(String(localized: "No Environment")).tag(UUID?.none)
                ForEach(store.environments) { env in
                    Text(verbatim: env.name).tag(Optional(env.id))
                }
            }
            .labelsHidden()
            .frame(width: compact ? 128 : 160)
            .accessibilityIdentifier("apiDebug.environment")
            Button {
                showEnvironmentSheet = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help(String(localized: "Manage Environments"))
            .accessibilityLabel(String(localized: "Manage Environments"))
            .accessibilityIdentifier("apiDebug.environment.manage")
            Button {
                showSaveSheet = true
            } label: {
                Label(String(localized: "Save"), systemImage: "square.and.arrow.down")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(String(localized: "Save request to collection"))
            .accessibilityIdentifier("apiDebug.save")
            Button {
                showCurlSheet = true
            } label: {
                Label(String(localized: "Import cURL"), systemImage: "square.and.arrow.down.on.square")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(String(localized: "Import a cURL command"))
            .accessibilityIdentifier("apiDebug.importCurl")
            Button {
                copyCurl()
            } label: {
                Label(String(localized: "Copy cURL"), systemImage: "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(String(localized: "Copy current request as cURL"))
            .accessibilityIdentifier("apiDebug.copyCurl")
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { aiManual = !aiVisible }
            } label: {
                Label(String(localized: "AI"), systemImage: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(aiVisible ? appAccent.opacity(0.18) : Color.clear))
                    .foregroundStyle(aiVisible ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(.plain)
            .help(String(localized: "Toggle AI assistant"))
            .accessibilityIdentifier("apiDebug.ai.toggle")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func copyCurl() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(APIDebugCore.buildCurl(store.request), forType: .string)
    }
}
