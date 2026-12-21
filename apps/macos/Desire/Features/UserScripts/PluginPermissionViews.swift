import SwiftUI

/// 权限清单（安装确认页与已装插件详情共用，v0.9.7 件 ①-2）。
struct PluginPermissionList: View {
    let summary: PluginPackageCore.Summary
    let hostPermissions: [String]
    let optionalPermissions: [PluginPackageCore.Capability]
    let riskLevel: PluginPackageCore.Risk
    var assessment: ExtensionCapabilityCore.Assessment? = nil
    var optionalState: ExtensionCapabilityCore.OptionalState? = nil
    var optionalPluginID: String = ""
    var onGrantOptional: ((String) -> Void)? = nil
    var onRevokeOptional: ((String) -> Void)? = nil

    init(summary: PluginPackageCore.Summary, hostPermissions: [String],
         optionalPermissions: [PluginPackageCore.Capability],
         riskLevel: PluginPackageCore.Risk,
         assessment: ExtensionCapabilityCore.Assessment? = nil,
         optionalState: ExtensionCapabilityCore.OptionalState? = nil,
         optionalPluginID: String = "",
         onGrantOptional: ((String) -> Void)? = nil,
         onRevokeOptional: ((String) -> Void)? = nil) {
        self.summary = summary
        self.hostPermissions = hostPermissions
        self.optionalPermissions = optionalPermissions
        self.riskLevel = riskLevel
        self.assessment = assessment
        self.optionalState = optionalState
        self.optionalPluginID = optionalPluginID
        self.onGrantOptional = onGrantOptional
        self.onRevokeOptional = onRevokeOptional
    }

    private var resolvedOptionalState: ExtensionCapabilityCore.OptionalState? {
        if let optionalState { return optionalState }
        guard let assessment else { return nil }
        return ExtensionCapabilityCore.optionalState(
            optional: assessment.optional, granted: nil, declared: assessment.declared)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Permissions")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                riskBadge
            }
            if let assessment {
                capabilitySummary(assessment)
            }
            if summary.capabilities.isEmpty {
                Text("No special permissions")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(summary.capabilities, id: \.id) { capability in
                    row(capability)
                }
            }
            if !optionalPermissions.isEmpty {
                Text("Optional permissions")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
                Text("Optional permissions are never granted automatically; consent is explicit.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                ForEach(optionalPermissions, id: \.id) { capability in
                    optionalRow(capability)
                }
            }
            Text("Host Access")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            if hostPermissions.isEmpty {
                Text("Runs only where its content scripts match")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                ForEach(Array(hostPermissions.prefix(8).enumerated()), id: \.offset) { _, host in
                    HStack(spacing: 6) {
                        Image(systemName: "globe")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(PluginPackageCore.isAllSites(host) ? String(localized: "All websites") : host)
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                }
                if hostPermissions.count > 8 {
                    Text("and \(hostPermissions.count - 8) more")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private var riskBadge: some View {
        Text(riskLabel)
            .font(.system(size: 9.5, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(riskColor.opacity(0.14)))
            .foregroundStyle(riskColor)
    }

    private var riskLabel: String {
        switch riskLevel {
        case .low: String(localized: "Low impact")
        case .medium: String(localized: "Medium impact")
        case .high: String(localized: "High impact")
        }
    }

    private var riskColor: Color {
        switch riskLevel {
        case .low: .green
        case .medium: .orange
        case .high: .red
        }
    }

    @ViewBuilder
    private func capabilitySummary(_ assessment: ExtensionCapabilityCore.Assessment) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if assessment.legacyMode {
                Label("Legacy package (permissions not declared): runtime calls stay allowed for compatibility.",
                      systemImage: "clock.arrow.circlepath")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            if !assessment.unsupported.isEmpty {
                Label("Declared but not supported at runtime: \(assessment.unsupported.joined(separator: ", "))",
                      systemImage: "xmark.octagon")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            if !assessment.optionalUngranted.isEmpty {
                Label("Optional permissions are not granted automatically: \(assessment.optionalUngranted.joined(separator: ", "))",
                      systemImage: "hand.raised")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if !assessment.runtimeEnforced.isEmpty {
                Text("Runtime-enforced permissions: \(assessment.runtimeEnforced.joined(separator: ", "))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func optionalGranted(_ capability: PluginPackageCore.Capability) -> Bool {
        guard let state = resolvedOptionalState else { return false }
        return state.effective.contains { $0.caseInsensitiveCompare(capability.id) == .orderedSame }
    }

    @ViewBuilder
    private func optionalRow(_ capability: PluginPackageCore.Capability) -> some View {
        let granted = optionalGranted(capability)
        let supported = ExtensionCapabilityCore.capability(for: capability.id).supported
        HStack(alignment: .top, spacing: 8) {
            row(capability)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(granted ? String(localized: "Granted") : String(localized: "Not granted"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(granted ? Color.green : Color.secondary)
                    .accessibilityIdentifier("plugin.optional.\(optionalPluginID).\(capability.id).status")
                if supported {
                    if granted {
                        if let onRevokeOptional {
                            Button(String(localized: "Revoke")) { onRevokeOptional(capability.id) }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .accessibilityIdentifier("plugin.optional.\(optionalPluginID).\(capability.id).revoke")
                        }
                    } else if let onGrantOptional {
                        Button(String(localized: "Grant")) { onGrantOptional(capability.id) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            .accessibilityIdentifier("plugin.optional.\(optionalPluginID).\(capability.id).grant")
                    }
                } else {
                    Text(String(localized: "Unsupported"))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ capability: PluginPackageCore.Capability) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "shield.lefthalf.filled")
                .font(.system(size: 10))
                .foregroundStyle(capability.supported ? Color.secondary : Color.orange)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(PluginPermissionText.title(capability.id))
                        .font(.caption)
                    if !capability.supported {
                        Text("Not supported by Desire")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                }
                let detail = PluginPermissionText.detail(capability.id)
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// 本地包安装/更新确认（v0.9.7 件 ①-2）：先看权限，再勾选信任。
struct PluginInstallSheet: View {
    let inspection: MSExInstaller.Inspection
    let onCancel: () -> Void
    let onInstall: () -> Void

    @Environment(\.appAccent) private var appAccent
    @State private var trusted = false

    var body: some View {
        DesireSheetScaffold(
            icon: "shippingbox",
            title: inspection.isUpdate
                ? String(localized: "Update Extension")
                : String(localized: "Install Extension"),
            subtitle: "\(inspection.name) · v\(inspection.version)",
            width: 620,
            height: 600,
            actions: {
                if !inspection.author.isEmpty {
                    Text("by \(inspection.author)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            },
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    DesireSectionCard {
                        PluginPermissionList(
                            summary: inspection.summary,
                            hostPermissions: inspection.hostPermissions,
                            optionalPermissions: inspection.summary.optionalCapabilities,
                            riskLevel: inspection.summary.riskLevel,
                            assessment: inspection.capability)
                    }
                    if inspection.permissionsExpanded && inspection.isUpdate {
                        DesireSheetNotice(
                            kind: .warning,
                            message: String(localized: "This version requests new permissions compared with the installed one."))
                    }
                    DesireSectionCard {
                        packageDetails
                    }
                    Toggle("I trust this package and understand it can read and change data on the sites it matches.",
                           isOn: $trusted)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .keyboardShortcut(.cancelAction)
                    Button(inspection.isUpdate ? "Update" : "Install", action: onInstall)
                        .buttonStyle(.borderedProminent)
                        .disabled(!trusted)
                        .keyboardShortcut(.defaultAction)
                }
            })
        .accessibilityIdentifier("plugin.install.sheet")
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "shippingbox")
                .font(.title2)
                .foregroundStyle(appAccent)
            VStack(alignment: .leading, spacing: 2) {
                Text(inspection.isUpdate ? "Update Extension" : "Install Extension")
                    .font(.headline)
                Text("\(inspection.name) · v\(inspection.version)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !inspection.author.isEmpty {
                Text("by \(inspection.author)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
    }

    private var packageDetails: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Package")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
                Text("Unsigned package. Verify you trust its source.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(inspection.packageHash)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .textSelection(.enabled)
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Cancel", action: onCancel)
                .keyboardShortcut(.cancelAction)
            Button(inspection.isUpdate ? "Update" : "Install", action: onInstall)
                .buttonStyle(.borderedProminent)
                .disabled(!trusted)
                .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }
}

/// 已装插件详情（权限 + 来源 + 完整性），从插件行打开。
struct PluginPermissionSheet: View {
    let plugin: Plugin
    @ObservedObject var store: PluginStore
    let onClose: () -> Void
    @Environment(\.appAccent) private var appAccent
    @State private var permissionMessage: String?

    private var current: Plugin {
        store.plugins.first(where: { $0.id == plugin.id }) ?? plugin
    }

    private var permissions: PluginPackageCore.Permissions {
        .init(declared: current.permissions ?? [],
              hosts: current.hostPermissions ?? [],
              optional: current.optionalPermissions ?? [])
    }

    private var summary: PluginPackageCore.Summary {
        PluginPackageCore.summarize(permissions)
    }

    private var capability: ExtensionCapabilityCore.Assessment {
        ExtensionCapabilityCore.assess(
            declared: current.permissions,
            hosts: current.hostPermissions ?? [],
            optional: current.optionalPermissions ?? [],
            granted: current.grantedOptionalPermissions)
    }

    private var optionalState: ExtensionCapabilityCore.OptionalState {
        ExtensionCapabilityCore.optionalState(
            optional: current.optionalPermissions ?? [],
            granted: current.grantedOptionalPermissions,
            declared: current.permissions)
    }

    private func grant(_ permission: String) {
        switch store.grantOptionalPermissions(current.id, permissions: [permission]) {
        case .success:
            permissionMessage = nil
        case .failure(let error):
            permissionMessage = error.message
        }
    }

    private func revoke(_ permission: String) {
        switch store.revokeOptionalPermissions(current.id, permissions: [permission]) {
        case .success:
            permissionMessage = nil
        case .failure(let error):
            permissionMessage = error.message
        }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: current.toolbarIcon,
            title: current.name,
            subtitle: "v\(current.version)",
            width: 580,
            height: 600,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    DesireSectionCard {
                        PluginPermissionList(
                            summary: summary,
                            hostPermissions: permissions.hosts,
                            optionalPermissions: summary.optionalCapabilities,
                            riskLevel: summary.riskLevel,
                            assessment: capability,
                            optionalState: optionalState,
                            optionalPluginID: current.id.uuidString,
                            onGrantOptional: grant,
                            onRevokeOptional: revoke)
                    }
                    if let permissionMessage {
                        DesireSheetNotice(kind: .warning, message: permissionMessage)
                            .accessibilityIdentifier("plugin.optional.message")
                    }
                    DesireSectionCard {
                        sourceDetails
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button("Done", action: onClose)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            })
        .accessibilityIdentifier("plugin.permission.sheet")
    }

    private var sourceDetails: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Source")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(sourceLabel)
                .font(.caption)
            if let hash = current.packageHash {
                Text(hash)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .textSelection(.enabled)
                if current.sourceKind == "bundled" {
                    Text("Bundled and signed with Desire")
                        .font(.caption2)
                        .foregroundStyle(.green)
                } else {
                    Text(current.signatureVerified == true
                         ? String(localized: "Signature verified")
                         : String(localized: "Not signed"))
                        .font(.caption2)
                        .foregroundStyle(current.signatureVerified == true ? .green : .orange)
                }
            }
        }
    }

    private var sourceLabel: String {
        switch plugin.sourceKind {
        case "builtin": String(localized: "Built in")
        case "bundled": String(localized: "Included with Desire")
        case "catalog": String(localized: "Installed from catalog")
        case "local": String(localized: "Local package")
        default: String(localized: "Hand-written plugin")
        }
    }
}


/// 离屏快照夹具（`extensionoptionalpermissions`）：固定 optional 授予/未授予/不支持三态。
struct ExtensionOptionalPermissionsFixtureView: View {
    let state: ExtensionCapabilityCore.OptionalState
    let assessment: ExtensionCapabilityCore.Assessment

    init() {
        let optional = ["storage", "alarms", "history"]
        state = ExtensionCapabilityCore.optionalState(
            optional: optional, granted: ["storage"], declared: ["tabs"])
        assessment = ExtensionCapabilityCore.assess(
            declared: ["tabs"], hosts: ["https://example.com/*"],
            optional: optional, granted: ["storage"])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "puzzlepiece.extension")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Example Extension · Optional permissions")
                        .font(.headline)
                    Text("Optional permissions are never granted automatically; consent is explicit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            ForEach(["storage", "alarms", "history"], id: \.self) { permission in
                let supported = ExtensionCapabilityCore.capability(for: permission).supported
                let granted = state.effective.contains(permission)
                HStack(spacing: 10) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 11))
                        .foregroundStyle(supported ? Color.secondary : Color.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(permission)
                            .font(.system(size: 11, weight: .medium))
                        Text(PluginPermissionText.detail(permission))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if supported {
                        Text(granted ? String(localized: "Granted") : String(localized: "Not granted"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(granted ? Color.green : Color.secondary)
                        Text(granted ? String(localized: "Revoke") : String(localized: "Grant"))
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(granted ? Color.secondary.opacity(0.15) : Color(nsColor: .controlAccentColor).opacity(0.18)))
                    } else {
                        Text(String(localized: "Unsupported"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 7)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
            }
            Text("Ungranted: \(state.ungranted.joined(separator: ", ")) · stale: \(state.stale.isEmpty ? "none" : state.stale.joined(separator: ", "))")
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("plugin.optional.fixture")
    }
}
