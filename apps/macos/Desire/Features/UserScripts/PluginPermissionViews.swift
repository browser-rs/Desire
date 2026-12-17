import SwiftUI

/// 权限清单（安装确认页与已装插件详情共用，v0.9.7 件 ①-2）。
struct PluginPermissionList: View {
    let summary: PluginPackageCore.Summary
    let hostPermissions: [String]
    let optionalPermissions: [PluginPackageCore.Capability]
    let riskLevel: PluginPackageCore.Risk
    var assessment: ExtensionCapabilityCore.Assessment? = nil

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
                ForEach(optionalPermissions, id: \.id) { capability in
                    row(capability)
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
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PluginPermissionList(
                        summary: inspection.summary,
                        hostPermissions: inspection.hostPermissions,
                        optionalPermissions: inspection.summary.optionalCapabilities,
                        riskLevel: inspection.summary.riskLevel,
                        assessment: inspection.capability)
                    if inspection.permissionsExpanded && inspection.isUpdate {
                        Label("This version requests new permissions compared with the installed one.",
                              systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Divider()
                    packageDetails
                    Toggle("I trust this package and understand it can read and change data on the sites it matches.",
                           isOn: $trusted)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                }
                .padding(16)
            }
            Divider()
            footer
        }
        .frame(width: 560, height: 520)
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
    let onClose: () -> Void
    @Environment(\.appAccent) private var appAccent

    private var permissions: PluginPackageCore.Permissions {
        .init(declared: plugin.permissions ?? [],
              hosts: plugin.hostPermissions ?? [],
              optional: plugin.optionalPermissions ?? [])
    }

    private var summary: PluginPackageCore.Summary {
        PluginPackageCore.summarize(permissions)
    }

    private var capability: ExtensionCapabilityCore.Assessment {
        ExtensionCapabilityCore.assess(
            declared: plugin.permissions,
            hosts: plugin.hostPermissions ?? [],
            optional: plugin.optionalPermissions ?? [])
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: plugin.toolbarIcon)
                    .font(.title2)
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(plugin.name).font(.headline)
                    Text("v\(plugin.version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PluginPermissionList(
                        summary: summary,
                        hostPermissions: permissions.hosts,
                        optionalPermissions: summary.optionalCapabilities,
                        riskLevel: summary.riskLevel,
                        assessment: capability)
                    Divider()
                    sourceDetails
                }
                .padding(16)
            }
            Divider()
            HStack {
                Spacer()
                Button("Done", action: onClose)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 500, height: 480)
    }

    private var sourceDetails: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Source")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(sourceLabel)
                .font(.caption)
            if let hash = plugin.packageHash {
                Text(hash)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .textSelection(.enabled)
                if plugin.sourceKind == "bundled" {
                    Text("Bundled and signed with Desire")
                        .font(.caption2)
                        .foregroundStyle(.green)
                } else {
                    Text(plugin.signatureVerified == true
                         ? String(localized: "Signature verified")
                         : String(localized: "Not signed"))
                        .font(.caption2)
                        .foregroundStyle(plugin.signatureVerified == true ? .green : .orange)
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
