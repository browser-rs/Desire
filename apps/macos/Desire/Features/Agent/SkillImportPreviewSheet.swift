import SwiftUI

/// 技能包导入预览/确认（v0.9.37 A-08）。
/// 只读预览 → 用户确认（同名替换/告警）→ 服务原子安装（先备份旧技能）。
struct SkillImportPreviewSheet: View {
    let path: String
    var sourceURL: String? = nil
    var deleteOnClose: Bool = false
    let onInstalled: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @State private var preview: SkillPackageAuditCore.Preview?
    @State private var failure: String?
    @State private var replaceConfirmed = false
    @State private var allowWarnings = false
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "shippingbox.and.arrow.backward",
            title: String(localized: "Import Skill"),
            subtitle: (path as NSString).lastPathComponent,
            width: 640,
            height: 560,
            actions: {
                Button(String(localized: "Cancel")) { close() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let failure {
                        DesireSheetNotice(kind: .warning, message: failure)
                            .accessibilityIdentifier("skill.import.error")
                    } else if let preview {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 5) {
                                LabeledContent(String(localized: "Package"), value: "\(preview.kind) · \(preview.shape)")
                                LabeledContent(String(localized: "Proposed name"), value: preview.proposedName.isEmpty ? "—" : preview.proposedName)
                                LabeledContent(String(localized: "Files"), value: "\(preview.files.count) · \(preview.totalBytes) B")
                                if !preview.description.isEmpty {
                                    Text(preview.description)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .font(.caption)
                        }
                        if !preview.blockers.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Label(String(localized: "Blocked"), systemImage: "xmark.octagon.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.red)
                                    ForEach(Array(preview.blockers.enumerated()), id: \.offset) { _, code in
                                        Text(code)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.red)
                                    }
                                }
                            }
                            .accessibilityIdentifier("skill.import.blockers")
                        }
                        if let contract = preview.contract,
                           !contract.diagnostics.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(String(localized: "Contract diagnostics"))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    ForEach(Array(contract.diagnostics.enumerated()), id: \.offset) { _, diag in
                                        HStack(alignment: .top, spacing: 6) {
                                            Text(diag.severity.rawValue)
                                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(diag.severity == .error ? Color.red
                                                                 : (diag.severity == .warning ? Color.orange : Color.secondary))
                                                .frame(width: 52, alignment: .leading)
                                            Text(diag.message)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                            .accessibilityIdentifier("skill.import.contract")
                        }
                        if !preview.warnings.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Label(String(localized: "Warnings"), systemImage: "exclamationmark.triangle")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.orange)
                                    Text(preview.warnings.joined(separator: " · "))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .accessibilityIdentifier("skill.import.warnings")
                        }
                        if !preview.riskSummaries.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(String(localized: "Risk scan"))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.orange)
                                    ForEach(Array(preview.riskSummaries.enumerated()), id: \.offset) { _, line in
                                        Text(line)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .accessibilityIdentifier("skill.import.risks")
                        }
                        if preview.existingSameName {
                            DesireSheetNotice(
                                kind: .warning,
                                message: String(localized: "A skill with this name already exists. The current version will be backed up before replacement."))
                        } else if preview.backupAvailable {
                            DesireSheetNotice(
                                kind: .info,
                                message: String(localized: "A previous import backup exists and can be restored later."))
                        }
                        if preview.existingSameName || !preview.warnings.isEmpty {
                            DesireSectionCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 6) {
                                    if preview.existingSameName {
                                        Toggle(String(localized: "Replace existing skill (backup will be kept)"),
                                               isOn: $replaceConfirmed)
                                            .toggleStyle(.checkbox)
                                            .font(.caption)
                                            .accessibilityIdentifier("skill.import.replace")
                                    }
                                    if !preview.warnings.isEmpty {
                                        Toggle(String(localized: "Install anyway despite warnings"),
                                               isOn: $allowWarnings)
                                            .toggleStyle(.checkbox)
                                            .font(.caption)
                                            .accessibilityIdentifier("skill.import.allowWarnings")
                                    }
                                }
                            }
                        }
                        if let message {
                            DesireSheetNotice(kind: .warning, message: message)
                                .accessibilityIdentifier("skill.import.message")
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    if let preview, failure == nil {
                        Button(String(localized: "Install Anyway")) { install(preview) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(!preview.ok || busy
                                      || (preview.existingSameName && !replaceConfirmed)
                                      || (!preview.warnings.isEmpty && !allowWarnings))
                            .accessibilityIdentifier("skill.import.confirm")
                    }
                }
            }
        )
        .accessibilityIdentifier("skill.import.preview")
        .task { load() }
        .onDisappear {
            if deleteOnClose { try? FileManager.default.removeItem(atPath: path) }
        }
    }
    private func load() {
        switch SkillPackageImportService.previewForUI(path: path) {
        case .success(let value):
            preview = value
            failure = nil
        case .failure(let error):
            preview = nil
            failure = error.message
        }
    }

    private func install(_ preview: SkillPackageAuditCore.Preview) {
        guard !busy else { return }
        busy = true
        let result = SkillPackageImportService.installPayload(
            path: path, confirmReplace: replaceConfirmed,
            allowWarnings: allowWarnings)
        busy = false
        if result["ok"] as? Bool == true, let name = result["name"] as? String {
            if let sourceURL {
                let skill = SkillStore.shared.skills.first(where: { $0.name == name })
                SkillStore.shared.stampSource(
                    name: name, sourceURL: sourceURL,
                    contentHash: skill.flatMap { SkillStore.currentHash(for: $0) })
            }
            onInstalled(name)
            if deleteOnClose { try? FileManager.default.removeItem(atPath: path) }
            dismiss()
        } else {
            let code = result["code"] as? String
            let msg = result["message"] as? String
            message = [code, msg].compactMap { $0 }.joined(separator: ": ")
            if code == "skill-exists" || code == "warnings-require-confirmation" {
                load()
            }
        }
    }

    private func close() {
        if deleteOnClose { try? FileManager.default.removeItem(atPath: path) }
        dismiss()
    }
}

/// 离屏快照夹具（`skillimportpreview`）：固定预览（合法/告警/同名替换）。
struct SkillImportPreviewFixtureView: View {
    let preview: SkillPackageAuditCore.Preview

    init() {
        let text = """
        ---
        name: weekly-report
        description: 整理本周运营周报
        ---
        给 {{target}} 的 {{week}} 周报，请先读取最近发布记录并核对数据窗口。
        """
        let input = SkillPackageAuditCore.Input(
            kind: "skill",
            entries: [
                .init(path: "weekly-report/SKILL.md", bytes: 180, isDirectory: false, isLink: false),
                .init(path: "weekly-report/references/notes.md", bytes: 96, isDirectory: false, isLink: false),
            ],
            text: text,
            existingNames: ["weekly-report"],
            knownTools: ["readURL", "promotionReport"])
        preview = SkillPackageAuditCore.inspect(input)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "shippingbox.and.arrow.backward")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Import Skill"))
                        .font(.headline)
                    Text("weekly-report.skill · zip · 12 files?")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            HStack(spacing: 12) {
                Text(String(localized: "Package")).font(.caption)
                Text("skill · directory-skill").font(.caption).foregroundStyle(.secondary)
                Text(String(localized: "Proposed name")).font(.caption)
                Text(preview.proposedName).font(.caption).foregroundStyle(.secondary)
                Text(String(localized: "Files")).font(.caption)
                Text("\(preview.files.count) · \(preview.totalBytes) B").font(.caption).foregroundStyle(.secondary)
            }
            if !preview.warnings.isEmpty {
                Label(String(localized: "Warnings"), systemImage: "exclamationmark.triangle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                Text(preview.warnings.joined(separator: " · "))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            if preview.existingSameName {
                Text(String(localized: "A skill with this name already exists. The current version will be backed up before replacement."))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Text(String(localized: "Replace existing skill (backup will be kept)"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(String(localized: "Install Anyway"))
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color(nsColor: .controlAccentColor).opacity(0.18)))
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("skill.import.fixture")
    }
}
