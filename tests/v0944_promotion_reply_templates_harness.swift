import Foundation

private typealias P16Core = PromotionReplyTemplateCore

/// v0.9.44 P-16：运营回复模板库纯逻辑单测（Foundation-only Core）。
/// 由 tests/main.swift 在集成时调用（不在此文件调用，不改 main.swift）。
func testV0944PromotionReplyTemplates() {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    let templateID = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!

    eq("P-16 limits: templates/name/body/channel",
       [P16Core.maxTemplates, P16Core.maxNameCharacters,
        P16Core.maxBodyCharacters, P16Core.maxChannelCharacters],
       [40, 60, 4000, 40])
    eq("P-16 limits: placeholders/history",
       [P16Core.maxPlaceholders, P16Core.maxPerTemplate, P16Core.maxTotal],
       [12, 5, 200])

    // MARK: Validation truth table

    func validationFailure(name: String = "Template",
                           body: String = "Hello {{author}}",
                           kind: PromotionInteraction.Kind? = nil,
                           channel: String? = nil) -> P16Core.Failure? {
        if case .failure(let failure) = P16Core.validateTemplate(
            name: name, body: body, kind: kind, channel: channel) {
            return failure
        }
        return nil
    }

    check("P-16 validate: blank name rejected",
          validationFailure(name: "   ") == .invalidInput)
    check("P-16 validate: 60-char name passes / 61 rejected",
          validationFailure(name: String(repeating: "n", count: 60)) == nil
            && validationFailure(name: String(repeating: "n", count: 61)) == .invalidInput)
    check("P-16 validate: control char in name rejected",
          validationFailure(name: "bad\nname") == .invalidInput
            && validationFailure(name: "bad\ttab") == .invalidInput)
    check("P-16 validate: whitespace-only body invalid",
          validationFailure(body: "  \n\t  ") == .invalidInput)
    check("P-16 validate: 4000-char body passes / 4001 body-too-large",
          validationFailure(body: String(repeating: "b", count: 4000)) == nil
            && validationFailure(body: String(repeating: "b", count: 4001)) == .bodyTooLarge)
    check("P-16 validate: channel 40 passes / 41 or control rejected",
          validationFailure(channel: String(repeating: "c", count: 40)) == nil
            && validationFailure(channel: String(repeating: "c", count: 41)) == .invalidInput
            && validationFailure(channel: "bad\nchannel") == .invalidInput)

    if case .success(let input) = P16Core.validateTemplate(
        name: "  Apology  ", body: "  Hi {{author}}  ", kind: .comment, channel: "  X  ") {
        check("P-16 validate: trims name/channel, keeps body unchanged and kind",
              input.name == "Apology" && input.channel == "X"
                && input.body == "  Hi {{author}}  " && input.kind == .comment)
    } else {
        check("P-16 validate: trims name/channel, keeps body unchanged and kind", false)
    }
    if case .success(let input) = P16Core.validateTemplate(
        name: "A", body: "b", kind: nil, channel: "   ") {
        check("P-16 validate: blank channel normalizes to nil", input.channel == nil)
    } else {
        check("P-16 validate: blank channel normalizes to nil", false)
    }

    let twelve = String(repeating: "{{author}} ", count: 12)
    let thirteen = String(repeating: "{{author}} ", count: 13)
    check("P-16 validate: 12 placeholders pass / 13 placeholder-too-many",
          validationFailure(body: twelve) == nil
            && validationFailure(body: thirteen) == .placeholderTooMany)

    // MARK: Placeholders & render

    let tokens = P16Core.placeholders(in: "a {{author}} b {{Unknown}} c {{author}}")
    check("P-16 placeholders: scans all tokens with known flags",
          tokens.count == 3 && tokens.map(\.name) == ["author", "Unknown", "author"]
            && tokens.map(\.known) == [true, false, true]
            && tokens.map(\.raw) == ["{{author}}", "{{Unknown}}", "{{author}}"])

    let context = P16Core.KnownContext(
        author: "Mia", topic: "Launch note", platform: "X",
        account: "brand", channel: "support")
    let rendered = P16Core.render(
        body: "Hi {{author}} on {{platform}}: {{topic}} — {{account}} / {{channel}}",
        context: context)
    check("P-16 render: replaces all known placeholders",
          rendered.text == "Hi Mia on X: Launch note — brand / support"
            && rendered.unknown.isEmpty && rendered.missing.isEmpty
            && rendered.truncated.isEmpty && rendered.placeholders.count == 5
            && rendered.placeholders.allSatisfy { $0.known && $0.value != nil })

    let unknownRender = P16Core.render(
        body: "Hi {{Author}} and {{unknown}} from {{author}}", context: context)
    check("P-16 render: case-sensitive unknown retained and reported",
          unknownRender.text == "Hi {{Author}} and {{unknown}} from Mia"
            && unknownRender.unknown == ["Author", "unknown"]
            && unknownRender.missing == ["Author", "unknown"]
            && unknownRender.placeholders.map(\.known) == [false, false, true]
            && unknownRender.placeholders[0].value == nil)

    let missingRender = P16Core.render(
        body: "{{author}}/{{topic}}/{{platform}}/{{account}}/{{channel}}",
        context: .init(author: "Mia", topic: nil, platform: "", account: "  ", channel: nil))
    check("P-16 render: missing/blank values keep raw tokens and report",
          missingRender.text == "Mia/{{topic}}/{{platform}}/{{account}}/{{channel}}"
            && missingRender.missing == ["topic", "platform", "account", "channel"]
            && missingRender.unknown.isEmpty && missingRender.truncated.isEmpty)

    let exactAuthor = String(repeating: "a", count: 80)
    let exactRender = P16Core.render(
        body: "{{author}}", context: .init(author: exactAuthor))
    check("P-16 render: value at exact limit is not truncated",
          exactRender.text == exactAuthor && exactRender.truncated.isEmpty
            && exactRender.missing.isEmpty)

    let longContext = P16Core.KnownContext(
        author: String(repeating: "A", count: 86),
        topic: String(repeating: "T", count: 130),
        platform: String(repeating: "P", count: 25),
        account: String(repeating: "C", count: 65),
        channel: String(repeating: "H", count: 45))
    let longRender = P16Core.render(
        body: "{{author}}|{{topic}}|{{platform}}|{{account}}|{{channel}}",
        context: longContext)
    let expectedLong = String(repeating: "A", count: 80) + "…"
        + "|" + String(repeating: "T", count: 120) + "…"
        + "|" + String(repeating: "P", count: 20) + "…"
        + "|" + String(repeating: "C", count: 60) + "…"
        + "|" + String(repeating: "H", count: 40) + "…"
    check("P-16 render: truncates author/topic/platform/account/channel with ellipsis",
          longRender.text == expectedLong
            && longRender.truncated == ["author", "topic", "platform", "account", "channel"]
            && longRender.missing.isEmpty && longRender.unknown.isEmpty)
    check("P-16 render: placeholder values reflect truncated values",
          longRender.placeholders.map(\.value) == [
            String(repeating: "A", count: 80) + "…",
            String(repeating: "T", count: 120) + "…",
            String(repeating: "P", count: 20) + "…",
            String(repeating: "C", count: 60) + "…",
            String(repeating: "H", count: 40) + "…",
          ])

    let htmlRender = P16Core.render(
        body: "Hello {{author}} <b>{{topic}}</b>", context: .init(author: "<script>", topic: "A&B"))
    check("P-16 render: plain text, no HTML/script interpretation",
          htmlRender.text == "Hello <script> <b>A&B</b>")
    let malformed = P16Core.render(body: "Keep {{author", context: context)
    check("P-16 render: unclosed braces are plain text",
          malformed.text == "Keep {{author" && malformed.placeholders.isEmpty
            && malformed.unknown.isEmpty && malformed.missing.isEmpty)

    // MARK: Hash / history

    let h1 = P16Core.contentHash(name: "A", kind: .comment, channel: "X", body: "Hi {{author}}")
    let h2 = P16Core.contentHash(name: "A", kind: .comment, channel: "X", body: "Hi {{author}}")
    let h3 = P16Core.contentHash(name: "B", kind: .comment, channel: "X", body: "Hi {{author}}")
    let h4 = P16Core.contentHash(name: "A", kind: nil, channel: "X", body: "Hi {{author}}")
    let h5 = P16Core.contentHash(name: "A", kind: .comment, channel: nil, body: "Hi {{author}}")
    let h6 = P16Core.contentHash(name: "A", kind: .comment, channel: "X", body: "Hi {{author}}!")
    check("P-16 hash: deterministic SHA-256 and sensitive to all fields",
          h1 == h2 && h1.count == 64 && h1 != h3 && h1 != h4 && h1 != h5 && h1 != h6)

    var template = P16Core.Template(
        id: templateID, name: "Apology", kind: .comment, channel: "X",
        body: "Hi {{author}}", createdAt: base, updatedAt: base)
    let version1 = P16Core.historyVersion(
        template: template, reason: .edit, now: base.addingTimeInterval(10))
    check("P-16 historyVersion: captures fields, hash and bytes",
          version1.templateID == templateID && version1.reason == .edit
            && version1.name == "Apology" && version1.kind == .comment
            && version1.channel == "X" && version1.body == template.body
            && version1.bodyBytes == template.body.utf8.count
            && version1.contentHash == P16Core.contentHash(
                name: "Apology", kind: .comment, channel: "X", body: "Hi {{author}}")
            && version1.capturedAt == base.addingTimeInterval(10))

    var entries: [P16Core.Version] = []
    entries = P16Core.record(version1, into: entries)
    let duplicate = P16Core.historyVersion(
        template: template, reason: .edit, now: base.addingTimeInterval(20))
    let afterDuplicate = P16Core.record(duplicate, into: entries)
    check("P-16 record: duplicate hash skipped (same latest)",
          entries.count == 1 && afterDuplicate.count == 1
            && afterDuplicate[0].id == version1.id)

    template.body = "Hi {{author}}, {{topic}}!"
    let version2 = P16Core.historyVersion(
        template: template, reason: .edit, now: base.addingTimeInterval(30))
    entries = P16Core.record(version2, into: afterDuplicate)
    check("P-16 record: changed hash inserted newest first",
          entries.count == 2 && entries.map(\.id) == [version2.id, version1.id]
            && entries[0].capturedAt == base.addingTimeInterval(30))

    var many: [P16Core.Version] = []
    for index in 0..<7 {
        let variant = P16Core.Template(
            id: templateID, name: "Apology", kind: .comment, channel: "X",
            body: "Body \(index)", createdAt: base, updatedAt: base)
        let version = P16Core.historyVersion(
            template: variant, reason: .edit, now: base.addingTimeInterval(Double(index + 1)))
        many = P16Core.record(version, into: many)
    }
    let pruned = P16Core.pruneHistory(entries: many)
    check("P-16 prune: per-template keeps newest 5",
          pruned.count == 5 && pruned.first?.body == "Body 6" && pruned.last?.body == "Body 2"
            && !pruned.contains { $0.body == "Body 0" || $0.body == "Body 1" })

    var globalEntries: [P16Core.Version] = []
    var globalTemplateIDs: [UUID] = []
    for templateIndex in 0..<41 {
        let id = UUID()
        globalTemplateIDs.append(id)
        for itemIndex in 0..<5 {
            let variant = P16Core.Template(
                id: id, name: "T\(templateIndex)", kind: nil, channel: nil,
                body: "Body \(templateIndex)-\(itemIndex)", createdAt: base, updatedAt: base)
            globalEntries.append(P16Core.historyVersion(
                template: variant, reason: .edit,
                now: base.addingTimeInterval(Double(templateIndex * 10 + itemIndex))))
        }
    }
    let globalPruned = P16Core.pruneHistory(
        entries: globalEntries, maxPerTemplate: 5, maxTotal: 200)
    check("P-16 prune: global cap 200 drops oldest 5 entries",
          globalPruned.count == 200
            && !globalPruned.contains { $0.templateID == globalTemplateIDs[0] }
            && globalPruned.first?.body == "Body 40-4")

    let newestTwo = P16Core.versions(for: templateID, in: many, limit: 2)
    check("P-16 versions(for:): newest first, limit and foreign empty",
          newestTwo.count == 2 && newestTwo.map(\.body) == ["Body 6", "Body 5"]
            && P16Core.versions(for: UUID(), in: many).isEmpty
            && P16Core.versions(for: templateID, in: many, limit: 0).isEmpty)

    let goodVersion = P16Core.historyVersion(
        template: template, reason: .beforeRestore, now: base.addingTimeInterval(40))
    check("P-16 validate version: valid passes",
          P16Core.validate(goodVersion) == nil)
    var tamperedVersion = goodVersion
    tamperedVersion.body += " tampered"
    check("P-16 validate version: tampered body/hash rejected",
          P16Core.validate(tamperedVersion) != nil)
    var wrongBytesVersion = goodVersion
    wrongBytesVersion.bodyBytes += 1
    check("P-16 validate version: wrong byte count rejected",
          P16Core.validate(wrongBytesVersion) != nil)

    // MARK: Diff

    let previous = P16Core.Template(
        id: templateID, name: "Apology", kind: .comment, channel: "X",
        body: "Hi {{author}}, thanks.", createdAt: base, updatedAt: base)
    var current = previous
    current.name = "Apology v2"
    current.kind = .dm
    current.channel = "Discord"
    current.body = String(repeating: "x", count: 220)
        + " {{author}} {{topic}} {{account}} {{unknown}}"
    let diff = P16Core.diff(current: current, previous: previous)
    check("P-16 diff: changed fields fixed order and flags",
          diff.changedFields == ["name", "body", "kind", "channel"]
            && diff.nameChanged && diff.bodyChanged
            && diff.kindChanged && diff.channelChanged && !diff.identical)
    check("P-16 diff: body char delta and placeholders added",
          diff.bodyCharDelta == current.body.count - previous.body.count
            && diff.placeholderAdded == ["topic", "account", "unknown"]
            && diff.placeholderRemoved.isEmpty)
    check("P-16 diff: body preview capped at 160 chars",
          diff.bodyPreview.count <= 160 && diff.bodyPreview.hasSuffix("…")
            && diff.bodyPreview == String(repeating: "x", count: 159) + "…")

    let withoutAuthor = P16Core.Template(
        id: templateID, name: previous.name, kind: previous.kind,
        channel: previous.channel, body: "Hi there!",
        createdAt: base, updatedAt: base)
    let removeDiff = P16Core.diff(current: withoutAuthor, previous: previous)
    check("P-16 diff: removed placeholder reported, only body changed",
          removeDiff.changedFields == ["body"] && removeDiff.placeholderAdded.isEmpty
            && removeDiff.placeholderRemoved == ["author"]
            && removeDiff.bodyCharDelta == "Hi there!".count - previous.body.count)
    let sameDiff = P16Core.diff(current: previous, previous: previous)
    check("P-16 diff: identical template reports no changes",
          sameDiff.identical && sameDiff.changedFields.isEmpty
            && sameDiff.bodyCharDelta == 0 && sameDiff.placeholderAdded.isEmpty
            && sameDiff.placeholderRemoved.isEmpty
            && sameDiff.bodyPreview == previous.body)
    let previousVersion = P16Core.historyVersion(
        template: previous, reason: .edit, now: base)
    let versionDiff = P16Core.diff(current: current, version: previousVersion)
    let templateDiff = P16Core.diff(current: current, previous: previous)
    check("P-16 diff(current:version:): matches template diff",
          versionDiff == templateDiff)

    // MARK: Codable tolerance

    if let decoded = try? JSONDecoder().decode(P16Core.Template.self, from: Data("{}".utf8)) {
        check("P-16 Template decode: missing fields default empty/epoch",
              decoded.name.isEmpty && decoded.body.isEmpty
                && decoded.kind == nil && decoded.channel == nil
                && decoded.createdAt == Date(timeIntervalSince1970: 0)
                && decoded.updatedAt == decoded.createdAt)
    } else {
        check("P-16 Template decode: missing fields default empty/epoch", false)
    }
    let legacyJSON = Data(
        "{\"id\":\"\(templateID.uuidString)\",\"name\":\"Legacy\",\"body\":\"Hello\"}".utf8)
    if let decoded = try? JSONDecoder().decode(P16Core.Template.self, from: legacyJSON) {
        check("P-16 Template decode: legacy missing keys tolerated",
              decoded.id == templateID && decoded.name == "Legacy"
                && decoded.body == "Hello" && decoded.kind == nil
                && decoded.channel == nil
                && decoded.createdAt == Date(timeIntervalSince1970: 0)
                && decoded.updatedAt == decoded.createdAt)
    } else {
        check("P-16 Template decode: legacy missing keys tolerated", false)
    }
    if let data = try? JSONEncoder().encode(current),
       let decoded = try? JSONDecoder().decode(P16Core.Template.self, from: data) {
        check("P-16 Template roundtrip preserves all fields",
              decoded.id == current.id && decoded.name == current.name
                && decoded.kind == current.kind && decoded.channel == current.channel
                && decoded.body == current.body
                && decoded.createdAt == current.createdAt
                && decoded.updatedAt == current.updatedAt)
    } else {
        check("P-16 Template roundtrip preserves all fields", false)
    }
    if let decoded = try? JSONDecoder().decode(P16Core.Version.self, from: Data("{}".utf8)) {
        check("P-16 Version decode: missing fields default safely",
              decoded.name.isEmpty && decoded.body.isEmpty && decoded.reason == .edit
                && decoded.kind == nil && decoded.channel == nil
                && decoded.bodyBytes == 0 && decoded.contentHash.isEmpty
                && decoded.capturedAt == Date(timeIntervalSince1970: 0))
    } else {
        check("P-16 Version decode: missing fields default safely", false)
    }
    if let data = try? JSONEncoder().encode(goodVersion),
       let decoded = try? JSONDecoder().decode(P16Core.Version.self, from: data) {
        check("P-16 Version roundtrip preserves all fields",
              decoded.id == goodVersion.id && decoded.templateID == goodVersion.templateID
                && decoded.capturedAt == goodVersion.capturedAt
                && decoded.reason == goodVersion.reason
                && decoded.name == goodVersion.name && decoded.kind == goodVersion.kind
                && decoded.channel == goodVersion.channel && decoded.body == goodVersion.body
                && decoded.contentHash == goodVersion.contentHash
                && decoded.bodyBytes == goodVersion.bodyBytes)
    } else {
        check("P-16 Version roundtrip preserves all fields", false)
    }

    // MARK: Failure messages

    let sentinel = "SENTINEL-BODY-MUST-NOT-LEAK"
    let failures: [P16Core.Failure] = [
        .invalidInput, .nameConflict, .templateNotFound, .templateLimit,
        .bodyTooLarge, .placeholderTooMany, .historyEmpty, .historyNotFound,
        .confirmRequired, .restoreFailed, .writeFailed,
    ]
    check("P-16 failure: stable codes and messages without body/render data",
          failures.map(\.rawValue) == [
            "invalid-input", "name-conflict", "template-not-found", "template-limit",
            "body-too-large", "placeholder-too-many", "history-empty", "history-not-found",
            "confirm-required", "restore-failed", "write-failed",
          ]
            && failures.allSatisfy { !$0.message.isEmpty && !$0.message.contains(sentinel) }
            && failures.allSatisfy { !$0.message.contains("{{") })

    let rejected = P16Core.render(body: "x {{\(sentinel)}}", context: context)
    check("P-16 render: unknown sentinel token stays raw, message-safe",
          rejected.text == "x {{\(sentinel)}}" && rejected.unknown == [sentinel]
            && rejected.missing == [sentinel])
}
