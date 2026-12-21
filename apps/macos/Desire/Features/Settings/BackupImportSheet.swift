import SwiftUI

/// 备份导入确认（v0.7.28）：预览版本/日期/各域条数，可按域勾选；
/// Merge（只补缺）/ Replace（覆盖选中域）。替换走二次点击（按钮文案随模式变化）。
struct BackupImportSheet: View {
    let url: URL
    let preview: BackupService.Preview
    let onFinish: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var mode: BackupService.Mode = .merge
    @State private var selected: Set<BackupArchive.Domain>
    @State private var passphrase = ""

    init(url: URL, preview: BackupService.Preview, onFinish: @escaping (String) -> Void) {
        self.url = url
        self.preview = preview
        self.onFinish = onFinish
        _selected = State(initialValue: Set(BackupArchive.Domain.allCases.filter {
            preview.counts[$0.rawValue] != nil
        }))
    }

    private var detailLine: String {
        let date = DateFormatter.localizedString(from: preview.exportedAt,
                                                 dateStyle: .medium,
                                                 timeStyle: .short)
        return "Exported \(date) · app \(preview.appVersion) · format \(preview.version)"
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down.on.square",
            title: String(localized: "Import backup"),
            subtitle: detailLine,
            width: 460,
            height: 520,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if !preview.supported {
                        DesireSheetNotice(
                            kind: .warning,
                            message: String(localized: "This backup was written by a newer app version and cannot be imported."))
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 8) {
                            Picker(String(localized: "Mode"), selection: $mode) {
                                Text(String(localized: "Merge")).tag(BackupService.Mode.merge)
                                Text(String(localized: "Replace")).tag(BackupService.Mode.replace)
                            }
                            .pickerStyle(.segmented)
                            Text(mode == .merge
                                 ? String(localized: "Merge adds missing items and leaves current data in place (settings are untouched).")
                                 : String(localized: "Replace overwrites the selected domains with the backup."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if preview.encrypted {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                SecureField(String(localized: "Passphrase"), text: $passphrase)
                                    .textFieldStyle(.roundedBorder)
                                Text(String(localized: "Encrypted backup — all domains will be restored with the chosen mode."))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(BackupArchive.Domain.allCases, id: \.self) { domain in
                                if let count = preview.counts[domain.rawValue] {
                                    Toggle(isOn: Binding(
                                        get: { selected.contains(domain) },
                                        set: { on in
                                            if on { selected.insert(domain) } else { selected.remove(domain) }
                                        })) {
                                        HStack {
                                            Text(domain.title)
                                            Spacer()
                                            Text("\(count)")
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(0.03)))
                                }
                            }
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(mode == .replace ? String(localized: "Replace…") : String(localized: "Merge")) { apply() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(!preview.supported
                                  || (preview.encrypted ? passphrase.isEmpty : selected.isEmpty))
                }
            }
        )
    }

    private func apply() {
        do {
            let applied = try BackupService.importArchive(
                from: url, mode: mode,
                domains: preview.encrypted ? nil : selected,
                passphrase: preview.encrypted ? passphrase : nil)
            let total = applied.values.reduce(0, +)
            onFinish(String(format: String(localized: "Imported: %lld item(s)"), total))
            dismiss()
        } catch {
            onFinish(error.localizedDescription)
            dismiss()
        }
    }
}
