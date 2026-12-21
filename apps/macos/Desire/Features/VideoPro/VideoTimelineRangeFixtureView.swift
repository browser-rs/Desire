import SwiftUI

/// v0.9.46 V-18 离屏夹具：固定时间线 In/Out 工具条 + 范围区域叠加 + 导出 chip。
struct VideoTimelineRangeFixtureView: View {
    @Environment(\.appAccent) private var appAccent

    var body: some View {
        let start = 12.0
        let end = 30.0
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Text(String(localized: "In"))
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
                Text(String(localized: "Out"))
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
                Text(String(localized: "Clear"))
                    .font(.system(size: 10.5, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
                Text(String(format: String(localized: "Range %@ – %@ (%.2fs)"),
                            MediaEditCore.formatTime(start),
                            MediaEditCore.formatTime(end), end - start))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(appAccent)
                Spacer()
            }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .controlBackgroundColor))
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { index in
                            Text(String(format: "0:%02d", index * 10))
                                .font(.system(size: 8.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                            if index < 6 { Spacer() }
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        trackRow(label: "V1", color: appAccent.opacity(0.25))
                        trackRow(label: "A1", color: .green.opacity(0.25))
                        trackRow(label: "T1", color: .orange.opacity(0.25))
                    }
                    .padding(8)
                }
                GeometryReader { geo in
                    let width = geo.size.width
                    let startX = width * 0.25
                    let endX = width * 0.62
                    Rectangle()
                        .fill(appAccent.opacity(0.12))
                        .frame(width: endX - startX)
                        .offset(x: startX, y: 22)
                        .allowsHitTesting(false)
                    Rectangle()
                        .fill(appAccent.opacity(0.75))
                        .frame(width: 1.5)
                        .offset(x: startX, y: 22)
                    Rectangle()
                        .fill(appAccent.opacity(0.75))
                        .frame(width: 1.5)
                        .offset(x: endX, y: 22)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(appAccent)
                        .frame(width: 12, height: 16)
                        .offset(x: startX - 6, y: 4)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(appAccent)
                        .frame(width: 12, height: 16)
                        .offset(x: endX - 6, y: 4)
                }
            }
            .frame(height: 172)
            HStack(spacing: 8) {
                Label(String(localized: "Export Timeline"), systemImage: "square.and.arrow.up")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(appAccent.opacity(0.18)))
                    .foregroundStyle(appAccent)
                Text(String(format: String(localized: "Range %.2fs"), end - start))
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(appAccent)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Capsule().fill(appAccent.opacity(0.12)))
                Spacer()
                Text(String(format: String(localized: "Exports %@ – %@ (%.2fs)"),
                            MediaEditCore.formatTime(start),
                            MediaEditCore.formatTime(end), end - start))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func trackRow(label: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .leading)
            RoundedRectangle(cornerRadius: 4)
                .fill(color)
                .frame(height: 26)
        }
    }
}
