import Foundation

/// v0.9.45 A-16：记忆导入预览 / 容量门禁 / planHash / 撤销记录纯逻辑断言。
/// Integration: call `testV0945MemoryImportPreview()` from `tests/main.swift`
/// and add `MemoryImportPlanCore.swift` + this file to `tests/run.sh` SOURCES.
func testV0945MemoryImportPreview() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let profileA = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    let profileB = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!

    func makeFact(_ content: String, category: String = "fact",
                  scope: String = "global", pinned: Bool = false,
                  profile: UUID? = nil) -> MemoryFact {
        var fact = MemoryFact(content: content, category: category,
                              pinned: pinned, scope: scope)
        fact.profileID = profile
        return fact
    }

    func makeCandidate(_ content: String, category: String = "fact",
                       scope: String = "global", source: String? = nil,
                       pinned: Bool = false) -> MemoryImport.ParsedFact {
        MemoryImport.ParsedFact(content: content, category: category,
                                scope: scope, source: source, pinned: pinned)
    }

    func capacityFacts(_ count: Int, prefix: String = "seed") -> [MemoryFact] {
        (0..<count).map { index in
            makeFact("\(prefix) filler memory item \(index) unique token \(index * 7919)")
        }
    }

    // MARK: - Limits

    eq("A-16 limits: capacity/markdown/facts/rows/content/related/undo/ttl/plans",
       [MemoryImportPlanCore.capacityLimit,
        MemoryImportPlanCore.maxMarkdownBytes,
        MemoryImportPlanCore.maxParsedFacts,
        MemoryImportPlanCore.maxRows,
        MemoryImportPlanCore.maxContentCharacters,
        MemoryImportPlanCore.maxRelatedIDs,
        MemoryImportPlanCore.maxUndoItems,
        Int(MemoryImportPlanCore.planTTL),
        MemoryImportPlanCore.maxPlans],
       [200, 1_048_576, 500, 200, 2_000, 5, 200, 600, 8])
    check("A-16 limits: preview chars 160 and undo key memory.importUndo",
          MemoryImportPlanCore.previewContentCharacters == 160
            && MemoryImportPlanCore.undoDefaultsKey == "memory.importUndo")

    // MARK: - Classification truth table

    let exactExisting = makeFact("Prefers concise replies on weekdays")
    let exact = MemoryImportPlanCore.classify(
        makeCandidate("  prefers concise replies on weekdays!  "),
        existingFacts: [exactExisting], profileID: nil)
    check("A-16 duplicate exact: normalized content + existingID + reason",
          exact.kind == "duplicate" && exact.duplicateKind == .exact
            && exact.existingID == exactExisting.id
            && exact.reason == "duplicate-exact", "\(exact)")

    let nearExisting = makeFact(
        "weekly release checklist requires staging verification before production deploy")
    let near = MemoryImportPlanCore.classify(
        makeCandidate(
            "weekly release checklist requires staging verification before production deployment"),
        existingFacts: [nearExisting], profileID: nil)
    check("A-16 duplicate near: areNearDuplicates + existingID + reason",
          near.kind == "duplicate" && near.duplicateKind == .near
            && near.existingID == nearExisting.id
            && near.reason == "duplicate-near", "\(near)")

    let pinnedDuplicate = MemoryImportPlanCore.classify(
        makeCandidate("Prefers concise replies on weekdays", pinned: true),
        existingFacts: [exactExisting], profileID: nil)
    check("A-16 pinned does not bypass duplicate detection",
          pinnedDuplicate.kind == "duplicate" && pinnedDuplicate.duplicateKind == .exact,
          "\(pinnedDuplicate)")

    let invalid = MemoryImportPlanCore.classify(
        makeCandidate("A fact with an invalid scope", scope: "bad host/path"),
        existingFacts: [], profileID: nil)
    check("A-16 invalid scope: raw preserved and never promoted to global",
          invalid.kind == "invalidScope" && invalid.rawScope == "bad host/path"
            && invalid.reason == "invalid-scope", "\(invalid)")
    let invalidEmpty = MemoryImportPlanCore.classify(
        makeCandidate("Empty scope fact", scope: "   "),
        existingFacts: [], profileID: nil)
    check("A-16 invalid scope: blank scope rejected, not new/global",
          invalidEmpty.kind == "invalidScope", "\(invalidEmpty)")

    let relatedExisting = makeFact(
        "deploy rollback plan uses canary metrics and on-call owner signoff")
    let related = MemoryImportPlanCore.classify(
        makeCandidate(
            "incident runbook rollback plan uses canary metrics and escalation contacts"),
        existingFacts: [relatedExisting], profileID: nil)
    check("A-16 needsReview: related candidate carries existing ID, never auto-merged",
          related.kind == "needsReview"
            && related.relatedIDs.contains(relatedExisting.id)
            && related.reason == "needs-review"
            && related.kind != "duplicate", "\(related)")

    let manyRelatedFacts = (0..<7).map { index in
        makeFact("canary rollback checklist owner metrics deploy unique\(index) filler\(index) extra\(index)")
    }
    let boundedRelated = MemoryImportPlanCore.classify(
        makeCandidate("canary rollback checklist owner metrics deploy"),
        existingFacts: manyRelatedFacts, profileID: nil)
    check("A-16 needsReview: relatedIDs bounded to 5 while relatedCount stays total",
          boundedRelated.kind == "needsReview"
            && boundedRelated.relatedIDs.count == 5
            && boundedRelated.relatedIDs.allSatisfy { id in
                manyRelatedFacts.contains(where: { $0.id == id })
            }
            && (boundedRelated.relatedIDs.isEmpty == false),
          "\(boundedRelated)")
    // relatedCount is carried on Row (classification itself carries only IDs).
    let manyRowsPlan = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: manyRelatedFacts,
        candidates: [makeCandidate("canary rollback checklist owner metrics deploy")])
    check("A-16 needsReview row: relatedCount records total related facts (7)",
          manyRowsPlan.rows.first?.classification.kind == "needsReview"
            && manyRowsPlan.rows.first?.relatedCount == 7
            && manyRowsPlan.rows.first?.classification.relatedIDs.count == 5,
          "\(String(describing: manyRowsPlan.rows.first))")

    let clean = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: [exactExisting],
        candidates: [makeCandidate("Clean new memory about window desk lighting",
                                   category: "habit", scope: "docs.example.com",
                                   source: "Weekly notes", pinned: true)])
    let cleanRow = clean.rows.first
    check("A-16 clean new: scope normalized, pinned/source/category preserved",
          cleanRow?.classification.kind == "new" && cleanRow?.pinned == true
            && cleanRow?.normalizedScope == "docs.example.com"
            && cleanRow?.source == "Weekly notes" && cleanRow?.category == "habit"
            && cleanRow?.relatedCount == 0, "\(String(describing: cleanRow))")
    let urlScopePlan = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: [],
        candidates: [makeCandidate("URL scoped fact", scope: "https://Docs.Example.COM/path")])
    eq("A-16 new row: URL scope normalizes to host",
       urlScopePlan.rows.first?.normalizedScope, "docs.example.com")

    // MARK: - Profile isolation

    let profileFact = makeFact("Shared phrase about flavored coffee", profile: profileB)
    let crossProfile = MemoryImportPlanCore.classify(
        makeCandidate("Shared phrase about flavored coffee"),
        existingFacts: [profileFact], profileID: nil)
    let sameProfile = MemoryImportPlanCore.classify(
        makeCandidate("Shared phrase about flavored coffee"),
        existingFacts: [profileFact], profileID: profileB)
    check("A-16 profile isolation: other-profile fact not duplicate; same profile duplicate",
          crossProfile.kind == "new" && sameProfile.kind == "duplicate",
          "cross=\(crossProfile) same=\(sameProfile)")

    let emptyA = MemoryImportPlanCore.existingFingerprint([profileFact], profileID: profileA)
    let withB = MemoryImportPlanCore.existingFingerprint([profileFact], profileID: profileB)
    check("A-16 profile fingerprint: other-profile facts excluded",
          emptyA != withB
            && emptyA == MemoryImportPlanCore.existingFingerprint([], profileID: profileA))

    // MARK: - Counts / capacity / preview / truncation

    let mixedExisting = [exactExisting, nearExisting, relatedExisting]
    let mixedMarkdown = """
    ### 事实

    - Prefers concise replies on weekdays
    - weekly release checklist requires staging verification before production deployment
    - incident runbook rollback plan uses canary metrics and escalation contacts
    - Invalid scope line（范围 bad_host!）
    - \(String(repeating: "long new memory line with wrapping\\n", count: 12))
    """
    let parsedMixed = MemoryImport.parse(mixedMarkdown)
    let mixedPlan = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: mixedExisting,
        candidates: parsedMixed, sourceName: "mixed.md", sourceBytes: 512)
    eq("A-16 counts: new/duplicate/needsReview/invalidScope/pinnedNew",
       [mixedPlan.counts.new, mixedPlan.counts.duplicate,
        mixedPlan.counts.needsReview, mixedPlan.counts.invalidScope,
        mixedPlan.counts.pinnedNew], [1, 2, 1, 1, 0])
    check("A-16 capacity: current 3, available 197, default selected 1, overflow 0",
          mixedPlan.capacity.limit == 200 && mixedPlan.capacity.current == 3
            && mixedPlan.capacity.available == 197
            && mixedPlan.capacity.selectedNewDefault == 1
            && mixedPlan.capacity.overflow == 0,
          "\(mixedPlan.capacity)")
    check("A-16 warnings: duplicates/needsReview/invalidScope listed, no overflow",
          mixedPlan.warnings.contains("duplicates-skipped")
            && mixedPlan.warnings.contains("needs-review-skipped")
            && mixedPlan.warnings.contains("invalid-scope-skipped")
            && !mixedPlan.warnings.contains("capacity-overflow")
            && !mixedPlan.warnings.contains("rows-truncated"),
          "\(mixedPlan.warnings)")
    check("A-16 rows: preview <=160 chars and single line; source metadata preserved",
          mixedPlan.rows.allSatisfy { $0.contentPreview.count <= 160 }
            && mixedPlan.rows.allSatisfy { !$0.contentPreview.contains("\n") }
            && mixedPlan.sourceName == "mixed.md" && mixedPlan.sourceBytes == 512,
          "\(mixedPlan.rows.map(\.contentPreview.count))")
    let longPreview = MemoryImportPlanCore.contentPreview(
        String(repeating: "x", count: 400), limit: 160)
    check("A-16 contentPreview: long content truncated with ellipsis within limit",
          longPreview.count == 160 && longPreview.hasSuffix("…"))

    let truncatedCandidates = (0..<205).map { index in
        makeCandidate("unique truncation candidate \(index) token \(index * 104729)")
    }
    let truncatedPlan = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: [], candidates: truncatedCandidates)
    check("A-16 truncation: rows <=200, parsedCount 205, truncated flag + warning",
          truncatedPlan.rows.count == 200 && truncatedPlan.parsedCount == 205
            && truncatedPlan.truncated && truncatedPlan.counts.new == 200
            && truncatedPlan.warnings.contains("rows-truncated"),
          "rows=\(truncatedPlan.rows.count) parsed=\(truncatedPlan.parsedCount)")

    // Capacity boundaries 199 / 200 / over.
    let plan199 = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: capacityFacts(199),
        candidates: [makeCandidate("one new memory at 199 slots")])
    check("A-16 capacity 199: available 1, default selection valid",
          plan199.capacity.current == 199 && plan199.capacity.available == 1
            && plan199.capacity.overflow == 0
            && (try? MemoryImportPlanCore.validateSelection(plan: plan199, selectedIndices: nil).get()) == [0])
    let plan200 = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: capacityFacts(200),
        candidates: [makeCandidate("one new memory at 200 slots")])
    var plan200Default: MemoryImportPlanCore.Failure?
    if case .failure(let error) = MemoryImportPlanCore.validateSelection(
        plan: plan200, selectedIndices: nil) { plan200Default = error }
    check("A-16 capacity 200: available 0, overflow 1, default selection cap-exceeded",
          plan200.capacity.available == 0 && plan200.capacity.overflow == 1
            && plan200Default == .capExceeded
            && plan200.warnings.contains("capacity-overflow"),
          "failure=\(String(describing: plan200Default))")

    let fourCandidates = (1...4).map { index in
        makeCandidate("capacity new four item \(index)", category: "habit",
                      scope: "capacity-\(index).example.com")
    }
    let plan198 = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: capacityFacts(198),
        candidates: fourCandidates)
    var capDefault: MemoryImportPlanCore.Failure?
    if case .failure(let error) = MemoryImportPlanCore.validateSelection(
        plan: plan198, selectedIndices: nil) { capDefault = error }
    let subset = try? MemoryImportPlanCore.validateSelection(
        plan: plan198, selectedIndices: [3, 1]).get()
    var overSubset: MemoryImportPlanCore.Failure?
    if case .failure(let error) = MemoryImportPlanCore.validateSelection(
        plan: plan198, selectedIndices: [0, 2, 3]) { overSubset = error }
    check("A-16 capacity 198+4: default/subset-over cap-exceeded; subset of 2 valid sorted",
          plan198.capacity.available == 2 && plan198.capacity.overflow == 2
            && capDefault == .capExceeded && subset == [1, 3]
            && overSubset == .capExceeded,
          "default=\(String(describing: capDefault)) subset=\(String(describing: subset)) over=\(String(describing: overSubset))")

    var outOfRange: MemoryImportPlanCore.Failure?
    if case .failure(let error) = MemoryImportPlanCore.validateSelection(
        plan: plan198, selectedIndices: [0, 99]) { outOfRange = error }
    var emptySelection: MemoryImportPlanCore.Failure?
    if case .failure(let error) = MemoryImportPlanCore.validateSelection(
        plan: plan198, selectedIndices: []) { emptySelection = error }
    let duplicateRowsPlan = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: [exactExisting],
        candidates: [makeCandidate("Prefers concise replies on weekdays"),
                     makeCandidate("clean second row for selection")])
    var nonNewSelection: MemoryImportPlanCore.Failure?
    if case .failure(let error) = MemoryImportPlanCore.validateSelection(
        plan: duplicateRowsPlan, selectedIndices: [0]) { nonNewSelection = error }
    check("A-16 selection errors: out-of-range/empty/non-new rows",
          outOfRange == .notImportable && emptySelection == .emptySelection
            && nonNewSelection == .notImportable,
          "range=\(String(describing: outOfRange)) empty=\(String(describing: emptySelection)) nonnew=\(String(describing: nonNewSelection))")

    // MARK: - planHash / stale / expiry

    let planA = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: mixedExisting,
        candidates: parsedMixed)
    let planB = MemoryImportPlanCore.makePlan(
        now: now.addingTimeInterval(60), profileID: nil, existingFacts: mixedExisting,
        candidates: parsedMixed)
    check("A-16 planHash: deterministic across planID/time, 64 hex",
          planA.planHash == planB.planHash && planA.planHash.count == 64
            && planA.planHash != planB.planID.uuidString,
          planA.planHash)

    var changedContent = mixedExisting
    changedContent[0].content = "Prefers detailed replies on weekdays"
    let planChanged = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: changedContent,
        candidates: parsedMixed)
    check("A-16 planHash: existing content change alters fingerprint/hash",
          planChanged.existingFingerprint != planA.existingFingerprint
            && planChanged.planHash != planA.planHash)

    var changedPin = mixedExisting
    changedPin[1].pinned = true
    let planPinned = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: changedPin,
        candidates: parsedMixed)
    check("A-16 planHash: existing pinned state change alters fingerprint/hash",
          planPinned.existingFingerprint != planA.existingFingerprint
            && planPinned.planHash != planA.planHash)

    let otherProfilePlan = MemoryImportPlanCore.makePlan(
        now: now, profileID: profileB, existingFacts: mixedExisting,
        candidates: parsedMixed)
    check("A-16 planHash: profileID changes hash",
          otherProfilePlan.planHash != planA.planHash)

    let planAddedOtherProfile = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil,
        existingFacts: mixedExisting + [makeFact("other profile unique memory", profile: profileB)],
        candidates: parsedMixed)
    check("A-16 planHash: unrelated profile addition leaves hash stable",
          planAddedOtherProfile.planHash == planA.planHash)

    let alteredRows = Array(parsedMixed.dropLast()) + [makeCandidate("changed row content")]
    let planChangedRows = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: mixedExisting,
        candidates: alteredRows)
    check("A-16 planHash: row content change alters hash",
          planChangedRows.planHash != planA.planHash)

    check("A-16 expiry: expiresAt = createdAt + 600; boundary inclusive",
          planA.expiresAt.timeIntervalSince(planA.createdAt) == 600
            && !MemoryImportPlanCore.isExpired(
                planA, now: planA.expiresAt.addingTimeInterval(-1))
            && MemoryImportPlanCore.isExpired(planA, now: planA.expiresAt)
            && MemoryImportPlanCore.isExpired(
                planA, now: planA.expiresAt.addingTimeInterval(1)))

    // MARK: - applyFacts preservation

    let applyPlan = MemoryImportPlanCore.makePlan(
        now: now, profileID: nil, existingFacts: [],
        candidates: [makeCandidate("pinned host scoped memory", category: "preference",
                                   scope: "docs.example.com", source: "Weekly notes",
                                   pinned: true),
                     makeCandidate("plain new memory", category: "fact"),
                     makeCandidate("second plain memory", category: "habit",
                                   scope: "github.com")])
    let applyFacts = MemoryImportPlanCore.applyFacts(rows: applyPlan.rows,
                                                     selectedIndices: [2, 0])
    check("A-16 applyFacts: selected order, normalized scope, pinned/source/category kept",
          applyFacts.count == 2
            && applyFacts[0].content == "pinned host scoped memory"
            && applyFacts[0].scope == "docs.example.com"
            && applyFacts[0].category == "preference"
            && applyFacts[0].source == "Weekly notes"
            && applyFacts[0].pinned == true
            && applyFacts[1].content == "second plain memory"
            && applyFacts[1].scope == "github.com"
            && applyFacts[1].pinned == false,
          "\(applyFacts)")

    // MARK: - Undo record codec / eligibility

    let insertedFacts = [
        makeFact("Imported fact one", pinned: true, profile: profileA),
        makeFact("Imported fact two", scope: "docs.example.com", profile: profileA),
    ]
    let importID = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
    let record = MemoryImportPlanCore.makeUndoRecord(
        importID: importID, profileID: profileA,
        insertedFacts: insertedFacts, createdAt: now)
    guard let recordData = MemoryImportPlanCore.encodeUndoRecord(record),
          let decoded = MemoryImportPlanCore.decodeUndoRecord(recordData) else {
        check("A-16 undo record: encode/decode roundtrip", false)
        return
    }
    check("A-16 undo record: roundtrip keeps importID/profileID/items/hashes/pinned",
          decoded == record && decoded.importID == importID
            && decoded.profileID == profileA && decoded.items.count == 2
            && decoded.items[0].pinned == true && decoded.items[1].pinned == false
            && decoded.items.allSatisfy { $0.contentHash.count == 64 }
            && MemoryImportPlanCore.validateUndoRecord(decoded),
          "\(decoded)")
    check("A-16 contentHash: whitespace-trimmed and content-sensitive",
          MemoryImportPlanCore.contentHash("  abc  ") == MemoryImportPlanCore.contentHash("abc")
            && MemoryImportPlanCore.contentHash("abc") != MemoryImportPlanCore.contentHash("abd"))

    let missingKeyJSON = Data("{\"importID\":\"33333333-3333-4333-8333-333333333333\"}".utf8)
    let missingKeyRecord = try? JSONDecoder().decode(
        MemoryImportPlanCore.ImportedUndoRecord.self, from: missingKeyJSON)
    check("A-16 undo record decode: missing optional keys tolerated (profileID nil/items empty)",
          missingKeyRecord?.importID == importID
            && missingKeyRecord?.profileID == nil
            && missingKeyRecord?.items.isEmpty == true
            && MemoryImportPlanCore.validateUndoRecord(missingKeyRecord!) == false,
          "\(String(describing: missingKeyRecord))")

    var emptyRecord = record
    emptyRecord.items = []
    var duplicateRecord = record
    duplicateRecord.items = [record.items[0], record.items[0]]
    var badHashRecord = record
    badHashRecord.items[0].contentHash = "short"
    check("A-16 undo record validation: empty/duplicate IDs/bad hash rejected",
          !MemoryImportPlanCore.validateUndoRecord(emptyRecord)
            && !MemoryImportPlanCore.validateUndoRecord(duplicateRecord)
            && !MemoryImportPlanCore.validateUndoRecord(badHashRecord))

    let eligible = MemoryImportPlanCore.undoEligibility(
        record: record, requestedImportID: importID,
        profileID: profileA, currentFacts: insertedFacts)
    let nilRecord = MemoryImportPlanCore.undoEligibility(
        record: nil, requestedImportID: nil,
        profileID: profileA, currentFacts: insertedFacts)
    let wrongID = MemoryImportPlanCore.undoEligibility(
        record: record, requestedImportID: UUID(),
        profileID: profileA, currentFacts: insertedFacts)
    let wrongProfile = MemoryImportPlanCore.undoEligibility(
        record: record, requestedImportID: nil,
        profileID: profileB, currentFacts: insertedFacts)
    check("A-16 undo eligibility: eligible / nil unavailable / wrong ID unavailable / profile conflict",
          eligible == .eligible && nilRecord == .unavailable
            && wrongID == .unavailable && wrongProfile == .conflict,
          "eligible=\(eligible) nil=\(nilRecord) wrongID=\(wrongID) profile=\(wrongProfile)")

    let missingFact = Array(insertedFacts.dropLast())
    var editedFacts = insertedFacts
    editedFacts[0].content = "Imported fact one edited"
    var pinnedFacts = insertedFacts
    pinnedFacts[0].pinned = false
    let missingCheck = MemoryImportPlanCore.undoEligibility(
        record: record, requestedImportID: nil,
        profileID: profileA, currentFacts: missingFact)
    let editedCheck = MemoryImportPlanCore.undoEligibility(
        record: record, requestedImportID: nil,
        profileID: profileA, currentFacts: editedFacts)
    let pinnedCheck = MemoryImportPlanCore.undoEligibility(
        record: record, requestedImportID: nil,
        profileID: profileA, currentFacts: pinnedFacts)
    check("A-16 undo conflict: deleted/edited/pinned-changed facts block undo",
          missingCheck == .conflict && editedCheck == .conflict
            && pinnedCheck == .conflict,
          "missing=\(missingCheck) edited=\(editedCheck) pinned=\(pinnedCheck)")

    // Fact profile moved to another profile = not eligible for this profile.
    var movedFacts = insertedFacts
    movedFacts[0].profileID = profileB
    let movedCheck = MemoryImportPlanCore.undoEligibility(
        record: record, requestedImportID: nil,
        profileID: profileA, currentFacts: movedFacts)
    check("A-16 undo conflict: fact moved to another profile blocks undo",
          movedCheck == .conflict, "\(movedCheck)")

    // Nil profile (Default) roundtrip: Optional nil compares equal.
    let defaultFacts = insertedFacts.map { fact -> MemoryFact in
        var copy = fact
        copy.profileID = nil
        return copy
    }
    let defaultRecord = MemoryImportPlanCore.makeUndoRecord(
        importID: importID, profileID: nil,
        insertedFacts: defaultFacts, createdAt: now)
    let defaultEligible = MemoryImportPlanCore.undoEligibility(
        record: defaultRecord, requestedImportID: nil,
        profileID: nil, currentFacts: defaultFacts)
    let defaultWrongProfile = MemoryImportPlanCore.undoEligibility(
        record: defaultRecord, requestedImportID: nil,
        profileID: profileA, currentFacts: defaultFacts)
    check("A-16 undo eligibility: Default (nil profile) matches only nil profile",
          defaultEligible == .eligible && defaultWrongProfile == .conflict,
          "default=\(defaultEligible) wrong=\(defaultWrongProfile)")
}
