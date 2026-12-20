import Combine
import Foundation

/// High-frequency transport state has its own observation boundary. Project,
/// library, effects and timeline clip trees must not subscribe to this clock.
@MainActor
final class VideoPlaybackClock: ObservableObject {
    @Published private(set) var time: Double = 0
    private(set) var updates: UInt64 = 0

    func update(_ seconds: Double) {
        guard seconds.isFinite else { return }
        let next = max(0, seconds)
        guard abs(time - next) > 0.000_001 else { return }
        time = next
        updates &+= 1
    }
}
