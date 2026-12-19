import SwiftUI

/// 离屏快照夹具（`imagetemplatelibrary`）：固定自定义模板 + 导入冲突计划，
/// 不读写用户 Store 或磁盘。
struct ImageTemplateLibraryFixtureView: View {
    private let templates: [(String, String, String)] = [
        ("Cover 1280×720", "1280×720 · 3 layers · #101820", "2026-12-19 10:20"),
        ("Story 1080×1920", "1080×1920 · 1 layer · transparent", "2026-12-18 18:05"),
        ("Quote 1080×1080", "1080×1080 · 2 layers · #223344", "2026-12-17 09:40"),
    ]
    private let preview: [(String, String, String, String)] = [
        ("+", "Quote Card 1080×1080", "New", ""),
        ("~", "Cover 1280×720", "Rename", "Cover 1280×720 (2)"),
        ("=", "Story 1080×1920", "Replace?", "duplicate-name"),
        ("-", "Poster 1200×628", "Skip", "max-templates"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Templates"))
                        .font(.headline)
                    Text(verbatim: "8 \(String(localized: "Built-in")) · 3 \(String(localized: "Custom")) / 50")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(templates.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: row.0)
                                .font(.system(size: 12, weight: .semibold))
                            Text(verbatim: row.1)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(verbatim: row.2)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                        Text(String(localized: "Apply"))
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6)
                                .fill(Color(nsColor: .controlBackgroundColor)))
                        Text(String(localized: "Delete"))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
                }
            }
            HStack(spacing: 8) {
                Text(verbatim: "Name")
                    .font(.caption)
                Text(verbatim: "Cover 1280×720")
                    .font(.system(size: 11, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .textBackgroundColor)))
                Text(String(localized: "Save Current as Template…"))
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(nsColor: .controlAccentColor).opacity(0.2)))
                Spacer()
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "brand-pack.templates.json · 4 templates")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                ForEach(Array(preview.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 6) {
                        Text(verbatim: row.0)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(row.0 == "=" ? Color.red : Color.primary)
                            .frame(width: 14)
                        Text(verbatim: row.1)
                            .font(.system(size: 10.5))
                        Text(verbatim: row.2)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !row.3.isEmpty {
                            Text(verbatim: row.3)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(row.0 == "~" ? Color.orange : Color.secondary)
                        }
                    }
                }
                HStack(spacing: 8) {
                    Toggle(String(localized: "Replace existing templates"), isOn: .constant(true))
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                    Spacer()
                    Text(String(localized: "Apply Import"))
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color(nsColor: .controlAccentColor).opacity(0.2)))
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
            Text(verbatim: "Imported: 1 added · 1 renamed · 1 replaced · 1 skipped")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("image.templateLibrary.fixture")
    }
}
