import Foundation

/// 子进程执行 + 超时（v0.9.1 件 7）。
///
/// `Process.waitUntilExit()` 没有超时：解包器遇到坏包/卡住的 ditto 会无限挂起。
/// Foundation-only（进 tests/run.sh）；超时先 terminate，2 秒不退再 SIGKILL。
///
/// v0.9.21 ⑧-1：等退出期间**后台排空** stdout / stderr——此前不读管道，子进程输出
/// 超过管道缓冲（64KB）会写满阻塞，变成假超时；另提供 `wait(for:timeout:grace:)`
/// 给自带读线程的调用方（端上扩展宿主）做有界等待。
nonisolated enum ProcessTimeout {
    struct Output {
        let status: Int32
        let stderr: String
        /// 仅 `captureStdout: true` 时非空（小输出用；大输出请重定向到文件）。
        let stdout: Data
    }

    struct Failure: LocalizedError {
        let message: String
        /// `true` = 进程是被我们终止的（调用方据此清理半成品输出）。
        var timedOut: Bool = false
        var errorDescription: String? { message }
    }

    /// 有界等待一个已启动的进程退出：超时先 terminate，`grace` 秒内不退再 SIGKILL。
    /// 返回 `true` = 自己退出；`false` = 被我们终止。轮询 `isRunning`，可在后台读线程上调用。
    @discardableResult
    static func wait(for process: Process, timeout: TimeInterval,
                     grace: TimeInterval = 2, poll: TimeInterval = 0.05) -> Bool {
        if !stillRunning(process, for: timeout, poll: poll) { return true }
        process.terminate()
        if !stillRunning(process, for: grace, poll: poll) { return false }
        kill(process.processIdentifier, SIGKILL)
        _ = stillRunning(process, for: 1, poll: poll)
        return false
    }

    /// 最多等 `seconds`；返回进程是否还在跑。
    private static func stillRunning(_ process: Process, for seconds: TimeInterval,
                                     poll: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while process.isRunning {
            if Date() >= deadline { return true }
            Thread.sleep(forTimeInterval: poll)
        }
        return false
    }

    static func run(executable: URL, arguments: [String],
                    timeout: TimeInterval = 30,
                    workingDirectory: URL? = nil,
                    discardStdout: Bool = false,
                    captureStdout: Bool = false,
                    discardStderr: Bool = false) throws -> Output {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workingDirectory
        if discardStdout { process.standardOutput = FileHandle.nullDevice }
        let outPipe = captureStdout ? Pipe() : nil
        if let outPipe { process.standardOutput = outPipe }
        let errPipe = discardStderr ? nil : Pipe()
        process.standardError = errPipe ?? FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            throw Failure(message: "could not launch \(executable.lastPathComponent): \(error.localizedDescription)")
        }

        // 读线程在等退出期间把管道排空（见类型注释）。
        let outBuffer = DataBox()
        let errBuffer = DataBox()
        let outReader = outPipe.map { drain($0.fileHandleForReading.fileDescriptor, into: outBuffer) }
        let errReader = errPipe.map { drain($0.fileHandleForReading.fileDescriptor, into: errBuffer) }

        if !wait(for: process, timeout: timeout) {
            // 超时路径不等读线程：被终止的进程可能留下还握着管道写端的孙进程，
            // 等满上限只是白等（反正要抛错、不需要输出）。
            throw Failure(message: "\(executable.lastPathComponent) timed out after \(Int(timeout))s",
                          timedOut: true)
        }
        settle(outReader, errReader)
        return Output(status: process.terminationStatus,
                      stderr: String(decoding: errBuffer.value, as: UTF8.self),
                      stdout: outBuffer.value)
    }

    /// 起一个读线程把管道读到 EOF。只捕获 fd（Sendable）；`read` 在写端全关后返回 0。
    private static func drain(_ fd: Int32, into box: DataBox) -> Thread {
        let thread = Thread {
            var scratch = [UInt8](repeating: 0, count: 65_536)
            while true {
                let count = read(fd, &scratch, scratch.count)
                if count > 0 {
                    box.append(contentsOf: Data(scratch[0..<count]))
                } else if count == 0 || errno != EINTR {
                    break
                }
            }
        }
        thread.start()
        return thread
    }

    /// 进程退出后等读线程读到 EOF（最多 2 秒——孙进程可能还握着管道的写端）。
    private static func settle(_ readers: Thread?...) {
        for case let reader? in readers where !reader.isFinished {
            let deadline = Date().addingTimeInterval(2)
            while !reader.isFinished, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
        }
    }

    private final class DataBox: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func append(contentsOf chunk: Data) {
            lock.lock()
            data.append(chunk)
            lock.unlock()
        }

        var value: Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }
}
