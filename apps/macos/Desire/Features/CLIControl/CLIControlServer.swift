import Darwin
import Foundation

/// 极窄的本地 Unix domain socket 服务（v0.9.47 B-21）。
///
/// 只做传输：接受单行 JSON 请求、交给 MainActor handler、写回一行 JSON 响应。
/// 无 TCP、无广播；目录 0700 / socket 0600 由 start 校验。
nonisolated final class CLIControlServer: @unchecked Sendable {
    typealias Handler = @Sendable @MainActor (Data) async -> Data?

    private let handler: Handler
    private let queue = DispatchQueue(label: "me.siwi.Desire.cli-control")
    private var listenFD: Int32 = -1
    private var source: DispatchSourceRead?
    private var boundPath: String?

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func start(socketPath: String) throws {
        stop()
        let directory = URL(fileURLWithPath: socketPath).deletingLastPathComponent()
        try Self.ensurePrivateDirectory(directory)

        let pathBytes = Array(socketPath.utf8CString)
        guard pathBytes.count <= MemoryLayout<sockaddr_un>.size - MemoryLayout<sa_family_t>.size - 2 else {
            throw CLIContractCore.Failure.io("control socket path is too long")
        }
        unlink(socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw CLIContractCore.Failure.io("could not create control socket")
        }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            guard let base = raw.baseAddress else { return }
            pathBytes.withUnsafeBufferPointer { buffer in
                guard let source = buffer.baseAddress else { return }
                base.copyMemory(from: source, byteCount: buffer.count)
            }
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            let reason = String(cString: strerror(errno))
            close(fd)
            throw CLIContractCore.Failure.io("could not bind control socket: \(reason)")
        }
        guard chmod(socketPath, 0o600) == 0 else {
            let reason = String(cString: strerror(errno))
            close(fd)
            unlink(socketPath)
            throw CLIContractCore.Failure.io("could not secure control socket: \(reason)")
        }
        guard listen(fd, 8) == 0 else {
            let reason = String(cString: strerror(errno))
            close(fd)
            unlink(socketPath)
            throw CLIContractCore.Failure.io("could not listen on control socket: \(reason)")
        }
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK) }

        listenFD = fd
        boundPath = socketPath
        let readSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        readSource.setEventHandler { [weak self] in
            self?.acceptPending()
        }
        readSource.setCancelHandler { [weak self] in
            self?.closeListener()
        }
        source = readSource
        readSource.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
        if let path = boundPath {
            unlink(path)
            boundPath = nil
        }
    }

    private func closeListener() {
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
    }

    private func acceptPending() {
        while listenFD >= 0 {
            let client = accept(listenFD, nil, nil)
            if client < 0 { break }
            configureClient(client)
            serveClient(client)
        }
    }

    private func configureClient(_ fd: Int32) {
        // macOS 上 accept 可能继承 listener 的 O_NONBLOCK；客户端还没发完时
        // 立刻 read 会 EAGAIN 然后被当成空请求关闭（E2E 抓到过空响应）。
        let flags = fcntl(fd, F_GETFL, 0)
        if flags >= 0 { _ = fcntl(fd, F_SETFL, flags & ~O_NONBLOCK) }
        var timeout = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
    }

    private func serveClient(_ fd: Int32) {
        defer { close(fd) }
        var buffer = [UInt8](repeating: 0, count: 4096)
        var request = Data()
        while request.count <= CLIContractCore.maxRequestBytes {
            let count = read(fd, &buffer, buffer.count)
            if count <= 0 {
                if count < 0, errno == EINTR { continue }
                break
            }
            request.append(buffer, count: count)
            if request.contains(0x0A) { break }
        }
        guard !request.isEmpty, request.count <= CLIContractCore.maxRequestBytes else { return }
        if let newline = request.firstIndex(of: 0x0A) {
            request = request.prefix(upTo: newline)
        }

        let semaphore = DispatchSemaphore(value: 0)
        let handler = self.handler
        final class ResponseBox: @unchecked Sendable {
            var data: Data?
        }
        let box = ResponseBox()
        Task { @MainActor in
            box.data = await handler(request)
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + 4) == .success,
              let response = box.data else { return }
        let payload: Data
        if response.count > CLIContractCore.maxResponseBytes {
            payload = CLIContractCore.encodeLine([
                "ok": false, "code": "response-too-large",
                "error": "control response exceeded limit",
            ]) ?? Data()
        } else {
            var data = response
            if data.last != 0x0A { data.append(0x0A) }
            payload = data
        }
        payload.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let written = write(fd, base.advanced(by: offset), raw.count - offset)
                if written <= 0 {
                    if errno == EINTR { continue }
                    break
                }
                offset += written
            }
        }
    }

    private static func ensurePrivateDirectory(_ url: URL) throws {
        let path = url.path
        var info = stat()
        if lstat(path, &info) != 0 {
            if errno != ENOENT {
                throw CLIContractCore.Failure.io("could not inspect control socket directory")
            }
            if mkdir(path, 0o700) != 0, errno != EEXIST {
                throw CLIContractCore.Failure.io("could not create control socket directory")
            }
            if lstat(path, &info) != 0 {
                throw CLIContractCore.Failure.io("could not inspect control socket directory")
            }
        }
        guard (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == getuid() else {
            throw CLIContractCore.Failure.io("control socket directory is not owned by this user")
        }
        guard chmod(path, 0o700) == 0 else {
            throw CLIContractCore.Failure.io("could not secure control socket directory")
        }
    }
}
