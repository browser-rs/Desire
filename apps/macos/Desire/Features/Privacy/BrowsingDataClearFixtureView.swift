import Foundation
import SwiftUI

/// 离屏快照夹具（v0.9.45 B-16，`browsingdataclear`）：固定 Scope picker 与
/// 确认状态；数据在 init 备好，不访问 Store、真实偏好或网络。
struct BrowsingDataClearFixtureView: View {
    static let profileID = UUID(uuidString: "B1600001-0000-4000-8000-000000000001")
        ?? UUID()
    static let sharedWebAppID = UUID(uuidString: "B1600001-0000-4000-8000-000000000002")
        ?? UUID()

    private let scopeTitle = "Work profile"
    private let sharedWebAppTitle = "Team Chat"
    private let selectedTypes: [String]

    init() {
        selectedTypes = [
            String(localized: "Cookies"),
            String(localized: "Cache"),
            String(localized: "Local Storage"),
            String(localized: "Browsing History"),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "trash")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Clear Browsing Data"))
                        .font(.headline)
                    Text(String(localized: "Pick what to remove. This action cannot be undone."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Cancel")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 8) {
                scopeRow(title: scopeTitle, icon: "person.crop.circle", isPicker: true)
                Divider()
                HStack {
                    Image(systemName: "clock")
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                    Text(String(localized: "Time Range"))
                    Spacer()
                    Text(String(localized: "All Time"))
                        .foregroundStyle(.secondary)
                }
                Divider()
                ForEach(selectedTypes, id: \.self) { label in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.square.fill")
                            .foregroundStyle(.tint)
                        Text(label)
                        Spacer()
                    }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(Color.secondary.opacity(0.12), lineWidth: 0.5))

            VStack(alignment: .leading, spacing: 6) {
                Text(String(format: String(localized: "Clear %@"), scopeTitle))
                    .font(.system(size: 13, weight: .semibold))
                Text(String(localized: "Selected browsing data will be cleared. This action cannot be undone."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(selectedTypes.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(Color.red.opacity(0.06)))

            VStack(alignment: .leading, spacing: 6) {
                scopeRow(title: sharedWebAppTitle, icon: "macwindow")
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(String(localized: "This Web App shares the Default session; clearing it also removes Default session data."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                    Text(String(localized: "History is not kept separately for this scope."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .foregroundStyle(.orange)
                    Text(String(localized: "Web data clear timed out; some data may still be removing"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(Color.secondary.opacity(0.05)))

            HStack {
                Spacer()
                Button(String(localized: "Clear Now")) {}
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.red.opacity(0.14)))
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
        .frame(width: 720, height: 560, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("privacy.clear.fixture")
    }

    private func scopeRow(title: String, icon: String, isPicker: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(String(localized: "Scope"))
            Spacer()
            if isPicker {
                Picker("", selection: .constant(BrowsingDataClearCore.Scope.profile(Self.profileID))) {
                    Text(String(localized: "Default"))
                        .tag(BrowsingDataClearCore.Scope.defaultStore)
                    Text(verbatim: title)
                        .tag(BrowsingDataClearCore.Scope.profile(Self.profileID))
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .accessibilityIdentifier("privacy.clear.scope")
            } else {
                Text(verbatim: title)
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5)
                        .fill(Color(nsColor: .controlBackgroundColor)))
            }
        }
    }
}
