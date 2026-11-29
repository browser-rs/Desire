import SwiftUI

/// 历史面板（v0.8.46 重写）：Original + 已执行动作；点击回退到该步。
struct ImageEditorHistoryPanel: View {
    @ObservedObject private var session: ImageEditorSession
    @ObservedObject private var document: ImageEditorDocument
    @Environment(\.appAccent) private var appAccent

    init(session: ImageEditorSession) {
        _session = ObservedObject(wrappedValue: session)
        _document = ObservedObject(wrappedValue: session.document)
    }

    private var snapshotSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(String(localized: "Snapshots"))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    _ = document.takeSnapshot()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .semibold))
                }
                .buttonStyle(.plain)
                .help(String(localized: "Take Snapshot"))
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
            ForEach(document.snapshots) { snapshot in
                HStack(spacing: 6) {
                    if let thumb = snapshot.thumbnail {
                        Image(decorative: thumb, scale: 1)
                            .resizable()
                            .frame(width: 26, height: 18)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                    Text(snapshot.name)
                        .font(.system(size: 10))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button(String(localized: "Restore")) {
                        _ = document.restoreSnapshot(id: snapshot.id)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5))
                    Button {
                        document.deleteSnapshot(id: snapshot.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
            }
        }
    }

    private var entries: [String] {
        [String(localized: "Original State")] + document.historyTitles
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(entries.enumerated().reversed()), id: \.offset) { index, title in
                        let isCurrent = index == entries.count - 1
                        Button {
                            document.undo(toDepth: index)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isCurrent ? "arrowtriangle.right.fill"
                                                            : "circle.fill")
                                    .font(.system(size: isCurrent ? 7 : 4))
                                    .foregroundStyle(isCurrent ? AnyShapeStyle(appAccent)
                                                               : AnyShapeStyle(.tertiary))
                                    .frame(width: 10)
                                Text(title)
                                    .font(.system(size: 11))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(isCurrent ? AnyShapeStyle(appAccent)
                                                   : AnyShapeStyle(.primary))
                        .disabled(index > entries.count - 1)
                    }
                }
                .padding(.vertical, 6)
            }
            Divider()
            HStack(spacing: 10) {
                Text(verbatim: "\(document.historyTitles.count) step\(document.historyTitles.count == 1 ? "" : "s")")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                Spacer()
                if document.redoCount > 0 {
                    Text(verbatim: "\(document.redoCount) redo")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                Button(String(localized: "Revert All")) {
                    if document.restoreOriginal() {
                        session.canvas.updateContent(
                            display: document.canvasSize,
                            base: document.canvasSize, ops: [])
                        session.canvas.recomputeFit()
                        session.flash(String(localized: "Restored to original"))
                    }
                }
                .font(.system(size: 10))
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .disabled(!document.hasEdits)
                .help(String(localized: "Restore the original image (undo history stays available)"))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider()
            snapshotSection
        }
    }
}
