import SwiftUI

/// 离屏快照夹具（`videocolorlook`）：Look 列表/应用/保存区（V-19）。
struct ColorLookFixtureView: View {
    var body: some View {
        DesireSheetScaffold(
            icon: "camera.filters",
            title: String(localized: "Color Looks"),
            subtitle: String(localized: "Saved in this project and carried with the .dtl project."),
            width: 480,
            height: 500,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            lookRow(name: "Film Warm", detail: "film · lut: cinema.cube")
                            Divider().opacity(0.4)
                            lookRow(name: "Portrait Cool", detail: "custom")
                        }
                    }
                    DesireSheetNotice(kind: .info,
                                      message: String(localized: "Applying a Look copies its full grade to the selected clip."))
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Save current clip grade as a Look"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                TextField("", text: .constant(""),
                                          prompt: Text(String(localized: "Look name")))
                                    .textFieldStyle(.roundedBorder)
                                Button(String(localized: "Save Look")) {}
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                            }
                        }
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Close")) {}
                        .buttonStyle(.bordered)
                        .keyboardShortcut(.cancelAction)
                }
            })
        .accessibilityIdentifier("videocolorlook.fixture")
    }

    private func lookRow(name: String, detail: String) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 12, weight: .medium))
                Text(verbatim: detail)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(String(localized: "Apply")) {}
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button(String(localized: "Rename")) {}
                .buttonStyle(.bordered)
                .controlSize(.small)
            Button(role: .destructive) {} label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}
