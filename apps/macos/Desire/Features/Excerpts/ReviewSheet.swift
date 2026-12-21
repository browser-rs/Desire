import SwiftUI

/// 今日回顾（v0.8.22）：逐条过到期的摘录——"记得"升档、"忘了"回到第 1 档、
/// "跳过"明天再来。内容来自 ExcerptStore，排程来自 ReviewQueueStore。
struct ReviewSheet: View {
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject private var queue = ReviewQueueStore.shared
    @ObservedObject private var excerpts = ExcerptStore.shared
    var onClose: () -> Void

    @State private var remembered = 0
    @State private var forgotten = 0
    /// 打开时的待回顾数（用于"本次完成"的汇总；-1 = 尚未计算）。
    @State private var startDue = -1

    private var current: (entry: ReviewEntry, excerpt: Excerpt)? {
        guard let entry = queue.due.first,
              let excerpt = excerpts.excerpts.first(where: { $0.id == entry.id }) else {
            return nil
        }
        return (entry, excerpt)
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Today's Review"),
            subtitle: String(localized: "\(queue.due.count) due"),
            width: 520,
            height: 430,
            showsFooter: false,
            actions: {
                Button(String(localized: "Close"), action: onClose)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            },
            content: {
                if let current {
                    recentCard(current.entry, current.excerpt)
                } else {
                    doneState
                }
            },
            footer: { EmptyView() }
        )
        .onAppear {
            queue.sync(with: excerpts.excerpts)
            if startDue < 0 { startDue = queue.due.count }
        }
    }

    private func recentCard(_ entry: ReviewEntry, _ excerpt: Excerpt) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text(excerpt.kindLabel)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(appAccent)
                Text(String(localized: "Stage \(entry.stage + 1) of 5"))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                if entry.lapses > 0 {
                    Text(String(localized: "Forgot \(entry.lapses)x"))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            DesireSectionCard(padding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(excerpt.content)
                        .font(.system(size: 13))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let note = excerpt.note, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(appAccent)
                    }
                }
            }
            Text(excerpt.title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 10) {
                Button {
                    queue.grade(id: entry.id, remembered: false)
                    forgotten += 1
                } label: {
                    Label(String(localized: "Forgot"), systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button {
                    queue.snooze(id: entry.id)
                } label: {
                    Label(String(localized: "Skip"), systemImage: "clock")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Spacer()
                Button {
                    queue.grade(id: entry.id, remembered: true)
                    remembered += 1
                } label: {
                    Label(String(localized: "Remembered"), systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
    }

    private var doneState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "checkmark.seal")
                .font(.system(size: 26))
                .foregroundStyle(appAccent)
            Text(startDue <= 0
                 ? String(localized: "Nothing due — you are all caught up.")
                 : String(localized: "Done for now."))
                .font(.system(size: 13, weight: .medium))
            if remembered + forgotten > 0 {
                Text(String(localized: "Reviewed \(remembered + forgotten) · remembered \(remembered) · forgot \(forgotten)"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
