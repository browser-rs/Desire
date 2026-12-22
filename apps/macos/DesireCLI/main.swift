import AppKit
import Darwin
import Foundation

struct CLIAppInfo {
    let bundleURL: URL
    let bundleID: String
    let version: String
    let build: String
}

func resolveAppInfo() -> CLIAppInfo? {
    let executable = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    let appURL = executable.deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
    guard let dict = NSDictionary(contentsOf: plistURL) as? [String: Any],
          let bundleID = dict["CFBundleIdentifier"] as? String,
          bundleID.hasPrefix("me.siwi.Desire") else { return nil }
    let version = (dict["CFBundleShortVersionString"] as? String) ?? "?"
    let build = (dict["CFBundleVersion"] as? String) ?? "?"
    return CLIAppInfo(bundleURL: appURL, bundleID: bundleID, version: version, build: build)
}

func defaultDataDirectory() -> URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Desire", isDirectory: true)
}

func dataDirectory(override: String?) -> URL {
    guard let override else { return defaultDataDirectory() }
    return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
}

func jsonString(_ object: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: object,
                                                 options: [.sortedKeys]),
          let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
}

func printJSON(_ object: [String: Any]) {
    FileHandle.standardOutput.write(Data((jsonString(object) + "\n").utf8))
}

func fail(_ failure: CLIContractCore.Failure, json: Bool, detail: String? = nil) -> Never {
    let code = CLIContractCore.code(for: failure)
    let message = detail ?? CLIContractCore.message(for: failure)
    if json {
        printJSON(["ok": false, "code": code, "error": message])
    } else {
        FileHandle.standardError.write(Data(("desire: " + message + "\n").utf8))
    }
    exit(CLIContractCore.exitCode(for: failure))
}

let usageText = """
desire — Desire browser command line

USAGE
  desire open <url|path>
  desire search <query...>
  desire internal <page>
  desire status [--json]
  desire tabs [--json]
  desire navigate <url|path> [--tab <uuid>] [--window <session-key>] [--json]
  desire install-cli [--dir <dir>] [--force]
  desire version [--json]
  desire skill [--json]
  desire help [--json]

GLOBAL
  --json              Print one JSON object (errors on stdout; human errors on stderr)
  --data-dir <path>   Use an isolated Desire data directory (dev / hermetic tests)
  --help, --version

EXIT CODES
  0 ok · 1 failed · 2 usage · 3 app unreachable · 4 control disabled/unauthorized · 5 target conflict
"""

struct LaunchFailure: Error {
    let detail: String
}

func launchThroughWorkspace(_ url: URL, app: CLIAppInfo) throws {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    configuration.createsNewApplicationInstance = false
    let semaphore = DispatchSemaphore(value: 0)
    var openError: Error?
    NSWorkspace.shared.open([url], withApplicationAt: app.bundleURL,
                            configuration: configuration) { _, error in
        openError = error
        semaphore.signal()
    }
    let deadline = Date().addingTimeInterval(3)
    while semaphore.wait(timeout: .now() + 0.05) == .timedOut {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        if Date() >= deadline { break }
    }
    if let openError {
        throw LaunchFailure(detail: "could not open \(url.absoluteString): \(openError.localizedDescription)")
    }
}

func unixSocketRequest(path: String, requestData: Data) throws -> Data {
    let pathBytes = Array(path.utf8CString)
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let capacity = MemoryLayout.size(ofValue: addr.sun_path)
    guard pathBytes.count <= capacity else {
        throw CLIContractCore.Failure.io("control socket path is too long")
    }
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        guard let base = raw.baseAddress else { return }
        pathBytes.withUnsafeBufferPointer { buffer in
            guard let source = buffer.baseAddress else { return }
            base.copyMemory(from: source, byteCount: buffer.count)
        }
    }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw CLIContractCore.Failure.controlUnreachable }
    defer { close(fd) }

    var timeout = timeval(tv_sec: 3, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    var noSigPipe: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

    let result = withUnsafePointer(to: &addr) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
            connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }
    guard result == 0 else { throw CLIContractCore.Failure.controlUnreachable }

    try requestData.withUnsafeBytes { raw in
        guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
        var offset = 0
        while offset < raw.count {
            let written = write(fd, base.advanced(by: offset), raw.count - offset)
            if written <= 0 {
                if errno == EINTR { continue }
                throw CLIContractCore.Failure.controlUnreachable
            }
            offset += written
        }
    }

    var response = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while response.count < CLIContractCore.maxResponseBytes {
        let count = read(fd, &buffer, buffer.count)
        if count < 0 {
            if errno == EINTR { continue }
            if errno == EAGAIN || errno == EWOULDBLOCK {
                throw CLIContractCore.Failure.controlUnreachable
            }
            break
        }
        if count == 0 { break }
        response.append(buffer, count: count)
        if response.contains(0x0A) { break }
    }
    guard !response.isEmpty else { throw CLIContractCore.Failure.controlUnreachable }
    return response
}

func controlRequest(command: String, params: [String: String]?,
                    paths: CLIContractCore.ControlPaths) throws -> [String: Any] {
    guard let token = CLIContractCore.readToken(at: paths.tokenURL) else {
        throw CLIContractCore.Failure.controlDisabled
    }
    let request = CLIContractCore.Request(token: token, command: command, params: params)
    guard let encoded = CLIContractCore.encodeRequest(request) else {
        throw CLIContractCore.Failure.io("could not encode control request")
    }
    let responseData = try unixSocketRequest(path: paths.socketURL.path, requestData: encoded)
    guard let object = try? JSONSerialization.jsonObject(with: responseData) as? [String: Any] else {
        throw CLIContractCore.Failure.controlUnreachable
    }
    if object["ok"] as? Bool == false {
        let code = object["code"] as? String ?? ""
        switch code {
        case "unauthorized": throw CLIContractCore.Failure.unauthorized
        case "control-disabled": throw CLIContractCore.Failure.controlDisabled
        case "tab-not-found": throw CLIContractCore.Failure.tabNotFound
        case "no-active-window": throw CLIContractCore.Failure.noActiveWindow
        case "control-unreachable": throw CLIContractCore.Failure.controlUnreachable
        default:
            let detail = object["error"] as? String ?? code
            throw CLIContractCore.Failure.navigateFailed(detail)
        }
    }
    return object
}

// MARK: - Argument parsing

var rawArgs = Array(CommandLine.arguments.dropFirst())
var jsonOutput = false
var dataDirOverride: String?
var filtered: [String] = []
var index = 0
while index < rawArgs.count {
    let arg = rawArgs[index]
    switch arg {
    case "--json":
        jsonOutput = true
    case "--data-dir":
        guard index + 1 < rawArgs.count else {
            fail(.usage("--data-dir needs a path"), json: jsonOutput)
        }
        dataDirOverride = rawArgs[index + 1]
        index += 1
    case _ where arg.hasPrefix("--data-dir="):
        dataDirOverride = String(arg.dropFirst("--data-dir=".count))
    default:
        filtered.append(arg)
    }
    index += 1
}

func printHuman(_ string: String) {
    FileHandle.standardOutput.write(Data((string + "\n").utf8))
}

func humanTabs(_ object: [String: Any]) {
    guard let windows = object["windows"] as? [[String: Any]] else {
        printHuman("No windows.")
        return
    }
    for window in windows {
        let title = window["title"] as? String ?? ""
        let id = window["id"] as? String ?? ""
        printHuman("\(title.isEmpty ? "Window" : title) [\(id)]")
        for tab in (window["tabs"] as? [[String: Any]] ?? []) {
            let marker = (tab["selected"] as? Bool) == true ? "*" : " "
            let index = tab["index"] as? Int ?? 0
            let title = tab["title"] as? String ?? ""
            let url = tab["url"] as? String ?? ""
            printHuman("  \(marker) \(index)  \(title)  \(url)")
        }
    }
}

func parseOption(_ flag: String, in args: [String], requireValue: Bool = true) -> (value: String?, rest: [String], missing: Bool) {
    var value: String?
    var rest: [String] = []
    var missing = false
    var i = 0
    while i < args.count {
        if args[i] == flag {
            guard i + 1 < args.count else {
                missing = true
                i += 1
                continue
            }
            value = args[i + 1]
            i += 2
        } else {
            rest.append(args[i])
            i += 1
        }
    }
    _ = requireValue
    return (value, rest, missing)
}

let command = filtered.first?.lowercased()
let commandArgs = command == nil ? [] : Array(filtered.dropFirst())

if command == nil {
    printHuman(usageText)
    exit(0)
}
if command == "help" || command == "--help" || command == "-h" {
    if !commandArgs.isEmpty {
        fail(.usage("help takes no arguments except --json"), json: jsonOutput)
    }
    if jsonOutput {
        let app = resolveAppInfo()
        var payload: [String: Any] = [
            "ok": true,
            "schemaVersion": CLIContractCore.capabilitySchemaVersion,
            "commands": CLIContractCore.capabilities.map { item -> [String: Any] in
                [
                    "name": item.name,
                    "usage": item.usage,
                    "summary": item.summary,
                    "requiresControl": item.requiresControl,
                    "launchesApp": item.launchesApp,
                ]
            },
        ]
        if let app {
            payload["app"] = ["version": app.version, "build": app.build, "bundleID": app.bundleID]
        }
        printJSON(payload)
    } else {
        printHuman(usageText)
    }
    exit(0)
}

let app = resolveAppInfo()
if command == "version" || command == "--version" {
    guard let app else { fail(.appNotFound, json: jsonOutput) }
    if jsonOutput {
        printJSON(["ok": true, "cliVersion": CLIContractCore.toolVersion,
                   "appVersion": app.version, "build": app.build, "bundleID": app.bundleID])
    } else {
        printHuman("desire \(CLIContractCore.toolVersion) (Desire \(app.version) build \(app.build), \(app.bundleID))")
    }
    exit(0)
}

if command == "install-cli" {
    let dirOpt = parseOption("--dir", in: commandArgs)
    if dirOpt.missing { fail(.usage("--dir needs a path"), json: jsonOutput) }
    let force = commandArgs.contains("--force")
    let dirPath = dirOpt.value ?? "~/.local/bin"
    let directory = URL(fileURLWithPath: (dirPath as NSString).expandingTildeInPath, isDirectory: true)
    let cliURL = URL(fileURLWithPath: CommandLine.arguments[0])
    do {
        let link = try CLIContractCore.installSymlink(cliURL: cliURL, directory: directory, force: force)
        if jsonOutput {
            printJSON(["ok": true, "path": link.path, "target": cliURL.resolvingSymlinksInPath().path])
        } else {
            printHuman("Installed \(link.path) → \(cliURL.resolvingSymlinksInPath().path)")
            let dirAbs = link.deletingLastPathComponent().path
            printHuman("If needed, add it to PATH: export PATH=\"\(dirAbs):$PATH\"")
        }
        exit(0)
    } catch let failure as CLIContractCore.Failure {
        fail(failure, json: jsonOutput)
    } catch {
        fail(.io(error.localizedDescription), json: jsonOutput)
    }
}

guard let app else { fail(.appNotFound, json: jsonOutput) }
let paths = CLIContractCore.paths(bundleID: app.bundleID, dataDir: dataDirectory(override: dataDirOverride))

switch command {
case "open":
    guard let raw = commandArgs.first else { fail(.usage("open needs a URL or file path"), json: jsonOutput) }
    switch CLIContractCore.openURL(from: raw) {
    case .failure(let failure):
        fail(failure, json: jsonOutput)
    case .success(let url):
        do {
            try launchThroughWorkspace(url, app: app)
            if jsonOutput { printJSON(["ok": true, "opened": url.absoluteString]) }
            exit(0)
        } catch let failure as LaunchFailure {
            fail(.io(failure.detail), json: jsonOutput)
        } catch {
            fail(.io(error.localizedDescription), json: jsonOutput)
        }
    }

case "search":
    let query = commandArgs.joined(separator: " ")
    guard let link = CLIContractCore.searchLink(query: query) else {
        fail(.invalidQuery, json: jsonOutput)
    }
    do {
        try launchThroughWorkspace(link, app: app)
        if jsonOutput { printJSON(["ok": true, "search": query]) }
        exit(0)
    } catch let failure as LaunchFailure {
        fail(.io(failure.detail), json: jsonOutput)
    } catch {
        fail(.io(error.localizedDescription), json: jsonOutput)
    }

case "internal":
    guard let raw = commandArgs.first, let link = CLIContractCore.internalLink(page: raw) else {
        fail(.usage("internal needs one of: " + CLIContractCore.allowedInternalPages.joined(separator: ", ")),
             json: jsonOutput)
    }
    do {
        try launchThroughWorkspace(link, app: app)
        if jsonOutput { printJSON(["ok": true, "url": link.absoluteString]) }
        exit(0)
    } catch let failure as LaunchFailure {
        fail(.io(failure.detail), json: jsonOutput)
    } catch {
        fail(.io(error.localizedDescription), json: jsonOutput)
    }

case "status":
    let tokenPresent = CLIContractCore.readToken(at: paths.tokenURL) != nil
    var state = "disabled"
    var extra: [String: Any] = [:]
    if tokenPresent {
        for attempt in 0..<3 {
            do {
                let response = try controlRequest(command: "status", params: nil, paths: paths)
                state = "ready"
                for key in ["windows", "tabs"] {
                    if let value = response[key] { extra[key] = value }
                }
                break
            } catch {
                if attempt < 2 { usleep(200_000) }
            }
        }
    }
    var control: [String: Any] = [
        "state": state,
        "socketPath": paths.socketURL.path,
        "tokenPresent": tokenPresent,
    ]
    if let windows = extra["windows"] { control["windows"] = windows }
    if let tabs = extra["tabs"] { control["tabs"] = tabs }
    if jsonOutput {
        printJSON(["ok": true,
                   "app": ["version": app.version, "build": app.build, "bundleID": app.bundleID],
                   "control": control])
    } else {
        printHuman("Desire \(app.version) (\(app.build)) · local control: \(state)")
        if let tabs = extra["tabs"], let windows = extra["windows"] {
            printHuman("windows \(windows) · tabs \(tabs)")
        }
    }
    exit(0)

case "tabs":
    do {
        let response = try controlRequest(command: "tabs", params: nil, paths: paths)
        if jsonOutput {
            var out = response
            out["ok"] = true
            printJSON(out)
        } else {
            humanTabs(response)
        }
        exit(0)
    } catch let failure as CLIContractCore.Failure {
        fail(failure, json: jsonOutput)
    } catch {
        fail(.io(error.localizedDescription), json: jsonOutput)
    }

case "navigate":
    let tabOpt = parseOption("--tab", in: commandArgs)
    let windowOpt = parseOption("--window", in: tabOpt.rest)
    if tabOpt.missing { fail(.usage("--tab needs a tab UUID"), json: jsonOutput) }
    if windowOpt.missing { fail(.usage("--window needs a session key"), json: jsonOutput) }
    let targetParts = windowOpt.rest.filter { !$0.hasPrefix("--") }
    guard !targetParts.isEmpty else { fail(.usage("navigate needs a URL or file path"), json: jsonOutput) }
    let rawTarget = targetParts.joined(separator: " ")
    guard !rawTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        fail(.usage("navigate needs a URL or file path"), json: jsonOutput)
    }
    var params: [String: String] = ["url": rawTarget]
    if let tab = tabOpt.value, !tab.isEmpty { params["tab"] = tab }
    if let window = windowOpt.value, !window.isEmpty { params["window"] = window }
    do {
        let response = try controlRequest(command: "navigate", params: params, paths: paths)
        if jsonOutput {
            var out = response
            out["ok"] = true
            printJSON(out)
        } else {
            let tabID = response["tabID"] as? String ?? ""
            let navigated = response["navigatedTo"] as? String ?? rawTarget
            printHuman("Navigated \(tabID) → \(navigated)")
        }
        exit(0)
    } catch let failure as CLIContractCore.Failure {
        fail(failure, json: jsonOutput)
    } catch {
        fail(.io(error.localizedDescription), json: jsonOutput)
    }

case "skill":
    guard commandArgs.isEmpty else { fail(.usage("skill takes no arguments except --json"), json: jsonOutput) }
    guard let guideData = CLIContractCore.readGuide(forAppBundle: app.bundleURL) else {
        fail(.guideMissing, json: jsonOutput)
    }
    if jsonOutput {
        let guide = String(decoding: guideData, as: UTF8.self)
        printJSON([
            "ok": true,
            "schemaVersion": CLIContractCore.capabilitySchemaVersion,
            "appVersion": app.version,
            "build": app.build,
            "bundleID": app.bundleID,
            "guidePath": CLIContractCore.guideResourcePath,
            "guideSHA256": CLIContractCore.sha256Hex(guideData),
            "guide": guide,
        ])
    } else {
        FileHandle.standardOutput.write(guideData)
    }
    exit(0)

default:
    fail(.usage("unknown command '\(command ?? "")'"), json: jsonOutput)
}
