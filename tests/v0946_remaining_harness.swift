import Foundation

/// v0.9.46 余下六项纯逻辑单测（A-18 / F-18 / W-18 / I-17 / O-21 / P-19）。
/// 由 `tests/main.swift` 聚合入口调用；各 Core 已在 SOURCES。
func testV0946ConversationFork() {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    let id = UUID()
    let m1 = AgentMessage(role: .user, content: "u1")
    let m2 = AgentMessage(role: .assistant, content: "a1")
    let m3 = AgentMessage(role: .user, content: "u2")
    var source = Conversation(id: id, title: "Launch talk", createdAt: base,
                              updatedAt: base, messages: [m1, m2, m3])
    let badSource = ConversationForkCore.makeBranch(source: source, messageID: UUID())
    var rejectsUnknownMessage = false
    if case .failure(.invalidMessage) = badSource { rejectsUnknownMessage = true }
    check("A-18 makeBranch: requires existing message", rejectsUnknownMessage)
    let newID = UUID()
    let forkDate = base.addingTimeInterval(60)
    let branchResult = ConversationForkCore.makeBranch(
        source: source, messageID: m2.id, now: forkDate, newID: newID)
    guard case .success(let branch) = branchResult else {
        check("A-18 makeBranch: success", false)
        return
    }
    check("A-18 makeBranch: copies prefix + system note, new id/title",
          branch.id == newID
            && branch.messages.count == 3
            && branch.messages[0].id == m1.id
            && branch.messages[1].id == m2.id
            && branch.messages[2].role == .system
            && (branch.messages[2].content ?? "").contains("Forked from conversation")
            && branch.title.hasPrefix("Fork: ")
            && branch.createdAt == forkDate && branch.updatedAt == forkDate)
    check("A-18 makeBranch: records forkOrigin without mutating source",
          branch.forkOrigin?.parentConversationID == id
            && branch.forkOrigin?.parentMessageID == m2.id
            && branch.forkOrigin?.forkedAt == forkDate
            && source.forkOrigin == nil
            && source.title == "Launch talk"
            && source.messages.count == 3)
    check("A-18 parentID: fork returns parent, root nil",
          ConversationForkCore.parentID(of: branch) == id
            && ConversationForkCore.parentID(of: source) == nil)

    // 兄弟排序（forkedAt 升序，tie-break id）与 summary
    let b1 = ConversationForkCore.makeBranch(
        source: source, messageID: m1.id, now: base.addingTimeInterval(10)).getOrNil()!
    let b2 = ConversationForkCore.makeBranch(
        source: source, messageID: m2.id, now: base.addingTimeInterval(20)).getOrNil()!
    let b3 = ConversationForkCore.makeBranch(
        source: source, messageID: m3.id, now: base.addingTimeInterval(5)).getOrNil()!
    let all = [source, b1, b2, b3]
    let siblings = ConversationForkCore.siblings(of: b2.id, in: all)
    check("A-18 siblings: same parent sorted by forkedAt",
          siblings.map(\.id) == [b3.id, b1.id, b2.id])
    check("A-18 siblings: root has no siblings",
          ConversationForkCore.siblings(of: source.id, in: all).isEmpty)
    guard let summary2 = ConversationForkCore.summary(for: b2.id, in: all) else {
        check("A-18 summary: branch summary exists", false)
        return
    }
    check("A-18 summary: parent/siblings/depth/root/children",
          summary2.isFork && summary2.parent?.id == id
            && !summary2.parentMissing
            && summary2.depth == 1 && summary2.rootID == id
            && summary2.siblingIndex == 2 && summary2.siblingCount == 3
            && summary2.childrenCount == 0 && !summary2.hasCycle && !summary2.truncated)
    let rootSummary = ConversationForkCore.summary(for: source.id, in: all)
    check("A-18 summary: root isFork false, children counted",
          rootSummary?.isFork == false && rootSummary?.parent == nil
            && rootSummary?.childrenCount == 3
            && rootSummary?.siblingCount == 0
            && rootSummary?.siblingIndex == nil)
    check("A-18 pathToRoot: branch -> source, root -> [root]",
          ConversationForkCore.pathToRoot(id: b2.id, in: all) == [b2.id, id]
            && ConversationForkCore.pathToRoot(id: source.id, in: all) == [source.id]
            && ConversationForkCore.pathToRoot(id: UUID(), in: all).isEmpty)
    // 父会话缺失（回收站/删除）
    let orphan = ConversationForkCore.makeBranch(
        source: source, messageID: m1.id, now: base.addingTimeInterval(30)).getOrNil()!
    let orphanSummary = ConversationForkCore.summary(for: orphan.id, in: [orphan])
    check("A-18 summary: missing parent flagged, no crash",
          orphanSummary?.parentMissing == true && orphanSummary?.parent == nil
            && orphanSummary?.rootID == orphan.id && orphanSummary?.depth == 0)
    // 坏数据环 / 自指
    let cycleAID = UUID()
    let cycleBID = UUID()
    var cycleA = Conversation(id: cycleAID, title: "A", createdAt: base, updatedAt: base, messages: [])
    var cycleB = Conversation(id: cycleBID, title: "B", createdAt: base, updatedAt: base, messages: [])
    cycleA.forkOrigin = .init(parentConversationID: cycleBID, parentMessageID: nil, forkedAt: base)
    cycleB.forkOrigin = .init(parentConversationID: cycleAID, parentMessageID: nil, forkedAt: base)
    let cycleSummary = ConversationForkCore.summary(for: cycleAID, in: [cycleA, cycleB])
    check("A-18 summary: two-node cycle detected, bounded",
          cycleSummary?.hasCycle == true && cycleSummary?.truncated != true)
    let pathCycle = ConversationForkCore.pathToRoot(id: cycleAID, in: [cycleA, cycleB])
    check("A-18 pathToRoot: cycle bounded and keeps start",
          pathCycle.first == cycleAID && pathCycle.count <= 2)
    var selfLoop = source
    selfLoop.forkOrigin = .init(parentConversationID: id, parentMessageID: nil, forkedAt: base)
    let loopSummary = ConversationForkCore.summary(for: id, in: [selfLoop])
    check("A-18 summary: self-parent cycle detected",
          loopSummary?.hasCycle == true && loopSummary?.parent == nil)
    let pathLoop = ConversationForkCore.pathToRoot(id: id, in: [selfLoop])
    check("A-18 pathToRoot: self-cycle bounded", pathLoop == [id])
    // 超深有界
    var chain: [Conversation] = []
    var previous = id
    for index in 0..<(ConversationForkCore.maxDepth + 5) {
        let cid = UUID()
        var c = Conversation(id: cid, title: "C\(index)", createdAt: base,
                             updatedAt: base, messages: [])
        c.forkOrigin = .init(parentConversationID: previous, parentMessageID: nil,
                             forkedAt: base.addingTimeInterval(Double(index)))
        chain.append(c)
        previous = cid
    }
    let deepSummary = ConversationForkCore.summary(for: previous, in: chain)
    check("A-18 summary: deep chain truncated and bounded",
          deepSummary?.truncated == true
            && (deepSummary?.depth ?? 999) <= ConversationForkCore.maxDepth
            && ConversationForkCore.pathToRoot(id: previous, in: chain).count
                <= ConversationForkCore.maxDepth)
    // Codable 往返 + 旧文件缺键
    let data = try? JSONEncoder().encode(branch)
    let decoded = data.flatMap { try? JSONDecoder().decode(Conversation.self, from: $0) }
    check("A-18 codable: forkOrigin roundtrip",
          decoded?.forkOrigin == branch.forkOrigin && decoded?.id == branch.id)
    let legacy = """
    {"id":"\(id.uuidString)","title":"Old","createdAt":0,"updatedAt":0,"messages":[]}
    """.data(using: .utf8)!
    let old = try? JSONDecoder().decode(Conversation.self, from: legacy)
    check("A-18 codable: legacy file without forkOrigin still decodes",
          old != nil && old?.forkOrigin == nil)
}

private extension Result {
    func getOrNil() -> Success? {
        if case .success(let value) = self { return value }
        return nil
    }
}

func testV0946DPPActionArgument() {
    check("F-18 normalizedString: bool/string/null",
          DPPActionArgumentCore.normalizedString(true) == "true"
            && DPPActionArgumentCore.normalizedString(false) == "false"
            && DPPActionArgumentCore.normalizedString(NSNumber(value: true)) == "true"
            && DPPActionArgumentCore.normalizedString(NSNumber(value: false)) == "false"
            && DPPActionArgumentCore.normalizedString("hello") == "hello"
            && DPPActionArgumentCore.normalizedString(NSNull()) == "")
    check("F-18 normalizedString: numbers (int/double/large)",
          DPPActionArgumentCore.normalizedString(3) == "3"
            && DPPActionArgumentCore.normalizedString(NSNumber(value: 3)) == "3"
            && DPPActionArgumentCore.normalizedString(2.5) == "2.5"
            && DPPActionArgumentCore.normalizedString(NSNumber(value: 2.5)) == "2.5"
            && DPPActionArgumentCore.normalizedString(Double.nan).isEmpty == false
            && DPPActionArgumentCore.normalizedString(Double.infinity).isEmpty == false)
    // 回归：JSONSerialization 数字 0/1 通过 as? Bool 也会桥接，不能误转成 true/false。
    check("F-18 normalizedString: numeric 0/1 are numbers, not booleans",
          DPPActionArgumentCore.normalizedString(0) == "0"
            && DPPActionArgumentCore.normalizedString(1) == "1"
            && DPPActionArgumentCore.normalizedString(NSNumber(value: 0)) == "0"
            && DPPActionArgumentCore.normalizedString(NSNumber(value: 1)) == "1"
            && DPPActionArgumentCore.normalizedString(NSNumber(value: true)) == "true"
            && DPPActionArgumentCore.normalizedString(NSNumber(value: false)) == "false")

    let params: [String: DesireProtocol.ProtocolParam] = [
        "topic": .init(type: "string", description: "Topic", required: true),
        "count": .init(type: "number", description: nil, required: true),
        "confirm": .init(type: "boolean", description: "Confirm", required: false),
        "tag": .init(type: nil, description: nil, required: false),
    ]
    let action = DesireProtocol.ProtocolAction(name: "opsCompose", params: params)
    let unknown = DPPActionArgumentCore.validate(
        action: nil, actionName: "missing", args: [:], availableActions: ["opsCompose"])
    check("F-18 validate: unknown action carries available list",
          unknown.failureCode == "unknown-action"
            && unknown.failureMessage.contains("Unknown action 'missing'")
            && unknown.failureMessage.contains("opsCompose"))
    let emptyName = DPPActionArgumentCore.validate(action: action, actionName: "  ", args: [:])
    check("F-18 validate: empty action name -> invalid-input",
          emptyName.failureCode == "invalid-input")
    let missingBoth = DPPActionArgumentCore.validate(action: action, actionName: "opsCompose", args: [:])
    guard case .failure(let missingIssue) = missingBoth else {
        check("F-18 validate: missing required fails", false)
        return
    }
    check("F-18 validate: missing required sorted + missing list",
          missingIssue.code == .missingRequired && missingIssue.missing == ["count", "topic"]
            && missingIssue.message.contains("count, topic"))
    let nullRequired = DPPActionArgumentCore.validate(
        action: action, actionName: "opsCompose", args: ["topic": NSNull(), "count": 1])
    check("F-18 validate: NSNull counts as missing",
          nullRequired.failureCode == "missing-required"
            && nullRequired.failureMessage.contains("topic"))
    let valid = DPPActionArgumentCore.validate(
        action: action, actionName: "opsCompose",
        args: ["topic": "launch", "count": 3, "confirm": true, "extra": "x"])
    check("F-18 validate: valid normalizes strings + keeps unknown keys",
          valid.successValue?["topic"] == "launch"
            && valid.successValue?["count"] == "3"
            && valid.successValue?["confirm"] == "true"
            && valid.successValue?["extra"] == "x")
    let boolString = DPPActionArgumentCore.validate(
        action: action, actionName: "opsCompose",
        args: ["topic": "t", "count": "4.5", "confirm": "TRUE"])
    check("F-18 validate: numeric string + case-insensitive bool string",
          boolString.successValue?["count"] == "4.5"
            && boolString.successValue?["confirm"] == "true")
    for badNumber in ["three", "nan", "inf", "NaN", "Infinity", ""] {
        let result = DPPActionArgumentCore.validate(
            action: action, actionName: "opsCompose",
            args: ["topic": "t", "count": badNumber])
        check("F-18 validate: number rejects '\(badNumber)'",
              result.failureCode == "invalid-number"
                && result.failureMessage.contains("argument 'count' expects a number"))
    }
    let nonFinite = DPPActionArgumentCore.validate(
        action: action, actionName: "opsCompose",
        args: ["topic": "t", "count": Double.nan])
    check("F-18 validate: non-finite Double rejected",
          nonFinite.failureCode == "invalid-number")
    for badBool in ["maybe", "1", "yes", 1] as [Any] {
        let result = DPPActionArgumentCore.validate(
            action: action, actionName: "opsCompose",
            args: ["topic": "t", "count": 1, "confirm": badBool])
        check("F-18 validate: boolean rejects \(badBool)",
              result.failureCode == "invalid-boolean")
    }
    let optionalMissing = DPPActionArgumentCore.validate(
        action: action, actionName: "opsCompose", args: ["topic": "t", "count": 1])
    check("F-18 validate: optional boolean absent is valid",
          optionalMissing.successValue?["topic"] == "t")
    check("F-18 missingRequired helper",
          DPPActionArgumentCore.missingRequired(params: params, args: ["count": 1]) == ["topic"]
            && DPPActionArgumentCore.missingRequired(params: nil, args: [:]).isEmpty)
    let described = DPPActionArgumentCore.describeParams(params)
    check("F-18 describeParams: sorted, required/type/description only",
          described.map { $0["name"] as? String } == ["confirm", "count", "tag", "topic"]
            && described.first(where: { $0["name"] as? String == "count" })?["required"] as? Bool == true
            && described.first(where: { $0["name"] as? String == "tag" })?["type"] == nil
            && DPPActionArgumentCore.describeParams(nil).isEmpty)

    // Studio validate 可选 actionPreflight
    let proto = DesireProtocol(actions: [action])
    let plainReport = DPPStudioValidationCore.validate(
        protocol: proto, name: "demo", hosts: ["example.com"], pathPrefixes: ["/"])
    check("F-18 Studio validate: no action -> key absent",
          plainReport.actionPreflight == nil
            && plainReport.bridgeJSON["actionPreflight"] == nil)
    let preflightOK = DPPStudioValidationCore.validate(
        protocol: proto, name: "demo", hosts: ["example.com"], pathPrefixes: ["/"],
        preflightAction: "opsCompose",
        preflightArgs: ["topic": "t", "count": 2, "confirm": false])
    check("F-18 Studio validate: valid actionPreflight",
          preflightOK.actionPreflight?.valid == true
            && preflightOK.actionPreflight?.normalizedArgCount == 3
            && (preflightOK.bridgeJSON["actionPreflight"] as? [String: Any])?["valid"] as? Bool == true)
    let preflightMissing = DPPStudioValidationCore.validate(
        protocol: proto, name: "demo", hosts: ["example.com"], pathPrefixes: ["/"],
        preflightAction: "opsCompose", preflightArgs: ["topic": "t"])
    check("F-18 Studio validate: missing actionPreflight reports code/missing",
          preflightMissing.actionPreflight?.valid == false
            && preflightMissing.actionPreflight?.code == "missing-required"
            && preflightMissing.actionPreflight?.missing == ["count"])
    let preflightNoProto = DPPStudioValidationCore.validate(
        protocol: nil, rawJSONError: "bad", name: "demo", hosts: ["example.com"],
        pathPrefixes: ["/"], preflightAction: "opsCompose")
    check("F-18 Studio validate: unreadable protocol -> no-protocol",
          preflightNoProto.actionPreflight?.valid == false
            && preflightNoProto.actionPreflight?.code == "no-protocol")
    check("F-18 Issue conforms Error and codes raw values",
          (DPPActionArgumentCore.Issue(code: .invalidInput, message: "x", field: nil,
                                       missing: [], invalid: []) as Error) is DPPActionArgumentCore.Issue
            && DPPActionArgumentCore.Failure.unknownAction.rawValue == "unknown-action"
            && DPPActionArgumentCore.Failure.missingRequired.rawValue == "missing-required"
            && DPPActionArgumentCore.Failure.invalidNumber.rawValue == "invalid-number"
            && DPPActionArgumentCore.Failure.invalidBoolean.rawValue == "invalid-boolean")
}

private extension Result where Failure == DPPActionArgumentCore.Issue {
    var failureCode: String? {
        if case .failure(let issue) = self { return issue.code.rawValue }
        return nil
    }
    var failureMessage: String {
        if case .failure(let issue) = self { return issue.message }
        return ""
    }
    var successValue: Success? {
        if case .success(let value) = self { return value }
        return nil
    }
}

func testV0946TriggerDecisionLog() {
    let target = UUID()
    let runID = UUID()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    check("W-18 constants: caps and vocabulary",
          TriggerDecisionLogCore.maxEntries == 200
            && TriggerDecisionLogCore.detailMax == 160
            && TriggerDecisionLogCore.targetNameMax == 120
            && TriggerDecisionLogCore.Source.webhook == "webhook"
            && TriggerDecisionLogCore.Outcome.fired == "fired"
            && TriggerDecisionLogCore.Outcome.accepted == "accepted"
            && TriggerDecisionLogCore.Surface.workflow == "workflow")
    let longName = String(repeating: "a", count: 200)
    let entry = TriggerDecisionLogCore.Entry(
        id: UUID(), at: now, surface: "task", targetID: target,
        targetName: "  deploy\n  hook  " + longName, source: "webhook",
        outcome: "fired", reasonCode: "  FIRED ", detail: "  line1\n\ttab\u{0007}  value  ",
        runID: runID)
    check("W-18 entry: sanitizes name/reason/detail and preserves ids",
          entry.targetID == target && entry.runID == runID
            && entry.reasonCode == "fired"
            && !entry.targetName.contains("\n")
            && entry.targetName.count <= TriggerDecisionLogCore.targetNameMax
            && entry.detail == "line1 tab value")
    let detailLong = TriggerDecisionLogCore.safeDetail(String(repeating: "x", count: 400))
    check("W-18 safeDetail: truncates and rejects empty/control-only",
          detailLong?.count == TriggerDecisionLogCore.detailMax
            && TriggerDecisionLogCore.safeDetail("  \n\t  ") == nil
            && TriggerDecisionLogCore.safeDetail(nil) == nil)
    check("W-18 sanitizedReasonCode: nil/empty/invalid",
          TriggerDecisionLogCore.sanitizedReasonCode(nil) == nil
            && TriggerDecisionLogCore.sanitizedReasonCode(" !!! ") == nil
            && TriggerDecisionLogCore.sanitizedReasonCode("Missing-Required") == "missing-required")
    var entries: [TriggerDecisionLogCore.Entry] = []
    let a = TriggerDecisionLogCore.Entry(at: now, surface: "task", targetID: target,
                                         targetName: "A", source: "folder", outcome: "fired")
    let b = TriggerDecisionLogCore.Entry(at: now.addingTimeInterval(1), surface: "task",
                                         targetID: target, targetName: "B", source: "folder",
                                         outcome: "throttled")
    TriggerDecisionLogCore.append(a, to: &entries)
    TriggerDecisionLogCore.append(b, to: &entries)
    check("W-18 append: newest first",
          entries.map(\.id) == [b.id, a.id])
    TriggerDecisionLogCore.append(a, to: &entries)
    check("W-18 append: same id not duplicated, moves to front",
          entries.count == 2 && entries.map(\.id) == [a.id, b.id])
    for index in 0..<205 {
        TriggerDecisionLogCore.append(
            TriggerDecisionLogCore.Entry(at: now.addingTimeInterval(Double(index + 2)),
                                         surface: "task", targetID: target,
                                         targetName: "T\(index)", source: "manual",
                                         outcome: "ignored"),
            to: &entries)
    }
    check("W-18 append: cap 200 keeps newest",
          entries.count == 200 && entries.first?.targetName == "T204"
            && !entries.contains(where: { $0.targetName == "A" }))
    var small: [TriggerDecisionLogCore.Entry] = []
    for index in 0..<5 {
        TriggerDecisionLogCore.append(
            TriggerDecisionLogCore.Entry(surface: "task", targetID: target,
                                         targetName: "S\(index)",
                                         source: "manual", outcome: "fired"),
            to: &small, max: 3)
    }
    check("W-18 append: custom max honored",
          small.count == 3 && small.map(\.targetName) == ["S4", "S3", "S2"])
    let filteredSurface = TriggerDecisionLogCore.filtered(
        [b, a], surface: "task", targetID: target, limit: 1)
    check("W-18 filtered: surface/target/limit",
          filteredSurface.count == 1 && filteredSurface.first?.id == b.id
            && TriggerDecisionLogCore.filtered([a, b], surface: "workflow").isEmpty
            && TriggerDecisionLogCore.filtered([a, b], limit: 0).count == 1
            && TriggerDecisionLogCore.filtered([a, b], limit: 999).count == 2)
    let summary = TriggerDecisionLogCore.summary([a, b, b])
    check("W-18 summary: counts outcomes",
          summary["fired"] == 1 && summary["throttled"] == 2)
    let data = try? JSONEncoder().encode(entry)
    let decoded = data.flatMap { try? JSONDecoder().decode(TriggerDecisionLogCore.Entry.self, from: $0) }
    check("W-18 entry Codable roundtrip",
          decoded?.id == entry.id && decoded?.at == entry.at
            && decoded?.targetID == target && decoded?.runID == runID
            && decoded?.detail == entry.detail)
    check("W-18 Entry optional fields default nil",
          TriggerDecisionLogCore.Entry(surface: "workflow", targetID: target,
                                       targetName: "X", source: "webhook",
                                       outcome: "accepted").runID == nil)
}

func testV0946ImageFrameRoundtrip() {
    let layerIDs = Set((0..<5).map { _ in UUID() })
    let ids = Array(layerIDs.prefix(3))
    let delays = [0.1, 0.2, 0.3]
    let ok = ImageFrameRoundtripCore.sanitize(frameSequence: ids, frameDelays: delays,
                                              layerIDs: layerIDs)
    check("I-17 sanitize: valid sequence+delays preserved",
          ok.frameSequence == ids && ok.frameDelays == delays && ok.warning == nil)
    let noFrames = ImageFrameRoundtripCore.sanitize(frameSequence: nil, frameDelays: nil,
                                                    layerIDs: layerIDs)
    check("I-17 sanitize: no sequence -> nil/nil no warning",
          noFrames.frameSequence == nil && noFrames.frameDelays == nil && noFrames.warning == nil)
    let orphanDelays = ImageFrameRoundtripCore.sanitize(frameSequence: nil, frameDelays: [0.1],
                                                        layerIDs: layerIDs)
    check("I-17 sanitize: delays without sequence dropped + warning",
          orphanDelays.frameSequence == nil && orphanDelays.frameDelays == nil
            && orphanDelays.warning == .invalidDelays)
    let empty = ImageFrameRoundtripCore.sanitize(frameSequence: [], frameDelays: nil,
                                                 layerIDs: layerIDs)
    check("I-17 sanitize: empty sequence drops both + frames-invalid",
          empty.frameSequence == nil && empty.frameDelays == nil
            && empty.warning?.rawValue == "frames-invalid")
    let tooMany = ImageFrameRoundtripCore.sanitize(
        frameSequence: Array(0...FrameSequenceEditCore.maxFrames).map { _ in UUID() },
        frameDelays: nil, layerIDs: Set((0...FrameSequenceEditCore.maxFrames).map { _ in UUID() }))
    check("I-17 sanitize: over max frames dropped", tooMany.warning == .droppedFrames)
    let duplicate = ImageFrameRoundtripCore.sanitize(frameSequence: [ids[0], ids[0]],
                                                     frameDelays: nil, layerIDs: layerIDs)
    check("I-17 sanitize: duplicate ids dropped", duplicate.warning == .droppedFrames)
    let missingLayer = ImageFrameRoundtripCore.sanitize(frameSequence: [ids[0], UUID()],
                                                        frameDelays: nil, layerIDs: layerIDs)
    check("I-17 sanitize: missing layer id dropped", missingLayer.warning == .droppedFrames)
    let seqOnly = ImageFrameRoundtripCore.sanitize(frameSequence: ids, frameDelays: nil,
                                                   layerIDs: layerIDs)
    check("I-17 sanitize: sequence kept when delays nil",
          seqOnly.frameSequence == ids && seqOnly.frameDelays == nil && seqOnly.warning == nil)
    let mismatch = ImageFrameRoundtripCore.sanitize(frameSequence: ids, frameDelays: [0.1],
                                                    layerIDs: layerIDs)
    check("I-17 sanitize: delays count mismatch keeps sequence and drops delays",
          mismatch.frameSequence == ids && mismatch.frameDelays == nil
            && mismatch.warning == .invalidDelays)
    let nonFinite = ImageFrameRoundtripCore.sanitize(frameSequence: [ids[0], ids[1]],
                                                     frameDelays: [0.1, Double.nan],
                                                     layerIDs: layerIDs)
    check("I-17 sanitize: NaN delay dropped",
          nonFinite.frameSequence == [ids[0], ids[1]] && nonFinite.frameDelays == nil
            && nonFinite.warning == .invalidDelays)
    let infinite = ImageFrameRoundtripCore.sanitize(frameSequence: [ids[0]],
                                                    frameDelays: [Double.infinity],
                                                    layerIDs: layerIDs)
    check("I-17 sanitize: infinite delay dropped", infinite.warning == .invalidDelays)
    let tooFast = ImageFrameRoundtripCore.sanitize(frameSequence: [ids[0]],
                                                   frameDelays: [0.01], layerIDs: layerIDs)
    check("I-17 sanitize: delay below min dropped", tooFast.warning == .invalidDelays)
    let tooSlow = ImageFrameRoundtripCore.sanitize(frameSequence: [ids[0]],
                                                   frameDelays: [10.1], layerIDs: layerIDs)
    check("I-17 sanitize: delay above max dropped", tooSlow.warning == .invalidDelays)
    let minDelay = ImageFrameRoundtripCore.sanitize(frameSequence: [ids[0]],
                                                    frameDelays: [FrameSequenceEditCore.minDelay],
                                                    layerIDs: layerIDs)
    let maxDelay = ImageFrameRoundtripCore.sanitize(frameSequence: [ids[0]],
                                                    frameDelays: [FrameSequenceEditCore.maxDelay],
                                                    layerIDs: layerIDs)
    check("I-17 sanitize: min/max delay boundaries accepted",
          minDelay.warning == nil && maxDelay.warning == nil)
    let customCap = ImageFrameRoundtripCore.sanitize(
        frameSequence: [ids[0], ids[1]], frameDelays: nil,
        layerIDs: layerIDs, maxFrames: 1)
    check("I-17 sanitize: custom maxFrames respected", customCap.warning == .droppedFrames)

    // Manifest encode/decode
    var record = ImageEditorProjectManifest.LayerRecord(id: ids[0], name: "L")
    record.hasBitmap = true
    var manifest = ImageEditorProjectManifest(
        canvasWidth: 100, canvasHeight: 80, activeLayerID: ids[0],
        layers: [record], groups: [])
    let encoder = JSONEncoder()
    let plainData = try? encoder.encode(manifest)
    let plainObj = plainData.flatMap {
        try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
    } ?? nil
    check("I-17 manifest encode: no-frame project omits frame keys",
          plainObj != nil && plainObj?["frameSequence"] == nil
            && plainObj?["frameDelays"] == nil)
    let legacyJSON = #"{"version":1,"canvasWidth":10,"canvasHeight":10,"activeLayerID":"\#(ids[0].uuidString)","layers":[{"id":"\#(ids[0].uuidString)","name":"L"}],"groups":[]}"#
    let decodedLegacy = try? JSONDecoder().decode(
        ImageEditorProjectManifest.self, from: Data(legacyJSON.utf8))
    check("I-17 manifest decode: legacy missing keys -> nil",
          decodedLegacy != nil && decodedLegacy?.frameSequence == nil
            && decodedLegacy?.frameDelays == nil)
    manifest.frameSequence = ids
    manifest.frameDelays = delays
    let rangedData = try? encoder.encode(manifest)
    let decodedRanged = rangedData.flatMap {
        try? JSONDecoder().decode(ImageEditorProjectManifest.self, from: $0)
    }
    check("I-17 manifest roundtrip: frame fields survive",
          decodedRanged?.frameSequence == ids && decodedRanged?.frameDelays == delays
            && decodedRanged == manifest)
    let wrongType = #"{"version":1,"canvasWidth":10,"canvasHeight":10,"activeLayerID":"\#(ids[0].uuidString)","layers":[{"id":"\#(ids[0].uuidString)","name":"L"}],"groups":[],"frameSequence":"bad","frameDelays":[0.1]}"#
    let decodedWrong = try? JSONDecoder().decode(
        ImageEditorProjectManifest.self, from: Data(wrongType.utf8))
    check("I-17 manifest decode: wrong-type frameSequence ignored",
          decodedWrong != nil && decodedWrong?.frameSequence == nil
            && decodedWrong?.frameDelays == [0.1])
    check("I-17 warning raw values",
          ImageFrameRoundtripCore.Warning.droppedFrames.rawValue == "frames-invalid"
            && ImageFrameRoundtripCore.Warning.invalidDelays.rawValue == "frame-delays-invalid")
}

func testV0946SpreadsheetDialect() {
    let comma = "a,b\n1,2\n".data(using: .utf8)!
    let detectedComma = SpreadsheetTextDialectCore.detect(from: comma)
    check("O-21 detect: comma LF trailing",
          detectedComma?.dialect.encoding == .utf8
            && detectedComma?.dialect.delimiter == ","
            && detectedComma?.dialect.newline == .lf
            && detectedComma?.dialect.trailingNewline == true
            && detectedComma?.dialect.hasUTF8BOM == false
            && detectedComma?.text == "a,b\n1,2\n")
    let semicolon = "a;b\r\n1;2\r\n".data(using: .utf8)!
    let detectedSemi = SpreadsheetTextDialectCore.detect(from: semicolon)
    check("O-21 detect: semicolon CRLF",
          detectedSemi?.dialect.delimiter == ";"
            && detectedSemi?.dialect.newline == .crlf
            && detectedSemi?.dialect.trailingNewline == true)
    let tsv = "a\tb\n1\t2".data(using: .utf8)!
    let detectedTSV = SpreadsheetTextDialectCore.detect(from: tsv)
    check("O-21 detect: tab no trailing newline",
          detectedTSV?.dialect.delimiter == "\t"
            && detectedTSV?.dialect.trailingNewline == false)
    let bomData = Data([0xEF, 0xBB, 0xBF]) + "a,b\r\n1,2".data(using: .utf8)!
    let detectedBOM = SpreadsheetTextDialectCore.detect(from: bomData)
    check("O-21 detect: UTF-8 BOM stripped from text and flagged",
          detectedBOM?.dialect.hasUTF8BOM == true
            && detectedBOM?.dialect.encoding == .utf8
            && detectedBOM?.text == "a,b\r\n1,2")
    let quoted = "a;\"b\nc\"\r\n1;2\r\n".data(using: .utf8)!
    let detectedQuoted = SpreadsheetTextDialectCore.detect(from: quoted)
    check("O-21 detect: quoted newline/semicolon don't skew first-line sniff",
          detectedQuoted?.dialect.delimiter == ";"
            && detectedQuoted?.dialect.newline == .crlf)
    let crOnly = "a,b\r1,2\r".data(using: .utf8)!
    let detectedCR = SpreadsheetTextDialectCore.detect(from: crOnly)
    check("O-21 detect: CR-only newline", detectedCR?.dialect.newline == .cr)
    let gbData = "标题,数值\n你好,42\n".data(using: SpreadsheetTextDialectCore.gb18030Encoding)!
    let detectedGB = SpreadsheetTextDialectCore.detect(from: gbData)
    check("O-21 detect: GB18030 fallback decodes Chinese",
          detectedGB?.dialect.encoding == .gb18030
            && detectedGB?.text.contains("标题,数值") == true
            && detectedGB?.dialect.delimiter == ",")
    let invalidDetected = SpreadsheetTextDialectCore.detect(from: Data([0xFF, 0xFF, 0xFF]))
    check("O-21 detect: invalid bytes -> nil",
          invalidDetected.map { _ in false } ?? true)
    let empty = SpreadsheetTextDialectCore.detect(from: Data())!
    check("O-21 detect: empty input defaults",
          empty.dialect.delimiter == "," && empty.dialect.newline == .lf
            && empty.dialect.trailingNewline == false && empty.text.isEmpty)

    check("O-21 defaultDialect: tsv tab, csv comma",
          SpreadsheetTextDialectCore.defaultDialect(forExtension: "tsv").delimiter == "\t"
            && SpreadsheetTextDialectCore.defaultDialect(forExtension: "csv").delimiter == ","
            && SpreadsheetTextDialectCore.defaultDialect(forExtension: "csv").newline == .lf)
    let escaped = SpreadsheetTextDialectCore.delimitedLine(
        ["a,b", "c\"d", "e\nf", "plain"], delimiter: ",")
    check("O-21 delimitedLine: quotes delimiter/quote/newline",
          escaped == "\"a,b\",\"c\"\"d\",\"e\nf\",plain")
    let csvData = SpreadsheetTextDialectCore.encode(
        rows: [["a,b", "c\"d"], ["1", "2"]],
        dialect: .init(encoding: .utf8, delimiter: ",", hasUTF8BOM: false,
                       newline: .crlf, trailingNewline: true))!
    check("O-21 encode: CRLF + escaping + trailing",
          String(data: csvData, encoding: .utf8) == "\"a,b\",\"c\"\"d\"\r\n1,2\r\n")
    let bomEncoded = SpreadsheetTextDialectCore.encode(
        rows: [["x", "y"]],
        dialect: .init(encoding: .utf8, delimiter: ";", hasUTF8BOM: true,
                       newline: .lf, trailingNewline: false))!
    check("O-21 encode: BOM bytes + semicolon + no trailing",
          Array(bomEncoded.prefix(3)) == [0xEF, 0xBB, 0xBF]
            && String(data: bomEncoded.dropFirst(3), encoding: .utf8) == "x;y")
    let gbDialect = SpreadsheetTextDialectCore.SpreadsheetTextDialect(
        encoding: .gb18030, delimiter: ",", hasUTF8BOM: false,
        newline: .lf, trailingNewline: true)
    let gbEncoded = SpreadsheetTextDialectCore.encode(rows: [["中文", "数值"]], dialect: gbDialect)
    let gbDecoded = gbEncoded.flatMap { String(data: $0, encoding: SpreadsheetTextDialectCore.gb18030Encoding) }
    check("O-21 encode: GB18030 roundtrip",
          gbDecoded == "中文,数值\n" && gbEncoded.flatMap { String(data: $0, encoding: .utf8) } == nil)
    let unsupported = SpreadsheetTextDialectCore.encode(
        rows: [["\u{FFFE}"]], dialect: gbDialect)
    check("O-21 encode: GB18030 unrepresentable returns nil", unsupported == nil)
    let emptyEncode = SpreadsheetTextDialectCore.encode(
        rows: [], dialect: SpreadsheetTextDialectCore.defaultDialect(forExtension: "csv"))
    check("O-21 encode: empty rows -> newline only",
          emptyEncode.flatMap { String(data: $0, encoding: .utf8) } == "\n")
    check("O-21 summary/labels",
          SpreadsheetTextDialectCore.delimiterLabel(",") == "comma"
            && SpreadsheetTextDialectCore.delimiterLabel(";") == "semicolon"
            && SpreadsheetTextDialectCore.delimiterLabel("\t") == "tab"
            && SpreadsheetTextDialectCore.summaryKey(
                .init(encoding: .gb18030, delimiter: ";", hasUTF8BOM: true,
                      newline: .crlf, trailingNewline: true)) == "semicolon|gb18030|bom|crlf")
    let bridge = SpreadsheetTextDialectCore.bridgeJSON(
        .init(encoding: .utf8, delimiter: "\t", hasUTF8BOM: false,
              newline: .lf, trailingNewline: true))
    check("O-21 bridgeJSON fields",
          bridge["encoding"] as? String == "utf8"
            && bridge["delimiterLabel"] as? String == "tab"
            && bridge["hasUTF8BOM"] as? Bool == false
            && bridge["newline"] as? String == "lf")
    // SpreadsheetBuffer 旧输出保持
    check("O-21 SpreadsheetBuffer csvText/tsvText unchanged defaults",
          SpreadsheetBuffer.csvText(rows: [["a", "b,c"], ["1", "2"]]) == "a,\"b,c\"\n1,2\n"
            && SpreadsheetBuffer.tsvText(rows: [["a", "b"], ["1", "2"]]) == "a\tb\n1\t2\n")
    check("O-21 Sheet.textDialect defaults nil",
          SpreadsheetReader.Sheet(name: "s", rows: []).textDialect == nil)
}

func testV0946PromotionRunbookEdit() {
    let campaignID = UUID()
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    let existing = PromotionRunbookStep(
        id: UUID(), offsetDays: 0, title: "Existing", kind: .prepare,
        platform: "X", capability: "opsCompose", isDone: false, doneAt: nil, note: "")
    let draft = PromotionRunbookEditCore.Draft(
        title: "  Confirm cover  ", offsetDays: 2, kind: .followUp,
        platform: " X ", capability: "opsReply", note: "  Wait\r\nfor design  ")
    guard case .success(let added) = PromotionRunbookEditCore.addStep(
        to: [existing], draft: draft, now: base) else {
        check("P-19 addStep: valid success", false)
        return
    }
    guard let newStep = added.last else {
        check("P-19 addStep: appended step exists", false)
        return
    }
    check("P-19 addStep: trims title/platform, keeps note newline, defaults false",
          added.count == 2 && newStep.title == "Confirm cover"
            && newStep.offsetDays == 2 && newStep.kind == .followUp
            && newStep.platform == "X" && newStep.capability == "opsReply"
            && newStep.note == "Wait\nfor design"
            && newStep.isDone == false && newStep.doneAt == nil)
    let badDraftCases: [(PromotionRunbookEditCore.Draft, PromotionRunbookEditCore.Failure)] = [
        (PromotionRunbookEditCore.Draft(title: "   "), .invalidTitle),
        (PromotionRunbookEditCore.Draft(title: String(repeating: "a", count: 121)), .invalidTitle),
        (PromotionRunbookEditCore.Draft(title: "A\u{0007}B"), .invalidTitle),
        (PromotionRunbookEditCore.Draft(title: "T", offsetDays: -31), .invalidOffset),
        (PromotionRunbookEditCore.Draft(title: "T", offsetDays: 366), .invalidOffset),
        (PromotionRunbookEditCore.Draft(title: "T", platform: String(repeating: "p", count: 41)), .invalidPlatform),
        (PromotionRunbookEditCore.Draft(title: "T", platform: "X\nY"), .invalidPlatform),
        (PromotionRunbookEditCore.Draft(title: "T", capability: "1abc"), .invalidCapability),
        (PromotionRunbookEditCore.Draft(title: "T", capability: "bad space"), .invalidCapability),
        (PromotionRunbookEditCore.Draft(title: "T", capability: String(repeating: "a", count: 33)), .invalidCapability),
        (PromotionRunbookEditCore.Draft(title: "T", note: String(repeating: "n", count: 2001)), .invalidNote),
    ]
    for (bad, failure) in badDraftCases {
        check("P-19 addStep rejects \(failure.rawValue)",
              PromotionRunbookEditCore.addStep(to: [], draft: bad) == .failure(failure))
    }
    let forty = (0..<PromotionRunbookEditCore.maxSteps).map { index in
        PromotionRunbookStep(id: UUID(), offsetDays: 0, title: "S\(index)", kind: .prepare)
    }
    check("P-19 addStep: 41st step rejected too-many-steps",
          PromotionRunbookEditCore.addStep(
            to: forty, draft: PromotionRunbookEditCore.Draft(title: "Extra"))
            == .failure(.tooManySteps))
    let dupID = newStep.id
    check("P-19 addStep: duplicate id rejected",
          PromotionRunbookEditCore.addStep(
            to: added, draft: PromotionRunbookEditCore.Draft(title: "Dup"),
            newID: dupID) == .failure(.duplicateStep))

    // update
    let updated = PromotionRunbookEditCore.updateStep(
        in: [existing], id: existing.id,
        patch: .init(title: "Updated", platform: "", capability: "", note: "Note\nline"))
    guard case .success(let updatedSteps) = updated, let u = updatedSteps.first else {
        check("P-19 updateStep: valid", false)
        return
    }
    check("P-19 updateStep: only patched fields change; empty clears",
          updatedSteps.count == 1 && u.id == existing.id && u.title == "Updated"
            && u.offsetDays == 0 && u.kind == .prepare && u.platform.isEmpty
            && u.capability == nil && u.note == "Note\nline" && u.isDone == false)
    check("P-19 updateStep: missing step rejected",
          PromotionRunbookEditCore.updateStep(
            in: [existing], id: UUID(), patch: .init(title: "X"))
            == .failure(.stepNotFound))
    check("P-19 updateStep: invalid patch leaves data (failure)",
          PromotionRunbookEditCore.updateStep(
            in: [existing], id: existing.id, patch: .init(title: " "))
            == .failure(.invalidTitle))
    let doneExisting = PromotionRunbookStep(
        id: existing.id, offsetDays: 0, title: "Existing", kind: .prepare,
        isDone: true, doneAt: base.addingTimeInterval(-5), note: "old")
    guard case .success(let keptDone) = PromotionRunbookEditCore.updateStep(
        in: [doneExisting], id: existing.id, patch: .init(note: "new")),
          let kept = keptDone.first else {
        check("P-19 updateStep preserves done state", false)
        return
    }
    check("P-19 updateStep: preserves isDone/doneAt",
          kept.isDone == true && kept.doneAt == doneExisting.doneAt && kept.note == "new")

    // remove
    guard case .success(let removed) = PromotionRunbookEditCore.removeStep(
        in: added, id: existing.id) else {
        check("P-19 removeStep: valid", false)
        return
    }
    check("P-19 removeStep: removes and keeps order",
          removed.map(\.id) == [newStep.id])
    check("P-19 removeStep: missing rejected",
          PromotionRunbookEditCore.removeStep(in: added, id: UUID()) == .failure(.stepNotFound))

    // move
    let second = PromotionRunbookStep(offsetDays: 1, title: "Second", kind: .metrics)
    let two = [existing, second]
    guard case .success(let movedDown) = PromotionRunbookEditCore.moveStep(
        in: two, id: existing.id, direction: .down) else {
        check("P-19 moveStep: down success", false)
        return
    }
    check("P-19 moveStep: swap down/up",
          movedDown.map(\.id) == [second.id, existing.id]
            && PromotionRunbookEditCore.moveStep(
                in: two, id: second.id, direction: .up) == .success(movedDown))
    check("P-19 moveStep: boundary/missing rejected",
          PromotionRunbookEditCore.moveStep(in: two, id: existing.id, direction: .up)
            == .failure(.cannotMove)
            && PromotionRunbookEditCore.moveStep(in: two, id: second.id, direction: .down)
            == .failure(.cannotMove)
            && PromotionRunbookEditCore.moveStep(in: two, id: UUID(), direction: .up)
            == .failure(.stepNotFound))
    let single = [existing]
    check("P-19 moveStep: single step cannot move",
          PromotionRunbookEditCore.moveStep(in: single, id: existing.id, direction: .up)
            == .failure(.cannotMove))

    // mark
    guard case .success(let marked) = PromotionRunbookEditCore.markStep(
        in: [existing], id: existing.id, done: true, now: base), let markedStep = marked.first else {
        check("P-19 markStep: done succeeds", false)
        return
    }
    check("P-19 markStep: done sets doneAt now",
          markedStep.isDone == true && markedStep.doneAt == base)
    let later = base.addingTimeInterval(100)
    guard case .success(let markedAgain) = PromotionRunbookEditCore.markStep(
        in: marked, id: existing.id, done: true, now: later), let sameStep = markedAgain.first else {
        check("P-19 markStep: re-done idempotent", false)
        return
    }
    check("P-19 markStep: re-mark preserves original doneAt",
          sameStep.doneAt == base)
    guard case .success(let undone) = PromotionRunbookEditCore.markStep(
        in: marked, id: existing.id, done: false, now: later), let undoneStep = undone.first else {
        check("P-19 markStep: undone succeeds", false)
        return
    }
    check("P-19 markStep: undo clears doneAt",
          undoneStep.isDone == false && undoneStep.doneAt == nil)
    check("P-19 markStep: missing rejected",
          PromotionRunbookEditCore.markStep(in: marked, id: UUID(), done: true)
            == .failure(.stepNotFound))

    // progress 与发布帖派生
    let publishStep = PromotionRunbookStep(offsetDays: 0, title: "Publish X",
                                           kind: .publish, platform: "X")
    let published = PromotionPost(campaignID: campaignID, platform: "X", title: "T",
                                  body: "B", status: .published, publishedAt: base)
    let otherCampaignPost = PromotionPost(campaignID: UUID(), platform: "X", title: "T",
                                          body: "B", status: .published, publishedAt: base)
    check("P-19 progress: published matching campaign/platform satisfies",
          PromotionRunbook.progress(steps: [publishStep], campaignID: campaignID,
                                    posts: [published]).done == 1
            && PromotionRunbook.progress(steps: [publishStep], campaignID: campaignID,
                                         posts: [otherCampaignPost]).done == 0)
    check("P-19 progress: done step counts",
          PromotionRunbookEditCore.progress(steps: [existing, publishStep],
                                            campaignID: campaignID, posts: [published])
            == (done: 1, total: 2))
    // Legacy decode missing note/doneAt + roundtrip
    let legacyStep = #"{"id":"\#(existing.id.uuidString)","offsetDays":0,"title":"Old","kind":"prepare"}"#
    let decodedLegacy = try? JSONDecoder().decode(
        PromotionRunbookStep.self, from: Data(legacyStep.utf8))
    check("P-19 legacy step decode: missing note/doneAt safe",
          decodedLegacy?.note == "" && decodedLegacy?.doneAt == nil
            && decodedLegacy?.platform == "")
    let round = try? JSONEncoder().encode(newStep)
    check("P-19 step roundtrip preserves note/capability/doneAt",
          round.flatMap { try? JSONDecoder().decode(PromotionRunbookStep.self, from: $0) }
            == newStep)
    check("P-19 failure raw codes match bridge contract",
          PromotionRunbookEditCore.Failure.invalidTitle.rawValue == "invalid-title"
            && PromotionRunbookEditCore.Failure.invalidOffset.rawValue == "invalid-offset"
            && PromotionRunbookEditCore.Failure.invalidKind.rawValue == "invalid-kind"
            && PromotionRunbookEditCore.Failure.tooManySteps.rawValue == "too-many-steps"
            && PromotionRunbookEditCore.Failure.cannotMove.rawValue == "cannot-move")
}
