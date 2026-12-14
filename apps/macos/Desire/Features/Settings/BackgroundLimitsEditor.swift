import SwiftUI

/// 后台作业时限设置（v0.9.24 ④-2）：无进展超时 / 总墙钟 / 审批等待。
/// 写回既有 AppPrefs 键（秒），默认值不变；读取时超范围值由 BackgroundLimitsCore 钳制。
struct BackgroundLimitsEditor: View {
    @AppStorage("agent.background.timeoutSeconds", store: AppPrefs.defaults)
    private var inactivitySeconds = BackgroundLimitsCore.defaults.inactivitySeconds
    @AppStorage("agent.background.hardMaxSeconds", store: AppPrefs.defaults)
    private var hardMaxSeconds = BackgroundLimitsCore.defaults.hardMaxSeconds
    @AppStorage("agent.background.approvalSeconds", store: AppPrefs.defaults)
    private var approvalSeconds = BackgroundLimitsCore.defaults.approvalSeconds

    private let inactivityOptions = [120, 300, 600, 1800]
    private let hardMaxOptions = [1800, 3600, 7200, 14_400, 28_800]
    private let approvalOptions = [60, 120, 300, 600]

    var body: some View {
        VStack(spacing: 0) {
            SettingsRow(String(localized: "Inactivity Timeout"),
                        subtitle: String(localized: "A background job fails after this much time without progress."),
                        systemImage: "timer") {
                Picker("", selection: $inactivitySeconds) {
                    ForEach(inactivityOptions, id: \.self) { value in
                        Text(BackgroundLimitsCore.minutesText(value)).tag(value)
                    }
                }
                .labelsHidden()
                .frame(width: 96)
                .accessibilityLabel(Text(String(localized: "Inactivity timeout")))
            }
            SettingsRowDivider()
            SettingsRow(String(localized: "Max Job Duration"),
                        subtitle: String(localized: "Hard wall-clock cap for one background job."),
                        systemImage: "hourglass") {
                Picker("", selection: $hardMaxSeconds) {
                    ForEach(hardMaxOptions, id: \.self) { value in
                        Text(BackgroundLimitsCore.minutesText(value)).tag(value)
                    }
                }
                .labelsHidden()
                .frame(width: 96)
                .accessibilityLabel(Text(String(localized: "Maximum job duration")))
            }
            SettingsRowDivider()
            SettingsRow(String(localized: "Approval Timeout"),
                        subtitle: String(localized: "An approval request that is not answered in time is denied."),
                        systemImage: "hand.raised") {
                Picker("", selection: $approvalSeconds) {
                    ForEach(approvalOptions, id: \.self) { value in
                        Text(BackgroundLimitsCore.minutesText(value)).tag(value)
                    }
                }
                .labelsHidden()
                .frame(width: 96)
                .accessibilityLabel(Text(String(localized: "Approval timeout")))
            }
        }
        .onChange(of: inactivitySeconds) { _, newValue in
            if hardMaxSeconds < newValue { hardMaxSeconds = newValue }
        }
    }
}
