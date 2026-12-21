import SwiftUI

/// XLSX 条件格式编辑 sheet（v0.9.23 ⑦-1）：既有规则（可标记删除）+ 新增规则表单。
/// 写回与刷新由调用方（查看器）负责；这里只收集意图并展示错误。
struct SpreadsheetConditionalSheet: View {
    let sheetName: String
    let rules: [XlsxConditionalCore.Rule]
    var suggestedSqref: String = "A1:A10"
    /// 返回 nil = 已写入；否则错误文案（sheet 保持打开）。
    var onApply: ([XlsxConditionalCore.Rule], [Int]) -> String?
    @Environment(\.dismiss) private var dismiss

    @State private var removing = Set<Int>()
    @State private var kind = "cellIs"
    @State private var sqref = ""
    @State private var operatorName = "greaterThan"
    @State private var value = "80"
    @State private var fillHex = "FFC6EFCE"
    @State private var color = "FF638EC6"
    @State private var colorLow = "FFF8696B"
    @State private var colorMid = "FFFFEB84"
    @State private var colorHigh = "FF63BE7B"
    @State private var iconSetName = "3Arrows"
    @State private var rankText = "10"
    @State private var errorText: String?

    var body: some View {
        DesireSheetScaffold(
            icon: "tablecells.badge.ellipsis",
            title: String(localized: "Conditional Formatting"),
            subtitle: sheetName,
            width: 600,
            height: 540,
            actions: { EmptyView() },
            content: {
                VStack(alignment: .leading, spacing: 10) {
                    if !rules.isEmpty {
                        DesireSectionCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(String(localized: "Existing rules"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 5) {
                                    ForEach(Array(rules.enumerated()), id: \.offset) { index, rule in
                                        HStack(spacing: 6) {
                                            Button {
                                                if removing.contains(index) {
                                                    removing.remove(index)
                                                } else {
                                                    removing.insert(index)
                                                }
                                            } label: {
                                                Image(systemName: removing.contains(index)
                                                      ? "checkmark.circle.fill" : "circle")
                                                    .foregroundStyle(removing.contains(index)
                                                                     ? AnyShapeStyle(.red)
                                                                     : AnyShapeStyle(.secondary))
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel(Text(String(localized: "Mark rule for removal")))
                                            Text(summary(index: index, rule: rule))
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .strikethrough(removing.contains(index))
                                                .lineLimit(2)
                                            Spacer(minLength: 4)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    DesireSectionCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(String(localized: "Add a rule"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                            Picker(String(localized: "Rule type"), selection: $kind) {
                                Text(String(localized: "Cell value")).tag("cellIs")
                                Text(String(localized: "Data bar")).tag("dataBar")
                                Text(String(localized: "Color scale")).tag("colorScale")
                                Text(String(localized: "Icon set")).tag("iconSet")
                                Text(String(localized: "Top 10")).tag("top10")
                            }
                            .labelsHidden()
                            HStack(spacing: 8) {
                                Text(String(localized: "Range"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                TextField("A1:A10", text: $sqref)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                                    .frame(width: 140)
                                switch kind {
                                case "cellIs":
                                    Picker(String(localized: "Operator"), selection: $operatorName) {
                                        Text(">").tag("greaterThan")
                                        Text("≥").tag("greaterThanOrEqual")
                                        Text("<").tag("lessThan")
                                        Text("≤").tag("lessThanOrEqual")
                                        Text("=").tag("equal")
                                    }
                                    .labelsHidden()
                                    .frame(width: 70)
                                    TextField(String(localized: "Value"), text: $value)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 70)
                                    fillField
                                case "top10":
                                    TextField(String(localized: "Rank"), text: $rankText)
                                        .textFieldStyle(.roundedBorder)
                                        .frame(width: 50)
                                    fillField
                                case "dataBar":
                                    colorField(String(localized: "Color hex"), text: $color)
                                case "colorScale":
                                    colorField(String(localized: "Low"), text: $colorLow)
                                    colorField(String(localized: "Mid"), text: $colorMid)
                                    colorField(String(localized: "High"), text: $colorHigh)
                                default:
                                    Picker(String(localized: "Icon set"), selection: $iconSetName) {
                                        Text("3Arrows").tag("3Arrows")
                                        Text("3TrafficLights1").tag("3TrafficLights1")
                                    }
                                    .labelsHidden()
                                    .frame(width: 150)
                                }
                            }
                        }
                    }
                    if let errorText {
                        DesireSheetNotice(kind: .error, message: errorText)
                    }
                }
            },
            footer: {
                HStack(spacing: 8) {
                    Spacer()
                    Button(String(localized: "Cancel")) { dismiss() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button(String(localized: "Apply")) { apply() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            }
        )
        .onAppear { if sqref.isEmpty { sqref = suggestedSqref } }
    }

    private var fillField: some View {
        TextField(String(localized: "Fill hex"), text: $fillHex)
            .textFieldStyle(.roundedBorder)
            .frame(width: 96)
    }

    private func colorField(_ label: String, text: Binding<String>) -> some View {
        TextField(label, text: text)
            .textFieldStyle(.roundedBorder)
            .frame(width: 82)
    }

    private func summary(index: Int, rule: XlsxConditionalCore.Rule) -> String {
        var parts = ["#\(index)", rule.type, rule.sqref]
        if let fill = rule.fill { parts.append("fill \(fill)") }
        if !rule.colors.isEmpty { parts.append(rule.colors.joined(separator: "/")) }
        if let op = rule.operatorName { parts.append(op) }
        return parts.joined(separator: " · ")
    }

    private func apply() {
        errorText = nil
        var adding: [XlsxConditionalCore.Rule] = []
        let trimmed = sqref.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            guard !XlsxConditionalCore.decodeRanges(trimmed).isEmpty else {
                errorText = String(localized: "Use an A1-style range (e.g. A1:A10).")
                return
            }
            let rule: XlsxConditionalCore.Rule?
            switch kind {
            case "cellIs":
                guard !value.trimmingCharacters(in: .whitespaces).isEmpty else {
                    errorText = String(localized: "Enter a comparison value.")
                    return
                }
                rule = XlsxConditionalCore.makeCellIs(sqref: trimmed, operatorName: operatorName,
                                                      value: value, fill: fillHex)
            case "top10":
                let rank = Int(rankText) ?? 10
                guard rank >= 1 else {
                    errorText = String(localized: "Rank must be at least 1.")
                    return
                }
                rule = XlsxConditionalCore.makeTop10(sqref: trimmed, rank: rank, fill: fillHex)
            case "dataBar":
                rule = XlsxConditionalCore.makeDataBar(sqref: trimmed, color: color)
            case "colorScale":
                rule = XlsxConditionalCore.makeColorScale(
                    sqref: trimmed, colors: [colorLow, colorMid, colorHigh],
                    thresholds: [XlsxConditionalCore.Threshold(type: "min"),
                                 XlsxConditionalCore.Threshold(type: "percentile", value: "50"),
                                 XlsxConditionalCore.Threshold(type: "max")])
            default:
                rule = XlsxConditionalCore.makeIconSet(sqref: trimmed, iconSet: iconSetName)
            }
            if let rule { adding.append(rule) }
        }
        if adding.isEmpty && removing.isEmpty {
            errorText = String(localized: "Add a rule or mark an existing rule for removal.")
            return
        }
        if let failure = onApply(adding, Array(removing).sorted()) {
            errorText = failure
        } else {
            dismiss()
        }
    }
}
