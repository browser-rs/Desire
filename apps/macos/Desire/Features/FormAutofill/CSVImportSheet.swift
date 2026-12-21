import SwiftUI

/// 迁移 CSV 的预览/确认（v0.9.15 ①-1）。
///
/// 支付卡只显示脱敏号；地址只显示摘要。解析/校验在 Store 前的纯逻辑里，
/// 本视图不把完整卡号放进任何 Text/AX 元素。
struct CSVImportSheet: View {
    enum Kind: String, Identifiable {
        case paymentCards
        case addresses

        var id: String { rawValue }
        var title: String {
            switch self {
            case .paymentCards: String(localized: "Import Payment Cards")
            case .addresses: String(localized: "Import Addresses")
            }
        }
    }

    struct Request: Identifiable {
        let id = UUID()
        let kind: Kind
        let url: URL
    }

    let request: Request
    @Environment(\.dismiss) private var dismiss
    @State private var cardPreview: PaymentCardImportCore.Preview?
    @State private var addressPreview: AddressProfileImportCore.Preview?
    @State private var errorText: String?
    @State private var imported = false
    @State private var busy = false

    var body: some View {
        DesireSheetScaffold(
            icon: request.kind == .paymentCards ? "creditcard" : "mappin.and.ellipse",
            title: request.kind.title,
            subtitle: request.url.lastPathComponent,
            width: 560,
            height: 440,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                    DesireSectionCard(padding: 12) {
                        preview
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let issues, !issues.isEmpty {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(String(localized: "Skipped rows"))
                                    .font(.system(size: 11, weight: .semibold))
                                ForEach(Array(issues.prefix(6).enumerated()), id: \.offset) { _, issue in
                                    Text("Line \(issue.line): \(issue.reason)")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.orange)
                                }
                                if issues.count > 6 {
                                    Text(String(localized: "…and \(issues.count - 6) more"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            },
            footer: {
                HStack {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(imported ? String(localized: "Done") : String(localized: "Import")) {
                        imported ? dismiss() : runImport()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(busy || (!imported && validCount == 0))
                }
            }
        )
        .task { loadPreview() }
    }

    @ViewBuilder
    private var preview: some View {
        if let cardPreview {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "\(cardPreview.cards.count) valid card(s) · \(cardPreview.duplicateCount) duplicate(s)"))
                    .font(.system(size: 12, weight: .medium))
                ForEach(Array(cardPreview.cards.prefix(5).enumerated()), id: \.offset) { _, card in
                    Text("\(card.brand) \(card.redactedNumber) · \(card.holder) · \(String(format: "%02d/%02d", card.month, card.year % 100))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                if cardPreview.ignoredCVVCount > 0 {
                    Text(String(localized: "CVV columns were ignored."))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
        } else if let addressPreview {
            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "\(addressPreview.records.count) valid profile(s) · \(addressPreview.duplicateCount) duplicate(s)"))
                    .font(.system(size: 12, weight: .medium))
                ForEach(Array(addressPreview.records.prefix(5).enumerated()), id: \.offset) { _, record in
                    Text([record.label, "\(record.givenName) \(record.familyName)",
                          record.email].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } else {
            ProgressView()
                .controlSize(.small)
        }
    }

    private var issues: [(line: Int, reason: String)]? {
        if let cardPreview { return cardPreview.issues.map { ($0.line, $0.reason) } }
        if let addressPreview { return addressPreview.issues.map { ($0.line, $0.reason) } }
        return nil
    }

    private var validCount: Int {
        cardPreview?.cards.count ?? addressPreview?.records.count ?? 0
    }

    private func loadPreview() {
        do {
            let text = try String(contentsOf: request.url, encoding: .utf8)
            let table = try CSVTableCore.parse(text)
            switch request.kind {
            case .paymentCards:
                cardPreview = PaymentCardImportCore.preview(table)
            case .addresses:
                addressPreview = AddressProfileImportCore.preview(table)
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func runImport() {
        busy = true
        defer { busy = false }
        do {
            switch request.kind {
            case .paymentCards:
                _ = try PaymentCardStore.shared.importCSV(from: request.url)
            case .addresses:
                guard let store = AppState.live?.formAutofillStore else {
                    errorText = String(localized: "Autofill is not ready.")
                    return
                }
                _ = try store.importCSV(from: request.url)
            }
            imported = true
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}
