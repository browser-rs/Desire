import Foundation

private typealias P17Core = PromotionBusinessPackCore

/// v0.9.45 P-17：运营业务台账迁移包纯逻辑单测（Foundation-only Core）。
/// 由 tests/main.swift 在集成时调用（不在此文件调用，不改 main.swift）。
func testV0945PromotionBusinessPack() {
    let baseEpoch: Double = 1_800_000_000
    let goal1 = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    let goal2 = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    let post1 = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
    let post2 = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
    let post3 = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!
    let account1 = UUID(uuidString: "66666666-6666-4666-8666-666666666666")!
    let account2 = UUID(uuidString: "77777777-7777-4777-8777-777777777777")!
    let missingID = UUID(uuidString: "88888888-8888-4888-8888-888888888888")!
    let lesson1 = UUID(uuidString: "99999999-9999-4999-8999-999999999999")!
    let interaction1 = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!
    let campaign1 = UUID(uuidString: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")!
    let mention1 = UUID(uuidString: "cccccccc-cccc-4ccc-8ccc-cccccccccccc")!
    let experiment1 = UUID(uuidString: "dddddddd-dddd-4ddd-8ddd-dddddddddddd")!
    let competitor1 = UUID(uuidString: "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee")!

    func str(_ value: String) -> P17Core.JSONValue { .string(value) }
    func num(_ value: Double) -> P17Core.JSONValue { .int(Int64(value)) }
    func int(_ value: Int) -> P17Core.JSONValue { .int(Int64(value)) }
    func rec(_ id: UUID, _ fields: [String: P17Core.JSONValue]) -> P17Core.Record {
        var record = fields
        record["id"] = str(id.uuidString)
        return record
    }
    func minimalGoal(_ id: UUID) -> P17Core.Record {
        rec(id, ["title": str("Goal")])
    }

    // MARK: Constants / schema

    eq("P-17 schema/version",
       [P17Core.schema, String(P17Core.version)],
       ["promotion-business-pack/1", "1"])
    eq("P-17 limits",
       [P17Core.maxFileBytes, P17Core.maxTotalRecords, P17Core.maxDepth,
        P17Core.maxStringBytes, P17Core.maxPlans, Int(P17Core.planTTLSeconds)],
       [16 * 1024 * 1024, 20_000, 16, 500_000, 8, 600])
    eq("P-17 nine collections",
       P17Core.Collection.allCases.map(\.rawValue),
       ["goals", "posts", "accounts", "lessons", "interactions", "campaigns",
        "mentionSources", "experiments", "competitorSources"])
    eq("P-17 per-collection limits",
       P17Core.Collection.allCases.map { P17Core.limit(for: $0) },
       [2_000, 5_000, 1_000, 2_000, 5_000, 2_000, 2_000, 2_000, 2_000])

    // MARK: Full payload with optional fields

    let replies = P17Core.JSONValue.object([
        "kind": str("manual-mark"), "at": num(baseEpoch + 5),
        "accountID": str(account2.uuidString), "selector": str("#reply"),
        "uniqueTarget": .bool(true), "source": str("manual"),
    ])
    let fullGoal = rec(goal1, [
        "title": str("Launch v0.9.45"), "objective": str("Bring ledger along"),
        "domain": str("promotion"), "platforms": .array([str("X"), str("V2EX")]),
        "targetPosts": int(4), "dueDate": num(baseEpoch + 86_400), "isActive": .bool(true),
        "createdAt": num(baseEpoch), "updatedAt": num(baseEpoch + 10),
    ])
    let fullPost = rec(post1, [
        "goalID": str(goal1.uuidString), "campaignID": str(campaign1.uuidString),
        "variantLabel": str("A"), "platform": str("X"), "title": str("Draft title"),
        "body": str("Body text"), "status": str("draft"), "url": str("https://example.com/p/1"),
        "publishedAt": num(baseEpoch + 20), "plannedFor": num(baseEpoch + 30),
        "metrics": .object([
            "views": int(120), "likes": int(7), "comments": int(2),
            "collectedAt": num(baseEpoch + 40),
            "provenance": .object([
                "sourceKind": str("manual"), "sourceLabel": str("notes"),
                "observedAt": num(baseEpoch + 40), "windowStart": num(baseEpoch + 10),
                "windowEnd": num(baseEpoch + 40), "note": str("sample"),
            ]),
        ]),
        "metricHistory": .array([
            .object([
                "at": num(baseEpoch + 35), "views": int(100), "likes": int(5),
                "comments": int(1),
                "provenance": .object(["sourceKind": str("csv"), "note": str("old")]),
            ]),
        ]),
        "evidenceRefs": .array([str("https://example.com/evidence")]),
        "createdAt": num(baseEpoch), "updatedAt": num(baseEpoch + 40),
    ])
    let fullAccount = rec(account1, [
        "domain": str("media"), "platform": str("X"), "handle": str("brand"),
        "url": str("https://example.com/brand"), "note": str("main"),
        "isActive": .bool(true), "createdAt": num(baseEpoch), "updatedAt": num(baseEpoch + 12),
        "snapshots": .array([
            .object(["at": num(baseEpoch + 11), "followers": int(1_200), "views": int(30),
                     "likes": int(4)]),
        ]),
    ])
    let fullLesson = rec(lesson1, [
        "text": str("Long posts work better"), "domain": str("promotion"),
        "platform": str("X"), "source": str("agent"), "createdAt": num(baseEpoch + 15),
    ])
    let fullInteraction = rec(interaction1, [
        "kind": str("comment"), "platform": str("X"), "accountHandle": str("brand"),
        "postTitle": str("Draft title"), "postURL": str("https://example.com/p/1"),
        "author": str("Alice"), "text": str("Nice"), "url": str("https://example.com/c/1"),
        "status": str("pending"), "reply": str("Thanks"), "createdAt": num(baseEpoch + 16),
        "updatedAt": num(baseEpoch + 17), "repliedAt": num(baseEpoch + 18),
        "accountID": str(account1.uuidString), "threadURL": str("https://example.com/t/1"),
        "parentURL": str("https://example.com/c/0"), "platformObjectID": str("obj-1"),
        "parentObjectID": str("obj-0"), "authorHandle": str("alice"),
        "sourceLabel": str("search"), "observedAt": num(baseEpoch + 17),
        "evidenceKind": str("manual-import"), "replyEvidence": replies,
    ])
    let runbookStep = P17Core.JSONValue.object([
        "id": str(UUID(uuidString: "ffffffff-ffff-4fff-8fff-ffffffffffff")!.uuidString),
        "offsetDays": int(-1), "title": str("Prepare"), "kind": str("prepare"),
        "platform": str("X"), "capability": str("opsCompose"), "isDone": .bool(false),
        "doneAt": num(baseEpoch + 50), "note": str("check"),
    ])
    let fullCampaign = rec(campaign1, [
        "title": str("Launch campaign"), "objective": str("Ship"), "goalID": str(goal1.uuidString),
        "version": str("0.9.45"), "productURL": str("https://desire.mankong.icu/"),
        "platforms": .array([str("X")]), "status": str("planning"),
        "startsAt": num(baseEpoch + 60), "assets": .array([str("/tmp/card.png")]),
        "runbook": .array([runbookStep]), "brief": str("Brief"),
        "createdAt": num(baseEpoch), "updatedAt": num(baseEpoch + 20),
    ])
    let fullMention = rec(mention1, [
        "name": str("DuckDuckGo"), "platform": str("Web"),
        "searchURL": str("https://duckduckgo.com/html/?q={query}"), "isEnabled": .bool(true),
        "createdAt": num(baseEpoch), "query": str("Desire"), "accountID": str(account2.uuidString),
    ])
    let fullExperiment = rec(experiment1, [
        "title": str("Variants"), "hypothesis": str("Question titles win"),
        "campaignID": str(campaign1.uuidString), "metric": str("views"),
        "variants": .array([str("A"), str("B")]), "plannedSamples": int(2),
        "startedAt": num(baseEpoch), "endedAt": num(baseEpoch + 70),
        "decision": str("running"), "notes": str("watch"),
        "createdAt": num(baseEpoch), "updatedAt": num(baseEpoch + 21),
    ])
    let fullCompetitor = rec(competitor1, [
        "name": str("Rival"), "url": str("https://example.com/rival"),
        "note": str("pricing"), "isEnabled": .bool(true),
        "lastCheckedAt": num(baseEpoch + 22), "lastChangeAt": num(baseEpoch + 23),
        "lastSnapshot": str("price 10"), "lastChangeSummary": str("+ price"),
        "createdAt": num(baseEpoch), "updatedAt": num(baseEpoch + 23),
    ])
    let fullPayload = P17Core.Payload(
        goals: [fullGoal], posts: [fullPost], accounts: [fullAccount],
        lessons: [fullLesson], interactions: [fullInteraction], campaigns: [fullCampaign],
        mentionSources: [fullMention], experiments: [fullExperiment],
        competitorSources: [fullCompetitor])
    let exportedDate = Date(timeIntervalSince1970: baseEpoch + 100)
    let pack = P17Core.makePack(payload: fullPayload, appVersion: "0.9.45",
                                 exportedAt: exportedDate)
    let data = P17Core.encode(pack) ?? Data()
    check("P-17 pack encodes non-empty deterministic bytes",
          !data.isEmpty && P17Core.encode(pack) == data)
    eq("P-17 exportedAt is ISO8601 with fractional seconds",
       pack.exportedAt.hasSuffix("Z") && pack.exportedAt.contains("."),
       true)
    eq("P-17 pack counts cover nine collections",
       pack.counts, fullPayload.countsJSON)

    switch P17Core.parse(data) {
    case .failure(let failure):
        check("P-17 full pack roundtrip parses (got \(failure.rawValue))", false)
    case .success(let parsed):
        check("P-17 full pack roundtrip preserves schema/version/date/version string",
              parsed.schema == P17Core.schema && parsed.version == 1
                && parsed.exportedAt == pack.exportedAt
                && parsed.appVersion == "0.9.45"
                && parsed.counts == pack.counts)
        eq("P-17 full payload roundtrip preserves all nine collections + optional fields",
           parsed.payload, fullPayload)
        if let post = parsed.payload.posts.first,
           case .object(let metrics)? = post["metrics"],
           case .object(let provenance)? = metrics["provenance"] {
            check("P-17 nested optional provenance/window survives roundtrip",
                  provenance["windowStart"] == .int(Int64(baseEpoch + 10))
                    && provenance["windowEnd"] == .int(Int64(baseEpoch + 40))
                    && provenance["note"] == .string("sample"))
        } else {
            check("P-17 nested optional provenance/window survives roundtrip", false)
        }
        if let interaction = parsed.payload.interactions.first,
           case .object(let evidence)? = interaction["replyEvidence"] {
            check("P-17 interaction replyEvidence survives roundtrip",
                  evidence["kind"] == .string("manual-mark")
                    && evidence["uniqueTarget"] == .bool(true))
        } else {
            check("P-17 interaction replyEvidence survives roundtrip", false)
        }
        if let campaign = parsed.payload.campaigns.first,
           case .array(let steps)? = campaign["runbook"],
           case .object(let step)? = steps.first {
            check("P-17 campaign runbook survives roundtrip",
                  step["offsetDays"] == .int(-1) && step["capability"] == .string("opsCompose"))
        } else {
            check("P-17 campaign runbook survives roundtrip", false)
        }
    }

    // Minimal/legacy optional omission is accepted.
    let minimalPayload = P17Core.Payload(goals: [minimalGoal(goal1)])
    let minimalData = P17Core.encode(P17Core.makePack(
        payload: minimalPayload, appVersion: "0.9.45", exportedAt: exportedDate)) ?? Data()
    if case .success(let minimal) = P17Core.parse(minimalData) {
        eq("P-17 minimal/older records missing optional fields parse",
           minimal.payload, minimalPayload)
    } else {
        check("P-17 minimal/older records missing optional fields parse", false)
    }

    // Optional sha256 accepted; unknown top-level/record/nested keys rejected.
    var withSHA = pack
    withSHA.sha256 = String(repeating: "a", count: 64)
    if let shaData = P17Core.encode(withSHA), case .success(let parsedSHA) = P17Core.parse(shaData) {
        eq("P-17 optional top-level sha256 roundtrips", parsedSHA.sha256, withSHA.sha256)
    } else {
        check("P-17 optional top-level sha256 roundtrips", false)
    }

    // MARK: Forbidden keys / whitelist

    let forbiddenSamples = ["secretRef", "Secret-Ref", "container_id", "SECRETREF",
                            "identitySelector", "expectedIdentity", "cookie", "Cookies",
                            "token", "password", "authorization", "previousSecret",
                            "secretHint", "pendingDeletions", "accountSessions", "session"]
    check("P-17 forbidden key scanner normalizes case/separators",
          forbiddenSamples.allSatisfy { P17Core.isForbiddenKey($0) })
    check("P-17 allowed business keys are not falsely forbidden",
          ["id", "title", "body", "accountID", "sourceLabel", "evidenceRefs",
           "lastChangeSummary"].allSatisfy { !P17Core.isForbiddenKey($0) })

    var forbiddenTop = P17Core.encode(pack) ?? Data()
    if var obj = try? JSONSerialization.jsonObject(with: forbiddenTop) as? [String: Any] {
        obj["secretRef"] = "x"
        forbiddenTop = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
        switch P17Core.parse(forbiddenTop) {
        case .failure(let failure):
            eq("P-17 forbidden top-level key -> forbidden-field", failure, .forbiddenField)
        default:
            check("P-17 forbidden top-level key -> forbidden-field", false)
        }
    } else {
        check("P-17 forbidden top-level key -> forbidden-field", false)
    }

    let badNestedPost = rec(post1, [
        "platform": str("X"), "title": str("t"), "body": str("b"),
        "metrics": .object([
            "views": int(1),
            "provenance": .object(["Secret_Ref": str("x")]),
        ]),
    ])
    let nestedData = P17Core.encode(P17Core.makePack(
        payload: P17Core.Payload(posts: [badNestedPost]), appVersion: "0.9.45",
        exportedAt: exportedDate)) ?? Data()
    switch P17Core.parse(nestedData) {
    case .failure(let failure):
        eq("P-17 deep forbidden key variant -> forbidden-field", failure, .forbiddenField)
    default:
        check("P-17 deep forbidden key variant -> forbidden-field", false)
    }

    let unknownRecordKey = rec(goal1, ["title": str("Goal"), "containerID": str("x")])
    let unknownRecordData = P17Core.encode(P17Core.makePack(
        payload: P17Core.Payload(goals: [unknownRecordKey]), appVersion: "0.9.45",
        exportedAt: exportedDate)) ?? Data()
    switch P17Core.parse(unknownRecordData) {
    case .failure(let failure):
        eq("P-17 record key outside whitelist -> forbidden-field", failure, .forbiddenField)
    default:
        check("P-17 record key outside whitelist -> forbidden-field", false)
    }

    let unknownNested = rec(post1, [
        "platform": str("X"), "title": str("t"), "body": str("b"),
        "metrics": .object(["foo": int(1)]),
    ])
    let unknownNestedData = P17Core.encode(P17Core.makePack(
        payload: P17Core.Payload(posts: [unknownNested]), appVersion: "0.9.45",
        exportedAt: exportedDate)) ?? Data()
    switch P17Core.parse(unknownNestedData) {
    case .failure(let failure):
        eq("P-17 nested unknown key -> forbidden-field", failure, .forbiddenField)
    default:
        check("P-17 nested unknown key -> forbidden-field", false)
    }

    let packText = String(data: data, encoding: .utf8) ?? ""
    let excludedKeys = ["pendingDeletions", "secretRef", "containerID", "identitySelector",
                        "expectedIdentity", "cookie", "cookies", "token", "password",
                        "authorization", "previousSecret", "secretHint", "accountSessions",
                        "identityHistory", "cadence", "postRevisions", "replyTemplates",
                        "publications", "competitorHistory"]
    check("P-17 export JSON omits tombstone/device-local/secret keys",
          excludedKeys.allSatisfy { !packText.contains("\"\($0)\"") })
    check("P-17 payload records carry no session/secret fields",
          fullPayload.accounts.allSatisfy { record in
              record.keys.allSatisfy { !P17Core.isForbiddenKey($0) }
          })

    // MARK: Caps / malformed input

    switch P17Core.parse(Data(repeating: 0x20, count: P17Core.maxFileBytes + 1)) {
    case .failure(let failure):
        eq("P-17 >16MB file -> pack-too-large", failure, .packTooLarge)
    default:
        check("P-17 >16MB file -> pack-too-large", false)
    }

    let longString = rec(goal1, ["title": str(String(repeating: "x", count: P17Core.maxStringBytes + 1))])
    let longStringData = P17Core.encode(P17Core.makePack(
        payload: P17Core.Payload(goals: [longString]), appVersion: "0.9.45",
        exportedAt: exportedDate)) ?? Data()
    switch P17Core.parse(longStringData) {
    case .failure(let failure):
        eq("P-17 >500k string -> pack-too-large", failure, .packTooLarge)
    default:
        check("P-17 >500k string -> pack-too-large", false)
    }

    var deepJSON = "{\"x\":1}"
    for _ in 0..<20 { deepJSON = "{\"a\":\(deepJSON)}" }
    switch P17Core.parse(Data(deepJSON.utf8)) {
    case .failure(let failure):
        eq("P-17 nesting deeper than 16 -> pack-too-large", failure, .packTooLarge)
    default:
        check("P-17 nesting deeper than 16 -> pack-too-large", false)
    }

    let tooManyGoals = P17Core.Payload(goals: (0...2_000).map { _ in minimalGoal(UUID()) })
    let tooManyGoalsData = P17Core.encode(P17Core.makePack(
        payload: tooManyGoals, appVersion: "0.9.45", exportedAt: exportedDate)) ?? Data()
    switch P17Core.parse(tooManyGoalsData) {
    case .failure(let failure):
        eq("P-17 goals 2001 > limit -> too-many-records", failure, .tooManyRecords)
    default:
        check("P-17 goals 2001 > limit -> too-many-records", false)
    }

    let tooManyAccounts = P17Core.Payload(accounts: (0...1_000).map { _ in
        rec(UUID(), ["platform": str("X"), "handle": str("h")])
    })
    let tooManyAccountsData = P17Core.encode(P17Core.makePack(
        payload: tooManyAccounts, appVersion: "0.9.45", exportedAt: exportedDate)) ?? Data()
    switch P17Core.parse(tooManyAccountsData) {
    case .failure(let failure):
        eq("P-17 accounts 1001 > limit -> too-many-records", failure, .tooManyRecords)
    default:
        check("P-17 accounts 1001 > limit -> too-many-records", false)
    }

    let overTotalPayload = P17Core.Payload(
        goals: (0..<2_000).map { _ in minimalGoal(UUID()) },
        posts: (0..<5_000).map { _ in rec(UUID(), ["platform": str("X"), "title": str("t"), "body": str("b")]) },
        accounts: (0..<1_000).map { _ in rec(UUID(), ["platform": str("X"), "handle": str("h")]) },
        lessons: (0..<2_000).map { _ in rec(UUID(), ["text": str("l"), "source": str("agent")]) },
        interactions: (0..<5_000).map { _ in rec(UUID(), ["platform": str("X"), "author": str("a"), "text": str("t")]) },
        campaigns: (0..<2_000).map { _ in rec(UUID(), ["title": str("c")]) },
        mentionSources: (0..<2_000).map { _ in rec(UUID(), ["name": str("m"), "platform": str("Web"), "searchURL": str("https://e.com/?q={query}")]) },
        experiments: (0..<2_000).map { _ in rec(UUID(), ["title": str("e")]) },
        competitorSources: (0..<2_000).map { _ in rec(UUID(), ["name": str("c"), "url": str("https://e.com")]) })
    let overTotalData = P17Core.encode(P17Core.makePack(
        payload: overTotalPayload, appVersion: "0.9.45", exportedAt: exportedDate)) ?? Data()
    switch P17Core.parse(overTotalData) {
    case .failure(let failure):
        eq("P-17 23k records > 20k total -> too-many-records", failure, .tooManyRecords)
    default:
        check("P-17 23k records > 20k total -> too-many-records", false)
    }

    let duplicateGoalData = P17Core.encode(P17Core.makePack(
        payload: P17Core.Payload(goals: [minimalGoal(goal1), minimalGoal(goal1)]),
        appVersion: "0.9.45", exportedAt: exportedDate)) ?? Data()
    switch P17Core.parse(duplicateGoalData) {
    case .failure(let failure):
        eq("P-17 duplicate UUID in collection -> corrupt-pack", failure, .corruptPack)
    default:
        check("P-17 duplicate UUID in collection -> corrupt-pack", false)
    }

    let crossCollectionSameID = P17Core.Payload(
        goals: [minimalGoal(goal1)],
        accounts: [rec(goal1, ["platform": str("X"), "handle": str("h")])])
    if let crossData = P17Core.encode(P17Core.makePack(
        payload: crossCollectionSameID, appVersion: "0.9.45", exportedAt: exportedDate)),
       case .success(let crossParsed) = P17Core.parse(crossData) {
        check("P-17 same UUID across collections is allowed",
              crossParsed.payload.goals.count == 1 && crossParsed.payload.accounts.count == 1)
    } else {
        check("P-17 same UUID across collections is allowed", false)
    }

    // Structural errors / schema errors.
    let noID = ["title": str("Goal")]
    let noIDData = P17Core.encode(P17Core.makePack(
        payload: P17Core.Payload(goals: [noID]), appVersion: "0.9.45",
        exportedAt: exportedDate)) ?? Data()
    switch P17Core.parse(noIDData) {
    case .failure(let failure):
        eq("P-17 missing id -> corrupt-pack", failure, .corruptPack)
    default:
        check("P-17 missing id -> corrupt-pack", false)
    }
    switch P17Core.parse(Data("{broken".utf8)) {
    case .failure(let failure):
        eq("P-17 broken JSON -> invalid-json", failure, .invalidJSON)
    default:
        check("P-17 broken JSON -> invalid-json", false)
    }
    switch P17Core.parse(Data("[]".utf8)) {
    case .failure(let failure):
        eq("P-17 non-object JSON -> invalid-json", failure, .invalidJSON)
    default:
        check("P-17 non-object JSON -> invalid-json", false)
    }

    func mutated(_ data: Data, _ change: (inout [String: Any]) -> Void) -> Data {
        guard var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return data
        }
        change(&root)
        return (try? JSONSerialization.data(withJSONObject: root)) ?? data
    }
    let wrongSchema = mutated(data) { $0["schema"] = "promotion-business-pack/9" }
    switch P17Core.parse(wrongSchema) {
    case .failure(let failure):
        eq("P-17 wrong schema -> unsupported-schema", failure, .unsupportedSchema)
    default:
        check("P-17 wrong schema -> unsupported-schema", false)
    }
    let wrongVersion = mutated(data) { $0["version"] = 2 }
    switch P17Core.parse(wrongVersion) {
    case .failure(let failure):
        eq("P-17 wrong version -> unsupported-schema", failure, .unsupportedSchema)
    default:
        check("P-17 wrong version -> unsupported-schema", false)
    }
    let extraTop = mutated(data) { $0["extra"] = 1 }
    switch P17Core.parse(extraTop) {
    case .failure(let failure):
        eq("P-17 unknown top-level key -> unsupported-schema", failure, .unsupportedSchema)
    default:
        check("P-17 unknown top-level key -> unsupported-schema", false)
    }
    let extraPayload = mutated(data) { root in
        guard var payload = root["payload"] as? [String: Any] else { return }
        payload["deleted"] = []
        root["payload"] = payload
    }
    switch P17Core.parse(extraPayload) {
    case .failure(let failure):
        eq("P-17 unknown payload collection key -> unsupported-schema", failure, .unsupportedSchema)
    default:
        check("P-17 unknown payload collection key -> unsupported-schema", false)
    }
    let missingPayload = mutated(data) { root in
        guard var payload = root["payload"] as? [String: Any] else { return }
        payload.removeValue(forKey: "goals")
        root["payload"] = payload
    }
    switch P17Core.parse(missingPayload) {
    case .failure(let failure):
        eq("P-17 missing payload collection -> invalid-json", failure, .invalidJSON)
    default:
        check("P-17 missing payload collection -> invalid-json", false)
    }
    var staleCountsPack = pack
    staleCountsPack.counts["goals"] = 99
    let staleCountsData = P17Core.encode(staleCountsPack) ?? Data()
    switch P17Core.parse(staleCountsData) {
    case .failure(let failure):
        eq("P-17 counts mismatch -> corrupt-pack", failure, .corruptPack)
    default:
        check("P-17 counts mismatch -> corrupt-pack", false)
    }

    // MARK: Canonical / fingerprint / planHash

    let canonical = P17Core.canonicalJSON(.object([
        "b": .int(1), "a": .array([.string("x"), .bool(true)]),
    ]))
    eq("P-17 canonicalJSON sorts keys recursively", canonical, "{\"a\":[\"x\",true],\"b\":1}")
    let emptyFingerprint = P17Core.existingFingerprint([:])
    eq("P-17 empty existing fingerprint is sha256(empty)", emptyFingerprint,
       P17Core.sha256Hex(Data()))
    let ledgerA = P17Core.existingFingerprint([.goals: [goal1], .posts: [post1]])
    let ledgerAShuffled = P17Core.existingFingerprint([.posts: [post1], .goals: [goal1]])
    let ledgerB = P17Core.existingFingerprint([.goals: [goal2], .posts: [post1]])
    check("P-17 existingFingerprint deterministic and sensitive to ledger IDs",
          ledgerA == ledgerAShuffled && ledgerA.count == 64 && ledgerA != ledgerB)
    let planHashA = P17Core.planHash(packSHA256: P17Core.sha256Hex(data),
                                     existingFingerprint: ledgerA, counts: pack.counts)
    let planHashBSame = P17Core.planHash(packSHA256: P17Core.sha256Hex(data),
                                         existingFingerprint: ledgerAShuffled, counts: pack.counts)
    let planHashLedger = P17Core.planHash(packSHA256: P17Core.sha256Hex(data),
                                          existingFingerprint: ledgerB, counts: pack.counts)
    let planHashPack = P17Core.planHash(packSHA256: P17Core.sha256Hex(minimalData),
                                        existingFingerprint: ledgerA, counts: pack.counts)
    var changedCounts = pack.counts
    changedCounts["goals"] = 9
    let planHashCounts = P17Core.planHash(packSHA256: P17Core.sha256Hex(data),
                                          existingFingerprint: ledgerA, counts: changedCounts)
    check("P-17 planHash stable and sensitive to pack/ledger/counts",
          planHashA == planHashBSame && planHashA.count == 64
            && planHashA != planHashLedger && planHashA != planHashPack
            && planHashA != planHashCounts)

    // MARK: Preview

    let existingPayload = P17Core.Payload(
        goals: [rec(goal1, ["title": str("Existing goal")])],
        posts: [rec(post1, ["platform": str("X"), "title": str("Existing post"),
                             "body": str("b"), "goalID": str(goal1.uuidString)])],
        accounts: [rec(account1, ["platform": str("X"), "handle": str("brand")])])
    let ledger = P17Core.existingLedger(from: existingPayload)
    let newGoal2 = rec(goal2, ["title": str("New goal")])
    let upPost1 = rec(post1, ["platform": str("X"), "title": str("Changed conflict"),
                              "body": str("b"), "goalID": str(goal1.uuidString)])
    let p2 = rec(post2, ["platform": str("X"), "title": str("P2"), "body": str("b"),
                         "goalID": str(goal2.uuidString), "campaignID": str(campaign1.uuidString)])
    let p3 = rec(post3, ["platform": str("X"), "title": str("P3"), "body": str("b"),
                         "campaignID": str(missingID.uuidString)])
    let newAccount2 = rec(account2, ["platform": str("X"), "handle": str("new")])
    let previewPack = P17Core.Payload(
        goals: [rec(goal1, ["title": str("Changed conflict")]), newGoal2],
        posts: [upPost1, p2, p3],
        accounts: [rec(account1, ["platform": str("X"), "handle": str("brand")]), newAccount2],
        lessons: [rec(lesson1, ["text": str("L"), "source": str("agent")])],
        interactions: [rec(interaction1, [
            "platform": str("X"), "author": str("A"), "text": str("T"),
            "accountID": str(account2.uuidString),
            "replyEvidence": .object(["accountID": str(missingID.uuidString)]),
        ])],
        campaigns: [rec(campaign1, ["title": str("C"), "goalID": str(goal1.uuidString)])],
        mentionSources: [rec(mention1, ["name": str("M"), "platform": str("Web"),
                                        "searchURL": str("https://e.com/?q={query}"),
                                        "accountID": str(account2.uuidString)])],
        experiments: [rec(experiment1, ["title": str("E"), "campaignID": str(campaign1.uuidString)])],
        competitorSources: [rec(competitor1, ["name": str("S"), "url": str("https://e.com")])])
    let previewData = P17Core.encode(P17Core.makePack(
        payload: previewPack, appVersion: "0.9.45", exportedAt: exportedDate)) ?? Data()
    switch P17Core.preview(packData: previewData, existingLedger: ledger) {
    case .failure(let failure):
        check("P-17 preview succeeds (got \(failure.rawValue))", false)
    case .success(let preview):
        eq("P-17 preview existing/new/conflict counts",
           [preview.existingCounts["goals"] ?? -1, preview.existingCounts["posts"] ?? -1,
            preview.existingCounts["accounts"] ?? -1, preview.existingCounts["lessons"] ?? -1,
            preview.newCounts["goals"] ?? -1, preview.newCounts["posts"] ?? -1,
            preview.newCounts["accounts"] ?? -1, preview.newCounts["lessons"] ?? -1,
            preview.conflictCounts["goals"] ?? -1, preview.conflictCounts["posts"] ?? -1,
            preview.conflictCounts["accounts"] ?? -1],
           [1, 1, 1, 0, 1, 2, 1, 1, 1, 1, 1])
        eq("P-17 preview totals",
           [preview.totalNew, preview.totalExisting, preview.totalConflicts],
           [10, 3, 3])
        eq("P-17 preview packSHA256 matches pack bytes",
           preview.packSHA256, P17Core.sha256Hex(previewData))
        eq("P-17 preview dangling reference count", preview.danglingReferenceCount, 2)
        check("P-17 preview warnings list dangling/local-assets/unbound",
              preview.warnings == ["dangling-references", "local-assets-not-included",
                                   "accounts-import-unbound"])
        check("P-17 preview warnings omit dangling when zero",
              !preview.warnings.isEmpty && preview.warnings.contains("local-assets-not-included")
                && preview.warnings.contains("accounts-import-unbound"))
    }

    let cleanPack = P17Core.Payload(goals: [rec(goal2, ["title": str("Clean")])])
    let cleanData = P17Core.encode(P17Core.makePack(
        payload: cleanPack, appVersion: "0.9.45", exportedAt: exportedDate)) ?? Data()
    if case .success(let cleanPreview) = P17Core.preview(
        packData: cleanData, existingLedger: .empty) {
        check("P-17 preview without dangling references has zero + two base warnings",
              cleanPreview.danglingReferenceCount == 0
                && cleanPreview.warnings == ["local-assets-not-included", "accounts-import-unbound"]
                && cleanPreview.totalNew == 1 && cleanPreview.conflictCounts["goals"] == 0)
    } else {
        check("P-17 preview without dangling references has zero + two base warnings", false)
    }
    switch P17Core.preview(packData: unknownRecordData, existingLedger: .empty) {
    case .failure(let failure):
        eq("P-17 preview rejects forbidden field", failure, .forbiddenField)
    default:
        check("P-17 preview rejects forbidden field", false)
    }

    // MARK: Merge add-only

    let mergePayload = P17Core.Payload(
        goals: [rec(goal1, ["title": str("Conflict goal")]), rec(goal2, ["title": str("Added goal")])],
        posts: [rec(post1, ["platform": str("X"), "title": str("Conflict post"), "body": str("b")]),
                rec(post2, ["platform": str("X"), "title": str("Added post"), "body": str("b")])],
        accounts: [newAccount2])
    switch P17Core.mergeAddOnly(payload: mergePayload, into: existingPayload) {
    case .failure(let failure):
        check("P-17 mergeAddOnly succeeds (got \(failure.rawValue))", false)
    case .success(let outcome):
        eq("P-17 merge add-only counts",
           [outcome.totalAdded, outcome.totalSkipped,
            outcome.addedCounts["goals"] ?? -1, outcome.addedCounts["posts"] ?? -1,
            outcome.addedCounts["accounts"] ?? -1, outcome.skippedCounts["goals"] ?? -1,
            outcome.skippedCounts["posts"] ?? -1],
           [3, 2, 1, 1, 1, 1, 1])
        check("P-17 merge preserves existing objects/order and appends new in pack order",
              outcome.payload.goals.count == 2
                && outcome.payload.goals.first == existingPayload.goals.first
                && outcome.payload.goals.last?["title"] == .string("Added goal")
                && outcome.payload.posts.first == existingPayload.posts.first
                && outcome.payload.posts.last?["title"] == .string("Added post")
                && outcome.payload.accounts.first == existingPayload.accounts.first
                && outcome.payload.accounts.last == newAccount2)
        check("P-17 merge added payload only carries new records",
              outcome.added.goals == [rec(goal2, ["title": str("Added goal")])]
                && outcome.added.posts.count == 1 && outcome.added.accounts.count == 1
                && outcome.added.lessons.isEmpty)
        check("P-17 merge never alters existing tombstone/local data (Core has no such fields)",
              outcome.payload.accounts.count == 2
                && !outcome.payload.accounts.contains { record in
                    record.keys.contains { P17Core.isForbiddenKey($0) }
                })
    }
    if case .success(let allConflict) = P17Core.mergeAddOnly(
        payload: P17Core.Payload(goals: [rec(goal1, ["title": str("Again")])]),
        into: existingPayload) {
        check("P-17 merge all-conflict adds nothing and preserves existing",
              allConflict.totalAdded == 0 && allConflict.totalSkipped == 1
                && allConflict.payload == existingPayload)
    } else {
        check("P-17 merge all-conflict adds nothing and preserves existing", false)
    }
    let dupPayload = P17Core.Payload(goals: [minimalGoal(goal2), minimalGoal(goal2)])
    switch P17Core.mergeAddOnly(payload: dupPayload, into: existingPayload) {
    case .failure(let failure):
        eq("P-17 merge duplicate UUID inside pack -> corrupt-pack", failure, .corruptPack)
    default:
        check("P-17 merge duplicate UUID inside pack -> corrupt-pack", false)
    }
    switch P17Core.newRecords(in: dupPayload, existingIDs: [:]) {
    case .failure(let failure):
        eq("P-17 newRecords rejects duplicate pack UUIDs", failure, .corruptPack)
    default:
        check("P-17 newRecords rejects duplicate pack UUIDs", false)
    }

    // MARK: Validation helper / encode determinism

    switch P17Core.validate(packData: data,
                            existingCounts: [.goals: 1, .posts: 2]) {
    case .failure(let failure):
        check("P-17 validate returns counts (got \(failure.rawValue))", false)
    case .success(let validation):
        eq("P-17 validate exposes pack/total/existing counts",
           [validation.totalRecords, validation.counts["goals"] ?? -1,
            validation.existingCounts["goals"] ?? -1,
            validation.existingCounts["posts"] ?? -1,
            validation.existingCounts["accounts"] ?? -1],
           [9, 1, 1, 2, 0])
    }
    let encodedAgain = P17Core.encode(fullPayload, appVersion: "0.9.45", exportedAt: exportedDate)
    let encodedThird = P17Core.encode(fullPayload, appVersion: "0.9.45", exportedAt: exportedDate)
    var deterministic = encodedAgain != nil && encodedAgain == encodedThird
    if let encodedAgain, case .success(let reparsed) = P17Core.parse(encodedAgain) {
        deterministic = deterministic && reparsed.payload == fullPayload
    } else {
        deterministic = false
    }
    check("P-17 encode(payload) deterministic and decodable", deterministic)
}
