import SwiftUI

/// 技能版本历史（v0.9.25 ②-1）：左侧快照列表（最新在前），右侧与当前文件的
/// 行级 diff（删除红/新增绿），支持恢复旧版（恢复前自动备份当前）。
struct SkillHistorySheet: View {
    let skillName: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @ObservedObject private var history = SkillHistoryStore.shared
    @State private var versions: [SkillHistoryStore.Version] = []
    @State private var currentID: String?
    @State private var selectedID: String?
    @State private var diffOutcome: SkillHistoryStore.DiffOutcome?
    @State private var note: String?
    @State private var confirmRestore = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if versions.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text(String(localized: "No saved versions yet"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Each save, import, update, patch or restore keeps a snapshot here (latest 10)."))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HSplitView {
                    versionList
                        .frame(minWidth: 190, idealWidth: 210, maxWidth: 260)
                    diffPane
                        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            footer
        }
        .frame(width: 680, height: 540)
        .onAppear { reload() }
        .alert(String(localized: "Restore This Version"), isPresented: $confirmRestore) {
            Button(String(localized: "Restore"), role: .destructive) { restoreSelected() }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(selectedVersion?.kind == .tree
                 ? String(localized: "Replace the entire skill directory (including companion files) with this version? The current state is saved as a snapshot first.")
                 : String(localized: "Replace the current skill with this version? The current content is saved as a snapshot first."))
        }
        .accessibilityIdentifier("skill.history.sheet")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(.secondary)
            Text(String(localized: "Version History · \(skillName)"))
                .font(.system(size: 13.5, weight: .semibold))
            Spacer()
            Button(String(localized: "Done")) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var versionList: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(versions) { version in
                    Button {
                        selectedID = version.id
                        updateDiff()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(Self.format(version.savedAt))
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                if version.id == currentID {
                                    Text(String(localized: "current"))
                                        .font(.system(size: 9, weight: .semibold))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Capsule().fill(Color.green.opacity(0.15)))
                                        .foregroundStyle(.green)
                                }
                            }
                            if version.kind == .tree {
                                Text(String(localized: "\(version.fileCount) files · \(version.bytes) bytes"))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(String(localized: "\(version.bytes) bytes"))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(selectedID == version.id
                                  ? appAccent.opacity(0.12)
                                  : Color(nsColor: .controlBackgroundColor).opacity(0.5)))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("skill.history.version.\(version.id)")
                }
            }
            .padding(8)
        }
    }

    private var diffPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let selected = versions.first(where: { $0.id == selectedID }) {
                    Text(Self.format(selected.savedAt))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    if let diff = diffOutcome?.diff {
                        Text(String(localized: "+\(diff.added) -\(diff.removed)"))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        if diff.truncated {
                            Text(String(localized: "truncated"))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.orange)
                        }
                    }
                } else {
                    Text(String(localized: "Select a version"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider()
            if let outcome = diffOutcome, !outcome.files.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text(String(localized: "Files"))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(outcome.files.enumerated()), id: \.offset) { _, change in
                                HStack(spacing: 6) {
                                    Text(change.kind.rawValue)
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(change.kind == .removed ? Color.red
                                                         : (change.kind == .added ? Color.green : Color.orange))
                                        .frame(width: 54, alignment: .leading)
                                    Text(change.path)
                                        .font(.system(size: 10, design: .monospaced))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 120)
                    .accessibilityIdentifier("skill.history.files")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                Divider()
            }
            if let diff = diffOutcome?.diff {
                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(diff.lines.enumerated()), id: \.offset) { _, line in
                            diffRow(line)
                        }
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Text(String(localized: "Select a version to compare with the current skill."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(12)
            }
        }
    }

    private func diffRow(_ line: SkillHistoryCore.DiffLine) -> some View {
        let bg: Color = line.kind == .insert ? Color.green.opacity(0.14)
            : (line.kind == .delete ? Color.red.opacity(0.14) : .clear)
        let mark: String = line.kind == .insert ? "+" : (line.kind == .delete ? "-" : " ")
        return HStack(alignment: .top, spacing: 6) {
            Text(mark)
                .frame(width: 10)
            Text(line.oldLine.map(String.init) ?? "")
                .frame(width: 34, alignment: .trailing)
            Text(line.newLine.map(String.init) ?? "")
                .frame(width: 34, alignment: .trailing)
            Text(line.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 10.5, design: .monospaced))
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .background(bg)
        .textSelection(.enabled)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button(String(localized: "Restore This Version")) {
                confirmRestore = true
            }
            .disabled(selectedID == nil)
            .accessibilityIdentifier("skill.history.restore")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var selectedVersion: SkillHistoryStore.Version? {
        versions.first(where: { $0.id == selectedID })
    }

    private func reload() {
        versions = history.versions(for: skillName)
        currentID = versions.first(where: { history.isCurrent($0) })?.id
        if selectedID == nil || !versions.contains(where: { $0.id == selectedID }) {
            selectedID = versions.first?.id
        }
        updateDiff()
    }

    private func updateDiff() {
        guard let selectedID else { diffOutcome = nil; return }
        diffOutcome = history.diff(skillName: skillName, versionID: selectedID)
    }

    private func restoreSelected() {
        guard let selectedID else { return }
        switch history.restore(skillName: skillName, versionID: selectedID) {
        case .success:
            note = String(localized: "Restored — the previous content was saved as a snapshot.")
            reload()
        case .failure(let failure):
            note = String(localized: "Restore failed: \(failure.rawValue)")
        }
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    private static func format(_ date: Date) -> String { formatter.string(from: date) }
}
