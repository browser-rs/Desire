import Combine
import Foundation
import os

/// Executes allowlisted system binaries (ffmpeg, brew, python3, …) on
/// behalf of the agent — the layer that turns the browser into a real
/// agent host.
///
/// Security model (defense in depth):
/// 1. **Binary allowlist** (persisted, user-editable in Settings → AI →
///    System Access). Unknown binaries are refused; there is no shell —
///    arguments go to the process as argv, so no injection surface.
/// 2. **PATH resolution** over the standard Homebrew + system locations.
/// 3. **Agent-tier gating**: `runCommand` is classified DANGEROUS in
///    `ToolRisk`, but the approval gate lets an **allowlisted binary** run
///    without prompting ("命令级允许列表", `AgentSessionStore.gate`); only a
///    binary outside the list asks — once, and approval adds it permanently.
/// 4. Hard timeout (default 120s, cap 600s) kills the process; combined
///    output is truncated before it reaches the model.
@MainActor
final class SystemCommandStore: ObservableObject {
    static let shared = SystemCommandStore()

    private static let key = "ai-cli-allowlist"

    /// 并入标记：2026-12-06 起把常用只读工具并进存量白名单，只做一次。
    private static let mergeKey = "ai-cli-allowlist.readOnlyMerged"

    private static let log = Log.agent

    @Published private(set) var allowedBinaries: Set<String>

    private static let searchPaths = [
        "/opt/homebrew/bin", "/usr/local/bin",
        "/usr/bin", "/bin", "/usr/sbin", "/usr/local/sbin",
    ]

    @Published private(set) var workingDirectory: URL

    /// Short display path for the settings row.
    var workingDirectoryText: String { workingDirectory.path }

    func setWorkingDirectory(_ url: URL) {
        workingDirectory = url
        AppPrefs.defaults.set(url.path, forKey: "agentWorkingDirectory")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func resetWorkingDirectory() {
        AppPrefs.defaults.removeObject(forKey: "agentWorkingDirectory")
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        setWorkingDirectory(documents.appendingPathComponent("DesireAgent", isDirectory: true))
    }

    private init() {
        let stored = AppPrefs.defaults.stringArray(forKey: Self.key) ?? []
        let resolved = AllowlistDefaults.resolve(
            stored: stored, alreadyMerged: AppPrefs.defaults.bool(forKey: Self.mergeKey))
        allowedBinaries = resolved.binaries
        // 不能在这里调 save()：workingDirectory 还没初始化（Swift 拒绝在 init 里
        // 用 self 调方法）。并入结果直接落盘，语义相同。
        if resolved.persistList {
            AppPrefs.defaults.set(Array(resolved.binaries).sorted(), forKey: Self.key)
        }
        if !AppPrefs.defaults.bool(forKey: Self.mergeKey) {
            AppPrefs.defaults.set(true, forKey: Self.mergeKey)
        }
        // 封闭模式（--data-dir，v0.8.75 批 3）：runCommand 的工作目录重定向
        // 进 dataDir——用户的 stored 偏好不进测试视野。
        if StorageRoot.isOverridden {
            workingDirectory = StorageRoot.directory.appendingPathComponent("agent-workspace", isDirectory: true)
        } else if let storedPath = AppPrefs.defaults.string(forKey: "agentWorkingDirectory") {
            workingDirectory = URL(fileURLWithPath: storedPath)
        } else {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            workingDirectory = documents.appendingPathComponent("DesireAgent", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)
    }

    private func save() {
        AppPrefs.defaults.set(Array(allowedBinaries).sorted(), forKey: Self.key)
    }

    func allow(_ binary: String) {
        let name = binary.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty else { return }
        allowedBinaries.insert(name)
        save()
    }

    func disallow(_ binary: String) {
        allowedBinaries.remove(binary.trimmingCharacters(in: .whitespaces).lowercased())
        save()
    }

    /// Finds the executable in the standard PATH locations. Returns nil when
    /// the binary is unknown or not installed.
    func resolve(_ binary: String) -> URL? {
        let fm = FileManager.default
        for dir in Self.searchPaths {
            let candidate = URL(fileURLWithPath: dir).appendingPathComponent(binary)
            if fm.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    // MARK: - Execution

    struct CommandResult {
        let exitCode: Int32
        let stdout: String
        let stderr: String
        let truncated: Bool
        let duration: TimeInterval
        let timedOut: Bool

        /// Uniform refusal shape for pre-flight failures.
        static func failure(_ message: String) -> CommandResult {
            CommandResult(exitCode: -1, stdout: "", stderr: message,
                          truncated: false, duration: 0, timedOut: false)
        }

        var summary: String {
            let status = timedOut
                ? "TIMED OUT"
                : (exitCode == 0 ? "ok" : "exit \(exitCode)")
            return "(\(status), \(String(format: "%.1f", duration))s)"
        }
    }

    /// 供后台命令复用的允许名单闸（v0.8.39）：完全访问免协商；否则未入列
    /// 时走同一个人工协商，允许后永久入列。返回可执行文件或拒绝原因。
    func resolveAllowedBinary(_ tool: String) async -> Result<URL, CommandLaunchError> {
        let name = tool.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty else { return .failure(CommandLaunchError("Missing tool")) }
        if AppPrefs.defaults.integer(forKey: "aiAccessLevel") == AgentSessionStore.AccessLevel.fullAccess.rawValue {
            Log.agent.info("full access: binary '\(tool, privacy: .public)' runs without allowlist negotiation")
        } else if !allowedBinaries.contains(name) {
            let question = String(
                format: String(localized: "Agent wants to run '%@', which is not in the system access allowlist. Type 允许 (allow) to add it permanently and continue; anything else declines."),
                tool)
            Log.agent.info("allowlist negotiation: asking user to approve '\(tool, privacy: .public)'")
            let answer = await UserPromptCenter.shared.ask(
                question, quickOptions: ["允许", "拒绝"])
            let normalized = answer.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let approved = normalized.contains("允许") || normalized.contains("allow")
                || normalized == "y" || normalized == "yes"
            guard approved else {
                return .failure(CommandLaunchError("Binary '\(tool)' is not allowlisted and the user declined to add it. Do not retry this command — ask the user how to proceed. Allowlisted: \(allowedBinaries.sorted().joined(separator: ", "))"))
            }
            allow(tool)
            Log.agent.info("binary '\(tool, privacy: .public)' added to the allowlist via user-approved agent request")
        }
        guard let executable = resolve(name) else {
            return .failure(CommandLaunchError("'\(tool)' is allowlisted but not installed (searched \(Self.searchPaths.joined(separator: ", "))). Try: brew install \(name == "brew" ? "" : name)"))
        }
        return .success(executable)
    }

    /// Runs `tool` with `args`. The binary must be allowlisted. There is no
    /// shell: `args` are passed as argv, so quoting/injection does not apply.
    func run(
        tool: String,
        args: [String],
        timeout: TimeInterval = 120,
        workDirectory: URL? = nil
    ) async -> CommandResult {
        let name = tool.trimmingCharacters(in: .whitespaces).lowercased()
        let resolution = await resolveAllowedBinary(tool)
        let executable: URL
        switch resolution {
        case .success(let url):
            executable = url
        case .failure(let error):
            return .failure(error.message)
        }

        let clampedTimeout = min(max(timeout, 5), 600)
        // Rust 监督器（`desire-tools run`）：独立进程组（超时杀整组）、头尾各留一段
        // 输出、可选 Seatbelt 沙箱。不可用或调用失败时回退到下面的 Process 路径。
        if let supervised = await runViaSidecar(executable: executable, args: args,
                                                timeout: clampedTimeout, workDirectory: workDirectory) {
            return supervised
        }
        let process = Process()
        process.executableURL = executable
        process.arguments = args
        process.environment = ["PATH": Self.searchPaths.joined(separator: ":"), "HOME": NSHomeDirectory()]

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.currentDirectoryURL = workDirectory

        // Accumulate off the main thread: pipes deadlock when their 64 KB
        // buffer fills and nobody drains them.
        final class Accumulator: @unchecked Sendable {
            private let lock = NSLock()
            // Lock-guarded; isolation is opted out per-member because the
            // project defaults every declaration to the main actor.
            nonisolated(unsafe) private var data = Data()
            // Pipe handlers drain on WebKit/POSIX queues, not the main
            // actor — isolation must be opted out explicitly here.
            nonisolated func append(_ chunk: Data) {
                lock.lock(); data.append(chunk)
                // 无上限累积:`yes`/大日志能把内存吃到 GB,而结果最终只取
                // 8000 字符——累计超过 64 KB 后丢弃后续(保留满量标记)。
                if data.count > 64_000 {
                    data = data.prefix(64_000)
                    overflowed = true
                }
                lock.unlock()
            }
            nonisolated var didOverflow: Bool {
                lock.lock(); defer { lock.unlock() }; return overflowed
            }
            nonisolated(unsafe) private var overflowed = false
            nonisolated var value: Data {
                lock.lock(); defer { lock.unlock() }; return data
            }
        }
        let outAcc = Accumulator()
        let errAcc = Accumulator()
        stdout.fileHandleForReading.readabilityHandler = { outAcc.append($0.availableData) }
        stderr.fileHandleForReading.readabilityHandler = { errAcc.append($0.availableData) }

        let started = Date()
        do {
            try process.run()
        } catch {
            Self.log.error("runCommand spawn failed: \(error.localizedDescription, privacy: .public)")
            return .failure("Failed to launch \(name): \(error.localizedDescription)")
        }

        // Wait for exit, timeout, or task cancellation (user hit Stop).
        while process.isRunning,
              Date().timeIntervalSince(started) < clampedTimeout,
              !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        var timedOut = false
        var cancelledByUser = false
        if process.isRunning {
            timedOut = Date().timeIntervalSince(started) >= clampedTimeout
            cancelledByUser = !timedOut
            process.terminate()
            for _ in 0..<10 where process.isRunning {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }

        stdout.fileHandleForReading.readabilityHandler = nil
        stderr.fileHandleForReading.readabilityHandler = nil
        if cancelledByUser {
            return .failure("[Cancelled by user — '\(name)' was terminated]")
        }

        let exitCode = process.terminationStatus
        let duration = Date().timeIntervalSince(started)

        outAcc.append(stdout.fileHandleForReading.readDataToEndOfFile())
        errAcc.append(stderr.fileHandleForReading.readDataToEndOfFile())

        return Self.buildResult(
            exitCode: exitCode,
            stdout: String(data: outAcc.value, encoding: .utf8) ?? "",
            stderr: String(data: errAcc.value, encoding: .utf8) ?? "",
            duration: duration,
            timedOut: timedOut
        )
    }

    /// 走 Rust 监督器。返回 nil = 不可用/失败，调用方回退到内置 Process 路径。
    private func runViaSidecar(executable: URL, args: [String], timeout: TimeInterval,
                               workDirectory: URL?) async -> CommandResult? {
        guard await SidecarClient.info()?.supports("run") == true else { return nil }
        let sandbox = AppPrefs.defaults.string(forKey: "agentCommandSandbox") ?? "off"
        var payload: [String: Any] = [
            "tool": executable.path,
            "args": args,
            "timeoutMs": Int(timeout * 1000),
            "sandbox": sandbox,
        ]
        if let workDirectory {
            payload["cwd"] = workDirectory.path
        }
        if sandbox == "workspace" {
            payload["workspace"] = (workDirectory ?? workingDirectory).path
        }
        let started = Date()
        guard let value = try? await SidecarClient.run("run", args: payload, timeout: timeout + 5) else {
            return nil
        }
        func section(_ key: String) -> (text: String, truncated: Bool) {
            guard let dict = value[key] as? [String: Any] else { return ("", false) }
            let head = dict["head"] as? String ?? ""
            let tail = dict["tail"] as? String ?? ""
            let total = dict["totalBytes"] as? Int ?? 0
            let truncated = dict["truncated"] as? Bool ?? false
            guard truncated else { return (head, false) }
            return ("\(head)\n…[\(total) bytes total; showing the last part]…\n\(tail)", true)
        }
        let out = section("stdout")
        let err = section("stderr")
        var text = ""
        if !out.text.isEmpty { text += "stdout:\n\(out.text)\n" }
        if !err.text.isEmpty { text += "stderr:\n\(err.text)\n" }
        if text.isEmpty { text = "(no output)" }
        let exitCode = (value["exitCode"] as? Int).map(Int32.init) ?? -1
        let timedOut = (value["timedOut"] as? Bool) ?? false
        let duration = (value["durationMs"] as? Int).map { Double($0) / 1000 }
            ?? Date().timeIntervalSince(started)
        return CommandResult(exitCode: exitCode, stdout: text, stderr: "",
                             truncated: out.truncated || err.truncated,
                             duration: duration, timedOut: timedOut)
    }

    nonisolated static func buildResult(
        exitCode: Int32, stdout: String, stderr: String,
        duration: TimeInterval, timedOut: Bool
    ) -> CommandResult {
        // Keep the payload under the model's practical per-tool budget.
        let cap = 8000
        var text = ""
        var truncated = false
        if !stdout.isEmpty {
            let chunk = String(stdout.prefix(cap))
            text += "stdout:\n\(chunk)\n"
            truncated = truncated || stdout.count > cap
        }
        if !stderr.isEmpty {
            let chunk = String(stderr.prefix(2000))
            text += "stderr:\n\(chunk)\n"
            truncated = truncated || stderr.count > 2000
        }
        if text.isEmpty { text = "(no output)" }
        return CommandResult(
            exitCode: exitCode,
            stdout: text,
            stderr: "",
            truncated: truncated,
            duration: duration,
            timedOut: timedOut
        )
    }
}

/// 允许名单/安装检查失败（v0.8.39）：Result 的 Failure 必须 conform Error。
nonisolated struct CommandLaunchError: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}
