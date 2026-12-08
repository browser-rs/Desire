import SwiftUI

/// 书签库重复预览/合并（v0.9.5）。只展示 `BookmarkDedupeCore.plan` 的结果；
/// 合并由 BookmarkStore 执行（标签并集 + 删除重复 + 墓碑），面板上可撤销一次。
struct BookmarkDedupeSheet: View {
    @ObservedObject var store: BookmarkStore
    @Environment(\.dismiss) private var dismiss
    @State private var crossFolder = false

    private var plan: BookmarkDedupeCore.Plan {
        BookmarkDedupeCore.plan(store.bookmarks, crossFolder: crossFolder)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.doc")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Find Duplicate Bookmarks")
                        .font(.system(size: 14, weight: .semibold))
                    Text(plan.hasDuplicates
                         ? String(localized: "\(plan.duplicateCount) duplicate(s) in \(plan.groups.count) group(s) — the first in each group is kept, tags are merged.")
                         : String(localized: "No duplicate bookmarks — nothing to merge."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(.borderless)
            }
            Toggle(String(localized: "Merge duplicates across folders"), isOn: $crossFolder)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
            Divider()
            if plan.hasDuplicates {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(plan.groups) { group in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.folderPath)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                                row(group.keep, kept: true)
                                ForEach(group.duplicates) { duplicate in
                                    row(duplicate, kept: false)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 430)
            } else {
                Spacer()
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button(String(localized: "Merge")) {
                    _ = store.applyDedupe(plan)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!plan.hasDuplicates)
            }
        }
        .padding(16)
        .frame(width: 640, height: 560)
    }

    private func row(_ entry: BookmarkDedupeCore.Entry, kept: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: kept ? "checkmark.circle.fill" : "minus.circle")
                .font(.system(size: 10))
                .foregroundStyle(kept ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title.isEmpty ? entry.url : entry.title)
                    .font(.system(size: 11.5, weight: kept ? .semibold : .regular))
                    .lineLimit(1)
                Text(entry.url)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if kept {
                Text(String(localized: "Keep"))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.green)
            } else {
                Text(String(localized: "Remove"))
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 5)
            .fill(kept ? Color.green.opacity(0.07) : Color.clear))
    }
}
