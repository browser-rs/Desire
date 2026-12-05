import SwiftUI

/// 字幕列表（v0.8.96 件 3）：选中文字片段时列出整条文字轨的条目。
/// 逐条改文字 / 入出点、合并相邻、拆分、删除、跳到该条；轨名可改（主轨 / 译轨）。
struct SubtitleListEditor: View {
    @ObservedObject var store: VideoEditorStore
    let trackID: UUID
    let trackName: String

    private var rows: [SubtitleRow] { store.subtitleRows(trackID: trackID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Subtitles")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                TextField("Track name", text: Binding(
                    get: { trackName },
                    set: { store.renameTextTrack(trackID, to: $0) }))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                    .help("Rename this track (e.g. original / translation)")
                Spacer()
                Text("\(rows.count)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        rowView(index: index, row: row)
                    }
                }
            }
            .frame(maxHeight: 160)
        }
    }

    private func rowView(index: Int, row: SubtitleRow) -> some View {
        HStack(spacing: 4) {
            TextField("", value: Binding(
                get: { row.start },
                set: { store.updateSubtitleRow(trackID: trackID, rowID: row.id, start: $0) }),
                format: .number.precision(.fractionLength(2)))
                .frame(width: 52)
                .help("In (seconds)")
            TextField("", value: Binding(
                get: { row.end },
                set: { store.updateSubtitleRow(trackID: trackID, rowID: row.id, end: $0) }),
                format: .number.precision(.fractionLength(2)))
                .frame(width: 52)
                .help("Out (seconds)")
            TextField("", text: Binding(
                get: { row.text },
                set: { store.updateSubtitleRow(trackID: trackID, rowID: row.id, text: $0) }))
                .textFieldStyle(.roundedBorder)
            Button { store.setPlayhead(row.start) } label: {
                Image(systemName: "playhead")
            }
            .help("Jump to this cue")
            Button { store.mergeSubtitleRows(trackID: trackID, at: index) } label: {
                Image(systemName: "arrow.down.to.line")
            }
            .disabled(index + 1 >= rows.count)
            .help("Merge with the next cue")
            Button { store.splitSubtitleRow(trackID: trackID, at: index) } label: {
                Image(systemName: "scissors")
            }
            .help("Split at the middle")
            Button { store.deleteSubtitleRow(trackID: trackID, rowID: row.id) } label: {
                Image(systemName: "trash")
            }
            .help("Delete this cue")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 10.5))
    }
}
