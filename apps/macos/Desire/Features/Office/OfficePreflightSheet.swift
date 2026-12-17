import AppKit
import SwiftUI

/// 办公文件打开前兼容预检 Sheet（v0.9.36 O-09）：只读，不改文件。
struct OfficePreflightSheet: View {
    var onClose: () -> Void = {}
    @Environment(\.appAccent) private var appAccent
    @State private var path: String
    @State private var report: [String: Any]?

    init(initialPath: String = "", onClose: @escaping () -> Void = {}) {
        self.onClose = onClose
        _path = State(initialValue: initialPath)
        _report = State(initialValue: nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.badge.gearshape")
                    .foregroundStyle(appAccent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Compatibility"))
                        .font(.headline)
                    Text(String(localized: "Read-only preflight: see which structures can be edited, preserved or only read"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) { onClose() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            HStack(spacing: 6) {
                TextField(String(localized: "File path"), text: $path)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5, design: .monospaced))
                Button(String(localized: "Check")) { run() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            if let report {
                if (report["ok"] as? Bool) == false {
                    Text(String(localized: "Preflight failed: \((report["code"] as? String) ?? "failed")"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.orange)
                } else {
                    Text(String(localized: "Edit level: \((report["editLevel"] as? String) ?? "unknown") · \((report["summary"] as? String) ?? "")"))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array((report["features"] as? [[String: Any]] ?? []).enumerated()),
                                    id: \.offset) { _, item in
                                HStack(alignment: .top, spacing: 8) {
                                    Text((item["status"] as? String) ?? "")
                                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle((item["status"] as? String) == "read-only"
                                                         || (item["status"] as? String) == "limited" ? .orange : .secondary)
                                        .frame(width: 74, alignment: .leading)
                                    Text((item["title"] as? String) ?? "")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .frame(width: 140, alignment: .leading)
                                    Text((item["detail"] as? String) ?? "")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                    Spacer(minLength: 0)
                                }
                                .padding(5)
                                .background(RoundedRectangle(cornerRadius: 5)
                                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
                            }
                        }
                    }
                    .frame(maxHeight: 280)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: 680, height: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { if !path.isEmpty && report == nil { run() } }
        .accessibilityIdentifier("office.preflight.sheet")
    }

    private func run() {
        guard !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        report = OfficePreflightService.inspect(path: path)
    }
}

/// 离屏快照夹具（`officepreflight`）：固定特性报告。
struct OfficePreflightFixtureView: View {
    let report: OfficePreflightCore.Report

    init() {
        report = OfficePreflightCore.assess(OfficePreflightCore.Input(
            kind: "docx",
            partNames: ["word/document.xml", "word/commentsExtended.xml",
                        "word/embeddings/oleObject1.bin", "word/vbaProject.bin"],
            xmlByPart: [
                "word/document.xml": "<w:document><w:body><w:sdt><w:sdtPr/></w:sdt><w:ins w:id=\"1\"><w:r><w:t>x</w:t></w:r></w:ins></w:body></w:document>",
            ],
            totalBytes: 180_000))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.badge.gearshape")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Compatibility"))
                        .font(.headline)
                    Text(report.kind.uppercased())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(report.editLevel) · \(report.summary)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(report.features.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 8) {
                    Text(item.status.rawValue)
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(item.status == .readonly || item.status == .limited ? .orange : .secondary)
                        .frame(width: 74, alignment: .leading)
                    Text(item.title)
                        .font(.system(size: 10.5, weight: .medium))
                        .frame(width: 140, alignment: .leading)
                    Text(item.detail)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(5)
                .background(RoundedRectangle(cornerRadius: 5)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5)))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("office.preflight.fixture")
    }
}
