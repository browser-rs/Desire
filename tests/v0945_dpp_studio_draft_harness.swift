import Foundation

/// v0.9.45 F-16：DPP Studio 草稿恢复/保存前差异审查 Core 纯逻辑用例。
/// 由 tests/main.swift 调用 `testV0945DPPStudioDraft()`（函数名固定）。
func testV0945DPPStudioDraft() {
    typealias Core = DPPStudioDraftCore
    func proto(_ json: String) -> DesireProtocol {
        Core.decodeProtocolText(json).proto ?? DesireProtocol()
    }
    func adapter(_ name: String, hosts: [String] = ["example.com"],
                 paths: [String] = ["/video/"], body: DesireProtocol,
                 notes: String = "notes", download: DPPDownloadRules? = nil,
                 verifiedAt: Date? = nil) -> DPPAdapter {
        DPPAdapter(name: name, hosts: hosts, pathPrefixes: paths, protocolBody: body,
                   notes: notes, verifiedAt: verifiedAt, download: download)
    }
    let baseJSON = """
    {"views":{"list":{"item":".card","fields":{"title":".title"}}},"signals":{"ready":".ready"},"actions":[{"name":"refresh","effects":"local","run":"[{\\"click\\":\\".refresh\\"}]"}]}
    """
    let changedJSON = """
    {"views":{"list":{"item":".card","fields":{"title":".headline"}}},"signals":{"ready":".ready"},"actions":[{"name":"refresh","effects":"local","run":"[{\\"click\\":\\".refresh\\"},{\\"fill\\":{\\"#x\\":\\"a\\"}}]"},{"name":"opsCompose","effects":"local","run":"[{\\"click\\":\\".compose\\"}]"}]}
    """
    let baseProto = proto(baseJSON)
    let changedProto = proto(changedJSON)

    // 1. 草稿键归一化：大小写/空白一致；空上下文 = "new"
    let keyA = Core.draftKey(baseName: " Demo-Site ", initialHost: " Example.COM ")
    let keyB = Core.draftKey(baseName: "demo-site", initialHost: "example.com")
    eq("F-16 键归一化：大小写/空白一致", keyA, keyB)
    check("F-16 键：64 位小写 SHA-256 且 validKey", Core.validKey(keyA) && keyA.count == 64)
    eq("F-16 键：空上下文 = sha256(\"new\")",
       Core.draftKey(baseName: "   ", initialHost: ""),
       Core.sha256Hex(Data("new".utf8)))
    check("F-16 键：不同 base/host 产生不同键",
          Core.draftKey(baseName: "a", initialHost: "example.com")
              != Core.draftKey(baseName: "a", initialHost: "other.com")
              && Core.draftKey(baseName: "a", initialHost: "example.com")
              != Core.draftKey(baseName: "", initialHost: "a|example.com"),
          "\(Core.draftKey(baseName: "a", initialHost: "example.com"))")
    check("F-16 键校验：大写/短串/路径字符拒绝",
          !Core.validKey(String(keyA.uppercased()))
              && !Core.validKey("abc")
              && !Core.validKey("../" + String(keyA.dropFirst(3))))

    // 2. Draft roundtrip / hash / ISO 日期
    let now = Date(timeIntervalSince1970: 1_795_000_000.123999)
    let draft = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: "fp-1",
        name: "  demo-site  ", hostsRaw: "example.com, www.example.com",
        pathPrefixesRaw: "/video/", notes: "line1\r\nline2",
        protocolText: baseJSON, downloadEnabled: true,
        downloadText: "{\"detail\":\"regex:\\\\\\\\.mp4\"}", now: now)
    eq("F-16 make：name 去首尾空白", draft.name, "demo-site")
    eq("F-16 make：notes 换行归一为 LF", draft.notes, "line1\nline2")
    eq("F-16 make：updatedAt 毫秒归一", draft.updatedAt,
       Core.normalizeDate(now))
    eq("F-16 make：key 与归一化上下文一致",
       draft.key, Core.draftKey(baseName: "demo-site", initialHost: "example.com"))
    check("F-16 make：schema dpp-studio-draft/1 且 contentHash 64 位",
          draft.schema == "dpp-studio-draft/1"
              && draft.contentHash.count == 64
              && draft.contentHash == Core.contentHash(
                baseName: draft.baseName, initialHost: draft.initialHost,
                name: draft.name, hostsRaw: draft.hostsRaw,
                pathPrefixesRaw: draft.pathPrefixesRaw, notes: draft.notes,
                protocolText: draft.protocolText, downloadEnabled: draft.downloadEnabled,
                downloadText: draft.downloadText))
    eq("F-16 校验：合法草稿通过", Core.validationFailure(draft), nil)
    guard let encoded = Core.encode(draft) else {
        check("F-16 roundtrip：encode 成功", false)
        return
    }
    check("F-16 roundtrip：encode 确定性", Core.encode(draft) == encoded)
    guard let decoded = Core.decode(encoded) else {
        check("F-16 roundtrip：decode 成功", false)
        return
    }
    eq("F-16 roundtrip：decode 与 Draft 相等", decoded, draft)
    check("F-16 日期：fractional ISO 编码",
          String(data: encoded, encoding: .utf8)?.contains("2026-11-") == true,
          String(data: encoded, encoding: .utf8) ?? "")
    eq("F-16 日期：ISO 往返", Core.date(fromISO: Core.isoString(from: draft.updatedAt)),
       draft.updatedAt)

    // 3. 内容 hash：CRLF 等价、字段变化敏感、updatedAt/ baseFingerprint 不影响
    let crlfDraft = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: "fp-1",
        name: "demo-site", hostsRaw: "example.com, www.example.com",
        pathPrefixesRaw: "/video/", notes: "line1\r\nline2",
        protocolText: baseJSON, downloadEnabled: true,
        downloadText: "{\"detail\":\"regex:\\\\\\\\.mp4\"}",
        now: now.addingTimeInterval(60))
    eq("F-16 hash：换行差异/updatedAt 变化哈希一致", crlfDraft.contentHash, draft.contentHash)
    let changedHash = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: "fp-1",
        name: "demo-site", hostsRaw: "example.com",
        pathPrefixesRaw: "/video/", notes: "line1\nline2",
        protocolText: baseJSON, downloadEnabled: true,
        downloadText: "{\"detail\":\"regex:\\\\\\\\.mp4\"}", now: now).contentHash
    check("F-16 hash：hosts 变化检测", changedHash != draft.contentHash)
    let differentFingerprint = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: "fp-2",
        name: "demo-site", hostsRaw: "example.com, www.example.com",
        pathPrefixesRaw: "/video/", notes: "line1\nline2",
        protocolText: baseJSON, downloadEnabled: true,
        downloadText: "{\"detail\":\"regex:\\\\\\\\.mp4\"}", now: now)
    eq("F-16 hash：baseFingerprint 不改变内容哈希",
       differentFingerprint.contentHash, draft.contentHash)

    // 4. 旧文件/未来字段：手写 decodeIfPresent 缺键可解，未知字段忽略，缺 schema 校验失败
    let minimal = """
    {"key":"\(draft.key)","baseName":"demo-site","initialHost":"example.com",
     "name":"demo-site","hostsRaw":"example.com","pathPrefixesRaw":"",
     "notes":"","protocolText":"{}","downloadEnabled":false,"downloadText":"{}",
     "updatedAt":"2026-11-10T00:00:00.000Z","contentHash":"\(Core.contentHash(baseName: "demo-site", initialHost: "example.com", name: "demo-site", hostsRaw: "example.com", pathPrefixesRaw: "", notes: "", protocolText: "{}", downloadEnabled: false, downloadText: "{}"))",
     "futureField":{"a":1}}
    """
    if let decodedOld = Core.decode(Data(minimal.utf8)) {
        eq("F-16 兼容：缺 schema/baseFingerprint 可解", decodedOld.schema, "")
        eq("F-16 兼容：未知未来字段忽略", decodedOld.name, "demo-site")
        eq("F-16 兼容：无 schema 校验失败 draft-invalid",
           Core.validationFailure(decodedOld), "draft-invalid")
    } else {
        check("F-16 兼容：缺 schema/baseFingerprint 可解", false)
    }
    let wrongSchema = String(minimal.replacingOccurrences(of: "\"key\"", with: "\"schema\":\"dpp-studio-draft/9\",\"key\""))
    if let decodedWrong = Core.decode(Data(wrongSchema.utf8)) {
        eq("F-16 版本：未知 schema 被拒", Core.validationFailure(decodedWrong), "draft-invalid")
    } else {
        check("F-16 版本：未知 schema 被拒", false)
    }
    check("F-16 解码：坏 JSON 返回 nil", Core.decode(Data("{bad".utf8)) == nil)

    // 5. 限额/上限
    let bigNotes = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: nil,
        name: "n", hostsRaw: "example.com", pathPrefixesRaw: "",
        notes: String(repeating: "a", count: Core.maxNotesBytes + 1),
        protocolText: "{}", downloadEnabled: false, downloadText: "{}")
    eq("F-16 限额：notes >8KB = draft-too-large",
       Core.validationFailure(bigNotes), "draft-too-large")
    let bigProto = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: nil,
        name: "n", hostsRaw: "example.com", pathPrefixesRaw: "",
        notes: "", protocolText: String(repeating: "x", count: Core.maxTextBytes + 1),
        downloadEnabled: false, downloadText: "{}")
    eq("F-16 限额：protocolText >400KB = draft-too-large",
       Core.validationFailure(bigProto), "draft-too-large")
    let bigDownload = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: nil,
        name: "n", hostsRaw: "example.com", pathPrefixesRaw: "",
        notes: "", protocolText: "{}", downloadEnabled: true,
        downloadText: String(repeating: "x", count: Core.maxTextBytes + 1))
    eq("F-16 限额：downloadText >400KB = draft-too-large",
       Core.validationFailure(bigDownload), "draft-too-large")
    let bigHosts = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: nil,
        name: "n", hostsRaw: String(repeating: "a", count: Core.maxRawFieldBytes + 1),
        pathPrefixesRaw: "", notes: "", protocolText: "{}",
        downloadEnabled: false, downloadText: "{}")
    eq("F-16 限额：hostsRaw >8KB = draft-too-large",
       Core.validationFailure(bigHosts), "draft-too-large")
    let longName = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: nil,
        name: String(repeating: "n", count: Core.maxNameLength + 1),
        hostsRaw: "example.com", pathPrefixesRaw: "", notes: "",
        protocolText: "{}", downloadEnabled: false, downloadText: "{}")
    eq("F-16 限额：name >80 = draft-invalid",
       Core.validationFailure(longName), "draft-invalid")
    check("F-16 限额：字段上限常量 1MB/400KB/8KB",
          Core.maxDraftBytes == 1_048_576 && Core.maxNotesBytes == 8_192
              && Core.maxTextBytes == 409_600 && Core.maxRawFieldBytes == 8_192)
    var tampered = draft
    tampered.contentHash = String(repeating: "0", count: 64)
    eq("F-16 校验：内容哈希不符被拒", Core.validationFailure(tampered), "draft-invalid")
    var wrongKey = draft
    wrongKey.key = Core.draftKey(baseName: "other", initialHost: "example.com")
    eq("F-16 校验：键与上下文不符被拒", Core.validationFailure(wrongKey), "draft-invalid")

    // 6. 主机/路径列表解析与 DraftMeta
    eq("F-16 hosts 解析：逗号/空白/小写/去空",
       Core.hostList(" Example.COM , , www.Example.com "),
       ["example.com", "www.example.com"])
    eq("F-16 pathPrefixes 解析：保留大小写/去空",
       Core.pathList(" /video/ , ,/Post/ "), ["/video/", "/Post/"])
    let meta = Core.meta(for: draft, bytes: 1234)
    check("F-16 meta：key/baseName/hosts/bytes/hash",
          meta.key == draft.key && meta.baseName == "demo-site"
              && meta.hosts == ["example.com", "www.example.com"]
              && meta.bytes == 1234 && meta.contentHash == draft.contentHash)
    check("F-16 上限常量：maxDrafts = 20", Core.maxDrafts == 20)

    // 7. 已安装指纹与 baseChanged
    let installed = adapter("demo-site", hosts: ["example.com"], paths: ["/video/"],
                            body: baseProto, notes: "notes",
                            verifiedAt: Date(timeIntervalSince1970: 100))
    let fp = Core.canonicalFingerprint(adapter: installed)
    check("F-16 指纹：64 位且稳定",
          fp.count == 64 && fp == Core.canonicalFingerprint(adapter: installed))
    var installedOtherTime = installed
    installedOtherTime.verifiedAt = Date(timeIntervalSince1970: 999_999)
    installedOtherTime.installedAt = Date(timeIntervalSince1970: 5)
    installedOtherTime.sourceURL = "https://example.com/a.json"
    installedOtherTime.packageHash = "abc"
    eq("F-16 指纹：忽略 verifiedAt/installedAt/sourceURL/packageHash",
       Core.canonicalFingerprint(adapter: installedOtherTime), fp)
    var installedChangedHosts = installed
    installedChangedHosts.hosts = ["example.com", "api.example.com"]
    check("F-16 指纹：hosts 变化即变化",
          Core.canonicalFingerprint(adapter: installedChangedHosts) != fp)
    var installedChangedProto = installed
    installedChangedProto.protocolBody = changedProto
    check("F-16 指纹：协议 JSON 变化即变化",
          Core.canonicalFingerprint(adapter: installedChangedProto) != fp)
    let draftFromInstalled = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: fp,
        name: "demo-site", hostsRaw: "example.com", pathPrefixesRaw: "/video/",
        notes: "notes", protocolText: baseJSON, downloadEnabled: false,
        downloadText: "{}", now: now)
    check("F-16 baseChanged：同底稿为 false",
          !Core.baseChanged(draft: draftFromInstalled, installed: installed))
    check("F-16 baseChanged：底稿指纹不同为 true",
          Core.baseChanged(draft: draft, installed: installed))
    check("F-16 baseChanged：安装版消失且草稿有底稿指纹为 true",
          Core.baseChanged(draft: draft, installed: nil))
    check("F-16 baseChanged：新建草稿无底稿指纹/无安装版为 false",
          !Core.baseChanged(draft: Core.make(
            baseName: "", initialHost: "new.example", baseFingerprint: nil,
            name: "new", hostsRaw: "new.example", pathPrefixesRaw: "",
            notes: "", protocolText: "{}", downloadEnabled: false,
            downloadText: "{}"), installed: nil))

    // 8. 同内容判定
    check("F-16 sameContent：与已安装完全一致",
          Core.sameContentAsInstalled(draft: draftFromInstalled, installed: installed))
    check("F-16 sameContent：名称/hosts/协议不同则 false",
          !Core.sameContentAsInstalled(draft: draft, installed: installed)
              && !Core.sameContentAsInstalled(
                draft: Core.make(
                    baseName: "demo-site", initialHost: "example.com",
                    baseFingerprint: fp, name: "demo-site",
                    hostsRaw: "example.com", pathPrefixesRaw: "/video/",
                    notes: "notes", protocolText: "{}", downloadEnabled: false,
                    downloadText: "{}"), installed: installed))

    // 9. diff 复用历史 diff Core：字段/主机/路径/动作/风险
    let diffDraft = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: fp,
        name: "demo-site", hostsRaw: "example.com, www.example.com",
        pathPrefixesRaw: "/new/", notes: "new notes",
        protocolText: changedJSON, downloadEnabled: true,
        downloadText: "{\"detail\":\"regex:\\\\.mp4\"}", now: now)
    let diff = Core.diff(draft: diffDraft, installed: installed)
    check("F-16 diff：复用历史 diff 且 baseChanged=false/newAdapter=false",
          !diff.protocolUnreadable && !diff.baseChanged && !diff.newAdapter
              && diff.installedName == "demo-site" && diff.report != nil)
    if let report = diff.report {
        eq("F-16 diff：新增主机", report.hosts.added, ["www.example.com"])
        eq("F-16 diff：移除路径前缀", report.pathPrefixes.removed, ["/video/"])
        eq("F-16 diff：新增路径前缀", report.pathPrefixes.added, ["/new/"])
        eq("F-16 diff：新增动作", report.actions.added, ["opsCompose"])
        eq("F-16 diff：变更动作", report.actions.changed, ["refresh"])
        let codes = Set(report.riskFlags.map(\.code))
        check("F-16 diff：风险 flags 含 hosts-expanded/path-prefix-removed/new-actions/actions-changed",
              codes.contains("hosts-expanded")
                  && codes.contains("path-prefix-removed")
                  && codes.contains("new-actions")
                  && codes.contains("actions-changed"),
              "\(codes)")
        check("F-16 diff：download 变化与字段",
              report.downloadChanged && report.downloadFields.contains { $0.field == "detail" })
        check("F-16 diff：hasChanges=true 与摘要 tokens",
              Core.hasChanges(report)
                  && Core.changeSummary(report).contains("+1 host")
                  && Core.changeSummary(report).contains("+1 action")
                  && Core.changeSummary(report).contains("~1 action"))
        check("F-16 diff：metadata 变化（notes）",
              report.metadata.contains { $0.field == "notes" })
    } else {
        check("F-16 diff：复用历史 diff", false)
    }
    let sameDiff = Core.diff(draft: draftFromInstalled, installed: installed)
    if let report = sameDiff.report {
        check("F-16 diff：同内容无变化无风险",
              !Core.hasChanges(report) && sameDiff.riskFlags.isEmpty
                  && !Core.diff(draft: draftFromInstalled, installed: installed).baseChanged,
              "\(sameDiff.riskFlags.map(\.code))")
    } else {
        check("F-16 diff：同内容无变化无风险", false)
    }

    // 10. base-changed warning
    var olderFingerprintDraft = diffDraft
    olderFingerprintDraft.baseFingerprint = "stale-fingerprint"
    // contentHash 不含 baseFingerprint，草稿仍有效。
    eq("F-16 baseChanged：改指纹后草稿仍有效",
       Core.validationFailure(olderFingerprintDraft), nil)
    let baseChangedDiff = Core.diff(draft: olderFingerprintDraft, installed: installed)
    check("F-16 diff：baseChanged=true 且 riskFlags 含 base-changed",
          baseChangedDiff.baseChanged
              && baseChangedDiff.riskFlags.contains { $0.code == "base-changed" }
              && baseChangedDiff.report?.riskFlags.contains { $0.code == "base-changed" } == true,
          "\(baseChangedDiff.riskFlags.map(\.code))")

    // 11. 新适配器路径：newAdapter=true + validation 摘要（不假装历史 diff）
    let newDraft = Core.make(
        baseName: "", initialHost: "new.example", baseFingerprint: nil,
        name: "new-adapter", hostsRaw: "new.example", pathPrefixesRaw: "missing-slash",
        notes: "", protocolText: baseJSON, downloadEnabled: false,
        downloadText: "{}", now: now)
    let newDiff = Core.diff(draft: newDraft, installed: nil)
    check("F-16 新适配器：newAdapter=true 且无历史 report",
          !newDiff.protocolUnreadable && newDiff.newAdapter && newDiff.report == nil
              && newDiff.validation != nil)
    check("F-16 新适配器：validation 诊断/风险含 path-prefix-invalid",
          newDiff.validation?.valid == false
              && newDiff.riskFlags.contains { $0.code == "path-prefix-invalid" }
              && newDiff.validation?.diagnostics.contains { $0.code == "path-prefix-invalid" } == true,
          "\(newDiff.riskFlags.map(\.code))")

    // 12. 协议不可读：草稿可保存（半截编辑），diff 返回 protocol-unreadable 且不算风险
    let brokenDraft = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: fp,
        name: "demo-site", hostsRaw: "example.com", pathPrefixesRaw: "",
        notes: "", protocolText: "{\"views\":", downloadEnabled: false,
        downloadText: "{}", now: now)
    eq("F-16 半截草稿：坏协议文本仍通过草稿校验",
       Core.validationFailure(brokenDraft), nil)
    let brokenDiff = Core.diff(draft: brokenDraft, installed: installed)
    check("F-16 半截草稿：diff protocolUnreadable/代码/诊断",
          brokenDiff.protocolUnreadable && !brokenDiff.protocolIssues.isEmpty
              && brokenDiff.diagnostics.contains { $0.code == "protocol-unreadable" }
              && brokenDiff.report == nil,
          "\(brokenDiff.protocolIssues)")
    let parsedBroken = Core.draftAdapter(from: brokenDraft)
    check("F-16 半截草稿：draftAdapter 返回 protocolError",
          parsedBroken.adapter == nil && parsedBroken.protocolError != nil)

    // 13. 下载 JSON 不可读：草稿合法，diff 报 download-unreadable warning
    let brokenDownload = Core.make(
        baseName: "demo-site", initialHost: "example.com", baseFingerprint: fp,
        name: "demo-site", hostsRaw: "example.com", pathPrefixesRaw: "/video/",
        notes: "notes", protocolText: baseJSON, downloadEnabled: true,
        downloadText: "{bad", now: now)
    eq("F-16 坏下载草稿：仍通过草稿校验",
       Core.validationFailure(brokenDownload), nil)
    let brokenDownloadDiff = Core.diff(draft: brokenDownload, installed: installed)
    check("F-16 坏下载草稿：diff downloadUnreadable + warning",
          !brokenDownloadDiff.protocolUnreadable
              && brokenDownloadDiff.downloadUnreadable
              && brokenDownloadDiff.riskFlags.contains { $0.code == "download-unreadable" })
    let newBrokenDownload = Core.diff(
        draft: Core.make(
            baseName: "", initialHost: "new.example", baseFingerprint: nil,
            name: "new-adapter", hostsRaw: "new.example", pathPrefixesRaw: "",
            notes: "", protocolText: baseJSON, downloadEnabled: true,
            downloadText: "{bad", now: now),
        installed: nil)
    check("F-16 坏下载新适配器：validation 含 download-rule-invalid",
          newBrokenDownload.validation?.diagnostics.contains { $0.code == "download-rule-invalid" } == true)
}
