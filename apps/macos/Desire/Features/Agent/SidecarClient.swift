import Foundation

/// 随包的 Rust 扩展宿主 `desire-tools` 的调用层。
///
/// 位置：`Desire.app/Contents/MacOS/desire-tools`（构建阶段由
/// `scripts/build-sidecar.sh` 放进去）。协议见 docs/RUST-TOOLS-DESIGN.md §2.4：
/// stdin 一行 JSON 请求；stdout 一行一条消息，以 `type == "result"` 收尾；日志走 stderr。
///
/// 兜底：二进制缺失 / 启动失败 / 超时 / 协议不符 → 调用方拿到 `Failure` 并回到
/// 原来的 Swift 路径。辅助程序坏了只影响"快与好"，不让功能不可用。
@MainActor
enum SidecarClient {
    struct Info: Equatable {
        struct Command: Equatable {
            let name: String
            let summary: String?
            let effect: String?
        }

        let protocolVersion: Int
        let version: String
        let commands: [Command]

        func supports(_ command: String) -> Bool {
            commands.contains { $0.name == command }
        }
    }

    enum Failure: Error, CustomStringConvertible {
        case unavailable(String)
        case launch(String)
        case protocolViolation(String)
        case failed(code: String, message: String)

        var description: String {
            switch self {
            case .unavailable(let reason): "helper unavailable (\(reason))"
            case .launch(let reason): "helper failed to launch (\(reason))"
            case .protocolViolation(let reason): "helper protocol error (\(reason))"
            case .failed(let code, let message): "\(code): \(message)"
            }
        }
    }

    /// 测试覆盖（桥 `POST /sidecar/override`）：只影响本进程。
    private(set) static var overridePath: String?

    /// `nil` = 还没探测过；`.some(nil)` = 探测过、不可用。
    private static var cachedInfo: Info??

    static var binaryURL: URL? {
        if let overridePath { return URL(fileURLWithPath: overridePath) }
        guard let executable = Bundle.main.executableURL else { return nil }
        let candidate = executable.deletingLastPathComponent().appendingPathComponent("desire-tools")
        return FileManager.default.isExecutableFile(atPath: candidate.path) ? candidate : nil
    }

    /// 握手结果（缓存）。不可用时返回 nil——调用方据此走 Swift 原路径。
    static func info() async -> Info? {
        if let cachedInfo { return cachedInfo }
        guard let binary = binaryURL else {
            cachedInfo = .some(nil)
            return nil
        }
        do {
            let execution = try await execute(binary: binary, arguments: ["info"], stdin: nil, timeout: 10)
            guard execution.status == 0,
                  let object = try? JSONSerialization.jsonObject(with: execution.stdout) as? [String: Any],
                  let protocolVersion = object["protocol"] as? Int,
                  let version = object["version"] as? String else {
                cachedInfo = .some(nil)
                return nil
            }
            let commands = (object["commands"] as? [[String: Any]] ?? []).compactMap { item -> Info.Command? in
                guard let name = item["name"] as? String else { return nil }
                return Info.Command(name: name,
                                    summary: item["summary"] as? String,
                                    effect: item["effect"] as? String)
            }
            let info = Info(protocolVersion: protocolVersion, version: version, commands: commands)
            cachedInfo = .some(info)
            return info
        } catch {
            cachedInfo = .some(nil)
            return nil
        }
    }

    /// 跑一个扩展命令，返回结果字典。
    static func run(_ command: String, args: [String: Any] = [:],
                    timeout: TimeInterval = 30) async throws -> [String: Any] {
        guard let binary = binaryURL else {
            throw Failure.unavailable("desire-tools is not in the app bundle")
        }
        let request: [String: Any] = [
            "protocol": 1,
            "command": command,
            "args": args,
            "timeoutMs": Int(max(timeout, 1) * 1000),
        ]
        let payload: Data
        do {
            payload = try JSONSerialization.data(withJSONObject: request)
        } catch {
            throw Failure.protocolViolation("could not encode the request")
        }
        let execution = try await execute(binary: binary, arguments: [],
                                          stdin: payload + Data("\n".utf8), timeout: timeout + 2)
        // stdout 是一行一条的消息流：容忍未知类型，只认最后那条 result。
        var resultLine: [String: Any]?
        for line in execution.stdout.split(separator: UInt8(ascii: "\n")) {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else {
                continue
            }
            if object["type"] as? String == "result" { resultLine = object }
        }
        guard let resultLine else {
            let stderr = String(data: execution.stderr, encoding: .utf8) ?? ""
            throw Failure.protocolViolation("no result line (status \(execution.status)) \(stderr.suffix(200))")
        }
        guard resultLine["protocol"] as? Int == 1 else {
            throw Failure.protocolViolation("protocol mismatch")
        }
        if resultLine["ok"] as? Bool == true {
            return (resultLine["result"] as? [String: Any]) ?? [:]
        }
        let error = (resultLine["error"] as? [String: Any]) ?? [:]
        throw Failure.failed(code: error["code"] as? String ?? "failed",
                             message: error["message"] as? String ?? "unknown error")
    }

    /// 设置 / 清除测试覆盖路径并重置缓存。
    static func setOverride(_ path: String?) {
        overridePath = path
        cachedInfo = nil
    }

    /// 流式调用：边跑边把输出块交给 `onOutput`（**在后台线程同步调用**，回调必须
    /// 线程安全），返回最终结果。取消这个 Task 会终止宿主，由它的 SIGTERM 处理
    /// 带走整个子进程组。
    static func runStreaming(
        _ command: String, args: [String: Any], timeout: TimeInterval,
        onOutput: @escaping @Sendable (_ stream: String, _ chunk: String) -> Void
    ) async throws -> [String: Any] {
        guard let binary = binaryURL else {
            throw Failure.unavailable("desire-tools is not in the app bundle")
        }
        let request: [String: Any] = [
            "protocol": 1,
            "command": command,
            "args": args,
            "timeoutMs": Int(max(timeout, 1) * 1000),
        ]
        let payload: Data
        do {
            payload = try JSONSerialization.data(withJSONObject: request)
        } catch {
            throw Failure.protocolViolation("could not encode the request")
        }
        let box = ProcessBox()
        let process = box.process
        process.executableURL = binary
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        let errBuffer = Buffer()
        errors.fileHandleForReading.readabilityHandler = { errBuffer.append($0.availableData) }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: Failure.launch(error.localizedDescription))
                    return
                }
                try? input.fileHandleForWriting.write(contentsOf: payload + Data("\n".utf8))
                try? input.fileHandleForWriting.close()

                let reader = Thread {
                    let handle = output.fileHandleForReading
                    var buffer = Data()
                    var result: [String: Any]?
                    while true {
                        let chunk = try? handle.read(upToCount: 65_536)
                        guard let chunk, !chunk.isEmpty else { break }
                        buffer.append(chunk)
                        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                            let line = buffer.prefix(upTo: newline)
                            buffer.removeSubrange(buffer.startIndex...newline)
                            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else {
                                continue
                            }
                            switch object["type"] as? String {
                            case "event":
                                if object["event"] as? String == "output",
                                   let data = object["data"] as? [String: Any],
                                   let text = data["chunk"] as? String {
                                    onOutput(data["stream"] as? String ?? "stdout", text)
                                }
                            case "result":
                                result = object
                            default:
                                break
                            }
                        }
                    }
                    process.waitUntilExit()
                    if let result {
                        if result["ok"] as? Bool == true {
                            continuation.resume(returning: (result["result"] as? [String: Any]) ?? [:])
                        } else {
                            let error = (result["error"] as? [String: Any]) ?? [:]
                            continuation.resume(throwing: Failure.failed(
                                code: error["code"] as? String ?? "failed",
                                message: error["message"] as? String ?? "unknown error"))
                        }
                    } else {
                        let stderr = String(decoding: errBuffer.value, as: UTF8.self)
                        continuation.resume(throwing: Failure.protocolViolation(
                            "no result line (exit \(process.terminationStatus)) \(stderr.suffix(200))"))
                    }
                }
                reader.start()
                // 客户端兜底：宿主自己的看门狗应该先退出。
                DispatchQueue.global().asyncAfter(deadline: .now() + max(timeout, 1) + 10) {
                    if process.isRunning { process.terminate() }
                }
            }
        } onCancel: {
            if box.process.isRunning { box.process.terminate() }
        }
    }

    private final class ProcessBox: @unchecked Sendable {
        let process = Process()
    }

    // MARK: - 进程

    private struct Execution {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    private final class Buffer: @unchecked Sendable {
        private let lock = NSLock()
        nonisolated(unsafe) private var data = Data()

        nonisolated func append(_ chunk: Data) {
            lock.lock()
            data.append(chunk)
            lock.unlock()
        }

        nonisolated var value: Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    private static func execute(binary: URL, arguments: [String], stdin: Data?,
                                timeout: TimeInterval) async throws -> Execution {
        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        // 与 runCommand 同一口径的最小环境：sidecar 不读偏好、不碰钥匙串。
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]
        let input = Pipe()
        let output = Pipe()
        let errors = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = errors
        let outBuffer = Buffer()
        let errBuffer = Buffer()
        output.fileHandleForReading.readabilityHandler = { outBuffer.append($0.availableData) }
        errors.fileHandleForReading.readabilityHandler = { errBuffer.append($0.availableData) }

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { finished in
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: Failure.launch(error.localizedDescription))
                return
            }
            if let stdin {
                try? input.fileHandleForWriting.write(contentsOf: stdin)
            }
            try? input.fileHandleForWriting.close()
            // 兜底：宿主自己的看门狗应该先退出；这里防的是根本不读 stdin 的坏二进制。
            // 杀掉进程会触发 terminationHandler，等待方自然醒来。
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(max(timeout, 1) * 1_000_000_000))
                if process.isRunning { process.terminate() }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        output.fileHandleForReading.readabilityHandler = nil
        errors.fileHandleForReading.readabilityHandler = nil
        outBuffer.append(output.fileHandleForReading.readDataToEndOfFile())
        errBuffer.append(errors.fileHandleForReading.readDataToEndOfFile())
        return Execution(status: status, stdout: outBuffer.value, stderr: errBuffer.value)
    }
}
