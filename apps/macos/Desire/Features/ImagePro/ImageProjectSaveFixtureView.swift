import SwiftUI

/// 离屏快照夹具（`imageprojectsave`）：固定保存结果 + 备份/恢复状态。
struct ImageProjectSaveFixtureView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "externaldrive.badge.checkmark")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Project saved"))
                        .font(.headline)
                    Text("demo.desimage")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Save: verified 7 files · 12.4 MB")
                    .font(.system(size: 10.5, design: .monospaced))
                Text("Backup: demo.desimage.bak · valid (2.1 MB)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text("Staging .demo.desimage.tmp-* removed after verification")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
            HStack(spacing: 8) {
                Text(String(localized: "Backup available and valid (.bak)"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Text(String(localized: "Restore Backup…"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(nsColor: .controlAccentColor).opacity(0.18)))
            }
            Text(String(localized: "A failed save leaves the old project untouched; recovery requires explicit confirmation and keeps a .corrupt-* copy of a damaged target."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.projectsave.fixture")
    }
}
