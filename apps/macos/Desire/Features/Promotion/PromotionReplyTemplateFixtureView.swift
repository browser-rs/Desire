import Foundation
import SwiftUI

/// 离屏快照夹具（v0.9.44 P-16，`promotionreplytemplates`）：固定模板/历史/diff/
/// 预演数据在 init 备好，不访问 Store、真实偏好或网络。
struct PromotionReplyTemplateFixtureView: View {
    private let selectedTemplate: PromotionReplyTemplateCore.Template
    private let otherTemplate: PromotionReplyTemplateCore.Template
    private let versions: [PromotionReplyTemplateCore.Version]
    private let renderResult: PromotionReplyTemplateCore.RenderResult
    private let diff: PromotionReplyTemplateCore.Diff
    private let previewContext: PromotionReplyTemplateCore.KnownContext

    init() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let templateID = UUID(uuidString: "77777777-7777-4777-8777-777777777777")
            ?? UUID()
        let otherID = UUID(uuidString: "88888888-8888-4888-8888-888888888888")
            ?? UUID()
        let oldest = PromotionReplyTemplateCore.Template(
            id: templateID, name: "Apology – delay", kind: .comment, channel: "X",
            body: "Hi {{author}}, we are looking into it.",
            createdAt: base.addingTimeInterval(-7_200),
            updatedAt: base.addingTimeInterval(-7_200))
        let previous = PromotionReplyTemplateCore.Template(
            id: templateID, name: "Apology – delay", kind: .comment, channel: "X",
            body: "Hi {{author}}, thanks for your patience on {{topic}}.",
            createdAt: base.addingTimeInterval(-7_200),
            updatedAt: base.addingTimeInterval(-3_600))
        let current = PromotionReplyTemplateCore.Template(
            id: templateID, name: "Apology – delay", kind: .comment, channel: "X",
            body: "Hi {{author}}, thanks for your patience on {{topic}} at {{platform}} — {{account}} is checking it. {{unknownTag}}",
            createdAt: base.addingTimeInterval(-7_200),
            updatedAt: base)
        let other = PromotionReplyTemplateCore.Template(
            id: otherID, name: "DM welcome", kind: .dm, channel: "Discord",
            body: "Thanks for reaching out, {{author}}!",
            createdAt: base.addingTimeInterval(-86_400),
            updatedAt: base.addingTimeInterval(-86_400))
        let versionOld = PromotionReplyTemplateCore.historyVersion(
            template: oldest, reason: .edit, now: base.addingTimeInterval(-7_200))
        let versionPrev = PromotionReplyTemplateCore.historyVersion(
            template: previous, reason: .edit, now: base.addingTimeInterval(-3_600))
        let context = PromotionReplyTemplateCore.KnownContext(
            author: String(repeating: "A", count: 86),
            topic: "Release checklist v0.9.44",
            platform: "X", account: nil, channel: "X")
        selectedTemplate = current
        otherTemplate = other
        versions = [versionPrev, versionOld]
        previewContext = context
        renderResult = PromotionReplyTemplateCore.render(body: current.body, context: context)
        diff = PromotionReplyTemplateCore.diff(current: current, version: versionPrev)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "text.bubble").foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 1) {
                    Text(String(localized: "Reply Templates")).font(.headline)
                    Text(String(localized: "Templates only fill the reply draft; nothing is sent automatically."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(String(localized: "Close")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.replyTemplates.close")
            }
            HStack(alignment: .top, spacing: 12) {
                listFixture
                Divider()
                editorFixture
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 8) {
                Button(String(localized: "Save")) {}
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.replyTemplates.save")
                Button(String(localized: "Delete")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.replyTemplates.delete")
                Button(String(localized: "History")) {}
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("ops.replyTemplates.history")
                Text(String(localized: "Saved template “\(selectedTemplate.name)”."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("ops.replyTemplates.result")
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(width: 720, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("ops.replyTemplates.fixture")
    }

    private var listFixture: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(localized: "Templates"))
                    .font(.system(size: 11, weight: .semibold))
                Spacer()
                Text(verbatim: "2/\(PromotionReplyTemplateCore.maxTemplates)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text(String(localized: "Search"))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.vertical, 3)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5))
            Button(String(localized: "New Template")) {}
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("ops.replyTemplates.new")
            row(selectedTemplate, selected: true, versions: versions.count)
            row(otherTemplate, selected: false, versions: 0)
            Spacer(minLength: 0)
        }
        .frame(width: 196)
        .accessibilityIdentifier("ops.replyTemplates.list")
    }

    private func row(_ template: PromotionReplyTemplateCore.Template,
                     selected: Bool, versions: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(template.name)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            HStack(spacing: 4) {
                Text(PromotionReplyTemplateLabels.kind(template.kind))
                    .font(.system(size: 9.5))
                if let channel = template.channel, !channel.isEmpty {
                    Text(verbatim: "· \(channel)")
                        .font(.system(size: 9.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(verbatim: "\(versions)")
                    .font(.system(size: 9, design: .monospaced))
            }
            .foregroundStyle(.secondary)
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(selected ? Color.primary.opacity(0.10) : Color.clear))
        .accessibilityIdentifier("ops.replyTemplates.row.\(template.id.uuidString)")
    }

    private var editorFixture: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                field(String(localized: "Name"), value: selectedTemplate.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "Kind"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(PromotionReplyTemplateLabels.kind(selectedTemplate.kind))
                        .font(.system(size: 11))
                        .padding(.vertical, 3)
                        .padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 5)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
                }
                field(String(localized: "Channel"), value: selectedTemplate.channel ?? "—")
            }
            HStack(spacing: 6) {
                Text(String(localized: "Reply body"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: "\(selectedTemplate.body.count)/\(PromotionReplyTemplateCore.maxBodyCharacters)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text(selectedTemplate.body)
                .font(.system(size: 11))
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .topLeading)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .textBackgroundColor).opacity(0.8))
                    .overlay(RoundedRectangle(cornerRadius: 6)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5)))
                .accessibilityIdentifier("ops.replyTemplates.body")
            HStack(spacing: 4) {
                Text(String(localized: "Placeholders"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                ForEach(PromotionReplyTemplateCore.placeholderNames, id: \.self) { token in
                    Text(verbatim: "{{\(token)}}")
                        .font(.system(size: 9, design: .monospaced))
                        .padding(.vertical, 2)
                        .padding(.horizontal, 5)
                        .background(RoundedRectangle(cornerRadius: 5)
                            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
                }
                Spacer(minLength: 0)
            }
            previewFixture
            historyFixture
            Spacer(minLength: 0)
        }
    }

    private func field(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11))
                .lineLimit(1)
                .padding(.vertical, 3)
                .padding(.horizontal, 6)
                .frame(minWidth: 110, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
        }
    }

    private var previewFixture: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(String(localized: "Preview"))
                .font(.system(size: 11, weight: .semibold))
            HStack(spacing: 6) {
                previewValue(String(localized: "Author"), value: previewContext.author ?? "")
                previewValue(String(localized: "Topic"), value: previewContext.topic ?? "")
                previewValue(String(localized: "Platform"), value: previewContext.platform ?? "")
                previewValue(String(localized: "Account"), value: previewContext.account ?? "—")
                previewValue(String(localized: "Channel"), value: previewContext.channel ?? "—")
            }
            Text(renderResult.text)
                .font(.system(size: 11))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.55)))
                .accessibilityIdentifier("ops.replyTemplates.preview")
            if !renderResult.unknown.isEmpty {
                Text(String(format: String(localized: "Unknown placeholders: %@"),
                            renderResult.unknown.joined(separator: ", ")))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("ops.replyTemplates.preview.unknown")
            }
            if !renderResult.missing.isEmpty {
                Text(String(format: String(localized: "Missing values: %@"),
                            renderResult.missing.joined(separator: ", ")))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("ops.replyTemplates.preview.missing")
            }
            if !renderResult.truncated.isEmpty {
                Text(String(format: String(localized: "Truncated values: %@"),
                            renderResult.truncated.joined(separator: ", ")))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("ops.replyTemplates.preview.truncated")
            }
        }
    }

    private func previewValue(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 9.5))
                .lineLimit(1)
                .padding(.vertical, 2)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.7)))
        }
    }

    private var historyFixture: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: "Template history"))
                .font(.system(size: 11, weight: .semibold))
            ForEach(versions, id: \.id) { entry in
                HStack(spacing: 6) {
                    Text(entry.capturedAt.formatted(.dateTime.month().day().hour().minute()))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(String(format: String(localized: "%@ · %lld bytes"),
                                entry.reason.rawValue, Int64(entry.bodyBytes)))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(String(entry.contentHash.prefix(10)))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 5)
                .background(RoundedRectangle(cornerRadius: 4)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45)))
            }
            if diff.identical {
                Text(String(localized: "No changes vs current."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(String(format: String(localized: "Changed: %@"),
                            diff.changedFields.joined(separator: ", ")))
                    .font(.system(size: 10, weight: .medium))
                Text(String(format: String(localized: "Body change: %@ characters"),
                            diff.bodyCharDelta >= 0 ? "+\(diff.bodyCharDelta)" : "\(diff.bodyCharDelta)"))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            if !diff.placeholderAdded.isEmpty {
                Text(String(format: String(localized: "Placeholders added: %@"),
                            diff.placeholderAdded.joined(separator: ", ")))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            if !diff.placeholderRemoved.isEmpty {
                Text(String(format: String(localized: "Placeholders removed: %@"),
                            diff.placeholderRemoved.joined(separator: ", ")))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            Text(diff.bodyPreview)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(2)
                .accessibilityIdentifier("ops.replyTemplates.history.detail")
        }
    }
}
