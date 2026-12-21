import Foundation

/// PPTX 插入纯文字页的纯逻辑（v0.9.47 O-20，Foundation-only 进 harness）。
nonisolated enum PPTXTextSlideCore {
    struct Content: Equatable, Sendable {
        var title: String
        var bodyLines: [String]

        var isEmpty: Bool { title.isEmpty && bodyLines.isEmpty }
    }

    enum Failure: String, Error, Equatable, Sendable {
        case emptyContent = "empty-content"
        case titleTooLong = "title-too-long"
        case bodyTooLong = "body-too-long"
        case tooManyLines = "too-many-lines"
        case invalidControlChar = "invalid-control-char"
    }

    static let maxTitleChars = 200
    static let maxLineChars = 300
    static let maxLines = 20
    static let maxBodyChars = 8000

    static func hasInvalidControl(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            if scalar.value == 9 || scalar.value == 10 { return false }
            return scalar.value < 0x20 || scalar.value == 0x7F
        }
    }

    static func validate(title rawTitle: String, bodyLines rawLines: [String]?) -> Result<Content, Failure> {
        if hasInvalidControl(rawTitle) { return .failure(.invalidControlChar) }
        let title = rawTitle
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if title.count > maxTitleChars { return .failure(.titleTooLong) }
        var lines: [String] = []
        for raw in rawLines ?? [] {
            if hasInvalidControl(raw) { return .failure(.invalidControlChar) }
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.count > maxLineChars { return .failure(.bodyTooLong) }
            lines.append(line)
            if lines.count > maxLines { return .failure(.tooManyLines) }
        }
        if lines.reduce(0, { $0 + $1.count }) > maxBodyChars { return .failure(.bodyTooLong) }
        if title.isEmpty && lines.isEmpty { return .failure(.emptyContent) }
        return .success(Content(title: title, bodyLines: lines))
    }

    static func validate(title: String, body: String) -> Result<Content, Failure> {
        validate(title: title, bodyLines: body.components(separatedBy: .newlines))
    }

    static func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    static func slideXML(_ content: Content, canvasWidth: Int, canvasHeight: Int) -> String {
        let width = max(1, canvasWidth)
        let height = max(1, canvasHeight)
        let marginX = max(1, width * 6 / 100)
        let marginY = max(1, height * 6 / 100)
        let boxWidth = max(1, width - marginX * 2)
        let titleHeight = content.title.isEmpty ? 0 : max(1, height * 16 / 100)
        let bodyTop = marginY + (titleHeight > 0 ? titleHeight + max(1, height * 3 / 100) : 0)
        let bodyHeight = max(1, height - bodyTop - marginY)
        var shapes = ""
        if !content.title.isEmpty {
            let text = escaped(content.title)
            shapes += """
            <p:sp><p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>\
            <p:spPr><a:xfrm><a:off x="\(marginX)" y="\(marginY)"/><a:ext cx="\(boxWidth)" cy="\(titleHeight)"/></a:xfrm>\
            <a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>\
            <p:txBody><a:bodyPr wrap="square" lIns="0" rIns="0" tIns="0" bIns="0"/><a:lstStyle/>\
            <a:p><a:r><a:rPr lang="en-US" sz="3200" b="1" dirty="0"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill></a:rPr>\
            <a:t>\(text)</a:t></a:r></a:p></p:txBody></p:sp>
            """
        }
        if !content.bodyLines.isEmpty {
            var body = ""
            for (offset, line) in content.bodyLines.enumerated() {
                body += """
                <a:p><a:pPr marL="285750" indent="-228600"><a:buFont typeface="Arial"/><a:buChar char="•"/></a:pPr>\
                <a:r><a:rPr lang="en-US" sz="\(offset == 0 ? 2000 : 1800)" dirty="0"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill></a:rPr>\
                <a:t>\(escaped(line))</a:t></a:r></a:p>
                """
            }
            shapes += """
            <p:sp><p:nvSpPr><p:cNvPr id="3" name="Content"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>\
            <p:spPr><a:xfrm><a:off x="\(marginX)" y="\(bodyTop)"/><a:ext cx="\(boxWidth)" cy="\(bodyHeight)"/></a:xfrm>\
            <a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>\
            <p:txBody><a:bodyPr wrap="square" lIns="0" rIns="0" tIns="0" bIns="0"/><a:lstStyle/>\
            \(body)</p:txBody></p:sp>
            """
        }
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">\
        <p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>\
        \(shapes)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>
        """
    }

    static func slideRelsXML(layoutPath: String) -> String {
        let layout = layoutPath.hasPrefix("ppt/")
            ? "../" + layoutPath.dropFirst(4) : layoutPath
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
        <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="\(escaped(layout))"/>\
        </Relationships>
        """
    }

    static func addingSlideContentType(xml: String, slidePath: String) -> String {
        let partName = "/" + slidePath
        guard !xml.contains("PartName=\"\(partName)\"") else { return xml }
        let override = "<Override PartName=\"\(escaped(partName))\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/>"
        if xml.contains("</Types>") {
            return xml.replacingOccurrences(of: "</Types>", with: override + "</Types>")
        }
        return xml
    }
}
