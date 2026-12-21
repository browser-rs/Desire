import SwiftUI

struct ElementBlockPanel: View {
    /// 应用强调色（见 AppAccent.swift：Color.accentColor 不可用）。
    @Environment(\.appAccent) private var appAccent: Color
    @ObservedObject var store: ElementBlockStore
    var onStartPicker: () -> Void
    var onClose: () -> Void

    @State private var showAddSheet = false
    @State private var newPattern = ""
    @State private var newCss = ""
    @State private var newXpath = ""
    @State private var hoveredID: UUID?

    var body: some View {
        DesireSheetScaffold(
            icon: "rectangle.slash",
            title: String(localized: "Element Blocker"),
            subtitle: store.rules.isEmpty
                ? String(localized: "Hide distracting page elements with CSS or XPath rules")
                : String(format: String(localized: "%lld blocking rules · this profile only"),
                         Int64(store.rules.count)),
            width: 580,
            height: 580,
            showsFooter: false,
            scrollsContent: false,
            actions: {
                HStack(spacing: 4) {
                    Button(String(localized: "Pick from Page")) {
                        onStartPicker()
                        onClose()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("elementBlock.pick")
                    Button(String(localized: "Add Rule")) { showAddSheet = true }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .accessibilityIdentifier("elementBlock.add")
                    Button(String(localized: "Close"), action: onClose)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .keyboardShortcut(.cancelAction)
                }
            },
            content: {
                if store.rules.isEmpty {
                    DesireSheetEmptyState(
                        symbol: "rectangle.slash",
                        title: String(localized: "No Blocking Rules"),
                        message: String(localized: "Pick an element on a page or add a CSS / XPath rule manually."),
                        actionTitle: String(localized: "Pick from Page"),
                        action: {
                            onStartPicker()
                            onClose()
                        })
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(store.rules) { rule in
                                ruleRow(rule)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            },
            footer: {})
        .sheet(isPresented: $showAddSheet) { addRuleSheet }
    }

    private func ruleRow(_ rule: BlockedElementRule) -> some View {
        let hovered = hoveredID == rule.id
        return HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(appAccent.opacity(0.12))
                Image(systemName: "rectangle.slash")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(appAccent)
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.urlPattern)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text(rule.createdAt.formatted(date: .numeric, time: .shortened))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
                Text(rule.cssSelector)
                    .font(.system(size: 11, design: .monospaced))
                    .lineLimit(2)
                    .textSelection(.enabled)
                if let x = rule.xpath {
                    Text(x)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
            }
            HoverIcon(systemName: "trash",
                      action: { store.remove(id: rule.id) },
                      help: String(localized: "Delete"))
                .foregroundStyle(.red.opacity(0.85))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hovered
                      ? Color.primary.opacity(0.06)
                      : Color(nsColor: .controlBackgroundColor).opacity(0.42))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(hovered ? 0.10 : 0.055), lineWidth: 0.5)
        )
        .onHover { hovering in
            if hovering {
                hoveredID = rule.id
            } else if hoveredID == rule.id {
                hoveredID = nil
            }
        }
        .contextMenu {
            Button(String(localized: "Delete"), role: .destructive) {
                store.remove(id: rule.id)
            }
        }
    }

    private var addRuleSheet: some View {
        DesireSheetScaffold(
            icon: "plus.rectangle.on.rectangle",
            title: String(localized: "Add Blocking Rule"),
            subtitle: String(localized: "Use a host pattern like example.com, or * for all sites."),
            width: 540,
            height: 430,
            actions: {},
            content: {
                VStack(alignment: .leading, spacing: 12) {
                    field(String(localized: "URL Pattern")) {
                        TextField(String(localized: "URL Pattern (e.g. example.com, * for all)"),
                                  text: $newPattern)
                    }
                    field(String(localized: "CSS Selector")) {
                        TextField("CSS Selector", text: $newCss)
                    }
                    field(String(localized: "XPath (optional)")) {
                        TextField("XPath (optional)", text: $newXpath)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { showAddSheet = false }
                        .keyboardShortcut(.cancelAction)
                    Button(String(localized: "Add")) {
                        let pattern = newPattern.trimmingCharacters(in: .whitespaces)
                        let css = newCss.trimmingCharacters(in: .whitespaces)
                        guard !pattern.isEmpty, !css.isEmpty else { return }
                        let xpath = newXpath.trimmingCharacters(in: .whitespaces)
                        store.add(cssSelector: css, xpath: xpath.isEmpty ? nil : xpath,
                                  urlPattern: pattern)
                        newPattern = ""
                        newCss = ""
                        newXpath = ""
                        showAddSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(newPattern.trimmingCharacters(in: .whitespaces).isEmpty
                              || newCss.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            })
    }

    @ViewBuilder
    private func field<Content: View>(_ label: String,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            content()
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
        }
    }
}

#Preview {
    ElementBlockPanel(store: ElementBlockStore(), onStartPicker: {}, onClose: {})
}
