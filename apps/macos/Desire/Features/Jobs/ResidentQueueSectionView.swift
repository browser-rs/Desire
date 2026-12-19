import SwiftUI

/// JobsPanel 的待跑队列区块（v0.9.37 W-09）：可复用纯 props 行视图 + 固定夹具。
struct ResidentQueueRowsView: View {
    let rows: [[String: Any]]
    let cap: Int
    var paused: Bool = false
    var onCancel: ((UUID) -> Void)? = nil
    var onClear: (() -> Void)? = nil
    var onTogglePause: ((Bool) -> Void)? = nil
    var onReorder: ((UUID, ResidentQueueOrderCore.MoveDirection) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.indent")
                    .font(.system(size: 11))
                    .foregroundStyle(.tint)
                Text(String(localized: "Waiting Queue"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("\(rows.count)/\(cap)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                if paused {
                    Text(String(localized: "Paused"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange.opacity(0.15)))
                        .accessibilityIdentifier("jobs.queue.pausedBadge")
                }
                Spacer()
                if let onTogglePause {
                    Button(paused ? String(localized: "Resume Queue") : String(localized: "Pause Queue")) {
                        onTogglePause(!paused)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .accessibilityIdentifier("jobs.queue.pause")
                }
                if let onClear, rows.contains(where: { ($0["cancellable"] as? Bool) == true }) {
                    Button(String(localized: "Clear queued")) { onClear() }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .accessibilityIdentifier("jobs.queue.clear")
                }
            }
            ForEach(Array(rows.prefix(5).enumerated()), id: \.offset) { _, row in
                rowView(row)
                    .accessibilityIdentifier("jobs.queue.row.\(row["id"] as? String ?? "")")
            }
            if rows.count > 5 {
                Text("+\(rows.count - 5)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.35)))
        .accessibilityIdentifier("jobs.queue.section")
    }

    @ViewBuilder
    private func rowView(_ row: [String: Any]) -> some View {
        let id = (row["id"] as? String).flatMap(UUID.init(uuidString:))
        let state = (row["state"] as? String) ?? "queued"
        let cancellable = (row["cancellable"] as? Bool) ?? (state == "queued")
        let stale = (row["stale"] as? Bool) ?? false
        HStack(spacing: 6) {
            Text("#\(row["position"] as? Int ?? 0)")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text((row["title"] as? String) ?? "—")
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                Text("\((row["taskName"] as? String) ?? "") · \((row["origin"] as? String) ?? "") · p\(row["priority"] as? Int ?? 0)")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                if let source = row["sourceKey"] as? String, !source.isEmpty {
                    Text(String(format: String(localized: "Source %@"), source))
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("residentqueue.dedupe.source")
                }
            }
            Spacer(minLength: 4)
            if state != "queued" || stale {
                Text(stale && state != "running" ? String(localized: "stale") : state)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(stale ? Color.orange : Color.secondary)
            }
            if let onReorder, let id, cancellable {
                Menu {
                    Button(String(localized: "Move to Top")) { onReorder(id, .top) }
                    Button(String(localized: "Move Up")) { onReorder(id, .up) }
                    Button(String(localized: "Move Down")) { onReorder(id, .down) }
                    Button(String(localized: "Move to Bottom")) { onReorder(id, .bottom) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(String(localized: "Reorder queued run"))
                .accessibilityIdentifier("jobs.queue.reorder.\(id.uuidString)")
            }
            if let onCancel, let id {
                Button(String(localized: "Cancel")) { onCancel(id) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(!cancellable)
                    .accessibilityHint(cancellable
                        ? String(localized: "Remove this queued run")
                        : String(localized: "Running or claimed runs cannot be cancelled from the waiting queue"))
                    .accessibilityIdentifier("jobs.queue.cancel.\(id.uuidString)")
            }
        }
        .padding(.vertical, 2)
    }
}

/// 离屏快照夹具（`residentqueue`）：固定 queued / stale claimed / running 三态。
struct ResidentQueueFixtureView: View {
    let rows: [[String: Any]]

    init() {
        rows = [
            ["id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1", "position": 1,
             "title": "Background: research brief", "taskName": "research",
             "origin": "scheduled", "priority": 0, "state": "queued",
             "stale": false, "cancellable": true],
            ["id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa2", "position": 2,
             "title": "Background: weekly report", "taskName": "weekly",
             "origin": "scheduled", "priority": 0, "state": "claimed",
             "stale": true, "cancellable": true],
            ["id": "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa3", "position": 3,
             "title": "Background: publish prep", "taskName": "publish",
             "origin": "background", "priority": 1, "state": "running",
             "stale": false, "cancellable": false],
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Jobs · Waiting Queue")
                .font(.system(size: 13, weight: .semibold))
            ResidentQueueRowsView(rows: rows, cap: 50)
            Text(String(localized: "Queue rows show titles and state only; prompts never appear here."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("jobs.queue.fixture")
    }
}

/// 离屏快照夹具（`residentqueuepaused`）：固定暂停徽标 + 恢复按钮 + 队列行。
struct ResidentQueuePausedFixtureView: View {
    let rows: [[String: Any]]

    init() {
        rows = [
            ["id": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb1", "position": 1,
             "title": "Background: weekly report", "taskName": "weekly",
             "origin": "scheduled", "priority": 0, "state": "queued",
             "stale": false, "cancellable": true],
            ["id": "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2", "position": 2,
             "title": "Background: research brief", "taskName": "research",
             "origin": "background", "priority": 1, "state": "queued",
             "stale": false, "cancellable": true],
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Jobs · Waiting Queue")
                .font(.system(size: 13, weight: .semibold))
            ResidentQueueRowsView(rows: rows, cap: 50, paused: true, onTogglePause: { _ in })
            Text(String(localized: "Queued runs stay saved while paused; running jobs continue."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("jobs.queue.paused.fixture")
    }
}

/// 离屏快照夹具（`residentqueuededupe`）：固定来源计数/上限与排队行。
struct ResidentQueueDedupeFixtureView: View {
    private let rows: [[String: Any]]

    init() {
        rows = [
            ["id": "cccccccc-cccc-4ccc-8ccc-ccccccccccc1", "position": 1,
             "title": "Background: weekly report", "taskName": "weekly",
             "origin": "scheduled", "priority": 0, "state": "queued",
             "stale": false, "cancellable": true,
             "sourceKey": "scheduled:weekly", "dedupeKey": "rq-1a2b"],
            ["id": "cccccccc-cccc-4ccc-8ccc-ccccccccccc2", "position": 2,
             "title": "Background: weekly report", "taskName": "weekly",
             "origin": "scheduled", "priority": 1, "state": "queued",
             "stale": false, "cancellable": true,
             "sourceKey": "scheduled:weekly", "dedupeKey": "rq-3c4d"],
            ["id": "cccccccc-cccc-4ccc-8ccc-ccccccccccc3", "position": 3,
             "title": "Background: research brief", "taskName": "research",
             "origin": "background", "priority": 2, "state": "queued",
             "stale": false, "cancellable": true,
             "sourceKey": "background:research", "dedupeKey": "rq-5e6f"],
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Jobs · Waiting Queue · Dedupe"))
                .font(.system(size: 13, weight: .semibold))
            Text(String(format: String(localized: "Pending %lld · per source ≤%lld"),
                        Int64(rows.count), Int64(ResidentQueueDedupeCore.perSourcePendingCap)))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("residentqueue.dedupe.cap")
            ResidentQueueRowsView(rows: rows, cap: 50)
            Text(String(localized: "Duplicate queued requests are rejected while pending (duplicate-queued); each source keeps at most 5 pending entries."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("jobs.queue.dedupe.fixture")
    }
}
