import AppKit
import SwiftUI

/// API Debugger — full-screen local API workbench (HTTP / SSE / WebSocket)
/// with multi-tab drafts, collections/history, environments, response
/// inspection, code snippets and AI assistance.
struct APIDebugView: View {
    @ObservedObject private var store = APIDebugStore.shared
    @Environment(\.appAccent) private var appAccent: Color
    /// nil = follow window width (visible on wide windows, collapsed on compact).
    @State private var aiManual: Bool?
    @State private var showEnvironmentQuick = false
    @State private var showEnvironmentSheet = false
    @State private var showCurlSheet = false
    @State private var showSaveSheet = false
    @State private var showCodeSheet = false
    @State private var showPalette = false

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 980
            let aiVisible = aiManual ?? !compact
            ZStack {
                VStack(spacing: 0) {
                    topBar(compact: compact, aiVisible: aiVisible)
                    Divider().opacity(0.5)
                    APIDebugSplitView(
                        store: store,
                        showAI: aiVisible,
                        onNew: { store.newRequest() },
                        onImportCurl: { showCurlSheet = true },
                        onManageEnvironments: { scheduleEnvironmentSheet() })
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if showPalette {
                    Color.black.opacity(0.32)
                        .ignoresSafeArea()
                        .onTapGesture { showPalette = false }
                    APIDebugPaletteView(
                        store: store,
                        onClose: { showPalette = false },
                        onSaveRequest: { openAfterPalette { showSaveSheet = true } },
                        onImportCurl: { openAfterPalette { showCurlSheet = true } },
                        onOpenCode: { openAfterPalette { showCodeSheet = true } },
                        onManageEnvironments: { openAfterPalette { scheduleEnvironmentSheet() } },
                        onToggleAI: {
                            showPalette = false
                            withAnimation(.easeInOut(duration: 0.15)) { aiManual = !aiVisible }
                        })
                        .padding(.top, min(92, max(42, geo.size.height * 0.11)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .transition(.opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
                }
            }
            .animation(.easeOut(duration: 0.12), value: showPalette)
        }
        .background(APIDebugDesign.panelBackground)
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
        .sheet(isPresented: $showCodeSheet) {
            APIDebugCodeSheet(store: store)
        }
        .accessibilityIdentifier("apiDebug.root")
    }

    // MARK: - Top bar

    private func topBar(compact: Bool, aiVisible: Bool) -> some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(appAccent.opacity(0.15))
                Image(systemName: "network")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(appAccent)
            }
            .frame(width: 26, height: 26)

            Text(String(localized: "API Debugger"))
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)

            if let title = activeTitle {
                Text(verbatim: "/")
                    .font(.system(size: 12))
                    .foregroundStyle(.quaternary)
                Text(verbatim: title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            saveStatePill
            Spacer(minLength: 8)

            topBarButton(action: { showPalette = true }, help: String(localized: "Quick Open")) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                if !compact {
                    Text(String(localized: "Quick Open"))
                        .font(.system(size: 11, weight: .medium))
                }
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            .accessibilityIdentifier("apiDebug.palette.open")

            environmentButton(compact: compact)

            topBarButton(action: { showSaveSheet = true },
                         help: String(localized: "Save request to collection")) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 11, weight: .medium))
                if !compact {
                    Text(String(localized: "Save"))
                        .font(.system(size: 11, weight: .medium))
                }
            }
            .accessibilityIdentifier("apiDebug.save")

            topBarButton(action: { showCodeSheet = true },
                         help: String(localized: "Generate code snippet")) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                if !compact {
                    Text(String(localized: "Snippets"))
                        .font(.system(size: 11, weight: .medium))
                }
            }
            .accessibilityIdentifier("apiDebug.code")

            Button {
                withAnimation(.easeInOut(duration: 0.15)) { aiManual = !aiVisible }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10.5, weight: .semibold))
                    if !compact {
                        Text(String(localized: "AI Assistant"))
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .foregroundStyle(aiVisible ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(aiVisible ? appAccent.opacity(0.14) : APIDebugDesign.subtleFill)
                )
            }
            .buttonStyle(.plain)
            .help(String(localized: "Toggle AI assistant"))
            .accessibilityIdentifier("apiDebug.ai.toggle")

            moreMenu
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(APIDebugDesign.surfaceBackground)
    }

    private var activeTitle: String? {
        let name = store.request.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    @ViewBuilder
    private var saveStatePill: some View {
        if store.selectedSavedID != nil {
            let dirty = store.isDirty(store.activeTabID)
            HStack(spacing: 4) {
                Circle()
                    .fill(dirty ? Color.orange : Color.green)
                    .frame(width: 5, height: 5)
                Text(dirty ? String(localized: "Unsaved") : String(localized: "Saved"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("apiDebug.saveState")
        }
    }

    private func environmentButton(compact: Bool) -> some View {
        let env = store.activeEnvironment
        let count = env?.variables.count ?? 0
        return Button {
            showEnvironmentQuick.toggle()
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(env == nil ? Color.secondary.opacity(0.5) : Color.green)
                    .frame(width: 6, height: 6)
                Text(verbatim: env?.name ?? String(localized: "No Environment"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                if !compact, env != nil {
                    Text(String(format: String(localized: "%lld variables"), count))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 7)
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(APIDebugDesign.border)
                                .frame(width: 0.5, height: 11)
                                .offset(x: 2)
                        }
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(APIDebugDesign.subtleFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .help(String(localized: "Manage Environments"))
        .accessibilityIdentifier("apiDebug.environment")
        .popover(isPresented: $showEnvironmentQuick, arrowEdge: .bottom) {
            APIDebugEnvironmentQuickView(store: store) {
                showEnvironmentQuick = false
                scheduleEnvironmentSheet()
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            Button {
                copyCURL()
            } label: {
                Label(String(localized: "Copy cURL"), systemImage: "doc.on.doc")
            }
            Button {
                showCurlSheet = true
            } label: {
                Label(String(localized: "Import cURL"), systemImage: "square.and.arrow.down.on.square")
            }
            Divider()
            Button {
                scheduleEnvironmentSheet()
            } label: {
                Label(String(localized: "Manage Environments"), systemImage: "slider.horizontal.3")
            }
            if !store.history.isEmpty {
                Divider()
                Button(role: .destructive) {
                    store.clearHistory()
                } label: {
                    Label(String(localized: "Clear History"), systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(APIDebugDesign.subtleFill)
                )
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(String(localized: "More"))
        .accessibilityIdentifier("apiDebug.more")
    }

    private func copyCURL() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(APIDebugCore.buildCurl(store.request), forType: .string)
    }

    private func openAfterPalette(_ action: @escaping () -> Void) {
        showPalette = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            action()
        }
    }

    private func scheduleEnvironmentSheet() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            showEnvironmentSheet = true
        }
    }

    private func topBarButton<Label: View>(action: @escaping () -> Void,
                                          help: String,
                                          @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                label()
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(APIDebugDesign.subtleFill)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
