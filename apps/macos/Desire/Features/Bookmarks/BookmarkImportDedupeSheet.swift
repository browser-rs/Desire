import SwiftUI

/// 书签导入去重向导：把解析结果与现有书签库对照后**先给用户看**再落库。
/// 两个出口——「跳过重复导入」只保留全新条目（默认）／「全部导入」连着
/// 重复条目一起保留；重复清单只读展示（标题 + URL，超出截断说明）。
struct BookmarkImportDedupeSheet: View {
    let sourceName: String
    let plan: BookmarkImportDedupe.Plan
    let onCancel: () -> Void
    /// keepDuplicates: true = 全部导入（不跳过）；false = 只导入全新条目。
    let onCommit: (_ keepDuplicates: Bool) -> Void

    private let maxRows = 60

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down",
            title: String(localized: "Import Bookmarks"),
            subtitle: sourceName,
            width: 540,
            height: 600,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledContent(String(localized: "Bookmarks in file"), value: "\(plan.total)")
                            LabeledContent(String(localized: "New bookmarks"), value: "\(plan.fresh)")
                            if !plan.existingDuplicates.isEmpty {
                                LabeledContent(String(localized: "Already in your library"),
                                               value: "\(plan.existingDuplicates.count)")
                            }
                            if !plan.innerDuplicates.isEmpty {
                                LabeledContent(String(localized: "Duplicates within the file"),
                                               value: "\(plan.innerDuplicates.count)")
                            }
                        }
                        .font(.system(size: 12))
                    }
                    if plan.hasDuplicates {
                        Text(String(localized: "Duplicate entries are skipped by default. \"Import All\" keeps both copies."))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(Array(duplicateRows.prefix(maxRows).enumerated()), id: \.offset) { _, row in
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(row.title.isEmpty ? row.url : row.title)
                                                .font(.system(size: 11.5, weight: .medium))
                                                .lineLimit(1)
                                            Text(row.kind.isExisting
                                                 ? String(localized: "in library")
                                                 : String(localized: "in file"))
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(.secondary)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(Color.primary.opacity(0.055)))
                                        }
                                        Text(row.url)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }
                                if duplicateRows.count > maxRows {
                                    Text(String(localized: "…and more") + " (\(duplicateRows.count - maxRows))")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { onCancel() }
                        .keyboardShortcut(.cancelAction)
                    if plan.hasDuplicates {
                        Button(String(localized: "Import All")) { onCommit(true) }
                            .buttonStyle(.bordered)
                    }
                    Button(plan.hasDuplicates
                           ? String(localized: "Import New Only") + " · \(plan.fresh)"
                           : String(localized: "Import")) {
                        onCommit(false)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            })
    }

    private var duplicateRows: [BookmarkImportDedupe.Row] {
        plan.existingDuplicates + plan.innerDuplicates
    }
}
