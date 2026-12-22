import AppKit
import SwiftUI

/// 工程内自定义调色 Look 管理 Sheet（v0.9.47 V-19）。
struct ColorLookSheet: View {
    @ObservedObject var store: VideoEditorStore
    let clipID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var renamingID: UUID?
    @State private var errorText: String?
    @State private var packRequest: ColorLookPackRequest?
    @State private var packMessage: String?

    private var looks: [TimelineCore.ColorLook] { store.project.colorLooks ?? [] }

    var body: some View {
        DesireSheetScaffold(
            icon: "camera.filters",
            title: String(localized: "Color Looks"),
            subtitle: String(localized: "Saved in this project and carried with the .dtl project."),
            width: 480,
            height: 500,
            actions: {
                Button(String(localized: "Export Pack…")) { exportPack() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(looks.isEmpty)
                    .accessibilityIdentifier("video.colorlook.pack.export")
                Button(String(localized: "Import Pack…")) { choosePack() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("video.colorlook.pack.import")
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if looks.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "camera.filters",
                            title: String(localized: "No saved Looks"),
                            message: String(localized: "Name the current clip grade below to save a reusable Look."))
                    } else {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(looks) { look in
                                    HStack(spacing: 8) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(look.name).font(.system(size: 12, weight: .medium))
                                            Text(look.grade.lutPath.isEmpty
                                                 ? look.grade.preset.rawValue
                                                 : (look.grade.lutPath as NSString).lastPathComponent)
                                                .font(.system(size: 10, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        let targetCount = store.effectiveSelection.count
                                        Button(targetCount > 1
                                               ? String(format: String(localized: "Apply to %lld Clips"), Int64(targetCount))
                                               : String(localized: "Apply")) {
                                            switch store.applyColorLookBatch(look.id) {
                                            case .success(let outcome):
                                                errorText = nil
                                                packMessage = outcome.changed > 0
                                                    ? String(format: String(localized: "Applied to %lld clip(s) · %lld unchanged · %lld skipped"),
                                                             Int64(outcome.changed), Int64(outcome.unchangedIDs.count),
                                                             Int64(outcome.skippedNonVisualIDs.count))
                                                    : String(localized: "Selected clips already use this Look.")
                                            case .failure(let failure):
                                                errorText = failure.code
                                            }
                                        }
                                        .accessibilityIdentifier("video.colorlook.apply.\(look.id.uuidString)")
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        Button(String(localized: "Rename")) {
                                            renamingID = look.id
                                            name = look.name
                                            errorText = nil
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        Button(role: .destructive) {
                                            if let error = store.removeColorLook(look.id) {
                                                errorText = error.rawValue
                                            } else if renamingID == look.id {
                                                renamingID = nil
                                                name = ""
                                            }
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .help(String(localized: "Delete Look"))
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                    if let packMessage {
                        DesireSheetNotice(kind: .success, message: packMessage)
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(renamingID == nil
                                 ? String(localized: "Save current clip grade as a Look")
                                 : String(localized: "Rename Look"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                TextField("", text: $name,
                                          prompt: Text(String(localized: "Look name")))
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityIdentifier("video.colorlook.name")
                                if renamingID != nil {
                                    Button(String(localized: "Cancel")) {
                                        renamingID = nil
                                        name = ""
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                                Button(renamingID == nil ? String(localized: "Save Look") : String(localized: "Rename")) {
                                    if let id = renamingID {
                                        if let error = store.renameColorLook(id, newName: name) {
                                            errorText = error.rawValue
                                        } else {
                                            renamingID = nil
                                            name = ""
                                            errorText = nil
                                        }
                                    } else {
                                        switch store.saveColorLook(name: name, from: clipID) {
                                        case .failure(let error): errorText = error.rawValue
                                        case .success:
                                            name = ""
                                            errorText = nil
                                        }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                .accessibilityIdentifier("video.colorlook.save")
                            }
                        }
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Close")) { dismiss() }
                        .buttonStyle(.bordered)
                        .keyboardShortcut(.cancelAction)
                }
            })
        .accessibilityIdentifier("video.colorlook.sheet")
        .sheet(item: $packRequest) { request in
            ColorLookPackSheet(store: store, preview: request.preview) { count in
                packMessage = String(format: String(localized: "Imported %lld Look(s)."), count)
                errorText = nil
            }
        }
    }

    private func exportPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Export Here")
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        do {
            let url = try VideoColorLookPackService.export(store: store, toParent: parent)
            packMessage = String(format: String(localized: "Exported Look pack to %@"), url.path)
            errorText = nil
        } catch let error as VideoColorLookPackService.Failure {
            errorText = error.message
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func choosePack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let preview = try VideoColorLookPackService.preview(packURL: url)
            packRequest = ColorLookPackRequest(preview: preview)
            errorText = nil
        } catch let error as VideoColorLookPackService.Failure {
            errorText = error.message
        } catch {
            errorText = error.localizedDescription
        }
    }
}
