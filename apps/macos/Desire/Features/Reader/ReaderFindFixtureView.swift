import SwiftUI

/// v0.9.46 B-17 离屏夹具：阅读模式工具条（Find 按钮）+ 查找到正文计数/片段 +
/// 查找/打印目标说明（固定数据，不访问页面/Store）。
struct ReaderFindFixtureView: View {
    @Environment(\.appAccent) private var appAccent

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Label(String(localized: "Back"), systemImage: "chevron.left")
                    .font(.system(size: 13))
                Spacer()
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(appAccent)
                    .help(String(localized: "Find in Reader"))
                Text("Reader")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(appAccent)
                Text(String(localized: "In"))
                    .font(.system(size: 11))
                Text(String(localized: "Out"))
                    .font(.system(size: 11))
                Text(String(localized: "Full timeline"))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    Text(verbatim: "reader-target-word")
                        .font(.system(size: 11))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
                    Text(verbatim: "W").font(.system(size: 11, weight: .bold))
                    Text(verbatim: "Aa").font(.system(size: 11))
                    Text(verbatim: "1 / 3")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    Image(systemName: "chevron.up").font(.system(size: 10))
                    Image(systemName: "chevron.down").font(.system(size: 10))
                    Spacer()
                    Text(String(localized: "Done"))
                        .font(.system(size: 11))
                        .foregroundStyle(appAccent)
                }
                Text(verbatim: "Find reader-target-word here in the article body.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 24)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(.bar)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: "Readable Article")
                        .font(.system(size: 24, weight: .bold))
                    Text(verbatim: "Find reader-target-word here in the article body.")
                        .font(.system(size: 15))
                    Text(verbatim: "Another reader-target-word appears in the second paragraph.")
                        .font(.system(size: 15))
                    Text(verbatim: "Upper READER-TARGET-WORD appears once for case sensitivity.")
                        .font(.system(size: 15))
                    Text(verbatim: "Plain target word and targets nearby for whole word checks.")
                        .font(.system(size: 15))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            Divider()
            HStack(spacing: 12) {
                Label(String(localized: "Find in Reader"), systemImage: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(appAccent)
                Spacer()
                Text(verbatim: "Find target: Reader · Print target: Reader")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
