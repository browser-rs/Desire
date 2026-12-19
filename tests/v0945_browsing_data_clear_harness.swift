import Foundation

/// v0.9.45 B-16：清除浏览数据作用域化 Core 纯逻辑断言。
/// Integration: call `testV0945BrowsingDataClear()` from `tests/main.swift` and add
/// `BrowsingDataClearCore.swift` + this file to `tests/run.sh` SOURCES.
func testV0945BrowsingDataClear() {
    typealias Core = BrowsingDataClearCore
    let profileID = UUID(uuidString: "B1600001-0000-4000-8000-000000000101")!
    let containerID = UUID(uuidString: "B1600001-0000-4000-8000-000000000102")!
    let webAppID = UUID(uuidString: "B1600001-0000-4000-8000-000000000103")!
    let lowerProfileID = profileID.uuidString.lowercased()

    // MARK: Scope parse / format / validation

    eq("B-16 scope parse: default", Core.Scope.parse("default"), .defaultStore)
    eq("B-16 scope parse: profile UUID normalizes to uppercase",
       Core.Scope.parse("profile:\(lowerProfileID)")?.rawValue,
       "profile:\(profileID.uuidString)")
    eq("B-16 scope parse: container", Core.Scope.parse("container:\(containerID.uuidString)"),
       .container(containerID))
    eq("B-16 scope parse: webapp", Core.Scope.parse("webapp:\(webAppID.uuidString)"),
       .webApp(webAppID))
    eq("B-16 scope format: default rawValue", Core.Scope.defaultStore.rawValue, "default")
    eq("B-16 scope format: profile rawValue", Core.Scope.profile(profileID).rawValue,
       "profile:\(profileID.uuidString)")
    eq("B-16 scope format: container rawValue", Core.Scope.container(containerID).rawValue,
       "container:\(containerID.uuidString)")
    eq("B-16 scope format: webApp rawValue", Core.Scope.webApp(webAppID).rawValue,
       "webapp:\(webAppID.uuidString)")
    eq("B-16 scope format: scopeString mirrors rawValue",
       Core.Scope.webApp(webAppID).scopeString, Core.Scope.webApp(webAppID).rawValue)
    check("B-16 scope parse: empty rejected", Core.Scope.parse("") == nil)
    check("B-16 scope parse: default with payload rejected",
          Core.Scope.parse("default:profile") == nil && Core.Scope.parse("default:") == nil)
    check("B-16 scope parse: empty UUID rejected",
          Core.Scope.parse("profile:") == nil && Core.Scope.parse("container:") == nil)
    check("B-16 scope parse: malformed UUID rejected",
          Core.Scope.parse("profile:not-a-uuid") == nil
            && Core.Scope.parse("container:123") == nil
            && Core.Scope.parse("webapp:\(profileID.uuidString)x") == nil)
    check("B-16 scope parse: extra segment rejected",
          Core.Scope.parse("profile:\(profileID.uuidString):extra") == nil)
    check("B-16 scope parse: unknown prefix rejected",
          Core.Scope.parse("unknown:\(profileID.uuidString)") == nil
            && Core.Scope.parse("PROFILE:\(profileID.uuidString)") == nil)
    check("B-16 scope parse: whitespace rejected",
          Core.Scope.parse(" profile:\(profileID.uuidString)") == nil
            && Core.Scope.parse("default ") == nil)

    // MARK: Scope Codable roundtrip

    let encodedScope = try? JSONEncoder().encode(Core.Scope.profile(profileID))
    eq("B-16 scope Codable: encodes as raw string",
       encodedScope.flatMap { String(data: $0, encoding: .utf8) },
       "\"profile:\(profileID.uuidString)\"")
    let decodedScope = encodedScope.flatMap {
        try? JSONDecoder().decode(Core.Scope.self, from: $0)
    }
    eq("B-16 scope Codable: roundtrip", decodedScope, .profile(profileID))
    let badScopeData = Data("\"bogus\"".utf8)
    check("B-16 scope Codable: invalid raw string throws",
          (try? JSONDecoder().decode(Core.Scope.self, from: badScopeData)) == nil)

    // MARK: History capability truth table

    check("B-16 history capable: default true", Core.Scope.defaultStore.isHistoryCapable)
    check("B-16 history capable: profile true", Core.Scope.profile(profileID).isHistoryCapable)
    check("B-16 history capable: container false", !Core.Scope.container(containerID).isHistoryCapable)
    check("B-16 history capable: webApp false", !Core.Scope.webApp(webAppID).isHistoryCapable)
    check("B-16 requiresHistorySkip: inverse of capable",
          !Core.Scope.defaultStore.requiresHistorySkip
            && !Core.Scope.profile(profileID).requiresHistorySkip
            && Core.Scope.container(containerID).requiresHistorySkip
            && Core.Scope.webApp(webAppID).requiresHistorySkip)
    check("B-16 scope title: generic labels present",
          !Core.Scope.defaultStore.title.isEmpty
            && !Core.Scope.profile(profileID).title.isEmpty
            && !Core.Scope.container(containerID).title.isEmpty
            && !Core.Scope.webApp(webAppID).title.isEmpty)

    // MARK: Range parse / validation / since

    eq("B-16 range parse: lastHour canonical",
       Core.Range.parse("lastHour"), .lastHour)
    eq("B-16 range parse: legacy pastHour alias",
       Core.Range.parse("pastHour"), .lastHour)
    eq("B-16 range parse: today canonical",
       Core.Range.parse("today"), .today)
    eq("B-16 range parse: legacy pastDay alias",
       Core.Range.parse("pastDay"), .today)
    eq("B-16 range parse: lastWeek canonical",
       Core.Range.parse("lastWeek"), .lastWeek)
    eq("B-16 range parse: legacy pastWeek alias",
       Core.Range.parse("pastWeek"), .lastWeek)
    eq("B-16 range parse: allTime",
       Core.Range.parse("allTime"), .allTime)
    check("B-16 range parse: invalid rejected",
          Core.Range.parse("") == nil && Core.Range.parse("yesterday") == nil
            && Core.Range.parse("PASTHOUR") == nil && Core.Range.parse("lastHour ") == nil)

    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(secondsFromGMT: 0)!
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    eq("B-16 range since: lastHour is now - 3600s",
       Core.Range.lastHour.since(now: now, calendar: utc),
       now.addingTimeInterval(-3_600))
    eq("B-16 range since: today is calendar start of day",
       Core.Range.today.since(now: now, calendar: utc),
       utc.startOfDay(for: now))
    eq("B-16 range since: lastWeek is now - 7 days",
       Core.Range.lastWeek.since(now: now, calendar: utc),
       now.addingTimeInterval(-7 * 86_400))
    eq("B-16 range since: allTime is nil",
       Core.Range.allTime.since(now: now, calendar: utc), Optional<Date>.none)
    check("B-16 range Codable: legacy raw string decodes",
          (try? JSONDecoder().decode(Core.Range.self, from: Data("\"pastHour\"".utf8))) == .lastHour)
    check("B-16 range Codable: unknown raw string throws",
          (try? JSONDecoder().decode(Core.Range.self, from: Data("\"soon\"".utf8))) == nil)

    // MARK: Request / flags

    let empty = Core.Request.empty()
    check("B-16 request: empty has all flags false",
          !empty.cookies && !empty.cache && !empty.storage && !empty.history
            && empty.range == .allTime && empty.scope == .defaultStore && empty.isEmpty)
    let defaultRequest = Core.Request(scope: .defaultStore)
    check("B-16 request: defaults all flags true + allTime",
          defaultRequest.cookies && defaultRequest.cache && defaultRequest.storage
            && defaultRequest.history && defaultRequest.range == .allTime
            && !defaultRequest.isEmpty)
    check("B-16 request: flags bridge mirrors fields",
          Core.Request(scope: .profile(profileID),
                       flags: Core.Flags(cookies: false, cache: true,
                                         storage: false, history: false),
                       range: .today).flags
            == Core.Flags(cookies: false, cache: true, storage: false, history: false))

    // MARK: WebKit type combinations

    let allPlan = Core.classify(Core.Request(scope: .defaultStore))
    eq("B-16 types: all flags yields seven sorted WebKit types",
       allPlan.webKitTypes,
       ["WKWebsiteDataTypeCookies", "WKWebsiteDataTypeDiskCache",
        "WKWebsiteDataTypeIndexedDBDatabases", "WKWebsiteDataTypeLocalStorage",
        "WKWebsiteDataTypeMemoryCache", "WKWebsiteDataTypeSessionStorage",
        "WKWebsiteDataTypeWebSQLDatabases"])
    eq("B-16 types: cookies only",
       Core.classify(scope: .defaultStore, cookies: true, cache: false,
                     storage: false, history: false).webKitTypes,
       ["WKWebsiteDataTypeCookies"])
    eq("B-16 types: cache only includes disk + memory",
       Core.classify(scope: .defaultStore, cookies: false, cache: true,
                     storage: false, history: false).webKitTypes,
       ["WKWebsiteDataTypeDiskCache", "WKWebsiteDataTypeMemoryCache"])
    eq("B-16 types: storage only includes local/session/indexeddb/websql",
       Core.classify(scope: .defaultStore, cookies: false, cache: false,
                     storage: true, history: false).webKitTypes,
       ["WKWebsiteDataTypeIndexedDBDatabases", "WKWebsiteDataTypeLocalStorage",
        "WKWebsiteDataTypeSessionStorage", "WKWebsiteDataTypeWebSQLDatabases"])
    check("B-16 types: no flags yields empty type list",
          Core.classify(Core.Request.empty()).webKitTypes.isEmpty)

    // MARK: Truth table: scope × history × shared session

    eq("B-16 truth table: default history targets defaultStore",
       allPlan.historyTarget, .defaultStore)
    check("B-16 truth table: default has no warnings/skip and clears",
          allPlan.warnings.isEmpty && allPlan.historySkipped == nil && allPlan.clearsAnything)
    eq("B-16 truth table: profile history targets profile id",
       Core.classify(Core.Request(scope: .profile(profileID))).historyTarget,
       .profile(profileID))
    check("B-16 truth table: profile no skip",
          Core.classify(Core.Request(scope: .profile(profileID))).historySkipped == nil)

    let containerPlan = Core.classify(Core.Request(scope: .container(containerID)))
    check("B-16 truth table: container history skipped, never targets history",
          containerPlan.historyTarget == .none
            && containerPlan.historySkipped == "not-applicable"
            && containerPlan.clearsAnything && containerPlan.warnings.isEmpty)
    let containerHistoryOnly = Core.classify(
        Core.Request(scope: .container(containerID), cookies: false, cache: false,
                     storage: false, history: true))
    check("B-16 truth table: container history-only clears nothing",
          !containerHistoryOnly.clearsAnything
            && containerHistoryOnly.historyTarget == .none
            && containerHistoryOnly.historySkipped == "not-applicable")
    let containerHistoryOff = Core.classify(
        Core.Request(scope: .container(containerID), cookies: true, cache: false,
                     storage: false, history: false))
    check("B-16 truth table: container with history off has no skip marker",
          containerHistoryOff.historySkipped == nil
            && containerHistoryOff.historyTarget == .none)

    let normalWebApp = Core.classify(Core.Request(scope: .webApp(webAppID)))
    check("B-16 truth table: normal webApp skips history without warnings",
          normalWebApp.historyTarget == .none
            && normalWebApp.historySkipped == "not-applicable"
            && normalWebApp.warnings.isEmpty && normalWebApp.clearsAnything)
    let sharedWebApp = Core.classify(
        Core.Request(scope: .webApp(webAppID)), webAppShareSession: true)
    check("B-16 truth table: shared-session webApp emits warning + skip",
          sharedWebApp.warnings == ["shared-session"]
            && sharedWebApp.historyTarget == .none
            && sharedWebApp.historySkipped == "not-applicable")
    check("B-16 truth table: shared-session flag ignored for non-webApp scopes",
          Core.classify(Core.Request(scope: .defaultStore),
                        webAppShareSession: true).warnings.isEmpty
            && Core.classify(Core.Request(scope: .container(containerID)),
                             webAppShareSession: true).warnings.isEmpty)

    // MARK: Empty selection / history-only

    let emptyPlan = Core.classify(Core.Request.empty())
    check("B-16 empty: all false yields empty plan",
          emptyPlan.webKitTypes.isEmpty && emptyPlan.historyTarget == .none
            && !emptyPlan.clearsAnything && emptyPlan.warnings.isEmpty
            && emptyPlan.historySkipped == nil)
    let historyOnlyDefault = Core.classify(
        Core.Request(scope: .defaultStore, cookies: false, cache: false,
                     storage: false, history: true, range: .lastHour))
    check("B-16 history-only default clears anything and has no WebKit types",
          historyOnlyDefault.clearsAnything && historyOnlyDefault.webKitTypes.isEmpty
            && historyOnlyDefault.historyTarget == .defaultStore)

    // MARK: Hashable / equality stability

    let scopeSet: Set<Core.Scope> = [
        .defaultStore, .profile(profileID), .container(containerID),
        .webApp(webAppID), .profile(profileID),
    ]
    eq("B-16 scope Hashable: duplicate profile collapses", scopeSet.count, 4)
    eq("B-16 scope equality: lower/upper UUID parse equal",
       Core.Scope.parse("profile:\(lowerProfileID)"), .profile(profileID))
}
