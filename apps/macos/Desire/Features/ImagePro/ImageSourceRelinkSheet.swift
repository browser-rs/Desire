import AppKit
import SwiftUI

/// ImagePro 链接源批量重链 Sheet（v0.9.41 I-12）。
struct ImageSourceRelinkSheet: View {
    let session: ImageEditorSession
    @State private var folderPath = ""
    @State private var plan: ImageSourceRelinkCore.Plan?
    @State private var selected: Set<UUID> = []
    @State private var acceptChanged = false
    @State private var busy = false
    @State private var error: String?
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ImageSourceRelinkContent(
            folderPath: folderPath,
            plan: plan,
            selected: selected,
            acceptChanged: acceptChanged,
            busy: busy,
            error: error,
            message: message,
            onChooseFolder: chooseFolder,
            onScan: scan,
            onApply: apply,
            onToggle: toggle,
            onAcceptChanged: { value in
                acceptChanged = value
                if let plan, !value {
                    selected = selected.filter { id in
                        plan.rows.first(where: { $0.layerID == id })?.state == .matched
                    }
                }
            },
            onClose: { dismiss() })
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            folderPath = url.path
        }
    }

    private func scan() {
        guard !busy else { return }
        busy = true
        error = nil
        message = nil
        switch ImageSourceRelinkService.preview(folder: folderPath, session: session) {
        case .success(let result):
            plan = result
            selected = Set(result.rows.filter { $0.state == .matched }.map(\.layerID))
            if result.rows.isEmpty { message = String(localized: "No linked sources need attention.") }
        case .failure(let failure):
            plan = nil
            selected = []
            error = Self.message(for: failure)
        }
        busy = false
    }

    private func toggle(_ layerID: UUID) {
        guard let plan, let row = plan.rows.first(where: { $0.layerID == layerID }) else { return }
        guard row.state == .matched || (row.state == .changed && acceptChanged) else { return }
        if selected.contains(layerID) { selected.remove(layerID) } else { selected.insert(layerID) }
    }

    private func apply() {
        guard let plan, !busy else { return }
        let mappings: [(layerID: UUID, path: String)] = plan.rows.compactMap { row in
            guard selected.contains(row.layerID),
                  let candidate = row.candidates.first else { return nil }
            return (row.layerID, candidate.path)
        }
        guard !mappings.isEmpty else {
            error = String(localized: "Select at least one matched linked source.")
            return
        }
        busy = true
        error = nil
        message = nil
        switch ImageSourceRelinkService.apply(
            planID: plan.id, mappings: mappings, acceptChanged: acceptChanged, session: session) {
        case .success(let outcome):
            message = String(format: String(localized: "Relinked %lld source(s)."),
                             Int64(outcome.applied))
            self.plan = nil
            selected = []
        case .failure(let failure):
            error = Self.message(for: failure)
        }
        busy = false
    }

    static func message(for error: ImageSourceRelinkService.ServiceError) -> String {
        switch error {
        case .invalidInput: return String(localized: "Choose a folder and at least one valid source.")
        case .editorNotOpen: return String(localized: "No image editor is open.")
        case .folderNotFound: return String(localized: "The selected folder was not found.")
        case .notDirectory: return String(localized: "The selected path is not a folder.")
        case .planNotFound: return String(localized: "The relink preview expired. Scan again.")
        case .planExpired: return String(localized: "The relink preview expired. Scan again.")
        case .layerNotFound: return String(localized: "A layer is missing from the current document.")
        case .unsupportedLayer: return String(localized: "Text/shape layers are not eligible for batch relink.")
        case .candidateNotInPlan: return String(localized: "The selected file is not a valid candidate from the scan.")
        case .fileUnreadable: return String(localized: "The selected source file is unreadable or changed.")
        case .dimensionMismatch: return String(localized: "Image dimensions do not match the linked source.")
        case .changedNotAccepted: return String(localized: "Content differs. Enable accepting changed sources first.")
        case .candidateChanged: return String(localized: "A candidate changed after the scan. Scan again.")
        case .applyFailed: return String(localized: "Could not apply linked source relinks.")
        }
    }
}

private struct ImageSourceRelinkContent: View {
    let folderPath: String
    let plan: ImageSourceRelinkCore.Plan?
    let selected: Set<UUID>
    let acceptChanged: Bool
    let busy: Bool
    let error: String?
    let message: String?
    let onChooseFolder: () -> Void
    let onScan: () -> Void
    let onApply: () -> Void
    let onToggle: (UUID) -> Void
    let onAcceptChanged: (Bool) -> Void
    let onClose: () -> Void

    var body: some View {
        DesireSheetScaffold(
            icon: "link.badge.plus",
            title: String(localized: "Relink Linked Sources"),
            subtitle: String(localized: "Match linked smart-object sources in one folder by name, dimensions and hash. Media files are never modified."),
            width: 720,
            height: 560,
            actions: {
                Button(String(localized: "Close"), action: onClose)
                    .buttonStyle(.bordered).controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                TextField(String(localized: "Candidate folder"), text: .constant(folderPath))
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityIdentifier("image.sourceRelink.folder")
                                Button(String(localized: "Choose…"), action: onChooseFolder)
                                    .buttonStyle(.bordered).controlSize(.small)
                                    .accessibilityIdentifier("image.sourceRelink.chooseFolder")
                                Button(String(localized: "Scan"), action: onScan)
                                    .buttonStyle(.bordered).controlSize(.small).disabled(busy)
                                    .accessibilityIdentifier("image.sourceRelink.scan")
                            }
                            Toggle(String(localized: "Accept changed sources (same name and dimensions, different content)"),
                                   isOn: Binding(get: { acceptChanged }, set: onAcceptChanged))
                                .font(.caption)
                                .accessibilityIdentifier("image.sourceRelink.acceptChanged")
                        }
                    }
                    if let plan {
                        Text(String(format: String(localized: "%lld linked source(s) need attention"),
                                    Int64(plan.rows.count)))
                            .font(.caption).foregroundStyle(.secondary)
                        if plan.truncated {
                            DesireSheetNotice(
                                kind: .warning,
                                message: String(localized: "Results are truncated to 200 rows."))
                        }
                        if plan.rows.isEmpty {
                            DesireSheetEmptyState(
                                symbol: "link",
                                title: String(localized: "No linked sources need attention."))
                        } else {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(plan.rows) { row in
                                    rowView(row)
                                }
                            }
                        }
                    } else if busy {
                        ProgressView().controlSize(.small)
                    } else {
                        DesireSheetEmptyState(
                            symbol: "link.badge.plus",
                            title: String(localized: "Choose a folder and scan to preview relinks."))
                    }
                    if let error {
                        DesireSheetNotice(kind: .error, message: error)
                            .accessibilityIdentifier("image.sourceRelink.error")
                    } else if let message {
                        DesireSheetNotice(kind: .info, message: message)
                            .accessibilityIdentifier("image.sourceRelink.message")
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Text(String(localized: "Applying relinks is one undoable document edit. Source files are read-only."))
                        .font(.caption2).foregroundStyle(.tertiary)
                    Spacer()
                    Button(String(localized: "Apply Relinks"), action: onApply)
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .disabled(busy || selected.isEmpty || plan == nil)
                        .accessibilityIdentifier("image.sourceRelink.apply")
                }
            }
        )
        .accessibilityIdentifier("image.sourceRelink.sheet")
    }
    private func rowEnabled(_ row: ImageSourceRelinkCore.Row) -> Bool {
        row.state == .matched || (row.state == .changed && acceptChanged)
    }

    private func stateColor(_ state: ImageSourceRelinkCore.MatchState) -> Color {
        switch state {
        case .matched: return .green
        case .changed: return .orange
        case .ambiguous, .invalid, .unreadable: return .red
        case .missing: return .secondary
        case .unsupportedLayer: return .secondary
        }
    }

    private func rowView(_ row: ImageSourceRelinkCore.Row) -> some View {
        let enabled = rowEnabled(row)
        return HStack(alignment: .top, spacing: 8) {
            Button {
                onToggle(row.layerID)
            } label: {
                Image(systemName: selected.contains(row.layerID) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(enabled ? Color.primary : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityIdentifier("image.sourceRelink.row.\(row.layerID.uuidString)")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(row.layerName).font(.system(size: 11.5, weight: .semibold))
                    Text(row.fileName).font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(row.currentStatus).font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                    Text(row.state.rawValue).font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(stateColor(row.state))
                }
                if let candidate = row.candidates.first {
                    Text(candidate.path)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Text("\(candidate.width)×\(candidate.height) · \(candidate.sha256.prefix(12))")
                        .font(.system(size: 9, design: .monospaced)).foregroundStyle(.tertiary)
                } else {
                    Text(row.messageCode ?? "no candidate")
                        .font(.system(size: 9.5)).foregroundStyle(.secondary)
                }
                if row.state == .ambiguous || row.state == .invalid || row.state == .unreadable || row.state == .changed {
                    if let code = row.messageCode, code != "no-candidate" {
                        Text(code).font(.system(size: 9.5)).foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }
}

/// 离屏快照夹具（`imagesourcerelink`）：固定 rows 覆盖 matched/changed/ambiguous/invalid 等。
struct ImageSourceRelinkFixtureView: View {
    private let plan: ImageSourceRelinkCore.Plan
    private let selected: Set<UUID>

    init() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ids = (1...5).map {
            UUID(uuidString: String(format: "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAA%d", $0))!
        }
        let folder = "/Volumes/Backup/Images"
        func candidate(_ name: String, _ w: Int, _ h: Int, _ sha: String, offset: Int = 0) -> ImageSourceRelinkCore.Candidate {
            .init(relativePath: name, path: folder + "/" + name, width: w, height: h,
                  sha256: sha, bytes: 1_200_000 + offset, readable: true)
        }
        let rows: [ImageSourceRelinkCore.Row] = [
            .init(layerID: ids[0], layerName: "Hero", fileName: "hero.png",
                  currentStatus: "missing", state: .matched,
                  candidates: [candidate("hero.png", 1920, 1080, String(repeating: "a", count: 64))],
                  messageCode: nil),
            .init(layerID: ids[1], layerName: "Logo", fileName: "logo.png",
                  currentStatus: "changed", state: .changed,
                  candidates: [candidate("logo.png", 512, 512, String(repeating: "b", count: 64), offset: 400)],
                  messageCode: nil),
            .init(layerID: ids[2], layerName: "Banner", fileName: "banner.png",
                  currentStatus: "missing", state: .ambiguous,
                  candidates: [candidate("banner.png", 1200, 600, String(repeating: "c", count: 64)),
                               candidate("banner-copy.png", 1200, 600, String(repeating: "d", count: 64))],
                  messageCode: "multiple-candidates"),
            .init(layerID: ids[3], layerName: "Icon", fileName: "icon.png",
                  currentStatus: "changed", state: .invalid,
                  candidates: [candidate("icon.png", 64, 64, String(repeating: "e", count: 64))],
                  messageCode: "dimension-mismatch"),
            .init(layerID: ids[4], layerName: "Poster", fileName: "poster.png",
                  currentStatus: "missing", state: .missing, candidates: [],
                  messageCode: "no-candidate"),
        ]
        plan = ImageSourceRelinkCore.Plan(
            id: UUID(uuidString: "BBBBBBBB-BBBB-4BBB-8BBB-BBBBBBBBBBBB")!,
            createdAt: now, expiresAt: now.addingTimeInterval(600), folder: folder,
            rows: rows, truncated: false)
        selected = [ids[0]]
    }

    var body: some View {
        ImageSourceRelinkContent(
            folderPath: plan.folder, plan: plan, selected: selected,
            acceptChanged: false, busy: false, error: nil, message: nil,
            onChooseFolder: {}, onScan: {}, onApply: {}, onToggle: { _ in },
            onAcceptChanged: { _ in }, onClose: {})
        .accessibilityIdentifier("image.sourceRelink.fixture")
    }
}
