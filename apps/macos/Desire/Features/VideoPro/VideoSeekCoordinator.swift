import AVFoundation
import Foundation

/// Latest-wins scrubbing: one outstanding AVPlayer seek and one pending target.
/// A short scheduling window merges high-rate drag events without delaying the
/// visible playhead. Replacing a player item invalidates all old callbacks.
@MainActor
final class VideoSeekCoordinator {
    private let player: AVPlayer
    private let onActivity: (Bool) -> Void
    private var pending: Double?
    private var task: Task<Void, Never>?
    private var inFlight = false
    private var generation: UInt64 = 0
    private(set) var requested = 0
    private(set) var started = 0
    private(set) var completed = 0
    private(set) var coalesced = 0

    init(player: AVPlayer, onActivity: @escaping (Bool) -> Void) {
        self.player = player; self.onActivity = onActivity
    }

    func request(_ time: Double) {
        guard time.isFinite else { return }
        requested += 1
        if pending != nil { coalesced += 1 }
        pending = max(0, time)
        onActivity(true)
        schedule()
    }

    func cancel() {
        generation &+= 1
        task?.cancel(); task = nil; pending = nil; inFlight = false
        player.currentItem?.cancelPendingSeeks()
        onActivity(false)
    }

    private func schedule() {
        guard !inFlight, task == nil, pending != nil else { return }
        let token = generation
        task = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            guard let self, self.generation == token else { return }
            self.task = nil
            guard let target = self.pending else { return }
            guard self.player.currentItem != nil else {
                self.pending = nil; self.onActivity(false); return
            }
            self.pending = nil; self.inFlight = true; self.started += 1
            self.player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.generation == token else { return }
                    self.inFlight = false; self.completed += 1
                    if self.pending == nil { self.onActivity(false) }
                    else { self.schedule() }
                }
            }
        }
    }

    var diagnostics: [String: Any] {
        ["requested": requested, "started": started, "completed": completed,
         "coalesced": coalesced, "pending": pending != nil, "inFlight": inFlight]
    }
}
