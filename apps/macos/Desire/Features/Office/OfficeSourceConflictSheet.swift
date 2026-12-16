import SwiftUI

/// 办公源文件冲突 Sheet（v0.9.32 O-03）：外部修改导致保存被拒时展示，
/// 只提供重载/另存/取消，不提供静默覆盖。
struct OfficeSourceConflictSheet: View {
    let fileName: String
    let opened: OfficeSourceVersionCore.Stamp
    let current: OfficeSourceVersionCore.Stamp?
    let onReload: () -> Void
    let onSaveCopy: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(String(localized: "This file changed outside Desire"))
                    .font(.system(size: 14, weight: .semibold))
                    .accessibilityIdentifier("office.conflict.title")
            }
            Text(String(localized: "Nothing was written to the file or its .bak. Local edits in this window are kept until you choose."))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Text(fileName)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                row(String(localized: "Opened"), opened)
                if let current {
                    row(String(localized: "Now"), current)
                } else {
                    Text(String(localized: "The file is no longer readable."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
            HStack(spacing: 8) {
                Spacer()
                Button(String(localized: "Cancel")) { onCancel() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("office.conflict.cancel")
                Button(String(localized: "Save Copy…")) { onSaveCopy() }
                    .accessibilityIdentifier("office.conflict.save-copy")
                Button(String(localized: "Reload from Disk")) { onReload() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("office.conflict.reload")
            }
        }
        .padding(16)
        .frame(width: 440)
        .accessibilityElement(children: .contain)
    }

    private func row(_ label: String, _ stamp: OfficeSourceVersionCore.Stamp) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(ByteCountFormatter.string(fromByteCount: stamp.size, countStyle: .file))
                    .font(.system(size: 10.5))
                Text(String(stamp.sha256.prefix(12)))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
