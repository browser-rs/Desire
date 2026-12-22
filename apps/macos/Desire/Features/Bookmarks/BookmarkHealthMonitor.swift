import Combine
import Foundation

/// 书签健康计划的本地监测器（v0.9.49 B-22）：应用运行期间每小时 tick 检查；
/// 不后台常驻、不自动改书签；错过多周期只补一次。
@MainActor
final class BookmarkHealthMonitor: ObservableObject {
    static let shared = BookmarkHealthMonitor()
    private static let scheduleKey = "bookmark.healthSchedule"
    private static let lastScheduledAtKey = "bookmark.healthLastScheduledAt"
    private static let outcomeKey = "bookmark.healthLastOutcome"

    @Published private(set) var schedule: BookmarkHealthScheduleCore.Schedule
    @Published private(set) var lastScheduledAt: Date?
    @Published private(set) var lastRunOutcome: String?

    private var timer: Timer?
    private var started = false
    private var awaitingCompletion = false
    private var busyTicks = 0
    private var checkerObserver: AnyCancellable?
    private var lastObservedReportAt: Date?

    private init() {
        if let raw = AppPrefs.defaults.data(forKey: Self.scheduleKey),
           let decoded = BookmarkHealthScheduleCore.normalizedOrNil(raw) {
            schedule = decoded
        } else {
            schedule = BookmarkHealthScheduleCore.Schedule()
        }
        let stamp = AppPrefs.defaults.double(forKey: Self.lastScheduledAtKey)
        lastScheduledAt = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        lastRunOutcome = AppPrefs.defaults.string(forKey: Self.outcomeKey)
        observeChecker()
    }

    func startIfNeeded() {
        guard !started else { return }
        started = true
        guard schedule.enabled else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.runIfDue() }
        }
        runIfDue()
    }

    private func observeChecker() {
        let checker = BookmarkLinkChecker.shared
        lastObservedReportAt = checker.lastReportAt
        checkerObserver = checker.$lastReportAt
            .receive(on: RunLoop.main)
            .sink { [weak self] date in
                guard let self, let date else { return }
                if let last = self.lastObservedReportAt, abs(last.timeIntervalSince(date)) < 0.0001 { return }
                self.lastObservedReportAt = date
                guard self.awaitingCompletion else { return }
                self.awaitingCompletion = false
                self.busyTicks = 0
                self.recordLastScheduled(Date(), outcome: "completed")
            }
    }

    func updateSchedule(_ newValue: BookmarkHealthScheduleCore.Schedule) -> Result<BookmarkHealthScheduleCore.Schedule, BookmarkHealthScheduleCore.Failure> {
        guard let normalized = BookmarkHealthScheduleCore.normalized(newValue) else {
            return .failure(.invalidSchedule)
        }
        schedule = normalized
        if let data = BookmarkHealthScheduleCore.encode(normalized) {
            AppPrefs.defaults.set(data, forKey: Self.scheduleKey)
        }
        if normalized.enabled {
            if !started {
                startIfNeeded()
            } else if timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.runIfDue() }
                }
            }
        } else {
            timer?.invalidate()
            timer = nil
        }
        return .success(normalized)
    }

    static func nextRun(after now: Date = Date()) -> Date? {
        BookmarkHealthScheduleCore.nextRun(after: now, schedule: shared.schedule)
    }

    func runIfDue(now: Date = Date(), force: Bool = false) {
        guard force || schedule.enabled else { return }
        guard let app = AppState.live else { return }
        let checker = BookmarkLinkChecker.shared
        if checker.isRunning {
            busyTicks += 1
            if busyTicks >= 3 {
                busyTicks = 0
                recordLastScheduled(now, outcome: "skipped-busy")
            }
            return
        }
        guard force || BookmarkHealthScheduleCore.isDue(schedule, now: now,
                                                        lastScheduledAt: lastScheduledAt) else { return }
        busyTicks = 0
        let started = checker.start(store: app.bookmarkStore, limit: schedule.limit, session: nil)
        if started > 0 {
            awaitingCompletion = true
        } else {
            recordLastScheduled(now, outcome: "empty")
        }
    }

    private func recordLastScheduled(_ date: Date, outcome: String) {
        lastScheduledAt = date
        lastRunOutcome = outcome
        AppPrefs.defaults.set(date.timeIntervalSince1970, forKey: Self.lastScheduledAtKey)
        AppPrefs.defaults.set(outcome, forKey: Self.outcomeKey)
    }
}
