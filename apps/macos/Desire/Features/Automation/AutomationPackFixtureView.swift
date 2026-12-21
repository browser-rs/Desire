import SwiftUI

/// 离屏快照夹具（`automationpack`）：导入预览/冲突/脱敏提示（W-19）。
struct AutomationPackFixtureView: View {
    var body: some View {
        DesireSheetScaffold(
            icon: "shippingbox.and.arrow.backward",
            title: String(localized: "Automation Pack"),
            subtitle: String(localized: "Export or import scheduled tasks and web workflows with secrets stripped."),
            width: 620,
            height: 540,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(String(localized: "Import"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                Spacer()
                                Text(verbatim: "desire-automation-pack.json")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            Toggle(String(localized: "I understand imported tasks stay disabled and webhooks are off"),
                                   isOn: .constant(true))
                                .font(.system(size: 11))
                        }
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(String(localized: "Tasks") + " (2) · " + String(localized: "Workflows") + " (1)")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(verbatim: "task · Morning Briefing → Morning Briefing [new] · stripped: profileID")
                                .font(.system(size: 10.5, design: .monospaced))
                                .lineLimit(1)
                            Text(verbatim: "task · Weekly Review → Weekly Review (2) [rename] · stripped: trigger.webhook")
                                .font(.system(size: 10.5, design: .monospaced))
                                .lineLimit(1)
                            Text(verbatim: "workflow · Login → Login [new] · stripped: webhookSecrets · webhook off")
                                .font(.system(size: 10.5, design: .monospaced))
                                .lineLimit(1)
                        }
                    }
                    DesireSheetNotice(kind: .info,
                                      message: String(localized: "Imported tasks stay disabled. Review them before enabling."))
                    DesireSheetNotice(kind: .warning,
                                      message: "task-skipped:Weekly Review")
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Close")) {}
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Import")) {}
                        .buttonStyle(.borderedProminent)
                }
            })
        .accessibilityIdentifier("automationpack.fixture")
    }
}
