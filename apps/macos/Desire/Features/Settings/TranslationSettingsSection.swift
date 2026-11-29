import SwiftUI

/// 设置 ▸ 翻译（v0.8.64 批 1）：**术语表**编辑器——"原文 → 固定译法"的
/// 结构化对照表（全局 + 可选站点作用域），双语翻译时并入 system 的
/// Glossary 段。数据源 = `TranslationGlossaryStore`（唯一写入口）；与
/// v0.8.8 的记忆通道（`category=translation` 记忆事实）并存，两条入口的
/// 行都会注入（专用表在前）。
struct TranslationSettingsSection: View {
    @ObservedObject private var store = TranslationGlossaryStore.shared
    @State private var draftTerm = ""
    @State private var draftTranslation = ""
    @State private var draftHost = ""
    @State private var packStatus: SystemTextTranslationService.PackAvailability?
    @State private var targetLanguage = TranslationTargetPreference.current
    /// 下载按钮用 en → 目标 这一对（系统弹窗会同时处理反向）。
    private var enTarget: String {
        let fixed = TranslationTargetPreference.fixedIdentifier
        let preferred = Locale.preferredLanguages.first ?? "en"
        let target = fixed ?? preferred
        return target.lowercased().hasPrefix("en") ? "zh-Hans" : target
    }
    private var packStatusText: String {
        switch packStatus {
        case .installed:
            return String(localized: "On-device languages are installed — translation works offline.")
        case .downloadable:
            return String(localized: "A one-time system download is needed before on-device translation can run.")
        case .unsupported:
            return String(localized: "This language pair is not supported on-device; AI translation still works.")
        case nil:
            return String(localized: "Checking…")
        }
    }
    private func refreshPackStatus() async {
        packStatus = await SystemTextTranslationService.shared
            .packAvailability(source: "en", target: enTarget)
    }

    var body: some View {
        SettingsContainer {
            SettingsSection(
                title: String(localized: "Translation Engine"),
                subtitle: String(localized: "On-device uses Apple Translation: free, offline, page text never leaves this Mac. AI translation uses your model profile and can read the glossary/context; use it when the language pair is unsupported or quality matters."),
                icon: "cpu"
            ) {
                SettingsRow(String(localized: "Default engine"), systemImage: "gearshape") {
                    Picker("", selection: Binding(
                        get: { TranslationEnginePreference.current },
                        set: { TranslationEnginePreference.set($0) }
                    )) {
                        Text(String(localized: "On-device"))
                            .tag(TranslationEnginePreference.system)
                        Text(String(localized: "AI"))
                            .tag(TranslationEnginePreference.ai)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 220)
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "On-device languages"),
                    subtitle: packStatusText,
                    systemImage: "arrow.down.circle"
                ) {
                    if packStatus == .downloadable {
                        SettingsCapsuleButton(String(localized: "Download…")) {
                            Task {
                                try? await SystemTextTranslationService.shared
                                    .prepareLanguagePack(source: "en",
                                                         target: enTarget)
                                await refreshPackStatus()
                            }
                        }
                    } else if packStatus == .installed {
                        StatusPill(text: String(localized: "Installed"), kind: .success)
                    } else if packStatus == .unsupported {
                        StatusPill(text: String(localized: "Not supported"), kind: .warning)
                    }
                }
                SettingsRowDivider()
                SettingsRow(
                    String(localized: "Target language"),
                    subtitle: String(localized: "Follows the system language; pages already in that language are translated to English (same rule as Reader)."),
                    systemImage: "globe"
                ) {
                    Picker("", selection: $targetLanguage) {
                        Text(String(localized: "System")).tag("system")
                        Text(String(localized: "Simplified Chinese")).tag("zh-Hans")
                        Text(String(localized: "Traditional Chinese")).tag("zh-Hant")
                        Text(String(localized: "English")).tag("en")
                        Text(String(localized: "Japanese")).tag("ja")
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }
            }

            SettingsSection(
                title: String(localized: "Translation Glossary"),
                subtitle: String(localized: "Pin fixed renderings for names, product and domain terms so machine translation keeps them intact."),
                icon: "character.book.closed"
            ) {
                addRow
                if !store.entries.isEmpty {
                    SettingsRowDivider()
                }
                ForEach(store.entries) { entry in
                    entryRow(entry)
                    if entry.id != store.entries.last?.id {
                        SettingsRowDivider()
                    }
                }
                if store.entries.isEmpty {
                    SettingsRowDivider()
                    SettingsRow(String(localized: "No glossary entries yet"),
                                subtitle: String(localized: "Add a term above; it is applied to every bilingual translation."),
                                systemImage: "text.badge.plus") {
                        EmptyView()
                    }
                }
            }

            SettingsSection(
                title: String(localized: "Scope"),
                subtitle: String(localized: "Leave the site field empty to apply everywhere, or enter a host like example.com to pin it to that site (subdomains included). The older memory-based entries (category = translation) keep working alongside this table."),
                icon: "globe"
            ) {
                SettingsRow(String(localized: "Also via memory"),
                            subtitle: String(localized: "Memory facts categorized as translation still inject as glossary lines — no need to migrate them."),
                            systemImage: "tray.full") {
                    EmptyView()
                }
            }
        }
        .task { await refreshPackStatus() }
        .onChange(of: targetLanguage) { _, value in
            TranslationTargetPreference.set(value)
            Task { await refreshPackStatus() }
        }
    }

    // MARK: - 添加表单

    private var canAdd: Bool {
        !draftTerm.trimmingCharacters(in: .whitespaces).isEmpty
            && !draftTranslation.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var addRow: some View {
        HStack(spacing: 8) {
            TextField(
                String(localized: "Glossary Term"),
                text: $draftTerm,
                prompt: Text(String(localized: "Original term")))
                .textFieldStyle(.roundedBorder)
            Text("→")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            TextField(
                String(localized: "Translation"),
                text: $draftTranslation,
                prompt: Text(String(localized: "Fixed rendering")))
                .textFieldStyle(.roundedBorder)
            TextField(
                String(localized: "Site (optional)"),
                text: $draftHost,
                prompt: Text(String(localized: "All sites")))
                .textFieldStyle(.roundedBorder)
                .frame(width: 130)
            SettingsCapsuleButton(
                String(localized: "Add"),
                isDisabled: !canAdd
            ) {
                store.add(TranslationGlossary.Entry(
                    term: draftTerm,
                    translation: draftTranslation,
                    host: draftHost.isEmpty ? nil : draftHost))
                draftTerm = ""
                draftTranslation = ""
                draftHost = ""
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - 条目行

    private func entryRow(_ entry: TranslationGlossary.Entry) -> some View {
        SettingsRow(entry.term,
                    subtitle: "→ " + entry.translation,
                    systemImage: entry.host == nil ? "globe" : "globe.asia.australia") {
            HStack(spacing: 8) {
                if let host = entry.host {
                    Text(host)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                        .foregroundStyle(.secondary)
                }
                Button {
                    if let idx = store.entries.firstIndex(where: { $0.id == entry.id }) {
                        store.remove(at: IndexSet(integer: idx))
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Remove entry"))
            }
        }
    }
}
