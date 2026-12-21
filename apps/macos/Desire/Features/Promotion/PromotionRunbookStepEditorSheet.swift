import SwiftUI

/// 新增/编辑 Runbook 步骤（v0.9.46 P-19）：校验走 `PromotionRunbookEditCore`
/// （Store 内再次校验）；不触发发布/回复/通知。
struct PromotionRunbookStepEditorSheet: View {
    @Environment(\.appAccent) private var appAccent
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: PromotionStore
    let campaign: PromotionCampaign
    let editing: PromotionRunbookStep?
    let onSaved: (PromotionRunbookStep) -> Void

    @State private var title: String
    @State private var offsetDaysText: String
    @State private var kind: PromotionRunbookStep.Kind
    @State private var platform: String
    @State private var capability: String
    @State private var note: String
    @State private var errorMessage: String?

    init(store: PromotionStore, campaign: PromotionCampaign,
         editing: PromotionRunbookStep? = nil,
         onSaved: @escaping (PromotionRunbookStep) -> Void = { _ in }) {
        self.store = store
        self.campaign = campaign
        self.editing = editing
        self.onSaved = onSaved
        _title = State(initialValue: editing?.title ?? "")
        _offsetDaysText = State(initialValue: String(editing?.offsetDays ?? 0))
        _kind = State(initialValue: editing?.kind ?? .prepare)
        _platform = State(initialValue: editing?.platform ?? "")
        _capability = State(initialValue: editing?.capability ?? "")
        _note = State(initialValue: editing?.note ?? "")
    }

    private var parsedOffset: Int? {
        Int(offsetDaysText.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var dueDateText: String? {
        guard let offset = parsedOffset, offset >= -30, offset <= 365,
              let start = campaign.startsAt else { return nil }
        let date = Calendar.current.date(byAdding: .day, value: offset, to: start) ?? start
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMdHHmm")
        return formatter.string(from: date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checklist")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(appAccent)
                Text(editing == nil ? String(localized: "Add Step") : String(localized: "Edit Step"))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if let dueDateText {
                    Text(dueDateText)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                field(String(localized: "Title")) {
                    TextField(String(localized: "Step title"), text: $title)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                        .accessibilityIdentifier("ops.runbook.step.title")
                    Text("\(title.count) / \(PromotionRunbookEditCore.titleMax)")
                        .font(.system(size: 9))
                        .foregroundStyle(title.count > PromotionRunbookEditCore.titleMax ? Color.red : Color.secondary)
                }
                HStack(alignment: .top, spacing: 10) {
                    field(String(localized: "Kind")) {
                        Picker(String(localized: "Kind"), selection: $kind) {
                            ForEach(PromotionRunbookStep.Kind.allCases, id: \.self) { item in
                                Label(item.label, systemImage: item.icon).tag(item)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 150, alignment: .leading)
                        .accessibilityIdentifier("ops.runbook.step.kind")
                    }
                    field(String(localized: "Offset days")) {
                        HStack(spacing: 4) {
                            TextField(String(localized: "0"), text: $offsetDaysText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 56)
                                .accessibilityIdentifier("ops.runbook.step.offsetDays")
                            Stepper("", value: Binding(
                                get: { parsedOffset ?? 0 },
                                set: { offsetDaysText = String(min(365, max(-30, $0))) }
                            ), in: -30...365)
                            .labelsHidden()
                            .controlSize(.small)
                        }
                    }
                }
                field(String(localized: "Platform")) {
                    HStack(spacing: 6) {
                        TextField(String(localized: "Cross-channel if empty"), text: $platform)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                            .accessibilityIdentifier("ops.runbook.step.platform")
                        if !campaign.platforms.isEmpty {
                            Menu {
                                Button(String(localized: "Cross-channel")) { platform = "" }
                                Divider()
                                ForEach(campaign.platforms, id: \.self) { name in
                                    Button(name) { platform = name }
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                        }
                    }
                }
                field(String(localized: "Capability")) {
                    TextField(String(localized: "Optional (e.g. opsCompose)"), text: $capability)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                        .accessibilityIdentifier("ops.runbook.step.capability")
                }
                field(String(localized: "Note")) {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $note)
                            .font(.system(size: 11.5))
                            .frame(height: 84)
                            .overlay(RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.5)))
                            .accessibilityIdentifier("ops.runbook.step.note")
                        if note.isEmpty {
                            Text(String(localized: "Optional note (max 2000 characters)"))
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 5).padding(.vertical, 6)
                                .allowsHitTesting(false)
                        }
                    }
                    Text("\(note.count) / \(PromotionRunbookEditCore.noteMax)")
                        .font(.system(size: 9))
                        .foregroundStyle(note.count > PromotionRunbookEditCore.noteMax ? Color.red : Color.secondary)
                }
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("ops.runbook.step.error")
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button(String(localized: "Save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.runbook.step.save")
            }
        }
        .padding(16)
        .frame(width: 520, height: 520)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func field<Content: View>(_ label: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func failureMessage(_ failure: PromotionRunbookEditCore.Failure) -> String {
        switch failure {
        case .invalidTitle:
            return String(localized: "Title is required (max 120 characters) and cannot contain control characters.")
        case .invalidOffset:
            return String(localized: "Offset days must be an integer between -30 and 365.")
        case .invalidPlatform:
            return String(localized: "Platform must be at most 40 characters.")
        case .invalidCapability:
            return String(localized: "Capability must be a token (letters, digits, _ or -) up to 32 characters.")
        case .invalidNote:
            return String(localized: "Note is too long (max 2000 characters).")
        case .tooManySteps:
            return String(localized: "A runbook can contain at most 40 steps.")
        case .stepNotFound:
            return String(localized: "This step no longer exists.")
        case .cannotMove, .duplicateStep, .invalidKind, .invalidInput:
            return String(format: String(localized: "Step could not be saved: %@"), failure.rawValue)
        }
    }

    private func save() {
        guard let offset = parsedOffset else {
            errorMessage = failureMessage(.invalidOffset)
            return
        }
        let capabilityValue: String? = capability.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil : capability
        if let editing {
            let patch = PromotionRunbookEditCore.Patch(
                title: title, offsetDays: offset, kind: kind,
                platform: platform, capability: capabilityValue ?? "", note: note)
            switch store.updateRunbookStep(campaign.id, stepID: editing.id, patch: patch) {
            case .success(let step):
                onSaved(step)
                dismiss()
            case .failure(let failure):
                errorMessage = failureMessage(failure)
            }
        } else {
            let result = store.addRunbookStep(
                campaign.id, title: title, offsetDays: offset, kind: kind,
                platform: platform, capability: capabilityValue, note: note)
            switch result {
            case .success(let step):
                onSaved(step)
                dismiss()
            case .failure(let failure):
                errorMessage = failureMessage(failure)
            }
        }
    }
}
