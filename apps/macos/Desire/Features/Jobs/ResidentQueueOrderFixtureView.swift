import SwiftUI

/// 离屏快照夹具（`residentqueueorder`）：固定待跑队列排序菜单。
struct ResidentQueueOrderFixtureView: View {
    let rows: [[String: Any]]

    init() {
        rows = [
            ["id": "cccccccc-cccc-4ccc-8ccc-ccccccccccc1", "position": 1,
             "title": "Background: weekly report", "taskName": "weekly",
             "origin": "scheduled", "priority": 0, "state": "queued",
             "stale": false, "cancellable": true],
            ["id": "cccccccc-cccc-4ccc-8ccc-ccccccccccc2", "position": 2,
             "title": "Background: research brief", "taskName": "research",
             "origin": "background", "priority": 1, "state": "claimed",
             "stale": true, "cancellable": true],
            ["id": "cccccccc-cccc-4ccc-8ccc-ccccccccccc3", "position": 3,
             "title": "Background: publish prep", "taskName": "publish",
             "origin": "background", "priority": 2, "state": "running",
             "stale": false, "cancellable": false],
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Jobs · Waiting Queue Order")
                .font(.system(size: 13, weight: .semibold))
            ResidentQueueRowsView(rows: rows, cap: 50, onReorder: { _, _ in })
            Text(String(localized: "Move queued runs to top, up, down or bottom; running and claimed runs stay locked."))
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("jobs.queue.order.fixture")
    }
}
