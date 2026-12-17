import SwiftUI

/// 技能契约体检 Sheet（v0.9.36 A-06）：只读展示诊断，不改技能文件。
struct SkillContractSheet: View {
    let skill: SkillStore.Skill
    var onClose: () -> Void = {}
    @Environment(\.appAccent) private var appAccent
    @State private var report: SkillContractCore.Report?

    init(skill: SkillStore.Skill, onClose: @escaping () -> Void = {}) {
        self.skill = skill
        self.onClose = onClose
        _report = State(initialValue: nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Skill Contract"))
                        .font(.system(size: 13, weight: .semibold))
                    Text(skill.name)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let report {
                    Text(report.summary)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(report.errors > 0 ? .red : (report.warnings > 0 ? .orange : .secondary))
                }
            }
            if let report {
                if report.diagnostics.isEmpty {
                    Text(String(localized: "No contract issues found"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(report.diagnostics.enumerated()), id: \.offset) { _, item in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(item.severity.rawValue.uppercased())
                                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(item.severity == .error ? .red
                                                         : (item.severity == .warning ? .orange : .secondary))
                                        .frame(width: 48, alignment: .leading)
                                    Text(item.code.rawValue)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 170, alignment: .leading)
                                    Text(item.message)
                                        .font(.system(size: 10.5))
                                    Spacer(minLength: 0)
                                }
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                            }
                        }
                    }
                    .frame(maxHeight: 300)
                }
            } else {
                Text(String(localized: "Checking…"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(String(localized: "Close")) { onClose() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 640, height: 460)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { report = SkillContractService.report(for: skill) }
        .accessibilityIdentifier("skills.contract.sheet")
    }
}

/// 离屏快照夹具（v0.9.36 A-06）：固定诊断，不读用户技能。
struct SkillContractFixtureView: View {
    let report: SkillContractCore.Report

    init() {
        let body = "Weekly report for {{target}} {{audience}}.\nRun scripts/collect.sh then write references/missing.md."
        let input = SkillContractCore.Input(
            name: "weekly-report",
            description: "",
            frontmatterPresent: true,
            body: body,
            declaredVars: [
                SkillVars.Var(name: "target", defaultValue: nil, description: nil),
                SkillVars.Var(name: "week", defaultValue: "本周", description: "ISO week"),
            ],
            declaredTools: ["postToX", "readFile", "readFile"],
            companionPaths: [],
            knownTools: ["readFile", "runCommand", "fill"],
            triggerPhrases: ["整理周报", "写周报"],
            conflictingTriggers: ["写周报"])
        report = SkillContractCore.assess(input)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Skill Contract"))
                        .font(.headline)
                    Text(report.skill)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(report.summary)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(report.diagnostics.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 8) {
                    Text(item.severity.rawValue.uppercased())
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(item.severity == .error ? .red
                                         : (item.severity == .warning ? .orange : .secondary))
                        .frame(width: 48, alignment: .leading)
                    Text(item.code.rawValue)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 170, alignment: .leading)
                    Text(item.message)
                        .font(.system(size: 10.5))
                    Spacer(minLength: 0)
                }
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("skills.contract.sheet")
    }
}
