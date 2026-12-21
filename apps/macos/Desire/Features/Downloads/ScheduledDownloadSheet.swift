import SwiftUI

/// 定时下载（v0.8.0）：URL + 开始时间，交给 `DownloadScheduler`。
struct ScheduledDownloadSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var filename = ""
    @State private var startAt = Date().addingTimeInterval(30 * 60)
    @State private var errorText: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "clock.arrow.circlepath",
            title: String(localized: "Schedule Download"),
            width: 460,
            height: 320,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            TextField(String(localized: "https://example.com/file.zip"), text: $urlText)
                                .textFieldStyle(.roundedBorder)
                            TextField(String(localized: "Filename (optional)"), text: $filename)
                                .textFieldStyle(.roundedBorder)
                            DatePicker(String(localized: "Start at"), selection: $startAt,
                                       in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        }
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Schedule")) { schedule() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        )
    }

    private func schedule() {
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            errorText = String(localized: "Enter a valid http(s) URL.")
            return
        }
        let name = filename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard DownloadScheduler.shared.schedule(
            url: url,
            filename: name.isEmpty ? nil : name,
            startAt: startAt) != nil else {
            errorText = String(localized: "Could not schedule this download.")
            return
        }
        dismiss()
    }
}
