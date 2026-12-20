import SwiftUI

/// A narrow clock subscriber; building this subtree never invalidates its parent.
struct VideoPlaybackRegion<Content: View>: View {
    @ObservedObject var clock: VideoPlaybackClock
    let content: () -> Content

    init(clock: VideoPlaybackClock, @ViewBuilder content: @escaping () -> Content) {
        self.clock = clock; self.content = content
    }

    var body: some View {
        let _ = clock.time
        content()
    }
}
