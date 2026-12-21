import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 指标导入（v0.8.3）：平台报表 CSV/TSV → 帖子指标快照。
/// 仅在无 DPP 适配/无采集端点时兜底；按 URL/标题匹配，同日快照覆盖不堆叠。
struct PromotionMetricsImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAccent) private var appAccent
    @ObservedObject private var store = PromotionStore.shared

    private struct Match: Identifiable {
        let id = UUID()
        let row: PromotionMetricsImport.Row
        let post: PromotionPost?
    }

    /// 直通路径（v0.8.12 融合 15）：从"已打开的表格标签"导入时由调用方传入，
    /// onAppear 直接加载，跳过文件选择器。
    var initialFileURL: URL? = nil
    @State private var fileName = ""
    @State private var result: PromotionMetricsImport.ParseResult?
    @State private var matches: [Match] = []
    @State private var message: String?
    @State private var error: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "square.and.arrow.down",
            title: String(localized: "Import Metrics"),
            subtitle: String(localized: "CSV/TSV export from a platform dashboard. Matched by URL first, then exact title; same-day rows replace only when source and window match, otherwise a new snapshot is appended."),
            width: 660,
            height: 560,
            actions: {
                Button(String(localized: "Choose File…")) { chooseFile() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if !fileName.isEmpty {
                        Text(fileName)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    if let error {
                        DesireSheetNotice(kind: .warning, message: error)
                    }
                    if let result {
                        DesireSectionCard(padding: 10) {
                            HStack(spacing: 10) {
                                Text(String(localized: "\(result.rows.count) rows"))
                                Text(String(localized: "delimiter: \(result.delimiter)"))
                                Text(String(localized: "\(matchedCount) matched"))
                                    .foregroundStyle(matchedCount > 0 ? Color.secondary : Color.orange)
                                if result.skippedRows > 0 {
                                    Text(String(localized: "\(result.skippedRows) skipped"))
                                        .foregroundStyle(.orange)
                                }
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        }
                        if !result.errors.isEmpty {
                            DesireSheetNotice(kind: .warning,
                                              message: result.errors.joined(separator: "\n"))
                        }
                        DesireSectionCard(padding: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                headerRow
                                ForEach(matches.prefix(30)) { match in
                                    rowView(match)
                                }
                            }
                        }
                        if let message {
                            DesireSheetNotice(kind: .success, message: message)
                        }
                    } else {
                        Text(String(localized: "No file selected."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Close")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Import Matched")) { importMatched() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(matchedCount == 0)
                }
            }
        )
        .onAppear {
            if let initialFileURL, result == nil {
                load(initialFileURL)
            }
        }
    }

    private var matchedCount: Int { matches.filter { $0.post != nil }.count }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Match")).frame(width: 160, alignment: .leading)
            Text(String(localized: "Source")).frame(width: 82, alignment: .leading)
            Text(String(localized: "Views")).frame(width: 58, alignment: .trailing)
            Text(String(localized: "Likes")).frame(width: 48, alignment: .trailing)
            Text(String(localized: "Comments")).frame(width: 60, alignment: .trailing)
            Text(String(localized: "Date")).frame(width: 76, alignment: .leading)
            Spacer()
        }
        .font(.system(size: 9.5, weight: .medium))
        .foregroundStyle(.tertiary)
    }

    private func rowView(_ match: Match) -> some View {
        HStack(spacing: 8) {
            Text(match.post?.title ?? match.row.title ?? match.row.url ?? "—")
                .font(.system(size: 10.5))
                .foregroundStyle(match.post == nil ? .orange : .primary)
                .lineLimit(1)
                .frame(width: 160, alignment: .leading)
            Text(MetricProvenanceCore.sourceDisplay(match.row.provenance))
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 82, alignment: .leading)
            Text(match.row.views.map { String($0) } ?? "—")
                .frame(width: 58, alignment: .trailing)
            Text(match.row.likes.map { String($0) } ?? "—")
                .frame(width: 48, alignment: .trailing)
            Text(match.row.comments.map { String($0) } ?? "—")
                .frame(width: 60, alignment: .trailing)
            Text(match.row.date.map(Self.shortDate) ?? "—")
                .frame(width: 76, alignment: .leading)
            if match.post == nil {
                Text(String(localized: "unmatched"))
                    .font(.system(size: 9))
                    .foregroundStyle(.orange)
            }
            Spacer()
        }
        .font(.system(size: 10, design: .monospaced))
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Metrics")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText, .text]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            load(url)
        }
    }

    private func load(_ url: URL) {
        error = nil
        message = nil
        result = nil
        matches = []
        let data = (try? Data(contentsOf: url)) ?? Data()
        let text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .isoLatin1)
        guard let text else {
            error = String(localized: "Could not read the file as text. Export it as UTF-8 CSV/TSV.")
            return
        }
        fileName = url.lastPathComponent
        let parsed = PromotionMetricsImport.parse(text: text)
        result = parsed
        matches = parsed.rows.map {
            Match(row: $0, post: PromotionMetricsImport.match(row: $0, posts: store.posts))
        }
        if !parsed.errors.isEmpty {
            error = parsed.errors.joined(separator: "\n")
        }
    }

    private func importMatched() {
        var imported = 0
        var skipped = result?.skippedRows ?? 0
        for match in matches {
            guard let post = match.post else {
                skipped += 1
                continue
            }
            if store.recordImportedMetrics(
                postID: post.id,
                views: match.row.views,
                likes: match.row.likes,
                comments: match.row.comments,
                at: match.row.date ?? Date(),
                provenance: match.row.provenance) == nil {
                skipped += 1
            } else {
                imported += 1
            }
        }
        // 重新匹配一次（导入只改指标，不影响匹配；保持列表稳定）。
        message = String(localized: "Imported \(imported) rows; skipped \(skipped). Same-day snapshots were replaced only when source and window matched.")
    }

    nonisolated private static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd"
        return formatter.string(from: date)
    }
}
