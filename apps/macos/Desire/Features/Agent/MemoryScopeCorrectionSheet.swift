import SwiftUI

/// 显式记忆作用域纠正（v0.9.33 A-02）：只允许 Global 或当前站点 host；
/// 二次确认才提交，不自动升 global、不迁移档案。
struct MemoryScopeCorrectionSheet: View {
    let factID: UUID
    let factContent: String
    let currentScope: String
    let profileName: String
    let currentHost: String?
    let onApply: (String) -> Result<String, MemoryProvenanceCore.ScopeMoveError>

    @Environment(\.dismiss) private var dismiss
    @State private var targetScope: String = "global"
    @State private var errorText: String?
    @State private var didInitialize = false

    private var normalizedCurrent: String {
        MemoryModels.normalizeScope(currentScope)
    }

    private var siteHost: String? {
        MemoryProvenanceCore.normalizedScope(currentHost ?? "").flatMap {
            $0 == "global" ? nil : $0
        }
    }

    private var targetLabel: String {
        targetScope == "global"
            ? String(localized: "Global (all sites in this profile)")
            : String(localized: "Only on \(targetScope)")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(String(localized: "Change Scope"))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Button(String(localized: "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("memory.scope.cancel")
            }
            Text(factContent)
                .font(.system(size: 12))
                .lineLimit(3)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
            Text(String(format: String(localized: "Profile: %@ · Current: %@"),
                        profileName,
                        normalizedCurrent == "global"
                            ? String(localized: "Global") : String(localized: "Only on \(normalizedCurrent)")))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    targetScope = "global"
                    errorText = nil
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: targetScope == "global" ? "largecircle.fill.circle" : "circle")
                        Text(String(localized: "Global (all sites in this profile)"))
                    }
                    .font(.system(size: 11.5))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("memory.scope.choice.global")
                Button {
                    if let siteHost {
                        targetScope = siteHost
                        errorText = nil
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: targetScope != "global" ? "largecircle.fill.circle" : "circle")
                        Text(siteHost.map { String(localized: "Only on \($0)") }
                             ?? String(localized: "Only on this site (open a page first)"))
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(siteHost == nil ? .secondary : .primary)
                }
                .buttonStyle(.plain)
                .disabled(siteHost == nil)
                .accessibilityIdentifier("memory.scope.choice.site")
            }
            Text(String(localized: "Global memories are available on every site in this profile. This action changes only this memory; it never upgrades site memories automatically or moves between profiles."))
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let errorText {
                Text(errorText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("memory.scope.error")
            }
            HStack {
                Spacer()
                Button(String(localized: "Apply Scope")) {
                    switch onApply(targetScope) {
                    case .success:
                        dismiss()
                    case .failure(let error):
                        switch error {
                        case .invalidScope:
                            errorText = String(localized: "Enter a valid site host or choose Global.")
                        case .unchanged:
                            errorText = String(localized: "This memory already has that scope.")
                        case .factMissing:
                            errorText = String(localized: "This memory no longer exists.")
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(targetScope == normalizedCurrent)
                .accessibilityIdentifier("memory.scope.apply")
            }
            Text(targetLabel)
                .font(.system(size: 9.5))
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(width: 460)
        .onAppear {
            guard !didInitialize else { return }
            didInitialize = true
            targetScope = normalizedCurrent == "global" ? (siteHost ?? "global") : "global"
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.scope.sheet.\(factID.uuidString)")
    }
}
