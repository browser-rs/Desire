import AppKit
import SwiftUI

/// 设置 → General：命令行工具安装与本地控制开关（v0.9.47 B-21）。
struct CLIControlSettingsSection: View {
    @ObservedObject private var service = CLIControlService.shared
    @State private var installedLink: String?
    @State private var note: String?
    @State private var activeAlert: CLIAlert?

    private enum CLIAlert: Identifiable {
        case enable
        case replace
        case error(String)

        var id: String {
            switch self {
            case .enable: return "enable"
            case .replace: return "replace"
            case .error(let message): return "error-\(message)"
            }
        }
    }

    private var defaultDirectory: URL {
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent(".local/bin", isDirectory: true)
    }

    private var helperURL: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/desire", isDirectory: false)
    }

    var body: some View {
        SettingsSection(
            title: "Command Line",
            subtitle: "Optional terminal helper and an explicit opt-in local control socket.",
            icon: "terminal"
        ) {
            SettingsRow(
                "Command-line tool",
                subtitle: installedLink.map { String(format: String(localized: "Installed at %@"), $0) }
                    ?? String(localized: "Install a symlink in ~/.local/bin so Terminal can run desire."),
                systemImage: "terminal"
            ) {
                Button(installedLink == nil ? String(localized: "Install…") : String(localized: "Repair…")) {
                    install(force: false)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!FileManager.default.isExecutableFile(atPath: helperURL.path))
                .accessibilityIdentifier("cli.install")
            }
            SettingsRowDivider()
            SettingsToggleRow(
                "Local Control",
                subtitle: "Allow local processes with this Mac account to list tabs and navigate. No page text, files, agent actions, or raw bridge endpoints are exposed.",
                systemImage: "lock.shield",
                isOn: Binding(
                    get: { service.enabled },
                    set: { on in
                        if on { activeAlert = .enable } else { _ = service.setEnabled(false); note = nil }
                    }
                )
            )
            SettingsRowDivider()
            SettingsActionRow(
                "Local Control Token",
                subtitle: service.enabled
                    ? "Rotate the token to revoke access from already-installed scripts."
                    : "Enable local control first.",
                systemImage: "key",
                buttonTitle: String(localized: "Rotate Token"),
                isDisabled: !service.enabled
            ) {
                if service.rotateToken() {
                    note = String(localized: "Token rotated. Existing clients need the new token.")
                } else {
                    activeAlert = .error(service.lastError ?? String(localized: "Could not rotate the token."))
                }
            }
            if let message = service.lastError ?? note {
                SettingsRowDivider()
                SettingsRow("Status", subtitle: message, systemImage: "info.circle") {
                    EmptyView()
                }
            }
        }
        .onAppear(perform: refreshInstallState)
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .enable:
                return Alert(
                    title: Text("Enable Local Control?"),
                    message: Text("Any process running as this Mac user can then list your tabs and navigate them through a local socket. Page content, files, agent actions, and bridge endpoints stay unavailable. You can turn this off at any time."),
                    primaryButton: .default(Text("Enable")) {
                        if !service.setEnabled(true) {
                            activeAlert = .error(service.lastError ?? String(localized: "Could not enable local control."))
                        }
                    },
                    secondaryButton: .cancel())
            case .replace:
                return Alert(
                    title: Text("Replace Existing File?"),
                    message: Text(defaultDirectory.appendingPathComponent("desire").path),
                    primaryButton: .default(Text("Replace")) { install(force: true) },
                    secondaryButton: .cancel())
            case .error(let message):
                return Alert(
                    title: Text("Command Line"),
                    message: Text(message),
                    dismissButton: .default(Text("OK")))
            }
        }
    }

    private func refreshInstallState() {
        let link = defaultDirectory.appendingPathComponent("desire")
        guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) else {
            installedLink = nil
            return
        }
        let resolved = URL(fileURLWithPath: destination, relativeTo: link.deletingLastPathComponent())
            .standardizedFileURL
        let target = helperURL.resolvingSymlinksInPath().standardizedFileURL
        installedLink = resolved.path == target.path ? link.path : nil
    }

    private func install(force: Bool) {
        let cliURL = helperURL
        do {
            let link = try CLIContractCore.installSymlink(
                cliURL: cliURL, directory: defaultDirectory, force: force)
            installedLink = link.path
            note = String(localized: "Installed. Add ~/.local/bin to PATH if Terminal cannot find desire.")
        } catch let failure as CLIContractCore.Failure {
            if case .installConflict = failure {
                activeAlert = .replace
            } else {
                activeAlert = .error(CLIContractCore.message(for: failure))
            }
        } catch {
            activeAlert = .error(error.localizedDescription)
        }
    }
}
