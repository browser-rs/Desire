import AppKit
import SwiftUI

/// Response inspector for HTTP requests (body / headers / cookies / timeline /
/// assertions) with SSE/WebSocket delegated to the stream transcript view.
struct APIDebugResponseView: View {
    @ObservedObject var store: APIDebugStore
    @Environment(\.appAccent) private var appAccent: Color

    private var tab: APIDebugWorkspaceTab { store.activeTab }
    private var request: APIDebugRequest { store.activeTab.request }
    private var response: APIDebugResponse? { store.activeTab.response }

    var body: some View {
        Group {
            if request.protocolKind == .http {
                httpInspector
            } else {
                APIDebugStreamView(store: store)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.panelBackground)
        .accessibilityIdentifier("apiDebug.response")
    }

    // MARK: - HTTP inspector

    private var httpInspector: some View {
        VStack(spacing: 0) {
            responseHeader
            if let error = tab.errorMessage {
                errorBanner(error)
            }
            Divider().opacity(0.55)
            responseTabBar
            Divider().opacity(0.55)
            responseContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.panelBackground)
    }

    private var responseHeader: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Response"))
                .font(.system(size: 12, weight: .semibold))
            if tab.isSending {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                Text(String(localized: "Sending request…"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            } else if let response {
                statusPill(response)
                Text(verbatim: APIDebugDesign.durationText(response.durationMs))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(verbatim: APIDebugDesign.byteText(response.sizeBytes))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if response != nil {
                Button {
                    copyResponseBody()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Copy response body"))
                .accessibilityIdentifier("apiDebug.response.copy")

                Button {
                    saveResponseBody()
                } label: {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(String(localized: "Save response body"))
                .accessibilityIdentifier("apiDebug.response.save")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(APIDebugDesign.surfaceBackground)
    }

    private func statusPill(_ response: APIDebugResponse) -> some View {
        let color = APIDebugDesign.statusColor(response.statusCode)
        return HStack(spacing: 4) {
            Text(verbatim: "\(response.statusCode)")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            Text(verbatim: response.statusText)
                .font(.system(size: 10))
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(color.opacity(0.15)))
    }

    private var responseTabBar: some View {
        HStack(spacing: 2) {
            ForEach(APIDebugResponseSection.allCases) { section in
                responseTab(section)
            }
            Spacer(minLength: 6)
            if response != nil, tab.responseSection == .body {
                HStack(spacing: 1) {
                    ForEach(APIDebugBodyViewMode.allCases) { mode in
                        bodyModeButton(mode)
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(APIDebugDesign.subtleFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                )
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 35)
        .background(APIDebugDesign.surfaceBackground)
    }

    private func responseTab(_ section: APIDebugResponseSection) -> some View {
        let active = tab.responseSection == section
        let count = tabCount(section)
        return Button {
            store.setResponseSection(section)
        } label: {
            HStack(spacing: 5) {
                Text(verbatim: sectionTitle(section))
                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                if let count {
                    Text(verbatim: "\(count)")
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(countBackground(section, active: active)))
                        .foregroundStyle(countForeground(section, active: active))
                }
            }
            .foregroundStyle(active ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(active ? appAccent.opacity(0.13) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("apiDebug.responseTab.\(section.rawValue)")
    }

    private func sectionTitle(_ section: APIDebugResponseSection) -> String {
        switch section {
        case .body: return String(localized: "Body")
        case .headers: return String(localized: "Headers")
        case .cookies: return String(localized: "Cookies")
        case .timeline: return String(localized: "Timeline")
        case .tests: return String(localized: "Tests")
        }
    }

    private func tabCount(_ section: APIDebugResponseSection) -> Int? {
        switch section {
        case .body:
            return nil
        case .headers:
            return response.map { $0.headers.count }
        case .cookies:
            return response.map { APIDebugInspectCore.parseSetCookies($0.headers).count }
        case .timeline:
            return nil
        case .tests:
            guard !request.assertions.isEmpty else { return nil }
            if let response {
                return APIDebugInspectCore.evaluate(assertions: request.assertions, response: response).count
            }
            return request.assertions.count
        }
    }

    private func tabTestSummary() -> (passed: Bool, count: Int)? {
        guard let response, !request.assertions.isEmpty else { return nil }
        let results = APIDebugInspectCore.evaluate(assertions: request.assertions, response: response)
        guard !results.isEmpty else { return nil }
        return (results.allSatisfy(\.passed), results.count)
    }

    private func countBackground(_ section: APIDebugResponseSection, active: Bool) -> Color {
        if section == .tests, let summary = tabTestSummary(), !active {
            return (summary.passed ? Color.green : Color.red).opacity(0.14)
        }
        return active ? appAccent.opacity(0.18) : APIDebugDesign.subtleFill
    }

    private func countForeground(_ section: APIDebugResponseSection, active: Bool) -> Color {
        if section == .tests, let summary = tabTestSummary(), !active {
            return summary.passed ? .green : .red
        }
        return active ? appAccent : .secondary
    }

    private func bodyModeButton(_ mode: APIDebugBodyViewMode) -> some View {
        let active = tab.bodyViewMode == mode
        return Button {
            store.setBodyViewMode(mode)
        } label: {
            Text(verbatim: bodyModeTitle(mode))
                .font(.system(size: 10, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
                .padding(.horizontal, 7)
                .frame(height: 21)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(active ? APIDebugDesign.panelBackground : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("apiDebug.response.view.\(mode.rawValue)")
    }

    private func bodyModeTitle(_ mode: APIDebugBodyViewMode) -> String {
        switch mode {
        case .pretty: return String(localized: "Pretty")
        case .raw: return String(localized: "Raw")
        case .preview: return String(localized: "Preview")
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var responseContent: some View {
        if let response {
            switch tab.responseSection {
            case .body: bodyContent(response)
            case .headers: headersContent(response)
            case .cookies: cookiesContent(response)
            case .timeline: timelineContent(response)
            case .tests: testsContent(response)
            }
        } else {
            emptyResponse
        }
    }

    private var emptyResponse: some View {
        VStack(spacing: 8) {
            if tab.isSending {
                ProgressView()
                    .controlSize(.small)
                Text(String(localized: "Sending request…"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "arrow.up.arrow.down.circle")
                    .font(.system(size: 23, weight: .light))
                    .foregroundStyle(.tertiary)
                Text(tab.errorMessage == nil
                     ? String(localized: "Send a request to see the response.")
                     : String(localized: "The request did not return a response."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
        .background(APIDebugDesign.panelBackground)
    }

    @ViewBuilder
    private func bodyContent(_ response: APIDebugResponse) -> some View {
        VStack(spacing: 0) {
            if response.truncated {
                noticeBanner(String(localized: "Response truncated to 2 MB."), color: .orange)
            }
            if response.isBinary {
                noticeBanner(String(localized: "Binary response shown as Base64."), color: .secondary)
            }
            switch tab.bodyViewMode {
            case .pretty:
                APIDebugResponseTextView(text: tab.formattedResponseBody ?? response.bodyText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .raw:
                APIDebugResponseTextView(text: response.bodyText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .preview:
                if response.isBinary {
                    previewUnavailable
                } else if let node = APIDebugInspectCore.jsonTree(response.bodyText) {
                    APIDebugJSONTreeView(root: node)
                } else {
                    previewUnavailable
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.codeBackground)
    }

    private var previewUnavailable: some View {
        VStack(spacing: 6) {
            Image(systemName: "curlybraces")
                .font(.system(size: 18, weight: .light))
                .foregroundStyle(.tertiary)
            Text(String(localized: "This response is not structured JSON."))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.panelBackground)
    }

    private func noticeBanner(_ text: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "info.circle")
                .font(.system(size: 10))
            Text(verbatim: text)
                .font(.system(size: 10))
            Spacer(minLength: 0)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(color.opacity(0.08))
    }

    @ViewBuilder
    private func headersContent(_ response: APIDebugResponse) -> some View {
        if response.headers.isEmpty {
            centeredHint(icon: "list.bullet.rectangle", text: String(localized: "No response headers."))
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(response.headers.enumerated()), id: \.offset) { index, header in
                        HStack(alignment: .top, spacing: 10) {
                            Text(verbatim: header.name)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .frame(width: 190, alignment: .leading)
                            Text(verbatim: header.value)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        if index < response.headers.count - 1 {
                            Divider().opacity(0.4)
                        }
                    }
                }
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(APIDebugDesign.surfaceBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                )
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(APIDebugDesign.panelBackground)
        }
    }

    @ViewBuilder
    private func cookiesContent(_ response: APIDebugResponse) -> some View {
        let cookies = APIDebugInspectCore.parseSetCookies(response.headers)
        if cookies.isEmpty {
            centeredHint(icon: "hand.raised", text: String(localized: "No cookies in this response."))
        } else {
            ScrollView([.horizontal, .vertical]) {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        cookieCell(String(localized: "Name"), width: 128, header: true)
                        cookieCell(String(localized: "Value"), width: 186, header: true)
                        cookieCell(String(localized: "Domain"), width: 184, header: true)
                        cookieCell(String(localized: "Path"), width: 52, header: true)
                        cookieCell("HttpOnly", width: 62, header: true)
                        cookieCell("Secure", width: 52, header: true)
                        cookieCell("SameSite", width: 68, header: true)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(APIDebugDesign.surfaceBackground)
                    Divider().opacity(0.5)
                    ForEach(Array(cookies.enumerated()), id: \.offset) { index, cookie in
                        HStack(spacing: 8) {
                            cookieCell(cookie.name, width: 128, mono: true)
                            cookieCell(cookie.value, width: 186, mono: true)
                            cookieCell(cookie.domain ?? "—", width: 184, mono: true)
                            cookieCell(cookie.path ?? "/", width: 52, mono: true)
                            cookieFlag(cookie.httpOnly, width: 62)
                            cookieFlag(cookie.secure, width: 52)
                            cookieCell(cookie.sameSite ?? "—", width: 68)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        if index < cookies.count - 1 {
                            Divider().opacity(0.35)
                        }
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(APIDebugDesign.surfaceBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                )
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(APIDebugDesign.panelBackground)
        }
    }

    private func cookieCell(_ text: String, width: CGFloat, header: Bool = false,
                            mono: Bool = false) -> some View {
        Text(verbatim: text)
            .font(header
                  ? .system(size: 9.5, weight: .semibold)
                  : (mono ? .system(size: 10, design: .monospaced) : .system(size: 10.5)))
            .foregroundStyle(header ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .lineLimit(1)
            .truncationMode(.middle)
            .textSelection(.enabled)
            .frame(width: width, alignment: .leading)
    }

    private func cookieFlag(_ on: Bool, width: CGFloat) -> some View {
        Text(verbatim: on ? "✓" : "—")
            .font(.system(size: 10.5, weight: on ? .semibold : .regular))
            .foregroundStyle(on ? AnyShapeStyle(Color.green) : AnyShapeStyle(.tertiary))
            .frame(width: width, alignment: .leading)
    }

    // MARK: - Timeline

    private func timelinePhases(_ response: APIDebugResponse)
        -> [(label: String, ms: Double?, color: Color)] {
        let timing = response.timing
        return [
            (String(localized: "DNS Lookup"), timing?.dnsMs, .blue),
            (String(localized: "TCP Connection"), timing?.connectMs, .teal),
            (String(localized: "TLS Handshake"), timing?.tlsMs, .purple),
            (String(localized: "Waiting for First Byte"), timing?.ttfbMs, appAccent),
            (String(localized: "Content Download"), timing?.downloadMs, .green)
        ]
    }

    private func timelineContent(_ response: APIDebugResponse) -> some View {
        let timing = response.timing
        let total = max(1, timing?.totalMs ?? response.durationMs)
        let phases = timelinePhases(response)
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: APIDebugDesign.durationText(total))
                        .font(.system(size: 21, weight: .semibold))
                        .monospacedDigit()
                    Text(String(localized: "Total response time"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let timing, timing.dnsMs != nil || timing.connectMs != nil {
                        Text(response.receivedAt.formatted(date: .omitted, time: .standard))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }

                if let timing, timing.dnsMs != nil || timing.connectMs != nil || timing.tlsMs != nil {
                    GeometryReader { geo in
                        HStack(spacing: 1) {
                            ForEach(Array(phases.enumerated()), id: \.offset) { _, phase in
                                if let ms = phase.ms, ms > 0 {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(phase.color.opacity(0.85))
                                        .frame(width: max(2, geo.size.width * CGFloat(ms / total)))
                                }
                            }
                        }
                        .frame(height: 8)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(APIDebugDesign.subtleFill)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .frame(height: 8)

                    VStack(spacing: 0) {
                        ForEach(Array(phases.enumerated()), id: \.offset) { index, phase in
                            let prior = phases.prefix(index).compactMap { $0.ms }.reduce(0, +)
                            timelineRow(label: phase.label, ms: phase.ms, color: phase.color,
                                        offset: prior, total: total)
                            if index < phases.count - 1 {
                                Divider().opacity(0.35)
                            }
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(APIDebugDesign.surfaceBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                    )
                } else {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "clock")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .padding(.top, 1)
                        Text(String(localized: "Detailed network phase timings were not reported for this response."))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(APIDebugDesign.surfaceBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                    )
                }
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(APIDebugDesign.panelBackground)
    }

    private func timelineRow(label: String, ms: Double?, color: Color,
                             offset: Double, total: Double) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(ms == nil ? Color.secondary.opacity(0.35) : color)
                    .frame(width: 6, height: 6)
                Text(verbatim: label)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(width: 154, alignment: .leading)

            Text(verbatim: ms.map { String(format: "%.0f ms", $0) } ?? "—")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(APIDebugDesign.subtleFill)
                    if let ms, ms > 0 {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(color)
                            .frame(width: max(2, geo.size.width * CGFloat(min(1, ms / max(1, total)))))
                            .offset(x: geo.size.width * CGFloat(min(1, max(0, offset / max(1, total)))))
                    }
                }
            }
            .frame(height: 10)
        }
        .padding(.horizontal, 11)
        .frame(minHeight: 34)
    }

    // MARK: - Tests

    @ViewBuilder
    private func testsContent(_ response: APIDebugResponse) -> some View {
        let assertions = request.assertions
        let results = APIDebugInspectCore.evaluate(assertions: assertions, response: response)
        if assertions.isEmpty {
            centeredHint(icon: "checklist",
                         text: String(localized: "No assertions yet. Add expectations in the request Tests tab."))
        } else if results.isEmpty {
            centeredHint(icon: "checklist",
                         text: String(localized: "No enabled assertions."))
        } else {
            let passed = results.filter(\.passed).count
            let allPass = passed == results.count
            let tint: Color = allPass ? .green : .red
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 9) {
                        Image(systemName: allPass ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(tint)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(String(format: String(localized: "%lld of %lld assertions passed"),
                                        passed, results.count))
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(String(localized: "Assertions run automatically after each response."))
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(verbatim: APIDebugDesign.durationText(response.durationMs))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(tint.opacity(0.10))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(tint.opacity(0.20), lineWidth: 0.5)
                    )

                    VStack(spacing: 0) {
                        ForEach(Array(results.enumerated()), id: \.offset) { index, result in
                            testResultRow(result)
                            if index < results.count - 1 {
                                Divider().opacity(0.35)
                            }
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(APIDebugDesign.surfaceBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(APIDebugDesign.border, lineWidth: 0.5)
                    )
                }
                .padding(13)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(APIDebugDesign.panelBackground)
        }
    }

    private func testResultRow(_ result: APIDebugAssertionResult) -> some View {
        let tint: Color = result.passed ? .green : .red
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: result.passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: assertionDescription(result.assertion))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 5) {
                    Text(String(format: String(localized: "Actual: %@"), result.actual))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(result.passed ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                        .lineLimit(2)
                        .textSelection(.enabled)
                    if let detail = result.detail {
                        Text(verbatim: "· \(detail)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private func assertionDescription(_ assertion: APIDebugAssertion) -> String {
        var parts: [String] = []
        switch assertion.target {
        case .statusCode:
            parts.append(String(localized: "Status Code"))
        case .durationMs:
            parts.append(String(localized: "Response Time"))
        case .header:
            parts.append(String(localized: "Header"))
            let name = assertion.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { parts.append(name) }
        case .jsonPath:
            parts.append(String(localized: "JSON Path"))
            let path = assertion.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !path.isEmpty { parts.append(path) }
        case .bodyContains:
            parts.append(String(localized: "Body"))
        }
        parts.append(assertionOperatorLabel(assertion.comparison))
        if assertion.comparison != .exists, !assertion.expected.isEmpty {
            parts.append(assertion.expected)
        }
        return parts.joined(separator: " ")
    }

    private func assertionOperatorLabel(_ op: APIDebugAssertionOperator) -> String {
        switch op {
        case .equals: return String(localized: "Equals")
        case .notEquals: return String(localized: "Not Equals")
        case .contains: return String(localized: "Contains")
        case .exists: return String(localized: "Exists")
        case .lessThan: return String(localized: "Less Than")
        case .greaterThan: return String(localized: "Greater Than")
        }
    }

    // MARK: - Shared

    private func centeredHint(icon: String, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 21, weight: .light))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
        .background(APIDebugDesign.panelBackground)
    }

    private func errorBanner(_ error: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
            Text(verbatim: error)
                .font(.system(size: 10.5))
                .lineLimit(2)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.orange)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.08))
        .accessibilityIdentifier("apiDebug.error")
    }

    private func copyResponseBody() {
        guard let response else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(response.bodyText, forType: .string)
    }

    private func saveResponseBody() {
        guard let response else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Save Response Body")
        let trimmed = response.bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = trimmed.hasPrefix("{") || trimmed.hasPrefix("[") ? "json" : "txt"
        panel.nameFieldStringValue = "response.\(ext)"
        panel.canCreateDirectories = true
        panel.begin { result in
            guard result == .OK, let url = panel.url else { return }
            try? Data(response.bodyText.utf8).write(to: url)
        }
    }
}

/// Read-only selectable response body view (native find bar, large payloads).
private struct APIDebugResponseTextView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        let view = NSTextView(frame: .zero)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.usesFindBar = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        view.textContainerInset = NSSize(width: 13, height: 12)
        view.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        view.textColor = .labelColor
        view.backgroundColor = .textBackgroundColor
        view.setAccessibilityIdentifier("apiDebug.response.body")
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        view.backgroundColor = .textBackgroundColor
        scroll.backgroundColor = .textBackgroundColor
        guard view.string != text else { return }
        view.string = text
        view.scrollToBeginningOfDocument(nil)
    }
}
