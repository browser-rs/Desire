import Foundation

/// 子进程执行 + 超时（v0.9.1 件 7）。
///
/// `Process.waitUntilExit()` 没有超时：解包器遇到坏包/卡住的 ditto 会无限挂起。
/// Foundation-only（进 tests/run.sh）；超时先 terminate，2 秒不退再 SIGKILL。
nonisolated enum ProcessTimeout {
    struct Output {
        let status: Int32
        let stderr: String
        /// 仅 `captureStdout: true` 时非空（小输出用；大输出请重定向到文件）。
        let stdout: Data
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func run(executable: URL, arguments: [String],
                    timeout: TimeInterval = 30,
                    workingDirectory: URL? = nil,
                    discardStdout: Bool = false,
                    captureStdout: Bool = false) throws -> Output {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        if discardStdout { process.standardOutput = FileHandle.nullDevice }
        let outPipe = captureStdout ? Pipe() : nil
        if let outPipe { process.standardOutput = outPipe }
        let errPipe = Pipe()
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            throw Failure(message: "could not launch \(executable.lastPathComponent): \(error.localizedDescription)")
        }

        let group = DispatchGroup()
        group.enter()
        process.terminationHandler = { _ in group.leave() }
        if group.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            if group.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = group.wait(timeout: .now() + 1)
            }
            throw Failure(message: "\(executable.lastPathComponent) timed out after \(Int(timeout))s")
        }

        let data = errPipe.fileHandleForReading.readDataToEndOfFile()
        let stderr = String(decoding: data, as: UTF8.self)
        let stdout = outPipe?.fileHandleForReading.readDataToEndOfFile() ?? Data()
        return Output(status: process.terminationStatus, stderr: stderr, stdout: stdout)
    }
}
