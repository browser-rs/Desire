import AppKit
import SwiftUI

/// 工程内 / 全局自定义调色 Look 管理 Sheet（v0.9.47 V-19，v0.9.50 V-22 全局库）。
struct ColorLookSheet: View {
    @ObservedObject var store: VideoEditorStore
    @ObservedObject private var library = VideoLookLibraryStore.shared
    let clipID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var scope = "project"
    @State private var name = ""
    @State private var renamingID: UUID?
    @State private var errorText: String?
    @State private var packRequest: ColorLookPackRequest?
    @State private var lookPackRequest: VideoLookLibraryPackRequest?
    @State private var packMessage: String?

    private var projectLooks: [TimelineCore.ColorLook] { store.project.colorLooks ?? [] }
    private var visibleLooks: [TimelineCore.ColorLook] {
        scope == "global" ? library.looks : projectLooks
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "camera.filters",
            title: String(localized: "Color Looks"),
            subtitle: scope == "global"
                ? String(localized: "Stored on this Mac and reusable across projects.")
                : String(localized: "Saved in this project and carried with the .dtl project."),
            width: 600,
            height: 580,
            actions: {
                if scope == "project" {
                    Button(String(localized: "Export Pack…")) { exportPack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(projectLooks.isEmpty)
                        .accessibilityIdentifier("video.colorlook.pack.export")
                    Button(String(localized: "Import Pack…")) { choosePack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("video.colorlook.pack.import")
                } else {
                    Button(String(localized: "Export Library Pack…")) { exportLibraryPack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(library.looks.isEmpty)
                        .accessibilityIdentifier("video.colorlook.global.pack.export")
                    Button(String(localized: "Import Library Pack…")) { chooseLibraryPack() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("video.colorlook.global.pack.import")
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("", selection: $scope) {
                        Text(String(localized: "Project")).tag("project")
                        Text(String(localized: "Global")).tag("global")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityIdentifier("video.colorlook.scope")
                    .onChange(of: scope) { _, _ in
                        renamingID = nil
                        name = ""
                        errorText = nil
                        packMessage = nil
                    }
                    if visibleLooks.isEmpty {
                        DesireSheetEmptyState(
                            symbol: "camera.filters",
                            title: scope == "global"
                                ? String(localized: "No global Looks")
                                : String(localized: "No saved Looks"),
                            message: scope == "global"
                                ? String(localized: "Save the current clip grade to reuse it in any project.")
                                : String(localized: "Name the current clip grade below to save a reusable Look."))
                    } else {
                        ScrollView {
                            DesireSectionCard {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(visibleLooks) { look in
                                        HStack(spacing: 8) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(look.name).font(.system(size: 12, weight: .medium))
                                                Text(lutSubtitle(look))
                                                    .font(.system(size: 10, design: .monospaced))
                                                    .foregroundStyle(scope == "global" && library.lutStatus(for: look) != "ok"
                                                                     && library.lutStatus(for: look) != "none"
                                                                     ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            let targetCount = store.effectiveSelection.count
                                            Button(targetCount > 1
                                                   ? String(format: String(localized: "Apply to %lld Clips"), Int64(targetCount))
                                                   : String(localized: "Apply")) {
                                                applyLook(look.id)
                                            }
                                            .accessibilityIdentifier("video.colorlook.apply.\(look.id.uuidString)")
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                            if scope == "global" {
                                                Button(String(localized: "Add to Project")) {
                                                    addToProject(look.id)
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.small)
                                                .accessibilityIdentifier("video.colorlook.global.copy.\(look.id.uuidString)")
                                            }
                                            Button(String(localized: "Rename")) {
                                                renamingID = look.id
                                                name = look.name
                                                errorText = nil
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                            Button(role: .destructive) {
                                                deleteLook(look.id)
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
                        .frame(maxHeight: 280)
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
                                 ? (scope == "global"
                                    ? String(localized: "Save current clip grade to Global Library")
                                    : String(localized: "Save current clip grade as a Look"))
                                 : (scope == "global"
                                    ? String(localized: "Rename Global Look")
                                    : String(localized: "Rename Look")))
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
                                Button(renamingID == nil
                                       ? (scope == "global" ? String(localized: "Save Global")
                                           : String(localized: "Save Look"))
                                       : String(localized: "Rename")) {
                                    saveOrRename()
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
        .sheet(item: $lookPackRequest) { request in
            VideoLookLibraryPackSheet(packURL: request.url)
        }
    }

    private func exportLibraryPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Export")
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        switch VideoLookLibraryPackService.export(toParent: parent) {
        case .success(let receipt):
            packMessage = String(format: String(localized: "Exported %lld Look(s)."), Int64(receipt.lookCount))
            errorText = nil
        case .failure(let failure):
            errorText = failure.code
        }
    }

    private func chooseLibraryPack() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        lookPackRequest = VideoLookLibraryPackRequest(url: url)
    }

    private func lutSubtitle(_ look: TimelineCore.ColorLook) -> String {
        if scope == "global" {
            switch library.lutStatus(for: look) {
            case "missing": return String(localized: "LUT missing") + " · " + String(localized: "apply blocked")
            case "invalid": return String(localized: "LUT invalid · apply blocked")
            case "ok": return (look.grade.lutPath as NSString).lastPathComponent
            default: return look.grade.preset.rawValue
            }
        }
        return look.grade.lutPath.isEmpty
            ? look.grade.preset.rawValue
            : (look.grade.lutPath as NSString).lastPathComponent
    }

    private func applyLook(_ id: UUID) {
        errorText = nil
        if scope == "global" {
            switch library.apply(id: id, to: store) {
            case .success(let outcome):
                packMessage = outcome.changed > 0
                    ? String(format: String(localized: "Applied to %lld clip(s) · %lld unchanged · %lld skipped"),
                             Int64(outcome.changed), Int64(outcome.unchangedIDs.count),
                             Int64(outcome.skippedNonVisualIDs.count))
                    : String(localized: "Selected clips already use this Look.")
            case .failure(let failure):
                errorText = failure.message
            }
            return
        }
        switch store.applyColorLookBatch(id) {
        case .success(let outcome):
            packMessage = outcome.changed > 0
                ? String(format: String(localized: "Applied to %lld clip(s) · %lld unchanged · %lld skipped"),
                         Int64(outcome.changed), Int64(outcome.unchangedIDs.count),
                         Int64(outcome.skippedNonVisualIDs.count))
                : String(localized: "Selected clips already use this Look.")
        case .failure(let failure):
            errorText = failure.code
        }
    }

    private func addToProject(_ id: UUID) {
        switch library.copyToProject(id: id, into: store) {
        case .success(let look):
            errorText = nil
            packMessage = String(format: String(localized: "Added “%@” to this project."), look.name)
        case .failure(let failure):
            errorText = failure.message
        }
    }

    private func deleteLook(_ id: UUID) {
        if scope == "global" {
            switch library.remove(id: id) {
            case .success:
                errorText = nil
                if renamingID == id { renamingID = nil; name = "" }
            case .failure(let failure):
                errorText = failure.message
            }
            return
        }
        if let error = store.removeColorLook(id) {
            errorText = error.rawValue
        } else if renamingID == id {
            renamingID = nil
            name = ""
        }
    }

    private func saveOrRename() {
        if let id = renamingID {
            if scope == "global" {
                switch library.rename(id: id, newName: name) {
                case .success:
                    renamingID = nil
                    name = ""
                    errorText = nil
                case .failure(let failure):
                    errorText = failure.message
                }
            } else if let error = store.renameColorLook(id, newName: name) {
                errorText = error.rawValue
            } else {
                renamingID = nil
                name = ""
                errorText = nil
            }
            return
        }
        if scope == "global" {
            let grade = TimelineCore.clip(store.project, withID: clipID)?.1.colorGrade ?? TimelineCore.ColorGrade()
            switch library.save(name: name, grade: grade) {
            case .success:
                name = ""
                errorText = nil
                packMessage = nil
            case .failure(let failure):
                errorText = failure.message
            }
            return
        }
        switch store.saveColorLook(name: name, from: clipID) {
        case .failure(let error): errorText = error.rawValue
        case .success:
            name = ""
            errorText = nil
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
