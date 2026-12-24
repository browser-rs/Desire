import AppKit
import SwiftUI

/// DPP 发布者信任与版本钉住管理 Sheet（v0.9.49 F-20）。
struct DPPPublisherTrustSheet: View {
    @ObservedObject private var trustStore = DPPAdapterTrustStore.shared
    @ObservedObject private var adapters = DPPAdapterStore.shared
    @ObservedObject private var prefs = DPPAdapterUpdatePrefsStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var fingerprint = ""
    @State private var label = ""
    @State private var errorText: String?
    @State private var notice: String?
    // v0.9.53 F-24：本机 DPP 签名密钥（公钥/指纹只读展示；私钥永不显示）。
    @State private var mySigningFingerprint: String?
    @State private var mySigningPublicKey: String?
    @State private var signingBusy = false

    private var keyRows: [(String, DPPAdapterTrustStore.KeyRecord)] {
        trustStore.keys.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 }
    }

    private var pinRows: [(name: String, installed: Int?, pinned: Int?)] {
        var names = Set(adapters.adapters.map(\.name))
        names.formUnion(trustStore.pins.keys)
        return names.sorted().map { name in
            let installed = adapters.adapters.first(where: { $0.name == name })?.version
            return (name, installed, trustStore.pinnedVersion(adapter: name))
        }
    }

    private var ignoredRows: [(name: String, entry: DPPAdapterUpdatePrefsCore.IgnoreEntry)] {
        prefs.prefs.ignored.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 }
    }

    var body: some View {
        DesireSheetScaffold(
            icon: "lock.shield",
            title: String(localized: "Publisher Trust & Version Pins"),
            subtitle: String(localized: "Trusted public-key fingerprints verify remote adapter packages; version pins set the minimum version URL updates may install. These controls never change package contents or bypass signature checks."),
            width: 680,
            height: 640,
            actions: {
                Button(String(localized: "Close")) { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let notice { DesireSheetNotice(kind: .success, message: notice) }
                    if let errorText { DesireSheetNotice(kind: .error, message: errorText) }
                    mySigningKeyCard
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Trusted Publisher Keys"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            if keyRows.isEmpty {
                                Text(String(localized: "No publisher keys trusted yet."))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            } else {
                                ForEach(keyRows, id: \.0) { fp, record in
                                    HStack(spacing: 8) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(record.label.isEmpty ? String(localized: "Unnamed key") : record.label)
                                                .font(.system(size: 11.5, weight: .medium))
                                            Text(fp)
                                                .font(.system(size: 9.5, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                                .textSelection(.enabled)
                                        }
                                        Spacer()
                                        Button(String(localized: "Revoke"), role: .destructive) {
                                            confirmRevoke(fp)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .accessibilityIdentifier("dpp.trust.revoke.\(fp)")
                                    }
                                    .padding(.vertical, 3)
                                }
                            }
                        }
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Trust a Fingerprint"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            TextField("sha256:…", text: $fingerprint)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .accessibilityIdentifier("dpp.trust.fingerprint")
                            TextField(String(localized: "Label (optional)"), text: $label)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .accessibilityIdentifier("dpp.trust.label")
                            HStack {
                                Spacer()
                                Button(String(localized: "Trust…")) { trustFingerprint() }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .accessibilityIdentifier("dpp.trust.add")
                            }
                        }
                    }
                    DesireSectionCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(String(localized: "Version Pins"))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            if pinRows.isEmpty {
                                Text(String(localized: "No adapters available."))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            } else {
                                ForEach(pinRows, id: \.name) { row in
                                    HStack(spacing: 8) {
                                        Text(row.name)
                                            .font(.system(size: 11.5, weight: .medium))
                                        Text(row.installed.map { String(format: String(localized: "installed v%lld"), Int64($0)) } ?? String(localized: "unversioned"))
                                            .font(.system(size: 10))
                                            .foregroundStyle(.tertiary)
                                        if let pinned = row.pinned {
                                            Text(String(format: String(localized: "minimum v%lld"), Int64(pinned)))
                                                .font(.system(size: 9.5, weight: .semibold))
                                                .foregroundStyle(.orange)
                                                .padding(.horizontal, 5).padding(.vertical, 1)
                                                .background(Capsule().fill(Color.orange.opacity(0.12)))
                                        }
                                        Spacer()
                                        if let installed = row.installed, row.pinned != installed {
                                            Button(String(format: String(localized: "Pin v%lld"), Int64(installed))) {
                                                trustStore.pin(adapter: row.name, version: installed)
                                                notice = String(format: String(localized: "Pinned %@ minimum version to v%lld."), row.name, Int64(installed))
                                                errorText = nil
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                            .accessibilityIdentifier("dpp.pin.set.\(row.name)")
                                        }
                                        if row.pinned != nil {
                                            Button(String(localized: "Unpin")) {
                                                trustStore.unpin(adapter: row.name)
                                                notice = String(format: String(localized: "Removed the version pin for %@."), row.name)
                                                errorText = nil
                                            }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                            .accessibilityIdentifier("dpp.pin.unpin.\(row.name)")
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                    if !ignoredRows.isEmpty {
                        DesireSectionCard {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(String(localized: "Ignored Updates"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                ForEach(ignoredRows, id: \.name) { name, entry in
                                    HStack(spacing: 8) {
                                        Text(name).font(.system(size: 11.5, weight: .medium))
                                        Text(String(entry.digest.prefix(12)))
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                        if let version = entry.version {
                                            Text("v\(version)").font(.system(size: 9.5)).foregroundStyle(.tertiary)
                                        }
                                        Spacer()
                                        Button(String(localized: "Show Again")) {
                                            prefs.clear(name: name)
                                            notice = String(format: String(localized: "Updates for %@ are no longer ignored."), name)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                        .accessibilityIdentifier("dpp.ignore.clear.\(name)")
                                    }
                                }
                            }
                        }
                    }
                }
            },
            footer: { HStack { Spacer() } }
        )
        .accessibilityIdentifier("dpp.trust.sheet")
        .onAppear { loadMySigningKey() }
    }

    // MARK: - My Signing Key (v0.9.53 F-24)

    private var mySigningKeyCard: some View {
        DesireSectionCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "My Signing Key"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                if let fp = mySigningFingerprint {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fp)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                                .accessibilityIdentifier("dpp.mySigning.fingerprint")
                            if let pub = mySigningPublicKey {
                                Text(pub)
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)
                            }
                        }
                        Spacer()
                        Button(String(localized: "Copy Fingerprint")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(fp, forType: .string)
                            notice = String(localized: "Copied signing key fingerprint.")
                            errorText = nil
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("dpp.mySigning.copyFingerprint")
                        if let pub = mySigningPublicKey {
                            Button(String(localized: "Copy Public Key")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(pub, forType: .string)
                                notice = String(localized: "Copied signing public key.")
                                errorText = nil
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("dpp.mySigning.copyPublicKey")
                        }
                        Button(String(localized: "Rotate Key…")) { confirmRotateSigningKey() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(signingBusy)
                            .accessibilityIdentifier("dpp.mySigning.rotate")
                    }
                } else {
                    HStack(spacing: 8) {
                        Text(String(localized: "No signing key on this Mac yet."))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Button(String(localized: "Create Key")) { createSigningKey() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(signingBusy)
                            .accessibilityIdentifier("dpp.mySigning.create")
                    }
                }
                Text(String(localized: "Stored in this Mac's secure vault; the private key is never shown, exported, synced or backed up. New fingerprints are trusted locally as “This Mac”."))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func loadMySigningKey() {
        Task { @MainActor in
            if let info = await AppSecretsVault.shared.dppSigningPublicKeyInfo() {
                mySigningFingerprint = info.fingerprint
                mySigningPublicKey = info.publicKeyBase64
            } else {
                mySigningFingerprint = nil
                mySigningPublicKey = nil
            }
        }
    }

    private func createSigningKey() {
        signingBusy = true
        Task { @MainActor in
            defer { signingBusy = false }
            guard let info = await AppSecretsVault.shared.ensureDPPSigningKey() else {
                errorText = String(localized: "Could not create the signing key.")
                notice = nil
                return
            }
            mySigningFingerprint = info.fingerprint
            mySigningPublicKey = info.publicKeyBase64
            errorText = nil
            notice = String(localized: "Created this Mac's signing key.")
        }
    }

    private func confirmRotateSigningKey() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Rotate this Mac's signing key?")
        alert.informativeText = String(localized: "A new fingerprint is created and trusted locally. The old fingerprint stays trusted until you revoke it; packages signed with the old key keep verifying while it is trusted.")
        alert.addButton(withTitle: String(localized: "Rotate"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        signingBusy = true
        Task { @MainActor in
            defer { signingBusy = false }
            guard let result = await AppSecretsVault.shared.rotateDPPSigningKey() else {
                errorText = String(localized: "Could not rotate the signing key.")
                notice = nil
                return
            }
            mySigningFingerprint = result.info.fingerprint
            mySigningPublicKey = result.info.publicKeyBase64
            errorText = nil
            notice = String(localized: "Rotated this Mac's signing key. The new fingerprint is trusted locally.")
        }
    }

    private func trustFingerprint() {
        let raw = fingerprint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pattern = #"^sha256:[0-9a-f]{64}$"#
        guard raw.range(of: pattern, options: .regularExpression) != nil else {
            errorText = String(localized: "Enter a fingerprint as sha256: followed by 64 lowercase hex characters.")
            notice = nil
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Trust this publisher key?")
        alert.informativeText = raw + "\n\n" + String(localized: "Remote adapter packages signed by this key will be accepted after the usual preview and confirmation. Revoke it here at any time.")
        alert.addButton(withTitle: String(localized: "Trust"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let cleanLabel = String(label.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        trustStore.trust(fingerprint: raw, label: cleanLabel)
        fingerprint = ""
        label = ""
        errorText = nil
        notice = String(localized: "Trusted publisher key.")
    }

    private func confirmRevoke(_ fp: String) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Revoke this publisher key?")
        alert.informativeText = String(localized: "Future remote updates signed by this key will be rejected until trusted again. Installed adapters are not removed.")
        alert.addButton(withTitle: String(localized: "Revoke"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        trustStore.revoke(fingerprint: fp)
        errorText = nil
        notice = String(localized: "Revoked publisher key.")
    }
}
